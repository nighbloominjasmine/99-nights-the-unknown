-- luau tests/Security.spec.luau
-- Server movement checks (speed, teleport, fly) and the strike score, with
-- the real Config values, including the cases that must NOT be flagged.
local MovementCheck = require("../src/shared/MovementCheck")
local Strikes = require("../src/shared/Strikes")
local Config = require("../src/shared/Config")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local S = Config.Security
local LIMITS: MovementCheck.Limits = {
	maxSpeed = Config.Survival.SprintSpeed * S.SpeedTolerance + S.SpeedSlack,
	bufferSeconds = S.BufferSeconds,
	maxRiseSpeed = S.MaxRiseSpeed,
	riseBuffer = S.RiseBuffer,
	hoverHeight = S.HoverHeight,
	hoverSeconds = S.HoverSeconds,
}
local DT = S.SampleInterval

-- Runs `seconds` of movement; path(t) -> x, y, z, groundDistance.
-- Returns the first non-ok verdict and when it happened.
local function run(seconds: number, path: (number) -> (number, number, number, number), startGrace: number?): (string, number, MovementCheck.State)
	local x, y, z = path(0)
	local st = MovementCheck.new(x, y, z, 0, LIMITS)
	if startGrace then
		MovementCheck.grace(st, startGrace)
	end
	local t = 0
	while t < seconds - 1e-9 do
		t += DT
		local px, py, pz, ground = path(t)
		local v = MovementCheck.step(st, px, py, pz, t, ground, LIMITS)
		if v ~= "ok" then
			return v, t, st
		end
	end
	return "ok", t, st
end

local function line(speed: number)
	return function(t: number): (number, number, number, number)
		return speed * t, 0, 0, 0
	end
end

-- Legitimate movement is never flagged.
check(run(60, line(Config.Survival.WalkSpeed)) == "ok", "walking")
check(run(60, line(Config.Survival.SprintSpeed)) == "ok", "sprinting")
check(run(60, function(t)
	-- zig-zag sprint
	return Config.Survival.SprintSpeed * t, 0, math.sin(t) * 5, 0
end) == "ok", "zig-zag sprint")
check(run(20, function(t)
	-- jumping every second while sprinting: up 7 studs, down again
	local phase = t % 1
	local h = 7.2 * math.sin(math.pi * phase)
	return Config.Survival.SprintSpeed * t, h, 0, h
end) == "ok", "jumping while sprinting")
check(run(20, function(t)
	-- sprinting up a steep slope (45 degrees)
	local s = Config.Survival.SprintSpeed * 0.707
	return s * t, s * t, 0, 0
end) == "ok", "climbing a 45-degree slope")
check(run(5, function(t)
	-- running off a 300-stud cliff
	local fall = math.max(0, 300 - 0.5 * 196.2 * t * t)
	return 20 * t, fall, 0, fall
end) == "ok", "falling off a cliff")

-- Lag: the client freezes, then catches up in one jump.
local function laggy(freeze: number)
	return function(t: number): (number, number, number, number)
		local s = Config.Survival.SprintSpeed
		if t < 5 then
			return s * t, 0, 0, 0
		elseif t < 5 + freeze then
			return s * 5, 0, 0, 0 -- frozen on the server's side
		end
		return s * t, 0, 0, 0 -- caught up
	end
end
check(run(15, laggy(1)) == "ok", "1 s lag spike")
check(run(15, laggy(2)) == "ok", "2 s lag spike")

-- Cheats are caught.
local v, at = run(30, line(Config.Survival.SprintSpeed * 2))
check(v == "speed" and at <= 6, "2x speed hack caught within 6 s (took " .. at .. ")")
v, at = run(30, line(150))
check(v == "speed" and at <= 1, "150 studs/s caught at once")
v, at = run(10, function(t)
	if t >= 3 then
		return 500, 0, 0, 0
	end
	return 0, 0, 0, 0
end)
check(v == "speed" and math.abs(at - 3) < 0.01, "teleport caught on the same sample")
v, at = run(10, function(t)
	return 0, 40 * t, 0, 40 * t
end)
check(v == "rise", "flying straight up caught (" .. v .. ")")
v, at = run(10, function(t)
	-- climb to 30 studs slowly, then hover
	local h = math.min(30, 10 * t)
	return 5 * t, h, 0, h
end)
check(v == "hover" and at <= 3 + S.HoverSeconds + DT, "hovering caught (" .. v .. " at " .. at .. ")")
v = run(20, function(t)
	-- bobbing up and down mid-air doesn't reset the clock
	local h = 25 + 3 * math.sin(t * 4)
	return 0, h, 0, h
end)
check(v == "hover", "bobbing in mid-air still counts as hovering")

