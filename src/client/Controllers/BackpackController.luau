--!strict
-- BackpackController: the backpack window (Items / Craft / Build tabs) and the
-- camp storage window.
--   Open: B key, gamepad Select (View), or the BAG button on screen.
--   Storage: the "Open" prompt on any Storage Box.
-- Every button only sends a request; the server decides and sends back a
-- fresh snapshot, which redraws the window.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Buildables = require(Shared.Buildables)
local Items = require(Shared.Items)
local Recipes = require(Shared.Recipes)
local Remotes = require(Shared.Remotes)

local UI = require(script.Parent.Parent.UI)
local InventoryClient = require(script.Parent.InventoryClient)
local BuildController = require(script.Parent.BuildController)

local BackpackController = {}

local player = Players.LocalPlayer
local C = UI.Colors

local gui: ScreenGui
local window: Frame
local content: ScrollingFrame
local slotsLabel: TextLabel
local tabButtons: { [string]: TextButton } = {}
local currentTab = "Items"
local storageWindow: Frame
local storageLeft: ScrollingFrame
local storageRight: ScrollingFrame
local storageTitle: TextLabel

local useRemote: RemoteEvent
local craftRemote: RemoteEvent
local storageRemote: RemoteEvent

local function nameOf(id: string): string
	local def = Items.byId[id]
	return if def then def.name else id
end

local function sortedIds(items: { [string]: number }): { string }
	local ids = {}
	for id in items do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		local da, db = Items.byId[a], Items.byId[b]
		local ka = if da then da.kind else "z"
		local kb = if db then db.kind else "z"
		if ka ~= kb then
			return ka < kb
		end
		return a < b
	end)
	return ids
end

-- A cost line where each ingredient is green if you have enough.
local function costText(cost: { [string]: number }): string
	local parts = {}
	local ids = {}
	for id in cost do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ids do
		local have = InventoryClient.count(id)
		local color = if have >= cost[id] then "#82d278" else "#e6645a"
		table.insert(parts, string.format('<font color="%s">%d %s</font> <font color="#888888">(%d)</font>', color, cost[id], nameOf(id), have))
	end
	return table.concat(parts, "   ")
end

local function row(parent: Instance, order: number, height: number): Frame
	return UI.make("Frame", {
		BackgroundColor3 = C.panelLight,
		BackgroundTransparency = 0.3,
		Size = UDim2.new(1, -8, 0, height),
		LayoutOrder = order,
		Parent = parent,
	}, { UI.corner(8) })
end

------------------------------------------------------------------------------
-- Tabs
------------------------------------------------------------------------------

local function drawItems()
	local items = InventoryClient.backpack.items
	local ids = sortedIds(items)
	if #ids == 0 then
		UI.label({
			Text = "Your backpack is empty. Hold click on trees, rocks and bushes to gather. Search crates in the village and the wreck.",
			Size = UDim2.new(1, -8, 0, 60),
			TextWrapped = true,
			TextColor3 = C.dim,
			Parent = content,
		})
		return
	end
	for i, id in ids do
		local def = Items.byId[id]
		local r = row(content, i, 54)
		UI.make("Frame", {
			BackgroundColor3 = if def then def.color else C.dim,
			Position = UDim2.fromOffset(10, 9),
			Size = UDim2.fromOffset(36, 36),
			Parent = r,
		}, { UI.corner(6) })
		UI.label({
			Text = string.format("%s  <font color=\"#aaaaaa\">x%d</font>", nameOf(id), items[id]),
			RichText = true,
			FontFace = UI.Fonts.bold,
			Position = UDim2.fromOffset(58, 6),
			Size = UDim2.new(1, -170, 0, 22),
			Parent = r,
		})
		UI.label({
			Text = if def then def.description else "",
			TextColor3 = C.dim,
			TextSize = 12,
			TextWrapped = true,
			Position = UDim2.fromOffset(58, 27),
			Size = UDim2.new(1, -170, 0, 22),
			Parent = r,
		})
		if def and (def.hunger or def.heal or def.battery) then
			local verb = if def.hunger then "Eat" elseif def.heal then "Use" else "Charge"
			local b = UI.button({
				Text = verb,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Size = UDim2.fromOffset(90, 32),
				BackgroundColor3 = Color3.fromRGB(70, 90, 60),
				Parent = r,
			})
			b.Activated:Connect(function()
				useRemote:FireServer(id)
			end)
		end
	end
end

