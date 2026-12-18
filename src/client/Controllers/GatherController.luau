--!strict
-- GatherController: finds the nearest gatherable thing (tree, rock, fibre
-- bush), monster or animal, outlines it, shows a hint, and while the gather
-- input is held asks the server to hit it. A monster in reach always takes
-- priority, then an animal: the same button chops a tree, hunts and fights. Works the same on every device:
--   PC: hold left mouse   Gamepad: hold R2   Touch: hold the GATHER button

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Remotes = require(Shared.Remotes)

local InventoryClient = require(script.Parent.InventoryClient)
local Audio = require(script.Parent.Parent.Audio)
local UI = require(script.Parent.Parent.UI)
local MonsterController = require(script.Parent.MonsterController)
local AnimalController = require(script.Parent.AnimalController)
local PoseController = require(script.Parent.PoseController)
local MonsterTypes = require(Shared.MonsterTypes)

local GatherController = {}

local player = Players.LocalPlayer
local G = Config.Gathering

local gatherRemote: RemoteEvent
local attackRemote: RemoteEvent
local target: Instance? = nil
local targetKind: string? = nil
local holding = false
local lastSent = 0
local highlight: Highlight
local hintGui: ScreenGui
local hintLabel: TextLabel

local LABELS: { [string]: string } = { Tree = "Chop", Rock = "Mine", FiberBush = "Gather fibre" }

local function nodeOf(part: BasePart): (Instance?, string?)
	if part:GetAttribute("Depleted") == true then
		return nil, nil
	end
	if CollectionService:HasTag(part, "RockNode") then
		return part, "Rock"
	elseif CollectionService:HasTag(part, "FiberBush") then
		return part, "FiberBush"
	end
	local model = part:FindFirstAncestorOfClass("Model")
	if model and CollectionService:HasTag(model, "Tree") and model:GetAttribute("Depleted") ~= true then
		return model, "Tree"
	end
	return nil, nil
end

local function centerOf(node: Instance): Vector3
	if node:IsA("Model") then
		return node:GetPivot().Position
	end
	return (node :: BasePart).Position
end

local function reachOf(node: Instance, kind: string): number
	if kind == "Tree" then
		return 3
	end
	local p = node :: BasePart
	return math.max(p.Size.X, p.Size.Z) / 2
end

local function findMonster(root: BasePart): BasePart?
	local best: BasePart?, bestDist = nil, math.huge
	for _, m in MonsterController.targets() do
		local def = MonsterTypes.byId[(m:GetAttribute("Kind") or "") :: string]
		local reach = Config.Monsters.PlayerReach + (if def then def.radius else 1) - 0.5
		local offset = root.Position - m.Position
		local d = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if d <= reach and math.abs(offset.Y) < 20 and d < bestDist then
			best, bestDist = m, d
		end
	end
	return best
end

local function findAnimal(root: BasePart): BasePart?
	local best: BasePart?, bestDist = nil, math.huge
	for _, a in AnimalController.targets() do
		local reach = Config.Monsters.PlayerReach + AnimalController.radius(a) - 0.5
		local offset = root.Position - a.Position
		local d = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if d <= reach and math.abs(offset.Y) < 12 and d < bestDist then
			best, bestDist = a, d
		end
	end
	return best
end

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude

local function findTarget(root: BasePart): (Instance?, string?)
	local monster = findMonster(root)
	if monster then
		return monster, "Monster"
	end
	local animal = findAnimal(root)
	if animal then
		return animal, "Animal"
	end
	local params = overlapParams
	params.FilterDescendantsInstances = { player.Character :: Instance, Workspace.Terrain }
	local best: Instance?, bestKind: string?, bestDist = nil, nil, math.huge
	local seen: { [Instance]: boolean } = {}
	for _, part in Workspace:GetPartBoundsInRadius(root.Position, G.Range + 6, params) do
		local node, kind = nodeOf(part)
		if node and kind and not seen[node] then
			seen[node] = true
			local offset = root.Position - centerOf(node)
			local d = Vector3.new(offset.X, 0, offset.Z).Magnitude - reachOf(node, kind)
			if d <= G.Range - 1 and math.abs(offset.Y) < 30 and d < bestDist then
				best, bestKind, bestDist = node, kind, d
			end
		end
	end
	return best, bestKind
end

local function hasToolFor(kind: string): boolean
	if kind == "Tree" then
		return InventoryClient.count("StoneAxe") > 0
	elseif kind == "Rock" then
		return InventoryClient.count("StonePickaxe") > 0
	end
	return true
end

