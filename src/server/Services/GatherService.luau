--!strict
-- GatherService: chopping trees, mining rocks, pulling fibre from bushes,
-- picking berries and searching loot crates.
--
-- The client says "I'm hitting this node" (Gather remote). The server checks
-- the node is real and gatherable, the player is close enough, and the swing
-- timer allows it, then pays out. Each node holds a limited amount; empty
-- nodes disappear (trees leave a stump) and regrow at a later dawn.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)

local DayNightService = require(script.Parent.DayNightService)
local InventoryService = require(script.Parent.InventoryService)
local HeldItemService = require(script.Parent.HeldItemService)
local SurvivalService = require(script.Parent.SurvivalService)
local NoiseService = require(script.Parent.NoiseService)
local Damage = require(script.Parent.Parent.Damage)
local Stats = require(script.Parent.Parent.Stats)
local Fx = require(script.Parent.Parent.Fx)
local Guard = require(script.Parent.Parent.Guard)

local G = Config.Gathering
local GatherService = {}

local gatherResult: RemoteEvent
local notify: RemoteEvent
local lastHit: { [Player]: number } = {}
local depleted: { [Instance]: number } = {} -- node -> day it emptied

type NodeInfo = { kind: string, item: string, min: number, max: number, center: Vector3, reach: number }

-- Identifies a gatherable node and where it is. Returns nil for anything else.
local function nodeInfo(node: Instance): NodeInfo?
	if node:IsA("Model") and CollectionService:HasTag(node, "Tree") then
		return { kind = "Tree", item = G.Tree.item, min = G.Tree.min, max = G.Tree.max, center = node:GetPivot().Position, reach = 3 }
	elseif node:IsA("BasePart") and CollectionService:HasTag(node, "RockNode") then
		local r = math.max(node.Size.X, node.Size.Z) / 2
		return { kind = "Rock", item = G.Rock.item, min = G.Rock.min, max = G.Rock.max, center = node.Position, reach = r }
	elseif node:IsA("BasePart") and CollectionService:HasTag(node, "FiberBush") then
		local r = math.max(node.Size.X, node.Size.Z) / 2
		return { kind = "FiberBush", item = G.FiberBush.item, min = G.FiberBush.min, max = G.FiberBush.max, center = node.Position, reach = r }
	end
	return nil
end

local function parts(node: Instance): { BasePart }
	if node:IsA("BasePart") then
		return { node }
	end
	local list: { BasePart } = {}
	for _, d in node:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(list, d)
		end
	end
	return list
end

local function hide(node: Instance, info: NodeInfo)
	node:SetAttribute("Depleted", true)
	for _, part in parts(node) do
		part:SetAttribute("OrigCollide", part.CanCollide)
		part:SetAttribute("OrigQuery", part.CanQuery)
		part.Transparency = 1
		part.CanCollide = false
		part.CanQuery = false
	end
	if info.kind == "Tree" and node:IsA("Model") then
		local trunk = node.PrimaryPart
		local stump = Instance.new("Part")
		stump.Name = "Stump"
		stump.Shape = Enum.PartType.Cylinder
		stump.Anchored = true
		local width = if trunk then trunk.Size.Y else 2.4
		stump.Size = Vector3.new(1.6, width, width)
		local base = info.center - Vector3.new(0, if trunk then trunk.Size.X / 2 - 0.8 else 0, 0)
		stump.CFrame = CFrame.new(base) * CFrame.Angles(0, 0, math.rad(90))
		stump.Color = Color3.fromRGB(120, 92, 64)
		stump.Material = Enum.Material.Wood
		stump.Parent = node
	end
end

local function restore(node: Instance)
	node:SetAttribute("Depleted", nil)
	node:SetAttribute("Remaining", nil)
	local stump = node:FindFirstChild("Stump")
	if stump then
		stump:Destroy()
	end
	for _, part in parts(node) do
		local collide = part:GetAttribute("OrigCollide")
		local query = part:GetAttribute("OrigQuery")
		part.Transparency = 0
		part.CanCollide = if collide == nil then true else collide :: boolean
		part.CanQuery = if query == nil then true else query :: boolean
	end
end

local function hasTool(player: Player, kind: string): boolean
	local items = InventoryService.get(player)
	if not items then
		return false
	end
	if kind == "Tree" then
		return (items.StoneAxe or 0) > 0
	elseif kind == "Rock" then
		return (items.StonePickaxe or 0) > 0
	end
	return true -- bushes need nothing
end

