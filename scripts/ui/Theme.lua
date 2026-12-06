-- ============================================================================
-- Theme.lua  V3 精致休闲 UI 统一主题与组件库（胡桃木 + 奶油纸 + 琥珀金 + 酒红）
--   双通路原则：有 2x 平滑贴图时走 Art.Nine/Art.Draw；缺图 / Art.enabled=false 时
--   走 NanoVG 平滑圆角矢量画（绝不退回像素块）。全程每帧零堆分配。
-- ============================================================================

local Art = require("render/Art")
local Pix = require("render/Pix")

local Theme = {}

local floor, sin, cos, min, max, pi = math.floor, math.sin, math.cos, math.min, math.max, math.pi

-- ---------------------------------------------------------------------------
-- Design Tokens (§5.1)
-- ---------------------------------------------------------------------------
local TC = {
    wood      = { 122, 78, 50 },
    woodHi    = { 154, 102, 66 },
    woodDk    = { 74, 46, 30 },
    cream     = { 255, 246, 228 },
    creamDk   = { 238, 218, 184 },
    creamEdge = { 212, 182, 140 },
    amber     = { 255, 185, 56 },
    amberHi   = { 255, 216, 110 },
    amberDk   = { 216, 134, 24 },
    wine      = { 179, 58, 58 },
    wineHi    = { 212, 82, 78 },
    wineDk    = { 132, 34, 34 },
    green     = { 92, 172, 76 },
    greenHi   = { 130, 206, 108 },
    greenDk   = { 54, 118, 42 },
    blue      = { 78, 148, 216 },
    blueHi    = { 120, 186, 244 },
    blueDk    = { 44, 100, 166 },
    disabled  = { 150, 138, 126 },
    disabledDk= { 104, 94, 84 },
    awningRed = { 217, 83, 79 },
    mask      = { 30, 20, 18 },
    shadow    = { 28, 16, 10 },
    textDk    = { 74, 46, 30 },
    textLt    = { 255, 246, 228 },
    textSub   = { 156, 122, 94 },
    textMoney = { 255, 154, 31 },
    skyDay    = { 122, 198, 246 },
    skyEve    = { 244, 144, 86 },
    skyNight  = { 46, 58, 112 },
    goldRim   = { 255, 222, 120 },
    white     = { 255, 255, 255 },
}
Theme.C = TC

-- 圆角 / 尺寸 Token
Theme.R_PANEL = 16
Theme.R_BTN   = 12
Theme.R_SMALL = 8

-- 预分配样式表（严禁在 Render 内新建）
local OPT_TITLE   = { bold = true, outline = TC.woodDk, outlineW = 2, alpha = 255 }
local OPT_BTN_LT  = { bold = true, outline = TC.woodDk, outlineW = 1.6, alpha = 255 }
local OPT_BTN_DK  = { bold = true, alpha = 255 }
local OPT_CHIP    = { bold = true, outline = TC.woodDk, outlineW = 1.4, alpha = 255 }
local OPT_CHIP_DK = { bold = true, alpha = 255 }
local OPT_BADGE   = { bold = true, outline = TC.woodDk, outlineW = 1.5, alpha = 255 }
local OPT_DAY     = { bold = true, outline = TC.woodDk, outlineW = 1.2, alpha = 255 }
local OPT_DAY_DK  = { bold = true, alpha = 255 }
local OPT_NAV_ON  = { bold = true, outline = TC.woodDk, outlineW = 1.2, alpha = 255 }
local OPT_NAV_DK  = { bold = true, alpha = 255 }

local STAMP_RENT_INK = { 34, 84, 168 }
local STAMP_RENT_BG  = { 240, 246, 255 }
local STAMP_SOLD_INK = { 190, 42, 46 }
local STAMP_SOLD_BG  = { 255, 242, 238 }
local STAMP_HOLD_INK = { 154, 96, 32 }
local STAMP_HOLD_BG  = { 255, 246, 224 }
local OPT_STAMP      = { bold = true, alpha = 255 }

-- 品质背光配色与发散光参数（纯高斯弥散 + 线性羽化放射光束，无任何纯色硬框，零堆分配）
local AURA_OUTER = {
    { 134, 142, 154 }, -- 1 盗版灰
    { 44,  186, 78  }, -- 2 二手绿
    { 36,  142, 250 }, -- 3 平装蓝
    { 158, 72,  248 }, -- 4 精装紫
    { 248, 168, 18  }, -- 5 签名金
    { 242, 46,  78  }, -- 6 孤本红
}
local AURA_CORE = {
    { 206, 212, 220 },
    { 156, 246, 164 },
    { 158, 218, 255 },
    { 226, 176, 255 },
    { 255, 240, 148 },
    { 255, 184, 196 },
}
local AURA_FEATHER = { 13, 18, 21, 24, 27, 29 }
local AURA_OUT_A   = { 92, 165, 185, 212, 232, 245 }
local AURA_RAYS    = { 0, 6, 8, 10, 12, 14 }
local AURA_RAY_A   = { 0, 62, 84, 108, 132, 148 }
local AURA_RAY_K   = { 0, 0.72, 0.78, 0.84, 0.90, 0.96 }
Theme.auraTime = 0
local OPT_NAV_OFF = { bold = false, alpha = 220 }
local OPT_TAB_ON  = { bold = true, alpha = 255 }
local OPT_TAB_OFF = { bold = false, alpha = 210 }
local OPT_EMPTY   = { bold = false, alpha = 220 }
local OPT_PRICE   = { bold = true, outline = TC.woodDk, outlineW = 1.2, alpha = 255 }
local OPT_CNT     = { bold = true, alpha = 255 }

