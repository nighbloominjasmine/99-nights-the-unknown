--!strict
-- Landmarks: the far places of the forest, which Stage 1 left as invisible
-- markers. The Research Facility, the Military Base (its landing pad is where
-- the ending's helicopter lands), the Ancient Ruins, the Underground Tunnels,
-- the Hidden Caves, Monster Territory and the Heart of the Forest. It also
-- adds a dock at the lake and hides the ten story pages (Shared/Lore).
--
-- MapBuilder calls shapeTerrain() right after the terrain, so clearings and
-- caves exist before the forest grows around them, then build() at the end.
-- Positions and sizes come from Shared/Locations.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locations = require(Shared.Locations)

local Landmarks = {}

export type Info = {
	helipad: Vector3, -- top centre of the landing pad
	heart: Vector3,
}

local rng = Random.new(4242)
local terrain = Workspace.Terrain
local siteY: { [string]: number } = {}

local LAKE = Vector3.new(260, 0, -220) -- MapBuilder's lake
local LAKE_RADIUS = 72
local WATER_LEVEL = -3

------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include
rayParams.FilterDescendantsInstances = { terrain }
rayParams.IgnoreWater = true

local function groundY(x: number, z: number): number
	local hit = Workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -600, 0), rayParams)
	return if hit then hit.Position.Y else 0
end

local function folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

type Props = {
	size: Vector3,
	cf: CFrame,
	color: Color3?,
	mat: Enum.Material?,
	shape: Enum.PartType?,
	collide: boolean?,
	transparency: number?,
	name: string?,
	class: string?,
	shadow: boolean?,
}

local function P(parent: Instance, p: Props): BasePart
	local inst: BasePart
	if p.class then
		inst = Instance.new(p.class :: any) :: BasePart
	else
		local pp = Instance.new("Part")
		if p.shape then
			pp.Shape = p.shape
		end
		inst = pp
	end
	inst.Anchored = true
	inst.Size = p.size
	inst.CFrame = p.cf
	inst.Color = p.color or Color3.fromRGB(120, 120, 120)
	inst.Material = p.mat or Enum.Material.SmoothPlastic
	inst.TopSurface = Enum.SurfaceType.Smooth
	inst.BottomSurface = Enum.SurfaceType.Smooth
	inst.Transparency = p.transparency or 0
	inst.CastShadow = p.shadow ~= false
	if p.collide == false then
		inst.CanCollide = false
		inst.CanTouch = false
		inst.CanQuery = false
	end
	inst.Name = p.name or "Part"
	inst.Parent = parent
	return inst
end

-- A cylinder from a to b (Roblox cylinders run along X).
local function rod(parent: Instance, a: Vector3, b: Vector3, thickness: number, color: Color3, mat: Enum.Material?, collide: boolean?): BasePart
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	return P(parent, {
		name = "Rod",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(len, thickness, thickness),
		cf = CFrame.lookAt(mid, b) * CFrame.Angles(0, math.rad(90), 0),
		color = color,
		mat = mat or Enum.Material.Wood,
		collide = collide,
	})
end

local function light(parent: BasePart, color: Color3, range: number, brightness: number, flicker: boolean?): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	-- Only the big lights cast shadows: dozens of small shadow-casting lights
	-- cost a lot of frame time on phones and hardly show.
	l.Shadows = range >= 14
	l.Parent = parent
	if flicker then
		CollectionService:AddTag(l, "Flicker")
	end
	return l
end

local function sign(p: BasePart, face: Enum.NormalId, text: string, color: Color3, font: Enum.Font?)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 1
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(1, 1)
	t.Font = font or Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = color
	t.Text = text
	t.Parent = gui
	gui.Parent = p
end

-- `cf` is a spot on the ground; the crate sits on it.
local function crate(parent: Instance, cf: CFrame, lootTable: string)
	local c = P(parent, {
		name = "LootCrate",
		size = Vector3.new(3.2, 2.4, 2.4),
		cf = cf * CFrame.new(0, 1.2, 0) * CFrame.Angles(0, rng:NextNumber(-0.4, 0.4), 0),
		color = Color3.fromRGB(96, 78, 56),
		mat = Enum.Material.WoodPlanks,
	})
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

-- A torn diary page lying on a surface. `cf` is the surface point.
local function page(parent: Instance, id: string, cf: CFrame)
	local p = P(parent, {
		name = "LorePage",
		size = Vector3.new(1.1, 0.05, 1.5),
		cf = cf * CFrame.new(0, 0.03, 0) * CFrame.Angles(0, rng:NextNumber(-0.6, 0.6), 0),
		color = Color3.fromRGB(226, 214, 184),
		shadow = false,
	})
	p.CanCollide = false
	p:SetAttribute("PageId", id)
	local glow = light(p, Color3.fromRGB(255, 226, 170), 7, 0.6)
	glow.Shadows = false
	local motes = Instance.new("ParticleEmitter")
	motes.Rate = 1.5
	motes.Lifetime = NumberRange.new(1.5, 2.5)
	motes.Speed = NumberRange.new(0.3, 0.8)
	motes.SpreadAngle = Vector2.new(40, 40)
	motes.Size = NumberSequence.new(0.12)
	motes.LightEmission = 1
	motes.Color = ColorSequence.new(Color3.fromRGB(255, 230, 180))
	motes.Parent = p
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Read"
	prompt.ActionText = "Read"
	prompt.ObjectText = "Torn page"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = p
	CollectionService:AddTag(p, "LorePage")
end

local function siteFrame(id: string, facing: Vector3?): CFrame
	local loc = Locations.byId[id]
	local y = siteY[id] or groundY(loc.pos.X, loc.pos.Z)
	local c = Vector3.new(loc.pos.X, y, loc.pos.Z)
	if facing then
		return CFrame.lookAt(c, c + facing)
	end
	return CFrame.new(c)
end

local CONCRETE = Color3.fromRGB(118, 118, 114)
local DARK_CONCRETE = Color3.fromRGB(82, 82, 80)
local OLIVE = Color3.fromRGB(78, 86, 56)
local BONE = Color3.fromRGB(222, 214, 192)
local OLD_WOOD = Color3.fromRGB(86, 68, 52)
local STONE = Color3.fromRGB(104, 104, 98)

------------------------------------------------------------------------------
-- Terrain: clearings, the cave and the tunnels
------------------------------------------------------------------------------

-- Levels a round clearing with terraced edges, so a site on a hillside gets
-- steps instead of a sheer wall. Returns the clearing's ground height.
local function flatten(loc: Locations.Location, padMaterial: Enum.Material): number
	local c = loc.pos
	local y = groundY(c.X, c.Z)
	local r = loc.clear
	for k = 3, 0, -1 do
		local rr = r + k * 7
		terrain:FillCylinder(CFrame.new(c.X, y + k * 3 + 60, c.Z), 120, rr, Enum.Material.Air)
	end
	for k = 3, 0, -1 do
		local rr = r + k * 7
		local top = y - k * 3
		terrain:FillCylinder(CFrame.new(c.X, top - 20, c.Z), 40, rr, if k == 0 then padMaterial else Enum.Material.Grass)
	end
	return y
end

local function carveTunnels()
	local T = siteFrame("Tunnels", Vector3.new(1, 0, 0))
	-- Where the ground above the corridor is low, the corridor would break
	-- through. Note those spots first, then cover them after carving.
	local thin: { number } = {}
	for z = -28, -110, -4 do
		local p = (T * CFrame.new(0, 0, z)).Position
		local ceiling = T.Position.Y + (if z < -90 then -6 else -8)
		if groundY(p.X, p.Z) < ceiling + 5 then
			table.insert(thin, z)
		end
	end
	-- The ramp: down 18 studs over 27, from the bunker to the corridor.
	local mid = Vector3.new(0, -9, -13.5)
	local d = Vector3.new(0, -18, -27).Unit
	local up = Vector3.new(0, 27, -18).Unit
	terrain:FillBlock(T * CFrame.lookAt(mid + up * 5, mid + up * 5 + d), Vector3.new(10, 10, 36), Enum.Material.Air)
	-- The corridor and the room at its end.
	terrain:FillBlock(T * CFrame.new(0, -13, -58.5), Vector3.new(10, 10, 66), Enum.Material.Air)
	terrain:FillBlock(T * CFrame.new(0, -12, -100), Vector3.new(22, 12, 20), Enum.Material.Air)
	for _, z in thin do
		local top = if z < -90 then -6 else -8
		local width = if z < -90 then 24 else 12
		terrain:FillBlock(T * CFrame.new(0, top + 3, z), Vector3.new(width, 6, 4.5), Enum.Material.Ground)
	end
