-- luau tests/SoundCues.spec.luau
local SoundCues = require("../src/shared/SoundCues")
local Config = require("../src/shared/Config")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

-- The bundled files, as listed in the Roblox client's manifest (content\sounds).
local MANIFEST = {
	"action_falling.ogg", "action_footsteps_plastic.mp3", "action_get_up.mp3", "action_jump.mp3",
	"action_jump_land.mp3", "action_swim.mp3", "impact_explosion_03.mp3", "impact_water.mp3",
	"oof.ogg", "ouch.ogg", "volume_slider.ogg",
}
for name, path in SoundCues.Builtin do
	local file = string.match(path, "^rbxasset://sounds/(.+)$")
	check(file ~= nil and table.find(MANIFEST, file) ~= nil, "builtin " .. name .. " is a real client file: " .. path)
end

local keys: { [string]: string } = {}
local count = 0
for name, c in SoundCues.list do
	count += 1
	check(table.find(SoundCues.Groups, c.group) ~= nil, name .. " has a known group")
	check(c.volume > 0 and c.volume <= 1, name .. " volume in (0, 1]")
	check(#c.speed == 2 and c.speed[1] > 0 and c.speed[1] <= c.speed[2], name .. " speed range valid")
	if c.default then
		local known = false
		for _, path in SoundCues.Builtin do
			if path == c.default then
				known = true
			end
		end
		check(known, name .. " default is a bundled sound")
	end
	if keys[c.key] and keys[c.key] ~= name then
		check(false, "two cues share the key " .. c.key)
	end
	keys[c.key] = name
end

-- Config.Sounds has a slot for every cue, and no slot that nothing uses
for key in keys do
	check(Config.Sounds[key] ~= nil, "Config.Sounds is missing a slot for " .. key)
end
for key in Config.Sounds do
	check(keys[key] ~= nil, "Config.Sounds." .. key .. " isn't used by any cue")
end

-- Overrides win; empty strings fall back; silent list is right
local chop = SoundCues.list.Chop
check(SoundCues.resolve(chop, {}) == SoundCues.Builtin.Thud, "empty override -> bundled default")
check(SoundCues.resolve(chop, { Chop = "" }) == SoundCues.Builtin.Thud, "empty string -> bundled default")
check(SoundCues.resolve(chop, { Chop = "rbxassetid://1" }) == "rbxassetid://1", "override wins")
check(SoundCues.resolve(SoundCues.list.MusicChase, {}) == nil, "no default -> silent")
-- Real audio plays at the cue's natural speed; the built-in fallback keeps its tuned pitch
local mine = SoundCues.list.Mine
check(SoundCues.speedFor(mine, {}) == mine.fallbackSpeed, "fallback uses fallbackSpeed")
check(SoundCues.speedFor(mine, { Mine = "rbxassetid://1" }) == mine.speed, "real audio uses speed")
check(SoundCues.speedFor(SoundCues.list.MusicChase, {}) == SoundCues.list.MusicChase.speed, "no fallbackSpeed -> speed")
for name, c in SoundCues.list do
	check(c.speed[1] >= 0.8 and c.speed[2] <= 1.35, name .. ": real audio shouldn't be pitched far from natural")
	check(c.fallbackSpeed == nil or c.default ~= nil, name .. ": fallbackSpeed without a default")
end
local silent = SoundCues.silent({})
check(table.find(silent, "MusicChase") ~= nil and table.find(silent, "Chop") == nil, "silent() lists only cues with no sound")
local all: { [string]: string } = {}
for _, c in SoundCues.list do
	all[c.key] = "rbxassetid://1"
end
check(#SoundCues.silent(all) == 0, "filling every key leaves nothing silent")
-- The shipped Config leaves no cue silent, and every filled slot is an asset id
check(#SoundCues.silent(Config.Sounds) == 0, "Config.Sounds leaves a cue silent: " .. table.concat(SoundCues.silent(Config.Sounds), ", "))
local filled = 0
for key, id in Config.Sounds do
	if id ~= "" then
		filled += 1
		check(string.match(id, "^rbxassetid://%d+$") ~= nil, "Config.Sounds." .. key .. " isn't an rbxassetid: " .. id)
	end
end
print(string.format("  Config fills %d cue(s) with audio", filled))
print(string.format("  %d cues, %d with a bundled fallback", count, count - #silent))

if failures == 0 then
	print("SoundCues: ALL CHECKS PASSED")
else
	error(failures .. " check(s) failed")
end