local BTN_PAL = {
    orange = { top = TC.amberHi, bot = TC.amber,  lip = TC.amberDk, edge = TC.woodDk, txt = TC.textLt, opt = OPT_BTN_LT },
    green  = { top = TC.greenHi, bot = TC.green,  lip = TC.greenDk, edge = TC.woodDk, txt = TC.textLt, opt = OPT_BTN_LT },
    blue   = { top = TC.blueHi,  bot = TC.blue,   lip = TC.blueDk,  edge = TC.woodDk, txt = TC.textLt, opt = OPT_BTN_LT },
    cream  = { top = TC.cream,   bot = TC.creamDk,lip = TC.creamEdge,edge = TC.wood,  txt = TC.textDk, opt = OPT_BTN_DK },
    danger = { top = TC.wineHi,  bot = TC.wine,   lip = TC.wineDk,  edge = TC.woodDk, txt = TC.textLt, opt = OPT_BTN_LT },
}
local BTN_DISABLED = { top = TC.disabled, bot = TC.disabled, lip = TC.disabledDk, edge = TC.disabledDk, txt = TC.creamDk, opt = OPT_BTN_DK }
local BTN_ART = { orange = "btn_orange", green = "btn_green", blue = "btn_blue", cream = "btn_cream", danger = "btn_orange" }

local CNT_CACHE = {}
for i = 1, 99 do CNT_CACHE[i] = tostring(i) end

-- ---------------------------------------------------------------------------
-- 基础平滑矢量辅助
-- ---------------------------------------------------------------------------
local function RRectFill(nvg, x, y, w, h, r, col, alpha)
    if nvgRoundedRect then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, w, h, r)
        nvgFillColor(nvg, Pix.rgba(col, alpha or 255))
        nvgFill(nvg)
    else
        Pix.RectF(nvg, x, y, w, h, col, alpha or 255)
    end
end

local function RRectGrad(nvg, x, y, w, h, r, topCol, botCol, alpha)
    alpha = alpha or 255
    if nvgRoundedRect and nvgLinearGradient and nvgFillPaint then
        local g = nvgLinearGradient(nvg, x, y, x, y + h, Pix.rgba(topCol, alpha), Pix.rgba(botCol, alpha))
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, w, h, r)
        nvgFillPaint(nvg, g)
        nvgFill(nvg)
    else
        RRectFill(nvg, x, y, w, h, r, botCol, alpha)
    end
end

local function RRectStroke(nvg, x, y, w, h, r, col, sw, alpha)
    if nvgRoundedRect and nvgStroke then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, w, h, r)
        nvgStrokeWidth(nvg, sw or 2)
        nvgStrokeColor(nvg, Pix.rgba(col, alpha or 255))
        nvgStroke(nvg)
    end
end

