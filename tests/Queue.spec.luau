-- luau tests/Queue.spec.luau
local Queue = require("../src/shared/Queue")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local rules = { maxSize = 6, waitSeconds = 20, fullWaitSeconds = 5, goSeconds = 3 }
local t = Queue.new("Truck1", rules)

-- Empty truck: no countdown, nothing to launch
check(t.departAt == nil, "empty truck has no countdown")
check(not Queue.tick(t, 1000), "empty truck never leaves")
check(Queue.secondsLeft(t, 0) == nil, "no seconds left when empty")

-- First survivor drives and starts the countdown
check((Queue.join(t, rules, 1, 100)), "1 boards")
check(Queue.driver(t) == 1, "first in drives")
check(t.departAt == 120, "countdown starts at 20 s")
check(Queue.secondsLeft(t, 105.5) == 15, "15 s left (rounded up)")
check((Queue.join(t, rules, 1, 101)), "boarding twice is a no-op")
check(#t.members == 1, "still one aboard")

-- Seats: driver only, 1..6, never below who's aboard
check((Queue.join(t, rules, 2, 102)), "2 boards")
check(not (Queue.setSize(t, rules, 2, 3, 103)), "passenger can't pick seats")
check(not (Queue.setSize(t, rules, 1, 1, 103)), "can't drop below 2 aboard")
check(not (Queue.setSize(t, rules, 1, 7, 103)), "7 seats is too many")
check(not (Queue.setSize(t, rules, 1, 2.5, 103)), "half a seat is refused")
check(not (Queue.setSize(t, rules, 1, 0 / 0, 103)), "NaN seats is refused")
check(t.size == 6, "size unchanged by bad requests")
check((Queue.setSize(t, rules, 1, 3, 103)), "driver picks 3 seats")

-- Filling every seat shortens the countdown
check((Queue.join(t, rules, 3, 110)), "3 boards (truck now full)")
check(t.departAt == 115, "full truck leaves 5 s later")
local ok, why = Queue.join(t, rules, 4, 111)
check(not ok and why ~= nil, "4th can't board a 3-seat truck")

-- Driver leaves: the next in line drives
Queue.leave(t, rules, 1)
check(Queue.driver(t) == 2, "2 drives after 1 leaves")
check(#t.members == 2, "two left aboard")
check((Queue.join(t, rules, 4, 112)), "a seat freed up for 4")

-- GO: only the driver, and only makes it sooner
check(not Queue.go(t, rules, 3, 112), "passenger can't press GO")
check(Queue.go(t, rules, 2, 112), "driver presses GO")
check(t.departAt == 115, "GO never makes the wait longer (min of 115 and 115)")

-- Launch fires once; nobody boards a leaving truck
check(not Queue.tick(t, 114.9), "not yet")
check(Queue.tick(t, 115), "leaves at 115")
check(t.launching, "marked launching")
check(not Queue.tick(t, 116), "launch fires only once")
check(not (Queue.join(t, rules, 5, 116)), "can't board while leaving")
check(not Queue.go(t, rules, 2, 116), "can't GO while leaving")

-- Cleared for the next group
Queue.clear(t, rules)
check(#t.members == 0 and t.size == 6 and t.departAt == nil and not t.launching, "truck reset after launch")

-- Everyone gets off: the truck resets
local u = Queue.new("Truck2", rules)
Queue.join(u, rules, 10, 0)
Queue.setSize(u, rules, 10, 2, 1)
Queue.leave(u, rules, 10)
check(#u.members == 0 and u.size == 6 and u.departAt == nil, "empty truck resets seats and countdown")
Queue.leave(u, rules, 99) -- not aboard: harmless
check(#u.members == 0, "leaving a truck you're not in does nothing")

-- New driver gets the full 6 seats back
Queue.join(u, rules, 11, 50)
check(u.size == 6 and u.departAt == 70, "fresh countdown and 6 seats for the next driver")

-- Solo run: 1 seat means it leaves 5 s after you board
local s = Queue.new("Truck3", rules)
Queue.join(s, rules, 20, 0)
Queue.setSize(s, rules, 20, 1, 2)
check(s.departAt == 7, "solo truck leaves 5 s after picking 1 seat")
check(not (Queue.join(s, rules, 21, 3)), "solo truck has no room")

if failures > 0 then
	error(failures .. " Queue check(s) failed")
end
print("Queue: all checks passed")
