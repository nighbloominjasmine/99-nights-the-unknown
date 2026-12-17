--!strict
-- MonsterBrain: what a monster decides to do, given what it can perceive.
--
-- Pure Luau, 2D (x, z) maths, no Roblox APIs: MonsterService feeds it
-- observations every tick and carries out the returned intent, and
-- tests/MonsterBrain.spec.luau checks the behaviours directly.
--
-- Behaviours:
--   * Light gives you away; darkness hides you. Sprinting makes you easier to
--     spot. Fog blinds monsters too.
--   * Noise (sprinting, chopping, building, fighting) draws monsters to
--     investigate, scaled by loudness and the monster's hearing.
--   * When a monster loses you it remembers where. Lose it in the same place
--     twice and it knows that spot: hiding there again no longer works.
--   * At night idle monsters creep up to campfires and circle the light.
--   * Light-fearing monsters stop at the edge of firelight, until they grow
--     brave late in the run or under a Blood Moon.
--   * Most monsters retreat from players standing together.
--   * The Crawler prefers isolated players. The Mimic waits in the dark and
--     ambushes whoever comes alone. The Forest King picks attack patterns.
--   * By day the Watcher only watches from afar and runs when approached.

local MonsterBrain = {}

export type Point = { x: number, z: number }

export type Kind = {
	id: string,
	walkSpeed: number,
	chaseSpeed: number,
	sight: number,
	hearing: number,
	attackRange: number,
	retreatGroup: number?,
	lightFear: boolean,
	braveNight: number,
	prefersIsolated: boolean,
	searchTime: number,
	dayWatch: boolean,
	lure: boolean,
	stalkTime: number,
}

export type PlayerObs = {
	id: number,
	x: number,
	z: number,
	inLight: boolean, -- standing in firelight / lamplight
	flashlight: boolean, -- flashlight on
	shiningAt: boolean, -- flashlight pointed at this monster
	sprinting: boolean,
	groupSize: number, -- players (including this one) within 20 studs
	isolated: boolean, -- nobody else within 35 studs
}

export type Noise = { x: number, z: number, loudness: number, t: number }
export type Heat = { x: number, z: number, radius: number }

export type Input = {
	now: number,
	night: number,
	isNight: boolean,
	aggression: number, -- 1 normally, 1.75 under a Blood Moon
	fog: boolean,
	self: Point,
	players: { PlayerObs },
	noises: { Noise },
	heat: { Heat },
	forcedTarget: number?, -- THE HUNT / THE STALKER: always knows where this player is
	stalk: boolean, -- THE STALKER: follow without attacking (for a while)
	watchOnly: boolean, -- early nights: it only watches
	rng: () -> number,
}

export type Intent = {
	mode: string, -- Watch | Flee | Retreat | Stalk | Chase | Attack | Search | Investigate | Circle | Wander | Lure
	moveTo: Point?,
	speed: number,
	faceTo: Point?,
	targetId: number?,
	attackKind: string?, -- Hit | Slam | Summon | Charge (King)
}

export type Spot = { x: number, z: number, count: number }

export type Brain = {
	kind: Kind,
	mode: string,
	point: Point?,
	modeUntil: number,
	targetId: number?,
	lastSeen: { id: number, x: number, z: number, t: number }?,
	spots: { Spot },
	lastNoiseT: number,
	nextWander: number,
	stalkSince: number?,
	stalkBroken: boolean,
	lurePoint: Point?,
	revealedUntil: number,
	cooldowns: { [string]: number },
}

local SPOT_RADIUS = 14
local KING_COOLDOWNS = { Slam = 7, Summon = 35, Charge = 10 }

------------------------------------------------------------------------------
-- Geometry helpers
------------------------------------------------------------------------------

local function dist(a: Point, b: Point): number
	local dx, dz = a.x - b.x, a.z - b.z
	return math.sqrt(dx * dx + dz * dz)
end

