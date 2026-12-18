--!strict
-- Central tuning for 99 Nights: The Unknown. Every number designers are
-- likely to change lives here, not inside systems.

local Config = {}

Config.Time = {
	DayLength = 420, -- real seconds per day phase
	NightLength = 300, -- real seconds per night phase
	DuskWarningSeconds = 30, -- "night is coming" toast before nightfall
	DayStartClock = 6.25, -- Lighting.ClockTime when a day phase begins
	NightStartClock = 18.75, -- Lighting.ClockTime when a night phase begins
	TotalNights = 99,
}

Config.Survival = {
	TickRate = 0.25, -- server survival simulation step (seconds)

	-- Hunger: a full bar lasts about one and a half day/night cycles.
	HungerDrainPerSecond = 0.09,
	SprintHungerMultiplier = 1.6,
	StarvingDamagePerSecond = 1.5,
	NoSprintBelowHunger = 10,

	-- Stamina
	StaminaDrainPerSecond = 20,
	StaminaRegenPerSecond = 14,
	StaminaRegenDelay = 0.8,
	ExhaustedRecoverAt = 30,
	WalkSpeed = 14,
	SprintSpeed = 23,

	-- Warmth (body temperature, 0-100; 50+ is comfortable)
	DayAmbientWarmth = 72,
	NightAmbientWarmth = 34,
	LateNightColdPenalty = 18, -- extra cold added gradually by night 99
	WarmthChangePerSecond = 1.1,
	FreezingBelow = 15,
	FreezingDamagePerSecond = 1.5,
	CampfireWarmth = 92,

	-- Health regen only when the body is fed and warm.
	RegenPerSecond = 0.6,
	RegenMinHunger = 45,
	RegenMinWarmth = 40,

	-- Flashlight battery
	BatteryDrainPerSecond = 0.22, -- roughly 7.5 minutes of light
	BatteryRechargePerSecond = 3,
	BatteryRechargeRadius = 40, -- around the camp while the camp has power

	-- Berry bushes regrow this long after being picked
	BerryRegrowSeconds = 150,

	-- Values a fresh character spawns with
	Spawn = { Hunger = 80, Stamina = 100, Warmth = 70, Battery = 100 },
}

-- Sanity (0-100): see Shared/Sanity for the rules. Per-second rates.
Config.Sanity = {
	Spawn = 100,
	DayRegen = 0.35,
	FireRegen = 1.2, -- 0 to full in under 90 s at a fire
	DarkDrain = 0.32, -- alone in the dark at night: a whole night empties it
	LitDrain = 0.17, -- with your flashlight on: about half a bar per night
	LateGrowth = 0.6, -- +60% drain by night 99
	TeamFactor = 0.5, -- a teammate within TeamRadius halves the drain
	TeamRadius = 25,
	ThreatRadius = 45, -- a monster this close starts to get to you
	ThreatDrain = 0.8, -- extra drain with one right next to you
	DayUneaseAbove = 1.5, -- places this bad drain you even in daylight
	EventMult = { THE_SILENCE = 1.3, THE_FOG = 1.2, BLOOD_MOON = 1.3, THE_VOICES = 1.6 } :: { [string]: number },
	-- What low sanity does (on the server)
	MutterBelow = 25, -- you start muttering to yourself; monsters hear it
	MutterEvery = 6,
	MutterLoudness = 0.6,
	NoRegenBelow = 15, -- health stops regenerating
	RespawnMin = 40, -- a respawn brings you back to at least this
}

-- The ending: dawn of day 100 (EndingService).
Config.Ending = {
	RadioDelay = 8, -- after "YOU SURVIVED 99 NIGHTS", the radio call
	ArriveIn = 120, -- seconds from the call until the helicopter touches down
	BoardSeconds = 40, -- it waits this long on the pad
	BoardRadius = 30, -- stand this close to the pad when it lifts off
	WaveEvery = 22, -- the forest sends something at the pad this often
	WaveMin = 70, -- ...from this far away
	WaveMax = 120,
	KingOnLanding = true, -- and the Forest King when it lands
	ScreenAfter = 9, -- the result screen comes up this long after take-off
}

