-- luau tests/Progression.spec.luau
-- Levels, achievements, missions, cosmetics and the save-data sanitizer.

local Progression = require("../src/shared/Progression")
local Achievements = require("../src/shared/Achievements")
local Missions = require("../src/shared/Missions")
local Cosmetics = require("../src/shared/Cosmetics")
local SaveData = require("../src/shared/SaveData")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

------------------------------------------------------------------------------
-- Levels
------------------------------------------------------------------------------
check(Progression.fromXp(0) == 1, "0 XP = level 1")
check(Progression.fromXp(-50) == 1, "negative XP = level 1")
check(Progression.fromXp(0 / 0) == 1, "NaN XP = level 1")
check(Progression.need(1) == 100, "level 1 -> 2 needs 100")
local L, into, need = Progression.fromXp(99)
check(L == 1 and into == 99 and need == 100, "99 XP: level 1, 99/100")
L = Progression.fromXp(100)
check(L == 2, "100 XP: level 2")
local increasing = true
local last = 0
for level = 1, 99 do
	local n = Progression.need(level)
	if n <= last then
		increasing = false
	end
	last = n
	-- totalFor and fromXp agree at every boundary
	local total = Progression.totalFor(level + 1)
	local l1 = Progression.fromXp(total)
	local l0 = Progression.fromXp(total - 1)
	if l1 ~= level + 1 or l0 ~= level then
		increasing = false
		print("boundary mismatch at level " .. level)
	end
end
check(increasing, "each level costs more, and level boundaries are exact")
local maxL, _, maxNeed = Progression.fromXp(1e12)
check(maxL == Progression.MaxLevel and maxNeed == 0, "capped at max level")
local toMax = Progression.totalFor(Progression.MaxLevel)
print(string.format("  XP to reach level 10: %d, 50: %d, 100: %d", Progression.totalFor(10), Progression.totalFor(50), toMax))
-- A full 99-night run (no kills, no missions) should be worth roughly a few levels
local runXp = 0
for night = 1, 99 do
	runXp += Progression.Rewards.NightSurvivedBase + Progression.Rewards.NightSurvivedPerNight * night
end
runXp += Progression.Rewards.RunComplete
print(string.format("  XP from surviving one full run (nights only): %d -> level %d", runXp, (Progression.fromXp(runXp))))
check(Progression.fromXp(runXp) >= 15 and Progression.fromXp(runXp) <= 40, "one full run lands between level 15 and 40")

------------------------------------------------------------------------------
-- Achievements
------------------------------------------------------------------------------
local ids: { [string]: boolean } = {}
local unique = true
for _, def in Achievements.list do
	if ids[def.id] then
		unique = false
	end
	ids[def.id] = true
end
check(unique, "achievement ids are unique")
local stats = { NightsSurvived = 10, Kills = 1 }
local new = Achievements.newlyUnlocked(stats, {})
local got: { [string]: boolean } = {}
for _, d in new do
	got[d.id] = true
