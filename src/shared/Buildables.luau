--!strict
-- Camp structures. Each definition knows its cost, footprint and how to
-- build its model. The same builder makes the server's real structure and the
-- client's translucent placement ghost (ghost = true skips tags, prompts and
-- lights), so what you preview is exactly what you get.
--
-- Models are built around the origin with the ground at y = 0; the server
-- then pivots them into place. Each has an invisible "Footprint" PrimaryPart.

local CollectionService = game:GetService("CollectionService")

export type Buildable = {
	id: string,
	name: string,
	description: string,
	cost: { [string]: number },
	footprint: Vector3,
	maxPerCamp: number,
	build: (model: Model, ghost: boolean) -> (),
}

local WOOD = Color3.fromRGB(122, 90, 60)
local DARK_WOOD = Color3.fromRGB(86, 64, 44)

local function p(
	model: Model,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): BasePart
	local part = Instance.new("Part")
	if shape then
		part.Shape = shape
	end
	part.Anchored = true
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

local function prompt(parent: Instance, name: string, action: string, object: string, hold: number)
	local pr = Instance.new("ProximityPrompt")
	pr.Name = name
	pr.ActionText = action
	pr.ObjectText = object
	pr.HoldDuration = hold
	pr.MaxActivationDistance = 10
	pr.RequiresLineOfSight = false
	pr.Parent = parent
end

