# 99 Nights: The Unknown — Stages 1 to 8, plus a lobby

A co-op survival horror game for Roblox.

- **Stage 1:** the forest, spawning, the day/night cycle, the survival HUD and the Unknown Event System.
- **Stage 2:** gathering, a server-owned inventory, crafting, camp building, camp storage, campfire upgrades and survivors to rescue.
- **Stage 3:** the monsters (the Watcher, the Crawler, the Mimic and the Forest King): server-side AI that reacts to noise, light and darkness, remembers hiding spots, attacks with telegraphed hits, smashes structures and springs traps. Players fight back with a Spear. The Stalker and The Hunt events are now switched on.
- **Stage 4:** multiplayer for up to 6:
  - a downed state, so teammates can revive you
  - self-revive with a bandage, and giving up
  - parties, with teammate markers and a party health list
  - team pings
  - face-to-face trading with server-checked, all-or-nothing swaps
- **Stage 5:** progression and saving:
  - levels and XP from surviving nights, fighting, reviving and building
  - 26 achievements
  - 3 rotating missions per player
  - earned cosmetics (titles, flashlight beam colours)
  - a Journal window
  - a saved player profile in DataStore, with session locking, autosave and repair of corrupted data
- **Stage 6:** a sound system (54 named cues, music director, soundscape), particle effects, camera shake, damage and low-health feedback, and a Settings window (volumes, comfort options, UI size, controls).
- **Stage 7:**
  - a cosmetic-only Robux shop, with server-only receipt handling that grants each purchase exactly once
  - one guarded entry point for every client remote
  - server-side movement checks (speed, teleport, fly)
- **Stage 8:**
  - performance work on the hot loops
  - a server loop profiler
  - the camp is always loaded on every client
  - a loading screen
  - a performance benchmark and a balance check against the real formulas
  - a bug fix for far-away monsters
- **After Stage 8:**
  - **scarier monsters:** new skeleton models, heads that turn to stare at you, jumpscares, and a fear vignette with a flickering flashlight
  - **a lived-in camp and crash site:** a tally board, string lights, a lean-to, firewood, a signpost, a burning engine and more
  - **a lobby place:** survivors board a truck together (up to 6) and are teleported into their own private forest server
- **Round 2 after Stage 8:**
  - **tools in hand:** your axe, pickaxe or spear shows in your right hand, and every chop, mine, stab or punch swings your arm. Everyone sees it.
  - **a real downed pose:** when you're downed you lie face down and crawl slowly, instead of the body falling over
  - **truck crews become a party:** everyone who came in the same lobby truck starts the forest in one party
  - **a best-night leaderboard:** a board in the lobby shows the top 10 longest runs of all players
  - **scares in the forest:** at night, away from camp, something rustles behind you, a voice whispers your name, eyes shine in the dark, or your flashlight dies for a moment
