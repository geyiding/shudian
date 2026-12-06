-- ============================================================================
-- OpsModal.lua  客流运营控制台（「店铺经营」第 4 页签 / 顶部口碑栏直达）
--   1. 顶部客流总览：综合倍率 + 五维因子小胶囊（书目 / 服务 / 环境 / 定价 / 活动）
--   2. 中部店内定价：3 档实时切换（8折引流 / 标准定价 / 精品溢价），不影响高价书市商城
--   3. 底部今日推广：每日限办 1 场引流活动
--   严格每帧零堆分配：文案与按钮状态按 State.version 缓存
-- ============================================================================

local Config = require("game/Config")
local State  = require("game/State")
local Audio  = require("game/Audio")
local Pix    = require("render/Pix")
local Theme  = require("ui/Theme")

local OpsModal = {}

local TC = Theme.C
local floor = math.floor

local OPT_L   = { bold = false, alpha = 255 }
local OPT_LB  = { bold = true,  alpha = 255 }
local OPT_C   = { bold = false, alpha = 255 }
local OPT_CB  = { bold = true,  alpha = 255 }
local OPT_RB  = { bold = true,  alpha = 255 }

local COL_CHIP_BG  = { 244, 232, 206 }
local COL_TIER_ON  = { 252, 214, 128 }
local COL_TIER_OFF = { 246, 236, 216 }

local CHIP_LABELS = { "书目", "服务", "环境", "定价", "活动" }

local cache = {
    ver = -1,
    day = -1,
    coins = -1,
    multStr = "1.00x",
    multCol = TC.woodDk,
    intervalStr = "约8秒/客",
    chipVals = { "1.00x", "85%", "1.00x", "1.00x", "未开" },
    tierId = 2,
    tierTag = "原价 · 均衡",
    campId = nil,
    campStatus = "今日可办1场",
    campBtnTxt = { "¥40", "¥70", "¥120" },
    campBtnStyle = { "buy", "buy", "buy" },
}

local function SyncCache()
    local d = State.data
    local ver = State.version
    local day = d and d.day or 1
    local coins = d and d.coins or 0
    if cache.ver == ver and cache.day == day and cache.coins == coins then
        return cache
    end
    cache.ver = ver
    cache.day = day
    cache.coins = coins

    local ti = State.TrafficInfo()
    cache.multStr = ti.multStr
    if ti.totalMult >= 1.25 then
        cache.multCol = TC.greenDk
    elseif ti.totalMult <= 0.85 then
        cache.multCol = TC.wine
    else
        cache.multCol = TC.amberDk
    end
    cache.intervalStr = "约" .. string.format("%.1f", ti.interval) .. "秒/客"

    cache.chipVals[1] = ti.booksStr
    cache.chipVals[2] = ti.servStr
    cache.chipVals[3] = ti.decorStr
    cache.chipVals[4] = ti.priceStr
    cache.chipVals[5] = ti.campStr

    local td = State.PriceTierDef()
    cache.tierId = td.id
    cache.tierTag = td.tag

    local activeCamp = State.ActiveCampaign()
    cache.campId = activeCamp and activeCamp.id or nil
    cache.campStatus = activeCamp and ("进行中：" .. activeCamp.name) or "每日限1场"

    for i, cp in ipairs(Config.CAMPAIGNS) do
        if activeCamp then
            if activeCamp.id == cp.id then
                cache.campBtnTxt[i] = "进行中"
                cache.campBtnStyle[i] = "buy"
            else
                cache.campBtnTxt[i] = "已限额"
                cache.campBtnStyle[i] = "disabled"
            end
        else
            cache.campBtnTxt[i] = "¥" .. cp.cost
            cache.campBtnStyle[i] = (coins >= cp.cost) and "buy" or "disabled"
        end
    end
    return cache
end

