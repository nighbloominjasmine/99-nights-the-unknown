--!strict
-- BuildController: placement mode. Shows a translucent ghost of the structure
-- (built by the same shared builder the server uses), green where it looks
-- placeable and red where it doesn't. The server re-checks everything.
--
--   PC:      mouse to aim, click to place, R to rotate, Q to cancel
--   Gamepad: walk to aim, R2 to place, R1 to rotate, B to cancel
--   Touch:   walk to aim, PLACE / ROTATE / CANCEL buttons

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Buildables = require(Shared.Buildables)
local Remotes = require(Shared.Remotes)

local UI = require(script.Parent.Parent.UI)
local InventoryClient = require(script.Parent.InventoryClient)

local BuildController = {}

local player = Players.LocalPlayer
local placeRemote: RemoteEvent
local active: Buildables.Buildable? = nil
local ghost: Model? = nil
local ghostHighlight: Highlight
local yaw = 0
local currentPos: Vector3? = nil
local currentValid = false
local renderConn: RBXScriptConnection? = nil
local hintGui: ScreenGui
local hint: TextLabel

local GOOD = Color3.fromRGB(110, 230, 120)
local BAD = Color3.fromRGB(240, 80, 70)
local PRIORITY = Enum.ContextActionPriority.High.Value

local function usesMouse(): boolean
	return UserInputService.MouseEnabled and not UserInputService.TouchEnabled
		and UserInputService:GetLastInputType() ~= Enum.UserInputType.Gamepad1
end

local function aimPoint(root: BasePart): Vector3?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	params.IgnoreWater = false
	local camera = Workspace.CurrentCamera
	if usesMouse() and camera then
		local mouse = UserInputService:GetMouseLocation()
		local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * 140, params)
		return hit and hit.Position
	end
	-- Touch / gamepad: a spot in front of the character.
	local ahead = root.Position + root.CFrame.LookVector * 10
	local hit = Workspace:Raycast(ahead + Vector3.new(0, 30, 0), Vector3.new(0, -80, 0), params)
	return hit and hit.Position
end

local function insideZone(pos: Vector3): boolean
	local center = Workspace:GetAttribute("CampCenter")
	local radius = Workspace:GetAttribute("BuildZoneRadius")
	if typeof(center) ~= "Vector3" or typeof(radius) ~= "number" then
		return true
	end
	return Vector3.new(pos.X - center.X, 0, pos.Z - center.Z).Magnitude <= radius
end

local function blocked(def: Buildables.Buildable, pivot: CFrame): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { Workspace.Terrain, ghost :: Instance }
	local size = def.footprint - Vector3.new(0.6, 0.8, 0.6)
	for _, hit in Workspace:GetPartBoundsInBox(pivot * CFrame.new(0, 0.4, 0), size, params) do
		if hit.CanCollide or hit.Parent and hit.Parent:FindFirstChildOfClass("Humanoid") then
			return true
		end
	end
	return false
end

local function update()
	local def = active
	local model = ghost
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not def or not model or not root then
		return
	end
	local point = aimPoint(root)
	if not point then
		currentPos = nil
		currentValid = false
		ghostHighlight.FillColor = BAD
		return
	end
	local snapped = Vector3.new(math.round(point.X), point.Y, math.round(point.Z))
	local pivot = Buildables.pivotFor(def, snapped, yaw)
	model:PivotTo(pivot)
	currentPos = snapped
	local reason: string? = nil
	if not insideZone(snapped) then
		reason = "Outside the camp zone"
	elseif (root.Position - snapped).Magnitude > 60 then
		reason = "Too far away"
	elseif blocked(def, pivot) then
		reason = "Something is in the way"
	elseif not InventoryClient.canAfford(def.cost) then
		reason = "Not enough materials"
	end
	currentValid = reason == nil
	ghostHighlight.FillColor = if currentValid then GOOD else BAD
	ghostHighlight.OutlineColor = ghostHighlight.FillColor
	local controls = if usesMouse()
		then "Click place  ·  R rotate  ·  Q cancel"
		elseif UserInputService.TouchEnabled then "PLACE  ·  ROTATE  ·  CANCEL"
		else "R2 place  ·  R1 rotate  ·  B cancel"
	hint.Text = string.format("%s   %s\n%s", def.name, if reason then "· " .. reason else "· Ready", controls)
	hint.TextColor3 = if currentValid then Color3.fromRGB(220, 240, 220) else Color3.fromRGB(255, 190, 180)
