-- ============================================================================
-- Sprites.lua  程序化像素精灵（不依赖贴图）
--   人物：8×11 字符画，前/后/侧三向 × 2 帧走路 + 坐姿，按调色板槽位换色
--   书封：16×16，品质决定质感（盗版发灰歪标签 / 二手磨角污渍 / 平装干净 / 精装金角 / 签名金框+签名+闪光）
--   盲盒：16×16，三档配色 + 丝带 + 问号；果汁杯、水果、界面图标 12×12
--   所有函数参数 (nvg, x, y, s)：x,y 为左上角基准像素，s 为 1 个美术像素 = s 个基准像素
-- ============================================================================

local Pix = require("render/Pix")
local Art = require("render/Art")
local Config = require("game/Config")
local State = require("game/State")

local Sprites = {}
local C = Pix.C
local floor, sin = math.floor, math.sin

local BOX_ART = { "box_1", "box_2", "box_3" }
local COVER_ART = {}
for i = 1, #Config.TITLES do
    COVER_ART[i] = string.format("cover_%02d", i)
end
Sprites.BOX_ART = BOX_ART
Sprites.COVER_ART = COVER_ART

-- 绘制上下文（减少参数传递）
local nv, OX, OY, S = nil, 0, 0, 1
local function Begin(nvg, x, y, s)
    nv, OX, OY, S = nvg, floor(x + 0.5), floor(y + 0.5), s
end
local function R(x, y, w, h, c, a)
    Pix.Rect(nv, OX + x * S, OY + y * S, w * S, h * S, c, a)
end
Sprites.Begin, Sprites.R = Begin, R