end

local function shapeCaves()
	local C = siteFrame("Caves", Vector3.new(0, 0, -1)) -- faces the camp
	-- A rocky hill behind the clearing...
	terrain:FillBall((C * CFrame.new(0, -6, 40)).Position, 33, Enum.Material.Rock)
	-- ...a winding way in, and a chamber inside.
	for i = 0, 8 do
		local z = 4 + i * 3
		local x = math.sin(i / 8 * math.pi) * 3
		terrain:FillBall((C * CFrame.new(x, 5, z)).Position, 6, Enum.Material.Air)
	end
	terrain:FillBall((C * CFrame.new(0, 9, 37)).Position, 13, Enum.Material.Air)
	-- A flat floor.
	terrain:FillBlock(C * CFrame.new(0, -3, 34), Vector3.new(28, 6, 32), Enum.Material.Rock)
end

function Landmarks.shapeTerrain()
	local pads: { [string]: Enum.Material } = {
		Facility = Enum.Material.Ground,
		MilitaryBase = Enum.Material.Ground,
		Ruins = Enum.Material.Grass,
		Tunnels = Enum.Material.Ground,
		Caves = Enum.Material.Ground,
		Territory = Enum.Material.Mud,
		Heart = Enum.Material.LeafyGrass,
	}
	for id, material in pads do
		siteY[id] = flatten(Locations.byId[id], material)
		task.wait()
	end
	carveTunnels()
	shapeCaves()
end

------------------------------------------------------------------------------
-- The Research Facility
------------------------------------------------------------------------------

local function buildFacility(parent: Instance)
	local f = folder(parent, "ResearchFacility")
	local base = siteFrame("Facility", Vector3.new(0, 0, 1)) -- the door faces the camp
	P(f, { name = "Yard", size = Vector3.new(62, 0.4, 50), cf = base * CFrame.new(0, 0.2, 0), color = DARK_CONCRETE, mat = Enum.Material.Concrete })

	-- The building
	local W, D, H = 36, 24, 12
	local b = base * CFrame.new(0, 0.4, 6)
	local wall = { color = CONCRETE, mat = Enum.Material.Concrete }
	P(f, { name = "Floor", size = Vector3.new(W, 0.5, D), cf = b * CFrame.new(0, 0.25, 0), color = Color3.fromRGB(150, 150, 146), mat = Enum.Material.Concrete })
	P(f, { name = "Wall", size = Vector3.new(W, H, 1), cf = b * CFrame.new(0, H / 2, D / 2), color = wall.color, mat = wall.mat })
	P(f, { name = "Wall", size = Vector3.new(1, H, D), cf = b * CFrame.new(-W / 2, H / 2, 0), color = wall.color, mat = wall.mat })
	P(f, { name = "Wall", size = Vector3.new(1, H, D), cf = b * CFrame.new(W / 2, H / 2, 0), color = wall.color, mat = wall.mat })
	for _, x in { -10.5, 10.5 } do
		P(f, { name = "Wall", size = Vector3.new(15, H, 1), cf = b * CFrame.new(x, H / 2, -D / 2), color = wall.color, mat = wall.mat })
		-- Dark, broken windows
		P(f, { name = "Window", size = Vector3.new(5, 3, 1.1), cf = b * CFrame.new(x, 7, -D / 2), color = Color3.fromRGB(16, 20, 22), mat = Enum.Material.Glass })
	end
	P(f, { name = "Lintel", size = Vector3.new(6, 3, 1), cf = b * CFrame.new(0, H - 1.5, -D / 2), color = wall.color, mat = wall.mat })
	-- Part of the roof has fallen in.
	P(f, { name = "Roof", size = Vector3.new(W + 1, 1, 14.5), cf = b * CFrame.new(0, H + 0.5, 5.25), color = DARK_CONCRETE, mat = Enum.Material.Concrete })
	P(f, {
		name = "Roof",
		size = Vector3.new(18.5, 1, 10.5),
		cf = b * CFrame.new(-9.25, H - 0.6, -7.2) * CFrame.Angles(math.rad(-10), 0, math.rad(4)),
		color = DARK_CONCRETE,
		mat = Enum.Material.Concrete,
	})
	for _ = 1, 5 do
		P(f, {
			name = "Rubble",
			size = Vector3.new(rng:NextNumber(1, 3), rng:NextNumber(0.6, 1.4), rng:NextNumber(1, 3)),
			cf = b * CFrame.new(rng:NextNumber(2, 8), 0.9, rng:NextNumber(-10, -3)) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6), 0),
			color = CONCRETE,
			mat = Enum.Material.Concrete,
		})
	end
	-- Inner wall: the lab at the back left.
	P(f, { name = "Wall", size = Vector3.new(14, H, 0.8), cf = b * CFrame.new(-11, H / 2, 1), color = Color3.fromRGB(170, 170, 164), mat = Enum.Material.Plaster })

	-- The broken containment tank
	local tank = b * CFrame.new(-11, 0.5, 6.5)
	P(f, { name = "TankBase", shape = Enum.PartType.Cylinder, size = Vector3.new(1, 7, 7), cf = tank * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), color = Color3.fromRGB(60, 64, 66), mat = Enum.Material.Metal })
	P(f, { name = "TankGlass", shape = Enum.PartType.Cylinder, size = Vector3.new(8, 6, 6), cf = tank * CFrame.new(0, 5, 0) * CFrame.Angles(0, 0, math.rad(90)), color = Color3.fromRGB(150, 200, 190), mat = Enum.Material.Glass, transparency = 0.65 })
	local goo = P(f, { name = "TankFluid", shape = Enum.PartType.Cylinder, size = Vector3.new(1.6, 5.6, 5.6), cf = tank * CFrame.new(0, 1.8, 0) * CFrame.Angles(0, 0, math.rad(90)), color = Color3.fromRGB(80, 160, 110), mat = Enum.Material.Neon, transparency = 0.35, collide = false })
	light(goo, Color3.fromRGB(90, 255, 160), 14, 0.8, true)
	P(f, { name = "TankCap", shape = Enum.PartType.Cylinder, size = Vector3.new(1, 7, 7), cf = tank * CFrame.new(0, 9.5, 0) * CFrame.Angles(0, 0, math.rad(90)), color = Color3.fromRGB(60, 64, 66), mat = Enum.Material.Metal })
	for i = 1, 6 do
		P(f, {
			name = "Shard",
			class = "WedgePart",
			size = Vector3.new(0.1, rng:NextNumber(0.6, 1.6), rng:NextNumber(0.6, 1.4)),
			cf = tank * CFrame.new(math.cos(i) * 4.5, 0.6, math.sin(i) * 4.5 - 1) * CFrame.Angles(0, rng:NextNumber(0, 6), math.rad(90)),
			color = Color3.fromRGB(170, 210, 200),
			mat = Enum.Material.Glass,
			transparency = 0.4,
			collide = false,
		})
	end

	-- Lab benches and terminals
	for i, x in { 2, 9, 15 } do
		local bench = b * CFrame.new(x, 0.5, 6)
		P(f, { name = "Bench", size = Vector3.new(5, 3, 2.4), cf = bench * CFrame.new(0, 1.5, 0), color = Color3.fromRGB(150, 156, 160), mat = Enum.Material.Metal })
		for j = 1, 3 do
			P(f, {
				name = "Flask",
				shape = Enum.PartType.Cylinder,
				size = Vector3.new(0.9, 0.5, 0.5),
				cf = bench * CFrame.new(-1.6 + j, 3.45, rng:NextNumber(-0.5, 0.5)) * CFrame.Angles(0, 0, math.rad(90)),
				color = if (i + j) % 2 == 0 then Color3.fromRGB(110, 220, 150) else Color3.fromRGB(200, 220, 230),
				mat = Enum.Material.Glass,
				transparency = 0.3,
				collide = false,
			})
		end
	end
	local function terminal(cf: CFrame, text: string)
		P(f, { name = "Desk", size = Vector3.new(4, 2.8, 2.2), cf = cf * CFrame.new(0, 1.4, 0), color = Color3.fromRGB(70, 72, 76), mat = Enum.Material.Metal })
		P(f, { name = "Monitor", size = Vector3.new(2.4, 1.8, 1.4), cf = cf * CFrame.new(0, 3.7, 0.2), color = Color3.fromRGB(40, 42, 44) })
		local screen = P(f, { name = "Screen", size = Vector3.new(2, 1.4, 0.1), cf = cf * CFrame.new(0, 3.7, -0.55), color = Color3.fromRGB(30, 90, 60), mat = Enum.Material.Neon, collide = false })
		sign(screen, Enum.NormalId.Front, text, Color3.fromRGB(150, 255, 190), Enum.Font.Code)
		light(screen, Color3.fromRGB(110, 255, 170), 8, 0.6, true)
	end
	terminal(b * CFrame.new(-14, 0.5, -4) * CFrame.Angles(0, math.rad(90), 0), "CH.4 >> RECORDING\n\"come and see\"")
	terminal(b * CFrame.new(-6, 0.5, -4) * CFrame.Angles(0, math.rad(-90), 0), "SUBJECT: CHOIR\nEXPOSURES: 3/3")
	-- The researcher's desk, with the log.
	local desk = b * CFrame.new(12, 0.5, -6)
	P(f, { name = "Desk", size = Vector3.new(5, 2.8, 2.6), cf = desk * CFrame.new(0, 1.4, 0), color = Color3.fromRGB(96, 84, 70), mat = Enum.Material.Wood })
	P(f, { name = "Chair", size = Vector3.new(1.8, 0.4, 1.8), cf = desk * CFrame.new(1, 1.6, 2) * CFrame.Angles(0, 0, math.rad(80)), color = Color3.fromRGB(40, 40, 44) })
	page(f, "Facility", desk * CFrame.new(-0.8, 2.8, 0))

	-- Fence with a gate facing the camp; some panels are down.
	local hw, hd = 30, 24
	local function fenceSide(a: Vector3, bEnd: Vector3)
		local len = (bEnd - a).Magnitude
		local n = math.floor(len / 6)
		for i = 0, n do
			local p = a:Lerp(bEnd, i / n)
			local post = base * CFrame.new(p)
			P(f, { name = "Post", size = Vector3.new(0.5, 8, 0.5), cf = post * CFrame.new(0, 4, 0), color = Color3.fromRGB(90, 90, 92), mat = Enum.Material.Metal })
			if i < n then
				local q = a:Lerp(bEnd, (i + 0.5) / n)
				if math.abs(q.X) < 6 and q.Z < -hd + 1 then
					continue -- the gate
				end
				if rng:NextNumber() < 0.15 then
					continue -- a gap
				end
				local panelCf = base * CFrame.lookAt(q + Vector3.new(0, 4, 0), q + Vector3.new(0, 4, 0) + (bEnd - a).Unit) * CFrame.Angles(0, math.rad(90), 0)
				local tilt = if rng:NextNumber() < 0.15 then CFrame.Angles(math.rad(rng:NextNumber(-25, 25)), 0, 0) else CFrame.identity
				P(f, { name = "Fence", size = Vector3.new(len / n, 7, 0.12), cf = panelCf * tilt, color = Color3.fromRGB(120, 124, 126), mat = Enum.Material.DiamondPlate, transparency = 0.55 })
			end
		end
	end
	fenceSide(Vector3.new(-hw, 0, -hd), Vector3.new(hw, 0, -hd))
	fenceSide(Vector3.new(hw, 0, -hd), Vector3.new(hw, 0, hd))
	fenceSide(Vector3.new(hw, 0, hd), Vector3.new(-hw, 0, hd))
	fenceSide(Vector3.new(-hw, 0, hd), Vector3.new(-hw, 0, -hd))

	-- The sign at the gate
	local gate = base * CFrame.new(-8, 0, -hd - 3)
	P(f, { name = "SignPost", size = Vector3.new(0.4, 4, 0.4), cf = gate * CFrame.new(-3, 2, 0), color = Color3.fromRGB(80, 80, 80), mat = Enum.Material.Metal })
	P(f, { name = "SignPost", size = Vector3.new(0.4, 4, 0.4), cf = gate * CFrame.new(3, 2, 0), color = Color3.fromRGB(80, 80, 80), mat = Enum.Material.Metal })
	local board = P(f, { name = "Sign", size = Vector3.new(7.5, 3, 0.2), cf = gate * CFrame.new(0, 4.6, 0), color = Color3.fromRGB(220, 220, 214), mat = Enum.Material.Metal })
	sign(board, Enum.NormalId.Front, "NORTHWOOD RESEARCH STATION\nRESTRICTED AREA", Color3.fromRGB(150, 30, 30))

	-- A floodlight that still works, sometimes.
	local pole = base * CFrame.new(hw - 4, 0, -hd + 4)
	P(f, { name = "Pole", size = Vector3.new(0.6, 14, 0.6), cf = pole * CFrame.new(0, 7, 0), color = Color3.fromRGB(70, 70, 72), mat = Enum.Material.Metal })
	local lamp = P(f, { name = "Floodlight", size = Vector3.new(1.6, 1.2, 1), cf = CFrame.lookAt((pole * CFrame.new(0, 14, 0)).Position, (b * CFrame.new(0, 2, -D / 2)).Position), color = Color3.fromRGB(250, 246, 220), mat = Enum.Material.Neon })
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Range = 50
	spot.Angle = 60
	spot.Brightness = 2.5
	spot.Shadows = true
	spot.Color = Color3.fromRGB(230, 240, 255)
	spot.Parent = lamp
	CollectionService:AddTag(spot, "Flicker")

	-- Satellite dish and machinery outside
	local dish = b * CFrame.new(10, H + 1, 8)
	P(f, { name = "DishStand", size = Vector3.new(0.8, 3, 0.8), cf = dish * CFrame.new(0, 1.5, 0), color = Color3.fromRGB(150, 150, 150), mat = Enum.Material.Metal })
	P(f, { name = "Dish", shape = Enum.PartType.Cylinder, size = Vector3.new(0.5, 7, 7), cf = dish * CFrame.new(0, 4, 0) * CFrame.Angles(0, math.rad(30), math.rad(50)), color = Color3.fromRGB(210, 210, 206), mat = Enum.Material.Metal })
	for _, x in { -6, 0 } do
		P(f, { name = "Unit", size = Vector3.new(4, 3.4, 3), cf = b * CFrame.new(x, 1.7, D / 2 + 2.5), color = Color3.fromRGB(140, 146, 140), mat = Enum.Material.DiamondPlate })
	end

	crate(f, b * CFrame.new(-15, 0.5, -9), "Facility")
	crate(f, b * CFrame.new(16, 0.5, 9), "Facility")
	crate(f, base * CFrame.new(-22, 0.4, -14), "Facility")
