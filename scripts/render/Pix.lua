-- ============================================================================
-- Pix.lua  像素风绘制工具（NanoVG）
--   美术定调「暖灯旧书店」：深木框 + 米黄纸面 + 琥珀灯光，品质色（灰/褐/蓝/紫/金）只用在书上
--   约定：UI 基准像素 = 美术像素（main.lua 把 UI.Scale 设成整数倍），坐标全部取整保证锐利
--   颜色对象按 (色表, alpha) 缓存，渲染时不分配 NVGcolor
--   参数非法时运行期兜底成洋红色（不崩），测试期 Pix.strict = true 直接报错
-- ============================================================================

local Pix = {}
local Art = require("render/Art")
local Config = require("game/Config")
Pix.strict = false

local floor = math.floor

-- ---------------------------------------------------------------- 调色板
Pix.C = {
    ink      = { 30, 20, 18 },
    wood0    = { 52, 33, 26 },
    wood1    = { 84, 54, 38 },
    wood2    = { 122, 78, 50 },
    wood3    = { 162, 108, 66 },
    wood4    = { 204, 150, 96 },
    paper    = { 246, 232, 200 },
    paperDk  = { 222, 198, 152 },
    paperLo  = { 196, 166, 120 },
    cream    = { 255, 247, 226 },
    text     = { 250, 240, 220 },
    textDk   = { 70, 44, 30 },
    dim      = { 176, 150, 124 },
    amber    = { 255, 198, 92 },
    amberDk  = { 214, 130, 52 },
    green    = { 120, 200, 96 },
    greenDk  = { 60, 132, 70 },
    red      = { 226, 80, 64 },
    blue     = { 104, 170, 240 },
    purple   = { 184, 112, 246 },
    gold     = { 255, 206, 64 },
    goldHi   = { 255, 244, 170 },
    teal     = { 82, 178, 166 },
    tealDk   = { 44, 120, 116 },
    white    = { 255, 255, 255 },
    black    = { 0, 0, 0 },
    gray     = { 150, 146, 140 },
    floorA   = { 190, 138, 90 },
    floorB   = { 176, 126, 82 },
    floorLn  = { 142, 96, 62 },
    rug      = { 156, 64, 60 },
    rugHi    = { 196, 92, 74 },
    rugEdge  = { 228, 182, 98 },
    leaf     = { 100, 172, 86 },
    leafDk   = { 58, 122, 66 },
    pot      = { 200, 106, 64 },
    potDk    = { 150, 72, 46 },
    glass    = { 206, 238, 246 },
    metal    = { 156, 162, 172 },
    metalDk  = { 88, 92, 106 },
    wall     = { 108, 70, 50 },
    wallHi   = { 138, 94, 66 },
    wallDk   = { 72, 46, 34 },
    sky      = { 150, 206, 236 },
    skyHi    = { 214, 240, 252 },
    night    = { 34, 40, 86 },
    dusk     = { 255, 132, 60 },
    lamp     = { 255, 214, 140 },
    magenta  = { 255, 0, 255 },
}
local C = Pix.C

-- 品质色与光晕色（统一由 Config.QUALITIES 驱动，含 6 档）
Pix.Q = {}
Pix.QGlow = {}
for i, q in ipairs(Config.QUALITIES) do
    Pix.Q[i] = q.color
    Pix.QGlow[i] = q.glow or q.color
end

-- ---------------------------------------------------------------- 颜色缓存
local cache = setmetatable({}, { __mode = "k" })
local warned = false

local function BadColor(c)
    if Pix.strict then error("Pix: 非法颜色 " .. tostring(c), 3) end
    if not warned then
        warned = true
        print("[Pix] 警告：非法颜色参数，已用洋红兜底")
    end
    return C.magenta
end

