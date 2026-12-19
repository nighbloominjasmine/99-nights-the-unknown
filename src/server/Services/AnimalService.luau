--!strict
-- AnimalService: deer and hares, by day only.
--
-- They graze and wander in the forest around camp and bolt when someone gets
-- close or hits them. Kill one (the same Attack as monsters: hold the gather
-- button on it) and the killer gets Raw Meat, which cooks at the fire into a
-- proper meal. At nightfall they all vanish: even the animals hide from what
-- comes out at night.
--
-- The server owns every animal: where it is, its health, who killed it and
-- what they get. Each animal is an invisible anchored root part in
-- Workspace.Animals with attributes Kind, State ("Graze" | "Walk" | "Flee" |
-- "Dead"), Health and MaxHealth; clients build the body (AnimalController).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Remotes = require(Shared.Remotes)

local DayNightService = require(script.Parent.DayNightService)
local HeldItemService = require(script.Parent.HeldItemService)
local InventoryService = require(script.Parent.InventoryService)
local MapBuilder = require(script.Parent.MapBuilder)
local MonsterService = require(script.Parent.MonsterService)
local Damage = require(script.Parent.Parent.Damage)
local Fx = require(script.Parent.Parent.Fx)
local Stats = require(script.Parent.Parent.Stats)

local AnimalService = {}

type Kind = {
	id: string,
	name: string,
	health: number,
	radius: number,
	walkSpeed: number,
	fleeSpeed: number,
	fleeFor: number, -- seconds of running before it tires and stops
	alert: number, -- a player this close (walking) spooks it
	meat: number,
}

local KINDS: { [string]: Kind } = {
	Deer = { id = "Deer", name = "Deer", health = 30, radius = 2.2, walkSpeed = 5, fleeSpeed = 17, fleeFor = 6, alert = 22, meat = 3 },
	Hare = { id = "Hare", name = "Hare", health = 8, radius = 1, walkSpeed = 4, fleeSpeed = 18, fleeFor = 3, alert = 12, meat = 1 },
}

type Animal = {
	kind: Kind,
	root: Part,
	pos: Vector3,
	facing: Vector3,
	health: number,
	state: string,
	goal: Vector3?,
	untilT: number,
	dead: boolean,
}

local M = Config.Monsters
local TICK = 0.1
local MAX_BASE = 4 -- plus one per player, up to MAX_CAP
local MAX_CAP = 9

local mapInfo: MapBuilder.MapInfo
local notify: RemoteEvent
local folder: Folder
local animals: { [BasePart]: Animal } = {}
local lastHit: { [Player]: number } = {}
local rng = Random.new()

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function groundAt(x: number, z: number): (number?, boolean)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), params)
	if not hit then
		return nil, false
	end
	return hit.Position.Y, hit.Material == Enum.Material.Water
end

-- Trees, rocks, walls and camp structures block them (terrain slopes are
-- checked separately in move()).
local obstacleParams = RaycastParams.new()
obstacleParams.FilterType = Enum.RaycastFilterType.Exclude
local EYE_HEIGHT = { Deer = 1.8, Hare = 0.5 }

local function refreshObstacleFilter()
	local ignore: { Instance } = { folder, Workspace.Terrain }
	local monsters = Workspace:FindFirstChild("Monsters")
	if monsters then
		table.insert(ignore, monsters)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	obstacleParams.FilterDescendantsInstances = ignore
end

local function blocked(a: Animal, dir: Vector3, distance: number): boolean
	local origin = a.pos + Vector3.new(0, EYE_HEIGHT[a.kind.id] or 1, 0)
	local hit = Workspace:Raycast(origin, dir * distance, obstacleParams)
	return hit ~= nil and hit.Instance.CanCollide
end

local function count(): number
	local n = 0
	for _, a in animals do
		if not a.dead then
			n += 1
		end
	end
	return n
end

local function place(a: Animal)
	if a.facing.Magnitude < 0.01 then
		a.facing = Vector3.new(0, 0, -1)
	end
	a.root.CFrame = CFrame.lookAt(a.pos, a.pos + a.facing)
end

