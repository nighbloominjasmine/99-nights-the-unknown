--!strict
-- InventoryClient: the client's read-only copy of its backpack and the camp
-- storage, plus a shared "mode" flag (normal / building) so controllers don't
-- fight over the same inputs. Nothing here is trusted by the server.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)
local Signal = require(Shared.Signal)

export type Snapshot = { items: { [string]: number }, used: number, max: number }

local InventoryClient = {
	backpack = { items = {}, used = 0, max = 20 } :: Snapshot,
	storage = { items = {}, used = 0, max = 0 } :: Snapshot,
	building = false,
	BackpackChanged = Signal.new() :: Signal.Signal<()>,
	StorageChanged = Signal.new() :: Signal.Signal<()>,
}

local function read(payload: any): Snapshot?
	if typeof(payload) ~= "table" or typeof(payload.items) ~= "table" then
		return nil
	end
	local items: { [string]: number } = {}
	for k, v in payload.items do
		if typeof(k) == "string" and typeof(v) == "number" then
			items[k] = v
		end
	end
	return {
		items = items,
		used = if typeof(payload.used) == "number" then payload.used else 0,
		max = if typeof(payload.max) == "number" then payload.max else 0,
	}
end

function InventoryClient.count(id: string): number
	return InventoryClient.backpack.items[id] or 0
end

function InventoryClient.canAfford(cost: { [string]: number }): boolean
	for id, n in cost do
		if InventoryClient.count(id) < n then
			return false
		end
	end
	return true
end

function InventoryClient.init()
	Remotes.get("InventorySync").OnClientEvent:Connect(function(payload: any)
		local snap = read(payload)
		if snap then
			InventoryClient.backpack = snap
			InventoryClient.BackpackChanged:Fire()
		end
	end)
	Remotes.get("StorageSync").OnClientEvent:Connect(function(payload: any)
		local snap = read(payload)
		if snap then
			InventoryClient.storage = snap
			InventoryClient.StorageChanged:Fire()
		end
	end)
end

function InventoryClient.start()
	Remotes.get("RequestSync"):FireServer()
end

return InventoryClient
