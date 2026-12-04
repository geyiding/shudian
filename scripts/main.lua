-- ============================================================================
-- 书店模拟器 (Bookstore Simulator)
-- 空项目入口：竖屏 UI 已就绪，等待填充玩法
-- ============================================================================

local UI = require("urhox-libs/UI")

local CONFIG = {
    Title = "书店模拟器",
    Subtitle = "项目已就绪",
}

local uiRoot_ = nil

function Start()
    graphics.windowTitle = CONFIG.Title

    UI.Init({
        theme = "default-dark",
        scale = UI.Scale.DEFAULT,
    })

    uiRoot_ = UI.Panel {
        id = "gameRoot",
        width = "100%",
        height = "100%",
        backgroundColor = { 18, 20, 26, 255 },
        justifyContent = "center",
        alignItems = "center",
        children = {
            UI.Label {
                text = CONFIG.Title,
                fontSize = 26,
                fontWeight = "bold",
                fontColor = { 255, 255, 255, 255 },
            },
            UI.Label {
                text = CONFIG.Subtitle,
                fontSize = 14,
                fontColor = { 130, 140, 160, 255 },
                marginTop = 8,
            },
        },
    }

    UI.SetRoot(uiRoot_)

    print("=== " .. CONFIG.Title .. " 已启动 ===")
end

function Stop()
    UI.Shutdown()
    uiRoot_ = nil
end