-- ---------------------------------------------------------------------------
-- 1. 平滑休闲矢量图标（优先 Art.Icon2 贴图，缺图走平滑矢量）
-- ---------------------------------------------------------------------------
function Theme.Icon(nvg, name, cx, cy, size, alpha)
    size = size or 24
    if Art.Icon2(nvg, name, cx, cy, size, alpha) then return end
    local r = size * 0.42
    local a = alpha and floor(alpha * 255 + 0.5) or 255
    if name == "ic_coin" or name == "coin" then
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r); nvgFillColor(nvg, Pix.rgba(TC.amber, a)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r * 0.72); nvgFillColor(nvg, Pix.rgba(TC.amberHi, a)); nvgFill(nvg)
        if nvgStroke then nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r); nvgStrokeWidth(nvg, 1.5); nvgStrokeColor(nvg, Pix.rgba(TC.woodDk, a)); nvgStroke(nvg) end
        RRectFill(nvg, cx - r * 0.14, cy - r * 0.42, r * 0.28, r * 0.84, 1, TC.amberDk, a)
    elseif name == "ic_rep" or name == "heart" then
        nvgBeginPath(nvg); nvgCircle(nvg, cx - r * 0.42, cy - r * 0.18, r * 0.48); nvgFillColor(nvg, Pix.rgba(TC.wineHi, a)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, cx + r * 0.42, cy - r * 0.18, r * 0.48); nvgFillColor(nvg, Pix.rgba(TC.wineHi, a)); nvgFill(nvg)
        Pix.Tri(nvg, cx - r * 0.88, cy - r * 0.05, cx + r * 0.88, cy - r * 0.05, cx, cy + r * 0.88, TC.wineHi, a)
    elseif name == "ic_books" or name == "books" then
        RRectFill(nvg, cx - r * 0.85, cy - r * 0.65, r * 0.52, r * 1.3, 2, TC.wineHi, a)
        RRectFill(nvg, cx - r * 0.26, cy - r * 0.82, r * 0.52, r * 1.47, 2, TC.blue, a)
        RRectFill(nvg, cx + r * 0.33, cy - r * 0.52, r * 0.52, r * 1.17, 2, TC.green, a)
        RRectFill(nvg, cx - r, cy + r * 0.62, r * 2, r * 0.24, 2, TC.wood, a)
    elseif name == "ic_upgrade" or name == "up" or name == "ic_expand" then
        Pix.Tri(nvg, cx, cy - r * 0.85, cx + r * 0.8, cy + r * 0.05, cx - r * 0.8, cy + r * 0.05, TC.green, a)
        RRectFill(nvg, cx - r * 0.34, cy - r * 0.02, r * 0.68, r * 0.86, 3, TC.greenHi, a)
    elseif name == "ic_box" or name == "box" then
        RRectGrad(nvg, cx - r * 0.84, cy - r * 0.42, r * 1.68, r * 1.24, 4, TC.amberHi, TC.amber, a)
        RRectFill(nvg, cx - r * 0.94, cy - r * 0.66, r * 1.88, r * 0.38, 3, TC.wood, a)
        RRectFill(nvg, cx - r * 0.16, cy - r * 0.66, r * 0.32, r * 1.48, 1, TC.wine, a)
    elseif name == "ic_orders" or name == "ic_report" or name == "book_open" then
        RRectFill(nvg, cx - r * 0.72, cy - r * 0.85, r * 1.44, r * 1.7, 4, TC.cream, a)
        RRectStroke(nvg, cx - r * 0.72, cy - r * 0.85, r * 1.44, r * 1.7, 4, TC.wood, 1.5, a)
        RRectFill(nvg, cx - r * 0.44, cy - r * 0.45, r * 0.88, r * 0.18, 1, TC.amberDk, a)
        RRectFill(nvg, cx - r * 0.44, cy - r * 0.05, r * 0.78, r * 0.16, 1, TC.textSub, a)
        RRectFill(nvg, cx - r * 0.44, cy + r * 0.32, r * 0.62, r * 0.16, 1, TC.textSub, a)
    elseif name == "ic_more" or name == "gear" then
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r * 0.82); nvgFillColor(nvg, Pix.rgba(TC.wood, a)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r * 0.36); nvgFillColor(nvg, Pix.rgba(TC.cream, a)); nvgFill(nvg)
        RRectFill(nvg, cx - r * 0.18, cy - r, r * 0.36, r * 2, 2, TC.wood, a)
        RRectFill(nvg, cx - r, cy - r * 0.18, r * 2, r * 0.36, 2, TC.wood, a)
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r * 0.34); nvgFillColor(nvg, Pix.rgba(TC.cream, a)); nvgFill(nvg)
    elseif name == "ic_star" or name == "star" or name == "ic_cabinet" then
        Pix.Tri(nvg, cx, cy - r, cx + r * 0.38, cy + r * 0.35, cx - r * 0.38, cy + r * 0.35, TC.amber, a)
        Pix.Tri(nvg, cx - r * 0.88, cy - r * 0.25, cx + r * 0.88, cy - r * 0.25, cx, cy + r * 0.7, TC.amberHi, a)
    else
        RRectGrad(nvg, cx - r * 0.72, cy - r * 0.72, r * 1.44, r * 1.44, 5, TC.woodHi, TC.wood, a)
        RRectStroke(nvg, cx - r * 0.72, cy - r * 0.72, r * 1.44, r * 1.44, 5, TC.woodDk, 1.5, a)
    end
end

-- ---------------------------------------------------------------------------
-- 2. 弹窗统一组件（Panel / Ribbon / Inset / Slot / Button / CloseBtn / TabMark / BadgeRed / EmptyState）
-- ---------------------------------------------------------------------------
function Theme.Panel(nvg, x, y, w, h, alpha)
    alpha = alpha or 1
    local a = floor(alpha * 255 + 0.5)
    -- 两层柔和投影
    RRectFill(nvg, x + 2, y + 6, w, h, Theme.R_PANEL, TC.shadow, floor(48 * alpha))
    RRectFill(nvg, x + 1, y + 4, w, h, Theme.R_PANEL, TC.shadow, floor(72 * alpha))
    if Art.Nine(nvg, "pop_panel", x, y, w, h, alpha) then return end
    -- 胡桃木外框 + 奶油内纸
    RRectGrad(nvg, x, y, w, h, Theme.R_PANEL, TC.woodHi, TC.wood, a)
    RRectStroke(nvg, x, y, w, h, Theme.R_PANEL, TC.woodDk, 2, a)
    local pad = 7
    RRectGrad(nvg, x + pad, y + pad, w - pad * 2, h - pad * 2, Theme.R_PANEL - 4, TC.cream, TC.creamDk, a)
    RRectStroke(nvg, x + pad, y + pad, w - pad * 2, h - pad * 2, Theme.R_PANEL - 4, TC.creamEdge, 1.2, a)
end

function Theme.Ribbon(nvg, cx, y, w, h, title, alpha)
    alpha = alpha or 1
    local a = floor(alpha * 255 + 0.5)
    local rx = cx - w * 0.5
    if not Art.Nine(nvg, "pop_ribbon", rx, y, w, h, alpha) then
        -- 飘带两侧折角与主体
        RRectFill(nvg, rx - 4, y + 4, 14, h - 4, 4, TC.wineDk, a)
        RRectFill(nvg, rx + w - 10, y + 4, 14, h - 4, 4, TC.wineDk, a)
        RRectGrad(nvg, rx, y, w, h, 12, TC.wineHi, TC.wine, a)
        RRectStroke(nvg, rx, y, w, h, 12, TC.woodDk, 2, a)
        RRectFill(nvg, rx + 8, y + 2, w - 16, 3, 1.5, TC.amberHi, floor(110 * alpha))
    end
    if title and title ~= "" then
        OPT_TITLE.alpha = a
        Pix.UiText(nvg, cx, y + h * 0.5 - 13, title, 21, TC.textLt, "center", OPT_TITLE)
    end
