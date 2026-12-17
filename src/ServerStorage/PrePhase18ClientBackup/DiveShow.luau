--!nonstrict
-- LIFT THE OCEAN! / DiveShow (client). Everything UNDER the water:
-- cross -> descend -> (hold for the result) -> approach -> form. Returns the living cube.
--
-- API (contract)
--   DiveShow.run(params) -> cube | nil     YIELDS. nil when cancelled / timed out / failed.
--                                           Phase 7: params.size ("Standard" | "Large" | "Giant" |
--                                           "Colossal") and params.mutation ("Natural" | "Gilded" |
--                                           "Prismatic" | "Celestial"), both optional; when absent the
--                                           result's own `size` / `mutation` fields are used. The cube
--                                           and its creature are built at that size, wearing that
--                                           mutation (hidden while it is a silhouette).
--                                           Phase 9 (Bait Shop): params.bait = { id, name, color (hex),
--                                           x, y, imageId | nil, atlasId | nil } | nil, the confirmed
--                                           food of this lift (ReplicatedStorage.BaitCage.row(id)).
--                                           It rides down in the kit's cage between the weights and
--                                           is gone when the creature arrives; nil (auto lift, 100x
--                                           slam, bare chain) = no food cage. See "THE FOOD ON THE CHAIN".
--                                           Phase 16 (no cage): what hangs there is the bait itself,
--                                           the 3D model of the catch animation
--                                           (ReplicatedStorage.Ocean.BaitModel); params.bait = nil
--                                           carries the kit's plain pearl lure.
--                                           Phase 10 (the bite): this stage is only seen when the
--                                           depth view (ReplicatedStorage.OceanDive) is not used;
--                                           its catch beat follows the same choreography as far as
--                                           it can: the swim-in ends in front of the food, the
--                                           creature creeps up and noses the basket, backs off with
--                                           its nose up, strikes through the bait (the food is
--                                           eaten, the empty basket is whipped up with the chain,
--                                           the weights recoil, bubbles) and glides on into the cube.
--                                           The food cage itself is alive on the way down
--                                           (BaitCage, LIVING MOTION). Optional hooks.onBite().
--   DiveShow.exit()                         tear down the stage + restore Lighting. Idempotent.
--   DiveShow.cancel()                       exit + abort a running run() (destroys the in-progress cube).
--   DiveShow.prepare(depth)                 optional, non-yielding: clone the hero stages a dive to `depth`
--                                           will show, one per frame, ahead of time (e.g. while charging).
--   DiveShow.musicVolume / .gateVolume      zone loop / bubble gate volume (0.3 / 0.25; 0 = silent).
--                                           Sfx.enabled == false silences both.
--
-- Phase 4 (the twelve depths) adds, all optional:
--   params.firstVisit : boolean?            first time in the destination zone: bright bubble gate + cue
--   hooks.onZone(index, name, isDestination)  a hero stage (kit zone 1..12) comes into view
--   hooks.onDepth(depth, luck, zoneName)    with the kit, `depth` follows the landmarks on screen (0 ->
--                                           middle landmark's zone -> destination zone -> the real depth,
--                                           never jumping, ending exactly on the real depth) and
--                                           `zoneName` is the kit zone of that depth
--   DiveShow.zoneLabels (true)              the gate band shows the zone's name in the world; set false
--                                           when the HUD shows it from onZone instead
--
-- Studio-only inspection hook: ReplicatedStorage.Ocean attribute "DiveFreeze" = f. The dive holds
-- for 7 s when the descent reaches fraction f (0 <= f < 1), right after the stop (f = 1) or in the
-- middle of the approach (f = 2), then carries on. Ignored outside Studio and when absent.
--
-- The stage is a compact client-only set at Config.layout.stageOrigin under Workspace.OceanLocal.
-- It is built once, then hidden (unparented) and re-shown. The weights never really travel:
-- scenery scrolls UP past them. Stage-relative axes match the pier: camera sits on +Z looking
-- toward -Z, the left weight is at X = -5, the right weight at X = +5.
--
-- The cube that run() returns lives directly under OceanLocal (see CubeView) and is owned by
-- the caller: exit() never destroys it. Its fish rests with its nose toward the cube's +X.

local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))
local CameraRig = require(script.Parent:WaitForChild("CameraRig"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))
local CubeView = require(script.Parent:WaitForChild("CubeView"))

local DiveShow = {}

----------------------------------------------------------------------------------------
-- constants
----------------------------------------------------------------------------------------
local T = Config.tuning
local TIMING = T.timing
local LAYOUT = Config.layout
local S = LAYOUT.stageOrigin -- stage centre = where the weights hang

local WEIGHT_X = LAYOUT.barHalfSleeve or 5
local WSIZE = LAYOUT.weightSize or Vector3.new(1.6, 2.0, 1.6)
local WEIGHT_FOOT = WSIZE.Y / 2 + 0.22 -- weight centre -> underside of its foot
local CHAIN_TOP = WSIZE.Y / 2 + 0.45

local CONV = Vector3.new(0, 34, -44) -- where the chains converge: the surface light
local CAM_CHASE_POS = Vector3.new(0, 9, 19)
local CAM_CHASE_LOOK = Vector3.new(0, 3, 0)
local CAM_CLOSE_POS = Vector3.new(0, 7.6, 15.5)
local CAM_CLOSE_LOOK = Vector3.new(0, 1.6, 0)

local X_AXIS = Vector3.new(1, 0, 0)
local ZERO = Vector3.new(0, 0, 0)

local WATER_TOP = Color3.fromRGB(22, 118, 172)
local WATER_DEEP = Color3.fromRGB(5, 30, 66)
local BLACK = Color3.new(0, 0, 0)
local INK_ROCK = Color3.fromRGB(5, 14, 30)
local INK_KELP = Color3.fromRGB(6, 30, 30)
local INK_CORAL = Color3.fromRGB(38, 12, 40)
local MARK = Color3.fromRGB(190, 250, 255)
local BUBBLE = Color3.fromRGB(215, 245, 255)

local NEAR_LO, NEAR_HI = -28, 30 -- vertical wrap window of the near scenery layer
local FAR_LO, FAR_HI = -52, 42
local NEAR_COUNT, FAR_COUNT = 8, 10
local BUBBLE_COUNT = 14
local STREAK_COUNT = 12
local MOTE_COUNT = 6
local TRAIL_COUNT = 6

local RIBBON_Y = -12.8 -- current ribbon, relative to the stop point
local RIBBON_HALF = 22.5
local CHEV_L = CFrame.Angles(0, 0, math.rad(40))
local CHEV_R = CFrame.Angles(0, 0, math.rad(-40))

-- depth ease: constant speed, then a visible slow-down over the LAST 15% of the descent
local SLOW = 0.15
local VMAX = 1 / (1 - SLOW / 2)

-- cage corners: 1-4 front square (camera side, +Z), 5-8 back square
local CORNERS = {
	{ -1, 1, 1 },
	{ 1, 1, 1 },
	{ 1, -1, 1 },
	{ -1, -1, 1 },
	{ -1, 1, -1 },
	{ 1, 1, -1 },
	{ 1, -1, -1 },
	{ -1, -1, -1 },
}
-- joined in this order: front square, back square, connectors
local EDGES = {
	{ 1, 2 },
	{ 2, 3 },
	{ 3, 4 },
	{ 4, 1 },
	{ 5, 6 },
	{ 6, 7 },
	{ 7, 8 },
	{ 8, 5 },
	{ 1, 5 },
	{ 2, 6 },
	{ 3, 7 },
	{ 4, 8 },
}

local APPROACH_SPLIT = 0.62 -- swim-in takes this share of the approach, the tight circle the rest

----------------------------------------------------------------------------------------
-- module state
----------------------------------------------------------------------------------------
local generation = 0 -- run token: bumped by run() and cancel()
local running = false
local stage = nil -- built lazily, reused
local savedLighting = nil
local activeCube = nil -- cube being built by the current run (destroyed on cancel)
local followOn = false -- our camera follow function is installed
local watchConn = nil -- post-run safety net (see startWatch)

local camPos = S + CAM_CHASE_POS
local camLook = S + CAM_CHASE_LOOK
local camFov = 70

----------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------
local function localFolder()
	local f = Workspace:FindFirstChild("OceanLocal")
	if not f then
		f = Instance.new("Folder")
		f.Name = "OceanLocal"
		f.Parent = Workspace
	end
	return f
end

local function mkPart(parent, name, size, color, material, transparency, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = material or Enum.Material.SmoothPlastic
	p.Color = color
	p.Transparency = transparency or 0
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.Parent = parent
	return p
end

local function clamp01(x)
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

local function smooth(x)
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

local function lerp(a, b, t)
	return a + (b - a) * t
end

local function outBack(x, c1)
	x = clamp01(x)
	c1 = c1 or 1.70158
	local y = x - 1
	return 1 + (c1 + 1) * y * y * y + c1 * y * y
end

local function inBack(x, c1)
	x = clamp01(x)
	c1 = c1 or 1.70158
	return (c1 + 1) * x * x * x - c1 * x * x
end

local function depthEase(p)
	if p <= 1 - SLOW then
		return VMAX * p
	end
	local r = 1 - p
	return 1 - VMAX * r * r / (2 * SLOW)
end

local function depthRate(p)
	if p <= 1 - SLOW then
		return VMAX
	end
	return VMAX * (1 - p) / SLOW
end

-- studs of scenery that scroll past during the descent. A short dive must still feel like a
-- drop, so it starts at 160 studs and reaches 250 at the first gate (50 m; it was 70 + 3.6 per
-- metre). Deeper dives grow with the logarithm of the depth (500 m = 340, 5 km = 430, 500 km =
-- 610, 3,200 km = 682 studs): a linear 500 km plunge would scroll 1.8 million studs in 1.75 s,
-- which only reads as noise.
local function scrollFor(depth)
	if depth <= 50 then
		return 160 + depth * 1.8
	end
	return 250 + 90 * math.log10(depth / 50)
end

-- stretch a thin part from a to b (its Z axis runs along the segment)
local function placeBar(part, a, b, thick)
	local d = b - a
	local len = d.Magnitude
	if len < 0.02 then
		part.Size = Vector3.new(thick, thick, 0.05)
		part.CFrame = CFrame.new(a)
		return
	end
	local up = Vector3.new(0, 1, 0)
	if math.abs(d.Y) > len * 0.99 then
		up = X_AXIS
	end
	part.Size = Vector3.new(thick, thick, len)
	part.CFrame = CFrame.lookAt(a + d * 0.5, b, up)
end

local function fire(hooks, name, ...)
	local fn = hooks[name]
	if type(fn) == "function" then
		local ok, err = pcall(fn, ...)
		if not ok then
			warn("[DiveShow] hook " .. name .. " failed: " .. tostring(err))
		end
	end
end

local function swayVec(t, calm)
	if calm then
		return ZERO
	end
	return Vector3.new(math.sin(t * 1.3) * 0.3, math.sin(t * 1.9 + 1) * 0.18, 0)
end

local function catmull(p0, p1, p2, p3, t)
	local t2 = t * t
	local t3 = t2 * t
	return (p1 * 2 + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 + (p1 * 3 - p0 - p2 * 3 + p3) * t3) * 0.5
end

----------------------------------------------------------------------------------------
-- Lighting (client-local; every touched property is saved and put back)
----------------------------------------------------------------------------------------
local function saveLighting()
	if savedLighting then
		return
	end
	local s = {
		FogColor = Lighting.FogColor,
		FogStart = Lighting.FogStart,
		FogEnd = Lighting.FogEnd,
		Ambient = Lighting.Ambient,
		OutdoorAmbient = Lighting.OutdoorAmbient,
	}
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if atm then
		s.atm = atm
		s.atmDensity = atm.Density
		s.atmOffset = atm.Offset
		s.atmColor = atm.Color
		s.atmDecay = atm.Decay
		s.atmGlare = atm.Glare
		s.atmHaze = atm.Haze
	end
	local cc = Lighting:FindFirstChild("OceanGrade")
	if cc and cc:IsA("ColorCorrectionEffect") then
		s.cc = cc
		s.ccTint = cc.TintColor
		s.ccBrightness = cc.Brightness
		s.ccContrast = cc.Contrast
	end
	local bloom = Lighting:FindFirstChild("OceanBloom")
	if bloom and bloom:IsA("BloomEffect") then
		s.bloom = bloom
		s.bloomIntensity = bloom.Intensity
		s.bloomThreshold = bloom.Threshold
	end
	savedLighting = s
end

local function restoreLighting()
	local s = savedLighting
	if not s then
		return
	end
	savedLighting = nil
	pcall(function()
		Lighting.FogColor = s.FogColor
		Lighting.FogStart = s.FogStart
		Lighting.FogEnd = s.FogEnd
		Lighting.Ambient = s.Ambient
		Lighting.OutdoorAmbient = s.OutdoorAmbient
	end)
	if s.atm then
		pcall(function()
			local atm = s.atm
			atm.Density = s.atmDensity
			atm.Offset = s.atmOffset
			atm.Color = s.atmColor
			atm.Decay = s.atmDecay
			atm.Glare = s.atmGlare
			atm.Haze = s.atmHaze
		end)
	end
	if s.cc then
		pcall(function()
			local cc = s.cc
			cc.TintColor = s.ccTint
			cc.Brightness = s.ccBrightness
			cc.Contrast = s.ccContrast
		end)
	end
	if s.bloom then
		pcall(function()
			s.bloom.Intensity = s.bloomIntensity
			s.bloom.Threshold = s.bloomThreshold
		end)
	end
end

-- bg = current water colour, dim = 0..1 (the brief dark beat while the cube forms)
local function applyLighting(bg, dim)
	local s = savedLighting
	if not s then
		return
	end
	Lighting.FogColor = bg
	Lighting.FogStart = 16
	Lighting.FogEnd = 135 - 45 * dim
	Lighting.Ambient = Color3.fromRGB(92, 132, 160):Lerp(BLACK, 0.3 * dim)
	Lighting.OutdoorAmbient = Color3.fromRGB(104, 146, 172):Lerp(BLACK, 0.3 * dim)
	local atm = s.atm
	if atm and atm.Parent then
		atm.Density = 0.52 + 0.12 * dim
		atm.Offset = 0
		atm.Color = bg
		atm.Decay = bg
		atm.Glare = 0
		atm.Haze = 1.5
	end
	local cc = s.cc
	if cc and cc.Parent then
		cc.TintColor = Color3.fromRGB(200, 235, 255)
		cc.Brightness = -0.03 - 0.2 * dim
		cc.Contrast = 0.1 + 0.08 * dim
	end
end

----------------------------------------------------------------------------------------
-- THE TWELVE DEPTHS (phase 4)
-- The "Ocean Depths" kit as the scenery of this dive:
--   ReplicatedStorage.OceanStages.zone_01..12   hero stage models (cloned once per zone, cached)
--   ReplicatedStorage.OceanDive                 data only: Zones (palettes), Motions, ZoneAt
--   ReplicatedStorage.Ocean.AssetIds            sounds["music/NN"], sounds["music/gate"]
-- Everything in this block is optional. A missing folder / module / zone / sound id, or any
-- error in here, switches the kit off for the running dive (Depths.fail) and the dive carries
-- on with the old look and exactly the same timings and return value.
--
-- Placement: ONE transform for every zone. The kit authors a stage for a camera 52 studs in
-- front of its origin (FOV 40); the dive's chase camera is 19 studs in front of the weights
-- with FOV 70, so the stage origin sits 22 studs behind the weights plane, 8 studs down (the
-- dive cameras look down at the cage) and is scaled 1.3. The kit keeps the central 16 studs
-- clear at the front: scaled, that is a lane of +-10.4 studs for the weights (X = +-5), the
-- cube and the swim-up. The front-most stage pieces end 0.8 studs behind the weights plane.
----------------------------------------------------------------------------------------
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local WHITE = Color3.new(1, 1, 1)

-- Zone music follows Sfx.enabled (false = silent) and these two volumes (0 = silent).
DiveShow.musicVolume = 0.3 -- the looping zone theme, while under water
DiveShow.gateVolume = 0.25 -- the one-shot bubble gate on a first visit

local Depths = {
	OFFSET = Vector3.new(0, -8, -22), -- stage origin, relative to the stage centre S
	SCALE = 1.3,
	VIEW_LO = -40, -- a stage whose top is below this (relative to S) is out of the frame
	VIEW_HI = 30, -- a stage whose underside is above this has left the frame
	COLUMNS = { { -8, -7 }, { 8.5, -11 }, { 2, -19 } }, -- bubble columns inside the clear lane
	active = false, -- the kit dresses the running dive (near silhouettes keep in front of the stages)
	TAG_Y = 6.8, -- height of the zone label above the weights' place
	AMBIENT = Color3.fromRGB(120, 130, 140),
	NEON = 0.85, -- brightness of the stages' Neon in the lit 3D set (the kit authors it for an unlit viewport)
	GLOW = Color3.fromRGB(170, 235, 255),
	columns = nil, -- bubble columns of the running dive (nil = the old ones)
	dive = nil, -- the OceanDive module table (false = present but unusable)
	assets = nil, -- the AssetIds module table
	looks = {}, -- [zone] = { index, name, top, mid, bottom, accent, fog }
	recs = {}, -- [zone] = stage record (clone cache; hidden clones are unparented)
	shown = {}, -- records parented right now (never more than three)
	music = nil,
	gate = nil,
	musicGoal = 0,
	musicConn = nil,
}
Depths.BASE = CFrame.new(S + Depths.OFFSET)

function Depths.kit()
	-- DiveShow.useKitStages = false: the owner's depth view (OceanDive.Play, started by the
	-- Controller) draws the scenery, so this module must not build its own copy of the stages
	if DiveShow.useKitStages == false then
		return nil
	end
	local d = Depths.dive
	if d then
		return d
	elseif d == false then
		return nil
	end
	local ms = ReplicatedStorage:FindFirstChild("OceanDive")
	if not (ms and ms:IsA("ModuleScript")) then
		return nil -- not there (yet): look again next time
	end
	local ok, mod = pcall(require, ms)
	if ok and type(mod) == "table" and type(mod.Zones) == "table" and type(mod.ZoneAt) == "function" then
		Depths.dive = mod
		return mod
	end
	Depths.dive = false
	warn("[DiveShow] ReplicatedStorage.OceanDive is not usable; diving without the depth stages")
	return nil
