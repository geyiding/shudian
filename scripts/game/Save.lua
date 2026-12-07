-- ============================================================================
-- Save.lua  双端存档 + 独立偏好文件
--
--  本地：save.json，每 30 秒自动保存 + 关键节点立即保存（开盒 / 升级 / 打烊 / 开店 / 切后台）
--  云端：clientCloud 三个 key —— has_save(整数标记) / save_meta(摘要) / save_body(存档体 JSON 字符串)
--        每 120 秒自动保存，仅在「启动云同步检查」通过后、局内未暂停时
--  启动：本地与云端同时核对 savedAt → saveSeq → 进度，谁领先读谁；云端读回本地时保留原时间戳
--  换设备防覆盖：无本地档时先探测云端；读取失败/超时（10 秒看门狗）→ 不建新号、不自动保存，
--               交给 UI 弹「云存档读取失败」：重试读取 / 开始新档（需再确认）
--  偏好：prefs.json（音乐 / 音效），与存档无关，任何时候都能读写
--  没有 clientCloud（编辑器预览 / 单机）时：云端视为未接入，只走本地
-- ============================================================================

local Config = require("game/Config")
local State = require("game/State")

local Save = {}

Save.FILE = "save.json"
Save.PREFS_FILE = "prefs.json"
local K_HAS, K_META, K_BODY = "shudian_has_save", "shudian_save_meta", "shudian_save_body"

Save.prefs = { music = true, sfx = true, skipBoxAnim = false }
Save.localAt = nil          -- 最近一次本地保存成功的时间（os.time）
Save.localFail = false
Save.cloudAt = nil
Save.cloudFail = false
Save.cloudReady = false     -- 启动云同步检查是否通过（通过才允许云端自动保存）
Save.cloudBusy = false
Save.cloudAvailable = false
Save.status = "boot"        -- boot / checking / ready / cloudfail
Save.localT, Save.cloudT = 0, 0
Save.tapNickname = nil      -- 线上读取到的 TapTap 账号昵称（可能为 nil）
Save.nickCache = {}         -- [tostring(uid)] = nickname

local reqId = 0             -- 云请求序号：看门狗超时后到达的旧回调直接丢弃
local watchdog = nil        -- { id, t, onTimeout }
local cb = {}               -- onLoaded(source) / onCloudFail() / onToast(msg)

-- ---------------------------------------------------------------- 工具
local function Now()
    return (os and os.time) and os.time() or 0
end

function Save.FormatTime(t)
    if not t then return nil end
    if os and os.date then return os.date("%H:%M:%S", t) end
    return tostring(t)
end

local function ReadJson(name)
    if not fileSystem or not fileSystem:FileExists(name) then return nil end
    local ok, tbl = pcall(function()
        local f = File(name, FILE_READ)
        if not f:IsOpen() then return nil end
        local s = f:ReadString()
        f:Close()
        return cjson.decode(s)
    end)
    if ok and type(tbl) == "table" then return tbl end
    print("[Save] 读取失败 " .. name .. " " .. tostring(tbl))
    return nil
end

local function WriteJson(name, tbl)
    local ok, err = pcall(function()
        local f = File(name, FILE_WRITE)
        if not f:IsOpen() then error("无法打开") end
        f:WriteString(cjson.encode(tbl))
        f:Close()
    end)
    if not ok then print("[Save] 写入失败 " .. name .. " " .. tostring(err)) end
    return ok
end

-- 谁更领先：savedAt → saveSeq → 进度；a 领先返回 true
function Save.IsAhead(a, b)
    if not b then return a ~= nil end
    if not a then return false end
    local at, bt = tonumber(a.savedAt) or 0, tonumber(b.savedAt) or 0
    if at ~= bt then return at > bt end
    local as, bs = tonumber(a.saveSeq) or 0, tonumber(b.saveSeq) or 0
    if as ~= bs then return as > bs end
    return State.ProgressScore(a) > State.ProgressScore(b)
end

