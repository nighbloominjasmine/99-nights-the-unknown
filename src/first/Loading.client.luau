--!strict
-- Loading screen (ReplicatedFirst, so it shows before anything else).
-- Covers the screen until the game has loaded, your save has loaded and your
-- character exists, so you never see the world pop in or the HUD without
-- data. Gives up waiting after 30 s rather than trapping anyone.
-- When it finishes it sets the local attribute IntroReady (client-only), which
-- the HUD waits for before showing the opening banner.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
ReplicatedFirst:RemoveDefaultLoadingScreen()

local gui = Instance.new("ScreenGui")
gui.Name = "Loading"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
local cover = Instance.new("Frame")
cover.Size = UDim2.fromScale(1, 1)
cover.BackgroundColor3 = Color3.fromRGB(5, 6, 8)
cover.BorderSizePixel = 0
cover.Parent = gui

local function label(text: string, y: number, size: number, font: Enum.Font, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.new(0.5, 0, 0.5, y)
	l.Size = UDim2.new(0.9, 0, 0, size + 10)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.Font = font
	l.TextColor3 = color
	l.TextWrapped = true
	l.Parent = cover
	return l
end
local title = label("99 NIGHTS: THE UNKNOWN", -40, 34, Enum.Font.Merriweather, Color3.fromRGB(232, 228, 218))
local quote = label("\"Whatever you do, never follow the voices.\"", 6, 16, Enum.Font.Merriweather, Color3.fromRGB(170, 150, 140))
local status = label("Finding the forest...", 60, 13, Enum.Font.GothamMedium, Color3.fromRGB(120, 120, 120))
gui.Parent = player:WaitForChild("PlayerGui")

local deadline = os.clock() + 30
local function waitUntil(done: () -> boolean, text: string)
	status.Text = text
	while not done() and os.clock() < deadline do
		task.wait(0.1)
	end
end

waitUntil(function()
	return game:IsLoaded()
end, "Finding the forest...")
waitUntil(function()
	return player:GetAttribute("DataLoaded") == true
end, "Opening your journal...")
waitUntil(function()
	local character = player.Character
	return character ~= nil and character:FindFirstChild("HumanoidRootPart") ~= nil
end, "Waking up by the fire...")
task.wait(0.4)

local fade = TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
TweenService:Create(cover, fade, { BackgroundTransparency = 1 }):Play()
for _, l in { title, quote, status } do
	TweenService:Create(l, fade, { TextTransparency = 1 }):Play()
end
player:SetAttribute("IntroReady", true)
task.wait(1.3)
gui:Destroy()