local function drawCraft()
	for i, recipe in Recipes.list do
		local r = row(content, i, 58)
		local out = Items.byId[recipe.output]
		UI.make("Frame", {
			BackgroundColor3 = if out then out.color else C.dim,
			Position = UDim2.fromOffset(10, 11),
			Size = UDim2.fromOffset(36, 36),
			Parent = r,
		}, { UI.corner(6) })
		UI.label({
			Text = nameOf(recipe.output) .. (if recipe.amount > 1 then " x" .. recipe.amount else "") .. (if recipe.nearFire
				then '  <font color="#e6aa5a">needs a campfire</font>'
				else ""),
			RichText = true,
			FontFace = UI.Fonts.bold,
			Position = UDim2.fromOffset(58, 7),
			Size = UDim2.new(1, -170, 0, 22),
			Parent = r,
		})
		UI.label({
			Text = costText(recipe.cost),
			RichText = true,
			TextSize = 12,
			Position = UDim2.fromOffset(58, 30),
			Size = UDim2.new(1, -170, 0, 20),
			Parent = r,
		})
		local affordable = InventoryClient.canAfford(recipe.cost)
		local b = UI.button({
			Text = "Craft",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(90, 32),
			BackgroundColor3 = if affordable then Color3.fromRGB(70, 90, 60) else C.panelLight,
			TextColor3 = if affordable then C.text else C.dim,
			Parent = r,
		})
		b.Activated:Connect(function()
			craftRemote:FireServer(recipe.id)
		end)
	end
end

local function drawBuild()
	for i, def in Buildables.list do
		local r = row(content, i, 62)
		UI.label({
			Text = def.name,
			FontFace = UI.Fonts.bold,
			Position = UDim2.fromOffset(14, 6),
			Size = UDim2.new(1, -130, 0, 20),
			Parent = r,
		})
		UI.label({
			Text = def.description,
			TextColor3 = C.dim,
			TextSize = 12,
			Position = UDim2.fromOffset(14, 24),
			Size = UDim2.new(1, -130, 0, 16),
			Parent = r,
		})
		UI.label({
			Text = costText(def.cost),
			RichText = true,
			TextSize = 12,
			Position = UDim2.fromOffset(14, 41),
			Size = UDim2.new(1, -130, 0, 16),
			Parent = r,
		})
		local affordable = InventoryClient.canAfford(def.cost)
		local b = UI.button({
			Text = "Place",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(90, 32),
			BackgroundColor3 = if affordable then Color3.fromRGB(90, 76, 50) else C.panelLight,
			TextColor3 = if affordable then C.text else C.dim,
			Parent = r,
		})
		b.Activated:Connect(function()
			window.Visible = false
			BuildController.begin(def.id)
		end)
	end
end

local function redraw()
	if not window.Visible then
		return
	end
	UI.clear(content)
	for name, b in tabButtons do
		b.BackgroundColor3 = if name == currentTab then Color3.fromRGB(90, 70, 46) else C.panelLight
	end
	local snap = InventoryClient.backpack
	slotsLabel.Text = string.format("%d / %d slots", snap.used, snap.max)
	if currentTab == "Items" then
		drawItems()
	elseif currentTab == "Craft" then
		drawCraft()
	else
		drawBuild()
	end
end

------------------------------------------------------------------------------
-- Storage window
------------------------------------------------------------------------------

local function drawStorageList(list: ScrollingFrame, items: { [string]: number }, action: string)
	UI.clear(list)
	local ids = sortedIds(items)
	if #ids == 0 then
		UI.label({ Text = "Empty", TextColor3 = C.dim, Size = UDim2.new(1, -8, 0, 30), Parent = list })
	end
	for i, id in ids do
		local r = row(list, i, 40)
		UI.label({
			Text = string.format("%s  <font color=\"#aaaaaa\">x%d</font>", nameOf(id), items[id]),
			RichText = true,
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -130, 1, 0),
			Parent = r,
		})
		local one = UI.button({ Text = if action == "deposit" then "1 >" else "< 1", Position = UDim2.new(1, -116, 0.5, -13), Size = UDim2.fromOffset(50, 26), Parent = r })
		local all = UI.button({ Text = if action == "deposit" then "All >" else "< All", Position = UDim2.new(1, -60, 0.5, -13), Size = UDim2.fromOffset(54, 26), Parent = r })
		one.Activated:Connect(function()
			storageRemote:FireServer(action, id, 1)
		end)
		all.Activated:Connect(function()
			storageRemote:FireServer(action, id, items[id])
		end)
	end
end

local function redrawStorage()
	if not storageWindow.Visible then
		return
	end
	local s = InventoryClient.storage
	storageTitle.Text = string.format("CAMP STORAGE   %d / %d slots", s.used, s.max)
	drawStorageList(storageLeft, InventoryClient.backpack.items, "deposit")
	drawStorageList(storageRight, s.items, "withdraw")
