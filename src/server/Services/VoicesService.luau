--!strict
-- VoicesService: the night event THE VOICES.
--
-- "Whatever you do, never follow the voices." Tonight they come with a
-- light. A pale wisp appears at the edge of the dark near one player, and
-- only that player hears it (in a teammate's voice). If they walk to it, it
-- drifts away from camp, always a little ahead. Follow it far enough and it
-- stops, and one of two things is waiting:
--   * a stash (it was M., or someone like her, leaving you something), or
--   * an ambush (it was never anyone).
-- Later nights make the second more likely. Lose interest and it fades.
--
-- Everything is decided here: who it picks, where it goes, what's waiting.
-- The wisp is a server part tagged "LureWisp" with the attribute
-- TargetUserId; clients add the whispers for the one it is calling.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Progression = require(Shared.Progression)
local Remotes = require(Shared.Remotes)

local InventoryService = require(script.Parent.InventoryService)
local MapBuilder = require(script.Parent.MapBuilder)
local MonsterService = require(script.Parent.MonsterService)
local ProgressionService = require(script.Parent.ProgressionService)
local SurvivalService = require(script.Parent.SurvivalService)
local Fx = require(script.Parent.Parent.Fx)
local Stats = require(script.Parent.Parent.Stats)

local VoicesService = {}

local V = {
	FirstAfter = 15, -- seconds into the night
	Every = { 70, 110 }, -- between lures
	SpawnDistance = { 26, 36 },
	Notice = 16, -- come this close and it starts to lead you
	LeadAhead = 15, -- it keeps about this far in front
	Speed = 12, -- studs/s: a little slower than walking
	PathLength = { 120, 190 }, -- how far it leads you before it stops
	GiveUpDistance = 55, -- fall this far behind for...
	GiveUpAfter = 6, -- ...this long, and it fades
	WaitLimit = 40, -- nobody comes at all: it fades
	ArriveRadius = 12, -- be this close when it stops
	AmbushEarly = 0.35, -- chance it was a trap, night 1...
	AmbushLate = 0.75, -- ...rising to this by night 99
	Shock = 20, -- sanity lost when it turns out to be a trap
}

local mapInfo: MapBuilder.MapInfo
local notify: RemoteEvent
local running = false
local generation = 0 -- bumped by start/stop, so an old loop can't keep going
local current: Part? = nil
local rng = Random.new()

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or player:GetAttribute("Downed") == true then
		return nil
	end
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function groundY(x: number, z: number): (number?, boolean)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), params)
	if not hit then
		return nil, false
	end
	return hit.Position.Y, hit.Material == Enum.Material.Water
end

local function makeWisp(position: Vector3, target: Player): Part
	local wisp = Instance.new("Part")
	wisp.Name = "LureWisp"
	wisp.Shape = Enum.PartType.Ball
	wisp.Size = Vector3.new(1.1, 1.1, 1.1)
	wisp.Color = Color3.fromRGB(190, 220, 255)
	wisp.Material = Enum.Material.Neon
	wisp.Transparency = 0.15
	wisp.Anchored = true
	wisp.CanCollide = false
	wisp.CanQuery = false
	wisp.CanTouch = false
	wisp.CastShadow = false
	wisp.CFrame = CFrame.new(position)
	wisp:SetAttribute("TargetUserId", target.UserId)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(170, 205, 255)
	light.Range = 16
	light.Brightness = 2.2
	light.Parent = wisp
	local motes = Instance.new("ParticleEmitter")
	motes.Color = ColorSequence.new(Color3.fromRGB(200, 225, 255))
	motes.LightEmission = 1
	motes.Transparency = NumberSequence.new(0.2, 1)
	motes.Size = NumberSequence.new(0.35, 0)
	motes.Lifetime = NumberRange.new(1, 2)
	motes.Rate = 14
	motes.Speed = NumberRange.new(0.3, 1)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Parent = wisp
	local glow = Instance.new("BillboardGui")
	glow.Size = UDim2.fromScale(4, 4)
	glow.LightInfluence = 0
	glow.MaxDistance = 260
	glow.Parent = wisp
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromScale(0.5, 0.5)
	dot.BackgroundColor3 = Color3.fromRGB(200, 225, 255)
	dot.BackgroundTransparency = 0.55
	dot.Parent = glow
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(1, 0)
	round.Parent = dot
	wisp:AddTag("LureWisp")
	wisp.Parent = Workspace
	return wisp
end

local function fade(wisp: Part)
	wisp:SetAttribute("Fading", true)
	task.delay(1.5, function()
		wisp:Destroy()
	end)
end

-- Players far enough from the fire to be worth calling.
local function pickTarget(): Player?
	local candidates: { Player } = {}
	local center = mapInfo.campCenter
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root and player:GetAttribute("Rescued") ~= true then
			-- Anyone can be called, but those at the edge of camp hear it first.
			local d = (flat(root.Position) - flat(center)).Magnitude
			table.insert(candidates, player)
			if d > 30 then
				table.insert(candidates, player)
			end
		end
	end
	return if #candidates > 0 then candidates[rng:NextInteger(1, #candidates)] else nil
end

-- One step along the path: away from camp, wandering, around water and the
-- map edge.
local function nextHeading(heading: Vector3, at: Vector3): Vector3
	local away = flat(at - mapInfo.campCenter)
	away = if away.Magnitude > 1 then away.Unit else heading
	for _ = 1, 8 do
		local turn = rng:NextNumber(-0.5, 0.5)
		local h = (heading * 0.7 + away * 0.3)
		local dir = Vector3.new(h.X * math.cos(turn) - h.Z * math.sin(turn), 0, h.X * math.sin(turn) + h.Z * math.cos(turn))
		if dir.Magnitude < 0.01 then
			continue
		end
		dir = dir.Unit
		local probe = at + dir * 12
		local _, water = groundY(probe.X, probe.Z)
		if math.abs(probe.X) < 480 and math.abs(probe.Z) < 480 and not water then
			return dir
		end
		heading = -heading
	end
	return heading