- **Round 3 after Stage 8:**
  - **seven real places:** the Research Facility, the Military Base, the Ancient Ruins, the Tunnels, the Caves, the Monster Territory and the Heart of the Forest are now built, with buildings, props, lights and loot crates. **Before this round they were only invisible markers on the map** (only the crash site, the village and the lake existed), and this README didn't say so.
  - **the story:** 10 pages of a diary, one in each place, tell what the voices are. Pages you find are saved forever and can be re-read in a new **Story** tab in the Journal. Walking into a place for the first time shows its name and pays XP.
  - **sanity (the MIND bar):** it drains at night in the dark, alone, near monsters and in the worst places, and comes back by the fire and in daylight. Low sanity brings hallucinations (monsters that aren't there, whispers, a teammate "going down"), makes you mutter (monsters hear it) and stops health regen. Herbal Tea and Calming Pills help.
  - **an ending:** at the dawn of day 100 a radio call sends everyone to the landing pad at the Military Base. The forest throws monsters at the pad, the Forest King comes when the helicopter lands, and whoever is on the pad when it leaves is rescued. Everyone gets a result screen.
  - **a new night event, THE VOICES:** a light calls one player by name in a teammate's voice and leads them away from camp. At the end there's a stash, or an ambush.
  - **first-day goals:** new players (level 1–2) get a short checklist for their first day.
  - **wildlife and cooking:** deer and hares by day. Hunt them for Raw Meat and cook it at the fire.

Nothing has been play-tested in Roblox Studio yet (it isn't available where this was built). See **Status** for what that means and what to check first.

## Open it

**Quickest:** open `99NightsTheUnknown.rbxlx` in Roblox Studio and press **Play**. That's the forest, the game itself.

**The lobby** is a second file, `Lobby.rbxlx`. Open it the same way to walk around it, but its trucks can't teleport in Studio: teleports only work in a published game. See **The lobby** below for how to publish the two places together.

**For development (live sync):** install [Rojo](https://rojo.space) and its Studio plugin, then run `rojo serve` in this folder and connect from the plugin.

The forest is generated when the server starts (fixed seed, so it is the same every time). It takes a few seconds, and players spawn once it's ready.

## Controls

| Action | PC | Gamepad | Touch |
|---|---|---|---|
| Sprint | Shift (hold) | L3 | RUN (tap to toggle) |
| Flashlight | F | Y | LIGHT |
| Gather (tree / rock / bush) | Hold left click | Hold R2 | Hold GATHER |
| Attack a monster in reach | Hold left click | Hold R2 | Hold GATHER |
| Hunt a deer or hare in reach | Hold left click | Hold R2 | Hold GATHER |
| Read a diary page | E | X | Tap the prompt |
| Backpack (items, craft, build) | B | Select / View | BAG button |
| Place structure | Click | R2 | PLACE |
| Rotate structure | R | R1 | ROTATE |
| Cancel building | Q | B | CANCEL |
| Interact (prompts) | E | X | Tap the prompt |
| Dismantle a structure | X (hold) | D-pad down | Tap the prompt |
| Team window (party, trade) | P | D-pad left | TEAM button |
| Ping a spot for your party | G | D-pad up | PING |
| Revive a downed player | E (hold 4 s) | X (hold) | Hold the prompt |
| Patch yourself up while downed | H, or the button | Select the button | Tap the button |
| Journal (missions, achievements, looks, stats) | J | D-pad right | JOURNAL button |
| Settings (volume, comfort, UI size, controls) | O | L1 | gear button |
| Shop (cosmetics only) | K | SHOP button | SHOP button |

## Testing in Studio

During a Play test, select **Workspace** in the *server* view and set these attributes:

| Attribute | Effect |
|---|---|
| `DebugSkipPhase` = true | Jump to the next phase (day → night → day) |
| `DebugForceEvent` = `BLOOD_MOON` | Force that event on the next night. Ids: `BLOOD_MOON`, `THE_SILENCE`, `POWER_OUTAGE`, `THE_FOG`, `ABANDONED_SIGNAL`, `FINAL_WARNING`, `MISSING_SURVIVOR`, `STRANGE_VISITOR`, `THE_STALKER`, `THE_HUNT`, `THE_VOICES` |
| `DebugEnding` = true | Jump straight to the dawn of day 100 and start the ending (radio call, landing pad, helicopter). |
| `DebugSpawnMonster` = `Crawler` | Spawn that monster 30–45 studs from a player, right now. Kinds: `Watcher`, `Crawler`, `Mimic`, `King` |
| `PerfReport` = true | (Live servers too) print the loop timing table every 30 s. Studio always prints it. |

The Debug attributes only work in Studio; live servers ignore them.

**If something breaks:** every part of the game starts on its own. If one of them throws an error, the rest still loads (you still get your character instead of a black screen), and the Output shows a line like `[99 Nights] AnimalService.start failed: ...` or `[MapBuilder] landmarks failed: ...`, then `Server ready, but these parts failed: ...`. Copy those red/orange lines: they name exactly what to fix.

**What to check by hand**

- **Stage 1:**
  - The sky fades smoothly into night; the camp stays warm and fields go cold.
  - Sprint drains stamina; the flashlight drains its battery and recharges at camp.
  - The note opens.
  - Each event looks right.
  - The HUD fits on phone, tablet and PC (Studio's Device Emulator).
- **Stage 2, solo:**
  - Gathering: chop a tree until it becomes a stump; mine a rock; pull fibre from a bush; pick berries and eat them from the bag.
  - Loot: search the crates at the wreck and the village.
  - Crafting: make an axe and see chopping get faster; craft a battery next to a fire.
  - Building:
    - place walls (green ghost) and try outside the camp zone or on a tree (red ghost; the server refuses with a message)
    - build a Storage Box, deposit and withdraw
    - build a Bedroll, sleep, die, and respawn there
    - dismantle something
  - Campfire: upgrade it and feel the bigger warmth radius.
  - Survivors: rescue a lost survivor (they call out from day 2), then force `MISSING_SURVIVOR` and `STRANGE_VISITOR`.
- **Stage 3 (use `DebugSpawnMonster` and `DebugSkipPhase`):**
  - Each monster's model builds, faces where it walks and animates (legs, arms, the Crawler's body); it fades in and out.
  - A Watcher at night: with your flashlight off and standing still in the dark it loses you; sprinting or chopping draws it in.
  - Attacks: the arms rise before a hit, and stepping back during that windup makes it miss.
  - The fire: early on, monsters stop at the edge of the firelight and circle; on a Blood Moon they come in.
  - Defences: a Bear Trap holds a Crawler for 5 s and needs re-arming (hold E); a Spike Fence slows and hurts; monsters smash walls in their way.
  - Fighting: craft a Spear and kill a Crawler; its health bar appears while you fight it.
  - The King: the red slam ring, summoned Crawlers, the charge, and the stagger (the bar turns gold) when two players hit it together.
  - The Mimic: its voice uses the same words as a real lost survivor; it stays invisible until you get close.
  - Fear: when something chases you the colours drain, the camera shakes slightly and the heartbeat plays (once `Config.Sounds.Heartbeat` has an id).
  - Force `THE_STALKER`, `THE_HUNT` and `THE_SILENCE`.
- **Stage 4, with 2–3 players (Studio → Test → Clients and Servers):**
  - **Downed:** take lethal damage (spawn a Crawler with `DebugSpawnMonster`, or stand in the cold).
    - You collapse instead of dying and see the red overlay with a countdown.
    - Monsters turn to the others.
    - Everyone sees your red DOWNED marker through the trees.
  - **Revive:** a teammate holds E on you for 4 s and you're back at 35% health. Letting go early does nothing.
  - **Alone:** wait 10 s, then Patch up with a Bandage (once per night). Give up needs two presses.
  - **Bleeding out:** after 45 s you die and respawn normally, dropping your bag.
  - **Party:** invite from TEAM and accept on the other client.
    - Blue name tags and health bars appear over teammates.
    - The party list appears on the left.
    - Test leaving, and the leader removing someone.
  - **Pings:** press G while looking at something. Only your party sees it (everyone sees it if you have no party).
  - **Trade:** stand close, then press TEAM → Trade and accept.
    - Add items. When one side changes the offer, both Ready buttons clear.
    - Both press Ready and the items swap.
    - Walk 45 studs apart and the trade cancels.
- **Stage 5:**
  - **Saving:** turn on *Game Settings → Security → Enable Studio Access to API Services* to test real saving. Without it, the Output shows a warning and saves only last for the session.
  - **XP:** the XP bar at the bottom fills as you chop. Surviving a night (use `DebugSkipPhase`) pops "+XP · Survived night N". A level-up shows a banner naming what it unlocked.
  - **Missions:** open the Journal (J). Complete a mission; it pays XP and is replaced. Swap one, then check the 10-minute cooldown.
  - **Achievements:** kill a Crawler to unlock "It Bleeds".
  - **Looks:** reach level 3 and equip the Daylight beam. Your flashlight colour changes for everyone.
  - **Persistence:** stop the test, play again, and check your level, stats and equipped looks are back.
  - **Two clients:** level and title appear on teammates' tags and in the TEAM list.
  - **Rejoining the same server** within 15 minutes gives your backpack back.
- **Round 2 (after Stage 8):**
  - **Tools in hand:** craft a Stone Axe. It shows in your right hand. Chop a tree: the arm swings down. Do the same with a pickaxe on a rock and a spear on a monster. With 2 clients, check that the other player sees your tool and your swing.
  - **Downed pose:** get downed. You lie face down, can crawl slowly (about 2.5 studs/s), and can't jump. Your teammate sees you lying, and your limbs don't block them. Revive: you stand up straight again.
  - **Scares:** set `DebugSkipPhase` to reach night, then walk 60+ studs out of camp. Within about 1.5–3 minutes something should happen (a rustle behind you, a whisper with your name, eyes ahead, or the flashlight dying). They never happen in camp, in the day, or while downed (unless your sanity is breaking, see Round 3). To wait less, lower `GAP` at the top of `ScareController.luau` while testing.
- **Round 3:**
  - **The places:** walk (or fly with the Studio camera) to each of the 7 new places: Facility (0, −470), Military Base (455, 30), Ruins (350, 335), Tunnels (−395, 295), Caves (150, 455), Monster Territory (−455, −60), Heart (−120, 465). Check that nothing floats or sinks into the ground, that you can walk into the tunnel and the cave, and that crates open. The first time you walk into a place its name shows in the middle of the screen.
  - **Pages:** each place has a glowing page (the crash site's is beside the car, the village's on the floor of a cabin). Press E: the page opens on screen, and it's in Journal → Story after that, also after rejoining.
  - **Sanity:** stand in the dark at night without a flashlight and watch the MIND bar drop; stand at the fire and watch it rise. Below 35 a monster should appear at the edge of your view and vanish when you look at it; below 15 the screen goes grey and blurry at the edges and scares happen even in camp. Drink Herbal Tea (craft it at a fire: 2 berries, 2 fibre).
  - **The ending:** set `DebugEnding` = true. A banner and a radio call, a red flare and smoke column at the Military Base pad, an objective line with a countdown under the clock, and a marker over the pad. Crawlers come at the pad. The helicopter flies in and lands after 2 minutes, then the King comes. Stand on the pad until it leaves: your camera follows it and the RESCUED screen comes up. With 2 clients, let one stay away: they see LEFT BEHIND.
  - **THE VOICES:** force `THE_VOICES` and wait for night. About 15 s in, a pale light appears near someone. Only that player sees subtitles and hears whispers. Walk to it: it drifts away from camp. Follow it for about 150 studs: it stops, and you get supplies or monsters.
  - **First day:** with a new profile (level 1), the checklist shows on the left and ticks itself off as you gather, craft a spear, find food, are at the fire at nightfall and reach day 2.
  - **Animals:** by day, deer and hares graze around the camp (70–300 studs out). Walk at one: it runs. Hold click on one in reach to hunt it. You get Raw Meat; craft Cooked Meat at a fire (a sizzle plays). At nightfall they all vanish.
- **Stage 2, with 2+ players (Studio → Test → Clients and Servers):**
  - Camp storage is shared.
  - A teammate can't dismantle your structure while you're in the game.
  - Death drops a bag your teammate can recover.
- **Stage 6:**
  - Every cue makes a sound; the Output warns at startup only if a `Config.Sounds` id is removed and a cue goes silent.
  - Audition each cue in `Config.Sounds` (Studio's Asset Manager or Toolbox preview) and swap any that don't fit.
  - Chopping, mining, building and hits make thuds and particles at the right spot.
  - The King's slam shows a ring and shakes the camera.
  - Open Settings (O) and check that each slider changes its sound group. Turn shake off and check the King's footsteps stop shaking the screen.
  - Low health makes the screen edges pulse. Breath puffs show when Warmth is under 40.
- **Stage 7:**
  - With ids in `Config.Monetization`, buy a beam in the SHOP (a Studio test purchase). It's equipped at once, the Journal shows it owned, and it's still owned after restarting.
  - Buy the same item again: the button reads "Owned".
  - Movement checks: in Studio they only log. Use the command bar to set your HumanoidRootPart's CFrame 300 studs away: you're put back and the Output logs a `speed` strike.
  - Normal play (sprinting, jumping off rocks, falling off cliffs) logs nothing.
- **Stage 8:**
  - **Performance:** the MicroProfiler (Ctrl+F6) shows labelled blocks for `MonsterService.tick`, `SurvivalService.step`, `DownedService.step` and `AntiCheat.sample`. The Output prints average/worst ms every 30 s. With 14 monsters and 6 clients, the monster tick should stay well under 2 ms.
  - **Loading screen:** a black title card shows until your save and character load, then fades, and the opening banner follows.
  - **Far monsters:** spawn one, walk 350 studs away, then come back. Nothing is ever left standing at the camp.
  - **Device Emulator:** the side buttons (Settings, Backpack, TEAM, JOURNAL, SHOP) don't overlap on a small phone.

## Checks that run without Studio

`./run-checks.sh` builds both places (the forest and the lobby), type-checks every script against the Roblox API (`luau-lsp`, strict mode), audits the remotes (`tools/audit-remotes.py`), and runs the tests in `tests/`:

- **Remote audit:** fails the build unless:
  - every client → server remote is connected exactly once, through `Guard.connect`
  - no server code uses `OnServerEvent` directly
  - no RemoteFunction exists anywhere

- **Name audit** (`tools/audit-names.py`): a name written as text in the code has to point at something real, or the build fails. A typo there passes the type check and only shows up in game (a sound that never plays):
  - every `Audio.play` / `Audio.loop` cue exists in `Shared/SoundCues`
  - every `Fx.emit` effect has a handler in `FxController`
  - every item given, counted or taken exists in `Shared/Items`
  - every stat an achievement or mission counts is actually counted by some code

- **NightPlanner.spec:** plays 2,000 full 99-night runs and checks the event system's rules, including that an event the game marks ineligible (Missing Survivor with nobody in camp) is never picked at random. All 2,000 runs come out different.
- **TimeUtil.spec:** the sky clock never jumps and wraps correctly from night into dawn.
- **Inventory.spec:** slots and stacking, capacity limits, bad amounts (negative, NaN, fractions), and all-or-nothing costs.
- **Party.spec:**
  - invites, expiry, leader-only invites, the size limit, kicking, leader hand-over, dissolving, and moving between parties
  - `Party.group` (used for truck crews): a full party refuses, and a player already in a party moves over cleanly
  - 20,000 random operations that must leave every party valid
- **Trade.spec:**
  - offer checks (own the items, no negative, fractional or NaN amounts, at most 8 kinds of item)
  - the bait-and-switch guard (changing an offer clears Ready, and a stale Ready is refused)
  - all-or-nothing swaps
  - 3,000 random trades that must never create or lose an item or overfill a backpack
- **Progression.spec:**
  - the level curve (exact boundaries at every level; one full run, nights only, reaches about level 24)
  - achievements unlock exactly once
  - 2,000 mission draws (three unique, valid missions; level and team rules respected); mission progress
  - every cosmetic can be unlocked
  - the save-data sanitizer turns garbage, NaN, out-of-range numbers, unknown ids, wrong-slot cosmetics, duplicate missions and oversized data into a valid profile, while a good profile round-trips unchanged
  - player settings are sanitized (volumes clamped to 5% steps, UI size 80–125%, garbage replaced by defaults)
- **SoundCues.spec:**
  - every built-in fallback is a file the Roblox client actually ships
  - every cue has a valid group, volume and pitch
  - `Config.Sounds` has exactly one slot per cue
  - an id you add overrides the fallback
- **Shop.spec:** the fairness rules and purchase handling:
  - every item sold grants only purchase-only cosmetics, and has no other fields
  - nothing earnable is sold, and no purchase cosmetic can be earned
  - no random rewards
  - `Config.Monetization` has one slot per item
  - duplicate or zero ids are refused
  - a receipt grants exactly once, including after a save/load on another server
  - receipts and purchase counts are sanitized and capped, keeping the newest
- **Security.spec:** the movement checks with the real config:
  - walking, sprinting, jumping, steep slopes, cliff falls and 1–2 s lag spikes are never flagged
  - 2× speed, teleports, flying up and hovering (even while bobbing) are caught
  - the rubber band never returns you to mid-air
  - strike scores: occasional false positives decay away, a sustained hack is removed within 10 s, and a server bug alone can't get a player removed
- **Balance.spec:** the design's promises, checked against the real config and the same scaling code the server runs (`Shared/Scaling`):
  - starting food lasts the first day and night; a full stomach lasts 1–2.5 cycles; starving takes 45 s or more
  - a battery lasts a whole night; a full sprint covers at least 80 studs
  - nights 1–10 can't freeze you, even in a storm, but late storms can (with at least 40 s of warning)
  - no single monster hit, on any night, downs a full-health player (including the King's slam)
  - an ordinary Watcher can always be outrun by sprinting, but a Crawler can't be walked away from
  - the King takes between 20 s and 4 min of perfect spear hits, for 1 to 6 players
  - sanity:
    - nights 1–10 with a flashlight alone never make you mutter; on night 99 a teammate and a flashlight keep you together all night, and alone you're worse off
    - a whole first night alone in the dark costs more than half your mind
    - a fire restores 0 → 100 within 2 minutes, and one day in the open brings you back from muttering to steady
    - in the dark on night 99, with a monster on top of you, your mind is gone within 2 minutes
    - no place, not even the Heart, breaks a full mind in one day; event multipliers stay between 1 and 2; a respawn doesn't put you straight back into muttering
- **Bench.spec:** times the per-tick server logic in a worst case (6 players, 14 monsters, 30 noises, 8 fires) and fails if a budget is blown. Measured here:
  - about 2–4 µs per monster decision, or roughly 0.3–0.5 ms of server time per second
  - under 0.2 µs per movement sample
  - well under 1 ms to plan a night

  This covers only the Luau logic. Engine costs (raycasts, replication) need the MicroProfiler in a live server.
- **Queue.spec:** the lobby's truck rules:
  - the first in drives; only the driver picks seats (1–6, never below who's aboard; NaN and fractions refused) or presses GO
  - the countdown starts at the first rider, drops to 5 s when full, and GO never makes it longer
  - the driver hands over when they leave, and an empty truck resets
  - nobody boards a full or leaving truck, and a launch fires exactly once
- **Held.spec:** which tool is in your hand:
  - the right tool for each action (axe for trees, pickaxe for rocks, spear for monsters; bare hands when you don't have it)
  - what you hold when idle, and that you keep your tool until it leaves your backpack
  - the swing pose starts and ends at rest, and never goes past its limits
- **SessionLock.spec:** simulates servers sharing one save:
  - a server hop waits for the old server to release
  - a late save from the old server can't overwrite the new one
  - a crashed server's stale lock is taken over without losing data
  - corrupt records don't block loading
- **MonsterBrain.spec:** 15 behaviour scenarios for the monster AI, including:
  - darkness against a lit flashlight, and loud against quiet noise
  - a hiding spot that stops working the second time
  - stopping at the firelight's edge, and entering it on a Blood Moon
  - retreating from groups (but never the King), and the Crawler's preference for players alone
  - the Stalker's patience and the Hunt's tracking in the dark
  - the Mimic's lure and ambush, the King's attack rotation, and day sightings

## Project layout

```
src/shared/            ReplicatedStorage.Shared
  Config.luau            every tuning number (survival, gathering, building, survivors, milestones)
  Items.luau             every item
  Recipes.luau           crafting recipes
  Buildables.luau        structures: cost, footprint, and the builder used for both real models and ghosts
  Inventory.luau         slot/stack maths (pure Luau, tested)
  NightEvents.luau       the 11 night events
  Locations.luau         the 10 places: where, how big, how bad for your mind
  Lore.luau              the 10 diary pages
  Sanity.luau            how fast sanity drains or recovers (pure Luau, tested)
  MonsterTypes.luau      the four monsters' numbers
  MonsterBrain.luau      monster decisions (pure Luau, tested)
  Party.luau             party rules (pure Luau, tested)
  Trade.luau             trade rules and the all-or-nothing swap (pure Luau, tested)
  Progression.luau       level curve and XP rewards (pure Luau, tested)
  Achievements.luau      achievement list (pure Luau, tested)
  Missions.luau          mission pool and progress (pure Luau, tested)
  Cosmetics.luau         titles and beam colours, and how each unlocks (pure Luau, tested)
  Shop.luau              what's for sale (cosmetic only) and id lookup (pure Luau, tested)
  Receipts.luau          grants a purchase exactly once (pure Luau, tested)
  MovementCheck.luau     speed / teleport / fly detection (pure Luau, tested)
  Strikes.luau           decaying suspicion score (pure Luau, tested)
  Scaling.luau           how monsters and cold scale over 99 nights (pure Luau, tested)
  SaveData.luau          saved profile shape, defaults and sanitizer (pure Luau, tested)
  SessionLock.luau       DataStore lock rules (pure Luau, tested)
  Queue.luau             the lobby's truck rules (pure Luau, tested)
  Held.luau              which tool is in hand, and the swing pose (pure Luau, tested)
  NightPlanner.luau      decides each night (pure Luau, tested)
  TimeUtil.luau          phase → sky clock maths (pure Luau, tested)
  Remotes.luau           the only place remotes are named
  Signal.luau            server-side events between services
src/server/            ServerScriptService.Server
  Main.server.luau       startup order
  RateLimiter.luau       per-player request limits
  Guard.luau             the only way to listen to a client remote: rate limit + error isolation
  Security.luau          strike score per player; kicks on sustained cheating
  Perf.luau              loop timing: MicroProfiler labels and a 30 s report
  Tags.luau              cached tag lists for per-tick lookups
  Damage.luau            every source of player damage goes through here (lets DownedService intercept)
  Stats.luau             gameplay services report what players do here
  PlaceLinks.luau        finds the other place (lobby <-> forest); used by both places
  Leaderboard.luau       the best-night board (OrderedDataStore); used by both places
  Services/MapBuilder        terrain, lake, paths, forest, camp, crash site, village, crates
  Services/DayNightService   authoritative clock
  Services/EventDirector     runs the Unknown Event System each night
  Services/SurvivalService   hunger, stamina, warmth, health regen, flashlight
  Services/InventoryService  backpacks, camp storage, using items, crafting, death bags
  Services/GatherService     trees, rocks, fibre, berries, loot crates, regrowth
  Services/BuildService      placement checks, dismantling, campfire upgrades, bedrolls
  Services/SurvivorService   lost survivors, morning supplies, Missing Survivor, Strange Visitor
  Services/NoiseService      recent noises for monsters to hear
  Services/MonsterService    spawning, AI loop, attacks, traps, the night director
  Services/DownedService     downed state, bleeding out, revives, self-revive
  Services/PartyService      parties and pings
  Services/TradeService      trade requests and sessions
  Services/DataService       DataStore loading/saving with session locking
  Services/ProgressionService  XP, levels, achievements, missions, cosmetics
  Services/MonetizationService  Robux: receipts, game passes, shop requests
  Services/AntiCheatService  server-side movement checks and rubber-banding
  Services/LobbyLink         "Return to lobby": checks there is a lobby, teleports you
  Services/HeldItemService   which tool each player holds, and when they swing (server decides)
  Services/Landmarks         builds the 7 places (and their pages, crates, tunnels, cave)
  Services/LoreService       diary page pick-ups, place discovery, the Place attribute
  Services/EndingService     the dawn of day 100: radio, landing pad, waves, who is rescued
  Services/VoicesService     THE VOICES: the lure light and what's at the end of it
  Services/AnimalService     deer and hares: wandering, fleeing, hunting, meat
src/first/             ReplicatedFirst
  Loading.client.luau    loading screen (until save + character are ready)
src/client/            StarterPlayerScripts.Client
  UI.luau                            shared interface helpers
  Controllers/AtmosphereController   sky, fog, grade, weather, lightning, flicker
  Controllers/HUDController          HUD, banners, toasts, the note
  Controllers/InputController        sprint and flashlight on every device
  Controllers/InventoryClient        read-only copy of backpack and storage
  Controllers/GatherController       target finding, outline, hint, gather input
  Controllers/BackpackController     backpack window (Items / Craft / Build) and storage window
  Controllers/BuildController        placement ghost and build controls
  MonsterModels.luau                 procedural monster models and animation
  Controllers/MonsterController      monster visuals, fear effects, health bars
  Controllers/TeammateController     teammate tags, party list, downed overlay, pings
  Controllers/SocialController       TEAM window and trade window
  Controllers/ProgressionController  XP bar, XP pop-ups, Journal window
  Controllers/FxController           sound + particles for server "Fx" events
  Controllers/SoundscapeController   ambience, campfires, stings, music director
  Controllers/FeedbackController     damage flash, low-health pulse, cold breath, UI sounds
  Controllers/SettingsController     Settings window; applies and saves settings
  Controllers/ShopController         SHOP window (display only; the server grants)
  Controllers/PoseController         tools in hand, arm swings, the downed lying pose
  Controllers/ScareController        night scares, sanity hallucinations, the MIND screen effect
  Controllers/LoreController         the page reader, the Heart's pulse and its floating lights
  Controllers/EndingController       the helicopter, the pad marker, the result screen
  Controllers/GuideController        first-day goals for new players
  Controllers/AnimalController       deer and hare bodies and animation
  Audio.luau                         plays cues by name through SoundGroups
  Effects.luau                       particle bursts, shockwaves, glows, camera shake
src/character/Health.server.luau   turns off Roblox's default health regen

lobby.project.json     builds Lobby.rbxlx, the lobby place. It reuses Shared,
                       the loading screen, Guard/RateLimiter/Security/PlaceLinks,
                       and the client's UI, Audio and MonsterModels.
src/lobby/server/      ServerScriptService.Lobby
  Main.server.luau       startup: build the clearing, then let players in
  LobbyMap.luau          the clearing, ranger station, boards, trucks, gate, forest
  LobbyTrucks.luau       boarding, countdowns, seats, and the group teleport
  LobbyProfile.luau      read-only copy of your level, title and best night
  LobbyBoard.luau        the "longest nights" top-10 board
src/lobby/client/      StarterPlayerScripts.LobbyClient
  Main.client.luau       sound, remotes, flickering lamps
  LobbyUI.luau           your card, the truck panel, toasts, the fade to black
  LobbyWatcher.luau      the Watcher in the tree line
```

## How it works

- **The server decides; clients only display.** Clients can only send requests. The server checks argument types, rate-limits each player, and re-derives everything that matters:
  - **Gathering:** checks that the node is real and tagged, the player is within reach, and the swing timer allows the hit.
  - **Building:** does its own ground raycasts and slope check, forces an upright rotation, and checks the camp zone, overlap with anything solid or any player, the per-camp limits and the cost.
  - **Prompt actions:** every prompt action is distance-checked again on the server.
- **Inventory** lives only on the server. Clients receive full snapshots after each change.
- **Shared camp progression.** Everyone shares the structures, the storage, the campfire level and the survivors. Structures carry `Health` (monsters damage it) and `Owner` attributes.
- **Monsters are server-owned.**
  - Each monster is an invisible anchored part in `Workspace.Monsters` with attributes (kind, state, health, attack timing, target).
  - The server runs the AI at 10 Hz. Decisions come from `MonsterBrain`, a pure 2D module with no Roblox calls, which is why it can be tested outside Studio.
  - Movement fans raycasts around trees and rocks. A built structure in the way gets smashed. The Crawler climbs over walls.
  - Each client builds and animates the visible model itself from those attributes. No animation assets are needed, and the model costs the server nothing.
  - Hits are checked when they land, not when they start, so a telegraphed attack can be dodged.
  - Player attacks go through an `Attack` request. The server checks reach, swing speed and whether the target is visible, and decides the damage from the player's server-side backpack.
- **Downed, not dead.**
  - Every source of player damage (monsters, cold, hunger) goes through one `Damage` module.
  - `DownedService` turns lethal damage into a downed state.
  - The revive hold is timed on the server too (from `PromptButtonHoldBegan`), so a modified client can't skip it.
  - A downed body that moves further than a collapse could is pinned back. Downed players can't gather, attack, build, craft, use items, trade or reach storage.
- **Trading can't be used to scam.**
  - Any change to an offer clears both Ready buttons.
  - Ready names the exact version of the deal the player saw, and the server refuses a stale one.
  - The swap is checked on copies of both backpacks before either changes.
- **Saving can't lose or duplicate progress.**
  - Each profile record carries a session lock. A server loads a profile only if it can take the lock, and writes only while it still holds it (rules in `SessionLock`, tested).
  - Every write is an `UpdateAsync`.
  - Loaded data always passes through `SaveData.sanitize`.
  - If a profile can't be loaded, the player plays on a temporary profile that is never saved, and is told so. A Roblox outage therefore can't overwrite a real save.
  - Saves happen every 2 minutes, on leave and on shutdown (`BindToClose`), with retries and request-budget checks.
- **Progress is earned on the server.**
  - Gameplay services report events (`Stats.add`): gathering, building, crafting, kills, revives, rescues, trades, clues and nights.
  - `ProgressionService` turns those into XP, mission progress and achievements.
  - The client can only ask to equip a cosmetic it has unlocked, or swap a mission (with a cooldown).
- **Performance.**
  - Gathering uses no per-tree proximity prompts. The client scans for nodes near the player every 0.12 s and outlines the nearest with one shared highlight.
  - NPCs are anchored rigs with no AI, so they cost almost nothing.
  - Stage 1's measures still apply: streaming, tree LOD, and attributes sent only when their rounded value changes.

## Game rules (Stage 2)

- **Gathering.**
  - Trees give wood, large rocks give stone, and bushes give fibre.
  - Each node holds 2–8 resources, then disappears (trees leave a stump) and regrows at dawn two days later.
  - Bare hands work, but the Stone Axe and Stone Pickaxe make gathering faster and give double.
  - Loot crates (in the village, at the wreck, in the forest and in the 7 places) refill each dawn. Each place has its own table: the Facility has pills and batteries, the Military Base canned food and scrap, the Ruins herbs, and so on.
- **Backpack:** 20 slots, and items stack (wood up to 50 per slot).
- **Using items:**
  - Berries: +18 hunger. Canned food: +40 hunger. Raw meat: +6 hunger. Cooked meat: +45 hunger.
  - Bandage: +35 health. Battery: +60% flashlight charge.
  - Herbal Tea: +30 sanity, +8 hunger. Calming Pills: +55 sanity.
- **Crafting:**
  - Stone Axe, Stone Pickaxe and Bandage can be made anywhere.
  - Battery, Herbal Tea (2 berries, 2 fibre) and Cooked Meat (1 raw meat) need a campfire nearby.
- **Building:** within 150 studs of the main fire.
  - **Defence:** Wooden Wall, Spike Fence (slows and hurts monsters pushing through), Bear Trap (holds a monster for 5 s and deals 30 damage, then needs re-arming).
  - **Fire and light:** Campfire (warmth), Lantern Post (goes dark in a power outage).
  - **Camp life:** Storage Box (+20 shared slots), Bedroll (sets your respawn point), Watchtower (climbable).
  - **Dismantling:** returns half the materials.
- **Main campfire upgrades:** level 2 costs 15 wood and 10 stone; level 3 costs 30 wood, 20 stone and 5 scrap. Each level widens the warmth radius (26 → 38 → 52 studs) and the light.
- **Death:** you drop half of your materials in a glowing bag. Anyone can recover it within 10 minutes.
- **Survivors.**
  - From day 2 there is a 55% chance each morning that someone is lost in the forest. Their calls appear on screen with a compass direction and distance.
  - Reach them before nightfall and they join the camp; otherwise their calls stop.
  - Each survivor in camp brings a little wood, stone, fibre, berries or scrap into storage every dawn (you need a Storage Box to receive it).

## Progression (Stage 5)

- **XP and levels** (1–100):
  - Surviving a night gives 40 XP plus 2 per night number, +20 if you never went down, and +25 on an event night.
  - You need to be in the server from the start of the night, or join within its first minute. Dying that night means no reward.
  - Kills: Crawler 15, Watcher 30, Mimic 35, Forest King 400 (for everyone present).
  - Revive 30, rescue 40, signal clue 60, finishing a 99-night run 2,000.
  - Building, crafting and gathering give a little.
  - Level 10 takes about 2,500 XP, and one full run (nights only) reaches about level 24.
- **Missions:**
  - Three at a time, drawn from 14 kinds (chop, mine, build, craft, loot, eat, survive, survive untouched, kill, rescue, and, with 2+ players, revive and trade).
  - Each pays XP and is replaced when done. You can swap one every 10 minutes.
- **Achievements:** 34, from *First Night* to *Extraction*. Three are secret. Each pays XP, and some unlock cosmetics.
- **One-off finds:** a diary page found for the first time pays 120 XP, a place discovered for the first time 80. Being rescued at the end pays 1,500. A hunt pays 12.
- **Cosmetics** (cosmetic only, never gameplay):
  - **Titles** under your name: Survivor, Night Owl (Lv 5), Veteran (Lv 25), Elder of the Woods (Lv 60), plus achievement titles such as Kingslayer, The Unknown, Keeper of Pages (all 10 pages), Extracted (rescued) and Heard the Choir (secret).
  - **Flashlight beam colours** everyone can see: Warm, Daylight (Lv 3), Ice (Lv 10), Emerald (Lv 20), Violet (Lv 40), Amber, Crimson, Rescue Flare (rescued) and Northwood Blue (all 10 places).
- **What is saved:** XP, lifetime stats, achievements, missions, cosmetics and play time.
- **What is not saved:** the run itself (camp, backpacks, the night count), because each server is one 99-night run. If you drop out and rejoin the same server within 15 minutes, you get your backpack back.

## Multiplayer (Stage 4)

- **Up to 6 per server.** Set *Max Players* to 6 in Game Settings when you publish. The server also turns away a 7th player with a message.
- **Downed:**
  - Damage that would kill you knocks you down instead. You have 45 s.
  - Anyone can revive you by holding the prompt for 4 s; you get up with 35% health.
  - Monsters ignore downed players.
  - Alone, you can patch yourself up with a Bandage after 10 s (once per night, 25% health), or give up.
  - Falling into the void or reset still kill instantly.
- **Downed pose:** you lie face down and crawl at 2.5 studs/s. You can't jump, and you can move only 30 studs from where you fell. Your arms, legs and body don't collide (a collision group), so a lying player isn't a step or a wall. The invisible root part still collides, so you can't crawl through walls.
- **Parties** (up to 6): the leader invites, and invites expire after 60 s.
  - Everyone who came in the same lobby truck starts in one party automatically.
  - Teammates get name tags with health and distance, visible through the trees, plus a health list on the left.
  - If the leader leaves, the longest-standing member takes over.
- **Pings:** mark a spot up to 400 studs away for 8 s. Only your party sees it; if you have no party, everyone does.
- **Trading:**
  - Ask someone within 25 studs.
  - Offer up to 8 kinds of item from your backpack, and both press Ready.
  - The trade closes if you move 45 studs apart, or either player is downed, dies or leaves.
- **Difficulty with more players:** more Crawlers each night, and more health for the Forest King (from Stage 3).

## Monsters (Stage 3)

All numbers live in `Config.Monsters` and `src/shared/MonsterTypes.luau`. Health grows by up to +80% and damage by up to +60% by night 99.

| Monster | From | Behaviour |
|---|---|---|
| **The Watcher** | Night 1 | It watches from the tree line on nights 1–2, and it can be seen in daylight from day 2. It hunts from night 3. It is afraid of light until night 40. |
| **The Crawler** | Night 8 (2 guaranteed on night 10) | Fast and low. It goes for players who are alone and climbs over walls. It is afraid of light until night 60. |
| **The Mimic** | Night 20 (65% of nights) | Calls out with a real survivor's words. It is invisible until you get close, then ambushes. A pair of players makes it retreat. |
| **The Forest King** | Nights 50, 75 and 99 | The boss, and the only one of its kind. Its health scales with the number of players. It has a Slam (dodge the red ring), a Summon (Crawlers), a Charge and a Hit. It never retreats, and it crushes traps. Two players hitting it within 3 s stagger it for double damage; a solo player needs 5 quick hits. Killing it gives everyone a King's Heart. |

**What every monster does:**
- **Noise attracts:** sprinting, chopping, mining, building, fighting and smashed structures.
- **Darkness hides you:** sight drops to 45% at night. A lit flashlight makes you visible from 1.6× as far, sprinting from 1.3×, and fog cuts sight to 70%.
- **Hiding spots wear out:** a monster that loses you remembers where. The second time you hide in the same spot, it sees you there from further away.
- **The campfire:** monsters investigate campfires. Light-fearing monsters stop at the edge and circle until their "brave night" or a Blood Moon.
- **Groups:** a group of 3 makes a Watcher retreat, and a group of 2 makes a Crawler or a Mimic retreat. The King never retreats.
- **Dawn:** every monster fades away at dawn.

**Night 70** adds an extra Watcher, two extra Crawlers and a guaranteed Mimic. A **Blood Moon** brings 1.5× the monsters.

**How they look and scare (client only, nothing here affects the fight):**
- **Models** are built from parts on a bone skeleton (`src/client/MonsterModels.luau`):
  - **Watcher:** about 14 studs tall, black and ribbed, with a skull face, pinpoint eyes in hollow sockets, reverse knees and very long clawed arms.
  - **Crawler:** a pale spider body with six red eyes, a round toothed mouth and mandibles.
  - **Mimic:** looks like a survivor in a flannel shirt, until you see the long bent neck, the grin that wraps round its head and the arms that reach the ground.
  - **Forest King:** bark, moss, antlers, a bone mask and a glowing heart in a hollow chest.
- **They look at you:** heads turn to follow your camera, they twitch, and jaws open wider as they hunt.
- **Eyes glow through the dark** (they stay visible in fog) and turn red when a monster chases.
- **Jumpscare:** when a monster hits you, or a Mimic reveals itself close by, its face fills the screen for under a second with a shout and a shake. There's a 25 s cooldown. You can turn it off in Settings → Comfort.
- **Fear:** the screen edges darken and pulse, the view narrows slightly, and your flashlight flickers when a hunter is close.

**Scares in the forest (client only, they can't hurt you):** at night, more than 55 studs from camp, one small scare happens every 70–160 s, never the same twice in a row:
- something rustles in the bushes right behind you, and stops when you turn round
- a voice from the trees whispers your name, then "...over here..." (a subtitle shows it)
- two eyes shine 45–65 studs ahead and blink out when you look straight at them
- your flashlight dies for about 1.6 s (with *Reduce flashing* on, it only dims)

**Tools in hand:** the server decides what you hold and when you swing (`HeldItemService`). It sets attributes on your character, and every client draws the tool and the swing (`PoseController`). Your own swing starts at once on your screen; the server's echo doesn't play it twice.

**Spear:** costs 4 wood, 2 stone and 2 fibre. It does 14 damage per hit, every 0.6 s. Bare hands do 4 damage every 0.9 s.

## The lobby

Like many Roblox games, the experience can start in a lobby. Players spawn at a campfire at the edge of the forest, with a ranger station, notice boards, four pickup trucks and a gate where the road disappears into the trees. Sometimes a Watcher stands in the tree line and stares. Each player sees their own, and it vanishes if you look straight at it or walk toward it.

**How the trucks work:**
1. Walk into a truck's glowing circle (or up its ramp) to get in. You sit on a bench in the back.
2. The first one in is the **driver**. The driver picks the seats (1–6) or presses **GO NOW**. Everyone can press **LEAVE TRUCK**, or just jump out.
3. A 20 s countdown starts when the first player gets in. It drops to 5 s when every seat is taken, and to 3 s after GO.
4. When it ends, everyone in the truck is teleported together into a **new private forest server**. Nobody else can join that server.

The rules are in `src/shared/Queue.luau` and are tested (`tests/Queue.spec.luau`). The server decides everything. The client only asks ("seats", "go", "leave"), and every request is checked. Numbers live in `Config.Lobby`.

The lobby's player list and your card show your **level, title and best night**. They come from your forest save. The lobby reads it once and never writes it.

**The longest nights board:** a board next to the fire shows the top 10 best nights of all players. The forest server sends your new best night when you beat it (from the server's own count, never from the client). Scores are batched and written every 30 s, and the board refreshes every 60 s. It uses an `OrderedDataStore` (`BestNight_v1`). In Studio, test players have no real user id, so the board stays empty there.

### Publishing the two places (do this once)

A Roblox *experience* can hold several *places*. The lobby must be the **start place** (where Play takes people), and the forest a second place in the **same** experience.

1. Open `Lobby.rbxlx` in Studio. **File → Publish to Roblox**, and create a new experience (for example "99 Nights: The Unknown"). This becomes the start place.
2. Open `99NightsTheUnknown.rbxlx`. **File → Publish to Roblox As…**, pick the **same experience**, and publish it as a **new place** in it. (If Studio only offers to overwrite, add an empty place first in the Creator Dashboard: your experience → Places → Add, then overwrite that one.)
3. In **Game Settings** (or the Creator Dashboard), for each place:
   - **Forest:** Max Players **6**.
   - **Lobby:** Max Players around **20–30**.
4. Optional: in **Game Settings → Security**, turn on **Enable Studio Access to API Services** if you want saves to work while testing in Studio. Teleports between places of your own experience need no extra setting.

**Finding the forest:** with exactly two places in the experience, the lobby finds the forest by itself, and the forest finds the lobby. If you add more places, set `Config.Lobby.GamePlaceId` and `LobbyPlaceId` to the right place ids (the number in each place's URL).

**Test it:** play the published game from the Roblox website or app, not from Studio. In Studio the truck counts down and then tells you that teleports don't work there.

## The Unknown Event System

Each dawn, `NightPlanner` decides the coming night: whether there's an event and which one, plus weather, fog, moonlight, cold, wind and a colour palette. Its guarantees are tested:

- An event never repeats on consecutive nights, and each event has its own cooldown and earliest night.
- No two consecutive nights share the same event + weather + fog level.
- **THE FINAL WARNING** always comes true the next night.
- Milestone nights (10, 20, … 99) keep their scripted event and weather.
- Night 1 is quiet; a third quiet night in a row always gets an event.
- The game can mark events ineligible for the current situation.

| Event | Status |
|---|---|
| Blood Moon | **Works.** Red sky and grade, red monster eyes, 1.5× monsters, and light no longer keeps them out. |
| The Silence | **Works.** All ambience fades out, colours drain, and 20 s in, something walks straight at the camp (Stage 3). |
| Power Outage | **Works.** Camp lamps, built lanterns and the car headlight die. A backup generator lights up red; restore it with a 3.5 s hold. |
| The Fog | **Works.** Very thick fog. |
| Abandoned Signal | **Works.** Tune the radio to reveal a broadcast site; reaching it reveals a lore clue. |
| The Final Warning | **Works.** A cryptic message about tomorrow, which comes true. |
| Missing Survivor | **Works (Stage 2).** A camp survivor vanishes into the dark and calls out with a direction. Bring them back before dawn or they're gone for good. Only chosen when someone is in camp. |
| Strange Visitor | **Works (Stage 2).** A hooded figure at the fire offers one trade per player. About 30% of the time you get a Strange Idol instead of what it promised (kept for the endings later); 10% of the time it pays double. |
| The Stalker | **Written (Stage 3).** A Watcher follows one player, staying 40–60 studs away. If they sprint while it is within 70 studs, or after 150 s, it stops following and attacks. |
| The Hunt | **Written (Stage 3).** A larger, faster Watcher (1.8× health) is set on one player by name and tracks them even in the dark. Stay with the group. |
| The Voices | **Written (round 3).** From night 5. A pale light calls one player in a teammate's voice (only they hear it) and leads them away from camp. Follow it to the end and there's a stash (battery, food, pills or bandages) or an ambush (Crawlers, a Mimic later). The trap gets likelier every night: 35% on night 1, 75% by night 99. Sanity drains 1.6× faster, and voices come more often. |

## The places and the story

The forest has 10 places (`src/shared/Locations.luau`). The crash site, the village and the lake were there from Stage 1; the other 7 are built by `Landmarks.luau` when the server starts:

| Place | What's there | Mind |
|---|---|---|
| Crash site | the car, the note | normal |
| Abandoned village | cabins, crates | a little worse |
| Dark lake | a dock with a lantern | a little worse |
| Research Facility | a lab with a collapsed roof, a cracked containment tank, terminals, a fence and a floodlight | worse |
| Military Base | the landing pad (the ending), sandbags, tents, a watchtower, a truck, a radio mast | normal |
| Ancient Ruins | a ring of pillars, an altar marked with 99 lines, a fire bowl, rune stones | worse |
| Tunnels | a bunker entrance, a ramp down, a corridor with rails and flickering lamps, a cart, a room | much worse |
| Caves | a cave mouth, a winding tunnel, a chamber with a tally wall, a bedroll and glowing mushrooms | much worse |
| Monster Territory | a nest of logs, bones, skulls, clawed trees, a torn tent, red haze | very bad |
| Heart of the Forest | a giant beating tree with roots, veins and floating lights | the worst |

- **Discovery:** the first time you walk into a place this server, its name shows on screen. The first time ever, it's saved and pays XP.
- **The diary:** each place hides one page of M.'s diary (`src/shared/Lore.luau`). Press E on it to read it. Pages are saved forever; re-read them in Journal → Story, which also lists the places you've found and hints where missing pages are.
- **Loot:** each new place has 2–3 crates with its own loot table.
- **The Heart** pulses, its lights drift, and a choir plays when you stand near it.

## Sanity

Your mind is a fifth bar, **MIND** (0–100), decided by the server (`Shared/Sanity`, numbers in `Config.Sanity`):
- **Drains** at night away from a fire: faster in the dark than with a flashlight, faster on late nights (+60% by night 99), slower with a teammate within 25 studs (half), faster near a monster that's hunting, and faster in bad places (up to 2.2× at the Heart). Some events make it worse (The Voices 1.6×, Blood Moon and The Silence 1.3×, The Fog 1.2×).
- **Recovers** at any fire (0 → 100 in about 83 s) and slowly in daylight. The two worst places drain you even by day.
- **Below 60** scares come more often. **Below 35** you start to hallucinate: monsters at the edge of your view, whispers at your ear. **Below 25** you mutter to yourself, and monsters hear it. **Below 15** health stops regenerating, the screen turns grey and blurs at the edges, a teammate may "go down" (they didn't), and scares follow you even into camp and daylight.
- **Items:** Herbal Tea (+30) and Calming Pills (+55, found in the Facility, Caves and Territory).
- Dying doesn't cure it: you respawn with at least 40. Coming back from under 10 to 60 unlocks *Unbroken*.
- Hallucinations happen only on your screen. They can't hurt you.

## The ending (day 100)

When night 99 ends, the forest stays at dawn and `EndingService` runs the ending. The server decides everything; clients draw it from a few attributes.
1. **The radio:** 8 s after "YOU SURVIVED 99 NIGHTS", a radio call. A red flare and a tall smoke column appear on the landing pad at the Military Base. Everyone gets a marker over the pad and an objective line with a countdown.
2. **The forest doesn't let go:** every 22 s, Crawlers (and sometimes a Watcher) are sent at the pad from 70–120 studs away.
3. **Touchdown** after 2 minutes. The helicopter waits 40 s, and the Forest King comes for the pad.
4. **Lift-off:** everyone alive within 30 studs of the pad is rescued, downed or not. Rescued players can't be hurt, vanish from the pad, and their camera follows the helicopter away. Everyone else is left behind.
5. **The result screen:** RESCUED or LEFT BEHIND, what you did this run (nights, kills, revives, crafting, building, crates, pages, places, XP) and who made it out. Buttons: *Return to lobby* (published game only) or stay.

Rescued: +1,500 XP, the *Extraction* achievement, the *Extracted* title and the *Rescue Flare* beam. Left behind: a secret achievement.

## Wildlife and cooking

- **Deer and hares** live in the forest around camp (70–300 studs out) by day: 4 plus one per player, up to 9. They graze, wander, and bolt when you come close (deer at 22 studs, hares at 12, further if you sprint) or hit them. A deer outruns you for about 6 s, then stops.
- **Hunting:** hold the gather button on one in reach (the same Attack as monsters; the server checks reach and swing speed). A Spear kills a hare in one hit and a deer in three. A deer gives 3 Raw Meat, a hare 1.
- **Cooking:** Raw Meat is barely food (+6). At a fire, craft it into Cooked Meat (+45).
- At nightfall every animal vanishes.

## First-day goals

New players (level 1–2) see a checklist on the left: gather wood, stone and fibre, craft a spear, find food, be at the fire at nightfall, survive the first night. It ticks itself off from what the client can see (backpack, clock, fire), shows a hint for the next step only, and disappears after the first night or with its ✕. It's a guide only: it pays nothing and sends nothing to the server.

## Sound, effects and settings (Stage 6)

**How sound works.** Every sound is a named *cue* in `src/shared/SoundCues.luau` (62 cues: gathering, building, combat, each monster's voice, ambience, stings, four music layers, UI, and since round 3 the page turn, cooking sizzle, helicopter, flare, radio call, whispers and the Heart's choir). Each cue has a group (SFX, Voice, Ambience, Music, UI), a volume, a pitch range and a hearing range. To give a cue a sound, put an asset id in `Config.Sounds` under its name, e.g. `Chop = "rbxassetid://123"`. Nothing else needs changing.

**Which cues make sound today.** All 62 have asset ids in `Config.Sounds`. They come from Roblox's licensed Creator Store libraries: ProSoundEffects for effects and ambience, APM Music for music and stings, and Roblox's own UI sounds. Any experience may use these. Each id was checked against the Creator Store API to be an audio asset from one of those verified accounts. **They were chosen by name and length, not by listening**, so audition them in Studio. Weakest guesses: the Watcher, Crawler and death screams are pterodactyl vocals (Crawler pitched up), the Mimic reveal is a spider hiss, the King's roar is a lion, and the trap snap is a heavy metal latch mechanism (the libraries have no bear trap; a springy shears snip, 9114657218, is noted as an alternative). 16 cues (Chop, Mine, Build, Dismantle, StructureHit, StructureBreak, TrapSnap, MonsterHit, PlayerHurt, Downed, Revive, KingStep, KingSlam, UIClick, UIOpen, Ping) also have a fallback to a sound bundled with the Roblox client, used only if you empty their slot; the fallback plays at its own tuned pitch (`fallbackSpeed`), while real audio plays near its natural pitch. `SoundCues.spec` fails if any cue goes silent or a slot holds something that isn't an `rbxassetid://` id.

**What plays when:**
- **The server sends "Fx" events** to players within 350 studs: chop, mine, build, trap snap, structure break, monster hit, King slam, downed, revive, rescue and so on. Each one plays a cue plus particles at the spot. These events are cosmetic only.
- **Monsters:** the Watcher breathes, the Crawler skitters faster as it runs, and an unrevealed Mimic whispers. Each one shouts when it starts chasing (with a 7 s cooldown). Wind-ups have a warning sound. The King's footsteps shake the camera nearby. Deaths and departures release smoke.
- **Soundscape:**
  - Day and night ambience beds, wind that follows the night's wind strength, and rain in storms.
  - A crackle on every campfire within 80 studs.
  - Stings at dusk, at dawn and when an event begins.
  - Radio static during Abandoned Signal.
  - The Silence ducks the ambience and stops the music.
- **Music director:** calm by day; tension at night or during events; chase when you are being hunted; boss when the King is near. Layers crossfade. Danger cuts in at once, and calming down waits 1.5 s.
- **Feedback:**
  - Taking damage gives a red edge flash, a hurt sound and a small camera kick.
  - Below 35% health the screen edges pulse.
  - Anyone near you with low Warmth breathes out visible puffs.
  - There are sounds for toasts, achievements, level-ups (plus a gold glow), pings, the flashlight and swinging at monsters.
  - Windows pop open with a sound.
- **VFX** use only particle textures bundled with Roblox: wood chips, stone, leaves, dust, debris, ichor, sparks, embers, smoke, sparkles, breath, shockwave rings and glows.

**Settings (O / L1 / gear button):**
- **Sound:** volume for Master, Music, Effects & creatures, Ambience and Interface, adjusted with sliders (drag) or the – / + buttons (gamepad).
- **Comfort:** camera shake on/off, reduce flashing (lightning and damage flash at 30–40%), jumpscares on/off, fewer particles, and interface size from 80% to 125%.
- **Controls:** a list for the device you're using.

**Return to lobby** sits in the Settings header. It appears only in the published game, when the experience has a lobby place. Press it twice to confirm. Your progress is saved as you leave, like any other way of leaving.

Settings apply instantly. They're sent to the server about 1.5 s after the last change, where they are sanitized (5% steps, clamped) and saved with your profile.

## Shop and security (Stage 7)

### The shop: fair and cosmetic only

Everything for sale is cosmetic. `Shop.spec` fails the build if anything else slips in.

| Item | Type | Suggested price | Gives |
|---|---|---|---|
| Ember / Moonlight / Spectral / Rose Beam | Developer product | 49 R$ each | one flashlight beam colour |
| Four Lights Bundle | Developer product | 149 R$ | all four beams |
| Title: Firewatch / Lantern Bearer | Developer product | 25 R$ each | a title under your name |
| Tip the developer | Developer product (repeatable) | 10 R$ | the "Patron of the Camp" title, once; nothing else |
| Supporter Pass | Game pass | 199 R$ | the "Supporter" title and the Gold beam |

The shop never sells:
- health, damage, speed, items, XP, revives or monster changes
- random rewards
- timers or "limited time" offers
- cosmetics you can earn by playing, which stay earn-only

Beam colours change only the colour, never brightness or range.

**Setting it up (required before anything is on sale):**
1. In the Creator Dashboard, under your experience's Monetization, create one developer product per row above (not the pass). Then create one game pass for Supporter. Set the prices you want; the shop reads the real price from Roblox.
2. Paste each id into `Config.Monetization.Products` / `.Passes` in `src/shared/Config.luau`. Until then the id is `0`, and the item shows "Not on sale".
3. To test in Studio, turn on *Game Settings → Security → Enable Studio Access to API Services* (needed for saving, which purchases depend on). Studio purchases are test purchases: no Robux are charged.
4. Never rename a cosmetic's `id` in `Cosmetics.luau` once it is sold. Saves store the id, and an unknown id is dropped on load.

**How a purchase is granted (server only):**
- **Prompting:** the client's Buy button only asks the server. The server checks the item, the id and that you don't already own it all, then opens Roblox's prompt. Nothing the client says grants anything.
- **Developer products:** these are granted only in `MarketplaceService.ProcessReceipt`. The receipt's `PurchaseId` is written into the profile together with the cosmetics, and the profile is saved immediately. The server tells Roblox "granted" only after that save succeeds.
- **When granting fails:** if the save fails, or your profile hasn't loaded, or you're on a temporary unsaved profile, the server answers "not processed yet". Roblox then delivers the receipt again later, possibly to another server, which can tell from the saved `PurchaseId` whether it was already granted. A purchase is never lost and never granted twice.
- **Game passes:** these are checked with `UserOwnsGamePassAsync` each time your profile loads, and granted as soon as a purchase finishes.
- **New items** are equipped straight away; change them in the Journal's Looks tab.

### Security: the client is never trusted

- **Every client → server remote goes through `Guard.connect`:**
  - It enforces a per-player rate limit.
  - It rejects calls with more than 8 arguments.
  - It runs the handler protected, so junk arguments can't break anything.
  - On top of that, each handler checks types, NaN, ranges, distances, ownership and state.
  - The build-time audit enforces all this.
- **The server owns everything that matters:** health, hunger, items, crafting, building, damage, XP, saves and purchases. The client sends only requests ("gather this", "place that here") and gets snapshots back.
- **Items can't be duplicated:**
  - Inventory changes are all-or-nothing (`Inventory.spec`), and trades swap atomically (`Trade.spec`).
  - Backpacks aren't saved between servers, so there's nothing to duplicate across servers.
  - The save lock stops two servers writing one profile (`SessionLock.spec`).
- **Movement (`AntiCheatService`):** the server samples every character 4 times a second.
  - It uses a travel budget, so lag spikes of 1–2 s are fine.
  - Speeding, teleporting, flying up or hovering in the air puts you back at your last position on the ground and adds strikes.
  - Strikes decay over time. A sustained score of 30 removes the player with a polite message. This is about 5 s of constant speed-hacking; occasional lag never gets close.
  - Server-made moves (respawns, bedrolls) get a short grace period.
  - Studio never kicks, and `Config.Security.KickEnabled = false` turns kicking off everywhere (log only).
- **No unanchored server parts** for exploiters to fling, no free-text input (so no chat-filter risk), and no RemoteFunctions.

## Performance (Stage 8)

**Streaming and LOD:**
- `StreamingEnabled` is on: the target radius is 640 studs and the minimum 128.
- Trees are atomic streaming models with `StreamingMesh` LOD, so distant trees are cheap imposter meshes.
- The camp is a **Persistent** model, so its firelight (the landmark at night), the radio and storage are always loaded on every client.
- Client code reads the world through tags and handles parts streaming in and out. Far teammates' tags hide when their characters stream out.

**Server:**
- **Tag cache:** per-tick tag lookups (fires, lights, traps, spike fences) read cached lists (`server/Tags`). `GetTagged` was being called several times per monster per tick, building a new table each time.
- **Fewer monster updates:** a monster's position is only re-sent when it actually moved or turned, which saves replication for idle and watching monsters.
- **Profiler:** the main loops run through `Perf.wrap`, so they show by name in the MicroProfiler and in the 30 s timing report.
- **Leak audit:** every per-player table on the server is cleared when the player leaves (checked by hand for this stage).

**Client:**
- **Monster animation LOD:** monsters are posed every frame within 140 studs, 30 times a second out to 300, and hidden beyond that.
- **Transparency writes:** a monster's parts are only rewritten when its fade actually changes, no longer every frame.
- **Lighting:** values are written 20 times a second, not every frame (lightning flashes still update every frame), because the look already eases over seconds.
- **Gather scan:** the gather target scan reuses its query parameters.

**Bug fixed:** monster rigs are positioned only when animated. So a monster spawning more than 300 studs from every player would fade in, unposed, at the world origin, which is the middle of the camp. Rigs are now hidden until they're in range, and posed on the first frame.

**Loading screen:** shows the title and the note's warning until the game, your save and your character have loaded (it gives up after 30 s). The opening banner waits for it.

## Status — honest list

**Done and tested outside Studio:**
- the event planner, including the eligibility rule
- the sky clock maths
- the inventory maths
- the monster AI's decisions (15 scenarios in `MonsterBrain.spec`)
- the party rules (`Party.spec`) and the trade rules and swap (`Trade.spec`)
- levels, achievements, missions, cosmetics and the save-data sanitizer (`Progression.spec`)
- the save-locking rules with simulated competing servers (`SessionLock.spec`)
- the sound cue table: bundled fallbacks exist, and `Config.Sounds` and the cue list match one to one (`SoundCues.spec`)
- the shop's fairness rules and exactly-once receipt granting (`Shop.spec`)
- the movement checks and strike scores, including what must not be flagged (`Security.spec`)
- the remote audit (every client remote guarded, once), across both places
- the name audit (sound cues, effects, items and stats named in the code all exist)
- the lobby's truck rules (`Queue.spec`)
- which tool is in hand and the swing pose maths (`Held.spec`), and truck crews joining one party (`Party.spec`)
- the balance promises (`Balance.spec`) and the per-tick logic cost (`Bench.spec`)
- the settings sanitizer (`Progression.spec`)
- strict type-checking of every script against the Roblox API
- both place builds (forest and lobby)

**Written but not yet play-tested in Studio** (no Studio in the build environment):
- Stage 1: the map's look, lighting balance and survival tuning
- everything in Stage 2: gathering feel and ranges, placement and ghost colours, window layouts on each device, NPC poses, and economy balance (costs, yields, drop rates)
- the monsters in the 3D world (Stage 3):
  - how the procedural models and animations look
  - steering around trees and terrain (monsters could get stuck on some obstacles)
  - attack ranges and timing
  - the King fight, and difficulty and balance in general
  - how the fear effect feels
  - the Stalker, Hunt and Silence events with real monsters
  - performance with 14 monsters and 6 players (the logic is benchmarked; engine cost is not)
- Stage 4 in a real multi-client session:
  - the downed pose: lying face down, crawling, and other players walking through you
  - prompt timing for revives
  - layouts of the TEAM and trade windows on phone and gamepad
  - billboards at long range
- Stage 6: how any of it sounds or looks in game:
  - volume balance and 3D falloff ranges
  - particle sizes and amounts
  - shake strength
  - whether the music director switches at the right moments
  - the Settings window on phone and gamepad
- Stage 7 against real Roblox services:
  - real purchase prompts and receipts
  - price loading
  - game pass checks
  - the shop window on each device
  - how the movement checks behave with real network ownership, physics and lag (thresholds may need tuning after playtests)
- Stage 8 in a live server:
  - real frame times and server heartbeat with 6 players
  - memory and instance counts
  - how streaming feels at the map edges
  - the loading screen on a slow phone
- **After Stage 8 (not seen in Studio yet):**
  - **the new monster models:** checked only in a rough shape render made outside Roblox. Real lighting, sizes on screen and the head-turning need a look in Studio.
  - **jumpscares and fear effects:** timing and how strong they feel
  - **the camp and crash-site props:** they sit on the terrain by raycast, so some may float or sink a little
  - **the lobby:**
    - the map's look and lighting
    - trucks: seating players with `Seat:Sit`, stepping off, pads
    - the panel on phone and gamepad
    - **the teleport** (it can only run in a published game with two places)
    - the TeleportOptions property names: Roblox has renamed these before, so the code tries the current way and falls back to `ReserveServer`. Check the Output for `[LobbyTrucks]` warnings on the first live test.
- **Round 2 (not seen in Studio yet):**
  - **tools in hand:** the grip position and angle may look off; the tools are made from simple parts in code. The arm swing changes the shoulder joint, so it may fight a little with Roblox's walk animation.
  - **downed pose:** the body is turned by the root joint, so the character is still "standing" for physics. It may hover or sink slightly on slopes; the drop height may need tuning per avatar. Other players may still bump into the invisible upright root part where you lie.
  - **the leaderboard:** only works in a published game (or Studio with API Services on and a real account). Not tested against a real OrderedDataStore.
  - **truck crew party:** only happens in a real truck server (`PrivateServerId` set). Can't be tested in Studio.
  - **scares:** how often they come, how loud they are, and if the eyes are visible enough on a dark night.
- **Round 3 (not seen in Studio yet):**
  - **the 7 places:** checked only as rough renders made outside Roblox, and by reading the part positions. They sit on terrain the server flattens first; some props may still float, sink, or clip trees at the edges. The tunnel and cave are carved out of terrain: check that you can walk all the way in, that the ceiling doesn't let light through, and that monsters don't get stuck at the entrances.
  - **sanity balance:** the drain numbers are checked against the design (`Balance.spec`), but not how it feels. The hallucinated monsters use the real monster models; check they look like part of the world, not pasted on.
  - **the ending:** the helicopter is built from parts in code. Its approach path is a straight line from far away and may pass through hills or tall trees. The King arriving at the pad may be too hard (or too easy) for small groups. The result screen layout on phones.
  - **THE VOICES:** the light moves in a straight-ish line and can pass through trees and rocks. The ambush uses the normal monster spawner, which can fail if too many monsters are already alive (then it just says the light went out).
  - **animals:** they don't avoid trees or rocks (they walk through them), only water, steep slopes and the map edge. Their legs swing simply; hares hop by bobbing. Their hit reach and flee speeds need a feel test.
  - **the first-day checklist:** position on small phones next to the party list.
- Stage 5 against real DataStores:
  - real save/load timing, and lock hand-over between two live servers
  - the shutdown save
  - Journal and XP bar layouts on each device
  - XP balance over real play

**Known gaps:**
- **Animations:** monsters animate procedurally, and the player's swings and downed pose are done in code (joint angles), not real animations. They will look simpler than hand-made ones from Studio's Animation Editor. NPCs still stand still.
- **Audio content:** every cue has a sound, but none of the 62 library picks has been listened to (see *Which cues make sound today*). None of them is a built-in placeholder any more.
- **No hit-stop or gore:** a hit gives you a sound, particles and a flash.
- **Tools in hand are for show:** you still only need the tool in your backpack; there's no slot to choose what to hold. The best tool you own shows, and it changes to the right one when you use it.
- **The downed crawl has no arm or leg movement:** the body lies flat and slides while you crawl, with a small breathing motion.
- **Gamepad UI navigation is untested:** the TEAM and trade windows use ordinary buttons, which Roblox's gamepad selection should reach, but this hasn't been tried.
- **Parties don't follow you between servers:** they last for one server. To play together, get in the same lobby truck; it takes the whole group to one forest server. Joining friends also works through Roblox's own Join and Invite. A truck group becomes one in-game party automatically.
- **A private forest server can't be rejoined:** if you leave a truck's forest server, you can't get back into that same run; take a new truck. Nobody else can join a group's server mid-run either.
- **Monster pathfinding is local steering, not PathfindingService:** cheap and fine in the open forest, but a monster can get stuck behind a long cliff or lake edge until its target moves.
- **The run isn't saved:** camp, storage, structures, survivors and backpacks last for one server's run. Only the player profile (progression) persists. Saving a whole run would need reserved or private servers keyed to the run; that's a possible later addition.
- **Nothing is on sale until you add ids:** every product and pass id in `Config.Monetization` is `0`, because only you can create them in the Creator Dashboard.
- **What the movement check can't see:**
  - small speed boosts inside its tolerance (up to about 35 studs/s, against a 23 studs/s sprint)
  - noclip through walls (only flying, speeding and teleporting are checked)
  - aimbot-style input automation (attack reach and swing rate are still enforced on the server)
- **No moderation tools:** there's no admin panel, ban list or report button. Bans would use Roblox's Ban API (`Players:BanAsync`), which isn't wired in.
- **Late-night danger is by design:** under a Blood Moon, and for The Hunt's Watcher, a Watcher is faster than a sprint on late nights, and Crawlers always are. Light, fire, traps and teammates are the answer, not running.
- **Instance counts weren't measured:** the map builds about 1,500 trees plus scatter at server start. Its real instance count and memory need Studio's Developer Console (Memory tab).
- **Survivors don't move:** they appear at the fire when rescued, without walking there, and monsters ignore them.
- **Art and audio quality:** premium visuals still need custom meshes, and the library audio still needs auditioning. See Stage 1's notes.

## What's next

All eight build stages are written, plus three rounds of additions. Before launch:
1. **Play-test in Studio** using the checklist under *Testing in Studio*. Fix what feels wrong (tuning lives in `Config`), and rerun `./run-checks.sh` after each change.
2. **Audition the audio:** listen to each id in `Config.Sounds` and swap any that don't fit.
3. **Set up the shop:** create the products and pass and paste their ids into `Config.Monetization`.
4. **Publish both places** as described under *The lobby*: the lobby as the start place, the forest as a second place, with Max Players 6 for the forest. Turn on API Services.
5. **Run a live server with friends:** watch the `PerfReport` timings and the `[Security]` log for false positives, and tune `Config.Security` if needed.
6. **Art and animation:** real swing and crawl animations, NPC idles, and custom meshes, if you want visuals beyond the procedural ones.
