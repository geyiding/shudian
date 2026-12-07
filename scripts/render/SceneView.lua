-- ============================================================================
-- SceneView.lua  V5 自由建造大书店渲染、3 层温馨光影与交互式装修画布
--
-- 特性：
--   * 32-bit 高精像素原画（density=4，柔和暗棕轮廓线 + 温润低对比橡木地板 + 复古地毯）
--   * 三层光影：建筑接触阴影 + 拱窗斜射金色晨昏日光（nvgLinearGradient）+ 落地灯/台灯/街灯暖光晕
--   * 自由建造画布：毛坯地板网格 + 门口禁挡框 + 选中金框 + 绿/红防堵实时虚影与拖拽
--   * 严格零堆分配：家具排序池、角色池、粒子、字串全预建，不触发 Widget SetX 属性路由
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Outing = require("game/Outing")
local Salon = require("game/Salon")
local Map = require("game/Map")
local World = require("game/World")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Art = require("render/Art")
local Camera = require("render/Camera")
local Theme = require("ui/Theme")
local Hud = require("ui/Hud")

local floor, sin, cos, random, max, min, abs = math.floor, math.sin, math.cos, math.random, math.max, math.min, math.abs
local C = Pix.C
local TC = Theme.C

local MAP_W = Map.COLS * 8
local MAP_H = Map.ROWS * 8
local MAP_TOP = -16
local MAP_BOTTOM = MAP_H
local MAX_PARTS = 240

local SceneView = UI.Widget:Extend("SceneView")

-- 当前帧绘制上下文
local nv, OX, OY, Z = nil, 0, 0, 2.5
local function W(x, y, w, h, c, a)
    Pix.Rect(nv, OX + x * Z, OY + y * Z, w * Z, h * Z, c, a)
end
local function Hp(x, y, w, h, c, a)
    local hs = Z * 0.5
    Pix.Rect(nv, OX + x * hs, OY + y * hs, w * hs, h * hs, c, a)
end
local function T(name, wx, wy, flipX, alpha)
    local e = Art.Meta(name)
    local d = (e and e.density) or 2
    return Art.DrawScaled(nv, name, OX + wx * Z, OY + wy * Z, Z / d, alpha, flipX)
end
local function Tile(name, x, y, w, h)
    local e = Art.Meta(name)
    local d = (e and e.density) or 2
    return Art.Tile(nv, name, x, y, w, h, Z / d, OX, OY)
end
local function DrawSpriteBox(name, wx, wy, ww, wh, flipX, alpha)
    return Art.Draw(nv, name, OX + wx * Z, OY + wy * Z, ww * Z, wh * Z, alpha, flipX)
end
local function DrawSpriteFrame(name, col, row, wx, wy, ww, wh, flipX, alpha)
    local e = Art.Meta(name)
    if e and e.fw and e.fh then
        return Art.Sub(nv, name, col * e.fw, row * e.fh, e.fw, e.fh, OX + wx * Z, OY + wy * Z, ww * Z, wh * Z, alpha, flipX)
    end
    return Art.Draw(nv, name, OX + wx * Z, OY + wy * Z, ww * Z, wh * Z, alpha, flipX)
end

-- 柔和暗棕接触阴影（椭圆贴地）
local SHADOW_COL = { 34, 18, 10 }
local function ContactShadow(wx, wy, ww, wh, alpha)
    nvgBeginPath(nv)
    nvgEllipse(nv, OX + (wx + ww * 0.5) * Z, OY + (wy + wh * 0.5) * Z, ww * 0.48 * Z, max(1.5, wh * 0.42) * Z)
    nvgFillColor(nv, Pix.rgba(SHADOW_COL, alpha or 68))
    nvgFill(nv)
end

local BUBBLE_ICON = {
    buy = "coin",
    rent = "book_open",
    confused = "search",
    angry = "anger",
    heart = "heart",
}

local JX, JY = 0, 0
local function Jhl(rx, ry, rw, rh, c, a)
    local hs = Z * 0.5
    Pix.Rect(nv, JX + rx * hs, JY + ry * hs, rw * hs, rh * hs, c, a)
end

local lampAlpha = 0
local function Lamp(wx, wy, r, col)
    Pix.Glow(nv, OX + wx * Z, OY + wy * Z, r * Z, col or C.lamp, lampAlpha)
end

-- 配色常量（温润低饱和）
local WALLPAPER = { 242, 229, 202 }
local WALLPAPER_HI = { 248, 239, 218 }
local WAINSCOT_COL = { 172, 124, 78 }
local WAINSCOT_DK = { 126, 84, 50 }
local FLOOR_WOOD_A = { 206, 158, 104 }
local FLOOR_WOOD_B = { 196, 148, 96 }
local FLOOR_WOOD_LN = { 166, 118, 72 }
local STREET_A = { 188, 174, 156 }
local STREET_B = { 166, 152, 134 }
local CURB_COL = { 222, 210, 190 }
local BRICK_WARM = { 134, 86, 62 }
local BRICK_LINE = { 92, 58, 42 }
local SIDEWALL_OUT = { 76, 46, 30 }
local SIDEWALL_IN = { 132, 86, 54 }
local SIDEWALL_HI = { 178, 128, 84 }

local SKY = {
    morning = { 232, 240, 218 },
    noon = { 255, 242, 198 },
    evening = { 255, 184, 112 },
    night = { 54, 68, 118 },
}
local SKY_HI = { 255, 252, 236 }
local SHAFT_MORNING = { 255, 246, 208 }
local SHAFT_DAY = { 255, 238, 184 }
local SHAFT_EVE = { 255, 174, 92 }
local SHAFT_NIGHT = { 126, 156, 224 }
local DUST = { 228, 202, 166 }
local STEAM = { 236, 120, 100 }
local PUFF = { 200, 196, 190 }
local PINK = { 255, 150, 170 }
local LOCK_ZONE_OV = { 46, 34, 28 }
local LEAF_HI = { 160, 220, 130 }
local BUBBLE_ANGRY = { 255, 200, 190 }
local SIGN_OPT = { frame = C.wood1, fill = C.wood3, fillLo = C.wood2, border = 2 }
local BULBS = { { 255, 220, 132 }, { 255, 246, 220 }, { 255, 210, 152 }, { 255, 186, 126 } }
local SOFA_BODY, SOFA_HI, SOFA_ARM = { 172, 68, 62 }, { 198, 92, 84 }, { 116, 68, 46 }
local CAB_GLASS, CAB_TRIM = { 188, 228, 244 }, { 232, 186, 86 }
local OPT_SIGN_TXT = { bold = true, outline = TC.woodDk, outlineW = 1.5, alpha = 255 }
local OPT_SIGN_SUB = { bold = true, alpha = 255 }

local GRID_LINE = { 255, 246, 220 }
local BUILD_SEL = { 255, 214, 72 }
local BUILD_OK = { 82, 196, 110 }
local BUILD_BAD = { 222, 76, 72 }
local DOOR_MAT_FRAME = { 255, 216, 120 }

local SAY_BG_CUST    = { 255, 250, 234 }
local SAY_BD_CUST    = { 112, 74, 42 }
local SAY_TXT_CUST   = { 68, 42, 22 }
local SAY_BG_WARN    = { 255, 226, 218 }
local SAY_BD_WARN    = { 196, 62, 52 }
local SAY_TXT_WARN   = { 154, 34, 28 }
local SAY_BG_ANGRY   = { 252, 206, 200 }
local SAY_BD_ANGRY   = { 184, 36, 32 }
local SAY_TXT_ANGRY  = { 142, 20, 18 }
local SAY_BG_STAFF   = { 232, 248, 236 }
local SAY_BD_STAFF   = { 58, 128, 76 }
local SAY_TXT_STAFF  = { 30, 88, 46 }
local SAY_BG_PLAYER  = { 255, 242, 204 }
local SAY_BD_PLAYER  = { 176, 114, 32 }
local SAY_TXT_PLAYER = { 104, 58, 14 }
local SAY_BG_SALON   = { 255, 248, 224 }
local SAY_BD_SALON   = { 196, 138, 44 }
local SAY_TXT_SALON  = { 114, 62, 16 }
local OPT_SAY        = { bold = true, alpha = 255 }
local OPT_SAY_FADE   = { bold = true, alpha = 155 }
local SAY_W          = {}

-- 扩展区域顺序（不再在室内画红绳路障，改用 4 阶完整围合店铺）
local EXPAND_ZONES = { "reading", "gallery", "corridor" }

local CHAR_SPRITES = {
    student = "char_student",
    worker = "char_worker",
    bookworm = "char_worker",
    collector = "char_collector",
}
local PED_SPRITES = { "char_student", "char_worker", "char_collector" }

local P_DUST, P_COIN, P_SPARK, P_HEART, P_STEAM, P_DROP, P_PUFF = 1, 2, 3, 4, 5, 6, 7

-- ---------------------------------------------------------------------------
-- 生命周期与建造输入
-- ---------------------------------------------------------------------------
local function HitBuildGhost(b, x, y)
    if not b.active or not b.placingType then return false end
    local w, h = Map.ItemFootprint(b.placingType, b.placingRot or 0)
    local wx, wy = Camera.ToWorld(x, y)
    local tc, tr = wx / 8, wy / 8
    return tc >= b.ghostC - 0.6 and tc <= b.ghostC + w + 0.6
       and tr >= b.ghostR - 1.2 and tr <= b.ghostR + h + 0.6
end

