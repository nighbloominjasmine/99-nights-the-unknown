--!strict
-- MonsterModels: builds each monster's model on the client and animates it
-- procedurally (no animation assets).
--
-- Every rig is a small skeleton: bones (hips, spine, neck, head, jaw, upper
-- and lower limbs) each rotate about a pivot and carry their children, so a
-- Watcher's elbow bends while its shoulder swings and its jaw hangs open while
-- its head turns. Parts hang off bones. Models face -Z with the ground at
-- y = 0, around the monster's root. Geometry below is written at scale 1.
--
-- What makes them frightening, in order of importance:
--   * silhouettes that are almost human, and wrong: arms that reach the
--     shins, knees that bend backwards, necks that are too long
--   * faces: pale skulls, hollow eye sockets with pinpoint eyes, jaws that
--     drop open, rows of teeth
--   * eyes you can see through the fog in the dark (BillboardGui glows ignore
--     fog), so at night you first see two points of light between the trees
--   * motion: heads that slowly turn to follow YOU (further than a neck
--     should turn), stillness broken by violent twitches, jerky limbs
--
-- MonsterController drives animate() each frame and owns everything else.

local Workspace = game:GetService("Workspace")

local MonsterModels = {}

export type Bone = {
	name: string,
	parent: string?,
	pivot: Vector3, -- rest pose, rig space
}

export type Joint = {
	part: BasePart,
	base: CFrame, -- rest pose, rig space
	bone: string,
}

export type Rig = {
	kind: string,
	model: Model,
	scale: number,
	bones: { Bone },
	joints: { Joint },
	eyes: { BasePart },
	glows: { BillboardGui },
	glowDots: { Frame },
	eyeColor: Color3?,
	phase: number,
	headYaw: number,
	headPitch: number,
	twitchX: number,
	twitchZ: number,
	twitchUntil: number,
	nextTwitch: number,
	jaw: number, -- 0 closed .. 1 wide open (smoothed)
	face: CFrame, -- rest pose: just in front of the face, looking out of it
	faceSize: number,
	useBulk: boolean, -- true once in the Workspace (BulkMoveTo needs that)
	headPivot: Vector3?,
	xform: { [string]: CFrame },
	parts: { BasePart },
	cframes: { CFrame },
}

------------------------------------------------------------------------------
-- Building helpers
------------------------------------------------------------------------------

local function sc(rig: Rig, cf: CFrame): CFrame
	return cf - cf.Position + cf.Position * rig.scale
end

local function bone(rig: Rig, name: string, parent: string?, pivot: Vector3)
	table.insert(rig.bones, { name = name, parent = parent, pivot = pivot * rig.scale })
end

