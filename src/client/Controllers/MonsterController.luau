--!strict
-- MonsterController: turns the server's invisible monster roots
-- (Workspace.Monsters) into something to be afraid of.
--
-- The server owns position, health and every decision. This controller only
-- builds each monster's model locally (MonsterModels), glides it toward the
-- root (which the server moves at 10 Hz), animates it, telegraphs attacks,
-- and adds fear: camera shake, a cold colour grade and a heartbeat when
-- something is hunting *you*. It also shows a health bar for the King, and
-- for any monster you are fighting, and voices each monster (breathing,
-- skittering, whispers, screams on spotting you, the King's footsteps).
--
-- Horror on top of that (all client-side and cosmetic):
--   * a jumpscare when a monster hits you or a Mimic unmasks right next to
--     you: its face fills the screen for a moment, screaming (can be turned
--     off in Settings > Comfort)
--   * a dark vignette that pulses with the heartbeat, and the view narrowing,
--     while something hunts you
--   * your flashlight flickers when something is close

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MonsterTypes = require(Shared.MonsterTypes)

local Audio = require(script.Parent.Parent.Audio)
local Effects = require(script.Parent.Parent.Effects)
local MonsterModels = require(script.Parent.Parent.MonsterModels)
local UI = require(script.Parent.Parent.UI)

local MonsterController = {}

local player = Players.LocalPlayer

type Visual = {
	root: BasePart,
	rig: MonsterModels.Rig,
	cf: CFrame,
	lastHealth: number,
	flashUntil: number,
	fade: number, -- 0 = solid, 1 = gone
	shown: number, -- the fade last written to the parts (-1 = never)
	animAccum: number, -- time since the rig was last posed
	baseTransparency: { [BasePart]: number },
	lastHitByMe: number,
	voice: Audio.Loop,
	state: string,
	revealed: boolean,
	nextShout: number,
	nextStep: number,
}

local visuals: { [BasePart]: Visual } = {}
local visualFolder: Folder
local grade: ColorCorrectionEffect
local heartbeat: Audio.Loop
local fear = 0
local bossNear = false

-- Comfort settings (SettingsController).
local jumpscaresOn = true
local reduceFlashing = false

-- Jumpscare: a monster's face in a full-screen ViewportFrame.
local SCARE_HOLD = 0.7
local SCARE_FADE = 0.3
local SCARE_COOLDOWN = 25
local scareGui: ScreenGui
local scareView: ViewportFrame
local scareCam: Camera
local scareFlash: Frame
local scareRig: MonsterModels.Rig? = nil
local scareStart = 0
local nextScare = 0

-- Fear vignette: four dark gradient edges.
local vignette: { Frame } = {}
local baseFov = 70

-- Flashlight flicker.
local flashLight: SpotLight? = nil
local flashBase = 3.2
local flickerUntil = 0
local nextFlicker = 0
local blackoutUntil = 0 -- ScareController: the flashlight "dies" for a moment
local nearestHunter = math.huge

local bossGui: ScreenGui
local bossFrame: Frame
local bossFill: Frame
local bossName: TextLabel

local ANIMATE_DISTANCE = 300
local LOD_NEAR = 140
local ATTACK_WINDUPS: { [string]: number } = { Slam = 1.4, Summon = 1.2, Charge = 0.8 }
local HUNTING: { [string]: boolean } = { Chase = true, Windup = true, Charge = true, Smash = false, Stalk = true }

-- Sound per kind: a constant voice, and a shout when it starts chasing.
local VOICE: { [string]: string } = { Watcher = "WatcherBreath", Crawler = "CrawlerSkitter", Mimic = "MimicWhisper" }
local SHOUT: { [string]: string } = { Watcher = "WatcherScream", Crawler = "CrawlerScreech", King = "KingRoar", Mimic = "MimicReveal" }
local SHOUT_COOLDOWN = 7
local KING_STEP_SECONDS = 0.9

local function attrNumber(inst: Instance, name: string, default: number): number
	local v = inst:GetAttribute(name)
	return if typeof(v) == "number" then v else default
end

local function attrString(inst: Instance, name: string, default: string): string
	local v = inst:GetAttribute(name)
	return if typeof(v) == "string" then v else default
end

-- Writes part transparency only when it visibly changed: a monster has a few
-- dozen parts, and rewriting all of them every frame for every monster adds up.
local function applyTransparency(v: Visual, hidden: boolean)
	local extra = if hidden then 1 else v.fade
	if extra < 0.005 then
		extra = 0
	elseif extra > 0.995 then
		extra = 1
	end
	if math.abs(extra - v.shown) < 0.01 then
		return
	end
	v.shown = extra
	MonsterModels.setGlows(v.rig, extra < 0.6)
	for part, base in v.baseTransparency do
		part.Transparency = base + (1 - base) * extra
	end
end

local function add(root: Instance)
	if not root:IsA("BasePart") or visuals[root] then
		return
	end
	local kind = attrString(root, "Kind", "Watcher")
	local rig = MonsterModels.build(kind, attrNumber(root, "Scale", 1))
	local base: { [BasePart]: number } = {}
	for _, d in rig.model:GetDescendants() do
		if d:IsA("BasePart") then
			base[d] = d.Transparency
		end
	end
	rig.model.Parent = visualFolder
	rig.useBulk = true
	local v: Visual = {
		root = root,
		rig = rig,
		cf = root.CFrame,
		lastHealth = attrNumber(root, "Health", 1),
		flashUntil = 0,
		fade = 1, -- fades in
		shown = -1,
		animAccum = 1, -- pose on the first frame
		baseTransparency = base,
		lastHitByMe = 0,
		voice = Audio.loop(VOICE[kind] or "", root),
		state = attrString(root, "State", "Wander"),
		revealed = root:GetAttribute("Revealed") ~= false,
		nextShout = 0,
		nextStep = 0,
	}
	visuals[root] = v
	applyTransparency(v, false)
end

local function removeVisual(root: Instance)
	local v = visuals[root :: BasePart]
	if v then
		v.voice:stop()
		v.rig.model:Destroy()
		visuals[root :: BasePart] = nil
	end
end

-- Called by GatherController when the local player swings at a monster, so
-- that monster's health bar appears.
function MonsterController.noteHit(root: BasePart)
	local v = visuals[root]
	if v then
		v.lastHitByMe = os.clock()
	end
end

-- For the music director: how hunted am I (0..1), and is the King close?
function MonsterController.threat(): (number, boolean)
	return fear, bossNear
end

function MonsterController.modelOf(root: BasePart): Model?
	local v = visuals[root]
	return if v then v.rig.model else nil
end

-- For attack targeting: every visible, living monster root.
function MonsterController.targets(): { BasePart }
	local list = {}
	for root, v in visuals do
		local state = attrString(root, "State", "")
		local hidden = root:GetAttribute("Revealed") == false
		if not hidden and state ~= "Dying" and state ~= "Leaving" and v.fade < 0.5 then
			table.insert(list, root)
		end
	end
	return list
end

local function windupProgress(root: BasePart, kind: string): number
	local at = attrNumber(root, "AttackAt", 0)
	if at <= 0 then
		return 0
	end
	local attackKind = attrString(root, "AttackKind", "")
	local def = MonsterTypes.byId[kind]
	local total = ATTACK_WINDUPS[attackKind] or (if def then def.windup else 0.6)
	local left = at - Workspace:GetServerTimeNow()
	if left < -0.25 then
		return 0
	end
	return math.clamp(1 - left / total, 0, 1)
end

local function buildBossBar()
	bossGui = UI.make("ScreenGui", {
		Name = "MonsterHealth",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 5,
		Parent = player:WaitForChild("PlayerGui"),
	})
	UI.autoScale(bossGui)
	bossFrame = UI.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 92),
		Size = UDim2.fromOffset(440, 34),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = bossGui,
	})
	bossName = UI.label({
		Size = UDim2.new(1, 0, 0, 18),
		Text = "",
		FontFace = UI.Fonts.title,
		TextSize = 16,
		TextColor3 = Color3.fromRGB(235, 200, 190),
		TextStrokeTransparency = 0.4,
		Parent = bossFrame,
	})
	local track = UI.make("Frame", {
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 10),
		BackgroundColor3 = Color3.fromRGB(20, 10, 10),
		BackgroundTransparency = 0.2,
		Parent = bossFrame,
	}, { UI.corner(5) })
	bossFill = UI.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(190, 40, 40),
		Parent = track,
	}, { UI.corner(5) })
