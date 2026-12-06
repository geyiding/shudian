-- ============================================================================
-- Camera.lua  V4 大场景镜头（单指拖动 / 80ms 惯性 / 橡皮筋弹簧 / 双指捏合 / 滚轮 / 双击复位）
--   严格每帧零堆分配：双指槽、80ms 速度环形缓存、焦点状态全预建
-- ============================================================================

local Camera = {}

local floor, sqrt, exp, min, max, abs = math.floor, math.sqrt, math.exp, math.min, math.max, math.abs

local state = {
    cx = 44, cy = 148,
    z = 4, targetZ = 4, snapT = 0, snapFromZ = 4, snapDur = 0.15,
    vx = 0, vy = 0,
    vx0 = 0, vy0 = 0, vw = 360, vh = 664,
    worldLeft = 0, worldRight = 144, worldW = 144, worldH = 224, worldTop = -16,
    defCx = 72, defCy = 150, defZ = 4.2,
    t = 0,
    dragging = false, pinch = false,
    movedPx = 0,
    pinchDist0 = 1, pinchZ0 = 4, pinchAnchorWx = 44, pinchAnchorWy = 148,
    lastTapT = -99, lastTapX = -999, lastTapY = -999,
}

local PTR_MAX = 2
local ptrs = {}
for i = 1, PTR_MAX do
    ptrs[i] = { active = false, id = nil, x = 0, y = 0, sx = 0, sy = 0 }
end

local VHIST_N = 8
local vhist = {}
for i = 1, VHIST_N do
    vhist[i] = { dx = 0, dy = 0, t = -99 }
end
local vhead = 0

local focus = { active = false, sx = 0, sy = 0, tx = 0, ty = 0, t = 0, dur = 0.5 }

local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function EaseInOut(u)
    if u <= 0 then return 0 end
    if u >= 1 then return 1 end
    return (u < 0.5) and (2 * u * u) or (1 - 2 * (1 - u) * (1 - u))
end

local function ActiveCount()
    return (ptrs[1].active and 1 or 0) + (ptrs[2].active and 1 or 0)
end

local function FindPtr(id)
    for i = 1, PTR_MAX do
        if ptrs[i].active and ptrs[i].id == id then return ptrs[i], i end
    end
    return nil, 0
end

local function Bounds(z)
    z = z or state.z
    local halfW = state.vw * 0.5 / z
    local halfH = state.vh * 0.5 / z
    local spanX = state.worldRight - state.worldLeft
    local spanY = state.worldH - state.worldTop
    local minX, maxX, lockX
    if (spanX + 28) * z <= state.vw then
        local mid = (state.worldLeft + state.worldRight) * 0.5
        minX, maxX, lockX = mid, mid, true
    else
        minX = state.worldLeft - 14 + halfW
        maxX = state.worldRight + 14 - halfW
        if minX > maxX then
            local mid = (state.worldLeft + state.worldRight) * 0.5
            minX, maxX, lockX = mid, mid, true
        else
            lockX = false
        end
    end
    local minY, maxY, lockY
    if (spanY + 32) * z <= state.vh then
        local mid = (state.worldTop + state.worldH) * 0.5
        minY, maxY, lockY = mid, mid, true
    else
        minY = state.worldTop - 16 + halfH
        maxY = state.worldH + 16 - halfH
        if minY > maxY then
            local mid = (state.worldTop + state.worldH) * 0.5
            minY, maxY, lockY = mid, mid, true
        else
            lockY = false
        end
    end
    return minX, maxX, minY, maxY, lockX, lockY
end

function Camera.Init(worldW, worldH, defCx, defCy, worldTop, defZ)
    state.worldLeft = 0
    state.worldRight = worldW or 144
    state.worldW = worldW or 144
    state.worldH = worldH or 224
    state.worldTop = worldTop or -16
    state.defCx = defCx or ((state.worldLeft + state.worldRight) * 0.5)
    state.defCy = defCy or (state.worldH * 0.5)
    state.defZ = defZ or 4
    Camera.Reset()
end

