--!strict
-- MapBuilder: generates the Stage 1 world at server start from a fixed seed,
-- so every server has the same forest (the nights are what change).
--
-- Contents: rolling terrain, a lake, dirt paths, ~1,500 trees, rocks, bushes,
-- berry bushes (food), fallen logs, the starting campsite, the crashed car,
-- a ruined village, backup generator spots, radio signal sites and placeholder
-- markers for the regions built in later stages.
--
-- Performance: everything is anchored; foliage has collisions, touch and
-- queries off; trees are atomic streaming models with StreamingMesh LOD, so
-- distant trees render as cheap imposter meshes on low-end devices.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local MapBuilder = {}

export type MapInfo = {
	campCenter: Vector3,
	spawn: SpawnLocation,
	generatorSpots: { BasePart },
	signalSites: { BasePart },
	radio: BasePart,
	campLights: { Light },
	mainFire: BasePart, -- the camp's campfire embers (upgradable)
	survivorSpots: { Vector3 }, -- hidden places lost survivors appear
}

local MAP_SEED = 990099
local HALF = 540 -- playable half-width in studs
local CAMP = Vector3.new(0, 0, 0)
local LAKE = Vector3.new(260, 0, -220)
local LAKE_RADIUS = 72
local VILLAGE = Vector3.new(-290, 0, -300)
local WATER_LEVEL = -3

local rng = Random.new(MAP_SEED)
local terrain = Workspace.Terrain

local PATHS: { { Vector3 } } = {
	-- Old road from the west: the crash site sits on it.
	{ Vector3.new(-HALF, 0, 70), Vector3.new(-260, 0, 60), Vector3.new(-120, 0, 34), Vector3.new(-30, 0, 10) },
	{ Vector3.new(30, 0, -20), Vector3.new(120, 0, -90), Vector3.new(200, 0, -160) }, -- camp to lake
	{ Vector3.new(-25, 0, -25), Vector3.new(-120, 0, -150), Vector3.new(-240, 0, -270) }, -- camp to village
	{ Vector3.new(0, 0, -35), Vector3.new(-20, 0, -220), Vector3.new(0, 0, -430) }, -- north trail
	{ Vector3.new(35, 0, 25), Vector3.new(200, 0, 90), Vector3.new(420, 0, 40) }, -- east trail
}

local LOCATIONS: { { name: string, pos: Vector3, stage: number } } = {
	{ name = "Abandoned Village", pos = VILLAGE, stage = 1 },
	{ name = "Dark Lake", pos = LAKE, stage = 1 },
	{ name = "Research Facility", pos = Vector3.new(0, 0, -460), stage = 5 },
	{ name = "Abandoned Military Base", pos = Vector3.new(460, 0, 30), stage = 5 },
	{ name = "Ancient Ruins", pos = Vector3.new(360, 0, 340), stage = 5 },
	{ name = "Underground Tunnels", pos = Vector3.new(-400, 0, 300), stage = 5 },
	{ name = "Hidden Caves", pos = Vector3.new(150, 0, 470), stage = 5 },
	{ name = "Monster Territory", pos = Vector3.new(-470, 0, -60), stage = 3 },
	{ name = "The Heart of the Forest", pos = Vector3.new(-120, 0, 480), stage = 8 },
}

------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

type PartProps = {
	size: Vector3,
	cframe: CFrame,
	color: Color3?,
	material: Enum.Material?,
	shape: Enum.PartType?,
	collide: boolean?,
	transparency: number?,
	name: string?,
	shadow: boolean?,
	className: string?,
}

local function part(props: PartProps, parent: Instance): BasePart
	local p: BasePart
	if props.className then
		p = Instance.new(props.className :: any) :: BasePart
	else
		local pp = Instance.new("Part")
		if props.shape then
			pp.Shape = props.shape
		end
		p = pp
	end
	p.Anchored = true
	p.Size = props.size
	p.CFrame = props.cframe
	p.Color = props.color or Color3.fromRGB(120, 120, 120)
	p.Material = props.material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Transparency = props.transparency or 0
	p.CastShadow = if props.shadow == nil then true else props.shadow
	if props.collide == false then
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
	end
	p.Name = props.name or "Part"
	p.Parent = parent
	return p
end

local function vary(c: Color3, amount: number): Color3
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(
		(h + rng:NextNumber(-amount, amount) * 0.1) % 1,
		math.clamp(s + rng:NextNumber(-amount, amount), 0, 1),
		math.clamp(v + rng:NextNumber(-amount, amount), 0, 1)
	)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
rayParams.FilterDescendantsInstances = { terrain }
rayParams.IgnoreWater = false

-- Ground height and material at (x, z). Returns nil over water.
local function ground(x: number, z: number): (number?, Enum.Material?)
	local hit = Workspace:Raycast(Vector3.new(x, 250, z), Vector3.new(0, -500, 0), rayParams)
	if not hit or hit.Material == Enum.Material.Water then
		return nil, nil
	end
	return hit.Position.Y, hit.Material
end

local function groundAt(pos: Vector3): Vector3
	local y = ground(pos.X, pos.Z)
	return Vector3.new(pos.X, y or 0, pos.Z)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function distToSegment(p: Vector3, a: Vector3, b: Vector3): number
	local ab = flat(b - a)
	local ap = flat(p - a)
	local t = math.clamp(ap:Dot(ab) / math.max(ab:Dot(ab), 1e-6), 0, 1)
	return (ap - ab * t).Magnitude
end

