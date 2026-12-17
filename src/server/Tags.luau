--!strict
-- Tags: cached CollectionService lists for tags the server reads every tick
-- (HeatSource, ArtificialLight, BearTrap, SpikeFence). GetTagged builds a new
-- table on every call; at 10 Hz x 14 monsters that is thousands of throwaway
-- tables a second. These lists are kept up to date by the tag signals instead.
-- Treat the returned list as read-only.

local CollectionService = game:GetService("CollectionService")

local Tags = {}

local lists: { [string]: { Instance } } = {}
local index: { [string]: { [Instance]: number } } = {}

local function track(tag: string): { Instance }
	local list: { Instance } = {}
	local pos: { [Instance]: number } = {}
	lists[tag] = list
	index[tag] = pos
	local function add(inst: Instance)
		if not pos[inst] then
			table.insert(list, inst)
			pos[inst] = #list
		end
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(add)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst: Instance)
		local i = pos[inst]
		if i then
			-- Swap-remove keeps it O(1).
			local last = list[#list]
			list[i] = last
			pos[last] = i
			list[#list] = nil
			pos[inst] = nil
		end
	end)
	for _, inst in CollectionService:GetTagged(tag) do
		add(inst)
	end
	return list
end

function Tags.get(tag: string): { Instance }
	return lists[tag] or track(tag)
end

return Tags