Config.Events = {
	QuietFirstNights = 1, -- night 1 never has a random event
	BaseChance = 0.3,
	ChancePerNight = 0.006,
	MaxChance = 0.85,
	ForceAfterQuietNights = 2, -- a third quiet night in a row always gets an event
	RecentWeatherMemory = 2,
}

Config.Inventory = {
	MaxSlots = 20, -- backpack slots per player
	StorageSlotsPerBox = 20, -- each Storage Box adds this many camp storage slots
	DeathDropFraction = 0.5, -- share of materials dropped in a recoverable bag on death
}

Config.Gathering = {
	Range = 12, -- studs from the player to the node
	HandInterval = 0.9, -- seconds between hits with bare hands
	ToolInterval = 0.5, -- with the matching tool
	RegrowAfterDays = 2, -- depleted nodes come back at dawn after this many days
	-- Resources per node (random in range) and per hit.
	Tree = { min = 4, max = 8, item = "Wood", verb = "Chop" },
	Rock = { min = 3, max = 5, item = "Stone", verb = "Mine" },
	FiberBush = { min = 2, max = 4, item = "Fiber", verb = "Gather" },
	BerriesPerBush = 3,
}

export type CampfireLevel = { radius: number, light: number, cost: { [string]: number }? }

Config.Building = {
	ZoneRadius = 150, -- structures must be this close to the main campfire
	MaxStructures = 200, -- per server
	MaxSlope = 4, -- max ground height difference across a footprint (studs)
	RefundFraction = 0.5, -- materials returned when dismantling
	-- Main campfire upgrades (shared camp progression).
	CampfireLevels = {
		{ radius = 26, light = 32 },
		{ radius = 38, light = 44, cost = { Wood = 15, Stone = 10 } },
		{ radius = 52, light = 58, cost = { Wood = 30, Stone = 20, Scrap = 5 } },
	} :: { CampfireLevel },
}

Config.Survivors = {
	MaxInCamp = 6,
	LostSurvivorChance = 0.55, -- chance each dawn (from day 2) that someone is out there
	CallIntervalSeconds = 45, -- how often a lost or missing survivor calls out
	-- Each survivor in camp gathers these at dawn into camp storage.
	DawnGifts = { { Wood = 3 }, { Stone = 2 }, { Fiber = 2 }, { Berries = 2 }, { Scrap = 1 } },
	Names = { "Ada", "Marcus", "Jonah", "Priya", "Teodor", "Lena", "Sam", "Ruth", "Owen", "Mei", "Felix", "Nora" },
}

Config.Monsters = {
	TickRate = 0.1, -- AI step (10 Hz)
	MaxAlive = 14,
	-- Growth by night 99 (linear): +80% health, +60% damage, +15% speed
	HealthGrowth = 0.8,
	DamageGrowth = 0.6,
	SpeedGrowth = 0.15,
	-- When each threat arrives
	WatcherHuntsFrom = 3, -- nights 1-2 it only watches
	CrawlersFrom = 8,
	MimicFrom = 20,
	KingNights = { 50, 75, 99 },
	MinSpawnDistanceFromPlayers = 90,
	DaySightingChance = 0.5, -- chance per day of a Watcher sighting
	MimicCallMin = 55,
	MimicCallMax = 90,
	-- The Forest King
	KingHealthPerPlayer = 450,
	KingSlamRadius = 16,
	KingStaggerWindow = 3, -- seconds
	KingStaggerPlayers = 2, -- distinct players hitting within the window
	KingStaggerSoloHits = 5, -- or, alone, this many hits within the window
	-- Camp defences
	TrapSeconds = 5,
	TrapDamage = 30,
	SpikeDamagePerSecond = 10,
	StructureDamage = 20, -- per monster hit (King x3); structures have 100
	-- Player combat
	PlayerReach = 8,
	HandDamage = 4,
	HandInterval = 0.9,
	SpearInterval = 0.6,
}

Config.Multiplayer = {
	MaxPlayers = 6, -- also set Max Players to 6 in Game Settings when publishing
	MaxPartySize = 6,
	InviteSeconds = 60,
	-- Downed and reviving
	BleedOutSeconds = 45,
	ReviveHoldSeconds = 4,
	ReviveDistance = 10,
	ReviveHealthFraction = 0.35,
	SelfReviveAfterSeconds = 10, -- downed this long before a bandage can be used
	SelfReviveHealthFraction = 0.25,
	SelfRevivesPerNight = 1,
	DownedCrawlSpeed = 2.5, -- the downed can crawl slowly (studs/s)...
	DownedDriftAllowance = 30, -- ...this far from where they fell, no further
	-- Trading
	TradeRequestDistance = 25,
	TradeBreakDistance = 45,
	-- Pings
	PingRange = 400,
	PingSeconds = 8,
}

