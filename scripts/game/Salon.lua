-- ============================================================================
-- Salon.lua  V23 店内主题读书沙龙引擎（每 6 天可自愿选择举办或略过）
--   * 主题匹配在架书籍数（含展柜） + 入座共读客流 + 200 条不重复讨论气泡洗牌池
--   * 零每帧堆分配：书架计数按 State.version 懒缓存，气泡洗牌索引原地推进
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local SalonData = require("data/SalonData")

local Salon = {}
Salon.PERIOD = SalonData.PERIOD or 6

local floor, max, min, random = math.floor, math.max, math.min, math.random

local genreCountCache = {
    ver = -1,
    counts = { 0, 0, 0, 0, 0 },
    bestGenre = 1,
}

-- 个人 / 对谈 / 通用气泡非重复洗牌序列（低分配预建）
local soloDeck = { {}, {}, {}, {}, {} }
local soloPos = { 0, 0, 0, 0, 0 }
local pairDeck = { {}, {}, {}, {}, {} }
local pairPos = { 0, 0, 0, 0, 0 }
local commonDeck = {}
local commonPos = 0

local function ShuffleIndexList(list, count)
    for i = 1, count do list[i] = i end
    for i = count + 1, #list do list[i] = nil end
    for i = count, 2, -1 do
        local j = random(1, i)
        list[i], list[j] = list[j], list[i]
    end
end

local function SyncGenreCounts()
    local ver = State.version
    if genreCountCache.ver == ver then return genreCountCache end
    genreCountCache.ver = ver
    local cnts = genreCountCache.counts
    for g = 1, 5 do cnts[g] = 0 end

    local d = State.data
    if d then
        local cap = State.ShelfCapacity()
        for i = 1, State.SHELF_COUNT do
            if State.ShelfUnlocked(i) and d.shelves and d.shelves[i] then
                for s = 1, cap do
                    local k = d.shelves[i][s]
                    if k and k ~= "" then
                        local ti = State.BookInfo(k)
                        if ti and ti.genre and cnts[ti.genre] ~= nil then
                            cnts[ti.genre] = cnts[ti.genre] + 1
                        end
                    end
                end
            end
        end
        local cabCap = State.CabinetCapacity()
        for i = 1, State.CABINET_COUNT do
            if State.CabinetSlotActive(i) then
                for s = 1, cabCap do
                    local k = State.CabinetSlot(i, s)
                    if k and k ~= "" then
                        local ti = State.BookInfo(k)
                        if ti and ti.genre and cnts[ti.genre] ~= nil then
                            cnts[ti.genre] = cnts[ti.genre] + 1
                        end
                    end
                end
            end
        end
    end

    local bestG, bestV = 1, -1
    for g = 1, 5 do
        if cnts[g] > bestV then
            bestV = cnts[g]
            bestG = g
        end
    end
    genreCountCache.bestGenre = bestG
    return genreCountCache
end

function Salon.IsSalonDay(dayOpt)
    local d = State.data
    local day = dayOpt or (d and d.day or 1)
    return day >= Salon.PERIOD and (day % Salon.PERIOD) == 0
end

function Salon.DaysUntilNext(dayOpt)
    local d = State.data
    local day = dayOpt or (d and d.day or 1)
    if Salon.IsSalonDay(day) then return 0 end
    return Salon.PERIOD - (day % Salon.PERIOD)
end

function Salon.ThemeById(themeId)
    for i = 1, #SalonData.THEMES do
        if SalonData.THEMES[i].id == themeId then
            return SalonData.THEMES[i]
        end
    end
    return nil
end

function Salon.ActiveTheme()
    local d = State.data
    local sl = d and d.salon
    if not sl or not Salon.IsSalonDay(d.day) or sl.day ~= d.day or sl.skipped or not sl.themeId then
        return nil
    end
    return Salon.ThemeById(sl.themeId)
end

function Salon.IsActive()
    return Salon.ActiveTheme() ~= nil
end

function Salon.IsSkippedToday()
    local d = State.data
    local sl = d and d.salon
    return Salon.IsSalonDay(d and d.day) and sl ~= nil and sl.day == d.day and sl.skipped == true
end

function Salon.IsPendingChoice()
    local d = State.data
    if not d or not Salon.IsSalonDay(d.day) then return false end
    local sl = d.salon
    if not sl or sl.day ~= d.day then return true end
    return (not sl.themeId) and (not sl.skipped)
end

function Salon.CountMatchingBooks(genreId)
    local c = SyncGenreCounts()
    return c.counts[genreId] or 0
end

function Salon.BestGenreId()
    return SyncGenreCounts().bestGenre or 1
end

function Salon.OnNewDay(day)
    local d = State.data
    if not d or not d.salon then return end
    if Salon.IsSalonDay(day) and d.salon.day ~= day then
        d.salon.day = day
        d.salon.themeId = nil
        d.salon.skipped = false
        d.salon.settled = false
        d.salon.seated = 0
        d.salon.chats = 0
        State.Touch()
    end
