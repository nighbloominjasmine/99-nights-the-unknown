--!strict
-- EndingController: the dawn of day 100, as you see it.
--
-- Everything here is drawn from what the server publishes (EndingService):
--   EvacPhase, EvacZone, EvacLandAt, EvacDepartAt (Workspace attributes),
--   Rescued (player attribute) and the RunEnd result.
-- So every player sees the same helicopter in the same place at the same
-- moment, and nothing here can change who gets out.
--
--   * the radio call, a marker over the landing pad and a countdown
--   * the rescue helicopter (built here from parts), flying in, landing,
--     waiting with its rotors turning, and leaving
--   * if you got on: the camera follows it away
--   * the result screen: rescued or left behind, and what you did this run

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Audio = require(script.Parent.Parent.Audio)
local UI = require(script.Parent.Parent.UI)

local C = UI.Colors
local EndingController = {}

local player = Players.LocalPlayer

local FROM = Vector3.new(0.6, 0, -0.8).Unit -- it comes in from here
local AWAY = Vector3.new(-0.9, 0, 0.44).Unit -- and leaves this way
local APPROACH = 16 -- seconds from first sight to touchdown
local DESCEND = 5 -- the last part of that: straight down onto the pad
local LIFT = 4
local FLY_AWAY = 16

------------------------------------------------------------------------------
-- The helicopter
------------------------------------------------------------------------------

type Piece = { part: BasePart, offset: CFrame }
type Heli = {
	model: Model,
	pieces: { Piece },
	blades: { BasePart },
	tailBlades: { BasePart },
	body: BasePart,
	strobe: PointLight,
	rotor: number,
	loop: Audio.Loop?,
	dust: ParticleEmitter,
	dustPart: BasePart,
}

local heli: Heli? = nil

local OLIVE = Color3.fromRGB(62, 72, 52)
local DARK = Color3.fromRGB(28, 30, 30)

local function piece(h: Heli, props: { [string]: any }): BasePart
	local p = Instance.new("Part")
	p.Name = props.name or "Part"
	p.Shape = props.shape or Enum.PartType.Block
	p.Size = props.size
	p.Color = props.color or OLIVE
	p.Material = props.mat or Enum.Material.Metal
	p.Transparency = props.transparency or 0
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = props.shadow ~= false
	p.Parent = h.model
	if not props.moving then
		table.insert(h.pieces, { part = p, offset = props.cf })
	end
	return p
end

local function sideText(part: BasePart, face: Enum.NormalId)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 1
	gui.Parent = part
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = "RESCUE 1"
	text.TextScaled = true
	text.FontFace = UI.Fonts.bold
	text.TextColor3 = Color3.fromRGB(235, 235, 225)
	text.Parent = gui
end

