--!nonstrict
-- ReplicatedStorage.Ocean.CreatureMotion (phase 20, CONTENT job; shared, client and server safe)
-- Family motion for the expansion's procedural creatures (OceanAssets.Creatures 73..108) and (phase 28)
-- the whole-body motion of the 90 rigid Beyond Cosmic bodies (109..198, attribute Baked: one driven core). Every pose
-- is a pure function of elapsed time (never a per-frame increment). One Heartbeat drives every
-- automatic handle, throttled by camera distance, model size and the player's graphics quality;
-- no per-fish RenderStepped, no emitters are created (an existing emitter is only asked for one
-- particle at a time, bounded by a period).
--
-- API
--   CreatureMotion.attach(model, mode?, opts?) -> handle   (always returns a handle)
--     model : the creature Model (attribute Family, PrimaryPart Root) or any Model/Folder that
--             contains one (the reveal's "Display" wrapper works). A model without Family, without
--             Root or without any part named by role is LEFT ALONE: handle.active == false and
--             every method is a no-op (the 72 originals keep their own animator).
--     mode  : "idle" | "swim" | "turn" | "approach" | "reveal" | "aquarium" (default "swim")
--     opts  : { manual = true  -> never stepped by the shared Heartbeat (the caller calls step),
--               turn = -1..1  -> turn direction for "turn" (default 1),
--               seed = number -> phase offset in seconds (default: random, so tank fish desync),
--               blend = seconds for mode cross-fades (default .4),
--               template = Model -> where a copy without Motor6Ds (the reveal stage strips joints) takes
--                           its joint layout from; default OceanAssets.Creatures[<the copy's name>] }
--   handle:step(t)            pose at elapsed seconds t (marks the handle manual)
--   handle:setMode(mode, o?)  cross-fade to a mode; o.turn as above
--   handle:reveal(t, frame)   pose from the kit's reveal timeline: frame = OceanReveal.Motion.sample(t, ...)
--                             (uses frame.approach / frame.pose / frame.gape; marks the handle manual)
--   handle:destroy()          puts the rest pose back (when the model still exists) and unregisters
--   handle.active / handle.family / handle.mode / handle.kitId / handle.drive ("transform" | "cframe")
--   CreatureMotion.supports(model) -> bool, family
--   CreatureMotion.families   -> sorted list of family words with a profile
--   CreatureMotion.stats()    -> { handles, auto, steppedLastFrame, partsLastFrame }
--   CreatureMotion.setQuality(level | nil)  override the throttle quality (1..10; nil = player setting)
--
-- Driving: a part that is unanchored and reached from Root by Motor6Ds is driven through
-- Motor6D.Transform; an anchored part (the reveal stage anchors its copy and strips joints) is placed
-- by CFrame relative to Root (workspace:BulkMoveTo). Root itself is never moved: the caller owns
-- Root's placement (PivotTo / CFrame); call step after placing the model each frame (the auto loop
-- runs on Heartbeat, after the caller's RenderStepped / PreSimulation placement).
-- Rest pose = the model as it was when attached (geometry), or the Motor6D chain for joint-driven
-- parts. A uniform rescale after attach (Model:ScaleTo) is followed: offsets scale with Root.Size.

local RunService = game:GetService("RunService")

local CreatureMotion = {}

local TAU = math.pi * 2
local sin, cos, abs, max, min, floor, clamp, sqrt = math.sin, math.cos, math.abs, math.max, math.min, math.floor, math.clamp, math.sqrt
local CF, V3, ANG = CFrame.new, Vector3.new, CFrame.Angles
local IDENTITY = CFrame.identity
local fromAxisAngle = CFrame.fromAxisAngle

-- modes: amplitude, phase speed, approach / pose cues, turn bias
local MODES = {
	idle = { amp = 0.55, speed = 0.7, approach = 0, pose = 0, turn = 0 },
	swim = { amp = 1, speed = 1, approach = 0, pose = 0, turn = 0 },
	turn = { amp = 1, speed = 1.1, approach = 0, pose = 0, turn = 1 },
	approach = { amp = 1.1, speed = 1.35, approach = 1, pose = 0, turn = 0 },
	reveal = { amp = 0.8, speed = 0.8, approach = 0, pose = 1, turn = 0 },
	aquarium = { amp = 0.85, speed = 0.75, approach = 0, pose = 0, turn = 0 },
}
CreatureMotion.modes = { "idle", "swim", "turn", "approach", "reveal", "aquarium" }

-- Base profile. Angles in radians, freq in cycles per second at speed 1, bob as a share of height.
local BASE = {
	freq = 0.5,
	bob = 0.025, bobMul = 1, roll = 0.025, pitch = 0.015, sway = 0, surge = 0, bank = 0.08,
	spineAxis = "yaw", spine = 0.09, spineGrow = 0.15, spineLag = 0.9, spineMul = 1, spineTurn = 0.035, tail = 0.22,
	coil = 0, uncoil = 0, tipCurl = 0, kick = false,
	fin = 0.2, finSweep = 0.1, finMul = 1, finLag = 0.6, dorsal = 0.08,
	wing = 0.3, tip = 0.2, tipLag = 0.8, wingMul = 1, wingPair = 0.6 * math.pi, wingSpread = 0.08,
	limb = 0.28, limbSweep = 0.26, limbMul = 1, limbPattern = "alt", limbLag = 0.9,
	ear = 0.12, earLag = 1.1, earTurn = 0.14,
	claw = 0.1, clawApproach = 0.12,
	chain = 0.16, chainLag = 0.75, chainStagger = 1.3, chainMul = 1, chainPattern = "stagger", flare = 0, fan = 0.12,
	top = 0.06, topMul = 1.3,
	head = 0.03, jaw = 0.03, jawApproach = 0.12, jawReveal = 0.08,
	pulse = nil, pulseLift = 0.035, shellOpen = 0, shellPeriod = 5, shellTilt = 0,
	ringPeriod = 10, orbitPeriod = 24, haloTilt = 0.08,
}

-- Family profiles from Art-Build-Briefs.md (Family + Motion lines of the 36 entries).
local FAMILY = {
	slug = { freq = 0.45, bob = 0.06, ear = 0.2, earLag = 1.3, limb = 0.38, limbSweep = 0.3, limbPattern = "alt", fin = 0.25 },
	fish = { freq = 1.1, bob = 0.015, kick = true, spine = 0.13, tail = 0.34, dorsal = 0.14, fin = 0.22, limb = 0.25, sway = 0.03 },
	puffer = { freq = 0.7, bob = 0.05, bobMul = 0.5, roll = 0.015, fin = 0.32, finMul = 1.4, chainPattern = "ring", chain = 0.22, limbPattern = "alt" },
	ray = { freq = 0.33, bob = 0.03, pitch = 0.025, wing = 0.34, tip = 0.24, tipLag = 0.9, spineAxis = "pitch", spine = 0.08, tail = 0.12 },
	crab = { freq = 0.75, bob = 0.03, limb = 0.3, limbSweep = 0.32, limbPattern = "groups", claw = 0.14, top = 0.1 },
	guardian = { freq = 0.28, bob = 0.03, bobMul = 0.5, limb = 0.34, limbSweep = 0.34, limbPattern = "alt", spine = 0.06, tail = 0.16, top = 0.09, topMul = 1.6 },
	fox = { freq = 0.55, bob = 0.03, ear = 0.1, earTurn = 0.22, chain = 0.16, chainLag = 0.85, chainStagger = 1.1, chainPattern = "tails", spine = 0.1, tail = 0.26, limb = 0.3, limbPattern = "alt", fan = 0.14 },
	moth = { freq = 0.6, bob = 0.04, wing = 0.42, tip = 0.22, wingPair = math.pi * 0.75, top = 0.08 },
	grazer = { freq = 0.24, bob = 0.02, limb = 0.3, limbSweep = 0.3, limbPattern = "opposite", spineAxis = "pitch", spine = 0.05, tail = 0.16, top = 0.08, topMul = 0.9, bank = 0.05 },
	nautilus = { freq = 0.4, bob = 0.02, pulse = 2.6, pulseLift = 0.05, shellTilt = 0.08, chain = 0.22, chainLag = 0.6, chainStagger = 0.9, chainPattern = "sequence" },
	eel = { freq = 0.55, bob = 0.01, spine = 0.13, spineGrow = 0.1, spineLag = 0.95, tail = 0.2, fin = 0.12, dorsal = 0.1, sway = 0.02 },
	jelly = { freq = 0.33, bob = 0.01, roll = 0.015, pulse = 3, pulseLift = 0.035, chain = 0.17, chainLag = 0.7, chainStagger = 0.9, chainPattern = "stagger", flare = 0.12 },
	gecko = { freq = 0.6, bob = 0.02, spine = 0.1, tail = 0.26, limb = 0.3, limbSweep = 0.32, limbPattern = "alt", top = 0.08 },
	cuttle = { freq = 0.6, bob = 0.02, fin = 0.24, finSweep = 0.04, finLag = 0.7, chain = 0.18, chainLag = 0.7, chainStagger = 2.1, chainPattern = "stagger" },
	clam = { freq = 0.8, bob = 0.03, shellOpen = math.rad(8), shellPeriod = 5, limb = 0.3, limbSweep = 0.2, limbMul = 2.2, limbPattern = "alt", fin = 0.3, finMul = 2.2 },
	hound = { freq = 0.6, bob = 0.03, ear = 0.18, earLag = 1.2, earTurn = 0.3, limb = 0.32, limbSweep = 0.3, limbPattern = "alt", spine = 0.08, tail = 0.24, spineAxis = "pitch" },
	star = { freq = 0.4, bob = 0.015, roll = 0.01, chain = 0.22, chainLag = 0.5, chainPattern = "clockwise" },
	scorpion = { freq = 0.6, bob = 0.02, limb = 0.26, limbSweep = 0.28, limbPattern = "wave", limbLag = 0.8, claw = 0.16, spineAxis = "pitch", spine = 0.05, tail = 0.08, uncoil = 0.07 },
	whale = { freq = 0.18, bob = 0.015, pitch = 0.012, spineAxis = "pitch", spine = 0.07, spineGrow = 0.25, tail = 0.2, limb = 0.18, limbSweep = 0.22, limbPattern = "sync", jaw = 0.02, jawReveal = 0.16, top = 0.05, topMul = 1.2 },
	snail = { freq = 0.45, bob = 0.01, surge = 0.03, shellTilt = 0.03, top = 0.08, topMul = 1.1, limb = 0.25, limbMul = 1.5, limbPattern = "alt" },
	ram = { freq = 0.4, bob = 0.02, limb = 0.3, limbSweep = 0.3, limbPattern = "alt", spine = 0.08, tail = 0.18, tipCurl = 0.25 },
	basilisk = { freq = 0.35, bob = 0.015, limb = 0.3, limbSweep = 0.32, limbPattern = "alt", spine = 0.07, spineGrow = 0.3, tail = 0.22, top = 0.03 },
	shrimp = { freq = 0.9, bob = 0.012, roll = 0.01, limb = 0.3, limbSweep = 0.25, limbPattern = "wave", limbLag = 0.75, claw = 0.08, top = 0.12, topMul = 1.4, spineAxis = "pitch", spine = 0.04, tail = 0.1 },
	walrus = { freq = 0.25, bob = 0.025, limb = 0.36, limbSweep = 0.36, limbPattern = "sync", top = 0.07, chain = 0.1, chainLag = 0.9, spineAxis = "pitch", spine = 0.05, tail = 0.14 },
	sturgeon = { freq = 0.28, bob = 0.01, spine = 0.06, spineGrow = 0.25, spineLag = 0.8, tail = 0.16, top = 0.05, fin = 0.12, dorsal = 0.06 },
	seahorse = { freq = 0.5, bob = 0.04, bobMul = 0.6, roll = 0.01, pitch = 0.01, fin = 0.25, finMul = 4, dorsal = 0.22, spineAxis = "pitch", spine = 0.03, coil = 0.07, tail = 0.08 },
	turtle = { freq = 0.22, bob = 0.02, limb = 0.36, limbSweep = 0.34, limbPattern = "frontsync", spineAxis = "pitch", spine = 0.04, tail = 0.1 },
	octopus = { freq = 0.5, bob = 0.04, chain = 0.24, chainLag = 0.6, chainPattern = "pairs", ear = 0.14, top = 0.1, fin = 0.16 },
	ray_eel = { freq = 0.25, bob = 0.015, wing = 0.2, tip = 0.15, spine = 0.1, spineGrow = 0.15, spineLag = 0.85, tail = 0.18 },
}
-- per species extras (KitId): light pulse periods, ring / orbit periods, emitter bursts, spine axis
local KIT = {
	exp1_bubblebun = { emit = 3 },
	exp1_lanternleaf_moth = { glow = 6 },
	exp1_cathedral_eel = { glow = 8, spine = 0.06, spineLag = 0.6, freq = 0.3, tail = 0.1 },
	exp1_harpfin_guardian = { freq = 0.22, wing = 0.24, top = 0.02 },
	exp1_pip_abyssal = { glow = 7 },
	exp1_maw_of_the_trench = { spineAxis = "yaw" },
	exp1_ember_dumpling = { glow = 8 },
	exp1_caldera_basilisk = { glow = 8 },
	exp1_tidegate_behemoth = { glow = 10 },
	exp1_riftglass_medusa = { glow = 7, orbitPeriod = 26 },
	exp1_orbit_pea = { ringPeriod = 10, fin = 0.25, finMul = 3.5 },
	exp1_velveteen_nautilus = {},
	exp1_inkblot_imp = { haloTilt = 0.06 },
	exp1_boreal_crownback = { top = 0.04 },
	exp1_astral_bloom_titan = { glow = 9 },
}

local PROFILE_CACHE = {}
local function profileOf(family, kitId)
	local key = tostring(family) .. "|" .. tostring(kitId)
	local p = PROFILE_CACHE[key]
	if p then
		return p
	end
	p = table.clone(BASE)
	for k, v in pairs(FAMILY[family] or {}) do
		p[k] = v
	end
	for k, v in pairs(KIT[kitId] or {}) do
		p[k] = v
	end
	PROFILE_CACHE[key] = p
	return p
end

-- (phase 28) a rigid Beyond Cosmic body (attribute Baked) has whole-body motion only: a gentle heading
-- sway (the kit's MarineLife uses 0.09 rad), nod and roll on top of its family's bob and rhythm
local BAKED_PROFILE = {}
local function bakedProfile(F, family, kitId)
	local key = tostring(family) .. "|" .. tostring(kitId)
	local p = BAKED_PROFILE[key]
	if not p then
		p = table.clone(F)
		p.sway = max(p.sway, 0.05)
		p.pitch = max(p.pitch, 0.02)
		p.roll = max(p.roll, 0.03)
		BAKED_PROFILE[key] = p
	end
	return p
end

do
	local list = {}
	for name in pairs(FAMILY) do
		table.insert(list, name)
	end
	table.sort(list)
	CreatureMotion.families = table.freeze(list)
end

-- role words (decision 5) and the extra words the builders may use
local SIDED = { Fin = "fin", Wing = "wing", WingTip = "tip", Ear = "ear", EarTip = "ear", ClawTop = "claw", Pincer = "claw", HindFlipper = "limb", FlipperTip = "limb", HindLeg = "limb", FlipperBack = "limb", LegBack = "limb", Claw = "claw", Leg = "limb", Flipper = "limb", Paddle = "limb", Foot = "limb", Stalk = "top", Antenna = "top", Whisker = "top", Gill = "top", Horn = "rigid", Eye = "rigid", Pupil = "rigid", Tusk = "rigid", Arm = "chain", Tail = "chain", Ribbon = "chain", Tentacle = "chain", Sail = "top", Lure = "top", Frond = "chain" }
local KEYWORDS = { -- Lua patterns on the lower-case name -> role (for names that are not role words)
	{ "dorsal", "dorsal" }, { "crest", "dorsal" }, { "sail", "top" }, { "gill", "top" }, { "whisker", "top" },
	{ "beard", "top" }, { "lure", "top" }, { "antenn", "top" }, { "feeler", "top" }, { "grass", "top" },
	{ "fringe", "top" }, { "aurora", "top" }, { "string", "top" }, { "^spine", "top" }, { "frond", "top" },
	{ "^ring$", "ring" }, { "planetring", "ring" }, { "^orbit", "ring" }, { "^halo$", "halo" }, { "shard", "shard" },
	{ "^jaw", "jaw" }, { "^bell%d*$", "pendulum" }, { "^bell[lr]?%d*$", "pendulum" }, { "^ornament", "pendulum" }, { "^charm", "pendulum" },
}

local function parseName(n)
	local b, i, j = string.match(n, "^(%a+)(%d+)_(%d+)$")
	if b then
		return b, tonumber(i), nil, tonumber(j)
	end
	local b5, s5, j5 = string.match(n, "^(%a-)([LR])_(%d+)$")
	if b5 and b5 ~= "" and SIDED[b5] then
		return b5, nil, s5, tonumber(j5)
	end
	local b2, i2, s2 = string.match(n, "^(%a-)(%d*)([LR])$")
	if b2 and b2 ~= "" and SIDED[b2] then
		if (string.sub(b2, -4) == "Back" or string.sub(b2, 1, 4) == "Hind") and i2 == "" then
			return b2, 2, s2, nil -- FlipperBackL = the second pair
		end
		return b2, tonumber(i2), s2, nil
	end
	local b6, i6, c6, s6 = string.match(n, "^(%a+)(%d+)(%a+)([LR])$") -- Wing2TipL
	if b6 and SIDED[b6 .. c6] then
		return b6 .. c6, tonumber(i6), s6, nil
	end
	local b3, s3, i3 = string.match(n, "^(%a-)([LR])(%d+)$")
	if b3 and b3 ~= "" and SIDED[b3] then
		return b3, tonumber(i3), s3, nil
	end
	local b4, i4 = string.match(n, "^(%a+)(%d+)$")
	if b4 then
		return b4, tonumber(i4), nil, nil
	end
	return n, nil, nil, nil
end

-- role of a part name (family aware)
local function roleOf(name, family)
	local base, idx, side, link = parseName(name)
	if name == "Root" then
		return "root"
	end
	if base == "Body" then
		return "body", base, idx, side, link
	end
	if base == "Head" then
		return "head", base, idx, side, link
	end
	if base == "Jaw" then
		return "jaw", base, idx, side, link
	end
	if base == "Seg" then
		return "spine", base, idx, side, link
	end
	if base == "Bell" then
		return (family == "jelly") and "bell" or "pendulum", base, idx, side, link
	end
	if base == "Shell" then
		return "shell", base, idx, side, link
	end
	if base == "Tail" and side == nil and link == nil and idx == nil then
		return "tail", base, idx, side, link
	end
	if (base == "Ring" or base == "Halo") and (link or idx) then
		return "rigid", base, idx, side, link -- pieces of a ring / halo follow their hub
	end
	if link then -- Ribbon1_2, Tail2_1, Arm3_2, Tentacle1_1 ... ; ClawL_2 = second link of ClawL
		if side and SIDED[base] and SIDED[base] ~= "chain" then
			return SIDED[base], base, idx, side, link
		end
		return "chain", base, idx, side, link
	end
	if base == "Tail" and idx then -- Tail1..3 (several tails)
		return "chain", base, idx, side, 1
	end
	if base == "Arm" or base == "Tentacle" or base == "Ribbon" or base == "Frond" then
		return "chain", base, idx or 1, side, 1
	end
	if side and SIDED[base] then
		local r = SIDED[base]
		if r == "chain" then
			return "chain", base, idx or 1, side, 1
		end
		return r, base, idx, side, link
	end
	if (base == "Fin" or base == "Paddle") and idx then -- numbered fins without a side: radial paddles
		return "radial", base, idx, side, link
	end
	if base == "Fin" then
		return "dorsal", base, idx, side, link
	end
	local low = string.lower(name)
	for _, kw in ipairs(KEYWORDS) do
		if string.find(low, kw[1]) then
			return kw[2], base, idx, side, link
		end
	end
	return "rigid", base, idx, side, link
end

local CORE = { body = true, head = true, spine = true, tail = true, bell = true, shell = true }

local function findCreature(model)
	if typeof(model) ~= "Instance" then
		return nil
	end
	if model:IsA("Model") and model:GetAttribute("Family") ~= nil then
		return model
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Model") and d:GetAttribute("Family") ~= nil then
			return d
		end
	end
	return nil
end

local function rootOf(creature)
	local r = creature.PrimaryPart
	if r and r:IsA("BasePart") and r:IsDescendantOf(creature) then
		return r
	end
	r = creature:FindFirstChild("Root", true)
	if r and r:IsA("BasePart") then
		return r
	end
	return nil
end

function CreatureMotion.supports(model)
	local creature = findCreature(model)
	if not creature then
		return false, nil
	end
	local family = creature:GetAttribute("Family")
	if type(family) ~= "string" or not rootOf(creature) then
		return false, family
	end
	return true, family
end

-- distance from point p (root space) to a part's box at rest
local function boxDistance(rest, half, p)
	local lp = rest:PointToObjectSpace(p)
	local q = V3(clamp(lp.X, -half.X, half.X), clamp(lp.Y, -half.Y, half.Y), clamp(lp.Z, -half.Z, half.Z))
	return (lp - q).Magnitude
end

-- half extents of a part box along the model axes
local function axisExtent(rest, half)
	local r = rest
	local x = abs(r.XVector.X) * half.X + abs(r.YVector.X) * half.Y + abs(r.ZVector.X) * half.Z
	local y = abs(r.XVector.Y) * half.X + abs(r.YVector.Y) * half.Y + abs(r.ZVector.Y) * half.Z
	local z = abs(r.XVector.Z) * half.X + abs(r.YVector.Z) * half.Y + abs(r.ZVector.Z) * half.Z
	return V3(x, y, z)
end

------------------------------------------------------------------------------------------------
-- scheduler (one Heartbeat for every automatic handle)
local handles = {} -- [handle] = true (automatic ones only)
local order = {} -- array of automatic handles, round robin
local cursor = 1
local beat = nil
local qualityOverride = nil
local lastStats = { stepped = 0, parts = 0 }
local PART_BUDGET = 1400 -- part placements per frame for all automatic handles together

local function qualityLevel()
	if qualityOverride then
		return qualityOverride
	end
	local level = 10
	pcall(function()
		local s = UserSettings():GetService("UserGameSettings")
		local q = s.SavedQualityLevel
		if q ~= Enum.SavedQualitySetting.Automatic then
			level = q.Value
		else
			level = 7
		end
	end)
	return level
end

local function removeAuto(h)
	if not handles[h] then
		return
	end
	handles[h] = nil
	local i = table.find(order, h)
	if i then
		table.remove(order, i)
	end
	if #order == 0 and beat then
		beat:Disconnect()
		beat = nil
	end
end

local clockStart = os.clock()
local qualityCheckAt, quality = 0, 10

local function onBeat()
	local now = os.clock()
	if now >= qualityCheckAt then
		qualityCheckAt = now + 2
		quality = qualityLevel()
	end
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position
	local lowQ = quality <= 3
	local n = #order
	if n == 0 then
		return
	end
	local budget = PART_BUDGET
	local stepped = 0
	local spent = 0
	if cursor > n then
		cursor = 1
	end
	for k = 0, n - 1 do
		local h = order[((cursor - 1 + k) % n) + 1]
		if h and h.active and not h.manual then
			local root = h.root
			if root.Parent == nil or not root:IsDescendantOf(workspace) then
				h.away = h.away or now
				if now - h.away > 120 then
					h:destroy()
				end
			else
				h.away = nil
				local interval = 0
				if camPos then
					local d = (root.Position - camPos).Magnitude / max(1, h.radius * h.lastScale / 6)
					if d > 520 then
						interval = math.huge
					elseif d > 260 then
						interval = 0.25
					elseif d > 140 then
						interval = 1 / 8
					elseif d > 70 then
						interval = 1 / 20
					elseif d > 35 then
						interval = 1 / 40
					end
				else
					interval = 1 / 10
				end
				if lowQ and interval < math.huge then
					interval = max(interval * 2, 1 / 30)
				end
				h.near = interval <= 1 / 20
				if interval < math.huge and now - (h.stepAt or -1) >= interval then
					if spent + h.count > budget and stepped > 0 then
						cursor = ((cursor - 1 + k) % n) + 1
						lastStats.stepped, lastStats.parts = stepped, spent
						return
					end
					h.stepAt = now
					h:_pose(now - clockStart)
					stepped += 1
					spent += h.count
				end
			end
		end
	end
	cursor = (cursor % max(1, #order)) + 1
	lastStats.stepped, lastStats.parts = stepped, spent
end

local function addAuto(h)
	if handles[h] then
		return
	end
	if RunService:IsServer() and not RunService:IsClient() and RunService:IsRunning() then
		return -- a live server never animates on its own (callers may still step manually)
	end
	handles[h] = true
	table.insert(order, h)
	if not beat then
		beat = RunService.Heartbeat:Connect(onBeat)
	end
end

function CreatureMotion.setQuality(level)
	qualityOverride = (type(level) == "number") and clamp(level, 1, 10) or nil
	qualityCheckAt = 0
end

function CreatureMotion.stats()
	local total = 0
	for _ in pairs(handles) do
		total += 1
	end
	return { auto = total, steppedLastFrame = lastStats.stepped, partsLastFrame = lastStats.parts }
end

------------------------------------------------------------------------------------------------
-- handle

local Handle = {}
Handle.__index = Handle

local NOOP = setmetatable({ active = false }, {
	__index = {
		step = function() end,
		setMode = function() end,
		reveal = function() end,
		destroy = function() end,
		_pose = function() end,
	},
})

local function smooth(u)
	u = clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- builds the rig description; returns nil when there is nothing to drive
local function analyse(h, creature, root, family, template)
	local parts = {}
	local byName = {}
	-- (phase 28) a Beyond Cosmic body (Baked) moves as one: only its core "Body" is driven, the welded rest follows
	local baked = creature:GetAttribute("Baked") == true
	for _, d in ipairs(creature:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root and not (baked and d.Name ~= "Body") then
			table.insert(parts, d)
			byName[d.Name] = byName[d.Name] or d
		end
	end
	if #parts == 0 then
		return nil
	end
	-- Motor6D tree from Root (either direction). A copy whose joints were stripped (the reveal stage
	-- strips them) borrows the topology and joint origins of its template, matched by part path:
	-- opts.template, else ReplicatedStorage.OceanAssets.Creatures[<the copy's name>].
	local rs0 = max(root.Size.X, 1e-3)
	local adj = {}
	local motorCount = 0
	local function link(m, p0, p1, c0, c1, real, r0, r1)
		adj[p0] = adj[p0] or {}
		adj[p1] = adj[p1] or {}
		local rec = { Part0 = p0, Part1 = p1, c0 = c0, c1 = c1, real = real, motor = m, r0 = r0, r1 = r1 }
		table.insert(adj[p0], { rec, p1 })
		table.insert(adj[p1], { rec, p0 })
	end
	for _, m in ipairs(creature:GetDescendants()) do
		if m:IsA("Motor6D") and m.Part0 and m.Part1 and m.Part0:IsDescendantOf(creature) and m.Part1:IsDescendantOf(creature) then
			link(m, m.Part0, m.Part1, m.C0.Position / rs0, m.C1.Position / rs0, true, m.C0.Rotation, m.C1.Rotation)
			motorCount += 1
		end
	end
	if motorCount == 0 then
		local tpl = template
		if not tpl then
			local assets = game:GetService("ReplicatedStorage"):FindFirstChild("OceanAssets")
			local folder = assets and assets:FindFirstChild("Creatures")
			tpl = folder and folder:FindFirstChild(creature.Name)
		end
		if tpl and tpl ~= creature and tpl:IsA("Model") then
			local troot = rootOf(tpl)
			local function rel(inst, top)
				local names = {}
				while inst and inst ~= top do
					table.insert(names, 1, inst.Name)
					inst = inst.Parent
				end
				return table.concat(names, "/")
			end
			local byPath = { [rel(root, creature)] = root }
			for _, p in ipairs(parts) do
				byPath[rel(p, creature)] = p
			end
			local trs = troot and max(troot.Size.X, 1e-3) or 1
			for _, m in ipairs(tpl:GetDescendants()) do
				if m:IsA("Motor6D") and m.Part0 and m.Part1 then
					local p0, p1 = byPath[rel(m.Part0, tpl)], byPath[rel(m.Part1, tpl)]
					if p0 and p1 then
						link(nil, p0, p1, m.C0.Position / trs, m.C1.Position / trs, false, m.C0.Rotation, m.C1.Rotation)
					end
				end
			end
		end
	end
	local mparent, mjoint = {}, {}
	local bfs = { root }
	local seen = { [root] = true }
	local qi = 1
	while qi <= #bfs do
		local p = bfs[qi]
		qi += 1
		for _, e in ipairs(adj[p] or {}) do
			local other = e[2]
			if not seen[other] then
				seen[other] = true
				mparent[other] = p
				mjoint[other] = e[1]
				table.insert(bfs, other)
			end
		end
	end
	local rootCF = root.CFrame
	local info = {}
	local spineMax = 0
	local hasRole = false
	for _, p in ipairs(parts) do
		local role, base, idx, side, link = roleOf(p.Name, family)
		local drive = "cframe"
		if mjoint[p] and mjoint[p].real and not p.Anchored then
			drive = "transform"
		elseif not p.Anchored then
			drive = "none" -- unanchored and not jointed to Root: physics owns it, leave alone
		end
		local rest = rootCF:ToObjectSpace(p.CFrame)
		info[p] = {
			part = p,
			role = role,
			base = base,
			idx = idx,
			s = (side == "R" and 1) or (side == "L" and -1) or 0,
			link = link,
			drive = drive,
			rest = rest - rest.Position + rest.Position / rs0,
			half = p.Size / (2 * rs0),
		}
		if role ~= "rigid" then
			hasRole = true
		end
		if role == "spine" and idx then
			spineMax = max(spineMax, idx)
		end
	end
	if not hasRole then
		return nil
	end
	-- joint-driven parts take their rest from the Motor6D chain (so Transform solves are exact)
	local restOf = {}
	restOf[root] = IDENTITY
	for _, p in ipairs(bfs) do
		if p ~= root then
			local j = mjoint[p]
			local par = mparent[p]
			local pr = restOf[par]
			if pr and j and j.real then
				local m = j.motor
				local rel
				if m.Part1 == p then
					rel = pr * (m.C0 * m.C1:Inverse())
				else
					rel = pr * (m.C1 * m.C0:Inverse())
				end
				restOf[p] = rel
				local inf = info[p]
				if inf and inf.drive == "transform" then
					inf.rest = rel - rel.Position + rel.Position / rs0
				end
			end
		end
	end
	-- logical parents
	local function named(n)
		local p = byName[n]
		return p and info[p] and p or nil
	end
	local body, head = named("Body"), named("Head")
	local bell, shell = named("Bell"), named("Shell")
	local cores = {}
	for p, inf in pairs(info) do
		if CORE[inf.role] then
			table.insert(cores, p)
		end
	end
	local function nearestCore(p)
		-- the part it sits on: nearest box (anything that moves), ties broken by centre distance
		local best, bd = nil, math.huge
		local c = info[p].rest.Position
		for q, qi in pairs(info) do
			if q ~= p and (CORE[qi.role] or qi.role ~= "rigid") then
				local d = max(boxDistance(qi.rest, qi.half, c) - 0.01, 0) * 1000 + (qi.rest.Position - c).Magnitude
				if d < bd then
					best, bd = q, d
				end
			end
		end
		return best
	end
	local lastSeg = spineMax > 0 and named("Seg" .. spineMax) or nil
	for p, inf in pairs(info) do
		local par = nil
		local r = inf.role
		if r == "body" or r == "bell" then
			par = nil
		elseif r == "head" then
			par = body
		elseif r == "jaw" then
			par = head or body
		elseif r == "spine" then
			if inf.idx and inf.idx > 1 then
				par = named("Seg" .. (inf.idx - 1)) or body or head
			else
				par = body or head
			end
		elseif r == "tail" then
			par = lastSeg or body or head
		elseif r == "shell" then
			par = (p ~= body) and body or nil
		elseif r ~= "chain" and inf.link and inf.link > 1 and inf.s ~= 0 then
			local sideName = inf.s > 0 and "R" or "L"
			par = named(inf.base .. tostring(inf.idx or "") .. sideName .. "_" .. (inf.link - 1))
			if not par and inf.link == 2 then
				par = named(inf.base .. tostring(inf.idx or "") .. sideName)
			end
		elseif r == "chain" and inf.link and inf.link > 1 then
			local prefix = inf.base .. tostring(inf.idx or "") .. (inf.s ~= 0 and (inf.s > 0 and "R" or "L") or "")
			par = named(inf.base .. tostring(inf.idx) .. "_" .. (inf.link - 1)) or named(prefix .. "_" .. (inf.link - 1))
		elseif r == "tip" then
			local sideName = inf.s > 0 and "R" or "L"
			par = named("Wing" .. tostring(inf.idx or "") .. sideName) or named("Wing" .. sideName)
		end
		if par == nil and not CORE[r] then
			local mp = mparent[p]
			if mp and mp ~= root and info[mp] then
				par = mp
			else
				par = nearestCore(p)
			end
			if r == "chain" and inf.base == "Tail" and lastSeg and par ~= lastSeg and (inf.link or 1) == 1 then
				par = par or lastSeg
			end
		end
		inf.parent = par
	end
	-- an appendage hung on an appendage of the same kind (Foot1L on Leg1L, a second fin segment ...)
	-- moves as an outer link: a small delayed curl, not a second full stroke
	for p, inf in pairs(info) do
		local par = inf.parent and info[inf.parent]
		if par and par.role == inf.role and (inf.role == "limb" or inf.role == "fin" or inf.role == "claw" or inf.role == "ear" or inf.role == "top") and not inf.link then
			inf.link = (par.link or 1) + 1
		end
	end
	-- break any cycle (a builder may joint a wing to its own tip): walk up, cut at repeats
	for p, inf in pairs(info) do
		local guard, q = {}, p
		while q and info[q] and info[q].parent do
			if guard[q] then
				inf.parent = (body ~= p) and body or nil
				break
			end
			guard[q] = true
			q = info[q].parent
		end
	end
	-- order: parents first
	local depth = {}
	local function depthOf(p)
		if depth[p] then
			return depth[p]
		end
		local inf = info[p]
		local d = 0
		local q = inf.parent
		local hops = 0
		while q and info[q] and hops < 64 do
			d += 1
			q = info[q].parent
			hops += 1
		end
		depth[p] = d
		return d
	end
	local list = {}
	for p in pairs(info) do
		depthOf(p)
		table.insert(list, p)
	end
	table.sort(list, function(a, b)
		if depth[a] ~= depth[b] then
			return depth[a] < depth[b]
		end
		return a.Name < b.Name
	end)
	-- chain groups (for stagger / clockwise / pairs patterns)
	local chainIds, chainCount = {}, 0
	for _, p in ipairs(list) do
		local inf = info[p]
		if inf.role == "chain" or inf.role == "radial" then
			local key = inf.base .. tostring(inf.idx or 0) .. tostring(inf.s)
			if not chainIds[key] then
				chainCount += 1
				chainIds[key] = chainCount
			end
			inf.chain = chainIds[key]
		end
	end
	h.chainCount = max(1, chainCount)
	-- model extents (normalised)
	local lo, hi = V3(math.huge, math.huge, math.huge), V3(-math.huge, -math.huge, -math.huge)
	for _, p in ipairs(list) do
		local inf = info[p]
		local e = axisExtent(inf.rest, inf.half)
		local c = inf.rest.Position
		lo = V3(min(lo.X, c.X - e.X), min(lo.Y, c.Y - e.Y), min(lo.Z, c.Z - e.Z))
		hi = V3(max(hi.X, c.X + e.X), max(hi.Y, c.Y + e.Y), max(hi.Z, c.Z + e.Z))
	end
	local ext = hi - lo
	h.height = ext.Y
	h.length = ext.Z
	h.radius = ext.Magnitude * 0.5 * rs0
	h.center = (hi + lo) * 0.5
	if baked then
		-- (phase 28) the whole body's extents (the driven core is a dot at the centre)
		local blo, bhi = V3(math.huge, math.huge, math.huge), V3(-math.huge, -math.huge, -math.huge)
		for _, d in ipairs(creature:GetDescendants()) do
			if d:IsA("BasePart") and d ~= root and d.Transparency < 1 and not d:FindFirstAncestor("Variant") then
				local rest = rootCF:ToObjectSpace(d.CFrame)
				local e = axisExtent(rest, d.Size / (2 * rs0))
				local c = rest.Position / rs0
				blo = blo:Min(c - e)
				bhi = bhi:Max(c + e)
			end
		end
		if bhi.X >= blo.X then
			local bext = bhi - blo
			h.height, h.length, h.radius, h.center = bext.Y, bext.Z, bext.Magnitude * 0.5 * rs0, (bhi + blo) * 0.5
		end
	end
	-- hinges, radial axes
	for _, p in ipairs(list) do
		local inf = info[p]
		local c = inf.rest.Position
		local parentCenter = inf.parent and info[inf.parent].rest.Position or V3(0, c.Y, 0)
		if inf.parent == nil then
			parentCenter = h.center
		end
		local hinge = c
		local j = mjoint[p]
		local jointOrigin
		if j then -- the authored pivot (the builders put it at the anatomical hinge)
			jointOrigin = (j.Part1 == p) and (inf.rest * j.c1) or (inf.rest * j.c0)
		end
		local e = axisExtent(inf.rest, inf.half)
		if jointOrigin and (jointOrigin - c).Magnitude > 0.05 * max(e.Magnitude, 1e-3) then
			hinge = jointOrigin
		elseif inf.role == "spine" or inf.role == "tail" then
			hinge = V3(c.X, c.Y, c.Z - e.Z) -- front face (nose is -Z)
		elseif inf.role == "ring" or inf.role == "halo" or inf.role == "body" or inf.role == "bell" then
			hinge = c
		elseif inf.role == "shard" then
			hinge = parentCenter
		else
			local d = parentCenter - c
			local ax, ay, az = abs(d.X), abs(d.Y), abs(d.Z)
			if ax >= ay and ax >= az then
				hinge = V3(c.X + (d.X >= 0 and e.X or -e.X), c.Y, c.Z)
			elseif ay >= az then
				hinge = V3(c.X, c.Y + (d.Y >= 0 and e.Y or -e.Y), c.Z)
			else
				hinge = V3(c.X, c.Y, c.Z + (d.Z >= 0 and e.Z or -e.Z))
			end
		end
		inf.hinge = hinge
		local radial = c - parentCenter
		if radial.Magnitude < 1e-4 then
			radial = V3(0, -1, 0)
		end
		radial = radial.Unit
		local a1 = radial:Cross(V3(0, 1, 0))
		if a1.Magnitude < 0.2 then
			a1 = V3(1, 0, 0)
		end
		a1 = a1.Unit
		inf.axis1 = a1
		inf.axis2 = radial:Cross(a1).Unit
		if inf.role == "ring" then
			-- spin about the ring's thinnest local axis
			local sz = p.Size
			local axis = inf.rest.XVector
			if sz.Y <= sz.X and sz.Y <= sz.Z then
				axis = inf.rest.YVector
			elseif sz.Z <= sz.X and sz.Z <= sz.Y then
				axis = inf.rest.ZVector
			end
			if p:IsA("Part") and p.Shape == Enum.PartType.Cylinder then
				axis = inf.rest.XVector
			end
			if j and (j.r1 or j.r0) then
				-- a rig whose ring joint carries the ring's axis as its Y (Orbit Pea)
				local jr = (j.Part1 == p) and j.r1 or j.r0
				axis = (inf.rest.Rotation * jr).YVector
			end
			inf.spinAxis = axis
		end
		if inf.role == "radial" then
			local ang = math.atan2(c.X - h.center.X, c.Z - h.center.Z)
			inf.angle = ang
		end
	end
	h.list = list
	h.info = info
	h.rs0 = rs0
	h.count = #list
	h.motorCount = motorCount
	h.spineMax = spineMax
	-- lights / emitters for the species extras
	h.lights = {}
	for _, d in ipairs(creature:GetDescendants()) do
		if d:IsA("Light") then
			table.insert(h.lights, { d, d.Brightness })
		elseif d:IsA("ParticleEmitter") and not h.emitter then
			h.emitter = d
		end
	end
	return true
end

-- local motion of one part (model-space rotation about its hinge), plus the root-level displacement
local function localMotion(h, inf, P, t, A, cue)
	local F = h.F
	local r = inf.role
	local s = inf.s
	local b = cue.turn
	if inf.link and inf.link > 1 and r ~= "chain" then
		-- outer link of a sided appendage (ClawL_2 ...): a small delayed curl on top of its parent link
		local amp = (r == "claw") and F.claw * 0.6 or F.chain * 0.5
		return fromAxisAngle(inf.axis1, amp * A * sin(P * 0.8 - 0.6 * inf.link + (s > 0 and 0.4 or 0)))
	end
	if r == "spine" or r == "tail" then
		local i = (r == "tail") and (h.spineMax + 1) or (inf.idx or 1)
		-- a long spine (many joints) keeps the same overall bend as a short one
		local norm = 5 / max(5, h.spineMax + 1)
		local w = ((r == "tail") and F.tail or F.spine * (1 + F.spineGrow * (i - 1)) * norm) * A
		if F.kick then
			local env = max(0, sin(P * 0.35))
			w *= 0.2 + 0.8 * env * env
		end
		local ang = w * sin(P * F.spineMul - F.spineLag * i)
		local bend = b * F.spineTurn * norm
		if F.spineAxis == "yaw" then
			return ANG(0, ang + bend, 0)
		end
		local coil = F.coil * (0.6 + 0.4 * sin(TAU * t / 7)) - F.uncoil * cue.pose
		local curl = 0
		if F.tipCurl > 0 and h.spineMax > 0 and i >= h.spineMax then
			curl = F.tipCurl * (0.6 + 0.4 * sin(P * 0.5))
		end
		return ANG(ang + coil + curl, bend * 0.5, 0)
	elseif r == "chain" then
		local i = inf.chain or 1
		local n = h.chainCount
		local j = inf.link or 1
		local off
		local pat = F.chainPattern
		if pat == "clockwise" then
			off = -(i - 1) * TAU / n
		elseif pat == "pairs" then
			off = math.pi * (floor((i - 1) / 2) % 2)
		elseif pat == "sequence" then
			off = -(i - 1) * 0.7
		elseif pat == "tails" then
			off = (i - 1) * F.chainStagger
		elseif pat == "ring" then
			off = (i - 1) * TAU / n
		else
			off = (i - 1) * F.chainStagger
		end
		local mul = F.chainMul * (pat == "tails" and (1 + 0.13 * (i - 1)) or 1)
		local ph = P * mul - F.chainLag * (j - 1) + off
		local curl = F.chain * A * sin(ph) + F.flare * cue.pulse
		local swing = F.chain * 0.6 * A * cos(ph * 0.9 + i)
		if pat == "tails" then
			swing += cue.pose * F.fan * ((i - (n + 1) / 2)) - b * 0.12
		end
		return fromAxisAngle(inf.axis1, curl) * fromAxisAngle(inf.axis2, swing)
	elseif r == "wing" then
		local pair = (inf.idx and inf.idx > 1) and F.wingPair * (inf.idx - 1) or 0
		local flap = F.wing * A * sin(P * F.wingMul + pair) + F.wingSpread * cue.pose
		return ANG(0, 0, s * flap)
	elseif r == "tip" then
		local pair = (inf.idx and inf.idx > 1) and F.wingPair * (inf.idx - 1) or 0
		local flap = F.tip * A * sin(P * F.wingMul + pair - F.tipLag)
		return ANG(0, 0, s * flap)
	elseif r == "fin" then
		local off = -(inf.idx and (inf.idx - 1) * F.finLag or 0)
		local ph = P * F.finMul + off
		local flap = F.fin * A * sin(ph)
		local sweep = F.finSweep * A * sin(ph + 1.2)
		return ANG(0, s * sweep, s * flap)
	elseif r == "radial" then
		local n = h.chainCount
		local ph = P * F.finMul - (inf.chain or 1) * TAU / max(n, 1)
		return fromAxisAngle(inf.axis1, F.fin * A * sin(ph))
	elseif r == "dorsal" then
		local amp = F.dorsal * A
		if F.kick then
			local env = max(0, sin(P * 0.35))
			amp *= 0.3 + 0.7 * env
		end
		return ANG(0, 0, amp * sin(P * max(1, F.finMul) + 0.6))
	elseif r == "limb" then
		local idx = inf.idx or 1
		local right = s > 0 and 1 or 0
		local pat = F.limbPattern
		local off
		if pat == "groups" then
			off = math.pi * ((idx + right) % 2)
		elseif pat == "wave" then
			off = -F.limbLag * (idx - 1) + math.pi * right
		elseif pat == "sync" then
			off = (idx - 1) * math.pi * 0.5
		elseif pat == "frontsync" then
			off = (idx > 1) and (math.pi * right + math.pi * 0.5) or 0
		elseif pat == "opposite" then
			off = math.pi * right + (idx - 1) * math.pi * 0.5
		else -- alt: sides opposite, pairs opposite (diagonal gait)
			off = math.pi * ((right + idx - 1) % 2) + (idx - 1) * 0.3
		end
		local ph = P * F.limbMul + off
		local stroke = F.limbSweep * A * sin(ph)
		local lift = F.limb * A * sin(ph - 1.3)
		return ANG(0, s * stroke, s * lift)
	elseif r == "ear" then
		local ang = F.ear * A * sin(P * F.bobMul - F.earLag)
		local lean = -b * F.earTurn
		return ANG(ang, 0, (s ~= 0 and s or 1) * 0.5 * ang + lean)
	elseif r == "claw" then
		local open = F.claw * A * (0.6 + 0.4 * sin(P * 0.5 + s)) + F.clawApproach * cue.approach
		return ANG(0.25 * open * sin(P * 0.7), -s * open, 0)
	elseif r == "top" or r == "pendulum" then
		local k = (inf.idx or 0) * 0.8 + (s > 0 and 1.7 or 0)
		local sway = F.top * A * sin(P * F.topMul - k)
		return ANG(sway, 0, 0.6 * sway * cos(P * 0.7 + k) - b * 0.1)
	elseif r == "head" then
		return ANG(F.head * A * sin(P + 0.5), 0.12 * b, 0)
	elseif r == "jaw" then
		local g = F.jaw * A * (0.5 + 0.5 * sin(P * 0.7)) + F.jawApproach * cue.approach + F.jawReveal * cue.pose + cue.gape
		return ANG(-g, 0, 0)
	elseif r == "shell" then
		if F.shellOpen > 0 then
			local open = F.shellOpen * max(0.5 - 0.5 * cos(TAU * t / F.shellPeriod), cue.pose)
			return ANG(open, 0, 0)
		end
		return ANG(F.shellTilt * (A * sin(P * 0.5) + cue.pulse), 0, 0)
	elseif r == "ring" then
		return fromAxisAngle(inf.spinAxis, TAU * t / F.ringPeriod)
	elseif r == "halo" then
		return ANG(F.haloTilt * sin(P * 0.4), 0, F.haloTilt * cos(P * 0.33))
	elseif r == "shard" then
		return ANG(0, TAU * t / F.orbitPeriod, 0)
	end
	return nil
end

local function blendedCue(h, t)
	-- mode cross-fade, as a pure function of t
	local u = smooth((t - h.modeT) / h.blendTime)
	local a, bm = h.from, h.to
	local function mix(k)
		return a[k] + (bm[k] - a[k]) * u
	end
	return mix("amp"), mix("approach"), mix("pose"), mix("turn") * h.turnDir
end

-- phase (radians) at time t, continuous across speed changes (closed form per segment)
local function phaseAt(h, t)
	local dt = t - h.phaseT
	if dt < 0 then
		-- time went backwards (a new timeline): restart the segment here
		h.phaseT = t
		h.phase0 = (t + h.seed) * h.speed1
		h.speed0 = h.speed1
		dt = 0
	end
	local D = h.blendTime
	local s0, s1 = h.speed0, h.speed1
	local ramp = (dt < D) and (dt * dt / (2 * D)) or (dt - D / 2)
	return h.phase0 + s0 * dt + (s1 - s0) * ramp
end

function Handle:_pose(t, cueOverride)
	if not self.active then
		return
	end
	local root = self.root
	if root.Parent == nil then
		return
	end
	local F = self.F
	local amp, approach, pose, turn
	local gape = 0
	if cueOverride then
		amp, approach, pose, turn, gape = cueOverride.amp, cueOverride.approach, cueOverride.pose, cueOverride.turn, cueOverride.gape or 0
	else
		amp, approach, pose, turn = blendedCue(self, t)
	end
	self.lastT = t
	local cycles = phaseAt(self, t)
	local P = TAU * F.freq * cycles
	local k = max(root.Size.X, 1e-3) -- studs per normalised unit now (rest offsets were divided by Root.Size.X)
	self.lastScale = k / self.rs0
	-- pulse cue (jelly bell, nautilus jet): sharp contraction, slow release
	local pulse = 0
	if F.pulse then
		local u = ((t + self.seed) / F.pulse) % 1
		pulse = (u < 0.18) and smooth(u / 0.18) or (1 - smooth((u - 0.18) / 0.82))
	end
	local cue = { turn = turn, approach = approach, pose = pose, gape = gape, pulse = pulse }
	-- root-level displacement (about the model centre)
	local H = self.height * k
	local L = self.length * k
	local bobY = F.bob * H * amp * sin(P * F.bobMul) + F.pulseLift * H * pulse
	local surge = F.surge * L * amp * sin(P)
	local pitch = F.pitch * amp * sin(P * F.bobMul + 0.9)
	local roll = F.roll * amp * sin(P * 0.5 + 0.3) - F.bank * turn
	local yaw = F.sway * amp * sin(P) + 0.04 * turn
	local c = self.center * k
	local G = CF(c) * CF(0, bobY, surge) * ANG(pitch, yaw, roll) * CF(-c)
	local disp = {}
	local desired = {}
	local info = self.info
	local rootCF = root.CFrame
	local moveParts, moveCFs = self.moveParts, self.moveCFs
	table.clear(moveParts)
	table.clear(moveCFs)
	for _, p in ipairs(self.list) do
		local inf = info[p]
		local restS = inf.rest - inf.rest.Position + inf.rest.Position * k
		local parentDisp = inf.parent and disp[inf.parent] or G
		local q = localMotion(self, inf, P, t, amp, cue)
		local d
		if q then
			local hinge = inf.hinge * k
			d = parentDisp * CF(hinge) * q * CF(-hinge)
		else
			d = parentDisp
		end
		disp[p] = d
		local want = d * restS
		desired[p] = want
		if inf.drive == "cframe" then
			table.insert(moveParts, p)
			table.insert(moveCFs, rootCF * want)
		end
	end
	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end
	if self.transformCount > 0 then
		for p, j in pairs(self.joints) do
			local p0, p1 = j.Part0, j.Part1
			local d0 = (p0 == root) and IDENTITY or desired[p0]
			local d1 = (p1 == root) and IDENTITY or desired[p1]
			if d0 and d1 then
				j.Transform = j.C0:Inverse() * d0:Inverse() * d1 * j.C1
			end
		end
	end
	-- species extras: light breathing, one bubble per period (near and not low quality only)
	local X = self.X
	if X.glow and #self.lights > 0 then
		local g = 0.78 + 0.22 * sin(TAU * (t + self.seed) / X.glow)
		for _, l in ipairs(self.lights) do
			if l[1].Parent then
				l[1].Brightness = l[2] * g
			end
		end
	end
	if X.emit and self.emitter and (self.manual or self.near) and quality > 3 then
		local slot = floor((t + self.seed) / X.emit)
		if self.emitSlot ~= slot then
			if self.emitSlot ~= nil and self.emitter.Parent and self.emitter.Rate == 0 then
				pcall(self.emitter.Emit, self.emitter, 1)
			end
			self.emitSlot = slot
		end
	end
end

function Handle:step(t)
	if not self.active then
		return
	end
	if not self.manual then
		self.manual = true
		removeAuto(self)
	end
	if type(t) ~= "number" or t ~= t then
		return
	end
	self:_pose(t)
end

-- frame = OceanReveal.Motion.sample(t, aspect, reduced): approach builds through the swim to the bite,
-- the reveal pose follows the kit's own pose ease, the bite gape follows the kit's gape cue.
function Handle:reveal(t, frame)
	if not self.active then
		return
	end
	if not self.manual then
		self.manual = true
		removeAuto(self)
	end
	if type(t) ~= "number" or t ~= t then
		return
	end
	local f = type(frame) == "table" and frame or {}
	local pose = tonumber(f.pose) or 0
	local approach = tonumber(f.approach) or 0
	approach = approach * (1 - pose)
	local gape = 0
	if type(f.gape) == "number" then
		gape = clamp(f.gape - 0.053, 0, 0.8) * 0.35 * (1 - pose)
	end
	self:_pose(t, { amp = 1 - 0.25 * pose, approach = approach, pose = pose, turn = 0, gape = gape })
end

function Handle:setMode(mode, o)
	if not self.active then
		return
	end
	local m = MODES[mode]
	if not m then
		return
	end
	local t = self.lastT or (os.clock() - clockStart)
	-- freeze the current blend as the new start
	local amp, approach, pose, turn = blendedCue(self, t)
	local dir = (type(o) == "table" and tonumber(o.turn)) or (mode == "turn" and 1) or self.turnDir
	self.phase0 = phaseAt(self, t)
	self.phaseT = t
	self.speed0 = self.speed1
	self.speed1 = m.speed
	self.from = { amp = amp, approach = approach, pose = pose, turn = (self.turnDir ~= 0) and turn / self.turnDir or 0 }
	self.to = m
	self.turnDir = clamp(dir or 1, -1, 1)
	self.modeT = t
	self.mode = mode
end

function Handle:destroy()
	if self.dead then
		return
	end
	self.dead = true
	removeAuto(self)
	if self.active and self.root.Parent then
		pcall(function()
			for _, j in pairs(self.joints) do
				if j.Parent then
					j.Transform = IDENTITY
				end
			end
			local k = max(self.root.Size.X, 1e-3)
			local parts, cfs = {}, {}
			for _, p in ipairs(self.list) do
				local inf = self.info[p]
				if inf.drive == "cframe" and p.Parent then
					table.insert(parts, p)
					table.insert(cfs, self.root.CFrame * (inf.rest - inf.rest.Position + inf.rest.Position * k))
				end
			end
			if #parts > 0 then
				workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
			end
			for _, l in ipairs(self.lights) do
				if l[1].Parent then
					l[1].Brightness = l[2]
				end
			end
		end)
	end
	if self.link then
		self.link:Disconnect()
		self.link = nil
	end
	self.active = false
end

function CreatureMotion.attach(model, mode, opts)
	opts = type(opts) == "table" and opts or {}
	local creature = findCreature(model)
	if not creature then
		return NOOP
	end
	local family = creature:GetAttribute("Family")
	local root = rootOf(creature)
	if type(family) ~= "string" or not root then
		return NOOP
	end
	local kitId = creature:GetAttribute("KitId")
	local h = setmetatable({}, Handle)
	h.family = family
	h.kitId = kitId
	h.model = creature
	h.root = root
	h.F = profileOf(family, kitId)
	if creature:GetAttribute("Baked") == true then
		h.F = bakedProfile(h.F, family, kitId) -- (phase 28)
	end
	h.X = KIT[kitId] or {}
	local tpl = (typeof(opts.template) == "Instance" and opts.template:IsA("Model")) and opts.template or nil
	local ok, res = pcall(analyse, h, creature, root, family, tpl)
	if not ok or not res then
		if not ok then
			warn("[CreatureMotion] " .. creature:GetFullName() .. ": " .. tostring(res))
		end
		return NOOP
	end
	h.joints = {}
	h.transformCount = 0
	for p, inf in pairs(h.info) do
		if inf.drive == "transform" then
			for _, m in ipairs(creature:GetDescendants()) do
				if m:IsA("Motor6D") and (m.Part1 == p or m.Part0 == p) and not h.joints[m] then
					local other = (m.Part1 == p) and m.Part0 or m.Part1
					if other == root or (h.info[other] ~= nil) then
						h.joints[m] = m
						h.transformCount += 1
					end
				end
			end
		end
	end
	local jointsByKey = {}
	for m in pairs(h.joints) do
		jointsByKey[m] = m
	end
	h.joints = jointsByKey
	h.drive = (h.transformCount > 0) and "transform" or "cframe"
	h.moveParts, h.moveCFs = {}, {}
	h.active = true
	h.manual = opts.manual == true
	h.seed = tonumber(opts.seed) or (math.random() * 20)
	h.blendTime = max(0.05, tonumber(opts.blend) or 0.4)
	local m = MODES[mode] or MODES.swim
	h.mode = MODES[mode] and mode or "swim"
	h.from, h.to = m, m
	h.turnDir = clamp(tonumber(opts.turn) or 1, -1, 1)
	h.modeT = -math.huge
	h.speed0, h.speed1 = m.speed, m.speed
	h.phaseT = 0
	h.phase0 = h.seed * m.speed
	h.lastScale = 1
	h.link = creature.Destroying:Connect(function()
		h:destroy()
	end)
	if not h.manual then
		addAuto(h)
	end
	return h
end

-- test hook: the profile a family / species would use (read-only copy)
function CreatureMotion.profile(family, kitId)
	return table.clone(profileOf(family, kitId))
end

return CreatureMotion
