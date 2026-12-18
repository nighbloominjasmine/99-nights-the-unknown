--!strict
-- SettingsController: the Settings window (O key, gamepad L1, or the gear
-- button). Volumes per sound group, comfort options and UI scale, plus a page
-- listing the controls for the device you are on.
--
-- Settings apply instantly on this client, then are sent to the server
-- (debounced) which sanitizes and saves them with your profile. When the
-- profile arrives on join, the saved settings are applied.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)
local SaveData = require(Shared.SaveData)

local Audio = require(script.Parent.Parent.Audio)
local Effects = require(script.Parent.Parent.Effects)
local UI = require(script.Parent.Parent.UI)
local AtmosphereController = require(script.Parent.AtmosphereController)
local FeedbackController = require(script.Parent.FeedbackController)
local MonsterController = require(script.Parent.MonsterController)

local SettingsController = {}

local player = Players.LocalPlayer
local C = UI.Colors

local settings: SaveData.Settings = SaveData.defaultSettings()
local saveRemote: RemoteEvent
local dirtyAt: number? = nil -- when the last unsaved change was made
local SAVE_DELAY = 1.5

local window: Frame
local body: Frame
local currentTab = "Sound"
local tabButtons: { [string]: TextButton } = {}
local refreshers: { () -> () } = {}
local pageConnections: { RBXScriptConnection } = {} -- dropped on every redraw

local VOLUME_ROWS = {
	{ key = "master", label = "Master" },
	{ key = "music", label = "Music" },
	{ key = "sfx", label = "Effects & creatures" },
	{ key = "ambience", label = "Ambience" },
	{ key = "ui", label = "Interface" },
}

local function apply()
	local s = settings
	Audio.setMaster(s.master)
	Audio.setGroupVolume("Music", s.music)
	Audio.setGroupVolume("SFX", s.sfx)
	Audio.setGroupVolume("Voice", s.sfx)
	Audio.setGroupVolume("Ambience", s.ambience)
	Audio.setGroupVolume("UI", s.ui)
	Effects.shakeEnabled = s.shake
	Effects.setReduced(s.reducedEffects)
	AtmosphereController.setReduceFlashing(s.reduceFlashing)
	FeedbackController.setReduceFlashing(s.reduceFlashing)
	MonsterController.setComfort(s.jumpscares, s.reduceFlashing)
	UI.setUserScale(s.uiScale)
end

local function changed()
	-- Re-sanitize locally so the client shows exactly what the server will keep.
	settings = SaveData.sanitizeSettings(settings)
	apply()
	dirtyAt = os.clock()
	for _, refresh in refreshers do
		refresh()
	end
end

------------------------------------------------------------------------------
-- Widgets

local function row(y: number, text: string): Frame
	local f = UI.make("Frame", {
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Parent = body,
	})
	UI.label({ Position = UDim2.fromOffset(8, 0), Size = UDim2.new(0, 190, 1, 0), Text = text, Parent = f })
	return f
end

local function slider(y: number, text: string, key: string)
	local f = row(y, text)
	local function get(): number
		return (settings :: any)[key] :: number
	end
	local function set(v: number)
		(settings :: any)[key] = math.clamp(v, 0, 1)
		changed()
	end
	local minus = UI.button({ Position = UDim2.fromOffset(200, 6), Size = UDim2.fromOffset(28, 28), Text = "–", Parent = f })
	local track = UI.make("TextButton", {
		Position = UDim2.fromOffset(236, 15),
		Size = UDim2.new(1, -350, 0, 10),
		BackgroundColor3 = Color3.fromRGB(40, 42, 48),
		AutoButtonColor = false,
		Text = "",
		Selectable = false,
		Parent = f,
	}, { UI.corner(5) }) :: TextButton
	local fill = UI.make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, BorderSizePixel = 0, Parent = track }, { UI.corner(5) })
	local plus = UI.button({ Position = UDim2.new(1, -106, 0, 6), Size = UDim2.fromOffset(28, 28), Text = "+", Parent = f })
	local value = UI.label({ Position = UDim2.new(1, -70, 0, 0), Size = UDim2.new(0, 60, 1, 0), Text = "", TextXAlignment = Enum.TextXAlignment.Right, Parent = f })

	minus.Activated:Connect(function()
		set(get() - 0.05)
	end)
	plus.Activated:Connect(function()
		set(get() + 0.05)
	end)

	-- Click or drag along the track (mouse and touch).
	local dragging = false
	local function fromX(x: number)
		local left = track.AbsolutePosition.X
		local width = math.max(1, track.AbsoluteSize.X)
		set((x - left) / width)
	end
	track.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromX(input.Position.X)
		end
	end)
	table.insert(pageConnections, UserInputService.InputChanged:Connect(function(input: InputObject)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			fromX(input.Position.X)
		end
	end))
	table.insert(pageConnections, UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))

	table.insert(refreshers, function()
		local v = get()
		fill.Size = UDim2.fromScale(v, 1)
		value.Text = string.format("%d%%", math.floor(v * 100 + 0.5))
	end)
