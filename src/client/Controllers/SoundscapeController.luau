--!strict
-- SoundscapeController: everything you hear that nobody "did".
--
--   * Ambience: a day bed and a night bed crossfaded by darkness, wind that
--     follows Workspace.GlobalWind, and rain during storms.
--   * Campfires: a crackle loop on every HeatSource within earshot.
--   * Stings: a cue at dusk, at dawn, and when a night event begins.
--   * Music director: four layers (Calm, Tension, Chase, Boss). Exactly one
--     is wanted at a time, chosen from the time of day, the active event and
--     how hunted you are (MonsterController.threat). Layers crossfade, and a
--     layer must be wanted for a moment before it takes over, so music does
--     not flap on and off at the edge of a chase.
--
-- All of it is client-only and cosmetic. Cues without audio are silent.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local TimeUtil = require(Shared.TimeUtil)

local Audio = require(script.Parent.Parent.Audio)
local AtmosphereController = require(script.Parent.AtmosphereController)
local MonsterController = require(script.Parent.MonsterController)

local SoundscapeController = {}

local player = Players.LocalPlayer

local FIRE_RANGE = 80
local MUSIC_LAYERS = { "MusicCalm", "MusicTension", "MusicChase", "MusicBoss" }
local LAYER_GAIN: { [string]: number } = { MusicCalm = 0.7, MusicTension = 0.85, MusicChase = 1, MusicBoss = 1 }
local SWITCH_DELAY = 1.5 -- seconds a new layer must stay wanted before it takes over
local FADE_IN = 1.2 -- per second
local FADE_OUT = 0.5

type Bed = { loop: Audio.Loop, level: number }

local dayBed: Bed
local nightBed: Bed
local windBed: Bed
local rainBed: Bed
local layers: { [string]: Bed } = {}
local fires: { [BasePart]: Audio.Loop } = {}
local radioLoop: Audio.Loop? = nil

local currentLayer = "MusicCalm"
local wantedLayer = "MusicCalm"
local wantedSince = 0

local function bed(name: string): Bed
	return { loop = Audio.loop(name), level = 0 }
end

-- Eases a bed toward a level and applies it.
local function ease(b: Bed, target: number, dt: number, upRate: number, downRate: number)
	local rate = if target > b.level then upRate else downRate
	local delta = target - b.level
	local stepSize = rate * dt
	if math.abs(delta) <= stepSize then
		b.level = target
	else
		b.level += math.sign(delta) * stepSize
	end
	b.loop:setVolume(b.level)
end

local function myPosition(): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		return root.Position
	end
	local camera = Workspace.CurrentCamera
	return if camera then camera.CFrame.Position else nil
end

local function pickLayer(darkness: number): string
	local event = Workspace:GetAttribute("ActiveEvent")
	if event == "THE_SILENCE" then
		return "" -- nothing at all: the point of the night
	end
	local fear, bossNear = MonsterController.threat()
	if bossNear then
		return "MusicBoss"
	end
	if fear > 0.45 then
		return "MusicChase"
	end
	if darkness > 0.5 or fear > 0.1 or (typeof(event) == "string" and event ~= "") then
		return "MusicTension"
	end
	return "MusicCalm"
end

local function updateFires()
	local pos = myPosition()
	local keep: { [BasePart]: boolean } = {}
	if pos then
		for _, source in CollectionService:GetTagged("HeatSource") do
			if source:IsA("BasePart") and source:IsDescendantOf(Workspace) then
				if (source.Position - pos).Magnitude <= FIRE_RANGE then
					keep[source] = true
					if not fires[source] then
						local loop = Audio.loop("CampfireLoop", source)
						loop:setVolume(1)
						fires[source] = loop
					end
				end
			end
		end
	end
	for source, loop in fires do
		if not keep[source] then
			loop:stop()
			fires[source] = nil
		end
	end
end

-- The old camp radio hisses while a signal is being broadcast.
local function updateRadio()
	local broadcasting = Workspace:GetAttribute("ActiveEvent") == "ABANDONED_SIGNAL"
	if broadcasting and not radioLoop then
		for _, prompt in Workspace:GetDescendants() do
			if prompt:IsA("ProximityPrompt") and prompt.Name == "Radio" and prompt.Parent and prompt.Parent:IsA("BasePart") then
				local loop = Audio.loop("RadioStatic", prompt.Parent)
				loop:setVolume(1)
				radioLoop = loop
				break
			end
		end
	elseif not broadcasting and radioLoop then
		radioLoop:stop()
		radioLoop = nil
	end
end

function SoundscapeController.init()
	dayBed = bed("DayAmbience")
	nightBed = bed("NightAmbience")
	windBed = bed("Wind")
	rainBed = bed("Rain")
	for _, name in MUSIC_LAYERS do
		layers[name] = bed(name)
	end
end

function SoundscapeController.start()
	Workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		local phase = Workspace:GetAttribute("Phase")
		if phase == "Night" then
			Audio.play("DuskSting")
		elseif phase == "Day" then
			Audio.play("DawnSting")
		end
	end)
	Workspace:GetAttributeChangedSignal("ActiveEvent"):Connect(function()
		local event = Workspace:GetAttribute("ActiveEvent")
		if typeof(event) == "string" and event ~= "" then
			Audio.play("EventSting")
		end
		updateRadio()
	end)

	local slowAccum = 1
	RunService.Heartbeat:Connect(function(dt: number)
		local darkness = TimeUtil.darkness(AtmosphereController.getClock())
		local weather = Workspace:GetAttribute("Weather")

		-- Ambience beds.
		ease(dayBed, 1 - darkness, dt, 0.4, 0.4)
		ease(nightBed, darkness, dt, 0.4, 0.4)
		local wind = math.clamp((Workspace.GlobalWind.Magnitude - 4) / 26, 0, 1)
		ease(windBed, 0.25 + wind * 0.75, dt, 0.3, 0.3)
		ease(rainBed, if weather == "Storm" then 1 else 0, dt, 0.25, 0.25)

		-- Music: choose, wait for the choice to settle, crossfade.
		local now = os.clock()
		local want = pickLayer(darkness)
		if want ~= wantedLayer then
			wantedLayer = want
			wantedSince = now
		end
		-- Danger cuts in at once; calming down waits.
		local urgent = want == "MusicBoss" or (want == "MusicChase" and currentLayer ~= "MusicBoss")
		if want ~= currentLayer and (urgent or now - wantedSince >= SWITCH_DELAY) then
			currentLayer = want
		end
		for name, b in layers do
			local target = if name == currentLayer then (LAYER_GAIN[name] or 1) else 0
			ease(b, target, dt, FADE_IN, FADE_OUT)
		end

		slowAccum += dt
		if slowAccum >= 1 then
			slowAccum = 0
			updateFires()
		end
	end)
	updateRadio()
end

return SoundscapeController
