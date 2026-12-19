--!strict
-- PoseController: how survivors look while they work and when they're down.
-- Purely visual, drawn by every client for every survivor from attributes
-- only the server sets:
--   * the tool in hand (character attribute Held): a small model welded to
--     the right hand
--   * swings (character attributes Swing / SwingKind): the right arm chops,
--     mines, stabs, punches or pulls (shapes in Shared/Held)
--   * downed (player attribute Downed): the body lies face down and crawls
--
-- Your own swings start the moment you press, before the server answers;
-- the server's echo of them is then skipped.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Held = require(Shared.Held)

local InventoryClient = require(script.Parent.InventoryClient)

local PoseController = {}

local player = Players.LocalPlayer

type Rig = {
	player: Player,
	character: Model,
	shoulder: Motor6D?,
	shoulderBase: CFrame,
	rootJoint: Motor6D?,
	rootBase: CFrame,
	r6: boolean,
	toolId: string,
	tool: Model?,
	swingKind: string?,
	swingStart: number,
	predictedAt: number,
	predictedHeld: string,
	shoulderPosed: boolean,
	rootPosed: boolean,
	conns: { RBXScriptConnection },
}

local rigs: { [Model]: Rig } = {}

local WOOD = Color3.fromRGB(112, 82, 56)
local STONE = Color3.fromRGB(118, 118, 124)
local CORD = Color3.fromRGB(70, 58, 44)

------------------------------------------------------------------------------
-- Tool models (built locally; welded to the hand)
------------------------------------------------------------------------------

type Piece = { size: Vector3, at: CFrame, color: Color3, material: Enum.Material, wedge: boolean? }

-- In "grip space": the fist is at the origin and the tool points along -Z.
local TOOLS: { [string]: { tilt: number, pieces: { Piece } } } = {
	StoneAxe = {
		tilt = math.rad(-50),
		pieces = {
			{ size = Vector3.new(0.22, 0.22, 2.7), at = CFrame.new(0, 0, -0.9), color = WOOD, material = Enum.Material.Wood },
			{ size = Vector3.new(0.2, 0.95, 0.62), at = CFrame.new(0, -0.32, -2.0), color = STONE, material = Enum.Material.Slate },
			{ size = Vector3.new(0.3, 0.3, 0.34), at = CFrame.new(0, 0, -2.0), color = CORD, material = Enum.Material.Fabric },
		},
	},
	StonePickaxe = {
		tilt = math.rad(-50),
		pieces = {
			{ size = Vector3.new(0.22, 0.22, 2.7), at = CFrame.new(0, 0, -0.9), color = WOOD, material = Enum.Material.Wood },
			{ size = Vector3.new(0.18, 0.95, 0.26), at = CFrame.new(0, -0.45, -2.0) * CFrame.Angles(math.rad(-12), 0, 0), color = STONE, material = Enum.Material.Slate },
			{ size = Vector3.new(0.18, 0.95, 0.26), at = CFrame.new(0, 0.45, -2.0) * CFrame.Angles(math.rad(12), 0, 0), color = STONE, material = Enum.Material.Slate },
			{ size = Vector3.new(0.3, 0.3, 0.34), at = CFrame.new(0, 0, -2.0), color = CORD, material = Enum.Material.Fabric },
		},
	},
	Spear = {
		tilt = math.rad(-60),
		pieces = {
			{ size = Vector3.new(0.18, 0.18, 5.4), at = CFrame.new(0, 0, -1.2), color = WOOD, material = Enum.Material.Wood },
			{ size = Vector3.new(0.1, 0.34, 0.9), at = CFrame.new(0, 0, -4.3), color = STONE, material = Enum.Material.Slate },
			{ size = Vector3.new(0.24, 0.24, 0.3), at = CFrame.new(0, 0, -3.8), color = CORD, material = Enum.Material.Fabric },
		},
	},
}

