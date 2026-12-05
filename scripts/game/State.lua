-- ============================================================================
-- State.lua  可存档的持久数据 + 经济/库存/书架/展柜/盲盒/升级/等级/扩建/离线/图鉴/委托/装修/兑换
-- 只管数据，不碰 UI 与渲染；任何修改都会让 State.version + 1（UI 用它做脏检查）
-- 兼容迁移：v1 → v2 → v3 幂等保留全部已有进度
-- ============================================================================

local Config = require("game/Config")
local Map = require("game/Map")

local State = {}
State.data = nil
State.version = 0
State.pendingLevelUp = nil -- 刚升级到的等级（Showcase / Hud 读取后消费）

local SHELF_COUNT = 17     -- 最多 14 书架 + 3 展书台
local CABINET_COUNT = 4    -- 典藏展柜最多 4 席
local SEAT_COUNT = 8       -- 阅读桌椅最多 4 组 × 2 席
local SLOTS_PER_SHELF = 4
local MAX_SLOTS_PER_SHELF = 12
State.SHELF_COUNT = SHELF_COUNT
State.CABINET_COUNT = CABINET_COUNT
State.SEAT_COUNT = SEAT_COUNT
State.SLOTS_PER_SHELF = SLOTS_PER_SHELF
State.MAX_SLOTS_PER_SHELF = MAX_SLOTS_PER_SHELF

local function Touch()
    State.version = State.version + 1
end
State.Touch = Touch

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- ---------------------------------------------------------------- 书本 key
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

function State.BookTier(titleOrId)
    local ti = type(titleOrId) == "table" and titleOrId or Config.TITLES[titleOrId]
    local tiers = Config.BOOK_TIERS
    if not tiers then return nil end
    return tiers[(ti and ti.tier) or 1] or tiers[1]
end

-- ---------------------------------------------------------------- 书店等级（经验 = stats.earned）
function State.CalcLevel(xp)
    xp = tonumber(xp) or 0
    local lv = 1
    for i = 1, #Config.LEVELS do
        if xp >= Config.LEVELS[i].xp then lv = Config.LEVELS[i].lv end
    end
    return lv
end

function State.StoreLevel()
    local d = State.data
    return d and (d.level or 1) or 1
end