function Camera.SetRoomBounds(x0, topY, x1, bottomY, defCx, defCy, defZ, resetNow)
    state.worldLeft = x0 or 0
    state.worldRight = x1 or 144
    state.worldW = state.worldRight
    state.worldH = bottomY or 224
    state.worldTop = topY or -16
    if defCx then state.defCx = defCx end
    if defCy then state.defCy = defCy end
    if defZ then state.defZ = defZ end
    if resetNow then
        Camera.Reset()
    else
        local minX, maxX, minY, maxY, lx, ly = Bounds(state.z)
        state.cx = lx and minX or Clamp(state.cx, minX, maxX)
        state.cy = ly and minY or Clamp(state.cy, minY, maxY)
    end
end

function Camera.Reset()
    state.cx = state.defCx
    state.cy = state.defCy
    state.z = state.defZ
    state.targetZ = state.defZ
    state.snapT = 0
    state.vx, state.vy = 0, 0
    focus.active = false
    local minX, maxX, minY, maxY, lx, ly = Bounds(state.z)
    if lx then state.cx = minX else state.cx = Clamp(state.cx, minX, maxX) end
    if ly then state.cy = minY else state.cy = Clamp(state.cy, minY, maxY) end
end

function Camera.SetViewport(vx0, vy0, vw, vh)
    state.vx0 = vx0 or 0
    state.vy0 = vy0 or 0
    state.vw = max(1, vw or 360)
    state.vh = max(1, vh or 664)
end

function Camera.SetState(cx, cy, z)
    if cx then state.cx = cx end
    if cy then state.cy = cy end
    if z then
        state.z = Clamp(z, 3.5, 5.5)
        state.targetZ = state.z
        state.snapT = 0
    end
    state.vx, state.vy = 0, 0
    focus.active = false
    local minX, maxX, minY, maxY = Bounds(state.z)
    state.cx = Clamp(state.cx, minX, maxX)
    state.cy = Clamp(state.cy, minY, maxY)
end

function Camera.GetState()
    return state.cx, state.cy, state.z
end

function Camera.Origin()
    local ox = floor(state.vx0 + state.vw * 0.5 - state.cx * state.z + 0.5)
    local oy = floor(state.vy0 + state.vh * 0.5 - state.cy * state.z + 0.5)
    return ox, oy, state.z
end

function Camera.ToScreen(wx, wy)
    local ox, oy, z = Camera.Origin()
    return ox + wx * z, oy + wy * z
end

function Camera.ToWorld(sx, sy)
    local ox, oy, z = Camera.Origin()
    return (sx - ox) / z, (sy - oy) / z
end

function Camera.FocusTo(wx, wy, dur)
    dur = dur or 0.5
    focus.sx, focus.sy = state.cx, state.cy
    local minX, maxX, minY, maxY = Bounds(state.z)
    focus.tx = Clamp(wx, minX, maxX)
    focus.ty = Clamp(wy, minY, maxY)
    focus.t = 0
    focus.dur = max(0.05, dur)
    focus.active = true
    state.vx, state.vy = 0, 0
end

function Camera.IsDragging()
    return state.dragging or state.pinch
end

function Camera.IsVisible(wx, wy, ww, wh, padPx)
    padPx = padPx or 16
    local halfW = state.vw * 0.5 / state.z + padPx
    local halfH = state.vh * 0.5 / state.z + padPx
    return (wx + ww >= state.cx - halfW) and (wx <= state.cx + halfW)
       and (wy + wh >= state.cy - halfH) and (wy <= state.cy + halfH)
end

local function PushVelSample(dx, dy)
    vhead = (vhead % VHIST_N) + 1
    vhist[vhead].dx = dx
    vhist[vhead].dy = dy
    vhist[vhead].t = state.t
end

local function ClearVelHist()
    for i = 1, VHIST_N do vhist[i].t = -99 end
end