local function add(rig: Rig, boneName: string, size: Vector3, base: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	local uniform = size.X == size.Y and size.Y == size.Z
	if shape == Enum.PartType.Ball and not uniform then
		-- A Ball part is always a sphere; an oval needs a sphere mesh.
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	elseif shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = size * rig.scale
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Name = boneName
	p.Parent = rig.model
	local cf = sc(rig, base)
	p.CFrame = cf
	table.insert(rig.joints, { part = p, base = cf, bone = boneName })
	return p
end

-- A limb segment from a to b (rig space, scale 1), round-ish.
local function seg(rig: Rig, boneName: string, a: Vector3, b: Vector3, thickness: number, color: Color3, material: Enum.Material): BasePart
	local dir = b - a
	local mid = (a + b) / 2
	local up = if math.abs(dir.Unit.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	local cf = CFrame.lookAt(mid, b, up) * CFrame.Angles(-math.pi / 2, 0, 0)
	return add(rig, boneName, Vector3.new(thickness, dir.Magnitude, thickness), cf, color, material)
end

-- A glowing eye: a neon bead plus a fog-piercing glow you see from far away.
local function eye(rig: Rig, boneName: string, size: Vector3, base: CFrame, color: Color3, glowSize: number?)
	local p = add(rig, boneName, size, base, color, Enum.Material.Neon)
	p.CastShadow = false
	table.insert(rig.eyes, p)
	if glowSize then
		local gui = Instance.new("BillboardGui")
		gui.Name = "EyeGlow"
		gui.Size = UDim2.fromScale(glowSize * rig.scale, glowSize * rig.scale)
		gui.LightInfluence = 0
		gui.AlwaysOnTop = false
		gui.MaxDistance = 260
		gui.Adornee = p
		gui.Parent = p
		local halo = Instance.new("Frame")
		halo.AnchorPoint = Vector2.new(0.5, 0.5)
		halo.Position = UDim2.fromScale(0.5, 0.5)
		halo.Size = UDim2.fromScale(1, 1)
		halo.BackgroundColor3 = color
		halo.BackgroundTransparency = 0.82
		halo.BorderSizePixel = 0
		halo.Parent = gui
		local haloCorner = Instance.new("UICorner")
		haloCorner.CornerRadius = UDim.new(0.5, 0)
		haloCorner.Parent = halo
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Size = UDim2.fromScale(0.3, 0.3)
		dot.BackgroundColor3 = color
		dot.BackgroundTransparency = 0.05
		dot.BorderSizePixel = 0
		dot.Parent = halo
		local dotCorner = Instance.new("UICorner")
		dotCorner.CornerRadius = UDim.new(0.5, 0)
		dotCorner.Parent = dot
		table.insert(rig.glows, gui)
		table.insert(rig.glowDots, halo)
		table.insert(rig.glowDots, dot)
	end
end

-- A row of teeth along x in [-w/2, w/2] at height y, depth z. dir = -1 points down.
local function teeth(rig: Rig, boneName: string, count: number, w: number, y: number, z: number, len: number, dir: number, color: Color3)
	for i = 0, count - 1 do
		local x = if count == 1 then 0 else -w / 2 + w * i / (count - 1)
		local fang = (i == 1 or i == count - 2) and count >= 5
		local l = if fang then len * 1.7 else len * (0.75 + ((i * 37) % 5) * 0.08)
		add(rig, boneName, Vector3.new(0.07, l, 0.05), CFrame.new(x, y + dir * l / 2, z) * CFrame.Angles(0, 0, (i - (count - 1) / 2) * 0.04), color, Enum.Material.SmoothPlastic)
	end
end

local BONE = Color3.fromRGB(206, 198, 184)
local TOOTH = Color3.fromRGB(226, 220, 196)
local GUM = Color3.fromRGB(70, 12, 14)
local VOID = Color3.fromRGB(4, 4, 5)

------------------------------------------------------------------------------
-- The Watcher: a very tall, starved black figure with a pale skull face,
-- arms that hang to its shins, backwards knees and lank hair.
------------------------------------------------------------------------------

local function buildWatcher(rig: Rig)
	local skin = Color3.fromRGB(16, 16, 19)
	local rag = Color3.fromRGB(30, 27, 26)
	local slate = Enum.Material.Slate

	bone(rig, "Hips", nil, Vector3.new(0, 7.6, 0))
	bone(rig, "LegL", "Hips", Vector3.new(-0.62, 7.6, 0))
	bone(rig, "ShinL", "LegL", Vector3.new(-0.62, 4.0, 0))
	bone(rig, "LegR", "Hips", Vector3.new(0.62, 7.6, 0))
	bone(rig, "ShinR", "LegR", Vector3.new(0.62, 4.0, 0))
	bone(rig, "Spine", "Hips", Vector3.new(0, 8.0, 0))
	bone(rig, "ArmL", "Spine", Vector3.new(-1.02, 11.2, 0))
	bone(rig, "ForeL", "ArmL", Vector3.new(-1.05, 7.4, 0))
	bone(rig, "ArmR", "Spine", Vector3.new(1.02, 11.2, 0))
	bone(rig, "ForeR", "ArmR", Vector3.new(1.05, 7.4, 0))
	bone(rig, "Head", "Spine", Vector3.new(0, 11.7, 0))
	bone(rig, "Jaw", "Head", Vector3.new(0, 12.75, -0.05))

	-- Legs: thin, knobbly, ending in long clawed feet.
	for _, side in { -1, 1 } do
		local L = if side < 0 then "L" else "R"
		local x = side * 0.62
		add(rig, "Leg" .. L, Vector3.new(0.52, 3.6, 0.52), CFrame.new(x, 5.8, 0), skin, slate)
		add(rig, "Leg" .. L, Vector3.new(0.62, 0.62, 0.62), CFrame.new(x, 4.0, 0), skin, slate, Enum.PartType.Ball)
		add(rig, "Shin" .. L, Vector3.new(0.4, 3.6, 0.4), CFrame.new(x, 2.2, 0), skin, slate)
		add(rig, "Shin" .. L, Vector3.new(0.5, 0.28, 1.5), CFrame.new(x, 0.3, -0.45), skin, slate)
		for _, toe in { -0.16, 0.16 } do
			add(rig, "Shin" .. L, Vector3.new(0.1, 0.1, 0.8), CFrame.new(x + toe, 0.18, -1.45) * CFrame.Angles(0.25, 0, 0), BONE, Enum.Material.SmoothPlastic)
		end
	end

	-- Pelvis, waist and a chest you can see the ribs through.
	add(rig, "Hips", Vector3.new(1.35, 0.7, 0.7), CFrame.new(0, 7.75, 0), skin, slate)
	add(rig, "Spine", Vector3.new(0.85, 1.7, 0.55), CFrame.new(0, 8.85, 0.05), skin, slate)
	add(rig, "Spine", Vector3.new(1.75, 2.2, 0.9), CFrame.new(0, 10.45, 0.08), skin, slate)
	for i = 0, 4 do
		local y = 9.65 + i * 0.36
		add(rig, "Spine", Vector3.new(1.8 - i * 0.04, 0.11, 0.2), CFrame.new(0, y, -0.38) * CFrame.Angles(0.15, 0, 0), BONE, Enum.Material.SmoothPlastic)
	end
	add(rig, "Spine", Vector3.new(0.16, 1.7, 0.18), CFrame.new(0, 10.4, -0.46), BONE, Enum.Material.SmoothPlastic) -- sternum
	for i = 0, 6 do
		add(rig, "Spine", Vector3.new(0.3, 0.3, 0.3), CFrame.new(0, 8.3 + i * 0.47, 0.56), BONE, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	end
	for _, side in { -1, 1 } do
		add(rig, "Spine", Vector3.new(0.72, 0.72, 0.72), CFrame.new(side * 1.0, 11.3, 0.05), skin, slate, Enum.PartType.Ball)
	end

	-- Rags hanging from the hips.
	for i, x in { -0.5, -0.1, 0.35, 0.55 } do
		local z = if i % 2 == 0 then -0.36 else 0.36
		add(rig, "Hips", Vector3.new(0.38, 1.6 + (i % 3) * 0.5, 0.05), CFrame.new(x, 6.9 - (i % 3) * 0.25, z) * CFrame.Angles(0, 0, x * 0.2), rag, Enum.Material.Fabric)
	end

	-- Arms: far too long. Fingers are claws that reach the shins.
	for _, side in { -1, 1 } do
		local L = if side < 0 then "L" else "R"
		local x = side * 1.05
		add(rig, "Arm" .. L, Vector3.new(0.36, 3.8, 0.36), CFrame.new(x, 9.3, 0), skin, slate)
		add(rig, "Arm" .. L, Vector3.new(0.46, 0.46, 0.46), CFrame.new(x, 7.4, 0), skin, slate, Enum.PartType.Ball)
		add(rig, "Fore" .. L, Vector3.new(0.3, 3.9, 0.3), CFrame.new(x, 5.45, 0), skin, slate)
		add(rig, "Fore" .. L, Vector3.new(0.5, 0.75, 0.24), CFrame.new(x, 3.25, -0.02), skin, slate)
		for f = -1.5, 1.5 do
			add(rig, "Fore" .. L, Vector3.new(0.08, 1.9, 0.08), CFrame.new(x + f * 0.13, 2.0, -0.12 + math.abs(f) * 0.04) * CFrame.Angles(-0.28, 0, f * 0.05), BONE, Enum.Material.SmoothPlastic)
		end
	end

	-- Head: neck, a pale elongated skull, hollow sockets with pinpoint eyes.
	add(rig, "Head", Vector3.new(0.32, 1.0, 0.32), CFrame.new(0, 12.1, 0.12) * CFrame.Angles(-0.2, 0, 0), skin, slate)
	add(rig, "Head", Vector3.new(1.15, 1.55, 1.25), CFrame.new(0, 13.25, -0.08), BONE, Enum.Material.Concrete)
	add(rig, "Head", Vector3.new(1.0, 0.5, 1.1), CFrame.new(0, 14.1, 0.05), BONE, Enum.Material.Concrete) -- cranium
	for _, side in { -1, 1 } do
		add(rig, "Head", Vector3.new(0.36, 0.34, 0.08), CFrame.new(side * 0.27, 13.4, -0.71), VOID, Enum.Material.SmoothPlastic)
		eye(rig, "Head", Vector3.new(0.09, 0.09, 0.04), CFrame.new(side * 0.27, 13.37, -0.75), Color3.fromRGB(235, 240, 255), 0.9)
	end
	add(rig, "Head", Vector3.new(0.14, 0.3, 0.08), CFrame.new(0, 13.0, -0.72), VOID, Enum.Material.SmoothPlastic) -- nose hole
	add(rig, "Head", Vector3.new(0.82, 0.5, 0.06), CFrame.new(0, 12.6, -0.66), GUM, Enum.Material.SmoothPlastic) -- inside the mouth
	teeth(rig, "Head", 9, 0.74, 12.78, -0.7, 0.22, -1, TOOTH)
	-- Hair: long black strands over the back and sides of the skull.
	for i, x in { -0.55, -0.4, -0.2, 0.05, 0.25, 0.45, 0.58 } do
		local z = if math.abs(x) > 0.5 then -0.1 else 0.45
		add(rig, "Head", Vector3.new(0.14, 2.2 + (i % 3) * 0.6, 0.06), CFrame.new(x, 13.3 - (i % 3) * 0.3, z) * CFrame.Angles(0, 0, x * 0.12), VOID, Enum.Material.Fabric)
	end

	-- Jaw: hinged at the back, its own teeth pointing up.
	add(rig, "Jaw", Vector3.new(0.95, 0.32, 1.05), CFrame.new(0, 12.32, -0.24), BONE, Enum.Material.Concrete)
	teeth(rig, "Jaw", 8, 0.7, 12.48, -0.68, 0.2, 1, TOOTH)

	rig.face = CFrame.new(0, 13.0, -0.8)
	rig.faceSize = 1.6
end

------------------------------------------------------------------------------
-- The Crawler: a pale, wet, spider-shaped thing. Six long legs whose knees
-- stand above its body, a cluster of red eyes, mandibles that clack.
------------------------------------------------------------------------------

local function buildCrawler(rig: Rig)
	local skin = Color3.fromRGB(150, 126, 118)
	local dark = Color3.fromRGB(58, 44, 42)
	local wet = Enum.Material.SmoothPlastic

	bone(rig, "Hips", nil, Vector3.new(0, 1.8, 0))
	bone(rig, "Tail", "Hips", Vector3.new(0, 1.9, 0.5))
	bone(rig, "Head", "Hips", Vector3.new(0, 1.9, -2.0))
	bone(rig, "JawL", "Head", Vector3.new(-0.4, 1.6, -3.1))
	bone(rig, "JawR", "Head", Vector3.new(0.4, 1.6, -3.1))

	add(rig, "Hips", Vector3.new(2.3, 1.3, 2.5), CFrame.new(0, 1.85, -0.8), skin, wet, Enum.PartType.Ball)
	add(rig, "Tail", Vector3.new(2.1, 1.7, 3.0), CFrame.new(0, 2.15, 1.9) * CFrame.Angles(0.2, 0, 0), skin, wet, Enum.PartType.Ball)
	for i = 0, 5 do
		-- A ridge of spines down its back.
		local z = -1.6 + i * 0.7
		local b = if z > 0.4 then "Tail" else "Hips"
		add(rig, b, Vector3.new(0.16, 0.75 + (i % 2) * 0.3, 0.16), CFrame.new(0, 2.75 + (if z > 0.4 then 0.3 else 0), z) * CFrame.Angles(0.5, 0, 0), BONE, Enum.Material.SmoothPlastic)
	end
	for i = 0, 3 do
		-- Darker bands, like a body that was stitched from parts.
		local z = -1.2 + i * 1.0
		add(rig, if z > 0.4 then "Tail" else "Hips", Vector3.new(2.2, 0.12, 0.14), CFrame.new(0, 2.35 + (if z > 0.4 then 0.2 else 0), z), dark, wet)
	end

	-- Head: a blunt pale skull with six red eyes and a round mouth.
	add(rig, "Head", Vector3.new(1.5, 1.15, 1.4), CFrame.new(0, 1.95, -2.65), skin, wet, Enum.PartType.Ball)
	local eyeRed = Color3.fromRGB(255, 50, 40)
	for i, p in { Vector2.new(-0.24, 2.2), Vector2.new(0.24, 2.2), Vector2.new(-0.46, 2.06), Vector2.new(0.46, 2.06), Vector2.new(-0.12, 2.36), Vector2.new(0.12, 2.36) } do
		-- On the surface of the oval head (radii 0.75, 0.575, 0.7).
		local u, w = p.X / 0.75, (p.Y - 1.95) / 0.575
		local z = -2.65 - 0.7 * math.sqrt(math.max(0, 1 - u * u - w * w)) - 0.02
		eye(rig, "Head", Vector3.new(0.17, 0.17, 0.17), CFrame.new(p.X, p.Y, z), eyeRed, if i <= 2 then 0.7 else nil)
	end
	add(rig, "Head", Vector3.new(0.7, 0.5, 0.1), CFrame.new(0, 1.7, -3.32), GUM, wet, Enum.PartType.Ball)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		add(rig, "Head", Vector3.new(0.06, 0.18, 0.05), CFrame.new(math.cos(a) * 0.3, 1.7 + math.sin(a) * 0.2, -3.36) * CFrame.Angles(0, 0, a + math.pi / 2), TOOTH, Enum.Material.SmoothPlastic)
	end
	for _, side in { -1, 1 } do
		local b = if side < 0 then "JawL" else "JawR"
		add(rig, b, Vector3.new(0.18, 0.18, 1.2), CFrame.new(side * 0.48, 1.52, -3.6) * CFrame.Angles(0, side * 0.35, 0), dark, wet)
		add(rig, b, Vector3.new(0.12, 0.12, 0.55), CFrame.new(side * 0.3, 1.5, -4.25) * CFrame.Angles(0, side * -0.6, 0), BONE, Enum.Material.SmoothPlastic)
	end

	-- Six legs, each in two segments: up to a high knee, then down to a claw.
	local i = 0
	for _, z in { -1.6, -0.4, 0.8 } do
		for _, side in { -1, 1 } do
			i += 1
			local hip = Vector3.new(side * 1.05, 1.95, z)
			local knee = Vector3.new(side * 2.7, 3.7, z + (z * 0.25))
			local foot = Vector3.new(side * 3.6, 0.05, z + z * 0.55)
			bone(rig, "Leg" .. i, "Hips", hip)
			bone(rig, "Foot" .. i, "Leg" .. i, knee)
			seg(rig, "Leg" .. i, hip, knee, 0.26, skin, wet)
			add(rig, "Leg" .. i, Vector3.new(0.34, 0.34, 0.34), CFrame.new(knee), dark, wet, Enum.PartType.Ball)
			seg(rig, "Foot" .. i, knee, foot:Lerp(knee, 0.2), 0.2, skin, wet)
			seg(rig, "Foot" .. i, foot:Lerp(knee, 0.2), foot, 0.12, BONE, Enum.Material.SmoothPlastic)
		end
	end

	rig.face = CFrame.new(0, 2.0, -3.45)
	rig.faceSize = 1.3
end

------------------------------------------------------------------------------
-- The Mimic: from a distance, a lost survivor in a red flannel shirt. Closer,
-- the neck is too long, the arms too long, and the face is all smile.
------------------------------------------------------------------------------

local function buildMimic(rig: Rig)
	local skin = Color3.fromRGB(196, 186, 176)
	local shirt = Color3.fromRGB(118, 44, 40)
	local pants = Color3.fromRGB(46, 48, 56)
	local fabric = Enum.Material.Fabric
	local flesh = Enum.Material.SmoothPlastic

	bone(rig, "Hips", nil, Vector3.new(0, 3.5, 0))
	bone(rig, "LegL", "Hips", Vector3.new(-0.5, 3.5, 0))
	bone(rig, "ShinL", "LegL", Vector3.new(-0.5, 1.75, 0))
	bone(rig, "LegR", "Hips", Vector3.new(0.5, 3.5, 0))
	bone(rig, "ShinR", "LegR", Vector3.new(0.5, 1.75, 0))
	bone(rig, "Spine", "Hips", Vector3.new(0, 3.7, 0))
	bone(rig, "ArmL", "Spine", Vector3.new(-1.15, 5.8, 0))
	bone(rig, "ForeL", "ArmL", Vector3.new(-1.2, 3.5, 0))
	bone(rig, "ArmR", "Spine", Vector3.new(1.15, 5.8, 0))
	bone(rig, "ForeR", "ArmR", Vector3.new(1.2, 3.5, 0))
	bone(rig, "Neck1", "Spine", Vector3.new(0, 5.95, 0))
	bone(rig, "Neck2", "Neck1", Vector3.new(0, 6.95, 0))
	bone(rig, "Head", "Neck2", Vector3.new(0, 7.95, 0))
	bone(rig, "Jaw", "Head", Vector3.new(0, 8.45, 0.1))

	for _, side in { -1, 1 } do
		local L = if side < 0 then "L" else "R"
		local x = side * 0.5
		add(rig, "Leg" .. L, Vector3.new(0.75, 1.8, 0.75), CFrame.new(x, 2.6, 0), pants, fabric)
		add(rig, "Shin" .. L, Vector3.new(0.65, 1.6, 0.65), CFrame.new(x, 0.9, 0), pants, fabric)
		add(rig, "Shin" .. L, Vector3.new(0.7, 0.35, 1.1), CFrame.new(x, 0.18, -0.15), Color3.fromRGB(28, 24, 22), Enum.Material.Leather)
	end
	add(rig, "Spine", Vector3.new(1.8, 2.3, 0.95), CFrame.new(0, 4.85, 0), shirt, fabric)
	add(rig, "Spine", Vector3.new(0.55, 0.9, 0.98), CFrame.new(0.35, 4.3, -0.01), Color3.fromRGB(64, 18, 18), fabric) -- a dark stain
	add(rig, "Spine", Vector3.new(1.84, 0.1, 0.99), CFrame.new(0, 5.2, 0), Color3.fromRGB(40, 30, 30), fabric) -- flannel check
	add(rig, "Spine", Vector3.new(1.84, 0.1, 0.99), CFrame.new(0, 4.5, 0), Color3.fromRGB(40, 30, 30), fabric)

	for _, side in { -1, 1 } do
		local L = if side < 0 then "L" else "R"
		local x = side * 1.2
		add(rig, "Arm" .. L, Vector3.new(0.5, 2.4, 0.5), CFrame.new(x, 4.65, 0), shirt, fabric)
		add(rig, "Fore" .. L, Vector3.new(0.38, 2.1, 0.38), CFrame.new(x, 2.45, 0), skin, flesh)
		add(rig, "Fore" .. L, Vector3.new(0.42, 0.55, 0.2), CFrame.new(x, 1.15, 0), skin, flesh)
		for f = -1.5, 1.5 do
			-- Fingers that nearly brush the ground.
			add(rig, "Fore" .. L, Vector3.new(0.07, 0.9, 0.07), CFrame.new(x + f * 0.1, 0.5, -0.05) * CFrame.Angles(-0.2, 0, 0), skin, flesh)
		end
	end

	-- The neck: three pale segments that can bend like a snake's.
	add(rig, "Neck1", Vector3.new(0.42, 1.05, 0.42), CFrame.new(0, 6.45, 0), skin, flesh)
	add(rig, "Neck2", Vector3.new(0.38, 1.05, 0.38), CFrame.new(0, 7.45, 0), skin, flesh)
	add(rig, "Head", Vector3.new(0.34, 0.6, 0.34), CFrame.new(0, 8.15, 0), skin, flesh)

	-- The face: black eyes and a grin from ear to ear.
	add(rig, "Head", Vector3.new(1.0, 1.25, 1.05), CFrame.new(0, 8.95, -0.05), skin, flesh)
	for _, side in { -1, 1 } do
		add(rig, "Head", Vector3.new(0.24, 0.3, 0.06), CFrame.new(side * 0.24, 9.2, -0.58), VOID, flesh)
		eye(rig, "Head", Vector3.new(0.06, 0.06, 0.03), CFrame.new(side * 0.24, 9.18, -0.62), Color3.fromRGB(255, 240, 220), 0.6)
	end
	-- The grin runs from ear to ear, round the sides of the head.
	add(rig, "Head", Vector3.new(0.98, 0.34, 0.06), CFrame.new(0, 8.64, -0.6), GUM, flesh)
	for _, side in { -1, 1 } do
		add(rig, "Head", Vector3.new(0.06, 0.2, 0.55), CFrame.new(side * 0.5, 8.7, -0.3) * CFrame.Angles(0, 0, side * -0.25), GUM, flesh)
	end
	teeth(rig, "Head", 13, 0.94, 8.8, -0.64, 0.17, -1, TOOTH)
	for i, x in { -0.45, -0.25, 0.0, 0.3, 0.48 } do
		add(rig, "Head", Vector3.new(0.18, 1.1 + (i % 2) * 0.5, 0.06), CFrame.new(x, 9.25, 0.5), Color3.fromRGB(34, 26, 20), fabric)
	end
	add(rig, "Jaw", Vector3.new(0.9, 0.3, 0.95), CFrame.new(0, 8.36, -0.1), skin, flesh)
	teeth(rig, "Jaw", 12, 0.86, 8.48, -0.62, 0.15, 1, TOOTH)

	rig.face = CFrame.new(0, 8.95, -0.65)
	rig.faceSize = 1.25
end

------------------------------------------------------------------------------
-- The Forest King: a tree that learned to walk. Antlers of dead branches, a
-- bleached-wood skull for a face, and a glowing heart inside a cage of roots.
------------------------------------------------------------------------------

local function buildKing(rig: Rig)
	local bark = Color3.fromRGB(52, 40, 31)
	local darkBark = Color3.fromRGB(34, 26, 21)
	local moss = Color3.fromRGB(44, 66, 38)
	local wood = Enum.Material.Wood
	local glow = Color3.fromRGB(120, 255, 140)

	bone(rig, "Hips", nil, Vector3.new(0, 9.0, 0))
	bone(rig, "LegL", "Hips", Vector3.new(-2.6, 9.0, 0))
	bone(rig, "ShinL", "LegL", Vector3.new(-2.6, 4.6, 0))
	bone(rig, "LegR", "Hips", Vector3.new(2.6, 9.0, 0))
	bone(rig, "ShinR", "LegR", Vector3.new(2.6, 4.6, 0))
	bone(rig, "Spine", "Hips", Vector3.new(0, 9.5, 0))
	bone(rig, "ArmL", "Spine", Vector3.new(-5.0, 17.0, 0))
	bone(rig, "ForeL", "ArmL", Vector3.new(-5.6, 11.2, 0))
	bone(rig, "ArmR", "Spine", Vector3.new(5.0, 17.0, 0))
	bone(rig, "ForeR", "ArmR", Vector3.new(5.6, 11.2, 0))
	bone(rig, "Head", "Spine", Vector3.new(0, 18.6, 0))
	bone(rig, "Jaw", "Head", Vector3.new(0, 19.6, 0.6))

	for _, side in { -1, 1 } do
		local L = if side < 0 then "L" else "R"
		local x = side * 2.6
		add(rig, "Leg" .. L, Vector3.new(4.6, 2.7, 2.7), CFrame.new(x, 6.8, 0) * CFrame.Angles(0, 0, math.rad(90)), bark, wood, Enum.PartType.Cylinder)
		add(rig, "Shin" .. L, Vector3.new(4.4, 2.3, 2.3), CFrame.new(x, 2.5, 0) * CFrame.Angles(0, 0, math.rad(90)), bark, wood, Enum.PartType.Cylinder)
		for r = -1, 1 do
			-- Roots splay out of each foot like claws.
			local a = Vector3.new(x + r * 0.6, 0.9, -0.6)
			seg(rig, "Shin" .. L, a, a + Vector3.new(r * 1.6, -0.8, -2.4), 0.55, darkBark, wood)
		end
	end

	add(rig, "Hips", Vector3.new(6.4, 2.2, 4.0), CFrame.new(0, 9.6, 0), bark, wood)
	add(rig, "Spine", Vector3.new(8.0, 7.6, 5.0), CFrame.new(0, 14.2, 0.4), bark, wood)
	-- The chest is hollow: a dark cavity, a cage of roots, a living heart.
	add(rig, "Spine", Vector3.new(4.4, 4.6, 0.4), CFrame.new(0, 14.4, -2.0), VOID, Enum.Material.SmoothPlastic)
	local heart = add(rig, "Spine", Vector3.new(1.7, 1.9, 1.7), CFrame.new(0, 14.3, -1.7), glow, Enum.Material.Neon, Enum.PartType.Ball)
	heart.CastShadow = false
	table.insert(rig.eyes, heart)
	local heartLight = Instance.new("PointLight")
	heartLight.Name = "HeartLight"
	heartLight.Color = glow
	heartLight.Range = 20
	heartLight.Brightness = 2
	heartLight.Shadows = false
	heartLight.Parent = heart
	for i = -2, 2 do
		local x = i * 0.95
		seg(rig, "Spine", Vector3.new(x * 1.2, 16.9, -2.0), Vector3.new(x * 0.7, 12.0, -2.4), 0.45, darkBark, wood)
	end
	seg(rig, "Spine", Vector3.new(-2.4, 16.6, -2.2), Vector3.new(2.4, 16.6, -2.2), 0.5, darkBark, wood)
	seg(rig, "Spine", Vector3.new(-2.2, 12.1, -2.3), Vector3.new(2.2, 12.1, -2.3), 0.5, darkBark, wood)
	add(rig, "Spine", Vector3.new(5.0, 3.0, 5.4), CFrame.new(-2.2, 18.0, 0.6), moss, Enum.Material.LeafyGrass, Enum.PartType.Ball)
	add(rig, "Spine", Vector3.new(3.4, 2.2, 4.0), CFrame.new(2.8, 17.8, 0.8), moss, Enum.Material.LeafyGrass, Enum.PartType.Ball)
	for i = 0, 5 do
		-- Vines hanging off the shoulders.
		local x = -3.4 + i * 1.35
		add(rig, "Spine", Vector3.new(0.18, 3.5 + (i % 3) * 1.4, 0.18), CFrame.new(x, 15.4 - (i % 3) * 0.7, -1.6 + (i % 2) * 0.4), Color3.fromRGB(38, 58, 30), Enum.Material.Grass)
	end

	for _, side in { -1, 1 } do
		local L = if side < 0 then "L" else "R"
		local sx = side * 5.0
		seg(rig, "Arm" .. L, Vector3.new(sx, 17.2, 0), Vector3.new(side * 5.6, 11.2, 0), 2.1, bark, wood)
		add(rig, "Arm" .. L, Vector3.new(2.3, 2.3, 2.3), CFrame.new(side * 5.6, 11.2, 0), darkBark, wood, Enum.PartType.Ball)
		seg(rig, "Fore" .. L, Vector3.new(side * 5.6, 11.2, 0), Vector3.new(side * 5.9, 5.0, -0.6), 1.7, bark, wood)
		for f = -1, 1 do
			-- Branch fingers, longer than a person is tall.
			local a = Vector3.new(side * 5.9 + f * 0.5, 5.2, -0.6)
			seg(rig, "Fore" .. L, a, a + Vector3.new(f * 0.9 + side * 0.4, -3.6, -1.4), 0.4, darkBark, wood)
		end
	end

	-- Head: a bark skull behind a bleached mask, with antlers.
	add(rig, "Head", Vector3.new(4.0, 4.2, 3.8), CFrame.new(0, 21.0, 0.3), bark, wood)
	add(rig, "Head", Vector3.new(3.6, 3.4, 0.6), CFrame.new(0, 21.3, -1.75), BONE, Enum.Material.Wood)
	for _, side in { -1, 1 } do
		add(rig, "Head", Vector3.new(1.0, 0.95, 0.2), CFrame.new(side * 0.85, 21.9, -2.07), VOID, Enum.Material.SmoothPlastic)
		eye(rig, "Head", Vector3.new(0.34, 0.34, 0.1), CFrame.new(side * 0.85, 21.85, -2.18), glow, 2.2)
	end
	add(rig, "Head", Vector3.new(2.6, 0.9, 0.2), CFrame.new(0, 20.35, -2.07), GUM, Enum.Material.SmoothPlastic)
	teeth(rig, "Head", 8, 2.3, 20.75, -2.12, 0.55, -1, BONE)
	add(rig, "Jaw", Vector3.new(3.2, 1.1, 3.0), CFrame.new(0, 19.35, -0.8), BONE, Enum.Material.Wood)
	teeth(rig, "Jaw", 7, 2.2, 19.9, -2.1, 0.5, 1, BONE)
	for _, side in { -1, 1 } do
		-- Antlers: a main branch with two forks.
		local base = Vector3.new(side * 1.5, 22.9, 0.2)
		local mid = Vector3.new(side * 3.4, 26.0, 0.4)
		local tip = Vector3.new(side * 4.6, 29.6, 0.2)
		seg(rig, "Head", base, mid, 0.55, darkBark, wood)
		seg(rig, "Head", mid, tip, 0.42, darkBark, wood)
		seg(rig, "Head", mid, Vector3.new(side * 6.4, 27.0, -0.6), 0.36, darkBark, wood)
		seg(rig, "Head", tip, Vector3.new(side * 6.0, 30.8, 0.8), 0.28, darkBark, wood)
		seg(rig, "Head", tip, Vector3.new(side * 3.6, 31.6, -0.4), 0.28, darkBark, wood)
	end

	rig.face = CFrame.new(0, 21.0, -2.3)
	rig.faceSize = 4.5
end

function MonsterModels.build(kind: string, scale: number): Rig
	local model = Instance.new("Model")
	model.Name = kind .. "Visual"
	local rig: Rig = {
		kind = kind,
		model = model,
		scale = scale,
		bones = {},
		joints = {},
		eyes = {},
		glows = {},
		glowDots = {},
		eyeColor = nil,
		phase = math.random() * 10,
		headYaw = 0,
		headPitch = 0,
		twitchX = 0,
		twitchZ = 0,
		twitchUntil = 0,
		nextTwitch = 0,
		jaw = 0,
		face = CFrame.identity,
		faceSize = 1,
		useBulk = false,
		headPivot = nil,
		xform = {},
		parts = {},
		cframes = {},
	}
	if kind == "Crawler" then
		buildCrawler(rig)
	elseif kind == "Mimic" then
		buildMimic(rig)
	elseif kind == "King" then
		buildKing(rig)
	else
		buildWatcher(rig)
	end
	rig.face = sc(rig, rig.face)
	rig.faceSize *= scale
	for i, j in rig.joints do
		rig.parts[i] = j.part
		rig.cframes[i] = j.base
	end
	for _, b in rig.bones do
		if b.name == "Head" then
			rig.headPivot = b.pivot
		end
	end
	return rig
end

------------------------------------------------------------------------------
-- Animation
------------------------------------------------------------------------------

local MOVING: { [string]: boolean } = {
	Wander = true, Investigate = true, Circle = true, Search = true, Chase = true,
	Retreat = true, Flee = true, Stalk = true, Charge = true,
}
local TRACKS: { [string]: boolean } = {
	Watch = true, Lure = true, Stalk = true, Chase = true, Investigate = true, Circle = true,
	Search = true, Wander = true, Windup = true, Charge = true,
}

type Style = {
	stride: number, -- gait phase per stud
	legSwing: number,
	armSwing: number,
	chaseLean: number,
	headLimit: number, -- how far the head turns to follow you (radians)
	headSpeed: number,
	twitch: number, -- twitch strength
	reverseKnee: boolean,
}

local STYLES: { [string]: Style } = {
	Watcher = { stride = 0.42, legSwing = 0.55, armSwing = 0.25, chaseLean = -0.55, headLimit = 2.6, headSpeed = 2.2, twitch = 0.55, reverseKnee = true },
	Mimic = { stride = 0.75, legSwing = 0.6, armSwing = 0.45, chaseLean = -0.35, headLimit = 3.1, headSpeed = 5, twitch = 0.8, reverseKnee = false },
	King = { stride = 0.28, legSwing = 0.4, armSwing = 0.3, chaseLean = -0.3, headLimit = 1.0, headSpeed = 1.2, twitch = 0.15, reverseKnee = false },
	Crawler = { stride = 1.4, legSwing = 0.5, armSwing = 0, chaseLean = 0, headLimit = 1.2, headSpeed = 6, twitch = 0.35, reverseKnee = false },
}

local function rotX(a: number): CFrame
	return CFrame.Angles(a, 0, 0)
end

-- Poses the rig for this frame.
--   root: the monster's smoothed CFrame (ground level, facing -Z)
--   state: the server's State attribute
--   speed: current ground speed (studs/s)
--   windup: 0..1 while an attack is being telegraphed, then 0
--   look: where to stare (the local camera), or nil
function MonsterModels.animate(rig: Rig, root: CFrame, state: string, speed: number, windup: number, attackKind: string, dt: number, t: number, look: Vector3?)
	local style = STYLES[rig.kind] or STYLES.Watcher
	local s = rig.scale
	if MOVING[state] then
		rig.phase += dt * speed * style.stride / s
	end
	local swing = math.sin(rig.phase)
	local amp = math.clamp(speed / 12, 0, 1)
	local still = state == "Watch" or state == "Lure" or state == "Stalk" or speed < 0.5
	local trapped = state == "Trapped" or state == "Stagger"
	local dying = state == "Dying"
	local chasing = state == "Chase" or state == "Charge" or state == "Windup"

	-- Twitches: stillness broken by a violent jerk of the head.
	if t >= rig.nextTwitch then
		local strength = style.twitch * (if still then 1 else 0.6) * (if chasing then 1.3 else 1)
		rig.twitchX = (math.random() - 0.5) * strength
		rig.twitchZ = (math.random() - 0.5) * strength * 1.6
		rig.twitchUntil = t + 0.06 + math.random() * 0.1
		rig.nextTwitch = t + (if chasing then 0.4 + math.random() * 1.2 else 0.9 + math.random() * 3.2)
	end
	local twitching = t < rig.twitchUntil

	-- The head follows you.
	local wantYaw, wantPitch = 0, 0
	local headPivot = rig.headPivot
	if look and headPivot and TRACKS[state] and not dying then
		local d = root:PointToObjectSpace(look) - headPivot
		local flatDist = math.sqrt(d.X * d.X + d.Z * d.Z)
		if flatDist < 90 * s then
			wantYaw = math.clamp(math.atan2(-d.X, -d.Z), -style.headLimit, style.headLimit)
			wantPitch = math.clamp(math.atan2(d.Y, flatDist), -0.6, 0.6)
		end
	end
	local k = math.min(1, dt * style.headSpeed)
	rig.headYaw += (wantYaw - rig.headYaw) * k
	rig.headPitch += (wantPitch - rig.headPitch) * k

	-- The jaw: hangs slightly open, gapes when hunting, opens fully to strike.
	local wantJaw = if dying then 0.6 elseif windup > 0 then 0.4 + windup * 0.6 elseif chasing then 0.75 elseif state == "Stalk" or state == "Watch" then 0.15 else 0.08
	if trapped then
		wantJaw = 0.5 + math.sin(t * 25) * 0.4
	end
	rig.jaw += (wantJaw - rig.jaw) * math.min(1, dt * 8)

	local rot: { [string]: CFrame } = {}
	local jitter = if trapped then math.sin(t * 31) * 0.15 else 0

	if rig.kind == "Crawler" then
		local scuttle = if chasing then 1 else amp
		local bob = math.abs(math.sin(rig.phase * 2)) * 0.12 * scuttle
		rot.Hips = CFrame.new(math.sin(rig.phase) * 0.06 * scuttle, bob, 0) * CFrame.Angles(0, 0, math.sin(rig.phase * 2) * 0.05 * scuttle + jitter)
		if windup > 0 then
			-- Rears up before it lunges.
			rot.Hips = rot.Hips * CFrame.new(0, windup * 0.6, 0) * rotX(windup * 0.45)
		end
		rot.Tail = CFrame.Angles(math.sin(t * 2.2) * 0.06, math.sin(rig.phase) * 0.18 * scuttle, 0)
		local headTwitch = if twitching then CFrame.Angles(rig.twitchX, rig.twitchZ, 0) else CFrame.identity
		rot.Head = CFrame.Angles(rig.headPitch * 0.5, rig.headYaw, 0) * headTwitch
		local clack = rig.jaw * 0.6 + (if chasing then (math.sin(t * 28) * 0.5 + 0.5) * 0.35 else 0)
		rot.JawL = CFrame.Angles(0, clack, 0)
		rot.JawR = CFrame.Angles(0, -clack, 0)
		for n = 1, 6 do
			local side = if n % 2 == 1 then -1 else 1
			local group = (math.floor((n - 1) / 2) + (if side > 0 then 1 else 0)) % 2
			local p = rig.phase * 2 + group * math.pi
			local lift = math.max(0, math.sin(p)) * 0.45 * scuttle
			local sw = math.cos(p) * style.legSwing * scuttle
			if still and not chasing then
				-- At rest the legs keep shifting, as if tasting the ground.
				lift = math.max(0, math.sin(t * 3 + n * 1.9)) * 0.12
				sw = math.sin(t * 1.3 + n) * 0.08
			end
			if dying then
				lift, sw = 0.9, 0
			end
			rot["Leg" .. n] = CFrame.Angles(0, side * sw, side * lift + jitter)
			rot["Foot" .. n] = CFrame.Angles(0, 0, side * -lift * 0.6 - (if dying then side * 1.2 else 0))
		end
		if dying then
			rot.Hips = CFrame.new(0, -0.9, 0) * CFrame.Angles(0, 0, math.pi * 0.9)
		end
	else
		-- Bipeds: Watcher, Mimic, King.
		local legA = swing * style.legSwing * amp
		local bob = math.abs(math.cos(rig.phase)) * 0.12 * amp * s
		local breathe = math.sin(t * 1.6) * 0.02
		local lean = if chasing then style.chaseLean else (if still then -0.06 else -0.12 * amp)
		if windup > 0 then
			lean += (if attackKind == "Slam" then 0.25 else -0.15) * windup
		end

		local kneeRest = if style.reverseKnee then 0.55 else -0.12
		local thighRest = if style.reverseKnee then -0.3 else 0.06
		local drop = (1 - math.cos(0.3)) * 7.4 * s * (if style.reverseKnee then 1 else 0)
		rot.Hips = CFrame.new(0, -bob - drop, 0) * CFrame.Angles(0, swing * 0.05 * amp, 0)
		rot.LegL = rotX(thighRest + legA)
		rot.LegR = rotX(thighRest - legA)
		local kneeL = math.max(0, math.sin(rig.phase + 1.3)) * 0.7 * amp
		local kneeR = math.max(0, math.sin(rig.phase + 1.3 + math.pi)) * 0.7 * amp
		local kneeSign = if style.reverseKnee then 1 else -1
		rot.ShinL = rotX(kneeRest + kneeSign * kneeL)
		rot.ShinR = rotX(kneeRest + kneeSign * kneeR)

		rot.Spine = rotX(lean + breathe + (if twitching then rig.twitchX * 0.3 else 0)) * CFrame.Angles(0, 0, -swing * 0.04 * amp + jitter)

		-- Arms hang and sway; they reach forward when chasing, rise to strike.
		local armA = swing * style.armSwing * amp
		-- (A positive X rotation swings a hanging limb forward.)
		local reach = if chasing and windup == 0 then 0.9 + math.sin(t * 9) * 0.1 else 0
		local liftArm = if windup > 0 then (if attackKind == "Slam" then 2.9 else 1.9) * windup else 0
		for _, side in { -1, 1 } do
			local L = if side < 0 then "L" else "R"
			local a = (if side < 0 then -armA else armA) + reach + liftArm
			local splay = side * (0.08 + (if chasing then 0.12 else 0))
			if trapped then
				a = math.sin(t * 20 + side) * 0.5
			end
			rot["Arm" .. L] = CFrame.Angles(a - lean * 0.6, 0, splay)
			local elbow = if chasing then 0.5 else 0.15 + math.sin(t * 0.8 + side) * 0.05
			if windup > 0 then
				elbow = 0.9 * windup
			end
			rot["Fore" .. L] = rotX(elbow)
		end

		-- The head: follows you, tilts when it watches, snaps when it twitches.
		local tilt = if still and not chasing then math.sin(t * 0.5) * 0.2 + 0.35 else 0
		if rig.kind == "Mimic" and (state == "Lure" or still) then
			tilt = 1.35 -- head lying on its shoulder
		end
		local tx = if twitching then rig.twitchX else 0
		local tz = if twitching then rig.twitchZ else 0
		local headRot = CFrame.Angles(0, rig.headYaw, 0) * CFrame.Angles(rig.headPitch - lean * 0.7 + tx + jitter, 0, tilt + tz)
		if rig.kind == "Mimic" then
			-- The neck bends in an S, and stretches when it hunts.
			local stretch = if chasing then 0.45 else 0.1
			rot.Neck1 = CFrame.new(0, stretch * 0.5, 0) * CFrame.Angles(math.sin(t * 1.1) * 0.25 - lean * 0.4, 0, math.sin(t * 0.9) * 0.3)
			rot.Neck2 = CFrame.new(0, stretch, 0) * CFrame.Angles(-math.sin(t * 1.1) * 0.35, 0, -math.sin(t * 0.9) * 0.45)
			rot.Head = CFrame.new(0, stretch, 0) * headRot
		else
			rot.Head = headRot
		end
		rot.Jaw = rotX(-(0.04 + rig.jaw * (if rig.kind == "Mimic" then 1.1 else 0.85)))

		if dying then
			rot.Hips = CFrame.new(0, -3 * s, 0) * rotX(-1.25)
			rot.Spine = rotX(-0.3)
			rot.Head = CFrame.Angles(0.6, 0, 0.9)
		end
	end

	-- Bones to rig-space transforms (parents are declared before children).
	local xform = rig.xform
	for _, b in rig.bones do
		local r = rot[b.name] or CFrame.identity
		local T = CFrame.new(b.pivot) * r * CFrame.new(-b.pivot)
		if b.parent then
			T = xform[b.parent] * T
		end
		xform[b.name] = T
	end
	local cframes = rig.cframes
	for i, j in rig.joints do
		cframes[i] = root * xform[j.bone] * j.base
	end
	if rig.useBulk then
		Workspace:BulkMoveTo(rig.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	else
		for i, p in rig.parts do
			p.CFrame = cframes[i]
		end
	end
end

-- The face's current position in rig space (after the last animate), looking
-- out of the face: for the jumpscare camera.
function MonsterModels.faceCFrame(rig: Rig): CFrame
	local head = rig.xform.Head or CFrame.identity
	return head * rig.face
end

function MonsterModels.setVisible(rig: Rig, visible: boolean)
	for _, j in rig.joints do
		j.part.Transparency = if visible then 0 else 1
	end
end

function MonsterModels.setGlows(rig: Rig, on: boolean)
	for _, g in rig.glows do
		g.Enabled = on
	end
end

function MonsterModels.setEyeColor(rig: Rig, color: Color3)
	if rig.eyeColor == color then
		return
	end
	rig.eyeColor = color
	for _, e in rig.eyes do
		e.Color = color
		local light = e:FindFirstChildOfClass("PointLight")
		if light then
			light.Color = color
		end
	end
	for _, d in rig.glowDots do
		d.BackgroundColor3 = color
	end
end

return MonsterModels
