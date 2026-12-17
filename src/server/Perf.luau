--!strict
-- Perf: measures the server's recurring loops.
--
--   local tick = Perf.wrap("MonsterService.tick", tick)
--
-- Each wrapped call shows up as a labelled block in the MicroProfiler
-- (Ctrl+F6 in Studio, or the Developer Console on a live server), and its
-- time is added to a running total. In Studio, or on a live server when the
-- Workspace attribute PerfReport is true, a table of average and worst
-- milliseconds per loop is printed every 30 s.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Perf = {}

type Stat = { calls: number, total: number, worst: number }
local stats: { [string]: Stat } = {}
local REPORT_SECONDS = 30

-- Loops return nothing, so the wrapper doesn't either.
function Perf.wrap(name: string, fn: (...any) -> ()): (...any) -> ()
	local stat: Stat = { calls = 0, total = 0, worst = 0 }
	stats[name] = stat
	return function(...: any)
		debug.profilebegin(name)
		local t0 = os.clock()
		local ok, err = pcall(fn, ...)
		local elapsed = os.clock() - t0
		debug.profileend() -- always balanced, even when fn errors
		stat.calls += 1
		stat.total += elapsed
		if elapsed > stat.worst then
			stat.worst = elapsed
		end
		if not ok then
			error(err, 0)
		end
	end
end

-- Average and worst milliseconds per loop since the last report.
function Perf.report(): string
	local names = {}
	for name in stats do
		table.insert(names, name)
	end
	table.sort(names)
	local lines = { "[Perf] loop                         calls   avg ms  worst ms" }
	for _, name in names do
		local s = stats[name]
		if s.calls > 0 then
			table.insert(lines, string.format("[Perf] %-28s %6d %8.3f %9.3f", name, s.calls, s.total / s.calls * 1000, s.worst * 1000))
		end
		s.calls, s.total, s.worst = 0, 0, 0
	end
	return table.concat(lines, "\n")
end

function Perf.start()
	if not RunService:IsStudio() and Workspace:GetAttribute("PerfReport") == nil then
		Workspace:SetAttribute("PerfReport", false)
	end
	task.spawn(function()
		while true do
			task.wait(REPORT_SECONDS)
			if RunService:IsStudio() or Workspace:GetAttribute("PerfReport") == true then
				print(Perf.report())
			end
		end
	end)
end

return Perf
