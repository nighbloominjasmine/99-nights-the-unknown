--!strict
-- DownedService: damage that would kill you knocks you down instead.
--
-- While downed you collapse where you fell, can't act, and monsters lose
-- interest in you. You bleed out after Config.Multiplayer.BleedOutSeconds
-- unless someone holds the Revive prompt on you. Alone, you can patch
-- yourself up with a Bandage once per night (after a short wait), or give up
-- and respawn.
--
-- The server checks everything: the revive hold time (measured on the server
-- from PromptButtonHoldBegan), the reviver's distance and state, the bandage,
-- and that a downed body stays where it fell.

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)
local Damage = require(script.Parent.Parent.Damage)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local Stats = require(script.Parent.Parent.Stats)
local Fx = require(script.Parent.Parent.Fx)

local DayNightService = require(script.Parent.DayNightService)
local InventoryService = require(script.Parent.InventoryService)
local Guard = require(script.Parent.Parent.Guard)
local Perf = require(script.Parent.Parent.Perf)

local MP = Config.Multiplayer
local DownedService = {}

type DownState = {
	since: number,
	bleedAt: number,
	anchor: Vector3,
	prompt: ProximityPrompt,
	holdBegan: { [Player]: number },
}

local downed: { [Player]: DownState } = {}
local selfRevives: { [Player]: { night: number, count: number } } = {}
local notify: RemoteEvent
local limiter = RateLimiter.new(3)

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- The downed lie face down (PoseController draws it). Their limbs go into a
-- group that collides with nothing, so lowering them can't push anyone or
-- lift the body; the invisible root part keeps its normal collisions.
local DOWNED_GROUP = "DownedBody"

local function setBodyGroup(player: Player, group: string)
	local character = player.Character
	if not character then
		return
	end
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			d.CollisionGroup = group
		end
	end
end

local function clear(player: Player)
	setBodyGroup(player, "Default")
	local st = downed[player]
	if st then
		st.prompt:Destroy()
		downed[player] = nil
	end
	player:SetAttribute("Downed", false)
	player:SetAttribute("BleedOutAt", nil)
end

local function revive(player: Player, healthFraction: number)
	local humanoid = humanoidOf(player)
	clear(player)
	if humanoid and humanoid.Health > 0 then
		humanoid.PlatformStand = false
		humanoid.JumpHeight = StarterPlayer.CharacterJumpHeight
		humanoid.JumpPower = StarterPlayer.CharacterJumpPower
		humanoid.WalkSpeed = Config.Survival.WalkSpeed
		humanoid.Health = math.max(1, humanoid.MaxHealth * healthFraction)
	end
end

local function tryRevive(target: Player, reviver: Player)
	local st = downed[target]
	if not st or reviver == target or Damage.isDown(reviver) then
		return
	end
	local humanoid = humanoidOf(reviver)
	local a, b = rootOf(reviver), rootOf(target)
	if not humanoid or humanoid.Health <= 0 or not a or not b then
		return
	end
	if (a.Position - b.Position).Magnitude > MP.ReviveDistance + 4 then
		return
	end
	-- The hold is timed on the client; check it here too.
	local began = st.holdBegan[reviver]
	if not began or os.clock() - began < MP.ReviveHoldSeconds * 0.8 then
		return
	end
	revive(target, MP.ReviveHealthFraction)
	Fx.emit("Revive", b.Position)
	reviver:SetAttribute("Revives", ((reviver:GetAttribute("Revives") or 0) :: number) + 1)
	Stats.add(reviver, "Revives")
	notify:FireAllClients({ text = string.format("%s got %s back on their feet.", reviver.DisplayName, target.DisplayName), kind = "success" })
end

local function down(player: Player, humanoid: Humanoid)
	local root = rootOf(player)
	if not root then
		humanoid.Health = 0
		return
	end
	humanoid.Health = 1
	humanoid.WalkSpeed = MP.DownedCrawlSpeed -- a slow crawl toward help
	humanoid.JumpHeight = 0
	humanoid.JumpPower = 0
	setBodyGroup(player, DOWNED_GROUP)

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Revive"
	prompt.ActionText = "Revive"
	prompt.ObjectText = player.DisplayName
	prompt.HoldDuration = MP.ReviveHoldSeconds
	prompt.MaxActivationDistance = MP.ReviveDistance
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Default
	prompt.Parent = root

	local st: DownState = {
		since = os.clock(),
		bleedAt = os.clock() + MP.BleedOutSeconds,
		anchor = root.Position,
		prompt = prompt,
		holdBegan = {},
	}
	downed[player] = st
	prompt.PromptButtonHoldBegan:Connect(function(reviver: Player)
		st.holdBegan[reviver] = os.clock()
	end)
	prompt.PromptButtonHoldEnded:Connect(function(reviver: Player)
		task.defer(function()
			st.holdBegan[reviver] = nil
		end)
	end)
	prompt.Triggered:Connect(function(reviver: Player)
		tryRevive(player, reviver)
	end)

	player:SetAttribute("Downed", true)
	Fx.emit("Downed", root.Position)
	player:SetAttribute("BleedOutAt", Workspace:GetServerTimeNow() + MP.BleedOutSeconds)
	player:SetAttribute("TimesDowned", ((player:GetAttribute("TimesDowned") or 0) :: number) + 1)
	notify:FireAllClients({
		text = string.format("%s is down! Reach them within %d seconds.", player.DisplayName, MP.BleedOutSeconds),
		kind = "danger",
	})
