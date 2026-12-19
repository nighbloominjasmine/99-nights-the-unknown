--!strict
-- ProgressionService: turns what players do into XP, levels, missions,
-- achievements and cosmetic unlocks, all inside the saved profile.
--
-- Everything is decided here from server-side events (Stats.add calls from
-- other services, night results from DayNightService). The client only
-- receives snapshots, and can only ask to equip a cosmetic it has unlocked or
-- to reroll a mission (with a cooldown).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Achievements = require(Shared.Achievements)
local Cosmetics = require(Shared.Cosmetics)
local Missions = require(Shared.Missions)
local Progression = require(Shared.Progression)
local Remotes = require(Shared.Remotes)
local SaveData = require(Shared.SaveData)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local Stats = require(script.Parent.Parent.Stats)
local Leaderboard = require(script.Parent.Parent.Leaderboard)

local DataService = require(script.Parent.DataService)
local DayNightService = require(script.Parent.DayNightService)
local Guard = require(script.Parent.Parent.Guard)

local R = Progression.Rewards
local ProgressionService = {}

local notify: RemoteEvent
local announce: RemoteEvent
local profileSync: RemoteEvent
local xpGain: RemoteEvent
local limiter = RateLimiter.new(4)
local rng = Random.new()

-- XP for each unit of a stat. Gathering pays per item.
local XP_PER_STAT: { [string]: number } = {
	Gathered_Wood = R.Gather,
	Gathered_Stone = R.Gather,
	Gathered_Fiber = R.Gather,
	Gathered_Berries = R.Gather,
	StructuresBuilt = R.Build,
	ItemsCrafted = R.Craft,
	Revives = R.Revive,
	SurvivorsRescued = R.Rescue,
	Kills_Watcher = R.KillWatcher,
	Kills_Crawler = R.KillCrawler,
	Kills_Mimic = R.KillMimic,
	KingsSlain = R.KillKing,
	CluesFound = R.Clue,
	Hunted = R.Hunt,
}

local REASONS: { [string]: string } = {
	Revives = "Revived a teammate",
	SurvivorsRescued = "Rescued a survivor",
	Kills_Watcher = "Killed a Watcher",
	Kills_Crawler = "Killed a Crawler",
	Kills_Mimic = "Killed a Mimic",
	KingsSlain = "The Forest King falls",
	CluesFound = "Found a signal source",
	Hunted = "Hunting",
}

-- Stats reported before a profile finished loading.
local pending: { [Player]: { [string]: number } } = {}
local syncQueued: { [Player]: boolean } = {}

------------------------------------------------------------------------------
-- Snapshots and attributes
------------------------------------------------------------------------------

local function levelOf(profile: SaveData.Profile): number
	return (Progression.fromXp(profile.xp))
end

local function applyCosmetics(player: Player, profile: SaveData.Profile)
	local title = Cosmetics.byId[profile.cosmetics.equipped.Title or ""]
	local beam = Cosmetics.byId[profile.cosmetics.equipped.Flashlight or ""]
	player:SetAttribute("Title", if title then title.text else "")
	player:SetAttribute("BeamColor", if beam then Cosmetics.color(beam) else nil)
end

local function sendSync(player: Player)
	syncQueued[player] = nil
	local profile = DataService.get(player)
	if not profile or not player.Parent then
		return
	end
	local level, into, need = Progression.fromXp(profile.xp)
	player:SetAttribute("Level", level)
	local missions = {}
	for _, m in profile.missions do
		table.insert(missions, {
			id = m.id,
			text = Missions.describe(m),
			progress = Missions.progress(m, profile.stats),
			goal = m.goal,
			xp = m.xp,
		})
	end
	local unlocked = {}
	for _, def in Cosmetics.list do
		if Cosmetics.isUnlocked(def, level, profile.achievements, profile.cosmetics.owned) then
			table.insert(unlocked, def.id)
		end
	end
	profileSync:FireClient(player, {
		level = level,
		xp = profile.xp,
		into = into,
		need = need,
		stats = table.clone(profile.stats),
		achievements = table.clone(profile.achievements),
		missions = missions,
		rerollIn = math.max(0, profile.missionRerollAt - os.time()),
		equipped = table.clone(profile.cosmetics.equipped),
		unlocked = unlocked,
		saving = DataService.isSaving(player),
		settings = table.clone(profile.settings),
	})
