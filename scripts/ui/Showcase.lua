-- ============================================================================
-- Showcase.lua  V2 全屏演出（传世孤本 / 限量签名版 / 书店升级 / 扩建 / 图鉴套装）
--   严格遵守每帧零分配原则：粒子池、字符串、文字样式表全部预建/事件驱动缓存
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")

local floor, sin, cos, random, max, min, pi = math.floor, math.sin, math.cos, math.random, math.max, math.min, math.pi
local C = Pix.C

local Showcase = UI.Widget:Extend("Showcase")

local MAX_P = 110
local K_MOTE, K_FIRE, K_COIN = 1, 2, 3

local BG_DARK     = { 24, 16, 14 }
local CARD_DARK   = { 20, 14, 12 }
local GOLD_RAY    = { 255, 212, 108 }
local ORBIT_WHITE = { 255, 248, 226 }

local OPT_HERO  = { bold = true, outline = C.ink, outlineW = 3, alpha = 255 }
local OPT_SUB   = { bold = false, outline = C.ink, outlineW = 1.5, alpha = 235 }
local OPT_NAME  = { bold = true, outline = C.ink, outlineW = 2.5, alpha = 255 }
local OPT_NEW   = { bold = true, outline = C.ink, outlineW = 1.5, alpha = 255 }
local OPT_VAL   = { bold = true, outline = C.ink, outlineW = 1.5, alpha = 255 }
local OPT_BODY  = { bold = false, shadow = true, alpha = 235 }
local OPT_LABEL = { bold = false, alpha = 180 }
local OPT_BTN   = { bold = true, outline = C.ink, outlineW = 1.5, alpha = 255 }

local function EaseOutBack(u)
    if u >= 1 then return 1 end
    local c1, c3 = 1.70158, 2.70158
    local x = u - 1
    return 1 + c3 * x * x * x + c1 * x * x
end

local function EaseOutQuad(u)
    if u >= 1 then return 1 end
    local inv = 1 - u
    return 1 - inv * inv
end

function Showcase:Init(props)
    props = props or {}
    props.onClick = function(widget, event) widget:HandleClick(event.x, event.y) end
    UI.Widget.Init(self, props)
    self.active = false
    self.mode = "book"    -- book / levelup / zone / set
    self.t = 0
    self.animT = 0        -- 扣除孤本前黑屏 0.6s 的演出时间
    self.preBlack = 0
    self.shakeT = 0
    self.minGuard = 1.2
    self.canSkip = true
    self.bookKey = nil
    self.q = 5
    self.isNew = false
    self.targetPrice = 0
    self.shownPrice = -1
    self.priceStr = "¥0"
    self.heroTxt = ""
    self.subTxt = ""
    self.nameTxt = ""
    self.qualTxt = ""
    self.genreTxt = ""
    self.blurbTxt = ""
    self.lvNumTxt = ""
    self.unlockTxt = ""
    self.fireStep = 0
    self.starDing = 0
    self.onDone = nil
    self.onCabinet = nil
    self.showCab = false
    self.bookOpt = { yaw = 1, t = 0, glow = 1, signProg = 0 }
    self.hits = {
        collect = { x = 0, y = 0, w = 0, h = 0 },
        cabinet = { x = 0, y = 0, w = 0, h = 0 },
    }

    self.parts = {}
    for i = 1, MAX_P do
        self.parts[i] = { alive = false, kind = K_MOTE, x = 0, y = 0, vx = 0, vy = 0, life = 0, max = 1, sz = 3, col = C.gold }
    end
    self.cursor = 1
    self.done = false
end

function Showcase:IsActive()
    return self.active
end

function Showcase:Emit(kind, x, y, vx, vy, life, sz, col)
    local p = self.parts[self.cursor]
    self.cursor = self.cursor % MAX_P + 1
    p.alive, p.kind, p.x, p.y, p.vx, p.vy = true, kind, x, y, vx, vy
    p.life, p.max, p.sz = life, max(0.05, life), sz or 3
    p.col = col or C.gold
end

function Showcase:BurstFirework(cx, cy, q)
    for k = 1, 22 do
        local ang = k / 22 * pi * 2 + random() * 0.25
        local sp = 60 + random() * 140
        local c = (q == 6) and Pix.RAINBOW[(k % 36) + 1] or C.goldHi
        self:Emit(K_FIRE, cx, cy, cos(ang) * sp, sin(ang) * sp - 20, 0.7 + random() * 0.5, 3 + random(0, 2), c)
    end
