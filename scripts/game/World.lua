-- ============================================================================
-- World.lua  店内实时模拟：店主移动、顾客 AI、收银、吧台、营业日、飘字
--
-- 顾客状态机：
--   toShelf → browse ─┬─(买/借) → toQueue → queue → (结账) → toDoor
--                     ├─(看书)  → toSeat  → sit(点饮品 → 送达 → 阅读) → toDoor
--                     └─(没书)  → confused → toDoor（口碑 -1）
--   排队/等饮品超时 → 生气离开（口碑 -2，书放回）
-- 店主：点地面寻路；站在收银位自动结账；站在吧台位自动冲泡；端着饮品靠近顾客自动送达
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Map = require("game/Map")

local World = {}

World.player = nil
World.customers = {}
World.queue = {}
World.orders = {}
World.seatOcc = {}
World.reserved = {}
World.floats = {}
World.phase = "open"         -- open / closing / closed
World.paused = false
World.time = 0
World.spawnT = 2
World.closeT = 0
World.checkoutT = 0
World.checkoutNeed = 1
World.brewT = 0
World.brewNeed = 1
World.brewDrink = nil         -- 正在榨的果汁 id（果汁机动画用）
World.dingT = 99              -- 距上次出杯的时间
World.tapMark = { c = 0, r = 0, t = 99 }
World.hint = "move"
World.hintTarget = { kind = nil, idx = 0 }
World.cb = {}                -- onOpenShelf(i) / onDayEnd() / onToast(msg)

local pool = {}
local nextUid = 0
local menuBuf = {}

-- 提示文案（固定字符串，避免每帧拼接）
World.HINTS = {
    move    = "点击地面移动",
    deliver = "把果汁送给顾客",
    queue   = "收银台有人排队",
    brew    = "去果汁机榨汁",
    stock   = "点书架上架新书",
    empty   = "书卖光了 去开盲盒",
    closing = "打烊中…",
}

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
    -- 固定顺序遍历，保证可复现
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

-- ---------------------------------------------------------------- 飘字池
local FLOAT_POOL = 24
for i = 1, FLOAT_POOL do
    World.floats[i] = { active = false, x = 0, y = 0, t = 0, text = "", color = "gold" }
end

-- ---------------------------------------------------------------- 特效事件（SceneView 每帧取走）
-- kind: enter / coin / heart / angry / ding / deliver / stock / confused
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

-- 取下一条事件（没有则返回 nil）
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

-- ---------------------------------------------------------------- 角色移动
local function NewActor()
    return {
        x = 0, y = 0, c = 0, r = 0, dir = "down",
        path = nil, pi = 1, moving = false, anim = 0,
    }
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

-- 返回 true 表示已到达终点（或本来就没在走）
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
    World.player.carry = nil        -- 端着的饮品 id
    World.player.carryFor = nil     -- 送给哪位顾客
    World.player.carryUid = 0
    World.player.onArrive = nil     -- 到达后的动作 { kind, idx }
    World.Reset()
end

