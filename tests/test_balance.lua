-- ============================================================================
-- test_balance.lua  V1 多日数值平衡压测：N=30 × 20 天无渲染快速模拟
--   策略：
--     1. box1: 只买旧书福袋 + 不主动点升级
--     2. balanced: 买最贵买得起的解锁盲盒 + 买最便宜的升级 + 交付委托 + 扩建新区
--   V17 验收标准：balanced 第 10 天书店星级 ≥ 2★，第 20 天 ≥ 3★，死档数 = 0
-- 运行：python tests/run_lua.py tests/test_balance.lua
-- ============================================================================

local H = dofile("tests/harness.lua")
local Config, State, World = H.Config, H.State, H.World

local N_RUNS = 30
local N_DAYS = 20
local DT = 1 / 15

local function SetupStarterShop()
    H.Hud.EnterBuildMode()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 15, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    H.Hud.ExitBuildMode(false)
    assert(State.IsShopReady() and World.phase == "open")
end

local function BotPlaceFurniture(typeId, rot)
    local ok = State.CanBuyFurniture(typeId)
    if not ok then return false end
    local gc, gr = H.Map.FindAutoSpot(State.data.layout, State.data.zones, typeId, rot or 0)
    if not gc then return false end
    local placed = State.PlaceNewFurniture(typeId, gc, gr, rot or 0)
    if placed then
        H.World.ExitBuildMode()
        H.Map.ApplyLayout(State.data.layout, State.data.zones)
    end
    return placed ~= false
end

local function PlayBotStep(strategy)
    local ps = World.player.state
    if ps == "idle" or ps == "patrol" or ps == "toStock" then
        if World.HasCounterWork() then World.ServeCounter()
        elseif World.HasBarWork() then World.ServeBar() end
    end
    if strategy == "balanced" then
        -- 1. 交付委托
        for idx = #State.data.orders, 1, -1 do
            if State.FindOrderMatch(State.data.orders[idx]) then
                State.DeliverOrder(idx)
            end
        end
        -- 2. 扩建新区（攒够直接扩建）
        for _, z in ipairs(Config.ZONES) do
            if State.CanUnlockZone(z.id) then
                State.UnlockZone(z.id)
            end
        end
        -- 3. 买家具（吧台 / 更多书架 / 展柜 / 阅读桌 / 沙发，遵循场地家具上限）
        if State.CountPlaced("bar") == 0 and State.data.coins >= 180 then
            BotPlaceFurniture("bar", 0)
        elseif State.CountPlaced("shelf") < 8 and State.TotalEmptySlots() <= 2 and State.data.coins >= 100 then
            BotPlaceFurniture("shelf", 0)
        elseif State.CountPlaced("read_table") < 4 and State.data.coins >= 140 then
            BotPlaceFurniture("read_table", 0)
        elseif State.CountPlaced("cabinet") < 4 and State.data.coins >= 360 then
            BotPlaceFurniture("cabinet", 0)
        elseif State.CountPlaced("sofa") < 2 and State.data.coins >= 180 then
            BotPlaceFurniture("sofa", 0)
        end
        -- 4. 买最便宜的升级（留至少 1 盒保底启动金）
        local bestUp, bestCost = nil, math.huge
        for _, up in ipairs(Config.UPGRADES) do
            local c = State.UpgradeCost(up.id)
            if c and c < bestCost then bestUp, bestCost = up.id, c end
        end
        if bestUp and State.data.coins >= bestCost + Config.BOXES[1].cost then
            State.BuyUpgrade(bestUp)
        end
        -- 4.5 达标氛围分与主动申请升星（1~5 星评定）
        local sp = State.StarProgress()
        if sp.nextInfo and State.DecorScore() < (sp.nextInfo.needDecor or 0) and State.data.coins >= 120 then
            local decorOrder = { "globe_stand", "rug_red", "rug_green", "floor_lamp", "plant_tall", "plant_small" }
            for _, dt in ipairs(decorOrder) do
                if State.CanBuyFurniture(dt) and BotPlaceFurniture(dt, 0) then break end
            end
        end
        if State.CanPromoteStar() then
            State.PromoteStar()
        end
    end

    -- 5. 补货缺口大或有余钱时：买最贵买得起的解锁盲盒
    local empty = State.TotalEmptySlots()
    local inv = State.InvTotal()
    if (empty >= 2 and inv < empty + 2) or (strategy == "balanced" and inv < 12) then
        local pickId = 1
        if strategy == "balanced" then
            for i = #Config.BOXES, 1, -1 do
                local b = Config.BOXES[i]
                if State.BoxUnlocked(b.id) and State.data.coins >= b.cost then
                    pickId = b.id
                    break
                end
            end
        end
        local b = Config.BOXES[pickId]
        local c10 = b.cost10 or (b.cost * 10)
        if State.data.coins >= c10 and inv < 4 then
            State.OpenBox(pickId, 10)
        elseif State.data.coins >= b.cost then
            State.OpenBox(pickId, 1)
            if State.InvTotal() < 3 and State.data.coins >= b.cost then State.OpenBox(pickId, 1) end
            if State.InvTotal() < 3 and State.data.coins >= b.cost then State.OpenBox(pickId, 1) end
        end
    end
