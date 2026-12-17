--!strict
-- MonetizationService: Robux purchases, handled entirely on the server.
--
--   * Developer products are granted ONLY in MarketplaceService.ProcessReceipt.
--     The client is never believed: a client saying "I bought it" changes
--     nothing.
--   * A receipt is granted once (Shared/Receipts records its PurchaseId in the
--     profile), then the profile is saved immediately. PurchaseGranted is
--     returned only after that save succeeded; otherwise NotProcessedYet, and
--     Roblox delivers the receipt again later (possibly to another server,
--     which then sees whether it was already saved).
--   * No profile, or a temporary unsaved one: NotProcessedYet, so nothing
--     bought can be lost.
--   * Game passes are checked with UserOwnsGamePassAsync when the profile
--     loads, and granted when a purchase finishes.
--   * Everything sold is cosmetic (Shared/Shop; enforced by tests).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Receipts = require(Shared.Receipts)
local Remotes = require(Shared.Remotes)
local SaveData = require(Shared.SaveData)
local Shop = require(Shared.Shop)

local Guard = require(script.Parent.Parent.Guard)
local DataService = require(script.Parent.DataService)
local ProgressionService = require(script.Parent.ProgressionService)

local MonetizationService = {}

local productItems = Shop.indexIds(Config.Monetization.Products, "product")
local passItems = Shop.indexIds(Config.Monetization.Passes, "pass")
local robloxIdOf: { [string]: number } = {}
for id, item in productItems do
	robloxIdOf[item.id] = id
end
for id, item in passItems do
	robloxIdOf[item.id] = id
end

local prices: { [string]: number } = {} -- shop item id -> current Robux price
local unsaved: { [string]: boolean } = {} -- receipts granted here but not yet saved
local notify: RemoteEvent
local shopSync: RemoteEvent

local function ledgerOf(profile: SaveData.Profile): Receipts.Ledger
	return { receipts = profile.receipts, owned = profile.cosmetics.owned, purchases = profile.purchases }
end

local function sendShop(player: Player)
	local profile = DataService.get(player)
	if not profile or not player.Parent then
		return
	end
	local items = {}
	for _, item in Shop.list do
		table.insert(items, {
			id = item.id,
			onSale = robloxIdOf[item.id] ~= nil,
			price = prices[item.id] or item.robux,
			priceKnown = prices[item.id] ~= nil,
			owned = Shop.ownedCount(item, profile.cosmetics.owned),
			total = #item.grants,
		})
	end
	shopSync:FireClient(player, { items = items, canBuy = DataService.isSaving(player) })
end

-- Wear something new straight away (one per slot).
local function equipNew(profile: SaveData.Profile, newIds: { string })
	local done: { [string]: boolean } = {}
	for _, id in newIds do
		local def = Cosmetics.byId[id]
		if def and not done[def.slot] then
			done[def.slot] = true
			profile.cosmetics.equipped[def.slot] = id
		end
	end
end

local function thank(player: Player, item: Shop.Item, newIds: { string })
	local text = if #newIds > 0
		then "Thank you! " .. item.name .. " is yours. Change looks in the Journal."
		else "Thank you for supporting the game!"
	notify:FireClient(player, { text = text, kind = "success" })
end

------------------------------------------------------------------------------
-- Developer products

local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local purchaseId = info.PurchaseId
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player or not Receipts.isValidId(purchaseId) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local item = productItems[info.ProductId]
	if not item then
		warn(string.format("[Monetization] Receipt for unknown product %s. Add it to Config.Monetization.Products.", tostring(info.ProductId)))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local profile = DataService.waitFor(player, 20)
	if not profile or not DataService.isSaving(player) then
		notify:FireClient(player, {
			text = "Your purchase is safe and will be delivered once your save loads. Try rejoining.",
			kind = "warning",
		})
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local ledger = ledgerOf(profile)
	if Receipts.seen(ledger, purchaseId) then
		-- Already granted. Confirm only once it is actually saved.
		if unsaved[purchaseId] then
			if not DataService.saveNow(player) then
				return Enum.ProductPurchaseDecision.NotProcessedYet
			end
			unsaved[purchaseId] = nil
		end
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local result, newIds = Receipts.apply(ledger, purchaseId, item, os.time())
	if result ~= "granted" then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	unsaved[purchaseId] = true
	equipNew(profile, newIds)
	ProgressionService.refresh(player)
	sendShop(player)
	thank(player, item, newIds)

	if DataService.saveNow(player) then
		unsaved[purchaseId] = nil
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	-- Granted in this session; Roblox will ask again and we confirm once saved.
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

------------------------------------------------------------------------------
-- Game passes

local function ownsPass(player: Player, passId: number): boolean
	for attempt = 1, 3 do
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
		end)
		if ok then
			return owns == true
		end
		task.wait(attempt * 2)
	end
	return false
end

local function grantPass(player: Player, item: Shop.Item, announce: boolean)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local newIds = {}
	for _, id in item.grants do
		if profile.cosmetics.owned[id] == nil then
			profile.cosmetics.owned[id] = os.time()
			table.insert(newIds, id)
		end
	end
	if #newIds > 0 then
		if announce then
			equipNew(profile, newIds)
			thank(player, item, newIds)
		end
		ProgressionService.refresh(player)
		sendShop(player)
	end
end

------------------------------------------------------------------------------
-- Requests

local function onShop(player: Player, action: unknown, itemId: unknown)
	if action ~= "buy" or typeof(itemId) ~= "string" then
		return
	end
	local item = Shop.byId[itemId]
	local robloxId = robloxIdOf[itemId]
	local profile = DataService.get(player)
	if not item or not robloxId or not profile then
		return
	end
	if not DataService.isSaving(player) then
		notify:FireClient(player, { text = "The shop is paused: your save didn't load this session. Rejoin to buy.", kind = "warning" })
		return
	end
	if Shop.fullyOwned(item, profile.cosmetics.owned) then
		notify:FireClient(player, { text = "You already own everything in " .. item.name .. ".", kind = "info" })
		return
	end
	if item.kind == "pass" then
		MarketplaceService:PromptGamePassPurchase(player, robloxId)
	else
		MarketplaceService:PromptProductPurchase(player, robloxId)
	end
end

local function loadPrices()
	for itemId, robloxId in robloxIdOf do
		local item = Shop.byId[itemId]
		local infoType = if item.kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(robloxId, infoType)
		end)
		if ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" then
			prices[itemId] = info.PriceInRobux
		elseif not ok then
			warn(string.format("[Monetization] Couldn't read %s (%d): %s", itemId, robloxId, tostring(info)))
		end
	end
	for _, player in Players:GetPlayers() do
		sendShop(player)
	end
end

function MonetizationService.init()
	notify = Remotes.get("Notify")
	shopSync = Remotes.get("ShopSync")
	Guard.connect("ShopAction", 3, onShop)
end

function MonetizationService.start()
	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, purchased: boolean)
		local item = passItems[passId]
		if purchased and item then
			grantPass(player, item, true)
		end
	end)

	DataService.Loaded:Connect(function(player: Player, _profile: SaveData.Profile)
		for passId, item in passItems do
			task.spawn(function()
				if ownsPass(player, passId) then
					grantPass(player, item, false)
				end
			end)
		end
		sendShop(player)
	end)

	task.spawn(loadPrices)

	local configured = 0
	for _ in robloxIdOf do
		configured += 1
	end
	if configured == 0 then
		print("[Monetization] No product or pass ids in Config.Monetization yet: the shop shows everything as not on sale.")
	end
end

return MonetizationService
