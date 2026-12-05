-- ============================================================================
-- Art.lua  贴图加载 + 绘制 + 回退封装（不反向依赖 Pix / Sprites）
--   约定：所有绘制函数返回 bool；返回 false 时调用方走原程序画分支
--   严格零分配：渲染期间不建表、不拼字符串
-- ============================================================================

local M = require("render/ArtManifest")
local Art = { enabled = true }

local floor, min = math.floor, math.min

local NEAREST = NVG_IMAGE_NEAREST or 32
local FLAGS = {
    nearest = NEAREST,
    smooth = NVG_IMAGE_GENERATE_MIPMAPS or 1,
    tile = (NVG_IMAGE_REPEATX or 2) | (NVG_IMAGE_REPEATY or 4) | NEAREST,
}

local loaded = {}        -- name -> 清单条目（附 handle 字段）| false
local handleMap = {}     -- handle -> 清单条目（供 tests/recorder 反查）
local warmQueue = {}     -- 预热队列（数组）
local warmQueued = {}    -- name -> true
local warmHead = 1
local warmTail = 0
local ICON_ATLAS = { [12] = "icons_12", [24] = "icons_24", [36] = "icons_36" }

local function Load(nvg, name)
    local e = loaded[name]
    if e ~= nil then return e end
    e = M.images and M.images[name]
    if not e then
        loaded[name] = false
        return false
    end
    local flags = FLAGS[e.filter] or NEAREST
    local h = nvgCreateImage(nvg, e.file, flags)
    if (not h or h <= 0) and cache and cache.GetResourceFileName then
        local full = cache:GetResourceFileName(e.file)
        if full and full ~= "" then h = nvgCreateImage(nvg, full, flags) end
    end
    if not h or h <= 0 then
        print("[Art] 缺图，回退程序画: " .. name)
        loaded[name] = false
        return false
    end
    e.handle = h
    handleMap[h] = e
    loaded[name] = e
    return e
end

local function Get(nvg, name)
    if not Art.enabled or not nvg or not name then return false end
    return Load(nvg, name)
end

function Art._Reset()
    for k, _ in pairs(loaded) do loaded[k] = nil end
    for k, _ in pairs(handleMap) do handleMap[k] = nil end
    for k, _ in pairs(warmQueued) do warmQueued[k] = nil end
    warmHead = 1
    warmTail = 0
end

function Art._LookupHandle(h)
    return handleMap[h]
end

function Art.Has(name)
    if not Art.enabled then return false end
    local e = loaded[name]
    if e == false then return false end
    return (M.images and M.images[name]) ~= nil
end

function Art.Size(name)
    local e = M.images and M.images[name]
    if not e then return 0, 0 end
    return e.w, e.h
end

function Art.Meta(name)
    return M.images and M.images[name] or nil
end

function Art.Warm(name)
    if not Art.enabled or not name then return end
    if loaded[name] ~= nil or warmQueued[name] then return end
    if not (M.images and M.images[name]) then return end
    warmTail = warmTail + 1
    warmQueue[warmTail] = name
    warmQueued[name] = true
end

function Art.Tick(nvg)
    if not Art.enabled or not nvg then return end
    while warmHead <= warmTail do
        local name = warmQueue[warmHead]
        warmQueue[warmHead] = nil
        warmHead = warmHead + 1
        if name then
            warmQueued[name] = nil
            if loaded[name] == nil then
                Load(nvg, name)
                return
            end
        end
    end
    if warmHead > warmTail then
        warmHead, warmTail = 1, 0
    end
end

-- 源矩形（贴图像素）-> 目标矩形（基准像素），允许非等比
local function Blit(nvg, e, sx, sy, sw, sh, dx, dy, dw, dh, alpha)
    if sw <= 0 or sh <= 0 or dw <= 0 or dh <= 0 then return end
    local kx, ky = dw / sw, dh / sh
    local paint = nvgImagePattern(nvg, dx - sx * kx, dy - sy * ky, e.w * kx, e.h * ky, 0, e.handle, alpha or 1)
    nvgBeginPath(nvg)
    nvgRect(nvg, dx, dy, dw, dh)
    nvgFillPaint(nvg, paint)
    nvgFill(nvg)
end

local function AlignCoord(e, v)
    if e.filter == "smooth" then return v end
    return floor(v + 0.5)
end

function Art.Draw(nvg, name, x, y, w, h, alpha, flipX, flipY)
    local e = Get(nvg, name)
    if not e then return false end
    local d = e.density or 1
    w = w or (e.w / d)
    h = h or (e.h / d)
    x = AlignCoord(e, x)
    y = AlignCoord(e, y)
    if flipX or flipY then
        nvgSave(nvg)
        nvgTranslate(nvg, flipX and (x + w) or x, flipY and (y + h) or y)
        nvgScale(nvg, flipX and -1 or 1, flipY and -1 or 1)
        Blit(nvg, e, 0, 0, e.w, e.h, 0, 0, w, h, alpha)
        nvgRestore(nvg)
    else
        Blit(nvg, e, 0, 0, e.w, e.h, x, y, w, h, alpha)
    end
    return true
end

function Art.DrawScaled(nvg, name, x, y, scale, alpha, flipX)
    local e = Get(nvg, name)
    if not e then return false end
    scale = scale or 1
    local w, h = e.w * scale, e.h * scale
    x = AlignCoord(e, x)
    y = AlignCoord(e, y)
    if flipX then
        nvgSave(nvg)
        nvgTranslate(nvg, x + w, y)
        nvgScale(nvg, -1, 1)
        Blit(nvg, e, 0, 0, e.w, e.h, 0, 0, w, h, alpha)
        nvgRestore(nvg)
    else
        Blit(nvg, e, 0, 0, e.w, e.h, x, y, w, h, alpha)
    end
    return true
