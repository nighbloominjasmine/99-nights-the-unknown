--!strict
-- Player-to-player trade rules, with no Roblox calls so they can be tested.
-- TradeService (server) owns the sessions and the real backpacks.
--
-- Anti-scam rules:
--   * Any change to either offer bumps the version and clears both "ready"s.
--   * "Ready" names the version the player saw; a stale version is refused,
--     so nobody can swap their offer just before the other side confirms.
--   * The swap is all-or-nothing: both backpacks are checked (still own the
--     items, room for what's coming) on copies before either is touched.

local Trade = {}

export type Items = { [string]: number }
export type StackLookup = (id: string) -> number?

-- The Inventory module (passed in, so this file has no dependencies).
export type InventoryOps = {
	consume: (items: Items, cost: { [string]: number }) -> boolean,
	add: (items: Items, id: string, amount: number, maxSlots: number, stackOf: StackLookup) -> number,
}

export type Session = {
	a: number,
	b: number,
	offers: { [number]: Items },
	ready: { [number]: boolean },
	version: number,
}

Trade.MaxItemTypes = 8

function Trade.new(a: number, b: number): Session
	return {
		a = a,
		b = b,
		offers = { [a] = {}, [b] = {} },
		ready = { [a] = false, [b] = false },
		version = 1,
	}
end

function Trade.other(s: Session, user: number): number
	return if user == s.a then s.b else s.a
end

local function isMember(s: Session, user: number): boolean
	return user == s.a or user == s.b
end

local function changed(s: Session)
	s.version += 1
	s.ready[s.a] = false
	s.ready[s.b] = false
end

-- Sets how many of itemId `user` offers (0 removes it). `owned` is the
-- player's current backpack.
function Trade.setOffer(s: Session, user: number, owned: Items, itemId: string, amount: number): (boolean, string?)
	if not isMember(s, user) then
		return false, "Not your trade."
	end
	if amount ~= amount or amount < 0 or amount ~= math.floor(amount) then
		return false, "Bad amount."
	end
	local offer = s.offers[user]
	if amount > (owned[itemId] or 0) then
		return false, "You don't have that many."
	end
	if amount > 0 and offer[itemId] == nil then
		local types = 0
		for _ in offer do
			types += 1
		end
		if types >= Trade.MaxItemTypes then
			return false, "You can offer up to " .. Trade.MaxItemTypes .. " kinds of item."
		end
	end
	local before = offer[itemId] or 0
	if before == amount then
		return true, nil
	end
	offer[itemId] = if amount > 0 then amount else nil
	changed(s)
	return true, nil
end

function Trade.isEmpty(s: Session): boolean
	return next(s.offers[s.a]) == nil and next(s.offers[s.b]) == nil
end

function Trade.setReady(s: Session, user: number, ready: boolean, seenVersion: number): (boolean, string?)
	if not isMember(s, user) then
		return false, "Not your trade."
	end
	if ready and seenVersion ~= s.version then
		return false, "The offer changed. Check it again."
	end
	if ready and Trade.isEmpty(s) then
		return false, "Nothing to trade yet."
	end
	s.ready[user] = ready
	return true, nil
end

function Trade.bothReady(s: Session): boolean
	return s.ready[s.a] and s.ready[s.b]
end

local function copy(items: Items): Items
	local c = {}
	for k, v in items do
		c[k] = v
	end
	return c
end

-- Swaps the offers between two backpacks, all or nothing. On success the
-- passed tables are updated in place.
function Trade.execute(Inventory: InventoryOps, invA: Items, invB: Items, offerA: Items, offerB: Items, maxSlots: number, stackOf: StackLookup): (boolean, string?)
	local newA, newB = copy(invA), copy(invB)
	if not Inventory.consume(newA, offerA) then
		return false, "The first player no longer has what they offered."
	end
	if not Inventory.consume(newB, offerB) then
		return false, "The second player no longer has what they offered."
	end
	for id, n in offerB do
		if Inventory.add(newA, id, n, maxSlots, stackOf) < n then
			return false, "The first player's backpack is too full."
		end
	end
	for id, n in offerA do
		if Inventory.add(newB, id, n, maxSlots, stackOf) < n then
			return false, "The second player's backpack is too full."
		end
	end
	table.clear(invA)
	for k, v in newA do
		invA[k] = v
	end
	table.clear(invB)
	for k, v in newB do
		invB[k] = v
	end
	return true, nil
end

return Trade
