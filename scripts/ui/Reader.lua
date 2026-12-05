-- ============================================================================
-- Reader.lua  V9 沉浸式翻页阅读器（封面概览 + 5章万字精讲 + 羊皮纸翻页）
--   严格每帧零堆分配：加载书籍时一次性完成 UTF-8 断行与分页缓存，Render 仅查表绘制
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Theme = require("ui/Theme")

local Reader = {}

local TC = Theme.C
local floor, max, min, sin = math.floor, math.max, math.min, math.sin

local PARCHMENT_HI  = { 255, 250, 238 }
local PARCHMENT_BG  = { 249, 238, 214 }
local PARCHMENT_SHD = { 216, 194, 158 }
local PARCHMENT_LN  = { 196, 168, 130 }
local INK_BODY      = { 54, 36, 26 }
local INK_HEAD      = { 126, 48, 32 }
local GOLD_PROG     = { 214, 146, 36 }

local OPT_BOOK_LG = { glow = 0.85, t = 0, signProg = 1 }
local OPT_HEAD    = { bold = true,  alpha = 255 }
local OPT_BODY    = { bold = false, alpha = 255 }
local OPT_META    = { bold = true,  alpha = 255 }
local OPT_SUB     = { bold = false, alpha = 230 }
local OPT_PAGE    = { bold = true,  alpha = 225 }

local TAB_COVER = "封面"
local DEFAULT_TABS = { "作者", "缘起", "精讲", "内核", "回响" }
local NO_CLOSING = {
    ["，"] = true, ["。"] = true, ["！"] = true, ["？"] = true,
    ["："] = true, ["；"] = true, ["、"] = true, ["”"] = true,
    ["’"] = true, ["）"] = true, ["》"] = true, ["】"] = true,
    ["…"] = true, [","]  = true, ["."]  = true, ["!"]  = true,
    ["?"]  = true, [":"]  = true, [";"]  = true, [")"]  = true,
}

local textCache = {}
local active = {
    open = false,
    key = nil,
    titleId = 0,
    view = "cover",   -- "cover" / "page"
    page = 1,
    totalPages = 1,
    flipT = 0,
    flipDir = 1,
    panelTitle = "翻阅典籍",
    titleName = "",
    authorEra = "",
    tierText = "",
    tierColor = TC.amberDk,
    qualText = "",
    qualColor = TC.textDk,
    priceText = "",
    wordBadge = "",
    subtitle = "",
    tabLabels = {},
    chapStart = {},
    pages = {},
    bioLines = {},
    blurbLines = {},
    hasFullText = false,
    returnSpec = nil,
}

local function CountDisplayChars(s)
    if not s or s == "" then return 0 end
    local n = 0
    for _, cp in utf8.codes(s) do
        if cp > 32 then n = n + 1 end
    end
    return n
end

local function FormatThousands(n)
    if n >= 10000 then
        return "全书导读约 " .. string.format("%.1f 万字", n / 10000)
    end
    return "导读约 " .. Pix.NumComma(n) .. " 字"
end

