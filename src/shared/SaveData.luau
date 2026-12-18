--!strict
-- The saved player profile: its shape, its defaults, and `sanitize`, which
-- turns whatever came out of the DataStore (old versions, corruption,
-- hand-edited data) into a valid profile. Pure Luau (tested).
--
-- What is saved: progression (XP), lifetime stats, achievements, missions,
-- cosmetics, and play time. What is NOT saved: the run itself (camp,
-- backpacks, the night count). Each server is one 99-night run.

local SaveData = {}

SaveData.Version = 1
-- Where profiles live. The forest's DataService reads and writes them; the
-- lobby only reads them (to show your level), so both use these.
SaveData.StoreName = "PlayerProfiles_v1"
-- The furthest night reached, per player (an OrderedDataStore): the forest
-- writes it, the lobby's board reads it.
SaveData.LeaderboardName = "BestNight_v1"
function SaveData.keyFor(userId: number): string
	return "player_" .. userId
end
SaveData.MaxStats = 200 -- distinct stat keys kept
SaveData.MaxStatValue = 1e12

export type MissionState = { id: string, goal: number, start: number, xp: number }

export type Settings = {
	master: number, -- 0..1
	music: number,
	sfx: number, -- effects and monster voices
	ambience: number,
	ui: number,
	shake: boolean, -- camera shake
	reduceFlashing: boolean, -- softer lightning and damage flashes
	reducedEffects: boolean, -- fewer particles
	jumpscares: boolean, -- a monster's face fills the screen when it hits you
	uiScale: number, -- 0.8..1.25
}

export type Profile = {
	version: number,
	xp: number,
	stats: { [string]: number },
	achievements: { [string]: number }, -- id -> unix time unlocked
	missions: { MissionState },
	missionRerollAt: number, -- unix time the next free reroll is allowed
	cosmetics: { equipped: { [string]: string }, owned: { [string]: number } },
	firstJoin: number,
	lastJoin: number,
	playSeconds: number,
	settings: Settings,
	receipts: { [string]: number }, -- Robux receipt PurchaseId -> unix time granted
	purchases: { [string]: number }, -- shop item id -> times bought
}

SaveData.MaxReceipts = 500

-- Lookups for what exists, passed in so this module has no dependencies.
export type Known = {
	achievements: { [string]: any },
	missions: { [string]: any }, -- entries have goals: { number }
	cosmetics: { [string]: any }, -- entries have slot: string
	cosmeticDefaults: { [string]: string },
}

function SaveData.defaultSettings(): Settings
	return {
		master = 1,
		music = 0.6,
		sfx = 1,
		ambience = 0.8,
		ui = 0.7,
		shake = true,
		reduceFlashing = false,
		reducedEffects = false,
		jumpscares = true,
		uiScale = 1,
	}
end

local function vol(v: any, default: number): number
	if typeof(v) ~= "number" or v ~= v then
		return default
	end
	return math.clamp(math.floor(v * 20 + 0.5) / 20, 0, 1) -- 5% steps
end

-- Settings come from the client: every field is checked.
function SaveData.sanitizeSettings(raw: any): Settings
	local s = SaveData.defaultSettings()
	if typeof(raw) ~= "table" then
		return s
	end
	s.master = vol(raw.master, s.master)
	s.music = vol(raw.music, s.music)
	s.sfx = vol(raw.sfx, s.sfx)
	s.ambience = vol(raw.ambience, s.ambience)
	s.ui = vol(raw.ui, s.ui)
	if typeof(raw.shake) == "boolean" then
		s.shake = raw.shake
	end
	if typeof(raw.reduceFlashing) == "boolean" then
		s.reduceFlashing = raw.reduceFlashing
	end
	if typeof(raw.reducedEffects) == "boolean" then
		s.reducedEffects = raw.reducedEffects
	end
	if typeof(raw.jumpscares) == "boolean" then
		s.jumpscares = raw.jumpscares
	end
	if typeof(raw.uiScale) == "number" and raw.uiScale == raw.uiScale then
		s.uiScale = math.clamp(math.floor(raw.uiScale * 20 + 0.5) / 20, 0.8, 1.25)
	end
	return s
end

