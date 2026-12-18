--!strict
-- AtmosphereController: renders the sky, fog, colour grade and lightning on
-- each client from the server's Workspace attributes. (Ambient sound lives in
-- SoundscapeController; this only ducks it, e.g. during The Silence.)
--
-- Every frame it builds a "target look" from time of day + tonight's profile +
-- the active event, then eases the real Lighting values toward it. Events and
-- weather therefore blend in over a few seconds instead of snapping.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local TimeUtil = require(Shared.TimeUtil)

local Audio = require(script.Parent.Parent.Audio)

local AtmosphereController = {}

type Look = {
	brightness: number,
	exposure: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	density: number,
	haze: number,
	atmoColor: Color3,
	decay: Color3,
	tint: Color3,
	saturation: number,
	contrast: number,
	cloudCover: number,
	cloudDensity: number,
	cloudColor: Color3,
	ambienceVolume: number,
}

local PALETTES: { [string]: Color3 } = {
	Neutral = Color3.fromRGB(235, 238, 255),
	Cold = Color3.fromRGB(200, 218, 255),
	Sickly = Color3.fromRGB(215, 240, 205),
	Violet = Color3.fromRGB(228, 210, 255),
	Amber = Color3.fromRGB(255, 232, 205),
}

local DAY: Look = {
	brightness = 2.6,
	exposure = 0,
	ambient = Color3.fromRGB(70, 72, 80),
	outdoorAmbient = Color3.fromRGB(120, 122, 132),
	density = 0.3,
	haze = 1.2,
	atmoColor = Color3.fromRGB(196, 204, 210),
	decay = Color3.fromRGB(110, 122, 135),
	tint = Color3.fromRGB(255, 250, 242),
	saturation = -0.08,
	contrast = 0.06,
	cloudCover = 0.55,
	cloudDensity = 0.45,
	cloudColor = Color3.fromRGB(230, 230, 235),
	ambienceVolume = 1,
}

-- Night is dark but navigable: the moon and outdoor ambient never hit zero.
local NIGHT: Look = {
	brightness = 1.1,
	exposure = -0.15,
	ambient = Color3.fromRGB(24, 26, 36),
	outdoorAmbient = Color3.fromRGB(42, 48, 66),
	density = 0.36,
	haze = 2,
	atmoColor = Color3.fromRGB(58, 64, 82),
	decay = Color3.fromRGB(28, 32, 46),
	tint = Color3.fromRGB(220, 226, 255),
	saturation = -0.35,
	contrast = 0.14,
	cloudCover = 0.6,
	cloudDensity = 0.5,
	cloudColor = Color3.fromRGB(40, 44, 56),
	ambienceVolume = 1,
}

local DUSK_ATMO = Color3.fromRGB(214, 128, 82)
local DUSK_DECAY = Color3.fromRGB(150, 70, 60)

