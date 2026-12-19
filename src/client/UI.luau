--!strict
-- Small helpers shared by the client's interface code.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local UI = {}

-- Set by the client bootstrap: plays the click / open sounds.
UI.clickHook = nil :: (() -> ())?
UI.openHook = nil :: (() -> ())?

UI.Colors = {
	panel = Color3.fromRGB(12, 14, 18),
	panelLight = Color3.fromRGB(28, 30, 36),
	text = Color3.fromRGB(232, 228, 218),
	dim = Color3.fromRGB(150, 150, 150),
	accent = Color3.fromRGB(226, 170, 90),
	good = Color3.fromRGB(130, 210, 120),
	bad = Color3.fromRGB(230, 100, 90),
}

UI.Fonts = {
	title = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold),
	body = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium),
	bold = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold),
}

function UI.make(className: string, props: { [string]: any }, children: { Instance }?): any
	local inst = Instance.new(className :: any)
	for k, v in props do
		if k ~= "Parent" then
			(inst :: any)[k] = v
		end
	end
	for _, child in children or {} do
		child.Parent = inst
	end
	if props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

function UI.corner(r: number): UICorner
	return UI.make("UICorner", { CornerRadius = UDim.new(0, r) })
end

function UI.padding(px: number): UIPadding
	return UI.make("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

function UI.label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = UI.Colors.text,
		FontFace = UI.Fonts.body,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in props do
		defaults[k] = v
	end
	return UI.make("TextLabel", defaults)
end

function UI.button(props: { [string]: any }): TextButton
	local defaults: { [string]: any } = {
		BackgroundColor3 = UI.Colors.panelLight,
		TextColor3 = UI.Colors.text,
		FontFace = UI.Fonts.bold,
		TextSize = 14,
		AutoButtonColor = true,
	}
	for k, v in props do
		defaults[k] = v
	end
	local button = UI.make("TextButton", defaults, { UI.corner(6) })
	button.Activated:Connect(function()
		local hook = UI.clickHook
		if hook and button.AutoButtonColor then
			hook()
		end
	end)
	return button
end

-- Scales a ScreenGui (or one window inside it) to the viewport (phones get
-- a smaller, still-legible UI), times the player's own UI scale setting.
-- Put it on the window, not the ScreenGui, when the ScreenGui also has a
-- full-screen backdrop that must keep covering the screen.
local userScale = 1
local scaled: { UIScale } = {}

local function rescale(scale: UIScale)
	local camera = Workspace.CurrentCamera
	if camera then
		local v = camera.ViewportSize
		scale.Scale = math.clamp(math.min(v.X / 1280, v.Y / 720), 0.62, 1.3) * userScale
	end
end

function UI.autoScale(gui: Instance)
	local scale = UI.make("UIScale", { Parent = gui }) :: UIScale
	table.insert(scaled, scale)
	rescale(scale)
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			rescale(scale)
		end)
	end
end

function UI.setUserScale(v: number)
	userScale = v
	for _, s in scaled do
		rescale(s)
	end
end

-- Shows or hides a window with a short pop and the open sound.
function UI.setOpen(window: GuiObject, open: boolean)
	if window.Visible == open then
		return
	end
	window.Visible = open
	if not open then
		return
	end
	local hook = UI.openHook
	if hook then
		hook()
	end
	local pop = window:FindFirstChild("OpenPop") :: UIScale?
	if not pop then
		local created = Instance.new("UIScale")
		created.Name = "OpenPop"
		created.Parent = window
		pop = created
	end
	local p = pop :: UIScale
	p.Scale = 0.94
	TweenService:Create(p, TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

function UI.clear(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

return UI
