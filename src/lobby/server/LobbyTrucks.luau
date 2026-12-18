--!strict
-- LobbyTrucks: the lobby's queue. Walk into a truck's light (or up its ramp)
-- to board: you're sat on a bench in the bed. The first one in drives and
-- picks the seats (1 to 6) or presses GO. When the countdown ends the whole
-- truck is teleported together into a fresh, private forest server.
--
-- The rules live in Shared/Queue (tested). Everything is decided here on the
-- server: clients only ask ("seats", "go", "leave") and every ask is checked.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Queue = require(Shared.Queue)
local Remotes = require(Shared.Remotes)

local Guard = require(script.Parent.Guard)
local LobbyMap = require(script.Parent.LobbyMap)
local PlaceLinks = require(script.Parent.PlaceLinks)

local LobbyTrucks = {}

local L = Config.Lobby
local RULES: Queue.Rules = {
	maxSize = L.MaxPartySize,
	waitSeconds = L.WaitSeconds,
	fullWaitSeconds = L.FullWaitSeconds,
	goSeconds = L.GoSeconds,
}
local FADE_SECONDS = 1.6 -- the client fades to black before the teleport
local ARRIVAL_TIMEOUT = 30 -- give up on riders who haven't left by then

type Slot = {
	info: LobbyMap.TruckInfo,
	truck: Queue.Truck,
	sentAt: number?, -- clock time the teleport went out
	accessCode: string?, -- the reserved server, for retrying one rider
	retried: { [number]: boolean },
	launches: number, -- counts departures, so a stale one can tell
}

local slots: { Slot } = {}
local truckOf: { [Player]: Slot } = {}
local lastBounceNote: { [Player]: number } = {}
local changed = true
local notify: RemoteEvent
local sync: RemoteEvent
local depart: RemoteEvent

local PAD_EMPTY = Color3.fromRGB(255, 190, 110)
local PAD_BOARDING = Color3.fromRGB(140, 220, 120)
local PAD_FULL = Color3.fromRGB(230, 80, 60)

------------------------------------------------------------------------------
-- Characters
------------------------------------------------------------------------------

local function say(player: Player, text: string, kind: string?)
	notify:FireClient(player, { text = text, kind = kind or "info" })
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") and humanoidOf(player) then
		return root
	end
	return nil
end

local function inZone(info: LobbyMap.TruckInfo, pos: Vector3): boolean
	local p = info.zoneCf:PointToObjectSpace(pos)
	local h = info.zoneSize / 2
	return math.abs(p.X) <= h.X and math.abs(p.Y) <= h.Y and math.abs(p.Z) <= h.Z
end

local function unseat(player: Player)
	local humanoid = humanoidOf(player)
	if not humanoid then
		return
	end
	local seatPart = humanoid.SeatPart
	if seatPart then
		local weld = seatPart:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
	end
	humanoid.Sit = false
end

-- Off the truck, standing just past its pad and facing the camp.
local function stepOff(player: Player, slot: Slot)
	unseat(player)
	local character = player.Character
	if not character then
		return
	end
	local spot = slot.info.exit * CFrame.new((math.random() - 0.5) * 6, 0, 0) * CFrame.Angles(0, math.pi, 0)
	task.defer(function()
		if character.Parent then
			character:PivotTo(spot)
		end
	end)
end

local function sitDown(player: Player, slot: Slot)
	local humanoid = humanoidOf(player)
	if not humanoid or humanoid.SeatPart then
		return
	end
	for _, seat in slot.info.seats do
		if not seat.Occupant then
			seat:Sit(humanoid)
			return
		end
	end
end

------------------------------------------------------------------------------
-- Boarding
------------------------------------------------------------------------------

local function reset(slot: Slot)
	slot.sentAt = nil
	slot.accessCode = nil
	slot.retried = {}
end

local function leave(player: Player)
	local slot = truckOf[player]
	if not slot then
		return
	end
	truckOf[player] = nil
	Queue.leave(slot.truck, RULES, player.UserId)
	if #slot.truck.members == 0 then
		reset(slot)
	end
	changed = true
end

local function bounce(player: Player, slot: Slot, why: string?)
	stepOff(player, slot)
	local now = os.clock()
	if why and now - (lastBounceNote[player] or 0) > 3 then
		lastBounceNote[player] = now
		say(player, why, "warning")
	end
end

local function board(player: Player, slot: Slot, now: number)
	local ok, why = Queue.join(slot.truck, RULES, player.UserId, now)
	if ok then
		truckOf[player] = slot
		sitDown(player, slot)
		changed = true
	else
		bounce(player, slot, why)
	end
