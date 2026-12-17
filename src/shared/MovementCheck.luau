--!strict
-- MovementCheck: decides whether a character's movement, sampled on the
-- server a few times a second, is physically possible. Pure Luau (tested in
-- tests/Security.spec.luau); positions are plain numbers so it runs outside
-- Roblox.
--
-- Roblox lets each client move its own character, so a cheat can set any
-- position. The server can't stop that, but it can notice and put the
-- character back. To avoid punishing lag, movement is checked against a
-- budget: each second of real time adds `maxSpeed` studs of allowed travel,
-- banked up to `bufferSeconds`. A laggy client that freezes and then catches
-- up spends banked budget; only sustained or huge movement goes over.
--
--   horizontal  budget, as above                        -> "speed"
--   upward      a separate budget (jumps, slopes)       -> "rise"
--   falling     never limited
--   hovering    high above the ground for too long      -> "hover"
--   grace       server-made moves (respawn, bed) skip checks

local MovementCheck = {}

export type Limits = {
	maxSpeed: number, -- studs/s horizontally (fastest legal speed, with tolerance)
	bufferSeconds: number, -- how much unused budget may be banked
	maxRiseSpeed: number, -- studs/s upward
	riseBuffer: number, -- studs of upward budget that may be banked (a jump)
	hoverHeight: number, -- studs above ground that count as "in the air"
	hoverSeconds: number, -- time in the air without sinking before "hover"
}

export type State = {
	x: number,
	y: number,
	z: number,
	t: number,
	validX: number, -- last position known to be fine
	validY: number,
	validZ: number,
	budget: number,
	riseBudget: number,
	airSince: number?, -- when the character went high above ground
	airLowestY: number, -- lowest height seen since then
	graceUntil: number,
}

export type Verdict = "ok" | "speed" | "rise" | "hover"

function MovementCheck.new(x: number, y: number, z: number, t: number, limits: Limits): State
	return {
		x = x,
		y = y,
		z = z,
		t = t,
		validX = x,
		validY = y,
		validZ = z,
		budget = limits.maxSpeed * limits.bufferSeconds,
		riseBudget = limits.riseBuffer,
		airSince = nil,
		airLowestY = y,
		graceUntil = 0,
	}
end

-- Accept whatever happens for a moment (the server is moving the character).
function MovementCheck.grace(state: State, untilT: number)
	state.graceUntil = math.max(state.graceUntil, untilT)
end

local function accept(state: State, x: number, y: number, z: number, t: number)
	state.x, state.y, state.z, state.t = x, y, z, t
	state.validX, state.validY, state.validZ = x, y, z
end

-- Put the character back at the last valid position (the caller moves it).
function MovementCheck.reset(state: State, t: number, limits: Limits)
	state.x, state.y, state.z, state.t = state.validX, state.validY, state.validZ, t
	state.budget = limits.maxSpeed * 0.5
	state.riseBudget = limits.riseBuffer
	state.airSince = nil
	state.airLowestY = state.validY
end

-- One sample. `groundDistance` is how far below the character the ground is
-- (math.huge when nothing was hit).
function MovementCheck.step(state: State, x: number, y: number, z: number, t: number, groundDistance: number, limits: Limits): Verdict
	local dt = math.max(0, t - state.t)
	if t < state.graceUntil then
		accept(state, x, y, z, t)
		state.budget = limits.maxSpeed * limits.bufferSeconds
		state.riseBudget = limits.riseBuffer
		state.airSince = nil
		return "ok"
	end

	-- Horizontal budget.
	local dx, dz = x - state.x, z - state.z
	local moved = math.sqrt(dx * dx + dz * dz)
	state.budget = math.min(state.budget + limits.maxSpeed * dt, limits.maxSpeed * limits.bufferSeconds)
	state.budget -= moved

	-- Upward budget (falling costs nothing and refunds nothing).
	local rise = y - state.y
	state.riseBudget = math.min(state.riseBudget + limits.maxRiseSpeed * dt, limits.riseBuffer)
	if rise > 0 then
		state.riseBudget -= rise
	end

	state.x, state.y, state.z, state.t = x, y, z, t

	if state.budget < 0 then
		return "speed"
	end
	if state.riseBudget < 0 then
		return "rise"
	end

	-- Hovering: high above the ground for too long. Real falls are short (a
	-- 300-stud drop takes under 2 s under Roblox gravity), so the clock is
	-- never restarted mid-air: bobbing up and down doesn't evade it.
	if groundDistance > limits.hoverHeight then
		local since = state.airSince
		if since == nil then
			state.airSince = t
			state.airLowestY = y
		else
			state.airLowestY = math.min(state.airLowestY, y)
			if t - since >= limits.hoverSeconds then
				return "hover"
			end
		end
	else
		state.airSince = nil
		state.airLowestY = y
	end

	-- Only positions on (or near) the ground become the rubber-band target,
	-- so a cheat can't be "put back" into mid-air.
	if groundDistance <= limits.hoverHeight then
		state.validX, state.validY, state.validZ = x, y, z
	end
	return "ok"
end

return MovementCheck