local function buildHeli(): Heli
	local model = Instance.new("Model")
	model.Name = "RescueHelicopter"
	local h: Heli = {
		model = model,
		pieces = {},
		blades = {},
		tailBlades = {},
		body = nil :: any,
		strobe = nil :: any,
		rotor = 0,
		loop = nil,
		dust = nil :: any,
		dustPart = nil :: any,
	}
	local vertical = CFrame.Angles(0, 0, math.rad(90))
	local alongZ = CFrame.Angles(0, math.rad(90), 0)
	-- Origin: the bottom of the skids, centre; the nose points to -Z.
	h.body = piece(h, { name = "Cabin", size = Vector3.new(6, 5.5, 10), cf = CFrame.new(0, 4.2, 0) })
	piece(h, { name = "Nose", shape = Enum.PartType.Ball, size = Vector3.new(6, 5.5, 6), cf = CFrame.new(0, 4.2, -5) })
	piece(h, {
		name = "Windscreen",
		shape = Enum.PartType.Ball,
		size = Vector3.new(5.3, 3.6, 4.6),
		cf = CFrame.new(0, 5, -6.3),
		color = Color3.fromRGB(110, 150, 170),
		mat = Enum.Material.Glass,
		transparency = 0.35,
		shadow = false,
	})
	piece(h, { name = "Rear", shape = Enum.PartType.Ball, size = Vector3.new(5.6, 5, 6), cf = CFrame.new(0, 4.3, 4.5) })
	piece(h, { name = "Boom", shape = Enum.PartType.Cylinder, size = Vector3.new(16, 1.6, 1.6), cf = CFrame.new(0, 5.2, 13) * alongZ })
	piece(h, { name = "Fin", size = Vector3.new(0.4, 4, 2.6), cf = CFrame.new(0, 6.8, 20.6) })
	piece(h, { name = "Stabiliser", size = Vector3.new(5, 0.3, 1.4), cf = CFrame.new(0, 5.4, 19) })
	piece(h, { name = "Engine", size = Vector3.new(3.6, 1.6, 5), cf = CFrame.new(0, 7.4, 1), color = DARK })
	piece(h, { name = "Mast", shape = Enum.PartType.Cylinder, size = Vector3.new(1.4, 0.8, 0.8), cf = CFrame.new(0, 8.6, -0.5) * vertical, color = DARK })
	piece(h, { name = "Hub", shape = Enum.PartType.Cylinder, size = Vector3.new(0.6, 1.8, 1.8), cf = CFrame.new(0, 9.3, -0.5) * vertical, color = DARK })
	-- The open side doors.
	piece(h, { name = "Door", size = Vector3.new(0.1, 3.8, 3.6), cf = CFrame.new(3.02, 4, 0.6), color = Color3.fromRGB(8, 8, 8), mat = Enum.Material.SmoothPlastic })
	piece(h, { name = "Door", size = Vector3.new(0.1, 3.8, 3.6), cf = CFrame.new(-3.02, 4, 0.6), color = Color3.fromRGB(8, 8, 8), mat = Enum.Material.SmoothPlastic })
	local stripeR = piece(h, { name = "Stripe", size = Vector3.new(0.08, 1, 4.2), cf = CFrame.new(3.04, 5.6, -3.2), color = Color3.fromRGB(150, 30, 30), mat = Enum.Material.SmoothPlastic })
	sideText(stripeR, Enum.NormalId.Right)
	local stripeL = piece(h, { name = "Stripe", size = Vector3.new(0.08, 1, 4.2), cf = CFrame.new(-3.04, 5.6, -3.2), color = Color3.fromRGB(150, 30, 30), mat = Enum.Material.SmoothPlastic })
	sideText(stripeL, Enum.NormalId.Left)
	-- Skids
	for _, x in { -2.9, 2.9 } do
		piece(h, { name = "Skid", shape = Enum.PartType.Cylinder, size = Vector3.new(11, 0.45, 0.45), cf = CFrame.new(x, 0.22, -0.5) * alongZ, color = DARK })
		for _, z in { -3, 2.4 } do
			piece(h, { name = "Strut", size = Vector3.new(0.3, 2.4, 0.3), cf = CFrame.new(x * 0.92, 1.4, z), color = DARK })
		end
	end
	-- Lights: navigation red/green, a white strobe on the fin, a searchlight.
	local function navLight(pos: Vector3, color: Color3): BasePart
		local p = piece(h, { name = "NavLight", shape = Enum.PartType.Ball, size = Vector3.new(0.4, 0.4, 0.4), cf = CFrame.new(pos), color = color, mat = Enum.Material.Neon, shadow = false })
		local l = Instance.new("PointLight")
		l.Color = color
		l.Range = 8
		l.Brightness = 2
		l.Parent = p
		return p
	end
	navLight(Vector3.new(-3.1, 4.2, -2.2), Color3.fromRGB(255, 50, 40))
	navLight(Vector3.new(3.1, 4.2, -2.2), Color3.fromRGB(60, 255, 90))
	local strobePart = navLight(Vector3.new(0, 8.9, 21.2), Color3.fromRGB(255, 255, 255))
	h.strobe = strobePart:FindFirstChildOfClass("PointLight") :: PointLight
	local lamp = piece(h, { name = "Searchlight", shape = Enum.PartType.Ball, size = Vector3.new(0.9, 0.9, 0.9), cf = CFrame.new(0, 1.6, -5.2), color = Color3.fromRGB(255, 250, 220), mat = Enum.Material.Neon, shadow = false })
	local beam = Instance.new("SpotLight")
	beam.Face = Enum.NormalId.Bottom
	beam.Angle = 40
	beam.Range = 90
	beam.Brightness = 5
	beam.Color = Color3.fromRGB(255, 248, 225)
	beam.Shadows = true
	beam.Parent = lamp
	-- Rotors (moved every frame).
	for _ = 1, 4 do
		table.insert(h.blades, piece(h, { name = "Blade", size = Vector3.new(13.5, 0.15, 1.1), color = DARK, moving = true }))
	end
	for _ = 1, 2 do
		table.insert(h.tailBlades, piece(h, { name = "TailBlade", size = Vector3.new(0.15, 3.8, 0.4), color = DARK, moving = true }))
	end
	-- Downwash: dust kicked up off the pad when it's low.
	local dustPart = Instance.new("Part")
	dustPart.Name = "Downwash"
	dustPart.Size = Vector3.new(24, 0.2, 24)
	dustPart.Transparency = 1
	dustPart.Anchored = true
	dustPart.CanCollide = false
	dustPart.CanQuery = false
	dustPart.CanTouch = false
	dustPart.Parent = model
	local dust = Instance.new("ParticleEmitter")
	dust.Color = ColorSequence.new(Color3.fromRGB(170, 160, 140))
	dust.Transparency = NumberSequence.new(0.55, 1)
	dust.Size = NumberSequence.new(1.5, 5)
	dust.Lifetime = NumberRange.new(1, 2)
	dust.Speed = NumberRange.new(10, 18)
	dust.SpreadAngle = Vector2.new(80, 10)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Rate = 0
	dust.Parent = dustPart
	h.dust = dust
	h.dustPart = dustPart
	model.Parent = Workspace
	return h
