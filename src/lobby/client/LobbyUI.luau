--!strict
-- LobbyUI: the lobby's screen. Your card (level, title, best night), a hint,
-- the truck panel while you're aboard (seats, GO, LEAVE), toasts, and the
-- fade to black when your truck leaves. Works with touch, mouse and gamepad
-- (every button is a plain TextButton, selectable with the D-pad).

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

local UI = require(script.Parent.UI)
local Audio = require(script.Parent.Audio)

local LobbyUI = {}

export type TruckState = {
	id: string,
	index: number,
	members: { number },
	size: number,
	seconds: number?,
	launching: boolean,
}

local player = Players.LocalPlayer
local C = UI.Colors

local gui: ScreenGui
local coverGui: ScreenGui
local aboardCount = 0
local hint: TextLabel
local panel: Frame
local panelTitle: TextLabel
local panelTimer: TextLabel
local panelRiders: TextLabel
local panelNote: TextLabel
local seatRow: Frame
local seatButtons: { TextButton } = {}
local goButton: TextButton
local leaveButton: TextButton
local toastHolder: Frame
local cover: Frame
local coverText: TextLabel
local cardLevel: TextLabel
local cardBest: TextLabel

local send: (action: string, arg: any?) -> () = function() end

local function nameOf(userId: number): string
	local p = Players:GetPlayerByUserId(userId)
	return if p then p.DisplayName else "someone"
end

------------------------------------------------------------------------------
-- Building
------------------------------------------------------------------------------

local function buildTitle()
	UI.label({
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.fromOffset(520, 44),
		Text = "99 NIGHTS",
		FontFace = UI.Fonts.title,
		TextSize = 38,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.6,
		Parent = gui,
	})
	UI.label({
		Name = "Subtitle",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 56),
		Size = UDim2.fromOffset(520, 20),
		Text = "T H E   U N K N O W N",
		TextColor3 = Color3.fromRGB(190, 70, 60),
		FontFace = UI.Fonts.bold,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = gui,
	})
end

local function buildCard()
	local card = UI.make("Frame", {
		Name = "Card",
		Position = UDim2.fromOffset(14, 14),
		Size = UDim2.fromOffset(250, 78),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.2,
		Parent = gui,
	}, { UI.corner(10), UI.padding(10) })
	UI.label({ Size = UDim2.new(1, 0, 0, 20), Text = player.DisplayName, FontFace = UI.Fonts.bold, TextSize = 17, Parent = card })
	cardLevel = UI.label({ Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 18), Text = "Level ...", TextColor3 = C.accent, Parent = card })
	cardBest = UI.label({ Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 16), Text = "", TextColor3 = C.dim, TextSize = 13, Parent = card })
end

local function refreshCard()
	local level = player:GetAttribute("Level")
	local title = player:GetAttribute("Title")
	local best = player:GetAttribute("BestNight")
	local levelText = "Level " .. (if typeof(level) == "number" then tostring(level) else "1")
	if typeof(title) == "string" and title ~= "" then
		levelText ..= "  ·  " .. title
	end
	cardLevel.Text = levelText
	cardBest.Text = if typeof(best) == "number" and best > 0 then "Best: survived to night " .. best else "No nights survived yet"
end

