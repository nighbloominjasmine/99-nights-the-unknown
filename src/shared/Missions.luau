--!strict
-- Missions: three short goals per player at a time. A mission records the
-- stat's value when it was handed out; progress is the stat's growth since.
-- Finishing one pays XP and draws a new one. Pure Luau (tested).

local Missions = {}

export type Def = {
	id: string,
	text: string, -- %d is replaced by the goal
	stat: string,
	goals: { number },
	xpPer: number, -- XP per unit of goal
	minLevel: number?,
	needsTeam: boolean?, -- only offered with 2+ players in the server
}

export type State = { id: string, goal: number, start: number, xp: number }

Missions.Slots = 3
Missions.RerollCooldown = 600 -- seconds between free rerolls

Missions.list = {
	{ id = "Chop", text = "Chop %d wood", stat = "Gathered_Wood", goals = { 20, 40, 60 }, xpPer = 2 },
	{ id = "Mine", text = "Mine %d stone", stat = "Gathered_Stone", goals = { 15, 30 }, xpPer = 3 },
	{ id = "Fibre", text = "Gather %d fibre", stat = "Gathered_Fiber", goals = { 10, 20 }, xpPer = 3 },
	{ id = "Build", text = "Build %d structures", stat = "StructuresBuilt", goals = { 3, 6 }, xpPer = 15 },
	{ id = "Craft", text = "Craft %d items", stat = "ItemsCrafted", goals = { 2, 4 }, xpPer = 20 },
	{ id = "Loot", text = "Search %d crates", stat = "CratesSearched", goals = { 3, 6 }, xpPer = 15 },
	{ id = "Eat", text = "Eat %d meals", stat = "FoodEaten", goals = { 3, 5 }, xpPer = 10 },
	{ id = "Survive", text = "Survive %d nights", stat = "NightsSurvived", goals = { 1, 2, 3 }, xpPer = 60 },
	{ id = "Clean", text = "Survive %d night(s) without going down", stat = "CleanNights", goals = { 1, 2 }, xpPer = 90 },
	{ id = "Kill", text = "Kill %d monsters", stat = "Kills", goals = { 2, 4 }, xpPer = 40, minLevel = 3 },
	{ id = "Crawlers", text = "Kill %d Crawlers", stat = "Kills_Crawler", goals = { 2, 3 }, xpPer = 45, minLevel = 5 },
	{ id = "Rescue", text = "Rescue %d lost survivor(s)", stat = "SurvivorsRescued", goals = { 1 }, xpPer = 120, minLevel = 2 },
	{ id = "Revive", text = "Revive %d teammate(s)", stat = "Revives", goals = { 1, 2 }, xpPer = 80, needsTeam = true },
	{ id = "Trade", text = "Complete %d trade(s) with other players", stat = "Trades", goals = { 1 }, xpPer = 60, needsTeam = true },
} :: { Def }

Missions.byId = {} :: { [string]: Def }
for _, def in Missions.list do
	Missions.byId[def.id] = def
end

export type Context = { level: number, team: boolean, stats: { [string]: number } }

-- Draws a mission whose id isn't in `exclude`. `rand(n)` returns 1..n.
function Missions.roll(rand: (n: number) -> number, exclude: { [string]: boolean }, ctx: Context): State?
	local pool: { Def } = {}
	for _, def in Missions.list do
		if not exclude[def.id] and ctx.level >= (def.minLevel or 1) and (ctx.team or not def.needsTeam) then
			table.insert(pool, def)
		end
	end
	if #pool == 0 then
		return nil
	end
	local def = pool[rand(#pool)]
	local goal = def.goals[rand(#def.goals)]
	return { id = def.id, goal = goal, start = ctx.stats[def.stat] or 0, xp = goal * def.xpPer }
end

function Missions.progress(m: State, stats: { [string]: number }): number
	local def = Missions.byId[m.id]
	if not def then
		return 0
	end
	return math.clamp((stats[def.stat] or 0) - m.start, 0, m.goal)
end

function Missions.describe(m: State): string
	local def = Missions.byId[m.id]
	return if def then string.format(def.text, m.goal) else m.id
end

-- Fills empty slots up to Missions.Slots, never duplicating an id.
function Missions.fill(active: { State }, rand: (n: number) -> number, ctx: Context)
	local exclude: { [string]: boolean } = {}
	for _, m in active do
		exclude[m.id] = true
	end
	while #active < Missions.Slots do
		local m = Missions.roll(rand, exclude, ctx)
		if not m then
			break
		end
		exclude[m.id] = true
		table.insert(active, m)
	end
end

return Missions
