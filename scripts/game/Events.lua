-- ============================================================================
-- Events.lua  随机事件系统（借阅异常 + 营业日突发事件）
-- 保持版面清爽：标题 <= 6字，摘要 <= 18字，选项 <= 6字，结果标签 <= 12字
-- ============================================================================

local Config = require("game/Config")
local State  = require("game/State")

local Events = {}

local MAX_PENDING = 5

local TITLE_BY_KIND = {
    overdue   = "逾期未还",
    lost      = "借书遗失",
    damaged   = "归还污损",
    haggle    = "淘书砍价",
    rain_leak = "午后漏雨",
    donate    = "老教授赠书",
}

local BADGE_BY_KIND = {
    overdue   = "借阅",
    lost      = "借阅",
    damaged   = "借阅",
    haggle    = "客流",
    rain_leak = "店铺",
    donate    = "惊喜",
}

local ICON_BY_KIND = {
    overdue   = "ic_orders",
    lost      = "ic_orders",
    damaged   = "ic_books",
    haggle    = "ic_coin",
    rain_leak = "ic_upgrade",
    donate    = "ic_gift",
}

local function List()
    local d = State.data
    if not d then return nil end
    if type(d.pendingEvents) ~= "table" then d.pendingEvents = {} end
    return d.pendingEvents
end

function Events.Count()
    local list = List()
    return list and #list or 0
end

function Events.Pending()
    local list = List()
    return list and list[1] or nil
end

