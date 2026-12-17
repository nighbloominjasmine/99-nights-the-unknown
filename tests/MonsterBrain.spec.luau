-- luau tests/MonsterBrain.spec.luau
-- Scenario tests for every monster behaviour the design asks for.

local MonsterBrain = require("../src/shared/MonsterBrain")
local MonsterTypes = require("../src/shared/MonsterTypes")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local K = MonsterTypes.byId

local function seq(values: { number }): () -> number
	local i = 0
	return function()
		i += 1
		return values[(i - 1) % #values + 1]
	end
end

local function player(id: number, x: number, z: number, extra: { [string]: any }?): MonsterBrain.PlayerObs
	local p: { [string]: any } = {
		id = id,
		x = x,
		z = z,
		inLight = false,
		flashlight = false,
		shiningAt = false,
		sprinting = false,
		groupSize = 1,
		isolated = true,
	}
	for k, v in extra or {} do
		p[k] = v
	end
	return p :: any
end

local function input(over: { [string]: any }): MonsterBrain.Input
	local i: { [string]: any } = {
		now = 100,
		night = 15,
		isNight = true,
		aggression = 1,
		fog = false,
		self = { x = 0, z = 0 },
		players = {},
		noises = {},
		heat = {},
		forcedTarget = nil,
		stalk = false,
		watchOnly = false,
		rng = seq({ 0.5 }),
	}
	for k, v in over do
		i[k] = v
	end
	return i :: any
end

-- 1. Darkness hides you; a flashlight gives you away.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local dark = MonsterBrain.step(b, input({ players = { player(1, 45, 0) } }))
	check(dark.mode ~= "Chase", "a player in darkness at 45 studs is not seen (got " .. dark.mode .. ")")
	local b2 = MonsterBrain.new(K.Watcher, 0)
	local lit = MonsterBrain.step(b2, input({ players = { player(1, 45, 0, { flashlight = true }) } }))
	check(lit.mode == "Chase", "a player with a flashlight at 45 studs is seen (got " .. lit.mode .. ")")
end

-- 2. Running is noisy: a sprinting player far away draws an investigation.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({ noises = { { x = 90, z = 0, loudness = 1, t = 99 } } }))
	check(i.mode == "Investigate" and i.moveTo ~= nil and i.moveTo.x == 90, "loud noise at 90 is investigated")
	local b2 = MonsterBrain.new(K.Watcher, 0)
	local quiet = MonsterBrain.step(b2, input({ noises = { { x = 90, z = 0, loudness = 0.3, t = 99 } } }))
	check(quiet.mode ~= "Investigate", "quiet noise at 90 is not heard")
end

-- 3. The same hiding place stops working after being caught there twice.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local hidingX = 50
	for round = 1, 2 do
		-- seen (flashlight on), then lost (flashlight off, in the dark)
		MonsterBrain.step(b, input({ now = round * 100, players = { player(1, hidingX, 0, { flashlight = true }) } }))
		MonsterBrain.step(b, input({ now = round * 100 + 1, players = { player(1, hidingX, 0) } }))
	end
	check(MonsterBrain.knownSpotCount(b, { x = hidingX, z = 0 }) >= 2, "the spot is remembered twice")
	local again = MonsterBrain.step(b, input({ now = 400, players = { player(1, hidingX, 2) } }))
	check(again.mode == "Chase", "hiding in a known spot fails (got " .. again.mode .. ")")
	local elsewhere = MonsterBrain.new(K.Watcher, 0)
	local fresh = MonsterBrain.step(elsewhere, input({ now = 400, players = { player(1, hidingX, 2) } }))
	check(fresh.mode ~= "Chase", "the same spot still works against a monster that hasn't learned it")
end

-- 4. Light-fearing monsters stop at the edge of the fire...
do
	local fire = { x = 0, z = 0, radius = 26 }
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({
		self = { x = 60, z = 0 },
		heat = { fire },
		players = { player(1, 5, 0, { inLight = true }) },
	}))
	check(i.mode == "Chase", "it chases a player standing in firelight")
	local d = MonsterBrain.dist(i.moveTo :: MonsterBrain.Point, fire)
	check(d >= fire.radius, string.format("but stops at the edge of the light (%.1f >= %d)", d, fire.radius))
	-- ...until a Blood Moon.
	local b2 = MonsterBrain.new(K.Watcher, 0)
	local blood = MonsterBrain.step(b2, input({
		self = { x = 60, z = 0 },
		heat = { fire },
		aggression = 1.75,
		players = { player(1, 5, 0, { inLight = true }) },
	}))
	check(MonsterBrain.dist(blood.moveTo :: MonsterBrain.Point, fire) < fire.radius, "under a Blood Moon it enters the light")
end

-- 5. Idle monsters investigate campfires at night.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({ heat = { { x = 200, z = 0, radius = 26 } }, rng = seq({ 0.001, 0, 0 }) }))
	check(i.mode == "Circle", "it is drawn to a campfire (got " .. i.mode .. ")")
	check(i.moveTo ~= nil and math.abs(MonsterBrain.dist(i.moveTo, { x = 200, z = 0 }) - 32) < 0.01, "it circles just outside the light")
end

-- 6. Working together: a group makes it retreat; the King does not.
do
	local group = {
		player(1, 20, 0, { groupSize = 3, isolated = false, flashlight = true }),
		player(2, 22, 2, { groupSize = 3, isolated = false }),
		player(3, 21, -2, { groupSize = 3, isolated = false }),
	}
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({ players = group }))
	check(i.mode == "Retreat", "a Watcher retreats from three players together")
	check(i.moveTo ~= nil and i.moveTo.x < 0, "and moves away from them")
	local king = MonsterBrain.new(K.King, 0)
	check(MonsterBrain.step(king, input({ players = group })).mode ~= "Retreat", "the Forest King never retreats")
