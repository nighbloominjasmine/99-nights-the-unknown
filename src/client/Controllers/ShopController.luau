--!strict
-- ShopController: the SHOP window (K key or the SHOP button). Display only:
-- "Buy" asks the server, which checks the item and opens Roblox's purchase
-- prompt. Items arrive only through the server's receipt handling.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)
local Shop = require(Shared.Shop)

local UI = require(script.Parent.Parent.UI)

local ShopController = {}

local player = Players.LocalPlayer
local C = UI.Colors

type Entry = { id: string, onSale: boolean, price: number, priceKnown: boolean, owned: number, total: number }

local entries: { [string]: Entry } = {}
local canBuy = false
local window: Frame
local list: ScrollingFrame
local footer: TextLabel
local shopAction: RemoteEvent

local function parse(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.items) ~= "table" then
		return
	end
	canBuy = payload.canBuy == true
	for _, raw in payload.items do
		if typeof(raw) == "table" and typeof(raw.id) == "string" and Shop.byId[raw.id] then
			entries[raw.id] = {
				id = raw.id,
				onSale = raw.onSale == true,
				price = if typeof(raw.price) == "number" then raw.price else 0,
				priceKnown = raw.priceKnown == true,
				owned = if typeof(raw.owned) == "number" then raw.owned else 0,
				total = if typeof(raw.total) == "number" then raw.total else 1,
			}
		end
	end
end

local function redraw()
	UI.clear(list)
	for i, item in Shop.list do
		local e = entries[item.id]
		local row = UI.make("Frame", {
			LayoutOrder = i,
			Size = UDim2.new(1, -8, 0, 74),
			BackgroundColor3 = C.panelLight,
			BackgroundTransparency = 0.2,
			Parent = list,
		}, { UI.corner(6) })
		UI.label({ Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -150, 0, 22), Text = item.name, FontFace = UI.Fonts.bold, Parent = row })
		UI.label({
			Position = UDim2.fromOffset(12, 28),
			Size = UDim2.new(1, -150, 0, 40),
			Text = item.description,
			TextSize = 12,
			TextColor3 = C.dim,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Parent = row,
		})

		local owned = e ~= nil and not item.repeatable and e.owned >= e.total
		local text: string
		local enabled = false
		if owned then
			text = "Owned"
		elseif not e or not e.onSale then
			text = "Not on sale"
		elseif not canBuy then
			text = "Paused"
		else
			text = string.format("R$ %d", e.price)
			enabled = true
		end
		local b = UI.button({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(110, 36),
			Text = text,
			AutoButtonColor = enabled,
			BackgroundColor3 = if enabled then C.accent else C.panel,
			TextColor3 = if enabled then Color3.new(0, 0, 0) else C.dim,
			Parent = row,
		})
		if enabled then
			b.Activated:Connect(function()
				shopAction:FireServer("buy", item.id)
			end)
		end
		if e and not owned and e.owned > 0 and e.total > 1 then
			UI.label({
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -12, 0, 2),
				Size = UDim2.fromOffset(110, 14),
				Text = string.format("you own %d of %d", e.owned, e.total),
				TextSize = 10,
				TextColor3 = C.dim,
				TextXAlignment = Enum.TextXAlignment.Center,
				Parent = row,
			})
		end
	end
	footer.Text = if canBuy
		then "Everything here is cosmetic. Nothing sold changes survival, monsters, items or XP."
		else "Purchases are paused this session because your save didn't load. Rejoin to buy."
end

function ShopController.toggle()
	UI.setOpen(window, not window.Visible)
	if window.Visible then
		redraw()
	end
end

local function build()
	local gui = UI.make("ScreenGui", {
		Name = "Shop",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 19,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)
	local button = UI.button({
		Text = "SHOP",
		TextSize = 11,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 256),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		Parent = gui,
	})
	button.Activated:Connect(ShopController.toggle)

	window = UI.make("Frame", {
		Name = "ShopWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 480),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.06,
		Visible = false,
		Parent = gui,
	}, { UI.corner(10) })
	UI.label({ Position = UDim2.fromOffset(18, 10), Size = UDim2.fromOffset(300, 30), Text = "CAMP SHOP", FontFace = UI.Fonts.title, TextSize = 22, Parent = window })
	local close = UI.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 10), Size = UDim2.fromOffset(34, 30), Text = "✕", Parent = window })
	close.Activated:Connect(ShopController.toggle)
	list = UI.make("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 50),
		Size = UDim2.new(1, -28, 1, -96),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Parent = window,
	}, {
		UI.make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	footer = UI.label({
		Position = UDim2.new(0, 18, 1, -40),
		Size = UDim2.new(1, -36, 0, 32),
		Text = "",
		TextSize = 12,
		TextColor3 = C.dim,
		TextWrapped = true,
		Parent = window,
	})
end

function ShopController.init()
	shopAction = Remotes.get("ShopAction")
	build()
	Remotes.get("ShopSync").OnClientEvent:Connect(function(payload: any)
		parse(payload)
		if window.Visible then
			redraw()
		end
	end)
end

function ShopController.start()
	ContextActionService:BindAction("Shop", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			ShopController.toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.K)
end

return ShopController