end

function Theme.Inset(nvg, x, y, w, h, alpha)
    alpha = alpha or 1
    if Art.Nine(nvg, "pop_inset", x, y, w, h, alpha) then return end
    local a = floor(alpha * 255 + 0.5)
    RRectGrad(nvg, x, y, w, h, 10, TC.creamDk, TC.cream, floor(225 * alpha))
    RRectStroke(nvg, x, y, w, h, 10, TC.creamEdge, 1.5, a)
end

function Theme.Slot(nvg, x, y, w, h, selected, alpha)
    alpha = alpha or 1
    local artName = selected and "slot_sel" or "slot"
    if Art.Nine(nvg, artName, x, y, w, h, alpha) then return end
    local a = floor(alpha * 255 + 0.5)
    if selected then
        RRectGrad(nvg, x, y, w, h, 10, TC.cream, TC.creamDk, a)
        RRectStroke(nvg, x, y, w, h, 10, TC.amber, 2.5, a)
    else
        RRectGrad(nvg, x, y, w, h, 10, TC.cream, TC.creamDk, floor(235 * alpha))
        RRectStroke(nvg, x, y, w, h, 10, TC.creamEdge, 1.2, a)
    end
end

function Theme.Button(nvg, x, y, w, h, kind, label, pressed, disabled, iconName, alpha)
    alpha = alpha or 1
    local a = floor(alpha * 255 + 0.5)
    local lip = 3
    local dy = (pressed and not disabled) and lip or 0
    local pal = disabled and BTN_DISABLED or (BTN_PAL[kind or "orange"] or BTN_PAL.orange)
    local artName = (not disabled) and BTN_ART[kind or "orange"]

    if artName and Art.Nine(nvg, artName, x, y + dy, w, h - dy, alpha) then
        -- 2x 按钮贴图绘制完成
    else
        -- 底座厚度 + 按钮本体
        RRectFill(nvg, x, y + lip, w, h - lip, Theme.R_BTN, pal.lip, a)
        RRectGrad(nvg, x, y + dy, w, h - lip, Theme.R_BTN, pal.top, pal.bot, a)
        RRectFill(nvg, x + 4, y + 2 + dy, w - 8, max(2, (h - lip) * 0.16), 3, TC.white, floor(65 * alpha))
        RRectStroke(nvg, x, y + dy, w, h - lip, Theme.R_BTN, pal.edge, 1.8, a)
    end

    if label and label ~= "" then
        local fs = (h >= 38) and 15 or 13
        local cy = y + dy + (h - lip) * 0.5
        pal.opt.alpha = a
        if iconName then
            local isz = floor(min(18, h * 0.48))
            local tw = Pix.TextWidth(label, fs, true, true)
            local sx = x + (w - isz - 4 - tw) * 0.5
            Theme.Icon(nvg, iconName, sx + isz * 0.5, cy, isz, alpha)
            Pix.UiText(nvg, sx + isz + 4, cy - fs * 0.52, label, fs, pal.txt, "left", pal.opt)
        else
            Pix.UiText(nvg, x + w * 0.5, cy - fs * 0.52, label, fs, pal.txt, "center", pal.opt)
        end
    end
end

function Theme.CloseBtn(nvg, cx, cy, r, pressed, alpha)
    alpha = alpha or 1
    local a = floor(alpha * 255 + 0.5)
    local dy = pressed and 2 or 0
    if Art.Draw(nvg, "btn_close", cx - r, cy - r + dy, r * 2, r * 2, alpha) then return end
    nvgBeginPath(nvg); nvgCircle(nvg, cx, cy + 2, r); nvgFillColor(nvg, Pix.rgba(TC.wineDk, a)); nvgFill(nvg)
    nvgBeginPath(nvg); nvgCircle(nvg, cx, cy + dy, r); nvgFillColor(nvg, Pix.rgba(TC.wine, a)); nvgFill(nvg)
    if nvgStroke then
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy + dy, r); nvgStrokeWidth(nvg, 2); nvgStrokeColor(nvg, Pix.rgba(TC.cream, a)); nvgStroke(nvg)
        local d = r * 0.38
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - d, cy + dy - d); nvgLineTo(nvg, cx + d, cy + dy + d)
        nvgMoveTo(nvg, cx + d, cy + dy - d); nvgLineTo(nvg, cx - d, cy + dy + d)
        nvgStrokeWidth(nvg, 2.5); nvgStrokeColor(nvg, Pix.rgba(TC.cream, a)); nvgStroke(nvg)
    end
end

function Theme.TabMark(nvg, x, y, w, h, label, active, alpha)
    alpha = alpha or 1
    local a = floor(alpha * 255 + 0.5)
    local r = min(9, floor(h * 0.36))
    local fs = (h <= 23) and 11 or 13
    if active then
        RRectGrad(nvg, x, y, w, h, r, TC.amberHi, TC.amber, a)
        RRectFill(nvg, x + 2, y + 1, max(2, w - 4), max(2, h * 0.36), max(2, r - 2), TC.white, floor(55 * alpha))
        RRectStroke(nvg, x, y, w, h, r, TC.woodDk, 1.5, a)
        OPT_TAB_ON.alpha = a
        Pix.UiText(nvg, x + w * 0.5, y + h * 0.5 - fs * 0.52, label, fs, TC.textDk, "center", OPT_TAB_ON)
    else
        RRectFill(nvg, x, y + 1, w, h - 2, r, TC.wood, floor(175 * alpha))
        RRectStroke(nvg, x, y + 1, w, h - 2, r, TC.woodDk, 1.0, floor(120 * alpha))
        OPT_TAB_OFF.alpha = floor(232 * alpha)
        Pix.UiText(nvg, x + w * 0.5, y + h * 0.5 - fs * 0.52, label, fs, TC.cream, "center", OPT_TAB_OFF)
    end
