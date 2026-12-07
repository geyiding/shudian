-- ============================================================================
-- TrophyModal.lua  V22 荣誉奖杯陈列墙弹窗
--   * 点击店内「荣誉奖杯柜」或外出弹窗入口查看历届赛事获奖履历
--   * 展示得主昵称（支持快捷改名）+ 客流总加成 + 每座奖杯届次/名次/正确率/天数
--   严格每帧零堆分配：文案与分页按 State.version / sel 懒缓存
-- ============================================================================

local State = require("game/State")
local Outing = require("game/Outing")
local Pix = require("render/Pix")
local Art = require("render/Art")
local Theme = require("ui/Theme")

local TrophyModal = {}

local TC = Theme.C
local floor, max, min = math.floor, math.max, math.min

local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_C   = { bold = false, alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_RB  = { bold = true,  alpha = 255 }

local PER_PAGE = 6
local cache = {
    ver = -1,
    sel = -1,
    page = -1,
    nick = "",
    nickLine = "得主名牌：拾页掌柜",
    statsLine = "奖杯 0 座 · 客流加成 +0%",
    pageStr = "1/1",
    slotEd = {},
    slotRank = {},
    detL1 = "暂无赛事奖杯",
    detL2 = "每逢第5天外出参加「一站到底·书海争锋」赢取",
    detL3 = "",
}
for i = 1, PER_PAGE do
    cache.slotEd[i] = ""
    cache.slotRank[i] = ""
end

local function SyncCache(cur)
    local trophies = Outing.Trophies()
    local total = trophies and #trophies or 0
    local pages = max(1, (total + PER_PAGE - 1) // PER_PAGE)
    local page = min(pages, max(1, cur.page or 1))
    cur.page = page
    local sel = max(1, min(max(1, total), cur.sel or 1))
    cur.sel = sel

    local nick = State.PlayerNickname()
    local ver = State.version
    if cache.ver == ver and cache.sel == sel and cache.page == page and cache.nick == nick then
        return trophies, total, pages, page, sel
    end
    cache.ver = ver
    cache.sel = sel
    cache.page = page
    cache.nick = nick
    cache.nickLine = "得主名牌：" .. nick

    local bon = State.Bonuses and State.Bonuses()
    local pct = floor(((bon and bon.trophySpawn) or 0) * 100 + 0.5)
    cache.statsLine = "藏杯 " .. total .. " 座 · 客流加成 +" .. pct .. "%"
    cache.pageStr = page .. "/" .. pages

    local base = (page - 1) * PER_PAGE
    for i = 1, PER_PAGE do
        local tr = trophies[base + i]
        if tr then
            cache.slotEd[i] = "第" .. (tr.edition or 1) .. "届"
            cache.slotRank[i] = "第" .. (tr.rank or 1) .. "名"
        else
            cache.slotEd[i] = ""
            cache.slotRank[i] = ""
        end
    end

    local selTr = trophies[sel]
    if selTr then
        local tInfo = Outing.TrophyTierInfo(selTr.tier)
        local tName = tInfo and tInfo.name or "赛事奖杯"
        cache.detL1 = tName .. " · 第" .. (selTr.edition or 1) .. "届 " .. (selTr.eventName or "书海争锋")
        cache.detL2 = "名次：第" .. (selTr.rank or 1) .. "名 · 答对 " .. (selTr.correct or 0) .. "/" .. (selTr.total or 10) .. " (" .. (selTr.score or 0) .. "分)"
        cache.detL3 = "得主：" .. (selTr.playerName or nick) .. " · 第" .. (selTr.day or 1) .. "天获颁"
    else
        cache.detL1 = "暂无外出赛事奖杯"
        cache.detL2 = "每逢第5天开启「一站到底」答题竞速"
        cache.detL3 = "前8名可赢奖杯/奖牌并永久提升全店客流"
    end
    return trophies, total, pages, page, sel
end

function TrophyModal.Draw(w, nvg, l, cur, modalAlpha, Frame, Inset, Btn, AddHit)
    local trophies, total, pages, page, sel = SyncCache(cur)
    local ph = 462
    local px, py, pw = Frame(w, nvg, l, ph, "荣誉奖杯陈列墙", true)

    -- 掌柜名牌与客流加成条
    local topY = py + 32
    Inset(nvg, px + 12, topY, pw - 24, 54)
    Pix.UiText(nvg, px + 22, topY + 9, cache.nickLine, 13, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 22, topY + 30, cache.statsLine, 11.5, TC.amberDk, "left", OPT_LB)
    Btn(w, nvg, "rename", 0, px + pw - 86, topY + 11, 64, 30, "改名", "cream")

    -- 2×3 奖杯陈列格
    local gy = topY + 62
    local gridH = 204
    Inset(nvg, px + 12, gy, pw - 24, gridH)
    if total == 0 then
        Theme.EmptyState(nvg, px + pw * 0.5, gy + 98, "trophy_gold", "暂无奖杯 · 去外出赛事摘桂冠吧", modalAlpha)
    else
        local padX = 12
        local gap = 8
        local cw = floor((pw - 24 - padX * 2 - gap * 2) / 3)
        local ch = 80
        local base = (page - 1) * PER_PAGE
        for i = 1, PER_PAGE do
            local idx = base + i
            local tr = trophies[idx]
            local col = (i - 1) % 3
            local row = (i - 1) // 3
            local cx = px + 12 + padX + col * (cw + gap)
            local cy = gy + 10 + row * (ch + 8)
            Theme.Slot(nvg, cx, cy, cw, ch, tr ~= nil and sel == idx, modalAlpha)
            if tr then
                local tInfo = Outing.TrophyTierInfo(tr.tier)
                local icon = (tInfo and tInfo.icon) or "trophy_gold"
                Art.Icon2(nvg, icon, cx + cw * 0.5, cy + 32, 42, modalAlpha)
                Pix.UiText(nvg, cx + 8, cy + 7, cache.slotEd[i], 10, TC.textSub, "left", OPT_L)
                Pix.UiText(nvg, cx + cw * 0.5, cy + 58, cache.slotRank[i], 11.5, TC.woodDk, "center", OPT_CB)
                AddHit(w, "tslot", idx, cx, cy, cw, ch)
            end
        end
        if pages > 1 then
            local pyNav = gy + gridH - 26
            Btn(w, nvg, "tprev", 0, px + 22, pyNav, 54, 22, "上页", page > 1 and "cream" or "disabled")
            Pix.UiText(nvg, px + pw * 0.5, pyNav + 4, cache.pageStr, 11.5, TC.textSub, "center", OPT_C)
            Btn(w, nvg, "tnext", 0, px + pw - 76, pyNav, 54, 22, "下页", page < pages and "cream" or "disabled")
        end
    end

    -- 奖杯铭牌详情
    local dy = gy + gridH + 10
    Inset(nvg, px + 12, dy, pw - 24, 78)
    Pix.UiText(nvg, px + 22, dy + 10, cache.detL1, 13, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 22, dy + 33, cache.detL2, 11.5, TC.amberDk, "left", OPT_LB)
    Pix.UiText(nvg, px + 22, dy + 54, cache.detL3, 11.5, TC.greenDk, "left", OPT_L)

    local by = py + ph - 52
    local bw = floor((pw - 32) / 2)
    Btn(w, nvg, "openouting", 0, px + 12, by, bw, 40, "外出日程", "info")
    Btn(w, nvg, "close", 0, px + 20 + bw, by, pw - 32 - bw, 40, "关闭", "cream")
    AddHit(w, "panel", 0, px, py, pw, ph)
end

function TrophyModal.Click(kind, idx, cur, hooks)
    if kind == "tslot" then
        cur.sel = idx or 1
    elseif kind == "tprev" then
        cur.page = max(1, (cur.page or 1) - 1)
    elseif kind == "tnext" then
        local total = #(Outing.Trophies() or {})
        local pages = max(1, (total + PER_PAGE - 1) // PER_PAGE)
        cur.page = min(pages, (cur.page or 1) + 1)
    elseif kind == "rename" then
        if hooks and hooks.openNickname then hooks.openNickname() end
    elseif kind == "openouting" then
        if hooks and hooks.openOuting then hooks.openOuting() end
    end
end

return TrophyModal