end

function BuildController.stop()
	active = nil
	InventoryClient.building = false
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
	ghostHighlight.Adornee = nil
	if renderConn then
		renderConn:Disconnect()
		renderConn = nil
	end
	hint.Visible = false
	for _, name in { "BuildPlace", "BuildRotate", "BuildCancel" } do
		ContextActionService:UnbindAction(name)
	end
end

local function tryPlace()
	local def = active
	if not def or not currentPos then
		return
	end
	if not currentValid then
		return
	end
	placeRemote:FireServer(def.id, currentPos, yaw)
	-- Keep building walls and fences in a row if you can still afford one;
	-- the next snapshot from the server tells us.
	task.delay(0.35, function()
		if active == def and not InventoryClient.canAfford(def.cost) then
			BuildController.stop()
		end
	end)
end

function BuildController.begin(id: string)
	BuildController.stop()
	local def = Buildables.byId[id]
	local model = def and Buildables.make(id, true)
	if not def or not model then
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			if d.Name ~= "Footprint" then
				d.Transparency = math.max(d.Transparency, 0.45)
			end
		end
	end
	model.Parent = Workspace
	active = def
	ghost = model
	InventoryClient.building = true
	ghostHighlight.Adornee = model
	hint.Visible = true

	ContextActionService:BindActionAtPriority("BuildPlace", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			tryPlace()
		end
		return Enum.ContextActionResult.Sink
	end, true, PRIORITY, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
	ContextActionService:BindActionAtPriority("BuildRotate", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			yaw = (yaw + math.rad(45)) % (math.pi * 2)
		end
		return Enum.ContextActionResult.Sink
	end, true, PRIORITY, Enum.KeyCode.R, Enum.KeyCode.ButtonR1)
	ContextActionService:BindActionAtPriority("BuildCancel", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			BuildController.stop()
		end
		return Enum.ContextActionResult.Sink
	end, true, PRIORITY, Enum.KeyCode.Q, Enum.KeyCode.ButtonB)
	ContextActionService:SetTitle("BuildPlace", "PLACE")
	ContextActionService:SetTitle("BuildRotate", "ROTATE")
	ContextActionService:SetTitle("BuildCancel", "CANCEL")
	ContextActionService:SetPosition("BuildPlace", UDim2.new(1, -170, 1, -230))
	ContextActionService:SetPosition("BuildRotate", UDim2.new(1, -95, 1, -290))
	ContextActionService:SetPosition("BuildCancel", UDim2.new(1, -245, 1, -290))

	renderConn = RunService.RenderStepped:Connect(update)
end

function BuildController.init()
	placeRemote = Remotes.get("PlaceStructure")
	ghostHighlight = Instance.new("Highlight")
	ghostHighlight.FillTransparency = 0.6
	ghostHighlight.OutlineTransparency = 0.2
	ghostHighlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	ghostHighlight.Parent = Workspace

	hintGui = UI.make("ScreenGui", {
		Name = "BuildHint",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(hintGui)
	hint = UI.label({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -100),
		Size = UDim2.fromOffset(520, 50),
		BackgroundColor3 = UI.Colors.panel,
		BackgroundTransparency = 0.3,
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = UI.Fonts.bold,
		TextSize = 15,
		Visible = false,
		Parent = hintGui,
	})
	UI.corner(8).Parent = hint
end

function BuildController.start()
	-- Dying cancels placement.
	player.CharacterAdded:Connect(function()
		BuildController.stop()
	end)
end

return BuildController
