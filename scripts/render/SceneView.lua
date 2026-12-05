-- ============================================================================
-- SceneView.lua  书店场景（2D 俯视 3/4 视角，低颗粒度像素）
--
-- 美术定调「暖灯旧书店」
--   * 1 世界像素 = Z 个基准像素（整数，通常 4），8 世界像素 = 1 格；场景 80×124 世界像素
--   * 后墙：墨绿条纹墙纸 + 木护墙板 + 三扇窗 + 挂钟 + 串灯；地面：交错木地板 + 阅读区红地毯
--   * 时间光照：上午窗光斜照 → 傍晚暖橙 + 台灯/串灯亮起 → 打烊蓝夜
--   * 生活感：走路两帧 + 起伏 + 脚下扬尘；门铃摇摆；气泡带耐心条；开心冒爱心、生气冒火
--   * 果汁机：投料 → 刀片旋转 + 罐子震动 + 果块翻滚 → 液面上升 → 出汁滴落 → 叮！溅出果汁色火花
-- 绘制顺序：背景 → 后墙 → 地面/窗光 → 前墙/门 → 家具+人物(按脚底 y 排序) → 时间色调 → 灯光(叠加)
--           → 气泡 / 提示箭头 / 粒子 / 飘字
-- 约定：粒子、排序表都是固定对象池；每帧不建表、不拼字符串
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Map = require("game/Map")
local World = require("game/World")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Art = require("render/Art")

local floor, sin, cos, random, max, min = math.floor, math.sin, math.cos, math.random, math.max, math.min
local C = Pix.C

local MAP_W, MAP_TOP, MAP_BOTTOM = 80, -12, 112     -- 世界像素范围（后墙向上延伸 12）
local MAX_PARTS = 220

local SceneView = UI.Widget:Extend("SceneView")

-- 当前帧绘制上下文
local nv, OX, OY, Z = nil, 0, 0, 4
local function W(x, y, w, h, c, a)
    Pix.Rect(nv, OX + x * Z, OY + y * Z, w * Z, h * Z, c, a)
end
local function Hp(x, y, w, h, c, a)
    local hs = Z / 2
    Pix.Rect(nv, OX + x * hs, OY + y * hs, w * hs, h * hs, c, a)
end
local function T(name, wx, wy, flipX, alpha)
    return Art.DrawScaled(nv, name, OX + wx * Z, OY + wy * Z, Z / 2, alpha, flipX)
end

local BUBBLE_ICON = {
    buy = "coin",
    rent = "book_open",
    confused = "search",
    angry = "anger",
    heart = "heart",
}

-- 果汁机玻璃罐局部坐标（罐子会震动，单独一个原点）
local JX, JY = 0, 0
local function Jhl(rx, ry, rw, rh, c, a)
    local hs = Z / 2
    Pix.Rect(nv, JX + rx * hs, JY + ry * hs, rw * hs, rh * hs, c, a)
end

-- 灯光强度（DrawLighting 里设置）
local lampAlpha = 0
local function Lamp(wx, wy, r)
    Pix.Glow(nv, OX + wx * Z, OY + wy * Z, r * Z, Pix.C.lamp, lampAlpha)
end

local STAFF_SPOTS = { Map.counter.staff, Map.bar.staff }

-- 墙纸 / 时间色
local WALLPAPER, WALLPAPER_HI = { 58, 92, 80 }, { 68, 106, 92 }
local SKY = {
    morning = { 196, 232, 246 },
    noon = { 150, 206, 236 },
    evening = { 255, 170, 110 },
    night = { 40, 48, 96 },
}
local SKY_HI = { 236, 248, 255 }
local SHAFT_DAY, SHAFT_EVE = { 255, 244, 214 }, { 255, 170, 90 }
local DUST = { 214, 186, 150 }
local STEAM = { 236, 120, 100 }
local PUFF = { 200, 196, 190 }
local PINK = { 255, 150, 170 }
local LOCK_BODY, LOCK_DARK, LOCK_WEB = { 82, 66, 58 }, { 56, 46, 42 }, { 200, 200, 200 }
local LEAF_HI = { 160, 220, 130 }
local BUBBLE_ANGRY = { 255, 200, 190 }
local SIGN_OPT = { frame = C.wood1, fill = C.wood3, fillLo = C.wood2, border = 2 }
local BULBS = { { 255, 214, 120 }, { 255, 246, 220 }, { 120, 220, 200 }, { 255, 150, 120 } }

-- 粒子种类
local P_DUST, P_COIN, P_SPARK, P_HEART, P_STEAM, P_DROP, P_PUFF = 1, 2, 3, 4, 5, 6, 7