-- 清空店内（读档 / 新档 / 新的一天）
function World.Reset()
    for i = #World.customers, 1, -1 do
        pool[#pool + 1] = World.customers[i]
        World.customers[i] = nil
    end
    for i = #World.queue, 1, -1 do World.queue[i] = nil end
    for i = #World.orders, 1, -1 do World.orders[i] = nil end
    for i = 1, #Map.seats do World.seatOcc[i] = nil end
    for i = 1, #Map.shelves do World.reserved[i] = {} end
    for _, f in ipairs(World.floats) do f.active = false end
    local p = World.player
    PlaceAt(p, 4, 9)
    p.dir = "down"
    p.carry, p.carryFor, p.onArrive = nil, nil, nil
    World.phase = "open"
    World.spawnT = 2
    World.closeT = 0
    World.checkoutT = 0
    World.brewT = 0
    World.brewDrink = nil
    World.dingT = 99
    World.paused = false
end

function World.IsReserved(i, s)
    return World.reserved[i] and World.reserved[i][s] ~= nil
end

-- 顾客手里未结账的书（存档时视为回库）
function World.InFlightBooks()
    local list = {}
    for _, c in ipairs(World.customers) do
        if c.book then list[#list + 1] = c.book end
    end
    return list
end

-- ---------------------------------------------------------------- 店主点击
function World.Tap(c, r)
    if World.paused or World.phase == "closed" then return end
    local p = World.player
    local kind, ref = Map.Kind(c, r)
    if not kind then return end
    World.tapMark.c, World.tapMark.r, World.tapMark.t = c, r, 0
    p.onArrive = nil
    local pc, pr = CurrentTile(p)

    if kind == "shelf" then
        if not State.ShelfUnlocked(ref) then
            Toast("升级「书架」解锁")
            return
        end
        local acc = Map.Nearest(Map.shelves[ref].access, pc, pr)
        if acc and GoTo(p, acc[1], acc[2]) then
            p.onArrive = { kind = "shelf", idx = ref }
            if not p.moving then World.Arrive() end
        end
    elseif kind == "counter" then
        GoTo(p, Map.counter.staff[1], Map.counter.staff[2])
    elseif kind == "bar" then
        GoTo(p, Map.bar.staff[1], Map.bar.staff[2])
    elseif kind == "chair" or kind == "table" then
        local seat = Map.seats[ref]
        if kind == "table" then
            -- 点桌子：优先去有人等饮品的那把椅子
            for i, s in ipairs(Map.seats) do
                if s.table[1] == c and s.table[2] == r and World.seatOcc[i] then seat = s break end
            end
        end
        local acc = Map.Nearest(seat.adj, pc, pr)
        if acc then GoTo(p, acc[1], acc[2]) end
    elseif kind == "floor" or kind == "door" then
        GoTo(p, c, r)
    end
end

function World.Arrive()
    local p = World.player
    local act = p.onArrive
    p.onArrive = nil
    if not act then return end
    if act.kind == "shelf" then
        p.dir = (Map.shelves[act.idx].r < p.r) and "up" or "down"
        if World.cb.onOpenShelf then World.cb.onOpenShelf(act.idx) end
    end
end

-- 让店主走向最近的、有空位的书架并打开（书库「去上架」）
function World.GoStock()
    local p = World.player
    local best, bestD = nil, math.huge
    for i = 1, State.ShelvesUnlocked() do
        if State.ShelfEmptyCount(i) > 0 then
            local acc = Map.Nearest(Map.shelves[i].access, p.c, p.r)
            if acc then
                local d = math.abs(acc[1] - p.c) + math.abs(acc[2] - p.r)
                if d < bestD then best, bestD = i, d end
            end
        end
    end
    if not best then
        Toast("书架都满了")
        return false
    end
    local s = Map.shelves[best]
    World.Tap(s.c, s.r)
    return true
end

-- ---------------------------------------------------------------- 顾客
local function SpawnInterval()
    local rep = State.data.rep
    local base = Config.SPAWN_BASE * (1 - rep / 100 * Config.SPAWN_REP_CUT)
    local mult = (1 + Config.SIGN_FACTOR * State.Level("sign")) * (1 + State.Bonuses().spawn)
    return base / mult
end

local function MaxCustomers()
    return math.min(Config.MAX_CUSTOMERS, 3 + State.ShelvesUnlocked() + State.SeatsUnlocked())
end

local function PickType()
    local total = 0
    local rep = State.data.rep
    for _, t in ipairs(Config.CUSTOMER_TYPES) do
        total = total + t.weight + (t.repWeight or 0) * rep
    end
    local r = math.random() * total
    for _, t in ipairs(Config.CUSTOMER_TYPES) do
        local w = t.weight + (t.repWeight or 0) * rep
        if r < w then return t end
        r = r - w
    end
    return Config.CUSTOMER_TYPES[1]
end

local function FreeSeat()
    for i = 1, State.SeatsUnlocked() do
        if not World.seatOcc[i] then return i end
    end
    return nil
end

-- 按顾客口味挑一本可用的书；返回 shelf, slot
local function ChooseBook(cust, intent)
    local ty = cust.type
    local bonus = 0
    local bestI, bestS, bestScore = nil, nil, -math.huge
    for i = 1, State.ShelvesUnlocked() do
        local shelf = State.data.shelves[i]
        for s = 1, State.SLOTS_PER_SHELF do
            local key = shelf[s]
            if key ~= "" and not World.IsReserved(i, s) then
                local title, quality = State.BookInfo(key)
                local ok = title ~= nil and quality.id >= ty.minQ
                if ok and intent == "buy" then
                    bonus = (ty.id == "collector" and quality.id >= Config.Q_HARD) and Config.COLLECTOR_BONUS or 0
                    ok = State.BookPrice(key) * (1 + bonus) <= ty.budget
                elseif ok and intent == "borrow" then
                    ok = State.RentFee(key) <= ty.budget * 0.5
                end
                if ok then
                    local score = (ty.genres[title.genre] or 0) * 2 + math.random() * 2
                    if ty.id == "collector" then score = score + quality.id * 2 end
                    if score > bestScore then bestI, bestS, bestScore = i, s, score end
                end
            end
        end
    end
    return bestI, bestS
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

-- 顾客离店（angry=true 时放回书、扣口碑）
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
    if cust.shelf and cust.slot and World.reserved[cust.shelf][cust.slot] == cust then
        World.reserved[cust.shelf][cust.slot] = nil
    end
    if cust.book then
        State.ReturnBook(cust.shelf, cust.slot, cust.book)
        cust.book = nil
    end
    if mood == "angry" then
        print(string.format("[World] 顾客#%d 生气离开（%s）", cust.uid, cust.state))
        SetBubble(cust, "angry", 0)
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
    if #World.customers >= MaxCustomers() then return end
    local cust = table.remove(pool) or NewActor()
    for k in pairs(cust) do cust[k] = nil end
    local base = NewActor()
    for k, v in pairs(base) do cust[k] = v end
    nextUid = nextUid + 1
    cust.uid = nextUid
    cust.type = PickType()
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

    local intent = WeightedKey(cust.type.intents)
    if intent == "read" and not FreeSeat() then
        intent = math.random() < 0.6 and "buy" or "borrow"
    end
    local i, s = ChooseBook(cust, intent)
    if not i and intent == "buy" then
        -- 买不起就改借
        intent = "borrow"
        i, s = ChooseBook(cust, intent)
    end
    local shelfIdx
    if i then
        cust.intent = intent
        cust.shelf, cust.slot = i, s
        World.reserved[i][s] = cust
        shelfIdx = i
        if intent == "read" then
            cust.seat = FreeSeat()
            World.seatOcc[cust.seat] = cust
        end
    else
        cust.intent = "none"
        shelfIdx = math.random(1, State.ShelvesUnlocked())
    end
    cust.state = "toShelf"
    cust.targetShelf = shelfIdx
    local acc = Map.Nearest(Map.shelves[shelfIdx].access, cust.c, cust.r)
    if not acc or not GoTo(cust, acc[1], acc[2]) then
        Leave(cust)
    end
    World.customers[#World.customers + 1] = cust
    World.Emit("enter", door[1] + 0.5, door[2] + 0.5)
    Sfx("doorbell", 0.55)
    print(string.format("[World] 顾客#%d %s 意图=%s 书架=%s", cust.uid, cust.type.name, cust.intent, tostring(i)))
end
World.Spawn = Spawn

local function UpdateCustomer(cust, dt)
    local speed = Config.CUSTOMER_SPEED
    if cust.bubble then cust.bubbleT = cust.bubbleT + dt end
    local st = cust.state

    if st == "toShelf" then
        if StepMove(cust, dt, speed) then
            cust.state = "browse"
            cust.timer = RandRange(Config.BROWSE_TIME)
            cust.dir = (Map.shelves[cust.targetShelf].r < cust.r) and "up" or "down"
        end
    elseif st == "browse" then
        cust.timer = cust.timer - dt
        if cust.timer <= 0 then
            if cust.intent == "none" then
                cust.state = "confused"
                cust.timer = Config.CONFUSED_TIME
                SetBubble(cust, "confused")
                World.Emit("confused", cust.x, cust.y)
                return
            end
            World.reserved[cust.shelf][cust.slot] = nil
            cust.book = State.TakeForCustomer(cust.shelf, cust.slot)
            if not cust.book then
                cust.intent = "none"
                cust.state = "confused"
                cust.timer = Config.CONFUSED_TIME
                SetBubble(cust, "confused")
                return
            end
            if cust.intent == "read" then
                cust.state = "toSeat"
                local chair = Map.seats[cust.seat].chair
                GoTo(cust, chair[1], chair[2])
            else
                SetBubble(cust, cust.intent == "buy" and "buy" or "rent")
                World.queue[#World.queue + 1] = cust
                cust.qc, cust.qr = nil, nil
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
        if st == "toQueue" and StepMove(cust, dt, speed) then
            cust.state = "queue"
            cust.dir = "up"
        end
    elseif st == "toSeat" then
        if StepMove(cust, dt, speed) then
            local seat = Map.seats[cust.seat]
            cust.state = "sit"
            cust.dir = seat.face
            local menu = State.DrinkMenu(menuBuf)
            cust.drink = Pick(menu).id
            cust.drinkServed = false
            cust.drinkAssigned = false
            local pat = Config.DRINK_PATIENCE * (1 + State.Bonuses().patience)
            cust.patience = pat
            cust.patienceMax = pat
            SetBubble(cust, "drink")
            World.orders[#World.orders + 1] = cust
        end
    elseif st == "sit" then
        if not cust.drinkServed then
            cust.patience = cust.patience - dt
            if cust.patience <= 0 then
                Leave(cust, "angry")
            end
        else
            cust.timer = cust.timer - dt
            if cust.timer <= 0 then
                local got = State.Earn(State.SeatFee(), "seat")
                local text = "+" .. got
                if cust.book and math.random() < Config.READ_BUY_CHANCE
                    and State.BookPrice(cust.book) <= cust.type.budget then
                    local paid = State.SellBook(cust.book)
                    cust.book = nil
                    text = "+" .. (got + paid)
                end
                World.AddFloat(cust.x, cust.y - 1.2, text, "gold")
                World.Emit("coin", cust.x, cust.y - 0.6, 3)
                Sfx("coin", 0.6)
                State.AddRep(Config.REP_SERVED)
                State.CountServed(true)
                Leave(cust, "happy")
            end
        end
    elseif st == "toDoor" then
        if StepMove(cust, dt, speed) then cust.gone = true end
    end
end

-- ---------------------------------------------------------------- 收银 / 吧台 / 送饮品
local function PlayerAt(tile)
    local p = World.player
    return not p.moving and p.c == tile[1] and p.r == tile[2]
end

local function UpdateCheckout(dt)
    local head = World.queue[1]
    local spot = Map.counter.queue[1]
    if not head or head.state ~= "queue" or head.c ~= spot[1] or head.r ~= spot[2] then
        World.checkoutT = 0
        return
    end
    local staffed = PlayerAt(Map.counter.staff)
    local clerk = State.HasClerk()
    if not staffed and not clerk then return end
    local need = staffed and Config.CHECKOUT_TIME or Config.CLERK_CHECKOUT_TIME
    World.checkoutNeed = need * State.SpeedMult()
    World.checkoutT = World.checkoutT + dt
    if World.checkoutT < World.checkoutNeed then return end
    World.checkoutT = 0
    local fx, fy = Map.counter.c + 1.5, Map.counter.r - 0.6
    if head.intent == "buy" then
        local bonus = 0
        local _, quality = State.BookInfo(head.book)
        if head.type.id == "collector" and quality and quality.id >= Config.Q_HARD then
            bonus = Config.COLLECTOR_BONUS
        end
        local got, repd = State.SellBook(head.book, bonus)
        World.AddFloat(fx, fy, "+" .. got, "gold")
        if repd < 0 then
            World.AddFloat(fx, fy - 0.6, "口碑" .. repd, "red")
        elseif repd > 0 then
            World.AddFloat(fx, fy - 0.6, "口碑+" .. repd, "green")
        end
    else
        local got = State.RentBook(head.book)
        World.AddFloat(fx, fy, "+" .. got, "blue")
    end
    World.Emit("coin", fx, fy, head.intent == "buy" and 6 or 3)
    Sfx("coin", 0.75)
    head.book = nil
    State.AddRep(Config.REP_SERVED)
    State.CountServed(true)
    Leave(head, "happy")
end

local function FindOrderFor(drinkId)
    for _, cust in ipairs(World.customers) do
        if cust.state == "sit" and not cust.drinkServed and not cust.drinkAssigned
            and (drinkId == nil or cust.drink == drinkId) then
            return cust
        end
    end
    return nil
end

local function UpdateBar(dt)
    local p = World.player
    World.dingT = World.dingT + dt
    if p.carry or not PlayerAt(Map.bar.staff) then
        World.brewT = 0
        World.brewDrink = nil
        return
    end
    local order = World.orders[1]
    if not order then
        World.brewT = 0
        World.brewDrink = nil
        return
    end
    local drink = Config.DRINKS[order.drink]
    if World.brewDrink ~= order.drink and World.brewT == 0 then
        Sfx("juicer", 0.6)
    end
    World.brewDrink = order.drink
    World.brewNeed = drink.brew * State.SpeedMult()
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
    end
end

local function UpdateDelivery()
    local p = World.player
    if not p.carry then return end
    local cust = p.carryFor
    local valid = cust and cust.uid == p.carryUid and cust.state == "sit" and not cust.drinkServed
    if not valid then
        -- 原顾客走了：转给同款饮品的其他顾客，否则倒掉
        local other = FindOrderFor(p.carry)
        if other then
            RemoveFrom(World.orders, other)
            other.drinkAssigned = true
            p.carryFor, p.carryUid = other, other.uid
            cust = other
        else
            p.carry, p.carryFor = nil, nil
            Toast("顾客走了 果汁浪费了")
            return
        end
    end
    local chair = Map.seats[cust.seat].chair
    if Cheb(p.c, p.r, chair[1], chair[2]) <= 1 and Cheb(math.floor(p.x), math.floor(p.y), chair[1], chair[2]) <= 1 then
        local got = State.Earn(State.DrinkPrice(p.carry), "drink")
        State.data.stats.drinks = State.data.stats.drinks + 1
        World.AddFloat(cust.x, cust.y - 1.2, "+" .. got, "gold")
        World.Emit("deliver", cust.x, cust.y, p.carry)
        World.Emit("coin", cust.x, cust.y - 0.6, 3)
        Sfx("coin", 0.7)
        cust.drinkServed = true
        cust.timer = RandRange(Config.READ_TIME)
        SetBubble(cust, nil)
        p.carry, p.carryFor = nil, nil
    end
end

-- ---------------------------------------------------------------- 提示
local function ComputeHint()
    local p = World.player
    local ht = World.hintTarget
    ht.kind, ht.idx = nil, 0
    if World.phase ~= "open" then
        World.hint = "closing"
        return
    end
    if p.carry and p.carryFor and p.carryFor.seat then
        World.hint = "deliver"
        ht.kind, ht.idx = "seat", p.carryFor.seat
        return
    end
    if #World.queue > 0 and not State.HasClerk() and not PlayerAt(Map.counter.staff) then
        World.hint = "queue"
        ht.kind = "counter"
        return
    end
    if #World.orders > 0 and not p.carry and not PlayerAt(Map.bar.staff) then
        World.hint = "brew"
        ht.kind = "bar"
        return
    end
    if State.InvTotal() > 0 and State.TotalEmptySlots() > 0 then
        World.hint = "stock"
        for i = 1, State.ShelvesUnlocked() do
            if State.ShelfEmptyCount(i) > 0 then
                ht.kind, ht.idx = "shelf", i
                break
            end
        end
        return
    end
    if State.BooksOnShelves() == 0 and State.InvTotal() == 0 then
        World.hint = "empty"
        return
    end
    World.hint = "move"
end

-- ---------------------------------------------------------------- 营业日
local function CloseStore()
    for i = #World.customers, 1, -1 do
        local cust = World.customers[i]
        if cust.book then State.ReturnBook(cust.shelf, cust.slot, cust.book) end
        cust.book = nil
        pool[#pool + 1] = cust
        World.customers[i] = nil
    end
    for i = #World.queue, 1, -1 do World.queue[i] = nil end
    for i = #World.orders, 1, -1 do World.orders[i] = nil end
    for i = 1, #Map.seats do World.seatOcc[i] = nil end
    for i = 1, #Map.shelves do World.reserved[i] = {} end
    World.player.carry, World.player.carryFor = nil, nil
    World.phase = "closed"
    State.RecordDayRevenue(State.TodayRevenue())
    print(string.format("[World] 第%d天打烊", State.data.day))
    if World.cb.onDayEnd then World.cb.onDayEnd() end
end

-- 「开店」：进入下一天
function World.StartNextDay()
    local returned = State.StartNextDay()
    World.Reset()
    -- 防卡死：书和钱都没了时送一袋旧书
    local cheapest = Config.BOXES[1].cost
    if State.BooksOnShelves() + State.InvTotal() + #State.data.rentals == 0 and State.data.coins < cheapest then
        for _ = 1, 3 do
            State.InvAdd(State.MakeKey(math.random(1, #Config.TITLES), math.random(1, 2)), 1)
        end
        Toast("老顾客送来3本旧书")
    elseif returned > 0 then
        Toast("借出的书归还了 " .. returned .. " 本")
    end
end

-- 当前营业钟点（整 10 分钟），返回 hour, minute
function World.Clock()
    local d = State.data
    local frac = math.min(1, d.dayTime / Config.DAY_LENGTH)
    local mins = math.floor((Config.CLOSE_HOUR - Config.OPEN_HOUR) * 60 * frac / 10) * 10
    return Config.OPEN_HOUR + mins // 60, mins % 60
end

-- ---------------------------------------------------------------- 主循环
function World.Update(dt)
    if World.paused or World.phase == "closed" then return end
    World.time = World.time + dt
    local p = World.player
    local d = State.data

    -- 营业时间
    if World.phase == "open" then
        d.dayTime = d.dayTime + dt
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
    end

    -- 店主
    if p.moving then
        if StepMove(p, dt, Config.PLAYER_SPEED) then World.Arrive() end
    end

    -- 顾客
    for _, cust in ipairs(World.customers) do UpdateCustomer(cust, dt) end
    for i = #World.customers, 1, -1 do
        local cust = World.customers[i]
        if cust.gone then
            table.remove(World.customers, i)
            pool[#pool + 1] = cust
        end
    end

    UpdateCheckout(dt)
    UpdateBar(dt)
    UpdateDelivery()

    -- 飘字 / 点击标记
    for _, f in ipairs(World.floats) do
        if f.active then
            f.t = f.t + dt
            f.y = f.y - dt * 0.9
            if f.t > 1.3 then f.active = false end
        end
    end
    World.tapMark.t = World.tapMark.t + dt
    ComputeHint()
end

return World