local function CalcReleaseVel()
    local cutoff = state.t - 0.08
    local sdx, sdy = 0, 0
    local minT, maxT = state.t, -99
    local cnt = 0
    for i = 1, VHIST_N do
        local s = vhist[i]
        if s.t >= cutoff then
            sdx = sdx + s.dx
            sdy = sdy + s.dy
            if s.t < minT then minT = s.t end
            if s.t > maxT then maxT = s.t end
            cnt = cnt + 1
        end
    end
    if cnt == 0 then return 0, 0 end
    local span = max(0.016, maxT - minT + 0.016)
    return (-sdx / state.z) / span, (-sdy / state.z) / span
end

function Camera.OnPointerDown(id, x, y)
    id = id or 1
    focus.active = false
    state.vx, state.vy = 0, 0
    local p = FindPtr(id)
    if not p then
        for i = 1, PTR_MAX do
            if not ptrs[i].active then
                p = ptrs[i]
                break
            end
        end
    end
    if not p then return end
    p.active = true
    p.id = id
    p.x, p.y = x, y
    p.sx, p.sy = x, y

    local n = ActiveCount()
    if n == 1 then
        state.dragging = false
        state.pinch = false
        state.movedPx = 0
        ClearVelHist()
    elseif n == 2 then
        state.pinch = true
        state.dragging = false
        local p1, p2 = ptrs[1], ptrs[2]
        local d = sqrt((p1.x - p2.x) ^ 2 + (p1.y - p2.y) ^ 2)
        state.pinchDist0 = max(12, d)
        state.pinchZ0 = state.z
        local midX = (p1.x + p2.x) * 0.5
        local midY = (p1.y + p2.y) * 0.5
        state.pinchAnchorWx, state.pinchAnchorWy = Camera.ToWorld(midX, midY)
    end
end

function Camera.OnPointerMove(id, x, y)
    id = id or 1
    local p = FindPtr(id)
    if not p then return end
    local dx = x - p.x
    local dy = y - p.y
    p.x, p.y = x, y

    local n = ActiveCount()
    if n >= 2 and state.pinch then
        local p1, p2 = ptrs[1], ptrs[2]
        local dist = sqrt((p1.x - p2.x) ^ 2 + (p1.y - p2.y) ^ 2)
        local nz = Clamp(state.pinchZ0 * (dist / state.pinchDist0), 3.2, 5.8)
        state.z = nz
        state.targetZ = nz
        state.snapT = 0
        local midX = (p1.x + p2.x) * 0.5
        local midY = (p1.y + p2.y) * 0.5
        local ncx = state.pinchAnchorWx - (midX - (state.vx0 + state.vw * 0.5)) / nz
        local ncy = state.pinchAnchorWy - (midY - (state.vy0 + state.vh * 0.5)) / nz
        local minX, maxX, minY, maxY, lx, ly = Bounds(nz)
        state.cx = lx and minX or Clamp(ncx, minX - 20, maxX + 20)
        state.cy = ly and minY or Clamp(ncy, minY - 20, maxY + 20)
        return
    end

    if n == 1 and not state.pinch then
        local totalMove = sqrt((x - p.sx) ^ 2 + (y - p.sy) ^ 2)
        if totalMove > state.movedPx then state.movedPx = totalMove end
        if not state.dragging and state.movedPx > 6 then
            state.dragging = true
        end
        if state.dragging then
            local minX, maxX, minY, maxY, lx, ly = Bounds(state.z)
            if not lx then
                local rx = ((state.cx < minX and dx > 0) or (state.cx > maxX and dx < 0)) and 0.35 or 1.0
                state.cx = state.cx - (dx / state.z) * rx
            end
            if not ly then
                local ry = ((state.cy < minY and dy > 0) or (state.cy > maxY and dy < 0)) and 0.35 or 1.0
                state.cy = state.cy - (dy / state.z) * ry
            end
            PushVelSample(dx, dy)
        end
    end
end

