-- ============================================================================
-- State.lua  可存档的持久数据 + 经济/库存/书架/盲盒/升级/图鉴/委托/装修/兑换
-- 只管数据，不碰 UI 与渲染；任何修改都会让 State.version + 1（UI 用它做脏检查）
-- ============================================================================

local Config = require("game/Config")

local State = {}
State.data = nil
State.version = 0          -- 数据版本号：变化即递增，UI 比较后才刷新

local SHELF_COUNT = 6
local SLOTS_PER_SHELF = 4
local BASE_SHELVES = 2
local BASE_SEATS = 2
State.SHELF_COUNT = SHELF_COUNT
State.SLOTS_PER_SHELF = SLOTS_PER_SHELF

local function Touch()
    State.version = State.version + 1
end
State.Touch = Touch

-- ---------------------------------------------------------------- 书本 key
-- 每本书用 "书目id:品质" 表示，同 key 在库存里堆叠
function State.MakeKey(titleId, q)
    return titleId .. ":" .. q
end

function State.ParseKey(key)
    if type(key) ~= "string" then return nil, nil end
    local t, q = key:match("^(%d+):(%d+)$")
    if not t then return nil, nil end
    return tonumber(t), tonumber(q)
end

function State.BookInfo(key)
    local t, q = State.ParseKey(key)
    if not t then return nil end
    local title = Config.TITLES[t]
    local quality = Config.QUALITIES[q]
    if not title or not quality then return nil end
    return title, quality, Config.GENRES[title.genre]
end

-- ---------------------------------------------------------------- 缓存加成（随 State.version 懒算，零分配）
local bonusCache = {
    ver = -1,
    sell = 0, rent = 0, drink = 0, seat = 0, spawn = 0, patience = 0, order = 0,
    genreUnlocked = {},
    genreCounts = {},
    titleCounts = {},
    titleTotal = {},
    collected = 0,
    totalEntries = #Config.TITLES * #Config.QUALITIES,
    milestoneDesc = "未达成阶段加成",
}
for g = 1, #Config.GENRES do
    bonusCache.titleTotal[g] = 0
end
for _, ti in ipairs(Config.TITLES) do
    bonusCache.titleTotal[ti.genre] = (bonusCache.titleTotal[ti.genre] or 0) + 1
end

local seenTitles = {}
function State.ActiveDecor()
    local d = State.data
    local id = d and d.decor and d.decor.active or "classic"
    return Config.Find(Config.DECOR_THEMES, id) or Config.DECOR_THEMES[1]
end

function State.Bonuses()
    local d = State.data
    if not d then return bonusCache end
    if bonusCache.ver == State.version then return bonusCache end
    bonusCache.ver = State.version
    bonusCache.sell, bonusCache.rent, bonusCache.drink = 0, 0, 0
    bonusCache.seat, bonusCache.spawn, bonusCache.patience, bonusCache.order = 0, 0, 0, 0
    for g = 1, #Config.GENRES do
        bonusCache.genreUnlocked[g] = false
        bonusCache.genreCounts[g] = 0
        bonusCache.titleCounts[g] = 0
    end
    for i = 1, #Config.TITLES do seenTitles[i] = false end

    local totalCollected = 0
    for k, v in pairs(d.collection) do
        if v == true then
            local t = State.ParseKey(k)
            local ti = t and Config.TITLES[t]
            if ti then
                totalCollected = totalCollected + 1
                bonusCache.genreCounts[ti.genre] = bonusCache.genreCounts[ti.genre] + 1
                if not seenTitles[t] then
                    seenTitles[t] = true
                    bonusCache.titleCounts[ti.genre] = bonusCache.titleCounts[ti.genre] + 1
                end
            end
        end
    end
    bonusCache.collected = totalCollected

    for g, gb in pairs(Config.GENRE_BONUSES) do
        if bonusCache.titleCounts[g] >= (bonusCache.titleTotal[g] or 4) then
            bonusCache.genreUnlocked[g] = true
            bonusCache[gb.id] = (bonusCache[gb.id] or 0) + gb.val
        end
    end

    local bestM = nil
    for _, ms in ipairs(Config.COLLECT_MILESTONES) do
        if totalCollected >= ms.count then bestM = ms end
    end
    if bestM then
        bonusCache.sell = bonusCache.sell + (bestM.sell or 0)
        bonusCache.order = bonusCache.order + (bestM.order or 0)
        bonusCache.milestoneDesc = bestM.desc
    else
        bonusCache.milestoneDesc = "收集25种解锁 +5%"
    end

    local dec = State.ActiveDecor()
    if dec and dec.buff then
        for k, val in pairs(dec.buff) do
            bonusCache[k] = (bonusCache[k] or 0) + val
        end
    end
    return bonusCache
