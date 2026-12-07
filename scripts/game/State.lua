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
local CABINET_COUNT = 4    -- 典藏展柜最多 4 座
local TROPHY_CASE_COUNT = 2 -- 荣誉奖杯柜最多 2 座
local MERCH_RACK_COUNT = 2  -- 文创精品架最多 2 座
local MERCH_RACK_SLOTS = 6  -- 每座文创架 6 格
local SEAT_COUNT = 8       -- 阅读桌椅最多 4 组 × 2 席
local SLOTS_PER_SHELF = 4
local MAX_SLOTS_PER_SHELF = 12
local MAX_CAB_SLOTS = 8
State.SHELF_COUNT = SHELF_COUNT
State.CABINET_COUNT = CABINET_COUNT
State.TROPHY_CASE_COUNT = TROPHY_CASE_COUNT
State.MERCH_RACK_COUNT = MERCH_RACK_COUNT
State.MERCH_RACK_SLOTS = MERCH_RACK_SLOTS
State.SEAT_COUNT = SEAT_COUNT
State.SLOTS_PER_SHELF = SLOTS_PER_SHELF
State.MAX_SLOTS_PER_SHELF = MAX_SLOTS_PER_SHELF
State.MAX_CAB_SLOTS = MAX_CAB_SLOTS

State._tapNickname = nil
function State.SetTapNickname(name)
    if type(name) == "string" and name ~= "" then
        State._tapNickname = name
    end
end

function State.PlayerNickname()
    local d = State.data
    local custom = d and d.playerName
    if type(custom) == "string" and custom ~= "" then
        return custom
    end
    if type(State._tapNickname) == "string" and State._tapNickname ~= "" then
        return State._tapNickname
    end
    return "拾页店长"
end

function State.SetPlayerNickname(name)
    local d = State.data
    if not d then return false end
    if type(name) ~= "string" then name = "" end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    d.playerName = name
    State.Touch()
    return true
end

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

-- ---------------------------------------------------------------- 书店星级评定（1~5 星，三项指标齐备后主动升星）
local LEGACY_LV_XP = { 0, 500, 1500, 4000, 9000, 18000, 35000, 65000, 120000, 220000 }
local starProgCache = {
    curStar = 1, maxStar = #Config.LEVELS,
    curInfo = nil, nextInfo = nil,
    collect = 0, needCollect = 0, collectOk = true,
    decor = 0, needDecor = 0, decorOk = true,
    rep = 0, needRep = 0, repOk = true,
    metCount = 3, ready = false, frac = 1,
}

local function CalcLegacyLevel(xp)
    xp = tonumber(xp) or 0
    local lv = 1
    for i = 1, #LEGACY_LV_XP do
        if xp >= LEGACY_LV_XP[i] then lv = i end
    end
    return lv
end

function State.CalcLevel(_xp)
    return State.StoreLevel()
end