end

local function toggle(y: number, text: string, key: string, hint: string)
	local f = row(y, text)
	local b = UI.button({ Position = UDim2.fromOffset(200, 6), Size = UDim2.fromOffset(80, 28), Text = "", Parent = f })
	UI.label({ Position = UDim2.fromOffset(292, 0), Size = UDim2.new(1, -300, 1, 0), Text = hint, TextSize = 12, TextColor3 = C.dim, TextWrapped = true, Parent = f })
	b.Activated:Connect(function()
		(settings :: any)[key] = not (settings :: any)[key]
		changed()
	end)
	table.insert(refreshers, function()
		local on = (settings :: any)[key] == true
		b.Text = if on then "ON" else "OFF"
		b.TextColor3 = if on then C.good else C.dim
	end)
end

local function scaleStepper(y: number)
	local f = row(y, "Interface size")
	local minus = UI.button({ Position = UDim2.fromOffset(200, 6), Size = UDim2.fromOffset(28, 28), Text = "–", Parent = f })
	local value = UI.label({ Position = UDim2.fromOffset(232, 0), Size = UDim2.fromOffset(64, 40), Text = "", TextXAlignment = Enum.TextXAlignment.Center, Parent = f })
	local plus = UI.button({ Position = UDim2.fromOffset(300, 6), Size = UDim2.fromOffset(28, 28), Text = "+", Parent = f })
	minus.Activated:Connect(function()
		settings.uiScale -= 0.05
		changed()
	end)
	plus.Activated:Connect(function()
		settings.uiScale += 0.05
		changed()
	end)
	table.insert(refreshers, function()
		value.Text = string.format("%d%%", math.floor(settings.uiScale * 100 + 0.5))
	end)
end

local CONTROLS: { [string]: { { string } } } = {
	Keyboard = {
		{ "Move / Sprint", "WASD  ·  Left Shift" },
		{ "Gather / Attack", "Left mouse (hold)" },
		{ "Flashlight", "F" },
		{ "Interact  ·  Dismantle", "E  ·  X (hold)" },
		{ "Backpack & crafting", "B" },
		{ "Build: place / rotate / cancel", "Left mouse  ·  R  ·  Q" },
		{ "Team & trading", "P" },
		{ "Journal", "J" },
		{ "Ping a spot", "G" },
		{ "Patch yourself up (downed)", "H" },
		{ "Settings", "O" },
		{ "Shop (cosmetics)", "K" },
	},
	Gamepad = {
		{ "Move / Sprint", "Left stick  ·  L3" },
		{ "Gather / Attack", "R2 (hold)" },
		{ "Flashlight", "Y" },
		{ "Interact  ·  Dismantle", "X  ·  D-pad down" },
		{ "Backpack & crafting", "View / Select" },
		{ "Build: place / rotate / cancel", "R2  ·  R1  ·  B" },
		{ "Team & trading", "D-pad left" },
		{ "Journal", "D-pad right" },
		{ "Ping a spot", "D-pad up" },
		{ "Settings", "L1" },
	},
	Touch = {
		{ "Move", "Thumbstick (left)" },
		{ "Sprint / Flashlight", "RUN and LIGHT buttons" },
		{ "Gather / Attack", "Hold the action button" },
		{ "Backpack, Team, Journal", "Buttons on the right edge" },
		{ "Ping a spot", "PING button" },
		{ "Settings", "Gear button" },
	},
}

local function device(): string
	if UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
		return "Gamepad"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Touch"
	end
	local last = UserInputService:GetLastInputType()
	if last.Name:sub(1, 7) == "Gamepad" then
		return "Gamepad"
	end
	return "Keyboard"
end