end

local function updateBossBar(focus: Visual?)
	if not focus then
		bossFrame.Visible = false
		return
	end
	local root = focus.root
	local health = attrNumber(root, "Health", 0)
	local max = math.max(1, attrNumber(root, "MaxHealth", 1))
	bossName.Text = attrString(root, "DisplayName", "")
	bossFill.Size = UDim2.fromScale(math.clamp(health / max, 0, 1), 1)
	local stagger = attrString(root, "State", "") == "Stagger"
	bossFill.BackgroundColor3 = if stagger then Color3.fromRGB(240, 200, 90) else Color3.fromRGB(190, 40, 40)
	bossFrame.Visible = true
end

------------------------------------------------------------------------------
-- Horror: jumpscare, vignette, flicker
------------------------------------------------------------------------------

function MonsterController.setComfort(jumpscares: boolean, lessFlashing: boolean)
	jumpscaresOn = jumpscares
	reduceFlashing = lessFlashing
end

-- Your flashlight sputters out for `seconds`, then comes back. With
-- "reduce flashing" on it only dims, without the stutter.
function MonsterController.blackout(seconds: number)
	blackoutUntil = os.clock() + seconds
end

local function buildScare()
	scareGui = UI.make("ScreenGui", {
		Name = "Jumpscare",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 50,
		Enabled = false,
		Parent = player:WaitForChild("PlayerGui"),
	})
	scareView = UI.make("ViewportFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0,
		Ambient = Color3.fromRGB(70, 52, 52),
		LightColor = Color3.fromRGB(255, 110, 90),
		LightDirection = Vector3.new(-0.3, 1, 0.5), -- lit from below
		Parent = scareGui,
	})
	scareCam = Instance.new("Camera")
	scareCam.FieldOfView = 70
	scareCam.Parent = scareView
	scareView.CurrentCamera = scareCam
	scareFlash = UI.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(150, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = scareGui,
	})