-- The lobby (a second place in the same experience, Lobby.rbxlx). Survivors
-- board a truck together and are teleported into their own private forest
-- server. Place ids of 0 mean "find the other place of this experience"
-- (works when the experience has exactly two places: the lobby and the game).
Config.Lobby = {
	MaxPartySize = 6, -- seats per truck (the forest holds 6)
	Trucks = 4,
	WaitSeconds = 20, -- countdown after the first survivor boards
	FullWaitSeconds = 5, -- countdown once every seat is taken
	GoSeconds = 3, -- after the driver presses GO
	TeleportRetries = 3,
	GamePlaceId = 0, -- the forest; 0 = auto
	LobbyPlaceId = 0, -- the lobby; 0 = auto
}

-- Scripted story beats. Monster, region and boss content arrives in later
-- stages; for now these nights announce themselves and set weather.
export type Milestone = {
	title: string,
	subtitle: string,
	weather: string?,
	forcedEvent: string?,
	dayHint: string?,
}

Config.Milestones = {
	[10] = {
		title = "NIGHT 10",
		subtitle = "Something has learned your scent.",
		dayHint = "The birds stopped singing this morning.",
	},
	[20] = {
		title = "NIGHT 20",
		subtitle = "A new shape moves between the trees.",
		dayHint = "Fresh tracks circle the camp. They are not human.",
	},
	[30] = {
		title = "NIGHT 30",
		subtitle = "The storm the radio warned about has arrived.",
		weather = "Storm",
		dayHint = "The air smells of ozone.",
	},
	[40] = {
		title = "NIGHT 40",
		subtitle = "Lights flicker on deep in the forest. Someone powered the facility.",
		forcedEvent = "ABANDONED_SIGNAL",
	},
	[50] = {
		title = "NIGHT 50",
		subtitle = "The forest bows. Its king is awake.",
		forcedEvent = "BLOOD_MOON",
		dayHint = "The trees lean toward the camp.",
	},
	[60] = {
		title = "NIGHT 60",
		subtitle = "The fog has lifted from the northern ridge.",
		weather = "Mist",
	},
	[70] = {
		title = "NIGHT 70",
		subtitle = "They are no longer hunting alone.",
		forcedEvent = "THE_SILENCE",
	},
	[80] = {
		title = "NIGHT 80",
		subtitle = "The sky tears open.",
		weather = "Storm",
		dayHint = "Clouds pile up like a wall on the horizon.",
	},
	[90] = {
		title = "NIGHT 90",
		subtitle = "Nine nights left. Prepare everything.",
		forcedEvent = "FINAL_WARNING",
	},
	[99] = {
		title = "NIGHT 99",
		subtitle = "Whatever you do, never follow the voices.",
		forcedEvent = "THE_FOG",
		weather = "Storm",
		dayHint = "Today feels like the last day of something.",
	},
} :: { [number]: Milestone }

-- Stage 7: Robux. Create each product / pass in the Creator Dashboard
-- (Monetization > Developer Products / Passes), then paste its id here. An id of
-- 0 means "not set up": the shop shows the item as not on sale. Item ids are
-- the keys of Shared/Shop. Never reuse one id for two items.
Config.Monetization = {
	Products = {
		BeamEmber = 0,
		BeamMoon = 0,
		BeamSpectral = 0,
		BeamRose = 0,
		BeamBundle = 0,
		TitleFirewatch = 0,
		TitleLantern = 0,
		Tip = 0,
	} :: { [string]: number },
	Passes = {
		Supporter = 0,
	} :: { [string]: number },
}

