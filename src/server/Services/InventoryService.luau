--!strict
-- InventoryService: the only code allowed to change what anyone owns.
--
--   * one backpack per player (Config.Inventory.MaxSlots slots)
--   * one shared camp storage pool; each Storage Box adds slots
--   * using items (food, bandages, batteries) and crafting
--   * on death, half of each material drops in a bag anyone can recover
--
-- Clients get full snapshots through InventorySync / StorageSync and can only
-- send requests (UseItem, Craft, StorageAction), all validated and
-- rate-limited here. Persistence across sessions arrives in Stage 5.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Inventory = require(Shared.Inventory)
local Items = require(Shared.Items)
local Recipes = require(Shared.Recipes)
local Remotes = require(Shared.Remotes)
local Signal = require(Shared.Signal)
local Trade = require(Shared.Trade)
local Damage = require(script.Parent.Parent.Damage)
local Stats = require(script.Parent.Parent.Stats)
local Fx = require(script.Parent.Parent.Fx)
local RateLimiter = require(script.Parent.Parent.RateLimiter)

local SurvivalService = require(script.Parent.SurvivalService)
local Guard = require(script.Parent.Parent.Guard)
local Tags = require(script.Parent.Parent.Tags)

local InventoryService = {
	-- (player) whenever their backpack changes
	Changed = Signal.new() :: Signal.Signal<Player>,
}

local function stackOf(id: string): number?
	local def = Items.byId[id]
	return def and def.stack
end

local backpacks: { [Player]: Inventory.Items } = {}
local storage: Inventory.Items = {}
local storageSlots = 0

local inventorySync: RemoteEvent
local storageSync: RemoteEvent
local notify: RemoteEvent
local limiter = RateLimiter.new(12) -- requests per second per player

local function nameOf(id: string): string
	local def = Items.byId[id]
	return if def then def.name else id
end

local function sync(player: Player)
	local items = backpacks[player]
	if items then
		InventoryService.Changed:Fire(player)
		inventorySync:FireClient(player, {
			items = items,
			used = Inventory.slotsUsed(items, stackOf),
			max = Config.Inventory.MaxSlots,
		})
	end
end

local function syncStorage(target: Player?)
	local payload = {
		items = storage,
		used = Inventory.slotsUsed(storage, stackOf),
		max = storageSlots,
	}
	if target then
		storageSync:FireClient(target, payload)
	else
		storageSync:FireAllClients(payload)
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function isNearHeat(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	for _, source in Tags.get("HeatSource") do
		if source:IsA("BasePart") then
			local radius = (source:GetAttribute("Radius") or 20) :: number
			if (source.Position - root.Position).Magnitude <= radius then
				return true
			end
		end
	end
	return false
end

------------------------------------------------------------------------------
-- Public API (used by other services)
------------------------------------------------------------------------------

function InventoryService.get(player: Player): Inventory.Items?
	return backpacks[player]
end

-- Adds what fits; returns the amount added. Tells the player when full.
function InventoryService.give(player: Player, id: string, amount: number): number
	local items = backpacks[player]
	if not items then
		return 0
	end
	local added = Inventory.add(items, id, amount, Config.Inventory.MaxSlots, stackOf)
	if added < amount then
		notify:FireClient(player, { text = "Your backpack is full.", kind = "warning" })
	end
	if added > 0 then
		sync(player)
	end
	return added
end

function InventoryService.has(player: Player, cost: { [string]: number }): boolean
	local items = backpacks[player]
	return items ~= nil and Inventory.has(items, cost)
end

function InventoryService.take(player: Player, cost: { [string]: number }): boolean
	local items = backpacks[player]
	if not items or not Inventory.consume(items, cost) then
		return false
	end
	sync(player)
	return true
end

-- Player-to-player trade: swaps two offers, all or nothing (Shared/Trade).
function InventoryService.swap(a: Player, b: Player, offerA: Inventory.Items, offerB: Inventory.Items): (boolean, string?)
	local invA, invB = backpacks[a], backpacks[b]
	if not invA or not invB then
		return false, "Trade failed."
	end
	local ok, err = Trade.execute(Inventory, invA, invB, offerA, offerB, Config.Inventory.MaxSlots, stackOf)
	if ok then
		sync(a)
		sync(b)
	end
	return ok, err
end

function InventoryService.addToStorage(id: string, amount: number): number
	local added = Inventory.add(storage, id, amount, storageSlots, stackOf)
	if added > 0 then
		syncStorage()
	end
	return added
end

function InventoryService.setStorageSlots(slots: number)
	storageSlots = slots
	syncStorage()
end

function InventoryService.describe(cost: { [string]: number }): string
	return Inventory.describe(cost, nameOf)
end

------------------------------------------------------------------------------
-- Requests
------------------------------------------------------------------------------

local useCooldown: { [Player]: number } = {}

local function useItem(player: Player, id: unknown)
	local items = backpacks[player]
	if typeof(id) ~= "string" or not items or not limiter:allow(player) or Damage.isDown(player) then
		return
	end
	local def = Items.byId[id]
	if not def or (items[id] or 0) <= 0 then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	local now = os.clock()
	if (useCooldown[player] or 0) > now then
		return
	end

	if def.calm then
		local calmed = SurvivalService.calm(player, def.calm)
		local fed = if def.hunger then SurvivalService.feed(player, def.hunger) else false
		if not calmed and not fed then
			notify:FireClient(player, { text = "Your mind is already clear.", kind = "info" })
			return
		end
	elseif def.hunger then
		if not SurvivalService.feed(player, def.hunger) then
			notify:FireClient(player, { text = "You're not hungry.", kind = "info" })
			return
		end
	elseif def.heal then
		if humanoid.Health >= humanoid.MaxHealth then
			notify:FireClient(player, { text = "You're not hurt.", kind = "info" })
			return
		end
		humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + def.heal)
	elseif def.battery then
		if not SurvivalService.chargeBattery(player, def.battery) then
			notify:FireClient(player, { text = "Your flashlight is already charged.", kind = "info" })
			return
		end
	else
		return -- tools, materials and key items aren't "used"
	end
	useCooldown[player] = now + 1
	Inventory.remove(items, id, 1)
	sync(player)
	if def.hunger then
		Stats.add(player, "FoodEaten")
		Fx.emitTo(player, "Eat")
	elseif def.calm then
		Fx.emitTo(player, "Eat")
	elseif def.heal then
		Fx.emitTo(player, "Bandage")
	end