end

local function jumpscare(kind: string)
	local now = os.clock()
	if not jumpscaresOn or now < nextScare or scareRig ~= nil then
		return
	end
	nextScare = now + SCARE_COOLDOWN
	local rig = MonsterModels.build(kind, 1)
	rig.model.Parent = scareView
	scareRig = rig
	scareStart = now
	scareView.ImageTransparency = 0
	scareView.BackgroundTransparency = 0
	scareFlash.BackgroundTransparency = if reduceFlashing then 0.85 else 0.35
	scareGui.Enabled = true
	Audio.play(SHOUT[kind] or "WatcherScream", nil, 1)
	Effects.shake(0.7, 0.45)
end

local function updateScare(dt: number, t: number)
	local rig = scareRig
	if not rig then
		return
	end
	local e = os.clock() - scareStart
	if e >= SCARE_HOLD + SCARE_FADE then
		rig.model:Destroy()
		scareRig = nil
		scareGui.Enabled = false
		return
	end
	MonsterModels.animate(rig, CFrame.identity, "Windup", 0, 1, "", dt, t, scareCam.CFrame.Position)
	local face = MonsterModels.faceCFrame(rig)
	local p = math.clamp(e / 0.3, 0, 1)
	local ease = 1 - (1 - p) ^ 3
	local dist = rig.faceSize * (2.8 - 1.9 * ease)
	local j = rig.faceSize * 0.05 * (1 - math.clamp(e / SCARE_HOLD, 0, 1) * 0.5)
	local jitter = Vector3.new((math.random() - 0.5) * j, (math.random() - 0.5) * j, 0)
	scareCam.CFrame = CFrame.lookAt(face.Position + face.LookVector * dist + jitter, face.Position)
	scareFlash.BackgroundTransparency = math.min(1, scareFlash.BackgroundTransparency + dt * 3)
	if e > SCARE_HOLD then
		local f = (e - SCARE_HOLD) / SCARE_FADE
		scareView.ImageTransparency = f
		scareView.BackgroundTransparency = f
	end
