--!strict
-- FeedbackController: the small reactions that make the body feel present.
--
--   * Taking damage: a red edge flash, a hurt sound, a small camera kick.
--   * Low health: the screen edges pulse red; the pulse quickens near death.
--   * Cold: anyone near you whose Warmth is low breathes out visible puffs.
--   * Sounds for things the server tells you (toasts, achievements, level-ups,
--     teammate pings) and for your own flashlight.
--
-- Display only: it reads the Humanoid and replicated attributes.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Audio = require(script.Parent.Parent.Audio)
local Effects = require(script.Parent.Parent.Effects)
local UI = require(script.Parent.Parent.UI)

local FeedbackController = {}

local player = Players.LocalPlayer

local COLD_WARMTH = 40
local BREATH_RANGE = 80
local LOW_HEALTH = 0.35
local HURT_SOUND_GAP = 0.35

local edges: { Frame } = {}
local flash = 0 -- 0..1, decays
local pulse = 0 -- smoothed low-health strength
local reduceFlashing = false
local lastHurtSound = 0
local lastLevel: number? = nil

function FeedbackController.setReduceFlashing(on: boolean)
	reduceFlashing = on
end

-- Four gradient strips around the screen edge, opaque at the edge and clear
-- toward the middle. Built from plain frames so no image upload is needed.
local function buildEdges()
	local gui = UI.make("ScreenGui", {
		Name = "Feedback",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 2,
		Parent = player:WaitForChild("PlayerGui"),
	})
	local specs = {
		{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(1, 0.22), rot = 90 },
		{ pos = UDim2.fromScale(0, 0.78), size = UDim2.fromScale(1, 0.22), rot = -90 },
		{ pos = UDim2.fromScale(0, 0), size = UDim2.fromScale(0.16, 1), rot = 0 },
		{ pos = UDim2.fromScale(0.84, 0), size = UDim2.fromScale(0.16, 1), rot = 180 },
	}
	for _, spec in specs do
		local f = UI.make("Frame", {
			Position = spec.pos,
			Size = spec.size,
			BackgroundColor3 = Color3.fromRGB(150, 10, 10),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Active = false,
			Parent = gui,
		}, {
			UI.make("UIGradient", {
				Rotation = spec.rot,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(1, 1),
				}),
			}),
		})
		table.insert(edges, f)
	end
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	local last = humanoid.Health
	humanoid.HealthChanged:Connect(function(health: number)
		local lost = last - health
		last = health
		if lost < 1 or player:GetAttribute("Downed") == true then
			return
		end
		local k = math.clamp(lost / 40, 0.25, 1)
		flash = math.max(flash, k)
		Effects.shake(0.2 + 0.35 * k, 0.25)
		local now = os.clock()
		if now - lastHurtSound >= HURT_SOUND_GAP then
			lastHurtSound = now
			Audio.play("PlayerHurt", nil, 0.6 + 0.4 * k)
		end
	end)
end

local function breathe()
	local me = player.Character
	local myHead = me and me:FindFirstChild("Head") :: BasePart?
	for _, other in Players:GetPlayers() do
		local warmth = other:GetAttribute("Warmth")
		local character = other.Character
		local head = character and character:FindFirstChild("Head") :: BasePart?
		if typeof(warmth) == "number" and warmth < COLD_WARMTH and head then
			local near = myHead == nil or (head.Position - myHead.Position).Magnitude <= BREATH_RANGE
			if near then
				local look = head.CFrame.LookVector
				local strength = 0.6 + 0.6 * (1 - warmth / COLD_WARMTH)
				Effects.burst("breath", head.Position + look * 0.7 - Vector3.new(0, 0.2, 0), look, strength)
			end
		end
	end
end

function FeedbackController.init()
	buildEdges()
end

function FeedbackController.start()
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)

	-- Sounds for what the server announces.
	Remotes.get("Notify").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) ~= "table" or typeof(payload.text) ~= "string" then
			return
		end
		if string.sub(payload.text, 1, 12) == "Achievement:" then
			Audio.play("Achievement")
		else
			Audio.play("Notify")
		end
	end)
	Remotes.get("PingShow").OnClientEvent:Connect(function(payload: any)
		if typeof(payload) == "table" and typeof(payload.position) == "Vector3" then
			Audio.play("Ping")
		end
	end)

	-- Level-ups: compare against the last level we saw (not on first load).
	lastLevel = player:GetAttribute("Level") :: number?
	player:GetAttributeChangedSignal("Level"):Connect(function()
		local level = player:GetAttribute("Level")
		if typeof(level) ~= "number" then
			return
		end
		if lastLevel and level > lastLevel then
			Audio.play("LevelUp")
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				Effects.glow(root.Position, Color3.fromRGB(255, 210, 120))
			end
		end
		lastLevel = level
	end)

	player:GetAttributeChangedSignal("Flashlight"):Connect(function()
		Audio.play("Flashlight")
	end)

	local breathAccum = 0
	RunService.Heartbeat:Connect(function(dt: number)
		-- Edge colour: damage flash on top of the low-health pulse.
		flash = math.max(0, flash - dt * 2.2)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local low = 0
		if humanoid and humanoid.Health > 0 and humanoid.MaxHealth > 0 then
			local fraction = humanoid.Health / humanoid.MaxHealth
			if fraction < LOW_HEALTH then
				low = 1 - fraction / LOW_HEALTH
			end
		end
		pulse += (low - pulse) * math.min(1, dt * 3)
		local beat = 0
		if pulse > 0.01 then
			local rate = 1 + pulse * 1.6
			beat = (0.5 + 0.5 * math.sin(os.clock() * math.pi * 2 * rate)) ^ 2
		end
		local flashScale = if reduceFlashing then 0.4 else 1
		local strength = math.clamp(flash * 0.75 * flashScale + pulse * (0.25 + 0.3 * beat), 0, 0.85)
		for _, edge in edges do
			edge.BackgroundTransparency = 1 - strength
		end

		breathAccum += dt
		if breathAccum >= 1.6 then
			breathAccum = 0
			breathe()
		end
	end)
end

return FeedbackController