function State.LevelInfo(lv)
    lv = lv or State.StoreLevel()
    return Config.LEVELS[Clamp(lv, 1, #Config.LEVELS)]
end

function State.NextLevelInfo()
    local lv = State.StoreLevel()
    if lv >= #Config.LEVELS then return nil end
    return Config.LEVELS[lv + 1]
end

function State.LevelProgress()
    local d = State.data
    local lv = State.StoreLevel()
    if lv >= #Config.LEVELS then return 1, 0, 0 end
    local cur = Config.LEVELS[lv].xp
    local nxt = Config.LEVELS[lv + 1].xp
    local xp = d and (d.stats.earned or 0) or 0
    local span = math.max(1, nxt - cur)
    return Clamp((xp - cur) / span, 0, 1), xp - cur, span
end

function State.SyncLevel()
    local d = State.data
    if not d then return false, 1 end
    local target = State.CalcLevel(d.stats.earned or 0)
    if target > (d.level or 1) then
        d.level = target
        State.pendingLevelUp = target
        Touch()
        return true, target
    end
    return false, d.level or 1
end

-- ---------------------------------------------------------------- 缓存加成（随 State.version 懒算，零分配）
local bonusCache = {
    ver = -1,
    sell = 0, rent = 0, drink = 0, seat = 0, spawn = 0, patience = 0, order = 0,
    genreUnlocked = {},
    genreCounts = {},
    titleCounts = {},
    titleTotal = {},
    genreGoal = {},
    collected = 0,
    totalEntries = #Config.TITLES * #Config.QUALITIES,
    milestoneDesc = "收集30种 售/委+5%",
}
for g = 1, #Config.GENRES do
    bonusCache.titleTotal[g] = 0
end
for _, ti in ipairs(Config.TITLES) do
    bonusCache.titleTotal[ti.genre] = (bonusCache.titleTotal[ti.genre] or 0) + 1
end
for g = 1, #Config.GENRES do
    local tot = bonusCache.titleTotal[g] or 4
    bonusCache.genreGoal[g] = math.min(tot, Config.GENRE_SET_GOAL or tot)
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
    bonusCache.sell, bonusCache.rent, bonusCache.drink = 0.0, 0.0, 0.0
    bonusCache.seat, bonusCache.spawn, bonusCache.patience, bonusCache.order = 0.0, 0.0, 0.0, 0.0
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
        local goal = bonusCache.genreGoal[g] or (bonusCache.titleTotal[g] or 4)
        if bonusCache.titleCounts[g] >= goal then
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
        bonusCache.milestoneDesc = "收集30种 售/委+5%"
    end

    local dec = State.ActiveDecor()
    if dec and dec.buff then
        for k, val in pairs(dec.buff) do
            bonusCache[k] = (bonusCache[k] or 0) + val
        end
    end
    local dScore = State.DecorScore()
    local dBonus = math.min(0.25, dScore * 0.004)
    bonusCache.decorScore = dScore
    bonusCache.decorPct = math.floor(dBonus * 100 + 0.5)
    bonusCache.spawn = bonusCache.spawn + dBonus
    bonusCache.patience = bonusCache.patience + dBonus
    return bonusCache
end

function State.BookPrice(key, inCabinet)
    local title, quality = State.BookInfo(key)
    if not title then return 0 end
    local sellBonus = State.Bonuses().sell
    local cabMult = inCabinet and Config.CABINET_MULT or 1
    return math.floor(title.base * quality.mult * (1 + sellBonus) * cabMult + 0.5)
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

-- ---------------------------------------------------------------- 委托生成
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

-- ---------------------------------------------------------------- 新档 / v1→v2→v3 迁移
local function EmptyToday(rep)
    return {
        sell = 0, rent = 0, drink = 0, seat = 0, order = 0, tip = 0,
        spent = 0, served = 0, lost = 0, rep = 0, repStart = rep or 0,
        soldCount = 0, rentedCount = 0,
    }
end

function State.NewData()
    local d = {
        version = Config.SAVE_VERSION,
        savedAt = 0,
        lastOnline = 0,
        saveSeq = 0,
        coins = Config.START_COINS,
        rep = Config.START_REP,
        level = 1,
        day = 1,
        dayTime = 0,
        inventory = {},
        shelves = {},
        cabinets = { "", "", "", "" },
        shelfMode = {},
        rentals = {},
        upgrades = { menu = 0, cashier = 0, barista = 0, stamina = 0, sign = 0, shelfCap = 0 },
        staffDuty = { cashier = true, barista = true },
        pity = { [3] = 0, [4] = 0, [5] = 0 },
        zones = { front = true },
        layout = {},
        furnitureBag = {},
        nextFurnUid = 1,
        openedOnce = false,
        collection = {},
        seenShowcase = {},
        tutorialStep = 0,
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
        local slots = {}
        for s = 1, MAX_SLOTS_PER_SHELF do slots[s] = "" end
        d.shelves[i] = slots
    end
    -- 毛坯开局：送 6 本初始图书（含 5 本示范精讲典籍），摆好书架后立刻自动上架
    local starters = { "1:4", "2:3", "3:3", "4:4", "5:3", "6:2" }
    for _, k in ipairs(starters) do
        d.inventory[k] = 1
        d.collection[k] = true
    end
    EnsureOrders(d, 0)
    return d
end

local function MaxUpLv(id)
    local up = Config.Find(Config.UPGRADES, id)
    return up and #up.costs or 0
end

-- 读档：幂等兼容 v1 / v2 / v3，缺字段补齐
function State.Load(tbl)
    local d = State.NewData()
    if type(tbl) ~= "table" then
        State.data = d
        State.pendingLevelUp = nil
        Touch()
        return d
    end
    local function num(v, def)
        return type(v) == "number" and v or def
    end
    local function int(v, def)
        return math.floor(num(v, def))
    end
    local srcVer = int(tbl.version, 1)

    d.savedAt = int(tbl.savedAt, 0)
    d.lastOnline = int(tbl.lastOnline, d.savedAt)
    d.saveSeq = int(tbl.saveSeq, 0)
    d.coins = math.max(0, math.floor(num(tbl.coins, d.coins)))
    d.rep = Clamp(int(tbl.rep, d.rep), 0, 100)
    d.day = math.max(1, math.floor(num(tbl.day, 1)))
    d.dayTime = Clamp(num(tbl.dayTime, 0), 0, Config.DAY_LENGTH)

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
            local slots = d.shelves[i]
            for j = 1, MAX_SLOTS_PER_SHELF do slots[j] = "" end
            if type(s) == "table" then
                for j = 1, MAX_SLOTS_PER_SHELF do
                    if State.BookInfo(s[j]) then slots[j] = s[j] end
                end
            end
        end
    end

    if type(tbl.cabinets) == "table" then
        for i = 1, CABINET_COUNT do
            local k = tbl.cabinets[i]
            local _, q = State.BookInfo(k)
            if q and q.id >= Config.Q_HARD then
                d.cabinets[i] = k
            end
        end
    end

    if type(tbl.shelfMode) == "table" then
        for i = 1, SHELF_COUNT do
            local m = tbl.shelfMode[i] or tbl.shelfMode[tostring(i)]
            if m == "high" or m == "balanced" or m == "manual" then
                d.shelfMode[i] = m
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
            if tbl.upgrades[up.id] ~= nil then
                d.upgrades[up.id] = Clamp(int(tbl.upgrades[up.id], 0), 0, #up.costs)
            end
        end
        -- v1 / v2 -> v3 迁移：upgrades.speed 转入三项员工培训 min(旧等级+1, 上限)，删除 clerk
        if srcVer < 3 and tbl.upgrades.speed ~= nil then
            local oldSpeed = math.max(0, int(tbl.upgrades.speed, 0))
            if tbl.upgrades.cashier == nil then
                d.upgrades.cashier = Clamp(oldSpeed + 1, 0, MaxUpLv("cashier"))
            end
            if tbl.upgrades.barista == nil then
                d.upgrades.barista = Clamp(oldSpeed + 1, 0, MaxUpLv("barista"))
            end
            if tbl.upgrades.stamina == nil then
                d.upgrades.stamina = Clamp(oldSpeed + 1, 0, MaxUpLv("stamina"))
            end
        end
    end
    if type(tbl.staffDuty) == "table" then
        d.staffDuty.cashier = tbl.staffDuty.cashier ~= false
        d.staffDuty.barista = tbl.staffDuty.barista ~= false
    end

    if type(tbl.pity) == "table" then
        d.pity[3] = math.max(0, int(tbl.pity[3] or tbl.pity["3"] or tbl.pity.box3, 0))
        d.pity[4] = math.max(0, int(tbl.pity[4] or tbl.pity["4"] or tbl.pity.box4, 0))
        d.pity[5] = math.max(0, int(tbl.pity[5] or tbl.pity["5"] or tbl.pity.box5, 0))
    end

    d.zones = { front = true }
    if type(tbl.zones) == "table" then
        for _, z in ipairs(Config.ZONES) do
            if tbl.zones[z.id] == true then d.zones[z.id] = true end
        end
    end

    d.layout = {}
    d.furnitureBag = {}
    d.nextFurnUid = math.max(1, int(tbl.nextFurnUid, 1))
    d.openedOnce = (tbl.openedOnce == true)

    local function NextBindId(usedTable, cap)
        for id = 1, cap do
            if not usedTable[id] then
                usedTable[id] = true
                return id
            end
        end
        return nil
    end

    local usedShelfBind, usedSeatBind, usedCabBind = {}, {}, {}
    if type(tbl.layout) == "table" then
        for _, it in ipairs(tbl.layout) do
            if type(it) == "table" and type(it.type) == "string" and Config.Find(Config.FURNITURE, it.type)
                and type(it.c) == "number" and type(it.r) == "number" then
                local uid = math.max(1, int(it.uid, d.nextFurnUid))
                if uid >= d.nextFurnUid then d.nextFurnUid = uid + 1 end
                local bid = type(it.bindId) == "number" and math.floor(it.bindId) or nil
                if it.type == "shelf" or it.type == "book_table" then
                    if not bid or bid < 1 or bid > SHELF_COUNT or usedShelfBind[bid] then
                        bid = NextBindId(usedShelfBind, SHELF_COUNT)
                    else
                        usedShelfBind[bid] = true
                    end
                elseif it.type == "read_table" then
                    if not bid or bid < 1 or bid > 4 or usedSeatBind[bid] then
                        bid = NextBindId(usedSeatBind, 4)
                    else
                        usedSeatBind[bid] = true
                    end
                elseif it.type == "cabinet" then
                    if not bid or bid < 1 or bid > CABINET_COUNT or usedCabBind[bid] then
                        bid = NextBindId(usedCabBind, CABINET_COUNT)
                    else
                        usedCabBind[bid] = true
                    end
                else
                    bid = nil
                end
                local def = Config.Find(Config.FURNITURE, it.type)
                local cand = {
                    uid = uid, type = it.type,
                    c = math.floor(it.c), r = math.floor(it.r),
                    rot = (def and def.rotatable) and (int(it.rot, 0) % 2) or 0, bindId = bid,
                }
                if Map.ValidatePlacement(d.layout, d.zones, cand) then
                    d.layout[#d.layout + 1] = cand
                else
                    d.furnitureBag[it.type] = (d.furnitureBag[it.type] or 0) + 1
                end
            end
        end
        if type(tbl.furnitureBag) == "table" then
            for k, n in pairs(tbl.furnitureBag) do
                if Config.Find(Config.FURNITURE, k) and type(n) == "number" and n > 0 then
                    d.furnitureBag[k] = (d.furnitureBag[k] or 0) + math.floor(n)
                end
            end
        end
    elseif srcVer < 4 then
        -- v1~v3 老档迁移：按原进度还原布局，无需从零重摆
        d.openedOnce = true
        local shelfIdx = 1
        local seatPairIdx = 1
        local cabIdx = 1
        for _, bp in ipairs(Config.MIGRATION_LAYOUT or {}) do
            if d.zones[bp.zone] then
                local include = true
                local bid = nil
                if bp.type == "shelf" or bp.type == "book_table" then
                    if shelfIdx > SHELF_COUNT then include = false
                    else bid = shelfIdx; usedShelfBind[bid] = true; shelfIdx = shelfIdx + 1 end
                elseif bp.type == "read_table" then
                    if seatPairIdx > 4 then include = false
                    else bid = seatPairIdx; usedSeatBind[bid] = true; seatPairIdx = seatPairIdx + 1 end
                elseif bp.type == "cabinet" then
                    if cabIdx > CABINET_COUNT then include = false
                    else bid = cabIdx; usedCabBind[bid] = true; cabIdx = cabIdx + 1 end
                end
                if include then
                    local uid = d.nextFurnUid
                    d.nextFurnUid = d.nextFurnUid + 1
                    local cand = { uid = uid, type = bp.type, c = bp.c, r = bp.r, rot = bp.rot or 0, bindId = bid }
                    if Map.ValidatePlacement(d.layout, d.zones, cand) then
                        d.layout[#d.layout + 1] = cand
                    end
                end
            end
        end
    end

    d.collection = {}
    if type(tbl.collection) == "table" then
        for k, v in pairs(tbl.collection) do
            if v == true and State.BookInfo(k) then d.collection[k] = true end
        end
    end

    if type(tbl.seenShowcase) == "table" then
        for k, v in pairs(tbl.seenShowcase) do
            if v == true and type(k) == "string" then d.seenShowcase[k] = true end
        end
    end
    d.tutorialStep = Clamp(int(tbl.tutorialStep, 0), 0, 3)

    if type(tbl.stats) == "table" then
        for k, _ in pairs(d.stats) do d.stats[k] = math.max(0, int(tbl.stats[k], 0)) end
    end

    d.level = math.max(State.CalcLevel(d.stats.earned), Clamp(int(tbl.level, 1), 1, #Config.LEVELS))

    d.today = EmptyToday(d.rep)
    if type(tbl.today) == "table" then
        for k, _ in pairs(d.today) do d.today[k] = int(tbl.today[k], d.today[k]) end
    end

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
    if #d.orders == 0 and srcVer < 2 then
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
    State.pendingLevelUp = nil
    Map.ApplyLayout(d.layout, d.zones)
    Touch()
    return d
end

function State.Serialize(extraBooks)
    local d = State.data
    local inv = {}
    for k, n in pairs(d.inventory) do inv[k] = n end
    if extraBooks then
        for _, k in ipairs(extraBooks) do inv[k] = (inv[k] or 0) + 1 end
    end
    local shelves = {}
    for i = 1, SHELF_COUNT do
        local row = {}
        for s = 1, MAX_SLOTS_PER_SHELF do
            row[s] = d.shelves[i][s] or ""
        end
        shelves[i] = row
    end
    local cabinets = { d.cabinets[1], d.cabinets[2], d.cabinets[3], d.cabinets[4] }
    local shelfMode = {}
    for i, m in pairs(d.shelfMode or {}) do
        shelfMode[tostring(i)] = m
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
    local zones = {}
    for k, v in pairs(d.zones or {}) do zones[k] = v end
    zones.front = true
    local redeemed, seen = {}, {}
    for k, v in pairs(d.redeemed or {}) do redeemed[k] = v end
    for k, v in pairs(d.seenShowcase or {}) do seen[k] = v end
    local hist = {}
    for i, h in ipairs(d.dayHistory or {}) do hist[i] = { day = h.day, rev = h.rev } end
    local up, stats, today, col = {}, {}, {}, {}
    for k, v in pairs(d.upgrades) do up[k] = v end
    for k, v in pairs(d.stats) do stats[k] = v end
    for k, v in pairs(d.today) do today[k] = v end
    for k, v in pairs(d.collection) do col[k] = v end
    local layoutCopy, bagCopy = {}, {}
    for i, it in ipairs(d.layout or {}) do
        layoutCopy[i] = { uid = it.uid, type = it.type, c = it.c, r = it.r, rot = it.rot or 0, bindId = it.bindId }
    end
    for k, n in pairs(d.furnitureBag or {}) do
        if n and n > 0 then bagCopy[k] = n end
    end
    return {
        version = Config.SAVE_VERSION,
        savedAt = d.savedAt,
        lastOnline = d.lastOnline or d.savedAt or 0,
        saveSeq = d.saveSeq,
        coins = d.coins,
        rep = d.rep,
        level = d.level or 1,
        day = d.day,
        dayTime = d.dayTime,
        inventory = inv,
        shelves = shelves,
        cabinets = cabinets,
        shelfMode = shelfMode,
        rentals = rentals,
        upgrades = up,
        staffDuty = {
            cashier = (not d.staffDuty) or (d.staffDuty.cashier ~= false),
            barista = (not d.staffDuty) or (d.staffDuty.barista ~= false),
        },
        pity = {
            ["3"] = d.pity[3] or 0,
            ["4"] = d.pity[4] or 0,
            ["5"] = d.pity[5] or 0,
        },
        zones = zones,
        layout = layoutCopy,
        furnitureBag = bagCopy,
        nextFurnUid = d.nextFurnUid or 1,
        openedOnce = d.openedOnce == true,
        collection = col,
        seenShowcase = seen,
        tutorialStep = d.tutorialStep or 0,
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

function State.ProgressScore(tbl)
    if type(tbl) ~= "table" then return -1 end
    local stats = type(tbl.stats) == "table" and tbl.stats or {}
    return (tonumber(tbl.day) or 0) * 100000 + (tonumber(stats.earned) or 0)
end

-- ---------------------------------------------------------------- 金币 / 口碑 / 离线
function State.Earn(amount, category)
    local d = State.data
    amount = math.floor(amount + 0.5)
    if amount <= 0 then return 0 end
    d.coins = d.coins + amount
    d.stats.earned = d.stats.earned + amount
    if category and d.today[category] then
        d.today[category] = d.today[category] + amount
    end
    State.SyncLevel()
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
    d.rep = Clamp(d.rep + delta, 0, 100)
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

function State.OfflineLimit()
    return (State.StoreLevel() >= 7) and Config.OFFLINE_CAP_LV7 or Config.OFFLINE_CAP_BASE
end

-- 返回 rewardCoins, clampedSeconds（时间倒拨或不足 60 秒或无历史均返回 0, 0）
function State.CalcOfflineReward(nowSec)
    local d = State.data
    if not d then return 0, 0 end
    local last = d.lastOnline or 0
    nowSec = tonumber(nowSec) or 0
    if last <= 0 or nowSec <= last then return 0, 0 end
    local elapsed = nowSec - last
    if elapsed < Config.OFFLINE_MIN_SEC then return 0, 0 end
    local cap = State.OfflineLimit()
    local clamped = math.min(elapsed, cap)

    local hist = d.dayHistory or {}
    local n = math.min(3, #hist)
    if n <= 0 then return 0, 0 end
    local sumRev = 0
    for i = 1, n do
        sumRev = sumRev + (hist[i].rev or 0)
    end
    local avgPerSec = sumRev / (n * Config.DAY_LENGTH)
    local coins = math.floor(avgPerSec * clamped * Config.OFFLINE_RATE + 0.5)
    if coins <= 0 then return 0, 0 end
    return coins, clamped
end

-- ---------------------------------------------------------------- 升级与派生值
function State.Level(id)
    return State.data and State.data.upgrades[id] or 0
end

function State.ZoneUnlocked(zoneId)
    local d = State.data
    if zoneId == "front" then return true end
    return d ~= nil and d.zones ~= nil and d.zones[zoneId] == true
end

function State.ShelvesUnlocked()
    local n = 0
    for i = 1, SHELF_COUNT do
        if State.ShelfUnlocked(i) then n = n + 1 end
    end
    return n
end

function State.SeatUnlocked(i)
    return Map.seats and Map.seats[i] ~= nil
end

function State.SeatsUnlocked()
    local n = 0
    for i = 1, SEAT_COUNT do
        if State.SeatUnlocked(i) then n = n + 1 end
    end
    return n
end

function State.CabinetsUnlocked()
    for i = 1, CABINET_COUNT do
        if Map.cabinets and Map.cabinets[i] ~= nil then return true end
    end
    return false
end

function State.CabinetSlotActive(i)
    return Map.cabinets and Map.cabinets[i] ~= nil
end

function State.CabinetFilledCount()
    local n = 0
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) and State.data.cabinets[i] and State.data.cabinets[i] ~= "" then
            n = n + 1
        end
    end
    return n
end

-- ---------------------------------------------------------------- 自由建造家具与氛围分
function State.CountPlaced(typeId)
    local d = State.data
    if not d or not d.layout then return 0 end
    local n = 0
    for _, it in ipairs(d.layout) do
        if it.type == typeId then n = n + 1 end
    end
    return n
end

function State.FurnitureUsed()
    local d = State.data
    if not d or not d.layout then return 0 end
    local n = 0
    for _, it in ipairs(d.layout) do
        local def = Config.Find(Config.FURNITURE, it.type)
        if not def or def.layer ~= "rug" then n = n + 1 end
    end
    return n
end

function State.FurnitureCap()
    local cap = 0
    for _, z in ipairs(Config.ZONES) do
        if State.ZoneUnlocked(z.id) then
            cap = cap + (z.furnCap or 8)
        end
    end
    return math.max(10, cap)
end

function State.CustomerCap()
    local used = State.FurnitureUsed()
    if used <= 0 then return 0 end
    local functional = State.ShelvesUnlocked()
        + State.CountPlaced("cabinet")
        + State.CountPlaced("read_table")
        + State.CountPlaced("sofa")
        + State.CountPlaced("bar")
    local extraDecor = math.max(0, used - functional)
    return math.min(Config.MAX_CUSTOMERS, (Config.FURN_CUST_BASE or 2) + functional + math.floor(extraDecor * 0.5))
end

function State.BagCount(typeId)
    local d = State.data
    return d and d.furnitureBag and (d.furnitureBag[typeId] or 0) or 0
end

function State.CountOwned(typeId)
    return State.CountPlaced(typeId) + State.BagCount(typeId)
end

function State.FurnitureCost(typeId)
    local def = Config.Find(Config.FURNITURE, typeId)
    if not def then return 999999 end
    if State.BagCount(typeId) > 0 then return 0 end
    return def.baseCost + State.CountOwned(typeId) * (def.costStep or 0)
end

function State.CanBuyFurniture(typeId)
    local def = Config.Find(Config.FURNITURE, typeId)
    if not def then return false, 0, "未知家具" end
    if def.layer ~= "rug" and State.FurnitureUsed() >= State.FurnitureCap() then
        return false, 0, "场地家具已满，请扩建场地"
    end
    local fromBag = State.BagCount(typeId) > 0
    if not fromBag and def.maxCount and State.CountOwned(typeId) >= def.maxCount then
        return false, 0, "已达数量上限"
    end
    if def.maxCount and State.CountPlaced(typeId) >= def.maxCount then
        return false, 0, "已达摆放上限"
    end
    local cost = State.FurnitureCost(typeId)
    if cost > 0 and (State.data.coins or 0) < cost then
        return false, cost, "金币不足"
    end
    return true, cost, fromBag and "仓库取出" or nil
end

local function FindLayoutIndex(layout, uid)
    for i, it in ipairs(layout or {}) do
        if it.uid == uid then return i, it end
    end
    return nil, nil
end

local function AllocBindId(typeId)
    local d = State.data
    local used = {}
    for _, it in ipairs(d.layout or {}) do
        if it.bindId then
            if (typeId == "shelf" or typeId == "book_table") and (it.type == "shelf" or it.type == "book_table") then
                used[it.bindId] = true
            elseif it.type == typeId then
                used[it.bindId] = true
            end
        end
    end
    local cap = (typeId == "read_table") and 4 or ((typeId == "cabinet") and CABINET_COUNT or SHELF_COUNT)
    for id = 1, cap do
        if not used[id] then return id end
    end
    return nil
end

function State.PlaceNewFurniture(typeId, c, r, rot)
    local ok, cost, err = State.CanBuyFurniture(typeId)
    if not ok then return false, err end
    local d = State.data
    local fromBag = State.BagCount(typeId) > 0
    local needBind = (typeId == "shelf" or typeId == "book_table" or typeId == "read_table" or typeId == "cabinet")
    local bindId = needBind and AllocBindId(typeId) or nil
    if needBind and not bindId then return false, "同类家具数量已满" end

    local cand = {
        uid = d.nextFurnUid or 1,
        type = typeId,
        c = c,
        r = r,
        rot = rot or 0,
        bindId = bindId,
    }
    local valid, reason = Map.ValidatePlacement(d.layout, d.zones, cand)
    if not valid then return false, reason end

    if fromBag then
        d.furnitureBag[typeId] = d.furnitureBag[typeId] - 1
        if d.furnitureBag[typeId] <= 0 then d.furnitureBag[typeId] = nil end
    else
        if cost > 0 and not State.Spend(cost) then return false, "金币不足" end
    end
    d.nextFurnUid = cand.uid + 1
    d.layout[#d.layout + 1] = cand
    Map.ApplyLayout(d.layout, d.zones)
    Touch()
    return true, cand
end

function State.MoveFurniture(uid, c, r, rot)
    local d = State.data
    local idx, it = FindLayoutIndex(d.layout, uid)
    if not idx then return false, "找不到家具" end
    local cand = {
        uid = it.uid,
        type = it.type,
        c = c,
        r = r,
        rot = rot ~= nil and rot or (it.rot or 0),
        bindId = it.bindId,
    }
    local valid, reason = Map.ValidatePlacement(d.layout, d.zones, cand, uid)
    if not valid then return false, reason end
    d.layout[idx] = cand
    Map.ApplyLayout(d.layout, d.zones)
    Touch()
    return true, cand
end

function State.StoreFurniture(uid)
    local d = State.data
    local idx, it = FindLayoutIndex(d.layout, uid)
    if not idx then return false, "找不到家具" end
    local returnedBooks = 0
    if (it.type == "shelf" or it.type == "book_table") and it.bindId then
        local sh = d.shelves[it.bindId]
        if sh then
            for s = 1, MAX_SLOTS_PER_SHELF do
                if sh[s] and sh[s] ~= "" then
                    State.InvAdd(sh[s], 1)
                    sh[s] = ""
                    returnedBooks = returnedBooks + 1
                end
            end
        end
    elseif it.type == "cabinet" and it.bindId then
        local k = d.cabinets[it.bindId]
        if k and k ~= "" then
            State.InvAdd(k, 1)
            d.cabinets[it.bindId] = ""
            returnedBooks = returnedBooks + 1
        end
    end
    table.remove(d.layout, idx)
    d.furnitureBag[it.type] = (d.furnitureBag[it.type] or 0) + 1
    Map.ApplyLayout(d.layout, d.zones)
    Touch()
    return true, returnedBooks
end

function State.DecorScore()
    local d = State.data
    if not d or not d.layout then return 0 end
    local total = 0
    for _, it in ipairs(d.layout) do
        local def = Config.Find(Config.FURNITURE, it.type)
        if def and def.decorScore then total = total + def.decorScore end
    end
    return total
end

function State.IsShopReady()
    return State.CountPlaced("counter") >= 1
        and (State.CountPlaced("shelf") + State.CountPlaced("book_table")) >= 1
        and State.CountPlaced("read_table") >= 1
end

function State.HasCashier()
    return State.Level("cashier") >= 1
end

function State.HasBarista()
    return State.Level("barista") >= 1
end

function State.CashierOnDuty()
    local d = State.data
    return State.HasCashier() and (not d.staffDuty or d.staffDuty.cashier ~= false)
end

function State.BaristaOnDuty()
    local d = State.data
    return State.HasBarista() and (not d.staffDuty or d.staffDuty.barista ~= false)
end

function State.ToggleStaffDuty(id)
    local d = State.data
    if not d or (id ~= "cashier" and id ~= "barista") then return false, "无效岗位" end
    if State.Level(id) < 1 then return false, "请先招聘该岗位" end
    d.staffDuty = d.staffDuty or { cashier = true, barista = true }
    d.staffDuty[id] = not (d.staffDuty[id] ~= false)
    Touch()
    return true, d.staffDuty[id]
end

function State.CashierTime()
    local arr = Config.STAFF.cashier
    return arr[Clamp(State.Level("cashier") + 1, 1, #arr)]
end

function State.BaristaMult()
    local arr = Config.STAFF.barista
    return arr[Clamp(State.Level("barista") + 1, 1, #arr)]
end

function State.StaminaSpeed()
    local arr = Config.STAFF.staminaSpeed
    return arr[Clamp(State.Level("stamina") + 1, 1, #arr)]
end

function State.StaminaCarry()
    local arr = Config.STAFF.staminaCarry
    return arr[Clamp(State.Level("stamina") + 1, 1, #arr)]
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
    local nextLv = State.Level(id) + 1
    State.data.upgrades[id] = nextLv
    if (id == "cashier" or id == "barista") and nextLv == 1 then
        State.data.staffDuty = State.data.staffDuty or { cashier = true, barista = true }
        State.data.staffDuty[id] = true
    end
    Touch()
    return true
end

function State.CanUnlockZone(id)
    local z = Config.Find(Config.ZONES, id)
    if not z then return false, "无此区域" end
    if State.ZoneUnlocked(id) then return false, "已扩建" end
    if (State.data.coins or 0) < z.cost then return false, "金币不足" end
    return true, z
end

function State.UnlockZone(id)
    local ok, zOrMsg = State.CanUnlockZone(id)
    if not ok then return false, zOrMsg end
    local z = zOrMsg
    if not State.Spend(z.cost) then return false, "金币不足" end
    State.data.zones[id] = true
    Map.ApplyLayout(State.data.layout, State.data.zones)
    Touch()
    return true, z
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
    d.today.soldCount = (d.today.soldCount or 0) + 1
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
    return (t.sell or 0) + (t.rent or 0) + (t.drink or 0) + (t.seat or 0) + (t.order or 0) + (t.tip or 0)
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

-- ---------------------------------------------------------------- 书架与模式
function State.ShelfMode(i)
    local d = State.data
    local m = d and d.shelfMode and d.shelfMode[i]
    if m == "high" or m == "balanced" or m == "manual" then return m end
    return "high"
end

function State.SetShelfMode(i, mode)
    if State.StoreLevel() < 3 then return false, "3级解锁书架模式" end
    if mode ~= "high" and mode ~= "balanced" and mode ~= "manual" then return false, "无效模式" end
    State.data.shelfMode[i] = mode
    Touch()
    return true
end

function State.ShelfUnlocked(i)
    if i < 1 or i > SHELF_COUNT then return false end
    return Map.shelves and Map.shelves[i] ~= nil
end

function State.ShelfSlot(i, s)
    return State.data.shelves[i][s]
end

function State.ShelfCapacity()
    local arr = Config.SHELF_CAPS or { 4, 6, 8, 12 }
    return arr[Clamp(State.Level("shelfCap") + 1, 1, #arr)]
end

function State.ShelfEmptyCount(i)
    if not State.ShelfUnlocked(i) then return 0 end
    local n = 0
    local cap = State.ShelfCapacity()
    for s = 1, cap do
        if State.data.shelves[i][s] == "" then n = n + 1 end
    end
    return n
end

function State.TotalEmptySlots()
    local n = 0
    for i = 1, SHELF_COUNT do
        if State.ShelfUnlocked(i) then n = n + State.ShelfEmptyCount(i) end
    end
    return n
end

-- 店长可自动补货的空位数（跳过手动书架）
function State.AutoEmptySlots()
    local n = 0
    for i = 1, SHELF_COUNT do
        if State.ShelfUnlocked(i) and State.ShelfMode(i) ~= "manual" then
            n = n + State.ShelfEmptyCount(i)
        end
    end
    return n
end

function State.BooksOnShelves()
    local n = 0
    local cap = State.ShelfCapacity()
    for i = 1, SHELF_COUNT do
        if State.ShelfUnlocked(i) then
            for s = 1, cap do
                if State.data.shelves[i][s] ~= "" then n = n + 1 end
            end
        end
    end
    return n
end

function State.BooksOnCabinets()
    local d = State.data
    if not d or not d.cabinets then return 0 end
    local n = 0
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) and d.cabinets[i] and d.cabinets[i] ~= "" then
            n = n + 1
        end
    end
    return n
end

function State.BooksInStore()
    return State.BooksOnShelves() + State.BooksOnCabinets() + State.InvTotal()
end

function State.PlaceOnShelf(i, key, preferSlot)
    if not State.ShelfUnlocked(i) then return nil end
    if (State.data.inventory[key] or 0) <= 0 then return nil end
    local cap = State.ShelfCapacity()
    local shelf = State.data.shelves[i]
    local slot = nil
    if preferSlot and preferSlot <= cap and shelf[preferSlot] == "" then
        slot = preferSlot
    else
        for s = 1, cap do
            if shelf[s] == "" then slot = s break end
        end
    end
    if not slot then return nil end
    State.InvRemove(key)
    shelf[slot] = key
    Touch()
    return slot
end

function State.TakeDown(i, s)
    local shelf = State.data.shelves[i]
    local key = shelf[s]
    if key == "" then return nil end
    shelf[s] = ""
    State.InvAdd(key, 1)
    return key
end

-- 补满书架 i；mode = manual 且非 force 时跳过；maxTake 可限制每次店长搬运上限
function State.FillShelf(i, maxTake, force)
    if not State.ShelfUnlocked(i) then return 0 end
    local mode = State.ShelfMode(i)
    if mode == "manual" and not force then return 0 end
    local cap = State.ShelfCapacity()
    local limit = maxTake or cap
    local placed = 0
    local list = State.InvList()
    table.sort(list, function(a, b)
        local pa, pb = State.BookPrice(a.key), State.BookPrice(b.key)
        if pa ~= pb then return pa > pb end
        return a.key < b.key
    end)

    -- 均衡模式：优先挑书架上尚缺的品质
    local hasQ = {}
    if mode == "balanced" then
        for s = 1, cap do
            local k = State.data.shelves[i][s]
            if k ~= "" then
                local _, q = State.ParseKey(k)
                if q then hasQ[q] = true end
            end
        end
    end

    for s = 1, cap do
        if placed >= limit then break end
        if State.data.shelves[i][s] == "" then
            local chosenIdx = nil
            if mode == "balanced" then
                for idx, item in ipairs(list) do
                    if item.count > 0 and not hasQ[item.q] then
                        chosenIdx = idx
                        hasQ[item.q] = true
                        break
                    end
                end
            end
            if not chosenIdx then
                for idx, item in ipairs(list) do
                    if item.count > 0 then chosenIdx = idx break end
                end
            end
            if not chosenIdx then break end
            local item = list[chosenIdx]
            State.PlaceOnShelf(i, item.key, s)
            item.count = item.count - 1
            placed = placed + 1
        end
    end
    return placed
end

-- ---------------------------------------------------------------- 展柜（V4 典藏室）
function State.PlaceInCabinet(key, preferSlot)
    if not State.CabinetsUnlocked() then return nil, "请先购买并摆放「典藏展柜」" end
    local _, q = State.BookInfo(key)
    if not q or q.id < Config.Q_HARD then return nil, "展柜仅陈列精装及以上" end
    if (State.data.inventory[key] or 0) <= 0 then return nil, "库存不足" end
    local cabs = State.data.cabinets
    local slot = nil
    if preferSlot and State.CabinetSlotActive(preferSlot) and cabs[preferSlot] == "" then
        slot = preferSlot
    else
        for i = 1, CABINET_COUNT do
            if State.CabinetSlotActive(i) and cabs[i] == "" then slot = i break end
        end
    end
    if not slot then return nil, "展柜已满" end
    State.InvRemove(key)
    cabs[slot] = key
    Touch()
    return slot
end

function State.TakeFromCabinet(slot)
    local cabs = State.data.cabinets
    local key = cabs[slot]
    if not key or key == "" then return nil end
    cabs[slot] = ""
    State.InvAdd(key, 1)
    return key
end

function State.HasFreeCabinet()
    if not State.CabinetsUnlocked() then return false end
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) and State.data.cabinets[i] == "" then return true end
    end
    return false
end

-- ---------------------------------------------------------------- 顾客取书 / 放回
function State.TakeForCustomer(i, s, isCabinet)
    if isCabinet then
        local cabs = State.data.cabinets
        local key = cabs[i]
        if not key or key == "" then return nil end
        cabs[i] = ""
        Touch()
        return key
    end
    local shelf = State.data.shelves[i]
    local key = shelf[s]
    if key == "" then return nil end
    shelf[s] = ""
    Touch()
    return key
end

function State.ReturnBook(i, s, key, isCabinet)
    if isCabinet and i and State.CabinetSlotActive(i) and State.data.cabinets[i] == "" then
        State.data.cabinets[i] = key
        Touch()
    elseif not isCabinet and i and s and State.ShelfUnlocked(i) and State.data.shelves[i][s] == "" then
        State.data.shelves[i][s] = key
        Touch()
    else
        State.InvAdd(key, 1)
    end
end

-- ---------------------------------------------------------------- 售出 / 借阅
function State.SellBook(key, bonus, inCabinet)
    local price = State.BookPrice(key, inCabinet)
    if bonus and bonus > 0 then price = price * (1 + bonus) end
    local got = State.Earn(price, "sell")
    local d = State.data
    d.stats.sold = d.stats.sold + 1
    d.today.soldCount = (d.today.soldCount or 0) + 1
    local _, quality = State.BookInfo(key)
    if quality and quality.rep ~= 0 then State.AddRep(quality.rep) end
    return got, quality and quality.rep or 0
end

function State.RentBook(key, days)
    local fee = State.RentFee(key)
    local got = State.Earn(fee, "rent")
    local dur = math.max(1, math.floor(days or Config.RENT_DAYS))
    local d = State.data
    d.rentals[#d.rentals + 1] = { k = key, d = d.day + dur }
    d.stats.rented = d.stats.rented + 1
    d.today.rentedCount = (d.today.rentedCount or 0) + 1
    Touch()
    return got, dur
end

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

-- ---------------------------------------------------------------- 盲盒与保底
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

function State.BoxUnlocked(boxId)
    local box = Config.Find(Config.BOXES, boxId)
    if not box then return false end
    return State.StoreLevel() >= (box.unlockLv or 1)
end

function State.BoxPityRemaining(boxId)
    local box = Config.Find(Config.BOXES, boxId)
    if not box or not box.pity or not State.data then return nil end
    local cur = State.data.pity[boxId] or 0
    return math.max(1, box.pity - cur)
end

local TITLES_BY_TIER = { {}, {}, {}, {}, {} }
for _, ti in ipairs(Config.TITLES) do
    local tr = math.max(1, math.min(5, ti.tier or 1))
    local bucket = TITLES_BY_TIER[tr]
    bucket[#bucket + 1] = ti.id
end

local function RollTitleId(tierWeights)
    if type(tierWeights) == "table" then
        local sum = 0
        for i = 1, 5 do sum = sum + (tierWeights[i] or 0) end
        if sum > 0 then
            local r = math.random() * sum
            local acc = 0
            for i = 1, 5 do
                acc = acc + (tierWeights[i] or 0)
                if r <= acc and #TITLES_BY_TIER[i] > 0 then
                    local bucket = TITLES_BY_TIER[i]
                    return bucket[math.random(1, #bucket)]
                end
            end
        end
    end
    return math.random(1, #Config.TITLES)
end

function State.OpenBox(boxId)
    local box = Config.Find(Config.BOXES, boxId)
    if not box then return false, "无此盲盒" end
    if not State.BoxUnlocked(boxId) then return false, (box.unlockLv or 1) .. "级解锁" end
    if not State.Spend(box.cost) then return false, "金币不足" end
    local d = State.data
    d.stats.boxes = d.stats.boxes + 1
    local results = {}
    local pityQ = box.pityQ
    local hitPityQ = false
    local pityCur = d.pity[boxId] or 0
    for i = 1, box.count do
        local q = RollQuality(box.rates)
        if pityQ and i == box.count and not hitPityQ and (pityCur + 1) >= box.pity then
            q = pityQ
        end
        if pityQ and q >= pityQ then hitPityQ = true end
        local t = RollTitleId(box.tierWeights)
        local key = State.MakeKey(t, q)
        local isNew = not d.collection[key]
        d.collection[key] = true
        State.InvAdd(key, 1)
        results[i] = { key = key, isNew = isNew, t = t, q = q }
    end
    if box.pity then
        d.pity[boxId] = hitPityQ and 0 or (pityCur + 1)
    end
    Touch()
    return true, results
end

function State.CollectionCount()
    local n = 0
    for _ in pairs(State.data.collection) do n = n + 1 end
    return n, #Config.TITLES * #Config.QUALITIES
end

function State.MarkShowcaseSeen(tag)
    if not State.data or type(tag) ~= "string" then return end
    State.data.seenShowcase[tag] = true
    Touch()
end

function State.HasSeenShowcase(tag)
    return State.data and State.data.seenShowcase and State.data.seenShowcase[tag] == true
end

function State.AdvanceTutorial(expectedStep)
    local d = State.data
    if not d then return false end
    local cur = d.tutorialStep or 0
    if cur == expectedStep and cur < 3 then
        d.tutorialStep = cur + 1
        Touch()
        return true
    end
    return false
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