end

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function yawTo(dir: Vector3): CFrame
	return CFrame.lookAt(Vector3.zero, Vector3.new(dir.X, 0, dir.Z))
end

-- Where the helicopter is at server time `t` (nil: not in the sky).
local function pathAt(t: number, pad: Vector3, landAt: number, departAt: number, departed: boolean): CFrame?
	local inYaw = yawTo(-FROM)
	if t < landAt - APPROACH then
		return nil
	end
	if t < landAt - DESCEND then
		local a = (t - (landAt - APPROACH)) / (APPROACH - DESCEND)
		local from = pad + FROM * 520 + Vector3.new(0, 150, 0)
		local hover = pad + Vector3.new(0, 26, 0)
		local p = from:Lerp(hover, smooth(a))
		local pitch = math.rad(-12) * (1 - smooth((a - 0.6) / 0.4))
		return CFrame.new(p) * inYaw * CFrame.Angles(pitch, 0, 0)
	end
	if not departed or t < departAt then
		local a = smooth((t - (landAt - DESCEND)) / DESCEND)
		local y = 26 * (1 - a)
		local bob = if a >= 1 then math.sin(t * 2) * 0.04 else 0
		return CFrame.new(pad + Vector3.new(0, y + bob, 0)) * inYaw
	end
	local outYaw = yawTo(AWAY)
	if t < departAt + LIFT then
		local a = smooth((t - departAt) / LIFT)
		local yaw = inYaw:Lerp(outYaw, a)
		return CFrame.new(pad + Vector3.new(0, 30 * a, 0)) * yaw
	end
	local a = (t - departAt - LIFT) / FLY_AWAY
	if a > 1 then
		return nil
	end
	local start = pad + Vector3.new(0, 30, 0)
	local far = pad + AWAY * 760 + Vector3.new(0, 230, 0)
	local p = start:Lerp(far, a * a)
	return CFrame.new(p) * outYaw * CFrame.Angles(math.rad(-14) * smooth(a * 4), 0, 0)
end

local awaySoundPlayed = false