end

function Salon.Start(themeId)
    local d = State.data
    if not d then return false, "数据未就绪" end
    if not Salon.IsSalonDay(d.day) then return false, "每6天方可自办读书沙龙" end
    local th = Salon.ThemeById(themeId)
    if not th then return false, "请选择沙龙主题" end
    d.salon = d.salon or {}
    if d.salon.day == d.day and d.salon.settled then
        return false, "今日沙龙已结算"
    end
    d.salon.day = d.day
    d.salon.themeId = th.id
    d.salon.skipped = false
    d.salon.settled = false
    State.Touch()
    return true, th
end

function Salon.SkipToday()
    local d = State.data
    if not d or not Salon.IsSalonDay(d.day) then return false end
    d.salon = d.salon or {}
    d.salon.day = d.day
    d.salon.themeId = nil
    d.salon.skipped = true
    d.salon.settled = false
    State.Touch()
    return true
end

function Salon.RecordSeated()
    local d = State.data
    local sl = d and d.salon
    if sl and Salon.IsActive() then
        sl.seated = (sl.seated or 0) + 1
        State.Touch()
    end
end

function Salon.RecordChat()
    local d = State.data
    local sl = d and d.salon
    if sl and Salon.IsActive() then
        sl.chats = (sl.chats or 0) + 1
        State.Touch()
    end
end

-- 抽取一条气泡文案（75% 题材专属 + 25% 通用氛围，不重样洗牌轮转）
function Salon.PickSoloLine(genreId)
    local gid = (genreId and SalonData.SOLO_LINES[genreId]) and genreId or 1
    if random() < 0.25 and #SalonData.COMMON_LINES > 0 then
        local cList = SalonData.COMMON_LINES
        commonPos = commonPos + 1
        if commonPos > #cList or #commonDeck == 0 then
            ShuffleIndexList(commonDeck, #cList)
            commonPos = 1
        end
        return cList[commonDeck[commonPos]] or cList[1]
    end
    local lines = SalonData.SOLO_LINES[gid]
    local dk = soloDeck[gid]
    local pos = (soloPos[gid] or 0) + 1
    if pos > #lines or #dk == 0 then
        ShuffleIndexList(dk, #lines)
        pos = 1
    end
    soloPos[gid] = pos
    return lines[dk[pos]] or lines[1]
end

-- 抽取一组同桌两轮对话（{ a = "...", b = "..." }）
function Salon.PickPairDialogue(genreId)
    local gid = (genreId and SalonData.PAIR_DIALOGUES[genreId]) and genreId or 1
    local pairsList = SalonData.PAIR_DIALOGUES[gid]
    local dk = pairDeck[gid]
    local pos = (pairPos[gid] or 0) + 1
    if pos > #pairsList or #dk == 0 then
        ShuffleIndexList(dk, #pairsList)
        pos = 1
    end
    pairPos[gid] = pos
    return pairsList[dk[pos]] or pairsList[1]
end

function Salon.CurrentTierInfo()
    local th = Salon.ActiveTheme()
    local d = State.data
    local sl = d and d.salon
    local matched = th and Salon.CountMatchingBooks(th.genreId) or 0
    local seated = sl and (sl.seated or 0) or 0
    local score = matched * 2 + seated
    local chosen = SalonData.TIERS[#SalonData.TIERS]
    for i = 1, #SalonData.TIERS do
        if score >= SalonData.TIERS[i].minScore then
            chosen = SalonData.TIERS[i]
            break
        end
    end
    return chosen, score, matched, seated
end

function Salon.SettleDay()
    local d = State.data
    local th = Salon.ActiveTheme()
    if not d or not th or d.salon.settled then return nil end

    local tier, score, matched, seated = Salon.CurrentTierInfo()
    d.salon.settled = true
    d.salon.totalHosted = (d.salon.totalHosted or 0) + 1

    State.Earn(tier.coins, "order")
    State.AddRep(tier.rep)

    local giftBookName = nil
    if (tier.giftQ or 0) > 0 then
        local cands = {}
        for _, ti in ipairs(Config.TITLES) do
            if ti.genre == th.genreId then
                cands[#cands + 1] = ti
            end
        end
        if #cands > 0 then
            local pick = cands[random(1, #cands)]
            local gk = State.MakeKey(pick.id, tier.giftQ)
            State.InvAdd(gk, 1)
            giftBookName = pick.name
        end
    end

    local res = {
        day = d.day,
        themeId = th.id,
        themeName = th.name,
        grade = tier.grade,
        title = tier.title,
        score = score,
        matched = matched,
        seated = seated,
        chats = d.salon.chats or 0,
        coins = tier.coins,
        rep = tier.rep,
        giftBook = giftBookName,
    }
    d.salon.lastResult = res.themeName .. " " .. res.grade .. "级 · +" .. res.rep .. "口碑 +¥" .. res.coins
    State.Touch()
    return res
end

return Salon
