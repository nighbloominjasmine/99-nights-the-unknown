--!strict
-- LoreService: the story pages and the places.
--
-- Pages: Landmarks puts a "LorePage" part in each of the ten places. Picking
-- one up (its prompt, checked for distance here) saves it in your profile the
-- first time and opens it on your screen every time.
-- Places: a slow loop notices when a player walks into one of the ten places
-- (Shared/Locations): the first time per server you get its title on screen,
-- and the first time ever it is saved and pays XP. The player's "Place"
-- attribute names the place they're in (the client uses it for ambience).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Locations = require(Shared.Locations)
local Lore = require(Shared.Lore)
local Progression = require(Shared.Progression)
local Remotes = require(Shared.Remotes)

local ProgressionService = require(script.Parent.ProgressionService)

local LoreService = {}

local showPage: RemoteEvent
local announce: RemoteEvent
local visited: { [Player]: { [string]: boolean } } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function titleCase(s: string): string
	local words = {}
	for word in string.gmatch(string.lower(s), "%S+") do
		table.insert(words, string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2))
	end
	return table.concat(words, " ")
end

local wired: { [Instance]: boolean } = {}

local function setupPage(part: Instance)
	if not part:IsA("BasePart") or wired[part] then
		return
	end
	local prompt = part:FindFirstChild("Read") :: ProximityPrompt?
	local id = part:GetAttribute("PageId")
	if not prompt or typeof(id) ~= "string" or not Lore.byId[id] then
		return
	end
	wired[part] = true
	prompt.Triggered:Connect(function(player: Player)
		local root = rootOf(player)
		if not root or (root.Position - part.Position).Magnitude > prompt.MaxActivationDistance + 4 then
			return -- not actually there
		end
		ProgressionService.discover(player, Lore.statKey(id), "PagesFound", Progression.Rewards.Page, "Found a page of M.'s diary")
		showPage:FireClient(player, id)
	end)
end

local function checkPlaces()
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		-- Wait for the profile, or a place found in the first seconds would
		-- never be saved.
		if not root or not ProgressionService.isLoaded(player) then
			continue
		end
		local loc = Locations.at(root.Position)
		local id = if loc then loc.id else ""
		if player:GetAttribute("Place") ~= id then
			player:SetAttribute("Place", id)
		end
		if loc then
			local seen = visited[player]
			if not seen then
				seen = {}
				visited[player] = seen
			end
			if not seen[loc.id] then
				seen[loc.id] = true
				announce:FireClient(player, { title = loc.name, subtitle = loc.subtitle, style = "place" })
				ProgressionService.discover(player, "Place_" .. loc.id, "PlacesFound", Progression.Rewards.Place, "Discovered " .. titleCase(loc.name))
			end
		end
	end
end

function LoreService.init()
	showPage = Remotes.get("ShowPage")
	announce = Remotes.get("Announce")
end

function LoreService.start()
	for _, part in CollectionService:GetTagged("LorePage") do
		setupPage(part)
	end
	CollectionService:GetInstanceAddedSignal("LorePage"):Connect(setupPage)
	Players.PlayerRemoving:Connect(function(player)
		visited[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			checkPlaces()
		end
	end)
end

return LoreService
