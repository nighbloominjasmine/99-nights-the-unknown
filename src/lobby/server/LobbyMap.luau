--!strict
-- LobbyMap: builds the lobby at startup. A night clearing at the edge of the
-- forest: a campfire where everyone spawns, a ranger station, notice boards,
-- four pickup trucks waiting on the dirt road, and a gate where the road
-- disappears into the trees.
--
-- Layout (studs; +Z is "into the forest"):
--   spawn (0, -16)  campfire (0, 0)  truck pads z = 24  trucks z = 40
--   gate z = 86     the clearing is walled off (invisibly) at radius 84

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local LobbyMap = {}

local rng = Random.new(99)

local BARK = Color3.fromRGB(70, 52, 38)
local DEAD_BARK = Color3.fromRGB(58, 52, 46)
local PINE_GREEN = Color3.fromRGB(34, 58, 40)
local WARM = Color3.fromRGB(255, 196, 130)

local TRUCK_X = { -36, -12, 12, 36 }
local TRUCK_Z = 40
local CLEARING_RADIUS = 84

export type TruckInfo = {
	id: string,
	index: number,
	cf: CFrame, -- the truck; its nose points down the road (+Z in the world)
	zoneCf: CFrame, -- boarding zone: the bed, the ramp and the pad
	zoneSize: Vector3,
	exit: CFrame, -- where riders step off to
	seats: { Seat },
	title: TextLabel,
	status: TextLabel,
	headlights: { SpotLight },
	pad: BasePart,
	model: Model,
}

export type LobbyInfo = {
	spawn: SpawnLocation,
	trucks: { TruckInfo },
}

------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------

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

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function model(name: string, parent: Instance): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function vary(c: Color3, amount: number): Color3
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(
		(h + rng:NextNumber(-amount, amount) * 0.1) % 1,
		math.clamp(s + rng:NextNumber(-amount, amount), 0, 1),
		math.clamp(v + rng:NextNumber(-amount, amount), 0, 1)
	)
end

-- A cylinder between two points.
local function stick(a: Vector3, b: Vector3, thickness: number, color: Color3, material: Enum.Material, parent: Instance, collide: boolean?): BasePart
	local d = b - a
	local up = if math.abs(d.Unit.Y) > 0.95 then Vector3.zAxis else Vector3.yAxis
	local cf = CFrame.lookAt((a + b) / 2, b, up) * CFrame.Angles(0, math.rad(90), 0)
	return part({
		name = "Stick",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(d.Magnitude, thickness, thickness),
		cframe = cf,
		color = color,
		material = material,
		collide = collide,
	}, parent)
end

local function sign(p: BasePart, face: Enum.NormalId, text: string, color: Color3, font: Enum.Font, ppsOverride: number?): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = ppsOverride or 40
	gui.LightInfluence = 1
	gui.Parent = p
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.TextWrapped = true
	label.Font = font
	label.TextColor3 = color
	label.Parent = gui
	return label
end

local function pointLight(parent: Instance, color: Color3, range: number, brightness: number, shadows: boolean?): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = shadows == true
	l.Parent = parent
	return l
end

------------------------------------------------------------------------------
-- Ground
------------------------------------------------------------------------------

local function buildTerrain()
	local terrain = Workspace.Terrain
	terrain:Clear()
	-- Flat clearing, surface at y = 0.
	terrain:FillBlock(CFrame.new(0, -8, 0), Vector3.new(560, 16, 560), Enum.Material.Grass)
	-- Hills around the edge so the forest rises into a dark wall.
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2 + rng:NextNumber(-0.1, 0.1)
		local r = rng:NextNumber(175, 240)
		local size = rng:NextNumber(34, 56)
		terrain:FillBall(Vector3.new(math.cos(a) * r, -size * 0.55, math.sin(a) * r), size, Enum.Material.Grass)
	end
	-- Patches of leaf litter.
	for _ = 1, 40 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(30, 150)
		terrain:FillCylinder(
			CFrame.new(math.cos(a) * r, -1, math.sin(a) * r),
			2,
			rng:NextNumber(6, 14),
			if rng:NextNumber() < 0.5 then Enum.Material.LeafyGrass else Enum.Material.Ground
		)
	end
	-- Packed dirt round the fire, the truck lot and the road out.
	terrain:FillCylinder(CFrame.new(0, -1, 0), 2, 15, Enum.Material.Ground)
	terrain:FillBlock(CFrame.new(0, -1, 36), Vector3.new(104, 2, 36), Enum.Material.Ground)
	terrain:FillBlock(CFrame.new(0, -1, 150), Vector3.new(18, 2, 230), Enum.Material.Ground)
	terrain:FillBlock(CFrame.new(0, -1, 9), Vector3.new(12, 2, 22), Enum.Material.Ground)
	for _ = 1, 10 do
		terrain:FillCylinder(CFrame.new(rng:NextNumber(-46, 46), -1, rng:NextNumber(22, 52)), 2, rng:NextNumber(3, 6), Enum.Material.Mud)
	end
end

------------------------------------------------------------------------------
-- Trees
------------------------------------------------------------------------------

