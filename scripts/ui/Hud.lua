-- ============================================================================
-- Hud.lua  V3 主界面 UI（精致休闲木框 + 奶油纸 + 平滑字体 + 零分配）
--
--  布局（竖屏三段式）：SafeAreaView 列布局
--    顶栏 44px（+8px 遮阳棚花边）：Lv徽章 / 金币槽(+按钮) / 口碑槽 / 天空时间盘
--      右侧留 >= 110px 避让平台胶囊（360px 屏宽下总宽 <= 250px）
--    中间舞台：书店场景（flexGrow）+ 提示条 / 日报横幅 / Toast / 飞向顶栏的金币粒子
--    底栏 72px：5 槽导航（书库 / 升级 / 凸出+16px 开盲盒大按钮 / 委托 / 更多）
--  弹窗：统一休闲木框模板（0.18s EaseOutBack，飘带标题，探出关闭钮，4色按钮）
--  去忙碌原则：普通弹窗不暂停 World，仅开盒(BoxFx)/全屏演出(Showcase)/读档暂停
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Map = require("game/Map")
local World = require("game/World")
local Save = require("game/Save")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Art = require("render/Art")
local Theme = require("ui/Theme")
local BoxFx = require("ui/BoxFx")
local Showcase = require("ui/Showcase")
local Reader = require("ui/Reader")
local LibraryScreen = require("ui/LibraryScreen")
local RestockModal = require("ui/RestockModal")
local MallModal = require("ui/MallModal")
local CabinetModal = require("ui/CabinetModal")
local Events = require("game/Events")
local OpsModal = require("ui/OpsModal")
local EventModal = require("ui/EventModal")

local Hud = {}
Hud._v22 = {
    Outing = require("game/Outing"),
    OutingData = require("data/OutingData"),
    OutingM = require("ui/OutingModal"),
    TrophyM = require("ui/TrophyModal"),
    MerchM = require("ui/MerchModal"),
    Salon = require("game/Salon"),
    SalonData = require("data/SalonData"),
    SalonM = require("ui/SalonModal"),
    OUTING_BG = { quiz = "bg_outing_quiz", merch = "bg_outing_merch", fair = "bg_outing_fair" },
    btnOuting = nil,
    btnSalon = nil,
    lastSalonBtnVis = nil,
    nickVer = -1,
    nickName = "",
    nickLine = "掌柜昵称：拾页掌柜",
    tapRaw = "",
    tapSyncLine = "可点选下方书香雅号",
    outingVer = -1,
    outingDay = -1,
    outingSub = "4天后",
    outingRed = false,
    salonVer = -1,
    salonDay = -1,
    salonSub = "可选",
    salonStyle = "green",
    salonRed = false,
    CD_SUBS = { [0] = "今日盛事", [1] = "1天后", [2] = "2天后", [3] = "3天后", [4] = "4天后", [5] = "5天后" },
}
function Hud._v22.GetNickLine()
    local ver = State.version
    local nk = State.PlayerNickname()
    if Hud._v22.nickVer ~= ver or Hud._v22.nickName ~= nk then
        Hud._v22.nickVer = ver
        Hud._v22.nickName = nk
        Hud._v22.nickLine = "掌柜：" .. nk
    end
    return Hud._v22.nickLine
end
function Hud._v22.GetTapSyncLine()
    local tapNk = Save.tapNickname or ""
    if Hud._v22.tapRaw ~= tapNk then
        Hud._v22.tapRaw = tapNk
        Hud._v22.tapSyncLine = (tapNk ~= "") and ("已同步 Tap 昵称：" .. tapNk) or "可点选下方书香雅号"
    end
    return Hud._v22.tapSyncLine, (tapNk ~= "")
end
function Hud._v22.SyncOutingBadge()
    local d = State.data
    local day = d and d.day or 1
    local ver = State.version
    if Hud._v22.outingVer == ver and Hud._v22.outingDay == day then return end
    Hud._v22.outingVer = ver
    Hud._v22.outingDay = day
    local info = Hud._v22.Outing.NextEventInfo(day)
    local cd = info and info.daysLeft or 0
    if cd < 0 then cd = 0 elseif cd > 5 then cd = 5 end
    Hud._v22.outingSub = Hud._v22.CD_SUBS[cd] or "盛事"
    Hud._v22.outingRed = Hud._v22.Outing.HasPendingToday()
end
function Hud._v22.SyncSalonBadge()
    local d = State.data
    local day = d and d.day or 1
    local ver = State.version
    if Hud._v22.salonVer == ver and Hud._v22.salonDay == day then return end
    Hud._v22.salonVer = ver
    Hud._v22.salonDay = day
    local sl = Hud._v22.Salon
    if sl.IsActive() then
        Hud._v22.salonSub = "热聊中"
        Hud._v22.salonStyle = "primary"
        Hud._v22.salonRed = false
    elseif sl.IsSkippedToday() then
        Hud._v22.salonSub = "可补办"
        Hud._v22.salonStyle = "cream"
        Hud._v22.salonRed = false
    elseif sl.IsPendingChoice() then
        Hud._v22.salonSub = "可选办"
        Hud._v22.salonStyle = "green"
        Hud._v22.salonRed = true
    else
        Hud._v22.salonSub = "每6天"
        Hud._v22.salonStyle = "cream"
        Hud._v22.salonRed = false
    end
end
function Hud._v22.SyncSalonVisibility(buildActive, curModal, boxFx, showcase)
    local b = Hud._v22.btnSalon
    if not b then return end
    local show = (not buildActive) and Hud._v22.Salon.IsSalonDay()
        and not (boxFx and boxFx:IsActive()) and not (showcase and showcase:IsActive())
    if show ~= Hud._v22.lastSalonBtnVis then
        Hud._v22.lastSalonBtnVis = show
        if show then b:Show() else b:Hide() end
    end
end
local TC = Theme.C
local C = Pix.C
local floor, max, min, sin, cos, pi = math.floor, math.max, math.min, math.sin, math.cos, math.pi

local BOOK_MINI_OPT = { noFx = true, fullBleed = true }
local PW_MAX = 336

-- 预分配样式表（严禁在 Render 内建表）
local OPT_L        = { bold = false, alpha = 255 }
local OPT_LB       = { bold = true,  alpha = 255 }
local OPT_C        = { bold = false, alpha = 255 }
local OPT_CB       = { bold = true,  alpha = 255 }
local OPT_R        = { bold = false, alpha = 255 }
local OPT_RB       = { bold = true,  alpha = 255 }
local OPT_OUTLINE  = { bold = true,  outline = TC.woodDk, outlineW = 1.5, alpha = 255 }
local OPT_CARD_NM  = { bold = true,  alpha = 255 }
local OPT_DIM      = { bold = false, alpha = 220 }

local COL_GOLD_BOX = { 214, 152, 42 }
local COL_WINE_BOX = { 166, 48, 56 }
local COL_LOCK_OV  = { 34, 24, 20 }
local COL_KEY_BG   = { 248, 236, 212 }
local COL_KEY_PRS  = { 255, 208, 120 }
local COL_NET_POS  = { 226, 246, 224 }
local COL_NET_NEG  = { 252, 226, 222 }

local hudT = 0
local lvPulseT = 0
local modal_, boxFx_, showcase_ = nil, nil, nil
local navBarLayoutY = 0
local GetOnboardStage

local function DrawPulseHighlight()
    -- 已按要求隐藏外围脉冲几何边框
end

-- ---------------------------------------------------------------------------
-- PixBox：叶子控件
-- ---------------------------------------------------------------------------
local PixBox = UI.Widget:Extend("PixBox")

function PixBox:Init(props)
    props = props or {}
    if props.onClick then
        props.onPointerDown = function(event, widget) widget.pressed = true end
        props.onPointerUp = function(event, widget) widget.pressed = false end
        props.onPointerLeave = function(event, widget) widget.pressed = false end
    end
    UI.Widget.Init(self, props)
    self.pressed = false
end

function PixBox:Render(nvg)
    local draw = self.props.draw
    if draw then draw(self, nvg, self:GetAbsoluteLayout()) end
end

local function Box(props)
    props.pointerEvents = props.pointerEvents or (props.onClick and "auto" or "none")
    return PixBox(props)
end

-- ---------------------------------------------------------------------------
-- 静态文案 / 缓存（不在 Render 拼接字符串）
-- ---------------------------------------------------------------------------
local countCache = {}
local function CountTxt(n)
    local s = countCache[n]
    if not s then
        s = "x" .. n
        countCache[n] = s
    end
    return s
end

local RATE_TXT, BOX_BTN, BOX_COST, BOX_COST10, BOX_INFO, LOCK_TXT, PITY_TARGET = {}, {}, {}, {}, {}, {}, {}
local BOX_P1_TXT, BOX_P10_TXT = {}, {}
for _, b in ipairs(Config.BOXES) do
    RATE_TXT[b.id] = {}
    for q = 1, #Config.QUALITIES do RATE_TXT[b.id][q] = (b.rates[q] or 0) .. "%" end
    local c10 = b.cost10 or (b.cost * 10)
    BOX_BTN[b.id] = "单开 ¥" .. b.cost
    BOX_COST[b.id] = tostring(b.cost)
    BOX_COST10[b.id] = tostring(c10)
    BOX_P1_TXT[b.id] = "¥" .. b.cost
    BOX_P10_TXT[b.id] = "¥" .. c10
    BOX_INFO[b.id] = "单开 ¥" .. b.cost .. " · 十连 ¥" .. c10
    LOCK_TXT[b.id] = (b.unlockLv or 1) .. "星解锁"
    PITY_TARGET[b.id] = (b.pityQ == 6) and "孤本" or "签名"
end

local SHELF_TITLE = {}
for i = 1, State.SHELF_COUNT do SHELF_TITLE[i] = "书架 " .. i end

local UP_ICON = {
    shelf = "ic_shelf", shelfCap = "ic_shelf", seat = "ic_seat", menu = "ic_juice",
    cashier = "ic_clerk", barista = "ic_juice", stamina = "ic_speed", sign = "ic_sign",
}
local CUST_PORTRAIT = {
    student   = "char_student",
    worker    = "char_worker",
    bookworm  = "char_worker",
    collector = "char_collector",
}
local UPGRADE_TABS = { "升级", "风格", "扩建", "客流" }
local DOTS = { "读取存档", "读取存档.", "读取存档..", "读取存档..." }
local KEYPAD_KEYS = {
    "A", "B", "C", "D", "E", "F",
    "G", "H", "I", "J", "K", "L",
    "M", "N", "O", "P", "Q", "R",
    "S", "T", "U", "V", "W", "X",
    "Y", "Z", "0", "1", "2", "3",
    "4", "5", "6", "7", "8", "9",
}
local DECOR_PRICE_TXT = {}
for i, th in ipairs(Config.DECOR_THEMES) do
    DECOR_PRICE_TXT[i] = (th.cost > 0) and ("¥" .. th.cost) or "免费"
end
local LV_NAME_TXT, LV_SHORT_TXT = {}, {}
for _, lv in ipairs(Config.LEVELS) do
    LV_NAME_TXT[lv.lv] = lv.lv .. "星 · " .. lv.title
    LV_SHORT_TXT[lv.lv] = lv.lv .. "星"
end

local Q_SHORT = { "盗", "二", "平", "精", "签", "孤" }

local view = {
    ver = -1, lastCoins = -1, lastRep = -1, lastDay = -1,
    coins = "0", rep = "0", day = "第1天",
    lv = 1, lvShort = "1星", lvTitle = "一星街角铺", xpFrac = 0, lvXpStr = "",
    starTitle = "1星 · 一星街角铺", starReady = false,
    starNextTitle = "", starSubStr = "",
    starColStr = "", starColFrac = 0, starColOk = false,
    starDecStr = "", starDecFrac = 0, starDecOk = false,
    starRepStr = "", starRepFrac = 0, starRepOk = false,
    inv = 0, empty = 0, dotShop = false, dotBooks = false, dotOrders = false, dotNotice = false,
    orderCount = 0, upMask = 0, collect = "图鉴 0/120",
    minBoxTxt = "¥40起", canAffordMinBox = false,
}
local seenUpMask = 0
local coinRoll = { cur = 0, target = 0, lastShown = -1, str = "0", bounceT = 0, init = false }

local function UpdateCoinRollStr(v)
    coinRoll.str = Pix.Num(v)
    coinRoll.lastShown = v
end

local function RefreshView()
    local d = State.data
    if view.ver ~= State.version or view.lastCoins ~= d.coins or view.lastRep ~= d.rep or view.lastDay ~= d.day then
        view.ver = State.version
        view.lastCoins = d.coins
        view.lastRep = d.rep
        view.lastDay = d.day
        if not coinRoll.init then
            coinRoll.init = true
            coinRoll.cur = d.coins
            coinRoll.target = d.coins
            UpdateCoinRollStr(d.coins)
        else
            coinRoll.target = d.coins
        end
        view.coins = Pix.Num(d.coins)
        view.rep = tostring(floor(d.rep))
        view.day = "第" .. d.day .. "天"

        local sp = State.StarProgress()
        local lv = sp.curStar
        view.lv = lv
        view.lvShort = LV_SHORT_TXT[lv] or (lv .. "星")
        view.lvTitle = sp.curInfo and sp.curInfo.title or ""
        view.starTitle = LV_NAME_TXT[lv] or view.lvTitle
        view.xpFrac = sp.frac
        view.starReady = sp.ready
        if sp.nextInfo then
            view.starNextTitle = "晋升 " .. (LV_NAME_TXT[sp.nextInfo.lv] or sp.nextInfo.title)
            view.starSubStr = sp.ready and "3项已达标，点击申请升星" or "达标以下3项即可申请升星"
            view.starColStr = "馆藏名著 " .. sp.collect .. "/" .. sp.needCollect
            view.starDecStr = "店铺氛围 " .. sp.decor .. "/" .. sp.needDecor
            view.starRepStr = "顾客口碑 " .. sp.rep .. "/" .. sp.needRep
            view.starColFrac = (sp.needCollect > 0) and min(1, sp.collect / sp.needCollect) or 1
            view.starDecFrac = (sp.needDecor > 0) and min(1, sp.decor / sp.needDecor) or 1
            view.starRepFrac = (sp.needRep > 0) and min(1, sp.rep / sp.needRep) or 1
            view.starColOk = sp.collectOk
            view.starDecOk = sp.decorOk
            view.starRepOk = sp.repOk
            view.lvXpStr = view.starSubStr
        else
            view.starNextTitle = "五星文化地标 · 已满星"
            view.starSubStr = "所有星级权益已全部解锁"
            view.starColStr = "馆藏名著 " .. sp.collect .. " 本"
            view.starDecStr = "店铺氛围 " .. sp.decor .. " 分"
            view.starRepStr = "顾客口碑 " .. sp.rep .. " 分"
            view.starColFrac, view.starDecFrac, view.starRepFrac = 1, 1, 1
            view.starColOk, view.starDecOk, view.starRepOk = true, true, true
            view.lvXpStr = view.starSubStr
        end

        local inv, empty = State.InvTotal(), State.TotalEmptySlots()
        view.inv, view.empty = inv, empty
        view.dotShop = d.coins >= Config.BOXES[1].cost and inv == 0 and empty > 0
        view.dotBooks = inv > 0 and empty > 0
        local oc = 0
        for _, ord in ipairs(d.orders or {}) do
            if State.FindOrderMatch(ord) then oc = oc + 1 end
        end
        view.orderCount = oc
        view.dotOrders = oc > 0
        view.dotNotice = State.HasUnreadNotice()

        local mask = 0
        for i, up in ipairs(Config.UPGRADES) do
            local cost = State.UpgradeCost(up.id)
            if cost and d.coins >= cost then mask = mask | (1 << (i - 1)) end
        end
        for i, z in ipairs(Config.ZONES) do
            if State.CanUnlockZone(z.id) then mask = mask | (1 << (7 + i)) end
        end
        view.upMask = mask
        seenUpMask = seenUpMask & mask
        local n, total = State.CollectionCount()
        view.collect = "图鉴 " .. n .. "/" .. total

        local minCost = Config.BOXES[1].cost
        view.canAffordMinBox = d.coins >= minCost
        view.minBoxTxt = "¥" .. minCost .. "起"
    end
    return view
end

-- ---------------------------------------------------------------------------
-- 存档状态文案（设置页）
-- ---------------------------------------------------------------------------
local saveView = { l1 = "", l2 = "", c1 = TC.textDk, c2 = TC.textDk, init = false }
local SAVE_FIELDS = { "localAt", "localFail", "cloudAt", "cloudFail", "cloudReady", "cloudBusy", "cloudAvailable" }
local function RefreshSaveView()
    local changed = not saveView.init
    for _, f in ipairs(SAVE_FIELDS) do
        if saveView[f] ~= Save[f] then
            saveView[f] = Save[f]
            changed = true
        end
    end
    if not changed then return saveView end
    saveView.init = true
    if Save.localFail then
        saveView.l1, saveView.c1 = "本地 保存失败", TC.wine
    else
        saveView.l1 = "本地 " .. (Save.FormatTime(Save.localAt) or "未保存")
        saveView.c1 = TC.textDk
    end
    if not Save.cloudAvailable then
        saveView.l2, saveView.c2 = "云端 未启用", TC.textSub
    elseif Save.cloudBusy then
        saveView.l2, saveView.c2 = "云端 保存中…", TC.textSub
    elseif Save.cloudFail then
        saveView.l2, saveView.c2 = "云端 保存失败", TC.wine
    else
        saveView.l2 = "云端 " .. (Save.FormatTime(Save.cloudAt) or "未保存")
        saveView.c2 = TC.textDk
    end
    return saveView
end

-- ---------------------------------------------------------------------------
-- toast / 日报横幅 / 屏幕空间飞币粒子池
-- ---------------------------------------------------------------------------
local toast = { text = "", t = 0 }
local banner = { text = "", t = 0, report = nil }
local coinFx = { t = 99, text = "", last = nil }

local MAX_FLY = 12
local flyCoins = {}
for i = 1, MAX_FLY do
    flyCoins[i] = { alive = false, sx = 0, sy = 0, cx = 0, cy = 0, tx = 94, ty = 22, t = 0, dur = 0.5 }
end
local flyCursor = 1

function Hud.FlyCoin(sx, sy)
    local p = flyCoins[flyCursor]
    flyCursor = (flyCursor % MAX_FLY) + 1
    p.alive = true
    p.sx = sx or 180
    p.sy = sy or 320
    p.tx, p.ty = 94, 22
    p.cx = (p.sx + p.tx) * 0.5 + (((flyCursor % 2) == 0) and 32 or -32)
    p.cy = min(p.sy, p.ty) - 44
    p.t = 0
    p.dur = 0.5
end

function Hud.Toast(msg)
    toast.text = msg or ""
    toast.t = 2.2
    print("[Toast] " .. toast.text)
end

function Hud.ShowDayBanner(report)
    if not report then return end
    banner.report = report
    local pctStr = ""
    if report.pct then
        pctStr = (report.pct >= 0) and (" ↑" .. report.pct .. "%") or (" ↓" .. math.abs(report.pct) .. "%")
    end
    local net = report.net or ((report.rev or 0) - (report.spent or 0))
    local netStr = (net >= 0) and ("盈+¥" .. net) or ("亏-¥" .. math.abs(net))
    banner.text = "第" .. report.day .. "天 · 营收¥" .. report.rev .. " · " .. netStr .. pctStr .. "（看日报）"
    banner.nightText = "第" .. report.day .. "天已打烊 · 点此看日报"
    banner.t = Config.REPORT_BANNER_SEC or 3.0
end

local function SaveNow(cloud)
    if cloud then
        Save.SaveCloud(World.InFlightBooks())
        if not Save.cloudReady then Save.SaveLocal(World.InFlightBooks()) end
    else
        Save.SaveLocal(World.InFlightBooks())
    end
end
Hud.SaveNow = SaveNow

-- ---------------------------------------------------------------------------
-- 弹窗框架（EaseOutBack 0.18s 入场，统一木框+飘带）
-- ---------------------------------------------------------------------------
local Modal = UI.Widget:Extend("PixModal")
local cur = nil
local Panels = {}
local actCool = 0
local openAnimT = 0
local modalAlpha = 1

local function EaseOutBack(u)
    if u >= 1 then return 1 end
    local c1, c3 = 1.70158, 2.70158
    local x = u - 1
    return 1 + c3 * x * x * x + c1 * x * x
end

function Modal:Init(props)
    props = props or {}
    props.onPointerDown = function(event, widget)
        widget.down = true
        widget.downX, widget.downY = event and event.x or -1, event and event.y or -1
    end
    props.onPointerUp = function(event, widget) widget.down = false end
    props.onPointerLeave = function(event, widget) widget.down = false end
    UI.Widget.Init(self, props)
    self.hits = {}
    self.nHits = 0
    self.down = false
    self.downX, self.downY = -1, -1
end

