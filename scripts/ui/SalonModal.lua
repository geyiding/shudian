-- ============================================================================
-- SalonModal.lua  V23 店内主题读书沙龙弹窗（每6天可选举办，非强制）
--   * 待选择态：推荐店长最多在架题材，支持选择 5 大主题并「开启沙龙」或「今日不办」
--   * 进行中态：展示实时在场主题、匹配图书数、入座共读人数、热聊气泡数与预计评级
--   * 略过态/非沙龙日：支持临时补办或查看倒计时日程
--   * 严格零每帧堆分配：所有格式化文案通过版本缓存复用
-- ============================================================================

local State = require("game/State")
local Salon = require("game/Salon")
local SalonData = require("data/SalonData")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local Theme = require("ui/Theme")

local SalonModal = {}

local TC = Theme.C
local floor, max, min = math.floor, math.max, math.min

local OPT_L  = { bold = false, alpha = 255 }
local OPT_LB = { bold = true,  alpha = 255 }
local OPT_C  = { bold = false, alpha = 255 }
local OPT_CB = { bold = true,  alpha = 255 }
local OPT_R  = { bold = false, alpha = 255 }
local OPT_RB = { bold = true,  alpha = 255 }

local THEME_COLORS = {
    novel   = { 196, 98, 72 },
    comic   = { 222, 162, 54 },
    science = { 66, 146, 178 },
    history = { 136, 92, 58 },
    poetry  = { 112, 148, 86 },
}
local THEME_GLYPH = {
    novel   = "说",
    comic   = "绘",
    science = "科",
    history = "史",
    poetry  = "诗",
}

local MATCH_STR = {}
for i = 0, 99 do MATCH_STR[i] = "在架 " .. i .. " 本" end
local SCORE_MATCH_STR = {}
for i = 0, 99 do SCORE_MATCH_STR[i] = tostring(i) .. " 本" end
local NUM_PERSON_STR = {}
for i = 0, 99 do NUM_PERSON_STR[i] = tostring(i) .. " 位" end
local NUM_CHAT_STR = {}
for i = 0, 999 do NUM_CHAT_STR[i] = tostring(i) .. " 句" end
local CD_STR = {}
for i = 0, 6 do CD_STR[i] = (i == 0) and "今日可办（每6天）" or ("还有 " .. i .. " 天开启（每6天）") end

local cache = {
    ver = -1,
    day = -1,
    sel = -1,
    activeId = "",
    headTag = "每6天一次 · 可选活动",
    selName = "",
    selDesc = "",
    selTip = "",
    tierGrade = "C",
    tierTitle = "当前氛围：初具茶香（C级）",
    tierScoreLine = "当前评分 0 · 预计 +¥80 · 口碑 +12",
    tierGiftLine = "无赠书",
    liveStatsKey = "",
}

local function SyncCache(cur)
    local d = State.data
    local day = d and d.day or 1
    local ver = State.version
    local th = Salon.ActiveTheme()
    local activeId = th and th.id or ""
    local sel = (cur and cur.sel) or Salon.BestGenreId()
    if cache.ver == ver and cache.day == day and cache.sel == sel and cache.activeId == activeId then
        if th then
            local tier, score, matched, seated = Salon.CurrentTierInfo()
            local chats = (d.salon and d.salon.chats) or 0
            local lk = tier.grade .. ":" .. tostring(score) .. ":" .. tostring(matched) .. ":" .. tostring(seated) .. ":" .. tostring(chats)
            if cache.liveStatsKey ~= lk then
                cache.liveStatsKey = lk
                cache.tierGrade = tier.grade
                cache.tierTitle = "当前氛围：" .. tier.title .. "（" .. tier.grade .. "级）"
                cache.tierScoreLine = "热度 " .. tostring(score) .. " · 闭店 +¥" .. tostring(tier.coins) .. " · 口碑 +" .. tostring(tier.rep)
                cache.tierGiftLine = (tier.giftQ == 3) and "闭店附赠：精装本 +1" or ((tier.giftQ == 2) and "闭店附赠：平装本 +1" or "闭店无额外赠书")
            end
        end
        return
    end
    cache.ver = ver
    cache.day = day
    cache.sel = sel
    cache.activeId = activeId

    local picked = th or SalonData.THEMES[sel] or SalonData.THEMES[1]
    cache.selName = picked.name
    cache.selDesc = picked.tag .. " · 推荐" .. tostring(Salon.CountMatchingBooks(picked.genreId)) .. "本"
    cache.selTip = picked.desc
    if Salon.IsActive() then
        cache.headTag = "第" .. tostring(day) .. "天 · 沙龙进行中"
    elseif Salon.IsSkippedToday() then
        cache.headTag = "第" .. tostring(day) .. "天 · 已选择跳过"
    elseif Salon.IsSalonDay(day) then
        cache.headTag = "第" .. tostring(day) .. "天 · 自愿决定是否开办"
    else
        cache.headTag = "第" .. tostring(day) .. "天 · 距下次还有 " .. tostring(Salon.DaysUntilNext(day)) .. " 天"
    end

    if th then
        local tier, score, matched, seated = Salon.CurrentTierInfo()
        local chats = (d.salon and d.salon.chats) or 0
        cache.liveStatsKey = tier.grade .. ":" .. tostring(score) .. ":" .. tostring(matched) .. ":" .. tostring(seated) .. ":" .. tostring(chats)
        cache.tierGrade = tier.grade
        cache.tierTitle = "当前氛围：" .. tier.title .. "（" .. tier.grade .. "级）"
        cache.tierScoreLine = "热度 " .. tostring(score) .. " · 闭店 +¥" .. tostring(tier.coins) .. " · 口碑 +" .. tostring(tier.rep)
        cache.tierGiftLine = (tier.giftQ == 3) and "闭店附赠：精装本 +1" or ((tier.giftQ == 2) and "闭店附赠：平装本 +1" or "闭店无额外赠书")
    else
        cache.liveStatsKey = ""
    end
