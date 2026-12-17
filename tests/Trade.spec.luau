-- luau tests/Trade.spec.luau
local Inventory = require("../src/shared/Inventory")
local Trade = require("../src/shared/Trade")

local STACKS: { [string]: number } = { Wood = 50, Stone = 50, Spear = 1, Battery = 5, A = 1, B = 1, C = 1, D = 1, E = 1, F = 1, G = 1, H = 1, I = 1 }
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

local A, B = 101, 202
local invA: { [string]: number } = { Wood = 30, Spear = 1 }
local invB: { [string]: number } = { Stone = 20, Battery = 2 }

local s = Trade.new(A, B)
check(Trade.other(s, A) == B and Trade.other(s, B) == A, "other()")

-- Offers are validated against what you own
check(not (Trade.setOffer(s, A, invA, "Wood", 31)), "can't offer more than you have")
check(not (Trade.setOffer(s, A, invA, "Wood", -1)), "no negative amounts")
check(not (Trade.setOffer(s, A, invA, "Wood", 2.5)), "no fractions")
check(not (Trade.setOffer(s, A, invA, "Wood", 0 / 0)), "no NaN")
check(not (Trade.setOffer(s, 999, invA, "Wood", 1)), "outsiders can't offer")
check(s.version == 1, "refused offers don't change the version")

-- Ready on an empty trade is refused
check(not (Trade.setReady(s, A, true, s.version)), "can't ready an empty trade")

check((Trade.setOffer(s, A, invA, "Wood", 10)), "A offers 10 wood")
check((Trade.setOffer(s, B, invB, "Stone", 5)), "B offers 5 stone")
local v = s.version
check((Trade.setReady(s, A, true, v)), "A ready")
check(not Trade.bothReady(s), "only A ready")

-- Bait and switch: B changes the offer; A's ready is cleared
check((Trade.setOffer(s, B, invB, "Stone", 1)), "B lowers the offer")
check(not s.ready[A], "A's ready was cleared by the change")
check(not (Trade.setReady(s, A, true, v)), "A can't confirm the old version")
check((Trade.setReady(s, A, true, s.version)), "A re-confirms the new version")
check((Trade.setReady(s, B, true, s.version)), "B ready")
check(Trade.bothReady(s), "both ready")

-- Setting the same amount again changes nothing
local before = s.version
Trade.setOffer(s, A, invA, "Wood", 10)
check(s.version == before and Trade.bothReady(s), "no-op offer keeps ready")

-- Removing an item with 0
Trade.setOffer(s, B, invB, "Battery", 1)
Trade.setOffer(s, B, invB, "Battery", 0)
check(s.offers[B].Battery == nil, "0 removes the item")

-- Execute
check((Trade.execute(Inventory, invA, invB, s.offers[A], s.offers[B], 20, stackOf)), "trade executes")
check(invA.Wood == 20 and invA.Stone == 1 and invA.Spear == 1, "A: -10 wood, +1 stone")
check(invB.Wood == 10 and invB.Stone == 19 and invB.Battery == 2, "B: +10 wood, -1 stone")

-- All-or-nothing: an item spent since the offer
local x: { [string]: number } = { Wood = 5 }
local y: { [string]: number } = { Stone = 5 }
local ok = Trade.execute(Inventory, x, y, { Wood = 6 }, { Stone = 1 }, 20, stackOf)
check(not ok and x.Wood == 5 and y.Stone == 5 and x.Stone == nil, "missing items: nothing changes")

-- All-or-nothing: no room on one side
local full: { [string]: number } = { A = 1, B = 1 } -- 2 slots of 2
local other: { [string]: number } = { C = 1 }
ok = Trade.execute(Inventory, full, other, {}, { C = 1 }, 2, stackOf)
check(not ok and full.C == nil and other.C == 1, "full backpack: nothing changes")
-- ...but a swap that frees a slot first is fine
ok = Trade.execute(Inventory, full, other, { A = 1 }, { C = 1 }, 2, stackOf)
check(ok and full.C == 1 and full.A == nil and other.A == 1 and other.C == nil, "one-for-one swap in a full backpack")

-- Item-type limit
local many: { [string]: number } = { A = 1, B = 1, C = 1, D = 1, E = 1, F = 1, G = 1, H = 1, I = 1 }
local s2 = Trade.new(A, B)
for _, id in { "A", "B", "C", "D", "E", "F", "G", "H" } do
	Trade.setOffer(s2, A, many, id, 1)
end
check(not (Trade.setOffer(s2, A, many, "I", 1)), "9th item type refused")
check((Trade.setOffer(s2, A, many, "H", 0)), "can still remove")

-- Conservation: random trades never create or destroy items
local seed = 777
local function rand(n: number): number
	seed = (seed * 16807) % 2147483647
	return seed % n + 1
end
local ids = { "Wood", "Stone", "Battery", "Spear" }
local p: { [string]: number } = { Wood = 40, Stone = 40, Battery = 3, Spear = 1 }
local q: { [string]: number } = { Wood = 10, Stone = 60, Battery = 4 }
local function total(id: string): number
	return (p[id] or 0) + (q[id] or 0)
end
local start: { [string]: number } = {}
for _, id in ids do
	start[id] = total(id)
end
local conserved = true
for _ = 1, 3000 do
	local offerP: { [string]: number } = {}
	local offerQ: { [string]: number } = {}
	for _ = 1, rand(3) do
		local id = ids[rand(#ids)]
		offerP[id] = rand(30)
		local id2 = ids[rand(#ids)]
		offerQ[id2] = rand(30)
	end
	Trade.execute(Inventory, p, q, offerP, offerQ, 6, stackOf)
	for _, id in ids do
		if total(id) ~= start[id] then
			conserved = false
		end
	end
	if Inventory.slotsUsed(p, stackOf) > 6 or Inventory.slotsUsed(q, stackOf) > 6 then
		conserved = false
	end
end
check(conserved, "3,000 random trades: no items created or lost, no backpack over capacity")

if failures == 0 then
	print("Trade: ALL CHECKS PASSED")
else
	error(failures .. " check(s) failed")
end
