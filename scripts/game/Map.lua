-- ============================================================================
-- Map.lua  V5 自由建造大地图（18 × 28，8 世界像素/格 = 144 × 224）+ 动态 BFS 防堵检测
--
--   r=0..1     后墙（3 扇大拱窗在 col 2-4, 7-9, 13-15）
--   r=2..11    Z3 典藏室 (c=0..8)   |  Z4 书廊 (c=9..17)
--   r=12..23   Z1 前厅   (c=0..10)  |  Z2 阅读角 (c=11..17)
--   r=24       前墙 + 门 (c=8..9)
--   r=25..27   人行道 + 路灯 + 行道树 + 行人
-- ============================================================================

local Config = require("game/Config")

local Map = {}

local COLS, ROWS = 18, 28
Map.COLS, Map.ROWS = COLS, ROWS
Map.SHELF_CAP = 17
Map.SEAT_CAP = 8
Map.CABINET_CAP = 4

local function Idx(c, r) return r * COLS + c + 1 end
Map.Idx = Idx

function Map.IdxToTile(i)
    local z = i - 1
    return z % COLS, z // COLS
end

-- 4 阶完整围合店铺尺寸（以正门 x=72, c=8..9 为中心对称扩建，保留原室内家具不动）
Map.STAGE_ORDER = { "front", "reading", "gallery", "corridor" }
Map.STAGES = {
    [1] = {
        id = "front", name = "街角小书铺",
        c0 = 4, c1 = 13, r0 = 12, r1 = 23,
        x0 = 32, x1 = 112, y0 = 96, wallTopY = 64,
        windows = { 37, 83 }, frames = {}, clockX = 68,
        trees = { 44, 84 }, lamps = { 31, 105 },
        defCx = 72, defCy = 150, defZ = 4.2,
    },
    [2] = {
        id = "reading", name = "临街书屋",
        c0 = 2, c1 = 15, r0 = 10, r1 = 23,
        x0 = 16, x1 = 128, y0 = 80, wallTopY = 48,
        windows = { 22, 98 }, frames = { 50, 82 }, clockX = 68,
        trees = { 38, 90 }, lamps = { 18, 118 },
        defCx = 72, defCy = 142, defZ = 3.8,
    },
    [3] = {
        id = "gallery", name = "复古沙龙馆",
        c0 = 1, c1 = 16, r0 = 6, r1 = 23,
        x0 = 8, x1 = 136, y0 = 48, wallTopY = 16,
        windows = { 14, 60, 106 }, frames = { 43 }, clockX = 91,
        trees = { 34, 94 }, lamps = { 11, 125 },
        defCx = 72, defCy = 126, defZ = 3.5,
    },
    [4] = {
        id = "corridor", name = "传世藏书殿",
        c0 = 0, c1 = 17, r0 = 2, r1 = 23,
        x0 = 0, x1 = 144, y0 = 16, wallTopY = -16,
        windows = { 12, 60, 108 }, frames = { 42 }, clockX = 92,
        trees = { 32, 96 }, lamps = { 4, 132 },
        defCx = 72, defCy = 110, defZ = 3.5,
    },
}

Map.ZONES = {
    front    = Map.STAGES[1],
    reading  = Map.STAGES[2],
    gallery  = Map.STAGES[3],
    corridor = Map.STAGES[4],
}

-- 固定建筑元素（按 4 阶最大房间兜底）
Map.windows = { 2, 7, 13 }
Map.wallFrames = { 5, 11 }
Map.door = { { 8, 24 }, { 9, 24 } }
Map.streetLamps = { { 4, 25 }, { 13, 25 } }
Map.trees = { { 5, 25 }, { 11, 25 } }

