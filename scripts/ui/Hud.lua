-- ============================================================================
-- Hud.lua  主界面 UI（像素风，暖灯旧书店）
--
--  布局（竖屏三段式）：SafeAreaView 列布局
--    顶栏 42px：金币 / 口碑 / 第N天+钟点（右侧 ≥110px 留空避让平台胶囊）
--    中间舞台：书店场景（flexGrow）+ 顶部提示条 + toast
--    底栏 72px（拇指区）：商店 / 书库 / 升级 / 设置，红点真实可消
--  弹窗：一个自绘 PixModal 复用所有面板（固定尺寸、遮罩 alpha 120、点击区对象池）
--    shop 盲盒商店 / books 书库 / shelf 书架上下架 / upgrade 升级 / settings 设置
--    summary 打烊结算 / confirm 二次确认 / cloudfail 云存档读取失败 / loading 读档中
--  开盒特效：BoxFx 全屏切幕（见 BoxFx.lua）
--  规则：控件树只建一次；文案按 State.version 缓存，每帧不拼字符串；任一弹窗/特效打开时 World 暂停
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local Map = require("game/Map")
local World = require("game/World")
local Save = require("game/Save")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local BoxFx = require("ui/BoxFx")

local Hud = {}
local C = Pix.C
local floor, max, min = math.floor, math.max, math.min

local COL_CELL = { 74, 48, 34 }
local COL_CELL_SEL = { 104, 68, 44 }
local COL_SLOT = { 60, 38, 28 }
local COL_INSET = { 236, 216, 176 }
local COL_TOGGLE_OFF = { 120, 104, 92 }
local PANEL_OPT = { accent = C.amber }
local MASK_A = 120
local PW_MAX = 344

local hudT = 0
local modal_, boxFx_ = nil, nil

-- ---------------------------------------------------------------------------
-- PixBox：叶子控件，Render 调 props.draw(self, nvg, layout)；可点击的带按下态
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

-- ---------------------------------------------------------------------------
-- 文案缓存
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

local RATE_TXT, BOX_BTN, BOX_COST, BOX_INFO = {}, {}, {}, {}
for _, b in ipairs(Config.BOXES) do
    RATE_TXT[b.id] = {}
    for q = 1, #Config.QUALITIES do RATE_TXT[b.id][q] = (b.rates[q] or 0) .. "%" end
    BOX_BTN[b.id] = "开盒 ¥" .. b.cost
    BOX_COST[b.id] = tostring(b.cost)
    BOX_INFO[b.id] = "每盒" .. b.count .. "本 随机书目"
end
local SHELF_TITLE = {}
for i = 1, #Map.shelves do SHELF_TITLE[i] = "书架 " .. i end
local UP_ICON = { shelf = "shelf", seat = "chair", menu = "cup", speed = "bolt", sign = "sign", clerk = "clerk" }
local DOTS = { "读取存档", "读取存档.", "读取存档..", "读取存档..." }

local view = { ver = -1, clock = -99, upMask = 0 }
local seenUpMask = 0

