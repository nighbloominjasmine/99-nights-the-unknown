--!strict
-- BuildService: everything players construct in camp.
--
-- PlaceStructure(id, position, yaw) is the only build request. The server
-- re-derives everything that matters: the ground height (its own raycast),
-- an upright rotation, the build zone, slope, overlap with anything solid or
-- any player, the per-camp limit, and the cost, which it takes from the
-- builder's backpack. The client's ghost preview is only a suggestion.
--
-- Also here: dismantling (builder, or anyone once the builder has left;
-- refunds half), main campfire upgrades (shared camp progression), bedroll
-- respawn points and camp storage capacity.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Buildables = require(Shared.Buildables)
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)
local RateLimiter = require(script.Parent.Parent.RateLimiter)

local InventoryService = require(script.Parent.InventoryService)
local MapBuilder = require(script.Parent.MapBuilder)
local NoiseService = require(script.Parent.NoiseService)
local Damage = require(script.Parent.Parent.Damage)
local Stats = require(script.Parent.Parent.Stats)
local Fx = require(script.Parent.Parent.Fx)
local Guard = require(script.Parent.Parent.Guard)
local AntiCheatService = require(script.Parent.AntiCheatService)

local B = Config.Building
local BuildService = {}

local mapInfo: MapBuilder.MapInfo
local structuresFolder: Folder
local notify: RemoteEvent
local limiter = RateLimiter.new(4)
local respawnPoints: { [Player]: Model } = {}
local campLevel = 1

local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { Workspace.Terrain }
terrainOnly.IgnoreWater = false

local function tell(player: Player, text: string, kind: string?)
	notify:FireClient(player, { text = text, kind = kind or "warning" })
end

local function groundY(x: number, z: number, nearY: number): number?
	local hit = Workspace:Raycast(Vector3.new(x, nearY + 40, z), Vector3.new(0, -80, 0), terrainOnly)
	if not hit or hit.Material == Enum.Material.Water then
		return nil
	end
	return hit.Position.Y
end

local function countOf(id: string): number
	local n = 0
	for _, s in structuresFolder:GetChildren() do
		if s:GetAttribute("StructureId") == id then
			n += 1
		end
	end
	return n
end

local function updateStorageSlots()
	InventoryService.setStorageSlots(countOf("StorageBox") * Config.Inventory.StorageSlotsPerBox)
end

local function finite(n: number): boolean
	return n == n and n > -1e6 and n < 1e6
end

