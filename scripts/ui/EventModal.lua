-- ============================================================================
-- EventModal.lua  随机事件轻量弹窗（借阅异常 + 营业日突发事件）
--   版面清爽：书封/图标 + 单行精简事由 + 2~3 条处理方案（含明确结果标签）
--   严格每帧零堆分配：通过 Events.GetView() 懒缓存所有渲染文案
-- ============================================================================

local Events  = require("game/Events")
local Audio   = require("game/Audio")
local Pix     = require("render/Pix")
local Sprites = require("render/Sprites")
local Theme   = require("ui/Theme")

local EventModal = {}

local TC = Theme.C

local BOOK_OPT = { noFx = true, fullBleed = true }
local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_RB  = { bold = true,  alpha = 255 }

local COL_CARD_EN  = { 250, 241, 222 }
local COL_CARD_DIS = { 226, 218, 202 }
local COL_TAG_BG   = { 238, 224, 194 }

function EventModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    local ev = Events.GetView()
    if not ev then
        local px, py, pw = Frame(w, nvg, l, 200, "突发事件", true)
        Pix.UiText(nvg, px + pw * 0.5, py + 84, "当前事件已全部处理", 14, TC.textSub, "center", OPT_CB)
        Btn(w, nvg, "close", 0, px + 14, py + 142, pw - 28, 42, "关闭", "cream")
        AddHit(w, "panel", 0, px, py, pw, 200)
        return
    end

    local cnt = ev.choiceCount
    local ph = (cnt >= 3) and 334 or 280
    local px, py, pw = Frame(w, nvg, l, ph, ev.title, true)

    -- 上半部：书封/图标 + 单行摘要
    local topY = py + 34
    Inset(nvg, px + 12, topY, pw - 24, 88)

    local tx = px + 88
    if ev.bookKey then
        Sprites.Book3D(nvg, ev.bookKey, px + 24, topY + 10, 50, 68, BOOK_OPT)
    else
        Theme.Icon(nvg, ev.icon, px + 49, topY + 44, 42)
    end

    Pix.RectF(nvg, tx, topY + 14, 42, 18, COL_TAG_BG, 235)
    Pix.UiText(nvg, tx + 21, topY + 16, ev.badge, 11, TC.amberDk, "center", OPT_CB)
    if ev.bookLine ~= "" then
        Pix.UiText(nvg, tx + 48, topY + 16, ev.bookLine, 11.5, TC.textSub, "left", OPT_L)
    end
    Pix.UiText(nvg, tx, topY + 42, ev.summary, 14, TC.woodDk, "left", OPT_LB)

    -- 下半部：2~3 条处理选项
    local cy0 = topY + 98
    local rowH = 46
    local gap = 8
    for i = 1, cnt do
        local ch = ev.choices[i]
        local ry = cy0 + (i - 1) * (rowH + gap)
        local bgCol = ch.enabled and COL_CARD_EN or COL_CARD_DIS
        local brCol = ch.enabled and TC.amberDk or TC.creamEdge
        if nvgRoundedRect then
            nvgBeginPath(nvg); nvgRoundedRect(nvg, px + 12, ry, pw - 24, rowH, 10)
            nvgFillColor(nvg, Pix.rgba(bgCol, 245)); nvgFill(nvg)
            nvgStrokeWidth(nvg, 1.4)
            nvgStrokeColor(nvg, Pix.rgba(brCol, 210)); nvgStroke(nvg)
        else
            Pix.RectF(nvg, px + 12, ry, pw - 24, rowH, bgCol, 245)
        end
        Pix.UiText(nvg, px + 26, ry + 14, ch.label, 14, ch.enabled and TC.woodDk or TC.textSub, "left", OPT_LB)
        Pix.UiText(nvg, px + pw - 26, ry + 15, ch.hint, 12, ch.enabled and TC.amberDk or TC.textSub, "right", OPT_RB)
        AddHit(w, "choice", i, px + 12, ry, pw - 24, rowH)
    end

    AddHit(w, "panel", 0, px, py, pw, ph)
end

function EventModal.Click(kind, idx, cur, hooks)
    if kind ~= "choice" then return end
    local ok, msg = Events.Resolve(idx)
    if ok then
        Audio.Play("order", 0.8)
        hooks.toast(msg)
        hooks.save()
        if Events.Count() <= 0 then
            hooks.close()
        end
    else
        hooks.toast(msg or "条件不足")
    end
end

return EventModal