end
check(got.FirstNight and got.Nights10 and got.FirstBlood and not got.Nights50, "unlocks exactly what the stats reach")
check(#Achievements.newlyUnlocked(stats, { FirstNight = 1, Nights10 = 1, FirstBlood = 1 }) == 0, "already unlocked are not repeated")

------------------------------------------------------------------------------
-- Missions
------------------------------------------------------------------------------
local seed = 42
local function rand(n: number): number
	seed = (seed * 16807) % 2147483647
	return seed % n + 1
end
local okFill = true
local sawTeam = false
for _ = 1, 2000 do
	local active = {}
	local team = rand(2) == 1
	local level = rand(10)
	Missions.fill(active, rand, { level = level, team = team, stats = { Gathered_Wood = 7 } })
	if #active ~= Missions.Slots then
		okFill = false
	end
	local seen: { [string]: boolean } = {}
	for _, m in active do
		local def = Missions.byId[m.id]
		if seen[m.id] or not def or not table.find(def.goals, m.goal) then
			okFill = false
		end
		if def and def.needsTeam then
			sawTeam = true
			if not team then
				okFill = false
				print("team mission offered solo: " .. m.id)
			end
		end
		if def and level < (def.minLevel or 1) then
			okFill = false
			print("mission above level: " .. m.id)
		end
		seen[m.id] = true
	end
end
check(okFill, "2,000 fills: 3 unique valid missions, level and team rules respected")
check(sawTeam, "team missions do appear with a team")

local m: Missions.State = { id = "Chop", goal = 20, start = 7, xp = 40 }
check(Missions.progress(m, { Gathered_Wood = 7 }) == 0, "progress starts at 0")
check(Missions.progress(m, { Gathered_Wood = 19 }) == 12, "progress counts from the start value")
check(Missions.progress(m, { Gathered_Wood = 500 }) == 20, "progress is capped at the goal")
check(Missions.describe(m) == "Chop 20 wood", "describe")

------------------------------------------------------------------------------
-- Cosmetics
------------------------------------------------------------------------------
local defaultsOk = true
for slot, id in Cosmetics.Defaults do
	local def = Cosmetics.byId[id]
	if not def or def.slot ~= slot or not Cosmetics.isUnlocked(def, 1, {}, {}) then
		defaultsOk = false
	end
end
check(defaultsOk, "defaults exist, fit their slot and are unlocked at level 1")
for _, def in Cosmetics.list do
	if not (def.level or def.achievement or def.purchase) then
		check(false, def.id .. " has no way to unlock")
	end
	if def.achievement and not Achievements.byId[def.achievement] then
		check(false, def.id .. " needs unknown achievement " .. def.achievement)
	end
end
local ice = Cosmetics.byId.BeamIce
check(not Cosmetics.isUnlocked(ice, 9, {}, {}) and Cosmetics.isUnlocked(ice, 10, {}, {}), "level unlock")
local crimson = Cosmetics.byId.BeamCrimson
check(not Cosmetics.isUnlocked(crimson, 99, {}, {}) and Cosmetics.isUnlocked(crimson, 1, { KingSlayer = 1 }, {}), "achievement unlock")
check(Cosmetics.isUnlocked(crimson, 1, {}, { BeamCrimson = 1 }), "owned unlock")

------------------------------------------------------------------------------
-- Save data
------------------------------------------------------------------------------
local known: SaveData.Known = {
	achievements = Achievements.byId,
	missions = Missions.byId,
	cosmetics = Cosmetics.byId,
	cosmeticDefaults = Cosmetics.Defaults,
}
local NOW = 1_800_000_000

local fresh = SaveData.sanitize(nil, NOW, known)
check(fresh.xp == 0 and fresh.version == SaveData.Version and fresh.cosmetics.equipped.Title == "TitleSurvivor", "nil -> default profile")
check(SaveData.sanitize("garbage", NOW, known).xp == 0, "a string -> default profile")

local good = SaveData.default(NOW - 100, known)
good.xp = 1234
good.stats.Kills = 5
good.achievements.FirstBlood = NOW - 50
good.missions = { { id = "Chop", goal = 20, start = 3, xp = 40 } }
good.cosmetics.equipped.Flashlight = "BeamIce"
good.cosmetics.owned.BeamCrimson = NOW - 10
local back = SaveData.sanitize(good, NOW, known)
check(back.xp == 1234 and back.stats.Kills == 5 and back.achievements.FirstBlood == NOW - 50, "round trip keeps progress")
check(#back.missions == 1 and back.missions[1].start == 3, "round trip keeps missions")
check(back.cosmetics.equipped.Flashlight == "BeamIce" and back.cosmetics.owned.BeamCrimson ~= nil, "round trip keeps cosmetics")
check(back.firstJoin == NOW - 100, "keeps first join")

local bad = {
	xp = 0 / 0,
	stats = { Kills = -5, Wood = 1e30, [1] = 3, Weird = "x", Ok = 2.7 },
	achievements = { FirstBlood = NOW + 999999, Fake = 1 },
	missions = {
		{ id = "Chop", goal = 9999, start = 0, xp = 1 }, -- goal not in the list
		{ id = "Nope", goal = 1 },
		{ id = "Mine", goal = 15, start = -4, xp = 1e9 },
		{ id = "Mine", goal = 30, start = 0, xp = 1 }, -- duplicate
		"junk",
	},
	cosmetics = { equipped = { Title = "BeamIce", Flashlight = "DoesNotExist" }, owned = { Fake = 1, BeamIce = "x" } },
	firstJoin = NOW + 5000,
}
local clean = SaveData.sanitize(bad, NOW, known)
check(clean.xp == 0, "NaN XP -> 0")
check(clean.stats.Kills == 0 and clean.stats.Wood == SaveData.MaxStatValue and clean.stats.Ok == 2, "stats clamped and floored")
check(clean.stats.Weird == nil and clean.stats[1 :: any] == nil, "non-number stats and non-string keys dropped")
check(clean.achievements.Fake == nil and clean.achievements.FirstBlood == NOW, "unknown achievements dropped, future time clamped")
check(#clean.missions == 1 and clean.missions[1].id == "Mine" and clean.missions[1].start == 0 and clean.missions[1].xp == 100000, "only valid missions kept, values clamped")
check(clean.cosmetics.equipped.Title == "TitleSurvivor" and clean.cosmetics.equipped.Flashlight == "BeamWarm", "wrong-slot / unknown cosmetics fall back to defaults")
check(clean.cosmetics.owned.Fake == nil and clean.cosmetics.owned.BeamIce == NOW, "owned list validated")
check(clean.firstJoin == NOW, "future join time clamped")

-- Settings (sent by the client, so hostile input is expected)
local ds = SaveData.defaultSettings()
check(SaveData.sanitize(nil, NOW, known).settings.master == ds.master, "profiles start with default settings")
local st = SaveData.sanitizeSettings({ master = 5, music = -1, sfx = 0 / 0, ambience = 0.333, ui = "loud", shake = "no", reduceFlashing = true, uiScale = 9 })
check(st.master == 1 and st.music == 0 and st.sfx == ds.sfx, "volumes clamped, NaN -> default")
check(st.ambience == 0.35, "volumes snap to 5% steps")
check(st.ui == ds.ui and st.shake == ds.shake, "wrong types -> default")
check(st.reduceFlashing == true and st.uiScale == 1.25, "valid flag kept, UI scale clamped")
local withSettings = SaveData.default(NOW, known)
withSettings.settings.music = 0.2
check(SaveData.sanitize(withSettings, NOW, known).settings.music == 0.2, "settings round-trip")

local huge = { stats = {} :: { [string]: number } }
for i = 1, 1000 do
	huge.stats["s" .. i] = i
end
local capped = SaveData.sanitize(huge, NOW, known)
local count = 0
for _ in capped.stats do
	count += 1
end
check(count <= SaveData.MaxStats, "stat count capped")

if failures == 0 then
	print("Progression: ALL CHECKS PASSED")
else
	error(failures .. " check(s) failed")
end