function SceneView:Init(props)
    props = props or {}
    props.onPointerDown = function(event, widget)
        if Hud.IsBlocking() then return end
        local b = widget.build_
        if b.active and b.placingType and HitBuildGhost(b, event.x, event.y) then
            b.dragGhost = true
            local wx, wy = Camera.ToWorld(event.x, event.y)
            b.lastDragC = floor(wx / 8)
            b.lastDragR = floor(wy / 8)
            return
        end
        Camera.OnPointerDown(event.pointerId or 1, event.x, event.y)
    end
    props.onPointerMove = function(event, widget)
        if Hud.IsBlocking() then return end
        local b = widget.build_
        local st = Map.StageBounds(State.ShopStage())
        if b.active and b.dragGhost then
            local wx, wy = Camera.ToWorld(event.x, event.y)
            local c = max(st.c0, min(st.c1, floor(wx / 8)))
            local r = max(st.r0, min(st.r1, floor(wy / 8)))
            if c ~= b.lastDragC or r ~= b.lastDragR then
                b.lastDragC, b.lastDragR = c, r
                if widget.onBuildDragTile then widget.onBuildDragTile(c, r) end
            end
            return
        end
        Camera.OnPointerMove(event.pointerId or 1, event.x, event.y)
    end
    props.onPointerUp = function(event, widget)
        local b = widget.build_
        if b.dragGhost then
            b.dragGhost = false
            return
        end
        if Hud.IsBlocking() then return end
        local res = Camera.OnPointerUp(event.pointerId or 1, event.x, event.y)
        if res == "tap" then widget:HandleTap(event.x, event.y) end
    end
    props.onPointerCancel = function(event, widget)
        widget.build_.dragGhost = false
        Camera.OnPointerCancel(event.pointerId or 1)
    end
    UI.Widget.Init(self, props)

    local initSt = Map.StageBounds(State.ShopStage())
    Camera.Init(MAP_W, MAP_H, initSt.defCx, initSt.defCy, initSt.wallTopY, initSt.defZ)
    Camera.SetRoomBounds(initSt.x0, initSt.wallTopY, initSt.x1, MAP_BOTTOM, initSt.defCx, initSt.defCy, initSt.defZ, true)
    self.lastStage = State.ShopStage()
    self.t = 0
    self.ox, self.oy, self.z = 0, 0, initSt.defZ
    self.bellT = 99
    self.dustT = 0
    self.dropT = 0

    self.zoneAnim = { id = nil, t = 0, dur = 1.2 }
    self.collectorFx = { active = false, x = 0, y = 0, t = 0, dur = 1.6 }
    self.zoneSignHits = {}
    self.speechBoxes = {}
    for i = 1, 32 do self.speechBoxes[i] = { x = 0, y = 0, w = 0, h = 0 } end
    self.nSpeech = 0
    -- 注意：字段名带下划线 build_，绝不命名为 build 避免 Widget.__newindex 与 setter 冲突
    self.build_ = {
        active = false,
        selectedUid = nil,
        placingType = nil,
        placingRot = 0,
        ghostC = 4,
        ghostR = 16,
        ghostValid = false,
        ghostReason = nil,
        dragGhost = false,
        lastDragC = -1,
        lastDragR = -1,
    }
    self.onBuildTapTile = nil
    self.onBuildDragTile = nil

    self.parts = {}
    for i = 1, MAX_PARTS do
        self.parts[i] = { alive = false, kind = 0, x = 0, y = 0, vx = 0, vy = 0, life = 0, max = 1, col = C.white }
    end
    self.partCursor = 1

    self.furn = {}
    self.furnPool = {}
    self.furnN = 0
    self.furnVer = -1
    self.actorEntries = {}
    self.dl = {}
    self.sortFn = function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        return a.ord < b.ord
    end
    self:SyncFurnPool()
end

function SceneView:ApplyBuildState(st)
    local b = self.build_
    if not st then
        b.active = false
        b.selectedUid = nil
        b.placingType = nil
        b.dragGhost = false
        return
    end
    b.active = st.active == true
    b.selectedUid = st.selectedUid
    b.placingType = st.placingType
    b.placingRot = st.placingRot or 0
    b.ghostC = st.ghostC or 4
    b.ghostR = st.ghostR or 16
    b.ghostValid = st.ghostValid == true
    b.ghostReason = st.ghostReason
    if not b.active then b.dragGhost = false end
end

function SceneView:SyncFurnPool()
    self.furnVer = State.version
    local n = 0
    local function push(kind, idx, c, r, w, h, y, ord, zone, itemRef)
        n = n + 1
        local e = self.furnPool[n]
        if not e then
            e = {}
            self.furnPool[n] = e
        end
        e.kind = kind
        e.idx = idx
        e.c = c
        e.r = r
        e.w = w
        e.h = h
        e.y = y
        e.ord = ord
        e.zone = zone
        e.ref = itemRef
        self.furn[n] = e
    end

    for i, it in ipairs(Map.layoutItems or {}) do
        if it.layer ~= "rug" then
            local bottomY = (it.r + it.h) * 8
            push("layout", it.uid, it.c, it.r, it.w, it.h, bottomY, i, it.zone, it)
        end
    end
    local curStage = State.ShopStage()
    local st = Map.StageBounds(curStage)
    for i, sl in ipairs(Map.streetLamps) do
        local lx = (st.lamps and st.lamps[i]) and floor(st.lamps[i] / 8) or sl[1]
        push("streetLamp", i, lx, sl[2], 1, 1, (sl[2] + 1) * 8, 900 + i, "street", sl)
    end
    for i, tr in ipairs(Map.trees) do
        local tx = (st.trees and st.trees[i]) and floor(st.trees[i] / 8) or tr[1]
        push("tree", i, tx, tr[2], 2, 1, (tr[2] + 1) * 8, 950 + i, "street", tr)
    end

    for k = n + 1, #self.furn do self.furn[k] = nil end
    self.furnN = n
end

function SceneView:OnWheel(dx, dy)
    if Hud.IsBlocking() then return end
    Camera.OnWheel(dy)
end

-- ---------------------------------------------------------------------------
-- 粒子 / 特效 / 扩建演出
-- ---------------------------------------------------------------------------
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

function SceneView:PlayZoneUnlock(zoneId)
    local anim = self.zoneAnim
    anim.id = zoneId
    anim.t = 0
    anim.dur = 1.2
    local curStage = State.ShopStage()
    local st = Map.StageBounds(curStage)
    self.lastStage = curStage
    Camera.SetRoomBounds(st.x0, st.wallTopY, st.x1, MAP_BOTTOM, st.defCx, st.defCy, st.defZ, true)
    self:SyncFurnPool()
    local cx, cy = (st.x0 + st.x1) * 0.5, (st.y0 + 192) * 0.5
    self:Burst(P_SPARK, st.x0 + 8, st.y0 + 8, 10, 32, 0.85, C.goldHi)
    self:Burst(P_SPARK, st.x1 - 8, st.y0 + 8, 10, 32, 0.85, C.goldHi)
    self:Burst(P_SPARK, cx, st.y0 + 10, 12, 34, 0.85, C.gold)
    self:Burst(P_DUST, cx, cy, 10, 26, 0.7, DUST)
end

function SceneView:HandleEvent(e)
    local wx, wy = e.x * 8, e.y * 8
    if e.kind == "enter" then
        self.bellT = 0
        self:Burst(P_SPARK, 72, 192, 4, 20, 0.5, C.gold)
    elseif e.kind == "coin" then
        for _ = 1, e.n do
            self:Emit(P_COIN, wx + random(-2, 2), wy - 2, (random() - 0.5) * 40, -45 - random() * 25, 0.9, C.gold)
        end
    elseif e.kind == "tip_claim" then
        for _ = 1, 4 do
            self:Emit(P_COIN, wx + random(-2, 2), wy - 2, (random() - 0.5) * 32, -38 - random() * 20, 0.8, C.goldHi)
        end
        local sx, sy = Camera.ToScreen(wx, wy - 6)
        Hud.FlyCoin(sx - 6, sy)
        Hud.FlyCoin(sx, sy - 4)
        Hud.FlyCoin(sx + 6, sy)
    elseif e.kind == "collector_buy" then
        self.collectorFx.active = true
        self.collectorFx.x = wx
        self.collectorFx.y = wy
        self.collectorFx.t = 0
        self.collectorFx.dur = 1.6
        Camera.FocusTo(wx, wy, 0.5)
        for _ = 1, 16 do
            self:Emit(P_COIN, wx + random(-3, 3), wy - 4, (random() - 0.5) * 56, -55 - random() * 35, 1.15, C.gold)
        end
        self:Burst(P_SPARK, wx, wy - 8, 12, 36, 0.85, C.goldHi)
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
    Camera.Tick(dt)

    if self.zoneAnim.id then
        self.zoneAnim.t = self.zoneAnim.t + dt
        if self.zoneAnim.t >= self.zoneAnim.dur then self.zoneAnim.id = nil end
    end
    if self.collectorFx.active then
        self.collectorFx.t = self.collectorFx.t + dt
        if self.collectorFx.t >= self.collectorFx.dur then self.collectorFx.active = false end
    end

    local e = World.PollEvent()
    while e do
        self:HandleEvent(e)
        e = World.PollEvent()
    end
    if World.paused or World.buildMode then return end

    self.dustT = self.dustT - dt
    if self.dustT <= 0 then
        self.dustT = 0.22
        for si = 1, 3 do
            local staff = (si == 1 and World.player) or (si == 2 and World.cashier) or World.barista
            if staff and staff.active ~= false and staff.moving then
                self:Emit(P_DUST, staff.x * 8 + random(-2, 2), staff.y * 8 + 3, (random() - 0.5) * 6, -4, 0.45, DUST)
            end
        end
        for _, cust in ipairs(World.customers) do
            if cust.moving and random() < 0.5 then
                self:Emit(P_DUST, cust.x * 8 + random(-2, 2), cust.y * 8 + 3, (random() - 0.5) * 6, -4, 0.4, DUST)
            end
        end
    end

    if World.brewDrink and Map.bar then
        local prog = World.brewT / max(0.01, World.brewNeed)
        self.dropT = self.dropT - dt
        if prog > 0.4 and self.dropT <= 0 then
            self.dropT = 0.09
            local dk = Config.DRINKS[World.brewDrink]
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