local function spawnAnimal(): boolean
	local center = mapInfo.campCenter
	for _ = 1, 15 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(70, 300)
		local x, z = center.X + math.cos(angle) * r, center.Z + math.sin(angle) * r
		if math.abs(x) > 480 or math.abs(z) > 480 then
			continue
		end
		local y, water = groundAt(x, z)
		if not y or water then
			continue
		end
		local p = Vector3.new(x, y, z)
		local tooClose = false
		for _, player in Players:GetPlayers() do
			local root = rootOf(player)
			if root and (flat(root.Position) - flat(p)).Magnitude < 60 then
				tooClose = true
				break
			end
		end
		if tooClose then
			continue
		end
		local kind = if rng:NextNumber() < 0.45 then KINDS.Deer else KINDS.Hare
		local root = Instance.new("Part")
		root.Name = "AnimalRoot"
		root.Size = Vector3.new(1, 1, 1)
		root.Transparency = 1
		root.Anchored = true
		root.CanCollide = false
		root.CanTouch = false
		root.CanQuery = false
		root.CastShadow = false
		root:SetAttribute("Kind", kind.id)
		root:SetAttribute("State", "Graze")
		root:SetAttribute("Health", kind.health)
		root:SetAttribute("MaxHealth", kind.health)
		local a: Animal = {
			kind = kind,
			root = root,
			pos = p,
			facing = Vector3.new(math.cos(angle), 0, math.sin(angle)),
			health = kind.health,
			state = "Graze",
			goal = nil,
			untilT = os.clock() + rng:NextNumber(2, 6),
			dead = false,
		}
		place(a)
		root.Parent = folder
		animals[root] = a
		return true
	end
	return false
end

local function remove(a: Animal)
	animals[a.root] = nil
	a.root:Destroy()
end

local function setState(a: Animal, state: string)
	if a.state ~= state then
		a.state = state
		a.root:SetAttribute("State", state)
	end
end

local function flee(a: Animal, from: Vector3)
	local away = flat(a.pos - from)
	a.facing = if away.Magnitude > 0.1 then away.Unit else a.facing
	a.goal = nil
	a.untilT = os.clock() + a.kind.fleeFor * rng:NextNumber(0.8, 1.2)
	setState(a, "Flee")
end

local function nearestPlayer(p: Vector3): (BasePart?, number)
	local best: BasePart?, bestD = nil, math.huge
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root then
			local d = (flat(root.Position) - flat(p)).Magnitude
			if d < bestD then
				best, bestD = root, d
			end
		end
	end
	return best, bestD
end

local function move(a: Animal, dir: Vector3, speed: number): boolean
	local step = dir * speed * TICK
	local nx, nz = a.pos.X + step.X, a.pos.Z + step.Z
	if math.abs(nx) > 490 or math.abs(nz) > 490 then
		return false
	end
	if blocked(a, dir, speed * TICK + a.kind.radius + 0.5) then
		return false
	end
	local y, water = groundAt(nx, nz)
	if not y or water or math.abs(y - a.pos.Y) > speed * TICK * 2.5 + 1 then
		return false
	end
	a.pos = Vector3.new(nx, y, nz)
	a.facing = a.facing:Lerp(dir, 0.35)
	if a.facing.Magnitude > 0.01 then
		a.facing = a.facing.Unit
	end
	return true
end

local VEER = { math.rad(45), math.rad(-45), math.rad(90), math.rad(-90), math.rad(135), math.rad(-135) }
local CAMP_KEEP_OUT = 70 -- they don't wander into camp

