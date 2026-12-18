--!strict
-- Party rules, with no Roblox calls so they can be tested outside Studio.
-- PartyService (server) owns one manager and calls these.
--
-- Rules:
--   * Anyone can invite anyone who isn't already in their party.
--   * Invites expire. Accepting moves you out of any other party.
--   * A party is created when the first invite is accepted; the inviter leads.
--   * Parties hold at most maxSize players.
--   * When the leader leaves, the longest-standing member leads.
--   * A party left with one member dissolves.

local Party = {}

export type PartyData = {
	id: string,
	leader: number,
	members: { number }, -- in join order
}

export type Manager = {
	parties: { [string]: PartyData },
	byUser: { [number]: string },
	invites: { [number]: { [number]: number } }, -- invites[to][from] = expiry
	nextId: number,
	maxSize: number,
	inviteSeconds: number,
}

function Party.new(maxSize: number, inviteSeconds: number): Manager
	return {
		parties = {},
		byUser = {},
		invites = {},
		nextId = 1,
		maxSize = maxSize,
		inviteSeconds = inviteSeconds,
	}
end

function Party.partyOf(m: Manager, user: number): PartyData?
	local id = m.byUser[user]
	return if id then m.parties[id] else nil
end

function Party.sameParty(m: Manager, a: number, b: number): boolean
	local id = m.byUser[a]
	return id ~= nil and id == m.byUser[b]
end

local function sizeOf(m: Manager, user: number): number
	local p = Party.partyOf(m, user)
	return if p then #p.members else 1
end

function Party.invite(m: Manager, from: number, to: number, now: number): (boolean, string?)
	if from == to then
		return false, "You can't invite yourself."
	end
	if Party.sameParty(m, from, to) then
		return false, "They're already in your party."
	end
	if sizeOf(m, from) >= m.maxSize then
		return false, "Your party is full."
	end
	local p = Party.partyOf(m, from)
	if p and p.leader ~= from then
		return false, "Only the party leader can invite."
	end
	m.invites[to] = m.invites[to] or {}
	m.invites[to][from] = now + m.inviteSeconds
	return true, nil
end

-- Non-expired invites waiting for `user`, oldest first by expiry.
function Party.invitesFor(m: Manager, user: number, now: number): { number }
	local list = {}
	local pending = m.invites[user]
	if pending then
		for from, expiry in pending do
			if expiry > now then
				table.insert(list, from)
			else
				pending[from] = nil
			end
		end
		table.sort(list, function(a, b)
			return pending[a] < pending[b]
		end)
	end
	return list
end

local function removeMember(m: Manager, user: number)
	local id = m.byUser[user]
	if not id then
		return
	end
	m.byUser[user] = nil
	local p = m.parties[id]
	if not p then
		return
	end
	local i = table.find(p.members, user)
	if i then
		table.remove(p.members, i)
	end
	if #p.members <= 1 then
		for _, other in p.members do
			m.byUser[other] = nil
		end
		m.parties[id] = nil
	elseif p.leader == user then
		p.leader = p.members[1]
	end
end

function Party.leave(m: Manager, user: number)
	removeMember(m, user)
end

function Party.accept(m: Manager, to: number, from: number, now: number): (boolean, string?)
	local pending = m.invites[to]
	local expiry = pending and pending[from]
	if not pending or not expiry or expiry <= now then
		if pending then
			pending[from] = nil
		end
		return false, "That invite has expired."
	end
	pending[from] = nil
	return Party.group(m, from, to)
end

-- Puts `user` into `with`'s party (made if needed, with `with` leading),
-- moving them out of any other. Accepted invites use it, and so do groups
-- that arrived together from a lobby truck.
function Party.group(m: Manager, with: number, user: number): (boolean, string?)
	if with == user then
		return false, "You can't party with yourself."
	end
	if Party.sameParty(m, with, user) then
		return true, nil
	end
	local p = Party.partyOf(m, with)
	if p and #p.members >= m.maxSize then
		return false, "That party is full."
	end
	removeMember(m, user)
	if not p then
		local id = "P" .. m.nextId
		m.nextId += 1
		p = { id = id, leader = with, members = { with } }
		m.parties[id] = p :: PartyData
		m.byUser[with] = id
	end
	local party = p :: PartyData
	table.insert(party.members, user)
	m.byUser[user] = party.id
	return true, nil
end

function Party.decline(m: Manager, to: number, from: number)
	local pending = m.invites[to]
	if pending then
		pending[from] = nil
	end
end

function Party.kick(m: Manager, leader: number, target: number): (boolean, string?)
	local p = Party.partyOf(m, leader)
	if not p or p.leader ~= leader then
		return false, "Only the party leader can do that."
	end
	if target == leader or not Party.sameParty(m, leader, target) then
		return false, "They aren't in your party."
	end
	removeMember(m, target)
	return true, nil
end

-- A player left the server: drop them from their party and every invite.
function Party.remove(m: Manager, user: number)
	removeMember(m, user)
	m.invites[user] = nil
	for _, pending in m.invites do
		pending[user] = nil
	end
end

return Party