end

function Showcase:ResetParticles(q, price)
    for i = 1, MAX_P do self.parts[i].alive = false end
    for i = 1, 24 do
        self:Emit(K_MOTE, random(20, 340), random(80, 720), (random() - 0.5) * 14, -12 - random() * 20,
            2.2 + random() * 2.0, random(2, 4), (q == 6) and Pix.RAINBOW[(i % 36) + 1] or C.goldHi)
    end
    if q >= 5 and (price or 0) >= 200 then
        for i = 1, 18 do
            self:Emit(K_COIN, random(24, 336), -random(10, 140), (random() - 0.5) * 20, 90 + random() * 90,
                2.5 + random() * 1.0, 5, C.gold)
        end
    end
end

function Showcase:PlayBook(key, isNew, onDone, onCabinet)
    local title, quality, genre = State.BookInfo(key)
    if not title then
        if onDone then onDone() end
        return
    end
    self.active = true
    self.done = false
    self.mode = "book"
    self.bookKey = key
    self.q = quality.id
    self.isNew = isNew or false
    self.t = 0
    self.fireStep = 0
    self.starDing = 0
    self.preBlack = (quality.id >= 6) and 0.6 or 0
    self.animT = 0
    self.shakeT = (quality.id >= 6) and 0.9 or 0
    self.canSkip = not (isNew and not State.HasSeenShowcase(key))
    self.targetPrice = State.BookPrice(key)
    self.shownPrice = -1
    self.priceStr = "¥0"
    self.heroTxt = (quality.id >= 6) and "传世孤本!" or "限量签名版!"
    self.subTxt = genre.name .. " · " .. (isNew and "首次获得" or "典藏入库")
    self.nameTxt = title.name
    self.qualTxt = quality.full
    self.genreTxt = genre.name
    self.blurbTxt = title.blurb or ""
    self.onDone = onDone
    self.onCabinet = onCabinet
    self.showCab = (quality.id >= Config.Q_HARD) and State.CabinetsUnlocked() and State.HasFreeCabinet() and (onCabinet ~= nil)
    self:ResetParticles(quality.id, self.targetPrice)
    Audio.Play(quality.id >= 6 and "showcase" or "sign", 0.85)
    self:Show()
end

function Showcase:PlayLevelUp(lv, onDone)
    local info = State.LevelInfo(lv)
    self.active = true
    self.done = false
    self.mode = "levelup"
    self.q = (lv >= 8) and 6 or 5
    self.isNew = true
    self.t = 0
    self.preBlack = 0
    self.animT = 0
    self.shakeT = 0.25
    self.canSkip = true
    self.heroTxt = "书店升级!"
    self.subTxt = info and info.title or "更上一层楼"
    self.lvNumTxt = "Lv." .. lv
    self.unlockTxt = info and info.unlock or ""
    self.onDone = onDone
    self.onCabinet = nil
    self.showCab = false
    self:ResetParticles(5, 300)
    Audio.Play("showcase", 0.8)
    self:Show()
end

function Showcase:PlayZone(zone, onDone)
    self.active = true
    self.done = false
    self.mode = "zone"
    self.q = 5
    self.t = 0
    self.preBlack = 0
    self.animT = 0
    self.shakeT = 0.25
    self.canSkip = true
    self.heroTxt = "扩建落成!"
    self.subTxt = zone and zone.name or "新空间"
    self.lvNumTxt = zone and zone.name or ""
    self.unlockTxt = zone and zone.desc or ""
    self.onDone = onDone
    self.showCab = false
    self:ResetParticles(5, 300)
    Audio.Play("expand", 0.85)
    self:Show()
end

function Showcase:PlaySet(genreId, onDone)
    local g = Config.GENRES[genreId]
    local gb = Config.GENRE_BONUSES[genreId]
    self.active = true
    self.done = false
    self.mode = "set"
    self.q = 5
    self.t = 0
    self.preBlack = 0
    self.animT = 0
    self.shakeT = 0.2
    self.canSkip = true
    self.heroTxt = "套装集齐!"
    self.subTxt = (g and g.name or "") .. "全书目解锁"
    self.lvNumTxt = g and g.name or ""
    self.unlockTxt = gb and gb.desc or "永久加成已激活"
    self.onDone = onDone
    self.showCab = false
    self:ResetParticles(5, 300)
    Audio.Play("showcase", 0.8)
    self:Show()
