--!strict
-- AnimalController: draws the server's deer and hares (AnimalService).
--
-- Each animal is an invisible root part in Workspace.Animals; here it gets a
-- body built from parts, follows its root smoothly, walks, grazes (head
-- down), bolts, and falls over when killed. GatherController asks targets()
-- for animals in reach, so the same button that chops a tree hunts.

local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local AnimalController = {}

-- Reach for the hint only; the server checks the real distance.
local RADIUS: { [string]: number } = { Deer = 2.2, Hare = 1 }

type Piece = { part: BasePart, base: CFrame, group: string, transparency: number }
type Visual = {
	root: BasePart,
	kind: string,
	model: Model,
	pieces: { Piece },
	cf: CFrame,
	last: Vector3,
	speed: number,
	phase: number,
	graze: number,
	deadAt: number?,
}

local visuals: { [BasePart]: Visual } = {}
local folder: Folder

local BROWN = Color3.fromRGB(128, 92, 58)
local DARK = Color3.fromRGB(60, 44, 32)
local PALE = Color3.fromRGB(222, 210, 190)

local function add(v: Visual, group: string, props: { [string]: any })
	local p = Instance.new("Part")
	p.Shape = props.shape or Enum.PartType.Block
	p.Size = props.size
	p.Color = props.color or BROWN
	p.Material = props.mat or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = v.model
	table.insert(v.pieces, { part = p, base = props.cf, group = group, transparency = 0 })
end

local function buildDeer(v: Visual)
	local alongZ = CFrame.Angles(0, math.rad(90), 0)
	add(v, "body", { shape = Enum.PartType.Cylinder, size = Vector3.new(3.2, 1.7, 1.7), cf = CFrame.new(0, 3.1, 0) * alongZ })
	add(v, "body", { shape = Enum.PartType.Ball, size = Vector3.new(1.9, 1.9, 1.9), cf = CFrame.new(0, 3.15, 1.45) })
	add(v, "body", { shape = Enum.PartType.Ball, size = Vector3.new(1.85, 1.85, 1.85), cf = CFrame.new(0, 3.15, -1.4) })
	add(v, "body", { size = Vector3.new(1.1, 0.3, 2.6), cf = CFrame.new(0, 2.3, 0), color = PALE })
	add(v, "body", { size = Vector3.new(0.35, 0.6, 0.25), cf = CFrame.new(0, 3.6, 2.35) * CFrame.Angles(math.rad(-25), 0, 0), color = PALE })
	-- Neck and head pivot at the shoulders: they drop to graze.
	add(v, "head", { size = Vector3.new(0.65, 1.9, 0.75), cf = CFrame.new(0, 4.15, -1.95) * CFrame.Angles(math.rad(-28), 0, 0) })
	add(v, "head", { size = Vector3.new(0.75, 0.8, 1.35), cf = CFrame.new(0, 4.95, -2.55) * CFrame.Angles(math.rad(12), 0, 0) })
	add(v, "head", { size = Vector3.new(0.5, 0.45, 0.4), cf = CFrame.new(0, 4.8, -3.25), color = DARK })
	for _, x in { -1, 1 } do
		add(v, "head", { size = Vector3.new(0.15, 0.55, 0.32), cf = CFrame.new(x * 0.42, 5.4, -2.25) * CFrame.Angles(0, 0, math.rad(-x * 35)) })
		local eye = { shape = Enum.PartType.Ball, size = Vector3.new(0.16, 0.16, 0.16), cf = CFrame.new(x * 0.38, 5.05, -2.85), color = Color3.fromRGB(10, 10, 10), mat = Enum.Material.Glass }
		add(v, "head", eye)
	end
	if math.random() < 0.5 then
		-- A stag: antlers.
		for _, x in { -1, 1 } do
			local base = CFrame.new(x * 0.25, 5.45, -2.4)
			add(v, "head", { size = Vector3.new(0.12, 1.3, 0.12), cf = base * CFrame.Angles(math.rad(-15), 0, math.rad(-x * 25)) * CFrame.new(0, 0.6, 0), color = PALE })
			add(v, "head", { size = Vector3.new(0.1, 0.7, 0.1), cf = base * CFrame.new(x * 0.4, 0.9, -0.2) * CFrame.Angles(math.rad(-40), 0, math.rad(-x * 10)), color = PALE })
			add(v, "head", { size = Vector3.new(0.1, 0.6, 0.1), cf = base * CFrame.new(x * 0.6, 1.2, 0.2) * CFrame.Angles(math.rad(20), 0, math.rad(-x * 30)), color = PALE })
		end
	end
	-- Legs, each pivoting at its hip: front left, front right, back left, back right.
	local hips = { Vector3.new(-0.5, 2.5, -1.35), Vector3.new(0.5, 2.5, -1.35), Vector3.new(-0.5, 2.5, 1.35), Vector3.new(0.5, 2.5, 1.35) }
	for i, hip in hips do
		add(v, "leg" .. i, { size = Vector3.new(0.38, 1.3, 0.45), cf = CFrame.new(hip + Vector3.new(0, -0.55, 0)) })
		add(v, "leg" .. i, { size = Vector3.new(0.2, 1.35, 0.24), cf = CFrame.new(hip + Vector3.new(0, -1.75, 0.05)) })
		add(v, "leg" .. i, { size = Vector3.new(0.24, 0.18, 0.3), cf = CFrame.new(hip + Vector3.new(0, -2.42, -0.02)), color = DARK })
	end
