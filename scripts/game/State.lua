-- ============================================================================
-- State.lua  可存档的持久数据 + 经济/库存/书架/盲盒/升级操作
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

function State.BookPrice(key)
    local title, quality = State.BookInfo(key)
    if not title then return 0 end
    return math.floor(title.base * quality.mult + 0.5)
end

function State.RentFee(key)
    return math.max(Config.RENT_MIN, math.floor(State.BookPrice(key) * Config.RENT_RATE + 0.5))
end

-- ---------------------------------------------------------------- 新档
local function EmptyToday(rep)
    return { sell = 0, rent = 0, drink = 0, seat = 0, spent = 0, served = 0, lost = 0, rep = 0, repStart = rep or 0 }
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
        stats = { earned = 0, sold = 0, rented = 0, drinks = 0, boxes = 0, served = 0 },
        today = EmptyToday(Config.START_REP),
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
    return d
end

-- 读档：缺字段按新档补齐，坏数据丢弃（防老版本/损坏存档崩溃）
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
    -- cjson 可能把整数解成浮点：整数字段一律取整，避免界面显示 "31.0"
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
    Touch()
    return returned
end

return State
