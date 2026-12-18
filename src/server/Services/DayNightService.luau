--!strict
-- DayNightService: the authoritative clock.
--
-- Publishes only a few Workspace attributes per phase change:
--   Phase ("Day" | "Night"), PhaseStart (server time), PhaseDuration,
--   Day (current day/night number), Completed (after night 99).
-- Clients derive the sky clock from these, so there is no per-frame traffic.
--
-- Studio only: set Workspace attribute DebugSkipPhase = true while play
-- testing to jump to the next phase, or DebugEnding = true to jump straight
-- to the dawn of day 100 (the ending).

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Signal = require(Shared.Signal)
local Remotes = require(Shared.Remotes)

local DayNightService = {
	DayStarted = Signal.new() :: Signal.Signal<number>, -- (day)
	NightStarted = Signal.new() :: Signal.Signal<number>, -- (night)
	NightEnded = Signal.new() :: Signal.Signal<number>, -- (night survived)
	RunCompleted = Signal.new() :: Signal.Signal<()>,
}

local notify: RemoteEvent
local skipToEnd = false

local function wantsEnding(): boolean
	if not skipToEnd and RunService:IsStudio() and Workspace:GetAttribute("DebugEnding") == true then
		Workspace:SetAttribute("DebugEnding", false)
		skipToEnd = true
	end
	return skipToEnd
end

function DayNightService.init()
	notify = Remotes.get("Notify")
	Workspace:SetAttribute("Phase", "Day")
	Workspace:SetAttribute("PhaseStart", Workspace:GetServerTimeNow())
	Workspace:SetAttribute("PhaseDuration", Config.Time.DayLength)
	Workspace:SetAttribute("Day", 1)
	Workspace:SetAttribute("Completed", false)
end

function DayNightService.getPhase(): string
	return Workspace:GetAttribute("Phase") :: string
end

function DayNightService.getDay(): number
	return Workspace:GetAttribute("Day") :: number
end

function DayNightService.isNight(): boolean
	return Workspace:GetAttribute("Phase") == "Night"
end

-- Waits out a phase, firing the dusk warning and honouring the Studio skip.
local function runPhase(phase: string, day: number, duration: number)
	Workspace:SetAttribute("Day", day)
	Workspace:SetAttribute("PhaseDuration", duration)
	Workspace:SetAttribute("PhaseStart", Workspace:GetServerTimeNow())
	Workspace:SetAttribute("Phase", phase)

	local started = os.clock()
	local warned = false
	while os.clock() - started < duration do
		task.wait(0.25)
		local remaining = duration - (os.clock() - started)
		if phase == "Day" and not warned and remaining <= Config.Time.DuskWarningSeconds then
			warned = true
			notify:FireAllClients({ text = "The sun is setting. Get back to the fire.", kind = "warning" })
		end
		if RunService:IsStudio() and Workspace:GetAttribute("DebugSkipPhase") == true then
			Workspace:SetAttribute("DebugSkipPhase", false)
			break
		end
		if wantsEnding() then
			break
		end
	end
end

function DayNightService.start()
	task.spawn(function()
		for day = 1, Config.Time.TotalNights do
			if wantsEnding() then
				break
			end
			DayNightService.DayStarted:Fire(day)
			runPhase("Day", day, Config.Time.DayLength)
			if wantsEnding() then
				break
			end
			DayNightService.NightStarted:Fire(day)
			runPhase("Night", day, Config.Time.NightLength)
			DayNightService.NightEnded:Fire(day)
		end
		if skipToEnd then
			Workspace:SetAttribute("Day", Config.Time.TotalNights)
		end
		-- Run complete: the dawn of day 100 never ends. EndingService takes it
		-- from here (the radio call, the landing pad, the helicopter).
		Workspace:SetAttribute("Phase", "Day")
		Workspace:SetAttribute("PhaseStart", Workspace:GetServerTimeNow())
		Workspace:SetAttribute("PhaseDuration", 1e9)
		Workspace:SetAttribute("Completed", true)
		DayNightService.RunCompleted:Fire()
	end)
end

return DayNightService
