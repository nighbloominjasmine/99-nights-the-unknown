--!strict
-- Pure inventory maths shared by the server (authoritative) and the client
-- (for greying out unaffordable buttons). No Roblox APIs: tested under the
-- standalone Luau CLI in tests/Inventory.spec.luau.
--
-- An inventory is a map of item id -> count. Capacity is measured in slots:
-- each item uses ceil(count / stack) slots.

export type Items = { [string]: number }
export type StackLookup = (id: string) -> number?

local Inventory = {}

function Inventory.slotsUsed(items: Items, stackOf: StackLookup): number
	local used = 0
	for id, count in items do
		local stack = stackOf(id) or 1
		used += math.ceil(count / stack)
	end
	return used
end

-- How many of `id` fit before the inventory runs out of slots.
function Inventory.roomFor(items: Items, id: string, maxSlots: number, stackOf: StackLookup): number
	local stack = stackOf(id)
	if not stack then
		return 0
	end
	local current = items[id] or 0
	local usedByOthers = Inventory.slotsUsed(items, stackOf) - math.ceil(current / stack)
	local freeSlots = maxSlots - usedByOthers
	return math.max(0, freeSlots * stack - current)
end

-- Adds up to `amount`; returns how many were actually added.
function Inventory.add(items: Items, id: string, amount: number, maxSlots: number, stackOf: StackLookup): number
	if amount <= 0 or amount ~= amount then
		return 0
	end
	local added = math.min(math.floor(amount), Inventory.roomFor(items, id, maxSlots, stackOf))
	if added > 0 then
		items[id] = (items[id] or 0) + added
	end
	return added
end

function Inventory.remove(items: Items, id: string, amount: number): boolean
	local current = items[id] or 0
	if amount <= 0 or current < amount then
		return false
	end
	local left = current - amount
	items[id] = if left > 0 then left else nil
	return true
end

function Inventory.has(items: Items, cost: { [string]: number }): boolean
	for id, amount in cost do
		if (items[id] or 0) < amount then
			return false
		end
	end
	return true
end

-- Removes every cost or nothing.
function Inventory.consume(items: Items, cost: { [string]: number }): boolean
	if not Inventory.has(items, cost) then
		return false
	end
	for id, amount in cost do
		Inventory.remove(items, id, amount)
	end
	return true
end

-- "3 Wood, 2 Stone" in a stable order, for UI and prompts.
function Inventory.describe(cost: { [string]: number }, nameOf: ((string) -> string)?): string
	local ids = {}
	for id in cost do
		table.insert(ids, id)
	end
	table.sort(ids)
	local parts = {}
	for _, id in ids do
		table.insert(parts, string.format("%d %s", cost[id], if nameOf then nameOf(id) else id))
	end
	return table.concat(parts, ", ")
end

return Inventory
