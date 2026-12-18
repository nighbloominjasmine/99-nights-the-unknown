--!strict
-- SurvivalService: server-authoritative survival simulation.
--
-- Each player carries replicated attributes the HUD reads:
--   Hunger, Stamina, Warmth, Battery, Sanity (0-100), Flashlight (bool),
--   Sprinting, Exhausted, NearFire (bools).
-- Health stays on the Humanoid. The client may only *ask* to sprint or to
-- toggle the flashlight; the server decides, sets WalkSpeed itself and
-- rate-limits every request.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)
local Scaling = require(Shared.Scaling)
local Sanity = require(Shared.Sanity)
local Locations = require(Shared.Locations)

local MapBuilder = require(script.Parent.MapBuilder)
local NoiseService = require(script.Parent.NoiseService)
local Damage = require(script.Parent.Parent.Damage)
local Guard = require(script.Parent.Parent.Guard)
local Tags = require(script.Parent.Parent.Tags)
local Perf = require(script.Parent.Parent.Perf)
local Stats = require(script.Parent.Parent.Stats)

local lastFootfall: { [Player]: number } = {}

local S = Config.Survival
local SN = Config.Sanity
local SurvivalService = {}
local lastMutter: { [Player]: number } = {}

-- Coming back from the edge (below 10 up to 60) counts for "Unbroken".
local function noteSanity(player: Player, state: State)
	if state.sanity < 10 then
		state.brokeLow = true
	elseif state.brokeLow and state.sanity >= 60 then
		state.brokeLow = false
		Stats.add(player, "SanityRecovered", 1)
	end
end

type State = {
	hunger: number,
	stamina: number,
	warmth: number,
	battery: number,
	sanity: number,
	brokeLow: boolean, -- fell below 10 and hasn't come back yet
	wantsSprint: boolean,
	exhausted: boolean,
	lastSprintAt: number,
	flashlight: boolean,
	requestTimes: { number },
}

local states: { [Player]: State } = {}
local mapInfo: MapBuilder.MapInfo
local notify: RemoteEvent

-- Allow at most `limit` remote requests per second per player.
local function allowRequest(state: State, limit: number): boolean
	local now = os.clock()
	local times = state.requestTimes
	while #times > 0 and now - times[1] > 1 do
		table.remove(times, 1)
	end
	if #times >= limit then
		return false
	end
	table.insert(times, now)
	return true
end

local function setAttr(player: Player, name: string, value: any)
	if player:GetAttribute(name) ~= value then
		player:SetAttribute(name, value)
	end
end

local function freshState(): State
	return {
		hunger = S.Spawn.Hunger,
		stamina = S.Spawn.Stamina,
		warmth = S.Spawn.Warmth,
		battery = S.Spawn.Battery,
		sanity = SN.Spawn,
		brokeLow = false,
		wantsSprint = false,
		exhausted = false,
		lastSprintAt = 0,
		flashlight = false,
		requestTimes = {},
	}
end

local function getFlashlight(player: Player): SpotLight?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("FlashlightAttachment")
	return attachment and attachment:FindFirstChild("Flashlight") :: SpotLight?
end

local function setFlashlight(player: Player, state: State, on: boolean)
	state.flashlight = on
	local light = getFlashlight(player)
	if light then
		light.Enabled = on
	end
	setAttr(player, "Flashlight", on)
end

local function onCharacterAdded(player: Player, character: Model)
	local state = freshState()
	-- Keep the battery between lives so dying is not a free recharge.
	local old = states[player]
	if old then
		state.battery = math.max(old.battery, 25)
		-- Nor a free cure for a broken mind.
		state.sanity = math.max(old.sanity, SN.RespawnMin)
		state.brokeLow = old.brokeLow
	end
	states[player] = state

	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local head = character:WaitForChild("Head", 10) :: BasePart?
	if not humanoid or not head then
		return
	end
	humanoid.WalkSpeed = S.WalkSpeed

	-- Flashlight lives on the server so everyone sees everyone's beam.
	local attachment = Instance.new("Attachment")
	attachment.Name = "FlashlightAttachment"
	attachment.CFrame = CFrame.new(0, 0, -0.6) * CFrame.Angles(math.rad(-8), 0, 0)
	attachment.Parent = head
	local light = Instance.new("SpotLight")
	light.Name = "Flashlight"
	light.Face = Enum.NormalId.Front
	light.Angle = 55
	light.Range = 48
	light.Brightness = 3.2
	local beam = player:GetAttribute("BeamColor") -- cosmetic (ProgressionService)
	light.Color = if typeof(beam) == "Color3" then beam else Color3.fromRGB(255, 244, 222)
	light.Shadows = true
	light.Enabled = false
	light.Parent = attachment

	setFlashlight(player, state, false)

	humanoid.Died:Connect(function()
		notify:FireAllClients({ text = player.DisplayName .. " has fallen.", kind = "danger" })
	end)
end

