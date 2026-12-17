--!strict
-- Pure helpers for mapping the server's phase timeline to a sky clock.
-- The server only publishes when a phase started and how long it lasts; every
-- client computes the clock locally, so the sky moves smoothly with zero
-- network traffic per frame.

export type TimeConfig = {
	DayStartClock: number,
	NightStartClock: number,
}

local TimeUtil = {}

function TimeUtil.clock(phase: string, alpha: number, cfg: TimeConfig): number
	alpha = math.clamp(alpha, 0, 1)
	if phase == "Day" then
		return cfg.DayStartClock + (cfg.NightStartClock - cfg.DayStartClock) * alpha
	end
	local nightHours = 24 - cfg.NightStartClock + cfg.DayStartClock
	return (cfg.NightStartClock + nightHours * alpha) % 24
end

-- 0 in full daylight, 1 in deep night, smooth through dusk and dawn.
function TimeUtil.darkness(clock: number): number
	local function smooth(edge0: number, edge1: number, x: number): number
		local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
		return t * t * (3 - 2 * t)
	end
	if clock >= 12 then
		return smooth(17.4, 19.6, clock)
	end
	return 1 - smooth(4.6, 6.9, clock)
end

-- 1 at the middle of dusk/dawn, 0 elsewhere. Drives orange horizon tints.
function TimeUtil.twilight(clock: number): number
	local d = TimeUtil.darkness(clock)
	return math.clamp(1 - math.abs(d * 2 - 1), 0, 1)
end

function TimeUtil.formatClock(clock: number): string
	local h = math.floor(clock) % 24
	local m = math.floor((clock % 1) * 60)
	return string.format("%02d:%02d", h, m)
end

function TimeUtil.formatDuration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

return TimeUtil
