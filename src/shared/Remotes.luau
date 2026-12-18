--!strict
-- Single place that names every RemoteEvent. The server creates them; clients
-- wait for them. Server handlers must validate every argument: the client is
-- never trusted.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NAMES = {
	"Announce", -- server -> clients: big cinematic banner {title, subtitle, style}
	"Notify", -- server -> clients: small toast {text, kind}
	"SetSprint", -- client -> server: (wantsSprint: boolean)
	"ToggleFlashlight", -- client -> server: ()
	-- Stage 2
	"InventorySync", -- server -> client: {items, used, max}
	"StorageSync", -- server -> clients: {items, used, max} (shared camp storage)
	"RequestSync", -- client -> server: () ask for fresh snapshots
	"UseItem", -- client -> server: (itemId: string)
	"Craft", -- client -> server: (recipeId: string)
	"StorageAction", -- client -> server: ("deposit" | "withdraw", itemId, amount)
	"Gather", -- client -> server: (node: Instance)
	"GatherResult", -- server -> client: {node, item, amount, remaining}
	"PlaceStructure", -- client -> server: (buildableId, position: Vector3, yaw: number)
	-- Stage 3
	"Attack", -- client -> server: (monsterRoot: BasePart)
	-- Stage 4
	"DownedAction", -- client -> server: ("selfrevive" | "giveup")
	"PartyAction", -- client -> server: ("invite" | "accept" | "decline" | "leave" | "kick", userId?)
	"PartySync", -- server -> client: {partyId?, leader?, members, invites}
	"TradeAction", -- client -> server: ("request" | "accept" | "decline" | "offer" | "ready" | "cancel", ...)
	"TradeSync", -- server -> client: trade state, or nil when closed
	"Ping", -- client -> server: (position: Vector3)
	"PingShow", -- server -> clients: {position, from (userId)}
	-- Stage 5
	"ProfileSync", -- server -> client: level, xp, stats, achievements, missions, cosmetics
	"XpGain", -- server -> client: {amount, reason}
	"EquipCosmetic", -- client -> server: (slot, cosmeticId)
	"MissionAction", -- client -> server: ("reroll", slotIndex)
	-- Stage 6
	"Fx", -- server -> client: (kind, position, data?) sound + visual cue
	"SaveSettings", -- client -> server: settings table (sanitized, saved in the profile)
	-- Stage 7
	"ShopAction", -- client -> server: ("buy", shopItemId)
	"ShopSync", -- server -> client: {items = {id, onSale, price?, owned, total}, canBuy}
	-- Lobby
	"LobbyAction", -- client -> server (lobby): ("seats", n) | ("go") | ("leave")
	"LobbySync", -- server -> clients (lobby): {trucks = {id, members, size, seconds?, launching}}
	"LobbyDepart", -- server -> client (lobby): (truckId) your truck is leaving now
	"ReturnToLobby", -- client -> server (forest): ()
	-- After Stage 8
	"ShowPage", -- server -> client: (pageId) open a diary page you just picked up
	"RunEnd", -- server -> client: {escaped, night, stats, crew} the ending's result screen
}

-- Each place creates only its own remotes, so nothing a client can fire goes
-- unheard (unheard events queue up on the server).
local LOBBY = { "Notify", "LobbyAction", "LobbySync", "LobbyDepart" }
local LOBBY_ONLY = { LobbyAction = true, LobbySync = true, LobbyDepart = true }

local Remotes = {}

local folder: Folder? = nil

-- `place` is "lobby" in the lobby place; the forest calls it with nothing.
function Remotes.init(place: string?)
	assert(RunService:IsServer(), "Remotes.init is server-only")
	local list = LOBBY
	if place ~= "lobby" then
		list = {}
		for _, name in NAMES do
			if not LOBBY_ONLY[name] then
				table.insert(list, name)
			end
		end
	end
	local f = ReplicatedStorage:FindFirstChild("Remotes") :: Folder?
	if not f then
		local created = Instance.new("Folder")
		created.Name = "Remotes"
		created.Parent = ReplicatedStorage
		f = created
	end
	for _, name in list do
		if not (f :: Folder):FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = f
		end
	end
	folder = f
end

function Remotes.get(name: string): RemoteEvent
	if not folder then
		folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
	end
	return (folder :: Folder):WaitForChild(name) :: RemoteEvent
end

return Remotes
