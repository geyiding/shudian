-- ============================================================================
-- CabinetModal.lua  V20 典藏展柜弹窗（专展孤本 · 不卖不借 · 客流与打赏双加成）
--   1. 上方：展位容量与「扩容N席」升级钮（2 → 4 → 6 → 8 席，同步放大打赏倍率）
--   2. 中部：无框 3D 孤本陈列架 / 切换为分页库存 Q6 孤本挑选架
--   3. 严格每帧零堆分配：文案与稀有库存列表按 State.version / cab / sel 懒缓存
-- ============================================================================

local Config = require("game/Config")
local State  = require("game/State")
local Audio  = require("game/Audio")
local Pix    = require("render/Pix")
local Theme  = require("ui/Theme")
local LibraryScreen = require("ui/LibraryScreen")

local CabinetModal = {}

local TC = Theme.C
local floor, max = math.floor, math.max

local BOOK_MINI_OPT = { noFx = true, fullBleed = true }
local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }

local COL_PLANK_TOP = { 166, 112, 68 }
local COL_PLANK_BOT = { 116, 74, 42 }

local CAB_TITLES = {}
for i = 1, State.CABINET_COUNT do CAB_TITLES[i] = "典藏展柜 " .. i end

local cache = {
    ver = -1,
    cabId = -1,
    cap = 2,
    capStr = "展位 0/2 · 赏×1.00",
    upLbl = "扩容4席 ¥350",
    upStyle = "buy",
    rareList = {},
    rareCount = 0,
    detVer = -1,
    detKey = nil,
    detL1 = "点击空位或「放入孤本」布展",
    detL2 = "",
    hasRareInv = false,
}

local function SyncCache(cabId, cur)
    local d = State.data
    local ver = State.version
    if cache.ver ~= ver or cache.cabId ~= cabId then
        cache.ver = ver
        cache.cabId = cabId
        local cap = State.CabinetCapacity()
        local used = State.CabinetFilledCount(cabId)
        local mult = State.CabinetTipMult()
        cache.cap = cap
        cache.capStr = string.format("展位 %d/%d · 赏×%.2f", used, cap, mult)

        local nextCost = State.CabinetUpgradeCost()
        local caps = Config.CABINET_CAPS or { 2, 4, 6, 8 }
        local nextCap = caps[State.Level("cabinetCap") + 2]
        if nextCost and nextCap then
            cache.upLbl = "扩容" .. nextCap .. "席 ¥" .. nextCost
            cache.upStyle = ((d and d.coins or 0) >= nextCost) and "buy" or "disabled"
        else
            cache.upLbl = "满级 " .. cap .. "席"
            cache.upStyle = "disabled"
        end

        -- 筛选库存中的 Q6 孤本列表
        local n = 0
        for k, cnt in pairs(d and d.inventory or {}) do
            if cnt and cnt > 0 then
                local ti, q = State.BookInfo(k)
                if ti and q and q.id == Config.Q_RARE then
                    n = n + 1
                    cache.rareList[n] = k
                end
            end
        end
        for j = n + 1, #cache.rareList do cache.rareList[j] = nil end
        table.sort(cache.rareList)
        cache.rareCount = n
        cache.hasRareInv = (n > 0)
        cache.detVer = -1
    end

    local modeKey = (cur.pickMode and "pick" or "cab") .. ":" .. (cur.sel or 1) .. ":" .. (cur.pickPage or 1)
    if cache.detVer ~= ver or cache.detMode ~= modeKey then
        cache.detVer = ver
        cache.detMode = modeKey
        local stats = State.CabinetRareStats()
        if cur.pickMode then
            local base = ((cur.pickPage or 1) - 1) * 8
            local k = cache.rareList[base + (cur.sel or 1)]
            cache.detKey = k
            if k then
                local ti = State.BookInfo(k)
                cache.detL1 = (ti and ti.name or "珍本") .. " · 传世孤本（放展不卖不借）"
            else
                cache.detL1 = (cache.rareCount > 0) and "点选一本孤本放入展柜" or "库存暂无 Q6 孤本，去开盒或书市碰运气吧"
            end
        else
            local k = State.CabinetSlot(cabId, cur.sel or 1)
            cache.detKey = (k ~= "") and k or nil
            if k ~= "" then
                local ti = State.BookInfo(k)
                cache.detL1 = (ti and ti.name or "珍本") .. " · 传世孤本（永展不售）"
            else
                cache.detL1 = "空展位 · 仅可放入 Q6 传世孤本"
            end
        end
        cache.detL2 = stats.summaryStr
    end
    return cache
end

local function DrawPlank(nvg, x, y, w)
    Pix.RectF(nvg, x, y, w, 5, COL_PLANK_TOP, 230)
    Pix.RectF(nvg, x, y + 5, w, 3, COL_PLANK_BOT, 240)
end

function CabinetModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    local cabId = cur.cabinet or 1
    local cv = SyncCache(cabId, cur)
    local picking = (cur.pickMode == true)

    local cap = cv.cap
    local slotRows = picking and 2 or max(1, (cap + 3) // 4)
    local syOffset = 58
    local padX = 10
    local colGap = 6
    local rowGap = 8
    local pwPre = math.min(l.w - 24, 348)
    local cw = floor((pwPre - padX * 2 - colGap * 3) / 4)
    local chSlot = 106
    local gridH = slotRows * chSlot + (slotRows - 1) * rowGap
    local ph = syOffset + gridH + 14 + 58 + 64
    local px, py, pw = Frame(w, nvg, l, ph, CAB_TITLES[cabId] or "典藏展柜", true)

    Pix.UiText(nvg, px + 12, py + 31, cv.capStr, 11.5, TC.amberDk, "left", OPT_LB)
    Btn(w, nvg, "upcab", 0, px + pw - 118, py + 26, 106, 23, cv.upLbl, cv.upStyle)

    local sy = py + syOffset
    Inset(nvg, px + 8, sy - 4, pw - 16, gridH + 10)
    for r = 0, slotRows - 1 do
        DrawPlank(nvg, px + 12, sy + r * (chSlot + rowGap) + chSlot - 2, pw - 24)
    end

    if not picking then
        if (cur.sel or 1) > cap then cur.sel = 1 end
        for s = 1, cap do
            local col = (s - 1) % 4
            local row = (s - 1) // 4
            local cx = px + padX + col * (cw + colGap)
            local cy = sy + row * (chSlot + rowGap)
            local key = State.CabinetSlot(cabId, s)
            local selected = ((cur.sel or 1) == s)
            local showKey = (key ~= "") and key or nil
            LibraryScreen.DrawBookCell(nvg, cx, cy, cw, chSlot, showKey, selected, nil, nil, nil, BOOK_MINI_OPT)
            if not showKey then
                Pix.UiText(nvg, cx + cw * 0.5, cy + floor(chSlot * 0.5 - 9), "+", 17, TC.textSub, "center", OPT_CB)
            end
            AddHit(w, "slot", s, cx, cy, cw, chSlot)
        end
    else
        local pages = max(1, (cv.rareCount + 7) // 8)
        local page = math.min(pages, max(1, cur.pickPage or 1))
        cur.pickPage = page
        local base = (page - 1) * 8
        for k = 1, 8 do
            local col = (k - 1) % 4
            local row = (k - 1) // 4
            local cx = px + padX + col * (cw + colGap)
            local cy = sy + row * (chSlot + rowGap)
            local bKey = cv.rareList[base + k]
            LibraryScreen.DrawBookCell(nvg, cx, cy, cw, chSlot, bKey, bKey ~= nil and (cur.sel or 1) == k, nil, nil, nil, BOOK_MINI_OPT)
            AddHit(w, "pick", k, cx, cy, cw, chSlot)
        end
    end

    local dy = sy + gridH + 12
    Inset(nvg, px + 10, dy, pw - 20, 56)
    Pix.UiText(nvg, px + 20, dy + 8, cv.detL1, 13, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 20, dy + 31, cv.detL2, 11.5, TC.amberDk, "left", OPT_L)

    local by = py + ph - 54
    local bw1, bw2 = 96, 76
    local bw3 = pw - 20 - 12 - bw1 - bw2
    if not picking then
        Btn(w, nvg, "openpick", 0, px + 10, by, bw1, 44, "放入孤本", cv.hasRareInv and "buy" or "cream")
        Btn(w, nvg, "read",     0, px + 16 + bw1, by, bw2, 44, "翻阅", cv.detKey and "info" or "disabled")
        Btn(w, nvg, "take",     0, px + 22 + bw1 + bw2, by, bw3, 44, "撤下", cv.detKey and "primary" or "disabled")
    else
        local halfW = floor((pw - 28) / 2)
        Btn(w, nvg, "backcab", 0, px + 10, by, halfW, 44, "返回展柜", "cream")
        Btn(w, nvg, "putin",   0, px + 18 + halfW, by, pw - 28 - halfW, 44, "放入展柜", cv.detKey and "buy" or "disabled")
    end

    AddHit(w, "panel", 0, px, py, pw, ph)
end

function CabinetModal.Click(kind, idx, cur, hooks)
    local cabId = cur.cabinet or 1
    if kind == "upcab" then
        local ok, msg = State.UpgradeCabinet()
        if ok then
            Audio.Play("order", 0.85)
            hooks.toast("展柜扩容至 " .. State.CabinetCapacity() .. " 席")
            hooks.save()
        else
            hooks.toast(msg or "已满级")
        end
    elseif kind == "slot" then
        local key = State.CabinetSlot(cabId, idx)
        cur.sel = idx
        if key == "" and cache.hasRareInv then
            cur.pickMode = true
            cur.pickSlot = idx
            cur.sel = 1
        end
    elseif kind == "openpick" then
        if not cache.hasRareInv then
            hooks.toast("库存暂无 Q6 孤本，开盒或书市可获")
            return
        end
        cur.pickMode = true
        cur.pickSlot = cur.sel
        cur.sel = 1
    elseif kind == "backcab" then
        cur.pickMode = false
        cur.sel = cur.pickSlot or 1
    elseif kind == "pick" then
        cur.sel = idx
    elseif kind == "putin" then
        local base = ((cur.pickPage or 1) - 1) * 8
        local key = cache.rareList[base + (cur.sel or 1)]
        if not key then
            hooks.toast("请先选中一本孤本")
            return
        end
        local cId, slotOrMsg = State.PlaceInCabinet(key, cabId, cur.pickSlot)
        if cId then
            Audio.Play("book", 0.85)
            cur.pickMode = false
            cur.sel = slotOrMsg or 1
            hooks.toast("已将孤本放进展柜")
            hooks.save()
        else
            hooks.toast(slotOrMsg or "展柜席位已满")
        end
    elseif kind == "take" then
        local removed = State.TakeFromCabinet(cabId, cur.sel or 1)
        if removed then
            Audio.Play("book", 0.7)
            hooks.toast("已撤回库存")
            hooks.save()
        else
            hooks.toast("当前展位为空")
        end
    elseif kind == "read" then
        local key = cache.detKey
        if key and hooks.openReader then
            hooks.openReader(key)
        else
            hooks.toast("请先选中一本孤本")
        end
    end
end

return CabinetModal