-- ---------------------------------------------------------------- 偏好
function Save.LoadPrefs()
    local p = ReadJson(Save.PREFS_FILE)
    if p then
        Save.prefs.music = p.music ~= false
        Save.prefs.sfx = p.sfx ~= false
        Save.prefs.skipBoxAnim = p.skipBoxAnim == true
    end
    return Save.prefs
end

function Save.SavePrefs()
    return WriteJson(Save.PREFS_FILE, {
        music = Save.prefs.music,
        sfx = Save.prefs.sfx,
        skipBoxAnim = Save.prefs.skipBoxAnim == true,
    })
end

-- ---------------------------------------------------------------- 本地
-- extraBooks：顾客手里未结账的书（World.InFlightBooks），存档时视为回库
local function Snapshot(extraBooks, bump)
    local d = State.data
    if bump then
        local t = Now()
        d.savedAt = t
        d.lastOnline = t
        d.saveSeq = (d.saveSeq or 0) + 1
    end
    return State.Serialize(extraBooks)
end

function Save.SaveLocal(extraBooks)
    if Save.status ~= "ready" then return false end     -- 云读取失败未决时禁止写档
    local tbl = Snapshot(extraBooks, true)
    local ok = WriteJson(Save.FILE, tbl)
    Save.localFail = not ok
    if ok then Save.localAt = Now() end
    Save.localT = 0
    return ok, tbl
end

-- ---------------------------------------------------------------- 云端
local function StartWatchdog(id, onTimeout)
    watchdog = { id = id, t = 0, onTimeout = onTimeout }
end

local function EndWatchdog(id)
    if watchdog and watchdog.id == id then watchdog = nil end
end

-- 读取云端：done(ok, has, body)
local function FetchCloud(done)
    reqId = reqId + 1
    local id = reqId
    Save.cloudBusy = true
    StartWatchdog(id, function()
        Save.cloudBusy = false
        print("[Save] 云读取超时")
        done(false)
    end)
    local ok, err = pcall(function()
        clientCloud:BatchGet():Key(K_HAS):Key(K_META):Key(K_BODY):Fetch({
            ok = function(values, iscores)
                if id ~= reqId or not watchdog or watchdog.id ~= id then return end
                EndWatchdog(id)
                Save.cloudBusy = false
                values, iscores = values or {}, iscores or {}
                local has = (tonumber(iscores[K_HAS]) or 0) > 0
                local body = values[K_BODY]
                if type(body) == "string" then
                    local okd, t = pcall(cjson.decode, body)
                    body = okd and t or nil
                end
                if has and type(body) ~= "table" then
                    print("[Save] 云端有存档标记但存档体缺失")
                    done(false)
                    return
                end
                done(true, has, body)
            end,
            error = function(code, reason)
                if id ~= reqId or not watchdog or watchdog.id ~= id then return end
                EndWatchdog(id)
                Save.cloudBusy = false
                print("[Save] 云读取失败 " .. tostring(code) .. " " .. tostring(reason))
                done(false)
            end,
        })
    end)
    if not ok then
        EndWatchdog(id)
        Save.cloudBusy = false
        print("[Save] 云读取异常 " .. tostring(err))
        done(false)
    end
end

-- 写云端：done(ok)
local function PushCloud(tbl, done)
    if Save.cloudBusy then
        if done then done(false) end
        return
    end
    reqId = reqId + 1
    local id = reqId
    Save.cloudBusy = true
    local function finish(ok)
        Save.cloudBusy = false
        Save.cloudFail = not ok
        if ok then Save.cloudAt = Now() end
        if done then done(ok) end
    end
    StartWatchdog(id, function()
        print("[Save] 云保存超时")
        finish(false)
    end)
    local meta = { savedAt = tbl.savedAt, saveSeq = tbl.saveSeq, day = tbl.day, score = State.ProgressScore(tbl) }
    local ok, err = pcall(function()
        clientCloud:BatchSet()
            :SetInt(K_HAS, 1)
            :Set(K_META, meta)
            :Set(K_BODY, cjson.encode(tbl))
            :Save("书店存档", {
                ok = function()
                    if id ~= reqId or not watchdog or watchdog.id ~= id then return end
                    EndWatchdog(id)
                    finish(true)
                end,
                error = function(code, reason)
                    if id ~= reqId or not watchdog or watchdog.id ~= id then return end
                    EndWatchdog(id)
                    print("[Save] 云保存失败 " .. tostring(code) .. " " .. tostring(reason))
                    finish(false)
                end,
            })
    end)
    if not ok then
        EndWatchdog(id)
        print("[Save] 云保存异常 " .. tostring(err))
        finish(false)
    end
