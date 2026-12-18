--!strict
-- PartyService: parties of up to 6 inside a server, and team pings.
--
-- The rules live in Shared/Party (tested). This service validates requests,
-- tells people about invites, and sends each player their party snapshot.
-- Party ids are also published as a player attribute (PartyId) so every
-- client can mark teammates.
--
-- Pings: a player marks a spot; their party sees it (everyone, if they have
-- no party). The server checks range and rate.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Party = require(Shared.Party)
local Remotes = require(Shared.Remotes)
local RateLimiter = require(script.Parent.Parent.RateLimiter)
local Guard = require(script.Parent.Parent.Guard)

local MP = Config.Multiplayer
local PartyService = {}

local manager = Party.new(MP.MaxPartySize, MP.InviteSeconds)
local notify: RemoteEvent
local partySync: RemoteEvent
local pingShow: RemoteEvent
local limiter = RateLimiter.new(4)
local pingLimiter = RateLimiter.new(1.5)

local function tell(player: Player, text: string, kind: string?)
	notify:FireClient(player, { text = text, kind = kind or "info" })
end

local function syncAll()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local p = Party.partyOf(manager, player.UserId)
		player:SetAttribute("PartyId", if p then p.id else "")
		partySync:FireClient(player, {
			partyId = if p then p.id else nil,
			leader = if p then p.leader else nil,
			members = if p then table.clone(p.members) else {},
			invites = Party.invitesFor(manager, player.UserId, now),
		})
	end
end

local function playerFrom(userId: unknown): Player?
	if typeof(userId) ~= "number" then
		return nil
	end
	return Players:GetPlayerByUserId(userId)
end

local function onAction(player: Player, action: unknown, userId: unknown)
	if not limiter:allow(player) or typeof(action) ~= "string" then
		return
	end
	local now = os.clock()
	local me = player.UserId
	if action == "leave" then
		if Party.partyOf(manager, me) then
			Party.leave(manager, me)
			tell(player, "You left the party.")
		end
		syncAll()
		return
	end
	local other = playerFrom(userId)
	if not other then
		return
	end
	if action == "invite" then
		local ok, err = Party.invite(manager, me, other.UserId, now)
		if ok then
			tell(player, "Invite sent to " .. other.DisplayName .. ".")
			tell(other, player.DisplayName .. " invited you to their party. Open TEAM [P] to answer.")
		else
			tell(player, err or "Can't invite them.", "warning")
		end
	elseif action == "accept" then
		local ok, err = Party.accept(manager, me, other.UserId, now)
		if ok then
			local p = Party.partyOf(manager, me)
			for _, id in if p then p.members else {} do
				local member = Players:GetPlayerByUserId(id)
				if member then
					tell(member, player.DisplayName .. " joined the party.", "success")
				end
			end
		else
			tell(player, err or "Can't join that party.", "warning")
		end
	elseif action == "decline" then
		Party.decline(manager, me, other.UserId)
	elseif action == "kick" then
		local ok, err = Party.kick(manager, me, other.UserId)
		if ok then
			tell(other, "You were removed from the party.", "warning")
		else
			tell(player, err or "Can't do that.", "warning")
		end
	end
	syncAll()
end

local function onPing(player: Player, position: unknown)
	if not pingLimiter:allow(player) or typeof(position) ~= "Vector3" then
		return
	end
	local pos = position :: Vector3
	if pos.X ~= pos.X or pos.Y ~= pos.Y or pos.Z ~= pos.Z then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - pos).Magnitude > MP.PingRange then
		return
	end
	local p = Party.partyOf(manager, player.UserId)
	local payload = { position = pos, from = player.UserId }
	if p then
		for _, id in p.members do
			local member = Players:GetPlayerByUserId(id)
			if member then
				pingShow:FireClient(member, payload)
			end
		end
	else
		pingShow:FireAllClients(payload)
	end
end

function PartyService.sameParty(a: Player, b: Player): boolean
	return Party.sameParty(manager, a.UserId, b.UserId)
end

function PartyService.init()
	notify = Remotes.get("Notify")
	partySync = Remotes.get("PartySync")
	pingShow = Remotes.get("PingShow")
	Guard.connect("PartyAction", 10, onAction)
	Guard.connect("Ping", 5, onPing)
end

-- A reserved server only ever holds one lobby truck's riders (nobody else
-- can get in without its access code, which only the lobby server has), so
-- everyone here arrived together: put them in one party, the first one in
-- leading. Nothing here comes from the client.
local function isTruckServer(): boolean
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
end

local function joinCrew(player: Player)
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local p = Party.partyOf(manager, other.UserId)
			local leader = if p then p.leader else other.UserId
			if Party.group(manager, leader, player.UserId) then
				tell(player, "You're in a party with everyone from your truck.", "success")
			end
			return
		end
	end
end

function PartyService.start()
	local truckServer = isTruckServer()
	Players.PlayerAdded:Connect(function(player)
		if truckServer then
			joinCrew(player)
		end
		syncAll()
	end)
	if truckServer then
		for _, player in Players:GetPlayers() do
			joinCrew(player)
		end
	end
	Players.PlayerRemoving:Connect(function(player)
		local p = Party.partyOf(manager, player.UserId)
		Party.remove(manager, player.UserId)
		limiter:forget(player)
		pingLimiter:forget(player)
		if p then
			for _, id in p.members do
				local member = Players:GetPlayerByUserId(id)
				if member and member ~= player then
					tell(member, player.DisplayName .. " left the game.")
				end
			end
		end
		task.defer(syncAll)
	end)
	-- Expired invites disappear from everyone's list.
	task.spawn(function()
		while true do
			task.wait(10)
			syncAll()
		end
	end)
	syncAll()
end

return PartyService
