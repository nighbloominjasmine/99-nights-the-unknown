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
local info = LobbyMap.build()
LobbyProfile.start()
LobbyTrucks.start(info.trucks)
LobbyBoard.start()
Leaderboard.start()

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
