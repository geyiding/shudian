-- ============================================================================
-- Outing.lua  V22 外出盛事核心引擎（5日轮换：一站到底 / 文创游园会 / 城南古籍书会）
--   + 文创精品架上架/售卖/图鉴加成 + 荣誉奖杯陈列加成
--   + 严格敏感词合规与低分配热更新缓冲
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Map = require("game/Map")
local OutingData = require("data/OutingData")

local Outing = {}
Outing.PERIOD = 5

local floor, max, min, random = math.floor, math.max, math.min, math.random

local nextCache = {
    day = -1,
    activeToday = false,
    daysLeft = 4,
    event = OutingData.EVENTS[1],
    edition = 1,
}

-- 三大外出活动内存态（每次切换天数或手动开启时刷新，UI 渲染期间零分配）
local quizSess = {
    active = false,
    day = 0,
    edition = 1,
    stage = "intro",    -- intro / question / reveal / result
    idx = 1,
    total = 10,
    timeLeft = 15.0,
    revealT = 0,
    score = 0,
    correct = 0,
    streak = 0,
    lastPicked = 0,
    lastOk = false,
    lastPoints = 0,
    questions = {},
    leaderboard = {},
    myRank = 16,
    awardedTrophy = nil,
    rewardText = "",
}
for i = 1, 10 do
    quizSess.questions[i] = { qId = 0, bookId = 1, q = "", opts = { "", "", "", "" }, ans = 1, hintElim = 0, ownedHint = false }
end
for i = 1, 16 do
    quizSess.leaderboard[i] = { rank = i, name = "", score = 0, isMe = false }
end

local merchSess = {
    day = 0,
    edition = 1,
    inRound = false,
    roundDone = false,
    flipsUsed = 0,
    maxFlips = 4,
    cells = {},
    picked = { 0, 0, 0, 0 },
    rewards = {},
    rewardCount = 0,
    summaryText = "",
}
for i = 1, 9 do
    merchSess.cells[i] = { merchId = 1, flipped = false }
end
for i = 1, 4 do
    merchSess.rewards[i] = { merchId = 1, qual = 1, count = 0, isNew = false }
end

local fairSess = {
    day = 0,
    edition = 1,
    tab = 1,            -- 1 蒙尘鉴宝 / 2 书友置换
    dust = {},
    trades = {},
}
for i = 1, 3 do
    fairSess.dust[i] = {
        seller = "", stallName = "", key = "", q = 1, titleId = 1, price = 50,
        revealed = 1, bought = false, passed = false,
        clues = { "", "", "" }, isNew = false,
    }
end
for i = 1, 4 do
    fairSess.trades[i] = {
        trader = "", offerKeys = {}, offerDesc = "",
        rewardKind = "book", rewardKey = "", rewardMerchId = 0, rewardMerchQual = 1,
        rewardDesc = "", isNew = false, done = false,
    }
end

-- ---------------------------------------------------------------- 工具与日程计算
local function MakeMerchKey(merchId, qual)
    return tostring(merchId) .. ":" .. tostring(qual or 1)
end
Outing.MakeMerchKey = MakeMerchKey

function Outing.ParseMerchKey(k)
    if type(k) ~= "string" then return nil, nil end
    local id, q = k:match("^(%d+):(%d+)$")
    if not id then return nil, nil end
    return tonumber(id), tonumber(q)
end

function Outing.MerchInfo(kOrId, qualOpt)
    local id, q
    if type(kOrId) == "string" then
        id, q = Outing.ParseMerchKey(kOrId)
    else
        id, q = tonumber(kOrId), tonumber(qualOpt) or 1
    end
    local def = id and OutingData.MERCH[id]
    local qDef = q and OutingData.MERCH_QUALS[q]
    if not def or not qDef then return nil end
    return def, qDef
end

