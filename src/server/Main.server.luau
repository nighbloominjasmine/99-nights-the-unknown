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

DayNightService.init()
SurvivalService.init(mapInfo)
InventoryService.init()
GatherService.init()
BuildService.init(mapInfo)
SurvivorService.init(mapInfo)
MonsterService.init(mapInfo)
DownedService.init()
PartyService.init()
TradeService.init()
DataService.init()
ProgressionService.init()
MonetizationService.init()
AntiCheatService.init()
LobbyLink.init()
LoreService.init()
EndingService.init(mapInfo)
VoicesService.init(mapInfo)
AnimalService.init(mapInfo)
EventDirector.init(mapInfo)

SurvivalService.start()
InventoryService.start()
HeldItemService.start()
GatherService.start()
BuildService.start()
SurvivorService.start()
MonsterService.start()
DownedService.start()
PartyService.start()
TradeService.start()
ProgressionService.start() -- before DataService, so it hears every Loaded
MonetizationService.start() -- same
AntiCheatService.start()
LobbyLink.start()
LoreService.start()
EndingService.start()
AnimalService.start()
DataService.start()
EventDirector.start()
DayNightService.start()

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

Perf.start()
Leaderboard.start()
print("[99 Nights] Server ready")