end

function Depths.zoneAt(depth)
	local d = Depths.kit()
	if not d then
		return nil
	end
	local ok, i = pcall(d.ZoneAt, depth)
	if ok and type(i) == "number" and type(d.Zones[i]) == "table" then
		return i
	end
	return nil
end

-- palette of one zone (cached)
function Depths.look(i)
	local lk = Depths.looks[i]
	if lk then
		return lk
	end
	local d = Depths.kit()
	local z = d and d.Zones[i]
	if type(z) ~= "table" then
		return nil
	end
	local ok, res = pcall(function()
		local mid, bottom = Color3.fromHex(z.mid), Color3.fromHex(z.bottom)
		return {
			index = i,
			name = tostring(z.name or ("Zone " .. tostring(i))),
			top = Color3.fromHex(z.top),
			mid = mid,
			bottom = bottom,
			accent = Color3.fromHex(z.accent),
			fog = mid:Lerp(bottom, 0.25),
		}
	end)
	if ok then
		Depths.looks[i] = res
		return res
	end
	return nil
end

-- "rbxassetid://..." for a key of AssetIds.sounds, or nil (the module may arrive late)
function Depths.soundId(key)
	local a = Depths.assets
	if not a then
		local ms = Ocean:FindFirstChild("AssetIds")
		if ms and ms:IsA("ModuleScript") then
			local ok, mod = pcall(require, ms)
			if ok and type(mod) == "table" then
				Depths.assets = mod
				a = mod
			end
		end
	end
	local sounds = a and a.sounds
	local id = type(sounds) == "table" and sounds[key] or nil
	if type(id) == "number" and id > 0 then
		return string.format("rbxassetid://%.0f", id)
	elseif type(id) == "string" and id ~= "" then
		return id
	end
	return nil
end

function Depths.sound(field, name, looped)
	local s = Depths[field]
	if s and s.Parent then
		return s
	end
	s = Instance.new("Sound")
	s.Name = name
	s.Looped = looped
	s.Volume = 0
	s.Parent = SoundService
	Depths[field] = s
	return s
end

-- one fade loop for the zone music; it disconnects itself once the volume has arrived
function Depths.musicFade()
	if Depths.musicConn then
		return
	end
	Depths.musicConn = RunService.Heartbeat:Connect(function(dt)
		local s = Depths.music
		local done = true
		if s and s.Parent then
			local full = math.max(0, tonumber(DiveShow.musicVolume) or 0)
			local goal = 0
			if Depths.musicGoal > 0 and Sfx.enabled ~= false then
				goal = full
			end
			local v = s.Volume
			local rate = math.max(0.05, full) / 0.4 * dt -- silence <-> full in 0.4 s
			if v < goal then
				v = math.min(goal, v + rate)
				s.Volume = v
			elseif v > goal then
				v = math.max(goal, v - rate)
				s.Volume = v
			end
			done = v == goal
			if done and goal <= 0 then
				s:Stop()
			end
		end
		if done then
			local c = Depths.musicConn
			Depths.musicConn = nil
			if c then
				c:Disconnect()
			end
		end
	end)
end

function Depths.musicStop()
	Depths.musicGoal = 0
	if Depths.music then
		Depths.musicFade()
	end
end

-- the destination zone's loop: one Sound, reused, never waited for
function Depths.musicStart(i)
	local id = Depths.soundId(string.format("music/%02d", i))
	local full = tonumber(DiveShow.musicVolume) or 0
	if not id or full <= 0 or Sfx.enabled == false then
		Depths.musicStop()
		return
	end
	local s = Depths.sound("music", "OceanZoneMusic", true)
	if s.SoundId ~= id then
		s:Stop()
		s.SoundId = id
	end
	if not s.Playing then
		s.Volume = 0
		s.TimePosition = 0
		s:Play()
	end
	Depths.musicGoal = 1
	Depths.musicFade()
end

function Depths.playGate()
	local id = Depths.soundId("music/gate")
	local vol = tonumber(DiveShow.gateVolume) or 0
	if not id or vol <= 0 or Sfx.enabled == false then
		return
	end
	local s = Depths.sound("gate", "OceanZoneGate", false)
	if s.SoundId ~= id then
		s.SoundId = id
	end
	s.Volume = vol
	s.TimePosition = 0
	s:Play()
end

-- clone + place one hero stage (once per zone)
function Depths.record(i)
	local rec = Depths.recs[i]
	if rec then
		return rec
	end
	local d = Depths.kit()
	local folder = ReplicatedStorage:FindFirstChild("OceanStages")
	local src = folder and folder:FindFirstChild(string.format("zone_%02d", i))
	if not (d and src and src:IsA("Model") and src.Archivable) then
		return nil
	end
	local model = src:Clone()
	model.Name = string.format("Depth%02d", i)
	local origin = model:FindFirstChild("Origin")
	if origin and origin:IsA("BasePart") then
		model.PrimaryPart = origin
	end
	local sc = Depths.SCALE
	local base = Depths.BASE
	model:ScaleTo(sc)
	-- exposure pass on the clone: every Neon light a little darker so it keeps its colour, and a
	-- big pale light body (the pearl sun) becomes a shaded pearl instead of a white-out
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Material == Enum.Material.Neon then
			local hue, sat, val = d.Color:ToHSV()
			local size = d.Size
			if sat < 0.3 and math.min(size.X, size.Y, size.Z) >= 6 * sc then
				d.Material = Enum.Material.SmoothPlastic
			else
				d.Color = Color3.fromHSV(hue, sat, val * Depths.NEON)
			end
		end
	end
	model:PivotTo(base)
	local bcf, bsize = model:GetBoundingBox()
	local top = bcf.Position.Y - S.Y + bsize.Y / 2 -- relative to S, settled
	local bottom = top - bsize.Y
	rec = {
		index = i,
		model = model,
		movers = {},
		shown = false,
		off = 0, -- current vertical offset from the settled place
		enter = math.min(-30, Depths.VIEW_LO - top), -- offset at which it starts to rise into the frame
		exit = math.max(30, Depths.VIEW_HI - bottom), -- offset at which it has left through the top
		park = math.min(-30, Depths.VIEW_LO - top) - 60, -- waiting under the shell floor, out of sight
	}
	local motions = type(d.Motions) == "table" and d.Motions[i] or nil
	if type(motions) == "table" then
		for _, m in ipairs(motions) do
			if type(m) == "table" and type(m[1]) == "string" then
				local g = model:FindFirstChild(m[1])
				local px, py, pz = tonumber(m[3]), tonumber(m[4]), tonumber(m[5])
				local speed, amount = tonumber(m[6]), tonumber(m[7])
				if g and g:IsA("Model") and px and py and pz and speed and amount then
					local pivot = base * CFrame.new(px * sc, py * sc, pz * sc)
					rec.movers[#rec.movers + 1] = {
						object = g,
						mode = m[2],
						pivot = pivot,
						offset = pivot:Inverse() * g:GetPivot(),
						speed = speed,
						amount = (m[2] == "bob") and amount * sc or amount,
					}
				end
			end
		end
	end
	Depths.recs[i] = rec
	return rec
end

-- move a stage to vertical offset `off`; with a clock `t` also pose its animated groups
-- (kit maths: bob = lift along Y, sway = rock about Z, spin = turn about Z, all about the pivot)
function Depths.place(rec, off, t)
	if off ~= rec.off then
		rec.off = off
		if off == 0 then
			rec.model:PivotTo(Depths.BASE)
		else
			rec.model:PivotTo(Depths.BASE + Vector3.new(0, off, 0))
		end
	end
	if t then
		for _, mv in ipairs(rec.movers) do
			local a = t * mv.speed
			local cf
			if mv.mode == "spin" then
				cf = mv.pivot * CFrame.Angles(0, 0, a) * mv.offset
			elseif mv.mode == "sway" then
				cf = mv.pivot * CFrame.Angles(0, 0, math.sin(a) * mv.amount) * mv.offset
			else
				cf = mv.pivot * CFrame.new(0, math.sin(a) * mv.amount, 0) * mv.offset
			end
			if off ~= 0 then
				cf = cf + Vector3.new(0, off, 0)
			end
			mv.object:PivotTo(cf)
		end
	end
end

function Depths.show(stg, rec, off)
	if not rec.shown then
		local ok = pcall(function()
			rec.model.Parent = stg.model
		end)
		if not ok then
			Depths.recs[rec.index] = nil -- the clone was destroyed with an old stage: clone again next dive
			error("hero stage " .. tostring(rec.index) .. " is gone")
		end
		rec.shown = true
		table.insert(Depths.shown, rec)
	end
	rec.off = nil
	Depths.place(rec, off, 0) -- groups back to their rest pose
end

function Depths.hide(rec)
	if not rec.shown then
		return
	end
	rec.shown = false
	local i = table.find(Depths.shown, rec)
	if i then
		table.remove(Depths.shown, i)
	end
	pcall(function()
		rec.model.Parent = nil
	end)
end

function Depths.hideAll()
	for i = #Depths.shown, 1, -1 do
		Depths.hide(Depths.shown[i])
	end
end