end

function State.BookPrice(key)
    local title, quality = State.BookInfo(key)
    if not title then return 0 end
    local sellBonus = State.Bonuses().sell
    return math.floor(title.base * quality.mult * (1 + sellBonus) + 0.5)
end

function State.RentFee(key)
    local title, quality = State.BookInfo(key)
    if not title then return 0 end
    local base = math.floor(title.base * quality.mult + 0.5)
    local rentBonus = State.Bonuses().rent
    return math.max(Config.RENT_MIN, math.floor(base * Config.RENT_RATE * (1 + rentBonus) + 0.5))
end

function State.DrinkPrice(drinkId)
    local dk = Config.DRINKS[drinkId]
    if not dk then return 0 end
    return math.floor(dk.price * (1 + State.Bonuses().drink) + 0.5)
end

function State.SeatFee()
    return math.floor(Config.SEAT_FEE * (1 + State.Bonuses().seat) + 0.5)
end

-- ---------------------------------------------------------------- 委托生成（内部辅助）
local nextOrderSeq = 0
local function MakeOrderForDay(day, orderBonus)
    nextOrderSeq = nextOrderSeq + 1
    local cl = Config.ORDER_CLIENTS[math.random(1, #Config.ORDER_CLIENTS)]
    local gid = cl.genres[math.random(1, #cl.genres)]
    local minQ = (day <= 2) and math.random(2, 3) or math.random(3, 4)
    local specific = math.random() < 0.65
    local tid = nil
    local base = 26
    if specific then
        local cands = {}
        for _, ti in ipairs(Config.TITLES) do
            if ti.genre == gid then cands[#cands + 1] = ti end
        end
        local pickTi = cands[math.random(1, #cands)]
        tid = pickTi.id
        base = pickTi.base
    end
    local qMult = Config.QUALITIES[minQ].mult
    local reward = math.max(25, math.floor(base * qMult * cl.mult * (1 + (orderBonus or 0)) + 0.5))
    return {
        id = day * 100 + (nextOrderSeq % 90) + 1,
        client = cl.name,
        titleId = tid,
        genreId = gid,
        minQ = minQ,
        reward = reward,
        rep = cl.rep,
        expireDay = day + cl.days,
    }
end

local function EnsureOrders(d, orderBonus)
    d.orders = d.orders or {}
    for i = #d.orders, 1, -1 do
        local o = d.orders[i]
        if not o or not o.expireDay or o.expireDay < d.day then
            table.remove(d.orders, i)
        end
    end
    while #d.orders < (Config.ORDER_MAX or 3) do
        d.orders[#d.orders + 1] = MakeOrderForDay(d.day, orderBonus)
    end
end

-- ---------------------------------------------------------------- 新档
local function EmptyToday(rep)
    return { sell = 0, rent = 0, drink = 0, seat = 0, order = 0, spent = 0, served = 0, lost = 0, rep = 0, repStart = rep or 0 }
end

function State.NewData()
    local d = {
        version = Config.SAVE_VERSION,
        savedAt = 0,
        saveSeq = 0,
        coins = Config.START_COINS,
        rep = Config.START_REP,
        day = 1,
        dayTime = 0,
        inventory = {},
        shelves = {},
        rentals = {},
        upgrades = { shelf = 0, seat = 0, menu = 0, speed = 0, sign = 0, clerk = 0 },
        pity = { box3 = 0 },
        collection = {},
        stats = { earned = 0, sold = 0, rented = 0, drinks = 0, boxes = 0, served = 0, orders = 0 },
        today = EmptyToday(Config.START_REP),
        orders = {},
        decor = { owned = { classic = true }, active = "classic" },
        readNoticeVer = 0,
        redeemed = {},
        dayHistory = {},
        bestRev = 0,
    }
    for i = 1, SHELF_COUNT do
        d.shelves[i] = { "", "", "", "" }
    end
    -- 开局赠书：保证 10 秒内就有顾客上门买书
    d.shelves[1] = { "3:3", "5:2", "11:3", "17:2" }
    d.shelves[2] = { "2:3", "6:1", "14:2", "" }
    d.inventory["8:3"] = 1
    d.inventory["19:2"] = 1
    for _, s in ipairs({ d.shelves[1], d.shelves[2] }) do
        for _, k in ipairs(s) do
            if k ~= "" then d.collection[k] = true end
        end
    end
    d.collection["8:3"] = true
    d.collection["19:2"] = true
    EnsureOrders(d, 0)
    return d
end

-- 读档：缺字段按新档补齐，兼容 v1 存档，坏数据丢弃
function State.Load(tbl)
    local d = State.NewData()
    if type(tbl) ~= "table" then
        State.data = d
        Touch()
        return d
    end
    local function num(v, def)
        return type(v) == "number" and v or def
    end
    local function int(v, def)
        return math.floor(num(v, def))
    end
    d.savedAt = int(tbl.savedAt, 0)
    d.saveSeq = int(tbl.saveSeq, 0)
    d.coins = math.max(0, math.floor(num(tbl.coins, d.coins)))
    d.rep = math.max(0, math.min(100, int(tbl.rep, d.rep)))
    d.day = math.max(1, math.floor(num(tbl.day, 1)))
    d.dayTime = math.max(0, math.min(Config.DAY_LENGTH, num(tbl.dayTime, 0)))
    d.inventory = {}
    if type(tbl.inventory) == "table" then
        for k, n in pairs(tbl.inventory) do
            if State.BookInfo(k) and type(n) == "number" and n > 0 then
                d.inventory[k] = math.floor(n)
            end
        end
    end
    if type(tbl.shelves) == "table" then
        for i = 1, SHELF_COUNT do
            local s = tbl.shelves[i]
            d.shelves[i] = { "", "", "", "" }
            if type(s) == "table" then
                for j = 1, SLOTS_PER_SHELF do
                    if State.BookInfo(s[j]) then d.shelves[i][j] = s[j] end
                end
            end
        end
    end
    d.rentals = {}
    if type(tbl.rentals) == "table" then
        for _, r in ipairs(tbl.rentals) do
            if type(r) == "table" and State.BookInfo(r.k) and type(r.d) == "number" then
                d.rentals[#d.rentals + 1] = { k = r.k, d = math.floor(r.d) }
            end
        end
    end
    if type(tbl.upgrades) == "table" then
        for _, up in ipairs(Config.UPGRADES) do
            local lv = num(tbl.upgrades[up.id], 0)
            d.upgrades[up.id] = math.max(0, math.min(#up.costs, math.floor(lv)))
        end
    end
    if type(tbl.pity) == "table" then d.pity.box3 = int(tbl.pity.box3, 0) end
    d.collection = {}
    if type(tbl.collection) == "table" then
        for k, v in pairs(tbl.collection) do
            if v == true and State.BookInfo(k) then d.collection[k] = true end
        end
    end
    if type(tbl.stats) == "table" then
        for k, _ in pairs(d.stats) do d.stats[k] = int(tbl.stats[k], 0) end
    end
    d.today = EmptyToday(d.rep)
    if type(tbl.today) == "table" then
        for k, _ in pairs(d.today) do d.today[k] = int(tbl.today[k], d.today[k]) end
    end

    -- v2 新增字段加载（v1 升级时保留已有数据并补全委托/装修/记录）
    d.orders = {}
    if type(tbl.orders) == "table" then
        for _, o in ipairs(tbl.orders) do
            if type(o) == "table" and type(o.genreId) == "number" and Config.GENRES[o.genreId]
                and type(o.minQ) == "number" and Config.QUALITIES[o.minQ]
                and type(o.reward) == "number" and o.reward > 0 then
                local tid = (type(o.titleId) == "number" and Config.TITLES[o.titleId]) and o.titleId or nil
                d.orders[#d.orders + 1] = {
                    id = int(o.id, #d.orders + 1),
                    client = tostring(o.client or "熟客"),
                    titleId = tid,
                    genreId = math.floor(o.genreId),
                    minQ = math.floor(o.minQ),
                    reward = math.floor(o.reward),
                    rep = int(o.rep, 2),
                    expireDay = int(o.expireDay, d.day + 1),
                }
            end
        end
    end
    if #d.orders == 0 and int(tbl.version, 1) < 2 then
        EnsureOrders(d, 0)
    end

    d.decor = { owned = { classic = true }, active = "classic" }
    if type(tbl.decor) == "table" then
        if type(tbl.decor.owned) == "table" then
            for k, v in pairs(tbl.decor.owned) do
                if v == true and Config.Find(Config.DECOR_THEMES, k) then d.decor.owned[k] = true end
            end
        end
        local act = tbl.decor.active
        if type(act) == "string" and d.decor.owned[act] and Config.Find(Config.DECOR_THEMES, act) then
            d.decor.active = act
        end
    end

    d.readNoticeVer = math.max(0, int(tbl.readNoticeVer, 0))
    d.redeemed = {}
    if type(tbl.redeemed) == "table" then
        for k, v in pairs(tbl.redeemed) do
            if v == true and type(k) == "string" then d.redeemed[k] = true end
        end
    end

    d.bestRev = math.max(0, int(tbl.bestRev, 0))
    d.dayHistory = {}
    if type(tbl.dayHistory) == "table" then
        for _, it in ipairs(tbl.dayHistory) do
            if type(it) == "table" and type(it.day) == "number" and type(it.rev) == "number" then
                d.dayHistory[#d.dayHistory + 1] = { day = math.floor(it.day), rev = math.max(0, math.floor(it.rev)) }
                if #d.dayHistory >= 10 then break end
            end
        end
    end

    State.data = d
    Touch()
    return d
end

-- 导出存档表；extraBooks = 还在顾客手里、未结账的书（存档时视为回库，防丢书）
function State.Serialize(extraBooks)
    local d = State.data
    local inv = {}
    for k, n in pairs(d.inventory) do inv[k] = n end
    if extraBooks then
        for _, k in ipairs(extraBooks) do inv[k] = (inv[k] or 0) + 1 end
    end
    local shelves = {}
    for i = 1, SHELF_COUNT do
        shelves[i] = { d.shelves[i][1], d.shelves[i][2], d.shelves[i][3], d.shelves[i][4] }
    end
    local rentals = {}
    for i, r in ipairs(d.rentals) do rentals[i] = { k = r.k, d = r.d } end
    local orders = {}
    for i, o in ipairs(d.orders or {}) do
        orders[i] = {
            id = o.id, client = o.client, titleId = o.titleId, genreId = o.genreId,
            minQ = o.minQ, reward = o.reward, rep = o.rep, expireDay = o.expireDay,
        }
    end
    local decorOwned = {}
    for k, v in pairs(d.decor and d.decor.owned or {}) do decorOwned[k] = v end
    decorOwned.classic = true
    local redeemed = {}
    for k, v in pairs(d.redeemed or {}) do redeemed[k] = v end
    local hist = {}
    for i, h in ipairs(d.dayHistory or {}) do hist[i] = { day = h.day, rev = h.rev } end
    local up, stats, today, col = {}, {}, {}, {}
    for k, v in pairs(d.upgrades) do up[k] = v end
    for k, v in pairs(d.stats) do stats[k] = v end
    for k, v in pairs(d.today) do today[k] = v end
    for k, v in pairs(d.collection) do col[k] = v end
    return {
        version = Config.SAVE_VERSION,
        savedAt = d.savedAt,
        saveSeq = d.saveSeq,
        coins = d.coins,
        rep = d.rep,
        day = d.day,
        dayTime = d.dayTime,
        inventory = inv,
        shelves = shelves,
        rentals = rentals,
        upgrades = up,
        pity = { box3 = d.pity.box3 },
        collection = col,
        stats = stats,
        today = today,
        orders = orders,
        decor = { owned = decorOwned, active = d.decor and d.decor.active or "classic" },
        readNoticeVer = d.readNoticeVer or 0,
        redeemed = redeemed,
        dayHistory = hist,
        bestRev = d.bestRev or 0,
    }
end

-- 进度比较值（存档领先判断用：savedAt → saveSeq → 进度）
function State.ProgressScore(tbl)
    if type(tbl) ~= "table" then return -1 end
    local stats = type(tbl.stats) == "table" and tbl.stats or {}
    return (tonumber(tbl.day) or 0) * 100000 + (tonumber(stats.earned) or 0)
end

-- ---------------------------------------------------------------- 金币 / 口碑
function State.Earn(amount, category)
    local d = State.data
    amount = math.floor(amount + 0.5)
    if amount <= 0 then return 0 end
    d.coins = d.coins + amount
    d.stats.earned = d.stats.earned + amount
    if category and d.today[category] then
        d.today[category] = d.today[category] + amount
    end
    Touch()
    return amount
end

function State.Spend(amount)
    local d = State.data
    if d.coins < amount then return false end
    d.coins = d.coins - amount
    d.today.spent = d.today.spent + amount
    Touch()
    return true
end

function State.AddRep(delta)
    local d = State.data
    local before = d.rep
    d.rep = math.max(0, math.min(100, d.rep + delta))
    d.today.rep = d.today.rep + (d.rep - before)
    Touch()
end

function State.CountServed(ok)
    local d = State.data
    if ok then
        d.today.served = d.today.served + 1
        d.stats.served = d.stats.served + 1
    else
        d.today.lost = d.today.lost + 1
    end
    Touch()
end

-- ---------------------------------------------------------------- 升级相关派生值
function State.Level(id)
    return State.data.upgrades[id] or 0
end

function State.ShelvesUnlocked()
    return math.min(SHELF_COUNT, BASE_SHELVES + State.Level("shelf"))
end

function State.SeatsUnlocked()
    return math.min(4, BASE_SEATS + State.Level("seat"))
end

function State.SpeedMult()
    return Config.SPEED_FACTOR ^ State.Level("speed")
end

function State.HasClerk()
    return State.Level("clerk") > 0
end

function State.DrinkMenu(out)
    out = out or {}
    for i = #out, 1, -1 do out[i] = nil end
    local lv = State.Level("menu")
    for _, dk in ipairs(Config.DRINKS) do
        if dk.unlock <= lv then out[#out + 1] = dk end
    end
    return out
end

function State.UpgradeCost(id)
    local up = Config.Find(Config.UPGRADES, id)
    if not up then return nil end
    return up.costs[State.Level(id) + 1]
end

function State.BuyUpgrade(id)
    local cost = State.UpgradeCost(id)
    if not cost then return false, "已满级" end
    if not State.Spend(cost) then return false, "金币不足" end
    State.data.upgrades[id] = State.Level(id) + 1
    Touch()
    return true
end

-- ---------------------------------------------------------------- 装修
function State.DecorOwned(id)
    local d = State.data
    return d and d.decor and d.decor.owned and d.decor.owned[id] == true
end

function State.BuyOrEquipDecor(id)
    local theme = Config.Find(Config.DECOR_THEMES, id)
    if not theme then return false, "无此主题" end
    local d = State.data
    if State.DecorOwned(id) then
        if d.decor.active == id then return true, "已在使用中" end
        d.decor.active = id
        Touch()
        return true, "已换装 " .. theme.name
    end
    if not State.Spend(theme.cost) then return false, "金币不足" end
    d.decor.owned[id] = true
    d.decor.active = id
    Touch()
    return true, "解锁并换装 " .. theme.name
end

-- ---------------------------------------------------------------- 委托订单
function State.GenerateOrders()
    EnsureOrders(State.data, State.Bonuses().order)
    Touch()
end

function State.FindOrderMatch(ord)
    if not ord or not State.data then return nil end
    local bestKey, bestQ, bestT = nil, 99, 999
    for k, n in pairs(State.data.inventory) do
        if n > 0 then
            local t, q = State.ParseKey(k)
            local ti = t and Config.TITLES[t]
            if ti and ti.genre == ord.genreId and (ord.titleId == nil or t == ord.titleId) and q >= ord.minQ then
                if q < bestQ or (q == bestQ and t < bestT) then
                    bestKey, bestQ, bestT = k, q, t
                end
            end
        end
    end
    return bestKey
end

function State.HasDeliverableOrder()
    local d = State.data
    if not d or not d.orders then return false end
    for _, ord in ipairs(d.orders) do
        if State.FindOrderMatch(ord) then return true end
    end
    return false
end

function State.DeliverOrder(idx)
    local d = State.data
    local ord = d.orders and d.orders[idx]
    if not ord then return false, "委托不存在" end
    local key = State.FindOrderMatch(ord)
    if not key then return false, "库存没有符合要求的书" end
    State.InvRemove(key)
    local got = State.Earn(ord.reward, "order")
    State.AddRep(ord.rep or 2)
    d.stats.orders = (d.stats.orders or 0) + 1
    table.remove(d.orders, idx)
    Touch()
    return true, got, ord.rep or 2, key
end

-- ---------------------------------------------------------------- 公告 / 兑换码 / 营收统计
function State.HasUnreadNotice()
    local d = State.data
    return d ~= nil and (d.readNoticeVer or 0) < (Config.NOTICE_VERSION or 1)
end

function State.MarkNoticeRead()
    local d = State.data
    if not d then return end
    if (d.readNoticeVer or 0) < (Config.NOTICE_VERSION or 1) then
        d.readNoticeVer = Config.NOTICE_VERSION
        Touch()
    end
end

function State.RedeemCode(raw)
    if type(raw) ~= "string" then return false, "请输入兑换码" end
    local code = raw:upper():gsub("%s+", "")
    if code == "" then return false, "请输入兑换码" end
    local rw = Config.REDEEM_CODES[code]
    if not rw then return false, "兑换码无效" end
    local d = State.data
    if d.redeemed[code] then return false, "已兑换过此码" end
    d.redeemed[code] = true
    if rw.coins and rw.coins > 0 then State.Earn(rw.coins, nil) end
    if rw.rep and rw.rep ~= 0 then State.AddRep(rw.rep) end
    if rw.books then
        for _, k in ipairs(rw.books) do
            if State.BookInfo(k) then
                d.collection[k] = true
                State.InvAdd(k, 1)
            end
        end
    end
    Touch()
    return true, rw.desc or "兑换成功"
end

function State.TodayRevenue()
    local t = State.data and State.data.today
    if not t then return 0 end
    return (t.sell or 0) + (t.rent or 0) + (t.drink or 0) + (t.seat or 0) + (t.order or 0)
end

function State.RecordDayRevenue(rev)
    local d = State.data
    if not d then return 0 end
    rev = math.max(0, math.floor(rev + 0.5))
    d.bestRev = math.max(d.bestRev or 0, rev)
    d.dayHistory = d.dayHistory or {}
    if d.dayHistory[1] and d.dayHistory[1].day == d.day then
        d.dayHistory[1].rev = rev
    else
        table.insert(d.dayHistory, 1, { day = d.day, rev = rev })
        while #d.dayHistory > 10 do table.remove(d.dayHistory) end
    end
    Touch()
    return rev, d.bestRev
end

-- ---------------------------------------------------------------- 库存
function State.InvAdd(key, n)
    local inv = State.data.inventory
    inv[key] = (inv[key] or 0) + (n or 1)
    Touch()
end

function State.InvRemove(key)
    local inv = State.data.inventory
    local n = inv[key]
    if not n or n <= 0 then return false end
    if n == 1 then inv[key] = nil else inv[key] = n - 1 end
    Touch()
    return true
end

function State.InvTotal()
    local total = 0
    for _, n in pairs(State.data.inventory) do total = total + n end
    return total
end

-- 排序后的库存列表（品质高→低，书目 id 小→大）；只在打开/刷新界面时调用
function State.InvList(out)
    out = out or {}
    for i = #out, 1, -1 do out[i] = nil end
    for k, n in pairs(State.data.inventory) do
        local t, q = State.ParseKey(k)
        out[#out + 1] = { key = k, count = n, t = t, q = q }
    end
    table.sort(out, function(a, b)
        if a.q ~= b.q then return a.q > b.q end
        return a.t < b.t
    end)
    return out
end

-- ---------------------------------------------------------------- 书架
function State.ShelfUnlocked(i)
    return i >= 1 and i <= State.ShelvesUnlocked()
end

function State.ShelfSlot(i, s)
    return State.data.shelves[i][s]
end

function State.ShelfEmptyCount(i)
    if not State.ShelfUnlocked(i) then return 0 end
    local n = 0
    for s = 1, SLOTS_PER_SHELF do
        if State.data.shelves[i][s] == "" then n = n + 1 end
    end
    return n
end

function State.TotalEmptySlots()
    local n = 0
    for i = 1, State.ShelvesUnlocked() do n = n + State.ShelfEmptyCount(i) end
    return n
end

function State.BooksOnShelves()
    local n = 0
    for i = 1, State.ShelvesUnlocked() do
        for s = 1, SLOTS_PER_SHELF do
            if State.data.shelves[i][s] ~= "" then n = n + 1 end
        end
    end
    return n
end

-- 库存 → 书架第一个空格；返回格位或 nil
function State.PlaceOnShelf(i, key, preferSlot)
    if not State.ShelfUnlocked(i) then return nil end
    if (State.data.inventory[key] or 0) <= 0 then return nil end
    local shelf = State.data.shelves[i]
    local slot = nil
    if preferSlot and shelf[preferSlot] == "" then
        slot = preferSlot
    else
        for s = 1, SLOTS_PER_SHELF do
            if shelf[s] == "" then slot = s break end
        end
    end
    if not slot then return nil end
    State.InvRemove(key)
    shelf[slot] = key
    Touch()
    return slot
end

-- 书架 → 库存
function State.TakeDown(i, s)
    local shelf = State.data.shelves[i]
    local key = shelf[s]
    if key == "" then return nil end
    shelf[s] = ""
    State.InvAdd(key, 1)
    return key
end

-- 用库存里最值钱的书补满书架 i；返回补了几本
function State.FillShelf(i)
    if not State.ShelfUnlocked(i) then return 0 end
    local placed = 0
    local list = State.InvList()
    table.sort(list, function(a, b)
        local pa, pb = State.BookPrice(a.key), State.BookPrice(b.key)
        if pa ~= pb then return pa > pb end
        return a.key < b.key
    end)
    local idx = 1
    for s = 1, SLOTS_PER_SHELF do
        if State.data.shelves[i][s] == "" then
            while list[idx] and list[idx].count <= 0 do idx = idx + 1 end
            local item = list[idx]
            if not item then break end
            State.PlaceOnShelf(i, item.key, s)
            item.count = item.count - 1
            placed = placed + 1
        end
    end
    return placed
end

-- 顾客从书架拿走（还没付钱）
function State.TakeForCustomer(i, s)
    local shelf = State.data.shelves[i]
    local key = shelf[s]
    if key == "" then return nil end
    shelf[s] = ""
    Touch()
    return key
end

-- 顾客放回：原格空着就放回原格，否则回库存
function State.ReturnBook(i, s, key)
    if i and s and State.ShelfUnlocked(i) and State.data.shelves[i][s] == "" then
        State.data.shelves[i][s] = key
        Touch()
    else
        State.InvAdd(key, 1)
    end
end

-- ---------------------------------------------------------------- 售出 / 借阅
function State.SellBook(key, bonus)
    local price = State.BookPrice(key)
    if bonus and bonus > 0 then price = price * (1 + bonus) end
    local got = State.Earn(price, "sell")
    State.data.stats.sold = State.data.stats.sold + 1
    local _, quality = State.BookInfo(key)
    if quality and quality.rep ~= 0 then State.AddRep(quality.rep) end
    return got, quality and quality.rep or 0
end

function State.RentBook(key)
    local fee = State.RentFee(key)
    local got = State.Earn(fee, "rent")
    local d = State.data
    d.rentals[#d.rentals + 1] = { k = key, d = d.day + Config.RENT_DAYS }
    d.stats.rented = d.stats.rented + 1
    Touch()
    return got
end

-- 到期归还入库；返回归还本数
function State.ProcessReturns()
    local d = State.data
    local kept, n = {}, 0
    for _, r in ipairs(d.rentals) do
        if r.d <= d.day then
            State.InvAdd(r.k, 1)
            n = n + 1
        else
            kept[#kept + 1] = r
        end
    end
    d.rentals = kept
    Touch()
    return n
end

-- ---------------------------------------------------------------- 盲盒
local function RollQuality(rates)
    local total = 0
    for _, w in ipairs(rates) do total = total + w end
    local r = math.random() * total
    for q, w in ipairs(rates) do
        if r < w then return q end
        r = r - w
    end
    for q = #rates, 1, -1 do
        if rates[q] > 0 then return q end
    end
    return 1
end
State.RollQuality = RollQuality

-- 返回 ok, results({ {key, isNew}... }) 或 ok=false, 原因
function State.OpenBox(boxId)
    local box = Config.Find(Config.BOXES, boxId)
    if not box then return false, "无此盲盒" end
    if not State.Spend(box.cost) then return false, "金币不足" end
    local d = State.data
    d.stats.boxes = d.stats.boxes + 1
    local results = {}
    local gotSigned = false
    for i = 1, box.count do
        local q = RollQuality(box.rates)
        if box.pity and i == box.count and not gotSigned and d.pity.box3 + 1 >= box.pity then
            q = Config.Q_SIGNED      -- 保底
        end
        if q == Config.Q_SIGNED then gotSigned = true end
        local t = math.random(1, #Config.TITLES)
        local key = State.MakeKey(t, q)
        local isNew = not d.collection[key]
        d.collection[key] = true
        State.InvAdd(key, 1)
        results[i] = { key = key, isNew = isNew }
    end
    if box.pity then
        d.pity.box3 = gotSigned and 0 or (d.pity.box3 + 1)
    end
    Touch()
    return true, results
end

function State.CollectionCount()
    local n = 0
    for _ in pairs(State.data.collection) do n = n + 1 end
    return n, #Config.TITLES * #Config.QUALITIES
end

-- ---------------------------------------------------------------- 营业日
function State.StartNextDay()
    local d = State.data
    d.day = d.day + 1
    d.dayTime = 0
    d.today = EmptyToday(d.rep)
    local returned = State.ProcessReturns()
    State.GenerateOrders()
    Touch()
    return returned
end

return State