local function heatNear(position: Vector3): boolean
	for _, source in Tags.get("HeatSource") do
		if source:IsA("BasePart") then
			local radius = (source:GetAttribute("Radius") or 20) :: number
			if (source.Position - position).Magnitude <= radius then
				return true
			end
		end
	end
	return false
end

local function ambientWarmth(): number
	if Workspace:GetAttribute("Phase") ~= "Night" then
		return S.DayAmbientWarmth
	end
	local night = (Workspace:GetAttribute("Day") or 1) :: number
	local offset = (Workspace:GetAttribute("TempOffset") or 0) :: number
	return Scaling.nightAmbientWarmth(S, night, Config.Time.TotalNights, offset)
end

-- 0..1: how close the nearest visible monster is (hunting ones count fully).
local HUNTING = { Chase = true, Windup = true, Charge = true, Stalk = true, Watch = true, Smash = true }
local IGNORED = { Leaving = true, Dying = true }
local function threatAt(position: Vector3, monsters: { BasePart }): number
	local best = 0
	for _, root in monsters do
		local state = root:GetAttribute("State")
		if IGNORED[state :: any] or root:GetAttribute("Revealed") == false then
			continue
		end
		local d = (root.Position - position).Magnitude
		if d < SN.ThreatRadius then
			local t = (1 - d / SN.ThreatRadius) * (if HUNTING[state :: any] then 1 else 0.5)
			best = math.max(best, t)
		end
	end
	return best
end

local function step(dt: number)
	local ambient = ambientWarmth()
	local campPowered = Workspace:GetAttribute("PowerOut") ~= true
	local now = os.clock()
	local isNight = Workspace:GetAttribute("Phase") == "Night"
	local nightNumber = (Workspace:GetAttribute("Day") or 1) :: number
	local event = Workspace:GetAttribute("ActiveEvent")
	local monsters: { BasePart } = {}
	local monsterFolder = Workspace:FindFirstChild("Monsters")
	if monsterFolder then
		for _, child in monsterFolder:GetChildren() do
			if child:IsA("BasePart") then
				table.insert(monsters, child)
			end
		end
	end
	local positions: { [Player]: Vector3 } = {}
	for player in states do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 then
			positions[player] = root.Position
		end
	end

	for player, state in states do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not humanoid or not root or humanoid.Health <= 0 then
			continue
		end
		-- Aboard the rescue helicopter: the forest is behind you.
		if player:GetAttribute("Rescued") == true then
			continue
		end

		local isDown = player:GetAttribute("Downed") == true
		local velocity = root.AssemblyLinearVelocity
		local moving = Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 3

		-- Stamina & sprint
		local canSprint = not state.exhausted and state.hunger > S.NoSprintBelowHunger
		local sprinting = state.wantsSprint and canSprint and moving and state.stamina > 0 and not isDown
		if sprinting then
			state.stamina = math.max(0, state.stamina - S.StaminaDrainPerSecond * dt)
			state.lastSprintAt = now
			if state.stamina <= 0 then
				state.exhausted = true
				sprinting = false
			end
		elseif now - state.lastSprintAt >= S.StaminaRegenDelay then
			state.stamina = math.min(100, state.stamina + S.StaminaRegenPerSecond * dt)
			if state.exhausted and state.stamina >= S.ExhaustedRecoverAt then
				state.exhausted = false
			end
		end
		local speed = if isDown then Config.Multiplayer.DownedCrawlSpeed elseif sprinting then S.SprintSpeed else S.WalkSpeed
		if humanoid.WalkSpeed ~= speed then
			humanoid.WalkSpeed = speed
		end

		-- Hunger
		local hungerDrain = S.HungerDrainPerSecond * (if sprinting then S.SprintHungerMultiplier else 1)
		state.hunger = math.max(0, state.hunger - hungerDrain * dt)

		-- Warmth drifts toward the environment's temperature.
		local nearFire = heatNear(root.Position)
		local target = if nearFire then math.max(ambient, S.CampfireWarmth) else ambient
		local delta = math.clamp(target - state.warmth, -S.WarmthChangePerSecond * dt, S.WarmthChangePerSecond * dt)
		state.warmth = math.clamp(state.warmth + delta, 0, 100)

		-- Sanity
		if not isDown then
			local teammateNear = false
			for other, pos in positions do
				if other ~= player and (pos - root.Position).Magnitude <= SN.TeamRadius then
					teammateNear = true
					break
				end
			end
			local place = Locations.at(root.Position)
			local rate = Sanity.rate({
				night = isNight,
				nightNumber = nightNumber,
				totalNights = Config.Time.TotalNights,
				nearFire = nearFire,
				flashlight = state.flashlight,
				teammateNear = teammateNear,
				threat = if #monsters > 0 then threatAt(root.Position, monsters) else 0,
				unease = if place then place.unease else 1,
				event = if typeof(event) == "string" and event ~= "" then event else nil,
			}, SN)
			state.sanity = math.clamp(state.sanity + rate * dt, 0, 100)
			noteSanity(player, state)
			-- A breaking mind talks to itself, and the forest listens.
			if state.sanity < SN.MutterBelow and now - (lastMutter[player] or 0) >= SN.MutterEvery then
				lastMutter[player] = now
				NoiseService.emit(root.Position, SN.MutterLoudness)
			end
		end

		-- Damage and regeneration
		local damage = 0
		if state.hunger <= 0 then
			damage += S.StarvingDamagePerSecond * dt
		end
		if state.warmth < S.FreezingBelow then
			damage += S.FreezingDamagePerSecond * dt
		end
		if damage > 0 then
			Damage.apply(player, damage, if state.hunger <= 0 then "hunger" else "cold")
		elseif isDown then
			-- no regeneration while bleeding out
		elseif state.hunger >= S.RegenMinHunger and state.warmth >= S.RegenMinWarmth and state.sanity >= SN.NoRegenBelow then
			humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + S.RegenPerSecond * dt)
		end

		-- Flashlight battery: drains while on, recharges at the powered camp.
		if state.flashlight then
			state.battery = math.max(0, state.battery - S.BatteryDrainPerSecond * dt)
			if state.battery <= 0 then
				setFlashlight(player, state, false)
				notify:FireClient(player, { text = "Your flashlight died.", kind = "warning" })
			end
		elseif campPowered and (root.Position - mapInfo.campCenter).Magnitude <= S.BatteryRechargeRadius then
			state.battery = math.min(100, state.battery + S.BatteryRechargePerSecond * dt)
		end

		-- Replicate rounded values only when they change.
		setAttr(player, "Hunger", math.ceil(state.hunger))
		setAttr(player, "Stamina", math.ceil(state.stamina))
		setAttr(player, "Warmth", math.ceil(state.warmth))
		setAttr(player, "Battery", math.ceil(state.battery))
		setAttr(player, "Sanity", math.ceil(state.sanity))
		setAttr(player, "Sprinting", sprinting)
		if sprinting and now - (lastFootfall[player] or 0) >= 1 then
			-- Running is loud: monsters within earshot come to look.
			lastFootfall[player] = now
			NoiseService.emit(root.Position, 1.0)
		end
		setAttr(player, "Exhausted", state.exhausted)
		setAttr(player, "NearFire", nearFire)
	end
