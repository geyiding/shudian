-- ============================================================================
-- 测试桩 harness：NanoVG / UI / 文件 / 云变量全部打桩，启动 main.lua 并给控件树分配假布局
--   tests/test_render.lua（冒烟测试）与 tests/preview.lua（离线预览图）共用
--   返回 H：Step / RenderAll / ClickModal / TapTile / Bot 等工具函数与控件引用
-- ============================================================================
--[[ 原说明：
-- 纯 Lua 渲染 + 玩法冒烟测试（不依赖引擎）
--   NanoVG / UI / 文件 / 云变量全部打桩，把 Start → Update → Render 跑一遍：
--   1. 待机渲染；2. 机器人经营一整天（买书/借书/看书点果汁/收银/榨汁/送果汁/上架/开盲盒）→ 结算 → 第二天
--   3. 开盲盒特效五个品质逐一揭晓；4. 每个弹窗都渲染并点按钮；5. 存档：本地读写、云端领先、
--      云读取失败弹窗、超时看门狗、手动保存；6. 极值态（满员、大数字、全满级）
--   严格模式：任何 nvg 调用收到 nil / NaN 参数立即失败；Pix.strict 下非法颜色直接报错
-- 运行：lua5.4 tests/test_render.lua   （在仓库根目录）
]]

local H = {}
H.failWrites = false

package.path = "scripts/?.lua;" .. package.path
math.randomseed(12345)

local calls = 0
local function check(name, ...)
    calls = calls + 1
    local n = select("#", ...)
    for i = 1, n do
        local v = select(i, ...)
        if v == nil then error(name .. ": 第 " .. i .. " 个参数是 nil", 3) end
        if type(v) == "number" and v ~= v then error(name .. ": 第 " .. i .. " 个参数是 NaN", 3) end
        if type(v) == "number" and (v == math.huge or v == -math.huge) then error(name .. ": 第 " .. i .. " 个参数是 inf", 3) end
    end
end

-- ---------------- NanoVG 桩 ----------------
local texts = {}
local curFont = "pixel"
local function CheckByte(v)
    if v < 0 or v > 255 or v ~= math.floor(v) then error("nvgRGBA 分量越界: " .. tostring(v), 3) end
end
function nvgRGBA(r, g, b, a)
    check("nvgRGBA", r, g, b, a)
    CheckByte(r) CheckByte(g) CheckByte(b) CheckByte(a)
    return { r, g, b, a }
end
for _, nm in ipairs({ "nvgBeginPath", "nvgFill", "nvgSave", "nvgRestore", "nvgClosePath", "nvgStroke" }) do
    _G[nm] = function(vg) check(nm, vg) end
end
function nvgRect(vg, x, y, w, h) check("nvgRect", vg, x, y, w, h) end
function nvgRoundedRect(vg, x, y, w, h, r) check("nvgRoundedRect", vg, x, y, w, h, r) end
function nvgRoundedRectVarying(vg, x, y, w, h, tl, tr, br, bl) check("nvgRoundedRectVarying", vg, x, y, w, h, tl, tr, br, bl) end
function nvgCircle(vg, x, y, r) check("nvgCircle", vg, x, y, r) end
function nvgEllipse(vg, cx, cy, rx, ry) check("nvgEllipse", vg, cx, cy, rx, ry) end
function nvgArc(vg, cx, cy, r, a0, a1, dir) check("nvgArc", vg, cx, cy, r, a0, a1, dir) end
function nvgMoveTo(vg, x, y) check("nvgMoveTo", vg, x, y) end
function nvgLineTo(vg, x, y) check("nvgLineTo", vg, x, y) end
function nvgBezierTo(vg, c1x, c1y, c2x, c2y, x, y) check("nvgBezierTo", vg, c1x, c1y, c2x, c2y, x, y) end
function nvgPathWinding(vg, dir) check("nvgPathWinding", vg, dir) end
function nvgFillColor(vg, c) check("nvgFillColor", vg, c) end
function nvgFillPaint(vg, p) check("nvgFillPaint", vg, p) end
function nvgStrokeColor(vg, c) check("nvgStrokeColor", vg, c) end
function nvgStrokePaint(vg, p) check("nvgStrokePaint", vg, p) end
function nvgStrokeWidth(vg, w) check("nvgStrokeWidth", vg, w) end
function nvgGlobalAlpha(vg, a)
    check("nvgGlobalAlpha", vg, a)
    if a < -1e-6 or a > 1 + 1e-6 then error("nvgGlobalAlpha 越界 " .. a, 2) end