end

local function queueSync(player: Player)
	if not syncQueued[player] then
		syncQueued[player] = true
		task.delay(0.4, sendSync, player)
	end
end

------------------------------------------------------------------------------
-- XP, achievements, missions
------------------------------------------------------------------------------

local function context(player: Player, profile: SaveData.Profile): Missions.Context
	return { level = levelOf(profile), team = #Players:GetPlayers() >= 2, stats = profile.stats }
end

local function rand(n: number): number
	return rng:NextInteger(1, n)
end

local addStatRaw: (Player, SaveData.Profile, string, number) -> ()

-- This run's totals (this server only, never saved): the ending's result
-- screen shows them. Keyed by UserId so leaving and rejoining keeps them.
local runTotals: { [number]: { [string]: number } } = {}

local function addRun(player: Player, stat: string, amount: number)
	local t = runTotals[player.UserId]
	if not t then
		t = {}
		runTotals[player.UserId] = t
	end
	t[stat] = (t[stat] or 0) + amount
end

local function awardXp(player: Player, profile: SaveData.Profile, amount: number, reason: string?)
	if amount <= 0 then
		return
	end
	addRun(player, "XP", math.floor(amount))
	local before = levelOf(profile)
	profile.xp += math.floor(amount)
	local after = levelOf(profile)
	if reason then
		xpGain:FireClient(player, { amount = math.floor(amount), reason = reason })
	end
	if after > before then
		-- Name what the new level unlocked.
		local unlockedNames = {}
		for _, def in Cosmetics.list do
			if def.level and def.level > before and def.level <= after then
				table.insert(unlockedNames, def.name .. " (" .. string.lower(def.slot) .. ")")
			end
		end
		announce:FireClient(player, {
			title = "LEVEL " .. after,
			subtitle = if #unlockedNames > 0 then "Unlocked: " .. table.concat(unlockedNames, ", ") else "The forest notices you're still here.",
			style = "dawn",
		})
		for _, other in Players:GetPlayers() do
			if other ~= player then
				notify:FireClient(other, { text = string.format("%s reached level %d.", player.DisplayName, after), kind = "info" })
			end
		end
	end
end

local function checkAchievements(player: Player, profile: SaveData.Profile)
	for _, def in Achievements.newlyUnlocked(profile.stats, profile.achievements) do
		profile.achievements[def.id] = os.time()
		local reward = ""
		for _, c in Cosmetics.list do
			if c.achievement == def.id then
				reward = "  ·  Unlocked " .. c.name .. " (" .. string.lower(c.slot) .. ")"
			end
		end
		notify:FireClient(player, { text = "Achievement: " .. def.name .. "  ·  +" .. def.xp .. " XP" .. reward, kind = "success" })
		awardXp(player, profile, def.xp, nil)
	end
end

local function checkMissions(player: Player, profile: SaveData.Profile)
	local i = 1
	while i <= #profile.missions do
		local m = profile.missions[i]
		if Missions.progress(m, profile.stats) >= m.goal then
			table.remove(profile.missions, i)
			notify:FireClient(player, { text = "Mission complete: " .. Missions.describe(m) .. "  ·  +" .. m.xp .. " XP", kind = "success" })
			awardXp(player, profile, m.xp, nil)
			addStatRaw(player, profile, "MissionsCompleted", 1)
		else
			i += 1
		end
	end
	Missions.fill(profile.missions, rand, context(player, profile))
end

addStatRaw = function(player: Player, profile: SaveData.Profile, stat: string, amount: number)
	profile.stats[stat] = math.min((profile.stats[stat] or 0) + amount, SaveData.MaxStatValue)
	addRun(player, stat, amount)
	local per = XP_PER_STAT[stat]
	if per then
		awardXp(player, profile, per * amount, REASONS[stat])
	end
	checkAchievements(player, profile)
	queueSync(player)
end

local function onAdd(player: Player, stat: string, amount: number)
	local profile = DataService.get(player)
	if not profile then
		local p = pending[player] or {}
		pending[player] = p
		p[stat] = (p[stat] or 0) + amount
		return
	end
	addStatRaw(player, profile, stat, amount)
	checkMissions(player, profile)
end

local function onMax(player: Player, stat: string, value: number)
	local profile = DataService.get(player)
	if profile and value > (profile.stats[stat] or 0) then
		profile.stats[stat] = math.floor(value)
		checkAchievements(player, profile)
		queueSync(player)
		if stat == "BestNight" then
			Leaderboard.submit(player.UserId, value)
		end
	end
end

------------------------------------------------------------------------------
-- Nights
------------------------------------------------------------------------------

type NightRecord = { downed: boolean, died: boolean }
local tonight: { [Player]: NightRecord } = {}
local nightEvent = ""
local nightOpenUntil = 0 -- players joining before this still count for tonight

local function onNightStarted(night: number)
	tonight = {}
	for _, player in Players:GetPlayers() do
		tonight[player] = { downed = false, died = false }
		Stats.max(player, "BestNight", night)
	end
	nightOpenUntil = os.clock() + 60
	task.delay(4, function()
		local e = Workspace:GetAttribute("ActiveEvent")
		nightEvent = if typeof(e) == "string" then e else ""
	end)
end

local function onNightEnded(night: number)
	for player, rec in tonight do
		local profile = DataService.get(player)
		if not player.Parent or not profile or rec.died then
			continue
		end
		local xp = R.NightSurvivedBase + R.NightSurvivedPerNight * night
		local parts = { "Survived night " .. night }
		addStatRaw(player, profile, "NightsSurvived", 1)
		if not rec.downed then
			addStatRaw(player, profile, "CleanNights", 1)
			xp += R.CleanNightBonus
			table.insert(parts, "untouched")
		end
		if nightEvent ~= "" then
			addStatRaw(player, profile, "EventsSurvived", 1)
			xp += R.EventNightBonus
		end
		awardXp(player, profile, xp, table.concat(parts, ", "))
		checkMissions(player, profile)
	end
	tonight = {}
	nightEvent = ""
end

------------------------------------------------------------------------------
-- Requests
------------------------------------------------------------------------------

local function onEquip(player: Player, slot: unknown, id: unknown)
	if not limiter:allow(player) or typeof(slot) ~= "string" or typeof(id) ~= "string" then
		return
	end
	local profile = DataService.get(player)
	local def = Cosmetics.byId[id]
	if not profile or not def or def.slot ~= slot then
		return
	end
	if not Cosmetics.isUnlocked(def, levelOf(profile), profile.achievements, profile.cosmetics.owned) then
		notify:FireClient(player, { text = "You haven't unlocked that yet.", kind = "warning" })
		return
	end
	profile.cosmetics.equipped[slot] = id
	applyCosmetics(player, profile)
	queueSync(player)
end

local function onMission(player: Player, action: unknown, index: unknown)
	if not limiter:allow(player) or action ~= "reroll" or typeof(index) ~= "number" then
		return
	end
	local profile = DataService.get(player)
	if not profile or not profile.missions[index] then
		return
	end
	local now = os.time()
	if now < profile.missionRerollAt then
		notify:FireClient(player, { text = string.format("You can swap a mission again in %d min.", math.ceil((profile.missionRerollAt - now) / 60)), kind = "warning" })
		return
	end
	local exclude: { [string]: boolean } = {}
	for _, m in profile.missions do
		exclude[m.id] = true
	end
	local replacement = Missions.roll(rand, exclude, context(player, profile))
	if replacement then
		profile.missions[index] = replacement
		profile.missionRerollAt = now + Missions.RerollCooldown
	end
	queueSync(player)
end

------------------------------------------------------------------------------

function ProgressionService.init()
	notify = Remotes.get("Notify")
	announce = Remotes.get("Announce")
	profileSync = Remotes.get("ProfileSync")
	xpGain = Remotes.get("XpGain")
	Stats.setHandlers(onAdd, onMax)
	Guard.connect("EquipCosmetic", 10, onEquip)
	Guard.connect("MissionAction", 6, onMission)
	local settingsLimiter = RateLimiter.new(2)
	Guard.connect("SaveSettings", 5, function(player: Player, raw: unknown)
		local profile = DataService.get(player)
		if profile and settingsLimiter:allow(player) then
			profile.settings = SaveData.sanitizeSettings(raw)
		end
	end)
end

-- A one-off find (a diary page, a place): sets `key` in the saved stats the
-- first time, counts it in `counter` and pays XP. Returns true if it was new.
function ProgressionService.discover(player: Player, key: string, counter: string, xp: number, reason: string): boolean
	local profile = DataService.get(player)
	if not profile or (profile.stats[key] or 0) > 0 then
		return false
	end
	profile.stats[key] = 1
	awardXp(player, profile, xp, reason)
	addStatRaw(player, profile, counter, 1)
	checkMissions(player, profile)
	return true
end

-- What this player did in this run on this server (stat -> amount, plus XP).
function ProgressionService.runStats(player: Player): { [string]: number }
	return table.clone(runTotals[player.UserId] or {})
end

-- Is this player's saved profile loaded yet? (Finds made before that can't
-- be saved, so callers wait.)
function ProgressionService.isLoaded(player: Player): boolean
	return DataService.get(player) ~= nil