end

------------------------------------------------------------------------------
-- The Military Base, and the landing pad
------------------------------------------------------------------------------

local function sandbags(parent: Instance, cf: CFrame, length: number)
	local n = math.max(1, math.floor(length / 2.6))
	for layer = 0, 1 do
		for i = 0, n - 1 do
			local x = (i - (n - 1) / 2) * 2.6 + layer * 1.3
			if layer == 1 and i == n - 1 then
				continue
			end
			P(parent, {
				name = "Sandbag",
				size = Vector3.new(2.5, 1.2, 1.6),
				cf = cf * CFrame.new(x, 0.6 + layer * 1.15, 0) * CFrame.Angles(0, rng:NextNumber(-0.08, 0.08), 0),
				color = Color3.fromRGB(150, 136, 100),
				mat = Enum.Material.Fabric,
			})
		end
	end
end

local function tent(parent: Instance, cf: CFrame): CFrame
	for _, s in { -1, 1 } do
		P(parent, {
			name = "Canvas",
			size = Vector3.new(0.25, 4.6, 7),
			cf = cf * CFrame.new(s * 1.45, 1.75, 0) * CFrame.Angles(0, 0, math.rad(-s * 38)),
			color = OLIVE,
			mat = Enum.Material.Fabric,
		})
	end
	P(parent, { name = "Cot", size = Vector3.new(1.8, 0.7, 5), cf = cf * CFrame.new(0, 0.35, 0), color = Color3.fromRGB(70, 74, 60), mat = Enum.Material.Fabric })
	return cf * CFrame.new(0, 0.7, 1)
end