end

function SalonModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    if not cur.sel or cur.sel < 1 or cur.sel > #SalonData.THEMES then
        cur.sel = Salon.BestGenreId()
    end
    SyncCache(cur)

    local activeTh = Salon.ActiveTheme()
    local d = State.data
    local day = d and d.day or 1
    local isDay = Salon.IsSalonDay(day)

    if activeTh then
        -- 进行中状态面板
        local ph = 368
        local px, py, pw = Frame(w, nvg, l, ph, "主题读书沙龙", true)
        Inset(nvg, px + 12, py + 30, pw - 24, 72)
        local col = THEME_COLORS[activeTh.id] or TC.amber
        Pix.RectF(nvg, px + 22, py + 42, 46, 46, col, 235)
        Pix.UiText(nvg, px + 45, py + 56, activeTh.short, 11.5, TC.cream, "center", OPT_CB)
        Pix.UiText(nvg, px + 78, py + 38, activeTh.name, 15, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 78, py + 59, cache.headTag, 11.5, TC.greenDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 78, py + 77, activeTh.tag, 10.5, TC.textSub, "left", OPT_L)

        -- 4 格实时数据
        local matched = min(99, Salon.CountMatchingBooks(activeTh.genreId))
        local seated = min(99, (d.salon and d.salon.seated) or 0)
        local chats = min(999, (d.salon and d.salon.chats) or 0)
        local sy = py + 110
        local cw = floor((pw - 36) / 3)
        Inset(nvg, px + 12, sy, cw, 54)
        Pix.UiText(nvg, px + 12 + cw * 0.5, sy + 9, "同题藏书", 10.5, TC.textSub, "center", OPT_C)
        Pix.UiText(nvg, px + 12 + cw * 0.5, sy + 28, SCORE_MATCH_STR[matched], 14, TC.woodDk, "center", OPT_CB)

        Inset(nvg, px + 18 + cw, sy, cw, 54)
        Pix.UiText(nvg, px + 18 + cw * 1.5, sy + 9, "入座共读", 10.5, TC.textSub, "center", OPT_C)
        Pix.UiText(nvg, px + 18 + cw * 1.5, sy + 28, NUM_PERSON_STR[seated], 14, TC.amberDk, "center", OPT_CB)

        Inset(nvg, px + 24 + cw * 2, sy, pw - 36 - cw * 2, 54)
        Pix.UiText(nvg, px + 24 + cw * 2 + (pw - 36 - cw * 2) * 0.5, sy + 9, "讨论热聊", 10.5, TC.textSub, "center", OPT_C)
        Pix.UiText(nvg, px + 24 + cw * 2 + (pw - 36 - cw * 2) * 0.5, sy + 28, NUM_CHAT_STR[chats], 14, TC.greenDk, "center", OPT_CB)

        -- 闭店结算预期
        Inset(nvg, px + 12, sy + 62, pw - 24, 96)
        Pix.UiText(nvg, px + 22, sy + 70, cache.tierTitle, 13.5, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, sy + 94, cache.tierScoreLine, 12, TC.amberDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 22, sy + 116, cache.tierGiftLine, 11.5, TC.greenDk, "left", OPT_L)
        Pix.UiText(nvg, px + 22, sy + 135, "读者落座后将畅聊该类图书见闻（200句对谈轮播）", 10.5, TC.textSub, "left", OPT_L)

        local btnY = py + ph - 52
        Btn(w, nvg, "close", 0, px + 12, btnY, pw - 24, 40, "回店看读客热聊", "primary")
        AddHit(w, "panel", 0, px, py, pw, ph)
        return
    end

    -- 待开启 / 已跳过 / 预告日程界面
    local ph = 428
    local px, py, pw = Frame(w, nvg, l, ph, "主题读书沙龙", true)
    Inset(nvg, px + 12, py + 30, pw - 24, 52)
    Pix.UiText(nvg, px + 22, py + 37, cache.headTag, 13, isDay and TC.amberDk or TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 22, py + 58, "入座客流 +25% · 满座同题对谈气泡 · 非强制可不办", 10.5, TC.textSub, "left", OPT_L)

    local bestG = Salon.BestGenreId()
    local listY = py + 90
    for i = 1, #SalonData.THEMES do
        local th = SalonData.THEMES[i]
        local ry = listY + (i - 1) * 42
        local isSel = (cur.sel == i)
        Inset(nvg, px + 12, ry, pw - 24, 38)
        if isSel then
            Pix.RectF(nvg, px + 13, ry + 2, 4, 34, TC.amber, 255)
        end
        local col = THEME_COLORS[th.id] or TC.amber
        Pix.RectF(nvg, px + 21, ry + 6, 26, 26, col, 235)
        Pix.UiText(nvg, px + 34, ry + 11, THEME_GLYPH[th.id] or "书", 13, TC.cream, "center", OPT_CB)
        Pix.UiText(nvg, px + 55, ry + 5, th.name, 13, TC.woodDk, "left", OPT_LB)
        Pix.UiText(nvg, px + 55, ry + 21, th.tag, 10.5, TC.textSub, "left", OPT_L)
        local cnt = min(99, Salon.CountMatchingBooks(th.genreId))
        Pix.UiText(nvg, px + pw - 20, ry + 6, MATCH_STR[cnt], 11.5, cnt > 0 and TC.greenDk or TC.textSub, "right", OPT_RB)
        if bestG == i then
            Pix.RectF(nvg, px + pw - 68, ry + 21, 48, 13, TC.amber, 220)
            Pix.UiText(nvg, px + pw - 44, ry + 21, "最合拍", 9.0, TC.woodDk, "center", OPT_CB)
        end
        AddHit(w, "stheme", i, px + 12, ry, pw - 24, 38)
    end

    -- 选中主题说明条
    Inset(nvg, px + 12, py + 306, pw - 24, 54)
    Pix.UiText(nvg, px + 22, py + 313, cache.selDesc, 12, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 22, py + 334, cache.selTip, 10.5, TC.textSub, "left", OPT_L)

    local btnY = py + ph - 54
    if isDay then
        local leftW = floor((pw - 32) * 0.42)
        Btn(w, nvg, "sskip", 0, px + 12, btnY, leftW, 42, "今日不办", "cream")
        Btn(w, nvg, "sstart", 0, px + 20 + leftW, btnY, pw - 32 - leftW, 42, Salon.IsSkippedToday() and "临时补办沙龙" or "举办本场沙龙", "buy")
    else
        Btn(w, nvg, "close", 0, px + 12, btnY, pw - 24, 42, CD_STR[min(6, Salon.DaysUntilNext(day))], "cream")
    end
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function SalonModal.Click(kind, idx, cur, hooks)
    if kind == "stheme" then
        if idx >= 1 and idx <= #SalonData.THEMES then
            cur.sel = idx
            Audio.Play("click", 0.55)
        end
    elseif kind == "sstart" then
        local th = SalonData.THEMES[(cur and cur.sel) or Salon.BestGenreId()] or SalonData.THEMES[1]
        local ok, res = Salon.Start(th.id)
        if ok then
            Audio.Play("order", 0.85)
            if hooks and hooks.toast then hooks.toast("开启「" .. th.name .. "」！") end
            if hooks and hooks.save then hooks.save() end
        else
            if hooks and hooks.toast then hooks.toast(res or "无法举办") end
        end
    elseif kind == "sskip" then
        Salon.SkipToday()
        Audio.Play("click", 0.6)
        if hooks and hooks.toast then hooks.toast("已略过今日沙龙，可随时在左下补办") end
        if hooks and hooks.save then hooks.save() end
        if hooks and hooks.close then hooks.close() end
    end
end

return SalonModal