function Pix.rgba(c, a)
    if type(c) ~= "table" or type(c[1]) ~= "number" then c = BadColor(c) end
    a = a or 255
    if a < 0 then a = 0 elseif a > 255 then a = 255 end
    a = floor(a)
    local byA = cache[c]
    if not byA then
        byA = {}
        cache[c] = byA
    end
    local col = byA[a]
    if not col then
        col = nvgRGBA(c[1], c[2], c[3], a)
        byA[a] = col
    end
    return col
end
local rgba = Pix.rgba

-- 两色混合（只在初始化 / 低频处调用，会新建表）
function Pix.Mix(a, b, t)
    return {
        floor(a[1] + (b[1] - a[1]) * t + 0.5),
        floor(a[2] + (b[2] - a[2]) * t + 0.5),
        floor(a[3] + (b[3] - a[3]) * t + 0.5),
    }
end

function Pix.Shade(c, k)
    return { math.min(255, floor(c[1] * k)), math.min(255, floor(c[2] * k)), math.min(255, floor(c[3] * k)) }
end

-- ---------------------------------------------------------------- 基础图形
function Pix.Rect(nvg, x, y, w, h, c, a)
    if w <= 0 or h <= 0 then return end
    nvgBeginPath(nvg)
    nvgRect(nvg, floor(x + 0.5), floor(y + 0.5), floor(w + 0.5), floor(h + 0.5))
    nvgFillColor(nvg, rgba(c, a))
    nvgFill(nvg)
end
local Rect = Pix.Rect

-- 不取整版本（特效用：旋转/缩放时）
function Pix.RectF(nvg, x, y, w, h, c, a)
    if w <= 0 or h <= 0 then return end
    nvgBeginPath(nvg)
    nvgRect(nvg, x, y, w, h)
    nvgFillColor(nvg, rgba(c, a))
    nvgFill(nvg)
end

-- 1px 像素描边框
function Pix.Frame(nvg, x, y, w, h, c, a, t)
    t = t or 1
    Rect(nvg, x, y, w, t, c, a)
    Rect(nvg, x, y + h - t, w, t, c, a)
    Rect(nvg, x, y + t, t, h - 2 * t, c, a)
    Rect(nvg, x + w - t, y + t, t, h - 2 * t, c, a)
end

-- 三角形 / 多边形（光芒、旗帜）
function Pix.Tri(nvg, x1, y1, x2, y2, x3, y3, c, a)
    nvgBeginPath(nvg)
    nvgMoveTo(nvg, x1, y1)
    nvgLineTo(nvg, x2, y2)
    nvgLineTo(nvg, x3, y3)
    nvgClosePath(nvg)
    nvgFillColor(nvg, rgba(c, a))
    nvgFill(nvg)
end

-- 叠加混合（光晕 / 闪光）；绑定缺常量时退化为普通混合
function Pix.BeginAdditive(nvg)
    if nvgGlobalCompositeOperation and NVG_LIGHTER then
        nvgGlobalCompositeOperation(nvg, NVG_LIGHTER)
        return true
    end
    return false
end

function Pix.EndAdditive(nvg)
    if nvgGlobalCompositeOperation and NVG_SOURCE_OVER then
        nvgGlobalCompositeOperation(nvg, NVG_SOURCE_OVER)
    end
end

-- 圆形光晕：有径向渐变用渐变，没有就用 3 层同心方块退化
function Pix.Glow(nvg, cx, cy, r, c, a)
    if r <= 0 or a <= 0 then return end
    if nvgRadialGradient and nvgFillPaint and nvgCircle then
        local paint = nvgRadialGradient(nvg, cx, cy, r * 0.1, r, rgba(c, a), rgba(c, 0))
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r)
        nvgFillPaint(nvg, paint)
        nvgFill(nvg)
    else
        for k = 3, 1, -1 do
            local rr = r * k / 3
            Rect(nvg, cx - rr, cy - rr, rr * 2, rr * 2, c, floor(a / 3))
        end
    end
end

