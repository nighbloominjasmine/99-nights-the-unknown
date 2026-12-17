--!strict
-- SocialController: the TEAM window (parties and trade requests) and the
-- trade window. Pure display: every button sends a request and the server's
-- next snapshot (PartySync / TradeSync) redraws the window.
--
--   Open: P key, gamepad D-pad left, or the TEAM button on screen.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Remotes = require(Shared.Remotes)

local UI = require(script.Parent.Parent.UI)
local InventoryClient = require(script.Parent.InventoryClient)

local MP = Config.Multiplayer
local C = UI.Colors
local SocialController = {}

local player = Players.LocalPlayer

type PartyState = { partyId: string?, leader: number?, members: { number }, invites: { number } }
type TradeSession = {
	with: number,
	mine: { [string]: number },
	theirs: { [string]: number },
	myReady: boolean,
	theirReady: boolean,
	version: number,
}
type TradeState = { requests: { number }, session: TradeSession? }

local party: PartyState = { members = {}, invites = {} }
local trade: TradeState = { requests = {} }

local partyRemote: RemoteEvent
local tradeRemote: RemoteEvent

local gui: ScreenGui
local window: Frame
local list: ScrollingFrame
local tradeWindow: Frame
local mineList: ScrollingFrame
local theirsList: ScrollingFrame
local bagList: ScrollingFrame
local tradeTitle: TextLabel
local tradeStatus: TextLabel
local readyButton: TextButton
local teamButton: TextButton

local function nameOf(userId: number): string
	local p = Players:GetPlayerByUserId(userId)
	return if p then p.DisplayName else "Someone"
end

local function itemName(id: string): string
	local def = Items.byId[id]
	return if def then def.name else id
end

local function distanceTo(other: Player): number
	local a = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local b = other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not a or not b then
		return math.huge
	end
	return (a.Position - b.Position).Magnitude
end

------------------------------------------------------------------------------
-- TEAM window
------------------------------------------------------------------------------

local order = 0
local function header(text: string)
	order += 1
	UI.label({
		Size = UDim2.new(1, 0, 0, 22),
		Text = text,
		FontFace = UI.Fonts.bold,
		TextSize = 13,
		TextColor3 = C.accent,
		LayoutOrder = order,
		Parent = list,
	})
end