local function buildTool(id: string, hand: BasePart, r6: boolean): Model?
	local def = TOOLS[id]
	if not def then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "HeldTool"
	-- Where the fist is on the hand part, then the tool's resting tilt.
	local grip = (if r6 then CFrame.new(0, -1.0, 0) else CFrame.new(0, -0.18, 0)) * CFrame.Angles(def.tilt, 0, 0)
	for i, piece in def.pieces do
		local p = Instance.new("Part")
		p.Name = if i == 1 then "Handle" else "Piece"
		p.Size = piece.size
		p.Color = piece.color
		p.Material = piece.material
		p.Anchored = false
		p.Massless = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CFrame = hand.CFrame * grip * piece.at
		local weld = Instance.new("Weld")
		weld.Part0 = hand
		weld.Part1 = p
		weld.C0 = grip * piece.at
		weld.Parent = p
		p.Parent = model
	end
	model.Parent = hand.Parent
	return model
end

------------------------------------------------------------------------------
-- Rigs
------------------------------------------------------------------------------

local function findJoints(rig: Rig)
	local c = rig.character
	if not rig.shoulder then
		local upper = c:FindFirstChild("RightUpperArm")
		local torso = c:FindFirstChild("Torso")
		local m = if upper then upper:FindFirstChild("RightShoulder") elseif torso then torso:FindFirstChild("Right Shoulder") else nil
		if m and m:IsA("Motor6D") then
			rig.shoulder = m
			rig.shoulderBase = m.C0
			rig.r6 = torso ~= nil
		end
	end
	if not rig.rootJoint then
		local lower = c:FindFirstChild("LowerTorso")
		local hrp = c:FindFirstChild("HumanoidRootPart")
		local m = if lower then lower:FindFirstChild("Root") elseif hrp then hrp:FindFirstChild("RootJoint") else nil
		if m and m:IsA("Motor6D") then
			rig.rootJoint = m
			rig.rootBase = m.C0
		end
	end
end

local function handOf(rig: Rig): BasePart?
	local h = rig.character:FindFirstChild(if rig.r6 then "Right Arm" else "RightHand")
	return if h and h:IsA("BasePart") then h else nil
end

local function startSwing(rig: Rig, kind: string)
	rig.swingKind = kind
	rig.swingStart = os.clock()
end

local function attrString(inst: Instance, name: string): string
	local v = inst:GetAttribute(name)
	return if typeof(v) == "string" then v else ""
end

local function removeRig(character: Model)
	local rig = rigs[character]
	if not rig then
		return
	end
	rigs[character] = nil
	for _, c in rig.conns do
		c:Disconnect()
	end
	if rig.tool then
		rig.tool:Destroy()
	end
end

local function addRig(p: Player, character: Model)
	removeRig(character)
	local rig: Rig = {
		player = p,
		character = character,
		shoulder = nil,
		shoulderBase = CFrame.identity,
		rootJoint = nil,
		rootBase = CFrame.identity,
		r6 = false,
		toolId = "",
		tool = nil,
		swingKind = nil,
		swingStart = 0,
		predictedAt = -math.huge,
		predictedHeld = "",
		shoulderPosed = false,
		rootPosed = false,
		conns = {},
	}
	rigs[character] = rig
	table.insert(rig.conns, character:GetAttributeChangedSignal("Swing"):Connect(function()
		-- Our own swing already started when we pressed.
		if p == player and os.clock() - rig.predictedAt < 0.6 then
			return
		end
		local kind = attrString(character, "SwingKind")
		if Held.Duration[kind] then
			startSwing(rig, kind)
		end
	end))
	table.insert(rig.conns, character.AncestryChanged:Connect(function()
		if not character.Parent then
			removeRig(character)
		end
	end))
end

local function watchPlayer(p: Player)
	p.CharacterAdded:Connect(function(character)
		addRig(p, character)
	end)
	if p.Character then
		addRig(p, p.Character)
	end
end

-- Called by GatherController the moment you swing at something.
-- `targetKind` is "Tree", "Rock", "FiberBush" or "Monster".
function PoseController.predictSwing(targetKind: string)
	local character = player.Character
	local rig = if character then rigs[character] else nil
	if not rig then
		return
	end
	local item, kind = Held.forAction(targetKind, function(id: string): boolean
		return InventoryClient.count(id) > 0
	end)
	rig.predictedAt = os.clock()
	rig.predictedHeld = item or ""
	startSwing(rig, kind)
