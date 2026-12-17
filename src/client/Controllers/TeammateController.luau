--!strict
-- TeammateController: everything that helps a group survive together.
--
--   * Party members get a name and health bar over their heads, visible
--     through trees, and a compact list on the left of the screen.
--   * Anyone who is DOWNED gets a red marker everyone can see, with their
--     bleed-out timer, so they can be found and revived.
--   * When you are downed: a red overlay, your timer, and buttons to patch
--     yourself up (needs a Bandage) or give up.
--   * Pings: G / D-pad up / PING marks a spot for your party for 8 seconds.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)

local UI = require(script.Parent.Parent.UI)
local InventoryClient = require(script.Parent.InventoryClient)

local MP = Config.Multiplayer
local C = UI.Colors
local TeammateController = {}

local player = Players.LocalPlayer

local gui: ScreenGui
local partyList: Frame
local downOverlay: Frame
local downTimer: TextLabel
local patchButton: TextButton
local downedRemote: RemoteEvent
local pingRemote: RemoteEvent

type Tag = { billboard: BillboardGui, name: TextLabel, fill: Frame, status: TextLabel }
local tags: { [Player]: Tag } = {}

type Ping = { part: Part, label: TextLabel, untilT: number, name: string }
local pings: { Ping } = {}

local function myParty(): string
	local id = player:GetAttribute("PartyId")
	return if typeof(id) == "string" then id else ""
end

local function isTeammate(other: Player): boolean
	local mine = myParty()
	return mine ~= "" and other:GetAttribute("PartyId") == mine
end

local function humanoidOf(p: Player): Humanoid?
	local character = p.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function timeLeft(p: Player): number
	local at = p:GetAttribute("BleedOutAt")
	if typeof(at) ~= "number" then
		return 0
	end
	return math.max(0, at - Workspace:GetServerTimeNow())
end

------------------------------------------------------------------------------
-- Overhead tags
------------------------------------------------------------------------------

local function makeTag(): Tag
	local billboard = UI.make("BillboardGui", {
		Name = "TeammateTag",
		Size = UDim2.fromOffset(170, 60),
		StudsOffsetWorldSpace = Vector3.new(0, 4, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		MaxDistance = 600,
		ResetOnSpawn = false,
	})
	local name = UI.label({
		Size = UDim2.new(1, 0, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		FontFace = UI.Fonts.bold,
		TextSize = 13,
		TextStrokeTransparency = 0.4,
		Parent = billboard,
	})
	local track = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 33),
		Size = UDim2.fromOffset(80, 5),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Parent = billboard,
	})
	local fill = UI.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.good,
		BorderSizePixel = 0,
		Parent = track,
	})
	local status = UI.label({
		Position = UDim2.fromOffset(0, 40),
		Size = UDim2.new(1, 0, 0, 16),
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = UI.Fonts.bold,
		TextSize = 12,
		TextColor3 = C.bad,
		TextStrokeTransparency = 0.4,
		Parent = billboard,
	})
	return { billboard = billboard, name = name, fill = fill, status = status }
end

local function updateTags(myRoot: BasePart?)
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		local character = other.Character
		local head = character and character:FindFirstChild("Head") :: BasePart?
		local humanoid = humanoidOf(other)
		local downed = other:GetAttribute("Downed") == true
		local mate = isTeammate(other)
		local show = head ~= nil and humanoid ~= nil and humanoid.Health > 0 and (mate or downed)
		local tag = tags[other]
		if not show then
			if tag then
				tag.billboard.Enabled = false
			end
			continue
		end
		if not tag then
			tag = makeTag()
			tags[other] = tag
		end
		local t = tag :: Tag
		local h = humanoid :: Humanoid
		t.billboard.Adornee = head :: BasePart
		t.billboard.Parent = gui
		t.billboard.Enabled = true
		local distance = if myRoot and head then math.floor((myRoot.Position - head.Position).Magnitude) else 0
		local level = other:GetAttribute("Level")
		local title = other:GetAttribute("Title")
		local prefix = if typeof(level) == "number" then "Lv " .. level .. "  " else ""
		local suffix = if typeof(title) == "string" and title ~= "" then "\n" .. title else ""
		t.name.Text = string.format("%s%s  ·  %dm%s", prefix, other.DisplayName, distance, suffix)
		t.name.TextColor3 = if mate then Color3.fromRGB(150, 210, 255) else C.text
		t.fill.Size = UDim2.fromScale(math.clamp(h.Health / math.max(1, h.MaxHealth), 0, 1), 1)
		t.fill.BackgroundColor3 = if downed then C.bad else C.good
		if downed then
			local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
			t.status.Text = string.format("DOWNED %ds  ·  %s", math.ceil(timeLeft(other)), if touch then "hold to revive" else "hold E to revive")
		else
			t.status.Text = ""
		end
	end
