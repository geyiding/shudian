-- ============================================================================
-- 离线预览：把关键画面的 NanoVG 绘制指令录成文本，交给 art/render_preview.py 栅格化成 PNG
--   不是真机验收，只是美术定调时的「看图」工具：场景 / 果汁机 / 顾客 / 开盒特效 / 各弹窗
-- 运行（仓库根目录）：
--   lua5.4 tests/preview.lua && python3 art/render_preview.py
-- 输出：build/preview/*.cmd（指令） → build/preview/*.png（2 倍图）
-- ============================================================================

local H = dofile("tests/harness.lua")
local State, World, Map, Hud, Config = H.State, H.World, H.Map, H.Hud, H.Config
local Step, RenderAll, Bot, ClickModal = H.Step, H.RenderAll, H.Bot, H.ClickModal
local scene, modal, boxfx = H.scene, H.modal, H.boxfx
math.randomseed(7)

local OUT = "build/preview/"
os.execute("mkdir -p " .. OUT)

-- ---------------- 录制：包一层全局 nvg 函数 ----------------
local rec = nil
local function C(c) return string.format("%d %d %d %d", c[1], c[2], c[3], c[4]) end
local function W(line) if rec then rec[#rec + 1] = line end end

local wrap = {
    nvgBeginPath = function() W("B") end,
    nvgRect = function(_, x, y, w, h) W(string.format("R %g %g %g %g", x, y, w, h)) end,
    nvgMoveTo = function(_, x, y) W(string.format("M %g %g", x, y)) end,
    nvgLineTo = function(_, x, y) W(string.format("L %g %g", x, y)) end,
    nvgClosePath = function() W("Z") end,
    nvgCircle = function(_, x, y, r) W(string.format("C %g %g %g", x, y, r)) end,
    nvgFillColor = function(_, c) W("FC " .. C(c)) end,
    nvgFillPaint = function(_, p)
        if p.kind == "R" then
            W(string.format("FPR %g %g %g %g %s %s", p[1], p[2], p[3], p[4], C(p[5]), C(p[6])))
        elseif p.kind == "L" then
            W(string.format("FPL %g %g %g %g %s %s", p[1], p[2], p[3], p[4], C(p[5]), C(p[6])))
        end
    end,
    nvgFill = function() W("F") end,
    nvgGlobalCompositeOperation = function(_, op) W("OP " .. op) end,
    nvgGlobalAlpha = function(_, a) W(string.format("GA %g", a)) end,
    nvgSave = function() W("SV") end,
    nvgRestore = function() W("RS") end,
    nvgFontSize = function(_, s) W("FS " .. s) end,
    nvgTextAlign = function(_, a) W("TA " .. a) end,
    nvgText = function(_, x, y, s) W(string.format("T %g %g %s", x, y, s)) end,
}
for name, fn in pairs(wrap) do
    local orig = _G[name]
    _G[name] = function(...)
        orig(...)
        fn(...)
    end
end
local origR, origL = nvgRadialGradient, nvgLinearGradient
nvgRadialGradient = function(vg, cx, cy, r1, r2, c1, c2)
    origR(vg, cx, cy, r1, r2, c1, c2)
    return { kind = "R", cx, cy, r1, r2, c1, c2 }
end
nvgLinearGradient = function(vg, x1, y1, x2, y2, c1, c2)
    origL(vg, x1, y1, x2, y2, c1, c2)
    return { kind = "L", x1, y1, x2, y2, c1, c2 }
end

local shots = {}
local function Shot(name, onlyWidget)
    rec = {}
    if onlyWidget then onlyWidget:Render(H.vg) else RenderAll(name, true) end
    local f = assert(io.open(OUT .. name .. ".cmd", "w"))
    f:write(string.format("SIZE %d %d\n", H.SW, H.SH))
    f:write(table.concat(rec, "\n"))
    f:close()
    rec = nil
    shots[#shots + 1] = name
    print("[preview] " .. name)
end

local function RunBot(seconds)
    for f = 1, math.floor(seconds * 60) do
        H.updateFn("Update", H.ev)
        if f % 15 == 0 then Bot() end
    end
end

-- ---------------- 画面 ----------------
-- 1 上午营业：多加几本好书让书虫也有得挑
for t = 1, 8 do State.InvAdd(State.MakeKey(t + 4, (t % 3) + 3), 1) end
State.data.upgrades.seat = 2
State.data.upgrades.shelf = 2
RunBot(28)
Shot("01_morning")

-- 2 午后忙碌：果汁机工作中 + 排队 + 座位上看书
RunBot(40)
for _ = 1, 5 do World.Spawn() end
RunBot(6)
local p = World.player
-- 把店主放到果汁机前，造一单正在榨的葡萄汁
State.data.upgrades.menu = 2
p.moving, p.path = false, nil
p.c, p.r = Map.bar.staff[1], Map.bar.staff[2]
p.x, p.y = p.c + 0.5, p.r + 0.5
p.carry = nil
World.brewDrink = 4
World.brewT, World.brewNeed = 1.9, 2.8
Shot("02_afternoon_juicer")

-- 3 出杯瞬间（叮！）
World.brewDrink = nil
World.dingT = 0.15
World.Emit("ding", Map.bar.c + 1.45, Map.bar.r - 0.7, 4)
scene:Tick(0.15)
p.carry = 4
Shot("03_juice_ding")
p.carry = nil

-- 4 傍晚亮灯
State.data.dayTime = Config.DAY_LENGTH * 0.86
RunBot(4)
Shot("04_dusk_lamps")

-- 5 开盲盒：蓄力（签名在里面 → 金色）
local results = {
    { key = State.MakeKey(3, 3), isNew = false },
    { key = State.MakeKey(9, 4), isNew = true },
    { key = State.MakeKey(12, 5), isNew = true },
}
boxfx:Play(3, results)
Step(1.25)
Shot("05_box_charge", boxfx)
-- 6 爆开
Step(0.4)
Shot("06_box_burst", boxfx)
-- 7 精装翻开 + 签名翻牌前颤抖漏光
while not boxfx.cards[2].revealed do Step(1 / 30) end
Step(0.15)
Shot("07_box_hardcover", boxfx)
-- 8 签名揭晓
while not boxfx.cards[3].revealed do Step(1 / 30) end
Step(0.35)
Shot("08_box_signed", boxfx)
-- 9 结束（按钮）
while not boxfx.done do Step(1 / 30) end
Step(0.6)
Shot("09_box_done", boxfx)
boxfx:Close()

-- 10 盗版开盒结果（反差）
boxfx:Play(1, { { key = "4:1", isNew = true }, { key = "6:2", isNew = false }, { key = "7:1", isNew = false } })
while not boxfx.done do Step(1 / 30) end
Step(0.1)
Shot("10_box_pirate", boxfx)
boxfx:Close()

-- 11~14 弹窗
State.data.coins = 320
Hud.OpenShop()
ClickModal("cell", 2)
Shot("11_shop")
Hud.CloseModal()
Hud.OpenShelf(2)
Shot("12_shelf")
Hud.CloseModal()
Hud.OpenUpgrade()
Shot("13_upgrade")
Hud.CloseModal()
-- 打烊结算
State.data.dayTime = Config.DAY_LENGTH
for _ = 1, 60 * 40 do
    H.updateFn("Update", H.ev)
    if World.phase == "closed" then break end
end
Step(0.5)
Shot("14_summary")

local f = assert(io.open(OUT .. "list.txt", "w"))
f:write(table.concat(shots, "\n"))
f:close()
print("[preview] 共 " .. #shots .. " 张")
