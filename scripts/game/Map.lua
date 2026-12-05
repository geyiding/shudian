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

-- 4 个经营分区矩形
Map.ZONES = {
    front    = { id = "front",    c0 = 0,  r0 = 12, c1 = 10, r1 = 23 },
    reading  = { id = "reading",  c0 = 11, r0 = 12, c1 = 17, r1 = 23 },
    gallery  = { id = "gallery",  c0 = 0,  r0 = 2,  c1 = 8,  r1 = 11 },
    corridor = { id = "corridor", c0 = 9,  r0 = 2,  c1 = 17, r1 = 11 },
}

-- 固定建筑元素
Map.windows = { 2, 7, 13 }
Map.wallFrames = { 5, 11 }
Map.door = { { 8, 24 }, { 9, 24 } }
Map.streetLamps = { { 2, 25 }, { 15, 25 } }
Map.trees = { { 5, 25 }, { 12, 25 } }

-- 由 Map.ApplyLayout 动态填充的家具与功能位表
Map.layoutItems = {}
Map.shelves = {}      -- 按 bindId (1..SHELF_CAP) 索引，未摆为 nil
Map.seats = {}        -- 按 seatIdx (1..SEAT_CAP) 索引，未摆为 nil
Map.cabinets = {}     -- 按 bindId (1..CABINET_CAP) 索引，未摆为 nil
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
local patrolList = {}

local function IsZoneOpen(zones, zid)
    if not zid or zid == "front" then return true end
    return zones ~= nil and zones[zid] == true
end

function Map.ZoneOfTile(c, r)
    if r <= 1 then return "wall" end
    if r == 24 then return "frontwall" end
    if r >= 25 then return "street" end
    if r >= 12 then
        return (c <= 10) and "front" or "reading"
    else
        return (c <= 8) and "gallery" or "corridor"
    end
end

function Map.ZoneCenter(zid)
    local z = Map.ZONES[zid] or Map.ZONES.front
    return (z.c0 + z.c1 + 1) * 4, (z.r0 + z.r1 + 1) * 4
end

function Map.InBounds(c, r)
    return c >= 0 and c < COLS and r >= 0 and r < ROWS
end

function Map.IsInterior(c, r)
    return c >= 0 and c < COLS and r >= 2 and r <= 23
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
    for r = 0, ROWS - 1 do
        for c = 0, COLS - 1 do
            if r <= 1 or r == 24 then
                SetCell(c, r, "wall", nil, true)
            elseif r >= 25 then
                SetCell(c, r, "street", nil, true)
            else
                local z = Map.ZoneOfTile(c, r)
                local open = IsZoneOpen(curZones, z)
                SetCell(c, r, "floor", nil, not open)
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

    -- 刷新店长巡逻点（仅取已开放且可行走坐标）
    ClearArray(patrolList)
    local candidates = {
        { 5, 19, "front" }, { 8, 19, "front" }, { 3, 16, "front" }, { 6, 15, "front" },
        { 13, 18, "reading" }, { 15, 15, "reading" },
        { 4, 6, "gallery" }, { 4, 9, "gallery" },
        { 12, 6, "corridor" }, { 14, 9, "corridor" },
    }
    for _, pt in ipairs(candidates) do
        if IsZoneOpen(curZones, pt[3]) and Map.IsWalkable(pt[1], pt[2]) then
            patrolList[#patrolList + 1] = pt
        end
    end
    if #patrolList == 0 then
        for r = 22, 12, -1 do
            for c = 0, 10 do
                if Map.IsWalkable(c, r) then
                    patrolList[#patrolList + 1] = { c, r, "front" }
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
}

function Map.ValidatePlacement(layout, zones, candidate, ignoreUid)
    local def = candidate and Config.Find(Config.FURNITURE, candidate.type)
    if not def then return false, "未知家具" end
    local w, h = Map.ItemFootprint(candidate.type, candidate.rot or 0)
    local c0, r0 = candidate.c, candidate.r
    if c0 < 0 or c0 + w > COLS or r0 < 2 or r0 + h > 24 then
        return false, "超出室内墙壁范围"
    end

    -- 检查覆盖格是否已解锁 & 是否堵门（正门前 2×2 落脚区 c=8..9, r=22..23）
    for dy = 0, h - 1 do
        for dx = 0, w - 1 do
            local tc, tr = c0 + dx, r0 + dy
            local z = Map.ZoneOfTile(tc, tr)
            if not IsZoneOpen(zones, z) then
                return false, "需先扩建该区域"
            end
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

    -- 临时构建可行走网格：从门口 (8, 23) 做 BFS，验证所有功能家具至少有一侧可到达
    for i = 1, COLS * ROWS do simBlocked[i] = true end
    for r = 2, 23 do
        for c = 0, COLS - 1 do
            if IsZoneOpen(zones, Map.ZoneOfTile(c, r)) then
                simBlocked[Idx(c, r)] = false
            end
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
            if nc >= 0 and nc < COLS and nr >= 2 and nr <= 23 then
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
                if tc >= 0 and tc < COLS and tr >= 2 and tr <= 23 then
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
    -- 按常见推荐站位优先搜索，再退化全图扫描
    local anchors = {
        counter    = { { 2, 20 }, { 1, 20 }, { 1, 19 }, { 5, 19 } },
        bar        = { { 12, 20 }, { 7, 20 }, { 11, 20 }, { 6, 19 } },
        shelf      = { { 1, 14 }, { 4, 14 }, { 1, 17 }, { 4, 17 }, { 7, 14 }, { 12, 13 }, { 1, 3 } },
        read_table = { { 7, 16 }, { 7, 18 }, { 14, 16 }, { 14, 19 }, { 2, 17 } },
        book_table = { { 7, 14 }, { 10, 8 }, { 14, 8 }, { 4, 14 } },
        cabinet    = { { 1, 4 }, { 5, 4 }, { 1, 8 }, { 5, 8 }, { 1, 13 } },
        sofa       = { { 12, 14 }, { 3, 6 }, { 7, 14 }, { 2, 13 } },
        rug_red    = { { 2, 15 }, { 1, 19 }, { 2, 4 } },
        rug_green  = { { 6, 15 }, { 13, 15 }, { 2, 14 } },
        rug_blue   = { { 12, 14 }, { 2, 15 }, { 6, 19 } },
    }
    local candList = anchors[typeId]
    if candList then
        for _, pt in ipairs(candList) do
            local ok = Map.ValidatePlacement(layout, zones, { type = typeId, c = pt[1], r = pt[2], rot = rRot })
            if ok then return pt[1], pt[2] end
        end
    end
    for r = 13, 21 do
        for c = 1, 16 do
            local ok = Map.ValidatePlacement(layout, zones, { type = typeId, c = c, r = r, rot = rRot })
            if ok then return c, r end
        end
    end
    for r = 2, 22 do
        for c = 0, COLS - 1 do
            local ok = Map.ValidatePlacement(layout, zones, { type = typeId, c = c, r = r, rot = rRot })
            if ok then return c, r end
        end
    end
    return nil, nil
end

Map.ApplyLayout({}, { front = true })

return Map
