-- ============================================================================
-- test_balance.lua  多日数值平衡压测：N=50 × 10 天无渲染快速模拟
--   对比三种策略（只买旧书福袋 / 主买新书盲盒 / 均衡买盒+升级+交付委托）
--   断言零死档/破产，正收益增长，且均衡策略成长优于纯低档策略
-- 运行：python tests/run_lua.py tests/test_balance.lua
-- ============================================================================

local H = dofile("tests/harness.lua")
local Config, State, World, Map, Hud = H.Config, H.State, H.World, H.Map, H.Hud
local boxfx = H.boxfx

local N_RUNS = 50
local N_DAYS = 10
local DT = 1 / 15      -- 经济平衡压测使用 15 FPS 步长（dt <= 0.067s）

local function PlayBotStep(strategy)
    if Hud.IsBlocking() then
        local cp = Hud.CurrentPanel()
        if cp == "shelf" then
            H._clicks = true
            local modal = H.modal
            modal:Render(H.vg)
            -- 补满并关闭
            Hud._ClickKind("alt", 0)
            Hud.CloseModal()
        elseif cp == "summary" then
            Hud._ClickKind("ok", 0)
        elseif boxfx:IsActive() then
            boxfx:Close()
            World.paused = false
        else
            Hud.CloseModal()
        end
        return
    end

    -- 策略 1：均衡策略优先交付委托 & 购买升级
    if strategy == "balanced" then
        for idx = #State.data.orders, 1, -1 do
            if State.FindOrderMatch(State.data.orders[idx]) then
                State.DeliverOrder(idx)
            end
        end
        if State.ShelvesUnlocked() < 4 and State.TotalEmptySlots() <= 2 then
            local c = State.UpgradeCost("shelf")
            if c and State.data.coins >= c + 40 then State.BuyUpgrade("shelf") end
        end
        for _, upId in ipairs({ "speed", "menu", "seat", "sign", "clerk" }) do
            local c = State.UpgradeCost(upId)
            if c and State.data.coins >= c + 90 then
                State.BuyUpgrade(upId)
                break
            end
        end
    end

    -- 策略选盒开盒（优先保持空位有书可卖）
    local empty = State.TotalEmptySlots()
    if empty >= 3 and State.InvTotal() < empty then
        local boxId = 1
        if strategy == "box2" and State.data.coins >= Config.BOXES[2].cost then
            boxId = 2
        elseif strategy == "balanced" then
            if State.data.coins >= 220 then boxId = 3
            elseif State.data.coins >= 100 then boxId = 2 end
        end
        local b = Config.BOXES[boxId]
        if State.data.coins >= b.cost then
            State.OpenBox(boxId)
        end
    end

    -- 自动把库存优先补上空书架
    if State.InvTotal() > 0 and State.TotalEmptySlots() > 0 then
        for i = 1, State.ShelvesUnlocked() do
            if State.ShelfEmptyCount(i) > 0 then State.FillShelf(i) end
        end
    end

    local p = World.player
    if p.moving then return end
    local hint = World.hint
    if hint == "deliver" then
        local seat = Map.seats[World.hintTarget.idx]
        H.TapTile(seat.chair[1], seat.chair[2])
    elseif hint == "queue" then
        H.TapTile(Map.counter.c + 1, Map.counter.r)
    elseif hint == "brew" then
        H.TapTile(Map.bar.c + 1, Map.bar.r)
    elseif hint == "stock" then
        local s = Map.shelves[World.hintTarget.idx]
        H.TapTile(s.c, s.r)
    elseif #World.orders == 0 and not (p.c == Map.counter.staff[1] and p.r == Map.counter.staff[2]) then
        H.TapTile(Map.counter.c + 1, Map.counter.r)
    end
end

local function Median(t)
    table.sort(t)
    return t[math.ceil(#t / 2)]
end

local results = {}
for _, strategy in ipairs({ "box1", "box2", "balanced" }) do
    local coinsArr, repArr, earnedArr, ordersArr = {}, {}, {}, {}
    local softlocks = 0
    for run = 1, N_RUNS do
        math.randomseed(10000 + run)
        Hud.CloseModal()
        boxfx:Close()
        State.Load(nil)
        World.Reset()
        for day = 1, N_DAYS do
            local guard = 0
            while World.phase ~= "closed" and guard < 60 * 60 * 5 do
                World.Update(DT)
                guard = guard + 1
                if guard % 5 == 0 then PlayBotStep(strategy) end
            end
            assert(World.phase == "closed", strategy .. " run=" .. run .. " day=" .. day .. " 未能在时限内打烊")
            Hud.CloseModal()
            if day < N_DAYS then
                World.StartNextDay()
            end
        end
        local netBooks = State.InvTotal() + State.BooksOnShelves() + #State.data.rentals
        if State.data.coins < Config.BOXES[1].cost and netBooks == 0 then
            softlocks = softlocks + 1
        end
        coinsArr[#coinsArr + 1] = State.data.coins
        repArr[#repArr + 1] = State.data.rep
        earnedArr[#earnedArr + 1] = State.data.stats.earned
        ordersArr[#ordersArr + 1] = State.data.stats.orders or 0
    end
    local mc, mr, me, mo = Median(coinsArr), Median(repArr), Median(earnedArr), Median(ordersArr)
    results[strategy] = { coins = mc, rep = mr, earned = me, orders = mo, softlocks = softlocks }
    print(string.format("[平衡:%s] 10日中位 金币=%d 口碑=%d 累计营收=%d 完成委托=%d 死档=%d",
        strategy, mc, mr, me, mo, softlocks))
    assert(softlocks == 0, strategy .. " 出现破产死档")
    assert(me >= 1200, strategy .. " 10日累计营收过低: " .. me)
end

assert(results.balanced.earned > results.box1.earned, "均衡策略累计营收应高于纯买旧书福袋")
assert(results.balanced.rep >= results.box1.rep, "均衡策略口碑应高于纯买旧书福袋")
print("[平衡压测] 全部通过")
