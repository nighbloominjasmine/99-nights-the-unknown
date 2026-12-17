--!strict
-- Effects: short-lived visual effects built only from textures that ship
-- with the Roblox client, so nothing needs uploading.
--
--   Effects.burst("chips", position)    particle bursts (see PRESETS)
--   Effects.shockwave(position, radius) expanding ground ring
--   Effects.glow(position, color)       rising soft glow (revive, level-up)
--   Effects.shake(0.6, 0.4)             camera shake (amount 0..1, seconds)
--   Effects.setReduced(true)            fewer particles (settings)
--   Effects.shakeEnabled                false when the player turns shake off

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Effects = {}

local TEX = {
	square = "rbxasset://textures/particles/SquareParticle.png",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	spark = "rbxasset://textures/particles/fire_sparks_main.dds",
	shock = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
	glow = "rbxasset://textures/particles/forcefield_glow_main.dds",
}

type Preset = {
	texture: string,
	count: number,
	color: ColorSequence,
	size: NumberSequence,
	transparency: NumberSequence,
	lifetime: NumberRange,
	speed: NumberRange,
	spread: number,
	acceleration: Vector3,
	drag: number,
	light: number?, -- LightEmission
	rotSpeed: NumberRange?,
	direction: Enum.NormalId?,
}

local function seq(a: Color3, b: Color3?): ColorSequence
	return ColorSequence.new(a, b or a)
end

