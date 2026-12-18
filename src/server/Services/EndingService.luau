--!strict
-- EndingService: the dawn of day 100.
--
-- When the 99th night ends (DayNightService.RunCompleted):
--   1. Radio: a call comes over the radio. A rescue helicopter will land on
--      the pad at the Military Base. A red flare is lit there, and everyone
--      gets a marker and a countdown.
--   2. The forest doesn't let go: every WaveEvery seconds something is sent
--      at the pad, and when the helicopter touches down, the Forest King.
--   3. Landing: it waits BoardSeconds on the pad.
--   4. Departed: everyone alive within BoardRadius of the pad (downed or not)
--      is rescued. Everyone else is left behind.
-- Every player then gets a RunEnd result screen with what they did this run.
--
-- The server decides everything: who is rescued, the stats, the rewards.
-- Clients only draw the helicopter, from the times published here:
--   Workspace attributes EvacPhase ("" | "Radio" | "Landing" | "Departed"),
--   EvacZone (Vector3, top of the pad), EvacLandAt and EvacDepartAt (server
--   time). Rescued players get the attribute Rescued = true: nothing can hurt
--   them and monsters ignore them; clients hide their characters.
--
-- Studio: set Workspace attribute DebugEnding = true (DayNightService jumps
-- to the end of night 99).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Progression = require(Shared.Progression)
local Remotes = require(Shared.Remotes)

local DayNightService = require(script.Parent.DayNightService)
local DownedService = require(script.Parent.DownedService)
local MapBuilder = require(script.Parent.MapBuilder)
local MonsterService = require(script.Parent.MonsterService)
local ProgressionService = require(script.Parent.ProgressionService)
local Stats = require(script.Parent.Parent.Stats)

local EndingService = {}

local E = Config.Ending

local mapInfo: MapBuilder.MapInfo
local announce: RemoteEvent
local notify: RemoteEvent
local runEnd: RemoteEvent
local started = false

-- The run stats the result screen shows (the client has the labels).
local SHOWN = { "NightsSurvived", "Kills", "Revives", "ItemsCrafted", "StructuresBuilt", "CratesSearched", "PagesFound", "PlacesFound", "XP" }

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

-- A red flare burning on the pad, and a smoke column you can see for miles.
local function lightFlare(pad: Vector3): Folder
	local f = Instance.new("Folder")
	f.Name = "EvacBeacon"
	local flare = Instance.new("Part")
	flare.Name = "Flare"
	flare.Size = Vector3.new(0.4, 1.2, 0.4)
	flare.CFrame = CFrame.new(pad + Vector3.new(9, 0.6, 9)) * CFrame.Angles(0, 0, math.rad(70))
	flare.Color = Color3.fromRGB(255, 40, 30)
	flare.Material = Enum.Material.Neon
	flare.Anchored = true
	flare.CanCollide = false
	flare.Parent = f
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 60, 40)
	light.Range = 40
	light.Brightness = 4
	light.Shadows = true
	light.Parent = flare
	light:AddTag("Flicker")
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 120, 80))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.25, 0)
	sparks.Lifetime = NumberRange.new(0.3, 0.7)
	sparks.Rate = 60
	sparks.Speed = NumberRange.new(4, 9)
	sparks.SpreadAngle = Vector2.new(30, 30)
	sparks.Parent = flare
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromRGB(200, 40, 40)
	smoke.Opacity = 0.35
	smoke.RiseVelocity = 14
	smoke.Size = 6
	smoke.Parent = flare
	-- The column: a thin glowing shaft so you can find the pad from anywhere.
	local column = Instance.new("Part")
	column.Name = "SmokeColumn"
	column.Shape = Enum.PartType.Cylinder
	column.Size = Vector3.new(240, 3, 3)
	column.CFrame = CFrame.new(pad + Vector3.new(9, 120, 9)) * CFrame.Angles(0, 0, math.rad(90))
	column.Color = Color3.fromRGB(190, 50, 40)
	column.Material = Enum.Material.Neon
	column.Transparency = 0.72
	column.Anchored = true
	column.CanCollide = false
	column.CanQuery = false
	column.CanTouch = false
	column.CastShadow = false
	column.Parent = f
	f.Parent = Workspace
	return f
end

local function payloadFor(player: Player, escaped: boolean, crew: { string }): { [string]: any }
	local run = ProgressionService.runStats(player)
	local stats: { [string]: number } = {}
	for _, key in SHOWN do
		stats[key] = run[key] or 0
	end
	return {
		escaped = escaped,
		night = (Workspace:GetAttribute("Day") or Config.Time.TotalNights) :: number,
		stats = stats,
		crew = crew,
	}