local function buildMilitaryBase(parent: Instance): Vector3
	local f = folder(parent, "MilitaryBase")
	local base = siteFrame("MilitaryBase", Vector3.new(-1, 0, 0)) -- the gate faces the camp

	-- The landing pad
	local pad = base * CFrame.new(0, 0, 10)
	local vertical = CFrame.Angles(0, 0, math.rad(90))
	P(f, { name = "Helipad", shape = Enum.PartType.Cylinder, size = Vector3.new(0.8, 30, 30), cf = pad * CFrame.new(0, 0.4, 0) * vertical, color = Color3.fromRGB(96, 96, 94), mat = Enum.Material.Concrete })
	P(f, { name = "PadRing", shape = Enum.PartType.Cylinder, size = Vector3.new(0.9, 27, 27), cf = pad * CFrame.new(0, 0.45, 0) * vertical, color = Color3.fromRGB(210, 180, 60), mat = Enum.Material.Concrete })
	P(f, { name = "PadInner", shape = Enum.PartType.Cylinder, size = Vector3.new(1, 25, 25), cf = pad * CFrame.new(0, 0.5, 0) * vertical, color = Color3.fromRGB(96, 96, 94), mat = Enum.Material.Concrete })
	local white = Color3.fromRGB(232, 232, 228)
	P(f, { name = "H", size = Vector3.new(1.4, 0.1, 9), cf = pad * CFrame.new(-3, 1.02, 0), color = white, mat = Enum.Material.Concrete })
	P(f, { name = "H", size = Vector3.new(1.4, 0.1, 9), cf = pad * CFrame.new(3, 1.02, 0), color = white, mat = Enum.Material.Concrete })
	P(f, { name = "H", size = Vector3.new(4.6, 0.1, 1.4), cf = pad * CFrame.new(0, 1.02, 0), color = white, mat = Enum.Material.Concrete })
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local bulb = P(f, {
			name = "PadLight",
			shape = Enum.PartType.Ball,
			size = Vector3.new(0.6, 0.6, 0.6),
			cf = pad * CFrame.new(math.cos(a) * 14.2, 1.1, math.sin(a) * 14.2),
			color = Color3.fromRGB(255, 60, 50),
			mat = Enum.Material.Neon,
			collide = false,
		})
		if i % 4 == 0 then
			light(bulb, Color3.fromRGB(255, 70, 60), 10, 0.8)
		end
	end

	-- Sandbag walls and the gate
	sandbags(f, base * CFrame.new(-12, 0, -22), 14)
	sandbags(f, base * CFrame.new(12, 0, -22), 14)
	sandbags(f, base * CFrame.new(-24, 0, 0) * CFrame.Angles(0, math.rad(90), 0), 18)
	sandbags(f, base * CFrame.new(24, 0, 8) * CFrame.Angles(0, math.rad(90), 0), 22)
	local gate = base * CFrame.new(0, 0, -23)
	for _, x in { -4.5, 4.5 } do
		P(f, { name = "GatePost", size = Vector3.new(0.8, 4, 0.8), cf = gate * CFrame.new(x, 2, 0), color = Color3.fromRGB(60, 60, 60), mat = Enum.Material.Metal })
	end
	-- The barrier arm, left up and broken.
	for i = 0, 3 do
		P(f, {
			name = "Barrier",
			size = Vector3.new(2.2, 0.5, 0.5),
			cf = gate * CFrame.new(-4.5, 3.6, 0) * CFrame.Angles(0, 0, math.rad(62)) * CFrame.new(1.1 + i * 2.2, 0, 0),
			color = if i % 2 == 0 then Color3.fromRGB(200, 40, 40) else Color3.fromRGB(230, 230, 230),
			collide = false,
		})
	end
	local board = P(f, { name = "Sign", size = Vector3.new(8, 3.2, 0.2), cf = gate * CFrame.new(9, 3.6, -1), color = Color3.fromRGB(210, 190, 60), mat = Enum.Material.Metal })
	sign(board, Enum.NormalId.Front, "QUARANTINE ZONE\nDO NOT ENTER", Color3.fromRGB(30, 30, 30))
	P(f, { name = "SignPost", size = Vector3.new(0.4, 2.4, 0.4), cf = gate * CFrame.new(9, 1.2, -1), color = Color3.fromRGB(60, 60, 60), mat = Enum.Material.Metal })

	-- Tents
	local cot = tent(f, base * CFrame.new(-15, 0, -8) * CFrame.Angles(0, math.rad(10), 0))
	page(f, "Order", cot)
	tent(f, base * CFrame.new(-15, 0, 4) * CFrame.Angles(0, math.rad(-8), 0))

	-- Watchtower with a ladder and a dead searchlight
	local tower = base * CFrame.new(18, 0, -14)
	local wood = Color3.fromRGB(96, 80, 60)
	for _, x in { -3, 3 } do
		for _, z in { -3, 3 } do
			P(f, { name = "Leg", size = Vector3.new(0.8, 16, 0.8), cf = tower * CFrame.new(x, 8, z), color = wood, mat = Enum.Material.Wood })
			P(f, { name = "RoofPost", size = Vector3.new(0.4, 3.6, 0.4), cf = tower * CFrame.new(x, 18.4, z), color = wood, mat = Enum.Material.Wood })
		end
	end
	P(f, { name = "Platform", size = Vector3.new(8, 0.6, 8), cf = tower * CFrame.new(0, 16.3, 0), color = wood, mat = Enum.Material.WoodPlanks })
	P(f, { name = "Roof", size = Vector3.new(9, 0.5, 9), cf = tower * CFrame.new(0, 20.4, 0), color = OLIVE, mat = Enum.Material.CorrodedMetal })
	for i = 0, 3 do
		local a = i * math.pi / 2
		if i ~= 3 then -- the ladder side stays open
			P(f, { name = "Rail", size = Vector3.new(8, 1.2, 0.3), cf = tower * CFrame.Angles(0, a, 0) * CFrame.new(0, 17.2, 3.9), color = wood, mat = Enum.Material.Wood })
		end
	end
	P(f, { name = "Ladder", class = "TrussPart", size = Vector3.new(2, 16, 2), cf = tower * CFrame.new(-5, 8, 0), color = wood, mat = Enum.Material.Wood })
	P(f, { name = "Searchlight", shape = Enum.PartType.Cylinder, size = Vector3.new(1.6, 1.6, 1.6), cf = tower * CFrame.new(0, 17.6, -2.5) * CFrame.Angles(0, math.rad(90), math.rad(-15)), color = Color3.fromRGB(40, 44, 40), mat = Enum.Material.Metal })

	-- An army truck nobody came back for
	local truck = base * CFrame.new(-6, 0, 30) * CFrame.Angles(0, math.rad(70), math.rad(3))
	P(f, { name = "Chassis", size = Vector3.new(6.4, 1.2, 15), cf = truck * CFrame.new(0, 2, 0), color = Color3.fromRGB(46, 50, 40), mat = Enum.Material.Metal })
	P(f, { name = "Cab", size = Vector3.new(6.2, 4, 4.4), cf = truck * CFrame.new(0, 4.4, -4.8), color = OLIVE, mat = Enum.Material.Metal })
	P(f, { name = "Windshield", size = Vector3.new(5.2, 1.6, 0.2), cf = truck * CFrame.new(0, 5.4, -7.05), color = Color3.fromRGB(20, 24, 24), mat = Enum.Material.Glass })
	P(f, { name = "Canvas", size = Vector3.new(6.6, 4.6, 9.4), cf = truck * CFrame.new(0, 5, 2.6), color = Color3.fromRGB(66, 72, 48), mat = Enum.Material.Fabric })
	for _, w in { Vector3.new(-3.3, 1.4, -5), Vector3.new(3.3, 1.4, -5), Vector3.new(-3.3, 1.4, 3), Vector3.new(3.3, 1.4, 3), Vector3.new(-3.3, 1.4, 6), Vector3.new(3.3, 1.2, 6) } do
		P(f, { name = "Wheel", shape = Enum.PartType.Cylinder, size = Vector3.new(1.2, 2.8, 2.8), cf = truck * CFrame.new(w), color = Color3.fromRGB(26, 26, 26), mat = Enum.Material.Rubber })
	end

	-- Radio mast
	P(f, { name = "Mast", class = "TrussPart", size = Vector3.new(2, 30, 2), cf = base * CFrame.new(21, 15, 18), color = Color3.fromRGB(110, 70, 50), mat = Enum.Material.CorrodedMetal })

	crate(f, base * CFrame.new(-19, 0, -14), "Military")
	crate(f, base * CFrame.new(14, 0, -4), "Military")
	crate(f, base * CFrame.new(-10, 0, 20), "Military")

	return (pad * CFrame.new(0, 1, 0)).Position
end

------------------------------------------------------------------------------
-- The Ancient Ruins
------------------------------------------------------------------------------

