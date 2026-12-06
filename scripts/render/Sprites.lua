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

local BOX_ART = { "box_1", "box_2", "box_3", "box_3", "box_3" }
local COVER_ART = {}
local FULL3D_COVERS = {}
for id = 1, #Config.TITLES do
    COVER_ART[id] = string.format("cover_%02d", id)
    FULL3D_COVERS[id] = true
end
local BASE_ART = { "book_base_1", "book_base_2", "book_base_3", "book_base_4", "book_base_5" }
Sprites.BOX_ART = BOX_ART
Sprites.COVER_ART = COVER_ART
Sprites.FULL3D_COVERS = FULL3D_COVERS
Sprites.BASE_ART = BASE_ART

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

-- ---------------------------------------------------------------- 真书立体绘制 Book3D（V2，替代旧卡框）
local B3D_PAGE_CREAM = { 248, 240, 214 }
local B3D_PAGE_GRAY  = { 188, 186, 180 }
local B3D_PAGE_GOLD  = { 255, 224, 144 }
local B3D_PAGE_Q4    = Pix.Mix(B3D_PAGE_CREAM, B3D_PAGE_GOLD, 0.3)
local B3D_PAGE_RARE  = { 255, 214, 178 }
local B3D_PAGE_LINE  = { 156, 128, 96 }
local B3D_DESAT      = { 160, 162, 166 }
local B3D_CYAN       = { 90, 220, 240 }
local B3D_INK_BLUE   = { 24, 58, 124 }
local B3D_BURGUNDY   = { 114, 34, 42 }
local B3D_BRASS      = { 232, 186, 82 }
local B3D_WAX        = { 196, 46, 46 }
local B3D_KRAFT      = { 198, 156, 110 }
local B3D_KRAFT_DK   = { 154, 114, 72 }
local B3D_TWINE      = { 244, 230, 194 }

local spinePal = {}
for g, genre in ipairs(Config.GENRES) do
    spinePal[g] = {
        main = Pix.Shade(genre.color, 0.75),
        hi = Pix.Mix(genre.color, C.white, 0.3),
        lo = Pix.Shade(genre.color, 0.45),
    }
end

local OPT_COVER_TITLE = { bold = true, alpha = 240 }
local COVER_SHORT, COVER_LINE1, COVER_LINE2 = {}, {}, {}
for _, ti in ipairs(Config.TITLES) do
    local s = ti.name or ""
    if utf8 and utf8.len and utf8.offset then
        local n = utf8.len(s) or 0
        if n > 4 then
            local p = utf8.offset(s, 5)
            COVER_SHORT[ti.id] = p and s:sub(1, p - 1) or s
            local splitAt = math.min(5, math.ceil(n * 0.5) + 1)
            local sp = utf8.offset(s, splitAt)
            local l1 = sp and s:sub(1, sp - 1) or s
            local l2 = sp and s:sub(sp) or ""
            local n2 = utf8.len(l2) or 0
            if n2 > 4 then
                local p2 = utf8.offset(l2, 5)
                l2 = p2 and l2:sub(1, p2 - 1) or l2
            end
            COVER_LINE1[ti.id] = l1
            COVER_LINE2[ti.id] = (l2 ~= "") and l2 or nil
        else
            COVER_SHORT[ti.id] = s
            COVER_LINE1[ti.id] = s
            COVER_LINE2[ti.id] = nil
        end
    else
        COVER_SHORT[ti.id] = s
        COVER_LINE1[ti.id] = s
        COVER_LINE2[ti.id] = nil
    end
end

local function DrawPlaqueTitle(nvg, title, x, y, w, h)
    local l1 = COVER_LINE1[title.id] or title.name
    local l2 = COVER_LINE2[title.id]
    local cx = x + w * 0.52
    local n1 = (utf8 and utf8.len and utf8.len(l1)) or 3
    if l2 then
        local n2 = (utf8 and utf8.len and utf8.len(l2)) or 3
        local maxN = math.max(n1, n2)
        local fs = (w >= 96) and ((maxN >= 5) and 8.5 or 9.5)
            or ((w >= 58) and ((maxN >= 5) and 7.0 or 7.5) or 6.2)
        local cy = y + h * 0.355
        Pix.UiText(nvg, cx, cy - fs * 0.96, l1, fs, C.textDk, "center", OPT_COVER_TITLE)
        Pix.UiText(nvg, cx, cy + fs * 0.06, l2, fs, C.textDk, "center", OPT_COVER_TITLE)
    else
        local fs = (w >= 96) and ((n1 >= 4) and 11.5 or 13)
            or ((w >= 58) and ((n1 >= 4) and 8.5 or 9.5) or 7.2)
        Pix.UiText(nvg, cx, y + h * 0.355 - fs * 0.50, l1, fs, C.textDk, "center", OPT_COVER_TITLE)
    end
