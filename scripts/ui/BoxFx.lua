-- ============================================================================
-- BoxFx.lua  V2 开盲盒全屏演出：
--   ① 蓄力(0.9s + 可选升级预兆 +0.4s/级) → ② 开盖(0.3s) → ③ 落位展台(0.4s)
--   → ④ 品质从低到高逐本撕纸揭晓（Q1~Q4 展台叠加特效；Q5/Q6 进入 Showcase 全屏演出）
--   → ⑤ 展台总览（书下方奶油价签 + 品质 NEW + 收下 / 再开一盒 / 放进展柜）
--   严格每帧零分配：书状态、粒子池、预兆链、按钮文案与样式表全部预建缓存
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Art = require("render/Art")
local Theme = require("ui/Theme")

local floor, sin, cos, random, max, min, pi = math.floor, math.sin, math.cos, math.random, math.max, math.min, math.pi
local C = Pix.C

local BoxFx = UI.Widget:Extend("BoxFx")

local T_CHARGE_BASE = 0.9
local T_OMEN_STEP   = 0.4
local T_BURST       = 0.3
local T_FLY         = 0.4
local T_TEAR        = 0.25
local T_WAIT_REVEAL = 0.6
local MAX_P         = 180

local K_CONF, K_SPARK, K_PUFF, K_GOLD = 1, 2, 3, 4
local REVEAL_DUR = { 0.3, 0.4, 0.5, 0.9, 0.8, 0.8 }
local CONFETTI = { C.red, C.gold, C.blue, C.green, C.purple, C.cream }
local PLINTH_WOOD = { 108, 66, 44 }
local PLINTH_TOP  = { 142, 92, 58 }
local PLAQUE_BG   = { 34, 22, 16 }
local PLAQUE_EDGE = { 164, 128, 74 }
local PRICE_Q1    = { 228, 198, 134 }
local TAG_SHADOW  = { 24, 16, 14 }
local OPT_PLAQUE_TITLE = { bold = true, shadow = true, alpha = 255 }
local OPT_PLAQUE_PRICE = { bold = true, alpha = 255 }
local OPT_HINT      = { bold = false, outline = C.ink, outlineW = 1.5, alpha = 220 }
local OPT_BTN       = { bold = true, outline = C.ink, outlineW = 1.5, alpha = 255 }
local OPT_NEW       = { bold = true, alpha = 255 }

local function EaseOutBack(u)
    if u >= 1 then return 1 end
    local c1, c3 = 1.70158, 2.70158
    local x = u - 1
    return 1 + c3 * x * x * x + c1 * x * x
end

local MAX_CARDS = 10
local function TruncTitle(s)
    if type(s) ~= "string" then return "" end
    local len = utf8 and utf8.len and utf8.len(s)
    if not len or len <= 6 then return s end
    local cut = utf8.offset(s, 6)
    return cut and (string.sub(s, 1, cut - 1) .. "…") or s
end

local function CountUtf8(s)
    if type(s) ~= "string" then return 0 end
    local len = utf8 and utf8.len and utf8.len(s)
    return len or #s
end

function BoxFx:Init(props)
    props = props or {}
    props.onClick = function(widget, event) widget:HandleClick(event.x, event.y) end
    UI.Widget.Init(self, props)
    self.active = false
    self.phase = "idle"     -- charge / burst / fly / reveal / done
    self.t = 0
    self.phaseT = 0
    self.boxId = 1
    self.count = 1
    self.pullCount = 1
    self.instantSkip = false
    self.bestQ = 1
    self.chargeDur = T_CHARGE_BASE
    self.omenChain = { 1, 1, 1 }
    self.omenCount = 1
    self.omenIdx = 1
    self.curReveal = 1
    self.waitRevealT = 0
    self.shakeT = 0
    self.shakeAmp = 0
    self.flashA = 0
    self.flashCol = C.white
    self.done = false
    self.showcase_ = nil
    self.onCollect = nil
    self.onAgain = nil
    self.againStr = "再来一发"
    self.againCost = 20

    self.cards = {}
    self.sortBuf = {}
    for i = 1, MAX_CARDS do
        self.cards[i] = {
            key = nil, q = 1, isNew = false,
            revealed = false, tearing = false, tearT = 0, fxT = 0,
            shownInShowcase = false,
            nameTxt = "", shortName = "", shortLen = 0, priceTxt = "¥0",
            opt = { yaw = 0, t = 0, glow = 1, signProg = 1 },
        }
        self.sortBuf[i] = { key = nil, isNew = false, q = 1, title = nil, origIdx = i }
    end
    self.parts = {}
    for i = 1, MAX_P do
        self.parts[i] = { alive = false, kind = K_SPARK, x = 0, y = 0, vx = 0, vy = 0, life = 0, max = 1, sz = 3, col = C.gold }
    end
    self.cursor = 1
    self.hits = {
        collect = { x = 0, y = 0, w = 0, h = 0 },
        again   = { x = 0, y = 0, w = 0, h = 0 },
        cabinet = { x = 0, y = 0, w = 0, h = 0 },
        skip    = { x = 0, y = 0, w = 0, h = 0 },
    }
