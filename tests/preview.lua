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
-- 1 上午营业：用迁移标准布景开店以便演示店内全自动经营与弹窗
State.Load({ version = 3, coins = 500, stats = { earned = 1200 }, upgrades = { cashier = 1, barista = 1 } })
World.Reset()
for t = 1, 8 do State.InvAdd(State.MakeKey(t + 4, (t % 3) + 3), 1) end
for i = 1, 2 do State.FillShelf(i, 4, true) end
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

local function WaitCard(fx, idx)
    local g = 0
    while not fx.cards[idx].revealed and g < 600 do
        g = g + 1
        Step(1 / 30)
    end
    assert(fx.cards[idx].revealed, "WaitCard timeout idx=" .. tostring(idx))
end

local function WaitBoxDone(fx)
    local g = 0
    while not fx.done and g < 600 do
        g = g + 1
        Step(1 / 30)
        if H.showcase:IsActive() then
            Step(1.5)
            H.showcase:Render(H.vg)
            local ok = H.showcase.hits.collect
            H.showcase.props.onClick(H.showcase, { x = ok.x + 2, y = ok.y + 2 })
            if H.showcase:IsActive() then H.showcase:Close() fx:AdvanceReveal() end
        end
    end
    assert(fx.done, "WaitBoxDone timeout")
end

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
WaitCard(boxfx, 2)
Step(0.15)
Shot("07_box_hardcover", boxfx)
-- 8 签名揭晓
WaitCard(boxfx, 3)
Step(0.35)
Shot("08_box_signed", H.showcase:IsActive() and H.showcase or boxfx)
-- 9 结束（按钮）
WaitBoxDone(boxfx)
Step(0.6)
Shot("09_box_done", boxfx)
boxfx:Close()

-- 10 盗版开盒结果（反差）
boxfx:Play(1, { { key = "4:1", isNew = true }, { key = "6:2", isNew = false }, { key = "7:1", isNew = false } })
WaitBoxDone(boxfx)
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
ClickModal("cell", 2)
Step(0.25)
Shot("13_upgrade")
Hud.CloseModal()
-- 打烊结算（v2 不阻塞直接自动推进天数，随后手动唤起昨日简报）
local day0 = State.data.day
State.data.dayTime = Config.DAY_LENGTH
for _ = 1, 60 * 30 do
    H.updateFn("Update", H.ev)
    if State.data.day > day0 then break end
end
if World.lastReport then
    Hud.OpenSummary(World.lastReport)
    Step(0.25)
end
Shot("14_summary")

-- 15 封面合集：20 书名 × 6 品质
local Sprites = require("render/Sprites")
local Pix = H.Pix
local COV_HDR_OPT = { bold = true }
local COV_MINI_OPT = { noFx = true }
Rec.Begin()
Pix.Rect(H.vg, 0, 0, H.SW, H.SH, { 30, 22, 18, 255 })
for q = 1, 6 do
    Pix.UiText(H.vg, 52 + (q - 1) * 50 + 12, 8, Config.QUALITIES[q].name, 11, { 244, 232, 200, 255 }, "center", COV_HDR_OPT)