end

local function buildVignette()
	local gui = UI.make("ScreenGui", {
		Name = "FearVignette",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 2,
		Parent = player:WaitForChild("PlayerGui"),
	})
	-- The gradient's rotation puts its dark end against the screen edge.
	local edges: { { pos: UDim2, size: UDim2, rotation: number } } = {
		{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(1, 0.4), rotation = 90 },
		{ pos = UDim2.fromScale(0, 0.6), size = UDim2.fromScale(1, 0.4), rotation = -90 },
		{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(0.35, 1), rotation = 0 },
		{ pos = UDim2.fromScale(0.65, 0), size = UDim2.fromScale(0.35, 1), rotation = 180 },
	}
	for _, e in edges do
		local f = UI.make("Frame", {
			Position = e.pos,
			Size = e.size,
			BackgroundColor3 = Color3.fromRGB(10, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = gui,
		})
		local g = Instance.new("UIGradient")
		g.Rotation = e.rotation
		g.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.55, 0.75),
			NumberSequenceKeypoint.new(1, 1),
		})
		g.Parent = f
		table.insert(vignette, f)
	end
end

-- The local player's flashlight (SurvivalService puts it on the head).
local function findFlashlight(): SpotLight?
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	local attachment = head and head:FindFirstChild("FlashlightAttachment")
	local light = attachment and attachment:FindFirstChild("Flashlight")
	return if light and light:IsA("SpotLight") then light else nil
end

local function updateHorror(t: number)
	local now = os.clock()
	-- Vignette pulses with the heartbeat (which speeds up with fear).
	local beat = math.max(0, math.sin(t * math.pi * 2 * (1.1 + fear * 0.9))) ^ 6
	local strength = math.clamp(fear * (0.62 + beat * 0.25), 0, 0.9)
	for _, f in vignette do
		f.BackgroundTransparency = 1 - strength
	end
	local camera = Workspace.CurrentCamera
	if camera then
		camera.FieldOfView = baseFov - fear * 7
	end

	-- Flashlight flicker when something is close or hunting you.
	if not flashLight or not flashLight.Parent then
		flashLight = findFlashlight()
		if flashLight then
			flashBase = flashLight.Brightness
		end
	end
	local light = flashLight
	if not light then
		return
	end
	local danger = math.max(fear, math.clamp(1 - nearestHunter / 30, 0, 1))
	if now < blackoutUntil and light.Enabled then
		local left = blackoutUntil - now
		if reduceFlashing then
			light.Brightness = flashBase * 0.3
		elseif left < 0.35 then
			light.Brightness = flashBase * (if math.random() < 0.5 then 0.1 else 0.8) -- sputtering back
		else
			light.Brightness = 0
		end
	elseif danger > 0.35 and light.Enabled then
		if now >= nextFlicker then
			flickerUntil = now + 0.04 + math.random() * 0.1
			nextFlicker = now + (0.08 + math.random() * 0.7) * (1.3 - danger)
		end
		light.Brightness = if now < flickerUntil then flashBase * (0.05 + math.random() * 0.35) else flashBase
	elseif light.Brightness ~= flashBase then
		light.Brightness = flashBase
	end
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	flashLight = nil
	local last = humanoid.Health
	humanoid.HealthChanged:Connect(function(health: number)
		local lost = last - health
		last = health
		if lost < 2 then
			return
		end
		-- Hit by a monster? Find the one right next to me.
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end
		local best: Visual? = nil
		local bestDist = math.huge
		for monsterRoot, v in visuals do
			local reach = (if v.rig.kind == "King" then 32 else 14) * v.rig.scale
			local d = (monsterRoot.Position - root.Position).Magnitude
			local state = v.state
			if d < reach and d < bestDist and v.fade < 0.5 and state ~= "Dying" and state ~= "Leaving" and monsterRoot:GetAttribute("Revealed") ~= false then
				best, bestDist = v, d
			end
		end
		if best then
			jumpscare(best.rig.kind)
		end
	end)
