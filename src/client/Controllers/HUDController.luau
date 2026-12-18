--!strict
-- HUDController: the survival HUD, built in code so it scales to any screen.
--
--   top centre   night counter, clock, time until the next phase
--   bottom left  health / hunger / stamina / warmth bars + flashlight battery
--   centre       cinematic event banners
--   top right    toast notifications
--   overlay      edge vignette that turns red at low health; the found note
--
-- It only reads replicated state (player attributes, Workspace attributes,
-- Humanoid health) and the server's Announce / Notify remotes.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local UI = require(script.Parent.Parent.UI)
local Remotes = require(Shared.Remotes)
local TimeUtil = require(Shared.TimeUtil)

local AtmosphereController = require(script.Parent.AtmosphereController)

local HUDController = {}

local player = Players.LocalPlayer

local COLORS = {
	panel = Color3.fromRGB(10, 12, 16),
	text = Color3.fromRGB(232, 228, 218),
	dim = Color3.fromRGB(150, 150, 150),
	health = Color3.fromRGB(196, 52, 52),
	hunger = Color3.fromRGB(214, 140, 52),
	stamina = Color3.fromRGB(150, 196, 90),
	warmthCold = Color3.fromRGB(90, 150, 230),
	warmthWarm = Color3.fromRGB(240, 150, 70),
	battery = Color3.fromRGB(240, 220, 120),
	mindLow = Color3.fromRGB(150, 50, 110),
	mindHigh = Color3.fromRGB(176, 166, 226),
	blood = Color3.fromRGB(150, 0, 0),
}

local TITLE_FONT = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)
local UI_FONT = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
local UI_BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
local NOTE_FONT = Font.new("rbxasset://fonts/families/SpecialElite.json")

------------------------------------------------------------------------------
-- Tiny builder
------------------------------------------------------------------------------

local function make(className: string, props: { [string]: any }, children: { Instance }?): any
	local inst = Instance.new(className :: any)
	for k, v in props do
		if k ~= "Parent" then
			(inst :: any)[k] = v
		end
	end
	for _, child in children or {} do
		child.Parent = inst
	end
	if props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

local function corner(r: number): UICorner
	return make("UICorner", { CornerRadius = UDim.new(0, r) })
end

local function label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = COLORS.text,
		FontFace = UI_FONT,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in props do
		defaults[k] = v
	end
	return make("TextLabel", defaults)
end

------------------------------------------------------------------------------

local gui: ScreenGui
local nightLabel: TextLabel
local phaseLabel: TextLabel
local countdownLabel: TextLabel
local phaseFill: Frame
local bars: { [string]: { fill: Frame, value: TextLabel, row: Frame } } = {}
local batteryLabel: TextLabel
local statusLabel: TextLabel
local bannerFrame: Frame
local bannerTitle: TextLabel
local bannerSubtitle: TextLabel
local toastList: Frame
local vignette: { Frame } = {}
local notePanel: Frame

local function makeBar(parent: Instance, key: string, title: string, color: Color3, order: number)
	local row = make("Frame", {
		Name = key,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 26),
		LayoutOrder = order,
		Parent = parent,
	})
	label({ Text = title, Size = UDim2.new(0, 74, 1, 0), FontFace = UI_BOLD, TextSize = 12, TextColor3 = COLORS.dim, Parent = row })
	local track = make("Frame", {
		BackgroundColor3 = Color3.fromRGB(30, 30, 34),
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 76, 0.5, -5),
		Size = UDim2.new(1, -120, 0, 10),
		Parent = row,
	}, { corner(5) })
	local fill = make("Frame", {
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Parent = track,
	}, {
		corner(5),
		make("UIGradient", {
			Transparency = NumberSequence.new(0, 0.25),
		}),
	})
	local value = label({
		Text = "100",
		Position = UDim2.new(1, -40, 0, 0),
		Size = UDim2.new(0, 40, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = UI_BOLD,
		TextSize = 13,
		Parent = row,
	})
	bars[key] = { fill = fill, value = value, row = row }
end

local function setBar(key: string, amount: number, color: Color3?)
	local bar = bars[key]
	if not bar then
		return
	end
	local fraction = math.clamp(amount / 100, 0, 1)
	TweenService:Create(bar.fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(fraction, 1) }):Play()
	bar.value.Text = tostring(math.floor(amount + 0.5))
	if color then
		bar.fill.BackgroundColor3 = color
	end
	bar.value.TextColor3 = if fraction < 0.2 then Color3.fromRGB(255, 110, 100) else COLORS.text