-- Known limit (documented): a small speed boost inside the tolerance passes.
check(run(60, line(Config.Survival.SprintSpeed * 1.3)) == "ok", "1.3x sprint is inside the tolerance (documented limit)")

-- Grace: server-made moves are accepted.
check(run(10, function(t)
	if t >= 1 then
		return 900, 50, 900, 0
	end
	return 0, 0, 0, 0
end, 2) == "ok", "a teleport during grace is accepted")

-- The rubber-band target is the last position on the ground, never mid-air.
local st = MovementCheck.new(0, 0, 0, 0, LIMITS)
MovementCheck.step(st, 5, 0, 0, 0.25, 0, LIMITS)
MovementCheck.step(st, 6, 20, 0, 0.5, 20, LIMITS) -- in the air
check(st.validX == 5 and st.validY == 0, "mid-air positions aren't rubber-band targets")
local verdict = MovementCheck.step(st, 400, 20, 0, 0.75, 20, LIMITS)
check(verdict == "speed", "jump in mid-air flagged")
MovementCheck.reset(st, 0.75, LIMITS)
check(st.x == 5 and st.y == 0, "reset goes back to the ground position")
check(MovementCheck.step(st, 8, 0, 0, 1.0, 0, LIMITS) == "ok", "normal movement after a reset is fine")

-- Strikes: one-off events decay; a sustained cheat reaches the kick score.
local ledger = Strikes.new(0)
local peak = 0
for i = 0, 20 do
	-- a lag-induced rubber band every 30 s for 10 minutes
	peak = math.max(peak, Strikes.add(ledger, "speed", S.Weights.speed, i * 30, S.DecayPerSecond))
end
check(peak < S.KickScore / 3, "an occasional false positive never gets near a kick (peak " .. peak .. ")")
ledger = Strikes.new(0)
local t = 0
local kickedAt: number? = nil
while t < 60 do
	-- speed hack: put back every 0.5 s
	t += 0.5
	if Strikes.add(ledger, "speed", S.Weights.speed, t, S.DecayPerSecond) >= S.KickScore then
		kickedAt = t
		break
	end
end
check(kickedAt ~= nil and (kickedAt :: number) <= 10, "a sustained speed hack is removed within 10 s")
check(Strikes.summary(ledger):find("speed x") ~= nil, "summary lists reasons")
ledger = Strikes.new(0)
Strikes.add(ledger, "spam", 10, 0, S.DecayPerSecond)
check(math.abs(Strikes.score(ledger, 20, S.DecayPerSecond) - (10 - 20 * S.DecayPerSecond)) < 1e-6, "score decays linearly")
check(Strikes.score(ledger, 1000, S.DecayPerSecond) == 0, "score never goes negative")
-- Guard's error strikes are at most one per 5 s per remote: even a handler bug
-- hit constantly by an honest player stays below the kick score.
ledger = Strikes.new(0)
peak = 0
for i = 0, 120 do
	peak = math.max(peak, Strikes.add(ledger, "error", S.Weights.error, i * 5, S.DecayPerSecond))
end
check(peak < S.KickScore, "a buggy handler alone can't get a player removed (peak " .. peak .. ")")

if failures == 0 then
	print(string.format("  movement limit %.1f studs/s horizontal, %d studs/s up; kick at %d", LIMITS.maxSpeed, LIMITS.maxRiseSpeed, S.KickScore))
	print("Security: ALL CHECKS PASSED")
else
	print(string.format("Security: %d FAILURES", failures))
	error("Security.spec failed")
end