end

function Theme.BadgeRed(nvg, cx, cy, count, alpha)
    alpha = alpha or 1
    local a = floor(alpha * 255 + 0.5)
    local hasNum = count and count > 0
    local r = hasNum and 8 or 5
    if not Art.Draw(nvg, "badge_red", cx - r, cy - r, r * 2, r * 2, alpha) then
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r + 1.2); nvgFillColor(nvg, Pix.rgba(TC.cream, a)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy, r); nvgFillColor(nvg, Pix.rgba(TC.wine, a)); nvgFill(nvg)
    end
    if hasNum then
        local txt = (count > 99) and "99+" or CNT_CACHE[count]
        OPT_CNT.alpha = a
        Pix.UiText(nvg, cx, cy - 5, txt, 10, TC.white, "center", OPT_CNT)
    end
end

function Theme.EmptyState(nvg, cx, cy, iconName, msg, alpha)
    alpha = alpha or 1
    Theme.Icon(nvg, iconName or "ic_books", cx, cy - 22, 52, alpha * 0.9)
    OPT_EMPTY.alpha = floor(215 * alpha)
    Pix.UiText(nvg, cx, cy + 16, msg or "暂无内容", 14, TC.textSub, "center", OPT_EMPTY)
end

-- ---------------------------------------------------------------------------
-- 3. 顶部栏（方案 B 暖阳橡木缝线横梁 + 红金月桂星级徽章 + 奶油纸芯片 + 拱窗天色盘）
-- ---------------------------------------------------------------------------
function Theme.HudBar(nvg, x, y, w, h, _t)
    if Art.Nine(nvg, "hud_bar", x, y, w, h, 1) then return end
    RRectGrad(nvg, x, y, w, h, 0, TC.woodHi, TC.wood, 255)
    Pix.RectF(nvg, x, y + h - 2, w, 2, TC.woodDk, 200)
end

function Theme.HudBadge(nvg, cx, cy, r, lvStr, xpFrac, pulseT, canPromote)
    local sc = (pulseT and pulseT > 0) and (1 + 0.14 * sin(pulseT * 10)) or 1
    nvgSave(nvg)
    nvgTranslate(nvg, cx, cy)
    nvgScale(nvg, sc, sc)
    if canPromote or (pulseT and pulseT > 0) then
        Pix.Glow(nvg, 0, 0, r * 1.55, TC.amberHi, canPromote and 155 or 135)
    end
    local br = r + 3
    if not Art.Draw(nvg, "hud_badge", -br, -br, br * 2, br * 2) then
        nvgBeginPath(nvg); nvgCircle(nvg, 0, 1.5, r); nvgFillColor(nvg, Pix.rgba(TC.woodDk, 220)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, 0, 0, r - 1); nvgFillColor(nvg, Pix.rgba(TC.amber, 255)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, 0, 0, r - 3.5); nvgFillColor(nvg, Pix.rgba(TC.wine, 255)); nvgFill(nvg)
    end
    -- 外圈星级达标进度弧
    if nvgArc and nvgStroke then
        nvgBeginPath(nvg)
        nvgArc(nvg, 0, 0, r - 2.5, -pi * 0.5, -pi * 0.5 + pi * 2 * max(0.03, min(1, xpFrac or 0)), NVG_CW)
        nvgStrokeWidth(nvg, 2.2)
        nvgStrokeColor(nvg, Pix.rgba(canPromote and TC.amberHi or TC.goldRim, 235))
        nvgStroke(nvg)
    end
    Pix.UiText(nvg, 0, -7, lvStr, 12.5, TC.cream, "center", OPT_BADGE)
    nvgRestore(nvg)
    if canPromote then
        Theme.BadgeRed(nvg, cx + r - 2, cy - r + 4, nil)
    end
end

function Theme.HudChip(nvg, x, y, w, h, iconName, text, showPlus, scale, valCol)
    scale = scale or 1
    local cx, cy = x + w * 0.5, y + h * 0.5
    nvgSave(nvg)
    nvgTranslate(nvg, cx, cy)
    nvgScale(nvg, scale, scale)
    nvgTranslate(nvg, -cx, -cy)
    if not Art.Nine(nvg, "hud_chip", x, y, w, h, 1) then
        RRectFill(nvg, x, y + 1.5, w, h, h * 0.5, TC.woodDk, 90)
        RRectFill(nvg, x, y, w, h, h * 0.5, TC.cream, 248)
        RRectFill(nvg, x + 2, y + 2, w - 4, h - 4, h * 0.5 - 2, TC.creamDk, 60)
    end
    Theme.Icon(nvg, iconName, x + 7, y + h * 0.5, 22)
    local rightPad = showPlus and 18 or 6
    Pix.UiText(nvg, x + (w - rightPad + 16) * 0.5, y + h * 0.5 - 7.5, text, 13.5, valCol or TC.textDk, "center", OPT_CHIP_DK)
    if showPlus then
        local px = x + w - 10
        local py = y + h * 0.5
        nvgBeginPath(nvg); nvgCircle(nvg, px, py, 7.2); nvgFillColor(nvg, Pix.rgba(TC.green, 255)); nvgFill(nvg)
        RRectFill(nvg, px - 3.6, py - 1, 7.2, 2, 1, TC.white, 255)
        RRectFill(nvg, px - 1, py - 3.6, 2, 7.2, 1, TC.white, 255)
    end
    nvgRestore(nvg)