local function RefreshView()
    local d = State.data
    if view.ver ~= State.version then
        view.ver = State.version
        view.coins = Pix.Num(d.coins)
        view.rep = tostring(floor(d.rep))
        view.day = "第" .. d.day .. "天"
        local inv, empty = State.InvTotal(), State.TotalEmptySlots()
        view.inv, view.empty = inv, empty
        view.dotShop = d.coins >= Config.BOXES[1].cost and inv == 0 and empty > 0
        view.dotBooks = inv > 0 and empty > 0
        local mask = 0
        for i, up in ipairs(Config.UPGRADES) do
            local cost = State.UpgradeCost(up.id)
            if cost and d.coins >= cost then mask = mask | (1 << (i - 1)) end
        end
        view.upMask = mask
        seenUpMask = seenUpMask & mask           -- 买不起了的位清掉，之后再买得起会重新提醒
        local n, total = State.CollectionCount()
        view.collect = "图鉴 " .. n .. "/" .. total
        local box3 = Config.Find(Config.BOXES, 3)
        view.pity = "保底 " .. d.pity.box3 .. "/" .. (box3 and box3.pity or 0)
        view.pityV = box3 and box3.pity and (d.pity.box3 / box3.pity) or 0
    end
    local ck
    if World.phase == "closed" then
        ck = -2
    else
        local h, m = World.Clock()
        ck = h * 60 + m
    end
    if ck ~= view.clock then
        view.clock = ck
        view.time = (ck == -2) and "打烊" or string.format("%02d:%02d", ck // 60, ck % 60)
    end
    return view
end

-- 存档状态文案（设置页）
local saveView = { l1 = "", l2 = "", c1 = C.textDk, c2 = C.textDk, init = false }
local SAVE_FIELDS = { "localAt", "localFail", "cloudAt", "cloudFail", "cloudReady", "cloudBusy", "cloudAvailable" }
local function RefreshSaveView()
    -- 只有存档状态字段变化时才重建文案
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
        saveView.l1, saveView.c1 = "本地 保存失败", C.red
    else
        saveView.l1 = "本地 " .. (Save.FormatTime(Save.localAt) or "未保存")
        saveView.c1 = C.textDk
    end
    if not Save.cloudAvailable then
        saveView.l2, saveView.c2 = "云端 未接入", C.dim
    elseif Save.cloudBusy then
        saveView.l2, saveView.c2 = "云端 保存中…", C.dim
    elseif Save.cloudFail then
        saveView.l2, saveView.c2 = "云端 保存失败", C.red
    else
        saveView.l2 = "云端 " .. (Save.FormatTime(Save.cloudAt) or "未保存")
        saveView.c2 = C.textDk
    end
    return saveView
end

-- ---------------------------------------------------------------------------
-- toast / 金币跳动
-- ---------------------------------------------------------------------------
local toast = { text = "", t = 0 }
local TOAST_OPT = { fill = C.ink, fillLo = C.ink, frame = C.wood2, alpha = 255 }
local coinFx = { t = 99, text = "", last = nil }

function Hud.Toast(msg)
    toast.text = msg or ""
    toast.t = 2.2
    print("[Toast] " .. toast.text)
end

-- ---------------------------------------------------------------------------
-- 存档快捷
-- ---------------------------------------------------------------------------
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
-- 弹窗
-- ---------------------------------------------------------------------------
local Modal = UI.Widget:Extend("PixModal")
local cur = nil
local Panels = {}
local actCool = 0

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
    Pix.Rect(nvg, l.x, l.y, l.w, l.h, C.ink, MASK_A)
    local p = Panels[cur.kind]
    if p then p.draw(self, nvg, l) end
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

-- 暂停状态在开关弹窗时立即更新（不等下一帧），保证「去上架」这类关窗后立刻下的指令能执行
local function SyncPause()
    World.paused = (cur ~= nil) or (boxFx_ ~= nil and boxFx_:IsActive()) or Save.status ~= "ready"
end

local function Open(spec)
    cur = spec
    if modal_ then modal_:Show() end
    SyncPause()
end

local function Close()
    cur = nil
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
                Close()
            elseif h.kind ~= "panel" then
                -- 主操作防连点
                if (h.kind == "ok" or h.kind == "alt") and actCool > 0 then return end
                if h.kind == "ok" or h.kind == "alt" then actCool = 0.25 end
                local p = Panels[cur.kind]
                if p and p.click then p.click(h.kind, h.i) end
            end
            return
        end
    end
    if cur.closable then Close() end
end

-- ---------------------------------------------------------------- 通用绘制
local function Frame(w, nvg, l, ph, title, closable)
    local pw = min(l.w - 12, PW_MAX)
    local px = l.x + floor((l.w - pw) / 2)
    local py = l.y + floor((l.h - ph) / 2)
    Pix.Panel(nvg, px, py, pw, ph, PANEL_OPT)
    Pix.Text(nvg, px + 12, py + 8, title, 24, C.textDk, "left", 255, false)
    if closable then
        local bx, by = px + pw - 38, py + 8
        local pressed = w.down and In(w.downX, w.downY, bx - 6, by - 6, 40, 40)
        local dy = Pix.Button(nvg, bx, by, 28, 28, "normal", pressed)
        Pix.Text(nvg, bx + 14, by + 7 + dy, "X", 12, C.text, "center")
        AddHit(w, "close", 0, bx - 6, by - 6, 40, 40)
    end
    return px, py, pw
end

local function Btn(w, nvg, kind, i, x, y, bw, bh, label, style, col)
    local pressed = w.down and style ~= "disabled" and In(w.downX, w.downY, x, y, bw, bh)
    local dy = Pix.Button(nvg, x, y, bw, bh, style, pressed)
    Pix.Text(nvg, x + floor(bw / 2), y + floor((bh - 15) / 2) + dy, label, 12,
        col or ((style == "disabled") and C.paperDk or C.text), "center")
    AddHit(w, kind, i, x, y, bw, bh)
end

local function Cell(nvg, x, y, w, h, selected, bg)
    Pix.Rect(nvg, x, y, w, h, C.ink)
    Pix.Rect(nvg, x + 1, y + 1, w - 2, h - 2, selected and COL_CELL_SEL or (bg or COL_CELL))
    Pix.Rect(nvg, x + 1, y + 1, w - 2, 1, selected and C.wood4 or C.wood2)
    if selected then Pix.Frame(nvg, x - 2, y - 2, w + 4, h + 4, C.amber, 255, 2) end
end

local function Inset(nvg, x, y, w, h)
    Pix.Rect(nvg, x, y, w, h, C.paperLo)
    Pix.Rect(nvg, x + 1, y + 1, w - 2, h - 2, COL_INSET)
end

-- 底部双按钮：左次要，右主操作（拇指区）
local function BottomButtons(w, nvg, px, py, pw, ph, leftLabel, leftKind, rightLabel, rightStyle, rightKind)
    local by = py + ph - 56
    local bw1 = floor((pw - 24 - 8) * 0.38)
    local bw2 = pw - 24 - 8 - bw1
    Btn(w, nvg, leftKind or "close", 0, px + 12, by, bw1, 44, leftLabel, "normal")
    Btn(w, nvg, rightKind or "ok", 0, px + 20 + bw1, by, bw2, 44, rightLabel, rightStyle)
end

-- ---------------------------------------------------------------------------
-- 商店（盲盒）
-- ---------------------------------------------------------------------------
Panels.shop = {}

function Hud.OpenShop()
    Open({ kind = "shop", closable = true, sel = cur and cur.kind == "shop" and cur.sel or 1 })
end

function Panels.shop.draw(w, nvg, l)
    local v = RefreshView()
    local ph = 352
    local px, py, pw = Frame(w, nvg, l, ph, "盲盒", true)
    local cw = floor((pw - 24 - 12) / 3)
    local ch = 96
    local gy = py + 44
    for i, b in ipairs(Config.BOXES) do
        local cx = px + 12 + (i - 1) * (cw + 6)
        local sel = cur.sel == i
        Cell(nvg, cx, gy, cw, ch, sel)
        local hop = sel and ((floor(hudT * 4) % 2 == 0) and 0 or 1) or 0
        Sprites.Box(nvg, cx + floor((cw - 48) / 2), gy + 6 - hop, 3, b.id, hudT, 0)
        Pix.Text(nvg, cx + floor(cw / 2), gy + 58, b.name, 12, C.text, "center")
        local afford = State.data.coins >= b.cost
        local tw = Pix.TextWidth(BOX_COST[b.id], 12) + 14
        local tx = cx + floor((cw - tw) / 2)
        Sprites.Icon(nvg, "coin", tx, gy + 76, 1)
        Pix.Text(nvg, tx + 14, gy + 76, BOX_COST[b.id], 12, afford and C.gold or C.red)
        AddHit(w, "cell", i, cx, gy, cw, ch)
    end
    -- 详情：品质掉率（固定高度）
    local b = Config.BOXES[cur.sel]
    local dy = gy + ch + 10
    local dw = pw - 24
    Inset(nvg, px + 12, dy, dw, 132)
    Pix.Text(nvg, px + 20, dy + 6, BOX_INFO[b.id], 12, C.textDk, "left", 255, false)
    if b.pity then
        Pix.Text(nvg, px + 12 + dw - 8, dy + 6, v.pity, 12, C.amberDk, "right", 255, false)
    end
    local barX = px + 64
    local barW = dw - 64 - 44
    for q, qual in ipairs(Config.QUALITIES) do
        local ry = dy + 26 + (q - 1) * 20
        local qc = Pix.Q[q]
        Pix.Rect(nvg, px + 20, ry + 2, 10, 10, C.ink)
        Pix.Rect(nvg, px + 21, ry + 3, 8, 8, qc)
        Pix.Text(nvg, px + 34, ry, qual.name, 12, C.textDk, "left", 255, false)
        Pix.SegBar(nvg, barX, ry + 3, barW, 8, (b.rates[q] or 0) / 100, qc, C.paperDk)
        Pix.Text(nvg, px + 12 + dw - 8, ry, RATE_TXT[b.id][q], 12, (b.rates[q] or 0) > 0 and C.textDk or C.dim, "right",
            255, false)
    end
    local afford = State.data.coins >= b.cost
    BottomButtons(w, nvg, px, py, pw, ph, "关闭", "close", afford and BOX_BTN[b.id] or "金币不足",
        afford and "primary" or "disabled", "ok")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

local function OpenBox(boxId)
    local ok, res = State.OpenBox(boxId)
    if not ok then
        Hud.Toast(res)
        return false
    end
    Close()
    if boxFx_ then boxFx_:Play(boxId, res) end
    SaveNow(false)
    return true
end
Hud.OpenBox = OpenBox

function Panels.shop.click(kind, i)
    if kind == "cell" then
        cur.sel = i
    elseif kind == "ok" then
        local b = Config.BOXES[cur.sel]
        if State.data.coins < b.cost then
            Hud.Toast("金币不足")
            return
        end
        OpenBox(b.id)
    end
end

-- ---------------------------------------------------------------------------
-- 书库 / 书架（共用库存列表）
-- ---------------------------------------------------------------------------
local invList, invVer = {}, -1
local function Inv()
    if invVer ~= State.version then
        invVer = State.version
        State.InvList(invList)
    end
    return invList
end

local detail = { key = nil, l1 = "", l2 = "", qc = C.textDk }
local function Detail(key)
    if key == detail.key then return detail end
    detail.key = key
    local title, q, g = State.BookInfo(key)
    if not title then
        detail.l1, detail.l2, detail.qc = "", "", C.textDk
        return detail
    end
    detail.l1 = title.name .. " · " .. q.full
    detail.qc = Pix.Q[q.id]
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

local function BookCell(nvg, x, y, cw, ch, key, n, selected, bg)
    Cell(nvg, x, y, cw, ch, selected, bg)
    if key then
        Sprites.Book(nvg, x + floor((cw - 48) / 2), y + 4, 3, key, hudT)
        if n and n > 1 then
            Pix.Text(nvg, x + cw - 4, y + ch - 15, CountTxt(n), 12, C.text, "right")
        end
    end
end

-- 翻页器（放在详情区右侧）
local function Pager(w, nvg, x, y, page, pages)
    if pages <= 1 then return end
    Btn(w, nvg, "prev", 0, x, y, 28, 28, "<", page > 1 and "normal" or "disabled")
    Pix.Text(nvg, x + 50, y + 7, PageTxt(page, pages), 12, C.textDk, "center", 255, false)
    Btn(w, nvg, "next", 0, x + 72, y, 28, 28, ">", page < pages and "normal" or "disabled")
end

Panels.books = {}
local BOOKS_PER_PAGE = 12

function Hud.OpenBooks()
    Open({ kind = "books", closable = true, sel = 1, page = 1 })
end

function Panels.books.draw(w, nvg, l)
    local v = RefreshView()
    local list = Inv()
    local ph = 404
    local px, py, pw = Frame(w, nvg, l, ph, "书库", true)
    Pix.Text(nvg, px + pw - 50, py + 16, v.collect, 12, C.amberDk, "right", 255, false)
    local pages = max(1, (#list + BOOKS_PER_PAGE - 1) // BOOKS_PER_PAGE)
    if cur.page > pages then cur.page = pages end
    local cw = floor((pw - 24 - 18) / 4)
    local ch = 70
    local gy = py + 44
    local base = (cur.page - 1) * BOOKS_PER_PAGE
    if cur.sel > #list - base then cur.sel = max(1, #list - base) end
    for k = 1, BOOKS_PER_PAGE do
        local col, row = (k - 1) % 4, (k - 1) // 4
        local cx, cy = px + 12 + col * (cw + 6), gy + row * (ch + 6)
        local it = list[base + k]
        BookCell(nvg, cx, cy, cw, ch, it and it.key, it and it.count, it ~= nil and cur.sel == k)
        if it then AddHit(w, "cell", k, cx, cy, cw, ch) end
    end
    local dy = gy + 3 * (ch + 6) + 4
    Inset(nvg, px + 12, dy, pw - 24, 60)
    local sel = list[base + cur.sel]
    if sel then
        local d = Detail(sel.key)
        Pix.Text(nvg, px + 20, dy + 8, d.l1, 12, d.qc, "left", 255, true)
        Pix.Text(nvg, px + 20, dy + 32, d.l2, 12, C.textDk, "left", 255, false)
    else
        Pix.Text(nvg, px + 20, dy + 8, "库存空了", 12, C.textDk, "left", 255, false)
        Pix.Text(nvg, px + 20, dy + 32, "去商店开盲盒进货", 12, C.dim, "left", 255, false)
    end
    Pager(w, nvg, px + pw - 12 - 108, dy + 28, cur.page, pages)
    local can = v.inv > 0 and v.empty > 0
    local label = (v.inv == 0) and "没有新书" or ((v.empty == 0) and "书架已满" or "去上架")
    BottomButtons(w, nvg, px, py, pw, ph, "关闭", "close", label, can and "primary" or "disabled", "ok")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.books.click(kind, i)
    if kind == "cell" then
        cur.sel = i
    elseif kind == "prev" then
        if cur.page > 1 then cur.page, cur.sel = cur.page - 1, 1 end
    elseif kind == "next" then
        local pages = max(1, (#Inv() + BOOKS_PER_PAGE - 1) // BOOKS_PER_PAGE)
        if cur.page < pages then cur.page, cur.sel = cur.page + 1, 1 end
    elseif kind == "ok" then
        local v = RefreshView()
        if v.inv == 0 then
            Hud.Toast("先去商店开盲盒")
        elseif v.empty == 0 then
            Hud.Toast("书架已满 升级书架")
        else
            Close()
            World.GoStock()
        end
    end
end

-- 书架面板
Panels.shelf = {}
local SHELF_PER_PAGE = 8
local emptyTxt = { ver = -1, i = 0, s = "" }

function Hud.OpenShelf(i)
    Open({ kind = "shelf", closable = true, shelf = i, zone = "inv", sel = 1, page = 1, target = nil })
    print("[Hud] 打开书架 " .. i)
end

local function StockFx(i, n)
    local s = Map.shelves[i]
    if s and n > 0 then World.Emit("stock", s.c + 1, s.r + 0.6, n) end
end

function Panels.shelf.draw(w, nvg, l)
    local list = Inv()
    local i = cur.shelf
    local ph = 404
    local px, py, pw = Frame(w, nvg, l, ph, SHELF_TITLE[i] or "书架", true)
    if emptyTxt.ver ~= State.version or emptyTxt.i ~= i then
        emptyTxt.ver, emptyTxt.i = State.version, i
        emptyTxt.s = "空位 " .. State.ShelfEmptyCount(i)
    end
    Pix.Text(nvg, px + pw - 50, py + 16, emptyTxt.s, 12, C.amberDk, "right", 255, false)
    local cw = floor((pw - 24 - 18) / 4)
    local ch = 70
    -- 书架 4 格
    local sy = py + 44
    Pix.Rect(nvg, px + 8, sy - 4, pw - 16, ch + 8, C.wood1)
    Pix.Rect(nvg, px + 8, sy + ch + 2, pw - 16, 2, C.wood0)
    for s = 1, 4 do
        local cx = px + 12 + (s - 1) * (cw + 6)
        local key = State.ShelfSlot(i, s)
        local selected = (cur.zone == "slot" and cur.sel == s) or (key == "" and cur.target == s)
        BookCell(nvg, cx, sy, cw, ch, key ~= "" and key or nil, nil, selected, COL_SLOT)
        if key == "" then
            Pix.Text(nvg, cx + floor(cw / 2), sy + 26, "+", 12, C.wood3, "center")
        elseif World.IsReserved(i, s) then
            Pix.Rect(nvg, cx + 2, sy + ch - 18, cw - 4, 16, C.ink, 200)
            Pix.Text(nvg, cx + floor(cw / 2), sy + ch - 17, "有人要", 12, C.amber, "center")
        end
        AddHit(w, "slot", s, cx, sy, cw, ch)
    end
    -- 库存 4×2
    local gy = sy + ch + 26
    Pix.Text(nvg, px + 12, gy - 18, "库存", 12, C.textDk, "left", 255, false)
    local pages = max(1, (#list + SHELF_PER_PAGE - 1) // SHELF_PER_PAGE)
    if cur.page > pages then cur.page = pages end
    local base = (cur.page - 1) * SHELF_PER_PAGE
    if cur.zone == "inv" and cur.sel > #list - base then cur.sel = max(1, #list - base) end
    for k = 1, SHELF_PER_PAGE do
        local col, row = (k - 1) % 4, (k - 1) // 4
        local cx, cy = px + 12 + col * (cw + 6), gy + row * (ch + 6)
        local it = list[base + k]
        BookCell(nvg, cx, cy, cw, ch, it and it.key, it and it.count, it ~= nil and cur.zone == "inv" and cur.sel == k)
        if it then AddHit(w, "inv", k, cx, cy, cw, ch) end
    end
    if #list == 0 then
        Pix.Text(nvg, px + floor(pw / 2), gy + 30, "库存空了", 12, C.text, "center")
    end
    -- 详情
    local dy = gy + 2 * (ch + 6) + 2
    Inset(nvg, px + 12, dy, pw - 24, 56)
    local key, action, can = nil, "上架", false
    if cur.zone == "slot" then
        local k = State.ShelfSlot(i, cur.sel)
        if k ~= "" then
            key = k
            action = "下架"
            can = not World.IsReserved(i, cur.sel)
        end
    else
        local it = list[base + cur.sel]
        if it then key = it.key end
        can = key ~= nil and State.ShelfEmptyCount(i) > 0
    end
    if key then
        local d = Detail(key)
        Pix.Text(nvg, px + 20, dy + 6, d.l1, 12, d.qc, "left", 255, true)
        Pix.Text(nvg, px + 20, dy + 30, d.l2, 12, C.textDk, "left", 255, false)
    else
        Pix.Text(nvg, px + 20, dy + 6, "选一本书", 12, C.textDk, "left", 255, false)
    end
    Pager(w, nvg, px + pw - 12 - 108, dy + 24, cur.page, pages)
    local canFill = #list > 0 and State.ShelfEmptyCount(i) > 0
    local by = py + ph - 56
    local bw = floor((pw - 24 - 8) / 2)
    Btn(w, nvg, "alt", 0, px + 12, by, bw, 44, "补满", canFill and "normal" or "disabled")
    Btn(w, nvg, "ok", 0, px + 20 + bw, by, pw - 32 - bw, 44, action, can and "primary" or "disabled")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.shelf.click(kind, idx)
    local i = cur.shelf
    if kind == "slot" then
        if State.ShelfSlot(i, idx) == "" then
            cur.target = idx
            if cur.zone == "slot" then cur.zone, cur.sel = "inv", 1 end
        else
            cur.zone, cur.sel, cur.target = "slot", idx, nil
        end
    elseif kind == "inv" then
        cur.zone, cur.sel = "inv", idx
    elseif kind == "prev" then
        if cur.page > 1 then cur.page, cur.zone, cur.sel = cur.page - 1, "inv", 1 end
    elseif kind == "next" then
        local pages = max(1, (#Inv() + SHELF_PER_PAGE - 1) // SHELF_PER_PAGE)
        if cur.page < pages then cur.page, cur.zone, cur.sel = cur.page + 1, "inv", 1 end
    elseif kind == "alt" then
        local n = State.FillShelf(i)
        if n > 0 then
            StockFx(i, n)
            cur.target = nil
        else
            Hud.Toast("没有可上架的书")
        end
    elseif kind == "ok" then
        if cur.zone == "slot" then
            if World.IsReserved(i, cur.sel) then
                Hud.Toast("顾客正要拿这本")
                return
            end
            if State.TakeDown(i, cur.sel) then
                cur.target = cur.sel
                cur.zone, cur.sel = "inv", 1
            end
        else
            local it = Inv()[(cur.page - 1) * SHELF_PER_PAGE + cur.sel]
            if not it then return end
            local slot = State.PlaceOnShelf(i, it.key, cur.target)
            if slot then
                StockFx(i, 1)
                cur.target = nil
            else
                Hud.Toast("书架满了")
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- 升级
-- ---------------------------------------------------------------------------
Panels.upgrade = {}
local upView = { ver = -1, sel = 0, lv = {}, l1 = "", l2 = "", btn = "", style = "disabled" }

function Hud.OpenUpgrade()
    Open({ kind = "upgrade", closable = true, sel = 1 })
    seenUpMask = RefreshView().upMask
end

local function RefreshUp(sel)
    if upView.ver == State.version and upView.sel == sel then return upView end
    upView.ver, upView.sel = State.version, sel
    for i, up in ipairs(Config.UPGRADES) do
        local lv = State.Level(up.id)
        upView.lv[i] = (lv >= #up.costs) and "满级" or ("Lv" .. lv .. "/" .. #up.costs)
    end
    local up = Config.UPGRADES[sel]
    local lv = State.Level(up.id)
    local cost = State.UpgradeCost(up.id)
    upView.l1 = up.desc
    if cost then
        upView.l2 = "Lv" .. lv .. " → Lv" .. (lv + 1)
        if State.data.coins >= cost then
            upView.btn, upView.style = "升级 ¥" .. cost, "primary"
        else
            upView.btn, upView.style = "差 ¥" .. (cost - State.data.coins), "disabled"
        end
    else
        upView.l2 = "已满级"
        upView.btn, upView.style = "已满级", "disabled"
    end
    return upView
end

function Panels.upgrade.draw(w, nvg, l)
    local v = RefreshView()
    local u = RefreshUp(cur.sel)
    local ph = 372
    local px, py, pw = Frame(w, nvg, l, ph, "升级", true)
    local cw = floor((pw - 24 - 12) / 3)
    local ch = 88
    local gy = py + 44
    for i, up in ipairs(Config.UPGRADES) do
        local col, row = (i - 1) % 3, (i - 1) // 3
        local cx, cy = px + 12 + col * (cw + 6), gy + row * (ch + 6)
        Cell(nvg, cx, cy, cw, ch, cur.sel == i)
        Sprites.Icon(nvg, UP_ICON[up.id] or "up", cx + floor((cw - 36) / 2), cy + 6, 3)
        Pix.Text(nvg, cx + floor(cw / 2), cy + 48, up.name, 12, C.text, "center")
        local maxed = State.UpgradeCost(up.id) == nil
        Pix.Text(nvg, cx + floor(cw / 2), cy + 66, u.lv[i], 12, maxed and C.gold or C.paperDk, "center")
        if (v.upMask >> (i - 1)) & 1 == 1 then Pix.Dot(nvg, cx + cw - 6, cy + 6) end
        AddHit(w, "cell", i, cx, cy, cw, ch)
    end
    local dy = gy + 2 * (ch + 6) + 4
    Inset(nvg, px + 12, dy, pw - 24, 60)
    Pix.Text(nvg, px + 20, dy + 8, u.l1, 12, C.textDk, "left", 255, false)
    Pix.Text(nvg, px + 20, dy + 32, u.l2, 12, C.amberDk, "left", 255, false)
    BottomButtons(w, nvg, px, py, pw, ph, "关闭", "close", u.btn, u.style, "ok")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.upgrade.click(kind, i)
    if kind == "cell" then
        cur.sel = i
    elseif kind == "ok" then
        local up = Config.UPGRADES[cur.sel]
        local ok, msg = State.BuyUpgrade(up.id)
        if ok then
            Hud.Toast(up.name .. " 升级成功")
            seenUpMask = RefreshView().upMask
            SaveNow(false)
        else
            Hud.Toast(msg)
        end
    end
end

-- ---------------------------------------------------------------------------
-- 设置
-- ---------------------------------------------------------------------------
Panels.settings = {}

function Hud.OpenSettings()
    Open({ kind = "settings", closable = true })
end

local function Toggle(w, nvg, kind, x, y, on)
    Pix.Rect(nvg, x, y, 48, 24, C.ink)
    Pix.Rect(nvg, x + 1, y + 1, 46, 22, on and C.greenDk or COL_TOGGLE_OFF)
    local kx = on and (x + 25) or (x + 3)
    Pix.Rect(nvg, kx, y + 3, 20, 18, C.ink)
    Pix.Rect(nvg, kx + 1, y + 4, 18, 16, on and C.green or C.paperDk)
    Pix.Rect(nvg, kx + 2, y + 5, 16, 1, C.white, 160)
    AddHit(w, kind, 0, x - 8, y - 8, 64, 40)
end

function Panels.settings.draw(w, nvg, l)
    local sv = RefreshSaveView()
    local ph = 340
    local px, py, pw = Frame(w, nvg, l, ph, "设置", true)
    local rx = px + pw - 12 - 48
    -- 音乐 / 音效
    Sprites.Icon(nvg, "music", px + 16, py + 52, 2)
    Pix.Text(nvg, px + 48, py + 58, "音乐", 12, C.textDk, "left", 255, false)
    Toggle(w, nvg, "music", rx, py + 52, Save.prefs.music)
    Sprites.Icon(nvg, "sound", px + 16, py + 90, 2)
    Pix.Text(nvg, px + 48, py + 96, "音效", 12, C.textDk, "left", 255, false)
    Toggle(w, nvg, "sfx", rx, py + 90, Save.prefs.sfx)
    Pix.Rect(nvg, px + 12, py + 128, pw - 24, 1, C.paperLo)
    -- 保存
    Btn(w, nvg, "save", 0, px + 12, py + 142, 124, 44, "保存游戏", Save.cloudBusy and "disabled" or "primary")
    Pix.Text(nvg, px + 148, py + 144, sv.l1, 12, sv.c1, "left", 255, false)
    Pix.Text(nvg, px + 148, py + 164, sv.l2, 12, sv.c2, "left", 255, false)
    -- 重置
    Btn(w, nvg, "reset", 0, px + 12, py + 200, 124, 44, "重置存档", "danger")
    Pix.Text(nvg, px + 148, py + 214, "拾页书店 Demo", 12, C.dim, "left", 255, false)
    Btn(w, nvg, "close", 0, px + 12, py + ph - 56, pw - 24, 44, "关闭", "normal")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.settings.click(kind)
    if kind == "music" then
        Save.prefs.music = not Save.prefs.music
        Save.SavePrefs()
    elseif kind == "sfx" then
        Save.prefs.sfx = not Save.prefs.sfx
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
    local ph = 172
    local px, py, pw = Frame(w, nvg, l, ph, cur.title, false)
    Pix.Text(nvg, px + floor(pw / 2), py + 60, cur.text, 12, C.textDk, "center", 255, false)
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
-- 打烊结算
-- ---------------------------------------------------------------------------
Panels.summary = {}
local sumView = { rows = {} }
local SUM_ROWS = {
    { icon = "books", label = "卖书", key = "sell" },
    { icon = "books", label = "借书", key = "rent" },
    { icon = "cup",   label = "果汁", key = "drink" },
    { icon = "chair", label = "座位", key = "seat" },
}

function Hud.OpenSummary()
    local t = State.data.today
    local d = State.data
    sumView.title = "第" .. d.day .. "天 打烊"
    local total = 0
    for i, r in ipairs(SUM_ROWS) do
        local n = t[r.key] or 0
        total = total + n
        sumView.rows[i] = "¥" .. n
    end
    sumView.total = "¥" .. total
    sumView.spent = (t.spent > 0) and ("-¥" .. t.spent) or "¥0"
    sumView.spentCol = (t.spent > 0) and C.red or C.textDk
    local rep = t.rep or 0
    sumView.rep = (rep >= 0) and ("+" .. rep) or tostring(rep)
    sumView.repCol = (rep >= 0) and C.greenDk or C.red
    sumView.served = t.served .. "人"
    sumView.lost = t.lost .. "人"
    sumView.next = "开店 第" .. (d.day + 1) .. "天"
    Open({ kind = "summary", closable = false })
    print(string.format("[Hud] 结算 第%d天 收入%d 进货%d 口碑%+d", d.day, total, t.spent, rep))
end

function Panels.summary.draw(w, nvg, l)
    local ph = 392
    local px, py, pw = Frame(w, nvg, l, ph, sumView.title, false)
    local x1, x2 = px + 20, px + pw - 20
    local y = py + 46
    Inset(nvg, px + 12, y - 4, pw - 24, 270)
    for i, r in ipairs(SUM_ROWS) do
        Sprites.Icon(nvg, r.icon, x1, y + 4, 1)
        Pix.Text(nvg, x1 + 18, y + 4, r.label, 12, C.textDk, "left", 255, false)
        Pix.Text(nvg, x2, y + 4, sumView.rows[i], 12, C.textDk, "right", 255, false)
        y = y + 24
    end
    Pix.Rect(nvg, x1, y + 2, x2 - x1, 1, C.paperLo)
    y = y + 8
    Sprites.Icon(nvg, "coin", x1, y + 4, 1)
    Pix.Text(nvg, x1 + 18, y + 4, "收入", 12, C.textDk, "left", 255, false)
    Pix.Text(nvg, x2, y - 2, sumView.total, 24, C.amberDk, "right", 255, false)
    y = y + 32
    Sprites.Icon(nvg, "box", x1, y + 4, 1)
    Pix.Text(nvg, x1 + 18, y + 4, "进货", 12, C.textDk, "left", 255, false)
    Pix.Text(nvg, x2, y + 4, sumView.spent, 12, sumView.spentCol, "right", 255, false)
    y = y + 24
    Sprites.Icon(nvg, "heart", x1, y + 4, 1)
    Pix.Text(nvg, x1 + 18, y + 4, "口碑", 12, C.textDk, "left", 255, false)
    Pix.Text(nvg, x2, y + 4, sumView.rep, 12, sumView.repCol, "right", 255, false)
    y = y + 24
    Sprites.Icon(nvg, "star", x1, y + 4, 1)
    Pix.Text(nvg, x1 + 18, y + 4, "接待", 12, C.textDk, "left", 255, false)
    Pix.Text(nvg, x2, y + 4, sumView.served, 12, C.textDk, "right", 255, false)
    y = y + 24
    Sprites.Icon(nvg, "clerk", x1, y + 4, 1)
    Pix.Text(nvg, x1 + 18, y + 4, "流失", 12, C.textDk, "left", 255, false)
    Pix.Text(nvg, x2, y + 4, sumView.lost, 12, C.textDk, "right", 255, false)
    Btn(w, nvg, "ok", 0, px + 12, py + ph - 56, pw - 24, 44, sumView.next, "primary")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function Panels.summary.click(kind)
    if kind == "ok" then
        Close()
        World.StartNextDay()
        SaveNow(true)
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
    local ph = 190
    local px, py, pw = Frame(w, nvg, l, ph, "云存档读取失败", false)
    Pix.Text(nvg, px + floor(pw / 2), py + 54, "网络不稳定 存档未读取", 12, C.textDk, "center", 255, false)
    Pix.Text(nvg, px + floor(pw / 2), py + 78, "直接开新档可能覆盖云端进度", 12, C.red, "center", 255, false)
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
    local ph = 96
    local px, py, pw = Frame(w, nvg, l, ph, DOTS[floor(hudT * 3) % 4 + 1], false)
    Pix.Text(nvg, px + 12, py + 50, "正在核对本地与云端进度", 12, C.dim, "left", 255, false)
    AddHit(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------------------
-- 顶栏 / 提示 / toast / 底栏
-- ---------------------------------------------------------------------------
local function DrawCoins(w, nvg, l)
    local v = RefreshView()
    local bump = (coinFx.t < 0.15) and -2 or 0
    Pix.Pill(nvg, l.x, l.y + bump, l.w, l.h)
    Sprites.Icon(nvg, "coin", l.x + 6, l.y + 7 + bump, 1)
    Pix.Text(nvg, l.x + 22, l.y + 6 + bump, v.coins, 12, (coinFx.t < 0.4) and C.goldHi or C.gold)
    if coinFx.t < 1.0 then
        local a = floor(255 * (1 - coinFx.t))
        Pix.Text(nvg, l.x + l.w - 4, l.y + l.h + 2 - floor(coinFx.t * 10), coinFx.text, 12, C.goldHi, "right", a)
    end
end

local function DrawRep(w, nvg, l)
    local v = RefreshView()
    Pix.Pill(nvg, l.x, l.y, l.w, l.h)
    Sprites.Icon(nvg, "heart", l.x + 6, l.y + 7, 1)
    Pix.Text(nvg, l.x + 22, l.y + 6, v.rep, 12, C.text)
end

local function DrawDay(w, nvg, l)
    local v = RefreshView()
    Pix.Pill(nvg, l.x, l.y, l.w, l.h)
    Sprites.Icon(nvg, "clock", l.x + 6, l.y + 5, 1)
    Pix.Text(nvg, l.x + 22, l.y + 4, v.day, 12, C.text)
    Pix.Text(nvg, l.x + l.w - 6, l.y + 4, v.time, 12, (World.phase == "open") and C.amber or C.dim, "right")
    local f = min(1, State.data.dayTime / Config.DAY_LENGTH)
    Pix.SegBar(nvg, l.x + 6, l.y + l.h - 7, l.w - 12, 4, f, (f > 0.8) and C.dusk or C.amber, C.wood0)
end

local function DrawHint(w, nvg, l)
    if cur or (boxFx_ and boxFx_:IsActive()) or World.phase == "closed" then return end
    local text = World.HINTS[World.hint]
    if not text then return end
    local tw = Pix.TextWidth(text, 12) + 28
    local x = l.x + floor((l.w - tw) / 2)
    Pix.Pill(nvg, x, l.y, tw, 20)
    local blink = (floor(hudT * 2.5) % 2 == 0)
    Pix.Rect(nvg, x + 8, l.y + 8, 4, 4, blink and C.amber or C.amberDk)
    Pix.Text(nvg, x + 16, l.y + 4, text, 12, (World.hint == "move") and C.text or C.amber)
end

local function DrawToast(w, nvg, l)
    if toast.t <= 0 then return end
    local a = (toast.t > 0.3) and 255 or floor(255 * toast.t / 0.3)
    local tw = Pix.TextWidth(toast.text, 12) + 24
    local x = l.x + floor((l.w - tw) / 2)
    TOAST_OPT.alpha = a
    Pix.Panel(nvg, x, l.y, tw, 26, TOAST_OPT)
    Pix.Text(nvg, x + floor(tw / 2), l.y + 7, toast.text, 12, C.text, "center", a)
end

local function DrawNavBg(w, nvg, l)
    Pix.Rect(nvg, l.x, l.y, l.w, l.h, C.wood0)
    Pix.Rect(nvg, l.x, l.y, l.w, 2, C.ink)
    Pix.Rect(nvg, l.x, l.y + 2, l.w, 1, C.wood2)
    -- 木纹
    for k = 0, 2 do
        Pix.Rect(nvg, l.x, l.y + 14 + k * 20, l.w, 1, C.wood1)
    end
end

local function NavButton(icon, label, dotFn)
    return function(w, nvg, l)
        local dy = Pix.Button(nvg, l.x, l.y, l.w, l.h, "normal", w.pressed)
        Sprites.Icon(nvg, icon, l.x + floor((l.w - 24) / 2), l.y + 5 + dy, 2)
        Pix.Text(nvg, l.x + floor(l.w / 2), l.y + 33 + dy, label, 12, C.text, "center")
        if dotFn() then Pix.Dot(nvg, l.x + l.w - 8, l.y + 7 + dy) end
    end
end

local function DotShop() return RefreshView().dotShop end
local function DotBooks() return RefreshView().dotBooks end
local function DotUp() return (RefreshView().upMask & ~seenUpMask) ~= 0 end
local function DotSettings() return Save.localFail or (Save.cloudFail and Save.cloudAvailable) end

-- ---------------------------------------------------------------------------
-- 构建（只调用一次）
-- ---------------------------------------------------------------------------
local function Box(props)
    props.pointerEvents = props.pointerEvents or (props.onClick and "auto" or "none")
    return PixBox(props)
end

local function Layout(props)
    props.pointerEvents = props.pointerEvents or "box-none"
    return UI.Panel(props)
end

function Hud.Build(scene)
    local nav = {
        { "box", "商店", DotShop, Hud.OpenShop },
        { "books", "书库", DotBooks, Hud.OpenBooks },
        { "up", "升级", DotUp, Hud.OpenUpgrade },
        { "gear", "设置", DotSettings, Hud.OpenSettings },
    }
    local navChildren = { Box { position = "absolute", left = 0, top = 0, right = 0, bottom = 0, draw = DrawNavBg } }
    for _, n in ipairs(nav) do
        local fn = n[4]
        navChildren[#navChildren + 1] = Box {
            flexGrow = 1, flexBasis = 0, height = 54,
            onClick = function()
                if cur or (boxFx_ and boxFx_:IsActive()) then return end
                fn()
            end,
            draw = NavButton(n[1], n[2], n[3]),
        }
    end

    modal_ = Modal {
        position = "absolute", left = 0, top = 0, width = "100%", height = "100%",
        onClick = function(widget, event) ModalClick(widget, event) end,
    }
    modal_:Hide()

    boxFx_ = BoxFx { position = "absolute", left = 0, top = 0, width = "100%", height = "100%" }
    boxFx_:Hide()
    boxFx_.onCollect = function()
        Hud.Toast("新书入库 去书架上架")
    end
    boxFx_.onAgain = function(boxId)
        local ok, res = State.OpenBox(boxId)
        if ok then
            boxFx_:Play(boxId, res)
            SaveNow(false)
        else
            Hud.Toast(res)
        end
    end
    Hud.boxFx = boxFx_

    local root = UI.Panel {
        id = "root", width = "100%", height = "100%", backgroundColor = { 52, 33, 26, 255 },
        flexDirection = "column",
        children = {
            UI.SafeAreaView {
                width = "100%", height = "100%", flexDirection = "column", pointerEvents = "box-none",
                children = {
                    -- 顶栏：资源（右侧留给平台胶囊）
                    Layout {
                        flexDirection = "row", width = "100%", height = 42, paddingLeft = 6, paddingTop = 8, gap = 4,
                        alignItems = "flex-start",
                        children = {
                            Box { width = 66, height = 26, draw = DrawCoins },
                            Box { width = 48, height = 26, draw = DrawRep },
                            Box { width = 112, height = 26, draw = DrawDay },
                        },
                    },
                    -- 舞台：场景 + 提示 + toast
                    Layout {
                        flexDirection = "column", width = "100%", flexGrow = 1, flexBasis = 0,
                        children = {
                            scene,
                            Box { position = "absolute", left = 0, right = 0, top = 2, height = 20, draw = DrawHint },
                            Box { position = "absolute", left = 0, right = 0, top = 60, height = 26, draw = DrawToast },
                        },
                    },
                    -- 底栏（拇指区）
                    Layout {
                        flexDirection = "row", width = "100%", height = 72, paddingLeft = 6, paddingRight = 6,
                        paddingTop = 9, gap = 6, pointerEvents = "auto",
                        children = navChildren,
                    },
                },
            },
            modal_,
            boxFx_,
        },
    }
    return root
end

-- ---------------------------------------------------------------------------
-- 每帧（main.lua 调用，dt 已钳制）
-- ---------------------------------------------------------------------------
function Hud.Tick(dt)
    hudT = hudT + dt
    actCool = max(0, actCool - dt)
    if toast.t > 0 then toast.t = toast.t - dt end
    coinFx.t = coinFx.t + dt
    local coins = State.data and State.data.coins or 0
    if coinFx.last and coins > coinFx.last then
        coinFx.t = 0
        coinFx.text = "+" .. (coins - coinFx.last)
    end
    coinFx.last = coins
    if boxFx_ then boxFx_:Tick(dt) end

    -- 读档状态驱动的弹窗
    if Save.status == "checking" then
        if not cur then Open({ kind = "loading", closable = false }) end
    elseif cur and cur.kind == "loading" then
        Close()
    end
    if Save.status == "cloudfail" and not cur then Hud.OpenCloudFail() end

    SyncPause()
end

function Hud.IsBlocking()
    return cur ~= nil or (boxFx_ ~= nil and boxFx_:IsActive())
end

function Hud.CurrentPanel()
    return cur and cur.kind or nil
end

-- 测试用：模拟点击当前弹窗的某类按钮
function Hud._ClickKind(kind, i)
    if not cur then return false end
    local p = Panels[cur.kind]
    if p and p.click then
        actCool = 0
        p.click(kind, i)
        return true
    end
    return false
end

return Hud
