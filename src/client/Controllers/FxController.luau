--!strict
-- FxController: plays the sound and particles for "something happened here"
-- events the server sends through the Fx remote (server/Fx.luau). Cosmetic
-- only: a dropped or forged event changes nothing but what you see and hear.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local Audio = require(script.Parent.Parent.Audio)
local Effects = require(script.Parent.Parent.Effects)

local FxController = {}

local player = Players.LocalPlayer

type Handler = (position: Vector3?, data: { [string]: any }) -> ()

local function myDistance(position: Vector3): number
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if root then (root.Position - position).Magnitude else math.huge
end

-- Shake that fades out with distance from the player.
local function nearbyShake(position: Vector3, amount: number, range: number, duration: number)
	local d = myDistance(position)
	if d < range then
		Effects.shake(amount * (1 - d / range), duration)
	end
end

-- Plays the cue at the spot (or 2D when there is no spot) and runs `visual`.
local function at(cue: string, visual: ((position: Vector3, data: { [string]: any }) -> ())?): Handler
	return function(position: Vector3?, data: { [string]: any })
		Audio.play(cue, position)
		if position and visual then
			visual(position, data)
		end
	end
end

local HANDLERS: { [string]: Handler } = {
	Chop = at("Chop", function(p)
		Effects.burst("chips", p)
		Effects.burst("leaves", p + Vector3.new(0, 6, 0), nil, 0.6)
	end),
	Mine = at("Mine", function(p)
		Effects.burst("stone", p)
		Effects.burst("sparks", p, nil, 0.5)
	end),
	Fibre = at("Fibre", function(p)
		Effects.burst("leaves", p, nil, 0.7)
	end),
	Berries = at("Berries", function(p)
		Effects.burst("leaves", p, nil, 0.5)
	end),
	Crate = at("Crate", function(p)
		Effects.burst("dust", p, nil, 0.7)
	end),
	Build = at("Build", function(p)
		Effects.burst("dust", p)
	end),
	Dismantle = at("Dismantle", function(p)
		Effects.burst("dust", p)
		Effects.burst("chips", p, nil, 0.7)
	end),
	StructureHit = at("StructureHit", function(p)
		Effects.burst("chips", p, nil, 0.8)
	end),
	StructureBreak = at("StructureBreak", function(p)
		Effects.burst("debris", p)
		Effects.shockwave(p, 6, Color3.fromRGB(170, 140, 110))
		nearbyShake(p, 0.35, 60, 0.35)
	end),
	TrapSnap = at("TrapSnap", function(p)
		Effects.burst("sparks", p, nil, 0.7)
	end),
	FireUpgrade = at("FireUpgrade", function(p)
		Effects.burst("embers", p, nil, 1.4)
		Effects.glow(p + Vector3.new(0, 2, 0), Color3.fromRGB(255, 150, 70))
	end),
	MonsterHit = at("MonsterHit", function(p)
		Effects.burst("ichor", p)
	end),
	Stagger = at("Windup", function(p)
		Effects.burst("sparks", p, nil, 1.5)
	end),
	Slam = at("KingSlam", function(p, data)
		local r = if typeof(data.r) == "number" then math.clamp(data.r, 2, 60) else 16
		Effects.shockwave(p, r, Color3.fromRGB(255, 150, 100))
		Effects.burst("debris", p, nil, 1.3)
		nearbyShake(p, 0.9, r * 4, 0.7)
	end),
	Downed = at("Downed", function(p)
		Effects.burst("dust", p, nil, 0.6)
	end),
	Revive = at("Revive", function(p)
		Effects.glow(p, Color3.fromRGB(120, 255, 160))
	end),
	Rescue = at("Rescue", function(p)
		Effects.burst("sparkle", p + Vector3.new(0, 3, 0), nil, 1.2)
	end),
	-- Only ever sent to the player who did it: just a sound.
	Craft = at("Craft"),
	Eat = at("Eat"),
	Bandage = at("Bandage"),
	Cook = at("Sizzle"),
	AnimalHit = at("MonsterHit", function(p)
		Effects.burst("ichor", p, nil, 0.6)
	end),
	-- THE VOICES: the light you followed was a trap.
	LureSprung = at("Whispers", function(p)
		Effects.burst("dust", p, nil, 0.8)
		nearbyShake(p, 0.6, 40, 0.6)
	end),
}

function FxController.init() end

function FxController.start()
	Remotes.get("Fx").OnClientEvent:Connect(function(kind: any, position: any, data: any)
		if typeof(kind) ~= "string" then
			return
		end
		local handler = HANDLERS[kind]
		if not handler then
			return
		end
		local pos: Vector3? = if typeof(position) == "Vector3" then position else nil
		local extra: { [string]: any } = if typeof(data) == "table" then data else {}
		handler(pos, extra)
	end)
end

return FxController
