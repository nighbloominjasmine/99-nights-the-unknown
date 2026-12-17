--!strict
-- NightPlanner: decides what every night will be like.
--
-- Pure Luau with no Roblox APIs, so it runs under the standalone Luau CLI
-- for tests (see tests/NightPlanner.spec.luau). The server creates one planner
-- per session with a random seed; the same seed always gives the same run.
--
-- Rules it guarantees:
--   * the same event never happens two nights in a row, and each event
--     respects its own cooldown and first possible night;
--   * no two consecutive nights share a "signature" (event + weather + fog band);
--   * THE FINAL WARNING always comes true: the event it warns about is
--     locked in for the next night;
--   * scripted milestone nights keep their forced event and weather;
--   * a long run of quiet nights is broken by a forced event.

export type EventDef = {
	id: string,
	weight: number,
	lateWeight: number,
	minNight: number,
	cooldown: number,
	available: boolean,
}

export type Milestone = {
	weather: string?,
	forcedEvent: string?,
}

export type Settings = {
	totalNights: number,
	quietFirstNights: number,
	baseChance: number,
	chancePerNight: number,
	maxChance: number,
	forceAfterQuietNights: number,
	recentWeatherMemory: number,
	milestones: { [number]: Milestone },
}

export type Profile = {
	weather: string, -- Clear | Overcast | Mist | Windy | Storm
	fogDensity: number, -- Atmosphere.Density at night (before event overrides)
	moonlight: number, -- 0.55 (dark) .. 1.25 (bright) ambient multiplier
	tempOffset: number, -- added to night warmth
	palette: string, -- Neutral | Cold | Sickly | Violet | Amber
	wind: number, -- 0..1
}

export type Plan = {
	night: number,
	eventId: string?,
	warnsOf: string?, -- set when eventId is FINAL_WARNING
	scripted: boolean,
	profile: Profile,
	signature: string,
}

local WEATHERS = { "Clear", "Overcast", "Mist", "Windy", "Storm" }
local PALETTES = { "Neutral", "Cold", "Sickly", "Violet", "Amber" }

local FOG_RANGES: { [string]: { number } } = {
	Clear = { 0.26, 0.34 },
	Overcast = { 0.34, 0.44 },
	Mist = { 0.5, 0.62 },
	Windy = { 0.28, 0.38 },
	Storm = { 0.42, 0.52 },
}

local FINAL_WARNING = "FINAL_WARNING"