local function distToPaths(p: Vector3): number
	local best = math.huge
	for _, path in PATHS do
		for i = 1, #path - 1 do
			best = math.min(best, distToSegment(p, path[i], path[i + 1]))
		end
	end
	return best
end

local function yieldEvery(counter: number, n: number)
	if counter % n == 0 then
		task.wait()
	end
end

------------------------------------------------------------------------------
-- Terrain
------------------------------------------------------------------------------

local function buildTerrain()
	terrain:Clear()
	terrain:SetMaterialColor(Enum.Material.Grass, Color3.fromRGB(58, 74, 44))
	terrain:SetMaterialColor(Enum.Material.LeafyGrass, Color3.fromRGB(52, 66, 40))
	terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(86, 70, 52))
	terrain:SetMaterialColor(Enum.Material.Mud, Color3.fromRGB(62, 52, 42))
	terrain:SetMaterialColor(Enum.Material.Rock, Color3.fromRGB(92, 92, 96))
	terrain.WaterColor = Color3.fromRGB(18, 30, 34)
	terrain.WaterTransparency = 0.35
	terrain.WaterReflectance = 0.6
	terrain.WaterWaveSize = 0.08
	terrain.WaterWaveSpeed = 6
	-- Grass blades (Terrain.Decoration) are switched on in default.project.json:
	-- scripts aren't allowed to set that property (it needs plugin capability).

	-- Base ground: top surface at y = 0.
	local size = HALF * 2 + 160
	terrain:FillBlock(CFrame.new(0, -20, 0), Vector3.new(size, 40, size), Enum.Material.Grass)

	-- Rolling hills from buried spheres; none near the camp or the lake.
	for i = 1, 90 do
		local x, z = rng:NextNumber(-HALF - 60, HALF + 60), rng:NextNumber(-HALF - 60, HALF + 60)
		local p = Vector3.new(x, 0, z)
		if (flat(p - CAMP)).Magnitude > 140 and (flat(p - LAKE)).Magnitude > LAKE_RADIUS + 90 then
			local r = rng:NextNumber(28, 70)
			local material = if rng:NextNumber() < 0.25 then Enum.Material.LeafyGrass else Enum.Material.Grass
			terrain:FillBall(Vector3.new(x, -r * rng:NextNumber(0.7, 0.82), z), r, material)
		end
		yieldEvery(i, 30)
	end

	-- Ridge of hills around the map edge: a natural wall that fog hides.
	for angle = 0, 359, 7 do
		local a = math.rad(angle)
		local r = HALF + rng:NextNumber(20, 60)
		local radius = rng:NextNumber(45, 75)
		terrain:FillBall(Vector3.new(math.cos(a) * r, -radius * 0.45, math.sin(a) * r), radius, Enum.Material.Rock)
	end

	-- Rock outcrops.
	for _ = 1, 26 do
		local x, z = rng:NextNumber(-HALF, HALF), rng:NextNumber(-HALF, HALF)
		local p = Vector3.new(x, 0, z)
		if (flat(p - CAMP)).Magnitude > 90 and (flat(p - LAKE)).Magnitude > LAKE_RADIUS + 40 and distToPaths(p) > 20 then
			local r = rng:NextNumber(6, 14)
			terrain:FillBall(Vector3.new(x, -r * 0.3, z), r, Enum.Material.Rock)
		end
	end

	-- The lake: carve a shallow bowl with a huge air sphere, then flood it.
	local bowlRadius = 150
	local centerY = math.sqrt(bowlRadius ^ 2 - (LAKE_RADIUS + 6) ^ 2)
	terrain:FillBall(Vector3.new(LAKE.X, centerY, LAKE.Z), bowlRadius, Enum.Material.Air)
	local depth = bowlRadius - centerY
	local lakeRegion = Region3.new(
		Vector3.new(LAKE.X - LAKE_RADIUS - 12, -depth - 4, LAKE.Z - LAKE_RADIUS - 12),
		Vector3.new(LAKE.X + LAKE_RADIUS + 12, WATER_LEVEL, LAKE.Z + LAKE_RADIUS + 12)
	):ExpandToGrid(4)
	terrain:ReplaceMaterial(lakeRegion, 4, Enum.Material.Air, Enum.Material.Water)

	-- Muddy shoreline ring.
	for angle = 0, 359, 6 do
		local a = math.rad(angle)
		for _, r in { LAKE_RADIUS + 4, LAKE_RADIUS + 12 } do
			local c = Vector3.new(LAKE.X + math.cos(a) * r, 0, LAKE.Z + math.sin(a) * r)
			local region = Region3.new(c - Vector3.new(6, 16, 6), c + Vector3.new(6, 4, 6)):ExpandToGrid(4)
			terrain:ReplaceMaterial(region, 4, Enum.Material.Grass, Enum.Material.Mud)
		end
	end

	-- Dirt paths painted onto whatever ground they cross.
	local n = 0
	for _, path in PATHS do
		for i = 1, #path - 1 do
			local a, b = path[i], path[i + 1]
			local len = (flat(b - a)).Magnitude
			local steps = math.ceil(len / 5)
			for s = 0, steps do
				local c = a:Lerp(b, s / steps)
				local region = Region3.new(c - Vector3.new(5, 30, 5), c + Vector3.new(5, 40, 5)):ExpandToGrid(4)
				terrain:ReplaceMaterial(region, 4, Enum.Material.Grass, Enum.Material.Ground)
				terrain:ReplaceMaterial(region, 4, Enum.Material.LeafyGrass, Enum.Material.Ground)
				n += 1
				yieldEvery(n, 60)
			end
		end
	end

	-- Bare packed earth around the camp.
	local campRegion = Region3.new(CAMP - Vector3.new(26, 10, 26), CAMP + Vector3.new(26, 4, 26)):ExpandToGrid(4)
	terrain:ReplaceMaterial(campRegion, 4, Enum.Material.Grass, Enum.Material.Ground)
