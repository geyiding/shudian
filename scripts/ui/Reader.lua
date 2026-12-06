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
local FULL_DESK_BG  = { 44, 30, 22 }
local FULL_BAR_BG   = { 62, 42, 30 }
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
local OPT_FULL_TIT  = { bold = true,  shadow = true, alpha = 255 }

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
    fullscreen = false,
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
    chaptersRef = nil,
    tabLabels = {},
    chapStart = {},
    pages = {},
    bioLines = {},
    blurbLines = {},
    hasFullText = false,
    returnSpec = nil,
    layoutW = 0,
    layoutH = 0,
    layoutFull = false,
    bodySize = 13.5,
    headSize = 13,
    lineStep = 21.5,
    headStep = 18,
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

local function Repaginate(pageW, pageH, isFull)
    local chapters = active.chaptersRef
    if not chapters then return end

    local bodySize = isFull and 15.5 or 13.5
    local headSize = isFull and 15.0 or 13.0
    local padX = isFull and 24 or 20
    local lineStep = isFull and 25.0 or 21.5
    local headStep = isFull and 20.0 or 18.0

    active.layoutW = pageW
    active.layoutH = pageH
    active.layoutFull = isFull
    active.bodySize = bodySize
    active.headSize = headSize
    active.lineStep = lineStep
    active.headStep = headStep

    local oldPage = active.page
    local oldTotal = active.totalPages
    local ratio = (oldTotal > 1) and ((oldPage - 1) / (oldTotal - 1)) or 0

    ClearArray(active.tabLabels)
    ClearArray(active.chapStart)
    ClearArray(active.pages)

    local maxUnitsBio = isFull and 20.5 or 17.5
    active.bioLines = WrapText(active.rawBio or "作者生平整理中。", maxUnitsBio, false)
    active.blurbLines = WrapText(active.rawBlurb or "", maxUnitsBio, false)

    local maxUnitsHead = min(isFull and 24 or 19.5, max(12, floor(((pageW - padX * 2) / (headSize * 0.96)) * 10) / 10))
    local maxUnitsBody = max(14, floor(((pageW - padX * 2) / (bodySize * 0.94)) * 10) / 10)
    local titleName = active.titleName ~= "" and active.titleName or "典籍"

    for cIdx, ch in ipairs(chapters) do
        active.tabLabels[cIdx] = ch.tab or DEFAULT_TABS[cIdx] or ("章" .. cIdx)
        active.chapStart[cIdx] = #active.pages + 1
        local headLines = WrapText(ch.heading or "", maxUnitsHead, false)
        if #headLines == 0 then headLines[1] = titleName end
        while #headLines > 2 do
            headLines[#headLines] = nil
        end
        local availH = pageH - (14 + #headLines * headStep + 14 + 42)
        local maxLinesPerPage = max(7, floor(availH / lineStep))

        local wrapped = WrapText(ch.body or "", maxUnitsBody, true)
        if #wrapped == 0 then wrapped[1] = "" end
        local idx = 1
        while idx <= #wrapped do
            local pageLines = {}
            local take = 0
            local maxLineW = 0
            while idx <= #wrapped and take < maxLinesPerPage do
                local ln = wrapped[idx]
                if not (take == 0 and ln == "") then
                    take = take + 1
                    pageLines[take] = ln
                    if ln ~= "" then
                        local lw = Pix.TextWidth(ln, bodySize, true, false) * 0.94
                        if lw > maxLineW then maxLineW = lw end
                    end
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
                blockW = min(pageW - 24, maxLineW),
                pageLabel = "",
            }
        end
    end

    local tot = #active.pages
    if tot < 1 then
        tot = 1
        active.pages[1] = {
            chapIdx = 1,
            headingLines = { titleName },
            lines = { "暂无正文" },
            blockW = Pix.TextWidth("暂无正文", bodySize, true, false),
            pageLabel = "第 1 / 1 页",
        }
    end
    active.totalPages = tot
    for p = 1, tot do
        active.pages[p].pageLabel = "第 " .. p .. " / " .. tot .. " 页"
    end
    if active.view == "page" then
        active.page = max(1, min(tot, floor(ratio * max(1, tot - 1) + 1.5)))
        active.prevPage = min(tot, active.prevPage)
    end
end

function Reader.Open(key, returnSpec)
    local title, qual, genre = State.BookInfo(key)
    if not title then return false end
    local tier = State.BookTier(title)

    active.open = true
    active.fullscreen = false
    active.key = key
    active.titleId = title.id
    active.view = "cover"
    active.page = 1
    active.prevView = "cover"
    active.prevPage = 1
    active.totalPages = 1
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
    active.rawBio = title.authorBio or "作者生平整理中。"
    active.rawBlurb = title.blurb or ""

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
        active.wordBadge = "简介档"
        chapters = {
            { tab = "导读", heading = "作者与内容简介", body = bodyFallback },
        }
    end

    active.chaptersRef = chapters
    Repaginate(308, 404, false)
    return true
end

function Reader.PopReturnSpec()
    local spec = active.returnSpec
    active.returnSpec = nil
    active.open = false
    active.fullscreen = false
    return spec
end

function Reader.IsFullscreen()
    return active.open and active.fullscreen == true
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
    elseif kind == "fullscreen" then
        active.fullscreen = not active.fullscreen
        active.flipT = 0
        Audio.Play("click", 0.65)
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

local function DrawPageLayer(nvg, viewMode, pageIdx, pageX, pageY, pageW, pageH, alpha, clipX, clipY, clipW, clipH)
    if clipX and nvgSave and nvgScissor then
        local px0 = max(pageX - 2, clipX)
        local py0 = max(pageY - 4, clipY)
        local px1 = min(pageX + pageW + 8, clipX + clipW)
        local py1 = min(pageY + pageH + 10, clipY + clipH)
        if px1 <= px0 or py1 <= py0 then return end
        nvgSave(nvg)
        nvgScissor(nvg, px0, py0, px1 - px0, py1 - py0)
        DrawParchment(nvg, pageX, pageY, pageW, pageH, alpha)
        nvgResetScissor(nvg)
        nvgRestore(nvg)
    else
        DrawParchment(nvg, pageX, pageY, pageW, pageH, alpha)
    end

    local ix0, iy0 = pageX + 4, pageY + 4
    local ix1, iy1 = pageX + pageW - 4, pageY + pageH - 4
    if clipX then
        ix0 = max(ix0, clipX)
        iy0 = max(iy0, clipY)
        ix1 = min(ix1, clipX + clipW)
        iy1 = min(iy1, clipY + clipH)
    end
    if ix1 <= ix0 or iy1 <= iy0 then return end

    local clipped = false
    if nvgSave and nvgScissor then
        nvgSave(nvg)
        nvgScissor(nvg, ix0, iy0, ix1 - ix0, iy1 - iy0)
        clipped = true
    end

    local isFull = active.layoutFull
    if viewMode == "cover" then
        local pad = isFull and 20 or 14
        local bx, by, bw, bh = pageX + pad, pageY + pad, isFull and 96 or 84, isFull and 128 or 112
        Sprites.Book3D(nvg, active.key, bx, by, bw, bh, OPT_BOOK_LG)

        local rx = bx + bw + 14
        local rw = pageX + pageW - rx - 10
        Pix.UiText(nvg, rx, by + 2, active.titleName, isFull and 19 or 17, INK_HEAD, "left", OPT_HEAD)
        Pix.UiText(nvg, rx, by + 26, active.authorEra, isFull and 13 or 12, INK_BODY, "left", OPT_META)
        Pix.UiText(nvg, rx, by + 46, active.tierText, isFull and 13 or 12, active.tierColor, "left", OPT_META)
        Pix.UiText(nvg, rx, by + 66, active.qualText, isFull and 13 or 12, active.qualColor, "left", OPT_META)
        Pix.UiText(nvg, rx, by + 86, active.priceText, isFull and 12 or 11, TC.textSub, "left", OPT_SUB)
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, rx, by + 104, min(rw, 186), 22, 6)
            nvgFillColor(nvg, Pix.rgba(GOLD_PROG, floor(36 * alpha)))
            nvgFill(nvg)
        end
        Pix.UiText(nvg, rx + 6, by + 109, active.wordBadge, isFull and 12 or 11, INK_HEAD, "left", OPT_META)

        local infoY = by + bh + 28
        local fsz = isFull and 13.5 or 12
        local step = isFull and 20 or 17
        Pix.RectF(nvg, pageX + pad, infoY - 6, pageW - pad * 2, 1, PARCHMENT_LN, floor(150 * alpha))
        Pix.UiText(nvg, pageX + pad, infoY, "作者简介", fsz, INK_HEAD, "left", OPT_HEAD)
        local ly = infoY + step + 2
        for k = 1, min(isFull and 5 or 4, #active.bioLines) do
            Pix.UiText(nvg, pageX + pad, ly, active.bioLines[k], fsz, INK_BODY, "left", OPT_BODY)
            ly = ly + step
        end
        ly = ly + 8
        if ly < pageY + pageH - 44 then
            Pix.UiText(nvg, pageX + pad, ly, "内容提要", fsz, INK_HEAD, "left", OPT_HEAD)
            ly = ly + step + 2
            local maxB = floor((pageY + pageH - 14 - ly) / step)
            for k = 1, min(maxB, #active.blurbLines) do
                Pix.UiText(nvg, pageX + pad, ly, active.blurbLines[k], fsz, INK_BODY, "left", OPT_BODY)
                ly = ly + step
            end
        end
    else
        local pg = active.pages[pageIdx] or active.pages[1]
        if pg then
            local hy = pageY + (isFull and 16 or 12)
            local hLines = pg.headingLines
            local hSize = active.headSize or 13
            local hStep = active.headStep or 18
            local centerX = pageX + pageW * 0.5
            for k = 1, #hLines do
                Pix.UiText(nvg, centerX, hy, hLines[k], hSize, INK_HEAD, "center", OPT_HEAD)
                hy = hy + hStep
            end
            local ruleY = hy + 4
            Pix.RectF(nvg, pageX + 16, ruleY, pageW - 32, 1, PARCHMENT_LN, floor(170 * alpha))

            local lineCount = #pg.lines
            local bSize = active.bodySize or 13.5
            local lineStep = active.lineStep or 21.5
            local maxAvail = (pageY + pageH - 36) - (ruleY + 8)
            local contentH = max(0, (lineCount > 0) and ((lineCount - 1) * lineStep + bSize) or 0)
            local bodyY = ruleY + 8 + max(2, floor((maxAvail - contentH) * 0.42))
            local tx = pageX + max(14, floor((pageW - (pg.blockW or (pageW - 32))) * 0.5))
            for k = 1, lineCount do
                if pg.lines[k] ~= "" then
                    Pix.UiText(nvg, tx, bodyY, pg.lines[k], bSize, INK_BODY, "left", OPT_BODY)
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

    if clipped then
        if nvgResetScissor then nvgResetScissor(nvg) end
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
    local isFull = active.fullscreen == true
    local px, py, pw, ph, ty, pageX, pageY, pageW, pageH, byBtn

    if isFull then
        Pix.RectF(nvg, l.x, l.y, l.w, l.h, FULL_DESK_BG, 255)
        local topY = l.y + 40
        px, py, pw, ph = l.x, topY, l.w, l.h - 40
        Pix.RectF(nvg, l.x, topY, l.w, 30, FULL_BAR_BG, 240)
        Pix.UiText(nvg, l.x + l.w * 0.5, topY + 6, active.panelTitle, 16, Pix.C.goldHi or PARCHMENT_HI, "center", OPT_FULL_TIT)
        local cxClose, cyClose = l.x + l.w - 22, topY + 15
        Theme.CloseBtn(nvg, cxClose, cyClose, 14, false, 1)
        AddHitFn(w, "close", 0, cxClose - 20, cyClose - 20, 40, 40)

        ty = topY + 34
        pageX = l.x + 10
        pageY = topY + 62
        pageW = l.w - 20
        byBtn = l.y + l.h - 54
        pageH = max(240, (byBtn - 8) - pageY)
    else
        ph = min(526, max(440, l.h - 16))
        px, py, pw = FrameFn(w, nvg, l, ph, active.panelTitle, true)
        ty = py + 28
        pageX = px + 12
        pageY = py + 56
        pageW = pw - 28
        pageH = ph - 122
        byBtn = py + ph - 58
    end

    if active.layoutW ~= pageW or active.layoutH ~= pageH or active.layoutFull ~= isFull then
        Repaginate(pageW, pageH, isFull)
    end

    -- 1. 顶部章节导航条（封面 + N 章）
    local nCh = #active.tabLabels
    local totalTabs = nCh + 1
    local gap = 4
    local padNav = isFull and 10 or 12
    local th = 22
    local tw = floor((pw - padNav * 2 - (totalTabs - 1) * gap) / totalTabs)
    local curPageObj = active.pages[active.page] or active.pages[1]
    local activeChap = (active.view == "cover") and 0 or (curPageObj and curPageObj.chapIdx or 1)

    Theme.TabMark(nvg, px + padNav, ty, tw, th, TAB_COVER, activeChap == 0, alpha)
    AddHitFn(w, "tab", 0, px + padNav, ty, tw, th)
    for cIdx = 1, nCh do
        local tx = px + padNav + cIdx * (tw + gap)
        Theme.TabMark(nvg, tx, ty, tw, th, active.tabLabels[cIdx], activeChap == cIdx, alpha)
        AddHitFn(w, "tab", cIdx, tx, ty, tw, th)
    end

    -- 2. 中部拟真羊皮纸书页区（严格分半裁切，避免旧页残影重叠）
    if active.flipT > 0.001 then
        local p = 1 - active.flipT
        local e = (p < 0.5) and (4 * p * p * p) or (1 - ((-2 * p + 2) ^ 3) * 0.5)
        local arch = sin(e * pi)
        local dir = (active.flipDir >= 0) and 1 or -1

        if dir == 1 then
            local foldX = pageX + pageW * (1 - e)
            -- 右侧露出即将翻到的目标新页
            DrawPageLayer(nvg, active.view, active.page, pageX, pageY, pageW, pageH, alpha,
                foldX, pageY - 4, pageX + pageW + 8 - foldX, pageH + 10)
            -- 左侧仍保留尚未翻过去的旧页
            DrawPageLayer(nvg, active.prevView, active.prevPage, pageX, pageY, pageW, pageH, alpha,
                pageX - 2, pageY - 4, foldX - (pageX - 2), pageH + 10)
            DrawTurnedSheet(nvg, pageX, pageY, pageW, pageH, foldX, 1, arch, alpha)
        else
            local foldX = pageX + pageW * e
            -- 左侧露出即将翻回的上一页
            DrawPageLayer(nvg, active.view, active.page, pageX, pageY, pageW, pageH, alpha,
                pageX - 2, pageY - 4, foldX - (pageX - 2), pageH + 10)
            -- 右侧仍是旧页
            DrawPageLayer(nvg, active.prevView, active.prevPage, pageX, pageY, pageW, pageH, alpha,
                foldX, pageY - 4, pageX + pageW + 8 - foldX, pageH + 10)
            DrawTurnedSheet(nvg, pageX, pageY, pageW, pageH, foldX, -1, arch, alpha)
        end
    else
        DrawPageLayer(nvg, active.view, active.page, pageX, pageY, pageW, pageH, alpha)
    end

    local padBtn = isFull and 10 or 12
    local fullBtnLabel = isFull and "退出全屏" or "全屏"
    local fullBtnStyle = isFull and "cream" or "info"
    if active.view == "cover" then
        local bw1 = floor((pw - padBtn * 2 - 8) * 0.36)
        local bw2 = pw - padBtn * 2 - 8 - bw1
        BtnFn(w, nvg, "fullscreen", 0, px + padBtn, byBtn, bw1, 44, fullBtnLabel, fullBtnStyle)
        BtnFn(w, nvg, "start", 0, px + padBtn + 8 + bw1, byBtn, bw2, 44, "翻开阅读", "primary")
    else
        -- 书页左右半区点击即可快速翻页
        AddHitFn(w, "prev", 0, pageX, pageY, floor(pageW * 0.42), pageH)
        AddHitFn(w, "next", 0, pageX + floor(pageW * 0.42), pageY, floor(pageW * 0.58), pageH)

        -- 底部翻页按钮栏（中间按钮为全屏 / 退出全屏）
        local bW = floor((pw - padBtn * 2 - 16) / 3)
        BtnFn(w, nvg, "prev", 0, px + padBtn, byBtn, bW, 44, active.page > 1 and "上一页" or "回封面", "cream")
        BtnFn(w, nvg, "fullscreen", 0, px + padBtn + bW + 8, byBtn, bW, 44, fullBtnLabel, fullBtnStyle)
        local canNext = active.page < active.totalPages
        BtnFn(w, nvg, "next", 0, px + padBtn + (bW + 8) * 2, byBtn, pw - padBtn * 2 - (bW + 8) * 2, 44,
            canNext and "下一页" or "已读完", canNext and "primary" or "disabled")
    end

    if isFull then
        AddHitFn(w, "panel", 0, l.x, l.y, l.w, l.h)
    else
        AddHitFn(w, "panel", 0, px, py, pw, ph)
    end
end

return Reader
