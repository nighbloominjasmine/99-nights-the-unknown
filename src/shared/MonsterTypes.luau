--!strict
-- Monster stats. Pure data (no Roblox types) so the brain tests can load it.
-- Speeds are studs/second, ranges are studs, times are seconds. Health and
-- damage are base values: MonsterService scales them by night and party size.

export type MonsterKind = {
	id: string,
	name: string,
	health: number,
	damage: number,
	walkSpeed: number,
	chaseSpeed: number,
	sight: number, -- how far it sees a lit player at night
	hearing: number, -- how far it hears a loudness-1 noise
	attackRange: number,
	attackCooldown: number,
	windup: number, -- telegraph before a hit lands (dodgeable)
	radius: number, -- body size, for reach checks
	retreatGroup: number?, -- flees from this many players standing together
	lightFear: boolean, -- won't step into firelight...
	braveNight: number, -- ...until this night (or a Blood Moon)
	prefersIsolated: boolean,
	searchTime: number, -- keeps searching a lost target this long
	dayWatch: boolean, -- appears by day at a distance and runs if approached
	lure: boolean, -- hides and imitates voices
	stalkTime: number, -- STALKER: seconds of following before it strikes
	climbs: boolean, -- passes over walls instead of breaking them
}

local list: { MonsterKind } = {
	{
		id = "Watcher",
		name = "The Watcher",
		health = 140,
		damage = 26,
		walkSpeed = 9,
		chaseSpeed = 19,
		sight = 70,
		hearing = 110,
		attackRange = 7,
		attackCooldown = 2.2,
		windup = 0.7,
		radius = 1.5,
		retreatGroup = 3,
		lightFear = true,
		braveNight = 40,
		prefersIsolated = false,
		searchTime = 12,
		dayWatch = true,
		lure = false,
		stalkTime = 150,
		climbs = false,
	},
	{
		id = "Crawler",
		name = "The Crawler",
		health = 55,
		damage = 11,
		walkSpeed = 12,
		chaseSpeed = 25,
		sight = 45,
		hearing = 90,
		attackRange = 5,
		attackCooldown = 1.1,
		windup = 0.35,
		radius = 1.8,
		retreatGroup = 2,
		lightFear = true,
		braveNight = 60,
		prefersIsolated = true,
		searchTime = 8,
		dayWatch = false,
		lure = false,
		stalkTime = 0,
		climbs = true,
	},
	{
		id = "Mimic",
		name = "The Mimic",
		health = 90,
		damage = 32,
		walkSpeed = 10,
		chaseSpeed = 21,
		sight = 50,
		hearing = 70,
		attackRange = 7,
		attackCooldown = 2,
		windup = 0.5,
		radius = 2,
		retreatGroup = 2,
		lightFear = true,
		braveNight = 80,
		prefersIsolated = true,
		searchTime = 10,
		dayWatch = false,
		lure = true,
		stalkTime = 0,
		climbs = false,
	},
	{
		id = "King",
		name = "The Forest King",
		health = 900, -- + 450 per player, see MonsterService
		damage = 22,
		walkSpeed = 8,
		chaseSpeed = 13,
		sight = 140,
		hearing = 200,
		attackRange = 12,
		attackCooldown = 2.4,
		windup = 0.9,
		radius = 5,
		retreatGroup = nil, -- it does not flee
		lightFear = false,
		braveNight = 0,
		prefersIsolated = false,
		searchTime = 30,
		dayWatch = false,
		lure = false,
		stalkTime = 0,
		climbs = false,
	},
}

local byId: { [string]: MonsterKind } = {}
for _, k in list do
	byId[k.id] = k
end

return {
	list = list,
	byId = byId,
}
