--!strict
-- Crafting recipes. `nearFire` recipes need the crafter inside any
-- campfire's warmth radius (the camp fire or one the players built).

export type Recipe = {
	id: string,
	output: string,
	amount: number,
	cost: { [string]: number },
	nearFire: boolean,
}

local list: { Recipe } = {
	{ id = "StoneAxe", output = "StoneAxe", amount = 1, cost = { Wood = 3, Stone = 2, Fiber = 2 }, nearFire = false },
	{ id = "StonePickaxe", output = "StonePickaxe", amount = 1, cost = { Wood = 3, Stone = 3, Fiber = 2 }, nearFire = false },
	{ id = "Spear", output = "Spear", amount = 1, cost = { Wood = 4, Stone = 2, Fiber = 2 }, nearFire = false },
	{ id = "Bandage", output = "Bandage", amount = 1, cost = { Fiber = 3 }, nearFire = false },
	{ id = "Battery", output = "Battery", amount = 1, cost = { Scrap = 3, Fiber = 1 }, nearFire = true },
	{ id = "CookedMeat", output = "CookedMeat", amount = 1, cost = { RawMeat = 1 }, nearFire = true },
	{ id = "HerbalTea", output = "HerbalTea", amount = 1, cost = { Berries = 2, Fiber = 2 }, nearFire = true },
}

local byId: { [string]: Recipe } = {}
for _, r in list do
	byId[r.id] = r
end

return {
	list = list,
	byId = byId,
}
