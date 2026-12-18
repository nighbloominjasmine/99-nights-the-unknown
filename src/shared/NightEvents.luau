--!strict
-- Definitions for the Unknown Event System's night events.
-- `available = false` events are designed but depend on systems from later
-- stages (monsters, survivors, NPCs). The planner never picks them until they
-- are switched on, so a half-built event can never reach players.

export type EventDef = {
	id: string,
	name: string,
	subtitle: string,
	warning: string, -- what THE FINAL WARNING says when this event is coming
	weight: number, -- relative chance early in the run
	lateWeight: number, -- relative chance by night 99 (linear blend)
	minNight: number,
	cooldown: number, -- nights before it can repeat
	available: boolean,
	needs: string?, -- what is missing when not available
}

local list: { EventDef } = {
	{
		id = "BLOOD_MOON",
		name = "BLOOD MOON",
		subtitle = "The sky bleeds. Whatever hunts tonight hunts harder.",
		warning = "\"...tomorrow the moon will bleed...\"",
		weight = 6,
		lateWeight = 12,
		minNight = 4,
		cooldown = 6,
		available = true,
	},
	{
		id = "THE_SILENCE",
		name = "THE SILENCE",
		subtitle = "Every sound in the forest has stopped. Only your footsteps remain.",
		warning = "\"...listen closely tomorrow. Then listen to nothing...\"",
		weight = 8,
		lateWeight = 8,
		minNight = 3,
		cooldown = 4,
		available = true,
	},
	{
		id = "THE_STALKER",
		name = "THE STALKER",
		subtitle = "Something is watching from the tree line. It has not looked away.",
		warning = "\"...it will follow you tomorrow. Don't run...\"",
		weight = 8,
		lateWeight = 10,
		minNight = 6,
		cooldown = 5,
		available = true,
	},
	{
		id = "POWER_OUTAGE",
		name = "POWER OUTAGE",
		subtitle = "The camp lights are dead. Find the backup generator.",
		warning = "\"...the lights will die tomorrow. Know where the generator is...\"",
		weight = 9,
		lateWeight = 7,
		minNight = 2,
		cooldown = 4,
		available = true,
	},
	{
		id = "MISSING_SURVIVOR",
		name = "THE MISSING SURVIVOR",
		subtitle = "Someone is gone from camp. Find them before morning.",
		warning = "\"...count your people tomorrow night...\"",
		weight = 7,
		lateWeight = 7,
		minNight = 8,
		cooldown = 6,
		available = true,
	},
	{
		id = "THE_HUNT",
		name = "THE HUNT",
		subtitle = "One of you has been chosen.",
		warning = "\"...it has picked one of you for tomorrow...\"",
		weight = 5,
		lateWeight = 11,
		minNight = 12,
		cooldown = 7,
		available = true,
	},
	{
		id = "STRANGE_VISITOR",
		name = "THE STRANGE VISITOR",
		subtitle = "Someone is sitting by your fire. They want to trade.",
		warning = "\"...a guest will come tomorrow. Don't take what it offers...\"",
		weight = 6,
		lateWeight = 6,
		minNight = 5,
		cooldown = 8,
		available = true,
	},
	{
		id = "THE_FOG",
		name = "THE FOG",
		subtitle = "A wall of fog swallows the forest. Stay close to each other.",
		warning = "\"...tomorrow you won't see your own hands...\"",
		weight = 9,
		lateWeight = 8,
		minNight = 2,
		cooldown = 3,
		available = true,
	},
	{
		id = "ABANDONED_SIGNAL",
		name = "THE ABANDONED SIGNAL",
		subtitle = "The camp radio crackles to life. Someone is broadcasting.",
		warning = "\"...keep the radio on tomorrow...\"",
		weight = 7,
		lateWeight = 6,
		minNight = 3,
		cooldown = 5,
		available = true,
	},
	{
		id = "THE_VOICES",
		name = "THE VOICES",
		subtitle = "Someone is calling your name from the trees. There is a light. Don't follow it.",
		warning = "\"...they will call you by name tomorrow. You know the rule...\"",
		weight = 7,
		lateWeight = 9,
		minNight = 5,
		cooldown = 5,
		available = true,
	},
	{
		id = "FINAL_WARNING",
		name = "THE FINAL WARNING",
		subtitle = "A voice you don't recognise speaks through the static.",
		warning = "",
		weight = 5,
		lateWeight = 6,
		minNight = 4,
		cooldown = 6,
		available = true,
	},
}

local byId: { [string]: EventDef } = {}
for _, def in list do
	byId[def.id] = def
end

return {
	list = list,
	byId = byId,
}