local function redraw()
	UI.clear(body)
	table.clear(refreshers)
	for _, c in pageConnections do
		c:Disconnect()
	end
	table.clear(pageConnections)
	for name, b in tabButtons do
		b.BackgroundColor3 = if name == currentTab then C.accent else C.panelLight
		b.TextColor3 = if name == currentTab then Color3.new(0, 0, 0) else C.text
	end
	if currentTab == "Sound" then
		for i, r in VOLUME_ROWS do
			slider((i - 1) * 44, r.label, r.key)
		end
	elseif currentTab == "Comfort" then
		toggle(0, "Camera shake", "shake", "Hits, the King's footsteps and fear.")
		toggle(44, "Reduce flashing", "reduceFlashing", "Softer lightning and damage flashes.")
		toggle(88, "Fewer particles", "reducedEffects", "Lighter effects for slower devices.")
		toggle(132, "Jumpscares", "jumpscares", "A monster's face fills the screen when it hits you.")
		scaleStepper(176)
	else
		local which = device()
		UI.label({ Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 0, 24), Text = which .. " controls", FontFace = UI.Fonts.bold, Parent = body })
		for i, pair in CONTROLS[which] do
			local y = 28 + (i - 1) * 26
			UI.label({ Position = UDim2.fromOffset(8, y), Size = UDim2.new(0.5, -8, 0, 24), Text = pair[1], TextSize = 13, Parent = body })
			UI.label({ Position = UDim2.new(0.5, 0, 0, y), Size = UDim2.new(0.5, -8, 0, 24), Text = pair[2], TextSize = 13, TextColor3 = C.accent, Parent = body })
		end
	end
	for _, refresh in refreshers do
		refresh()
	end
end

function SettingsController.toggle()
	UI.setOpen(window, not window.Visible)
	if window.Visible then
		redraw()
	end
end

local function build()
	local gui = UI.make("ScreenGui", {
		Name = "Settings",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 20,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)

	local gear = UI.button({
		Text = "⚙\nSETTINGS",
		TextSize = 10,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, -32),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		Parent = gui,
	})
	gear.Activated:Connect(SettingsController.toggle)

	window = UI.make("Frame", {
		Name = "SettingsWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 420),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.06,
		Visible = false,
		Parent = gui,
	}, { UI.corner(10) })
	UI.label({ Position = UDim2.fromOffset(18, 10), Size = UDim2.fromOffset(200, 30), Text = "SETTINGS", FontFace = UI.Fonts.title, TextSize = 22, Parent = window })
	local close = UI.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 10), Size = UDim2.fromOffset(34, 30), Text = "✕", Parent = window })
	close.Activated:Connect(SettingsController.toggle)

	-- Back to the lobby (only in the published game, where a lobby exists).
	-- Press twice: the first press only asks.
	local lobbyButton = UI.button({
		Name = "ReturnToLobby",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -54, 0, 10),
		Size = UDim2.fromOffset(150, 30),
		Text = "Return to lobby",
		TextSize = 13,
		BackgroundColor3 = Color3.fromRGB(70, 40, 36),
		Visible = Workspace:GetAttribute("LobbyAvailable") == true,
		Parent = window,
	})
	Workspace:GetAttributeChangedSignal("LobbyAvailable"):Connect(function()
		lobbyButton.Visible = Workspace:GetAttribute("LobbyAvailable") == true
	end)
	local armedUntil = 0
	lobbyButton.Activated:Connect(function()
		local now = os.clock()
		if now < armedUntil then
			armedUntil = 0
			lobbyButton.Text = "Leaving..."
			Remotes.get("ReturnToLobby"):FireServer()
			task.delay(4, function()
				lobbyButton.Text = "Return to lobby"
			end)
		else
			armedUntil = now + 3
			lobbyButton.Text = "Sure? Press again"
			task.delay(3, function()
				if os.clock() >= armedUntil then
					lobbyButton.Text = "Return to lobby"
				end
			end)
		end
	end)

	for i, name in { "Sound", "Comfort", "Controls" } do
		local b = UI.button({ Position = UDim2.fromOffset(18 + (i - 1) * 120, 48), Size = UDim2.fromOffset(112, 30), Text = name, TextSize = 13, Parent = window })
		b.Activated:Connect(function()
			currentTab = name
			redraw()
		end)
		tabButtons[name] = b
	end
	body = UI.make("Frame", {
		Position = UDim2.fromOffset(14, 88),
		Size = UDim2.new(1, -28, 1, -102),
		BackgroundTransparency = 1,
		Parent = window,
	})
end

function SettingsController.init()
	saveRemote = Remotes.get("SaveSettings")
	build()
	apply()
	Remotes.get("ProfileSync").OnClientEvent:Connect(function(payload: any)
		-- Don't let an older copy from the server undo a change not yet saved.
		if dirtyAt == nil and typeof(payload) == "table" and typeof(payload.settings) == "table" then
			settings = SaveData.sanitizeSettings(payload.settings)
			apply()
			if window.Visible then
				redraw()
			end
		end
	end)
end

function SettingsController.start()
	ContextActionService:BindAction("Settings", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			SettingsController.toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.O, Enum.KeyCode.ButtonL1)

	task.spawn(function()
		while true do
			task.wait(0.5)
			local at = dirtyAt
			if at and os.clock() - at >= SAVE_DELAY then
				dirtyAt = nil
				saveRemote:FireServer(settings)
			end
		end
	end)
end

return SettingsController