-- ---------------------------------------------------------------- 字符画编译
-- 每个字母一组横向 run（x, y, w），绘制时同色合并成一个 path 只 fill 一次
function Sprites.Compile(rows)
    local w = #rows[1]
    local groups, order = {}, {}
    for y, row in ipairs(rows) do
        assert(#row == w, "精灵行宽不一致: " .. row)
        local x = 1
        while x <= w do
            local ch = row:sub(x, x)
            if ch ~= "." then
                local x2 = x
                while x2 < w and row:sub(x2 + 1, x2 + 1) == ch do x2 = x2 + 1 end
                local g = groups[ch]
                if not g then
                    g = {}
                    groups[ch] = g
                    order[#order + 1] = ch
                end
                g[#g + 1] = x - 1
                g[#g + 1] = y - 1
                g[#g + 1] = x2 - x + 1
                x = x2 + 1
            else
                x = x + 1
            end
        end
    end
    return { w = w, h = #rows, groups = groups, order = order }
end

-- pal: 字母 → 颜色表；mirror 水平翻转；maxRow 只画前 N 行（坐姿）
function Sprites.DrawSprite(nvg, spr, x, y, s, pal, mirror, maxRow, alpha)
    x, y = floor(x + 0.5), floor(y + 0.5)
    for _, ch in ipairs(spr.order) do
        local col = pal[ch]
        if col then
            local g = spr.groups[ch]
            local any = false
            nvgBeginPath(nvg)
            for k = 1, #g, 3 do
                local rx, ry, rw = g[k], g[k + 1], g[k + 2]
                if not maxRow or ry < maxRow then
                    if mirror then rx = spr.w - rx - rw end
                    nvgRect(nvg, x + rx * s, y + ry * s, rw * s, s)
                    any = true
                end
            end
            if any then
                nvgFillColor(nvg, Pix.rgba(col, alpha))
                nvgFill(nvg)
            end
        end
    end
end

-- ---------------------------------------------------------------- 人物（16×22 ×2 像素密度）
-- k 墨棕描边  H 头发高光  h 头发  s 皮肤  e 眼睛
-- c 衣服  S 衣服暗边  a 围裙  C 围裙口袋/高光  p 裤子  P 裤子暗边  f 鞋
local CH = {}
CH.frontA = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhsssssshhk..",
    "..khssessseshk..",
    "..khssessseshk..",
    "..kssssssssssk..",
    "...kssssssssk...",
    "....kkkkkkkk....",
    "...kkccCCcckk...",
    "..kcSccccccSck..",
    "..ksckaaaakcsk..",
    ".ksskaaaaaakssk.",
    ".ksskCaaaaCkssk.",
    "..kkkaaaaaakkk..",
    "...kSccccccSk...",
    "...kkppppppkk...",
    "...kppk..kppk...",
    "...kPPk..kPPk...",
    "..kfffk..kfffk..",
    "..kkkkk..kkkkk..",
})
CH.frontB = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhsssssshhk..",
    "..khssessseshk..",
    "..khssessseshk..",
    "..kssssssssssk..",
    "...kssssssssk...",
    "....kkkkkkkk....",
    "...kkccCCcckk...",
    "..kcSccccccSck..",
    "..ksckaaaakcsk..",
    ".ksskaaaaaakssk.",
    ".ksskCaaaaCkssk.",
    "..kkkaaaaaakkk..",
    "...kSccccccSk...",
    "...kkppppppkk...",
    "....kppppppk....",
    "....kPPkkPPk....",
    "...kffk..kffk...",
    "...kkk....kkk...",
})
CH.backA = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "...khhhhhhhhk...",
    "....kkkkkkkk....",
    "...kkcccccckk...",
    "..kcSccccccSck..",
    "..ksccccccccsk..",
    ".kssccccccccssk.",
    ".kssccccccccssk.",
    "..kkkcccccckkk..",
    "...kSccccccSk...",
    "...kkppppppkk...",
    "...kppk..kppk...",
    "...kPPk..kPPk...",
    "..kfffk..kfffk..",
    "..kkkkk..kkkkk..",
})
CH.backB = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "..khhhhhhhhhhk..",
    "...khhhhhhhhk...",
    "....kkkkkkkk....",
    "...kkcccccckk...",
    "..kcSccccccSck..",
    "..ksccccccccsk..",
    ".kssccccccccssk.",
    ".kssccccccccssk.",
    "..kkkcccccckkk..",
    "...kSccccccSk...",
    "...kkppppppkk...",
    "....kppppppk....",
    "....kPPkkPPk....",
    "...kffk..kffk...",
    "...kkk....kkk...",
})
CH.sideA = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhsssssk..",
    "..khhhhssssesk..",
    "..khhhhssssesk..",
    "..khhhsssssssk..",
    "...khhssssssk...",
    "....kssssssk....",
    "....kkkkkkkk....",
    "....kkcccckk....",
    "...kcSccaacck...",
    "...kcccaaaack...",
    "...kcsssaCCck...",
    "...kccssaaaak...",
    "....kSccccSk....",
    "....kkppppkk....",
    "...kppk..kppk...",
    "..kPPk....kPPk..",
    "..kffk....kffk..",
    ".kfffk....kfffk.",
    ".kkkk......kkkk.",
})
CH.sideB = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhsssssk..",
    "..khhhhssssesk..",
    "..khhhhssssesk..",
    "..khhhsssssssk..",
    "...khhssssssk...",
    "....kssssssk....",
    "....kkkkkkkk....",
    "....kkcccckk....",
    "...kcSccaacck...",
    "...kcccaaaack...",
    "...kcsssaCCck...",
    "...kccssaaaak...",
    "....kSccccSk....",
    "....kkppppkk....",
    ".....kppppk.....",
    ".....kPPppk.....",
    ".....kffPPk.....",
    ".....kffffk.....",
    "......kkkk......",
})
CH.sitSide = Sprites.Compile({
    ".....kkkkkk.....",
    "...kkHHHHhhkk...",
    "..kHHhhhhhhhhk..",
    "..khhhhhsssssk..",
    "..khhhhssssesk..",
    "..khhhhssssesk..",
    "..khhhsssssssk..",
    "...khhssssssk...",
    "....kssssssk....",
    "....kkkkkkkk....",
    "....kkcccckk....",
    "...kcSccaacck...",
    "...kcccaaaack...",
    "...kcsssaCCck...",
    "...kccssaaaak...",
    "....kcppppppkk..",
    "....kcppppppPPk.",
    ".....kkkkkkkkffk",
    "............kffk",
    "............kkkk",
})
Sprites.CH = CH
Sprites.CHAR_W, Sprites.CHAR_H = 16, 22

-- 统一的眼睛 / 鞋颜色
local EYE, SHOE = { 40, 30, 30 }, { 60, 44, 40 }

