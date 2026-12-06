-- ============================================================================
-- RestockModal.lua  独立库存补货分页弹窗（O(8) 恒定渲染 + 分类/品质/排序筛选 + 零堆分配）
--   1. 将原本挤在书架底部的库存网格拆为独立弹窗，使书架与库存各自拥有 C 位大图书本
--   2. 固定每页 8 格（2×4）+ 常驻「上一页 / 第 X/Y 页 · 共 Z 种 / 下一页」，条目再多也零卡顿
--   3. 严格每帧零堆分配（所有列表、标题、页码与状态字串按 State.version + 筛选键懒缓存）
-- ============================================================================

local State = require("game/State")
local Pix = require("render/Pix")
local Theme = require("ui/Theme")
local LibraryScreen = require("ui/LibraryScreen")

local RestockModal = {}

local TC = Theme.C
local floor, max, min = math.floor, math.max, math.min

local PER_PAGE = 8
local BOOK_OPT = { noFx = true, fullBleed = true }
local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_R   = { bold = false, alpha = 255 }
local COL_PLANK_TOP = { 166, 112, 68 }
local COL_PLANK_BOT = { 116, 74, 42 }
local COL_SHD       = { 36, 22, 14 }

local GENRE_CHIPS = { "全", "小说", "漫画", "科普", "历史", "诗歌" }
local Q_CHIPS     = { "全品", "旧盗", "平装", "精装", "签孤" }
local SORT_ORDER  = { "priceDesc", "priceAsc", "countDesc" }
local SORT_LABELS = { priceDesc = "高价↓", priceAsc = "低价↑", countDesc = "数量↓" }

local CNT_TXT = {}
local function CountBadge(n)
    local s = CNT_TXT[n]
    if not s then
        s = "x" .. n
        CNT_TXT[n] = s
    end
    return s
end

-- ---------------------------------------------------------------------------
-- 懒缓存数据层（仅在 State.version / 筛选 / 排序 / 选中变化时更新）
-- ---------------------------------------------------------------------------
local rawInv, rawVer = {}, -1
local view = {
    ver = -1, genre = -1, qFilter = -1, sort = "",
    list = {}, totalCopies = 0, countTxt = "库存 0种/0本",
}
local hdrCache = { ver = -1, shelf = -1, str = "" }
local pgCache  = { page = -1, pages = -1, count = -1, str = "第 1/1 页 · 共 0 种" }
local detCache = {
    ver = -1, key = nil, count = -1,
    l1 = "", l2 = "", l1Col = TC.textDk, l2Col = TC.textSub,
}

local function MatchQuality(qId, qFilter)
    if qFilter == 0 then return true end
    if qFilter == 1 then return qId <= 2 end
    if qFilter == 2 then return qId == 3 end
    if qFilter == 3 then return qId == 4 end
    return qId >= 5
end

local function SorterPriceDesc(a, b)
    if a.price ~= b.price then return a.price > b.price end
    if a.q ~= b.q then return a.q > b.q end
    return a.key < b.key
end
local function SorterPriceAsc(a, b)
    if a.price ~= b.price then return a.price < b.price end
    if a.q ~= b.q then return a.q < b.q end
    return a.key < b.key
end
local function SorterCountDesc(a, b)
    if a.count ~= b.count then return a.count > b.count end
    if a.price ~= b.price then return a.price > b.price end
    return a.key < b.key
end