end

local function craft(player: Player, recipeId: unknown)
	local items = backpacks[player]
	if typeof(recipeId) ~= "string" or not items or not limiter:allow(player) or Damage.isDown(player) then
		return
	end
	local recipe = Recipes.byId[recipeId]
	if not recipe then
		return
	end
	if recipe.nearFire and not isNearHeat(player) then
		notify:FireClient(player, { text = "You need to be next to a campfire to craft that.", kind = "warning" })
		return
	end
	local def = Items.byId[recipe.output]
	if def and (def.kind == "tool" or def.kind == "weapon") and (items[recipe.output] or 0) > 0 then
		notify:FireClient(player, { text = "You already have a " .. def.name .. ".", kind = "info" })
		return
	end
	if not Inventory.has(items, recipe.cost) then
		return
	end
	-- Check space as if the ingredients were already gone.
	local after = table.clone(items)
	Inventory.consume(after, recipe.cost)
	if Inventory.roomFor(after, recipe.output, Config.Inventory.MaxSlots, stackOf) < recipe.amount then
		notify:FireClient(player, { text = "No room in your backpack.", kind = "warning" })
		return
	end
	Inventory.consume(items, recipe.cost)
	Inventory.add(items, recipe.output, recipe.amount, Config.Inventory.MaxSlots, stackOf)
	sync(player)
	notify:FireClient(player, { text = "Crafted " .. nameOf(recipe.output) .. ".", kind = "success" })
	Stats.add(player, "ItemsCrafted", recipe.amount)
	Fx.emitTo(player, if recipe.output == "CookedMeat" then "Cook" else "Craft")
end

local function nearStorage(player: Player): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	for _, box in CollectionService:GetTagged("StorageBox") do
		if box:IsA("Model") and (box:GetPivot().Position - root.Position).Magnitude < 14 then
			return true
		end
	end
	return false
end