local function pine(base: Vector3, scale: number, parent: Instance)
	local m = model("Pine", parent)
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local height = 34 * scale
	part({
		name = "Trunk",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(height, 2.4 * scale, 2.4 * scale),
		cframe = CFrame.new(base + Vector3.new(0, height / 2 - 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		color = vary(BARK, 0.05),
		material = Enum.Material.Wood,
	}, m)
	local green = vary(PINE_GREEN, 0.06)
	for t = 1, 3 do
		local f = (t - 1) / 3
		local width = (17 - 11 * f) * scale
		local y = height * (0.32 + 0.6 * f)
		local tierYaw = yaw * CFrame.Angles(0, t * math.rad(47), 0)
		for _, flip in { 0, math.pi } do
			part({
				name = "Needles",
				className = "WedgePart",
				size = Vector3.new(width, 7 * scale, width / 2),
				cframe = CFrame.new(base + Vector3.new(0, y, 0)) * tierYaw * CFrame.Angles(0, flip, 0) * CFrame.new(0, 0, -width / 4),
				color = green,
				material = Enum.Material.Grass,
				collide = false,
			}, m)
		end
	end
end

local function deadTree(base: Vector3, scale: number, parent: Instance)
	local m = model("DeadTree", parent)
	local height = 26 * scale
	local lean = CFrame.Angles(rng:NextNumber(-0.08, 0.08), 0, rng:NextNumber(-0.08, 0.08))
	part({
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
end

local function buildForest(parent: Instance)
	local trees = folder("Forest", parent)
	local placed = 0
	local tries = 0
	while placed < 260 and tries < 4000 do
		tries += 1
		local a = rng:NextNumber(0, math.pi * 2)
		local r = 88 + rng:NextNumber() ^ 1.4 * 150
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		-- Keep the road beyond the gate open: it runs off into the dark.
		if not (p.Z > 60 and math.abs(p.X) < 13) then
			placed += 1
			if rng:NextNumber() < 0.18 then
				deadTree(p, rng:NextNumber(0.9, 1.3), trees)
			else
				pine(p, rng:NextNumber(0.85, 1.5), trees)
			end
		end
		if tries % 200 == 0 then
			task.wait()
		end
	end
	-- A few inside the clearing's rim, away from the paths.
	for _, p in { Vector3.new(-66, 0, -30), Vector3.new(70, 0, -20), Vector3.new(-58, 0, 60), Vector3.new(64, 0, 62), Vector3.new(-30, 0, -62), Vector3.new(36, 0, -64) } do
		pine(p, rng:NextNumber(0.9, 1.2), trees)
	end
end

------------------------------------------------------------------------------
-- Camp: fire, logs, ranger station, boards, lamps
------------------------------------------------------------------------------

local function lamp(pos: Vector3, parent: Instance)
	local pole = part({
		name = "LampPole",
		size = Vector3.new(0.6, 10, 0.6),
		cframe = CFrame.new(pos + Vector3.new(0, 5, 0)),
		color = Color3.fromRGB(40, 38, 36),
		material = Enum.Material.Wood,
	}, parent)
	part({
		name = "LampArm",
		size = Vector3.new(0.3, 0.3, 2),
		cframe = pole.CFrame * CFrame.new(0, 4.6, -0.9),
		color = Color3.fromRGB(30, 30, 32),
		material = Enum.Material.Metal,
	}, parent)
	local bulb = part({
		name = "LampBulb",
		size = Vector3.new(0.9, 1.2, 0.9),
		cframe = pole.CFrame * CFrame.new(0, 4.0, -1.7),
		color = WARM,
		material = Enum.Material.Neon,
		shadow = false,
	}, parent)
	local light = pointLight(bulb, Color3.fromRGB(255, 190, 120), 24, 1.5, true)
	CollectionService:AddTag(light, "Flicker")
end

local function buildCampfire(parent: Instance)
	local fire = folder("Campfire", parent)
	for i = 0, 9 do
		local a = i / 10 * math.pi * 2
		part({
			name = "Stone",
			shape = Enum.PartType.Ball,
			size = Vector3.new(1.8, 1.3, 1.8),
			cframe = CFrame.new(math.cos(a) * 3.6, 0.4, math.sin(a) * 3.6),
			color = vary(Color3.fromRGB(90, 88, 86), 0.05),
			material = Enum.Material.Slate,
		}, fire)
	end
	for i = 0, 3 do
		part({
			name = "Log",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(5, 0.9, 0.9),
			cframe = CFrame.new(0, 0.7, 0) * CFrame.Angles(0, i * math.pi / 4, math.rad(18)),
			color = Color3.fromRGB(60, 40, 28),
			material = Enum.Material.Wood,
			collide = false,
		}, fire)
	end
	local embers = part({
		name = "Embers",
		size = Vector3.new(2.6, 0.4, 2.6),
		cframe = CFrame.new(0, 0.35, 0),
		color = Color3.fromRGB(255, 110, 30),
		material = Enum.Material.Neon,
		collide = false,
		shadow = false,
	}, fire)
	local flame = Instance.new("Fire")
	flame.Size = 7
	flame.Heat = 11
	flame.Color = Color3.fromRGB(255, 130, 40)
	flame.SecondaryColor = Color3.fromRGB(255, 60, 10)
	flame.Parent = embers
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromRGB(50, 50, 50)
	smoke.Opacity = 0.06
	smoke.RiseVelocity = 4
	smoke.Size = 3
	smoke.Parent = embers
	local sparks = Instance.new("Sparkles")
	sparks.SparkleColor = Color3.fromRGB(255, 140, 60)
	sparks.Parent = embers
	local light = pointLight(embers, Color3.fromRGB(255, 150, 70), 38, 2.6, true)
	CollectionService:AddTag(light, "Flicker")
	embers:AddTag("LobbyFire")

	-- Seat logs
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2 + 0.3
		part({
			name = "SeatLog",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(7, 1.6, 1.6),
			cframe = CFrame.new(math.cos(a) * 9, 0.8, math.sin(a) * 9) * CFrame.Angles(0, -a + math.pi / 2, 0),
			color = Color3.fromRGB(84, 62, 44),
			material = Enum.Material.Wood,
		}, parent)
	end
	-- Firewood stack and a kettle on a rock.
	for row = 0, 2 do
		for i = 0, 3 - row do
			part({
				name = "Firewood",
				shape = Enum.PartType.Cylinder,
				size = Vector3.new(3.4, 0.8, 0.8),
				cframe = CFrame.new(-13 + (i - (3 - row) / 2) * 0.85, 0.4 + row * 0.72, 5) * CFrame.Angles(0, math.rad(90), 0),
				color = vary(Color3.fromRGB(110, 80, 54), 0.05),
				material = Enum.Material.Wood,
			}, parent)
		end
	end
	local rock = part({
		name = "Rock",
		shape = Enum.PartType.Ball,
		size = Vector3.new(2.4, 1.6, 2.4),
		cframe = CFrame.new(5.2, 0.4, -2.8),
		color = Color3.fromRGB(84, 82, 80),
		material = Enum.Material.Slate,
	}, parent)
	part({
		name = "Kettle",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(1.1, 1.2, 1.2),
		cframe = CFrame.new(rock.Position + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		color = Color3.fromRGB(40, 42, 44),
		material = Enum.Material.Metal,
	}, parent)
end

local function buildRangerStation(parent: Instance)
	local m = model("RangerStation", parent)
	local origin = CFrame.new(0, 0, -44)
	local wood = Color3.fromRGB(92, 66, 46)
	local dark = Color3.fromRGB(56, 40, 30)
	-- Floor, walls (front wall has a door gap and windows), roof
	part({ name = "Floor", size = Vector3.new(22, 1, 14), cframe = origin * CFrame.new(0, 0.5, 0), color = dark, material = Enum.Material.WoodPlanks }, m)
	part({ name = "Back", size = Vector3.new(22, 10, 1), cframe = origin * CFrame.new(0, 6, -6.5), color = wood, material = Enum.Material.WoodPlanks }, m)
	for _, side in { -1, 1 } do
		part({ name = "Side", size = Vector3.new(1, 10, 14), cframe = origin * CFrame.new(side * 10.5, 6, 0), color = wood, material = Enum.Material.WoodPlanks }, m)
		part({ name = "Front", size = Vector3.new(8, 10, 1), cframe = origin * CFrame.new(side * 7, 6, 6.5), color = wood, material = Enum.Material.WoodPlanks }, m)
		-- Warm windows
		local window = part({
			name = "Window",
			size = Vector3.new(3.2, 2.6, 0.2),
			cframe = origin * CFrame.new(side * 7, 6.4, 7.05),
			color = Color3.fromRGB(255, 186, 110),
			material = Enum.Material.Neon,
			transparency = 0.25,
			shadow = false,
		}, m)
		pointLight(window, Color3.fromRGB(255, 180, 110), 14, 0.9)
		for _, d in { -1, 1 } do
			part({ name = "WindowFrame", size = Vector3.new(0.3, 3.0, 0.3), cframe = window.CFrame * CFrame.new(d * 1.65, 0, 0.05), color = dark, material = Enum.Material.Wood }, m)
		end
	end
	part({ name = "OverDoor", size = Vector3.new(6, 3, 1), cframe = origin * CFrame.new(0, 9.5, 6.5), color = wood, material = Enum.Material.WoodPlanks }, m)
	local door = part({ name = "Door", size = Vector3.new(6, 7, 0.4), cframe = origin * CFrame.new(0, 4.5, 6.5), color = dark, material = Enum.Material.Wood }, m)
	part({ name = "Knob", shape = Enum.PartType.Ball, size = Vector3.new(0.4, 0.4, 0.4), cframe = door.CFrame * CFrame.new(2.4, 0, 0.3), color = Color3.fromRGB(160, 140, 90), material = Enum.Material.Metal }, m)
	-- Roof: two slabs
	for _, side in { -1, 1 } do
		part({
			name = "Roof",
			size = Vector3.new(24, 0.8, 9.6),
			cframe = origin * CFrame.new(0, 13.4, side * 3.6) * CFrame.Angles(side * math.rad(28), 0, 0),
			color = Color3.fromRGB(46, 50, 44),
			material = Enum.Material.Slate,
		}, m)
	end
	-- Gable ends: a wedge's tall edge is at its +Z end, so the front halves
	-- turn round to put it at the ridge.
	for _, x in { -10.5, 10.5 } do
		part({ name = "Gable", className = "WedgePart", size = Vector3.new(0.8, 4.4, 7), cframe = origin * CFrame.new(x, 13.2, 3.5) * CFrame.Angles(0, math.pi, 0), color = wood, material = Enum.Material.WoodPlanks }, m)
		part({ name = "Gable", className = "WedgePart", size = Vector3.new(0.8, 4.4, 7), cframe = origin * CFrame.new(x, 13.2, -3.5), color = wood, material = Enum.Material.WoodPlanks }, m)
	end
	-- Chimney
	part({ name = "Chimney", size = Vector3.new(2.2, 7, 2.2), cframe = origin * CFrame.new(7, 15, -3), color = Color3.fromRGB(96, 90, 86), material = Enum.Material.Brick }, m)
	-- Porch + light + sign
	part({ name = "Porch", size = Vector3.new(22, 0.6, 5), cframe = origin * CFrame.new(0, 0.7, 9.5), color = dark, material = Enum.Material.WoodPlanks }, m)
	for _, x in { -10.5, 10.5 } do
		part({ name = "PorchPost", size = Vector3.new(0.7, 9, 0.7), cframe = origin * CFrame.new(x, 5, 11.6), color = dark, material = Enum.Material.Wood }, m)
	end
	part({ name = "PorchRoof", size = Vector3.new(23, 0.5, 5.6), cframe = origin * CFrame.new(0, 9.6, 9.6) * CFrame.Angles(math.rad(10), 0, 0), color = Color3.fromRGB(46, 50, 44), material = Enum.Material.Slate }, m)
	local porchLight = part({
		name = "PorchLight",
		size = Vector3.new(0.8, 1, 0.8),
		cframe = origin * CFrame.new(-3.2, 8.2, 7.2),
		color = WARM,
		material = Enum.Material.Neon,
		shadow = false,
	}, m)
	local pl = pointLight(porchLight, Color3.fromRGB(255, 190, 120), 20, 1.3, true)
	CollectionService:AddTag(pl, "Flicker")
	local board = part({
		name = "StationSign",
		size = Vector3.new(10, 1.6, 0.3),
		cframe = origin * CFrame.new(0, 11.6, 7.2),
		color = Color3.fromRGB(48, 62, 46),
		material = Enum.Material.Wood,
	}, m)
	sign(board, Enum.NormalId.Back, "RANGER STATION 99", Color3.fromRGB(230, 220, 180), Enum.Font.Merriweather)
end

-- A notice board on two posts; its front is `cf`'s -Z side.
local function noticeBoard(cf: CFrame, parent: Instance): BasePart
	local m = model("NoticeBoard", parent)
	for _, x in { -3.2, 3.2 } do
		part({ name = "Post", size = Vector3.new(0.6, 8, 0.6), cframe = cf * CFrame.new(x, 4, 0.3), color = Color3.fromRGB(70, 50, 36), material = Enum.Material.Wood }, m)
	end
	part({ name = "Roof", size = Vector3.new(8, 0.4, 1.8), cframe = cf * CFrame.new(0, 8.1, 0.1) * CFrame.Angles(math.rad(-15), 0, 0), color = Color3.fromRGB(46, 50, 44), material = Enum.Material.Slate }, m)
	return part({ name = "Board", size = Vector3.new(7, 4.6, 0.3), cframe = cf * CFrame.new(0, 5, 0.3), color = Color3.fromRGB(80, 62, 44), material = Enum.Material.WoodPlanks }, m)
end

-- A paper pinned to a board's front (-Z) face.
local function paper(board: BasePart, x: number, y: number, w: number, h: number, text: string, color: Color3?, tilt: number?)
	local p = part({
		name = "Paper",
		size = Vector3.new(w, h, 0.05),
		cframe = board.CFrame * CFrame.new(x, y, -0.18) * CFrame.Angles(0, 0, tilt or 0),
		color = color or Color3.fromRGB(226, 216, 190),
		material = Enum.Material.SmoothPlastic,
		collide = false,
	}, board.Parent :: Instance)
	local label = sign(p, Enum.NormalId.Front, text, Color3.fromRGB(30, 26, 24), Enum.Font.SpecialElite, 60)
	label.TextScaled = true
end

local function buildBoards(parent: Instance)
	-- Either side of the spawn, turned toward where you stand.
	local left = noticeBoard(CFrame.lookAt(Vector3.new(-13, 0, -13), Vector3.new(0, 0, -5)), parent)
	paper(left, 0, 1.1, 5.6, 1.4, "SURVIVE 99 NIGHTS", nil, 0)
	paper(left, -1.4, -0.8, 2.6, 2.2, "Whatever you do,\nnever follow\nthe voices.", Color3.fromRGB(210, 200, 176), 0.04)
	paper(left, 1.5, -0.8, 2.8, 2.2, "Walk into a truck's light to board.\nUp to 6 per truck.", nil, -0.03)

	local right = noticeBoard(CFrame.lookAt(Vector3.new(13, 0, -13), Vector3.new(0, 0, -5)), parent)
	paper(right, -1.7, 0.6, 2.4, 3, "MISSING\n\nlast seen\nnear the\nold road", Color3.fromRGB(236, 230, 214), 0.05)
	paper(right, 1.0, 0.9, 2.4, 2.6, "MISSING\n\nwent to get\nfirewood", Color3.fromRGB(222, 214, 196), -0.06)
	paper(right, 0.9, -1.4, 2.6, 1.1, "IT KNOWS OUR NAMES", Color3.fromRGB(190, 170, 150), 0.08)
end

local function buildSpawn(parent: Instance): SpawnLocation
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "LobbySpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(16, 1, 8)
	-- Turned round so you spawn looking at the fire and the trucks.
	spawn.CFrame = CFrame.new(0, 0.1, -18) * CFrame.Angles(0, math.pi, 0)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Parent = parent
	for _, d in spawn:GetChildren() do
		if d:IsA("Decal") then
			d:Destroy()
		end
	end
	return spawn
end

------------------------------------------------------------------------------
-- Trucks
------------------------------------------------------------------------------

local TRUCK_COLORS = {
	Color3.fromRGB(122, 40, 32), -- rusty red
	Color3.fromRGB(52, 74, 54), -- forest green
	Color3.fromRGB(196, 190, 176), -- dirty white
	Color3.fromRGB(42, 54, 78), -- faded navy
}

-- One pickup truck. Local frame: nose toward -Z (the Roblox front), bed
-- toward +Z, ground at y = 0. A plank ramp drops from the open tailgate to
-- the boarding pad.
local function truck(index: number, cf: CFrame, parent: Instance): TruckInfo
	local m = model("Truck" .. index, parent)
	local paint = TRUCK_COLORS[(index - 1) % #TRUCK_COLORS + 1]
	local metal = Color3.fromRGB(40, 40, 42)
	local function at(x: number, y: number, z: number): CFrame
		return cf * CFrame.new(x, y, z)
	end

	-- Wheels and axles
	for _, z in { -6.6, 5.4 } do
		for _, x in { -3.9, 3.9 } do
			part({ name = "Tire", shape = Enum.PartType.Cylinder, size = Vector3.new(1.5, 3.4, 3.4), cframe = at(x, 1.7, z), color = Color3.fromRGB(24, 24, 24), material = Enum.Material.Rubber }, m)
			part({ name = "Hub", shape = Enum.PartType.Cylinder, size = Vector3.new(1.6, 1.6, 1.6), cframe = at(x, 1.7, z), color = Color3.fromRGB(130, 130, 130), material = Enum.Material.DiamondPlate }, m)
		end
	end
	-- Chassis, hood, cab
	part({ name = "Chassis", size = Vector3.new(7.2, 1.0, 19.6), cframe = at(0, 2.6, -0.6), color = metal, material = Enum.Material.Metal }, m)
	part({ name = "Hood", size = Vector3.new(7.6, 2.2, 5.2), cframe = at(0, 4.2, -7.8), color = paint, material = Enum.Material.SmoothPlastic }, m)
	part({ name = "Cab", size = Vector3.new(7.6, 4.8, 5.8), cframe = at(0, 5.5, -2.3), color = paint, material = Enum.Material.SmoothPlastic }, m)
	part({ name = "CabRoof", size = Vector3.new(7.8, 0.3, 6.0), cframe = at(0, 8.0, -2.3), color = paint, material = Enum.Material.SmoothPlastic }, m)
	for _, side in { -1, 1 } do
		part({ name = "Fender", size = Vector3.new(0.6, 1.2, 4.4), cframe = at(side * 3.95, 3.95, -6.6), color = paint, material = Enum.Material.SmoothPlastic }, m)
		part({ name = "Fender", size = Vector3.new(0.6, 1.2, 4.4), cframe = at(side * 3.95, 3.95, 5.4), color = paint, material = Enum.Material.SmoothPlastic }, m)
		-- Side windows and mirrors
		part({ name = "SideWindow", size = Vector3.new(0.12, 2.0, 3.8), cframe = at(side * 3.84, 6.6, -2.4), color = Color3.fromRGB(20, 24, 30), material = Enum.Material.Glass, transparency = 0.15 }, m)
		part({ name = "Mirror", size = Vector3.new(0.4, 0.8, 0.5), cframe = at(side * 4.3, 6.2, -4.8), color = metal, material = Enum.Material.Metal }, m)
	end
	part({ name = "Windshield", size = Vector3.new(6.8, 2.3, 0.12), cframe = at(0, 6.6, -5.24), color = Color3.fromRGB(20, 24, 30), material = Enum.Material.Glass, transparency = 0.15 }, m)
	part({ name = "RearWindow", size = Vector3.new(5.6, 1.8, 0.12), cframe = at(0, 6.7, 0.64), color = Color3.fromRGB(20, 24, 30), material = Enum.Material.Glass, transparency = 0.15 }, m)
	-- Grille, bumpers, headlights, tail lights
	part({ name = "Grille", size = Vector3.new(4.4, 1.6, 0.2), cframe = at(0, 4.0, -10.45), color = Color3.fromRGB(22, 22, 22), material = Enum.Material.DiamondPlate }, m)
	part({ name = "FrontBumper", size = Vector3.new(8.0, 0.8, 0.6), cframe = at(0, 2.8, -10.6), color = Color3.fromRGB(150, 150, 150), material = Enum.Material.Metal }, m)
	part({ name = "RearBumper", size = Vector3.new(8.0, 0.6, 0.5), cframe = at(0, 2.6, 9.2), color = Color3.fromRGB(150, 150, 150), material = Enum.Material.Metal }, m)
	local headlights: { SpotLight } = {}
	for _, side in { -1, 1 } do
		local lamp = part({
			name = "Headlight",
			size = Vector3.new(1.2, 0.8, 0.2),
			cframe = at(side * 3.1, 4.2, -10.45),
			color = Color3.fromRGB(255, 244, 214),
			material = Enum.Material.Neon,
			shadow = false,
		}, m)
		local beam = Instance.new("SpotLight")
		beam.Face = Enum.NormalId.Front
		beam.Angle = 55
		beam.Range = 48
		beam.Brightness = 2.2
		beam.Color = Color3.fromRGB(255, 238, 205)
		beam.Shadows = true
		beam.Parent = lamp
		table.insert(headlights, beam)
		part({
			name = "TailLight",
			size = Vector3.new(0.4, 1.0, 0.2),
			cframe = at(side * 3.6, 4.3, 9.1),
			color = Color3.fromRGB(200, 20, 16),
			material = Enum.Material.Neon,
			shadow = false,
		}, m)
	end
	-- Roof rack with a light bar
	part({ name = "RackBar", size = Vector3.new(7.4, 0.3, 0.3), cframe = at(0, 8.3, -4.4), color = metal, material = Enum.Material.Metal }, m)
	part({ name = "RackBar", size = Vector3.new(7.4, 0.3, 0.3), cframe = at(0, 8.3, -0.4), color = metal, material = Enum.Material.Metal }, m)
	part({ name = "LightBar", size = Vector3.new(5, 0.6, 0.6), cframe = at(0, 8.75, -4.4), color = Color3.fromRGB(255, 210, 150), material = Enum.Material.Neon, shadow = false }, m)

	-- Bed: floor, walls, benches with seats
	part({ name = "BedFloor", size = Vector3.new(7.6, 0.6, 8.2), cframe = at(0, 3.3, 4.9), color = Color3.fromRGB(60, 58, 54), material = Enum.Material.DiamondPlate }, m)
	for _, side in { -1, 1 } do
		part({ name = "BedWall", size = Vector3.new(0.5, 2.4, 8.2), cframe = at(side * 3.55, 4.8, 4.9), color = paint, material = Enum.Material.SmoothPlastic }, m)
	end
	part({ name = "BedFront", size = Vector3.new(7.6, 2.4, 0.5), cframe = at(0, 4.8, 1.05), color = paint, material = Enum.Material.SmoothPlastic }, m)
	-- Tailgate hangs open, the ramp leads up to it
	part({ name = "Tailgate", size = Vector3.new(7.0, 0.4, 2.2), cframe = at(0, 3.4, 9.0) * CFrame.Angles(math.rad(80), 0, 0) * CFrame.new(0, 0, 1.0), color = paint, material = Enum.Material.SmoothPlastic, collide = false }, m)
	local rampTop = cf:PointToWorldSpace(Vector3.new(0, 3.6, 9.0))
	local rampFoot = cf:PointToWorldSpace(Vector3.new(0, 0.1, 15.5))
	local rampLen = (rampTop - rampFoot).Magnitude
	local rampCf = CFrame.lookAt((rampTop + rampFoot) / 2, rampTop)
	for _, x in { -1.6, 0, 1.6 } do
		part({
			name = "RampPlank",
			size = Vector3.new(1.4, 0.3, rampLen),
			cframe = rampCf * CFrame.new(x, 0, 0),
			color = vary(Color3.fromRGB(118, 90, 62), 0.05),
			material = Enum.Material.WoodPlanks,
		}, m)
	end
	local seats: { Seat } = {}
	for _, side in { -1, 1 } do
		part({ name = "Bench", size = Vector3.new(1.9, 1.2, 7.4), cframe = at(side * 2.35, 4.2, 4.9), color = Color3.fromRGB(84, 64, 46), material = Enum.Material.WoodPlanks }, m)
		for _, z in { 2.6, 4.9, 7.2 } do
			local seat = Instance.new("Seat")
			seat.Name = "Seat"
			seat.Anchored = true
			seat.Size = Vector3.new(1.8, 0.4, 2)
			-- Face the aisle: left seats look +X, right seats look -X.
			seat.CFrame = at(side * 2.35, 5.0, z) * CFrame.Angles(0, side * math.rad(90), 0)
			seat.Color = Color3.fromRGB(58, 50, 44)
			seat.Material = Enum.Material.Fabric
			seat.TopSurface = Enum.SurfaceType.Smooth
			seat.Parent = m
			table.insert(seats, seat)
		end
	end
	-- A jerry can by the wheel and a lantern on the cab roof
	part({ name = "GasCan", size = Vector3.new(1.0, 1.6, 1.6), cframe = at(5.0, 0.8, 0.5) * CFrame.Angles(0, 0.3, 0), color = Color3.fromRGB(150, 30, 24), material = Enum.Material.Metal }, m)
	local lantern = part({ name = "Lantern", size = Vector3.new(0.7, 1.0, 0.7), cframe = at(2.8, 8.65, -0.6), color = WARM, material = Enum.Material.Neon, shadow = false }, m)
	pointLight(lantern, Color3.fromRGB(255, 190, 120), 16, 1.2, true)

	-- Number on the doors
	for _, side in { -1, 1 } do
		local door = part({ name = "DoorNumber", size = Vector3.new(0.1, 1.6, 1.6), cframe = at(side * 3.86, 4.6, -2.4), color = paint, material = Enum.Material.SmoothPlastic, collide = false }, m)
		sign(door, if side < 0 then Enum.NormalId.Left else Enum.NormalId.Right, tostring(index), Color3.fromRGB(240, 230, 200), Enum.Font.Merriweather)
	end

	-- Boarding pad at the foot of the ramp: a glowing ring on the dirt, and a
	-- lantern post beside it.
	local padCf = cf * CFrame.new(0, 0.12, 18.5)
	local pad = part({
		name = "BoardingPad",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(0.2, 9, 9),
		cframe = padCf * CFrame.Angles(0, 0, math.rad(90)),
		color = Color3.fromRGB(255, 190, 110),
		material = Enum.Material.Neon,
		transparency = 0.72,
		collide = false,
		shadow = false,
	}, m)
	part({
		name = "BoardingPadInner",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(0.22, 7.6, 7.6),
		cframe = padCf * CFrame.Angles(0, 0, math.rad(90)),
		color = Color3.fromRGB(30, 24, 18),
		material = Enum.Material.SmoothPlastic,
		transparency = 0.35,
		collide = false,
		shadow = false,
	}, m)
	local post = part({ name = "PadPost", size = Vector3.new(0.5, 7, 0.5), cframe = cf * CFrame.new(5.6, 3.5, 19.5), color = Color3.fromRGB(60, 44, 32), material = Enum.Material.Wood }, m)
	local padLamp = part({ name = "PadLantern", size = Vector3.new(0.8, 1.1, 0.8), cframe = post.CFrame * CFrame.new(0, 3.9, 0), color = WARM, material = Enum.Material.Neon, shadow = false }, m)
	pointLight(padLamp, Color3.fromRGB(255, 190, 120), 14, 1.3)

	-- Billboard above the cab
	local anchor = part({ name = "BillboardAnchor", size = Vector3.new(1, 1, 1), cframe = at(0, 12.5, 2), transparency = 1, collide = false, shadow = false }, m)
	local bb = Instance.new("BillboardGui")
	bb.Name = "TruckBoard"
	bb.Size = UDim2.fromOffset(240, 80)
	bb.LightInfluence = 0
	bb.MaxDistance = 140
	bb.AlwaysOnTop = false
	bb.Parent = anchor
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0.5, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.Merriweather
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(240, 232, 214)
	title.TextStrokeTransparency = 0.4
	title.Text = "TRUCK " .. index
	title.Parent = bb
	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.fromScale(0, 0.52)
	status.Size = UDim2.new(1, 0, 0.42, 0)
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.GothamBold
	status.TextScaled = true
	status.TextColor3 = Color3.fromRGB(255, 200, 130)
	status.TextStrokeTransparency = 0.4
	status.Text = "Walk in to board"
	status.Parent = bb

	return {
		id = "Truck" .. index,
		index = index,
		cf = cf,
		-- Covers the bed, the ramp and the pad (local z from the cab's back
		-- wall to just past the pad).
		zoneCf = cf * CFrame.new(0, 4, 12.2),
		zoneSize = Vector3.new(10.4, 12, 22.4),
		exit = cf * CFrame.new(0, 3, 27),
		seats = seats,
		title = title,
		status = status,
		headlights = headlights,
		pad = pad,
		model = m,
	}
end

local function buildTrucks(parent: Instance): { TruckInfo }
	local lot = folder("Trucks", parent)
	local trucks: { TruckInfo } = {}
	for i, x in TRUCK_X do
		-- Rotated half a turn so the nose (local -Z) points down the road (+Z)
		-- and the bed faces the camp.
		local cf = CFrame.new(x, 0, TRUCK_Z) * CFrame.Angles(0, math.pi, 0)
		table.insert(trucks, truck(i, cf, lot))
	end
	return trucks
end

------------------------------------------------------------------------------
-- The gate and the road out
------------------------------------------------------------------------------

local function buildGate(parent: Instance)
	local m = model("Gate", parent)
	local z = 86
	local wood = Color3.fromRGB(70, 52, 38)
	for _, x in { -11, 11 } do
		part({ name = "GatePost", shape = Enum.PartType.Cylinder, size = Vector3.new(20, 2.2, 2.2), cframe = CFrame.new(x, 9, z) * CFrame.Angles(0, 0, math.rad(90)), color = wood, material = Enum.Material.Wood }, m)
		local lantern = part({ name = "GateLantern", size = Vector3.new(0.9, 1.2, 0.9), cframe = CFrame.new(x + (if x < 0 then 1.6 else -1.6), 12, z - 0.6), color = Color3.fromRGB(255, 170, 110), material = Enum.Material.Neon, shadow = false }, m)
		local l = pointLight(lantern, Color3.fromRGB(255, 160, 100), 18, 1.2, true)
		CollectionService:AddTag(l, "Flicker")
	end
	part({ name = "Crossbeam", shape = Enum.PartType.Cylinder, size = Vector3.new(26, 1.6, 1.6), cframe = CFrame.new(0, 18.4, z), color = wood, material = Enum.Material.Wood }, m)
	-- Hanging sign; its Front face (-Z) looks at the camp.
	for _, x in { -5, 5 } do
		stick(Vector3.new(x, 18, z), Vector3.new(x, 16.4, z), 0.12, Color3.fromRGB(60, 60, 60), Enum.Material.Metal, m, false)
	end
	local board = part({ name = "GateSign", size = Vector3.new(14, 3.6, 0.4), cframe = CFrame.new(0, 14.6, z) * CFrame.Angles(0, 0, math.rad(1.5)), color = Color3.fromRGB(64, 46, 34), material = Enum.Material.WoodPlanks }, m)
	sign(board, Enum.NormalId.Front, "99 NIGHTS\nTHE UNKNOWN", Color3.fromRGB(226, 214, 190), Enum.Font.Merriweather)
	-- A broken fence running off either side of the gate.
	for _, side in { -1, 1 } do
		for i = 0, 6 do
			local x = side * (14 + i * 5)
			local h = 4 + rng:NextNumber(-0.6, 0.6)
			part({ name = "FencePost", size = Vector3.new(0.6, h, 0.6), cframe = CFrame.new(x, h / 2, z + rng:NextNumber(-0.4, 0.4)) * CFrame.Angles(rng:NextNumber(-0.1, 0.1), 0, rng:NextNumber(-0.1, 0.1)), color = wood, material = Enum.Material.Wood }, m)
			if i < 6 and rng:NextNumber() < 0.75 then
				part({ name = "FenceRail", size = Vector3.new(5, 0.4, 0.3), cframe = CFrame.new(x + side * 2.5, 2.8 + rng:NextNumber(-0.3, 0.3), z) * CFrame.Angles(0, 0, rng:NextNumber(-0.12, 0.12)), color = wood, material = Enum.Material.Wood }, m)
			end
		end
	end
	-- Road sign by the lot, with something scratched under it
	local post = part({ name = "RoadSignPost", size = Vector3.new(0.5, 8, 0.5), cframe = CFrame.new(-15, 4, 72), color = Color3.fromRGB(110, 110, 110), material = Enum.Material.Metal }, m)
	local plate = part({ name = "RoadSign", size = Vector3.new(5, 2.4, 0.2), cframe = post.CFrame * CFrame.new(0, 2.6, -0.3), color = Color3.fromRGB(212, 180, 40), material = Enum.Material.Metal }, m)
	sign(plate, Enum.NormalId.Front, "FOREST ROAD\nNO SERVICE · 99 MI", Color3.fromRGB(20, 20, 20), Enum.Font.GothamBold)
	local scratch = part({ name = "NailedPlank", size = Vector3.new(4.4, 0.9, 0.15), cframe = post.CFrame * CFrame.new(0.3, 0.6, -0.33) * CFrame.Angles(0, 0, -0.06), color = Color3.fromRGB(96, 74, 52), material = Enum.Material.Wood, collide = false }, m)
	sign(scratch, Enum.NormalId.Front, "DON'T COME BACK", Color3.fromRGB(150, 28, 24), Enum.Font.SpecialElite)
end

local function buildBoundary(parent: Instance)
	-- An invisible ring of walls keeps everyone in the clearing.
	local f = folder("Boundary", parent)
	local n = 48
	for i = 0, n - 1 do
		local a = (i + 0.5) / n * math.pi * 2
		local width = 2 * math.pi * CLEARING_RADIUS / n + 1
		part({
			name = "Wall",
			size = Vector3.new(width, 80, 2),
			cframe = CFrame.lookAt(Vector3.new(math.cos(a) * CLEARING_RADIUS, 40, math.sin(a) * CLEARING_RADIUS), Vector3.new(0, 40, 0)),
			transparency = 1,
			shadow = false,
		}, f)
	end
end

-- Where the client's Watcher may stand: between the trees beyond the light,
-- turned to look at the camp. Invisible markers; the client reads them.
local function buildWatcherSpots(parent: Instance)
	local f = folder("WatcherSpots", parent)
	for _, p in {
		Vector3.new(8, 0, 150),
		Vector3.new(-26, 0, 128),
		Vector3.new(70, 0, 112),
		Vector3.new(-96, 0, 70),
		Vector3.new(118, 0, 10),
		Vector3.new(-120, 0, -40),
		Vector3.new(60, 0, -110),
		Vector3.new(-40, 0, -116),
	} do
		part({
			name = "Spot",
			size = Vector3.new(1, 1, 1),
			cframe = CFrame.lookAt(p, Vector3.new(0, 0, 0)),
			transparency = 1,
			collide = false,
			shadow = false,
		}, f)
	end
end

function LobbyMap.build(): LobbyInfo
	local root = Instance.new("Folder")
	root.Name = "Lobby"
	root.Parent = Workspace
	buildTerrain()
	buildCampfire(root)
	buildRangerStation(root)
	buildBoards(root)
	for _, p in { Vector3.new(-16, 0, 14), Vector3.new(16, 0, 14), Vector3.new(-16, 0, 62), Vector3.new(16, 0, 62), Vector3.new(-30, 0, -28), Vector3.new(30, 0, -28) } do
		lamp(p, root)
	end
	local trucks = buildTrucks(root)
	buildGate(root)
	buildBoundary(root)
	local spawn = buildSpawn(root)
	buildWatcherSpots(root)
	buildForest(root)
	return { spawn = spawn, trucks = trucks }
end

return LobbyMap
