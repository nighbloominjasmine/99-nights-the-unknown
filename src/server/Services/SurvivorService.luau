--!strict
-- SurvivorService: other people lost in the forest.
--
--   * Some mornings a lost survivor is somewhere out in the forest, calling for
--     help. Find them before nightfall and they join the camp; miss them and
--     their calls stop for good.
--   * Each survivor in camp gathers supplies into camp storage every dawn.
--   * THE MISSING SURVIVOR: one camp survivor vanishes at nightfall and must be
--     found before dawn, or they are gone.
--   * THE STRANGE VISITOR: a hooded figure at the fire offers trades. Most are
--     fair. Some are not.
--
-- NPCs are anchored standard rigs (no AI yet), so they cost almost nothing.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)

local Stats = require(script.Parent.Parent.Stats)
local Fx = require(script.Parent.Parent.Fx)
local DayNightService = require(script.Parent.DayNightService)
local InventoryService = require(script.Parent.InventoryService)
local MapBuilder = require(script.Parent.MapBuilder)

local SV = Config.Survivors
local SurvivorService = {}

type Survivor = { name: string, model: Model }

local mapInfo: MapBuilder.MapInfo
local notify: RemoteEvent
local npcFolder: Folder
local camp: { Survivor } = {}
local lost: Survivor? = nil
local missing: Survivor? = nil
local visitor: Model? = nil
local usedNames: { [string]: boolean } = {}
local rng = Random.new()

local SKIN_TONES = {
	Color3.fromRGB(234, 192, 160),
	Color3.fromRGB(204, 142, 105),
	Color3.fromRGB(160, 110, 80),
	Color3.fromRGB(110, 72, 50),
	Color3.fromRGB(245, 210, 180),
}

local function say(text: string, kind: string)
	notify:FireAllClients({ text = text, kind = kind })
end

local function compass(from: Vector3, to: Vector3): string
	local d = to - from
	-- Roblox convention: -Z is north.
	local angle = math.deg(math.atan2(d.X, -d.Z)) % 360
	local names = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }
	return names[(math.floor((angle + 22.5) / 45) % 8) + 1]
end

local function pickName(): string
	local free = {}
	for _, n in SV.Names do
		if not usedNames[n] then
			table.insert(free, n)
		end
	end
	local name = if #free > 0 then free[rng:NextInteger(1, #free)] else "Stranger"
	usedNames[name] = true
	return name
end

local function makeRig(displayName: string, skin: Color3, dark: boolean): Model
	local description = Instance.new("HumanoidDescription")
	for _, prop in { "HeadColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor", "TorsoColor" } do
		(description :: any)[prop] = skin
	end
	if dark then
		description.TorsoColor = Color3.fromRGB(20, 20, 24)
		description.LeftArmColor = Color3.fromRGB(20, 20, 24)
		description.RightArmColor = Color3.fromRGB(20, 20, 24)
		description.LeftLegColor = Color3.fromRGB(16, 16, 18)
		description.RightLegColor = Color3.fromRGB(16, 16, 18)
	end
	-- Prefer the current API; fall back to the older name on engines without it.
	local create = (Players :: any).CreateHumanoidModelFromDescriptionAsync
		or (Players :: any).CreateHumanoidModelFromDescription
	local rig = create(Players, description, Enum.HumanoidRigType.R15) :: Model
	rig.Name = displayName
	local humanoid = rig:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = displayName
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	humanoid.NameDisplayDistance = 40
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart
	root.Anchored = true
	rig.PrimaryPart = root
	rig.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	return rig
end

local function standAt(model: Model, ground: Vector3, facing: Vector3?)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model.PrimaryPart :: BasePart
	local height = (if humanoid then humanoid.HipHeight else 2) + root.Size.Y / 2
	local pos = ground + Vector3.new(0, height, 0)
	if facing and (Vector3.new(facing.X, pos.Y, facing.Z) - pos).Magnitude > 0.1 then
		model:PivotTo(CFrame.lookAt(pos, Vector3.new(facing.X, pos.Y, facing.Z)))
	else
		model:PivotTo(CFrame.new(pos))
	end
end

local function addPrompt(model: Model, name: string, action: string, object: string, hold: number): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.HoldDuration = hold
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = model.PrimaryPart
	return prompt
end