end

function BoxFx:SetShowcase(sc)
    self.showcase_ = sc
end

function BoxFx:IsActive()
    return self.active
end

function BoxFx:Emit(kind, x, y, vx, vy, life, sz, col)
    local p = self.parts[self.cursor]
    self.cursor = self.cursor % MAX_P + 1
    p.alive, p.kind, p.x, p.y, p.vx, p.vy = true, kind, x, y, vx, vy
    p.life, p.max, p.sz = life, max(0.05, life), sz or 3
    p.col = col or C.gold
end

function BoxFx:Burst(kind, x, y, n, speed, life, col)
    for k = 1, n do
        local a = random() * pi * 2
        local sp = speed * (0.45 + random() * 0.65)
        local c = col or CONFETTI[(k % #CONFETTI) + 1]
        self:Emit(kind, x, y, cos(a) * sp, sin(a) * sp - speed * 0.25, life * (0.7 + random() * 0.5), 3 + random(0, 2), c)
    end
end

function BoxFx:TriggerCabinet(key)
    local slot, err = State.PlaceInCabinet(key)
    if slot then
        Audio.Play("order", 0.8)
    elseif err then
        print("[BoxFx] 放进展柜: " .. tostring(err))
    end
end

function BoxFx:Play(boxId, results, forceOmen, instantSkip)
    self.boxId = boxId or 1
    self.active = true
    self.phase = "charge"
    self.t = 0
    self.phaseT = 0
    self.done = false
    self.curReveal = 1
    self.waitRevealT = 0
    self.shakeT = 0
    self.shakeAmp = 0
    self.flashA = 0
    for i = 1, MAX_P do self.parts[i].alive = false end

    local n = min(MAX_CARDS, max(1, #(results or {})))
    self.count = n
    self.pullCount = (n >= 10) and 10 or 1
    self.instantSkip = (instantSkip == true)

    -- 填充并按品质从低到高排序（把最好的留到最后揭晓）
    local list = self.sortBuf
    for i = 1, n do
        local r = results[i] or results[1]
        local t, q = State.BookInfo(r.key)
        local sb = list[i]
        sb.key, sb.isNew, sb.q, sb.title, sb.origIdx = r.key, r.isNew or false, q and q.id or 1, t, i
    end
    -- 手动简单插入排序 1..n（table.sort 会排序整个阵列，手写排序仅排前 n 项）
    for i = 2, n do
        local curItem = list[i]
        local j = i - 1
        while j >= 1 and (list[j].q > curItem.q or (list[j].q == curItem.q and list[j].origIdx > curItem.origIdx)) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = curItem
    end

    local bestQ = 1
    for i = 1, n do
        local src = list[i]
        local c = self.cards[i]
        c.key = src.key
        c.q = src.q
        c.isNew = src.isNew
        c.revealed = self.instantSkip
        c.tearing = false
        c.tearT = 0
        c.fxT = self.instantSkip and 1.0 or 0
        c.shownInShowcase = self.instantSkip
        c.nameTxt = src.title and src.title.name or "神秘书"
        c.shortName = TruncTitle(c.nameTxt)
        c.shortLen = CountUtf8(c.shortName)
        c.priceTxt = "¥" .. Pix.NumComma(State.BookPrice(src.key))
        c.opt.yaw, c.opt.t, c.opt.glow, c.opt.signProg = 0, 0, 1, self.instantSkip and 1 or 0
        if src.q > bestQ then bestQ = src.q end
    end
    self.bestQ = bestQ

    local box = Config.Find(Config.BOXES, self.boxId)
    if self.pullCount == 10 then
        self.againCost = box and (box.cost10 or box.cost * 10) or 180
        self.againStr = "十连再来 ¥" .. self.againCost
    else
        self.againCost = box and box.cost or 20
        self.againStr = "再来一发 ¥" .. self.againCost
    end

    local bname = Sprites.BOX_ART[boxId] or Sprites.BOX_ART[1]
    Art.Warm(bname)
    Art.Warm("pedestal")
    Art.Warm("book_wrap")

    if self.instantSkip then
        self.phase = "done"
        self.done = true
        self.curReveal = n + 1
        Audio.Play(bestQ >= 5 and "showcase" or "ding", 0.75)
        self:Show()
        return
    end

    -- ①′ 升级预兆（仅 Q >= 5 时 25% 概率多级跳光，纯演出不改变 results）
    self.omenIdx = 1
    if bestQ >= 5 and (forceOmen == true or (forceOmen == nil and random() < 0.25)) then
        if bestQ >= 6 then
            self.omenChain[1], self.omenChain[2], self.omenChain[3] = 4, 5, 6
            self.omenCount = 3
        else
            self.omenChain[1], self.omenChain[2] = 3, 5
            self.omenCount = 2
        end
    else
        self.omenChain[1] = bestQ
        self.omenCount = 1
    end
    self.chargeDur = T_CHARGE_BASE + (self.omenCount - 1) * T_OMEN_STEP

    Audio.Play("box_charge", 0.75)
    self:Show()
end

function BoxFx:EnterBurst()
    self.phase = "burst"
    self.phaseT = 0
    local col = (self.bestQ >= 6) and C.goldHi or (Pix.Q[self.bestQ] or C.white)
    self.flashA = (self.bestQ >= 4) and 170 or 120
    self.flashCol = col
    self:Burst(K_CONF, 180, 310, 28, 170, 1.1)
    self:Burst(K_SPARK, 180, 310, 22, 130, 0.8, col)
    Audio.Play("box_open", 0.9)
end

function BoxFx:StartCardReveal(idx)
    local c = self.cards[idx]
    if not c or c.tearing or c.revealed then return end
    c.tearing = true
    c.tearT = 0
    c.fxT = 0
    Audio.Play("tear", 0.75)
end

function BoxFx:FinishCardReveal(idx)
    local c = self.cards[idx]
    if not c or c.revealed then return end
    c.tearing = false
    c.revealed = true
    c.fxT = 0
    local q = c.q
    local cx = 70 + (idx - 1) * 110
    local cy = 320

    -- 品质梯级特效（逐档叠加）
    if q == 1 then
        self:Burst(K_PUFF, cx, cy, 8, 28, 0.5, C.dim)
    elseif q >= 2 then
        self:Burst(K_SPARK, cx, cy, 6, 48, 0.55, Pix.Q[2])
        if q >= 3 then
            self:Burst(K_SPARK, cx, cy - 20, 6, 70, 0.6, Pix.Q[3])
            Audio.Play("ding", 0.6)
        end
        if q >= 4 then
            self:Burst(K_SPARK, cx, cy, 12, 95, 0.85, Pix.Q[4])
            self.flashA = max(self.flashA, 55) -- 20% 紫色闪光
            self.flashCol = Pix.Q[4]
            self.shakeT = 0.15
            self.shakeAmp = 2
            Audio.Play("card_flip", 0.7)
        end
        if q >= 5 and self.showcase_ and not c.shownInShowcase then
            c.shownInShowcase = true
            local onDone = function()
                self:AdvanceReveal()
            end
            local onCab = function(k)
                self:TriggerCabinet(k)
                self:AdvanceReveal()
            end
            self.showcase_:PlayBook(c.key, c.isNew, onDone, onCab)
        end
    end
end

function BoxFx:AdvanceReveal()
    local n = self.count or 1
    while self.curReveal <= n and self.cards[self.curReveal].revealed do
        self.curReveal = self.curReveal + 1
    end
    if self.curReveal > n then
        self.phase = "done"
        self.phaseT = 0
        self.done = true
    else
        self.waitRevealT = 0
    end
end

function BoxFx:SkipToDone()
    if self.showcase_ and self.showcase_:IsActive() then return end
    local n = self.count or 1
    for i = 1, n do
        local c = self.cards[i]
        c.tearing = false
        c.revealed = true
        c.fxT = 1.0
        c.opt.yaw = 0
        c.opt.signProg = 1
    end
    self.curReveal = n + 1
    self.phase = "done"
    self.done = true
    self.phaseT = 0
end

function BoxFx:Tick(dt)
    if not self.active then return end
    -- 全屏演出播放期间由 Showcase 主导，暂停 BoxFx 阶段计时
    if self.showcase_ and self.showcase_:IsActive() then return end

    self.t = self.t + dt
    self.phaseT = self.phaseT + dt
    if self.flashA > 0 then self.flashA = max(0, self.flashA - 420 * dt) end
    if self.shakeT > 0 then self.shakeT = max(0, self.shakeT - dt) end

    local n = self.count or 1
    local isBatch = n > 3
    if self.phase == "charge" then
        if self.omenCount > 1 and self.phaseT >= T_CHARGE_BASE * 0.45 then
            local stepSpan = (self.chargeDur - T_CHARGE_BASE * 0.45) / self.omenCount
            local wantIdx = min(self.omenCount, 1 + floor((self.phaseT - T_CHARGE_BASE * 0.45) / max(0.05, stepSpan)))
            if wantIdx > self.omenIdx then
                self.omenIdx = wantIdx
                Audio.Play("omen", 0.7)
            end
        end
        if self.phaseT >= self.chargeDur then
            self:EnterBurst()
        end
    elseif self.phase == "burst" then
        if self.phaseT >= T_BURST then
            self.phase = "fly"
            self.phaseT = 0
        end
    elseif self.phase == "fly" then
        if self.phaseT >= T_FLY then
            self.phase = "reveal"
            self.phaseT = 0
            self.curReveal = 1
            self.waitRevealT = (isBatch and 0.08 or T_WAIT_REVEAL) * 0.6
        end
    elseif self.phase == "reveal" then
        local waitLim = isBatch and 0.08 or T_WAIT_REVEAL
        local tearLim = isBatch and 0.14 or T_TEAR
        if self.curReveal <= n then
            local c = self.cards[self.curReveal]
            if not c.revealed and not c.tearing then
                self.waitRevealT = self.waitRevealT + dt
                if self.waitRevealT >= waitLim then
                    self:StartCardReveal(self.curReveal)
                end
            elseif c.tearing then
                c.tearT = c.tearT + dt
                if c.tearT >= tearLim then
                    self:FinishCardReveal(self.curReveal)
                end
            elseif c.revealed then
                c.fxT = c.fxT + dt
                local fxLim = isBatch and 0.18 or (REVEAL_DUR[c.q] or 0.5)
                if c.fxT >= fxLim then
                    self:AdvanceReveal()
                end
            end
        else
            self:AdvanceReveal()
        end
    end

    for i = 1, n do
        local c = self.cards[i]
        c.opt.t = self.t
        if c.revealed then
            if c.q == 4 and c.fxT < 0.55 then
                c.opt.yaw = (c.fxT / 0.55) * 2
            else
                c.opt.yaw = 0
            end
            c.opt.signProg = (c.q == 5) and min(1, c.fxT / 0.6) or 1
        end
    end

    for i = 1, MAX_P do
        local p = self.parts[i]
        if p.alive then
            p.life = p.life - dt
            if p.life <= 0 then
                p.alive = false
            else
                p.x = p.x + p.vx * dt
                p.y = p.y + p.vy * dt
                if p.kind == K_CONF then
                    p.vy = p.vy + 140 * dt
                    p.vx = p.vx * 0.985
                end
            end
        end
    end
end

function BoxFx:Close()
    self.active = false
    self.done = false
    self.phase = "idle"
    self:Hide()
end

function BoxFx:HandleClick(x, y)
    if not self.active then return end
    if self.showcase_ and self.showcase_:IsActive() then
        self.showcase_:HandleClick(x, y)
        return
    end
    local sk = self.hits.skip
    if self.phase ~= "done" and sk.w > 0 and x >= sk.x and x <= sk.x + sk.w and y >= sk.y and y <= sk.y + sk.h then
        Audio.Play("click", 0.55)
        self:SkipToDone()
        return
    end

    if self.phase == "charge" then
        self:EnterBurst()
    elseif self.phase == "burst" or self.phase == "fly" then
        self.phase = "reveal"
        self.curReveal = 1
        self:StartCardReveal(1)
    elseif self.phase == "reveal" then
        local c = self.cards[self.curReveal]
        if c then
            if not c.tearing and not c.revealed then
                self:StartCardReveal(self.curReveal)
            elseif c.tearing then
                c.tearT = T_TEAR
                self:FinishCardReveal(self.curReveal)
            else
                self:AdvanceReveal()
            end
        end
    elseif self.phase == "done" then
        local col = self.hits.collect
        local aga = self.hits.again
        local cab = self.hits.cabinet
        if x >= col.x and x <= col.x + col.w and y >= col.y and y <= col.y + col.h then
            Audio.Play("click", 0.65)
            local fn = self.onCollect
            self:Close()
            if fn then fn() end
        elseif aga.w > 0 and x >= aga.x and x <= aga.x + aga.w and y >= aga.y and y <= aga.y + aga.h then
            local box = Config.Find(Config.BOXES, self.boxId)
            local need = (self.pullCount == 10) and (box and (box.cost10 or box.cost * 10) or 180) or (box and box.cost or 20)
            if box and State.BoxUnlocked(box.id) and State.data.coins >= need then
                Audio.Play("click", 0.65)
                if self.onAgain then self.onAgain(self.boxId, self.pullCount) end
            end
        elseif cab.w > 0 and x >= cab.x and x <= cab.x + cab.w and y >= cab.y and y <= cab.y + cab.h then
            for i = (self.count or 1), 1, -1 do
                if self.cards[i].q >= Config.Q_RARE and State.HasFreeCabinet() then
                    self:TriggerCabinet(self.cards[i].key)
                    break
                end
            end
        end
    end
end

local function DrawSmoothBtn(nvg, x, y, w, h, fill, stroke, label, enabled)
    local a = enabled and 255 or 140
    if nvgRoundedRect then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y + 3, w, h, 12)
        nvgFillColor(nvg, Pix.rgba(C.ink, 140))
        nvgFill(nvg)
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, w, h, 12)
        nvgFillColor(nvg, Pix.rgba(fill, a))
        nvgFill(nvg)
        if nvgStroke then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, x, y, w, h, 12)
            nvgStrokeWidth(nvg, 1.8)
            nvgStrokeColor(nvg, Pix.rgba(stroke, a))
            nvgStroke(nvg)
        end
    else
        Pix.RectF(nvg, x, y, w, h, fill, a)
    end
    Pix.UiText(nvg, x + w * 0.5, y + h * 0.5 - 8, label, 15, C.cream, "center", OPT_BTN)
end

function BoxFx:Render(nvg)
    if not self.active then return end
    local l = self:GetAbsoluteLayout()
    local scX, scY = l.w / 360, l.h / 780
    local k = min(scX, scY)
    local cx, cy = l.x + l.w * 0.5, l.y + l.h * 0.5

    local sx, sy = 0, 0
    if self.shakeT > 0 then
        sx = sin(self.t * 60) * self.shakeAmp
        sy = cos(self.t * 48) * self.shakeAmp
    end

    -- 暗底（签名/孤本蓄力压得更深）
    local bgA = (self.phase == "charge" and self.bestQ >= 5) and 220 or 185
    Pix.RectF(nvg, l.x, l.y, l.w, l.h, C.ink, bgA)

    -- 跳过按钮（非 done 状态）
    if self.phase ~= "done" then
        local sw, sh = 58 * k, 26 * k
        local bx, by = l.x + l.w - sw - 16 * k, l.y + 54 * k
        self.hits.skip.x, self.hits.skip.y, self.hits.skip.w, self.hits.skip.h = bx, by, sw, sh
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, bx, by, sw, sh, 10)
            nvgFillColor(nvg, Pix.rgba(C.wood1, 210))
            nvgFill(nvg)
        end
        Pix.UiText(nvg, bx + sw * 0.5, by + 5 * k, "跳过", 13, C.cream, "center", OPT_HINT)
    else
        self.hits.skip.w = 0
    end

    if self.phase == "charge" or self.phase == "burst" then
        local u = (self.phase == "charge") and min(1, self.phaseT / self.chargeDur) or 1
        local omenQ = self.omenChain[self.omenIdx] or self.bestQ
        local qCol = (omenQ >= 6) and Pix.Rainbow(self.t * 0.8) or (Pix.Q[omenQ] or C.cream)
        local floatY = (omenQ >= 6) and (-14 * k - sin(self.t * 5) * 4) or ((omenQ >= 4) and (-math.abs(sin(self.t * 7)) * 10 * u) or 0)
        local shake = (self.phase == "charge") and (1.5 + u * 5) or 0
        local bx = cx + sin(self.t * 58) * shake + sx
        local by = cy - 20 * k + floatY + sy

        -- 签名以上地面金光环；孤本加彩虹裂缝
        if omenQ >= 5 and nvgEllipse then
            Pix.BeginAdditive(nvg)
            Pix.Glow(nvg, cx, cy + 56 * k, (70 + u * 50) * k, qCol, 120)
            Pix.EndAdditive(nvg)
        end
        Pix.Glow(nvg, bx, by, (60 + u * 80) * k, qCol, floor(80 + u * 130))

        local s = floor((5 + u * 1.4) * k + 0.5)
        local lid = (self.phase == "burst") and (self.phaseT / T_BURST * 24) or (u * 2.5)
        local bidArt = (self.boxId <= 3) and self.boxId or 3
        Sprites.Box(nvg, bx - 8 * s, by - 8 * s, s, bidArt, self.t, lid)

        if self.phase == "charge" then
            Pix.UiText(nvg, cx, cy + 120 * k, "点击立刻开盒", 14, C.cream, "center", OPT_HINT)
        end
    else
        -- 展台 + 卡片（支持 单抽 1 本大特写 / 十连 2×5 垂直居中陈列 / 兼容 3 本）
        local n = self.count or 1
        local isBatch = n > 3
        local pedW, pedH = 336 * scX, 42 * scY
        local pedX, pedY = cx - pedW * 0.5 + sx, l.y + 422 * scY + sy
        local bw, bh, gapX, totalW, bx0, bookTopY
        local rowStep = 148 * k

        if n == 1 then
            bw, bh = 114 * k, 152 * k
            bx0 = cx - bw * 0.5 + sx
            bookTopY = pedY - bh - 4 * scY
        elseif isBatch then
            bw, bh = 60 * k, 80 * k
            gapX = 8 * k
            totalW = 5 * bw + 4 * gapX
            bx0 = cx - totalW * 0.5 + sx

            local availTop = l.y + 62 * scY
            local availBot = l.y + l.h - 116 * scY
            local midY = (availTop + availBot) * 0.5
            local blockH = 38 * k + rowStep + bh + 44 * k
            local topY = midY - blockH * 0.5
            bookTopY = topY + 38 * k + sy

            -- 十连顶部标题与双层陈列木架横板
            Pix.UiText(nvg, cx, topY + sy, "十连开盒成果", floor(18 * k), C.goldHi, "center", OPT_BTN)
            local shelfW = 340 * scX
            local sxShelf = cx - shelfW * 0.5 + sx
            for rowIdx = 0, 1 do
                local syShelf = bookTopY + rowIdx * rowStep + bh + 2 * k
                Pix.RectF(nvg, sxShelf, syShelf + 5 * k, shelfW, 7 * k, PLINTH_WOOD, 235)
                Pix.RectF(nvg, sxShelf + 4, syShelf, shelfW - 8, 5 * k, PLINTH_TOP, 245)
                Pix.RectF(nvg, sxShelf + 6, syShelf + 4 * k, shelfW - 12, 1.2 * k, C.gold, 110)
            end
        else
            bw, bh = 86 * k, 114 * k
            gapX = 22 * k
            totalW = n * bw + (n - 1) * gapX
            bx0 = cx - totalW * 0.5 + sx
            bookTopY = pedY - bh - 4 * scY
        end

        if not isBatch then
            if not Art.Draw(nvg, "pedestal", pedX, pedY, pedW, pedH) then
                if nvgRoundedRect then
                    nvgBeginPath(nvg)
                    nvgRoundedRect(nvg, pedX, pedY + 8, pedW, pedH - 8, 8)
                    nvgFillColor(nvg, Pix.rgba(PLINTH_WOOD, 255))
                    nvgFill(nvg)
                    nvgBeginPath(nvg)
                    nvgRoundedRect(nvg, pedX + 4, pedY, pedW - 8, 12, 4)
                    nvgFillColor(nvg, Pix.rgba(PLINTH_TOP, 255))
                    nvgFill(nvg)
                    Pix.RectF(nvg, pedX + 10, pedY + 14, pedW - 20, 2, C.gold, 200)
                else
                    Pix.RectF(nvg, pedX, pedY, pedW, pedH, PLINTH_WOOD)
                end
            end
        end

        local tearLim = isBatch and 0.14 or T_TEAR
        for i = 1, n do
            local c = self.cards[i]
            local x, y
            if n == 1 then
                x, y = bx0, bookTopY
            elseif isBatch then
                local row = (i - 1) // 5
                local col = (i - 1) % 5
                x = bx0 + col * (bw + gapX)
                y = bookTopY + row * rowStep
            else
                x = bx0 + (i - 1) * (bw + gapX)
                y = bookTopY
            end

            if self.phase == "fly" then
                local fu = EaseOutBack(min(1, self.phaseT / T_FLY))
                x = cx - bw * 0.5 + (x - (cx - bw * 0.5)) * fu
                y = cy - bh * 0.5 + (y - (cy - bh * 0.5)) * fu - sin(min(1, self.phaseT / T_FLY) * pi) * 40 * k
                Sprites.BookWrap(nvg, x, y, bw, bh, 0)
            elseif not c.revealed then
                Sprites.Book3D(nvg, c.key, x, y, bw, bh, c.opt)
                if c.tearing then
                    Sprites.BookWrap(nvg, x - 3, y - 3, bw + 6, bh + 6, c.tearT / tearLim)
                else
                    Sprites.BookWrap(nvg, x - 3, y - 3, bw + 6, bh + 6, 0)
                end
            else
                local qCol = (c.q >= 6) and Pix.Rainbow(self.t * 0.5) or (Pix.Q[c.q] or C.cream)
                if isBatch then
                    if c.q >= 2 then
                        Theme.BookAura(nvg, x, y, bw, bh, c.q, 1)
                    end
                else
                    if c.q >= 3 then
                        Pix.BeginAdditive(nvg)
                        Pix.RectF(nvg, x + bw * 0.12, y - 56 * k, bw * 0.76, bh + 56 * k, qCol, (c.q >= 4) and 28 or 18)
                        Pix.RectF(nvg, x + bw * 0.24, y - 42 * k, bw * 0.52, bh + 42 * k, qCol, (c.q >= 4) and 34 or 20)
                        Pix.EndAdditive(nvg)
                    end
                    if c.q >= 4 then
                        nvgSave(nvg)
                        nvgTranslate(nvg, x + bw * 0.5, y + bh * 0.5)
                        Pix.BeginAdditive(nvg)
                        for r = 1, 10 do
                            local a0 = self.t * 0.5 + r * (pi * 2 / 10)
                            local a1 = a0 + 0.12
                            Pix.Tri(nvg, 0, 0, cos(a0) * 90 * k, sin(a0) * 90 * k, cos(a1) * 90 * k, sin(a1) * 90 * k, qCol, 42)
                        end
                        Pix.EndAdditive(nvg)
                        nvgRestore(nvg)
                    end
                end

                Sprites.Book3D(nvg, c.key, x, y, bw, bh, c.opt)

                if c.isNew then
                    local nw = isBatch and (24 * k) or (30 * k)
                    local nh = isBatch and (12 * k) or (15 * k)
                    local nx, ny = x + bw - nw * 0.65, y - nh * 0.35
                    if nvgRoundedRect then
                        nvgBeginPath(nvg)
                        nvgRoundedRect(nvg, nx, ny, nw, nh, 5)
                        nvgFillColor(nvg, Pix.rgba(qCol, 245))
                        nvgFill(nvg)
                    end
                    Pix.UiText(nvg, nx + nw * 0.5, ny + (isBatch and 0.5 or 1) * k, "NEW", floor((isBatch and 8.5 or 10) * k), C.ink, "center", OPT_NEW)
                end

                local tagY = isBatch and (y + bh + 12 * k) or (pedY + pedH + 6 * scY)
                local tagW = (n == 1) and (152 * k) or (isBatch and (bw + 4 * k) or (bw + 10 * k))
                local tagX = x + (bw - tagW) * 0.5
                local tagH = isBatch and (33 * k) or (44 * k)
                local barCol = (c.q >= 2) and qCol or PLAQUE_EDGE
                if nvgRoundedRect then
                    nvgBeginPath(nvg)
                    nvgRoundedRect(nvg, tagX, tagY + 2, tagW, tagH, 6)
                    nvgFillColor(nvg, Pix.rgba(TAG_SHADOW, 130))
                    nvgFill(nvg)
                    nvgBeginPath(nvg)
                    nvgRoundedRect(nvg, tagX, tagY, tagW, tagH, 6)
                    nvgFillColor(nvg, Pix.rgba(PLAQUE_BG, 228))
                    nvgFill(nvg)
                    Pix.RectF(nvg, tagX + 4, tagY + 1, tagW - 8, 2, barCol, 225)
                    if nvgStroke then
                        nvgBeginPath(nvg)
                        nvgRoundedRect(nvg, tagX, tagY, tagW, tagH, 6)
                        nvgStrokeWidth(nvg, 1.0)
                        nvgStrokeColor(nvg, Pix.rgba(PLAQUE_EDGE, 135))
                        nvgStroke(nvg)
                    end
                else
                    Pix.RectF(nvg, tagX, tagY, tagW, tagH, PLAQUE_BG, 228)
                    Pix.RectF(nvg, tagX + 2, tagY, tagW - 4, 2, barCol, 225)
                end
                local priceCol = (c.q == 1) and PRICE_Q1 or qCol
                if isBatch then
                    local tSz = (c.shortLen <= 4) and floor(10.5 * k) or floor(9.2 * k)
                    Pix.UiText(nvg, tagX + tagW * 0.5, tagY + 5 * k, c.shortName, tSz, C.cream, "center", OPT_PLAQUE_TITLE)
                    Pix.UiText(nvg, tagX + tagW * 0.5, tagY + 18 * k, c.priceTxt, floor(10 * k), priceCol, "center", OPT_PLAQUE_PRICE)
                else
                    Pix.UiText(nvg, tagX + tagW * 0.5, tagY + 6 * k, c.nameTxt, floor(14 * k), C.cream, "center", OPT_PLAQUE_TITLE)
                    Pix.UiText(nvg, tagX + tagW * 0.5, tagY + 24 * k, c.priceTxt, floor(13 * k), priceCol, "center", OPT_PLAQUE_PRICE)
                end
            end
        end

        if self.phase == "reveal" then
            local hintY = isBatch and (bookTopY + rowStep + bh + 54 * k) or (pedY + pedH + 66 * scY)
            Pix.UiText(nvg, cx, hintY, "点击拆开或跳过", 14, C.cream, "center", OPT_HINT)
        elseif self.phase == "done" then
            local hasHigh = self.bestQ >= Config.Q_RARE and State.CabinetsUnlocked() and State.HasFreeCabinet()
            local box = Config.Find(Config.BOXES, self.boxId)
            local canAgain = box and State.BoxUnlocked(box.id) and State.data.coins >= (self.againCost or box.cost)
            local by = l.y + l.h - 102 * scY
            local bhBtn = 44 * scY
            local rowW = l.w - 36 * scX
            if hasHigh then
                local bw3 = (rowW - 16 * scX) / 3
                local x1 = l.x + 18 * scX
                self.hits.collect.x, self.hits.collect.y, self.hits.collect.w, self.hits.collect.h = x1, by, bw3, bhBtn
                self.hits.cabinet.x, self.hits.cabinet.y, self.hits.cabinet.w, self.hits.cabinet.h = x1 + bw3 + 8 * scX, by, bw3, bhBtn
                self.hits.again.x, self.hits.again.y, self.hits.again.w, self.hits.again.h = x1 + 2 * (bw3 + 8 * scX), by, bw3, bhBtn
                DrawSmoothBtn(nvg, self.hits.collect.x, by, bw3, bhBtn, C.wood3, C.cream, "收下", true)
                DrawSmoothBtn(nvg, self.hits.cabinet.x, by, bw3, bhBtn, C.greenDk, C.goldHi, "放进展柜", true)
                DrawSmoothBtn(nvg, self.hits.again.x, by, bw3, bhBtn, C.amberDk, C.goldHi, self.againStr, canAgain)
            else
                local bw2 = (rowW - 10 * scX) / 2
                local x1 = l.x + 18 * scX
                self.hits.collect.x, self.hits.collect.y, self.hits.collect.w, self.hits.collect.h = x1, by, bw2, bhBtn
                self.hits.again.x, self.hits.again.y, self.hits.again.w, self.hits.again.h = x1 + bw2 + 10 * scX, by, bw2, bhBtn
                self.hits.cabinet.w = 0
                DrawSmoothBtn(nvg, self.hits.collect.x, by, bw2, bhBtn, C.wood3, C.cream, "收下", true)
                DrawSmoothBtn(nvg, self.hits.again.x, by, bw2, bhBtn, C.amberDk, C.goldHi, self.againStr, canAgain)
            end
        end
    end

    -- 粒子层
    for i = 1, MAX_P do
        local p = self.parts[i]
        if p.alive then
            local a = floor(240 * min(1, p.life / p.max))
            Pix.RectF(nvg, l.x + p.x * scX, l.y + p.y * scY, p.sz * k, p.sz * k, p.col, a)
        end
    end

    if self.flashA > 1 then
        Pix.RectF(nvg, l.x, l.y, l.w, l.h, self.flashCol, floor(self.flashA))
    end
end

return BoxFx
