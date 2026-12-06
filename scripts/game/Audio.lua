-- ============================================================================
-- Audio.lua  背景音乐与音效管理（兼容无音频设备的离线测试环境）
--   BGM 使用持久 Scene/Node 上的 SoundSource (SOUND_MUSIC)，Sound 设 looped=true
--   SFX 使用 autoRemoveMode=REMOVE_COMPONENT (SOUND_EFFECT)，按采样率计算 pitch
-- ============================================================================

local Audio = {}

local BGM_PATH = "audio/bgm_bookstore.mp3"
local SFX_PATHS = {
    coin = "audio/sfx/sfx_coin.mp3",
    page = "audio/sfx/sfx_page.mp3",
    page_turn = "audio/sfx/sfx_page_turn.mp3",
    doorbell = "audio/sfx/sfx_doorbell.mp3",
    juicer = "audio/sfx/sfx_juicer.mp3",
    ding = "audio/sfx/sfx_ding.mp3",
    box_charge = "audio/sfx/sfx_box_charge.mp3",
    box_open = "audio/sfx/sfx_box_open.mp3",
    rare = "audio/sfx/sfx_rare.mp3",
    click = "audio/sfx/sfx_click.mp3",
    order = "audio/sfx/sfx_order.mp3",
    tear = "audio/sfx/sfx_tear.mp3",
    omen = "audio/sfx/sfx_omen.mp3",
    showcase = "audio/sfx/sfx_showcase.mp3",
    expand = "audio/sfx/sfx_expand.mp3",
    card_flip = "audio/sfx/sfx_tear.mp3",
    sign = "audio/sfx/sfx_page.mp3",
    stock = "audio/sfx/sfx_page.mp3",
}

local BGM_GAIN = 0.50
local SFX_GAIN = 0.85

local audioScene_ = nil
local audioNode_ = nil
local bgmSource_ = nil
local soundCache_ = {}
local lastPlayed_ = {}
local curPrefs = { music = true, sfx = true }

local function HasEngineAudio()
    return audio ~= nil and cache ~= nil and Scene ~= nil
end

local function LoadSound(relPath)
    if not HasEngineAudio() then return nil end
    local s = soundCache_[relPath]
    if s ~= nil then return s or nil end
    local ok, res = pcall(function() return cache:GetResource("Sound", relPath) end)
    if ok and res then
        soundCache_[relPath] = res
        return res
    end
    soundCache_[relPath] = false
    return nil
end

local function NowTime()
    if time and time.elapsedTime then return time.elapsedTime end
    return os and os.clock and os.clock() or 0
end

function Audio.SyncPrefs(prefs)
    if prefs then
        curPrefs.music = prefs.music ~= false
        curPrefs.sfx = prefs.sfx ~= false
    end
    if not audio or not audio.SetMasterGain then return end
    pcall(function()
        audio:SetMasterGain(SOUND_MUSIC, curPrefs.music and BGM_GAIN or 0)
        audio:SetMasterGain(SOUND_EFFECT, curPrefs.sfx and SFX_GAIN or 0)
    end)
end

function Audio.Init(prefs)
    Audio.SyncPrefs(prefs)
    if not HasEngineAudio() then return end
    if not audioScene_ then
        audioScene_ = Scene()
        audioNode_ = audioScene_:CreateChild("AudioRoot")
    end
    local bgm = LoadSound(BGM_PATH)
    if bgm then
        bgm.looped = true
        if not bgmSource_ then
            bgmSource_ = audioNode_:CreateComponent("SoundSource")
            bgmSource_:SetSoundType(SOUND_MUSIC)
        end
        if not bgmSource_.playing then
            bgmSource_:Play(bgm, 0, 1.0)
        end
    end
end

function Audio.Play(name, gain, pitchVar)
    if not curPrefs.sfx or not HasEngineAudio() or not audioNode_ then return end
    local path = SFX_PATHS[name]
    if not path then return end
    local now = NowTime()
    local prev = lastPlayed_[name]
    if prev and (now - prev) < 0.06 then return end
    lastPlayed_[name] = now

    local snd = LoadSound(path)
    if not snd then return end
    local src = audioNode_:CreateComponent("SoundSource")
    if not src then return end
    src:SetSoundType(SOUND_EFFECT)
    src.autoRemoveMode = REMOVE_COMPONENT
    local freq = 0
    if pitchVar and pitchVar > 0 and snd.GetFrequency then
        local baseFreq = snd:GetFrequency()
        if baseFreq and baseFreq > 0 then
            freq = baseFreq * (1 + (math.random() * 2 - 1) * pitchVar)
        end
    end
    src:Play(snd, freq, gain or 0.85)
end

function Audio.Stop()
    if bgmSource_ then
        pcall(function() bgmSource_:StopImmediate() end)
        bgmSource_ = nil
    end
    audioNode_ = nil
    audioScene_ = nil
end

return Audio
