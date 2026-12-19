--!strict
-- Lobby server bootstrap: build the clearing, then let players in.
-- The lobby is its own place (Lobby.rbxlx, see lobby.project.json); its
-- trucks teleport groups into the forest place.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Leaderboard = require(script.Parent.Leaderboard)
local LobbyBoard = require(script.Parent.LobbyBoard)
local LobbyMap = require(script.Parent.LobbyMap)
local LobbyProfile = require(script.Parent.LobbyProfile)
local LobbyTrucks = require(script.Parent.LobbyTrucks)

-- Prefer the current API; fall back to the older name on engines without it.
local function loadCharacter(player: Player)
	local load = (player :: any).LoadCharacterAsync or (player :: any).LoadCharacter
	load(player)
end

Remotes.init("lobby")

-- Characters wait (CharacterAutoLoads = false in lobby.project.json) until
-- the clearing exists, so nobody spawns into the void.
-- Each part on its own: one that throws is reported in Output, and players
-- still get their characters (instead of a black screen).
local function safely(name: string, fn: (...any) -> ...any, ...: any)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn(string.format("[99 Nights] %s failed: %s", name, tostring(err)))
	end
end

local okMap, info = pcall(LobbyMap.build)
if not okMap then
	warn("[99 Nights] LobbyMap.build failed: " .. tostring(info))
end
safely("LobbyProfile.start", LobbyProfile.start)
if okMap then
	safely("LobbyTrucks.start", LobbyTrucks.start, info.trucks)
end
safely("LobbyBoard.start", LobbyBoard.start)
safely("Leaderboard.start", Leaderboard.start)

Players.CharacterAutoLoads = true
for _, player in Players:GetPlayers() do
	if not player.Character then
		task.spawn(loadCharacter, player)
	end
end
Players.PlayerAdded:Connect(function(player)
	task.delay(2, function()
		if player.Parent and not player.Character then
			loadCharacter(player)
		end
	end)
end)

print("[99 Nights] Lobby ready")
