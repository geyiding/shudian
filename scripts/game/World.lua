-- ============================================================================
-- World.lua  店内实时模拟（V1 全自动经营）：
--   * 三名常驻员工全部自动干活：收银员、调饮师、店长（自动补货+巡店）
--   * 玩家不再点击走位；营业日打烊后 4 秒夜晚过渡并自动开启次日，全流程非阻塞
--   * 顾客状态机：toShelf → browse ─┬─(买/借) → toQueue → queue → (收银员结账) → toDoor
--                                  ├─(看书)  → toSeat  → sit(点饮品 → 调饮师送达 → 阅读) → toDoor
--                                  └─(没书)  → confused → toDoor
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Outing = require("game/Outing")
local Salon = require("game/Salon")
local Map = require("game/Map")
local Events = require("game/Events")

local World = {}

World.player = nil     -- 店长（自动补货 + 巡店）
World.cashier = nil    -- 常驻收银员
World.barista = nil    -- 常驻调饮师
World.customers = {}
World.queue = {}
World.orders = {}
World.seatOcc = {}
World.reserved = {}
World.cabReserved = {}
World.floats = {}
World.tips = {}        -- 签名以上书成交冒出的小费钱袋气泡
World.phase = "open"   -- setup / open / closing / night
World.buildMode = false
World.paused = false
World.time = 0
World.spawnT = 2
World.closeT = 0
World.nightT = 0
World.checkoutT = 0
World.checkoutNeed = 1
World.brewT = 0
World.brewNeed = 1
World.brewDrink = nil
World.lastBrewDrink = 1
World.dingT = 99
World.tapMark = { c = 0, r = 0, t = 99 }
World.hint = "auto"
World.hintTarget = { kind = nil, idx = 0 }
World.lastReport = nil
World.cb = {}          -- onOpenShelf(i) / onDayEnd(report) / onToast(msg) / onSfx(name, gain) / onUnlockZone(id)

local pool = {}
local nextUid = 0
local menuBuf = {}

World.HINTS = {
    setup   = "点右下「装修」买并摆好 收银台·书架·阅读桌",
    serve   = "点顾客头像或需求图标查看详情并服务",
    auto    = "店员自动营业中 · 点「升级」可切换自己做或招聘店员",
    manual  = "亲力亲为营业中 · 点顾客头像/需求图标即可接待",
    order   = "有可交付的熟客委托",
    empty   = "书卖光了 去开盲盒补货",
    closing = "打烊送客 · 打烊后可调整装修",
    night   = "打烊中 · 可装修或点「开门营业」",
}

local BUY_INTENT_SAYS    = { "想买本好书", "逛逛买本书", "挑本心仪的书" }
local BORROW_INTENT_SAYS = { "想借本书看", "来借本读物", "借本回去读" }
local BROWSE_SAYS        = { "这本看起来不错", "翻翻这本试试" }
local QUEUE_BUY_SAYS     = { "就买这本，请结账", "老板，买单！" }
local QUEUE_RENT_SAYS    = { "我要借阅这本", "麻烦办下借书" }
local URGE_QUEUE_SAYS    = { "麻烦快点结账呀", "前面还要等多久" }
local THANKS_BUY_SAYS    = { "买到好书啦，谢谢！", "谢谢，下次再来" }
local THANKS_RENT_SAYS   = { "借好书啦，按时还", "谢谢，先回去读" }
local DRINK_HAPPY_SAYS   = { "好喝！边喝边看书", "谢谢！真解渴" }
local ANGRY_SAYS         = { "等太久了，不买了！", "太慢啦，下次不来" }
local CONFUSED_SAYS      = { "没找到想要的书…", "下次再来逛逛吧" }

local DRINK_ORDER_SAYS, DRINK_BREW_SAYS = {}, {}
for _, dk in ipairs(Config.DRINKS) do
    DRINK_ORDER_SAYS[dk.id] = "来杯" .. dk.name
    DRINK_BREW_SAYS[dk.id]  = "现榨" .. dk.name .. "中"
end

local PATROL_FALLBACK = { { 6, 19 }, { 11, 19 }, { 8, 17 }, { 6, 15 } }

-- ---------------------------------------------------------------- 工具
local function RandRange(t)
    return t[1] + math.random() * (t[2] - t[1])
end