-- ---------------------------------------------------------------------------
-- 点击（装修模式优先路由给建造处理器，普通模式点扩建牌 / 小费 / 书架）
-- ---------------------------------------------------------------------------
function SceneView:HandleTap(x, y)
    if Hud.IsBlocking() then return end
    if self.build_.active then
        local st = Map.StageBounds(State.ShopStage())
        local wx, wy = Camera.ToWorld(x, y)
        local c = max(st.c0, min(st.c1, floor(wx / 8)))
        local r = max(st.r0, min(st.r1, floor(wy / 8)))
        if self.onBuildTapTile then self.onBuildTapTile(c, r) end
        return
    end
    if World.paused then return end
    local wx, wy = Camera.ToWorld(x, y)
    if World.TapTip and World.TapTip(wx, wy) then return end
    if World.FindDemandCustomerAt then
        local cust = World.FindDemandCustomerAt(wx, wy)
        if cust and World.cb and World.cb.onOpenCustomer then
            World.cb.onOpenCustomer(cust)
            return
        end
    end
    if World.TapServiceAt and World.TapServiceAt(wx, wy) then return end
    if (State.ActiveCampaign and State.ActiveCampaign() or Salon.IsActive()) and wx >= 91 and wx <= 107 and wy >= 195 and wy <= 216 then
        if Salon.IsActive() and World.cb and World.cb.onOpenSalon then
            World.cb.onOpenSalon()
        elseif World.cb and World.cb.onOpenOps then
            World.cb.onOpenOps()
        end
        return
    end
    local c, r = floor(wx / 8), floor(wy / 8)
    local fy = wy / 8 - r
    local kBelow = Map.Kind(c, r + 1)
    if (kBelow == "shelf" or kBelow == "cabinet" or kBelow == "trophy_case" or kBelow == "merch_rack"
        or kBelow == "counter" or kBelow == "bar") and fy > 0.35 then
        r = r + 1
    end
    if r < 0 then r = 0 end
    World.Tap(c, r)
end

-- ---------------------------------------------------------------------------
-- 时间色调
-- ---------------------------------------------------------------------------
local function DayFrac()
    return min(1, State.data.dayTime / Config.DAY_LENGTH)
end

local function SkyColor(f)
    if World.phase == "night" or World.phase == "closing" then return SKY.night end
    if f < 0.2 then return SKY.morning end
    if f < 0.7 then return SKY.noon end
    return SKY.evening
end

-- ---------------------------------------------------------------------------
-- 建筑背景 / 侧墙 / 后墙 / 地板 / 地毯 / 日光 / 前墙
-- ---------------------------------------------------------------------------
function SceneView:DrawBackdrop(l)
    if not Tile("scene_brick", l.x, l.y, l.w, l.h) then
        Pix.Rect(nv, l.x, l.y, l.w, l.h, BRICK_WARM)
        local bw, bh = 8 * Z, 4 * Z
        nvgBeginPath(nv)
        local row = floor((l.y - OY) / bh) - 1
        local yEnd = min(l.y + l.h, OY + 200 * Z)
        local yy = OY + row * bh
        while yy < yEnd do
            if yy + bh >= l.y then
                nvgRect(nv, l.x, floor(yy), l.w, 1)
                local off = (row % 2) * (bw * 0.5)
                local xx = OX + floor((l.x - OX - off) / bw) * bw + off
                while xx < l.x + l.w do
                    if xx >= l.x then nvgRect(nv, floor(xx), floor(yy), 1, bh) end
                    xx = xx + bw
                end
            end
            yy = yy + bh
            row = row + 1
        end
        nvgFillColor(nv, Pix.rgba(BRICK_LINE, 95))
        nvgFill(nv)
    end

    -- 街道铺到底部
    local streetY = OY + 200 * Z
    if streetY < l.y + l.h then
        local sy = max(l.y, streetY)
        local sh = (l.y + l.h) - sy
        if not Tile("tile_street", l.x, sy, l.w, sh) then
            Pix.Rect(nv, l.x, sy, l.w, sh, STREET_A)
            Pix.Rect(nv, l.x, streetY, l.w, max(2, Z), CURB_COL)
            Pix.Rect(nv, l.x, streetY + max(2, Z), l.w, max(1, floor(Z * 0.5)), C.wood0, 80)
        else
            Pix.Rect(nv, l.x, streetY, l.w, max(2, Z), CURB_COL, 185)
        end
    end
end

function SceneView:DrawSideWalls()
    local st = Map.StageBounds(State.ShopStage())
    local yTop, yBot = st.wallTopY, 200
    local h0 = yBot - yTop
    -- 左侧暖木厚墙框
    W(st.x0 - 3, yTop, 3, h0, SIDEWALL_OUT)
    W(st.x0 - 2.3, yTop + 1, 2.0, h0 - 2, SIDEWALL_IN)
    W(st.x0 - 0.6, yTop + 1, 0.6, h0 - 2, SIDEWALL_HI, 160)
    -- 右侧暖木厚墙框
    W(st.x1, yTop, 3, h0, SIDEWALL_OUT)
    W(st.x1 + 0.3, yTop + 1, 2.0, h0 - 2, SIDEWALL_IN)
    W(st.x1, yTop + 1, 0.6, h0 - 2, SIDEWALL_HI, 160)
    -- 顶檐封口梁
    local rw = st.x1 - st.x0
    W(st.x0 - 3, yTop - 2.5, rw + 6, 2.5, SIDEWALL_OUT)
    W(st.x0 - 2.3, yTop - 1.8, rw + 4.6, 1.1, SIDEWALL_HI, 155)
end

function SceneView:DrawWall(f)
    local st = Map.StageBounds(State.ShopStage())
    local decor = State.ActiveDecor()
    local x0, rw = st.x0, st.x1 - st.x0
    local yTop, yFloor = st.wallTopY, st.y0
    local wainsY = yFloor - 10
    local plasterH = wainsY - yTop
    local wx0, wy0 = OX + x0 * Z, OY + yTop * Z
    local ww = rw * Z

    -- 上半奶油灰泥墙 + 下半橡木护墙板
    local usedPlaster = Tile("tile_wall_plaster", wx0, wy0, ww, plasterH * Z)
    if not usedPlaster then
        W(x0, yTop, rw, plasterH, decor.wall or WALLPAPER)
        nvgBeginPath(nv)
        for x = x0 + 2, st.x1 - 2, 8 do
            nvgRect(nv, OX + x * Z, wy0, Z * 0.5, plasterH * Z)
        end
        nvgFillColor(nv, Pix.rgba(decor.wallHi or WALLPAPER_HI, 160))
        nvgFill(nv)
    end
    local usedWainscot = Tile("tile_wall_wainscot", wx0, OY + wainsY * Z, ww, 10 * Z)
    if not usedWainscot then
        W(x0, wainsY, rw, 10, decor.wainscot or WAINSCOT_COL)
        W(x0, wainsY, rw, 0.8, C.cream, 130)
        W(x0, yFloor - 1, rw, 1, WAINSCOT_DK)
    else
        W(x0, wainsY, rw, 0.7, C.wood4, 150)
        W(x0, yFloor - 0.8, rw, 0.8, SIDEWALL_OUT, 180)
    end
    if decor.wash and decor.washA > 0 and (usedPlaster or usedWainscot) then
        W(x0, yTop, rw, yFloor - yTop, decor.wash, decor.washA)
    end

    -- 拱窗 (24×18 世界像素)
    local sky = SkyColor(f)
    local wm = Art.Meta("window_big")
    local wg = wm and wm.glass
    local winY = yTop + 6
    for _, wx in ipairs(st.windows or {}) do
        if T("window_big", wx, winY) then
            if World.phase == "night" or World.phase == "closing" or f > 0.7 then
                local gx = wg and (wx + wg[1] / 4 + 1) or (wx + 3)
                local gy = wg and (winY + wg[2] / 4 + 2) or (winY + 4)
                local gw = wg and (wg[3] / 4 - 2) or 18
                local gh = wg and (wg[4] / 4 - 2) or 11
                W(gx, gy, gw, gh, sky, (World.phase == "night" or World.phase == "closing") and 140 or 85)
            end
        else
            W(wx, winY, 24, 18, C.ink)
            W(wx + 1, winY + 1, 22, 16, C.cream)
            W(wx + 2, winY + 2, 20, 14, sky)
            W(wx + 2, winY + 2, 20, 2, SKY_HI, 120)
            W(wx + 11, winY + 2, 2, 14, C.cream)
            W(wx + 2, winY + 8, 20, 1, C.cream)
        end
    end

    -- 墙面装饰油画 + 复古挂钟
    for _, fx in ipairs(st.frames or {}) do
        T("wall_frame", fx, yTop + 7)
    end

    local clockX = st.clockX or (x0 + rw * 0.5 - 4)
    local clockY = yTop + 8
    local cm = Art.Meta("clock")
    local hasClock = T("clock", clockX, clockY)
    if not hasClock then
        W(clockX, clockY, 8, 8, C.ink)
        W(clockX + 1, clockY + 1, 6, 6, C.cream)
    end
    local cx = (cm and cm.center) and (clockX * 2 + cm.center[1] * 0.5) or (clockX * 2 + 8)
    local cy = (cm and cm.center) and (clockY * 2 + cm.center[2] * 0.5) or (clockY * 2 + 8)
    local hour, minute = World.Clock()
    local ha = (hour % 12) / 12 * math.pi * 2
    local ma = minute / 60 * math.pi * 2
    Hp(cx + floor(sin(ha) * 1.5 + 0.5), cy - floor(cos(ha) * 1.5 + 0.5), 1, 1, C.textDk)
    Hp(cx + floor(sin(ha) * 2.5 + 0.5), cy - floor(cos(ha) * 2.5 + 0.5), 1, 1, C.textDk)
    Hp(cx + floor(sin(ma) * 2.2 + 0.5), cy - floor(cos(ma) * 2.2 + 0.5), 1, 1, C.red)
    Hp(cx + floor(sin(ma) * 3.8 + 0.5), cy - floor(cos(ma) * 3.8 + 0.5), 1, 1, C.red)
    Hp(cx, cy, 1, 1, C.textDk)