local function step()
	local now = os.clock()
	refreshObstacleFilter()
	for _, a in animals do
		if a.dead then
			continue
		end
		local threat, d = nearestPlayer(a.pos)
		if threat and a.state ~= "Flee" then
			local sprinting = threat.AssemblyLinearVelocity.Magnitude > 18
			if d < a.kind.alert or (sprinting and d < a.kind.alert * 1.8) then
				flee(a, threat.Position)
			end
		end
		if a.state == "Flee" then
			if now > a.untilT then
				setState(a, "Graze")
				a.untilT = now + rng:NextNumber(3, 7)
			else
				-- Run away from whoever is nearest; hares zig-zag.
				if threat then
					local away = flat(a.pos - threat.Position)
					if away.Magnitude > 0.1 then
						local dir = away.Unit
						if a.kind.id == "Hare" then
							local zig = math.sin(now * 5) * 0.6
							dir = (dir + Vector3.new(-dir.Z, 0, dir.X) * zig).Unit
						end
						if not move(a, dir, a.kind.fleeSpeed) then
							-- Cornered by a tree, a slope or water: veer round it.
							for _, angle in VEER do
								local veer = CFrame.Angles(0, angle, 0):VectorToWorldSpace(dir)
								if move(a, veer, a.kind.fleeSpeed) then
									break
								end
							end
						end
					end
				end
			end
		elseif a.state == "Walk" then
			local goal = a.goal
			if not goal or now > a.untilT then
				setState(a, "Graze")
				a.untilT = now + rng:NextNumber(3, 8)
			else
				local to = flat(goal - a.pos)
				if to.Magnitude < 1.5 or not move(a, to.Unit, a.kind.walkSpeed) then
					setState(a, "Graze")
					a.untilT = now + rng:NextNumber(3, 8)
				end
			end
		else -- Graze
			if now > a.untilT then
				local angle = rng:NextNumber(0, math.pi * 2)
				local r = rng:NextNumber(8, 25)
				local goal = a.pos + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
				local fromCamp = flat(goal - mapInfo.campCenter)
				if fromCamp.Magnitude < CAMP_KEEP_OUT then
					-- Too close to the fire: wander off the other way.
					local out = flat(a.pos - mapInfo.campCenter)
					out = if out.Magnitude > 0.1 then out.Unit else Vector3.new(1, 0, 0)
					goal = a.pos + out * r
				end
				a.goal = goal
				a.untilT = now + 10
				setState(a, "Walk")
			end
		end
		place(a)
	end
end

local function kill(a: Animal, killer: Player)
	a.dead = true
	a.health = 0
	a.root:SetAttribute("Health", 0)
	setState(a, "Dead")
	local given = InventoryService.give(killer, "RawMeat", a.kind.meat)
	Stats.add(killer, "Hunted", 1)
	notify:FireClient(killer, {
		text = if given > 0
			then string.format("You brought down a %s. +%d Raw Meat. Cook it at the fire.", string.lower(a.kind.name), given)
			else string.format("You brought down a %s, but your pack is full.", string.lower(a.kind.name)),
		kind = "success",
	})
	task.delay(2.5, function()
		if animals[a.root] == a then
			remove(a)
		end
	end)
end

-- MonsterService passes on Attack requests that aren't for a monster.
function AnimalService.onAttack(player: Player, target: BasePart): boolean
	local a = animals[target]
	if not a or a.dead or Damage.isDown(player) then
		return false
	end
	local root = rootOf(player)
	if not root then
		return true
	end
	local items = InventoryService.get(player)
	local weapon = if items and (items.Spear or 0) > 0 then Items.byId.Spear else nil
	local interval = if weapon then M.SpearInterval else M.HandInterval
	local now = os.clock()
	if now - (lastHit[player] or 0) < interval * 0.9 then
		return true
	end
	if (flat(root.Position) - flat(a.pos)).Magnitude > M.PlayerReach + a.kind.radius then
		return true
	end
	lastHit[player] = now
	HeldItemService.acted(player, "Monster")
	a.health -= if weapon and weapon.damage then weapon.damage else M.HandDamage
	a.root:SetAttribute("Health", math.max(0, math.ceil(a.health)))
	Fx.emit("AnimalHit", a.pos + Vector3.new(0, 1.5, 0))
	if a.health <= 0 then
		kill(a, player)
	else
		flee(a, root.Position)
	end
	return true
end

local function onNightStarted()
	for _, a in animals do
		if not a.dead then
			remove(a)
		end
	end
end

function AnimalService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	notify = Remotes.get("Notify")
	local f = Instance.new("Folder")
	f.Name = "Animals"
	f.Parent = Workspace
	folder = f
end

function AnimalService.start()
	MonsterService.onOtherAttack(AnimalService.onAttack)
	DayNightService.NightStarted:Connect(onNightStarted)
	Players.PlayerRemoving:Connect(function(player)
		lastHit[player] = nil
	end)
	task.spawn(function()
		local spawnAccum = 0
		while true do
			task.wait(TICK)
			if DayNightService.isNight() then
				continue
			end
			step()
			spawnAccum += TICK
			if spawnAccum >= 6 then
				spawnAccum = 0
				local cap = math.min(MAX_BASE + #Players:GetPlayers(), MAX_CAP)
				if count() < cap then
					spawnAnimal()
				end
			end
		end
	end)
end

return AnimalService
