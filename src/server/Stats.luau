--!strict
-- Stats: gameplay services report what players do here ("Gathered_Wood",
-- "Kills_Crawler", "Revives", ...). ProgressionService installs the handler
-- that turns stats into XP, mission progress and achievements. Kept
-- dependency-free so any service can report without circular requires.
-- Only the server ever reports a stat; clients can't.

local Stats = {}

export type Handler = (player: Player, stat: string, amount: number) -> ()
export type MaxHandler = (player: Player, stat: string, value: number) -> ()

local addHandler: Handler? = nil
local maxHandler: MaxHandler? = nil

function Stats.setHandlers(add: Handler, max: MaxHandler)
	addHandler = add
	maxHandler = max
end

-- Adds to a lifetime counter.
function Stats.add(player: Player, stat: string, amount: number?)
	local h = addHandler
	local n = amount or 1
	if h and n > 0 and n == n then
		h(player, stat, n)
	end
end

-- Raises a "best" value (e.g. BestNight) if `value` is higher.
function Stats.max(player: Player, stat: string, value: number)
	local h = maxHandler
	if h and value == value then
		h(player, stat, value)
	end
end

return Stats
