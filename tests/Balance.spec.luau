-- luau tests/Balance.spec.luau
-- The design's promises, checked against the real Config and the real
-- scaling formulas (Shared/Scaling, the same code the server runs). If a
-- tuning change breaks a promise, this fails and says which.
local Config = require("../src/shared/Config")
local MonsterTypes = require("../src/shared/MonsterTypes")
local Scaling = require("../src/shared/Scaling")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end
local function note(fmt: string, ...: any)
	print("  " .. string.format(fmt, ...))
end

local S = Config.Survival
local T = Config.Time
local M = Config.Monsters
local CYCLE = T.DayLength + T.NightLength
local PLAYER_HEALTH = 100 -- Roblox's default Humanoid.MaxHealth, which the game keeps
local SPEAR_DPS = 14 / M.SpearInterval

-- Hunger --------------------------------------------------------------------
local fullBar = 100 / S.HungerDrainPerSecond
local fromSpawn = S.Spawn.Hunger / S.HungerDrainPerSecond
note("hunger: a full bar lasts %.0f s (%.2f day/night cycles); spawn hunger lasts %.0f s", fullBar, fullBar / CYCLE, fromSpawn)
check(fromSpawn >= CYCLE, "you must survive the first full day and night without finding food")
check(fullBar >= CYCLE and fullBar <= 2.5 * CYCLE, "a full stomach lasts one to two and a half cycles (food matters, but isn't a chore)")
local starve = PLAYER_HEALTH / S.StarvingDamagePerSecond
check(starve >= 45, "starving takes at least 45 s from full health, time to find food (" .. starve .. ")")

-- Flashlight ----------------------------------------------------------------
local battery = 100 / S.BatteryDrainPerSecond
note("flashlight: %.0f s per charge (a night is %d s)", battery, T.NightLength)
check(battery >= T.NightLength, "a full battery lasts a whole night")

-- Stamina -------------------------------------------------------------------
local sprintTime = 100 / S.StaminaDrainPerSecond
local sprintDistance = sprintTime * S.SprintSpeed
note("sprint: %.1f s, %.0f studs from full stamina", sprintTime, sprintDistance)
check(sprintDistance >= 80, "a full sprint covers at least 80 studs (enough to reach light from the treeline)")

-- Cold ----------------------------------------------------------------------
-- TempOffset range from the NightPlanner: rng.range(-6, 4) - night/99*4 - (storm and 6).
local function worstOffset(night: number): number
	return -6 - night / T.TotalNights * 4 - 6
end
for night = 1, 10 do
	local ambient = Scaling.nightAmbientWarmth(S, night, T.TotalNights, worstOffset(night))
	check(ambient >= S.FreezingBelow, "early nights (1-10) can't freeze you, even in a storm (night " .. night .. ": " .. ambient .. ")")
end
local late = Scaling.nightAmbientWarmth(S, T.TotalNights, T.TotalNights, worstOffset(T.TotalNights))
check(late < S.FreezingBelow, "late storm nights are cold enough to freeze: fire matters")
local toFreeze = (S.Spawn.Warmth - S.FreezingBelow) / S.WarmthChangePerSecond
local freezeToDeath = toFreeze + PLAYER_HEALTH / S.FreezingDamagePerSecond
note("cold: worst night-99 ambient %.0f; from comfortable it takes %.0f s to start freezing, %.0f s to die", late, toFreeze, freezeToDeath)
check(toFreeze >= 40, "at least 40 s of warning before freezing starts")
check(S.CampfireWarmth >= S.RegenMinWarmth, "a fire is warm enough to heal by")

-- Monsters ------------------------------------------------------------------
local ATTACK_MULTS = { 1, 1.2, 1.4 } -- normal hit, charge/ambush, King's slam
for night = 1, T.TotalNights do
	for _, kind in MonsterTypes.list do
		local stats = Scaling.monster(kind, night, T.TotalNights, 6, M)
		for _, mult in ATTACK_MULTS do
			check(stats.damage * mult < PLAYER_HEALTH, string.format("no single hit downs a healthy player (%s night %d x%.1f = %.0f)", kind.id, night, mult, stats.damage * mult))
		end
	end
end
local watcher = MonsterTypes.byId.Watcher
for night = 1, T.TotalNights do
	local w = Scaling.monster(watcher, night, T.TotalNights, 1, M)
	check(watcher.chaseSpeed * w.speedMult < S.SprintSpeed, "a Watcher can always be outrun by sprinting (night " .. night .. ")")
end
local crawler = MonsterTypes.byId.Crawler
check(crawler.chaseSpeed > S.WalkSpeed, "a Crawler catches anyone who only walks")
local lastWatcher = Scaling.monster(watcher, T.TotalNights, T.TotalNights, 1, M)
note("Watcher chase: %.1f studs/s on night 99 (%.1f under a Blood Moon); sprint is %d", watcher.chaseSpeed * lastWatcher.speedMult, watcher.chaseSpeed * lastWatcher.speedMult * 1.2, S.SprintSpeed)

-- The Forest King: a real fight, not a wall, alone or with a full camp.
local king = MonsterTypes.byId.King
for _, night in M.KingNights do
	for players = 1, 6 do
		local hp = Scaling.monster(king, night, T.TotalNights, players, M).health
		local seconds = hp / (SPEAR_DPS * players)
		if players == 1 or players == 6 then
			note("King on night %d with %d player(s): %.0f health, %.0f s of non-stop spear hits", night, players, hp, seconds)
		end
		check(seconds >= 20, string.format("the King lasts at least 20 s of perfect hits (night %d, %d players: %.0f s)", night, players, seconds))
		check(seconds <= 240, string.format("the King dies within 4 min of perfect hits (night %d, %d players: %.0f s)", night, players, seconds))
	end
end

if failures == 0 then
	print("Balance: ALL CHECKS PASSED")
else
	print(string.format("Balance: %d FAILURES", failures))
	error("Balance.spec failed")
end