local function MakePal(pal)
    if not pal._ready then
        pal.k = pal.k or C.ink
        pal.e = pal.e or EYE
        pal.f = pal.f or SHOE
        pal.H = pal.H or Pix.Mix(pal.h, C.white, 0.35)
        pal.S = pal.S or Pix.Shade(pal.c, 0.72)
        pal.C = pal.C or Pix.Mix(pal.a or pal.c, C.white, 0.32)
        pal.P = pal.P or Pix.Shade(pal.p, 0.72)
        pal._ready = true
    end
    return pal
end
Sprites.MakePal = MakePal

-- pal 需含 h s c a p；dir: up/down/left/right；frame 0/1
function Sprites.Char(nvg, x, y, s, pal, dir, frame, sitting, alpha)
    MakePal(pal)
    local spr, mirror = nil, false
    if sitting then
        spr, mirror = CH.sitSide, (dir == "left")
    elseif dir == "up" then
        spr = frame == 1 and CH.backB or CH.backA
    elseif dir == "left" or dir == "right" then
        spr = frame == 1 and CH.sideB or CH.sideA
        mirror = (dir == "left")
    else
        spr = frame == 1 and CH.frontB or CH.frontA
    end
    Sprites.DrawSprite(nvg, spr, x, y, s, pal, mirror, nil, alpha)
end

-- ---------------------------------------------------------------- 书封（16×16）
-- 预计算每个类别 × 品质的配色，渲染时不新建表
local bookPal = {}
for g, genre in ipairs(Config.GENRES) do
    bookPal[g] = {}
    for q = 1, #Config.QUALITIES do
        local base = genre.color
        if q == 1 then
            base = Pix.Mix(base, { 140, 136, 130 }, 0.6)
        elseif q == 2 then
            base = Pix.Mix(base, C.paperLo, 0.35)
        end
        bookPal[g][q] = {
            base = base,
            dark = Pix.Shade(base, 0.68),
            light = Pix.Mix(base, C.white, 0.35),
        }
    end
end

-- key: "书目:品质"；t: 动画时间（签名版闪光）
function Sprites.Book(nvg, x, y, s, key, t)
    local title, quality = State.BookInfo(key)
    if not title then return end
    local q = quality.id
    local p = bookPal[title.genre][q]
    Begin(nvg, x, y, s)
    -- 阴影 + 书页厚度
    R(2, 15, 13, 1, C.ink, 70)
    R(3, 2, 12, 13, C.ink)
    R(4, 3, 10, 11, C.cream)
    R(4, 13, 10, 1, C.paperDk)
    -- 封面
    R(1, 1, 13, 13, C.ink)
    R(2, 1, 11, 12, p.base)
    R(2, 1, 2, 12, p.dark)
    R(4, 1, 9, 1, p.light)
    -- 书名标签
    local lx = (q == 1) and 5 or 6
    R(lx, 3, 6, 4, C.cream)
    R(lx + 1, 4, 4, 1, C.textDk)
    R(lx + 1, 5, 3, 1, C.paperLo)
    if q == 1 then
        -- 盗版：歪标签 + 污点 + 订书钉
        R(lx + 5, 2, 1, 1, C.cream)
        R(9, 10, 3, 1, C.ink, 90)
        R(6, 11, 1, 1, C.ink, 90)
        R(2, 4, 1, 1, C.metal)
        R(2, 9, 1, 1, C.metal)
    elseif q == 2 then
        -- 二手：磨角 + 咖啡渍
        R(12, 1, 1, 1, C.paperLo)
        R(12, 12, 1, 1, C.paperLo)
        R(8, 9, 3, 1, p.dark, 150)
        R(7, 10, 1, 1, p.dark, 150)
        R(11, 10, 1, 1, p.dark, 150)
        R(8, 11, 3, 1, p.dark, 150)
    elseif q == 3 then
        R(7, 9, 3, 2, p.light)
    else
        -- 精装：书脊金箍 + 金角
        R(2, 3, 2, 1, C.gold)
        R(2, 10, 2, 1, C.gold)
        R(4, 2, 1, 1, C.gold)
        R(12, 2, 1, 1, C.gold)
        R(4, 12, 1, 1, C.gold)
        R(12, 12, 1, 1, C.gold)
        R(7, 9, 3, 2, C.gold)
        if q == 5 then
            -- 签名版：金框 + 手写签名 + 闪光
            R(4, 2, 9, 1, C.gold)
            R(4, 12, 9, 1, C.gold)
            R(4, 2, 1, 11, C.gold)
            R(12, 2, 1, 11, C.gold)
            R(5, 11, 1, 1, C.white)
            R(6, 10, 1, 1, C.white)
            R(7, 11, 1, 1, C.white)
            R(8, 10, 2, 1, C.white)
            R(10, 9, 1, 1, C.white)
            local tw = floor((t or 0) * 3) % 4
            if tw < 2 then
                R(13, 0, 1, 3, C.goldHi)
                R(12, 1, 3, 1, C.goldHi)
            end
        end
    end