function OpsModal.Draw(w, nvg, px, py, pw, ph, modalAlpha, Inset, Btn, AddHit)
    local cv = SyncCache()
    local x0 = px + 12
    local cw = pw - 24
    local y0 = py + 66

    -- 1) 顶部综合客流卡 + 五维小胶囊
    Inset(nvg, x0, y0, cw, 82)
    Pix.UiText(nvg, x0 + 12, y0 + 8, "综合客流", 13, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, x0 + 78, y0 + 6, cv.multStr, 17, cv.multCol, "left", OPT_LB)
    Pix.UiText(nvg, x0 + cw - 12, y0 + 10, cv.intervalStr, 11.5, TC.textSub, "right", OPT_RB)

    local chipGap = 5
    local chipW = floor((cw - 20 - chipGap * 4) / 5)
    local chipY = y0 + 34
    for i = 1, 5 do
        local cx = x0 + 10 + (i - 1) * (chipW + chipGap)
        Pix.RectF(nvg, cx, chipY, chipW, 38, COL_CHIP_BG, 235)
        Pix.UiText(nvg, cx + chipW * 0.5, chipY + 4, CHIP_LABELS[i], 10.5, TC.textSub, "center", OPT_C)
        Pix.UiText(nvg, cx + chipW * 0.5, chipY + 19, cv.chipVals[i], 11.5, TC.woodDk, "center", OPT_CB)
    end

    -- 2) 中部定价档位
    local yPrice = y0 + 90
    Inset(nvg, x0, yPrice, cw, 76)
    Pix.UiText(nvg, x0 + 12, yPrice + 8, "店内定价", 12.5, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, x0 + cw - 12, yPrice + 9, cv.tierTag, 11.5, TC.amberDk, "right", OPT_RB)

    local tGap = 6
    local tW = floor((cw - 20 - tGap * 2) / 3)
    local tY = yPrice + 31
    for i, pt in ipairs(Config.PRICE_TIERS) do
        local tx = x0 + 10 + (i - 1) * (tW + tGap)
        local active = (cv.tierId == pt.id)
        if nvgRoundedRect then
            nvgBeginPath(nvg); nvgRoundedRect(nvg, tx, tY, tW, 34, 8)
            nvgFillColor(nvg, Pix.rgba(active and COL_TIER_ON or COL_TIER_OFF, 248)); nvgFill(nvg)
            nvgStrokeWidth(nvg, active and 2.0 or 1.0)
            nvgStrokeColor(nvg, Pix.rgba(active and TC.amberDk or TC.creamEdge, 230)); nvgStroke(nvg)
        else
            Pix.RectF(nvg, tx, tY, tW, 34, active and COL_TIER_ON or COL_TIER_OFF, 248)
        end
        Pix.UiText(nvg, tx + tW * 0.5, tY + 9, pt.name, 12.5, active and TC.woodDk or TC.textDk, "center", active and OPT_CB or OPT_C)
        AddHit(w, "pricetier", pt.id, tx, tY, tW, 34)
    end

    -- 3) 底部每日推广活动
    local yCamp = yPrice + 84
    Inset(nvg, x0, yCamp, cw, 168)
    Pix.UiText(nvg, x0 + 12, yCamp + 8, "今日推广", 12.5, TC.woodDk, "left", OPT_LB)
    Pix.UiText(nvg, x0 + cw - 12, yCamp + 9, cv.campStatus, 11.5, cv.campId and TC.greenDk or TC.textSub, "right", OPT_RB)

    local rowY = yCamp + 31
    local rowH = 40
    local rowGap = 6
    for i, cp in ipairs(Config.CAMPAIGNS) do
        local ry = rowY + (i - 1) * (rowH + rowGap)
        Pix.RectF(nvg, x0 + 10, ry, cw - 20, rowH, COL_CHIP_BG, 225)
        Pix.UiText(nvg, x0 + 20, ry + 5, cp.name, 12.5, TC.textDk, "left", OPT_LB)
        Pix.UiText(nvg, x0 + 20, ry + 22, cp.tag, 11, TC.amberDk, "left", OPT_L)
        Btn(w, nvg, "campaign", i, x0 + cw - 92, ry + 5, 72, 30, cv.campBtnTxt[i], cv.campBtnStyle[i])
    end
end

function OpsModal.Click(kind, idx, hooks)
    if kind == "pricetier" then
        local ok, def = State.SetPriceTier(idx)
        if ok and def then
            Audio.Play("click", 0.7)
            hooks.toast("定价切换：" .. def.name)
            hooks.save()
        end
    elseif kind == "campaign" then
        local cp = Config.CAMPAIGNS[idx]
        if not cp then return end
        local ok, res = State.StartCampaign(cp.id)
        if ok then
            Audio.Play("order", 0.85)
            hooks.toast("开启" .. cp.name .. " · " .. cp.tag)
            hooks.save()
        else
            hooks.toast(res or "无法举办")
        end
    end
end

return OpsModal
