-- The back row of HubBuilder's plaza, between Snacks (X -64) and Surf Shop (X -32).
-- Their awnings leave X -56.4 .. -39.6 clear. The lab uses X -56.055 .. -39.945.
-- The console faces the walkway at Z 60.15. The closest plot ends at Z 46.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Ocean.Config)
local Art = require(ReplicatedStorage.Tidebound.Shared.Art)
local FusionStation = {}

local function part(parent, name, size, pose, solid)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = pose
	p.Anchored = true
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function dress(lab)
	-- Three simple colliders keep avatars out of the glass while leaving the console
	-- and approach open. Nothing on a moving group participates in physics.
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	local function housing(x, z, h, diameter)
		local shell = part(lab, "Housing", Vector3.new(h, diameter, diameter),
			CFrame.new(x, h / 2, z) * upright, true)
		shell.Shape = Enum.PartType.Cylinder
		shell.Transparency = 1
	end
	housing(0, 0, 9.3, 7.4)
	housing(-6.15, -.35, 5.65, 2.48)
	housing(6.15, -.35, 5.65, 2.48)
	for _, p in ipairs(lab:GetChildren()) do
		if p:IsA("BasePart") and (p.Name == "Step" or p.Name == "Deck tile") then
			p.CanQuery = true
			p.CanCollide = true
		end
	end

	-- A flush brass-and-enamel 3-to-1 badge on the paving. No extra UI over the plots.
	local inlay = Instance.new("Folder")
	inlay.Name = "Inlay"
	inlay.Parent = lab
	local function disc(diameter, y, tint)
		local p = part(inlay, "Ring", Vector3.new(.08, diameter, diameter),
			CFrame.new(0, y, 9.5) * upright, false)
		p.Shape = Enum.PartType.Cylinder
		p.Color = Color3.fromHex(tint)
	end
	disc(5.9, 0, "154568")
	disc(5.6, .012, "FFCB67")
	disc(5.1, .024, "113855")
	local function gem(x, z, width, tint)
		local p = part(inlay, "Shard", Vector3.new(width, .08, width),
			CFrame.new(x, .042, z) * CFrame.Angles(0, math.pi / 4, 0), false)
		p.Color = Color3.fromHex(tint)
	end
	gem(-1.24, 10.18, .82, "64F1EB")
	gem(0, 10.52, .82, "FFABAC")
	gem(1.24, 10.18, .82, "BD9AFF")
	gem(0, 8.55, 1.72, "FFCB67")
end

-- Call once after PierBuilder.build(). A rebuild replaces workspace.Ocean entirely.
-- Repeated calls for the same world reuse the prompt and client animation bindings.
function FusionStation.mount()
	local ocean = workspace:FindFirstChild("Ocean")
	local hub = workspace:FindFirstChild("Hub")
	if not ocean or not hub or not hub:FindFirstChild("Plaza") then
		return nil, nil
	end

	local previous = ocean:FindFirstChild("FusionLab")
	if previous then
		local console = previous:FindFirstChild("Console")
		if console and console:FindFirstChild("TideboundOpen") then
			return previous, console
		end
	end

	local lab = Art.lab()
	dress(lab)
	local ground = Config.layout.deckTopY - .05
	lab:PivotTo(CFrame.new(-48, ground, 64.5) * CFrame.Angles(0, math.pi, 0))
	local console = assert(lab:FindFirstChild("Console"), "Fusion Lab is missing its console")
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TideboundOpen"
	prompt.ObjectText = "Fusion Lab"
	prompt.ActionText = "Fuse fish"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 12
	prompt.HoldDuration = 0
	prompt.Parent = console

	if previous then previous:Destroy() end
	lab.Parent = ocean
	return lab, console
end

return table.freeze(FusionStation)