-- Returns a ground CFrame for the footprint, or nil and a reason.
local function validatePlacement(player: Player, def: Buildables.Buildable, position: Vector3, yaw: number): (CFrame?, string?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return nil, "You can't build right now."
	end
	local flatDist = Vector3.new(position.X - mapInfo.campCenter.X, 0, position.Z - mapInfo.campCenter.Z).Magnitude
	if flatDist > B.ZoneRadius then
		return nil, "Too far from camp. Build within the camp zone."
	end
	if (root.Position - position).Magnitude > 60 then
		return nil, "Move closer to where you're building."
	end

	-- Ground: centre plus four corners, to reject steep or watery spots.
	local y = groundY(position.X, position.Z, position.Y)
	if not y then
		return nil, "You can't build there."
	end
	local rot = CFrame.Angles(0, yaw, 0)
	local hx, hz = def.footprint.X / 2, def.footprint.Z / 2
	local minY, maxY = y, y
	for _, c in { Vector3.new(hx, 0, hz), Vector3.new(-hx, 0, hz), Vector3.new(hx, 0, -hz), Vector3.new(-hx, 0, -hz) } do
		local corner = position + rot:VectorToWorldSpace(c)
		local cy = groundY(corner.X, corner.Z, y)
		if not cy then
			return nil, "You can't build there."
		end
		minY = math.min(minY, cy)
		maxY = math.max(maxY, cy)
	end
	if maxY - minY > B.MaxSlope then
		return nil, "The ground is too steep."
	end

	-- Sink slightly into the lowest point so there is never a floating gap.
	local ground = Vector3.new(position.X, minY - 0.2, position.Z)
	local pivot = Buildables.pivotFor(def, ground, yaw)

	-- Overlap: anything queryable except terrain blocks placement (trees,
	-- rocks, other structures, camp props and players).
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local checkSize = def.footprint - Vector3.new(0.6, 0.8, 0.6)
	local hits = Workspace:GetPartBoundsInBox(pivot * CFrame.new(0, 0.4, 0), checkSize, params)
	for _, hit in hits do
		if hit.CanCollide or hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid") then
			return nil, "Something is in the way."
		end
	end
	return pivot, nil
end

local function place(player: Player, id: unknown, position: unknown, yaw: unknown)
	if typeof(id) ~= "string" or typeof(position) ~= "Vector3" or typeof(yaw) ~= "number" then
		return
	end
	if not limiter:allow(player) or Damage.isDown(player) then
		return
	end
	local def = Buildables.byId[id]
	if not def or not finite(position.X) or not finite(position.Y) or not finite(position.Z) or not finite(yaw) then
		return
	end
	if #structuresFolder:GetChildren() >= B.MaxStructures then
		tell(player, "The camp can't hold any more structures.")
		return
	end
	if countOf(id) >= def.maxPerCamp then
		tell(player, string.format("The camp already has the maximum of %d %s.", def.maxPerCamp, def.name))
		return
	end
	if not InventoryService.has(player, def.cost) then
		tell(player, "You need " .. InventoryService.describe(def.cost) .. ".")
		return
	end
	local pivot, reason = validatePlacement(player, def, position, yaw % (math.pi * 2))
	if not pivot then
		tell(player, reason or "You can't build there.")
		return
	end
	if not InventoryService.take(player, def.cost) then
		return
	end

	local model = Buildables.make(id, false) :: Model
	model:PivotTo(pivot)
	model:SetAttribute("StructureId", id)
	model:SetAttribute("Owner", player.UserId)
	model:SetAttribute("Health", 100) -- monsters smash structures (MonsterService)
	if id == "StorageBox" then
		CollectionService:AddTag(model, "StorageBox")
	elseif id == "SpikeFence" then
		CollectionService:AddTag(model, "SpikeFence")
	elseif id == "BearTrap" then
		CollectionService:AddTag(model, "BearTrap")
		model:SetAttribute("Armed", true)
		local rearm = Instance.new("ProximityPrompt")
		rearm.Name = "Rearm"
		rearm.ActionText = "Re-arm"
		rearm.ObjectText = def.name
		rearm.HoldDuration = 1
		rearm.MaxActivationDistance = 8
		rearm.RequiresLineOfSight = false
		rearm.Enabled = false
		rearm.Parent = model.PrimaryPart
	end
	if id == "Lantern" and Workspace:GetAttribute("PowerOut") == true then
		for _, light in CollectionService:GetTagged("ArtificialLight") do
			if light:IsDescendantOf(model) and light:IsA("Light") then
				light.Enabled = false
			end
		end
	end

	-- Every structure can be dismantled.
	local footprint = model.PrimaryPart :: BasePart
	local dismantle = Instance.new("ProximityPrompt")
	dismantle.Name = "Dismantle"
	dismantle.ActionText = "Dismantle"
	dismantle.ObjectText = def.name
	dismantle.HoldDuration = 2
	dismantle.MaxActivationDistance = 10
	dismantle.RequiresLineOfSight = false
	dismantle.KeyboardKeyCode = Enum.KeyCode.X
	dismantle.GamepadKeyCode = Enum.KeyCode.DPadDown
	dismantle.UIOffset = Vector2.new(0, 60)
	dismantle.Parent = footprint

	model.Parent = structuresFolder
	if id == "StorageBox" then
		updateStorageSlots()
	end
	NoiseService.emit(pivot.Position, 1.0) -- hammering carries
	Stats.add(player, "StructuresBuilt")
	Fx.emit("Build", pivot.Position)
end

local function onDismantle(model: Model, player: Player)
	local def = Buildables.byId[(model:GetAttribute("StructureId") or "") :: string]
	if not def or not model.Parent then
		return
	end
	local owner = model:GetAttribute("Owner")
	if owner ~= player.UserId and Players:GetPlayerByUserId(owner :: number) then
		tell(player, "Only the person who built this can take it down.")
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - model:GetPivot().Position).Magnitude > 20 then
		return
	end
	Fx.emit("Dismantle", model:GetPivot().Position)
	model:Destroy()
	for itemId, amount in def.cost do
		local refund = math.floor(amount * B.RefundFraction)
		if refund > 0 then
			InventoryService.give(player, itemId, refund)
		end
	end
	if def.id == "StorageBox" then
		updateStorageSlots()
	end
end

------------------------------------------------------------------------------
-- Main campfire upgrades
------------------------------------------------------------------------------

local upgradePrompt: ProximityPrompt

local function applyCampLevel()
	local level = B.CampfireLevels[campLevel]
	local embers = mapInfo.mainFire
	embers:SetAttribute("Radius", level.radius)
	local light = embers:FindFirstChildOfClass("PointLight")
	if light then
		light.Range = level.light
	end
	local fire = embers:FindFirstChildOfClass("Fire")
	if fire then
		fire.Size = 5 + campLevel * 2
	end
	Workspace:SetAttribute("CampLevel", campLevel)
	local nextLevel = B.CampfireLevels[campLevel + 1]
	if nextLevel and nextLevel.cost then
		upgradePrompt.Enabled = true
		upgradePrompt.ObjectText = "Upgrade fire: " .. InventoryService.describe(nextLevel.cost)
	else
		upgradePrompt.Enabled = false
	end