end

------------------------------------------------------------------------------

local function scroller(parent: Instance, position: UDim2, size: UDim2): ScrollingFrame
	return UI.make("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = position,
		Size = size,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 4,
		Parent = parent,
	}, { UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }) })
end

local function closeButton(parent: Instance, onClose: () -> ())
	local b = UI.button({
		Text = "X",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(32, 32),
		Parent = parent,
	})
	b.Activated:Connect(function()
		onClose()
	end)
end

local function build()
	gui = UI.make("ScreenGui", {
		Name = "BackpackUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)

	-- Always-visible BAG button (vital on touch, handy everywhere).
	local bag = UI.button({
		Text = "BAG",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 40),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		Parent = gui,
	})
	bag.Activated:Connect(function()
		BackpackController.toggle()
	end)

	window = UI.make("Frame", {
		Name = "Backpack",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(620, 480),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.08,
		Visible = false,
		Parent = gui,
	}, { UI.corner(12), UI.make("UIStroke", { Color = Color3.new(1, 1, 1), Transparency = 0.85 }) })
	UI.label({ Text = "BACKPACK", FontFace = UI.Fonts.title, TextSize = 22, Position = UDim2.fromOffset(20, 14), Size = UDim2.fromOffset(200, 30), Parent = window })
	slotsLabel = UI.label({ Text = "", TextColor3 = C.dim, TextSize = 13, Position = UDim2.fromOffset(170, 20), Size = UDim2.fromOffset(160, 24), Parent = window })
	closeButton(window, function()
		window.Visible = false
	end)
	for i, name in { "Items", "Craft", "Build" } do
		local b = UI.button({
			Text = name,
			Position = UDim2.fromOffset(20 + (i - 1) * 110, 56),
			Size = UDim2.fromOffset(100, 32),
			Parent = window,
		})
		b.Activated:Connect(function()
			currentTab = name
			redraw()
		end)
		tabButtons[name] = b
	end
	content = scroller(window, UDim2.fromOffset(20, 100), UDim2.new(1, -32, 1, -116))

	storageWindow = UI.make("Frame", {
		Name = "Storage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(760, 460),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.08,
		Visible = false,
		Parent = gui,
	}, { UI.corner(12), UI.make("UIStroke", { Color = Color3.new(1, 1, 1), Transparency = 0.85 }) })
	storageTitle = UI.label({ Text = "CAMP STORAGE", FontFace = UI.Fonts.title, TextSize = 20, Position = UDim2.fromOffset(20, 14), Size = UDim2.new(1, -80, 0, 30), Parent = storageWindow })
	closeButton(storageWindow, function()
		storageWindow.Visible = false
	end)
	UI.label({ Text = "YOUR BACKPACK", TextColor3 = C.dim, FontFace = UI.Fonts.bold, TextSize = 12, Position = UDim2.fromOffset(20, 52), Size = UDim2.fromOffset(300, 20), Parent = storageWindow })
	UI.label({ Text = "SHARED WITH EVERYONE", TextColor3 = C.dim, FontFace = UI.Fonts.bold, TextSize = 12, Position = UDim2.new(0.5, 10, 0, 52), Size = UDim2.fromOffset(300, 20), Parent = storageWindow })
	storageLeft = scroller(storageWindow, UDim2.fromOffset(20, 78), UDim2.new(0.5, -30, 1, -94))
	storageRight = scroller(storageWindow, UDim2.new(0.5, 10, 0, 78), UDim2.new(0.5, -30, 1, -94))
end

function BackpackController.toggle()
	UI.setOpen(window, not window.Visible)
	storageWindow.Visible = false
	redraw()
end

function BackpackController.init()
	useRemote = Remotes.get("UseItem")
	craftRemote = Remotes.get("Craft")
	storageRemote = Remotes.get("StorageAction")
	build()
end

function BackpackController.start()
	ContextActionService:BindAction("Backpack", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			BackpackController.toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.B, Enum.KeyCode.ButtonSelect)

	InventoryClient.BackpackChanged:Connect(function()
		redraw()
		redrawStorage()
	end)
	InventoryClient.StorageChanged:Connect(redrawStorage)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == "OpenStorage" then
			window.Visible = false
			storageWindow.Visible = true
			redrawStorage()
		end
	end)
	-- Walking away from the box closes the storage window.
	ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == "OpenStorage" then
			storageWindow.Visible = false
		end
	end)
end

return BackpackController
