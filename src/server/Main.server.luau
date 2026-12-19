--!strict
-- Server bootstrap. Order matters: build the world, wire the services,
-- connect listeners, then start the clock and let players in.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)

local Perf = require(script.Parent.Perf)
local Leaderboard = require(script.Parent.Leaderboard)

local Services = script.Parent.Services
local MapBuilder = require(Services.MapBuilder)
local DayNightService = require(Services.DayNightService)
local EventDirector = require(Services.EventDirector)
local SurvivalService = require(Services.SurvivalService)
local InventoryService = require(Services.InventoryService)
local GatherService = require(Services.GatherService)
local BuildService = require(Services.BuildService)
local SurvivorService = require(Services.SurvivorService)
local MonsterService = require(Services.MonsterService)
local DownedService = require(Services.DownedService)
local PartyService = require(Services.PartyService)
local TradeService = require(Services.TradeService)
local DataService = require(Services.DataService)
local ProgressionService = require(Services.ProgressionService)
local MonetizationService = require(Services.MonetizationService)
local AntiCheatService = require(Services.AntiCheatService)
local LobbyLink = require(Services.LobbyLink)
local HeldItemService = require(Services.HeldItemService)
local LoreService = require(Services.LoreService)
local EndingService = require(Services.EndingService)
local VoicesService = require(Services.VoicesService)
local AnimalService = require(Services.AnimalService)

-- Prefer the current API; fall back to the older name on engines without it.
local function loadCharacter(player: Player)
	local load = (player :: any).LoadCharacterAsync or (player :: any).LoadCharacter
	load(player)
end

Remotes.init()

-- Characters are held back (CharacterAutoLoads = false in the project file)
-- until the forest exists, so nobody spawns into the void.
local mapInfo = MapBuilder.build()

-- Every service starts on its own: if one of them throws, it is reported in
-- Output and the rest of the game (and above all the characters) still loads.
-- Without this, one error here would leave everyone on a black screen.
local failed: { string } = {}
local function safely(name: string, fn: (...any) -> ...any, ...: any)
	local ok, err = pcall(fn, ...)
	if not ok then
		table.insert(failed, name)
		warn(string.format("[99 Nights] %s failed: %s\n%s", name, tostring(err), debug.traceback()))
	end
end

safely("DayNightService.init", DayNightService.init)
safely("SurvivalService.init", SurvivalService.init, mapInfo)
safely("InventoryService.init", InventoryService.init)
safely("GatherService.init", GatherService.init)
safely("BuildService.init", BuildService.init, mapInfo)
safely("SurvivorService.init", SurvivorService.init, mapInfo)
safely("MonsterService.init", MonsterService.init, mapInfo)
safely("DownedService.init", DownedService.init)
safely("PartyService.init", PartyService.init)
safely("TradeService.init", TradeService.init)
safely("DataService.init", DataService.init)
safely("ProgressionService.init", ProgressionService.init)
safely("MonetizationService.init", MonetizationService.init)
safely("AntiCheatService.init", AntiCheatService.init)
safely("LobbyLink.init", LobbyLink.init)
safely("LoreService.init", LoreService.init)
safely("EndingService.init", EndingService.init, mapInfo)
safely("VoicesService.init", VoicesService.init, mapInfo)
safely("AnimalService.init", AnimalService.init, mapInfo)
safely("EventDirector.init", EventDirector.init, mapInfo)

safely("SurvivalService.start", SurvivalService.start)
safely("InventoryService.start", InventoryService.start)
safely("HeldItemService.start", HeldItemService.start)
safely("GatherService.start", GatherService.start)
safely("BuildService.start", BuildService.start)
safely("SurvivorService.start", SurvivorService.start)
safely("MonsterService.start", MonsterService.start)
safely("DownedService.start", DownedService.start)
safely("PartyService.start", PartyService.start)
safely("TradeService.start", TradeService.start)
safely("ProgressionService.start", ProgressionService.start) -- before DataService, so it hears every Loaded
safely("MonetizationService.start", MonetizationService.start) -- same
safely("AntiCheatService.start", AntiCheatService.start)
safely("LobbyLink.start", LobbyLink.start)
safely("LoreService.start", LoreService.start)
safely("EndingService.start", EndingService.start)
safely("AnimalService.start", AnimalService.start)
safely("DataService.start", DataService.start)
safely("EventDirector.start", EventDirector.start)
safely("DayNightService.start", DayNightService.start)

Players.CharacterAutoLoads = true
for _, player in Players:GetPlayers() do
	if not player.Character then
		task.spawn(loadCharacter, player)
	end
end
Players.PlayerAdded:Connect(function(player)
	-- Up to 6 survivors per server. Max Players in Game Settings should say 6
	-- too; this is the safety net if it doesn't.
	if #Players:GetPlayers() > Config.Multiplayer.MaxPlayers then
		player:Kick("This camp is full (6 survivors). Please join another server.")
		return
	end
	-- CharacterAutoLoads handles players who join from now on; this covers a
	-- join that races the flag flip above.
	task.delay(2, function()
		if player.Parent and not player.Character then
			loadCharacter(player)
		end
	end)
end)

-- Studio only: set Workspace attribute DebugSpawnMonster to Watcher, Crawler,
-- Mimic or King to spawn one near a player.
if RunService:IsStudio() then
	Workspace:SetAttribute("DebugSpawnMonster", "")
	Workspace:GetAttributeChangedSignal("DebugSpawnMonster"):Connect(function()
		local kind = Workspace:GetAttribute("DebugSpawnMonster")
		if typeof(kind) == "string" and kind ~= "" then
			Workspace:SetAttribute("DebugSpawnMonster", "")
			MonsterService.debugSpawn(kind)
		end
	end)
end

safely("Perf.start", Perf.start)
safely("Leaderboard.start", Leaderboard.start)
if #failed > 0 then
	warn("[99 Nights] Server ready, but these parts failed (see the errors above): " .. table.concat(failed, ", "))
else
	print("[99 Nights] Server ready")
end