end

function Save.SaveCloud(extraBooks, done)
    if Save.status ~= "ready" or not Save.cloudAvailable or not Save.cloudReady then
        if done then done(false) end
        return
    end
    -- 本地与云端写同一份快照（同一 savedAt / saveSeq）
    local okLocal, tbl = Save.SaveLocal(extraBooks)
    if not okLocal then tbl = Snapshot(extraBooks, false) end
    Save.cloudT = 0
    PushCloud(tbl, done)
end

-- ---------------------------------------------------------------- 启动
local function LoadTable(tbl, source)
    State.Load(tbl)
    local offCoins, offSec = State.CalcOfflineReward(Now())
    State.data.lastOnline = Now()
    print(string.format("[Save] 读取%s存档：第%d天 金币%d savedAt=%s seq=%s 离线=%d", source, State.data.day,
        State.data.coins, tostring(State.data.savedAt), tostring(State.data.saveSeq), offCoins))
    if cb.onLoaded then cb.onLoaded(source, offCoins, offSec) end
end

local function NewGame()
    State.Load(nil)
    State.data.lastOnline = Now()
    print("[Save] 新存档")
    if cb.onLoaded then cb.onLoaded("new", 0, 0) end
end

-- 云检查 + 比对；localTbl 为 nil 时走「换设备防覆盖」逻辑
local function CloudCheck(localTbl)
    Save.status = "checking"
    FetchCloud(function(ok, has, body)
        if not ok then
            if localTbl then
                -- 有本地档：先玩本地，云端不自动保存（防止覆盖可能更领先的云档）
                Save.status = "ready"
                Save.cloudReady = false
                Save.cloudFail = true
                LoadTable(localTbl, "本地")
                if cb.onToast then cb.onToast("云存档未同步") end
            else
                Save.status = "cloudfail"
                if cb.onCloudFail then cb.onCloudFail() end
            end
            return
        end
        Save.cloudReady = true
        Save.status = "ready"
        if has and Save.IsAhead(body, localTbl) then
            LoadTable(body, "云端")
            -- 云端同步回本地：保留原时间戳
            local okW = WriteJson(Save.FILE, State.Serialize(nil))
            if okW then Save.localAt = Now() end
            Save.cloudAt = tonumber(body.savedAt)
        elseif localTbl then
            LoadTable(localTbl, "本地")
        else
            NewGame()
        end
    end)
end

-- callbacks: onLoaded(source) / onCloudFail() / onToast(msg)
function Save.Boot(callbacks)
    cb = callbacks or {}
    Save.cloudReady, Save.cloudFail, Save.cloudBusy = false, false, false
    Save.localFail = false
    Save.localT, Save.cloudT = 0, 0
    watchdog = nil
    Save.LoadPrefs()
    local localTbl = ReadJson(Save.FILE)
    Save.cloudAvailable = (clientCloud ~= nil)
    if not Save.cloudAvailable then
        Save.status = "ready"
        if localTbl then LoadTable(localTbl, "本地") else NewGame() end
        return
    end
    CloudCheck(localTbl)
end

-- 云读取失败弹窗：重试
function Save.RetryCloud()
    if Save.status ~= "cloudfail" then return end
    CloudCheck(ReadJson(Save.FILE))
end

-- 云读取失败弹窗：玩家显式确认开始新档
function Save.ForceNewGame()
    Save.status = "ready"
    Save.cloudReady = Save.cloudAvailable
    Save.cloudFail = false
    NewGame()
end

