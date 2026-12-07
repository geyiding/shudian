-- ============================================================================
-- 拾页书店 · 像素风书店经营 Demo
--   开盲盒进书 → 上架 → 顾客买书 / 借书 / 坐下看书点果汁 → 收钱 → 再开盲盒、升级店面
--   场景：2D 俯视书店（10×14 格），点地面走路，靠近收银台/果汁机/顾客自动干活
--   像素风：UI 基准像素 = 美术像素（整数倍放大），场景 1 世界像素 = 4 基准像素
-- ============================================================================

local UI = require("urhox-libs/UI")
local Config = require("game/Config")
local State = require("game/State")
local World = require("game/World")
local Save = require("game/Save")
local Audio = require("game/Audio")
local Pix = require("render/Pix")
local SceneView = require("render/SceneView")
local Hud = require("ui/Hud")

local CONFIG = {
    Title = "拾页书店",
    DesignWidth = 360,
    DesignHeight = 640,
}

local pixScale_ = 3
---@type Widget|nil
local scene_ = nil

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    graphics.windowTitle = CONFIG.Title
    ApplyPortraitOrientation()

    pixScale_ = ComputePixelScale()
    print("[main] 屏幕 " .. graphics:GetWidth() .. "x" .. graphics:GetHeight() .. "，像素倍数 " .. pixScale_)

    UI.Init({
        theme = "default-dark",
        fonts = {
            { family = "sans", weights = { normal = "Fonts/MiSans-Regular.ttf", bold = "Fonts/MiSans-Bold.ttf" } },
            { family = "pixel", weights = { normal = "Fonts/FusionPixel12.ttf" } },
        },
        scale = function() return pixScale_ end,
    })

    local face = "pixel"
    local uiNormal, uiBold = "sans", "sans"
    if UI.Theme and UI.Theme.FontFace then
        local ok, f = pcall(UI.Theme.FontFace, "pixel", "normal")
        if ok and f then face = f end
        local okN, fn = pcall(UI.Theme.FontFace, "sans", "normal")
        if okN and fn then uiNormal = fn end
        local okB, fb = pcall(UI.Theme.FontFace, "sans", "bold")
        if okB and fb then uiBold = fb end
    end
    Pix.SetFont(face)
    if Pix.SetUiFonts then Pix.SetUiFonts(uiNormal, uiBold) end

    math.randomseed(os.time())
    -- 读档完成前先放一份占位数据，保证场景/HUD 可以渲染（读档未决时不会写盘）
    if not State.data then State.Load(nil) end

    World.Init({
        onOpenShelf = function(i) Hud.OpenShelf(i) end,
        onOpenCabinet = function(i) Hud.OpenCabinet(i) end,
        onOpenTrophy = function(i) Hud.OpenTrophy(i) end,
        onOpenMerch = function(i) Hud.OpenMerch(i) end,
        onOpenSalon = function() Hud.OpenSalon() end,
        onOpenOps = function() Hud.OpenUpgrade(4) end,
        onOpenCustomer = function(cust) Hud.OpenCustomer(cust) end,
        onDayEnd = function(report)
            Save.SubmitDailyRevenue(State.TodayRevenue(), State.data.bestRev)
            Hud.ShowDayBanner(report)
            Hud.SaveNow(true)
        end,
        onToast = function(msg) Hud.Toast(msg) end,
        onSfx = function(name, gain) Audio.Play(name, gain, 0.04) end,
        onUnlockZone = function(zid) Hud.OpenZone(zid) end,
    })

    scene_ = SceneView { flexGrow = 1, flexBasis = 0, width = "100%" }
    Hud.onZoneUnlocked = function(zid)
        if scene_ and scene_.PlayZoneUnlock then scene_:PlayZoneUnlock(zid) end
    end
    UI.SetRoot(Hud.Build(scene_))

    -- 读档：本地 + 云端领先对比；无本地档且云读取失败时由 Hud 弹窗处理
    Save.Boot({
        onLoaded = function(source, offCoins, offSec)
            Audio.SyncPrefs(Save.prefs)
            Hud.ResetOverlays()
            World.Reset()
            Save.ResolveSelfNickname(function(nk)
                if nk and nk ~= "" then State.SetTapNickname(nk) end
            end)
            if State.data.dayTime >= Config.DAY_LENGTH then
                World.phase = "night"
                World.nightT = 0
            end
            if (offCoins or 0) > 0 then
                Hud.OpenWelcome(offCoins, offSec)
            elseif source == "new" then
                Hud.Toast("欢迎来到拾页书店")
            end
        end,
        onCloudFail = function() Hud.OpenCloudFail() end,
        onToast = function(msg) Hud.Toast(msg) end,
    })
    Audio.Init(Save.prefs)

    SubscribeToEvent("Update", "HandleUpdate")
    -- 切后台：立即存本地（云端在允许时一起存）；不支持该事件的平台不会触发
    SubscribeToEvent("InputFocus", "HandleInputFocus")
    print("[main] === " .. CONFIG.Title .. " 已启动 ===")
end

function Stop()
    if Save.status == "ready" then Save.SaveLocal(World.InFlightBooks()) end
    Audio.Stop()
    UI.Shutdown()
end

function HandleUpdate(eventType, eventData)
    -- 切后台回来时单帧 dt 可能很大，钳制住
    local dt = math.min(eventData["TimeStep"]:GetFloat(), Config.DT_MAX)
    Hud.Tick(dt)
    if Hud._v22 and Hud._v22.Outing and Hud._v22.Outing.Tick then
        Hud._v22.Outing.Tick(dt)
    end
    World.Update(dt)
    if scene_ then scene_:Tick(dt) end
    Save.Update(dt, not World.paused, World.InFlightBooks)
end

function HandleInputFocus(eventType, eventData)
    local focus = true
    if eventData and eventData["Focus"] then focus = eventData["Focus"]:GetBool() end
    if not focus and Save.status == "ready" then
        print("[main] 切后台，保存")
        Hud.SaveNow(true)
    end
end

-- ============================================================================
-- 初始化
-- ============================================================================

--- 整数像素倍数：保证 360 美术像素宽能放下，横屏时再用高度限制
function ComputePixelScale()
    local w, h = graphics:GetWidth(), graphics:GetHeight()
    local k = math.floor(math.min(w / CONFIG.DesignWidth, h / CONFIG.DesignHeight))
    return math.max(1, k)
end

--- 手机端锁定竖屏；桌面 / WASM 不支持时忽略
function ApplyPortraitOrientation()
    if not common or not common.setDeviceOrientation then
        return
    end
    common.setDeviceOrientation({
        value = "portrait",
        onSuccess = function()
            print("[main] portrait orientation accepted")
        end,
        onError = function(err)
            print("[main] portrait orientation unsupported: " .. tostring(err and err.errMsg))
        end,
    })
end
