--!strict
-- EventDirector: the Unknown Event System on the server.
--
-- At each dawn it asks NightPlanner for the coming night's plan and publishes
-- the night's look (weather, fog, wind, palette) as Workspace attributes.
-- At nightfall it starts the planned event and announces it; at dawn it stops
-- it. Clients only render what these attributes say.
--
-- Published attributes: ActiveEvent, Weather, NightFog, Moonlight, Palette,
-- TempOffset, MonsterAggression (read by MonsterService), PowerOut.
--
-- Studio only: set Workspace attribute DebugForceEvent = "<EVENT_ID>" before
-- nightfall to force that event for the coming night.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local NightEvents = require(Shared.NightEvents)
local NightPlanner = require(Shared.NightPlanner)
local Remotes = require(Shared.Remotes)

local Stats = require(script.Parent.Parent.Stats)
local DayNightService = require(script.Parent.DayNightService)
local MapBuilder = require(script.Parent.MapBuilder)
local MonsterService = require(script.Parent.MonsterService)
local SurvivorService = require(script.Parent.SurvivorService)
local VoicesService = require(script.Parent.VoicesService)

local EventDirector = {}

-- start may return a subtitle that replaces the event's default one.
type Handler = {
	start: () -> ...any,
	stop: () -> (),
}

local announce: RemoteEvent
local notify: RemoteEvent
local mapInfo: MapBuilder.MapInfo
local planner: NightPlanner.NightPlanner
local plans: { [number]: NightPlanner.Plan } = {}
local activeHandler: Handler? = nil
local activeId: string? = nil
local cluesFound: { [string]: boolean } = {}

local function say(text: string, kind: string?)
	notify:FireAllClients({ text = text, kind = kind or "info" })
end

------------------------------------------------------------------------------
-- Event handlers. Purely visual/audio events (fog, silence) need nothing here:
-- clients react to ActiveEvent directly.
------------------------------------------------------------------------------

local function setCampPower(on: boolean)
	Workspace:SetAttribute("PowerOut", not on)
	for _, light in CollectionService:GetTagged("ArtificialLight") do
		if light:IsA("Light") then
			light.Enabled = on
			local bulb = light.Parent
			if bulb and bulb:IsA("BasePart") and bulb.Name == "LampBulb" then
				bulb.Material = if on then Enum.Material.Neon else Enum.Material.Glass
				bulb.Color = if on then Color3.fromRGB(255, 214, 150) else Color3.fromRGB(60, 56, 50)
			end
		end
	end
	-- The camp's string lights and lantern (MapBuilder tags them CampBulb).
	for _, bulb in CollectionService:GetTagged("CampBulb") do
		if bulb:IsA("BasePart") then
			bulb.Material = if on then Enum.Material.Neon else Enum.Material.Glass
			bulb.Color = if on then Color3.fromRGB(255, 196, 120) else Color3.fromRGB(60, 56, 50)
			local light = bulb:FindFirstChildOfClass("PointLight")
			if light then
				light.Enabled = on
			end
		end
	end
end

local outageConn: RBXScriptConnection? = nil
local outageGenerator: BasePart? = nil

local function stopOutage()
	if outageConn then
		outageConn:Disconnect()
		outageConn = nil
	end
	if outageGenerator then
		local prompt = outageGenerator:FindFirstChild("RestorePower") :: ProximityPrompt?
		local light = outageGenerator:FindFirstChild("StatusLight") :: PointLight?
		if prompt then
			prompt.Enabled = false
		end
		if light then
			light.Enabled = false
		end
		outageGenerator = nil
	end
	setCampPower(true)
end

local signalConn: RBXScriptConnection? = nil
local signalSite: BasePart? = nil
local signalWatch: thread? = nil

local SIGNAL_CLUES = {
	"Scratched into the wall: \"THEY LISTEN AT 99.1\"",
	"A logbook page: \"Subject M. walked into the trees on night 41. We still hear her.\"",
	"A faded map with the lake circled three times.",
	"A tape label: \"FACILITY - DO NOT BROADCAST\"",
	"A child's drawing of a crowned figure among the trees.",
}

local function stopSignal()
	if signalConn then
		signalConn:Disconnect()
		signalConn = nil
	end
	if signalWatch then
		task.cancel(signalWatch)
		signalWatch = nil
	end
	if signalSite then
		local gui = signalSite:FindFirstChild("Beacon") :: BillboardGui?
		if gui then
			gui.Enabled = false
		end
		local mast = signalSite.Parent and signalSite.Parent:FindFirstChild("Mast")
		local light = mast and mast:FindFirstChild("SignalLight") :: PointLight?
		if light then
			light.Enabled = false
		end
		signalSite = nil
	end
	local radioPrompt = mapInfo.radio:FindFirstChild("Radio") :: ProximityPrompt?
	if radioPrompt then
		radioPrompt.ActionText = "Listen"
	end
end

