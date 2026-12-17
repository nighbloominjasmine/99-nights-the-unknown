--!strict
-- Scaling: how monsters and the cold get harder over the 99 nights. Pure
-- Luau, shared by the server (MonsterService, SurvivalService) and the
-- balance tests (tests/Balance.spec.luau), so the tested numbers are the
-- played numbers.

local Scaling = {}

-- 0 on night 0, 1 on the last night.
function Scaling.progress(night: number, totalNights: number): number
	return math.clamp(night / totalNights, 0, 1)
end

export type MonsterConfig = {
	HealthGrowth: number,
	DamageGrowth: number,
	SpeedGrowth: number,
	KingHealthPerPlayer: number,
}

export type MonsterStats = { health: number, damage: number, speedMult: number }

-- `kind` needs id, health and damage. `healthMult` / `speedMult` come from
-- spawn options (The Hunt's bigger Watcher, for example).
function Scaling.monster(
	kind: { id: string, health: number, damage: number },
	night: number,
	totalNights: number,
	players: number,
	M: MonsterConfig,
	healthMult: number?,
	speedMult: number?
): MonsterStats
	local progress = Scaling.progress(night, totalNights)
	local health = kind.health * (1 + progress * M.HealthGrowth) * (healthMult or 1)
	if kind.id == "King" then
		health += M.KingHealthPerPlayer * players
	elseif players > 1 then
		health *= 1 + (players - 1) * 0.15
	end
	return {
		health = health,
		damage = kind.damage * (1 + progress * M.DamageGrowth),
		speedMult = (1 + progress * M.SpeedGrowth) * (speedMult or 1),
	}
end

-- The warmth the body drifts toward outdoors at night (before fires).
-- `offset` is tonight's TempOffset from the NightPlanner (weather etc.).
function Scaling.nightAmbientWarmth(
	S: { NightAmbientWarmth: number, LateNightColdPenalty: number },
	night: number,
	totalNights: number,
	offset: number
): number
	return S.NightAmbientWarmth - S.LateNightColdPenalty * Scaling.progress(night, totalNights) + offset
end

return Scaling
