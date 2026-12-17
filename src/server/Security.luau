--!strict
-- Security: one suspicion score per player (Shared/Strikes). Anything that
-- notices cheating calls Security.flag; a sustained score at
-- Config.Security.KickScore removes the player (or only logs, if KickEnabled
-- is false, and always in Studio). No dependencies on services, so anything can require it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Strikes = require(Shared.Strikes)

local Security = {}

local S = Config.Security
local ledgers: { [Player]: Strikes.Ledger } = {}
local kicked: { [Player]: boolean } = {}

local function ledgerFor(player: Player): Strikes.Ledger
	local l = ledgers[player]
	if not l then
		l = Strikes.new(os.clock())
		ledgers[player] = l
	end
	return l
end

-- `reason` is one of Config.Security.Weights' keys; `detail` goes to the log.
function Security.flag(player: Player, reason: string, detail: string?)
	if kicked[player] or not player.Parent then
		return
	end
	local weight = S.Weights[reason] or 1
	local ledger = ledgerFor(player)
	local score = Strikes.add(ledger, reason, weight, os.clock(), S.DecayPerSecond)
	warn(string.format("[Security] %s (%d): %s%s  score %.1f", player.Name, player.UserId, reason, if detail then " (" .. detail .. ")" else "", score))
	if score >= S.KickScore then
		local summary = Strikes.summary(ledger)
		-- Never kick in Studio: developers teleport and fly while testing.
		if S.KickEnabled and not RunService:IsStudio() then
			kicked[player] = true
			warn(string.format("[Security] Removing %s (%d): %s", player.Name, player.UserId, summary))
			player:Kick("You were removed for unusual activity. If this was a mistake (a very bad connection can cause it), please rejoin.")
		else
			warn(string.format("[Security] %s (%d) reached the kick score (kicking disabled): %s", player.Name, player.UserId, summary))
			ledger.score = 0
		end
	end
end

function Security.score(player: Player): number
	local l = ledgers[player]
	return if l then Strikes.score(l, os.clock(), S.DecayPerSecond) else 0
end

Players.PlayerRemoving:Connect(function(player)
	ledgers[player] = nil
	kicked[player] = nil
end)

return Security
