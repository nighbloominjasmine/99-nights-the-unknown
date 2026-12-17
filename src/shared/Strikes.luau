--!strict
-- Strikes: a suspicion score per player that decays over time. Pure Luau
-- (tested in tests/Security.spec.luau).
--
-- Single odd events (one lag spike, a burst of clicks) decay away. Only
-- something sustained, like a speed hack putting you back every second,
-- climbs to the kick threshold.

local Strikes = {}

export type Ledger = {
	score: number,
	t: number, -- time of the last update
	counts: { [string]: number }, -- per reason, for the log
}

function Strikes.new(t: number): Ledger
	return { score = 0, t = t, counts = {} }
end

local function decay(ledger: Ledger, t: number, perSecond: number)
	local dt = math.max(0, t - ledger.t)
	ledger.score = math.max(0, ledger.score - dt * perSecond)
	ledger.t = math.max(ledger.t, t)
end

-- Adds a strike; returns the new score.
function Strikes.add(ledger: Ledger, reason: string, weight: number, t: number, decayPerSecond: number): number
	decay(ledger, t, decayPerSecond)
	ledger.score += math.max(0, weight)
	ledger.counts[reason] = (ledger.counts[reason] or 0) + 1
	return ledger.score
end

function Strikes.score(ledger: Ledger, t: number, decayPerSecond: number): number
	decay(ledger, t, decayPerSecond)
	return ledger.score
end

-- "speed x4, remote x2" for logs.
function Strikes.summary(ledger: Ledger): string
	local parts = {}
	for reason, n in ledger.counts do
		table.insert(parts, reason .. " x" .. n)
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

return Strikes
