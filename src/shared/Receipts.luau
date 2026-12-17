--!strict
-- Receipts: grants a Robux purchase into a profile exactly once.
-- Pure Luau (tested in tests/Shop.spec.luau).
--
-- Roblox can deliver the same receipt more than once (a retry after a
-- timeout, a different server after a crash). The receipt's PurchaseId is
-- stored in the profile together with what it granted, in the same save, so a
-- repeat is recognised and granted nothing.

local Receipts = {}

Receipts.MaxKept = 500 -- newest receipts kept; older ones only matter for tips

export type Ledger = {
	receipts: { [string]: number }, -- PurchaseId -> unix time granted
	owned: { [string]: number }, -- cosmetic id -> unix time
	purchases: { [string]: number }, -- shop item id -> times bought
}

export type Item = { id: string, grants: { string } }

export type Result = "granted" | "duplicate" | "invalid"

local function prune(receipts: { [string]: number }, max: number)
	local count = 0
	for _ in receipts do
		count += 1
	end
	if count <= max then
		return
	end
	local list: { { id: string, t: number } } = {}
	for id, t in receipts do
		table.insert(list, { id = id, t = t })
	end
	table.sort(list, function(a: { id: string, t: number }, b: { id: string, t: number }): boolean
		if a.t ~= b.t then
			return a.t < b.t
		end
		return a.id < b.id
	end)
	for i = 1, count - max do
		receipts[list[i].id] = nil
	end
end

function Receipts.isValidId(purchaseId: any): boolean
	return typeof(purchaseId) == "string" and #purchaseId > 0 and #purchaseId <= 64
end

function Receipts.seen(ledger: Ledger, purchaseId: string): boolean
	return ledger.receipts[purchaseId] ~= nil
end

-- Applies the purchase to the ledger unless this receipt was already applied.
-- Returns the result and the cosmetic ids newly owned.
function Receipts.apply(ledger: Ledger, purchaseId: any, item: Item?, now: number): (Result, { string })
	if not Receipts.isValidId(purchaseId) or not item then
		return "invalid", {}
	end
	if ledger.receipts[purchaseId] ~= nil then
		return "duplicate", {}
	end
	local new = {}
	for _, id in item.grants do
		if ledger.owned[id] == nil then
			ledger.owned[id] = now
			table.insert(new, id)
		end
	end
	ledger.purchases[item.id] = (ledger.purchases[item.id] or 0) + 1
	ledger.receipts[purchaseId] = now
	prune(ledger.receipts, Receipts.MaxKept)
	return "granted", new
end

Receipts.prune = prune

return Receipts
