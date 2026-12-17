-- luau tests/Shop.spec.luau
-- The shop's fairness rules, receipt handling and purchase saving.
local Shop = require("../src/shared/Shop")
local Receipts = require("../src/shared/Receipts")
local Cosmetics = require("../src/shared/Cosmetics")
local Achievements = require("../src/shared/Achievements")
local Missions = require("../src/shared/Missions")
local SaveData = require("../src/shared/SaveData")
local Config = require("../src/shared/Config")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local KNOWN = {
	achievements = Achievements.byId,
	missions = Missions.byId,
	cosmetics = Cosmetics.byId,
	cosmeticDefaults = Cosmetics.Defaults,
}

-- 1. Fairness: everything sold is cosmetic, nothing earnable is sold.
local ALLOWED_FIELDS = { id = true, kind = true, name = true, description = true, grants = true, robux = true, repeatable = true }
local sold: { [string]: boolean } = {}
local ids: { [string]: boolean } = {}
for _, item in Shop.list do
	check(not ids[item.id], "duplicate shop id " .. item.id)
	ids[item.id] = true
	check(item.kind == "product" or item.kind == "pass", item.id .. ": kind")
	check(item.robux > 0 and item.robux == math.floor(item.robux), item.id .. ": suggested price")
	check(#item.grants >= 1, item.id .. ": grants something")
	for key in item :: any do
		check(ALLOWED_FIELDS[key] == true, item.id .. ": unexpected field '" .. tostring(key) .. "' (shop items may only grant cosmetics)")
	end
	for _, cid in item.grants do
		local def = Cosmetics.byId[cid]
		check(def ~= nil, item.id .. " grants unknown cosmetic " .. cid)
		if def then
			check(def.purchase == true, item.id .. " sells " .. cid .. ", which is earnable in play")
		end
		sold[cid] = true
	end
	check(item.repeatable ~= true or item.kind == "product", item.id .. ": only products can repeat")
	check(string.find(string.lower(item.name .. item.description), "random") == nil, item.id .. ": no random rewards")
end
for _, def in Cosmetics.list do
	if def.purchase then
		check(def.level == nil and def.achievement == nil, def.id .. ": a purchase cosmetic can't also be earned")
		check(sold[def.id] == true, def.id .. ": marked purchase but nothing sells it")
		-- Locked for even the most advanced player who hasn't bought it.
		local allAch = {}
		for id in Achievements.byId do
			allAch[id] = 1
		end
		check(not Cosmetics.isUnlocked(def, 1000, allAch, {}), def.id .. ": must not unlock without buying")
		check(Cosmetics.isUnlocked(def, 1, {}, { [def.id] = 1 }), def.id .. ": unlocks once owned")
	end
end

-- 2. Config.Monetization has exactly one slot per item, by kind.
local M = Config.Monetization
for _, item in Shop.list do
	local tbl = if item.kind == "pass" then M.Passes else M.Products
	check(typeof(tbl[item.id]) == "number", "Config.Monetization is missing " .. item.id)
end
for id in M.Products do
	check(Shop.byId[id] ~= nil and Shop.byId[id].kind == "product", "Config product slot " .. id .. " isn't a shop product")
end
for id in M.Passes do
	check(Shop.byId[id] ~= nil and Shop.byId[id].kind == "pass", "Config pass slot " .. id .. " isn't a shop pass")
end

-- 3. Id indexing: 0 = off, wrong kind ignored, duplicates refused.
local idx = Shop.indexIds({ BeamEmber = 111, BeamMoon = 0, Supporter = 222 }, "product")
check(idx[111] == Shop.byId.BeamEmber, "maps a product id")
check(idx[0] == nil, "0 means not on sale")
check(idx[222] == nil, "a pass isn't indexed as a product")
local dup = Shop.indexIds({ BeamEmber = 5, BeamMoon = 5, BeamRose = 6 }, "product")
check(dup[5] == nil and dup[6] == Shop.byId.BeamRose, "an id used twice is refused")

-- 4. Ownership helpers.
local bundle = Shop.byId.BeamBundle
check(Shop.ownedCount(bundle, { BeamEmber = 1, BeamRose = 1 }) == 2, "ownedCount")
check(not Shop.fullyOwned(bundle, { BeamEmber = 1 }), "partly owned bundle can be bought")
check(Shop.fullyOwned(Shop.byId.BeamMoon, { BeamMoon = 1 }), "fully owned")
check(not Shop.fullyOwned(Shop.byId.Tip, { TitlePatron = 1 }), "a tip can always be given")

-- 5. Receipts: granted exactly once.
local profile = SaveData.default(1000, KNOWN)
local function ledger()
	return { receipts = profile.receipts, owned = profile.cosmetics.owned, purchases = profile.purchases }
end
local r, new = Receipts.apply(ledger(), "P-1", Shop.byId.BeamBundle, 1000)
check(r == "granted" and #new == 4, "bundle grants four beams")
check(profile.purchases.BeamBundle == 1, "purchase counted")
r, new = Receipts.apply(ledger(), "P-1", Shop.byId.BeamBundle, 1001)
check(r == "duplicate" and #new == 0 and profile.purchases.BeamBundle == 1, "same receipt again grants nothing")
r, new = Receipts.apply(ledger(), "P-2", Shop.byId.BeamEmber, 1002)
check(r == "granted" and #new == 0, "a new receipt for something owned is accepted (Roblox already charged) but adds nothing new")
check(Receipts.apply(ledger(), "", Shop.byId.Tip, 1) == "invalid", "empty purchase id")
check(Receipts.apply(ledger(), string.rep("x", 65), Shop.byId.Tip, 1) == "invalid", "oversized purchase id")
check(Receipts.apply(ledger(), 12345, Shop.byId.Tip, 1) == "invalid", "non-string purchase id")
check(Receipts.apply(ledger(), "P-3", nil, 1) == "invalid", "unknown item")
r, new = Receipts.apply(ledger(), "T-1", Shop.byId.Tip, 1003)
check(r == "granted" and #new == 1 and new[1] == "TitlePatron", "first tip grants the title")
r, new = Receipts.apply(ledger(), "T-2", Shop.byId.Tip, 1004)
check(r == "granted" and #new == 0 and profile.purchases.Tip == 2, "second tip: thanks, nothing new")

-- 6. A receipt survives a save/load round trip, so another server sees it.
local reloaded = SaveData.sanitize(profile, 2000, KNOWN)
check(reloaded.receipts["P-1"] == 1000, "receipt saved")
check(reloaded.cosmetics.owned.BeamSpectral ~= nil, "bought cosmetic saved")
local l2 = { receipts = reloaded.receipts, owned = reloaded.cosmetics.owned, purchases = reloaded.purchases }
check(Receipts.apply(l2, "P-1", Shop.byId.BeamBundle, 2001) == "duplicate", "re-delivered receipt on another server is recognised")
check(reloaded.purchases.Tip == 2, "purchase counts saved")

-- 7. Sanitizing receipts and purchases.
local raw = {
	receipts = { good = 50, [""] = 3, [string.rep("y", 70)] = 4, nan = 0 / 0, str = "x", future = 1e12 },
	purchases = { Tip = 3.7, bad = -1, nope = "x" },
}
local clean = SaveData.sanitize(raw, 5000, KNOWN)
check(clean.receipts.good == 50, "keeps a valid receipt")
check(clean.receipts[""] == nil and clean.receipts.nan == nil and clean.receipts.str == nil, "drops garbage receipts")
check(clean.receipts.future == 5000, "clamps a future timestamp")
check(clean.purchases.Tip == 3 and clean.purchases.bad == nil and clean.purchases.nope == nil, "purchases sanitized")
local many = { receipts = {} }
for i = 1, SaveData.MaxReceipts + 50 do
	many.receipts["R" .. i] = i
end
local capped = SaveData.sanitize(many, 1e6, KNOWN)
local n = 0
for _ in capped.receipts do
	n += 1
end
check(n == SaveData.MaxReceipts, "receipts capped")
check(capped.receipts["R" .. (SaveData.MaxReceipts + 50)] ~= nil and capped.receipts.R1 == nil, "the newest receipts are kept")

-- Pruning inside a session keeps the newest too.
local big = { receipts = {}, owned = {}, purchases = {} }
for i = 1, Receipts.MaxKept do
	big.receipts["Q" .. i] = i
end
Receipts.apply(big, "NEW", Shop.byId.Tip, 1e9)
check(big.receipts.NEW ~= nil and big.receipts.Q1 == nil and big.receipts.Q2 ~= nil, "in-session prune drops only the oldest")

if failures == 0 then
	print(string.format("  %d shop items, %d purchase-only cosmetics", #Shop.list, (function()
		local c = 0
		for _, d in Cosmetics.list do
			if d.purchase then
				c += 1
			end
		end
		return c
	end)()))
	print("Shop: ALL CHECKS PASSED")
else
	print(string.format("Shop: %d FAILURES", failures))
	error("Shop.spec failed")
end