-- 设置页「保存游戏」：本地 + 云端同时写；云同步未通过时先补做检查（云端更领先则拒绝覆盖）
function Save.ManualSave(extraBooks, done)
    local okLocal = Save.SaveLocal(extraBooks)
    if not Save.cloudAvailable then
        if done then done(okLocal, nil) end
        return
    end
    if Save.cloudReady then
        Save.SaveCloud(extraBooks, function(okCloud) if done then done(okLocal, okCloud) end end)
        return
    end
    FetchCloud(function(ok, has, body)
        if not ok then
            Save.cloudFail = true
            if done then done(okLocal, false) end
            return
        end
        if has and Save.IsAhead(body, State.data) then
            Save.cloudFail = true
            if cb.onToast then cb.onToast("云端进度更新 重启游戏读取") end
            if done then done(okLocal, false) end
            return
        end
        Save.cloudReady = true
        Save.SaveCloud(extraBooks, function(okCloud) if done then done(okLocal, okCloud) end end)
    end)
end

-- 重置存档（设置页，已二次确认）
function Save.ResetAll(extraBooks)
    State.Load(nil)
    Save.SaveLocal(nil)
    if Save.cloudAvailable and Save.cloudReady then
        Save.SaveCloud(nil)
    end
end

-- ---------------------------------------------------------------- 排行榜与 TapTap 昵称（日营业额 / 历史最高 / 文学竞赛榜）
Save.BEST_REV_KEY = "shudian_best_rev"
Save.QUIZ_BEST_KEY = "shudian_quiz_best"

local function NormalizeNickUid(v)
    if v == nil then return nil end
    if type(v) == "number" then
        local iv = math.tointeger(v)
        if not iv then return nil end
        v = iv
    end
    local s = tostring(v):gsub("%D", "")
    if s == "" or s == "0" then return nil end
    return s
end

function Save.SelfUserId()
    if clientCloud then
        local ok, v = pcall(function() return clientCloud.userId end)
        local s = ok and NormalizeNickUid(v) or nil
        if s then return s end
    end
    if _G.GetUserId then
        local ok, v = pcall(_G.GetUserId)
        local s = ok and NormalizeNickUid(v) or nil
        if s then return s end
    end
    if _G.common and _G.common.get_user_id then
        local ok, v = pcall(_G.common.get_user_id)
        local s = ok and NormalizeNickUid(v) or nil
        if s then return s end
    end
    return nil
end