end

function Art.Sub(nvg, name, sx, sy, sw, sh, dx, dy, dw, dh, alpha, flipX)
    local e = Get(nvg, name)
    if not e then return false end
    dx = AlignCoord(e, dx)
    dy = AlignCoord(e, dy)
    if flipX then
        nvgSave(nvg)
        nvgTranslate(nvg, dx + dw, dy)
        nvgScale(nvg, -1, 1)
        Blit(nvg, e, sx, sy, sw, sh, 0, 0, dw, dh, alpha)
        nvgRestore(nvg)
    else
        Blit(nvg, e, sx, sy, sw, sh, dx, dy, dw, dh, alpha)
    end
    return true
end

-- 九宫格：无临时表分配（9 块展开 Blit），支持 density 倍率
function Art.Nine(nvg, name, x, y, w, h, alpha, srcH)
    local e = Get(nvg, name)
    if not e or not e.nine then return false end
    x, y, w, h = floor(x + 0.5), floor(y + 0.5), floor(w + 0.5), floor(h + 0.5)
    if w <= 0 or h <= 0 then return true end
    local d = e.density or 1
    local th = srcH or e.h
    local l, t, r = e.nine[1], e.nine[2], e.nine[3]
    local b = e.nine[4] - (e.h - th)
    if b < 0 then b = 0 end
    local lD, tD, rD, bD = l / d, t / d, r / d, b / d
    local kw = (lD + rD > 0) and (w / (lD + rD)) or 1
    local kh = (tD + bD > 0) and (h / (tD + bD)) or 1
    local k = min(1, kw, kh)
    local L, T, R, B = floor(lD * k + 0.5), floor(tD * k + 0.5), floor(rD * k + 0.5), floor(bD * k + 0.5)
    local sw, sh = e.w - l - r, th - t - b
    local dw, dh = w - L - R, h - T - B

    -- Row 1: top (sy=0, sh=t, dy=y, dh=T)
    if t > 0 and T > 0 then
        if l > 0 and L > 0 then Blit(nvg, e, 0, 0, l, t, x, y, L, T, alpha) end
        if sw > 0 and dw > 0 then Blit(nvg, e, l, 0, sw, t, x + L, y, dw, T, alpha) end
        if r > 0 and R > 0 then Blit(nvg, e, l + sw, 0, r, t, x + w - R, y, R, T, alpha) end
    end
    -- Row 2: middle (sy=t, sh=sh, dy=y+T, dh=dh)
    if sh > 0 and dh > 0 then
        if l > 0 and L > 0 then Blit(nvg, e, 0, t, l, sh, x, y + T, L, dh, alpha) end
        if sw > 0 and dw > 0 then Blit(nvg, e, l, t, sw, sh, x + L, y + T, dw, dh, alpha) end
        if r > 0 and R > 0 then Blit(nvg, e, l + sw, t, r, sh, x + w - R, y + T, R, dh, alpha) end
    end
    -- Row 3: bottom (sy=t+sh, sh=b, dy=y+h-B, dh=B)
    if b > 0 and B > 0 then
        if l > 0 and L > 0 then Blit(nvg, e, 0, t + sh, l, b, x, y + h - B, L, B, alpha) end
        if sw > 0 and dw > 0 then Blit(nvg, e, l, t + sh, sw, b, x + L, y + h - B, dw, B, alpha) end
        if r > 0 and R > 0 then Blit(nvg, e, l + sw, t + sh, r, b, x + w - R, y + h - B, R, B, alpha) end
    end
    return true
end

function Art.Tile(nvg, name, x, y, w, h, scale, ox, oy)
    local e = Get(nvg, name)
    if not e then return false end
    scale = scale or 1
    ox = ox or x
    oy = oy or y
    local paint = nvgImagePattern(nvg, ox, oy, e.w * scale, e.h * scale, 0, e.handle, 1)
    nvgBeginPath(nvg)
    nvgRect(nvg, x, y, w, h)
    nvgFillPaint(nvg, paint)
    nvgFill(nvg)
    return true
end

function Art.Icon(nvg, name, x, y, size)
    if not Art.enabled or not nvg then return false end
    local idx = M.icons and M.icons.index and M.icons.index[name]
    local atlas = ICON_ATLAS[size]
    if idx == nil or not atlas then return false end
    local e = Get(nvg, atlas)
    if not e then return false end
    x, y = floor(x + 0.5), floor(y + 0.5)
    Blit(nvg, e, idx * size, 0, size, size, x, y, size, size, 1)
    return true
end

local ICON2_FALLBACK = {
    ic_books = "books", ic_upgrade = "up", ic_box = "box", ic_orders = "book_open", ic_more = "gear",
    ic_coin = "coin", ic_rep = "heart", ic_star = "star", ic_sun = "clock",
    ic_shelf = "shelf", ic_seat = "chair", ic_juice = "cup", ic_speed = "bolt",
    ic_sign = "sign", ic_clerk = "clerk", ic_cabinet = "star", ic_expand = "up", ic_report = "book_open",
}

function Art.Icon2(nvg, name, cx, cy, size, alpha)
    if not Art.enabled or not nvg or not name then return false end
    size = size or 24
    if Art.Draw(nvg, name, cx - size * 0.5, cy - size * 0.5, size, size, alpha or 1) then
        return true
    end
    local leg = ICON2_FALLBACK[name]
    if leg then
        local isz = (size <= 16) and 12 or ((size >= 30) and 36 or 24)
        if not ICON_ATLAS[isz] then isz = 24 end
        if Art.Icon(nvg, leg, cx - isz * 0.5, cy - isz * 0.5, isz) then return true end
    end
    return false
end

return Art