function Modal:Render(nvg)
    self.nHits = 0
    if not cur then return end
    local l = self:GetAbsoluteLayout()
    local u = max(0.15, min(1, openAnimT / 0.18))
    modalAlpha = cur.fullScreen and 1 or u
    local p = Panels[cur.kind]
    if p then
        if cur.kind == "outing" then
            local ot = Hud._v22.Outing
            local ev = ot.TodayEvent() or (ot.NextEventInfo() and ot.NextEventInfo().event)
            local bgName = ev and Hud._v22.OUTING_BG[ev.id]
            if bgName then
                local meta = Art.Meta(bgName)
                if meta and meta.w > 0 and meta.h > 0 then
                    nvgSave(nvg)
                    nvgScissor(nvg, l.x, l.y, l.w, l.h)
                    local scBg = max(l.w / meta.w, l.h / meta.h)
                    local bw, bh = meta.w * scBg, meta.h * scBg
                    local bx, by = l.x + (l.w - bw) * 0.5, l.y + (l.h - bh) * 0.5
                    Art.Draw(nvg, bgName, bx, by, bw, bh, u)
                    nvgRestore(nvg)
                end
            end
        end
        if cur.fullScreen then
            p.draw(self, nvg, l)
        else
            local sc = 0.9 + 0.1 * EaseOutBack(u)
            Pix.RectF(nvg, l.x, l.y, l.w, l.h, TC.mask, floor(110 * u))
            local cx, cy = l.x + l.w * 0.5, l.y + l.h * 0.5
            nvgSave(nvg)
            nvgTranslate(nvg, cx, cy)
            nvgScale(nvg, sc, sc)
            nvgTranslate(nvg, -cx, -cy)
            p.draw(self, nvg, l)
            nvgRestore(nvg)
        end
    end
end

local function AddHit(w, kind, i, x, y, hw, hh)
    w.nHits = w.nHits + 1
    local h = w.hits[w.nHits]
    if not h then
        h = {}
        w.hits[w.nHits] = h
    end
    h.kind, h.i, h.x, h.y, h.w, h.h = kind, i, x, y, hw, hh
end

local function In(px, py, x, y, w, h)
    return px >= x and px <= x + w and py >= y and py <= y + h
end

local function SyncPause()
    local needPause = (boxFx_ ~= nil and boxFx_:IsActive())
        or (showcase_ ~= nil and showcase_:IsActive())
        or Save.status ~= "ready"
        or (World.phase == "night" and cur ~= nil)
    World.paused = needPause
end

local function Open(spec)
    cur = spec
    openAnimT = 0
    World.viewingShelfId = (cur and (cur.kind == "shelf" or cur.kind == "restock")) and cur.shelf or nil
    if modal_ then modal_:Show() end
    SyncPause()
end

local function Close(skipReturn)
    if not skipReturn and cur and cur.kind == "reader" then
        local ret = Reader.PopReturnSpec()
        if ret then
            cur = ret
            openAnimT = 0.20
            World.viewingShelfId = (cur and (cur.kind == "shelf" or cur.kind == "restock")) and cur.shelf or nil
            SyncPause()
            return
        end
    else
        Reader.PopReturnSpec()
    end
    cur = nil
    World.viewingShelfId = nil
    if modal_ then modal_:Hide() end
    SyncPause()
end
Hud.CloseModal = Close

local function ModalClick(widget, event)
    if not cur then return end
    local x, y = event.x, event.y
    for k = 1, widget.nHits do
        local h = widget.hits[k]
        if In(x, y, h.x, h.y, h.w, h.h) then
            if h.kind == "close" then
                Audio.Play("click", 0.65)
                Close()
            elseif h.kind ~= "panel" then
                if (h.kind == "ok" or h.kind == "ok1" or h.kind == "ok10" or h.kind == "alt" or h.kind == "deliver") and actCool > 0 then return end
                if h.kind == "ok" or h.kind == "ok1" or h.kind == "ok10" or h.kind == "alt" or h.kind == "deliver" then actCool = 0.25 end
                if cur.kind ~= "reader" then
                    Audio.Play("click", 0.55)
                end
                local p = Panels[cur.kind]
                if p and p.click then p.click(h.kind, h.i) end
            end
            return
        end
    end
    if cur.closable then Close() end
end

-- ---------------------------------------------------------------- 统一模板绘制
local function Frame(w, nvg, l, ph, title, closable)
    local pw = min(l.w - 24, PW_MAX)
    local px = l.x + floor((l.w - pw) / 2)
    local py = l.y + floor((l.h - ph) / 2)
    Theme.Panel(nvg, px, py, pw, ph, modalAlpha)
    Theme.Ribbon(nvg, px + pw * 0.5, py - 14, pw + 16, 36, title, modalAlpha)
    if closable then
        local cx, cy = px + pw - 6, py + 4
        local pressed = w.down and In(w.downX, w.downY, cx - 20, cy - 20, 40, 40)
        Theme.CloseBtn(nvg, cx, cy, 16, pressed, modalAlpha)
        AddHit(w, "close", 0, cx - 22, cy - 22, 44, 44)
    end
    return px, py, pw
end

local function Btn(w, nvg, kind, i, x, y, bw, bh, label, style, iconName)
    local disabled = (style == "disabled")
    local kindCol = (style == "primary" and "orange")
        or (style == "buy" and "green")
        or (style == "info" and "blue")
        or (style == "danger" and "danger")
        or "cream"
    local pressed = w.down and not disabled and In(w.downX, w.downY, x, y, bw, bh)
    Theme.Button(nvg, x, y, bw, bh, kindCol, label, pressed, disabled, iconName, modalAlpha)
    AddHit(w, kind, i, x, y, bw, bh)
end

local function Inset(nvg, x, y, w, h)
    Theme.Inset(nvg, x, y, w, h, modalAlpha)
end

local function Cell(nvg, x, y, w, h, selected)
    Theme.Slot(nvg, x, y, w, h, selected, modalAlpha)
end

local function SubTabs(w, nvg, px, py, pw, tabs, activeIdx, dotIdx)
    local n = #tabs
    local gap = 6
    local tw = floor((pw - 24 - (n - 1) * gap) / n)
    local ty = py + 30
    for i = 1, n do
        local tx = px + 12 + (i - 1) * (tw + gap)
        Theme.TabMark(nvg, tx, ty, tw, 26, tabs[i], i == activeIdx, modalAlpha)
        if dotIdx and dotIdx == i then
            Theme.BadgeRed(nvg, tx + tw - 5, ty + 4, nil, modalAlpha)
        end
        AddHit(w, "tab", i, tx, ty, tw, 26)
    end
end

local function BottomButtons(w, nvg, px, py, pw, ph, leftLabel, leftKind, rightLabel, rightStyle, rightKind, leftStyle)
    local by = py + ph - 58
    local bw1 = floor((pw - 24 - 8) * 0.36)
    local bw2 = pw - 24 - 8 - bw1
    Btn(w, nvg, leftKind or "close", 0, px + 12, by, bw1, 44, leftLabel, leftStyle or "cream")
    Btn(w, nvg, rightKind or "ok", 0, px + 20 + bw1, by, bw2, 44, rightLabel, rightStyle)
end

-- ---------------------------------------------------------------------------
-- 商店（盲盒：竖向卡片 + 4号金 / 5号酒红 + 6色掉率条 + 保底进度）
-- ---------------------------------------------------------------------------
Panels.shop = {}
local shopPityCache = { id = 0, rem = -1, str = "" }
local function ShopPityText(b)
    local rem = State.BoxPityRemaining(b.id) or 0
    if shopPityCache.id ~= b.id or shopPityCache.rem ~= rem then
        shopPityCache.id, shopPityCache.rem = b.id, rem
        if rem <= 1 then
            shopPityCache.str = "下一盒必出" .. PITY_TARGET[b.id]
        else
            shopPityCache.str = "再开 " .. rem .. " 盒必出" .. PITY_TARGET[b.id]
        end
    end
    return shopPityCache.str
end

function Hud.OpenShop()
    Open({ kind = "shop", closable = true, sel = cur and cur.kind == "shop" and cur.sel or 1 })
end

function Panels.shop.draw(w, nvg, l)
    RefreshView()
    local ph = 478
    local px, py, pw = Frame(w, nvg, l, ph, "盲盒进货", true)
    local cw = floor((pw - 24 - 12) / 3)
    local ch = 92
    local gy = py + 34
    for i, b in ipairs(Config.BOXES) do
        local row = (i <= 3) and 0 or 1
        local col = (i <= 3) and (i - 1) or (i - 4)
        local rowCount = (row == 0) and 3 or 2
        local rowW = rowCount * cw + (rowCount - 1) * 6
        local sx0 = px + floor((pw - rowW) / 2)
        local cx = sx0 + col * (cw + 6)
        local cy = gy + row * (ch + 6)
        local sel = cur.sel == i
        local unlocked = State.BoxUnlocked(b.id)
        Cell(nvg, cx, cy, cw, ch, sel)
        if b.id == 4 then
            Pix.RectF(nvg, cx + 3, cy + 3, cw - 6, ch - 6, COL_GOLD_BOX, 36)
        elseif b.id == 5 then
            Pix.RectF(nvg, cx + 3, cy + 3, cw - 6, ch - 6, COL_WINE_BOX, 42)
        end
        local hop = (sel and unlocked) and (sin(hudT * 6) * 1.5) or 0
        local bidArt = (b.id <= 3) and b.id or 3
        Sprites.Box(nvg, cx + floor((cw - 32) / 2), cy + 6 - hop, 2, bidArt, hudT, 0)
        Pix.UiText(nvg, cx + cw * 0.5, cy + 44, b.name, 13, TC.textDk, "center", OPT_CARD_NM)
        if unlocked then
            local afford = State.data.coins >= b.cost
            local tw = Pix.TextWidth(BOX_COST[b.id], 13, true, true) + 18
            local tx = cx + (cw - tw) * 0.5
            Theme.Icon(nvg, "ic_coin", tx + 7, cy + 72, 14)
            Pix.UiText(nvg, tx + 16, cy + 64, BOX_COST[b.id], 13, afford and TC.textMoney or TC.wine, "left", OPT_LB)
        else
            Pix.RectF(nvg, cx + 2, cy + 2, cw - 4, ch - 4, COL_LOCK_OV, 165)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 62, LOCK_TXT[b.id], 12, TC.amberHi, "center", OPT_OUTLINE)
        end
        AddHit(w, "cell", i, cx, cy, cw, ch)
    end

    local b = Config.BOXES[cur.sel] or Config.BOXES[1]
    local dy = gy + 2 * (ch + 6) + 6
    local dw = pw - 24
    Inset(nvg, px + 12, dy, dw, 158)
    Pix.UiText(nvg, px + 22, dy + 8, BOX_INFO[b.id], 13, TC.textDk, "left", OPT_LB)
    if b.pity then
        Pix.UiText(nvg, px + 12 + dw - 10, dy + 9, ShopPityText(b), 12, TC.wine, "right", OPT_RB)
    end

    -- 6 色概率总览横条
    local sbX, sbY, sbW = px + 22, dy + 30, dw - 20
    Pix.RectF(nvg, sbX, sbY, sbW, 10, TC.creamEdge, 220)
    local ox = sbX
    for q = 1, #Config.QUALITIES do
        local rate = b.rates[q] or 0
        if rate > 0 then
            local segW = sbW * (rate / 100)
            Pix.RectF(nvg, ox, sbY, segW, 10, Pix.Q[q])
            ox = ox + segW
        end
    end

    -- 6 档详情条
    local barX = px + 76
    local barW = dw - 76 - 44
    for q, qual in ipairs(Config.QUALITIES) do
        local ry = dy + 47 + (q - 1) * 17.5
        local qc = Pix.Q[q]
        Pix.RectF(nvg, px + 22, ry + 3, 10, 10, qc)
        Pix.UiText(nvg, px + 36, ry + 1, qual.name, 12, TC.textDk, "left", OPT_L)
        Pix.RectF(nvg, barX, ry + 4, barW, 8, TC.creamEdge, 150)
        local r = b.rates[q] or 0
        if r > 0 then Pix.RectF(nvg, barX, ry + 4, barW * (r / 100), 8, qc) end
        Pix.UiText(nvg, px + 12 + dw - 10, ry + 1, RATE_TXT[b.id][q], 12, r > 0 and TC.textDk or TC.textSub, "right", OPT_R)
    end

    -- 底部左右两大按键：单开 / 十连开（大号文字 + 清晰价格）
    local unlocked = State.BoxUnlocked(b.id)
    local c10 = b.cost10 or (b.cost * 10)
    local afford1 = State.data.coins >= b.cost
    local afford10 = State.data.coins >= c10
    local by = py + ph - 66
    local bh = 54
    local bwHalf = floor((pw - 24 - 10) / 2)
    local x1, x2 = px + 12, px + 12 + bwHalf + 10

    Btn(w, nvg, "ok", 0, x1, by, bwHalf, bh, "", (unlocked and afford1) and "primary" or "disabled")
    if unlocked then
        Pix.UiText(nvg, x1 + bwHalf * 0.5, by + 7, "单开", 17, afford1 and TC.textLt or TC.creamDk, "center", OPT_OUTLINE)
        Pix.UiText(nvg, x1 + bwHalf * 0.5, by + 29, BOX_P1_TXT[b.id], 12, afford1 and TC.cream or TC.wine, "center", OPT_OUTLINE)
    else
        Pix.UiText(nvg, x1 + bwHalf * 0.5, by + 16, LOCK_TXT[b.id], 14, TC.creamDk, "center", OPT_CB)
    end

    Btn(w, nvg, "ok10", 0, x2, by, bwHalf, bh, "", (unlocked and afford10) and "buy" or "disabled")
    if unlocked then
        Pix.UiText(nvg, x2 + bwHalf * 0.5, by + 7, "十连开", 17, afford10 and TC.textLt or TC.creamDk, "center", OPT_OUTLINE)
        Pix.UiText(nvg, x2 + bwHalf * 0.5, by + 29, BOX_P10_TXT[b.id], 12, afford10 and TC.amberHi or TC.wine, "center", OPT_OUTLINE)
    else
        Pix.UiText(nvg, x2 + bwHalf * 0.5, by + 16, "暂未解锁", 14, TC.creamDk, "center", OPT_CB)
    end

    AddHit(w, "panel", 0, px, py, pw, ph)
end

local function OpenBox(boxId, pullCount)
    local ok, res = State.OpenBox(boxId, pullCount or 1)
    if not ok then
        Hud.Toast(res)
        return false
    end
    State.AdvanceTutorial(1)
    Close()
    if boxFx_ then boxFx_:Play(boxId, res, nil, Save.prefs.skipBoxAnim == true) end
    SaveNow(false)
    return true
end
Hud.OpenBox = OpenBox

function Panels.shop.click(kind, i)
    if kind == "cell" then
        cur.sel = i
    elseif kind == "ok" or kind == "ok1" or kind == "ok10" then
        local b = Config.BOXES[cur.sel]
        if not State.BoxUnlocked(b.id) then
            Hud.Toast((b.unlockLv or 1) .. "星解锁此盲盒")
            return
        end
        local pullCount = (kind == "ok10") and 10 or 1
        local need = (pullCount == 10) and (b.cost10 or b.cost * 10) or b.cost
        if State.data.coins < need then
            Hud.Toast("金币不足")
            return
        end
        OpenBox(b.id, pullCount)
    end
end

-- ---------------------------------------------------------------------------
-- 书库 / 图鉴 / 委托
-- ---------------------------------------------------------------------------
local detail = { key = nil, ver = -1, l1 = "", l2 = "", tierAuthor = "", qc = TC.textDk, tc = TC.amberDk }
local function Detail(key)
    if key == detail.key and detail.ver == State.version then return detail end
    detail.key, detail.ver = key, State.version
    local title, q, g = State.BookInfo(key)
    if not title then
        detail.l1, detail.l2, detail.tierAuthor, detail.qc, detail.tc = "", "", "", TC.textDk, TC.amberDk
        return detail
    end
    local tr = State.BookTier(title)
    detail.l1 = title.name .. " · " .. q.full
    detail.qc = Pix.Q[q.id]
    detail.tierAuthor = (tr and (tr.short .. " " .. tr.name) or "经典") .. "  " .. (title.author or "佚名")
    detail.tc = tr and tr.color or TC.amberDk
    detail.l2 = g.name .. "  售¥" .. State.BookPrice(key) .. "  借¥" .. State.RentFee(key)
    return detail
end

local pageTxt = { a = -1, b = -1, s = "" }
local function PageTxt(a, b)
    if pageTxt.a ~= a or pageTxt.b ~= b then
        pageTxt.a, pageTxt.b = a, b
        pageTxt.s = a .. "/" .. b
    end
    return pageTxt.s
end

local function BookCell(nvg, x, y, cw, ch, key, n, selected, badgeTxt, badgeBg, stampKind)
    local btxt = badgeTxt or (n and n > 1 and CountTxt(n) or nil)
    LibraryScreen.DrawBookCell(nvg, x, y, cw, ch, key, selected, btxt, badgeBg or TC.woodDk, TC.cream, BOOK_MINI_OPT, stampKind)
end

local function Pager(w, nvg, x, y, page, pages)
    Btn(w, nvg, "prev", 0, x, y, 28, 28, "<", page > 1 and "cream" or "disabled")
    Pix.UiText(nvg, x + 50, y + 6, PageTxt(page, pages), 12, TC.textDk, "center", OPT_C)
    Btn(w, nvg, "next", 0, x + 72, y, 28, 28, ">", page < pages and "cream" or "disabled")
end

-- ---------------------------------------------------------------------------
-- 沉浸式书籍阅读器面板
-- ---------------------------------------------------------------------------
Panels.reader = {}
function Hud.OpenReader(key)
    if not key or not State.BookInfo(key) then return false end
    local ret = (cur and cur.kind ~= "reader") and cur or nil
    if Reader.Open(key, ret) then
        Open({ kind = "reader", closable = true })
        return true
    end
    return false
end

function Panels.reader.draw(w, nvg, l)
    Reader.Draw(w, nvg, l, modalAlpha, Frame, Btn, AddHit)
end

function Panels.reader.click(kind, i)
    Reader.Click(kind, i)
    if cur and cur.kind == "reader" then
        local isFull = Reader.IsFullscreen()
        cur.fullScreen = isFull
        cur.closable = not isFull
    end
end

Panels.books = {}
local libHooks = nil
local function EnsureLibHooks()
    if not libHooks then
        libHooks = {
            openReader = function(k) Hud.OpenReader(k) end,
            openShelf = function(id) Hud.OpenShelf(id) end,
            openShop = function() Hud.OpenShop() end,
            goStock = function() World.GoStock() end,
            closeAll = function() Close(true) end,
            toast = function(msg) Hud.Toast(msg) end,
            flyCoin = function(x, y) Hud.FlyCoin(x, y) end,
            saveNow = function(c) SaveNow(c) end,
        }
    end
    return libHooks
end

function Hud.OpenBooks()
    Open({ kind = "books", fullScreen = true, closable = true, tab = 1, filter = "all", logFilter = "all", genre = 0, compMode = 1, sel = 1, page = 1 })
end

function Hud.OpenOrders()
    Open({ kind = "books", fullScreen = true, closable = true, tab = 4, filter = "all", logFilter = "all", genre = 0, compMode = 1, sel = 1, page = 1 })
end

Panels.mall = {}
local mallHooks = nil
local function EnsureMallHooks()
    if not mallHooks then
        mallHooks = {
            toast = function(msg) Hud.Toast(msg) end,
            save = function() SaveNow(false) end,
            close = function() Close() end,
            openReader = function(k) Hud.OpenReader(k) end,
            openOuting = function() Hud.OpenOuting() end,
            openTrophy = function(i) Hud.OpenTrophy(i) end,
            openMerch = function(i) Hud.OpenMerch(i) end,
            openSalon = function() Hud.OpenSalon() end,
            openNickname = function() Hud.OpenNickname() end,
        }
    end
    return mallHooks
end

Panels.cabinet = {}
function Hud.OpenCabinet(i)
    Open({ kind = "cabinet", closable = true, cabinet = i or 1, sel = 1, pickMode = false, pickPage = 1 })
    print("[Hud] 打开展柜 " .. (i or 1))
end

function Panels.cabinet.draw(w, nvg, l)
    CabinetModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end

function Panels.cabinet.click(kind, idx)
    CabinetModal.Click(kind, idx, cur, EnsureMallHooks())
end

Panels.event = {}

function Hud.OpenEvent()
    if Events.Count() <= 0 then
        Hud.Toast("当前暂无突发事件")
        return false
    end
    Open({ kind = "event", closable = true })
    return true
end

function Panels.event.draw(w, nvg, l)
    EventModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end

function Panels.event.click(kind, idx)
    EventModal.Click(kind, idx, cur, EnsureMallHooks())
end

function Hud.OpenMall()
    State.EnsureMall()
    Open({ kind = "mall", closable = true, sel = 1 })
end

function Panels.mall.draw(w, nvg, l)
    MallModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end

function Panels.mall.click(kind, idx)
    MallModal.Click(kind, idx, cur, EnsureMallHooks())
end

Panels.outing = {}
function Hud.OpenOuting()
    Open({ kind = "outing", closable = true })