local handlers: { [string]: Handler } = {
	BLOOD_MOON = {
		start = function()
			Workspace:SetAttribute("MonsterAggression", 1.75)
		end,
		stop = function()
			Workspace:SetAttribute("MonsterAggression", 1)
		end,
	},
	THE_SILENCE = {
		start = function()
			Workspace:SetAttribute("MonsterAggression", 1.25)
			-- In the quiet, something walks straight for the camp.
			task.delay(20, MonsterService.silenceApproach)
		end,
		stop = function()
			Workspace:SetAttribute("MonsterAggression", 1)
		end,
	},
	THE_STALKER = {
		start = function()
			task.delay(8, MonsterService.startStalker)
		end,
		stop = MonsterService.stopStalker,
	},
	THE_HUNT = {
		start = function()
			local name = MonsterService.startHunt()
			if name then
				return "It has chosen " .. name .. ". Keep them close. Keep them in the light."
			end
			return nil
		end,
		stop = MonsterService.stopHunt,
	},
	THE_FOG = {
		start = function() end,
		stop = function() end,
	},
	THE_VOICES = {
		start = function()
			VoicesService.start((Workspace:GetAttribute("Day") or 1) :: number)
			return nil
		end,
		stop = VoicesService.stop,
	},
	FINAL_WARNING = {
		start = function() end,
		stop = function() end,
	},
	MISSING_SURVIVOR = {
		start = function()
			local name = SurvivorService.startMissing()
			if name then
				return name .. " is gone from camp. Their bedroll is still warm. Find them before morning."
			end
			-- Only reachable through a locked warning or a forced night.
			return "You count heads twice. Everyone is here. So who answered from the trees?"
		end,
		stop = SurvivorService.stopMissing,
	},
	STRANGE_VISITOR = {
		start = function()
			SurvivorService.startVisitor()
			return nil
		end,
		stop = SurvivorService.stopVisitor,
	},
	POWER_OUTAGE = {
		start = function()
			setCampPower(false)
			local spots = mapInfo.generatorSpots
			local generator = spots[math.random(1, #spots)]
			outageGenerator = generator
			local prompt = generator:FindFirstChild("RestorePower") :: ProximityPrompt
			local light = generator:FindFirstChild("StatusLight") :: PointLight
			prompt.Enabled = true
			light.Enabled = true
			outageConn = prompt.Triggered:Connect(function(player: Player)
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if not root or (root.Position - generator.Position).Magnitude > prompt.MaxActivationDistance + 4 then
					return -- reject triggers from players who are not actually there
				end
				stopOutage()
				say(player.DisplayName .. " restored the backup power.", "success")
			end)
		end,
		stop = stopOutage,
	},
	ABANDONED_SIGNAL = {
		start = function()
			local radioPrompt = mapInfo.radio:FindFirstChild("Radio") :: ProximityPrompt
			radioPrompt.ActionText = "Tune in"
			local sites = mapInfo.signalSites
			local site = sites[math.random(1, #sites)]
			signalSite = site
			signalConn = radioPrompt.Triggered:Connect(function(player: Player)
				if signalSite ~= site then
					return
				end
				local gui = site:FindFirstChild("Beacon") :: BillboardGui?
				if gui and not gui.Enabled then
					gui.Enabled = true
					local mast = site.Parent and site.Parent:FindFirstChild("Mast")
					local light = mast and mast:FindFirstChild("SignalLight") :: PointLight?
					if light then
						light.Enabled = true
					end
					say(player.DisplayName .. " decoded the broadcast. A location is marked.", "event")
				end
			end)
			-- Watch for anyone reaching the source of the signal.
			signalWatch = task.spawn(function()
				while signalSite == site do
					task.wait(0.5)
					local gui = site:FindFirstChild("Beacon") :: BillboardGui?
					if gui and gui.Enabled then
						for _, player in Players:GetPlayers() do
							local character = player.Character
							local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
							if root and (root.Position - site.Position).Magnitude < 14 then
								local clue = SIGNAL_CLUES[table.find(mapInfo.signalSites, site) or 1]
								if not cluesFound[clue] then
									cluesFound[clue] = true
									Workspace:SetAttribute("CluesFound", (Workspace:GetAttribute("CluesFound") or 0) :: number + 1)
									Stats.add(player, "CluesFound")
								end
								say(player.DisplayName .. " found the source. " .. clue, "clue")
								signalWatch = nil
								stopSignal()
								return
							end
						end
					end
				end
			end)
		end,
		stop = stopSignal,
	},
}

------------------------------------------------------------------------------

local function publishProfile(plan: NightPlanner.Plan)
	local p = plan.profile
	Workspace:SetAttribute("Weather", p.weather)
	Workspace:SetAttribute("NightFog", p.fogDensity)
	Workspace:SetAttribute("Moonlight", p.moonlight)
	Workspace:SetAttribute("Palette", p.palette)
	Workspace:SetAttribute("TempOffset", p.tempOffset)
	-- Wind moves grass decoration, clouds and particles on every client.
	local dir = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5)
	if dir.Magnitude < 0.01 then
		dir = Vector3.new(1, 0, 0)
	end
	Workspace.GlobalWind = dir.Unit * (4 + p.wind * 26)
end

local function onDayStarted(day: number)
	-- Plan tonight now, so the day already shows tonight's weather building.
	local plan = planner:planNight(day, function(id: string): boolean
		-- Survivors can only go missing if someone is in camp.
		if id == "MISSING_SURVIVOR" then
			return SurvivorService.campCount() > 0
		end
		return true
	end)
	plans[day] = plan
	publishProfile(plan)

	local milestone = Config.Milestones[day]
	if milestone and milestone.dayHint then
		task.delay(8, say, milestone.dayHint, "omen")
	end
	if day > 1 then
		announce:FireAllClients({
			title = "DAY " .. day,
			subtitle = string.format("You survived night %d. %d to go.", day - 1, Config.Time.TotalNights - day + 1),
			style = "dawn",
		})
	end
end

local function onNightStarted(night: number)
	local plan = plans[night]
	local eventId = plan and plan.eventId

	if RunService:IsStudio() then
		local forced = Workspace:GetAttribute("DebugForceEvent")
		if typeof(forced) == "string" and forced ~= "" then
			if handlers[forced] then
				eventId = forced
			else
				warn("[EventDirector] DebugForceEvent: no handler for " .. forced)
			end
			Workspace:SetAttribute("DebugForceEvent", "")
		end
	end

	local milestone = Config.Milestones[night]
	local def = eventId and NightEvents.byId[eventId]
	local handler = eventId and handlers[eventId]

	if def and handler then
		activeId = eventId
		activeHandler = handler
		Workspace:SetAttribute("ActiveEvent", eventId)
		local ok, result = pcall(handler.start)
		if not ok then
			warn("[EventDirector] " .. tostring(eventId) .. " failed to start: " .. tostring(result))
		end
		local subtitle = if ok and typeof(result) == "string" then result else def.subtitle
		if eventId == "FINAL_WARNING" and plan and plan.warnsOf then
			local target = NightEvents.byId[plan.warnsOf]
			subtitle = target and target.warning or subtitle
		end
		announce:FireAllClients({
			title = if milestone then milestone.title .. "  -  " .. def.name else def.name,
			subtitle = if milestone then milestone.subtitle .. "\n" .. subtitle else subtitle,
			style = "event",
			event = eventId,
		})
	else
		Workspace:SetAttribute("ActiveEvent", "")
		announce:FireAllClients({
			title = if milestone then milestone.title else ("NIGHT " .. night),
			subtitle = if milestone then milestone.subtitle else "Stay near the fire.",
			style = if milestone then "event" else "night",
		})
	end
end

local function onNightEnded(_night: number)
	if activeHandler then
		local ok, err = pcall(activeHandler.stop)
		if not ok then
			warn("[EventDirector] " .. tostring(activeId) .. " failed to stop: " .. tostring(err))
		end
	end
	activeHandler = nil
	activeId = nil
	Workspace:SetAttribute("ActiveEvent", "")
end

function EventDirector.init(info: MapBuilder.MapInfo)
	mapInfo = info
	announce = Remotes.get("Announce")
	notify = Remotes.get("Notify")

	local seed = math.random(1, 2 ^ 30)
	planner = NightPlanner.new(seed, NightEvents.list :: any, {
		totalNights = Config.Time.TotalNights,
		quietFirstNights = Config.Events.QuietFirstNights,
		baseChance = Config.Events.BaseChance,
		chancePerNight = Config.Events.ChancePerNight,
		maxChance = Config.Events.MaxChance,
		forceAfterQuietNights = Config.Events.ForceAfterQuietNights,
		recentWeatherMemory = Config.Events.RecentWeatherMemory,
		milestones = Config.Milestones :: any,
	})
	print("[EventDirector] Session seed " .. seed)

	Workspace:SetAttribute("ActiveEvent", "")
	Workspace:SetAttribute("MonsterAggression", 1)
	Workspace:SetAttribute("PowerOut", false)
	Workspace:SetAttribute("CluesFound", 0)

	-- Outside the signal event the radio only plays static.
	local radioPrompt = mapInfo.radio:FindFirstChild("Radio") :: ProximityPrompt
	radioPrompt.Triggered:Connect(function(player: Player)
		if activeId ~= "ABANDONED_SIGNAL" then
			notify:FireClient(player, { text = "Only static... and something like breathing underneath it.", kind = "omen" })
		end
	end)

	-- Every available event must have a handler.
	for _, def in NightEvents.list do
		if def.available and not handlers[def.id] then
			warn("[EventDirector] Available event without handler: " .. def.id)
		end
	end
end

function EventDirector.start()
	DayNightService.DayStarted:Connect(onDayStarted)
	DayNightService.NightStarted:Connect(onNightStarted)
	DayNightService.NightEnded:Connect(onNightEnded)
	DayNightService.RunCompleted:Connect(function()
		announce:FireAllClients({
			title = "YOU SURVIVED 99 NIGHTS",
			subtitle = "Dawn of day 100. Somewhere, a radio is crackling.",
			style = "dawn",
		})
	end)
end

return EventDirector