end

function SceneView:DrawRug(rug)
    local x0, y0 = rug.c * 8, rug.r * 8
    local ww, wh = rug.w * 8, rug.h * 8
    local sprite = rug.type
    if not DrawSpriteBox(sprite, x0, y0, ww, wh) then
        W(x0, y0, ww, wh, C.rugEdge)
        W(x0 + 1, y0 + 1, ww - 2, wh - 2, C.rug)
    end
end

function SceneView:DrawSunShafts(f)
    local st = Map.StageBounds(State.ShopStage())
    local isNight = (World.phase == "night" or World.phase == "closing")
    local shaftCol = isNight and SHAFT_NIGHT or ((f > 0.7) and SHAFT_EVE or ((f < 0.25) and SHAFT_MORNING or SHAFT_DAY))
    local alphaTop = isNight and 34 or ((f > 0.7) and 58 or 64)
    local dx = -6 + 14 * f
    local add = Pix.BeginAdditive(nv)
    local cTop = Pix.rgba(shaftCol, add and alphaTop or floor(alphaTop * 0.65))
    local cBot = Pix.rgba(shaftCol, 0)
    local wy0 = st.y0 - 2
    local wy1 = min(190, st.y0 + 56)
    for _, wx in ipairs(st.windows or {}) do
        local x0 = wx + 2
        local wxTop = OX + (x0 + 10) * Z
        local wyTop = OY + wy0 * Z
        local wxBot = OX + (x0 + 10 + dx) * Z
        local wyBot = OY + wy1 * Z
        local grad = nvgLinearGradient(nv, wxTop, wyTop, wxBot, wyBot, cTop, cBot)
        nvgBeginPath(nv)
        nvgMoveTo(nv, OX + x0 * Z, OY + wy0 * Z)
        nvgLineTo(nv, OX + (x0 + 20) * Z, OY + wy0 * Z)
        nvgLineTo(nv, OX + (x0 + 26 + dx) * Z, OY + wy1 * Z)
        nvgLineTo(nv, OX + (x0 - 6 + dx) * Z, OY + wy1 * Z)
        nvgClosePath(nv)
        nvgFillPaint(nv, grad)
        nvgFill(nv)
    end
    Pix.EndAdditive(nv)
end