function State.StoreLevel()
    local d = State.data
    return Clamp((d and d.level) or 1, 1, #Config.LEVELS)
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

function State.StarProgress()
    local sp = starProgCache
    local lv = State.StoreLevel()
    local curInfo = Config.LEVELS[lv]
    local nxt = (lv < #Config.LEVELS) and Config.LEVELS[lv + 1] or nil
    local colN = State.CollectionCount()
    local decN = State.DecorScore()
    local repN = math.floor((State.data and State.data.rep) or 0)
    sp.curStar = lv
    sp.maxStar = #Config.LEVELS
    sp.curInfo = curInfo
    sp.nextInfo = nxt
    sp.collect = colN
    sp.decor = decN
    sp.rep = repN
    if nxt then
        local nc = nxt.needCollect or 0
        local nd = nxt.needDecor or 0
        local nr = nxt.needRep or 0
        local cOk = colN >= nc
        local dOk = decN >= nd
        local rOk = repN >= nr
        sp.needCollect = nc
        sp.needDecor = nd
        sp.needRep = nr
        sp.collectOk = cOk
        sp.decorOk = dOk
        sp.repOk = rOk
        sp.metCount = (cOk and 1 or 0) + (dOk and 1 or 0) + (rOk and 1 or 0)
        sp.ready = (cOk and dOk and rOk)
        local fc = (nc > 0) and Clamp(colN / nc, 0, 1) or 1
        local fd = (nd > 0) and Clamp(decN / nd, 0, 1) or 1
        local fr = (nr > 0) and Clamp(repN / nr, 0, 1) or 1
        sp.frac = (fc + fd + fr) / 3
    else
        sp.needCollect, sp.needDecor, sp.needRep = 0, 0, 0
        sp.collectOk, sp.decorOk, sp.repOk = true, true, true
        sp.metCount = 3
        sp.ready = false
        sp.frac = 1
    end
    return sp
end

function State.CanPromoteStar()
    local sp = State.StarProgress()
    if not sp.nextInfo then return false, nil, "已达五星满星" end
    if not sp.collectOk then return false, sp.nextInfo, "馆藏名著未达标" end
    if not sp.decorOk then return false, sp.nextInfo, "店铺氛围未达标" end
    if not sp.repOk then return false, sp.nextInfo, "顾客口碑未达标" end
    return true, sp.nextInfo
end

function State.PromoteStar()
    local ok, nxt, reason = State.CanPromoteStar()
    if not ok or not nxt then return false, reason end
    local d = State.data
    d.level = nxt.lv
    State.pendingLevelUp = d.level
    Touch()
    return true, nxt
end

function State.LevelProgress()
    local sp = State.StarProgress()
    return sp.frac, sp.metCount, 3
end

-- 星级已改为三指标达标后由玩家主动升星，不再随累计营收自动晋级
function State.SyncLevel()
    return false, State.StoreLevel()
end

-- ---------------------------------------------------------------- 缓存加成（随 State.version 懒算，零分配）
local bonusCache = {
    ver = -1,
    sell = 0, rent = 0, drink = 0, seat = 0, spawn = 0, patience = 0, order = 0, tip = 0,
    genreUnlocked = {},
    genreCounts = {},
    titleCounts = {},
    titleTotal = {},
    genreGoal = {},
    collected = 0,
    uniqueTitles = 0,
    uniqueRare = 0,
    totalEntries = #Config.TITLES * #Config.QUALITIES,
    bondUnlocked = {},
    bondRare = {},
    bondCounts = {},
    bondUnlockedTotal = 0,
    titleMsIdx = 0,
    rareMsIdx = 0,
    milestoneDesc = "收齐15部 售价+5%",
    trophySpawn = 0,
    trophyCount = 0,
    salonSpawn = 0,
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
local seenRareTitles = {}
function State.HasCollectedTitle(titleId)
    State.Bonuses()
    return seenTitles[titleId] == true
end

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
    bonusCache.seat, bonusCache.spawn, bonusCache.patience, bonusCache.order, bonusCache.tip = 0.0, 0.0, 0.0, 0.0, 0.0
    for g = 1, #Config.GENRES do
        bonusCache.genreUnlocked[g] = false
        bonusCache.genreCounts[g] = 0
        bonusCache.titleCounts[g] = 0
    end
    for i = 1, #Config.TITLES do
        seenTitles[i] = false
        seenRareTitles[i] = false
    end

    local totalCollected, uTitles, uRare = 0, 0, 0
    for k, v in pairs(d.collection) do
        if v == true then
            local t, q = State.ParseKey(k)
            local ti = t and Config.TITLES[t]
            if ti then
                totalCollected = totalCollected + 1
                bonusCache.genreCounts[ti.genre] = bonusCache.genreCounts[ti.genre] + 1
                if not seenTitles[t] then
                    seenTitles[t] = true
                    uTitles = uTitles + 1
                    bonusCache.titleCounts[ti.genre] = bonusCache.titleCounts[ti.genre] + 1
                end
                if q == Config.Q_RARE and not seenRareTitles[t] then
                    seenRareTitles[t] = true
                    uRare = uRare + 1
                end
            end
        end
    end
    bonusCache.collected = totalCollected
    bonusCache.uniqueTitles = uTitles
    bonusCache.uniqueRare = uRare

    for g, gb in pairs(Config.GENRE_BONUSES) do
        local goal = bonusCache.genreGoal[g] or (bonusCache.titleTotal[g] or 4)
        if bonusCache.titleCounts[g] >= goal then
            bonusCache.genreUnlocked[g] = true
            bonusCache[gb.id] = (bonusCache[gb.id] or 0) + gb.val
        end
    end

    -- 12 组公认名著套系羁绊
    local unlockedBonds = 0
    if Config.BOOK_BONDS then
        for bi, bd in ipairs(Config.BOOK_BONDS) do
            local cnt, rareCnt = 0, 0
            local need = #bd.ids
            for _, tid in ipairs(bd.ids) do
                if seenTitles[tid] then cnt = cnt + 1 end
                if seenRareTitles[tid] then rareCnt = rareCnt + 1 end
            end
            bonusCache.bondCounts[bi] = cnt
            local isOn = (cnt >= need)
            bonusCache.bondUnlocked[bi] = isOn
            bonusCache.bondRare[bi] = (rareCnt >= need)
            if isOn then
                unlockedBonds = unlockedBonds + 1
                if bd.buff then
                    for bKey, bVal in pairs(bd.buff) do
                        bonusCache[bKey] = (bonusCache[bKey] or 0) + bVal
                    end
                end
            end
        end
    end
    bonusCache.bondUnlockedTotal = unlockedBonds

    -- 双轨藏书里程碑：部数轨 + 孤本轨
    local bestTIdx, bestTM = 0, nil
    if Config.TITLE_MILESTONES then
        for idx, ms in ipairs(Config.TITLE_MILESTONES) do
            if uTitles >= ms.count then
                bestTIdx, bestTM = idx, ms
            end
        end
    end
    bonusCache.titleMsIdx = bestTIdx
    if bestTM then
        bonusCache.sell  = bonusCache.sell  + (bestTM.sell  or 0)
        bonusCache.rent  = bonusCache.rent  + (bestTM.rent  or 0)
        bonusCache.spawn = bonusCache.spawn + (bestTM.spawn or 0)
        bonusCache.tip   = bonusCache.tip   + (bestTM.tip   or 0)
    end

    local bestRIdx, bestRM = 0, nil
    if Config.RARE_MILESTONES then
        for idx, ms in ipairs(Config.RARE_MILESTONES) do
            if uRare >= ms.count then
                bestRIdx, bestRM = idx, ms
            end
        end
    end
    bonusCache.rareMsIdx = bestRIdx
    if bestRM then
        bonusCache.tip   = bonusCache.tip   + (bestRM.tip   or 0)
        bonusCache.spawn = bonusCache.spawn + (bestRM.spawn or 0)
        bonusCache.sell  = bonusCache.sell  + (bestRM.sell  or 0)
    end

    if bestTM then
        bonusCache.milestoneDesc = bestTM.title .. " · " .. bestTM.desc
    elseif bestRM then
        bonusCache.milestoneDesc = bestRM.title .. " · " .. bestRM.desc
    else
        bonusCache.milestoneDesc = "收齐15部 售价+5%"
    end

    local dec = State.ActiveDecor()
    if dec and dec.buff then
        for k, val in pairs(dec.buff) do
            bonusCache[k] = (bonusCache[k] or 0) + val
        end
    end

    -- 外出参赛奖杯加成（金/银/铜杯与奖牌提升全店客流，上限 +18%）
    local tSpawn = 0
    local trophies = d.trophies or {}
    for i = 1, #trophies do
        local tier = trophies[i] and trophies[i].tier
        if tier == "gold" then
            tSpawn = tSpawn + 0.03
        elseif tier == "silver" then
            tSpawn = tSpawn + 0.02
        elseif tier == "bronze" then
            tSpawn = tSpawn + 0.015
        else
            tSpawn = tSpawn + 0.01
        end
    end
    tSpawn = math.min(0.18, tSpawn)
    bonusCache.trophySpawn = tSpawn
    bonusCache.trophyCount = #trophies
    bonusCache.spawn = bonusCache.spawn + tSpawn
    if d.salon and d.salon.day == d.day and d.salon.themeId and not d.salon.skipped and not d.salon.settled then
        bonusCache.salonSpawn = 0.25
        bonusCache.spawn = bonusCache.spawn + 0.25
    else
        bonusCache.salonSpawn = 0
    end
    local dScore = State.DecorScore()
    local dBonus = math.min(0.25, dScore * 0.004)
    bonusCache.decorScore = dScore
    bonusCache.decorPct = math.floor(dBonus * 100 + 0.5)
    bonusCache.spawn = bonusCache.spawn + dBonus
    bonusCache.patience = bonusCache.patience + dBonus
    return bonusCache
end

function State.PriceTier()
    local d = State.data
    local t = d and tonumber(d.priceTier) or 2
    return Clamp(math.floor(t), 1, #Config.PRICE_TIERS)
end

function State.PriceTierDef()
    return Config.PRICE_TIERS[State.PriceTier()] or Config.PRICE_TIERS[2]
end

function State.SetPriceTier(tier)
    local d = State.data
    if not d then return false, nil end
    local id = Clamp(math.floor(tonumber(tier) or 2), 1, #Config.PRICE_TIERS)
    if d.priceTier == id then return true, Config.PRICE_TIERS[id] end
    d.priceTier = id
    Touch()
    return true, Config.PRICE_TIERS[id]
end

function State.BaseBookPrice(key, inCabinet)
    local title, quality = State.BookInfo(key)
    if not title then return 0 end
    local sellBonus = State.Bonuses().sell
    local cabMult = inCabinet and Config.CABINET_MULT or 1
    return math.floor(title.base * quality.mult * (1 + sellBonus) * cabMult + 0.5)
end

function State.BookPrice(key, inCabinet)
    local base = State.BaseBookPrice(key, inCabinet)
    if base <= 0 then return 0 end
    local mult = State.PriceTierDef().mult or 1
    return math.max(1, math.floor(base * mult + 0.5))
end

function State.RentFee(key)
    local title, quality = State.BookInfo(key)
    if not title then return 0 end
    local base = math.floor(title.base * quality.mult + 0.5)
    local rentBonus = State.Bonuses().rent
    local tierMult = State.PriceTierDef().mult or 1
    return math.max(Config.RENT_MIN, math.floor(base * Config.RENT_RATE * (1 + rentBonus) * tierMult + 0.5))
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
        shelfMarks = {},
        cabinets = {
            { "", "", "", "", "", "", "", "" },
            { "", "", "", "", "", "", "", "" },
            { "", "", "", "", "", "", "", "" },
            { "", "", "", "", "", "", "", "" },
        },
        shelfMode = {},
        rentals = {},
        bookLog = {},
        nextLogId = 1,
        upgrades = { menu = 0, cashier = 0, barista = 0, stamina = 0, sign = 0, shelfCap = 0, cabinetCap = 0 },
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
        mall = { day = 0, items = {} },
        decor = { owned = { classic = true }, active = "classic" },
        readNoticeVer = 0,
        redeemed = {},
        dayHistory = {},
        bestRev = 0,
        priceTier = 2,
        campaign = nil,
        serviceHist = {},
        pendingEvents = {},
        eventDayTriggered = false,
        eventTrafficCut = 0,
        playerName = "",
        trophies = {},
        merchInv = {},
        merchRacks = {
            { "", "", "", "", "", "" },
            { "", "", "", "", "", "" },
        },
        merchCol = {},
        outing = {
            playedDays = {},
            quizEd = 0,
            merchEd = 0,
            fairEd = 0,
            tickets = 0,
            ticketDay = 0,
            boughtTicketsDay = 0,
            boughtTicketsCnt = 0,
        },
        salon = {
            day = 0,
            themeId = nil,
            skipped = false,
            settled = false,
            seated = 0,
            chats = 0,
            totalHosted = 0,
            lastResult = nil,
        },
    }
    for i = 1, SHELF_COUNT do
        local slots = {}
        for s = 1, MAX_SLOTS_PER_SHELF do slots[s] = "" end
        d.shelves[i] = slots
        d.shelfMarks[i] = {}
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

    if type(tbl.shelfMarks) == "table" then
        for i = 1, SHELF_COUNT do
            local sm = tbl.shelfMarks[i] or tbl.shelfMarks[tostring(i)]
            if type(sm) == "table" then
                local dst = d.shelfMarks[i]
                for s = 1, MAX_SLOTS_PER_SHELF do
                    local m = sm[s] or sm[tostring(s)]
                    if type(m) == "table" and d.shelves[i][s] == "" and State.BookInfo(m.key)
                        and (m.status == "rented" or m.status == "sold" or m.status == "holding") then
                        dst[s] = {
                            status = m.status,
                            key = m.key,
                            rentalId = type(m.rentalId) == "number" and math.floor(m.rentalId) or nil,
                            who = type(m.who) == "string" and m.who or nil,
                            borrowDay = type(m.borrowDay) == "number" and math.floor(m.borrowDay) or nil,
                            dueDay = type(m.dueDay) == "number" and math.floor(m.dueDay) or nil,
                            days = type(m.days) == "number" and math.floor(m.days) or nil,
                            fee = type(m.fee) == "number" and math.floor(m.fee) or nil,
                            day = type(m.day) == "number" and math.floor(m.day) or nil,
                            price = type(m.price) == "number" and math.floor(m.price) or nil,
                        }
                    end
                end
            end
        end
    end

    if type(tbl.cabinets) == "table" then
        for i = 1, CABINET_COUNT do
            local src = tbl.cabinets[i]
            if type(src) == "string" and src ~= "" then
                local _, q = State.BookInfo(src)
                if q and q.id == Config.Q_RARE then
                    d.cabinets[i][1] = src
                elseif q then
                    d.inventory[src] = (d.inventory[src] or 0) + 1
                end
            elseif type(src) == "table" then
                for s = 1, MAX_CAB_SLOTS do
                    local k = src[s]
                    if type(k) == "string" and k ~= "" then
                        local _, q = State.BookInfo(k)
                        if q and q.id == Config.Q_RARE then
                            d.cabinets[i][s] = k
                        elseif q then
                            d.inventory[k] = (d.inventory[k] or 0) + 1
                        end
                    end
                end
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
                local due = math.floor(r.d)
                local dur = (type(r.days) == "number" and r.days >= 1) and math.floor(r.days) or (Config.RENT_DAYS or 2)
                local bDay = (type(r.borrowDay) == "number") and math.floor(r.borrowDay) or math.max(1, due - dur)
                d.rentals[#d.rentals + 1] = {
                    id = type(r.id) == "number" and math.floor(r.id) or nil,
                    k = r.k,
                    d = due,
                    borrowDay = bDay,
                    days = dur,
                    who = (type(r.who) == "string" and r.who ~= "") and r.who or "到店读者",
                    fee = (type(r.fee) == "number") and math.floor(r.fee) or State.RentFee(r.k),
                    shelfId = type(r.shelfId) == "number" and math.floor(r.shelfId) or nil,
                    slot = type(r.slot) == "number" and math.floor(r.slot) or nil,
                }
            end
        end
    end

    d.bookLog = {}
    d.nextLogId = math.max(1, int(tbl.nextLogId, 1))
    if type(tbl.bookLog) == "table" then
        for _, lg in ipairs(tbl.bookLog) do
            if type(lg) == "table" and State.BookInfo(lg.k) and (lg.act == "sell" or lg.act == "rent" or lg.act == "return") then
                local lid = int(lg.id, d.nextLogId)
                if lid >= d.nextLogId then d.nextLogId = lid + 1 end
                d.bookLog[#d.bookLog + 1] = {
                    id = lid,
                    act = lg.act,
                    k = lg.k,
                    day = math.max(1, int(lg.day, d.day)),
                    dueDay = lg.dueDay and math.floor(lg.dueDay) or nil,
                    days = lg.days and math.floor(lg.days) or nil,
                    who = (type(lg.who) == "string" and lg.who ~= "") and lg.who or "到店读者",
                    price = math.max(0, int(lg.price, 0)),
                    returned = lg.returned == true,
                    shelfId = type(lg.shelfId) == "number" and math.floor(lg.shelfId) or nil,
                    slot = type(lg.slot) == "number" and math.floor(lg.slot) or nil,
                }
                if #d.bookLog >= 120 then break end
            end
        end
    end

    if type(tbl.upgrades) == "table" then
        for _, up in ipairs(Config.UPGRADES) do
            if tbl.upgrades[up.id] ~= nil then
                d.upgrades[up.id] = Clamp(int(tbl.upgrades[up.id], 0), 0, #up.costs)
            end
        end
        if tbl.upgrades.cabinetCap ~= nil then
            d.upgrades.cabinetCap = Clamp(int(tbl.upgrades.cabinetCap, 0), 0, #(Config.CABINET_UPGRADE_COSTS or { 350, 900, 2200 }))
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
                local st = Map.StageBounds(Map.StageFromZones(d.zones))
                local cVal = math.floor(it.c)
                local rVal = math.floor(it.r)
                if srcVer < 5 and cVal < st.c0 then
                    cVal = cVal + (st.c0 - 0)
                end
                local cand = {
                    uid = uid, type = it.type,
                    c = cVal, r = rVal,
                    rot = (def and def.rotatable) and (int(it.rot, 0) % 2) or 0, bindId = bid,
                }
                if Map.ValidatePlacement(d.layout, d.zones, cand) then
                    d.layout[#d.layout + 1] = cand
                else
                    local fc, fr = Map.FindAutoSpot(d.layout, d.zones, it.type, cand.rot)
                    if fc then
                        cand.c, cand.r = fc, fr
                        d.layout[#d.layout + 1] = cand
                    else
                        d.furnitureBag[it.type] = (d.furnitureBag[it.type] or 0) + 1
                    end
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
                    else
                        local fc, fr = Map.FindAutoSpot(d.layout, d.zones, bp.type, cand.rot)
                        if fc then
                            cand.c, cand.r = fc, fr
                            d.layout[#d.layout + 1] = cand
                        end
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

    if srcVer < 6 then
        local oldLv = math.max(CalcLegacyLevel(d.stats.earned), Clamp(int(tbl.level, 1), 1, 10))
        d.level = Clamp(math.ceil(oldLv / 2), 1, #Config.LEVELS)
    else
        d.level = Clamp(int(tbl.level, 1), 1, #Config.LEVELS)
    end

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

    d.mall = { day = 0, items = {} }
    if type(tbl.mall) == "table" and type(tbl.mall.items) == "table" then
        d.mall.day = math.max(0, int(tbl.mall.day, 0))
        for _, mi in ipairs(tbl.mall.items) do
            if type(mi) == "table" and State.BookInfo(mi.key) and type(mi.price) == "number" and mi.price > 0 then
                local p = math.max(Config.MALL_MIN_PRICE or 50, math.floor(mi.price))
                local disc = int(mi.discount, 100)
                if disc >= 100 and p >= State.BaseBookPrice(mi.key) * 2 then
                    d.mall.items[#d.mall.items + 1] = {
                        key = mi.key,
                        price = p,
                        origPrice = p,
                        discount = 100,
                        bought = mi.bought == true,
                    }
                    if #d.mall.items >= (Config.MALL_SIZE or 6) then break end
                end
            end
        end
    end

    d.priceTier = Clamp(int(tbl.priceTier, 2), 1, #Config.PRICE_TIERS)
    if type(tbl.campaign) == "string" and Config.Find(Config.CAMPAIGNS, tbl.campaign) then
        d.campaign = tbl.campaign
    else
        d.campaign = nil
    end
    d.serviceHist = {}
    if type(tbl.serviceHist) == "table" then
        for _, v in ipairs(tbl.serviceHist) do
            if type(v) == "number" then
                d.serviceHist[#d.serviceHist + 1] = (v >= 0.5) and 1 or 0
                if #d.serviceHist >= 16 then break end
            end
        end
    end
    d.pendingEvents = {}
    if type(tbl.pendingEvents) == "table" then
        for _, ev in ipairs(tbl.pendingEvents) do
            if type(ev) == "table" and type(ev.kind) == "string" then
                d.pendingEvents[#d.pendingEvents + 1] = {
                    kind = ev.kind,
                    key = type(ev.key) == "string" and ev.key or nil,
                    who = type(ev.who) == "string" and ev.who or nil,
                    shelfId = tonumber(ev.shelfId),
                    slot = tonumber(ev.slot),
                    rentalId = tonumber(ev.rentalId),
                    day = int(ev.day, d.day),
                    basePrice = tonumber(ev.basePrice),
                }
                if #d.pendingEvents >= 5 then break end
            end
        end
    end
    d.eventDayTriggered = (tbl.eventDayTriggered == true)
    d.eventTrafficCut = Clamp(num(tbl.eventTrafficCut, 0), 0, 0.5)

    d.playerName = (type(tbl.playerName) == "string") and tbl.playerName or ""
    d.trophies = {}
    if type(tbl.trophies) == "table" then
        for _, tr in ipairs(tbl.trophies) do
            if type(tr) == "table" and type(tr.tier) == "string" then
                d.trophies[#d.trophies + 1] = {
                    id = int(tr.id, #d.trophies + 1),
                    edition = int(tr.edition, 1),
                    eventId = type(tr.eventId) == "string" and tr.eventId or "quiz",
                    eventName = (type(tr.eventName) == "string" and tr.eventName ~= "一站到底·书海争锋" and tr.eventName ~= "书海争锋") and tr.eventName or "金羽文会·万卷品答",
                    rank = int(tr.rank, 1),
                    tier = tr.tier,
                    correct = int(tr.correct, 0),
                    total = int(tr.total, 10),
                    score = int(tr.score, 0),
                    day = int(tr.day, d.day),
                    playerName = type(tr.playerName) == "string" and tr.playerName or "拾页店长",
                }
            end
        end
    end

    d.merchInv = {}
    if type(tbl.merchInv) == "table" then
        for k, n in pairs(tbl.merchInv) do
            if type(k) == "string" and k:match("^%d+:%d+$") and type(n) == "number" and n > 0 then
                d.merchInv[k] = math.floor(n)
            end
        end
    end

    if type(tbl.merchRacks) == "table" then
        for i = 1, MERCH_RACK_COUNT do
            local src = tbl.merchRacks[i] or tbl.merchRacks[tostring(i)]
            if type(src) == "table" then
                for s = 1, MERCH_RACK_SLOTS do
                    local k = src[s]
                    if type(k) == "string" and k:match("^%d+:%d+$") then
                        d.merchRacks[i][s] = k
                    end
                end
            end
        end
    end

    d.merchCol = {}
    if type(tbl.merchCol) == "table" then
        for k, v in pairs(tbl.merchCol) do
            if v == true and (type(k) == "string" or type(k) == "number") then
                d.merchCol[tostring(k)] = true
            end
        end
    end

    if type(tbl.outing) == "table" then
        local ot = tbl.outing
        d.outing.quizEd = math.max(0, int(ot.quizEd, 0))
        d.outing.merchEd = math.max(0, int(ot.merchEd, 0))
        d.outing.fairEd = math.max(0, int(ot.fairEd, 0))
        d.outing.tickets = math.max(0, int(ot.tickets, 0))
        d.outing.ticketDay = math.max(0, int(ot.ticketDay, 0))
        d.outing.boughtTicketsDay = math.max(0, int(ot.boughtTicketsDay, 0))
        d.outing.boughtTicketsCnt = math.max(0, int(ot.boughtTicketsCnt, 0))
        if type(ot.playedDays) == "table" then
            for dk, dv in pairs(ot.playedDays) do
                if dv == true then
                    d.outing.playedDays[tostring(dk)] = true
                end
            end
        end
    end
    if type(tbl.salon) == "table" then
        local sl = tbl.salon
        d.salon.day = math.max(0, int(sl.day, 0))
        d.salon.themeId = type(sl.themeId) == "string" and sl.themeId or nil
        d.salon.skipped = sl.skipped == true
        d.salon.settled = sl.settled == true
        d.salon.seated = math.max(0, int(sl.seated, 0))
        d.salon.chats = math.max(0, int(sl.chats, 0))
        d.salon.totalHosted = math.max(0, int(sl.totalHosted, 0))
        d.salon.lastResult = type(sl.lastResult) == "string" and sl.lastResult or nil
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
    local cabinets = {}
    for i = 1, CABINET_COUNT do
        local row = {}
        local src = d.cabinets and d.cabinets[i]
        if type(src) == "table" then
            for s = 1, MAX_CAB_SLOTS do row[s] = src[s] or "" end
        elseif type(src) == "string" then
            row[1] = src
            for s = 2, MAX_CAB_SLOTS do row[s] = "" end
        else
            for s = 1, MAX_CAB_SLOTS do row[s] = "" end
        end
        cabinets[i] = row
    end
    local shelfMode = {}
    for i, m in pairs(d.shelfMode or {}) do
        shelfMode[tostring(i)] = m
    end
    local shelfMarks = {}
    for i = 1, SHELF_COUNT do
        local src = d.shelfMarks and d.shelfMarks[i]
        if src then
            local dst = nil
            for s = 1, MAX_SLOTS_PER_SHELF do
                local m = src[s]
                if m then
                    dst = dst or {}
                    dst[tostring(s)] = {
                        status = m.status, key = m.key, rentalId = m.rentalId,
                        who = m.who, borrowDay = m.borrowDay, dueDay = m.dueDay,
                        days = m.days, fee = m.fee, day = m.day, price = m.price,
                    }
                end
            end
            if dst then shelfMarks[tostring(i)] = dst end
        end
    end
    local rentals = {}
    for i, r in ipairs(d.rentals) do
        rentals[i] = {
            id = r.id, k = r.k, d = r.d, borrowDay = r.borrowDay, days = r.days,
            who = r.who, fee = r.fee, shelfId = r.shelfId, slot = r.slot,
        }
    end
    local bookLog = {}
    for i, lg in ipairs(d.bookLog or {}) do
        bookLog[i] = {
            id = lg.id, act = lg.act, k = lg.k, day = lg.day,
            dueDay = lg.dueDay, days = lg.days, who = lg.who,
            price = lg.price, returned = lg.returned,
            shelfId = lg.shelfId, slot = lg.slot,
        }
    end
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
    local mallItems = {}
    for i, mi in ipairs(d.mall and d.mall.items or {}) do
        mallItems[i] = {
            key = mi.key, price = mi.price, origPrice = mi.origPrice,
            discount = mi.discount, bought = mi.bought == true,
        }
    end
    local trophies = {}
    for i, tr in ipairs(d.trophies or {}) do
        trophies[i] = {
            id = tr.id, edition = tr.edition, eventId = tr.eventId, eventName = tr.eventName,
            rank = tr.rank, tier = tr.tier, correct = tr.correct, total = tr.total,
            score = tr.score, day = tr.day, playerName = tr.playerName,
        }
    end
    local merchInv, merchCol, merchRacks = {}, {}, {}
    for k, n in pairs(d.merchInv or {}) do
        if n and n > 0 then merchInv[k] = n end
    end
    for k, v in pairs(d.merchCol or {}) do
        if v then merchCol[tostring(k)] = true end
    end
    for i = 1, MERCH_RACK_COUNT do
        local src = d.merchRacks and d.merchRacks[i]
        local row = {}
        for s = 1, MERCH_RACK_SLOTS do
            row[s] = (src and src[s]) or ""
        end
        merchRacks[i] = row
    end
    local playedDays = {}
    for dk, dv in pairs(d.outing and d.outing.playedDays or {}) do
        if dv then playedDays[tostring(dk)] = true end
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
        shelfMarks = shelfMarks,
        cabinets = cabinets,
        shelfMode = shelfMode,
        rentals = rentals,
        bookLog = bookLog,
        nextLogId = d.nextLogId or 1,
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
        mall = { day = d.mall and d.mall.day or 0, items = mallItems },
        decor = { owned = decorOwned, active = d.decor and d.decor.active or "classic" },
        readNoticeVer = d.readNoticeVer or 0,
        redeemed = redeemed,
        dayHistory = hist,
        bestRev = d.bestRev or 0,
        priceTier = d.priceTier or 2,
        campaign = d.campaign,
        serviceHist = d.serviceHist or {},
        pendingEvents = d.pendingEvents or {},
        eventDayTriggered = d.eventDayTriggered == true,
        eventTrafficCut = d.eventTrafficCut or 0,
        playerName = d.playerName or "",
        trophies = trophies,
        merchInv = merchInv,
        merchRacks = merchRacks,
        merchCol = merchCol,
        outing = {
            playedDays = playedDays,
            quizEd = d.outing and d.outing.quizEd or 0,
            merchEd = d.outing and d.outing.merchEd or 0,
            fairEd = d.outing and d.outing.fairEd or 0,
            tickets = d.outing and d.outing.tickets or 0,
            ticketDay = d.outing and d.outing.ticketDay or 0,
            boughtTicketsDay = d.outing and d.outing.boughtTicketsDay or 0,
            boughtTicketsCnt = d.outing and d.outing.boughtTicketsCnt or 0,
        },
        salon = {
            day = d.salon and d.salon.day or 0,
            themeId = d.salon and d.salon.themeId or nil,
            skipped = (d.salon and d.salon.skipped == true) or false,
            settled = (d.salon and d.salon.settled == true) or false,
            seated = d.salon and d.salon.seated or 0,
            chats = d.salon and d.salon.chats or 0,
            totalHosted = d.salon and d.salon.totalHosted or 0,
            lastResult = d.salon and d.salon.lastResult or nil,
        },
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
    d.serviceHist = d.serviceHist or {}
    d.serviceHist[#d.serviceHist + 1] = ok and 1 or 0
    if #d.serviceHist > 16 then
        table.remove(d.serviceHist, 1)
    end
    Touch()
end

function State.ServiceScore()
    local d = State.data
    local hist = d and d.serviceHist
    if not hist or #hist == 0 then return 0.85 end
    local sum = 0
    for i = 1, #hist do sum = sum + hist[i] end
    return sum / #hist
end

function State.ActiveCampaign()
    local d = State.data
    if not d or not d.campaign then return nil end
    return Config.Find(Config.CAMPAIGNS, d.campaign)
end

function State.StartCampaign(id)
    local d = State.data
    if not d then return false, "未开档" end
    if d.campaign then return false, "今日已举办推广活动" end
    local c = Config.Find(Config.CAMPAIGNS, id)
    if not c then return false, "无效活动" end
    if not State.Spend(c.cost) then return false, "金币不足" end
    d.campaign = id
    if (c.rep or 0) > 0 then
        State.AddRep(c.rep)
    end
    Touch()
    return true, c
end

local _tGenre = {}
local _tTitle = {}
local trafficCache = {
    ver = -1,
    day = -1,
    uniqueGenres = 0,
    uniqueTitles = 0,
    mBooks = 1,
    mService = 1,
    mDecor = 1,
    mPrice = 1,
    campBonus = 0,
    signBonus = 0,
    furnBoost = 0,
    eventCut = 1,
    totalMult = 1,
    interval = 8.4,
    multStr = "1.00x",
    booksStr = "1.00x",
    servStr = "85%",
    decorStr = "1.00x",
    priceStr = "1.00x",
    campStr = "未开",
}

local _tCabRare = {}
local cabRareCache = {
    ver = -1,
    total = 0,
    unique = 0,
    bookTrafficBonus = 0,
    tipChance = 0,
    tipMult = 1,
    tipBase = 12,
    summaryStr = "展孤本 0 本 · 打赏未激活",
    tipPctStr = "0%",
    trafficStr = "+0.00x",
}

function State.CabinetRareStats()
    local d = State.data
    if not d then return cabRareCache end
    if cabRareCache.ver == State.version then return cabRareCache end
    cabRareCache.ver = State.version

    for k in pairs(_tCabRare) do _tCabRare[k] = nil end
    local total, unique = 0, 0
    local cap = State.CabinetCapacity()
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) then
            for s = 1, cap do
                local k = State.CabinetSlot(i, s)
                if k and k ~= "" then
                    local ti, q = State.BookInfo(k)
                    if ti and q and q.id == Config.Q_RARE then
                        total = total + 1
                        if not _tCabRare[ti.id] then
                            _tCabRare[ti.id] = true
                            unique = unique + 1
                        end
                    end
                end
            end
        end
    end

    local bookBonus = math.min(0.55, unique * 0.06)
    local tipChance = (total > 0) and math.min(0.65, 0.12 + unique * 0.05) or 0
    local bn = State.Bonuses()
    local tipMult = State.CabinetTipMult() * (1 + (bn.tip or 0))
    local tipBase = (12 + unique * 6) * tipMult

    cabRareCache.total = total
    cabRareCache.unique = unique
    cabRareCache.bookTrafficBonus = bookBonus
    cabRareCache.tipChance = tipChance
    cabRareCache.tipMult = tipMult
    cabRareCache.tipBase = tipBase
    cabRareCache.tipPctStr = math.floor(tipChance * 100 + 0.5) .. "%"
    cabRareCache.trafficStr = "+" .. string.format("%.2f", bookBonus) .. "x"
    if total > 0 then
        cabRareCache.summaryStr = string.format("全馆展孤本 %d 本 · 赏率 %s · 书目 %s", total, cabRareCache.tipPctStr, cabRareCache.trafficStr)
    else
        cabRareCache.summaryStr = "放入 Q6 孤本即可激活客流与打赏加成"
    end
    return cabRareCache
end

function State.TrafficInfo()
    local d = State.data
    if not d then return trafficCache end
    if trafficCache.ver == State.version and trafficCache.day == d.day then
        return trafficCache
    end
    trafficCache.ver = State.version
    trafficCache.day = d.day

    for k in pairs(_tGenre) do _tGenre[k] = nil end
    for k in pairs(_tTitle) do _tTitle[k] = nil end
    local uGenres, uTitles = 0, 0
    local cap = State.ShelfCapacity()
    for i = 1, SHELF_COUNT do
        if State.ShelfUnlocked(i) and d.shelves and d.shelves[i] then
            for s = 1, cap do
                local k = d.shelves[i][s]
                if k and k ~= "" then
                    local ti = State.BookInfo(k)
                    if ti then
                        if not _tTitle[ti.id] then _tTitle[ti.id] = true; uTitles = uTitles + 1 end
                        if not _tGenre[ti.genre] then _tGenre[ti.genre] = true; uGenres = uGenres + 1 end
                    end
                end
            end
        end
    end
    local cabCap = State.CabinetCapacity()
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) then
            for s = 1, cabCap do
                local k = State.CabinetSlot(i, s)
                if k and k ~= "" then
                    local ti = State.BookInfo(k)
                    if ti then
                        if not _tTitle[ti.id] then _tTitle[ti.id] = true; uTitles = uTitles + 1 end
                        if not _tGenre[ti.genre] then _tGenre[ti.genre] = true; uGenres = uGenres + 1 end
                    end
                end
            end
        end
    end

    local rareStats = State.CabinetRareStats()
    local servScore = State.ServiceScore()
    local mBooks = Clamp(0.55 + uGenres * 0.10 + math.min(12, uTitles) * 0.021 + rareStats.bookTrafficBonus, 0.55, 1.85)
    local mService = Clamp(0.65 + servScore * 0.45
        + (State.CashierOnDuty() and 0.08 or 0)
        + (State.BaristaOnDuty() and 0.07 or 0), 0.65, 1.25)
    local decorThemeBonus = (d.decor and d.decor.active and d.decor.active ~= "classic") and 0.10 or 0
    local mDecor = Clamp(0.85 + math.min(0.35, State.DecorScore() * 0.004) + decorThemeBonus, 0.85, 1.30)
    local mPrice = State.PriceTierDef().traffic or 1.00
    local camp = State.ActiveCampaign()
    local campBonus = camp and (camp.traffic or 0) or 0
    local lv5 = (State.StoreLevel() >= 5) and Config.LV9_SPAWN_BONUS or 0
    local signBonus = Config.SIGN_FACTOR * State.Level("sign") + lv5
    local furnBoost = math.min(0.60, math.max(0, State.FurnitureUsed() - 3) * (Config.FURN_SPAWN_STEP or 0.05))
    local eventCut = Clamp(1 - (d.eventTrafficCut or 0), 0.50, 1.00)

    local totalMult = Clamp(
        mBooks * mService * mDecor * mPrice
        * (1 + campBonus + signBonus + (State.Bonuses().spawn or 0) + furnBoost)
        * eventCut,
        0.35, 3.80
    )
    local repBase = Config.SPAWN_BASE * (1 - (d.rep or 0) / 100 * Config.SPAWN_REP_CUT)
    local interval = Clamp(repBase / totalMult, 1.6, 16.0)

    trafficCache.uniqueGenres = uGenres
    trafficCache.uniqueTitles = uTitles
    trafficCache.mBooks = mBooks
    trafficCache.mService = mService
    trafficCache.mDecor = mDecor
    trafficCache.mPrice = mPrice
    trafficCache.campBonus = campBonus
    trafficCache.signBonus = signBonus
    trafficCache.furnBoost = furnBoost
    trafficCache.eventCut = eventCut
    trafficCache.totalMult = totalMult
    trafficCache.interval = interval
    trafficCache.multStr = string.format("%.2fx", totalMult)
    trafficCache.booksStr = string.format("%.2fx", mBooks)
    trafficCache.servStr = math.floor(servScore * 100 + 0.5) .. "%"
    trafficCache.decorStr = string.format("%.2fx", mDecor)
    trafficCache.priceStr = string.format("%.2fx", mPrice)
    trafficCache.campStr = (campBonus > 0) and ("+" .. math.floor(campBonus * 100 + 0.5) .. "%") or "未开"
    return trafficCache
end

function State.OfflineLimit()
    return (State.StoreLevel() >= 4) and Config.OFFLINE_CAP_LV7 or Config.OFFLINE_CAP_BASE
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

function State.ShopStage()
    return Map.StageFromZones(State.data and State.data.zones)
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

function State.CabinetCapacity()
    local caps = Config.CABINET_CAPS or { 2, 4, 6, 8 }
    return caps[Clamp(State.Level("cabinetCap") + 1, 1, #caps)]
end

function State.CabinetTipMult()
    local mults = Config.CABINET_TIP_MULTS or { 1.0, 1.25, 1.55, 2.0 }
    return mults[Clamp(State.Level("cabinetCap") + 1, 1, #mults)]
end

function State.CabinetUpgradeCost()
    local costs = Config.CABINET_UPGRADE_COSTS or { 350, 900, 2200 }
    return costs[State.Level("cabinetCap") + 1]
end

function State.UpgradeCabinet()
    local cost = State.CabinetUpgradeCost()
    if not cost then return false, "展柜已升至满级" end
    if not State.Spend(cost) then return false, "金币不足" end
    State.data.upgrades.cabinetCap = State.Level("cabinetCap") + 1
    Touch()
    return true
end

function State.CabinetSlot(cabId, slotIdx)
    local d = State.data
    local row = d and d.cabinets and d.cabinets[cabId]
    if type(row) == "string" then
        return (slotIdx == 1) and row or ""
    end
    return (type(row) == "table" and row[slotIdx]) or ""
end

function State.CabinetSlotActive(i)
    return Map.cabinets and Map.cabinets[i] ~= nil
end

function State.CabinetFilledCount(cabId)
    local cap = State.CabinetCapacity()
    local n = 0
    if cabId then
        if State.CabinetSlotActive(cabId) then
            for s = 1, cap do
                if State.CabinetSlot(cabId, s) ~= "" then n = n + 1 end
            end
        end
        return n
    end
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) then
            for s = 1, cap do
                if State.CabinetSlot(i, s) ~= "" then n = n + 1 end
            end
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

function State.GiftFurniture(typeId, n)
    local d = State.data
    if not d or not d.furnitureBag then return false end
    d.furnitureBag[typeId] = (d.furnitureBag[typeId] or 0) + (n or 1)
    Touch()
    return true
end

function State.HasTitleOnDisplayOrCollected(titleId)
    if State.HasCollectedTitle(titleId) then return true end
    local d = State.data
    if not d then return false end
    for i = 1, SHELF_COUNT do
        local sh = d.shelves and d.shelves[i]
        if sh then
            for s = 1, State.ShelfCapacity() do
                local t = State.ParseKey(sh[s])
                if t == titleId then return true end
            end
        end
    end
    for i = 1, CABINET_COUNT do
        local cab = d.cabinets and d.cabinets[i]
        if type(cab) == "table" then
            for s = 1, State.CabinetCapacity() do
                local t = State.ParseKey(cab[s])
                if t == titleId then return true end
            end
        end
    end
    return false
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
    local cap = SHELF_COUNT
    if typeId == "read_table" then
        cap = 4
    elseif typeId == "cabinet" then
        cap = CABINET_COUNT
    elseif typeId == "trophy_case" then
        cap = TROPHY_CASE_COUNT
    elseif typeId == "merch_rack" then
        cap = MERCH_RACK_COUNT
    end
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
    local needBind = (typeId == "shelf" or typeId == "book_table" or typeId == "read_table"
        or typeId == "cabinet" or typeId == "trophy_case" or typeId == "merch_rack")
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
        local cab = d.cabinets[it.bindId]
        if type(cab) == "table" then
            for s = 1, MAX_CAB_SLOTS do
                if cab[s] and cab[s] ~= "" then
                    State.InvAdd(cab[s], 1)
                    cab[s] = ""
                    returnedBooks = returnedBooks + 1
                end
            end
        elseif type(cab) == "string" and cab ~= "" then
            State.InvAdd(cab, 1)
            d.cabinets[it.bindId] = { "", "", "", "", "", "", "", "" }
            returnedBooks = returnedBooks + 1
        end
    elseif it.type == "merch_rack" and it.bindId then
        local rack = d.merchRacks and d.merchRacks[it.bindId]
        if type(rack) == "table" then
            for s = 1, MERCH_RACK_SLOTS do
                local mk = rack[s]
                if mk and mk ~= "" then
                    d.merchInv[mk] = (d.merchInv[mk] or 0) + 1
                    rack[s] = ""
                    returnedBooks = returnedBooks + 1
                end
            end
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
    local prevId = nil
    for i, zid in ipairs(Map.STAGE_ORDER) do
        if zid == id then
            prevId = (i > 1) and Map.STAGE_ORDER[i - 1] or nil
            break
        end
    end
    if prevId and not State.ZoneUnlocked(prevId) then
        return false, "需先扩建上一阶"
    end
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
    if State.StoreLevel() < 2 then return false, "2星解锁书架模式" end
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
    return State.CabinetFilledCount()
end

function State.BooksInStore()
    return State.BooksOnShelves() + State.BooksOnCabinets() + State.InvTotal()
end

function State.ShelfMark(i, s)
    local marks = State.data and State.data.shelfMarks and State.data.shelfMarks[i]
    return marks and marks[s] or nil
end

function State.PlaceOnShelf(i, key, preferSlot)
    if not State.ShelfUnlocked(i) then return nil end
    if (State.data.inventory[key] or 0) <= 0 then return nil end
    local cap = State.ShelfCapacity()
    local shelf = State.data.shelves[i]
    local marks = State.data.shelfMarks and State.data.shelfMarks[i]
    local slot = nil
    if preferSlot and preferSlot <= cap and shelf[preferSlot] == "" then
        slot = preferSlot
    else
        -- 优先挑彻底空位，其次“已买走”留痕位，再次“已借走”留痕位，绝不抢占“结账中”
        for s = 1, cap do
            if shelf[s] == "" and not (marks and marks[s]) then slot = s break end
        end
        if not slot then
            for s = 1, cap do
                local m = marks and marks[s]
                if shelf[s] == "" and m and m.status == "sold" then slot = s break end
            end
        end
        if not slot then
            for s = 1, cap do
                local m = marks and marks[s]
                if shelf[s] == "" and m and m.status == "rented" then slot = s break end
            end
        end
    end
    if not slot then return nil end
    State.InvRemove(key)
    shelf[slot] = key
    if marks then marks[slot] = nil end
    Touch()
    return slot
end

function State.TakeDown(i, s)
    local shelf = State.data.shelves[i]
    local key = shelf[s]
    if key == "" then return nil end
    shelf[s] = ""
    if State.data.shelfMarks and State.data.shelfMarks[i] then
        State.data.shelfMarks[i][s] = nil
    end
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

    local function FillOneSlot(s)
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
        if not chosenIdx then return false end
        local item = list[chosenIdx]
        State.PlaceOnShelf(i, item.key, s)
        item.count = item.count - 1
        placed = placed + 1
        return true
    end

    local marks = State.data.shelfMarks and State.data.shelfMarks[i]
    for pass = 1, 3 do
        if placed >= limit then break end
        for s = 1, cap do
            if placed >= limit then break end
            if State.data.shelves[i][s] == "" then
                local m = marks and marks[s]
                local match = (pass == 1 and not m)
                    or (pass == 2 and m and m.status == "sold")
                    or (pass == 3 and m and m.status == "rented")
                if match then
                    if not FillOneSlot(s) then return placed end
                end
            end
        end
    end
    return placed
end

-- ---------------------------------------------------------------- 展柜（V20 孤本永展：不卖不借，升客流书目并触发瞻仰打赏）
local function EnsureCabRow(cabId)
    local cabs = State.data.cabinets
    local row = cabs[cabId]
    if type(row) ~= "table" then
        local prev = (type(row) == "string") and row or ""
        row = { prev, "", "", "", "", "", "", "" }
        cabs[cabId] = row
    end
    return row
end

function State.PlaceInCabinet(key, preferCab, preferSlot)
    if not State.CabinetsUnlocked() then return nil, "请先购买并摆放「典藏展柜」" end
    local _, q = State.BookInfo(key)
    if not q or q.id < Config.Q_RARE then return nil, "展柜仅限陈列孤本" end
    if (State.data.inventory[key] or 0) <= 0 then return nil, "库存不足" end
    local cap = State.CabinetCapacity()
    local targetCab, targetSlot = nil, nil
    if preferCab and State.CabinetSlotActive(preferCab) then
        local row = EnsureCabRow(preferCab)
        if preferSlot and preferSlot >= 1 and preferSlot <= cap and (row[preferSlot] or "") == "" then
            targetCab, targetSlot = preferCab, preferSlot
        else
            for s = 1, cap do
                if (row[s] or "") == "" then targetCab, targetSlot = preferCab, s break end
            end
        end
    end
    if not targetCab then
        for i = 1, CABINET_COUNT do
            if State.CabinetSlotActive(i) then
                local row = EnsureCabRow(i)
                for s = 1, cap do
                    if (row[s] or "") == "" then targetCab, targetSlot = i, s break end
                end
                if targetCab then break end
            end
        end
    end
    if not targetCab then return nil, "展柜席位已满，可点击升级扩容" end
    State.InvRemove(key)
    EnsureCabRow(targetCab)[targetSlot] = key
    Touch()
    return targetCab, targetSlot
end

function State.TakeFromCabinet(cabId, slotIdx)
    slotIdx = slotIdx or 1
    local key = State.CabinetSlot(cabId, slotIdx)
    if not key or key == "" then return nil end
    EnsureCabRow(cabId)[slotIdx] = ""
    State.InvAdd(key, 1)
    Touch()
    return key
end

function State.HasFreeCabinet()
    if not State.CabinetsUnlocked() then return false end
    local cap = State.CabinetCapacity()
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) then
            for s = 1, cap do
                if State.CabinetSlot(i, s) == "" then return true end
            end
        end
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
    local marks = State.data.shelfMarks and State.data.shelfMarks[i]
    if marks then
        marks[s] = { status = "holding", key = key }
    end
    Touch()
    return key
end

function State.ReturnBook(i, s, key, isCabinet)
    if isCabinet and i and State.CabinetSlotActive(i) and State.data.cabinets[i] == "" then
        State.data.cabinets[i] = key
        Touch()
    elseif not isCabinet and i and s and State.ShelfUnlocked(i) and State.data.shelves[i][s] == "" then
        State.data.shelves[i][s] = key
        local marks = State.data.shelfMarks and State.data.shelfMarks[i]
        if marks and marks[s] and marks[s].status == "holding" then
            marks[s] = nil
        end
        Touch()
    else
        if not isCabinet and i and s and State.data.shelfMarks and State.data.shelfMarks[i] then
            local m = State.data.shelfMarks[i][s]
            if m and m.status == "holding" then
                State.data.shelfMarks[i][s] = nil
            end
        end
        State.InvAdd(key, 1)
    end
end

-- ---------------------------------------------------------------- 售出 / 借阅 / 图书管理员流通台账
local function PushBookLog(entry)
    local d = State.data
    if not d then return nil end
    d.bookLog = d.bookLog or {}
    local id = d.nextLogId or 1
    d.nextLogId = id + 1
    entry.id = id
    table.insert(d.bookLog, 1, entry)
    while #d.bookLog > 120 do table.remove(d.bookLog) end
    return id
end

function State.SellBook(key, bonus, inCabinet, buyerName, shelfId, slot)
    local price = State.BookPrice(key, inCabinet)
    if bonus and bonus > 0 then price = price * (1 + bonus) end
    local got = State.Earn(price, "sell")
    local d = State.data
    local who = (type(buyerName) == "string" and buyerName ~= "") and buyerName or "到店顾客"
    d.stats.sold = d.stats.sold + 1
    d.today.soldCount = (d.today.soldCount or 0) + 1
    PushBookLog({
        act = "sell",
        k = key,
        day = d.day,
        who = who,
        price = got,
        shelfId = (not inCabinet) and shelfId or nil,
        slot = (not inCabinet) and slot or nil,
    })
    if not inCabinet and shelfId and slot and d.shelves[shelfId] and d.shelves[shelfId][slot] == "" then
        d.shelfMarks = d.shelfMarks or {}
        d.shelfMarks[shelfId] = d.shelfMarks[shelfId] or {}
        d.shelfMarks[shelfId][slot] = {
            status = "sold",
            key = key,
            day = d.day,
            who = who,
            price = got,
        }
    end
    local _, quality = State.BookInfo(key)
    if quality and quality.rep ~= 0 then State.AddRep(quality.rep) end
    Touch()
    return got, quality and quality.rep or 0
end

function State.RentBook(key, days, borrowerName, shelfId, slot)
    local fee = State.RentFee(key)
    local got = State.Earn(fee, "rent")
    local dur = math.max(1, math.floor(days or Config.RENT_DAYS))
    local d = State.data
    local who = (type(borrowerName) == "string" and borrowerName ~= "") and borrowerName or "到店读者"
    local logId = PushBookLog({
        act = "rent",
        k = key,
        day = d.day,
        dueDay = d.day + dur,
        days = dur,
        who = who,
        price = got,
        returned = false,
        shelfId = shelfId,
        slot = slot,
    })
    d.rentals[#d.rentals + 1] = {
        id = logId,
        k = key,
        d = d.day + dur,
        borrowDay = d.day,
        days = dur,
        who = who,
        fee = got,
        shelfId = shelfId,
        slot = slot,
    }
    if shelfId and slot and d.shelves[shelfId] and d.shelves[shelfId][slot] == "" then
        d.shelfMarks = d.shelfMarks or {}
        d.shelfMarks[shelfId] = d.shelfMarks[shelfId] or {}
        d.shelfMarks[shelfId][slot] = {
            status = "rented",
            key = key,
            rentalId = logId,
            who = who,
            borrowDay = d.day,
            dueDay = d.day + dur,
            days = dur,
            fee = got,
        }
    end
    d.stats.rented = d.stats.rented + 1
    d.today.rentedCount = (d.today.rentedCount or 0) + 1
    Touch()
    return got, dur
end

local eventRollerFn = nil
function State.SetEventRoller(fn)
    eventRollerFn = fn
end

function State.ClearRentalMark(shelfId, slot, rentalId, key)
    local d = State.data
    if not d then return end
    if shelfId and slot and d.shelfMarks and d.shelfMarks[shelfId] then
        local m = d.shelfMarks[shelfId][slot]
        if m and m.status == "rented" and (m.rentalId == rentalId or m.key == key) then
            d.shelfMarks[shelfId][slot] = nil
        end
    end
    if rentalId and d.bookLog then
        for _, lg in ipairs(d.bookLog) do
            if lg.id == rentalId then
                lg.returned = true
                break
            end
        end
    end
end

function State.RestoreBookFromRental(key, shelfId, slot, rentalId, who)
    local d = State.data
    if not d or not key then return end
    local cap = State.ShelfCapacity()
    State.ClearRentalMark(shelfId, slot, rentalId, key)
    if shelfId and slot and slot <= cap and State.ShelfUnlocked(shelfId)
        and d.shelves[shelfId][slot] == ""
        and not (d.shelfMarks and d.shelfMarks[shelfId] and d.shelfMarks[shelfId][slot]) then
        d.shelves[shelfId][slot] = key
    else
        State.InvAdd(key, 1)
    end
    PushBookLog({
        act = "return",
        k = key,
        day = d.day,
        who = (who and who ~= "") and who or "到店读者",
        price = 0,
        shelfId = shelfId,
        slot = slot,
    })
    Touch()
end

function State.ExtendRental(ev, extraDays)
    local d = State.data
    if not d or not ev or not ev.key then return end
    d.rentals = d.rentals or {}
    d.rentals[#d.rentals + 1] = {
        id = ev.rentalId,
        k = ev.key,
        d = (d.day or 1) + (extraDays or 1),
        shelfId = ev.shelfId,
        slot = ev.slot,
        who = ev.who,
    }
    Touch()
end

function State.ProcessReturns(allowEvents)
    local d = State.data
    local kept, n = {}, 0
    local rolledEvent = false
    for _, r in ipairs(d.rentals) do
        if r.d <= d.day then
            if allowEvents ~= false and eventRollerFn and not rolledEvent and d.day >= 2 and eventRollerFn(r, d.day) then
                rolledEvent = true
            else
                State.RestoreBookFromRental(r.k, r.shelfId, r.slot, r.id, r.who)
                n = n + 1
            end
        else
            kept[#kept + 1] = r
        end
    end
    d.rentals = kept
    Touch()
    return n
end

-- 查询某书架虽被补货占用原槽位、但仍处于“已借走”或“今日已买走”的流转记录
function State.ShelfDisplacedMarks(shelfId, out)
    out = out or {}
    for i = #out, 1, -1 do out[i] = nil end
    local d = State.data
    if not d then return out end
    local cap = State.ShelfCapacity()
    local marks = d.shelfMarks and d.shelfMarks[shelfId]
    local shownRental = {}
    if marks then
        for s = 1, cap do
            local m = marks[s]
            if m and m.status == "rented" and m.rentalId then
                shownRental[m.rentalId] = true
            end
        end
    end
    for _, r in ipairs(d.rentals or {}) do
        if r.shelfId == shelfId and not (r.id and shownRental[r.id]) and State.BookInfo(r.k) then
            local rem = math.max(1, (r.d or d.day) - d.day)
            local bDay = r.borrowDay or math.max(1, (r.d or d.day) - (r.days or 2))
            out[#out + 1] = {
                status = "rented",
                key = r.k,
                rentalId = r.id,
                who = r.who or "到店读者",
                borrowDay = bDay,
                dueDay = r.d or (d.day + rem),
                days = r.days or 2,
                fee = r.fee or State.RentFee(r.k),
            }
        end
    end
    for _, lg in ipairs(d.bookLog or {}) do
        if lg.act == "sell" and lg.day == d.day and lg.shelfId == shelfId and State.BookInfo(lg.k) then
            local slotMark = marks and lg.slot and marks[lg.slot]
            local alreadyOnSlot = slotMark and slotMark.status == "sold" and slotMark.key == lg.k and slotMark.day == lg.day
            if not alreadyOnSlot then
                out[#out + 1] = {
                    status = "sold",
                    key = lg.k,
                    who = lg.who or "到店顾客",
                    day = lg.day,
                    price = lg.price or 0,
                }
            end
        end
    end
    return out
end

function State.ShelfRowSlot(slotIdx)
    slotIdx = math.max(1, math.floor(slotIdx or 1))
    local row = (slotIdx - 1) // 4 + 1
    local col = (slotIdx - 1) % 4 + 1
    return row, col
end

local function FillSnapshotEntry(out, idx, item)
    out[idx] = item
    return item
end

function State.BuildLibrarySnapshot(out)
    local d = State.data
    out = out or {}
    local counts = out.counts or {}
    counts.onShelf = 0
    counts.onCabinet = 0
    counts.inStock = 0
    counts.rented = 0
    counts.sold = 0
    counts.totalActive = 0
    out.counts = counts

    local entries = out.entries or {}
    for i = #entries, 1, -1 do entries[i] = nil end
    out.entries = entries

    local logs = out.logs or {}
    for i = #logs, 1, -1 do logs[i] = nil end
    out.logs = logs

    if not d then return out end
    local cap = State.ShelfCapacity()

    -- 1. 在架图书（精确到书架号 + 第几排第几位）
    for i = 1, SHELF_COUNT do
        if State.ShelfUnlocked(i) and d.shelves and d.shelves[i] then
            for s = 1, cap do
                local key = d.shelves[i][s]
                if key and key ~= "" and State.BookInfo(key) then
                    local row, col = State.ShelfRowSlot(s)
                    counts.onShelf = counts.onShelf + 1
                    FillSnapshotEntry(entries, #entries + 1, {
                        status = "shelf",
                        key = key,
                        shelfId = i,
                        slot = s,
                        row = row,
                        col = col,
                        count = 1,
                        locText = "书架 " .. i .. " · 第" .. row .. "排第" .. col .. "位",
                        shortLoc = "架" .. i .. "·" .. row .. "排",
                    })
                end
            end
        end
    end

    -- 2. 典藏展柜陈列
    for i = 1, CABINET_COUNT do
        if State.CabinetSlotActive(i) and d.cabinets and d.cabinets[i] and d.cabinets[i] ~= "" then
            local key = d.cabinets[i]
            if State.BookInfo(key) then
                counts.onCabinet = counts.onCabinet + 1
                counts.onShelf = counts.onShelf + 1
                FillSnapshotEntry(entries, #entries + 1, {
                    status = "shelf",
                    key = key,
                    cabinetId = i,
                    count = 1,
                    locText = "典藏展柜 · 第" .. i .. "席",
                    shortLoc = "展柜" .. i,
                })
            end
        end
    end

    -- 3. 仓库库存（待上架）
    local invTmp = {}
    State.InvList(invTmp)
    for _, it in ipairs(invTmp) do
        counts.inStock = counts.inStock + (it.count or 1)
        FillSnapshotEntry(entries, #entries + 1, {
            status = "stock",
            key = it.key,
            count = it.count or 1,
            locText = "仓库待上架（共 " .. (it.count or 1) .. " 本）",
            shortLoc = (it.count or 1) > 1 and ("在库×" .. it.count) or "仓库在库",
        })
    end

    -- 4. 当前外借中（含借阅人、借出日、精确归还日与剩余天数，归还前始终保留）
    for _, r in ipairs(d.rentals or {}) do
        if State.BookInfo(r.k) then
            local dueDay = r.d or (d.day + 1)
            local rem = math.max(1, dueDay - d.day)
            local bDay = r.borrowDay or math.max(1, dueDay - (r.days or 2))
            local who = (r.who and r.who ~= "") and r.who or "到店读者"
            counts.rented = counts.rented + 1
            FillSnapshotEntry(entries, #entries + 1, {
                status = "rented",
                key = r.k,
                who = who,
                shelfId = r.shelfId,
                slot = r.slot,
                borrowDay = bDay,
                dueDay = dueDay,
                remDays = rem,
                fee = r.fee or State.RentFee(r.k),
                count = 1,
                locText = who .. " · 第" .. dueDay .. "天归还（余 " .. rem .. " 天）",
                shortLoc = "第" .. dueDay .. "天还",
            })
        end
    end

    -- 5. 借售流通档案（tab 2 保留全部流水；tab 1 全览仅保留今日已买走，隔夜自动清除）
    for _, lg in ipairs(d.bookLog or {}) do
        if State.BookInfo(lg.k) then
            local who = (lg.who and lg.who ~= "") and lg.who or "到店顾客"
            local detailTxt
            if lg.act == "sell" then
                detailTxt = "第" .. lg.day .. "天 · " .. who .. " 以 ¥" .. (lg.price or 0) .. " 购走"
                if lg.day == d.day then
                    counts.sold = counts.sold + 1
                    FillSnapshotEntry(entries, #entries + 1, {
                        status = "sold",
                        key = lg.k,
                        who = who,
                        day = lg.day,
                        shelfId = lg.shelfId,
                        slot = lg.slot,
                        price = lg.price or 0,
                        count = 1,
                        locText = "今日 " .. who .. " ¥" .. (lg.price or 0) .. " 购走（隔夜清除）",
                        shortLoc = "今日已买",
                    })
                end
            elseif lg.act == "rent" then
                local stTag = lg.returned and "已按期归还" or ("第" .. (lg.dueDay or (lg.day + 2)) .. "天归还")
                detailTxt = "第" .. lg.day .. "天 · " .. who .. " 借走（押金¥" .. (lg.price or 0) .. " · " .. stTag .. "）"
            else
                detailTxt = "第" .. lg.day .. "天 · " .. who .. " 已归还入库"
            end
            logs[#logs + 1] = {
                id = lg.id,
                act = lg.act,
                key = lg.k,
                day = lg.day,
                who = who,
                price = lg.price or 0,
                returned = lg.returned == true,
                detailText = detailTxt,
            }
        end
    end

    counts.totalActive = counts.onShelf + counts.inStock + counts.rented
    return out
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

function State.OpenBox(boxId, pullCount)
    local box = Config.Find(Config.BOXES, boxId)
    if not box then return false, "无此盲盒" end
    if not State.BoxUnlocked(boxId) then return false, (box.unlockLv or 1) .. "星解锁" end
    pullCount = (pullCount == 10) and 10 or 1
    local cost = (pullCount == 10) and (box.cost10 or box.cost * 10) or box.cost
    if not State.Spend(cost) then return false, "金币不足" end
    local d = State.data
    d.stats.boxes = d.stats.boxes + pullCount
    local results = {}
    local pityQ = box.pityQ
    local pityCur = d.pity[boxId] or 0
    for i = 1, pullCount do
        local q = RollQuality(box.rates)
        if pityQ and (pityCur + 1) >= box.pity then
            q = pityQ
        end
        if box.pity then
            pityCur = (pityQ and q >= pityQ) and 0 or (pityCur + 1)
        end
        local t = RollTitleId(box.tierWeights)
        local key = State.MakeKey(t, q)
        local isNew = not d.collection[key]
        d.collection[key] = true
        State.InvAdd(key, 1)
        results[i] = { key = key, isNew = isNew, t = t, q = q }
    end
    if box.pity then
        d.pity[boxId] = pityCur
    end
    Touch()
    return true, results
end

-- ---------------------------------------------------------------- 每日书市直购商城
local MALL_Q_WEIGHTS = {
    { 0, 32, 68, 0,  0,  0 },  -- 1星：二手/平装为主
    { 0, 18, 52, 30, 0,  0 },  -- 2星：开放精装
    { 0, 8,  42, 38, 12, 0 },  -- 3星：开放签名
    { 0, 0,  32, 46, 18, 4 },  -- 4星：含孤本
    { 0, 0,  22, 46, 24, 8 },  -- 5星：高阶珍本云集
}

function State.MallPrice(key, mult)
    local base = State.BaseBookPrice(key)
    local _, q = State.BookInfo(key)
    local qMult = (Config.MALL_MARKUP_BY_Q and q and Config.MALL_MARKUP_BY_Q[q.id]) or 3.0
    local k = mult or qMult
    return math.max(Config.MALL_MIN_PRICE or 50, math.floor(base * k + 0.5))
end

local function RollMallQuality(starLv)
    local w = MALL_Q_WEIGHTS[Clamp(starLv or 1, 1, #MALL_Q_WEIGHTS)]
    local tot = 0
    for q = 1, #w do tot = tot + w[q] end
    local r = math.random() * tot
    for q = 1, #w do
        if w[q] > 0 then
            if r < w[q] then return q end
            r = r - w[q]
        end
    end
    return 3
end

local function GenerateMallForDay(d)
    d = d or State.data
    if not d then return {} end
    local star = Clamp(d.level or 1, 1, #Config.LEVELS)
    local n = Config.MALL_SIZE or 6
    local items, usedKeys = {}, {}
    local genrePool = { 1, 2, 3, 4, 5, math.random(1, #Config.GENRES) }
    local col = d.collection or {}
    for idx = 1, n do
        local gid = genrePool[idx]
        local cands = {}
        for _, ti in ipairs(Config.TITLES) do
            if ti.genre == gid then cands[#cands + 1] = ti end
        end
        local key
        local preferNew = (idx <= 2)
        for attempt = 1, (preferNew and 24 or 12) do
            local ti = cands[math.random(1, #cands)]
            local q = RollMallQuality(star)
            local cand = State.MakeKey(ti.id, q)
            if not usedKeys[cand] and (not preferNew or attempt > 18 or not col[cand]) then
                key = cand
                break
            end
        end
        key = key or State.MakeKey(cands[1].id, 3)
        usedKeys[key] = true
        local price = State.MallPrice(key)
        items[idx] = {
            key = key,
            price = price,
            origPrice = price,
            discount = 100,
            bought = false,
        }
    end
    d.mall = { day = d.day or 1, items = items }
    return items
end

function State.EnsureMall()
    local d = State.data
    if not d then return {} end
    if not d.mall or d.mall.day ~= d.day or type(d.mall.items) ~= "table" or #d.mall.items == 0 then
        local items = GenerateMallForDay(d)
        Touch()
        return items
    end
    return d.mall.items
end

function State.RefreshMall(free)
    local d = State.data
    if not d then return false, "未初始化" end
    if not free then
        local cost = Config.MALL_REFRESH_COST or 30
        if not State.Spend(cost) then return false, "金币不足" end
    end
    local items = GenerateMallForDay(d)
    Touch()
    return true, items
end

function State.BuyMallItem(idx)
    local items = State.EnsureMall()
    local item = items and items[idx]
    if not item then return false, "无此商品" end
    if item.bought then return false, "今日已购" end
    if not State.Spend(item.price) then return false, "金币不足" end
    local d = State.data
    item.bought = true
    local isNew = not d.collection[item.key]
    d.collection[item.key] = true
    State.InvAdd(item.key, 1)
    Touch()
    return true, item, isNew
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
    d.campaign = nil
    d.eventDayTriggered = false
    d.eventTrafficCut = 0
    d.today = EmptyToday(d.rep)
    -- 隔夜自动清除书架上的“已买走”与临时“结账中”印记；“已借走”始终保留直至归还日
    if d.shelfMarks then
        for i = 1, SHELF_COUNT do
            local sm = d.shelfMarks[i]
            if sm then
                for s = 1, MAX_SLOTS_PER_SHELF do
                    local m = sm[s]
                    if m and m.status ~= "rented" then sm[s] = nil end
                end
            end
        end
    end
    local returned = State.ProcessReturns()
    State.GenerateOrders()
    GenerateMallForDay(d)
    Touch()
    return returned
end

return State
