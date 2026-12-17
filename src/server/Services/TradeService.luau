--!strict
-- TradeService: face-to-face trading between two players.
--
-- Flow: request (within 25 studs) -> the other player accepts -> both build
-- offers from their backpacks -> both press Ready on the same version of the
-- deal -> the server swaps everything at once, or nothing.
--
-- The rules (versioning, all-or-nothing swap) live in Shared/Trade and are
-- tested. A trade closes if either player walks away, is downed, dies or
-- leaves.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Remotes = require(Shared.Remotes)
local Trade = require(Shared.Trade)
local Damage = require(script.Parent.Parent.Damage)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local Stats = require(script.Parent.Parent.Stats)

local InventoryService = require(script.Parent.InventoryService)
local Guard = require(script.Parent.Parent.Guard)

local MP = Config.Multiplayer
local REQUEST_SECONDS = 30

local TradeService = {}

type Open = { session: Trade.Session, a: Player, b: Player }

local open: { [Player]: Open } = {}
local requests: { [Player]: { [Player]: number } } = {} -- requests[to][from] = expiry
local notify: RemoteEvent
local tradeSync: RemoteEvent
local limiter = RateLimiter.new(10)

local function tell(player: Player, text: string, kind: string?)
	notify:FireClient(player, { text = text, kind = kind or "info" })
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function able(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and not Damage.isDown(player) and rootOf(player) ~= nil
end

local function distance(a: Player, b: Player): number
	local ra, rb = rootOf(a), rootOf(b)
	if not ra or not rb then
		return math.huge
	end
	return (ra.Position - rb.Position).Magnitude
end

local function sync(player: Player)
	local now = os.clock()
	local pending = {}
	for from, expiry in requests[player] or {} do
		if expiry > now and from.Parent then
			table.insert(pending, from.UserId)
		end
	end
	local o = open[player]
	local session = nil
	if o then
		local s = o.session
		local me = player.UserId
		local other = Trade.other(s, me)
		session = {
			with = other,
			mine = table.clone(s.offers[me]),
			theirs = table.clone(s.offers[other]),
			myReady = s.ready[me],
			theirReady = s.ready[other],
			version = s.version,
		}
	end
	tradeSync:FireClient(player, { requests = pending, session = session })
end

local function close(o: Open, reason: string?)
	if open[o.a] == o then
		open[o.a] = nil
	end
	if open[o.b] == o then
		open[o.b] = nil
	end
	for _, p in { o.a, o.b } do
		if p.Parent then
			if reason then
				tell(p, reason, "warning")
			end
			sync(p)
		end
	end
end

local function onAction(player: Player, action: unknown, arg1: unknown, arg2: unknown)
	if not limiter:allow(player) or typeof(action) ~= "string" then
		return
	end
	local o = open[player]

	if action == "request" or action == "accept" or action == "decline" then
		if typeof(arg1) ~= "number" then
			return
		end
		local other = Players:GetPlayerByUserId(arg1)
		if not other or other == player then
			return
		end
		if action == "decline" then
			local mine = requests[player]
			if mine then
				mine[other] = nil
			end
			sync(player)
			return
		end
		if o or open[other] then
			tell(player, "One of you is already trading.", "warning")
			return
		end
		if not able(player) or not able(other) then
			return
		end
		if distance(player, other) > MP.TradeRequestDistance then
			tell(player, "Get closer to " .. other.DisplayName .. " to trade.", "warning")
			return
		end
		if action == "request" then
			requests[other] = requests[other] or {}
			requests[other][player] = os.clock() + REQUEST_SECONDS
			tell(player, "Trade request sent to " .. other.DisplayName .. ".")
			tell(other, player.DisplayName .. " wants to trade. Open TEAM [P] to answer.")
			sync(other)
		else
			local mine = requests[player]
			local expiry = mine and mine[other]
			if not expiry or expiry <= os.clock() then
				tell(player, "That request has expired.", "warning")
				sync(player)
				return
			end
			requests[player] = nil
			requests[other] = nil
			local newOpen: Open = { session = Trade.new(other.UserId, player.UserId), a = other, b = player }
			open[player] = newOpen
			open[other] = newOpen
			sync(player)
			sync(other)
		end
		return
	end

	if not o then
		return
	end
	local s = o.session
	local other = if o.a == player then o.b else o.a

	if action == "cancel" then
		close(o, nil)
		tell(other, player.DisplayName .. " cancelled the trade.", "warning")
		return
	elseif action == "offer" then
		if typeof(arg1) ~= "string" or typeof(arg2) ~= "number" or not Items.byId[arg1] then
			return
		end
		local owned = InventoryService.get(player)
		if not owned then
			return
		end
		local ok, err = Trade.setOffer(s, player.UserId, owned, arg1, arg2)
		if not ok then
			tell(player, err or "Can't offer that.", "warning")
		end
	elseif action == "ready" then
		if typeof(arg1) ~= "boolean" or typeof(arg2) ~= "number" then
			return
		end
		local ok, err = Trade.setReady(s, player.UserId, arg1, arg2)
		if not ok then
			tell(player, err or "Can't do that.", "warning")
		elseif Trade.bothReady(s) then
			local offerA, offerB = s.offers[o.a.UserId], s.offers[o.b.UserId]
			local swapped, why = InventoryService.swap(o.a, o.b, offerA, offerB)
			if swapped then
				close(o, nil)
				tell(o.a, "Trade complete with " .. o.b.DisplayName .. ".", "success")
				tell(o.b, "Trade complete with " .. o.a.DisplayName .. ".", "success")
				Stats.add(o.a, "Trades")
				Stats.add(o.b, "Trades")
				return
			end
			-- Something changed (items used, backpack filled): both re-check.
			s.ready[o.a.UserId] = false
			s.ready[o.b.UserId] = false
			s.version += 1
			tell(o.a, why or "Trade failed.", "warning")
			tell(o.b, why or "Trade failed.", "warning")
		end
	end
	sync(o.a)
	sync(o.b)
end

function TradeService.init()
	notify = Remotes.get("Notify")
	tradeSync = Remotes.get("TradeSync")
	Guard.connect("TradeAction", 20, onAction)
end

function TradeService.start()
	Players.PlayerRemoving:Connect(function(player)
		local o = open[player]
		if o then
			close(o, player.DisplayName .. " left the game. Trade cancelled.")
		end
		requests[player] = nil
		for _, pending in requests do
			pending[player] = nil
		end
		limiter:forget(player)
	end)
	-- Walk away, fall, or die and the trade closes.
	task.spawn(function()
		while true do
			task.wait(0.5)
			local seen: { [Open]: boolean } = {}
			for _, o in open do
				if not seen[o] then
					seen[o] = true
					if not able(o.a) or not able(o.b) then
						close(o, "Trade cancelled.")
					elseif distance(o.a, o.b) > MP.TradeBreakDistance then
						close(o, "Trade cancelled: you moved too far apart.")
					end
				end
			end
		end
	end)
end

return TradeService
