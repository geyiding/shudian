-- ============================================================================
-- Map.lua  书店格子地图（10 × 14，竖屏）+ 家具布局 + BFS 寻路
--
--        0  1  2  3  4  5  6  7  8  9
--   0    #  #  #  #  #  #  #  #  #  #     墙（窗户在 2/5/8 列）
--   1    A  A  .  B  B  .  C  C  .  p     靠墙书架 A B C，p=盆栽
--   2    .  .  .  .  .  .  .  .  .  .
--   3    .  D  D  .  .  .  E  E  .  .     岛式书架 D E
--   4    .  .  .  .  .  .  .  .  .  .
--   5    .  F  F  .  .  .  h  T  h  .     岛式书架 F；座位 h + 桌子 T
--   6    .  .  .  .  .  .  .  .  .  .
--   7    .  .  .  .  .  .  h  T  h  .     座位
--   8    .  .  .  .  .  .  .  .  .  .
--   9    .  $  .  .  .  .  .  .  b  .     $=收银站位  b=吧台站位
--  10    K  K  K  .  .  .  .  R  R  R     收银台 K，饮品吧台 R
--  11    .  q  q  q  q  q  q  .  .  .     q=排队位（从左往右）
--  12    p  .  .  .  .  .  .  .  .  p
--  13    #  #  #  #  D  D  #  #  #  #     门 D
-- ============================================================================

local Map = {}

local COLS, ROWS = 10, 14
Map.COLS, Map.ROWS = COLS, ROWS

local function Idx(c, r) return r * COLS + c + 1 end
Map.Idx = Idx

function Map.IdxToTile(i)
    local z = i - 1
    return z % COLS, z // COLS
end

-- ---------------------------------------------------------------- 家具
Map.shelves = {
    { c = 0, r = 1, wall = true,  access = { { 0, 2 }, { 1, 2 } } },
    { c = 3, r = 1, wall = true,  access = { { 3, 2 }, { 4, 2 } } },
    { c = 6, r = 1, wall = true,  access = { { 6, 2 }, { 7, 2 } } },
    { c = 1, r = 3, wall = false, access = { { 1, 4 }, { 2, 4 }, { 1, 2 }, { 2, 2 } } },
    { c = 6, r = 3, wall = false, access = { { 6, 4 }, { 7, 4 }, { 6, 2 }, { 7, 2 } } },
    { c = 1, r = 5, wall = false, access = { { 1, 6 }, { 2, 6 }, { 1, 4 }, { 2, 4 } } },
}

Map.counter = {
    c = 0, r = 10, w = 3,
    staff = { 1, 9 },
    queue = { { 1, 11 }, { 2, 11 }, { 3, 11 }, { 4, 11 }, { 5, 11 }, { 6, 11 } },
}

Map.bar = { c = 7, r = 10, w = 3, staff = { 8, 9 } }

Map.seats = {
    { chair = { 6, 5 }, table = { 7, 5 }, face = "right" },
    { chair = { 8, 5 }, table = { 7, 5 }, face = "left" },
    { chair = { 6, 7 }, table = { 7, 7 }, face = "right" },
    { chair = { 8, 7 }, table = { 7, 7 }, face = "left" },
}

Map.plants = { { 9, 1 }, { 0, 12 }, { 9, 12 } }
Map.windows = { 2, 5, 8 }
Map.door = { { 4, 13 }, { 5, 13 } }

-- ---------------------------------------------------------------- 格子属性
-- kind: wall / floor / door / shelf / counter / bar / chair / table / plant
local kindGrid = {}
local refGrid = {}     -- 对应家具序号
local blocked = {}

local function SetCell(c, r, kind, ref)
    local i = Idx(c, r)
    kindGrid[i] = kind
    refGrid[i] = ref
    blocked[i] = not (kind == "floor" or kind == "door")
end

local function Build()
    for r = 0, ROWS - 1 do
        for c = 0, COLS - 1 do
            if r == 0 or r == ROWS - 1 then
                SetCell(c, r, "wall")
            else
                SetCell(c, r, "floor")
            end
        end
    end
    for _, d in ipairs(Map.door) do SetCell(d[1], d[2], "door") end
    for i, s in ipairs(Map.shelves) do
        SetCell(s.c, s.r, "shelf", i)
        SetCell(s.c + 1, s.r, "shelf", i)
    end
    for k = 0, Map.counter.w - 1 do SetCell(Map.counter.c + k, Map.counter.r, "counter", 1) end
    for k = 0, Map.bar.w - 1 do SetCell(Map.bar.c + k, Map.bar.r, "bar", 1) end
    for i, s in ipairs(Map.seats) do
        SetCell(s.chair[1], s.chair[2], "chair", i)
        SetCell(s.table[1], s.table[2], "table", i)
    end
    for i, p in ipairs(Map.plants) do SetCell(p[1], p[2], "plant", i) end
    -- 座位旁可送饮品的格子
    for _, s in ipairs(Map.seats) do
        s.adj = {}
        local cc, cr = s.chair[1], s.chair[2]
        for _, d in ipairs({ { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }) do
            local nc, nr = cc + d[1], cr + d[2]
            if Map.IsWalkable(nc, nr) then s.adj[#s.adj + 1] = { nc, nr } end
        end
    end
end

function Map.InBounds(c, r)
    return c >= 0 and c < COLS and r >= 0 and r < ROWS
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

-- ---------------------------------------------------------------- BFS 寻路
-- 返回格子索引数组（不含起点）；目标格可以是不可走格（椅子），用于入座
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

-- 在一组候选格中挑离 (c, r) 最近的一个（曼哈顿距离）
function Map.Nearest(list, c, r)
    local best, bestD = nil, math.huge
    for _, t in ipairs(list) do
        if Map.IsWalkable(t[1], t[2]) then
            local d = math.abs(t[1] - c) + math.abs(t[2] - r)
            if d < bestD then best, bestD = t, d end
        end
    end
    return best
end

Build()

return Map
