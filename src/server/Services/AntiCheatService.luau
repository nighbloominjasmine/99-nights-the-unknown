--!strict
-- AntiCheatService: checks every character's movement on the server
-- (Shared/MovementCheck) a few times a second. Impossible movement (speed
-- hacks, teleports, flying) puts the character back where it last legally
-- stood and adds strikes (server/Security).
--
-- Server code that moves a character itself must call
-- AntiCheatService.grace(player, seconds) first. Respawns get grace
-- automatically.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local MovementCheck = require(Shared.MovementCheck)

local Security = require(script.Parent.Parent.Security)
local Perf = require(script.Parent.Parent.Perf)

local AntiCheatService = {}

local S = Config.Security
local LIMITS: MovementCheck.Limits = {
	maxSpeed = Config.Survival.SprintSpeed * S.SpeedTolerance + S.SpeedSlack,
	bufferSeconds = S.BufferSeconds,
	maxRiseSpeed = S.MaxRiseSpeed,
	riseBuffer = S.RiseBuffer,
	hoverHeight = S.HoverHeight,
	hoverSeconds = S.HoverSeconds,
}
local RAY_LENGTH = 400
local HIP = 3 -- root part centre to feet, roughly

type Track = { character: Model, state: MovementCheck.State }
local tracks: { [Player]: Track } = {}
local pendingGrace: { [Player]: number } = {}

function AntiCheatService.grace(player: Player, seconds: number)
	local untilT = os.clock() + seconds
	local track = tracks[player]
	if track then
		MovementCheck.grace(track.state, untilT)
	else
		pendingGrace[player] = math.max(pendingGrace[player] or 0, untilT)
	end
end

local function rootOf(character: Model): BasePart?
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = false -- swimming counts as being on something

local function groundDistance(position: Vector3): number
	local result = Workspace:Raycast(position, Vector3.new(0, -RAY_LENGTH, 0), rayParams)
	if not result then
		return math.huge
	end
	return math.max(0, position.Y - result.Position.Y - HIP)
end

local function sample()
	local now = os.clock()
	local exclude: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	local monsters = Workspace:FindFirstChild("Monsters")
	if monsters then
		table.insert(exclude, monsters)
	end
	rayParams.FilterDescendantsInstances = exclude

	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and rootOf(character)
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not character or not root or not humanoid or humanoid.Health <= 0 then
			tracks[player] = nil
			continue
		end
		local track = tracks[player]
		local p = root.Position
		if not track or track.character ~= character then
			track = { character = character, state = MovementCheck.new(p.X, p.Y, p.Z, now, LIMITS) }
			MovementCheck.grace(track.state, now + S.SpawnGrace)
			tracks[player] = track
		end
		local t = track :: Track
		local pending = pendingGrace[player]
		if pending then
			MovementCheck.grace(t.state, pending)
			pendingGrace[player] = nil
		end
		if humanoid.SeatPart then
			MovementCheck.grace(t.state, now + 1)
		end

		local verdict = MovementCheck.step(t.state, p.X, p.Y, p.Z, now, groundDistance(p), LIMITS)
		if verdict ~= "ok" then
			local st = t.state
			local back = Vector3.new(st.validX, st.validY, st.validZ)
			local detail = string.format("moved to %d, %d, %d; put back to %d, %d, %d", p.X, p.Y, p.Z, back.X, back.Y, back.Z)
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = CFrame.new(back) * root.CFrame.Rotation
			MovementCheck.reset(st, now, LIMITS)
			Security.flag(player, verdict, detail)
		end
	end
end

local profiledSample = Perf.wrap("AntiCheat.sample", sample)

function AntiCheatService.init() end

function AntiCheatService.start()
	Players.PlayerRemoving:Connect(function(player)
		tracks[player] = nil
		pendingGrace[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(S.SampleInterval)
			local ok, err = pcall(profiledSample)
			if not ok then
				warn("[AntiCheat] " .. tostring(err))
			end
		end
	end)
end

return AntiCheatService