function SceneView:DrawFloor(f, l)
    local st = Map.StageBounds(State.ShopStage())
    local decor = State.ActiveDecor()
    local fx0, rw = st.x0, st.x1 - st.x0
    local intY = st.y0
    local intH = 192 - intY
    local vx0 = max(fx0, floor((l.x - OX) / Z))
    local vx1 = min(st.x1, floor((l.x + l.w - OX) / Z) + 1)
    local vy0 = max(intY, floor((l.y - OY) / Z))
    local vy1 = min(192, floor((l.y + l.h - OY) / Z) + 1)

    local usedWood = Tile("tile_floor_wood", OX + fx0 * Z, OY + intY * Z, rw * Z, intH * Z)
    if not usedWood then
        W(fx0, intY, rw, intH, decor.floorA or FLOOR_WOOD_A)
        local rk0 = max(0, floor((vy0 - intY) / 4))
        local rk1 = min(intH // 4 - 1, floor((vy1 - intY) / 4))
        if rk1 >= rk0 and vx1 > vx0 then
            nvgBeginPath(nv)
            for k = rk0, rk1 do
                if k % 2 == 1 then
                    nvgRect(nv, OX + vx0 * Z, OY + (intY + k * 4) * Z, (vx1 - vx0) * Z, 4 * Z)
                end
            end
            nvgFillColor(nv, Pix.rgba(decor.floorB or FLOOR_WOOD_B))
            nvgFill(nv)
            nvgBeginPath(nv)
            for k = rk0, rk1 do
                local y = intY + k * 4
                nvgRect(nv, OX + vx0 * Z, OY + (y + 3) * Z, (vx1 - vx0) * Z, Z * 0.6)
            end
            nvgFillColor(nv, Pix.rgba(FLOOR_WOOD_LN, 110))
            nvgFill(nv)
        end
    end

    if decor.wash and decor.washA > 0 and usedWood then
        W(fx0, intY, rw, intH, decor.wash, decor.washA)
    end

    -- 玩家自由铺设的地毯层（最先绘制在地板上，低于接触阴影和家具）
    for _, rug in ipairs(Map.rugs or {}) do
        if Camera.IsVisible(rug.c * 8, rug.r * 8, rug.w * 8, rug.h * 8, 16) then
            self:DrawRug(rug)
        end
    end

    -- 正门玄关迎宾地垫（室内 c=8..9, r=23）
    if not DrawSpriteBox("rug_door", 64, 183, 16, 9) then
        W(65, 185, 14, 6, decor.rug or C.rug)
        W(67, 187, 10, 2, C.gold, 140)
    end

    -- 墙边环境光遮蔽（AO 软影）
    W(fx0, intY, 1.5, intH, SHADOW_COL, 55)
    W(st.x1 - 1.5, intY, 1.5, intH, SHADOW_COL, 55)
    W(fx0, intY, rw, 1.5, SHADOW_COL, 60)
    W(fx0, 190.5, rw, 1.5, SHADOW_COL, 50)

    -- 拱窗金色斜射光柱（nvgLinearGradient）
    self:DrawSunShafts(f)

    -- 员工站位微弱提示角标
    local pulse = floor(90 + 60 * sin(self.t * 4))
    if Map.counter and Map.counter.staff then
        local cs = Map.counter.staff
        W(cs[1] * 8, cs[2] * 8, 2, 0.8, C.gold, pulse)
        W(cs[1] * 8 + 6, cs[2] * 8 + 7.2, 2, 0.8, C.gold, pulse)
    end
    if Map.bar and Map.bar.staff then
        local bs = Map.bar.staff
        W(bs[1] * 8, bs[2] * 8, 2, 0.8, C.gold, pulse)
        W(bs[1] * 8 + 6, bs[2] * 8 + 7.2, 2, 0.8, C.gold, pulse)
    end
end

local OPT_STANDEE = { bold = true, alpha = 245 }
local COL_STAND_FRAME = { 178, 118, 62 }
local COL_STAND_SLATE = { 42, 46, 52 }

function SceneView:DrawFrontWall()
    local st = Map.StageBounds(State.ShopStage())
    local lw = max(0, 64 - st.x0)
    local rw = max(0, st.x1 - 80)
    if lw > 0 then
        W(st.x0, 192, lw, 8, SIDEWALL_IN)
        W(st.x0, 192, lw, 1, SIDEWALL_HI)
        W(st.x0, 198.5, lw, 1.5, SIDEWALL_OUT)
    end
    if rw > 0 then
        W(80, 192, rw, 8, SIDEWALL_IN)
        W(80, 192, rw, 1, SIDEWALL_HI)
        W(80, 198.5, rw, 1.5, SIDEWALL_OUT)
    end

    -- 正门石拱木门 + 门前迎宾地毯（始终居中于 x=64..80）
    DrawSpriteBox("rug_door", 64, 199, 16, 9)
    if not DrawSpriteBox("arch_door", 63, 179, 18, 22) then
        W(63, 188, 2, 12, C.wood1)
        W(79, 188, 2, 12, C.wood1)
        W(63, 188, 18, 2, C.wood2)
    end
    -- 门铃
    local swing = 0
    if self.bellT < 0.8 then swing = floor(sin(self.bellT * 30) * 3 * (1 - self.bellT / 0.8) + 0.5) end
    Hp(144, 376, 1, 2, C.ink)
    Hp(142 + swing, 378, 5, 4, C.ink)
    Hp(143 + swing, 379, 3, 2, C.gold)

    -- 门口活动立牌（开启推广活动或主题读书沙龙时自动立于店门右侧石板路开阔处）
    local camp = State.ActiveCampaign and State.ActiveCampaign()
    local salonTh = Salon.ActiveTheme()
    if camp or salonTh then
        ContactShadow(93.0, 211.0, 12.2, 2.8, 74)
        if not DrawSpriteBox("promo_stand", 92.5, 197.5, 13.0, 16.2) then
            W(93.0, 198.5, 11.5, 13.5, COL_STAND_FRAME)
            W(94.0, 199.5, 9.5, 10.5, COL_STAND_SLATE)
        end
        local sTop = salonTh and salonTh.short or (camp and camp.short) or "特惠"
        local sBot = salonTh and "沙龙热聊" or (camp and camp.badge) or "+30%"
        Pix.UiText(nv, OX + 99.4 * Z, OY + 202.2 * Z, sTop, 5.0, C.cream, "center", OPT_STANDEE)
        Pix.UiText(nv, OX + 99.4 * Z, OY + 205.2 * Z, sBot, 5.6, C.goldHi, "center", OPT_STANDEE)
    end
end

-- ---------------------------------------------------------------------------
-- 家具绘制（全动态布局支持横竖旋转与 HD 贴图 + 程序兜底）
-- ---------------------------------------------------------------------------
local function DrawShelfBooks(i, x0, y0, t, useArt)
    local shelf = State.data.shelves and State.data.shelves[i]
    if not shelf then return end
    local cap = State.ShelfCapacity and State.ShelfCapacity() or 4
    local perRow = max(2, math.ceil(cap * 0.5))
    local sm = useArt and Art.Meta("shelf")
    local slots = sm and sm.slots
    local scaleD = (sm and sm.density) or 4
    local bw = (perRow >= 5) and 4 or ((perRow >= 3) and 6 or 9)
    for s = 1, cap do
        local key = shelf[s]
        if key and key ~= "" then
            local title, quality = State.BookInfo(key)
            if title then
                local rowIdx = (s - 1) // perRow + 1
                local colIdx = (s - 1) % perRow
                local sl = slots and slots[rowIdx]
                local bx, by
                if sl then
                    if perRow <= 2 then
                        bx = x0 + sl[1] / scaleD + colIdx * (sl[3] / scaleD * 0.52)
                    else
                        local span = max(4, sl[3] / scaleD - bw * 0.5)
                        bx = x0 + sl[1] / scaleD + colIdx * (span / max(1, perRow - 1))
                    end
                    by = y0 + sl[2] / scaleD
                else
                    if perRow <= 2 then
                        bx = x0 + 3 + colIdx * 5
                    else
                        bx = x0 + 2.5 + colIdx * (9.5 / max(1, perRow - 1))
                    end
                    by = y0 + ((rowIdx == 1) and 4 or 9)
                end
                local hx, hy = floor(bx * 2), floor(by * 2)
                local g = Config.GENRES[title.genre].color
                local q = quality.id
                local qc = Pix.Q[q]
                Hp(hx, hy, bw, 7, C.ink)
                if bw <= 4 then
                    Hp(hx + 1, hy + 1, 2, 5, g)
                    Hp(hx + 1, hy + 2, 2, 2, qc)
                    if q >= 4 then Hp(hx + 1, hy + 1, 2, 1, C.gold) end
                elseif bw <= 6 then
                    Hp(hx + 1, hy + 1, 3, 5, g)
                    Hp(hx + 4, hy + 1, 1, 5, C.cream)
                    Hp(hx + 1, hy + 2, 3, 2, qc)
                    if q >= 4 then Hp(hx + 1, hy + 1, 3, 1, C.gold) end
                else
                    Hp(hx + 1, hy + 1, 4, 5, g)
                    Hp(hx + 5, hy + 1, 3, 5, C.cream)
                    Hp(hx + 1, hy + 2, 4, 2, qc)
                    if q >= 4 then Hp(hx + 1, hy + 1, 4, 1, C.gold) end
                end
                if q >= 5 and floor(t * 2 + i + s) % 4 == 0 then
                    Hp(hx + bw - 2, hy - 1, 2, 2, C.white)
                end
            end
        end
    end
end

function SceneView:DrawShelfItem(it)
    local bindId = it.bindId or 1
    local x0, y0 = it.c * 8, it.r * 8
    ContactShadow(x0, y0 + (it.h - 0.3) * 8, it.w * 8, 3.5, 68)
    if it.type == "book_table" then
        local ww, wh = it.w * 8, (it.rot == 1) and 18 or 14
        local dy = y0 + it.h * 8 - wh
        if not DrawSpriteBox("book_table", x0, dy, ww, wh) then
            W(x0, y0 - 2, it.w * 8, it.h * 8 + 2, C.ink)
            W(x0 + 1, y0 - 1, it.w * 8 - 2, it.h * 8, C.wood4)
        end
        DrawShelfBooks(bindId, x0, dy, self.t, false)
        return
    end

    if it.rot == 1 then
        -- 竖排侧面书架 (1×2)
        if not DrawSpriteBox("shelf_v", x0 - 1, y0 + 16 - 24, 10, 24) then
            W(x0 + 1, y0 - 2, 6, 18, C.wood2)
            W(x0 + 2, y0, 4, 14, C.wood3)
        end
        local sh = State.data.shelves and State.data.shelves[bindId]
        local cap = State.ShelfCapacity and State.ShelfCapacity() or 4
        if sh then
            for s = 1, cap do
                if sh[s] and sh[s] ~= "" then
                    local title = State.BookInfo(sh[s])
                    if title then
                        local colIdx = (s - 1) % 3
                        local rowIdx = (s - 1) // 3
                        W(x0 + 1.5 + colIdx * 2, y0 - 2 + rowIdx * 3, 1.8, 2.2, Config.GENRES[title.genre].color)
                    end
                end
            end
        end
    else
        -- 正向双层书架 (2×1)
        local sy = y0 + 8 - 18
        local useArt = T("shelf", x0, sy)
        if not useArt then
            W(x0, y0 - 5, 16, 13, C.ink)
            W(x0 + 1, y0 - 4, 14, 11, C.wood2)
            W(x0 + 2, y0 - 3, 12, 4, C.wood0)
            W(x0 + 2, y0 + 2, 12, 4, C.wood0)
        end
        DrawShelfBooks(bindId, x0, sy, self.t, useArt)
    end
end

function SceneView:DrawCabinetItem(it)
    local i = it.bindId or 1
    local x0, y0 = it.c * 8, it.r * 8
    ContactShadow(x0, y0 + it.h * 8 - 2.5, it.w * 8, 3.5, 72)
    local sy = y0 + it.h * 8 - 21
    if not DrawSpriteBox("display_cabinet", x0, sy, it.w * 8, 21) then
        W(x0, y0 - 10, it.w * 8, 18, C.ink)
        W(x0 + 1, y0 - 9, it.w * 8 - 2, 10, CAB_GLASS, 190)
        W(x0 + 1, y0 + 1, it.w * 8 - 2, 6, C.wood3)
    end
    local cap = State.CabinetCapacity and State.CabinetCapacity() or 2
    local hasRare = false
    for s = 1, cap do
        local key = State.CabinetSlot(i, s)
        if key and key ~= "" then
            local title, quality = State.BookInfo(key)
            if title then
                hasRare = true
                local g = Config.GENRES[title.genre].color
                local qc = (quality and Pix.Q[quality.id]) or C.goldHi
                local row = (s <= 4) and 0 or 1
                local col = (s - 1) % 4
                local bx = (x0 + 3.2 + col * 2.5) * 2
                local by = (sy + 6.0 + row * 4.5) * 2
                Hp(bx - 1, by + 1, 5, 7, C.ink, 90)
                Hp(bx, by, 4, 6, C.ink)
                Hp(bx + 1, by + 1, 2, 4, g)
                Hp(bx + 1, by + 1, 2, 1, qc)
            end
        end
    end
    if hasRare and floor(self.t * 3 + i) % 3 == 0 then
        W(x0 + 7.5 + (floor(self.t * 2 + i) % 3) * 1.5, sy + 5.5, 1, 1, C.goldHi)
    end
end

local TROPHY_COL_MAP = {
    gold = C.gold,
    silver = C.glass,
    bronze = C.amberDk,
    medal = C.teal,
}
local MERCH_QUAL_COL = { C.cream, C.blue, C.gold }

function SceneView:DrawTrophyCaseItem(it)
    local x0, y0 = it.c * 8, it.r * 8
    ContactShadow(x0, y0 + it.h * 8 - 2.5, it.w * 8, 3.5, 72)
    local sy = y0 + it.h * 8 - 21
    if not DrawSpriteBox("trophy_case", x0, sy, it.w * 8, 21) then
        W(x0, y0 - 10, it.w * 8, 18, C.ink)
        W(x0 + 1, y0 - 9, it.w * 8 - 2, 10, CAB_GLASS, 190)
        W(x0 + 1, y0 + 1, it.w * 8 - 2, 6, C.wood3)
    end
    local list = Outing.Trophies()
    local total = list and #list or 0
    if total > 0 then
        local bid = it.bindId or 1
        local pulse = floor(self.t * 3 + bid) % 4
        if pulse == 0 then
            W(x0 + 4.5, sy + 5.2, 1, 1, C.goldHi)
        elseif pulse == 2 then
            W(x0 + 10.5, sy + 8.4, 1, 1, C.goldHi)
        end
    end
end

function SceneView:DrawMerchRackItem(it)
    local x0, y0 = it.c * 8, it.r * 8
    ContactShadow(x0, y0 + it.h * 8 - 2.5, it.w * 8, 3.5, 72)
    local sy = y0 + it.h * 8 - 21
    if not DrawSpriteBox("merch_rack", x0, sy, it.w * 8, 21) then
        W(x0, y0 - 10, it.w * 8, 18, C.ink)
        W(x0 + 1, y0 - 9, it.w * 8 - 2, 16, C.wood3)
    end
    local bid = it.bindId or 1
    local d = State.data
    local rack = d and d.merchRacks and d.merchRacks[bid]
    if rack then
        for s = 1, State.MERCH_RACK_SLOTS do
            local mk = rack[s]
            if mk and mk ~= "" then
                local mid, q = Outing.ParseMerchKey(mk)
                local def = mid and Outing.MerchInfo(mid, q)
                local col = (s - 1) % 3
                local row = (s <= 3) and 0 or 1
                -- 摆在条纹雨篷下方两层木架上，小巧不遮雨篷
                local bx = (x0 + 3.4 + col * 3.5) * 2
                local by = (sy + 9.2 + row * 3.4) * 2
                local mc = MERCH_QUAL_COL[q or 1] or C.cream
                local lc = C.amber
                if def and def.bookId and Config.TITLES[def.bookId] then
                    local g = Config.GENRES[Config.TITLES[def.bookId].genre]
                    if g then lc = g.color end
                end
                Hp(bx, by, 4, 4, C.ink, 175)
                Hp(bx + 1, by + 1, 2, 2, mc)
                Hp(bx + 1, by + 1, 2, 1, lc)
            end
        end
    end
end

function SceneView:DrawReadTableItem(it)
    local x0, y0 = it.c * 8, it.r * 8
    local ww, wh = it.w * 8, it.h * 8
    local bid = it.bindId or 1
    local s1Idx = (bid - 1) * 2 + 1
    ContactShadow(x0 - 1, y0 + wh - 2.5, ww + 2, 3.5, 68)
    if it.rot == 1 then
        -- 竖向 1×2：上下两椅夹中央台灯书桌
        DrawSpriteBox("chair", x0 - 0.5, y0 - 3, 9, 10)
        DrawSpriteBox("table", x0 - 3, y0 + 2, 14, 12)
        DrawSpriteBox("chair", x0 - 0.5, y0 + 8, 9, 10)
    else
        -- 横向 2×1：左右两椅夹中央台灯书桌
        if not DrawSpriteBox("chair", x0 - 2.5, y0 - 2.5, 9, 11) then
            W(x0, y0, 6, 7, C.wood2)
        end
        if not DrawSpriteBox("chair", x0 + ww - 6.5, y0 - 2.5, 9, 11, true) then
            W(x0 + 10, y0, 6, 7, C.wood2)
        end
        if not DrawSpriteBox("table", x0 + 1.5, y0 - 4, 13, 12) then
            W(x0 + 3, y0, 10, 7, C.wood4)
        end
    end
    for k = 0, 1 do
        local occ = World.seatOcc and World.seatOcc[s1Idx + k]
        if occ and occ.drinkServed and occ.drink then
            local dk = Config.DRINKS[occ.drink]
            local cx = x0 + (k == 0 and 4.5 or 9.5)
            local cy = y0 + 0.5
            Sprites.Cup(nv, OX + floor(cx * Z), OY + floor(cy * Z), Z * 0.25 * 0.75, dk.color, 1)
        end
    end
end

function SceneView:DrawCounterItem(it)
    local x0, y0 = it.c * 8, it.r * 8
    local ww, wh = it.w * 8, it.h * 8
    ContactShadow(x0, y0 + wh - 2.5, ww, 3.5, 76)
    local sprH = (it.rot == 1) and max(wh, 18) or 16
    local sy = y0 + wh - sprH
    if not DrawSpriteBox("counter", x0, sy, ww, sprH) then
        W(x0, y0 - 2, ww, wh + 2, C.ink)
        W(x0 + 1, y0 - 1, ww - 2, wh, C.wood3)
    end
    if World.checkoutT > 0 then
        local v = World.checkoutT / max(0.01, World.checkoutNeed)
        W(x0 + 3, sy - 4, ww - 6, 3, C.ink)
        W(x0 + 4, sy - 3, max(1, floor((ww - 8) * min(1, v) + 0.5)), 1, C.green)
    elseif not self.build_.active and World.HasCounterWork()
        and World.player and World.player.state ~= "toCashier" and World.player.state ~= "cashiering" then
        local hop = abs(sin(self.t * 4.5)) * 3
        Pix.TextOutline(nv, OX + (x0 + ww * 0.5) * Z, OY + (sy - 5) * Z - hop, "点我收银", 12, C.goldHi, "center", 255)
    end
end

function SceneView:DrawBarItem(it)
    local x0, y0 = it.c * 8, it.r * 8
    local ww, wh = it.w * 8, it.h * 8
    ContactShadow(x0, y0 + wh - 2.5, ww, 3.5, 76)
    local sprH = (it.rot == 1) and max(wh, 18) or 16
    local sy = y0 + wh - sprH
    if not DrawSpriteBox("bar", x0, sy, ww, sprH) then
        W(x0, y0 - 2, ww, wh + 2, C.ink)
        W(x0 + 1, y0 - 1, ww - 2, wh, C.teal)
    end
    local drink = World.brewDrink and Config.DRINKS[World.brewDrink]
    if drink then
        local prog = min(1, World.brewT / max(0.01, World.brewNeed))
        W(x0 + 4, sy - 5, ww - 8, 3, C.ink)
        W(x0 + 5, sy - 4, max(1, floor((ww - 10) * prog + 0.5)), 1, drink.color)
    elseif not self.build_.active and World.HasBarWork()
        and World.player and World.player.state ~= "toBar" and World.player.state ~= "brewing" then
        local hop = abs(sin(self.t * 4.5)) * 3
        Pix.TextOutline(nv, OX + (x0 + ww * 0.5) * Z, OY + (sy - 5) * Z - hop, "点我榨汁", 12, C.goldHi, "center", 255)
    end
    if World.dingT < 0.7 then
        local a = floor(255 * (1 - World.dingT / 0.7))
        Pix.TextOutline(nv, OX + (x0 + ww * 0.5) * Z, OY + (sy - 4) * Z - floor(World.dingT * 18), "叮!", 12, C.goldHi,
            "center", a)
    end
end

function SceneView:DrawDecorPropItem(it)
    local x0, y0 = it.c * 8, it.r * 8
    local ww, wh = it.w * 8, it.h * 8
    ContactShadow(x0, y0 + wh - 2, ww, 3, 62)
    if it.type == "sofa" then
        local sw, sh = max(ww, 16), 13
        local sy = y0 + wh - sh
        if not DrawSpriteBox("sofa", x0 - (sw - ww) * 0.5, sy, sw, sh) then
            W(x0, y0 - 2, ww, wh + 2, SOFA_BODY)
        end
    elseif it.type == "floor_lamp" then
        if not T("floor_lamp", x0, y0 + 8 - 22) then
            W(x0 + 2, y0 - 10, 4, 3, C.lamp)
            W(x0 + 3, y0 - 7, 2, 13, C.wood1)
        end
    elseif it.type == "plant_tall" then
        if not DrawSpriteBox("plant_tall", x0 - 2, y0 + 8 - 18, 12, 18) then
            W(x0 + 2, y0, 4, 7, C.leaf)
        end
    elseif it.type == "plant_small" then
        local sway = sin(self.t * 1.6 + (it.uid or 1) * 2) * 0.35
        if not DrawSpriteBox("plant_small", x0 - 1 + sway, y0 + 8 - 13, 10, 13) then
            W(x0 + 2, y0 + 2, 4, 5, C.leaf)
        end
    elseif it.type == "globe_stand" then
        if not DrawSpriteBox("globe_stand", x0 - 2, y0 + 8 - 17, 12, 17) then
            W(x0 + 2, y0 - 4, 4, 10, C.gold)
        end
    end
end

function SceneView:DrawStreetLamp(i)
    local st = Map.StageBounds(State.ShopStage())
    local sl = Map.streetLamps[i]
    local x0 = (st.lamps and st.lamps[i]) or (sl[1] * 8)
    local y0 = sl[2] * 8
    ContactShadow(x0, y0 + 6, 8, 3, 66)
    if T("street_lamp", x0, y0 + 8 - 30) then return end
    W(x0 + 1, y0 - 18, 6, 4, C.ink)
    W(x0 + 2, y0 - 17, 4, 3, C.lamp)
    W(x0 + 3, y0 - 14, 2, 20, C.metalDk)
end

function SceneView:DrawTree(i)
    local st = Map.StageBounds(State.ShopStage())
    local tr = Map.trees[i]
    local x0 = (st.trees and st.trees[i]) or (tr[1] * 8)
    local y0 = tr[2] * 8
    ContactShadow(x0 - 2, y0 + 5, 12, 4, 72)
    if T("tree_pot", x0 - 4, y0 + 8 - 22) then return end
    W(x0 + 2, y0 + 4, 4, 3, C.pot)
    W(x0, y0 - 11, 8, 8, C.leaf)
end

-- ---------------------------------------------------------------------------
-- 人物绘制（HD 32-bit 四向行走序列帧 + Sprites.Char 程序兜底）
-- ---------------------------------------------------------------------------
function SceneView:DrawActor(a, pal, isCust, spriteKey)
    if a.active == false then return end
    local sitting = isCust and a.state == "sit"
    local moving = (not sitting) and (a.moving or (a.vx ~= nil and not a.turned) or a.turned)
    local wx, wy = a.x * 8, a.y * 8

    ContactShadow(wx - 4, wy + 1.5, 8, 3, 72)

    local spr = spriteKey
    if not spr then
        if a == World.player then spr = "char_manager"
        elseif a == World.cashier then spr = "char_cashier"
        elseif a == World.barista then spr = "char_barista"
        elseif isCust and a.type then spr = CHAR_SPRITES[a.type.id] or "char_student"
        else spr = PED_SPRITES[(a.uid or floor((a.targetDoorX or 8) * 7)) % #PED_SPRITES + 1]
        end
    end

    local dir = a.dir
    local row, flipX = 0, false
    if dir == "up" then
        row = 1
    elseif dir == "right" then
        row = 2
    elseif dir == "left" then
        row = 2
        flipX = true
    end
    local col = 0
    if moving then
        local rate = (a.vx ~= nil) and 1.5 or 7.5
        col = floor((a.anim or 0) * rate) % 4
    end

    local drawY = wy + 3 - 15 + (sitting and 1.2 or 0)
    if not DrawSpriteFrame(spr, col, row, wx - 5.5, drawY, 11, 15, flipX) then
        local hs = Z * 0.5
        local frame = (moving and floor((a.anim or 0) * 7) % 2) or 0
        local bob = (frame == 1) and -1 or 0
        local sx = OX + floor((wx - 4) * Z)
        local sy = OY + floor((wy + 3 - 11) * Z) + bob * max(1, floor(Z * 0.25))
        if sitting then sy = sy + Z end
        Sprites.Char(nv, sx, sy, hs, pal, a.dir, frame, sitting)
    end
    if isCust and a.book and (a.state == "toQueue" or a.state == "queue" or a.state == "toSeat") then
        local title, quality = State.BookInfo(a.book)
        if title then
            local g = Config.GENRES[title.genre].color
            local qc = Pix.Q[quality.id]
            local offX = (dir == "left") and -8 or ((dir == "right") and 2 or -3)
            local hx, hy = floor(wx * 2 + offX), floor((wy - 4.5) * 2)
            Hp(hx, hy, 7, 6, C.ink)
            Hp(hx + 1, hy + 1, 3, 4, g)
            Hp(hx + 4, hy + 1, 2, 4, C.cream)
            if quality.id >= 4 then Hp(hx + 1, hy + 1, 3, 1, qc) end
        end
    end
end

-- ---------------------------------------------------------------------------
-- 气泡 / 未解锁丝绒围栏与扩建浮标 / 建造网格与幽灵预览 / 光影
-- ---------------------------------------------------------------------------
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
        by = floor(cust.y * 8 - 24)
        useArt = T("bubble", bx, by)
    end
    if useArt then
        local inn = bm.inner
        local rx = OX + (bx + (inn and inn[1] or 2) * 0.5) * Z
        local ry = OY + (by + (inn and inn[2] or 2) * 0.5) * Z
        local rw = (inn and inn[3] or 20) * 0.5 * Z
        local rh = (inn and inn[4] or 16) * 0.5 * Z
        if b == "drink" then
            local dk = Config.DRINKS[cust.drink] or Config.DRINKS[1]
            local s = min(rw / 14, rh / 18)
            Sprites.Cup(nv, rx + floor((rw - 12 * s) * 0.5), ry + floor((rh - 16 * s) * 0.5), s, dk.color, 1)
        else
            local ic = BUBBLE_ICON[b]
            if ic then
                local isz = (Z >= 3) and 24 or 12
                Sprites.Icon(nv, ic, rx + floor((rw - isz) * 0.5), ry + floor((rh - isz) * 0.5), isz // 12)
            end
        end
    else
        bx = floor(cust.x * 8 - 5)
        by = floor(cust.y * 8 - 20)
        BubbleBox(bx, by, b == "angry" and BUBBLE_ANGRY or nil)
    end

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

function SceneView:DrawSpeech(a, hasBubble, l)
    if self.build_.active or not a or a.active == false or not a.say or a.say == "" then return end
    if not Camera.IsVisible(a.x * 8 - 18, a.y * 8 - 40, 36, 48, 16) then return end
    local fade = (a.sayT and a.sayT < 0.35)
    local alpha = fade and 155 or 235
    local tone = a.sayTone
    local bg, bd, tc = SAY_BG_CUST, SAY_BD_CUST, SAY_TXT_CUST
    if tone == "staff" then
        bg, bd, tc = SAY_BG_STAFF, SAY_BD_STAFF, SAY_TXT_STAFF
    elseif tone == "player" then
        bg, bd, tc = SAY_BG_PLAYER, SAY_BD_PLAYER, SAY_TXT_PLAYER
    elseif tone == "warn" then
        bg, bd, tc = SAY_BG_WARN, SAY_BD_WARN, SAY_TXT_WARN
    elseif tone == "angry" then
        bg, bd, tc = SAY_BG_ANGRY, SAY_BD_ANGRY, SAY_TXT_ANGRY
    elseif tone == "salon" then
        bg, bd, tc = SAY_BG_SALON, SAY_BD_SALON, SAY_TXT_SALON
    end

    local tw = SAY_W[a.say]
    if not tw then
        tw = Pix.TextWidth(a.say, 9.5, true, true)
        SAY_W[a.say] = tw
    end
    local pw = tw + 10
    local ph = 16
    local ax = OX + a.x * 8 * Z
    local headOffset = hasBubble and (a.y * 8 - 29) or (a.y * 8 - 14)
    local sy = floor(OY + headOffset * Z - ph - 3)
    local sx = floor(ax - pw * 0.5)
    if l then
        sx = max(l.x + 6, min(l.x + l.w - pw - 6, sx))
        sy = max(l.y + 42, sy)
    end
    for _ = 1, 2 do
        local bumped = false
        for i = 1, self.nSpeech do
            local sb = self.speechBoxes[i]
            if sx < sb.x + sb.w + 2 and sx + pw + 2 > sb.x and sy < sb.y + sb.h + 2 and sy + ph + 2 > sb.y then
                sy = sb.y - ph - 2
                bumped = true
            end
        end
        if not bumped then break end
    end
    if l then sy = max(l.y + 42, sy) end
    if self.nSpeech < 32 then
        self.nSpeech = self.nSpeech + 1
        local sb = self.speechBoxes[self.nSpeech]
        sb.x, sb.y, sb.w, sb.h = sx, sy, pw, ph
    end
    if nvgRoundedRect then
        nvgBeginPath(nv); nvgRoundedRect(nv, sx, sy, pw, ph, 5)
        nvgFillColor(nv, Pix.rgba(bg, alpha)); nvgFill(nv)
        if nvgStroke then
            nvgBeginPath(nv); nvgRoundedRect(nv, sx, sy, pw, ph, 5)
            nvgStrokeWidth(nv, 1.2); nvgStrokeColor(nv, Pix.rgba(bd, alpha)); nvgStroke(nv)
        end
    else
        Pix.Rect(nv, sx, sy, pw, ph, bg, alpha)
    end
    Pix.UiText(nv, sx + pw * 0.5, sy + 2.5, a.say, 9.5, tc, "center", fade and OPT_SAY_FADE or OPT_SAY)
end

function SceneView:DrawBuildOverlay()
    local b = self.build_
    if not b.active then return end
    local st = Map.StageBounds(State.ShopStage())

    -- 当前店面已围合地面浅网格线（一次合批绘制）
    nvgBeginPath(nv)
    for r = st.r0, st.r1 do
        for c = st.c0, st.c1 do
            nvgRect(nv, OX + c * 8 * Z, OY + r * 8 * Z, 8 * Z, 0.7)
            nvgRect(nv, OX + c * 8 * Z, OY + r * 8 * Z, 0.7, 8 * Z)
        end
    end
    nvgFillColor(nv, Pix.rgba(GRID_LINE, 48))
    nvgFill(nv)

    -- 门口迎宾柔和地面底色 (c=8..9, r=22..23)，隐藏几何线框
    W(64, 176, 16, 16, DOOR_MAT_FRAME, 26)

    -- 已选中家具柔和暖金光晕，无几何线框
    if b.selectedUid then
        for _, it in ipairs(Map.layoutItems or {}) do
            if it.uid == b.selectedUid then
                local pulse = floor(130 + 60 * sin(self.t * 5))
                local cx = OX + (it.c + it.w * 0.5) * 8 * Z
                local cy = OY + (it.r + it.h * 0.5) * 8 * Z
                Pix.Glow(nv, cx, cy, max(it.w, it.h) * 6.5 * Z, BUILD_SEL, pulse)
                break
            end
        end
    end

    -- 摆放 / 移动 半透明贴图预览与柔和底色（无几何线框）
    if b.placingType then
        local def = Config.Find(Config.FURNITURE, b.placingType)
        local gw, gh = Map.ItemFootprint(b.placingType, b.placingRot or 0)
        local gx, gy = b.ghostC * 8, b.ghostR * 8
        local tint = b.ghostValid and BUILD_OK or BUILD_BAD
        W(gx, gy, gw * 8, gh * 8, tint, 88)

        if def then
            local spName = (def.spriteV and (b.placingRot % 2 == 1)) and def.spriteV or def.sprite
            local sh = (def.id == "cabinet" or def.id == "trophy_case" or def.id == "merch_rack") and 21 or max(gh * 8, 12)
            DrawSpriteBox(spName, gx, gy + gh * 8 - sh, gw * 8, sh, false, 0.72)
        end

        local msg = b.ghostValid and "点「确认摆放」" or (b.ghostReason or "此处不可摆放")
        Pix.TextOutline(nv, OX + (gx + gw * 4) * Z, OY + gy * Z - 14, msg, 12, b.ghostValid and C.green or C.red, "center")
    end
end

function SceneView:DrawLighting(f)
    local st = Map.StageBounds(State.ShopStage())
    local decor = State.ActiveDecor()
    local x, y, w, h = OX, OY + st.wallTopY * Z, MAP_W * Z, (MAP_BOTTOM - st.wallTopY) * Z
    local lampK
    if World.phase == "night" then
        local darkness = min(1, World.nightT / 1.5)
        Pix.Rect(nv, x, y, w, h, C.night, floor(76 * darkness))
        lampK = 0.72 + 0.28 * darkness
    elseif World.phase == "closing" then
        Pix.Rect(nv, x, y, w, h, C.night, 62)
        lampK = 0.90
    elseif f > 0.7 then
        Pix.Rect(nv, x, y, w, h, C.dusk, floor(14 + 26 * (f - 0.7) / 0.3))
        lampK = 0.55 + 0.45 * (f - 0.7) / 0.3
    else
        lampK = (decor.id == "midnight") and 0.45 or 0.32
    end

    local add = Pix.BeginAdditive(nv)
    lampAlpha = floor((add and 76 or 42) * lampK)
    local lampCol = (decor.id ~= "classic" and decor.bulb) or C.lamp

    -- 后墙壁灯暖晕（随 4 阶房间拱窗自适应）
    local sconceY = st.wallTopY + 13
    for _, wx in ipairs(st.windows or {}) do
        Lamp(wx + 12, sconceY, 12, lampCol)
    end

    -- 玩家摆放的收银台 / 阅读桌 / 落地灯动态暖光晕
    if Map.counter then
        Lamp(Map.counter.c * 8 + Map.counter.w * 3, Map.counter.r * 8 - 4, 15, lampCol)
    end
    for i = 1, Map.SEAT_CAP, 2 do
        local seat = Map.seats[i]
        if seat then
            Lamp(seat.table[1] * 8 + 6, seat.table[2] * 8 - 2, 13, lampCol)
        end
    end
    for _, fl in ipairs(Map.floorLamps or {}) do
        if Camera.IsVisible(fl.c * 8 - 14, fl.r * 8 - 14, 36, 36, 16) then
            Lamp(fl.c * 8 + 4, fl.r * 8 - 8, 20, lampCol)
        end
    end
    for i, sl in ipairs(Map.streetLamps) do
        local lx = (st.lamps and st.lamps[i]) or (sl[1] * 8)
        Lamp(lx + 4, sl[2] * 8 - 18, lampK > 0.4 and 22 or 14, C.lamp)
    end

    if self.collectorFx.active then
        local cf = self.collectorFx
        local u = cf.t / cf.dur
        local fade = (u < 0.2) and (u / 0.2) or max(0, 1 - (u - 0.2) / 0.8)
        local cx, cy = cf.x, cf.y
        W(cx - 5, cy - 52, 10, 56, C.gold, floor(80 * fade))
        W(cx - 3, cy - 56, 6, 60, C.goldHi, floor(140 * fade))
        W(cx - 1, cy - 60, 2, 64, C.white, floor(180 * fade))
        Pix.Glow(nv, OX + cx * Z, OY + cy * Z, 22 * Z, C.gold, floor(130 * fade))
    end
    Pix.EndAdditive(nv)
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
        if p.alive and Camera.IsVisible(p.x - 4, p.y - 4, 8, 8, 16) then
            local a = p.life / p.max
            local x, y = p.x, p.y
            if p.kind == P_DUST then
                W(x, y, 1, 1, p.col, floor(160 * a))
            elseif p.kind == P_COIN then
                local spin = floor(self.t * 12 + i) % 2
                W(x - (spin == 0 and 1 or 0.5), y - 1, spin == 0 and 2 or 1, 2, C.gold, floor(255 * min(1, a * 2)))
            elseif p.kind == P_SPARK then
                local al = floor(255 * a)
                W(x, y - 1, 1, 3, p.col, al)
                W(x - 1, y, 3, 1, p.col, al)
            elseif p.kind == P_HEART then
                W(x - 2, y, 4, 3, C.red, floor(255 * a))
            elseif p.kind == P_STEAM then
                W(x, y, 1.5, 1.5, p.col, floor(200 * a))
            elseif p.kind == P_DROP then
                W(x, y, 1, 1, p.col, floor(255 * min(1, a * 2)))
            elseif p.kind == P_PUFF then
                W(x - 1, y - 1, 2, 2, p.col, floor(180 * a))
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

-- ---------------------------------------------------------------------------
-- 主绘制
-- ---------------------------------------------------------------------------
function SceneView:PushActor(n, a, pal, isCust, spriteKey)
    if a.active == false then return n end
    if not Camera.IsVisible(a.x * 8 - 8, a.y * 8 - 16, 16, 24, 16) then return n end
    local na = self.na + 1
    self.na = na
    local e = self.actorEntries[na]
    if not e then
        e = { kind = "actor" }
        self.actorEntries[na] = e
    end
    e.ref, e.pal, e.isCust, e.spriteKey = a, pal, isCust, spriteKey
    e.y = a.y * 8 + 3 + ((isCust and a.state == "sit") and 0.5 or 0)
    e.ord = 1000 + na
    n = n + 1
    self.dl[n] = e
    return n
end

function SceneView:Render(nvg)
    local curStage = State.ShopStage()
    if self.lastStage ~= curStage then
        self.lastStage = curStage
        local st = Map.StageBounds(curStage)
        Camera.SetRoomBounds(st.x0, st.wallTopY, st.x1, MAP_BOTTOM, st.defCx, st.defCy, st.defZ, true)
        self:SyncFurnPool()
    elseif self.furnVer ~= State.version then
        self:SyncFurnPool()
    end
    self.nSpeech = 0
    local l = self:GetAbsoluteLayout()
    nv = nvg
    Art.Tick(nvg)
    Camera.SetViewport(l.x, l.y, l.w, l.h)
    OX, OY, Z = Camera.Origin()
    self.ox, self.oy, self.z = OX, OY, Z
    local f = DayFrac()

    nvgSave(nvg)
    nvgScissor(nvg, l.x, l.y, l.w, l.h)

    self:DrawBackdrop(l)
    self:DrawWall(f)
    self:DrawFloor(f, l)
    self:DrawSideWalls()
    self:DrawFrontWall()

    local dl = self.dl
    local n = 0
    for i = 1, self.furnN do
        local e = self.furn[i]
        if Camera.IsVisible(e.c * 8 - 8, e.r * 8 - 20, e.w * 8 + 16, e.h * 8 + 30, 16) then
            n = n + 1
            dl[n] = e
        end
    end
    self.na = 0
    n = self:PushActor(n, World.player, Sprites.PAL_PLAYER, false, "char_manager")
    if World.cashier and World.cashier.active ~= false then
        n = self:PushActor(n, World.cashier, Sprites.PAL_CLERK, false, "char_cashier")
    end
    if World.barista and World.barista.active ~= false then
        n = self:PushActor(n, World.barista, Sprites.PAL_BARISTA, false, "char_barista")
    end
    for _, cust in ipairs(World.customers) do n = self:PushActor(n, cust, cust.pal, true) end
    if World.pedestrians then
        for _, ped in ipairs(World.pedestrians) do
            if ped.active then n = self:PushActor(n, ped, ped.pal, false) end
        end
    end
    for k = n + 1, #dl do dl[k] = nil end
    table.sort(dl, self.sortFn)

    for k = 1, n do
        local e = dl[k]
        local kind = e.kind
        if kind == "actor" then
            self:DrawActor(e.ref, e.pal, e.isCust, e.spriteKey)
        elseif kind == "layout" then
            local it = e.ref
            if it.type == "shelf" or it.type == "book_table" then
                self:DrawShelfItem(it)
            elseif it.type == "cabinet" then
                self:DrawCabinetItem(it)
            elseif it.type == "trophy_case" then
                self:DrawTrophyCaseItem(it)
            elseif it.type == "merch_rack" then
                self:DrawMerchRackItem(it)
            elseif it.type == "read_table" then
                self:DrawReadTableItem(it)
            elseif it.type == "counter" then
                self:DrawCounterItem(it)
            elseif it.type == "bar" then
                self:DrawBarItem(it)
            else
                self:DrawDecorPropItem(it)
            end
        elseif kind == "streetLamp" then
            self:DrawStreetLamp(e.idx)
        elseif kind == "tree" then
            self:DrawTree(e.idx)
        end
    end

    self:DrawLighting(f)
    self:DrawBuildOverlay()

    local p = World.player
    if p and (p.carryBooks or 0) > 0 then
        local bx = OX + floor((p.x * 8 - 2) * Z)
        local by = OY + floor((p.y * 8 - 5) * Z)
        for bk = 1, min(3, p.carryBooks) do
            local sy = by - (bk - 1) * max(2, Z)
            Pix.Rect(nv, bx, sy, 4 * Z, max(2, Z), C.ink)
            Pix.Rect(nv, bx + 1, sy + 1, 3 * Z, max(1, Z - 2), bk % 2 == 0 and C.amber or C.blue)
        end
    end
    local br = World.barista
    if br and br.active ~= false and br.carry then
        local dk = Config.DRINKS[br.carry]
        local hop = (floor(self.t * 3) % 2 == 0) and 0 or 1
        Sprites.Cup(nv, OX + floor((br.x * 8 - 1.5) * Z), OY + floor((br.y * 8 - 17 - hop) * Z), Z * 0.25,
            dk.color, 1)
    end
    if p and p.carry then
        local dk = Config.DRINKS[p.carry]
        if dk then
            local hop = (floor(self.t * 3) % 2 == 0) and 0 or 1
            Sprites.Cup(nv, OX + floor((p.x * 8 - 1.5) * Z), OY + floor((p.y * 8 - 17 - hop) * Z), Z * 0.25,
                dk.color, 1)
        end
    end
    for _, cust in ipairs(World.customers) do
        if Camera.IsVisible(cust.x * 8 - 8, cust.y * 8 - 24, 16, 24, 16) then
            self:DrawBubble(cust)
        end
    end
    for _, cust in ipairs(World.customers) do
        if cust.say then
            local hb = cust.bubble ~= nil and not ((cust.bubble == "heart" or cust.bubble == "angry") and cust.bubbleT > 1.2)
            self:DrawSpeech(cust, hb, l)
        end
    end
    self:DrawSpeech(World.cashier, false, l)
    self:DrawSpeech(World.barista, false, l)
    self:DrawSpeech(World.player, false, l)
    for _, tp in ipairs(World.tips) do
        if tp.active then
            local hop = (floor(self.t * 3) % 2 == 0) and 0 or 1
            local bx, by = floor(tp.x * 8 - 5), floor(tp.y * 8 - 9 - hop)
            W(bx, by, 10, 8, C.ink)
            W(bx + 1, by + 1, 8, 6, C.goldHi)
            Sprites.Icon(nv, "coin", OX + (bx + 2) * Z, OY + (by + 1) * Z, max(1, floor(Z * 0.5)))
        end
    end
    self:DrawTapMark()
    self:DrawParticles()
    self:DrawFloats()
    nvgRestore(nvg)
end

return SceneView