end

local function DrawRawCover(nvg, key, title, x, y, w, h, t)
    local name = COVER_ART[title.id]
    if name and Art.Draw(nvg, name, x, y, w, h) then return true end
    local baseName = BASE_ART[title.genre]
    if baseName and Art.Draw(nvg, baseName, x, y, w, h) then
        if w >= 34 then
            DrawPlaqueTitle(nvg, title, x, y, w, h)
        end
        return true
    end
    -- 程序画平滑动感封面（无贴图回退时展示真书名与精装纹理）
    local sp = spinePal[title.genre] or spinePal[1]
    if nvgLinearGradient and nvgFillPaint then
        local grad = nvgLinearGradient(nvg, x, y, x, y + h, Pix.rgba(sp.hi, 255), Pix.rgba(sp.lo, 255))
        nvgBeginPath(nvg)
        nvgRect(nvg, x, y, w, h)
        nvgFillPaint(nvg, grad)
        nvgFill(nvg)
    else
        Pix.RectF(nvg, x, y, w, h, sp.main)
    end
    local pad = math.max(3, w * 0.13)
    if w >= 36 and nvgStroke then
        Pix.Frame(nvg, x + 3, y + 3, w - 6, h - 6, C.gold, 130, 1)
    end
    if nvgRoundedRect then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x + pad, y + h * 0.14, w - pad * 2, h * 0.30, math.max(2, w * 0.05))
        nvgFillColor(nvg, Pix.rgba(C.cream, 238))
        nvgFill(nvg)
    else
        Pix.RectF(nvg, x + pad, y + h * 0.14, w - pad * 2, h * 0.30, C.cream, 238)
    end
    if w >= 36 then
        local lbl = (w >= 96) and title.name or (COVER_SHORT[title.id] or title.name)
        local fs = (w >= 96) and 13 or ((w >= 56) and 11 or 9)
        Pix.UiText(nvg, x + w * 0.52, y + h * 0.29 - fs * 0.52, lbl, fs, C.textDk, "center", OPT_COVER_TITLE)
    else
        Pix.RectF(nvg, x + pad * 1.4, y + h * 0.21, w - pad * 2.8, math.max(1.5, h * 0.03), C.textDk, 200)
        Pix.RectF(nvg, x + pad * 1.4, y + h * 0.30, (w - pad * 2.8) * 0.65, math.max(1.5, h * 0.03), C.dim, 180)
    end
    nvgBeginPath(nvg)
    nvgCircle(nvg, x + w * 0.52, y + h * 0.68, math.max(4, w * 0.16))
    nvgFillColor(nvg, Pix.rgba(C.goldHi, 68))
    nvgFill(nvg)
    return false
end