local function buildPanel()
	hint = UI.label({
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -26),
		Size = UDim2.fromOffset(560, 46),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.3,
		Text = "Walk into a truck's light to board.  Up to 6 survivors per truck.",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 16,
		TextWrapped = true,
		Parent = gui,
	})
	UI.corner(10).Parent = hint

	panel = UI.make("Frame", {
		Name = "TruckPanel",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -22),
		Size = UDim2.fromOffset(470, 168),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.12,
		Visible = false,
		Parent = gui,
	}, { UI.corner(12), UI.padding(12) })
	panelTitle = UI.label({ Size = UDim2.new(0.5, 0, 0, 26), Text = "TRUCK", FontFace = UI.Fonts.title, TextSize = 22, Parent = panel })
	panelTimer = UI.label({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 0, 26),
		Text = "",
		TextColor3 = C.accent,
		FontFace = UI.Fonts.bold,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = panel,
	})
	panelRiders = UI.label({ Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 0, 18), Text = "", TextColor3 = C.text, TextSize = 14, TextTruncate = Enum.TextTruncate.AtEnd, Parent = panel })
	panelNote = UI.label({ Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 0, 18), Text = "", TextColor3 = C.dim, TextSize = 13, Parent = panel })

	seatRow = UI.make("Frame", { Position = UDim2.fromOffset(0, 76), Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, Parent = panel })
	UI.label({ Size = UDim2.fromOffset(56, 36), Text = "SEATS", TextColor3 = C.dim, FontFace = UI.Fonts.bold, TextSize = 13, Parent = seatRow })
	for n = 1, 6 do
		local b = UI.button({
			Name = "Seats" .. n,
			Position = UDim2.fromOffset(56 + (n - 1) * 44, 0),
			Size = UDim2.fromOffset(38, 36),
			Text = tostring(n),
			TextSize = 16,
			Parent = seatRow,
		})
		b.Activated:Connect(function()
			if n >= aboardCount then
				send("seats", n)
			end
		end)
		seatButtons[n] = b
	end

	goButton = UI.button({
		Name = "Go",
		Position = UDim2.fromOffset(0, 120),
		Size = UDim2.fromOffset(210, 36),
		Text = "GO NOW",
		BackgroundColor3 = Color3.fromRGB(60, 110, 60),
		TextSize = 16,
		Parent = panel,
	})
	goButton.Activated:Connect(function()
		send("go")
	end)
	leaveButton = UI.button({
		Name = "Leave",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 120),
		Size = UDim2.fromOffset(210, 36),
		Text = "LEAVE TRUCK",
		BackgroundColor3 = Color3.fromRGB(110, 46, 40),
		TextSize = 16,
		Parent = panel,
	})
	leaveButton.Activated:Connect(function()
		send("leave")
	end)
end

local function buildToasts()
	toastHolder = UI.make("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 90),
		Size = UDim2.fromOffset(520, 200),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		UI.make("UIListLayout", {
			Padding = UDim.new(0, 6),
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
end

-- A black screen with a line of text: shown when the truck leaves, and kept
-- up by Roblox while the teleport loads (SetTeleportGui).
local function makeCover(parent: Instance, transparency: number): (Frame, TextLabel)
	local f = UI.make("Frame", {
		Name = "Cover",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(4, 4, 6),
		BackgroundTransparency = transparency,
		BorderSizePixel = 0,
		ZIndex = 50,
		Parent = parent,
	})
	local text = UI.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.46),
		Size = UDim2.new(0.9, 0, 0, 40),
		Text = "The truck pulls away into the dark...",
		FontFace = UI.Fonts.title,
		TextSize = 26,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = transparency,
		ZIndex = 51,
		Parent = f,
	})
	UI.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.54),
		Size = UDim2.new(0.9, 0, 0, 24),
		Text = "\"Whatever you do, never follow the voices.\"",
		TextColor3 = Color3.fromRGB(170, 150, 140),
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTransparency = transparency,
		ZIndex = 51,
		Parent = f,
	})
	return f, text
end

local function buildCover()
	coverGui = UI.make("ScreenGui", {
		Name = "LobbyCover",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 60,
		Parent = player:WaitForChild("PlayerGui"),
	})
	cover, coverText = makeCover(coverGui, 1)
	cover.Visible = false
	-- What Roblox shows during the teleport: the same screen, fully black.
	local teleportGui = UI.make("ScreenGui", { Name = "TeleportScreen", IgnoreGuiInset = true, DisplayOrder = 100 })
	makeCover(teleportGui, 0)
	pcall(function()
		TeleportService:SetTeleportGui(teleportGui)
	end)
