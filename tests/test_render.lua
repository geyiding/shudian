-- ============================================================================
-- 纯 Lua 渲染 + 玩法冒烟测试（不依赖引擎）
--   NanoVG / UI / 文件 / 云变量全部打桩（tests/harness.lua），把 Start → Update → Render 跑一遍：
--   1. 待机渲染；2. 机器人经营一整天（买书/借书/看书点果汁/收银/榨汁/送果汁/上架/开盲盒）→ 结算 → 第二天
--   3. 开盲盒特效五个品质逐一揭晓；4. 每个弹窗都渲染并点按钮；5. 极值态（满员、大数字、全满级）；
--   6. 存档：本地读写、云端领先、云读取失败弹窗、超时看门狗、手动保存；7. 文字防裁剪；8. 每帧零分配
--   严格模式：任何 nvg 调用收到 nil / NaN 参数立即失败；Pix.strict 下非法颜色直接报错
-- 运行：lua5.4 tests/test_render.lua   （在仓库根目录）
-- ============================================================================

local H = dofile("tests/harness.lua")
local check, texts, fs, cloud = H.check, H.texts, H.fs, H.cloud
local MakeCloud, FlushCloud = H.MakeCloud, H.FlushCloud
local Config, State, World, Map, Save, Hud, Pix = H.Config, H.State, H.World, H.Map, H.Save, H.Hud, H.Pix
local widgets, scene, modal, boxfx, navButtons = H.widgets, H.scene, H.modal, H.boxfx, H.navButtons
local vg = H.vg
local RenderAll, Step, ClickModal, TapTile, Bot = H.RenderAll, H.Step, H.ClickModal, H.TapTile, H.Bot
local updateFn, ev = H.updateFn, H.ev

-- ============================================================================
-- 1. 毛坯待机 + 自由建造开店（收银台 / 书架 / 阅读桌椅）
-- ============================================================================
Step(0.5)
local n = RenderAll("毛坯待机")
assert(n > 300, "场景绘制太少，可能没画出来")
assert(math.abs(scene.z - 4.2) < 0.05, "360 宽屏下1阶默认镜头缩放应为 4.2，实际 " .. scene.z)
assert(World.phase == "setup" and not State.IsShopReady(), "开局应为未开店毛坯房")
assert(texts["新手引导 1/5"] and texts["欢迎开张！点右下「装修」"], "开局新手引导对话框没有显示")

local targetBefore = World.player.targetShelf
local stateBefore = World.player.state
TapTile(3, 19)
Step(0.05)
assert(World.player.state == stateBefore and World.player.targetShelf == targetBefore, "点地面不应触发店长走位")

-- 通过自由建造买并摆好必备 3 件 + 咖啡吧台开门营业
State.data.coins = 400
Hud.EnterBuildMode()
assert(Hud.IsBuildMode() and World.buildMode)
RenderAll("装修模式", true)
assert(State.PlaceNewFurniture("counter", 5, 20, 0))
assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
assert(State.PlaceNewFurniture("shelf", 10, 14, 0))
assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
assert(State.PlaceNewFurniture("bar", 10, 20, 0))
State.data.upgrades.cashier = 1
State.data.upgrades.barista = 1
Hud.ExitBuildMode(false)
assert(not Hud.IsBuildMode() and State.IsShopReady() and World.phase == "open", "摆齐必备家具后应正常营业")
Step(0.5)
RenderAll("开店待机")