function Events.Push(ev)
    if type(ev) ~= "table" or not ev.kind then return false end
    local list = List()
    if not list or #list >= MAX_PENDING then return false end
    ev.day = ev.day or (State.data and State.data.day or 1)
    list[#list + 1] = ev
    State.Touch()
    return true
end

local function ShortWho(who)
    if not who or who == "" then return "读者" end
    return who
end

-- 归还结算时抽取一条借阅异常（每日最多触发 1 条；Q5/Q6 绝不遗失）
function Events.RollBorrowingEvent(r, day)
    if not r or not r.k or (day or 1) < 2 then return false end
    if Events.Count() >= MAX_PENDING then return false end
    local tId, qId = State.ParseKey(r.k)
    if not tId or not qId then return false end

    local pOver = Config.EVENT_OVERDUE_RATE or 0.16
    local pLost = (qId <= 4) and (Config.EVENT_LOST_RATE or 0.08) or 0
    local pDmg  = (qId >= 2) and (Config.EVENT_DAMAGE_RATE or 0.12) or 0
    local roll = math.random()
    local kind = nil
    if roll < pOver then
        kind = "overdue"
    elseif roll < pOver + pLost then
        kind = "lost"
    elseif roll < pOver + pLost + pDmg then
        kind = "damaged"
    else
        return false
    end

    local basePrice = State.BaseBookPrice(r.k)
    return Events.Push({
        kind = kind,
        key = r.k,
        who = ShortWho(r.who),
        shelfId = r.shelfId,
        slot = r.slot,
        rentalId = r.id,
        day = day,
        basePrice = basePrice,
    })
end

State.SetEventRoller(Events.RollBorrowingEvent)

-- 从在售书架挑一本适合砍价的普通/精装/典藏书（Q<=4）
local function FindHaggleTarget()
    local d = State.data
    if not d or not d.shelves then return nil, nil, nil end
    local cap = State.ShelfCapacity()
    for i = 1, State.SHELF_COUNT do
        if State.ShelfUnlocked(i) and d.shelves[i] then
            for s = 1, cap do
                local k = d.shelves[i][s]
                if k and k ~= "" then
                    local _, q = State.ParseKey(k)
                    if q and q <= 4 then
                        return k, i, s
                    end
                end
            end
        end
    end
    return nil, nil, nil
end

-- 营业中途随机事件（第2天起、dayTime >= 65 每天最多掷 1 次）
function Events.TryRollIntraday()
    local d = State.data
    if not d or (d.day or 1) < 2 then return false end
    if d.eventDayTriggered then return false end
    d.eventDayTriggered = true
    if Events.Count() > 0 then return false end
    if math.random() >= (Config.EVENT_INTRADAY_RATE or 0.45) then return false end

    local pick = math.random(1, 3)
    if pick == 1 then
        local hk, shId, slot = FindHaggleTarget()
        if hk then
            return Events.Push({
                kind = "haggle",
                key = hk,
                shelfId = shId,
                slot = slot,
                day = d.day,
                basePrice = State.BookPrice(hk),
            })
        end
        pick = 2
    end
    if pick == 2 then
        return Events.Push({ kind = "rain_leak", day = d.day })
    else
        local tId = math.random(1, #Config.TITLES)
        return Events.Push({ kind = "donate", key = State.MakeKey(tId, 3), day = d.day })
    end
end

-- ---------------------------------------------------------------- 选项描述 & 视图缓存（零分配）
local function BuildChoices(ev, coins, out)
    local bp = math.max(15, ev.basePrice or (ev.key and State.BaseBookPrice(ev.key) or 30))
    local n = 0
    local function add(lbl, hint, cost, ok)
        n = n + 1
        local row = out[n]
        if not row then
            row = {}
            out[n] = row
        end
        row.label = lbl
        row.hint = hint
        row.cost = cost or 0
        row.enabled = (ok ~= false)
    end

    local kind = ev.kind
    if kind == "overdue" then
        local remCost = (coins >= 5) and 5 or 0
        add("温和提醒", (remCost > 0) and "-¥5 延1天 碑+1" or "延1天 碑+1", remCost, true)
        add("严正追回", "立刻还书 碑-1", 0, true)
        add("宽限一日", "延1天 碑+2", 0, true)
    elseif kind == "lost" then
        local claim = math.max(20, math.floor(bp * 1.15 + 0.5))
        local seek  = math.max(12, math.floor(bp * 0.45 + 0.5))
        add("按价索赔", "+¥" .. claim .. " 碑-1", 0, true)
        add("同城寻书", "-¥" .. seek .. " 找回原书", seek, coins >= seek)
        add("体谅免赔", "免赔 碑+4", 0, true)
    elseif kind == "damaged" then
        local fixCost = 15
        local depFee  = math.max(10, math.floor(bp * 0.35 + 0.5))
        local soldFee = math.max(15, math.floor(bp * 0.65 + 0.5))
        add("细心修复", "-¥15 保原品质", fixCost, coins >= fixCost)
        add("收折旧费", "+¥" .. depFee .. " 降1档", 0, true)
        add("折价卖掉", "+¥" .. soldFee .. " 成交", 0, true)
    elseif kind == "haggle" then
        local offer = math.max(15, math.floor(bp * 0.82 + 0.5))
        add("爽快成交", "+¥" .. offer .. " 碑+2", 0, true)
        add("坚持原价", "婉拒 碑+0", 0, true)
    elseif kind == "rain_leak" then
        add("立刻修补", "-¥35 碑+2", 35, coins >= 35)
        add("水桶暂接", "今日客流-20%", 0, true)
    elseif kind == "donate" then
        add("欣然收下", "精装+1 碑+1", 0, true)
        add("赠茶致谢", "-¥20 典藏+1 碑+3", 20, coins >= 20)
    end
    for i = n + 1, #out do out[i] = nil end
    return n
end

local function BuildSummary(ev)
    local ti = ev.key and State.BookInfo(ev.key)
    local bname = ti and ti.name or "藏书"
    local who = ShortWho(ev.who)
    local kind = ev.kind
    if kind == "overdue" then
        return who .. "逾期《" .. bname .. "》"
    elseif kind == "lost" then
        return who .. "遗失《" .. bname .. "》"
    elseif kind == "damaged" then
        return who .. "污损《" .. bname .. "》"
    elseif kind == "haggle" then
        return "熟客想折价买《" .. bname .. "》"
    elseif kind == "rain_leak" then
        return "窗边漏雨，影响入店"
    elseif kind == "donate" then
        return "老教授愿赠《" .. bname .. "》"
    end
    return "店铺发生突发事件"
end

local viewCache = {
    ver = -1,
    coins = -1,
    count = 0,
    title = "",
    badge = "",
    icon = "ic_orders",
    summary = "",
    bookKey = nil,
    bookLine = "",
    choices = {},
    choiceCount = 0,
    bannerTxt = "",
}

local BANNER_CACHE = {
    "突发事件 · 点此处理",
    "突发事件(2) · 点此处理",
    "突发事件(3) · 点此处理",
    "突发事件(4) · 点此处理",
    "突发事件(5) · 点此处理",
}

function Events.BannerText()
    local n = Events.Count()
    if n <= 0 then return nil end
    return BANNER_CACHE[math.min(n, #BANNER_CACHE)]
end

function Events.GetView()
    local d = State.data
    local coins = d and d.coins or 0
    local ev = Events.Pending()
    local cnt = Events.Count()
    if not ev then
        viewCache.count = 0
        viewCache.choiceCount = 0
        return nil
    end
    if viewCache.ver == State.version and viewCache.coins == coins and viewCache.evRef == ev then
        return viewCache
    end
    viewCache.ver = State.version
    viewCache.coins = coins
    viewCache.evRef = ev
    viewCache.count = cnt
    viewCache.title = TITLE_BY_KIND[ev.kind] or "突发事件"
    viewCache.badge = BADGE_BY_KIND[ev.kind] or "事件"
    viewCache.icon = ICON_BY_KIND[ev.kind] or "ic_orders"
    viewCache.summary = BuildSummary(ev)
    viewCache.bookKey = (ev.kind ~= "rain_leak") and ev.key or nil
    if viewCache.bookKey then
        local ti, q = State.BookInfo(viewCache.bookKey)
        viewCache.bookLine = ti and (ti.name .. " · " .. (q and q.name or "")) or ""
    else
        viewCache.bookLine = ""
    end
    viewCache.choiceCount = BuildChoices(ev, coins, viewCache.choices)
    return viewCache
end

function Events.Resolve(choiceIdx)
    local list = List()
    local ev = list and list[1]
    local d = State.data
    if not ev or not d then return false, "当前无事件" end

    local coins = d.coins or 0
    local bp = math.max(15, ev.basePrice or (ev.key and State.BaseBookPrice(ev.key) or 30))
    local kind = ev.kind
    local msg = "事件已处理"

    if kind == "overdue" then
        if choiceIdx == 1 then
            if coins >= 5 then State.Spend(5) end
            State.ExtendRental(ev, 1)
            State.AddRep(1)
            msg = "已提醒，明日归还 碑+1"
        elseif choiceIdx == 2 then
            State.RestoreBookFromRental(ev.key, ev.shelfId, ev.slot, ev.rentalId, ev.who)
            State.AddRep(-1)
            msg = "已追回藏书 碑-1"
        elseif choiceIdx == 3 then
            State.ExtendRental(ev, 1)
            State.AddRep(2)
            msg = "宽限一日 碑+2"
        else
            return false, "无效选择"
        end
    elseif kind == "lost" then
        if choiceIdx == 1 then
            local claim = math.max(20, math.floor(bp * 1.15 + 0.5))
            State.ClearRentalMark(ev.shelfId, ev.slot, ev.rentalId, ev.key)
            State.Earn(claim, "rent")
            State.AddRep(-1)
            msg = "获赔 +¥" .. claim .. " 碑-1"
        elseif choiceIdx == 2 then
            local seek = math.max(12, math.floor(bp * 0.45 + 0.5))
            if not State.Spend(seek) then return false, "金币不足" end
            State.RestoreBookFromRental(ev.key, ev.shelfId, ev.slot, ev.rentalId, ev.who)
            msg = "耗资¥" .. seek .. " 找回原书"
        elseif choiceIdx == 3 then
            State.ClearRentalMark(ev.shelfId, ev.slot, ev.rentalId, ev.key)
            State.AddRep(4)
            msg = "宽宏免赔 碑+4"
        else
            return false, "无效选择"
        end
    elseif kind == "damaged" then
        local tId, qId = State.ParseKey(ev.key)
        if choiceIdx == 1 then
            if not State.Spend(15) then return false, "金币不足" end
            State.RestoreBookFromRental(ev.key, ev.shelfId, ev.slot, ev.rentalId, ev.who)
            msg = "修复如初，已归架"
        elseif choiceIdx == 2 then
            local depFee = math.max(10, math.floor(bp * 0.35 + 0.5))
            local nextQ = math.max(1, (qId or 2) - 1)
            local nextKey = tId and State.MakeKey(tId, nextQ) or ev.key
            State.Earn(depFee, "rent")
            State.RestoreBookFromRental(nextKey, ev.shelfId, ev.slot, ev.rentalId, ev.who)
            msg = "折旧 +¥" .. depFee .. " 降1档"
        elseif choiceIdx == 3 then
            local soldFee = math.max(15, math.floor(bp * 0.65 + 0.5))
            State.ClearRentalMark(ev.shelfId, ev.slot, ev.rentalId, ev.key)
            State.Earn(soldFee, "sell")
            msg = "折价售出 +¥" .. soldFee
        else
            return false, "无效选择"
        end
    elseif kind == "haggle" then
        if choiceIdx == 1 then
            local offer = math.max(15, math.floor(bp * 0.82 + 0.5))
            local sh = ev.shelfId and d.shelves[ev.shelfId]
            if sh and ev.slot and sh[ev.slot] == ev.key then
                sh[ev.slot] = ""
            elseif not State.InvRemove(ev.key, 1) then
                -- 若该书已被买走，改按纪念品成交仍给好评
                offer = math.max(10, math.floor(offer * 0.5))
            end
            State.Earn(offer, "sell")
            State.AddRep(2)
            msg = "成交 +¥" .. offer .. " 碑+2"
        elseif choiceIdx == 2 then
            msg = "婉拒砍价，保留藏书"
        else
            return false, "无效选择"
        end
    elseif kind == "rain_leak" then
        if choiceIdx == 1 then
            if not State.Spend(35) then return false, "金币不足" end
            State.AddRep(2)
            msg = "已修补漏雨 碑+2"
        elseif choiceIdx == 2 then
            d.eventTrafficCut = 0.20
            msg = "暂用桶接，今日客流-20%"
        else
            return false, "无效选择"
        end
    elseif kind == "donate" then
        local tId = State.ParseKey(ev.key) or math.random(1, #Config.TITLES)
        if choiceIdx == 1 then
            local k = State.MakeKey(tId, 3)
            State.InvAdd(k, 1)
            State.AddRep(1)
            msg = "收下精装书+1 碑+1"
        elseif choiceIdx == 2 then
            if not State.Spend(20) then return false, "金币不足" end
            local k = State.MakeKey(tId, 4)
            State.InvAdd(k, 1)
            State.AddRep(3)
            msg = "获赠典藏书+1 碑+3"
        else
            return false, "无效选择"
        end
    else
        table.remove(list, 1)
        State.Touch()
        return true, msg
    end

    table.remove(list, 1)
    viewCache.evRef = nil
    State.Touch()
    return true, msg
end

return Events
