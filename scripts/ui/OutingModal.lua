-- ============================================================================
-- OutingModal.lua  V22 外出盛事统一弹窗
--   * 非盛事日：展示第5/10/15天轮换预告 + 奖杯柜/文创架快捷入口
--   * 金羽文会·万卷品答：参赛名牌/15秒竞速答题/馆藏提示划错/16店榜单与颁杯
--   * 文创游园会：九宫格翻牌凑对（2同出精致/3同必出典藏）+ 额外购票（限2张）
--   * 城南古籍书会：蒙尘鉴宝（拂尘显线索捡漏）+ 书友置换（余本换缺书/周边）
--   严格每帧零堆分配：文案/折行/按钮文本均按状态版本懒缓存
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")
local Outing = require("game/Outing")
local OutingData = require("data/OutingData")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Art = require("render/Art")
local Theme = require("ui/Theme")

local OutingModal = {}

local TC = Theme.C
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_C   = { bold = false, alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_RB  = { bold = true,  alpha = 255 }

local COL_CARD_BACK  = { 126, 48, 42 }
local COL_CARD_BACK2 = { 164, 68, 54 }
local COL_HINT_BG    = { 60, 140, 74 }
local COL_BAR_BG     = { 216, 194, 152 }
local COL_ROW_ME     = { 214, 240, 206 }
local COL_ROW_ALT    = { 244, 228, 194 }

-- 预建常量串，杜绝每帧字符串拼接
local Q_NUM_STR = {}
for i = 1, 10 do Q_NUM_STR[i] = "第 " .. i .. "/10 题" end
local SEC_STR = {}
for i = 0, 15 do SEC_STR[i] = i .. "s" end
local RANK_STR = {}
for i = 1, 16 do RANK_STR[i] = "#" .. i end
local FLIP_STR = {}
for i = 0, 4 do FLIP_STR[i] = "本局已翻 " .. i .. "/4 张" end
local CD_STR = {}
for i = 0, 5 do CD_STR[i] = (i == 0) and "今日开启" or ("还有 " .. i .. " 天开启") end
local ED_STR = {}
for i = 1, 99 do ED_STR[i] = "第" .. i .. "届" end
local OPT_PREFIX = { "A. ", "B. ", "C. ", "D. " }

local ROTATE_SCHEDULE = {
    { icon = "trophy_gold", name = "金羽文会·万卷品答", cycle = "第5天",  rule = "10题竞速 · 奖杯永久加客流" },
    { icon = "merch_1",     name = "文创游园会",        cycle = "第10天", rule = "九宫翻牌 · 赢12款联名周边" },
    { icon = "ic_outing",   name = "城南古籍书会",      cycle = "第15天", rule = "蒙尘鉴宝 + 余本置换缺书" },
}

local cache = {
    ver = -1,
    nick = "",
    nickLine = "",
    qKey = "",
    qL1 = "",
    qL2 = "",
    qOpts = { "", "", "", "" },
    scoreLine = "得分 0 · 连对 0",
    lastScore = -1,
    lastStreak = -1,
    lbNames = {},
    lbScores = {},
    resSub = "",
    lastResKey = "",
    tktLine = "剩余门票：0 张",
    lastTkt = -1,
    fairDustLbl = { "¥0", "¥0", "¥0" },
    fairDustCost = { "拂尘 ¥15", "拂尘 ¥15", "拂尘 ¥15" },
    fairStallTitle = { "", "", "" },
    fairClues = { { "", "", "" }, { "", "", "" }, { "", "", "" } },
    fairOfferLine = { "", "", "", "" },
    fairRewardLine = { "", "", "", "" },
    fairKey = "",
    calKey = "",
    calSub = "",
    quizIntroKey = "",
    quizIntroSub = "",
    merchIntroKey = "",
    merchIntroSub = "",
}
for i = 1, 16 do
    cache.lbNames[i] = ""
    cache.lbScores[i] = "0"
end

-- 按显示宽度（ASCII=0.55，中文=1.0）拆成最多 2 行，仅在题目变更时执行一次
local function WrapTwoLines(s, maxUnits)
    if not s or s == "" then return "", "" end
    local l1, l2 = {}, {}
    local u, onTwo = 0, false
    for _, cp in utf8.codes(s) do
        local ch = utf8.char(cp)
        local w = (cp < 128) and 0.56 or 1.0
        if not onTwo then
            if u + w > maxUnits and #l1 > 0 then
                onTwo = true
                l2[#l2 + 1] = ch
                u = w
            else
                l1[#l1 + 1] = ch
                u = u + w
            end
        else
            if u + w > maxUnits - 0.5 then
                l2[#l2 + 1] = "…"
                break
            end
            l2[#l2 + 1] = ch
            u = u + w
        end
    end
    return table.concat(l1), table.concat(l2)
end

local function SyncStaticCache(qs)
    local ver = State.version
    local nick = State.PlayerNickname()
    if cache.ver ~= ver or cache.nick ~= nick then
        cache.ver = ver
        cache.nick = nick
        cache.nickLine = "参赛店名：" .. nick
    end
    if qs then
        local q = qs.questions[qs.idx or 1]
        local qKey = tostring(qs.idx) .. ":" .. tostring(q and q.qId or 0) .. ":" .. tostring(q and q.hintElim or 0)
        if cache.qKey ~= qKey and q then
            cache.qKey = qKey
            cache.qL1, cache.qL2 = WrapTwoLines(q.q, 18.0)
            for i = 1, 4 do
                if q.ownedHint and q.hintElim == i then
                    cache.qOpts[i] = "已划除 · " .. (q.opts[i] or "")
                else
                    cache.qOpts[i] = OPT_PREFIX[i] .. (q.opts[i] or "")
                end
            end
        end
        if cache.lastScore ~= qs.score or cache.lastStreak ~= qs.streak then
            cache.lastScore = qs.score
            cache.lastStreak = qs.streak
            cache.scoreLine = "得分 " .. qs.score .. " · 连对 " .. qs.streak
        end
        local resKey = tostring(qs.edition) .. ":" .. tostring(qs.myRank) .. ":" .. tostring(qs.correct) .. ":" .. tostring(qs.score)
        if qs.stage == "result" and cache.lastResKey ~= resKey then
            cache.lastResKey = resKey
            cache.resSub = "第" .. qs.myRank .. "名 · 答对 " .. qs.correct .. "/" .. qs.total .. " · " .. qs.score .. "分"
            for i = 1, 16 do
                local row = qs.leaderboard[i]
                cache.lbNames[i] = row and row.name or ""
                cache.lbScores[i] = row and (tostring(row.score) .. "分") or "0"
            end
        end
    end
    local tk = Outing.Tickets()
    if cache.lastTkt ~= tk then
        cache.lastTkt = tk
        cache.tktLine = "剩余游园门票：" .. tk .. " 张"
    end
end

local function DrawIconSafe(nvg, icon, cx, cy, size)
    if not Art.Icon2(nvg, icon, cx, cy, size, 1) then
        Art.Icon2(nvg, "ic_outing", cx, cy, size, 1)
    end
end

-- ---------------------------------------------------------------- 非盛事日：日程与快捷入口
local function DrawCalendar(w, nvg, l, nextInfo, Frame, Inset, Btn, AddHit)
    local ph = 424
    local px, py, pw = Frame(w, nvg, l, ph, "外出盛事日程", true)
    local ev = nextInfo.event
    local ed = min(99, max(1, nextInfo.edition or 1))
    local cd = min(5, max(0, nextInfo.daysLeft or 0))

    -- 顶部预告卡
    local calKey = ev.id .. ":" .. tostring(ed)
    if cache.calKey ~= calKey then
        cache.calKey = calKey
        cache.calSub = ED_STR[ed] .. " · " .. ev.place
    end
    local by = py + 32
    Inset(nvg, px + 12, by, pw - 24, 102)
    DrawIconSafe(nvg, (ev.id == "quiz" and "trophy_gold") or (ev.id == "merch" and "merch_1") or "ic_outing", px + 46, by + 50, 52)
    Pix.UiText(nvg, px + 84, by + 12, ev.name, 15, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 84, by + 35, cache.calSub, 12, TC.amberDk, "left", OPT_LB)
    Pix.RectF(nvg, px + 84, by + 56, 94, 22, TC.amberDk, 225)
    Pix.UiText(nvg, px + 131, by + 60, CD_STR[cd], 11.5, TC.cream, "center", OPT_CB)

    -- 5日一轮换日程预览 + 店内沙龙入口
    Pix.UiText(nvg, px + 16, by + 113, "每 5 天固定外出轮换", 12, TC.textSub, "left", OPT_LB)
    Btn(w, nvg, "opensalon", 0, px + pw - 96, by + 108, 84, 22, "6日沙龙 >", "info")
    local sy = by + 134
    for i = 1, 3 do
        local row = ROTATE_SCHEDULE[i]
        local ry = sy + (i - 1) * 58
        local isNext = (ev.id == OutingData.EVENTS[i].id)
        Inset(nvg, px + 12, ry, pw - 24, 52)
        if isNext then
            Pix.RectF(nvg, px + 13, ry + 2, 4, 48, TC.amber, 255)
        end
        DrawIconSafe(nvg, row.icon, px + 40, ry + 26, 34)
        Pix.UiText(nvg, px + 66, ry + 10, row.name, 13.5, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 66, ry + 30, row.rule, 11, TC.textSub, "left", OPT_L)
        Pix.UiText(nvg, px + pw - 22, ry + 10, row.cycle, 11.5, isNext and TC.amberDk or TC.textSub, "right", OPT_RB)
    end

    -- 底部 3 按钮：奖杯柜 / 文创架 / 关闭
    local btnY = py + ph - 54
    local bw = floor((pw - 36) / 3)
    Btn(w, nvg, "opentrophy", 0, px + 12, btnY, bw, 42, "奖杯陈列", "info")
    Btn(w, nvg, "openmerch", 0, px + 18 + bw, btnY, bw, 42, "文创货架", "primary")
    Btn(w, nvg, "close", 0, px + 24 + bw * 2, btnY, pw - 36 - bw * 2, 42, "关闭", "cream")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------- 盛事1：金羽文会·万卷品答
local function DrawQuiz(w, nvg, l, ev, ed, Frame, Inset, Btn, AddHit)
    local qs = Outing.QuizState()
    SyncStaticCache(qs)

    if qs.stage == "intro" or not qs.active then
        local edClip = min(99, max(1, ed))
        local qik = tostring(edClip)
        if cache.quizIntroKey ~= qik then
            cache.quizIntroKey = qik
            cache.quizIntroSub = (ED_STR[edClip] or "第1届") .. " · 16 家书店同台"
        end
        local ph = 414
        local px, py, pw = Frame(w, nvg, l, ph, ev.name, true)
        Inset(nvg, px + 12, py + 32, pw - 24, 110)
        DrawIconSafe(nvg, "trophy_gold", px + pw * 0.5, py + 72, 58)
        Pix.UiText(nvg, px + pw * 0.5, py + 114, cache.quizIntroSub, 13, TC.amberDk, "center", OPT_CB)

        -- 参赛店名栏
        local ny = py + 152
        Inset(nvg, px + 12, ny, pw - 24, 46)
        Pix.UiText(nvg, px + 24, ny + 15, cache.nickLine, 13.5, TC.woodDk, "left", OPT_LB)
        Btn(w, nvg, "rename", 0, px + pw - 90, ny + 8, 68, 30, "改名", "cream")

        -- 精简赛制说明
        local ry = ny + 56
        Inset(nvg, px + 12, ry, pw - 24, 128)
        Pix.UiText(nvg, px + 24, ry + 14, "赛事说明", 13, TC.amberDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 24, ry + 40, "1. 共 10 道名著题，每题限时 15 秒", 12, TC.textDk, "left", OPT_L)
        Pix.UiText(nvg, px + 24, ry + 66, "2. 集齐原著自动「馆藏提示」划除 1 错", 12, TC.greenDk, "left", OPT_L)
        Pix.UiText(nvg, px + 24, ry + 92, "3. 前 8 名获奖杯/奖牌，首次赠奖杯柜", 12, TC.textDk, "left", OPT_L)

        local by = py + ph - 54
        local bw = floor((pw - 32) / 2)
        Btn(w, nvg, "close", 0, px + 12, by, bw, 42, "暂不参赛", "cream")
        if Outing.HasDoneQuizToday() and qs.stage == "result" then
            Btn(w, nvg, "qshowres", 0, px + 20 + bw, by, pw - 32 - bw, 42, "查看战绩", "info")
        elseif Outing.HasDoneQuizToday() then
            Btn(w, nvg, "qstart", 0, px + 20 + bw, by, pw - 32 - bw, 42, "今日已完赛", "disabled")
        else
            Btn(w, nvg, "qstart", 0, px + 20 + bw, by, pw - 32 - bw, 42, "立即参赛", "buy")
        end
        AddHit(w, "panel", 0, px, py, pw, ph)
        return
    end

    if qs.stage == "question" or qs.stage == "reveal" then
        local ph = 452
        local px, py, pw = Frame(w, nvg, l, ph, ev.name, true)
        local qIdx = min(10, max(1, qs.idx or 1))
        local q = qs.questions[qIdx]
        local sec = min(15, max(0, ceil(qs.timeLeft or 0)))

        -- 顶栏信息与倒计时进度条
        Pix.UiText(nvg, px + 14, py + 32, Q_NUM_STR[qIdx], 13, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + pw - 14, py + 32, cache.scoreLine, 12.5, TC.amberDk, "right", OPT_RB)

        local barW = pw - 68
        Pix.RectF(nvg, px + 14, py + 54, barW, 10, COL_BAR_BG, 255)
        local frac = max(0, min(1, (qs.timeLeft or 0) / 15.0))
        local barCol = (sec <= 5) and TC.wineHi or TC.green
        if frac > 0.01 then
            Pix.RectF(nvg, px + 14, py + 54, barW * frac, 10, barCol, 255)
        end
        Pix.UiText(nvg, px + pw - 14, py + 51, SEC_STR[sec], 12.5, (sec <= 5) and TC.wine or TC.woodDk, "right", OPT_RB)

        -- 题面框
        local qy = py + 72
        Inset(nvg, px + 12, qy, pw - 24, 102)
        if q and q.ownedHint then
            Pix.RectF(nvg, px + 22, qy + 8, 178, 20, COL_HINT_BG, 235)
            Pix.UiText(nvg, px + 111, qy + 11, "馆藏提示生效 · 已划除一错", 11, TC.cream, "center", OPT_CB)
        else
            Pix.UiText(nvg, px + 24, qy + 11, "名著竞答 · 越快得分越高", 11, TC.textSub, "left", OPT_L)
        end
        Pix.UiText(nvg, px + pw * 0.5, qy + 42, cache.qL1, 14, TC.woodDk, "center", OPT_CB)
        if cache.qL2 ~= "" then
            Pix.UiText(nvg, px + pw * 0.5, qy + 66, cache.qL2, 14, TC.woodDk, "center", OPT_CB)
        end

        -- 4 选项
        local oy = qy + 114
        for i = 1, 4 do
            local bx = px + 12
            local by = oy + (i - 1) * 56
            local bw = pw - 24
            local isElim = (q and q.ownedHint and q.hintElim == i)
            local style = "cream"
            if qs.stage == "reveal" and q then
                if i == q.ans then
                    style = "buy"
                elseif i == qs.lastPicked and not qs.lastOk then
                    style = "danger"
                elseif isElim then
                    style = "disabled"
                end
            elseif isElim then
                style = "disabled"
            end
            Btn(w, nvg, isElim and "noop" or "qopt", i, bx, by, bw, 46, cache.qOpts[i], style)
        end

        AddHit(w, "panel", 0, px, py, pw, ph)
        return
    end

    -- 结算榜单 stage == "result"
    local ph = 460
    local px, py, pw = Frame(w, nvg, l, ph, "赛事成绩公布", true)
    Inset(nvg, px + 12, py + 32, pw - 24, 86)
    local tIcon = qs.awardedTrophy and Outing.TrophyTierInfo(qs.awardedTrophy.tier)
    DrawIconSafe(nvg, tIcon and tIcon.icon or "ic_outing", px + 44, py + 75, 48)
    Pix.UiText(nvg, px + 78, py + 44, cache.resSub, 14, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 78, py + 70, qs.rewardText ~= "" and qs.rewardText or "完赛鼓励金 ¥60", 11.5, TC.amberDk, "left", OPT_LB)

    local ly = py + 128
    Inset(nvg, px + 12, ly, pw - 24, 256)
    Pix.UiText(nvg, px + 24, ly + 8, "本届书店排行榜", 12.5, TC.amberDk, "left", OPT_LB)
    local shownMe = false
    for rowIdx = 1, 6 do
        local lb = qs.leaderboard[rowIdx]
        if lb then
            if lb.isMe then shownMe = true end
            local ry = ly + 30 + (rowIdx - 1) * 32
            Pix.RectF(nvg, px + 18, ry, pw - 36, 28, lb.isMe and COL_ROW_ME or COL_ROW_ALT, 235)
            Pix.UiText(nvg, px + 26, ry + 7, RANK_STR[rowIdx], 12, TC.amberDk, "left", OPT_LB)
            Pix.UiText(nvg, px + 58, ry + 7, cache.lbNames[rowIdx], 12.5, lb.isMe and TC.greenDk or TC.textDk, "left", lb.isMe and OPT_LB or OPT_L)
            Pix.UiText(nvg, px + pw - 26, ry + 7, cache.lbScores[rowIdx], 12.5, lb.isMe and TC.greenDk or TC.amberDk, "right", OPT_RB)
        end
    end
    if not shownMe and qs.myRank >= 1 and qs.myRank <= 16 then
        local ry = ly + 30 + 6 * 32
        Pix.RectF(nvg, px + 18, ry, pw - 36, 28, COL_ROW_ME, 245)
        Pix.UiText(nvg, px + 26, ry + 7, RANK_STR[qs.myRank], 12, TC.greenDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 58, ry + 7, cache.lbNames[qs.myRank], 12.5, TC.greenDk, "left", OPT_LB)
        Pix.UiText(nvg, px + pw - 26, ry + 7, cache.lbScores[qs.myRank], 12.5, TC.greenDk, "right", OPT_RB)
    end

    local by = py + ph - 54
    local bw = floor((pw - 32) / 2)
    Btn(w, nvg, "opentrophy", 0, px + 12, by, bw, 42, "奖杯陈列", "info")
    Btn(w, nvg, "close", 0, px + 20 + bw, by, pw - 32 - bw, 42, "收下", "buy")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------- 盛事2：文创游园会
local function DrawMerchFair(w, nvg, l, ev, ed, Frame, Inset, Btn, AddHit)
    Outing.EnsureDailyTickets()
    local ms = Outing.MerchSession()
    SyncStaticCache(nil)

    local ph = 468
    local px, py, pw = Frame(w, nvg, l, ph, ev.name, true)

    -- 顶部门票栏 + 购票按钮
    Pix.UiText(nvg, px + 14, py + 33, cache.tktLine, 13, TC.woodDk, "left", OPT_LB)
    local canBuyTkt = Outing.CanBuyExtraTicket()
    Btn(w, nvg, "buytkt", 0, px + pw - 116, py + 26, 104, 28, "+1票 ¥60", canBuyTkt and "primary" or "disabled")

    local gy = py + 62
    local gridH = 272
    Inset(nvg, px + 12, gy, pw - 24, gridH)

    if not ms.inRound and not ms.roundDone then
        local edClip = min(99, max(1, ed))
        local mik = tostring(edClip)
        if cache.merchIntroKey ~= mik then
            cache.merchIntroKey = mik
            cache.merchIntroSub = (ED_STR[edClip] or "第1届") .. " · 九宫藏宝翻牌"
        end
        -- 准备开局界面
        DrawIconSafe(nvg, "merch_1", px + pw * 0.5 - 66, gy + 74, 52)
        DrawIconSafe(nvg, "merch_3", px + pw * 0.5,      gy + 66, 60)
        DrawIconSafe(nvg, "merch_7", px + pw * 0.5 + 66, gy + 74, 52)
        Pix.UiText(nvg, px + pw * 0.5, gy + 132, cache.merchIntroSub, 14.5, TC.woodDk, "center", OPT_CB)
        Pix.UiText(nvg, px + pw * 0.5, gy + 162, "每局任翻 4 张牌，凑齐相同周边升级", 12, TC.textDk, "center", OPT_C)
        Pix.UiText(nvg, px + pw * 0.5, gy + 186, "2 同出「精致(1.5x)」 · 3 同出「典藏(2.3x)」", 12, TC.amberDk, "center", OPT_CB)
        Btn(w, nvg, "mstart", 0, px + 44, gy + 214, pw - 88, 42,
            Outing.Tickets() > 0 and "发牌开局 (-1票)" or "门票不足",
            Outing.Tickets() > 0 and "buy" or "disabled")
    else
        -- 3×3 翻牌九宫格
        Pix.UiText(nvg, px + pw * 0.5, gy + 8, FLIP_STR[min(4, max(0, ms.flipsUsed or 0))], 12, TC.amberDk, "center", OPT_CB)
        local padX = 12
        local gap = 8
        local cw = floor((pw - 24 - padX * 2 - gap * 2) / 3)
        local ch = 74
        for idx = 1, 9 do
            local col = (idx - 1) % 3
            local row = (idx - 1) // 3
            local cx = px + 12 + padX + col * (cw + gap)
            local cy = gy + 28 + row * (ch + 6)
            local cell = ms.cells[idx]
            if cell and cell.flipped then
                local def = Outing.MerchInfo(cell.merchId, 1)
                Theme.Slot(nvg, cx, cy, cw, ch, true, 1)
                DrawIconSafe(nvg, def and def.icon or "merch_1", cx + cw * 0.5, cy + 28, 38)
                Pix.UiText(nvg, cx + cw * 0.5, cy + 54, def and def.kind or "文创", 10.5, TC.woodDk, "center", OPT_CB)
            else
                Pix.RectF(nvg, cx, cy, cw, ch, COL_CARD_BACK, 255)
                Pix.RectF(nvg, cx + 4, cy + 4, cw - 8, ch - 8, COL_CARD_BACK2, 240)
                Pix.UiText(nvg, cx + cw * 0.5, cy + 23, "?", 22, TC.amber, "center", OPT_CB)
                if ms.inRound then
                    AddHit(w, "mcell", idx, cx, cy, cw, ch)
                end
            end
        end
    end

    -- 下方战利品摘要栏
    local ry = gy + gridH + 10
    Inset(nvg, px + 12, ry, pw - 24, 58)
    if ms.roundDone then
        Pix.UiText(nvg, px + 22, ry + 10, ms.summaryText, 12.5, TC.greenDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, ry + 33, "已存入文创背包，可摆放至「文创精品架」热卖", 11, TC.textSub, "left", OPT_L)
    else
        Pix.UiText(nvg, px + 22, ry + 10, ms.inRound and "点击卡背翻开，共需翻开 4 张" or "首次获奖自动获赠「文创精品架」", 12, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, ry + 33, "集齐对应原著可让该文创售价再涨 30%", 11, TC.amberDk, "left", OPT_L)
    end

    local by = py + ph - 54
    local bw = floor((pw - 32) / 2)
    Btn(w, nvg, "openmerch", 0, px + 12, by, bw, 42, "文创货架", "info")
    if ms.roundDone and Outing.Tickets() > 0 then
        Btn(w, nvg, "mstart", 0, px + 20 + bw, by, pw - 32 - bw, 42, "再来一局", "buy")
    else
        Btn(w, nvg, "close", 0, px + 20 + bw, by, pw - 32 - bw, 42, ms.roundDone and "收下关闭" or "返回", "cream")
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------- 盛事3：城南古籍书会（鉴宝+置换）
local function DrawBookFair(w, nvg, l, ev, ed, Frame, Inset, Btn, AddHit)
    Outing.EnsureFairStalls(false)
    local fs = Outing.FairSession()
    local ph = 468
    local px, py, pw = Frame(w, nvg, l, ph, ev.name, true)

    -- 2 页签：蒙尘鉴宝 / 书友置换
    local tw = floor((pw - 30) / 2)
    local ty = py + 30
    Theme.TabMark(nvg, px + 12, ty, tw, 26, "蒙尘鉴宝", fs.tab == 1, 1)
    AddHit(w, "ftab", 1, px + 12, ty, tw, 26)
    Theme.TabMark(nvg, px + 18 + tw, ty, pw - 30 - tw, 26, "书友置换", fs.tab == 2, 1)
    AddHit(w, "ftab", 2, px + 18 + tw, ty, pw - 30 - tw, 26)

    local r1 = fs.dust[1] and fs.dust[1].revealed or 1
    local r2 = fs.dust[2] and fs.dust[2].revealed or 1
    local r3 = fs.dust[3] and fs.dust[3].revealed or 1
    local fk = State.version .. ":" .. (fs.day or 0) .. ":" .. r1 .. ":" .. r2 .. ":" .. r3
    if cache.fairKey ~= fk then
        cache.fairKey = fk
        for i = 1, 3 do
            local st = fs.dust[i]
            cache.fairDustLbl[i] = st and ("买下 ¥" .. (st.price or 0)) or "买下"
            cache.fairDustCost[i] = (st and st.revealed == 1) and "拂尘 ¥15" or "拂尘 ¥25"
            cache.fairStallTitle[i] = st and (st.stallName .. " · " .. st.seller) or ""
            for cIdx = 1, 3 do
                cache.fairClues[i][cIdx] = st and ("• " .. (st.clues[cIdx] or "")) or ""
            end
        end
        for i = 1, 4 do
            local tr = fs.trades[i]
            cache.fairOfferLine[i] = tr and ("献出：" .. (tr.offerDesc or "")) or ""
            cache.fairRewardLine[i] = tr and ("换取：" .. (tr.rewardDesc or "")) or ""
        end
    end

    local sy = ty + 34
    if fs.tab == 1 then
        for i = 1, 3 do
            local st = fs.dust[i]
            local ry = sy + (i - 1) * 114
            Inset(nvg, px + 12, ry, pw - 24, 106)
            if st then
                Pix.UiText(nvg, px + 22, ry + 8, cache.fairStallTitle[i], 12.5, TC.woodDk, "left", OPT_LB)
                if st.isNew and not st.bought and not st.passed then
                    Pix.RectF(nvg, px + pw - 62, ry + 7, 38, 18, TC.wineHi, 240)
                    Pix.UiText(nvg, px + pw - 43, ry + 9, "NEW", 10, TC.cream, "center", OPT_CB)
                end
                for cIdx = 1, min(3, st.revealed or 1) do
                    Pix.UiText(nvg, px + 22, ry + 29 + (cIdx - 1) * 16, cache.fairClues[i][cIdx], 11, (cIdx == 3) and TC.amberDk or TC.textDk, "left", OPT_L)
                end
                if st.bought then
                    Pix.UiText(nvg, px + pw - 24, ry + 74, "已购入藏书阁", 12, TC.greenDk, "right", OPT_RB)
                elseif st.passed then
                    Pix.UiText(nvg, px + pw - 24, ry + 74, "已略过", 12, TC.textSub, "right", OPT_RB)
                else
                    local bx = px + pw - 210
                    if (st.revealed or 1) < 3 then
                        Btn(w, nvg, "fdust", i, bx, ry + 70, 80, 28, cache.fairDustCost[i], "info")
                    else
                        Btn(w, nvg, "noop", i, bx, ry + 70, 80, 28, "线索已全", "disabled")
                    end
                    Btn(w, nvg, "fbuy", i, bx + 84, ry + 70, 74, 28, cache.fairDustLbl[i], "buy")
                    Btn(w, nvg, "fpass", i, bx + 162, ry + 70, 36, 28, "略", "cream")
                end
            end
        end
    else
        for i = 1, 4 do
            local tr = fs.trades[i]
            local ry = sy + (i - 1) * 86
            Inset(nvg, px + 12, ry, pw - 24, 78)
            if tr then
                Pix.UiText(nvg, px + 22, ry + 9, tr.trader, 12.5, TC.amberDk, "left", OPT_LB)
                if tr.isNew and not tr.done then
                    Pix.RectF(nvg, px + 132, ry + 8, 38, 18, TC.wineHi, 240)
                    Pix.UiText(nvg, px + 151, ry + 10, "NEW", 10, TC.cream, "center", OPT_CB)
                end
                Pix.UiText(nvg, px + 22, ry + 30, cache.fairOfferLine[i], 11, TC.textSub, "left", OPT_L)
                Pix.UiText(nvg, px + 22, ry + 50, cache.fairRewardLine[i], 11.5, TC.woodDk, "left", OPT_LB)
                if tr.done then
                    Btn(w, nvg, "noop", i, px + pw - 96, ry + 22, 74, 34, "已完成", "disabled")
                else
                    local can = Outing.CanExecuteFairTrade(i)
                    Btn(w, nvg, "ftrade", i, px + pw - 96, ry + 22, 74, 34, can and "确认置换" or "缺书", can and "buy" or "disabled")
                end
            end
        end
    end

    Btn(w, nvg, "close", 0, px + 12, py + ph - 54, pw - 24, 42, "结束逛展", "cream")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

-- ---------------------------------------------------------------- 统一入口与事件处理
function OutingModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    local ev, ed = Outing.TodayEvent()
    if not ev then
        DrawCalendar(w, nvg, l, Outing.NextEventInfo(), Frame, Inset, Btn, AddHit)
    elseif ev.id == "quiz" then
        DrawQuiz(w, nvg, l, ev, ed, Frame, Inset, Btn, AddHit)
    elseif ev.id == "merch" then
        DrawMerchFair(w, nvg, l, ev, ed, Frame, Inset, Btn, AddHit)
    else
        DrawBookFair(w, nvg, l, ev, ed, Frame, Inset, Btn, AddHit)
    end
end

function OutingModal.Click(kind, idx, cur, hooks)
    if kind == "noop" or kind == "panel" then return end
    if kind == "opentrophy" then
        if hooks and hooks.openTrophy then hooks.openTrophy(1) end
        return
    elseif kind == "openmerch" then
        if hooks and hooks.openMerch then hooks.openMerch(1) end
        return
    elseif kind == "opensalon" then
        if hooks and hooks.openSalon then hooks.openSalon() end
        return
    elseif kind == "rename" then
        if hooks and hooks.openNickname then hooks.openNickname() end
        return
    end

    -- 盛事 1：答题
    if kind == "qstart" then
        local ok, msg = Outing.StartQuiz(false)
        if not ok and hooks and hooks.toast then hooks.toast(msg or "今日无法开赛") end
    elseif kind == "qshowres" then
        local qs = Outing.QuizState()
        qs.active = true
        qs.stage = "result"
    elseif kind == "qopt" then
        local ok, right = Outing.AnswerQuiz(idx)
        if ok then
            Audio.Play(right and "order" or "click", 0.75)
        end
    -- 盛事 2：文创翻牌
    elseif kind == "buytkt" then
        local ok, msg = Outing.BuyExtraTicket()
        if hooks and hooks.toast then
            hooks.toast(ok and "购得游园门票 +1" or (msg or "购票失败"))
        end
        if ok and hooks and hooks.save then hooks.save() end
    elseif kind == "mstart" then
        local ok, msg = Outing.StartMerchRound()
        if not ok and hooks and hooks.toast then hooks.toast(msg or "门票不足") end
    elseif kind == "mcell" then
        local ok, _ = Outing.FlipMerchCell(idx)
        if ok then
            Audio.Play("click", 0.75)
            local ms = Outing.MerchSession()
            if ms.roundDone and hooks and hooks.save then hooks.save() end
        end
    -- 盛事 3：书会鉴宝与置换
    elseif kind == "ftab" then
        local fs = Outing.FairSession()
        fs.tab = (idx == 2) and 2 or 1
    elseif kind == "fdust" then
        local ok, msg = Outing.InspectFairDust(idx)
        if not ok and hooks and hooks.toast then hooks.toast(msg or "无法拂尘") end
        if ok and hooks and hooks.save then hooks.save() end
    elseif kind == "fbuy" then
        local ok, msg = Outing.BuyFairDust(idx)
        if hooks and hooks.toast then
            hooks.toast(ok and ("购得《" .. tostring(msg) .. "》") or (msg or "购买失败"))
        end
        if ok and hooks and hooks.save then hooks.save() end
    elseif kind == "fpass" then
        Outing.PassFairDust(idx)
    elseif kind == "ftrade" then
        local ok, msg = Outing.ExecuteFairTrade(idx)
        if hooks and hooks.toast then
            hooks.toast(ok and ("换得 " .. tostring(msg)) or (msg or "缺少置换图书"))
        end
        if ok and hooks and hooks.save then hooks.save() end
    end
end

return OutingModal