local function updateHint()
	if not target or not targetKind then
		hintLabel.Visible = false
		return
	end
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local gamepad = UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled
	local key = if touch then "Hold GATHER" elseif gamepad then "Hold R2" else "Hold click"
	local remaining = target:GetAttribute("Remaining")
	local left = if typeof(remaining) == "number" then string.format("  ·  %d left", remaining) else ""
	local kind = targetKind :: string
	if kind == "Animal" then
		local name = string.lower((target:GetAttribute("Kind") or "animal") :: string)
		local weapon = if InventoryClient.count("Spear") > 0 then "" else "  ·  a Spear makes this much easier"
		hintLabel.Text = string.format("%s: Hunt the %s%s", key, name, weapon)
		hintLabel.Visible = true
		return
	end
	if kind == "Monster" then
		local name = (target:GetAttribute("DisplayName") or "it") :: string
		local weapon = if InventoryClient.count("Spear") > 0 then "" else "  ·  craft a Spear to hit harder"
		hintLabel.Text = string.format("%s: Attack %s%s", key, name, weapon)
		hintLabel.Visible = true
		return
	end
	local toolHint = if not hasToolFor(kind) then "  ·  a tool makes this faster" else ""
	hintLabel.Text = string.format("%s: %s %s%s%s", key, LABELS[kind] or "Gather", target.Name, left, toolHint)
	hintLabel.Visible = true
end

-- Floating "+2 Wood" that drifts up and fades.
local function popText(text: string, color: Color3)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.new(0.5, math.random(-30, 30), 0.62, 0)
	label.Size = UDim2.fromOffset(200, 30)
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.5
	label.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
	label.TextSize = 22
	label.Parent = hintGui
	local info = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(label, info, { Position = label.Position - UDim2.fromOffset(0, 60), TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(1.2, function()
		label:Destroy()
	end)
end

function GatherController.init()
	gatherRemote = Remotes.get("Gather")
	attackRemote = Remotes.get("Attack")
	highlight = Instance.new("Highlight")
	highlight.FillTransparency = 1
	highlight.OutlineColor = Color3.fromRGB(255, 220, 150)
	highlight.OutlineTransparency = 0.2
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = Workspace

	hintGui = Instance.new("ScreenGui")
	hintGui.Name = "GatherHint"
	hintGui.ResetOnSpawn = false
	hintGui.IgnoreGuiInset = true
	hintGui.Parent = player:WaitForChild("PlayerGui")
	hintLabel = Instance.new("TextLabel")
	hintLabel.AnchorPoint = Vector2.new(0.5, 1)
	hintLabel.Position = UDim2.new(0.5, 0, 1, -110)
	hintLabel.Size = UDim2.fromOffset(520, 30)
	hintLabel.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
	hintLabel.BackgroundTransparency = 0.4
	hintLabel.TextColor3 = Color3.fromRGB(235, 230, 220)
	hintLabel.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
	hintLabel.TextSize = 15
	hintLabel.Visible = false
	hintLabel.Parent = hintGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = hintLabel
	UI.autoScale(hintGui)

	Remotes.get("GatherResult").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) ~= "table" or typeof(payload.item) ~= "string" then
			return
		end
		local def = Items.byId[payload.item]
		popText(string.format("+%d %s", tonumber(payload.amount) or 1, if def then def.name else payload.item), if def then def.color:Lerp(Color3.new(1, 1, 1), 0.4) else Color3.new(1, 1, 1))
		updateHint()
	end)
end

function GatherController.start()
	ContextActionService:BindAction("Gather", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			holding = true
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			holding = false
		end
		-- Let clicks through to the camera / UI when there's nothing to gather.
		return if target then Enum.ContextActionResult.Sink else Enum.ContextActionResult.Pass
	end, true, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
	ContextActionService:SetTitle("Gather", "GATHER")
	ContextActionService:SetPosition("Gather", UDim2.new(1, -250, 1, -150))

	local scanAccum = 0
	RunService.Heartbeat:Connect(function(dt: number)
		scanAccum += dt
		if scanAccum >= 0.12 then
			scanAccum = 0
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local newTarget, newKind = nil, nil
			if root and humanoid and humanoid.Health > 0 and not InventoryClient.building then
				newTarget, newKind = findTarget(root)
			end
			if newTarget ~= target then
				target, targetKind = newTarget, newKind
				if newKind == "Monster" then
					highlight.Adornee = MonsterController.modelOf(newTarget :: BasePart)
					highlight.OutlineColor = Color3.fromRGB(255, 90, 80)
				elseif newKind == "Animal" then
					highlight.Adornee = AnimalController.modelOf(newTarget :: BasePart)
					highlight.OutlineColor = Color3.fromRGB(255, 200, 120)
				else
					highlight.Adornee = target
					highlight.OutlineColor = Color3.fromRGB(255, 220, 150)
				end
			end
			updateHint()
		end

		if holding and target and targetKind and not InventoryClient.building then
			local now = os.clock()
			if targetKind == "Monster" or targetKind == "Animal" then
				local M = Config.Monsters
				local interval = if InventoryClient.count("Spear") > 0 then M.SpearInterval else M.HandInterval
				if now - lastSent >= interval then
					lastSent = now
					attackRemote:FireServer(target)
					if targetKind == "Monster" then
						MonsterController.noteHit(target :: BasePart)
					end
					PoseController.predictSwing("Monster")
					Audio.play("Swing", nil, 0.8)
				end
			else
				local interval = if hasToolFor(targetKind) then G.ToolInterval else G.HandInterval
				if now - lastSent >= interval then
					lastSent = now
					gatherRemote:FireServer(target)
					PoseController.predictSwing(targetKind)
				end
			end
		end
	end)
end

return GatherController