end

-- ---------------------------------------------------------------- 封面（3:4 贴图 + 品质叠加；缺图回退 Sprites.Book）
function Sprites.Cover(nvg, key, x, y, w, h, t)
    local title, quality = State.BookInfo(key)
    if not title then return end
    local name = COVER_ART[title.id]
    if name and Art.Draw(nvg, name, x, y, w, h) then
        local q = quality.id
        local k = w / 72
        if q == 1 then
            Art.Draw(nvg, name, x + 2 * k, y + 1 * k, w, h, 0.3)
            Pix.RectF(nvg, x, y, w, h, C.ink, 70)
            Art.Draw(nvg, "decal_staple", x + 3 * k, y + 18 * k, 6 * k, 12 * k)
            Art.Draw(nvg, "decal_staple", x + 3 * k, y + 62 * k, 6 * k, 12 * k)
        elseif q == 2 then
            Pix.RectF(nvg, x, y, w, h, C.amberDk, 36)
            Art.Draw(nvg, "decal_coffee", x + 42 * k, y + 60 * k, 24 * k, 24 * k, 0.75)
            Art.Draw(nvg, "decal_dogear", x + 56 * k, y, 16 * k, 16 * k)
            Art.Draw(nvg, "decal_tape", x - 4 * k, y + 6 * k, 28 * k, 10 * k)
        elseif q == 4 or q == 5 then
            Art.Draw(nvg, "decal_corner", x, y, 14 * k, 14 * k)
            Art.Draw(nvg, "decal_corner", x + 58 * k, y, 14 * k, 14 * k, 1, true, false)
            Art.Draw(nvg, "decal_corner", x, y + 82 * k, 14 * k, 14 * k, 1, false, true)
            Art.Draw(nvg, "decal_corner", x + 58 * k, y + 82 * k, 14 * k, 14 * k, 1, true, true)
            if q == 5 then
                Art.Draw(nvg, "decal_seal", x + 48 * k, y + 72 * k, 22 * k, 22 * k)
            end
        end
        return
    end
    local s = math.max(1, floor(math.min(w, h) / 16))
    local bx = x + floor((w - 16 * s) / 2)
    local by = y + floor((h - 16 * s) / 2)
    Sprites.Book(nvg, bx, by, s, key, t)
end

-- ---------------------------------------------------------------- 盲盒（16×16）
local boxPal = {}
for i, b in ipairs(Config.BOXES) do
    boxPal[i] = {
        base = b.color,
        dark = Pix.Shade(b.color, 0.7),
        light = Pix.Mix(b.color, C.white, 0.3),
        ribbon = (i == 1) and C.cream or ((i == 2) and C.gold or C.goldHi),
    }
end

