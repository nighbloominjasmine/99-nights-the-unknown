--!strict
-- Damage: the one door every source of player damage goes through (monsters,
-- cold, hunger). DownedService installs a handler so that "lethal" damage
-- knocks a player down instead of killing them. Kept dependency-free so any
-- service can require it without circular requires.

local Damage = {}

export type Handler = (player: Player, humanoid: Humanoid, amount: number, cause: string) -> ()

local handler: Handler? = nil

function Damage.setHandler(h: Handler)
	handler = h
end

function Damage.apply(player: Player, amount: number, cause: string)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or amount <= 0 then
		return
	end
	-- Aboard the rescue helicopter: nothing in the forest can reach you now.
	if player:GetAttribute("Rescued") == true then
		return
	end
	local h = handler
	if h then
		h(player, humanoid, amount, cause)
	else
		humanoid:TakeDamage(amount)
	end
end

-- Downed players can't fight, gather, build or craft.
function Damage.isDown(player: Player): boolean
	return player:GetAttribute("Downed") == true
end

return Damage