function SceneView:Init(props)
    props = props or {}
    props.onClick = function(widget, event) widget:HandleTap(event.x, event.y) end
    UI.Widget.Init(self, props)
    self.t = 0
    self.ox, self.oy, self.z = 0, 0, 4
    self.bellT = 99
    self.dustT = 0
    self.dropT = 0

    self.parts = {}
    for i = 1, MAX_PARTS do
        self.parts[i] = { alive = false, kind = 0, x = 0, y = 0, vx = 0, vy = 0, life = 0, max = 1, col = C.white }
    end
    self.partCursor = 1

    -- 排序表：家具条目固定，人物条目按需从池里取
    self.furn = {}
    local function addF(kind, idx, y, ord)
        self.furn[#self.furn + 1] = { kind = kind, idx = idx, y = y, ord = ord }
    end
    for i, s in ipairs(Map.shelves) do addF("shelf", i, (s.r + 1) * 8, i) end
    addF("counter", 1, (Map.counter.r + 1) * 8, 20)
    addF("bar", 1, (Map.bar.r + 1) * 8, 21)
    for i, s in ipairs(Map.seats) do addF("chair", i, (s.chair[2] + 1) * 8 - 0.5, 30 + i) end
    addF("table", 1, (Map.seats[1].table[2] + 1) * 8, 40)
    addF("table", 3, (Map.seats[3].table[2] + 1) * 8, 41)
    for i, p in ipairs(Map.plants) do addF("plant", i, (p[2] + 1) * 8, 50 + i) end
    self.actorEntries = {}
    self.dl = {}
    self.sortFn = function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.ord < b.ord
    end
    self.clerkActor = { x = Map.counter.staff[1] - 0.5, y = Map.counter.staff[2] + 0.5, dir = "down", moving = false, anim = 0 }
    print("[SceneView] 初始化完成，家具 " .. #self.furn .. " 件")
end

-- ---------------------------------------------------------------- 粒子
function SceneView:Emit(kind, x, y, vx, vy, life, col)
    local p = self.parts[self.partCursor]
    self.partCursor = self.partCursor % MAX_PARTS + 1
    p.alive, p.kind, p.x, p.y, p.vx, p.vy, p.life, p.max = true, kind, x, y, vx, vy, life, life
    p.col = col or C.white
end

function SceneView:Burst(kind, x, y, n, speed, life, col)
    for _ = 1, n do
        local a = random() * math.pi * 2
        local sp = speed * (0.5 + random() * 0.5)
        self:Emit(kind, x, y, cos(a) * sp, sin(a) * sp - speed * 0.3, life * (0.7 + random() * 0.5), col)
    end
end

-- 世界事件 → 特效
function SceneView:HandleEvent(e)
    local wx, wy = e.x * 8, e.y * 8
    if e.kind == "enter" then
        self.bellT = 0
        self:Burst(P_SPARK, 40, 104, 4, 20, 0.5, C.gold)
    elseif e.kind == "coin" then
        for _ = 1, e.n do
            self:Emit(P_COIN, wx + random(-2, 2), wy - 2, (random() - 0.5) * 40, -45 - random() * 25, 0.9, C.gold)
        end
    elseif e.kind == "heart" then
        self:Emit(P_HEART, wx, wy - 14, 0, -12, 1.2, C.red)
        self:Burst(P_SPARK, wx, wy - 12, 3, 14, 0.6, PINK)
    elseif e.kind == "angry" then
        for k = 1, 5 do
            self:Emit(P_STEAM, wx + random(-3, 3), wy - 12 - k, (random() - 0.5) * 10, -14 - random() * 8, 0.9, STEAM)
        end
    elseif e.kind == "confused" then
        self:Burst(P_PUFF, wx, wy - 12, 3, 8, 0.7, PUFF)
    elseif e.kind == "ding" then
        local dk = Config.DRINKS[e.n] or Config.DRINKS[1]
        self:Burst(P_SPARK, wx, wy, 10, 34, 0.7, dk.color)
        self:Burst(P_DROP, wx, wy, 6, 26, 0.6, dk.color)
    elseif e.kind == "deliver" then
        local dk = Config.DRINKS[e.n] or Config.DRINKS[1]
        self:Burst(P_SPARK, wx, wy - 8, 6, 22, 0.6, dk.color)
    elseif e.kind == "stock" then
        self:Burst(P_SPARK, wx, wy, 10, 26, 0.7, C.goldHi)
    end
end

function SceneView:Tick(dt)
    self.t = self.t + dt
    self.bellT = self.bellT + dt
    local e = World.PollEvent()
    while e do
        self:HandleEvent(e)
        e = World.PollEvent()
    end
    if World.paused then return end

    -- 脚下扬尘
    self.dustT = self.dustT - dt
    if self.dustT <= 0 then
        self.dustT = 0.22
        local p = World.player
        if p and p.moving then
            self:Emit(P_DUST, p.x * 8 + random(-2, 2), p.y * 8 + 3, (random() - 0.5) * 6, -4, 0.45, DUST)
        end
        for _, cust in ipairs(World.customers) do
            if cust.moving and random() < 0.5 then
                self:Emit(P_DUST, cust.x * 8 + random(-2, 2), cust.y * 8 + 3, (random() - 0.5) * 6, -4, 0.4, DUST)
            end
        end
    end

    -- 果汁机滴落
    if World.brewDrink then
        local prog = World.brewT / max(0.01, World.brewNeed)
        self.dropT = self.dropT - dt
        if prog > 0.4 and self.dropT <= 0 then
            self.dropT = 0.09
            local dk = Config.DRINKS[World.brewDrink]
            -- 出汁嘴（吧台左缘 +12.5）滴进杯口
            self:Emit(P_DROP, Map.bar.c * 8 + 12.5, Map.bar.r * 8 - 6.5, 0, 10, 0.22, dk.color)
        end
    end

    for i = 1, MAX_PARTS do
        local p = self.parts[i]
        if p.alive then
            p.life = p.life - dt
            if p.life <= 0 then
                p.alive = false
            else
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
                if p.kind == P_COIN or p.kind == P_DROP then
                    p.vy = p.vy + 140 * dt
                elseif p.kind == P_STEAM or p.kind == P_PUFF then
                    p.vx = p.vx * 0.96
                end
            end
        end
    end
end

-- ---------------------------------------------------------------- 点击
function SceneView:HandleTap(x, y)
    if World.paused then return end
    local z = self.z
    local wx = (x - self.ox) / z
    local wy = (y - self.oy) / z
    local c, r = floor(wx / 8), floor(wy / 8)
    local fy = wy / 8 - r
    -- 书架向上伸出 5 像素：点在书架上方格子的下半部也算点书架
    local kBelow = Map.Kind(c, r + 1)
    if kBelow == "shelf" and fy > 0.35 then r = r + 1 end
    if r < 0 then r = 0 end
    World.Tap(c, r)
end

-- ---------------------------------------------------------------- 时间
local function DayFrac()
    return min(1, State.data.dayTime / Config.DAY_LENGTH)
end

local function SkyColor(f)
    if World.phase ~= "open" then return SKY.night end
    if f < 0.2 then return SKY.morning end
    if f < 0.7 then return SKY.noon end
    return SKY.evening
end

-- ---------------------------------------------------------------- 背景 / 墙 / 地面
function SceneView:DrawBackdrop(l)
    if not Art.Tile(nv, "scene_brick", l.x, l.y, l.w, l.h, Z / 2, OX, OY) then
        Pix.Rect(nv, l.x, l.y, l.w, l.h, C.wood0)
        -- 店外深色砖缝
        local step = 6 * Z
        nvgBeginPath(nv)
        local yy = l.y
        local row = 0
        while yy < l.y + l.h do
            nvgRect(nv, l.x, floor(yy), l.w, 1)
            local off = (row % 2) * step // 2
            local xx = l.x + off
            while xx < l.x + l.w do
                nvgRect(nv, floor(xx), floor(yy), 1, step // 2)
                xx = xx + step
            end
            yy = yy + step // 2
            row = row + 1
        end
        nvgFillColor(nv, Pix.rgba(C.ink, 90))
        nvgFill(nv)
    end
    -- 招牌（有空间才画）
    local signY = OY + MAP_TOP * Z - 34
    if signY > l.y + 2 then
        local cx = OX + MAP_W * Z // 2
        local sx, sy = cx - 22 * Z / 2, signY - 6
        if Art.DrawScaled(nv, "sign_board", sx, sy, Z / 2) then
            local sm = Art.Meta("sign_board")
            local tc = sm and sm.textCenter
            local tx = tc and (sx + tc[1] * Z / 2) or cx
            local ty = tc and (sy + tc[2] * Z / 2 - 6) or (signY + 7)
            Pix.Text(nv, tx, ty, "拾页书店", 12, C.cream, "center")
        else
            Pix.Rect(nv, cx - 30, signY - 6, 2, 8, C.ink)
            Pix.Rect(nv, cx + 28, signY - 6, 2, 8, C.ink)
            Pix.Panel(nv, cx - 44, signY, 88, 26, SIGN_OPT)
            Pix.Text(nv, cx, signY + 7, "拾页书店", 12, C.cream, "center")
        end
    end
end

function SceneView:DrawWall(f, bgArt)
    local decor = State.ActiveDecor()
    if not bgArt then
        -- 墙纸（按装修主题切换色调）
        W(0, MAP_TOP, MAP_W, 20, decor.wall or WALLPAPER)
        for x = 1, MAP_W - 1, 4 do W(x, MAP_TOP, 1, 14, decor.wallHi or WALLPAPER_HI) end
        -- 护墙板
        W(0, 2, MAP_W, 6, C.wood2)
        W(0, 2, MAP_W, 1, C.wood3)
        for x = 0, MAP_W - 1, 10 do W(x, 3, 1, 5, C.wood1) end
        W(0, 7, MAP_W, 1, C.wood0)
    end
    -- 窗户
    local sky = SkyColor(f)
    local wm = Art.Meta("window")
    local wg = wm and wm.glass
    for _, col in ipairs(Map.windows) do
        local x0 = col * 8
        if T("window", x0, -9) then
            local gx = wg and (x0 + wg[1] / 2) or (x0 + 2)
            local gy = wg and (-9 + wg[2] / 2) or -7
            local gw = wg and (wg[3] / 2) or 4
            local gh = wg and (wg[4] / 2) or 10
            W(gx, gy, gw, gh, sky)
            W(gx, gy, gw, 1, SKY_HI, 120)
            W(gx + floor(gw / 2), gy, 1, gh, C.cream)
            W(gx, gy + floor(gh * 0.4), gw, 1, C.cream)
            W(gx, gy + 1, 1, 2, C.white, 140)
        else
            W(x0, -9, 8, 14, C.ink)
            W(x0 + 1, -8, 6, 12, C.cream)
            W(x0 + 2, -7, 4, 10, sky)
            W(x0 + 2, -7, 4, 1, SKY_HI, 120)
            W(x0 + 4, -7, 1, 10, C.cream)
            W(x0 + 2, -3, 4, 1, C.cream)
            W(x0 + 2, -6, 1, 2, C.white, 140)
            W(x0, 4, 8, 1, C.wood4)
        end
    end
    -- 挂钟（指针跟营业时间走，×2 半像素）
    local cm = Art.Meta("clock")
    local hasClock = T("clock", 30, -9)
    if not hasClock then
        W(30, -9, 7, 7, C.ink)
        W(31, -8, 5, 5, C.cream)
    end
    local cx = (cm and cm.center) and (60 + cm.center[1]) or 67
    local cy = (cm and cm.center) and (-18 + cm.center[2]) or -11
    local hour, minute = World.Clock()
    local ha = (hour % 12) / 12 * math.pi * 2
    local ma = minute / 60 * math.pi * 2
    Hp(cx + floor(sin(ha) * 1.5 + 0.5), cy - floor(cos(ha) * 1.5 + 0.5), 1, 1, C.textDk)
    Hp(cx + floor(sin(ha) * 2.5 + 0.5), cy - floor(cos(ha) * 2.5 + 0.5), 1, 1, C.textDk)
    Hp(cx + floor(sin(ma) * 2.2 + 0.5), cy - floor(cos(ma) * 2.2 + 0.5), 1, 1, C.red)
    Hp(cx + floor(sin(ma) * 3.8 + 0.5), cy - floor(cos(ma) * 3.8 + 0.5), 1, 1, C.red)
    Hp(cx, cy, 1, 1, C.textDk)
    -- 串灯电线 + 灯泡
    for x = 0, MAP_W - 1, 2 do
        local sag = floor(sin((x % 20) / 20 * math.pi) * 2)
        W(x, MAP_TOP + 1 + sag, 2, 1, C.ink, 160)
    end
    local lit = World.phase ~= "open" or f > 0.6 or decor.id == "midnight"
    local themeBulb = decor.bulb or BULBS[1]
    for k = 0, 12 do
        local x = 3 + k * 6
        local sag = floor(sin((x % 20) / 20 * math.pi) * 2)
        local col = (k % 2 == 0 and decor.id ~= "classic") and themeBulb or BULBS[k % 4 + 1]
        local on = lit and ((floor(self.t * 2) + k) % 5 ~= 0)
        W(x, MAP_TOP + 2 + sag, 1, 2, col, on and 255 or 110)
    end
end

function SceneView:DrawFloor(f, bgArt)
    local decor = State.ActiveDecor()
    if not bgArt then
        -- 木地板：底色 + 交错板条 + 接缝（按装修主题切换色调）
        W(0, 8, MAP_W, 96, decor.floorA or C.floorA)
        nvgBeginPath(nv)
        for k = 0, 23 do
            if k % 2 == 1 then nvgRect(nv, OX, OY + (8 + k * 4) * Z, MAP_W * Z, 4 * Z) end
        end
        nvgFillColor(nv, Pix.rgba(decor.floorB or C.floorB))
        nvgFill(nv)
        nvgBeginPath(nv)
        for k = 0, 23 do
            local y = 8 + k * 4
            nvgRect(nv, OX, OY + (y + 3) * Z, MAP_W * Z, Z)
            local off = (k % 2) * 4 + ((k // 2) % 2) * 2
            for x = off, MAP_W - 1, 8 do
                nvgRect(nv, OX + x * Z, OY + y * Z, Z, 3 * Z)
            end
        end
        nvgFillColor(nv, Pix.rgba(C.floorLn, 150))
        nvgFill(nv)
        -- 侧墙阴影
        W(0, 8, 1, 96, C.wood0)
        W(MAP_W - 1, 8, 1, 96, C.wood0)
        W(0, 8, MAP_W, 1, C.ink, 70)

        -- 阅读区地毯
        local rx, ry, rw, rh = 43, 36, 34, 32
        W(rx, ry, rw, rh, C.rugEdge)
        W(rx + 1, ry + 1, rw - 2, rh - 2, decor.rug or C.rug)
        for x = rx + 3, rx + rw - 4, 4 do W(x, ry + 2, 2, 1, C.rugHi) W(x, ry + rh - 3, 2, 1, C.rugHi) end
        W(rx + 3, ry + 4, rw - 6, 1, C.rugEdge, 120)
        W(rx + 3, ry + rh - 5, rw - 6, 1, C.rugEdge, 120)

        -- 门口地垫
        W(32, 104, 16, 8, decor.floorA or C.floorA)
        W(33, 106, 14, 5, decor.rug or C.rug)
        W(34, 107, 12, 3, C.rugHi)
    elseif decor.wash and decor.washA > 0 then
        -- 贴图底图下叠一层轻薄氛围色调，保持贴图细节同时体现装修变化
        Pix.Rect(nv, OX, OY + MAP_TOP * Z, MAP_W * Z, (MAP_BOTTOM - MAP_TOP) * Z, decor.wash, decor.washA)
    end

    -- 窗光：随时间从左往右扫过地板（叠加混合）
    if World.phase == "open" then
        local shaftCol = f > 0.7 and SHAFT_EVE or SHAFT_DAY
        local a = f > 0.7 and 40 or 30
        local dx = -10 + 20 * f
        local add = Pix.BeginAdditive(nv)
        for _, col in ipairs(Map.windows) do
            local x0 = col * 8 + 2
            nvgBeginPath(nv)
            nvgMoveTo(nv, OX + x0 * Z, OY + 8 * Z)
            nvgLineTo(nv, OX + (x0 + 5) * Z, OY + 8 * Z)
            nvgLineTo(nv, OX + (x0 + 5 + dx) * Z, OY + 34 * Z)
            nvgLineTo(nv, OX + (x0 + dx) * Z, OY + 34 * Z)
            nvgClosePath(nv)
            nvgFillColor(nv, Pix.rgba(shaftCol, add and a or floor(a * 0.6)))
            nvgFill(nv)
        end
        Pix.EndAdditive(nv)
    end

    -- 站位标记（收银 / 吧台）：脉动金角
    local pulse = floor(120 + 80 * sin(self.t * 4))
    for _, st in ipairs(STAFF_SPOTS) do
        local x0, y0 = st[1] * 8, st[2] * 8
        W(x0, y0, 2, 1, C.gold, pulse)
        W(x0, y0, 1, 2, C.gold, pulse)
        W(x0 + 6, y0, 2, 1, C.gold, pulse)
        W(x0 + 7, y0, 1, 2, C.gold, pulse)
        W(x0, y0 + 7, 2, 1, C.gold, pulse)
        W(x0, y0 + 6, 1, 2, C.gold, pulse)
        W(x0 + 6, y0 + 7, 2, 1, C.gold, pulse)
        W(x0 + 7, y0 + 6, 1, 2, C.gold, pulse)
    end
end

function SceneView:DrawFrontWall(bgArt)
    if not bgArt then
        W(0, 104, 32, 8, C.wall)
        W(48, 104, 32, 8, C.wall)
        W(0, 104, 32, 1, C.wallHi)
        W(48, 104, 32, 1, C.wallHi)
        for x = 2, 30, 6 do W(x, 106, 4, 1, C.wallDk) end
        for x = 50, 78, 6 do W(x, 106, 4, 1, C.wallDk) end
        -- 门框
        W(31, 102, 2, 10, C.wood1)
        W(47, 102, 2, 10, C.wood1)
        W(31, 102, 18, 1, C.wood2)
    end
    -- 门铃：来客时摆动（×2 半像素）
    local swing = 0
    if self.bellT < 0.8 then swing = floor(sin(self.bellT * 30) * 3 * (1 - self.bellT / 0.8) + 0.5) end
    Hp(80, 205, 1, 2, C.ink)
    Hp(78 + swing, 207, 5, 4, C.ink)
    Hp(79 + swing, 208, 3, 2, C.gold)
    Hp(79 + swing, 208, 1, 1, C.goldHi)
    Hp(80 + swing, 211, 1, 1, C.amberDk)
end

-- ---------------------------------------------------------------- 家具
local function DrawShelfBooks(i, x0, y0, t, useArt)
    local shelf = State.data.shelves[i]
    local sm = useArt and Art.Meta("shelf")
    local slots = sm and sm.slots
    for s = 1, 4 do
        local key = shelf[s]
        if key ~= "" then
            local title, quality = State.BookInfo(key)
            if title then
                local rowIdx = (s <= 2) and 1 or 2
                local sl = slots and slots[rowIdx]
                local hx = x0 * 2 + (sl and sl[1] or 4) + ((s - 1) % 2) * 12
                local hy = (y0 - 5) * 2 + (sl and sl[2] or ((s <= 2) and 4 or 14))
                local g = Config.GENRES[title.genre].color
                local q = quality.id
                local qc = Pix.Q[q]
                -- 10×8 半像素书脊
                Hp(hx, hy, 10, 8, C.ink)
                Hp(hx + 1, hy + 1, 4, 6, g)
                Hp(hx + 5, hy + 2, 3, 5, C.cream)
                Hp(hx + 5, hy + 5, 3, 1, C.paperDk)
                Hp(hx + 8, hy + 1, 1, 6, g)
                Hp(hx + 1, hy + 3, 4, 2, qc)
                Hp(hx + 8, hy + 3, 1, 2, qc)
                if q >= 4 then
                    Hp(hx + 1, hy + 1, 4, 1, C.gold)
                    Hp(hx + 1, hy + 6, 4, 1, C.gold)
                end
                if q == 5 and floor(t * 2 + i + s) % 4 == 0 then
                    Hp(hx + 6, hy - 1, 2, 2, C.white)
                end
            end
        end
    end
end

function SceneView:DrawShelf(i)
    local s = Map.shelves[i]
    local x0, y0 = s.c * 8, s.r * 8
    if not State.ShelfUnlocked(i) then
        if T("shelf_locked", x0, y0 - 5) then return end
        W(x0, y0 - 5, 16, 13, C.ink, 200)
        W(x0 + 1, y0 - 4, 14, 11, LOCK_BODY)
        W(x0 + 2, y0 - 3, 12, 4, LOCK_DARK)
        W(x0 + 2, y0 + 2, 12, 4, LOCK_DARK)
        W(x0 + 2, y0 - 3, 2, 1, LOCK_WEB, 90)
        W(x0 + 2, y0 - 2, 1, 1, LOCK_WEB, 90)
        Sprites.Icon(nv, "lock", OX + (x0 + 5) * Z, OY + (y0 - 3) * Z, max(1, Z // 2))
        return
    end
    local useArt = T("shelf", x0, y0 - 5)
    if not useArt then
        W(x0, y0 - 5, 16, 13, C.ink)
        W(x0 + 1, y0 - 4, 14, 11, C.wood2)
        W(x0 + 1, y0 - 4, 14, 1, C.wood3)
        W(x0 + 2, y0 - 3, 12, 4, C.wood0)
        W(x0 + 2, y0 + 2, 12, 4, C.wood0)
        W(x0 + 1, y0 + 1, 14, 1, C.wood3)
        W(x0 + 1, y0 + 6, 14, 1, C.wood3)
        W(x0 + 1, y0 + 7, 14, 1, C.wood1)
    end
    DrawShelfBooks(i, x0, y0, self.t, useArt)
end

function SceneView:DrawCounter()
    local x0, y0 = Map.counter.c * 8, Map.counter.r * 8
    if not T("counter", x0, y0 - 7) then
        W(x0, y0 - 2, 24, 10, C.ink)
        W(x0, y0 - 1, 24, 3, C.wood4)
        W(x0, y0 - 1, 24, 1, C.cream, 120)
        W(x0, y0 + 2, 24, 5, C.wood2)
        for x = 5, 23, 6 do W(x0 + x, y0 + 2, 1, 5, C.wood1) end
        W(x0, y0 + 7, 24, 1, C.wood0)
        -- 收银机
        W(x0 + 14, y0 - 7, 7, 6, C.ink)
        W(x0 + 15, y0 - 6, 5, 4, C.metalDk)
        W(x0 + 16, y0 - 5, 3, 1, C.green)
        W(x0 + 14, y0 - 2, 7, 1, C.metal)
        -- 台灯 + 书堆
        W(x0 + 3, y0 - 4, 5, 1, C.red)
        W(x0 + 3, y0 - 3, 5, 1, C.blue)
        W(x0 + 3, y0 - 2, 5, 1, C.green)
        W(x0 + 10, y0 - 6, 1, 5, C.ink)
        W(x0 + 9, y0 - 7, 3, 2, C.lamp)
    end
    -- 结账进度
    if World.checkoutT > 0 then
        local v = World.checkoutT / max(0.01, World.checkoutNeed)
        W(x0 + 3, y0 - 12, 18, 3, C.ink)
        W(x0 + 4, y0 - 11, floor(16 * min(1, v) + 0.5), 1, C.green)
    end
end

function SceneView:DrawBar()
    local x0, y0 = Map.bar.c * 8, Map.bar.r * 8
    local t = self.t
    if not T("bar", x0, y0 - 4) then
        -- 台面：薄荷绿条纹前脸
        W(x0, y0 - 2, 24, 10, C.ink)
        W(x0, y0 - 1, 24, 3, C.wood4)
        W(x0, y0 - 1, 24, 1, C.cream, 120)
        W(x0, y0 + 2, 24, 5, C.teal)
        for x = 0, 23, 4 do W(x0 + x, y0 + 2, 2, 5, C.tealDk, 120) end
        W(x0, y0 + 7, 24, 1, C.wood0)
        -- 水果篮
        W(x0 + 1, y0 - 4, 8, 3, C.ink)
        W(x0 + 2, y0 - 3, 6, 1, C.wood3)
    end
    -- 水果篮里的水果（已解锁，8×8 半像素，嵌在篮内）
    local lv = State.Level("menu")
    for k, dk in ipairs(Config.DRINKS) do
        if dk.unlock <= lv then
            local fx = x0 + 1.2 + (k - 1) * 1.3
            Sprites.Fruit(nv, OX + fx * Z, OY + (y0 - 5.3) * Z, Z / 4, dk)
        end
    end

    -- 果汁机
    local drink = World.brewDrink and Config.DRINKS[World.brewDrink]
    local prog = drink and min(1, World.brewT / max(0.01, World.brewNeed)) or 0
    local shake = (drink and floor(t * 40) % 2 == 1) and 1 or 0
    -- 布局（世界像素，相对吧台左缘）：水果篮 1~9 | 杯子 10~13（店主正前方）| 果汁机 15~23（吧台右端）
    local jx = x0 + 15
    local lightOn = drink and true or (floor(t * 1.5) % 2 == 0)
    if T("juicer_base", jx - 3, y0 - 7) then
        local jm = Art.Meta("juicer_base")
        local lt = jm and jm.light
        local lx = lt and (jx - 3 + lt[1] / 2) or (jx + 2)
        local ly = lt and (y0 - 7 + lt[2] / 2) or (y0 - 4)
        local lw = lt and (lt[3] / 2) or 1
        local lh = lt and (lt[4] / 2) or 1
        W(lx, ly, lw, lh, drink and C.red or C.green, lightOn and 255 or 90)
    else
        -- 机座
        W(jx, y0 - 7, 8, 6, C.ink)
        W(jx + 1, y0 - 6, 6, 4, C.metalDk)
        W(jx + 1, y0 - 6, 6, 1, C.metal)
        W(jx + 2, y0 - 4, 1, 1, drink and C.red or C.green, lightOn and 255 or 90)
        -- 出汁嘴朝左，正对下面的杯子
        W(jx - 3, y0 - 7, 3, 1, C.metal)
        W(jx - 3, y0 - 6, 1, 1, C.metalDk)
    end
    -- 玻璃罐（工作时左右震动 1 个基准像素，12×22 半像素）
    JX = OX + (jx + 1) * Z + shake
    JY = OY + (y0 - 18) * Z
    local jarArt = Art.DrawScaled(nv, "juicer_jar", JX, JY, Z / 2)
    local jm = jarArt and Art.Meta("juicer_jar")
    local liq = jm and jm.liquid
    local lx = liq and liq[1] or 2
    local ly = liq and liq[2] or 6
    local lw = liq and liq[3] or 8
    local lh = min(liq and liq[4] or 14, 14)
    if not jarArt then
        Jhl(0, 4, 12, 18, C.ink)
        Jhl(2, 6, 8, 15, C.glass, 150)
        Jhl(2, 2, 8, 2, C.metalDk)
        Jhl(4, 0, 4, 2, C.metalDk)
    end
    if drink then
        local h = floor(2 + (lh - 2) * prog + 0.5)
        local topY = ly + lh - h
        Jhl(lx, topY, lw, h, drink.color)
        Jhl(lx, topY, lw, 1, C.white, 130)
        -- 刀片旋转：4 态交替
        local bf = floor(t * 32) % 4
        local byBlade = ly + lh - 4
        if bf == 0 then
            Jhl(lx + 1, byBlade + 1, lw - 2, 1, C.metal)
        elseif bf == 1 then
            Jhl(lx + 1, byBlade, 2, 2, C.metal)
            Jhl(lx + lw - 3, byBlade + 2, 2, 2, C.white, 190)
        elseif bf == 2 then
            Jhl(lx + lw // 2 - 1, byBlade - 1, 2, 4, C.metal)
        else
            Jhl(lx + lw - 3, byBlade, 2, 2, C.metal)
            Jhl(lx + 1, byBlade + 2, 2, 2, C.white, 190)
        end
        -- 果块翻滚（2×2 半像素）
        local bx = lx + floor((lw - 2) * 0.5 * (1 + sin(t * 26)))
        local by = floor(ly + lh - h * 0.6 - 1.5 * (1 + sin(t * 19)))
        if by >= ly and by + 2 <= ly + lh then Jhl(bx, by, 2, 2, drink.fruitHi) end
        local bx2 = lx + floor((lw - 2) * 0.5 * (1 + cos(t * 22)))
        local by2 = floor(ly + lh - h * 0.45 - 1.5 * (1 + cos(t * 17)))
        if by2 >= ly and by2 + 2 <= ly + lh then Jhl(bx2, by2, 2, 2, drink.fruit) end
        -- 投料：进度刚开始时一颗 8×8 水果从上方落进罐子
        if prog < 0.25 then
            local fy = -8 + prog / 0.25 * 14
            Sprites.Fruit(nv, JX + (lx + 1) * (Z / 2), JY + floor(fy * (Z / 2)), Z / 4, drink)
        end
        Jhl(lx + 1, ly + 1, 1, lh - 3, C.white, 120)
    else
        if not jarArt then Jhl(lx, ly + lh - 2, lw, 2, C.paperDk, 140) end
        Jhl(lx + 1, ly + 1, 1, lh - 3, C.white, 120)
    end
    -- 出汁口下的杯子：12×16 半像素
    local cupX, cupY = x0 + 10, y0 - 6
    if drink then
        local fill = max(0, (prog - 0.4) / 0.6)
        Sprites.Cup(nv, OX + cupX * Z, OY + cupY * Z, Z / 4, drink.color, fill)
    elseif World.dingT < 0.5 then
        local hop = floor(sin(World.dingT / 0.5 * math.pi) * 4)
        local last = Config.DRINKS[World.player.carry or 1] or Config.DRINKS[1]
        Sprites.Cup(nv, OX + cupX * Z, OY + (cupY - hop) * Z, Z / 4, last.color, 1)
    end
    -- 榨汁进度
    if drink then
        W(x0 + 13, y0 - 20, 11, 3, C.ink)
        W(x0 + 14, y0 - 19, floor(9 * prog + 0.5), 1, drink.color)
    end
    if World.dingT < 0.7 then
        local a = floor(255 * (1 - World.dingT / 0.7))
        Pix.TextOutline(nv, OX + (x0 + 11) * Z, OY + (y0 - 16) * Z - floor(World.dingT * 20), "叮!", 12, C.goldHi,
            "center", a)
    end
end

function SceneView:DrawTable(seatIdx)
    local s = Map.seats[seatIdx]
    local x0, y0 = s.table[1] * 8, s.table[2] * 8
    local useArt = T("table", x0, y0 - 2)
    if not useArt then
        W(x0 + 1, y0 + 1, 6, 6, C.ink)
        W(x0, y0 + 2, 8, 4, C.ink)
        W(x0 + 1, y0 + 2, 6, 4, C.wood4)
        W(x0 + 2, y0 + 2, 4, 1, C.cream, 140)
        W(x0 + 3, y0 + 7, 2, 1, C.wood1)
        -- 台灯
        W(x0 + 3, y0 - 1, 2, 3, C.ink)
        W(x0 + 2, y0 - 2, 4, 2, C.lamp)
    end
    -- 已送达的果汁放在桌上（12×16 缩成桌面小杯）
    local tm = useArt and Art.Meta("table")
    local cups = tm and tm.cups
    for k = 0, 1 do
        local occ = World.seatOcc[seatIdx + k]
        if occ and occ.drinkServed and occ.drink then
            local dk = Config.DRINKS[occ.drink]
            local cp = cups and cups[k + 1]
            local cx = cp and (x0 + cp[1] / 2) or (x0 + (k == 0 and 1 or 5))
            local cy = cp and (y0 - 2 + cp[2] / 2) or (y0 + 2)
            Sprites.Cup(nv, OX + floor(cx * Z), OY + floor(cy * Z), Z / 4 * 0.75, dk.color, 1)
        end
    end
end

function SceneView:DrawChair(i)
    local s = Map.seats[i]
    local x0, y0 = s.chair[1] * 8, s.chair[2] * 8
    local locked = i > State.SeatsUnlocked()
    local a = locked and 110 or 255
    if not T("chair", x0, y0 - 1, s.face == "left", a / 255) then
        local back = (s.face == "right") and (x0 + 1) or (x0 + 5)
        W(x0 + 1, y0 + 3, 6, 4, C.ink, a)
        W(x0 + 2, y0 + 3, 4, 2, C.wood3, a)
        W(back, y0 - 1, 2, 7, C.ink, a)
        W(back, y0, 2, 5, C.wood2, a)
        W(x0 + 2, y0 + 7, 1, 1, C.wood0, a)
        W(x0 + 5, y0 + 7, 1, 1, C.wood0, a)
    end
    if locked then
        Sprites.Icon(nv, "lock", OX + (x0 + 1) * Z, OY + (y0 + 1) * Z, max(1, Z // 2))
    end
end

function SceneView:DrawPlant(i)
    local p = Map.plants[i]
    local x0, y0 = p[1] * 8, p[2] * 8
    local sway = (sin(self.t * 1.6 + i * 2) > 0.6) and 1 or 0
    if T("plant_pot", x0, y0 + 3) and T("plant_foliage", x0 + sway * 0.5, y0 - 4) then return end
    W(x0 + 2, y0 + 3, 4, 5, C.ink)
    W(x0 + 2, y0 + 4, 4, 3, C.pot)
    W(x0 + 2, y0 + 4, 4, 1, C.potDk)
    W(x0 + 1 + sway, y0 - 3, 6, 6, C.leafDk)
    W(x0 + 2 + sway, y0 - 4, 4, 5, C.leaf)
    W(x0 + sway, y0, 2, 2, C.leaf)
    W(x0 + 6 + sway, y0 - 1, 2, 2, C.leaf)
    W(x0 + 3 + sway, y0 - 3, 1, 2, LEAF_HI)
end

-- ---------------------------------------------------------------- 人物（16×22 ×2 半像素）
function SceneView:DrawActor(a, pal, isCust)
    local sitting = isCust and a.state == "sit"
    local frame = (a.moving and floor(a.anim * 7) % 2) or 0
    local bob = (frame == 1) and -1 or 0
    local wx, wy = a.x * 8, a.y * 8
    local hs = Z / 2
    -- 12×2 半像素脚底阴影
    Hp(wx * 2 - 6, wy * 2 + 4, 12, 2, C.ink, 70)
    local sx = OX + floor((wx - 4) * Z)
    local sy = OY + floor((wy + 3 - 11) * Z) + bob * max(1, Z // 4)
    if sitting then sy = sy + Z end
    Sprites.Char(nv, sx, sy, hs, pal, a.dir, frame, sitting)
    -- 手里的书 / 阅读中的书（半像素绘制）
    if isCust and a.book then
        local title = State.BookInfo(a.book)
        local g = title and Config.GENRES[title.genre].color or C.red
        if sitting and a.drinkServed then
            local flip = floor(self.t * 0.8 + a.uid) % 3 == 0
            local bx = (a.dir == "left") and 0 or 10
            Pix.Rect(nv, sx + bx * hs, sy + 12 * hs, 6 * hs, 4 * hs, C.ink)
            Pix.Rect(nv, sx + (bx + 1) * hs, sy + 13 * hs, 4 * hs, 2 * hs, C.cream)
            Pix.Rect(nv, sx + (bx + 2) * hs, sy + 13 * hs, 2 * hs, 2 * hs, flip and C.paperDk or g)
        elseif not sitting then
            local bx = (a.dir == "left") and 0 or ((a.dir == "right") and 11 or 12)
            Pix.Rect(nv, sx + bx * hs, sy + 12 * hs, 4 * hs, 6 * hs, C.ink)
            Pix.Rect(nv, sx + (bx + 1) * hs, sy + 13 * hs, 2 * hs, 4 * hs, g)
        end
    end
end

-- ---------------------------------------------------------------- 气泡 / 提示
local function BubbleBox(bx, by, edge)
    W(bx, by, 10, 8, C.ink)
    W(bx + 1, by + 1, 8, 6, edge or C.cream)
    W(bx + 4, by + 8, 2, 1, C.ink)
end

function SceneView:DrawBubble(cust)
    local b = cust.bubble
    if not b then return end
    if (b == "heart" or b == "angry") and cust.bubbleT > 1.2 then return end
    local bob = (floor(self.t * 2 + cust.uid) % 2 == 0) and 0 or 1
    local saveOY = OY
    OY = OY - bob

    local bm = Art.Meta("bubble")
    local useArt = bm and Art.Has("bubble")
    local bx, by
    if useArt then
        bx = floor(cust.x * 8 - 6)
        by = floor(cust.y * 8 - 22)
        if cust.state == "sit" then by = by + 1 end
        useArt = T("bubble", bx, by)
    end

    if useArt then
        local inn = bm.inner
        local rx = OX + (bx + (inn and inn[1] or 2) / 2) * Z
        local ry = OY + (by + (inn and inn[2] or 2) / 2) * Z
        local rw = (inn and inn[3] or 20) / 2 * Z
        local rh = (inn and inn[4] or 16) / 2 * Z
        if b == "drink" then
            local dk = Config.DRINKS[cust.drink] or Config.DRINKS[1]
            local s = min(rw / 14, rh / 18)
            Sprites.Cup(nv, rx + floor((rw - 12 * s) / 2), ry + floor((rh - 16 * s) / 2), s, dk.color, 1)
        else
            local ic = BUBBLE_ICON[b]
            if ic then
                local isz = (Z >= 3) and 24 or 12
                local ix = rx + floor((rw - isz) / 2)
                local iy = ry + floor((rh - isz) / 2)
                Sprites.Icon(nv, ic, ix, iy, isz // 12)
            end
        end
    else
        bx = floor(cust.x * 8 - 5)
        by = floor(cust.y * 8 - 19)
        if cust.state == "sit" then by = by + 1 end
        if b == "angry" then
            BubbleBox(bx, by, BUBBLE_ANGRY)
            W(bx + 4, by + 1, 2, 4, C.red)
            W(bx + 4, by + 6, 2, 1, C.red)
        else
            BubbleBox(bx, by)
            if b == "buy" then
                W(bx + 4, by + 2, 2, 4, C.gold)
                W(bx + 3, by + 3, 4, 2, C.gold)
                W(bx + 4, by + 3, 1, 1, C.goldHi)
                W(bx + 5, by + 4, 1, 1, C.amberDk)
            elseif b == "rent" then
                W(bx + 2, by + 2, 6, 4, C.blue)
                W(bx + 2, by + 2, 3, 3, C.cream)
                W(bx + 5, by + 2, 3, 3, C.white)
                W(bx + 4, by + 2, 1, 4, C.wood1)
            elseif b == "drink" then
                local dk = Config.DRINKS[cust.drink] or Config.DRINKS[1]
                W(bx + 3, by + 2, 4, 5, C.ink)
                W(bx + 4, by + 3, 2, 3, dk.color)
                W(bx + 5, by + 1, 1, 2, C.red)
            elseif b == "confused" then
                W(bx + 3, by + 1, 3, 1, C.textDk)
                W(bx + 5, by + 2, 1, 1, C.textDk)
                W(bx + 4, by + 3, 1, 2, C.textDk)
                W(bx + 4, by + 6, 1, 1, C.textDk)
            elseif b == "heart" then
                W(bx + 2, by + 2, 2, 2, C.red)
                W(bx + 6, by + 2, 2, 2, C.red)
                W(bx + 3, by + 3, 4, 2, C.red)
                W(bx + 4, by + 5, 2, 1, C.red)
            end
        end
    end
    -- 耐心条
    local waiting = (b == "buy" or b == "rent") or (b == "drink" and not cust.drinkServed)
    if waiting and cust.patienceMax > 0 then
        local v = max(0, cust.patience / cust.patienceMax)
        local col = (v > 0.5) and C.green or ((v > 0.25) and C.amber or C.red)
        if v > 0.25 or floor(self.t * 6) % 2 == 0 then
            local bw = useArt and 12 or 10
            W(bx, by - 3, bw, 2, C.ink)
            W(bx + 1, by - 3, max(1, floor((bw - 2) * v + 0.5)), 1, col)
        end
    end
    OY = saveOY
end

function SceneView:DrawHintArrow()
    local ht = World.hintTarget
    if not ht.kind then return end
    local x, y
    if ht.kind == "counter" then
        x, y = Map.counter.staff[1] * 8 + 4, Map.counter.staff[2] * 8 - 6
    elseif ht.kind == "bar" then
        x, y = Map.bar.staff[1] * 8 + 4, Map.bar.staff[2] * 8 - 6
    elseif ht.kind == "shelf" then
        local s = Map.shelves[ht.idx]
        x, y = s.c * 8 + 8, s.r * 8 - 12
    elseif ht.kind == "seat" then
        local s = Map.seats[ht.idx]
        x, y = s.chair[1] * 8 + 4, s.chair[2] * 8 - 18
    else
        return
    end
    local b = floor(sin(self.t * 6) * 2.5 + 0.5)
    local hx, hy = x * 2, y * 2 + b
    Hp(hx - 5, hy - 2, 11, 6, C.ink)
    Hp(hx - 4, hy + 4, 9, 2, C.ink)
    Hp(hx - 2, hy + 6, 5, 2, C.ink)
    Hp(hx - 4, hy - 1, 9, 5, C.gold)
    Hp(hx - 2, hy + 4, 5, 2, C.gold)
    Hp(hx - 1, hy + 6, 3, 1, C.gold)
    Hp(hx - 3, hy, 3, 2, C.goldHi)
end

function SceneView:DrawTapMark()
    local m = World.tapMark
    if m.t > 0.45 then return end
    local k = floor(m.t / 0.45 * 3)
    local a = floor(220 * (1 - m.t / 0.45))
    local x0, y0 = m.c * 8 - k, m.r * 8 - k
    local s = 8 + 2 * k
    W(x0, y0, 2, 1, C.white, a)
    W(x0, y0, 1, 2, C.white, a)
    W(x0 + s - 2, y0, 2, 1, C.white, a)
    W(x0 + s - 1, y0, 1, 2, C.white, a)
    W(x0, y0 + s - 1, 2, 1, C.white, a)
    W(x0, y0 + s - 2, 1, 2, C.white, a)
    W(x0 + s - 2, y0 + s - 1, 2, 1, C.white, a)
    W(x0 + s - 1, y0 + s - 2, 1, 2, C.white, a)
end

function SceneView:DrawParticles()
    for i = 1, MAX_PARTS do
        local p = self.parts[i]
        if p.alive then
            local a = p.life / p.max
            local x, y = p.x, p.y
            if p.kind == P_DUST then
                W(x, y, 1, 1, p.col, floor(160 * a))
            elseif p.kind == P_COIN then
                local spin = floor(self.t * 12 + i) % 2
                W(x - (spin == 0 and 1 or 0.5), y - 1, spin == 0 and 2 or 1, 2, C.gold, floor(255 * min(1, a * 2)))
                W(x - 0.5, y - 1, 0.5, 0.5, C.goldHi, floor(255 * min(1, a * 2)))
            elseif p.kind == P_SPARK then
                local al = floor(255 * a)
                W(x, y - 1, 1, 3, p.col, al)
                W(x - 1, y, 3, 1, p.col, al)
            elseif p.kind == P_HEART then
                local al = floor(255 * a)
                W(x - 2, y, 2, 2, C.red, al)
                W(x + 1, y, 2, 2, C.red, al)
                W(x - 1, y + 1, 3, 2, C.red, al)
                W(x, y + 3, 1, 1, C.red, al)
            elseif p.kind == P_STEAM then
                local sz = (a > 0.5) and 2 or 1
                W(x, y, sz, sz, p.col, floor(200 * a))
            elseif p.kind == P_DROP then
                W(x, y, 1, 1, p.col, floor(255 * min(1, a * 2)))
            elseif p.kind == P_PUFF then
                local sz = (a > 0.5) and 3 or 2
                W(x - sz / 2, y - sz / 2, sz, sz, p.col, floor(180 * a))
            end
        end
    end
end

local FLOAT_COL = { gold = C.gold, red = C.red, green = C.green, blue = C.blue }
function SceneView:DrawFloats()
    for _, f in ipairs(World.floats) do
        if f.active then
            local a = (f.t < 0.9) and 255 or floor(255 * max(0, 1 - (f.t - 0.9) / 0.4))
            local pop = (f.t < 0.12) and 2 or 0
            Pix.TextOutline(nv, OX + f.x * 8 * Z, OY + f.y * 8 * Z - pop, f.text, 12,
                FLOAT_COL[f.color] or C.gold, "center", a)
        end
    end
end

-- ---------------------------------------------------------------- 光照
function SceneView:DrawLighting(f)
    local decor = State.ActiveDecor()
    local x, y, w, h = OX, OY + MAP_TOP * Z, MAP_W * Z, (MAP_BOTTOM - MAP_TOP) * Z
    local lampK
    if World.phase ~= "open" then
        Pix.Rect(nv, x, y, w, h, C.night, 80)
        lampK = 1
    elseif f > 0.7 then
        Pix.Rect(nv, x, y, w, h, C.dusk, floor(14 + 40 * (f - 0.7) / 0.3))
        lampK = 0.5 + 0.5 * (f - 0.7) / 0.3
    else
        lampK = (decor.id == "midnight") and 0.42 or 0.22
    end
    local add = Pix.BeginAdditive(nv)
    lampAlpha = floor((add and 70 or 40) * lampK)
    local lampCol = (decor.id ~= "classic" and decor.bulb) or C.lamp
    Pix.Glow(nv, OX + 60 * Z, OY + 38 * Z, 16 * Z, lampCol, lampAlpha)
    Pix.Glow(nv, OX + 60 * Z, OY + 54 * Z, 16 * Z, lampCol, lampAlpha)
    Pix.Glow(nv, OX + 10 * Z, OY + 74 * Z, 14 * Z, lampCol, lampAlpha)
    Pix.Glow(nv, OX + 70 * Z, OY + 72 * Z, 12 * Z, lampCol, lampAlpha)
    if lampK > 0.4 then
        for k = 0, 12, 2 do Lamp(3 + k * 6, MAP_TOP + 3, 5) end
    end
    Pix.EndAdditive(nv)
end

-- ---------------------------------------------------------------- 主绘制
function SceneView:PushActor(n, a, pal, isCust)
    local na = self.na + 1
    self.na = na
    local e = self.actorEntries[na]
    if not e then
        e = { kind = "actor" }
        self.actorEntries[na] = e
    end
    e.ref, e.pal, e.isCust = a, pal, isCust
    e.y = a.y * 8 + 3 + ((isCust and a.state == "sit") and 0.5 or 0)
    e.ord = 1000 + na
    n = n + 1
    self.dl[n] = e
    return n
end

function SceneView:Render(nvg)
    local l = self:GetAbsoluteLayout()
    nv = nvg
    Art.Tick(nvg)
    -- 世界像素倍数：整数，保证 80×124 放得下
    local z = floor(min(l.w / MAP_W, l.h / (MAP_BOTTOM - MAP_TOP)))
    z = max(2, z)
    Z = z
    OX = floor(l.x + (l.w - MAP_W * z) / 2)
    OY = floor(l.y + (l.h - (MAP_BOTTOM - MAP_TOP) * z) / 2) - MAP_TOP * z
    self.ox, self.oy, self.z = OX, OY, z
    local f = DayFrac()

    self:DrawBackdrop(l)
    local bgArt = T("scene_bg", 0, MAP_TOP)
    self:DrawWall(f, bgArt)
    self:DrawFloor(f, bgArt)
    self:DrawFrontWall(bgArt)

    -- 家具 + 人物按脚底 y 排序
    local dl = self.dl
    local n = 0
    for _, e in ipairs(self.furn) do
        n = n + 1
        dl[n] = e
    end
    self.na = 0
    n = self:PushActor(n, World.player, Sprites.PAL_PLAYER, false)
    if State.HasClerk() then n = self:PushActor(n, self.clerkActor, Sprites.PAL_CLERK, false) end
    for _, cust in ipairs(World.customers) do n = self:PushActor(n, cust, cust.pal, true) end
    for k = n + 1, #dl do dl[k] = nil end
    table.sort(dl, self.sortFn)

    for k = 1, n do
        local e = dl[k]
        local kind = e.kind
        if kind == "actor" then
            self:DrawActor(e.ref, e.pal, e.isCust)
        elseif kind == "shelf" then
            self:DrawShelf(e.idx)
        elseif kind == "counter" then
            self:DrawCounter()
        elseif kind == "bar" then
            self:DrawBar()
        elseif kind == "chair" then
            self:DrawChair(e.idx)
        elseif kind == "table" then
            self:DrawTable(e.idx)
        elseif kind == "plant" then
            self:DrawPlant(e.idx)
        end
    end

    self:DrawLighting(f)

    -- 店主手上的果汁（12×16 半像素）
    local p = World.player
    if p.carry then
        local dk = Config.DRINKS[p.carry]
        local hop = (floor(self.t * 3) % 2 == 0) and 0 or 1
        Sprites.Cup(nv, OX + floor((p.x * 8 - 1.5) * Z), OY + floor((p.y * 8 - 17 - hop) * Z), Z / 4,
            dk.color, 1)
    end
    for _, cust in ipairs(World.customers) do self:DrawBubble(cust) end
    self:DrawHintArrow()
    self:DrawTapMark()
    self:DrawParticles()
    self:DrawFloats()
end

return SceneView