-- lid: 盖子上移的美术像素（开箱时飞起）
function Sprites.Box(nvg, x, y, s, boxId, t, lid)
    local artName = BOX_ART[boxId] or BOX_ART[1]
    local meta = Art.Meta(artName)
    if meta then
        local dw, dh = 16 * s, 16 * s
        local ok
        if lid and lid > 0 then
            local lr = meta.lid or 96
            local bh = meta.h - lr
            local bodyY = y + lr / meta.h * dh
            local bodyH = bh / meta.h * dh
            local lidH = lr / meta.h * dh
            ok = Art.Sub(nvg, artName, 0, lr, meta.w, bh, x, bodyY, dw, bodyH)
            if ok then
                Art.Sub(nvg, artName, 0, 0, meta.w, lr, x, y - lid * s, dw, lidH)
            end
        else
            ok = Art.Draw(nvg, artName, x, y, dw, dh)
        end
        if ok then
            if boxId == 3 and t and floor(t * 4) % 3 == 0 then
                Begin(nvg, x, y, s)
                local ly = 2 - (lid or 0)
                R(14, ly - 1, 1, 1, C.white)
                R(1, 9, 1, 1, C.white)
            end
            return
        end
    end
    local p = boxPal[boxId] or boxPal[1]
    Begin(nvg, x, y, s)
    R(1, 14, 14, 2, C.ink, 70)
    -- 箱体
    R(1, 6, 14, 9, C.ink)
    R(2, 6, 12, 8, p.base)
    R(10, 6, 4, 8, p.dark)
    R(7, 6, 2, 8, p.ribbon)
    -- 问号
    R(3, 8, 3, 1, C.cream)
    R(5, 9, 1, 1, C.cream)
    R(4, 10, 1, 1, C.cream)
    R(4, 12, 1, 1, C.cream)
    -- 盖子
    local ly = 2 - (lid or 0)
    R(0, ly, 16, 5, C.ink)
    R(1, ly + 1, 14, 3, p.light)
    R(1, ly + 3, 14, 1, p.base)
    R(7, ly + 1, 2, 3, p.ribbon)
    -- 蝴蝶结
    R(4, ly - 2, 3, 2, p.ribbon)
    R(9, ly - 2, 3, 2, p.ribbon)
    R(7, ly - 1, 2, 1, p.ribbon)
    R(4, ly - 2, 1, 1, C.ink)
    R(11, ly - 2, 1, 1, C.ink)
    if boxId == 3 and t and floor(t * 4) % 3 == 0 then
        R(14, ly - 1, 1, 1, C.white)
        R(1, 9, 1, 1, C.white)
    end
end

-- ---------------------------------------------------------------- 果汁 / 水果（×2 像素密度）
-- 12×16 玻璃杯 + 弯吸管 + 冰块 + 高光；fill 0~1
function Sprites.Cup(nvg, x, y, s, juice, fill)
    Begin(nvg, x, y, s)
    -- 吸管（弯向左上）
    R(8, 0, 2, 5, C.red)
    R(6, 0, 2, 2, C.red)
    R(7, 1, 1, 1, C.white, 140)
    -- 杯壁与底（1px 深棕描边）
    R(1, 4, 10, 12, C.ink)
    R(0, 4, 12, 2, C.ink)
    R(2, 5, 8, 9, C.glass)
    R(1, 5, 10, 1, C.white, 170)
    local h = floor(9 * math.max(0, math.min(1, fill or 1)) + 0.5)
    if h > 0 then
        R(2, 14 - h, 8, h, juice)
        R(2, 14 - h, 8, 1, C.white, 110)
        if h >= 4 then
            R(3, 15 - h, 2, 2, C.white, 140)
            R(6, 16 - h, 2, 2, C.white, 120)
        end
    end
    -- 玻璃反光条
    R(3, 6, 1, 6, C.white, 170)
    R(3, 13, 6, 1, C.ink, 50)
end

-- 8×8 水果；drink = Config.DRINKS 项
function Sprites.Fruit(nvg, x, y, s, drink)
    Begin(nvg, x, y, s)
    local f, hi = drink.fruit, drink.fruitHi
    if drink.id == 3 then
        -- 西瓜瓣：深绿皮 + 浅绿纹 + 红瓤 + 黑籽
        R(0, 5, 8, 2, C.ink)
        R(1, 6, 6, 1, C.greenDk)
        R(1, 5, 6, 1, f)
        R(1, 2, 6, 3, hi)
        R(2, 1, 4, 1, hi)
        R(2, 3, 1, 1, C.ink)
        R(5, 3, 1, 1, C.ink)
        R(4, 4, 1, 1, C.ink)
    elseif drink.id == 4 then
        -- 葡萄串：果蒂 + 晶莹果粒 + 高光
        R(3, 0, 2, 1, C.green)
        R(1, 1, 3, 3, f)
        R(4, 1, 3, 3, f)
        R(2, 3, 4, 3, f)
        R(3, 5, 2, 3, f)
        R(1, 1, 1, 1, hi)
        R(4, 1, 1, 1, hi)
        R(2, 4, 1, 1, hi)
    else
        -- 柠檬 / 橙子：1px 深描边 + 饱满果身 + 高光 + 小叶
        R(2, 1, 4, 6, C.ink)
        R(1, 2, 6, 4, C.ink)
        R(2, 2, 4, 4, f)
        R(2, 2, 2, 2, hi)
        R(4, 0, 2, 2, C.green)
    end
end