end
local RADIAL_PAINT, LINEAR_PAINT, BOX_PAINT = { "radial" }, { "linear" }, { "box" }
function nvgRadialGradient(vg, cx, cy, r1, r2, c1, c2)
    check("nvgRadialGradient", vg, cx, cy, r1, r2, c1, c2)
    return RADIAL_PAINT
end
function nvgLinearGradient(vg, x1, y1, x2, y2, c1, c2)
    check("nvgLinearGradient", vg, x1, y1, x2, y2, c1, c2)
    return LINEAR_PAINT
end
function nvgBoxGradient(vg, x, y, w, h, r, f, c1, c2)
    check("nvgBoxGradient", vg, x, y, w, h, r, f, c1, c2)
    return BOX_PAINT
end
function nvgBoxGradientGaussian(vg, x, y, w, h, r, f, c1, c2)
    check("nvgBoxGradientGaussian", vg, x, y, w, h, r, f, c1, c2)
    return BOX_PAINT
end
function nvgFontFace(vg, f)
    check("nvgFontFace", vg, f)
    curFont = f
end
function nvgFontSize(vg, s)
    check("nvgFontSize", vg, s)
    if curFont == "pixel" and s ~= 12 and s ~= 24 then error("像素字体只能用 12/24 号，收到 " .. s, 2) end
    if s <= 0 then error("字体大小必须大于 0: " .. tostring(s), 2) end
end
function nvgTextAlign(vg, a) check("nvgTextAlign", vg, a) end
function nvgText(vg, x, y, s)
    check("nvgText", vg, x, y, s)
    if type(s) ~= "string" then error("nvgText 收到非字符串", 2) end
    texts[s] = true
end
function nvgGlobalCompositeOperation(vg, op) check("nvgGlobalCompositeOperation", vg, op) end
function nvgTranslate(vg, x, y) check("nvgTranslate", vg, x, y) end
function nvgRotate(vg, ang) check("nvgRotate", vg, ang) end
function nvgScale(vg, sx, sy) check("nvgScale", vg, sx, sy) end
function nvgScissor(vg, x, y, w, h) check("nvgScissor", vg, x, y, w, h) end
function nvgResetScissor(vg) check("nvgResetScissor", vg) end

NVG_CCW, NVG_CW = 1, 2

NVG_ALIGN_LEFT, NVG_ALIGN_CENTER, NVG_ALIGN_RIGHT, NVG_ALIGN_TOP = 1, 2, 4, 8
NVG_LIGHTER, NVG_SOURCE_OVER = 6, 0
NVG_IMAGE_GENERATE_MIPMAPS, NVG_IMAGE_REPEATX, NVG_IMAGE_REPEATY, NVG_IMAGE_FLIPY, NVG_IMAGE_PREMULTIPLIED, NVG_IMAGE_NEAREST = 1, 2, 4, 8, 16, 32

local nextImgId = 0
local IMG_PAINT = { kind = "I", 0, 0, 0, 0, img = 0, a = 1 }
H.artMode = "none"
H.imgPatternCalls = 0
function nvgCreateImage(vg, path, flags)
    check("nvgCreateImage", vg, path)
    if H.artMode == "none" then return 0 end
    if H.artMode == "disk" then
        local f = io.open("assets/" .. path, "rb") or io.open(path, "rb")
        if not f then return 0 end
        f:close()
    end
    nextImgId = nextImgId + 1
    return nextImgId
