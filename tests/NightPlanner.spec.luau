-- Runs under the standalone Luau CLI:  luau tests/NightPlanner.spec.luau
-- Simulates full 99-night runs across many seeds and checks the planner's
-- guarantees. Config.luau is plain data, so it is loaded directly.

local NightPlanner = require("../src/shared/NightPlanner")
local NightEvents = require("../src/shared/NightEvents")
local Config = require("../src/shared/Config")

local settings = {
	totalNights = Config.Time.TotalNights,
	quietFirstNights = Config.Events.QuietFirstNights,
	baseChance = Config.Events.BaseChance,
	chancePerNight = Config.Events.ChancePerNight,
	maxChance = Config.Events.MaxChance,
	forceAfterQuietNights = Config.Events.ForceAfterQuietNights,
	recentWeatherMemory = Config.Events.RecentWeatherMemory,
	milestones = Config.Milestones,
}

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		if failures <= 20 then
			print("FAIL: " .. msg)
		end
	end
end

local SEEDS = 2000
local eventCounts: { [string]: number } = {}
local eventNights = 0
local distinctRuns: { [string]: boolean } = {}
local distinctRunCount = 0

for seed = 1, SEEDS do
	local planner = NightPlanner.new(seed * 7919, NightEvents.list, settings)
	local plans = {}
	local runKey = {}
	for n = 1, settings.totalNights do
		local plan = planner:planNight(n)
		plans[n] = plan
		table.insert(runKey, plan.signature)
		local prev = plans[n - 1]
		local where = string.format("seed %d night %d", seed, n)

		if n == 1 then
			check(plan.eventId == nil, where .. ": night 1 must be quiet")
		end
		if prev then
			check(plan.signature ~= prev.signature, where .. ": same signature as previous night " .. plan.signature)
			if plan.eventId and prev.eventId then
				check(plan.eventId ~= prev.eventId, where .. ": event repeated two nights in a row " .. plan.eventId)
			end
			if prev.eventId == "FINAL_WARNING" then
				check(prev.warnsOf ~= nil and plan.eventId == prev.warnsOf, where .. ": FINAL_WARNING did not come true")
			end
		end
		if plan.eventId then
			local def = NightEvents.byId[plan.eventId]
			check(def ~= nil, where .. ": unknown event " .. plan.eventId)
			check(def.available, where .. ": unavailable event chosen " .. plan.eventId)
			if not plan.scripted then
				check(n >= def.minNight, where .. ": event before its minNight " .. plan.eventId)
			end
			eventCounts[plan.eventId] = (eventCounts[plan.eventId] or 0) + 1
			eventNights += 1
		end
		if plan.eventId == "FINAL_WARNING" then
			check(plan.warnsOf ~= nil and plan.warnsOf ~= "FINAL_WARNING", where .. ": warning has no valid target")
		end
		local milestone = settings.milestones[n]
		if milestone and milestone.forcedEvent then
			check(plan.eventId == milestone.forcedEvent, where .. ": milestone event overridden")
		end
		if milestone and milestone.weather then
			check(plan.profile.weather == milestone.weather, where .. ": milestone weather overridden")
		end
		if n >= 3 then
			local quiet = plan.eventId == nil and plans[n - 1].eventId == nil and plans[n - 2].eventId == nil
			check(not quiet or n <= 3, where .. ": three quiet nights in a row")
		end
		check(plan.profile.fogDensity > 0 and plan.profile.fogDensity < 1, where .. ": fog out of range")
	end
	local key = table.concat(runKey, ",")
	if not distinctRuns[key] then
		distinctRuns[key] = true
		distinctRunCount += 1
	end
end

-- Eligibility: with nobody in camp, THE MISSING SURVIVOR is never picked at
-- random (scripted or warned nights are handled by the server instead).
local vetoed = 0
for seed = 1, 500 do
	local planner = NightPlanner.new(seed * 104729, NightEvents.list, settings)
	local lockedNext: string? = nil
	for n = 1, settings.totalNights do
		local plan = planner:planNight(n, function(id: string): boolean
			return id ~= "MISSING_SURVIVOR"
		end)
		if plan.eventId == "MISSING_SURVIVOR" and lockedNext ~= "MISSING_SURVIVOR" then
			vetoed += 1
		end
		if plan.warnsOf == "MISSING_SURVIVOR" then
			vetoed += 1
		end
		lockedNext = plan.warnsOf
	end
end
check(vetoed == 0, "ineligible event was chosen " .. vetoed .. " times")

-- Same seed must reproduce the same run.
local a = NightPlanner.new(42, NightEvents.list, settings)
local b = NightPlanner.new(42, NightEvents.list, settings)
for n = 1, 99 do
	check(a:planNight(n).signature == b:planNight(n).signature, "seed 42 not deterministic at night " .. n)
end

print(string.format("Simulated %d runs x 99 nights", SEEDS))
print(string.format("Distinct runs: %d / %d", distinctRunCount, SEEDS))
print(string.format("Nights with an event: %.1f%%", eventNights / (SEEDS * 99) * 100))
local ids = {}
for id in eventCounts do
	table.insert(ids, id)
end
table.sort(ids)
for _, id in ids do
	print(string.format("  %-18s %5.1f%% of event nights", id, eventCounts[id] / eventNights * 100))
end

if failures > 0 then
	print(string.format("%d CHECKS FAILED", failures))
	error("NightPlanner spec failed")
end
print("ALL CHECKS PASSED")
