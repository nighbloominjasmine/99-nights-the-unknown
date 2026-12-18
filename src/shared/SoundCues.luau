--!strict
-- Every sound the game can make, by name. Pure data (tested in
-- tests/SoundCues.spec.luau).
--
-- Each cue plays the id you put in Config.Sounds[key] ("rbxassetid://...").
-- If that is empty it falls back to `default`: one of the few sounds that
-- ship inside the Roblox client itself (rbxasset://sounds/...), checked
-- against the client's file manifest, pitched by `fallbackSpeed`. Cues with
-- neither stay silent; in Studio the Output lists them once at startup.

local SoundCues = {}

export type Cue = {
	key: string, -- Config.Sounds key that overrides it
	group: string, -- SFX | Ambience | Music | UI | Voice
	volume: number,
	speed: { number }, -- {min, max} playback speed (random variation)
	range: number?, -- 3D sounds: audible up to this many studs
	looped: boolean?,
	default: string?, -- built-in fallback
	fallbackSpeed: { number }?, -- speed for the built-in fallback (tuned so a thud reads as a chop, a step...)
}

-- The only sounds bundled with the Roblox client (content/sounds).
local BUILTIN = {
	Thud = "rbxasset://sounds/action_jump_land.mp3",
	Boom = "rbxasset://sounds/impact_explosion_03.mp3",
	GetUp = "rbxasset://sounds/action_get_up.mp3",
	Ouch = "rbxasset://sounds/ouch.ogg",
	Oof = "rbxasset://sounds/oof.ogg",
	Tick = "rbxasset://sounds/volume_slider.ogg",
	Splash = "rbxasset://sounds/impact_water.mp3",
}
SoundCues.Builtin = BUILTIN

SoundCues.Groups = { "SFX", "Ambience", "Music", "UI", "Voice" }

local function cue(key: string, group: string, volume: number, speed: { number }, range: number?, default: string?, looped: boolean?): Cue
	return { key = key, group = group, volume = volume, speed = speed, range = range, default = default, looped = looped }
end

-- The built-in sounds are reused for many cues by pitching them: a thud at 2x
-- reads as a pickaxe, at 0.5x as the King's step. That pitch only applies when
-- the fallback plays; real audio in Config.Sounds plays at `speed`.
local function fb(c: Cue, fallbackSpeed: { number }): Cue
	c.fallbackSpeed = fallbackSpeed
	return c
end

SoundCues.list = {
	-- Gathering, crafting, camp
	Chop = fb(cue("Chop", "SFX", 0.55, { 0.95, 1.1 }, 90, BUILTIN.Thud), { 1.25, 1.5 }),
	Mine = fb(cue("Mine", "SFX", 0.5, { 0.95, 1.1 }, 90, BUILTIN.Thud), { 1.8, 2.1 }),
	Fibre = cue("Fibre", "SFX", 0.4, { 0.9, 1.1 }, 50),
	Berries = cue("Berries", "SFX", 0.4, { 0.9, 1.1 }, 40),
	Crate = cue("CrateOpen", "SFX", 0.6, { 0.9, 1.05 }, 60),
	Craft = cue("Craft", "SFX", 0.6, { 0.95, 1.05 }),
	Eat = cue("Eat", "SFX", 0.6, { 0.9, 1.1 }),
	Bandage = cue("Bandage", "SFX", 0.6, { 0.95, 1.05 }),
	Build = fb(cue("Build", "SFX", 0.7, { 0.95, 1.05 }, 120, BUILTIN.Thud), { 0.7, 0.85 }),
	Dismantle = fb(cue("Dismantle", "SFX", 0.6, { 0.95, 1.05 }, 90, BUILTIN.Thud), { 1.05, 1.2 }),
	StructureHit = fb(cue("StructureHit", "SFX", 0.8, { 0.9, 1.05 }, 160, BUILTIN.Thud), { 0.55, 0.7 }),
	StructureBreak = fb(cue("StructureBreak", "SFX", 0.6, { 0.9, 1 }, 220, BUILTIN.Boom), { 0.8, 0.95 }),
	TrapSnap = fb(cue("TrapSnap", "SFX", 0.9, { 0.95, 1.05 }, 160, BUILTIN.Thud), { 1.6, 1.8 }),
	SpikeHit = cue("SpikeHit", "SFX", 0.6, { 1.1, 1.3 }, 100),
	FireUpgrade = cue("FireUpgrade", "SFX", 0.8, { 0.95, 1.05 }, 140),
	CampfireLoop = cue("CampfireLoop", "Ambience", 0.5, { 0.95, 1.05 }, 45, nil, true),
	Flashlight = cue("FlashlightClick", "SFX", 0.4, { 0.95, 1.05 }, 30),
	Rescue = cue("Rescue", "SFX", 0.7, { 1, 1 }, 80),
	PageTurn = cue("PageTurn", "UI", 0.7, { 0.95, 1.05 }),
	Sizzle = cue("Sizzle", "SFX", 0.5, { 0.95, 1.05 }, 40),
	-- The ending
	HelicopterLoop = cue("HelicopterLoop", "SFX", 1, { 1, 1 }, 900, nil, true),
	HelicopterAway = cue("HelicopterAway", "SFX", 1, { 1, 1 }, 900),
	Flare = cue("Flare", "SFX", 0.9, { 0.95, 1.05 }, 400),
	RadioCall = cue("RadioCall", "SFX", 0.8, { 1, 1 }),
	-- Sanity and the voices
	Whispers = cue("Whispers", "Voice", 0.6, { 0.9, 1.1 }, 70),
	WispLoop = cue("WispLoop", "Voice", 0.5, { 0.95, 1.05 }, 80, nil, true),
	-- Combat
	Swing = cue("Swing", "SFX", 0.5, { 0.9, 1.15 }, 60),
	MonsterHit = fb(cue("MonsterHit", "SFX", 0.8, { 0.9, 1.1 }, 120, BUILTIN.Thud), { 0.9, 1.15 }),
	PlayerHurt = fb(cue("PlayerHurt", "SFX", 0.7, { 0.95, 1.05 }, 60, BUILTIN.Ouch), { 0.95, 1.05 }),
	Downed = fb(cue("Downed", "SFX", 0.9, { 0.95, 1 }, 120, BUILTIN.Oof), { 0.85, 0.9 }),
	Revive = fb(cue("Revive", "SFX", 0.8, { 1, 1 }, 80, BUILTIN.GetUp), { 1, 1 }),
	-- Monsters (Voice group)
	WatcherBreath = cue("WatcherBreath", "Voice", 0.6, { 0.9, 1.05 }, 60, nil, true),
	WatcherScream = cue("WatcherScream", "Voice", 1, { 0.9, 1.05 }, 260),
	CrawlerSkitter = cue("CrawlerSkitter", "Voice", 0.6, { 0.95, 1.15 }, 70, nil, true),
	CrawlerScreech = cue("CrawlerScreech", "Voice", 0.9, { 1, 1.2 }, 200),
	MimicWhisper = cue("MimicWhisper", "Voice", 0.7, { 0.95, 1.05 }, 90, nil, true),
	MimicReveal = cue("MimicReveal", "Voice", 1, { 0.9, 1 }, 200),
	KingRoar = cue("KingRoar", "Voice", 1, { 0.9, 1 }, 500),
	KingStep = fb(cue("KingStep", "Voice", 0.9, { 0.85, 0.95 }, 300, BUILTIN.Thud), { 0.5, 0.6 }),
	KingSlam = fb(cue("KingSlam", "SFX", 1, { 0.85, 0.95 }, 400, BUILTIN.Boom), { 0.5, 0.6 }),
	Windup = cue("MonsterWindup", "Voice", 0.8, { 0.9, 1.1 }, 120),
	MonsterDeath = cue("MonsterDeath", "Voice", 0.9, { 0.85, 1 }, 220),
	-- Atmosphere
	DayAmbience = cue("DayAmbience", "Ambience", 0.5, { 1, 1 }, nil, nil, true),
	NightAmbience = cue("NightAmbience", "Ambience", 0.6, { 1, 1 }, nil, nil, true),
	Wind = cue("Wind", "Ambience", 0.5, { 1, 1 }, nil, nil, true),
	Rain = cue("Rain", "Ambience", 0.6, { 1, 1 }, nil, nil, true),
	Thunder = cue("Thunder", "Ambience", 0.9, { 0.9, 1.1 }),
	RadioStatic = cue("RadioStatic", "SFX", 0.6, { 1, 1 }, 60, nil, true),
	Heartbeat = cue("Heartbeat", "SFX", 0.9, { 1, 1 }, nil, nil, true),
	-- Stings and music
	EventSting = cue("EventSting", "Music", 0.9, { 1, 1 }),
	DuskSting = cue("DuskSting", "Music", 0.8, { 1, 1 }),
	DawnSting = cue("DawnSting", "Music", 0.8, { 1, 1 }),
	MusicCalm = cue("MusicCalm", "Music", 0.5, { 1, 1 }, nil, nil, true),
	MusicTension = cue("MusicTension", "Music", 0.55, { 1, 1 }, nil, nil, true),
	MusicChase = cue("MusicChase", "Music", 0.65, { 1, 1 }, nil, nil, true),
	MusicBoss = cue("MusicBoss", "Music", 0.7, { 1, 1 }, nil, nil, true),
	-- Interface
	UIClick = fb(cue("UIClick", "UI", 0.5, { 1, 1.05 }, nil, BUILTIN.Tick), { 1, 1.1 }),
	UIOpen = fb(cue("UIOpen", "UI", 0.4, { 1, 1 }, nil, BUILTIN.Tick), { 0.8, 0.85 }),
	Notify = cue("Notify", "UI", 0.4, { 1, 1 }),
	LevelUp = cue("LevelUp", "UI", 0.8, { 1, 1 }),
	Achievement = cue("Achievement", "UI", 0.7, { 1, 1 }),
	Ping = fb(cue("Ping", "UI", 0.6, { 1, 1 }, nil, BUILTIN.Tick), { 1, 1 }),
} :: { [string]: Cue }

-- The id a cue will play, or nil if it has none.
function SoundCues.resolve(cueDef: Cue, overrides: { [string]: string }): string?
	local id = overrides[cueDef.key]
	if typeof(id) == "string" and id ~= "" then
		return id
	end
	return cueDef.default
end

-- The {min, max} playback speed for this cue with these overrides.
function SoundCues.speedFor(cueDef: Cue, overrides: { [string]: string }): { number }
	local id = overrides[cueDef.key]
	if (typeof(id) ~= "string" or id == "") and cueDef.fallbackSpeed then
		return cueDef.fallbackSpeed
	end
	return cueDef.speed
end

-- Names of cues that are silent with these overrides (sorted).
function SoundCues.silent(overrides: { [string]: string }): { string }
	local out = {}
	for name, c in SoundCues.list do
		if not SoundCues.resolve(c, overrides) then
			table.insert(out, name)
		end
	end
	table.sort(out)
	return out
end

return SoundCues
