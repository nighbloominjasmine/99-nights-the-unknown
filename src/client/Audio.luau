--!strict
-- Audio: plays sound cues by name (Shared/SoundCues), on the client.
--
--   Audio.play("Chop", position)      one-shot, 3D at a point
--   Audio.play("UIClick")             one-shot, 2D
--   Audio.loop("CampfireLoop", part)  looping; returns a handle
--
-- Every sound belongs to a SoundGroup (SFX, Ambience, Music, UI, Voice) whose
-- volume comes from the player's settings. Cues with no sound are skipped
-- silently (Studio lists them once at startup).

local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local SoundCues = require(Shared.SoundCues)

local Audio = {}

local groups: { [string]: SoundGroup } = {}
local groupBase: { [string]: number } = {} -- set by settings
local groupDuck: { [string]: number } = {} -- set by gameplay (Silence, menus)
local master = 1
local overrides = Config.Sounds :: { [string]: string }

export type Loop = {
	sound: Sound?,
	setVolume: (self: Loop, v: number) -> (),
	setSpeed: (self: Loop, v: number) -> (),
	stop: (self: Loop) -> (),
}

local function refreshGroup(name: string)
	local g = groups[name]
	if g then
		g.Volume = master * (groupBase[name] or 1) * (groupDuck[name] or 1)
	end
end

function Audio.setMaster(v: number)
	master = math.clamp(v, 0, 1)
	for name in groups do
		refreshGroup(name)
	end
end

-- From settings: the player's chosen volume for a group.
function Audio.setGroupVolume(name: string, v: number)
	groupBase[name] = math.clamp(v, 0, 1)
	refreshGroup(name)
end

-- From gameplay: temporary scaling (e.g. The Silence fades ambience).
function Audio.duck(name: string, v: number)
	groupDuck[name] = math.clamp(v, 0, 1)
	refreshGroup(name)
end

function Audio.has(name: string): boolean
	local c = SoundCues.list[name]
	return c ~= nil and SoundCues.resolve(c, overrides) ~= nil
end

local anchor: Part? = nil
local function anchorPart(): Part
	-- One invisible anchored part holds the attachments for point sounds.
	if anchor and anchor.Parent then
		return anchor
	end
	local p = Instance.new("Part")
	p.Name = "AudioAnchor"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.1, 0.1, 0.1)
	p.CFrame = CFrame.new(0, -500, 0)
	p.Parent = Workspace.CurrentCamera
	anchor = p
	return p
end

local function make(name: string, at: (Vector3 | Instance)?): (Sound?, Attachment?)
	local c = SoundCues.list[name]
	if not c then
		return nil, nil
	end
	local id = SoundCues.resolve(c, overrides)
	if not id then
		return nil, nil
	end
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.Volume = c.volume
	local speed = SoundCues.speedFor(c, overrides)
	s.PlaybackSpeed = speed[1] + math.random() * (speed[2] - speed[1])
	s.Looped = c.looped == true
	s.SoundGroup = groups[c.group]
	local attachment: Attachment? = nil
	if at ~= nil and c.range then
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = math.max(4, c.range * 0.08)
		s.RollOffMaxDistance = c.range
		if typeof(at) == "Vector3" then
			local a = Instance.new("Attachment")
			a.Parent = anchorPart()
			a.WorldPosition = at
			attachment = a
			s.Parent = a
		else
			s.Parent = at :: Instance
		end
	else
		s.Parent = SoundService
	end
	return s, attachment
end

-- One-shot. `at` is a world position or an instance to follow.
function Audio.play(name: string, at: (Vector3 | Instance)?, volumeMult: number?): Sound?
	local s, attachment = make(name, at)
	if not s then
		return nil
	end
	local sound = s :: Sound
	if volumeMult then
		sound.Volume *= volumeMult
	end
	sound:Play()
	local holder: Instance = attachment or sound
	sound.Ended:Once(function()
		holder:Destroy()
	end)
	task.delay(30, function()
		if holder.Parent then
			holder:Destroy()
		end
	end)
	return sound
end

local function nullLoop(): Loop
	return {
		sound = nil,
		setVolume = function(_self: Loop, _v: number) end,
		setSpeed = function(_self: Loop, _v: number) end,
		stop = function(_self: Loop) end,
	}
end

-- Looping sound with a handle. Volume is relative to the cue's own volume.
function Audio.loop(name: string, at: (Vector3 | Instance)?): Loop
	local s, attachment = make(name, at)
	if not s then
		return nullLoop()
	end
	local sound = s :: Sound
	local base = sound.Volume
	sound.Looped = true
	sound.Volume = 0
	sound:Play()
	return {
		sound = sound,
		setVolume = function(_self: Loop, v: number)
			sound.Volume = base * math.max(0, v)
		end,
		setSpeed = function(_self: Loop, v: number)
			sound.PlaybackSpeed = v
		end,
		stop = function(_self: Loop)
			sound:Stop();
			(attachment or sound):Destroy()
		end,
	}
end

function Audio.init()
	for _, name in SoundCues.Groups do
		local g = SoundService:FindFirstChild(name)
		if not g or not g:IsA("SoundGroup") then
			local created = Instance.new("SoundGroup")
			created.Name = name
			created.Parent = SoundService
			g = created
		end
		groups[name] = g :: SoundGroup
		groupBase[name] = 1
		groupDuck[name] = 1
		refreshGroup(name)
	end

	-- Warm the cache for every cue that has a sound.
	task.spawn(function()
		local preload: { Instance } = {}
		for name in SoundCues.list do
			local s = make(name, nil)
			if s then
				table.insert(preload, s)
			end
		end
		pcall(function()
			ContentProvider:PreloadAsync(preload)
		end)
		for _, s in preload do
			s:Destroy()
		end
	end)

	if RunService:IsStudio() then
		local silent = SoundCues.silent(overrides)
		if #silent > 0 then
			print(string.format(
				"[Audio] %d sound cues have no audio yet (add ids in Config.Sounds): %s",
				#silent,
				table.concat(silent, ", ")
			))
		end
	end
end

return Audio