end

------------------------------------------------------------------------------
-- Updating
------------------------------------------------------------------------------

function LobbyUI.toast(text: string, kind: string?)
	local color = if kind == "warning" then Color3.fromRGB(240, 190, 90)
		elseif kind == "danger" then Color3.fromRGB(230, 80, 70)
		else C.text
	local t = UI.label({
		Size = UDim2.fromOffset(520, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.15,
		Text = text,
		TextColor3 = color,
		TextSize = 15,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = toastHolder,
	})
	UI.corner(8).Parent = t
	UI.padding(8).Parent = t
	Audio.play("Notify")
	task.delay(5, function()
		local fade = TweenInfo.new(0.5)
		TweenService:Create(t, fade, { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
		task.wait(0.5)
		t:Destroy()
	end)
end

local wasAboard = false

-- `mine` is the truck you're in, or nil.
function LobbyUI.setTruck(mine: TruckState?)
	if not mine then
		panel.Visible = false
		hint.Visible = true
		wasAboard = false
		return
	end
	if not wasAboard then
		Audio.play("UIOpen")
		wasAboard = true
	end
	hint.Visible = false
	panel.Visible = true
	local count = #mine.members
	aboardCount = count
	local driver = mine.members[1]
	local iDrive = driver == player.UserId
	panelTitle.Text = "TRUCK " .. mine.index
	panelTimer.Text = if mine.launching then "LEAVING..."
		elseif mine.seconds then string.format("%d/%d  ·  %ds", count, mine.size, mine.seconds)
		else string.format("%d/%d", count, mine.size)
	local names: { string } = {}
	for i, userId in mine.members do
		table.insert(names, nameOf(userId) .. (if i == 1 then " (driver)" else ""))
	end
	panelRiders.Text = table.concat(names, ", ")
	panelNote.Text = if mine.launching then "Hold on."
		elseif iDrive then "You're driving: pick the seats, or go now."
		else "Waiting for " .. nameOf(driver) .. " or the timer."
	seatRow.Visible = iDrive and not mine.launching
	goButton.Visible = iDrive and not mine.launching
	leaveButton.Visible = not mine.launching
	for n, b in seatButtons do
		local allowed = n >= count
		local current = n == mine.size
		b.AutoButtonColor = allowed
		b.Active = allowed
		b.BackgroundColor3 = if current then C.accent elseif allowed then C.panelLight else Color3.fromRGB(20, 20, 22)
		b.TextColor3 = if current then Color3.fromRGB(20, 16, 10) elseif allowed then C.text else Color3.fromRGB(80, 80, 80)
	end
end

-- Truck leaving (truckId) or a cancelled departure (nil).
function LobbyUI.depart(truckId: string?)
	if truckId then
		Audio.play("DuskSting")
		cover.Visible = true
		cover.BackgroundTransparency = 1
		local fade = TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(cover, fade, { BackgroundTransparency = 0 }):Play()
		for _, d in cover:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, fade, { TextTransparency = 0 }):Play()
			end
		end
	else
		local fade = TweenInfo.new(0.8)
		TweenService:Create(cover, fade, { BackgroundTransparency = 1 }):Play()
		for _, d in cover:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, fade, { TextTransparency = 1 }):Play()
			end
		end
		task.delay(0.8, function()
			if cover.BackgroundTransparency >= 0.99 then
				cover.Visible = false
			end
		end)
	end
	coverText.Text = "The truck pulls away into the dark..."
end

function LobbyUI.init(sendAction: (action: string, arg: any?) -> ())
	send = sendAction
	gui = UI.make("ScreenGui", {
		Name = "Lobby",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)
	buildTitle()
	buildCard()
	buildPanel()
	buildToasts()
	buildCover()
	refreshCard()
	for _, attr in { "Level", "Title", "BestNight" } do
		player:GetAttributeChangedSignal(attr):Connect(refreshCard)
	end
end

return LobbyUI
