--!strict
-- ProgressionController: the XP bar, "+XP" pop-ups and the Journal window
-- (Missions, Achievements, Story, Looks, Stats). Display only: the server decides
-- every number and every unlock; equipping and rerolling are requests.
--
--   Open the Journal: J key, gamepad D-pad right, or the JOURNAL button.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Achievements = require(Shared.Achievements)
local Cosmetics = require(Shared.Cosmetics)
local Locations = require(Shared.Locations)
local Lore = require(Shared.Lore)
local Remotes = require(Shared.Remotes)

local UI = require(script.Parent.Parent.UI)
local LoreController = require(script.Parent.LoreController)

local C = UI.Colors
local ProgressionController = {}

local player = Players.LocalPlayer

type MissionView = { id: string, text: string, progress: number, goal: number, xp: number }
type Profile = {
	level: number,
	xp: number,
	into: number,
	need: number,
	stats: { [string]: number },
	achievements: { [string]: number },
	missions: { MissionView },
	rerollIn: number,
	rerollAt: number, -- local os.clock() when a reroll is allowed
	equipped: { [string]: string },
	unlocked: { [string]: boolean },
	saving: boolean,
}

local profile: Profile? = nil
local equipRemote: RemoteEvent
local missionRemote: RemoteEvent

local gui: ScreenGui
local levelLabel: TextLabel
local xpFill: Frame
local xpText: TextLabel
local popArea: Frame
local window: Frame
local body: ScrollingFrame
local saveLabel: TextLabel
local tabButtons: { [string]: TextButton } = {}
local currentTab = "Missions"

local STAT_LABELS = {
	{ "NightsSurvived", "Nights survived" },
	{ "BestNight", "Furthest night reached" },
	{ "CleanNights", "Nights without going down" },
	{ "RunsCompleted", "Runs completed (99 nights)" },
	{ "Kills", "Monsters killed" },
	{ "KingsSlain", "Forest Kings slain" },
	{ "Revives", "Teammates revived" },
	{ "SurvivorsRescued", "Survivors rescued" },
	{ "Gathered_Wood", "Wood gathered" },
	{ "Gathered_Stone", "Stone gathered" },
	{ "StructuresBuilt", "Structures built" },
	{ "ItemsCrafted", "Items crafted" },
	{ "CratesSearched", "Crates searched" },
	{ "MissionsCompleted", "Missions completed" },
	{ "Trades", "Trades with players" },
	{ "CluesFound", "Signal sources found" },
	{ "Hunted", "Animals hunted" },
	{ "PagesFound", "Diary pages found" },
	{ "PlacesFound", "Places discovered" },
	{ "Escapes", "Times rescued by helicopter" },
	{ "LuresFollowed", "Times you followed the lights" },
}

------------------------------------------------------------------------------
-- XP bar and pop-ups
------------------------------------------------------------------------------

local function updateBar()
	local p = profile
	if not p then
		return
	end
	levelLabel.Text = "LV " .. p.level
	local fraction = if p.need > 0 then p.into / p.need else 1
	TweenService:Create(xpFill, TweenInfo.new(0.35), { Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1) }):Play()
	xpText.Text = if p.need > 0 then string.format("%d / %d XP", p.into, p.need) else "MAX LEVEL"
end

