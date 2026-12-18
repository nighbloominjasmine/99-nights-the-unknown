--!strict
-- Achievements: each one is "stat reaches goal". Pure Luau (tested).
-- Stats are lifetime counters kept in the player's saved profile and only
-- ever increased by the server.

local Achievements = {}

export type Def = {
	id: string,
	name: string,
	description: string,
	stat: string,
	goal: number,
	xp: number,
	secret: boolean?, -- hidden in the journal until unlocked
}

Achievements.list = {
	{ id = "FirstNight", name = "First Night", description = "Survive your first night.", stat = "NightsSurvived", goal = 1, xp = 50 },
	{ id = "Nights10", name = "Getting Used to the Dark", description = "Survive 10 nights.", stat = "NightsSurvived", goal = 10, xp = 150 },
	{ id = "Nights50", name = "Creature of the Night", description = "Survive 50 nights.", stat = "NightsSurvived", goal = 50, xp = 500 },
	{ id = "Nights200", name = "Lives Out Here Now", description = "Survive 200 nights.", stat = "NightsSurvived", goal = 200, xp = 1500 },
	{ id = "Reach10", name = "The First Encounter", description = "Be there for night 10.", stat = "BestNight", goal = 10, xp = 150 },
	{ id = "Reach50", name = "Halfway", description = "Be there for night 50.", stat = "BestNight", goal = 50, xp = 600 },
	{ id = "Reach99", name = "The Final Night", description = "Be there for night 99.", stat = "BestNight", goal = 99, xp = 1500 },
	{ id = "RunComplete", name = "Day 100", description = "See the sun rise after the 99th night.", stat = "RunsCompleted", goal = 1, xp = 3000 },
	{ id = "Untouchable", name = "Untouchable", description = "Survive 10 nights without being downed.", stat = "CleanNights", goal = 10, xp = 300 },
	{ id = "Lumberjack", name = "Lumberjack", description = "Gather 500 wood.", stat = "Gathered_Wood", goal = 500, xp = 200 },
	{ id = "Quarry", name = "Quarry", description = "Gather 300 stone.", stat = "Gathered_Stone", goal = 300, xp = 200 },
	{ id = "Architect", name = "Architect", description = "Build 50 structures.", stat = "StructuresBuilt", goal = 50, xp = 250 },
	{ id = "Crafter", name = "Handy", description = "Craft 25 items.", stat = "ItemsCrafted", goal = 25, xp = 150 },
	{ id = "Scavenger", name = "Scavenger", description = "Search 40 crates.", stat = "CratesSearched", goal = 40, xp = 200 },
	{ id = "FirstBlood", name = "It Bleeds", description = "Kill a monster.", stat = "Kills", goal = 1, xp = 75 },
	{ id = "Hunter", name = "Monster Hunter", description = "Kill 100 monsters.", stat = "Kills", goal = 100, xp = 800 },
	{ id = "CrawlerBane", name = "Pest Control", description = "Kill 50 Crawlers.", stat = "Kills_Crawler", goal = 50, xp = 400 },
	{ id = "VoiceBreaker", name = "Never Follow the Voices", description = "Kill a Mimic.", stat = "Kills_Mimic", goal = 1, xp = 250 },
	{ id = "KingSlayer", name = "King Slayer", description = "Help bring down the Forest King.", stat = "KingsSlain", goal = 1, xp = 1000 },
	{ id = "Medic", name = "Field Medic", description = "Revive 10 teammates.", stat = "Revives", goal = 10, xp = 300 },
	{ id = "Angel", name = "Guardian Angel", description = "Revive 50 teammates.", stat = "Revives", goal = 50, xp = 1000 },
	{ id = "Rescuer", name = "Nobody Left Behind", description = "Rescue 5 lost survivors.", stat = "SurvivorsRescued", goal = 5, xp = 300 },
	{ id = "Listener", name = "Listener", description = "Find 3 signal sources.", stat = "CluesFound", goal = 3, xp = 300 },
	{ id = "Dealings", name = "Strange Dealings", description = "Trade with the Visitor 5 times.", stat = "VisitorTrades", goal = 5, xp = 250, secret = true },
	{ id = "Merchant", name = "Fair Trade", description = "Complete 10 trades with other players.", stat = "Trades", goal = 10, xp = 200 },
	{ id = "Errands", name = "Reliable", description = "Complete 25 missions.", stat = "MissionsCompleted", goal = 25, xp = 500 },
	-- The story, the places and the ending
	{ id = "FirstPage", name = "Whoever Finds This", description = "Find a page of M.'s diary.", stat = "PagesFound", goal = 1, xp = 75 },
	{ id = "Archivist", name = "The Whole Story", description = "Find all 10 pages of M.'s diary.", stat = "PagesFound", goal = 10, xp = 1000 },
	{ id = "Explorer", name = "Cartographer", description = "Discover all 10 places in the forest.", stat = "PlacesFound", goal = 10, xp = 600 },
	{ id = "Escaped", name = "Extraction", description = "Be on the helicopter when it leaves on day 100.", stat = "Escapes", goal = 1, xp = 2500 },
	{ id = "LeftBehind", name = "Part of the Forest", description = "Miss the helicopter.", stat = "LeftBehind", goal = 1, xp = 100, secret = true },
	{ id = "Followed", name = "You Followed the Voices", description = "Follow the light all the way.", stat = "LuresFollowed", goal = 1, xp = 150, secret = true },
	{ id = "Provider", name = "Living Off the Land", description = "Hunt 10 animals.", stat = "Hunted", goal = 10, xp = 250 },
	{ id = "Unbroken", name = "Unbroken", description = "Bring your sanity back from under 10%.", stat = "SanityRecovered", goal = 1, xp = 150 },
} :: { Def }

Achievements.byId = {} :: { [string]: Def }
for _, def in Achievements.list do
	Achievements.byId[def.id] = def
end

-- Achievements reached by `stats` that aren't in `unlocked` yet.
function Achievements.newlyUnlocked(stats: { [string]: number }, unlocked: { [string]: any }): { Def }
	local out = {}
	for _, def in Achievements.list do
		if unlocked[def.id] == nil and (stats[def.stat] or 0) >= def.goal then
			table.insert(out, def)
		end
	end
	return out
end

return Achievements
