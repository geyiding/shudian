-- ============================================================================
-- MerchModal.lua  V22 文创精品架与周边图鉴弹窗
--   * 展示 6 席货架（可一键补满、单槽撤下、从底部背包一键上架）
--   * 支持切换「12 款联名文创图鉴」模式（集齐 6/12 款全文创涨价 15%/30%）
--   * 顾客结账时有几率顺手加购在架文创，关联原著已收集再享 +30% 溢价
--   严格每帧零堆分配
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Outing = require("game/Outing")
local OutingData = require("data/OutingData")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Art = require("render/Art")
local Theme = require("ui/Theme")

local MerchModal = {}

local TC = Theme.C
local floor, max, min = math.floor, math.max, math.min

local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_C   = { bold = false, alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_RB  = { bold = true,  alpha = 255 }

local RACK_TITLES = { "文创精品架 1", "文创精品架 2" }
local PER_INV = 4

local cache = {
    ver = -1,
    rackId = -1,
    sel = -1,
    invPage = -1,
    colPage = -1,
    colMode = false,
    statsLine = "在架 0/6 · 图鉴 0/12 (加成+0%)",
    slotPrice = {},
    invKeys = {},
    invCnt = 0,
    invPageStr = "1/1",
    invLbl = {},
    invPrice = {},
    detL1 = "选空位并点下方背包文创即可上架",
    detL2 = "结账顾客会顺手加购在架文创周边",
    colCountStr = "已集图鉴 0/12 · 全部文创溢价 +0%",
    colPriceStr = {},
}
for i = 1, 6 do cache.slotPrice[i] = "" end
for i = 1, PER_INV do
    cache.invLbl[i] = ""
    cache.invPrice[i] = ""
end
for i = 1, 12 do cache.colPriceStr[i] = "" end

local function SyncCache(rackId, cur)
    local d = State.data
    local ver = State.version
    local sel = cur.sel or 1
    local invPage = cur.invPage or 1
    local colMode = (cur.colMode == true)
    if cache.ver == ver and cache.rackId == rackId and cache.sel == sel
        and cache.invPage == invPage and cache.colMode == colMode then
        return
    end
    cache.ver = ver
    cache.rackId = rackId
    cache.sel = sel
    cache.invPage = invPage
    cache.colMode = colMode

    local used = 0
    for s = 1, State.MERCH_RACK_SLOTS do
        local mk = Outing.MerchRackSlot(rackId, s)
        if mk ~= "" then
            used = used + 1
            local mid, q = Outing.ParseMerchKey(mk)
            local pr = mid and Outing.MerchPrice(mid, q) or 0
            cache.slotPrice[s] = "¥" .. pr
        else
            cache.slotPrice[s] = ""
        end
    end

    local colCnt, colMax = Outing.MerchCollectedCount()
    local colBonusPct = floor(Outing.MerchCollectionBonus() * 100 + 0.5)
    cache.statsLine = "在架 " .. used .. "/6 · 图鉴 " .. colCnt .. "/" .. colMax .. " (+" .. colBonusPct .. "%)"
    cache.colCountStr = "已集图鉴 " .. colCnt .. "/" .. colMax .. " · 全部文创溢价 +" .. colBonusPct .. "%"

    -- 整理背包周边列表
    local n = 0
    for mk, cnt in pairs(d and d.merchInv or {}) do
        if cnt and cnt > 0 then
            n = n + 1
            cache.invKeys[n] = mk
        end
    end
    for j = n + 1, #cache.invKeys do cache.invKeys[j] = nil end
    table.sort(cache.invKeys)
    cache.invCnt = n

    local pages = max(1, (n + PER_INV - 1) // PER_INV)
    if invPage > pages then invPage = pages; cur.invPage = pages end
    cache.invPage = invPage
    cache.invPageStr = invPage .. "/" .. pages

    local base = (invPage - 1) * PER_INV
    for i = 1, PER_INV do
        local mk = cache.invKeys[base + i]
        if mk then
            local mid, q = Outing.ParseMerchKey(mk)
            local _, qDef = Outing.MerchInfo(mid, q)
            local pr = mid and Outing.MerchPrice(mid, q) or 0
            local cnt = d and d.merchInv[mk] or 0
            cache.invLbl[i] = (qDef and qDef.name or "") .. "×" .. cnt
            cache.invPrice[i] = "¥" .. pr
        else
            cache.invLbl[i] = ""
            cache.invPrice[i] = ""
        end
    end

    for i = 1, 12 do
        local def = OutingData.MERCH[i]
        local pr = def and Outing.MerchPrice(i, 1) or 0
        cache.colPriceStr[i] = "¥" .. pr
    end

    local curMk = Outing.MerchRackSlot(rackId, sel)
    if curMk ~= "" then
        local mid, q = Outing.ParseMerchKey(curMk)
        local def, qDef = Outing.MerchInfo(mid, q)
        local pr, linked = Outing.MerchPrice(mid, q)
        local bTitle = def and Config.TITLES[def.bookId] and Config.TITLES[def.bookId].name or "名著"
        cache.detL1 = (def and def.name or "文创") .. " · " .. (qDef and qDef.name or "常规") .. " · 售价 ¥" .. pr
        cache.detL2 = linked and ("已集《" .. bTitle .. "》售价 +30%") or ("收集《" .. bTitle .. "》售价可涨 30%")
    else
        cache.detL1 = "空货位 " .. sel .. " · 点击下方背包文创直接上架"
        cache.detL2 = (n > 0) and "或点右上「一键补满」自动按高价陈列" or "去每第10天「文创游园会」翻牌赢取文创"
    end
end

function MerchModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    local rackId = cur.merchRack or 1
    SyncCache(rackId, cur)
    local d = State.data
    local active = Outing.MerchRackActive(rackId)

    local ph = 472
    local px, py, pw = Frame(w, nvg, l, ph, RACK_TITLES[rackId] or "文创精品架", true)

    Pix.UiText(nvg, px + 14, py + 33, cache.statsLine, 12, TC.amberDk, "left", OPT_LB)
    Btn(w, nvg, "autofill", 0, px + pw - 102, py + 26, 90, 26, "一键补满", (active and cache.invCnt > 0) and "buy" or "disabled")

    if not cur.colMode then
        -- 2×3 货架展位
        local gy = py + 58
        Inset(nvg, px + 12, gy, pw - 24, 174)
        local padX = 12
        local gap = 8
        local cw = floor((pw - 24 - padX * 2 - gap * 2) / 3)
        local ch = 76
        for s = 1, State.MERCH_RACK_SLOTS do
            local col = (s - 1) % 3
            local row = (s - 1) // 3
            local cx = px + 12 + padX + col * (cw + gap)
            local cy = gy + 8 + row * (ch + 6)
            local mk = Outing.MerchRackSlot(rackId, s)
            local selected = ((cur.sel or 1) == s)
            Theme.Slot(nvg, cx, cy, cw, ch, selected, modalAlpha)
            if mk ~= "" then
                local mid, q = Outing.ParseMerchKey(mk)
                local def, qDef = Outing.MerchInfo(mid, q)
                local _, linked = Outing.MerchPrice(mid, q)
                if qDef and qDef.color then
                    Pix.RectF(nvg, cx + 2, cy + 2, cw - 4, 4, qDef.color, 235)
                end
                Art.Icon2(nvg, def and def.icon or "merch_1", cx + cw * 0.5, cy + 31, 40, modalAlpha)
                if linked then
                    Pix.RectF(nvg, cx + cw - 20, cy + 7, 15, 14, TC.greenDk, 230)
                    Pix.UiText(nvg, cx + cw - 12.5, cy + 8, "契", 9.5, TC.cream, "center", OPT_CB)
                end
                Pix.UiText(nvg, cx + cw * 0.5, cy + 56, cache.slotPrice[s], 11.5, TC.woodDk, "center", OPT_CB)
            else
                Pix.UiText(nvg, cx + cw * 0.5, cy + 28, "+", 17, TC.textSub, "center", OPT_CB)
            end
            AddHit(w, "mslot", s, cx, cy, cw, ch)
        end

        -- 详情提示
        local dy = gy + 180
        Inset(nvg, px + 12, dy, pw - 24, 52)
        Pix.UiText(nvg, px + 22, dy + 8, cache.detL1, 12.5, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, dy + 29, cache.detL2, 11, TC.amberDk, "left", OPT_L)

        -- 背包文创 4 格快捷上架条
        local iy = dy + 58
        Inset(nvg, px + 12, iy, pw - 24, 114)
        Pix.UiText(nvg, px + 22, iy + 8, "文创背包（点选上架）", 11.5, TC.textSub, "left", OPT_LB)
        Btn(w, nvg, "iprev", 0, px + pw - 104, iy + 5, 30, 22, "<", (cur.invPage or 1) > 1 and "cream" or "disabled")
        Pix.UiText(nvg, px + pw - 58, iy + 8, cache.invPageStr, 11, TC.textSub, "center", OPT_C)
        local pages = max(1, (cache.invCnt + PER_INV - 1) // PER_INV)
        Btn(w, nvg, "inext", 0, px + pw - 42, iy + 5, 30, 22, ">", (cur.invPage or 1) < pages and "cream" or "disabled")

        local iw = floor((pw - 48 - 18) / 4)
        local base = ((cur.invPage or 1) - 1) * PER_INV
        for i = 1, PER_INV do
            local mk = cache.invKeys[base + i]
            local ix = px + 18 + (i - 1) * (iw + 6)
            local cy = iy + 32
            Theme.Slot(nvg, ix, cy, iw, 74, false, modalAlpha)
            if mk then
                local mid, q = Outing.ParseMerchKey(mk)
                local def, qDef = Outing.MerchInfo(mid, q)
                if qDef and qDef.color then
                    Pix.RectF(nvg, ix + 2, cy + 2, iw - 4, 4, qDef.color, 235)
                end
                Art.Icon2(nvg, def and def.icon or "merch_1", ix + iw * 0.5, cy + 25, 34, modalAlpha)
                Pix.UiText(nvg, ix + iw * 0.5, cy + 43, cache.invLbl[i], 9.5, TC.woodDk, "center", OPT_CB)
                Pix.UiText(nvg, ix + iw * 0.5, cy + 56, cache.invPrice[i], 9.5, TC.amberDk, "center", OPT_C)
                AddHit(w, "minv", i, ix, cy, iw, 74)
            end
        end
    else
        -- 12 款文创图鉴视图
        local cy0 = py + 58
        Inset(nvg, px + 12, cy0, pw - 24, 344)
        Pix.UiText(nvg, px + 22, cy0 + 8, cache.colCountStr, 12, TC.greenDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, cy0 + 25, "集齐 6 款全文创+15% · 集齐 12 款全文创+30%", 10.5, TC.textSub, "left", OPT_L)
        local cw = floor((pw - 44 - 18) / 4)
        local ch = 90
        for i = 1, 12 do
            local col = (i - 1) % 4
            local row = (i - 1) // 4
            local cx = px + 20 + col * (cw + 6)
            local cy = cy0 + 46 + row * (ch + 6)
            local owned = (d and d.merchCol and d.merchCol[tostring(i)]) == true
            local def = OutingData.MERCH[i]
            Theme.Slot(nvg, cx, cy, cw, ch, owned, modalAlpha)
            Art.Icon2(nvg, def.icon, cx + cw * 0.5, cy + 30, 40, owned and modalAlpha or (modalAlpha * 0.35))
            Pix.UiText(nvg, cx + cw * 0.5, cy + 55, def.kind, 10.5, owned and TC.woodDk or TC.textSub, "center", OPT_CB)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 71, cache.colPriceStr[i], 10, owned and TC.amberDk or TC.textSub, "center", OPT_C)
        end
    end

    local by = py + ph - 52
    local bw = floor((pw - 36) / 3)
    Btn(w, nvg, "toggcol", 0, px + 12, by, bw, 40, cur.colMode and "返回货架" or "文创图鉴", "info")
    local hasSlotItem = Outing.MerchRackSlot(rackId, cur.sel or 1) ~= ""
    Btn(w, nvg, "mtake", 0, px + 18 + bw, by, bw, 40, "撤下", hasSlotItem and "primary" or "disabled")
    Btn(w, nvg, "close", 0, px + 24 + bw * 2, by, pw - 36 - bw * 2, 40, "关闭", "cream")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function MerchModal.Click(kind, idx, cur, hooks)
    local rackId = cur.merchRack or 1
    if kind == "mslot" then
        cur.sel = idx or 1
    elseif kind == "toggcol" then
        cur.colMode = not cur.colMode
    elseif kind == "autofill" then
        local filled = Outing.AutoFillMerchRack(rackId)
        if hooks and hooks.toast then
            hooks.toast(filled > 0 and ("已上架 " .. filled .. " 件文创") or "无可补货的空位或库存")
        end
        if filled > 0 and hooks and hooks.save then hooks.save() end
    elseif kind == "mtake" then
        local ok = Outing.TakeMerch(rackId, cur.sel or 1)
        if ok and hooks and hooks.save then hooks.save() end
    elseif kind == "iprev" then
        cur.invPage = max(1, (cur.invPage or 1) - 1)
    elseif kind == "inext" then
        cur.invPage = (cur.invPage or 1) + 1
    elseif kind == "minv" then
        local base = ((cur.invPage or 1) - 1) * PER_INV
        local mk = cache.invKeys[base + (idx or 1)]
        if not mk then return end
        local sel = cur.sel or 1
        if Outing.MerchRackSlot(rackId, sel) ~= "" then
            -- 若选中槽已有货，优先找空位，否则先撤下再换上
            local emptySlot = nil
            for s = 1, State.MERCH_RACK_SLOTS do
                if Outing.MerchRackSlot(rackId, s) == "" then emptySlot = s; break end
            end
            if emptySlot then
                sel = emptySlot
                cur.sel = emptySlot
            else
                Outing.TakeMerch(rackId, sel)
            end
        end
        local ok, msg = Outing.PlaceMerch(rackId, sel, mk)
        if ok then
            Audio.Play("click", 0.75)
            if hooks and hooks.save then hooks.save() end
        elseif hooks and hooks.toast then
            hooks.toast(msg or "请先在装修摆放文创精品架")
        end
    end
end

return MerchModal
