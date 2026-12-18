--!strict
-- Held: what a survivor visibly holds, and the shape of a swing. Pure Luau
-- (tested in tests/Held.spec.luau). The server decides what you hold (from
-- what you own and what you just did); every client draws it.

local Held = {}

-- Shown when you're not doing anything in particular: the first one you own.
Held.Priority = { "Spear", "StoneAxe", "StonePickaxe" }

export type Owns = (itemId: string) -> boolean

-- How long each swing lasts (seconds).
Held.Duration = {
	chop = 0.45,
	mine = 0.55,
	stab = 0.32,
	punch = 0.28,
	pull = 0.45,
} :: { [string]: number }

-- `action` is what you swung at: "Tree", "Rock", "FiberBush" or "Monster".
-- Returns the item in your hand for it (nil = bare hand) and the swing kind.
function Held.forAction(action: string, owns: Owns): (string?, string)
	if action == "Tree" then
		if owns("StoneAxe") then
			return "StoneAxe", "chop"
		end
		return nil, "punch"
	elseif action == "Rock" then
		if owns("StonePickaxe") then
			return "StonePickaxe", "mine"
		end
		return nil, "punch"
	elseif action == "FiberBush" then
		return nil, "pull"
	elseif action == "Monster" then
		if owns("Spear") then
			return "Spear", "stab"
		end
		return nil, "punch"
	end
	return nil, "punch"
end

function Held.default(owns: Owns): string?
	for _, id in Held.Priority do
		if owns(id) then
			return id
		end
	end
	return nil
end

-- After the backpack changes: keep what's in hand if you still own it.
function Held.keep(current: string?, owns: Owns): string?
	if current and current ~= "" and owns(current) then
		return current
	end
	return Held.default(owns)
end

local function smooth(a: number, b: number, t: number): number
	t = math.clamp(t, 0, 1)
	t = t * t * (3 - 2 * t)
	return a + (b - a) * t
end

-- The arm's pose `t` seconds into a swing:
--   pitch: shoulder angle in radians (positive swings the arm forward/up)
--   reach: how far the shoulder pushes forward (studs)
-- Both are 0 before the swing starts and once it's over.
function Held.pose(kind: string, t: number): (number, number)
	local d = Held.Duration[kind] or 0.3
	if t <= 0 or t >= d then
		return 0, 0
	end
	local f = t / d
	if kind == "chop" or kind == "mine" then
		-- Wind up overhead, strike down past level, recover.
		local top = if kind == "mine" then 2.9 else 2.6
		if f < 0.3 then
			return smooth(0, top, f / 0.3), 0
		elseif f < 0.55 then
			return smooth(top, 0.35, (f - 0.3) / 0.25), smooth(0, 0.35, (f - 0.3) / 0.25)
		end
		return smooth(0.35, 0, (f - 0.55) / 0.45), smooth(0.35, 0, (f - 0.55) / 0.45)
	elseif kind == "stab" or kind == "punch" then
		-- Draw back a little, thrust, return.
		local thrust = if kind == "stab" then 1.0 else 0.6
		if f < 0.25 then
			return smooth(0, 0.9, f / 0.25), smooth(0, -0.2, f / 0.25)
		elseif f < 0.5 then
			return smooth(0.9, 1.45, (f - 0.25) / 0.25), smooth(-0.2, thrust, (f - 0.25) / 0.25)
		end
		return smooth(1.45, 0, (f - 0.5) / 0.5), smooth(thrust, 0, (f - 0.5) / 0.5)
	elseif kind == "pull" then
		-- Reach forward and down, then yank back.
		if f < 0.45 then
			return smooth(0, 0.9, f / 0.45), smooth(0, 0.3, f / 0.45)
		end
		return smooth(0.9, -0.35, (f - 0.45) / 0.3) * (1 - smooth(0, 1, (f - 0.75) / 0.25)), smooth(0.3, 0, (f - 0.45) / 0.55)
	end
	return 0, 0
end

return Held