end

function Theme.SkyDial(nvg, cx, cy, r, dayFrac, dayStr)
    dayFrac = max(0, min(1, dayFrac or 0))
    -- 方案 B 暖阳拱窗天色盘（温润木框拱门 + 蓝天晴日弧窗 + 浅奶油天数铭牌）
    local skyCol = (dayFrac < 0.72) and TC.skyDay or ((dayFrac < 0.88) and TC.skyEve or TC.skyNight)
    RRectFill(nvg, cx - r - 1, cy - r - 1, r * 2 + 2, r + 4, r, TC.wood, 245)
    RRectFill(nvg, cx - r + 1.5, cy - r + 1.5, (r - 1.5) * 2, r + 1, r - 1.5, skyCol, 245)
    -- 太阳 / 月亮沿弧线移动
    local ang = pi + dayFrac * pi
    local sx = cx + cos(ang) * (r * 0.56)
    local sy = cy + sin(ang) * (r * 0.56)
    if dayFrac >= 0.88 or not Art.Icon2(nvg, "ic_sun", sx, sy, 11) then
        local orbCol = (dayFrac < 0.88) and TC.amberHi or TC.cream
        nvgBeginPath(nvg); nvgCircle(nvg, sx, sy, 3.2); nvgFillColor(nvg, Pix.rgba(orbCol, 255)); nvgFill(nvg)
    end
    -- 拱窗底座奶油纸条（柔和木底边，零黑线）
    RRectFill(nvg, cx - r - 4, cy - 0.5, r * 2 + 8, 15, 7, TC.wood, 235)
    RRectFill(nvg, cx - r - 3, cy + 0.5, r * 2 + 6, 13, 6, TC.cream, 250)
    Pix.UiText(nvg, cx, cy + 1, dayStr, 10.5, TC.textDk, "center", OPT_DAY_DK)
end

-- ---------------------------------------------------------------------------
-- 4. 底部 5 槽导航栏（方案 B 蜂蜜橡木底座 + 紧凑图标文案锁合 + 金桂开盲盒主钮）
-- ---------------------------------------------------------------------------
function Theme.NavBar(nvg, x, y, w, h)
    if Art.Nine(nvg, "nav_bar", x, y - 4, w, h + 4, 1) then return end
    RRectGrad(nvg, x, y, w, h, 0, TC.woodHi, TC.woodDk, 255)
    Pix.RectF(nvg, x, y, w, 3, TC.amber, 140)
end

function Theme.NavTab(nvg, x, y, w, h, iconName, label, active, badgeCount, lift)
    lift = lift or 0
    if active then
        if not Art.Nine(nvg, "nav_tab_on", x + 3, y + 3, w - 6, h - 6, 1) then
            RRectFill(nvg, x + 3, y + 3, w - 6, h - 6, 12, TC.amberHi, 220)
        end
    end
    local cx = x + w * 0.5
    local isz = active and 27 or 24
    local iy = y + 21 - lift * 3
    Theme.Icon(nvg, iconName, cx, iy, isz, active and 1 or 0.94)
    local txtCol = active and TC.woodDk or TC.cream
    Pix.UiText(nvg, cx, y + 36, label, 11, txtCol, "center", active and OPT_NAV_DK or OPT_NAV_ON)
    if badgeCount then
        Theme.BadgeRed(nvg, cx + 13, iy - 9, (type(badgeCount) == "number") and badgeCount or nil)
    end
end

function Theme.NavCenter(nvg, cx, cy, r, priceTxt, canAfford, bouncePhase)
    local by = (canAfford and bouncePhase and bouncePhase > 0) and (-sin(bouncePhase * pi) * 4) or 0
    if canAfford then
        local breathe = 105 + floor(70 * (0.5 + 0.5 * sin((bouncePhase or 0) * 3)))
        Pix.Glow(nvg, cx, cy + by, r * 1.4, TC.amber, breathe)
    end
    local mr = r + 2
    if not Art.Draw(nvg, "nav_center", cx - mr, cy - mr + by, mr * 2, mr * 2) then
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy + 3 + by, r); nvgFillColor(nvg, Pix.rgba(TC.amberDk, 255)); nvgFill(nvg)
        nvgBeginPath(nvg); nvgCircle(nvg, cx, cy + by, r - 1); nvgFillColor(nvg, Pix.rgba(TC.amber, 255)); nvgFill(nvg)
    end
    Theme.Icon(nvg, "ic_box", cx, cy + by - 2, 31)
    if priceTxt and priceTxt ~= "" then
        local pw = Pix.TextWidth(priceTxt, 10.5, true, true) + 12
        RRectFill(nvg, cx - pw * 0.5, cy + r - 12, pw, 15, 7.5, TC.wine, 245)
        Pix.UiText(nvg, cx, cy + r - 11, priceTxt, 10.5, TC.textLt, "center", OPT_PRICE)
    end
end