-- extra stage pieces the kit look needs: an exact-colour gradient on the inside of the shell
-- (top -> mid -> bottom of the zone palette) and the foam crest of the bubble gate
function Depths.dress(stg)
	local faces = {
		Enum.NormalId.Back,
		Enum.NormalId.Front,
		Enum.NormalId.Right,
		Enum.NormalId.Left,
		Enum.NormalId.Bottom,
		Enum.NormalId.Top,
	}
	local guis, grads = {}, {}
	for i, wallPart in ipairs(stg.shell) do
		local gui = Instance.new("SurfaceGui")
		gui.Name = "ZoneWater"
		gui.Face = faces[i]
		gui.LightInfluence = 0
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(64, 170)
		gui.Enabled = false
		local frame = Instance.new("Frame")
		frame.Name = "Water"
		frame.Size = UDim2.fromScale(1, 1)
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = WHITE
		if i <= 4 then
			local g = Instance.new("UIGradient")
			g.Rotation = 90
			g.Parent = frame
			grads[#grads + 1] = g
		elseif i == 5 then
			stg.ceilWater = frame
		else
			stg.floorWater = frame
		end
		frame.Parent = gui
		gui.Parent = wallPart
		guis[i] = gui
	end
	stg.guis = guis
	stg.grads = grads
	local crest = mkPart(stg.model, "FoamCrest", Vector3.new(4, 0.3, 22), WHITE, Enum.Material.Neon, 1, nil)
	crest.CFrame = CFrame.new(S)
	stg.crest = crest
end

-- put the reusable stage back to the look it had before the kit (start of every dive + fail)
function Depths.oldLook(stg)
	Depths.columns = nil
	Depths.active = false
	if stg.guis then
		for _, g in ipairs(stg.guis) do
			g.Enabled = false
		end
	end
	if stg.crest then
		stg.crest.Transparency = 1
	end
	for _, p in ipairs(stg.nodes) do
		p.Color = MARK
	end
	for _, p in ipairs(stg.edges) do
		p.Color = MARK
	end
	for _, s in ipairs(stg.streaks) do
		s.part.Color = MARK
	end
	for _, s in ipairs(stg.shafts) do
		s.part.Color = MARK
	end
	for _, m in ipairs(stg.motes) do
		m.part.Color = MARK
	end
	for _, b in ipairs(stg.bubbles) do
		b.part.Color = BUBBLE
	end
	for _, b in ipairs(stg.trail) do
		b.part.Color = BUBBLE
	end
	stg.glow.Color = Depths.GLOW
	for _, pc in ipairs(stg.scenery) do
		pc.main.Transparency = 0
		if pc.extra then
			pc.extra.Transparency = 0
		end
	end
end

-- switch the kit off for this dive; the old look takes over on the next applyLook
function Depths.fail(stg, st, err)
	st.kit = nil
	st.lookKey = nil
	warn("[DiveShow] depth stages switched off for this dive: " .. tostring(err))
	pcall(Depths.hideAll)
	pcall(Depths.oldLook, stg)
end

-- guarded call of a kit step: fn(stg, st, k, ...)
function Depths.call(stg, st, fn, a, b)
	local k = st.kit
	if not k then
		return
	end
	local ok, err = pcall(fn, stg, st, k, a, b)
	if not ok then
		Depths.fail(stg, st, err)
	end
end

-- hooks.onZone(index, name, isDestination): once per hero stage, when it comes into view
function Depths.seen(k, index, isDestination)
	if k.fired[index] then
		return
	end
	k.fired[index] = true
	local lk = Depths.look(index)
	fire(k.hooks, "onZone", index, lk and lk.name or "", isDestination)
end

-- zone palette -> Lighting. Same properties the old look writes (all saved and restored).
-- Linear fog does the depth cue; the Atmosphere haze is taken out so the stage colours stay true.
function Depths.applyLighting(fog, mid, dim)
	local s = savedLighting
	if not s then
		return
	end
	Lighting.FogColor = fog
	Lighting.FogStart = 20
	Lighting.FogEnd = 260 - 110 * dim
	local amb = Depths.AMBIENT:Lerp(mid, 0.18):Lerp(BLACK, 0.3 * dim)
	Lighting.Ambient = amb
	Lighting.OutdoorAmbient = amb
	local atm = s.atm
	if atm and atm.Parent then
		atm.Density = 0
		atm.Offset = 0
		atm.Color = fog
		atm.Decay = fog
		atm.Glare = 0
		atm.Haze = 0
	end
	local cc = s.cc
	if cc and cc.Parent then
		cc.TintColor = WHITE:Lerp(fog, 0.08)
		cc.Brightness = -0.2 * dim
		cc.Contrast = 0.08 + 0.08 * dim
	end
	local bloom = s.bloom
	if bloom and bloom.Parent then
		-- the stages are mostly Neon: with the hub's bloom their lights clip to white
		bloom.Intensity = s.bloomIntensity * 0.55
		bloom.Threshold = s.bloomThreshold + 0.5
	end
end

-- the kit version of applyLook: blended zone palette on water, fog, shell, silhouettes, accents
function Depths.applyLook(stg, st, k)
	local pals = k.pals
	local n = #pals
	local pos = math.clamp(k.palPos, 1, n)
	local aKey = math.floor(pos * 64 + 0.5)
	local key = aKey + math.floor(st.dim * 40 + 0.5) * 1000 + math.floor(st.depthFrac * 20 + 0.5) * 100000
	if key == st.lookKey then
		return
	end
	st.lookKey = key
	local i0 = math.min(n, math.floor(pos))
	local a = pals[i0]
	local b = pals[math.min(n, i0 + 1)]
	local f = pos - i0
	local top, mid, bottom, fog = a.top, a.mid, a.bottom, a.fog
	if f > 0 then
		top = top:Lerp(b.top, f)
		mid = mid:Lerp(b.mid, f)
		bottom = bottom:Lerp(b.bottom, f)
		fog = fog:Lerp(b.fog, f)
	end

	-- accents keep their brightness through the dark beat: only recoloured when the zone blend moves
	if aKey ~= k.accentKey then
		k.accentKey = aKey
		local accent = a.accent
		if f > 0 then
			accent = accent:Lerp(b.accent, f)
		end
		local mark = accent:Lerp(WHITE, 0.45)
		for _, p in ipairs(stg.nodes) do
			p.Color = mark
		end
		for _, p in ipairs(stg.edges) do
			p.Color = mark
		end
		local streak = accent:Lerp(WHITE, 0.6)
		for _, s in ipairs(stg.streaks) do
			s.part.Color = streak
		end
		local shaft = top:Lerp(WHITE, 0.5)
		for _, s in ipairs(stg.shafts) do
			s.part.Color = shaft
		end
		for i, m in ipairs(stg.motes) do
			m.part.Color = (i % 2 == 0) and mark or WHITE
		end
		local bubble = BUBBLE:Lerp(accent, 0.22)
		for _, bb in ipairs(stg.bubbles) do
			bb.part.Color = bubble
		end
		for _, bb in ipairs(stg.trail) do
			bb.part.Color = bubble
		end
		stg.glow.Color = top:Lerp(WHITE, 0.45)
	end

	local dk = 0.45 * st.dim
	if dk > 0 then
		top = top:Lerp(BLACK, dk)
		mid = mid:Lerp(BLACK, dk)
		bottom = bottom:Lerp(BLACK, dk)
		fog = fog:Lerp(BLACK, dk)
	end
	Depths.applyLighting(fog, mid, st.dim)

	-- shell: the neon walls keep the fog colour; the gradient skins carry top / mid / bottom
	for _, p in ipairs(stg.shell) do
		p.Color = fog
	end
	if stg.grads then
		local cs = ColorSequence.new({
			ColorSequenceKeypoint.new(0, top),
			ColorSequenceKeypoint.new(0.2, top),
			ColorSequenceKeypoint.new(0.5, mid),
			ColorSequenceKeypoint.new(0.85, bottom),
			ColorSequenceKeypoint.new(1, bottom),
		})
		for _, g in ipairs(stg.grads) do
			g.Color = cs
		end
		stg.ceilWater.BackgroundColor3 = top
		stg.floorWater.BackgroundColor3 = bottom
	end

	-- silhouettes: dark versions of the zone's own deep colour instead of black ink
	local ink = bottom:Lerp(BLACK, 0.55)
	local farInk = fog:Lerp(ink, 0.3)
	for _, pc in ipairs(stg.scenery) do
		local c = (pc.layer == 1) and ink or farInk
		pc.main.Color = c
		if pc.extra then
			pc.extra.Color = c
		end
	end

	-- the surface light stays with the surface: gone by the first gate
	stg.glow.Transparency = math.min(1, 0.62 + 0.38 * st.depthFrac + 0.1 * st.dim)
end

-- Reported depth. The counter (hooks.onDepth) and the depth marks follow the landmarks on screen
-- instead of running linearly: 0 up to the middle landmark's zone while the Shallows slide away,
-- a slow climb inside that zone while its stage passes, on to the destination zone's entry depth
-- as the destination breaks into view, and from there to the dive's real depth riding the same
-- slow-down as everything else. Segments are { p0, p1, depth0, depth1, mode }; modes: "geo"
-- (geometric: equal time per decade), "lin", "ride" (linear in depthEase). Returns nil for a dive
-- that stays in the Shallows (plain depth x depthEase).
function Depths.plan(k, depth)
	local d = Depths.kit()
	local i = k.index
	if not d or i < 2 then
		return nil
	end
	local destM = tonumber(d.Zones[i].meters)
	if not destM or destM <= 0 or destM > depth then
		return nil
	end
	if k.static then
		return { { 0, 0.25, 0, destM, "geo" }, { 0.25, 1, destM, depth, "ride" } }, { destM }
	end
	if k.midIndex then
		local midM = tonumber(d.Zones[k.midIndex].meters)
		local nextM = tonumber(d.Zones[k.midIndex + 1].meters)
		if midM and nextM and midM > 0 and nextM > midM and nextM <= destM then
			local dwell = midM + 0.8 * (nextM - midM)
			return {
				{ 0, 0.31, 0, midM, "geo" },
				{ 0.31, 0.55, midM, dwell, "lin" },
				{ 0.55, 0.69, dwell, destM, "geo" },
				{ 0.69, 1, destM, depth, "ride" },
			}, { midM, destM }
		end
	end
	return { { 0, 0.69, 0, destM, "ride" }, { 0.69, 1, destM, depth, "ride" } }, { destM }
end

function Depths.reported(segs, p, depth)
	for _, sg in ipairs(segs) do
		if p <= sg[2] then
			local mode = sg[5]
			local u
			if mode == "ride" then
				local a = depthEase(sg[1])
				u = (depthEase(p) - a) / (depthEase(sg[2]) - a)
			else
				u = (p - sg[1]) / (sg[2] - sg[1])
			end
			u = clamp01(u)
			if mode == "geo" then
				if sg[3] <= 0 then
					return (sg[4] + 1) ^ u - 1
				end
				return sg[3] * (sg[4] / sg[3]) ^ u
			end
			return sg[3] + (sg[4] - sg[3]) * u
		end
	end
	return depth
end

-- kit zone name of a depth (nil without the kit)
function Depths.zoneName(depth)
	local i = Depths.zoneAt(depth)
	local lk = i and Depths.look(i)
	return lk and lk.name or nil
end

-- start of a dive: pick the zone, the landmarks and the palette path; show what the cut needs
function Depths.begin(stg, st, depth, quick, calm, totalScroll, firstVisit, hooks)
	Depths.hideAll()
	local i = Depths.zoneAt(depth)
	local lookD = i and Depths.look(i)
	if not lookD then
		return -- no kit: the old dive
	end
	local static = quick or calm
	local k = {
		index = i,
		static = static,
		first = firstVisit,
		hooks = hooks,
		pals = { lookD },
		palPos = 1,
		fired = {},
		sceneKey = -1,
		nearKey = -1,
		accentKey = -1,
		tagT = nil,
		midGate = false,
		burstT = nil,
		burstBold = false,
	}
	local dest = Depths.record(i) -- nil when the model is missing: palette + music only
	k.dest = dest
	if not static and i >= 2 then
		-- a normal dive shows at most three landmarks: Shallows, one in the middle, the destination
		local look1 = Depths.look(1)
		local midIndex = math.ceil(i * 0.55)
		local lookM = nil
		if midIndex > 1 and midIndex < i then
			lookM = Depths.look(midIndex)
		end
		if look1 then
			k.shallow = Depths.record(1)
			if lookM then
				k.mid = Depths.record(midIndex)
				k.midIndex = midIndex
				k.pals = { look1, lookM, lookD }
			else
				k.pals = { look1, lookD }
			end
		end
	end
	-- the destination rides the same slow-down as the depth counter: it is (1 - depthEase) x
	-- destScroll below its place, so it enters the frame at 69% of the descent on a long dive
	-- (earlier, at scenery speed, on a short one) and settles exactly as the descent stops
	k.destEnter = dest and dest.enter or -64
	k.destScroll = math.min(totalScroll, -k.destEnter / (1 - depthEase(0.69)))
	k.destShowAt = (k.shallow or k.mid) and 0.4 or 0
	local planned, segs, gates = pcall(Depths.plan, k, depth)
	if planned then
		k.segs, k.gates = segs, gates
	end

	st.kit = k
	st.lookKey = nil
	Depths.columns = Depths.COLUMNS
	Depths.active = true
	for _, pc in ipairs(stg.scenery) do
		if pc.layer == 1 then
			pc.z = 1 + math.random() * 5 -- in front of the hero stages' foreground
			pc.dirty = true
		end
	end
	if stg.guis then
		for _, g in ipairs(stg.guis) do
			g.Enabled = true
		end
	end
	if static then
		if dest then
			Depths.show(stg, dest, 0)
		end
	elseif k.shallow then
		Depths.show(stg, k.shallow, 0)
	elseif dest and not k.mid then
		Depths.show(stg, dest, dest.park)
	end
	Depths.musicStart(i)
end

-- the zone's name in the world for a moment: above the weights, between the chains, clear of the
-- catch HUD at the bottom and of the stage floor
-- (there is one label object: a new name replaces the old one, two never show together)
function Depths.tag(stg, k, index, life)
	local tag = stg.zoneTag
	local lk = Depths.look(index)
	if not tag or not lk or DiveShow.zoneLabels == false then
		return
	end
	tag.text.Text = string.upper(lk.name)
	tag.text.TextTransparency = 1
	tag.stroke.Transparency = 1
	tag.part.CFrame = CFrame.new(S.X, S.Y + Depths.TAG_Y, S.Z + 1.5)
	tag.gui.Enabled = true
	k.tagT = 0
	k.tagLife = life
end

-- right after the cut (hooks only; the stages are already in place)
function Depths.cut(stg, st, k)
	if k.static then
		Depths.seen(k, k.index, true)
		Depths.tag(stg, k, k.index, 0.9)
		if k.first then
			Depths.playGate()
		end
	elseif #k.pals > 1 then
		Depths.seen(k, 1, false)
	end
end

function Depths.cross(stg, st, k, a)
	-- bring the next landmark in under the wipe, parked out of sight (one stage per frame)
	local mid = k.mid
	if mid and not mid.shown and a >= 0.5 then
		Depths.show(stg, mid, mid.park)
	end
end

-- the bubble gate: a foam crest sweeps up through the frame as the destination breaks into view.
-- bold (first visit) also throws the stage's bubbles up as one wide sheet.
function Depths.burst(stg, st, k, bold)
	k.burstT = 0
	k.burstBold = bold
	if bold then
		for _, b in ipairs(stg.bubbles) do
			b.x = (math.random() - 0.5) * 34
			b.y = -24 - math.random() * 6
			b.z = -4 + math.random() * 12
			b.vy = 26 + math.random() * 12
			local d = 0.7 + math.random() * 1.3
			b.part.Size = Vector3.new(d, d, d)
		end
	end
end

function Depths.burstStep(stg, st, k, dt)
	local crest = stg.crest
	local bold = k.burstBold
	k.burstT += dt
	local u = k.burstT / (bold and 0.53 or 0.29)
	if u >= 1 or not crest then
		k.burstT = nil
		if crest then
			crest.Transparency = 1
		end
		return
	end
	local reach = 36 * (bold and 1 or 0.73) * (1 - (1 - u) ^ 3)
	crest.Size = Vector3.new(math.max(0.2, 2 * reach), 0.18, 1.2) -- a crisp line of foam, not a sheet
	crest.CFrame = CFrame.new(S.X, S.Y - 20 + 44 * u, S.Z - 3)
	crest.Transparency = bold and (0.25 + 0.75 * u) or (0.6 + 0.4 * u)
end

-- descent choreography. p = time fraction of the descent, dn = depthEase(p).
function Depths.descend(stg, st, k, p, dn)
	if k.static then
		return
	end
	-- palette path: Shallows -> (middle landmark) -> destination, done before the stop
	local n = #k.pals
	if n == 3 then
		k.palPos = 1 + smooth((p - 0.16) / 0.26) + smooth((p - 0.54) / 0.22)
	elseif n == 2 then
		k.palPos = 1 + smooth((p - 0.2) / 0.54)
	end

	-- Shallows: what the cut shows; slides up and away in the first 34%
	local sh = k.shallow
	if sh and sh.shown then
		if p >= 0.34 then
			Depths.hide(sh)
		else
			Depths.place(sh, sh.exit * (p / 0.34) ^ 1.6, nil)
		end
	end

	-- the middle landmark passes upward through the frame
	local mid = k.mid
	if mid then
		if p >= 0.72 then
			if mid.shown then
				Depths.hide(mid)
			end
		elseif p >= 0.31 then
			local off = mid.enter + (mid.exit - mid.enter) * ((p - 0.31) / 0.41)
			if not mid.shown then
				Depths.show(stg, mid, off)
			else
				Depths.place(mid, off, nil)
			end
			if not k.midGate then
				k.midGate = true -- its gate: a light ripple and the name
				Depths.burst(stg, st, k, false)
				Depths.tag(stg, k, k.midIndex, 0.6) -- gone before the destination's name
			end
		end
	end
	if k.midIndex and p >= 0.36 and p < 0.72 then
		Depths.seen(k, k.midIndex, false)
	end

	-- the destination rises from below and settles as the descent stops
	local dest = k.dest
	if dest and not dest.shown and p >= k.destShowAt then
		Depths.show(stg, dest, dest.park)
	end
	local off = -(1 - dn) * k.destScroll
	if off >= k.destEnter then
		if not k.fired[k.index] then
			Depths.seen(k, k.index, true)
			Depths.burst(stg, st, k, k.first)
			Depths.tag(stg, k, k.index, 0.9)
			if k.first then
				Depths.playGate()
			end
		end
		if dest then
			if not dest.shown then
				Depths.show(stg, dest, off)
			else
				Depths.place(dest, off, nil)
			end
		end
	end
end

-- the descent has stopped: exact final state (also covers a hitch that skipped the last frames)
function Depths.arrive(stg, st, k)
	if k.shallow and k.shallow.shown then
		Depths.hide(k.shallow)
	end
	if k.mid and k.mid.shown then
		Depths.hide(k.mid)
	end
	k.palPos = #k.pals
	Depths.seen(k, k.index, true)
	local dest = k.dest
	if dest then
		if not dest.shown then
			Depths.show(stg, dest, 0)
		else
			Depths.place(dest, 0, nil)
		end
	end
end

-- every frame, every phase (from stageStep): group motions, silhouette fade, the gate burst
function Depths.step(stg, st, k, dt)
	local t = nil
	if not k.static then
		t = st.t
	end
	local cover = 0
	for _, rec in ipairs(Depths.shown) do
		local off = rec.off
		if off > rec.park + 1 then
			if t then
				Depths.place(rec, off, t)
			end
			local c = 1 - clamp01((math.abs(off) - 28) / 44)
			if c > cover then
				cover = c
			end
		end
	end
	-- the old silhouettes are the speed cue between the landmarks: translucent ink shapes in the
	-- zone's own dark colour. Both layers leave as a hero stage fills the frame (next to the kit's
	-- stages they read as placeholder blocks) and are gone once the destination has arrived.
	local key = math.floor(cover * 20 + 0.5)
	if key ~= k.sceneKey then
		k.sceneKey = key
		local c = key / 20
		local farTr, nearTr = 0.45 + 0.55 * c, 0.3 + 0.7 * c
		for _, pc in ipairs(stg.scenery) do
			local tr = (pc.layer == 1) and nearTr or farTr
			pc.main.Transparency = tr
			if pc.extra then
				pc.extra.Transparency = tr
			end
		end
	end
	if k.burstT then
		Depths.burstStep(stg, st, k, dt)
	end
	if k.tagT then
		local tag = stg.zoneTag
		k.tagT += dt
		local u = k.tagT / (k.tagLife or 0.9)
		if u >= 1 or not tag then
			k.tagT = nil
			if tag then
				tag.gui.Enabled = false
			end
		else
			tag.part.CFrame = CFrame.new(S.X, S.Y + Depths.TAG_Y + 0.8 * u, S.Z + 1.5)
			-- the name comes up just after the foam line has passed it
			local tr = (u < 0.25) and clamp01(1 - (u - 0.1) / 0.15) or clamp01((u - 0.62) / 0.38)
			tag.text.TextTransparency = tr
			tag.stroke.Transparency = tr
		end
	end
end

-- teardown: stages back to the cache, music fades out
function Depths.finish()
	Depths.hideAll()
	Depths.musicStop()
end

----------------------------------------------------------------------------------------
-- THE JOURNEY DOWN
-- What makes the descent read as travelling, at every depth and with or without the kit:
-- chain links running up the chains, a foam wake off each weight, numbered depth marks flying
-- up between the weights (they pass the weights exactly when the depth counter reads them),
-- the surface light shrinking away above. The weights' plunge through the frame and the
-- chasing camera live in runBody. Guarded like the depth stages: any error in here switches
-- the journey dressing off for the running dive (Journey.fail); timings never change.
----------------------------------------------------------------------------------------
DiveShow.zoneLabels = true -- a gate band carries the zone's name as the weights break through

local Journey = {
	TOP = 8, -- weights this far above their place when the descent starts
	LOW = -3.5, -- and this far below it while the camera chases them
	LINKS = 18, -- per chain
	GAP = 1.3, -- studs between links
	MARKS = 12, -- pooled depth marks: 5 numbered ones, 7 plain ticks
	TICK = 9, -- studs of travel between two plain ticks
	NICE = { 1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10 },
	ROLL = CFrame.Angles(0, 0, math.pi / 2),
	GOAL = Color3.fromRGB(255, 245, 158),
	NAVY = Color3.fromRGB(6, 19, 46),
	SUN = Vector3.new(0, 27, -60), -- the surface light, where the chase camera can see it
}

-- weights' height above their place over the descent (p = 0..1): plunge, hang low, come back
function Journey.lead(p)
	if p < 0.24 then
		return Journey.TOP + (Journey.LOW - Journey.TOP) * smooth(p / 0.24)
	elseif p < 0.8 then
		return Journey.LOW
	end
	return Journey.LOW * (1 - smooth((p - 0.8) / 0.2))
end

-- 1234567 -> "1,234,567 m"
function Journey.fmt(m)
	local s = string.format("%.0f", m)
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return out .. " m"
end

-- the round number nearest to v (whole metres below 10; 1, 1.5, 2, 2.5, 3, 4, 5, 6, 8 x 10^n above)
function Journey.round(v)
	if not (v >= 10) then
		return math.floor(v + 0.5)
	end
	local e = 10 ^ math.floor(math.log10(v))
	local f = v / e
	local best, bestD = 1, math.huge
	for _, c in ipairs(Journey.NICE) do
		local dist = math.abs(c - f)
		if dist < bestD then
			best, bestD = c, dist
		end
	end
	return best * e
end

-- 1 where a depth mark shows, fading out below the weights and high above them
function Journey.window(y)
	return (1 - clamp01((-4 - y) / 3)) * (1 - clamp01((y - 20) / 9))
end

-- a camera-facing text label of w x h studs on `parent`
function Journey.label(parent, w, h, yOff, color)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.new(w, 0, h, 0)
	gui.StudsOffsetWorldSpace = Vector3.new(0, yOff, 0)
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Enabled = false
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBlack
	text.TextScaled = true
	text.TextColor3 = color
	text.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1.6
	stroke.Color = Journey.NAVY
	stroke.Parent = text
	text.Parent = gui
	gui.Parent = parent
	return { gui = gui, text = text, stroke = stroke }
end