-- opt = { yaw = -1..1, t = 时间, glow = 0..1, noFx = bool, signProg = 0..1, fullBleed = bool }
function Sprites.Book3D(nvg, key, x, y, w, h, opt)
    local title, quality = State.BookInfo(key)
    if not title then return end
    local q = quality.id
    local noFx = opt and opt.noFx
    local fullBleed = opt and opt.fullBleed
    local t = (opt and opt.t) or 0
    local yaw = (opt and opt.yaw) or 0
    local glowK = (opt and opt.glow ~= nil) and opt.glow or 1
    local signProg = (opt and opt.signProg ~= nil) and opt.signProg or 1

    local isCoverArt = COVER_ART[title.id] ~= nil and Art.Has(COVER_ART[title.id])
    local isBaseArt = (not isCoverArt) and BASE_ART[title.genre] ~= nil and Art.Has(BASE_ART[title.genre])
    local hasIntegrated3D = (isCoverArt and FULL3D_COVERS[title.id] == true) or isBaseArt

    local cx, cy = x + w * 0.5, y + h * 0.5
    local d = hasIntegrated3D and 0 or (fullBleed and math.max(1, floor(w * 0.03 + 0.5)) or math.max(2, floor(w * 0.06 + 0.5)))
    local sw = math.max(2, floor(w * 0.08 + 0.5))

    -- 1. 地面投影（一体立体贴图使用柔和椭圆形落地阴影）
    if not fullBleed then
        if nvgEllipse then
            nvgBeginPath(nvg)
            local sy = hasIntegrated3D and (y + h - 1) or (y + h + d + 2)
            nvgEllipse(nvg, cx + d * 0.3, sy, w * 0.44, math.max(2, h * 0.04))
            nvgFillColor(nvg, Pix.rgba(C.ink, hasIntegrated3D and 48 or 60))
            nvgFill(nvg)
        elseif not hasIntegrated3D then
            Pix.RectF(nvg, x + w * 0.08, y + h + d + 1, w * 0.88, math.max(2, h * 0.05), C.ink, 60)
        end
    end

    -- 2. 品质光晕
    if not noFx and q >= 2 and glowK > 0 then
        local qCol = (q == 6) and Pix.Rainbow(t * 0.5) or (Pix.QGlow[q] or Pix.Q[q])
        local ga = (q == 2 and 40) or (q == 3 and 70) or (q == 4 and 100) or (q == 5 and 130) or 150
        if q >= 4 then
            ga = ga * (0.82 + 0.18 * sin(t * 3.2))
        end
        Pix.Glow(nvg, cx, cy, math.max(w, h) * (q >= 5 and 0.78 or 0.64), qCol, floor(ga * glowK + 0.5))
    end

    -- 旋转 / Y 轴翻转缩放上下文
    local needXform = (not noFx and q == 1) or (math.abs(yaw) > 0.005)
    if needXform then
        nvgSave(nvg)
        nvgTranslate(nvg, cx, cy)
        if not noFx and q == 1 and nvgRotate then
            nvgRotate(nvg, -0.024) -- 仅开盒/特写微斜约 -1.4°
        end
        if math.abs(yaw) > 0.005 then
            local sx = math.max(0.14, math.abs(math.cos(yaw * math.pi * 0.5)))
            nvgScale(nvg, sx, 1)
        end
        nvgTranslate(nvg, -cx, -cy)
    end

    -- 3. 程序化书体厚边（仅无一体化立体贴图时绘制；一体 3D 书本身已自带立体书脊与页边厚度）
    local sp = spinePal[title.genre] or spinePal[1]
    if not hasIntegrated3D then
        if q >= 4 and d > 0 then
            local pad = (q >= 5) and 2 or 1
            Pix.RectF(nvg, x + pad, y + pad, w + d + pad, h + d + pad, (q == 6) and B3D_BURGUNDY or sp.lo)
        end
        if d > 0 then
            local pageCol = (q == 1 and B3D_PAGE_GRAY)
                or (q == 4 and B3D_PAGE_Q4)
                or (q == 5 and B3D_PAGE_GOLD)
                or (q == 6 and B3D_PAGE_RARE)
                or B3D_PAGE_CREAM
            Pix.RectF(nvg, x + w, y + math.max(1, d * 0.35), d, h + math.max(1, d * 0.65), pageCol)
            Pix.RectF(nvg, x + math.max(1, d * 0.35), y + h, w + d * 0.65, d, pageCol)
            if d >= 3 then
                local step = (w >= 80) and 3 or 2
                local py = y + math.max(2, d * 0.5)
                while py < y + h do
                    Pix.RectF(nvg, x + w + 0.5, py, d - 1, 1, B3D_PAGE_LINE, 95)
                    py = py + step
                end
            end
        end
        Pix.Frame(nvg, x, y, w + 1, h + 1, C.ink, 170, 1)
    end

    -- 4. 封面主画面
    local drewArt = DrawRawCover(nvg, key, title, x, y, w, h, t)

    -- 5. 书脊（无一体化立体贴图时画程序化书脊）
    if not (drewArt and hasIntegrated3D) then
        Pix.RectF(nvg, x, y, sw, h, sp.main, 235)
        Pix.RectF(nvg, x + sw - 1, y, 1, h, C.ink, 90)
        if q >= 4 then
            local bh = math.max(1.5, h * 0.025)
            local gcol = (q >= 5) and C.goldHi or C.gold
            Pix.RectF(nvg, x, y + h * 0.14, sw, bh, gcol)
            Pix.RectF(nvg, x, y + h * 0.84, sw, bh, gcol)
        end
    end

    -- 6. 品质材质层（对一体 3D 书限定在封面内框区域，不遮挡透明四角与立体书边）
    local fxX = hasIntegrated3D and (x + w * 0.16) or x
    local fxY = hasIntegrated3D and (y + h * 0.06) or y
    local fxW = hasIntegrated3D and (w * 0.68) or w
    local fxH = hasIntegrated3D and (h * 0.82) or h
    local k = w / 72
    if q == 1 then
        if not hasIntegrated3D then
            local name = COVER_ART[title.id]
            if not noFx and name then
                Art.Draw(nvg, name, x + 1.5 * k, y + 0.5 * k, w, h, 0.32)
            elseif not noFx then
                Pix.RectF(nvg, x + 1.5, y + 0.5, w, h, B3D_CYAN, 36)
            end
        end
        Pix.RectF(nvg, fxX, fxY, fxW, fxH, B3D_DESAT, hasIntegrated3D and 54 or 70)
        if not noFx then Art.Draw(nvg, "decal_staple", x + 9 * k, y + 18 * k, 6 * k, 12 * k) end
    elseif q == 2 then
        if not hasIntegrated3D then
            Pix.RectF(nvg, x, y, w, h, C.ink, 26)
        end
        if not noFx then
            local dw = math.max(8, w * 0.20)
            local dx = hasIntegrated3D and (x + w * 0.68) or (x + w - dw)
            local dy = hasIntegrated3D and (y + h * 0.06) or y
            if not Art.Draw(nvg, "dog_ear", dx, dy, dw, dw) then
                if not Art.Draw(nvg, "decal_dogear", dx, dy, dw, dw) then
                    Pix.Tri(nvg, dx, dy, dx + dw, dy, dx + dw, dy + dw, B3D_PAGE_CREAM)
                    Pix.Tri(nvg, dx, dy, dx, dy + dw, dx + dw, dy + dw, C.paperDk)
                end
            end
            Art.Draw(nvg, "decal_coffee", x + w * 0.52, y + h * 0.58, w * 0.26, w * 0.26, 0.60)
        end
    elseif q == 3 then
        if not noFx then
            local cyc = t % 3.0
            if cyc < 0.6 then
                local frac = cyc / 0.6
                local sx0 = fxX + fxW * (-0.3 + 1.5 * frac)
                nvgSave(nvg)
                nvgScissor(nvg, fxX, fxY, fxW, fxH)
                Pix.BeginAdditive(nvg)
                Pix.Tri(nvg, sx0, fxY, sx0 + fxW * 0.18, fxY, sx0 - fxW * 0.25, fxY + fxH, C.white, 75)
                Pix.Tri(nvg, sx0 + fxW * 0.18, fxY, sx0 - fxW * 0.07, fxY + fxH, sx0 - fxW * 0.25, fxY + fxH, C.white, 75)
                Pix.EndAdditive(nvg)
                nvgResetScissor(nvg)
                nvgRestore(nvg)
            end
        end
    elseif q == 4 then
        if not noFx then
            local rx = x + w * 0.36
            local ry = y + h + d - (hasIntegrated3D and 6 or 2)
            local rw = math.max(5, w * 0.09)
            local rh = math.max(12, h * 0.24)
            local ang = sin(t * 2.5) * 0.12
            nvgSave(nvg)
            nvgTranslate(nvg, rx + rw * 0.5, ry)
            if nvgRotate then nvgRotate(nvg, ang) end
            if not Art.Draw(nvg, "ribbon_red", -rw * 0.5, 0, rw, rh) then
                Pix.RectF(nvg, -rw * 0.5, 0, rw, rh, C.red)
                Pix.RectF(nvg, -rw * 0.5 + 1, 0, 1, rh - 2, C.white, 70)
            end
            nvgRestore(nvg)
        end
    elseif q == 5 then
        if not hasIntegrated3D and not Art.Draw(nvg, "foil_q5", x, y, w, h) then
            local fw = math.max(2, w * 0.045)
            if nvgRoundedRect and nvgStroke then
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, x + fw * 0.5, y + fw * 0.5, w - fw, h - fw, math.max(2, w * 0.04))
                nvgStrokeWidth(nvg, fw)
                nvgStrokeColor(nvg, Pix.rgba(C.gold, 235))
                nvgStroke(nvg)
            else
                Pix.Frame(nvg, x, y, w, h, C.gold, 235, fw)
            end
            Pix.RectF(nvg, x, y, fw * 1.6, fw * 1.6, C.goldHi)
            Pix.RectF(nvg, x + w - fw * 1.6, y, fw * 1.6, fw * 1.6, C.goldHi)
            Pix.RectF(nvg, x, y + h - fw * 1.6, fw * 1.6, fw * 1.6, C.goldHi)
            Pix.RectF(nvg, x + w - fw * 1.6, y + h - fw * 1.6, fw * 1.6, fw * 1.6, C.goldHi)
        end
        if not noFx then
            local ss = math.max(10, w * 0.22)
            local gx = hasIntegrated3D and (x + w * 0.64) or (x + w - ss - w * 0.06)
            local gy = hasIntegrated3D and (y + h * 0.67) or (y + h - ss - h * 0.05)
            if not Art.Draw(nvg, "gold_sticker", gx, gy, ss, ss) then
                nvgBeginPath(nvg)
                nvgCircle(nvg, gx + ss * 0.5, gy + ss * 0.5, ss * 0.45)
                nvgFillColor(nvg, Pix.rgba(C.gold, 240))
                nvgFill(nvg)
                nvgBeginPath(nvg)
                nvgCircle(nvg, gx + ss * 0.5, gy + ss * 0.5, ss * 0.25)
                nvgFillColor(nvg, Pix.rgba(C.cream, 220))
                nvgFill(nvg)
            end
            if signProg > 0 and nvgStroke then
                local px0, py0 = x + w * 0.42, y + h * 0.76
                local pw = w * 0.28
                nvgBeginPath(nvg)
                nvgMoveTo(nvg, px0, py0)
                if nvgBezierTo and signProg > 0.15 then
                    local p1 = math.min(1, signProg / 0.5)
                    nvgBezierTo(nvg, px0 + pw * 0.18 * p1, py0 - h * 0.08 * p1,
                        px0 + pw * 0.35 * p1, py0 + h * 0.05 * p1,
                        px0 + pw * 0.52 * p1, py0 - h * 0.02 * p1)
                    if signProg > 0.5 then
                        local p2 = (signProg - 0.5) / 0.5
                        nvgBezierTo(nvg, px0 + pw * (0.52 + 0.16 * p2), py0 - h * 0.06 * p2,
                            px0 + pw * (0.52 + 0.32 * p2), py0 + h * 0.04 * p2,
                            px0 + pw * (0.52 + 0.48 * p2), py0 - h * 0.01 * p2)
                    end
                else
                    nvgLineTo(nvg, px0 + pw * signProg, py0 - 2)
                end
                nvgStrokeWidth(nvg, math.max(1.5, w * 0.022))
                nvgStrokeColor(nvg, Pix.rgba(B3D_INK_BLUE, 235))
                nvgStroke(nvg)
            end
        end
    elseif q == 6 then
        if not hasIntegrated3D and not Art.Draw(nvg, "leather_q6", x, y, w, h) then
            local fw = math.max(2.5, w * 0.055)
            if nvgRoundedRect and nvgStroke then
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, x + fw * 0.5, y + fw * 0.5, w - fw, h - fw, math.max(3, w * 0.05))
                nvgStrokeWidth(nvg, fw)
                nvgStrokeColor(nvg, Pix.rgba(B3D_BURGUNDY, 240))
                nvgStroke(nvg)
            else
                Pix.Frame(nvg, x, y, w, h, B3D_BURGUNDY, 240, fw)
            end
            Pix.RectF(nvg, x, y, fw * 1.8, fw * 1.8, B3D_BRASS)
            Pix.RectF(nvg, x + w - fw * 1.8, y, fw * 1.8, fw * 1.8, B3D_BRASS)
            Pix.RectF(nvg, x, y + h - fw * 1.8, fw * 1.8, fw * 1.8, B3D_BRASS)
            Pix.RectF(nvg, x + w - fw * 1.8, y + h - fw * 1.8, fw * 1.8, fw * 1.8, B3D_BRASS)
        end
        if not noFx then
            local ws = math.max(12, w * 0.24)
            local wx = hasIntegrated3D and (x + w * 0.62) or (x + w - ws - w * 0.06)
            local wy = hasIntegrated3D and (y + h * 0.65) or (y + h - ws - h * 0.05)
            if not Art.Draw(nvg, "wax_seal", wx, wy, ws, ws) then
                nvgBeginPath(nvg)
                nvgCircle(nvg, wx + ws * 0.5, wy + ws * 0.5, ws * 0.45)
                nvgFillColor(nvg, Pix.rgba(B3D_WAX, 240))
                nvgFill(nvg)
                nvgBeginPath(nvg)
                nvgCircle(nvg, wx + ws * 0.5, wy + ws * 0.5, ws * 0.28)
                nvgFillColor(nvg, Pix.rgba(C.gold, 190))
                nvgFill(nvg)
            end
            if not hasIntegrated3D and nvgRoundedRect and nvgStroke then
                local rb = Pix.Rainbow(t * 0.5)
                nvgBeginPath(nvg)
                nvgRoundedRect(nvg, x - 2, y - 2, w + d + 4, h + d + 4, math.max(3, w * 0.05))
                nvgStrokeWidth(nvg, math.max(2, w * 0.03))
                nvgStrokeColor(nvg, Pix.rgba(rb, 210))
                nvgStroke(nvg)
            end
        end
    end

    if needXform then nvgRestore(nvg) end