function SaveData.default(now: number, known: Known): Profile
	local equipped = {}
	for slot, id in known.cosmeticDefaults do
		equipped[slot] = id
	end
	return {
		version = SaveData.Version,
		xp = 0,
		stats = {},
		achievements = {},
		missions = {},
		missionRerollAt = 0,
		cosmetics = { equipped = equipped, owned = {} },
		firstJoin = now,
		lastJoin = now,
		playSeconds = 0,
		settings = SaveData.defaultSettings(),
		receipts = {},
		purchases = {},
	}
end

local function num(v: any, default: number, min: number, max: number): number
	if typeof(v) ~= "number" or v ~= v then
		return default
	end
	return math.clamp(v, min, max)
end

-- Always returns a valid profile, keeping everything valid from `raw`.
function SaveData.sanitize(raw: any, now: number, known: Known): Profile
	local p = SaveData.default(now, known)
	if typeof(raw) ~= "table" then
		return p
	end
	-- (Future versions migrate here: if raw.version < 2 then ... end)
	p.xp = math.floor(num(raw.xp, 0, 0, SaveData.MaxStatValue))
	p.firstJoin = num(raw.firstJoin, now, 0, now)
	p.lastJoin = num(raw.lastJoin, now, 0, now)
	p.playSeconds = num(raw.playSeconds, 0, 0, SaveData.MaxStatValue)
	p.missionRerollAt = num(raw.missionRerollAt, 0, 0, now + 3600)
	p.settings = SaveData.sanitizeSettings(raw.settings)

	if typeof(raw.stats) == "table" then
		local count = 0
		for k, v in raw.stats do
			if typeof(k) == "string" and #k <= 40 and typeof(v) == "number" and v == v then
				count += 1
				if count > SaveData.MaxStats then
					break
				end
				p.stats[k] = math.floor(math.clamp(v, 0, SaveData.MaxStatValue))
			end
		end
	end

	if typeof(raw.achievements) == "table" then
		for id, t in raw.achievements do
			if typeof(id) == "string" and known.achievements[id] ~= nil then
				p.achievements[id] = num(t, now, 0, now)
			end
		end
	end

	if typeof(raw.missions) == "table" then
		local seen: { [string]: boolean } = {}
		for _, m in raw.missions do
			if #p.missions >= 3 then
				break
			end
			if typeof(m) == "table" and typeof(m.id) == "string" and not seen[m.id] then
				local def = known.missions[m.id]
				if def and typeof(m.goal) == "number" and table.find(def.goals, m.goal) then
					seen[m.id] = true
					table.insert(p.missions, {
						id = m.id,
						goal = m.goal,
						start = math.floor(num(m.start, 0, 0, SaveData.MaxStatValue)),
						xp = math.floor(num(m.xp, 0, 0, 100000)),
					})
				end
			end
		end
	end

	-- Receipts: keep the newest MaxReceipts valid ones. Dropping these would
	-- let a re-delivered receipt grant twice, so they are kept generously.
	if typeof(raw.receipts) == "table" then
		local list: { { id: string, t: number } } = {}
		for id, t in raw.receipts do
			if typeof(id) == "string" and #id > 0 and #id <= 64 and typeof(t) == "number" and t == t then
				table.insert(list, { id = id, t = math.clamp(t, 0, now) })
			end
		end
		table.sort(list, function(a: { id: string, t: number }, b: { id: string, t: number }): boolean
			if a.t ~= b.t then
				return a.t > b.t
			end
			return a.id < b.id
		end)
		for i = 1, math.min(#list, SaveData.MaxReceipts) do
			p.receipts[list[i].id] = list[i].t
		end
	end
	if typeof(raw.purchases) == "table" then
		local count = 0
		for id, n in raw.purchases do
			if typeof(id) == "string" and #id <= 40 and typeof(n) == "number" and n == n and n >= 1 then
				count += 1
				if count > 100 then
					break
				end
				p.purchases[id] = math.floor(math.min(n, 1e6))
			end
		end
	end

	local cos = raw.cosmetics
	if typeof(cos) == "table" then
		if typeof(cos.owned) == "table" then
			for id, t in cos.owned do
				if typeof(id) == "string" and known.cosmetics[id] then
					p.cosmetics.owned[id] = num(t, now, 0, now)
				end
			end
		end
		if typeof(cos.equipped) == "table" then
			for slot, id in cos.equipped do
				local def = typeof(id) == "string" and known.cosmetics[id]
				if typeof(slot) == "string" and def and def.slot == slot then
					p.cosmetics.equipped[slot] = id
				end
			end
		end
	end
	return p
end

return SaveData