local function storageAction(player: Player, action: unknown, id: unknown, amount: unknown)
	local items = backpacks[player]
	if
		not items
		or Damage.isDown(player)
		or typeof(action) ~= "string"
		or typeof(id) ~= "string"
		or typeof(amount) ~= "number"
		or not limiter:allow(player)
	then
		return
	end
	if not Items.byId[id] or amount ~= amount or amount < 1 or amount > 10000 then
		return
	end
	if not nearStorage(player) then
		return
	end
	local n = math.floor(amount)
	if action == "deposit" then
		local moved = math.min(n, items[id] or 0)
		moved = Inventory.add(storage, id, moved, storageSlots, stackOf)
		if moved > 0 then
			Inventory.remove(items, id, moved)
		end
	elseif action == "withdraw" then
		local moved = math.min(n, storage[id] or 0)
		moved = Inventory.add(items, id, moved, Config.Inventory.MaxSlots, stackOf)
		if moved > 0 then
			Inventory.remove(storage, id, moved)
		end
	else
		return
	end
	sync(player)
	syncStorage()
end

------------------------------------------------------------------------------
-- Death bags
------------------------------------------------------------------------------

local function dropBag(player: Player, position: Vector3)
	local items = backpacks[player]
	if not items then
		return
	end
	local dropped: Inventory.Items = {}
	for id, count in items do
		local def = Items.byId[id]
		if def and def.kind == "material" then
			local n = math.floor(count * Config.Inventory.DeathDropFraction)
			if n > 0 then
				dropped[id] = n
			end
		end
	end
	if next(dropped) == nil then
		return
	end
	Inventory.consume(items, dropped)
	sync(player)

	local bag = Instance.new("Part")
	bag.Name = "SupplyBag"
	bag.Shape = Enum.PartType.Ball
	bag.Size = Vector3.new(2.4, 2, 2.4)
	bag.Color = Color3.fromRGB(110, 86, 58)
	bag.Material = Enum.Material.Fabric
	bag.Anchored = true
	bag.CanCollide = false
	bag.Position = position
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 220, 150)
	glow.Range = 8
	glow.Brightness = 0.8
	glow.Parent = bag
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Recover supplies"
	prompt.ObjectText = player.DisplayName .. "'s bag"
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = bag
	bag.Parent = Workspace

	prompt.Triggered:Connect(function(who: Player)
		local root = rootOf(who)
		if not root or (root.Position - bag.Position).Magnitude > 14 then
			return
		end
		for id, count in dropped do
			local got = InventoryService.give(who, id, count)
			local left = count - got
			dropped[id] = if left > 0 then left else nil
		end
		if next(dropped) == nil then
			bag:Destroy()
		end
	end)
	-- The forest keeps what isn't recovered within ten minutes.
	task.delay(600, function()
		if bag.Parent then
			bag:Destroy()
		end
	end)
end

------------------------------------------------------------------------------

function InventoryService.init()
	inventorySync = Remotes.get("InventorySync")
	storageSync = Remotes.get("StorageSync")
	notify = Remotes.get("Notify")

	Guard.connect("UseItem", 15, useItem)
	Guard.connect("Craft", 15, craft)
	Guard.connect("StorageAction", 20, storageAction)
	-- A client asks for a fresh snapshot once its UI is ready.
	Guard.connect("RequestSync", 5, function(player: Player)
		if limiter:allow(player) then
			sync(player)
			syncStorage(player)
		end
	end)
end

-- Backpacks of players who left, kept for this server's run so a dropped
-- connection doesn't cost you your things (not saved across servers: each
-- server is its own run).
local REJOIN_SECONDS = 15 * 60
local departed: { [number]: { items: Inventory.Items, t: number } } = {}

function InventoryService.start()
	local function onPlayer(player: Player)
		local kept = departed[player.UserId]
		departed[player.UserId] = nil
		if kept and os.clock() - kept.t < REJOIN_SECONDS then
			backpacks[player] = kept.items
			task.delay(5, function()
				if player.Parent then
					notify:FireClient(player, { text = "Welcome back. Your backpack was kept for you.", kind = "success" })
				end
			end)
		else
			backpacks[player] = {}
		end
		player.CharacterAdded:Connect(function(character)
			local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
			if humanoid then
				humanoid.Died:Connect(function()
					local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if root then
						dropBag(player, root.Position)
					end
				end)
			end
		end)
		sync(player)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		local items = backpacks[player]
		if items and next(items) ~= nil then
			departed[player.UserId] = { items = items, t = os.clock() }
		end
		backpacks[player] = nil
		useCooldown[player] = nil
		limiter:forget(player)
	end)
end

return InventoryService