end

-- 7. The Crawler hunts the isolated player, even when another is closer.
do
	local b = MonsterBrain.new(K.Crawler, 0)
	local i = MonsterBrain.step(b, input({
		players = {
			player(1, 10, 0, { flashlight = true, isolated = false, groupSize = 1 }),
			player(2, 30, 0, { flashlight = true, isolated = true }),
		},
	}))
	check(i.targetId == 2, "the Crawler goes for the isolated player")
end

-- 8. Attacks happen in range; the beam slows a light-fearing chaser.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({ players = { player(1, 5, 0, { flashlight = true }) } }))
	check(i.mode == "Attack" and i.targetId == 1, "attacks within range")
	local b2 = MonsterBrain.new(K.Watcher, 0)
	local shone = MonsterBrain.step(b2, input({ players = { player(1, 40, 0, { flashlight = true, shiningAt = true }) } }))
	check(shone.speed == K.Watcher.chaseSpeed * 0.5, "a flashlight in its face halves its chase speed")
end

-- 9. The Stalker follows at a distance, then strikes when you run.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local close = MonsterBrain.step(b, input({ stalk = true, forcedTarget = 1, players = { player(1, 30, 0) } }))
	check(close.mode == "Stalk" and close.moveTo ~= nil and close.moveTo.x < 0, "too close: it backs off")
	local far = MonsterBrain.step(b, input({ now = 101, stalk = true, forcedTarget = 1, players = { player(1, 80, 0) } }))
	check(far.mode == "Stalk" and far.moveTo ~= nil and far.moveTo.x > 0, "too far: it follows")
	local run = MonsterBrain.step(b, input({ now = 102, stalk = true, forcedTarget = 1, players = { player(1, 50, 0, { sprinting = true }) } }))
	check(run.mode == "Chase", "running breaks the stalk (got " .. run.mode .. ")")
	local b2 = MonsterBrain.new(K.Watcher, 0)
	MonsterBrain.step(b2, input({ now = 0, stalk = true, forcedTarget = 1, players = { player(1, 50, 0) } }))
	local late = MonsterBrain.step(b2, input({ now = K.Watcher.stalkTime + 1, stalk = true, forcedTarget = 1, players = { player(1, 50, 0) } }))
	check(late.mode == "Chase", "after its patience runs out it strikes")
end

-- 10. The Hunt: the chosen player is tracked even in darkness.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({ forcedTarget = 7, players = { player(7, 200, 0) } }))
	check(i.mode == "Chase" and i.targetId == 7, "the hunted player can't hide in the dark")
end

-- 11. The Mimic waits, then ambushes a lone player who comes close.
do
	local b = MonsterBrain.new(K.Mimic, 0)
	b.lurePoint = { x = 0, z = 0 }
	check(MonsterBrain.step(b, input({ players = { player(1, 30, 0, { flashlight = true }) } })).mode == "Lure", "it waits while you're far")
	check(MonsterBrain.step(b, input({ players = { player(1, 8, 0) } })).mode == "Attack", "it ambushes a lone player who comes close")
	local b2 = MonsterBrain.new(K.Mimic, 0)
	b2.lurePoint = { x = 0, z = 0 }
	local pair = MonsterBrain.step(b2, input({
		players = { player(1, 8, 0, { groupSize = 2, isolated = false }), player(2, 9, 2, { groupSize = 2, isolated = false }) },
	}))
	check(pair.mode == "Retreat", "two players together scare it off")
end

-- 12. The Forest King's attack patterns.
do
	local king = MonsterBrain.new(K.King, 0)
	local slam = MonsterBrain.step(king, input({ players = { player(1, 8, 0, { flashlight = true }), player(2, 10, 3, { flashlight = true }) } }))
	check(slam.attackKind == "Slam", "two players close: Slam (got " .. tostring(slam.attackKind) .. ")")
	local again = MonsterBrain.step(king, input({ now = 101, rng = seq({ 0.9 }), players = { player(1, 8, 0), player(2, 10, 3) } }))
	check(again.attackKind ~= "Slam", "Slam has a cooldown")
	local charger = MonsterBrain.new(K.King, 0)
	local charge = MonsterBrain.step(charger, input({ rng = seq({ 0.9 }), players = { player(1, 30, 0) } }))
	check(charge.attackKind == "Charge", "a target at mid range gets charged (got " .. tostring(charge.attackKind) .. ")")
end

-- 13. By day the Watcher watches, and runs when approached.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local watch = MonsterBrain.step(b, input({ isNight = false, players = { player(1, 90, 0) } }))
	check(watch.mode == "Watch" and watch.faceTo ~= nil, "watches from afar by day")
	local flee = MonsterBrain.step(b, input({ isNight = false, players = { player(1, 30, 0) } }))
	check(flee.mode == "Flee" and flee.moveTo ~= nil and flee.moveTo.x < 0, "runs away when approached by day")
end

-- 14. Early nights: it only watches.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local i = MonsterBrain.step(b, input({ watchOnly = true, players = { player(1, 5, 0, { flashlight = true }) } }))
	check(i.mode == "Watch", "watch-only nights never attack")
end

-- 15. Fog blinds monsters too.
do
	local b = MonsterBrain.new(K.Watcher, 0)
	local p = player(1, 100, 0, { flashlight = true })
	check(MonsterBrain.canSee(b, input({}), p), "a flashlight is visible at 100 studs on a clear night")
	check(not MonsterBrain.canSee(b, input({ fog = true }), p), "but not in fog")
end

if failures > 0 then
	error(failures .. " MonsterBrain checks failed")
end
print("MonsterBrain: ALL CHECKS PASSED")