end

local function build()
	gui = make("ScreenGui", {
		Name = "SurvivalHUD",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)

	-- Vignette: four soft edges. Cheap (no textures) and tintable.
	local edges = {
		{ UDim2.new(1, 0, 0.22, 0), UDim2.new(0, 0, 0, 0), 90 },
		{ UDim2.new(1, 0, 0.22, 0), UDim2.new(0, 0, 0.78, 0), -90 },
		{ UDim2.new(0.18, 0, 1, 0), UDim2.new(0, 0, 0, 0), 0 },
		{ UDim2.new(0.18, 0, 1, 0), UDim2.new(0.82, 0, 0, 0), 180 },
	}
	for _, e in edges do
		local f = make("Frame", {
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			Size = e[1],
			Position = e[2],
			ZIndex = 0,
			Parent = gui,
		}, {
			make("UIGradient", {
				Rotation = e[3],
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.35),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}),
		})
		table.insert(vignette, f)
	end

	-- Top centre: night counter and clock.
	local top = make("Frame", {
		Name = "TimePanel",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.fromOffset(300, 70),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.35,
		Parent = gui,
	}, { corner(10), make("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.88 }) })
	nightLabel = label({
		Text = "DAY 1",
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.new(1, -32, 0, 26),
		FontFace = TITLE_FONT,
		TextSize = 24,
		Parent = top,
	})
	phaseLabel = label({
		Text = "06:00",
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.new(1, -32, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Right,
		FontFace = UI_BOLD,
		TextSize = 16,
		TextColor3 = COLORS.dim,
		Parent = top,
	})
	countdownLabel = label({
		Text = "",
		Position = UDim2.fromOffset(16, 36),
		Size = UDim2.new(1, -32, 0, 14),
		TextSize = 12,
		TextColor3 = COLORS.dim,
		Parent = top,
	})
	local phaseTrack = make("Frame", {
		BackgroundColor3 = Color3.fromRGB(40, 40, 46),
		BorderSizePixel = 0,
		Position = UDim2.new(0, 16, 1, -12),
		Size = UDim2.new(1, -32, 0, 3),
		Parent = top,
	}, { corner(2) })
	phaseFill = make("Frame", {
		BackgroundColor3 = Color3.fromRGB(230, 200, 140),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		Parent = phaseTrack,
	}, { corner(2) })

	-- Bottom left: vitals.
	local vitals = make("Frame", {
		Name = "Vitals",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 18, 1, -18),
		Size = UDim2.fromOffset(290, 196),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.35,
		Parent = gui,
	}, {
		corner(10),
		make("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.88 }),
		make("UIPadding", {
			PaddingTop = UDim.new(0, 10),
			PaddingBottom = UDim.new(0, 10),
			PaddingLeft = UDim.new(0, 14),
			PaddingRight = UDim.new(0, 14),
		}),
		make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }),
	})
	makeBar(vitals, "Health", "HEALTH", COLORS.health, 1)
	makeBar(vitals, "Hunger", "HUNGER", COLORS.hunger, 2)
	makeBar(vitals, "Stamina", "STAMINA", COLORS.stamina, 3)
	makeBar(vitals, "Warmth", "WARMTH", COLORS.warmthWarm, 4)
	makeBar(vitals, "Sanity", "MIND", COLORS.mindHigh, 5)
	local footer = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 6, Parent = vitals })
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	batteryLabel = label({
		Text = "LIGHT 100%",
		Size = UDim2.new(0.5, 0, 1, 0),
		FontFace = UI_BOLD,
		TextSize = 12,
		TextColor3 = COLORS.battery,
		Parent = footer,
	})
	label({
		Text = if touch then "" else "[F] light   [SHIFT] run",
		Position = UDim2.fromScale(0.45, 0),
		Size = UDim2.new(0.55, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 11,
		TextColor3 = COLORS.dim,
		Parent = footer,
	})
	statusLabel = label({
		Text = "",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 18, 1, -220),
		Size = UDim2.fromOffset(290, 20),
		FontFace = UI_BOLD,
		TextSize = 13,
		Parent = gui,
	})

	-- Centre: cinematic event banner.
	bannerFrame = make("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromOffset(900, 150),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	bannerTitle = label({
		Text = "",
		Size = UDim2.new(1, 0, 0, 64),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = TITLE_FONT,
		TextSize = 54,
		TextStrokeTransparency = 0.6,
		Parent = bannerFrame,
	})
	bannerSubtitle = label({
		Text = "",
		Position = UDim2.fromOffset(0, 70),
		Size = UDim2.new(1, 0, 0, 60),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		TextSize = 20,
		TextColor3 = Color3.fromRGB(210, 205, 195),
		TextStrokeTransparency = 0.7,
		Parent = bannerFrame,
	})

	-- Top right: toasts.
	toastList = make("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -18, 0, 96),
		Size = UDim2.fromOffset(340, 400),
		BackgroundTransparency = 1,
		Parent = gui,
	}, {
		make("UIListLayout", {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 6),
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
		}),
	})

	-- The note.
	notePanel = make("Frame", {
		Name = "Note",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(460, 520),
		BackgroundColor3 = Color3.fromRGB(226, 216, 190),
		Rotation = -1.5,
		Visible = false,
		ZIndex = 10,
		Parent = gui,
	}, {
		corner(4),
		make("UIPadding", {
			PaddingTop = UDim.new(0, 34),
			PaddingLeft = UDim.new(0, 36),
			PaddingRight = UDim.new(0, 36),
			PaddingBottom = UDim.new(0, 60),
		}),
	})
	label({
		Text = Config.TheNote,
		Size = UDim2.fromScale(1, 1),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = NOTE_FONT,
		TextSize = 19,
		TextColor3 = Color3.fromRGB(40, 32, 26),
		ZIndex = 11,
		Parent = notePanel,
	})
	local close = make("TextButton", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 1, 14),
		Size = UDim2.fromOffset(140, 36),
		BackgroundColor3 = Color3.fromRGB(40, 32, 26),
		Text = "Put it down",
		TextColor3 = Color3.fromRGB(226, 216, 190),
		FontFace = UI_BOLD,
		TextSize = 14,
		ZIndex = 11,
		Parent = notePanel,
	}, { corner(6) })
	close.Activated:Connect(function()
		notePanel.Visible = false
	end)