-- stage pieces of the journey (built once with the stage)
function Journey.dress(stg)
	local model = stg.model
	local neon = Enum.Material.Neon
	local links = {}
	for side = 1, 2 do
		local list = {}
		for i = 1, Journey.LINKS do
			local color = (i % 2 == 0) and Color3.fromRGB(196, 208, 224) or Color3.fromRGB(118, 134, 160)
			list[i] = mkPart(model, "Link", Vector3.new(0.46, 0.18, 1), color, Enum.Material.Metal, 1, nil)
		end
		links[side] = list
	end
	local wakes = {}
	for side, w in ipairs({ stg.weightL, stg.weightR }) do
		local at = Instance.new("Attachment")
		at.Name = "Wake"
		at.Position = Vector3.new(0, WSIZE.Y / 2 + 0.3, 0)
		at.Parent = w.model.PrimaryPart
		local em = Instance.new("ParticleEmitter")
		em.Name = "Foam"
		em.Texture = "rbxasset://textures/particles/smoke_main.dds"
		em.Color = ColorSequence.new(Color3.fromRGB(235, 250, 255))
		em.LightEmission = 0.4
		em.LightInfluence = 0
		em.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.95), NumberSequenceKeypoint.new(1, 0.3) })
		em.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.5),
			NumberSequenceKeypoint.new(0.6, 0.8),
			NumberSequenceKeypoint.new(1, 1),
		})
		em.Lifetime = NumberRange.new(0.25, 0.45)
		em.Rate = 40
		em.Speed = NumberRange.new(30, 40)
		em.SpreadAngle = Vector2.new(7, 7)
		em.EmissionDirection = Enum.NormalId.Top
		em.Rotation = NumberRange.new(0, 360)
		em.RotSpeed = NumberRange.new(-90, 90)
		em.Enabled = false
		em.Parent = at
		wakes[side] = em
	end
	local marks = {}
	for i = 1, Journey.MARKS do
		local tick = mkPart(model, "DepthTick", Vector3.new(1.5, 0.1, 0.1), WHITE, neon, 1, nil)
		tick.CFrame = CFrame.new(S)
		local lab = Journey.label(tick, 6, 1.15, 0.85, WHITE)
		marks[i] = { part = tick, gui = lab.gui, text = lab.text, stroke = lab.stroke, n = -1, major = false, tr = 1, stamp = 0 }
	end
	local goalTick = mkPart(model, "DepthGoal", Vector3.new(6.4, 0.24, 0.24), Journey.GOAL, neon, 1, nil)
	goalTick.CFrame = CFrame.new(S)
	local goalLab = Journey.label(goalTick, 7.5, 1.5, 1.1, Journey.GOAL)
	stg.goal = { part = goalTick, gui = goalLab.gui, text = goalLab.text, stroke = goalLab.stroke, n = 0, major = true, tr = 1, stamp = 0 }
	local tagPart = mkPart(model, "ZoneTag", Vector3.new(0.2, 0.2, 0.2), WHITE, Enum.Material.SmoothPlastic, 1, nil)
	tagPart.CFrame = CFrame.new(S)
	local tagLab = Journey.label(tagPart, 18, 2, 0, WHITE)
	tagLab.stroke.Thickness = 2.4
	stg.zoneTag = { part = tagPart, gui = tagLab.gui, text = tagLab.text, stroke = tagLab.stroke }
	stg.marks = marks
	stg.wakes = wakes
	stg.links = links -- last: its presence means the dressing is complete
end

function Journey.fadeMark(slot, tr)
	tr = math.floor(tr * 20 + 0.5) / 20
	if tr ~= slot.tr then
		slot.tr = tr
		if slot.major then
			slot.part.Transparency = tr
			slot.text.TextTransparency = tr
			slot.stroke.Transparency = tr
		else
			slot.part.Transparency = 0.35 + 0.65 * tr
		end
	end
end

-- everything of the journey hidden / back to the pre-journey stage (start of every dive + fail)
function Journey.off(stg)
	stg.glow.Size = Vector3.new(30, 30, 30)
	stg.glow.CFrame = CFrame.new(S + CONV)
	if not stg.links then
		return
	end
	for side = 1, 2 do
		for _, p in ipairs(stg.links[side]) do
			p.Transparency = 1
		end
	end
	for _, em in ipairs(stg.wakes) do
		em.Enabled = false
		em:Clear()
	end
	for _, slot in ipairs(stg.marks) do
		slot.n = -1
		slot.tr = 1
		slot.part.Transparency = 1
		slot.gui.Enabled = false
	end
	local g = stg.goal
	g.tr = 1
	g.part.Transparency = 1
	g.gui.Enabled = false
	stg.zoneTag.gui.Enabled = false
end

function Journey.fail(stg, st, err)
	st.jr = nil
	warn("[DiveShow] journey dressing switched off for this dive: " .. tostring(err))
	pcall(Journey.off, stg)
end

-- guarded call of a journey step: fn(stg, st, j, ...)
function Journey.call(stg, st, fn, a, b, c)
	local j = st.jr
	if not j then
		return
	end
	local ok, err = pcall(fn, stg, st, j, a, b, c)
	if not ok then
		Journey.fail(stg, st, err)
	end
end

