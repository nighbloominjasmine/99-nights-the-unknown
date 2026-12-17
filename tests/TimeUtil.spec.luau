-- luau tests/TimeUtil.spec.luau
local TimeUtil = require("../src/shared/TimeUtil")
local Config = require("../src/shared/Config")

local failures = 0
local function near(a: number, b: number, msg: string)
	if math.abs(a - b) > 1e-6 then
		failures += 1
		print(string.format("FAIL %s: got %.4f expected %.4f", msg, a, b))
	end
end

local cfg = Config.Time
near(TimeUtil.clock("Day", 0, cfg), cfg.DayStartClock, "day start")
near(TimeUtil.clock("Day", 1, cfg), cfg.NightStartClock, "day end = night start")
near(TimeUtil.clock("Night", 0, cfg), cfg.NightStartClock, "night start")
near(TimeUtil.clock("Night", 1, cfg), cfg.DayStartClock, "night end wraps to next dawn")
near(TimeUtil.clock("Night", 2, cfg), cfg.DayStartClock, "alpha is clamped")
near(TimeUtil.darkness(12), 0, "noon is bright")
near(TimeUtil.darkness(0), 1, "midnight is dark")
near(TimeUtil.darkness(23), 1, "late night is dark")
near(TimeUtil.twilight(12), 0, "no twilight at noon")
assert(TimeUtil.twilight(18.5) > 0.5, "dusk has twilight")
assert(TimeUtil.formatClock(18.75) == "18:45", "formatClock")
assert(TimeUtil.formatDuration(125) == "2:05", "formatDuration")

-- The sky must never jump: sample the whole cycle and check continuity.
local last = TimeUtil.darkness(TimeUtil.clock("Day", 0, cfg))
for phase = 1, 2 do
	local name = if phase == 1 then "Day" else "Night"
	for i = 0, 1000 do
		local d = TimeUtil.darkness(TimeUtil.clock(name, i / 1000, cfg))
		if math.abs(d - last) > 0.05 then
			failures += 1
			print(string.format("FAIL darkness jumps in %s at %d: %.3f -> %.3f", name, i, last, d))
		end
		last = d
	end
end

if failures > 0 then
	error(failures .. " TimeUtil checks failed")
end
print("TimeUtil: ALL CHECKS PASSED")
