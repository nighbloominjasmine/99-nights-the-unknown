--!strict
-- Lobby client: sound, the screen (LobbyUI), the Watcher in the trees, and
-- flickering lamps. Everything that matters is decided by the server; this
-- only shows it and passes on button presses.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Audio = require(script.Parent.Audio)
local UI = require(script.Parent.UI)
local LobbyUI = require(script.Parent.LobbyUI)
local LobbyWatcher = require(script.Parent.LobbyWatcher)

local player = Players.LocalPlayer

Audio.init()
UI.clickHook = function()
	Audio.play("UIClick")
end
UI.openHook = function()
	Audio.play("UIOpen")
end

local action = Remotes.get("LobbyAction")
LobbyUI.init(function(name: string, arg: any?)
	action:FireServer(name, arg)
end)

Remotes.get("Notify").OnClientEvent:Connect(function(payload: any)
	if typeof(payload) == "table" and typeof(payload.text) == "string" then
		LobbyUI.toast(payload.text, if typeof(payload.kind) == "string" then payload.kind else nil)
	end
end)

Remotes.get("LobbySync").OnClientEvent:Connect(function(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.trucks) ~= "table" then
		return
	end
	local mine: LobbyUI.TruckState? = nil
	for _, t in payload.trucks do
		if typeof(t) == "table" and typeof(t.members) == "table" and table.find(t.members, player.UserId) then
			mine = t
			break
		end
	end
	LobbyUI.setTruck(mine)
end)

Remotes.get("LobbyDepart").OnClientEvent:Connect(function(truckId: any)
	LobbyUI.depart(if typeof(truckId) == "string" then truckId else nil)
end)

-- Sound: night forest, the fire, wind in the trees and quiet music.
Audio.loop("NightAmbience"):setVolume(0.8)
Audio.loop("Wind"):setVolume(0.35)
Audio.loop("MusicCalm"):setVolume(0.45)
task.spawn(function()
	local lobby = Workspace:WaitForChild("Lobby")
	local embers = lobby:WaitForChild("Campfire"):WaitForChild("Embers")
	Audio.loop("CampfireLoop", embers):setVolume(1)
end)

-- Lamps and the fire flicker.
local flickers: { [Light]: number } = {}
local function track(inst: Instance)
	if inst:IsA("Light") then
		flickers[inst] = inst.Brightness
	end
end
for _, inst in CollectionService:GetTagged("Flicker") do
	track(inst)
end
CollectionService:GetInstanceAddedSignal("Flicker"):Connect(track)
RunService.Heartbeat:Connect(function()
	local t = os.clock()
	local i = 0
	for light, base in flickers do
		if not light.Parent then
			flickers[light] = nil
			continue
		end
		i += 1
		light.Brightness = base * (0.82 + 0.18 * (math.noise(t * 4, i * 7.3) + 0.5))
	end
end)

LobbyWatcher.start()