-- reportAt(p) = the depth the HUD counter shows at time fraction p of the descent; gates = zone
-- entry depths this dive breaks through on screen (both from runBody)
function Journey.begin(stg, st, depth, totalScroll, quick, calm, reportAt, gates)
	if not stg.links then
		return -- the dressing failed when the stage was built: the old look
	end
	local marksOn = (not calm) and depth >= 2
	-- numbered marks: the gates, then round numbers about every eighth of the descent. Each sits
	-- at the travel `s` at which the counter reads it, so it is level with the weights' feet at
	-- exactly that moment.
	local majors = {}
	if marksOn then
		local values = {}
		if type(gates) == "table" then
			for _, m in ipairs(gates) do
				values[#values + 1] = m
			end
		end
		for i = 1, 7 do
			values[#values + 1] = Journey.round(reportAt(i / 8))
		end
		for _, v in ipairs(values) do
			if v >= 1 and v < depth then
				local lo, hi = 0, 1
				for _ = 1, 22 do
					local mid = (lo + hi) / 2
					if reportAt(mid) < v then
						lo = mid
					else
						hi = mid
					end
				end
				local s = totalScroll * depthEase(hi)
				local free = s > 6 and s < totalScroll - 12
				for _, mk in ipairs(majors) do
					if math.abs(mk.s - s) < 10 then
						free = false
					end
				end
				if free then
					majors[#majors + 1] = { s = s, text = Journey.fmt(v) }
				end
			end
		end
		table.sort(majors, function(a, b)
			return a.s < b.s
		end)
	end
	local j = {
		depth = depth,
		calm = calm,
		deep = depth >= 50,
		total = totalScroll,
		scrollNow = 0,
		majors = majors,
		marksOn = marksOn,
		marksA = 0,
		phase = 0,
		wakeKey = -1,
		surf = 1,
		surfKey = -1,
		glowTr = 1,
		stopped = false,
		stopT = 0,
		frame = 0,
		linkTr = {},
	}
	if calm then
		j.surf = j.deep and 0 or 0.6
	end
	if j.marksOn then
		local g = stg.goal
		g.text.Text = Journey.fmt(depth)
		g.tr = -1
		g.gui.Enabled = true
		Journey.fadeMark(g, 1)
	end
	st.jr = j
end

function Journey.descend(stg, st, j, p, dn, depthNow)
	j.scrollNow = j.total * dn
	j.marksA = smooth(p / 0.08)
	if j.deep then
		j.surf = 1 - smooth(p / 0.38) -- a deep dive leaves the light behind at once
	else
		j.surf = 1 - 0.6 * dn -- a Shallows dive only dims it
	end
end

function Journey.arrive(stg, st, j)
	j.stopped = true
	j.stopT = 0
	j.scrollNow = j.total
	j.marksA = 1
	if not j.calm then
		-- the wake catches the weights up and rolls past them
		j.wakeKey = 0
		for _, em in ipairs(stg.wakes) do
			em.Enabled = false
			em.Speed = NumberRange.new(9, 22)
			em:Emit(10)
		end
	end
end

-- links ride the chain's two segments (weight -> bend -> surface) and run away from the weight
function Journey.links(stg, st, j)
	local gap = Journey.GAP
	local total = Journey.LINKS * gap
	local trs = j.linkTr
	for side = 1, 2 do
		local top, mid
		if side == 1 then
			top, mid = st.cTopL, st.cMidL
		else
			top, mid = st.cTopR, st.cMidR
		end
		if top and mid then
			local far = S + CONV + Vector3.new((side == 1) and -1.2 or 1.2, 0, 0)
			local d1 = mid - top
			local d2 = far - mid
			local len1, len2 = d1.Magnitude, d2.Magnitude
			if len1 > 0.05 and len2 > 0.05 then
				local u1, u2 = d1 / len1, d2 / len2
				for i, part in ipairs(stg.links[side]) do
					local d = (i - 1) * gap + j.phase
					local pos, dir
					if d < len1 then
						pos = top + u1 * d
						dir = u1
					else
						pos = mid + u2 * (d - len1)
						dir = u2
					end
					local cf = CFrame.lookAt(pos, pos + dir)
					if i % 2 == 0 then
						cf = cf * Journey.ROLL
					end
					part.CFrame = cf
					local tr = 0
					if d < 0.9 then
						tr = 1 - d / 0.9
					elseif d > total - 7 then
						tr = clamp01((d - (total - 7)) / 7)
					end
					tr = math.floor(tr * 10 + 0.5) / 10
					local key = side * 100 + i
					if trs[key] ~= tr then
						trs[key] = tr
						part.Transparency = tr
					end
				end
			end
		end
	end
end

-- depth marks between the weights. A numbered mark is level with the weights' feet exactly when
-- the counter reads it; plain ticks in between are a speed cue; the dive's own depth settles at
-- the feet at the stop. Marks show from just under the weights to high above them, and stay out
-- of the zone label's band while a label is up.
function Journey.marks(stg, st, j, dt)
	local ticksA, goalA = j.marksA, j.marksA
	if j.stopped then
		j.stopT += dt
		ticksA *= 1 - clamp01(j.stopT / 0.25)
		goalA *= 1 - clamp01((j.stopT - 0.6) / 0.35)
		if j.stopT > 1 then
			j.marksOn = false
			ticksA, goalA = 0, 0
		end
	end
	local yref = st.wL.Y - 1.2
	local now = j.scrollNow
	local tagY = nil
	if st.kit and st.kit.tagT then
		tagY = Depths.TAG_Y + 0.4
	end
	j.frame += 1
	local frame = j.frame
	local slots = stg.marks
	if ticksA > 0 then
		for idx, mk in ipairs(j.majors) do
			local y = yref + (now - mk.s)
			if y > -8 and y < 30 then
				local slot = slots[(idx - 1) % 5 + 1]
				if slot.n ~= idx or not slot.major then
					slot.n = idx
					slot.major = true
					slot.tr = -1
					slot.part.Size = Vector3.new(4.4, 0.16, 0.16)
					slot.gui.Enabled = true
					slot.text.Text = mk.text
				end
				slot.stamp = frame
				slot.part.CFrame = CFrame.new(S.X, S.Y + y, S.Z + 0.5)
				local a = ticksA * Journey.window(y)
				if tagY then
					a *= clamp01((math.abs(y - tagY) - 2) / 2.5)
				end
				Journey.fadeMark(slot, 1 - a)
			end
		end
		local gap = Journey.TICK
		local nLo = math.max(1, math.ceil((now - (30 - yref)) / gap))
		local nHi = math.min(math.floor((now + 8 + yref) / gap), math.floor((j.total - 5) / gap), nLo + 6)
		for n = nLo, nHi do
			local slot = slots[6 + n % 7]
			if slot.n ~= n or slot.major then
				slot.n = n
				slot.major = false
				slot.tr = -1
				slot.part.Size = Vector3.new(1.5, 0.1, 0.1)
				slot.gui.Enabled = false
			end
			slot.stamp = frame
			local y = yref + (now - n * gap)
			slot.part.CFrame = CFrame.new(S.X, S.Y + y, S.Z + 0.5)
			local a = ticksA * Journey.window(y)
			if tagY then
				a *= clamp01((math.abs(y - tagY) - 2) / 2.5)
			end
			Journey.fadeMark(slot, 1 - a)
		end
	end
	for _, slot in ipairs(slots) do
		if slot.stamp ~= frame and slot.tr ~= 1 then
			Journey.fadeMark(slot, 1)
		end
	end
	local g = stg.goal
	local gy = yref + (now - j.total)
	if goalA > 0 and gy > -8 then
		g.part.CFrame = CFrame.new(S.X, S.Y + gy, S.Z + 0.5)
		Journey.fadeMark(g, 1 - goalA * Journey.window(gy))
	else
		Journey.fadeMark(g, 1)
	end
end

-- every frame, every phase (from stageStep, after the look)
function Journey.step(stg, st, j, dt)
	local sp = st.speed
	if sp > 1 and not j.calm then
		j.phase = (j.phase + math.min(30, 8 + sp * 0.07) * dt) % (2 * Journey.GAP)
	end
	Journey.links(stg, st, j)

	-- foam wake: faster and thicker with the descent speed
	local wk = 0
	if not j.calm and not j.stopped and sp >= 8 then
		wk = math.min(10, math.floor(sp / 14) + 1)
	end
	if wk ~= j.wakeKey then
		j.wakeKey = wk
		for _, em in ipairs(stg.wakes) do
			if wk == 0 then
				em.Enabled = false
			else
				local v = 18 + wk * 9
				em.Speed = NumberRange.new(v * 0.8, v * 1.15)
				em.Rate = 28 + wk * 6
				em.Enabled = true
			end
		end
	end

	-- the surface light: up behind the scene, shrinking and dimming as the dive leaves it
	local sk = math.floor(j.surf * 40 + 0.5)
	if sk ~= j.surfKey then
		j.surfKey = sk
		local s = sk / 40
		local d = 26 * (0.35 + 0.65 * s)
		stg.glow.Size = Vector3.new(d, d, d)
		stg.glow.CFrame = CFrame.new(S + Journey.SUN + Vector3.new(0, 14 * (1 - s), 0))
		j.glowTr = 1 - 0.45 * s
	end
	if stg.glow.Transparency ~= j.glowTr then
		stg.glow.Transparency = j.glowTr
	end

	if j.marksOn then
		Journey.marks(stg, st, j, dt)
	end
end

----------------------------------------------------------------------------------------
-- stage pieces
----------------------------------------------------------------------------------------

-- give a scenery piece a new size / place (called when it wraps round)
local function randomisePiece(pc)
	local r = math.random
	local near = pc.layer == 1
	local k = near and 1 or 1.75
	if near then
		pc.x = pc.side * (19.5 + r() * 5.5)
		pc.z = Depths.active and (1 + r() * 5) or (-5 + r() * 9) -- kit: in front of the hero stages
	else
		pc.x = pc.side * (15 + r() * 28)
		pc.z = -40 + r() * 9
	end
	if pc.kind == "rock" then
		local depthZ = near and (5 + r() * 3) or (3 + r() * 3)
		pc.main.Size = Vector3.new((7 + r() * 3.5) * k, (4.5 + r() * 3.5) * k, depthZ)
		pc.rot = CFrame.Angles((r() - 0.5) * 0.4, (r() - 0.5) * 0.9, (r() - 0.5) * 0.6)
		if pc.extra then
			pc.extra.Size = Vector3.new(3 + r() * 2.5, 3 + r() * 2, 3 + r() * 2.5)
			pc.exOff = CFrame.new((r() - 0.5) * 3, pc.main.Size.Y * 0.5, (r() - 0.5) * 2)
				* CFrame.Angles(r(), r(), r())
		end
	elseif pc.kind == "kelp" then
		local hgt = (10 + r() * 6) * k
		pc.main.Size = Vector3.new(1.4 * k, hgt, 0.7 * k)
		pc.rot = CFrame.Angles(0, (r() - 0.5) * 0.8, (r() - 0.5) * 0.3)
		if pc.extra then
			pc.extra.Size = Vector3.new(1.1, hgt * 0.7, 0.6)
			pc.exOff = CFrame.new(1.7, -hgt * 0.15, 0.4) * CFrame.Angles(0, 0, (r() - 0.5) * 0.35)
		end
	else -- coral: fat round heads
		local d = (4.5 + r() * 2.5) * k
		pc.main.Size = Vector3.new(d, d, d)
		pc.rot = CFrame.new()
		if pc.extra then
			local d2 = d * (0.5 + r() * 0.2)
			pc.extra.Size = Vector3.new(d2, d2, d2)
			pc.exOff = CFrame.new((r() - 0.5) * d * 0.9, d * 0.42, (r() - 0.5) * d * 0.6)
		end
	end
	pc.phase = r() * 6.28
	pc.dirty = true
end

local BUBBLE_COLUMNS = {
	{ -12, -9 },
	{ 11, -13 },
	{ 3, -22 },
}

local function respawnBubble(b)
	local cols = Depths.columns or BUBBLE_COLUMNS
	local col = cols[math.random(1, #cols)]
	b.x = col[1] + (math.random() - 0.5) * 2
	b.z = col[2] + (math.random() - 0.5) * 2
	b.y = -30 - math.random() * 22
	b.vy = 5 + math.random() * 5
	local d = 0.35 + math.random() * 0.7
	b.part.Size = Vector3.new(d, d, d)
end

local function buildWeight(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	local navy = Color3.fromRGB(26, 42, 92)
	local orange = Color3.fromRGB(255, 138, 36)
	local w, h, d = WSIZE.X, WSIZE.Y, WSIZE.Z
	local parts = {}
	local function add(pname, size, color, offset, material)
		local p = mkPart(m, pname, size, color, material, 0, nil)
		table.insert(parts, { part = p, offset = offset })
		return p
	end
	local core = add("Core", Vector3.new(w, h, d), navy, CFrame.new(), Enum.Material.SmoothPlastic)
	add("StripeA", Vector3.new(w + 0.08, h * 0.17, d + 0.08), orange, CFrame.new(0, h * 0.22, 0), Enum.Material.SmoothPlastic)
	add("StripeB", Vector3.new(w + 0.08, h * 0.17, d + 0.08), orange, CFrame.new(0, -h * 0.2, 0), Enum.Material.SmoothPlastic)
	add("Foot", Vector3.new(w * 0.8, 0.22, d * 0.8), Color3.fromRGB(14, 22, 48), CFrame.new(0, -h / 2 - 0.11, 0), Enum.Material.SmoothPlastic)
	add("Shackle", Vector3.new(0.5, 0.45, 0.5), Color3.fromRGB(150, 160, 178), CFrame.new(0, h / 2 + 0.22, 0), Enum.Material.Metal)
	m.PrimaryPart = core
	m.Parent = parent
	return { model = m, parts = parts }
end

local function placeWeight(w, pos, tilt)
	local cf = CFrame.new(pos)
	if tilt ~= 0 then
		cf = cf * CFrame.Angles(0, 0, tilt)
	end
	for _, rec in ipairs(w.parts) do
		rec.part.CFrame = cf * rec.offset
	end
end

local function buildStage()
	local model = Instance.new("Model")
	model.Name = "DiveStage"
	local stg = { model = model }
	local neon = Enum.Material.Neon
	local ball = Enum.PartType.Ball

	-- backdrop: a closed flat-colour box so the sky / pier can never show through (6 parts)
	stg.shell = {}
	local function wall(size, pos)
		local p = mkPart(model, "Shell", size, WATER_TOP, neon, 0, nil)
		p.CFrame = CFrame.new(S + pos)
		table.insert(stg.shell, p)
	end
	wall(Vector3.new(200, 170, 4), Vector3.new(0, -5, -82))
	wall(Vector3.new(200, 170, 4), Vector3.new(0, -5, 82))
	wall(Vector3.new(4, 170, 168), Vector3.new(-98, -5, 0))
	wall(Vector3.new(4, 170, 168), Vector3.new(98, -5, 0))
	wall(Vector3.new(200, 4, 168), Vector3.new(0, 78, 0))
	wall(Vector3.new(200, 4, 168), Vector3.new(0, -88, 0))

	-- scenery: two parallax layers of chunky silhouettes on both sides
	stg.scenery = {}
	local nearKinds = { "rock", "kelp", "coral", "rock" }
	for i = 1, NEAR_COUNT do
		local kind = nearKinds[(math.floor((i - 1) / 2) % #nearKinds) + 1]
		local shape = (kind == "coral") and ball or nil
		local ink = (kind == "rock" and INK_ROCK) or (kind == "kelp" and INK_KELP) or INK_CORAL
		local pc = {
			layer = 1,
			mul = 1,
			lo = NEAR_LO,
			hi = NEAR_HI,
			side = (i % 2 == 0) and 1 or -1,
			kind = kind,
			ink = ink,
			push = 0,
			pushGoal = 0,
			rot = CFrame.new(),
			exOff = CFrame.new(),
			phase = 0,
			x = 0,
			z = 0,
			y = NEAR_LO + (i - 0.5) / NEAR_COUNT * (NEAR_HI - NEAR_LO) + (math.random() - 0.5) * 4,
		}
		pc.main = mkPart(model, "Near", Vector3.new(4, 4, 4), ink, Enum.Material.SmoothPlastic, 0, shape)
		pc.extra = mkPart(model, "NearBit", Vector3.new(2, 2, 2), ink, Enum.Material.SmoothPlastic, 0, shape)
		randomisePiece(pc)
		table.insert(stg.scenery, pc)
	end
	local farKinds = { "rock", "coral", "rock", "kelp", "rock" }
	for i = 1, FAR_COUNT do
		local kind = farKinds[(math.floor((i - 1) / 2) % #farKinds) + 1]
		local shape = (kind == "coral") and ball or nil
		local ink = (kind == "rock" and INK_ROCK) or (kind == "kelp" and INK_KELP) or INK_CORAL
		local pc = {
			layer = 2,
			mul = 0.42,
			lo = FAR_LO,
			hi = FAR_HI,
			side = (i % 2 == 0) and 1 or -1,
			kind = kind,
			ink = ink,
			push = 0,
			pushGoal = 0,
			rot = CFrame.new(),
			exOff = CFrame.new(),
			phase = 0,
			x = 0,
			z = 0,
			y = FAR_LO + (i - 0.5) / FAR_COUNT * (FAR_HI - FAR_LO) + (math.random() - 0.5) * 6,
		}
		pc.main = mkPart(model, "Far", Vector3.new(6, 6, 6), ink, Enum.Material.SmoothPlastic, 0, shape)
		randomisePiece(pc)
		table.insert(stg.scenery, pc)
	end

	-- bubbles (columns; also the sheet the camera plunges through)
	stg.bubbles = {}
	for _ = 1, BUBBLE_COUNT do
		local p = mkPart(model, "Bubble", Vector3.new(0.6, 0.6, 0.6), BUBBLE, Enum.Material.SmoothPlastic, 0.45, ball)
		local b = { part = p, x = 0, y = 0, z = 0, vy = 6, ph = math.random() * 6.28 }
		respawnBubble(b)
		table.insert(stg.bubbles, b)
	end

	-- speed streaks
	stg.streaks = {}
	for _ = 1, STREAK_COUNT do
		local p = mkPart(model, "Streak", Vector3.new(0.09, 4, 0.09), MARK, neon, 1, nil)
		table.insert(stg.streaks, {
			part = p,
			x = (math.random() - 0.5) * 36,
			y = (math.random() - 0.5) * 60,
			z = -12 + math.random() * 22,
		})
	end
	stg.streaksShown = false

	-- light shafts hanging from the surface
	stg.shafts = {}
	local shaftX = { -16, -6, 7, 17 }
	local shaftZ = { -14, -20, -10, -18 }
	for i = 1, 4 do
		local p = mkPart(model, "Shaft", Vector3.new(5 + (i % 2) * 3, 60, 1.2), MARK, neon, 0.85, nil)
		table.insert(stg.shafts, {
			part = p,
			x = shaftX[i],
			y = 34,
			z = shaftZ[i],
			rot = CFrame.Angles(0, 0, ((i % 2 == 0) and 0.16 or -0.12)),
		})
	end
	stg.shaftsShown = true

	-- floating motes
	stg.motes = {}
	for _ = 1, MOTE_COUNT do
		local p = mkPart(model, "Mote", Vector3.new(0.14, 0.14, 0.14), MARK, neon, 0.35, nil)
		table.insert(stg.motes, {
			part = p,
			x = (math.random() - 0.5) * 28,
			y = (math.random() - 0.5) * 40,
			z = -6 + math.random() * 16,
			ph = math.random() * 6.28,
		})
	end

	-- surface light the chains converge on
	stg.glow = mkPart(model, "SurfaceLight", Vector3.new(30, 30, 30), Color3.fromRGB(170, 235, 255), neon, 0.62, ball)
	stg.glow.CFrame = CFrame.new(S + CONV)

	-- local weights + chains (the real ones on the pier are never touched)
	stg.weightL = buildWeight(model, "WeightL")
	stg.weightR = buildWeight(model, "WeightR")
	stg.chains = {}
	local chainColor = Color3.fromRGB(150, 165, 188)
	for i = 1, 2 do
		stg.chains[i] = {
			mkPart(model, "Chain", Vector3.new(0.26, 0.26, 4), chainColor, Enum.Material.Metal, 0, nil),
			mkPart(model, "Chain", Vector3.new(0.26, 0.26, 4), chainColor, Enum.Material.Metal, 0, nil),
		}
	end

	-- cage: 8 corner marks + 12 edge lights
	stg.nodes = {}
	for i = 1, 8 do
		stg.nodes[i] = mkPart(model, "Mark", Vector3.new(0.5, 0.5, 0.5), MARK, neon, 1, ball)
	end
	stg.edges = {}
	for i = 1, 12 do
		stg.edges[i] = mkPart(model, "EdgeLight", Vector3.new(0.16, 0.16, 1), MARK, neon, 1, nil)
	end

	-- bubble trail behind the swimmer + its eye glint
	stg.trail = {}
	for i = 1, TRAIL_COUNT do
		local p = mkPart(model, "TrailBubble", Vector3.new(0.2, 0.2, 0.2), BUBBLE, Enum.Material.SmoothPlastic, 1, ball)
		stg.trail[i] = { part = p, active = false, age = 0, life = 0.5, pos = S, d = 0.2 }
	end
	stg.glint = mkPart(model, "EyeGlint", Vector3.new(0.2, 0.2, 0.2), Color3.fromRGB(235, 255, 255), neon, 1, ball)
	local gl = Instance.new("PointLight")
	gl.Color = Color3.fromRGB(190, 245, 255)
	gl.Brightness = 1
	gl.Range = 6
	gl.Shadows = false
	gl.Enabled = false
	gl.Parent = stg.glint
	stg.glintLight = gl

	-- journey dressing (chain links, wakes, depth marks, zone tag); the old look runs without it
	local journeyOk, journeyErr = pcall(Journey.dress, stg)
	if not journeyOk then
		warn("[DiveShow] journey dressing failed: " .. tostring(journeyErr))
		stg.links = nil
	end

	-- kit dressing (zone gradient inside the shell, the gate's foam crest); the old look runs without it
	local dressed, dressErr = pcall(Depths.dress, stg)
	if not dressed then
		warn("[DiveShow] stage dressing failed: " .. tostring(dressErr))
		stg.guis = nil
		stg.grads = nil
	end

	stg.ribbon = nil -- built on the first near miss
	return stg
end

-- the 50 m current: a wide translucent band with rising chevrons and bubbles (lazy)
local function ensureRibbon(stg)
	if stg.ribbon then
		return stg.ribbon
	end
	local m = Instance.new("Model")
	m.Name = "CurrentRibbon"
	local rb = { model = m, segs = {}, chevs = {}, bubbles = {}, shown = false }
	local aqua = Color3.fromRGB(120, 230, 255)
	for i = 1, 5 do
		local p = mkPart(m, "Band", Vector3.new(9.1, 0.6, 16), aqua, Enum.Material.SmoothPlastic, 1, nil)
		rb.segs[i] = { part = p, x = (i - 3) * 9 }
	end
	local xs = { -14, -5, 5, 14 }
	for i = 1, 4 do
		local a = mkPart(m, "Arrow", Vector3.new(1.5, 0.26, 0.26), Color3.new(1, 1, 1), Enum.Material.Neon, 1, nil)
		local b = mkPart(m, "Arrow", Vector3.new(1.5, 0.26, 0.26), Color3.new(1, 1, 1), Enum.Material.Neon, 1, nil)
		rb.chevs[i] = { a = a, b = b, x = xs[i], z = -1 + (i % 2) * 3, y = (i - 1) * 1.4 }
	end
	for i = 1, 4 do
		local d = 0.3 + math.random() * 0.3
		local p = mkPart(m, "Bubble", Vector3.new(d, d, d), BUBBLE, Enum.Material.SmoothPlastic, 1, Enum.PartType.Ball)
		rb.bubbles[i] = {
			part = p,
			x = (math.random() - 0.5) * 36,
			z = -2 + (math.random() - 0.5) * 10,
			y = math.random() * 6,
			vy = 5 + math.random() * 3,
		}
	end
	m.Parent = stg.model
	stg.ribbon = rb
	return rb
end

local function hideRibbon(rb)
	rb.shown = false
	for _, sg in ipairs(rb.segs) do
		sg.part.Transparency = 1
	end
	for _, ch in ipairs(rb.chevs) do
		ch.a.Transparency = 1
		ch.b.Transparency = 1
	end
	for _, b in ipairs(rb.bubbles) do
		b.part.Transparency = 1
	end
end

local function ribbonStep(rb, st, dt)
	local visible = st.ribbonOn and st.ribbonRemain < 75
	if not visible then
		if rb.shown then
			hideRibbon(rb)
		end
		return
	end
	rb.shown = true
	local flex, flash = 0, 0
	if st.flexT then
		st.flexT += dt
		flex = 1.3 * outBack(st.flexT / 0.55, 2.4) -- shallow bowl, with a springy overshoot
		flash = math.exp(-st.flexT * 4)
	end
	local baseY = S.Y + RIBBON_Y - st.ribbonRemain
	local inv = 1 / (RIBBON_HALF * RIBBON_HALF)
	for _, sg in ipairs(rb.segs) do
		local x = sg.x
		local dip = -flex * (1 - x * x * inv)
		local slope = flex * 2 * x * inv
		sg.part.CFrame = CFrame.new(S.X + x, baseY + dip, S.Z - 2) * CFrame.Angles(0, 0, math.atan(slope))
		sg.part.Transparency = 0.7 - 0.2 * flash
	end
	for _, ch in ipairs(rb.chevs) do
		ch.y += 6.5 * dt
		if ch.y > 5.5 then
			ch.y -= 5.5
		end
		local x = ch.x
		local cy = baseY - flex * (1 - x * x * inv) + 0.7 + ch.y
		local tr = 1 - 0.8 * math.sin(math.pi * ch.y / 5.5)
		ch.a.CFrame = CFrame.new(S.X + x - 0.55, cy, S.Z + ch.z) * CHEV_L
		ch.b.CFrame = CFrame.new(S.X + x + 0.55, cy, S.Z + ch.z) * CHEV_R
		ch.a.Transparency = tr
		ch.b.Transparency = tr
	end
	for _, b in ipairs(rb.bubbles) do
		b.y += b.vy * dt
		if b.y > 6 then
			b.y = 0
			b.x = (math.random() - 0.5) * 36
			b.z = -2 + (math.random() - 0.5) * 10
		end
		local x = b.x
		b.part.CFrame = CFrame.new(S.X + x, baseY - flex * (1 - x * x * inv) + 0.4 + b.y, S.Z + b.z)
		b.part.Transparency = 0.4 + 0.6 * (b.y / 6)
	end
end

----------------------------------------------------------------------------------------
-- THE FOOD ON THE CHAIN (phase 9, Bait Shop)
-- params.bait: the confirmed food of this lift (see the header). It hangs in the kit's cage
-- (ReplicatedStorage.BaitCage: gold swivel, turquoise frame, the icon toward the camera) on a
-- short bridle between the two weights, trails sparks of its colour while the dive descends
-- (none with reduced motion), is lowered to where the cube will close during the approach and
-- is gone the moment the creature arrives. Everything here is optional: without the module,
-- without params.bait or on any error the dive carries on with the bare chain.
-- Phase 16 (no cage): the basket is gone. The bait itself hangs on the bridle: the 3D model the
-- catch animation shows (BaitCage with options.lure builds it through
-- ReplicatedStorage.Ocean.BaitModel from the owner's kit), hooked by its top, with all of the
-- basket's living motion, trail, lowering, bite and whip-away. A dive without params.bait carries
-- the kit's plain pearl lure. Food.LURE is its scale (0.8: this stage's running links are 0.46
-- wide, the kit's 0.576, so it is as big next to the chain as in the catch animation); Food.SCALE
-- stays the scale of the motion. Without BaitModel or the kit: the basket, as before.
----------------------------------------------------------------------------------------
local Food = { SCALE = 1.15, LURE = 0.8, DROP = 1.7, kit = nil, live = nil }

function Food.module()
	local kit = Food.kit
	if kit then
		return kit
	elseif kit == false then
		return nil
	end
	local ms = ReplicatedStorage:FindFirstChild("BaitCage")
	if not (ms and ms:IsA("ModuleScript")) then
		return nil -- not there (yet): look again next time
	end
	local ok, mod = pcall(require, ms)
	if ok and type(mod) == "table" and type(mod.new) == "function" and type(mod.resolve) == "function" then
		Food.kit = mod
		return mod
	end
	Food.kit = false
	warn("[DiveShow] ReplicatedStorage.BaitCage is not usable; diving without the food cage")
	return nil
end

-- the cage and its bridle go (with the chain, on cancel / exit, or when the food is taken)
function Food.finish()
	local live = Food.live
	Food.live = nil
	if live then
		pcall(function()
			live.cage:Destroy()
		end)
		pcall(function()
			live.folder:Destroy()
		end)
	end
end

function Food.begin(stg, st, bait, calm)
	Food.finish()
	local kit = Food.module()
	if not kit then
		return
	end
	local row = nil
	if bait ~= nil then
		row = kit.resolve(bait)
	end
	if not row and type(kit.lureReady) == "function" and kit.lureReady() then
		row = kit.Plain -- phase 16: a dive without food carries the plain pearl
	end
	if not row then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Food"
	local anchor = mkPart(folder, "Hook", Vector3.new(0.2, 0.2, 0.2), MARK, nil, 1)
	anchor.CFrame = CFrame.new(S + Vector3.new(0, 11 - Food.DROP, 0))
	local lines = {
		mkPart(folder, "Bridle", Vector3.new(0.07, 0.07, 1), BUBBLE, nil, 0.25),
		mkPart(folder, "Bridle", Vector3.new(0.07, 0.07, 1), BUBBLE, nil, 0.25),
	}
	folder.Parent = stg.model
	local live = { folder = folder, anchor = anchor, lines = lines, goal = nil, goalT = 0 }
	Food.live = live
	live.cage = kit.new(anchor, { scale = Food.SCALE, lure = true, lureScale = Food.LURE, reduceMotion = calm, parent = folder })
	live.cage:SetBait(row)
	live.cage:SetDescending(true)
	st.food = live
end

-- phase 10: the creature has taken the food. It is eaten out of the window; the empty basket is
-- whipped up with the chain and fades (Food.step), instead of vanishing.
function Food.take(st)
	local live = st.food
	if live and live == Food.live and not live.takenT then
		live.takenT = 0
		if live.cage.Take then
			live.cage:Take(0.1)
		end
	end
end

-- every frame (stageStep): the hook hangs under the midpoint of the two weights. The basket
-- hangs from it and lives (BaitCage, LIVING MOTION): the scroll of the scenery is the water
-- streaming past it, so it trails, rocks and settles with an overshoot when the chains stop.
function Food.step(st, dt)
	local live = st.food
	if live ~= Food.live then
		st.food = nil
		return
	end
	local cage = live.cage
	local hook = S + (st.wL + st.wR) * 0.5 - Vector3.new(0, Food.DROP, 0)
	if live.goal then
		-- lowered to where the cube closes: the cage's window ends on the cube's centre
		live.goalT = math.min(1, live.goalT + dt / 0.6)
		hook = hook:Lerp(live.goal, smooth(live.goalT))
	end
	local lineTr = 0.25
	if live.takenT then
		live.takenT += dt
		local e = live.takenT
		if e >= 0.45 then
			st.food = nil
			Food.finish()
			return
		end
		local fade = smooth((e - 0.03) / 0.3)
		if not st.calm then
			hook += Vector3.new(0, 80 * e * e, 0)
		end
		if cage.Fade then
			cage:Fade(fade)
		end
		lineTr = 0.25 + 0.75 * smooth(fade * 2.5)
	end
	live.anchor.CFrame = CFrame.new(hook)
	if cage.SetFlow then
		cage:SetFlow(Vector3.new(0, st.speed, 0))
	end
	if cage.Follow then
		cage:Follow() -- the hook moved this frame: the cage goes with it now
	end
	-- the bridle ends on the ring, wherever the basket has swung to
	local top = cage.ringTop or (hook + Vector3.new(0, 0.3 * Food.SCALE, 0))
	local foot = Vector3.new(0, WEIGHT_FOOT, 0)
	placeBar(live.lines[1], S + st.wL - foot, top, 0.07)
	placeBar(live.lines[2], S + st.wR - foot, top, 0.07)
	live.lines[1].Transparency = lineTr
	live.lines[2].Transparency = lineTr
end

----------------------------------------------------------------------------------------
-- per-run state + per-frame stage update
----------------------------------------------------------------------------------------
local function newState(calm)
	return {
		t = 0,
		speed = 0, -- scenery scroll, studs / s
		scrolled = 0,
		depthFrac = 0, -- 0..1 over 50 m: drives the water colour
		dim = 0,
		wL = Vector3.new(-WEIGHT_X, 11, 0), -- weight centres, relative to S
		wR = Vector3.new(WEIGHT_X, 11, 0),
		tilt = 0,
		slack = 0.9, -- chain wobble while unspooling; 0 = taut
		stopT = nil, -- clock since the chains snapped taut (recoil)
		ribbonOn = false,
		ribbonRemain = 999, -- studs the ribbon still has to rise before it sits under the weights
		flexT = nil,
		lookKey = nil,
		calm = calm,
		kit = nil, -- the twelve depths, when the kit is usable for this dive (see Depths.begin)
		jr = nil, -- the journey dressing of this dive (see Journey.begin)
		cTopL = nil, -- chain polylines of this frame (weight end, bend), for the running links
		cMidL = nil,
		cTopR = nil,
		cMidR = nil,
		food = nil, -- the food cage of this dive (see Food.begin)
	}
end

-- water colour, shell, silhouettes and Lighting (only when something actually changed)
local function applyLook(stg, st)
	if st.kit then
		-- zone palettes (the twelve depths); on any error the old look below takes over for good
		local ok, err = pcall(Depths.applyLook, stg, st, st.kit)
		if ok then
			return
		end
		Depths.fail(stg, st, err)
	end
	local key = math.floor(st.depthFrac * 60 + 0.5) + math.floor(st.dim * 40 + 0.5) * 1000
	if key == st.lookKey then
		return
	end
	st.lookKey = key
	local water = WATER_TOP:Lerp(WATER_DEEP, st.depthFrac)
	local bg = water:Lerp(BLACK, 0.45 * st.dim)
	applyLighting(bg, st.dim)
	for _, p in ipairs(stg.shell) do
		p.Color = bg
	end
	for _, pc in ipairs(stg.scenery) do
		local c = bg:Lerp(pc.ink, (pc.layer == 1) and 0.82 or 0.42)
		pc.main.Color = c
		if pc.extra then
			pc.extra.Color = c
		end
	end
	stg.glow.Transparency = math.min(1, 0.62 + 0.26 * st.depthFrac + 0.1 * st.dim)
end

local function stageStep(stg, st, dt)
	st.t += dt
	local t = st.t
	local speed = st.speed
	st.scrolled += speed * dt

	-- scenery scrolls up and wraps
	for _, pc in ipairs(stg.scenery) do
		local moved = pc.dirty
		if speed > 0 then
			pc.y += speed * dt * pc.mul
			if pc.y > pc.hi then
				randomisePiece(pc)
				pc.y = pc.lo - math.random() * 6
			end
			moved = true
		end
		if pc.push ~= pc.pushGoal then
			local d = pc.pushGoal - pc.push
			local stepv = dt / 0.4
			if math.abs(d) <= stepv then
				pc.push = pc.pushGoal
			elseif d > 0 then
				pc.push += stepv
			else
				pc.push -= stepv
			end
			moved = true
		end
		if moved or pc.kind == "kelp" then
			pc.dirty = false
			local px = pc.x + pc.side * smooth(pc.push) * 11
			local cf = CFrame.new(S.X + px, S.Y + pc.y, S.Z + pc.z) * pc.rot
			if pc.kind == "kelp" then
				cf = cf * CFrame.Angles(0, 0, math.sin(t * 1.2 + pc.phase) * 0.08)
			end
			pc.main.CFrame = cf
			if pc.extra then
				pc.extra.CFrame = cf * pc.exOff
			end
		end
	end

	-- bubbles
	for _, b in ipairs(stg.bubbles) do
		b.y += (b.vy + speed * 0.9) * dt
		if b.y > 36 then
			respawnBubble(b)
		end
		b.part.CFrame = CFrame.new(S.X + b.x + math.sin(t * 3 + b.ph) * 0.35, S.Y + b.y, S.Z + b.z)
	end

	-- speed streaks
	local sAlpha = math.clamp((speed - 22) / 55, 0, 1)
	if sAlpha > 0 or stg.streaksShown then
		stg.streaksShown = sAlpha > 0
		local len = math.min(12, 2 + speed * 0.075)
		for i, s in ipairs(stg.streaks) do
			if sAlpha > 0 and (not st.calm or i % 2 == 0) then
				s.y += speed * 1.8 * dt
				if s.y > 32 then
					s.y = -32 - math.random() * 14
					s.x = (math.random() - 0.5) * 36
					s.z = -12 + math.random() * 22
				end
				s.part.Size = Vector3.new(0.09, len, 0.09)
				s.part.CFrame = CFrame.new(S.X + s.x, S.Y + s.y, S.Z + s.z)
				s.part.Transparency = 1 - 0.6 * sAlpha
			else
				s.part.Transparency = 1
			end
		end
	end

	-- light shafts stay with the surface: they rise away and fade as we go down
	local shA = math.clamp(1 - st.scrolled / 90, 0, 1)
	if shA > 0 or stg.shaftsShown then
		stg.shaftsShown = shA > 0
		for _, sh in ipairs(stg.shafts) do
			sh.part.Transparency = 1 - 0.16 * shA
			sh.part.CFrame = CFrame.new(S.X + sh.x, S.Y + sh.y + st.scrolled * 0.55, S.Z + sh.z) * sh.rot
		end
	end

	-- motes
	for _, m in ipairs(stg.motes) do
		m.y += (0.5 + speed * 0.75) * dt
		if m.y > 22 then
			m.y = -22
			m.x = (math.random() - 0.5) * 28
			m.z = -6 + math.random() * 16
		end
		m.part.CFrame = CFrame.new(S.X + m.x + math.sin(t * 0.7 + m.ph) * 0.6, S.Y + m.y, S.Z + m.z)
	end

	-- weights + chains
	placeWeight(stg.weightL, S + st.wL, st.tilt)
	placeWeight(stg.weightR, S + st.wR, -st.tilt)
	local slack = st.slack
	for i = 1, 2 do
		local w = (i == 1) and st.wL or st.wR
		local sideX = (i == 1) and -1 or 1
		local top = S + w + Vector3.new(0, CHAIN_TOP, 0)
		local far = S + CONV + Vector3.new(sideX * 1.2, 0, 0)
		local mid = top:Lerp(far, 0.3)
		if slack > 0.001 then
			mid += Vector3.new(math.sin(t * 9 + i * 2) * slack, 0, math.cos(t * 7.3 + i) * slack * 0.6)
		end
		placeBar(stg.chains[i][1], top, mid, 0.26)
		placeBar(stg.chains[i][2], mid, far, 0.26)
		if i == 1 then
			st.cTopL, st.cMidL = top, mid
		else
			st.cTopR, st.cMidR = top, mid
		end
	end

	if st.food and not pcall(Food.step, st, dt) then
		st.food = nil
		Food.finish() -- a broken cage never breaks the dive
	end

	if stg.ribbon then
		ribbonStep(stg.ribbon, st, dt)
	end

	if st.kit then
		Depths.call(stg, st, Depths.step, dt) -- hero stage motions, silhouette fade, gate burst
	end
	applyLook(stg, st)
	if st.jr then
		Journey.call(stg, st, Journey.step, dt) -- running links, wakes, depth marks, surface light
	end
end

-- weights hanging on taut chains: recoil after the stop + a slow sway
local function hangWeights(st, dt)
	local rec = 0
	if st.stopT then
		st.stopT += dt
		rec = 0.45 * math.exp(-6 * st.stopT) * math.sin(20 * st.stopT)
	end
	local sway = math.sin(st.t * 1.4) * 0.05
	st.wL = Vector3.new(-WEIGHT_X, rec + sway, 0)
	st.wR = Vector3.new(WEIGHT_X, rec - sway, 0)
	st.tilt = math.sin(st.t * 1.1) * 0.02 + rec * 0.1
end

local function trailEmit(stg, pos, d)
	local best, bestAge = nil, -1
	for _, b in ipairs(stg.trail) do
		if not b.active then
			best = b
			break
		end
		if b.age > bestAge then
			best = b
			bestAge = b.age
		end
	end
	if not best then
		return
	end
	best.active = true
	best.age = 0
	best.life = 0.5 + math.random() * 0.25
	best.pos = pos + Vector3.new((math.random() - 0.5) * 0.4, (math.random() - 0.5) * 0.4, (math.random() - 0.5) * 0.4)
	best.d = d
end

local function trailStep(stg, dt)
	for _, b in ipairs(stg.trail) do
		if b.active then
			b.age += dt
			local u = b.age / b.life
			if u >= 1 then
				b.active = false
				b.part.Transparency = 1
			else
				b.pos += Vector3.new(0, 1.6 * dt, 0)
				local d = math.max(0.03, b.d * (1 - 0.6 * u))
				b.part.Size = Vector3.new(d, d, d)
				b.part.CFrame = CFrame.new(b.pos)
				b.part.Transparency = 0.35 + 0.65 * u
			end
		end
	end
end

local function hideMarks(stg)
	for _, p in ipairs(stg.nodes) do
		p.Transparency = 1
	end
	for _, p in ipairs(stg.edges) do
		p.Transparency = 1
	end
	for _, b in ipairs(stg.trail) do
		b.active = false
		b.part.Transparency = 1
	end
	stg.glint.Transparency = 1
	stg.glintLight.Enabled = false
end

-- put the reusable stage back to "top of the dive"
local function resetStage(stg, st)
	hideMarks(stg)
	pcall(Depths.oldLook, stg) -- every dive starts from the pre-kit look; Depths.begin dresses it again
	pcall(Journey.off, stg)
	if stg.ribbon then
		hideRibbon(stg.ribbon)
	end
	for _, pc in ipairs(stg.scenery) do
		pc.push = 0
		pc.pushGoal = 0
		pc.dirty = true
	end
	-- the sheet of bubbles the camera plunges through
	for _, b in ipairs(stg.bubbles) do
		b.x = (math.random() - 0.5) * 26
		b.y = 13 + math.random() * 9
		b.z = 4 + math.random() * 18
		b.vy = 10 + math.random() * 8
		local d = 0.6 + math.random() * 1.3
		b.part.Size = Vector3.new(d, d, d)
	end
	for _, s in ipairs(stg.streaks) do
		s.y = (math.random() - 0.5) * 60
		s.part.Transparency = 1
	end
	stg.streaksShown = false
	stg.shaftsShown = true
	st.lookKey = nil
end

local function ensureStage()
	if stage and stage.model then
		local ok = pcall(function()
			stage.model.Parent = localFolder()
		end)
		if ok then
			return stage
		end
		stage = nil -- somebody destroyed it: rebuild
	end
	stage = buildStage()
	stage.model.Parent = localFolder()
	return stage
end

local function hideStage()
	if stage and stage.model then
		pcall(function()
			stage.model.Parent = nil
		end)
	end
end

----------------------------------------------------------------------------------------
-- camera + teardown
----------------------------------------------------------------------------------------
local function camFollow(_dt)
	if (camLook - camPos).Magnitude < 0.01 then
		return nil
	end
	return CFrame.lookAt(camPos, camLook), camFov
end

local function teardown()
	if watchConn then
		watchConn:Disconnect()
		watchConn = nil
	end
	if followOn then
		followOn = false
		CameraRig.follow(nil)
	end
	pcall(Depths.finish) -- hero stages back to the cache, zone music fades out
	Food.finish() -- the food cage goes with the chain
	restoreLighting()
	hideStage()
	running = false
end

-- Safety net: once run() has handed the cube over, the stage and the underwater Lighting stay
-- up until exit(). If the camera leaves for the surface before anyone calls exit(), do it.
local function startWatch()
	if watchConn then
		watchConn:Disconnect()
		watchConn = nil
	end
	watchConn = RunService.RenderStepped:Connect(function()
		local cam = Workspace.CurrentCamera
		if cam and cam.CFrame.Position.Y > S.Y + 150 then
			DiveShow.exit()
		end
	end)
end

-- Studio-only inspection hold (see the header): 7 s of nothing but waiting, the stage, the
-- weights and the camera exactly as they are. Returns the seconds held, or nil when the run was
-- cancelled meanwhile.
local function studioFreeze(gen)
	local f0 = os.clock()
	while os.clock() - f0 < 7 do
		RunService.RenderStepped:Wait()
		if generation ~= gen then
			return nil
		end
	end
	return os.clock() - f0
end

----------------------------------------------------------------------------------------
-- the show
----------------------------------------------------------------------------------------
local function runBody(params, gen)
	local hooks = params.hooks
	if type(hooks) ~= "table" then
		hooks = {}
	end
	local depth = math.max(0, tonumber(params.depth) or 0)
	local depthLuck = tonumber(params.depthLuck) or 1
	local quick = params.quick == true
	local calm = CameraRig.reducedMotion == true
	local getResult = params.getResult
	local freezeAt = nil -- Studio-only inspection hold
	if RunService:IsStudio() then
		local f = Ocean:GetAttribute("DiveFreeze")
		if type(f) == "number" and f >= 0 then
			freezeAt = f
		end
	end

	local function poll()
		if type(getResult) ~= "function" then
			return nil
		end
		local ok, r = pcall(getResult)
		if ok and type(r) == "table" then
			return r
		end
		return nil
	end

	local stg = ensureStage()
	local st = newState(calm)
	resetStage(stg, st)
	saveLighting()
	-- phase 9: the confirmed food rides down on the chain (optional, see Food)
	if not pcall(Food.begin, stg, st, params.bait, calm) then
		st.food = nil
		Food.finish()
	end

	local crossDur = quick and 0.2 or TIMING.cross
	-- params.descendSeconds: a deep dive takes longer so every zone on the way down is seen
	local descendDur = quick and 0.5 or math.clamp(tonumber(params.descendSeconds) or TIMING.descend, 0.5, 15)
	local totalScroll = scrollFor(depth) * (quick and 0.5 or 1)
	local cruise = totalScroll * VMAX / descendDur -- studs / s at full speed

	-- the twelve depths: hero stages, zone palette, zone music (all optional, see Depths)
	do
		local ok, err = pcall(Depths.begin, stg, st, depth, quick, calm, totalScroll, params.firstVisit == true, hooks)
		if not ok then
			Depths.fail(stg, st, err)
		end
	end
	-- the depth the HUD counter (hooks.onDepth) and the depth marks show at time fraction p of the
	-- descent: with the kit it follows the landmarks on screen (see Depths.plan), else depth x ease
	local depthPlan = st.kit and st.kit.segs or nil
	local function reportAt(p)
		if p >= 1 then
			return depth
		end
		if depthPlan then
			local ok, v = pcall(Depths.reported, depthPlan, p, depth)
			if ok and type(v) == "number" and v == v then
				return v
			end
			depthPlan = nil
		end
		return depth * depthEase(p)
	end
	-- the journey down: running chain links, wakes, depth marks (optional, see Journey)
	do
		local ok, err = pcall(Journey.begin, stg, st, depth, totalScroll, quick, calm, reportAt, st.kit and st.kit.gates or nil)
		if not ok then
			Journey.fail(stg, st, err)
		end
	end

	-- the 50 m current only shows when this dive stops just short of it
	local gate = Config.nextGate(depth)
	local nearMiss = gate ~= nil and (gate.depth - depth) <= T.nearMissMeters
	if nearMiss then
		ensureRibbon(stg)
		st.ribbonOn = true
		st.ribbonRemain = totalScroll
	end

	------------------------------------------------------------------------------------
	-- 1. CROSS: cut under the wipe, plunge through a sheet of bubbles
	------------------------------------------------------------------------------------
	local camA = calm and Vector3.new(0, 15, 23) or Vector3.new(0, 27, 27)
	local lookA = calm and Vector3.new(0, 5, -1) or Vector3.new(0, 10, -2)
	camPos = S + camA
	camLook = S + lookA
	camFov = 74
	CameraRig.set(CFrame.lookAt(camPos, camLook), camFov)
	CameraRig.follow(camFollow)
	followOn = true
	stageStep(stg, st, 0)

	fire(hooks, "onPhase", "cross")
	fire(hooks, "onWipe", crossDur)
	Depths.call(stg, st, Depths.cut) -- onZone for the stage the cut opens on
	Sfx.play("bubble")
	if generation ~= gen then
		return nil
	end

	local t0 = os.clock()
	while true do
		local dt = RunService.RenderStepped:Wait()
		if generation ~= gen then
			return nil
		end
		dt = math.min(dt, 0.1)
		local a = math.min(1, (os.clock() - t0) / crossDur)
		local e = smooth(a)
		camPos = S + camA:Lerp(CAM_CHASE_POS, e) + swayVec(st.t, calm) * e
		camLook = S + lookA:Lerp(CAM_CHASE_LOOK, e)
		camFov = lerp(74, 70, e)
		local wy = 11 * (1 - a) * (1 - a) -- the weights lead; the camera catches them up
		if not calm then
			-- ... but only part of the way: they are still high in frame when the descent starts
			wy = Journey.TOP + (11 - Journey.TOP) * (1 - a) * (1 - a)
		end
		st.wL = Vector3.new(-WEIGHT_X, wy, 0)
		st.wR = Vector3.new(WEIGHT_X, wy, 0)
		st.speed = cruise * (0.5 + 0.5 * a)
		Depths.call(stg, st, Depths.cross, a)
		stageStep(stg, st, dt)
		if a >= 1 then
			break
		end
	end

	------------------------------------------------------------------------------------
	-- 2. DESCEND: scenery rushes up, luck climbs, slows in the last 15%
	------------------------------------------------------------------------------------
	fire(hooks, "onPhase", "descend")
	Sfx.play("whoosh")
	CameraRig.punch(5, 0.35)
	if generation ~= gen then
		return nil
	end

	-- phases are chained on one clock so the beats land on the contract timings (a hitch may
	-- eat at most 0.1 s of the next phase)
	t0 = math.max(t0 + crossDur, os.clock() - 0.1)
	while true do
		local dt = RunService.RenderStepped:Wait()
		if generation ~= gen then
			return nil
		end
		dt = math.min(dt, 0.1)
		local p = math.min(1, (os.clock() - t0) / descendDur)
		local dn = depthEase(p)
		local depthNow = reportAt(p) -- what the counter shows (matches the scenery; ends on `depth`)
		local luckNow = 1
		if depth > 0 then
			luckNow = 1 + (depthLuck - 1) * (depthNow / depth)
		end
		fire(hooks, "onDepth", depthNow, luckNow, Depths.zoneName(depthNow) or Config.zoneForDepth(depthNow).name)

		st.speed = totalScroll * depthRate(p) / descendDur
		st.depthFrac = clamp01(depthNow / 50)
		st.ribbonRemain = (1 - dn) * totalScroll
		local c = smooth((p - (1 - SLOW)) / SLOW) -- 0 until the last 15%, then 0 -> 1
		st.slack = 0.9 * (1 - c)
		local jx = math.sin(st.t * 31) * 0.05 * (1 - c)
		local lead, chase, sx = 0, 0, 0
		st.tilt = math.sin(st.t * 23) * 0.015 * (1 - c)
		if not calm then
			-- the journey down: the weights plunge through the frame ahead of the camera, hang low
			-- while it chases them, and come back up to their place as everything slows down
			lead = Journey.lead(p) + math.sin(st.t * 2.3) * 0.3 * (1 - c)
			chase = 0.55 * smooth(p / 0.45) * lead
			sx = math.sin(st.t * 5.3) * 0.2 * (1 - c)
			st.tilt += math.sin(st.t * 5.3 + 0.9) * 0.05 * (1 - c)
		end
		st.wL = Vector3.new(-WEIGHT_X + jx + sx, lead, 0)
		st.wR = Vector3.new(WEIGHT_X - jx + sx, lead, 0)

		camPos = S + CAM_CHASE_POS:Lerp(CAM_CLOSE_POS, c) + swayVec(st.t, calm) + Vector3.new(0, 0.4 * chase, 0)
		camLook = S + CAM_CHASE_LOOK:Lerp(CAM_CLOSE_LOOK, c) + Vector3.new(0, chase, 0)
		local rush = calm and 0 or 5 * math.sin(math.pi * clamp01(p / 0.9))
		camFov = 70 + rush - 2 * c

		Depths.call(stg, st, Depths.descend, p, dn) -- landmarks scroll past, palette blends
		Journey.call(stg, st, Journey.descend, p, dn, depthNow)
		stageStep(stg, st, dt)
		if freezeAt and freezeAt < 1 and p >= freezeAt then
			freezeAt = nil
			local held = studioFreeze(gen)
			if not held then
				return nil
			end
			t0 += held
		end
		if p >= 1 then
			break
		end
	end

	-- chains snap taut
	st.speed = 0
	st.slack = 0
	st.stopT = 0
	st.ribbonRemain = 0
	if st.food then
		pcall(function()
			st.food.cage:SetDescending(false) -- the trail belongs to the descent
		end)
	end
	Depths.call(stg, st, Depths.arrive) -- destination stage settled, destination palette
	Journey.call(stg, st, Journey.arrive) -- the dive's own depth mark settles at the weights
	Sfx.play("thud")
	CameraRig.shake(0.3, 0.28)
	if nearMiss then
		st.flexT = 0 -- the current flexes into a bowl under the weights
		fire(hooks, "onGate", "nearMiss", gate)
	end
	if generation ~= gen then
		return nil
	end
	if freezeAt and freezeAt < 2 then
		freezeAt = nil
		stageStep(stg, st, 0)
		if not studioFreeze(gen) then
			return nil
		end
	end

	------------------------------------------------------------------------------------
	-- hold: wait (taut chains, bubbles, slow drift) until the server result is known
	------------------------------------------------------------------------------------
	local result = poll()
	local held = false
	if not result then
		held = true
		local timeout = tonumber(params.resultTimeout) or 6
		local h0 = os.clock()
		while not result do
			local dt = RunService.RenderStepped:Wait()
			if generation ~= gen then
				return nil
			end
			dt = math.min(dt, 0.1)
			hangWeights(st, dt)
			local drift = calm and ZERO or Vector3.new(math.sin(st.t * 0.5) * 0.6, math.sin(st.t * 0.37) * 0.3, 0)
			camPos = S + CAM_CLOSE_POS + drift
			camLook = S + CAM_CLOSE_LOOK
			camFov = 68
			stageStep(stg, st, dt)
			result = poll()
			if not result and os.clock() - h0 >= timeout then
				return nil -- run() cleans up
			end
		end
	end

	------------------------------------------------------------------------------------
	-- 3. APPROACH: corner marks bloom, the silhouette swims up to the cage
	------------------------------------------------------------------------------------
	local tier = math.clamp(math.floor(tonumber(result.tier) or 1), 1, 6)
	if result.quick == false then
		quick = false
	end
	local approachDur = quick and 0.45 or (TIMING.approach[tier] or TIMING.approach[1])
	local formDur = quick and 0.3 or TIMING.form

	-- phase 7: size and mutation of the catch (params win, else the result's own fields)
	local sizeName = (type(params.size) == "string") and params.size or result.size
	local mutation = (type(params.mutation) == "string") and params.mutation or result.mutation
	if type(sizeName) ~= "string" then
		sizeName = nil
	end
	if type(mutation) ~= "string" then
		mutation = nil
	end
	local cube = CubeView.new(result.speciesId, { size = sizeName, mutation = mutation, tier = tier })
	activeCube = cube
	local size = cube.size
	local half = size / 2
	local cage = S + Vector3.new(0, -(1.9 + 1.1 * size), 0)
	cube:setCFrame(CFrame.new(cage)) -- identity orientation: cube +X = world +X
	if st.food then
		-- the food is lowered into the cage (its middle on the cube's centre)
		st.food.goal = cage + Vector3.new(0, tonumber(st.food.cage.hang) or 1.22 * Food.SCALE, 0)
	end
	if params.reveal == true then
		-- Phase 13 (the catch reveal): OceanReveal plays the encounter in its own scene, so there is
		-- no swim-in, no forming and no odds here. The finished cube is handed over at the landing;
		-- the caller starts the shot and calls exit().
		pcall(function()
			cube:setFishFree(nil)
		end)
		cube:setScale(1)
		cube:setWater(1)
		cube:setSilhouette(0)
		cube:setFishTransparency(0)
		cube:step(0)
		fire(hooks, "onPhase", "done")
		if generation ~= gen then
			return nil
		end
		return cube
	end
	-- canonical rest heading of the fish (CubeView.FACING, +X by default). The whole swim-up is
	-- mirrored in X with it, so flipping that one constant flips the choreography consistently.
	local F = (CubeView.FACING == -1) and -1 or 1
	local faceAxis = Vector3.new(F, 0, 0)
	cube:setWater(0)
	cube:setSilhouette(1)

	local flen = FishFactory.length(result.speciesId, sizeName, tier) -- (phase 17) the copy's rarity, not the species'
	if type(FishFactory.lengthOf) == "function" then
		flen = FishFactory.lengthOf(cube.fish) -- the size it was really built with
	end
	if type(flen) ~= "number" or flen ~= flen or flen <= 0 then
		flen = size * 0.6
	end
	local eyeL = cube.fish:FindFirstChild("EyeL", true)
	local eyeR = cube.fish:FindFirstChild("EyeR", true)
	if not (eyeL and eyeR and eyeL:IsA("BasePart") and eyeR:IsA("BasePart")) then
		eyeL, eyeR = nil, nil
	end

	-- swim path, relative to the cage: far, deep and to the right; an S-curve (veer right, long
	-- left sweep, hook in front of the camera) into one tight circle, settling nose toward +X
	local ps = quick and 0.5 or 1
	local function jit(v, k)
		return v + Vector3.new((math.random() - 0.5) * k, (math.random() - 0.5) * k, (math.random() - 0.5) * k)
	end
	-- phase 10 (the bite): the swim-in no longer ends in a tight circle. It ends in front of the
	-- food with the nose toward it; then, along that line: creep up and nose the bait, back off
	-- with the nose up, strike through it. `nose` distances are from the nose to the food.
	local halfLen = flen * 0.5
	local noseFar = (2.6 + 0.3 * flen) * ps -- where it stops and looks
	local noseTouch = math.min(0.95, noseFar * 0.5) -- the nose at the basket
	local noseBack = math.min(noseFar, (1.6 + 0.35 * flen) * ps) -- backed off, coiled
	local P0 = Vector3.new(28, -24, -24) * ps
	local P1 = jit(Vector3.new(17, -17, -18) * ps, 2 * ps)
	local P2 = jit(Vector3.new(5, -10.5, -20) * ps, 2 * ps)
	local P3 = jit(Vector3.new(-6, -5.5, -14) * ps, 1.5 * ps)
	local P4 = Vector3.new(-9.5, -2.2, -7.5) * ps
	local PE = Vector3.new(-(halfLen + noseFar), 0, 0) -- in front of the food, heading +X
	-- (a bigger creature stops further out: the last sweep moves out with it, and rounds into
	-- the line of the strike instead of hooking in front of the camera)
	local out = Vector3.new(math.min(0, PE.X + 4.1 * ps), 0, 0)
	P3 += out
	P4 += out
	local P5 = PE + Vector3.new(-4.5, -0.9, -2.2) * ps
	local dirE = Vector3.new(1, 0, 0)
	local pts = {
		P0 + (P0 - P1),
		P0,
		P1,
		P2,
		P3,
		P4,
		P5,
		PE,
		P5 + dirE * (2 * (PE - P5).Magnitude),
	}
	local segs = #pts - 3
	local pathLen = 0
	for i = 2, #pts - 2 do
		pathLen += (pts[i + 1] - pts[i]).Magnitude
	end

	local function swimIn(a)
		local x = clamp01(a / APPROACH_SPLIT)
		local hump = (1 - math.cos(math.pi * x ^ 1.4)) * 0.5 -- builds speed, then brakes
		local u = clamp01(0.7 * hump + 0.3 * x)
		local f = u * segs
		local i = math.min(segs - 1, math.floor(f))
		return catmull(pts[i + 1], pts[i + 2], pts[i + 3], pts[i + 4], f - i)
	end
	-- the beats in front of the food: keys { u, nose distance, speed } joined by cubic Hermite
	-- curves (C1: no beat starts or stops dead). u runs 0..1 over the rest of the approach.
	local duelT = (1 - APPROACH_SPLIT) * approachDur
	local duel = nil
	local uHold, uBack = 0, 1 -- where the coil starts / where the strike starts
	if duelT >= 0.6 then
		local us = math.clamp(0.24 / duelT, 0.12, 0.3)
		local uc = 0.4 * (1 - us)
		uHold = 0.5 * (1 - us)
		uBack = 1 - us
		-- it arrives at the speed the swim-in really ends with
		local v0 = -(swimIn(APPROACH_SPLIT).X - swimIn(APPROACH_SPLIT - 0.002).X) / 0.002 * (1 - APPROACH_SPLIT)
		v0 = math.clamp(v0, -3 * (noseFar - noseTouch) / uc, 0)
		duel = {
			{ 0, noseFar, v0 },
			{ uc, noseTouch, 0 },
			{ uHold, noseTouch + 0.08, 0 },
			{ uBack, noseBack, 0 },
			{ 1, 0, -2.5 * noseBack / us },
		}
	end
	local function noseAt(u)
		if not duel then
			return noseFar * (1 - u * u) -- a quick lift: straight in, fastest at the bait
		end
		local k = 1
		while k < #duel - 1 and u >= duel[k + 1][1] do
			k += 1
		end
		local p, q = duel[k], duel[k + 1]
		local h = q[1] - p[1]
		local x = clamp01((u - p[1]) / h)
		local x2, x3 = x * x, x * x * x
		return (2 * x3 - 3 * x2 + 1) * p[2] + (x3 - 2 * x2 + x) * h * p[3] + (-2 * x3 + 3 * x2) * q[2] + (x3 - x2) * h * q[3]
	end
	local function fishRel0(a)
		if a < APPROACH_SPLIT then
			return swimIn(a)
		end
		local u = clamp01((a - APPROACH_SPLIT) / (1 - APPROACH_SPLIT))
		return Vector3.new(-(halfLen + noseAt(u)), 0, 0)
	end
	local function fishRel(a)
		local v = fishRel0(a)
		return Vector3.new(v.X * F, v.Y, v.Z)
	end

	-- "1 in N": eased geometric climb, slower at the end, final value lands at the end.
	-- (phase 17) N = the odds of EXACTLY this copy (Result.oddsN: its species, 1 in 6, x its rolled
	-- rarity x size x mutation x earnings roll), the number the catch reveal lands on; `oneIn` only
	-- from a server that sends no oddsN. Below 100 the final value keeps its decimals.
	local N = tonumber(result.oddsN) or tonumber(result.oneIn) or 1
	if N ~= N or N < 1 then
		N = 1
	end
	local exactN = math.min(N, 1e15)
	N = math.floor(exactN + 0.5)
	local K = math.clamp(math.floor(7 + 2.2 * math.log10(N + 1)), 8, 14)
	local seq = {}
	local lastV = 0
	for i = 0, K do
		local v = math.floor(N ^ (i / K) + 0.5)
		if v > lastV then
			seq[#seq + 1] = v
			lastV = v
		end
	end
	if seq[#seq] ~= N then
		seq[#seq + 1] = N
	end
	if #seq < 2 then
		seq = { 1, N }
	end
	if exactN < 100 then
		seq[#seq] = exactN
	end
	local nSeq = #seq
	local nextTick = 1
	-- the counter starts ~0.3 s in (the marks bloom first; the HUD swaps its luck pill for the
	-- odds read-out a beat after the phase begins) and always lands exactly at the end
	local tickLead = math.clamp(0.3 / approachDur, 0.1, 0.45)

	-- clear the murk on the right so the silhouette is never hidden behind foreground rock
	for _, pc in ipairs(stg.scenery) do
		if pc.layer == 1 and pc.side == F then
			pc.pushGoal = 1
		end
	end

	local camStartPos, camStartLook, camStartFov = camPos, camLook, camFov
	local orbitDist = calm and 22 or 25
	local orbitH = calm and 10 or 11.5
	local yawMax = calm and 0 or math.rad(-25) * F -- orbit away from the side the fish comes from

	local stagger = math.min(0.045, approachDur * 0.04)
	local popDur = math.min(0.24, approachDur * 0.35)
	local vref = pathLen / (APPROACH_SPLIT * approachDur)
	local roll, rollGoal = 0, 0
	local prevHead = nil
	local prevPos = nil
	local trailAcc = 0
	local circleCue = false
	local nudged = false
	local fishCF = CFrame.lookAt(cage + P0, cage + P1)

	fire(hooks, "onPhase", "approach")
	fire(hooks, "onLetters", 0)
	Sfx.play("bubble", { volume = 0.7, pitch = 0.8 })
	if generation ~= gen then
		return nil
	end

	if held then
		t0 = os.clock()
	else
		t0 = math.max(t0 + descendDur, os.clock() - 0.1)
	end
	while true do
		local dt = RunService.RenderStepped:Wait()
		if generation ~= gen then
			return nil
		end
		dt = math.min(dt, 0.1)
		local e = os.clock() - t0
		local a = math.min(1, e / approachDur)

		-- odds + letters
		while nextTick <= nSeq and a >= tickLead + (1 - tickLead) * ((nextTick - 1) / (nSeq - 1)) ^ 1.6 do
			fire(hooks, "onOdds", seq[nextTick], nextTick == nSeq)
			nextTick += 1
		end
		fire(hooks, "onLetters", 0.9 * a ^ 1.15)

		-- corner marks: bloom wide with a pop, then tighten round the animal
		local tighten = smooth((a - 0.45) / 0.55)
		local spread = (2.2 - 1.2 * tighten) * (1 + 0.03 * math.sin(st.t * 5) * (1 - tighten))
		for i = 1, 8 do
			local pop = outBack((e - (i - 1) * stagger) / popDur, 2.2)
			if pop > 0.001 then
				local c = CORNERS[i]
				local base = (i <= 4) and 0.55 or 0.4
				local d = math.max(0.03, base * pop * (1 + 0.1 * math.sin(st.t * 8 + i)))
				local part = stg.nodes[i]
				part.Size = Vector3.new(d, d, d)
				part.CFrame = CFrame.new(cage + Vector3.new(c[1], c[2], c[3]) * (half * spread))
				part.Transparency = 0
			end
		end

		-- the swimmer
		local rel = fishRel(a)
		local dvec = fishRel(math.min(1, a + 0.008)) - fishRel(math.max(0, a - 0.008))
		local head = faceAxis
		if dvec.Magnitude > 1e-4 then
			head = dvec.Unit
		end
		local settle = 0
		if a >= APPROACH_SPLIT then
			-- in front of the food it keeps its nose on it: backing off never turns it round. It
			-- lifts its nose as it coils and levels out as it strikes.
			settle = 1
			head = faceAxis
			if duel and a < 1 and not calm then
				local u = (a - APPROACH_SPLIT) / (1 - APPROACH_SPLIT)
				local coil
				if u < uBack then
					coil = smooth((u - uHold) / (uBack - uHold))
				else
					coil = 1 - smooth((u - uBack) / (0.6 * (1 - uBack)))
				end
				if coil > 0 then
					head = (faceAxis * math.cos(0.15 * coil) + Vector3.new(0, math.sin(0.15 * coil), 0)).Unit
				end
				if not nudged and u >= 0.4 * uBack then
					nudged = true -- the nose meets the basket: it swings
					if st.food and st.food.cage.Kick then
						pcall(st.food.cage.Kick, st.food.cage, faceAxis * 2.2)
					end
				end
			end
		end
		local pos = cage + rel
		local speedNorm = 0
		if dt > 0 then
			if prevHead then
				local turn = (prevHead.Z * head.X - prevHead.X * head.Z) / dt
				rollGoal = math.clamp(turn * 0.25, -0.8, 0.8) * (1 - settle) -- bank into the turn
			end
			if prevPos then
				speedNorm = clamp01((pos - prevPos).Magnitude / dt / (1.6 * vref))
			end
		end
		roll += (rollGoal - roll) * math.min(1, dt * 9)
		prevHead = head
		prevPos = pos
		fishCF = CFrame.lookAt(pos, pos + head) * CFrame.Angles(0, 0, roll)

		local sc = 0.5 + 0.5 * smooth(a / 0.5) -- small in the murk, full size at the cage
		cube:setFishFree(fishCF)
		cube:setSwim(1.2 + 3.3 * speedNorm, sc) -- tail beats faster as it accelerates
		cube:setFishTransparency(0.85 * (1 - smooth(a / 0.28)))
		cube:step(dt)

		if not circleCue and a >= APPROACH_SPLIT + (1 - APPROACH_SPLIT) * uBack then
			circleCue = true -- the strike
			Sfx.play("whoosh", { volume = 0.6, pitch = 1.3 })
		end

		-- camera: pull back and orbit slowly round the cage
		local k = smooth(a / 0.4)
		local yaw = yawMax * smooth(a)
		local orbitPos = cage + Vector3.new(math.sin(yaw) * orbitDist, orbitH, math.cos(yaw) * orbitDist)
		camPos = camStartPos:Lerp(orbitPos, k) + swayVec(st.t, calm) * 0.5 * k
		camLook = camStartLook:Lerp(cage + Vector3.new(0, 1.4, 0), k)
		camFov = lerp(camStartFov, 66, k)

		-- eye glint (rarer = brighter)
		local gpos
		if eyeL and eyeR then
			local eye = eyeL
			if (eyeR.Position - camPos).Magnitude < (eyeL.Position - camPos).Magnitude then
				eye = eyeR
			end
			local toCam = camPos - eye.Position
			gpos = eye.Position
			if toCam.Magnitude > 0.1 then
				gpos += toCam.Unit * 0.08
			end
		else
			local sideSign = ((camPos - pos):Dot(fishCF.RightVector) >= 0) and 1 or -1
			gpos = fishCF:PointToWorldSpace(Vector3.new(sideSign * 0.22 * flen * sc, 0.06 * flen * sc, -0.36 * flen * sc))
		end
		local far = 1 - smooth(a / 0.4)
		local gd = (0.16 + 0.05 * tier) * (0.75 + 0.25 * math.sin(st.t * 14)) * (1 + 1.2 * far)
		stg.glint.Size = Vector3.new(gd, gd, gd)
		stg.glint.CFrame = CFrame.new(gpos)
		stg.glint.Transparency = 0.1
		stg.glintLight.Enabled = true
		stg.glintLight.Brightness = 0.8 + 0.45 * tier
		stg.glintLight.Range = 5 + tier * 1.5

		-- bubble trail off the tail (rarer = more)
		trailAcc += dt * (6 + 3 * tier) * (0.4 + speedNorm)
		local emitted = 0
		while trailAcc >= 1 and emitted < 2 do
			trailAcc -= 1
			emitted += 1
			trailEmit(stg, fishCF:PointToWorldSpace(Vector3.new(0, 0, 0.5 * flen * sc)), (0.14 + 0.03 * tier) * (0.7 + math.random() * 0.6))
		end
		if trailAcc > 2 then
			trailAcc = 2
		end
		trailStep(stg, dt)

		hangWeights(st, dt)
		stageStep(stg, st, dt)
		if freezeAt and a >= 0.5 then
			freezeAt = nil
			local held = studioFreeze(gen)
			if not held then
				return nil
			end
			t0 += held
		end
		if a >= 1 then
			break
		end
	end
	-- make sure the final odds landed even on a hitch
	while nextTick <= nSeq do
		fire(hooks, "onOdds", seq[nextTick], nextTick == nSeq)
		nextTick += 1
	end
	if generation ~= gen then
		return nil
	end

	------------------------------------------------------------------------------------
	-- 4. FORM: light races round the marks, the water folds into the cube
	------------------------------------------------------------------------------------
	-- THE BITE (phase 10): the nose is on the food. It is eaten (the empty basket goes up with the
	-- chain), the chains and the weights recoil, bubbles burst from the mouth.
	if st.food and not pcall(Food.take, st) then
		st.food = nil
		Food.finish()
	end
	if not calm then
		st.stopT = 0
		for _ = 1, TRAIL_COUNT do
			trailEmit(stg, cage, (0.2 + 0.04 * tier) * (0.7 + math.random() * 0.7))
		end
		CameraRig.shake(0.16, 0.14)
	end
	Sfx.play("bubble", { volume = 0.8, pitch = 1.25 })
	fire(hooks, "onBite")
	fire(hooks, "onPhase", "form")
	if generation ~= gen then
		return nil
	end

	local fk = formDur / 0.70 -- every beat below is written for the 0.70 s form, then scaled
	local tFront = 0.20 * fk -- front square traced
	local tBack = 0.34 * fk -- back square traced
	local tConn = 0.42 * fk -- connectors done
	local segF = tFront / 4
	local segB = (tBack - tFront) / 4
	local tWater0 = 0.12 * fk
	local tLock = 0.46 * fk
	local tSil0 = 0.18 * fk
	local tFade0 = 0.40 * fk
	local tFadeLen = 0.22 * fk
	local tClampStart = 0.50 * fk
	local tClampHit = 0.63 * fk
	local hangTime = 0.12 * math.min(1, fk * 1.2)
	local first = result.first == true
	local locked = false
	local clamped = false
	local flicked = false
	local wL0, wR0 = st.wL, st.wR
	local footUp = Vector3.new(0, WEIGHT_FOOT, 0)
	local restCF = CFrame.lookAt(cage, cage + faceAxis)
	-- the strike ended with the nose on the food: it glides on until its middle is the cube's
	local glideDur = 0.3 * fk

	-- how far the first Goldfish turns its nose toward the camera (about +Y, clamped)
	local glanceMax = 0
	do
		local toCam = camPos - cage
		local flat = Vector3.new(toCam.X, 0, toCam.Z)
		if flat.Magnitude > 0.1 then
			glanceMax = math.clamp(math.atan2(-flat.Z, flat.X * F), -math.rad(40), math.rad(40))
		end
	end

	t0 = math.max(t0 + approachDur, os.clock() - 0.1)
	while true do
		local dt = RunService.RenderStepped:Wait()
		if generation ~= gen then
			return nil
		end
		dt = math.min(dt, 0.1)
		local e = math.min(formDur, os.clock() - t0)
		local fade = clamp01((e - tFade0) / tFadeLen)

		-- edge lights: front square in order, back square in order, then the connectors
		for j = 1, 12 do
			local g
			if j <= 4 then
				g = clamp01((e - (j - 1) * segF) / segF)
			elseif j <= 8 then
				g = clamp01((e - tFront - (j - 5) * segB) / segB)
			else
				g = clamp01((e - tBack) / (tConn - tBack))
			end
			local part = stg.edges[j]
			if g <= 0 or fade >= 1 then
				part.Transparency = 1
			else
				local ca, cb = CORNERS[EDGES[j][1]], CORNERS[EDGES[j][2]]
				local pa = cage + Vector3.new(ca[1], ca[2], ca[3]) * half
				local pb = cage + Vector3.new(cb[1], cb[2], cb[3]) * half
				placeBar(part, pa, pa + (pb - pa) * g, 0.17 * (1 - 0.5 * fade))
				part.Transparency = fade
			end
		end
		for i = 1, 8 do
			local c = CORNERS[i]
			local part = stg.nodes[i]
			if fade >= 1 then
				part.Transparency = 1
			else
				local base = (i <= 4) and 0.55 or 0.4
				local d = math.max(0.03, base * (1 + 0.22 * math.sin(e * 40 + i)) * (1 - 0.7 * fade))
				part.Size = Vector3.new(d, d, d)
				part.CFrame = CFrame.new(cage + Vector3.new(c[1], c[2], c[3]) * half)
				part.Transparency = fade
			end
		end

		-- background dims briefly, comes back after the lock
		st.dim = smooth((e - 0.04 * fk) / (0.30 * fk)) * (1 - smooth((e - 0.44 * fk) / (0.20 * fk)))

		-- the animal: holds at the cage centre on its rest heading; the first Goldfish glances at the camera
		if not locked then
			roll += (0 - roll) * math.min(1, dt * 10)
			local cf = restCF
			if first then
				local gw = smooth((e - 0.06 * fk) / (0.16 * fk)) * (1 - smooth((e - 0.34 * fk) / (0.10 * fk)))
				local ang = glanceMax * gw
				cf = CFrame.lookAt(cage, cage + Vector3.new(F * math.cos(ang), 0, -math.sin(ang)))
				if not flicked and e >= 0.08 * fk then
					flicked = true
					cube:flick() -- double tail flick just before the lock
				end
			end
			if e < glideDur then
				local left = 1 - e / glideDur
				cf = cf - faceAxis * (halfLen * left * left * left) -- follow-through, easing out
			end
			cube:setFishFree(cf * CFrame.Angles(0, 0, roll))
			cube:setSwim(1.1, 1)
			cube:setFishTransparency(0)
			cube:setWater(outBack((e - tWater0) / (tLock - tWater0), 1.3)) -- folds in with an overshoot
			cube:setSilhouette(1 - smooth((e - tSil0) / (tLock - tSil0)))
			fire(hooks, "onLetters", 0.9 + 0.09 * clamp01(e / tLock))
		end

		-- eye glint hands over to the real eyes
		local gl = 1 - smooth(e / (0.3 * fk))
		if gl > 0 then
			if eyeL and eyeR then
				local eye = eyeL
				if (eyeR.Position - camPos).Magnitude < (eyeL.Position - camPos).Magnitude then
					eye = eyeR
				end
				local toCam = camPos - eye.Position
				if toCam.Magnitude > 0.1 then
					stg.glint.CFrame = CFrame.new(eye.Position + toCam.Unit * 0.08)
				end
			end
			stg.glint.Transparency = 1 - 0.9 * gl
			stg.glintLight.Brightness = (0.8 + 0.45 * tier) * gl
		else
			stg.glint.Transparency = 1
			stg.glintLight.Enabled = false
		end

		-- LOCK: the cube closes
		if not locked and e >= tLock then
			locked = true
			cube:setFishFree(restCF)
			cube:setWater(1)
			cube:setSilhouette(0)
			cube:pulse()
			cube:hangBubbles(hangTime) -- inner bubbles hang for a beat
			cube:setFishFree(nil) -- from here the fish belongs to the cube
			fire(hooks, "onLetters", 1)
			fire(hooks, "onLock")
			CameraRig.shake(0.35, 0.25)
			CameraRig.punch(-4, 0.25)
			Sfx.play("lock")
			if generation ~= gen then
				return nil
			end
		end
		if locked then
			local tl = e - tLock
			cube:setScale(1 + 0.07 * math.exp(-16 * tl) * math.cos(34 * tl)) -- snap + settle
		end
		cube:step(dt)

		-- weights: hang, wind up, clamp onto the cube's top corners, tiny bounce
		if e < tClampStart then
			hangWeights(st, dt)
			wL0, wR0 = st.wL, st.wR
		else
			local tgtL = cube:topCorner("L") - S + footUp
			local tgtR = cube:topCorner("R") - S + footUp
			if e < tClampHit then
				local f = inBack((e - tClampStart) / (tClampHit - tClampStart), 1.4)
				st.wL = wL0 + (tgtL - wL0) * f
				st.wR = wR0 + (tgtR - wR0) * f
			else
				if not clamped then
					clamped = true
					Sfx.play("thud", { volume = 0.6, pitch = 1.7 })
					CameraRig.shake(0.12, 0.12)
				end
				local tb = e - tClampHit
				local bounce = Vector3.new(0, 0.2 * math.exp(-tb * 28) * math.abs(math.sin(tb * 44)), 0)
				st.wL = tgtL + bounce
				st.wR = tgtR + bounce
			end
			st.tilt = 0
		end

		-- camera pushes in gently (never closer than ~17 studs: it cannot clip the cube)
		local push = smooth(e / formDur)
		local yaw = yawMax * (1 + 0.12 * push)
		local dist = orbitDist * (1 - 0.22 * push)
		local hgt = orbitH * (1 - 0.25 * push)
		camPos = cage + Vector3.new(math.sin(yaw) * dist, hgt, math.cos(yaw) * dist) + swayVec(st.t, calm) * 0.5
		camLook = cage + Vector3.new(0, lerp(1.4, 0.9, push), 0)
		camFov = lerp(66, 62, push)

		trailStep(stg, dt)
		stageStep(stg, st, dt)
		if e >= formDur then
			break
		end
	end

	-- final, exact state
	hideMarks(stg)
	cube:setScale(1)
	cube:setWater(1)
	cube:setSilhouette(0)
	cube:setFishTransparency(0)
	cube:step(0)
	st.wL = cube:topCorner("L") - S + footUp
	st.wR = cube:topCorner("R") - S + footUp
	st.tilt = 0
	st.dim = 0
	stageStep(stg, st, 0)

	fire(hooks, "onPhase", "done")
	if generation ~= gen then
		return nil
	end
	return cube
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function DiveShow.run(params)
	if type(params) ~= "table" then
		params = {}
	end
	generation += 1
	local gen = generation

	-- a run that was still going is superseded: its unfinished cube goes away
	local old = activeCube
	activeCube = nil
	if old then
		pcall(function()
			old:destroy()
		end)
	end
	if watchConn then
		watchConn:Disconnect()
		watchConn = nil
	end
	running = true

	local ok, res = pcall(runBody, params, gen)

	if generation ~= gen then
		-- cancelled (cancel() already cleaned up) or superseded by a newer run()
		return nil
	end
	if not ok or res == nil then
		if not ok then
			warn("[DiveShow] run failed: " .. tostring(res))
		end
		local c = activeCube
		activeCube = nil
		if c then
			pcall(function()
				c:destroy()
			end)
		end
		teardown()
		return nil
	end

	-- success: the caller owns the cube now. The stage + underwater Lighting stay up for the
	-- cut and are removed by exit() (or by the watchdog once the camera has left).
	activeCube = nil
	running = false
	if followOn then
		followOn = false
		CameraRig.follow(nil) -- the camera keeps its last pose until DockShow cuts away
	end
	startWatch()
	return res
end

function DiveShow.cancel()
	generation += 1
	local c = activeCube
	activeCube = nil
	if c then
		pcall(function()
			c:destroy()
		end)
	end
	teardown()
end

function DiveShow.exit()
	if running then
		DiveShow.cancel()
		return
	end
	teardown()
end

-- Optional warm-up: clone (and cache) the hero stages a dive to `depth` will show, one per frame,
-- and point the music Sound at the zone loop so it starts loading. Never yields the caller and
-- never throws; without it the stages are cloned at the cut of their first dive.
function DiveShow.prepare(depth)
	task.spawn(function()
		pcall(function()
			local i = Depths.zoneAt(math.max(0, tonumber(depth) or 0))
			if not i then
				return
			end
			local list = { i }
			if i >= 2 then
				list[2] = 1
				local midIndex = math.ceil(i * 0.55)
				if midIndex > 1 and midIndex < i then
					list[3] = midIndex
				end
			end
			for _, z in ipairs(list) do
				if not Depths.recs[z] then
					Depths.record(z)
					task.wait()
				end
			end
			local id = Depths.soundId(string.format("music/%02d", i))
			if id and Sfx.enabled ~= false then
				local s = Depths.sound("music", "OceanZoneMusic", true)
				if not s.Playing and s.SoundId ~= id then
					s.SoundId = id
				end
			end
		end)
	end)
end

-- Internals for Edit-mode checks of the stage (build it, step it, look at it without a run).
-- Not part of the contract: nothing in the game may depend on it.
DiveShow._debug = {
	Depths = Depths,
	Journey = Journey,
	ensureStage = ensureStage,
	hideStage = hideStage,
	newState = newState,
	resetStage = resetStage,
	stageStep = stageStep,
	saveLighting = saveLighting,
	restoreLighting = restoreLighting,
	scrollFor = scrollFor,
	depthEase = depthEase,
}

return DiveShow