local function nums(...: number): NumberSequence
	local values = { ... }
	local keys = {}
	for i, v in values do
		table.insert(keys, NumberSequenceKeypoint.new((i - 1) / math.max(1, #values - 1), v))
	end
	return NumberSequence.new(keys)
end

local GRAVITY = Vector3.new(0, -40, 0)

local PRESETS: { [string]: Preset } = {
	chips = { -- wood chips flying off a tree
		texture = TEX.square, count = 10, color = seq(Color3.fromRGB(150, 105, 60), Color3.fromRGB(110, 75, 45)),
		size = nums(0.35, 0.25), transparency = nums(0, 0, 1), lifetime = NumberRange.new(0.5, 0.9),
		speed = NumberRange.new(14, 24), spread = 70, acceleration = GRAVITY, drag = 1, rotSpeed = NumberRange.new(-300, 300),
	},
	stone = { -- grit and sparks off a rock
		texture = TEX.square, count = 9, color = seq(Color3.fromRGB(150, 150, 155), Color3.fromRGB(100, 100, 105)),
		size = nums(0.3, 0.2), transparency = nums(0, 0, 1), lifetime = NumberRange.new(0.4, 0.8),
		speed = NumberRange.new(14, 26), spread = 70, acceleration = GRAVITY, drag = 1, rotSpeed = NumberRange.new(-300, 300),
	},
	leaves = {
		texture = TEX.square, count = 8, color = seq(Color3.fromRGB(90, 130, 60), Color3.fromRGB(60, 95, 45)),
		size = nums(0.3, 0.2), transparency = nums(0, 0.2, 1), lifetime = NumberRange.new(0.8, 1.4),
		speed = NumberRange.new(4, 9), spread = 180, acceleration = Vector3.new(0, -6, 0), drag = 2, rotSpeed = NumberRange.new(-200, 200),
	},
	dust = { -- building, dismantling, heavy footfalls
		texture = TEX.smoke, count = 8, color = seq(Color3.fromRGB(150, 140, 125)),
		size = nums(2, 5), transparency = nums(0.55, 0.75, 1), lifetime = NumberRange.new(0.9, 1.6),
		speed = NumberRange.new(4, 9), spread = 180, acceleration = Vector3.new(0, 1.5, 0), drag = 3,
	},
	debris = { -- a structure torn apart
		texture = TEX.square, count = 22, color = seq(Color3.fromRGB(120, 85, 55), Color3.fromRGB(70, 50, 35)),
		size = nums(0.6, 0.4), transparency = nums(0, 0, 1), lifetime = NumberRange.new(0.8, 1.4),
		speed = NumberRange.new(18, 34), spread = 80, acceleration = GRAVITY, drag = 0.6, rotSpeed = NumberRange.new(-400, 400),
	},
	ichor = { -- a monster is hit: black, oily, faintly red
		texture = TEX.square, count = 12, color = seq(Color3.fromRGB(40, 5, 8), Color3.fromRGB(10, 0, 0)),
		size = nums(0.4, 0.15), transparency = nums(0, 0.1, 1), lifetime = NumberRange.new(0.35, 0.7),
		speed = NumberRange.new(12, 22), spread = 60, acceleration = GRAVITY, drag = 1.5, rotSpeed = NumberRange.new(-200, 200),
	},
	sparks = { -- traps, metal
		texture = TEX.spark, count = 14, color = seq(Color3.fromRGB(255, 200, 120), Color3.fromRGB(255, 120, 40)),
		size = nums(0.5, 0.1), transparency = nums(0, 1), lifetime = NumberRange.new(0.25, 0.5),
		speed = NumberRange.new(18, 30), spread = 80, acceleration = GRAVITY, drag = 2, light = 1,
	},
	embers = { -- campfire upgrade
		texture = TEX.spark, count = 26, color = seq(Color3.fromRGB(255, 190, 90), Color3.fromRGB(255, 90, 30)),
		size = nums(0.35, 0.05), transparency = nums(0, 1), lifetime = NumberRange.new(1, 2),
		speed = NumberRange.new(6, 14), spread = 35, acceleration = Vector3.new(0, 6, 0), drag = 1, light = 1, direction = Enum.NormalId.Top,
	},
	smoke = { -- monster vanishes, death
		texture = TEX.smoke, count = 14, color = seq(Color3.fromRGB(25, 25, 30)),
		size = nums(3, 8), transparency = nums(0.3, 0.6, 1), lifetime = NumberRange.new(1.2, 2.2),
		speed = NumberRange.new(2, 6), spread = 180, acceleration = Vector3.new(0, 2, 0), drag = 2,
	},
	sparkle = { -- rewards, rescue
		texture = TEX.sparkle, count = 18, color = seq(Color3.fromRGB(255, 230, 160), Color3.fromRGB(255, 255, 255)),
		size = nums(0.6, 0), transparency = nums(0, 1), lifetime = NumberRange.new(0.6, 1.2),
		speed = NumberRange.new(4, 10), spread = 180, acceleration = Vector3.new(0, 3, 0), drag = 2, light = 1,
	},
	breath = { -- cold breath (one puff)
		texture = TEX.smoke, count = 1, color = seq(Color3.fromRGB(235, 240, 245)),
		size = nums(0.3, 1.4), transparency = nums(0.75, 1), lifetime = NumberRange.new(0.9, 1.3),
		speed = NumberRange.new(1.5, 2.5), spread = 15, acceleration = Vector3.new(0, 0.6, 0), drag = 2,
	},
}

local reduced = false
local holder: Part? = nil

local function holderPart(): Part
	if holder and holder.Parent then
		return holder
	end
	local p = Instance.new("Part")
	p.Name = "EffectsAnchor"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.1, 0.1, 0.1)
	p.CFrame = CFrame.new(0, -500, 0)
	p.Parent = Workspace.CurrentCamera
	holder = p
	return p
end

function Effects.setReduced(on: boolean)
	reduced = on
end

-- A one-shot burst at a world position. `direction` aims the spray (default up).
function Effects.burst(name: string, position: Vector3, direction: Vector3?, scale: number?)
	local preset = PRESETS[name]
	if not preset then
		return
	end
	local a = Instance.new("Attachment")
	a.Parent = holderPart()
	local up = direction or Vector3.yAxis
	a.WorldCFrame = CFrame.lookAt(position, position + up) * CFrame.Angles(-math.pi / 2, 0, 0)
	local e = Instance.new("ParticleEmitter")
	e.Texture = preset.texture
	e.Color = preset.color
	local s = scale or 1
	if s ~= 1 then
		local keys = {}
		for _, k in preset.size.Keypoints do
			table.insert(keys, NumberSequenceKeypoint.new(k.Time, k.Value * s))
		end
		e.Size = NumberSequence.new(keys)
	else
		e.Size = preset.size
	end
	e.Transparency = preset.transparency
	e.Lifetime = preset.lifetime
	e.Speed = preset.speed
	e.SpreadAngle = Vector2.new(preset.spread, preset.spread)
	e.Acceleration = preset.acceleration
	e.Drag = preset.drag
	e.LightEmission = preset.light or 0
	e.LightInfluence = if preset.light then 0 else 1
	e.RotSpeed = preset.rotSpeed or NumberRange.new(0)
	e.Rotation = NumberRange.new(0, 360)
	e.EmissionDirection = preset.direction or Enum.NormalId.Top
	e.Rate = 0
	e.Parent = a
	local n = math.max(1, math.floor(preset.count * s * (if reduced then 0.4 else 1)))
	e:Emit(n)
	task.delay(preset.lifetime.Max + 0.2, function()
		a:Destroy()
	end)
end

-- An expanding ring on the ground (the King's slam, a structure collapsing).
function Effects.shockwave(position: Vector3, radius: number, color: Color3?)
	local ring = Instance.new("Part")
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = color or Color3.fromRGB(255, 170, 120)
	ring.Transparency = 0.35
	ring.Size = Vector3.new(0.2, 2, 2)
	ring.CFrame = CFrame.new(position + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace.CurrentCamera
	local info = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(ring, info, { Size = Vector3.new(0.2, radius * 2, radius * 2), Transparency = 1 }):Play()
	task.delay(0.6, function()
		ring:Destroy()
	end)
	Effects.burst("dust", position, nil, radius / 8)
end

-- A soft glow that rises and fades (revive, level-up).
function Effects.glow(position: Vector3, color: Color3)
	local a = Instance.new("Attachment")
	a.Parent = holderPart()
	a.WorldPosition = position
	local e = Instance.new("ParticleEmitter")
	e.Texture = TEX.glow
	e.Color = ColorSequence.new(color)
	e.Size = nums(2, 4)
	e.Transparency = nums(0.4, 1)
	e.Lifetime = NumberRange.new(0.8, 1.2)
	e.Speed = NumberRange.new(3, 6)
	e.SpreadAngle = Vector2.new(25, 25)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Rate = 0
	e.Parent = a
	e:Emit(if reduced then 4 else 10)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14
	light.Brightness = 2
	light.Parent = a
	TweenService:Create(light, TweenInfo.new(1.2), { Brightness = 0 }):Play()
	task.delay(1.4, function()
		a:Destroy()
	end)
	Effects.burst("sparkle", position)
end

-- Camera shake: the strongest active shake wins, decaying over its duration.
-- Applied after the default camera each frame, so it never accumulates.
Effects.shakeEnabled = true
type Shake = { amount: number, start: number, duration: number }
local shakes: { Shake } = {}
local shakeBound = false

local function shakeStep()
	local now = os.clock()
	local strength = 0
	for i = #shakes, 1, -1 do
		local sh = shakes[i]
		local k = (now - sh.start) / sh.duration
		if k >= 1 then
			table.remove(shakes, i)
		else
			strength = math.max(strength, sh.amount * (1 - k) * (1 - k))
		end
	end
	local camera = Workspace.CurrentCamera
	if strength <= 0 or not camera or not Effects.shakeEnabled then
		return
	end
	local a = strength * 0.035
	local t = now * 28
	camera.CFrame *= CFrame.Angles(math.noise(t, 3.1) * a, math.noise(t, 7.7) * a, math.noise(t, 11.3) * a * 0.5)
end

function Effects.shake(amount: number, duration: number)
	if amount <= 0 or duration <= 0 then
		return
	end
	if not shakeBound then
		shakeBound = true
		RunService:BindToRenderStep("FxShake", Enum.RenderPriority.Camera.Value + 2, shakeStep)
	end
	table.insert(shakes, { amount = math.min(amount, 1), start = os.clock(), duration = duration })
	if #shakes > 8 then
		table.remove(shakes, 1)
	end
end

return Effects