local function Pick(list)
    return list[math.random(1, #list)]
end

local function WeightedKey(weights)
    local total = 0
    for _, w in pairs(weights) do total = total + w end
    local r = math.random() * total
    for _, k in ipairs({ "buy", "borrow", "read" }) do
        local w = weights[k] or 0
        if r < w then return k end
        r = r - w
    end
    return "buy"
end

local function Toast(msg)
    if World.cb.onToast then World.cb.onToast(msg) end
end
local function Sfx(name, gain)
    if World.cb.onSfx then World.cb.onSfx(name, gain) end
end

-- ---------------------------------------------------------------- 飘字池 / 小费池 / 特效事件池
local FLOAT_POOL = 28
for i = 1, FLOAT_POOL do
    World.floats[i] = { active = false, x = 0, y = 0, t = 0, text = "", color = "gold" }
end

local TIP_POOL = 6
for i = 1, TIP_POOL do
    World.tips[i] = { active = false, x = 0, y = 0, amount = 0, t = 0 }
end

local EVENT_POOL = 32
World.events = {}
World.eventHead, World.eventTail = 1, 1
for i = 1, EVENT_POOL do
    World.events[i] = { kind = "", x = 0, y = 0, n = 0 }
end

function World.Emit(kind, x, y, n)
    local e = World.events[World.eventTail]
    e.kind, e.x, e.y, e.n = kind, x, y, n or 0
    World.eventTail = World.eventTail % EVENT_POOL + 1
    if World.eventTail == World.eventHead then
        World.eventHead = World.eventHead % EVENT_POOL + 1
    end
end

function World.PollEvent()
    if World.eventHead == World.eventTail then return nil end
    local e = World.events[World.eventHead]
    World.eventHead = World.eventHead % EVENT_POOL + 1
    return e
end

function World.AddFloat(x, y, text, color)
    local best = nil
    for _, f in ipairs(World.floats) do
        if not f.active then best = f break end
        if not best or f.t > best.t then best = f end
    end
    best.active = true
    best.x, best.y, best.t = x, y, 0
    best.text = text
    best.color = color or "gold"
end

function World.AddTip(x, y, amount)
    if amount <= 0 then return end
    local slot = nil
    for _, tp in ipairs(World.tips) do
        if not tp.active then slot = tp break end
        if not slot or tp.t > slot.t then slot = tp end
    end
    slot.active = true
    slot.x, slot.y, slot.amount, slot.t = x, y, math.max(1, math.floor(amount)), 0
end

function World.ClaimTip(idx, halfAuto)
    local tp = World.tips[idx]
    if not tp or not tp.active then return 0 end
    tp.active = false
    local got = halfAuto and math.max(1, math.floor(tp.amount * 0.5)) or tp.amount
    got = State.Earn(got, "tip")
    World.AddFloat(tp.x, tp.y - 0.6, "小费+" .. got, "gold")
    World.Emit("coin", tp.x, tp.y, halfAuto and 2 or 5)
    if not halfAuto then World.Emit("tip_claim", tp.x, tp.y, got) end
    Sfx("coin", halfAuto and 0.45 or 0.8)
    return got
end

function World.TapTip(wx, wy)
    for idx, tp in ipairs(World.tips) do
        if tp.active then
            local tx, ty = tp.x * 8, tp.y * 8
            if math.abs(wx - tx) <= 7 and math.abs(wy - ty) <= 7 then
                World.ClaimTip(idx, false)
                return true
            end
        end
    end
    return false
end

-- ---------------------------------------------------------------- 角色移动
local function NewActor()
    return {
        x = 0, y = 0, c = 0, r = 0, dir = "down",
        path = nil, pi = 1, moving = false, anim = 0,
        say = nil, sayT = 0, sayTone = "cust",
        salonChatT = 0, pendingReply = nil, pendingReplyT = 0,
    }
end

local function SetSay(a, text, dur, tone)
    if not a then return end
    a.say = text
    a.sayT = dur or 2.8
    a.sayTone = tone or "cust"
end

local function TickSay(a, dt)
    if a and a.say then
        a.sayT = a.sayT - dt
        if a.sayT <= 0 then
            a.say = nil
            a.sayT = 0
        end
    end
end

local function PlaceAt(a, c, r)
    a.c, a.r = c, r
    a.x, a.y = c + 0.5, r + 0.5
    a.path, a.pi, a.moving = nil, 1, false
end

local function CurrentTile(a)
    local c, r = math.floor(a.x), math.floor(a.y)
    if Map.IsWalkable(c, r) then return c, r end
    return a.c, a.r
end

local function GoTo(a, gc, gr)
    local sc, sr = CurrentTile(a)
    local path = Map.FindPath(sc, sr, gc, gr)
    if not path then return false end
    a.path, a.pi = path, 1
    a.moving = #path > 0
    if not a.moving then a.x, a.y, a.c, a.r = gc + 0.5, gr + 0.5, gc, gr end
    return true
end

local function StepMove(a, dt, speed)
    if not a.moving then return true end
    local tc, tr = Map.IdxToTile(a.path[a.pi])
    local tx, ty = tc + 0.5, tr + 0.5
    local dx, dy = tx - a.x, ty - a.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local step = speed * dt
    if math.abs(dx) > math.abs(dy) then
        a.dir = dx > 0 and "right" or "left"
    elseif dy ~= 0 then
        a.dir = dy > 0 and "down" or "up"
    end
    a.anim = a.anim + dt
    if dist <= step then
        a.x, a.y, a.c, a.r = tx, ty, tc, tr
        a.pi = a.pi + 1
        if a.pi > #a.path then
            a.moving, a.path = false, nil
            return true
        end
    else
        a.x = a.x + dx / dist * step
        a.y = a.y + dy / dist * step
    end
    return false
end

local function Cheb(c1, r1, c2, r2)
    return math.max(math.abs(c1 - c2), math.abs(r1 - r2))
end

-- ---------------------------------------------------------------- 初始化
function World.Init(callbacks)
    World.cb = callbacks or {}
    World.player = NewActor()
    World.cashier = NewActor()
    World.barista = NewActor()
    World.Reset()
end

-- 街道行人对象池（6 槽，零分配）
local MAX_PEDS = 6
World.pedestrians = {}
for i = 1, MAX_PEDS do
    World.pedestrians[i] = {
        active = false, x = 0, y = 26, vx = 2, dir = "right", anim = 0,
        turnIn = false, turned = false, targetDoorX = 8.5,
        pal = { h = Config.HAIR_COLORS[1], s = Config.SKIN_COLORS[1], c = Config.SHIRT_COLORS[1], p = Config.PANTS_COLORS[1], a = Config.SHIRT_COLORS[1] },
    }
end
local pedSpawnT = 3.0

local function SyncActorsToMap()
    if Map.counter and Map.counter.staff and State.CashierOnDuty() then
        local cs = Map.counter.staff
        PlaceAt(World.cashier, cs[1], cs[2])
        World.cashier.dir = "down"
        World.cashier.idleT = 0
        World.cashier.say = nil
        World.cashier.active = true
    else
        World.cashier.dir = "down"
        World.cashier.idleT = 0
        World.cashier.say = nil
        World.cashier.active = false
        PlaceAt(World.cashier, -2, -2)
    end

    if Map.bar and Map.bar.staff and State.BaristaOnDuty() then
        local bs = Map.bar.staff
        PlaceAt(World.barista, bs[1], bs[2])
        World.barista.dir = "down"
        World.barista.state = "atBar"
        World.barista.carry = nil
        World.barista.carryFor = nil
        World.barista.carryUid = 0
        World.barista.idleT = 0
        World.barista.say = nil
        World.barista.active = true
    else
        World.barista.dir = "down"
        World.barista.state = "atBar"
        World.barista.carry = nil
        World.barista.carryFor = nil
        World.barista.carryUid = 0
        World.barista.idleT = 0
        World.barista.say = nil
        World.barista.active = false
        PlaceAt(World.barista, -2, -2)
    end

    local p = World.player
    local pts = Map.PatrolPoints and Map.PatrolPoints()
    local mp = (pts and pts[1]) or { 6, 19 }
    PlaceAt(p, mp[1], mp[2])
    p.dir = "down"
    p.state = "idle"
    p.targetShelf = nil
    p.carryBooks = 0
    p.carry = nil
    p.carryFor = nil
    p.carryUid = 0
    p.say = nil
    p.idleT = 0
    p.patrolIdx = 1
end

local function ClearTransientCustomers()
    for i = #World.customers, 1, -1 do
        local cust = World.customers[i]
        if cust.book then State.ReturnBook(cust.shelf, cust.slot, cust.book, cust.fromCabinet) end
        cust.book = nil
        pool[#pool + 1] = cust
        World.customers[i] = nil
    end
    for i = #World.queue, 1, -1 do World.queue[i] = nil end
    for i = #World.orders, 1, -1 do World.orders[i] = nil end
    for i = 1, Map.SEAT_CAP do World.seatOcc[i] = nil end
    for i = 1, Map.SHELF_CAP do
        if not World.reserved[i] then World.reserved[i] = {}
        else for k in pairs(World.reserved[i]) do World.reserved[i][k] = nil end end
    end
    for i = 1, Map.CABINET_CAP do World.cabReserved[i] = nil end
    for idx, tp in ipairs(World.tips) do
        if tp.active then World.ClaimTip(idx, true) end
    end
    World.checkoutT = 0
    World.brewT = 0
    World.brewDrink = nil
    World.cashierGreetUid = 0
    if World.player then
        World.player.carry = nil
        World.player.carryFor = nil
        World.player.carryUid = 0
        if World.player.state == "toCashier" or World.player.state == "cashiering"
            or World.player.state == "toBar" or World.player.state == "brewing"
            or World.player.state == "delivering" then
            World.player.state = "idle"
        end
    end
end

function World.Reset()
    Map.ApplyLayout(State.data and State.data.layout or {}, State.data and State.data.zones or { front = true })
    for i = 1, MAX_PEDS do World.pedestrians[i].active = false end
    pedSpawnT = 2.0
    ClearTransientCustomers()
    for _, f in ipairs(World.floats) do f.active = false end

    SyncActorsToMap()

    World.buildMode = false
    World.phase = State.IsShopReady() and "open" or "setup"
    World.spawnT = 2
    World.closeT = 0
    World.nightT = 0
    World.lastBrewDrink = 1
    World.dingT = 99
    World.paused = false
end

function World.EnterBuildMode()
    if World.buildMode then return true end
    if World.phase ~= "setup" and World.phase ~= "night" then
        if World.phase == "closing" then
            Toast("正在送客打烊，稍候即可装修")
        else
            Toast("营业中不可装修，请打烊后再调整")
        end
        return false
    end
    ClearTransientCustomers()
    World.buildMode = true
    World.hint = "setup"
    return true
end

function World.ExitBuildMode()
    if not World.buildMode then return end
    World.buildMode = false
    Map.ApplyLayout(State.data.layout, State.data.zones)
    SyncActorsToMap()
    if State.IsShopReady() then
        State.data.openedOnce = true
        if World.phase == "setup" then
            World.phase = "open"
            World.spawnT = 1.2
        end
    else
        World.phase = "setup"
    end
end

function World.IsReserved(i, s)
    return World.reserved[i] and World.reserved[i][s] ~= nil
end

function World.InFlightBooks()
    local list = {}
    for _, c in ipairs(World.customers) do
        if c.book then list[#list + 1] = c.book end
    end
    return list
end

function World.HasCounterWork()
    if State.CashierOnDuty() or not Map.counter then return false end
    return #World.queue > 0
end

function World.HasBarWork()
    if State.BaristaOnDuty() or not Map.bar then return false end
    return #World.orders > 0
end

function World.ServeCounter()
    if World.paused or World.buildMode then return false end
    if not Map.counter or not Map.counter.staff then
        Toast("需先摆放收银台")
        return false
    end
    if State.CashierOnDuty() then
        Toast("收银员正在值班中")
        return false
    end
    if #World.queue == 0 then
        Toast("暂无顾客排队结账")
        return false
    end
    local p = World.player
    if p.carry then
        Toast("先把饮品送给客人哦")
        return false
    end
    if p.state == "toCashier" or p.state == "cashiering" then return true end
    p.carryBooks = 0
    p.targetShelf = nil
    local cs = Map.counter.staff
    p.state = "toCashier"
    SetSay(p, "来啦，马上帮您收银", 2.2, "player")
    if p.c == cs[1] and p.r == cs[2] then
        p.moving, p.path = false, nil
        p.state = "cashiering"
        p.dir = "down"
    elseif not GoTo(p, cs[1], cs[2]) then
        p.state = "idle"
        return false
    end
    Sfx("click", 0.5)
    return true
end

function World.ServeBar()
    if World.paused or World.buildMode then return false end
    if not Map.bar or not Map.bar.staff then
        Toast("需先摆放咖啡吧台")
        return false
    end
    if State.BaristaOnDuty() then
        Toast("调饮师正在值班中")
        return false
    end
    if #World.orders == 0 then
        Toast("暂无顾客点单饮品")
        return false
    end
    local p = World.player
    if p.carry then
        Toast("正在为您送饮品")
        return false
    end
    if p.state == "toBar" or p.state == "brewing" or p.state == "delivering" then return true end
    p.carryBooks = 0
    p.targetShelf = nil
    local bs = Map.bar.staff
    p.state = "toBar"
    SetSay(p, "这就去现榨饮品", 2.2, "player")
    if p.c == bs[1] and p.r == bs[2] then
        p.moving, p.path = false, nil
        p.state = "brewing"
        p.dir = "down"
    elseif not GoTo(p, bs[1], bs[2]) then
        p.state = "idle"
        return false
    end
    Sfx("click", 0.5)
    return true
end

local demandBuf = {}
function World.CustomerDemandInfo(cust)
    if not cust then return nil end
    local d = State.data
    local day = d and d.day or 1
    if (cust.state == "toQueue" or cust.state == "queue") and cust.book and (cust.intent == "buy" or cust.intent == "borrow") then
        if cust.intent == "buy" then
            local bonus = 0.0
            local _, quality = State.BookInfo(cust.book)
            if (cust.type.id == "bookworm" or cust.type.id == "collector") and quality and quality.id >= Config.Q_HARD then
                bonus = Config.COLLECTOR_BONUS
            end
            local price = math.floor(State.BookPrice(cust.book, cust.fromCabinet) * (1 + bonus) + 0.5)
            demandBuf.kind = "buy"
            demandBuf.bookKey = cust.book
            demandBuf.price = price
            demandBuf.hasBonus = bonus > 0
            demandBuf.inCabinet = cust.fromCabinet == true
            demandBuf.waiting = (cust.state == "queue")
            demandBuf.rentDays = nil
            demandBuf.returnDay = nil
            demandBuf.drinkId = nil
            return demandBuf
        else
            local dur = math.max(1, math.floor(cust.rentDays or Config.RENT_DAYS or 2))
            demandBuf.kind = "borrow"
            demandBuf.bookKey = cust.book
            demandBuf.price = State.RentFee(cust.book)
            demandBuf.rentDays = dur
            demandBuf.returnDay = day + dur
            demandBuf.waiting = (cust.state == "queue")
            demandBuf.hasBonus = false
            demandBuf.inCabinet = false
            demandBuf.drinkId = nil
            return demandBuf
        end
    elseif cust.state == "sit" and cust.drink and not cust.drinkServed then
        demandBuf.kind = "drink"
        demandBuf.drinkId = cust.drink
        demandBuf.price = State.DrinkPrice(cust.drink)
        demandBuf.waiting = true
        demandBuf.bookKey = nil
        demandBuf.hasBonus = false
        demandBuf.inCabinet = false
        demandBuf.rentDays = nil
        demandBuf.returnDay = nil
        return demandBuf
    end
    return nil
end

function World.FindDemandCustomerAt(wx, wy)
    local best, bestScore = nil, -math.huge
    for _, cust in ipairs(World.customers) do
        local info = World.CustomerDemandInfo(cust)
        if info then
            local cx, cy = cust.x * 8, cust.y * 8
            local hitBody = math.abs(wx - cx) <= 9 and wy >= cy - 15 and wy <= cy + 6
            local hitBubble = math.abs(wx - cx) <= 10 and wy >= cy - 28 and wy <= cy - 11
            if hitBody or hitBubble then
                local sc = cy + (hitBubble and 2 or 0)
                if sc > bestScore then
                    best, bestScore = cust, sc
                end
            end
        end
    end
    return best
end

function World.ServeCustomer(uid)
    if World.paused or World.buildMode then return false end
    local cust = nil
    for _, c in ipairs(World.customers) do
        if c.uid == uid then cust = c break end
    end
    if not cust then
        Toast("顾客已经离开啦")
        return false
    end
    local info = World.CustomerDemandInfo(cust)
    if not info then
        Toast("该顾客当前暂无待办需求")
        return false
    end
    if info.kind == "buy" or info.kind == "borrow" then
        if State.CashierOnDuty() then
            Toast("收银员正在自动办理中")
            return false
        end
        return World.ServeCounter()
    else
        if State.BaristaOnDuty() then
            Toast("调饮师正在自动制作中")
            return false
        end
        return World.ServeBar()
    end
end

function World.TapServiceAt(wx, wy)
    if not State.CashierOnDuty() and #World.queue > 0 then
        for _, cust in ipairs(World.queue) do
            if math.abs(wx - cust.x * 8) <= 8 and wy >= cust.y * 8 - 18 and wy <= cust.y * 8 + 6 then
                return World.ServeCounter()
            end
        end
    end
    if not State.BaristaOnDuty() and #World.orders > 0 then
        for _, cust in ipairs(World.orders) do
            if math.abs(wx - cust.x * 8) <= 8 and wy >= cust.y * 8 - 18 and wy <= cust.y * 8 + 6 then
                return World.ServeBar()
            end
        end
    end
    return false
end

-- ---------------------------------------------------------------- 交互（点书架开货架 / 点收银台吧台亲自服务 / 点地面不乱跑）
function World.Tap(c, r)
    if World.paused then return end
    local kind, ref = Map.Kind(c, r)
    if not kind then return end
    World.tapMark.c, World.tapMark.r, World.tapMark.t = c, r, 0
    if kind == "shelf" then
        if State.ShelfUnlocked(ref) then
            if World.cb.onOpenShelf then World.cb.onOpenShelf(ref) end
        else
            Toast("升级「书架」解锁")
        end
    elseif kind == "counter" then
        if not State.CashierOnDuty() and #World.queue > 0 and World.cb.onOpenCustomer then
            World.cb.onOpenCustomer(World.queue[1])
        else
            World.ServeCounter()
        end
    elseif kind == "bar" then
        if not State.BaristaOnDuty() and #World.orders > 0 and World.cb.onOpenCustomer then
            World.cb.onOpenCustomer(World.orders[1])
        else
            World.ServeBar()
        end
    elseif kind == "cabinet" then
        if State.CabinetSlotActive(ref) then
            if World.cb.onOpenCabinet then
                World.cb.onOpenCabinet(ref)
            else
                Toast("典藏展柜：专展孤本，提升客流与打赏")
            end
        end
    elseif kind == "trophy_case" then
        if World.cb.onOpenTrophy then
            World.cb.onOpenTrophy(ref)
        else
            Toast("荣誉奖杯柜：点击查看历届外出获奖履历")
        end
    elseif kind == "merch_rack" then
        if World.cb.onOpenMerch then
            World.cb.onOpenMerch(ref)
        else
            Toast("文创精品架：陈列售卖游园会文创周边")
        end
    end
end

function World.GoStock()
    for i = 1, Map.SHELF_CAP do
        if Map.shelves[i] and State.ShelfUnlocked(i) and State.ShelfEmptyCount(i) > 0 then
            if World.cb.onOpenShelf then World.cb.onOpenShelf(i) end
            return true
        end
    end
    for i = 1, Map.SHELF_CAP do
        if Map.shelves[i] and State.ShelfUnlocked(i) then
            if World.cb.onOpenShelf then World.cb.onOpenShelf(i) end
            return true
        end
    end
    Toast("请先点右下「装修」摆放书架")
    return false
end

-- ---------------------------------------------------------------- 顾客
local function SpawnInterval()
    return State.TrafficInfo().interval
end

local function MaxCustomers()
    return State.CustomerCap()
end

local function PickType()
    local lv = State.StoreLevel()
    local cabN = State.CabinetFilledCount()
    local rep = State.data.rep
    local total = 0
    for _, t in ipairs(Config.CUSTOMER_TYPES) do
        if not t.unlockLv or lv >= t.unlockLv then
            total = total + t.weight + (t.cabWeight or 0) * cabN + (t.repWeight or 0) * rep
        end
    end
    local r = math.random() * total
    for _, t in ipairs(Config.CUSTOMER_TYPES) do
        if not t.unlockLv or lv >= t.unlockLv then
            local w = t.weight + (t.cabWeight or 0) * cabN + (t.repWeight or 0) * rep
            if r < w then return t end
            r = r - w
        end
    end
    return Config.CUSTOMER_TYPES[1]
end

local function FreeSeat()
    for i = 1, Map.SEAT_CAP do
        if Map.seats[i] and State.SeatUnlocked(i) and not World.seatOcc[i] then return i end
    end
    return nil
end

local function ChooseBook(cust, intent)
    local ty = cust.type
    local bonus = 0.0
    -- 典藏展柜仅作孤本展览、不卖不借；读者从普通书架/展书台挑选
    local bestI, bestS, bestScore = nil, nil, -math.huge
    local cap = State.ShelfCapacity and State.ShelfCapacity() or State.SLOTS_PER_SHELF
    for i = 1, Map.SHELF_CAP do
        if Map.shelves[i] and State.ShelfUnlocked(i) then
            local shelf = State.data.shelves[i]
            for s = 1, cap do
                local key = shelf[s]
                if key ~= "" and not World.IsReserved(i, s) then
                    local title, quality = State.BookInfo(key)
                    local ok = title ~= nil and quality.id >= ty.minQ
                    if ok and intent == "buy" then
                        bonus = ((ty.id == "bookworm" or ty.id == "collector") and quality.id >= Config.Q_HARD)
                            and Config.COLLECTOR_BONUS or 0.0
                        ok = State.BookPrice(key) * (1 + bonus) <= ty.budget
                    elseif ok and intent == "borrow" then
                        ok = State.RentFee(key) <= ty.budget * 0.5
                    end
                    if ok then
                        local score = (ty.genres[title.genre] or 0) * 2 + math.random() * 2
                        local salonTh = Salon.ActiveTheme()
                        if salonTh and title.genre == salonTh.genreId then
                            score = score + 4.5
                        end
                        if ty.id == "bookworm" or ty.id == "collector" then score = score + quality.id * 2 end
                        if score > bestScore then bestI, bestS, bestScore = i, s, score end
                    end
                end
            end
        end
    end
    return bestI, bestS, false
end

local function SetBubble(cust, bubble, t)
    cust.bubble = bubble
    cust.bubbleT = t or 0
end

local function RemoveFrom(list, item)
    for i = #list, 1, -1 do
        if list[i] == item then
            table.remove(list, i)
            return true
        end
    end
    return false
end

local function RetargetQueue()
    if not Map.counter then return end
    local spots = Map.counter.queue
    for i, cust in ipairs(World.queue) do
        local spot = spots[math.min(i, #spots)]
        if cust.qc ~= spot[1] or cust.qr ~= spot[2] then
            cust.qc, cust.qr = spot[1], spot[2]
            cust.state = "toQueue"
            GoTo(cust, spot[1], spot[2])
        end
    end
end

local function Leave(cust, mood)
    if cust.state == "toDoor" then return end
    if RemoveFrom(World.queue, cust) then
        World.checkoutT = 0
        RetargetQueue()
    end
    RemoveFrom(World.orders, cust)
    if cust.seat then
        World.seatOcc[cust.seat] = nil
        cust.seat = nil
    end
    if cust.fromCabinet and cust.shelf and World.cabReserved[cust.shelf] == cust then
        World.cabReserved[cust.shelf] = nil
    elseif not cust.fromCabinet and cust.shelf and cust.slot and World.reserved[cust.shelf][cust.slot] == cust then
        World.reserved[cust.shelf][cust.slot] = nil
    end
    if cust.book then
        State.ReturnBook(cust.shelf, cust.slot, cust.book, cust.fromCabinet)
        cust.book = nil
    end
    if mood == "angry" then
        print(string.format("[World] 顾客#%d 生气离开（%s）", cust.uid, cust.state))
        SetBubble(cust, "angry", 0)
        SetSay(cust, Pick(ANGRY_SAYS), 2.2, "angry")
        State.AddRep(Config.REP_ANGRY)
        State.CountServed(false)
        World.AddFloat(cust.x, cust.y - 1.2, "口碑" .. Config.REP_ANGRY, "red")
        World.Emit("angry", cust.x, cust.y)
    elseif mood == "happy" then
        SetBubble(cust, "heart", 0)
        World.Emit("heart", cust.x, cust.y)
    end
    cust.state = "toDoor"
    local d = Map.Nearest(Map.door, cust.c, cust.r)
    if not d or not GoTo(cust, d[1], d[2]) then cust.gone = true end
end

local function Spawn()
    if not State.IsShopReady() or #World.customers >= MaxCustomers() then return end
    local cust = table.remove(pool) or NewActor()
    for k in pairs(cust) do cust[k] = nil end
    local base = NewActor()
    for k, v in pairs(base) do cust[k] = v end
    nextUid = nextUid + 1
    cust.uid = nextUid
    cust.type = PickType()
    cust.name = Config.CUSTOMER_NAMES and Pick(Config.CUSTOMER_NAMES) or nil
    cust.pal = {
        h = Pick(Config.HAIR_COLORS), s = Pick(Config.SKIN_COLORS),
        c = Pick(Config.SHIRT_COLORS), p = Pick(Config.PANTS_COLORS),
    }
    cust.pal.a = cust.pal.c
    local door = Pick(Map.door)
    PlaceAt(cust, door[1], door[2])
    cust.dir = "up"
    cust.bubble, cust.bubbleT = nil, 0
    cust.timer, cust.patience, cust.patienceMax = 0, 0, 1
    cust.fromCabinet = false
    cust.urged = false
    cust.salonChatT = 0
    cust.pendingReply = nil
    cust.pendingReplyT = 0

    local intent = WeightedKey(cust.type.intents)
    if Salon.IsActive() and intent ~= "read" and FreeSeat() and math.random() < 0.45 then
        intent = "read"
    end
    if intent == "read" and not FreeSeat() then
        intent = (cust.type.intents.borrow or 0) > 0 and math.random() < 0.4 and "borrow" or "buy"
    end
    local i, s, isCab = ChooseBook(cust, intent)
    if not i and intent == "buy" and (cust.type.intents.borrow or 0) > 0 then
        intent = "borrow"
        i, s, isCab = ChooseBook(cust, intent)
    end
    local shelfIdx, accList, faceR
    if i then
        cust.intent = intent
        cust.shelf, cust.slot, cust.fromCabinet = i, s, isCab
        if isCab then
            World.cabReserved[i] = cust
            local cab = Map.cabinets[i]
            accList, faceR = cab.access, cab.r
        else
            World.reserved[i][s] = cust
            accList, faceR = Map.shelves[i].access, Map.shelves[i].r
        end
        shelfIdx = i
        if intent == "read" then
            cust.seat = FreeSeat()
            World.seatOcc[cust.seat] = cust
        end
        if intent == "buy" then
            SetSay(cust, Pick(BUY_INTENT_SAYS), 3.0, "cust")
        elseif intent == "borrow" then
            local rng = Config.RENT_DAYS_RANGE or { 1, 3 }
            cust.rentDays = math.random(rng[1], rng[2])
            SetSay(cust, Pick(BORROW_INTENT_SAYS), 3.0, "cust")
        else
            SetSay(cust, "想坐下看会儿书", 3.0, "cust")
        end
    elseif intent == "read" and FreeSeat() then
        -- 没挑到合适书也愿意坐下点果汁小憩（保证茶饮休闲营收）
        cust.intent = "read"
        cust.seat = FreeSeat()
        World.seatOcc[cust.seat] = cust
        cust.state = "toSeat"
        SetSay(cust, "进来歇歇喝一杯", 3.0, "cust")
        local chair = Map.seats[cust.seat].chair
        if not GoTo(cust, chair[1], chair[2]) then
            Leave(cust)
        end
        World.customers[#World.customers + 1] = cust
        World.Emit("enter", door[1] + 0.5, door[2] + 0.5)
        Sfx("doorbell", 0.55)
        print(string.format("[World] 顾客#%d %s 意图=cafeSeat 座位=%s", cust.uid, cust.type.name, tostring(cust.seat)))
        return
    else
        cust.intent = "none"
        SetSay(cust, "随便逛逛看看书", 2.8, "cust")
        shelfIdx = nil
        local nSeen = 0
        for si = 1, Map.SHELF_CAP do
            if Map.shelves[si] and State.ShelfUnlocked(si) then
                nSeen = nSeen + 1
                if math.random(nSeen) == 1 then shelfIdx = si end
            end
        end
        if not shelfIdx or not Map.shelves[shelfIdx] then
            cust.state = "confused"
            cust.timer = Config.CONFUSED_TIME
            SetBubble(cust, "confused")
            SetSay(cust, Pick(CONFUSED_SAYS), 2.6, "warn")
            World.customers[#World.customers + 1] = cust
            return
        end
        accList, faceR = Map.shelves[shelfIdx].access, Map.shelves[shelfIdx].r
    end
    cust.state = "toShelf"
    cust.targetShelf = shelfIdx
    cust.targetFaceR = faceR
    local acc = Map.Nearest(accList, cust.c, cust.r)
    if not acc or not GoTo(cust, acc[1], acc[2]) then
        Leave(cust)
    end
    World.customers[#World.customers + 1] = cust
    World.Emit("enter", door[1] + 0.5, door[2] + 0.5)
    Sfx("doorbell", 0.55)
    print(string.format("[World] 顾客#%d %s 意图=%s 书架=%s", cust.uid, cust.type.name, cust.intent, tostring(i)))
end
World.Spawn = Spawn

local ADMIRE_SAYS = {
    "孤本镇馆，必打赏！",
    "这藏品太绝了，赏！",
    "难得一见的传世孤本！",
}

local function TryCabinetAdmireTip(cust)
    local stats = State.CabinetRareStats()
    if not stats or stats.total <= 0 then return false end
    local tid = cust and cust.type and cust.type.id
    local extra = (tid == "collector") and 0.20 or ((tid == "bookworm") and 0.08 or 0)
    local chance = math.min(0.85, (stats.tipChance or 0) + extra)
    if math.random() >= chance then return false end

    local amt = math.max(5, math.floor(stats.tipBase * (0.85 + math.random() * 0.40) + 0.5))
    local tx, ty = (Map.counter and Map.counter.c or 6) + 0.8, (Map.counter and Map.counter.r or 19) - 0.8
    for ci = 1, Map.CABINET_CAP do
        local cab = Map.cabinets and Map.cabinets[ci]
        if cab and State.CabinetFilledCount(ci) > 0 then
            tx, ty = cab.c + 0.9, cab.r - 0.7
            break
        end
    end
    World.AddTip(tx, ty, amt)
    World.AddFloat(cust.x, cust.y - 1.5, "孤本打赏 +¥" .. amt, "gold")
    SetSay(cust, Pick(ADMIRE_SAYS), 2.5, "cust")
    return true
end
World._TryCabinetAdmireTip = TryCabinetAdmireTip

local function UpdateCustomer(cust, dt)
    local speed = Config.CUSTOMER_SPEED
    if cust.bubble then cust.bubbleT = cust.bubbleT + dt end
    TickSay(cust, dt)
    local st = cust.state

    if st == "toShelf" then
        if StepMove(cust, dt, speed) then
            cust.state = "browse"
            cust.timer = RandRange(Config.BROWSE_TIME)
            cust.dir = ((cust.targetFaceR or cust.r) < cust.r) and "up" or "down"
            SetSay(cust, cust.intent == "none" and "有没有想找的书呢" or Pick(BROWSE_SAYS), 2.2, "cust")
        end
    elseif st == "browse" then
        cust.timer = cust.timer - dt
        if cust.timer <= 0 then
            if cust.intent == "none" then
                cust.state = "confused"
                cust.timer = Config.CONFUSED_TIME
                SetBubble(cust, "confused")
                SetSay(cust, Pick(CONFUSED_SAYS), 2.5, "warn")
                World.Emit("confused", cust.x, cust.y)
                return
            end
            if cust.fromCabinet then
                World.cabReserved[cust.shelf] = nil
                cust.book = State.TakeForCustomer(cust.shelf, 1, true)
            else
                World.reserved[cust.shelf][cust.slot] = nil
                cust.book = State.TakeForCustomer(cust.shelf, cust.slot, false)
            end
            if not cust.book then
                cust.intent = "none"
                cust.state = "confused"
                cust.timer = Config.CONFUSED_TIME
                SetBubble(cust, "confused")
                SetSay(cust, Pick(CONFUSED_SAYS), 2.5, "warn")
                return
            end
            if cust.intent == "read" then
                cust.state = "toSeat"
                SetSay(cust, "找个座位坐下读", 2.4, "cust")
                local chair = Map.seats[cust.seat].chair
                GoTo(cust, chair[1], chair[2])
            else
                if cust.intent == "borrow" and not cust.rentDays then
                    local rng = Config.RENT_DAYS_RANGE or { 1, 3 }
                    cust.rentDays = math.random(rng[1], rng[2])
                end
                SetBubble(cust, cust.intent == "buy" and "buy" or "rent")
                SetSay(cust, cust.intent == "buy" and Pick(QUEUE_BUY_SAYS) or Pick(QUEUE_RENT_SAYS), 3.0, "cust")
                World.queue[#World.queue + 1] = cust
                cust.qc, cust.qr = nil, nil
                cust.urged = false
                local pat = Config.QUEUE_PATIENCE * (1 + State.Bonuses().patience)
                cust.patience = pat
                cust.patienceMax = pat
                RetargetQueue()
            end
        end
    elseif st == "confused" then
        cust.timer = cust.timer - dt
        if cust.timer <= 0 then
            print(string.format("[World] 顾客#%d 没找到书离开", cust.uid))
            State.AddRep(Config.REP_NO_BOOK)
            State.CountServed(false)
            World.AddFloat(cust.x, cust.y - 1.2, "口碑" .. Config.REP_NO_BOOK, "red")
            Leave(cust)
        end
    elseif st == "toQueue" or st == "queue" then
        cust.patience = cust.patience - dt
        if cust.patience <= 0 then
            Leave(cust, "angry")
            return
        end
        if not cust.urged and cust.patience < cust.patienceMax * 0.45 then
            cust.urged = true
            SetSay(cust, Pick(URGE_QUEUE_SAYS), 3.0, "warn")
        end
        if st == "toQueue" and StepMove(cust, dt, speed) then
            cust.state = "queue"
            cust.dir = "up"
        end
    elseif st == "toSeat" then
        if StepMove(cust, dt, speed) then
            local seat = Map.seats[cust.seat]
            if not seat then
                Leave(cust)
                return
            end
            cust.state = "sit"
            cust.dir = seat.face
            cust.urged = false
            if Salon.IsActive() then
                Salon.RecordSeated()
            end
            local menu = State.DrinkMenu(menuBuf)
            if Map.bar and #menu > 0 then
                cust.drink = Pick(menu).id
                cust.drinkServed = false
                cust.drinkAssigned = false
                local pat = Config.DRINK_PATIENCE * (1 + State.Bonuses().patience)
                cust.patience = pat
                cust.patienceMax = pat
                SetBubble(cust, "drink")
                SetSay(cust, DRINK_ORDER_SAYS[cust.drink] or "来杯鲜榨饮品", 3.2, "cust")
                World.orders[#World.orders + 1] = cust
            else
                -- 未摆设咖啡吧台时直接安心看书，避免必买吧台造成差评
                cust.drink = nil
                cust.drinkServed = true
                cust.drinkAssigned = false
                local readScale = Salon.IsActive() and 1.35 or 1.0
                cust.timer = RandRange(Config.READ_TIME) * readScale
                cust.salonChatT = Salon.IsActive() and (1.1 + math.random() * 1.8) or 0
                SetBubble(cust, nil)
                SetSay(cust, Salon.IsActive() and Salon.PickSoloLine(Salon.ActiveTheme().genreId) or "安静看会儿书真好", 2.8, Salon.IsActive() and "salon" or "cust")
                if Salon.IsActive() then Salon.RecordChat() end
            end
        end
    elseif st == "sit" then
        if not cust.drinkServed then
            cust.patience = cust.patience - dt
            if cust.patience <= 0 then
                Leave(cust, "angry")
                return
            end
            if not cust.urged and cust.patience < cust.patienceMax * 0.45 then
                cust.urged = true
                SetSay(cust, "饮品怎么还没好呀", 3.0, "warn")
            end
        else
            if cust.pendingReply then
                cust.pendingReplyT = cust.pendingReplyT - dt
                if cust.pendingReplyT <= 0 then
                    SetSay(cust, cust.pendingReply, 3.2, "salon")
                    Salon.RecordChat()
                    cust.pendingReply = nil
                    cust.salonChatT = 3.2 + math.random() * 2.2
                end
            elseif Salon.IsActive() and (not cust.say or cust.sayT <= 0.1) then
                cust.salonChatT = (cust.salonChatT or 0) - dt
                if cust.salonChatT <= 0 then
                    local th = Salon.ActiveTheme()
                    local gid = th and th.genreId or 1
                    local partner = nil
                    for _, other in ipairs(World.customers) do
                        if other ~= cust and other.state == "sit" and other.drinkServed and not other.pendingReply
                            and math.abs(other.x - cust.x) <= 4.5 and math.abs(other.y - cust.y) <= 4.5 then
                            partner = other
                            break
                        end
                    end
                    if partner and math.random() < 0.55 then
                        local pair = Salon.PickPairDialogue(gid)
                        SetSay(cust, pair.a, 3.0, "salon")
                        partner.pendingReply = pair.b
                        partner.pendingReplyT = 1.65
                        cust.salonChatT = 4.6 + math.random() * 2.4
                        Salon.RecordChat()
                    else
                        SetSay(cust, Salon.PickSoloLine(gid), 3.1, "salon")
                        cust.salonChatT = 3.6 + math.random() * 2.4
                        Salon.RecordChat()
                    end
                end
            end
            cust.timer = cust.timer - dt
            if cust.timer <= 0 then
                local got = State.Earn(State.SeatFee(), "seat")
                local text = "+" .. got
                local bought = false
                if cust.book and math.random() < Config.READ_BUY_CHANCE
                    and State.BookPrice(cust.book) <= cust.type.budget then
                    local who = (cust.type and cust.type.name or "顾客") .. (cust.name and ("·" .. cust.name) or "")
                    local sid = (not cust.fromCabinet) and cust.shelf or nil
                    local sslot = (not cust.fromCabinet) and cust.slot or nil
                    local paid = State.SellBook(cust.book, 0, false, who, sid, sslot)
                    cust.book = nil
                    bought = true
                    text = "+" .. (got + paid)
                end
                World.AddFloat(cust.x, cust.y - 1.2, text, "gold")
                World.Emit("coin", cust.x, cust.y - 0.6, 3)
                Sfx("coin", 0.6)
                SetSay(cust, bought and "太棒了，这本买下！" or "环境真舒服，下次见", 2.2, "cust")
                TryCabinetAdmireTip(cust)
                State.AddRep(Config.REP_SERVED)
                State.CountServed(true)
                Leave(cust, "happy")
            end
        end
    elseif st == "toDoor" then
        if StepMove(cust, dt, speed) then cust.gone = true end
    end
end

local function CustomerLabel(cust)
    if not cust then return "顾客" end
    local tn = cust.type and cust.type.name or "顾客"
    return cust.name and (tn .. "·" .. cust.name) or tn
end

-- ---------------------------------------------------------------- 结账与调饮共用完成逻辑
local function CompleteCheckout(head, actor, isManual)
    local fx, fy = Map.counter.c + 1.5, Map.counter.r - 0.6
    local who = CustomerLabel(head)
    local sid = (not head.fromCabinet) and head.shelf or nil
    local sslot = (not head.fromCabinet) and head.slot or nil
    if head.intent == "buy" then
        local bonus = 0.0
        local _, quality = State.BookInfo(head.book)
        if (head.type.id == "bookworm" or head.type.id == "collector") and quality and quality.id >= Config.Q_HARD then
            bonus = Config.COLLECTOR_BONUS
        end
        local got, repd = State.SellBook(head.book, bonus, head.fromCabinet, who, sid, sslot)
        World.AddFloat(fx, fy, "+" .. got, "gold")
        if repd < 0 then
            World.AddFloat(fx, fy - 0.6, "口碑" .. repd, "red")
        elseif repd > 0 then
            World.AddFloat(fx, fy - 0.6, "口碑+" .. repd, "green")
        end
        if quality and quality.id >= Config.Q_SIGNED then
            World.AddTip(Map.counter.c + 0.8, Map.counter.r - 0.9, math.max(2, math.floor(got * Config.TIP_RATE + 0.5)))
            if head.type.id == "collector" then
                World.Emit("collector_buy", head.x, head.y, quality.id)
            end
        end
        SetSay(head, Pick(THANKS_BUY_SAYS), 2.4, "cust")
    else
        local got, dur = State.RentBook(head.book, head.rentDays, who, sid, sslot)
        World.AddFloat(fx, fy, "+" .. got, "blue")
        SetSay(head, (dur or 1) .. "天后归还，谢谢", 2.4, "cust")
    end
    SetSay(actor, "谢谢光临，欢迎再来！", 2.4, isManual and "player" or "staff")
    World.Emit("coin", fx, fy, head.intent == "buy" and 6 or 3)
    Sfx("coin", 0.75)
    head.book = nil
    TryCabinetAdmireTip(head)
    local boughtMerch = Outing.TryCustomerBuyMerch(head)
    if boughtMerch then
        World.AddFloat(fx, fy - 0.9, "+" .. boughtMerch.price .. " " .. boughtMerch.name, "gold")
        Sfx("coin", 0.7)
    end
    State.AddRep(Config.REP_SERVED)
    State.CountServed(true)
    Leave(head, "happy")
end

-- ---------------------------------------------------------------- 收银员（招聘且在岗时自动）
local function UpdateCashier(dt)
    local cs = World.cashier
    if not Map.counter or not State.CashierOnDuty() then
        if cs.active then
            cs.active = false
            cs.say = nil
            PlaceAt(cs, -2, -2)
            if World.player.state ~= "cashiering" then World.checkoutT = 0 end
        end
        return
    end
    local home = Map.counter.staff
    if not home then return end
    if not cs.active then
        PlaceAt(cs, home[1], home[2])
        cs.dir = "down"
        cs.idleT = 0
        cs.active = true
        SetSay(cs, "收银员已就位", 2.0, "staff")
    end
    local head = World.queue[1]
    local spot = Map.counter.queue[1]
    local hasCustomer = head and head.state == "queue" and head.c == spot[1] and head.r == spot[2]

    if cs.moving then
        StepMove(cs, dt, 2.0)
        if not cs.moving then cs.dir = "down" end
    end

    if not hasCustomer then
        World.checkoutT = 0
        if not cs.moving then
            cs.idleT = cs.idleT + dt
            if cs.idleT >= 2.2 then
                cs.idleT = 0
                local altC = Map.IsWalkable(home[1] + 1, home[2]) and (home[1] + 1) or home[1]
                local tc = (cs.c == home[1]) and altC or home[1]
                if tc ~= cs.c then GoTo(cs, tc, home[2]) end
            end
        end
        return
    end

    if cs.c ~= home[1] or cs.r ~= home[2] then
        if not cs.moving then GoTo(cs, home[1], home[2]) end
        return
    end
    cs.dir = "down"
    cs.idleT = 0
    if World.cashierGreetUid ~= head.uid then
        World.cashierGreetUid = head.uid
        SetSay(cs, head.intent == "buy" and "收银中，请稍候" or "登记借阅中…", 2.0, "staff")
    end
    World.checkoutNeed = State.CashierTime()
    World.checkoutT = World.checkoutT + dt
    if World.checkoutT < World.checkoutNeed then return end
    World.checkoutT = 0
    CompleteCheckout(head, cs, false)
end

-- ---------------------------------------------------------------- 调饮师（招聘且在岗时自动榨汁 + 端去座位）
local function FindOrderFor(drinkId)
    for _, cust in ipairs(World.customers) do
        if cust.state == "sit" and not cust.drinkServed and not cust.drinkAssigned
            and (drinkId == nil or cust.drink == drinkId) then
            return cust
        end
    end
    return nil
end

local function CompleteDelivery(cust, actor, isManual)
    local got = State.Earn(State.DrinkPrice(actor.carry), "drink")
    State.data.stats.drinks = State.data.stats.drinks + 1
    World.AddFloat(cust.x, cust.y - 1.2, "+" .. got, "gold")
    World.Emit("deliver", cust.x, cust.y, actor.carry)
    World.Emit("coin", cust.x, cust.y - 0.6, 3)
    Sfx("coin", 0.7)
    cust.drinkServed = true
    local readScale = Salon.IsActive() and 1.35 or 1.0
    cust.timer = RandRange(Config.READ_TIME) * readScale
    cust.salonChatT = Salon.IsActive() and (1.1 + math.random() * 1.8) or 0
    SetBubble(cust, nil)
    SetSay(cust, Pick(DRINK_HAPPY_SAYS), 2.4, "cust")
    SetSay(actor, "您的饮品，请慢用！", 2.4, isManual and "player" or "staff")
    actor.carry, actor.carryFor, actor.carryUid = nil, nil, 0
end

local function UpdateBarista(dt)
    local b = World.barista
    if not Map.bar or not State.BaristaOnDuty() then
        if b.active then
            local cust = b.carryFor
            if cust and cust.uid == b.carryUid and cust.state == "sit" and not cust.drinkServed then
                cust.drinkAssigned = false
                World.orders[#World.orders + 1] = cust
            end
            b.carry, b.carryFor, b.carryUid = nil, nil, 0
            b.state = "atBar"
            b.say = nil
            b.active = false
            PlaceAt(b, -2, -2)
            if World.player.state ~= "brewing" then
                World.brewT = 0
                World.brewDrink = nil
            end
        end
        return
    end
    local home = Map.bar.staff
    if not home then return end
    if not b.active then
        PlaceAt(b, home[1], home[2])
        b.dir = "down"
        b.state = "atBar"
        b.carry = nil
        b.carryFor = nil
        b.carryUid = 0
        b.idleT = 0
        b.active = true
        SetSay(b, "调饮师已就位", 2.0, "staff")
    end

    if b.state == "delivering" then
        if b.moving then StepMove(b, dt, Config.BARISTA_SPEED) end
        local cust = b.carryFor
        local valid = cust and cust.uid == b.carryUid and cust.state == "sit" and not cust.drinkServed
        if not valid then
            local other = FindOrderFor(b.carry)
            if other then
                RemoveFrom(World.orders, other)
                other.drinkAssigned = true
                b.carryFor, b.carryUid = other, other.uid
                cust = other
                local acc = Map.Nearest(Map.seats[cust.seat].adj, b.c, b.r)
                if acc then GoTo(b, acc[1], acc[2]) end
            else
                b.carry, b.carryFor, b.carryUid = nil, nil, 0
                b.state = "returning"
                GoTo(b, home[1], home[2])
                return
            end
        end
        local chair = Map.seats[cust.seat].chair
        if not b.moving or (Cheb(b.c, b.r, chair[1], chair[2]) <= 1 and Cheb(math.floor(b.x), math.floor(b.y), chair[1], chair[2]) <= 1) then
            if Cheb(math.floor(b.x), math.floor(b.y), chair[1], chair[2]) <= 1 then
                CompleteDelivery(cust, b, false)
                b.state = "returning"
                GoTo(b, home[1], home[2])
            elseif not b.moving then
                local acc = Map.Nearest(Map.seats[cust.seat].adj, b.c, b.r)
                if acc then GoTo(b, acc[1], acc[2]) end
            end
        end
        return
    end

    if b.state == "returning" then
        if StepMove(b, dt, Config.BARISTA_SPEED) then
            b.state = "atBar"
            b.dir = "down"
            b.idleT = 0
        end
        return
    end

    -- atBar
    if b.moving then StepMove(b, dt, 2.0) end
    local order = World.orders[1]
    if not order then
        World.brewT = 0
        World.brewDrink = nil
        if not b.moving then
            b.idleT = b.idleT + dt
            if b.idleT >= 2.2 then
                b.idleT = 0
                local altC = Map.IsWalkable(home[1] - 1, home[2]) and (home[1] - 1) or home[1]
                local tc = (b.c == home[1]) and altC or home[1]
                if tc ~= b.c then GoTo(b, tc, home[2]) end
            end
        end
        return
    end

    if b.c ~= home[1] or b.r ~= home[2] then
        if not b.moving then GoTo(b, home[1], home[2]) end
        return
    end
    b.dir = "down"
    b.idleT = 0
    local drink = Config.DRINKS[order.drink]
    if World.brewDrink ~= order.drink and World.brewT == 0 then
        Sfx("juicer", 0.6)
        SetSay(b, DRINK_BREW_SAYS[order.drink] or "鲜榨调饮中…", 2.2, "staff")
    end
    World.brewDrink = order.drink
    World.lastBrewDrink = order.drink
    World.brewNeed = drink.brew * State.BaristaMult()
    World.brewT = World.brewT + dt
    if World.brewT >= World.brewNeed then
        World.brewT = 0
        table.remove(World.orders, 1)
        order.drinkAssigned = true
        b.carry = order.drink
        b.carryFor = order
        b.carryUid = order.uid
        World.brewDrink = nil
        World.dingT = 0
        World.Emit("ding", Map.bar.c + 1.45, Map.bar.r - 0.7, order.drink)
        Sfx("ding", 0.8)
        SetSay(b, "饮品好啦，马上送去", 2.2, "staff")
        b.state = "delivering"
        local acc = Map.Nearest(Map.seats[order.seat].adj, b.c, b.r)
        if acc then GoTo(b, acc[1], acc[2]) end
    end
end

-- ---------------------------------------------------------------- 店长（自动补货 + 亲手收银/榨汁 + 巡店）
World.viewingShelfId = nil
local function FindRestockShelf(pc, pr)
    if State.InvTotal() <= 0 then return nil, nil end
    local best, bestAcc, bestD = nil, nil, math.huge
    for i = 1, Map.SHELF_CAP do
        if i ~= World.viewingShelfId and Map.shelves[i] and State.ShelfUnlocked(i) and State.ShelfMode(i) ~= "manual" and State.ShelfEmptyCount(i) > 0 then
            local acc = Map.Nearest(Map.shelves[i].access, pc, pr)
            if acc then
                local d = math.abs(acc[1] - pc) + math.abs(acc[2] - pr)
                if d < bestD then best, bestAcc, bestD = i, acc, d end
            end
        end
    end
    return best, bestAcc
end

local function UpdateManager(dt)
    local p = World.player
    local speed = Config.PLAYER_SPEED * State.StaminaSpeed()

    if p.state == "toCashier" then
        if not Map.counter or State.CashierOnDuty() or #World.queue == 0 then
            p.state = "idle"
            p.idleT = 0
            return
        end
        if StepMove(p, dt, speed) then
            p.state = "cashiering"
            p.dir = "down"
        end
        return
    elseif p.state == "cashiering" then
        if not Map.counter or State.CashierOnDuty() then
            World.checkoutT = 0
            p.state = "idle"
            p.idleT = 0
            return
        end
        local head = World.queue[1]
        if not head then
            World.checkoutT = 0
            p.state = "idle"
            p.idleT = 0
            return
        end
        local spot = Map.counter.queue[1]
        if head.state ~= "queue" or head.c ~= spot[1] or head.r ~= spot[2] then
            World.checkoutT = 0
            return
        end
        p.dir = "down"
        if World.cashierGreetUid ~= head.uid then
            World.cashierGreetUid = head.uid
            SetSay(p, head.intent == "buy" and "收银中，请稍候" or "登记借阅中…", 2.0, "player")
        end
        World.checkoutNeed = math.max(0.7, 1.35 / State.StaminaSpeed())
        World.checkoutT = World.checkoutT + dt
        if World.checkoutT >= World.checkoutNeed then
            World.checkoutT = 0
            CompleteCheckout(head, p, true)
            if #World.queue == 0 then
                p.state = "idle"
                p.idleT = 0
            end
        end
        return
    elseif p.state == "toBar" then
        if not Map.bar or State.BaristaOnDuty() or #World.orders == 0 then
            p.state = "idle"
            p.idleT = 0
            return
        end
        if StepMove(p, dt, speed) then
            p.state = "brewing"
            p.dir = "down"
        end
        return
    elseif p.state == "brewing" then
        if not Map.bar or State.BaristaOnDuty() then
            World.brewT = 0
            World.brewDrink = nil
            p.state = "idle"
            p.idleT = 0
            return
        end
        local order = World.orders[1]
        if not order then
            World.brewT = 0
            World.brewDrink = nil
            p.state = "idle"
            p.idleT = 0
            return
        end
        p.dir = "down"
        local drink = Config.DRINKS[order.drink]
        if World.brewDrink ~= order.drink and World.brewT == 0 then
            Sfx("juicer", 0.6)
            SetSay(p, DRINK_BREW_SAYS[order.drink] or "亲手榨汁中…", 2.2, "player")
        end
        World.brewDrink = order.drink
        World.lastBrewDrink = order.drink
        World.brewNeed = math.max(0.75, drink.brew * State.BaristaMult() / State.StaminaSpeed())
        World.brewT = World.brewT + dt
        if World.brewT >= World.brewNeed then
            World.brewT = 0
            table.remove(World.orders, 1)
            order.drinkAssigned = true
            p.carry = order.drink
            p.carryFor = order
            p.carryUid = order.uid
            World.brewDrink = nil
            World.dingT = 0
            World.Emit("ding", Map.bar.c + 1.45, Map.bar.r - 0.7, order.drink)
            Sfx("ding", 0.8)
            SetSay(p, "饮品好啦，给您送去", 2.2, "player")
            p.state = "delivering"
            local acc = Map.Nearest(Map.seats[order.seat].adj, p.c, p.r)
            if acc then GoTo(p, acc[1], acc[2]) end
        end
        return
    elseif p.state == "delivering" then
        if p.moving then StepMove(p, dt, speed) end
        local cust = p.carryFor
        local valid = cust and cust.uid == p.carryUid and cust.state == "sit" and not cust.drinkServed
        if not valid then
            local other = FindOrderFor(p.carry)
            if other then
                RemoveFrom(World.orders, other)
                other.drinkAssigned = true
                p.carryFor, p.carryUid = other, other.uid
                cust = other
                local acc = Map.Nearest(Map.seats[cust.seat].adj, p.c, p.r)
                if acc then GoTo(p, acc[1], acc[2]) end
            else
                p.carry, p.carryFor, p.carryUid = nil, nil, 0
                p.state = "idle"
                p.idleT = 0
                return
            end
        end
        local chair = Map.seats[cust.seat].chair
        if not p.moving or (Cheb(p.c, p.r, chair[1], chair[2]) <= 1 and Cheb(math.floor(p.x), math.floor(p.y), chair[1], chair[2]) <= 1) then
            if Cheb(math.floor(p.x), math.floor(p.y), chair[1], chair[2]) <= 1 then
                CompleteDelivery(cust, p, true)
                if #World.orders > 0 and not State.BaristaOnDuty() and Map.bar and Map.bar.staff then
                    local bs = Map.bar.staff
                    p.state = "toBar"
                    GoTo(p, bs[1], bs[2])
                else
                    p.state = "idle"
                    p.idleT = 0
                end
            elseif not p.moving then
                local acc = Map.Nearest(Map.seats[cust.seat].adj, p.c, p.r)
                if acc then GoTo(p, acc[1], acc[2]) end
            end
        end
        return
    end

    if p.state == "toStock" then
        if StepMove(p, dt, speed) then
            local i = p.targetShelf
            p.dir = (Map.shelves[i] and Map.shelves[i].r < p.r) and "up" or "down"
            local placed = i and State.FillShelf(i, State.StaminaCarry(), false) or 0
            if placed > 0 then
                local s = Map.shelves[i]
                World.Emit("stock", s.c + 1, s.r, placed)
                World.AddFloat(s.c + 1, s.r - 0.5, "+" .. placed .. "本", "blue")
                Sfx("stock", 0.65)
                SetSay(p, "书架补好啦", 1.8, "player")
            end
            p.carryBooks = 0
            p.targetShelf = nil
            p.state = "idle"
            p.idleT = 0
        end
        return
    end

    local nextShelf, nextAcc = FindRestockShelf(p.c, p.r)
    if nextShelf and nextAcc then
        p.state = "toStock"
        p.targetShelf = nextShelf
        p.carryBooks = math.min(State.StaminaCarry(), math.min(State.ShelfEmptyCount(nextShelf), State.InvTotal()))
        SetSay(p, "去给书架补些书", 2.0, "player")
        if not GoTo(p, nextAcc[1], nextAcc[2]) then
            p.state = "idle"
            p.carryBooks = 0
        end
        return
    end

    if p.state == "patrol" then
        if StepMove(p, dt, speed * 0.72) then
            p.state = "idle"
            p.dir = "down"
            p.idleT = 0
        end
        return
    end

    p.idleT = p.idleT + dt
    if p.idleT >= 1.8 then
        p.idleT = 0
        local pts = (Map.PatrolPoints and Map.PatrolPoints()) or PATROL_FALLBACK
        if #pts > 0 then
            p.patrolIdx = (p.patrolIdx % #pts) + 1
            local pt = pts[p.patrolIdx]
            if pt[1] ~= p.c or pt[2] ~= p.r then
                if GoTo(p, pt[1], pt[2]) then p.state = "patrol" end
            else
                p.patrolIdx = (p.patrolIdx % #pts) + 1
                pt = pts[p.patrolIdx]
                if GoTo(p, pt[1], pt[2]) then p.state = "patrol" end
            end
        end
    end
end

-- ---------------------------------------------------------------- 提示 / 小费超时
local function ComputeHint()
    local ht = World.hintTarget
    ht.kind, ht.idx = nil, 0
    if World.buildMode or World.phase == "setup" then
        World.hint = "setup"
        return
    elseif World.phase == "closing" then
        World.hint = "closing"
        return
    elseif World.phase == "night" then
        World.hint = "night"
        return
    end
    if World.HasCounterWork() then
        World.hint = "serve"
        ht.kind, ht.idx = "counter", 1
        return
    end
    if World.HasBarWork() then
        World.hint = "serve"
        ht.kind, ht.idx = "bar", 1
        return
    end
    if State.BooksOnShelves() == 0 and State.InvTotal() == 0 then
        World.hint = "empty"
        return
    end
    if State.HasDeliverableOrder() then
        World.hint = "order"
        return
    end
    World.hint = (State.CashierOnDuty() and (State.BaristaOnDuty() or not Map.bar)) and "auto" or "manual"
end

-- ---------------------------------------------------------------- 营业日（非阻塞 4 秒夜渡）
local function CloseStore()
    local d = State.data
    local prevRev = (d.dayHistory and d.dayHistory[1]) and d.dayHistory[1].rev or nil
    ClearTransientCustomers()

    local salonRes = Salon.SettleDay()
    local rev = State.TodayRevenue()
    State.RecordDayRevenue(rev)
    local td = d.today
    local spent = td.spent or 0
    local net = rev - spent
    local booksInStore = State.BooksInStore()
    local booksOut = #(d.rentals or {})
    local pct = (prevRev and prevRev > 0) and math.floor((rev - prevRev) / prevRev * 100 + 0.5) or nil
    World.lastReport = {
        day = d.day,
        rev = rev,
        pct = pct,
        sell = td.sell or 0,
        rent = td.rent or 0,
        drink = td.drink or 0,
        seat = td.seat or 0,
        order = td.order or 0,
        tip = td.tip or 0,
        spent = spent,
        net = net,
        soldCount = td.soldCount or 0,
        rentedCount = td.rentedCount or 0,
        booksInStore = booksInStore,
        booksOut = booksOut,
        rep = td.rep or 0,
        served = td.served or 0,
        lost = td.lost or 0,
        salon = salonRes,
    }
    World.phase = "night"
    World.nightT = 0
    print(string.format("[World] 第%d天打烊 营收¥%d 支出¥%d 盈亏%+d 售%d借%d余%d",
        d.day, rev, spent, net, World.lastReport.soldCount, World.lastReport.rentedCount, booksInStore))
    if World.cb.onDayEnd then World.cb.onDayEnd(World.lastReport) end
end

function World.StartNextDay()
    local returned = State.StartNextDay()
    Outing.OnNewDay(State.data.day)
    Salon.OnNewDay(State.data.day)
    World.Reset()
    local evToday = Outing.TodayEvent(State.data.day)
    local cheapest = Config.BOXES[1].cost
    if State.BooksOnShelves() + State.InvTotal() + #State.data.rentals == 0 and State.data.coins < cheapest then
        for _ = 1, 3 do
            State.InvAdd(State.MakeKey(math.random(1, #Config.TITLES), math.random(1, 2)), 1)
        end
        Toast("老顾客送来3本旧书")
    elseif evToday then
        Toast("今日外出盛事：" .. evToday.name .. "！")
    elseif Salon.IsSalonDay(State.data.day) then
        Toast("今日可办主题读书沙龙，点左下角选择")
    elseif returned > 0 then
        Toast("借出的书归还了 " .. returned .. " 本")
    end
end

function World.Clock()
    local d = State.data
    local frac = math.min(1, d.dayTime / Config.DAY_LENGTH)
    local mins = math.floor((Config.CLOSE_HOUR - Config.OPEN_HOUR) * 60 * frac / 10) * 10
    return Config.OPEN_HOUR + mins // 60, mins % 60
end

local function UpdatePedestrians(dt)
    if World.phase == "open" then
        pedSpawnT = pedSpawnT - dt
        if pedSpawnT <= 0 then
            pedSpawnT = 4.0 + math.random() * 4.0
            for i = 1, MAX_PEDS do
                local ped = World.pedestrians[i]
                if not ped.active then
                    ped.active = true
                    local fromLeft = math.random() < 0.5
                    ped.x = fromLeft and -0.5 or (Map.COLS + 0.5)
                    ped.y = 25.8 + math.random() * 1.1
                    ped.vx = (fromLeft and 1 or -1) * (1.8 + math.random() * 0.7)
                    ped.dir = fromLeft and "right" or "left"
                    ped.anim = 0
                    ped.turnIn = (math.random() < 0.30) and (#World.customers < MaxCustomers())
                    ped.turned = false
                    ped.targetDoorX = 8.4 + math.random() * 1.2
                    ped.pal.h = Pick(Config.HAIR_COLORS)
                    ped.pal.s = Pick(Config.SKIN_COLORS)
                    ped.pal.c = Pick(Config.SHIRT_COLORS)
                    ped.pal.p = Pick(Config.PANTS_COLORS)
                    ped.pal.a = ped.pal.c
                    ped.pal._ready = nil
                    break
                end
            end
        end
    end
    for i = 1, MAX_PEDS do
        local ped = World.pedestrians[i]
        if ped.active then
            ped.anim = ped.anim + dt * 5
            if not ped.turned then
                ped.x = ped.x + ped.vx * dt
                if ped.turnIn and math.abs(ped.x - ped.targetDoorX) < 0.25 and World.phase == "open" then
                    ped.turned = true
                    ped.dir = "up"
                elseif ped.x < -1.2 or ped.x > Map.COLS + 1.2 then
                    ped.active = false
                end
            else
                ped.y = ped.y - 2.2 * dt
                if ped.y <= 24.4 then
                    ped.active = false
                    if World.phase == "open" then Spawn() end
                end
            end
        end
    end
end

-- ---------------------------------------------------------------- 主循环
function World.Update(dt)
    if World.paused then return end
    World.time = World.time + dt
    local d = State.data
    if World.buildMode then
        World.tapMark.t = World.tapMark.t + dt
        ComputeHint()
        return
    end
    UpdatePedestrians(dt)

    if World.phase == "setup" then
        UpdateManager(dt)
        World.tapMark.t = World.tapMark.t + dt
        ComputeHint()
        return
    elseif World.phase == "open" then
        d.dayTime = d.dayTime + dt
        if d.day >= 2 and d.dayTime >= 65 and not d.eventDayTriggered then
            if Events.TryRollIntraday() then
                Toast("店里发生突发事件")
            end
        end
        if d.dayTime >= Config.DAY_LENGTH then
            d.dayTime = Config.DAY_LENGTH
            World.phase = "closing"
            World.closeT = 0
            Toast("打烊啦，送走最后的客人")
        end
        World.spawnT = World.spawnT - dt
        if World.spawnT <= 0 then
            Spawn()
            World.spawnT = SpawnInterval() * (0.7 + math.random() * 0.6)
        end
    elseif World.phase == "closing" then
        World.closeT = World.closeT + dt
        if #World.customers == 0 or World.closeT >= Config.CLOSE_GRACE then
            CloseStore()
            return
        end
    elseif World.phase == "night" then
        World.nightT = World.nightT + dt
        UpdateManager(dt)
        ComputeHint()
        return
    end

    TickSay(World.player, dt)
    TickSay(World.cashier, dt)
    TickSay(World.barista, dt)

    UpdateManager(dt)
    UpdateCashier(dt)
    UpdateBarista(dt)

    for _, cust in ipairs(World.customers) do UpdateCustomer(cust, dt) end
    for i = #World.customers, 1, -1 do
        local cust = World.customers[i]
        if cust.gone then
            table.remove(World.customers, i)
            pool[#pool + 1] = cust
        end
    end

    for idx, tp in ipairs(World.tips) do
        if tp.active then
            tp.t = tp.t + dt
            if tp.t >= Config.TIP_TIMEOUT then
                World.ClaimTip(idx, true)
            end
        end
    end

    for _, f in ipairs(World.floats) do
        if f.active then
            f.t = f.t + dt
            f.y = f.y - dt * 0.9
            if f.t > 1.3 then f.active = false end
        end
    end
    World.tapMark.t = World.tapMark.t + dt
    World.dingT = World.dingT + dt
    ComputeHint()
end

return World
