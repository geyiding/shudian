-- ============================================================================
-- BoxFx.lua  开盲盒全屏特效（全屏切幕，压暗可以更深）
--
--  ① 蓄力 1.5s：盲盒越抖越凶，背后光芒旋转；光芒颜色按本次最好品质逐级「升色」
--     白 → 蓝(平装) → 紫(精装) → 金(签名)，每升一级闪一圈光环 —— 开之前就让人心跳
--  ② 爆开 0.35s：全屏白闪、盒盖飞走、彩纸四散、光柱冲天
--  ③ 翻牌：三张卡飞出 → 逐张翻开；精装/签名翻开前先颤抖、卡缝漏光（签名颤得更久）
--  ④ 揭晓特效（按品质）：
--     盗版 灰烟+歪斜+盖「盗版」章 / 二手 扬尘 / 平装 蓝色星环 / 精装 紫光柱+升星+轻震
--     签名 白闪+金色旋转光芒+金纸雨+卡面扫光+手写签名逐笔出现+「限量签名版!」横幅+强震
--  点击：蓄力中点击 → 直接爆开；翻牌中点击 → 立即翻完；结束后按钮「收下」「再开一盒」
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Art = require("render/Art")

local floor, sin, cos, random, max, min, pi = math.floor, math.sin, math.cos, math.random, math.max, math.min, math.pi
local C = Pix.C

local BoxFx = UI.Widget:Extend("BoxFx")

local T_CHARGE = 1.5
local T_BURST = 0.35
local T_FLY = 0.4
local T_FLIP = 0.26
local CARD_W, CARD_H, CARD_GAP = 106, 166, 8      -- 三张卡占满 334/360 宽，3:4 书封 72×96
local MAX_P = 180

local CARD_ART = { "card_q1", "card_q2", "card_q3", "card_q4", "card_q5" }
local TIER_COL = { C.cream, C.cream, Pix.Q[3], Pix.Q[4], Pix.Q[5] }
local SUSPENSE = { 0.12, 0.12, 0.2, 0.6, 1.0 }       -- 翻牌前颤抖时长（按品质）
local CONFETTI = { C.red, C.gold, C.blue, C.green, C.purple, C.cream }
local Q_BANNER = { "盗版书…", "二手书", "平装本", "精装本!", "限量签名版!" }
local COL_SMOKE = { 150, 146, 140 }
local COL_DUST = { 196, 166, 120 }
local COL_STAMP = { 200, 80, 70 }
-- 横幅面板参数（按品质预建，渲染时不分配）
local BANNER_OPT = {}
for q = 1, 5 do
    BANNER_OPT[q] = { frame = Pix.Q[q], frameHi = C.white, fill = C.ink, fillLo = C.ink, art = "ui_banner" }
end

-- 粒子种类
local K_CONF, K_SPARK, K_PUFF, K_GOLD = 1, 2, 3, 4

function BoxFx:Init(props)
    props = props or {}
    props.onClick = function(widget, event) widget:HandleClick(event.x, event.y) end
    UI.Widget.Init(self, props)
    self.active = false
    self.t = 0
    self.results = {}
    self.cards = {}
    for i = 1, 3 do
        self.cards[i] = { x = 0, y = 0, tx = 0, ty = 0, flipAt = 0, revealAt = 99, revealed = false, fxT = 99 }
    end
    self.parts = {}
    for i = 1, MAX_P do
        self.parts[i] = { alive = false, kind = 0, x = 0, y = 0, vx = 0, vy = 0, life = 0, max = 1, col = C.white, rot = 0 }
    end
    self.pc = 1
    self.shake = 0
    self.flash = 0
    self.hits = { again = { x = 0, y = 0, w = 0, h = 0 }, collect = { x = 0, y = 0, w = 0, h = 0 } }
    self.cx, self.cy = 180, 300
    self.onCollect = nil
    self.onAgain = nil
end

function BoxFx:IsActive()
    return self.active
end