end
function nvgImagePattern(vg, ox, oy, ex, ey, angle, image, alpha)
    check("nvgImagePattern", vg, ox, oy, ex, ey, angle, image, alpha)
    H.imgPatternCalls = H.imgPatternCalls + 1
    IMG_PAINT[1], IMG_PAINT[2], IMG_PAINT[3], IMG_PAINT[4] = ox, oy, ex, ey
    IMG_PAINT.img, IMG_PAINT.a = image, alpha
    return IMG_PAINT
end
function nvgImagePatternTinted(vg, ox, oy, ex, ey, angle, image, color)
    check("nvgImagePatternTinted", vg, ox, oy, ex, ey, angle, image, color)
    H.imgPatternCalls = H.imgPatternCalls + 1
    IMG_PAINT[1], IMG_PAINT[2], IMG_PAINT[3], IMG_PAINT[4] = ox, oy, ex, ey
    IMG_PAINT.img, IMG_PAINT.a = image, (color and color[4] or 255) / 255
    return IMG_PAINT
end

-- ---------------- 引擎全局桩 ----------------
graphics = { windowTitle = "", GetWidth = function() return 1080 end, GetHeight = function() return 2340 end }
local subscribed = {}
function SubscribeToEvent(ev, fn) subscribed[ev] = fn end
cjson = require("cjson")

-- 内存文件系统
local fs = {}
fileSystem = { FileExists = function(_, n) return fs[n] ~= nil end }
FILE_READ, FILE_WRITE = 0, 1
function File(name, mode)
    local f = { buf = nil }
    function f:IsOpen() return not (H.failWrites and mode == FILE_WRITE) end
    function f:ReadString() return fs[name] end
    function f:WriteString(s) self.buf = s return true end
    function f:Close() if mode == FILE_WRITE then fs[name] = self.buf end end
    return f
end

