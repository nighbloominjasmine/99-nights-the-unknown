--!strict
-- The ten places of the forest: where they are, how big, and what they do to
-- your mind. Pure data, shared by the map builder (server), discovery and
-- sanity (server) and the client (place titles, ambience).

export type Location = {
	id: string,
	name: string,
	subtitle: string, -- shown under the name the first time you arrive
	pos: Vector3, -- centre, on the ground plane (y is found by raycast)
	radius: number, -- inside this you are "at" the place
	clear: number, -- trees and scatter are kept this far away
	unease: number, -- sanity drain multiplier while inside (1 = normal)
}

-- The specs run this in plain Luau, where Vector3 doesn't exist; there a
-- point is a table with the same X/Y/Z fields.
local function v3(x: number, y: number, z: number): Vector3
	local V = (Vector3 :: any)
	if V then
		return V.new(x, y, z)
	end
	return ({ X = x, Y = y, Z = z } :: any) :: Vector3
end

local list: { Location } = {
	{
		id = "CrashSite",
		name = "THE CRASH SITE",
		subtitle = "The road ends here. So did the car.",
		pos = v3(-82, 0, 28),
		radius = 30,
		clear = 0,
		unease = 1,
	},
	{
		id = "Village",
		name = "THE ABANDONED VILLAGE",
		subtitle = "Every door was locked from the outside.",
		pos = v3(-290, 0, -300),
		radius = 55,
		clear = 0,
		unease = 1.1,
	},
	{
		id = "Lake",
		name = "THE DARK LAKE",
		subtitle = "The water is too still. It answers, a second late.",
		pos = v3(260, 0, -220),
		radius = 95,
		clear = 0,
		unease = 1.15,
	},
	{
		id = "Facility",
		name = "THE RESEARCH FACILITY",
		subtitle = "Northwood Station. The lights still come on at night.",
		pos = v3(0, 0, -470),
		radius = 50,
		clear = 46,
		unease = 1.2,
	},
	{
		id = "MilitaryBase",
		name = "THE ABANDONED MILITARY BASE",
		subtitle = "Quarantine Zone. Nobody came back for the trucks.",
		pos = v3(455, 0, 30),
		radius = 50,
		clear = 48,
		unease = 1,
	},
	{
		id = "Ruins",
		name = "THE ANCIENT RUINS",
		subtitle = "Someone kept a fire here, long before you.",
		pos = v3(350, 0, 335),
		radius = 40,
		clear = 36,
		unease = 1.25,
	},
	{
		id = "Tunnels",
		name = "THE UNDERGROUND TUNNELS",
		subtitle = "The air comes up warm. Something down there is breathing.",
		pos = v3(-395, 0, 295),
		radius = 40,
		clear = 26,
		unease = 1.4,
	},
	{
		id = "Caves",
		name = "THE HIDDEN CAVES",
		subtitle = "Someone lived here. They counted the nights on the wall.",
		pos = v3(150, 0, 455),
		radius = 42,
		clear = 40,
		unease = 1.3,
	},
	{
		id = "Territory",
		name = "MONSTER TERRITORY",
		subtitle = "Bones. Nests. Claw marks higher than your head.",
		pos = v3(-455, 0, -60),
		radius = 55,
		clear = 34,
		unease = 1.8,
	},
	{
		id = "Heart",
		name = "THE HEART OF THE FOREST",
		subtitle = "This is where the voices come from.",
		pos = v3(-120, 0, 465),
		radius = 50,
		clear = 44,
		unease = 2.2,
	},
}

local byId: { [string]: Location } = {}
for _, loc in list do
	byId[loc.id] = loc
end

local function flatDistance(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- The place `pos` is inside, if any.
local function at(pos: Vector3): Location?
	for _, loc in list do
		if flatDistance(pos, loc.pos) <= loc.radius then
			return loc
		end
	end
	return nil
end

-- False when `pos` is inside a place's cleared area (no trees there).
local function clearOf(pos: Vector3, margin: number?): boolean
	for _, loc in list do
		if loc.clear > 0 and flatDistance(pos, loc.pos) <= loc.clear + (margin or 0) then
			return false
		end
	end
	return true
end

return {
	list = list,
	byId = byId,
	at = at,
	clearOf = clearOf,
}
