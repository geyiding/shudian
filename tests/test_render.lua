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
-- 1. 待机
-- ============================================================================
Step(0.5)
local n = RenderAll("待机")
assert(n > 500, "场景绘制太少，可能没画出来")
assert(scene.z == 4, "360 宽屏下场景应为 4 倍，实际 " .. scene.z)
assert(texts["点击地面移动"] or texts["点书架上架新书"], "提示条没有显示")

-- 点地面走路
TapTile(4, 6)
Step(1.5)
assert(World.player.r == 6 and World.player.c == 4, "点地面后店主没走到目标格")

-- ============================================================================
-- 2. 机器人经营一整天
-- ============================================================================
local maxCust = 0
local frames = 0
while World.phase ~= "closed" and frames < 60 * 240 do
    updateFn("Update", ev)
    frames = frames + 1
    if frames % 15 == 0 then Bot() end
    if frames % 45 == 0 then RenderAll("", true) end
    maxCust = math.max(maxCust, #World.customers)
end
local today = State.data.today
print(string.format("[第1天] 用时 %.0fs 卖书¥%d 借书¥%d 果汁¥%d 座位¥%d 接待%d 流失%d 最多同时%d人 口碑%d",
    frames / 60, today.sell, today.rent, today.drink, today.seat, today.served, today.lost, maxCust, State.data.rep))
assert(World.phase == "closed", "一天没有结束")
assert(Hud.CurrentPanel() == "summary", "打烊后没有弹结算")
assert(today.sell + today.rent > 0, "一天下来没卖出/借出书")
assert(today.drink > 0, "一天下来没卖出果汁")
assert(maxCust >= 3, "顾客太少")
RenderAll("结算")
assert(texts["第1天 打烊"], "结算标题没画")
assert(fs["save.json"], "打烊后没有存本地档")
ClickModal("ok")
assert(State.data.day == 2 and World.phase == "open", "开店后没有进入第二天")
Step(3, 30)

-- ============================================================================
-- 3. 开盲盒特效：五个品质逐一揭晓
-- ============================================================================
for q = 1, 5 do
    local res = { { key = State.MakeKey(q, q), isNew = true }, { key = State.MakeKey(q + 1, 1), isNew = false },
        { key = State.MakeKey(q + 2, q), isNew = q % 2 == 0 } }
    boxfx:Play(math.min(3, q), res)
    assert(Hud.IsBlocking() and boxfx:IsActive())
    local t = 0
    while not boxfx.done and t < 12 do
        Step(1 / 15)
        boxfx:Render(vg)
        t = t + 1 / 15
    end
    assert(boxfx.done, "品质 " .. q .. " 开盒动画没有结束")
    for k = 1, 3 do assert(boxfx.cards[k].revealed) end
    Step(0.5)
    boxfx:Render(vg)
    local h = boxfx.hits.collect
    boxfx.props.onClick(boxfx, { x = h.x + 2, y = h.y + 2 })
    assert(not boxfx:IsActive(), "收下后特效没关")
end
assert(texts["限量签名版!"], "签名版横幅没画")
assert(texts["精装本!"], "精装横幅没画")
-- 点击跳过：蓄力中点一下直接爆开，再点一下全部翻完
boxfx:Play(3, { { key = "1:5", isNew = true }, { key = "2:4", isNew = true }, { key = "3:3", isNew = true } })
boxfx.props.onClick(boxfx, { x = 1, y = 1 })
assert(boxfx.phase ~= "charge")
Step(0.1)
boxfx.props.onClick(boxfx, { x = 1, y = 1 })
Step(0.1)
assert(boxfx.done)
boxfx:Render(vg)
-- 再开一盒（金币足够时）
State.data.coins = 1000
local inv0 = State.InvTotal()
local h = boxfx.hits.again
boxfx.props.onClick(boxfx, { x = h.x + 2, y = h.y + 2 })
assert(boxfx:IsActive() and boxfx.phase == "charge", "再开一盒没有重新开始")
assert(State.InvTotal() == inv0 + 3, "再开一盒没有入库")
boxfx:Close()
print("[开盒] 五品质揭晓 / 跳过 / 再开一盒 通过")

-- 商店真实开盒（掉率 + 保底）
local signed = 0
for _ = 1, 8 do
    State.data.coins = 1000
    local ok, res = State.OpenBox(3)
    assert(ok)
    for _, r in ipairs(res) do
        local _, q = State.BookInfo(r.key)
        if q.id == 5 then signed = signed + 1 end
    end
end
assert(signed >= 1, "典藏盲盒 8 次没有触发保底")

-- ============================================================================
-- 4. 每个弹窗
-- ============================================================================
local function OpenViaNav(idx, kind)
    navButtons[idx].props.onClick()
    assert(Hud.CurrentPanel() == kind, "底栏按钮 " .. idx .. " 没打开 " .. kind)
    RenderAll(kind)
end

-- 商店
State.data.coins = 500
OpenViaNav(1, "shop")
ClickModal("cell", 3)
RenderAll("商店-典藏")
assert(texts["开盒 ¥180"])
ClickModal("ok")
assert(boxfx:IsActive(), "商店开盒没有播放特效")
Step(6)
boxfx:Close()

-- 书库（翻页）
for t = 1, 20 do State.InvAdd(State.MakeKey(t, (t % 5) + 1), 1) end
for s = 1, 4 do State.TakeDown(1, s) end          -- 腾出空位，「去上架」才可用
OpenViaNav(2, "books")
assert(ClickModal("next"), "书库应该能翻页")
RenderAll("书库-第2页")
ClickModal("cell", 2)
ClickModal("ok")      -- 去上架：关闭面板并走向书架
assert(Hud.CurrentPanel() == nil or Hud.CurrentPanel() == "shelf")
Step(6)
assert(Hud.CurrentPanel() == "shelf", "去上架后没有到达书架打开面板")
-- 书架：下架 / 上架 / 预定保护 / 补满
local si = 1
for s = 1, 4 do if State.ShelfSlot(si, s) == "" then State.PlaceOnShelf(si, State.InvList()[1].key, s) end end
Hud.CloseModal()
Hud.OpenShelf(si)
ClickModal("slot", 2)
local before = State.ShelfEmptyCount(si)
ClickModal("ok")
assert(State.ShelfEmptyCount(si) == before + 1, "下架失败")
ClickModal("inv", 1)
ClickModal("ok")
assert(State.ShelfEmptyCount(si) == before, "上架失败")
World.reserved[si][3] = true
ClickModal("slot", 3)
ClickModal("ok")
assert(State.ShelfSlot(si, 3) ~= "", "被顾客预定的书不应能下架")
RenderAll("书架")
assert(texts["有人要"])
World.reserved[si][3] = nil
State.TakeDown(si, 1)
State.TakeDown(si, 4)
ClickModal("alt")
assert(State.ShelfEmptyCount(si) == 0, "补满失败")
ClickModal("close")

-- 升级
State.data.coins = 99999
OpenViaNav(3, "upgrade")
for i = 1, #Config.UPGRADES do
    ClickModal("cell", i)
    for _ = 1, 5 do Hud._ClickKind("ok") end
end
for _, up in ipairs(Config.UPGRADES) do
    assert(State.UpgradeCost(up.id) == nil, up.id .. " 没有升满")
end
RenderAll("升级-满级")
assert(State.ShelvesUnlocked() == 6 and State.SeatsUnlocked() == 4 and State.HasClerk())
ClickModal("close")

-- 设置：音乐开关落盘、保存、重置（取消）
OpenViaNav(4, "settings")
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
OpenViaNav(1, "shop")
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
Hud.CloseModal()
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
for i = 1, 6 do for s = 1, 4 do if saved.shelves[i][s] ~= "" then shelfSaved = shelfSaved + 1 end end end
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
        assert(Pix.TextWidth(s, 12) <= 344 - 40, "书名过长会被裁剪: " .. s)
    end
end
for _, up in ipairs(Config.UPGRADES) do
    assert(Pix.TextWidth(up.desc, 12) <= 344 - 40, "升级描述过长: " .. up.desc)
end

-- ============================================================================
-- 8. 每帧零分配：稳定状态下渲染不产生垃圾（渐变桩换成常量表，排除桩本身的分配）
-- ============================================================================
do
    local G = {}
    local radial, linear = nvgRadialGradient, nvgLinearGradient
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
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
    nvgRadialGradient, nvgLinearGradient = radial, linear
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
        if e.light then inBoundsRect(e.light, e.w, e.h, name .. ".light") end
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

    State.data.upgrades.shelf = 0
    Hud.Toast("贴图覆盖测试")
    for t = 1, 20 do State.InvAdd(State.MakeKey(t, (t % 5) + 1), 1) end
    State.data.coins = 5000
    World.brewDrink = 2
    World.brewT, World.brewNeed = 1.0, 2.0
    Step(1, 10)
    RenderAll("贴图-场景", true)
    World.brewDrink = nil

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

    Hud.CloseModal()
    OpenViaNav(1, "shop")
    Hud.CloseModal()
    OpenViaNav(2, "books")
    for _ = 1, 4 do
        RenderAll("贴图-书库翻页", true)
        if not ClickModal("next") then break end
    end
    Hud.CloseModal()
    OpenViaNav(3, "upgrade")
    Hud.CloseModal()
    Hud.OpenShelf(1)
    RenderAll("贴图-书架", true)
    Hud.CloseModal()
    OpenViaNav(4, "settings")
    ClickModal("music")
    RenderAll("贴图-设置关音乐", true)
    ClickModal("music")
    ClickModal("reset")
    RenderAll("贴图-确认弹窗", true)
    Hud.CloseModal()
    World.phase = "closed"
    Hud.OpenSummary()
    RenderAll("贴图-结算", true)
    Hud.CloseModal()
    World.phase = "open"

    if count > 0 then
        local missed = {}
        for name, e in pairs(imgs) do
            if not seenFiles[e.file] then missed[#missed + 1] = name end
        end
        assert(#missed == 0, "未在测试中触发绘制的贴图: " .. table.concat(missed, ", "))
    end
    nvgCreateImage = origCreate

    -- 9.3 缺图回退测试（artMode = "none"）
    H.artMode = "none"
    Art._Reset()
    local p0 = H.imgPatternCalls
    RenderAll("贴图-无图回退", true)
    OpenViaNav(1, "shop")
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
    local radial, linear = nvgRadialGradient, nvgLinearGradient
    nvgRadialGradient = function(vg2, ...) check("nvgRadialGradient", vg2, ...) return G end
    nvgLinearGradient = function(vg2, ...) check("nvgLinearGradient", vg2, ...) return G end
    for _ = 1, 30 do RenderAll("贴图预热", true) end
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
    MeasureArt("场景贴图", function() RenderAll("", true) end, 120)
    Hud.OpenShelf(1)
    MeasureArt("书架贴图", function() modal:Render(vg) end, 60)
    Hud.CloseModal()
    boxfx:Play(3, { { key = "1:5", isNew = true }, { key = "2:4", isNew = true }, { key = "3:3", isNew = true } })
    Step(4)
    MeasureArt("开盒贴图", function() boxfx:Render(vg) end, 60)
    boxfx:Close()
    nvgRadialGradient, nvgLinearGradient = radial, linear
end

-- ============================================================================
-- 10. 玩法扩展：图鉴套装 / 委托 / 装修 / 公告 / 兑换键盘 / 排行 / v1兼容 / 零分配
-- ============================================================================
do
    Hud.CloseModal()
    State.Load(nil)
    -- 10.1 图鉴套装加成（集齐小说 1..4 触发 +10% 卖书加成）
    for id = 1, 4 do State.data.collection[State.MakeKey(id, 3)] = true end
    State.Touch()
    assert(State.Bonuses().genreUnlocked[1] == true, "小说套装应该已激活")
    assert(State.BookPrice("1:3") == math.floor(26 * 1.1 + 0.5), "图鉴套装未提高卖书价格")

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
    ClickModal("tab", 2)
    ClickModal("genre", 1)
    RenderAll("图鉴", true)
    ClickModal("tab", 3)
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

    -- 10.4 公告红点 / 兑换码键盘 / 云排行
    assert(State.HasUnreadNotice(), "新档应有未读公告红点")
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

    -- 10.5 v1 存档向上兼容迁移
    local v1 = { version = 1, coins = 555, day = 4, rep = 42, inventory = { ["3:3"] = 2 },
        shelves = { { "1:3", "", "", "" }, { "", "", "", "" } }, upgrades = { shelf = 1 } }
    State.Load(v1)
    assert(State.data.version == 2 and State.data.coins == 555 and State.data.day == 4, "v1 存档迁移基础数据丢失")
    assert(#State.data.orders == Config.ORDER_MAX and State.ActiveDecor().id == "classic", "v1 迁移未补全委托和默认装修")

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
    ClickModal("tab", 2)
    MeasureTab("图鉴页", function() modal:Render(vg) end)
    ClickModal("tab", 3)
    MeasureTab("委托页", function() modal:Render(vg) end)
    Hud.OpenUpgrade()
    ClickModal("tab", 2)
    MeasureTab("装修页", function() modal:Render(vg) end)
    Hud.OpenSettings()
    ClickModal("tab", 3)
    MeasureTab("兑换页", function() modal:Render(vg) end)
    ClickModal("tab", 4)
    MeasureTab("排行页", function() modal:Render(vg) end)
    Hud.CloseModal()
end

print("全部通过")
