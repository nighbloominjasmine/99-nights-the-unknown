--!strict
-- Fx: tells nearby clients that something audible/visible happened at a
-- spot ("Chop", "TrapSnap", "Slam", ...). Clients pick the sound and the
-- particles (FxController). Purely cosmetic: nothing gameplay depends on it,
-- and only players within earshot are sent the event.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Fx = {}

local RANGE = 350
local remote: RemoteEvent? = nil

local function getRemote(): RemoteEvent
	local r = remote
	if not r then
		r = Remotes.get("Fx")
		remote = r
	end
	return r :: RemoteEvent
end

-- `data` is small and optional (e.g. { r = radius }).
function Fx.emit(kind: string, position: Vector3, data: { [string]: any }?)
	local r = getRemote()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - position).Magnitude <= RANGE then
			r:FireClient(player, kind, position, data)
		end
	end
end

-- Only for the player who did it (crafting, eating).
function Fx.emitTo(player: Player, kind: string, position: Vector3?, data: { [string]: any }?)
	getRemote():FireClient(player, kind, position, data)
end

return Fx