local function pop(text: string)
	local label = UI.label({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 0),
		Size = UDim2.fromOffset(360, 20),
		Text = text,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color3.fromRGB(255, 220, 140),
		FontFace = UI.Fonts.bold,
		TextSize = 15,
		TextStrokeTransparency = 0.5,
		Parent = popArea,
	})
	TweenService:Create(label, TweenInfo.new(1.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, 0, 1, -50),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	task.delay(1.9, function()
		label:Destroy()
	end)
end

------------------------------------------------------------------------------
-- Journal
------------------------------------------------------------------------------

local function card(order: number, height: number): Frame
	return UI.make("Frame", {
		Size = UDim2.new(1, -8, 0, height),
		BackgroundColor3 = C.panelLight,
		BackgroundTransparency = 0.3,
		LayoutOrder = order,
		Parent = body,
	}, { UI.corner(6) })
end

local function progressBar(parent: Frame, y: number, fraction: number, color: Color3)
	local track = UI.make("Frame", {
		Position = UDim2.fromOffset(12, y),
		Size = UDim2.new(1, -24, 0, 6),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Parent = parent,
	}, { UI.corner(3) })
	UI.make("Frame", {
		Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = track,
	}, { UI.corner(3) })
end

local function drawMissions(p: Profile)
	local canReroll = os.clock() >= p.rerollAt
	for i, m in p.missions do
		local c = card(i, 62)
		UI.label({ Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -130, 0, 20), Text = m.text, FontFace = UI.Fonts.bold, Parent = c })
		UI.label({
			Position = UDim2.fromOffset(12, 26),
			Size = UDim2.new(1, -130, 0, 16),
			Text = string.format("%d / %d   ·   +%d XP", m.progress, m.goal, m.xp),
			TextColor3 = C.dim,
			TextSize = 12,
			Parent = c,
		})
		progressBar(c, 46, m.progress / math.max(1, m.goal), C.accent)
		local reroll = UI.button({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 8),
			Size = UDim2.fromOffset(100, 28),
			Text = if canReroll then "Swap" else string.format("Swap in %dm", math.ceil((p.rerollAt - os.clock()) / 60)),
			TextSize = 12,
			TextTransparency = if canReroll then 0 else 0.5,
			AutoButtonColor = canReroll,
			BackgroundColor3 = C.panel,
			Parent = c,
		})
		if canReroll then
			reroll.Activated:Connect(function()
				missionRemote:FireServer("reroll", i)
			end)
		end
	end
	local note = card(10, 40)
	note.BackgroundTransparency = 1
	UI.label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 1, 0),
		Text = "Finished missions are replaced with new ones. You can swap one every 10 minutes.",
		TextColor3 = C.dim,
		TextSize = 12,
		TextWrapped = true,
		Parent = note,
	})
end

local function drawAchievements(p: Profile)
	local done, total = 0, #Achievements.list
	for _ in p.achievements do
		done += 1
	end
	local head = card(0, 30)
	head.BackgroundTransparency = 1
	UI.label({ Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), Text = string.format("%d of %d unlocked", done, total), TextColor3 = C.accent, FontFace = UI.Fonts.bold, Parent = head })
	for i, def in Achievements.list do
		local unlocked = p.achievements[def.id] ~= nil
		local hidden = def.secret and not unlocked
		local c = card(i, 58)
		if unlocked then
			c.BackgroundColor3 = Color3.fromRGB(40, 60, 40)
		end
		UI.label({
			Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(1, -110, 0, 20),
			Text = if hidden then "???" else def.name,
			FontFace = UI.Fonts.bold,
			TextColor3 = if unlocked then C.good else C.text,
			Parent = c,
		})
		UI.label({
			Position = UDim2.fromOffset(12, 26),
			Size = UDim2.new(1, -110, 0, 16),
			Text = if hidden then "A secret. Keep playing." else def.description,
			TextColor3 = C.dim,
			TextSize = 12,
			Parent = c,
		})
		UI.label({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 6),
			Size = UDim2.fromOffset(90, 20),
			Text = if unlocked then "✓" else "+" .. def.xp .. " XP",
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = if unlocked then C.good else C.dim,
			TextSize = 13,
			Parent = c,
		})
		if not unlocked and not hidden then
			progressBar(c, 46, (p.stats[def.stat] or 0) / def.goal, C.accent)
		end
	end
end

local function unlockHint(def: Cosmetics.Def): string
	if def.level then
		return "Reach level " .. def.level
	elseif def.achievement then
		local a = Achievements.byId[def.achievement]
		return "Achievement: " .. (if a and not a.secret then a.name else "???")
	end
	return "Shop (Robux, cosmetic only)"
end