local function closeEnough(player: Player, model: Model): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - model:GetPivot().Position).Magnitude < 16
end

-- Seats around the main fire, one per survivor.
local function seatFor(index: number): Vector3
	local a = (index - 1) / SV.MaxInCamp * math.pi * 2 + 0.3
	local c = mapInfo.campCenter
	return Vector3.new(c.X + math.cos(a) * 13, c.Y, c.Z + math.sin(a) * 13)
end

local function arrangeCamp()
	for i, s in camp do
		standAt(s.model, seatFor(i), mapInfo.campCenter)
	end
	Workspace:SetAttribute("Survivors", #camp)
end

local function lantern(model: Model)
	local light = Instance.new("PointLight")
	light.Name = "Lantern"
	light.Color = Color3.fromRGB(255, 190, 120)
	light.Range = 12
	light.Brightness = 1.2
	light.Parent = model.PrimaryPart
end

local function removeLantern(model: Model)
	local root = model.PrimaryPart
	local light = root and root:FindFirstChild("Lantern")
	if light then
		light:Destroy()
	end
end

local function callOut(s: Survivor, label: string, stillValid: () -> boolean)
	task.spawn(function()
		while stillValid() do
			local pos = s.model:GetPivot().Position
			local distance = math.floor((pos - mapInfo.campCenter).Magnitude / 10) * 10
			say(
				string.format("%s %s from the %s, about %dm from camp.", s.name, label, compass(mapInfo.campCenter, pos), distance),
				"omen"
			)
			task.wait(SV.CallIntervalSeconds)
		end
	end)
end

------------------------------------------------------------------------------
-- Lost survivors (daytime rescue)
------------------------------------------------------------------------------

local function spawnLost()
	if lost or #camp >= SV.MaxInCamp or #mapInfo.survivorSpots == 0 then
		return
	end
	local name = pickName()
	local model = makeRig(name, SKIN_TONES[rng:NextInteger(1, #SKIN_TONES)], false)
	local spot = mapInfo.survivorSpots[rng:NextInteger(1, #mapInfo.survivorSpots)]
	standAt(model, spot, mapInfo.campCenter)
	lantern(model)
	model.Parent = npcFolder
	local s: Survivor = { name = name, model = model }
	lost = s

	local prompt = addPrompt(model, "Rescue", "Bring to camp", name, 1.5)
	prompt.Triggered:Connect(function(player: Player)
		if lost ~= s or not closeEnough(player, model) then
			return
		end
		lost = nil
		prompt:Destroy()
		removeLantern(model)
		table.insert(camp, s)
		arrangeCamp()
		say(string.format("%s rescued %s. They're safe at camp.", player.DisplayName, name), "success")
		Stats.add(player, "SurvivorsRescued")
		Fx.emit("Rescue", model:GetPivot().Position)
	end)
	callOut(s, "is calling for help", function()
		return lost == s
	end)
end

local function loseLostSurvivor()
	local s = lost
	if s then
		lost = nil
		s.model:Destroy()
		say(string.format("%s's calls stop. Nobody reached them in time.", s.name), "danger")
	end
end

------------------------------------------------------------------------------
-- Dawn supplies
------------------------------------------------------------------------------

local function dawnGifts()
	if #camp == 0 then
		return
	end
	local total: { [string]: number } = {}
	local dropped = false
	for _ in camp do
		local gift = SV.DawnGifts[rng:NextInteger(1, #SV.DawnGifts)]
		for id, n in gift do
			local added = InventoryService.addToStorage(id, n)
			if added > 0 then
				total[id] = (total[id] or 0) + added
			end
			if added < n then
				dropped = true
			end
		end
	end
	if next(total) then
		say("The survivors gathered " .. InventoryService.describe(total) .. " overnight (in camp storage).", "success")
	end
	if dropped then
		say("The survivors found more, but camp storage is full. Build a Storage Box.", "warning")
	end
end

------------------------------------------------------------------------------
-- Night events
------------------------------------------------------------------------------

-- Returns the missing survivor's name, or nil when nobody is in camp.
function SurvivorService.startMissing(): string?
	if #camp == 0 or #mapInfo.survivorSpots == 0 then
		return nil
	end
	local s = table.remove(camp, rng:NextInteger(1, #camp)) :: Survivor
	missing = s
	arrangeCamp()
	local spot = mapInfo.survivorSpots[rng:NextInteger(1, #mapInfo.survivorSpots)]
	standAt(s.model, spot, nil)
	lantern(s.model)
	local prompt = addPrompt(s.model, "BringBack", "Bring back", s.name, 1.5)
	prompt.Triggered:Connect(function(player: Player)
		if missing ~= s or not closeEnough(player, s.model) then
			return
		end
		missing = nil
		prompt:Destroy()
		removeLantern(s.model)
		table.insert(camp, s)
		arrangeCamp()
		say(string.format("%s found %s and brought them home. They won't say where they were going.", player.DisplayName, s.name), "success")
	end)
	task.delay(20, function()
		callOut(s, "can be heard", function()
			return missing == s
		end)
	end)
	return s.name
end

function SurvivorService.stopMissing()
	local s = missing
	if s then
		missing = nil
		s.model:Destroy()
		say(string.format("%s never came back.", s.name), "danger")
	end
end

type Offer = { give: { [string]: number }, get: { [string]: number } }
local OFFERS: { Offer } = {
	{ give = { Wood = 10 }, get = { Battery = 2 } },
	{ give = { Stone = 8 }, get = { CannedFood = 3 } },
	{ give = { Fiber = 6 }, get = { Bandage = 3 } },
	{ give = { Scrap = 4 }, get = { Battery = 2, Bandage = 1 } },
	{ give = { Berries = 5 }, get = { Scrap = 5 } },
	{ give = { CannedFood = 2 }, get = { Wood = 20 } },
}

function SurvivorService.startVisitor()
	SurvivorService.stopVisitor()
	local model = makeRig("The Visitor", Color3.fromRGB(150, 140, 135), true)
	local c = mapInfo.campCenter
	standAt(model, c + Vector3.new(-7, 0, -6), c)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = "???"
	model.Parent = npcFolder
	visitor = model

	local offer = OFFERS[rng:NextInteger(1, #OFFERS)]
	local traded: { [Player]: boolean } = {}
	local prompt = addPrompt(model, "Trade", "Trade " .. InventoryService.describe(offer.give), "For " .. InventoryService.describe(offer.get), 1.2)
	prompt.Triggered:Connect(function(player: Player)
		if visitor ~= model or traded[player] or not closeEnough(player, model) then
			return
		end
		if not InventoryService.take(player, offer.give) then
			notify:FireClient(player, { text = "It waits. You don't have " .. InventoryService.describe(offer.give) .. ".", kind = "omen" })
			return
		end
		traded[player] = true
		Stats.add(player, "VisitorTrades")
		local roll = rng:NextNumber()
		if roll < 0.3 then
			-- The suspicious part of the trade.
			InventoryService.give(player, "StrangeIdol", 1)
			notify:FireClient(player, { text = "It presses something warm into your hand. That wasn't the deal.", kind = "omen" })
		else
			local mult = if roll > 0.9 then 2 else 1
			local overflow = false
			for id, n in offer.get do
				-- A full backpack doesn't swallow what you paid for: the rest
				-- goes to camp storage.
				local given = InventoryService.give(player, id, n * mult)
				if given < n * mult then
					InventoryService.addToStorage(id, n * mult - given)
					overflow = true
				end
			end
			notify:FireClient(player, {
				text = (if mult > 1 then "It gives you more than it promised. Why?" else "The trade is done. It doesn't blink.")
					.. (if overflow then " (Your pack was full: the rest went to camp storage.)" else ""),
				kind = "omen",
			})
		end
	end)
end

function SurvivorService.stopVisitor()
	if visitor then
		visitor:Destroy()
		visitor = nil
	end
end

function SurvivorService.campCount(): number
	return #camp
end

------------------------------------------------------------------------------

function SurvivorService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	notify = Remotes.get("Notify")
	npcFolder = Instance.new("Folder")
	npcFolder.Name = "Survivors"
	npcFolder.Parent = Workspace
	Workspace:SetAttribute("Survivors", 0)
end

function SurvivorService.start()
	DayNightService.DayStarted:Connect(function(day: number)
		if day > 1 then
			dawnGifts()
		end
		if day >= 2 and rng:NextNumber() < SV.LostSurvivorChance then
			task.delay(20, spawnLost)
		end
	end)
	DayNightService.NightStarted:Connect(function()
		loseLostSurvivor()
	end)
end

return SurvivorService
