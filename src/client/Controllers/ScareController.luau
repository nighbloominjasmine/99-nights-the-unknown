--!strict
-- ScareController: small scares in the dark. They can't hurt you and the
-- server knows nothing about them; they're here so the forest never feels
-- safe. Only at night, only away from camp, and at most one every minute
-- or two:
--   * something rustles in the bushes right behind you, and stops when you
--     turn round
--   * a voice from the trees whispers your name ("never follow the voices")
--   * two eyes shine at the edge of your light, and blink out when you look
--   * your flashlight dies for a moment
--
-- Sanity (the MIND bar, decided by the server) makes it worse. Below 60 the
-- scares come more often; below 35 the forest starts to lie to you:
--   * a monster stands at the edge of your vision and is gone when you look
--   * a choir of whispers right at your ear
--   * a teammate "goes down" (they didn't)
-- Below 15 it follows you everywhere, even into camp and into daylight, and
-- the screen drains of colour and breathes.
--
-- THE VOICES (night event): voices come more often, and when the server's
-- lure light picks you, you hear it calling in a teammate's voice.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Sanity = require(Shared.Sanity)

local Audio = require(script.Parent.Parent.Audio)
local MonsterModels = require(script.Parent.Parent.MonsterModels)
local UI = require(script.Parent.Parent.UI)
local HUDController = require(script.Parent.HUDController)
local MonsterController = require(script.Parent.MonsterController)

local ScareController = {}

local player = Players.LocalPlayer

local GAP = { 70, 160 } -- seconds between scares
local CAMP_SAFE_RADIUS = 55

local nextAt = os.clock() + 90
local busy = false
local last = ""
local subtitle: TextLabel
local mindFx: ColorCorrectionEffect
local mindBlur: BlurEffect
local edges: { Frame } = {}
local shown = 1 -- smoothed sanity, 0..1, for the screen effect

local function sanity(): number
	local v = player:GetAttribute("Sanity")
	return if typeof(v) == "number" then v else 100
end

local function rootOf(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root
	end
	return nil
end

local function flatLook(): Vector3
	local camera = Workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else Vector3.zAxis
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
end

local function lookingAt(pos: Vector3, dot: number): boolean
	local camera = Workspace.CurrentCamera
	if not camera then
		return false
	end
	local to = pos - camera.CFrame.Position
	return to.Magnitude > 0.1 and camera.CFrame.LookVector:Dot(to.Unit) > dot
end

local function allowed(): boolean
	if player:GetAttribute("Downed") == true then
		return false
	end
	local root = rootOf()
	if not root then
		return false
	end
	-- A breaking mind hears things everywhere, fire or no fire.
	if Sanity.stage(sanity()) == "breaking" then
		return true
	end
	if Workspace:GetAttribute("Phase") ~= "Night" then
		return false
	end
	local center = Workspace:GetAttribute("CampCenter")
	if typeof(center) == "Vector3" then
		local d = Vector3.new(root.Position.X - center.X, 0, root.Position.Z - center.Z).Magnitude
		if d < CAMP_SAFE_RADIUS then
			return false
		end
	end
	return true
end

local function say(text: string, hold: number)
	subtitle.Text = text
	subtitle.TextTransparency = 1
	TweenService:Create(subtitle, TweenInfo.new(0.6), { TextTransparency = 0.25 }):Play()
	task.delay(hold, function()
		if subtitle.Text == text then
			TweenService:Create(subtitle, TweenInfo.new(1.2), { TextTransparency = 1 }):Play()
		end
	end)
end

------------------------------------------------------------------------------
-- The scares
------------------------------------------------------------------------------

local function rustleBehind()
	for i = 1, 4 do
		local root = rootOf()
		if not root then
			return
		end
		local back = -flatLook()
		local side = Vector3.new(-back.Z, 0, back.X) * (math.random() - 0.5) * 4
		local pos = root.Position + back * (6 + i * 0.5) + side
		if lookingAt(pos, 0.3) then
			-- You turned round. Nothing there. Something further off, maybe.
			if math.random() < 0.5 then
				task.wait(0.8)
				Audio.play("Berries", pos + back * 18, 0.7)
			end
			return
		end
		Audio.play(if i % 2 == 0 then "Fibre" else "Berries", pos, 1.1)
		task.wait(0.55 + math.random() * 0.25)
	end
end

local function voice()
	local root = rootOf()
	if not root then
		return
	end
	-- From the side or behind, never where you're already looking.
	local look = flatLook()
	local angle = math.rad(math.random(80, 280))
	local dir = Vector3.new(look.X * math.cos(angle) - look.Z * math.sin(angle), 0, look.X * math.sin(angle) + look.Z * math.cos(angle))
	local pos = root.Position + dir * 35 + Vector3.new(0, 3, 0)
	Audio.play("MimicWhisper", pos, 0.9)
	local name = player.DisplayName
	say("…" .. name .. "…", 2.2)
	task.wait(2.6)
	local lines = { "…over here…", "…help me…", "…it's safe here…", "…why did you leave me…" }
	say(lines[math.random(1, #lines)], 2.4)
end

local function eyes()
	local root = rootOf()
	if not root then
		return
	end
	local look = flatLook()
	local angle = math.rad(math.random(-25, 25))
	local dir = Vector3.new(look.X * math.cos(angle) - look.Z * math.sin(angle), 0, look.X * math.sin(angle) + look.Z * math.cos(angle))
	local base = root.Position + dir * math.random(45, 65)
	-- Stand them on whatever is below (terrain or a hill).
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(base + Vector3.new(0, 60, 0), Vector3.new(0, -140, 0), params)
	local ground = if hit then hit.Position else base
	local height = math.random(40, 90) / 10
	local facing = CFrame.lookAt(ground + Vector3.new(0, height, 0), root.Position + Vector3.new(0, height, 0))
	local folder = Instance.new("Folder")
	folder.Name = "TheEyes"
	for _, x in { -0.35, 0.35 } do
		local e = Instance.new("Part")
		e.Shape = Enum.PartType.Ball
		e.Size = Vector3.new(0.22, 0.22, 0.22)
		e.Anchored = true
		e.CanCollide = false
		e.CanQuery = false
		e.CanTouch = false
		e.Material = Enum.Material.Neon
		e.Color = Color3.fromRGB(255, 236, 200)
		e.CFrame = facing * CFrame.new(x, 0, 0)
		local glow = Instance.new("BillboardGui")
		glow.Size = UDim2.fromScale(1.4, 1.4)
		glow.LightInfluence = 0
		glow.MaxDistance = 200
		glow.Parent = e
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Size = UDim2.fromScale(0.45, 0.45)
		dot.BackgroundColor3 = Color3.fromRGB(255, 236, 200)
		dot.BackgroundTransparency = 0.2
		dot.Parent = glow
		UI.corner(99).Parent = dot
		e.Parent = folder
	end
	folder.Parent = Workspace
	local center = facing.Position
	local stare = 0
	local started = os.clock()
	while os.clock() - started < 8 do
		local dt = task.wait(0.05)
		if lookingAt(center, 0.985) then
			stare += dt
			if stare > 0.5 then
				break
			end
		end
	end
	-- A blink, then gone.
	for _, e in folder:GetChildren() do
		(e :: BasePart).Transparency = 1
	end
	task.wait(0.15)
	for _, e in folder:GetChildren() do
		(e :: BasePart).Transparency = 0
	end
	task.wait(0.12)
	folder:Destroy()
	if math.random() < 0.45 then
		Audio.play("CrawlerSkitter", center, 0.8)
	end
end

local function flashlightOn(): boolean
	local head = player.Character and player.Character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("FlashlightAttachment")
	local light = attachment and attachment:FindFirstChild("Flashlight")
	return light ~= nil and light:IsA("SpotLight") and light.Enabled
end

local function lightsOut()
	if not flashlightOn() then
		rustleBehind() -- nothing to switch off; something moves instead
		return
	end
	Audio.play("FlashlightClick")
	MonsterController.blackout(1.6)
	task.wait(1.0)
	if math.random() < 0.6 then
		Audio.play("WatcherBreath", nil, 0.35)
	end
end

local function rotateFlat(v: Vector3, angle: number): Vector3
	return Vector3.new(v.X * math.cos(angle) - v.Z * math.sin(angle), 0, v.X * math.sin(angle) + v.Z * math.cos(angle))
end

local function groundAt(pos: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(pos + Vector3.new(0, 60, 0), Vector3.new(0, -140, 0), params)
	return if hit then hit.Position else pos
end

-- Something stands at the edge of your vision. Look at it and it's gone.
local function phantom()
	local root = rootOf()
	if not root then
		return
	end
	local kinds = { "Watcher", "Watcher", "Mimic", "Crawler" }
	local kind = kinds[math.random(1, #kinds)]
	local side = if math.random() < 0.5 then -1 else 1
	local dir = rotateFlat(flatLook(), math.rad(side * math.random(38, 62)))
	local ground = groundAt(root.Position + dir * math.random(36, 56))
	local cf = CFrame.lookAt(ground, Vector3.new(root.Position.X, ground.Y, root.Position.Z))

	local rig = MonsterModels.build(kind, 1)
	for _, d in rig.model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	rig.model.Name = "Hallucination"
	rig.model.Parent = Workspace
	rig.useBulk = true
	local head = cf.Position + Vector3.new(0, 4 * rig.scale, 0)
	local started = os.clock()
	local stare = 0
	while os.clock() - started < 9 do
		local dt = task.wait()
		local camera = Workspace.CurrentCamera
		local me = rootOf()
		if not camera or not me or not rig.model.Parent then
			break
		end
		MonsterModels.animate(rig, cf, "Watch", 0, 0, "", dt, os.clock(), camera.CFrame.Position)
		if lookingAt(head, 0.975) then
			stare += dt
			if stare > 0.3 then
				break
			end
		end
		if (me.Position - cf.Position).Magnitude < 22 then
			break
		end
	end
	rig.model:Destroy()
	if math.random() < 0.5 then
		Audio.play("Whispers", head, 0.5)
	end
end

local WHISPERS = {
	"…ninety-nine…",
	"…keep the fire…",
	"…we were like you…",
	"…three times and it has you…",
	"…don't answer…",
	"…he's still out here…",
	"…let us in…",
}

-- A choir at your ear, from no direction at all.
local function whispers()
	Audio.play("Whispers", nil, 0.8)
	for _ = 1, 2 do
		say(WHISPERS[math.random(1, #WHISPERS)], 1.8)
		task.wait(2.4)
	end
end

-- A teammate "goes down". They didn't.
local function falseAlarm()
	local others: { Player } = {}
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("Downed") ~= true then
			table.insert(others, other)
		end
	end
	if #others == 0 then
		HUDController.toast("Something is moving inside the camp.", "danger")
		task.wait(3)
		say("…no it isn't…", 2)
		return
	end
	local who = others[math.random(1, #others)]
	HUDController.toast(
		string.format("%s is down! Reach them within %d seconds.", who.DisplayName, Config.Multiplayer.BleedOutSeconds),
		"danger"
	)
	task.wait(4)
	say("…no they aren't…", 2.2)
end

local SCARES: { [string]: () -> () } = {
	rustle = rustleBehind,
	voice = voice,
	eyes = eyes,
	lights = lightsOut,
	phantom = phantom,
	whispers = whispers,
	falseAlarm = falseAlarm,
}
local NAMES = { "rustle", "voice", "eyes", "lights" }
local UNEASY_NAMES = { "rustle", "voice", "eyes", "lights", "phantom", "whispers" }
local BREAKING_NAMES = { "voice", "eyes", "phantom", "phantom", "whispers", "falseAlarm" }

local VOICES_NIGHT = { "voice", "voice", "whispers", "rustle", "phantom", "voice" }

local function run()
	local stage = Sanity.stage(sanity())
	local pool = if stage == "breaking" then BREAKING_NAMES elseif stage == "shaken" then UNEASY_NAMES else NAMES
	if Workspace:GetAttribute("ActiveEvent") == "THE_VOICES" and stage ~= "breaking" then
		pool = VOICES_NIGHT
	end
	-- Away from the dark (camp, daylight) only the mind-made scares make sense.
	if Workspace:GetAttribute("Phase") ~= "Night" then
		pool = { "phantom", "whispers", "falseAlarm" }
	end
	local pick = last
	for _ = 1, 8 do
		pick = pool[math.random(1, #pool)]
		if pick ~= last then
			break
		end
	end
	last = pick
	busy = true
	local ok, err = pcall(SCARES[pick])
	if not ok then
		warn("[ScareController] " .. pick .. ": " .. tostring(err))
	end
	busy = false
end

-- Low sanity drains the colour out of the world and makes the edges breathe.
local function updateMind(dt: number)
	local target = math.clamp((sanity() - 10) / 50, 0, 1)
	shown += (target - shown) * math.min(1, dt * 1.5)
	local k = 1 - shown -- 0 steady .. 1 breaking
	local breath = (math.sin(os.clock() * 2.2) + 1) / 2
	mindFx.Saturation = -0.75 * k
	mindFx.Contrast = 0.18 * k
	mindFx.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(226, 214, 255), k)
	mindBlur.Size = if k > 0.8 then (k - 0.8) * 5 * (1 + breath * 2) else 0
	local edge = if k < 0.25 then 1 else 1 - (k - 0.25) * (0.55 + 0.25 * breath)
	for _, e in edges do
		e.BackgroundTransparency = math.clamp(edge, 0.2, 1)
	end
end

function ScareController.init()
	local gui = UI.make("ScreenGui", {
		Name = "Voices",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		Parent = player:WaitForChild("PlayerGui"),
	})
	subtitle = UI.label({
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -170),
		Size = UDim2.fromOffset(600, 30),
		Text = "",
		TextSize = 20,
		FontFace = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Regular, Enum.FontStyle.Italic),
		TextColor3 = Color3.fromRGB(196, 186, 210),
		TextTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = gui,
	})

	-- The mind effect: its own colour correction, blur and edge shadow, so it
	-- never fights the atmosphere's.
	mindFx = Instance.new("ColorCorrectionEffect")
	mindFx.Name = "MindFX"
	mindFx.Parent = Lighting
	mindBlur = Instance.new("BlurEffect")
	mindBlur.Name = "MindBlur"
	mindBlur.Size = 0
	mindBlur.Parent = Lighting
	-- Under the HUD (which has the default order 0), so the bars stay readable.
	local mindGui = UI.make("ScreenGui", {
		Name = "Mind",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = -1,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local shade = Color3.fromRGB(16, 4, 22)
	for _, spec in {
		{ UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.22), 90 },
		{ UDim2.fromScale(0, 0.78), UDim2.fromScale(1, 0.22), -90 },
		{ UDim2.fromScale(0, 0), UDim2.fromScale(0.18, 1), 0 },
		{ UDim2.fromScale(0.82, 0), UDim2.fromScale(0.18, 1), 180 },
	} do
		local e = UI.make("Frame", {
			Position = spec[1],
			Size = spec[2],
			BackgroundColor3 = shade,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = mindGui,
		}, {
			UI.make("UIGradient", {
				Rotation = spec[3],
				Transparency = NumberSequence.new(0, 1),
			}),
		})
		table.insert(edges, e)
	end
end

-- THE VOICES: the server's lure light has picked you. It calls.
local LURE_LINES = {
	"…over here…",
	"…this way, quick…",
	"…I found something, come and look…",
	"…hurry, before it comes back…",
	"…why are you just standing there…",
	"…it's safe here, I promise…",
}

local function watchLure(wisp: Instance)
	if not wisp:IsA("BasePart") then
		return
	end
	wisp:GetAttributeChangedSignal("Fading"):Connect(function()
		if wisp:GetAttribute("Fading") == true then
			TweenService:Create(wisp, TweenInfo.new(1.2), { Transparency = 1 }):Play()
		end
	end)
	if wisp:GetAttribute("TargetUserId") ~= player.UserId then
		return -- everyone sees it; only the one it wants hears it
	end
	task.spawn(function()
		local first = true
		while wisp.Parent and wisp:GetAttribute("Fading") ~= true do
			local voices: { Player } = {}
			for _, other in Players:GetPlayers() do
				if other ~= player then
					table.insert(voices, other)
				end
			end
			local line = LURE_LINES[math.random(1, #LURE_LINES)]
			if first then
				line = "…" .. player.DisplayName .. "…"
				first = false
			end
			local whose = if #voices > 0 then voices[math.random(1, #voices)].DisplayName .. "'s voice" else "your own voice"
			Audio.play("Whispers", wisp, 0.75)
			say(line .. "   (" .. whose .. ")", 2.6)
			task.wait(math.random(6, 10))
		end
	end)
end

function ScareController.start()
	CollectionService:GetInstanceAddedSignal("LureWisp"):Connect(watchLure)
	for _, wisp in CollectionService:GetTagged("LureWisp") do
		watchLure(wisp)
	end
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		updateMind(dt)
		acc += dt
		if acc < 0.5 then
			return
		end
		acc = 0
		local now = os.clock()
		if busy or now < nextAt then
			return
		end
		if not allowed() then
			-- Try again soon, but don't fire the moment you step out of camp.
			nextAt = math.max(nextAt, now + 8)
			return
		end
		-- The less sane you are, the closer together they come.
		local scale = 0.3 + 0.7 * math.clamp(sanity() / 60, 0, 1)
		if Workspace:GetAttribute("ActiveEvent") == "THE_VOICES" then
			scale *= 0.6
		end
		nextAt = now + math.random(GAP[1], GAP[2]) * scale
		task.spawn(run)
	end)
end

return ScareController