local function drawLooks(p: Profile)
	local order = 0
	for _, slot in Cosmetics.Slots do
		order += 1
		local head = card(order, 26)
		head.BackgroundTransparency = 1
		UI.label({
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.new(1, -24, 1, 0),
			Text = if slot == "Title" then "TITLE (under your name)" else "FLASHLIGHT BEAM (everyone sees it)",
			TextColor3 = C.accent,
			FontFace = UI.Fonts.bold,
			TextSize = 12,
			Parent = head,
		})
		for _, def in Cosmetics.list do
			if def.slot ~= slot then
				continue
			end
			order += 1
			local owned = p.unlocked[def.id] == true
			local equipped = p.equipped[slot] == def.id
			local c = card(order, 40)
			if def.rgb then
				UI.make("Frame", {
					Position = UDim2.fromOffset(12, 10),
					Size = UDim2.fromOffset(20, 20),
					BackgroundColor3 = Cosmetics.color(def),
					Parent = c,
				}, { UI.corner(10) })
			end
			local x = if def.rgb then 42 else 12
			UI.label({
				Position = UDim2.fromOffset(x, 0),
				Size = UDim2.new(0.45, 0, 1, 0),
				Text = def.name,
				FontFace = UI.Fonts.bold,
				TextColor3 = if owned then C.text else C.dim,
				Parent = c,
			})
			if owned then
				local b = UI.button({
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -10, 0.5, 0),
					Size = UDim2.fromOffset(100, 28),
					Text = if equipped then "Equipped" else "Equip",
					TextSize = 12,
					BackgroundColor3 = if equipped then Color3.fromRGB(40, 90, 50) else C.panel,
					AutoButtonColor = not equipped,
					Parent = c,
				})
				if not equipped then
					local id = def.id
					b.Activated:Connect(function()
						equipRemote:FireServer(slot, id)
					end)
				end
			else
				UI.label({
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -12, 0, 0),
					Size = UDim2.new(0.5, 0, 1, 0),
					Text = "🔒 " .. unlockHint(def),
					TextXAlignment = Enum.TextXAlignment.Right,
					TextColor3 = C.dim,
					TextSize = 12,
					Parent = c,
				})
			end
		end
	end
end

local function drawStats(p: Profile)
	local head = card(0, 30)
	head.BackgroundTransparency = 1
	UI.label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 1, 0),
		Text = string.format("Level %d  ·  %d XP total", p.level, p.xp),
		TextColor3 = C.accent,
		FontFace = UI.Fonts.bold,
		Parent = head,
	})
	for i, entry in STAT_LABELS do
		local c = card(i, 30)
		UI.label({ Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.7, 0, 1, 0), Text = entry[2], Parent = c })
		UI.label({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 0),
			Size = UDim2.new(0.3, 0, 1, 0),
			Text = tostring(p.stats[entry[1]] or 0),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = UI.Fonts.bold,
			Parent = c,
		})
	end
end

local function sectionHead(order: number, text: string)
	local head = card(order, 26)
	head.BackgroundTransparency = 1
	UI.label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 1, 0),
		Text = text,
		TextColor3 = C.accent,
		FontFace = UI.Fonts.bold,
		TextSize = 12,
		Parent = head,
	})
end