end

local function buildHare(v: Visual)
	local fur = Color3.fromRGB(150, 128, 100)
	add(v, "body", { shape = Enum.PartType.Ball, size = Vector3.new(1.05, 1.05, 1.05), cf = CFrame.new(0, 0.62, 0.05), color = fur })
	add(v, "body", { shape = Enum.PartType.Ball, size = Vector3.new(1.1, 1.1, 1.1), cf = CFrame.new(0, 0.6, 0.45), color = fur })
	add(v, "body", { shape = Enum.PartType.Ball, size = Vector3.new(0.38, 0.38, 0.38), cf = CFrame.new(0, 0.85, 1.0), color = PALE })
	add(v, "body", { size = Vector3.new(0.6, 0.18, 0.9), cf = CFrame.new(0, 0.1, 0.5), color = fur })
	add(v, "head", { shape = Enum.PartType.Ball, size = Vector3.new(0.68, 0.68, 0.68), cf = CFrame.new(0, 1.05, -0.45), color = fur })
	add(v, "head", { shape = Enum.PartType.Ball, size = Vector3.new(0.12, 0.12, 0.12), cf = CFrame.new(0, 1.0, -0.8), color = Color3.fromRGB(70, 40, 40) })
	for _, x in { -1, 1 } do
		add(v, "head", { size = Vector3.new(0.13, 0.75, 0.26), cf = CFrame.new(x * 0.13, 1.6, -0.3) * CFrame.Angles(math.rad(20), 0, math.rad(-x * 8)), color = fur })
		add(v, "head", { shape = Enum.PartType.Ball, size = Vector3.new(0.1, 0.1, 0.1), cf = CFrame.new(x * 0.24, 1.12, -0.66), color = Color3.fromRGB(10, 10, 10), mat = Enum.Material.Glass })
		add(v, "leg1", { size = Vector3.new(0.14, 0.4, 0.16), cf = CFrame.new(x * 0.2, 0.2, -0.2), color = fur })
	end
end

local function addVisual(root: Instance)
	if not root:IsA("BasePart") or visuals[root] then
		return
	end
	local kind = root:GetAttribute("Kind")
	local model = Instance.new("Model")
	model.Name = (if typeof(kind) == "string" then kind else "Animal") .. "Visual"
	local v: Visual = {
		root = root,
		kind = if typeof(kind) == "string" then kind else "Deer",
		model = model,
		pieces = {},
		cf = root.CFrame,
		last = root.Position,
		speed = 0,
		phase = math.random() * 10,
		graze = 0,
		deadAt = nil,
	}
	if v.kind == "Hare" then
		buildHare(v)
	else
		buildDeer(v)
	end
	model.Parent = folder
	visuals[root] = v
end

local function removeVisual(root: Instance)
	local v = visuals[root :: BasePart]
	if v then
		visuals[root :: BasePart] = nil
		v.model:Destroy()
	end
end