-- 高斯弥散盒形光晕（先用真高斯盒渐变，缺省退化为双层径向光晕）
local function BoxGlow(nvg, gx, gy, gw, gh, r, f, col, alpha)
    if gw <= 0 or gh <= 0 or alpha <= 0 then return end
    local boxFn = nvgBoxGradientGaussian or nvgBoxGradient
    if boxFn and nvgFillPaint then
        local pad = f * 1.4
        local paint = boxFn(nvg, gx, gy, gw, gh, r, f, Pix.rgba(col, alpha), Pix.rgba(col, 0))
        nvgBeginPath(nvg)
        nvgRect(nvg, gx - pad, gy - pad, gw + pad * 2, gh + pad * 2)
        nvgFillPaint(nvg, paint)
        nvgFill(nvg)
    else
        Pix.Glow(nvg, gx + gw * 0.5, gy + gh * 0.5, max(gw, gh) * 0.72 + f, col, floor(alpha * 0.65 + 0.5))
    end
end

-- 单道羽化放射光束（外宽柔鞘 + 内亮束芯，末端自然消散至 alpha = 0）
local function DrawSoftRay(nvg, cx, cy, ang, len, halfAng, col, alpha)
    if len <= 1 or alpha <= 0 then return end
    local cs, sn = cos(ang), sin(ang)
    local tx, ty = cx + cs * len, cy + sn * len
    if nvgLinearGradient and nvgFillPaint then
        local aSheath = floor(alpha * 0.44 + 0.5)
        if aSheath > 0 then
            local ha1 = halfAng * 1.9
            local paint1 = nvgLinearGradient(nvg, cx, cy, tx, ty, Pix.rgba(col, aSheath), Pix.rgba(col, 0))
            nvgBeginPath(nvg)
            nvgMoveTo(nvg, cx, cy)
            nvgLineTo(nvg, cx + cos(ang - ha1) * len, cy + sin(ang - ha1) * len)
            nvgLineTo(nvg, cx + cos(ang + ha1) * len, cy + sin(ang + ha1) * len)
            nvgClosePath(nvg)
            nvgFillPaint(nvg, paint1)
            nvgFill(nvg)
        end
        local ha2 = halfAng * 0.75
        local paint2 = nvgLinearGradient(nvg, cx, cy, tx, ty, Pix.rgba(col, alpha), Pix.rgba(col, 0))
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy)
        nvgLineTo(nvg, cx + cos(ang - ha2) * len, cy + sin(ang - ha2) * len)
        nvgLineTo(nvg, cx + cos(ang + ha2) * len, cy + sin(ang + ha2) * len)
        nvgClosePath(nvg)
        nvgFillPaint(nvg, paint2)
        nvgFill(nvg)
    end
end

-- 柔光光斑（中心最亮、向外平滑渐隐，替代硬边三角形星）
local function DrawSoftMote(nvg, cx, cy, r, col, alpha)
    if r <= 0.5 or alpha <= 0 then return end
    Pix.Glow(nvg, cx, cy, r, col, alpha)
    if nvgLinearGradient and nvgFillPaint then
        local sl = r * 1.35
        local sw = max(0.8, r * 0.14)
        local p = nvgLinearGradient(nvg, cx - sl, cy, cx + sl, cy, Pix.rgba(col, 0), Pix.rgba(col, alpha))
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - sl, cy)
        nvgLineTo(nvg, cx, cy - sw)
        nvgLineTo(nvg, cx + sl, cy)
        nvgLineTo(nvg, cx, cy + sw)
        nvgClosePath(nvg)
        nvgFillPaint(nvg, p)
        nvgFill(nvg)
    end
end