end

-- Empty the truck: everyone still aboard steps off.
local function unload(slot: Slot)
	for _, userId in table.clone(slot.truck.members) do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			truckOf[player] = nil
			stepOff(player, slot)
		end
	end
	Queue.clear(slot.truck, RULES)
	reset(slot)
	changed = true
end

------------------------------------------------------------------------------
-- Departure
------------------------------------------------------------------------------

local function riders(slot: Slot): { Player }
	local list: { Player } = {}
	for _, userId in slot.truck.members do
		local player = Players:GetPlayerByUserId(userId)
		if player and truckOf[player] == slot then
			table.insert(list, player)
		end
	end
	return list
end

local function cancel(slot: Slot, message: string)
	for _, player in riders(slot) do
		depart:FireClient(player, nil) -- fade back in
		say(player, message, "warning")
	end
	unload(slot)
end

local function flashLights(slot: Slot)
	for _, beam in slot.info.headlights do
		beam.Brightness = 6
		beam.Range = 60
	end
	task.delay(2.5, function()
		for _, beam in slot.info.headlights do
			beam.Brightness = 2.2
			beam.Range = 48
		end
	end)
end

-- Options that send a group to a brand-new private forest server. Roblox
-- has renamed teleport options before, so each known way is tried in turn.
local function privateServerOptions(placeId: number, slot: Slot): TeleportOptions?
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({ fromLobby = true, truck = slot.info.id })
	if pcall(function()
		(options :: any).ShouldReserveServer = true
	end) then
		return options
	end
	local ok, code = pcall(function()
		return TeleportService:ReserveServer(placeId)
	end)
	if ok and typeof(code) == "string" and pcall(function()
		(options :: any).ReservedServerAccessCode = code
	end) then
		return options
	end
	warn("[LobbyTrucks] couldn't set up a private server: " .. tostring(code))
	return nil
end

local function launch(slot: Slot, token: number)
	-- Everyone got out during the fade (the truck reset, maybe new riders
	-- boarded): this departure is over.
	local function stale(): boolean
		return slot.launches ~= token or not slot.truck.launching
	end
	local players = riders(slot)
	for _, player in players do
		depart:FireClient(player, slot.info.id)
	end
	flashLights(slot)
	task.wait(FADE_SECONDS)
	if stale() then
		return
	end

	local placeId = PlaceLinks.gamePlace()
	if RunService:IsStudio() then
		cancel(slot, "The truck works only in the published game: Studio can't teleport. Open 99NightsTheUnknown.rbxlx to test the forest.")
		return
	end
	if not placeId then
		cancel(slot, "Couldn't find the forest place. Set Config.Lobby.GamePlaceId.")
		return
	end

	local options = privateServerOptions(placeId, slot)
	if not options then
		cancel(slot, "The truck wouldn't start (Roblox couldn't open a server). Board again to retry.")
		return
	end
	for attempt = 1, L.TeleportRetries do
		if stale() then
			return
		end
		players = riders(slot) -- someone may have pressed Leave meanwhile
		if #players == 0 then
			unload(slot)
			return
		end
		local ok, result = pcall(function()
			return TeleportService:TeleportAsync(placeId, players, options)
		end)
		if ok then
			slot.sentAt = os.clock()
			slot.accessCode = (result :: TeleportAsyncResult).ReservedServerAccessCode
			return
		end
		warn(string.format("[LobbyTrucks] %s teleport failed (%d/%d): %s", slot.info.id, attempt, L.TeleportRetries, tostring(result)))
		task.wait(attempt * 2)
	end
	if stale() then
		return
	end
	cancel(slot, "The truck wouldn't start (Roblox couldn't teleport you). Board again to retry.")
end

-- One rider's teleport failed after the group's went out: try once more
-- into the same server, then let them off.
local function onTeleportFailed(player: Player, result: Enum.TeleportResult, message: string, placeId: number)
	local slot = truckOf[player]
	if not slot or not slot.sentAt then
		return
	end
	warn(string.format("[LobbyTrucks] %s's teleport failed: %s %s", player.Name, tostring(result), message))
	local code = slot.accessCode
	if code and not slot.retried[player.UserId] then
		slot.retried[player.UserId] = true
		task.wait(1)
		local ok = pcall(function()
			local options = Instance.new("TeleportOptions");
			(options :: any).ReservedServerAccessCode = code
			TeleportService:TeleportAsync(placeId, { player }, options)
		end)
		if ok then
			return
		end
	end
	depart:FireClient(player, nil)
	say(player, "Your teleport failed. Your friends went ahead; board another truck to follow a new group.", "danger")
	leave(player)
	stepOff(player, slot)
