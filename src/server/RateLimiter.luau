--!strict
-- Sliding one-second window rate limiter, one bucket per player.

local RateLimiter = {}
RateLimiter.__index = RateLimiter

export type RateLimiter = typeof(setmetatable({} :: { limit: number, times: { [Player]: { number } } }, RateLimiter))

function RateLimiter.new(perSecond: number): RateLimiter
	return setmetatable({ limit = perSecond, times = {} }, RateLimiter)
end

function RateLimiter.allow(self: RateLimiter, player: Player): boolean
	local now = os.clock()
	local times = self.times[player]
	if not times then
		times = {}
		self.times[player] = times
	end
	while #times > 0 and now - times[1] > 1 do
		table.remove(times, 1)
	end
	if #times >= self.limit then
		return false
	end
	table.insert(times, now)
	return true
end

function RateLimiter.forget(self: RateLimiter, player: Player)
	self.times[player] = nil
end

return RateLimiter
