--!nonstrict
-- LIFT THE OCEAN! / FishFactory (shared). The 72 creatures (+ the 36 rigs of phase 20 and the 90 Beyond
-- Cosmic bodies of phase 28: see bakedRig), built from the owner's models in
-- ReplicatedStorage.OceanAssets.Creatures[<creature id>] (a missing model becomes a simple
-- placeholder blob), plus one cheap rigid animator that works on server-built replicated
-- models and on client-built ones.
--
-- API
--   FishFactory.build(speciesId, opts?) -> Model   unparented. PrimaryPart "Root" (1x1x1, invisible,
--                                                  anchored); the nose points along Root.LookVector.
--                                                  The longest side equals FishFactory.length(id).
--                                                  opts.length = exact longest side (studs),
--                                                  opts.maxLength = cap for it (tank lanes).
--   (phase 17) RARITY BELONGS TO THE COPY. Every size below follows the tier that is PASSED: the
--   copy's rolled rarity (Result.tier, a tank row's tier, an exhibit's variant.tier), as a number
--   1..6 or as the rarity's name. Only a caller that passes no tier gets the species' own legacy
--   tier (old callers, old scenery). A Common Wildtide Stag is built small, a Secret Sunstar Koi big.
--   (phase 19) ONE RARITY-TO-SIZE CURVE for every view (the lead's decision): relative length of a
--   copy = RARITY x SIZE, Common Standard = 1. Rarity is the big, obvious step (Common 1, Uncommon
--   1.18, Rare 1.40, Epic 1.68, Legendary 2.05, Secret 2.60); the size variant is a smaller bonus
--   inside a rarity (Standard 1, Large 1.12, Giant 1.26, Colossal 1.42). FishFactory.curve(tier, size).
--   FishFactory.length(speciesId, size?, tier?) -> number        1.86 studs (0.62 * cube 3.0) * curve
--   FishFactory.cubeSize(speciesId, size?, tier?) -> number      3.0 * curve, never over 10 (the span
--                                                  between the two weights: only a Secret Colossal)
--   FishFactory.tankLength(speciesId, size?, tier?) -> number    longest side in the big aquarium:
--                                                  anchor * curve ^ g per species. A Standard copy is
--                                                  never longer than 10, taller than its layer (5.4)
--                                                  or wider than its lane (8); a bigger size gets
--                                                  those limits x its size factor. The anchor (Common
--                                                  Standard) is 3.6 when the Secret Standard fits
--                                                  at 2.6x, else limit / 2.6 (not under 2.7, then g
--                                                  < 1 compresses the steps): every rarity and size
--                                                  step is strictly bigger, nothing is clamped flat.
--                                                  PierBuilder.setExhibit builds with it.
--   FishFactory.revealScale(tier, size) -> number  share of the catch reveal's stage: the curve mapped
--                                                  linearly onto 0.45 (Common Standard) .. 1.0 (Secret
--                                                  Colossal)
--   FishFactory.lengthOf(model) -> number          the longest side this model was built with
--   (phase 20) NATURAL SIZES (decision 3): what a creature LOOKS like in the reveal, the dive approach
--   and the aquarium comes from ReplicatedStorage.Ocean.CreatureSizing (natural span x size x a mild
--   rarity factor). The catch CUBE keeps the curve above (length / cubeSize: a container, 3.0 .. 10).
--   FishFactory.visualLength(id, size?, tier?) -> studs | nil   CreatureSizing's visual length
--   FishFactory.naturalExtent(id, size?, tier?) -> Vector3 | nil (width, height, nose to tail) at it
--   FishFactory.tankPlan(residents) -> plan       ONE habitat scale for one tank (decision 4):
--                                                  residents = { { slot, id, size, tier, mutation }, ... };
--                                                  plan = { scale, floorHits, bySlot = { [slot] =
--                                                  { length, extent, visual, floored } } }. Every
--                                                  resident keeps its share of the others' size;
--                                                  none is shown shorter than CreatureSizing.FLOOR.
--   FishFactory.tankLength(id, size?, tier?)       the length of that copy alone in a tank (plan of one)
--   FishFactory.tankRest(center, extent) -> Vector3 a lot-local resting point that keeps a body of
--                                                  that extent (nose -Z) inside the water
--   NEW MODELS (decision 5: Root + Motor6D rig, nose -Z, attribute Family): build() returns the
--   rig itself (Root anchored, every other part unanchored / massless / inert) scaled to the length;
--   pose() moves its Root and lets ReplicatedStorage.Ocean.CreatureMotion drive the joints
--   (opts.mode: "idle" | "swim" | "turn" | "approach" | "reveal" | "aquarium"; client only; until
--   CreatureMotion exists the rig is shown still). A new species whose model is not there yet gets
--   an empty, invisible model (attribute Missing) and ONE development warning: no placeholder.
--   FishFactory.glowColor(speciesId) -> Color3     the creature's glow colour
--   FishFactory.pose(model, rootCFrame, t, opts?)  opts = { flick, puff, speed, scale }
--   FishFactory.setSilhouette(model, alpha)        0 = true colours .. 1 = near-black navy silhouette
--   FishFactory.setTransparency(model, alpha)      0 = opaque .. 1 = invisible
--
-- VARIANTS (phase 7: sizes and mutations; every argument below is optional)
--   size     "Standard" | "Large" | "Giant" | "Colossal"       x1 / 1.12 / 1.26 / 1.42 (phase 19)
--   mutation "Natural" | "Gilded" | "Prismatic" | "Celestial"
--   tier     1 Common .. 6 Secret                              x1 / 1.18 / 1.40 / 1.68 / 2.05 / 2.60
--   FishFactory.variantScale(tier, size) -> number  tier scale x size scale = FishFactory.curve.
--   (Config.sizes[].scale and Config.tierScale are the old phase 7 numbers; no view reads them.)
--   FishFactory.sizeScale(size) / .tierScale(tier)  the two factors on their own
--   FishFactory.build(id, { size, mutation, tier }) the creature at that size, wearing that mutation,
--                                                  as big as a copy of rarity `tier` (a number or a
--                                                  name; opts.tierName is read as well): the curve.
--   FishFactory.tierIndex(tier) -> 1..6 | nil      a rarity given as a number or a name
--   FishFactory.length(id, size?, tier?)           FishFactory.cubeSize(id, size?, tier?) (never over 10)
--   FishFactory.tankLength(id, size?, tier?)       a bigger size swims bigger, never bigger than the tank
--   FishFactory.tankCenter(center, height, length?)  `center` (lot-local) moved up / down so a creature
--                                                  `height` tall stays between the bed and the surface
--   FishFactory.extentOf(model) -> Vector3         (width, height, nose-to-tail) the model was built with
--   FishFactory.applyVariant(model, mutation, opts?)  dress any creature model (one built here, or a
--                                                  plain clone of an OceanAssets model) in a mutation.
--                                                  opts.viewport = true: no lights (ViewportFrame).
--                                                  Natural / nil removes the dress. Returns true when
--                                                  the model wears one afterwards.
--   FishFactory.stepVariant(model, t, alpha?)      animate the dress of a model that pose() does not
--                                                  drive (pose() does it by itself). alpha 0..1 fades it.
--   FishFactory.mutationColor(mutation, t?)        gold / the rainbow at time t / star blue; nil = Natural
--   The dress is made of parts only (it shows in a ViewportFrame as well as in the world): a thin
--   tinted shell over the skin, a few sparkles; Celestial adds a halo, orbiting stars and a trail.
--   Model "Variant" inside the creature; its parts carry V (kind), VT, VI attributes so the dress
--   of a server-built creature animates on every client. One updater per creature (inside pose()),
--   nothing runs for a creature nobody poses.
--
-- MODEL LAYOUT (what build() returns)
--   <speciesId> (Model)   attributes SpeciesId, ModelKey, Real, Length, Glow (Color3), PartCount, Seed
--     Root                invisible primary part
--     Skin (Model)        Body + Glow1..Glow3: the owner's meshes (textured; the Glow bands are Neon)
--     Halo1..Halo3        untextured Neon copies of the Glow bands in the creature's glow colour.
--                         pose() fades them in and out as a travelling wave: light runs 1 -> 2 -> 3.
--
-- NOTES
--   * The imported models have their nose toward +X of the model pivot (the importer turns the
--     glTF half a turn about Y); NOSE_FIX turns that onto Root's LookVector.
--   * A textured MeshPart ignores its Color, so a silhouette is made by taking the texture off
--     (alpha >= 0.5) and, on the way to full colour, by a navy Highlight fill over the Skin.
--   * Every part stores RestPos / RestRot / BaseSize (and Tex) attributes at build time: the
--     Lua-side records live in a weak-keyed cache and are rebuilt lazily from them, so pose()
--     works on a model that was built on the server and replicated to a client.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))

local Catalog = nil
do
	local module = Ocean:WaitForChild("Catalog", 10)
	if module then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" then
			Catalog = result
		end
	end
end

-- (phase 20) the one source of shown sizes, and the new models' motion (looked up lazily: CONTENT
-- installs it while this runs; a missing or broken module leaves the rigs still)
local Sizing = nil
do
	local module = Ocean:FindFirstChild("CreatureSizing")
	if module then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" then
			Sizing = result
		end
	end
end
local RunService = game:GetService("RunService")
local IS_CLIENT = RunService:IsClient()
local Motion = nil
local motionLooked = nil
local function motionModule()
	if Motion then
		return Motion
	end
	local now = os.clock()
	if motionLooked and now - motionLooked < 3 then
		return nil
	end
	motionLooked = now
	local module = Ocean:FindFirstChild("CreatureMotion")
	if module then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" and type(result.attach) == "function" then
			Motion = result
		end
	end
	return Motion
end
local warned = {}
local function devWarn(key, text)
	if not warned[key] then
		warned[key] = true
		warn("[FishFactory] " .. text)
	end
end

local FishFactory = {}

local PI = math.pi
local sin = math.sin
local abs = math.abs
local floor = math.floor
local V3 = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local IDENT = CFrame.new()

