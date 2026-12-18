--!strict
-- Queue: the lobby's trucks. Pure Luau (tested in tests/Queue.spec.luau).
--
-- Each truck takes a group into the forest. Walk into its circle to board;
-- the first one in is the driver and picks how many seats (1 to 6). The
-- truck leaves when its countdown runs out, sooner when every seat is
-- taken, and right away if the driver says go. Nobody can board a truck
-- that is already leaving.

local Queue = {}

export type Rules = {
	maxSize: number, -- seats at most (6: the game's server size)
	waitSeconds: number, -- countdown once the first survivor boards
	fullWaitSeconds: number, -- countdown once every seat is taken
	goSeconds: number, -- countdown after the driver presses GO
}

export type Truck = {
	id: string,
	members: { number }, -- user ids, in boarding order; [1] drives
	size: number, -- seats offered (the driver's choice)
	departAt: number?, -- clock time it leaves, or nil while empty
	launching: boolean, -- teleport under way: nobody boards
}

function Queue.new(id: string, rules: Rules): Truck
	return { id = id, members = {}, size = rules.maxSize, departAt = nil, launching = false }
end

function Queue.has(t: Truck, userId: number): boolean
	return table.find(t.members, userId) ~= nil
end

function Queue.driver(t: Truck): number?
	return t.members[1]
end

local function tighten(t: Truck, rules: Rules, now: number)
	if #t.members >= t.size and t.departAt then
		t.departAt = math.min(t.departAt, now + rules.fullWaitSeconds)
	end
end

-- Returns ok, and a reason when not.
function Queue.join(t: Truck, rules: Rules, userId: number, now: number): (boolean, string?)
	if t.launching then
		return false, "This truck is already leaving."
	end
	if Queue.has(t, userId) then
		return true, nil
	end
	if #t.members >= t.size then
		return false, "This truck is full."
	end
	table.insert(t.members, userId)
	if #t.members == 1 then
		t.size = rules.maxSize
		t.departAt = now + rules.waitSeconds
	end
	tighten(t, rules, now)
	return true, nil
end

local function reset(t: Truck, rules: Rules)
	table.clear(t.members)
	t.size = rules.maxSize
	t.departAt = nil
	t.launching = false
end

function Queue.leave(t: Truck, rules: Rules, userId: number)
	local i = table.find(t.members, userId)
	if not i then
		return
	end
	table.remove(t.members, i)
	if #t.members == 0 then
		reset(t, rules)
	end
end

-- The driver changes the number of seats. Can't drop below who's aboard.
function Queue.setSize(t: Truck, rules: Rules, userId: number, size: number, now: number): (boolean, string?)
	if Queue.driver(t) ~= userId then
		return false, "Only the driver picks the seats."
	end
	if typeof(size) ~= "number" or size ~= math.floor(size) or size < 1 or size > rules.maxSize then
		return false, "Pick 1 to " .. rules.maxSize .. " seats."
	end
	if size < #t.members then
		return false, "There are already " .. #t.members .. " aboard."
	end
	t.size = size
	tighten(t, rules, now)
	return true, nil
end

-- The driver doesn't want to wait.
function Queue.go(t: Truck, rules: Rules, userId: number, now: number): boolean
	if Queue.driver(t) ~= userId or t.launching or not t.departAt then
		return false
	end
	t.departAt = math.min(t.departAt, now + rules.goSeconds)
	return true
end

-- True once: when the truck should leave now. Marks it launching.
function Queue.tick(t: Truck, now: number): boolean
	if t.launching or not t.departAt or #t.members == 0 then
		return false
	end
	if now >= t.departAt then
		t.launching = true
		return true
	end
	return false
end

-- After a launch (or a failed one): empty the truck for the next group.
function Queue.clear(t: Truck, rules: Rules)
	reset(t, rules)
end

-- Seconds until it leaves, rounded up, or nil.
function Queue.secondsLeft(t: Truck, now: number): number?
	if not t.departAt then
		return nil
	end
	return math.max(0, math.ceil(t.departAt - now))
end

return Queue