-- Park-Miller "minimal standard" generator. Products stay below 2^53, so the
-- sequence is exact on every Luau platform.
local function makeRng(seed: number)
	local state = math.floor(math.abs(seed)) % 2147483646 + 1
	local rng = {}
	function rng.next(): number
		state = (state * 48271) % 2147483647
		return (state - 1) / 2147483646
	end
	function rng.range(a: number, b: number): number
		return a + (b - a) * rng.next()
	end
	function rng.pick<T>(items: { T }): T
		return items[math.min(#items, 1 + math.floor(rng.next() * #items))]
	end
	return rng
end

local NightPlanner = {}
NightPlanner.__index = NightPlanner

export type NightPlanner = typeof(setmetatable(
	{} :: {
		rng: typeof(makeRng(1)),
		events: { EventDef },
		settings: Settings,
		history: { [number]: Plan },
		lastUsed: { [string]: number },
		locked: { [number]: string },
		eligible: ((id: string) -> boolean)?,
		quietStreak: number,
		lastNight: number,
	},
	NightPlanner
))

function NightPlanner.new(seed: number, events: { EventDef }, settings: Settings): NightPlanner
	local self = setmetatable({
		rng = makeRng(seed),
		events = events,
		settings = settings,
		history = {},
		lastUsed = {},
		locked = {},
		quietStreak = 0,
		lastNight = 0,
		eligible = nil :: ((id: string) -> boolean)?,
	}, NightPlanner)
	return self
end

local function fogBand(density: number): string
	if density < 0.36 then
		return "low"
	elseif density < 0.48 then
		return "mid"
	end
	return "high"
end

local function signatureOf(eventId: string?, profile: Profile): string
	return (eventId or "none") .. "|" .. profile.weather .. "|" .. fogBand(profile.fogDensity)
end

-- Weighted pick among events allowed on `night`. `exclude` ids are skipped.
-- `ignoreCooldown` is only used to guarantee THE FINAL WARNING a target.
function NightPlanner._pickEvent(
	self: NightPlanner,
	night: number,
	exclude: { [string]: boolean },
	ignoreCooldown: boolean?
): string?
	local s = self.settings
	local progress = math.clamp((night - 1) / math.max(1, s.totalNights - 1), 0, 1)
	local nextMilestone = s.milestones[night + 1]
	local nextIsScripted = nextMilestone ~= nil and nextMilestone.forcedEvent ~= nil
	local nextForced = if nextMilestone then nextMilestone.forcedEvent else nil
	local candidates: { EventDef } = {}
	local weights: { number } = {}
	local total = 0
	for _, def in self.events do
		local ok = def.available and night >= def.minNight and not exclude[def.id] and def.id ~= nextForced
		if ok and self.eligible and not self.eligible(def.id) then
			ok = false
		end
		local used = self.lastUsed[def.id]
		if ok and used and night - used <= def.cooldown and not ignoreCooldown then
			ok = false
		end
		-- A warning needs a next night to warn about, and never overrides a
		-- scripted next night (unless that night is the one it would announce).
		if ok and def.id == FINAL_WARNING and (night >= s.totalNights or self.locked[night + 1] ~= nil) then
			ok = false
		end
		if ok and def.id == FINAL_WARNING and nextIsScripted then
			ok = false
		end
		if ok then
			local w = def.weight + (def.lateWeight - def.weight) * progress
			if w > 0 then
				table.insert(candidates, def)
				table.insert(weights, w)
				total += w
			end
		end
	end
	if #candidates == 0 then
		return nil
	end
	local roll = self.rng.next() * total
	for i, def in candidates do
		roll -= weights[i]
		if roll <= 0 then
			return def.id
		end
	end
	return candidates[#candidates].id
end

function NightPlanner._makeProfile(self: NightPlanner, night: number, forcedWeather: string?): Profile
	local rng = self.rng
	local weather = forcedWeather
	if not weather then
		-- Storms only after night 25, and stay rare. Avoid repeating the last
		-- couple of nights' weather so the run keeps shifting.
		-- Also keep clear of a scripted weather tomorrow, which cannot reroll.
		local nextMilestone = self.settings.milestones[night + 1]
		local tomorrow = if nextMilestone then nextMilestone.weather else nil
		local pool: { string } = {}
		for _, w in WEATHERS do
			local allowed = (w ~= "Storm" or (night > 25 and rng.next() < 0.35)) and w ~= tomorrow
			for back = 1, self.settings.recentWeatherMemory do
				local prev = self.history[night - back]
				if prev and prev.profile.weather == w then
					allowed = false
				end
			end
			if allowed then
				table.insert(pool, w)
			end
		end
		if #pool == 0 then
			pool = { "Clear", "Overcast" }
		end
		weather = rng.pick(pool)
	end
	local w = weather :: string
	local fog = FOG_RANGES[w] or FOG_RANGES.Clear
	local coldRamp = (night / self.settings.totalNights) * 4
	return {
		weather = w,
		fogDensity = rng.range(fog[1], fog[2]),
		moonlight = rng.range(0.55, 1.25),
		tempOffset = rng.range(-6, 4) - coldRamp - (w == "Storm" and 6 or 0),
		palette = rng.pick(PALETTES),
		wind = math.clamp(rng.range(0, 0.5) + (w == "Windy" and 0.45 or 0) + (w == "Storm" and 0.5 or 0), 0, 1),
	}
end

-- `eligible` lets the game veto events that make no sense right now (for
-- example THE MISSING SURVIVOR with nobody in camp). Scripted and locked
-- events are not vetoed: the server handles those gracefully.
function NightPlanner.planNight(self: NightPlanner, night: number, eligible: ((id: string) -> boolean)?): Plan
	assert(night == self.lastNight + 1, "nights must be planned in order")
	self.eligible = eligible
	local s = self.settings
	local rng = self.rng
	local prev = self.history[night - 1]
	local milestone = s.milestones[night]

	local eventId: string? = nil
	local scripted = false
	if milestone and milestone.forcedEvent then
		eventId = milestone.forcedEvent
		scripted = true
	elseif self.locked[night] then
		eventId = self.locked[night]
	elseif night > s.quietFirstNights then
		local chance = math.min(s.maxChance, s.baseChance + s.chancePerNight * night)
		if self.quietStreak >= s.forceAfterQuietNights or rng.next() < chance then
			local exclude: { [string]: boolean } = {}
			if prev and prev.eventId then
				exclude[prev.eventId] = true
			end
			eventId = self:_pickEvent(night, exclude)
		end
	end

	-- THE FINAL WARNING locks in tomorrow's event right now.
	local warnsOf: string? = nil
	if eventId == FINAL_WARNING then
		local nextMilestone = s.milestones[night + 1]
		if nextMilestone and nextMilestone.forcedEvent then
			warnsOf = nextMilestone.forcedEvent
		else
			local exclude = { [FINAL_WARNING] = true }
			local picked: string? = self:_pickEvent(night + 1, exclude)
			if not picked then
				picked = self:_pickEvent(night + 1, exclude, true)
			end
			warnsOf = picked
		end
		if warnsOf then
			self.locked[night + 1] = warnsOf
		elseif not scripted then
			-- Nothing to warn about: pick something else for tonight.
			local exclude = { [FINAL_WARNING] = true }
			if prev and prev.eventId then
				exclude[prev.eventId] = true
			end
			eventId = self:_pickEvent(night, exclude)
		end
	end

	-- Roll the night's look until it differs from last night's.
	local profile = self:_makeProfile(night, milestone and milestone.weather)
	local signature = signatureOf(eventId, profile)
	local tries = 0
	while prev and signature == prev.signature and tries < 12 do
		profile = self:_makeProfile(night, milestone and milestone.weather)
		signature = signatureOf(eventId, profile)
		tries += 1
	end

	if eventId then
		self.lastUsed[eventId] = night
		self.quietStreak = 0
	else
		self.quietStreak += 1
	end

	local plan: Plan = {
		night = night,
		eventId = eventId,
		warnsOf = warnsOf,
		scripted = scripted,
		profile = profile,
		signature = signature,
	}
	self.history[night] = plan
	self.lastNight = night
	return plan
end

return NightPlanner