local function updateHeli(dt: number)
	local phase = Workspace:GetAttribute("EvacPhase")
	local pad = Workspace:GetAttribute("EvacZone")
	local landAt = Workspace:GetAttribute("EvacLandAt")
	local departAt = Workspace:GetAttribute("EvacDepartAt")
	if phase == nil or phase == "" or typeof(pad) ~= "Vector3" or typeof(landAt) ~= "number" or typeof(departAt) ~= "number" then
		return
	end
	local t = Workspace:GetServerTimeNow()
	local cf = pathAt(t, pad, landAt, departAt, phase == "Departed")
	local h = heli
	if not cf then
		if h and t > landAt then
			-- Gone over the trees.
			if h.loop then
				h.loop:stop()
			end
			h.model:Destroy()
			heli = nil
		end
		return
	end
	if not h then
		h = buildHeli()
		heli = h
		h.loop = Audio.loop("HelicopterLoop", h.body)
	end
	local hh = h :: Heli
	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	for _, pc in hh.pieces do
		table.insert(parts, pc.part)
		table.insert(cframes, cf * pc.offset)
	end
	hh.rotor += dt * 22
	local hub = cf * CFrame.new(0, 9.4, -0.5)
	for i, blade in hh.blades do
		table.insert(parts, blade)
		table.insert(cframes, hub * CFrame.Angles(0, hh.rotor + (i - 1) * math.pi / 2, 0) * CFrame.new(6.9, 0, 0))
	end
	local tailHub = cf * CFrame.new(0.55, 6.8, 21)
	for i, blade in hh.tailBlades do
		table.insert(parts, blade)
		table.insert(cframes, tailHub * CFrame.Angles(hh.rotor * 1.6 + (i - 1) * math.pi, 0, 0) * CFrame.new(0, 1.7, 0))
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	hh.strobe.Enabled = (t % 1.2) < 0.08
	-- Dust off the pad, the lower the stronger.
	local height = cf.Position.Y - pad.Y
	hh.dustPart.CFrame = CFrame.new(pad + Vector3.new(0, 0.6, 0))
	hh.dust.Rate = if height < 40 then 80 * (1 - height / 40) else 0
	-- Louder as it comes in; it's never quiet near a helicopter.
	if hh.loop then
		local fadeIn = math.clamp((t - (landAt - APPROACH)) / 6, 0, 1)
		hh.loop:setVolume(fadeIn)
	end
	if phase == "Departed" and not awaySoundPlayed and t > departAt + LIFT - 1 then
		awaySoundPlayed = true
		Audio.play("HelicopterAway", hh.body)
	end
end

------------------------------------------------------------------------------
-- Objective, marker, the rescued
------------------------------------------------------------------------------

local gui: ScreenGui
local objective: TextLabel
local marker: BillboardGui?
local markerText: TextLabel?