-- 书本背面纯发散品质背光（高斯羽化弥散 + 放射光束 + 内缘溢光，彻底无边框感，零堆分配）
function Theme.BookAura(nvg, bx, by, bw, bh, qId, selected, locked)
    local q = min(6, max(1, floor(qId or 1)))
    local outer = AURA_OUTER[q] or AURA_OUTER[1]
    local core  = AURA_CORE[q]  or AURA_CORE[1]
    local rbCol = (q == 6 and not locked) and Pix.Rainbow(Theme.auraTime * 0.35) or nil
    local glowCol = rbCol or outer

    local pulse = (q >= 4 and not locked) and (0.90 + 0.10 * sin(Theme.auraTime * 2.8)) or 1.0
    local selMul = selected and 1.22 or 1.0
    local cx, cy = bx + bw * 0.5, by + bh * 0.5
    local maxDim = max(bw, bh)

    if locked then
        -- 未解锁图鉴：柔和弥散薄雾，无放射线、无硬边框
        local lf = max(10, floor(AURA_FEATHER[q] * 0.78 + 0.5))
        local la = min(145, floor(AURA_OUT_A[q] * 0.45 * selMul + 0.5))
        BoxGlow(nvg, bx + 2, by + 2, max(4, bw - 4), max(4, bh - 4), 6, lf, outer, la)
        Pix.Glow(nvg, cx, cy, maxDim * 0.74, outer, floor(la * 0.58 + 0.5))
        if selected then
            BoxGlow(nvg, bx + 1, by + 1, max(4, bw - 2), max(4, bh - 2), 6, 13, TC.amberHi, 155)
        end
        return
    end

    -- 1. 广域高斯柔光晕（顺着书本四边自然衰减至 0，毫无锯齿或涂色边）
    local feather = AURA_FEATHER[q] * (selected and 1.18 or 1.0)
    local aOuter = min(250, floor(AURA_OUT_A[q] * pulse * selMul + 0.5))
    BoxGlow(nvg, bx + 2, by + 2, max(4, bw - 4), max(4, bh - 4), 6, feather, glowCol, aOuter)

    -- 2. 中央圆形扩散光晕（消除矩形感，形成柔和环境光瀑）
    local rad = maxDim * ((q >= 5) and 0.92 or ((q >= 3) and 0.84 or 0.76))
    local aRad = min(210, floor((58 + q * 16) * pulse * selMul + 0.5))
    Pix.Glow(nvg, cx, cy, rad, glowCol, aRad)

    -- 3. 发散放射光束（2 级及以上从书后向外射出渐隐光线）
    local nRays = AURA_RAYS[q] or 0
    if nRays > 0 then
        local rayLenBase = maxDim * (AURA_RAY_K[q] or 0.78) * (selected and 1.10 or 1.0)
        local aRay = min(215, floor((AURA_RAY_A[q] or 64) * pulse * selMul + 0.5))
        local baseAng = Theme.auraTime * ((q >= 5) and 0.24 or 0.14)
        local step = (pi * 2) / nRays
        local halfAng = 0.08 + q * 0.010
        for r = 1, nRays do
            local ang = baseAng + (r - 1) * step
            local len = rayLenBase * ((r % 2 == 1) and 1.0 or 0.80)
            local rCol = (q == 6 and (r % 2 == 0)) and Pix.Rainbow(Theme.auraTime * 0.35 + r * 0.08) or outer
            DrawSoftRay(nvg, cx, cy, ang, len, halfAng, rCol, aRay)
        end
    end

    -- 4. 近边高亮溢光（Additive 高斯内缘光，3 级起营造"从书背透出的炽亮边缘"）
    if q >= 3 then
        local aCore = min(230, floor((96 + q * 22) * pulse * selMul + 0.5))
        Pix.BeginAdditive(nvg)
        BoxGlow(nvg, bx + 1, by + 1, max(4, bw - 2), max(4, bh - 2), 4, 9, core, aCore)
        Pix.EndAdditive(nvg)
    end

    -- 5. 选中态暖金溢光（无描边线条，仅加一层高亮暖金弥散光）
    if selected then
        Pix.BeginAdditive(nvg)
        BoxGlow(nvg, bx + 1, by + 1, max(4, bw - 2), max(4, bh - 2), 5, 13, TC.amberHi, 175)
        Pix.EndAdditive(nvg)
    end

    -- 6. 签名(5) / 孤本(6) 轻柔光斑点缀（柔化边角光尘）
    if q >= 5 then
        local spA = min(240, floor((165 + 65 * sin(Theme.auraTime * 4.0)) + 0.5))
        local sr = max(4.5, min(bw, bh) * 0.11)
        DrawSoftMote(nvg, bx + bw + 1, by + 5, sr, core, spA)
        DrawSoftMote(nvg, bx - 1, by + bh - 6, sr * 0.85, glowCol, floor(spA * 0.85))
        if q == 6 then
            DrawSoftMote(nvg, bx + 5, by - 1, sr * 0.80, TC.goldRim, spA)
        end
    end
end

-- 程序化图书管理员油墨印章（已借走 / 已买走 / 结账中 · 印框与文字同矩阵等角旋转）
function Theme.BookStamp(nvg, cx, cy, w, h, kind, alpha)
    alpha = alpha or 1
    local ink, bg, label, ang
    if kind == "rented" then
        ink, bg, label, ang = STAMP_RENT_INK, STAMP_RENT_BG, "已借走", -0.14
    elseif kind == "sold" then
        ink, bg, label, ang = STAMP_SOLD_INK, STAMP_SOLD_BG, "已买走", 0.11
    else
        ink, bg, label, ang = STAMP_HOLD_INK, STAMP_HOLD_BG, "结账中", -0.05
    end

    local sw = min(70, max(44, floor(w * 0.86)))
    local sh = min(24, max(18, floor(h * 0.27)))
    local fs = (sh >= 21) and 11.5 or 10.5
    local aBg = floor(232 * alpha + 0.5)
    local aInk = floor(245 * alpha + 0.5)
    OPT_STAMP.alpha = aInk

    nvgSave(nvg)
    nvgTranslate(nvg, cx, cy)
    if nvgRotate then nvgRotate(nvg, ang) end

    -- 印泥衬底（微透半哑光纸印效果，确保任何封面底色上文字清晰）
    RRectFill(nvg, -sw * 0.5, -sh * 0.5, sw, sh, 4, bg, aBg)
    -- 外粗印框 + 内细双框（传统馆藏章造型）
    RRectStroke(nvg, -sw * 0.5, -sh * 0.5, sw, sh, 4, ink, 2.0, aInk)
    RRectStroke(nvg, -sw * 0.5 + 2.5, -sh * 0.5 + 2.5, sw - 5, sh - 5, 2.5, ink, 0.9, floor(180 * alpha))
    -- 两侧对称小星点装饰
    local dx = sw * 0.5 - 6
    Pix.RectF(nvg, -dx, -1, 2, 2, ink, aInk)
    Pix.RectF(nvg, dx - 2, -1, 2, 2, ink, aInk)
    Pix.UiText(nvg, 0, -fs * 0.56, label, fs, ink, "center", OPT_STAMP)

    nvgRestore(nvg)
    OPT_STAMP.alpha = 255
end

return Theme
