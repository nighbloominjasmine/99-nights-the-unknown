--!strict
-- HeldItemService: what each survivor visibly holds, and their swings.
-- Sets attributes on the character that every client draws (PoseController):
--   Held       item id in hand ("" = bare hand)
--   Swing      a counter, +1 for each real (server-accepted) swing
--   SwingKind  chop | mine | stab | punch | pull
-- Only the server sets them; it's cosmetic, but it only ever shows an item
-- you actually own and swings the server accepted.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Held = require(Shared.Held)

local InventoryService = require(script.Parent.InventoryService)

local HeldItemService = {}

local function ownsFor(player: Player): Held.Owns
	local items = InventoryService.get(player)
	return function(id: string): boolean
		return items ~= nil and (items[id] or 0) > 0
	end
end

local function refresh(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local current = character:GetAttribute("Held")
	local keep = Held.keep(if typeof(current) == "string" then current else nil, ownsFor(player))
	character:SetAttribute("Held", keep or "")
end

-- Called after a gather or attack the server accepted. `action` is the
-- node kind ("Tree", "Rock", "FiberBush") or "Monster".
function HeldItemService.acted(player: Player, action: string)
	local character = player.Character
	if not character then
		return
	end
	local item, kind = Held.forAction(action, ownsFor(player))
	character:SetAttribute("Held", item or "")
	character:SetAttribute("SwingKind", kind)
	local n = character:GetAttribute("Swing")
	character:SetAttribute("Swing", (if typeof(n) == "number" then n else 0) + 1)
end

function HeldItemService.start()
	InventoryService.Changed:Connect(refresh)
	local function watch(player: Player)
		player.CharacterAdded:Connect(function()
			task.defer(refresh, player)
		end)
		if player.Character then
			refresh(player)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return HeldItemService
