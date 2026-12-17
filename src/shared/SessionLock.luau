--!strict
-- The two UpdateAsync transforms behind DataService's session locking, kept
-- pure so the rules can be tested with simulated servers
-- (tests/SessionLock.spec.luau).
--
-- A record is { data = <profile>, lock = { job = <server id>, t = <unix time> } }.

local SessionLock = {}

export type Record = { data: any, lock: { job: string, t: number }? }

local function liveLockOf(rec: any, now: number, timeout: number): string?
	if typeof(rec) ~= "table" then
		return nil
	end
	local lock = rec.lock
	if typeof(lock) == "table" and typeof(lock.job) == "string" and typeof(lock.t) == "number" and now - lock.t < timeout then
		return lock.job
	end
	return nil
end

-- Loading. Returns the record to write (nil = don't write) and whether this
-- server now holds the lock. A lock held by another server is respected
-- until it is `timeout` seconds old (its server must have died).
function SessionLock.acquire(old: any, job: string, now: number, timeout: number): (Record?, boolean)
	local holder = liveLockOf(old, now, timeout)
	if holder and holder ~= job then
		return nil, false
	end
	local data = if typeof(old) == "table" then old.data else nil
	return { data = data, lock = { job = job, t = now } }, true
end

-- Saving. Returns the record to write (nil = don't write) and whether the
-- lock was lost to another server (then nothing is written, ever).
function SessionLock.write(old: any, job: string, now: number, data: any, release: boolean): (Record?, boolean)
	if typeof(old) == "table" and typeof(old.lock) == "table" and old.lock.job ~= job then
		return nil, true
	end
	return { data = data, lock = if release then nil else { job = job, t = now } }, false
end

return SessionLock