end
function Panels.outing.draw(w, nvg, l)
    Hud._v22.OutingM.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end
function Panels.outing.click(kind, idx)
    Hud._v22.OutingM.Click(kind, idx, cur, EnsureMallHooks())
end

Panels.salon = {}
function Hud.OpenSalon()
    Open({ kind = "salon", closable = true, sel = Hud._v22.Salon.BestGenreId() })
end
function Panels.salon.draw(w, nvg, l)
    Hud._v22.SalonM.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end
function Panels.salon.click(kind, idx)
    Hud._v22.SalonM.Click(kind, idx, cur, EnsureMallHooks())
end

Panels.trophy = {}
function Hud.OpenTrophy(i)
    Open({ kind = "trophy", closable = true, trophyCase = i or 1, sel = 1, page = 1 })
end
function Panels.trophy.draw(w, nvg, l)
    Hud._v22.TrophyM.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end
function Panels.trophy.click(kind, idx)
    Hud._v22.TrophyM.Click(kind, idx, cur, EnsureMallHooks())
end

Panels.merch = {}
function Hud.OpenMerch(i)
    Open({ kind = "merch", closable = true, merchRack = i or 1, sel = 1, invPage = 1, colMode = false })
end
function Panels.merch.draw(w, nvg, l)
    Hud._v22.MerchM.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end
function Panels.merch.click(kind, idx)
    Hud._v22.MerchM.Click(kind, idx, cur, EnsureMallHooks())
end

Panels.nickname = {}
function Hud.OpenNickname()
    Open({ kind = "nickname", closable = true })
end
function Panels.nickname.draw(w, nvg, l)
    local ph = 392
    local px, py, pw = Frame(w, nvg, l, ph, "店名与参赛昵称", true)
    Inset(nvg, px + 12, py + 34, pw - 24, 58)
    Pix.UiText(nvg, px + 22, py + 44, Hud._v22.GetNickLine(), 14, TC.woodDk, "left", OPT_LB)
    local tapLine, hasTap = Hud._v22.GetTapSyncLine()
    Pix.UiText(nvg, px + 22, py + 68, tapLine, 11.5, hasTap and TC.greenDk or TC.textSub, "left", OPT_L)

    local gy = py + 102
    Inset(nvg, px + 12, gy, pw - 24, 214)
    Pix.UiText(nvg, px + 22, gy + 10, "选用书香雅号（即时生效）", 12, TC.amberDk, "left", OPT_LB)
    local presets = Hud._v22.OutingData.NICK_PRESETS
    local cw = floor((pw - 44 - 12) / 3)
    local curNk = State.PlayerNickname()
    for i = 1, 12 do
        local name = presets[i]
        if name then
            local col = (i - 1) % 3
            local row = (i - 1) // 3
            local bx = px + 20 + col * (cw + 6)
            local by = gy + 34 + row * 43
            Btn(w, nvg, "npick", i, bx, by, cw, 35, name, (curNk == name) and "buy" or "cream")
        end
    end

    local by = py + ph - 54
    if hasTap then
        local bw = floor((pw - 32) / 2)
        Btn(w, nvg, "nusetap", 0, px + 12, by, bw, 42, "恢复Tap昵称", "info")
        Btn(w, nvg, "close", 0, px + 20 + bw, by, pw - 32 - bw, 42, "完成", "primary")
    else
        Btn(w, nvg, "close", 0, px + 12, by, pw - 24, 42, "确定", "primary")
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end
function Panels.nickname.click(kind, idx)
    if kind == "npick" then
        local name = Hud._v22.OutingData.NICK_PRESETS[idx]
        if name then
            State.SetPlayerNickname(name)
            Hud.Toast("已改名为：" .. name)
            SaveNow(false)
        end
    elseif kind == "nusetap" then
        State.SetPlayerNickname("")
        Hud.Toast("已恢复 TapTap 昵称")
        SaveNow(false)
    end
end

function Panels.books.draw(w, nvg, l)
    local v = RefreshView()
    LibraryScreen.Draw(w, nvg, l, cur, v.dotOrders, modalAlpha, Btn, AddHit)
end

function Panels.books.click(kind, i)
    LibraryScreen.Click(kind, i, cur, EnsureLibHooks())
end

-- ---------------------------------------------------------------------------
-- 书架面板（专注 C 位大图书架展示 + 独立分页补货入口 · 零堆分配）
-- ---------------------------------------------------------------------------
Panels.shelf = {}
Panels.restock = {}
do
local MODE_BTN_TXT = { high = "高价优先", balanced = "品质均衡", manual = "手动整理" }
local PLANK_TOP = { 166, 112, 68 }
local PLANK_BOT = { 116, 74, 42 }
local PLANK_SHD = { 36, 22, 14 }
local emptyTxt = { ver = -1, i = 0, s = "", upLbl = "", upStyle = "disabled" }
local shelfDet = {
    ver = -1, i = 0, zone = "", sel = 0,
    key = nil, l1 = "", l2 = "", l1Col = TC.textDk, l2Col = TC.textSub,
    action = "去补货", can = false,
}
local restockHooks = nil

local function ShelfSlotSelectedObj(i)
    local k = State.ShelfSlot(i, cur.sel)
    if k ~= "" then return "active", k, nil end
    local mk = State.ShelfMark(i, cur.sel)
    if mk then return mk.status, mk.key, mk end
    return "blank", nil, nil
end

local function RefreshShelfDetail(i)
    if shelfDet.ver == State.version and shelfDet.i == i
        and shelfDet.zone == cur.zone and shelfDet.sel == cur.sel then
        return shelfDet
    end
    shelfDet.ver, shelfDet.i = State.version, i
    shelfDet.zone, shelfDet.sel = cur.zone, cur.sel

    local kind, key, mk = ShelfSlotSelectedObj(i)
    shelfDet.key = key
    if not key then
        shelfDet.l1 = "点击空位直接选书上架，或点左下「库存补货」"
        shelfDet.l2 = "当前空位可直接从库存挑书放入"
        shelfDet.l1Col, shelfDet.l2Col = TC.textSub, TC.textSub
        shelfDet.action = "去补货"
        shelfDet.can = State.InvTotal() > 0 and State.ShelfEmptyCount(i) > 0
        return shelfDet
    end

    local d = Detail(key)
    if kind == "active" then
        shelfDet.l1, shelfDet.l2 = d.l1, d.l2
        shelfDet.l1Col, shelfDet.l2Col = d.qc, TC.textDk
        shelfDet.action = "下架"
        shelfDet.can = not World.IsReserved(i, cur.sel)
    elseif kind == "rented" and mk then
        local due = mk.dueDay or (State.data.day + 1)
        local rem = max(1, due - State.data.day)
        shelfDet.l1 = d.l1 .. "（已借走）"
        shelfDet.l2 = (mk.who or "读者") .. " · 第" .. due .. "天归还（余" .. rem .. "天）"
        shelfDet.l1Col, shelfDet.l2Col = TC.blueDk, TC.woodDk
        shelfDet.action, shelfDet.can = "已借走", false
    elseif kind == "sold" and mk then
        shelfDet.l1 = d.l1 .. "（已买走）"
        shelfDet.l2 = "今日 " .. (mk.who or "顾客") .. " ¥" .. (mk.price or 0) .. " 购走 · 隔夜清除"
        shelfDet.l1Col, shelfDet.l2Col = TC.wine, TC.textSub
        shelfDet.action, shelfDet.can = "已买走", false
    elseif kind == "holding" then
        shelfDet.l1 = d.l1 .. "（结账中）"
        shelfDet.l2 = "顾客正携书前往收银台办理"
        shelfDet.l1Col, shelfDet.l2Col = TC.amberDk, TC.textSub
        shelfDet.action, shelfDet.can = "结账中", false
    end
    return shelfDet
end

function Hud.OpenShelf(i)
    State.AdvanceTutorial(2)
    Open({ kind = "shelf", closable = true, shelf = i, zone = "slot", sel = 1 })
    print("[Hud] 打开书架 " .. i)
end

local function StockFx(i, n)
    local s = Map.shelves[i]
    if s and n > 0 then
        World.Emit("stock", s.c + 1, s.r + 0.6, n)
        Audio.Play("page", 0.7)
    end
end

function Hud.OpenRestock(i, targetSlot)
    Open({
        kind = "restock", closable = true, shelf = i, target = targetSlot,
        genre = 0, qFilter = 0, sort = "priceDesc", page = 1, sel = 1,
    })
end

local function EnsureRestockHooks()
    if not restockHooks then
        restockHooks = {
            openShelf = function(id) Hud.OpenShelf(id) end,
            stockFx   = function(id, n) StockFx(id, n) end,
            toast     = function(msg) Hud.Toast(msg) end,
            saveNow   = function(c) SaveNow(c) end,
        }
    end
    return restockHooks
end

function Panels.restock.draw(w, nvg, l)
    RestockModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
end

function Panels.restock.click(kind, idx)
    RestockModal.Click(kind, idx, cur, EnsureRestockHooks())
end

local function DrawShelfPlankLocal(nvg, x, y, w)
    local a = floor(220 * modalAlpha + 0.5)
    Pix.RectF(nvg, x, y, w, 3, PLANK_TOP, a)
    Pix.RectF(nvg, x, y + 3, w, 2, PLANK_BOT, a)
    Pix.RectF(nvg, x + 2, y + 5, w - 4, 2, PLANK_SHD, floor(48 * modalAlpha))
end

function Panels.shelf.draw(w, nvg, l)
    local i = cur.shelf
    local cap = State.ShelfCapacity()
    local slotRows = (cap + 3) // 4
    local syOffset = 54
    local botReserve = 128

    local pwPre = min(l.w - 24, PW_MAX)
    local padX = 10
    local innerW = pwPre - padX * 2
    local colGap = 4
    local rowGap = 6
    local cw = floor((innerW - colGap * 3) / 4)
    local maxGridH = max(112, l.h - 48 - syOffset - botReserve)
    local chSlot = min(116, max(70, min(floor((cw - 4) / 0.75 + 4), floor((maxGridH - (slotRows - 1) * rowGap) / slotRows))))
    local slotBlockH = slotRows * chSlot + (slotRows - 1) * rowGap
    local ph = syOffset + slotBlockH + botReserve
    local px, py, pw = Frame(w, nvg, l, ph, SHELF_TITLE[i] or "书架", true)

    if emptyTxt.ver ~= State.version or emptyTxt.i ~= i then
        emptyTxt.ver, emptyTxt.i = State.version, i
        local emp = State.ShelfEmptyCount(i)
        emptyTxt.s = "容量 " .. (cap - emp) .. "/" .. cap .. " · 空位 " .. emp
        local nextCost = State.UpgradeCost("shelfCap")
        local caps = Config.SHELF_CAPS or { 4, 6, 8, 12 }
        local nextCap = caps[State.Level("shelfCap") + 2]
        if nextCost and nextCap then
            emptyTxt.upLbl = "扩容" .. nextCap .. "本 ¥" .. nextCost
            emptyTxt.upStyle = (State.data.coins >= nextCost) and "buy" or "disabled"
        else
            emptyTxt.upLbl = "已满级" .. cap .. "本"
            emptyTxt.upStyle = "disabled"
        end
    end
    Pix.UiText(nvg, px + 12, py + 30, emptyTxt.s, 11.5, TC.amberDk, "left", OPT_LB)
    local mode = State.ShelfMode(i)
    local modeTxt = MODE_BTN_TXT[mode] or "高价优先"
    Btn(w, nvg, "mode", 0, px + pw - 200, py + 25, 86, 23, modeTxt, State.StoreLevel() >= 2 and "info" or "disabled")
    Btn(w, nvg, "upshelf", 0, px + pw - 110, py + 25, 100, 23, emptyTxt.upLbl, emptyTxt.upStyle)

    local sy = py + syOffset
    Inset(nvg, px + 8, sy - 4, pw - 16, slotBlockH + 10)
    if cur.zone == "slot" and cur.sel > cap then cur.sel = 1 end
    for row = 0, slotRows - 1 do
        DrawShelfPlankLocal(nvg, px + 12, sy + row * (chSlot + rowGap) + chSlot - 2, pw - 24)
    end
    for s = 1, cap do
        local col = (s - 1) % 4
        local row = (s - 1) // 4
        local cx = px + padX + col * (cw + colGap)
        local cy = sy + row * (chSlot + rowGap)
        local key = State.ShelfSlot(i, s)
        local mk = (key == "") and State.ShelfMark(i, s) or nil
        local showKey = (key ~= "" and key) or (mk and mk.key or nil)
        local selected = (cur.zone == "slot" and cur.sel == s)
        local resv = key ~= "" and World.IsReserved(i, s)
        BookCell(nvg, cx, cy, cw, chSlot, showKey, nil, selected, resv and "有人要" or nil, TC.mask, mk and mk.status or nil)
        if not showKey then
            Pix.UiText(nvg, cx + cw * 0.5, cy + floor(chSlot * 0.5 - 9), "+", 17, TC.textSub, "center", OPT_CB)
        end
        AddHit(w, "slot", s, cx, cy, cw, chSlot)
    end

    local dy = sy + slotBlockH + 12
    Inset(nvg, px + 10, dy, pw - 20, 56)
    local det = RefreshShelfDetail(i)
    Pix.UiText(nvg, px + 20, dy + 8, det.l1, 13, det.l1Col, "left", OPT_LB)
    if det.l2 ~= "" then
        Pix.UiText(nvg, px + 20, dy + 31, det.l2, 11.5, det.l2Col, "left", OPT_L)
    end

    local by = py + ph - 54
    local bw1, bw2 = 96, 76
    local bw3 = pw - 20 - 12 - bw1 - bw2
    local hasStock = State.InvTotal() > 0 and State.ShelfEmptyCount(i) > 0
    Btn(w, nvg, "stock", 0, px + 10, by, bw1, 44, "库存补货", hasStock and "primary" or "cream")
    Btn(w, nvg, "read",  0, px + 16 + bw1, by, bw2, 44, "翻阅", det.key and "info" or "disabled")
    Btn(w, nvg, "ok",    0, px + 22 + bw1 + bw2, by, bw3, 44, det.action, det.can and ((det.action == "去补货") and "buy" or "primary") or "disabled")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.shelf.click(kind, idx)
    local i = cur.shelf
    if kind == "slot" then
        if State.ShelfSlot(i, idx) == "" and not State.ShelfMark(i, idx) then
            Hud.OpenRestock(i, idx)
        else
            cur.zone, cur.sel = "slot", idx
        end
    elseif kind == "stock" then
        Hud.OpenRestock(i, nil)
    elseif kind == "read" then
        local _, key = ShelfSlotSelectedObj(i)
        if key then
            Hud.OpenReader(key)
        else
            Hud.Toast("先点选一本有书的格子")
        end
    elseif kind == "upshelf" then
        local ok, msg = State.BuyUpgrade("shelfCap")
        if ok then
            Audio.Play("order", 0.85)
            Hud.Toast("书架扩容成功！单架容量 " .. State.ShelfCapacity() .. " 本")
            SaveNow(false)
        else
            Hud.Toast(msg or "已满级")
        end
    elseif kind == "mode" then
        local curM = State.ShelfMode(i)
        local nxt = (curM == "high") and "balanced" or ((curM == "balanced") and "manual" or "high")
        local ok, msg = State.SetShelfMode(i, nxt)
        if ok then
            Hud.Toast("陈列模式：" .. (Config.SHELF_MODE_NAMES[nxt] or nxt))
        else
            Hud.Toast(msg)
        end
    elseif kind == "ok" then
        if cur.zone == "slot" then
            if World.IsReserved(i, cur.sel) then
                Hud.Toast("顾客正要拿这本")
                return
            end
            if State.ShelfSlot(i, cur.sel) ~= "" then
                State.TakeDown(i, cur.sel)
            elseif not State.ShelfMark(i, cur.sel) then
                Hud.OpenRestock(i, cur.sel)
            end
        end
    end
end
end

-- ---------------------------------------------------------------------------
-- 升级 / 装修 / 扩建
-- ---------------------------------------------------------------------------
Panels.upgrade = {}
local upView = { ver = -1, sel = 0, lv = {}, l1 = "", l2 = "", btn = "", style = "disabled", leftLbl = "关闭", leftKind = "close", leftStyle = "cream" }
local decView = { ver = -1, sel = 0, status = {}, statusCol = {}, btn = "", style = "disabled", l1 = "", l2 = "" }
local zoneView = { ver = -1, sel = 0, status = {}, statusCol = {}, btn = "", style = "disabled", l1 = "", l2 = "" }

function Hud.OpenUpgrade(tabIdx, zoneSel)
    Open({ kind = "upgrade", closable = true, tab = tabIdx or 1, sel = 1, decSel = 1, zoneSel = zoneSel or 2 })
    seenUpMask = RefreshView().upMask
end

function Hud.OpenZone(zoneId)
    local zIdx, zObj = 2, Config.ZONES[2]
    for i, z in ipairs(Config.ZONES) do
        if z.id == zoneId then zIdx, zObj = i, z break end
    end
    if State.CanUnlockZone(zoneId) then
        Hud.Confirm("扩建 · " .. zObj.name, zObj.desc .. "（¥" .. zObj.cost .. "）", "扩建 ¥" .. zObj.cost, false, function()
            local ok, msgOrZ = State.UnlockZone(zoneId)
            if ok then
                Audio.Play("expand", 0.85)
                Hud.Toast("扩建完成：" .. zObj.name)
                SaveNow(false)
                if Hud.onZoneUnlocked then Hud.onZoneUnlocked(zoneId) end
            else
                Hud.Toast(msgOrZ)
            end
        end)
    else
        Hud.OpenUpgrade(3, zIdx)
    end
end