local function drawStory(p: Profile)
	local pages, places = 0, 0
	for _, page in Lore.list do
		if (p.stats[Lore.statKey(page.id)] or 0) > 0 then
			pages += 1
		end
	end
	for _, loc in Locations.list do
		if (p.stats["Place_" .. loc.id] or 0) > 0 then
			places += 1
		end
	end
	local head = card(0, 30)
	head.BackgroundTransparency = 1
	UI.label({
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 1, 0),
		Text = string.format("Diary pages %d / %d   ·   Places %d / %d", pages, #Lore.list, places, #Locations.list),
		TextColor3 = C.accent,
		FontFace = UI.Fonts.bold,
		Parent = head,
	})

	local order = 1
	sectionHead(order, "M.'S DIARY (pages stay found forever)")
	for _, page in Lore.list do
		order += 1
		local found = (p.stats[Lore.statKey(page.id)] or 0) > 0
		local loc = Locations.byId[page.location]
		local c = card(order, 46)
		if found then
			c.BackgroundColor3 = Color3.fromRGB(58, 52, 40)
		end
		UI.label({
			Position = UDim2.fromOffset(12, 4),
			Size = UDim2.new(1, -130, 0, 20),
			Text = string.format("%d.  %s", page.order, if found then page.title else "???"),
			FontFace = UI.Fonts.bold,
			TextColor3 = if found then C.text else C.dim,
			Parent = c,
		})
		UI.label({
			Position = UDim2.fromOffset(12, 24),
			Size = UDim2.new(1, -130, 0, 16),
			Text = if found
				then "Found at " .. (if loc then loc.name else page.location)
				else "Lies somewhere in " .. (if loc then loc.name else "the forest"),
			TextColor3 = C.dim,
			TextSize = 12,
			Parent = c,
		})
		if found then
			local id = page.id
			local read = UI.button({
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Size = UDim2.fromOffset(100, 28),
				Text = "Read",
				TextSize = 12,
				BackgroundColor3 = C.panel,
				Parent = c,
			})
			read.Activated:Connect(function()
				LoreController.open(id)
			end)
		end
	end

	order += 1
	sectionHead(order, "PLACES")
	for _, loc in Locations.list do
		order += 1
		local seen = (p.stats["Place_" .. loc.id] or 0) > 0
		local c = card(order, 30)
		UI.label({
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.new(0.6, 0, 1, 0),
			Text = if seen then loc.name else "Unknown place",
			FontFace = UI.Fonts.bold,
			TextColor3 = if seen then C.text else C.dim,
			Parent = c,
		})
		UI.label({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 0),
			Size = UDim2.new(0.4, 0, 1, 0),
			Text = if seen then loc.subtitle else "",
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = C.dim,
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = c,
		})
	end
end

local function redraw()
	if not window.Visible then
		return
	end
	for name, b in tabButtons do
		b.BackgroundColor3 = if name == currentTab then C.accent else C.panelLight
		b.TextColor3 = if name == currentTab then Color3.new(0, 0, 0) else C.text
	end
	UI.clear(body)
	UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6), Parent = body })
	local p = profile
	if not p then
		local c = card(0, 40)
		c.BackgroundTransparency = 1
		UI.label({ Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), Text = "Loading your journal…", TextColor3 = C.dim, Parent = c })
		return
	end
	saveLabel.Text = if p.saving then "Progress saves automatically." else "⚠ Progress is NOT being saved this session."
	saveLabel.TextColor3 = if p.saving then C.dim else C.bad
	if currentTab == "Missions" then
		drawMissions(p)
	elseif currentTab == "Achievements" then
		drawAchievements(p)
	elseif currentTab == "Story" then
		drawStory(p)
	elseif currentTab == "Looks" then
		drawLooks(p)
	else
		drawStats(p)
	end
end

function ProgressionController.toggle()
	UI.setOpen(window, not window.Visible)
	redraw()
end

------------------------------------------------------------------------------

