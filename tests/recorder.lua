-- ============================================================================
-- recorder.lua  把 NanoVG 绘制指令录成文本（tests/preview.lua 与 art/export_guides.lua 共用）
--   支持矩形/圆角/圆/椭圆/弧线/贝塞尔/多边形填充与描边、渐变、贴图、旋转缩放矩阵、双字体
-- ============================================================================

local Rec = {}
local rec = nil
local function C(c) return string.format("%d %d %d %d", c[1], c[2], c[3], c[4]) end
local function W(line) if rec then rec[#rec + 1] = line end end

local wrap = {
    nvgBeginPath = function() W("B") end,
    nvgRect = function(_, x, y, w, h) W(string.format("R %g %g %g %g", x, y, w, h)) end,
    nvgRoundedRect = function(_, x, y, w, h, r) W(string.format("RR %g %g %g %g %g", x, y, w, h, r)) end,
    nvgCircle = function(_, x, y, r) W(string.format("C %g %g %g", x, y, r)) end,
    nvgEllipse = function(_, cx, cy, rx, ry) W(string.format("EL %g %g %g %g", cx, cy, rx, ry)) end,
    nvgArc = function(_, cx, cy, r, a0, a1, dir) W(string.format("ARC %g %g %g %g %g %d", cx, cy, r, a0, a1, dir or 2)) end,
    nvgMoveTo = function(_, x, y) W(string.format("M %g %g", x, y)) end,
    nvgLineTo = function(_, x, y) W(string.format("L %g %g", x, y)) end,
    nvgBezierTo = function(_, c1x, c1y, c2x, c2y, x, y) W(string.format("BZ %g %g %g %g %g %g", c1x, c1y, c2x, c2y, x, y)) end,
    nvgClosePath = function() W("Z") end,
    nvgFillColor = function(_, c) W("FC " .. C(c)) end,
    nvgStrokeColor = function(_, c) W("SCOL " .. C(c)) end,
    nvgStrokeWidth = function(_, w) W(string.format("SW %g", w)) end,
    nvgFillPaint = function(_, p)
        if p.kind == "R" then
            W(string.format("FPR %g %g %g %g %s %s", p[1], p[2], p[3], p[4], C(p[5]), C(p[6])))
        elseif p.kind == "L" then
            W(string.format("FPL %g %g %g %g %s %s", p[1], p[2], p[3], p[4], C(p[5]), C(p[6])))
        elseif p.kind == "B" then
            W(string.format("FPB %g %g %g %g %g %g %s %s", p[1], p[2], p[3], p[4], p[5], p[6], C(p[7]), C(p[8])))
        elseif p.kind == "G" then
            W(string.format("FPG %g %g %g %g %g %g %s %s", p[1], p[2], p[3], p[4], p[5], p[6], C(p[7]), C(p[8])))
        elseif p.kind == "I" then
            local Art = package.loaded["render/Art"]
            local e = Art and Art._LookupHandle and Art._LookupHandle(p.img)
            if e then
                W(string.format("IMG %s %s %g %g %g %g %g", e.file, e.filter or "nearest", p[1], p[2], p[3], p[4], p.a or 1))
            end
        end
    end,
    nvgFill = function() W("F") end,
    nvgStroke = function() W("S") end,
    nvgGlobalCompositeOperation = function(_, op) W("OP " .. op) end,
    nvgGlobalAlpha = function(_, a) W(string.format("GA %g", a)) end,
    nvgSave = function() W("SV") end,
    nvgRestore = function() W("RS") end,
    nvgTranslate = function(_, x, y) W(string.format("TR %g %g", x, y)) end,
    nvgRotate = function(_, ang) W(string.format("ROT %g", ang)) end,
    nvgScale = function(_, sx, sy) W(string.format("SC %g %g", sx, sy)) end,
    nvgScissor = function(_, x, y, w, h) W(string.format("SCI %g %g %g %g", x, y, w, h)) end,
    nvgResetScissor = function() W("RSCI") end,
    nvgFontFace = function(_, f) W("FF " .. tostring(f)) end,
    nvgFontSize = function(_, s) W("FS " .. s) end,
    nvgTextAlign = function(_, a) W("TA " .. a) end,
    nvgText = function(_, x, y, s) W(string.format("T %g %g %s", x, y, s)) end,
}
for name, fn in pairs(wrap) do
    local orig = _G[name]
    _G[name] = function(...)
        orig(...)
        fn(...)
    end
end
local origR, origL, origB, origG = nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian
nvgRadialGradient = function(vg, cx, cy, r1, r2, c1, c2)
    origR(vg, cx, cy, r1, r2, c1, c2)
    return { kind = "R", cx, cy, r1, r2, c1, c2 }
end
nvgLinearGradient = function(vg, x1, y1, x2, y2, c1, c2)
    origL(vg, x1, y1, x2, y2, c1, c2)
    return { kind = "L", x1, y1, x2, y2, c1, c2 }
end
nvgBoxGradient = function(vg, x, y, w, h, r, f, c1, c2)
    origB(vg, x, y, w, h, r, f, c1, c2)
    return { kind = "B", x, y, w, h, r, f, c1, c2 }
end
nvgBoxGradientGaussian = function(vg, x, y, w, h, r, f, c1, c2)
    origG(vg, x, y, w, h, r, f, c1, c2)
    return { kind = "G", x, y, w, h, r, f, c1, c2 }
end

function Rec.Begin()
    rec = {}
end

function Rec.Save(path, w, h)
    local f = assert(io.open(path, "w"))
    f:write(string.format("SIZE %d %d\n", w, h))
    f:write(table.concat(rec, "\n"))
    f:close()
    rec = nil
end

return Rec
