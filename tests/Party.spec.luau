-- luau tests/Party.spec.luau
local Party = require("../src/shared/Party")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local m = Party.new(3, 60)

-- Inviting
check(not (Party.invite(m, 1, 1, 0)), "can't invite yourself")
check((Party.invite(m, 1, 2, 0)), "1 invites 2")
check(#Party.invitesFor(m, 2, 10) == 1, "2 sees one invite")
check(#Party.invitesFor(m, 2, 61) == 0, "invite expires after 60 s")
check(not (Party.accept(m, 2, 1, 61)), "expired invite can't be accepted")
check(Party.partyOf(m, 1) == nil, "no party yet")

-- Accepting creates the party with the inviter as leader
Party.invite(m, 1, 2, 100)
check((Party.accept(m, 2, 1, 110)), "2 accepts")
local p = Party.partyOf(m, 1)
check(p ~= nil and p.leader == 1 and #p.members == 2, "party of 2, led by 1")
check(Party.sameParty(m, 1, 2), "1 and 2 together")
check(not (Party.invite(m, 1, 2, 120)), "can't re-invite a member")
check(not (Party.accept(m, 2, 1, 120)), "invite was consumed")

-- Only the leader invites; size limit
check(not (Party.invite(m, 2, 3, 120)), "non-leader can't invite")
Party.invite(m, 1, 3, 120)
Party.invite(m, 1, 4, 120)
check((Party.accept(m, 3, 1, 121)), "3 joins")
check(not (Party.invite(m, 1, 5, 122)), "party of 3 is full (max 3)")
check(not (Party.accept(m, 4, 1, 122)), "a pending invite can't overfill the party")

-- Kicking
check(not (Party.kick(m, 2, 3)), "non-leader can't kick")
check(not (Party.kick(m, 1, 1)), "leader can't kick themselves")
check((Party.kick(m, 1, 3)), "leader kicks 3")
check(not Party.sameParty(m, 1, 3) and Party.partyOf(m, 3) == nil, "3 is out")

-- Leader leaves: next member leads; a party of one dissolves
Party.invite(m, 1, 3, 200)
Party.accept(m, 3, 1, 201)
Party.leave(m, 1)
p = Party.partyOf(m, 2)
check(p ~= nil and p.leader == 2 and #p.members == 2, "2 leads after 1 leaves")
Party.leave(m, 3)
check(Party.partyOf(m, 2) == nil, "party of one dissolves")
check(next(m.parties) == nil, "no parties left")

-- Accepting another party's invite moves you
Party.invite(m, 1, 2, 300)
Party.accept(m, 2, 1, 301)
Party.invite(m, 5, 2, 302)
check((Party.accept(m, 2, 5, 303)), "2 accepts 5's invite")
check(Party.sameParty(m, 2, 5) and not Party.sameParty(m, 1, 2), "2 moved to 5's party")
check(Party.partyOf(m, 1) == nil, "1's party dissolved")

-- Declining
Party.invite(m, 1, 6, 400)
Party.decline(m, 6, 1)
check(#Party.invitesFor(m, 6, 401) == 0, "declined invite is gone")

-- Leaving the server clears everything
Party.invite(m, 7, 8, 500)
Party.invite(m, 8, 9, 500)
Party.remove(m, 8)
check(#Party.invitesFor(m, 8, 501) == 0 and #Party.invitesFor(m, 9, 501) == 0, "invites to and from a leaver are gone")
Party.remove(m, 5)
check(Party.partyOf(m, 2) == nil, "removing 5 dissolves the 2+5 party")

-- Consistency: byUser always points at a party that lists the user
local function consistent(): boolean
	for user, id in m.byUser do
		local party = m.parties[id]
		if not party or not table.find(party.members, user) then
			return false
		end
	end
	for _, party in m.parties do
		if #party.members < 2 or not table.find(party.members, party.leader) then
			return false
		end
	end
	return true
end
check(consistent(), "manager state consistent")

-- Random soak: thousands of random operations keep the state consistent
local seed = 12345
local function rand(n: number): number
	seed = (seed * 16807) % 2147483647
	return seed % n + 1
end
local soak = Party.new(6, 60)
local t = 0
local ok = true
for _ = 1, 20000 do
	t += 1
	local a, b = rand(8), rand(8)
	local op = rand(6)
	if op == 1 or op == 2 then
		Party.invite(soak, a, b, t)
	elseif op == 3 then
		Party.accept(soak, a, b, t)
	elseif op == 4 then
		Party.leave(soak, a)
	elseif op == 5 then
		Party.kick(soak, a, b)
	else
		Party.remove(soak, a)
	end
	for user, id in soak.byUser do
		local party = soak.parties[id]
		if not party or not table.find(party.members, user) then
			ok = false
		end
	end
	for _, party in soak.parties do
		if #party.members < 2 or #party.members > 6 or not table.find(party.members, party.leader) then
			ok = false
		end
	end
end
check(ok, "20,000 random operations: parties stay valid (2-6 members, leader is a member)")

-- Truck groups: straight into the first arrival's party, no invites
do
	local g = Party.new(6, 60)
	check((Party.group(g, 1, 2)), "2 joins 1's crew")
	check((Party.group(g, 1, 3)), "3 joins too")
	local crew = Party.partyOf(g, 3)
	check(crew ~= nil and crew.leader == 1 and #crew.members == 3, "crew of 3 led by the first arrival")
	check((Party.group(g, 1, 3)), "grouping twice is harmless")
	check(#(Party.partyOf(g, 1) :: any).members == 3, "still 3")
	check(not (Party.group(g, 4, 4)), "can't group with yourself")
	for u = 4, 6 do
		Party.group(g, 1, u)
	end
	check(not (Party.group(g, 1, 7)), "a 7th doesn't fit")
	check(Party.partyOf(g, 7) == nil, "7 stays solo")
	-- Moving to another crew leaves the old one valid
	Party.group(g, 8, 6)
	check(Party.sameParty(g, 8, 6) and not Party.sameParty(g, 1, 6), "6 moved to 8's party")
	check(#(Party.partyOf(g, 1) :: any).members == 5, "old crew down to 5")
end

if failures == 0 then
	print("Party: ALL CHECKS PASSED")
else
	error(failures .. " check(s) failed")
end