end

------------------------------------------------------------------------------
-- Public API
------------------------------------------------------------------------------

local bannerToken = 0
function HUDController.showBanner(title: string, subtitle: string, style: string?)
	bannerToken += 1
	local token = bannerToken
	local titleColor = COLORS.text
	if style == "event" then
		titleColor = Color3.fromRGB(230, 70, 60)
	elseif style == "dawn" then
		titleColor = Color3.fromRGB(255, 210, 150)
	elseif style == "night" then
		titleColor = Color3.fromRGB(170, 185, 230)
	elseif style == "place" then
		titleColor = Color3.fromRGB(210, 220, 200)
	end
	bannerTitle.Text = title
	bannerTitle.TextColor3 = titleColor
	bannerSubtitle.Text = subtitle
	bannerTitle.TextTransparency = 1
	bannerSubtitle.TextTransparency = 1
	bannerFrame.Visible = true
	local fadeIn = TweenInfo.new(1.6, Enum.EasingStyle.Sine)
	TweenService:Create(bannerTitle, fadeIn, { TextTransparency = 0 }):Play()
	task.delay(0.6, function()
		if token == bannerToken then
			TweenService:Create(bannerSubtitle, fadeIn, { TextTransparency = 0 }):Play()
		end
	end)
	task.delay(7, function()
		if token ~= bannerToken then
			return
		end
		local fadeOut = TweenInfo.new(2, Enum.EasingStyle.Sine)
		TweenService:Create(bannerTitle, fadeOut, { TextTransparency = 1 }):Play()
		TweenService:Create(bannerSubtitle, fadeOut, { TextTransparency = 1 }):Play()
		task.wait(2)
		if token == bannerToken then
			bannerFrame.Visible = false
		end
	end)