-- 由 Map.ApplyLayout 动态填充的家具与功能位表
Map.layoutItems = {}
Map.shelves = {}      -- 按 bindId (1..SHELF_CAP) 索引，未摆为 nil
Map.seats = {}        -- 按 seatIdx (1..SEAT_CAP) 索引，未摆为 nil
Map.cabinets = {}     -- 按 bindId (1..CABINET_CAP) 索引，未摆为 nil
Map.trophyCases = {}  -- 按 bindId (1..TROPHY_CASE_COUNT) 索引，未摆为 nil
Map.merchRacks = {}   -- 按 bindId (1..MERCH_RACK_COUNT) 索引，未摆为 nil
Map.counter = nil     -- 唯一收银台
Map.bar = nil         -- 唯一吧台
Map.sofas = {}
Map.floorLamps = {}
Map.plants = {}
Map.rugs = {}
Map.globes = {}

local kindGrid = {}
local refGrid = {}
local blocked = {}
local curZones = { front = true }
local curStage = 1
local patrolList = {}

function Map.StageFromZones(zones)
    if not zones then return 1 end
    local s = 1
    for i = 2, #Map.STAGE_ORDER do
        if zones[Map.STAGE_ORDER[i]] == true then
            s = i
        else
            break
        end
    end
    return s
end

function Map.CurrentStage()
    return curStage
end

function Map.StageBounds(stage)
    return Map.STAGES[stage or curStage] or Map.STAGES[1]
end

local function IsTileInStage(stage, c, r)
    local st = Map.STAGES[stage or 1] or Map.STAGES[1]
    return c >= st.c0 and c <= st.c1 and r >= st.r0 and r <= st.r1
end

local function IsZoneOpen(zones, zid)
    local stage = Map.StageFromZones(zones)
    local req = 1
    for i, name in ipairs(Map.STAGE_ORDER) do
        if name == zid then req = i break end
    end
    return stage >= req
end

function Map.ZoneOfTile(c, r)
    if r == 24 then return "frontwall" end
    if r >= 25 then return "street" end
    for i = 1, #Map.STAGES do
        local st = Map.STAGES[i]
        if c >= st.c0 and c <= st.c1 and r >= st.r0 and r <= st.r1 then
            return st.id
        end
    end
    return "wall"
end

function Map.ZoneCenter(zid)
    local z = Map.ZONES[zid] or Map.STAGES[1]
    return (z.c0 + z.c1 + 1) * 4, (z.r0 + z.r1 + 1) * 4
end

function Map.InBounds(c, r)
    return c >= 0 and c < COLS and r >= 0 and r < ROWS
end

function Map.IsInterior(c, r, stage)
    return IsTileInStage(stage or curStage, c, r)
end

function Map.ItemFootprint(typeId, rot)
    local def = Config.Find(Config.FURNITURE, typeId)
    if not def then return 1, 1 end
    local r = (rot or 0) % 2
    if def.rotatable and r == 1 then
        return def.h, def.w
    end
    return def.w, def.h
end

local function SetCell(c, r, kind, ref, forceBlock)
    if not Map.InBounds(c, r) then return end
    local i = Idx(c, r)
    kindGrid[i] = kind
    refGrid[i] = ref
    if forceBlock ~= nil then
        blocked[i] = forceBlock
    else
        blocked[i] = not (kind == "floor" or kind == "door")
    end
end

function Map.IsWalkable(c, r)
    if not Map.InBounds(c, r) then return false end
    return not blocked[Idx(c, r)]
end

function Map.Kind(c, r)
    if not Map.InBounds(c, r) then return nil, nil end
    local i = Idx(c, r)
    return kindGrid[i], refGrid[i]
end

