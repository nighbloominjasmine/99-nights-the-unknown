--!strict
-- Sanity: how steady your mind is (0-100). Pure Luau (tested in
-- tests/Balance.spec.luau). SurvivalService feeds in what is around you and
-- applies the rate on the server; the client only shows it and draws the
-- hallucinations it causes.
--
-- It drains at night away from a fire, faster in the dark, faster alone,
-- faster in bad places (Shared/Locations), faster near something hunting
-- you, and faster on late nights. Daylight slowly restores it; a fire
-- restores it quickly. Herbal Tea and Calming Pills restore a chunk.

local Sanity = {}

export type Context = {
	night: boolean,
	nightNumber: number,
	totalNights: number,
	nearFire: boolean,
	flashlight: boolean,
	teammateNear: boolean,
	threat: number, -- 0..1: how close the nearest monster is (1 = on top of you)
	unease: number, -- the place's multiplier (1 = ordinary forest)
	event: string?, -- tonight's event id, if any
}

export type Tuning = {
	DayRegen: number,
	FireRegen: number,
	DarkDrain: number,
	LitDrain: number,
	LateGrowth: number,
	TeamFactor: number,
	ThreatDrain: number,
	DayUneaseAbove: number,
	EventMult: { [string]: number },
}

-- Change per second (positive restores).
function Sanity.rate(ctx: Context, t: Tuning): number
	if ctx.nearFire then
		return t.FireRegen
	end
	if not ctx.night then
		-- Daylight helps, except in the worst places.
		if ctx.unease > t.DayUneaseAbove then
			return -t.LitDrain * (ctx.unease - t.DayUneaseAbove)
		end
		return t.DayRegen
	end
	local progress = 0
	if ctx.totalNights > 1 then
		progress = math.clamp((ctx.nightNumber - 1) / (ctx.totalNights - 1), 0, 1)
	end
	local drain = if ctx.flashlight then t.LitDrain else t.DarkDrain
	drain *= 1 + t.LateGrowth * progress
	drain *= math.max(ctx.unease, 0)
	if ctx.teammateNear then
		drain *= t.TeamFactor
	end
	drain += t.ThreatDrain * math.clamp(ctx.threat, 0, 1)
	local mult = if ctx.event then t.EventMult[ctx.event] or 1 else 1
	return -drain * mult
end

-- Named bands, used for the HUD and for how hard hallucinations hit.
function Sanity.stage(value: number): string
	if value >= 60 then
		return "steady"
	elseif value >= 35 then
		return "uneasy"
	elseif value >= 15 then
		return "shaken"
	end
	return "breaking"
end

return Sanity