local function lerpNumber(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function blend(a: Look, b: Look, t: number): Look
	local out = table.clone(a)
	for key, va in a :: any do
		local vb = (b :: any)[key]
		if typeof(va) == "number" then
			(out :: any)[key] = lerpNumber(va, vb, t)
		else
			(out :: any)[key] = (va :: Color3):Lerp(vb, t)
		end
	end
	return out
end

local function attr(name: string, default: any): any
	local v = Workspace:GetAttribute(name)
	if v == nil then
		return default
	end
	return v
end

local function targetLook(clock: number): Look
	local darkness = TimeUtil.darkness(clock)
	local twilight = TimeUtil.twilight(clock)
	local look = blend(DAY, NIGHT, darkness)

	-- Dusk and dawn paint the horizon orange.
	look.atmoColor = look.atmoColor:Lerp(DUSK_ATMO, twilight * 0.6)
	look.decay = look.decay:Lerp(DUSK_DECAY, twilight * 0.6)

	-- Tonight's profile (weather is visible during the day too, faintly).
	local weather = attr("Weather", "Clear") :: string
	local nightFog = attr("NightFog", 0.36) :: number
	local moonlight = attr("Moonlight", 1) :: number
	local palette = PALETTES[attr("Palette", "Neutral") :: string] or PALETTES.Neutral

	look.density = lerpNumber(look.density, nightFog, darkness)
	look.outdoorAmbient = Color3.new(
		look.outdoorAmbient.R * lerpNumber(1, moonlight, darkness),
		look.outdoorAmbient.G * lerpNumber(1, moonlight, darkness),
		look.outdoorAmbient.B * lerpNumber(1, moonlight, darkness)
	)
	look.tint = look.tint:Lerp(palette, darkness)

	if weather == "Overcast" or weather == "Storm" then
		look.cloudCover = 0.86
		look.cloudDensity = 0.75
		look.brightness *= 0.75
		look.cloudColor = look.cloudColor:Lerp(Color3.fromRGB(70, 72, 80), 0.5)
	elseif weather == "Mist" then
		look.density = math.max(look.density, lerpNumber(0.42, nightFog, darkness))
		look.haze += 1
	elseif weather == "Clear" then
		look.cloudCover = 0.4
	end
	if weather == "Storm" then
		look.cloudCover = 0.95
		look.brightness *= 0.8
		look.saturation -= 0.1
	end

	-- Events (night only, but blend with darkness so dawn eases them out).
	local event = attr("ActiveEvent", "") :: string
	if event == "BLOOD_MOON" then
		local t = darkness
		look.tint = look.tint:Lerp(Color3.fromRGB(255, 140, 130), t)
		look.atmoColor = look.atmoColor:Lerp(Color3.fromRGB(120, 18, 18), t)
		look.decay = look.decay:Lerp(Color3.fromRGB(90, 8, 8), t)
		look.outdoorAmbient = look.outdoorAmbient:Lerp(Color3.fromRGB(80, 26, 26), t)
		look.cloudColor = look.cloudColor:Lerp(Color3.fromRGB(80, 10, 10), t)
		look.saturation += 0.25 * t
		look.contrast += 0.08 * t
	elseif event == "THE_FOG" then
		look.density = lerpNumber(look.density, 0.86, darkness)
		look.haze = lerpNumber(look.haze, 3.2, darkness)
		look.atmoColor = look.atmoColor:Lerp(Color3.fromRGB(110, 114, 122), darkness)
	elseif event == "THE_SILENCE" then
		look.saturation -= 0.3 * darkness
		look.ambienceVolume = 0
	elseif event == "POWER_OUTAGE" then
		look.exposure -= 0.15 * darkness
	elseif event == "THE_VOICES" then
		look.tint = look.tint:Lerp(Color3.fromRGB(205, 222, 255), darkness * 0.5)
		look.saturation -= 0.15 * darkness
	elseif event == "FINAL_WARNING" then
		look.tint = look.tint:Lerp(Color3.fromRGB(235, 215, 255), darkness * 0.6)
	end

	return look
end

------------------------------------------------------------------------------

local atmosphere: Atmosphere
local grade: ColorCorrectionEffect
local clouds: Clouds
local current: Look? = nil
local flashUntil = 0
local nextLightning = 0
local reduceFlashing = false

-- Settings: softer lightning for players sensitive to flashing.
function AtmosphereController.setReduceFlashing(on: boolean)
	reduceFlashing = on
end

local function ensure(parent: Instance, className: string, name: string): Instance
	local existing = parent:FindFirstChildOfClass(className :: any)
	if existing then
		return existing
	end
	local created = Instance.new(className :: any)
	created.Name = name
	created.Parent = parent
	return created
end

local function apply(look: Look, extraBrightness: number)
	Lighting.Brightness = look.brightness + extraBrightness
	Lighting.ExposureCompensation = look.exposure + extraBrightness * 0.4
	Lighting.Ambient = look.ambient
	Lighting.OutdoorAmbient = look.outdoorAmbient
	atmosphere.Density = look.density
	atmosphere.Haze = look.haze
	atmosphere.Color = look.atmoColor
	atmosphere.Decay = look.decay
	grade.TintColor = look.tint
	grade.Saturation = look.saturation
	grade.Contrast = look.contrast
	clouds.Cover = look.cloudCover
	clouds.Density = look.cloudDensity
	clouds.Color = look.cloudColor
end

-- Lights tagged "Flicker" (campfire, car headlight) waver organically.
local flickerLights: { [Light]: number } = {}
local function trackFlicker(inst: Instance)
	if inst:IsA("Light") then
		flickerLights[inst] = inst.Brightness
	end
end

function AtmosphereController.init()
	atmosphere = ensure(Lighting, "Atmosphere", "Atmosphere") :: Atmosphere
	grade = ensure(Lighting, "ColorCorrectionEffect", "Grade") :: ColorCorrectionEffect
	clouds = ensure(Workspace.Terrain, "Clouds", "Clouds") :: Clouds

	for _, light in CollectionService:GetTagged("Flicker") do
		trackFlicker(light)
	end
	CollectionService:GetInstanceAddedSignal("Flicker"):Connect(trackFlicker)
	CollectionService:GetInstanceRemovedSignal("Flicker"):Connect(function(inst)
		flickerLights[inst :: Light] = nil
	end)
end

function AtmosphereController.getClock(): number
	local phase = attr("Phase", "Day") :: string
	local started = attr("PhaseStart", 0) :: number
	local duration = attr("PhaseDuration", 1) :: number
	local alpha = (Workspace:GetServerTimeNow() - started) / math.max(duration, 1)
	return TimeUtil.clock(phase, alpha, Config.Time)
end

function AtmosphereController.start()
	local flickerAccum = 0
	local applyAccum = 1
	local flashWasOn = false
	RunService.RenderStepped:Connect(function(dt: number)
		local clock = AtmosphereController.getClock()
		Lighting.ClockTime = clock

		local target = targetLook(clock)
		local k = 1 - math.exp(-dt * 0.9) -- ~3 second ease
		current = if current then blend(current, target, k) else target
		local look = current :: Look

		-- Storm lightning: brief exposure spikes at random intervals.
		local now = os.clock()
		local extra = 0
		if attr("Weather", "") == "Storm" and TimeUtil.darkness(clock) > 0.3 then
			if now >= nextLightning then
				nextLightning = now + math.random(6, 18)
				flashUntil = now + 0.18
				task.delay(math.random() * 2 + 0.4, function()
					Audio.play("Thunder", nil, 0.6 + math.random() * 0.4)
				end)
			end
			if now < flashUntil then
				extra = 2.5 * ((flashUntil - now) / 0.18) * (if reduceFlashing then 0.3 else 1)
			end
		end
		-- Lighting is eased over seconds, so 20 writes a second look the same
		-- as 60 and cost a third. Lightning flashes still update every frame.
		applyAccum += dt
		if extra > 0 or applyAccum >= 1 / 20 or flashWasOn then
			applyAccum = 0
			apply(look, extra)
		end
		flashWasOn = extra > 0

		-- The Silence fades the whole ambience group out (and back at dawn).
		Audio.duck("Ambience", look.ambienceVolume)

		flickerAccum += dt
		if flickerAccum >= 1 / 20 then
			flickerAccum = 0
			for light, base in flickerLights do
				if light.Parent then
					local n = math.noise(now * 3.1, base * 10) * 0.35 + math.noise(now * 11, base) * 0.12
					light.Brightness = base * (1 + n)
				end
			end
		end
	end)
end

return AtmosphereController