end

------------------------------------------------------------------------------
-- Every frame
------------------------------------------------------------------------------

local function update(rig: Rig, now: number)
	findJoints(rig)
	local downed = rig.player:GetAttribute("Downed") == true

	-- Tool in hand (put away while down)
	local wanted = if downed then ""
		elseif rig.player == player and now - rig.predictedAt < 1 then rig.predictedHeld
		else attrString(rig.character, "Held")
	if wanted ~= rig.toolId then
		if rig.tool then
			rig.tool:Destroy()
			rig.tool = nil
		end
		rig.toolId = wanted
		local hand = handOf(rig)
		if wanted ~= "" and hand then
			rig.tool = buildTool(wanted, hand, rig.r6)
		elseif wanted ~= "" then
			rig.toolId = "" -- hand not loaded yet; try again next frame
		end
	end

	-- Right arm: resting angle with a tool, plus the swing
	local shoulder = rig.shoulder
	if shoulder then
		local pitch, reach = 0, 0
		if rig.swingKind then
			pitch, reach = Held.pose(rig.swingKind, now - rig.swingStart)
			if now - rig.swingStart >= (Held.Duration[rig.swingKind] or 0) then
				rig.swingKind = nil
			end
		end
		if rig.toolId ~= "" and not downed then
			pitch += 0.22
		end
		if pitch ~= 0 or reach ~= 0 then
			local base = rig.shoulderBase
			shoulder.C0 = CFrame.new(base.Position + Vector3.new(0, 0, -reach)) * CFrame.Angles(pitch, 0, 0) * base.Rotation
			rig.shoulderPosed = true
		elseif rig.shoulderPosed then
			shoulder.C0 = rig.shoulderBase
			rig.shoulderPosed = false
		end
	end

	-- Downed: lie face down, low to the ground. The server moves the body's
	-- limbs into a no-collision group, so lowering them can't lift anyone.
	local rootJoint = rig.rootJoint
	if rootJoint then
		if downed then
			local humanoid = rig.character:FindFirstChildOfClass("Humanoid")
			local hrp = rig.character:FindFirstChild("HumanoidRootPart")
			local height = if rig.r6 or not humanoid then 3 else humanoid.HipHeight + (if hrp and hrp:IsA("BasePart") then hrp.Size.Y / 2 else 1)
			local base = rig.rootBase
			local breathe = math.sin(now * 2.2) * 0.04
			rootJoint.C0 = CFrame.new(base.Position + Vector3.new(0, -(height - 0.75) + breathe, 0)) * CFrame.Angles(math.rad(-88), 0, 0) * base.Rotation
			rig.rootPosed = true
			if rig.player == player and humanoid then
				humanoid.CameraOffset = Vector3.new(0, -1.8, 0)
			end
		elseif rig.rootPosed then
			rootJoint.C0 = rig.rootBase
			rig.rootPosed = false
			local humanoid = rig.character:FindFirstChildOfClass("Humanoid")
			if rig.player == player and humanoid then
				humanoid.CameraOffset = Vector3.zero
			end
		end
	end
end

function PoseController.init() end

function PoseController.start()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local camera = Workspace.CurrentCamera
		local camPos = if camera then camera.CFrame.Position else Vector3.zero
		-- With streaming, a far survivor's body leaves this client and comes
		-- back later without a new CharacterAdded: pick it up again here.
		for _, p in Players:GetPlayers() do
			local character = p.Character
			if character and not rigs[character] and character:IsDescendantOf(Workspace) then
				addRig(p, character)
			end
		end
		for _, rig in rigs do
			-- Far-away survivors aren't worth posing every frame.
			local hrp = rig.character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") and (hrp.Position - camPos).Magnitude > 220 then
				continue
			end
			update(rig, now)
		end
	end)
end

return PoseController