local function onGather(player: Player, node: unknown)
	if typeof(node) ~= "Instance" or node:GetAttribute("Depleted") == true or Damage.isDown(player) then
		return
	end
	local info = nodeInfo(node)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not info or not root or not humanoid or humanoid.Health <= 0 then
		return
	end

	-- Reach: horizontal distance to the node's edge, plus a sane height check.
	local offset = root.Position - info.center
	local horizontal = Vector3.new(offset.X, 0, offset.Z).Magnitude - info.reach
	if horizontal > G.Range or math.abs(offset.Y) > 30 then
		return
	end

	local tool = info.kind ~= "FiberBush" and hasTool(player, info.kind)
	local interval = if tool or info.kind == "FiberBush" then G.ToolInterval else G.HandInterval
	local now = os.clock()
	if now - (lastHit[player] or 0) < interval * 0.9 then
		return -- swinging faster than allowed
	end
	lastHit[player] = now

	local remaining = node:GetAttribute("Remaining") :: number?
	if not remaining then
		remaining = math.random(info.min, info.max)
	end
	local amount = math.min(if tool then 2 else 1, remaining :: number)
	local given = InventoryService.give(player, info.item, amount)
	if given <= 0 then
		return
	end
	local left = (remaining :: number) - given
	node:SetAttribute("Remaining", left)
	gatherResult:FireClient(player, { node = node, item = info.item, amount = given, remaining = left })
	Stats.add(player, "Gathered_" .. info.item, given)
	if info.kind == "Tree" then
		Fx.emit("Chop", info.center + Vector3.new(0, 3, 0))
	elseif info.kind == "Rock" then
		Fx.emit("Mine", info.center)
	else
		Fx.emit("Fibre", info.center)
	end
	NoiseService.emit(info.center, if info.kind == "FiberBush" then 0.35 else 0.7)
	HeldItemService.acted(player, info.kind)
	if left <= 0 then
		depleted[node] = DayNightService.getDay()
		hide(node, info)
	end
end

------------------------------------------------------------------------------
-- Berry bushes and loot crates (proximity prompts)
------------------------------------------------------------------------------

local function closeEnough(player: Player, part: BasePart, maxDistance: number): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - part.Position).Magnitude <= maxDistance + 4
end

local function setupBerryBush(bush: Instance)
	if not bush:IsA("Model") then
		return
	end
	local body = bush.PrimaryPart
	local prompt = body and body:FindFirstChild("PickBerries") :: ProximityPrompt?
	if not body or not prompt then
		return
	end
	prompt.Triggered:Connect(function(player: Player)
		if bush:GetAttribute("Ready") ~= true or not closeEnough(player, body, prompt.MaxActivationDistance) then
			return
		end
		local got = InventoryService.give(player, "Berries", G.BerriesPerBush)
		if got <= 0 then
			-- Backpack full: eat them on the spot instead of wasting the bush.
			if not SurvivalService.feed(player, 18 * G.BerriesPerBush) then
				return
			end
		end
		bush:SetAttribute("Ready", false)
		prompt.Enabled = false
		Stats.add(player, "Gathered_Berries", G.BerriesPerBush)
		Fx.emit("Berries", body.Position)
		for _, child in bush:GetChildren() do
			if child:IsA("BasePart") and child.Name == "Berry" then
				child.Transparency = 1
			end
		end
		task.delay(Config.Survival.BerryRegrowSeconds, function()
			bush:SetAttribute("Ready", true)
			prompt.Enabled = true
			for _, child in bush:GetChildren() do
				if child:IsA("BasePart") and child.Name == "Berry" then
					child.Transparency = 0
				end
			end
		end)
	end)
end

