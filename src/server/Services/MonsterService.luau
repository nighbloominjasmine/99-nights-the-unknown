--!strict
-- MonsterService: every monster, fully server-controlled.
--
-- Each monster is one invisible anchored "MonsterRoot" part in
-- Workspace.Monsters. The server moves it at 10 Hz and publishes a handful of
-- attributes (Kind, State, Health, AttackAt...). Clients build and animate the
-- visible body themselves (MonsterModels), so a monster costs the network one
-- CFrame and the occasional attribute. Roots are anchored and never
-- simulated, so there is no network ownership for exploiters to take.
--
-- Decisions come from MonsterBrain (pure, tested). This file gathers what
-- each monster can perceive, carries out the brain's intent (moving around
-- trees, breaking walls, telegraphed attacks), handles traps and spikes,
-- player attacks, the nightly spawn director, daytime Watcher sightings, the
-- Mimic's false voices, the Forest King, THE STALKER and THE HUNT.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local MonsterBrain = require(Shared.MonsterBrain)
local MonsterTypes = require(Shared.MonsterTypes)
local Remotes = require(Shared.Remotes)
local Scaling = require(Shared.Scaling)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local Damage = require(script.Parent.Parent.Damage)
local Stats = require(script.Parent.Parent.Stats)
local Fx = require(script.Parent.Parent.Fx)

local BuildService = require(script.Parent.BuildService)
local DayNightService = require(script.Parent.DayNightService)
local InventoryService = require(script.Parent.InventoryService)
local HeldItemService = require(script.Parent.HeldItemService)
local MapBuilder = require(script.Parent.MapBuilder)
local NoiseService = require(script.Parent.NoiseService)
local Guard = require(script.Parent.Parent.Guard)
local Tags = require(script.Parent.Parent.Tags)
local Perf = require(script.Parent.Parent.Perf)

local M = Config.Monsters
local MonsterService = {}

type Attack = { kind: string, at: number, targetId: number?, ring: BasePart? }

type Monster = {
	id: number,
	kind: MonsterTypes.MonsterKind,
	brain: MonsterBrain.Brain,
	root: BasePart,
	role: string, -- night | day | stalker | hunter | summon
	pos: Vector3, -- ground position
	facing: Vector3,
	speed: number,
	health: number,
	maxHealth: number,
	damage: number,
	speedMult: number,
	forcedTarget: number?,
	stalk: boolean,
	watchOnly: boolean,
	attack: Attack?,
	lastAttack: number,
	trappedUntil: number,
	staggerUntil: number,
	lastStagger: number,
	slowUntil: number,
	hitLog: { [number]: number },
	hitTimes: { number },
	charge: { dir: Vector3, untilT: number, hit: { [number]: boolean } }?,
	leaving: boolean,
	despawnAt: number?,
	nextCall: number,
}

local monsters: { [BasePart]: Monster } = {}
local folder: Folder
local mapInfo: MapBuilder.MapInfo
local notify: RemoteEvent
local announce: RemoteEvent
local attackLimiter = RateLimiter.new(6)
local lastPlayerHit: { [Player]: number } = {}
local nextId = 0
local rng = Random.new()

local terrainParams = RaycastParams.new()
terrainParams.FilterType = Enum.RaycastFilterType.Include
terrainParams.FilterDescendantsInstances = { Workspace.Terrain }
terrainParams.IgnoreWater = false

local obstacleParams = RaycastParams.new()
obstacleParams.FilterType = Enum.RaycastFilterType.Exclude

------------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------------

local function say(text: string, kind: string)
	notify:FireAllClients({ text = text, kind = kind })
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function groundAt(x: number, z: number, nearY: number): (number?, boolean)
	local hit = Workspace:Raycast(Vector3.new(x, nearY + 30, z), Vector3.new(0, -90, 0), terrainParams)
	if not hit then
		return nil, false
	end
	return hit.Position.Y, hit.Material == Enum.Material.Water
end

local function night(): number
	return (Workspace:GetAttribute("Day") or 1) :: number
end

local function aggression(): number
	return (Workspace:GetAttribute("MonsterAggression") or 1) :: number
end

local function setAttr(inst: Instance, name: string, value: any)
	if inst:GetAttribute(name) ~= value then
		inst:SetAttribute(name, value)
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function compass(from: Vector3, to: Vector3): string
	local d = to - from
	local angle = math.deg(math.atan2(d.X, -d.Z)) % 360
	local names = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }
	return names[(math.floor((angle + 22.5) / 45) % 8) + 1]
end