-- results: { {key, isNew}, ... }
function BoxFx:Play(boxId, results)
    self.active = true
    self.boxId = boxId
    self.results = results
    self.t = 0
    self.phase = "charge"
    self.best = 1
    local box = Config.Find(Config.BOXES, boxId)
    self.againLabel = "再开 ¥" .. (box and box.cost or 0)
    Art.Warm("card_back")
    Art.Warm(Sprites.BOX_ART[boxId])
    for i, r in ipairs(results) do
        local title, q = State.BookInfo(r.key)
        if title then Art.Warm(Sprites.COVER_ART[title.id]) end
        if q then
            Art.Warm(CARD_ART[q.id])
            if q.id > self.best then self.best = q.id end
        end
    end
    -- 升色节奏：最好品质越高，升级次数越多
    self.tierSteps = {}
    local steps = { [3] = 0.35, [4] = 0.75, [5] = 1.15 }
    for q = 3, self.best do self.tierSteps[#self.tierSteps + 1] = { at = steps[q], q = q } end
    self.tier = 1
    self.ringT = 99
    self.shake, self.flash = 0, 0
    self.signedT = 99
    self.bannerQ = nil
    self.bannerT = 99
    for _, p in ipairs(self.parts) do p.alive = false end
    for i, c in ipairs(self.cards) do
        c.revealed = false
        c.fxT = 99
        c.revealAt = 99
        c.flipAt = 99
        c.show = results[i] ~= nil
        c.priceStr = c.show and ("¥" .. State.BookPrice(results[i].key)) or ""
    end
    self.done = false
    self:Show()
    Audio.Play("box_charge", 0.75)
    print(string.format("[BoxFx] 开盒 #%d，最好品质 %d", boxId, self.best))
end

function BoxFx:Close()
    self.active = false
    self:Hide()
end

-- ---------------------------------------------------------------- 粒子
function BoxFx:Emit(kind, x, y, vx, vy, life, col)
    local p = self.parts[self.pc]
    self.pc = self.pc % MAX_P + 1
    p.alive, p.kind, p.x, p.y, p.vx, p.vy, p.life, p.max, p.col = true, kind, x, y, vx, vy, life, life, col
    p.rot = random() * pi
end

function BoxFx:Burst(kind, x, y, n, speed, life, col)
    for k = 1, n do
        local a = random() * pi * 2
        local sp = speed * (0.4 + random() * 0.6)
        local c = col or CONFETTI[(k % #CONFETTI) + 1]
        self:Emit(kind, x, y, cos(a) * sp, sin(a) * sp - speed * 0.25, life * (0.7 + random() * 0.5), c)
    end
end

-- ---------------------------------------------------------------- 时间线
function BoxFx:StartBurst()
    self.phase = "burst"
    self.burstT = 0
    self.flash = 1
    self.shake = 0.25
    Audio.Play("box_open", 0.9)
    local tc = TIER_COL[self.best]
    self:Burst(K_CONF, self.cx, self.cy, 50, 260, 1.4)
    self:Burst(K_SPARK, self.cx, self.cy, 20, 200, 0.8, tc)
    -- 卡片起点 / 终点 / 翻牌时间
    local n = #self.results
    local total = n * CARD_W + (n - 1) * CARD_GAP
    local x0 = self.cx - total / 2
    local tFlip = T_BURST + T_FLY + 0.25
    for i, c in ipairs(self.cards) do
        if c.show then
            c.x, c.y = self.cx - CARD_W / 2, self.cy - CARD_H / 2
            c.tx, c.ty = x0 + (i - 1) * (CARD_W + CARD_GAP), self.cy - CARD_H / 2 + 10
            c.flyAt = T_BURST + (i - 1) * 0.08
            local _, q = State.BookInfo(self.results[i].key)
            c.q = q and q.id or 1
            c.flipAt = tFlip + SUSPENSE[c.q]
            c.revealAt = c.flipAt + T_FLIP / 2
            tFlip = c.revealAt + ((c.q >= 4) and 0.7 or 0.35)
        end
    end
    self.endAt = tFlip + 0.2
    self.burstStart = self.t
end

function BoxFx:Reveal(i, quick)
    local c = self.cards[i]
    if c.revealed then return end
    c.revealed = true
    c.fxT = 0
    local cx, cy = c.tx + CARD_W / 2, c.ty + CARD_H / 2
    local q = c.q
    if q == 1 then
        self:Burst(K_PUFF, cx, cy, quick and 4 or 10, 60, 0.9, COL_SMOKE)
    elseif q == 2 then
        self:Burst(K_PUFF, cx, cy + 30, quick and 3 or 8, 50, 0.8, COL_DUST)
    elseif q == 3 then
        self:Burst(K_SPARK, cx, cy, quick and 6 or 14, 110, 0.7, Pix.Q[3])
    elseif q == 4 then
        self:Burst(K_SPARK, cx, cy, quick and 8 or 18, 130, 0.9, Pix.Q[4])
        self.shake = max(self.shake, quick and 0 or 0.15)
    else
        self:Burst(K_SPARK, cx, cy, 24, 180, 1.0, C.goldHi)
        if not quick then
            self.flash = max(self.flash, 0.8)
            self.shake = max(self.shake, 0.45)
            self.signedT = 0
        end
    end
    if q >= 4 and not quick then Audio.Play("rare", 0.95)
    elseif not quick then Audio.Play("page", 0.65) end
    if q >= 3 and (self.bannerQ == nil or q >= self.bannerQ) then
        self.bannerQ, self.bannerT = q, 0
    end
end

function BoxFx:SkipAll()
    for i, c in ipairs(self.cards) do
        if c.show and not c.revealed then
            c.flipAt = -1
            self:Reveal(i, true)
        end
    end
    self.endAt = (self.t - (self.burstStart or 0))
end

function BoxFx:Tick(dt)
    if not self.active then return end
    self.t = self.t + dt
    self.shake = max(0, self.shake - dt)
    self.flash = max(0, self.flash - dt * 2.5)
    self.ringT = self.ringT + dt
    self.signedT = self.signedT + dt
    self.bannerT = self.bannerT + dt

    if self.phase == "charge" then
        for _, st in ipairs(self.tierSteps) do
            if self.tier < st.q and self.t >= st.at then
                self.tier = st.q
                self.ringT = 0
                self:Burst(K_SPARK, self.cx, self.cy, 8, 120, 0.5, TIER_COL[st.q])
            end
        end
        if self.t >= T_CHARGE then self:StartBurst() end
    else
        local bt = self.t - self.burstStart
        if self.phase == "burst" and bt >= T_BURST then self.phase = "cards" end
        for i, c in ipairs(self.cards) do
            if c.show and not c.revealed and bt >= c.revealAt then self:Reveal(i, false) end
            -- 精装 / 签名翻牌前漏光
            if c.show and not c.revealed and c.q >= 4 and bt >= c.flipAt - SUSPENSE[c.q] and bt < c.flipAt then
                if random() < 0.5 then
                    local ex = c.tx + ((random() < 0.5) and 0 or CARD_W)
                    self:Emit(K_SPARK, ex, c.ty + random() * CARD_H, (ex > c.tx + 1) and 40 or -40, -10, 0.4,
                        Pix.Q[c.q])
                end
            end
        end
        if not self.done and bt >= self.endAt then self.done = true end
        -- 签名版：金纸雨
        if self.signedT < 2.5 and random() < 0.7 then
            local l = self:GetAbsoluteLayout()
            self:Emit(K_GOLD, l.x + random() * l.w, l.y - 4, (random() - 0.5) * 30, 60 + random() * 60, 3.0,
                (random() < 0.5) and C.gold or C.goldHi)
        end
    end

    for _, p in ipairs(self.parts) do
        if p.alive then
            p.life = p.life - dt
            if p.life <= 0 then
                p.alive = false
            else
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
                p.rot = p.rot + dt * 8
                if p.kind == K_CONF then
                    p.vy = p.vy + 260 * dt
                    p.vx = p.vx * 0.98
                elseif p.kind == K_GOLD then
                    p.vx = p.vx + sin(self.t * 3 + p.rot) * 20 * dt
                elseif p.kind == K_PUFF then
                    p.vx, p.vy = p.vx * 0.94, p.vy * 0.94 - 8 * dt
                end
            end
        end
    end
end

-- ---------------------------------------------------------------- 点击
local function Inside(h, x, y)
    return x >= h.x and x <= h.x + h.w and y >= h.y and y <= h.y + h.h
end

function BoxFx:HandleClick(x, y)
    if not self.active then return end
    if self.phase == "charge" then
        self.t = T_CHARGE
        for _, st in ipairs(self.tierSteps) do self.tier = max(self.tier, st.q) end
        self:StartBurst()
        return
    end
    if not self.done then
        self:SkipAll()
        return
    end
    if Inside(self.hits.collect, x, y) then
        self:Close()
        if self.onCollect then self.onCollect() end
    elseif Inside(self.hits.again, x, y) then
        local box = Config.Find(Config.BOXES, self.boxId)
        if box and State.data.coins >= box.cost and self.onAgain then
            self.onAgain(self.boxId)
        end
    end
end

-- ---------------------------------------------------------------- 绘制
local function Rays(nvg, cx, cy, n, rot, len, col, a)
    local half = pi / n * 0.45
    for k = 0, n - 1 do
        local ang = rot + k * 2 * pi / n
        Pix.Tri(nvg, cx, cy,
            cx + cos(ang - half) * len, cy + sin(ang - half) * len,
            cx + cos(ang + half) * len, cy + sin(ang + half) * len, col, a)
    end
end

local function Pillar(nvg, cx, top, bottom, w, col, a)
    if nvgLinearGradient and nvgFillPaint then
        local paint = nvgLinearGradient(nvg, cx, top, cx, bottom, Pix.rgba(col, 0), Pix.rgba(col, a))
        nvgBeginPath(nvg)
        nvgRect(nvg, cx - w / 2, top, w, bottom - top)
        nvgFillPaint(nvg, paint)
        nvgFill(nvg)
    else
        for k = 0, 3 do
            Pix.RectF(nvg, cx - w / 2, top + (bottom - top) * k / 4, w, (bottom - top) / 4, col, floor(a * (k + 1) / 5))
        end
    end
end

local function EaseOutBack(x)
    local c1 = 1.70158
    local c3 = c1 + 1
    return 1 + c3 * (x - 1) ^ 3 + c1 * (x - 1) ^ 2
end

function BoxFx:DrawCardBack(nvg, x, y, w, h)
    if Art.Draw(nvg, "card_back", x, y, w, h) then return end
    Pix.Rect(nvg, x, y, w, h, C.ink)
    Pix.Rect(nvg, x + 2, y + 2, w - 4, h - 4, C.wood2)
    if w > 20 then
        Pix.Frame(nvg, x + 5, y + 5, w - 10, h - 10, C.gold, 255, 1)
        for k = 0, 3 do Pix.Rect(nvg, x + 8, y + 14 + k * 38, w - 16, 1, C.wood1) end
        Pix.TextOutline(nvg, x + w / 2, y + h / 2 - 12, "?", 24, C.goldHi, "center")
    end
end

local function DrawSweepAndSig(nvg, cx, cy, cw, ch, q, t, fxT)
    if q >= 4 then
        local period = (q == 5) and 1.4 or 2.2
        local ph = (t % period) / period
        local sx = cx - 20 + ph * (cw + 40)
        if nvgScissor and nvgResetScissor then
            nvgScissor(nvg, cx, cy, cw, ch)
            Pix.RectF(nvg, sx, cy, 6, ch, C.white, 110)
            Pix.RectF(nvg, sx + 9, cy, 3, ch, C.white, 70)
            nvgResetScissor(nvg)
        elseif sx > cx and sx < cx + cw - 8 then
            Pix.RectF(nvg, sx, cy, 4, ch, C.white, 110)
            Pix.RectF(nvg, sx + 6, cy, 2, ch, C.white, 70)
        end
    end
    if q == 5 then
        local k = cw / 72
        local prog = min(1, max(0, fxT - 0.2) / 0.8)
        local px0, py0 = cx + 8 * k, cy + 80 * k
        local drawn = floor(prog * 8)
        for step = 0, drawn - 1 do
            local sx = px0 + step * 5 * k
            local sy = py0 + floor(sin(step * 1.7) * 3 * k)
            Pix.RectF(nvg, sx, sy, 5 * k, max(2, 2 * k), C.textDk)
        end
    end
end

function BoxFx:DrawCardFace(nvg, i, x, y, w, h, full)
    local r = self.results[i]
    local c = self.cards[i]
    local title, quality = State.BookInfo(r.key)
    if not title then return end
    local q = quality.id
    local qc = Pix.Q[q]
    local frameName = CARD_ART[q]
    local hasFrame = Art.Has(frameName)
    local kx, ky = w / CARD_W, h / CARD_H
    local tilt = (full and q == 1 and c.fxT < 0.5) and floor(sin(c.fxT * 40) * 2) or 0
    local float = (full and q == 5) and floor(sin(self.t * 3) * 2) or 0
    local cx, cy, cw, ch = x + 17 * kx + tilt, y + 26 * ky + float, 72 * kx, 96 * ky

    local drewFrame = false
    if hasFrame then
        Sprites.Cover(nvg, r.key, cx - 2 * kx, cy - 2 * ky, cw + 4 * kx, ch + 4 * ky, self.t)
        if full then DrawSweepAndSig(nvg, cx, cy, cw, ch, q, self.t, c.fxT) end
        drewFrame = Art.Draw(nvg, frameName, x, y, w, h)
    end
    if not drewFrame then
        Pix.Rect(nvg, x, y, w, h, C.ink)
        Pix.Rect(nvg, x + 2, y + 2, w - 4, h - 4, qc)
        Pix.Rect(nvg, x + 5, y + 5, w - 10, h - 10, C.ink)
        Pix.Rect(nvg, x + 6, y + 6, w - 12, h - 12, C.paper)
        if not full then return end
        Sprites.Cover(nvg, r.key, cx, cy, cw, ch, self.t)
        DrawSweepAndSig(nvg, cx, cy, cw, ch, q, self.t, c.fxT)
    end
    if not full then return end

    -- 签名版：边框跑马灯
    if q == 5 then
        local k = floor(self.t * 12)
        for s = 0, 7 do
            local pos = (k + s * 9) % ((w + h) * 2 // 6)
            local px, py
            local per = pos * 6
            if per < w then px, py = x + per, y + 2
            elseif per < w + h then px, py = x + w - 4, y + per - w
            elseif per < 2 * w + h then px, py = x + w - (per - w - h), y + h - 4
            else px, py = x + 2, y + h - (per - 2 * w - h) end
            Pix.Rect(nvg, px, py, 2, 2, C.white)
        end
    end
    -- 品质标签
    local tag = quality.name
    if drewFrame then
        Pix.Text(nvg, x + w / 2, y + 9 * ky, tag, 12, C.textDk, "center", 255, false)
    else
        local tw = Pix.TextWidth(tag, 12) + 8
        Pix.Rect(nvg, x + (w - tw) / 2, y + 8, tw, 16, qc)
        Pix.Text(nvg, x + w / 2, y + 10, tag, 12, (q == 5 or q == 3) and C.textDk or C.text, "center", 255, q ~= 5 and q ~= 3)
    end
    -- 盗版章
    if q == 1 then
        local k = min(1, c.fxT / 0.2)
        local size = (k < 1) and 24 or 12
        Pix.TextOutline(nvg, x + w - 22, y + 30, "盗", size, COL_STAMP, "center", floor(220 * k))
    end
    -- 书名 + 售价
    Pix.Text(nvg, x + w / 2, y + 130 * ky, title.name, 12, C.textDk, "center", 255, false)
    Pix.Text(nvg, x + w / 2, y + 146 * ky, c.priceStr, 12, C.amberDk, "center", 255, false)
    -- NEW
    if r.isNew then
        Pix.Rect(nvg, x + w - 30, y - 6, 32, 16, C.ink)
        Pix.Rect(nvg, x + w - 29, y - 5, 30, 14, C.red)
        Pix.Text(nvg, x + w - 14, y - 4, "NEW", 12, C.white, "center")
    end
end

function BoxFx:Render(nvg)
    if not self.active then return end
    Art.Tick(nvg)
    local l = self:GetAbsoluteLayout()
    self.cx = l.x + l.w / 2
    self.cy = l.y + l.h * 0.42
    local sx, sy = 0, 0
    if self.shake > 0 then
        local k = self.shake * 16
        sx, sy = floor(sin(self.t * 70) * k), floor(cos(self.t * 57) * k)
    end
    local cx, cy = self.cx + sx, self.cy + sy
    local box = Config.Find(Config.BOXES, self.boxId)

    -- 压暗（全屏切幕）
    local dimA = (self.phase == "charge") and floor(min(1, self.t / 0.3) * 215) or 215
    Pix.Rect(nvg, l.x, l.y, l.w, l.h, C.ink, dimA)

    if self.phase == "charge" then
        local tc = TIER_COL[self.tier]
        local k = self.t / T_CHARGE
        local add = Pix.BeginAdditive(nvg)
        Pix.Glow(nvg, cx, cy, 110 + 30 * k, tc, add and floor(90 + 90 * k) or 70)
        Rays(nvg, cx, cy, 12, self.t * (0.8 + 2 * k), 160 + 40 * k, tc, floor(40 + 60 * k))
        Pix.EndAdditive(nvg)
        -- 升色光环
        if self.ringT < 0.4 then
            local rr = floor(40 + self.ringT * 300)
            Pix.Frame(nvg, cx - rr, cy - rr, rr * 2, rr * 2, tc, floor(255 * (1 - self.ringT / 0.4)), 3)
        end
        -- 盒子：越来越抖，偶尔跳一下
        local amp = 1 + 6 * k
        local bx = floor(sin(self.t * 48) * amp)
        local hop = (k > 0.6) and floor(math.abs(sin(self.t * 9)) * 6 * k) or 0
        local bs = 8
        Sprites.Box(nvg, cx - 8 * bs + bx, cy - 8 * bs - hop, bs, self.boxId, self.t, 0)
        Pix.TextOutline(nvg, cx, l.y + l.h * 0.72, box and box.name or "", 24, C.cream, "center")
        Pix.Text(nvg, cx, l.y + l.h * 0.72 + 32, "点击开启", 12, C.dim, "center")
    else
        local bt = self.t - self.burstStart
        local tc = TIER_COL[self.best]
        -- 背后光芒（最好品质色）
        local add = Pix.BeginAdditive(nvg)
        local ra = (self.best >= 4) and 90 or 50
        Rays(nvg, cx, cy, 14, self.t * 0.6, 260, tc, ra)
        Pix.Glow(nvg, cx, cy, 160, tc, add and 90 or 50)
        -- 爆开光柱
        if bt < 1.0 then
            Pillar(nvg, cx, l.y, cy + 20, 60 * (1 - bt), tc, floor(200 * (1 - bt)))
        end
        Pix.EndAdditive(nvg)
        -- 盒盖飞走 / 盒身下沉淡出
        if bt < 0.6 then
            local k = bt / 0.6
            local bs = 8
            nvgSave(nvg)
            nvgGlobalAlpha(nvg, 1 - k)
            Sprites.Box(nvg, cx - 8 * bs, cy - 8 * bs + floor(k * 40), bs, self.boxId, self.t, floor(k * 30))
            nvgRestore(nvg)
        end
        -- 卡片
        for i, c in ipairs(self.cards) do
            if c.show and bt >= c.flyAt then
                local fk = min(1, (bt - c.flyAt) / T_FLY)
                local e = EaseOutBack(fk)
                local x = c.x + (c.tx - c.x) * e + sx
                local y = c.y + (c.ty - c.y) * e + sy
                -- 精装 / 签名：光柱
                if c.revealed and c.q >= 4 and c.fxT < 1.2 then
                    Pix.BeginAdditive(nvg)
                    Pillar(nvg, x + CARD_W / 2, l.y, y + CARD_H, CARD_W * 0.9, Pix.Q[c.q], floor(160 * (1 - c.fxT / 1.2)))
                    Pix.EndAdditive(nvg)
                end
                if c.revealed and c.q == 5 then
                    Pix.BeginAdditive(nvg)
                    Rays(nvg, x + CARD_W / 2, y + CARD_H / 2, 10, -self.t * 1.2, 120, C.gold, 70)
                    Pix.EndAdditive(nvg)
                end
                -- 翻牌：宽度按 cos 收缩再展开
                local w, full = CARD_W, true
                local face = c.revealed
                if bt >= c.flipAt and bt < c.flipAt + T_FLIP then
                    local fp = (bt - c.flipAt) / T_FLIP
                    w = floor(CARD_W * math.abs(cos(fp * pi)))
                    face = fp >= 0.5
                    full = false
                end
                -- 翻牌前颤抖
                local trem = 0
                if not c.revealed and bt < c.flipAt and bt >= c.flipAt - SUSPENSE[c.q] then
                    trem = floor(sin(bt * 60) * ((c.q >= 4) and 3 or 1))
                end
                local pop = 0
                if c.revealed and c.fxT < 0.25 then pop = floor(sin(c.fxT / 0.25 * pi) * 6) end
                local dx = x + (CARD_W - w) / 2 + trem - pop / 2
                local dy = y - pop
                if w >= 4 then
                    if face then
                        self:DrawCardFace(nvg, i, dx, dy, w + pop, CARD_H + pop, full)
                    else
                        self:DrawCardBack(nvg, dx, dy, w, CARD_H)
                    end
                end
            end
        end
        -- 横幅（揭晓到平装及以上）
        if self.bannerQ and self.bannerT < 99 then
            local q = self.bannerQ
            local drop = min(1, self.bannerT / 0.35)
            local by = l.y + l.h * 0.12 - floor((1 - EaseOutBack(drop)) * 60)
            local text = Q_BANNER[q]
            local tw = Pix.TextWidth(text, 24) + 40
            Pix.Panel(nvg, cx - tw / 2, by, tw, 40, BANNER_OPT[q])
            Pix.TextOutline(nvg, cx, by + 8, text, 24, (q == 5) and C.goldHi or Pix.Q[q], "center")
        end
        -- 结束按钮
        if self.done then
            local bw, bh = 128, 44
            local by = floor(l.y + l.h * 0.80)
            local x1 = floor(cx - bw - 6)
            local x2 = floor(cx + 6)
            local canAgain = box and State.data.coins >= box.cost
            local d1 = Pix.Button(nvg, x1, by, bw, bh, "normal", false)
            Pix.Text(nvg, x1 + bw / 2, by + 14 + d1, "收下", 12, C.text, "center")
            local d2 = Pix.Button(nvg, x2, by, bw, bh, canAgain and "primary" or "disabled", false)
            local label = canAgain and self.againLabel or "金币不足"
            Pix.Text(nvg, x2 + bw / 2, by + 14 + d2, label, 12, C.text, "center")
            local h1, h2 = self.hits.collect, self.hits.again
            h1.x, h1.y, h1.w, h1.h = x1, by, bw, bh
            h2.x, h2.y, h2.w, h2.h = x2, by, bw, bh
        else
            Pix.Text(nvg, cx, l.y + l.h * 0.80 + 14, "点击跳过", 12, C.dim, "center")
        end
    end

    -- 粒子
    for _, p in ipairs(self.parts) do
        if p.alive then
            local a = min(1, p.life / p.max * 1.5)
            local al = floor(255 * a)
            if p.kind == K_CONF or p.kind == K_GOLD then
                local wv = (floor(p.rot) % 2 == 0) and 4 or 2
                Pix.Rect(nvg, p.x - wv / 2, p.y - 2, wv, 4, p.col, al)
            elseif p.kind == K_SPARK then
                Pix.Rect(nvg, p.x - 1, p.y - 3, 2, 6, p.col, al)
                Pix.Rect(nvg, p.x - 3, p.y - 1, 6, 2, p.col, al)
            elseif p.kind == K_PUFF then
                local s = floor(6 + 10 * (1 - a))
                Pix.Rect(nvg, p.x - s / 2, p.y - s / 2, s, s, p.col, floor(180 * a))
            end
        end
    end

    -- 白闪
    if self.flash > 0 then
        Pix.Rect(nvg, l.x, l.y, l.w, l.h, C.white, floor(255 * min(1, self.flash)))
    end
end

return BoxFx