end

------------------------------------------------------------------------------
-- Vegetation
------------------------------------------------------------------------------

local PINE_GREEN = Color3.fromRGB(34, 54, 38)
local OAK_GREEN = Color3.fromRGB(52, 70, 40)
local BARK = Color3.fromRGB(66, 50, 40)
local DEAD_BARK = Color3.fromRGB(78, 72, 66)

local function makeModel(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	-- Imposter LOD for distant trees. pcall: never let a platform-side
	-- restriction on this property stop the map from building.
	pcall(function()
		m.LevelOfDetail = Enum.ModelLevelOfDetail.StreamingMesh
	end)
	m.Parent = parent
	return m
end

local function pine(base: Vector3, scale: number, parent: Instance)
	local m = makeModel("Pine", parent)
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local height = 34 * scale
	local trunk = part({
		name = "Trunk",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(height, 2.4 * scale, 2.4 * scale),
		cframe = CFrame.new(base + Vector3.new(0, height / 2 - 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		color = vary(BARK, 0.05),
		material = Enum.Material.Wood,
	}, m)
	trunk.CanQuery = true
	local green = vary(PINE_GREEN, 0.06)
	local tiers = 3
	for t = 1, tiers do
		local f = (t - 1) / tiers
		local width = (17 - 11 * f) * scale
		local y = height * (0.32 + 0.6 * f)
		local tierYaw = yaw * CFrame.Angles(0, t * math.rad(47), 0)
		part({
			name = "Needles",
			className = "WedgePart",
			size = Vector3.new(width, 7 * scale, width / 2),
			cframe = CFrame.new(base + Vector3.new(0, y, 0)) * tierYaw * CFrame.new(0, 0, -width / 4),
			color = green,
			material = Enum.Material.Grass,
			collide = false,
		}, m)
		part({
			name = "Needles",
			className = "WedgePart",
			size = Vector3.new(width, 7 * scale, width / 2),
			cframe = CFrame.new(base + Vector3.new(0, y, 0))
				* tierYaw
				* CFrame.Angles(0, math.pi, 0)
				* CFrame.new(0, 0, -width / 4),
			color = green,
			material = Enum.Material.Grass,
			collide = false,
		}, m)
	end
	m.PrimaryPart = trunk
	CollectionService:AddTag(m, "Tree")
end

local function oak(base: Vector3, scale: number, parent: Instance)
	local m = makeModel("Oak", parent)
	local height = 20 * scale
	local trunk = part({
		name = "Trunk",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(height, 3 * scale, 3 * scale),
		cframe = CFrame.new(base + Vector3.new(0, height / 2 - 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		color = vary(BARK, 0.05),
		material = Enum.Material.Wood,
	}, m)
	local green = vary(OAK_GREEN, 0.07)
	for _ = 1, 3 do
		local r = rng:NextNumber(9, 13) * scale
		local offset = Vector3.new(rng:NextNumber(-4, 4), rng:NextNumber(-1, 3), rng:NextNumber(-4, 4)) * scale
		part({
			name = "Leaves",
			shape = Enum.PartType.Ball,
			size = Vector3.one * r,
			cframe = CFrame.new(base + Vector3.new(0, height, 0) + offset),
			color = green,
			material = Enum.Material.LeafyGrass,
			collide = false,
		}, m)
	end
	m.PrimaryPart = trunk
	CollectionService:AddTag(m, "Tree")
end

local function deadTree(base: Vector3, scale: number, parent: Instance)
	local m = makeModel("DeadTree", parent)
	local height = 26 * scale
	local lean = CFrame.Angles(rng:NextNumber(-0.08, 0.08), 0, rng:NextNumber(-0.08, 0.08))
	local trunk = part({
		name = "Trunk",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(height, 2 * scale, 2 * scale),
		cframe = CFrame.new(base) * lean * CFrame.new(0, height / 2 - 1, 0) * CFrame.Angles(0, 0, math.rad(90)),
		color = DEAD_BARK,
		material = Enum.Material.Wood,
	}, m)
	for i = 1, 2 do
		local branchLen = rng:NextNumber(6, 10) * scale
		part({
			name = "Branch",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(branchLen, 0.9 * scale, 0.9 * scale),
			cframe = CFrame.new(base)
				* lean
				* CFrame.new(0, height * (0.5 + 0.2 * i), 0)
				* CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), math.rad(rng:NextNumber(25, 50)))
				* CFrame.new(branchLen / 2, 0, 0),
			color = DEAD_BARK,
			material = Enum.Material.Wood,
			collide = false,
		}, m)
	end
	m.PrimaryPart = trunk
	CollectionService:AddTag(m, "Tree")
end

local function buildForest(parent: Instance)
	local trees = folder("Trees", parent)
	local spacing = 22
	local count = 0
	local noiseSeed = rng:NextNumber(0, 1000)
	for gx = -HALF, HALF, spacing do
		for gz = -HALF, HALF, spacing do
			local x = gx + rng:NextNumber(-spacing * 0.45, spacing * 0.45)
			local z = gz + rng:NextNumber(-spacing * 0.45, spacing * 0.45)
			local p = Vector3.new(x, 0, z)
			-- Clearings come from low-frequency noise so the forest has rooms.
			local density = math.noise(x / 180, z / 180, noiseSeed)
			local campDist = (flat(p - CAMP)).Magnitude
			local ok = campDist > 48
				and (flat(p - LAKE)).Magnitude > LAKE_RADIUS + 14
				and distToPaths(p) > 8
				and density < 0.3
				and rng:NextNumber() > 0.12
			if ok and (flat(p - VILLAGE)).Magnitude < 55 then
				ok = rng:NextNumber() < 0.15
			end
			if ok then
				local y, material = ground(x, z)
				if y and material ~= Enum.Material.Rock then
					local base = Vector3.new(x, y, z)
					local scale = rng:NextNumber(0.8, 1.35)
					local roll = rng:NextNumber()
					-- Fewer living trees around the village and deep in the north.
					local deadChance = 0.08 + (if (flat(p - VILLAGE)).Magnitude < 120 then 0.25 else 0)
					if roll < deadChance then
						deadTree(base, scale, trees)
					elseif roll < 0.72 then
						pine(base, scale, trees)
					else
						oak(base, scale, trees)
					end
					count += 1
					yieldEvery(count, 80)
				end
			end
		end
	end
	return count
end

local function buildScatter(parent: Instance)
	local props = folder("Scatter", parent)
	local placed = 0
	local function spot(minCamp: number): Vector3?
		for _ = 1, 8 do
			local x, z = rng:NextNumber(-HALF, HALF), rng:NextNumber(-HALF, HALF)
			local p = Vector3.new(x, 0, z)
			if (flat(p - CAMP)).Magnitude > minCamp and (flat(p - LAKE)).Magnitude > LAKE_RADIUS + 6 and distToPaths(p) > 6 then
				local y = ground(x, z)
				if y then
					return Vector3.new(x, y, z)
				end
			end
		end
		return nil
	end

	-- Rocks
	for _ = 1, 160 do
		local p = spot(30)
		if p then
			local s = rng:NextNumber(2, 7)
			local rock = part({
				name = "Rock",
				shape = Enum.PartType.Ball,
				size = Vector3.new(s * rng:NextNumber(1, 1.6), s, s * rng:NextNumber(1, 1.6)),
				cframe = CFrame.new(p + Vector3.new(0, s * 0.15, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				color = vary(Color3.fromRGB(96, 96, 100), 0.05),
				material = Enum.Material.Slate,
			}, props)
			if s >= 3 then
				CollectionService:AddTag(rock, "RockNode") -- minable (GatherService)
			end
			placed += 1
			yieldEvery(placed, 100)
		end
	end

	-- Undergrowth bushes (no collision so they never snag movement)
	for _ = 1, 260 do
		local p = spot(20)
		if p then
			local s = rng:NextNumber(3, 6)
			local bush = part({
				name = "Bush",
				shape = Enum.PartType.Ball,
				size = Vector3.new(s * 1.4, s, s * 1.4),
				cframe = CFrame.new(p + Vector3.new(0, s * 0.25, 0)),
				color = vary(Color3.fromRGB(44, 62, 36), 0.06),
				material = Enum.Material.LeafyGrass,
				collide = false,
				shadow = false,
			}, props)
			bush.CanQuery = true -- so players can target it for fibre
			CollectionService:AddTag(bush, "FiberBush")
			placed += 1
			yieldEvery(placed, 100)
		end
	end

	-- Fallen logs
	for _ = 1, 45 do
		local p = spot(35)
		if p then
			local len = rng:NextNumber(12, 22)
			part({
				name = "FallenLog",
				shape = Enum.PartType.Cylinder,
				size = Vector3.new(len, 2.6, 2.6),
				cframe = CFrame.new(p + Vector3.new(0, 1, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				color = vary(DEAD_BARK, 0.05),
				material = Enum.Material.Wood,
			}, props)
		end
	end

	-- Berry bushes: Stage 1 food source. SurvivalService wires their prompts.
	local berries = folder("BerryBushes", parent)
	local made = 0
	for i = 1, 60 do
		local p = spot(if i <= 6 then 25 else 60)
		if p and made < 40 then
			made += 1
			local bush = Instance.new("Model")
			bush.Name = "BerryBush"
			bush.Parent = berries
			local body = part({
				name = "Body",
				shape = Enum.PartType.Ball,
				size = Vector3.new(6, 4.5, 6),
				cframe = CFrame.new(p + Vector3.new(0, 1.4, 0)),
				color = Color3.fromRGB(40, 66, 38),
				material = Enum.Material.LeafyGrass,
				collide = false,
			}, bush)
			for _ = 1, 5 do
				local offset = Vector3.new(rng:NextNumber(-2.4, 2.4), rng:NextNumber(0, 1.8), rng:NextNumber(-2.4, 2.4))
				part({
					name = "Berry",
					shape = Enum.PartType.Ball,
					size = Vector3.one * 0.8,
					cframe = CFrame.new(body.Position + offset),
					color = Color3.fromRGB(150, 24, 40),
					material = Enum.Material.SmoothPlastic,
					collide = false,
					shadow = false,
				}, bush)
			end
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "PickBerries"
			prompt.ActionText = "Pick berries"
			prompt.ObjectText = "Berry Bush"
			prompt.HoldDuration = 0.8
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = body
			bush.PrimaryPart = body
			bush:SetAttribute("Ready", true)
			CollectionService:AddTag(bush, "BerryBush")
		end
	end
end

------------------------------------------------------------------------------
-- Campsite, crash site, village
------------------------------------------------------------------------------

local function lamp(pos: Vector3, parent: Instance): Light
	local pole = part({
		name = "LampPole",
		size = Vector3.new(0.6, 9, 0.6),
		cframe = CFrame.new(pos + Vector3.new(0, 4.5, 0)),
		color = Color3.fromRGB(40, 40, 44),
		material = Enum.Material.Metal,
	}, parent)
	local bulb = part({
		name = "LampBulb",
		size = Vector3.new(1.4, 1.6, 1.4),
		cframe = pole.CFrame * CFrame.new(0, 5.2, 0),
		color = Color3.fromRGB(255, 214, 150),
		material = Enum.Material.Neon,
		shadow = false,
	}, parent)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 200, 140)
	light.Range = 22
	light.Brightness = 1.4
	light.Shadows = true
	light.Parent = bulb
	CollectionService:AddTag(light, "ArtificialLight")
	return light
end

local function tent(cf: CFrame, color: Color3, parent: Instance)
	-- A-frame: two cloth slabs leaning together along the tent's X axis.
	local w, h, d = 9, 6, 11
	local slant = math.sqrt((w / 2) ^ 2 + h ^ 2)
	local alpha = math.atan2(h, w / 2)
	for _, side in { -1, 1 } do
		part({
			name = "TentSide",
			size = Vector3.new(d, 0.3, slant),
			cframe = cf * CFrame.new(0, h / 2, side * w / 4) * CFrame.Angles(side * alpha, 0, 0),
			color = color,
			material = Enum.Material.Fabric,
		}, parent)
	end
end

local function buildCamp(parent: Instance): (SpawnLocation, { Light }, BasePart, BasePart)
	-- The camp is the one place every player navigates by (its firelight is
	-- the landmark at night), so it is a Persistent model: always loaded on
	-- every client, however far away they are. It's about a hundred parts.
	local camp = Instance.new("Model")
	camp.Name = "MainCamp"
	camp.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	camp.Parent = parent
	local c = groundAt(CAMP)

	-- Campfire
	local fireFolder = folder("Campfire", camp)
	for i = 0, 9 do
		local a = i / 10 * math.pi * 2
		part({
			name = "Stone",
			shape = Enum.PartType.Ball,
			size = Vector3.new(1.8, 1.3, 1.8),
			cframe = CFrame.new(c + Vector3.new(math.cos(a) * 3.6, 0.4, math.sin(a) * 3.6)),
			color = vary(Color3.fromRGB(90, 88, 86), 0.05),
			material = Enum.Material.Slate,
		}, fireFolder)
	end
	for i = 0, 3 do
		part({
			name = "Log",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(5, 0.9, 0.9),
			cframe = CFrame.new(c + Vector3.new(0, 0.7, 0)) * CFrame.Angles(0, i * math.pi / 4, math.rad(18)),
			color = Color3.fromRGB(60, 40, 28),
			material = Enum.Material.Wood,
			collide = false,
		}, fireFolder)
	end
	local embers = part({
		name = "Embers",
		size = Vector3.new(2.6, 0.4, 2.6),
		cframe = CFrame.new(c + Vector3.new(0, 0.35, 0)),
		color = Color3.fromRGB(255, 110, 30),
		material = Enum.Material.Neon,
		collide = false,
		shadow = false,
	}, fireFolder)
	local fire = Instance.new("Fire")
	fire.Size = 6
	fire.Heat = 10
	fire.Color = Color3.fromRGB(255, 130, 40)
	fire.SecondaryColor = Color3.fromRGB(255, 60, 10)
	fire.Parent = embers
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromRGB(50, 50, 50)
	smoke.Opacity = 0.06
	smoke.RiseVelocity = 4
	smoke.Size = 3
	smoke.Parent = embers
	local fireLight = Instance.new("PointLight")
	fireLight.Color = Color3.fromRGB(255, 150, 70)
	fireLight.Range = 32
	fireLight.Brightness = 2.4
	fireLight.Shadows = true
	fireLight.Parent = embers
	CollectionService:AddTag(fireLight, "Flicker")
	embers:SetAttribute("Radius", 26)
	CollectionService:AddTag(embers, "HeatSource")

	-- Seating logs
	for i = 0, 3 do
		local a = i / 4 * math.pi * 2 + math.pi / 4
		part({
			name = "SeatLog",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(7, 1.6, 1.6),
			cframe = CFrame.new(c + Vector3.new(math.cos(a) * 9, 0.8, math.sin(a) * 9)) * CFrame.Angles(0, -a + math.pi / 2, 0),
			color = Color3.fromRGB(84, 62, 44),
			material = Enum.Material.Wood,
		}, camp)
	end

	-- Tents
	tent(CFrame.new(c + Vector3.new(-17, 0, -12)) * CFrame.Angles(0, math.rad(35), 0), Color3.fromRGB(64, 84, 70), camp)
	tent(CFrame.new(c + Vector3.new(16, 0, -15)) * CFrame.Angles(0, math.rad(-30), 0), Color3.fromRGB(110, 72, 44), camp)

	-- Lamps
	local lights: { Light } = {}
	for _, offset in { Vector3.new(20, 0, 12), Vector3.new(-20, 0, 12), Vector3.new(20, 0, -20), Vector3.new(-22, 0, -20) } do
		table.insert(lights, lamp(groundAt(c + offset), camp))
	end

	-- The note on a stump
	local stump = part({
		name = "NoteStump",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(2.4, 3, 3),
		cframe = CFrame.new(c + Vector3.new(6, 1.2, 11)) * CFrame.Angles(0, 0, math.rad(90)),
		color = Color3.fromRGB(80, 60, 42),
		material = Enum.Material.Wood,
	}, camp)
	local paper = part({
		name = "Note",
		size = Vector3.new(1.2, 0.05, 1.6),
		cframe = CFrame.new(stump.Position + Vector3.new(0, 1.25, 0)) * CFrame.Angles(0, 0.4, 0),
		color = Color3.fromRGB(226, 216, 190),
		material = Enum.Material.SmoothPlastic,
		collide = false,
	}, camp)
	local notePrompt = Instance.new("ProximityPrompt")
	notePrompt.Name = "ReadNote"
	notePrompt.ActionText = "Read"
	notePrompt.ObjectText = "Crumpled Note"
	notePrompt.MaxActivationDistance = 9
	notePrompt.Parent = paper

	-- Radio on a crate (used by THE ABANDONED SIGNAL)
	local crate = part({
		name = "Crate",
		size = Vector3.new(3, 2.4, 3),
		cframe = CFrame.new(c + Vector3.new(-8, 1.2, 10)),
		color = Color3.fromRGB(98, 76, 52),
		material = Enum.Material.WoodPlanks,
	}, camp)
	local radio = part({
		name = "Radio",
		size = Vector3.new(1.8, 1.1, 0.8),
		cframe = crate.CFrame * CFrame.new(0, 1.75, 0) * CFrame.Angles(0, 0.3, 0),
		color = Color3.fromRGB(40, 44, 40),
		material = Enum.Material.Metal,
	}, camp)
	local radioPrompt = Instance.new("ProximityPrompt")
	radioPrompt.Name = "Radio"
	radioPrompt.ActionText = "Listen"
	radioPrompt.ObjectText = "Old Radio"
	radioPrompt.MaxActivationDistance = 9
	radioPrompt.HoldDuration = 1
	radioPrompt.Parent = radio

	-- Spawn pad (invisible) in the camp clearing.
	local spawnPad = Instance.new("SpawnLocation")
	spawnPad.Name = "CampSpawn"
	spawnPad.Anchored = true
	spawnPad.Size = Vector3.new(14, 1, 10)
	spawnPad.CFrame = CFrame.new(c + Vector3.new(0, 0.2, 16))
	spawnPad.Transparency = 1
	spawnPad.CanCollide = false
	spawnPad.Duration = 0
	spawnPad.Neutral = true
	spawnPad.Parent = camp
	for _, d in spawnPad:GetChildren() do
		if d:IsA("Decal") then
			d:Destroy()
		end
	end

	return spawnPad, lights, radio, embers
end

local function buildCrashSite(parent: Instance)
	local site = folder("CrashSite", parent)
	local pos = groundAt(Vector3.new(-82, 0, 28))
	local cf = CFrame.new(pos + Vector3.new(0, 2.4, 0)) * CFrame.Angles(math.rad(-6), math.rad(70), math.rad(9))
	local paint = Color3.fromRGB(70, 78, 92)
	part({ name = "Body", size = Vector3.new(7, 2.6, 15), cframe = cf, color = paint, material = Enum.Material.Metal }, site)
	part({
		name = "Cabin",
		size = Vector3.new(6.4, 2.4, 7),
		cframe = cf * CFrame.new(0, 2.5, 1),
		color = paint,
		material = Enum.Material.Metal,
	}, site)
	part({
		name = "Windshield",
		size = Vector3.new(6, 2, 0.2),
		cframe = cf * CFrame.new(0, 2.5, -2.6) * CFrame.Angles(math.rad(-20), 0, 0),
		color = Color3.fromRGB(120, 140, 150),
		material = Enum.Material.Glass,
		transparency = 0.5,
	}, site)
	for _, w in { Vector3.new(-3.6, -1.3, -5), Vector3.new(3.6, -1.3, -5), Vector3.new(-3.6, -1.3, 5), Vector3.new(3.6, -1.3, 5) } do
		part({
			name = "Wheel",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(1.2, 3, 3),
			cframe = cf * CFrame.new(w),
			color = Color3.fromRGB(24, 24, 24),
			material = Enum.Material.Rubber,
		}, site)
	end
	local headlight = part({
		name = "Headlight",
		size = Vector3.new(1, 0.6, 0.2),
		cframe = cf * CFrame.new(-2.4, 0.4, -7.55),
		color = Color3.fromRGB(255, 240, 200),
		material = Enum.Material.Neon,
		shadow = false,
	}, site)
	local beam = Instance.new("SpotLight")
	beam.Face = Enum.NormalId.Front
	beam.Range = 40
	beam.Angle = 50
	beam.Brightness = 2
	beam.Shadows = true
	beam.Color = Color3.fromRGB(255, 236, 200)
	beam.Parent = headlight
	CollectionService:AddTag(beam, "Flicker")
	CollectionService:AddTag(beam, "ArtificialLight")
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromRGB(70, 70, 70)
	smoke.Opacity = 0.12
	smoke.RiseVelocity = 3
	smoke.Size = 5
	smoke.Parent = headlight
end

local function cabin(origin: Vector3, yaw: number, parent: Instance)
	local m = Instance.new("Model")
	m.Name = "RuinedCabin"
	m.Parent = parent
	local base = CFrame.new(groundAt(origin)) * CFrame.Angles(0, yaw, 0)
	local wood = vary(Color3.fromRGB(88, 70, 54), 0.05)
	local W, D, H, T = 16, 12, 9, 0.8
	part({ name = "Floor", size = Vector3.new(W, 0.6, D), cframe = base * CFrame.new(0, 0.3, 0), color = wood, material = Enum.Material.WoodPlanks }, m)
	part({ name = "Wall", size = Vector3.new(W, H, T), cframe = base * CFrame.new(0, H / 2, -D / 2), color = wood, material = Enum.Material.WoodPlanks }, m)
	part({ name = "Wall", size = Vector3.new(T, H, D), cframe = base * CFrame.new(-W / 2, H / 2, 0), color = wood, material = Enum.Material.WoodPlanks }, m)
	-- Broken right wall: only the lower half survives.
	part({ name = "Wall", size = Vector3.new(T, H * 0.45, D), cframe = base * CFrame.new(W / 2, H * 0.225, 0), color = wood, material = Enum.Material.WoodPlanks }, m)
	-- Front wall with a doorway.
	part({ name = "Wall", size = Vector3.new(W / 2 - 2.5, H, T), cframe = base * CFrame.new(-W / 4 - 1.25, H / 2, D / 2), color = wood, material = Enum.Material.WoodPlanks }, m)
	part({ name = "Wall", size = Vector3.new(W / 2 - 2.5, H, T), cframe = base * CFrame.new(W / 4 + 1.25, H / 2, D / 2), color = wood, material = Enum.Material.WoodPlanks }, m)
	part({ name = "Lintel", size = Vector3.new(5, 2, T), cframe = base * CFrame.new(0, H - 1, D / 2), color = wood, material = Enum.Material.WoodPlanks }, m)
	-- Sagging, partly collapsed roof.
	part({
		name = "Roof",
		size = Vector3.new(W + 1, 0.6, D * 0.65),
		cframe = base * CFrame.new(0, H + 1.4, -D * 0.2) * CFrame.Angles(math.rad(-16), 0, math.rad(4)),
		color = Color3.fromRGB(60, 54, 50),
		material = Enum.Material.CorrodedMetal,
	}, m)
end

local function buildVillage(parent: Instance)
	local village = folder("AbandonedVillage", parent)
	cabin(VILLAGE + Vector3.new(-24, 0, -10), 0.3, village)
	cabin(VILLAGE + Vector3.new(18, 0, -22), -0.5, village)
	cabin(VILLAGE + Vector3.new(4, 0, 22), 2.9, village)
	cabin(VILLAGE + Vector3.new(-30, 0, 30), 1.8, village)
	-- Village well
	local w = groundAt(VILLAGE + Vector3.new(0, 0, 0))
	part({
		name = "Well",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(3, 6, 6),
		cframe = CFrame.new(w + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		color = Color3.fromRGB(100, 98, 94),
		material = Enum.Material.Cobblestone,
	}, village)
end

------------------------------------------------------------------------------
-- Event hooks: backup generators and radio signal sites
------------------------------------------------------------------------------

local function beacon(p: BasePart, color: Color3, text: string): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = "Beacon"
	gui.Size = UDim2.fromOffset(160, 40)
	gui.StudsOffset = Vector3.new(0, 6, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 2000
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.4
	label.Text = text
	label.Parent = gui
	gui.Parent = p
	return gui
end

local function buildGenerators(parent: Instance): { BasePart }
	local f = folder("BackupGenerators", parent)
	local spots: { BasePart } = {}
	for i = 1, 4 do
		local a = (i - 1) / 4 * math.pi * 2 + rng:NextNumber(-0.4, 0.4)
		local r = rng:NextNumber(85, 130)
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if (flat(p - LAKE)).Magnitude < LAKE_RADIUS + 15 then
			p = p * 0.7
		end
		local pos = groundAt(p)
		local box = part({
			name = "Generator",
			size = Vector3.new(4, 3, 2.6),
			cframe = CFrame.new(pos + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
			color = Color3.fromRGB(150, 118, 40),
			material = Enum.Material.DiamondPlate,
		}, f)
		local light = Instance.new("PointLight")
		light.Name = "StatusLight"
		light.Color = Color3.fromRGB(255, 40, 40)
		light.Range = 14
		light.Brightness = 3
		light.Enabled = false
		light.Parent = box
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RestorePower"
		prompt.ActionText = "Restore backup power"
		prompt.ObjectText = "Generator"
		prompt.HoldDuration = 3.5
		prompt.MaxActivationDistance = 10
		prompt.Enabled = false
		prompt.Parent = box
		table.insert(spots, box)
	end
	return spots
end

local function buildSignalSites(parent: Instance): { BasePart }
	local f = folder("SignalSites", parent)
	local sites: { BasePart } = {}
	local positions = {
		Vector3.new(-360, 0, 140),
		Vector3.new(330, 0, 180),
		Vector3.new(120, 0, -380),
		Vector3.new(-200, 0, 400),
		Vector3.new(420, 0, -300),
	}
	for _, p in positions do
		-- Persistent: the beacon must be visible from anywhere on the map,
		-- even beyond the streaming radius.
		local siteModel = Instance.new("Model")
		siteModel.Name = "SignalSite"
		siteModel.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		siteModel.Parent = f
		local pos = groundAt(p)
		local mast = part({
			name = "Mast",
			className = "TrussPart",
			size = Vector3.new(2, 26, 2),
			cframe = CFrame.new(pos + Vector3.new(0, 13, 0)) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-8, 8))),
			color = Color3.fromRGB(110, 70, 50),
			material = Enum.Material.CorrodedMetal,
		}, siteModel)
		local shack = part({
			name = "RadioShack",
			size = Vector3.new(6, 5, 6),
			cframe = CFrame.new(pos + Vector3.new(5, 2.5, 3)),
			color = Color3.fromRGB(80, 84, 78),
			material = Enum.Material.CorrodedMetal,
		}, siteModel)
		local red = Instance.new("PointLight")
		red.Name = "SignalLight"
		red.Color = Color3.fromRGB(255, 50, 50)
		red.Range = 18
		red.Brightness = 3
		red.Enabled = false
		red.Parent = mast
		beacon(shack, Color3.fromRGB(255, 90, 90), "((( SIGNAL )))")
		siteModel.PrimaryPart = shack
		table.insert(sites, shack)
	end
	return sites
end

-- Searchable crates that refill every dawn (GatherService).
local function buildLootCrates(parent: Instance)
	local f = folder("LootCrates", parent)
	local function crate(pos: Vector3, lootTable: string)
		local c = part({
			name = "LootCrate",
			size = Vector3.new(3.2, 2.4, 2.4),
			cframe = CFrame.new(groundAt(pos) + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
			color = vary(Color3.fromRGB(96, 78, 56), 0.05),
			material = Enum.Material.WoodPlanks,
		}, f)
		c:SetAttribute("LootTable", lootTable)
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "Search"
		prompt.ActionText = "Search"
		prompt.ObjectText = "Crate"
		prompt.HoldDuration = 1.5
		prompt.MaxActivationDistance = 9
		prompt.RequiresLineOfSight = false
		prompt.Parent = c
		CollectionService:AddTag(c, "LootCrate")
	end
	-- Inside / beside the village cabins
	crate(VILLAGE + Vector3.new(-24, 0, -12), "Village")
	crate(VILLAGE + Vector3.new(18, 0, -24), "Village")
	crate(VILLAGE + Vector3.new(4, 0, 20), "Village")
	crate(VILLAGE + Vector3.new(-30, 0, 28), "Village")
	crate(VILLAGE + Vector3.new(8, 0, 2), "Village")
	-- The wreck's spilled luggage
	crate(Vector3.new(-90, 0, 40), "Wreck")
	crate(Vector3.new(-74, 0, 14), "Wreck")
	-- Scattered through the forest
	for _ = 1, 10 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(120, HALF - 40)
		local pos = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if (flat(pos - LAKE)).Magnitude > LAKE_RADIUS + 15 then
			crate(pos, "Forest")
		end
	end
end

-- Hidden spots where lost survivors are found (SurvivorService).
local function survivorSpots(): { Vector3 }
	local spots: { Vector3 } = {}
	local tries = 0
	while #spots < 10 and tries < 200 do
		tries += 1
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(170, HALF - 50)
		local pos = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local y = ground(pos.X, pos.Z)
		if y and (flat(pos - LAKE)).Magnitude > LAKE_RADIUS + 20 then
			table.insert(spots, Vector3.new(pos.X, y, pos.Z))
		end
	end
	return spots
end

local function buildLocationMarkers(parent: Instance)
	local f = folder("Locations", parent)
	for _, loc in LOCATIONS do
		local marker = part({
			name = loc.name,
			size = Vector3.new(4, 4, 4),
			cframe = CFrame.new(groundAt(loc.pos) + Vector3.new(0, 2, 0)),
			transparency = 1,
			collide = false,
			shadow = false,
		}, f)
		marker:SetAttribute("BuiltInStage", loc.stage)
	end
end

local function buildBoundary(parent: Instance)
	local f = folder("Boundary", parent)
	local L = HALF * 2 + 60
	for _, data in {
		{ Vector3.new(0, 100, HALF + 30), Vector3.new(L, 300, 4) },
		{ Vector3.new(0, 100, -HALF - 30), Vector3.new(L, 300, 4) },
		{ Vector3.new(HALF + 30, 100, 0), Vector3.new(4, 300, L) },
		{ Vector3.new(-HALF - 30, 100, 0), Vector3.new(4, 300, L) },
	} do
		local wall = part({
			name = "InvisibleWall",
			size = data[2],
			cframe = CFrame.new(data[1]),
			transparency = 1,
			shadow = false,
		}, f)
		wall.CanQuery = false
		wall.CanTouch = false
	end
end

------------------------------------------------------------------------------

function MapBuilder.build(): MapInfo
	local started = os.clock()
	local map = Workspace:FindFirstChild("Map") or folder("Map", Workspace)
	local camps = Workspace:FindFirstChild("Camps") or folder("Camps", Workspace)

	buildTerrain()
	local spawnPad, lights, radio, mainFire = buildCamp(camps)
	buildCrashSite(map)
	buildVillage(map)
	local treeCount = buildForest(map)
	buildScatter(map)
	local generators = buildGenerators(map)
	local sites = buildSignalSites(map)
	buildLootCrates(map)
	buildLocationMarkers(map)
	buildBoundary(map)
	local spots = survivorSpots()

	print(string.format("[MapBuilder] Built map with %d trees in %.1fs", treeCount, os.clock() - started))

	return {
		campCenter = groundAt(CAMP),
		spawn = spawnPad,
		generatorSpots = generators,
		signalSites = sites,
		radio = radio,
		campLights = lights,
		mainFire = mainFire,
		survivorSpots = spots,
	}
end

return MapBuilder
