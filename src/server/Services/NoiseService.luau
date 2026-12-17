--!strict
-- NoiseService: every loud thing players do (sprinting, chopping, building,
-- fighting) is recorded here for a few seconds. Monsters within earshot
-- (MonsterBrain: hearing x loudness) come to investigate.

local NoiseService = {}

export type Noise = { x: number, z: number, loudness: number, t: number }

local KEEP_SECONDS = 12
local MAX_NOISES = 64
local noises: { Noise } = {}

-- loudness: 0.3 = quiet, 1 = sprinting, 2+ = very loud
function NoiseService.emit(position: Vector3, loudness: number)
	table.insert(noises, { x = position.X, z = position.Z, loudness = loudness, t = os.clock() })
	if #noises > MAX_NOISES then
		table.remove(noises, 1)
	end
end

function NoiseService.recent(): { Noise }
	local cutoff = os.clock() - KEEP_SECONDS
	while #noises > 0 and noises[1].t < cutoff do
		table.remove(noises, 1)
	end
	return noises
end

return NoiseService