end

-- Restores hunger. Returns false if the player is already full.
function SurvivalService.feed(player: Player, amount: number): boolean
	local state = states[player]
	if not state or state.hunger >= 99 then
		return false
	end
	state.hunger = math.min(100, state.hunger + amount)
	setAttr(player, "Hunger", math.ceil(state.hunger))
	return true
end

-- Steadies the mind. Returns false if it is already steady.
function SurvivalService.calm(player: Player, amount: number): boolean
	local state = states[player]
	if not state or state.sanity >= 99 then
		return false
	end
	state.sanity = math.min(100, state.sanity + amount)
	noteSanity(player, state)
	setAttr(player, "Sanity", math.ceil(state.sanity))
	return true
end

-- Something shook you (the ending's lure, a monster's scream...).
function SurvivalService.shock(player: Player, amount: number)
	local state = states[player]
	if state then
		state.sanity = math.max(0, state.sanity - amount)
		noteSanity(player, state)
		setAttr(player, "Sanity", math.ceil(state.sanity))
	end
end

function SurvivalService.getSanity(player: Player): number
	local state = states[player]
	return if state then state.sanity else 100
end

-- Recharges the flashlight. Returns false if it is already full.
function SurvivalService.chargeBattery(player: Player, amount: number): boolean
	local state = states[player]
	if not state or state.battery >= 99 then
		return false
	end
	state.battery = math.min(100, state.battery + amount)
	setAttr(player, "Battery", math.ceil(state.battery))
	return true
end

function SurvivalService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	notify = Remotes.get("Notify")

	Guard.connect("SetSprint", 20, function(player: Player, wants: unknown)
		local state = states[player]
		if not state or typeof(wants) ~= "boolean" or not allowRequest(state, 20) then
			return
		end
		state.wantsSprint = wants
	end)

	Guard.connect("ToggleFlashlight", 10, function(player: Player)
		local state = states[player]
		if not state or not allowRequest(state, 20) then
			return
		end
		if not state.flashlight and state.battery <= 0 then
			notify:FireClient(player, { text = "The battery is dead. Recharge it at camp.", kind = "warning" })
			return
		end
		setFlashlight(player, state, not state.flashlight)
	end)

end

function SurvivalService.start()
	local function onPlayer(player: Player)
		player:GetAttributeChangedSignal("BeamColor"):Connect(function()
			local light = getFlashlight(player)
			local beam = player:GetAttribute("BeamColor")
			if light and typeof(beam) == "Color3" then
				light.Color = beam
			end
		end)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			task.spawn(onCharacterAdded, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		lastFootfall[player] = nil
		lastMutter[player] = nil
	end)

	local profiledStep = Perf.wrap("SurvivalService.step", step)
	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(S.TickRate)
			local now = os.clock()
			local dt = math.min(now - last, 1)
			last = now
			profiledStep(dt)
		end
	end)
end

return SurvivalService