end

------------------------------------------------------------------------------
-- Billboards and sync
------------------------------------------------------------------------------

local function refreshBoards(now: number)
	for _, slot in slots do
		local t = slot.truck
		local count = #t.members
		local status: string
		local color: Color3
		if t.launching then
			status = "LEAVING..."
			color = PAD_FULL
		elseif count == 0 then
			status = "Walk in to board"
			color = PAD_EMPTY
		else
			status = string.format("%d/%d aboard · %ds", count, t.size, Queue.secondsLeft(t, now) or 0)
			color = if count >= t.size then PAD_FULL else PAD_BOARDING
		end
		if slot.info.status.Text ~= status then
			slot.info.status.Text = status
		end
		slot.info.status.TextColor3 = color
		slot.info.pad.Color = color
	end
end

local lastSignature = ""
local function broadcast(now: number)
	local trucks = {}
	local parts: { string } = {}
	for _, slot in slots do
		local t = slot.truck
		local seconds = if t.launching then nil else Queue.secondsLeft(t, now)
		table.insert(trucks, {
			id = slot.info.id,
			index = slot.info.index,
			members = table.clone(t.members),
			size = t.size,
			seconds = seconds,
			launching = t.launching,
		})
		table.insert(parts, string.format("%s:%s:%d:%s:%s", slot.info.id, table.concat(t.members, ","), t.size, tostring(seconds), tostring(t.launching)))
	end
	local signature = table.concat(parts, "|")
	if signature ~= lastSignature or changed then
		lastSignature = signature
		changed = false
		sync:FireAllClients({ trucks = trucks })
	end
end

------------------------------------------------------------------------------
-- The loop
------------------------------------------------------------------------------

local function step(now: number)
	for _, player in Players:GetPlayers() do
		local mine = truckOf[player]
		if mine and mine.truck.launching then
			continue -- on the way out: leave them be
		end
		local root = rootOf(player)
		local here: Slot? = nil
		if root then
			for _, slot in slots do
				if inZone(slot.info, root.Position) then
					here = slot
					break
				end
			end
		end
		if mine and here ~= mine then
			leave(player) -- climbed out, or walked off the pad
			mine = nil
		end
		if here and not mine then
			board(player, here, now)
		end
	end
	for _, slot in slots do
		if Queue.tick(slot.truck, now) then
			changed = true
			slot.launches += 1
			task.spawn(launch, slot, slot.launches)
		elseif slot.sentAt and now - slot.sentAt > ARRIVAL_TIMEOUT then
			-- Riders still here long after the teleport went out: let them off.
			cancel(slot, "The truck couldn't take you. Board again to retry.")
		end
	end
	refreshBoards(now)
	broadcast(now)
end

------------------------------------------------------------------------------
-- Requests from the panel
------------------------------------------------------------------------------

local function onAction(player: Player, action: any, arg: any)
	if typeof(action) ~= "string" then
		return
	end
	local slot = truckOf[player]
	if not slot then
		return
	end
	local now = os.clock()
	if action == "seats" then
		if typeof(arg) ~= "number" then
			return
		end
		local ok, why = Queue.setSize(slot.truck, RULES, player.UserId, arg, now)
		if not ok and why then
			say(player, why, "warning")
		end
		changed = true
	elseif action == "go" then
		if Queue.go(slot.truck, RULES, player.UserId, now) then
			changed = true
		end
	elseif action == "leave" then
		if slot.sentAt then
			return -- the teleport is already on its way
		end
		leave(player)
		stepOff(player, slot)
	end
end

function LobbyTrucks.start(trucks: { LobbyMap.TruckInfo })
	notify = Remotes.get("Notify")
	sync = Remotes.get("LobbySync")
	depart = Remotes.get("LobbyDepart")
	for _, info in trucks do
		table.insert(slots, { info = info, truck = Queue.new(info.id, RULES), sentAt = nil, accessCode = nil, retried = {}, launches = 0 })
	end

	Guard.connect("LobbyAction", 4, onAction)
	TeleportService.TeleportInitFailed:Connect(onTeleportFailed)
	Players.PlayerRemoving:Connect(function(player)
		leave(player)
		lastBounceNote[player] = nil
	end)

	-- Late joiners get the current state right away.
	Players.PlayerAdded:Connect(function()
		changed = true
	end)

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.2 then
			return
		end
		acc = 0
		step(os.clock())
	end)
end

return LobbyTrucks