end

-- 牛皮纸包装书（splitT 0=未拆, 0..1=撕裂飞开）
function Sprites.BookWrap(nvg, x, y, w, h, splitT)
    splitT = math.max(0, math.min(1, splitT or 0))
    if splitT <= 0.001 then
        if Art.Draw(nvg, "book_wrap", x, y, w, h) then return end
        Pix.RectF(nvg, x + 2, y + 3, w, h, C.ink, 60)
        if nvgRoundedRect then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, x, y, w, h, 4)
            nvgFillColor(nvg, Pix.rgba(B3D_KRAFT, 255))
            nvgFill(nvg)
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, x, y, w, h, 4)
            nvgStrokeWidth(nvg, 1.5)
            nvgStrokeColor(nvg, Pix.rgba(B3D_KRAFT_DK, 255))
            nvgStroke(nvg)
        else
            Pix.RectF(nvg, x, y, w, h, B3D_KRAFT)
        end
        Pix.RectF(nvg, x, y + h * 0.36, w, math.max(2, h * 0.04), B3D_TWINE)
        Pix.RectF(nvg, x + w * 0.48, y, math.max(2, w * 0.05), h, B3D_TWINE)
        nvgBeginPath(nvg)
        nvgCircle(nvg, x + w * 0.5, y + h * 0.38, math.max(3, w * 0.09))
        nvgFillColor(nvg, Pix.rgba(B3D_TWINE, 255))
        nvgFill(nvg)
        return
    end
    local a = floor(255 * (1 - splitT) + 0.5)
    if a <= 0 then return end
    local dx = splitT * w * 0.55
    local hw = w * 0.5
    -- 左右两半裂开飞出淡出
    local xm = Art.Meta("book_wrap")
    if xm and Art.Has("book_wrap") then
        Art.Sub(nvg, "book_wrap", 0, 0, xm.w * 0.5, xm.h, x - dx, y - splitT * 6, hw, h, a / 255)
        Art.Sub(nvg, "book_wrap", xm.w * 0.5, 0, xm.w * 0.5, xm.h, x + hw + dx, y - splitT * 6, hw, h, a / 255)
    else
        Pix.RectF(nvg, x - dx, y - splitT * 6, hw - 1, h, B3D_KRAFT, a)
        Pix.RectF(nvg, x + hw + dx + 1, y - splitT * 6, hw - 1, h, B3D_KRAFT, a)
        Pix.RectF(nvg, x - dx, y - splitT * 6 + h * 0.36, hw - 1, math.max(2, h * 0.04), B3D_TWINE, a)
        Pix.RectF(nvg, x + hw + dx + 1, y - splitT * 6 + h * 0.36, hw - 1, math.max(2, h * 0.04), B3D_TWINE, a)
    end
end

-- ---------------------------------------------------------------- 封面（保留接口给旧像素/封面调用）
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
        elseif q >= 4 then
            Art.Draw(nvg, "decal_corner", x, y, 14 * k, 14 * k)
            Art.Draw(nvg, "decal_corner", x + 58 * k, y, 14 * k, 14 * k, 1, true, false)
            Art.Draw(nvg, "decal_corner", x, y + 82 * k, 14 * k, 14 * k, 1, false, true)
            Art.Draw(nvg, "decal_corner", x + 58 * k, y + 82 * k, 14 * k, 14 * k, 1, true, true)
            if q >= 5 then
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
Sprites.PAL_BARISTA = MakePal({ h = { 44, 34, 46 }, s = { 248, 206, 168 }, c = { 252, 238, 210 }, a = { 214, 130, 52 }, p = { 58, 52, 56 } })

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