-- Stage 7: anti-exploit. Movement is checked a few times a second on the
-- server; impossible movement puts the character back and adds strikes.
-- Strikes decay; a sustained score at KickScore removes the player.
Config.Security = {
	SampleInterval = 0.25,
	SpeedTolerance = 1.35, -- x the fastest legal speed (sprint)
	SpeedSlack = 4, -- studs/s on top
	BufferSeconds = 2, -- lag allowance: movement that may be "caught up"
	MaxRiseSpeed = 22, -- studs/s upward (slopes, stairs)
	RiseBuffer = 14, -- a jump, plus margin
	HoverHeight = 14, -- studs above ground that count as airborne
	HoverSeconds = 3.5,
	SpawnGrace = 3, -- seconds after a respawn or server move
	DecayPerSecond = 0.25,
	KickScore = 30,
	KickEnabled = true, -- false: only log
	Weights = {
		speed = 3,
		rise = 3,
		hover = 4,
		spam = 1, -- a remote over its rate limit (at most once a second per remote)
		error = 1, -- a remote handler failed on bad arguments
	} :: { [string]: number },
}

-- Your audio: an asset id ("rbxassetid://123456") per cue, keyed by the cue's
-- key. Empty cues fall back to a sound bundled with the Roblox client when one
-- fits (see Shared/SoundCues); in Studio the Output lists any silent ones at
-- startup. The filled IDs come from Roblox's licensed Creator Store libraries
-- (ProSoundEffects = PSE, APM Music = APM, Roblox), which any experience may
-- use. They were picked by name and length, not by ear: audition them in
-- Studio and swap any that don't fit.
Config.Sounds = {
	-- SFX
	Chop = "rbxassetid://9120808574", -- PSE: Wood Chopping Exterior Single Hits 12
	Mine = "rbxassetid://9118608925", -- PSE: Rock Hits Rock On Rock Various Versions 8
	Fibre = "rbxassetid://9114515381", -- PSE: Foliage Crunchy Rustle 4
	Berries = "rbxassetid://9114518386", -- PSE: Foliage Movement 4
	CrateOpen = "rbxassetid://9120873789", -- PSE: Wooden Chest Open Close Cedar Box 9
	Craft = "rbxassetid://9120189603", -- PSE: Tool Box Rummage Searching Through 6
	Eat = "rbxassetid://9113138343", -- PSE: Apple Chew 1
	Bandage = "rbxassetid://9113834018", -- PSE: Cloth Rips Tears Fast Mostly Short 7
	Build = "rbxassetid://9114756156", -- PSE: Hammer Nail Into Wood 9
	Dismantle = "rbxassetid://9120801590", -- PSE: Wood Break 1
	StructureHit = "rbxassetid://9120900732", -- PSE: Wood Impact 12
	StructureBreak = "rbxassetid://9120479831", -- PSE: Wall Crash 2
	TrapSnap = "rbxassetid://9116545805", -- PSE: Metal Clunks Heavy Latch Mechanism 7 (alt: 9114657218 springy shears snip)
	SpikeHit = "rbxassetid://9120900126", -- PSE: Wood Impact 2
	FireUpgrade = "rbxassetid://9117983605", -- PSE: Pyro Fire Ball Burst 9
	FlashlightClick = "rbxassetid://9114480271", -- PSE: Flashlight On Off Clicks 13
	Rescue = "rbxassetid://9116395085", -- PSE: Magic Glows Soft Clusters Of Chiming Hits 5
	Swing = "rbxassetid://9126283592", -- PSE: Wood Swish Ruler Whoosh Fast Movement In Air
	MonsterHit = "rbxassetid://9117969687", -- PSE: Punch Kit Beefy Hit 2
	PlayerHurt = "rbxassetid://9114029789", -- PSE: Death Gasp Pained Gasps Short Inhales 1
	Downed = "rbxassetid://9116454870", -- PSE: Male Screams In Pain Injury Yells Agony 1
	Revive = "rbxassetid://9114554949", -- PSE: Gasp Deep Inhale And Exhale 4
	KingSlam = "rbxassetid://9125404320", -- PSE: Boom Impact Deep Distant Thumping Hits Boomi
	RadioStatic = "rbxassetid://9118026602", -- PSE: Radio Static 1
	PageTurn = "rbxassetid://9118835414", -- PSE: Scrapbook Open And Turn Pages 2
	Sizzle = "rbxassetid://9114542867", -- PSE: Fry Or Sizzle 1
	HelicopterLoop = "rbxassetid://9113417360", -- PSE: Bell Huey Helicopter Hover Hovering Fly By 1
	HelicopterAway = "rbxassetid://9113417082", -- PSE: Bell Huey Helicopter Hover Away To Distant 1
	Flare = "rbxassetid://9118593261", -- PSE: Rocket Flare Out 16
	RadioCall = "rbxassetid://9113733528", -- PSE: Cb Radio Broadcast 3
	Whispers = "rbxassetid://9126213995", -- PSE: Whisper Bursts Unintelligible Eerie Evil Gho(st)
	WispLoop = "rbxassetid://9125440141", -- PSE: Choral Wind Eerie Vocal Whisper Wind Ghosts
	Heartbeat = "rbxassetid://1839088414", -- APM: Heart Beat
	-- Voice
	WatcherBreath = "rbxassetid://9113984054", -- PSE: Creature Mix Weird Deep Monster Breathing 2
	WatcherScream = "rbxassetid://9125474505", -- PSE: Creature Screech Pterodactyl Vocals Screams 
	CrawlerSkitter = "rbxassetid://9113971282", -- PSE: Creature Footsteps Spider Clacky Walking 4
	CrawlerScreech = "rbxassetid://9125475148", -- PSE: Creature Screech Pterodactyl Vocals Screams 
	MimicWhisper = "rbxassetid://9114228525", -- PSE: Eerie Whispering Eerie Reverberant Demon 3
	MimicReveal = "rbxassetid://9125475729", -- PSE: Creature Vocal Spider Growl Belch Hiss Snarl
	KingRoar = "rbxassetid://9116299488", -- PSE: Lion Roar Gargle Low Inhale Beast 2
	KingStep = "rbxassetid://9125404769", -- PSE: Boomy Footsteps Giant Thumpy Dinosaur Footst
	MonsterWindup = "rbxassetid://9125470306", -- PSE: Creature Growls Lion Deep Guttural Rumbling 
	MonsterDeath = "rbxassetid://9113988323", -- PSE: Creature Vocal Pterodactyl Death Shriek 5
	-- Ambience
	CampfireLoop = "rbxassetid://9112780193", -- PSE: Fireplace Constant Burning Flame 1
	DayAmbience = "rbxassetid://9112750044", -- PSE: Birds Quiet And Tranquil 1
	NightAmbience = "rbxassetid://9112764558", -- PSE: Crickets Night 2
	Wind = "rbxassetid://9114625552", -- PSE: Gods Wind Spooky Eerie 3
	Rain = "rbxassetid://9112853422", -- PSE: Rain Heavy Rainfall Grass Wooden Roof 1
	Thunder = "rbxassetid://9120018172", -- PSE: Thunder Distant Boom Thud Rapid Hits 20
	-- Music
	EventSting = "rbxassetid://95398667613917", -- APM: Ominous Mind - Sting
	DuskSting = "rbxassetid://131391299992425", -- APM: Ominous Tension - Sting
	DawnSting = "rbxassetid://9046023232", -- APM: Days of Hope - Sting 1
	MusicCalm = "rbxassetid://1838852733", -- APM: Bleak Mind
	MusicTension = "rbxassetid://1840000617", -- APM: Danger in the Woods (a 60)
	MusicChase = "rbxassetid://1845205138", -- APM: Forest Chase
	MusicBoss = "rbxassetid://1837768323", -- APM: Final Boss (a)
	-- UI
	UIClick = "rbxassetid://15675032796", -- Roblox: Roblox_UI_Small_Click
	UIOpen = "rbxassetid://15675037413", -- Roblox: Roblox_UI_Paper_Swipe
	Notify = "rbxassetid://17208361335", -- Roblox: Roblox GUI - Notification High
	LevelUp = "rbxassetid://9117886786", -- PSE: Power Up Sweeteners 17
	Achievement = "rbxassetid://1845287239", -- APM: Triumphant Fanfare
	Ping = "rbxassetid://15675085146", -- Roblox: Roblox_UI_Indicator
}

Config.TheNote = [[Whoever finds this,

The road doesn't go anywhere. We tried. Twice.

Keep the fire burning. They don't like the light, but they get braver every night.

Survive 99 nights.

Whatever you do, never follow the voices.

   - M.]]

return Config
