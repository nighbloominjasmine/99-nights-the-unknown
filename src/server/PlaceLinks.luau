--!strict
-- PlaceLinks: finds the other place of this experience (the lobby finds the
-- forest, the forest finds the lobby). Used by both places' servers.
--
-- Config.Lobby.GamePlaceId / LobbyPlaceId win when set. Otherwise, if the
-- experience has exactly two places, the other one is the answer. Returns
-- nil in Studio (teleports don't work there) or when it can't tell.

local AssetService = game:GetService("AssetService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local PlaceLinks = {}

local found: number? = nil
local lastTry = -math.huge

local function lookUp(): number?
	local ids: { number } = {}
	local ok, err = pcall(function()
		local pages = AssetService:GetGamePlacesAsync() :: any -- StandardPages
		while true do
			for _, place in pages:GetCurrentPage() do
				local id = (place :: any).PlaceId
				if typeof(id) == "number" and id ~= game.PlaceId then
					table.insert(ids, id)
				end
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	if not ok then
		warn("[PlaceLinks] couldn't list this experience's places: " .. tostring(err))
		return nil
	end
	if #ids == 1 then
		return ids[1]
	end
	if #ids > 1 then
		warn(string.format("[PlaceLinks] this experience has %d other places; set Config.Lobby.GamePlaceId and LobbyPlaceId", #ids))
	end
	return nil -- 0 others: a single-place experience, no lobby
end

-- `configured` is Config.Lobby.GamePlaceId or Config.Lobby.LobbyPlaceId.
function PlaceLinks.other(configured: number): number?
	if RunService:IsStudio() or game.PlaceId == 0 then
		return nil
	end
	if configured ~= 0 then
		return configured
	end
	if found then
		return found
	end
	-- Don't hammer the web API when it's down: try at most every 30 s.
	if os.clock() - lastTry < 30 then
		return nil
	end
	lastTry = os.clock()
	found = lookUp()
	return found
end

function PlaceLinks.gamePlace(): number?
	return PlaceLinks.other(Config.Lobby.GamePlaceId)
end

function PlaceLinks.lobbyPlace(): number?
	return PlaceLinks.other(Config.Lobby.LobbyPlaceId)
end

return PlaceLinks
