--!strict
-- LobbyBoard: a big board by the ranger station listing the ten survivors
-- who got furthest into the 99 nights (Leaderboard). Refreshes every minute.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Leaderboard = require(script.Parent.Leaderboard)

local LobbyBoard = {}

local ROWS = 10
local REFRESH_SECONDS = 60

local names: { [number]: string } = {}

local function nameOf(userId: number): string
	local cached = names[userId]
	if cached then
		return cached
	end
	local p = Players:GetPlayerByUserId(userId)
	if p then
		names[userId] = p.DisplayName
		return p.DisplayName
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local result = if ok and typeof(name) == "string" then name else "Survivor"
	names[userId] = result
	return result
end

local function part(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- The board: posts, a roof, a panel with a title and ten rows. Its front
-- (-Z of `cf`) faces the camp.
local function build(cf: CFrame): ({ TextLabel }, TextLabel)
	local m = Instance.new("Model")
	m.Name = "Leaderboard"
	m.Parent = Workspace:WaitForChild("Lobby")
	local wood = Color3.fromRGB(70, 50, 36)
	for _, x in { -5.4, 5.4 } do
		part(Vector3.new(0.8, 14, 0.8), cf * CFrame.new(x, 7, 0.4), wood, Enum.Material.Wood, m)
	end
	part(Vector3.new(13, 0.5, 2.4), cf * CFrame.new(0, 14.2, 0.2) * CFrame.Angles(math.rad(-12), 0, 0), Color3.fromRGB(46, 50, 44), Enum.Material.Slate, m)
	local panel = part(Vector3.new(10.4, 11, 0.4), cf * CFrame.new(0, 7.8, 0.4), Color3.fromRGB(38, 30, 24), Enum.Material.WoodPlanks, m)
	local lantern = part(Vector3.new(0.8, 1, 0.8), cf * CFrame.new(0, 13.4, -0.8), Color3.fromRGB(255, 196, 130), Enum.Material.Neon, m)
	lantern.CastShadow = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 80
	light.Range = 16
	light.Brightness = 1.6
	light.Color = Color3.fromRGB(255, 200, 140)
	light.Parent = lantern

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.6
	gui.Parent = panel
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromScale(0.05, 0.02)
	title.Size = UDim2.fromScale(0.9, 0.11)
	title.Font = Enum.Font.Merriweather
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(236, 226, 204)
	title.Text = "THE LONGEST NIGHTS"
	title.Parent = gui
	local note = Instance.new("TextLabel")
	note.BackgroundTransparency = 1
	note.Position = UDim2.fromScale(0.05, 0.13)
	note.Size = UDim2.fromScale(0.9, 0.05)
	note.Font = Enum.Font.SpecialElite
	note.TextScaled = true
	note.TextColor3 = Color3.fromRGB(190, 90, 80)
	note.Text = "the furthest anyone has made it"
	note.Parent = gui
	local rows: { TextLabel } = {}
	for i = 1, ROWS do
		local row = Instance.new("TextLabel")
		row.BackgroundTransparency = if i % 2 == 0 then 1 else 0.85
		row.BackgroundColor3 = Color3.fromRGB(255, 240, 220)
		row.BorderSizePixel = 0
		row.Position = UDim2.fromScale(0.06, 0.2 + (i - 1) * 0.078)
		row.Size = UDim2.fromScale(0.88, 0.072)
		row.Font = if i <= 3 then Enum.Font.GothamBold else Enum.Font.GothamMedium
		row.TextScaled = true
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = if i == 1 then Color3.fromRGB(255, 210, 120)
			elseif i <= 3 then Color3.fromRGB(230, 214, 190)
			else Color3.fromRGB(200, 196, 188)
		row.Text = ""
		row.Parent = gui
		table.insert(rows, row)
	end
	return rows, note
end

function LobbyBoard.start()
	-- Beside the ranger station, turned toward the fire.
	local cf = CFrame.lookAt(Vector3.new(-22, 0, -31), Vector3.new(0, 0, -6))
	local rows, note = build(cf)
	task.spawn(function()
		while true do
			local list, ok = Leaderboard.top(ROWS)
			if not ok then
				note.Text = if RunService:IsStudio() then "shows up in the published game" else "the forest is quiet... try again soon"
			else
				note.Text = "the furthest anyone has made it"
			end
			for i, row in rows do
				local e = list[i]
				row.Text = if e then string.format("  %d.  %s  —  night %d", i, nameOf(e.userId), e.night) elseif i == 1 and ok then "  Nobody yet. Be the first." else ""
			end
			task.wait(REFRESH_SECONDS)
		end
	end)
end

return LobbyBoard