function Camera.OnPointerUp(id, x, y)
    id = id or 1
    local p = FindPtr(id)
    if p then
        p.x, p.y = x, y
        p.active = false
    end

    local rem = ActiveCount()
    if state.pinch and rem < 2 then
        state.pinch = false
        local snapped = Clamp(floor(state.z * 2 + 0.5) * 0.5, 3.5, 5.5)
        if abs(state.z - snapped) > 0.001 then
            state.targetZ = snapped
            state.snapFromZ = state.z
            state.snapT = 0.15
            state.snapDur = 0.15
        end
        if rem == 1 then
            local alive = ptrs[1].active and ptrs[1] or ptrs[2]
            alive.sx, alive.sy = alive.x, alive.y
            state.movedPx = 99 -- 捏合退回单指不触发点击
        end
        return "pinch"
    end

    if rem == 0 then
        if state.dragging then
            state.dragging = false
            local minX, maxX, minY, maxY, lx, ly = Bounds(state.z)
            local rvx, rvy = CalcReleaseVel()
            state.vx = lx and 0 or rvx
            state.vy = ly and 0 or rvy
            return "drag"
        elseif state.movedPx <= 6 then
            local dtTap = state.t - state.lastTapT
            local dTap = sqrt((x - state.lastTapX) ^ 2 + (y - state.lastTapY) ^ 2)
            if dtTap <= 0.30 and dTap <= 22 then
                state.lastTapT = -99
                Camera.Reset()
                return "doubletap"
            end
            state.lastTapT = state.t
            state.lastTapX, state.lastTapY = x, y
            return "tap"
        end
    end
    return nil
end

function Camera.OnPointerCancel(id)
    local p = FindPtr(id or 1)
    if p then p.active = false end
    if ActiveCount() == 0 then
        state.dragging = false
        state.pinch = false
    end
end

function Camera.OnWheel(dy)
    if not dy or dy == 0 then return end
    focus.active = false
    local step = (dy > 0) and 0.5 or -0.5
    local nz = Clamp(state.targetZ + step, 3.5, 5.5)
    if nz ~= state.targetZ then
        state.snapFromZ = state.z
        state.targetZ = nz
        state.snapDur = 0.12
        state.snapT = 0.12
    end
end

function Camera.Tick(dt)
    state.t = state.t + dt

    -- 缩放吸附
    if state.snapT > 0 then
        state.snapT = max(0, state.snapT - dt)
        local u = 1 - (state.snapT / max(0.01, state.snapDur))
        state.z = state.snapFromZ + (state.targetZ - state.snapFromZ) * EaseInOut(u)
        if state.snapT <= 0 then
            state.z = state.targetZ
        end
    end

    -- 自动运镜
    if focus.active then
        focus.t = focus.t + dt
        local u = EaseInOut(min(1, focus.t / focus.dur))
        state.cx = focus.sx + (focus.tx - focus.sx) * u
        state.cy = focus.sy + (focus.ty - focus.sy) * u
        if focus.t >= focus.dur then
            focus.active = false
        end
        return
    end

    -- 惯性 + 越界弹簧拉回
    if ActiveCount() == 0 then
        local decay = exp(-5 * dt)
        if abs(state.vx) > 0 then
            state.cx = state.cx + state.vx * dt
            state.vx = state.vx * decay
            if abs(state.vx) < 5 then state.vx = 0 end
        end
        if abs(state.vy) > 0 then
            state.cy = state.cy + state.vy * dt
            state.vy = state.vy * decay
            if abs(state.vy) < 5 then state.vy = 0 end
        end

        local minX, maxX, minY, maxY, lx, ly = Bounds(state.z)
        if lx then
            state.cx = minX
            state.vx = 0
        elseif state.cx < minX then
            state.cx = state.cx + (minX - state.cx) * min(1, 12 * dt)
            state.vx = state.vx * 0.5
        elseif state.cx > maxX then
            state.cx = state.cx + (maxX - state.cx) * min(1, 12 * dt)
            state.vx = state.vx * 0.5
        end

        if ly then
            state.cy = minY
            state.vy = 0
        elseif state.cy < minY then
            state.cy = state.cy + (minY - state.cy) * min(1, 12 * dt)
            state.vy = state.vy * 0.5
        elseif state.cy > maxY then
            state.cy = state.cy + (maxY - state.cy) * min(1, 12 * dt)
            state.vy = state.vy * 0.5
        end
    end
end

return Camera