local list: { Buildable } = {
	{
		id = "Campfire",
		name = "Campfire",
		description = "Warmth and light. Craft batteries near it.",
		cost = { Wood = 6, Stone = 4 },
		footprint = Vector3.new(7, 3, 7),
		maxPerCamp = 6,
		build = function(m, ghost)
			for i = 0, 7 do
				local a = i / 8 * math.pi * 2
				p(m, Vector3.new(1.4, 1, 1.4), CFrame.new(math.cos(a) * 2.6, 0.4, math.sin(a) * 2.6), Color3.fromRGB(92, 90, 88), Enum.Material.Slate, Enum.PartType.Ball)
			end
			for i = 0, 2 do
				p(m, Vector3.new(3.6, 0.7, 0.7), CFrame.new(0, 0.6, 0) * CFrame.Angles(0, i * math.pi / 3, math.rad(15)), DARK_WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
			end
			local embers = p(m, Vector3.new(1.8, 0.3, 1.8), CFrame.new(0, 0.3, 0), Color3.fromRGB(255, 110, 30), Enum.Material.Neon)
			embers.Name = "Embers"
			embers.CanCollide = false
			if not ghost then
				local fire = Instance.new("Fire")
				fire.Size = 4
				fire.Heat = 8
				fire.Parent = embers
				local light = Instance.new("PointLight")
				light.Color = Color3.fromRGB(255, 150, 70)
				light.Range = 24
				light.Brightness = 2
				light.Shadows = true
				light.Parent = embers
				CollectionService:AddTag(light, "Flicker")
				embers:SetAttribute("Radius", 18)
				CollectionService:AddTag(embers, "HeatSource")
			end
		end,
	},
	{
		id = "WoodWall",
		name = "Wooden Wall",
		description = "A solid wall of logs. Blocks paths into camp.",
		cost = { Wood = 8 },
		footprint = Vector3.new(12, 9, 1.6),
		maxPerCamp = 60,
		build = function(m)
			for i = 0, 5 do
				local x = -5 + i * 2
				p(m, Vector3.new(9, 1.9, 1.9), CFrame.new(x, 4.5, 0) * CFrame.Angles(0, 0, math.rad(90)), if i % 2 == 0 then WOOD else DARK_WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
			end
			p(m, Vector3.new(12, 0.8, 0.8), CFrame.new(0, 6.5, 1), DARK_WOOD, Enum.Material.Wood)
			p(m, Vector3.new(12, 0.8, 0.8), CFrame.new(0, 2.5, 1), DARK_WOOD, Enum.Material.Wood)
		end,
	},
	{
		id = "SpikeFence",
		name = "Spike Fence",
		description = "Sharpened stakes. Slows and hurts creatures that push through it.",
		cost = { Wood = 5, Stone = 1 },
		footprint = Vector3.new(10, 4, 3),
		maxPerCamp = 60,
		build = function(m)
			p(m, Vector3.new(10, 0.7, 0.7), CFrame.new(0, 1.2, 0), DARK_WOOD, Enum.Material.Wood)
			for i = 0, 4 do
				local x = -4 + i * 2
				p(m, Vector3.new(0.6, 4.2, 0.6), CFrame.new(x, 1.8, 0) * CFrame.Angles(math.rad(-30), 0, 0), WOOD, Enum.Material.Wood)
			end
		end,
	},
	{
		id = "Lantern",
		name = "Lantern Post",
		description = "Electric light. Goes dark in a power outage.",
		cost = { Wood = 2, Scrap = 2 },
		footprint = Vector3.new(2, 8, 2),
		maxPerCamp = 20,
		build = function(m, ghost)
			p(m, Vector3.new(0.6, 8, 0.6), CFrame.new(0, 4, 0), Color3.fromRGB(44, 44, 48), Enum.Material.Metal)
			local bulb = p(m, Vector3.new(1.2, 1.4, 1.2), CFrame.new(0, 8.4, 0), Color3.fromRGB(255, 214, 150), Enum.Material.Neon)
			bulb.Name = "LampBulb"
			if not ghost then
				local light = Instance.new("PointLight")
				light.Color = Color3.fromRGB(255, 200, 140)
				light.Range = 22
				light.Brightness = 1.4
				light.Shadows = true
				light.Parent = bulb
				CollectionService:AddTag(light, "ArtificialLight")
			end
		end,
	},
	{
		id = "StorageBox",
		name = "Storage Box",
		description = "Adds 20 slots to the shared camp storage.",
		cost = { Wood = 10 },
		footprint = Vector3.new(5, 3, 3),
		maxPerCamp = 8,
		build = function(m, ghost)
			local box = p(m, Vector3.new(5, 2.4, 3), CFrame.new(0, 1.2, 0), WOOD, Enum.Material.WoodPlanks)
			p(m, Vector3.new(5.2, 0.5, 3.2), CFrame.new(0, 2.6, 0), DARK_WOOD, Enum.Material.WoodPlanks)
			if not ghost then
				prompt(box, "OpenStorage", "Open", "Camp Storage", 0)
			end
		end,
	},
	{
		id = "Bedroll",
		name = "Bedroll",
		description = "Sleep here to respawn here.",
		cost = { Fiber = 6, Wood = 2 },
		footprint = Vector3.new(4, 1, 7),
		maxPerCamp = 12,
		build = function(m, ghost)
			local mat = p(m, Vector3.new(3.4, 0.5, 6.4), CFrame.new(0, 0.25, 0), Color3.fromRGB(70, 90, 110), Enum.Material.Fabric)
			p(m, Vector3.new(3, 0.7, 1.2), CFrame.new(0, 0.6, -2.4), Color3.fromRGB(200, 196, 186), Enum.Material.Fabric)
			if not ghost then
				prompt(mat, "SetRespawn", "Sleep here", "Bedroll", 1)
			end
		end,
	},
	{
		id = "BearTrap",
		name = "Bear Trap",
		description = "Snaps shut on a creature, holding it for a few seconds. Re-arm it after.",
		cost = { Scrap = 4, Wood = 1 },
		footprint = Vector3.new(3, 1, 3),
		maxPerCamp = 20,
		build = function(m)
			p(m, Vector3.new(0.4, 2.6, 2.6), CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(80, 70, 64), Enum.Material.CorrodedMetal, Enum.PartType.Cylinder)
			for i = 0, 7 do
				local a = i / 8 * math.pi * 2
				p(m, Vector3.new(0.2, 0.6, 0.2), CFrame.new(math.cos(a) * 1.1, 0.6, math.sin(a) * 1.1), Color3.fromRGB(150, 140, 130), Enum.Material.Metal)
			end
		end,
	},
	{
		id = "Watchtower",
		name = "Watchtower",
		description = "See over the tree line. Climb the ladder.",
		cost = { Wood = 24, Stone = 6, Fiber = 4 },
		footprint = Vector3.new(10, 22, 10),
		maxPerCamp = 4,
		build = function(m)
			for _, c in { Vector3.new(-4, 0, -4), Vector3.new(4, 0, -4), Vector3.new(-4, 0, 4), Vector3.new(4, 0, 4) } do
				p(m, Vector3.new(16, 1.4, 1.4), CFrame.new(c + Vector3.new(0, 8, 0)) * CFrame.Angles(0, 0, math.rad(90)), DARK_WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
			end
			p(m, Vector3.new(10, 0.8, 10), CFrame.new(0, 16, 0), WOOD, Enum.Material.WoodPlanks)
			for _, side in { CFrame.new(0, 17.6, -4.8), CFrame.new(0, 17.6, 4.8) } do
				p(m, Vector3.new(10, 2.4, 0.4), side, WOOD, Enum.Material.WoodPlanks)
			end
			p(m, Vector3.new(0.4, 2.4, 10), CFrame.new(-4.8, 17.6, 0), WOOD, Enum.Material.WoodPlanks)
			-- Ladder side: half rail with a gap for the ladder.
			p(m, Vector3.new(0.4, 2.4, 6), CFrame.new(4.8, 17.6, -2), WOOD, Enum.Material.WoodPlanks)
			p(m, Vector3.new(10.6, 0.6, 10.6), CFrame.new(0, 21, 0), DARK_WOOD, Enum.Material.WoodPlanks)
			for _, c in { Vector3.new(-4.6, 0, -4.6), Vector3.new(4.6, 0, -4.6), Vector3.new(-4.6, 0, 4.6), Vector3.new(4.6, 0, 4.6) } do
				p(m, Vector3.new(0.5, 4, 0.5), CFrame.new(c + Vector3.new(0, 18.5, 0)), DARK_WOOD, Enum.Material.Wood)
			end
			local ladder = Instance.new("TrussPart")
			ladder.Anchored = true
			ladder.Size = Vector3.new(2, 18, 2)
			ladder.CFrame = CFrame.new(6, 9, 3)
			ladder.Color = DARK_WOOD
			ladder.Material = Enum.Material.Wood
			ladder.Parent = m
		end,
	},
}

local byId: { [string]: Buildable } = {}
for _, def in list do
	byId[def.id] = def
end

local Buildables = {
	list = list,
	byId = byId,
}

-- Where a structure's Footprint goes for a ground point and a yaw (radians).
function Buildables.pivotFor(def: Buildable, ground: Vector3, yaw: number): CFrame
	return CFrame.new(ground) * CFrame.Angles(0, yaw, 0) * CFrame.new(0, def.footprint.Y / 2, 0)
end

-- Builds a structure model around the origin.
function Buildables.make(id: string, ghost: boolean): Model?
	local def = byId[id]
	if not def then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = def.id
	local footprint = Instance.new("Part")
	footprint.Name = "Footprint"
	footprint.Anchored = true
	footprint.Size = def.footprint
	footprint.CFrame = CFrame.new(0, def.footprint.Y / 2, 0)
	footprint.Transparency = 1
	footprint.CanCollide = false
	footprint.CanQuery = false
	footprint.CanTouch = false
	footprint.Parent = model
	model.PrimaryPart = footprint
	def.build(model, ghost)
	return model
end

return Buildables
