--!strict
-- Levels and XP. Pure Luau (tested in tests/Progression.spec.luau).
--
-- XP is stored as one lifetime total; the level is derived from it, so a
-- level can never disagree with the XP behind it.

local Progression = {}

Progression.MaxLevel = 100

-- XP needed to go from `level` to `level + 1`.
function Progression.need(level: number): number
	return math.floor(100 + 35 * (level - 1) + 4 * (level - 1) ^ 1.5)
end

-- Total XP needed to *reach* `level` (level 1 = 0).
function Progression.totalFor(level: number): number
	local total = 0
	for l = 1, math.min(level, Progression.MaxLevel) - 1 do
		total += Progression.need(l)
	end
	return total
end

-- Returns level, XP into the current level, XP needed for the next one
-- (need = 0 at max level).
function Progression.fromXp(xp: number): (number, number, number)
	if xp ~= xp or xp < 0 then
		xp = 0
	end
	local level = 1
	local remaining = math.floor(xp)
	while level < Progression.MaxLevel do
		local n = Progression.need(level)
		if remaining < n then
			return level, remaining, n
		end
		remaining -= n
		level += 1
	end
	return Progression.MaxLevel, remaining, 0
end

-- XP rewards in one place so they are easy to balance.
Progression.Rewards = {
	NightSurvivedBase = 40,
	NightSurvivedPerNight = 2, -- later nights are worth more
	CleanNightBonus = 20, -- survived without being downed
	EventNightBonus = 25,
	Revive = 30,
	Rescue = 40,
	KillWatcher = 30,
	KillCrawler = 15,
	KillMimic = 35,
	KillKing = 400,
	Build = 3,
	Craft = 4,
	Gather = 1, -- per item
	Clue = 60,
	RunComplete = 2000,
	Hunt = 12, -- a deer or a hare
	Page = 120, -- a diary page found for the first time
	Place = 80, -- a place discovered for the first time
	Escape = 1500, -- on the helicopter on day 100
	LureFollowed = 40,
}

return Progression
