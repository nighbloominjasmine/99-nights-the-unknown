-- luau tests/Inventory.spec.luau
local Inventory = require("../src/shared/Inventory")

local STACKS: { [string]: number } = { Wood = 50, Stone = 50, Battery = 5, Axe = 1 }
local function stackOf(id: string): number?
	return STACKS[id]
end

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

-- Slots
local items: { [string]: number } = {}
check(Inventory.slotsUsed(items, stackOf) == 0, "empty uses 0 slots")
check(Inventory.add(items, "Wood", 120, 20, stackOf) == 120, "add 120 wood")
check(Inventory.slotsUsed(items, stackOf) == 3, "120 wood = 3 slots")
check(Inventory.add(items, "Battery", 6, 20, stackOf) == 6, "add 6 batteries")
check(Inventory.slotsUsed(items, stackOf) == 5, "3 + 2 slots")

-- Capacity: 3 slots total, 1 used by an axe -> 100 wood max
local small: { [string]: number } = { Axe = 1 }
check(Inventory.roomFor(small, "Wood", 3, stackOf) == 100, "room for 100 wood")
check(Inventory.add(small, "Wood", 130, 3, stackOf) == 100, "only 100 wood added")
check(Inventory.add(small, "Stone", 1, 3, stackOf) == 0, "full: no stone")
check(Inventory.roomFor(small, "Wood", 3, stackOf) == 0, "full: no more wood")
check(Inventory.add(small, "Unknown", 1, 3, stackOf) == 0, "unknown item rejected")

-- Bad amounts
check(Inventory.add(items, "Wood", -5, 20, stackOf) == 0, "negative add rejected")
check(Inventory.add(items, "Wood", 0 / 0, 20, stackOf) == 0, "NaN add rejected")
check(Inventory.add(items, "Wood", 2.7, 20, stackOf) == 2, "fractional add floors")
check(not Inventory.remove(items, "Wood", -1), "negative remove rejected")

-- Remove
local r: { [string]: number } = { Wood = 5 }
check(not Inventory.remove(r, "Wood", 6), "can't remove more than owned")
check(Inventory.remove(r, "Wood", 5) and r.Wood == nil, "removing all clears the entry")

-- Consume is all-or-nothing
local c: { [string]: number } = { Wood = 10, Stone = 1 }
check(not Inventory.consume(c, { Wood = 3, Stone = 2 }), "can't afford")
check(c.Wood == 10 and c.Stone == 1, "failed consume changes nothing")
check(Inventory.consume(c, { Wood = 3, Stone = 1 }), "can afford")
check(c.Wood == 7 and c.Stone == nil, "consume removed the cost")

-- Describe is stable
check(Inventory.describe({ Wood = 3, Stone = 2 }) == "2 Stone, 3 Wood", "describe sorts")

if failures > 0 then
	error(failures .. " Inventory checks failed")
end
print("Inventory: ALL CHECKS PASSED")
