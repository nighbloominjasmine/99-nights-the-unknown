--!strict
-- LobbyProfile: shows your level, title and best night in the lobby (on the
-- player list and your card). It reads your forest save once and never
-- writes it, so it can't clash with the forest's session lock. Nothing here
-- is trusted for gameplay: the forest loads and checks the save itself.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Achievements = require(Shared.Achievements)
local Cosmetics = require(Shared.Cosmetics)
local Missions = require(Shared.Missions)
local Progression = require(Shared.Progression)
local SaveData = require(Shared.SaveData)

local Leaderboard = require(script.Parent.Leaderboard)

local LobbyProfile = {}

local KNOWN: SaveData.Known = {
	achievements = Achievements.byId,
	missions = Missions.byId,
	cosmetics = Cosmetics.byId,
	cosmeticDefaults = Cosmetics.Defaults,
}

local store: DataStore? = nil

local function leaderstats(player: Player): (IntValue, IntValue)
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local level = Instance.new("IntValue")
	level.Name = "Level"
	level.Value = 1
	level.Parent = folder
	local best = Instance.new("IntValue")
	best.Name = "Best Night"
	best.Value = 0
	best.Parent = folder
	folder.Parent = player
	return level, best
end

local function load(player: Player)
	local levelValue, bestValue = leaderstats(player)
	local raw: any = nil
	if store then
		for attempt = 1, 3 do
			local ok, result = pcall(function()
				return (store :: DataStore):GetAsync(SaveData.keyFor(player.UserId))
			end)
			if ok then
				raw = result
				break
			end
			warn("[LobbyProfile] read failed (" .. attempt .. "/3): " .. tostring(result))
			task.wait(attempt)
		end
	end
	if not player.Parent then
		return
	end
	local data = if typeof(raw) == "table" then raw.data else nil
	local profile = SaveData.sanitize(data, os.time(), KNOWN)
	local level = Progression.fromXp(profile.xp)
	local title = Cosmetics.byId[profile.cosmetics.equipped.Title or ""]
	levelValue.Value = level
	bestValue.Value = profile.stats.BestNight or 0
	player:SetAttribute("Level", level)
	player:SetAttribute("Title", if title and title.text then title.text else "")
	player:SetAttribute("BestNight", profile.stats.BestNight or 0)
	-- Saves from before the board existed still get on it. The value comes
	-- from the server-side save, never from the client.
	if (profile.stats.BestNight or 0) > 0 then
		Leaderboard.submit(player.UserId, profile.stats.BestNight)
	end
	player:SetAttribute("DataLoaded", true) -- lifts the loading screen
end

function LobbyProfile.start()
	local ok, ds = pcall(function()
		return DataStoreService:GetDataStore(SaveData.StoreName)
	end)
	if ok and ds and RunService:IsStudio() then
		-- Without "Studio Access to API Services" every request fails.
		ok = pcall(function()
			ds:GetAsync("__probe")
		end)
	end
	if ok then
		store = ds
	else
		warn("[LobbyProfile] DataStores unavailable here; everyone shows as level 1.")
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(load, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
end

return LobbyProfile
