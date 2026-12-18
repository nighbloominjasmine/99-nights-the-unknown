--!strict
-- Every item that can sit in a backpack or in camp storage.

export type ItemDef = {
	id: string,
	name: string,
	description: string,
	kind: string, -- material | food | medical | power | tool | weapon | key
	stack: number, -- max per slot
	color: Color3, -- tile colour in the UI
	hunger: number?, -- food: hunger restored
	heal: number?, -- medical: health restored
	battery: number?, -- power: flashlight battery restored
	gatherBonus: string?, -- tool: node kind it improves (Tree | Rock)
	damage: number?, -- weapon: damage per hit against monsters
	calm: number?, -- restores this much sanity
}

local list: { ItemDef } = {
	{ id = "Wood", name = "Wood", description = "Chopped from trees. Builds almost everything.", kind = "material", stack = 50, color = Color3.fromRGB(140, 100, 62) },
	{ id = "Stone", name = "Stone", description = "Broken from rocks.", kind = "material", stack = 50, color = Color3.fromRGB(130, 130, 136) },
	{ id = "Fiber", name = "Fiber", description = "Tough plant fibre from bushes. Used for bandages and bindings.", kind = "material", stack = 40, color = Color3.fromRGB(120, 150, 80) },
	{ id = "Scrap", name = "Scrap Metal", description = "Salvaged from wrecks and ruins.", kind = "material", stack = 30, color = Color3.fromRGB(150, 110, 90) },
	{ id = "Berries", name = "Berries", description = "Sour, but they keep you going. +18 hunger.", kind = "food", stack = 20, color = Color3.fromRGB(170, 40, 60), hunger = 18 },
	{ id = "CannedFood", name = "Canned Food", description = "Expired years ago. +40 hunger.", kind = "food", stack = 10, color = Color3.fromRGB(190, 160, 90), hunger = 40 },
	{ id = "Bandage", name = "Bandage", description = "Restores 35 health.", kind = "medical", stack = 10, color = Color3.fromRGB(230, 225, 215), heal = 35 },
	{ id = "HerbalTea", name = "Herbal Tea", description = "Bitter and hot. Steadies your mind. +30 sanity, +8 hunger.", kind = "food", stack = 5, color = Color3.fromRGB(150, 170, 90), hunger = 8, calm = 30 },
	{ id = "Pills", name = "Calming Pills", description = "From the station's medical cabinet. +55 sanity.", kind = "medical", stack = 5, color = Color3.fromRGB(200, 220, 240), calm = 55 },
	{ id = "RawMeat", name = "Raw Meat", description = "From a deer or a hare. Barely edible raw (+6 hunger). Cook it at the fire.", kind = "food", stack = 10, color = Color3.fromRGB(170, 70, 70), hunger = 6 },
	{ id = "CookedMeat", name = "Cooked Meat", description = "Hot, smoky, real food. +45 hunger.", kind = "food", stack = 10, color = Color3.fromRGB(130, 80, 50), hunger = 45 },
	{ id = "Battery", name = "Battery", description = "Restores 60% flashlight charge.", kind = "power", stack = 5, color = Color3.fromRGB(240, 210, 90), battery = 60 },
	{ id = "StoneAxe", name = "Stone Axe", description = "Chop faster and get double wood.", kind = "tool", stack = 1, color = Color3.fromRGB(110, 90, 70), gatherBonus = "Tree" },
	{ id = "StonePickaxe", name = "Stone Pickaxe", description = "Mine faster and get double stone.", kind = "tool", stack = 1, color = Color3.fromRGB(100, 100, 110), gatherBonus = "Rock" },
	{ id = "Spear", name = "Spear", description = "Fire-hardened point. 14 damage against monsters.", kind = "weapon", stack = 1, color = Color3.fromRGB(150, 120, 80), damage = 14 },
	{ id = "KingsHeart", name = "King's Heart", description = "Still beating, slowly. The forest goes quiet around it.", kind = "key", stack = 3, color = Color3.fromRGB(90, 200, 110) },
	{ id = "StrangeIdol", name = "Strange Idol", description = "Warm to the touch. You don't remember agreeing to take it.", kind = "key", stack = 5, color = Color3.fromRGB(120, 60, 140) },
}

local byId: { [string]: ItemDef } = {}
for _, def in list do
	byId[def.id] = def
end

return {
	list = list,
	byId = byId,
}
