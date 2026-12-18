--!strict
-- Cosmetics: earned through play (levels and achievements) or bought in the
-- shop (Shared/Shop). Cosmetic only: none changes gameplay, and nothing sold
-- can be earned faster by paying. Pure Luau (tested).
--
-- Slots:
--   Title       shown under your name on teammate tags and in the TEAM window
--   Flashlight  the colour of your beam (everyone sees it)

local Cosmetics = {}

export type Def = {
	id: string,
	slot: string,
	name: string,
	level: number?, -- unlocked at this level
	achievement: string?, -- or by this achievement
	purchase: boolean?, -- Stage 7: sold for Robux (never affects gameplay)
	rgb: { number }?, -- Flashlight colour (r, g, b); Color3 is built in Roblox only
	text: string?, -- Title
}

Cosmetics.Slots = { "Title", "Flashlight" }

Cosmetics.list = {
	-- Titles
	{ id = "TitleSurvivor", slot = "Title", name = "Survivor", text = "Survivor", level = 1 },
	{ id = "TitleNightOwl", slot = "Title", name = "Night Owl", text = "Night Owl", level = 5 },
	{ id = "TitleVeteran", slot = "Title", name = "Veteran", text = "Veteran", level = 25 },
	{ id = "TitleElder", slot = "Title", name = "Elder of the Woods", text = "Elder of the Woods", level = 60 },
	{ id = "TitleWoodsman", slot = "Title", name = "Woodsman", text = "Woodsman", achievement = "Lumberjack" },
	{ id = "TitleMedic", slot = "Title", name = "Field Medic", text = "Field Medic", achievement = "Medic" },
	{ id = "TitleHunter", slot = "Title", name = "Monster Hunter", text = "Monster Hunter", achievement = "Hunter" },
	{ id = "TitleDeaf", slot = "Title", name = "Didn't Listen", text = "Didn't Listen", achievement = "VoiceBreaker" },
	{ id = "TitleKingslayer", slot = "Title", name = "Kingslayer", text = "Kingslayer", achievement = "KingSlayer" },
	{ id = "TitleUnknown", slot = "Title", name = "The Unknown", text = "The Unknown", achievement = "RunComplete" },
	{ id = "TitleArchivist", slot = "Title", name = "Keeper of Pages", text = "Keeper of Pages", achievement = "Archivist" },
	{ id = "TitleExtracted", slot = "Title", name = "Extracted", text = "Extracted", achievement = "Escaped" },
	{ id = "TitleChoir", slot = "Title", name = "Heard the Choir", text = "Heard the Choir", achievement = "Followed" },
	{ id = "TitleFirewatch", slot = "Title", name = "Firewatch", text = "Firewatch", purchase = true },
	{ id = "TitleLantern", slot = "Title", name = "Lantern Bearer", text = "Lantern Bearer", purchase = true },
	{ id = "TitleSupporter", slot = "Title", name = "Supporter", text = "Supporter", purchase = true },
	{ id = "TitlePatron", slot = "Title", name = "Patron of the Camp", text = "Patron of the Camp", purchase = true },
	-- Flashlight beams
	{ id = "BeamWarm", slot = "Flashlight", name = "Warm", rgb = { 255, 244, 222 }, level = 1 },
	{ id = "BeamDaylight", slot = "Flashlight", name = "Daylight", rgb = { 235, 245, 255 }, level = 3 },
	{ id = "BeamIce", slot = "Flashlight", name = "Ice", rgb = { 170, 215, 255 }, level = 10 },
	{ id = "BeamEmerald", slot = "Flashlight", name = "Emerald", rgb = { 150, 255, 180 }, level = 20 },
	{ id = "BeamViolet", slot = "Flashlight", name = "Violet", rgb = { 200, 160, 255 }, level = 40 },
	{ id = "BeamAmber", slot = "Flashlight", name = "Amber", rgb = { 255, 190, 90 }, achievement = "Nights50" },
	{ id = "BeamCrimson", slot = "Flashlight", name = "Crimson", rgb = { 255, 110, 100 }, achievement = "KingSlayer" },
	{ id = "BeamRescue", slot = "Flashlight", name = "Rescue Flare", rgb = { 255, 90, 70 }, achievement = "Escaped" },
	{ id = "BeamCartographer", slot = "Flashlight", name = "Northwood Blue", rgb = { 120, 170, 255 }, achievement = "Explorer" },
	{ id = "BeamEmber", slot = "Flashlight", name = "Ember", rgb = { 255, 140, 70 }, purchase = true },
	{ id = "BeamMoon", slot = "Flashlight", name = "Moonlight", rgb = { 200, 210, 255 }, purchase = true },
	{ id = "BeamSpectral", slot = "Flashlight", name = "Spectral", rgb = { 130, 255, 225 }, purchase = true },
	{ id = "BeamRose", slot = "Flashlight", name = "Rose", rgb = { 255, 160, 205 }, purchase = true },
	{ id = "BeamGold", slot = "Flashlight", name = "Gold", rgb = { 255, 215, 120 }, purchase = true },
} :: { Def }

Cosmetics.byId = {} :: { [string]: Def }
for _, def in Cosmetics.list do
	Cosmetics.byId[def.id] = def
end

Cosmetics.Defaults = { Title = "TitleSurvivor", Flashlight = "BeamWarm" } :: { [string]: string }

-- Roblox only (the test runner has no Color3).
function Cosmetics.color(def: Def): Color3
	local c = def.rgb or { 255, 244, 222 }
	return Color3.fromRGB(c[1], c[2], c[3])
end

function Cosmetics.isUnlocked(def: Def, level: number, achievements: { [string]: any }, owned: { [string]: any }): boolean
	if owned[def.id] ~= nil then
		return true
	end
	if def.level and level >= def.level then
		return true
	end
	if def.achievement and achievements[def.achievement] ~= nil then
		return true
	end
	return false
end

return Cosmetics