end

local function onDamage(player: Player, humanoid: Humanoid, amount: number, _cause: string)
	if downed[player] then
		return -- the downed take no further damage; the clock is the threat
	end
	if humanoid.Parent and humanoid.Parent:FindFirstChildOfClass("ForceField") then
		return
	end
	if humanoid.Health - amount > 0 then
		humanoid:TakeDamage(amount)
	else
		down(player, humanoid)
	end
end

local function onAction(player: Player, action: unknown)
	if not limiter:allow(player) then
		return
	end
	local st = downed[player]
	local humanoid = humanoidOf(player)
	if not st or not humanoid then
		return
	end
	if action == "giveup" then
		clear(player)
		humanoid.Health = 0
	elseif action == "selfrevive" then
		if os.clock() - st.since < MP.SelfReviveAfterSeconds then
			notify:FireClient(player, { text = "Not yet. Catch your breath.", kind = "warning" })
			return
		end
		local night = DayNightService.getDay()
		local used = selfRevives[player]
		if used and used.night == night and used.count >= MP.SelfRevivesPerNight then
			notify:FireClient(player, { text = "You've already patched yourself up tonight.", kind = "warning" })
			return
		end
		if not InventoryService.take(player, { Bandage = 1 }) then
			notify:FireClient(player, { text = "You need a Bandage.", kind = "warning" })
			return
		end
		if used and used.night == night then
			used.count += 1
		else
			selfRevives[player] = { night = night, count = 1 }
		end
		revive(player, MP.SelfReviveHealthFraction)
		notify:FireAllClients({ text = player.DisplayName .. " patched themselves up.", kind = "info" })
	end
end

local function step()
	local now = os.clock()
	for player, st in downed do
		local humanoid = humanoidOf(player)
		local root = rootOf(player)
		if not humanoid or not root or humanoid.Health <= 0 then
			clear(player)
			continue
		end
		if now >= st.bleedAt then
			clear(player)
			humanoid.Health = 0
			continue
		end
		-- Stay down: re-assert the server's settings, and stop a crawl (or a
		-- cheat) that goes further from where they fell than allowed.
		humanoid.WalkSpeed = MP.DownedCrawlSpeed
		humanoid.JumpHeight = 0
		humanoid.PlatformStand = false
		local offset = root.Position - st.anchor
		local flatOffset = Vector3.new(offset.X, 0, offset.Z)
		if flatOffset.Magnitude > MP.DownedDriftAllowance then
			local edge = st.anchor + flatOffset.Unit * (MP.DownedDriftAllowance - 0.5)
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = CFrame.new(edge.X, root.Position.Y, edge.Z) * root.CFrame.Rotation
		end
	end
end

function DownedService.isDowned(player: Player): boolean
	return downed[player] ~= nil
end

-- Picks a downed player up (the ending's rescue crew does this).
function DownedService.rescue(player: Player)
	if downed[player] then
		revive(player, 0.5)
	end
end

function DownedService.init()
	notify = Remotes.get("Notify")
	pcall(function()
		PhysicsService:RegisterCollisionGroup(DOWNED_GROUP)
	end)
	PhysicsService:CollisionGroupSetCollidable(DOWNED_GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(DOWNED_GROUP, DOWNED_GROUP, false)
	Damage.setHandler(onDamage)
	Guard.connect("DownedAction", 6, onAction)
end

function DownedService.start()
	local function onPlayer(player: Player)
		player:SetAttribute("Downed", false)
		player:SetAttribute("Revives", 0)
		player.CharacterAdded:Connect(function(character)
			clear(player)
			local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
			if humanoid then
				humanoid.Died:Connect(function()
					clear(player)
				end)
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		local st = downed[player]
		if st then
			st.prompt:Destroy()
		end
		downed[player] = nil
		selfRevives[player] = nil
		limiter:forget(player)
	end)
	local profiledStep = Perf.wrap("DownedService.step", step)
	task.spawn(function()
		while true do
			task.wait(0.25)
			profiledStep()
		end
	end)
end

return DownedService
