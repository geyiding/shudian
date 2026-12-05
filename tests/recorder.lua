-- ============================================================================
-- recorder.lua  把 NanoVG 绘制指令录成文本（tests/preview.lua 与 art/export_guides.lua 共用）
--   用法：local Rec = dofile("tests/recorder.lua")  —— 必须在 tests/harness.lua 之后加载（包一层桩函数）
--         Rec.Begin() → 正常调用渲染 → Rec.Save(路径, 宽, 高)
--   输出格式由 art/render_preview.py 栅格化
-- ============================================================================

local Rec = {}
local rec = nil
local function C(c) return string.format("%d %d %d %d", c[1], c[2], c[3], c[4]) end
local function W(line) if rec then rec[#rec + 1] = line end end

local wrap = {
    nvgBeginPath = function() W("B") end,
    nvgRect = function(_, x, y, w, h) W(string.format("R %g %g %g %g", x, y, w, h)) end,
    nvgMoveTo = function(_, x, y) W(string.format("M %g %g", x, y)) end,
    nvgLineTo = function(_, x, y) W(string.format("L %g %g", x, y)) end,
    nvgClosePath = function() W("Z") end,
    nvgCircle = function(_, x, y, r) W(string.format("C %g %g %g", x, y, r)) end,
    nvgFillColor = function(_, c) W("FC " .. C(c)) end,
    nvgFillPaint = function(_, p)
        if p.kind == "R" then
            W(string.format("FPR %g %g %g %g %s %s", p[1], p[2], p[3], p[4], C(p[5]), C(p[6])))
        elseif p.kind == "L" then
            W(string.format("FPL %g %g %g %g %s %s", p[1], p[2], p[3], p[4], C(p[5]), C(p[6])))
        elseif p.kind == "I" then
            local Art = package.loaded["render/Art"]
            local e = Art and Art._LookupHandle and Art._LookupHandle(p.img)
            if e then
                W(string.format("IMG %s %s %g %g %g %g %g", e.file, e.filter or "nearest", p[1], p[2], p[3], p[4], p.a or 1))
            end
        end
    end,
    nvgFill = function() W("F") end,
    nvgGlobalCompositeOperation = function(_, op) W("OP " .. op) end,
    nvgGlobalAlpha = function(_, a) W(string.format("GA %g", a)) end,
    nvgSave = function() W("SV") end,
    nvgRestore = function() W("RS") end,
    nvgTranslate = function(_, x, y) W(string.format("TR %g %g", x, y)) end,
    nvgScale = function(_, sx, sy) W(string.format("SC %g %g", sx, sy)) end,
    nvgScissor = function(_, x, y, w, h) W(string.format("SCI %g %g %g %g", x, y, w, h)) end,
    nvgResetScissor = function() W("RSCI") end,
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
local origR, origL = nvgRadialGradient, nvgLinearGradient
nvgRadialGradient = function(vg, cx, cy, r1, r2, c1, c2)
    origR(vg, cx, cy, r1, r2, c1, c2)
    return { kind = "R", cx, cy, r1, r2, c1, c2 }
end
nvgLinearGradient = function(vg, x1, y1, x2, y2, c1, c2)
    origL(vg, x1, y1, x2, y2, c1, c2)
    return { kind = "L", x1, y1, x2, y2, c1, c2 }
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