local function away(from: Point, threat: Point, amount: number): Point
	local dx, dz = from.x - threat.x, from.z - threat.z
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 0.01 then
		dx, dz, len = 1, 0, 1
	end
	return { x = from.x + dx / len * amount, z = from.z + dz / len * amount }
end

local function toward(from: Point, to: Point, amount: number): Point
	return away(from, { x = 2 * from.x - to.x, z = 2 * from.z - to.z }, amount)
end

MonsterBrain.dist = dist

------------------------------------------------------------------------------

function MonsterBrain.new(kind: Kind, now: number): Brain
	return {
		kind = kind,
		mode = "Wander",
		point = nil,
		modeUntil = 0,
		targetId = nil,
		lastSeen = nil,
		spots = {},
		lastNoiseT = now,
		nextWander = 0,
		stalkSince = nil,
		stalkBroken = false,
		lurePoint = nil,
		revealedUntil = 0,
		cooldowns = {},
	}
end

-- Does this monster currently refuse to enter light?
function MonsterBrain.fearsLight(b: Brain, input: Input): boolean
	return b.kind.lightFear and input.aggression < 1.5 and input.night < b.kind.braveNight
end

-- Moves a destination out of firelight for light-fearing monsters.
function MonsterBrain.clampToDark(b: Brain, input: Input, p: Point): Point
	if not MonsterBrain.fearsLight(b, input) then
		return p
	end
	local result = p
	for _, h in input.heat do
		local c = { x = h.x, z = h.z }
		if dist(result, c) < h.radius + 2 then
			local from = if dist(result, c) > 0.5 then result else input.self
			result = toward(c, from, h.radius + 3)
		end
	end
	return result
end

-- How far away this monster can spot a given player.
function MonsterBrain.sightRange(b: Brain, input: Input, p: PlayerObs): number
	local range = b.kind.sight
	if p.flashlight then
		range *= 1.6
	elseif p.inLight then
		range *= 1.3
	elseif input.isNight then
		range *= 0.45 -- darkness hides you
	end
	if p.sprinting then
		range *= 1.3
	end
	if input.fog then
		range *= 0.7
	end
	return range * (0.85 + 0.15 * input.aggression)
end

function MonsterBrain.knownSpotCount(b: Brain, p: Point): number
	for _, s in b.spots do
		if dist(s, p) <= SPOT_RADIUS then
			return s.count
		end
	end
	return 0
end

function MonsterBrain.rememberSpot(b: Brain, p: Point)
	for _, s in b.spots do
		if dist(s, p) <= SPOT_RADIUS then
			s.count += 1
			return
		end
	end
	table.insert(b.spots, { x = p.x, z = p.z, count = 1 })
	if #b.spots > 8 then
		table.remove(b.spots, 1)
	end
end

function MonsterBrain.canSee(b: Brain, input: Input, p: PlayerObs): boolean
	local d = dist(input.self, p)
	if d <= MonsterBrain.sightRange(b, input, p) then
		return true
	end
	-- A hiding place it has already caught you in twice no longer hides you.
	return MonsterBrain.knownSpotCount(b, p) >= 2 and d <= b.kind.sight * 1.2
end

------------------------------------------------------------------------------

local function findPlayer(input: Input, id: number?): PlayerObs?
	if not id then
		return nil
	end
	for _, p in input.players do
		if p.id == id then
			return p
		end
	end
	return nil
end

local function chooseTarget(b: Brain, input: Input): (PlayerObs?, number)
	local forced = findPlayer(input, input.forcedTarget)
	if forced then
		return forced, dist(input.self, forced)
	end
	local best: PlayerObs? = nil
	local bestScore, bestDist = -math.huge, math.huge
	local anyIsolated = false
	if b.kind.prefersIsolated then
		for _, p in input.players do
			if p.isolated and MonsterBrain.canSee(b, input, p) then
				anyIsolated = true
			end
		end
	end
	for _, p in input.players do
		if MonsterBrain.canSee(b, input, p) and (not anyIsolated or p.isolated) then
			local d = dist(input.self, p)
			local score = 1 / math.max(d, 1)
			if b.lastSeen and b.lastSeen.id == p.id then
				score *= 1.5 -- keeps focus on the same prey
			end
			if score > bestScore then
				best, bestScore, bestDist = p, score, d
			end
		end
	end
	return best, bestDist