end

local function depart(pad: Vector3)
	local rescued: { Player } = {}
	local crew: { string } = {}
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root and flatDistance(root.Position, pad) <= E.BoardRadius and math.abs(root.Position.Y - pad.Y) < 25 then
			table.insert(rescued, player)
			table.insert(crew, player.DisplayName)
		end
	end
	for _, player in rescued do
		DownedService.rescue(player)
		player:SetAttribute("Rescued", true)
		local root = rootOf(player)
		if root then
			root.Anchored = true
		end
	end
	Workspace:SetAttribute("EvacPhase", "Departed")
	Workspace:SetAttribute("EvacDepartAt", now())

	for _, player in Players:GetPlayers() do
		local escaped = player:GetAttribute("Rescued") == true
		if escaped then
			Stats.add(player, "Escapes", 1)
			ProgressionService.reward(player, Progression.Rewards.Escape, "Rescued at dawn on day 100")
		else
			Stats.add(player, "LeftBehind", 1)
		end
	end
	if #rescued > 0 then
		announce:FireAllClients({
			title = "RESCUED",
			subtitle = table.concat(crew, ", ") .. " made it out.",
			style = "dawn",
		})
	else
		announce:FireAllClients({
			title = "LEFT BEHIND",
			subtitle = "The helicopter leaves without anyone. The forest keeps you.",
			style = "event",
		})
	end
	-- Let the helicopter leave before the screens come up.
	task.wait(E.ScreenAfter)
	for _, player in Players:GetPlayers() do
		local escaped = player:GetAttribute("Rescued") == true
		runEnd:FireClient(player, payloadFor(player, escaped, crew))
	end
	MonsterService.clearAll()
end

local function run()
	if started then
		return
	end
	started = true
	local pad = mapInfo.helipad
	task.wait(E.RadioDelay)

	-- 1. The radio call.
	local landAt = now() + E.ArriveIn
	Workspace:SetAttribute("EvacZone", pad)
	Workspace:SetAttribute("EvacLandAt", landAt)
	Workspace:SetAttribute("EvacDepartAt", landAt + E.BoardSeconds)
	Workspace:SetAttribute("EvacPhase", "Radio")
	local beacon = lightFlare(pad)
	announce:FireAllClients({
		title = "THE RADIO",
		subtitle = "\"...anyone still alive, this is Rescue One. We see your flare. Landing pad, old military base. "
			.. math.floor(E.ArriveIn / 60 + 0.5)
			.. " minutes.\"",
		style = "event",
	})
	notify:FireAllClients({ text = "Get to the landing pad at the Military Base. Stay together.", kind = "warning" })

	-- 2. The forest sends things at the pad until the helicopter lands.
	local nextWave = os.clock() + E.WaveEvery * 0.5
	local wave = 0
	while now() < landAt do
		task.wait(0.5)
		if os.clock() >= nextWave then
			nextWave = os.clock() + E.WaveEvery
			wave += 1
			local kind = if wave % 3 == 0 then "Watcher" else "Crawler"
			MonsterService.ambush(kind, pad, E.WaveMin, E.WaveMax, pad)
			if wave % 2 == 0 then
				MonsterService.ambush("Crawler", pad, E.WaveMin, E.WaveMax, pad)
			end
		end
	end

	-- 3. Touchdown.
	Workspace:SetAttribute("EvacPhase", "Landing")
	notify:FireAllClients({
		text = string.format("The helicopter is on the pad. It leaves in %d seconds.", E.BoardSeconds),
		kind = "warning",
	})
	if E.KingOnLanding then
		task.wait(3)
		if MonsterService.ambush("King", pad, 90, 130, pad) then
			announce:FireAllClients({
				title = "THE FOREST KING",
				subtitle = "It won't let you leave. Get on board.",
				style = "event",
			})
		end
	end
	local departAt = landAt + E.BoardSeconds
	while now() < departAt do
		task.wait(0.25)
	end

	-- 4. Lift-off.
	beacon:Destroy()
	depart(pad)
end

function EndingService.init(info: MapBuilder.MapInfo)
	mapInfo = info
	announce = Remotes.get("Announce")
	notify = Remotes.get("Notify")
	runEnd = Remotes.get("RunEnd")
	Workspace:SetAttribute("EvacPhase", "")
end

function EndingService.start()
	DayNightService.RunCompleted:Connect(function()
		task.spawn(run)
	end)
	Players.PlayerRemoving:Connect(function(player)
		player:SetAttribute("Rescued", nil)
	end)
end

return EndingService