-- A dark spot on the ground `minR..maxR` studs from `center`, away from players.
local function spawnPoint(center: Vector3, minR: number, maxR: number, avoidPlayers: number): Vector3?
	for _ = 1, 20 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(minR, maxR)
		local x, z = center.X + math.cos(a) * r, center.Z + math.sin(a) * r
		if math.abs(x) < 520 and math.abs(z) < 520 then
			local y, water = groundAt(x, z, center.Y)
			if y and not water then
				local p = Vector3.new(x, y, z)
				local ok = true
				for _, player in Players:GetPlayers() do
					local root = rootOf(player)
					if root and (flat(root.Position) - flat(p)).Magnitude < avoidPlayers then
						ok = false
					end
				end
				if ok then
					return p
				end
			end
		end
	end
	return nil
end

------------------------------------------------------------------------------
-- Spawning and removal
------------------------------------------------------------------------------

local function countKind(id: string): number
	local n = 0
	for _, m in monsters do
		if m.kind.id == id and not m.leaving then
			n += 1
		end
	end
	return n
end

local function total(): number
	local n = 0
	for _ in monsters do
		n += 1
	end
	return n
end

type SpawnOptions = {
	role: string?,
	scale: number?,
	healthMult: number?,
	speedMult: number?,
	forcedTarget: number?,
	stalk: boolean?,
	watchOnly: boolean?,
	displayName: string?,
}