end

local TOAST_COLORS: { [string]: Color3 } = {
	info = Color3.fromRGB(200, 200, 200),
	warning = Color3.fromRGB(240, 190, 90),
	danger = Color3.fromRGB(230, 80, 70),
	success = Color3.fromRGB(130, 210, 120),
	event = Color3.fromRGB(230, 90, 80),
	omen = Color3.fromRGB(180, 160, 230),
	clue = Color3.fromRGB(120, 200, 220),
}

local toastOrder = 0
function HUDController.toast(text: string, kind: string?)
	toastOrder += 1
	local accent = TOAST_COLORS[kind or "info"] or TOAST_COLORS.info
	local frame = make("Frame", {
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.25,
		Size = UDim2.fromOffset(340, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = toastOrder,
		Parent = toastList,
	}, {
		corner(8),
		make("UIPadding", {
			PaddingTop = UDim.new(0, 8),
			PaddingBottom = UDim.new(0, 8),
			PaddingLeft = UDim.new(0, 14),
			PaddingRight = UDim.new(0, 10),
		}),
	})
	make("Frame", {
		BackgroundColor3 = accent,
		BorderSizePixel = 0,
		Position = UDim2.new(0, -14, 0, -8),
		Size = UDim2.new(0, 3, 1, 16),
		Parent = frame,
	})
	local text_ = label({
		Text = text,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 14,
		Parent = frame,
	})
	-- Keep at most five toasts on screen.
	local toasts: { Frame } = {}
	for _, child in toastList:GetChildren() do
		if child:IsA("Frame") then
			table.insert(toasts, child)
		end
	end
	if #toasts > 5 then
		table.sort(toasts, function(a: Frame, b: Frame)
			return a.LayoutOrder < b.LayoutOrder
		end)
		toasts[1]:Destroy()
	end
	task.delay(6, function()
		if frame.Parent then
			local fade = TweenInfo.new(0.8)
			TweenService:Create(frame, fade, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(text_, fade, { TextTransparency = 1 }):Play()
			task.wait(0.8)
			frame:Destroy()
		end
	end)
end

function HUDController.showNote()
	notePanel.Visible = true
end

------------------------------------------------------------------------------

local function bindVitals()
	local function refresh()
		setBar("Hunger", (player:GetAttribute("Hunger") or 100) :: number)
		setBar("Stamina", (player:GetAttribute("Stamina") or 100) :: number)
		local warmth = (player:GetAttribute("Warmth") or 70) :: number
		setBar("Warmth", warmth, COLORS.warmthCold:Lerp(COLORS.warmthWarm, math.clamp((warmth - 15) / 55, 0, 1)))
		local sanity = (player:GetAttribute("Sanity") or 100) :: number
		setBar("Sanity", sanity, COLORS.mindLow:Lerp(COLORS.mindHigh, math.clamp((sanity - 10) / 50, 0, 1)))
		local battery = (player:GetAttribute("Battery") or 100) :: number
		local on = player:GetAttribute("Flashlight") == true
		batteryLabel.Text = string.format("LIGHT %d%%%s", battery, if on then "  ON" else "")
		batteryLabel.TextColor3 = if battery < 15 then Color3.fromRGB(255, 110, 100) else COLORS.battery

		local status = {}
		if warmth < Config.Survival.FreezingBelow then
			table.insert(status, "FREEZING")
		elseif player:GetAttribute("NearFire") == true then
			table.insert(status, "WARMING BY THE FIRE")
		end
		if ((player:GetAttribute("Hunger") or 100) :: number) <= 0 then
			table.insert(status, "STARVING")
		end
		if player:GetAttribute("Exhausted") == true then
			table.insert(status, "EXHAUSTED")
		end
		if sanity < Config.Sanity.NoRegenBelow then
			table.insert(status, "LOSING YOUR MIND")
		elseif sanity < Config.Sanity.MutterBelow then
			table.insert(status, "MUTTERING")
		end
		statusLabel.Text = table.concat(status, "  ·  ")
		statusLabel.TextColor3 = if #status > 0 and status[1] == "WARMING BY THE FIRE"
			then COLORS.warmthWarm
			else Color3.fromRGB(255, 120, 100)
	end
	for _, name in { "Hunger", "Stamina", "Warmth", "Sanity", "Battery", "Flashlight", "NearFire", "Exhausted" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	refresh()

	local function onCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid") :: Humanoid
		local function health()
			local fraction = humanoid.Health / math.max(humanoid.MaxHealth, 1)
			setBar("Health", fraction * 100)
			-- Vignette turns blood-red as health drops.
			local danger = math.clamp(1 - fraction / 0.5, 0, 1)
			for _, edge in vignette do
				edge.BackgroundColor3 = Color3.new(0, 0, 0):Lerp(COLORS.blood, danger)
			end
		end
		humanoid.HealthChanged:Connect(health)
		health()
		humanoid.Died:Connect(function()
			HUDController.showBanner("YOU DIED", "The forest keeps what it takes. Respawning at camp...", "event")
		end)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end

local function bindClock()
	task.spawn(function()
		while gui.Parent do
			local phase = (Workspace:GetAttribute("Phase") or "Day") :: string
			local day = (Workspace:GetAttribute("Day") or 1) :: number
			local started = (Workspace:GetAttribute("PhaseStart") or 0) :: number
			local duration = (Workspace:GetAttribute("PhaseDuration") or 1) :: number
			local elapsed = Workspace:GetServerTimeNow() - started
			local remaining = duration - elapsed
			local clock = AtmosphereController.getClock()

			if Workspace:GetAttribute("Completed") == true then
				nightLabel.Text = "SURVIVED"
				countdownLabel.Text = "99 nights. You made it."
			elseif phase == "Night" then
				nightLabel.Text = string.format("NIGHT %d / %d", day, Config.Time.TotalNights)
				countdownLabel.Text = "Dawn in " .. TimeUtil.formatDuration(remaining)
			else
				nightLabel.Text = string.format("DAY %d", day)
				countdownLabel.Text = "Nightfall in " .. TimeUtil.formatDuration(remaining)
			end
			nightLabel.TextColor3 = if phase == "Night" then Color3.fromRGB(180, 195, 240) else COLORS.text
			phaseLabel.Text = TimeUtil.formatClock(clock)
			phaseFill.Size = UDim2.fromScale(math.clamp(elapsed / duration, 0, 1), 1)
			phaseFill.BackgroundColor3 = if phase == "Night"
				then Color3.fromRGB(140, 160, 230)
				else Color3.fromRGB(230, 200, 140)
			task.wait(0.25)
		end
	end)
end

function HUDController.init()
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)
	build()
end

function HUDController.start()
	bindVitals()
	bindClock()

	Remotes.get("Announce").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.title) == "string" then
			HUDController.showBanner(payload.title, tostring(payload.subtitle or ""), payload.style)
		end
	end)
	Remotes.get("Notify").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.text) == "string" then
			HUDController.toast(payload.text, payload.kind)
		end
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == "ReadNote" then
			HUDController.showNote()
		end
	end)

	-- Shown once the loading screen has faded (or after 30 s regardless).
	task.spawn(function()
		local deadline = os.clock() + 30
		while player:GetAttribute("IntroReady") ~= true and os.clock() < deadline do
			task.wait(0.2)
		end
		HUDController.showBanner("99 NIGHTS: THE UNKNOWN", "Your car is wrecked. There is a camp, a fire, and a note.", "dawn")
	end)
end

return HUDController