local NOSE_FIX = ANG(0, PI / 2, 0) -- model +X (nose) -> Root -Z (LookVector)
local LENGTH_PER_CUBE = 0.62
local DEFAULT_CUBE = 3
local TANK_MIN = 3.6 -- longest side of the smallest creature in the aquarium
local TANK_MAX = 10 -- and of the largest
local TANK_MAX_HEIGHT = 5.4 -- no creature is taller than its swimming layer
local TANK_MAX_WIDTH = 8 -- or much wider than its lane

local HALO_PEAK = 0.62 -- opacity of a halo at the crest of the wave
local HALO_SIL = 0.34 -- opacity of the halos on a full silhouette (a faint tease in the murk)
local HALO_STEPS = 32 -- transparency is quantised so most frames write nothing
local GLOW_TICK = 0.04 -- seconds between glow updates
local WAVE_RATE = 2.6 -- radians per second
local WAVE_LAG = 1.15 -- phase lag from one band to the next

local WHITE = Color3.new(1, 1, 1)
local SIL_NAVY = Color3.fromRGB(9, 16, 38)
local DEFAULT_GLOW = Color3.fromRGB(0, 239, 255)
local NEON = Enum.Material.Neon
local SMOOTH = Enum.Material.SmoothPlastic

-- variants: THE rarity-to-size curve (phase 19; see the header). Relative length, Common Standard = 1.
local TIER_SCALE = { 1.00, 1.18, 1.40, 1.68, 2.05, 2.60 }
local SIZE_SCALE = { Standard = 1, Large = 1.12, Giant = 1.26, Colossal = 1.42 }
local CURVE_TOP = 2.60 * 1.42 -- Secret Colossal
local REVEAL_LOW, REVEAL_HIGH = 0.45, 1.0 -- the reveal's share of its stage: Common Standard .. Secret Colossal
local TANK_COMMON_MIN = 2.7 -- (phase 19) the smallest Common Standard anchor in the aquarium
local CUBE_MAX = 10 -- a catch cube never grows past the span between the two weights
local GOLD = Color3.fromRGB(255, 210, 74) -- FFD24A
local GOLD_HOT = Color3.fromRGB(255, 238, 168)
local GOLD_DEEP = Color3.fromRGB(255, 184, 34)
local GOLD_BAND = Color3.fromRGB(255, 196, 48)
local STAR_BLUE = Color3.fromRGB(185, 243, 255) -- B9F3FF
local VARIANT_STEPS = 24 -- shell transparency is quantised like the halos

local function sizeScaleOf(size)
	return SIZE_SCALE[size] or 1
end

-- (phase 17) the cube of a COPY by its rolled rarity. Phase 19: 3.0 x the curve's rarity factor
-- (3.0 / 3.54 / 4.2 / 5.04 / 6.15 / 7.8); Catalog.tierCube carries the same numbers for readers of
-- the Catalog, but the curve above is the one source (a stale Catalog cannot bend it).
local CUBE_BY_TIER = {}
for i, k in ipairs(TIER_SCALE) do
	CUBE_BY_TIER[i] = DEFAULT_CUBE * k
end
local TIER_INDEX = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Secret = 6 }

