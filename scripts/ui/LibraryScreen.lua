-- ============================================================================
-- LibraryScreen.lua  V10 全屏图书管理员馆藏总览中心 + 无边框 3D 书籍网格组件
--   1. 移除与直角/立体封面冲突的圆角卡牌边框：BookCell 直接渲染透明一体 3D 书体
--   2. 全屏 4 标签布局（馆藏全览 / 借售记录 / 名著图鉴 / 书客委托）
--   3. 严格每帧零堆分配：状态快照、筛选列表、标题和文案均按 State.version + 筛选键懒更新
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Theme = require("ui/Theme")

local LibraryScreen = {}

local TC = Theme.C
local floor, max, min = math.floor, math.max, math.min

local BOOK_MINI_OPT = { noFx = true, fullBleed = true }
local COL_SHD = { 36, 22, 14 }
local COL_PLANK_TOP = { 166, 112, 68 }
local COL_PLANK_BOT = { 116, 74, 42 }
local COL_EMPTY_FILL = { 226, 210, 182 }
local COL_EMPTY_LOCK = { 76, 56, 44 }
local COL_TAG_SHELF  = { 54, 134, 86 }
local COL_TAG_STOCK  = { 158, 104, 44 }
local COL_TAG_RENT   = { 52, 112, 184 }
local COL_TAG_SOLD   = { 154, 62, 68 }
local COL_TAG_RET    = { 86, 146, 98 }

