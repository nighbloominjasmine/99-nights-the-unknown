--!strict
-- MonsterModels: builds each monster's model on the client and animates it
-- procedurally (no animation assets): limbs swing around hip and shoulder
-- pivots, the Crawler's body undulates, the King raises its arms before a
-- slam. Models face -Z with the ground at y = 0, around the monster's root.

local MonsterModels = {}

export type Joint = {
	part: BasePart,
	base: CFrame, -- rest pose relative to the root
	pivot: Vector3, -- rotation point relative to the root
	role: string, -- LegL | LegR | ArmL | ArmR | Head | Body | Leg1..6 | Seg1..3 | Static
}

export type Rig = {
	kind: string,
	model: Model,
	joints: { Joint },
	eyes: { BasePart },
	phase: number,
}

local function add(rig: Rig, role: string, size: Vector3, base: CFrame, pivot: Vector3?, color: Color3, material: Enum.Material, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Name = role
	p.Parent = rig.model
	table.insert(rig.joints, { part = p, base = base, pivot = pivot or base.Position, role = role })
	return p
end

local function eye(rig: Rig, role: string, size: Vector3, base: CFrame, pivot: Vector3, color: Color3)
	local p = add(rig, role, size, base, pivot, color, Enum.Material.Neon)
	p.CastShadow = false
	table.insert(rig.eyes, p)
end

local function buildWatcher(rig: Rig, scale: number)
	local skin = Color3.fromRGB(20, 20, 23)
	local s = scale
	add(rig, "LegL", Vector3.new(0.7, 6, 0.7) * s, CFrame.new(-0.7 * s, 3 * s, 0), Vector3.new(-0.7, 6, 0) * s, skin, Enum.Material.Slate)
	add(rig, "LegR", Vector3.new(0.7, 6, 0.7) * s, CFrame.new(0.7 * s, 3 * s, 0), Vector3.new(0.7, 6, 0) * s, skin, Enum.Material.Slate)
	add(rig, "Body", Vector3.new(2, 4.2, 1.1) * s, CFrame.new(0, 8 * s, 0) * CFrame.Angles(math.rad(-6), 0, 0), Vector3.new(0, 6, 0) * s, skin, Enum.Material.Slate)
	add(rig, "ArmL", Vector3.new(0.5, 6.6, 0.5) * s, CFrame.new(-1.45 * s, 6.8 * s, 0), Vector3.new(-1.45, 9.9, 0) * s, skin, Enum.Material.Slate)
	add(rig, "ArmR", Vector3.new(0.5, 6.6, 0.5) * s, CFrame.new(1.45 * s, 6.8 * s, 0), Vector3.new(1.45, 9.9, 0) * s, skin, Enum.Material.Slate)
	add(rig, "Head", Vector3.new(1.3, 1.9, 1.2) * s, CFrame.new(0, 11.3 * s, 0), Vector3.new(0, 10.4, 0) * s, skin, Enum.Material.Slate)
	local eyeColor = Color3.fromRGB(235, 240, 255)
	eye(rig, "Head", Vector3.new(0.28, 0.16, 0.1) * s, CFrame.new(-0.3 * s, 11.6 * s, -0.62 * s), Vector3.new(0, 10.4, 0) * s, eyeColor)
	eye(rig, "Head", Vector3.new(0.28, 0.16, 0.1) * s, CFrame.new(0.3 * s, 11.6 * s, -0.62 * s), Vector3.new(0, 10.4, 0) * s, eyeColor)
end

local function buildCrawler(rig: Rig)
	local skin = Color3.fromRGB(46, 38, 36)
	add(rig, "Seg1", Vector3.new(2.2, 1.2, 2.4), CFrame.new(0, 1.3, -1.6), nil, skin, Enum.Material.Slate)
	add(rig, "Seg2", Vector3.new(2, 1.1, 2.2), CFrame.new(0, 1.2, 0.6), nil, skin, Enum.Material.Slate)
	add(rig, "Seg3", Vector3.new(1.4, 0.9, 2), CFrame.new(0, 1, 2.6), nil, skin, Enum.Material.Slate)
	add(rig, "Seg1", Vector3.new(1.6, 1, 1.4), CFrame.new(0, 1.5, -3.4), nil, skin, Enum.Material.Slate)
	eye(rig, "Seg1", Vector3.new(1, 0.22, 0.1), CFrame.new(0, 1.3, -4.12), Vector3.new(0, 1.3, -4.1), Color3.fromRGB(255, 50, 40))
	local i = 0
	for _, z in { -1.6, 0.6, 2.6 } do
		for _, side in { -1, 1 } do
			i += 1
			local attach = Vector3.new(side * 1, 1.1, z)
			add(rig, "Leg" .. i, Vector3.new(2.8, 0.3, 0.3), CFrame.new(side * 2.2, 0.8, z) * CFrame.Angles(0, 0, side * 0.45), attach, Color3.fromRGB(30, 26, 26), Enum.Material.Slate)
		end
	end
end

local function buildMimic(rig: Rig)
	local skin = Color3.fromRGB(188, 182, 174)
	add(rig, "Body", Vector3.new(3.6, 3.2, 3.6), CFrame.new(0, 3, 0.4), Vector3.new(0, 1.5, 0), skin, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	add(rig, "Head", Vector3.new(0.8, 3, 0.8), CFrame.new(0, 5.6, -0.7) * CFrame.Angles(math.rad(-25), 0, 0), Vector3.new(0, 4.4, 0), skin, Enum.Material.SmoothPlastic)
	add(rig, "Head", Vector3.new(1.4, 1.7, 1.4), CFrame.new(0, 7.2, -1.3), Vector3.new(0, 4.4, 0), skin, Enum.Material.SmoothPlastic)
	eye(rig, "Head", Vector3.new(0.25, 1.1, 0.1), CFrame.new(0, 7.1, -2.02), Vector3.new(0, 4.4, 0), Color3.fromRGB(255, 240, 220))
	add(rig, "ArmL", Vector3.new(0.45, 5.4, 0.45), CFrame.new(-2, 2.9, -0.5), Vector3.new(-2, 5.4, -0.5), skin, Enum.Material.SmoothPlastic)
	add(rig, "ArmR", Vector3.new(0.45, 5.4, 0.45), CFrame.new(2, 2.9, -0.5), Vector3.new(2, 5.4, -0.5), skin, Enum.Material.SmoothPlastic)
	add(rig, "LegL", Vector3.new(0.8, 2.2, 0.8), CFrame.new(-0.9, 1.1, 0.6), Vector3.new(-0.9, 2.2, 0.6), skin, Enum.Material.SmoothPlastic)
	add(rig, "LegR", Vector3.new(0.8, 2.2, 0.8), CFrame.new(0.9, 1.1, 0.6), Vector3.new(0.9, 2.2, 0.6), skin, Enum.Material.SmoothPlastic)
end

local function buildKing(rig: Rig)
	local bark = Color3.fromRGB(58, 44, 34)
	local moss = Color3.fromRGB(46, 70, 40)
	add(rig, "LegL", Vector3.new(8.5, 2.8, 2.8), CFrame.new(-2.6, 4.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Vector3.new(-2.6, 8.4, 0), bark, Enum.Material.Wood, Enum.PartType.Cylinder)
	add(rig, "LegR", Vector3.new(8.5, 2.8, 2.8), CFrame.new(2.6, 4.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Vector3.new(2.6, 8.4, 0), bark, Enum.Material.Wood, Enum.PartType.Cylinder)
	add(rig, "Body", Vector3.new(8, 9, 5), CFrame.new(0, 13, 0), Vector3.new(0, 8.4, 0), bark, Enum.Material.Wood)
	add(rig, "Body", Vector3.new(5, 3, 5.4), CFrame.new(-1.5, 16.5, 0.4), Vector3.new(0, 8.4, 0), moss, Enum.Material.LeafyGrass, Enum.PartType.Ball)
	add(rig, "ArmL", Vector3.new(2.2, 11, 2.2), CFrame.new(-5.4, 11.5, 0), Vector3.new(-5.4, 16.5, 0), bark, Enum.Material.Wood)
	add(rig, "ArmR", Vector3.new(2.2, 11, 2.2), CFrame.new(5.4, 11.5, 0), Vector3.new(5.4, 16.5, 0), bark, Enum.Material.Wood)
	add(rig, "Head", Vector3.new(3.8, 3.8, 3.4), CFrame.new(0, 19.6, -0.4), Vector3.new(0, 17.5, 0), bark, Enum.Material.Wood)
	for i, angle in { -40, -15, 15, 40 } do
		add(rig, "Head", Vector3.new(0.6, 6 - math.abs(i - 2.5), 0.6), CFrame.new(math.rad(angle) * 3, 23, 0) * CFrame.Angles(0, 0, math.rad(-angle)), Vector3.new(0, 17.5, 0), Color3.fromRGB(80, 66, 54), Enum.Material.Wood)
	end
	local glow = Color3.fromRGB(120, 255, 140)
	eye(rig, "Head", Vector3.new(0.7, 0.45, 0.2), CFrame.new(-0.9, 19.9, -2.15), Vector3.new(0, 17.5, 0), glow)
	eye(rig, "Head", Vector3.new(0.7, 0.45, 0.2), CFrame.new(0.9, 19.9, -2.15), Vector3.new(0, 17.5, 0), glow)
end

function MonsterModels.build(kind: string, scale: number): Rig
	local model = Instance.new("Model")
	model.Name = kind .. "Visual"
	local rig: Rig = { kind = kind, model = model, joints = {}, eyes = {}, phase = math.random() * 10 }
	if kind == "Crawler" then
		buildCrawler(rig)
	elseif kind == "Mimic" then
		buildMimic(rig)
	elseif kind == "King" then
		buildKing(rig)
	else
		buildWatcher(rig, scale)
	end
	return rig
end

local function rotateAbout(base: CFrame, pivot: Vector3, rotation: CFrame): CFrame
	return CFrame.new(pivot) * rotation * CFrame.new(-pivot) * base
end

local MOVING: { [string]: boolean } = {
	Wander = true, Investigate = true, Circle = true, Search = true, Chase = true,
	Retreat = true, Flee = true, Stalk = true, Charge = true,
}

-- Poses the rig for this frame.
--   speed: current ground speed (studs/s)
--   state: the server's State attribute
--   windup: 0..1 while an attack is being telegraphed, then 0
function MonsterModels.animate(rig: Rig, root: CFrame, state: string, speed: number, windup: number, attackKind: string, dt: number, t: number)
	local stride = if rig.kind == "Crawler" then 1.4 elseif rig.kind == "King" then 0.35 else 0.55
	if MOVING[state] then
		rig.phase += dt * speed * stride
	end
	local swing = math.sin(rig.phase)
	local amp = math.clamp(speed / 12, 0, 1)
	local still = state == "Watch" or state == "Lure" or state == "Stalk" or speed < 0.5
	local trapped = state == "Trapped" or state == "Stagger"
	local dying = state == "Dying"

	for i, j in rig.joints do
		local offset = CFrame.identity
		local role = j.role
		if dying then
			offset = CFrame.Angles(math.rad(-80), 0, 0) -- collapses forward
			j.part.CFrame = root * rotateAbout(j.base, Vector3.zero, offset)
			continue
		end
		if role == "LegL" then
			offset = CFrame.Angles(swing * 0.6 * amp, 0, 0)
		elseif role == "LegR" then
			offset = CFrame.Angles(-swing * 0.6 * amp, 0, 0)
		elseif role == "ArmL" or role == "ArmR" then
			local sign = if role == "ArmL" then -1 else 1
			local a = sign * swing * 0.5 * amp
			if windup > 0 then
				-- Raise the arms: forward for a strike, overhead for the King's slam.
				local lift = if attackKind == "Slam" then -2.8 else -1.7
				a = lift * windup
			end
			if trapped then
				a = math.sin(t * 20 + i) * 0.4
			end
			offset = CFrame.Angles(a, 0, sign * 0.05)
		elseif role == "Head" then
			-- Eerie tilt when watching; jitter when hurt or trapped.
			local tilt = if still then math.sin(t * 0.7) * 0.25 + 0.2 else 0
			if trapped then
				tilt = math.sin(t * 30) * 0.15
			end
			offset = CFrame.Angles(windup * -0.3, 0, tilt)
		elseif role == "Body" then
			local lean = if state == "Chase" or state == "Charge" then -0.25 else 0
			offset = CFrame.Angles(lean + windup * -0.15, 0, if still then math.sin(t * 1.3) * 0.03 else swing * 0.04 * amp)
		elseif string.sub(role, 1, 3) == "Leg" then
			-- Crawler legs scuttle around their body attachment.
			local n = tonumber(string.sub(role, 4)) or 1
			offset = CFrame.Angles(0, math.sin(rig.phase * 2 + n * 1.7) * 0.5 * amp, math.sin(rig.phase * 2 + n) * 0.2 * amp)
		elseif string.sub(role, 1, 3) == "Seg" then
			local n = tonumber(string.sub(role, 4)) or 1
			local sway = math.sin(rig.phase + n * 0.9) * 0.35 * amp
			j.part.CFrame = root * CFrame.new(sway, if windup > 0 then windup * 0.8 else 0, 0) * j.base
			continue
		end
		j.part.CFrame = root * rotateAbout(j.base, j.pivot, offset)
	end
end

function MonsterModels.setVisible(rig: Rig, visible: boolean)
	for _, j in rig.joints do
		j.part.Transparency = if visible then 0 else 1
	end
end

function MonsterModels.setEyeColor(rig: Rig, color: Color3)
	for _, e in rig.eyes do
		e.Color = color
	end
end

return MonsterModels
