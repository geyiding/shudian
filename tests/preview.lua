-- ============================================================================
-- 离线预览：把关键画面的 NanoVG 绘制指令录成文本，交给 art/render_preview.py 栅格化成 PNG
--   不是真机验收，只是美术定调时的「看图」工具：场景 / 果汁机 / 顾客 / 开盒特效 / 各弹窗
-- 运行（仓库根目录）：
--   lua5.4 tests/preview.lua && python3 art/render_preview.py
-- 输出：build/preview/*.cmd（指令） → build/preview/*.png（2 倍图）
-- ============================================================================

local H = dofile("tests/harness.lua")
H.artMode = "disk"
local State, World, Map, Hud, Config = H.State, H.World, H.Map, H.Hud, H.Config
local Step, RenderAll, Bot, ClickModal = H.Step, H.RenderAll, H.Bot, H.ClickModal
local scene, modal, boxfx = H.scene, H.modal, H.boxfx
math.randomseed(7)

local OUT = "build/preview/"
if package.config:sub(1, 1) == "\\" then
    os.execute('if not exist "build\\preview" mkdir "build\\preview"')
else
    os.execute("mkdir -p " .. OUT)
end

-- 录制：包一层全局 nvg 函数（tests/recorder.lua）
local Rec = dofile("tests/recorder.lua")

local shots = {}
local function Shot(name, onlyWidget)
    Rec.Begin()
    if onlyWidget then onlyWidget:Render(H.vg) else RenderAll(name, true) end
    Rec.Save(OUT .. name .. ".cmd", H.SW, H.SH)
    shots[#shots + 1] = name
    print("[preview] " .. name)
end

local function RunBot(seconds)
    for f = 1, math.floor(seconds * 60) do
        H.updateFn("Update", H.ev)
        if f % 15 == 0 then Bot() end
    end
end

-- ---------------- 画面 ----------------
-- 1 上午营业：多加几本好书让书虫也有得挑
for t = 1, 8 do State.InvAdd(State.MakeKey(t + 4, (t % 3) + 3), 1) end
State.data.upgrades.seat = 2
State.data.upgrades.shelf = 2
RunBot(28)
Shot("01_morning")

-- 2 午后忙碌：果汁机工作中 + 排队 + 座位上看书
RunBot(40)
for _ = 1, 5 do World.Spawn() end
RunBot(6)
local p = World.player
-- 把店主放到果汁机前，造一单正在榨的葡萄汁
State.data.upgrades.menu = 2
p.moving, p.path = false, nil
p.c, p.r = Map.bar.staff[1], Map.bar.staff[2]
p.x, p.y = p.c + 0.5, p.r + 0.5
p.carry = nil
World.brewDrink = 4
World.brewT, World.brewNeed = 1.9, 2.8
Shot("02_afternoon_juicer")

-- 3 出杯瞬间（叮！）
World.brewDrink = nil
World.dingT = 0.15
World.Emit("ding", Map.bar.c + 1.45, Map.bar.r - 0.7, 4)
scene:Tick(0.15)
p.carry = 4
Shot("03_juice_ding")
p.carry = nil

-- 4 傍晚亮灯
State.data.dayTime = Config.DAY_LENGTH * 0.86
RunBot(4)
Shot("04_dusk_lamps")

-- 5 开盲盒：蓄力（签名在里面 → 金色）
local results = {
    { key = State.MakeKey(3, 3), isNew = false },
    { key = State.MakeKey(9, 4), isNew = true },
    { key = State.MakeKey(12, 5), isNew = true },
}
boxfx:Play(3, results)
Step(1.25)
Shot("05_box_charge", boxfx)
-- 6 爆开
Step(0.4)
Shot("06_box_burst", boxfx)
-- 7 精装翻开 + 签名翻牌前颤抖漏光
while not boxfx.cards[2].revealed do Step(1 / 30) end
Step(0.15)
Shot("07_box_hardcover", boxfx)
-- 8 签名揭晓
while not boxfx.cards[3].revealed do Step(1 / 30) end
Step(0.35)
Shot("08_box_signed", boxfx)
-- 9 结束（按钮）
while not boxfx.done do Step(1 / 30) end
Step(0.6)
Shot("09_box_done", boxfx)
boxfx:Close()

-- 10 盗版开盒结果（反差）
boxfx:Play(1, { { key = "4:1", isNew = true }, { key = "6:2", isNew = false }, { key = "7:1", isNew = false } })
while not boxfx.done do Step(1 / 30) end
Step(0.1)
Shot("10_box_pirate", boxfx)
boxfx:Close()

-- 11~14 弹窗
State.data.coins = 320
Hud.OpenShop()
ClickModal("cell", 2)
Shot("11_shop")
Hud.CloseModal()
Hud.OpenShelf(2)
Shot("12_shelf")
Hud.CloseModal()
Hud.OpenUpgrade()
Shot("13_upgrade")
Hud.CloseModal()
-- 打烊结算
State.data.dayTime = Config.DAY_LENGTH
for _ = 1, 60 * 40 do
    H.updateFn("Update", H.ev)
    if World.phase == "closed" then break end
end
Step(0.5)
Shot("14_summary")

-- 15 封面合集：20 书名 × 5 品质
local Sprites = require("render/Sprites")
local Pix = H.Pix
Rec.Begin()
Pix.Rect(H.vg, 0, 0, H.SW, H.SH, { 30, 22, 18, 255 })
for q = 1, 5 do
    Pix.Text(H.vg, 64 + (q - 1) * 58 + 12, 8, Config.QUALITIES[q].name, 12, { 244, 232, 200, 255 }, NVG_ALIGN_CENTER)
end
for t = 1, #Config.TITLES do
    local y = 26 + (t - 1) * 37
    Pix.Text(H.vg, 8, y + 10, string.format("%02d", t), 12, { 200, 184, 154, 255 })
    for q = 1, 5 do
        local x = 64 + (q - 1) * 58
        Sprites.Cover(H.vg, State.MakeKey(t, q), x, y, 24, 32, 0)
    end
end
Rec.Save(OUT .. "15_covers.cmd", H.SW, H.SH)
shots[#shots + 1] = "15_covers"
print("[preview] 15_covers")

-- 16~20 新增系统弹窗预览
Hud.CloseModal()
World.phase = "open"
for id = 1, 6 do State.data.collection[State.MakeKey(id, 4)] = true end
State.InvAdd("9:4", 1)
Hud.OpenBooks()
ClickModal("tab", 2)
Shot("16_compendium")
ClickModal("tab", 3)
Shot("17_orders")
Hud.CloseModal()
Hud.OpenUpgrade()
ClickModal("tab", 2)
Shot("18_decor")
Hud.CloseModal()
State.RecordDayRevenue(320)
Hud.OpenSettings()
ClickModal("tab", 3)
Shot("19_redeem")
ClickModal("tab", 4)
Shot("20_leaderboard")
Hud.CloseModal()

local f = assert(io.open(OUT .. "list.txt", "w"))
f:write(table.concat(shots, "\n"))
f:close()
print("[preview] 共 " .. #shots .. " 张")