local NECK = { Deer = Vector3.new(0, 3.6, -1.5), Hare = Vector3.new(0, 0.9, -0.2) }
local HIP_Y = { Deer = 2.5, Hare = 0.35 }

local function animate(v: Visual, dt: number, t: number)
	local root = v.root
	local target = root.CFrame
	v.cf = v.cf:Lerp(target, math.min(1, dt * 10))
	local moved = Vector3.new(target.X - v.last.X, 0, target.Z - v.last.Z).Magnitude
	v.last = target.Position
	v.speed += ((moved / math.max(dt, 1e-3)) - v.speed) * math.min(1, dt * 6)

	local state = root:GetAttribute("State")
	if state == "Dead" and not v.deadAt then
		v.deadAt = t
	end
	local grazeTarget = if state == "Graze" then 1 else 0
	v.graze += (grazeTarget - v.graze) * math.min(1, dt * 2.5)
	v.phase += dt * v.speed * (if v.kind == "Hare" then 0.9 else 0.55)

	local base = v.cf
	local fade = 0
	if v.deadAt then
		local e = t - v.deadAt
		local fall = math.clamp(e / 0.5, 0, 1)
		base = base * CFrame.Angles(0, 0, math.rad(88) * fall * fall)
		fade = math.clamp((e - 1.2) / 1, 0, 1)
	end

	local bob = 0
	if v.kind == "Hare" then
		bob = if v.speed > 1 then math.abs(math.sin(v.phase * 2)) * 0.5 else 0
	else
		bob = if v.speed > 1 then math.abs(math.sin(v.phase * 2)) * 0.12 else math.sin(t * 1.3) * 0.02
	end
	local body = base * CFrame.new(0, bob, 0)
	local neck: Vector3 = NECK[v.kind] or NECK.Deer
	local pitch = -1.0 * v.graze + math.sin(t * 0.7) * 0.05
	local yaw = math.sin(t * 0.4) * 0.15 * (1 - v.graze)
	local headTurn = CFrame.new(neck) * CFrame.Angles(pitch, yaw, 0) * CFrame.new(-neck)
	local hipY = HIP_Y[v.kind] or 2.5
	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	for _, pc in v.pieces do
		local rel = pc.base
		if pc.group == "head" then
			rel = headTurn * rel
		elseif string.sub(pc.group, 1, 3) == "leg" and v.kind == "Deer" then
			local i = tonumber(string.sub(pc.group, 4)) or 1
			local offset = if i == 1 or i == 4 then 0 else math.pi
			local swing = math.sin(v.phase * 2 + offset) * math.clamp(v.speed / 8, 0, 1) * 0.7
			local hip = Vector3.new(pc.base.X, hipY, if i <= 2 then -1.35 else 1.35)
			rel = CFrame.new(hip) * CFrame.Angles(swing, 0, 0) * CFrame.new(-hip) * rel
		end
		table.insert(parts, pc.part)
		table.insert(cframes, body * rel)
		if fade > 0 then
			pc.part.Transparency = fade
		end
	end
	Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

-- Live animals (not dead) for GatherController.
function AnimalController.targets(): { BasePart }
	local list = {}
	for root, v in visuals do
		if not v.deadAt and root:GetAttribute("State") ~= "Dead" then
			table.insert(list, root)
		end
	end
	return list
end

function AnimalController.radius(root: BasePart): number
	local kind = root:GetAttribute("Kind")
	return RADIUS[if typeof(kind) == "string" then kind else "Deer"] or 1.5
end

function AnimalController.modelOf(root: BasePart): Model?
	local v = visuals[root]
	return v and v.model
end

function AnimalController.init()
	folder = Instance.new("Folder")
	folder.Name = "AnimalVisuals"
	folder.Parent = Workspace
end

function AnimalController.start()
	task.spawn(function()
		local animals = Workspace:WaitForChild("Animals", 60)
		if not animals then
			return
		end
		animals.ChildAdded:Connect(addVisual)
		animals.ChildRemoved:Connect(removeVisual)
		for _, child in animals:GetChildren() do
			addVisual(child)
		end
	end)
	RunService.RenderStepped:Connect(function(dt)
		local t = os.clock()
		for _, v in visuals do
			animate(v, dt, t)
		end
	end)
end

return AnimalController
