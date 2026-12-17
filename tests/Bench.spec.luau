-- luau tests/Bench.spec.luau
-- Timing of the pure server logic that runs every tick, in a worst case
-- (6 players, 14 monsters, lots of noise and fires). Measured here in the
-- standalone Luau VM, which is the same interpreter Roblox servers run, so
-- the numbers are a fair estimate of the logic's own cost. They do NOT include
-- Roblox engine calls (raycasts, property writes, replication); measure those
-- with the MicroProfiler and server/Perf.luau in a live server.
--
-- Fails if a budget is blown, so a slow change is caught early.

local MonsterBrain = require("../src/shared/MonsterBrain")
local MonsterTypes = require("../src/shared/MonsterTypes")
local MovementCheck = require("../src/shared/MovementCheck")
local NightPlanner = require("../src/shared/NightPlanner")
local NightEvents = require("../src/shared/NightEvents")
local Config = require("../src/shared/Config")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local seed = 12345
local function rand(): number
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed / 2147483648
end

-- 6 players spread around camp, some lit, some sprinting.
local players: { MonsterBrain.PlayerObs } = {}
for i = 1, 6 do
	table.insert(players, {
		id = i,
		x = (rand() - 0.5) * 200,
		z = (rand() - 0.5) * 200,
		inLight = i % 3 == 0,
		flashlight = i % 2 == 0,
		shiningAt = false,
		sprinting = i == 1,
		groupSize = 1,
		isolated = i > 4,
	})
end
local noises: { MonsterBrain.Noise } = {}
for i = 1, 30 do
	table.insert(noises, { x = (rand() - 0.5) * 400, z = (rand() - 0.5) * 400, loudness = rand(), t = 99 + rand() })
end
local heat: { MonsterBrain.Heat } = {}
for i = 1, 8 do
	table.insert(heat, { x = (rand() - 0.5) * 100, z = (rand() - 0.5) * 100, radius = 18 })
end

local kinds = { "Watcher", "Watcher", "Watcher", "Watcher", "Crawler", "Crawler", "Crawler", "Crawler", "Mimic", "Mimic", "Watcher", "Crawler", "Mimic", "King" }
local brains = {}
for i, k in kinds do
	brains[i] = { brain = MonsterBrain.new(MonsterTypes.byId[k] :: any, 0), self = { x = (rand() - 0.5) * 500, z = (rand() - 0.5) * 500 } }
end

local function input(now: number, self: MonsterBrain.Point): MonsterBrain.Input
	return {
		now = now,
		night = 60,
		isNight = true,
		aggression = 1.75,
		fog = true,
		self = self,
		players = players,
		noises = noises,
		heat = heat,
		forcedTarget = nil,
		stalk = false,
		watchOnly = false,
		rng = rand,
	}
end

-- Monster brains: 14 monsters x 10 Hz.
local ticks = 3000
local t0 = os.clock()
for tick = 1, ticks do
	local now = 100 + tick * 0.1
	for _, b in brains do
		local intent = MonsterBrain.step(b.brain, input(now, b.self))
		-- drift so decisions keep changing
		if intent and (intent :: any).target then
			local tg = (intent :: any).target
			if typeof(tg) == "table" and tg.x then
				b.self.x += (tg.x - b.self.x) * 0.02
				b.self.z += (tg.z - b.self.z) * 0.02
			end
		end
	end
end
local brainSeconds = os.clock() - t0
local perStepUs = brainSeconds / (ticks * #brains) * 1e6
local brainMsPerSecond = perStepUs * #brains * (1 / Config.Monsters.TickRate) / 1000
print(string.format("  monster brain: %.2f us per decision -> %.3f ms of server time per second (14 monsters, 6 players)", perStepUs, brainMsPerSecond))
check(brainMsPerSecond < 10, "monster brains must stay under 10 ms of CPU per second (1%)")

-- Movement checks: 6 players x 4 Hz.
local S = Config.Security
local limits: MovementCheck.Limits = {
	maxSpeed = Config.Survival.SprintSpeed * S.SpeedTolerance + S.SpeedSlack,
	bufferSeconds = S.BufferSeconds,
	maxRiseSpeed = S.MaxRiseSpeed,
	riseBuffer = S.RiseBuffer,
	hoverHeight = S.HoverHeight,
	hoverSeconds = S.HoverSeconds,
}
local states = {}
for i = 1, 6 do
	states[i] = MovementCheck.new(0, 0, 0, 0, limits)
end
local samples = 200000
t0 = os.clock()
for n = 1, samples do
	local i = n % 6 + 1
	local t = n * 0.25 / 6
	MovementCheck.step(states[i], t * 20, 0, 0, t, 0, limits)
end
local mcUs = (os.clock() - t0) / samples * 1e6
print(string.format("  movement check: %.3f us per sample -> %.4f ms per second (6 players)", mcUs, mcUs * 6 * (1 / S.SampleInterval) / 1000))
check(mcUs < 20, "a movement sample must cost under 20 us")

-- Night planning happens once per day; it just has to be quick enough not to hitch.
local planner = NightPlanner.new(42, NightEvents.list, {
	totalNights = Config.Time.TotalNights,
	quietFirstNights = Config.Events.QuietFirstNights,
	baseChance = Config.Events.BaseChance,
	chancePerNight = Config.Events.ChancePerNight,
	maxChance = Config.Events.MaxChance,
	forceAfterQuietNights = Config.Events.ForceAfterQuietNights,
	recentWeatherMemory = Config.Events.RecentWeatherMemory,
	milestones = Config.Milestones,
})
t0 = os.clock()
for night = 1, 99 do
	planner:planNight(night, nil)
end
local planMs = (os.clock() - t0) / 99 * 1000
print(string.format("  night planning: %.3f ms per night", planMs))
check(planMs < 5, "planning a night must take under 5 ms")

if failures == 0 then
	print("Bench: ALL CHECKS PASSED")
else
	print(string.format("Bench: %d FAILURES", failures))
	error("Bench.spec failed")
end
