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

local all = {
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

for _, controller in all do
	controller.init()
end
for _, controller in all do
	controller.start()
end
