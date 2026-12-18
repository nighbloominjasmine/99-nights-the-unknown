--!strict
-- DataService: loads and saves each player's profile (Shared/SaveData).
--
-- Safety rules:
--   * Session locking. A record holds { data, lock = { job, t } }. A server
--     only loads a profile it can lock, and only saves while it still holds
--     the lock, so two servers can never overwrite each other (for example
--     when a player hops servers quickly). A lock older than LOCK_TIMEOUT is
--     from a server that crashed and may be taken over.
--   * Every write is an UpdateAsync that checks the lock inside the transform.
--   * Loaded data always goes through SaveData.sanitize: corrupt or tampered
--     values are repaired, never trusted.
--   * Failed requests retry with backoff. If a profile can't be loaded, the
--     player keeps playing on a temporary profile that is NEVER saved, so a
--     data outage can't wipe real progress.
--   * Autosave every 2 minutes; save and release on leave; save everyone on
--     shutdown (BindToClose).
--
-- In Studio without "Studio Access to API Services", saves fall back to an
-- in-memory store for the session (with a warning).

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Achievements = require(Shared.Achievements)
local Cosmetics = require(Shared.Cosmetics)
local Missions = require(Shared.Missions)
local Remotes = require(Shared.Remotes)
local SaveData = require(Shared.SaveData)
local SessionLock = require(Shared.SessionLock)
local Signal = require(Shared.Signal)

local STORE_NAME = SaveData.StoreName
local LOCK_TIMEOUT = 1800
local AUTOSAVE_SECONDS = 120
local LOAD_ATTEMPTS = 7

local JOB = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)

local DataService = {
	-- (player, profile) once a profile is ready (saved or temporary)
	Loaded = Signal.new() :: Signal.Signal<Player, SaveData.Profile>,
}

local KNOWN: SaveData.Known = {
	achievements = Achievements.byId,
	missions = Missions.byId,
	cosmetics = Cosmetics.byId,
	cosmeticDefaults = Cosmetics.Defaults,
}

type Session = {
	profile: SaveData.Profile,
	saving: boolean, -- false for temporary profiles and after losing the lock
	lastSaveClock: number,
	closing: boolean,
}

local sessions: { [Player]: Session } = {}
local notify: RemoteEvent

------------------------------------------------------------------------------
-- Store backends
------------------------------------------------------------------------------

type Store = {
	real: boolean,
	update: (key: string, transform: (old: any) -> any) -> (boolean, any),
}

local function realStore(ds: DataStore): Store
	return {
		real = true,
		update = function(key: string, transform: (old: any) -> any): (boolean, any)
			return pcall(function()
				return ds:UpdateAsync(key, function(old: any)
					return transform(old)
				end)
			end)
		end,
	}
end

-- Copies through JSON so the mock behaves like a real store (no shared
-- tables, same type restrictions).
local function memoryStore(): Store
	local data: { [string]: string } = {}
	return {
		real = false,
		update = function(key: string, transform: (old: any) -> any): (boolean, any)
			return pcall(function()
				local old = if data[key] then HttpService:JSONDecode(data[key]) else nil
				local new = transform(old)
				if new == nil then
					return old
				end
				data[key] = HttpService:JSONEncode(new)
				return HttpService:JSONDecode(data[key])
			end)
		end,
	}
end

local store: Store

local function pickStore(): Store
	local ok, ds = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok and ds then
		if RunService:IsStudio() then
			-- Probe: without API access every request fails in Studio.
			local probeOk = pcall(function()
				(ds :: DataStore):GetAsync("__probe")
			end)
			if not probeOk then
				warn("[DataService] DataStores aren't available in this Studio session (turn on Studio Access to API Services to test real saving). Using in-memory saves.")
				return memoryStore()
			end
		end
		return realStore(ds :: DataStore)
	end
	warn("[DataService] DataStoreService unavailable; using in-memory saves. Progress will not persist.")
	return memoryStore()
end

local function waitForBudget()
	if not store.real then
		return
	end
	local deadline = os.clock() + 10
	while os.clock() < deadline do
		local ok, budget = pcall(function()
			return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.UpdateAsync)
		end)
		if not ok or budget > 0 then
			return
		end
		task.wait(1)
	end
end

local function keyFor(userId: number): string
	return SaveData.keyFor(userId)
end

------------------------------------------------------------------------------
-- Load / save
------------------------------------------------------------------------------

