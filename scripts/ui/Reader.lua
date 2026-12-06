-- ============================================================================
-- Reader.lua  V10 沉浸式纸页翻书阅读器（封面概览 + 5章万字精讲 + 真实折页翻纸动效）
--   1. 修复章节标题过长溢出：预换行 headingLines + 段落首行缩进 + NO_OPENING/NO_CLOSING
--   2. 真实纸张翻页动效（0.34s 三次缓动折页弯曲 + 阴影投影 + 底页揭露）与纸张翻页音效
--   3. 严格每帧零堆分配：Render 期间仅查表与基础绘图，不建表不拼串
-- ============================================================================

local State = require("game/State")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Sprites = require("render/Sprites")
local Theme = require("ui/Theme")

local Reader = {}

local TC = Theme.C
local floor, max, min, sin, pi = math.floor, math.max, math.min, math.sin, math.pi

local PARCHMENT_HI  = { 255, 250, 238 }
local PARCHMENT_BG  = { 249, 238, 214 }
local PARCHMENT_SHD = { 216, 194, 158 }
local PARCHMENT_BACK = { 236, 222, 194 }
local PARCHMENT_LN  = { 196, 168, 130 }
local INK_BODY      = { 54, 36, 26 }
local INK_HEAD      = { 126, 48, 32 }
local GOLD_PROG     = { 214, 146, 36 }
local CURL_SHADOW   = { 46, 28, 16 }

local FLIP_DUR      = 0.34
local OPT_BOOK_LG   = { glow = 0.85, t = 0, signProg = 1 }
local OPT_HEAD      = { bold = true,  alpha = 255 }
local OPT_BODY      = { bold = false, alpha = 255 }
local OPT_META      = { bold = true,  alpha = 255 }
local OPT_SUB       = { bold = false, alpha = 230 }
local OPT_PAGE      = { bold = true,  alpha = 225 }

local TAB_COVER = "封面"
local DEFAULT_TABS = { "作者", "缘起", "精讲", "内核", "回响" }
local NO_CLOSING = {
    ["，"] = true, ["。"] = true, ["！"] = true, ["？"] = true,
    ["："] = true, ["；"] = true, ["、"] = true, ["”"] = true,
    ["’"] = true, ["）"] = true, ["》"] = true, ["】"] = true,
    ["…"] = true, ["—"] = true, ["·"] = true, [","]  = true, ["."]  = true,
    ["!"]  = true, ["?"]  = true, [":"]  = true, [";"]  = true,
    [")"]  = true,
}
local NO_OPENING = {
    ["“"] = true, ["‘"] = true, ["（"] = true, ["《"] = true,
    ["【"] = true, ["「"] = true, ["『"] = true, ["("]  = true,
}