local function buildRuins(parent: Instance)
	local f = folder(parent, "AncientRuins")
	local base = siteFrame("Ruins", Vector3.new(-1, 0, -1))
	local vertical = CFrame.Angles(0, 0, math.rad(90))
	local moss = Color3.fromRGB(70, 92, 56)

	P(f, { name = "Dais", shape = Enum.PartType.Cylinder, size = Vector3.new(1.2, 18, 18), cf = base * CFrame.new(0, 0.6, 0) * vertical, color = STONE, mat = Enum.Material.Slate })
	P(f, { name = "Dais", shape = Enum.PartType.Cylinder, size = Vector3.new(1.2, 11, 11), cf = base * CFrame.new(0, 1.8, 0) * vertical, color = STONE, mat = Enum.Material.Slate })
	local altar = P(f, { name = "Altar", size = Vector3.new(5, 2.4, 3), cf = base * CFrame.new(0, 3.6, 0), color = Color3.fromRGB(90, 90, 86), mat = Enum.Material.Slate })
	sign(altar, Enum.NormalId.Front, string.rep("I ", 99), Color3.fromRGB(40, 40, 38), Enum.Font.Antique)
	P(f, { name = "FireBowl", shape = Enum.PartType.Cylinder, size = Vector3.new(1, 3.4, 3.4), cf = base * CFrame.new(-1, 5.3, 0) * vertical, color = Color3.fromRGB(60, 58, 56), mat = Enum.Material.Slate })
	P(f, { name = "Ash", shape = Enum.PartType.Cylinder, size = Vector3.new(1.02, 2.6, 2.6), cf = base * CFrame.new(-1, 5.35, 0) * vertical, color = Color3.fromRGB(26, 24, 22), mat = Enum.Material.Slate })
	page(f, "Keepers", base * CFrame.new(1.5, 4.8, 0))
	for i = 0, 2 do
		P(f, { name = "Step", size = Vector3.new(4, 0.6, 2), cf = base * CFrame.new(0, 0.3 + i * 0.6, -9.5 + i * 1.6), color = STONE, mat = Enum.Material.Slate })
	end

	-- A ring of pillars, some broken, some joined by lintels.
	local N, R = 12, 15
	local heights: { number } = {}
	for i = 1, N do
		local broken = rng:NextNumber() < 0.4
		heights[i] = if broken then rng:NextNumber(3, 6) else rng:NextNumber(10, 12)
		local a = (i - 1) / N * math.pi * 2
		local cf = base * CFrame.new(math.cos(a) * R, 0, math.sin(a) * R)
		if i == 5 then
			-- One lies where it fell.
			P(f, { name = "FallenPillar", shape = Enum.PartType.Cylinder, size = Vector3.new(11, 2.6, 2.6), cf = cf * CFrame.Angles(0, a, 0) * CFrame.new(0, 1.3, 5.5) * CFrame.Angles(0, math.rad(90), 0), color = STONE, mat = Enum.Material.Slate })
			heights[i] = 0
			continue
		end
		P(f, { name = "Pillar", shape = Enum.PartType.Cylinder, size = Vector3.new(heights[i], 2.6, 2.6), cf = cf * CFrame.new(0, heights[i] / 2, 0) * vertical, color = STONE, mat = Enum.Material.Slate })
		if rng:NextNumber() < 0.5 then
			P(f, { name = "Moss", size = Vector3.new(2.8, 0.3, 2.8), cf = cf * CFrame.new(0, heights[i] + 0.1, 0), color = moss, mat = Enum.Material.Grass })
		end
	end
	for i = 1, N do
		local j = i % N + 1
		if heights[i] >= 10 and heights[j] >= 10 then
			local a1 = (i - 1) / N * math.pi * 2
			local a2 = (j - 1) / N * math.pi * 2
			local p1 = base * CFrame.new(math.cos(a1) * R, 0, math.sin(a1) * R)
			local p2 = base * CFrame.new(math.cos(a2) * R, 0, math.sin(a2) * R)
			local top = math.min(heights[i], heights[j])
			local mid = (p1.Position + p2.Position) / 2 + Vector3.new(0, top + 0.6, 0)
			P(f, { name = "Lintel", size = Vector3.new(1.4, 1.2, (p2.Position - p1.Position).Magnitude + 2.4), cf = CFrame.lookAt(mid, mid + (p2.Position - p1.Position)), color = STONE, mat = Enum.Material.Slate })
		end
	end

	-- Four standing stones with glowing carvings
	for i = 0, 3 do
		local a = i * math.pi / 2 + math.pi / 4
		local cf = base * CFrame.new(math.cos(a) * 23, 0, math.sin(a) * 23)
		local stone = CFrame.lookAt(cf.Position + Vector3.new(0, 5, 0), base.Position + Vector3.new(0, 5, 0))
		P(f, { name = "Monolith", size = Vector3.new(3.2, 10, 1.4), cf = stone * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-4, 4))), color = Color3.fromRGB(80, 82, 78), mat = Enum.Material.Slate })
		local rune = P(f, { name = "Rune", size = Vector3.new(0.35, 6, 0.1), cf = stone * CFrame.new(0, 0.5, -0.72), color = Color3.fromRGB(90, 255, 220), mat = Enum.Material.Neon, transparency = 0.3, collide = false })
		P(f, { name = "Rune", size = Vector3.new(1.8, 0.35, 0.1), cf = stone * CFrame.new(0, 1.6, -0.72), color = Color3.fromRGB(90, 255, 220), mat = Enum.Material.Neon, transparency = 0.3, collide = false })
		if i % 2 == 0 then
			light(rune, Color3.fromRGB(90, 255, 220), 12, 0.7)
		end
	end

	crate(f, base * CFrame.new(-8, 0, 19), "Ruins")
	crate(f, base * CFrame.new(19, 0, -6), "Ruins")
end

------------------------------------------------------------------------------
-- The Underground Tunnels
------------------------------------------------------------------------------

