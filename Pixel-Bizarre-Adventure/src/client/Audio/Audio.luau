--!strict
-- One place for music and sound effects.
--
-- Music: strictly one track at a time across Title <-> Hub <-> Battle. Asking
-- for the track that is already playing does nothing. Any new scene track
-- (via Audio.music or SoundService PBA_Music) stops all other music tracks so
-- scene transitions never overlap.
--
-- Effects: each cue owns one Sound that restarts when played again, so a
-- burst of the same cue never piles up inside SFX_COOLDOWN.
-- Any broken legacy ID (e.g. rbxassetid://203785492) is sanitized to a valid SFX.

local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

export type MusicCue = "Hub" | "Battle" | "Boss"
export type SfxCue =
	"Hit"
	| "HeavyHit"
	| "Guard"
	| "Dodge"
	| "QteMiss"
	| "Victory"
	| "Defeat"
	| "Crit"
	| "Perfect"
	| "Sprint"

local UNSET = "rbxassetid://0"
local BROKEN_AUDIO_ID = "rbxassetid://203785492"
local SFX_COOLDOWN = 0.06
local MUSIC_VOLUME = 0.35
local SFX_VOLUME = 0.6

local MUSIC: { [MusicCue]: string } = {
	Hub = "rbxassetid://9044949493", -- Hub, Act Map, stations, Hall and Activities (loop)
	Battle = "rbxassetid://108313683646320", -- Tutorial and Act fights (loop)
	Boss = "rbxassetid://71096548712027", -- Castle fights (loop)
}

local SFX: { [SfxCue]: string } = {
	Hit = "rbxassetid://114826990377864", -- a fighter takes damage
	HeavyHit = "rbxassetid://76662794569106", -- a heavy or finisher lands
	Guard = "rbxassetid://76232975295298", -- a fighter guards
	Dodge = "rbxassetid://74528226820775", -- an attack is dodged
	QteMiss = "rbxassetid://113851393729949", -- a timing check missed
	Victory = "rbxassetid://1845287239", -- fight won (one shot over the music)
	Defeat = "rbxassetid://1837769261", -- fight lost
	Crit = "rbxassetid://76662794569106", -- pitched heavy impact for crits
	Perfect = "rbxassetid://76232975295298", -- crisp pitched chime on 3/3 / Perfect QTE
	Sprint = "rbxassetid://74528226820775", -- pitched dash whoosh for Nigerundayo
}

local SFX_PITCH: { [SfxCue]: number } = {
	Crit = 1.28,
	Perfect = 1.45,
	Sprint = 1.35,
}

local Audio = {}

local folder: Folder? = nil
local musicCue: MusicCue? = nil
local musicSound: Sound? = nil
local effects: { [SfxCue]: Sound } = {}
local lastPlayed: { [SfxCue]: number } = {}
local activeMusicTracks: { [Sound]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function root(): Folder
	local existing = folder
	if existing and existing.Parent then
		return existing
	end
	local made = Instance.new("Folder")
	made.Name = "PBA_Audio"
	made.Parent = SoundService
	folder = made
	return made
end

local groups: { [string]: SoundGroup } = {}
local volumes = { master = 0.5, music = 0.7, sfx = 0.9 }
local muteWhenUnfocused = true
local windowFocused = true

local function effectiveMaster(): number
	return if (muteWhenUnfocused and not windowFocused) then 0 else volumes.master
end

local function applyGroupVolumes()
	local m = effectiveMaster()
	local musicGrp = groups.Music
	if musicGrp and musicGrp.Parent then
		musicGrp.Volume = m * volumes.music
	end
	local sfxGrp = groups.Sfx
	if sfxGrp and sfxGrp.Parent then
		sfxGrp.Volume = m * volumes.sfx
	end
end

local function group(name: "Music" | "Sfx"): SoundGroup
	local existing = groups[name]
	if existing and existing.Parent then
		return existing
	end
	local groupName = `PBA_{name}`
	local shared = SoundService:FindFirstChild(groupName)
	if shared and shared:IsA("SoundGroup") then
		shared.Volume = effectiveMaster() * (if name == "Music" then volumes.music else volumes.sfx)
		groups[name] = shared
		return shared
	end
	local made = Instance.new("SoundGroup")
	made.Name = groupName
	made.Volume = effectiveMaster() * (if name == "Music" then volumes.music else volumes.sfx)
	made.Parent = SoundService
	groups[name] = made
	return made
end

local function sanitizeSound(sound: Sound)
	if sound.SoundId == BROKEN_AUDIO_ID then
		sound.SoundId = SFX.Hit
	end
end

local function isMusicSound(sound: Sound): boolean
	if sound == musicSound then
		return true
	end
	local sg = sound.SoundGroup
	if sg == groups.Music or (sg ~= nil and sg.Name == "PBA_Music") then
		return true
	end
	local n = sound.Name
	if n == "HubMusic" or n == "TitleMusic" or string.sub(n, 1, 6) == "Music_" then
		return true
	end
	return false
end

local function stopOtherMusic(exceptSound: Sound?)
	for track in activeMusicTracks do
		if track ~= exceptSound and track.Parent then
			if track.IsPlaying then
				track:Stop()
			end
		end
	end
	for _, desc in SoundService:GetDescendants() do
		if desc:IsA("Sound") and desc ~= exceptSound and isMusicSound(desc) then
			if desc.IsPlaying then
				desc:Stop()
			end
			if desc.Parent == folder and desc ~= musicSound then
				desc:Destroy()
			end
		end
	end
end

local function watchSound(inst: Instance)
	if not inst:IsA("Sound") then
		return
	end
	sanitizeSound(inst)
	inst:GetPropertyChangedSignal("SoundId"):Connect(function()
		sanitizeSound(inst)
	end)
	if isMusicSound(inst) then
		activeMusicTracks[inst] = true
		if inst.IsPlaying then
			stopOtherMusic(inst)
		end
		inst.Played:Connect(function()
			if isMusicSound(inst) then
				if inst ~= musicSound then
					musicCue = nil
					musicSound = nil
				end
				stopOtherMusic(inst)
			end
		end)
	end
end

for _, desc in SoundService:GetDescendants() do
	watchSound(desc)
end
SoundService.DescendantAdded:Connect(watchSound)

UserInputService.WindowFocusReleased:Connect(function()
	windowFocused = false
	applyGroupVolumes()
end)
UserInputService.WindowFocused:Connect(function()
	windowFocused = true
	applyGroupVolumes()
end)

function Audio.setMuteWhenUnfocused(enabled: boolean)
	muteWhenUnfocused = enabled
	applyGroupVolumes()
end

-- Settings volumes, each 0 to 100.
function Audio.setVolumes(master: number, music: number, sfx: number)
	volumes.master = math.clamp(master, 0, 100) / 100
	volumes.music = math.clamp(music, 0, 100) / 100
	volumes.sfx = math.clamp(sfx, 0, 100) / 100
	group("Music")
	group("Sfx")
	applyGroupVolumes()
end

-- The group a Sound outside this module (for example the title's music)
-- should join so the player's volume settings reach it.
function Audio.groupFor(kind: "Music" | "Sfx"): SoundGroup
	return group(kind)
end

local function isSet(id: string?): boolean
	return id ~= nil and id ~= "" and id ~= UNSET and id ~= BROKEN_AUDIO_ID
end

-- Plays `cue` on loop, replacing any other track cleanly with zero overlap.
function Audio.music(cue: MusicCue?)
	if cue == musicCue and (cue == nil or (musicSound ~= nil and musicSound.Parent ~= nil and musicSound.IsPlaying)) then
		return
	end
	Audio.stopMusic()
	musicCue = cue
	if cue == nil then
		return
	end
	local id = MUSIC[cue]
	if not isSet(id) then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = `Music_{cue}`
	sound.SoundId = id
	sound.Looped = true
	sound.Volume = MUSIC_VOLUME
	sound.SoundGroup = group("Music")
	sound.Parent = root()
	musicSound = sound
	activeMusicTracks[sound] = true
	stopOtherMusic(sound)
	sound:Play()
end

function Audio.stopMusic()
	local sound = musicSound
	musicSound = nil
	musicCue = nil
	stopOtherMusic(nil)
	if sound then
		sound:Stop()
		sound:Destroy()
	end
end

-- Plays a one-shot effect. Unset cues and repeats inside the cooldown do nothing.
function Audio.sfx(cue: SfxCue)
	local id = SFX[cue]
	if not isSet(id) then
		return
	end
	local now = os.clock()
	local last = lastPlayed[cue]
	if last and now - last < SFX_COOLDOWN then
		return
	end
	lastPlayed[cue] = now
	local sound = effects[cue]
	if sound == nil or sound.Parent == nil then
		local made = Instance.new("Sound")
		made.Name = `Sfx_{cue}`
		made.SoundId = id
		made.Volume = SFX_VOLUME
		made.PlaybackSpeed = SFX_PITCH[cue] or 1
		made.SoundGroup = group("Sfx")
		made.Parent = root()
		effects[cue] = made
		sound = made
	end
	local playing = sound :: Sound
	playing.PlaybackSpeed = SFX_PITCH[cue] or 1
	playing.TimePosition = 0
	playing:Play()
end

-- What is loaded, for Studio checks: the music cue and how many Sounds exist.
function Audio.state(): (MusicCue?, number)
	local count = 0
	local existing = folder
	if existing then
		for _, child in existing:GetChildren() do
			if child:IsA("Sound") then
				count += 1
			end
		end
	end
	return musicCue, count
end

return Audio
