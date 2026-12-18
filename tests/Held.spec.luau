-- luau tests/Held.spec.luau
local Held = require("../src/shared/Held")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local function owner(list: { string }): (string) -> boolean
	local set = {}
	for _, id in list do
		set[id] = true
	end
	return function(id: string): boolean
		return set[id] == true
	end
end

local none = owner({})
local all = owner({ "Spear", "StoneAxe", "StonePickaxe" })
local axeOnly = owner({ "StoneAxe" })

-- What's in hand for each action
local item, kind = Held.forAction("Tree", all)
check(item == "StoneAxe" and kind == "chop", "axe chops trees")
item, kind = Held.forAction("Rock", all)
check(item == "StonePickaxe" and kind == "mine", "pickaxe mines rocks")
item, kind = Held.forAction("Monster", all)
check(item == "Spear" and kind == "stab", "spear stabs monsters")
item, kind = Held.forAction("FiberBush", all)
check(item == nil and kind == "pull", "bare hands pull fibre")
item, kind = Held.forAction("Tree", none)
check(item == nil and kind == "punch", "no axe: punch the tree")
item, kind = Held.forAction("Monster", axeOnly)
check(item == nil and kind == "punch", "an axe isn't a weapon here: punch")
item, kind = Held.forAction("Nonsense", all)
check(item == nil and kind == "punch", "unknown action: empty hand")

-- Never shows something you don't own
for _, action in { "Tree", "Rock", "FiberBush", "Monster", "x" } do
	local i = Held.forAction(action, none)
	check(i == nil, "owns nothing, holds nothing: " .. action)
end

-- Default and keep
check(Held.default(all) == "Spear", "spear first")
check(Held.default(axeOnly) == "StoneAxe", "axe when it's all you have")
check(Held.default(none) == nil, "nothing to hold")
check(Held.keep("StonePickaxe", all) == "StonePickaxe", "keep what you still own")
check(Held.keep("StonePickaxe", axeOnly) == "StoneAxe", "lost it: fall back")
check(Held.keep("", axeOnly) == "StoneAxe", "empty hand picks the default")
check(Held.keep(nil, none) == nil, "nothing stays nothing")

-- Swing curves: start and end at rest, stay in a sane range, and each kind
-- actually moves the arm.
for k, d in Held.Duration do
	local p0, r0 = Held.pose(k, 0)
	local p1, r1 = Held.pose(k, d)
	check(p0 == 0 and r0 == 0, k .. " starts at rest")
	check(p1 == 0 and r1 == 0, k .. " ends at rest")
	local maxPitch = 0
	local prevP, prevR = 0, 0
	local biggestJump = 0
	for i = 1, 200 do
		local p, r = Held.pose(k, d * i / 200)
		check(p == p and r == r, k .. " never NaN")
		check(p >= -0.5 and p <= 3.1, k .. " pitch in range")
		check(r >= -0.5 and r <= 1.2, k .. " reach in range")
		maxPitch = math.max(maxPitch, p)
		biggestJump = math.max(biggestJump, math.abs(p - prevP), math.abs(r - prevR))
		prevP, prevR = p, r
	end
	check(maxPitch > 0.8, k .. " lifts the arm")
	check(biggestJump < 0.25, k .. " is smooth (no jump bigger than 0.25 rad per 1/200 of the swing)")
end
local top = 0
for i = 1, 100 do
	top = math.max(top, (Held.pose("chop", Held.Duration.chop * i / 100)))
end
check(top > 2.3, "a chop goes overhead")
check(Held.pose("chop", -1) == 0, "negative time is rest")

if failures > 0 then
	error(failures .. " Held check(s) failed")
end
print("Held: all checks passed")