local function buildTunnels(parent: Instance)
	local f = folder(parent, "UndergroundTunnels")
	local T = siteFrame("Tunnels", Vector3.new(1, 0, 0))

	-- The bunker over the ramp; its door is at the back (+Z).
	P(f, { name = "Wall", size = Vector3.new(1, 8, 16), cf = T * CFrame.new(-5.5, 4, -3), color = CONCRETE, mat = Enum.Material.Concrete })
	P(f, { name = "Wall", size = Vector3.new(1, 8, 16), cf = T * CFrame.new(5.5, 4, -3), color = CONCRETE, mat = Enum.Material.Concrete })
	P(f, { name = "Wall", size = Vector3.new(3.5, 8, 1), cf = T * CFrame.new(-3.75, 4, 5), color = CONCRETE, mat = Enum.Material.Concrete })
	P(f, { name = "Wall", size = Vector3.new(3.5, 8, 1), cf = T * CFrame.new(3.75, 4, 5), color = CONCRETE, mat = Enum.Material.Concrete })
	P(f, { name = "Lintel", size = Vector3.new(4, 2, 1), cf = T * CFrame.new(0, 7, 5), color = CONCRETE, mat = Enum.Material.Concrete })
	P(f, { name = "Roof", size = Vector3.new(12, 1, 17), cf = T * CFrame.new(0, 8.5, -3), color = DARK_CONCRETE, mat = Enum.Material.Concrete })
	P(f, { name = "Landing", size = Vector3.new(10, 0.6, 5), cf = T * CFrame.new(0, -0.3, 2.5), color = DARK_CONCRETE, mat = Enum.Material.Concrete })
	local stencil = P(f, { name = "Stencil", size = Vector3.new(6, 1.6, 0.1), cf = T * CFrame.new(0, 7, 5.55) * CFrame.Angles(0, math.pi, 0), color = CONCRETE, mat = Enum.Material.Concrete })
	sign(stencil, Enum.NormalId.Front, "ACCESS 4 - STATION", Color3.fromRGB(160, 40, 30), Enum.Font.Arcade)

	-- The ramp down (a solid slab, so the slope is always walkable).
	local mid = Vector3.new(0, -9, -13.5)
	local d = Vector3.new(0, -18, -27).Unit
	local up = Vector3.new(0, 27, -18).Unit
	P(f, { name = "Ramp", size = Vector3.new(9, 0.6, 33), cf = T * CFrame.lookAt(mid - up * 0.3, mid - up * 0.3 + d), color = DARK_CONCRETE, mat = Enum.Material.Concrete })

	-- The corridor: floor, rails, timber frames, a few lamps that still work.
	P(f, { name = "Floor", size = Vector3.new(9.5, 0.6, 66), cf = T * CFrame.new(0, -18.3, -58.5), color = Color3.fromRGB(70, 62, 54), mat = Enum.Material.Ground })
	for _, x in { -1.5, 1.5 } do
		P(f, { name = "Rail", size = Vector3.new(0.3, 0.3, 74), cf = T * CFrame.new(x, -17.85, -63), color = Color3.fromRGB(90, 80, 74), mat = Enum.Material.CorrodedMetal })
	end
	for i = 0, 8 do
		local z = -28 - i * 8
		P(f, { name = "Beam", size = Vector3.new(0.8, 9, 0.8), cf = T * CFrame.new(-4.4, -13.5, z), color = OLD_WOOD, mat = Enum.Material.Wood })
		P(f, { name = "Beam", size = Vector3.new(0.8, 9, 0.8), cf = T * CFrame.new(4.4, -13.5, z), color = OLD_WOOD, mat = Enum.Material.Wood })
		P(f, { name = "Beam", size = Vector3.new(9.6, 0.8, 0.8), cf = T * CFrame.new(0, -9.4, z), color = OLD_WOOD, mat = Enum.Material.Wood })
		if i % 2 == 0 then
			local bulb = P(f, { name = "Lamp", shape = Enum.PartType.Ball, size = Vector3.new(0.7, 0.7, 0.7), cf = T * CFrame.new(0, -10.3, z), color = Color3.fromRGB(255, 200, 130), mat = if i == 4 then Enum.Material.Glass else Enum.Material.Neon, collide = false })
			if i ~= 4 then
				light(bulb, Color3.fromRGB(255, 190, 120), 16, 1.1, true)
			end
		end
	end
	-- A mine cart, and the room at the end.
	local cart = T * CFrame.new(0, -18, -86)
	P(f, { name = "Cart", size = Vector3.new(3.2, 2.2, 4.4), cf = cart * CFrame.new(0, 1.7, 0), color = Color3.fromRGB(70, 60, 54), mat = Enum.Material.CorrodedMetal })
	for _, z in { -1.4, 1.4 } do
		for _, x in { -1.5, 1.5 } do
			P(f, { name = "Wheel", shape = Enum.PartType.Cylinder, size = Vector3.new(0.4, 1.1, 1.1), cf = cart * CFrame.new(x, 0.55, z), color = Color3.fromRGB(40, 40, 40), mat = Enum.Material.Metal })
		end
	end
	local room = T * CFrame.new(0, -18, -100)
	P(f, { name = "Floor", size = Vector3.new(20, 0.6, 18), cf = room * CFrame.new(0, -0.3, 0), color = Color3.fromRGB(70, 62, 54), mat = Enum.Material.Ground })
	local lantern = P(f, { name = "Lantern", size = Vector3.new(0.6, 0.9, 0.6), cf = room * CFrame.new(-6.7, 2.85, 4.7), color = Color3.fromRGB(255, 170, 90), mat = Enum.Material.Neon, collide = false })
	light(lantern, Color3.fromRGB(255, 160, 90), 18, 1, true)
	P(f, { name = "Box", size = Vector3.new(2.4, 2.4, 2.4), cf = room * CFrame.new(-6, 1.2, 4), color = OLD_WOOD, mat = Enum.Material.WoodPlanks })
	page(f, "Below", room * CFrame.new(-6, 2.4, 4))
	crate(f, room * CFrame.new(5, 0, -4), "Tunnel")
	crate(f, room * CFrame.new(6, 0, 4), "Tunnel")
	for _ = 1, 6 do
		P(f, {
			name = "Rubble",
			shape = Enum.PartType.Ball,
			size = Vector3.new(rng:NextNumber(1, 2.4), rng:NextNumber(0.8, 1.6), rng:NextNumber(1, 2.4)),
			cf = room * CFrame.new(rng:NextNumber(-8, 8), 0.4, rng:NextNumber(-7, 7)),
			color = Color3.fromRGB(86, 76, 66),
			mat = Enum.Material.Slate,
		})
	end
end

------------------------------------------------------------------------------
-- The Hidden Caves
------------------------------------------------------------------------------

local function buildCaves(parent: Instance)
	local f = folder(parent, "HiddenCaves")
	local C = siteFrame("Caves", Vector3.new(0, 0, -1))

	-- A timber frame at the mouth, with a lantern.
	P(f, { name = "Post", size = Vector3.new(0.9, 9, 0.9), cf = C * CFrame.new(-4.6, 4.5, 6), color = OLD_WOOD, mat = Enum.Material.Wood })
	P(f, { name = "Post", size = Vector3.new(0.9, 9, 0.9), cf = C * CFrame.new(4.6, 4.5, 6), color = OLD_WOOD, mat = Enum.Material.Wood })
	P(f, { name = "Beam", size = Vector3.new(10.4, 0.9, 0.9), cf = C * CFrame.new(0, 9.2, 6), color = OLD_WOOD, mat = Enum.Material.Wood })
	local lantern = P(f, { name = "Lantern", size = Vector3.new(0.6, 0.9, 0.6), cf = C * CFrame.new(0, 8, 6), color = Color3.fromRGB(255, 170, 90), mat = Enum.Material.Neon, collide = false })
	light(lantern, Color3.fromRGB(255, 160, 90), 14, 0.9, true)

	-- Inside: the tally wall, M.'s last camp, glowing growths.
	local room = C * CFrame.new(0, 0, 36)
	local slab = P(f, { name = "TallyWall", size = Vector3.new(14, 6, 0.8), cf = room * CFrame.new(0, 6, 12), color = Color3.fromRGB(70, 70, 68), mat = Enum.Material.Slate })
	sign(slab, Enum.NormalId.Front, string.rep("IIII/ ", 19) .. "III", Color3.fromRGB(196, 190, 176), Enum.Font.Antique)
	P(f, { name = "Bedroll", size = Vector3.new(2.6, 0.4, 6), cf = room * CFrame.new(-6, 0.2, 0) * CFrame.Angles(0, 0.3, 0), color = Color3.fromRGB(110, 50, 40), mat = Enum.Material.Fabric })
	page(f, "Tally", room * CFrame.new(-6, 0.4, -1))
	for i = 0, 6 do
		local a = i / 7 * math.pi * 2
		P(f, { name = "Stone", shape = Enum.PartType.Ball, size = Vector3.new(1, 0.7, 1), cf = room * CFrame.new(1 + math.cos(a) * 1.6, 0.25, -2 + math.sin(a) * 1.6), color = STONE, mat = Enum.Material.Slate })
	end
	P(f, { name = "Charcoal", size = Vector3.new(1.6, 0.2, 1.6), cf = room * CFrame.new(1, 0.1, -2), color = Color3.fromRGB(24, 22, 20), mat = Enum.Material.Slate })
	for i = 1, 7 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(6.5, 8.5)
		local spot = room * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r)
		for j = 1, 3 do
			local s = rng:NextNumber(0.6, 1.5)
			local stemPos = spot * CFrame.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1))
			P(f, { name = "Stem", size = Vector3.new(0.25, s, 0.25), cf = stemPos * CFrame.new(0, s / 2, 0), color = Color3.fromRGB(190, 200, 190), collide = false })
			local cap = P(f, {
				name = "Cap",
				shape = Enum.PartType.Ball,
				size = Vector3.new(s * 1.2, s * 0.5, s * 1.2),
				cf = stemPos * CFrame.new(0, s, 0),
				color = if i % 3 == 0 then Color3.fromRGB(160, 110, 255) else Color3.fromRGB(80, 230, 210),
				mat = Enum.Material.Neon,
				collide = false,
			})
			if j == 1 and i % 3 == 1 then
				light(cap, cap.Color, 12, 0.7)
			end
		end
	end
	crate(f, room * CFrame.new(6, 0, 3), "Cave")
	crate(f, C * CFrame.new(3, 0, 18), "Cave")
end

------------------------------------------------------------------------------
-- Monster Territory
------------------------------------------------------------------------------

local function bone(parent: Instance, a: Vector3, b: Vector3, thick: number)
	rod(parent, a, b, thick, BONE, Enum.Material.SmoothPlastic, false)
end

