-- ============================================================================
-- MallModal.lua  每日直购书市商城（每日固定 6 本特选名著，按档次与品质明码定价）
--   1. 底栏第 4 槽「商城」直开；第 1 本享 8.5 折每日特惠，其余 5 本按 1.35 倍市场直购
--   2. 无矩形边框大封面网格 + 品质发散背光 + 选中详情栏 + 手动换一批（¥30）
--   3. 严格每帧零堆分配：条目文案、价格标签与选中详情按 State.version / sel 懒缓存
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Theme = require("ui/Theme")

local MallModal = {}

local TC = Theme.C
local floor = math.floor

local BOOK_OPT = { noFx = true, fullBleed = true }
local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_RB  = { bold = true,  alpha = 255 }
local OPT_TAG = { bold = true,  alpha = 255 }

local COL_PLANK_TOP = { 166, 112, 68 }
local COL_PLANK_BOT = { 116, 74, 42 }
local COL_SEL_GLOW  = { 255, 200, 72 }

local REFRESH_BTN_TXT = "换一批 ¥" .. (Config.MALL_REFRESH_COST or 60)

local view = {
    ver = -1,
    dayStr = "第1天书市 · 缺书直购",
    items = {},
    sel = -1,
    detTitle = "",
    detTitleCol = TC.textDk,
    detSub = "",
    detPrice = "",
    detNew = false,
    buyTxt = "直购",
    buyStyle = "disabled",
}
for i = 1, 6 do
    view.items[i] = {
        key = nil, q = 1, price = 0, origPrice = 0, discount = 100, bought = false,
        isNew = false, title = "", priceStr = "¥0",
    }
end

local function SyncMallCache(curSel)
    local raw = State.EnsureMall()
    local d = State.data
    local ver = State.version
    if view.ver ~= ver then
        view.ver = ver
        view.dayStr = "第" .. ((d and d.day) or 1) .. "天书市 · 缺书直购"
        local colMap = d and d.collection
        for i = 1, 6 do
            local dst = view.items[i]
            local src = raw and raw[i]
            if src then
                local t, q = State.BookInfo(src.key)
                dst.key = src.key
                dst.q = q and q.id or 1
                dst.price = src.price
                dst.origPrice = src.origPrice or src.price
                dst.discount = 100
                dst.bought = src.bought == true
                dst.isNew = not (colMap and colMap[src.key] == true)
                dst.title = (t and t.name) or "名著"
                dst.priceStr = "¥" .. src.price
            else
                dst.key = nil
                dst.bought = false
                dst.isNew = false
            end
        end
        view.sel = -1
    end

    local sel = (curSel and curSel >= 1 and curSel <= 6) and curSel or 1
    if view.sel ~= sel then
        view.sel = sel
        local slot = view.items[sel]
        if slot and slot.key then
            local t, q, g = State.BookInfo(slot.key)
            local tier = State.BookTier(t)
            local sellP = State.BookPrice(slot.key)
            local hasCol = d and d.collection and d.collection[slot.key] == true
            view.detTitle = (t and t.name or "名著") .. " · " .. (q and q.full or "平装")
            view.detTitleCol = (q and q.id == 1) and TC.textSub or ((q and q.color) or TC.textDk)
            view.detSub = (tier and tier.name or "典藏") .. " · " .. (g and g.name or "文学") .. " · 售价¥" .. sellP
            view.detNew = not hasCol
            if slot.bought then
                view.detPrice = "今日已购入书库"
                view.buyTxt = "已购买"
                view.buyStyle = "disabled"
            else
                view.detPrice = hasCol and ("已有图鉴 · 直购 ¥" .. slot.price) or ("未收录缺书 · 直购 ¥" .. slot.price)
                if (d and d.coins or 0) >= slot.price then
                    view.buyTxt = "买下 ¥" .. slot.price
                    view.buyStyle = "buy"
                else
                    view.buyTxt = "金币不足"
                    view.buyStyle = "disabled"
                end
            end
        end
    end
end

function MallModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    SyncMallCache(cur.sel)
    local d = State.data
    local ph = 496
    local px, py, pw = Frame(w, nvg, l, ph, "每日书市", true)

    -- 顶部书市日签 + 换一批按钮
    Pix.UiText(nvg, px + 14, py + 34, view.dayStr, 12.5, TC.woodDk, "left", OPT_LB)
    local canRef = (d and d.coins or 0) >= (Config.MALL_REFRESH_COST or 30)
    Btn(w, nvg, "refresh", 0, px + pw - 114, py + 28, 102, 26, REFRESH_BTN_TXT, canRef and "cream" or "disabled")

    -- 3×2 无框大封面陈列架
    local gy = py + 62
    local cw = floor((pw - 24 - 16) / 3)
    local ch = 130
    local rowGap = 10
    Inset(nvg, px + 10, gy - 4, pw - 20, ch * 2 + rowGap + 12)

    -- 双层陈列书架木板
    for r = 0, 1 do
        local sy = gy + r * (ch + rowGap) + 96
        Pix.RectF(nvg, px + 16, sy, pw - 32, 6, COL_PLANK_TOP, floor(225 * (modalAlpha or 1)))
        Pix.RectF(nvg, px + 16, sy + 6, pw - 32, 3, COL_PLANK_BOT, floor(235 * (modalAlpha or 1)))
    end

    local bw, bh = 66, 88
    local curSel = (cur.sel and cur.sel >= 1 and cur.sel <= 6) and cur.sel or 1
    for i = 1, 6 do
        local it = view.items[i]
        if it and it.key then
            local row = (i - 1) // 3
            local col = (i - 1) % 3
            local cx = px + 14 + col * (cw + 8)
            local cy = gy + row * (ch + rowGap)
            local bx = cx + floor((cw - bw) * 0.5)
            local by = cy + 6
            local selected = (i == curSel)

            if selected then
                Pix.Glow(nvg, bx + bw * 0.5, by + bh * 0.5, 52, COL_SEL_GLOW, 115)
                Pix.RectF(nvg, bx - 3, by + bh + 4, bw + 6, 3, TC.amber, 240)
            end
            if not it.bought then
                Theme.BookAura(nvg, bx, by, bw, bh, it.q, 1)
            end
            Sprites.Book3D(nvg, it.key, bx, by, bw, bh, BOOK_OPT)

            if it.isNew and not it.bought then
                local qCol = Pix.Q[it.q] or TC.amberHi
                local nx, ny, nw, nh = bx + bw - 26, by - 4, 30, 14
                if nvgRoundedRect then
                    nvgBeginPath(nvg); nvgRoundedRect(nvg, nx, ny, nw, nh, 5)
                    nvgFillColor(nvg, Pix.rgba(qCol, 248)); nvgFill(nvg)
                else
                    Pix.RectF(nvg, nx, ny, nw, nh, qCol, 248)
                end
                Pix.UiText(nvg, nx + nw * 0.5, ny + 1, "NEW", 9.5, TC.woodDk, "center", OPT_TAG)
            end

            if it.bought then
                Pix.RectF(nvg, bx, by, bw, bh, TC.woodDk, 145)
                Pix.UiText(nvg, bx + bw * 0.5, by + bh * 0.5 - 8, "已购", 13, TC.cream, "center", OPT_CB)
            end

            local pCol = it.bought and TC.textSub or (((d and d.coins or 0) >= it.price) and TC.greenDk or TC.wine)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 106, it.priceStr, 12.5, pCol, "center", OPT_CB)
            AddHit(w, "cell", i, cx, cy, cw, ch)
        end
    end

    -- 底部选中详情卡
    local dy = gy + ch * 2 + rowGap + 14
    Inset(nvg, px + 12, dy, pw - 24, 72)
    Pix.UiText(nvg, px + 22, dy + 8, view.detTitle, 13.5, view.detTitleCol, "left", OPT_LB)
    if view.detNew then
        Pix.UiText(nvg, px + pw - 22, dy + 9, "新图鉴", 11, TC.amberDk, "right", OPT_RB)
    end
    Pix.UiText(nvg, px + 22, dy + 28, view.detSub, 11.5, TC.textSub, "left", OPT_L)
    Pix.UiText(nvg, px + 22, dy + 47, view.detPrice, 12, TC.woodDk, "left", OPT_LB)

    -- 底部操作按钮
    local byBtn = py + ph - 56
    local bw1 = 100
    local bw2 = pw - 24 - bw1 - 8
    Btn(w, nvg, "close", 0, px + 12, byBtn, bw1, 44, "关闭", "cream")
    Btn(w, nvg, "buy", 0, px + 20 + bw1, byBtn, bw2, 44, view.buyTxt, view.buyStyle)
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function MallModal.Click(kind, idx, cur, hooks)
    if kind == "cell" then
        cur.sel = idx
    elseif kind == "refresh" then
        local ok, msg = State.RefreshMall(false)
        if ok then
            Audio.Play("card_flip", 0.75)
            hooks.toast("书市已换新")
            hooks.save()
        else
            hooks.toast(msg or "金币不足")
        end
    elseif kind == "buy" then
        local sel = (cur.sel and cur.sel >= 1 and cur.sel <= 6) and cur.sel or 1
        local ok, res, isNew = State.BuyMallItem(sel)
        if ok and res then
            Audio.Play("order", 0.85)
            local t = State.BookInfo(res.key)
            local tag = isNew and "（收录新图鉴!）" or ""
            hooks.toast("购入《" .. (t and t.name or "名著") .. "》" .. tag)
            hooks.save()
        else
            hooks.toast(res or "购买失败")
        end
    end
end

return MallModal