end

local function resolve(player: Player, point: Vector3, night: number)
	local progress = math.clamp((night - 1) / math.max(1, Config.Time.TotalNights - 1), 0, 1)
	local ambushChance = V.AmbushEarly + (V.AmbushLate - V.AmbushEarly) * progress
	Stats.add(player, "LuresFollowed", 1)
	ProgressionService.reward(player, Progression.Rewards.LureFollowed, "You followed the voices")
	if rng:NextNumber() < ambushChance then
		SurvivalService.shock(player, V.Shock)
		Fx.emitTo(player, "LureSprung", point)
		local spawned = 0
		local kinds = if night >= 30 and rng:NextNumber() < 0.4 then { "Mimic", "Crawler" } else { "Crawler", "Crawler" }
		for _, kind in kinds do
			if MonsterService.ambush(kind, point, 16, 28, point) then
				spawned += 1
			end
		end
		notify:FireClient(player, {
			text = if spawned > 0 then "It was never anyone. RUN." else "The light goes out. Something laughs in your own voice.",
			kind = "danger",
		})
	else
		local given = {}
		local loot = { { "Battery", 1 }, { "CannedFood", 1 }, if rng:NextNumber() < 0.5 then { "Pills", 1 } else { "Bandage", 2 } }
		for _, entry in loot do
			local id, amount = entry[1] :: string, entry[2] :: number
			if InventoryService.give(player, id, amount) > 0 then
				table.insert(given, id)
			end
		end
		notify:FireClient(player, {
			text = if #given > 0
				then "The light sinks into a hollow log. Someone left supplies here, a long time ago."
				else "The light sinks into a hollow log. There were supplies, but your pack is full.",
			kind = "clue",
		})
	end
end

local function lure(night: number)
	local player = pickTarget()
	local root = player and rootOf(player)
	if not player or not root then
		return
	end
	local away = flat(root.Position - mapInfo.campCenter)
	local heading = if away.Magnitude > 1 then away.Unit else Vector3.new(1, 0, 0)
	local side = Vector3.new(-heading.Z, 0, heading.X) * rng:NextNumber(-0.8, 0.8)
	local spot = flat(root.Position) + (heading + side).Unit * rng:NextNumber(V.SpawnDistance[1], V.SpawnDistance[2])
	local y = groundY(spot.X, spot.Z)
	if not y then
		return
	end
	local pos = Vector3.new(spot.X, y + 3.5, spot.Z)
	local wisp = makeWisp(pos, player)
	current = wisp

	local started = os.clock()
	local leading = false
	local travelled = 0
	local pathLength = rng:NextNumber(V.PathLength[1], V.PathLength[2])
	local behindSince: number? = nil
	local turnAt = 0
	local outcome = "faded"
	while running and wisp.Parent do
		local dt = RunService.Heartbeat:Wait()
		local r = rootOf(player)
		if not r or not player.Parent then
			break
		end
		local gap = (flat(r.Position) - flat(pos)).Magnitude
		if not leading then
			if gap <= V.Notice then
				leading = true
			elseif os.clock() - started > V.WaitLimit then
				break
			end
		else
			-- Keep just ahead of them, never too far.
			if outcome ~= "waiting" and gap < V.LeadAhead + 6 then
				if os.clock() >= turnAt then
					turnAt = os.clock() + 1.2
					heading = nextHeading(heading, pos)
				end
				local step = heading * V.Speed * dt
				local nx, nz = pos.X + step.X, pos.Z + step.Z
				local gy = groundY(nx, nz) or pos.Y - 3.5
				pos = Vector3.new(nx, gy + 3.5, nz)
				travelled += step.Magnitude
			end
			if gap > V.GiveUpDistance then
				behindSince = behindSince or os.clock()
				if os.clock() - (behindSince :: number) > V.GiveUpAfter then
					break
				end
			else
				behindSince = nil
			end
			if travelled >= pathLength then
				outcome = "waiting"
			end
		end
		wisp.CFrame = CFrame.new(pos + Vector3.new(0, math.sin(os.clock() * 2.1) * 0.6, 0))
		if outcome == "waiting" then
			-- It has stopped. It waits for you to come all the way.
			if gap <= V.ArriveRadius then
				outcome = "arrived"
				break
			end
			if os.clock() - started > 150 then
				outcome = "faded"
				break
			end
		end
	end
	if outcome == "arrived" and running then
		resolve(player, flat(pos) + Vector3.new(0, pos.Y - 3.5, 0), night)
	end
	if wisp.Parent then
		fade(wisp)
	end
	if current == wisp then
		current = nil
	end
end

function VoicesService.start(night: number)
	if running then
		return
	end
	running = true
	generation += 1
	local mine = generation
	task.spawn(function()
		task.wait(V.FirstAfter)
		while running and generation == mine do
			lure(night)
			if not running or generation ~= mine then
				break
			end
			task.wait(rng:NextNumber(V.Every[1], V.Every[2]))
		end
	end)
end

function VoicesService.stop()
	running = false
	generation += 1
	local wisp = current
	if wisp and wisp.Parent then
		fade(wisp)
	end
	current = nil
end

function VoicesService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	notify = Remotes.get("Notify")
end

return VoicesService