local function ribcage(parent: Instance, cf: CFrame, scale: number)
	local spine0 = (cf * CFrame.new(0, 0.5 * scale, -2.5 * scale)).Position
	local spine1 = (cf * CFrame.new(0, 0.5 * scale, 2.5 * scale)).Position
	bone(parent, spine0, spine1, 0.45 * scale)
	for i = -2, 2 do
		for _, s in { -1, 1 } do
			local root = (cf * CFrame.new(0, 0.5 * scale, i * 0.9 * scale)).Position
			local mid = (cf * CFrame.new(s * 1.2 * scale, 1.6 * scale, i * 0.9 * scale)).Position
			local tip = (cf * CFrame.new(s * 1.6 * scale, 0.2 * scale, i * 0.9 * scale)).Position
			bone(parent, root, mid, 0.22 * scale)
			bone(parent, mid, tip, 0.2 * scale)
		end
	end
end

local function skull(parent: Instance, cf: CFrame, scale: number)
	P(parent, { name = "Skull", shape = Enum.PartType.Ball, size = Vector3.new(1.3, 1.1, 1.5) * scale, cf = cf * CFrame.new(0, 0.5 * scale, 0), color = BONE, collide = false })
	P(parent, { name = "Snout", size = Vector3.new(0.7, 0.5, 1.3) * scale, cf = cf * CFrame.new(0, 0.35 * scale, -0.9 * scale), color = BONE, collide = false })
	for _, x in { -0.3, 0.3 } do
		P(parent, { name = "Socket", shape = Enum.PartType.Ball, size = Vector3.new(0.35, 0.35, 0.2) * scale, cf = cf * CFrame.new(x * scale, 0.65 * scale, -0.62 * scale), color = Color3.fromRGB(14, 12, 12), collide = false })
	end
	for _, x in { -1, 1 } do
		local horn0 = (cf * CFrame.new(x * 0.5 * scale, 0.9 * scale, 0.2 * scale)).Position
		local horn1 = (cf * CFrame.new(x * 1.6 * scale, 2.2 * scale, 0.8 * scale)).Position
		bone(parent, horn0, horn1, 0.2 * scale)
	end
end

local function buildTerritory(parent: Instance)
	local f = folder(parent, "MonsterTerritory")
	local base = siteFrame("Territory")

	-- The nest
	for layer = 0, 2 do
		local n = 16 - layer * 2
		local r = 9 - layer * 1.2
		for i = 0, n - 1 do
			local a = (i + layer * 0.5) / n * math.pi * 2
			local p = base * CFrame.new(math.cos(a) * r, 0.7 + layer * 0.9, math.sin(a) * r)
			local tangent = Vector3.new(-math.sin(a), rng:NextNumber(-0.15, 0.15), math.cos(a))
			local len = rng:NextNumber(5, 8)
			rod(f, p.Position - (base.Rotation * tangent) * len / 2, p.Position + (base.Rotation * tangent) * len / 2, rng:NextNumber(0.9, 1.4), Color3.fromRGB(58, 48, 40), Enum.Material.Wood, true)
		end
	end
	ribcage(f, base * CFrame.new(-1.5, 0, 1) * CFrame.Angles(0, 0.7, 0), 1.3)
	skull(f, base * CFrame.new(3, 0, -2) * CFrame.Angles(0, 2.2, 0.3), 1.2)
	page(f, "Notes", base * CFrame.new(1.5, 0.05, 2.5))

	-- Bones everywhere
	for _ = 1, 16 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(11, 30)
		local p = base * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r)
		local len = rng:NextNumber(1.5, 3.5)
		local dir = Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit
		bone(f, p.Position + Vector3.new(0, 0.2, 0), p.Position + dir * len + Vector3.new(0, 0.2, 0), rng:NextNumber(0.2, 0.35))
	end
	for _ = 1, 3 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(14, 26)
		ribcage(f, base * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), rng:NextNumber(0.8, 1.2))
		skull(f, base * CFrame.new(math.cos(a + 0.4) * r, 0, math.sin(a + 0.4) * r) * CFrame.Angles(0, rng:NextNumber(0, 6), rng:NextNumber(-0.4, 0.4)), rng:NextNumber(0.8, 1.1))
	end

	-- Dead trees with claw marks higher than your head
	for i = 1, 9 do
		local a = (i / 9) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local r = rng:NextNumber(18, 32)
		local root = base * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r)
		local h = rng:NextNumber(18, 28)
		P(f, {
			name = "DeadTrunk",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(h, 2.2, 2.2),
			cf = root * CFrame.new(0, h / 2 - 1, 0) * CFrame.Angles(rng:NextNumber(-0.06, 0.06), 0, math.rad(90)),
			color = Color3.fromRGB(64, 58, 54),
			mat = Enum.Material.Wood,
		})
		if i % 2 == 0 then
			local face = CFrame.lookAt(root.Position, base.Position) * CFrame.new(0, 0, -1.12)
			for k = -1, 1 do
				P(f, {
					name = "ClawMark",
					size = Vector3.new(0.18, 3.2, 0.12),
					cf = face * CFrame.new(k * 0.45, 9 + k * 0.2, 0) * CFrame.Angles(0, 0, math.rad(18)),
					color = Color3.fromRGB(200, 186, 160),
					collide = false,
				})
			end
		end
		for b = 1, 2 do
			local y = h * (0.5 + b * 0.18)
			local p0 = (root * CFrame.new(0, y, 0)).Position
			local ang = rng:NextNumber(0, math.pi * 2)
			local p1 = p0 + Vector3.new(math.cos(ang) * 5, rng:NextNumber(1, 4), math.sin(ang) * 5)
			rod(f, p0, p1, 0.6, Color3.fromRGB(64, 58, 54), Enum.Material.Wood, false)
		end
	end

	-- A torn tent and a lost backpack
	local camp = base * CFrame.new(-16, 0, 12) * CFrame.Angles(0, 0.8, math.rad(8))
	P(f, { name = "Canvas", size = Vector3.new(0.25, 4.4, 6), cf = camp * CFrame.new(-1.4, 1.6, 0) * CFrame.Angles(0, 0, math.rad(38)), color = Color3.fromRGB(150, 70, 40), mat = Enum.Material.Fabric })
	P(f, { name = "Canvas", size = Vector3.new(0.25, 3, 4), cf = camp * CFrame.new(1.6, 0.6, 0.5) * CFrame.Angles(0.3, 0, math.rad(-70)), color = Color3.fromRGB(150, 70, 40), mat = Enum.Material.Fabric })
	P(f, { name = "Backpack", size = Vector3.new(1.6, 2, 1), cf = camp * CFrame.new(0, 1, 4) * CFrame.Angles(math.rad(70), 0, 0.4), color = Color3.fromRGB(50, 70, 90), mat = Enum.Material.Fabric })

	-- A low red haze hangs over it all.
	local haze = P(f, { name = "Haze", size = Vector3.new(1, 1, 1), cf = base * CFrame.new(0, 3, 0), transparency = 1, collide = false, shadow = false })
	local mist = Instance.new("ParticleEmitter")
	mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
	mist.Color = ColorSequence.new(Color3.fromRGB(90, 20, 20))
	mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.4, 0.86), NumberSequenceKeypoint.new(1, 1) })
	mist.Size = NumberSequence.new(14, 22)
	mist.Rate = 2
	mist.Lifetime = NumberRange.new(9, 13)
	mist.Speed = NumberRange.new(1, 2.5)
	mist.SpreadAngle = Vector2.new(180, 10)
	mist.Parent = haze

	crate(f, base * CFrame.new(-12, 0, -10), "Territory")
	crate(f, base * CFrame.new(14, 0, 9), "Territory")
end

------------------------------------------------------------------------------
-- The Heart of the Forest
------------------------------------------------------------------------------