-- ---------------------------------------------------------------- UI 组件
local NO_OPT = {}          -- 省略 opt 时用的共享空表（不每帧新建）
local BTN_ART = {
    normal   = "ui_btn_normal",
    primary  = "ui_btn_primary",
    danger   = "ui_btn_danger",
    disabled = "ui_btn_disabled",
}

-- 纸面板：黑描边（切角）→ 木框 → 米黄纸面；accent 为顶部强调色条
function Pix.Panel(nvg, x, y, w, h, opt)
    opt = opt or NO_OPT
    if opt.art then
        local a = opt.alpha and (opt.alpha / 255) or 1
        if Art.Nine(nvg, opt.art, x, y, w, h, a) then return end
    end
    x, y, w, h = floor(x), floor(y), floor(w), floor(h)
    local frame = opt.frame or C.wood2
    Rect(nvg, x + 1, y, w - 2, h, C.ink, opt.alpha)
    Rect(nvg, x, y + 1, w, h - 2, C.ink, opt.alpha)
    Rect(nvg, x + 1, y + 1, w - 2, h - 2, frame, opt.alpha)
    Rect(nvg, x + 2, y + 1, w - 4, 1, opt.frameHi or C.wood3, opt.alpha)
    local b = opt.border or 3
    Rect(nvg, x + b, y + b, w - 2 * b, h - 2 * b, C.ink, opt.alpha)
    Rect(nvg, x + b + 1, y + b + 1, w - 2 * b - 2, h - 2 * b - 2, opt.fill or C.paper, opt.alpha)
    Rect(nvg, x + b + 1, y + h - b - 2, w - 2 * b - 2, 1, opt.fillLo or C.paperDk, opt.alpha)
    if opt.accent then
        Rect(nvg, x + 4, y + 1, w - 8, 1, opt.accent, opt.alpha)
    end
end

-- 深色小药丸（HUD 资源条）
function Pix.Pill(nvg, x, y, w, h, opt)
    opt = opt or NO_OPT
    local a = opt.alpha and (opt.alpha / 255) or 1
    if Art.Nine(nvg, opt.art or "ui_pill", x, y, w, h, a) then return end
    x, y, w, h = floor(x), floor(y), floor(w), floor(h)
    Rect(nvg, x + 1, y, w - 2, h, C.ink)
    Rect(nvg, x, y + 1, w, h - 2, C.ink)
    Rect(nvg, x + 1, y + 1, w - 2, h - 2, opt.fill or C.wood1, opt.alpha or 240)
    Rect(nvg, x + 2, y + 1, w - 4, 1, opt.hi or C.wood2)
end

-- 按钮配色（模块级常量，渲染时不建表）
local BTN_PRIMARY_LO = { 140, 70, 36 }
local BTN_DANGER = { { 180, 60, 50 }, { 236, 110, 90 }, { 110, 36, 30 } }
local BTN_DISABLED = { { 120, 104, 92 }, { 150, 134, 120 }, { 84, 72, 64 } }
local DOT_HI = { 255, 180, 170 }