local textCache = {}
local active = {
    open = false,
    key = nil,
    titleId = 0,
    view = "cover",   -- "cover" / "page"
    page = 1,
    prevView = "cover",
    prevPage = 1,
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

-- UTF-8 安全按显示宽度断行（中文/全角 1.0 单位，ASCII 0.54 单位），避开行首避头与行末避尾标点
local function WrapParagraph(para, maxUnits, outLines, allowIndent)
    if allowIndent then
        local firstCP = utf8.codepoint(para)
        -- 非【标题】、非——注记、非已有全角空格时加两个中文空格缩进
        if firstCP ~= 0x3010 and firstCP ~= 0x2014 and firstCP ~= 0x3000 then
            para = "　　" .. para
        end
    end
    local buf = {}
    local units = 0
    for _, cp in utf8.codes(para) do
        local ch = utf8.char(cp)
        if ch ~= "\r" then
            local w = (cp < 0x80) and 0.54 or 1.0
            if units + w > maxUnits and #buf > 0 then
                if NO_CLOSING[ch] and units + w <= maxUnits + 1.0 then
                    buf[#buf + 1] = ch
                    outLines[#outLines + 1] = table.concat(buf)
                    buf = {}
                    units = 0
                else
                    local lastCh = buf[#buf]
                    if lastCh and NO_OPENING[lastCh] and #buf > 1 then
                        buf[#buf] = nil
                        outLines[#outLines + 1] = table.concat(buf)
                        buf = { lastCh, ch }
                        units = 1.0 + w
                    else
                        outLines[#outLines + 1] = table.concat(buf)
                        buf = { ch }
                        units = w
                    end
                end
            else
                buf[#buf + 1] = ch
                units = units + w
            end
        end
    end
    if #buf > 0 then
        outLines[#outLines + 1] = table.concat(buf)
    end
end

local function WrapText(text, maxUnits, allowIndent)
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
            WrapParagraph(seg, maxUnits, lines, allowIndent)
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
    active.prevView = "cover"
    active.prevPage = 1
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
    active.bioLines = WrapText(title.authorBio or "作者生平整理中。", 17.5, false)
    active.blurbLines = WrapText(title.blurb or "", 17.5, false)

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
            .. "\n\n—— 全本精讲加载中。"
        totalChars = CountDisplayChars(bodyFallback)
        active.wordBadge = "简介档"
        chapters = {
            { tab = "导读", heading = "作者与内容简介", body = bodyFallback },
        }
    end

    -- 标题（12.5px 粗体）按 19.5 字符单位严格预换行；正文（13px）按 18.2 字符单位 + 缩进断行
    local maxUnitsHead = 19.5
    local maxUnitsBody = 18.2
    for cIdx, ch in ipairs(chapters) do
        active.tabLabels[cIdx] = ch.tab or DEFAULT_TABS[cIdx] or ("章" .. cIdx)
        active.chapStart[cIdx] = #active.pages + 1
        local headLines = WrapText(ch.heading or "", maxUnitsHead, false)
        if #headLines == 0 then headLines[1] = title.name end
        while #headLines > 2 do
            headLines[#headLines] = nil
        end
        local maxLinesPerPage = (#headLines >= 2) and 11 or 12

        local wrapped = WrapText(ch.body or "", maxUnitsBody, true)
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
                headingLines = headLines,
                lines = pageLines,
                pageLabel = "",
            }
        end
    end

    local tot = #active.pages
    if tot < 1 then
        tot = 1
        active.pages[1] = { chapIdx = 1, headingLines = { title.name }, lines = { "暂无正文" }, pageLabel = "第 1 / 1 页" }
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
        active.flipT = max(0, active.flipT - dt / FLIP_DUR)
    end
end

function Reader.State()
    return active
end

local function TriggerTurn(newView, newPage, dir)
    active.prevView = active.view
    active.prevPage = active.page
    active.view = newView
    active.page = newPage
    active.flipDir = dir or 1
    active.flipT = 1.0
    Audio.Play("page_turn", 0.90, 0.06)
end

local function GoPage(targetPage, dir)
    local p = max(1, min(active.totalPages, targetPage))
    if active.view ~= "page" or p ~= active.page then
        TriggerTurn("page", p, dir or 1)
    end
end

function Reader.Click(kind, i)
    if kind == "tab" then
        if i == 0 then
            if active.view ~= "cover" then
                TriggerTurn("cover", 1, -1)
            end
        else
            local target = active.chapStart[i] or 1
            local dir = (active.view == "cover" or target >= active.page) and 1 or -1
            GoPage(target, dir)
        end
    elseif kind == "start" then
        GoPage(1, 1)
    elseif kind == "prev" then
        if active.view == "page" then
            if active.page > 1 then
                GoPage(active.page - 1, -1)
            else
                TriggerTurn("cover", 1, -1)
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

local function DrawPageLayer(nvg, viewMode, pageIdx, pageX, pageY, pageW, pageH, alpha)
    DrawParchment(nvg, pageX, pageY, pageW, pageH, alpha)
    if nvgSave and nvgScissor then
        nvgSave(nvg)
        nvgScissor(nvg, pageX + 4, pageY + 4, pageW - 8, pageH - 8)
    end

    if viewMode == "cover" then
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

        local infoY = by + bh + 28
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
    else
        local pg = active.pages[pageIdx] or active.pages[1]
        if pg then
            local tx = pageX + 16
            local hy = pageY + 12
            local hLines = pg.headingLines
            for k = 1, #hLines do
                Pix.UiText(nvg, tx, hy, hLines[k], 12.5, INK_HEAD, "left", OPT_HEAD)
                hy = hy + 17
            end
            local ruleY = hy + 2
            Pix.RectF(nvg, pageX + 14, ruleY, pageW - 28, 1, PARCHMENT_LN, floor(170 * alpha))

            local bodyY = ruleY + 9
            local maxAvail = (pageY + pageH - 36) - bodyY
            local slotCount = max(1, #pg.lines)
            local lineStep = min(23, max(18.5, floor(maxAvail / max(11, slotCount))))
            for k = 1, #pg.lines do
                if pg.lines[k] ~= "" then
                    Pix.UiText(nvg, tx, bodyY, pg.lines[k], 13, INK_BODY, "left", OPT_BODY)
                end
                bodyY = bodyY + lineStep
            end
        end

        -- 底部阅读进度条与页码
        local barX = pageX + 16
        local barW = pageW - 32
        local barY = pageY + pageH - 28
        Pix.RectF(nvg, barX, barY, barW, 4, PARCHMENT_SHD, floor(180 * alpha))
        local frac = pageIdx / max(1, active.totalPages)
        Pix.RectF(nvg, barX, barY, max(6, floor(barW * frac)), 4, GOLD_PROG, floor(230 * alpha))
        Pix.UiText(nvg, pageX + pageW * 0.5, pageY + pageH - 20, pg and pg.pageLabel or "", 11, TC.textSub, "center", OPT_PAGE)
    end

    if nvgRestore and nvgResetScissor then
        nvgResetScissor(nvg)
        nvgRestore(nvg)
    end
end

local function DrawTurnedSheet(nvg, pageX, pageY, pageW, pageH, foldX, dir, arch, alpha)
    local curlW = max(10, pageW * 0.35 * arch)
    local lift = 8 * arch
    local skew = 6 * arch
    local aBack = floor(255 * alpha + 0.5)
    local aShd = floor((128 * arch + 38) * alpha + 0.5)

    if dir == 1 then
        curlW = min(max(8, foldX - pageX), curlW)
        local backL = foldX - curlW

        -- 右侧底层页面上的移动书页投影
        local castW = min(pageX + pageW - foldX, max(12, 30 * arch))
        if castW > 1 then
            if nvgLinearGradient and nvgFillPaint then
                local sg = nvgLinearGradient(nvg, foldX, pageY, foldX + castW, pageY,
                    Pix.rgba(CURL_SHADOW, aShd), Pix.rgba(CURL_SHADOW, 0))
                nvgBeginPath(nvg)
                nvgRect(nvg, foldX, pageY, castW, pageH)
                nvgFillPaint(nvg, sg)
                nvgFill(nvg)
            else
                Pix.RectF(nvg, foldX, pageY, castW, pageH, CURL_SHADOW, floor(aShd * 0.5))
            end
        end

        -- 翻起的纸页背面（完全不透明纸背 + 斜角提拉 + 暖色脊线高光）
        if nvgMoveTo and nvgQuadTo then
            if nvgLinearGradient and nvgFillPaint then
                local pg = nvgLinearGradient(nvg, backL, pageY, foldX, pageY,
                    Pix.rgba(PARCHMENT_BACK, aBack), Pix.rgba(PARCHMENT_HI, aBack))
                nvgBeginPath(nvg)
                nvgMoveTo(nvg, foldX, pageY)
                nvgQuadTo(nvg, backL + curlW * 0.45, pageY - lift, backL + skew, pageY + lift * 0.35)
                nvgLineTo(nvg, backL, pageY + pageH - lift * 0.45)
                nvgQuadTo(nvg, backL + curlW * 0.45, pageY + pageH + lift * 0.65, foldX, pageY + pageH)
                nvgClosePath(nvg)
                nvgFillPaint(nvg, pg)
                nvgFill(nvg)
            else
                Pix.RectF(nvg, backL, pageY, curlW, pageH, PARCHMENT_BACK, aBack)
            end
            if nvgStroke then
                nvgStrokeWidth(nvg, 1.4)
                nvgStrokeColor(nvg, Pix.rgba(PARCHMENT_LN, floor(230 * alpha)))
                nvgStroke(nvg)
            end
        else
            Pix.RectF(nvg, backL, pageY, curlW, pageH, PARCHMENT_BACK, aBack)
        end

        -- 折痕左侧微弱阴影与折叠高光线
        if curlW >= 14 and nvgLinearGradient and nvgFillPaint then
            local cs = nvgLinearGradient(nvg, backL - 8, pageY, backL, pageY,
                Pix.rgba(CURL_SHADOW, 0), Pix.rgba(CURL_SHADOW, floor(45 * alpha * arch)))
            nvgBeginPath(nvg)
            nvgRect(nvg, max(pageX, backL - 8), pageY, 8, pageH)
            nvgFillPaint(nvg, cs)
            nvgFill(nvg)
        end
        Pix.RectF(nvg, foldX - 2, pageY + 2, 2, pageH - 4, PARCHMENT_HI, floor(220 * alpha))
        if curlW >= 22 then
            local rowY = pageY + 28
            while rowY < pageY + pageH - 28 do
                Pix.RectF(nvg, backL + skew + 6, rowY, curlW - skew - 14, 2, PARCHMENT_LN, floor(42 * alpha))
                rowY = rowY + 18
            end
        end
    else
        curlW = min(max(8, pageX + pageW - foldX), curlW)
        local backR = foldX + curlW

        local castW = min(max(0, foldX - pageX), max(12, 30 * arch))
        if castW > 1 then
            if nvgLinearGradient and nvgFillPaint then
                local sg = nvgLinearGradient(nvg, foldX - castW, pageY, foldX, pageY,
                    Pix.rgba(CURL_SHADOW, 0), Pix.rgba(CURL_SHADOW, aShd))
                nvgBeginPath(nvg)
                nvgRect(nvg, foldX - castW, pageY, castW, pageH)
                nvgFillPaint(nvg, sg)
                nvgFill(nvg)
            else
                Pix.RectF(nvg, foldX - castW, pageY, castW, pageH, CURL_SHADOW, floor(aShd * 0.5))
            end
        end

        if nvgMoveTo and nvgQuadTo then
            if nvgLinearGradient and nvgFillPaint then
                local pg = nvgLinearGradient(nvg, foldX, pageY, backR, pageY,
                    Pix.rgba(PARCHMENT_HI, aBack), Pix.rgba(PARCHMENT_BACK, aBack))
                nvgBeginPath(nvg)
                nvgMoveTo(nvg, foldX, pageY)
                nvgQuadTo(nvg, foldX + curlW * 0.55, pageY - lift, backR - skew, pageY + lift * 0.35)
                nvgLineTo(nvg, backR, pageY + pageH - lift * 0.45)
                nvgQuadTo(nvg, foldX + curlW * 0.55, pageY + pageH + lift * 0.65, foldX, pageY + pageH)
                nvgClosePath(nvg)
                nvgFillPaint(nvg, pg)
                nvgFill(nvg)
            else
                Pix.RectF(nvg, foldX, pageY, curlW, pageH, PARCHMENT_BACK, aBack)
            end
            if nvgStroke then
                nvgStrokeWidth(nvg, 1.4)
                nvgStrokeColor(nvg, Pix.rgba(PARCHMENT_LN, floor(230 * alpha)))
                nvgStroke(nvg)
            end
        else
            Pix.RectF(nvg, foldX, pageY, curlW, pageH, PARCHMENT_BACK, aBack)
        end

        if curlW >= 14 and nvgLinearGradient and nvgFillPaint then
            local cs = nvgLinearGradient(nvg, backR, pageY, backR + 8, pageY,
                Pix.rgba(CURL_SHADOW, floor(45 * alpha * arch)), Pix.rgba(CURL_SHADOW, 0))
            nvgBeginPath(nvg)
            nvgRect(nvg, backR, pageY, min(8, pageX + pageW - backR), pageH)
            nvgFillPaint(nvg, cs)
            nvgFill(nvg)
        end
        Pix.RectF(nvg, foldX, pageY + 2, 2, pageH - 4, PARCHMENT_HI, floor(220 * alpha))
        if curlW >= 22 then
            local rowY = pageY + 28
            while rowY < pageY + pageH - 28 do
                Pix.RectF(nvg, foldX + 6, rowY, curlW - skew - 14, 2, PARCHMENT_LN, floor(42 * alpha))
                rowY = rowY + 18
            end
        end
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

    -- 2. 中部拟真羊皮纸书页区（支持真实纸页翻折动效）
    local pageX = px + 12
    local pageY = py + 56
    local pageW = pw - 28
    local pageH = ph - 122

    if active.flipT > 0.001 and nvgSave and nvgScissor then
        local p = 1 - active.flipT
        local e = (p < 0.5) and (4 * p * p * p) or (1 - ((-2 * p + 2) ^ 3) * 0.5)
        local arch = sin(e * pi)
        local dir = (active.flipDir >= 0) and 1 or -1

        if dir == 1 then
            local foldX = pageX + pageW * (1 - e)
            -- 右侧露出即将翻到的目标新页
            nvgSave(nvg)
            nvgScissor(nvg, foldX, pageY - 4, pageX + pageW - foldX + 8, pageH + 10)
            DrawPageLayer(nvg, active.view, active.page, pageX, pageY, pageW, pageH, alpha)
            nvgResetScissor(nvg)
            nvgRestore(nvg)

            -- 左侧仍保留尚未翻过去的旧页
            nvgSave(nvg)
            nvgScissor(nvg, pageX - 2, pageY - 4, foldX - pageX + 2, pageH + 10)
            DrawPageLayer(nvg, active.prevView, active.prevPage, pageX, pageY, pageW, pageH, alpha)
            nvgResetScissor(nvg)
            nvgRestore(nvg)

            DrawTurnedSheet(nvg, pageX, pageY, pageW, pageH, foldX, 1, arch, alpha)
        else
            local foldX = pageX + pageW * e
            -- 左侧露出即将翻回的上一页
            nvgSave(nvg)
            nvgScissor(nvg, pageX - 2, pageY - 4, foldX - pageX + 2, pageH + 10)
            DrawPageLayer(nvg, active.view, active.page, pageX, pageY, pageW, pageH, alpha)
            nvgResetScissor(nvg)
            nvgRestore(nvg)

            -- 右侧仍是旧页
            nvgSave(nvg)
            nvgScissor(nvg, foldX, pageY - 4, pageX + pageW - foldX + 8, pageH + 10)
            DrawPageLayer(nvg, active.prevView, active.prevPage, pageX, pageY, pageW, pageH, alpha)
            nvgResetScissor(nvg)
            nvgRestore(nvg)

            DrawTurnedSheet(nvg, pageX, pageY, pageW, pageH, foldX, -1, arch, alpha)
        end
    else
        DrawPageLayer(nvg, active.view, active.page, pageX, pageY, pageW, pageH, alpha)
    end

    if active.view == "cover" then
        local byBtn = py + ph - 58
        local bw1 = floor((pw - 24 - 8) * 0.36)
        local bw2 = pw - 24 - 8 - bw1
        BtnFn(w, nvg, "close", 0, px + 12, byBtn, bw1, 44, "返回", "cream")
        BtnFn(w, nvg, "start", 0, px + 20 + bw1, byBtn, bw2, 44, "翻开阅读", "primary")
    else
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
