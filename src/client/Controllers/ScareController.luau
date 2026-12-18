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

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Audio = require(script.Parent.Parent.Audio)
local UI = require(script.Parent.Parent.UI)
local MonsterController = require(script.Parent.MonsterController)

local ScareController = {}

local player = Players.LocalPlayer

local GAP = { 70, 160 } -- seconds between scares
local CAMP_SAFE_RADIUS = 55

local nextAt = os.clock() + 90
local busy = false
local last = ""
local subtitle: TextLabel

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
	if Workspace:GetAttribute("Phase") ~= "Night" or player:GetAttribute("Downed") == true then
		return false
	end
	local root = rootOf()
	local center = Workspace:GetAttribute("CampCenter")
	if not root then
		return false
	end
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

local SCARES: { [string]: () -> () } = {
	rustle = rustleBehind,
	voice = voice,
	eyes = eyes,
	lights = lightsOut,
}
local NAMES = { "rustle", "voice", "eyes", "lights" }

local function run()
	local pick = last
	while pick == last do
		pick = NAMES[math.random(1, #NAMES)]
	end
	last = pick
	busy = true
	local ok, err = pcall(SCARES[pick])
	if not ok then
		warn("[ScareController] " .. pick .. ": " .. tostring(err))
	end
	busy = false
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
end

function ScareController.start()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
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
		nextAt = now + math.random(GAP[1], GAP[2])
		task.spawn(run)
	end)
end

return ScareController
