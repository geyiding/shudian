-- ============================================================================
-- export_guides.lua  导出「出图参考底图」的绘制指令（给 art/make_guides.py 栅格化 + 排宫格）
--   参考底图 = 现在程序画的版本，按出图宫格的格位排好、白底，作为图生图的构图 / 轮廓参考
--   运行（仓库根目录）：lua5.4 art/export_guides.lua && python3 art/make_guides.py
--   输出：build/guides/*.cmd + build/guides/rects.txt → docs/art/guides/*.png
-- ============================================================================

local H = dofile("tests/harness.lua")
local Rec = dofile("tests/recorder.lua")
local State, World, Map = H.State, H.World, H.Map
local Pix, scene = H.Pix, H.scene
local Sprites = require("render/Sprites")
local C = Pix.C
local vg = H.vg
local floor = math.floor

local OUT = "build/guides/"
if package.config:sub(1, 1) == "\\" then
    os.execute('if not exist "build\\guides" mkdir "build\\guides"')
else
    os.execute("mkdir -p " .. OUT)
end

-- ---------------------------------------------------------------- 1 家具（场景里裁出来）
-- 空书架（不画书脊）、全部座位解锁、果汁机空闲、没有人
State.data.upgrades.shelf = 0
State.data.upgrades.seat = 2
State.data.upgrades.menu = 0
for i = 1, #State.data.shelves do
    for s = 1, 4 do State.data.shelves[i][s] = "" end
end
for k = #World.customers, 1, -1 do World.customers[k] = nil end
for i = 1, #Map.seats do World.seatOcc[i] = nil end
World.brewDrink, World.dingT, World.checkoutT = nil, 99, 0
World.player.carry = nil
scene.t = 1.0          -- 植物不摆动

local function Nop() end
scene.DrawBackdrop = function(_, l) Pix.Rect(vg, l.x, l.y, l.w, l.h, C.white) end
scene.DrawWall, scene.DrawFloor, scene.DrawFrontWall = Nop, Nop, Nop
scene.DrawActor, scene.DrawLighting, scene.DrawBubble = Nop, Nop, Nop
scene.DrawHintArrow, scene.DrawTapMark, scene.DrawParticles, scene.DrawFloats = Nop, Nop, Nop, Nop

Rec.Begin()
scene:Render(vg)
Rec.Save(OUT .. "furn.cmd", H.SW, H.SH)

-- 裁切框（世界像素 → 基准像素）
local lockedShelf
for i = #Map.shelves, 1, -1 do
    if not State.ShelfUnlocked(i) then lockedShelf = i break end
end
assert(State.ShelfUnlocked(1) and lockedShelf, "需要 1 个已解锁 + 1 个未解锁书架")
local s1, sl = Map.shelves[1], Map.shelves[lockedShelf]
local bx, by = Map.bar.c * 8, Map.bar.r * 8
local t1 = Map.seats[1].table
local ch1 = Map.seats[1].chair
assert(Map.seats[1].face == "right")
local p1 = Map.plants[1]
local rects = {
    { "shelf", s1.c * 8, s1.r * 8 - 5, 16, 13 },
    { "shelf_locked", sl.c * 8, sl.r * 8 - 5, 16, 13 },
    { "counter", Map.counter.c * 8, Map.counter.r * 8 - 7, 24, 15 },
    { "bar", bx, by - 4, 24, 12 },
    { "juicer_base", bx + 12, by - 7, 11, 6 },
    { "juicer_jar", bx + 16, by - 18, 6, 11 },
    { "table", t1[1] * 8, t1[2] * 8 - 2, 8, 10 },
    { "chair", ch1[1] * 8, ch1[2] * 8 - 1, 8, 9 },
    { "plant", p1[1] * 8, p1[2] * 8 - 4, 8, 12 },
}
-- 吧台裁切时抹掉压在台面上方的果汁机（果汁机单独出图）
local masks = { bar = { bx + 12, by - 7, 12, 5 } }
local f = assert(io.open(OUT .. "rects.txt", "w"))
local z, ox, oy = scene.z, scene.ox, scene.oy
for _, r in ipairs(rects) do
    f:write(string.format("%s %d %d %d %d\n", r[1], ox + r[2] * z, oy + r[3] * z, r[4] * z, r[5] * z))
    local m = masks[r[1]]
    if m then
        f:write(string.format("%s_mask %d %d %d %d\n", r[1], ox + m[1] * z, oy + m[2] * z, m[3] * z, m[4] * z))
    end
end
f:write(string.format("zoom %d\n", z))
f:close()
print("[guides] 家具 " .. #rects .. " 件，世界像素倍数 " .. z)

-- ---------------------------------------------------------------- 2 图标（3×3 / 2×2，白底）
local function IconSheet(name, list, cols)
    local S = 1024
    local cell = S / cols
    local s = floor(cell * 0.75 / 12)
    Rec.Begin()
    Pix.Rect(vg, 0, 0, S, S, C.white)
    for k, icon in ipairs(list) do
        if icon ~= "" then
            local col, row = (k - 1) % cols, (k - 1) // cols
            local x = floor(col * cell + (cell - 12 * s) / 2)
            local y = floor(row * cell + (cell - 12 * s) / 2)
            if Sprites.ICONS[icon] then
                Sprites.Icon(vg, icon, x, y, s)
            else
                -- 新图标：气泡里现画的形状，放大成参考
                local function R(gx, gy, gw, gh, c) Pix.Rect(vg, x + gx * s, y + gy * s, gw * s, gh * s, c) end
                if icon == "book_open" then
                    R(0, 3, 12, 8, C.ink)
                    R(1, 3, 5, 7, C.cream)
                    R(6, 3, 5, 7, C.white)
                    R(5, 2, 2, 9, C.wood1)
                    R(1, 9, 10, 1, C.blue)
                elseif icon == "search" then
                    -- 放大镜（找不到书）
                    R(1, 0, 6, 1, C.ink)
                    R(0, 1, 1, 6, C.ink)
                    R(7, 1, 1, 6, C.ink)
                    R(1, 7, 6, 1, C.ink)
                    R(1, 1, 6, 6, C.glass)
                    R(2, 2, 2, 1, C.white)
                    R(7, 7, 2, 2, C.wood2)
                    R(9, 9, 3, 3, C.wood1)
                elseif icon == "anger" then
                    -- 漫画「青筋」生气符号
                    R(1, 1, 4, 2, C.red)
                    R(3, 3, 2, 2, C.red)
                    R(7, 1, 4, 2, C.red)
                    R(7, 3, 2, 2, C.red)
                    R(1, 9, 4, 2, C.red)
                    R(3, 7, 2, 2, C.red)
                    R(7, 9, 4, 2, C.red)
                    R(7, 7, 2, 2, C.red)
                end
            end
        end
    end
    Rec.Save(OUT .. name .. ".cmd", S, S)
end
IconSheet("I1", { "coin", "heart", "clock", "box", "books", "up", "gear", "shelf", "chair" }, 3)
IconSheet("I2", { "cup", "bolt", "sign", "clerk", "lock", "music", "sound", "save", "star" }, 3)
IconSheet("I3", { "book_open", "search", "anger", "" }, 2)

-- ---------------------------------------------------------------- 3 UI 框（按最终贴图尺寸 1:1 画，Python 裁出来排宫格）
local COL_CELL, COL_CELL_SEL, COL_INSET = { 74, 48, 34 }, { 104, 68, 44 }, { 236, 216, 176 }
local COL_TOGGLE_OFF = { 120, 104, 92 }
local function CellBox(x, y, w, h, sel)
    Pix.Rect(vg, x, y, w, h, C.ink)
    Pix.Rect(vg, x + 1, y + 1, w - 2, h - 2, sel and COL_CELL_SEL or COL_CELL)
    Pix.Rect(vg, x + 1, y + 1, w - 2, 1, sel and C.wood4 or C.wood2)
end
local function Toggle(x, y, on)
    Pix.Rect(vg, x, y, 48, 24, C.ink)
    Pix.Rect(vg, x + 1, y + 1, 46, 22, on and C.greenDk or COL_TOGGLE_OFF)
    local kx = on and (x + 25) or (x + 3)
    Pix.Rect(vg, kx, y + 3, 20, 18, C.ink)
    Pix.Rect(vg, kx + 1, y + 4, 18, 16, on and C.green or C.paperDk)
    Pix.Rect(vg, kx + 2, y + 5, 16, 1, C.white, 160)
end
-- { 名字, 宽, 高, 画法 }：宽高 = 最终贴图尺寸（与 art/assets.json 一致）
local UI_ITEMS = {
    { "ui_panel", 48, 48, function(x, y, w, h) Pix.Panel(vg, x, y, w, h, { accent = C.amber }) end },
    { "ui_pill", 32, 26, function(x, y, w, h) Pix.Pill(vg, x, y, w, h) end },
    { "ui_cell", 24, 24, function(x, y, w, h) CellBox(x, y, w, h, false) end },
    { "ui_cell_sel", 32, 32, function(x, y, w, h)
        CellBox(x + 4, y + 4, w - 8, h - 8, true)
        Pix.Frame(vg, x + 2, y + 2, w - 4, h - 4, C.amber, 255, 2)
    end },
    { "ui_inset", 16, 16, function(x, y, w, h)
        Pix.Rect(vg, x, y, w, h, C.paperLo)
        Pix.Rect(vg, x + 1, y + 1, w - 2, h - 2, COL_INSET)
    end },
    { "bubble", 24, 24, function(x, y)
        Pix.Rect(vg, x, y, 24, 20, C.ink)
        Pix.Rect(vg, x + 2, y + 2, 20, 16, C.cream)
        Pix.Rect(vg, x + 10, y + 20, 4, 3, C.ink)
    end },
    { "ui_toast", 32, 26, function(x, y, w, h)
        Pix.Panel(vg, x, y, w, h, { fill = C.ink, fillLo = C.ink, frame = C.wood2 })
    end },
    { "ui_nav", 48, 72, function(x, y, w, h)
        Pix.Rect(vg, x, y, w, h, C.wood0)
        Pix.Rect(vg, x, y, w, 2, C.ink)
        Pix.Rect(vg, x, y + 2, w, 1, C.wood2)
        for k = 0, 2 do Pix.Rect(vg, x, y + 14 + k * 20, w, 1, C.wood1) end
    end },
    { "ui_banner", 64, 40, function(x, y, w, h)
        Pix.Panel(vg, x, y, w, h, { frame = Pix.Q[5], frameHi = C.white, fill = C.ink, fillLo = C.ink })
    end },
    { "ui_btn_normal", 48, 40, function(x, y, w, h) Pix.Button(vg, x, y, w, h, "normal", false) end },
    { "ui_btn_primary", 48, 40, function(x, y, w, h) Pix.Button(vg, x, y, w, h, "primary", false) end },
    { "ui_btn_danger", 48, 40, function(x, y, w, h) Pix.Button(vg, x, y, w, h, "danger", false) end },
    { "ui_btn_disabled", 48, 40, function(x, y, w, h) Pix.Button(vg, x, y, w, h, "disabled", false) end },
    { "ui_toggle_on", 48, 24, function(x, y) Toggle(x, y, true) end },
    { "ui_toggle_off", 48, 24, function(x, y) Toggle(x, y, false) end },
    { "ui_dot", 8, 8, function(x, y) Pix.Dot(vg, x + 3, y + 3) end },
    { "ui_close", 28, 28, function(x, y)
        Pix.Button(vg, x, y, 28, 28, "normal", false)
        for k = 0, 4 do
            Pix.Rect(vg, x + 9 + k * 2, y + 6 + k * 2, 2, 2, C.text)
            Pix.Rect(vg, x + 17 - k * 2, y + 6 + k * 2, 2, 2, C.text)
        end
    end },
}
Rec.Begin()
Pix.Rect(vg, 0, 0, 640, 120, C.white)
local f2 = assert(io.open(OUT .. "ui_rects.txt", "w"))
local ux, uy, rowH = 2, 2, 0
for _, it in ipairs(UI_ITEMS) do
    if ux + it[2] > 638 then ux, uy, rowH = 2, uy + rowH + 4, 0 end
    it[4](ux, uy, it[2], it[3])
    f2:write(string.format("%s %d %d %d %d\n", it[1], ux, uy, it[2], it[3]))
    ux = ux + it[2] + 4
    rowH = math.max(rowH, it[3])
end
f2:close()
Rec.Save(OUT .. "ui.cmd", 640, 120)

-- ---------------------------------------------------------------- 4 盲盒（2×2）
Rec.Begin()
Pix.Rect(vg, 0, 0, 1024, 1024, C.white)
for id = 1, 3 do
    local col, row = (id - 1) % 2, (id - 1) // 2
    local s = 24
    Sprites.Box(vg, col * 512 + (512 - 16 * s) / 2, row * 512 + (512 - 16 * s) / 2 + s, s, id, 0.3, 0)
end
Rec.Save(OUT .. "B.cmd", 1024, 1024)

print("[guides] 指令已导出到 " .. OUT)