-- a rarity given as a number (1..6) or as its name -> 1..6; nil when the caller gave none
local function tierIndexOf(tier)
	if type(tier) == "string" then
		local named = TIER_INDEX[tier]
		if named then
			return named
		end
	end
	local n = tonumber(tier)
	if n == nil or n ~= n then
		return nil
	end
	return math.clamp(math.floor(n + 0.5), 1, #TIER_SCALE)
end

local function tierScaleOf(tier)
	return TIER_SCALE[tierIndexOf(tier) or 1]
end

-- cube edge (studs) of a copy: by the tier that was passed, else by the species' legacy tier
local function cubeOf(rec, tier)
	local t = tierIndexOf(tier) or (rec and tierIndexOf(rec.tier))
	if t then
		return CUBE_BY_TIER[t]
	end
	return rec and tonumber(rec.cube) or DEFAULT_CUBE
end

-- the six phase 1 species map onto the six Shallows creatures (old callers keep working)
local ALIAS = {
	Goldfish = "01-Sunstar-Koi",
	Clownfish = "02-Firefly-Clownfox",
	Pufferfish = "03-Thunderpuff",
	GreenSeaTurtle = "04-Lotus-Isle-Turtle",
	Sailfish = "05-Dawnbreaker-Marlin",
	PearlCrab = "06-Pearlclaw-Titan",
}

local byId = {}
if Catalog and type(Catalog.creatures) == "table" then
	for _, rec in ipairs(Catalog.creatures) do
		if type(rec) == "table" and type(rec.id) == "string" then
			byId[rec.id] = rec
		end
	end
end
-- (phase 20) the 36 new species (Catalog.expansion rows: no legacy tier, cube or rate)
if Catalog and type(Catalog.expansion) == "table" then
	for _, rec in ipairs(Catalog.expansion) do
		if type(rec) == "table" and type(rec.id) == "string" then
			byId[rec.id] = rec
		end
	end
end
-- (phase 28) the 90 Beyond Cosmic species (Catalog.frontier rows, 109..198)
if Catalog and type(Catalog.frontier) == "table" then
	for _, rec in ipairs(Catalog.frontier) do
		if type(rec) == "table" and type(rec.id) == "string" then
			byId[rec.id] = rec
		end
	end
end

-- record (or nil) and the model key for any id a caller may pass
local function resolve(speciesId)
	local key = tostring(speciesId)
	local rec = byId[key]
	if not rec and ALIAS[key] then
		key = ALIAS[key]
		rec = byId[key]
	end
	if not rec then
		local species = Config.species
		if type(species) == "table" then
			rec = species[speciesId] or species[key]
		end
	end
	return rec, key
end

local function glowOf(rec)
	if rec then
		local glow = rec.glow
		if typeof(glow) == "Color3" then
			return glow
		end
		if type(glow) == "string" then
			local ok, color = pcall(Color3.fromHex, glow)
			if ok and typeof(color) == "Color3" then
				return color
			end
		end
	end
	return DEFAULT_GLOW
end

local kitToCatalog = nil
local function findAsset(key)
	local assets = ReplicatedStorage:FindFirstChild("OceanAssets")
	local folder = assets and assets:FindFirstChild("Creatures")
	local model = folder and folder:FindFirstChild(key)
	if model and model:IsA("Model") then
		return model
	end
	-- (phase 28) a Beyond Cosmic kit id ("exp2_heartseed") -> the model of its catalog id
	if folder and Sizing and type(Sizing.catalog) == "table" and type(key) == "string" and string.sub(key, 1, 5) == "exp2_" then
		if not kitToCatalog then
			kitToCatalog = {}
			for catalogId, kit in pairs(Sizing.catalog) do
				kitToCatalog[kit] = catalogId
			end
		end
		local alt = kitToCatalog[key] and folder:FindFirstChild(kitToCatalog[key])
		if alt and alt:IsA("Model") then
			return alt
		end
	end
	return nil
end

-- (phase 20) a new model (decision 5): a Family attribute and Motor6D joints. The 72 have neither.
local function isRig(source)
	return source ~= nil and source:GetAttribute("Family") ~= nil and source:FindFirstChildWhichIsA("Motor6D", true) ~= nil
end

-- (phase 20) one of the 36 new species (a Catalog.expansion row, a Config record marked so, or a
-- kit id "exp1_..."): never drawn as a placeholder
local function isExpansion(key, rec)
	if type(rec) == "table" and rec.frontier == true then
		return false -- (phase 28) a Beyond Cosmic row (also marked expansion): a missing body gets the placeholder
	end
	if type(rec) == "table" and rec.expansion == true then
		return true
	end
	if Sizing then
		local ok, kit = pcall(Sizing.kitId, key)
		if ok and type(kit) == "string" and string.sub(kit, 1, 5) == "exp1_" then
			return true
		end
	end
	return false
end

-- (phase 28) the 90 Beyond Cosmic bodies (OceanAssets.Creatures 109..198, attribute Baked): the kit's
-- rigid geometry (every part anchored, no joints, nose -Z, Root at the centre, RevealMouth on Root).
-- build() makes a one-joint rig of it: an invisible core "Body" on ONE Motor6D from Root and every
-- visible part welded (Weld) to the core, so CreatureMotion moves the whole body with one Transform
-- (the kit's whole-body swimming) and the reveal keeps it as a rig. Rigged once per species and cached
-- (at most BAKED_CACHE_MAX, unparented), then cloned by buildRig like any rig template. A missing or
-- broken body: a placeholder blob and one warning (the catch itself is never touched).
local function isFrontier(key, rec)
	if type(rec) == "table" and rec.frontier == true then
		return true
	end
	if Sizing then
		local ok, kit = pcall(Sizing.kitId, key)
		if ok and type(kit) == "string" and string.sub(kit, 1, 5) == "exp2_" then
			return true
		end
	end
	return false
end
local bakedCache = {}
local bakedCount = 0
local BAKED_CACHE_MAX = 24
local function bakedRig(key, source)
	local cached = bakedCache[key]
	if cached and cached.source == source then
		return cached.rig
	end
	local rig = source:Clone()
	local root = rig and rig:FindFirstChild("Root")
	if not (root and root:IsA("BasePart")) then
		if rig then
			rig:Destroy()
		end
		error("no Root part", 0)
	end
	rig.PrimaryPart = root
	rig:PivotTo(IDENT)
	local core = Instance.new("Part")
	core.Name = "Body"
	core.Size = V3(0.05, 0.05, 0.05)
	core.Transparency = 1
	core.CFrame = root.CFrame
	core.Anchored = false
	core.CanCollide = false
	core.CanQuery = false
	core.CanTouch = false
	core.CastShadow = false
	core.Massless = true
	local motor = Instance.new("Motor6D")
	motor.Name = "Body"
	motor.Part0 = root
	motor.Part1 = core
	motor.Parent = core
	core.Parent = rig
	local count = 0
	for _, d in ipairs(rig:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root and d ~= core then
			d.Anchored = false
			local weld = Instance.new("Weld")
			weld.Part0 = core
			weld.Part1 = d
			weld.C0 = core.CFrame:ToObjectSpace(d.CFrame)
			weld.Parent = d
			count = count + 1
		end
	end
	if count == 0 then
		rig:Destroy()
		error("empty body", 0)
	end
	if bakedCount >= BAKED_CACHE_MAX then
		for _, c in pairs(bakedCache) do
			c.rig:Destroy()
		end
		table.clear(bakedCache)
		bakedCount = 0
	end
	bakedCache[key] = { source = source, rig = rig }
	bakedCount = bakedCount + 1
	return rig
end

----------------------------------------------------------------------------------------
-- construction
----------------------------------------------------------------------------------------
-- rest = offset from Root (Root sits at the identity while building)
local function finish(part, size, rest)
	part.Size = size
	part.CFrame = rest
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	local rx, ry, rz = rest:ToOrientation()
	part:SetAttribute("RestPos", rest.Position)
	part:SetAttribute("RestRot", V3(rx, ry, rz))
	part:SetAttribute("BaseSize", size)
end

-- the owner's model, scaled so its longest side is `target`, nose along Root's LookVector
local function buildReal(model, source, target, glow)
	-- (phase 20) a new model faces -Z already (it has a Root): no nose fix, and its Root is not skin
	local minusZ = source:FindFirstChild("Root") ~= nil
	local noseFix = minusZ and IDENT or NOSE_FIX
	local clone = source:Clone()
	local pivot = clone:GetPivot()
	local items = {}
	local lo = V3(math.huge, math.huge, math.huge)
	local hi = V3(-math.huge, -math.huge, -math.huge)
	local texture = ""
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") and not (minusZ and d.Name == "Root" and d.Parent == clone) then
			local rel = pivot:ToObjectSpace(d.CFrame)
			local h = d.Size * 0.5
			local rv, uv, lv = rel.RightVector, rel.UpVector, rel.LookVector
			local e = V3(
				abs(rv.X) * h.X + abs(uv.X) * h.Y + abs(lv.X) * h.Z,
				abs(rv.Y) * h.X + abs(uv.Y) * h.Y + abs(lv.Y) * h.Z,
				abs(rv.Z) * h.X + abs(uv.Z) * h.Y + abs(lv.Z) * h.Z
			)
			lo = lo:Min(rel.Position - e)
			hi = hi:Max(rel.Position + e)
			items[#items + 1] = { part = d, rel = rel }
			if d.Name == "Body" and d:IsA("MeshPart") and d.TextureID ~= "" then
				texture = d.TextureID
			end
		end
	end
	local size = hi - lo
	local longest = math.max(size.X, size.Y, size.Z)
	if #items == 0 or longest < 0.05 or longest ~= longest then
		clone:Destroy()
		return false
	end
	local k = target / longest
	local centre = (lo + hi) * 0.5

	local skin = Instance.new("Model")
	skin.Name = "Skin"
	for _, item in ipairs(items) do
		local part = item.part
		local rel = item.rel
		local rest = noseFix * (CF((rel.Position - centre) * k) * rel.Rotation)
		local band = tonumber(string.match(part.Name, "^Glow(%d)$"))
		for _, child in ipairs(part:GetChildren()) do
			-- the imported SurfaceAppearance of the Glow meshes renders grey: the palette texture
			-- goes straight onto the MeshPart instead (same UVs as the Body)
			if child:IsA("SurfaceAppearance") then
				if texture == "" and child.ColorMap ~= "" then
					texture = child.ColorMap
				end
				child:Destroy()
			end
		end
		local tex = ""
		if part:IsA("MeshPart") then
			if part.TextureID == "" and texture ~= "" then
				part.TextureID = texture
			end
			tex = part.TextureID
		end
		part.Color = WHITE
		part.Material = band and NEON or SMOOTH
		part.Transparency = 0
		part.Reflectance = 0
		finish(part, part.Size * k, rest)
		part:SetAttribute("Tex", tex)
		if band then
			part:SetAttribute("Band", band)
			local halo = part:Clone()
			halo.Name = "Halo" .. band
			if halo:IsA("MeshPart") then
				halo.TextureID = ""
			end
			halo.Material = NEON
			halo.Color = glow
			halo.Transparency = 1
			halo:SetAttribute("Band", nil)
			halo:SetAttribute("Tex", nil)
			halo:SetAttribute("Halo", band)
			halo.Parent = model
		end
		part.Parent = skin
	end
	skin.Parent = model
	clone:Destroy()
	-- extent in Root axes: (width, height, nose to tail)
	if minusZ then
		return true, V3(size.X * k, size.Y * k, size.Z * k)
	end
	return true, V3(size.Z * k, size.Y * k, size.X * k)
end

-- (phase 20) a new model: the rig itself, Root at the identity (nose along Root.LookVector, -Z),
-- scaled so its longest side is `target`. Root stays anchored; every other part is unanchored,
-- massless and inert, joined as authored, so CreatureMotion can drive Motor6D.Transform.
-- Returns the model and its extent (width, height, nose to tail), or nil.
local STRIP = { "LuaSourceContainer", "Sound", "ProximityPrompt", "ClickDetector", "Humanoid", "PackageLink" }
local function buildRig(source, target)
	local clone = source:Clone()
	local root = clone:FindFirstChild("Root")
	if not (root and root:IsA("BasePart")) then
		clone:Destroy()
		return nil
	end
	for _, d in ipairs(clone:GetDescendants()) do
		for _, class in ipairs(STRIP) do
			if d:IsA(class) then
				d:Destroy()
				break
			end
		end
	end
	clone.PrimaryPart = root
	root.PivotOffset = IDENT
	clone:PivotTo(IDENT)
	local lo = V3(math.huge, math.huge, math.huge)
	local hi = V3(-math.huge, -math.huge, -math.huge)
	local count = 0
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			local rel = d.CFrame
			local h = d.Size * 0.5
			local rv, uv, lv = rel.RightVector, rel.UpVector, rel.LookVector
			local e = V3(
				abs(rv.X) * h.X + abs(uv.X) * h.Y + abs(lv.X) * h.Z,
				abs(rv.Y) * h.X + abs(uv.Y) * h.Y + abs(lv.Y) * h.Z,
				abs(rv.Z) * h.X + abs(uv.Z) * h.Y + abs(lv.Z) * h.Z
			)
			lo = lo:Min(rel.Position - e)
			hi = hi:Max(rel.Position + e)
			count = count + 1
		end
	end
	local size = hi - lo
	local longest = math.max(size.X, size.Y, size.Z)
	if count == 0 or longest < 0.05 or longest ~= longest then
		clone:Destroy()
		return nil
	end
	local k = target / longest
	clone:ScaleTo(clone:GetScale() * k)
	clone:PivotTo(IDENT)
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = d == root
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Massless = true
			d:SetAttribute("BaseTr", d.Transparency)
		end
	end
	root.Transparency = 1
	return clone, size * k
end

local function blobPart(model, name, shape, size, rest, color, material)
	local p
	if shape == "Wedge" then
		p = Instance.new("WedgePart")
	else
		p = Instance.new("Part")
		if shape == "Ball" then
			p.Shape = Enum.PartType.Ball
		elseif shape == "Cylinder" then
			p.Shape = Enum.PartType.Cylinder
		end
	end
	p.Name = name
	p.Color = color
	p.Material = material or SMOOTH
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	finish(p, size, rest)
	p.Parent = model
	return p
end

-- placeholder for a creature whose model has not been uploaded: a round body in the creature's
-- glow colour with a tail, a fin and two eyes (nose toward -Z, `len` long)
local function buildBlob(model, len, glow)
	local body = glow:Lerp(WHITE, 0.25)
	local dark = glow:Lerp(Color3.new(0, 0, 0), 0.35)
	local d = len * 0.62
	blobPart(model, "Body", "Ball", V3(d, d, d), CF(0, 0, -len * 0.19), body)
	blobPart(model, "Belly", "Ball", V3(d * 0.8, d * 0.74, d * 0.9), CF(0, -d * 0.1, -len * 0.02), body:Lerp(WHITE, 0.45))
	-- tail: a wedge whose thin edge points at the body
	blobPart(model, "Tail", "Wedge", V3(len * 0.06, len * 0.5, len * 0.36), CF(0, 0, len * 0.32), dark)
	blobPart(model, "Dorsal", "Wedge", V3(len * 0.05, len * 0.2, len * 0.3), CF(0, d * 0.5, -len * 0.1) * ANG(0, PI, 0), dark)
	local e = d * 0.26
	for sx = -1, 1, 2 do
		local tag = (sx == -1) and "L" or "R"
		blobPart(model, "Eye" .. tag, "Ball", V3(e, e, e), CF(sx * d * 0.4, d * 0.12, -len * 0.33), WHITE)
		blobPart(model, "Pupil" .. tag, "Ball", V3(e * 0.6, e * 0.6, e * 0.6), CF(sx * d * 0.46, d * 0.12, -len * 0.36), Color3.fromRGB(18, 18, 24))
	end
end

----------------------------------------------------------------------------------------
-- record cache (weak keys; rebuilt lazily from attributes for replicated models)
----------------------------------------------------------------------------------------
local cache = setmetatable({}, { __mode = "k" })

----------------------------------------------------------------------------------------
-- mutation dress: looks and the per-creature updater
----------------------------------------------------------------------------------------
-- a shell is a thin copy of a skin mesh without its texture:
-- { grow, colour, material, transparency, reflectance }
local LOOKS = {
	Gilded = {
		-- polished gold: a foil shell deep enough to read as gold over any skin colour, thin enough
		-- for the skin's own pattern to show through; the glow bands turn to bright gold
		body = { 1.03, GOLD_DEEP, Enum.Material.Foil, 0.22, 0.2 },
		band = { 1.04, GOLD_BAND, NEON, 0.35, 0 },
		sparks = 5,
		sparkColor = GOLD_HOT,
		light = { GOLD, 0.7 },
	},
	Prismatic = {
		-- the body and its three glow bands each wear a different quarter of the rainbow, and the
		-- whole wheel turns: four colours on the creature at any moment, travelling across it
		body = { 1.03, WHITE, SMOOTH, 0.42, 0.1 },
		band = { 1.04, WHITE, NEON, 0.4, 0 },
		sparks = 5,
		sparkColor = WHITE,
	},
	Celestial = {
		-- pale star blue over the skin (not Neon: bloom would wash the creature out), bands that
		-- glow, and one bigger, very faint shell as the halo
		body = { 1.03, STAR_BLUE, SMOOTH, 0.55, 0 },
		band = { 1.04, STAR_BLUE, NEON, 0.7, 0 },
		aura = { 1.17, STAR_BLUE, NEON, 0.9, 0 },
		stars = 6,
		trail = 5,
		sparkColor = WHITE,
		light = { STAR_BLUE, 1.1 },
	},
}

local function hash(n)
	return (sin(n * 12.9898) * 43758.5453) % 1
end

local function rainbow(x)
	return Color3.fromHSV(x % 1, 0.8, 1)
end

-- the Lua-side record of a creature's dress, read from the attributes of its parts (so it also
-- works for a creature that was dressed on the server and replicated)
local function collectVariant(model)
	local folder = model:FindFirstChild("Variant")
	local mutation = model:GetAttribute("Mutation")
	if not folder or type(mutation) ~= "string" or not LOOKS[mutation] then
		return nil
	end
	local seed = model:GetAttribute("Seed")
	local v = {
		mutation = mutation,
		shells = {},
		frees = {},
		seed = (type(seed) == "number") and seed or 0,
		len = folder:GetAttribute("VLen"),
		off = folder:GetAttribute("VOff"),
		light = nil,
		lightPower = 0,
		lightNow = -1,
		tickAt = nil,
		keep = -1,
		hidden = false,
		hist = {},
		histAt = nil,
	}
	for _, p in ipairs(folder:GetChildren()) do
		if p:IsA("BasePart") then
			local kind = p:GetAttribute("V")
			local index = p:GetAttribute("VI")
			if type(index) ~= "number" then
				index = 0
			end
			if kind == "shell" or kind == "aura" then
				local vt = p:GetAttribute("VT")
				v.shells[#v.shells + 1] = {
					part = p,
					vt = (type(vt) == "number") and vt or 0.5,
					vi = index,
					q = -1,
				}
				local light = p:FindFirstChildWhichIsA("PointLight")
				if light then
					local power = light:GetAttribute("Power")
					v.light = light
					v.lightPower = (type(power) == "number") and power or 1
				end
			elseif type(kind) == "string" then
				local d = p:GetAttribute("VS")
				v.frees[#v.frees + 1] = { part = p, kind = kind, i = index, d = (type(d) == "number") and d or 0.05 }
			end
		end
	end
	return v
end

-- shells: colour (the travelling rainbow) and opacity, quantised so most ticks write nothing.
-- keep = 1 fully shown .. 0 hidden (a silhouette or a faded creature wears nothing)
local function variantShells(v, t, keep)
	local mutation = v.mutation
	local shells = v.shells
	for i = 1, #shells do
		local rec = shells[i]
		local opacity = 1 - rec.vt
		local wave = 0.5 + 0.5 * sin(t * 1.6 - rec.vi * 1.1 + v.seed * 2)
		if mutation == "Prismatic" then
			-- the hue runs from the body out over the glow bands
			rec.part.Color = rainbow(t * 0.2 - rec.vi * 0.25 + v.seed)
		elseif mutation == "Gilded" then
			opacity = opacity * (0.8 + 0.3 * wave * wave * wave) -- a slow polish glint
		else
			opacity = opacity * (0.72 + 0.4 * wave) -- starlight breathing
		end
		local q = floor((1 - math.min(1, opacity) * keep) * VARIANT_STEPS + 0.5)
		if q ~= rec.q then
			rec.q = q
			rec.part.Transparency = q / VARIANT_STEPS
		end
	end
	local light = v.light
	if light then
		local b = floor(v.lightPower * keep * 20 + 0.5) / 20
		if b ~= v.lightNow then
			v.lightNow = b
			light.Brightness = b
			light.Enabled = b > 0
		end
	end
end

-- sparkles, orbiting stars and the trail. centre: the creature's middle, nose along LookVector.
local function variantFrees(v, centre, len, t, keep)
	local frees = v.frees
	local n = #frees
	if n == 0 then
		return
	end
	if keep <= 0.02 then
		if not v.hidden then
			v.hidden = true
			for i = 1, n do
				frees[i].part.Transparency = 1
			end
		end
		return
	end
	v.hidden = false
	local mutation = v.mutation
	local seed = v.seed
	local hist = v.hist
	local tail = centre * V3(0, 0, 0.5 * len)
	if mutation == "Celestial" then
		-- where the tail was: one sample every 0.1 s
		local at = v.histAt
		local last = hist[1]
		if at == nil or t < at or t - at > 0.6 or (last and (last - tail).Magnitude > len * 6) then
			table.clear(hist)
			v.histAt = t
			hist[1] = tail
		elseif t - at >= 0.1 then
			v.histAt = t
			table.insert(hist, 1, tail)
			hist[13] = nil
		end
	end
	for i = 1, n do
		local rec = frees[i]
		local part = rec.part
		local kind = rec.kind
		local k = rec.i
		if kind == "spark" then
			-- a slow twinkle somewhere on the body; every blink picks a new spot
			local x = t / (1.7 + 0.9 * hash(k * 3.1 + seed)) + hash(k * 7.7 + seed)
			local cyc = floor(x)
			local u = x - cyc
			local a = hash(cyc * 1.37 + k * 5.1) * 6.2832
			local along = hash(cyc * 2.91 + k * 9.3) * 2 - 1
			local r = 0.27 + 0.12 * hash(cyc * 4.3 + k)
			local glow = sin(u * PI)
			local d = math.max(0.02, rec.d * len * glow)
			part.Size = V3(d, d, d)
			part.CFrame = centre * CF(math.cos(a) * r * 0.8 * len, (sin(a) * r * 0.75 + 0.1 * u) * len, along * 0.4 * len)
			part.Transparency = 1 - 0.95 * glow * keep
			if mutation == "Prismatic" then
				part.Color = rainbow(t * 0.2 + k * 0.21 + seed)
			end
		elseif kind == "star" then
			-- three tilted rings round the body, neighbours turn opposite ways
			local ring = k % 3
			local dir = (ring == 1) and -1 or 1
			local ang = t * (1.0 + 0.3 * ring) * dir + k * 2.4 + seed * 2
			local tilt = (ring - 1) * 0.55
			local p = ANG(tilt, 0, tilt * 0.6) * V3(math.cos(ang) * 0.44 * len, 0, sin(ang) * 0.6 * len)
			local d = math.max(0.02, rec.d * len * (0.7 + 0.3 * sin(t * 5 + k * 1.9)))
			part.Size = V3(d, d, d)
			part.CFrame = centre * CF(p)
			part.Transparency = 1 - 0.95 * keep
		elseif kind == "trail" then
			local h = hist[1 + 2 * k]
			local shown = 0
			if h then
				shown = math.clamp(((h - tail).Magnitude - 0.03 * len) / (0.05 * len), 0, 1)
			end
			if shown <= 0 then
				if not rec.off then
					rec.off = true
					part.Transparency = 1
					part.CFrame = centre -- parked inside the body (the model's bounds stay honest)
				end
			else
				rec.off = false
				local d = math.max(0.02, rec.d * len * (1 - (k - 1) * 0.14))
				part.Size = V3(d, d, d)
				part.CFrame = CF(h)
				part.Transparency = 1 - (0.62 - 0.09 * (k - 1)) * shown * keep
			end
		end
	end
end

local function variantStep(v, centre, len, t, keep)
	local at = v.tickAt
	if at == nil or keep ~= v.keep or t - at >= GLOW_TICK or t < at then
		v.tickAt = t
		v.keep = keep
		variantShells(v, t, keep)
	end
	variantFrees(v, centre, len, t, keep)
end

-- after a silhouette / fade change: the dress follows at once, even if nobody poses the creature
local function variantRefresh(data)
	local v = data.variant
	if not v then
		return
	end
	local keep = (1 - data.tr) * (1 - math.min(1, data.sil * 2))
	v.keep = keep
	variantShells(v, v.tickAt or 0, keep)
	if keep <= 0.02 then
		variantFrees(v, IDENT, 1, 0, keep)
	end
end

local function register(model)
	local root = model:FindFirstChild("Root")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local inv = root.CFrame:Inverse()
	local parts = {}
	local halos = {}
	local list = { root }
	local cfs = { root.CFrame }
	local seen = 0
	for _, p in ipairs(model:GetDescendants()) do
		local vkind = nil
		if p:IsA("BasePart") and p ~= root then
			seen = seen + 1
			vkind = p:GetAttribute("V")
		end
		-- sparkles, stars and trail dots of a mutation are placed by the variant updater, not here
		if p:IsA("BasePart") and p ~= root and (vkind == nil or vkind == "shell" or vkind == "aura") then
			local rest
			local restPos = p:GetAttribute("RestPos")
			local restRot = p:GetAttribute("RestRot")
			if typeof(restPos) == "Vector3" and typeof(restRot) == "Vector3" then
				rest = CF(restPos) * CFrame.fromOrientation(restRot.X, restRot.Y, restRot.Z)
			else
				rest = inv * p.CFrame
			end
			local size = p:GetAttribute("BaseSize")
			if typeof(size) ~= "Vector3" then
				size = p.Size
			end
			local tex = p:GetAttribute("Tex")
			local mesh = p:IsA("MeshPart")
			if type(tex) ~= "string" then
				tex = mesh and p.TextureID or ""
			end
			local halo = p:GetAttribute("Halo")
			local rec = {
				part = p,
				pos = rest.Position,
				rot = rest - rest.Position,
				size = size,
				color = p.Color,
				material = p.Material,
				mesh = mesh,
				tex = tex,
				halo = (type(halo) == "number") and halo or nil,
				isEye = string.sub(p.Name, 1, 3) == "Eye",
				variant = vkind ~= nil, -- a mutation shell: its look belongs to the variant updater
				q = -1, -- last halo transparency step written
			}
			parts[#parts + 1] = rec
			list[#list + 1] = p
			cfs[#cfs + 1] = p.CFrame
			if rec.halo then
				halos[#halos + 1] = rec
			end
		end
	end
	local expected = model:GetAttribute("PartCount")
	if type(expected) ~= "number" then
		expected = 0
	end
	local seed = model:GetAttribute("Seed")
	if type(seed) ~= "number" then
		seed = 0
	end
	local length = model:GetAttribute("Length")
	if type(length) ~= "number" or length <= 0 then
		length = 2
	end
	local glow = model:GetAttribute("Glow")
	if typeof(glow) ~= "Color3" then
		glow = DEFAULT_GLOW
	end
	-- smaller creatures beat their tails faster and wiggle wider
	local big = math.clamp((length - 1.6) / 2.2, 0, 1)
	local baseScale = model:GetAttribute("BaseScale")
	return {
		rig = model:GetAttribute("Rig") == true, -- (phase 20) a new model: Root + Motor6D joints
		baseScale = (type(baseScale) == "number" and baseScale > 0) and baseScale or model:GetScale(),
		model = model,
		motion = nil, -- its CreatureMotion handle (false: attach failed)
		motionMode = nil,
		root = root,
		parts = parts,
		halos = halos,
		list = list,
		cfs = cfs,
		seen = seen,
		variant = collectVariant(model),
		skin = model:FindFirstChild("Skin"),
		length = length,
		glow = glow,
		freq = 1.25 - 0.5 * big,
		sway = 0.11 - 0.05 * big,
		roll = 0.05 - 0.02 * big,
		expected = expected,
		seed = seed,
		complete = false,
		tries = 0,
		phase = 0,
		lastT = nil,
		lastS = 1,
		glowAt = nil,
		sil = 0,
		silMode = false,
		tr = 0,
		highlight = nil,
	}
end

-- A replicated model can arrive before all of its parts: keep re-scanning (cheap, a few frames)
-- until the part count stored at build time is reached.
local function getData(model)
	if typeof(model) ~= "Instance" then
		return nil
	end
	local data = cache[model]
	if data and data.complete then
		return data
	end
	local fresh = register(model)
	if not fresh then
		return data
	end
	local tries = 1
	if data then
		tries = data.tries + 1
		fresh.phase = data.phase
		fresh.lastT = data.lastT
		fresh.sil = data.sil
		fresh.silMode = data.silMode
		fresh.tr = data.tr
		fresh.highlight = data.highlight
		fresh.motion = data.motion
		fresh.motionMode = data.motionMode
		fresh.lastS = data.lastS
	end
	fresh.tries = tries
	if fresh.seen >= fresh.expected or tries > 240 then
		fresh.complete = true
	end
	cache[model] = fresh
	return fresh
end

-- halo opacity from the wave, the silhouette and the fade, quantised (most calls write nothing)
local function writeHalos(data, t)
	local halos = data.halos
	if #halos == 0 then
		return
	end
	local sil = data.sil
	local keep = 1 - data.tr
	local base = t * WAVE_RATE + data.seed * 2.1
	for i = 1, #halos do
		local rec = halos[i]
		local f = 0.5 + 0.5 * sin(base - rec.halo * WAVE_LAG)
		local opacity = HALO_PEAK * f * f * f
		if sil > 0 then
			opacity = opacity + (HALO_SIL * (0.55 + 0.45 * f) - opacity) * sil
		end
		local q = floor((1 - opacity * keep) * HALO_STEPS + 0.5)
		if q ~= rec.q then
			rec.q = q
			rec.part.Transparency = q / HALO_STEPS
		end
	end
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function FishFactory.sizeScale(size)
	return sizeScaleOf(size)
end

function FishFactory.tierScale(tier)
	return tierScaleOf(tier)
end

function FishFactory.variantScale(tier, size)
	return tierScaleOf(tier) * sizeScaleOf(size)
end

-- (phase 19) the one rarity-to-size curve: relative length, Common Standard = 1 .. Secret Colossal 3.692
function FishFactory.curve(tier, size)
	return tierScaleOf(tier) * sizeScaleOf(size)
end

-- (phase 19) the catch reveal's share of its stage (OceanReveal Stage option `Scale`)
function FishFactory.revealScale(tier, size)
	local p = tierScaleOf(tier) * sizeScaleOf(size)
	return REVEAL_LOW + (REVEAL_HIGH - REVEAL_LOW) * (p - 1) / (CURVE_TOP - 1)
end

function FishFactory.tierIndex(tier)
	return tierIndexOf(tier)
end

-- (phase 17) The size of a creature follows the tier that is PASSED: the copy's rolled rarity. The
-- cube of a rarity (3.0 .. 5.8 = x1 .. x1.93) is never less than the contract's tier scale
-- (x1 .. x1.65), so nothing is added on top of it. Without a tier: the species' legacy cube.
function FishFactory.length(speciesId, size, tier)
	local rec = resolve(speciesId)
	return LENGTH_PER_CUBE * cubeOf(rec, tier) * sizeScaleOf(size)
end

function FishFactory.cubeSize(speciesId, size, tier)
	local rec = resolve(speciesId)
	local cube = cubeOf(rec, tier)
	local scale = sizeScaleOf(size)
	if scale > 1 then
		return math.max(cube, math.min(CUBE_MAX, cube * scale))
	end
	return cube
end

-- bounding size of a creature's model in its own axes (X nose to tail, Y up), cached per key
local boundsCache = {}
local function assetBounds(key)
	local cached = boundsCache[key]
	if cached then
		return cached
	end
	local source = findAsset(key)
	if not source then
		return nil
	end
	local pivot = source:GetPivot()
	local lo = V3(math.huge, math.huge, math.huge)
	local hi = V3(-math.huge, -math.huge, -math.huge)
	local count = 0
	for _, d in ipairs(source:GetDescendants()) do
		if d:IsA("BasePart") then
			local rel = pivot:ToObjectSpace(d.CFrame)
			local h = d.Size * 0.5
			local rv, uv, lv = rel.RightVector, rel.UpVector, rel.LookVector
			local e = V3(
				abs(rv.X) * h.X + abs(uv.X) * h.Y + abs(lv.X) * h.Z,
				abs(rv.Y) * h.X + abs(uv.Y) * h.Y + abs(lv.Y) * h.Z,
				abs(rv.Z) * h.X + abs(uv.Z) * h.Y + abs(lv.Z) * h.Z
			)
			lo = lo:Min(rel.Position - e)
			hi = hi:Max(rel.Position + e)
			count = count + 1
		end
	end
	if count == 0 then
		return nil
	end
	local size = hi - lo
	boundsCache[key] = size
	return size
end

-- (phase 19) the curve in the aquarium, per species: anchor * curve ^ g. The creature's own limit
-- for a Standard copy (10 long, its layer 5.4 high, its lane 8 wide, by its proportions) must hold
-- the Secret Standard (curve 2.6); a bigger size gets the limits x its size factor (curve ^ g grows
-- slower than that, and the tank itself, 11.4 high and 12.9 / 17.1 across, is never reached). So
-- the whole curve is compressed for a tall or wide creature instead of clamping its top flat.
local tankShapeCache = {}
local function tankShape(key)
	local shape = tankShapeCache[key]
	if shape then
		return shape
	end
	local limit = math.min(TANK_MAX, TANK_MAX_HEIGHT / 0.62) -- (a placeholder blob is 0.62 as high as long)
	local ok, bounds = pcall(assetBounds, key)
	if ok and bounds then
		limit = TANK_MAX
		local longest = math.max(bounds.X, bounds.Y, bounds.Z)
		if longest > 0.05 then
			if bounds.Y > 0.001 then
				limit = math.min(limit, TANK_MAX_HEIGHT * longest / bounds.Y)
			end
			if bounds.Z > 0.001 then
				limit = math.min(limit, TANK_MAX_WIDTH * longest / bounds.Z)
			end
		end
	end
	local top = TIER_SCALE[#TIER_SCALE]
	local anchor = math.clamp(limit / top, TANK_COMMON_MIN, TANK_MIN)
	local g = 1
	if anchor * top > limit then
		g = math.log(limit / anchor) / math.log(top)
	end
	shape = { anchor = anchor, g = g, limit = limit }
	if ok and bounds then
		tankShapeCache[key] = shape
	end
	return shape
end

-- (phase 19) the old curve-based aquarium length (kept for reference; nothing calls it any more)
function FishFactory.tankLengthCurve(speciesId, size, tier)
	local rec, key = resolve(speciesId)
	local t = tierIndexOf(tier) or (rec and tierIndexOf(rec.tier)) or 1
	local shape = tankShape(key)
	return shape.anchor * (TIER_SCALE[t] * sizeScaleOf(size)) ^ shape.g
end

-- (phase 20) a copy alone in a tank: its visual length under the habitat scale of a plan of one
function FishFactory.tankLength(speciesId, size, tier)
	local plan = FishFactory.tankPlan({ { slot = 1, id = speciesId, size = size, tier = tier } })
	local entry = plan.bySlot[1]
	if entry then
		return entry.length
	end
	return FishFactory.tankLengthCurve(speciesId, size, tier)
end

-- `center` (lot-local, a Config.tankRoam centre) moved up or down so that a creature `height`
-- tall, roaming a little, stays between the tank's bed and its surface. Unchanged for a
-- creature that fits its layer (every Standard one does).
function FishFactory.tankCenter(center, height, length)
	local tank = Config.layout and Config.layout.tank
	if typeof(center) ~= "Vector3" or not tank or typeof(tank.center) ~= "Vector3" or typeof(tank.size) ~= "Vector3" then
		return center
	end
	-- half the body, the lap's rise and fall, a margin, and what a long, wide body gains when it
	-- noses up and banks
	local reach = math.max(0, tonumber(height) or 0) * 0.5 + 0.55 + 0.06 * math.max(0, tonumber(length) or 0)
	local top = tank.center.Y + tank.size.Y * 0.5 - reach
	local bottom = tank.center.Y - tank.size.Y * 0.5 + reach
	if bottom > top then
		return V3(center.X, tank.center.Y, center.Z)
	end
	return V3(center.X, math.clamp(center.Y, bottom, top), center.Z)
end

-- (width, height, nose to tail) of a creature built here, in studs
function FishFactory.extentOf(model)
	local extent = typeof(model) == "Instance" and model:GetAttribute("Extent")
	if typeof(extent) == "Vector3" then
		return extent
	end
	local len = FishFactory.lengthOf(model)
	return V3(len * 0.62, len * 0.62, len)
end

function FishFactory.mutationColor(mutation, t)
	if mutation == "Gilded" then
		return GOLD
	elseif mutation == "Prismatic" then
		return rainbow((tonumber(t) or 0) * 0.2)
	elseif mutation == "Celestial" then
		return STAR_BLUE
	end
	return nil
end

function FishFactory.glowColor(speciesId)
	return glowOf((resolve(speciesId)))
end

function FishFactory.lengthOf(model)
	local length = typeof(model) == "Instance" and model:GetAttribute("Length")
	if type(length) == "number" and length > 0 then
		return length
	end
	return LENGTH_PER_CUBE * DEFAULT_CUBE
end

----------------------------------------------------------------------------------------
-- (phase 20) natural sizes and the aquarium's habitat scale
----------------------------------------------------------------------------------------
-- CreatureSizing's visual length of a copy (nil for an id it does not know)
function FishFactory.visualLength(speciesId, size, tier)
	if not Sizing then
		return nil
	end
	local _, key = resolve(speciesId)
	local t = tierIndexOf(tier)
	local ok, value = pcall(Sizing.span, key, SIZE_SCALE[size] and size or nil, t)
	if ok and type(value) == "number" and value > 0 then
		return value
	end
	return nil
end

-- proportions (width, height, nose to tail; longest = 1) of a creature's model
local propCache = {}
local function proportions(key, rec)
	local cached = propCache[key]
	if cached then
		return cached
	end
	local prop = nil
	local source = findAsset(key)
	if source then
		local ok, b = pcall(assetBounds, key)
		if ok and b then
			-- a new model faces -Z (X across); the 72 face +X of their pivot (Z across)
			local e = source:FindFirstChild("Root") and V3(b.X, b.Y, b.Z) or V3(b.Z, b.Y, b.X)
			local m = math.max(e.X, e.Y, e.Z)
			if m > 0.001 then
				prop = e / m
			end
		end
	end
	if not prop and type(rec) == "table" and tonumber(rec.width) and tonumber(rec.height) and tonumber(rec.length) then
		local e = V3(tonumber(rec.width), tonumber(rec.height), tonumber(rec.length))
		local m = math.max(e.X, e.Y, e.Z)
		if m > 0.001 then
			prop = e / m
		end
	end
	if prop and source then
		propCache[key] = prop
	end
	return prop or V3(0.62, 0.62, 1)
end

-- (width, height, nose to tail) of a copy at its visual length
function FishFactory.naturalExtent(speciesId, size, tier)
	local len = FishFactory.visualLength(speciesId, size, tier)
	if not len then
		return nil
	end
	local rec, key = resolve(speciesId)
	return proportions(key, rec) * len
end

local HABITAT_PADDING = 0.70 -- the pack's habitatScale default

-- ONE scale for every resident of one tank. residents: list of { slot, id, size, tier, mutation? }.
function FishFactory.tankPlan(residents)
	local tank = Config.layout and Config.layout.tank
	local room = (tank and typeof(tank.size) == "Vector3") and tank.size or V3(32, 13.8, 30)
	-- a resident turns: both level axes get the narrower side of the tank
	local level = math.min(room.X, room.Z)
	local available = V3(level, room.Y, level)
	local floor = (Sizing and tonumber(Sizing.FLOOR)) or 1.5
	local rows = {}
	local bounds = {}
	for _, r in ipairs(residents or {}) do
		local size = (type(r.size) == "string" and SIZE_SCALE[r.size]) and r.size or nil
		local visual = FishFactory.visualLength(r.id, size, r.tier)
		local extent = visual and FishFactory.naturalExtent(r.id, size, r.tier)
		if not visual then
			-- an id CreatureSizing does not know: the cube length, as a stand-in measure
			visual = FishFactory.length(r.id, size, r.tier)
			extent = V3(visual * 0.62, visual * 0.62, visual)
		end
		rows[#rows + 1] = { slot = r.slot, visual = visual, extent = extent }
		-- a Celestial copy wears an aura 1.17 x its body: the tank must hold that too
		bounds[#bounds + 1] = (r.mutation == "Celestial") and extent * 1.17 or extent
	end
	local k = 1
	if #bounds > 0 then
		if Sizing and type(Sizing.habitatScale) == "function" then
			local ok, value = pcall(Sizing.habitatScale, bounds, available, HABITAT_PADDING)
			if ok and type(value) == "number" and value > 0 then
				k = value
			end
		else
			for _, b in ipairs(bounds) do
				k = math.min(k, available.X * HABITAT_PADDING / b.X, available.Y * HABITAT_PADDING / b.Y, available.Z * HABITAT_PADDING / b.Z)
			end
		end
	end
	local plan = { scale = k, floor = floor, floorHits = 0, bySlot = {} }
	for _, row in ipairs(rows) do
		local shown = row.visual * k
		local floored = shown < floor
		if floored then
			shown = floor
			plan.floorHits = plan.floorHits + 1
		end
		local m = math.max(row.extent.X, row.extent.Y, row.extent.Z, 1e-6)
		local entry = { length = shown, extent = row.extent * (shown / m), visual = row.visual, floored = floored }
		if row.slot ~= nil then
			plan.bySlot[row.slot] = entry
		end
		plan[#plan + 1] = entry
	end
	return plan
end

-- `center` (lot-local) moved so that a body of `extent` (width, height, nose to tail), resting with
-- its nose along -Z, is inside the tank's water: between the bed and the surface, off the walls
function FishFactory.tankRest(center, extent)
	local tank = Config.layout and Config.layout.tank
	if typeof(center) ~= "Vector3" or typeof(extent) ~= "Vector3" or not tank or typeof(tank.center) ~= "Vector3" or typeof(tank.size) ~= "Vector3" then
		return center
	end
	local moved = FishFactory.tankCenter(center, extent.Y, extent.Z)
	local x, z = moved.X, moved.Z
	local ex = extent.X * 0.5 + 0.4 + 0.07 * extent.Z
	local ez = extent.Z * 0.5 + 0.4
	local hx, hz = tank.size.X * 0.5, tank.size.Z * 0.5
	x = (hx > ex) and math.clamp(x, tank.center.X - hx + ex, tank.center.X + hx - ex) or tank.center.X
	z = (hz > ez) and math.clamp(z, tank.center.Z - hz + ez, tank.center.Z + hz - ez) or tank.center.Z
	return V3(x, moved.Y, z)
end

-- (phase 20) how far a creature built here reaches in a tank, its mutation's dress included
-- (sparkles: 0.44 / 0.36 / 0.42 of its length along / across / up; Celestial stars 0.66 / 0.5 / 0.5
-- and an aura 1.17 x the body). A dress that would not fit the tank's water is drawn smaller:
-- returns that dress scale (<= 1; FishFactory.pose opts.dressScale) and the half reach
-- (across, up, along) of body and dress together.
function FishFactory.tankReach(model)
	local extent = FishFactory.extentOf(model)
	local len = FishFactory.lengthOf(model)
	local half = extent * 0.5
	local k = 1
	local mutation = typeof(model) == "Instance" and model:GetAttribute("Mutation") or nil
	if mutation == "Gilded" or mutation == "Prismatic" or mutation == "Celestial" then
		local cel = mutation == "Celestial"
		-- the shells are 1.03 / 1.04 x their part, and a part need not sit on the body's middle
		half = half * 1.06
		local a, c, u = cel and 0.66 or 0.44, cel and 0.5 or 0.36, cel and 0.5 or 0.42
		local tank = Config.layout and Config.layout.tank
		local room = (tank and typeof(tank.size) == "Vector3") and tank.size or V3(32, 13.8, 30)
		k = math.min(1, (room.Y * 0.5 - 0.6) / (u * len), (room.Z * 0.5 - 0.6) / (a * len), (room.X * 0.5 - 0.6) / (c * len))
		k = math.max(k, 0.05)
		half = V3(math.max(half.X, c * len * k), math.max(half.Y, u * len * k), math.max(half.Z, a * len * k))
		if cel then
			half = half:Max(extent * 0.66) -- (with room for the shell being off the body's middle)
		end
	end
	return k, half
end

function FishFactory.build(speciesId, opts)
	local rec, key = resolve(speciesId)
	local tier, sizeName, mutation = nil, nil, nil
	if type(opts) == "table" then
		tier = tierIndexOf(opts.tier) or tierIndexOf(opts.tierName) -- the COPY's rarity (number or name)
		if type(opts.size) == "string" and SIZE_SCALE[opts.size] then
			sizeName = opts.size
		end
		if type(opts.mutation) == "string" and LOOKS[opts.mutation] then
			mutation = opts.mutation
		end
	end
	local target = FishFactory.length(speciesId, sizeName, tier)
	if type(opts) == "table" then
		local exact = tonumber(opts.length)
		if exact and exact > 0 then
			target = exact
		end
		local cap = tonumber(opts.maxLength)
		if cap and cap > 0 then
			target = math.min(target, cap)
		end
	end
	local glow = glowOf(rec)

	-- (phase 20) a new model: the rig itself
	local source = findAsset(key)
	-- (phase 28) a Beyond Cosmic body: its one-joint rig (see bakedRig); a failure leaves the placeholder
	if source and source:GetAttribute("Baked") == true then
		local okB, rigged = pcall(bakedRig, key, source)
		if okB and rigged then
			source = rigged
		else
			devWarn("baked:" .. key, "could not rig the Beyond Cosmic body of " .. key .. ": " .. tostring(rigged))
			source = nil
		end
	end
	if source and isRig(source) then
		local okR, rig, extentR = pcall(buildRig, source, target)
		if okR and rig then
			local parts = 0
			for _, p in ipairs(rig:GetDescendants()) do
				if p:IsA("BasePart") and p.Name ~= "Root" then
					parts = parts + 1
				end
			end
			rig.Name = tostring(speciesId)
			rig:SetAttribute("SpeciesId", tostring(speciesId))
			rig:SetAttribute("ModelKey", key)
			rig:SetAttribute("Real", true)
			rig:SetAttribute("Rig", true)
			rig:SetAttribute("BaseScale", rig:GetScale())
			rig:SetAttribute("Length", target)
			rig:SetAttribute("Glow", glow)
			rig:SetAttribute("PartCount", parts)
			rig:SetAttribute("Seed", math.random() * 3)
			rig:SetAttribute("Extent", extentR)
			if sizeName then
				rig:SetAttribute("SizeName", sizeName)
			end
			if tier then
				rig:SetAttribute("Tier", tier)
			end
			if mutation then
				local okV, errV = pcall(FishFactory.applyVariant, rig, mutation, opts)
				if not okV then
					warn("[FishFactory] could not dress " .. key .. " as " .. mutation .. ": " .. tostring(errV))
				end
			end
			return rig
		end
		devWarn("rig:" .. key, "could not use the rig of " .. key .. ": " .. tostring(rig))
	end

	local model = Instance.new("Model")
	model.Name = tostring(speciesId)

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = V3(1, 1, 1)
	root.CFrame = IDENT
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CastShadow = false
	root.Massless = true
	root.Parent = model
	model.PrimaryPart = root

	local real = false
	local extent = nil
	if (not source or isRig(source)) and isExpansion(key, rec) then
		-- (phase 20) a new species without its model yet: nothing is drawn (no placeholder), once said
		devWarn("missing:" .. key, "no model for " .. key .. " in ReplicatedStorage.OceanAssets.Creatures yet: it is not drawn (development warning)")
		model:SetAttribute("SpeciesId", tostring(speciesId))
		model:SetAttribute("ModelKey", key)
		model:SetAttribute("Real", false)
		model:SetAttribute("Missing", true)
		model:SetAttribute("Length", target)
		model:SetAttribute("Glow", glow)
		model:SetAttribute("PartCount", 0)
		model:SetAttribute("Seed", 0)
		model:SetAttribute("Extent", V3(target * 0.62, target * 0.62, target))
		return model
	end
	if source and not isRig(source) then
		local ok, built, measured = pcall(buildReal, model, source, target, glow)
		real = ok and built == true
		if real and typeof(measured) == "Vector3" then
			extent = measured
		end
		if not real then
			if not ok then
				warn("[FishFactory] could not use the model of " .. key .. ": " .. tostring(built))
			end
			for _, child in ipairs(model:GetChildren()) do
				if child ~= root then
					child:Destroy()
				end
			end
		end
	end
	if not real then
		buildBlob(model, target, glow)
		if isFrontier(key, rec) then
			-- (phase 28) a Beyond Cosmic body that is missing or broken: a placeholder, flagged; the catch stays
			model:SetAttribute("Missing", true)
			devWarn("frontier:" .. key, "no usable model for " .. key .. " in ReplicatedStorage.OceanAssets.Creatures: showing a placeholder (asset missing; the catch is kept)")
		end
	end

	local count = 0
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= root then
			count = count + 1
		end
	end
	model:SetAttribute("SpeciesId", tostring(speciesId))
	model:SetAttribute("ModelKey", key)
	model:SetAttribute("Real", real)
	model:SetAttribute("Length", target)
	model:SetAttribute("Glow", glow)
	model:SetAttribute("PartCount", count)
	model:SetAttribute("Seed", math.random() * 3)
	model:SetAttribute("Extent", extent or V3(target * 0.62, target * 0.62, target))
	if sizeName then
		model:SetAttribute("SizeName", sizeName)
	end
	if tier then
		model:SetAttribute("Tier", tier)
	end
	if mutation then
		local okV, errV = pcall(FishFactory.applyVariant, model, mutation, opts)
		if not okV then
			warn("[FishFactory] could not dress " .. key .. " as " .. mutation .. ": " .. tostring(errV))
		end
	end
	return model
end

-- (phase 20) a new model: Root moved (the joints carry the rest), CreatureMotion drives the joints
local function poseRig(model, data, rootCFrame, t, opts)
	local s, mode = 1, "swim"
	if opts then
		s = tonumber(opts.scale) or 1
		local puff = tonumber(opts.puff) or 0
		if puff > 0 then
			s = s * (1 + 0.16 * puff)
		end
		if type(opts.mode) == "string" then
			mode = opts.mode
		end
	end
	if data.lastS ~= s then
		data.lastS = s
		pcall(function()
			model:ScaleTo(data.baseScale * s)
		end)
	end
	local root = data.root
	if root:IsDescendantOf(Workspace) then
		root.CFrame = rootCFrame
	else
		model:PivotTo(rootCFrame)
	end
	if IS_CLIENT then
		local M = motionModule()
		if M then
			if data.motion == nil then
				local ok, handle = pcall(M.attach, model, mode)
				if ok and handle then
					data.motion = handle
					data.motionMode = mode
					model.Destroying:Connect(function()
						pcall(function()
							handle:destroy()
						end)
					end)
				else
					data.motion = false
					devWarn("motion:" .. tostring(model:GetAttribute("ModelKey")), "CreatureMotion.attach failed: " .. tostring(handle))
				end
			end
			local handle = data.motion
			if handle then
				if data.motionMode ~= mode then
					data.motionMode = mode
					pcall(handle.setMode, handle, mode)
				end
				pcall(handle.step, handle, t)
			end
		end
	end
	local v = data.variant
	if v then
		local dressScale = opts and tonumber(opts.dressScale) or 1
		variantStep(v, rootCFrame, data.length * s * dressScale, t, (1 - data.tr) * (1 - math.min(1, data.sil * 2)))
	end
end

function FishFactory.pose(model, rootCFrame, t, opts)
	local data = getData(model)
	if not data then
		return
	end
	if typeof(rootCFrame) ~= "CFrame" then
		return
	end
	t = t or 0
	if data.rig then
		poseRig(model, data, rootCFrame, t, opts)
		return
	end
	local flick, puff, speed, scale = 0, 0, 1, 1
	local dressScale = 1
	if opts then
		flick = opts.flick or 0
		puff = opts.puff or 0
		speed = opts.speed or 1
		scale = opts.scale or 1
		dressScale = tonumber(opts.dressScale) or 1 -- (phase 20) a dress drawn smaller to fit a tank
	end

	-- the swim phase is integrated so a changing opts.speed never makes the cycle jump
	local phase
	local lastT = data.lastT
	if lastT == nil then
		phase = t * speed
	else
		local dt = t - lastT
		if dt < 0 or dt > 0.5 then
			phase = t * speed
		else
			phase = data.phase + dt * speed
		end
	end
	data.lastT = t
	data.phase = phase

	local ph = phase * 6.2832 * data.freq + data.seed
	local yaw = sin(ph) * data.sway
	local roll = sin(ph * 0.5 + 0.7) * data.roll
	local pitch = sin(ph * 0.5 + 2.1) * 0.035
	if flick > 0 then
		-- quick double wiggle
		yaw = yaw + flick * sin(t * 31) * 0.42
		roll = roll + flick * sin(t * 31 + 1.3) * 0.12
	end
	local s = scale
	if puff > 0 then
		-- brief swell, a touch of wobble while it is big
		s = s * (1 + 0.16 * puff + 0.03 * puff * sin(t * 26))
		pitch = pitch - 0.1 * puff
	end
	local len = data.length * s
	local bob = sin(ph * 0.5) * 0.02 * len
	-- the wiggle turns about a point ahead of the middle, so the tail end swings the most
	local pz = 0.16 * len
	local base = rootCFrame * CF(0, bob, -pz) * ANG(pitch, yaw, roll) * CF(0, 0, pz)

	local parts = data.parts
	local cfs = data.cfs
	local resize = s ~= data.lastS
	cfs[1] = rootCFrame
	if s == 1 then
		for i = 1, #parts do
			local rec = parts[i]
			cfs[i + 1] = base * (rec.rot + rec.pos)
			if resize then
				rec.part.Size = rec.size
			end
		end
	else
		for i = 1, #parts do
			local rec = parts[i]
			cfs[i + 1] = base * (rec.rot + rec.pos * s)
			if resize then
				rec.part.Size = rec.size * s
			end
		end
	end
	data.lastS = s
	if data.root:IsDescendantOf(Workspace) then
		Workspace:BulkMoveTo(data.list, cfs, Enum.BulkMoveMode.FireCFrameChanged)
	else
		local list = data.list
		for i = 1, #list do
			list[i].CFrame = cfs[i]
		end
	end

	local glowAt = data.glowAt
	if glowAt == nil or t - glowAt >= GLOW_TICK or t < glowAt then
		data.glowAt = t
		writeHalos(data, t)
	end

	-- the mutation dress (shell colours on the glow tick, sparkles / stars / trail every call)
	local v = data.variant
	if v then
		variantStep(v, rootCFrame, len * dressScale, t, (1 - data.tr) * (1 - math.min(1, data.sil * 2)))
	end
end

function FishFactory.setSilhouette(model, alpha)
	local data = getData(model)
	if not data then
		return
	end
	alpha = math.clamp(tonumber(alpha) or 0, 0, 1)
	if data.complete and data.sil == alpha then
		return
	end
	data.sil = alpha
	local dark = alpha >= 0.5
	local modeChanged = dark ~= data.silMode or not data.complete
	data.silMode = dark
	local parts = data.parts
	for i = 1, #parts do
		local rec = parts[i]
		if not rec.halo and not rec.variant then
			local part = rec.part
			if rec.mesh and rec.tex ~= "" then
				-- textured mesh: its Color only shows with the texture taken off
				if modeChanged then
					if dark then
						part.TextureID = ""
						part.Color = SIL_NAVY
						part.Material = SMOOTH
					else
						part.TextureID = rec.tex
						part.Color = rec.color
						part.Material = rec.material
					end
				end
			else
				part.Color = rec.color:Lerp(SIL_NAVY, alpha)
				if rec.isEye then
					part.Material = dark and NEON or rec.material
				end
			end
		end
	end

	-- between full colour and the dark half: a navy fill over the textured skin
	local skin = data.skin
	if skin then
		local highlight = data.highlight
		if alpha > 0 and alpha < 0.5 then
			if not highlight or highlight.Parent ~= skin then
				highlight = Instance.new("Highlight")
				highlight.Name = "Shade"
				highlight.DepthMode = Enum.HighlightDepthMode.Occluded
				highlight.FillColor = SIL_NAVY
				highlight.OutlineTransparency = 1
				highlight.Parent = skin
				data.highlight = highlight
			end
			highlight.FillTransparency = 1 - math.min(1, alpha * 2)
			highlight.Enabled = true
		elseif highlight then
			highlight.Enabled = false
		end
	end

	for i = 1, #data.halos do
		data.halos[i].q = -1
	end
	writeHalos(data, data.glowAt or 0)
	variantRefresh(data)
end

function FishFactory.setTransparency(model, alpha)
	local data = getData(model)
	if not data then
		return
	end
	alpha = math.clamp(tonumber(alpha) or 0, 0, 1)
	if data.complete and data.tr == alpha then
		return
	end
	data.tr = alpha
	local parts = data.parts
	for i = 1, #parts do
		local rec = parts[i]
		if not rec.halo and not rec.variant then
			local base = rec.part:GetAttribute("BaseTr") -- (phase 20) a rig part's own transparency
			rec.part.Transparency = (type(base) == "number" and base > 0) and (1 - (1 - base) * (1 - alpha)) or alpha
		end
	end
	for i = 1, #data.halos do
		data.halos[i].q = -1
	end
	writeHalos(data, data.glowAt or 0)
	variantRefresh(data)
	data.root.Transparency = 1
end

----------------------------------------------------------------------------------------
-- mutation dress: building it
----------------------------------------------------------------------------------------
local variants = setmetatable({}, { __mode = "k" }) -- plain clones (no Root): model -> record | false
local NOSE_INV = NOSE_FIX:Inverse()

local function inert(part)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
end

local function shellPart(folder, src, kind, index, spec)
	local shell = src:Clone()
	shell:ClearAllChildren()
	shell.Name = (kind == "aura") and "Aura" or "Shell"
	if shell:IsA("MeshPart") then
		shell.TextureID = ""
	end
	shell.Material = spec[3]
	shell.Color = spec[2]
	shell.Reflectance = spec[5] or 0
	shell.Transparency = 1 -- the updater shows it
	shell.Size = src.Size * spec[1]
	inert(shell)
	local base = src:GetAttribute("BaseSize")
	if typeof(base) ~= "Vector3" then
		base = src.Size
	end
	shell:SetAttribute("BaseSize", base * spec[1])
	shell:SetAttribute("Band", nil)
	shell:SetAttribute("Tex", nil)
	shell:SetAttribute("V", kind)
	shell:SetAttribute("VT", spec[4])
	shell:SetAttribute("VI", index)
	shell.Parent = folder
	return shell
end

-- d: diameter as a share of the creature's length
local function dotPart(folder, name, kind, index, d, color, at)
	local p = Instance.new("Part")
	p.Name = name
	p.CFrame = at
	p.Shape = Enum.PartType.Ball
	p.Material = NEON
	p.Color = color
	p.Transparency = 1
	p.Size = V3(0.1, 0.1, 0.1)
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	inert(p)
	p:SetAttribute("V", kind)
	p:SetAttribute("VI", index)
	p:SetAttribute("VS", d)
	p.Parent = folder
	return p
end

function FishFactory.clearVariant(model)
	if typeof(model) ~= "Instance" then
		return
	end
	local folder = model:FindFirstChild("Variant")
	while folder do
		folder:Destroy()
		folder = model:FindFirstChild("Variant")
	end
	variants[model] = nil
	local data = cache[model]
	if data then
		data.complete = false
		data.variant = nil
	end
end

function FishFactory.applyVariant(model, mutation, opts)
	if typeof(model) ~= "Instance" then
		return false
	end
	FishFactory.clearVariant(model)
	local look = (type(mutation) == "string") and LOOKS[mutation] or nil
	if not look then
		if model:GetAttribute("Mutation") ~= nil then
			model:SetAttribute("Mutation", nil)
		end
		return false
	end
	local viewport = type(opts) == "table" and opts.viewport == true
	local root = model:FindFirstChild("Root")
	local sources = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root and d:GetAttribute("Halo") == nil then
			local head = string.sub(d.Name, 1, 3)
			if head ~= "Eye" and head ~= "Pup" then
				sources[#sources + 1] = d
			end
		end
	end
	if #sources == 0 then
		return false
	end

	-- (phase 20) "built here" = made by build() (a new model's plain clone has a Root too)
	local built = model:GetAttribute("ModelKey") ~= nil
	local rig = model:GetAttribute("Rig") == true or isRig(model)
	-- size reference: a model built here knows its length, a plain clone is measured
	local len = model:GetAttribute("Length")
	local off = nil
	if not built or type(len) ~= "number" then
		local boxCF, boxSize = model:GetBoundingBox()
		len = math.max(boxSize.X, boxSize.Y, boxSize.Z, 0.1)
		off = model:GetPivot():PointToObjectSpace(boxCF.Position)
	end

	local folder = Instance.new("Model")
	folder.Name = "Variant"
	local main = nil -- the body's shell carries the light
	for i, src in ipairs(sources) do
		local band = tonumber(string.match(src.Name, "^Glow(%d)$"))
		local shell = shellPart(folder, src, "shell", band or 0, band and look.band or look.body)
		shell:SetAttribute("VSrc", i)
		if not band and (src.Name == "Body" or not main) then
			main = shell
		end
		if look.aura and src.Name == "Body" then
			shellPart(folder, src, "aura", 4, look.aura):SetAttribute("VSrc", i)
		end
	end
	local at = model:GetPivot()
	for i = 1, look.sparks or 0 do
		dotPart(folder, "Spark", "spark", i, 0.075, look.sparkColor, at)
	end
	for i = 1, look.stars or 0 do
		dotPart(folder, "Star", "star", i, 0.05, look.sparkColor, at)
	end
	for i = 1, look.trail or 0 do
		dotPart(folder, "Trail", "trail", i, 0.085, STAR_BLUE, at)
	end
	if look.light and not viewport and main then
		local light = Instance.new("PointLight")
		light.Color = look.light[1]
		light.Brightness = 0
		light.Range = math.clamp(len * 2.4, 6, 28)
		light.Shadows = false
		light.Enabled = false
		light:SetAttribute("Power", look.light[2])
		light.Parent = main
	end
	folder:SetAttribute("VLen", len)
	if off then
		folder:SetAttribute("VOff", off)
	end
	if rig then
		-- (phase 20) a rig's parts move with its joints: each shell rides on its own part
		for _, shell in ipairs(folder:GetChildren()) do
			local kind = shell:IsA("BasePart") and shell:GetAttribute("V")
			if kind == "shell" or kind == "aura" then
				local src = shell:GetAttribute("VSrc")
				local part = type(src) == "number" and sources[src]
				if part then
					shell.Anchored = false
					shell.CFrame = part.CFrame
					local weld = Instance.new("WeldConstraint")
					weld.Part0 = part
					weld.Part1 = shell
					weld.Parent = shell
				end
			end
		end
	end
	folder.Parent = model
	model:SetAttribute("Mutation", mutation)

	if built then
		-- pose() drives it: the record is rebuilt with the creature's next pose
		local count = 0
		for _, p in ipairs(model:GetDescendants()) do
			if p:IsA("BasePart") and p ~= root then
				count = count + 1
			end
		end
		model:SetAttribute("PartCount", count)
		local data = cache[model]
		if data then
			data.complete = false
		end
	else
		local v = collectVariant(model) or false
		variants[model] = v
		if v then
			variantShells(v, 0, 1)
		end
	end
	return true
end

function FishFactory.stepVariant(model, t, alpha)
	if typeof(model) ~= "Instance" then
		return
	end
	local v = variants[model]
	if v == nil then
		if model:GetAttribute("ModelKey") ~= nil then
			return -- built here: pose() animates it
		end
		v = collectVariant(model) or false
		variants[model] = v
	end
	if not v then
		return
	end
	local pivot = model:GetPivot()
	local off = v.off
	-- a plain clone of one of the 72 has its nose along its pivot's +X; a new model (Root) along -Z
	local centre = (typeof(off) == "Vector3") and pivot * CF(off) or pivot
	if not model:FindFirstChild("Root") then
		centre = centre * NOSE_INV
	end
	local len = (type(v.len) == "number") and v.len or 2
	variantStep(v, centre, len, tonumber(t) or 0, math.clamp(tonumber(alpha) or 1, 0, 1))
end

-- (phase 27) read-only: the display's current hidden / silhouette amounts (0..1), so a copier
-- (the reveal's Stage) can take a full-colour copy of a fish the dive is hiding at that moment
function FishFactory.visualState(model)
	local data = getData(model)
	if not data then
		return nil
	end
	return tonumber(data.tr) or 0, tonumber(data.sil) or 0
end

return FishFactory