end

local function step(dt: number)
	local camera = Workspace.CurrentCamera
	local character = player.Character
	local myRoot = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local myPos = if myRoot then myRoot.Position else (if camera then camera.CFrame.Position else Vector3.zero)
	local now = os.clock()
	local t = Workspace:GetServerTimeNow()
	local bloodMoon = Workspace:GetAttribute("ActiveEvent") == "BLOOD_MOON"
	local hunted = 0
	local focus: Visual? = nil
	local focusDist = math.huge
	local closest = math.huge

	for root, v in visuals do
		if not root.Parent then
			removeVisual(root)
			continue
		end
		local kind = v.rig.kind
		local state = attrString(root, "State", "Wander")
		local distance = (root.Position - myPos).Magnitude

		-- Glide toward the server position; snap if it jumped (spawn, charge).
		local target = root.CFrame
		if (target.Position - v.cf.Position).Magnitude > 40 then
			v.cf = target
		else
			v.cf = v.cf:Lerp(target, 1 - math.exp(-dt * 12))
		end

		-- Fade in on arrival; fade out when leaving.
		local leaving = state == "Leaving"
		local goal = if leaving then 1 else 0
		v.fade += (goal - v.fade) * math.min(1, dt * (if leaving then 1.6 else 2.5))
		local hidden = root:GetAttribute("Revealed") == false -- an unrevealed Mimic is only a voice
		-- Rigs are only posed within ANIMATE_DISTANCE, so beyond it they are
		-- hidden; otherwise an unposed rig would show at the world origin
		-- (the camp). It is lost in the fog at that range anyway.
		local far = distance >= ANIMATE_DISTANCE
		applyTransparency(v, hidden or far)

		-- Sound: state changes, the constant voice, the King's footsteps.
		local speed = attrNumber(root, "Speed", 0)
		if state ~= v.state then
			local was = v.state
			v.state = state
			if state == "Chase" and was ~= "Windup" and now >= v.nextShout and not hidden then
				v.nextShout = now + SHOUT_COOLDOWN
				Audio.play(SHOUT[kind] or "", root)
			elseif state == "Windup" then
				local attack = attrString(root, "AttackKind", "")
				Audio.play(if attack == "Slam" or attack == "Summon" then "KingRoar" else "Windup", root)
			elseif state == "Dying" then
				Audio.play("MonsterDeath", root.Position)
				Effects.burst("smoke", root.Position, nil, attrNumber(root, "Scale", 1))
			elseif state == "Leaving" then
				Effects.burst("smoke", root.Position, nil, attrNumber(root, "Scale", 1) * 0.7)
			end
		end
		if v.revealed == false and not hidden then
			Audio.play("MimicReveal", root)
			Effects.burst("smoke", root.Position, nil, 0.6)
			v.nextShout = now + SHOUT_COOLDOWN
			if distance < 20 then
				jumpscare("Mimic")
			end
		end
		v.revealed = not hidden
		local quiet = state == "Dying" or state == "Leaving"
		if kind == "Mimic" then
			v.voice:setVolume(if hidden and not quiet then 1 else 0)
		elseif kind == "Crawler" then
			v.voice:setVolume(if quiet then 0 else math.clamp(speed / 14, 0.15, 1))
			v.voice:setSpeed(0.85 + math.clamp(speed / 30, 0, 0.6))
		else
			v.voice:setVolume(if quiet then 0 else 1)
		end
		if kind == "King" and speed > 1 and not quiet and now >= v.nextStep then
			v.nextStep = now + KING_STEP_SECONDS * (if state == "Charge" then 0.55 else 1)
			Audio.play("KingStep", root.Position)
			if distance < 120 then
				Effects.shake(0.25 * (1 - distance / 120), 0.3)
			end
		end

		-- Hit flash.
		local health = attrNumber(root, "Health", 0)
		if health < v.lastHealth then
			v.flashUntil = now + 0.12
		end
		v.lastHealth = health

		local eyeColor = if now < v.flashUntil
			then Color3.new(1, 1, 1)
			elseif bloodMoon or state == "Chase" or state == "Windup" or state == "Charge" then Color3.fromRGB(255, 40, 30)
			elseif kind == "Watcher" then Color3.fromRGB(235, 240, 255)
			else Color3.fromRGB(255, 190, 90)
		MonsterModels.setEyeColor(v.rig, eyeColor)

		-- LOD: pose every frame up close, 30 times a second further out,
		-- not at all beyond ANIMATE_DISTANCE (it's lost in the fog there).
		v.animAccum += dt
		local interval = if distance < LOD_NEAR then 0 else 1 / 30
		if distance < ANIMATE_DISTANCE and not hidden and v.animAccum >= interval then
			local look = if camera then camera.CFrame.Position else nil
			MonsterModels.animate(v.rig, v.cf, state, attrNumber(root, "Speed", 0), windupProgress(root, kind), attrString(root, "AttackKind", ""), math.min(v.animAccum, 0.25), t, look)
			v.animAccum = 0
		end

		-- Is it after me?
		if root:GetAttribute("TargetUserId") == player.UserId and HUNTING[state] and not hidden then
			hunted = math.max(hunted, math.clamp(1 - distance / 70, 0, 1))
		end
		if not hidden and not quiet and distance < closest then
			closest = distance
		end

		-- Health bar: the King always (when near), otherwise what I'm fighting.
		local show = (kind == "King" and distance < 250) or (now - v.lastHitByMe < 6)
		if show and state ~= "Dying" and state ~= "Leaving" and distance < focusDist then
			focus, focusDist = v, distance
		end
	end

	updateBossBar(focus)
	bossNear = focus ~= nil and focus.rig.kind == "King"

	-- Fear rises fast and fades slowly.
	local rate = if hunted > fear then 3 else 0.6
	fear += (hunted - fear) * math.min(1, dt * rate)
	grade.Saturation = -0.45 * fear
	grade.Contrast = 0.15 * fear
	grade.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(200, 210, 255), fear * 0.6)
	if camera and fear > 0.15 and Effects.shakeEnabled then
		local shake = fear * 0.004
		camera.CFrame *= CFrame.Angles((math.noise(t * 7, 1) * shake), (math.noise(t * 7, 2) * shake), 0)
	end
	heartbeat:setVolume(if fear > 0.05 then fear else 0)
	heartbeat:setSpeed(0.9 + fear * 0.5)

	nearestHunter = closest
	updateHorror(t)
	updateScare(dt, t)
end

function MonsterController.init()
	visualFolder = Instance.new("Folder")
	visualFolder.Name = "MonsterVisuals"
	visualFolder.Parent = Workspace

	grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "FearGrade"
	grade.Parent = Lighting

	heartbeat = Audio.loop("Heartbeat")

	buildBossBar()
	buildScare()
	buildVignette()
	local camera = Workspace.CurrentCamera
	if camera then
		baseFov = camera.FieldOfView
	end
end

function MonsterController.start()
	task.spawn(function()
		local folder = Workspace:WaitForChild("Monsters")
		for _, child in folder:GetChildren() do
			add(child)
		end
		folder.ChildAdded:Connect(add)
		folder.ChildRemoved:Connect(removeVisual)
	end)
	RunService:BindToRenderStep("MonsterVisuals", Enum.RenderPriority.Camera.Value + 1, step)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

return MonsterController