-- 计算矩形 (c, r, w, h) 周围一圈可通行邻接格
local function CollectPerimeter(c, r, w, h, out, preferBelow)
    out = out or {}
    for k = #out, 1, -1 do out[k] = nil end
    local function push(tc, tr)
        if Map.IsInterior(tc, tr) and Map.IsWalkable(tc, tr) then
            out[#out + 1] = { tc, tr }
        end
    end
    if preferBelow then
        for dx = 0, w - 1 do push(c + dx, r + h) end
        for dx = 0, w - 1 do push(c + dx, r - 1) end
    else
        for dx = 0, w - 1 do push(c + dx, r - 1) end
        for dx = 0, w - 1 do push(c + dx, r + h) end
    end
    for dy = 0, h - 1 do push(c - 1, r + dy) end
    for dy = 0, h - 1 do push(c + w, r + dy) end
    return out
end

local function ClearTable(t)
    for k in pairs(t) do t[k] = nil end
end

local function ClearArray(t)
    for i = #t, 1, -1 do t[i] = nil end
end

local function BuildGridFromLayout(layout, zones)
    curZones = zones or { front = true }
    curStage = Map.StageFromZones(curZones)
    for r = 0, ROWS - 1 do
        for c = 0, COLS - 1 do
            if r >= 25 then
                SetCell(c, r, "street", nil, true)
            elseif IsTileInStage(curStage, c, r) then
                SetCell(c, r, "floor", nil, false)
            else
                SetCell(c, r, "wall", nil, true)
            end
        end
    end
    for _, d in ipairs(Map.door) do SetCell(d[1], d[2], "door", nil, false) end

    if layout then
        for _, item in ipairs(layout) do
            local def = Config.Find(Config.FURNITURE, item.type)
            if def and def.layer ~= "rug" then
                local w, h = Map.ItemFootprint(item.type, item.rot or 0)
                local kind = item.type
                if kind == "book_table" then kind = "shelf" end
                if kind == "read_table" then kind = "table" end
                local ref = item.bindId or item.uid
                for dy = 0, h - 1 do
                    for dx = 0, w - 1 do
                        SetCell(item.c + dx, item.r + dy, kind, ref, true)
                    end
                end
            end
        end
    end
end

-- 应用自由建造布局并刷新所有运行期结构
function Map.ApplyLayout(layout, zones)
    BuildGridFromLayout(layout, zones)

    ClearArray(Map.layoutItems)
    ClearTable(Map.shelves)
    ClearTable(Map.seats)
    ClearTable(Map.cabinets)
    ClearTable(Map.trophyCases)
    ClearTable(Map.merchRacks)
    Map.counter = nil
    Map.bar = nil
    ClearArray(Map.sofas)
    ClearArray(Map.floorLamps)
    ClearArray(Map.plants)
    ClearArray(Map.rugs)
    ClearArray(Map.globes)

    if layout then
        for _, item in ipairs(layout) do
            local def = Config.Find(Config.FURNITURE, item.type)
            if def then
                local rot = (item.rot or 0) % (def.rotatable and 2 or 1)
                local w, h = Map.ItemFootprint(item.type, rot)
                local z = Map.ZoneOfTile(item.c, item.r)
                local resolved = {
                    uid = item.uid,
                    type = item.type,
                    c = item.c,
                    r = item.r,
                    w = w,
                    h = h,
                    rot = rot,
                    bindId = item.bindId,
                    layer = def.layer,
                    zone = z,
                }
                Map.layoutItems[#Map.layoutItems + 1] = resolved

                if def.layer == "rug" then
                    Map.rugs[#Map.rugs + 1] = resolved
                elseif item.type == "shelf" or item.type == "book_table" then
                    local bid = item.bindId or 1
                    local acc = CollectPerimeter(item.c, item.r, w, h, {}, true)
                    Map.shelves[bid] = {
                        id = bid,
                        uid = item.uid,
                        c = item.c,
                        r = item.r,
                        w = w,
                        h = h,
                        rot = rot,
                        wall = (item.r <= 2),
                        style = (item.type == "book_table") and "table" or ((rot == 1) and "vertical" or "shelf"),
                        zone = z,
                        access = acc,
                    }
                elseif item.type == "cabinet" then
                    local bid = item.bindId or 1
                    Map.cabinets[bid] = {
                        id = bid,
                        uid = item.uid,
                        c = item.c,
                        r = item.r,
                        w = w,
                        h = h,
                        rot = rot,
                        zone = z,
                        access = CollectPerimeter(item.c, item.r, w, h, {}, true),
                    }
                elseif item.type == "trophy_case" then
                    local bid = item.bindId or 1
                    Map.trophyCases[bid] = {
                        id = bid,
                        uid = item.uid,
                        c = item.c,
                        r = item.r,
                        w = w,
                        h = h,
                        rot = rot,
                        zone = z,
                        access = CollectPerimeter(item.c, item.r, w, h, {}, true),
                    }
                elseif item.type == "merch_rack" then
                    local bid = item.bindId or 1
                    Map.merchRacks[bid] = {
                        id = bid,
                        uid = item.uid,
                        c = item.c,
                        r = item.r,
                        w = w,
                        h = h,
                        rot = rot,
                        zone = z,
                        access = CollectPerimeter(item.c, item.r, w, h, {}, true),
                    }
                elseif item.type == "read_table" then
                    local bid = item.bindId or 1
                    local perim = CollectPerimeter(item.c, item.r, w, h, {}, true)
                    local s1Idx = (bid - 1) * 2 + 1
                    local s2Idx = s1Idx + 1
                    local p1 = perim[1] or { item.c, math.max(2, item.r - 1) }
                    local p2 = perim[2] or perim[1] or { math.min(COLS - 1, item.c + w - 1), math.max(2, item.r - 1) }
                    local tc1, tr1 = item.c, item.r
                    local tc2, tr2 = (w >= 2) and (item.c + 1) or item.c, (h >= 2) and (item.r + 1) or item.r
                    local function makeFace(pc, pr, tc, tr)
                        if math.abs(pc - tc) >= math.abs(pr - tr) then
                            return (pc < tc) and "right" or "left"
                        else
                            return (pr < tr) and "down" or "up"
                        end
                    end
                    local seat1 = {
                        id = s1Idx, uid = item.uid,
                        chair = { p1[1], p1[2] }, table = { tc1, tr1 },
                        face = makeFace(p1[1], p1[2], tc1, tr1),
                        zone = z, adj = {},
                    }
                    local seat2 = {
                        id = s2Idx, uid = item.uid,
                        chair = { p2[1], p2[2] }, table = { tc2, tr2 },
                        face = makeFace(p2[1], p2[2], tc2, tr2),
                        zone = z, adj = {},
                    }
                    for _, seat in ipairs({ seat1, seat2 }) do
                        seat.adj[1] = { seat.chair[1], seat.chair[2] }
                        local cc, cr = seat.chair[1], seat.chair[2]
                        for _, d in ipairs({ { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }) do
                            local nc, nr = cc + d[1], cr + d[2]
                            if Map.IsWalkable(nc, nr) then
                                seat.adj[#seat.adj + 1] = { nc, nr }
                            end
                        end
                    end
                    Map.seats[s1Idx] = seat1
                    Map.seats[s2Idx] = seat2
                elseif item.type == "counter" then
                    local staffTile = { item.c + w // 2, item.r - 1 }
                    if not (Map.IsInterior(staffTile[1], staffTile[2]) and Map.IsWalkable(staffTile[1], staffTile[2])) then
                        local per = CollectPerimeter(item.c, item.r, w, h, {}, false)
                        staffTile = per[1] or { item.c, math.max(2, item.r - 1) }
                    end
                    local queue = {}
                    for dy = 0, w - 1 do
                        local qx, qy = item.c + dy, item.r + h
                        if Map.IsInterior(qx, qy) and Map.IsWalkable(qx, qy)
                            and not (qx == staffTile[1] and qy == staffTile[2]) then
                            queue[#queue + 1] = { qx, qy }
                        end
                    end
                    local per = CollectPerimeter(item.c, item.r, w, h, {}, true)
                    for _, pt in ipairs(per) do
                        if #queue >= 6 then break end
                        if not (pt[1] == staffTile[1] and pt[2] == staffTile[2]) then
                            local dup = false
                            for _, q in ipairs(queue) do
                                if q[1] == pt[1] and q[2] == pt[2] then dup = true break end
                            end
                            if not dup then queue[#queue + 1] = pt end
                        end
                    end
                    if #queue == 0 then
                        queue[1] = { staffTile[1], staffTile[2] }
                    end
                    Map.counter = {
                        uid = item.uid,
                        c = item.c, r = item.r, w = w, h = h, rot = rot,
                        staff = staffTile,
                        queue = queue,
                    }
                elseif item.type == "bar" then
                    local staffTile = { item.c + w // 2, item.r - 1 }
                    if not (Map.IsInterior(staffTile[1], staffTile[2]) and Map.IsWalkable(staffTile[1], staffTile[2])) then
                        local per = CollectPerimeter(item.c, item.r, w, h, {}, false)
                        staffTile = per[1] or { item.c, math.max(2, item.r - 1) }
                    end
                    Map.bar = {
                        uid = item.uid,
                        c = item.c, r = item.r, w = w, h = h, rot = rot,
                        staff = staffTile,
                    }
                elseif item.type == "sofa" then
                    Map.sofas[#Map.sofas + 1] = resolved
                elseif item.type == "floor_lamp" then
                    Map.floorLamps[#Map.floorLamps + 1] = resolved
                elseif item.type == "plant_tall" or item.type == "plant_small" then
                    Map.plants[#Map.plants + 1] = resolved
                elseif item.type == "globe_stand" then
                    Map.globes[#Map.globes + 1] = resolved
                end
            end
        end
    end

    -- 刷新店长巡逻点（仅取当前店面范围内可行走坐标）
    ClearArray(patrolList)
    local candidates = {
        { 6, 19 }, { 11, 19 }, { 8, 17 }, { 6, 15 }, { 11, 15 },
        { 3, 18 }, { 14, 18 }, { 4, 11 }, { 13, 11 },
        { 4, 7 }, { 13, 7 }, { 8, 5 },
    }
    for _, pt in ipairs(candidates) do
        if IsTileInStage(curStage, pt[1], pt[2]) and Map.IsWalkable(pt[1], pt[2]) then
            patrolList[#patrolList + 1] = pt
        end
    end
    if #patrolList == 0 then
        local st = Map.StageBounds(curStage)
        for r = st.r1 - 1, st.r0, -1 do
            for c = st.c0, st.c1 do
                if Map.IsWalkable(c, r) then
                    patrolList[#patrolList + 1] = { c, r }
                    if #patrolList >= 4 then break end
                end
            end
            if #patrolList >= 4 then break end
        end
    end
end

function Map.RebuildWalkable(zones, layout)
    if layout ~= nil then
        Map.ApplyLayout(layout, zones)
    else
        Map.ApplyLayout(Map.layoutItems, zones)
    end
end

function Map.PatrolPoints()
    return patrolList
end

function Map.ItemAt(c, r)
    if not Map.IsInterior(c, r) then return nil end
    local rugMatch = nil
    for i = #Map.layoutItems, 1, -1 do
        local it = Map.layoutItems[i]
        if c >= it.c and c < it.c + it.w and r >= it.r and r < it.r + it.h then
            if it.layer ~= "rug" then return it end
            if not rugMatch then rugMatch = it end
        end
    end
    return rugMatch
end

-- ---------------------------------------------------------------- BFS 寻路
local prev, visited, queueBuf = {}, {}, {}
local visitStamp = 0
local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function Map.FindPath(sc, sr, gc, gr)
    if not Map.InBounds(gc, gr) then return nil end
    if sc == gc and sr == gr then return {} end
    visitStamp = visitStamp + 1
    local start, goal = Idx(sc, sr), Idx(gc, gr)
    local head, tail = 1, 1
    queueBuf[1] = start
    visited[start] = visitStamp
    prev[start] = 0
    local found = false
    while head <= tail do
        local cur = queueBuf[head]
        head = head + 1
        local cc, cr = Map.IdxToTile(cur)
        for _, d in ipairs(DIRS) do
            local nc, nr = cc + d[1], cr + d[2]
            if Map.InBounds(nc, nr) then
                local ni = Idx(nc, nr)
                if visited[ni] ~= visitStamp and (ni == goal or not blocked[ni]) then
                    visited[ni] = visitStamp
                    prev[ni] = cur
                    if ni == goal then
                        found = true
                        break
                    end
                    tail = tail + 1
                    queueBuf[tail] = ni
                end
            end
        end
        if found then break end
    end
    if not found then return nil end
    local rev, n = {}, 0
    local cur = goal
    while cur ~= start and cur ~= 0 do
        n = n + 1
        rev[n] = cur
        cur = prev[cur]
    end
    local path = {}
    for k = n, 1, -1 do path[#path + 1] = rev[k] end
    return path
end

function Map.Nearest(list, c, r)
    if not list then return nil end
    local best, bestD = nil, math.huge
    for _, t in ipairs(list) do
        if Map.IsWalkable(t[1], t[2]) then
            local d = math.abs(t[1] - c) + math.abs(t[2] - r)
            if d < bestD then best, bestD = t, d end
        end
    end
    return best
end

-- ---------------------------------------------------------------- 自由建造：合法性 & 防堵门连通性校验
local simBlocked = {}
local simVis = {}
local simQueue = {}
local simStamp = 0

local function SimBlocked(c, r, zones, items, layerCheck)
    if not Map.IsInterior(c, r) then return true end
    if not IsZoneOpen(zones, Map.ZoneOfTile(c, r)) then return true end
    if layerCheck == false then return false end
    return false
end

local FUNCTIONAL_TYPES = {
    counter = true,
    shelf = true,
    book_table = true,
    read_table = true,
    bar = true,
    cabinet = true,
    trophy_case = true,
    merch_rack = true,
}

function Map.ValidatePlacement(layout, zones, candidate, ignoreUid)
    local def = candidate and Config.Find(Config.FURNITURE, candidate.type)
    if not def then return false, "未知家具" end
    local w, h = Map.ItemFootprint(candidate.type, candidate.rot or 0)
    local c0, r0 = candidate.c, candidate.r
    local stage = Map.StageFromZones(zones)
    local st = Map.StageBounds(stage)
    if c0 < st.c0 or c0 + w - 1 > st.c1 or r0 < st.r0 or r0 + h - 1 > st.r1 then
        return false, "超出当前店面范围"
    end

    -- 检查是否堵门（正门前 2×2 落脚区 c=8..9, r=22..23）
    for dy = 0, h - 1 do
        for dx = 0, w - 1 do
            local tc, tr = c0 + dx, r0 + dy
            if def.layer ~= "rug" and (tc == 8 or tc == 9) and (tr == 22 or tr == 23) then
                return false, "门口区域需保留过道"
            end
        end
    end

    -- 构造模拟放置列表并检查同层重叠
    local merged = {}
    if layout then
        for _, it in ipairs(layout) do
            if it.uid ~= ignoreUid then
                local idef = Config.Find(Config.FURNITURE, it.type)
                if idef and idef.layer == def.layer then
                    local iw, ih = Map.ItemFootprint(it.type, it.rot or 0)
                    if not (c0 + w <= it.c or it.c + iw <= c0 or r0 + h <= it.r or it.r + ih <= r0) then
                        return false, "与其他家具重叠"
                    end
                end
                merged[#merged + 1] = it
            end
        end
    end
    merged[#merged + 1] = { uid = candidate.uid or -1, type = candidate.type, c = c0, r = r0, rot = candidate.rot or 0 }

    -- 地毯不阻挡通行，重叠校验通过即可
    if def.layer == "rug" then
        return true, nil
    end

    -- 临时构建可行走网格：从门口 (8, 23) 做 BFS，验证当前店面所有功能家具至少有一侧可到达
    for i = 1, COLS * ROWS do simBlocked[i] = true end
    for r = st.r0, st.r1 do
        for c = st.c0, st.c1 do
            simBlocked[Idx(c, r)] = false
        end
    end
    for _, it in ipairs(merged) do
        local idef = Config.Find(Config.FURNITURE, it.type)
        if idef and idef.layer ~= "rug" then
            local iw, ih = Map.ItemFootprint(it.type, it.rot or 0)
            for dy = 0, ih - 1 do
                for dx = 0, iw - 1 do
                    simBlocked[Idx(it.c + dx, it.r + dy)] = true
                end
            end
        end
    end

    local start = Idx(8, 23)
    if simBlocked[start] then return false, "门口被堵住" end
    simStamp = simStamp + 1
    local head, tail = 1, 1
    simQueue[1] = start
    simVis[start] = simStamp
    while head <= tail do
        local cur = simQueue[head]
        head = head + 1
        local cc, cr = Map.IdxToTile(cur)
        for _, d in ipairs(DIRS) do
            local nc, nr = cc + d[1], cr + d[2]
            if nc >= st.c0 and nc <= st.c1 and nr >= st.r0 and nr <= st.r1 then
                local ni = Idx(nc, nr)
                if simVis[ni] ~= simStamp and not simBlocked[ni] then
                    simVis[ni] = simStamp
                    tail = tail + 1
                    simQueue[tail] = ni
                end
            end
        end
    end

    for _, it in ipairs(merged) do
        if FUNCTIONAL_TYPES[it.type] then
            local iw, ih = Map.ItemFootprint(it.type, it.rot or 0)
            local reachCount = 0
            local function chk(tc, tr)
                if tc >= st.c0 and tc <= st.c1 and tr >= st.r0 and tr <= st.r1 then
                    if simVis[Idx(tc, tr)] == simStamp then reachCount = reachCount + 1 end
                end
            end
            for dx = 0, iw - 1 do
                chk(it.c + dx, it.r - 1)
                chk(it.c + dx, it.r + ih)
            end
            for dy = 0, ih - 1 do
                chk(it.c - 1, it.r + dy)
                chk(it.c + iw, it.r + dy)
            end
            if reachCount == 0 then
                return false, "此处会堵死家具过道，请留出通道"
            end
        end
    end

    return true, nil
end

-- 为选购的新家具自动寻找一个不碰撞、不堵路的舒适落点
function Map.FindAutoSpot(layout, zones, typeId, rot)
    local rRot = rot or 0
    local stage = Map.StageFromZones(zones)
    local st = Map.StageBounds(stage)
    local anchors = {
        counter     = { { 5, 20 }, { 4, 20 }, { 10, 20 } },
        bar         = { { 10, 20 }, { 11, 20 }, { 4, 20 } },
        shelf       = { { 5, 14 }, { 10, 14 }, { 5, 17 }, { 10, 17 }, { 7, 13 }, { 3, 12 }, { 12, 12 }, { 2, 7 } },
        read_table  = { { 10, 16 }, { 10, 18 }, { 5, 16 }, { 12, 15 }, { 3, 15 } },
        book_table  = { { 7, 15 }, { 5, 15 }, { 10, 15 }, { 4, 8 } },
        cabinet     = { { 5, 13 }, { 10, 13 }, { 3, 8 }, { 12, 8 } },
        trophy_case = { { 10, 11 }, { 4, 11 }, { 12, 11 } },
        merch_rack  = { { 7, 17 }, { 4, 17 }, { 11, 17 } },
        sofa        = { { 11, 14 }, { 5, 13 }, { 3, 11 } },
        rug_red     = { { 4, 15 }, { 5, 18 } },
        rug_green   = { { 9, 15 }, { 5, 14 } },
        rug_blue    = { { 6, 15 }, { 10, 14 } },
    }
    local candList = anchors[typeId]
    if candList then
        for _, pt in ipairs(candList) do
            local ok = Map.ValidatePlacement(layout, zones, { type = typeId, c = pt[1], r = pt[2], rot = rRot })
            if ok then return pt[1], pt[2] end
        end
    end
    for r = st.r1 - 1, st.r0, -1 do
        for c = st.c0, st.c1 do
            local ok = Map.ValidatePlacement(layout, zones, { type = typeId, c = c, r = r, rot = rRot })
            if ok then return c, r end
        end
    end
    return nil, nil
end

Map.ApplyLayout({}, { front = true })

return Map