end

local function Median(t)
    table.sort(t)
    return t[math.ceil(#t / 2)]
end

local results = {}
for _, strategy in ipairs({ "box1", "balanced" }) do
    local lv10Arr, lv20Arr, coinsArr, earnedArr, ordersArr = {}, {}, {}, {}, {}
    local softlocks = 0
    for run = 1, N_RUNS do
        math.randomseed(20000 + run)
        H.Hud.CloseModal()
        H.boxfx:Close()
        State.Load(nil)
        World.Reset()
        SetupStarterShop()
        local lv10 = 1
        for day = 1, N_DAYS do
            local startDay = State.data.day
            local guard = 0
            while State.data.day == startDay and guard < 60 * 60 * 5 do
                if World.phase == "night" or H.Hud.CurrentPanel() == "summary" then
                    H.Hud.CloseModal()
                    World.StartNextDay()
                    break
                end
                World.Update(DT)
                guard = guard + 1
                if guard % 6 == 0 then PlayBotStep(strategy) end
            end
            assert(State.data.day == startDay + 1, strategy .. " run=" .. run .. " day=" .. day .. " 未能在时限内自动跨日")
            if day == 10 then lv10 = State.StoreLevel() end
        end
        local netBooks = State.InvTotal() + State.BooksOnShelves() + #State.data.rentals
        if State.data.coins < Config.BOXES[1].cost and netBooks == 0 then
            softlocks = softlocks + 1
        end
        lv10Arr[#lv10Arr + 1] = lv10
        lv20Arr[#lv20Arr + 1] = State.StoreLevel()
        coinsArr[#coinsArr + 1] = State.data.coins
        earnedArr[#earnedArr + 1] = State.data.stats.earned
        ordersArr[#ordersArr + 1] = State.data.stats.orders or 0
    end
    local ml10, ml20 = Median(lv10Arr), Median(lv20Arr)
    local mc, me, mo = Median(coinsArr), Median(earnedArr), Median(ordersArr)
    results[strategy] = { lv10 = ml10, lv20 = ml20, coins = mc, earned = me, orders = mo, softlocks = softlocks }
    print(string.format("[平衡:%s] 10日星级=%d 20日星级=%d 20日金币=%d 累计营收=%d 完成委托=%d 死档=%d",
        strategy, ml10, ml20, mc, me, mo, softlocks))
    assert(softlocks == 0, strategy .. " 出现破产死档")
end

assert(results.balanced.lv10 >= 2, "V17 验收失败：balanced 第10天书店星级 " .. results.balanced.lv10 .. " < 2")
assert(results.balanced.lv20 >= 3, "V17 验收失败：balanced 第20天书店星级 " .. results.balanced.lv20 .. " < 3")
assert(results.balanced.earned > results.box1.earned, "均衡策略累计营收应高于纯买旧书福袋")
print("[平衡压测] 全部通过")