end

------------------------------------------------------------------------------
-- Party list (left side)
------------------------------------------------------------------------------

local function updatePartyList()
	UI.clear(partyList)
	local mine = myParty()
	if mine == "" then
		partyList.Visible = false
		return
	end
	partyList.Visible = true
	UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4), Parent = partyList })
	local order = 0
	for _, other in Players:GetPlayers() do
		if other == player or other:GetAttribute("PartyId") ~= mine then
			continue
		end
		order += 1
		local humanoid = humanoidOf(other)
		local fraction = if humanoid then math.clamp(humanoid.Health / math.max(1, humanoid.MaxHealth), 0, 1) else 0
		local downed = other:GetAttribute("Downed") == true
		local dead = not humanoid or humanoid.Health <= 0
		local row = UI.make("Frame", {
			Size = UDim2.fromOffset(180, 30),
			BackgroundColor3 = C.panel,
			BackgroundTransparency = 0.35,
			LayoutOrder = order,
			Parent = partyList,
		}, { UI.corner(6) })
		UI.label({
			Position = UDim2.fromOffset(8, 2),
			Size = UDim2.new(1, -16, 0, 14),
			Text = other.DisplayName .. (if dead then "  (fallen)" elseif downed then "  DOWNED" else ""),
			TextColor3 = if downed or dead then C.bad else C.text,
			TextSize = 12,
			FontFace = UI.Fonts.bold,
			Parent = row,
		})
		local track = UI.make("Frame", {
			Position = UDim2.fromOffset(8, 19),
			Size = UDim2.new(1, -16, 0, 5),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			Parent = row,
		})
		UI.make("Frame", {
			Size = UDim2.fromScale(fraction, 1),
			BackgroundColor3 = if downed then C.bad else C.good,
			BorderSizePixel = 0,
			Parent = track,
		})
	end
	if order == 0 then
		partyList.Visible = false
	end
end

------------------------------------------------------------------------------
-- Being downed
------------------------------------------------------------------------------

local function updateDowned()
	local downed = player:GetAttribute("Downed") == true
	downOverlay.Visible = downed
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	-- You can't revive yourself with your own prompt: hide it locally.
	local prompt = root and root:FindFirstChild("Revive")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = false
	end
	if not downed then
		return
	end
	local left = timeLeft(player)
	downTimer.Text = string.format("Bleeding out in %d s. Call for help.", math.ceil(left))
	local since = MP.BleedOutSeconds - left
	local bandages = InventoryClient.count("Bandage")
	if bandages <= 0 then
		patchButton.Text = "Patch up (needs a Bandage)"
		patchButton.AutoButtonColor = false
		patchButton.TextTransparency = 0.5
	elseif since < MP.SelfReviveAfterSeconds then
		patchButton.Text = string.format("Patch up in %d s", math.ceil(MP.SelfReviveAfterSeconds - since))
		patchButton.TextTransparency = 0.5
	else
		patchButton.Text = string.format("Patch up (Bandage, %d left)", bandages)
		patchButton.AutoButtonColor = true
		patchButton.TextTransparency = 0
	end
end

local wasDowned = false
local function onDownedChanged()
	local downed = player:GetAttribute("Downed") == true
	local humanoid = humanoidOf(player)
	if wasDowned and not downed and humanoid and humanoid.Health > 0 then
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
	wasDowned = downed
	updateDowned()
end

------------------------------------------------------------------------------
-- Pings
------------------------------------------------------------------------------

local function aimRay(): Ray?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local usesMouse = UserInputService.MouseEnabled and UserInputService.KeyboardEnabled and not UserInputService.GamepadEnabled
	local point = if usesMouse then UserInputService:GetMouseLocation() else camera.ViewportSize / 2
	return camera:ViewportPointToRay(point.X, point.Y)
end

local function sendPing()
	local ray = aimRay()
	if not ray then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * MP.PingRange, params)
	if hit then
		pingRemote:FireServer(hit.Position)
	end
end