local function row(text: string, buttons: { { label: string, color: Color3?, enabled: boolean?, onClick: () -> () } })
	order += 1
	local r = UI.make("Frame", {
		Size = UDim2.new(1, -8, 0, 40),
		BackgroundColor3 = C.panelLight,
		BackgroundTransparency = 0.3,
		LayoutOrder = order,
		Parent = list,
	}, { UI.corner(6) })
	UI.label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -12 - #buttons * 96, 1, 0),
		Text = text,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = r,
	})
	for i, b in buttons do
		local enabled = b.enabled ~= false
		local button = UI.button({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8 - (#buttons - i) * 96, 0.5, 0),
			Size = UDim2.fromOffset(88, 30),
			Text = b.label,
			TextSize = 13,
			BackgroundColor3 = b.color or C.panel,
			TextTransparency = if enabled then 0 else 0.55,
			AutoButtonColor = enabled,
			Parent = r,
		})
		if enabled then
			local onClick = b.onClick
			button.Activated:Connect(function()
				onClick()
			end)
		end
	end
end

local function redrawTeam()
	if not window.Visible then
		return
	end
	UI.clear(list)
	UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6), Parent = list })
	order = 0
	local me = player.UserId

	-- Invitations and trade requests
	if #party.invites > 0 or #trade.requests > 0 then
		header("WAITING FOR YOU")
		for _, from in party.invites do
			row(nameOf(from) .. " invited you to their party", {
				{ label = "Join", color = Color3.fromRGB(40, 90, 50), onClick = function()
					partyRemote:FireServer("accept", from)
				end },
				{ label = "No", onClick = function()
					partyRemote:FireServer("decline", from)
				end },
			})
		end
		for _, from in trade.requests do
			row(nameOf(from) .. " wants to trade", {
				{ label = "Trade", color = Color3.fromRGB(40, 90, 50), onClick = function()
					tradeRemote:FireServer("accept", from)
				end },
				{ label = "No", onClick = function()
					tradeRemote:FireServer("decline", from)
				end },
			})
		end
	end

	-- Your party
	if party.partyId then
		header(string.format("YOUR PARTY (%d/%d)", #party.members, MP.MaxPartySize))
		local lead = party.leader == me
		for _, id in party.members do
			local label = nameOf(id) .. (if id == party.leader then "  ★ leader" else "") .. (if id == me then "  (you)" else "")
			local buttons = {}
			if lead and id ~= me then
				table.insert(buttons, { label = "Remove", onClick = function()
					partyRemote:FireServer("kick", id)
				end })
			elseif id == me then
				table.insert(buttons, { label = "Leave", color = Color3.fromRGB(80, 35, 35), onClick = function()
					partyRemote:FireServer("leave")
				end })
			end
			row(label, buttons)
		end
	end

	-- Everyone else
	local others = {}
	for _, p in Players:GetPlayers() do
		if p ~= player then
			table.insert(others, p)
		end
	end
	header(string.format("SURVIVORS IN THIS FOREST (%d/%d)", #others + 1, MP.MaxPlayers))
	if #others == 0 then
		order += 1
		UI.label({
			Size = UDim2.new(1, 0, 0, 40),
			Text = "Nobody else is here yet. Invite friends from the Roblox menu.",
			TextColor3 = C.dim,
			TextWrapped = true,
			LayoutOrder = order,
			Parent = list,
		})
	end
	local canInvite = not party.partyId or party.leader == me
	for _, p in others do
		local d = distanceTo(p)
		local inParty = table.find(party.members, p.UserId) ~= nil
		local near = d <= MP.TradeRequestDistance
		local where = if d == math.huge then "" else string.format("  ·  %dm", math.floor(d))
		local downed = if p:GetAttribute("Downed") == true then "  ·  DOWNED" else ""
		local lv = p:GetAttribute("Level")
		local levelText = if typeof(lv) == "number" then "Lv " .. lv .. "  " else ""
		row(levelText .. p.DisplayName .. where .. downed, {
			{ label = if inParty then "In party" else "Invite", enabled = canInvite and not inParty, onClick = function()
				partyRemote:FireServer("invite", p.UserId)
			end },
			{ label = if near then "Trade" else "Too far", enabled = near and trade.session == nil, onClick = function()
				tradeRemote:FireServer("request", p.UserId)
			end },
		})
	end
end

local function updateBadge()
	local waiting = #party.invites + #trade.requests
	teamButton.Text = if waiting > 0 then string.format("TEAM\n(%d)", waiting) else "TEAM"
	teamButton.BackgroundColor3 = if waiting > 0 then Color3.fromRGB(90, 70, 30) else C.panel
end

------------------------------------------------------------------------------
-- Trade window
------------------------------------------------------------------------------

local function itemRow(parent: ScrollingFrame, layoutOrder: number, text: string, buttons: { { label: string, onClick: () -> () } }?)
	local r = UI.make("Frame", {
		Size = UDim2.new(1, -8, 0, 30),
		BackgroundColor3 = C.panelLight,
		BackgroundTransparency = 0.4,
		LayoutOrder = layoutOrder,
		Parent = parent,
	}, { UI.corner(5) })
	local n = if buttons then #buttons else 0
	UI.label({
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -8 - n * 44, 1, 0),
		Text = text,
		TextSize = 13,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = r,
	})
	for i, b in buttons or {} do
		local button = UI.button({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -4 - (n - i) * 44, 0.5, 0),
			Size = UDim2.fromOffset(40, 24),
			Text = b.label,
			TextSize = 12,
			BackgroundColor3 = C.panel,
			Parent = r,
		})
		local onClick = b.onClick
		button.Activated:Connect(function()
			onClick()
		end)
	end
end

local function resetList(frame: ScrollingFrame)
	UI.clear(frame)
	UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4), Parent = frame })