local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_C   = { bold = false, alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_HDR = { bold = true,  shadow = true, alpha = 255 }
local OPT_B   = { bold = true,  alpha = 255 }

local LIB_TABS     = { "馆藏全览", "借售记录", "名著图鉴", "书客委托" }
local FILTER_IDS   = { "all", "shelf", "stock", "rented", "sold" }
local FILTER_NAMES = { "全部", "在架", "在库", "借出中", "已售" }
local LOG_IDS      = { "all", "rent", "return", "sell" }
local LOG_NAMES    = { "全部", "借出中", "已归还", "已售出" }
local GENRE_CHIPS  = { "全", "小说", "漫画", "科普", "历史", "诗歌" }
local COMP_MODES   = { "图鉴", "套系", "里程碑" }
local SHELF_VIEW_TXT = {}
for i = 1, State.SHELF_COUNT do
    SHELF_VIEW_TXT[i] = "看书架" .. i
end

local STATUS_BADGE = {
    shelf  = { text = "在架",   bg = COL_TAG_SHELF },
    stock  = { text = "在库",   bg = COL_TAG_STOCK },
    rented = { text = "借出中", bg = COL_TAG_RENT },
    sold   = { text = "已售出", bg = COL_TAG_SOLD },
}
local LOG_BADGE = {
    rent   = { text = "借出中", bg = COL_TAG_RENT },
    retOk  = { text = "已还书", bg = COL_TAG_RET },
    ["return"] = { text = "归还入库", bg = COL_TAG_RET },
    sell   = { text = "已售出", bg = COL_TAG_SOLD },
}

-- 共享书本网格绘制（彻底无圆角卡框、无底部彩条：直正透明 3D 立体书 + 背面品质背光 + 同角印章）
function LibraryScreen.DrawBookCell(nvg, x, y, cw, ch, key, selected, badgeText, badgeBg, badgeFg, opt, stampKind, lockedQ)
    local availW = max(14, cw - 4)
    local availH = max(18, ch - 4)
    local bw = min(availW, floor(availH * 0.75 + 0.5))
    local bh = min(availH, floor(bw / 0.75 + 0.5))
    local bx = x + floor((cw - bw) * 0.5)
    local by = y + floor((ch - bh) * 0.5) - (selected and 2 or 0)

    if key then
        local q = select(2, State.BookInfo(key))
        local qId = (q and q.id) or 1
        Theme.BookAura(nvg, bx, by, bw, bh, qId, selected, false)
        Sprites.Book3D(nvg, key, bx, by, bw, bh, opt or BOOK_MINI_OPT)

        if stampKind then
            -- 盖章书轻度淡罩衬托印泥清晰度，贴合直正书身
            Pix.RectF(nvg, bx + 2, by + 2, max(8, bw - 4), max(10, bh - 4), TC.cream, 28)
            Theme.BookStamp(nvg, bx + bw * 0.5, by + bh * 0.48, bw, bh, stampKind, 1)
        end

        if badgeText and badgeText ~= "" then
            local bwTag = min(cw - 4, max(24, floor(#badgeText * 4.4 + 10)))
            local tx = x + cw - bwTag - 2
            local ty = by + bh - 14
            if nvgRoundedRect then
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, tx, ty, bwTag, 13, 4)
                nvgFillColor(nvg, Pix.rgba(badgeBg or TC.woodDk, 224))
                nvgFill(nvg)
            else
                Pix.RectF(nvg, tx, ty, bwTag, 13, badgeBg or TC.woodDk, 224)
            end
            Pix.UiText(nvg, tx + bwTag * 0.5, ty + 1, badgeText, 9.5, badgeFg or TC.cream, "center", OPT_B)
        end
    else
        -- 空槽位 / 未解锁书影：柔和书本剪影（图鉴未解锁项亦通过背面微光体现对应品质）
        if lockedQ then
            Theme.BookAura(nvg, bx, by, bw, bh, lockedQ, selected, true)
        end
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, bx, by, bw, bh, 3)
            nvgFillColor(nvg, Pix.rgba(COL_EMPTY_FILL, selected and 215 or 180))
            nvgFill(nvg)
            if nvgStroke then
                nvgStrokeWidth(nvg, selected and 1.4 or 0.8)
                nvgStrokeColor(nvg, Pix.rgba(selected and TC.amber or TC.wood, selected and 210 or 68))
                nvgStroke(nvg)
            end
        else
            Pix.RectF(nvg, bx, by, bw, bh, COL_EMPTY_FILL, 175)
        end
    end
end

-- ---------------------------------------------------------------------------
-- 数据缓存（严格零逐帧堆分配）
-- ---------------------------------------------------------------------------
local snap = { counts = {}, entries = {}, logs = {} }
local snapVer = -1
local function EnsureSnap()
    if snapVer ~= State.version then
        snapVer = State.version
        State.BuildLibrarySnapshot(snap)
    end
    return snap
end

local statLabels = { ver = -1, shelf = "在架 0", stock = "在库 0", rented = "借出 0", sold = "已售 0", vals = { "在架 0", "在库 0", "借出 0", "已售 0" } }
local ST_KEYS = { "shelf", "stock", "rented", "sold" }
local ST_COLS = { COL_TAG_SHELF, COL_TAG_STOCK, COL_TAG_RENT, COL_TAG_SOLD }
local function EnsureStats()
    EnsureSnap()
    if statLabels.ver ~= snapVer then
        statLabels.ver = snapVer
        local c = snap.counts
        statLabels.shelf  = "在架 " .. (c.onShelf or 0)
        statLabels.stock  = "在库 " .. (c.inStock or 0)
        statLabels.rented = "借出 " .. (c.rented or 0)
        statLabels.sold   = "今日售 " .. (c.sold or 0)
        statLabels.vals[1] = statLabels.shelf
        statLabels.vals[2] = statLabels.stock
        statLabels.vals[3] = statLabels.rented
        statLabels.vals[4] = statLabels.sold
    end
    return statLabels
end

local allView = { ver = -1, filter = "", list = {}, emptyHint = "暂无符合条件的藏书" }
local function RefreshAllView(filter)
    EnsureSnap()
    if allView.ver == snapVer and allView.filter == filter then return allView end
    allView.ver, allView.filter = snapVer, filter
    local list = allView.list
    for i = #list, 1, -1 do list[i] = nil end
    for _, e in ipairs(snap.entries) do
        if filter == "all" or e.status == filter then
            list[#list + 1] = e
        end
    end
    allView.emptyHint = (filter == "all") and "书店暂无藏书，先去开盲盒进货吧"
        or ("当前「" .. (STATUS_BADGE[filter] and STATUS_BADGE[filter].text or "该筛选") .. "」暂无记录")
    return allView
end

local logView = { ver = -1, filter = "", list = {} }
local function RefreshLogView(filter)
    EnsureSnap()
    if logView.ver == snapVer and logView.filter == filter then return logView end
    logView.ver, logView.filter = snapVer, filter
    local list = logView.list
    for i = #list, 1, -1 do list[i] = nil end
    for _, lg in ipairs(snap.logs) do
        local match = (filter == "all")
            or (filter == "rent" and lg.act == "rent" and not lg.returned)
            or (filter == "return" and (lg.act == "return" or (lg.act == "rent" and lg.returned)))
            or (filter == "sell" and lg.act == "sell")
        if match then list[#list + 1] = lg end
    end
    return logView
end

local compView = { ver = -1, genre = -1, list = {}, setTxt = "", setSub = "" }
local function RefreshComp(genre)
    if compView.ver == State.version and compView.genre == genre then return compView end
    compView.ver, compView.genre = State.version, genre
    local list = compView.list
    for i = #list, 1, -1 do list[i] = nil end
    local col = State.data.collection
    for _, ti in ipairs(Config.TITLES) do
        if genre == 0 or ti.genre == genre then
            local tr = State.BookTier(ti)
            local ta = (tr and (tr.short .. " " .. tr.name) or "经典") .. " · " .. (ti.author or "佚名")
            local tc = tr and tr.color or TC.amberDk
            for q = 1, #Config.QUALITIES do
                local k = State.MakeKey(ti.id, q)
                local has = col[k] == true
                list[#list + 1] = {
                    key = k, q = q, qc = Pix.Q[q], tc = tc, tierAuthor = ta, has = has,
                    label = ti.name .. " · " .. Config.QUALITIES[q].full .. (has and "" or " (未获得)"),
                }
            end
        end
    end
    local bn = State.Bonuses()
    if genre == 0 then
        compView.setTxt = "已收 " .. bn.uniqueTitles .. "/" .. #Config.TITLES .. " 部 · 孤本 " .. bn.uniqueRare .. " 本 · 套系 " .. (bn.bondUnlockedTotal or 0) .. "/12"
        compView.setSub = bn.milestoneDesc
    else
        local gname = Config.GENRES[genre].name
        local cnt = bn.titleCounts[genre] or 0
        local goal = (bn.genreGoal and bn.genreGoal[genre]) or (bn.titleTotal[genre] or 10)
        local gb = Config.GENRE_BONUSES[genre]
        compView.setTxt = gname .. "名著集齐 " .. cnt .. "/" .. goal .. (bn.genreUnlocked[genre] and " · 已激活" or " · 未解锁")
        compView.setSub = gb and gb.desc or ""
    end
    return compView
end

-- ---------------------------------------------------------------- 12 组套系羁绊缓存（零分配）
local bondView = { ver = -1, summaryStr = "", items = {} }
local seenTitleSnap = {}
local seenRareSnap = {}
for bi = 1, 12 do
    bondView.items[bi] = { name = "", desc = "", cntStr = "0/2", statStr = "未齐", statCol = TC.textSub, unlocked = false, isRareAll = false, books = {}, count = 0 }
end

local function RefreshBonds()
    if bondView.ver == State.version then return bondView end
    bondView.ver = State.version
    local d = State.data
    local col = d and d.collection or {}
    for i = 1, #Config.TITLES do
        seenTitleSnap[i] = false
        seenRareSnap[i] = false
    end
    for k, v in pairs(col) do
        if v == true then
            local t, q = State.ParseKey(k)
            if t then
                seenTitleSnap[t] = true
                if q == Config.Q_RARE then seenRareSnap[t] = true end
            end
        end
    end

    local bn = State.Bonuses()
    bondView.summaryStr = "已激活 " .. (bn.bondUnlockedTotal or 0) .. "/12 套系 · 凑齐一套即享全店光环"
    for bi, bd in ipairs(Config.BOOK_BONDS or {}) do
        local dst = bondView.items[bi]
        if dst then
            dst.name = bd.name
            dst.desc = bd.desc
            local need = #bd.ids
            local cnt = bn.bondCounts[bi] or 0
            local on = bn.bondUnlocked[bi] == true
            local rareAll = bn.bondRare[bi] == true
            dst.unlocked = on
            dst.isRareAll = rareAll
            dst.cntStr = cnt .. "/" .. need
            if rareAll then
                dst.statStr = "孤本全齐"
                dst.statCol = TC.amberDk
            elseif on then
                dst.statStr = "已激活"
                dst.statCol = TC.greenDk
            else
                dst.statStr = cnt .. "/" .. need
                dst.statCol = TC.textSub
            end
            dst.count = need
            for k = 1, need do
                local tid = bd.ids[k]
                local ti = Config.TITLES[tid]
                local row = dst.books[k]
                if not row then
                    row = {}
                    dst.books[k] = row
                end
                row.tid = tid
                row.key = State.MakeKey(tid, seenRareSnap[tid] and Config.Q_RARE or 3)
                row.name = ti and ti.name or ""
                row.has = seenTitleSnap[tid] == true
                row.rare = seenRareSnap[tid] == true
            end
        end
    end
    return bondView
end

-- ---------------------------------------------------------------- 双轨藏书里程碑缓存（零分配）
local msView = {
    ver = -1,
    titleHead = "名著收录 0/122 部",
    titleFrac = 0,
    rareHead = "孤本珍藏 0 本",
    rareFrac = 0,
    titleRows = {},
    rareRows = {},
}
for i = 1, 5 do msView.titleRows[i] = { left = "", right = "", badge = "", active = false } end
for i = 1, 4 do msView.rareRows[i] = { left = "", right = "", badge = "", active = false } end

local function RefreshMilestones()
    if msView.ver == State.version then return msView end
    msView.ver = State.version
    local bn = State.Bonuses()
    local uT = bn.uniqueTitles or 0
    local uR = bn.uniqueRare or 0
    local totT = #Config.TITLES
    msView.titleHead = "名著收录 " .. uT .. "/" .. totT .. " 部"
    msView.titleFrac = math.min(1, uT / math.max(1, totT))
    msView.rareHead = "孤本珍藏 " .. uR .. "/24 本"
    msView.rareFrac = math.min(1, uR / 24)

    for i, ms in ipairs(Config.TITLE_MILESTONES or {}) do
        local r = msView.titleRows[i]
        if r then
            local ok = (uT >= ms.count)
            r.left = ms.count .. "部 · " .. ms.title
            r.right = ms.desc
            r.badge = ok and "已激活" or "未达"
            r.active = ok
        end
    end
    for i, ms in ipairs(Config.RARE_MILESTONES or {}) do
        local r = msView.rareRows[i]
        if r then
            local ok = (uR >= ms.count)
            r.left = ms.count .. "本 · " .. ms.title
            r.right = ms.desc
            r.badge = ok and "已激活" or "未达"
            r.active = ok
        end
    end
    return msView
end

local ordView = { ver = -1, items = {} }
local function RefreshOrders()
    if ordView.ver == State.version then return ordView end
    ordView.ver = State.version
    local items = ordView.items
    for i = #items, 1, -1 do items[i] = nil end
    local day = State.data.day
    for idx, ord in ipairs(State.data.orders or {}) do
        local qname = Config.QUALITIES[ord.minQ] and Config.QUALITIES[ord.minQ].name or "平装"
        local reqName = ord.titleId and Config.TITLES[ord.titleId].name or (Config.GENRES[ord.genreId].name .. "书")
        local rem = max(0, (ord.expireDay or day) - day + 1)
        local matchKey = State.FindOrderMatch(ord)
        items[idx] = {
            title = ord.client .. " · 需" .. qname .. "+ " .. reqName,
            sub = "赏金 ¥" .. ord.reward .. "  口碑+" .. (ord.rep or 2) .. "  余" .. rem .. "天",
            can = matchKey ~= nil,
            btn = matchKey and "交付" or "缺货",
        }
    end
    return ordView
end

local dossierCache = { key = nil, ver = -1, l1 = "", tierAuthor = "", priceStr = "", qc = TC.textDk, tc = TC.amberDk }
local function GetDossier(key)
    if dossierCache.key == key and dossierCache.ver == State.version then return dossierCache end
    dossierCache.key, dossierCache.ver = key, State.version
    local ti, q, g = State.BookInfo(key)
    if not ti then
        dossierCache.l1, dossierCache.tierAuthor, dossierCache.priceStr = "", "", ""
        dossierCache.qc, dossierCache.tc = TC.textDk, TC.amberDk
        return dossierCache
    end
    local tr = State.BookTier(ti)
    dossierCache.l1 = ti.name .. " · " .. q.full
    dossierCache.qc = Pix.Q[q.id]
    dossierCache.tierAuthor = (tr and (tr.short .. " " .. tr.name) or "经典") .. " · " .. (ti.author or "佚名")
    dossierCache.tc = tr and tr.color or TC.amberDk
    dossierCache.priceStr = g.name .. "  售价¥" .. State.BookPrice(key) .. "  借阅¥" .. State.RentFee(key)
    return dossierCache
end

local logTitleCache = { key = nil, ver = -1, str = "", qc = TC.textDk }
local function GetLogTitle(key)
    if logTitleCache.key == key and logTitleCache.ver == State.version then return logTitleCache end
    logTitleCache.key, logTitleCache.ver = key, State.version
    local ti, q = State.BookInfo(key)
    if ti and q then
        logTitleCache.str = "《" .. ti.name .. "》· " .. q.name
        logTitleCache.qc = Pix.Q[q.id]
    else
        logTitleCache.str, logTitleCache.qc = "", TC.textDk
    end
    return logTitleCache
end

local pageCache = { a = -1, b = -1, s = "1/1" }
local function PageTxt(a, b)
    if pageCache.a ~= a or pageCache.b ~= b then
        pageCache.a, pageCache.b = a, b
        pageCache.s = a .. "/" .. b
    end
    return pageCache.s
end

local function DrawShelfPlank(nvg, x, y, w, alpha)
    local a = floor(225 * alpha + 0.5)
    Pix.RectF(nvg, x, y, w, 4, COL_PLANK_TOP, a)
    Pix.RectF(nvg, x, y + 4, w, 3, COL_PLANK_BOT, a)
    Pix.RectF(nvg, x + 2, y + 7, w - 4, 2, COL_SHD, floor(55 * alpha))
end

local function DrawBadge(nvg, x, y, bw, bh, text, bg, fg, alpha)
    local a = floor(235 * alpha + 0.5)
    if nvgRoundedRect then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, bw, bh, 5)
        nvgFillColor(nvg, Pix.rgba(bg, a))
        nvgFill(nvg)
    else
        Pix.RectF(nvg, x, y, bw, bh, bg, a)
    end
    Pix.UiText(nvg, x + bw * 0.5, y + floor((bh - 11) * 0.5), text, 10.5, fg or TC.cream, "center", OPT_B)
end

local function DrawPager(w, nvg, BtnFn, x, y, page, pages)
    BtnFn(w, nvg, "prev", 0, x, y, 40, 26, "上页", page > 1 and "cream" or "disabled")
    Pix.UiText(nvg, x + 62, y + 6, PageTxt(page, pages), 11.5, TC.textDk, "center", OPT_C)
    BtnFn(w, nvg, "next", 0, x + 84, y, 40, 26, "下页", page < pages and "cream" or "disabled")
end

-- ---------------------------------------------------------------------------
-- 绘制全屏书库
-- ---------------------------------------------------------------------------
function LibraryScreen.Draw(w, nvg, l, cur, dotOrders, alpha, BtnFn, AddHitFn)
    local sx, sy, sw, sh = l.x, l.y, l.w, l.h
    local padX = 10
    local contentW = sw - padX * 2

    -- 1. 全屏米黄羊皮纸底 + 胡桃木顶栏
    if nvgLinearGradient and nvgFillPaint then
        local bgG = nvgLinearGradient(nvg, sx, sy, sx, sy + sh, Pix.rgba(TC.cream, 255), Pix.rgba(TC.creamDk, 255))
        nvgBeginPath(nvg)
        nvgRect(nvg, sx, sy, sw, sh)
        nvgFillPaint(nvg, bgG)
        nvgFill(nvg)
    else
        Pix.RectF(nvg, sx, sy, sw, sh, TC.cream, 255)
    end

    local hdrH = 48
    if nvgLinearGradient and nvgFillPaint then
        local hg = nvgLinearGradient(nvg, sx, sy, sx, sy + hdrH, Pix.rgba(TC.woodHi, 255), Pix.rgba(TC.wood, 255))
        nvgBeginPath(nvg)
        nvgRect(nvg, sx, sy, sw, hdrH)
        nvgFillPaint(nvg, hg)
        nvgFill(nvg)
    else
        Pix.RectF(nvg, sx, sy, sw, hdrH, TC.wood, 255)
    end
    Pix.RectF(nvg, sx, sy + hdrH - 2, sw, 2, TC.woodDk, 255)
    Pix.UiText(nvg, sx + 14, sy + 13, "拾页书库 · 馆藏总览", 18, TC.textLt, "left", OPT_HDR)
    local cx, cy = sx + sw - 24, sy + 24
    local closePrs = w.down and w.downX >= cx - 22 and w.downX <= cx + 22 and w.downY >= cy - 22 and w.downY <= cy + 22
    Theme.CloseBtn(nvg, cx, cy, 15, closePrs, alpha)
    AddHitFn(w, "close", 0, cx - 24, cy - 24, 48, 48)

    -- 2. 顶部 4 标签导航（馆藏全览 / 借售记录 / 名著图鉴 / 书客委托）
    local tabY = sy + hdrH + 8
    local tabGap = 6
    local tabW = floor((contentW - 3 * tabGap) / 4)
    for i = 1, 4 do
        local tx = sx + padX + (i - 1) * (tabW + tabGap)
        Theme.TabMark(nvg, tx, tabY, tabW, 28, LIB_TABS[i], cur.tab == i, alpha)
        if i == 4 and dotOrders then
            Theme.BadgeRed(nvg, tx + tabW - 5, tabY + 4, nil, alpha)
        end
        AddHitFn(w, "tab", i, tx, tabY, tabW, 28)
    end

    local bodyTop = tabY + 34
    local btnY = sy + sh - 56
    local footTop = btnY - 8

    -- =======================================================================
    -- Tab 1: 馆藏全览（汇总卡 + 状态筛选 + 无边框3D陈列架 + 档案详情）
    -- =======================================================================
    if cur.tab == 1 then
        local st = EnsureStats()
        -- 4 格实时统计按钮
        local statGap = 6
        local statW = floor((contentW - 3 * statGap) / 4)
        local statH = 26
        local stKeys = ST_KEYS
        local stVals = st.vals
        local stCols = ST_COLS
        for k = 1, 4 do
            local bx = sx + padX + (k - 1) * (statW + statGap)
            local act = (cur.filter == stKeys[k])
            if nvgRoundedRect then
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, bx, bodyTop, statW, statH, 7)
                nvgFillColor(nvg, Pix.rgba(act and stCols[k] or TC.creamDk, act and 240 or 225))
                nvgFill(nvg)
                if nvgStroke then
                    nvgStrokeWidth(nvg, act and 1.6 or 1.1)
                    nvgStrokeColor(nvg, Pix.rgba(stCols[k], act and 255 or 145))
                    nvgStroke(nvg)
                end
            else
                Pix.RectF(nvg, bx, bodyTop, statW, statH, act and stCols[k] or TC.creamDk, 235)
            end
            Pix.UiText(nvg, bx + statW * 0.5, bodyTop + 6, stVals[k], 11.5, act and TC.cream or stCols[k], "center", OPT_LB)
            AddHitFn(w, "stat", k, bx, bodyTop, statW, statH)
        end

        -- 5 项状态筛选胶囊（全部 / 在架 / 在库 / 借出中 / 已售）
        local chipY = bodyTop + statH + 6
        local chipGap = 5
        local chipW = floor((contentW - 4 * chipGap) / 5)
        for k = 1, 5 do
            local fx = sx + padX + (k - 1) * (chipW + chipGap)
            Theme.TabMark(nvg, fx, chipY, chipW, 24, FILTER_NAMES[k], cur.filter == FILTER_IDS[k], alpha)
            AddHitFn(w, "filter", k, fx, chipY, chipW, 24)
        end

        local av = RefreshAllView(cur.filter)
        local list = av.list
        local dossierH = 112
        local dy = footTop - dossierH
        local gridTop = chipY + 30
        local gridAvail = dy - gridTop - 6

        local rows = (gridAvail >= 280) and 3 or 2
        local perPage = rows * 4
        cur._perPage = perPage
        local pages = max(1, (#list + perPage - 1) // perPage)
        if cur.page > pages then cur.page = pages end
        local base = (cur.page - 1) * perPage
        if cur.sel > #list - base then cur.sel = max(1, #list - base) end

        if #list == 0 then
            Theme.Inset(nvg, sx + padX, gridTop, contentW, gridAvail, alpha)
            Theme.EmptyState(nvg, sx + sw * 0.5, gridTop + floor(gridAvail * 0.52), "ic_books", av.emptyHint)
        else
            local colGap = 4
            local rowGap = 8
            local cw = floor((contentW - colGap * 3) / 4)
            local chMax = floor((gridAvail - (rows - 1) * rowGap) / rows)
            local ch = min(116, max(80, min(floor((cw - 4) / 0.75 + 4), chMax)))
            for row = 0, rows - 1 do
                local ry = gridTop + row * (ch + rowGap)
                DrawShelfPlank(nvg, sx + padX, ry + ch - 2, contentW, alpha)
            end
            for k = 1, perPage do
                local col, row = (k - 1) % 4, (k - 1) // 4
                local cxCell = sx + padX + col * (cw + colGap)
                local cyCell = gridTop + row * (ch + rowGap)
                local it = list[base + k]
                if it then
                    local bd = STATUS_BADGE[it.status]
                    local stKind = (it.status == "rented" or it.status == "sold") and it.status or nil
                    LibraryScreen.DrawBookCell(nvg, cxCell, cyCell, cw, ch, it.key, cur.sel == k,
                        it.shortLoc, bd and bd.bg or TC.woodDk, TC.cream, BOOK_MINI_OPT, stKind)
                    AddHitFn(w, "cell", k, cxCell, cyCell, cw, ch)
                end
            end
        end

        -- 底部图书管理员档案详情卡
        Theme.Inset(nvg, sx + padX, dy, contentW, dossierH, alpha)
        local sel = list[base + cur.sel]
        if sel then
            local info = GetDossier(sel.key)
            local bd = STATUS_BADGE[sel.status] or STATUS_BADGE.shelf
            local selQ = select(2, State.BookInfo(sel.key))
            Theme.BookAura(nvg, sx + padX + 10, dy + 12, 52, 70, selQ and selQ.id or 1, false, false)
            Sprites.Book3D(nvg, sel.key, sx + padX + 10, dy + 12, 52, 70, BOOK_MINI_OPT)
            local tx = sx + padX + 70
            Pix.UiText(nvg, tx, dy + 10, info.l1, 14, info.qc, "left", OPT_LB)
            Pix.UiText(nvg, tx, dy + 31, info.tierAuthor, 11.5, info.tc, "left", OPT_LB)
            DrawBadge(nvg, tx, dy + 50, 50, 18, bd.text, bd.bg, TC.cream, alpha)
            Pix.UiText(nvg, tx + 56, dy + 52, sel.locText, 11.5, TC.woodDk, "left", OPT_LB)
            Pix.UiText(nvg, tx, dy + 78, info.priceStr, 11.5, TC.textSub, "left", OPT_L)
        else
            Pix.UiText(nvg, sx + padX + 14, dy + 42, "点击书籍查看所在书架排位、借出与售出档案", 12, TC.textSub, "left", OPT_L)
        end
        DrawPager(w, nvg, BtnFn, sx + sw - padX - 128, dy + dossierH - 33, cur.page, pages)

        -- 底部 3 按钮（关闭 / 翻阅本书 / 跳转）
        local bw1 = 76
        local bw2 = 104
        local bw3 = contentW - bw1 - bw2 - 16
        BtnFn(w, nvg, "close", 0, sx + padX, btnY, bw1, 44, "关闭", "cream")
        BtnFn(w, nvg, "read", 0, sx + padX + bw1 + 8, btnY, bw2, 44, "翻阅本书", sel and "info" or "disabled")
        local ctxLbl, ctxStyle = "去开盲盒", "primary"
        if sel and sel.status == "shelf" and sel.shelfId then
            ctxLbl, ctxStyle = SHELF_VIEW_TXT[sel.shelfId] or "看书架", "buy"
        elseif sel and sel.status == "stock" then
            ctxLbl = (State.TotalEmptySlots() > 0) and "去上架" or "书架已满"
            ctxStyle = (State.TotalEmptySlots() > 0) and "primary" or "disabled"
        elseif sel and sel.status == "rented" then
            ctxLbl, ctxStyle = "查看记录", "cream"
        end
        BtnFn(w, nvg, "ok", 0, sx + padX + bw1 + bw2 + 16, btnY, bw3, 44, ctxLbl, ctxStyle)

    -- =======================================================================
    -- Tab 2: 借售记录（借出 / 归还 / 售出详细账本）
    -- =======================================================================
    elseif cur.tab == 2 then
        local chipGap = 6
        local chipW = floor((contentW - 3 * chipGap) / 4)
        for k = 1, 4 do
            local fx = sx + padX + (k - 1) * (chipW + chipGap)
            Theme.TabMark(nvg, fx, bodyTop, chipW, 26, LOG_NAMES[k], cur.logFilter == LOG_IDS[k], alpha)
            AddHitFn(w, "logFilter", k, fx, bodyTop, chipW, 26)
        end

        local lv = RefreshLogView(cur.logFilter)
        local list = lv.list
        local listTop = bodyTop + 34
        local listAvail = footTop - listTop - 36
        local rowGap = 8
        local rowH = 72
        local perPage = max(3, min(7, floor((listAvail + rowGap) / (rowH + rowGap))))
        cur._perPage = perPage
        local pages = max(1, (#list + perPage - 1) // perPage)
        if cur.page > pages then cur.page = pages end
        local base = (cur.page - 1) * perPage
        if cur.sel > #list - base then cur.sel = max(1, #list - base) end

        if #list == 0 then
            Theme.Inset(nvg, sx + padX, listTop, contentW, listAvail, alpha)
            Theme.EmptyState(nvg, sx + sw * 0.5, listTop + floor(listAvail * 0.5), "ic_orders", "暂无借书或售书记录，开门接待读者吧")
        else
            for k = 1, perPage do
                local it = list[base + k]
                if not it then break end
                local ry = listTop + (k - 1) * (rowH + rowGap)
                local isSel = (cur.sel == k)
                Theme.Inset(nvg, sx + padX, ry, contentW, rowH, alpha)
                if isSel and nvgRoundedRect and nvgStroke then
                    nvgBeginPath(nvg)
                    nvgRoundedRect(nvg, sx + padX + 1, ry + 1, contentW - 2, rowH - 2, 10)
                    nvgStrokeWidth(nvg, 2)
                    nvgStrokeColor(nvg, Pix.rgba(TC.amber, 235))
                    nvgStroke(nvg)
                end
                LibraryScreen.DrawBookCell(nvg, sx + padX + 8, ry + 6, 44, 60, it.key, false, nil, nil, nil, BOOK_MINI_OPT)
                local lt = GetLogTitle(it.key)
                Pix.UiText(nvg, sx + padX + 60, ry + 11, lt.str, 13.5, lt.qc, "left", OPT_LB)
                local bd = (it.act == "rent" and it.returned) and LOG_BADGE.retOk or (LOG_BADGE[it.act] or LOG_BADGE.sell)
                DrawBadge(nvg, sx + sw - padX - 70, ry + 10, 60, 20, bd.text, bd.bg, TC.cream, alpha)
                Pix.UiText(nvg, sx + padX + 60, ry + 38, it.detailText, 11.5, TC.textDk, "left", OPT_L)
                AddHitFn(w, "cell", k, sx + padX, ry, contentW, rowH)
            end
        end

        local sel = list[base + cur.sel]
        DrawPager(w, nvg, BtnFn, sx + sw - padX - 128, footTop - 32, cur.page, pages)
        local bw1 = floor((contentW - 8) * 0.36)
        local bw2 = contentW - 8 - bw1
        BtnFn(w, nvg, "close", 0, sx + padX, btnY, bw1, 44, "关闭", "cream")
        BtnFn(w, nvg, "read", 0, sx + padX + bw1 + 8, btnY, bw2, 44, "翻阅本书", sel and "primary" or "disabled")

    -- =======================================================================
    -- Tab 3: 名著图鉴（图鉴网格 / 公认套系羁绊 / 双轨藏书里程碑）
    -- =======================================================================
    elseif cur.tab == 3 then
        local compMode = cur.compMode or 1
        local modeW = floor((contentW - 8) / 3)
        for m = 1, 3 do
            local mx = sx + padX + (m - 1) * (modeW + 4)
            Theme.TabMark(nvg, mx, bodyTop, modeW, 24, COMP_MODES[m], compMode == m, alpha)
            AddHitFn(w, "compMode", m, mx, bodyTop, modeW, 24)
        end

        if compMode == 1 then
            local chipY = bodyTop + 28
            local chipGap = 4
            local chipW = floor((contentW - 5 * chipGap) / 6)
            for idx = 1, 6 do
                local g = idx - 1
                local fx = sx + padX + (idx - 1) * (chipW + chipGap)
                Theme.TabMark(nvg, fx, chipY, chipW, 24, GENRE_CHIPS[idx], cur.genre == g, alpha)
                AddHitFn(w, "genre", g, fx, chipY, chipW, 24)
            end

            local cv = RefreshComp(cur.genre)
            local list = cv.list
            local dossierH = 104
            local dy = footTop - dossierH
            local gridTop = chipY + 30
            local gridAvail = dy - gridTop - 6

            local rows = (gridAvail >= 280) and 3 or 2
            local perPage = rows * 4
            cur._perPage = perPage
            local pages = max(1, (#list + perPage - 1) // perPage)
            if cur.page > pages then cur.page = pages end
            local base = (cur.page - 1) * perPage
            if cur.sel > #list - base then cur.sel = max(1, #list - base) end

            local colGap = 4
            local rowGap = 8
            local cw = floor((contentW - colGap * 3) / 4)
            local chMax = floor((gridAvail - (rows - 1) * rowGap) / rows)
            local ch = min(116, max(80, min(floor((cw - 4) / 0.75 + 4), chMax)))
            for row = 0, rows - 1 do
                DrawShelfPlank(nvg, sx + padX, gridTop + row * (ch + rowGap) + ch - 2, contentW, alpha)
            end
            for k = 1, perPage do
                local col, row = (k - 1) % 4, (k - 1) // 4
                local cxCell = sx + padX + col * (cw + colGap)
                local cyCell = gridTop + row * (ch + rowGap)
                local it = list[base + k]
                if it then
                    if it.has then
                        LibraryScreen.DrawBookCell(nvg, cxCell, cyCell, cw, ch, it.key, cur.sel == k, nil, nil, nil, BOOK_MINI_OPT)
                    else
                        LibraryScreen.DrawBookCell(nvg, cxCell, cyCell, cw, ch, nil, cur.sel == k, nil, nil, nil, nil, nil, it.q)
                        Pix.UiText(nvg, cxCell + cw * 0.5, cyCell + ch * 0.5 - 10, "?", 18, COL_EMPTY_LOCK, "center", OPT_CB)
                    end
                    AddHitFn(w, "cell", k, cxCell, cyCell, cw, ch)
                end
            end

            Theme.Inset(nvg, sx + padX, dy, contentW, dossierH, alpha)
            local sel = list[base + cur.sel]
            if sel then
                Pix.UiText(nvg, sx + padX + 12, dy + 8, sel.label, 13.5, sel.has and sel.qc or TC.textSub, "left", sel.has and OPT_LB or OPT_L)
                Pix.UiText(nvg, sx + padX + 12, dy + 29, sel.tierAuthor, 12, sel.has and sel.tc or TC.textSub, "left", OPT_L)
            end
            Pix.UiText(nvg, sx + padX + 12, dy + 54, cv.setTxt, 12, TC.textDk, "left", OPT_L)
            Pix.UiText(nvg, sx + padX + 12, dy + 74, cv.setSub, 11, TC.amberDk, "left", OPT_L)
            DrawPager(w, nvg, BtnFn, sx + sw - padX - 128, dy + dossierH - 33, cur.page, pages)

            local bw1 = floor((contentW - 8) * 0.36)
            local bw2 = contentW - 8 - bw1
            BtnFn(w, nvg, "close", 0, sx + padX, btnY, bw1, 44, "关闭", "cream")
            BtnFn(w, nvg, "read", 0, sx + padX + bw1 + 8, btnY, bw2, 44,
                (sel and sel.has) and "翻阅本书" or "尚未收藏",
                (sel and sel.has) and "primary" or "disabled")

        elseif compMode == 2 then
            local bv = RefreshBonds()
            local totalBonds = #(Config.BOOK_BONDS or {})
            local perPage = 4
            cur._perPage = perPage
            local pages = max(1, (totalBonds + perPage - 1) // perPage)
            if cur.page > pages then cur.page = pages end
            local base = (cur.page - 1) * perPage

            Pix.UiText(nvg, sx + padX + 2, bodyTop + 31, bv.summaryStr, 12, TC.woodDk, "left", OPT_LB)
            local listTop = bodyTop + 52
            local listAvail = footTop - listTop - 38
            local rowGap = 8
            local cardH = min(98, max(78, floor((listAvail - (perPage - 1) * rowGap) / perPage)))
            for k = 1, perPage do
                local it = bv.items[base + k]
                if not it or it.count <= 0 then break end
                local ry = listTop + (k - 1) * (cardH + rowGap)
                Theme.Inset(nvg, sx + padX, ry, contentW, cardH, alpha)
                Pix.UiText(nvg, sx + padX + 10, ry + 7, it.name, 13, it.unlocked and TC.woodDk or TC.textDk, "left", OPT_LB)
                Pix.UiText(nvg, sx + padX + 150, ry + 8, it.desc, 11.5, TC.amberDk, "left", OPT_L)
                Pix.UiText(nvg, sx + sw - padX - 10, ry + 8, it.statStr, 11.5, it.statCol, "right", OPT_LB)

                local cnt = it.count
                local subGap = 6
                local subW = floor((contentW - 20 - (cnt - 1) * subGap) / math.max(cnt, 4))
                local bookY = ry + 26
                local bookH = max(34, cardH - 44)
                for j = 1, cnt do
                    local bk = it.books[j]
                    local bx = sx + padX + 10 + (j - 1) * (subW + subGap)
                    if bk.has then
                        LibraryScreen.DrawBookCell(nvg, bx, bookY, subW, bookH, bk.key, false, nil, nil, nil, BOOK_MINI_OPT)
                    else
                        LibraryScreen.DrawBookCell(nvg, bx, bookY, subW, bookH, nil, false, nil, nil, nil, nil, nil, 3)
                        Pix.UiText(nvg, bx + subW * 0.5, bookY + bookH * 0.5 - 8, "?", 14, COL_EMPTY_LOCK, "center", OPT_CB)
                    end
                    Pix.UiText(nvg, bx + subW * 0.5, bookY + bookH + 1, bk.name, 10, bk.has and TC.textDk or TC.textSub, "center", OPT_C)
                end
            end
            DrawPager(w, nvg, BtnFn, sx + sw - padX - 128, footTop - 32, cur.page, pages)
            BtnFn(w, nvg, "close", 0, sx + padX, btnY, contentW, 44, "关闭", "cream")

        else
            local mv = RefreshMilestones()
            local topY = bodyTop + 30
            local availH = footTop - topY - 4
            local topH = floor(availH * 0.53)
            local botH = availH - topH - 8

            -- 轨1：名著收录轨
            Theme.Inset(nvg, sx + padX, topY, contentW, topH, alpha)
            Pix.UiText(nvg, sx + padX + 12, topY + 8, "名著收录轨", 13.5, TC.woodDk, "left", OPT_LB)
            Pix.UiText(nvg, sx + sw - padX - 12, topY + 9, mv.titleHead, 12, TC.amberDk, "right", OPT_LB)
            local barW = contentW - 24
            if nvgRoundedRect then
                nvgBeginPath(nvg); nvgRoundedRect(nvg, sx + padX + 12, topY + 28, barW, 7, 3.5)
                nvgFillColor(nvg, Pix.rgba(TC.creamEdge, 165)); nvgFill(nvg)
                local fw = floor(barW * mv.titleFrac + 0.5)
                if fw > 0 then
                    nvgBeginPath(nvg); nvgRoundedRect(nvg, sx + padX + 12, topY + 28, max(6, fw), 7, 3.5)
                    nvgFillColor(nvg, Pix.rgba(TC.green, 235)); nvgFill(nvg)
                end
            end
            local rStep1 = max(24, floor((topH - 44) / 5))
            for i = 1, 5 do
                local mr = mv.titleRows[i]
                local ry = topY + 40 + (i - 1) * rStep1
                Pix.UiText(nvg, sx + padX + 12, ry, mr.left, 11.5, mr.active and TC.woodDk or TC.textSub, "left", mr.active and OPT_LB or OPT_L)
                Pix.UiText(nvg, sx + sw - padX - 56, ry, mr.right, 11.5, mr.active and TC.amberDk or TC.textSub, "right", OPT_L)
                Pix.UiText(nvg, sx + sw - padX - 12, ry, mr.badge, 11, mr.active and TC.greenDk or TC.textSub, "right", OPT_LB)
            end

            -- 轨2：孤本珍藏轨
            local y2 = topY + topH + 8
            Theme.Inset(nvg, sx + padX, y2, contentW, botH, alpha)
            Pix.UiText(nvg, sx + padX + 12, y2 + 8, "孤本珍藏轨", 13.5, TC.woodDk, "left", OPT_LB)
            Pix.UiText(nvg, sx + sw - padX - 12, y2 + 9, mv.rareHead, 12, TC.amberDk, "right", OPT_LB)
            if nvgRoundedRect then
                nvgBeginPath(nvg); nvgRoundedRect(nvg, sx + padX + 12, y2 + 28, barW, 7, 3.5)
                nvgFillColor(nvg, Pix.rgba(TC.creamEdge, 165)); nvgFill(nvg)
                local fw = floor(barW * mv.rareFrac + 0.5)
                if fw > 0 then
                    nvgBeginPath(nvg); nvgRoundedRect(nvg, sx + padX + 12, y2 + 28, max(6, fw), 7, 3.5)
                    nvgFillColor(nvg, Pix.rgba(TC.amber, 240)); nvgFill(nvg)
                end
            end
            local rStep2 = max(24, floor((botH - 44) / 4))
            for i = 1, 4 do
                local mr = mv.rareRows[i]
                local ry = y2 + 40 + (i - 1) * rStep2
                Pix.UiText(nvg, sx + padX + 12, ry, mr.left, 11.5, mr.active and TC.woodDk or TC.textSub, "left", mr.active and OPT_LB or OPT_L)
                Pix.UiText(nvg, sx + sw - padX - 56, ry, mr.right, 11.5, mr.active and TC.amberDk or TC.textSub, "right", OPT_L)
                Pix.UiText(nvg, sx + sw - padX - 12, ry, mr.badge, 11, mr.active and TC.greenDk or TC.textSub, "right", OPT_LB)
            end

            BtnFn(w, nvg, "close", 0, sx + padX, btnY, contentW, 44, "关闭", "cream")
        end

    -- =======================================================================
    -- Tab 4: 书客委托
    -- =======================================================================
    else
        local ov = RefreshOrders()
        local ch = 104
        for idx = 1, 3 do
            local ry = bodyTop + 6 + (idx - 1) * (ch + 12)
            Theme.Inset(nvg, sx + padX, ry, contentW, ch, alpha)
            local it = ov.items[idx]
            if it then
                Pix.UiText(nvg, sx + padX + 12, ry + 20, it.title, 14.5, TC.textDk, "left", OPT_LB)
                Pix.UiText(nvg, sx + padX + 12, ry + 54, it.sub, 12.5, TC.amberDk, "left", OPT_L)
                BtnFn(w, nvg, "deliver", idx, sx + sw - padX - 80, ry + 32, 72, 40, it.btn, it.can and "buy" or "disabled")
            else
                Pix.UiText(nvg, sx + sw * 0.5, ry + 42, "今日此栏委托已完成 明日刷新", 13, TC.textSub, "center", OPT_C)
            end
        end
        Pix.UiText(nvg, sx + sw * 0.5, footTop - 28, "委托需从库存直接交付，不会拿走书架上的书", 12, TC.textSub, "center", OPT_C)
        BtnFn(w, nvg, "close", 0, sx + padX, btnY, contentW, 44, "关闭", "cream")
    end

    AddHitFn(w, "panel", 0, sx, sy, sw, sh)
end

-- ---------------------------------------------------------------------------
-- 交互处理（含跳转至具体书架或开启阅读器）
-- ---------------------------------------------------------------------------
function LibraryScreen.Click(kind, i, cur, hooks)
    if kind == "tab" then
        cur.tab, cur.page, cur.sel = i, 1, 1
    elseif kind == "stat" then
        local f = FILTER_IDS[i + 1] or "all"
        cur.filter = (cur.filter == f) and "all" or f
        cur.page, cur.sel = 1, 1
    elseif kind == "filter" then
        cur.filter = FILTER_IDS[i] or "all"
        cur.page, cur.sel = 1, 1
    elseif kind == "logFilter" then
        cur.logFilter = LOG_IDS[i] or "all"
        cur.page, cur.sel = 1, 1
    elseif kind == "genre" then
        cur.genre, cur.page, cur.sel = i, 1, 1
    elseif kind == "compMode" then
        cur.compMode, cur.page, cur.sel = i, 1, 1
    elseif kind == "cell" then
        cur.sel = i
    elseif kind == "prev" then
        if cur.page > 1 then cur.page, cur.sel = cur.page - 1, 1 end
    elseif kind == "next" then
        local total
        if cur.tab == 1 then
            total = #RefreshAllView(cur.filter).list
        elseif cur.tab == 2 then
            total = #RefreshLogView(cur.logFilter).list
        elseif cur.compMode == 2 then
            total = #(Config.BOOK_BONDS or {})
        else
            total = #RefreshComp(cur.genre).list
        end
        local perPage = cur._perPage or ((cur.tab == 2) and 5 or ((cur.tab == 3 and cur.compMode == 2) and 4 or 8))
        local pages = max(1, (total + perPage - 1) // perPage)
        if cur.page < pages then cur.page, cur.sel = cur.page + 1, 1 end
    elseif kind == "read" then
        local perPage = cur._perPage or ((cur.tab == 2) and 5 or 8)
        if cur.tab == 1 then
            local it = RefreshAllView(cur.filter).list[(cur.page - 1) * perPage + cur.sel]
            if it then hooks.openReader(it.key) end
        elseif cur.tab == 2 then
            local it = RefreshLogView(cur.logFilter).list[(cur.page - 1) * perPage + cur.sel]
            if it then hooks.openReader(it.key) end
        elseif cur.tab == 3 then
            local it = RefreshComp(cur.genre).list[(cur.page - 1) * perPage + cur.sel]
            if it and it.has then
                hooks.openReader(it.key)
            else
                hooks.toast("先开盲盒收藏这本书再翻阅")
            end
        end
    elseif (kind == "ok" or kind == "ctx") and cur.tab == 1 then
        local perPage = cur._perPage or 8
        local it = RefreshAllView(cur.filter).list[(cur.page - 1) * perPage + cur.sel]
        if it and it.status == "shelf" and it.shelfId then
            hooks.openShelf(it.shelfId)
        elseif it and it.status == "stock" then
            if State.TotalEmptySlots() > 0 then
                hooks.closeAll()
                hooks.goStock()
            else
                hooks.toast("书架已满，先去升级扩容吧")
            end
        elseif it and it.status == "rented" then
            cur.tab, cur.logFilter, cur.page, cur.sel = 2, "rent", 1, 1
        else
            hooks.closeAll()
            hooks.openShop()
        end
    elseif kind == "deliver" then
        local ok, got, rep = State.DeliverOrder(i)
        if ok then
            Audio.Play("order", 0.85)
            hooks.flyCoin(260, 260)
            hooks.toast("交付委托 +¥" .. got .. " 口碑+" .. rep)
            hooks.saveNow(false)
        else
            hooks.toast(got or "无法交付")
        end
    end
end

return LibraryScreen