function Save.ResolveNicknames(uidList, onDone)
    local fn = _G.GetUserNickname
    local qList = {}
    local seen = {}
    for _, raw in ipairs(uidList or {}) do
        local sid = NormalizeNickUid(raw)
        if sid and not seen[sid] then
            seen[sid] = true
            if Save.nickCache[sid] == nil then
                qList[#qList + 1] = sid
            end
        end
    end
    if #qList == 0 or type(fn) ~= "function" then
        if onDone then onDone(Save.nickCache) end
        return
    end
    local okCall = pcall(fn, {
        userIds = qList,
        onSuccess = function(nicknames)
            for _, info in ipairs(nicknames or {}) do
                local sid = info and NormalizeNickUid(info.userId)
                local nk = info and type(info.nickname) == "string" and info.nickname or ""
                if sid and nk ~= "" then
                    Save.nickCache[sid] = nk
                end
            end
            if onDone then onDone(Save.nickCache) end
        end,
        onError = function()
            if onDone then onDone(Save.nickCache) end
        end,
    })
    if not okCall and onDone then
        onDone(Save.nickCache)
    end
end

function Save.ResolveSelfNickname(onDone)
    local sid = Save.SelfUserId()
    if not sid then
        if onDone then onDone(Save.tapNickname) end
        return
    end
    Save.ResolveNicknames({ sid }, function(cache)
        local nk = cache and cache[sid]
        if type(nk) == "string" and nk ~= "" then
            Save.tapNickname = nk
        end
        if onDone then onDone(Save.tapNickname) end
    end)
end

function Save.DailyRevKey()
    local ds = (os and os.date) and os.date("%Y%m%d") or "today"
    return "shudian_rev_" .. ds
end

function Save.SubmitDailyRevenue(rev, bestRev)
    if not clientCloud or not Save.cloudReady then return end
    rev = math.max(0, math.floor(tonumber(rev) or 0))
    bestRev = math.max(rev, math.floor(tonumber(bestRev) or 0))
    local dayKey = Save.DailyRevKey()
    pcall(function()
        clientCloud:BatchSet()
            :SetInt(dayKey, rev)
            :SetInt(Save.BEST_REV_KEY, bestRev)
            :Save("书店日营业额", { ok = function() end, error = function() end })
    end)
end

function Save.SubmitQuizScore(score)
    if not clientCloud or not Save.cloudReady then return end
    score = math.max(0, math.floor(tonumber(score) or 0))
    pcall(function()
        clientCloud:BatchSet()
            :SetInt(Save.QUIZ_BEST_KEY, score)
            :Save("金羽文会积分", { ok = function() end, error = function() end })
    end)
end

local function FetchRankByKey(key, done)
    if not clientCloud then
        if done then done(false, {}) end
        return
    end
    local ok, err = pcall(function()
        clientCloud:GetRankList(key, 0, 10, false, {
            ok = function(rankList)
                local out = {}
                local uids = {}
                local uid = clientCloud.userId
                for i, item in ipairs(rankList or {}) do
                    local id = item.userId or item.player or i
                    local sc = item.iscore and item.iscore[key] or 0
                    out[i] = {
                        rank = i,
                        uid = id,
                        nick = Save.nickCache[tostring(id)],
                        score = math.floor(tonumber(sc) or 0),
                        isMe = (uid ~= nil and id == uid),
                    }
                    uids[#uids + 1] = id
                end
                local function Finish(myR, myS)
                    Save.ResolveNicknames(uids, function(cache)
                        for i = 1, #out do
                            local nk = cache and cache[tostring(out[i].uid)]
                            if nk and nk ~= "" then out[i].nick = nk end
                        end
                        if done then done(true, out, myR, myS) end
                    end)
                end
                if uid and clientCloud.GetUserRank then
                    pcall(function()
                        clientCloud:GetUserRank(uid, key, {
                            ok = function(r, s) Finish(r, s and math.floor(tonumber(s) or 0) or nil) end,
                            error = function() Finish(nil, nil) end,
                        })
                    end)
                else
                    Finish(nil, nil)
                end
            end,
            error = function(code, reason)
                print("[Save] 排行榜获取失败 " .. tostring(code) .. " " .. tostring(reason))
                if done then done(false, {}) end
            end,
        })
    end)
    if not ok then
        print("[Save] 排行榜异常 " .. tostring(err))
        if done then done(false, {}) end
    end
end

-- mode: "daily" | "best" | "quiz"; done(ok, list, myRank, myScore)
function Save.FetchLeaderboard(mode, done)
    local key = Save.DailyRevKey()
    if mode == "best" then
        key = Save.BEST_REV_KEY
    elseif mode == "quiz" then
        key = Save.QUIZ_BEST_KEY
    end
    FetchRankByKey(key, done)
end

-- ---------------------------------------------------------------- 每帧（dt 已钳制）
-- running：局内且未暂停；getExtra：返回在途书列表的函数（只在真正存档时调用）
function Save.Update(dt, running, getExtra)
    if watchdog then
        watchdog.t = watchdog.t + dt
        if watchdog.t >= Config.CLOUD_TIMEOUT then
            local w = watchdog
            watchdog = nil
            reqId = reqId + 1
            w.onTimeout()
        end
    end
    if Save.status ~= "ready" then return end
    Save.localT = Save.localT + dt
    if Save.localT >= Config.AUTOSAVE_LOCAL then
        Save.SaveLocal(getExtra and getExtra() or nil)
    end
    if running and Save.cloudAvailable and Save.cloudReady and not Save.cloudBusy then
        Save.cloudT = Save.cloudT + dt
        if Save.cloudT >= Config.AUTOSAVE_CLOUD then
            Save.SaveCloud(getExtra and getExtra() or nil)
        end
    end
end

return Save