end

local function sortedIds(items: { [string]: number }): { string }
	local ids = {}
	for id in items do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return itemName(a) < itemName(b)
	end)
	return ids
end

local function redrawTrade()
	local s = trade.session
	tradeWindow.Visible = s ~= nil
	if not s then
		return
	end
	local session = s :: TradeSession
	local function offer(id: string, amount: number)
		tradeRemote:FireServer("offer", id, amount)
	end

	tradeTitle.Text = "Trading with " .. nameOf(session.with)

	resetList(mineList)
	for i, id in sortedIds(session.mine) do
		local n = session.mine[id]
		itemRow(mineList, i, string.format("%d× %s", n, itemName(id)), {
			{ label = "−1", onClick = function()
				offer(id, n - 1)
			end },
			{ label = "✕", onClick = function()
				offer(id, 0)
			end },
		})
	end

	resetList(theirsList)
	for i, id in sortedIds(session.theirs) do
		itemRow(theirsList, i, string.format("%d× %s", session.theirs[id], itemName(id)), nil)
	end

	resetList(bagList)
	local items = InventoryClient.backpack.items
	for i, id in sortedIds(items) do
		local owned = items[id]
		local offered = session.mine[id] or 0
		local left = owned - offered
		if left > 0 then
			itemRow(bagList, i, string.format("%s  (%d)", itemName(id), left), {
				{ label = "+1", onClick = function()
					offer(id, offered + 1)
				end },
				{ label = "All", onClick = function()
					offer(id, owned)
				end },
			})
		end
	end

	if session.myReady and session.theirReady then
		tradeStatus.Text = "Swapping…"
	elseif session.myReady then
		tradeStatus.Text = "You're ready. Waiting for " .. nameOf(session.with) .. "."
	elseif session.theirReady then
		tradeStatus.Text = nameOf(session.with) .. " is ready. Check their offer, then press Ready."
	else
		tradeStatus.Text = "Any change to either offer clears both Ready buttons."
	end
	readyButton.Text = if session.myReady then "Not ready" else "Ready"
	readyButton.BackgroundColor3 = if session.myReady then Color3.fromRGB(80, 70, 30) else Color3.fromRGB(40, 90, 50)
end

------------------------------------------------------------------------------

local function scroller(parent: Instance, position: UDim2, size: UDim2): ScrollingFrame
	return UI.make("ScrollingFrame", {
		Position = position,
		Size = size,
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Parent = parent,
	}, { UI.corner(6), UI.padding(4) })
end

