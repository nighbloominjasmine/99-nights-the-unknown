-- luau tests/SessionLock.spec.luau
-- Simulates servers sharing one DataStore key.
local SessionLock = require("../src/shared/SessionLock")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local TIMEOUT = 1800
local stored: any = nil -- the DataStore value for one player

-- Mimics UpdateAsync: the transform returns the new value or nil (no write).
local function update(transform: (old: any) -> any)
	local new = transform(stored)
	if new ~= nil then
		stored = new
	end
end

local function load(job: string, now: number): (boolean, any)
	local acquired = false
	update(function(old)
		local rec, ok = SessionLock.acquire(old, job, now, TIMEOUT)
		acquired = ok
		return rec
	end)
	return acquired, if acquired then stored.data else nil
end

local function save(job: string, now: number, data: any, release: boolean): boolean
	local lost = false
	update(function(old)
		local rec, l = SessionLock.write(old, job, now, data, release)
		lost = l
		return rec
	end)
	return not lost
end

-- New player
local ok, data = load("A", 0)
check(ok and data == nil, "A loads a brand new profile")
check(save("A", 60, { xp = 10 }, false), "A autosaves")

-- Server hop while A still holds the lock: B must wait
ok = load("B", 70)
check(not ok, "B can't load while A holds the lock")
check(stored.data.xp == 10, "B's attempt changed nothing")

-- A saves and releases on leave; now B loads A's data
check(save("A", 75, { xp = 12 }, true), "A saves and releases")
ok, data = load("B", 80)
check(ok and data.xp == 12, "B loads the latest data after release")

-- A late/duplicate save from A must not overwrite B
check(not save("A", 90, { xp = 999 }, false), "A's late save is refused (lock lost)")
check(stored.data.xp == 12 and stored.lock.job == "B", "B's record untouched")

-- B crashes without releasing; C waits until the lock is stale
check(save("B", 100, { xp = 20 }, false), "B autosaves")
ok = load("C", 100 + TIMEOUT - 1)
check(not ok, "C respects B's lock until it is stale")
ok, data = load("C", 100 + TIMEOUT + 1)
check(ok and data.xp == 20, "C takes over a stale lock and keeps the data")
check(not save("B", 100 + TIMEOUT + 2, { xp = 0 }, true), "zombie B can't overwrite C")
check(stored.data.xp == 20, "data survived the zombie save")

-- Re-loading on the same server (rejoin) is fine
ok = load("C", 100 + TIMEOUT + 5)
check(ok, "same server can re-acquire its own lock")

-- Corrupt records don't block forever
stored = "garbage"
ok, data = load("D", 5000)
check(ok and data == nil, "a corrupt record is replaced by a fresh lock")
stored = { data = { xp = 3 }, lock = { job = 5, t = "x" } }
ok, data = load("D", 5000)
check(ok and data.xp == 3, "a malformed lock doesn't block loading")

if failures == 0 then
	print("SessionLock: ALL CHECKS PASSED")
else
	error(failures .. " check(s) failed")
end