function RestockModal.RefreshView(genre, qFilter, sortMode)
    if rawVer ~= State.version then
        rawVer = State.version
        State.InvList(rawInv)
    end
    genre = genre or 0
    qFilter = qFilter or 0
    sortMode = sortMode or "priceDesc"
    if view.ver == rawVer and view.genre == genre and view.qFilter == qFilter and view.sort == sortMode then
        return view
    end
    view.ver, view.genre, view.qFilter, view.sort = rawVer, genre, qFilter, sortMode

    local list = view.list
    for i = #list, 1, -1 do list[i] = nil end
    local copies = 0
    for _, it in ipairs(rawInv) do
        local ti, q = State.BookInfo(it.key)
        local gMatch = (genre == 0) or (ti and ti.genre == genre)
        local qId = q and q.id or 1
        if gMatch and MatchQuality(qId, qFilter) then
            list[#list + 1] = it
            copies = copies + (it.count or 0)
        end
    end
    if sortMode == "priceAsc" then
        table.sort(list, SorterPriceAsc)
    elseif sortMode == "countDesc" then
        table.sort(list, SorterCountDesc)
    else
        table.sort(list, SorterPriceDesc)
    end
    view.totalCopies = copies
    view.countTxt = "筛选 " .. #list .. "种/" .. copies .. "本"
    return view
end

local function EnsureHdr(shelfId)
    if hdrCache.ver ~= State.version or hdrCache.shelf ~= shelfId then
        hdrCache.ver, hdrCache.shelf = State.version, shelfId
        local cap = State.ShelfCapacity()
        local emp = State.ShelfEmptyCount(shelfId)
        hdrCache.str = "书架 " .. shelfId .. " · 空位 " .. emp .. "/" .. cap
    end
    return hdrCache.str
end

local function EnsurePager(page, pages, count)
    if pgCache.page ~= page or pgCache.pages ~= pages or pgCache.count ~= count then
        pgCache.page, pgCache.pages, pgCache.count = page, pages, count
        pgCache.str = "第 " .. page .. "/" .. pages .. " 页 · 共 " .. count .. " 种"
    end
    return pgCache.str
end

local function EnsureDet(it)
    local k = it and it.key or nil
    local c = it and (it.count or 0) or 0
    if detCache.ver == State.version and detCache.key == k and detCache.count == c then
        return detCache
    end
    detCache.ver, detCache.key, detCache.count = State.version, k, c
    if not k then
        detCache.l1 = "当前筛选暂无可上架的库存书"
        detCache.l2 = "切换上方分类/品质筛选，或去开盲盒补货"
        detCache.l1Col, detCache.l2Col = TC.textSub, TC.textSub
        return detCache
    end
    local ti, q, g = State.BookInfo(k)
    if ti and q then
        local tr = State.BookTier(ti)
        detCache.l1 = ti.name .. " · " .. q.full .. "（库存 " .. c .. " 本）"
        detCache.l1Col = Pix.Q[q.id] or TC.textDk
        detCache.l2 = (tr and tr.short or "经典") .. " · " .. (g and g.name or "")
            .. " · 售¥" .. State.BookPrice(k) .. " · 借¥" .. State.RentFee(k)
        detCache.l2Col = TC.textDk
    end
    return detCache
end

local function DrawPlank(nvg, x, y, w, alpha)
    local a = floor(215 * alpha + 0.5)
    Pix.RectF(nvg, x, y, w, 3, COL_PLANK_TOP, a)
    Pix.RectF(nvg, x, y + 3, w, 2, COL_PLANK_BOT, a)
    Pix.RectF(nvg, x + 2, y + 5, w - 4, 2, COL_SHD, floor(45 * alpha))
end

-- ---------------------------------------------------------------------------
-- 绘制独立库存补货弹窗
-- ---------------------------------------------------------------------------
function RestockModal.Draw(w, nvg, l, cur, alpha, FrameFn, InsetFn, BtnFn, AddHitFn)
    local v = RestockModal.RefreshView(cur.genre, cur.qFilter, cur.sort)
    local list = v.list
    local pages = max(1, (#list + PER_PAGE - 1) // PER_PAGE)
    if cur.page > pages then cur.page = pages end
    if cur.page < 1 then cur.page = 1 end
    local base = (cur.page - 1) * PER_PAGE
    if cur.sel > #list - base then cur.sel = max(1, #list - base) end

    local pwPre = min(l.w - 36, 336)
    local padX = 10
    local innerPre = pwPre - padX * 2
    local colGap = 4
    local rowGap = 6
    local cwPre = floor((innerPre - 3 * colGap) / 4)
    local botRes = 154
    local availPre = max(148, (l.h - 36) - 104 - botRes)
    local chPre = min(104, max(72, min(floor((cwPre - 4) / 0.75 + 4), floor((availPre - rowGap - 10) / 2))))
    local boxH = 2 * chPre + rowGap + 12
    local ph = min(l.h - 36, 104 + boxH + botRes)
    local px, py, pw = FrameFn(w, nvg, l, ph, "库存补货", true)
    local innerW = pw - padX * 2

    -- 1. 书架空位与库存计数条
    local hdrY = py + 28
    Pix.UiText(nvg, px + padX + 2, hdrY, EnsureHdr(cur.shelf), 12, TC.amberDk, "left", OPT_LB)
    Pix.UiText(nvg, px + pw - padX - 2, hdrY, v.countTxt, 11.5, TC.textSub, "right", OPT_R)

    -- 2. 第一行筛选：全 / 小说 / 漫画 / 科普 / 历史 / 诗歌
    local gY = py + 47
    local gGap = 4
    local gW = floor((innerW - 5 * gGap) / 6)
    for idx = 1, 6 do
        local g = idx - 1
        local fx = px + padX + (idx - 1) * (gW + gGap)
        Theme.TabMark(nvg, fx, gY, gW, 23, GENRE_CHIPS[idx], (cur.genre or 0) == g, alpha)
        AddHitFn(w, "genre", g, fx, gY, gW, 23)
    end

    -- 3. 第二行筛选：全品 / 旧盗 / 平装 / 精装 / 签孤 + 右侧排序开关
    local qY = py + 74
    local sortW = 68
    local qAvail = innerW - sortW - 6
    local qGap = 4
    local qW = floor((qAvail - 4 * qGap) / 5)
    for idx = 1, 5 do
        local qf = idx - 1
        local fx = px + padX + (idx - 1) * (qW + qGap)
        Theme.TabMark(nvg, fx, qY, qW, 23, Q_CHIPS[idx], (cur.qFilter or 0) == qf, alpha)
        AddHitFn(w, "qfilter", qf, fx, qY, qW, 23)
    end
    local sortLbl = SORT_LABELS[cur.sort or "priceDesc"] or "高价↓"
    BtnFn(w, nvg, "sort", 0, px + pw - padX - sortW, qY - 1, sortW, 24, sortLbl, "info")

    -- 4. C 位大图库存网格（固定 2×4 = 8 格 + 木架线 + 超大立绘）
    local gridTop = py + 104
    local cw = floor((innerW - 3 * colGap) / 4)
    local ch = chPre

    InsetFn(nvg, px + 8, gridTop - 4, pw - 16, boxH)
    if #list == 0 then
        Theme.EmptyState(nvg, px + pw * 0.5, gridTop + floor(boxH * 0.48), "ic_books", "当前筛选暂无库存")
    else
        for row = 0, 1 do
            DrawPlank(nvg, px + padX + 2, gridTop + row * (ch + rowGap) + ch - 2, innerW - 4, alpha)
        end
        for k = 1, PER_PAGE do
            local col, row = (k - 1) % 4, (k - 1) // 4
            local cx = px + padX + col * (cw + colGap)
            local cy = gridTop + row * (ch + rowGap)
            local it = list[base + k]
            if it then
                local btxt = (it.count and it.count > 1) and CountBadge(it.count) or nil
                LibraryScreen.DrawBookCell(nvg, cx, cy, cw, ch, it.key, cur.sel == k, btxt, TC.woodDk, TC.cream, BOOK_OPT)
                AddHitFn(w, "inv", k, cx, cy, cw, ch)
            else
                LibraryScreen.DrawBookCell(nvg, cx, cy, cw, ch, nil, false)
            end
        end
    end

    -- 5. 常驻显式上下页翻页栏（防止大库存卡顿与找不到书）
    local pgY = gridTop + boxH + 4
    local pgStr = EnsurePager(cur.page, pages, #list)
    BtnFn(w, nvg, "prev", 0, px + padX, pgY, 68, 28, "上一页", cur.page > 1 and "cream" or "disabled")
    Pix.UiText(nvg, px + pw * 0.5, pgY + 7, pgStr, 12, TC.textDk, "center", OPT_CB)
    BtnFn(w, nvg, "next", 0, px + pw - padX - 68, pgY, 68, 28, "下一页", cur.page < pages and "cream" or "disabled")

    -- 6. 选中书本详情条
    local dy = pgY + 34
    InsetFn(nvg, px + padX, dy, innerW, 52)
    local selIt = list[base + cur.sel]
    local det = EnsureDet(selIt)
    Pix.UiText(nvg, px + padX + 10, dy + 8, det.l1, 13, det.l1Col, "left", OPT_LB)
    Pix.UiText(nvg, px + padX + 10, dy + 30, det.l2, 11, det.l2Col, "left", OPT_L)

    -- 7. 底部 3 个≤4字清晰动作按钮
    local by = py + ph - 54
    local bw1 = 84
    local bw2 = 94
    local bw3 = innerW - bw1 - bw2 - 12
    local hasEmpty = State.ShelfEmptyCount(cur.shelf) > 0
    local canFillAll = (#rawInv > 0) and hasEmpty
    local canPutOne = (selIt ~= nil) and hasEmpty
    BtnFn(w, nvg, "back", 0, px + padX, by, bw1, 44, "返回书架", "cream")
    BtnFn(w, nvg, "alt",  0, px + padX + bw1 + 6, by, bw2, 44, "一键补满", canFillAll and "buy" or "disabled")
    BtnFn(w, nvg, "ok",   0, px + padX + bw1 + bw2 + 12, by, bw3, 44, hasEmpty and "上架本书" or "书架已满", canPutOne and "primary" or "disabled")

    AddHitFn(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------------------
-- 交互处理
-- ---------------------------------------------------------------------------
function RestockModal.Click(kind, idx, cur, hooks)
    local i = cur.shelf
    if kind == "genre" then
        cur.genre, cur.page, cur.sel = idx, 1, 1
    elseif kind == "qfilter" then
        cur.qFilter, cur.page, cur.sel = idx, 1, 1
    elseif kind == "sort" then
        local c = cur.sort or "priceDesc"
        local nextIdx = 1
        for k, id in ipairs(SORT_ORDER) do
            if id == c then nextIdx = (k % #SORT_ORDER) + 1; break end
        end
        cur.sort = SORT_ORDER[nextIdx]
        cur.page, cur.sel = 1, 1
    elseif kind == "inv" then
        cur.sel = idx
    elseif kind == "prev" then
        if cur.page > 1 then cur.page, cur.sel = cur.page - 1, 1 end
    elseif kind == "next" then
        local v = RestockModal.RefreshView(cur.genre, cur.qFilter, cur.sort)
        local pages = max(1, (#v.list + PER_PAGE - 1) // PER_PAGE)
        if cur.page < pages then cur.page, cur.sel = cur.page + 1, 1 end
    elseif kind == "alt" then
        local n = State.FillShelf(i, State.ShelfCapacity(), true)
        if n > 0 then
            hooks.stockFx(i, n)
            cur.target = nil
            hooks.toast("已一键补满 " .. n .. " 本")
            hooks.saveNow(false)
        else
            hooks.toast(State.ShelfEmptyCount(i) == 0 and "书架已满" or "没有可上架的书")
        end
    elseif kind == "ok" then
        local v = RestockModal.RefreshView(cur.genre, cur.qFilter, cur.sort)
        local it = v.list[(cur.page - 1) * PER_PAGE + cur.sel]
        if not it then return end
        local slot = State.PlaceOnShelf(i, it.key, cur.target)
        if slot then
            hooks.stockFx(i, 1)
            cur.target = nil
            hooks.toast("已放上第" .. slot .. "位")
            hooks.saveNow(false)
        else
            hooks.toast("书架满了")
        end
    elseif kind == "back" then
        hooks.openShelf(i)
    end
end

return RestockModal