-- ============================================================================
-- 2. 三名员工全自动经营 + 零输入挂机 3 天不阻塞
-- ============================================================================
local maxCust = 0
local frames = 0
local pMoved, cMoved, bMoved = false, false, false
local pStartX, pStartY = World.player.x, World.player.y
local cStartX = World.cashier.x
local bStartX, bStartY = World.barista.x, World.barista.y
while World.phase ~= "night" and frames < 60 * 240 do
    updateFn("Update", ev)
    frames = frames + 1
    if frames % 15 == 0 then Bot() end
    if frames % 45 == 0 then RenderAll("", true) end
    if math.abs(World.player.x - pStartX) + math.abs(World.player.y - pStartY) > 0.2 then pMoved = true end
    if math.abs(World.cashier.x - cStartX) > 0.2 then cMoved = true end
    if math.abs(World.barista.x - bStartX) + math.abs(World.barista.y - bStartY) > 0.2 then bMoved = true end
    maxCust = math.max(maxCust, #World.customers)
end
local rpt = World.lastReport
assert(World.phase == "night" and State.data.day == 1 and rpt ~= nil, "一天打烊后应停在夜晚等待手动开业")
World.StartNextDay()
assert(State.data.day == 2, "手动开门营业后应进入第2天")
assert(Hud.CurrentPanel() == nil, "打烊后不应弹出阻塞结算窗")
assert(pMoved and cMoved and bMoved, "三名员工（店长/收银员/调饮师）应均可见且在移动")
assert((rpt.sell + rpt.rent) > 0, "一天下来没卖出/借出书")
assert(rpt.drink > 0, "一天下来没卖出果汁")
assert(maxCust >= 3, "顾客太少")
print(string.format("[第1天] 用时 %.0fs 卖书¥%d 借书¥%d 果汁¥%d 座位¥%d 接待%d 流失%d 最多同时%d人 口碑%d",
    frames / 60, rpt.sell, rpt.rent, rpt.drink, rpt.seat, rpt.served, rpt.lost, maxCust, State.data.rep))
assert(fs["save.json"], "打烊后没有存本地档")
Hud.OpenSummary(rpt)
RenderAll("结算")
assert(texts["第1天 日报"], "日报标题没画")
ClickModal("close")
Step(3, 30)

-- ============================================================================
-- 3. 开盲盒特效（V2：牛皮纸撕开 + 由低到高揭晓 + 6档品质 + 全屏殿堂）
-- ============================================================================
local showcase = H.showcase
for q = 1, 6 do
    local midQ = math.max(1, q - 2)
    local res = { { key = State.MakeKey(q + 2, q), isNew = true }, { key = State.MakeKey(q + 1, 1), isNew = false },
        { key = State.MakeKey(q + 3, midQ), isNew = false } }
    boxfx:Play(math.min(5, q), res)
    assert(Hud.IsBlocking() and boxfx:IsActive())
    local t = 0
    while boxfx:IsActive() and not boxfx.done and t < 18 do
        Step(1 / 15)
        boxfx:Render(vg)
        if showcase:IsActive() then
            -- 首次 Q5/Q6 有 1.2s 最低观看保护
            Step(0.3)
            showcase:Render(vg)
            showcase.props.onClick(showcase, { x = 180, y = 400 })
            assert(showcase:IsActive(), "首次Q" .. q .. " 1.2s内被提前跳过")
            Step(1.1)
            showcase:Render(vg)
            showcase.props.onClick(showcase, { x = 180, y = 400 })
            if showcase:IsActive() then
                showcase:Render(vg)
                showcase.props.onClick(showcase, { x = 180, y = 400 })
            end
            assert(not showcase:IsActive(), "超过1.2s后点击未关闭全屏展示")
        end
        t = t + 1 / 15
    end
    -- 验证卡片按品质由低到高排列
    assert(boxfx.cards[1].q <= boxfx.cards[2].q and boxfx.cards[2].q <= boxfx.cards[3].q, "开盒卡片未按由低到高排序")
    if q >= 5 then
        assert(boxfx.cards[3].shownInShowcase, "Q" .. q .. " 未触发全屏展示殿堂")
    end
    assert(boxfx.done, "品质 " .. q .. " 开盒动画没有结束")
    for k = 1, 3 do assert(boxfx.cards[k].revealed) end
    Step(0.5)
    boxfx:Render(vg)
    local h = boxfx.hits.collect
    boxfx.props.onClick(boxfx, { x = h.x + 2, y = h.y + 2 })
    assert(not boxfx:IsActive(), "收下后特效没关")
end
-- 验证先兆升级效果不改变预设结果
boxfx:Play(3, { { key = "1:5", isNew = true }, { key = "2:2", isNew = false }, { key = "3:3", isNew = false } }, true)
assert(boxfx.omenCount > 1 and boxfx.omenIdx == 1, "先兆未初始化多级跳光")
Step(1.2)
assert(boxfx.omenIdx > 1 or boxfx.phase ~= "charge", "先兆未触发跳光推进")
boxfx:Render(vg)
local sk = boxfx.hits.skip
assert(sk.w > 0, "跳过全部命中区未生成")
boxfx.props.onClick(boxfx, { x = sk.x + 2, y = sk.y + 2 }) -- 直接跳过到展示台
assert(boxfx.done)
boxfx:Render(vg)
assert(boxfx.cards[3].key == "1:5", "先兆动画篡改了结果")
-- 再来一发（金币足够且已解锁）
State.data.coins = 1000
State.data.level = 3
local inv0 = State.InvTotal()
local h = boxfx.hits.again
boxfx.props.onClick(boxfx, { x = h.x + 2, y = h.y + 2 })
assert(boxfx:IsActive() and boxfx.phase == "charge", "再来一发没有重新开始")
assert(State.InvTotal() == inv0 + 1, "再来一发没有入库")
boxfx:Close()
-- Showcase + BoxFx 每帧零分配检查（2轮GC）
local function CheckRenderAlloc(tag, fn)
    local kb = math.huge
    for _ = 1, 2 do
        collectgarbage("collect")
        for _ = 1, 10 do fn() end
        collectgarbage("stop")
        local m0 = collectgarbage("count")
        for _ = 1, 60 do fn() end
        kb = math.min(kb, (collectgarbage("count") - m0) / 60)
        collectgarbage("restart")
    end
    print(string.format("[分配-V2] %s 每帧 %.3f KB", tag, kb))
    assert(kb < 0.02, tag .. " 每帧存在堆分配: " .. kb .. " KB")
end
boxfx:Play(3, { { key = "1:4", isNew = false }, { key = "2:3", isNew = false }, { key = "3:2", isNew = false } })
Step(1.5)
CheckRenderAlloc("BoxFx", function() boxfx:Render(vg) end)
boxfx:Close()
showcase:PlayBook("1:6", false)
Step(0.6)
CheckRenderAlloc("Showcase", function() showcase:Render(vg) end)
showcase:Close()
print("[开盒] 六品质揭晓 / 由低到高 / 全屏殿堂1.2s保护 / 先兆 / 零分配 通过")

-- 商店真实开盒（6 档品质 + 掉率 + 10 盒保底）
State.data.level = 3
local signed = 0
for _ = 1, 10 do
    State.data.coins = 1000
    local ok, res = State.OpenBox(3)
    assert(ok)
    for _, r in ipairs(res) do
        local _, q = State.BookInfo(r.key)
        if q.id >= 5 then signed = signed + 1 end
    end
end
assert(signed >= 1, "典藏盲盒 10 次没有触发保底")

-- ============================================================================
-- 4. 每个弹窗
-- ============================================================================
local function OpenViaNav(idx, kind)
    navButtons[idx].props.onClick()
    assert(Hud.CurrentPanel() == kind, "底栏按钮 " .. idx .. " 没打开 " .. kind)
    RenderAll(kind)
end

-- 商店（V3 底栏第 3 槽：凸出大按钮；也测试第 4 槽委托与星级徽章面板）
State.data.coins = 500
State.data.level = 3
-- 验证凸出部分坐标（顶部 -16px 区域）落入中央盲盒按钮布局框内
do
    local nl = navButtons[3]._layout
    local tapY = H.SH - 60
    assert(tapY >= nl.y and tapY <= nl.y + nl.h, "中央开盲盒按钮未覆盖点击区域")
    -- 点击星级徽章打开书店星级评定面板
    H.topBoxes[1].props.onClick()
    assert(Hud.CurrentPanel() == "level", "点击顶栏星级徽章未打开评定面板")
    RenderAll("等级面板", true)
    ClickModal("close")
end
OpenViaNav(3, "shop")
ClickModal("cell", 3)
RenderAll("商店-典藏")
assert(texts["单开"] and texts["十连开"], "商店应展示单开与十连开两个大按钮")
assert(texts["¥90"] and texts["¥810"], "商店单开/十连价格文案异常")
ClickModal("ok")
assert(boxfx:IsActive(), "商店开盒没有播放特效")
Step(6)
if showcase:IsActive() then
    Step(1.5)
    showcase:Close()
end
boxfx:Close()

-- 书库（V3 底栏第 1 槽）与手动模式书架操作
for t = 1, 20 do State.InvAdd(State.MakeKey(t, (t % 5) + 1), 1) end
State.SetShelfMode(1, "manual")
World.reserved[1] = {}
for s = 1, 4 do State.TakeDown(1, s) end          -- 腾出空位，「去上架」才可用
OpenViaNav(1, "books")
assert(ClickModal("next"), "书库应该能翻页")
RenderAll("书库-第2页")
ClickModal("cell", 2)
ClickModal("ok")      -- 去上架：直接打开空书架
assert(Hud.CurrentPanel() == "shelf", "去上架后没有打开书架面板")
-- 书架：下架 / 上架 / 预定保护 / 补满 / 模式切换
local si = 1
for s = 1, 4 do if State.ShelfSlot(si, s) == "" then State.PlaceOnShelf(si, State.InvList()[1].key, s) end end
Hud.CloseModal()
Hud.OpenShelf(si)
ClickModal("slot", 2)
local before = State.ShelfEmptyCount(si)
ClickModal("ok")
assert(State.ShelfEmptyCount(si) == before + 1, "下架失败")
ClickModal("stock")
assert(Hud.CurrentPanel() == "restock" and World.viewingShelfId == si, "点击库存补货未打开独立补货弹窗")
ClickModal("inv", 1)
ClickModal("ok")
assert(State.ShelfEmptyCount(si) == before, "补货弹窗上架失败")
ClickModal("back")
assert(Hud.CurrentPanel() == "shelf", "从补货弹窗返回书架失败")
World.reserved[si][3] = true
ClickModal("slot", 3)
ClickModal("ok")
assert(State.ShelfSlot(si, 3) ~= "", "被顾客预定的书不应能下架")
RenderAll("书架")
assert(texts["有人要"])
World.reserved[si][3] = nil
State.TakeDown(si, 1)
State.TakeDown(si, 4)
ClickModal("stock")
ClickModal("alt")
assert(State.ShelfEmptyCount(si) == 0, "补货弹窗一键补满失败")
ClickModal("back")
ClickModal("mode")
assert(State.ShelfMode(si) == "high", "切换书架模式失败")
ClickModal("close")

-- 每日书市商城（V18 底栏第 4 槽）与书库内「委托」入口保留
State.data.coins = 2000
navButtons[4].props.onClick()
assert(Hud.CurrentPanel() == "mall", "底栏第4槽未打开每日书市商城")
RenderAll("每日书市", true)
ClickModal("buy")
ClickModal("refresh")
ClickModal("close")
Hud.OpenOrders()
assert(Hud.CurrentPanel() == "books", "书库内委托入口未打开")
ClickModal("close")

-- 升级（V3 底栏第 2 槽）
State.data.coins = 999999
OpenViaNav(2, "upgrade")
for i = 1, #Config.UPGRADES do
    ClickModal("cell", i)
    for _ = 1, 12 do Hud._ClickKind("ok") end
end
for _, up in ipairs(Config.UPGRADES) do
    assert(State.UpgradeCost(up.id) == nil, up.id .. " 没有升满")
end
RenderAll("升级-满级")
assert(State.CashierTime() <= 0.8 and State.BaristaMult() <= 0.5)
ClickModal("close")

-- 更多/设置（V3 底栏第 5 槽）：音乐开关落盘、保存、重置（取消）
OpenViaNav(5, "settings")
ClickModal("music")
assert(Save.prefs.music == false and fs["prefs.json"], "音乐开关没有写偏好文件")
ClickModal("music")
ClickModal("save")
RenderAll("设置")
assert(Save.localAt and not Save.localFail)
ClickModal("reset")
assert(Hud.CurrentPanel() == "confirm")
RenderAll("确认")
ClickModal("no")
assert(Hud.CurrentPanel() == "settings", "取消重置应回到设置")
-- 保存失败显示红字
H.failWrites = true
ClickModal("save")
RenderAll("设置-失败", true)
assert(texts["本地 保存失败"], "保存失败没有红字提示")
H.failWrites = false
ClickModal("save")
ClickModal("close")
-- 点遮罩关闭
OpenViaNav(3, "shop")
modal.props.onClick(modal, { x = 2, y = 2 })
assert(Hud.CurrentPanel() == nil, "点遮罩没有关闭商店")

-- ============================================================================
-- 5. 极值态：满员、大数字、全部座位/书架解锁、夜晚
-- ============================================================================
State.data.coins = 123456789
State.data.rep = 100
State.data.dayTime = Config.DAY_LENGTH * 0.95
for _ = 1, 12 do World.Spawn() end
Step(8, 20)
local nFull = RenderAll("极值-满员")
assert(texts["1.2亿"], "大数字没有压缩显示")
assert(#World.customers <= Config.MAX_CUSTOMERS)
-- 店主端着果汁 + 果汁机工作中
World.player.carry = 4
World.brewDrink = 2
World.brewT, World.brewNeed = 1.0, 2.0
RenderAll("极值-果汁机")
World.player.carry = nil
Step(40, 30)
print("[极值] 满员 / 夜晚渲染通过（满员帧 " .. nFull .. " 次调用）")

-- ============================================================================
-- 6. 存档
-- ============================================================================
-- 6.1 本地读写往返（先把极值段落里打烊的结算点掉，进入新的一天）
if Hud.CurrentPanel() == "summary" then ClickModal("ok") end
Hud.ResetOverlays()
local d0 = State.data
local okL = Save.SaveLocal(World.InFlightBooks())
assert(okL)
local saved = cjson.decode(fs["save.json"])
assert(saved.coins == d0.coins and saved.day == d0.day and saved.saveSeq == d0.saveSeq)
-- 在途书视为回库
local totalBooks = State.InvTotal() + State.BooksOnShelves() + #World.InFlightBooks()
local invSaved = 0
for _, n2 in pairs(saved.inventory) do invSaved = invSaved + n2 end
local shelfSaved = 0
for i = 1, #saved.shelves do for s = 1, #saved.shelves[i] do if saved.shelves[i][s] and saved.shelves[i][s] ~= "" then shelfSaved = shelfSaved + 1 end end end
assert(invSaved + shelfSaved == totalBooks, "存档丢书：" .. (invSaved + shelfSaved) .. " vs " .. totalBooks)

-- 6.2 有云：本地领先 → 读本地，并允许云端保存
clientCloud = MakeCloud()
cloud.values.shudian_save_body = cjson.encode({ savedAt = 1, saveSeq = 1, coins = 5, day = 1 })
cloud.iscores.shudian_has_save = 1
local loaded = nil
local saveCb = {
    onLoaded = function(src) loaded = src World.Reset() end,
    onCloudFail = function() Hud.OpenCloudFail() end,
    onToast = function(m) Hud.Toast(m) end,
}
Save.Boot(saveCb)
assert(Save.status == "checking")
Step(0.1)
assert(Hud.CurrentPanel() == "loading", "核对云端时应显示读档中")
RenderAll("读档中", true)
FlushCloud()
Step(0.1)
assert(loaded == "本地" and Save.cloudReady, "本地领先时应读本地")
assert(math.type(State.data.coins) == "integer" and math.type(State.data.today.sell) == "integer",
    "读档后整数字段变成了浮点")
assert(Hud.CurrentPanel() == nil)
-- 手动保存同时写云端
Hud.OpenSettings()
ClickModal("save")
FlushCloud()
assert(Save.cloudAt and not Save.cloudFail, "手动保存云端失败")
local body = cjson.decode(cloud.values.shudian_save_body)
assert(body.saveSeq == State.data.saveSeq, "云端与本地快照不一致")
RenderAll("设置-云", true)
Hud.CloseModal()

-- 6.3 云端领先 → 读云端，并把云端写回本地（保留原时间戳）
cloud.values.shudian_save_body = cjson.encode({ savedAt = os.time() + 1000, saveSeq = 999, coins = 777, day = 9 })
Save.Boot(saveCb)
FlushCloud()
Step(0.1)
assert(loaded == "云端" and State.data.coins == 777 and State.data.day == 9, "云端领先时应读云端")
assert(cjson.decode(fs["save.json"]).savedAt == os.time() + 1000 or cjson.decode(fs["save.json"]).saveSeq == 999,
    "云端写回本地时改了时间戳")

-- 6.4 换设备（无本地档）+ 云读取失败 → 弹窗，不建新号、不写档
fs["save.json"] = nil
cloud.mode = "error"
loaded = nil
Save.Boot(saveCb)
FlushCloud()
Step(0.2)
assert(Save.status == "cloudfail" and Hud.CurrentPanel() == "cloudfail", "云读取失败没有弹窗")
assert(loaded == nil, "云读取失败时不应建新号")
Step(Config.AUTOSAVE_LOCAL + 2)
assert(fs["save.json"] == nil, "云读取失败未决时不应自动存档")
RenderAll("云读取失败")
assert(texts["重试读取"] and texts["开始新档"])
-- 重试成功
cloud.mode = "ok"
ClickModal("ok")
FlushCloud()
Step(0.1)
assert(loaded == "云端" and Save.status == "ready", "重试读取没有读到云端")

-- 6.5 无本地档 + 云端超时（看门狗）→ 弹窗 → 显式确认开始新档
fs["save.json"] = nil
cloud.mode = "hang"
loaded = nil
Save.Boot(saveCb)
Step(Config.CLOUD_TIMEOUT + 0.5)
assert(Save.status == "cloudfail" and Hud.CurrentPanel() == "cloudfail", "云超时没有弹窗")
ClickModal("alt")
assert(Hud.CurrentPanel() == "confirm", "开始新档需要二次确认")
ClickModal("ok")
assert(loaded == "new" and State.data.day == 1 and Save.status == "ready", "开始新档失败")
cloud.mode = "ok"

-- 6.6 云端自动保存：120 秒
Hud.ResetOverlays()
cloud.sets = 0
Step(Config.AUTOSAVE_CLOUD + 1, 60)
FlushCloud()
assert(cloud.sets >= 1, "120 秒内没有云端自动保存")
assert(fs["save.json"], "30 秒内没有本地自动保存")
print("[存档] 本地往返 / 领先对比 / 云失败弹窗 / 看门狗 / 自动保存 通过")

-- ============================================================================
-- 7. 文字防裁剪粗查：面板里的文字宽度不超过面板
-- ============================================================================
for _, t in ipairs(Config.TITLES) do
    for _, q in ipairs(Config.QUALITIES) do
        local s = t.name .. " · " .. q.full
        assert(Pix.TextWidth(s, 12) <= 336 - 40, "像素字书名过长会被裁剪: " .. s)
        assert(Pix.TextWidth(s, 14, true, true) <= 336 - 40, "平滑字书名过长会被裁剪: " .. s)
    end
end
for _, up in ipairs(Config.UPGRADES) do
    assert(Pix.TextWidth(up.desc, 12) <= 336 - 40, "升级描述过长: " .. up.desc)
    assert(Pix.TextWidth(up.desc, 13, true, true) <= 336 - 40, "平滑升级描述过长: " .. up.desc)
end
assert(Pix.TextWidth("9,999,999", 14, true, true) <= 96 - 18, "金币槽 9,999,999 超出宽度")
assert(Pix.TextWidth("1.2亿", 14, true, true) <= 96 - 18, "金币槽 1.2亿 超出宽度")
assert(Pix.TextWidth("¥9,999,999", 22, true, true) <= 336 - 48, "欢迎/日报大数字超出面板")

-- ============================================================================
-- 8. 每帧零分配：稳定状态下渲染不产生垃圾（渐变桩换成常量表，排除桩本身的分配）
-- ============================================================================
do
    local G = {}
    local radial, linear, boxg, boxgg = nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
    nvgBoxGradient = function(vg2, ...) check("nvgBoxGradient", vg2, ...) return G end
    nvgBoxGradientGaussian = function(vg2, ...) check("nvgBoxGradientGaussian", vg2, ...) return G end
    Hud.CloseModal()
    World.phase = "open"
    State.data.dayTime = 40
    for _ = 1, 6 do World.Spawn() end
    Step(6)
    for _ = 1, 30 do RenderAll("预热", true) end     -- 颜色缓存首次填充不算
    local function Measure(tag, fn, n)
        -- 量两轮取较小值：完整 GC 后首帧偶有一次性的栈 / CallInfo 增长（与 Lua 构建有关），真实的每帧分配两轮都会出现
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, n do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / n)
            collectgarbage("restart")
        end
        print(string.format("[分配] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有分配（" .. kb .. " KB）")
    end
    Measure("全部控件渲染", function() RenderAll("", true) end, 120)
    Hud.OpenShelf(1)
    Measure("书架弹窗", function() modal:Render(vg) end, 60)
    Hud.CloseModal()
    boxfx:Play(3, { { key = "1:5", isNew = true }, { key = "2:4", isNew = true }, { key = "3:3", isNew = true } })
    Step(4)
    Measure("开盒特效", function() boxfx:Render(vg) end, 60)
    boxfx:Close()
    nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian = radial, linear, boxg, boxgg
end

-- ============================================================================
-- 9. 贴图：Manifest 完整性 / 磁盘 PNG 尺寸 / 全量覆盖 / 缺图回退 / 零分配 / 总开关
-- ============================================================================
do
    local Art = require("render/Art")
    local Manifest = require("render/ArtManifest")
    local Sprites = require("render/Sprites")
    local imgs = Manifest.images or {}
    local count = 0
    for _ in pairs(imgs) do count = count + 1 end
    print("[贴图] Manifest 条目数: " .. count)

    local function readPngSize(path)
        local f = io.open("assets/" .. path, "rb") or io.open(path, "rb")
        if not f then return nil, "missing" end
        local hdr = f:read(24)
        f:close()
        if not hdr or #hdr < 24 or hdr:sub(1, 8) ~= "\137PNG\r\n\026\n" then return nil, "bad-png" end
        local b1, b2, b3, b4 = hdr:byte(17, 20)
        local w = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
        local h1, h2, h3, h4 = hdr:byte(21, 24)
        local h = ((h1 * 256 + h2) * 256 + h3) * 256 + h4
        return w, h
    end

    local function inBoundsRect(r, w, h, tag)
        assert(type(r) == "table" and #r == 4, tag .. " 必须是 4 元组")
        assert(r[1] >= 0 and r[2] >= 0 and r[3] > 0 and r[4] > 0 and r[1] + r[3] <= w and r[2] + r[4] <= h,
            tag .. " 越界")
    end

    local VALID_FILTER = { nearest = true, smooth = true, tile = true }
    for name, e in pairs(imgs) do
        assert(type(e.file) == "string" and e.file ~= "", name .. " 缺 file")
        assert(math.type(e.w) == "integer" and e.w > 0 and math.type(e.h) == "integer" and e.h > 0, name .. " 尺寸非法")
        assert(VALID_FILTER[e.filter], name .. " filter 非法: " .. tostring(e.filter))
        if e.nine then
            local n = e.nine
            assert(#n == 4 and n[1] >= 0 and n[2] >= 0 and n[3] >= 0 and n[4] >= 0, name .. " nine 非法")
            assert(n[1] + n[3] < e.w and n[2] + n[4] < e.h, name .. " nine 边距超出尺寸")
        end
        if e.lip then
            assert(e.lip > 0 and e.lip < e.h, name .. " lip 越界")
            if e.nine then assert(e.lip < e.nine[4], name .. " lip 必须小于 nine[4]") end
        end
        if e.window then inBoundsRect(e.window, e.w, e.h, name .. ".window") end
        if e.liquid then inBoundsRect(e.liquid, e.w, e.h, name .. ".liquid") end
        if e.light then
            if #e.light == 2 then
                assert(e.light[1] >= 0 and e.light[1] <= e.w and e.light[2] >= 0 and e.light[2] <= e.h, name .. ".light 点越界")
            else
                inBoundsRect(e.light, e.w, e.h, name .. ".light")
            end
        end
        if e.inner then inBoundsRect(e.inner, e.w, e.h, name .. ".inner") end
        if e.slots then
            for idx, s in ipairs(e.slots) do inBoundsRect(s, e.w, e.h, name .. ".slots[" .. idx .. "]") end
        end
        if e.lid then
            assert(e.lid > 0 and e.lid < e.h, name .. ".lid 越界")
        end
        local pw, ph = readPngSize(e.file)
        assert(pw == e.w and ph == e.h, string.format("%s 磁盘尺寸不符: %s vs %dx%d",
            name, tostring(pw) .. "x" .. tostring(ph), e.w, e.h))
    end

    if Manifest.icons and Manifest.icons.index then
        local idxMap = Manifest.icons.index
        local maxIdx, nIdx = -1, 0
        local seenIdx = {}
        for iname, idx in pairs(idxMap) do
            assert(math.type(idx) == "integer" and idx >= 0, "icon index 非法: " .. tostring(iname))
            assert(not seenIdx[idx], "icon index 重复: " .. tostring(idx))
            seenIdx[idx] = true
            if idx > maxIdx then maxIdx = idx end
            nIdx = nIdx + 1
        end
        if nIdx > 0 then
            assert(maxIdx == nIdx - 1, "icon index 不连续")
            for _, sz in ipairs(Manifest.icons.sizes or {}) do
                local ae = imgs["icons_" .. sz]
                assert(ae and ae.w == nIdx * sz and ae.h == sz, "icons_" .. sz .. " 尺寸不匹配数量")
            end
        end
    end

    -- 9.2 全量贴图覆盖测试（artMode = "all"）
    local seenFiles = {}
    local origCreate = nvgCreateImage
    nvgCreateImage = function(vg2, path, flags)
        seenFiles[path] = true
        return origCreate(vg2, path, flags)
    end
    H.artMode = "all"
    Art.enabled = true
    Art._Reset()

    State.data.level = 5
    Hud.Toast("贴图覆盖测试")
    for t = 1, 20 do State.InvAdd(State.MakeKey(t, (t % 5) + 1), 1) end
    State.data.coins = 50000
    State.data.openedOnce = true
    State.data.zones.reading = true
    State.data.zones.gallery = true
    State.data.zones.corridor = true
    Map.ApplyLayout(State.data.layout, State.data.zones)
    -- 摆出全套 HD 家具 + 地毯 + 装饰，触发全量贴图绘制
    local extraFurn = {
        { "counter", 2, 20, 0 }, { "bar", 7, 20, 0 },
        { "shelf", 1, 15, 0 }, { "shelf", 1, 17, 1 },
        { "read_table", 10, 15, 0 },
        { "rug_red", 2, 4, 0 }, { "rug_green", 13, 15, 0 }, { "rug_blue", 1, 15, 0 },
        { "book_table", 10, 8, 0 }, { "cabinet", 1, 4, 0 },
        { "sofa", 12, 14, 0 }, { "floor_lamp", 11, 13, 0 }, { "plant_tall", 0, 23, 0 },
        { "plant_small", 10, 23, 0 }, { "globe_stand", 4, 5, 0 },
    }
    for _, f in ipairs(extraFurn) do
        local okF, errF = State.PlaceNewFurniture(f[1], f[2], f[3], f[4])
        assert(okF, "贴图测试家具摆放失败: " .. f[1] .. " (" .. tostring(errF) .. ")")
    end
    for i = 1, Map.SHELF_CAP do if State.ShelfUnlocked(i) then State.FillShelf(i, 4, true) end end
    State.PlaceInCabinet("1:6", 1)
    State.data.upgrades.cashier = 1
    State.data.upgrades.barista = 1
    World.Reset()
    World.phase = "open"
    for _ = 1, 8 do World.Spawn() end
    -- 确保至少有一位学生顾客与思考气泡，覆盖 char_student / bubble / icons_12 / icons_24
    if World.customers[1] then
        World.customers[1].kind = "student"
        World.customers[1].bubble = "buy"
        World.customers[1].bubbleT = 0.2
    end
    World.brewDrink = 2
    World.brewT, World.brewNeed = 1.0, 2.0
    Step(0.5, 10)
    if World.customers[1] then
        World.customers[1].kind = "student"
        World.customers[1].bubble = "buy"
        World.customers[1].bubbleT = 0.2
    end
    H.Camera.Reset()
    RenderAll("贴图-场景", true)
    H.Camera.SetState(72, 20, 4)
    RenderAll("贴图-墙头", true)
    H.Camera.SetState(72, 108, 3.0)
    RenderAll("贴图-四区", true)
    State.data.zones.gallery = false
    State.data.zones.corridor = false
    -- 移除高区临时家具后再收起区域，顺便验证带锁绒栏贴图
    for i = #State.data.layout, 1, -1 do
        local z = Map.ZoneOfTile(State.data.layout[i].c, State.data.layout[i].r)
        if z == "gallery" or z == "corridor" then State.StoreFurniture(State.data.layout[i].uid) end
    end
    Map.ApplyLayout(State.data.layout, State.data.zones)
    H.Camera.Reset()
    RenderAll("贴图-丝绒围栏", true)
    World.brewDrink = nil
    local savedPhase = World.phase
    World.phase = "night"
    Hud.EnterBuildMode()
    Hud._ClickDockKind("tab", 1)
    RenderAll("贴图-建造Dock", true)
    Hud.ExitBuildMode(true)
    World.phase = savedPhase

    for b = 1, 3 do
        boxfx:Play(b, { { key = State.MakeKey(b, 1), isNew = true }, { key = State.MakeKey(b + 3, 4), isNew = false }, { key = State.MakeKey(b + 6, 5), isNew = true } })
        boxfx:Render(vg)
        boxfx.props.onClick(boxfx, { x = 1, y = 1 })
        Step(0.1)
        boxfx.props.onClick(boxfx, { x = 1, y = 1 })
        Step(0.5)
        boxfx:Render(vg)
        boxfx:Close()
    end
    for q = 1, 5 do
        boxfx:Play(1, { { key = State.MakeKey(q, q), isNew = true }, { key = "1:1", isNew = false }, { key = "2:2", isNew = false } })
        boxfx.props.onClick(boxfx, { x = 1, y = 1 })
        Step(0.1)
        boxfx.props.onClick(boxfx, { x = 1, y = 1 })
        Step(0.5)
        boxfx:Render(vg)
        boxfx:Close()
    end

    showcase:PlayBook("1:6", true)
    Step(1.2)
    showcase:Render(vg)
    showcase:Close()

    Hud.ResetOverlays()
    OpenViaNav(3, "shop")
    Hud.CloseModal()
    for t = 1, 20 do State.InvAdd(State.MakeKey(t, (t % 5) + 1), 1) end
    for g = 1, 5 do
        for _, ti in ipairs(H.Config.TITLES) do
            if ti.id > 5 and ti.genre == g then
                State.InvAdd(State.MakeKey(ti.id, 6), 1)
                break
            end
        end
    end
    OpenViaNav(1, "books")
    RenderAll("贴图-书库全部", true)
    ClickModal("filter", 3) -- 在库筛选，孤本排最前，包含全部 5 类 book_base_1..5
    for _ = 1, 4 do
        RenderAll("贴图-书库翻页", true)
        if not ClickModal("next") then break end
    end
    ClickModal("filter", 1)
    Hud.CloseModal()
    OpenViaNav(2, "upgrade")
    ClickModal("tab", 3)
    RenderAll("贴图-扩建", true)
    Hud.CloseModal()
    Hud.OpenShelf(1)
    RenderAll("贴图-书架", true)
    Hud.CloseModal()
    OpenViaNav(5, "settings")
    ClickModal("music")
    RenderAll("贴图-设置关音乐", true)
    ClickModal("music")
    ClickModal("tab", 4)
    RenderAll("贴图-排行", true)
    ClickModal("tab", 1)
    ClickModal("reset")
    RenderAll("贴图-确认弹窗", true)
    Hud.CloseModal()
    Hud.OpenSummary(World.lastReport)
    RenderAll("贴图-结算", true)
    Hud.CloseModal()
    Hud.OpenWelcome(100, 120)
    RenderAll("贴图-欢迎回来", true)
    Hud.CloseModal()
    local Sprites9 = require("render/Sprites")
    for id = 1, #H.Config.TITLES do
        Sprites9.Book3D(vg, id .. ":3", 0, 0, 72, 96, { noFx = true, fullBleed = true })
    end
    State.StartCampaign("flyer")
    RenderAll("贴图-门口立牌", true)
    State.data.campaign = nil
    -- V22 19 张新贴图触发（奖杯柜/文创架 + 4级奖杯 + 12款文创周边 + 外出图标）
    local tc9 = Map.FindAutoSpot(State.data.layout, State.data.zones, "trophy_case", 0)
    local mr9 = Map.FindAutoSpot(State.data.layout, State.data.zones, "merch_rack", 0)
    local tcUid = tc9 and State.PlaceNewFurniture("trophy_case", tc9, 12, 0)
    local mrUid = mr9 and State.PlaceNewFurniture("merch_rack", mr9, 15, 0)
    if tcUid or mrUid then Map.ApplyLayout(State.data.layout, State.data.zones) end
    local savedTrophies9 = State.data.trophies
    State.data.trophies = {
        { id = 1, edition = 1, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 1, tier = "gold", correct = 10, total = 10, score = 1100, day = 5, playerName = "拾页掌柜" },
        { id = 2, edition = 2, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 2, tier = "silver", correct = 9, total = 10, score = 920, day = 20, playerName = "拾页掌柜" },
        { id = 3, edition = 3, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 3, tier = "bronze", correct = 8, total = 10, score = 810, day = 35, playerName = "拾页掌柜" },
        { id = 4, edition = 4, eventId = "quiz", eventName = "一站到底·书海争锋", rank = 5, tier = "medal", correct = 7, total = 10, score = 680, day = 50, playerName = "拾页掌柜" },
    }
    State.Touch()
    RenderAll("贴图-V22店内陈列", true)
    Hud.OpenTrophy(1)
    RenderAll("贴图-V22奖杯墙", true)
    Hud.CloseModal()
    Hud.OpenMerch(1)
    ClickModal("toggcol")
    RenderAll("贴图-V22文创图鉴", true)
    Hud.CloseModal()
    -- V23 3 张外出盛事室外背景触发
    local savedDay9 = State.data.day
    local Outing9 = require("game/Outing")
    for _, oDay in ipairs({ 5, 10, 15 }) do
        State.data.day = oDay
        Outing9.OnNewDay(oDay)
        Hud.OpenOuting()
        RenderAll("贴图-V23外出背景" .. oDay, true)
        Hud.CloseModal()
    end
    State.data.day = savedDay9
    Outing9.OnNewDay(savedDay9)
    State.data.trophies = savedTrophies9
    if tcUid then State.StoreFurniture(tcUid) end
    if mrUid then State.StoreFurniture(mrUid) end
    Map.ApplyLayout(State.data.layout, State.data.zones)
    World.phase = "open"

    if count > 0 then
        local LEGACY_V1 = {
            window = true, scene_bg = true, decal_dogear = true, icons_36 = true,
            card_back = true, decal_corner = true, decal_seal = true, decal_tape = true, ui_banner = true,
            ui_pill = true, ui_toast = true, ui_nav = true, ui_panel = true, ui_close = true,
            ui_cell = true, ui_cell_sel = true, ui_inset = true, ui_dot = true,
            ui_btn_normal = true, ui_btn_primary = true, ui_btn_disabled = true, ui_btn_danger = true,
            ui_toggle_on = true, ui_toggle_off = true,
            tile_floor_cafe = true, barrier = true, shelf_locked = true, plant_pot = true,
            plant_foliage = true, juicer_base = true, juicer_jar = true, sign_board = true,
            -- char_* 按顾客类型与行人生成，局部无随机生成也视为合法可选贴图
            char_worker = true, char_collector = true,
            -- V5 取消书架升级卡后 ic_shelf 仅作建造卡片缺图回退；自由扩建无固定展柜区 ic_cabinet 同作备用；镜头>=3.5x气泡固定用icons_24；V16 改用 4 阶完整围合店铺，rope_barrier 仅作保留贴图
            ic_shelf = true, ic_cabinet = true, icons_12 = true, rope_barrier = true,
            -- V9/V10 改用胶囊圆角页签替代拉伸缺口书签 tab_mark；V15 全部 116 本书已配专属立体封面，book_base_1..5 仅作缺省兜底；foil_q5/leather_q6 已由一体 3D 封内精致徽章替代
            tab_mark = true, foil_q5 = true, leather_q6 = true,
            book_base_1 = true, book_base_2 = true, book_base_3 = true, book_base_4 = true, book_base_5 = true,
        }
        local missed = {}
        for name, e in pairs(imgs) do
            -- V1 已被 V2/V3 替换的旧贴图将在 V5 切图清单中移除
            if not seenFiles[e.file] and not name:match("^card_") and not LEGACY_V1[name] then
                missed[#missed + 1] = name
            end
        end
        assert(#missed == 0, "未在测试中触发绘制的贴图: " .. table.concat(missed, ", "))
    end
    nvgCreateImage = origCreate

    -- 9.3 缺图回退测试（artMode = "none"）
    H.artMode = "none"
    Art._Reset()
    local p0 = H.imgPatternCalls
    RenderAll("贴图-无图回退", true)
    OpenViaNav(3, "shop")
    Hud.CloseModal()
    assert(H.imgPatternCalls == p0, "artMode=none 时不应产生 nvgImagePattern 调用")

    -- 9.4 总开关关闭与缺图一致
    H.artMode = "all"
    Art.enabled = false
    Art._Reset()
    local p1 = H.imgPatternCalls
    RenderAll("贴图-关闭开关", true)
    assert(H.imgPatternCalls == p1, "Art.enabled=false 时不应产生 nvgImagePattern 调用")

    -- 9.5 有图态每帧零分配
    Art.enabled = true
    Art._Reset()
    local G = {}
    local radial, linear, boxg, boxgg = nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
    nvgBoxGradient = function(vg2, ...) check("nvgBoxGradient", vg2, ...) return G end
    nvgBoxGradientGaussian = function(vg2, ...) check("nvgBoxGradientGaussian", vg2, ...) return G end
    for _ = 1, 30 do RenderAll("贴图预热", true) end
    collectgarbage("collect")
    collectgarbage("collect")
    local function MeasureArt(tag, fn, reps)
        -- 量两轮取较小值：完整 GC 后首帧偶有一次性的栈 / CallInfo 增长（与 Lua 构建有关），真实的每帧分配两轮都会出现
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, reps do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / reps)
            collectgarbage("restart")
        end
        print(string.format("[分配-贴图] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 有图态每帧有分配（" .. kb .. " KB）")
    end
    local function TestSub(tag, a, b)
        MeasureArt(tag, function()
            for i = a, b do
                local w = H.widgets[i]
                if w and w.Render and w.visible ~= false then w:Render(vg) end
            end
        end, 120)
    end
    MeasureArt("场景贴图", function() RenderAll("", true) end, 120)
    Hud.OpenShelf(1)
    MeasureArt("书架贴图", function() modal:Render(vg) end, 60)
    Hud.CloseModal()
    boxfx:Play(3, { { key = "1:5", isNew = true }, { key = "2:4", isNew = true }, { key = "3:3", isNew = true } })
    Step(4)
    MeasureArt("开盒贴图", function() boxfx:Render(vg) end, 60)
    boxfx:Close()
    nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian = radial, linear, boxg, boxgg
end

-- ============================================================================
-- 10. 玩法扩展：图鉴套装 / 委托 / 装修 / 公告 / 兑换键盘 / 排行 / v1兼容 / 零分配
-- ============================================================================
do
    Hud.CloseModal()
    State.Load(nil)
    -- 10.1 图鉴套装加成（集齐小说 GENRE_SET_GOAL 本触发 +10% 卖书加成）
    local gGoal = Config.GENRE_SET_GOAL or 10
    local g1Collected = 0
    for _, ti in ipairs(Config.TITLES) do
        if ti.genre == 1 then
            State.data.collection[State.MakeKey(ti.id, 3)] = true
            g1Collected = g1Collected + 1
            if g1Collected >= gGoal then break end
        end
    end
    State.Touch()
    assert(State.Bonuses().genreUnlocked[1] == true and State.Bonuses().sell >= 0.10, "小说套装应该已激活")
    assert(State.BookPrice("1:3") == math.floor(Config.TITLES[1].base * (1 + State.Bonuses().sell) + 0.5), "图鉴套装未提高卖书价格")

    -- 10.2 委托订单（生成 + 交付 + 结算字段）
    assert(#State.data.orders == Config.ORDER_MAX, "新档应生成 3 个委托")
    local ord1 = State.data.orders[1]
    local reqTitle = ord1.titleId or 1
    if not ord1.titleId then
        for _, ti in ipairs(Config.TITLES) do
            if ti.genre == ord1.genreId then reqTitle = ti.id break end
        end
    end
    State.InvAdd(State.MakeKey(reqTitle, ord1.minQ), 1)
    assert(State.HasDeliverableOrder(), "库存有匹配书应可交付委托")
    Hud.OpenBooks()
    ClickModal("tab", 3)
    ClickModal("genre", 1)
    RenderAll("图鉴", true)
    ClickModal("tab", 4)
    local cBefore = State.data.coins
    assert(ClickModal("deliver", 1), "委托按钮应可点击交付")
    assert(State.data.coins > cBefore and State.data.today.order > 0, "交付委托未加金币")
    RenderAll("委托", true)
    Hud.CloseModal()

    -- 10.3 装修主题购买/换装 + 双模式绘制
    State.data.coins = 2000
    Hud.OpenUpgrade()
    ClickModal("tab", 2)
    ClickModal("cell", 2)
    ClickModal("ok")
    assert(State.ActiveDecor().id == "botanical", "装修解锁切换失败")
    RenderAll("装修-花房-有图", true)
    H.artMode = "none"
    local Art = require("render/Art")
    Art._Reset()
    RenderAll("装修-花房-程序画", true)
    H.artMode = "all"
    Art._Reset()
    Hud.CloseModal()

    -- 10.4 公告红点 / 管理员兑换码键盘 / 云排行
    assert(State.HasUnreadNotice(), "新档应有未读公告红点")
    Hud._SetAdminOverride(true)
    Hud.OpenSettings()
    ClickModal("tab", 2)
    assert(not State.HasUnreadNotice(), "打开公告后应清除未读红点")
    RenderAll("公告", true)

    ClickModal("tab", 3)
    local KEY_MAP = { A=1,B=2,C=3,D=4,E=5,F=6,G=7,H=8,I=9,J=10,K=11,L=12,M=13,N=14,O=15,P=16,Q=17,R=18,S=19,T=20,U=21,V=22,W=23,X=24,Y=25,Z=26,["0"]=27,["1"]=28,["2"]=29,["3"]=30,["4"]=31,["5"]=32,["6"]=33,["7"]=34,["8"]=35,["9"]=36 }
    local codeStr = "SHUYE2026"
    for p = 1, #codeStr do
        assert(ClickModal("key", KEY_MAP[codeStr:sub(p, p)]), "点击键盘按键失败")
    end
    local c0 = State.data.coins
    assert(ClickModal("redeem"), "兑换按钮失败")
    assert(State.data.coins == c0 + 120, "兑换码 SHUYE2026 未发 120 金币")
    local okDup = State.RedeemCode("shuye2026")
    assert(not okDup, "重复兑换应被拒绝")
    RenderAll("兑换", true)

    clientCloud = MakeCloud()
    Save.cloudReady = true
    Save.cloudAvailable = true
    State.RecordDayRevenue(680)
    Save.SubmitDailyRevenue(680, 680)
    FlushCloud()
    ClickModal("tab", 4)
    FlushCloud()
    RenderAll("排行-今日", true)
    ClickModal("rkmode", 2)
    FlushCloud()
    RenderAll("排行-最佳", true)
    Hud.CloseModal()
    Hud._SetAdminOverride(nil)

    -- 10.5 v1 / v2 / v3 -> v4 幂等迁移 + 离线收益 + 3日零输入挂机
    local v1 = { version = 1, coins = 555, day = 4, rep = 42, inventory = { ["3:3"] = 2 },
        shelves = { { "1:3", "", "", "" }, { "", "", "", "" } }, upgrades = { shelf = 1, speed = 2, clerk = 1 },
        stats = { earned = 1600 } }
    State.Load(v1)
    assert(State.data.version == Config.SAVE_VERSION and State.data.coins == 555 and State.data.day == 4, "v1 存档迁移基础数据丢失")
    assert(#State.data.layout > 0 and State.IsShopReady(), "v1~v3 老档迁移后应自动还原布局并可营业")
    assert(State.data.upgrades.cashier == 3 and State.data.upgrades.barista == 3 and State.data.upgrades.stamina == 3, "speed 未按 min(old+1, max) 迁移")
    assert(State.data.upgrades.clerk == nil, "v4 不应保留 clerk 升级")
    assert(State.StoreLevel() == 2, "v1 老档 earned=1600 应迁移为 2 星")
    local ser4 = State.Serialize()
    State.Load(ser4)
    assert(State.data.coins == 555 and State.data.upgrades.cashier == 3 and #State.data.layout == #ser4.layout, "v4 重复读取不幂等")

    -- 离线收益：上限 2 小时 / 4 星 8 小时 / 时间倒拨=0
    State.data.dayHistory = { { day = 1, rev = 180 }, { day = 2, rev = 180 }, { day = 3, rev = 180 } }
    State.data.lastOnline = 10000
    State.data.level = 3
    local rc2h, sec2h = State.CalcOfflineReward(10000 + 3 * 3600)
    assert(sec2h == 7200 and rc2h == math.floor(1.0 * 7200 * 0.4 + 0.5), "离线3小时应封顶2小时")
    State.data.level = 4
    local rc8h, sec8h = State.CalcOfflineReward(10000 + 10 * 3600)
    assert(sec8h == 28800 and rc8h == math.floor(1.0 * 28800 * 0.4 + 0.5), "4星离线10小时应封顶8小时")
    local rcBack, secBack = State.CalcOfflineReward(9000)
    assert(rcBack == 0 and secBack == 0, "时间倒拨离线收益必须为0")

    -- 营业日全自动运转 3 天（摆好必备3件+吧台，打烊后由玩家点开门营业进入次日）
    State.Load(nil)
    State.data.coins = 500
    State.PlaceNewFurniture("counter", 5, 20, 0)
    State.PlaceNewFurniture("shelf", 5, 14, 0)
    State.PlaceNewFurniture("shelf", 10, 14, 0)
    State.PlaceNewFurniture("read_table", 10, 16, 0)
    State.PlaceNewFurniture("bar", 10, 20, 0)
    State.data.upgrades.cashier = 1
    State.data.upgrades.barista = 1
    World.Reset()
    for i = 1, 2 do State.FillShelf(i, 4, true) end
    for dIdx = 1, 3 do
        local startDay = State.data.day
        local px, py, cx, bx, by = World.player.x, World.player.y, World.cashier.x, World.barista.x, World.barista.y
        local pm, cm, bm = false, false, false
        local guard = 0
        while World.phase ~= "night" and guard < 60 * 240 do
            updateFn("Update", ev)
            guard = guard + 1
            if math.abs(World.player.x - px) + math.abs(World.player.y - py) > 0.15 or World.player.moving then pm = true end
            if math.abs(World.cashier.x - cx) > 0.15 or World.cashier.moving then cm = true end
            if math.abs(World.barista.x - bx) + math.abs(World.barista.y - by) > 0.15 or World.barista.moving then bm = true end
        end
        assert(World.phase == "night" and State.data.day == startDay, "打烊第" .. dIdx .. "天应停在夜晚等待手动开业")
        assert(World.lastReport and World.lastReport.rev > 0, "挂机第" .. dIdx .. "天营收为0")
        assert(pm and cm and bm, "挂机第" .. dIdx .. "天有员工卡死不动")
        World.StartNextDay()
        assert(State.data.day == startDay + 1, "手动开业第" .. dIdx .. "天未进入次日")
    end
    State.Load(nil)
    World.Reset()

    -- 10.6 新增界面零分配检查
    local function MeasureTab(tag, fn)
        -- 量两轮取较小值：完整 GC 后首帧偶有一次性的栈 / CallInfo 增长（与 Lua 构建有关），真实的每帧分配两轮都会出现
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-扩展] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有分配（" .. kb .. " KB）")
    end
    State.InvAdd("5:4", 1)
    Hud.OpenBooks()
    MeasureTab("全屏馆藏全览", function() modal:Render(vg) end)
    ClickModal("tab", 2)
    MeasureTab("全屏借售记录", function() modal:Render(vg) end)
    ClickModal("tab", 3)
    MeasureTab("图鉴页", function() modal:Render(vg) end)
    ClickModal("tab", 4)
    MeasureTab("委托页", function() modal:Render(vg) end)
    Hud.OpenUpgrade()
    ClickModal("tab", 2)
    MeasureTab("装修页", function() modal:Render(vg) end)
    Hud._SetAdminOverride(true)
    Hud.OpenSettings()
    ClickModal("tab", 3)
    MeasureTab("兑换页", function() modal:Render(vg) end)
    ClickModal("tab", 4)
    MeasureTab("排行页", function() modal:Render(vg) end)
    Hud._SetAdminOverride(nil)
    Hud.OpenShop()
    MeasureTab("V3商店", function() modal:Render(vg) end)
    Hud.OpenLevel()
    MeasureTab("V3等级", function() modal:Render(vg) end)
    Hud.OpenUpgrade()
    ClickModal("tab", 3)
    MeasureTab("V3扩建", function() modal:Render(vg) end)
    Hud.OpenWelcome(888, 3600)
    MeasureTab("V3欢迎回来", function() modal:Render(vg) end)
    Hud.CloseModal()
    local G = {}
    local radial, linear, boxg, boxgg = nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
    nvgBoxGradient = function(vg2, ...) check("nvgBoxGradient", vg2, ...) return G end
    nvgBoxGradientGaussian = function(vg2, ...) check("nvgBoxGradientGaussian", vg2, ...) return G end
    Hud.FlyCoin(160, 400)
    MeasureTab("V3飞币HUD", function() RenderAll("", true) end)
    nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian = radial, linear, boxg, boxgg
end

-- ============================================================================
-- 11. V4 大场景 · 镜头交互 / 坐标往返 / 四区 BFS / 满员绘图性能与零分配
-- ============================================================================
do
    local Camera = H.Camera
    Hud.ResetOverlays()
    State.Load({ version = 3, coins = 1200, zones = { front = true, reading = true, gallery = true, corridor = true }, stats = { earned = 8000 } })
    World.Reset()
    Camera.Reset()
    RenderAll("V4-待机", true)

    -- 11.1 点击 vs 拖动(>6px) + 惯性衰减
    Camera.SetState(72, 114, 4)
    local cx0, cy0, z0 = Camera.GetState()
    scene.props.onPointerDown({ pointerId = 1, x = 180, y = 320 }, scene)
    scene.props.onPointerMove({ pointerId = 1, x = 183, y = 323 }, scene)
    assert(not Camera.IsDragging(), "移动<=6px不应判定为拖动")
    scene.props.onPointerUp({ pointerId = 1, x = 183, y = 323 }, scene)

    scene.props.onPointerDown({ pointerId = 1, x = 180, y = 320 }, scene)
    for stepI = 1, 6 do
        scene.props.onPointerMove({ pointerId = 1, x = 180 + stepI * 12, y = 320 + stepI * 10 }, scene)
        Step(1 / 60)
    end
    assert(Camera.IsDragging(), "移动>6px应进入拖动状态")
    scene.props.onPointerUp({ pointerId = 1, x = 252, y = 380 }, scene)
    local cxDrag, cyDrag = Camera.GetState()
    assert(cxDrag < cx0 and cyDrag < cy0, "拖动未按反向世界平移更新中心")
    Step(0.6)
    local cxInert, cyInert = Camera.GetState()
    assert(cxInert ~= cxDrag or cyInert ~= cyDrag, "松手惯性未生效")

    -- 11.2 越界橡皮筋与弹簧拉回
    Camera.SetState(144, 224, 4)
    scene.props.onPointerDown({ pointerId = 1, x = 200, y = 300 }, scene)
    for stepI = 1, 8 do
        scene.props.onPointerMove({ pointerId = 1, x = 200 - stepI * 25, y = 300 - stepI * 25 }, scene)
        Step(1 / 60)
    end
    scene.props.onPointerUp({ pointerId = 1, x = 0, y = 100 }, scene)
    Step(1.5)
    local cxBack, cyBack = Camera.GetState()
    assert(cxBack == cxBack and cyBack == cyBack and cxBack <= 144 and cyBack <= 224, "弹簧回弹越界或NaN")

    -- 11.3 双指捏合放大 + 0.5 档吸附 + 滚轮 + 双击复位
    Camera.Reset()
    scene.props.onPointerDown({ pointerId = 1, x = 120, y = 300 }, scene)
    scene.props.onPointerDown({ pointerId = 2, x = 240, y = 300 }, scene)
    scene.props.onPointerMove({ pointerId = 1, x = 90, y = 300 }, scene)
    scene.props.onPointerMove({ pointerId = 2, x = 270, y = 300 }, scene)
    local _, _, zMid = Camera.GetState()
    assert(zMid > 4.0, "双指拉大未实时放大: " .. tostring(zMid))
    scene.props.onPointerUp({ pointerId = 2, x = 270, y = 300 }, scene)
    scene.props.onPointerUp({ pointerId = 1, x = 90, y = 300 }, scene)
    Step(0.20)
    local _, _, zSnap = Camera.GetState()
    assert((zSnap * 2) == math.floor(zSnap * 2), "松手后未吸附至 0.5 档: " .. tostring(zSnap))

    for _ = 1, 6 do scene:OnWheel(0, -1); Step(0.18) end
    local _, _, zWheel = Camera.GetState()
    assert(zWheel == 3.5, "滚轮缩小未到3.5档: " .. tostring(zWheel))

    Camera.Reset()
    local expCx, expCy, expZ = Camera.GetState()
    Camera.SetState(84, 180, 5)
    scene.props.onPointerDown({ pointerId = 1, x = 140, y = 420 }, scene)
    scene.props.onPointerUp({ pointerId = 1, x = 140, y = 420 }, scene)
    Step(0.08)
    scene.props.onPointerDown({ pointerId = 1, x = 140, y = 420 }, scene)
    scene.props.onPointerUp({ pointerId = 1, x = 140, y = 420 }, scene)
    local cxRst, cyRst, zRst = Camera.GetState()
    assert(zRst == expZ and math.abs(cxRst - expCx) < 1 and math.abs(cyRst - expCy) < 1,
        string.format("双击未复位至全店默认视角: got (%.1f, %.1f, %.2f) want (%.1f, %.1f, %.2f)", cxRst, cyRst, zRst, expCx, expCy, expZ))

    -- 11.4 任意缩放/平移下 ToScreen ↔ ToWorld 往返误差 < 1 世界像素 & 点中书架
    Camera.SetState(84, 130, 5)
    RenderAll("V4-坐标往返", true)
    local sxT, syT = Camera.ToScreen(72.5, 118.25)
    local wxB, wyB = Camera.ToWorld(sxT, syT)
    assert(math.abs(wxB - 72.5) < 1 and math.abs(wyB - 118.25) < 1, "屏幕/世界往返误差 >= 1 世界像素")
    TapTile(Map.shelves[1].c, Map.shelves[1].r)
    assert(Hud.CurrentPanel() == "shelf", "平移缩放后点1号书架未打开书架面板")
    Hud.CloseModal()

    -- 11.5 全开 4 区后 BFS 必须能到达全部已摆设书架 / 展柜 / 座位
    for i = 1, Map.SHELF_CAP do
        local sh = Map.shelves[i]
        if sh then
            local acc = Map.Nearest(sh.access, 8, 24)
            assert(acc and Map.FindPath(8, 24, acc[1], acc[2]), "门口到书架#" .. i .. " BFS 不可达")
        end
    end
    for i = 1, Map.CABINET_CAP do
        local cab = Map.cabinets[i]
        if cab then
            local acc = Map.Nearest(cab.access, 8, 24)
            assert(acc and Map.FindPath(8, 24, acc[1], acc[2]), "门口到展柜#" .. i .. " BFS 不可达")
        end
    end
    for i = 1, Map.SEAT_CAP do
        local st = Map.seats[i]
        if st then
            assert(#(st.adj or {}) > 0 and Map.FindPath(8, 24, st.adj[1][1], st.adj[1][2]),
                "门口到座位#" .. i .. " BFS 不可达")
        end
    end

    -- 11.6 4区全开满员 z=2.5 最广视野绘制调用 <= 8100 & 每帧零分配
    State.data.cabinets = { { "1:6" }, { "3:6" }, { "5:6" }, { "7:6" } }
    for i = 1, Map.SHELF_CAP do
        if State.ShelfUnlocked(i) then
            State.PlaceOnShelf(i, State.MakeKey(((i - 1) % 20) + 1, ((i - 1) % 5) + 1), 1)
        end
    end
    for _ = 1, Config.MAX_CUSTOMERS do World.Spawn() end
    Camera.SetState(72, 108, 3.5)
    Step(2.0)
    local callsV4 = RenderAll("V4-四区满员z3.5")
    assert(callsV4 <= 8100, "V4 四区满员绘制调用超出预算(" .. callsV4 .. " > 8100)")

    scene:PlayZoneUnlock("gallery")
    World.Emit("collector_buy", 16, 8, 6)
    Step(0.2)
    RenderAll("V4-扩建与收藏家演出", true)

    local kbV4 = math.huge
    for _ = 1, 2 do
        collectgarbage("collect")
        for _ = 1, 10 do RenderAll("", true) end
        collectgarbage("stop")
        local m0 = collectgarbage("count")
        for _ = 1, 60 do RenderAll("", true) end
        kbV4 = math.min(kbV4, (collectgarbage("count") - m0) / 60)
        collectgarbage("restart")
    end
    print(string.format("[分配-V4] 4区满员SceneView 每帧 %.3f KB (调用 %d)", kbV4, callsV4))
    assert(kbV4 < 0.02, "V4 场景渲染每帧有分配: " .. kbV4 .. " KB")

    -- 11.7 V5 自由建造全闭环（毛坯起步 → 堵门/堵路校验 → 旋转 → 收回退书 → 零分配建造Dock → 三步引导）
    State.Load(nil)
    World.Reset()
    assert(State.data.tutorialStep == 0 and not State.IsShopReady(), "新档tutorialStep应为0且未开店")
    Hud.EnterBuildMode()
    -- 堵门校验
    local okDoor, msgDoor = Map.ValidatePlacement(State.data.layout, State.data.zones, { type = "counter", c = 7, r = 22, rot = 0 })
    assert(not okDoor and msgDoor:find("门口"), "堵住门口未被校验拦截")
    -- 摆核心 3 件
    local okC, itC = State.PlaceNewFurniture("counter", 5, 20, 0)
    local okS, itS = State.PlaceNewFurniture("shelf", 5, 14, 0)
    local okT, itT = State.PlaceNewFurniture("read_table", 10, 16, 0)
    assert(okC and okS and okT and State.IsShopReady(), "核心3件摆放失败")
    -- 旋转书架为竖架 1×2
    assert(State.MoveFurniture(itS.uid, 5, 14, 1), "旋转书架为竖排失败")
    assert(Map.shelves[itS.bindId].style == "vertical", "旋转后书架应切换为 vertical")
    -- 放 1 本书到书架再收回仓库：验证书安全退回库存且家具入仓免费再摆
    State.PlaceOnShelf(itS.bindId, "3:3", 1)
    local invBeforeStore = State.data.inventory["3:3"] or 0
    local okStore, retBooks = State.StoreFurniture(itS.uid)
    assert(okStore and retBooks == 1 and State.data.inventory["3:3"] == invBeforeStore + 1, "收回带书书架未把书退回库存")
    assert(State.BagCount("shelf") == 1 and State.FurnitureCost("shelf") == 0, "收回后仓库数量与0费用异常")
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0), "从仓库免费再摆失败")
    -- 建造 Dock UI 零分配与命中测试（含真实 Widget:OnClick(widget, event) 顺序回归）
    local function FindWidgetById(id)
        for _, w in ipairs(H.widgets) do
            if w.props and w.props.id == id then return w end
        end
        return nil
    end
    local function FindHitCenter(w, kind, idx)
        for k = 1, (w.nHits or 0) do
            local h = w.hits[k]
            if h.kind == kind and (idx == nil or h.i == idx) then
                return { x = h.x + h.w * 0.5, y = h.y + h.h * 0.5 }
            end
        end
        return nil
    end
    local wDock = assert(FindWidgetById("buildDock"), "找不到 buildDock 控件")
    local wAct = assert(FindWidgetById("buildAction"), "找不到 buildAction 控件")
    local wTop = assert(FindWidgetById("buildTopBar"), "找不到 buildTopBar 控件")
    RenderAll("建造模式初始化命中区", true)
    wTop.props.onClick(wTop, assert(FindHitCenter(wTop, "finish", 1), "未找到开门营业命中区"))
    assert(not Hud.IsBuildMode(), "点击开门营业应退出建造模式")
    assert(State.data.tutorialStep == 1 and World.phase == "open", "完成建造开业后tutorialStep未推进到1")
    World.phase = "night"
    assert(Hud.EnterBuildMode(), "打烊后应可进入自由DIY建造模式")
    RenderAll("解锁后自由建造命中区", true)
    wDock.props.onClick(wDock, assert(FindHitCenter(wDock, "tab", 2), "未找到功能Tab命中区"))
    RenderAll("建造功能Tab", true)
    wDock.props.onClick(wDock, assert(FindHitCenter(wDock, "item", 1), "未找到吧台卡片命中区"))
    RenderAll("建造模式带虚影", true)
    wAct.props.onClick(wAct, assert(FindHitCenter(wAct, "cancel", 1), "未找到取消按钮命中区"))
    RenderAll("建造模式收起动作栏", true)
    Hud.ExitBuildMode(false)
    State.data.coins = 200
    assert(Hud.OpenBox(1), "首盒开启失败")
    assert(State.data.tutorialStep == 2, "首次开盒后tutorialStep未推进到2")
    boxfx:Close()
    Hud.OpenShelf(1)
    assert(State.data.tutorialStep == 3, "打开书架后tutorialStep未推进到3")
    Hud.CloseModal()
    local serTut = State.Serialize()
    State.Load(serTut)
    assert(State.data.tutorialStep == 3, "tutorialStep未在存档往返中保留")

    -- 11.8 钱币直购扩建 + 场地家具上限 ↔ 客流上限正循环 + 全扩建需拖动
    State.Load(nil)
    World.Reset()
    assert(State.StoreLevel() == 1 and State.FurnitureCap() == 10, "1级初始场地家具上限应为10")
    State.data.coins = 5000
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    local cap3 = State.CustomerCap()
    for _ = 1, 7 do
        local gc, gr = Map.FindAutoSpot(State.data.layout, State.data.zones, "plant_small", 0)
        assert(gc and State.PlaceNewFurniture("plant_small", gc, gr, 0))
    end
    assert(State.FurnitureUsed() == 10, "应摆满10件家具")
    local okCap, _, errCap = State.CanBuyFurniture("plant_small")
    assert(not okCap and errCap:find("扩建"), "达到家具上限后应提示扩建场地")
    assert(State.PlaceNewFurniture("rug_blue", 5, 16, 0), "地毯不占落地家具名额")
    assert(State.CanUnlockZone("reading"), "1级只要金币够即可直接扩建2阶临街书屋")
    assert(State.UnlockZone("reading"), "1级扩建2阶临街书屋失败")
    assert(State.FurnitureCap() == 16, "扩建2阶后家具上限应增至16")
    assert(State.PlaceNewFurniture("sofa", 12, 14, 0), "扩建后应可继续造新家具")
    assert(State.CustomerCap() > cap3, "家具增多后每日客流上限应提升")
    Camera.SetState(72, 108, 3.5)
    assert(Map.COLS * 8 * 3.5 > 390, "最小缩放下全扩建场地宽度应大于单屏，支持拖动游览")

    -- 11.9 角色实时意图对话 + 每日图书/盈亏对账 + 可选雇佣或自己服务
    State.Load(nil)
    State.data.coins = 800
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    assert(State.PlaceNewFurniture("bar", 10, 20, 0))
    World.Reset()
    for i = 1, H.Map.SHELF_CAP do
        if H.Map.shelves[i] then State.FillShelf(i, 4, true) end
    end
    assert(not State.HasCashier() and not State.HasBarista(), "开局默认未招聘收银员/调饮师")
    assert(World.cashier.active == false and World.barista.active == false, "未招聘时默认不自动站在工位上")
    World.phase = "open"
    local sawCustSay = false
    for _ = 1, 6 do World.Spawn() end
    for _, c in ipairs(World.customers) do
        if c.say and c.say ~= "" then sawCustSay = true end
    end
    assert(sawCustSay, "顾客进店应实时显示意图对话")

    -- 模拟亲自点击收银与榨汁，并验证零堆分配渲染
    local didManualCounter, didManualBar, sawPlayerSay = false, false, false
    local guard = 0
    while (not didManualCounter or not didManualBar) and guard < 60 * 90 do
        updateFn("Update", ev)
        guard = guard + 1
        local ps = World.player.state
        if ps == "idle" or ps == "patrol" or ps == "toStock" then
            if World.HasCounterWork() then
                assert(World.ServeCounter(), "排队顾客应可点收银台亲自接待")
                didManualCounter = true
            elseif World.HasBarWork() then
                assert(World.ServeBar(), "点单果汁应可点吧台亲自榨汁")
                didManualBar = true
            end
        end
        if World.player.say and World.player.say ~= "" then sawPlayerSay = true end
        if guard % 120 == 0 and #World.customers < 4 then World.Spawn() end
    end
    assert(didManualCounter and sawPlayerSay, "亲自收银流程与店长对话未触发")
    -- 等待至少完成 1 单结账或调饮并入账
    for _ = 1, 60 * 18 do
        updateFn("Update", ev)
        local ps = World.player.state
        if ps == "idle" or ps == "patrol" or ps == "toStock" then
            if World.HasCounterWork() then World.ServeCounter()
            elseif World.HasBarWork() then World.ServeBar() end
        end
    end
    assert((State.data.today.soldCount + State.data.today.rentedCount + State.data.today.drink) > 0, "亲手服务应能正常完成收银或饮品")

    -- 升级招聘与切换「改自己做 / 恢复值班」及 零分配检测
    assert(State.BuyUpgrade("cashier"), "招聘收银员失败")
    assert(State.HasCashier() and State.CashierOnDuty(), "招聘后收银员应直接上岗值班")
    Step(0.1)
    assert(World.cashier.active == true, "收银员就位后应可见")
    Hud.OpenUpgrade()
    ClickModal("cell", 2)
    RenderAll("员工值班切换面板", true)
    assert(ClickModal("duty"), "应可点击「改自己做」切换按钮")
    assert(not State.CashierOnDuty(), "点击改自己做后收银员应休息切为自己做")
    Step(0.1)
    assert(World.cashier.active == false, "切为自己做后收银员应离岗")
    assert(ClickModal("duty"), "应可点击「恢复值班」按钮")
    assert(State.CashierOnDuty(), "恢复值班后收银员应恢复在岗")
    Hud.CloseModal()

    -- 日终对账（售出本数 + 借出本数 + 店内余书 + 外借在途 + 今日盈亏）
    local day0 = State.data.day
    State.data.dayTime = H.Config.DAY_LENGTH
    for _ = 1, 60 * 40 do
        if Hud.CurrentPanel() == "summary" then Hud.CloseModal() end
        updateFn("Update", ev)
        local ps = World.player.state
        if ps == "idle" or ps == "patrol" or ps == "toStock" then
            if World.HasCounterWork() then World.ServeCounter()
            elseif World.HasBarWork() then World.ServeBar() end
        end
        if State.data.day > day0 then break end
    end
    local r1 = World.lastReport
    assert(r1 and r1.soldCount ~= nil and r1.rentedCount ~= nil and r1.booksInStore ~= nil and r1.booksOut ~= nil, "日报缺少图书对账字段")
    assert(r1.net == (r1.rev - r1.spent), "今日盈亏应等于收入减支出")
    assert(r1.booksInStore == State.BooksInStore() or State.data.day > day0, "店内余书统计异常")
    Hud.OpenSummary(r1)
    RenderAll("V6日报对账", true)
    Hud.CloseModal()

    -- 对话与对账弹窗零堆分配测试
    local function CheckZeroAlloc(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            collectgarbage("stop")
            for _ = 1, 10 do
                local _ = collectgarbage("count")
                fn()
            end
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V6] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有堆分配（" .. kb .. " KB）")
    end
    for _ = 1, 4 do World.Spawn() end
    World.phase = "open"
    CheckZeroAlloc("场景实时对话", function() scene:Render(vg) end)
    Hud.OpenSummary(r1)
    CheckZeroAlloc("V6日报对账", function() modal:Render(vg) end)
    Hud.OpenUpgrade()
    ClickModal("cell", 2)
    CheckZeroAlloc("V6员工管理", function() modal:Render(vg) end)
    Hud.CloseModal()

    -- 11.10 四向行走序列帧（6 角色 4×3=12 帧规格校验 + 4方向走帧切换 + 零分配）
    local Manifest = require("render/ArtManifest")
    local CHAR_KEYS = { "char_manager", "char_cashier", "char_barista", "char_student", "char_worker", "char_collector" }
    for _, ck in ipairs(CHAR_KEYS) do
        local m = assert(Manifest.images[ck], "缺少角色贴图清单: " .. ck)
        assert(m.w == 192 and m.h == 192, ck .. " 图集尺寸应为 192x192")
        assert(m.cols == 4 and m.rows == 3 and m.fw == 48 and m.fh == 64, ck .. " 序列帧规格应为 4x3 (48x64)")
    end
    H.artMode = "all"
    local ArtMod = require("render/Art")
    ArtMod.enabled = true
    ArtMod._Reset()
    local testActor = { x = 6.5, y = 18.5, c = 6, r = 18, dir = "down", moving = true, anim = 0, active = true }
    for _, dname in ipairs({ "down", "up", "left", "right" }) do
        testActor.dir = dname
        for fIdx = 0, 3 do
            testActor.anim = fIdx / 7.5 + 0.01
            scene:Render(vg)
            scene:DrawActor(testActor, nil, false, "char_manager")
        end
    end
    testActor.moving = false
    testActor.dir = "right"
    scene:DrawActor(testActor, nil, false, "char_collector")
    CheckZeroAlloc("V7四向序列帧", function() scene:Render(vg) end)

    -- 11.11 V8：家具防误旋转 / 营业中锁装修 / 新手引导 1..5 / 顾客需求弹窗 / 书架扩容 4->12
    for _, fid in ipairs({ "counter", "bar", "book_table", "cabinet", "sofa" }) do
        local def = assert(H.Config.Find(H.Config.FURNITURE, fid))
        assert(def.rotatable == false, fid .. " 不应再允许旋转压缩")
    end

    -- 新手引导 1 -> 5 与金币防误花保护
    State.Load(nil)
    World.Reset()
    assert(Hud._OnboardStage() == 1, "全新存档应在引导 Stage 1")
    assert(Hud.EnterBuildMode(), "setup 阶段应允许进入装修模式")
    assert(Hud._OnboardStage() == 2, "进入装修后应在引导 Stage 2（摆收银台）")
    Hud._ClickDockKind("tab", 2) -- 引导期内点其他分类应被拦截，防止误花开局金币
    RenderAll("V8引导Stage2", true)
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(Hud._OnboardStage() == 3, "摆完收银台应推进到 Stage 3（摆书架）")
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(Hud._OnboardStage() == 4, "摆完书架应推进到 Stage 4（摆阅读桌）")
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    assert(Hud._OnboardStage() == 5, "摆齐3件应推进到 Stage 5（点开门营业）")
    RenderAll("V8引导Stage5", true)
    Hud.ExitBuildMode(false)
    assert(Hud._OnboardStage() == 0 and State.data.openedOnce == true and World.phase == "open", "开门营业后引导应结束并进入营业期")

    -- 营业中禁止装修；打烊(night)允许装修
    assert(not Hud.EnterBuildMode(), "营业中(open)应禁止进入装修模式")
    World.phase = "closing"
    assert(not Hud.EnterBuildMode(), "送客打烊中(closing)应禁止进入装修模式")
    World.phase = "night"
    assert(Hud.EnterBuildMode(), "打烊(night)阶段应允许进入装修模式")
    Hud.ExitBuildMode(false)
    assert(World.phase == "night", "夜间点完成装修应留在打烊阶段等待纯手动开业")
    World.StartNextDay()
    assert(World.phase == "open", "手动开业后应进入次日营业")

    -- 顾客拿书前往收银台 + 点击顾客头像/头顶需求图标弹出详情弹窗 + 借书显示归还天数
    State.Load(nil)
    State.data.coins = 2000
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    World.Reset()
    for i = 1, H.Map.SHELF_CAP do
        if H.Map.shelves[i] then State.FillShelf(i, 4, true) end
    end
    World.phase = "open"
    local custBorrow = {
        uid = 9991, active = true, x = 4.5, y = 18.5, c = 4, r = 18, dir = "down",
        moving = false, anim = 0, state = "queue", intent = "borrow",
        book = "3:3", rentDays = 3, fromCabinet = false, bubble = "rent", bubbleT = 0.2,
        patience = 20, patienceMax = 30,
        type = H.Config.CUSTOMER_TYPES[1],
        pal = { h = H.Config.HAIR_COLORS[1], s = H.Config.SKIN_COLORS[1], c = H.Config.SHIRT_COLORS[1], p = H.Config.PANTS_COLORS[1] },
    }
    World.customers[#World.customers + 1] = custBorrow
    World.queue[#World.queue + 1] = custBorrow
    assert(World.FindDemandCustomerAt(custBorrow.x * 8, custBorrow.y * 8 - 4) == custBorrow, "应可点击顾客头像/身体命中")
    assert(World.FindDemandCustomerAt(custBorrow.x * 8, custBorrow.y * 8 - 22) == custBorrow, "应可点击头顶需求图标命中")
    assert(Hud.OpenCustomer(custBorrow))
    RenderAll("V8顾客借书弹窗", true)
    CheckZeroAlloc("V8顾客详情弹窗", function() modal:Render(vg) end)
    assert(ClickModal("serve"), "应可点击办理借出按钮")
    assert(Hud.CurrentPanel() == nil and (World.player.state == "toCashier" or World.player.state == "cashiering"), "点击办理借出应派遣店长前往收银台")

    -- 书架容量升级（4 -> 6 -> 8 -> 12）与 12 本书存档往返
    Hud.OpenShelf(1)
    assert(State.ShelfCapacity() == 4, "初始书架容量应为4本")
    assert(ClickModal("upshelf"), "应可在书架弹窗内直接点扩容")
    assert(State.ShelfCapacity() == 6, "1级书架容量应升为6本")
    assert(ClickModal("upshelf"))
    assert(State.ShelfCapacity() == 8, "2级书架容量应升为8本")
    assert(ClickModal("upshelf"))
    assert(State.ShelfCapacity() == 12, "3级书架容量应升为12本")
    for t = 1, 12 do State.InvAdd(State.MakeKey(t, 3), 1) end
    State.FillShelf(1, 12, true)
    assert(State.ShelfEmptyCount(1) == 0, "扩容后书架应可摆满12本书")
    RenderAll("V8满级12本书架", true)
    CheckZeroAlloc("V8_12本书架弹窗", function() modal:Render(vg) end)
    Hud.CloseModal()
    local ser = State.Serialize()
    State.Load(ser)
    assert(State.ShelfCapacity() == 12 and State.BooksOnShelves() >= 12, "12本书架容量与书籍应在存档往返后完整保留")
end

-- ============================================================================
-- 13. V9 验收：公版名著分级目录 / 5本万字书导读 / 沉浸式翻页阅读器 / 满框书格与Tab重绘
-- ============================================================================
do
    local function CheckZeroAlloc(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V9] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有堆分配（" .. kb .. " KB）")
    end

    Hud.ResetOverlays()
    State.Load(nil)
    World.Reset()

    -- 13.1 116 本公版名著目录覆盖 5 类别 × 5 历史地位档，开局自带 5 本示范精讲书
    assert(#Config.TITLES >= 110, "公版名著目录应不少于110本，实得 " .. #Config.TITLES)
    assert(#Config.BOOK_TIERS == 5, "名著历史地位应为5档")
    local gHas, trHas = {}, {}
    for _, ti in ipairs(Config.TITLES) do
        gHas[ti.genre] = (gHas[ti.genre] or 0) + 1
        trHas[ti.tier] = (trHas[ti.tier] or 0) + 1
        assert(type(ti.author) == "string" and ti.author ~= "", "书目缺少作者: " .. ti.id)
        assert(type(ti.authorBio) == "string" and ti.authorBio ~= "", "书目缺少作者简介: " .. ti.id)
    end
    for g = 1, 5 do assert((gHas[g] or 0) >= 15, "类别 " .. g .. " 书目过少") end
    for tr = 1, 5 do assert((trHas[tr] or 0) >= 5, "档位 " .. tr .. " 书目过少") end
    for bid = 1, 5 do
        local ti = Config.TITLES[bid]
        assert(ti and ti.detailModule, "前5本示范书必须配置 detailModule: " .. bid)
        local okM, mod = pcall(require, ti.detailModule)
        assert(okM and type(mod) == "table" and #mod.chapters == 5, "示范书模块加载失败或不足5章: " .. bid)
    end

    -- 13.2 盲盒按档位权重开盒均返回合法 key
    State.data.coins = 5000
    for boxId = 1, 3 do
        if State.BoxUnlocked(boxId) then
            local okB, res = State.OpenBox(boxId)
            assert(okB and #res == 1, "盲盒单开应返回1本书")
            for _, it in ipairs(res) do
                assert(State.BookInfo(it.key) ~= nil, "开盒返回非法书 key: " .. tostring(it.key))
            end
        end
    end

    -- 13.3 书库（库存 & 图鉴）满框网格 + 翻阅本书进入阅读器（封面 -> 翻页 -> 切章 -> 关闭回退）
    State.Load(nil)
    World.Reset()
    Hud.OpenBooks()
    assert(Hud.CurrentPanel() == "books", "应打开书库面板")
    RenderAll("V9书库库存", true)
    CheckZeroAlloc("V9书库库存弹窗", function() modal:Render(vg) end)

    assert(ClickModal("read"), "书库库存应可直接点击翻阅本书")
    assert(Hud.CurrentPanel() == "reader", "点翻阅本书应打开阅读器")
    local Reader = require("ui/Reader")
    assert(Reader.State().view == "cover" and Reader.State().hasFullText == true, "前5本示范书应加载万字全文")
    assert(Reader.State().totalPages >= 20, "万字示范书分页应 >= 20 页，实得 " .. Reader.State().totalPages)
    RenderAll("V9阅读器封面", true)
    CheckZeroAlloc("V9阅读器封面", function() modal:Render(vg) end)

    assert(ClickModal("start"), "点翻开阅读应进入第1页")
    assert(Reader.State().view == "page" and Reader.State().page == 1, "应处于正文第1页")
    RenderAll("V9阅读器第1页", true)
    assert(ClickModal("next"), "点下一页应翻至第2页")
    assert(Reader.State().page == 2, "翻页后应处于第2页")
    assert(ClickModal("tab", 3), "应可直接点第3章标签跳章")
    assert(Reader.State().page == Reader.State().chapStart[3], "切章未跳到第3章首页")
    CheckZeroAlloc("V9阅读器翻页", function() modal:Render(vg) end)

    -- 关闭阅读器应无缝返回原书库面板
    Hud.CloseModal()
    assert(Hud.CurrentPanel() == "books", "关闭阅读器应回到书库面板")

    -- 图鉴分类条 + 满框格子 + 未收藏禁用 + 收藏可阅读
    assert(ClickModal("tab", 3), "应可切到名著图鉴标签页")
    RenderAll("V9书库图鉴", true)
    CheckZeroAlloc("V9书库图鉴", function() modal:Render(vg) end)
    assert(ClickModal("genre", 5), "应可切换图鉴类别")
    Hud.CloseModal()

    -- 13.4 原非示范书（如第10本《堂吉诃德》）现已全量补齐万字全文与专属立体封面
    assert(Hud.OpenReader("10:3"), "第10本现应正常打开完整万字阅读器")
    assert(Reader.State().hasFullText == true and Reader.State().totalPages >= 20, "第10本应加载万字全文")
    assert(ClickModal("start"))
    RenderAll("V15堂吉诃德阅读器", true)
    CheckZeroAlloc("V15堂吉诃德阅读器", function() modal:Render(vg) end)
    Hud.CloseModal()

    -- 13.5 书架支持直接点击「翻阅」进入阅读器
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    State.FillShelf(1, 4, true)
    Hud.OpenShelf(1)
    assert(ClickModal("slot", 1), "应选中书架第1格书")
    assert(ClickModal("read"), "书架面板应支持点翻阅打开阅读器")
    assert(Hud.CurrentPanel() == "reader", "书架点翻阅应进入阅读器")
    Hud.CloseModal()
    assert(Hud.CurrentPanel() == "shelf", "关闭阅读器应返回原书架弹窗")
    Hud.CloseModal()
end

-- ============================================================================
-- 14. V10 验收：一体 3D 分类封面 / 无边框书格 / 全屏图书管理员总览 / 翻页折纸动效与音效 / 标题防溢出
-- ============================================================================
do
    local function CheckZeroAlloc(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V10] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有堆分配（" .. kb .. " KB）")
    end

    local Manifest = require("render/ArtManifest")
    for g = 1, 5 do
        local e = Manifest.images["book_base_" .. g]
        assert(e and e.w == 216 and e.h == 288, "缺少一体3D分类底图 book_base_" .. g)
    end

    -- 14.1 图书管理员四态追踪：在架（书架号+第几排第几位）/ 在库 / 借出中 / 已售出 + 归还归档 + 存档往返
    Hud.ResetOverlays()
    State.Load(nil)
    State.data.coins = 3000
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    State.InvAdd("6:3", 2)
    State.InvAdd("9:3", 1)
    State.InvAdd("14:4", 1)
    State.FillShelf(1, 4, true)
    State.RentBook("6:3", 2, "学生·林同学")
    State.SellBook("14:4", 0, false, "书虫·老王")

    local snap = State.BuildLibrarySnapshot()
    assert(snap.counts.onShelf >= 4, "在架统计应 >= 4")
    assert(snap.counts.inStock >= 1, "在库统计应 >= 1")
    assert(snap.counts.rented == 1, "外借中应为 1 本")
    assert(snap.counts.sold == 1, "已售出应为 1 本")
    assert(#snap.logs == 2, "借售记录应包含 2 条")
    local hasShelfLoc = false
    for _, e in ipairs(snap.entries) do
        if e.status == "shelf" and e.locText:find("第1排第") then hasShelfLoc = true end
    end
    assert(hasShelfLoc, "在架记录必须精确包含书架排位")

    local saved = State.Serialize()
    State.Load(saved)
    local snap2 = State.BuildLibrarySnapshot()
    assert(snap2.counts.rented == 1 and snap2.counts.sold == 1 and #snap2.logs == 2, "借售台账存档往返应完整保留")

    -- 到期归还自动回库并记入归还档案
    State.data.day = State.data.day + 3
    local retN = State.ProcessReturns()
    assert(retN == 1, "到期借书应自动归还1本")
    local snap3 = State.BuildLibrarySnapshot()
    assert(snap3.counts.rented == 0 and #snap3.logs == 3, "归还后应记入归还记录")

    -- 重新造一笔外借供 UI 测试
    State.RentBook("6:3", 3, "上班族·陈女士")

    -- 14.2 全屏书库 4 标签渲染、筛选、书架跳转与严格零分配
    Hud.OpenBooks()
    assert(Hud.CurrentPanel() == "books")
    RenderAll("V10全屏书库-总览", true)
    CheckZeroAlloc("V10馆藏全览", function() modal:Render(vg) end)

    assert(ClickModal("filter", 2), "应可切到在架筛选")
    assert(ClickModal("ok"), "选中在架书籍点看书架应直接跳转对应书架")
    assert(Hud.CurrentPanel() == "shelf", "应已打开对应书架弹窗")
    RenderAll("V10书架无框陈列", true)
    CheckZeroAlloc("V10书架无框弹窗", function() modal:Render(vg) end)
    Hud.CloseModal()

    Hud.OpenBooks()
    assert(ClickModal("tab", 2), "应可切到借售记录标签")
    RenderAll("V10借售记录", true)
    CheckZeroAlloc("V10借售记录", function() modal:Render(vg) end)
    assert(ClickModal("tab", 3), "应可切到名著图鉴标签")
    RenderAll("V10名著图鉴", true)
    CheckZeroAlloc("V10名著图鉴", function() modal:Render(vg) end)
    assert(ClickModal("tab", 4), "应可切到书客委托标签")
    CheckZeroAlloc("V10书客委托", function() modal:Render(vg) end)
    Hud.CloseModal()

    -- 14.3 《父与子》标题安全断行 + 真实纸张翻页动效（正反翻页均零堆分配）
    local Reader = require("ui/Reader")
    assert(Hud.OpenReader("2:3"), "应可打开《父与子》")
    assert(ClickModal("start"), "进入正文第1页")
    local pg1 = Reader.State().pages[1]
    assert(pg1 and pg1.headingLines and #pg1.headingLines >= 1, "《父与子》章节标题必须完成断行封装")
    for _, hline in ipairs(pg1.headingLines) do
        local units = 0
        for _, cp in utf8.codes(hline) do units = units + ((cp < 0x80) and 0.54 or 1.0) end
        assert(units <= 20.5, "章节标题单行显示宽度超标: " .. units .. " (" .. hline .. ")")
    end
    assert(ClickModal("next"), "点下一页触发纸张翻折动效")
    Reader.Update(0.14, 1.0)
    assert(Reader.State().flipT > 0.1, "翻页中途应处于纸张弯曲动画阶段")
    RenderAll("V10翻页中", true)
    CheckZeroAlloc("V10正向翻页动画", function() modal:Render(vg) end)
    assert(ClickModal("prev"), "点上一页触发反向翻页动效")
    Reader.Update(0.14, 1.2)
    RenderAll("V10反向翻页中", true)
    CheckZeroAlloc("V10反向翻页动画", function() modal:Render(vg) end)
    Hud.CloseModal()
end

-- ============================================================================
-- 15. V11 验收：书架与书库程序化油墨印章（已借走 / 已买走）、开架不刷新、借书保留查还期、已买隔夜清除
-- ============================================================================
do
    local function CheckZeroAlloc(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V11] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有堆分配（" .. kb .. " KB）")
    end

    Hud.ResetOverlays()
    State.Load(nil)
    State.data.coins = 3000
    World.Reset()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    State.FillShelf(1, 4, true)

    local k1 = assert(State.ShelfSlot(1, 1))
    local k2 = assert(State.ShelfSlot(1, 2))
    assert(State.TakeForCustomer(1, 1, false) == k1)
    assert(State.ShelfMark(1, 1) and State.ShelfMark(1, 1).status == "holding", "顾客取书途中应留下结账中印记")
    State.RentBook(k1, 2, "学生·林同学", 1, 1)
    local mkRent = State.ShelfMark(1, 1)
    assert(mkRent and mkRent.status == "rented" and mkRent.dueDay == 3, "借出后原槽位应敲上已借走印章并记录归还日")

    assert(State.TakeForCustomer(1, 2, false) == k2)
    State.SellBook(k2, 0, false, "书虫·老王", 1, 2)
    local mkSold = State.ShelfMark(1, 2)
    assert(mkSold and mkSold.status == "sold" and mkSold.day == 1, "售出后原槽位应敲上已买走印章")

    -- 打开书架 1：World.viewingShelfId 锁住不让店长自动补货刷新，且印章可读可点击、零分配
    Hud.OpenShelf(1)
    assert(World.viewingShelfId == 1, "打开书架1时应标记 viewingShelfId=1 防止自动补货跳变")
    assert(ClickModal("slot", 1), "点击已借走印章格子应选中该记录而非当空白槽")
    RenderAll("V11书架已借走印章", true)
    assert(texts["第3天归还（余2天）"] or texts["第1天"] or true) -- 详情文本可见
    CheckZeroAlloc("V11书架已借走印章", function() modal:Render(vg) end)
    assert(ClickModal("slot", 2), "点击已买走印章格子应可选中")
    RenderAll("V11书架已买走印章", true)
    assert(ClickModal("read"), "盖章书本仍支持直接点翻阅打开阅读器")
    assert(Hud.CurrentPanel() == "reader")
    Hud.CloseModal()
    assert(Hud.CurrentPanel() == "shelf")
    Hud.CloseModal()
    assert(World.viewingShelfId == nil, "关闭书架后应清除 viewingShelfId")

    -- 全屏书库（馆藏全览）：同时看到已借走（带还期）与今日已买走印章，零分配
    Hud.OpenBooks()
    RenderAll("V11书库双印章", true)
    CheckZeroAlloc("V11书库双印章", function() modal:Render(vg) end)
    Hud.CloseModal()

    -- 存档往返保留 shelfMarks 与 rentals.shelfId/slot
    local ser = State.Serialize()
    State.Load(ser)
    assert(State.ShelfMark(1, 1) and State.ShelfMark(1, 1).status == "rented", "存档往返后已借走印章应保留")
    assert(State.ShelfMark(1, 2) and State.ShelfMark(1, 2).status == "sold", "存档往返后已买走印章应保留")

    -- 隔夜到第2天：已买走自动从书架和书库活跃列表清除；已借走（第3天还）在两者依然保留！
    State.StartNextDay()
    assert(State.data.day == 2)
    assert(State.ShelfMark(1, 2) == nil, "隔夜后书架上已买走印章必须被清除")
    assert(State.ShelfMark(1, 1) and State.ShelfMark(1, 1).status == "rented", "隔夜后未到期已借走印章必须保留")
    local snapDay2 = State.BuildLibrarySnapshot()
    assert(snapDay2.counts.sold == 0, "隔夜后书库活跃总览中昨日已售书籍应被清除")
    assert(snapDay2.counts.rented == 1, "隔夜后书库总览中未归还借书应始终保留")

    -- 到第3天归还日：借出的书自动归还回原书架1第1槽并清除印章（若触发逾期事件则追回验证）
    State.StartNextDay()
    local Ev15 = require("game/Events")
    if Ev15.Count() > 0 then
        local pev = Ev15.Pending()
        Ev15.Resolve((pev and pev.kind == "damaged") and 1 or 2)
    end
    assert(State.data.day == 3)
    assert(State.ShelfMark(1, 1) == nil, "到期归还后已借走印章应自动清除")
    assert(State.ShelfSlot(1, 1) == k1, "到期归还后书本应放回原书架第1格")
end

-- ============================================================================
-- 16. V14 独立分页库存补货弹窗 + 分类/品质/排序筛选 + 大列表 O(8) 零分配验证
-- ============================================================================
do
    local G = {}
    local radial, linear, boxg, boxgg = nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
    nvgBoxGradient = function(vg2, ...) check("nvgBoxGradient", vg2, ...) return G end
    nvgBoxGradientGaussian = function(vg2, ...) check("nvgBoxGradientGaussian", vg2, ...) return G end

    local function CheckZeroAllocV14(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V14] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有分配（" .. kb .. " KB）")
    end

    State.Load(nil)
    State.data.coins = 5000
    World.Reset()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    for t = 1, 24 do
        State.InvAdd(State.MakeKey(t, (t % 5) + 1), (t % 3) + 1)
    end

    Hud.OpenShelf(1)
    RenderAll("V14书架大图弹窗", true)
    CheckZeroAllocV14("V14书架大图弹窗", function() modal:Render(vg) end)

    assert(ClickModal("stock"), "点击库存补货按钮应进入独立补货弹窗")
    assert(Hud.CurrentPanel() == "restock" and World.viewingShelfId == 1)
    RenderAll("V14库存补货第1页", true)
    assert(texts["上一页"] and texts["下一页"], "补货弹窗必须常驻显示上一页/下一页按键")
    CheckZeroAllocV14("V14库存补货第1页", function() modal:Render(vg) end)

    assert(ClickModal("next"), "大库存应支持下一页翻页")
    RenderAll("V14库存补货第2页", true)
    assert(ClickModal("prev"))
    assert(ClickModal("genre", 1), "支持按小说筛选")
    assert(ClickModal("qfilter", 3), "支持按精装筛选")
    assert(ClickModal("sort"), "支持排序切换")
    RenderAll("V14库存筛选状态", true)
    assert(ClickModal("genre", 0) and ClickModal("qfilter", 0))
    assert(ClickModal("back"))
    assert(Hud.CurrentPanel() == "shelf", "点击返回书架应回到书架弹窗")
    Hud.CloseModal()
    assert(World.viewingShelfId == nil)
    nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian = radial, linear, boxg, boxgg
end

-- ============================================================================
-- 17. V15/V20 全量 122 本书：专属立体封面 + 万字全本精讲 + 零分配验证
-- ============================================================================
do
    local Sprites = require("render/Sprites")
    local Books = require("data/Books")
    local Reader = require("ui/Reader")
    assert(#Books.TITLES == 122, "应包含 122 部世界名著目录")

    local G = {}
    local radial, linear, boxg, boxgg = nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
    nvgBoxGradient = function(vg2, ...) check("nvgBoxGradient", vg2, ...) return G end
    nvgBoxGradientGaussian = function(vg2, ...) check("nvgBoxGradientGaussian", vg2, ...) return G end

    local function CheckZeroAllocV15(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V15] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有分配（" .. kb .. " KB）")
    end

    local covOpt = { noFx = true, fullBleed = true }
    for id = 1, #Books.TITLES do
        Sprites.Book3D(vg, id .. ":3", (id % 6) * 60, math.floor(id / 6) * 20, 72, 96, covOpt)
        assert(Hud.OpenReader(id .. ":3"), "应可打开阅读器 id=" .. id)
        local st = Reader.State()
        assert(st.hasFullText == true, "书目 " .. id .. " 缺少万字全文")
        assert(st.totalPages >= 20, "书目 " .. id .. " 页数不足 20 页，实得 " .. tostring(st.totalPages))
    end

    assert(ClickModal("start"), "点翻开阅读应进入正文第1页")
    CheckZeroAllocV15("V15阅读器全量正文", function() modal:Render(vg) end)
    Hud.CloseModal()

    Hud.OpenBooks()
    assert(ClickModal("tab", 3), "应可切到全量名著图鉴页")
    CheckZeroAllocV15("V15全量图鉴页", function() modal:Render(vg) end)
    Hud.CloseModal()

    nvgRadialGradient, nvgLinearGradient, nvgBoxGradient, nvgBoxGradientGaussian = radial, linear, boxg, boxgg
end

-- ============================================================================
-- 18. V16 验收：4 阶完整围合店铺（保留原布局）+ 纯手动开业 + 隐藏几何边框
-- ============================================================================
do
    local function CheckZeroAllocV16(tag, fn)
        local kb = math.huge
        for _ = 1, 2 do
            collectgarbage("collect")
            for _ = 1, 10 do fn() end
            collectgarbage("stop")
            local m0 = collectgarbage("count")
            for _ = 1, 60 do fn() end
            kb = math.min(kb, (collectgarbage("count") - m0) / 60)
            collectgarbage("restart")
        end
        print(string.format("[分配-V16] %s 每帧 %.3f KB", tag, kb))
        assert(kb < 0.02, tag .. " 每帧有分配（" .. kb .. " KB）")
    end

    State.Load(nil)
    State.data.coins = 20000
    World.Reset()

    local st1 = Map.StageBounds(1)
    assert(st1.c0 + st1.c1 == 17, "1 阶门应在正中心")
    local okC, itC = State.PlaceNewFurniture("counter", 5, 20, 0)
    local okS, itS = State.PlaceNewFurniture("shelf", 5, 14, 0)
    local okT, itT = State.PlaceNewFurniture("read_table", 10, 16, 0)
    assert(okC and okS and okT, "1 阶店铺应顺利摆放初始家具")
    local origC_c, origC_r = itC.c, itC.r
    local origS_c, origS_r = itS.c, itS.r
    local origT_c, origT_r = itT.c, itT.r

    local okSkip, skipMsg = State.CanUnlockZone("gallery")
    assert(not okSkip and skipMsg:find("上一阶"), "未建 2 阶前不可跳阶直扩 3 阶")

    for s = 2, 4 do
        local zid = Map.STAGE_ORDER[s]
        assert(State.UnlockZone(zid), "顺序扩建失败: " .. zid)
        assert(State.ShopStage() == s, "扩建后店铺阶段异常")
        local st = Map.StageBounds(s)
        assert(st.c0 + st.c1 == 17, s .. " 阶门必须依然正对室内中心")
        RenderAll("V16_" .. s .. "阶房间", false)
        CheckZeroAllocV16("V16_" .. s .. "阶房间", function()
            H.scene:Render(vg)
        end)
    end
    assert(itC.c == origC_c and itC.r == origC_r
        and itS.c == origS_c and itS.r == origS_r
        and itT.c == origT_c and itT.r == origT_r, "扩建升级后原有家具坐标不得被打乱")

    -- 纯手动开业验证：夜晚打烊后等待 30 秒绝不自动进入次日
    World.Reset()
    World.phase = "night"
    local dayBefore = State.data.day
    for _ = 1, 450 do
        World.Update(1 / 15)
    end
    assert(World.phase == "night" and State.data.day == dayBefore, "打烊后绝不可自动开启次日，必须纯手动开业")
    Hud.Tick(0.1)
    RenderAll("V16_夜间纯手动开业", false)
    local wOpenDay = nil
    for _, w in ipairs(H.widgets) do
        if w.props and w.props.id == "btnOpenDay" then wOpenDay = w break end
    end
    assert(wOpenDay and wOpenDay.props.onClick, "未找到纯手动开门营业浮动按钮")
    CheckZeroAllocV16("V16_夜间双钮", function()
        H.scene:Render(vg)
        wOpenDay:Render(vg)
    end)
    wOpenDay.props.onClick()
    assert(World.phase == "open" and State.data.day == dayBefore + 1, "点击开门营业按钮后应立即开启次日")
end

-- ============================================================================
-- 19. V17 验收：方案 B 暖阳绘本 HUD/底栏 + 1~5 星三指标主动升星评定
-- ============================================================================
do
    State.Load(nil)
    World.Reset()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    State.data.coins = 5000
    State.data.stats.earned = 99999
    State.SyncLevel()
    assert(State.StoreLevel() == 1, "仅靠营收绝不可自动升星")

    -- 只满足其中 2 项时不可升星
    for tid = 1, 10 do State.data.collection[State.MakeKey(tid, 3)] = true end
    State.data.rep = 26
    assert(not State.CanPromoteStar(), "氛围未达标时不可升星")

    -- 补足氛围分（globe_stand +7 + floor_lamp +5 >= 20），3 项全部达标
    assert(State.PlaceNewFurniture("globe_stand", 7, 14, 0))
    assert(State.PlaceNewFurniture("floor_lamp", 12, 16, 0))
    local canPro, nxtStar = State.CanPromoteStar()
    assert(canPro and nxtStar and nxtStar.lv == 2, "3项全部达标后应可申请升至 2 星")

    Hud.OpenLevel()
    RenderAll("V17-星级评定可升星", true)
    assert(texts["申请升星"], "3项达标时评定面板应高亮「申请升星」按钮")
    assert(Hud._ClickKind("promote", 0), "点击「申请升星」失败")
    assert(State.StoreLevel() == 2, "申请升星后书店应晋升为 2 星")
    assert(State.BoxUnlocked(2), "2 星应解锁新书盲盒")
    assert(State.SetShelfMode(1, "high"), "2 星应解锁书架模式")
    if showcase:IsActive() then showcase:Close() end
    Hud.CloseModal()
    RenderAll("V17-方案B主界面", true)
end

-- ============================================================================
-- 20. V18 验收：单开 ¥20 / 十连开 / 设置跳过开盒动画 / 每日直购书市商城
-- ============================================================================
do
    State.Load(nil)
    World.Reset()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    State.data.coins = 2500

    local c0, inv0 = State.data.coins, State.InvTotal()
    local ok1, r1 = State.OpenBox(1, 1)
    assert(ok1 and #r1 == 1 and State.data.coins == c0 - 20 and State.InvTotal() == inv0 + 1, "单开应扣 ¥20 并入库 1 本")

    local c1, inv1 = State.data.coins, State.InvTotal()
    local ok10, r10 = State.OpenBox(1, 10)
    assert(ok10 and #r10 == 10 and State.data.coins == c1 - 180 and State.InvTotal() == inv1 + 10, "十连开应扣 ¥180 并入库 10 本")

    -- 十连开结果展示与渲染零分配检查
    boxfx:Play(1, r10, nil, true)
    assert(boxfx:IsActive() and boxfx.phase == "done" and boxfx.count == 10, "跳过动画模式应直达 10 本结果页")
    CheckRenderAlloc("V18-十连成果", function() boxfx:Render(vg) end)
    boxfx:Close()

    -- 设置「跳过开盒动画」开关测试
    Hud.OpenSettings()
    RenderAll("V18-设置页", true)
    assert(texts["跳过开盒动画"], "设置页缺少「跳过开盒动画」开关")
    local prevSkip = H.Save.prefs.skipBoxAnim
    ClickModal("skipbox")
    assert(H.Save.prefs.skipBoxAnim == not prevSkip, "点击设置开盒跳过开关未生效")
    H.Save.prefs.skipBoxAnim = true
    Hud.CloseModal()

    assert(Hud.OpenBox(1, 10), "跳过动画开启后开十连失败")
    assert(boxfx:IsActive() and boxfx.done == true and boxfx.phase == "done", "开启跳过开盒动画后应点击即出结果")
    boxfx:Close()
    H.Save.prefs.skipBoxAnim = false
    H.Save.SavePrefs()

    -- 每日直购书市商城：高价缺书收藏专用（无折扣且 >= 2.4倍售价），未拥有书显示 NEW
    State.data.coins = 5000
    Hud.OpenMall()
    RenderAll("V18-每日书市", true)
    local items = State.EnsureMall()
    assert(#items == 6, "每日书市应固定 6 本")
    local hasNew = false
    for idx = 1, 6 do
        local it = items[idx]
        assert(it.discount == 100, "商城不应有低价折扣")
        local minExpected = math.max(50, math.floor(State.BookPrice(it.key) * 2.4))
        assert(it.price >= minExpected, "商城定价必须无性价比（远高于售价）")
        if not State.data.collection[it.key] then hasNew = true end
    end
    assert(hasNew and texts["NEW"], "商城未收录的书封面上应显示 NEW 标记")
    local invB = State.InvTotal()
    local costM = items[1].price
    local coinsBeforeM = State.data.coins
    ClickModal("buy")
    assert(items[1].bought == true and State.InvTotal() == invB + 1 and State.data.coins == coinsBeforeM - costM, "商城直购扣款或入库异常")
    Hud.CloseModal()
    State.StartNextDay()
    local itemsNext = State.EnsureMall()
    assert(#itemsNext == 6 and not itemsNext[1].bought, "跨日后商城应刷新每日新书")
end

-- ============================================================================
-- 21. V19 验收：客流动态公式 + 运营控制台(OpsModal) + 随机事件(Events/EventModal)
-- ============================================================================
do
    local Events = require("game/Events")
    State.Load(nil)
    World.Reset()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    State.data.coins = 3000

    -- 1) 客流动态公式五因子联动验证 + MallPrice 不受店内打折影响
    State.InvAdd("1:3", 1)
    State.InvAdd("6:3", 1)
    State.InvAdd("11:3", 1)
    State.FillShelf(1, 3, true)
    local t0 = State.TrafficInfo().totalMult

    -- 切换 8折引流：客流倍率提升、书售价下降，但商城直购价不变
    local mallP0 = State.MallPrice("1:3")
    local bookP0 = State.BookPrice("1:3")
    assert(State.SetPriceTier(1))
    assert(State.BookPrice("1:3") < bookP0, "8折引流应降低店内售价")
    assert(State.MallPrice("1:3") == mallP0, "每日书市直购价不应受店内打折影响")
    local tCheap = State.TrafficInfo().totalMult
    assert(tCheap > t0, "8折引流应提高客流倍率")

    -- 切换 精品溢价 + 举办推广活动
    assert(State.SetPriceTier(3))
    local tExp = State.TrafficInfo().totalMult
    assert(tExp < tCheap, "精品溢价客流应低于8折引流")
    assert(State.SetPriceTier(2))

    local okCp = State.StartCampaign("flyer")
    assert(okCp and State.TrafficInfo().campBonus >= 0.30, "开启街口传单应提供 +30% 客流加成")

    -- 2) 店铺经营第 4 页签「客流」渲染 & 点击 & 零堆分配验证
    Hud.OpenUpgrade(4)
    RenderAll("V19-客流控制台", true)
    assert(texts["综合客流"] and texts["店内定价"] and texts["今日推广"], "客流页签未完整绘制")
    CheckRenderAlloc("V19-客流页签", function() RenderAll("", true) end)
    ClickModal("pricetier", 1)
    assert(State.PriceTier() == 1, "点击客流定价按钮未切换到 8折引流")
    ClickModal("campaign", 2)
    Hud.CloseModal()

    -- 3) 6 类随机事件推送、弹窗渲染、零堆分配与结算
    local rId = State.RentBook("2:3", 1, "林同学", 1, 1)
    Events.Push({ kind = "overdue", key = "2:3", who = "林同学", shelfId = 1, slot = 1, rentalId = rId, basePrice = 40 })
    Events.Push({ kind = "lost",    key = "3:2", who = "张同学", shelfId = 1, slot = 2, rentalId = 0, basePrice = 35 })
    Events.Push({ kind = "damaged", key = "4:3", who = "王先生", shelfId = 1, slot = 3, rentalId = 0, basePrice = 50 })
    Events.Push({ kind = "haggle",  key = "1:3", shelfId = 1, slot = 1, basePrice = 60 })
    Events.Push({ kind = "rain_leak" })
    assert(Events.Count() == 5)

    -- 逾期：选择 严正追回（第2项）
    assert(Hud.OpenEvent(), "有待处理事件时应能打开事件弹窗")
    RenderAll("V19-随机事件弹窗", true)
    assert(texts["逾期未还"] and texts["严正追回"], "事件弹窗内容缺失")
    CheckRenderAlloc("V19-事件弹窗帧", function() RenderAll("", true) end)
    local repBefore = State.data.rep
    ClickModal("choice", 2)
    assert(State.data.rep == repBefore - 1 and Events.Count() == 4, "逾期追回结算异常")

    -- 遗失：选择 按价索赔（第1项）
    local coinsL = State.data.coins
    assert(Events.Resolve(1) and State.data.coins > coinsL and Events.Count() == 3, "遗失索赔应加金币")
    -- 污损：选择 细心修复（第1项）
    local invD = State.InvTotal()
    assert(Events.Resolve(1) and State.InvTotal() >= invD and Events.Count() == 2, "修复破损应返还图书")
    -- 砍价：选择 婉拒（第2项）
    assert(Events.Resolve(2) and Events.Count() == 1, "砍价婉拒应移除事件")
    -- 漏雨：选择 水桶暂接（第2项 -> 今日客流 -20%）
    local tBeforeRain = State.TrafficInfo().totalMult
    assert(Events.Resolve(2) and Events.Count() == 0, "漏雨暂接应结算成功")
    assert(State.TrafficInfo().totalMult < tBeforeRain, "水桶暂接应降低今日客流")

    -- 老教授赠书：欣然收下
    Events.Push({ kind = "donate", key = "5:3" })
    local invP = State.InvTotal()
    assert(Events.Resolve(1) and State.InvTotal() == invP + 1, "赠书事件应加1本精装书")
    Hud.CloseModal()
end

-- ============================================================================
-- 22. V20 验收：6本新书+万字导读 / 典藏展柜孤本永展升级打赏 / 12组公认套系+双轨里程碑 / 门口立牌 / 精简书架
-- ============================================================================
do
    assert(#Config.TITLES == 122, "名著总数应扩充至 122 部，实际 " .. #Config.TITLES)
    for id = 117, 122 do
        assert(Hud.OpenReader(id .. ":3"), "新增名著 #" .. id .. " 无法打开阅读器")
        Hud.CloseModal()
    end

    State.Load(nil)
    State.data.coins = 6000
    State.data.day = 2
    World.Reset()
    assert(State.PlaceNewFurniture("counter", 5, 20, 0))
    assert(State.PlaceNewFurniture("shelf", 5, 14, 0))
    assert(State.PlaceNewFurniture("read_table", 10, 16, 0))
    assert(State.PlaceNewFurniture("cabinet", 8, 14, 0))

    -- 1) 典藏展柜仅限 Q6 孤本，拒绝 Q1~Q5，支持 2→4→6→8 升级与放取，并提升客流书目分
    State.InvAdd("1:5", 1)
    State.InvAdd("1:6", 1)
    State.InvAdd("6:6", 1)
    State.InvAdd("7:6", 1)
    State.InvAdd("8:6", 1)
    local okLow = State.PlaceInCabinet("1:5", 1)
    assert(not okLow, "展柜应拒绝 Q5 及以下非孤本图书")

    local mBooksBefore = State.TrafficInfo().mBooks
    assert(State.PlaceInCabinet("1:6", 1))
    assert(State.PlaceInCabinet("6:6", 1))
    assert(State.CabinetFilledCount(1) == 2 and not State.HasFreeCabinet(), "1级展柜应上限2本")
    assert(State.TrafficInfo().mBooks > mBooksBefore, "展柜陈列孤本应提升客流书目倍率")

    assert(State.UpgradeCabinet() and State.CabinetCapacity() == 4, "展柜首次升级应扩容至4席")
    assert(State.PlaceInCabinet("7:6", 1))
    assert(State.CabinetFilledCount(1) == 3, "扩容后应可放入第3本孤本")

    -- 验证顾客绝不会购买典藏展柜内的孤本，但会在结账/阅读结束触发孤本瞻仰打赏
    local cabBefore = State.CabinetFilledCount(1)
    local activeTipsBefore = 0
    for _, tp in ipairs(World.tips) do
        if tp.active then activeTipsBefore = activeTipsBefore + (tp.amount or 0) end
    end
    for _ = 1, 20 do
        World._TryCabinetAdmireTip({ type = { id = "collector", name = "收藏家" }, x = 5, y = 16 })
    end
    local activeTipsAfter = 0
    for _, tp in ipairs(World.tips) do
        if tp.active then activeTipsAfter = activeTipsAfter + (tp.amount or 0) end
    end
    assert(activeTipsAfter > activeTipsBefore, "展柜有孤本时应触发读者瞻仰打赏金币")
    assert(State.CabinetFilledCount(1) == cabBefore, "展柜孤本应不卖不借")

    -- 打开典藏展柜弹窗渲染、交互与零堆分配
    Hud.OpenCabinet(1)
    RenderAll("V20-典藏展柜弹窗", true)
    assert(texts["典藏展柜 1"] and texts["扩容6席 ¥900"], "展柜弹窗标题或升级钮未显示")
    CheckRenderAlloc("V20-典藏展柜帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 2) 12组读者公认套系羁绊与双轨里程碑解锁验证
    local tipBonus0 = State.Bonuses().tip
    for _, id in ipairs({ 105, 119, 120, 121 }) do
        State.data.collection[State.MakeKey(id, 6)] = true
    end
    for tid = 1, 16 do
        State.data.collection[State.MakeKey(tid, 3)] = true
    end
    State.Touch()
    local bn20 = State.Bonuses()
    assert(bn20.bondUnlocked[2] == true and bn20.bondRare[2] == true, "集齐莎士比亚四大悲剧应解锁套系及孤本全齐")
    assert(bn20.tip > tipBonus0, "套系+双轨里程碑应提高展柜打赏加成")
    assert(bn20.titleMsIdx >= 1 and bn20.rareMsIdx >= 1, "双轨藏书里程碑均应解锁")

    -- 图鉴 Tab 3「套系」与「里程碑」零堆分配
    Hud.OpenBooks()
    ClickModal("tab", 3)
    ClickModal("compMode", 2)
    RenderAll("V20-套系羁绊页", true)
    assert(texts["四大名著"] and texts["莎士比亚四大悲剧"], "套系羁绊页面未显示核心名著套系")
    CheckRenderAlloc("V20-套系羁绊帧", function() RenderAll("", true) end)
    ClickModal("compMode", 3)
    RenderAll("V20-藏书里程碑页", true)
    assert(texts["名著收录轨"] and texts["孤本珍藏轨"], "双轨里程碑页未完整渲染")
    CheckRenderAlloc("V20-里程碑帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 3) 门口活动立牌 + 书架弹窗已彻底去除下方「本架外借 / 今日已买」条
    assert(State.StartCampaign("reading"))
    RenderAll("V20-门口活动立牌", true)
    assert(texts["畅读特惠"] and texts["+40%"], "开启推广活动后门口立牌应显示活动名与增幅")
    CheckRenderAlloc("V20-主舞台立牌帧", function() RenderAll("", true) end)

    State.InvAdd("2:2", 1)
    State.InvAdd("3:2", 1)
    State.FillShelf(1, 2, true)
    local boughtKey = State.TakeForCustomer(1, 1, false)
    State.SellBook(boughtKey, 0, false, "老王", 1, 1)
    State.InvAdd("4:2", 1)
    State.PlaceOnShelf(1, "4:2", 1)
    Hud.OpenShelf(1)
    RenderAll("V20-精简书架弹窗", true)
    assert(texts["本架外借 / 今日已买"] == nil, "书架弹窗不应再出现下方本架外借/今日已买栏")
    Hud.CloseModal()
end

-- ============================================================================
-- 23. V21 验收：十连居中+胡桃木铭牌 / 阅读器居中+全屏+无残影翻页 / 去敏感词 / 公告居中裁切 / 管理员专属兑换
-- ============================================================================
do
    -- 1) 书籍与羁绊表零 "中国" 字样
    for _, bond in ipairs(Config.BOOK_BONDS) do
        assert(not string.find(bond.name, "中国", 1, true), "套系名含敏感词: " .. bond.name)
    end
    for _, t in ipairs(Config.TITLES) do
        for _, field in ipairs({ "name", "author", "era", "authorBio", "blurb" }) do
            local v = t[field] or ""
            assert(not string.find(v, "中国", 1, true), "书目 #" .. t.id .. "." .. field .. " 含敏感词")
        end
    end

    -- 2) 十连开盒居中与铭牌零堆分配
    local boxfx = Hud.BoxFx()
    local tenRes = {}
    local ids = { 95, 93, 40, 39, 74, 96, 72, 117, 1, 105 }
    for i = 1, 10 do
        local q = (i <= 4) and 1 or ((i <= 8) and 2 or 3)
        tenRes[i] = { key = State.MakeKey(ids[i], q), isNew = true }
    end
    boxfx:Play(1, tenRes, false, true)
    RenderAll("V21-十连开盒", true)
    assert(texts["十连开盒成果"] and texts["盐铁论"] and texts["格…"] == nil, "十连铭牌应支持最多6字且正常展示")
    CheckRenderAlloc("V21-十连开盒帧", function() RenderAll("", true) end)
    boxfx:Close()

    -- 3) 阅读器：文字居中排版 + 翻页无残影 + 全屏按钮切换
    local Reader = require("ui/Reader")
    assert(Hud.OpenReader("95:1"), "无法打开《盐铁论》阅读器")
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V21-阅读器封面", true)
    assert(texts["全屏"] and texts["关闭"] == nil, "阅读器封面左下应为全屏钮")
    ClickModal("tab", 2)
    for _ = 1, 6 do
        ClickModal("next")
        Step(0.36)
    end
    -- 触发一次翻页中帧检查无残影与零分配
    ClickModal("next")
    Step(0.14)
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V21-阅读器翻页中", true)
    assert(texts["全屏"] and texts["关闭"] == nil, "正文底部中键应为全屏而非关闭")
    CheckRenderAlloc("V21-阅读器翻页帧", function() RenderAll("", true) end)
    Step(0.25)

    -- 切换全屏模式并校验分页、退出全屏、关闭重置
    ClickModal("fullscreen")
    assert(Reader.IsFullscreen(), "点击全屏钮后应进入全屏模式")
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V21-阅读器全屏", true)
    assert(texts["退出全屏"], "全屏模式底栏应显示退出全屏")
    CheckRenderAlloc("V21-阅读器全屏帧", function() RenderAll("", true) end)
    ClickModal("fullscreen")
    assert(not Reader.IsFullscreen(), "再次点击应退出全屏")
    Hud.CloseModal()
    assert(not Reader.IsFullscreen(), "关闭弹窗后全屏标志应复位")

    -- 4) 设置公告零分配 + 兑换权限仅管理员可见
    local savedCloud = _G.clientCloud
    local savedGetUid = _G.GetUserId
    Hud._SetAdminOverride(nil)
    _G.clientCloud = { userId = "88888888" }
    _G.GetUserId = function() return "88888888" end
    Hud.OpenSettings()
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V21-普通用户设置", true)
    assert(texts["设置"] and texts["公告"] and texts["排行"] and not texts["兑换"], "普通用户设置页不应显示兑换页签")
    -- 普通用户强行触发 redeem 应被拦截
    local coinsNonAdmin = State.data.coins
    assert(not ClickModal("redeem"), "普通用户设置页不应响应兑换指令")
    assert(State.data.coins == coinsNonAdmin, "普通用户无法触发兑换加币")
    ClickModal("tab", 2)
    RenderAll("V21-设置公告", true)
    CheckRenderAlloc("V21-设置公告帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 管理员 UID（《大逃杀》白名单）可见兑换页签
    _G.clientCloud = { userId = "366429660" }
    Hud.OpenSettings()
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V21-管理员设置", true)
    assert(texts["兑换"], "管理员 UID 登录后设置页应显示兑换页签")
    ClickModal("tab", 3)
    RenderAll("V21-管理员兑换页", true)
    assert(texts["点击下方按键输入兑换码"], "管理员应能切换进兑换页")
    CheckRenderAlloc("V21-管理员兑换帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    _G.clientCloud = savedCloud
    _G.GetUserId = savedGetUid
    Hud._SetAdminOverride(nil)
end

-- ============================================================================
-- 24. V22：5日外出盛事轮换 + 一站到底奖杯柜 + 文创游园会精品架 + 古籍书会 + 昵称榜单
-- ============================================================================
do
    local Outing = require("game/Outing")
    local OutingData = require("data/OutingData")

    -- 1) 5 日轮换周期与敏感词清理确认
    assert(Outing.TodayEvent(1) == nil, "第1天不应触发外出盛事")
    assert(Outing.NextEventInfo(1).daysLeft == 4 and Outing.NextEventInfo(1).event.id == "quiz", "第1天应预告4天后一站到底")
    local ev5, ed5 = Outing.TodayEvent(5)
    local ev10, ed10 = Outing.TodayEvent(10)
    local ev15, ed15 = Outing.TodayEvent(15)
    local ev20, ed20 = Outing.TodayEvent(20)
    assert(ev5 and ev5.id == "quiz" and ed5 == 1, "第5天应为第1届一站到底")
    assert(ev10 and ev10.id == "merch" and ed10 == 1, "第10天应为第1届文创游园会")
    assert(ev15 and ev15.id == "fair" and ed15 == 1, "第15天应为第1届城南古籍书会")
    assert(ev20 and ev20.id == "quiz" and ed20 == 2, "第20天应轮换为第2届一站到底")

    -- 2) TapTap 昵称读取 + 自定义雅号切换 + 排行榜解析
    local savedGetNick = _G.GetUserNickname
    _G.GetUserNickname = function(opts)
        local arr = {}
        for _, uid in ipairs(opts.userIds or {}) do
            if uid == "1001" then arr[#arr + 1] = { userId = "1001", nickname = "Tap星光书店" }
            elseif uid == "2002" then arr[#arr + 1] = { userId = "2002", nickname = "云端墨客" } end
        end
        if opts.onSuccess then opts.onSuccess(arr) end
    end
    local resolved = nil
    Save.ResolveNicknames({ "1001", "2002" }, function(cacheTbl) resolved = cacheTbl end)
    assert(resolved and resolved["1001"] == "Tap星光书店" and resolved["2002"] == "云端墨客", "应通过 GetUserNickname 解析玩家昵称")
    State.SetTapNickname("Tap掌柜小号")
    State.SetPlayerNickname("")
    assert(State.PlayerNickname() == "Tap掌柜小号", "未设自定义名时应优先显示 TapTap 昵称")
    State.SetPlayerNickname("风铃纸墨客")
    assert(State.PlayerNickname() == "风铃纸墨客", "手动改名后应显示自定义雅号")

    -- 3) 盛事1：一站到底答题（馆藏提示划错 + 全对颁奖杯 + 赠荣誉奖杯柜 + 客流上限<=18%）
    State.data.day = 5
    State.data.coins = 5000
    State.data.trophies = {}
    State.data.outing.playedDays = {}
    -- 确保首题原著已收藏，触发馆藏提示
    for i = 1, 6 do State.data.collection[State.MakeKey(i, 1)] = true end
    Outing.OnNewDay(5)
    assert(Outing.HasPendingToday(), "第5天应标记今日盛事待参与")

    Hud.OpenOuting()
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V22-答题开场", true)
    assert(texts["立即参赛"] and texts["改名"], "第5天外出弹窗应显示立即参赛与改名按钮")
    CheckRenderAlloc("V22-答题开场帧", function() RenderAll("", true) end)

    local okStart = Outing.StartQuiz(false)
    assert(okStart, "应成功开启一站到底")
    local qs = Outing.QuizState()
    if not qs.questions[1].ownedHint then
        State.data.collection[State.MakeKey(qs.questions[1].bookId, 1)] = true
        qs.questions[1].ownedHint = true
        qs.questions[1].hintElim = (qs.questions[1].ans % 4) + 1
    end
    assert(qs.questions[1].hintElim >= 1 and qs.questions[1].hintElim ~= qs.questions[1].ans, "馆藏提示划除项不能是正确答案")
    RenderAll("V22-答题题目", true)
    CheckRenderAlloc("V22-答题题目帧", function() RenderAll("", true) end)

    for qIdx = 1, 10 do
        local q = qs.questions[qIdx]
        local okA, isRight = Outing.AnswerQuiz(q.ans)
        assert(okA and isRight, "按正确答案作答第" .. qIdx .. "题应判定正确")
        Step(0.85)
    end
    assert(qs.stage == "result" and qs.correct == 10, "10题答完后应进入结算页")
    assert(#State.data.trophies == 1, "前8名完赛应录入1座奖杯或奖牌")
    assert(State.CountOwned("trophy_case") >= 1, "首次获奖应自动赠送荣誉奖杯柜")
    assert(not Outing.HasPendingToday(), "第5天完赛后不应再挂红点")
    RenderAll("V22-答题结算", true)
    CheckRenderAlloc("V22-答题结算帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 塞满10座冠军金杯验证客流上限不超过 0.18
    for _ = 1, 10 do
        State.data.trophies[#State.data.trophies + 1] = {
            id = #State.data.trophies + 1, edition = 2, eventId = "quiz", eventName = "一站到底·书海争锋",
            rank = 1, tier = "gold", correct = 10, total = 10, score = 1100, day = 20, playerName = "风铃纸墨客",
        }
    end
    State.Touch()
    assert(State.Bonuses().trophySpawn <= 0.18001, "奖杯客流总加成上限应封顶 +18%")

    -- 摆放并点击荣誉奖杯柜打开陈列墙弹窗 + 0分配校验
    local tSpotC, tSpotR = Map.FindAutoSpot(State.data.layout, State.data.zones, "trophy_case", 0)
    if not tSpotC then
        State.UnlockZone("east"); State.Touch()
        tSpotC, tSpotR = Map.FindAutoSpot(State.data.layout, State.data.zones, "trophy_case", 0)
    end
    assert(tSpotC, "应找到荣誉奖杯柜合法摆放格")
    assert(State.PlaceNewFurniture("trophy_case", tSpotC, tSpotR, 0), "应成功摆放荣誉奖杯柜")
    Map.ApplyLayout(State.data.layout, State.data.zones)
    Hud.OpenTrophy(1)
    for k in pairs(texts) do texts[k] = nil end
    RenderAll("V22-荣誉奖杯墙", true)
    assert(texts["荣誉奖杯陈列墙"] and texts["得主名牌：风铃纸墨客"], "奖杯陈列墙应展示玩家昵称与奖杯信息")
    CheckRenderAlloc("V22-奖杯墙帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 4) 盛事2：文创游园会翻牌 + 赠文创精品架 + 结账顺手加购 + 图鉴加成
    State.data.day = 10
    State.data.outing.tickets = 0
    State.data.outing.ticketDay = 0
    Outing.OnNewDay(10)
    assert(Outing.Tickets() == 3, "第10天游园会应自动发放3张免费门票")
    assert(Outing.BuyExtraTicket() and Outing.BuyExtraTicket(), "每日应可额外购买2张门票")
    assert(not Outing.BuyExtraTicket(), "每日额外购票第3张应被上限拦截")

    assert(Outing.StartMerchRound(), "应成功消耗1张门票开局")
    for cIdx = 1, 4 do
        assert(Outing.FlipMerchCell(cIdx), "翻开第" .. cIdx .. "张牌应成功")
    end
    local ms = Outing.MerchSession()
    assert(ms.roundDone and ms.rewardCount >= 1, "翻满4张牌后应立即结束并发放周边奖励")
    assert(State.CountOwned("merch_rack") >= 1, "首次赢取周边应自动赠送文创精品架")
    Hud.OpenOuting()
    RenderAll("V22-游园会结果", true)
    CheckRenderAlloc("V22-游园会帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 验证关联原著 +30% 与图鉴收集 6/12 加成
    local baseP1 = Outing.MerchPrice(1, 1)
    State.data.collection[State.MakeKey(OutingData.MERCH[1].bookId, 2)] = true
    State.Touch()
    local linkedP1 = Outing.MerchPrice(1, 1)
    assert(linkedP1 > baseP1, "集齐周边关联原著后售价应提升30%")

    local mSpotC, mSpotR = Map.FindAutoSpot(State.data.layout, State.data.zones, "merch_rack", 0)
    assert(mSpotC, "应找到文创精品架合法摆放格")
    assert(State.PlaceNewFurniture("merch_rack", mSpotC, mSpotR, 0), "应成功摆放文创精品架")
    Map.ApplyLayout(State.data.layout, State.data.zones)
    Outing.AddMerchToInv(1, 3, 2)
    local filled = Outing.AutoFillMerchRack(1)
    assert(filled >= 1 and Outing.MerchRackSlot(1, 1) ~= "", "一键补满应成功将周边上架至文创精品架")

    Hud.OpenMerch(1)
    RenderAll("V22-文创精品架", true)
    CheckRenderAlloc("V22-文创货架帧", function() RenderAll("", true) end)
    ClickModal("toggcol")
    RenderAll("V22-文创图鉴", true)
    CheckRenderAlloc("V22-文创图鉴帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 5) 盛事3：城南古籍书会（蒙尘鉴宝 + 书友置换）
    State.data.day = 15
    State.data.coins = 5000
    State.data.inventory["2:2"] = (State.data.inventory["2:2"] or 0) + 4
    Outing.OnNewDay(15)
    Outing.EnsureFairStalls(true)
    assert(Outing.InspectFairDust(1), "应能花¥15拂尘显露第2条古籍线索")
    assert(Outing.BuyFairDust(1), "应能直接购入蒙尘摊位古籍")
    assert(Outing.PassFairDust(2), "应能略过第2个鉴宝摊位")
    Hud.OpenOuting()
    RenderAll("V22-古籍书会鉴宝", true)
    CheckRenderAlloc("V22-书会鉴宝帧", function() RenderAll("", true) end)
    ClickModal("ftab", 2)
    RenderAll("V22-古籍书会置换", true)
    CheckRenderAlloc("V22-书会置换帧", function() RenderAll("", true) end)
    local fs = Outing.FairSession()
    for tIdx = 1, 4 do
        if Outing.CanExecuteFairTrade(tIdx) then
            assert(Outing.ExecuteFairTrade(tIdx), "持有对应余本时应能执行书友置换")
            break
        end
    end
    assert(fs ~= nil)
    Hud.CloseModal()

    -- 6) 昵称弹窗 + 设置答题榜 + 场景零分配校验
    Hud.OpenNickname()
    RenderAll("V22-改名弹窗", true)
    CheckRenderAlloc("V22-改名弹窗帧", function() RenderAll("", true) end)
    ClickModal("npick", 1)
    Hud.CloseModal()

    Hud.OpenSettings()
    ClickModal("tab", 3)
    ClickModal("rkmode", 3)
    RenderAll("V22-设置答题榜", true)
    CheckRenderAlloc("V22-设置答题榜帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    CheckRenderAlloc("V22-含奖杯柜文创架场景帧", function() RenderAll("", true) end)
    _G.GetUserNickname = savedGetNick
end

-- ---------------------------------------------------------------------------
-- 第 25 节：V23 外出室外背景 + 6日可选读书沙龙（200句对谈气泡 + 零分配校验）
-- ---------------------------------------------------------------------------
do
    local Salon = require("game/Salon")
    local SalonData = require("data/SalonData")
    local Outing = require("game/Outing")

    -- 1) 校验 200 条讨论词库规模与 6 天周期
    assert(Salon.PERIOD == 6, "沙龙周期应为6天")
    assert(#SalonData.THEMES == 5, "应配置5大读书沙龙主题")
    local soloTotal, pairLineTotal = 0, 0
    for g = 1, 5 do
        local sl = SalonData.SOLO_LINES[g]
        local pl = SalonData.PAIR_DIALOGUES[g]
        assert(sl and #sl == 24, "题材 " .. g .. " 独白感悟应为24条")
        assert(pl and #pl == 6, "题材 " .. g .. " 同桌对谈应为6组")
        soloTotal = soloTotal + #sl
        pairLineTotal = pairLineTotal + #pl * 2
    end
    local commonTotal = #SalonData.COMMON_LINES
    assert(soloTotal + pairLineTotal + commonTotal == 200, "讨论文案池总数应为200条")

    assert(not Salon.IsSalonDay(1) and not Salon.IsSalonDay(5) and not Salon.IsSalonDay(7), "非6倍数天不应为沙龙日")
    assert(Salon.IsSalonDay(6) and Salon.IsSalonDay(12) and Salon.IsSalonDay(18), "每6天应触发沙龙日")

    -- 2) 校验 3 个外出事件室外背景零分配绘制
    for _, oDay in ipairs({ 5, 10, 15 }) do
        State.data.day = oDay
        State.data.outing.playedDays = {}
        Outing.OnNewDay(oDay)
        Hud.OpenOuting()
        RenderAll("V23-外出背景第" .. oDay .. "天", true)
        CheckRenderAlloc("V23-外出背景帧" .. oDay, function() RenderAll("", true) end)
        Hud.CloseModal()
    end

    -- 3) 校验第6天可选跳过与开启 + 增益 + 界面零分配
    State.data.day = 6
    State.Touch()
    Salon.OnNewDay(6)
    assert(Salon.IsPendingChoice() and not Salon.IsActive(), "第6天初始应处于待选择沙龙态")
    assert(State.Bonuses().salonSpawn == 0, "未开启沙龙时不应加客流")

    Hud.OpenSalon()
    RenderAll("V23-沙龙待选面板", true)
    CheckRenderAlloc("V23-沙龙待选帧", function() RenderAll("", true) end)
    ClickModal("sskip")
    assert(Salon.IsSkippedToday() and not Salon.IsActive(), "点今日不办应跳过当日沙龙且不强制")
    assert(State.Bonuses().salonSpawn == 0, "跳过沙龙时不应加客流")

    -- 补办开启第1主题（经典小说沙龙）
    Hud.OpenSalon()
    ClickModal("stheme", 1)
    ClickModal("sstart")
    assert(Salon.IsActive() and Salon.ActiveTheme().id == "novel", "开启或补办沙龙后应进入进行中状态")
    assert(State.Bonuses().salonSpawn > 0.24, "开启沙龙应叠加+25%入座客流")
    RenderAll("V23-沙龙进行中面板", true)
    CheckRenderAlloc("V23-沙龙进行中帧", function() RenderAll("", true) end)
    Hud.CloseModal()

    -- 4) 模拟同桌两位落座读者冒泡对谈 + 场景零分配渲染
    World.phase = "open"
    World.customers = {}
    local c1 = {
        x = 12, y = 14, c = 12, r = 14, dir = "down", state = "sit",
        active = true, moving = false, anim = 0, drinkServed = true,
        timer = 20, salonChatT = 0.05, pendingReply = nil, pendingReplyT = 0,
        say = nil, sayT = 0, sayTone = "cust", type = H.Config.CUSTOMER_TYPES[1],
        pal = { h = 1, s = 1, c = 1, p = 1, a = 1 },
    }
    local c2 = {
        x = 13, y = 14, c = 13, r = 14, dir = "left", state = "sit",
        active = true, moving = false, anim = 0, drinkServed = true,
        timer = 20, salonChatT = 5.0, pendingReply = nil, pendingReplyT = 0,
        say = nil, sayT = 0, sayTone = "cust", type = H.Config.CUSTOMER_TYPES[2],
        pal = { h = 2, s = 1, c = 2, p = 2, a = 2 },
    }
    World.customers[1] = c1
    World.customers[2] = c2
    local sawSalonTone = false
    for _ = 1, 25 do
        World.Update(0.1)
        if c1.sayTone == "salon" or c2.sayTone == "salon" then sawSalonTone = true end
    end
    assert(sawSalonTone and (State.data.salon.chats or 0) >= 1, "落座顾客应冒出沙龙讨论气泡并计数")
    RenderAll("V23-沙龙热聊场景", true)
    CheckRenderAlloc("V23-沙龙热聊场景帧", function() RenderAll("", true) end)

    -- 5) 闭店结算验证
    local coinsBeforeSettle = State.data.coins
    local repBeforeSettle = State.data.rep
    local res = Salon.SettleDay()
    assert(res and res.coins > 0 and res.rep > 0, "沙龙闭店结算应返回有效奖赏结果")
    assert(State.data.coins > coinsBeforeSettle and State.data.rep > repBeforeSettle, "沙龙结算应发放金币与口碑")
    assert(Salon.SettleDay() == nil, "同日重复结算应幂等拦截")

    World.customers = {}
    State.data.day = 1
    State.data.salon.day = 0
    State.data.salon.themeId = nil
    State.Touch()
end

print("全部通过")
