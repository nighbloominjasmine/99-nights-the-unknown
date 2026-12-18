--!strict
-- LobbyWatcher: now and then a Watcher stands between the trees beyond the
-- firelight, staring at you. Look straight at it for a moment, or walk
-- toward it, and it's gone. Purely local (each player sees their own); it
-- can't hurt anyone.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Audio = require(script.Parent.Audio)
local MonsterModels = require(script.Parent.MonsterModels)

local LobbyWatcher = {}

local FIRST_DELAY = { 25, 45 }
local NEXT_DELAY = { 35, 80 }
local STARE_TO_VANISH = 1.1 -- seconds of looking right at it
local NEAR_TO_VANISH = 70 -- studs

function LobbyWatcher.start()
	local spotsFolder = Workspace:WaitForChild("Lobby"):WaitForChild("WatcherSpots")
	local rig = MonsterModels.build("Watcher", 1)
	MonsterModels.setEyeColor(rig, Color3.fromRGB(235, 240, 255))

	local visible = false
	local spot = CFrame.identity
	local lastSpot: BasePart? = nil
	local stare = 0
	local nextAt = os.clock() + math.random(FIRST_DELAY[1], FIRST_DELAY[2])

	local function appear()
		local spots: { BasePart } = {}
		for _, p in spotsFolder:GetChildren() do
			if p:IsA("BasePart") and p ~= lastSpot then
				table.insert(spots, p)
			end
		end
		if #spots == 0 then
			return
		end
		local pick = spots[math.random(1, #spots)]
		lastSpot = pick
		spot = pick.CFrame
		stare = 0
		visible = true
		-- Pose it at the spot before it's shown, so it never flashes at the
		-- origin (the campfire) for a frame.
		rig.useBulk = false
		local camera = Workspace.CurrentCamera
		MonsterModels.animate(rig, spot, "Watch", 0, 0, "", 1 / 60, os.clock(), if camera then camera.CFrame.Position else nil)
		rig.model.Parent = Workspace
		rig.useBulk = true
		if math.random() < 0.5 then
			Audio.play("WatcherBreath", spot.Position + Vector3.new(0, 10, 0), 0.6)
		end
	end

	local function vanish()
		visible = false
		rig.model.Parent = nil
		nextAt = os.clock() + math.random(NEXT_DELAY[1], NEXT_DELAY[2])
		if math.random() < 0.6 then
			Audio.play("MimicWhisper", nil, 0.35)
		end
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		if not visible then
			if now >= nextAt then
				appear()
			end
			return
		end
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local camPos = camera.CFrame.Position
		MonsterModels.animate(rig, spot, "Watch", 0, 0, "", math.min(dt, 0.1), now, camPos)

		local head = spot.Position + Vector3.new(0, 11, 0)
		local toHead = head - camPos
		local character = Players.LocalPlayer.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if root and (root.Position - spot.Position).Magnitude < NEAR_TO_VANISH then
			vanish()
			return
		end
		if camera.CFrame.LookVector:Dot(toHead.Unit) > 0.985 then
			stare += dt
			if stare >= STARE_TO_VANISH then
				vanish()
			end
		else
			stare = math.max(0, stare - dt * 0.5)
		end
	end)
end

return LobbyWatcher