local function rootOf(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function clock(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function ensureMarker(pad: Vector3)
	if marker then
		return
	end
	local anchor = Instance.new("Part")
	anchor.Name = "EvacMarker"
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CFrame = CFrame.new(pad + Vector3.new(0, 14, 0))
	anchor.Parent = Workspace
	local b = Instance.new("BillboardGui")
	b.Size = UDim2.fromOffset(220, 54)
	b.AlwaysOnTop = true
	b.LightInfluence = 0
	b.MaxDistance = 5000
	b.Parent = anchor
	local t = UI.label({
		Size = UDim2.fromScale(1, 1),
		Text = "▼ LANDING PAD",
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = UI.Fonts.bold,
		TextSize = 16,
		TextColor3 = Color3.fromRGB(255, 120, 100),
		TextStrokeTransparency = 0.3,
		Parent = b,
	})
	marker = b
	markerText = t
end

local function updateObjective()
	local phase = Workspace:GetAttribute("EvacPhase")
	local pad = Workspace:GetAttribute("EvacZone")
	if (phase ~= "Radio" and phase ~= "Landing") or typeof(pad) ~= "Vector3" or player:GetAttribute("Rescued") == true then
		objective.Visible = false
		if marker then
			(marker.Parent :: Instance):Destroy()
			marker = nil
			markerText = nil
		end
		return
	end
	ensureMarker(pad)
	local root = rootOf()
	local distance = if root then math.floor(Vector3.new(root.Position.X - pad.X, 0, root.Position.Z - pad.Z).Magnitude) else 0
	local now = Workspace:GetServerTimeNow()
	local text
	if phase == "Radio" then
		local landAt = (Workspace:GetAttribute("EvacLandAt") or now) :: number
		text = string.format("GET TO THE LANDING PAD  ·  %dm  ·  it lands in %s", distance, clock(landAt - now))
	else
		local departAt = (Workspace:GetAttribute("EvacDepartAt") or now) :: number
		text = string.format("GET ON BOARD  ·  %dm  ·  it leaves in %s", distance, clock(departAt - now))
	end
	objective.Text = text
	objective.Visible = true
	local inside = distance <= 28
	objective.TextColor3 = if inside then C.good else Color3.fromRGB(255, 200, 150)
	if markerText then
		markerText.Text = if inside then "▼ STAY HERE" else string.format("▼ LANDING PAD  %dm", distance)
	end
end

-- Those aboard vanish from the pad (locally, for everyone).
local function hideRescued()
	for _, other in Players:GetPlayers() do
		if other:GetAttribute("Rescued") == true and other.Character then
			for _, d in other.Character:GetDescendants() do
				if d:IsA("BasePart") or d:IsA("Decal") then
					d.LocalTransparencyModifier = 1
				elseif d:IsA("BillboardGui") then
					d.Enabled = false
				end
			end
		end
	end
end

------------------------------------------------------------------------------
-- Following it away, and the result screen
------------------------------------------------------------------------------

local following = false

local function followHeli()
	local camera = Workspace.CurrentCamera
	if following or not camera then
		return
	end
	following = true
	camera.CameraType = Enum.CameraType.Scriptable
	local start = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local h = heli
		if not following or not h then
			connection:Disconnect()
			return
		end
		local body = h.body.CFrame
		local e = os.clock() - start
		-- From beside the open door, drifting back as it climbs away.
		local eye = body * CFrame.new(10 + e * 1.5, 3 + e * 0.6, 8 + e * 2)
		camera.CFrame = CFrame.lookAt(eye.Position, body.Position + Vector3.new(0, 2, 0))
	end)
end

local function stopFollowing()
	following = false
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
end

local STAT_ROWS = {
	{ "NightsSurvived", "Nights survived" },
	{ "Kills", "Monsters killed" },
	{ "Revives", "Teammates revived" },
	{ "ItemsCrafted", "Items crafted" },
	{ "StructuresBuilt", "Things built" },
	{ "CratesSearched", "Crates searched" },
	{ "PagesFound", "Diary pages found" },
	{ "PlacesFound", "Places discovered" },
	{ "XP", "XP earned" },
}

local function showResult(payload: any)
	if typeof(payload) ~= "table" then
		return
	end
	local escaped = payload.escaped == true
	local stats = if typeof(payload.stats) == "table" then payload.stats else {}
	local crew = if typeof(payload.crew) == "table" then payload.crew else {}

	local screen = UI.make("Frame", {
		Name = "Result",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = if escaped then Color3.fromRGB(20, 16, 12) else Color3.fromRGB(8, 4, 6),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = gui,
	})
	TweenService:Create(screen, TweenInfo.new(2.5), { BackgroundTransparency = 0.05 }):Play()

	local panel = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 520),
		BackgroundTransparency = 1,
		Parent = screen,
	})
	UI.autoScale(panel) -- smaller on phones, so it all fits
	local title = UI.label({
		Size = UDim2.new(1, 0, 0, 60),
		Text = if escaped then "RESCUED" else "LEFT BEHIND",
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = UI.Fonts.title,
		TextSize = 46,
		TextColor3 = if escaped then Color3.fromRGB(255, 210, 150) else Color3.fromRGB(200, 60, 60),
		TextTransparency = 1,
		Parent = panel,
	})
	local subtitle = UI.label({
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.new(1, 0, 0, 44),
		Text = if escaped
			then "Dawn, day 100. The trees get smaller below you. Nobody on board says a word."
			else "The sound of the rotors fades. Then the voices start again. One of them is yours.",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		TextColor3 = C.dim,
		TextTransparency = 1,
		Parent = panel,
	})
	local list = UI.make("Frame", {
		Position = UDim2.fromOffset(60, 120),
		Size = UDim2.new(1, -120, 0, #STAT_ROWS * 26),
		BackgroundTransparency = 1,
		Parent = panel,
	}, { UI.make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }) })
	local rows: { TextLabel } = {}
	for i, row in STAT_ROWS do
		local value = stats[row[1]]
		local line = UI.make("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = i, Parent = list })
		local name = UI.label({ Size = UDim2.new(0.7, 0, 1, 0), Text = row[2], TextTransparency = 1, Parent = line })
		local amount = UI.label({
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0.3, 0, 1, 0),
			Text = tostring(if typeof(value) == "number" then math.floor(value) else 0),
			TextXAlignment = Enum.TextXAlignment.Right,
			FontFace = UI.Fonts.bold,
			TextTransparency = 1,
			Parent = line,
		})
		table.insert(rows, name)
		table.insert(rows, amount)
	end
	local crewNames = {}
	for _, n in crew do
		if typeof(n) == "string" then
			table.insert(crewNames, n)
		end
	end
	local crewLabel = UI.label({
		Position = UDim2.fromOffset(0, 130 + #STAT_ROWS * 26),
		Size = UDim2.new(1, 0, 0, 40),
		Text = if #crewNames > 0 then "Made it out: " .. table.concat(crewNames, ", ") else "Nobody made it out.",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		TextColor3 = C.accent,
		TextTransparency = 1,
		Parent = panel,
	})

	local buttons = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 0),
		Size = UDim2.fromOffset(440, 40),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = panel,
	})
	-- Left behind: back to the lobby, or stay in the forest.
	-- Rescued: aboard, so the run is over for you: back to the lobby. Without
	-- a lobby (Studio), Close gives the camera back.
	local lobbyShown = Workspace:GetAttribute("LobbyAvailable") == true
	local showStay = not escaped or not lobbyShown
	local lobby = UI.button({
		AnchorPoint = if showStay then Vector2.new(0, 0) else Vector2.new(0.5, 0),
		Position = if showStay then UDim2.fromScale(0, 0) else UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(210, 40),
		Text = "Return to lobby",
		BackgroundColor3 = C.accent,
		TextColor3 = Color3.new(0, 0, 0),
		Visible = lobbyShown,
		Parent = buttons,
	})
	lobby.Activated:Connect(function()
		Remotes.get("ReturnToLobby"):FireServer()
	end)
	local stay = UI.button({
		AnchorPoint = if lobbyShown then Vector2.new(1, 0) else Vector2.new(0.5, 0),
		Position = if lobbyShown then UDim2.fromScale(1, 0) else UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(210, 40),
		Text = if escaped then "Close" else "Stay in the forest",
		BackgroundColor3 = C.panelLight,
		Visible = showStay,
		Parent = buttons,
	})
	stay.Activated:Connect(function()
		screen:Destroy()
		stopFollowing()
	end)

	-- Reveal it line by line.
	task.spawn(function()
		task.wait(2)
		TweenService:Create(title, TweenInfo.new(1.2), { TextTransparency = 0 }):Play()
		task.wait(1)
		TweenService:Create(subtitle, TweenInfo.new(1.2), { TextTransparency = 0 }):Play()
		task.wait(1)
		for _, r in rows do
			TweenService:Create(r, TweenInfo.new(0.4), { TextTransparency = 0 }):Play()
			task.wait(0.08)
		end
		task.wait(0.5)
		TweenService:Create(crewLabel, TweenInfo.new(1), { TextTransparency = 0 }):Play()
		task.wait(1)
		buttons.Visible = true
	end)
end

------------------------------------------------------------------------------

local function onPhase()
	local phase = Workspace:GetAttribute("EvacPhase")
	local pad = Workspace:GetAttribute("EvacZone")
	if phase == "Radio" then
		Audio.play("RadioCall")
		if typeof(pad) == "Vector3" then
			Audio.play("Flare", pad + Vector3.new(9, 1, 9))
		end
	elseif phase == "Departed" and player:GetAttribute("Rescued") == true then
		followHeli()
	end
end

function EndingController.init()
	gui = UI.make("ScreenGui", {
		Name = "Ending",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 25,
		Parent = player:WaitForChild("PlayerGui"),
	})
	objective = UI.label({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 92),
		Size = UDim2.fromOffset(560, 26),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		FontFace = UI.Fonts.bold,
		TextSize = 15,
		TextStrokeTransparency = 0.4,
		Visible = false,
		Parent = gui,
	})
end

function EndingController.start()
	Workspace:GetAttributeChangedSignal("EvacPhase"):Connect(onPhase)
	Remotes.get("RunEnd").OnClientEvent:Connect(showResult)
	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		updateHeli(dt)
		acc += dt
		if acc >= 0.25 then
			acc = 0
			updateObjective()
			hideRescued()
		end
	end)
end

return EndingController