end

function Showcase:Close()
    if not self.active then return end
    if self.mode == "book" and self.bookKey then
        State.MarkShowcaseSeen(self.bookKey)
    end
    self.active = false
    self.done = true
    self:Hide()
end

function Showcase:Tick(dt)
    if not self.active then return end
    self.t = self.t + dt
    self.animT = max(0, self.t - self.preBlack)

    -- 孤本三连烟花
    if self.q >= 6 and self.mode == "book" then
        if self.t >= self.preBlack + 0.05 and self.fireStep < 1 then
            self.fireStep = 1
            self:BurstFirework(180, 260, 6)
        elseif self.t >= self.preBlack + 0.38 and self.fireStep < 2 then
            self.fireStep = 2
            self:BurstFirework(95, 210, 6)
        elseif self.t >= self.preBlack + 0.72 and self.fireStep < 3 then
            self.fireStep = 3
            self:BurstFirework(265, 220, 6)
        end
    end

    -- 估值数字 0.8s 缓动滚动（只在数值变化时格式化字符串）
    if self.mode == "book" and self.animT > 0.25 then
        local u = min(1, (self.animT - 0.25) / 0.8)
        local curV = floor(self.targetPrice * EaseOutQuad(u) + 0.5)
        if curV ~= self.shownPrice then
            self.shownPrice = curV
            self.priceStr = "¥" .. Pix.NumComma(curV)
        end
    end

    -- 星级弹出叮音效
    if self.mode == "book" and self.animT > 0.45 then
        local starsShown = min(self.q, floor((self.animT - 0.45) / 0.08) + 1)
        if starsShown > self.starDing then
            self.starDing = starsShown
            Audio.Play("ding", 0.35)
        end
    end

    -- 粒子更新
    for i = 1, MAX_P do
        local p = self.parts[i]
        if p.alive then
            p.life = p.life - dt
            if p.life <= 0 then
                if p.kind == K_MOTE then
                    p.x, p.y = random(20, 340), 740
                    p.life, p.max = 2.6, 2.6
                else
                    p.alive = false
                end
            else
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
                if p.kind == K_FIRE then
                    p.vy = p.vy + 110 * dt
                end
            end
        end
    end
end

function Showcase:HandleClick(x, y)
    if not self.active then return end
    if not self.canSkip and self.t < self.minGuard then return end
    local at = self.animT
    if at < 0.75 then
        -- 快进到稳态展示
        self.t = self.preBlack + 1.2
        self.animT = 1.2
        return
    end
    local c = self.hits.cabinet
    if self.showCab and x >= c.x and x <= c.x + c.w and y >= c.y and y <= c.y + c.h then
        local fn, key = self.onCabinet, self.bookKey
        self:Close()
        if fn then fn(key) end
        return
    end
    local ok = self.hits.collect
    if (x >= ok.x and x <= ok.x + ok.w and y >= ok.y and y <= ok.y + ok.h) or self.t > 1.2 then
        local fn = self.onDone
        self:Close()
        if fn then fn() end
    end
end

local function DrawShowcaseBtn(nvg, x, y, w, h, fill, label)
    if nvgRoundedRect then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y + 3, w, h, 12)
        nvgFillColor(nvg, Pix.rgba(C.ink, 150))
        nvgFill(nvg)
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, w, h, 12)
        nvgFillColor(nvg, Pix.rgba(fill, 255))
        nvgFill(nvg)
        if nvgStroke then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, x, y, w, h, 12)
            nvgStrokeWidth(nvg, 2)
            nvgStrokeColor(nvg, Pix.rgba(C.cream, 180))
            nvgStroke(nvg)
        end
    else
        Pix.RectF(nvg, x, y, w, h, fill)
    end
    Pix.UiText(nvg, x + w * 0.5, y + h * 0.5 - 9, label, 18, C.cream, "center", OPT_BTN)
end

local function DrawStarShape(nvg, cx, cy, r, col, alpha)
    -- 六瓣简化星芒，柔和圆润
    Pix.Glow(nvg, cx, cy, r * 1.6, col, floor(alpha * 0.45))
    Pix.Tri(nvg, cx, cy - r, cx + r * 0.38, cy + r * 0.35, cx - r * 0.38, cy + r * 0.35, col, alpha)
    Pix.Tri(nvg, cx - r * 0.85, cy - r * 0.25, cx + r * 0.85, cy - r * 0.25, cx, cy + r * 0.65, col, alpha)