local function build()
	gui = UI.make("ScreenGui", {
		Name = "Social",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 6,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)

	teamButton = UI.button({
		Text = "TEAM",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 112),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		Parent = gui,
	})
	teamButton.Activated:Connect(function()
		SocialController.toggle()
	end)

	window = UI.make("Frame", {
		Name = "Team",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 460),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.08,
		Visible = false,
		Parent = gui,
	}, { UI.corner(10) })
	UI.label({
		Position = UDim2.fromOffset(18, 10),
		Size = UDim2.new(1, -80, 0, 30),
		Text = "TEAM",
		FontFace = UI.Fonts.title,
		TextSize = 22,
		Parent = window,
	})
	local close = UI.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 10), Size = UDim2.fromOffset(34, 30), Text = "✕", Parent = window })
	close.Activated:Connect(function()
		SocialController.toggle()
	end)
	list = scroller(window, UDim2.fromOffset(14, 50), UDim2.new(1, -28, 1, -64))

	tradeWindow = UI.make("Frame", {
		Name = "Trade",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(720, 470),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.05,
		Visible = false,
		Parent = gui,
	}, { UI.corner(10) })
	tradeTitle = UI.label({
		Position = UDim2.fromOffset(18, 10),
		Size = UDim2.new(1, -36, 0, 30),
		Text = "Trading",
		FontFace = UI.Fonts.title,
		TextSize = 22,
		Parent = tradeWindow,
	})
	local columns = {
		{ title = "YOUR BACKPACK", x = 14 },
		{ title = "YOU GIVE", x = 252 },
		{ title = "YOU GET", x = 490 },
	}
	local frames = {}
	for _, col in columns do
		UI.label({
			Position = UDim2.fromOffset(col.x, 46),
			Size = UDim2.fromOffset(216, 20),
			Text = col.title,
			FontFace = UI.Fonts.bold,
			TextSize = 12,
			TextColor3 = C.accent,
			Parent = tradeWindow,
		})
		table.insert(frames, scroller(tradeWindow, UDim2.fromOffset(col.x, 68), UDim2.fromOffset(216, 300)))
	end
	bagList, mineList, theirsList = frames[1], frames[2], frames[3]

	tradeStatus = UI.label({
		Position = UDim2.fromOffset(18, 378),
		Size = UDim2.new(1, -36, 0, 22),
		Text = "",
		TextColor3 = C.dim,
		TextSize = 13,
		Parent = tradeWindow,
	})
	readyButton = UI.button({
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -14, 1, -14),
		Size = UDim2.fromOffset(150, 40),
		Text = "Ready",
		Parent = tradeWindow,
	})
	readyButton.Activated:Connect(function()
		local s = trade.session
		if s then
			tradeRemote:FireServer("ready", not s.myReady, s.version)
		end
	end)
	local cancel = UI.button({
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -174, 1, -14),
		Size = UDim2.fromOffset(120, 40),
		Text = "Cancel",
		BackgroundColor3 = Color3.fromRGB(80, 35, 35),
		Parent = tradeWindow,
	})
	cancel.Activated:Connect(function()
		tradeRemote:FireServer("cancel")
	end)
end

function SocialController.toggle()
	UI.setOpen(window, not window.Visible)
	redrawTeam()
end

local function numberList(v: any): { number }
	local out = {}
	if typeof(v) == "table" then
		for _, n in v do
			if typeof(n) == "number" then
				table.insert(out, n)
			end
		end
	end
	return out
end

local function itemMap(v: any): { [string]: number }
	local out = {}
	if typeof(v) == "table" then
		for k, n in v do
			if typeof(k) == "string" and typeof(n) == "number" then
				out[k] = n
			end
		end
	end
	return out
end

function SocialController.init()
	partyRemote = Remotes.get("PartyAction")
	tradeRemote = Remotes.get("TradeAction")
	build()

	Remotes.get("PartySync").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) ~= "table" then
			return
		end
		party = {
			partyId = if typeof(payload.partyId) == "string" then payload.partyId else nil,
			leader = if typeof(payload.leader) == "number" then payload.leader else nil,
			members = numberList(payload.members),
			invites = numberList(payload.invites),
		}
		updateBadge()
		redrawTeam()
	end)

	Remotes.get("TradeSync").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) ~= "table" then
			return
		end
		local s = payload.session
		local session: TradeSession? = nil
		if typeof(s) == "table" and typeof(s.with) == "number" and typeof(s.version) == "number" then
			session = {
				with = s.with,
				mine = itemMap(s.mine),
				theirs = itemMap(s.theirs),
				myReady = s.myReady == true,
				theirReady = s.theirReady == true,
				version = s.version,
			}
		end
		local opened = session ~= nil and trade.session == nil
		trade = { requests = numberList(payload.requests), session = session }
		if opened then
			window.Visible = false
		end
		updateBadge()
		redrawTeam()
		redrawTrade()
	end)
end

function SocialController.start()
	ContextActionService:BindAction("Team", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			SocialController.toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.P, Enum.KeyCode.DPadLeft)

	InventoryClient.BackpackChanged:Connect(redrawTrade)
	Players.PlayerAdded:Connect(redrawTeam)
	Players.PlayerRemoving:Connect(function()
		task.defer(redrawTeam)
	end)
	-- Distances and "Too far" change as people move.
	task.spawn(function()
		while true do
			task.wait(1)
			redrawTeam()
		end
	end)
end

return SocialController
