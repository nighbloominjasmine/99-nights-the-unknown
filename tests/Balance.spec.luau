-- luau tests/Balance.spec.luau
-- The design's promises, checked against the real Config and the real
-- scaling formulas (Shared/Scaling, the same code the server runs). If a
-- tuning change breaks a promise, this fails and says which.
local Config = require("../src/shared/Config")
local Locations = require("../src/shared/Locations")
local MonsterTypes = require("../src/shared/MonsterTypes")
local Sanity = require("../src/shared/Sanity")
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

-- Sanity ---------------------------------------------------------------------
local SN = Config.Sanity
local function ctx(over: { [string]: any }): Sanity.Context
	local c: Sanity.Context = {
		night = true,
		nightNumber = 1,
		totalNights = T.TotalNights,
		nearFire = false,
		flashlight = false,
		teammateNear = false,
		threat = 0,
		unease = 1,
		event = nil,
	}
	for k, v in over do
		(c :: any)[k] = v
	end
	return c
end
local function afterNight(c: Sanity.Context): number
	return SN.Spawn + Sanity.rate(c, SN) * T.NightLength
end
for night = 1, 10 do
	local left = afterNight(ctx({ nightNumber = night, flashlight = true }))
	check(left > SN.MutterBelow, string.format("early nights (1-10): a flashlight alone keeps you from muttering all night (night %d: %.0f left)", night, left))
end
local lateTeam = afterNight(ctx({ nightNumber = T.TotalNights, flashlight = true, teammateNear = true }))
check(lateTeam > SN.MutterBelow, string.format("night 99: a teammate and a flashlight keep you together all night (%.0f left)", lateTeam))
local lateAlone = afterNight(ctx({ nightNumber = T.TotalNights, flashlight = true }))
check(lateAlone < lateTeam, "late nights are worse alone than together")
local darkFirst = afterNight(ctx({ nightNumber = 1 }))
check(darkFirst < 50, string.format("a whole first night alone in the dark costs you more than half your mind (%.0f left)", darkFirst))
local fireRestore = 100 / Sanity.rate(ctx({ nearFire = true }), SN)
check(fireRestore > 0 and fireRestore <= 120, string.format("a fire brings you back from 0 to 100 within 2 minutes (%.0f s)", fireRestore))
local dayRestore = (60 - SN.MutterBelow) / Sanity.rate(ctx({ night = false }), SN)
check(dayRestore > 0 and dayRestore <= T.DayLength, string.format("one day in the open brings you back from muttering to steady (%.0f s)", dayRestore))
local hunted = -100 / Sanity.rate(ctx({ nightNumber = T.TotalNights, threat = 1 }), SN)
check(hunted > 0 and hunted <= 120, string.format("night 99, dark, something on top of you: your mind is gone within 2 minutes (%.0f s)", hunted))
for _, loc in Locations.list do
	local r = Sanity.rate(ctx({ night = false, unease = loc.unease }), SN)
	-- Even the worst place can't break a full mind in one day.
	check(SN.Spawn + r * T.DayLength > SN.NoRegenBelow, string.format("%s by day doesn't break a full mind (%.0f left)", loc.id, SN.Spawn + r * T.DayLength))
	local night = afterNight(ctx({ nightNumber = 1, flashlight = true, unease = loc.unease }))
	note("sanity: night 1 with a flashlight at %s leaves %.0f", loc.id, math.max(night, 0))
end
for id, mult in SN.EventMult do
	check(mult >= 1 and mult <= 2, "event " .. id .. " makes the night harder on the mind, not impossible")
end
check(SN.RespawnMin > SN.MutterBelow, "a respawn doesn't put you straight back into muttering")
note("sanity: lit night 1 leaves %.0f; lit night 99 alone %.0f, with a teammate %.0f; fire 0-100 in %.0f s", afterNight(ctx({ flashlight = true })), lateAlone, lateTeam, fireRestore)

if failures == 0 then
	print("Balance: ALL CHECKS PASSED")
else
	print(string.format("Balance: %d FAILURES", failures))
	error("Balance.spec failed")
end