local function build()
	gui = UI.make("ScreenGui", {
		Name = "Progression",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 6,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)

	-- XP bar along the bottom centre.
	local bar = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.fromOffset(380, 18),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	levelLabel = UI.label({ Size = UDim2.fromOffset(50, 18), Text = "LV 1", FontFace = UI.Fonts.bold, TextSize = 13, TextColor3 = C.accent, TextStrokeTransparency = 0.5, Parent = bar })
	local track = UI.make("Frame", {
		Position = UDim2.fromOffset(52, 6),
		Size = UDim2.new(1, -52, 0, 6),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		Parent = bar,
	}, { UI.corner(3) })
	xpFill = UI.make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.accent, BorderSizePixel = 0, Parent = track }, { UI.corner(3) })
	xpText = UI.label({
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 0, 0, 4),
		Size = UDim2.fromOffset(200, 14),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 11,
		TextColor3 = C.dim,
		TextStrokeTransparency = 0.6,
		Parent = bar,
	})
	popArea = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -34),
		Size = UDim2.fromOffset(380, 80),
		BackgroundTransparency = 1,
		Parent = gui,
	})

	local journalButton = UI.button({
		Text = "JOURNAL",
		TextSize = 11,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 184),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		Parent = gui,
	})
	journalButton.Activated:Connect(function()
		ProgressionController.toggle()
	end)

	window = UI.make("Frame", {
		Name = "Journal",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(620, 500),
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.06,
		Visible = false,
		Parent = gui,
	}, { UI.corner(10) })
	UI.label({ Position = UDim2.fromOffset(18, 10), Size = UDim2.fromOffset(200, 30), Text = "JOURNAL", FontFace = UI.Fonts.title, TextSize = 22, Parent = window })
	local close = UI.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 10), Size = UDim2.fromOffset(34, 30), Text = "✕", Parent = window })
	close.Activated:Connect(function()
		ProgressionController.toggle()
	end)
	for i, name in { "Missions", "Achievements", "Story", "Looks", "Stats" } do
		local b = UI.button({
			Position = UDim2.fromOffset(18 + (i - 1) * 116, 48),
			Size = UDim2.fromOffset(110, 30),
			Text = name,
			TextSize = 13,
			Parent = window,
		})
		b.Activated:Connect(function()
			currentTab = name
			redraw()
		end)
		tabButtons[name] = b
	end
	body = UI.make("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 88),
		Size = UDim2.new(1, -28, 1, -122),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Parent = window,
	}, { UI.corner(6), UI.padding(4) })
	saveLabel = UI.label({
		Position = UDim2.new(0, 18, 1, -30),
		Size = UDim2.new(1, -36, 0, 22),
		Text = "",
		TextSize = 12,
		TextColor3 = C.dim,
		Parent = window,
	})
end

local function parse(payload: any): Profile?
	if typeof(payload) ~= "table" or typeof(payload.level) ~= "number" then
		return nil
	end
	local function numMap(v: any): { [string]: number }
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
	local missions = {}
	if typeof(payload.missions) == "table" then
		for _, m in payload.missions do
			if typeof(m) == "table" and typeof(m.text) == "string" then
				table.insert(missions, {
					id = tostring(m.id),
					text = m.text,
					progress = tonumber(m.progress) or 0,
					goal = tonumber(m.goal) or 1,
					xp = tonumber(m.xp) or 0,
				})
			end
		end
	end
	local equipped = {}
	if typeof(payload.equipped) == "table" then
		for k, v in payload.equipped do
			if typeof(k) == "string" and typeof(v) == "string" then
				equipped[k] = v
			end
		end
	end
	local unlocked = {}
	if typeof(payload.unlocked) == "table" then
		for _, id in payload.unlocked do
			if typeof(id) == "string" then
				unlocked[id] = true
			end
		end
	end
	local rerollIn = tonumber(payload.rerollIn) or 0
	return {
		level = payload.level,
		xp = tonumber(payload.xp) or 0,
		into = tonumber(payload.into) or 0,
		need = tonumber(payload.need) or 0,
		stats = numMap(payload.stats),
		achievements = numMap(payload.achievements),
		missions = missions,
		rerollIn = rerollIn,
		rerollAt = os.clock() + rerollIn,
		equipped = equipped,
		unlocked = unlocked,
		saving = payload.saving == true,
	}
end

function ProgressionController.init()
	equipRemote = Remotes.get("EquipCosmetic")
	missionRemote = Remotes.get("MissionAction")
	build()
	Remotes.get("ProfileSync").OnClientEvent:Connect(function(payload: any)
		local p = parse(payload)
		if p then
			profile = p
			updateBar()
			redraw()
		end
	end)
	Remotes.get("XpGain").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.amount) == "number" then
			pop(string.format("+%d XP  ·  %s", payload.amount, tostring(payload.reason or "")))
		end
	end)
end

function ProgressionController.start()
	ContextActionService:BindAction("Journal", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			ProgressionController.toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.J, Enum.KeyCode.DPadRight)
	-- Keep the swap countdown fresh while the Missions tab is open.
	task.spawn(function()
		while true do
			task.wait(20)
			if window.Visible and currentTab == "Missions" then
				redraw()
			end
		end
	end)
end

return ProgressionController
