--!strict
-- GuideController: first-day goals for new players (level 1-2).
--
-- A short checklist on the left of the screen that ticks itself off from
-- what the client can already see (your backpack, the clock, the fire), so
-- someone who has never played knows what to do before the first night.
-- It only guides: nothing here is rewarded or sent to the server.
-- It goes away by itself after the first night, or with its ✕.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UI = require(script.Parent.Parent.UI)
local InventoryClient = require(script.Parent.InventoryClient)

local C = UI.Colors
local GuideController = {}

local player = Players.LocalPlayer

local SHOW_BELOW_LEVEL = 3

type Step = {
	text: () -> string,
	hint: string,
	done: () -> boolean,
}

local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local sawNightAtFire = false

local function count(id: string): number
	return InventoryClient.count(id)
end

local STEPS: { Step } = {
	{
		text = function()
			return string.format("Gather wood (%d/6)", math.min(count("Wood"), 6))
		end,
		hint = if touch then "Walk up to a tree and hold GATHER." else "Walk up to a tree and hold the mouse button.",
		done = function()
			return count("Wood") >= 6 or count("Spear") > 0
		end,
	},
	{
		text = function()
			return string.format("Stone and fiber (%d/2, %d/2)", math.min(count("Stone"), 2), math.min(count("Fiber"), 2))
		end,
		hint = "Grey rocks give stone. Green bushes give fiber.",
		done = function()
			return (count("Stone") >= 2 and count("Fiber") >= 2) or count("Spear") > 0
		end,
	},
	{
		text = function()
			return "Craft a spear"
		end,
		hint = if touch then "Open the backpack, then the Craft tab." else "Press B, then the Craft tab.",
		done = function()
			return count("Spear") > 0
		end,
	},
	{
		text = function()
			return "Find something to eat"
		end,
		hint = "Red bushes have berries. Deer and hares give meat.",
		done = function()
			return count("Berries") > 0 or count("CannedFood") > 0 or count("RawMeat") > 0 or count("CookedMeat") > 0
		end,
	},
	{
		text = function()
			return "Be at the fire when night falls"
		end,
		hint = "The fire keeps you warm, sane and seen. The dark doesn't.",
		done = function()
			if Workspace:GetAttribute("Phase") == "Night" and player:GetAttribute("NearFire") == true then
				sawNightAtFire = true
			end
			return sawNightAtFire or ((Workspace:GetAttribute("Day") or 1) :: number) >= 2
		end,
	},
	{
		text = function()
			return "Survive the first night"
		end,
		hint = "Stay together. Keep your light on. Never follow the voices.",
		done = function()
			return ((Workspace:GetAttribute("Day") or 1) :: number) >= 2
		end,
	},
}

local gui: ScreenGui
local panel: Frame
local rows: { { frame: Frame, tick: TextLabel, title: TextLabel, hint: TextLabel } } = {}
local dismissed = false
local finished = false

local function build()
	gui = UI.make("ScreenGui", {
		Name = "FirstDay",
		ResetOnSpawn = false,
		Enabled = false,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)
	panel = UI.make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 18, 0.5, -30),
		Size = UDim2.fromOffset(270, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.35,
		Parent = gui,
	}, {
		UI.corner(10),
		UI.padding(10),
		UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }),
	})
	local head = UI.make("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, LayoutOrder = 0, Parent = panel })
	UI.label({
		Size = UDim2.new(1, -30, 1, 0),
		Text = "YOUR FIRST DAY",
		FontFace = UI.Fonts.bold,
		TextSize = 13,
		TextColor3 = C.accent,
		Parent = head,
	})
	local close = UI.button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(24, 22),
		Text = "✕",
		TextSize = 12,
		BackgroundColor3 = C.panelLight,
		Parent = head,
	})
	close.Activated:Connect(function()
		dismissed = true
		gui.Enabled = false
	end)
	for i, _ in STEPS do
		local frame = UI.make("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = i, Parent = panel })
		local tick = UI.label({ Size = UDim2.fromOffset(18, 18), Text = "○", TextSize = 14, TextColor3 = C.dim, Parent = frame })
		local title = UI.label({ Position = UDim2.fromOffset(22, 0), Size = UDim2.new(1, -22, 0, 18), Text = "", TextSize = 13, FontFace = UI.Fonts.bold, Parent = frame })
		local hint = UI.label({
			Position = UDim2.fromOffset(22, 17),
			Size = UDim2.new(1, -22, 0, 15),
			Text = "",
			TextSize = 11,
			TextColor3 = C.dim,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = frame,
		})
		rows[i] = { frame = frame, tick = tick, title = title, hint = hint }
	end
end

local function refresh()
	if dismissed or finished then
		return
	end
	local level = player:GetAttribute("Level")
	local new = typeof(level) == "number" and level < SHOW_BELOW_LEVEL
	if not new or Workspace:GetAttribute("Completed") == true then
		gui.Enabled = false
		return
	end
	gui.Enabled = true
	local current: number? = nil
	local all = true
	for i, step in STEPS do
		local row = rows[i]
		local ok = step.done()
		row.title.Text = step.text()
		row.tick.Text = if ok then "✓" else "○"
		row.tick.TextColor3 = if ok then C.good else C.dim
		row.title.TextColor3 = if ok then C.dim else C.text
		if not ok and not current then
			current = i
		end
		all = all and ok
	end
	-- Only the next unfinished step shows its hint, so it reads at a glance.
	for i, row in rows do
		row.hint.Text = if i == current then STEPS[i].hint else ""
		row.frame.Size = UDim2.new(1, 0, 0, if i == current then 34 else 20)
	end
	if all then
		finished = true
		task.delay(4, function()
			TweenService:Create(panel, TweenInfo.new(1.5), { BackgroundTransparency = 1 }):Play()
			for _, d in panel:GetDescendants() do
				if d:IsA("TextLabel") or d:IsA("TextButton") then
					TweenService:Create(d, TweenInfo.new(1.5), { TextTransparency = 1 }):Play()
				end
			end
			task.wait(1.6)
			gui.Enabled = false
		end)
	end
end

function GuideController.init()
	build()
end

function GuideController.start()
	InventoryClient.BackpackChanged:Connect(refresh)
	player:GetAttributeChangedSignal("Level"):Connect(refresh)
	player:GetAttributeChangedSignal("NearFire"):Connect(refresh)
	Workspace:GetAttributeChangedSignal("Phase"):Connect(refresh)
	Workspace:GetAttributeChangedSignal("Day"):Connect(refresh)
	refresh()
end

return GuideController