-- ---------------------------------------------------------------- 图标（12×12）
local ICON = {}
local HEART_HI, UP_HI = { 255, 170, 160 }, { 190, 240, 170 }

ICON.coin = function()
    R(3, 1, 6, 10, C.ink)
    R(2, 2, 8, 8, C.ink)
    R(1, 3, 10, 6, C.ink)
    R(3, 2, 6, 8, C.gold)
    R(2, 3, 8, 6, C.gold)
    R(4, 3, 2, 1, C.goldHi)
    R(3, 4, 1, 2, C.goldHi)
    R(8, 6, 1, 2, C.amberDk)
    R(5, 8, 3, 1, C.amberDk)
    R(5, 4, 2, 4, C.amberDk)
end

ICON.heart = function()
    R(1, 2, 4, 5, C.ink)
    R(7, 2, 4, 5, C.ink)
    R(2, 1, 3, 1, C.ink)
    R(7, 1, 3, 1, C.ink)
    R(2, 7, 8, 2, C.ink)
    R(4, 9, 4, 1, C.ink)
    R(5, 10, 2, 1, C.ink)
    R(2, 2, 3, 5, C.red)
    R(7, 2, 3, 5, C.red)
    R(5, 3, 2, 5, C.red)
    R(3, 7, 6, 1, C.red)
    R(4, 8, 4, 1, C.red)
    R(5, 9, 2, 1, C.red)
    R(3, 3, 1, 2, HEART_HI)
end

ICON.clock = function()
    R(3, 1, 6, 10, C.ink)
    R(1, 3, 10, 6, C.ink)
    R(3, 2, 6, 8, C.cream)
    R(2, 3, 8, 6, C.cream)
    R(5, 3, 2, 4, C.textDk)
    R(6, 6, 2, 1, C.textDk)
end

ICON.box = function()
    Sprites.Box(nv, OX, OY + 1 * S, S * 0.75, 2, 0, 0)
end

ICON.books = function()
    R(1, 2, 3, 9, C.ink)
    R(4, 1, 3, 10, C.ink)
    R(7, 3, 4, 8, C.ink)
    R(2, 3, 1, 7, C.red)
    R(5, 2, 1, 8, C.blue)
    R(8, 4, 2, 6, C.green)
    R(5, 4, 1, 1, C.gold)
    R(0, 10, 12, 1, C.wood3)
end

ICON.up = function()
    R(5, 1, 2, 1, C.ink)
    R(4, 2, 4, 1, C.ink)
    R(3, 3, 6, 1, C.ink)
    R(2, 4, 8, 2, C.ink)
    R(4, 6, 4, 5, C.ink)
    R(5, 2, 2, 1, C.green)
    R(4, 3, 4, 1, C.green)
    R(3, 4, 6, 1, C.green)
    R(5, 5, 2, 5, C.green)
    R(5, 3, 1, 3, UP_HI)
end

ICON.gear = function()
    R(5, 0, 2, 12, C.ink)
    R(0, 5, 12, 2, C.ink)
    R(2, 2, 8, 8, C.ink)
    R(5, 1, 2, 10, C.metal)
    R(1, 5, 10, 2, C.metal)
    R(3, 3, 6, 6, C.metal)
    R(5, 5, 2, 2, C.ink)
end

ICON.shelf = function()
    R(1, 0, 10, 12, C.ink)
    R(2, 1, 8, 10, C.wood1)
    R(2, 5, 8, 1, C.wood3)
    R(3, 2, 1, 3, C.red)
    R(4, 2, 1, 3, C.blue)
    R(6, 3, 2, 2, C.gold)
    R(3, 7, 2, 3, C.green)
    R(6, 7, 1, 3, C.purple)
    R(7, 8, 1, 2, C.amber)
end

ICON.chair = function()
    R(2, 1, 3, 7, C.ink)
    R(2, 6, 8, 3, C.ink)
    R(3, 9, 1, 3, C.ink)
    R(8, 9, 1, 3, C.ink)
    R(3, 2, 1, 5, C.wood3)
    R(3, 7, 6, 1, C.wood4)
end

ICON.cup = function()
    Sprites.Cup(nv, OX + 2 * S, OY + 1 * S, S * 0.65, Config.DRINKS[2].color, 0.8)
end