end

function Showcase:Render(nvg)
    if not self.active then return end
    local l = self:GetAbsoluteLayout()
    local scX = l.w / 360
    local scY = l.h / 780
    local k = min(scX, scY)
    local cx, cy = l.x + l.w * 0.5, l.y + l.h * 0.5

    -- 震屏偏移
    local sx, sy = 0, 0
    if self.t < self.shakeT then
        local amp = (self.q >= 6) and 6 or 2.5
        local fade = 1 - self.t / self.shakeT
        sx = sin(self.t * 62) * amp * fade
        sy = cos(self.t * 53) * amp * fade
    end

    -- 孤本 0.6 秒暗黑前奏：只有彩虹裂缝微光
    if self.t < self.preBlack then
        Pix.RectF(nvg, l.x, l.y, l.w, l.h, C.black, 245)
        local crackK = self.t / max(0.01, self.preBlack)
        local rb = Pix.Rainbow(self.t * 1.4)
        Pix.BeginAdditive(nvg)
        Pix.Glow(nvg, cx + sx, cy * 0.72 + sy, (30 + crackK * 110) * k, rb, floor(180 * crackK + 60))
        Pix.EndAdditive(nvg)
        Pix.Tri(nvg, cx - 2, cy * 0.72 - crackK * 110, cx + 3, cy * 0.72, cx - 1, cy * 0.72 + crackK * 110, C.white, 230)
        return
    end

    local t = self.animT
    local qCol = (self.q >= 6) and Pix.Rainbow(self.t * 0.45) or (Pix.Q[self.q] or C.gold)

    -- 1. 背景：品质径向渐变 + 暗角 + 14道慢转放射光
    Pix.RectF(nvg, l.x, l.y, l.w, l.h, BG_DARK, 240)
    if nvgRadialGradient and nvgFillPaint then
        local g = nvgRadialGradient(nvg, cx, cy * 0.76, 20 * k, max(l.w, l.h) * 0.78,
            Pix.rgba(qCol, 130), Pix.rgba(CARD_DARK, 240))
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x, l.y, l.w, l.h)
        nvgFillPaint(nvg, g)
        nvgFill(nvg)
    end

    -- 孤本背景旋涡圆环 + 14道放射条纹
    nvgSave(nvg)
    nvgTranslate(nvg, cx + sx, l.y + 320 * scY + sy)
    if self.q >= 6 and nvgStroke then
        for rIdx = 1, 3 do
            nvgBeginPath(nvg)
            nvgEllipse(nvg, 0, 0, (110 + rIdx * 48) * k, (75 + rIdx * 34) * k)
            nvgStrokeWidth(nvg, 2)
            nvgStrokeColor(nvg, Pix.rgba(Pix.Rainbow(self.t * 0.4 + rIdx * 0.2), 75))
            nvgStroke(nvg)
        end
    end
    Pix.BeginAdditive(nvg)
    local rot = self.t * 0.15
    local rayLen = max(l.w, l.h) * 0.95
    local nRays = 14
    for r = 1, nRays do
        local a0 = rot + r * (pi * 2 / nRays)
        local a1 = a0 + 0.10
        local rcol = (self.q >= 6) and Pix.Rainbow(self.t * 0.35 + r / nRays) or GOLD_RAY
        Pix.Tri(nvg, 0, 0, cos(a0) * rayLen, sin(a0) * rayLen, cos(a1) * rayLen, sin(a1) * rayLen, rcol, 50)
    end
    Pix.EndAdditive(nvg)
    nvgRestore(nvg)

    -- 2. 顶部大标题（y≈70）与副标题
    local titleScale = EaseOutBack(min(1, t / 0.35))
    local popScale = 1.6 - 0.6 * titleScale
    nvgSave(nvg)
    nvgTranslate(nvg, cx + sx, l.y + 68 * scY + sy)
    nvgScale(nvg, popScale, popScale)
    Pix.UiText(nvg, 0, -20, self.heroTxt, floor(36 * k), qCol, "center", OPT_HERO)
    nvgRestore(nvg)
    Pix.UiText(nvg, cx + sx, l.y + 114 * scY + sy, self.subTxt, floor(15 * k), C.cream, "center", OPT_SUB)

    -- 3. 中部展示主体（180×240 立体书 + 2 条环绕椭圆轨道）
    local midY = l.y + 310 * scY + sy
    if self.mode == "book" and self.bookKey then
        local bw, bh = 166 * k, 222 * k
        -- 两条品质色椭圆环绕轨道线 + 光点
        if nvgEllipse and nvgStroke then
            for trIdx = 1, 2 do
                local tilt = (trIdx == 1) and -0.28 or 0.28
                local rx, ry = bw * 0.82, bh * 0.24
                nvgSave(nvg)
                nvgTranslate(nvg, cx + sx, midY)
                if nvgRotate then nvgRotate(nvg, tilt) end
                nvgBeginPath(nvg)
                nvgEllipse(nvg, 0, 0, rx, ry)
                nvgStrokeWidth(nvg, 1.5)
                nvgStrokeColor(nvg, Pix.rgba(qCol, 130))
                nvgStroke(nvg)
                local orbAng = self.t * (trIdx == 1 and 2.2 or -1.8) + trIdx
                local ox, oy = cos(orbAng) * rx, sin(orbAng) * ry
                Pix.Glow(nvg, ox, oy, 10 * k, ORBIT_WHITE, 190)
                nvgBeginPath(nvg)
                nvgCircle(nvg, ox, oy, 3 * k)
                nvgFillColor(nvg, Pix.rgba(C.white, 240))
                nvgFill(nvg)
                nvgRestore(nvg)
            end
        end

        local entU = EaseOutBack(min(1, t / 0.45))
        local bScale = 0.3 + 0.7 * entU
        local yaw = (t < 0.45) and (1 - t / 0.45) or (sin(t * 1.8) * 0.12)
        self.bookOpt.yaw = yaw
        self.bookOpt.t = t
        self.bookOpt.glow = min(1, t / 0.3)
        self.bookOpt.signProg = (self.q == 5) and min(1, max(0, (t - 0.5) / 0.6)) or 1
        nvgSave(nvg)
        nvgTranslate(nvg, cx + sx, midY)
        nvgScale(nvg, bScale, bScale)
        Sprites.Book3D(nvg, self.bookKey, -bw * 0.5, -bh * 0.5, bw, bh, self.bookOpt)
        nvgRestore(nvg)
    else
        -- 升级 / 扩建 / 套装 复用徽章展示
        local entU = EaseOutBack(min(1, t / 0.35))
        Pix.Glow(nvg, cx + sx, midY, 100 * k, qCol, 130)
        nvgSave(nvg)
        nvgTranslate(nvg, cx + sx, midY)
        nvgScale(nvg, entU, entU)
        Pix.UiText(nvg, 0, -28 * k, self.lvNumTxt, floor(46 * k), C.goldHi, "center", OPT_HERO)
        nvgRestore(nvg)
    end

    -- 4. 书名 + NEW + 星级 + 信息面板
    if self.mode == "book" then
        local nameY = l.y + 474 * scY + sy
        Pix.UiText(nvg, cx + sx, nameY, self.nameTxt, floor(26 * k), C.white, "center", OPT_NAME)
        if self.isNew then
            local nx = cx + Pix.TextWidth(self.nameTxt, floor(26 * k), true, true) * 0.5 + 14 * k
            if nvgRoundedRect then
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, nx, nameY + 4 * k, 40 * k, 20 * k, 6)
                nvgFillColor(nvg, Pix.rgba(qCol, 240))
                nvgFill(nvg)
            end
            Pix.UiText(nvg, nx + 20 * k, nameY + 5 * k, "NEW", floor(12 * k), C.ink, "center", OPT_NEW)
        end

        -- 星级逐颗弹出
        local starY = l.y + 522 * scY + sy
        local nStars = self.q
        local starGap = 24 * k
        local sx0 = cx - (nStars - 1) * starGap * 0.5
        for st = 1, nStars do
            local stDelay = 0.45 + (st - 1) * 0.08
            if t >= stDelay then
                local sc = EaseOutBack(min(1, (t - stDelay) / 0.16))
                local scol = (self.q >= 6) and Pix.RAINBOW[((st * 6) % 36) + 1] or C.gold
                DrawStarShape(nvg, sx0 + (st - 1) * starGap, starY, 9 * k * sc, scol, 245)
            end
        end

        -- 信息面板
        local cardX, cardY = l.x + 20 * scX, l.y + 556 * scY
        local cardW, cardH = l.w - 40 * scX, 102 * scY
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, cardX, cardY, cardW, cardH, 14)
            nvgFillColor(nvg, Pix.rgba(CARD_DARK, 210))
            nvgFill(nvg)
            if nvgStroke then
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, cardX, cardY, cardW, cardH, 14)
                nvgStrokeWidth(nvg, 1.5)
                nvgStrokeColor(nvg, Pix.rgba(qCol, 150))
                nvgStroke(nvg)
            end
        else
            Pix.RectF(nvg, cardX, cardY, cardW, cardH, CARD_DARK, 210)
        end
        local colW = cardW / 3
        Pix.UiText(nvg, cardX + colW * 0.5, cardY + 12 * scY, "品质", floor(12 * k), C.dim, "center", OPT_LABEL)
        Pix.UiText(nvg, cardX + colW * 1.5, cardY + 12 * scY, "类别", floor(12 * k), C.dim, "center", OPT_LABEL)
        Pix.UiText(nvg, cardX + colW * 2.5, cardY + 12 * scY, "估值", floor(12 * k), C.dim, "center", OPT_LABEL)
        Pix.UiText(nvg, cardX + colW * 0.5, cardY + 30 * scY, self.qualTxt, floor(15 * k), qCol, "center", OPT_VAL)
        Pix.UiText(nvg, cardX + colW * 1.5, cardY + 30 * scY, self.genreTxt, floor(15 * k), C.cream, "center", OPT_VAL)
        Pix.UiText(nvg, cardX + colW * 2.5, cardY + 30 * scY, self.priceStr, floor(16 * k), C.goldHi, "center", OPT_VAL)
        Pix.UiText(nvg, cx, cardY + 64 * scY, self.blurbTxt, floor(13 * k), C.cream, "center", OPT_BODY)
    else
        local cardX, cardY = l.x + 28 * scX, l.y + 490 * scY
        local cardW, cardH = l.w - 56 * scX, 90 * scY
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, cardX, cardY, cardW, cardH, 14)
            nvgFillColor(nvg, Pix.rgba(CARD_DARK, 210))
            nvgFill(nvg)
        end
        Pix.UiText(nvg, cx, cardY + 32 * scY, self.unlockTxt, floor(15 * k), C.cream, "center", OPT_BODY)
    end

    -- 5. 粒子层
    for i = 1, MAX_P do
        local p = self.parts[i]
        if p.alive then
            local a = floor(235 * min(1, p.life / p.max))
            local px, py = l.x + p.x * scX, l.y + p.y * scY
            if p.kind == K_COIN then
                nvgBeginPath(nvg)
                nvgCircle(nvg, px, py, p.sz * k)
                nvgFillColor(nvg, Pix.rgba(C.gold, a))
                nvgFill(nvg)
            else
                Pix.RectF(nvg, px - p.sz * 0.5, py - p.sz * 0.5, p.sz * k, p.sz * k, p.col, a)
            end
        end
    end

    -- 6. 底部按钮（0.75s 后浮现）
    if t >= 0.75 then
        local by = l.y + l.h - 94 * scY
        local bh = 46 * scY
        if self.showCab then
            local bw = (l.w - 52 * scX) * 0.5
            self.hits.cabinet.x, self.hits.cabinet.y, self.hits.cabinet.w, self.hits.cabinet.h = l.x + 20 * scX, by, bw, bh
            self.hits.collect.x, self.hits.collect.y, self.hits.collect.w, self.hits.collect.h = l.x + 32 * scX + bw, by, bw, bh
            DrawShowcaseBtn(nvg, self.hits.cabinet.x, by, bw, bh, C.greenDk, "放进展柜")
            DrawShowcaseBtn(nvg, self.hits.collect.x, by, bw, bh, C.amberDk, "收入书库")
        else
            local bw = min(220 * scX, l.w - 60 * scX)
            local bx = cx - bw * 0.5
            self.hits.collect.x, self.hits.collect.y, self.hits.collect.w, self.hits.collect.h = bx, by, bw, bh
            self.hits.cabinet.w = 0
            DrawShowcaseBtn(nvg, bx, by, bw, bh, C.amberDk, self.mode == "book" and "收入书库" or "太棒了")
        end
    else
        self.hits.collect.w = 0
        self.hits.cabinet.w = 0
    end
end

return Showcase