-- 云变量桩：mode = ok / error / hang（不回调，测看门狗）
local cloud = { userId = 1001, values = {}, iscores = {}, ranks = {}, mode = "ok", pending = {}, gets = 0, sets = 0 }
local function MakeCloud()
    local api = { userId = cloud.userId }
    function api:BatchGet()
        local keys, b = {}, {}
        function b:Key(k) keys[#keys + 1] = k return self end
        function b:Fetch(ev)
            cloud.gets = cloud.gets + 1
            if cloud.mode == "ok" then
                local v, s = {}, {}
                for _, k in ipairs(keys) do v[k], s[k] = cloud.values[k], cloud.iscores[k] end
                cloud.pending[#cloud.pending + 1] = function() ev.ok(v, s) end
            elseif cloud.mode == "error" then
                cloud.pending[#cloud.pending + 1] = function() ev.error(500, "boom") end
            end
        end
        return b
    end
    function api:BatchSet()
        local ops, b = {}, {}
        function b:Set(k, v) ops[#ops + 1] = { "v", k, v } return self end
        function b:SetInt(k, v) ops[#ops + 1] = { "i", k, v } return self end
        function b:Save(desc, ev)
            cloud.sets = cloud.sets + 1
            if cloud.mode == "ok" then
                for _, o in ipairs(ops) do
                    if o[1] == "v" then
                        cloud.values[o[2]] = o[3]
                    else
                        cloud.iscores[o[2]] = o[3]
                        cloud.ranks[o[2]] = cloud.ranks[o[2]] or {}
                        local found = false
                        for _, r in ipairs(cloud.ranks[o[2]]) do
                            if r.userId == cloud.userId then r.val = o[3] found = true break end
                        end
                        if not found then
                            cloud.ranks[o[2]][#cloud.ranks[o[2]] + 1] = { userId = cloud.userId, val = o[3] }
                        end
                    end
                end
                if ev and ev.ok then cloud.pending[#cloud.pending + 1] = function() ev.ok() end end
            elseif cloud.mode == "error" and ev and ev.error then
                cloud.pending[#cloud.pending + 1] = function() ev.error(500, "boom") end
            end
        end
        return b
    end
    function api:GetRankList(key, start, count, orderAsc, ev)
        if cloud.mode == "error" then
            if ev and ev.error then cloud.pending[#cloud.pending + 1] = function() ev.error(500, "boom") end end
            return
        end
        if cloud.mode ~= "ok" then return end
        local list = {}
        for _, r in ipairs(cloud.ranks[key] or {}) do
            list[#list + 1] = { userId = r.userId, iscore = { [key] = r.val } }
        end
        table.sort(list, function(a, b)
            local av, bv = a.iscore[key], b.iscore[key]
            return orderAsc and (av < bv) or (av > bv)
        end)
        local sliced = {}
        for i = (start or 0) + 1, math.min(#list, (start or 0) + (count or 10)) do
            sliced[#sliced + 1] = list[i]
        end
        if ev and ev.ok then cloud.pending[#cloud.pending + 1] = function() ev.ok(sliced) end end
    end
    function api:GetUserRank(uid, key, ev)
        if cloud.mode ~= "ok" then
            if cloud.mode == "error" and ev and ev.error then
                cloud.pending[#cloud.pending + 1] = function() ev.error(500, "boom") end
            end
            return
        end
        local list = {}
        for _, r in ipairs(cloud.ranks[key] or {}) do list[#list + 1] = r end
        table.sort(list, function(a, b) return a.val > b.val end)
        local rank, val = nil, 0
        for i, r in ipairs(list) do
            if r.userId == uid then rank, val = i, r.val break end
        end
        if ev and ev.ok then cloud.pending[#cloud.pending + 1] = function() ev.ok(rank, val) end end
    end
    return api
end
local function FlushCloud()
    local p = cloud.pending
    cloud.pending = {}
    for _, f in ipairs(p) do f() end
end
clientCloud = nil         -- 先按「未接入云」启动

-- ---------------- UI 库桩 ----------------
local Widget = {}
Widget.__index = Widget
function Widget:Extend(name)
    local cls = setmetatable({}, { __index = self, __call = function(c, props)
        local o = setmetatable({}, { __index = c })
        o:Init(props)
        return o
    end })
    cls.__name = name
    return cls
end
function Widget:Init(props)
    self.props = props or {}
    self.children = self.props.children or {}
    self.visible = true
end
function Widget:GetAbsoluteLayout() return self._layout or { x = 0, y = 0, w = 100, h = 40 } end
function Widget:Show() self.visible = true end
function Widget:Hide() self.visible = false end

local UI = { Widget = Widget, Theme = { FontFace = function(f) return f end } }
local function Container(props)
    local o = setmetatable({}, { __index = Widget })
    o:Init(props)
    o.isContainer = true
    return o
end
UI.Panel, UI.SafeAreaView = Container, Container
UI.Init = function(cfg) assert(type(cfg.scale) == "function" and cfg.scale() >= 1, "scale 必须是整数倍函数") end
local root
UI.SetRoot = function(r) root = r end
UI.Shutdown = function() end
package.preload["urhox-libs/UI"] = function() return UI end

-- ---------------- 启动 ----------------
local Pix = require("render/Pix")
Pix.strict = true
require("main")
Start()
math.randomseed(20261204)           -- Start 里用 os.time 播种，这里重新固定，保证测试可复现
assert(root, "没有调用 UI.SetRoot")
assert(math.floor(graphics:GetWidth() / 360) == 3)

local Config = require("game/Config")
local State = require("game/State")
local World = require("game/World")
local Map = require("game/Map")
local Save = require("game/Save")
local Hud = require("ui/Hud")
local Camera = require("render/Camera")
assert(State.data, "启动后没有存档数据")
assert(Save.status == "ready", "无云时应直接就绪")

-- 控件规范检查：2 个以上子节点的容器必须显式 flexDirection
local widgets = {}
local function walkCheck(w)
    widgets[#widgets + 1] = w
    local kids = w.children or {}
    if w.isContainer and #kids >= 2 then
        assert(w.props.flexDirection, "容器缺少 flexDirection（id=" .. tostring(w.props.id) .. "）")
    end
    for _, c in ipairs(kids) do walkCheck(c) end
end
walkCheck(root)

-- 假布局：360×780 基准像素（1080×2340 ÷ 3）
local SW, SH = 360, 780
local scene, modal, boxfx, showcase
local navButtons, topBoxes = {}, {}
for _, w in ipairs(widgets) do
    if w.HandleTap then scene = w end
    if w.props and w.props.id == "modal" then modal = w end
    if w.Play then boxfx = w end
    if w.PlayBook then showcase = w end
end
assert(scene and modal and boxfx and showcase, "找不到场景 / 弹窗 / 开盒 / 展示控件")
scene._layout = { x = 0, y = 44, w = SW, h = SH - 44 - 72 }
Camera.SetViewport(scene._layout.x, scene._layout.y, scene._layout.w, scene._layout.h)
modal._layout = { x = 0, y = 0, w = SW, h = SH }
boxfx._layout = { x = 0, y = 0, w = SW, h = SH }
showcase._layout = { x = 0, y = 0, w = SW, h = SH }
local navX, topX = 6, 6
local navSlotW = math.floor((SW - 8 - 16 - 68) / 4)
for _, w in ipairs(widgets) do
    local p = w.props
    if p and p.id == "buildTopBar" then
        w._layout = { x = 8, y = 50, w = SW - 16, h = 56 }
    elseif p and p.id == "buildAction" then
        w._layout = { x = 8, y = SH - 148 - 44, w = SW - 16, h = 38 }
    elseif p and p.id == "buildDock" then
        w._layout = { x = 0, y = SH - 148, w = SW, h = 148 }
    elseif w.Render and not w.HandleTap and not w.nHits and not w.Play and not w.PlayBook then
        if p.id == "topBg" then
            w._layout = { x = 0, y = 0, w = SW, h = 44 }
        elseif p.id == "navBg" then
            w._layout = { x = 0, y = SH - 72, w = SW, h = 72 }
        elseif p.id == "btnBuild" then
            w._layout = { x = SW - 90, y = SH - 72 - 46, w = 82, h = 34 }
        elseif p.id == "btnOuting" then
            w._layout = { x = 8, y = SH - 72 - 46, w = 82, h = 34 }
        elseif p.id == "btnSalon" then
            w._layout = { x = 94, y = SH - 72 - 46, w = 70, h = 34 }
        elseif p.id == "btnOpenDay" then
            w._layout = { x = SW - 190, y = SH - 72 - 46, w = 94, h = 34 }
        elseif p.id == "guideBox" then
            w._layout = { x = 0, y = 44, w = SW, h = SH - 44 - 72 }
        elseif p.onClick and p.id == "navShop" then
            w._layout = { x = navX, y = SH - 66, w = 68, h = 66 }
            navX = navX + 68 + 4
            navButtons[#navButtons + 1] = w
        elseif p.onClick and p.height == 58 then
            w._layout = { x = navX, y = SH - 64, w = navSlotW, h = 58 }
            navX = navX + navSlotW + 4
            navButtons[#navButtons + 1] = w
        elseif p.position == "absolute" and p.top == 10 then
            w._layout = { x = 0, y = 54, w = SW, h = 22 }
        elseif p.position == "absolute" and p.top == 36 then
            w._layout = { x = 0, y = 80, w = SW, h = 26 }
        elseif p.position == "absolute" and p.top == 66 then
            w._layout = { x = 0, y = 110, w = SW, h = 28 }
        else
            w._layout = { x = topX, y = math.floor((44 - p.height) * 0.5), w = p.width, h = p.height }
            topX = topX + p.width + 4
            topBoxes[#topBoxes + 1] = w
        end
    end
end
assert(#navButtons == 5, "底栏应有 5 个按钮，实际 " .. #navButtons)
assert(#topBoxes == 4, "顶栏应有 4 个控件，实际 " .. #topBoxes)
-- 平台胶囊避让：顶部 44px 内，右侧 110px 不放东西
for _, b in ipairs(topBoxes) do
    local l = b._layout
    assert(l.x + l.w <= SW - 110, "顶栏控件压到了平台胶囊区域: " .. tostring(b.props.id))
end

local vg = {}
local function RenderAll(tag, quiet)
    local n0 = calls
    for _, w in ipairs(widgets) do
        if w.Render and w.visible ~= false then w:Render(vg) end
    end
    if not quiet then print(string.format("[%s] 绘制调用 %d 次", tag, calls - n0)) end
    return calls - n0
end

local updateFn = subscribed["Update"]
if type(updateFn) == "string" then updateFn = _G[updateFn] end
local ev = { TimeStep = { GetFloat = function() return 1 / 60 end } }
local function Step(seconds, renderEvery)
    for f = 1, math.floor(seconds * 60 + 0.5) do
        updateFn("Update", ev)
        if renderEvery and f % renderEvery == 0 then RenderAll("", true) end
    end
end

-- 点击当前弹窗里某一类命中框（先渲染拿到命中框）
local function ClickModal(kind, i)
    if kind == "ok" or kind == "alt" then Step(0.3) end      -- 主按钮有 0.25 秒防连点
    modal:Render(vg)
    for k = 1, modal.nHits do
        local h = modal.hits[k]
        if h.kind == kind and (i == nil or h.i == i) then
            modal.props.onClick(modal, { x = h.x + h.w / 2, y = h.y + h.h / 2 })
            return true
        end
    end
    return false
end

-- 点场景里的格子（经过 Camera 世界 ↔ 屏幕转换）
local function TapTile(c, r)
    local sx, sy = Camera.ToScreen(c * 8 + 4, r * 8 + 4)
    scene:HandleTap(sx, sy)
end

local function Bot()
    if Hud.IsBlocking() then
        local cp = Hud.CurrentPanel()
        if cp == "shelf" then
            ClickModal("alt")             -- 补满
            ClickModal("close")
        elseif cp == "shop" then
            ClickModal("ok")
        elseif showcase:IsActive() then
            Step(1.3)
            showcase.props.onClick(showcase, { x = 180, y = 400 })
        elseif boxfx:IsActive() then
            boxfx.props.onClick(boxfx, { x = 1, y = 1 })   -- 跳过
            if boxfx.done then
                boxfx:Render(vg)
                local h = boxfx.hits.collect
                boxfx.props.onClick(boxfx, { x = h.x + 2, y = h.y + 2 })
            end
        end
        return
    end
    if World.hint == "empty" and State.data.coins >= Config.BOXES[1].cost then
        Hud.OpenShop()
    end
    local ps = World.player and World.player.state
    if ps == "idle" or ps == "patrol" or ps == "toStock" then
        if World.HasCounterWork and World.HasCounterWork() then
            World.ServeCounter()
        elseif World.HasBarWork and World.HasBarWork() then
            World.ServeBar()
        end
    end
end


H.check, H.texts, H.fs, H.cloud = check, texts, fs, cloud
H.MakeCloud, H.FlushCloud = MakeCloud, FlushCloud
H.Config, H.State, H.World, H.Map, H.Save, H.Hud, H.Pix, H.Camera = Config, State, World, Map, Save, Hud, Pix, Camera
H.widgets, H.scene, H.modal, H.boxfx, H.showcase, H.navButtons, H.topBoxes = widgets, scene, modal, boxfx, showcase, navButtons, topBoxes
H.vg, H.SW, H.SH = vg, SW, SH
H.RenderAll, H.Step, H.ClickModal, H.TapTile, H.Bot = RenderAll, Step, ClickModal, TapTile, Bot
H.updateFn, H.ev = updateFn, ev
H.calls = function() return calls end
return H