local function load(player: Player)
	local key = keyFor(player.UserId)
	local now = os.time()
	local locked = false
	for attempt = 1, LOAD_ATTEMPTS do
		if not player.Parent then
			return
		end
		waitForBudget()
		local acquired = false
		local ok, record = store.update(key, function(old: any)
			local rec, got = SessionLock.acquire(old, JOB, os.time(), LOCK_TIMEOUT)
			acquired = got
			return rec
		end)
		if ok and acquired then
			local data = if typeof(record) == "table" then record.data else nil
			local profile = SaveData.sanitize(data, now, KNOWN)
			profile.lastJoin = now
			if not player.Parent then
				-- Left while loading: release the lock we just took.
				store.update(key, function(old: any)
					local rec = SessionLock.write(old, JOB, os.time(), if typeof(old) == "table" then old.data else nil, true)
					return rec
				end)
				return
			end
			sessions[player] = { profile = profile, saving = true, lastSaveClock = os.clock(), closing = false }
			player:SetAttribute("DataLoaded", true)
			DataService.Loaded:Fire(player, profile)
			return
		end
		locked = ok and not acquired
		-- Locked: the old server is probably saving right now. Errors: back off.
		task.wait(if locked then 5 else math.min(2 ^ attempt, 20))
	end

	if not player.Parent then
		return
	end
	-- Couldn't load. Play on a temporary profile that is never saved, so the
	-- real save can't be overwritten.
	local profile = SaveData.default(now, KNOWN)
	sessions[player] = { profile = profile, saving = false, lastSaveClock = os.clock(), closing = false }
	player:SetAttribute("DataLoaded", true)
	notify:FireClient(player, {
		text = if locked
			then "Your save is still open in another server. Progress this session won't be saved. Rejoin in a minute to fix it."
			else "Couldn't reach Roblox's save service. Progress this session won't be saved.",
		kind = "danger",
	})
	DataService.Loaded:Fire(player, profile)
end

-- Saves; with `release` also unlocks for the next server.
local function save(player: Player, release: boolean): boolean
	local session = sessions[player]
	if not session or not session.saving then
		return false
	end
	local profile = session.profile
	local nowClock = os.clock()
	profile.playSeconds += nowClock - session.lastSaveClock
	session.lastSaveClock = nowClock
	profile.lastJoin = os.time()

	for attempt = 1, 4 do
		waitForBudget()
		local lost = false
		local ok = store.update(keyFor(player.UserId), function(old: any)
			-- If another server took over, `lost` is set and nothing is written.
			local rec, l = SessionLock.write(old, JOB, os.time(), profile, release)
			lost = l
			return rec
		end)
		if ok then
			if lost then
				session.saving = false
				warn("[DataService] Lost the session lock for " .. player.UserId .. "; saving stopped.")
				if player.Parent and not release then
					player:Kick("Your profile was opened in another server.")
				end
				return false
			end
			return true
		end
		task.wait(math.min(2 ^ attempt, 10))
	end
	warn("[DataService] Save failed for " .. player.UserId)
	return false
end

------------------------------------------------------------------------------
-- Public API
------------------------------------------------------------------------------

function DataService.get(player: Player): SaveData.Profile?
	local s = sessions[player]
	return if s then s.profile else nil
end

-- Waits (up to `timeout` seconds) for the player's profile to load.
function DataService.waitFor(player: Player, timeout: number): SaveData.Profile?
	local deadline = os.clock() + timeout
	while player.Parent and os.clock() < deadline do
		local s = sessions[player]
		if s then
			return s.profile
		end
		task.wait(0.25)
	end
	local s = sessions[player]
	return if s then s.profile else nil
end

-- Saves right now (used after a Robux purchase). True only if it was written.
function DataService.saveNow(player: Player): boolean
	local s = sessions[player]
	if not s or not s.saving then
		return false
	end
	return save(player, false)
end

function DataService.isSaving(player: Player): boolean
	local s = sessions[player]
	return s ~= nil and s.saving
end

function DataService.init()
	notify = Remotes.get("Notify")
	store = pickStore()
end

function DataService.start()
	local function onPlayer(player: Player)
		task.spawn(load, player)
	end
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerAdded:Connect(onPlayer)

	Players.PlayerRemoving:Connect(function(player)
		local s = sessions[player]
		if s and not s.closing then
			s.closing = true
			save(player, true)
		end
		sessions[player] = nil
	end)

	-- Autosave, staggered so requests don't bunch up.
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS / math.max(1, #Players:GetPlayers()))
			local oldest: Player? = nil
			local oldestT = math.huge
			for player, s in sessions do
				if s.saving and not s.closing and s.lastSaveClock < oldestT then
					oldest, oldestT = player, s.lastSaveClock
				end
			end
			if oldest and os.clock() - oldestT >= AUTOSAVE_SECONDS * 0.9 then
				save(oldest, false)
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for player, s in sessions do
			if not s.closing then
				s.closing = true
				pending += 1
				task.spawn(function()
					save(player, true)
					pending -= 1
				end)
			end
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

return DataService
