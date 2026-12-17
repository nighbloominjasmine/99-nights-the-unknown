--!strict
-- Guard: the only way server code listens to a client -> server remote.
--
--   Guard.connect("Craft", 6, function(player, recipeId) ... end)
--
-- Every request is rate-limited per player before the handler sees it, and
-- the handler runs protected: malformed arguments that make it error are
-- dropped (and count as a small strike) instead of breaking anything. Handlers must
-- still validate every argument; Guard only stops floods and crashes.
-- tools/audit-remotes.py checks that every client -> server remote in
-- Shared/Remotes goes through here, exactly once.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local RateLimiter = require(script.Parent.RateLimiter)
local Security = require(script.Parent.Security)

local Guard = {}

local MAX_ARGS = 8

type Handler = (Player, ...any) -> ()

function Guard.connect(name: string, perSecond: number, handler: Handler): RBXScriptConnection
	local limiter = RateLimiter.new(perSecond)
	local lastSpamFlag: { [Player]: number } = {}
	local lastErrorFlag: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player)
		limiter:forget(player)
		lastSpamFlag[player] = nil
		lastErrorFlag[player] = nil
	end)
	return Remotes.get(name).OnServerEvent:Connect(function(player: Player, ...: any)
		if select("#", ...) > MAX_ARGS then
			Security.flag(player, "error", name .. ": too many arguments")
			return
		end
		if not limiter:allow(player) then
			local now = os.clock()
			if now - (lastSpamFlag[player] or 0) >= 1 then
				lastSpamFlag[player] = now
				Security.flag(player, "spam", name)
			end
			return
		end
		local ok, err = pcall(handler, player, ...)
		if not ok then
			-- Could be a cheat sending junk, or a bug in our handler: log every
			-- time, but strike at most once per 5 s so a bug can't get an
			-- honest player removed.
			local now = os.clock()
			if now - (lastErrorFlag[player] or 0) >= 5 then
				lastErrorFlag[player] = now
				Security.flag(player, "error", name .. ": " .. tostring(err))
			else
				warn("[Guard] " .. name .. " failed for " .. player.Name .. ": " .. tostring(err))
			end
		end
	end)
end

return Guard
