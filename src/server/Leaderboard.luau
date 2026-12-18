--!strict
-- Leaderboard: the furthest night each survivor has reached, kept in an
-- OrderedDataStore. Forest servers write it (only ever from the server's own
-- night count, never from a client); the lobby reads the top 10 for its
-- board. Used by both places.

local DataStoreService = game:GetService("DataStoreService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local SaveData = require(Shared.SaveData)

local Leaderboard = {}

export type Entry = { userId: number, night: number }

local FLUSH_SECONDS = 30
local MAX_NIGHT = 999

local store: OrderedDataStore? = nil
local storeTried = false
local pending: { [number]: number } = {}

local function getStore(): OrderedDataStore?
	if not storeTried then
		storeTried = true
		local ok, ds = pcall(function()
			return DataStoreService:GetOrderedDataStore(SaveData.LeaderboardName)
		end)
		if ok then
			store = ds
		else
			warn("[Leaderboard] ordered store unavailable: " .. tostring(ds))
		end
	end
	return store
end

-- Remember a new best; written within FLUSH_SECONDS (batched, so a busy
-- night can't blow the DataStore budget).
function Leaderboard.submit(userId: number, night: number)
	if userId <= 0 or night ~= night then
		return -- Studio test players have negative ids
	end
	local n = math.clamp(math.floor(night), 0, MAX_NIGHT)
	pending[userId] = math.max(pending[userId] or 0, n)
end

local function flush()
	local s = getStore()
	if not s then
		table.clear(pending)
		return
	end
	local batch = pending
	pending = {}
	for userId, night in batch do
		local ok, err = pcall(function()
			local transform = function(old: any): any
				local current = if typeof(old) == "number" then old else 0
				if night <= current then
					return nil -- keep the higher score; no write
				end
				return night
			end
			s:UpdateAsync(tostring(userId), transform :: any)
		end)
		if not ok then
			warn("[Leaderboard] write failed: " .. tostring(err))
			pending[userId] = math.max(pending[userId] or 0, night) -- try again next flush
		end
	end
end

-- The best `count` survivors, highest night first. Empty on failure.
function Leaderboard.top(count: number): ({ Entry }, boolean)
	local s = getStore()
	if not s then
		return {}, false
	end
	local list: { Entry } = {}
	local ok, err = pcall(function()
		local pages = s:GetSortedAsync(false, math.clamp(count, 1, 100))
		for _, item in pages:GetCurrentPage() do
			local id = tonumber((item :: any).key)
			local value = (item :: any).value
			if id and typeof(value) == "number" then
				table.insert(list, { userId = id, night = value })
			end
		end
	end)
	if not ok then
		warn("[Leaderboard] read failed: " .. tostring(err))
	end
	return list, ok
end

-- Forest servers: write batches in the background, and once more at shutdown.
function Leaderboard.start()
	task.spawn(function()
		while true do
			task.wait(FLUSH_SECONDS)
			if next(pending) then
				flush()
			end
		end
	end)
	game:BindToClose(function()
		if next(pending) then
			flush()
		end
	end)
end

return Leaderboard