end

local function onUpgrade(player: Player)
	local nextLevel = B.CampfireLevels[campLevel + 1]
	if not nextLevel or not nextLevel.cost then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - mapInfo.mainFire.Position).Magnitude > 16 then
		return
	end
	if not InventoryService.take(player, nextLevel.cost) then
		tell(player, "You need " .. InventoryService.describe(nextLevel.cost) .. ".")
		return
	end
	campLevel += 1
	applyCampLevel()
	Fx.emit("FireUpgrade", mapInfo.mainFire.Position)
	notify:FireAllClients({
		text = string.format("%s upgraded the campfire to level %d. Its warmth reaches further.", player.DisplayName, campLevel),
		kind = "success",
	})
end

------------------------------------------------------------------------------
-- Monster interaction (called by MonsterService)
------------------------------------------------------------------------------

function BuildService.folder(): Folder
	return structuresFolder
end

function BuildService.damageStructure(model: Model, amount: number)
	if not model.Parent or model.Parent ~= structuresFolder then
		return
	end
	local health = ((model:GetAttribute("Health") or 100) :: number) - amount
	if health > 0 then
		model:SetAttribute("Health", health)
		Fx.emit("StructureHit", model:GetPivot().Position + Vector3.new(0, 2, 0))
		return
	end
	local def = Buildables.byId[(model:GetAttribute("StructureId") or "") :: string]
	local pos = model:GetPivot().Position
	model:Destroy()
	if def then
		if def.id == "StorageBox" then
			updateStorageSlots()
		end
		notify:FireAllClients({ text = string.format("Something tore down a %s.", string.lower(def.name)), kind = "danger" })
	end
	NoiseService.emit(pos, 1.2)
	Fx.emit("StructureBreak", pos)
end

function BuildService.springTrap(trap: Model)
	trap:SetAttribute("Armed", false)
	local prompt = trap:FindFirstChild("Rearm", true)
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = true
	end
	NoiseService.emit(trap:GetPivot().Position, 1.0)
	Fx.emit("TrapSnap", trap:GetPivot().Position)
end

------------------------------------------------------------------------------

function BuildService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	notify = Remotes.get("Notify")
	local camps = Workspace:WaitForChild("Camps")
	structuresFolder = Instance.new("Folder")
	structuresFolder.Name = "Structures"
	structuresFolder.Parent = camps
	Workspace:SetAttribute("BuildZoneRadius", B.ZoneRadius)
	Workspace:SetAttribute("CampCenter", info.campCenter)

	Guard.connect("PlaceStructure", 10, place)

	upgradePrompt = Instance.new("ProximityPrompt")
	upgradePrompt.Name = "UpgradeFire"
	upgradePrompt.ActionText = "Upgrade"
	upgradePrompt.HoldDuration = 1.5
	upgradePrompt.MaxActivationDistance = 12
	upgradePrompt.RequiresLineOfSight = false
	upgradePrompt.Parent = info.mainFire
	upgradePrompt.Triggered:Connect(onUpgrade)
	applyCampLevel()
	updateStorageSlots()

	-- One listener for every structure prompt.
	local ProximityPromptService = game:GetService("ProximityPromptService")
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		if not prompt:IsDescendantOf(structuresFolder) then
			return
		end
		local model = prompt:FindFirstAncestorOfClass("Model")
		while model and model.Parent ~= structuresFolder do
			model = model:FindFirstAncestorOfClass("Model")
		end
		if not model then
			return
		end
		-- Never trust the trigger alone: the player has to be up and next to it.
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if Damage.isDown(player) or not root or (root.Position - model:GetPivot().Position).Magnitude > prompt.MaxActivationDistance + 8 then
			return
		end
		if prompt.Name == "Dismantle" then
			onDismantle(model, player)
		elseif prompt.Name == "Rearm" then
			if model:GetAttribute("Armed") ~= true then
				model:SetAttribute("Armed", true)
				prompt.Enabled = false
				tell(player, "Trap set.", "success")
			end
		elseif prompt.Name == "SetRespawn" then
			respawnPoints[player] = model
			tell(player, "You'll wake up here if you fall.", "success")
		end
	end)
end

function BuildService.start()
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			local bed = respawnPoints[player]
			if bed and bed.Parent then
				-- Wait for the default spawn to finish, then move to the bedroll.
				task.defer(function()
					local root = character:WaitForChild("HumanoidRootPart", 5)
					if root then
						AntiCheatService.grace(player, 2)
						character:PivotTo(bed:GetPivot() * CFrame.new(0, 3, 0))
					end
				end)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		respawnPoints[player] = nil
		limiter:forget(player)
	end)
end

return BuildService