-- 按钮；kind: "normal" | "primary" | "danger" | "disabled"；按下时面下沉 2px，返回偏移
function Pix.Button(nvg, x, y, w, h, kind, pressed)
    local dy = pressed and 2 or 0
    local artName = BTN_ART[kind] or "ui_btn_normal"
    local meta = Art.Meta(artName)
    if meta then
        local ok
        if pressed then
            local lip = meta.lip or 3
            ok = Art.Nine(nvg, artName, x, y + 2, w, h - 2, 1, meta.h - lip)
        else
            ok = Art.Nine(nvg, artName, x, y, w, h, 1)
        end
        if ok then return dy end
    end
    x, y, w, h = floor(x), floor(y), floor(w), floor(h)
    local face, hi, lo
    if kind == "primary" then
        face, hi, lo = C.amberDk, C.amber, BTN_PRIMARY_LO
    elseif kind == "danger" then
        face, hi, lo = BTN_DANGER[1], BTN_DANGER[2], BTN_DANGER[3]
    elseif kind == "disabled" then
        face, hi, lo = BTN_DISABLED[1], BTN_DISABLED[2], BTN_DISABLED[3]
    else
        face, hi, lo = C.wood3, C.wood4, C.wood1
    end
    Rect(nvg, x + 1, y + 2, w - 2, h - 2, C.ink)
    Rect(nvg, x, y + 3, w, h - 4, C.ink)
    if not pressed then Rect(nvg, x + 1, y + h - 4, w - 2, 3, lo) end
    local fy, fh = y + dy, h - 3
    Rect(nvg, x + 1, fy, w - 2, fh, C.ink)
    Rect(nvg, x, fy + 1, w, fh - 2, C.ink)
    Rect(nvg, x + 1, fy + 1, w - 2, fh - 2, face)
    Rect(nvg, x + 2, fy + 1, w - 4, 1, hi)
    Rect(nvg, x + 1, fy + 2, 1, fh - 4, hi)
    Rect(nvg, x + 2, fy + fh - 2, w - 4, 1, lo)
    return dy
end