type LootRoll = { item: string, chance: number, min: number, max: number }
local LOOT: { [string]: { LootRoll } } = {
	Village = {
		{ item = "Scrap", chance = 0.8, min = 1, max = 3 },
		{ item = "CannedFood", chance = 0.5, min = 1, max = 1 },
		{ item = "Bandage", chance = 0.3, min = 1, max = 1 },
		{ item = "Battery", chance = 0.2, min = 1, max = 1 },
		{ item = "Fiber", chance = 0.4, min = 1, max = 2 },
	},
	Wreck = {
		{ item = "Scrap", chance = 1, min = 2, max = 4 },
		{ item = "Battery", chance = 0.4, min = 1, max = 1 },
		{ item = "CannedFood", chance = 0.4, min = 1, max = 1 },
	},
	Forest = {
		{ item = "Berries", chance = 0.5, min = 1, max = 3 },
		{ item = "Fiber", chance = 0.5, min = 1, max = 2 },
		{ item = "Scrap", chance = 0.4, min = 1, max = 2 },
		{ item = "CannedFood", chance = 0.25, min = 1, max = 1 },
		{ item = "Bandage", chance = 0.15, min = 1, max = 1 },
	},
	-- The far places (Landmarks): further away, better finds.
	Facility = {
		{ item = "Battery", chance = 0.6, min = 1, max = 2 },
		{ item = "Bandage", chance = 0.5, min = 1, max = 2 },
		{ item = "Pills", chance = 0.45, min = 1, max = 1 },
		{ item = "Scrap", chance = 0.6, min = 2, max = 4 },
	},
	Military = {
		{ item = "CannedFood", chance = 0.7, min = 1, max = 2 },
		{ item = "Scrap", chance = 0.8, min = 2, max = 5 },
		{ item = "Battery", chance = 0.45, min = 1, max = 1 },
		{ item = "Bandage", chance = 0.4, min = 1, max = 2 },
	},
	Ruins = {
		{ item = "Stone", chance = 0.8, min = 3, max = 6 },
		{ item = "Fiber", chance = 0.5, min = 2, max = 3 },
		{ item = "HerbalTea", chance = 0.35, min = 1, max = 1 },
		{ item = "Bandage", chance = 0.25, min = 1, max = 1 },
	},
	Tunnel = {
		{ item = "Scrap", chance = 0.9, min = 2, max = 4 },
		{ item = "Battery", chance = 0.5, min = 1, max = 1 },
		{ item = "CannedFood", chance = 0.35, min = 1, max = 1 },
	},
	Cave = {
		{ item = "Stone", chance = 0.7, min = 2, max = 5 },
		{ item = "CannedFood", chance = 0.45, min = 1, max = 2 },
		{ item = "Battery", chance = 0.35, min = 1, max = 1 },
		{ item = "Pills", chance = 0.25, min = 1, max = 1 },
	},
	Territory = {
		{ item = "Bandage", chance = 0.6, min = 1, max = 2 },
		{ item = "CannedFood", chance = 0.6, min = 1, max = 2 },
		{ item = "Battery", chance = 0.5, min = 1, max = 2 },
		{ item = "Pills", chance = 0.35, min = 1, max = 1 },
		{ item = "Scrap", chance = 0.5, min = 2, max = 3 },
	},
}

local CRATE_FULL = Color3.fromRGB(96, 78, 56)
local CRATE_EMPTY = Color3.fromRGB(56, 48, 40)

local function setupCrate(crate: Instance)
	if not crate:IsA("BasePart") then
		return
	end
	local prompt = crate:FindFirstChild("Search") :: ProximityPrompt?
	if not prompt then
		return
	end
	crate:SetAttribute("Searched", false)
	prompt.Triggered:Connect(function(player: Player)
		if crate:GetAttribute("Searched") == true or not closeEnough(player, crate, prompt.MaxActivationDistance) then
			return
		end
		local rolls = LOOT[(crate:GetAttribute("LootTable") or "Forest") :: string] or LOOT.Forest
		local found: { [string]: number } = {}
		for _, roll in rolls do
			if math.random() < roll.chance then
				found[roll.item] = (found[roll.item] or 0) + math.random(roll.min, roll.max)
			end
		end
		if next(found) == nil then
			local roll = rolls[1]
			found[roll.item] = roll.min
		end
		local got: { [string]: number } = {}
		for item, n in found do
			local added = InventoryService.give(player, item, n)
			if added > 0 then
				got[item] = added
			end
		end
		if next(got) == nil then
			return -- backpack full: leave the crate unsearched
		end
		crate:SetAttribute("Searched", true)
		crate.Color = CRATE_EMPTY
		Stats.add(player, "CratesSearched")
		Fx.emit("Crate", crate.Position)
		prompt.Enabled = false
		notify:FireClient(player, { text = "Found " .. InventoryService.describe(got) .. ".", kind = "success" })
	end)
end

local function onDayStarted(day: number)
	-- Regrow nodes that have been gone long enough.
	for node, emptiedOn in depleted do
		if day - emptiedOn >= G.RegrowAfterDays then
			depleted[node] = nil
			if node.Parent then
				restore(node)
			end
		end
	end
	-- Crates refill every morning.
	for _, crate in CollectionService:GetTagged("LootCrate") do
		if crate:IsA("BasePart") and crate:GetAttribute("Searched") == true then
			crate:SetAttribute("Searched", false)
			crate.Color = CRATE_FULL
			local prompt = crate:FindFirstChild("Search") :: ProximityPrompt?
			if prompt then
				prompt.Enabled = true
			end
		end
	end
end

function GatherService.init()
	gatherResult = Remotes.get("GatherResult")
	notify = Remotes.get("Notify")
	Guard.connect("Gather", 15, onGather)

	for _, bush in CollectionService:GetTagged("BerryBush") do
		setupBerryBush(bush)
	end
	for _, crate in CollectionService:GetTagged("LootCrate") do
		setupCrate(crate)
	end
end

function GatherService.start()
	DayNightService.DayStarted:Connect(onDayStarted)
	Players.PlayerRemoving:Connect(function(player)
		lastHit[player] = nil
	end)
end

return GatherService