local function RefreshUp(sel)
    if upView.ver == State.version and upView.sel == sel then return upView end
    upView.ver, upView.sel = State.version, sel
    for i, up in ipairs(Config.UPGRADES) do
        local lv = State.Level(up.id)
        if up.id == "cashier" or up.id == "barista" then
            if lv == 0 then
                upView.lv[i] = "未雇(自做)"
            else
                local on = (up.id == "cashier") and State.CashierOnDuty() or State.BaristaOnDuty()
                upView.lv[i] = on and ((lv >= #up.costs) and "值班·满级" or ("值班 " .. lv .. "/" .. #up.costs)) or "休息(自做)"
            end
        else
            if up.id == "shelfCap" then
                local caps = Config.SHELF_CAPS or { 4, 6, 8, 12 }
                local curCap = caps[lv + 1] or caps[#caps]
                upView.lv[i] = (lv >= #up.costs) and (curCap .. "本·满") or (curCap .. "本 Lv" .. lv .. "/" .. #up.costs)
            else
                upView.lv[i] = (lv >= #up.costs) and "满级" or ("Lv" .. lv .. "/" .. #up.costs)
            end
        end
    end
    local up = Config.UPGRADES[sel]
    local lv = State.Level(up.id)
    local cost = State.UpgradeCost(up.id)
    local isStaff = (up.id == "cashier" or up.id == "barista")
    upView.l1 = up.desc
    if isStaff then
        local on = (lv >= 1) and ((up.id == "cashier") and State.CashierOnDuty() or State.BaristaOnDuty())
        if lv == 0 then
            upView.l2 = "当前：自己点选服务 · 雇佣后全自动"
            upView.leftLbl, upView.leftKind, upView.leftStyle = "关闭", "close", "cream"
            if State.data.coins >= cost then
                upView.btn, upView.style = "招聘 ¥" .. cost, "buy"
            else
                upView.btn, upView.style = "差 ¥" .. (cost - State.data.coins), "disabled"
            end
        else
            upView.leftLbl = on and "改自己做" or "恢复值班"
            upView.leftKind = "duty"
            upView.leftStyle = on and "info" or "buy"
            local modeTxt = on and "值班中 · " or "自己做中 · "
            if cost then
                upView.l2 = modeTxt .. "Lv" .. lv .. " → Lv" .. (lv + 1)
                if State.data.coins >= cost then
                    upView.btn, upView.style = "升级 ¥" .. cost, "buy"
                else
                    upView.btn, upView.style = "差 ¥" .. (cost - State.data.coins), "disabled"
                end
            else
                upView.l2 = on and "满级 · 自动值班中" or "满级 · 当前自己做"
                upView.btn, upView.style = "已满级", "disabled"
            end
        end
    else
        upView.leftLbl, upView.leftKind, upView.leftStyle = "关闭", "close", "cream"
        if cost then
            if up.id == "shelfCap" then
                local caps = Config.SHELF_CAPS or { 4, 6, 8, 12 }
                upView.l2 = "当前每架 " .. (caps[lv + 1] or 4) .. " 本 → 升级后 " .. (caps[lv + 2] or 12) .. " 本"
            else
                upView.l2 = "Lv" .. lv .. " → Lv" .. (lv + 1)
            end
            if State.data.coins >= cost then
                upView.btn, upView.style = "升级 ¥" .. cost, "buy"
            else
                upView.btn, upView.style = "差 ¥" .. (cost - State.data.coins), "disabled"
            end
        else
            upView.l2 = "已满级"
            upView.btn, upView.style = "已满级", "disabled"
        end
    end
    return upView
end

local function RefreshDecor(sel)
    if decView.ver == State.version and decView.sel == sel then return decView end
    decView.ver, decView.sel = State.version, sel
    local activeId = State.ActiveDecor().id
    local coins = State.data.coins
    for i, th in ipairs(Config.DECOR_THEMES) do
        if th.id == activeId then
            decView.status[i], decView.statusCol[i] = "使用中", TC.amberDk
        elseif State.DecorOwned(th.id) then
            decView.status[i], decView.statusCol[i] = "已拥有", TC.greenDk
        else
            decView.status[i] = DECOR_PRICE_TXT[i]
            decView.statusCol[i] = (coins >= th.cost) and TC.textMoney or TC.wine
        end
    end
    local th = Config.DECOR_THEMES[sel] or Config.DECOR_THEMES[1]
    decView.l1 = th.desc
    decView.l2 = th.buffDesc
    if th.id == activeId then
        decView.btn, decView.style = "使用中", "disabled"
    elseif State.DecorOwned(th.id) then
        decView.btn, decView.style = "换装", "primary"
    elseif coins >= th.cost then
        decView.btn, decView.style = "解锁 ¥" .. th.cost, "buy"
    else
        decView.btn, decView.style = "差 ¥" .. (th.cost - coins), "disabled"
    end
    return decView
end

local function RefreshZone(sel)
    if zoneView.ver == State.version and zoneView.sel == sel then return zoneView end
    zoneView.ver, zoneView.sel = State.version, sel
    local coins = State.data.coins
    for i, z in ipairs(Config.ZONES) do
        if State.ZoneUnlocked(z.id) then
            zoneView.status[i], zoneView.statusCol[i] = "已开放", TC.greenDk
        else
            zoneView.status[i] = "¥" .. z.cost
            zoneView.statusCol[i] = (coins >= z.cost) and TC.textMoney or TC.wine
        end
    end
    local z = Config.ZONES[sel] or Config.ZONES[1]
    zoneView.l1 = z.desc
    local canSeq, seqMsg = State.CanUnlockZone(z.id)
    if State.ZoneUnlocked(z.id) then
        zoneView.l2 = "已纳入自由营业场地 · 家具上限 +" .. (z.furnCap or 8)
        zoneView.btn, zoneView.style = "已开放", "disabled"
    elseif canSeq then
        zoneView.l2 = "可立即施工扩建 · 原有布局完整保留"
        zoneView.btn, zoneView.style = "扩建 ¥" .. z.cost, "buy"
    elseif coins < z.cost then
        zoneView.l2 = "需 ¥" .. z.cost .. " · 家具上限 +" .. (z.furnCap or 8)
        zoneView.btn, zoneView.style = "差 ¥" .. (z.cost - coins), "disabled"
    else
        zoneView.l2 = seqMsg or "需按阶段顺序逐级扩建"
        zoneView.btn, zoneView.style = "需先扩上一阶", "disabled"
    end
    return zoneView
end

function Panels.upgrade.draw(w, nvg, l)
    local v = RefreshView()
    local ph = 424
    local px, py, pw = Frame(w, nvg, l, ph, "店铺经营", true)
    SubTabs(w, nvg, px, py, pw, UPGRADE_TABS, cur.tab)

    if cur.tab == 1 then
        local u = RefreshUp(cur.sel)
        local cw = floor((pw - 24 - 12) / 3)
        local ch = 88
        local gy = py + 66
        for i, up in ipairs(Config.UPGRADES) do
            local row = (i <= 3) and 0 or 1
            local col = (i <= 3) and (i - 1) or (i - 4)
            local count = (row == 0) and 3 or (#Config.UPGRADES - 3)
            local rowW = count * cw + (count - 1) * 6
            local sx0 = px + floor((pw - rowW) / 2)
            local cx, cy = sx0 + col * (cw + 6), gy + row * (ch + 6)
            Cell(nvg, cx, cy, cw, ch, cur.sel == i)
            Theme.Icon(nvg, UP_ICON[up.id] or "ic_upgrade", cx + cw * 0.5, cy + 24, 26)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 44, up.name, 13, TC.textDk, "center", OPT_CARD_NM)
            local maxed = State.UpgradeCost(up.id) == nil
            Pix.UiText(nvg, cx + cw * 0.5, cy + 64, u.lv[i], 12, maxed and TC.amberDk or TC.textSub, "center", OPT_C)
            if (v.upMask >> (i - 1)) & 1 == 1 then Theme.BadgeRed(nvg, cx + cw - 8, cy + 8, nil, modalAlpha) end
            AddHit(w, "cell", i, cx, cy, cw, ch)
        end
        local dy = gy + 2 * (ch + 6) + 6
        Inset(nvg, px + 12, dy, pw - 24, 62)
        Pix.UiText(nvg, px + 22, dy + 10, u.l1, 13, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, dy + 34, u.l2, 12, TC.amberDk, "left", OPT_L)
        BottomButtons(w, nvg, px, py, pw, ph, u.leftLbl, u.leftKind, u.btn, u.style, "ok", u.leftStyle)
    elseif cur.tab == 2 then
        local dv = RefreshDecor(cur.decSel)
        local cw = floor((pw - 24 - 6) / 2)
        local ch = 90
        local gy = py + 66
        for i, th in ipairs(Config.DECOR_THEMES) do
            local col, row = (i - 1) % 2, (i - 1) // 2
            local cx, cy = px + 12 + col * (cw + 6), gy + row * (ch + 6)
            Cell(nvg, cx, cy, cw, ch, cur.decSel == i)
            local sx0 = cx + floor((cw - 88) / 2)
            Pix.RectF(nvg, sx0, cy + 12, 88, 22, TC.woodDk)
            Pix.RectF(nvg, sx0 + 2, cy + 14, 21, 18, th.wall)
            Pix.RectF(nvg, sx0 + 23, cy + 14, 21, 18, th.floorA)
            Pix.RectF(nvg, sx0 + 44, cy + 14, 21, 18, th.rug)
            Pix.RectF(nvg, sx0 + 65, cy + 14, 21, 18, th.bulb)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 42, th.name, 13, TC.textDk, "center", OPT_CARD_NM)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 64, dv.status[i], 12, dv.statusCol[i], "center", OPT_CB)
            AddHit(w, "cell", i, cx, cy, cw, ch)
        end
        local dy = gy + 2 * (ch + 6) + 4
        Inset(nvg, px + 12, dy, pw - 24, 62)
        Pix.UiText(nvg, px + 22, dy + 10, dv.l1, 13, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, dy + 34, dv.l2, 12, TC.amberDk, "left", OPT_L)
        BottomButtons(w, nvg, px, py, pw, ph, "关闭", "close", dv.btn, dv.style, "ok")
    elseif cur.tab == 3 then
        local zv = RefreshZone(cur.zoneSel or 2)
        local cw = floor((pw - 24 - 6) / 2)
        local ch = 90
        local gy = py + 66
        for i, z in ipairs(Config.ZONES) do
            local col, row = (i - 1) % 2, (i - 1) // 2
            local cx, cy = px + 12 + col * (cw + 6), gy + row * (ch + 6)
            Cell(nvg, cx, cy, cw, ch, cur.zoneSel == i)
            Theme.Icon(nvg, State.ZoneUnlocked(z.id) and "ic_star" or "ic_expand", cx + cw * 0.5, cy + 24, 26)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 44, z.name, 13, TC.textDk, "center", OPT_CARD_NM)
            Pix.UiText(nvg, cx + cw * 0.5, cy + 64, zv.status[i], 12, zv.statusCol[i], "center", OPT_CB)
            AddHit(w, "cell", i, cx, cy, cw, ch)
        end
        local dy = gy + 2 * (ch + 6) + 4
        Inset(nvg, px + 12, dy, pw - 24, 62)
        Pix.UiText(nvg, px + 22, dy + 10, zv.l1, 13, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, dy + 34, zv.l2, 12, TC.amberDk, "left", OPT_L)
        BottomButtons(w, nvg, px, py, pw, ph, "关闭", "close", zv.btn, zv.style, "ok")
    else
        OpsModal.Draw(w, nvg, px, py, pw, ph, modalAlpha, Inset, Btn, AddHit)
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.upgrade.click(kind, i)
    if kind == "tab" then
        cur.tab = i
    elseif cur.tab == 4 then
        OpsModal.Click(kind, i, EnsureMallHooks())
    elseif kind == "cell" then
        if cur.tab == 1 then cur.sel = i
        elseif cur.tab == 2 then cur.decSel = i
        else cur.zoneSel = i end
    elseif kind == "duty" then
        if cur.tab == 1 then
            local up = Config.UPGRADES[cur.sel]
            local ok, on = State.ToggleStaffDuty(up.id)
            if ok then
                Audio.Play("click", 0.7)
                Hud.Toast(on and (up.name .. " 已恢复值班") or (up.name .. " 已切为自己做"))
                SaveNow(false)
            else
                Hud.Toast(on)
            end
        end
    elseif kind == "ok" then
        if cur.tab == 1 then
            local up = Config.UPGRADES[cur.sel]
            local ok, msg = State.BuyUpgrade(up.id)
            if ok then
                Audio.Play("order", 0.8)
                local hired = (up.id == "cashier" or up.id == "barista") and State.Level(up.id) == 1
                Hud.Toast(hired and ("已招聘 " .. up.name) or (up.name .. " 升级成功"))
                seenUpMask = RefreshView().upMask
                SaveNow(false)
            else
                Hud.Toast(msg)
            end
        elseif cur.tab == 2 then
            local th = Config.DECOR_THEMES[cur.decSel]
            local ok, msg = State.BuyOrEquipDecor(th.id)
            if ok then
                Audio.Play("order", 0.8)
                Hud.Toast(msg)
                SaveNow(false)
            else
                Hud.Toast(msg)
            end
        else
            local z = Config.ZONES[cur.zoneSel or 2]
            local ok, msgOrZ = State.UnlockZone(z.id)
            if ok then
                Audio.Play("expand", 0.85)
                Hud.Toast("扩建完成：" .. z.name)
                SaveNow(false)
                if Hud.onZoneUnlocked then Hud.onZoneUnlocked(z.id) end
            else
                Hud.Toast(msgOrZ)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- 新面板：书店星级评定（点击左上星级徽章打开，三项达标后主动升星）
-- ---------------------------------------------------------------------------
Panels.level = {}

function Hud.OpenLevel()
    Open({ kind = "level", closable = true })
end

local function DrawStarBar(nvg, x, y, w, label, frac, met)
    Pix.UiText(nvg, x, y + 1, label, 12, met and TC.greenDk or TC.textDk, "left", OPT_LB)
    Pix.UiText(nvg, x + w, y + 1, met and "已达标" or "待提升", 11, met and TC.greenDk or TC.textSub, "right", OPT_R)
    local by, bh = y + 18, 8
    if nvgRoundedRect then
        nvgBeginPath(nvg); nvgRoundedRect(nvg, x, by, w, bh, 4)
        nvgFillColor(nvg, Pix.rgba(TC.creamEdge, 165)); nvgFill(nvg)
        local fw = max(frac > 0 and 8 or 0, floor(w * frac + 0.5))
        if fw > 0 then
            nvgBeginPath(nvg); nvgRoundedRect(nvg, x, by, fw, bh, 4)
            nvgFillColor(nvg, Pix.rgba(met and TC.green or TC.amber, 245)); nvgFill(nvg)
        end
    else
        Pix.RectF(nvg, x, by, w, bh, TC.creamEdge, 165)
        Pix.RectF(nvg, x, by, floor(w * frac + 0.5), bh, met and TC.green or TC.amber, 245)
    end
end

function Panels.level.draw(w, nvg, l)
    local v = RefreshView()
    local ph = 504
    local px, py, pw = Frame(w, nvg, l, ph, "书店星级评定", true)

    -- 顶部当前星级徽标卡
    Inset(nvg, px + 12, py + 32, pw - 24, 48)
    Pix.UiText(nvg, px + 22, py + 37, v.starTitle, 14.5, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 22, py + 57, v.starSubStr, 11.5, v.starReady and TC.greenDk or TC.amberDk, "left", OPT_L)
    for s = 1, 5 do
        Theme.Icon(nvg, "ic_star", px + pw - 24 - (5 - s) * 20, py + 46, 17, (s <= v.lv) and 1 or 0.25)
    end

    -- 下一星级三项考核指标（馆藏 / 氛围 / 口碑）
    Inset(nvg, px + 12, py + 86, pw - 24, 102)
    Pix.UiText(nvg, px + 22, py + 92, v.starNextTitle, 12.5, TC.wineDk, "left", OPT_LB)
    DrawStarBar(nvg, px + 22, py + 111, pw - 44, v.starColStr, v.starColFrac, v.starColOk)
    DrawStarBar(nvg, px + 22, py + 137, pw - 44, v.starDecStr, v.starDecFrac, v.starDecOk)
    DrawStarBar(nvg, px + 22, py + 163, pw - 44, v.starRepStr, v.starRepFrac, v.starRepOk)

    -- 1~5 星里程碑全览（共 5 档，一屏直览免翻页）
    local gy = py + 195
    for idx = 1, #Config.LEVELS do
        local lv = Config.LEVELS[idx]
        local ry = gy + (idx - 1) * 44
        local reached = v.lv >= lv.lv
        local isNext = (lv.lv == v.lv + 1)
        Cell(nvg, px + 12, ry, pw - 24, 41, isNext and v.starReady)
        Pix.UiText(nvg, px + 24, ry + 5, LV_NAME_TXT[lv.lv], 12.5, reached and TC.greenDk or TC.textDk, "left", OPT_LB)
        local tag = reached and "已达成" or (isNext and (v.starReady and "可升星" or "考核中") or "未解锁")
        local tagCol = reached and TC.greenDk or ((isNext and v.starReady) and TC.amberDk or TC.textSub)
        Pix.UiText(nvg, px + pw - 24, ry + 6, tag, 11, tagCol, "right", OPT_RB)
        Pix.UiText(nvg, px + 24, ry + 21, lv.unlock, 11, TC.textSub, "left", OPT_L)
    end

    local bw1 = 96
    local bw2 = pw - 24 - bw1 - 8
    local by = py + ph - 54
    Btn(w, nvg, "close", 0, px + 12, by, bw1, 42, "关闭", "cream")
    if v.lv >= #Config.LEVELS then
        Btn(w, nvg, "promote", 0, px + 20 + bw1, by, bw2, 42, "已达满星", "disabled")
    elseif v.starReady then
        Btn(w, nvg, "promote", 0, px + 20 + bw1, by, bw2, 42, "申请升星", "buy")
    else
        Btn(w, nvg, "promote", 0, px + 20 + bw1, by, bw2, 42, "未达条件", "disabled")
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.level.click(kind)
    if kind == "promote" then
        local ok, res = State.PromoteStar()
        if ok then
            State.pendingLevelUp = nil
            lvPulseT = 2.5
            Audio.Play("showcase", 0.85)
            SaveNow(false)
            Hud.Toast("晋升 " .. State.StoreLevel() .. "星书店！")
            Close()
            if showcase_ then showcase_:PlayLevelUp(State.StoreLevel()) end
        else
            Hud.Toast(res or "未达升星条件")
        end
    end
end

-- ---------------------------------------------------------------------------
-- 设置 / 公告 / 兑换 / 排行（底部「更多」）
-- ---------------------------------------------------------------------------
Panels.settings = {}
local redeemBuf = { chars = {}, str = "", msg = "", msgCol = TC.textSub }
local rankView = { mode = "daily", status = "点击刷新排行", bestTxt = "", rows = {} }
local SMOD = {
    tabsUser  = { "设置", "公告", "排行" },
    keysUser  = { "general", "notice", "rank" },
    tabsAdmin = { "设置", "公告", "兑换", "排行" },
    keysAdmin = { "general", "notice", "redeem", "rank" },
    admins = {
        ["366429660"] = true,
        ["51273782"]  = true,
        ["126058168"] = true,
        ["675344608"] = true,
        ["11111"]     = true,
    },
    notice = { ver = -1, pw = 0, lines = {} },
    adminCached = false,
    adminOverride = nil,
}

function SMOD.ReadCloudUserId()
    return _G.clientCloud and _G.clientCloud.userId
end

function SMOD.InWhitelist(v)
    if v == nil then return false end
    if type(v) == "number" then
        local iv = math.tointeger(v)
        if not iv then return false end
        v = iv
    end
    local s = tostring(v):gsub("%D", "")
    if s == "" or s == "0" then return false end
    return SMOD.admins[s] == true
end

function SMOD.RefreshAdmin()
    local matched = false
    if _G.clientCloud then
        local ok, v = pcall(SMOD.ReadCloudUserId)
        if ok and SMOD.InWhitelist(v) then matched = true end
    end
    if not matched and _G.GetUserId then
        local ok, v = pcall(_G.GetUserId)
        if ok and SMOD.InWhitelist(v) then matched = true end
    end
    if not matched and _G.common and _G.common.get_user_id then
        local ok, v = pcall(_G.common.get_user_id)
        if ok and SMOD.InWhitelist(v) then matched = true end
    end
    SMOD.adminCached = matched
    return matched
end

function SMOD.IsAdmin()
    if SMOD.adminOverride ~= nil then return SMOD.adminOverride == true end
    return SMOD.adminCached == true
end

function Hud._SetAdminOverride(val)
    SMOD.adminOverride = val
end

function SMOD.WrapNotice(srcLines, maxUnits, outLines)
    for i = #outLines, 1, -1 do outLines[i] = nil end
    if not srcLines then return end
    for _, line in ipairs(srcLines) do
        local buf = {}
        local units = 0
        for _, cp in utf8.codes(line) do
            local ch = utf8.char(cp)
            if ch ~= "\r" then
                local wUnit = (cp < 0x80) and 0.54 or 1.0
                if units + wUnit > maxUnits and #buf > 0 then
                    outLines[#outLines + 1] = table.concat(buf)
                    buf = { "  ", ch }
                    units = 1.08 + wUnit
                else
                    buf[#buf + 1] = ch
                    units = units + wUnit
                end
            end
        end
        if #buf > 0 then
            outLines[#outLines + 1] = table.concat(buf)
        end
    end
end

function SMOD.GetNoticeLines(notice, pw)
    local nc = SMOD.notice
    local ver = notice and notice.ver or 0
    if nc.ver == ver and nc.pw == pw then
        return nc.lines
    end
    nc.ver = ver
    nc.pw = pw
    local maxUnits = max(12, floor(((pw - 52) / 13) * 10) / 10)
    SMOD.WrapNotice(notice and notice.lines, maxUnits, nc.lines)
    return nc.lines
end

local function RebuildRedeemStr()
    redeemBuf.str = table.concat(redeemBuf.chars)
end

local function SyncRankLocalFallback(note)
    local d = State.data
    rankView.bestTxt = "本店最高日营收 ¥" .. (d and d.bestRev or 0)
    local rows = rankView.rows
    for i = #rows, 1, -1 do rows[i] = nil end
    if rankView.mode == "daily" then
        for i, h in ipairs(d and d.dayHistory or {}) do
            rows[#rows + 1] = { left = "#" .. i .. " 第" .. h.day .. "天", right = "¥" .. h.rev, isMe = (i == 1) }
            if #rows >= 6 then break end
        end
    elseif rankView.mode == "quiz" then
        local list = d and d.trophies or {}
        local bestScore = 0
        for i = #list, 1, -1 do
            if (list[i].score or 0) > bestScore then bestScore = list[i].score end
        end
        rows[1] = { left = "#1 " .. State.PlayerNickname(), right = bestScore .. "分", isMe = true }
    else
        rows[1] = { left = "#1 " .. State.PlayerNickname(), right = "¥" .. (d and d.bestRev or 0), isMe = true }
    end
    rankView.status = note or (Save.cloudAvailable and "云端排行加载失败，显示本地记录" or "单机模式：显示本店近期营业记录")
end

local function TriggerRankFetch()
    local d = State.data
    rankView.bestTxt = "本店最高日营收 ¥" .. (d and d.bestRev or 0)
    if not Save.cloudAvailable then
        SyncRankLocalFallback("单机模式：显示本店近期营业记录")
        return
    end
    rankView.status = "读取云端排行中…"
    Save.FetchLeaderboard(rankView.mode, function(ok, list, myRank, myScore)
        if not ok then
            SyncRankLocalFallback("云端未就绪，显示本店记录")
            return
        end
        local rows = rankView.rows
        for i = #rows, 1, -1 do rows[i] = nil end
        for i, it in ipairs(list or {}) do
            local dName = (it.name and it.name ~= "") and it.name or ("店长" .. tostring(it.uid or ""))
            rows[i] = {
                left = "#" .. i .. " " .. (it.isMe and ("我(" .. dName .. ")") or dName),
                right = (rankView.mode == "quiz") and (tostring(it.score or 0) .. "分") or ("¥" .. tostring(it.score or 0)),
                isMe = it.isMe,
            }
            if i >= 6 then break end
        end
        if #rows == 0 then
            SyncRankLocalFallback("今日暂无上榜，快去参与冲榜吧")
        else
            local unit = (rankView.mode == "quiz") and "" or "¥"
            rankView.status = myRank and ("我的排名 #" .. myRank .. " (" .. unit .. (myScore or 0) .. ")") or "云端实时榜单"
        end
    end)
end

function Hud.OpenSettings()
    SMOD.RefreshAdmin()
    Open({ kind = "settings", closable = true, tab = 1 })
end

local function Toggle(w, nvg, kind, x, y, on)
    local fill = on and TC.green or TC.disabled
    if nvgRoundedRect then
        nvgBeginPath(nvg); nvgRoundedRect(nvg, x, y, 50, 26, 13); nvgFillColor(nvg, Pix.rgba(fill, 255)); nvgFill(nvg)
        local kx = on and (x + 37) or (x + 13)
        nvgBeginPath(nvg); nvgCircle(nvg, kx, y + 13, 10); nvgFillColor(nvg, Pix.rgba(TC.cream, 255)); nvgFill(nvg)
    else
        Pix.RectF(nvg, x, y, 50, 26, fill)
    end
    AddHit(w, kind, 0, x - 8, y - 8, 66, 42)
end

function Panels.settings.draw(w, nvg, l)
    local v = RefreshView()
    local ph = 452
    local px, py, pw = Frame(w, nvg, l, ph, "更多设置", true)
    local isAdmin = SMOD.IsAdmin()
    local tabs = isAdmin and SMOD.tabsAdmin or SMOD.tabsUser
    local keys = isAdmin and SMOD.keysAdmin or SMOD.keysUser
    if cur.tab > #keys then cur.tab = 1 end
    local tabKey = keys[cur.tab] or "general"
    SubTabs(w, nvg, px, py, pw, tabs, cur.tab, v.dotNotice and 2 or nil)

    if tabKey == "general" then
        local sv = RefreshSaveView()
        local rx = px + pw - 16 - 50
        Inset(nvg, px + 12, py + 66, pw - 24, 128)
        Pix.UiText(nvg, px + 26, py + 80, "背景音乐", 15, TC.textDk, "left", OPT_LB)
        Toggle(w, nvg, "music", rx, py + 76, Save.prefs.music)
        Pix.UiText(nvg, px + 26, py + 118, "游戏音效", 15, TC.textDk, "left", OPT_LB)
        Toggle(w, nvg, "sfx", rx, py + 114, Save.prefs.sfx)
        Pix.UiText(nvg, px + 26, py + 156, "跳过开盒动画", 15, TC.textDk, "left", OPT_LB)
        Toggle(w, nvg, "skipbox", rx, py + 152, Save.prefs.skipBoxAnim == true)

        Btn(w, nvg, "save", 0, px + 12, py + 206, 128, 44, "保存游戏", Save.cloudBusy and "disabled" or "buy")
        Pix.UiText(nvg, px + 150, py + 208, sv.l1, 13, sv.c1, "left", OPT_L)
        Pix.UiText(nvg, px + 150, py + 228, sv.l2, 13, sv.c2, "left", OPT_L)

        Btn(w, nvg, "reset", 0, px + 12, py + 264, 128, 44, "重置存档", "danger")
        Pix.UiText(nvg, px + 150, py + 278, "拾页书店 v2.2", 13, TC.textSub, "left", OPT_L)
        Inset(nvg, px + 12, py + 320, pw - 24, 52)
        Pix.UiText(nvg, px + 24, py + 338, Hud._v22.GetNickLine(), 13.5, TC.woodDk, "left", OPT_LB)
        Btn(w, nvg, "editnick", 0, px + pw - 96, py + 330, 72, 32, "改名", "primary")
        Btn(w, nvg, "close", 0, px + 12, py + ph - 58, pw - 24, 44, "关闭", "cream")
    elseif tabKey == "notice" then
        local iy = py + 68
        local ih = ph - 140
        Inset(nvg, px + 12, iy, pw - 24, ih)
        local n = Config.NOTICES[1]
        if n then
            local clipped = false
            if nvgSave and nvgScissor then
                nvgSave(nvg)
                nvgScissor(nvg, px + 16, iy + 2, pw - 32, ih - 4)
                clipped = true
            end
            Pix.UiText(nvg, px + 24, iy + 14, n.title, 15, TC.amberDk, "left", OPT_LB)
            Pix.RectF(nvg, px + 24, iy + 38, pw - 48, 1.5, TC.creamEdge)
            local wrappedLines = SMOD.GetNoticeLines(n, pw)
            local stepY = (#wrappedLines > 7) and 22 or 26
            local maxLines = floor((ih - 78) / stepY)
            for idx = 1, min(#wrappedLines, maxLines) do
                Pix.UiText(nvg, px + 24, iy + 48 + (idx - 1) * stepY, wrappedLines[idx], 13, TC.textDk, "left", OPT_L)
            end
            Pix.UiText(nvg, px + 24, iy + ih - 28, "感谢开张试玩，祝生意兴隆!", 12, TC.textSub, "left", OPT_L)
            if clipped then
                if nvgResetScissor then nvgResetScissor(nvg) end
                nvgRestore(nvg)
            end
        end
        Btn(w, nvg, "close", 0, px + 12, py + ph - 58, pw - 24, 44, "关闭", "cream")
    elseif tabKey == "redeem" then
        Inset(nvg, px + 12, py + 66, pw - 24, 36)
        if #redeemBuf.chars > 0 then
            Pix.UiText(nvg, px + pw * 0.5, py + 76, redeemBuf.str, 15, TC.textDk, "center", OPT_CB)
        else
            Pix.UiText(nvg, px + pw * 0.5, py + 76, "点击下方按键输入兑换码", 13, TC.textSub, "center", OPT_C)
        end
        local ky0 = py + 110
        local kw = floor((pw - 24 - 20) / 6)
        local kh = 30
        for idx, ch in ipairs(KEYPAD_KEYS) do
            local col, row = (idx - 1) % 6, (idx - 1) // 6
            local kx = px + 12 + col * (kw + 4)
            local ky = ky0 + row * (kh + 4)
            local pressed = w.down and In(w.downX, w.downY, kx, ky, kw, kh)
            if nvgRoundedRect then
                nvgBeginPath(nvg); nvgRoundedRect(nvg, kx, ky, kw, kh, 6)
                nvgFillColor(nvg, Pix.rgba(pressed and COL_KEY_PRS or COL_KEY_BG, 255)); nvgFill(nvg)
            else
                Pix.RectF(nvg, kx, ky, kw, kh, COL_KEY_BG)
            end
            Pix.UiText(nvg, kx + kw * 0.5, ky + 7, ch, 14, TC.textDk, "center", OPT_CB)
            AddHit(w, "key", idx, kx, ky, kw, kh)
        end
        local actY = ky0 + 6 * (kh + 4) + 6
        local bw3 = floor((pw - 24 - 8) / 3)
        Btn(w, nvg, "kclr", 0, px + 12, actY, bw3, 38, "清空", "cream")
        Btn(w, nvg, "kdel", 0, px + 16 + bw3, actY, bw3, 38, "退格", "cream")
        Btn(w, nvg, "redeem", 0, px + 20 + bw3 * 2, actY, pw - 32 - bw3 * 2, 38, "兑换",
            #redeemBuf.chars > 0 and "buy" or "disabled")
        if redeemBuf.msg ~= "" then
            Pix.UiText(nvg, px + pw * 0.5, py + ph - 52, redeemBuf.msg, 13, redeemBuf.msgCol, "center", OPT_CB)
        else
            Btn(w, nvg, "close", 0, px + 12, py + ph - 54, pw - 24, 42, "关闭", "cream")
        end
    else
        local mw = floor((pw - 36) / 3)
        local my = py + 66
        Btn(w, nvg, "rkmode", 1, px + 12, my, mw, 34, "今日营收", rankView.mode == "daily" and "primary" or "cream")
        Btn(w, nvg, "rkmode", 2, px + 18 + mw, my, mw, 34, "历史最佳", rankView.mode == "best" and "primary" or "cream")
        Btn(w, nvg, "rkmode", 3, px + 24 + mw * 2, my, pw - 36 - mw * 2, 34, "书海答题", rankView.mode == "quiz" and "primary" or "cream")
        local iy = my + 42
        local ih = ph - 178
        Inset(nvg, px + 12, iy, pw - 24, ih)
        Pix.UiText(nvg, px + 24, iy + 10, rankView.bestTxt ~= "" and rankView.bestTxt or "本店最高日营收 ¥0", 13, TC.amberDk, "left", OPT_LB)
        Pix.RectF(nvg, px + 24, iy + 32, pw - 48, 1.5, TC.creamEdge)
        for i = 1, 6 do
            local r = rankView.rows[i]
            if r then
                local ry = iy + 40 + (i - 1) * 28
                Pix.UiText(nvg, px + 24, ry, r.left, 13, r.isMe and TC.greenDk or TC.textDk, "left", r.isMe and OPT_LB or OPT_L)
                Pix.UiText(nvg, px + pw - 24, ry, r.right, 13, r.isMe and TC.amberDk or TC.textDk, "right", OPT_RB)
            end
        end
        Pix.UiText(nvg, px + pw * 0.5, iy + ih - 24, rankView.status, 12, TC.textSub, "center", OPT_C)
        BottomButtons(w, nvg, px, py, pw, ph, "关闭", "close", "刷新排行", "info", "rkref")
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.settings.click(kind, i)
    local keys = SMOD.IsAdmin() and SMOD.keysAdmin or SMOD.keysUser
    if kind == "tab" then
        cur.tab = min(#keys, max(1, i or 1))
        local tk = keys[cur.tab]
        if tk == "notice" then
            State.MarkNoticeRead()
            SaveNow(false)
        elseif tk == "rank" then
            TriggerRankFetch()
        end
    elseif kind == "music" then
        Save.prefs.music = not Save.prefs.music
        Save.SavePrefs()
        Audio.SyncPrefs(Save.prefs)
    elseif kind == "sfx" then
        Save.prefs.sfx = not Save.prefs.sfx
        Save.SavePrefs()
        Audio.SyncPrefs(Save.prefs)
    elseif kind == "skipbox" then
        Save.prefs.skipBoxAnim = not Save.prefs.skipBoxAnim
        Save.SavePrefs()
    elseif kind == "save" then
        if Save.cloudBusy then return end
        Save.ManualSave(World.InFlightBooks(), function(okLocal, okCloud)
            if okLocal and okCloud ~= false then Hud.Toast("已保存") else Hud.Toast("保存失败") end
        end)
    elseif kind == "reset" then
        Hud.Confirm("重置存档?", "所有进度清空 无法恢复", "重置", true, function()
            World.Reset()
            Save.ResetAll()
            Hud.Toast("已重置")
        end, function() Hud.OpenSettings() end)
    elseif kind == "key" then
        if not SMOD.IsAdmin() then return end
        local ch = KEYPAD_KEYS[i]
        if ch and #redeemBuf.chars < 16 then
            redeemBuf.chars[#redeemBuf.chars + 1] = ch
            RebuildRedeemStr()
            redeemBuf.msg = ""
        end
    elseif kind == "kdel" then
        if not SMOD.IsAdmin() then return end
        if #redeemBuf.chars > 0 then
            redeemBuf.chars[#redeemBuf.chars] = nil
            RebuildRedeemStr()
            redeemBuf.msg = ""
        end
    elseif kind == "kclr" then
        if not SMOD.IsAdmin() then return end
        for k = #redeemBuf.chars, 1, -1 do redeemBuf.chars[k] = nil end
        redeemBuf.str, redeemBuf.msg = "", ""
    elseif kind == "redeem" then
        if not SMOD.IsAdmin() then return end
        if #redeemBuf.chars == 0 then
            Hud.Toast("请先输入兑换码")
            return
        end
        local ok, desc = State.RedeemCode(redeemBuf.str)
        if ok then
            Audio.Play("order", 0.85)
            redeemBuf.msg, redeemBuf.msgCol = desc, TC.greenDk
            for k = #redeemBuf.chars, 1, -1 do redeemBuf.chars[k] = nil end
            redeemBuf.str = ""
            Hud.Toast("兑换成功: " .. desc)
            SaveNow(false)
        else
            redeemBuf.msg, redeemBuf.msgCol = desc, TC.wine
            Hud.Toast(desc)
        end
    elseif kind == "editnick" then
        Hud.OpenNickname()
    elseif kind == "rkmode" then
        rankView.mode = (i == 3 and "quiz") or (i == 2 and "best") or "daily"
        TriggerRankFetch()
    elseif kind == "rkref" then
        TriggerRankFetch()
    end
end

-- ---------------------------------------------------------------------------
-- 二次确认
-- ---------------------------------------------------------------------------
Panels.confirm = {}

function Hud.Confirm(title, text, okLabel, danger, onOk, onNo)
    Open({ kind = "confirm", closable = false, title = title, text = text, okLabel = okLabel or "确定",
        danger = danger, onOk = onOk, onNo = onNo })
end

function Panels.confirm.draw(w, nvg, l)
    local ph = 178
    local px, py, pw = Frame(w, nvg, l, ph, cur.title, false)
    Pix.UiText(nvg, px + pw * 0.5, py + 62, cur.text, 15, TC.textDk, "center", OPT_C)
    BottomButtons(w, nvg, px, py, pw, ph, "算了", "no", cur.okLabel, cur.danger and "danger" or "primary", "ok")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.confirm.click(kind)
    local c = cur
    if kind == "ok" then
        Close()
        if c.onOk then c.onOk() end
    elseif kind == "no" then
        Close()
        if c.onNo then c.onNo() end
    end
end

-- ---------------------------------------------------------------------------
-- 打烊结算（图书对账 + 今日盈亏简报）
-- ---------------------------------------------------------------------------
Panels.summary = {}
local sumView = {
    rows = {}, title = "", total = "¥0", spent = "¥0", spentCol = TC.textDk,
    net = "+¥0", netCol = TC.greenDk, netBg = COL_NET_POS,
    rep = "+0", repCol = TC.greenDk, guestLine = "接待 0人 · 流失 0人",
    soldCount = "0本", rentedCount = "0本", booksInStore = "0本", booksOut = "0本",
}
local BOOK_ROWS = {
    { label = "今日售出", field = "soldCount",    col = TC.amberDk },
    { label = "今日借出", field = "rentedCount",  col = TC.blueDk },
    { label = "店内余书", field = "booksInStore", col = TC.greenDk },
    { label = "外借在途", field = "booksOut",     col = TC.textDk },
}
local SUM_ROWS = {
    { icon = "ic_books", label = "卖书", key = "sell" },
    { icon = "ic_books", label = "借书", key = "rent" },
    { icon = "ic_juice", label = "果汁", key = "drink" },
    { icon = "ic_seat",  label = "座位", key = "seat" },
    { icon = "ic_orders",label = "委托", key = "order" },
    { icon = "ic_coin",  label = "小费", key = "tip" },
}

function Hud.OpenSummary(report)
    local t = report or State.data.today
    local dayNum = report and report.day or State.data.day
    sumView.title = "第" .. dayNum .. "天 日报"
    local total = 0
    for i, r in ipairs(SUM_ROWS) do
        local n = t[r.key] or 0
        total = total + n
        sumView.rows[i] = "¥" .. n
    end
    local spent = t.spent or 0
    local net = (report and report.net) or (total - spent)
    local booksInStore = (report and report.booksInStore) or State.BooksInStore()
    local booksOut = (report and report.booksOut) or #(State.data.rentals or {})

    sumView.soldCount = (t.soldCount or 0) .. "本"
    sumView.rentedCount = (t.rentedCount or 0) .. "本"
    sumView.booksInStore = booksInStore .. "本"
    sumView.booksOut = booksOut .. "本"

    sumView.total = "¥" .. Pix.NumComma(total)
    sumView.spent = (spent > 0) and ("-¥" .. Pix.NumComma(spent)) or "¥0"
    sumView.spentCol = (spent > 0) and TC.wine or TC.textDk
    sumView.net = (net >= 0) and ("+¥" .. Pix.NumComma(net)) or ("-¥" .. Pix.NumComma(-net))
    sumView.netCol = (net >= 0) and TC.greenDk or TC.wine
    sumView.netBg = (net >= 0) and COL_NET_POS or COL_NET_NEG

    local rep = t.rep or 0
    sumView.rep = (rep >= 0) and ("+" .. rep) or tostring(rep)
    sumView.repCol = (rep >= 0) and TC.greenDk or TC.wine
    sumView.guestLine = "接待 " .. (t.served or 0) .. "人 · 流失 " .. (t.lost or 0) .. "人"
    Open({ kind = "summary", closable = true })
    print(string.format("[Hud] 日报 第%d天 收入%d 支出%d 盈亏%+d 售%d 借%d 余%d",
        dayNum, total, spent, net, t.soldCount or 0, t.rentedCount or 0, booksInStore))
end

function Panels.summary.draw(w, nvg, l)
    local ph = 472
    local px, py, pw = Frame(w, nvg, l, ph, sumView.title, true)
    local halfW = floor((pw - 36) / 2)

    -- 卡片1：图书对账（售出 / 借出 / 店内余书 / 外借在途）
    local y1 = py + 36
    Inset(nvg, px + 12, y1, pw - 24, 96)
    Pix.UiText(nvg, px + 22, y1 + 8, "图书对账", 13, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + pw - 22, y1 + 9, "含书架/展柜/书库", 11, TC.textSub, "right", OPT_R)
    for i, br in ipairs(BOOK_ROWS) do
        local col = (i - 1) % 2
        local row = (i - 1) // 2
        local cx = px + 20 + col * (halfW + 8)
        local cy = y1 + 32 + row * 28
        Pix.RectF(nvg, cx, cy, halfW - 6, 22, COL_KEY_BG, 210)
        Pix.UiText(nvg, cx + 6, cy + 4, br.label, 12, TC.textDk, "left", OPT_L)
        Pix.UiText(nvg, cx + halfW - 12, cy + 3, sumView[br.field], 13, br.col, "right", OPT_RB)
    end

    -- 卡片2：今日经营收支与盈亏
    local y2 = y1 + 104
    Inset(nvg, px + 12, y2, pw - 24, 260)
    Pix.UiText(nvg, px + 22, y2 + 8, "经营收支对账", 13, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + pw - 22, y2 + 9, sumView.guestLine, 11, TC.textSub, "right", OPT_R)
    for i, r in ipairs(SUM_ROWS) do
        local col = (i - 1) % 2
        local row = (i - 1) // 2
        local cx = px + 20 + col * (halfW + 8)
        local cy = y2 + 32 + row * 26
        Theme.Icon(nvg, r.icon, cx + 8, cy + 9, 15)
        Pix.UiText(nvg, cx + 22, cy + 2, r.label, 12, TC.textDk, "left", OPT_L)
        Pix.UiText(nvg, cx + halfW - 10, cy + 2, sumView.rows[i], 12, TC.textDk, "right", OPT_RB)
    end

    local x1, x2 = px + 22, px + pw - 22
    Pix.RectF(nvg, x1, y2 + 114, x2 - x1, 1.5, TC.creamEdge)
    local y = y2 + 122
    Theme.Icon(nvg, "ic_coin", x1 + 9, y + 8, 18)
    Pix.UiText(nvg, x1 + 24, y + 1, "今日收入", 14, TC.textDk, "left", OPT_LB)
    Pix.UiText(nvg, x2, y - 1, sumView.total, 17, TC.textMoney, "right", OPT_RB)
    y = y + 28
    Theme.Icon(nvg, "ic_box", x1 + 9, y + 8, 18)
    Pix.UiText(nvg, x1 + 24, y + 1, "今日支出", 14, TC.textDk, "left", OPT_L)
    Pix.UiText(nvg, x2, y + 1, sumView.spent, 14, sumView.spentCol, "right", OPT_RB)
    y = y + 28
    Pix.RectF(nvg, x1 - 2, y, x2 - x1 + 4, 36, sumView.netBg, 235)
    Theme.Icon(nvg, "ic_report", x1 + 9, y + 18, 18)
    Pix.UiText(nvg, x1 + 24, y + 9, "今日盈亏", 15, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, x2 - 4, y + 6, sumView.net, 19, sumView.netCol, "right", OPT_RB)
    y = y + 44
    Theme.Icon(nvg, "ic_rep", x1 + 9, y + 8, 18)
    Pix.UiText(nvg, x1 + 24, y, "口碑变化", 13, TC.textDk, "left", OPT_L)
    Pix.UiText(nvg, x2, y, sumView.rep, 13, sumView.repCol, "right", OPT_RB)

    if World.phase == "night" then
        BottomButtons(w, nvg, px, py, pw, ph, "夜间装修", "build", "次日开业", "primary", "nextday", "orange")
    else
        Btn(w, nvg, "close", 0, px + 12, py + ph - 58, pw - 24, 44, "收下简报", "primary")
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.summary.click(kind)
    if kind == "build" then
        Close()
        Hud.EnterBuildMode()
    elseif kind == "nextday" then
        Close()
        World.StartNextDay()
    elseif kind == "ok" or kind == "close" then
        Close()
    end
end

-- ---------------------------------------------------------------------------
-- 顾客需求详情弹窗（点击顾客头像或头顶需求图标弹出）
-- ---------------------------------------------------------------------------
Panels.customer = {}
local custView = {
    ver = -1, uid = 0, lastState = "", lastBook = nil, lastDrink = nil, lastCash = nil, lastBar = nil,
    alive = false, sprite = "char_student",
    title = "顾客需求", typeName = "学生顾客", stateStr = "正在前往收银台",
    kind = "buy", kindBadge = "购买图书", bookHeader = "", badgeCol = TC.amberDk,
    bookKey = nil, bookName = "", qualStr = "", qualCol = TC.textDk, blurb = "",
    priceStr = "¥0", priceLabel = "成交价格", returnStr = "",
    drinkId = nil, drinkName = "", drinkHeader = "", patFrac = 1,
    btnLbl = "确认结账", btnStyle = "buy", canServe = false,
}

function Hud.OpenCustomer(cust)
    if not cust then return false end
    custView.ver = -1
    Open({ kind = "customer", closable = true, uid = cust.uid })
    return true
end

local function RefreshCustomerView()
    local cv = custView
    local uid = cur and cur.uid or 0
    local found = nil
    for _, c in ipairs(World.customers) do
        if c.uid == uid then found = c break end
    end
    if not found then
        if cv.alive or cv.uid ~= uid or cv.ver ~= State.version then
            cv.ver, cv.uid, cv.alive = State.version, uid, false
            cv.bookKey, cv.drinkId, cv.returnStr, cv.canServe = nil, nil, "", false
            cv.title = "顾客详情"
            cv.typeName = "顾客已离开"
            cv.stateStr = "本次需求已结束"
            cv.btnLbl = "已离开"
            cv.btnStyle = "disabled"
        end
        return cv
    end
    cv.patFrac = (found.patienceMax and found.patienceMax > 0) and max(0, min(1, (found.patience or 0) / found.patienceMax)) or 1
    local cashOn, barOn = State.CashierOnDuty(), State.BaristaOnDuty()
    if cv.ver == State.version and cv.uid == found.uid and cv.lastState == found.state
        and cv.lastBook == found.book and cv.lastDrink == found.drink
        and cv.lastCash == cashOn and cv.lastBar == barOn then
        return cv
    end
    cv.ver = State.version
    cv.uid = found.uid
    cv.lastState, cv.lastBook, cv.lastDrink = found.state, found.book, found.drink
    cv.lastCash, cv.lastBar = cashOn, barOn
    cv.bookKey, cv.drinkId, cv.returnStr, cv.canServe = nil, nil, "", false

    local info = World.CustomerDemandInfo(found)
    cv.sprite = (found.type and CUST_PORTRAIT[found.type.id]) or "char_student"
    cv.typeName = (found.type and found.type.name or "普通") .. "顾客"
    if not info then
        cv.alive = false
        cv.title = cv.typeName
        cv.stateStr = "已处理完成"
        cv.btnLbl = "已处理"
        cv.btnStyle = "disabled"
        return cv
    end
    cv.alive = true
    cv.kind = info.kind
    if info.kind == "buy" then
        cv.title = "顾客想买书"
        cv.kindBadge = "购买图书"
        cv.badgeCol = TC.amberDk
        cv.stateStr = info.waiting and "拿着书在收银台等候" or "正拿着书走向收银台"
        cv.priceLabel = info.hasBonus and "收藏溢价" or "购买价格"
        cv.priceStr = "¥" .. (info.price or 0)
        cv.bookKey = info.bookKey
        local title, q, g = State.BookInfo(info.bookKey)
        if title then
            cv.bookName = "《" .. title.name .. "》"
            cv.bookHeader = cv.kindBadge .. " · " .. cv.bookName
            cv.qualStr = (q and q.full or "") .. " · " .. (g and g.name or "")
            cv.qualCol = (q and Pix.Q[q.id]) or TC.textDk
            cv.blurb = title.blurb or ""
        end
        if cashOn then
            cv.btnLbl = "收银员办理中"
            cv.btnStyle = "disabled"
        else
            cv.canServe = true
            cv.btnLbl = "收银结账 " .. cv.priceStr
            cv.btnStyle = "buy"
        end
    elseif info.kind == "borrow" then
        cv.title = "顾客想借书"
        cv.kindBadge = "借阅图书"
        cv.badgeCol = TC.blueDk
        cv.stateStr = info.waiting and "拿着书在收银台等候" or "正拿着书走向收银台"
        cv.priceLabel = "借阅费用"
        cv.priceStr = "¥" .. (info.price or 0)
        cv.returnStr = (info.rentDays or 2) .. " 天后归还（第 " .. (info.returnDay or 2) .. " 天自动入库）"
        cv.bookKey = info.bookKey
        local title, q, g = State.BookInfo(info.bookKey)
        if title then
            cv.bookName = "《" .. title.name .. "》"
            cv.bookHeader = cv.kindBadge .. " · " .. cv.bookName
            cv.qualStr = (q and q.full or "") .. " · " .. (g and g.name or "")
            cv.qualCol = (q and Pix.Q[q.id]) or TC.textDk
            cv.blurb = title.blurb or ""
        end
        if cashOn then
            cv.btnLbl = "收银员登记中"
            cv.btnStyle = "disabled"
        else
            cv.canServe = true
            cv.btnLbl = "办理借出 " .. cv.priceStr
            cv.btnStyle = "buy"
        end
    else
        cv.title = "顾客点饮品"
        cv.kindBadge = "现榨饮品"
        cv.badgeCol = TC.greenDk
        cv.stateStr = "在阅读座等待饮品"
        cv.drinkId = info.drinkId
        local dk = Config.DRINKS[info.drinkId] or Config.DRINKS[1]
        cv.drinkName = dk and dk.name or "饮品"
        cv.drinkHeader = cv.kindBadge .. " · " .. cv.drinkName
        cv.priceLabel = "饮品价格"
        cv.priceStr = "¥" .. (info.price or 0)
        if barOn then
            cv.btnLbl = "调饮师制作中"
            cv.btnStyle = "disabled"
        else
            cv.canServe = true
            cv.btnLbl = "去调饮 " .. cv.priceStr
            cv.btnStyle = "buy"
        end
    end
    return cv
end

function Panels.customer.draw(w, nvg, l)
    local cv = RefreshCustomerView()
    local isBorrow = cv.alive and cv.kind == "borrow"
    local ph = isBorrow and 346 or 318
    local px, py, pw = Frame(w, nvg, l, ph, cv.title, true)

    -- 顶部顾客信息卡（正面头像 + 状态 + 耐心条）
    local iy1 = py + 38
    Inset(nvg, px + 12, iy1, pw - 24, 68)
    Cell(nvg, px + 20, iy1 + 6, 46, 56, true)
    if not Art.Sub(nvg, cv.sprite, 0, 0, 48, 64, px + 24, iy1 + 8, 38, 50, modalAlpha) then
        Theme.Icon(nvg, "ic_clerk", px + 43, iy1 + 34, 28, modalAlpha)
    end
    Pix.UiText(nvg, px + 76, iy1 + 10, cv.typeName, 14, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 76, iy1 + 30, cv.stateStr, 12, TC.textSub, "left", OPT_L)
    if cv.alive then
        local bx, by, bw = px + 76, iy1 + 50, pw - 102
        Pix.RectF(nvg, bx, by, bw, 7, TC.creamEdge, 220)
        local pCol = (cv.patFrac > 0.5) and TC.green or ((cv.patFrac > 0.25) and TC.amber or TC.wine)
        Pix.RectF(nvg, bx, by, max(4, floor(bw * cv.patFrac)), 7, pCol, 240)
    end

    -- 中部需求详情卡（书目/价格/归还天数）
    local iy2 = iy1 + 76
    local midH = isBorrow and 154 or 126
    Inset(nvg, px + 12, iy2, pw - 24, midH)
    if not cv.alive then
        Theme.EmptyState(nvg, px + pw * 0.5, iy2 + 64, "ic_books", "可返回查看其它等候顾客")
    elseif cv.kind == "drink" then
        local dk = Config.DRINKS[cv.drinkId] or Config.DRINKS[1]
        Sprites.Cup(nvg, px + 36, iy2 + 24, 3.2, dk.color, 1)
        Pix.UiText(nvg, px + 92, iy2 + 16, cv.drinkHeader, 15, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 92, iy2 + 42, "现点现榨 · 送至阅读座位", 12, TC.textSub, "left", OPT_L)
        Pix.RectF(nvg, px + 22, iy2 + 80, pw - 44, 34, COL_KEY_BG, 230)
        Pix.UiText(nvg, px + 32, iy2 + 89, cv.priceLabel, 13, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, px + pw - 32, iy2 + 87, cv.priceStr, 16, TC.textMoney, "right", OPT_RB)
    else
        do
            local cq = select(2, State.BookInfo(cv.bookKey))
            Theme.BookAura(nvg, px + 24, iy2 + 14, 44, 58, cq and cq.id or 1, false, false)
        end
        Sprites.Book3D(nvg, cv.bookKey, px + 24, iy2 + 14, 44, 58, BOOK_MINI_OPT)
        Pix.UiText(nvg, px + 78, iy2 + 12, cv.bookHeader, 14, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 78, iy2 + 34, cv.qualStr, 12, cv.qualCol, "left", OPT_LB)
        Pix.UiText(nvg, px + 78, iy2 + 54, cv.blurb, 10, TC.textSub, "left", OPT_L)
        local prY = iy2 + 80
        Pix.RectF(nvg, px + 22, prY, pw - 44, 32, COL_KEY_BG, 230)
        Pix.UiText(nvg, px + 32, prY + 8, cv.priceLabel, 13, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, px + pw - 32, prY + 6, cv.priceStr, 16, TC.textMoney, "right", OPT_RB)
        if isBorrow then
            local rtY = prY + 38
            Pix.RectF(nvg, px + 22, rtY, pw - 44, 28, COL_NET_POS, 230)
            Pix.UiText(nvg, px + 32, rtY + 6, "归还约定", 12, TC.blueDk, "left", OPT_LB)
            Pix.UiText(nvg, px + pw - 32, rtY + 6, cv.returnStr, 12, TC.woodDk, "right", OPT_LB)
        end
    end

    BottomButtons(w, nvg, px, py, pw, ph, "稍后再说", "close", cv.btnLbl, cv.btnStyle, "serve")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.customer.click(kind)
    if kind == "serve" then
        local uid = cur and cur.uid
        Close()
        if uid then World.ServeCustomer(uid) end
    end
end

-- ---------------------------------------------------------------------------
-- 欢迎回来（离线收益）
-- ---------------------------------------------------------------------------
Panels.welcome = {}
local welView = { coins = 0, sec = 0, claimed = false, t = 0, lastShown = -1, rollStr = "¥0", durStr = "", btnTxt = "收下 ¥0" }

function Hud.OpenWelcome(coins, sec)
    if (coins or 0) <= 0 then return end
    welView.coins = floor(coins)
    welView.sec = floor(sec or 0)
    welView.claimed = false
    welView.t = 0
    welView.lastShown = -1
    welView.rollStr = "¥0"
    local mins = max(1, floor(welView.sec / 60))
    local hrs = mins // 60
    welView.durStr = ((hrs > 0) and ("离店 " .. hrs .. "小时" .. (mins % 60) .. "分") or ("离店 " .. mins .. "分钟")) .. " · 店员帮你赚了"
    welView.btnTxt = "收下 ¥" .. Pix.NumComma(welView.coins)
    Open({ kind = "welcome", closable = true })
end

function Panels.welcome.draw(w, nvg, l)
    local ph = 248
    local px, py, pw = Frame(w, nvg, l, ph, "欢迎回来", true)
    Inset(nvg, px + 12, py + 40, pw - 24, 134)
    Theme.Icon(nvg, "ic_coin", px + pw * 0.5, py + 74, 44)
    Pix.UiText(nvg, px + pw * 0.5, py + 104, welView.durStr, 13, TC.textDk, "center", OPT_C)
    Pix.UiText(nvg, px + pw * 0.5, py + 130, welView.rollStr, 22, TC.textMoney, "center", OPT_CB)
    local btnTxt = welView.claimed and "去开盒" or welView.btnTxt
    Btn(w, nvg, "ok", 0, px + 12, py + ph - 58, pw - 24, 44, btnTxt, "buy")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.welcome.click(kind)
    if kind == "ok" then
        if not welView.claimed then
            welView.claimed = true
            welView.rollStr = "¥" .. Pix.NumComma(welView.coins)
            State.Earn(welView.coins, nil)
            Hud.FlyCoin(180, 360)
            Audio.Play("coin", 0.85)
            SaveNow(false)
        else
            Close()
            Hud.OpenShop()
        end
    end
end

-- ---------------------------------------------------------------------------
-- 云存档读取失败 / 读档中
-- ---------------------------------------------------------------------------
Panels.cloudfail = {}

function Hud.OpenCloudFail()
    Open({ kind = "cloudfail", closable = false })
end

function Panels.cloudfail.draw(w, nvg, l)
    local ph = 194
    local px, py, pw = Frame(w, nvg, l, ph, "云存档读取失败", false)
    Pix.UiText(nvg, px + pw * 0.5, py + 56, "网络不稳定 存档未读取", 14, TC.textDk, "center", OPT_C)
    Pix.UiText(nvg, px + pw * 0.5, py + 84, "直接开新档可能覆盖云端进度", 13, TC.wine, "center", OPT_CB)
    BottomButtons(w, nvg, px, py, pw, ph, "开始新档", "alt", "重试读取", "primary", "ok")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.cloudfail.click(kind)
    if kind == "ok" then
        Close()
        Save.RetryCloud()
    elseif kind == "alt" then
        Hud.Confirm("开始新档?", "云端旧进度会被覆盖", "开始新档", true, function()
            Save.ForceNewGame()
        end, function() Hud.OpenCloudFail() end)
    end
end

Panels.loading = {}
function Panels.loading.draw(w, nvg, l)
    local ph = 104
    local px, py, pw = Frame(w, nvg, l, ph, DOTS[floor(hudT * 3) % 4 + 1], false)
    Pix.UiText(nvg, px + pw * 0.5, py + 52, "正在核对本地与云端进度", 13, TC.textSub, "center", OPT_C)
    AddHit(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------------------
-- 顶栏 / 舞台浮动条 / 5 槽底栏
-- ---------------------------------------------------------------------------
local function DrawTopBarBg(w, nvg, l)
    Theme.HudBar(nvg, l.x, l.y, l.w, l.h, hudT)
end

local function DrawLvBadge(w, nvg, l)
    local v = RefreshView()
    Theme.HudBadge(nvg, l.x + l.w * 0.5, l.y + l.h * 0.5, 17, v.lvShort, v.xpFrac, lvPulseT, v.starReady)
end

local function DrawCoins(w, nvg, l)
    RefreshView()
    local sc = (coinRoll.bounceT > 0) and (1 + 0.08 * sin(coinRoll.bounceT / 0.25 * pi)) or 1
    Theme.HudChip(nvg, l.x, l.y, l.w, l.h, "ic_coin", coinRoll.str, true, sc,
        (coinFx.t < 0.35) and TC.amberDk or TC.textDk)
end

local function DrawRep(w, nvg, l)
    local v = RefreshView()
    Theme.HudChip(nvg, l.x, l.y, l.w, l.h, "ic_rep", v.rep, false, 1, TC.textDk)
end

local function DrawDay(w, nvg, l)
    local v = RefreshView()
    Theme.SkyDial(nvg, l.x + l.w * 0.5, l.y + l.h * 0.5, 15, State.data.dayTime / Config.DAY_LENGTH, v.day)
end

local TUT_TEXTS = {
    [0] = "① 点右下「装修」买并摆好 收银台·书架·阅读桌",
    [1] = "② 点底栏正中「开盲盒」进第一批书",
    [2] = "③ 点底栏「书库」或店里书架上架新书",
}

local function DrawHint(w, nvg, l)
    if cur or World.buildMode or GetOnboardStage() > 0 or (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) or World.phase == "closed" then return end
    local tutStep = State.data and (State.data.tutorialStep or 0) or 3
    local text
    if not State.IsShopReady() then
        text = TUT_TEXTS[0]
    elseif tutStep < 3 and World.phase == "open" and TUT_TEXTS[tutStep] then
        text = TUT_TEXTS[tutStep]
    else
        text = World.HINTS[World.hint]
    end
    if not text then return end
    local tw = Pix.TextWidth(text, 12, true, true) + 30
    local x = l.x + (l.w - tw) * 0.5
    if nvgRoundedRect then
        nvgBeginPath(nvg); nvgRoundedRect(nvg, x, l.y, tw, 22, 11)
        nvgFillColor(nvg, Pix.rgba(TC.woodDk, 220)); nvgFill(nvg)
    else
        Pix.RectF(nvg, x, l.y, tw, 22, TC.woodDk, 220)
    end
    local blink = (floor(hudT * 2.5) % 2 == 0)
    nvgBeginPath(nvg); nvgCircle(nvg, x + 12, l.y + 11, 3.5)
    nvgFillColor(nvg, Pix.rgba(blink and TC.amberHi or TC.amberDk, 255)); nvgFill(nvg)
    Pix.UiText(nvg, x + 20, l.y + 4, text, 12, TC.cream, "left", OPT_L)
end

local function DrawToast(w, nvg, l)
    -- 同时在此浮层绘制飞往金币槽的屏幕粒子（0.5s 贝塞尔）
    for i = 1, MAX_FLY do
        local p = flyCoins[i]
        if p.alive then
            local u = min(1, p.t / p.dur)
            local inv = 1 - u
            local fx = inv * inv * p.sx + 2 * inv * u * p.cx + u * u * p.tx
            local fy = inv * inv * p.sy + 2 * inv * u * p.cy + u * u * p.ty
            Theme.Icon(nvg, "ic_coin", fx, fy - l.y, 16)
        end
    end
    if toast.t > 0 then
        local a = (toast.t > 0.3) and 255 or floor(255 * toast.t / 0.3)
        local tw = Pix.TextWidth(toast.text, 13, true, true) + 32
        local x = l.x + (l.w - tw) * 0.5
        if nvgRoundedRect then
            nvgBeginPath(nvg); nvgRoundedRect(nvg, x, l.y, tw, 28, 14)
            nvgFillColor(nvg, Pix.rgba(TC.woodDk, floor(a * 0.9))); nvgFill(nvg)
        else
            Pix.RectF(nvg, x, l.y, tw, 28, TC.woodDk, floor(a * 0.9))
        end
        OPT_OUTLINE.alpha = a
        Pix.UiText(nvg, x + tw * 0.5, l.y + 6, toast.text, 13, TC.cream, "center", OPT_OUTLINE)
        OPT_OUTLINE.alpha = 255
    end
end

local function DrawDayBanner(w, nvg, l)
    if cur or World.buildMode then return end
    local evText = Events.BannerText()
    local text = evText
    if not text then
        if World.phase == "night" then
            text = banner.nightText or "已打烊 · 点此看日报"
        elseif banner.t > 0 and banner.report then
            text = banner.text
        end
    end
    if not text then return end
    local tw = min(l.w - 24, Pix.TextWidth(text, 13, true, true) + 32)
    local x = l.x + (l.w - tw) * 0.5
    if nvgRoundedRect then
        nvgBeginPath(nvg); nvgRoundedRect(nvg, x, l.y, tw, 26, 13)
        nvgFillColor(nvg, Pix.rgba(TC.wine, 240)); nvgFill(nvg)
    else
        Pix.RectF(nvg, x, l.y, tw, 26, TC.wine, 240)
    end
    Pix.UiText(nvg, x + tw * 0.5, l.y + 5, text, 13, TC.amberHi, "center", OPT_OUTLINE)
end

local function OnBannerTap()
    if Events.Count() > 0 and not World.buildMode and not cur then
        Audio.Play("click", 0.65)
        Hud.OpenEvent()
    elseif World.phase == "night" and not World.buildMode and not cur then
        banner.t = 0
        Hud.OpenSummary(banner.report or World.lastReport)
    elseif banner.t > 0 and banner.report then
        banner.t = 0
        Hud.OpenSummary(banner.report)
    end
end

local function DrawNavBg(w, nvg, l)
    navBarLayoutY = l.y
    Theme.NavBar(nvg, l.x, l.y, l.w, l.h)
end

local navLift = { 0, 0, 0, 0, 0 }
local centerBouncePhase = 0

local function NavButton(idx, iconName, label, activeKind, badgeFn)
    return function(w, nvg, l)
        local active = (cur ~= nil and cur.kind == activeKind)
        Theme.NavTab(nvg, l.x, l.y, l.w, l.h, iconName, label, active, badgeFn and badgeFn() or nil, navLift[idx])
    end
end

local function DrawCenterOpenBox(w, nvg, l)
    local v = RefreshView()
    local cy = l.y + 16
    Theme.NavCenter(nvg, l.x + l.w * 0.5, cy, 24.5, v.minBoxTxt, v.canAffordMinBox, centerBouncePhase)
    Pix.UiText(nvg, l.x + l.w * 0.5, l.y + l.h - 15.5, "开盲盒", 11, v.canAffordMinBox and TC.amberHi or TC.cream, "center", OPT_OUTLINE)
end

local function BadgeBooks()
    local v = RefreshView()
    return (v.inv > 0 and v.empty > 0) and v.inv or nil
end
local function BadgeUp()
    return ((RefreshView().upMask & ~seenUpMask) ~= 0) and 0 or nil
end
local function BadgeMall()
    return nil
end
local function BadgeMore()
    return (Save.localFail or (Save.cloudFail and Save.cloudAvailable) or RefreshView().dotNotice) and 0 or nil
end

-- ---------------------------------------------------------------------------
-- 自由建造 HUD（预创建控件树，靠 Show/Hide 切换，零分配）
-- ---------------------------------------------------------------------------
local sceneRef_ = nil
local navBar_, btnBuild_, btnOpenDay_, buildTopBar_, buildAction_, buildDock_ = nil, nil, nil, nil, nil, nil
local lastOpenBtnVis = nil
local BUILD_TABS = { "必需", "功能", "装饰", "仓库" }
local BUILD_CATS = { "core", "func", "decor" }
local DOCK_PER_PAGE = 4
local buildUi = {
    active = false,
    tab = 1,
    page = 1,
    selectedUid = nil,
    placingType = nil,
    placingRot = 0,
    ghostC = 4,
    ghostR = 16,
    ghostValid = false,
    ghostReason = nil,
    isMoving = false,
    ver = -1,
    listTab = -1,
    list = {},
    decorTxt = "氛围 +0",
    readyStr = "收银0/1  书架0/1  桌椅0/1",
    pageStr = "1/1",
    costStr = {},
    ownedStr = {},
    slotSprite = {},
    selName = "",
}

local function HitTestCanvas(w, event)
    if not w or not event or not w.nHits then return nil end
    for k = w.nHits, 1, -1 do
        local h = w.hits[k]
        if In(event.x, event.y, h.x, h.y, h.w, h.h) then
            return h
        end
    end
    return nil
end

local HitCanvas = UI.Widget:Extend("HitCanvas")
function HitCanvas:Init(props)
    props = props or {}
    props.onPointerDown = function(event, widget)
        widget.down = true
        widget.downX = event and event.x or -1
        widget.downY = event and event.y or -1
    end
    props.onPointerUp = function(event, widget) widget.down = false end
    props.onPointerLeave = function(event, widget) widget.down = false end
    props.onClick = function(widget, event)
        local h = HitTestCanvas(widget, event)
        if h and widget.props.onHit then
            Audio.Play("click", 0.6)
            widget.props.onHit(h.kind, h.i)
        end
    end
    UI.Widget.Init(self, props)
    self.hits = {}
    self.nHits = 0
    self.down = false
    self.downX, self.downY = -1, -1
end

function HitCanvas:Render(nvg)
    self.nHits = 0
    local draw = self.props.draw
    if draw then draw(self, nvg, self:GetAbsoluteLayout()) end
end

local function SyncBuildToScene()
    if sceneRef_ and sceneRef_.ApplyBuildState then
        sceneRef_:ApplyBuildState(buildUi)
    end
end

local function RevalidateGhost()
    if not buildUi.placingType then
        buildUi.ghostValid = false
        buildUi.ghostReason = nil
        return
    end
    local ignore = buildUi.isMoving and buildUi.selectedUid or nil
    local cand = {
        uid = ignore,
        type = buildUi.placingType,
        c = buildUi.ghostC,
        r = buildUi.ghostR,
        rot = buildUi.placingRot,
    }
    local ok, reason = Map.ValidatePlacement(State.data.layout, State.data.zones, cand, ignore)
    buildUi.ghostValid = ok
    buildUi.ghostReason = reason
end

local function RefreshBuildUi()
    if buildUi.ver == State.version and buildUi.listTab == buildUi.tab then return buildUi end
    buildUi.ver = State.version
    buildUi.listTab = buildUi.tab

    local cnt = 0
    if buildUi.tab == 4 then
        for _, f in ipairs(Config.FURNITURE) do
            if State.BagCount(f.id) > 0 then
                cnt = cnt + 1
                buildUi.list[cnt] = f
            end
        end
    else
        local cat = BUILD_CATS[buildUi.tab] or "core"
        for _, f in ipairs(Config.FURNITURE) do
            if f.category == cat then
                cnt = cnt + 1
                buildUi.list[cnt] = f
            end
        end
    end
    for k = cnt + 1, #buildUi.list do buildUi.list[k] = nil end

    local pages = max(1, (cnt + DOCK_PER_PAGE - 1) // DOCK_PER_PAGE)
    if buildUi.page > pages then buildUi.page = pages end
    buildUi.pageStr = buildUi.page .. "/" .. pages

    local cN = State.CountPlaced("counter")
    local sN = State.CountPlaced("shelf") + State.CountPlaced("book_table")
    local tN = State.CountPlaced("read_table")
    local used, cap = State.FurnitureUsed(), State.FurnitureCap()
    buildUi.readyStr = "收银" .. min(1, cN) .. "/1  书架" .. min(1, sN) .. "/1  桌椅" .. min(1, tN) .. "/1"
    buildUi.furnStr = used .. "/" .. cap
    buildUi.setupLine = buildUi.readyStr .. " (" .. buildUi.furnStr .. ")"
    buildUi.custLine = "家具 " .. buildUi.furnStr .. " · 客流上限 " .. State.CustomerCap() .. "人"
    buildUi.decorTxt = "氛围 " .. State.DecorScore()
    buildUi.decorLine = buildUi.decorTxt .. ((used >= cap) and " · 已满，请点底栏「升级→扩建」" or " · 多摆家具吸更多客")

    for i = 1, cnt do
        local f = buildUi.list[i]
        local bag = State.BagCount(f.id)
        local placed = State.CountPlaced(f.id)
        if bag > 0 then
            buildUi.costStr[i] = "仓×" .. bag
        elseif f.maxCount and placed >= f.maxCount then
            buildUi.costStr[i] = "已满"
        elseif f.layer ~= "rug" and used >= cap then
            buildUi.costStr[i] = "需扩建"
        else
            buildUi.costStr[i] = "¥" .. State.FurnitureCost(f.id)
        end
        buildUi.ownedStr[i] = placed .. "/" .. (f.maxCount or 9)
    end

    buildUi.selName = ""
    if buildUi.selectedUid then
        for _, it in ipairs(State.data.layout or {}) do
            if it.uid == buildUi.selectedUid then
                local def = Config.Find(Config.FURNITURE, it.type)
                buildUi.selName = def and def.name or it.type
                break
            end
        end
    elseif buildUi.placingType then
        local def = Config.Find(Config.FURNITURE, buildUi.placingType)
        buildUi.selName = def and def.name or buildUi.placingType
    end
    return buildUi
end

local function SyncOpenDayVisibility()
    if not btnOpenDay_ then return end
    local show = (not buildUi.active) and (World.phase == "night") and (cur == nil)
        and not (boxFx_ and boxFx_:IsActive()) and not (showcase_ and showcase_:IsActive())
    if show ~= lastOpenBtnVis then
        lastOpenBtnVis = show
        if show then btnOpenDay_:Show() else btnOpenDay_:Hide() end
    end
end

local function SyncBuildVisibility()
    local on = buildUi.active
    if navBar_ then if on then navBar_:Hide() else navBar_:Show() end end
    if btnBuild_ then if on then btnBuild_:Hide() else btnBuild_:Show() end end
    if Hud._v22.btnOuting then if on then Hud._v22.btnOuting:Hide() else Hud._v22.btnOuting:Show() end end
    Hud._v22.SyncSalonVisibility(on, cur, boxFx_, showcase_)
    SyncOpenDayVisibility()
    if buildTopBar_ then if on then buildTopBar_:Show() else buildTopBar_:Hide() end end
    if buildDock_ then if on then buildDock_:Show() else buildDock_:Hide() end end
    if buildAction_ then
        local showAct = on and (buildUi.selectedUid ~= nil or buildUi.placingType ~= nil)
        if showAct then buildAction_:Show() else buildAction_:Hide() end
    end
end

function Hud.EnterBuildMode()
    if cur then Close() end
    if (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) then return false end
    if not World.EnterBuildMode() then return false end
    buildUi.active = true
    buildUi.selectedUid = nil
    buildUi.placingType = nil
    buildUi.isMoving = false
    if GetOnboardStage() >= 2 then
        buildUi.tab = 1
        buildUi.page = 1
    end
    buildUi.ver = -1
    SyncBuildVisibility()
    SyncBuildToScene()
    return true
end

function Hud.ExitBuildMode(force)
    if not buildUi.active then return end
    if not force and not State.IsShopReady() then
        Hud.Toast("请先摆好 收银台·书架·阅读桌 才能营业")
        return
    end
    buildUi.active = false
    buildUi.selectedUid = nil
    buildUi.placingType = nil
    buildUi.isMoving = false
    World.ExitBuildMode()
    if State.IsShopReady() then
        State.AdvanceTutorial(0)
        SaveNow(false)
    end
    SyncBuildVisibility()
    SyncBuildToScene()
end

function Hud.IsBuildMode()
    return buildUi.active
end

function Hud.BindScene(sc)
    sceneRef_ = sc
    if sc then
        sc.onBuildTapTile = function(c, r) Hud.OnBuildTapTile(c, r) end
        sc.onBuildDragTile = function(c, r) Hud.OnBuildDragTile(c, r) end
        SyncBuildToScene()
    end
end

function Hud.OnBuildDragTile(c, r)
    if not buildUi.active or not buildUi.placingType then return end
    buildUi.ghostC, buildUi.ghostR = c, r
    RevalidateGhost()
    SyncBuildToScene()
end

function Hud.OnBuildTapTile(c, r)
    if not buildUi.active then return end
    if buildUi.placingType then
        buildUi.ghostC, buildUi.ghostR = c, r
        RevalidateGhost()
        SyncBuildToScene()
        return
    end
    local it = Map.ItemAt(c, r)
    if it then
        buildUi.selectedUid = it.uid
        buildUi.isMoving = false
        buildUi.ver = -1
        Audio.Play("click", 0.55)
    else
        buildUi.selectedUid = nil
    end
    SyncBuildVisibility()
    SyncBuildToScene()
end

local function StartPlaceFurniture(f)
    local ok, _, err = State.CanBuyFurniture(f.id)
    if not ok then
        Hud.Toast(err or "不可摆放")
        return false
    end
    local gc, gr = Map.FindAutoSpot(State.data.layout, State.data.zones, f.id, 0)
    if not gc then
        Hud.Toast("空位不足，请先收起部分家具或扩建")
        return false
    end
    buildUi.selectedUid = nil
    buildUi.isMoving = false
    buildUi.placingType = f.id
    buildUi.placingRot = 0
    buildUi.ghostC = gc
    buildUi.ghostR = gr
    buildUi.ver = -1
    RevalidateGhost()
    SyncBuildVisibility()
    SyncBuildToScene()
    return true
end

GetOnboardStage = function()
    local d = State.data
    if not d or d.openedOnce then return 0 end
    if not buildUi.active then return 1 end
    if State.CountPlaced("counter") < 1 then return 2 end
    if (State.CountPlaced("shelf") + State.CountPlaced("book_table")) < 1 then return 3 end
    if State.CountPlaced("read_table") < 1 then return 4 end
    return 5
end

local ONBOARD_STEP_TAG = { "新手引导 1/5", "新手引导 2/5", "新手引导 3/5", "新手引导 4/5", "新手引导 5/5" }
local function OnboardGuideInfo()
    local st = GetOnboardStage()
    if st <= 0 then return 0, nil, nil, nil, nil end
    if st == 1 then
        return 1, nil, ONBOARD_STEP_TAG[1], "欢迎开张！点右下「装修」", "先建好必备 3 件家具吧～"
    elseif st == 2 then
        if buildUi.placingType == "counter" then
            return 2, "counter", ONBOARD_STEP_TAG[2], "拖动调位置，点「确认摆放」", "先把收银台放置好！"
        end
        return 2, "counter", ONBOARD_STEP_TAG[2], "点底部高亮「收银台」(¥40)", "顾客结账借书都需要它"
    elseif st == 3 then
        if buildUi.placingType == "shelf" then
            return 3, "shelf", ONBOARD_STEP_TAG[3], "选好位置点「确认摆放」", "放好书架后会自动上架初始书"
        end
        return 3, "shelf", ONBOARD_STEP_TAG[3], "点底部高亮「橡木书架」(¥30)", "用来陈列和出售各类图书"
    elseif st == 4 then
        if buildUi.placingType == "read_table" then
            return 4, "read_table", ONBOARD_STEP_TAG[4], "点「确认摆放」放好阅读桌", "必备设施就全部备齐啦！"
        end
        return 4, "read_table", ONBOARD_STEP_TAG[4], "点底部高亮「阅读桌椅」(¥35)", "供读者坐下看书与享用饮品"
    else
        return 5, nil, ONBOARD_STEP_TAG[5], "必备已齐！点右上「开门营业」", "开业后打烊期即可自由 DIY！"
    end
end

local function DrawGuideBox(w, nvg, l)
    local st, _, tag, l1, l2 = OnboardGuideInfo()
    if st <= 0 or cur or (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) then return end
    local gh = 54
    local gx = l.x + 10
    local gw = l.w - 20
    local gy = (st == 1) and (l.y + l.h - 108) or (l.y + 66)
    Theme.Panel(nvg, gx, gy, gw, gh, 0.96)
    if not Art.Sub(nvg, "char_manager", 0, 0, 48, 64, gx + 11, gy + 7, 30, 40, 1) then
        Theme.Icon(nvg, "ic_clerk", gx + 26, gy + 27, 22)
    end
    local tx = gx + 52
    local twBadge = 74
    if nvgRoundedRect then
        nvgBeginPath(nvg); nvgRoundedRect(nvg, tx, gy + 7, twBadge, 16, 6)
        nvgFillColor(nvg, Pix.rgba(TC.amber, 235)); nvgFill(nvg)
    else
        Pix.RectF(nvg, tx, gy + 7, twBadge, 16, TC.amber, 235)
    end
    Pix.UiText(nvg, tx + twBadge * 0.5, gy + 8, tag, 10, TC.woodDk, "center", OPT_CB)
    Pix.UiText(nvg, tx + twBadge + 6, gy + 8, l1, 12, TC.wine, "left", OPT_LB)
    Pix.UiText(nvg, tx, gy + 29, l2, 12, TC.textDk, "left", OPT_L)
end

local function HandleBuildActionHit(kind, i)
    if kind == "confirm" then
        if not buildUi.placingType then return end
        if not buildUi.ghostValid then
            Hud.Toast(buildUi.ghostReason or "此处不可摆放")
            return
        end
        if buildUi.isMoving then
            local ok, res = State.MoveFurniture(buildUi.selectedUid, buildUi.ghostC, buildUi.ghostR, buildUi.placingRot)
            if ok then
                Audio.Play("stock", 0.7)
                buildUi.placingType = nil
                buildUi.isMoving = false
                Hud.Toast("调整成功")
            else
                Hud.Toast(res or "移动失败")
            end
        else
            local wasReady = State.IsShopReady()
            local ok, res = State.PlaceNewFurniture(buildUi.placingType, buildUi.ghostC, buildUi.ghostR, buildUi.placingRot)
            if ok then
                Audio.Play("stock", 0.75)
                buildUi.placingType = nil
                buildUi.selectedUid = res.uid
                if not wasReady and State.IsShopReady() then
                    Hud.Toast("必备家具已齐！点右上「开门营业」")
                else
                    Hud.Toast("摆放成功")
                end
            else
                Hud.Toast(res or "摆放失败")
            end
        end
    elseif kind == "move" then
        if not buildUi.selectedUid then return end
        for _, it in ipairs(State.data.layout or {}) do
            if it.uid == buildUi.selectedUid then
                buildUi.isMoving = true
                buildUi.placingType = it.type
                buildUi.placingRot = it.rot or 0
                buildUi.ghostC = it.c
                buildUi.ghostR = it.r
                RevalidateGhost()
                break
            end
        end
    elseif kind == "rotate" then
        if buildUi.placingType then
            local def = Config.Find(Config.FURNITURE, buildUi.placingType)
            if not def or not def.rotatable then
                Hud.Toast("此家具无需旋转")
                return
            end
            buildUi.placingRot = (buildUi.placingRot + 1) % 2
            RevalidateGhost()
        elseif buildUi.selectedUid then
            for _, it in ipairs(State.data.layout or {}) do
                if it.uid == buildUi.selectedUid then
                    local def = Config.Find(Config.FURNITURE, it.type)
                    if not def or not def.rotatable then
                        Hud.Toast("此家具无需旋转")
                        return
                    end
                    local ok, msg = State.MoveFurniture(it.uid, it.c, it.r, ((it.rot or 0) + 1) % 2)
                    if ok then
                        Audio.Play("stock", 0.65)
                    else
                        Hud.Toast(msg or "空间不足无法旋转")
                    end
                    break
                end
            end
        end
    elseif kind == "store" then
        if GetOnboardStage() > 0 then
            Hud.Toast("请先完成开店引导再收回家具")
            return
        end
        if not buildUi.selectedUid then return end
        local ok, ret = State.StoreFurniture(buildUi.selectedUid)
        if ok then
            Audio.Play("click", 0.65)
            buildUi.selectedUid = nil
            buildUi.placingType = nil
            buildUi.isMoving = false
            if (ret or 0) > 0 then
                Hud.Toast("已收回仓库 · " .. ret .. "本书已回书库")
            else
                Hud.Toast("已收回仓库（下次免费摆放）")
            end
        end
    elseif kind == "cancel" then
        buildUi.placingType = nil
        buildUi.isMoving = false
        buildUi.selectedUid = nil
    end
    buildUi.ver = -1
    SyncBuildVisibility()
    SyncBuildToScene()
end

local function HandleBuildDockHit(kind, i)
    local st, targetId = OnboardGuideInfo()
    if kind == "tab" then
        if st >= 2 and i ~= 1 then
            Hud.Toast("先完成开店引导，开业后解锁全部DIY分类")
            return
        end
        buildUi.tab = i
        buildUi.page = 1
        buildUi.ver = -1
    elseif kind == "prev" then
        if buildUi.page > 1 then
            buildUi.page = buildUi.page - 1
            buildUi.ver = -1
        end
    elseif kind == "next" then
        local b = RefreshBuildUi()
        local pages = max(1, (#b.list + DOCK_PER_PAGE - 1) // DOCK_PER_PAGE)
        if buildUi.page < pages then
            buildUi.page = buildUi.page + 1
            buildUi.ver = -1
        end
    elseif kind == "item" then
        local b = RefreshBuildUi()
        local f = b.list[i]
        if f then
            if st >= 2 and st <= 4 and targetId and f.id ~= targetId then
                Hud.Toast("请按引导先摆放当前高亮家具")
                return
            elseif st == 5 then
                Hud.Toast("必备设施已齐！请先点右上「开门营业」")
                return
            end
            StartPlaceFurniture(f)
        end
    end
end

local function DrawBuildFloatingBtn(w, nvg, l)
    if cur or World.buildMode or (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) then return end
    local locked = (World.phase == "open" or World.phase == "closing")
    if locked then
        Theme.Button(nvg, l.x, l.y, l.w, l.h, "cream", nil, true, false)
        Sprites.Icon(nvg, "lock", l.x + 8, l.y + 10, 1.15)
        Pix.UiText(nvg, l.x + 25, l.y + 9, "打烊装修", 11, TC.textSub, "left", OPT_LB)
        return
    end
    local needSetup = not State.IsShopReady()
    local style = needSetup and "buy" or "orange"
    Theme.Button(nvg, l.x, l.y, l.w, l.h, style, nil, false, w.pressed)
    Theme.Icon(nvg, "ic_upgrade", l.x + 17, l.y + 17, 18)
    Pix.UiText(nvg, l.x + 30, l.y + 9, "装修", 13, TC.textLt, "left", OPT_OUTLINE)
end

local function DrawOpenDayFloatingBtn(w, nvg, l)
    if cur or World.buildMode or World.phase ~= "night"
        or (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) then return end
    Theme.Button(nvg, l.x, l.y, l.w, l.h, "green", "开门营业", false, w.pressed)
end

local function DrawOutingFloatingBtn(w, nvg, l)
    if cur or World.buildMode or (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) then return end
    Hud._v22.SyncOutingBadge()
    local active = Hud._v22.outingRed
    local style = active and "green" or "cream"
    Theme.Button(nvg, l.x, l.y, l.w, l.h, style, nil, false, w.pressed)
    if not Art.Icon2(nvg, "ic_outing", l.x + 16, l.y + 17, 21, 1) then
        Theme.Icon(nvg, "ic_books", l.x + 16, l.y + 17, 17)
    end
    Pix.UiText(nvg, l.x + 30, l.y + 4, "盛事", 11.5, active and TC.textLt or TC.woodDk, "left", active and OPT_OUTLINE or OPT_LB)
    Pix.UiText(nvg, l.x + 30, l.y + 19, Hud._v22.outingSub, 9.5, active and TC.textLt or TC.amberDk, "left", active and OPT_OUTLINE or OPT_L)
    if active then
        Theme.BadgeRed(nvg, l.x + l.w - 4, l.y + 4, nil, 1)
    end
end

Hud._v22.DrawSalonFloatingBtn = function(w, nvg, l)
    if cur or World.buildMode or (boxFx_ and boxFx_:IsActive()) or (showcase_ and showcase_:IsActive()) then return end
    if not Hud._v22.Salon.IsSalonDay() then return end
    Hud._v22.SyncSalonBadge()
    local style = Hud._v22.salonStyle
    local lit = (style == "green" or style == "primary")
    Theme.Button(nvg, l.x, l.y, l.w, l.h, style, nil, false, w.pressed)
    Pix.UiText(nvg, l.x + l.w * 0.5, l.y + 4, "沙龙", 11.5, lit and TC.textLt or TC.woodDk, "center", lit and OPT_OUTLINE or OPT_CB)
    Pix.UiText(nvg, l.x + l.w * 0.5, l.y + 19, Hud._v22.salonSub, 9.5, lit and TC.textLt or TC.amberDk, "center", lit and OPT_OUTLINE or OPT_C)
    if Hud._v22.salonRed then
        Theme.BadgeRed(nvg, l.x + l.w - 4, l.y + 4, nil, 1)
    end
end

local function DrawBuildTopBar(w, nvg, l)
    local b = RefreshBuildUi()
    Theme.Panel(nvg, l.x, l.y, l.w, l.h, 0.96)
    local ready = State.IsShopReady()
    if ready then
        Pix.UiText(nvg, l.x + 14, l.y + 12, b.custLine or "自由摆放中 · 点家具调整", 12, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, l.x + 14, l.y + 31, b.decorLine or b.decorTxt, 11, TC.amberDk, "left", OPT_L)
    else
        Pix.UiText(nvg, l.x + 14, l.y + 12, "需摆齐开店必备 3 件：", 12, TC.wine, "left", OPT_LB)
        Pix.UiText(nvg, l.x + 14, l.y + 31, b.setupLine or b.readyStr, 11, TC.textDk, "left", OPT_L)
    end
    local btnLabel = (World.phase == "setup" or not State.data.openedOnce) and "开门营业" or "完成装修"
    local bx, by, bw, bh = l.x + l.w - 96, l.y + 11, 84, 34
    Theme.Button(nvg, bx, by, bw, bh, ready and "green" or "disabled", btnLabel, false, w.down and In(w.downX, w.downY, bx, by, bw, bh))
    AddHit(w, "finish", 1, bx, by, bw, bh)
end

local function SelectedFurnType(b)
    if b.placingType then return b.placingType end
    if b.selectedUid then
        for _, it in ipairs(State.data.layout or {}) do
            if it.uid == b.selectedUid then return it.type end
        end
    end
    return nil
end

local function DrawBuildActions(w, nvg, l)
    local b = RefreshBuildUi()
    Theme.Panel(nvg, l.x, l.y, l.w, l.h, 0.95)
    local x = l.x + 10
    Pix.UiText(nvg, x, l.y + 11, b.selName, 12, TC.textDk, "left", OPT_LB)
    local st, targetId = OnboardGuideInfo()
    local selType = SelectedFurnType(b)
    local selDef = selType and Config.Find(Config.FURNITURE, selType)
    x = l.x + l.w - 6
    local function PutBtn(kind, txt, style, bw, highlight)
        x = x - bw - 4
        local by = l.y + 5
        Theme.Button(nvg, x, by, bw, 28, style, txt, false, w.down and In(w.downX, w.downY, x, by, bw, 28))
        if highlight then DrawPulseHighlight(nvg, x, by, bw, 28, 7) end
        AddHit(w, kind, 1, x, by, bw, 28)
    end
    PutBtn("cancel", "取消", "cream", 48, false)
    if b.selectedUid and not b.placingType and st == 0 then
        PutBtn("store", "收回", "orange", 48, false)
    end
    if selDef and selDef.rotatable then
        PutBtn("rotate", "旋转", "blue", 48, false)
    end
    if b.placingType then
        local hi = (st >= 2 and st <= 4 and b.placingType == targetId and b.ghostValid)
        PutBtn("confirm", b.ghostValid and "确认摆放" or "不可放", b.ghostValid and "green" or "disabled", 72, hi)
    else
        PutBtn("move", "移动", "primary", 48, false)
    end
end

local function DrawBuildTabPill(nvg, x, y, w, h, label, active, locked)
    if nvgRoundedRect then
        nvgBeginPath(nvg); nvgRoundedRect(nvg, x, y, w, h, 8)
        if active and nvgLinearGradient then
            nvgFillPaint(nvg, nvgLinearGradient(nvg, x, y, x, y + h, Pix.rgba(TC.amberHi, 255), Pix.rgba(TC.amber, 255)))
        else
            nvgFillColor(nvg, Pix.rgba(active and TC.amber or TC.wood, locked and 125 or (active and 255 or 210)))
        end
        nvgFill(nvg)
    else
        Pix.RectF(nvg, x, y, w, h, active and TC.amber or TC.wood, locked and 125 or 235)
    end
    local fs = active and 14 or 13
    local ty = y + floor((h - fs) * 0.5) - 1
    Pix.UiText(nvg, x + w * 0.5, ty, label, fs, active and TC.textDk or TC.cream, "center",
        active and OPT_CB or (locked and OPT_DIM or OPT_C))
end

local function DrawBuildDock(w, nvg, l)
    local b = RefreshBuildUi()
    local st, targetId = OnboardGuideInfo()
    Theme.NavBar(nvg, l.x, l.y, l.w, l.h)
    local tabY = l.y + 10
    local tw, tabH, tGap = 54, 26, 4
    for i = 1, 4 do
        local tx = l.x + 8 + (i - 1) * (tw + tGap)
        local locked = (st >= 2 and i ~= 1)
        DrawBuildTabPill(nvg, tx, tabY, tw, tabH, BUILD_TABS[i], b.tab == i, locked)
        AddHit(w, "tab", i, tx, tabY, tw, tabH)
    end
    local pagerW = 84
    local px0 = l.x + l.w - pagerW - 6
    Theme.Button(nvg, px0, tabY + 1, 24, 24, "cream", "<", false, false)
    AddHit(w, "prev", 1, px0, tabY + 1, 24, 24)
    Pix.UiText(nvg, px0 + 42, tabY + 6, b.pageStr, 12, TC.cream, "center", OPT_CB)
    Theme.Button(nvg, px0 + 60, tabY + 1, 24, 24, "cream", ">", false, false)
    AddHit(w, "next", 1, px0 + 60, tabY + 1, 24, 24)

    local gy = l.y + 42
    local cw = floor((l.w - 16 - 18) / 4)
    local ch = l.h - 50
    local base = (b.page - 1) * DOCK_PER_PAGE
    if #b.list == 0 then
        Pix.UiText(nvg, l.x + l.w * 0.5, gy + ch * 0.4, "仓库暂无收回的家具", 13, TC.cream, "center", OPT_C)
        return
    end
    for k = 1, DOCK_PER_PAGE do
        local idx = base + k
        local f = b.list[idx]
        if f then
            local cx = l.x + 8 + (k - 1) * (cw + 6)
            local sel = (b.placingType == f.id)
            local isGuideTarget = (st >= 2 and st <= 4 and f.id == targetId)
            local dimmed = (st >= 2 and (not isGuideTarget))
            Cell(nvg, cx, gy, cw, ch, sel or isGuideTarget)
            local boxW, boxH = cw - 14, ch - 42
            local meta = Art.Meta(f.sprite)
            local sw, sh = meta and meta.w or 1, meta and meta.h or 1
            local scale = min(boxW / sw, boxH / sh)
            local dw, dh = max(8, floor(sw * scale)), max(8, floor(sh * scale))
            local dx = cx + floor((cw - dw) * 0.5)
            local dy = gy + 4 + floor((boxH - dh) * 0.5)
            local drawn = Art.Draw(nvg, f.sprite, dx, dy, dw, dh, dimmed and 0.45 or 1)
            if not drawn then
                Theme.Icon(nvg, "ic_shelf", cx + cw * 0.5, gy + boxH * 0.5 + 4, 24)
            end
            Pix.UiText(nvg, cx + cw * 0.5, gy + ch - 34, f.name, 12, TC.textDk, "center", OPT_CARD_NM)
            local afford = State.CanBuyFurniture(f.id)
            local canFree = (State.BagCount(f.id) > 0 or afford)
            Pix.RectF(nvg, cx + 6, gy + ch - 19, cw - 12, 16, canFree and COL_NET_POS or COL_NET_NEG, dimmed and 140 or 230)
            Pix.UiText(nvg, cx + cw * 0.5, gy + ch - 18, b.costStr[idx] or "", 12, canFree and TC.greenDk or TC.wine, "center", OPT_CB)
            if dimmed then
                Pix.RectF(nvg, cx + 1, gy + 1, cw - 2, ch - 2, COL_LOCK_OV, 75)
            end
            AddHit(w, "item", idx, cx, gy, cw, ch)
        end
    end
end

Hud._ClickBuildKind = HandleBuildActionHit
Hud._ClickDockKind = HandleBuildDockHit
Hud._OnboardStage = function() return GetOnboardStage() end
Hud._ClickBanner = OnBannerTap

-- ---------------------------------------------------------------------------
-- 构建（只调用一次）
-- ---------------------------------------------------------------------------
local function NavTap(openFn, allowGuide)
    return function()
        if not allowGuide and GetOnboardStage() == 1 then
            Hud.Toast("请先点右下「装修」完成开店引导")
            return
        end
        Audio.Play("click", 0.65)
        openFn()
    end
end

function Hud.Build(sceneView)
    Hud.BindScene(sceneView)

    modal_ = Modal {
        id = "modal", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        pointerEvents = "auto", onClick = ModalClick,
    }
    modal_:Hide()

    boxFx_ = BoxFx {
        id = "boxFx", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        pointerEvents = "auto",
    }
    showcase_ = Showcase {
        id = "showcase", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        pointerEvents = "auto",
    }
    showcase_:Hide()
    boxFx_:SetShowcase(showcase_)
    boxFx_.onCollect = function()
        SyncPause()
        Hud.Toast("新书入库 去书架上架")
    end
    boxFx_.onAgain = function(id, pullCount) OpenBox(id, pullCount) end
    boxFx_:Hide()

    btnBuild_ = Box {
        id = "btnBuild", position = "absolute", right = 8, bottom = 12, width = 82, height = 34,
        pointerEvents = "auto", draw = DrawBuildFloatingBtn, onClick = NavTap(Hud.EnterBuildMode, true),
    }

    Hud._v22.btnOuting = Box {
        id = "btnOuting", position = "absolute", left = 8, bottom = 12, width = 82, height = 34,
        pointerEvents = "auto", draw = DrawOutingFloatingBtn, onClick = NavTap(Hud.OpenOuting, true),
    }

    Hud._v22.btnSalon = Box {
        id = "btnSalon", position = "absolute", left = 94, bottom = 12, width = 70, height = 34,
        pointerEvents = "auto", draw = Hud._v22.DrawSalonFloatingBtn, onClick = NavTap(Hud.OpenSalon, true),
    }
    Hud._v22.btnSalon:Hide()
    Hud._v22.lastSalonBtnVis = false

    btnOpenDay_ = Box {
        id = "btnOpenDay", position = "absolute", right = 96, bottom = 12, width = 94, height = 34,
        pointerEvents = "auto", draw = DrawOpenDayFloatingBtn,
        onClick = function()
            if World.phase ~= "night" or Hud.IsBlocking() or World.buildMode then return end
            Audio.Play("doorbell", 0.75)
            World.StartNextDay()
            Hud.Toast("开门营业！")
            SaveNow(false)
        end,
    }
    btnOpenDay_:Hide()
    lastOpenBtnVis = false

    buildTopBar_ = HitCanvas {
        id = "buildTopBar", position = "absolute", left = 8, right = 8, top = 6, height = 56,
        pointerEvents = "auto", draw = DrawBuildTopBar,
        onHit = function(kind)
            if kind == "finish" then Hud.ExitBuildMode(false) end
        end,
    }
    buildTopBar_:Hide()

    buildAction_ = HitCanvas {
        id = "buildAction", position = "absolute", left = 8, right = 8, bottom = 6, height = 38,
        pointerEvents = "auto", draw = DrawBuildActions,
        onHit = HandleBuildActionHit,
    }
    buildAction_:Hide()

    navBar_ = UI.Panel {
        id = "navBar", height = 72, flexDirection = "row", alignItems = "flex-end",
        paddingLeft = 4, paddingRight = 4, paddingBottom = 6, gap = 4,
        children = {
            Box { id = "navBg", position = "absolute", left = 0, top = 0, right = 0, bottom = 0, draw = DrawNavBg },
            Box { id = "navBooks",   flexGrow = 1, flexBasis = 0, height = 58, draw = NavButton(1, "ic_books",   "书库", "books",    BadgeBooks),  onClick = NavTap(Hud.OpenBooks) },
            Box { id = "navUpgrade", flexGrow = 1, flexBasis = 0, height = 58, draw = NavButton(2, "ic_upgrade", "升级", "upgrade",  BadgeUp),     onClick = NavTap(Hud.OpenUpgrade) },
            Box { id = "navShop",    width = 68,   height = 66, draw = DrawCenterOpenBox, onClick = NavTap(Hud.OpenShop) },
            Box { id = "navMall",    flexGrow = 1, flexBasis = 0, height = 58, draw = NavButton(4, "ic_orders",  "商城", "mall",     BadgeMall),   onClick = NavTap(Hud.OpenMall) },
            Box { id = "navMore",    flexGrow = 1, flexBasis = 0, height = 58, draw = NavButton(5, "ic_more",    "更多", "settings", BadgeMore),   onClick = NavTap(Hud.OpenSettings, true) },
        },
    }

    buildDock_ = HitCanvas {
        id = "buildDock", height = 148, width = "100%",
        pointerEvents = "auto", draw = DrawBuildDock,
        onHit = HandleBuildDockHit,
    }
    buildDock_:Hide()

    return UI.SafeAreaView {
        width = "100%", height = "100%", flexDirection = "column",
        children = {
            -- 顶栏（右侧留 >= 110px 给平台胶囊；各控件 x+w <= 246 <= 360-110）
            UI.Panel {
                id = "topBar", height = 44, paddingLeft = 6, paddingRight = 6,
                flexDirection = "row", alignItems = "center", gap = 4,
                children = {
                    Box { id = "topBg", position = "absolute", left = 0, top = 0, right = 0, bottom = 0, draw = DrawTopBarBg },
                    Box { id = "pillLevel", width = 36, height = 36, draw = DrawLvBadge, onClick = NavTap(Hud.OpenLevel) },
                    Box { id = "pillCoins", width = 96, height = 28, draw = DrawCoins,   onClick = NavTap(Hud.OpenShop) },
                    Box { id = "pillRep",   width = 52, height = 28, draw = DrawRep, onClick = NavTap(function() Hud.OpenUpgrade(4) end) },
                    Box { id = "pillDay",   width = 42, height = 38, draw = DrawDay },
                },
            },
            -- 中间舞台
            UI.Panel {
                id = "stage", flexGrow = 1, flexBasis = 0, width = "100%",
                flexDirection = "column",
                children = {
                    sceneView,
                    Box { id = "hintBar",   position = "absolute", left = 0, right = 0, top = 10, height = 22, draw = DrawHint },
                    Box { id = "dayBanner", position = "absolute", left = 0, right = 0, top = 36, height = 26, draw = DrawDayBanner, onClick = OnBannerTap },
                    Box { id = "toastBar",  position = "absolute", left = 0, right = 0, top = 66, height = 28, draw = DrawToast },
                    Box { id = "guideBox",  position = "absolute", left = 0, right = 0, top = 0,  bottom = 0,  draw = DrawGuideBox },
                    btnOpenDay_,
                    btnBuild_,
                    Hud._v22.btnOuting,
                    Hud._v22.btnSalon,
                    buildTopBar_,
                    buildAction_,
                },
            },
            navBar_,
            buildDock_,
            modal_,
            boxFx_,
            showcase_,
        },
    }
end

-- ---------------------------------------------------------------------------
-- 每帧更新与测试接口
-- ---------------------------------------------------------------------------
function Hud.Tick(dt)
    hudT = hudT + dt
    Theme.auraTime = hudT
    if actCool > 0 then actCool = max(0, actCool - dt) end
    if lvPulseT > 0 then lvPulseT = max(0, lvPulseT - dt) end
    if toast.t > 0 then toast.t = max(0, toast.t - dt) end
    if banner.t > 0 then banner.t = max(0, banner.t - dt) end
    if cur then openAnimT = min(0.20, openAnimT + dt) end

    if cur and cur.kind == "welcome" and not welView.claimed then
        welView.t = min(0.8, welView.t + dt)
        local k = welView.t / 0.8
        local eased = 1 - (1 - k) * (1 - k)
        local curAmt = floor(welView.coins * eased + 0.5)
        if welView.lastShown ~= curAmt then
            welView.lastShown = curAmt
            welView.rollStr = "¥" .. Pix.NumComma(curAmt)
        end
    end

    if coinFx.t < 1.0 then coinFx.t = coinFx.t + dt end
    if coinRoll.bounceT > 0 then coinRoll.bounceT = max(0, coinRoll.bounceT - dt) end

    local coins = State.data.coins
    if coinFx.last ~= nil and coins > coinFx.last then
        coinFx.t = 0
        coinFx.text = "+" .. Pix.Num(coins - coinFx.last)
        coinRoll.bounceT = 0.25
    end
    coinFx.last = coins

    -- 顶部金币 0.35s 缓动滚动（只在数值变化时格式化一次）
    if coinRoll.init and coinRoll.cur ~= coinRoll.target then
        local diff = coinRoll.target - coinRoll.cur
        local step = diff * min(1, dt * 12)
        if math.abs(diff) < 1 then
            coinRoll.cur = coinRoll.target
        else
            coinRoll.cur = coinRoll.cur + step
        end
        local rounded = floor(coinRoll.cur + 0.5)
        if rounded ~= coinRoll.lastShown then UpdateCoinRollStr(rounded) end
    elseif not coinRoll.init then
        RefreshView()
    end

    -- 飞币粒子更新
    for i = 1, MAX_FLY do
        local p = flyCoins[i]
        if p.alive then
            p.t = p.t + dt
            if p.t >= p.dur then
                p.alive = false
                coinRoll.bounceT = 0.25
            end
        end
    end

    -- 底部栏选中动画 + 中央盲盒 2 秒周期弹跳
    local k1 = cur and cur.kind or ""
    local targets = { k1 == "books", k1 == "upgrade", false, k1 == "mall", k1 == "settings" }
    for idx = 1, 5 do
        local tgt = targets[idx] and 1 or 0
        local curV = navLift[idx]
        if curV ~= tgt then
            local dv = dt / 0.12
            navLift[idx] = (curV < tgt) and min(1, curV + dv) or max(0, curV - dv)
        end
    end
    local cyc = hudT % 2.0
    centerBouncePhase = (cyc < 0.35) and (cyc / 0.35) or 0

    if Save.status == "checking" and not cur then
        Open({ kind = "loading", closable = false })
    elseif Save.status == "ready" and cur and cur.kind == "loading" then
        Close()
    end

    if boxFx_ and boxFx_:IsActive() then boxFx_:Tick(dt) end
    if showcase_ and showcase_:IsActive() then showcase_:Tick(dt) end
    Reader.Update(dt, hudT)
    if State.pendingLevelUp then
        local lv = State.pendingLevelUp
        State.pendingLevelUp = nil
        lvPulseT = 2.5
        Audio.Play("showcase", 0.75)
        Hud.Toast("晋升 " .. lv .. "星书店！")
    end
    SyncOpenDayVisibility()
    Hud._v22.SyncSalonVisibility(buildUi.active, cur, boxFx_, showcase_)
    SyncPause()
end

function Hud.IsBlocking()
    return cur ~= nil or (boxFx_ ~= nil and boxFx_:IsActive()) or (showcase_ ~= nil and showcase_:IsActive())
end

function Hud.ResetOverlays()
    Close(true)
    if buildUi.active then Hud.ExitBuildMode(true) end
    if boxFx_ and boxFx_:IsActive() then boxFx_:Close() end
    if showcase_ and showcase_:IsActive() then showcase_:Close() end
    SyncPause()
end

function Hud.CurrentPanel() return cur and cur.kind or nil end
function Hud.BoxFx() return boxFx_ end
function Hud.Showcase() return showcase_ end
function Hud._ClickKind(kind, i)
    if not cur then return false end
    local p = Panels[cur.kind]
    if p and p.click then p.click(kind, i) return true end
    return false
end

return Hud
