--!strict
-- Shop: what can be bought with Robux. Pure Luau (tested).
--
-- The rules this game sells by (checked by tests/Shop.spec.luau):
--   * Everything sold is cosmetic: an item can only grant Cosmetics entries
--     marked `purchase = true`. Nothing sold touches health, damage, speed,
--     items, XP, revives or anything else in play.
--   * Nothing earnable is sold: purchase cosmetics have no level or
--     achievement unlock, and earned cosmetics can't be bought.
--   * No random rewards: every item says exactly what it gives.
--   * No timers or "limited time" pressure.
--
-- The Robux price is set on the product in the Creator Dashboard; `robux` here
-- is only the suggested price, used for the label until the real price loads.
-- Product and pass ids live in Config.Monetization (0 = not set up yet, the
-- item shows as "Not on sale").

local Shop = {}

export type Kind = "product" | "pass"

export type Item = {
	id: string,
	kind: Kind,
	name: string,
	description: string,
	grants: { string }, -- Cosmetics ids
	robux: number, -- suggested price
	repeatable: boolean?, -- a tip can be bought again; it grants nothing new
}

Shop.list = {
	{
		id = "BeamEmber",
		kind = "product",
		name = "Ember Beam",
		description = "A flashlight beam the colour of a dying fire.",
		grants = { "BeamEmber" },
		robux = 49,
	},
	{
		id = "BeamMoon",
		kind = "product",
		name = "Moonlight Beam",
		description = "Pale, cold, blue-white light.",
		grants = { "BeamMoon" },
		robux = 49,
	},
	{
		id = "BeamSpectral",
		kind = "product",
		name = "Spectral Beam",
		description = "A sickly green-teal glow. The Watchers don't seem to mind.",
		grants = { "BeamSpectral" },
		robux = 49,
	},
	{
		id = "BeamRose",
		kind = "product",
		name = "Rose Beam",
		description = "Soft pink light, for the brave.",
		grants = { "BeamRose" },
		robux = 49,
	},
	{
		id = "BeamBundle",
		kind = "product",
		name = "Four Lights Bundle",
		description = "Ember, Moonlight, Spectral and Rose beams together.",
		grants = { "BeamEmber", "BeamMoon", "BeamSpectral", "BeamRose" },
		robux = 149,
	},
	{
		id = "TitleFirewatch",
		kind = "product",
		name = "Title: Firewatch",
		description = "Shown under your name.",
		grants = { "TitleFirewatch" },
		robux = 25,
	},
	{
		id = "TitleLantern",
		kind = "product",
		name = "Title: Lantern Bearer",
		description = "Shown under your name.",
		grants = { "TitleLantern" },
		robux = 25,
	},
	{
		id = "Tip",
		kind = "product",
		name = "Tip the developer",
		description = "Says thanks. Grants the title \"Patron of the Camp\" (once) and nothing else.",
		grants = { "TitlePatron" },
		robux = 10,
		repeatable = true,
	},
	{
		id = "Supporter",
		kind = "pass",
		name = "Supporter Pass",
		description = "The \"Supporter\" title and the Gold beam. Cosmetic only, forever.",
		grants = { "TitleSupporter", "BeamGold" },
		robux = 199,
	},
} :: { Item }

Shop.byId = {} :: { [string]: Item }
for _, item in Shop.list do
	Shop.byId[item.id] = item
end

-- How many of the item's cosmetics the player already owns.
function Shop.ownedCount(item: Item, owned: { [string]: any }): number
	local n = 0
	for _, id in item.grants do
		if owned[id] ~= nil then
			n += 1
		end
	end
	return n
end

-- Whether buying is pointless (everything already owned). Tips never are.
function Shop.fullyOwned(item: Item, owned: { [string]: any }): boolean
	return not item.repeatable and Shop.ownedCount(item, owned) == #item.grants
end

-- Maps Roblox ids to items from Config.Monetization's id tables.
-- Ids of 0 (not set up) or that appear twice are ignored.
function Shop.indexIds(ids: { [string]: number }, kind: Kind): { [number]: Item }
	local out: { [number]: Item } = {}
	local seen: { [number]: number } = {}
	for itemId, robloxId in ids do
		local item = Shop.byId[itemId]
		if item and item.kind == kind and typeof(robloxId) == "number" and robloxId > 0 then
			seen[robloxId] = (seen[robloxId] or 0) + 1
			out[robloxId] = item
		end
	end
	for robloxId, count in seen do
		if count > 1 then
			out[robloxId] = nil -- ambiguous: refuse rather than grant the wrong thing
		end
	end
	return out
end

return Shop