local function spawn(kindId: string, position: Vector3, options: SpawnOptions?): Monster?
	local kind = MonsterTypes.byId[kindId]
	if not kind or (kindId ~= "King" and total() >= M.MaxAlive) then
		return nil
	end
	if kindId == "King" and countKind("King") > 0 then
		-- There is only ever one Forest King.
		return nil
	end
	local o: SpawnOptions = options or {}
	local stats = Scaling.monster(kind, night(), Config.Time.TotalNights, #Players:GetPlayers(), M, o.healthMult, o.speedMult)
	local maxHealth = stats.health

	nextId += 1
	local root = Instance.new("Part")
	root.Name = "MonsterRoot"
	root.Size = Vector3.new(1, 1, 1)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.CastShadow = false
	root.CFrame = CFrame.new(position)
	root:SetAttribute("Kind", kind.id)
	root:SetAttribute("DisplayName", o.displayName or kind.name)
	root:SetAttribute("Scale", o.scale or 1)
	root:SetAttribute("State", "Wander")
	root:SetAttribute("Health", math.ceil(maxHealth))
	root:SetAttribute("MaxHealth", math.ceil(maxHealth))
	root:SetAttribute("Revealed", not kind.lure)
	root:SetAttribute("AttackAt", 0)
	root:SetAttribute("AttackKind", "")
	if o.forcedTarget then
		root:SetAttribute("TargetUserId", o.forcedTarget)
	end
	root.Parent = folder

	local brain = MonsterBrain.new(kind :: any, os.clock())
	if kind.lure then
		brain.lurePoint = { x = position.X, z = position.Z }
	end
	local m: Monster = {
		id = nextId,
		kind = kind,
		brain = brain,
		root = root,
		role = o.role or "night",
		pos = position,
		facing = Vector3.new(0, 0, -1),
		speed = 0,
		health = maxHealth,
		maxHealth = maxHealth,
		damage = stats.damage,
		speedMult = stats.speedMult,
		forcedTarget = o.forcedTarget,
		stalk = o.stalk == true,
		watchOnly = o.watchOnly == true,
		attack = nil,
		lastAttack = 0,
		trappedUntil = 0,
		staggerUntil = 0,
		lastStagger = 0,
		slowUntil = 0,
		hitLog = {},
		hitTimes = {},
		charge = nil,
		leaving = false,
		despawnAt = nil,
		nextCall = os.clock() + rng:NextNumber(20, 45),
	}
	monsters[root] = m
	return m
end

local function clearAttack(m: Monster)
	if m.attack and m.attack.ring then
		m.attack.ring:Destroy()
	end
	m.attack = nil
	setAttr(m.root, "AttackAt", 0)
	setAttr(m.root, "AttackKind", "")
end

local function remove(m: Monster)
	clearAttack(m)
	monsters[m.root] = nil
	m.root:Destroy()
end

-- Fades out (clients play it) and disappears.
local function leave(m: Monster)
	if m.leaving then
		return
	end
	m.leaving = true
	clearAttack(m)
	setAttr(m.root, "State", "Leaving")
	task.delay(2, function()
		if monsters[m.root] == m then
			remove(m)
		end
	end)
end

local function kill(m: Monster, killer: Player?)
	if m.leaving then
		return
	end
	m.leaving = true
	clearAttack(m)
	setAttr(m.root, "Health", 0)
	setAttr(m.root, "State", "Dying")
	local name = (m.root:GetAttribute("DisplayName") or m.kind.name) :: string
	if m.kind.id == "King" then
		announce:FireAllClients({
			title = "THE FOREST KING HAS FALLEN",
			subtitle = "The trees go still. For the first time, the forest is afraid of you.",
			style = "dawn",
		})
		for _, player in Players:GetPlayers() do
			InventoryService.give(player, "KingsHeart", 1)
			Stats.add(player, "KingsSlain")
		end
		if killer then
			Stats.add(killer, "Kills")
		end
		Workspace:SetAttribute("KingsSlain", ((Workspace:GetAttribute("KingsSlain") or 0) :: number) + 1)
	else
		say(string.format("%s brought down %s.", if killer then killer.DisplayName else "Someone", name), "success")
		if killer then
			Stats.add(killer, "Kills")
			Stats.add(killer, "Kills_" .. m.kind.id)
		end
	end
	task.delay(2.5, function()
		if monsters[m.root] == m then
			remove(m)
		end
	end)
end

local function damageMonster(m: Monster, amount: number, attacker: Player?)
	if m.leaving then
		return
	end
	local now = os.clock()
	if now < m.staggerUntil then
		amount *= 2 -- staggered: everyone pile in
	end
	m.health -= amount
	setAttr(m.root, "Health", math.max(0, math.ceil(m.health)))
	if attacker then
		Fx.emit("MonsterHit", m.pos + Vector3.new(0, 3 * ((m.root:GetAttribute("Scale") or 1) :: number), 0))
		local root = rootOf(attacker)
		-- Being hurt makes it turn on the attacker.
		if root then
			m.brain.lastSeen = { id = attacker.UserId, x = root.Position.X, z = root.Position.Z, t = now }
		end
		if m.kind.lure then
			m.brain.revealedUntil = now + 25
		end
		-- The King staggers when several players hit it close together.
		if m.kind.id == "King" then
			m.hitLog[attacker.UserId] = now
			table.insert(m.hitTimes, now)
			while #m.hitTimes > 0 and now - m.hitTimes[1] > M.KingStaggerWindow do
				table.remove(m.hitTimes, 1)
			end
			local recentPlayers = 0
			for _, t in m.hitLog do
				if now - t <= M.KingStaggerWindow then
					recentPlayers += 1
				end
			end
			-- Teamwork staggers it. Alone, a relentless flurry does too.
			local solo = #Players:GetPlayers() == 1
			local staggered = recentPlayers >= M.KingStaggerPlayers or (solo and #m.hitTimes >= M.KingStaggerSoloHits)
			if staggered and now - m.lastStagger > 12 then
				m.lastStagger = now
				m.staggerUntil = now + 4
				clearAttack(m)
				say("The Forest King staggers! Hit it now!", "event")
				Fx.emit("Stagger", m.pos + Vector3.new(0, 10, 0))
			end
		end
	end
	if m.health <= 0 then
		kill(m, attacker)
	end
end

------------------------------------------------------------------------------
-- Perception
------------------------------------------------------------------------------

type PlayerInfo = { player: Player, root: BasePart, obs: MonsterBrain.PlayerObs, look: Vector3 }

local function lightAt(position: Vector3, heat: { MonsterBrain.Heat }): boolean
	for _, h in heat do
		if (Vector3.new(h.x, position.Y, h.z) - position).Magnitude <= h.radius then
			return true
		end
	end
	for _, light in Tags.get("ArtificialLight") do
		if light:IsA("Light") and light.Enabled then
			local holder = light.Parent
			if holder and holder:IsA("BasePart") and (holder.Position - position).Magnitude <= (light :: PointLight).Range * 0.7 then
				return true
			end
		end
	end
	return false
end

local function collectHeat(): { MonsterBrain.Heat }
	local heat: { MonsterBrain.Heat } = {}
	for _, source in Tags.get("HeatSource") do
		if source:IsA("BasePart") then
			table.insert(heat, { x = source.Position.X, z = source.Position.Z, radius = (source:GetAttribute("Radius") or 20) :: number })
		end
	end
	return heat
end

local function collectPlayers(heat: { MonsterBrain.Heat }): { PlayerInfo }
	local list: { PlayerInfo } = {}
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		-- The downed are left alone: monsters go after whoever is still standing.
		if root and not Damage.isDown(player) and player:GetAttribute("Rescued") ~= true then
			local head = (root.Parent :: Instance):FindFirstChild("Head") :: BasePart?
			table.insert(list, {
				player = player,
				root = root,
				look = if head then head.CFrame.LookVector else root.CFrame.LookVector,
				obs = {
					id = player.UserId,
					x = root.Position.X,
					z = root.Position.Z,
					inLight = lightAt(root.Position, heat),
					flashlight = player:GetAttribute("Flashlight") == true,
					shiningAt = false,
					sprinting = player:GetAttribute("Sprinting") == true,
					groupSize = 1,
					isolated = true,
				},
			})
		end
	end
	for _, a in list do
		for _, b in list do
			if a ~= b then
				local d = (flat(a.root.Position) - flat(b.root.Position)).Magnitude
				if d <= 20 then
					a.obs.groupSize += 1
				end
				if d <= 35 then
					a.obs.isolated = false
				end
			end
		end
	end
	return list
end

------------------------------------------------------------------------------
-- Movement
------------------------------------------------------------------------------

local function structureOf(part: Instance): Model?
	local structures = BuildService.folder()
	local model = part:FindFirstAncestorOfClass("Model")
	while model and model.Parent ~= structures do
		model = model:FindFirstAncestorOfClass("Model")
	end
	return model
end

-- Tries the straight line, then fans out to get around trees and rocks.
-- Returns the direction to move in, or a structure that blocks the way.
local function steer(m: Monster, desired: Vector3): (Vector3?, Model?)
	local origin = m.pos + Vector3.new(0, 2.5, 0)
	local look = 4 + m.kind.radius
	local blockedBy: Model? = nil
	for _, angle in { 0, 35, -35, 70, -70, 110, -110 } do
		local dir = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(desired)
		local hit = Workspace:Raycast(origin, dir * look, obstacleParams)
		if not hit or not hit.Instance.CanCollide then
			return dir, nil
		end
		local structure = structureOf(hit.Instance)
		if structure and angle == 0 then
			if m.kind.climbs then
				return dir, nil -- scrambles over walls
			end
			blockedBy = structure
		end
		if m.kind.id == "King" and not structure then
			return dir, nil -- the King walks through the undergrowth
		end
	end
	return nil, blockedBy
end

local function moveTowards(m: Monster, target: Vector3, speed: number, dt: number): Model?
	local offset = flat(target - m.pos)
	if offset.Magnitude < 0.5 or speed <= 0 then
		m.speed = 0
		return nil
	end
	local desired = offset.Unit
	local dir, blocker = steer(m, desired)
	if not dir then
		m.speed = 0
		return blocker
	end
	local step = math.min(offset.Magnitude, speed * dt)
	local next = m.pos + dir * step
	local y, water = groundAt(next.X, next.Z, m.pos.Y)
	if not y or water then
		m.speed = 0
		return nil
	end
	m.pos = Vector3.new(next.X, y, next.Z)
	m.facing = m.facing:Lerp(dir, math.clamp(dt * 8, 0, 1))
	m.speed = step / dt
	return nil
end

------------------------------------------------------------------------------
-- Attacks
------------------------------------------------------------------------------

local function playerById(id: number?): Player?
	return if id then Players:GetPlayerByUserId(id) else nil
end

local function hurt(player: Player, amount: number)
	if not Damage.isDown(player) then
		Damage.apply(player, amount, "monster")
	end
end

local function slamRing(position: Vector3, radius: number): BasePart
	local ring = Instance.new("Part")
	ring.Name = "SlamWarning"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(255, 40, 30)
	ring.Transparency = 0.6
	ring.Size = Vector3.new(0.3, radius * 2, radius * 2)
	ring.CFrame = CFrame.new(position + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = folder
	return ring
end

local function startAttack(m: Monster, kind: string, targetId: number?)
	local now = os.clock()
	local windup = m.kind.windup
	local ring: BasePart? = nil
	if kind == "Slam" then
		windup = 1.4
		ring = slamRing(m.pos, M.KingSlamRadius)
	elseif kind == "Summon" then
		windup = 1.2
	elseif kind == "Charge" then
		windup = 0.8
	end
	m.attack = { kind = kind, at = now + windup, targetId = targetId, ring = ring }
	setAttr(m.root, "AttackKind", kind)
	setAttr(m.root, "AttackAt", Workspace:GetServerTimeNow() + windup)
	setAttr(m.root, "State", "Windup")
end

local function resolveAttack(m: Monster, infos: { PlayerInfo })
	local attack = m.attack :: Attack
	clearAttack(m)
	m.lastAttack = os.clock()
	NoiseService.emit(m.pos, 0.8)
	if attack.kind == "Hit" then
		local target = playerById(attack.targetId)
		local root = target and rootOf(target)
		-- Fair: the hit only lands if you're still in reach when the windup ends.
		if target and root and (flat(root.Position) - flat(m.pos)).Magnitude <= m.kind.attackRange + m.kind.radius + 1.5 then
			hurt(target, m.damage)
			if m.kind.lure then
				m.brain.revealedUntil = os.clock() + 25
			end
		end
	elseif attack.kind == "Slam" then
		Fx.emit("Slam", m.pos, { r = M.KingSlamRadius })
		for _, info in infos do
			if (flat(info.root.Position) - flat(m.pos)).Magnitude <= M.KingSlamRadius then
				hurt(info.player, m.damage * 1.4)
			end
		end
	elseif attack.kind == "Summon" then
		for _ = 1, 2 do
			local p = spawnPoint(m.pos, 8, 16, 0)
			if p then
				spawn("Crawler", p, { role = "summon" })
			end
		end
		say("The Forest King calls its children up from the roots.", "danger")
	elseif attack.kind == "Charge" then
		local target = playerById(attack.targetId)
		local root = target and rootOf(target)
		local dir = if root then flat(root.Position - m.pos) else m.facing
		if dir.Magnitude > 0.1 then
			m.charge = { dir = dir.Unit, untilT = os.clock() + 1.2, hit = {} }
			setAttr(m.root, "State", "Charge")
		end
	end
end

------------------------------------------------------------------------------
-- Traps and spikes
------------------------------------------------------------------------------

local function checkDefences(m: Monster, now: number)
	if m.kind.id == "King" then
		-- Too big for traps; it simply crushes them.
		for _, trap in Tags.get("BearTrap") do
			if trap:IsA("Model") and trap.Parent and (flat(trap:GetPivot().Position) - flat(m.pos)).Magnitude < m.kind.radius then
				BuildService.damageStructure(trap, 1000)
			end
		end
		return
	end
	for _, trap in Tags.get("BearTrap") do
		if trap:IsA("Model") and trap:GetAttribute("Armed") == true then
			if (flat(trap:GetPivot().Position) - flat(m.pos)).Magnitude <= 2.5 + m.kind.radius * 0.5 then
				BuildService.springTrap(trap)
				m.trappedUntil = now + M.TrapSeconds
				clearAttack(m)
				damageMonster(m, M.TrapDamage, nil)
				say(string.format("A bear trap snapped shut on %s!", (m.root:GetAttribute("DisplayName") or m.kind.name) :: string), "success")
				return
			end
		end
	end
	for _, fence in Tags.get("SpikeFence") do
		if fence:IsA("Model") then
			local cf = fence:GetPivot()
			local localPos = cf:PointToObjectSpace(m.pos)
			if math.abs(localPos.X) <= 5.5 and math.abs(localPos.Z) <= 2 + m.kind.radius then
				m.slowUntil = now + 0.5
				damageMonster(m, M.SpikeDamagePerSecond * M.TickRate, nil)
				return
			end
		end
	end
end

------------------------------------------------------------------------------
-- The main loop
------------------------------------------------------------------------------

local function stepMonster(m: Monster, infos: { PlayerInfo }, heat: { MonsterBrain.Heat }, noises: { NoiseService.Noise }, dt: number)
	local now = os.clock()
	-- Ambushes (the ending's waves at dawn, a lure's trap) are sent by the
	-- forest: they hunt as at night even in daylight. Otherwise a Watcher sent
	-- at the landing pad by day would only stand and watch.
	local isNight = DayNightService.isNight() or m.role == "ambush"

	-- Day watchers vanish once far from everyone or after their time is up.
	if m.despawnAt and now >= m.despawnAt then
		leave(m)
		return
	end

	checkDefences(m, now)
	if m.leaving then
		return
	end
	if now < m.trappedUntil then
		setAttr(m.root, "State", "Trapped")
		m.speed = 0
		return
	end
	if now < m.staggerUntil then
		setAttr(m.root, "State", "Stagger")
		m.speed = 0
		return
	end

	-- A charge in progress: barrel forward and trample.
	if m.charge then
		local c = m.charge
		if now >= c.untilT then
			m.charge = nil
		else
			moveTowards(m, m.pos + c.dir * 10, m.kind.chaseSpeed * 3.2, dt)
			for _, info in infos do
				if not c.hit[info.obs.id] and (flat(info.root.Position) - flat(m.pos)).Magnitude <= m.kind.radius + 3 then
					c.hit[info.obs.id] = true
					hurt(info.player, m.damage * 1.2)
				end
			end
			return
		end
	end

	-- Wind-ups resolve on time no matter what the brain thinks now.
	if m.attack then
		if now >= m.attack.at then
			resolveAttack(m, infos)
		end
		return
	end

	-- Flashlight beams in its face.
	local observations: { MonsterBrain.PlayerObs } = {}
	for _, info in infos do
		local obs = table.clone(info.obs)
		local toMonster = m.pos - info.root.Position
		obs.shiningAt = obs.flashlight and toMonster.Magnitude < 45 and info.look:Dot(toMonster.Unit) > 0.9
		table.insert(observations, obs)
	end

	local intent = MonsterBrain.step(m.brain, {
		now = now,
		night = night(),
		isNight = isNight,
		aggression = aggression(),
		fog = Workspace:GetAttribute("ActiveEvent") == "THE_FOG",
		self = { x = m.pos.X, z = m.pos.Z },
		players = observations,
		noises = noises,
		heat = heat,
		forcedTarget = m.forcedTarget,
		stalk = m.stalk,
		watchOnly = m.watchOnly,
		rng = function()
			return rng:NextNumber()
		end,
	})

	setAttr(m.root, "Revealed", not m.kind.lure or now < m.brain.revealedUntil)

	if intent.mode == "Attack" then
		if intent.faceTo then
			local f = Vector3.new(intent.faceTo.x - m.pos.X, 0, intent.faceTo.z - m.pos.Z)
			if f.Magnitude > 0.1 then
				m.facing = f.Unit
			end
		end
		m.speed = 0
		if now - m.lastAttack >= m.kind.attackCooldown then
			startAttack(m, intent.attackKind or "Hit", intent.targetId)
		else
			setAttr(m.root, "State", "Chase")
		end
		return
	end

	setAttr(m.root, "State", intent.mode)
	setAttr(m.root, "TargetUserId", intent.targetId or 0)
	if intent.faceTo and not intent.moveTo then
		local f = Vector3.new(intent.faceTo.x - m.pos.X, 0, intent.faceTo.z - m.pos.Z)
		if f.Magnitude > 0.1 then
			m.facing = m.facing:Lerp(f.Unit, math.clamp(dt * 4, 0, 1))
		end
	end
	if intent.moveTo then
		local speed = intent.speed * m.speedMult * (if aggression() >= 1.5 then 1.2 else 1)
		if now < m.slowUntil then
			speed *= 0.5
		end
		local blocker = moveTowards(m, Vector3.new(intent.moveTo.x, m.pos.Y, intent.moveTo.z), speed, dt)
		-- A wall in the way of something it wants: tear it down.
		if blocker and now - m.lastAttack >= m.kind.attackCooldown then
			m.lastAttack = now
			BuildService.damageStructure(blocker, M.StructureDamage * (if m.kind.id == "King" then 3 else 1))
			NoiseService.emit(m.pos, 1.2)
			setAttr(m.root, "State", "Smash")
		end
	else
		m.speed = 0
	end

	-- Day watchers that fled far enough simply fade away.
	if m.role == "day" and intent.mode == "Flee" and not m.despawnAt then
		m.despawnAt = now + 4
	end
end

local function tick(dt: number)
	if next(monsters) == nil then
		return
	end
	local heat = collectHeat()
	local infos = collectPlayers(heat)
	local noises = NoiseService.recent()
	-- Monsters never collide with each other's rays, nor with characters.
	local ignore: { Instance } = { folder, Workspace.Terrain }
	for _, info in infos do
		table.insert(ignore, info.root.Parent :: Instance)
	end
	local survivors = Workspace:FindFirstChild("Survivors")
	if survivors then
		table.insert(ignore, survivors)
	end
	obstacleParams.FilterDescendantsInstances = ignore

	for _, m in monsters do
		if not m.leaving then
			local ok, err = pcall(stepMonster, m, infos, heat, noises, dt)
			if not ok then
				warn("[MonsterService] " .. m.kind.id .. ": " .. tostring(err))
			end
		end
		if monsters[m.root] then
			-- Only write (and replicate) when it moved or turned.
			local cf = m.root.CFrame
			if (cf.Position - m.pos).Magnitude > 0.05 or cf.LookVector:Dot(flat(m.facing).Unit) < 0.9995 then
				m.root.CFrame = CFrame.lookAt(m.pos, m.pos + Vector3.new(m.facing.X, 0, m.facing.Z + 1e-4))
			end
			setAttr(m.root, "Speed", math.floor(m.speed * 2 + 0.5) / 2)
		end
	end
end

------------------------------------------------------------------------------
-- Player attacks
------------------------------------------------------------------------------

-- Attacks on things that aren't monsters (AnimalService's deer and hares).
local otherAttack: ((Player, BasePart) -> boolean)? = nil

local function onPlayerAttack(player: Player, target: unknown)
	if typeof(target) ~= "Instance" or not target:IsA("BasePart") or not attackLimiter:allow(player) or Damage.isDown(player) then
		return
	end
	local m = monsters[target]
	if not m then
		local other = otherAttack
		if other then
			other(player, target)
		end
		return
	end
	local root = rootOf(player)
	if not root or m.leaving then
		return
	end
	if m.kind.lure and m.root:GetAttribute("Revealed") ~= true then
		return -- can't hit what isn't there (yet)
	end
	local items = InventoryService.get(player)
	local weapon = if items and (items.Spear or 0) > 0 then Items.byId.Spear else nil
	local interval = if weapon then M.SpearInterval else M.HandInterval
	local now = os.clock()
	if now - (lastPlayerHit[player] or 0) < interval * 0.9 then
		return
	end
	if (flat(root.Position) - flat(m.pos)).Magnitude > M.PlayerReach + m.kind.radius then
		return
	end
	lastPlayerHit[player] = now
	HeldItemService.acted(player, "Monster")
	NoiseService.emit(root.Position, 0.8)
	damageMonster(m, if weapon and weapon.damage then weapon.damage else M.HandDamage, player)
end

------------------------------------------------------------------------------
-- Night director, day sightings, Mimic voices, events
------------------------------------------------------------------------------

local function randomPlayer(): Player?
	local list: { Player } = {}
	for _, p in Players:GetPlayers() do
		if rootOf(p) then
			table.insert(list, p)
		end
	end
	return if #list > 0 then list[rng:NextInteger(1, #list)] else nil
end

local function spawnNear(kindId: string, minR: number, maxR: number, options: SpawnOptions?): Monster?
	local p = spawnPoint(mapInfo.campCenter, minR, maxR, M.MinSpawnDistanceFromPlayers)
	return if p then spawn(kindId, p, options) else nil
end

local function onNightStarted(n: number)
	task.wait(3) -- let the EventDirector publish tonight's event first
	local event = Workspace:GetAttribute("ActiveEvent")
	local bloodMoon = event == "BLOOD_MOON"
	local players = #Players:GetPlayers()

	local watchers = if n >= M.WatcherHuntsFrom then 1 + n // 25 else 1
	local crawlers = if n >= M.CrawlersFrom then 1 + (n - M.CrawlersFrom) // 12 else 0
	local mimics = if n >= M.MimicFrom and rng:NextNumber() < 0.65 then (if n >= 70 then 2 else 1) else 0
	crawlers += math.max(0, players - 1) // 2
	if n == 10 then
		crawlers = math.max(crawlers, 2) -- the first major encounter
	end
	if bloodMoon then
		watchers = math.ceil(watchers * 1.5)
		crawlers = math.ceil(crawlers * 1.5)
	end
	if n == 70 then
		watchers += 1
		crawlers += 2
		mimics = math.max(mimics, 1)
	end
	local watchOnly = n < M.WatcherHuntsFrom

	for _ = 1, watchers do
		spawnNear("Watcher", 160, 300, { watchOnly = watchOnly })
	end
	for _ = 1, crawlers do
		spawnNear("Crawler", 180, 320, nil)
	end
	for _ = 1, mimics do
		spawnNear("Mimic", 110, 230, nil)
	end
	if table.find(M.KingNights, n) then
		local king = spawnNear("King", 120, 160, nil)
		if king then
			king.brain.point = { x = mapInfo.campCenter.X, z = mapInfo.campCenter.Z }
			king.brain.mode = "Investigate"
			king.brain.modeUntil = os.clock() + 120
			announce:FireAllClients({
				title = "THE FOREST KING",
				subtitle = "The ground shakes. Fight together, or don't fight at all.",
				style = "event",
			})
		end
	end
	if n == 10 then
		say("Something has been circling the camp all evening. Tonight it comes closer.", "danger")
	end
end

local function onNightEnded()
	for _, m in monsters do
		if m.kind.id == "King" and not m.leaving then
			say("The Forest King sinks back into the roots. It will be back.", "omen")
		end
		leave(m)
	end
end

local function daySighting(day: number)
	if day < 2 or rng:NextNumber() > M.DaySightingChance then
		return
	end
	task.wait(rng:NextNumber(40, Config.Time.DayLength * 0.6))
	if DayNightService.isNight() then
		return
	end
	local player = randomPlayer()
	local root = player and rootOf(player)
	if not root then
		return
	end
	local p = spawnPoint(root.Position, 85, 110, 70)
	local m = p and spawn("Watcher", p, { role = "day" })
	if m then
		m.despawnAt = os.clock() + 75
	end
end

-- The Mimic's false voices. They use exactly the same words as real lost
-- survivors. The tell is when: real ones are gone by nightfall.
local function mimicCalls()
	local now = os.clock()
	for _, m in monsters do
		if m.kind.lure and not m.leaving and now >= m.nextCall and now >= m.brain.revealedUntil then
			m.nextCall = now + rng:NextNumber(M.MimicCallMin, M.MimicCallMax)
			local names = Config.Survivors.Names
			local survivors = Workspace:FindFirstChild("Survivors")
			if survivors and #survivors:GetChildren() > 0 and rng:NextNumber() < 0.6 then
				local list = survivors:GetChildren()
				local name = list[rng:NextInteger(1, #list)].Name
				if name ~= "The Visitor" then
					names = { name }
				end
			end
			local name = names[rng:NextInteger(1, #names)]
			local distance = math.floor((m.pos - mapInfo.campCenter).Magnitude / 10) * 10
			say(string.format("%s is calling for help from the %s, about %dm from camp.", name, compass(mapInfo.campCenter, m.pos), distance), "omen")
		end
	end
end

local stalker: Monster? = nil
local hunter: Monster? = nil

function MonsterService.startStalker()
	local player = randomPlayer()
	local root = player and rootOf(player)
	if not player or not root then
		return
	end
	local p = spawnPoint(root.Position, 80, 110, 60)
	if not p then
		return
	end
	stalker = spawn("Watcher", p, { role = "stalker", forcedTarget = player.UserId, stalk = true, displayName = "The Stalker" })
	notify:FireClient(player, { text = "You feel watched. Don't run.", kind = "omen" })
end

function MonsterService.stopStalker()
	if stalker and monsters[stalker.root] == stalker then
		leave(stalker)
	end
	stalker = nil
end

function MonsterService.startHunt(): string?
	local player = randomPlayer()
	local root = player and rootOf(player)
	if not player or not root then
		return nil
	end
	local p = spawnPoint(root.Position, 140, 200, 100)
	if not p then
		return nil
	end
	hunter = spawn("Watcher", p, {
		role = "hunter",
		forcedTarget = player.UserId,
		scale = 1.35,
		healthMult = 1.8,
		speedMult = 1.12,
		displayName = "The Hunter",
	})
	notify:FireClient(player, { text = "It has chosen you. Stay with the others.", kind = "danger" })
	return player.DisplayName
end

function MonsterService.stopHunt()
	if hunter and monsters[hunter.root] == hunter then
		leave(hunter)
	end
	hunter = nil
end

-- THE SILENCE: something walks straight for the camp.
function MonsterService.silenceApproach()
	local m = spawnNear("Watcher", 220, 280, { watchOnly = night() < M.WatcherHuntsFrom })
	if m then
		m.brain.point = { x = mapInfo.campCenter.X, z = mapInfo.campCenter.Z + 40 }
		m.brain.mode = "Investigate"
		m.brain.modeUntil = os.clock() + 90
	end
end

-- Something comes for a spot on the map (the ending's landing pad, the end
-- of a lure). Spawns `kindId` minR..maxR studs from `center`, out of
-- everyone's sight, and sends it to `goal`. Returns false if it couldn't
-- (no room, or too many monsters alive already).
function MonsterService.ambush(kindId: string, center: Vector3, minR: number, maxR: number, goal: Vector3?, displayName: string?): boolean
	local p = spawnPoint(center, minR, maxR, math.min(minR * 0.8, M.MinSpawnDistanceFromPlayers))
	local m = p and spawn(kindId, p, { role = "ambush", displayName = displayName })
	if not m then
		return false
	end
	if goal then
		m.brain.point = { x = goal.X, z = goal.Z }
		m.brain.mode = "Investigate"
		m.brain.modeUntil = os.clock() + 60
	end
	return true
end

-- Lets another service handle Attack requests aimed at its own targets
-- (the request is already rate limited and the attacker isn't downed).
function MonsterService.onOtherAttack(handler: (Player, BasePart) -> boolean)
	otherAttack = handler
end

-- Every monster fades away (the helicopter has gone; the forest is quiet).
function MonsterService.clearAll()
	for _, m in monsters do
		leave(m)
	end
end

-- Studio testing: spawn a monster near the first player.
function MonsterService.debugSpawn(kindId: string)
	local player = randomPlayer()
	local root = player and rootOf(player)
	local p = root and spawnPoint(root.Position, 30, 45, 0)
	if p then
		spawn(kindId, p, nil)
	end
end

function MonsterService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	notify = Remotes.get("Notify")
	announce = Remotes.get("Announce")
	folder = Instance.new("Folder")
	folder.Name = "Monsters"
	folder.Parent = Workspace
	Guard.connect("Attack", 15, onPlayerAttack)
end

function MonsterService.start()
	DayNightService.NightStarted:Connect(onNightStarted)
	DayNightService.NightEnded:Connect(onNightEnded)
	DayNightService.DayStarted:Connect(daySighting)
	Players.PlayerRemoving:Connect(function(player)
		lastPlayerHit[player] = nil
		attackLimiter:forget(player)
	end)

	local profiledTick = Perf.wrap("MonsterService.tick", tick)
	task.spawn(function()
		local last = os.clock()
		local callAccum = 0
		while true do
			task.wait(M.TickRate)
			local now = os.clock()
			local dt = math.min(now - last, 0.5)
			last = now
			profiledTick(dt)
			callAccum += dt
			if callAccum >= 1 then
				callAccum = 0
				if DayNightService.isNight() then
					mimicCalls()
				end
			end
		end
	end)
end

return MonsterService