end

-- Has this player found `key` before (in any run)?
function ProgressionService.has(player: Player, key: string): boolean
	local profile = DataService.get(player)
	return profile ~= nil and (profile.stats[key] or 0) > 0
end

-- Pays XP directly, with a reason shown to the player.
function ProgressionService.reward(player: Player, xp: number, reason: string)
	local profile = DataService.get(player)
	if profile then
		awardXp(player, profile, xp, reason)
		queueSync(player)
	end
end

-- After something outside progression changed the profile's cosmetics
-- (a purchase): re-apply them and send a fresh snapshot.
function ProgressionService.refresh(player: Player)
	local profile = DataService.get(player)
	if profile then
		applyCosmetics(player, profile)
		queueSync(player)
	end
end

function ProgressionService.start()
	DataService.Loaded:Connect(function(player: Player, profile: SaveData.Profile)
		-- Stats earned while loading.
		local early = pending[player]
		pending[player] = nil
		for stat, amount in early or {} do
			addStatRaw(player, profile, stat, amount)
		end
		-- New achievements added in an update may already be earned.
		checkAchievements(player, profile)
		checkMissions(player, profile)
		applyCosmetics(player, profile)
		sendSync(player)
	end)

	DayNightService.NightStarted:Connect(onNightStarted)
	DayNightService.NightEnded:Connect(onNightEnded)
	DayNightService.RunCompleted:Connect(function()
		for _, player in Players:GetPlayers() do
			local profile = DataService.get(player)
			if profile then
				addStatRaw(player, profile, "RunsCompleted", 1)
				awardXp(player, profile, R.RunComplete, "You survived 99 nights")
			end
		end
	end)

	local function onPlayer(player: Player)
		if DayNightService.isNight() and os.clock() < nightOpenUntil then
			tonight[player] = { downed = false, died = false }
		end
		player.CharacterAdded:Connect(function(character)
			local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
			if humanoid then
				humanoid.Died:Connect(function()
					local rec = tonight[player]
					if rec then
						rec.died = true
					end
				end)
			end
		end)
		player:GetAttributeChangedSignal("Downed"):Connect(function()
			local rec = tonight[player]
			if rec and player:GetAttribute("Downed") == true then
				rec.downed = true
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		pending[player] = nil
		syncQueued[player] = nil
		tonight[player] = nil
		limiter:forget(player)
	end)
end

return ProgressionService