-- 分段进度条
function Pix.SegBar(nvg, x, y, w, h, v, col, bg)
    Rect(nvg, x, y, w, h, C.ink)
    local segs = math.max(1, (w - 1) // 3)
    local on = floor(math.max(0, math.min(1, v)) * segs + 0.5)
    for i = 0, segs - 1 do
        Rect(nvg, x + 1 + i * 3, y + 1, 2, h - 2, (i < on) and col or (bg or C.wood1))
    end
end

-- 红点
function Pix.Dot(nvg, x, y)
    if Art.DrawScaled(nvg, "ui_dot", x - 4, y - 4, 1) then return end
    Rect(nvg, x - 2, y - 3, 5, 7, C.ink)
    Rect(nvg, x - 3, y - 2, 7, 5, C.ink)
    Rect(nvg, x - 2, y - 2, 5, 5, C.red)
    Rect(nvg, x - 1, y - 1, 1, 1, DOT_HI)
end

-- ---------------------------------------------------------------- 彩虹色环（预计算 36 档，零帧分配）
Pix.RAINBOW = {}
for i = 0, 35 do
    local h = i / 6
    local sector = floor(h) % 6
    local f = h - floor(h)
    local q, t = floor(255 * (1 - f) + 0.5), floor(255 * f + 0.5)
    local r, g, b
    if sector == 0 then r, g, b = 255, t, 80
    elseif sector == 1 then r, g, b = q, 255, 80
    elseif sector == 2 then r, g, b = 80, 255, t
    elseif sector == 3 then r, g, b = 80, q, 255
    elseif sector == 4 then r, g, b = t, 80, 255
    else r, g, b = 255, 80, q end
    Pix.RAINBOW[i + 1] = { r, g, b }
end

function Pix.Rainbow(phase)
    local idx = floor(((phase or 0) % 1) * 36) + 1
    return Pix.RAINBOW[idx] or Pix.RAINBOW[1]
end

-- ---------------------------------------------------------------- 文字（双字体：像素 FusionPixel12 + 平滑 UI 字体）
local fontFace = "pixel"
local uiFontNormal, uiFontBold = "sans", "sans-bold"

function Pix.SetFont(face)
    fontFace = face or "pixel"
end

function Pix.SetUiFonts(normalFace, boldFace)
    uiFontNormal = normalFace or "sans"
    uiFontBold = boldFace or uiFontNormal
end

-- align: "left" | "center" | "right"；y 是文字顶部；shadow=false 关掉 1px 投影
function Pix.Text(nvg, x, y, str, size, col, align, alpha, shadow)
    if str == nil or str == "" then return end
    size = size or 12
    nvgFontFace(nvg, fontFace)
    nvgFontSize(nvg, size)
    local ha = NVG_ALIGN_LEFT
    if align == "center" then ha = NVG_ALIGN_CENTER elseif align == "right" then ha = NVG_ALIGN_RIGHT end
    local va = NVG_ALIGN_TOP
    if va == nil then
        va = NVG_ALIGN_BASELINE or 0
        y = y + size * 0.85
    end
    nvgTextAlign(nvg, ha + va)
    x, y = floor(x + 0.5), floor(y + 0.5)
    if shadow ~= false then
        nvgFillColor(nvg, rgba(C.ink, alpha or 255))
        nvgText(nvg, x, y + 1, str)
    end
    nvgFillColor(nvg, rgba(col or C.text, alpha or 255))
    nvgText(nvg, x, y, str)
end

-- 描边大字（像素风开箱/飘字）
function Pix.TextOutline(nvg, x, y, str, size, col, align, alpha)
    if str == nil or str == "" then return end
    local a = alpha or 255
    Pix.Text(nvg, x - 1, y, str, size, C.ink, align, a, false)
    Pix.Text(nvg, x + 1, y, str, size, C.ink, align, a, false)
    Pix.Text(nvg, x, y - 1, str, size, C.ink, align, a, false)
    Pix.Text(nvg, x, y + 2, str, size, C.ink, align, a, false)
    Pix.Text(nvg, x, y, str, size, col, align, a, false)
end

-- 平滑精致 UI 字体（V2 演出 / V3 界面，不取整像素、支持 8 向描边与粗体）
local UI_DIRS = { -1, 0, 1, 0, 0, -1, 0, 1, -0.7, -0.7, 0.7, -0.7, -0.7, 0.7, 0.7, 0.7 }
function Pix.UiText(nvg, x, y, str, size, col, align, opt)
    if str == nil or str == "" then return end
    size = size or 15
    local bold = opt and opt.bold
    local alpha = (opt and opt.alpha) or 255
    nvgFontFace(nvg, bold and uiFontBold or uiFontNormal)
    nvgFontSize(nvg, size)
    local ha = NVG_ALIGN_LEFT
    if align == "center" then ha = NVG_ALIGN_CENTER elseif align == "right" then ha = NVG_ALIGN_RIGHT end
    local va = NVG_ALIGN_TOP or 8
    nvgTextAlign(nvg, ha + va)
    if opt and opt.outline then
        local ow = opt.outlineW or 2
        nvgFillColor(nvg, rgba(opt.outline, alpha))
        for k = 1, #UI_DIRS, 2 do
            nvgText(nvg, x + UI_DIRS[k] * ow, y + UI_DIRS[k + 1] * ow, str)
        end
    elseif opt and opt.shadow then
        nvgFillColor(nvg, rgba(C.ink, floor(alpha * 0.45)))
        nvgText(nvg, x, y + 1.5, str)
    end
    nvgFillColor(nvg, rgba(col or C.textDk, alpha))
    nvgText(nvg, x, y, str)
end

-- 双字体宽度估算：isUi=true 时按平滑字体比例（ASCII 0.56，CJK 1.0，粗体×1.05）
function Pix.TextWidth(str, size, isUi, bold)
    if not str or str == "" then return 0 end
    size = size or 12
    local w = 0
    if isUi then
        local asc = size * 0.56
        for _, cp in utf8.codes(str) do
            w = w + ((cp < 128) and asc or size)
        end
        if bold then w = w * 1.05 end
        return w
    end
    for _, cp in utf8.codes(str) do
        w = w + ((cp < 128) and (size // 2) or size)
    end
    return w
end

-- 千分位数字格式化（用于平滑 UI 金额显示，只在缓存失效时调用）
function Pix.NumComma(n)
    local neg = n < 0
    local s = tostring(floor(math.abs(n) + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return neg and ("-" .. out) or out
end

-- 大数字紧凑格式
function Pix.Num(n)
    n = floor(n)
    if n >= 100000000 then return string.format("%.1f亿", n / 100000000) end
    if n >= 100000 then return string.format("%.1f万", n / 10000) end
    return tostring(n)
end

return Pix
