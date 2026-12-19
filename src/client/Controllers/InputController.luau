--!strict
-- InputController: sprint and flashlight on keyboard, gamepad and touch.
-- ContextActionService creates the on-screen touch buttons automatically on
-- mobile and tablets. The server decides whether a request is honoured.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local InputController = {}

local setSprint: RemoteEvent
local toggleFlashlight: RemoteEvent
local sprinting = false
local touchSprintToggled = false

local function sendSprint(on: boolean)
	if on ~= sprinting then
		sprinting = on
		setSprint:FireServer(on)
	end
end

function InputController.init()
	setSprint = Remotes.get("SetSprint")
	toggleFlashlight = Remotes.get("ToggleFlashlight")
end

function InputController.start()
	ContextActionService:BindAction("Sprint", function(_, state: Enum.UserInputState, input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			-- On touch, tap to toggle: holding a button while steering is awkward.
			if state == Enum.UserInputState.Begin then
				touchSprintToggled = not touchSprintToggled
				sendSprint(touchSprintToggled)
			end
		elseif state == Enum.UserInputState.Begin then
			sendSprint(true)
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			sendSprint(false)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
	ContextActionService:SetTitle("Sprint", "RUN")
	ContextActionService:SetPosition("Sprint", UDim2.new(1, -170, 1, -150))

	ContextActionService:BindAction("Flashlight", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			toggleFlashlight:FireServer()
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.F, Enum.KeyCode.ButtonY)
	ContextActionService:SetTitle("Flashlight", "LIGHT")
	ContextActionService:SetPosition("Flashlight", UDim2.new(1, -95, 1, -210))

	-- A new life starts walking (the server resets sprint on respawn too), so
	-- the first tap on RUN after respawning runs instead of doing nothing.
	Players.LocalPlayer.CharacterAdded:Connect(function()
		sprinting = false
		touchSprintToggled = false
	end)

	-- Releasing focus (alt-tab, menus) must not leave the player sprinting.
	UserInputService.WindowFocusReleased:Connect(function()
		if not touchSprintToggled then
			sendSprint(false)
		end
	end)
end

function InputController.isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

return InputController