local function buildHeart(parent: Instance): Vector3
	local f = folder(parent, "HeartOfTheForest")
	local base = siteFrame("Heart", Vector3.new(0, 0, -1)) -- its face turned to the camp
	local bark = Color3.fromRGB(46, 36, 30)
	local trunkBase = base * CFrame.new(0, 0, 8)
	local vertical = CFrame.Angles(0, 0, math.rad(90))

	-- The great tree
	P(f, { name = "Trunk", shape = Enum.PartType.Cylinder, size = Vector3.new(104, 26, 26), cf = trunkBase * CFrame.new(0, 50, 0) * vertical, color = bark, mat = Enum.Material.Wood })
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		P(f, {
			name = "Ridge",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(96, 7, 7),
			cf = trunkBase * CFrame.new(math.cos(a) * 11.5, 46, math.sin(a) * 11.5) * vertical,
			color = Color3.fromRGB(40, 32, 27),
			mat = Enum.Material.Wood,
		})
	end
	for i = 0, 11 do
		local a = (i + 0.5) / 12 * math.pi * 2
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local start = trunkBase.Position + base.Rotation * (dir * 10) + Vector3.new(0, 9, 0)
		local reach = rng:NextNumber(26, 36)
		local finish = trunkBase.Position + base.Rotation * (dir * reach) + Vector3.new(0, -1.5, 0)
		rod(f, start, finish, rng:NextNumber(4, 6.5), bark, Enum.Material.Wood, true)
	end
	-- The canopy: so dense the clearing stays dark at noon.
	for i = 1, 5 do
		local a = i / 5 * math.pi * 2
		local r = if i == 1 then 0 else rng:NextNumber(18, 34)
		P(f, {
			name = "Canopy",
			shape = Enum.PartType.Ball,
			size = Vector3.one * rng:NextNumber(55, 75),
			cf = trunkBase * CFrame.new(math.cos(a) * r, rng:NextNumber(98, 112), math.sin(a) * r),
			color = Color3.fromRGB(16, 26, 18),
			mat = Enum.Material.LeafyGrass,
			collide = false,
		})
	end

	-- The heart itself, between the roots at the foot of the tree
	local heartCf = base * CFrame.new(0, 5.5, -6.2)
	local heart = P(f, { name = "TheHeart", shape = Enum.PartType.Ball, size = Vector3.new(4.6, 5.4, 4.2), cf = heartCf, color = Color3.fromRGB(170, 18, 30), mat = Enum.Material.Neon, collide = false })
	local glow = light(heart, Color3.fromRGB(255, 40, 50), 38, 2.2)
	glow.Shadows = true
	CollectionService:AddTag(heart, "HeartPulse")
	for _ = 1, 6 do
		local a = rng:NextNumber(0, math.pi * 2)
		local tip = heartCf.Position + Vector3.new(math.cos(a) * rng:NextNumber(4, 7), rng:NextNumber(-4, 5), math.abs(math.sin(a)) * 4 + 2)
		rod(f, heartCf.Position, tip, 0.4, Color3.fromRGB(120, 14, 24), Enum.Material.Neon, false)
	end
	page(f, "Choir", base * CFrame.new(2.2, 0.05, -11))

	-- The taken, wrapped in the roots
	for i = 1, 7 do
		local a = (i / 7) * math.pi * 2 + 0.3
		local r = rng:NextNumber(15, 24)
		local cf = base * CFrame.new(math.cos(a) * r, 1.2, 8 + math.sin(a) * r) * CFrame.Angles(math.rad(rng:NextNumber(60, 90)), rng:NextNumber(0, 6), 0)
		P(f, { name = "Cocoon", shape = Enum.PartType.Ball, size = Vector3.new(2.3, 6, 2.1), cf = cf, color = Color3.fromRGB(104, 92, 78), mat = Enum.Material.Fabric })
	end

	-- Will-o'-wisps: the voices, waiting
	for i = 1, 14 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(16, 42)
		local wisp = P(f, {
			name = "Wisp",
			shape = Enum.PartType.Ball,
			size = Vector3.new(0.55, 0.55, 0.55),
			cf = base * CFrame.new(math.cos(a) * r, rng:NextNumber(3, 14), math.sin(a) * r),
			color = Color3.fromRGB(170, 220, 255),
			mat = Enum.Material.Neon,
			collide = false,
			shadow = false,
		})
		if i % 4 == 0 then
			local l = light(wisp, Color3.fromRGB(150, 200, 255), 10, 0.6)
			l.Shadows = false
		end
		CollectionService:AddTag(wisp, "Wisp")
	end

	-- A ring of standing stones
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local cf = base * CFrame.new(math.cos(a) * 40, 0, 8 + math.sin(a) * 40)
		local h = rng:NextNumber(5, 9)
		P(f, { name = "Stone", size = Vector3.new(2.6, h, 1.4), cf = CFrame.lookAt(cf.Position + Vector3.new(0, h / 2 - 0.5, 0), trunkBase.Position + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-6, 6))), color = Color3.fromRGB(70, 74, 70), mat = Enum.Material.Slate })
	end
	return heartCf.Position
end

------------------------------------------------------------------------------
-- The lake dock, and pages at the older places
------------------------------------------------------------------------------

local function buildDock(parent: Instance)
	local f = folder(parent, "LakeDock")
	local toCamp = Vector3.new(-LAKE.X, 0, -LAKE.Z).Unit
	local shore = LAKE + toCamp * (LAKE_RADIUS + 6)
	local deckY = math.max(groundY(shore.X, shore.Z), WATER_LEVEL) + 0.9
	local start = Vector3.new(shore.X, deckY, shore.Z)
	local cf = CFrame.lookAt(start, start - toCamp) -- looks out over the water
	local L = 22
	P(f, { name = "Deck", size = Vector3.new(4.6, 0.4, L), cf = cf * CFrame.new(0, 0, -L / 2 + 2), color = Color3.fromRGB(92, 74, 56), mat = Enum.Material.WoodPlanks })
	for i = 0, 3 do
		for _, x in { -2.1, 2.1 } do
			P(f, { name = "Piling", shape = Enum.PartType.Cylinder, size = Vector3.new(7, 0.7, 0.7), cf = cf * CFrame.new(x, -3, 2 - i * 7) * CFrame.Angles(0, 0, math.rad(90)), color = Color3.fromRGB(60, 50, 40), mat = Enum.Material.Wood })
		end
	end
	local post = cf * CFrame.new(1.8, 0, -L + 3)
	P(f, { name = "Post", size = Vector3.new(0.4, 3, 0.4), cf = post * CFrame.new(0, 1.7, 0), color = Color3.fromRGB(60, 50, 40), mat = Enum.Material.Wood })
	local lamp = P(f, { name = "Lantern", size = Vector3.new(0.6, 0.8, 0.6), cf = post * CFrame.new(0, 3.5, 0), color = Color3.fromRGB(255, 180, 100), mat = Enum.Material.Neon, collide = false })
	light(lamp, Color3.fromRGB(255, 170, 100), 14, 0.8, true)
	page(f, "Lake", cf * CFrame.new(-0.6, 0.2, -L + 2.5))
end

local function olderPages(parent: Instance)
	local f = folder(parent, "Pages")
	-- Beside the crashed car
	local crash = Vector3.new(-80, 0, 22.5)
	page(f, "Road", CFrame.new(crash.X, groundY(crash.X, crash.Z), crash.Z))
	-- On a cabin floor in the village (MapBuilder's first cabin)
	local cabin = Vector3.new(-314, 0, -310)
	local floorTop = groundY(cabin.X, cabin.Z) -- the cabin floor's top, found by its own height below
	local spot = Vector3.new(-310, floorTop + 0.62, -308)
	page(f, "Village", CFrame.new(spot))
end

------------------------------------------------------------------------------

-- Where the ending and the Heart point to if the real build failed: the
-- middle of each place, on the ground.
function Landmarks.fallbackInfo(): Info
	local base = Locations.byId.MilitaryBase.pos
	local heart = Locations.byId.Heart.pos
	return {
		helipad = Vector3.new(base.X, groundY(base.X, base.Z) + 1, base.Z),
		heart = Vector3.new(heart.X, groundY(heart.X, heart.Z) + 6, heart.Z),
	}
end

-- Each place is built on its own: if one throws, the error goes to Output
-- and the others are still built.
local function safely(name: string, fn: (Instance) -> any, parent: Instance): any
	local ok, result = pcall(fn, parent)
	if not ok then
		warn(string.format("[Landmarks] %s failed: %s", name, tostring(result)))
		return nil
	end
	return result
end

function Landmarks.build(parent: Instance): Info
	local f = folder(parent, "Landmarks")
	local fallback = Landmarks.fallbackInfo()
	safely("Research Facility", buildFacility, f)
	task.wait()
	local helipad = safely("Military Base", buildMilitaryBase, f)
	task.wait()
	safely("Ancient Ruins", buildRuins, f)
	safely("Underground Tunnels", buildTunnels, f)
	task.wait()
	safely("Hidden Caves", buildCaves, f)
	safely("Monster Territory", buildTerritory, f)
	task.wait()
	local heart = safely("Heart of the Forest", buildHeart, f)
	safely("Lake dock", buildDock, f)
	safely("older pages", olderPages, f)
	return {
		helipad = if typeof(helipad) == "Vector3" then helipad else fallback.helipad,
		heart = if typeof(heart) == "Vector3" then heart else fallback.heart,
	}
end

return Landmarks
