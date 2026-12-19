--!strict
-- LoreController: reading M.'s diary pages, and the Heart of the Forest's
-- look and sound. Display only: the server decides when a page is found
-- (LoreService) and sends ShowPage.
--
--   * the page reader (opened by the server, or from the Journal's Story tab)
--   * the Heart (tag "HeartPulse") beats; the wisps (tag "Wisp") drift
--   * near the Heart, the choir whispers

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Lore = require(Shared.Lore)
local Remotes = require(Shared.Remotes)

local Audio = require(script.Parent.Parent.Audio)
local UI = require(script.Parent.Parent.UI)

local LoreController = {}

local player = Players.LocalPlayer
local HAND = Font.new("rbxasset://fonts/families/IndieFlower.json", Enum.FontWeight.Regular)

local gui: ScreenGui
local dim: Frame
local paper: Frame
local titleLabel: TextLabel
local bodyLabel: TextLabel
local footer: TextLabel

function LoreController.isOpen(): boolean
	return dim ~= nil and dim.Visible
end

function LoreController.close()
	if not dim.Visible then
		return
	end
	TweenService:Create(dim, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
	TweenService:Create(paper, TweenInfo.new(0.25), { Position = UDim2.fromScale(0.5, 0.56) }):Play()
	task.delay(0.25, function()
		dim.Visible = false
	end)
	-- Prompts come back a moment later, so the key that closed the page
	-- doesn't pick it straight up again.
	task.delay(0.4, function()
		if not dim.Visible then
			ProximityPromptService.Enabled = true
		end
	end)
end

-- Opens page `id`. `found` / `total` are shown at the bottom when known.
function LoreController.open(id: string, found: number?)
	local page = Lore.byId[id]
	if not page then
		return
	end
	titleLabel.Text = page.title
	bodyLabel.Text = page.text
	footer.Text = string.format("Page %d of %d", page.order, #Lore.list)
		.. (if found then string.format("   ·   %d found", found) else "")
	dim.Visible = true
	-- While reading, E closes the page instead of picking it up again.
	ProximityPromptService.Enabled = false
	dim.BackgroundTransparency = 1
	paper.Position = UDim2.fromScale(0.5, 0.56)
	paper.Rotation = (math.random() - 0.5) * 3
	TweenService:Create(dim, TweenInfo.new(0.3), { BackgroundTransparency = 0.35 }):Play()
	TweenService:Create(paper, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Position = UDim2.fromScale(0.5, 0.5) }):Play()
	Audio.play("PageTurn")
end

local function build()
	gui = UI.make("ScreenGui", {
		Name = "PageReader",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 30,
		Parent = player:WaitForChild("PlayerGui"),
	})
	dim = UI.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		Visible = false,
		Active = true,
		Parent = gui,
	})
	paper = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(440, 520),
		BackgroundColor3 = Color3.fromRGB(226, 214, 184),
		Parent = dim,
	}, { UI.corner(4) })
	-- Smaller on phones, so the whole page fits on the screen.
	UI.autoScale(paper)
	UI.make("UIStroke", { Color = Color3.fromRGB(150, 130, 100), Thickness = 2, Parent = paper })
	-- Stains, so it looks handled.
	for i = 1, 3 do
		UI.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.2 + i * 0.22, if i == 2 then 0.85 else 0.12 + i * 0.05),
			Size = UDim2.fromScale(0.22, 0.16),
			BackgroundColor3 = Color3.fromRGB(196, 176, 140),
			BackgroundTransparency = 0.55,
			Parent = paper,
		}, { UI.corner(60) })
	end
	titleLabel = UI.label({
		Position = UDim2.new(0, 28, 0, 20),
		Size = UDim2.new(1, -56, 0, 40),
		FontFace = HAND,
		TextSize = 28,
		TextColor3 = Color3.fromRGB(60, 40, 30),
		Text = "",
		Parent = paper,
	})
	local scroll = UI.make("ScrollingFrame", {
		Position = UDim2.new(0, 28, 0, 66),
		Size = UDim2.new(1, -56, 1, -120),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = Color3.fromRGB(120, 100, 80),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		Parent = paper,
	})
	bodyLabel = UI.label({
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		FontFace = HAND,
		TextSize = 20,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Color3.fromRGB(40, 32, 28),
		Text = "",
		Parent = scroll,
	})
	footer = UI.label({
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 28, 1, -14),
		Size = UDim2.new(1, -140, 0, 24),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(110, 90, 70),
		Text = "",
		Parent = paper,
	})
	local close = UI.button({
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -12),
		Size = UDim2.fromOffset(96, 32),
		Text = "Close",
		TextSize = 14,
		BackgroundColor3 = Color3.fromRGB(90, 70, 52),
		Parent = paper,
	})
	close.Activated:Connect(LoreController.close)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not dim.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
			LoreController.close()
		elseif input.KeyCode == Enum.KeyCode.E and not (processed and UserInputService:GetFocusedTextBox()) then
			LoreController.close()
		end
	end)
end

------------------------------------------------------------------------------
-- The Heart and the wisps
------------------------------------------------------------------------------

type Wisp = { part: BasePart, base: CFrame, phase: number, speed: number }
local wisps: { [BasePart]: Wisp } = {}
local hearts: { [BasePart]: Vector3 } = {}
local choir: any = nil

local function track(inst: Instance)
	if inst:IsA("BasePart") then
		if CollectionService:HasTag(inst, "Wisp") then
			wisps[inst] = { part = inst, base = inst.CFrame, phase = math.random() * 10, speed = 0.4 + math.random() * 0.5 }
		end
		if CollectionService:HasTag(inst, "HeartPulse") then
			hearts[inst] = inst.Size
		end
	end
end

local function untrack(inst: Instance)
	if inst:IsA("BasePart") then
		wisps[inst] = nil
		hearts[inst] = nil
	end
end

local function animate()
	local t = os.clock()
	local camera = workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	-- A slow double beat: lub-dub, pause.
	local beat = t % 1.4
	local pulse = math.exp(-((beat - 0.1) / 0.07) ^ 2) + 0.7 * math.exp(-((beat - 0.38) / 0.08) ^ 2)
	for part, size in hearts do
		if (part.Position - eye).Magnitude < 300 then
			part.Size = size * (1 + 0.12 * pulse)
			local glow = part:FindFirstChildOfClass("PointLight")
			if glow then
				glow.Brightness = 1.4 + 2.2 * pulse
			end
		end
	end
	for part, w in wisps do
		if (part.Position - eye).Magnitude < 250 then
			local p = w.phase + t * w.speed
			part.CFrame = w.base * CFrame.new(math.sin(p) * 2.5, math.sin(p * 1.7) * 1.2, math.cos(p * 0.8) * 2.5)
		end
	end
	-- The choir sings for whoever stands near the Heart.
	local near = player:GetAttribute("Place") == "Heart"
	if near and not choir then
		local heart = next(hearts)
		choir = Audio.loop("WispLoop", heart)
	elseif not near and choir then
		choir:stop()
		choir = nil
	end
end

------------------------------------------------------------------------------

function LoreController.init()
	build()
end

function LoreController.start()
	Remotes.get("ShowPage").OnClientEvent:Connect(function(id: unknown)
		if typeof(id) == "string" then
			LoreController.open(id)
		end
	end)
	for _, tag in { "Wisp", "HeartPulse" } do
		for _, inst in CollectionService:GetTagged(tag) do
			track(inst)
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(track)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(untrack)
	end
	RunService.RenderStepped:Connect(animate)
end

return LoreController