-- UTF-8 安全按显示宽度断行（中文/全角 1.0 单位，ASCII 0.54 单位），避开行首避头标点
local function WrapParagraph(para, maxUnits, outLines)
    local buf = {}
    local units = 0
    local prevChar = nil
    for _, cp in utf8.codes(para) do
        local ch = utf8.char(cp)
        if ch ~= "\r" then
            local w = (cp < 0x80) and 0.54 or 1.0
            if units + w > maxUnits and #buf > 0 then
                if NO_CLOSING[ch] and units + w <= maxUnits + 1.1 then
                    buf[#buf + 1] = ch
                    outLines[#outLines + 1] = table.concat(buf)
                    buf = {}
                    units = 0
                    prevChar = nil
                else
                    outLines[#outLines + 1] = table.concat(buf)
                    buf = { ch }
                    units = w
                    prevChar = ch
                end
            else
                buf[#buf + 1] = ch
                units = units + w
                prevChar = ch
            end
        end
    end
    if #buf > 0 then
        local _ = prevChar
        outLines[#outLines + 1] = table.concat(buf)
    end
end

local function WrapText(text, maxUnits)
    local lines = {}
    if not text or text == "" then return lines end
    local pos = 1
    local len = #text
    while pos <= len do
        local s, e = text:find("\n", pos, true)
        local seg = s and text:sub(pos, s - 1) or text:sub(pos)
        if seg == "" then
            if #lines > 0 and lines[#lines] ~= "" then
                lines[#lines + 1] = ""
            end
        else
            WrapParagraph(seg, maxUnits, lines)
        end
        if not s then break end
        pos = e + 1
    end
    while #lines > 0 and lines[#lines] == "" do
        lines[#lines] = nil
    end
    return lines
end

local function LoadBookModule(title)
    if not title or not title.detailModule then return nil end
    local cached = textCache[title.id]
    if cached ~= nil then return cached or nil end
    local ok, mod = pcall(require, title.detailModule)
    if ok and type(mod) == "table" and type(mod.chapters) == "table" then
        textCache[title.id] = mod
        return mod
    end
    textCache[title.id] = false
    return nil
end

local function ClearArray(t)
    for i = #t, 1, -1 do t[i] = nil end
end

function Reader.Open(key, returnSpec)
    local title, qual, genre = State.BookInfo(key)
    if not title then return false end
    local tier = State.BookTier(title)

    active.open = true
    active.key = key
    active.titleId = title.id
    active.view = "cover"
    active.page = 1
    active.flipT = 0
    active.flipDir = 1
    active.returnSpec = returnSpec

    active.panelTitle = "《" .. title.name .. "》"
    active.titleName = title.name
    active.authorEra = (title.author or "佚名") .. " · " .. (title.era or "典籍")
    active.tierText = tier and (tier.short .. " " .. tier.name) or "经典"
    active.tierColor = tier and tier.color or TC.amberDk
    active.qualText = (genre and genre.name or "典籍") .. " · " .. (qual and qual.full or "平装")
    active.qualColor = qual and Pix.Q[qual.id] or TC.textDk
    active.priceText = "参考售¥" .. State.BookPrice(key) .. " · 借¥" .. State.RentFee(key)

    local mod = LoadBookModule(title)
    active.bioLines = WrapText(title.authorBio or "作者生平整理中。", 17.8)
    active.blurbLines = WrapText(title.blurb or "", 17.8)

    ClearArray(active.tabLabels)
    ClearArray(active.chapStart)
    ClearArray(active.pages)

    local chapters
    local totalChars = 0
    if mod then
        active.hasFullText = true
        active.subtitle = mod.subtitle or ""
        chapters = mod.chapters
        for _, ch in ipairs(chapters) do
            totalChars = totalChars + CountDisplayChars(ch.heading) + CountDisplayChars(ch.body)
        end
        active.wordBadge = FormatThousands(totalChars) .. " · " .. #chapters .. "章"
    else
        active.hasFullText = false
        active.subtitle = "世界公版经典藏书简介"
        local bodyFallback = "【作者简介】\n" .. (title.authorBio or "暂无详述。")
            .. "\n\n【内容概要】\n" .. (title.blurb or "经典传世名篇。")
            .. "\n\n—— 本书万字深度作者生平与章节精讲正在编撰中，当前首批 5 部示范名著（《红楼梦》《父与子》《昆虫记》《史记》《瓦尔登湖》）已率先上线完整阅读。"
        totalChars = CountDisplayChars(bodyFallback)
        active.wordBadge = "简介档 · 首批万字精讲含 5 部示范名著"
        chapters = {
            { tab = "导读", heading = "作者与内容简介", body = bodyFallback },
        }
    end

    local maxUnitsBody = 19.2
    local maxLinesPerPage = 13
    for cIdx, ch in ipairs(chapters) do
        active.tabLabels[cIdx] = ch.tab or DEFAULT_TABS[cIdx] or ("章" .. cIdx)
        active.chapStart[cIdx] = #active.pages + 1
        local wrapped = WrapText(ch.body or "", maxUnitsBody)
        if #wrapped == 0 then wrapped[1] = "" end
        local idx = 1
        while idx <= #wrapped do
            local pageLines = {}
            local take = 0
            while idx <= #wrapped and take < maxLinesPerPage do
                local ln = wrapped[idx]
                if not (take == 0 and ln == "") then
                    take = take + 1
                    pageLines[take] = ln
                end
                idx = idx + 1
            end
            while #pageLines > 0 and pageLines[#pageLines] == "" do
                pageLines[#pageLines] = nil
            end
            active.pages[#active.pages + 1] = {
                chapIdx = cIdx,
                heading = ch.heading or "",
                lines = pageLines,
                pageLabel = "",
            }
        end
    end

    local tot = #active.pages
    if tot < 1 then
        tot = 1
        active.pages[1] = { chapIdx = 1, heading = title.name, lines = { "暂无正文" }, pageLabel = "第 1 / 1 页" }
    end
    active.totalPages = tot
    for p = 1, tot do
        active.pages[p].pageLabel = "第 " .. p .. " / " .. tot .. " 页"
    end
    return true
end

function Reader.PopReturnSpec()
    local spec = active.returnSpec
    active.returnSpec = nil
    active.open = false
    return spec
end

function Reader.Update(dt, tNow)
    OPT_BOOK_LG.t = tNow or 0
    if active.flipT > 0 then
        active.flipT = max(0, active.flipT - dt / 0.18)
    end
end

function Reader.State()
    return active
end

local function GoPage(targetPage, dir)
    local p = max(1, min(active.totalPages, targetPage))
    active.view = "page"
    if p ~= active.page or active.flipT == 0 then
        active.page = p
        active.flipDir = dir or 1
        active.flipT = 1.0
        Audio.Play("page", 0.72)
    end
end

function Reader.Click(kind, i)
    if kind == "tab" then
        if i == 0 then
            active.view = "cover"
            active.flipT = 0.6
            Audio.Play("page", 0.6)
        else
            local target = active.chapStart[i] or 1
            GoPage(target, 1)
        end
    elseif kind == "start" then
        GoPage(1, 1)
    elseif kind == "prev" then
        if active.view == "page" then
            if active.page > 1 then
                GoPage(active.page - 1, -1)
            else
                active.view = "cover"
                active.flipT = 0.7
                Audio.Play("page", 0.6)
            end
        end
    elseif kind == "next" then
        if active.view == "cover" then
            GoPage(1, 1)
        elseif active.page < active.totalPages then
            GoPage(active.page + 1, 1)
        end
    end
end

local function DrawParchment(nvg, x, y, w, h, alpha)
    local a = floor(255 * alpha + 0.5)
    -- 书页叠层厚度（右侧和底部露出 2 层纸边）
    Pix.RectF(nvg, x + 4, y + 4, w, h, PARCHMENT_SHD, floor(220 * alpha))
    Pix.RectF(nvg, x + 2, y + 2, w, h, PARCHMENT_LN, floor(235 * alpha))
    if nvgRoundedRect and nvgLinearGradient and nvgFillPaint then
        local g = nvgLinearGradient(nvg, x, y, x + w, y, Pix.rgba(PARCHMENT_SHD, a), Pix.rgba(PARCHMENT_HI, a))
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, w, h, 8)
        nvgFillPaint(nvg, g)
        nvgFill(nvg)
        -- 左侧书脊暗影带
        local sg = nvgLinearGradient(nvg, x, y, x + 16, y, Pix.rgba(PARCHMENT_SHD, floor(140 * alpha)), Pix.rgba(PARCHMENT_HI, 0))
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, 16, h, 8)
        nvgFillPaint(nvg, sg)
        nvgFill(nvg)
    else
        Pix.RectF(nvg, x, y, w, h, PARCHMENT_BG, a)
    end
    Pix.Frame(nvg, x, y, w, h, PARCHMENT_LN, floor(220 * alpha), 1.5)
    if nvgStroke then
        Pix.Frame(nvg, x + 5, y + 5, w - 10, h - 10, PARCHMENT_LN, floor(95 * alpha), 1)
    end
end

function Reader.Draw(w, nvg, l, alpha, FrameFn, BtnFn, AddHitFn)
    local ph = min(526, max(440, l.h - 16))
    local px, py, pw = FrameFn(w, nvg, l, ph, active.panelTitle, true)

    -- 1. 顶部章节导航条（封面 + N 章）
    local nCh = #active.tabLabels
    local totalTabs = nCh + 1
    local gap = 4
    local ty = py + 28
    local th = 22
    local tw = floor((pw - 24 - (totalTabs - 1) * gap) / totalTabs)
    local curPageObj = active.pages[active.page] or active.pages[1]
    local activeChap = (active.view == "cover") and 0 or (curPageObj and curPageObj.chapIdx or 1)

    Theme.TabMark(nvg, px + 12, ty, tw, th, TAB_COVER, activeChap == 0, alpha)
    AddHitFn(w, "tab", 0, px + 12, ty, tw, th)
    for cIdx = 1, nCh do
        local tx = px + 12 + cIdx * (tw + gap)
        Theme.TabMark(nvg, tx, ty, tw, th, active.tabLabels[cIdx], activeChap == cIdx, alpha)
        AddHitFn(w, "tab", cIdx, tx, ty, tw, th)
    end

    -- 2. 中部拟真羊皮纸书页区
    local pageX = px + 12
    local pageY = py + 56
    local pageW = pw - 28
    local pageH = ph - 122
    DrawParchment(nvg, pageX, pageY, pageW, pageH, alpha)

    if active.view == "cover" then
        -- 封面 + 作者简介 + 内容概要（预留精装底部红丝带摆动空间，避免压字）
        local bx, by, bw, bh = pageX + 14, pageY + 12, 84, 112
        Sprites.Book3D(nvg, active.key, bx, by, bw, bh, OPT_BOOK_LG)

        local rx = bx + bw + 14
        local rw = pageX + pageW - rx - 10
        Pix.UiText(nvg, rx, by + 2, active.titleName, 17, INK_HEAD, "left", OPT_HEAD)
        Pix.UiText(nvg, rx, by + 24, active.authorEra, 12, INK_BODY, "left", OPT_META)
        Pix.UiText(nvg, rx, by + 44, active.tierText, 12, active.tierColor, "left", OPT_META)
        Pix.UiText(nvg, rx, by + 64, active.qualText, 12, active.qualColor, "left", OPT_META)
        Pix.UiText(nvg, rx, by + 84, active.priceText, 11, TC.textSub, "left", OPT_SUB)
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, rx, by + 102, min(rw, 174), 22, 6)
            nvgFillColor(nvg, Pix.rgba(GOLD_PROG, floor(36 * alpha)))
            nvgFill(nvg)
        end
        Pix.UiText(nvg, rx + 6, by + 107, active.wordBadge, 11, INK_HEAD, "left", OPT_META)

        local infoY = by + bh + 32
        Pix.RectF(nvg, pageX + 14, infoY - 6, pageW - 28, 1, PARCHMENT_LN, floor(150 * alpha))
        Pix.UiText(nvg, pageX + 14, infoY, "作者简介", 12, INK_HEAD, "left", OPT_HEAD)
        local ly = infoY + 18
        for k = 1, min(4, #active.bioLines) do
            Pix.UiText(nvg, pageX + 14, ly, active.bioLines[k], 12, INK_BODY, "left", OPT_BODY)
            ly = ly + 17
        end
        ly = ly + 6
        if ly < pageY + pageH - 44 then
            Pix.UiText(nvg, pageX + 14, ly, "内容提要", 12, INK_HEAD, "left", OPT_HEAD)
            ly = ly + 18
            local maxB = floor((pageY + pageH - 12 - ly) / 17)
            for k = 1, min(maxB, #active.blurbLines) do
                Pix.UiText(nvg, pageX + 14, ly, active.blurbLines[k], 12, INK_BODY, "left", OPT_BODY)
                ly = ly + 17
            end
        end

        local byBtn = py + ph - 58
        local bw1 = floor((pw - 24 - 8) * 0.36)
        local bw2 = pw - 24 - 8 - bw1
        BtnFn(w, nvg, "close", 0, px + 12, byBtn, bw1, 44, "返回", "cream")
        BtnFn(w, nvg, "start", 0, px + 20 + bw1, byBtn, bw2, 44, "翻开阅读", "primary")
    else
        -- 正文翻页阅读区
        local shiftX = 0
        local textAlpha = alpha
        if active.flipT > 0 then
            local k = active.flipT
            shiftX = active.flipDir * k * 18
            textAlpha = alpha * (1 - 0.55 * k)
        end
        local ta = floor(255 * textAlpha + 0.5)
        OPT_HEAD.alpha = ta
        OPT_BODY.alpha = ta

        if curPageObj then
            local tx = pageX + 16 + shiftX
            Pix.UiText(nvg, tx, pageY + 12, curPageObj.heading, 13, INK_HEAD, "left", OPT_HEAD)
            Pix.RectF(nvg, pageX + 14, pageY + 33, pageW - 28, 1, PARCHMENT_LN, floor(170 * alpha))

            local bodyY = pageY + 42
            local lineStep = max(19, floor((pageH - 76) / 13))
            local lines = curPageObj.lines
            for k = 1, #lines do
                if lines[k] ~= "" then
                    Pix.UiText(nvg, tx, bodyY, lines[k], 13, INK_BODY, "left", OPT_BODY)
                end
                bodyY = bodyY + lineStep
            end
        end

        OPT_HEAD.alpha = 255
        OPT_BODY.alpha = 255

        -- 底部阅读进度条与页码
        local barX = pageX + 16
        local barW = pageW - 32
        local barY = pageY + pageH - 28
        Pix.RectF(nvg, barX, barY, barW, 4, PARCHMENT_SHD, floor(180 * alpha))
        local frac = active.page / max(1, active.totalPages)
        Pix.RectF(nvg, barX, barY, max(6, floor(barW * frac)), 4, GOLD_PROG, floor(230 * alpha))
        Pix.UiText(nvg, pageX + pageW * 0.5, pageY + pageH - 20, curPageObj and curPageObj.pageLabel or "", 11, TC.textSub, "center", OPT_PAGE)

        -- 书页左右半区点击即可快速翻页
        AddHitFn(w, "prev", 0, pageX, pageY, floor(pageW * 0.42), pageH)
        AddHitFn(w, "next", 0, pageX + floor(pageW * 0.42), pageY, floor(pageW * 0.58), pageH)

        -- 底部翻页按钮栏
        local byBtn = py + ph - 58
        local bW = floor((pw - 24 - 16) / 3)
        BtnFn(w, nvg, "prev", 0, px + 12, byBtn, bW, 44, active.page > 1 and "上一页" or "回封面", "cream")
        BtnFn(w, nvg, "close", 0, px + 16 + bW, byBtn, bW, 44, "关闭", "cream")
        local canNext = active.page < active.totalPages
        BtnFn(w, nvg, "next", 0, px + 20 + bW * 2, byBtn, pw - 32 - bW * 2, 44, canNext and "下一页" or "已读完", canNext and "primary" or "disabled")
    end

    AddHitFn(w, "panel", 0, px, py, pw, ph)
end

return Reader
