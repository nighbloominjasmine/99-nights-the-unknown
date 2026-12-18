--!strict
-- LobbyLink: the forest's road back to the lobby. Sets the Workspace
-- attribute LobbyAvailable (the Settings window shows "Return to lobby" only
-- when it's true) and teleports a player who asks. Your progress is saved by
-- DataService as you leave, like any other way of leaving.

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Guard = require(script.Parent.Parent.Guard)
local PlaceLinks = require(script.Parent.Parent.PlaceLinks)

local LobbyLink = {}

local leaving: { [Player]: boolean } = {}
local notify: RemoteEvent

local function say(player: Player, text: string, kind: string)
	notify:FireClient(player, { text = text, kind = kind })
end

function LobbyLink.init()
	notify = Remotes.get("Notify")
	Workspace:SetAttribute("LobbyAvailable", false)
	task.spawn(function()
		Workspace:SetAttribute("LobbyAvailable", PlaceLinks.lobbyPlace() ~= nil)
	end)
end

function LobbyLink.start()
	Guard.connect("ReturnToLobby", 1, function(player: Player)
		if leaving[player] then
			return
		end
		local placeId = PlaceLinks.lobbyPlace()
		if not placeId then
			say(player, "There's no lobby to go back to here (it only works in the published game).", "warning")
			return
		end
		leaving[player] = true
		say(player, "Heading back to the lobby...", "info")
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(placeId, { player })
		end)
		if not ok then
			leaving[player] = nil
			warn("[LobbyLink] teleport failed for " .. player.Name .. ": " .. tostring(err))
			say(player, "Couldn't reach the lobby. Try again in a moment.", "danger")
		end
	end)
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		if leaving[player] then
			leaving[player] = nil
			say(player, "Couldn't reach the lobby. Try again in a moment.", "danger")
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		leaving[player] = nil
	end)
end

return LobbyLink