end

local function ready(b: Brain, name: string, now: number): boolean
	return (b.cooldowns[name] or 0) <= now
end

local function kingAttack(b: Brain, input: Input, target: PlayerObs, d: number): string?
	local now = input.now
	local close = 0
	for _, p in input.players do
		if dist(input.self, p) <= 16 then
			close += 1
		end
	end
	local choice: string? = nil
	if close >= 2 and ready(b, "Slam", now) then
		choice = "Slam"
	elseif ready(b, "Summon", now) and input.rng() < 0.4 then
		choice = "Summon"
	elseif d > 14 and d < 45 and ready(b, "Charge", now) then
		choice = "Charge"
	elseif d <= b.kind.attackRange then
		choice = "Hit"
	end
	if choice and choice ~= "Hit" then
		b.cooldowns[choice] = now + (KING_COOLDOWNS :: { [string]: number })[choice]
	end
	return choice
end

local function intent(b: Brain, mode: string, moveTo: Point?, speed: number, faceTo: Point?, targetId: number?, attackKind: string?): Intent
	b.mode = mode
	return { mode = mode, moveTo = moveTo, speed = speed, faceTo = faceTo, targetId = targetId, attackKind = attackKind }
end

function MonsterBrain.step(b: Brain, input: Input): Intent
	local k = b.kind
	local now = input.now
	local me = input.self

	-- Daylight: the Watcher only watches, and runs when approached.
	if not input.isNight and k.dayWatch then
		local nearest: PlayerObs?, nd = nil, math.huge
		for _, p in input.players do
			local d = dist(me, p)
			if d < nd then
				nearest, nd = p, d
			end
		end
		if b.mode == "Flee" or (nearest and nd < 40) then
			if b.mode ~= "Flee" then
				b.point = away(me, nearest :: PlayerObs, 160)
			end
			return intent(b, "Flee", b.point, k.chaseSpeed, nil, nil)
		end
		return intent(b, "Watch", nil, 0, nearest and { x = nearest.x, z = nearest.z }, nil)
	end

	-- Already retreating: keep going.
	if b.mode == "Retreat" and now < b.modeUntil then
		return intent(b, "Retreat", b.point, k.chaseSpeed, nil, nil)
	end

	-- Strength in numbers.
	if k.retreatGroup then
		local needed = k.retreatGroup + (if input.aggression >= 1.5 then 1 else 0)
		for _, p in input.players do
			if p.groupSize >= needed and dist(me, p) < 30 then
				b.point = away(me, p, 70)
				b.modeUntil = now + 6
				b.revealedUntil = 0
				return intent(b, "Retreat", b.point, k.chaseSpeed, nil, nil)
			end
		end
	end

	-- The Mimic waits at its lure point until someone comes close alone.
	if k.lure and now >= b.revealedUntil then
		local lure = b.lurePoint or me
		for _, p in input.players do
			if dist(me, p) <= 10 then
				b.revealedUntil = now + 25
				return intent(b, "Attack", nil, 0, { x = p.x, z = p.z }, p.id, "Hit")
			end
		end
		return intent(b, "Lure", if dist(me, lure) > 2 then lure else nil, k.walkSpeed, nil, nil)
	end

	local target, d = chooseTarget(b, input)

	-- Early nights: it only watches, keeping its distance.
	if input.watchOnly then
		if target then
			local moveTo = if d < 40 then away(me, target, 30) else nil
			return intent(b, "Watch", moveTo, k.walkSpeed, { x = target.x, z = target.z }, target.id)
		end
	end

	-- THE STALKER: follow at a distance until the prey runs or time is up.
	if input.stalk and target and not b.stalkBroken then
		b.stalkSince = b.stalkSince or now
		if (target.sprinting and d < 70) or now - (b.stalkSince :: number) >= k.stalkTime then
			b.stalkBroken = true
		else
			local moveTo: Point? = nil
			if d < 42 then
				moveTo = away(me, target, 12)
			elseif d > 58 then
				moveTo = toward(me, target, d - 50)
			end
			return intent(b, "Stalk", moveTo, k.walkSpeed, { x = target.x, z = target.z }, target.id)
		end
	end

	if target then
		b.lastSeen = { id = target.id, x = target.x, z = target.z, t = now }
		b.targetId = target.id
		local tp = { x = target.x, z = target.z }
		if k.id == "King" then
			local attack = kingAttack(b, input, target, d)
			if attack then
				return intent(b, "Attack", nil, 0, tp, target.id, attack)
			end
		elseif d <= k.attackRange then
			return intent(b, "Attack", nil, 0, tp, target.id, "Hit")
		end
		local speed = k.chaseSpeed
		if target.shiningAt and MonsterBrain.fearsLight(b, input) then
			speed *= 0.5 -- the beam makes it hesitate
		end
		return intent(b, "Chase", MonsterBrain.clampToDark(b, input, tp), speed, tp, target.id)
	end

	-- Lost its target: remember where, then search there.
	if b.targetId and b.lastSeen then
		MonsterBrain.rememberSpot(b, b.lastSeen)
		b.targetId = nil
	end
	if b.lastSeen and now - b.lastSeen.t < k.searchTime then
		local p = { x = b.lastSeen.x, z = b.lastSeen.z }
		if dist(me, p) > 3 then
			return intent(b, "Search", MonsterBrain.clampToDark(b, input, p), k.walkSpeed * 1.3, nil, nil)
		end
	end

	-- Noise draws it in.
	local heard: Noise? = nil
	local heardScore = 0
	for _, n in input.noises do
		local nd = dist(me, n)
		if n.t > b.lastNoiseT and nd <= k.hearing * n.loudness then
			local score = n.loudness / math.max(nd, 1)
			if score > heardScore then
				heard, heardScore = n, score
			end
		end
	end
	if heard then
		b.lastNoiseT = heard.t
		b.point = { x = heard.x, z = heard.z }
		b.modeUntil = now + 15
		b.mode = "Investigate"
	end
	if b.mode == "Investigate" and b.point and now < b.modeUntil and dist(me, b.point) > 4 then
		return intent(b, "Investigate", MonsterBrain.clampToDark(b, input, b.point), k.walkSpeed * 1.4, nil, nil)
	end

	-- Drawn to the fire: creep up and circle the edge of the light.
	if b.mode == "Circle" and b.point and now < b.modeUntil then
		if dist(me, b.point) > 4 then
			return intent(b, "Circle", b.point, k.walkSpeed, nil, nil)
		end
		return intent(b, "Circle", nil, 0, nil, nil)
	end
	if input.isNight and #input.heat > 0 and input.rng() < 0.012 then
		local h = input.heat[1 + math.floor(input.rng() * #input.heat) % #input.heat]
		local a = input.rng() * math.pi * 2
		local r = h.radius + 6
		b.point = { x = h.x + math.cos(a) * r, z = h.z + math.sin(a) * r }
		b.modeUntil = now + 18
		return intent(b, "Circle", b.point, k.walkSpeed, nil, nil)
	end

	-- Wander.
	if not b.point or now >= b.nextWander or dist(me, b.point) < 4 or b.mode ~= "Wander" then
		local a = input.rng() * math.pi * 2
		local r = 30 + input.rng() * 70
		b.point = MonsterBrain.clampToDark(b, input, { x = me.x + math.cos(a) * r, z = me.z + math.sin(a) * r })
		b.nextWander = now + 10 + input.rng() * 10
	end
	return intent(b, "Wander", b.point, k.walkSpeed, nil, nil)
end

return MonsterBrain
