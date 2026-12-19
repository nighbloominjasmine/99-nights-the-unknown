--!strict
-- Client bootstrap: audio first (everything else plays through it), then
-- init every controller, then start them.

local Audio = require(script.Parent.Audio)
local UI = require(script.Parent.UI)

Audio.init()
UI.clickHook = function()
	Audio.play("UIClick")
end
UI.openHook = function()
	Audio.play("UIOpen")
end

local Controllers = script.Parent.Controllers
local AtmosphereController = require(Controllers.AtmosphereController)
local HUDController = require(Controllers.HUDController)
local InputController = require(Controllers.InputController)
local InventoryClient = require(Controllers.InventoryClient)
local MonsterController = require(Controllers.MonsterController)
local GatherController = require(Controllers.GatherController)
local BuildController = require(Controllers.BuildController)
local BackpackController = require(Controllers.BackpackController)
local TeammateController = require(Controllers.TeammateController)
local SocialController = require(Controllers.SocialController)
local ProgressionController = require(Controllers.ProgressionController)
local FxController = require(Controllers.FxController)
local SoundscapeController = require(Controllers.SoundscapeController)
local FeedbackController = require(Controllers.FeedbackController)
local SettingsController = require(Controllers.SettingsController)
local ShopController = require(Controllers.ShopController)
local PoseController = require(Controllers.PoseController)
local ScareController = require(Controllers.ScareController)
local LoreController = require(Controllers.LoreController)
local EndingController = require(Controllers.EndingController)
local GuideController = require(Controllers.GuideController)
local AnimalController = require(Controllers.AnimalController)

local all: { any } = {
	AtmosphereController,
	HUDController,
	InputController,
	InventoryClient,
	MonsterController,
	GatherController,
	BuildController,
	BackpackController,
	TeammateController,
	SocialController,
	ProgressionController,
	FxController,
	SoundscapeController,
	FeedbackController,
	SettingsController,
	ShopController,
	PoseController,
	ScareController,
	LoreController,
	EndingController,
	GuideController,
	AnimalController,
}

local names: { [any]: string } = {}
for i, name in {
	"AtmosphereController",
	"HUDController",
	"InputController",
	"InventoryClient",
	"MonsterController",
	"GatherController",
	"BuildController",
	"BackpackController",
	"TeammateController",
	"SocialController",
	"ProgressionController",
	"FxController",
	"SoundscapeController",
	"FeedbackController",
	"SettingsController",
	"ShopController",
	"PoseController",
	"ScareController",
	"LoreController",
	"EndingController",
	"GuideController",
	"AnimalController",
} do
	names[all[i]] = name
end

-- Each controller on its own: if one throws, it is reported in Output and the
-- others (the HUD, the camera, the controls) still work.
local ready: { any } = {}
for _, controller in all do
	local ok, err = pcall(controller.init)
	if ok then
		table.insert(ready, controller)
	else
		warn(string.format("[99 Nights] %s.init failed: %s", names[controller], tostring(err)))
	end
end
for _, controller in ready do
	-- Started in its own thread, so one that waits can't hold up the rest.
	task.spawn(function()
		local ok, err = pcall(controller.start)
		if not ok then
			warn(string.format("[99 Nights] %s.start failed: %s", names[controller], tostring(err)))
		end
	end)
end