ICON.bolt = function()
    R(5, 0, 4, 1, C.ink)
    R(4, 1, 4, 3, C.ink)
    R(3, 4, 7, 2, C.ink)
    R(5, 6, 3, 3, C.ink)
    R(4, 9, 2, 3, C.ink)
    R(6, 1, 2, 2, C.gold)
    R(5, 3, 2, 1, C.gold)
    R(4, 4, 5, 1, C.gold)
    R(6, 5, 1, 3, C.gold)
    R(5, 8, 1, 2, C.gold)
end

ICON.sign = function()
    R(5, 0, 2, 3, C.ink)
    R(0, 3, 12, 7, C.ink)
    R(1, 4, 10, 5, C.wood3)
    R(2, 5, 8, 3, C.cream)
    R(3, 6, 2, 1, C.red)
    R(6, 6, 3, 1, C.textDk)
end

ICON.clerk = function()
    Sprites.Char(nv, OX + 2 * S, OY, S * 0.5, Sprites.PAL_CLERK, "down", 0, false)
end

ICON.lock = function()
    R(3, 1, 6, 1, C.ink)
    R(2, 2, 2, 4, C.ink)
    R(8, 2, 2, 4, C.ink)
    R(1, 5, 10, 7, C.ink)
    R(2, 6, 8, 5, C.metal)
    R(5, 7, 2, 2, C.ink)
end

ICON.music = function()
    R(4, 1, 6, 2, C.ink)
    R(4, 1, 2, 8, C.ink)
    R(8, 1, 2, 7, C.ink)
    R(1, 8, 5, 3, C.ink)
    R(6, 7, 4, 3, C.ink)
    R(2, 9, 3, 1, C.amber)
    R(7, 8, 2, 1, C.amber)
end

ICON.sound = function()
    R(1, 4, 3, 4, C.ink)
    R(4, 2, 2, 8, C.ink)
    R(2, 5, 2, 2, C.amber)
    R(8, 3, 1, 6, C.amber)
    R(10, 2, 1, 8, C.amber)
end

ICON.save = function()
    R(1, 1, 10, 10, C.ink)
    R(2, 2, 8, 8, C.blue)
    R(3, 2, 6, 3, C.cream)
    R(4, 7, 4, 3, C.metalDk)
end

ICON.star = function()
    R(5, 0, 2, 12, C.gold)
    R(0, 5, 12, 2, C.gold)
    R(3, 3, 6, 6, C.gold)
    R(5, 5, 2, 2, C.goldHi)
end

ICON.book_open = function()
    R(0, 3, 12, 8, C.ink)
    R(1, 3, 5, 7, C.cream)
    R(6, 3, 5, 7, C.white)
    R(5, 2, 2, 9, C.wood1)
    R(1, 9, 10, 1, C.blue)
end

ICON.search = function()
    R(1, 0, 6, 1, C.ink)
    R(0, 1, 1, 6, C.ink)
    R(7, 1, 1, 6, C.ink)
    R(1, 7, 6, 1, C.ink)
    R(1, 1, 6, 6, C.glass)
    R(2, 2, 2, 1, C.white)
    R(7, 7, 2, 2, C.wood2)
    R(9, 9, 3, 3, C.wood1)
end

ICON.anger = function()
    R(1, 1, 4, 2, C.red)
    R(3, 3, 2, 2, C.red)
    R(7, 1, 4, 2, C.red)
    R(7, 3, 2, 2, C.red)
    R(1, 9, 4, 2, C.red)
    R(3, 7, 2, 2, C.red)
    R(7, 9, 4, 2, C.red)
    R(7, 7, 2, 2, C.red)
end

Sprites.PAL_PLAYER = MakePal({ h = { 58, 40, 32 }, s = { 252, 214, 176 }, c = { 246, 242, 230 }, a = { 70, 150, 96 }, p = { 64, 70, 104 } })
Sprites.PAL_CLERK = MakePal({ h = { 150, 92, 46 }, s = { 236, 190, 150 }, c = { 246, 242, 230 }, a = { 92, 140, 220 }, p = { 70, 60, 50 } })

function Sprites.Icon(nvg, name, x, y, s)
    s = s or 1
    if Art.Icon(nvg, name, x, y, 12 * s) then return end
    local fn = ICON[name]
    if not fn then
        if Pix.strict then error("未知图标: " .. tostring(name)) end
        return
    end
    Begin(nvg, x, y, s)
    fn()
end
Sprites.ICONS = ICON

return Sprites