local function showPing(payload: any)
	if typeof(payload) ~= "table" or typeof(payload.position) ~= "Vector3" then
		return
	end
	local from = Players:GetPlayerByUserId(tonumber(payload.from) or 0)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Position = payload.position + Vector3.new(0, 2, 0)
	part.Parent = Workspace.CurrentCamera
	local billboard = UI.make("BillboardGui", {
		Size = UDim2.fromOffset(150, 40),
		AlwaysOnTop = true,
		LightInfluence = 0,
		Adornee = part,
		Parent = gui,
	})
	UI.label({
		Size = UDim2.new(1, 0, 0, 20),
		Text = "▼",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.accent,
		TextSize = 20,
		FontFace = UI.Fonts.bold,
		TextStrokeTransparency = 0.3,
		Parent = billboard,
	})
	local label = UI.label({
		Position = UDim2.fromOffset(0, 20),
		Size = UDim2.new(1, 0, 0, 16),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = C.accent,
		TextSize = 12,
		FontFace = UI.Fonts.bold,
		TextStrokeTransparency = 0.3,
		Parent = billboard,
	})
	billboard.Parent = part -- destroyed with the part
	table.insert(pings, {
		part = part,
		label = label,
		untilT = os.clock() + MP.PingSeconds,
		name = if from then from.DisplayName else "?",
	})
end

local function updatePings(myRoot: BasePart?)
	local now = os.clock()
	for i = #pings, 1, -1 do
		local p = pings[i]
		if now >= p.untilT then
			p.part:Destroy()
			table.remove(pings, i)
		else
			local d = if myRoot then math.floor((myRoot.Position - p.part.Position).Magnitude) else 0
			p.label.Text = string.format("%s  ·  %dm", p.name, d)
		end
	end
end

------------------------------------------------------------------------------

local function build()
	gui = UI.make("ScreenGui", {
		Name = "Teammates",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 4,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(gui)

	partyList = UI.make("Frame", {
		Name = "PartyList",
		Position = UDim2.fromOffset(18, 80),
		Size = UDim2.fromOffset(180, 200),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})

	downOverlay = UI.make("Frame", {
		Name = "Downed",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(90, 0, 0),
		BackgroundTransparency = 0.6,
		Visible = false,
		ZIndex = 10,
		Parent = gui,
	})
	UI.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.36),
		Size = UDim2.fromOffset(600, 50),
		Text = "YOU'RE DOWN",
		FontFace = UI.Fonts.title,
		TextSize = 40,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.5,
		ZIndex = 11,
		Parent = downOverlay,
	})
	downTimer = UI.label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.44),
		Size = UDim2.fromOffset(600, 24),
		Text = "",
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 11,
		Parent = downOverlay,
	})
	patchButton = UI.button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(0.5, -6, 0.52, 0),
		Size = UDim2.fromOffset(250, 44),
		Text = "Patch up",
		ZIndex = 11,
		Parent = downOverlay,
	})
	patchButton.Activated:Connect(function()
		downedRemote:FireServer("selfrevive")
	end)
	local giveUp = UI.button({
		Position = UDim2.new(0.5, 6, 0.52, 0),
		Size = UDim2.fromOffset(160, 44),
		Text = "Give up",
		BackgroundColor3 = Color3.fromRGB(70, 25, 25),
		ZIndex = 11,
		Parent = downOverlay,
	})
	local confirmUntil = 0
	giveUp.Activated:Connect(function()
		-- Two presses, so a stray tap doesn't throw a life away.
		if os.clock() < confirmUntil then
			downedRemote:FireServer("giveup")
		else
			confirmUntil = os.clock() + 3
			giveUp.Text = "Sure? Press again"
			task.delay(3, function()
				giveUp.Text = "Give up"
			end)
		end
	end)
end

function TeammateController.init()
	downedRemote = Remotes.get("DownedAction")
	pingRemote = Remotes.get("Ping")
	build()
	Remotes.get("PingShow").OnClientEvent:Connect(showPing)
end

function TeammateController.start()
	player:GetAttributeChangedSignal("Downed"):Connect(onDownedChanged)
	player:GetAttributeChangedSignal("PartyId"):Connect(updatePartyList)

	ContextActionService:BindAction("Ping", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			sendPing()
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.G, Enum.KeyCode.DPadUp)
	ContextActionService:SetTitle("Ping", "PING")
	ContextActionService:SetPosition("Ping", UDim2.new(1, -330, 1, -150))

	-- Keyboard: H patches you up while downed (gamepads select the button).
	ContextActionService:BindAction("PatchUp", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and player:GetAttribute("Downed") == true then
			downedRemote:FireServer("selfrevive")
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.H)

	Players.PlayerRemoving:Connect(function(other)
		local tag = tags[other]
		if tag then
			tag.billboard:Destroy()
			tags[other] = nil
		end
		task.defer(updatePartyList)
	end)

	local accum = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accum += dt
		if accum < 0.2 then
			return
		end
		accum = 0
		local character = player.Character
		local myRoot = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		updateTags(myRoot)
		updatePartyList()
		updateDowned()
		updatePings(myRoot)
	end)
	onDownedChanged()
end

return TeammateController