end
for t = 1, math.min(20, #Config.TITLES) do
    local y = 28 + (t - 1) * 37
    Pix.Text(H.vg, 8, y + 10, string.format("%02d", t), 12, { 200, 184, 154, 255 })
    for q = 1, 6 do
        local x = 52 + (q - 1) * 50
        Sprites.Book3D(H.vg, State.MakeKey(t, q), x, y, 22, 30, COV_MINI_OPT)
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
ClickModal("tab", 3)
Shot("16_compendium")
ClickModal("tab", 4)
Shot("17_orders")
Hud.CloseModal()
Hud.OpenUpgrade()
ClickModal("tab", 2)
Shot("18_decor")
Hud.CloseModal()
State.RecordDayRevenue(320)
Hud._SetAdminOverride(true)
Hud.OpenSettings()
ClickModal("tab", 3)
Shot("19_redeem")
ClickModal("tab", 4)
Shot("20_leaderboard")
Hud.CloseModal()
Hud._SetAdminOverride(nil)

-- 21~28 V2 六档精装书材质 / 开盒展示台 / 全屏殿堂预览
for q = 1, 4 do
    local res = { { key = State.MakeKey(q + 1, 1), isNew = false }, { key = State.MakeKey(q + 2, math.max(1, q - 1)), isNew = false },
        { key = State.MakeKey(q, q), isNew = true } }
    boxfx:Play(math.min(3, q), res)
    WaitBoxDone(boxfx)
    Step(0.35)
    Shot(string.format("2%d_book_q%d", q, q), boxfx)
    boxfx:Close()
end
-- 25~26 Q5 烫金 / Q6 典藏 展示台高光态
local PRE_OPT_56 = { yaw = 0, t = 0.35, glow = 1, signProg = 1 }
for q = 5, 6 do
    local key = State.MakeKey(q, q)
    Rec.Begin()
    Pix.Rect(H.vg, 0, 0, H.SW, H.SH, { 18, 12, 22, 255 })
    nvgBeginPath(H.vg)
    nvgEllipse(H.vg, H.SW / 2, 460, 150, 32)
    nvgFillColor(H.vg, nvgRGBA(72, 54, 42, 255))
    nvgFill(H.vg)
    Sprites.Book3D(H.vg, key, H.SW / 2 - 58, 220, 116, 160, PRE_OPT_56)
    Pix.UiText(H.vg, H.SW / 2, 160, Config.QUALITIES[q].name .. " · " .. Config.TITLES[q].name, 22, { 255, 240, 200, 255 }, "center", COV_HDR_OPT)
    Rec.Save(OUT .. string.format("2%d_book_q%d.cmd", q, q), H.SW, H.SH)
    shots[#shots + 1] = string.format("2%d_book_q%d", q, q)
    print(string.format("[preview] 2%d_book_q%d", q, q))
end
-- 27~28 Showcase 全屏殿堂 (Q5 签名 & Q6 典藏)
for idx, q in ipairs({ 5, 6 }) do
    local name = idx == 1 and "27_showcase_q5" or "28_showcase_q6"
    H.showcase:PlayBook(State.MakeKey(q * 2, q), true)
    Step((q == 6) and 1.8 or 1.0)
    Shot(name, H.showcase)
    H.showcase:Close()
end

-- 29~36 V3 精致 UI 双通路预览（Art.enabled=false 纯平滑程序画 vs true 贴图）
local Art = require("render/Art")
local prevArt = Art.enabled
Art.enabled = false
Art._Reset()
Hud.CloseModal()
State.data.coins = 12480
State.data.rep = 86
World.phase = "open"
State.data.dayTime = Config.DAY_LENGTH * 0.35
Step(0.3)
Shot("29_v3_hud_proc")
Hud.OpenShop() Step(0.25) Shot("30_v3_shop_proc") Hud.CloseModal()
Hud.OpenBooks() Step(0.25) Shot("31_v3_books_proc") Hud.CloseModal()
Hud.OpenUpgrade() ClickModal("tab", 3) Step(0.25) Shot("32_v3_expand_proc") Hud.CloseModal()
Hud.OpenLevel() Step(0.25) Shot("33_v3_level_proc") Hud.CloseModal()
Hud.OpenSettings() Step(0.25) Shot("34_v3_more_proc") Hud.CloseModal()

Art.enabled = prevArt
Art._Reset()
Step(0.3)
Shot("35_v3_hud_art")
Hud.OpenShop() Step(0.25) Shot("36_v3_shop_art") Hud.CloseModal()

-- 37~39 V5 自由建造与高清光影场景预览（空毛坯房 / 建造装修模式 / 全区满布景+顾客）
local Camera = H.Camera
State.Load(nil)
World.Reset()
Camera.Reset()
Step(0.3)
Shot("37_v5_empty_starter")

State.data.coins = 500
Hud.EnterBuildMode()
Hud._ClickDockKind("tab", 1)
Hud._ClickDockKind("item", 1)
Step(0.1)
Shot("38_v5_build_mode")
Hud._ClickBuildKind("cancel", 1)
Hud.ExitBuildMode(true)

State.Load({
    version = 3,
    coins = 1200,
    stats = { earned = 5000 },
    upgrades = { cashier = 1, barista = 1 },
    zones = { front = true, reading = true, gallery = true, corridor = true },
    cabinets = { "1:6", "3:5", "9:6", "14:5" },
})
State.data.tutorialStep = 3
State.SyncLevel()
World.Reset()
World.phase = "open"
State.data.dayTime = Config.DAY_LENGTH * 0.28
for t = 1, 20 do State.InvAdd(State.MakeKey(t, (t % 5) + 1), 3) end
for i = 1, Map.SHELF_CAP do
    if Map.shelves[i] then
        State.FillShelf(i, 4, true)
    end
end
for _ = 1, 8 do
    World.Spawn()
    Step(0.45)
end
if World.cashier and World.cashier.active then World.cashier.say = "欢迎光临！"; World.cashier.sayT = 2.0; World.cashier.sayTone = "staff" end
Camera.SetState(56, 138, 3.5)
Step(0.1)
Shot("39_v5_decorated_hd")

-- 40~42 V8 验收：新手高亮引导 / 重构装修底栏 / 顾客借书需求弹窗 / 书架扩容至12本+正视角家具
State.Load(nil)
World.Reset()
Camera.Reset()
Step(0.2)
Shot("40_v8_guide_stage1")

Hud.EnterBuildMode()
Hud._ClickDockKind("tab", 1)
Hud._ClickDockKind("item", 1)
Step(0.1)
Shot("41_v8_build_dock_guide")
Hud._ClickBuildKind("confirm", 1)
assert(State.PlaceNewFurniture("shelf", 5, 15, 0))
assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
Hud.ExitBuildMode(false)

State.data.coins = 2500
State.BuyUpgrade("shelfCap")
State.BuyUpgrade("shelfCap")
State.BuyUpgrade("shelfCap")
for t = 1, 12 do State.InvAdd(State.MakeKey(t, (t % 4) + 2), 1) end
State.FillShelf(1, 12, true)
State.PlaceNewFurniture("book_table", 10, 19, 0)
State.PlaceNewFurniture("sofa", 5, 17, 0)
local cCust = {
    uid = 8801, active = true, x = 6.5, y = 19.2, c = 6, r = 19, dir = "up",
    moving = false, anim = 0, state = "queue", intent = "borrow",
    book = "3:4", rentDays = 3, fromCabinet = false, bubble = "rent", bubbleT = 0.2,
    patience = 24, patienceMax = 30,
    type = Config.CUSTOMER_TYPES[1],
    pal = { h = Config.HAIR_COLORS[1], s = Config.SKIN_COLORS[1], c = Config.SHIRT_COLORS[1], p = Config.PANTS_COLORS[1] },
}
World.customers[#World.customers + 1] = cCust
World.queue[#World.queue + 1] = cCust
Hud.OpenCustomer(cCust)
Step(0.2)
Shot("42_v8_customer_borrow")
Hud.CloseModal()

Hud.OpenShelf(1)
Step(0.2)
Shot("43_v8_shelf_12cap")
Hud.CloseModal()

-- 44~49 V9 验收：5本专属3D立体封面满框书库 / 重绘Tab与图鉴 / 阅读器封面与翻页 / 书架翻阅入口
State.Load(nil)
World.Reset()
Hud.OpenBooks()
Step(0.25)
Shot("44_v9_books_inv")

ClickModal("tab", 3)
Step(0.15)
Shot("45_v9_books_comp")

ClickModal("tab", 1)
ClickModal("cell", 1)
ClickModal("read")
Step(0.40)
Shot("46_v9_reader_cover")

ClickModal("start")
Step(0.40)
Shot("47_v9_reader_p1")

ClickModal("next")
Step(0.40)
Shot("48_v9_reader_p2")

Hud.CloseModal()
Hud.CloseModal()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
State.FillShelf(1, 4, true)
Hud.OpenShelf(1)
ClickModal("slot", 1)
Step(0.2)
Shot("49_v9_shelf_read")
Hud.CloseModal()

-- 50~55 V10 验收：无边框3D封面开盒 / 全屏图书管理员馆藏全览 / 借售记录 / 名著图鉴 / 真实翻页中动画 / 无边框书架
State.Load(nil)
State.data.coins = 3000
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
State.InvAdd("6:3", 2)
State.InvAdd("9:3", 1)
State.InvAdd("14:4", 1)
State.InvAdd("19:4", 1)
State.FillShelf(1, 4, true)
State.RentBook("6:3", 2, "学生·林同学")
State.SellBook("14:4", 0, false, "书虫·老王")

Hud.OpenBooks()
Step(0.2)
Shot("50_v10_library_all")

ClickModal("tab", 2)
Step(0.1)
Shot("51_v10_library_logs")

ClickModal("tab", 3)
Step(0.1)
Shot("52_v10_library_comp")
Hud.CloseModal()

assert(Hud.OpenReader("2:3"))
ClickModal("start")
Step(0.40)
ClickModal("next")
Step(0.15)
Shot("53_v10_reader_flip")
Hud.CloseModal()

Hud.OpenShelf(1)
ClickModal("slot", 2)
Step(0.2)
Shot("54_v10_shelf_borderless")
Hud.CloseModal()

boxfx:Play(2, { { key = "9:3", isNew = true }, { key = "19:4", isNew = true }, { key = "2:3", isNew = true } })
WaitBoxDone(boxfx)
Step(0.35)
Shot("55_v10_box_3d", boxfx)
boxfx:Close()

-- 56~58 V11 验收：书架已借走/已买走印章（选中显示归还日） / 书库全览双印章 / 隔夜已买走清除与已借走保留
State.Load(nil)
State.data.coins = 3000
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
State.FillShelf(1, 4, true)
local sk1 = State.TakeForCustomer(1, 1, false)
local sk2 = State.TakeForCustomer(1, 2, false)
State.RentBook(sk1, 2, "学生·林同学", 1, 1)
State.SellBook(sk2, 0, false, "书虫·老王", 1, 2)

Hud.OpenShelf(1)
ClickModal("slot", 1)
Step(0.2)
Shot("56_v11_shelf_stamps")
Hud.CloseModal()

Hud.OpenBooks()
ClickModal("cell", 6)
Step(0.15)
Shot("57_v11_library_stamps")
Hud.CloseModal()

State.StartNextDay()
Hud.OpenBooks()
Step(0.15)
Shot("58_v11_after_overnight")
Hud.CloseModal()

-- 59 V12 验收：直正微立体封面 + 1~6 档品质背面发光 + 印章同角校准对比
State.Load(nil)
State.data.coins = 5000
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
State.BuyUpgrade("shelfCap")
State.BuyUpgrade("shelfCap")
State.InvAdd("1:1", 1)
State.InvAdd("2:2", 1)
State.InvAdd("3:3", 1)
State.InvAdd("4:4", 1)
State.InvAdd("5:5", 1)
State.InvAdd("6:6", 1)
State.InvAdd("10:3", 1)
State.InvAdd("14:5", 1)
State.FillShelf(1, 8, true)
local rk = State.TakeForCustomer(1, 1, false)
local sk = State.TakeForCustomer(1, 2, false)
State.RentBook(rk, 2, "学生·林同学", 1, 1)
State.SellBook(sk, 0, false, "书虫·老王", 1, 2)
Hud.OpenShelf(1)
ClickModal("slot", 5)
Step(0.25)
Shot("59_v12_aura_6tiers")
Hud.CloseModal()

-- 60~61 V14 验收：专注大图书架 C 位展示 / 独立分页分类库存补货弹窗（24种书=3页）
State.Load(nil)
State.data.coins = 5000
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
State.BuyUpgrade("shelfCap")
State.BuyUpgrade("shelfCap")
for t = 1, 24 do
    State.InvAdd(State.MakeKey(t, (t % 6) + 1), (t % 3) + 1)
end
State.FillShelf(1, 6, true)
local rk14 = State.TakeForCustomer(1, 1, false)
State.RentBook(rk14, 2, "学生·林同学", 1, 1)

Hud.OpenShelf(1)
ClickModal("slot", 2)
Step(0.25)
Shot("60_v14_shelf_hero")

ClickModal("stock")
ClickModal("inv", 2)
Step(0.20)
Shot("61_v14_restock_paged")
Hud.CloseModal()

-- 62 V15 验收：新增全本万字精讲 + 专属立体封面（第6部《西游记》实机翻阅）
Hud.OpenReader("6:5")
ClickModal("start")
Step(0.20)
Shot("62_v15_reader_sample")
Hud.CloseModal()

-- 63~67 V16 验收：4 阶完整围合店铺（保留原布局）+ 纯手动开业 + 隐藏几何边框
State.Load(nil)
State.data.coins = 15000
State.data.openedOnce = true
State.data.tutorialStep = 3
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
State.InvAdd("1:5", 2)
State.InvAdd("6:4", 2)
State.FillShelf(1, 4, true)
World.Reset()
World.phase = "open"
Step(0.30)
Shot("63_v16_stage1_room")

assert(State.UnlockZone("reading"))
Step(0.30)
Shot("64_v16_stage2_room")

assert(State.UnlockZone("gallery"))
Step(0.30)
Shot("65_v16_stage3_room")

assert(State.UnlockZone("corridor"))
Step(0.30)
Shot("66_v16_stage4_room")

World.phase = "night"
World.nightT = 2.0
Step(0.25)
Shot("67_v16_night_manual_open")

-- 68~69 V17 验收：方案 B 暖阳绘本 HUD/底栏 + 1~5 星主动升星评定界面
World.phase = "open"
State.Load(nil)
State.data.coins = 260
State.data.rep = 20
State.data.openedOnce = true
State.data.tutorialStep = 3
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
State.FillShelf(1, 4, true)
World.Reset()
World.phase = "open"
State.data.dayTime = Config.DAY_LENGTH * 0.25
Step(0.30)
Shot("68_v17_schemeB_hud")

-- 满足 2 星全部 3 项指标，预览星级评定可申请升星弹窗
for tid = 1, 12 do State.data.collection[State.MakeKey(tid, 3)] = true end
assert(State.PlaceNewFurniture("globe_stand", 7, 14, 0))
assert(State.PlaceNewFurniture("floor_lamp", 12, 16, 0))
State.data.rep = 26
State.data.coins = 520
Hud.OpenLevel()
Step(0.30)
Shot("69_v17_star_rating_modal")
Hud.CloseModal()

-- 70~73 V18 验收：单开/十连盲盒弹窗 + 十连开盒直出成果 + 设置跳过动画 + 每日书市商城
Hud.OpenShop()
Step(0.25)
Shot("70_v18_shop_single_ten")
Hud.CloseModal()

State.data.coins = 2500
H.Save.prefs.skipBoxAnim = true
Hud.OpenBox(1, 10)
Step(0.05)
Shot("71_v18_boxfx_ten_pull")
H.boxfx:Close()
H.Save.prefs.skipBoxAnim = false

Hud.OpenSettings()
Step(0.20)
Shot("72_v18_settings_skip")
Hud.CloseModal()

State.EnsureMall()
Hud.OpenMall()
Step(0.25)
Shot("73_v18_daily_mall")
Hud.CloseModal()

-- 74~76 V19 验收：款式E木匣外包装 + 客流控制台 + 随机事件弹窗
State.Load(nil)
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
State.data.coins = 3600
State.data.rep = 38
State.data.day = 2
State.InvAdd("1:4", 1)
State.InvAdd("4:3", 1)
State.InvAdd("6:3", 1)
State.InvAdd("9:3", 1)
State.FillShelf(1, 4, true)
World.phase = "open"

H.Save.prefs.skipBoxAnim = false
H.boxfx:Play(1, { "4:3" }, nil, false)
Step(1.65)
Shot("74_v19_wrap_e_box")
H.boxfx:Close()

State.StartCampaign("flyer")
Hud.OpenUpgrade(4)
Step(0.25)
Shot("75_v19_ops_traffic")
Hud.CloseModal()

local Events = require("game/Events")
Events.Push({ kind = "overdue", key = "1:4", who = "林同学", shelfId = 1, slot = 1, basePrice = 55 })
Hud.OpenEvent()
Step(0.25)
Shot("76_v19_event_modal")
Hud.CloseModal()

-- 77~81 V20 验收：门口活动立牌 / 典藏展柜孤本弹窗 / 精简书架(无外借条) / 套系羁绊 / 双轨里程碑
State.Load(nil)
State.data.coins = 5000
State.data.rep = 45
State.data.openedOnce = true
State.data.tutorialStep = 3
World.Reset()
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
assert(State.PlaceNewFurniture("cabinet", 8, 14, 0))
State.InvAdd("1:6", 1)
State.InvAdd("6:6", 1)
State.PlaceInCabinet("1:6", 1)
State.PlaceInCabinet("6:6", 1)
State.StartCampaign("reading")
World.phase = "open"
Step(0.30)
Shot("77_v20_promo_stand")

Hud.OpenCabinet(1)
Step(0.25)
Shot("78_v20_cabinet_modal")
Hud.CloseModal()

State.InvAdd("1:3", 1)
State.InvAdd("2:3", 1)
State.InvAdd("3:2", 1)
State.InvAdd("4:3", 1)
State.FillShelf(1, 4, true)
local rk20 = State.TakeForCustomer(1, 1, false)
State.RentBook(rk20, 2, "林同学", 1, 1)
local sk20 = State.TakeForCustomer(1, 2, false)
State.SellBook(sk20, 0, false, "老王", 1, 2)
Hud.OpenShelf(1)
ClickModal("slot", 3)
Step(0.20)
Shot("79_v20_shelf_clean")
Hud.CloseModal()

for _, id in ipairs({ 1, 6, 7, 105, 119, 120, 121 }) do
    State.data.collection[State.MakeKey(id, 6)] = true
end
for tid = 1, 18 do
    State.data.collection[State.MakeKey(tid, 3)] = true
end
State.Touch()
Hud.OpenBooks()
ClickModal("tab", 3)
ClickModal("compMode", 2)
Step(0.20)
Shot("80_v20_bonds_tab")

ClickModal("compMode", 3)
Step(0.20)
Shot("81_v20_milestones_tab")
Hud.CloseModal()

-- 82~86 V21 视觉验收：十连居中+胡桃木铭牌 / 阅读器翻页无残影+全屏 / 公告不碰边+普通用户隐藏兑换 / 管理员可见兑换
local tenV21 = {
    { key = "95:1", isNew = true }, { key = "93:1", isNew = true }, { key = "40:1", isNew = true }, { key = "39:1", isNew = true }, { key = "40:2", isNew = true },
    { key = "74:2", isNew = true }, { key = "96:2", isNew = true }, { key = "74:2", isNew = true }, { key = "72:3", isNew = true }, { key = "40:3", isNew = true },
}
boxfx:Play(1, tenV21, false, true)
Step(0.05)
Shot("82_v21_boxfx_ten_center")
boxfx:Close()

Hud.OpenReader("95:1")
ClickModal("tab", 2)
for _ = 1, 6 do
    ClickModal("next")
    Step(0.36)
end
ClickModal("next")
Step(0.15)
Shot("83_v21_reader_midflip")
Step(0.25)

ClickModal("fullscreen")
Step(0.05)
Shot("84_v21_reader_fullscreen")
Hud.CloseModal()

Hud._SetAdminOverride(false)
Hud.OpenSettings()
ClickModal("tab", 2)
Step(0.20)
Shot("85_v21_settings_notice_user")
Hud.CloseModal()

Hud._SetAdminOverride(true)
Hud.OpenSettings()
ClickModal("tab", 3)
Step(0.20)
Shot("86_v21_settings_admin_redeem")
Hud.CloseModal()
Hud._SetAdminOverride(nil)

-- 87~92 V22 外出盛事 + 荣誉奖杯柜 + 文创精品架 + 场景融合视觉验收
local OutingPrev = require("game/Outing")
State.data.coins = 6000
State.SetPlayerNickname("风铃纸墨客")
for i = 1, 10 do State.data.collection[State.MakeKey(i, 2)] = true end

-- 87: 一站到底·书海争锋 答题界面
State.data.day = 5
State.data.outing.playedDays = {}
OutingPrev.OnNewDay(5)
OutingPrev.StartQuiz(false)
local qsPrev = OutingPrev.QuizState()
if qsPrev and qsPrev.questions[1] then
    qsPrev.questions[1].ownedHint = true
    qsPrev.questions[1].hintElim = (qsPrev.questions[1].ans % 4) + 1
end
Hud.OpenOuting()
Step(0.20)
Shot("87_v22_outing_quiz")
Hud.CloseModal()

-- 88: 文创游园会 九宫翻牌（翻开2张）
State.data.day = 10
State.data.outing.tickets = 0
State.data.outing.ticketDay = 0
OutingPrev.OnNewDay(10)
OutingPrev.StartMerchRound()
OutingPrev.FlipMerchCell(2)
OutingPrev.FlipMerchCell(5)
Hud.OpenOuting()
Step(0.20)
Shot("88_v22_outing_merch")
Hud.CloseModal()

-- 89: 城南古籍书会（蒙尘鉴宝）
State.data.day = 15
OutingPrev.OnNewDay(15)
OutingPrev.EnsureFairStalls(true)
OutingPrev.InspectFairDust(1)
Hud.OpenOuting()
Step(0.20)
Shot("89_v22_outing_fair")
Hud.CloseModal()

-- 90: 荣誉奖杯陈列墙
State.data.trophies = {
    { id = 1, edition = 1, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 1, tier = "gold",   correct = 10, total = 10, score = 1140, day = 5,  playerName = "风铃纸墨客" },
    { id = 2, edition = 2, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 2, tier = "silver", correct = 9,  total = 10, score = 960,  day = 20, playerName = "风铃纸墨客" },
    { id = 3, edition = 3, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 3, tier = "bronze", correct = 8,  total = 10, score = 840,  day = 35, playerName = "风铃纸墨客" },
    { id = 4, edition = 4, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 6, tier = "medal",  correct = 7,  total = 10, score = 710,  day = 50, playerName = "风铃纸墨客" },
}
State.Touch()
Hud.OpenTrophy(1)
Step(0.20)
Shot("90_v22_trophy_case")
Hud.CloseModal()

-- 91: 文创精品架
State.UnlockZone("east")
local tcPrevC, tcPrevR = Map.FindAutoSpot(State.data.layout, State.data.zones, "trophy_case", 0)
if tcPrevC then State.PlaceNewFurniture("trophy_case", tcPrevC, tcPrevR, 0) end
local mrPrevC, mrPrevR = Map.FindAutoSpot(State.data.layout, State.data.zones, "merch_rack", 0)
if mrPrevC then State.PlaceNewFurniture("merch_rack", mrPrevC, mrPrevR, 0) end
Map.ApplyLayout(State.data.layout, State.data.zones)
OutingPrev.AddMerchToInv(1, 3, 2)
OutingPrev.AddMerchToInv(2, 2, 2)
OutingPrev.AddMerchToInv(3, 1, 2)
OutingPrev.AddMerchToInv(4, 2, 1)
OutingPrev.AutoFillMerchRack(1)
Hud.OpenMerch(1)
Step(0.20)
Shot("91_v22_merch_rack")
Hud.CloseModal()

-- 92: 店内场景含奖杯柜、文创架及右侧盛事浮标
State.data.day = 5
State.data.outing.playedDays = {}
OutingPrev.OnNewDay(5)
World.phase = "open"
Step(0.20)
Shot("92_v22_shop_scene")

-- 93: V23 外出答题室外礼堂背景
State.data.day = 5
State.data.outing.playedDays = {}
OutingPrev.OnNewDay(5)
OutingPrev.StartQuiz(false)
Hud.OpenOuting()
Step(0.20)
Shot("93_v23_outing_quiz_bg")
Hud.CloseModal()

-- 94: V23 文创游园会室外水岸市集背景
State.data.day = 10
State.data.outing.tickets = 0
State.data.outing.ticketDay = 0
OutingPrev.OnNewDay(10)
OutingPrev.StartMerchRound()
OutingPrev.FlipMerchCell(1)
Hud.OpenOuting()
Step(0.20)
Shot("94_v23_outing_merch_bg")
Hud.CloseModal()

-- 95: V23 第6天读书沙龙（自愿开启/跳过选择弹窗）
local SalonPrev = require("game/Salon")
State.data.day = 6
State.Touch()
SalonPrev.OnNewDay(6)
Hud.OpenSalon()
Step(0.20)
Shot("95_v23_salon_modal")
Hud.CloseModal()

-- 96: V23 读书沙龙开启后，店内落座读客冒出讨论气泡 + 门口立牌
SalonPrev.Start("novel")
World.phase = "open"
Step(0.25)
-- 确保预览帧中有两位相邻落座读者正在热聊同一部经典小说
World.customers = {}
local s1 = Map.seats[1] and Map.seats[1].chair or { 12, 14 }
local s2 = Map.seats[2] and Map.seats[2].chair or { s1[1] + 2, s1[2] }
World.customers[1] = {
    x = s1[1] + 0.5, y = s1[2] + 0.4, c = s1[1], r = s1[2], dir = "down", state = "sit",
    active = true, moving = false, anim = 0, drinkServed = true, timer = 18, salonChatT = 2.0,
    say = "主人公的抉择太揪心了", sayT = 3.0, sayTone = "salon",
    type = Config.CUSTOMER_TYPES[1], pal = { h = 1, s = 1, c = 2, p = 1, a = 2 },
}
World.customers[2] = {
    x = s2[1] + 0.5, y = s2[2] + 0.4, c = s2[1], r = s2[2], dir = "left", state = "sit",
    active = true, moving = false, anim = 0, drinkServed = true, timer = 18, salonChatT = 2.0,
    say = "我也最震撼那一章的反转！", sayT = 3.0, sayTone = "salon",
    type = Config.CUSTOMER_TYPES[3] or Config.CUSTOMER_TYPES[1], pal = { h = 3, s = 1, c = 4, p = 2, a = 4 },
}
Shot("96_v23_salon_live_bubbles")
World.customers = {}

local f = assert(io.open(OUT .. "list.txt", "w"))
f:write(table.concat(shots, "\n"))
f:close()
print("[preview] 共 " .. #shots .. " 张")
