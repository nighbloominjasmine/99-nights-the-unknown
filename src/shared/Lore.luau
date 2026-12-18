--!strict
-- The story: ten pages, one hidden in each place of the forest. Most are from
-- M.'s diary (the person who left the note at camp); two are documents M.
-- found. Read in order, they explain the voices. Pure data.
--
-- Found pages are saved in the profile as stats ("Page_<id>" = 1, plus the
-- "PagesFound" counter), so they stay found across runs.

export type Page = {
	id: string,
	order: number,
	location: string, -- Locations id where it lies
	title: string,
	text: string,
}

local list: { Page } = {
	{
		id = "Road",
		order = 1,
		location = "CrashSite",
		title = "Day 1 - The Road",
		text = [[I'm writing this down so somebody knows.

We drove in at dusk, following the map to Northwood Station. Then the road just... wasn't there any more. Ilya swerved. When I woke up the car was in the trees, and the trees were wrong. Too close together. Too quiet.

Ilya is gone. His door was open.

I heard him calling me from the woods for an hour. I didn't go.

I'm glad I didn't go.

- M.]],
	},
	{
		id = "Village",
		order = 2,
		location = "Village",
		title = "Day 6 - The Village",
		text = [[Found a village. Plates still on the tables, coats still on the hooks.

Every door is bolted from the OUTSIDE. Somebody wanted the people in these houses to stay in. Or wanted something else to stay out.

One word is painted in red over every doorway: QUIET.

I slept in a cellar. Something walked up and down the street all night, trying every door, very politely.

- M.]],
	},
	{
		id = "Lake",
		order = 3,
		location = "Lake",
		title = "Day 11 - The Lake",
		text = [[Don't talk near the lake.

I said my own name out loud, just to hear a voice. A second later the water said it back. Then it said it again, closer, in my mother's voice.

I think it's learning. It needs to hear a voice a few times before it can use it.

Don't let it hear yours.

- M.]],
	},
	{
		id = "Facility",
		order = 4,
		location = "Facility",
		title = "Northwood Station - Research Log 7",
		text = [[SUBJECT: "THE CHOIR"

The organism does not hunt by sight. It hunts by invitation. It can reproduce any voice after three exposures, and uses that voice to call prey away from the light.

All staff are reminded: do not answer voices after dark. Even familiar ones. ESPECIALLY familiar ones.

Dr. Hale walked out of the east door at 02:14. We can still hear her on channel 4. She says she's fine. She says we should come and see.

- Log ends -]],
	},
	{
		id = "Order",
		order = 5,
		location = "MilitaryBase",
		title = "Order 99 - Quarantine",
		text = [[TO ALL UNITS.

The Northwood zone is sealed. Do not respond to radio traffic from inside the perimeter. It is not us. It is not the station.

Survivors who keep a fire burning for ninety-nine nights in a row are to be picked up at dawn on the hundredth day, from the landing pad at this base.

Anyone who is not on the pad when the helicopter leaves is to be considered part of the forest.

- Command]],
	},
	{
		id = "Keepers",
		order = 6,
		location = "Ruins",
		title = "Day 23 - The Fire Keepers",
		text = [[The stones here are older than anything should be.

The carvings show people sitting around a fire, and tall thin shapes standing just outside the light. Ninety-nine marks run around the edge of the circle. On the last stone the sun rises, and the shapes are gone.

They knew. Keep the fire for 99 nights and the forest has to let you go. That's the rule.

It has to follow its own rule. It HAS to.

- M.]],
	},
	{
		id = "Below",
		order = 7,
		location = "Tunnels",
		title = "Day 37 - Below",
		text = [[The soldiers dug these tunnels to reach the station without walking through the trees. It didn't help them.

Down here I heard my sister calling me by my childhood nickname. Nobody alive knows that name. My sister died in 2009.

I stood in the dark and listened to her for a long time.

When it uses someone you love, that's the worst it will ever be. Walk away. Please, walk away.

- M.]],
	},
	{
		id = "Notes",
		order = 8,
		location = "Territory",
		title = "Day 52 - What I Know",
		text = [[Notes, in case my head goes.

The tall one, the Watcher, won't come into strong light until the nights get long. It waits until you look away.

The fast low ones hunt whoever is alone. Stay in pairs.

The one that looks like a person can't stay hidden when two of you look at it.

And there's something under all of it. A king. The trees bow when it walks.

- M.]],
	},
	{
		id = "Tally",
		order = 9,
		location = "Caves",
		title = "Day 98 - The Tally",
		text = [[I live in this cave now. My fire went out on night 41 and I've been running ever since.

I scratched the nights on the wall so I wouldn't lose count. Ninety-eight.

It knows my name. It calls me in MY voice now. Tomorrow is the last night.

If you find this, maybe I made it. Or maybe I'm one of the voices.

If you hear me calling - don't come.

- M.]],
	},
	{
		id = "Choir",
		order = 10,
		location = "Heart",
		title = "The Last Page",
		text = [[It isn't a monster. It's a choir.

Every voice it uses belongs to someone it took. Ilya. Dr. Hale. The villagers. My sister. They're all in here, in the roots, singing for somebody new.

If you follow them, you join them. If you don't - if you keep your fire for ninety-nine nights - the rule says it has to let you go.

I'm so close. I can hear them saying my name.

They sound so happy.

- M.]],
	},
}

table.sort(list, function(a: Page, b: Page): boolean
	return a.order < b.order
end)

local byId: { [string]: Page } = {}
for _, p in list do
	byId[p.id] = p
end

return {
	list = list,
	byId = byId,
	statKey = function(id: string): string
		return "Page_" .. id
	end,
}