function Outing.EventForCycle(cycle)
    local idx = ((max(1, cycle) - 1) % #OutingData.EVENTS) + 1
    return OutingData.EVENTS[idx], floor((cycle - 1) / #OutingData.EVENTS) + 1
end

function Outing.TodayEvent(dayOpt)
    local d = State.data
    local day = dayOpt or (d and d.day or 1)
    if day < Outing.PERIOD or (day % Outing.PERIOD) ~= 0 then
        return nil, 0
    end
    local cycle = floor(day / Outing.PERIOD)
    return Outing.EventForCycle(cycle)
end

function Outing.NextEventInfo(dayOpt)
    local d = State.data
    local day = dayOpt or (d and d.day or 1)
    local evToday, edToday = Outing.TodayEvent(day)
    if evToday then
        nextCache.day = day
        nextCache.activeToday = true
        nextCache.daysLeft = 0
        nextCache.event = evToday
        nextCache.edition = edToday
        return nextCache
    end
    local rem = Outing.PERIOD - (day % Outing.PERIOD)
    local nextDay = day + rem
    local evNext, edNext = Outing.EventForCycle(floor(nextDay / Outing.PERIOD))
    nextCache.day = day
    nextCache.activeToday = false
    nextCache.daysLeft = rem
    nextCache.event = evNext
    nextCache.edition = edNext
    return nextCache
end

function Outing.EnsureDailyTickets()
    local d = State.data
    if not d or not d.outing then return 0 end
    local ev = Outing.TodayEvent(d.day)
    if ev and ev.id == "merch" and d.outing.ticketDay ~= d.day then
        d.outing.ticketDay = d.day
        d.outing.tickets = (d.outing.tickets or 0) + 3
        d.outing.boughtTicketsDay = d.day
        d.outing.boughtTicketsCnt = 0
    end
    return d.outing.tickets or 0
end

function Outing.HasPendingToday()
    local d = State.data
    if not d or not d.outing then return false end
    local ev = Outing.TodayEvent(d.day)
    if not ev then return false end
    if ev.id == "merch" then
        Outing.EnsureDailyTickets()
        return (d.outing.tickets or 0) > 0
    end
    return not (d.outing.playedDays and d.outing.playedDays[tostring(d.day)])
end

function Outing.OnNewDay(day)
    local d = State.data
    if not d or not d.outing then return end
    Outing.EnsureDailyTickets()
    quizSess.active = false
    quizSess.day = 0
    merchSess.inRound = false
    merchSess.roundDone = false
    merchSess.day = 0
    fairSess.day = 0
end

-- ---------------------------------------------------------------- 荣誉奖杯与加成
function Outing.Trophies()
    local d = State.data
    return (d and d.trophies) or {}
end

function Outing.TrophyTierInfo(tier)
    return OutingData.TROPHY_TIERS[tier] or OutingData.TROPHY_TIERS.medal
end

-- ---------------------------------------------------------------- 一站到底 · 文学知识竞赛
function Outing.QuizState()
    return quizSess
end

function Outing.HasDoneQuizToday()
    local d = State.data
    if not d or not d.outing then return false end
    return d.outing.playedDays[tostring(d.day)] == true
end

function Outing.StartQuiz(ignoreDateGate)
    local d = State.data
    if not d then return false, "数据未初始化" end
    local ev, ed = Outing.TodayEvent(d.day)
    if not ev or ev.id ~= "quiz" then
        if not ignoreDateGate then
            return false, "今日未开赛"
        end
        ev = OutingData.EVENTS[1]
        ed = (d.outing.quizEd or 0) + 1
    end
    if Outing.HasDoneQuizToday() and quizSess.day == d.day and quizSess.stage == "result" then
        quizSess.active = true
        return true
    end

    -- 从 60 题里随机抽 10 道（优先带已收录书提示体验）
    local nBank = #OutingData.QUIZ_BANK
    local pool = {}
    for i = 1, nBank do pool[i] = i end
    for i = nBank, 2, -1 do
        local j = random(1, i)
        pool[i], pool[j] = pool[j], pool[i]
    end

    quizSess.active = true
    quizSess.day = d.day
    quizSess.edition = max(ed, (d.outing.quizEd or 0) + 1)
    quizSess.stage = "question"
    quizSess.idx = 1
    quizSess.total = 10
    quizSess.timeLeft = 15.0
    quizSess.revealT = 0
    quizSess.score = 0
    quizSess.correct = 0
    quizSess.streak = 0
    quizSess.lastPicked = 0
    quizSess.lastOk = false
    quizSess.lastPoints = 0
    quizSess.awardedTrophy = nil
    quizSess.rewardText = ""

    for i = 1, 10 do
        local src = OutingData.QUIZ_BANK[pool[i]]
        local qs = quizSess.questions[i]
        qs.qId = src.id
        qs.bookId = src.bookId
        qs.q = src.q
        -- 打乱 4 个选项位置
        local order = { 1, 2, 3, 4 }
        for a = 4, 2, -1 do
            local b = random(1, a)
            order[a], order[b] = order[b], order[a]
        end
        local newAns = 1
        for slot = 1, 4 do
            local origIdx = order[slot]
            qs.opts[slot] = src.opts[origIdx]
            if origIdx == src.ans then newAns = slot end
        end
        qs.ans = newAns
        local hasBook = State.HasCollectedTitle(src.bookId)
        qs.ownedHint = hasBook
        if hasBook then
            -- 随机挑 1 个错误选项提前划掉（不动态建表）
            local wrongSlot = ((newAns + random(0, 2)) % 4) + 1
            if wrongSlot == newAns then wrongSlot = (newAns % 4) + 1 end
            qs.hintElim = wrongSlot
        else
            qs.hintElim = 0
        end
    end
    return true
end

local function FinishQuiz()
    local d = State.data
    local lb = quizSess.leaderboard
    local nick = State.PlayerNickname()
    local ed = quizSess.edition

    local entries = {}
    entries[1] = { name = nick, score = quizSess.score, isMe = true }
    for i = 1, 15 do
        local rv = OutingData.RIVAL_SHOPS[i]
        local jitter = random(-55, 65) + min(120, (ed - 1) * 18)
        entries[i + 1] = { name = rv.name, score = max(80, rv.base + jitter), isMe = false }
    end
    table.sort(entries, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.isMe and not b.isMe
    end)

    local myRank = 16
    for i = 1, 16 do
        lb[i].rank = i
        lb[i].name = entries[i].name
        lb[i].score = entries[i].score
        lb[i].isMe = entries[i].isMe
        if entries[i].isMe then myRank = i end
    end
    quizSess.myRank = myRank
    quizSess.stage = "result"

    d.outing.playedDays[tostring(d.day)] = true
    d.outing.quizEd = max(d.outing.quizEd or 0, ed)

    local tier = nil
    if myRank == 1 then
        tier = "gold"
    elseif myRank == 2 then
        tier = "silver"
    elseif myRank == 3 then
        tier = "bronze"
    elseif myRank <= 8 then
        tier = "medal"
    end

    if tier then
        local info = OutingData.TROPHY_TIERS[tier]
        local trophy = {
            id = #(d.trophies) + 1,
            edition = ed,
            eventId = "quiz",
            eventName = "一站到底·书海争锋",
            rank = myRank,
            tier = tier,
            correct = quizSess.correct,
            total = quizSess.total,
            score = quizSess.score,
            day = d.day,
            playerName = nick,
        }
        d.trophies[#d.trophies + 1] = trophy
        quizSess.awardedTrophy = trophy
        State.Earn(info.coins, "sell")
        State.AddRep(info.rep)
        if (info.ticket or 0) > 0 then
            d.outing.tickets = (d.outing.tickets or 0) + info.ticket
        end
        local gotCase = false
        if State.CountOwned("trophy_case") == 0 then
            State.GiftFurniture("trophy_case", 1)
            gotCase = true
        end
        quizSess.rewardText = string.format("第%d名获%s！金币+%d 口碑+%d%s",
            myRank, info.short, info.coins, info.rep,
            gotCase and " · 赠「荣誉奖杯柜」!" or "")
    else
        State.Earn(60, "sell")
        quizSess.awardedTrophy = nil
        quizSess.rewardText = string.format("第%d名完赛，获参与鼓励金 ¥60", myRank)
    end
    State.Touch()

    local okSave, SaveMod = pcall(require, "game/Save")
    if okSave and SaveMod and SaveMod.SubmitQuizScore then
        SaveMod.SubmitQuizScore(quizSess.score)
    end
end

function Outing.AnswerQuiz(optIdx)
    if not quizSess.active or quizSess.stage ~= "question" then return false end
    local q = quizSess.questions[quizSess.idx]
    if not q then return false end
    if optIdx ~= 0 and optIdx == q.hintElim then return false end

    local ok = (optIdx == q.ans)
    local pts = 0
    if ok then
        quizSess.correct = quizSess.correct + 1
        quizSess.streak = quizSess.streak + 1
        pts = 80 + floor(max(0, quizSess.timeLeft) * 3) + min(40, (quizSess.streak - 1) * 10)
        quizSess.score = quizSess.score + pts
    else
        quizSess.streak = 0
    end
    quizSess.lastPicked = optIdx
    quizSess.lastOk = ok
    quizSess.lastPoints = pts
    quizSess.stage = "reveal"
    quizSess.revealT = 0.75
    return true, ok, pts
end

function Outing.NextQuizStep()
    if not quizSess.active or quizSess.stage ~= "reveal" then return false end
    if quizSess.idx < quizSess.total then
        quizSess.idx = quizSess.idx + 1
        quizSess.stage = "question"
        quizSess.timeLeft = 15.0
        quizSess.lastPicked = 0
    else
        FinishQuiz()
    end
    return true
end

function Outing.Tick(dt)
    if quizSess.active then
        if quizSess.stage == "question" then
            quizSess.timeLeft = max(0, quizSess.timeLeft - dt)
            if quizSess.timeLeft <= 0 then
                Outing.AnswerQuiz(0)
            end
        elseif quizSess.stage == "reveal" then
            quizSess.revealT = quizSess.revealT - dt
            if quizSess.revealT <= 0 then
                Outing.NextQuizStep()
            end
        end
    end
end

-- ---------------------------------------------------------------- 文创游园会 · 九宫翻牌
function Outing.MerchSession()
    return merchSess
end

function Outing.Tickets()
    local d = State.data
    return d and d.outing and (d.outing.tickets or 0) or 0
end

function Outing.CanBuyExtraTicket()
    local d = State.data
    if not d or not d.outing then return false end
    if d.outing.boughtTicketsDay ~= d.day then return true end
    return (d.outing.boughtTicketsCnt or 0) < 2
end

function Outing.BuyExtraTicket()
    local d = State.data
    if not d or not d.outing then return false, "数据未就绪" end
    if not Outing.CanBuyExtraTicket() then return false, "今日限购2张游园券" end
    if not State.Spend(60) then return false, "金币不足（需 ¥60）" end
    if d.outing.boughtTicketsDay ~= d.day then
        d.outing.boughtTicketsDay = d.day
        d.outing.boughtTicketsCnt = 0
    end
    d.outing.boughtTicketsCnt = d.outing.boughtTicketsCnt + 1
    d.outing.tickets = (d.outing.tickets or 0) + 1
    State.Touch()
    return true
end

function Outing.AddMerchToInv(merchId, qual, count)
    local d = State.data
    if not d then return false end
    qual = qual or 1
    count = count or 1
    local mk = MakeMerchKey(merchId, qual)
    local isNew = not (d.merchCol and d.merchCol[tostring(merchId)])
    d.merchInv = d.merchInv or {}
    d.merchCol = d.merchCol or {}
    d.merchInv[mk] = (d.merchInv[mk] or 0) + count
    d.merchCol[tostring(merchId)] = true
    local giftedRack = false
    if State.CountOwned("merch_rack") == 0 then
        State.GiftFurniture("merch_rack", 1)
        giftedRack = true
    end
    State.Touch()
    return true, isNew, giftedRack
end

function Outing.StartMerchRound()
    local d = State.data
    if not d or not d.outing then return false, "数据未就绪" end
    Outing.EnsureDailyTickets()
    if (d.outing.tickets or 0) <= 0 then
        return false, "游园券不足"
    end
    d.outing.tickets = d.outing.tickets - 1
    d.outing.merchEd = max(d.outing.merchEd or 0, 1)

    local nM = #OutingData.MERCH
    local pool = {}
    for i = 1, nM do pool[i] = i end
    for i = nM, 2, -1 do
        local j = random(1, i)
        pool[i], pool[j] = pool[j], pool[i]
    end
    local a, b, c, dd = pool[1], pool[2], pool[3], pool[4]
    local layout = { a, a, a, b, b, c, c, dd, dd }
    for i = 9, 2, -1 do
        local j = random(1, i)
        layout[i], layout[j] = layout[j], layout[i]
    end

    merchSess.day = d.day
    merchSess.inRound = true
    merchSess.roundDone = false
    merchSess.flipsUsed = 0
    merchSess.rewardCount = 0
    merchSess.summaryText = ""
    for i = 1, 9 do
        merchSess.cells[i].merchId = layout[i]
        merchSess.cells[i].flipped = false
    end
    for i = 1, 4 do
        merchSess.picked[i] = 0
        merchSess.rewards[i].count = 0
    end
    State.Touch()
    return true
end

local function ResolveMerchRound()
    merchSess.inRound = false
    merchSess.roundDone = true
    local counts = {}
    local order = {}
    for i = 1, merchSess.flipsUsed do
        local mid = merchSess.picked[i]
        if mid > 0 then
            if not counts[mid] then
                counts[mid] = 0
                order[#order + 1] = mid
            end
            counts[mid] = counts[mid] + 1
        end
    end

    local rCount = 0
    local gotRackGift = false
    local parts = {}
    for _, mid in ipairs(order) do
        local cnt = counts[mid]
        if cnt >= 3 then
            rCount = rCount + 1
            local rw = merchSess.rewards[rCount]
            local _, isNew, g1 = Outing.AddMerchToInv(mid, 3, 1)
            local _, _, g2 = Outing.AddMerchToInv(mid, 1, 1)
            rw.merchId, rw.qual, rw.count, rw.isNew = mid, 3, 1, isNew
            gotRackGift = gotRackGift or g1 or g2
            local def = OutingData.MERCH[mid]
            parts[#parts + 1] = "三连大奖! " .. (def and def.name or "文创") .. "(典藏+常规)"
        elseif cnt == 2 then
            rCount = rCount + 1
            local rw = merchSess.rewards[rCount]
            local _, isNew, g1 = Outing.AddMerchToInv(mid, 2, 1)
            rw.merchId, rw.qual, rw.count, rw.isNew = mid, 2, 1, isNew
            gotRackGift = gotRackGift or g1
            local def = OutingData.MERCH[mid]
            parts[#parts + 1] = "成双! " .. (def and def.name or "文创") .. "(精致)"
        end
    end
    if rCount == 0 then
        local lastId = merchSess.picked[merchSess.flipsUsed] or 1
        rCount = 1
        local rw = merchSess.rewards[1]
        local _, isNew, g1 = Outing.AddMerchToInv(lastId, 1, 1)
        rw.merchId, rw.qual, rw.count, rw.isNew = lastId, 1, 1, isNew
        gotRackGift = gotRackGift or g1
        local def = OutingData.MERCH[lastId]
        parts[#parts + 1] = "获得 " .. (def and def.name or "文创") .. "(常规)"
    end
    merchSess.rewardCount = rCount
    local tail = gotRackGift and " · 首获赠「文创精品架」!" or ""
    merchSess.summaryText = table.concat(parts, " + ") .. tail
end

function Outing.FlipMerchCell(idx)
    if not merchSess.inRound or merchSess.roundDone then return false end
    local cell = merchSess.cells[idx]
    if not cell or cell.flipped then return false end
    if merchSess.flipsUsed >= merchSess.maxFlips then return false end

    cell.flipped = true
    merchSess.flipsUsed = merchSess.flipsUsed + 1
    merchSess.picked[merchSess.flipsUsed] = cell.merchId
    if merchSess.flipsUsed >= merchSess.maxFlips then
        ResolveMerchRound()
    end
    return true
end

-- ---------------------------------------------------------------- 城南古籍书会（蒙尘鉴宝 + 书友置换）
function Outing.FairSession()
    return fairSess
end

local FAIR_SELLERS = {
    { seller = "沈老先生", stall = "青苔石阶摊" },
    { seller = "周掌柜",   stall = "旧墨箱角落" },
    { seller = "林阿姨",   stall = "樟木箱底摊" },
}
local FAIR_TRADERS = { "博雅学妹", "修书老匠", "远航诗友", "博物画师" }

local function PickDustBook(targetMinQ)
    local d = State.data
    local uncollected = {}
    local allIds = {}
    for _, ti in ipairs(Config.TITLES) do
        allIds[#allIds + 1] = ti.id
        if not State.HasCollectedTitle(ti.id) then
            uncollected[#uncollected + 1] = ti.id
        end
    end
    local tid
    if #uncollected > 0 and random() < 0.72 then
        tid = uncollected[random(1, #uncollected)]
    else
        tid = allIds[random(1, #allIds)]
    end
    local q = targetMinQ or 4
    local roll = random(1, 100)
    if roll <= 20 then
        q = Config.Q_RARE
    elseif roll <= 52 then
        q = Config.Q_SIGNED
    elseif roll <= 86 then
        q = Config.Q_HARD
    else
        q = Config.Q_PAPER
    end
    local key = State.MakeKey(tid, q)
    local ti, qual, genre = State.BookInfo(key)
    local baseP = State.BaseBookPrice(key)
    -- 捡漏区间：定价介于真实价值的 55%~90%（玩家靠线索判断）
    local ask = max(45, floor(baseP * (0.58 + random() * 0.28)))
    local isNew = not (d and d.collection and d.collection[key])
    local qHint = (q >= Config.Q_RARE) and "金箔紫檀盒 · 隐现绝版孤本编号"
        or ((q >= Config.Q_SIGNED) and "扉页留有墨迹落款，疑似签名珍本"
        or ((q >= Config.Q_HARD) and "锁线硬壳保存完好，装帧精良" or "纸页略有泛黄的普通流通本"))
    local titleLen = (utf8 and utf8.len and utf8.len(ti.name)) or #ti.name
    local c1 = string.format("外观：%s · %s（约 %d 字书名）", genre and genre.name or "典籍", ti.era or "名著", titleLen)
    local c2 = string.format("笔迹：作者为「%s」，书脊质感厚重", ti.author or "名家")
    local c3 = "品相鉴定：" .. qHint
    return key, tid, q, ask, isNew, c1, c2, c3
end

local function RefreshFairTrades()
    local d = State.data
    -- 统计多余重复书（count >= 2），优先作为书友回收对象
    local dupes = {}
    local spares = {}
    for k, cnt in pairs(d.inventory or {}) do
        if cnt and cnt >= 2 and State.BookInfo(k) then
            dupes[#dupes + 1] = { key = k, cnt = cnt }
        elseif cnt and cnt >= 1 and State.BookInfo(k) then
            spares[#spares + 1] = { key = k, cnt = cnt }
        end
    end
    table.sort(dupes, function(a, b) return a.cnt > b.cnt end)

    local uncol = {}
    for _, ti in ipairs(Config.TITLES) do
        if not State.HasCollectedTitle(ti.id) then
            uncol[#uncol + 1] = ti.id
        end
    end

    for idx = 1, 4 do
        local tr = fairSess.trades[idx]
        tr.trader = FAIR_TRADERS[idx]
        tr.done = false
        for k = #tr.offerKeys, 1, -1 do tr.offerKeys[k] = nil end

        -- 寻找 1~2 种多余书凑够置换筹码
        local needCount = (idx <= 2) and 2 or 1
        local offerNames = {}
        local picked = 0
        for _, dp in ipairs(dupes) do
            if picked < needCount then
                tr.offerKeys[#tr.offerKeys + 1] = dp.key
                local ti, qual = State.BookInfo(dp.key)
                offerNames[#offerNames + 1] = "《" .. ti.name .. "》" .. (qual and qual.short or "")
                picked = picked + 1
            end
        end
        if picked == 0 and spares[idx] then
            tr.offerKeys[1] = spares[idx].key
            local ti, qual = State.BookInfo(spares[idx].key)
            offerNames[1] = "《" .. ti.name .. "》" .. (qual and qual.short or "")
        end
        if #tr.offerKeys == 0 then
            local fallbackId = ((idx * 7) % 10) + 1
            local fk = State.MakeKey(fallbackId, 2)
            tr.offerKeys[1] = fk
            local ti = Config.TITLES[fallbackId]
            offerNames[1] = "《" .. (ti and ti.name or "名著") .. "》二档"
        end
        tr.offerDesc = "付：" .. table.concat(offerNames, " + ")

        if idx == 4 then
            local mid = random(1, #OutingData.MERCH)
            local mQual = (random() < 0.45) and 2 or 1
            local def, qDef = Outing.MerchInfo(mid, mQual)
            tr.rewardKind = "merch"
            tr.rewardMerchId = mid
            tr.rewardMerchQual = mQual
            tr.rewardKey = MakeMerchKey(mid, mQual)
            tr.isNew = not (d.merchCol and d.merchCol[tostring(mid)])
            tr.rewardDesc = "换：" .. (def and def.name or "周边") .. "·" .. (qDef and qDef.name or "常规")
        else
            local tid = (#uncol > 0) and uncol[((idx - 1) % #uncol) + 1] or random(1, #Config.TITLES)
            local rq = (idx == 1) and Config.Q_SIGNED or Config.Q_HARD
            local rk = State.MakeKey(tid, rq)
            local ti, qual = State.BookInfo(rk)
            tr.rewardKind = "book"
            tr.rewardKey = rk
            tr.rewardMerchId = 0
            tr.isNew = not (d.collection and d.collection[rk])
            tr.rewardDesc = "换：《" .. (ti and ti.name or "秘籍") .. "》·" .. (qual and qual.full or "精装")
        end
    end
end

function Outing.EnsureFairStalls(forceRefresh)
    local d = State.data
    if not d then return false end
    if fairSess.day == d.day and not forceRefresh then
        return true
    end
    fairSess.day = d.day
    fairSess.edition = max(1, floor(d.day / Outing.PERIOD))
    fairSess.tab = 1
    for i = 1, 3 do
        local st = fairSess.dust[i]
        local info = FAIR_SELLERS[i]
        local k, tid, q, ask, isNew, c1, c2, c3 = PickDustBook((i == 1) and Config.Q_SIGNED or Config.Q_HARD)
        st.seller = info.seller
        st.stallName = info.stall
        st.key = k
        st.titleId = tid
        st.q = q
        st.price = ask
        st.isNew = isNew
        st.revealed = 1
        st.bought = false
        st.passed = false
        st.clues[1], st.clues[2], st.clues[3] = c1, c2, c3
    end
    RefreshFairTrades()
    return true
end

function Outing.InspectFairDust(idx)
    local st = fairSess.dust[idx]
    if not st or st.bought or st.passed then return false, "摊位已结束" end
    if st.revealed >= 3 then return false, "已揭示全部线索" end
    local cost = (st.revealed == 1) and 15 or 25
    if not State.Spend(cost) then return false, "金币不足（需 ¥" .. cost .. "）" end
    st.revealed = st.revealed + 1
    return true, cost
end

function Outing.BuyFairDust(idx)
    local d = State.data
    local st = fairSess.dust[idx]
    if not st or st.bought or st.passed then return false, "摊位已结束" end
    if not State.Spend(st.price) then return false, "金币不足" end
    st.bought = true
    local wasNew = not (d.collection and d.collection[st.key])
    State.InvAdd(st.key, 1)
    d.outing.playedDays[tostring(d.day)] = true
    d.outing.fairEd = max(d.outing.fairEd or 0, fairSess.edition)
    State.Touch()
    return true, st.key, wasNew
end

function Outing.PassFairDust(idx)
    local st = fairSess.dust[idx]
    if not st or st.bought or st.passed then return false end
    st.passed = true
    return true
end

local _needScratch = {}

function Outing.CanExecuteFairTrade(idx)
    local d = State.data
    local tr = fairSess.trades[idx]
    if not d or not tr or tr.done or #tr.offerKeys == 0 then return false end
    for k in pairs(_needScratch) do _needScratch[k] = nil end
    for _, k in ipairs(tr.offerKeys) do
        _needScratch[k] = (_needScratch[k] or 0) + 1
    end
    for k, cnt in pairs(_needScratch) do
        if (d.inventory[k] or 0) < cnt then
            return false
        end
    end
    return true
end

function Outing.ExecuteFairTrade(idx)
    local d = State.data
    local tr = fairSess.trades[idx]
    if not Outing.CanExecuteFairTrade(idx) then
        return false, "库存图书不足以交换"
    end
    for _, k in ipairs(tr.offerKeys) do
        State.InvAdd(k, -1)
    end
    tr.done = true
    if tr.rewardKind == "merch" then
        Outing.AddMerchToInv(tr.rewardMerchId, tr.rewardMerchQual, 1)
    else
        State.InvAdd(tr.rewardKey, 1)
    end
    d.outing.playedDays[tostring(d.day)] = true
    d.outing.fairEd = max(d.outing.fairEd or 0, fairSess.edition)
    State.Touch()
    return true, tr.rewardDesc
end

-- ---------------------------------------------------------------- 文创精品架（售卖 + 图鉴 + 结账加购）
function Outing.MerchCollectedCount()
    local d = State.data
    local n = 0
    for i = 1, #OutingData.MERCH do
        if d and d.merchCol and d.merchCol[tostring(i)] then
            n = n + 1
        end
    end
    return n, #OutingData.MERCH
end

function Outing.MerchCollectionBonus()
    local cnt = Outing.MerchCollectedCount()
    if cnt >= 12 then return 0.30 end
    if cnt >= 6 then return 0.15 end
    return 0
end

function Outing.MerchPrice(merchId, qual)
    local def, qDef = Outing.MerchInfo(merchId, qual)
    if not def or not qDef then return 0, false end
    local linked = State.HasTitleOnDisplayOrCollected(def.bookId)
    local linkMult = linked and 0.30 or 0
    local colMult = Outing.MerchCollectionBonus()
    local price = floor(def.basePrice * qDef.mult * (1 + linkMult + colMult) + 0.5)
    return price, linked
end

function Outing.MerchRackActive(rackId)
    return Map.merchRacks and Map.merchRacks[rackId] ~= nil
end

function Outing.MerchRackSlot(rackId, slot)
    local d = State.data
    local r = d and d.merchRacks and d.merchRacks[rackId]
    return r and r[slot] or ""
end

function Outing.PlaceMerch(rackId, slot, merchKey)
    local d = State.data
    if not d or not Outing.MerchRackActive(rackId) then return false, "请先摆放文创精品架" end
    local rack = d.merchRacks and d.merchRacks[rackId]
    if not rack or slot < 1 or slot > State.MERCH_RACK_SLOTS then return false, "无效货位" end
    if rack[slot] ~= "" then return false, "货位已有陈列" end
    if (d.merchInv[merchKey] or 0) <= 0 then return false, "库存不足" end
    d.merchInv[merchKey] = d.merchInv[merchKey] - 1
    if d.merchInv[merchKey] <= 0 then d.merchInv[merchKey] = nil end
    rack[slot] = merchKey
    State.Touch()
    return true
end

function Outing.TakeMerch(rackId, slot)
    local d = State.data
    local rack = d and d.merchRacks and d.merchRacks[rackId]
    if not rack or not rack[slot] or rack[slot] == "" then return false end
    local mk = rack[slot]
    rack[slot] = ""
    d.merchInv[mk] = (d.merchInv[mk] or 0) + 1
    State.Touch()
    return true, mk
end

function Outing.AutoFillMerchRack(rackId)
    local d = State.data
    if not d or not Outing.MerchRackActive(rackId) then return 0 end
    local rack = d.merchRacks and d.merchRacks[rackId]
    if not rack then return 0 end
    local filled = 0
    for s = 1, State.MERCH_RACK_SLOTS do
        if rack[s] == "" then
            local bestKey, bestPrice = nil, -1
            for mk, cnt in pairs(d.merchInv or {}) do
                if cnt and cnt > 0 then
                    local mid, q = Outing.ParseMerchKey(mk)
                    local pr = mid and Outing.MerchPrice(mid, q) or 0
                    if pr > bestPrice then
                        bestPrice = pr
                        bestKey = mk
                    end
                end
            end
            if not bestKey then break end
            if Outing.PlaceMerch(rackId, s, bestKey) then
                filled = filled + 1
            end
        end
    end
    return filled
end

-- 顾客结账时顺手加购在架文创周边（不占主流程，纯额外盈利亮点）
function Outing.TryCustomerBuyMerch(cust)
    local d = State.data
    if not d or not d.merchRacks or not Map.merchRacks then return nil end
    local isVip = cust and cust.type and (cust.type.id == "collector" or cust.type.id == "bookworm")
    local chance = isVip and 0.45 or 0.30
    if random() > chance then return nil end

    for rId = 1, State.MERCH_RACK_COUNT do
        if Map.merchRacks[rId] then
            local rack = d.merchRacks[rId]
            if rack then
                for s = 1, State.MERCH_RACK_SLOTS do
                    local mk = rack[s]
                    if mk and mk ~= "" then
                        local mid, q = Outing.ParseMerchKey(mk)
                        local def, qDef = Outing.MerchInfo(mid, q)
                        if def and qDef then
                            local price = Outing.MerchPrice(mid, q)
                            rack[s] = ""
                            State.Earn(price, "sell")
                            State.Touch()
                            return { name = def.name, qualName = qDef.name, price = price, icon = def.icon }
                        end
                    end
                end
            end
        end
    end
    return nil
end

return Outing
