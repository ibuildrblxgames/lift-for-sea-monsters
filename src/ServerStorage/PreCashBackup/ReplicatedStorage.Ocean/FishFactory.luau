--!nonstrict
-- LIFT THE OCEAN! / FishFactory (shared). The 72 creatures, built from the owner's models in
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
--   FishFactory.length(speciesId) -> number        0.62 * creature.cube
--   FishFactory.cubeSize(speciesId) -> number      creature.cube: edge of its catch cube (studs)
--   FishFactory.tankLength(speciesId) -> number    longest side in the big aquarium: 3.6 (cube 3.0)
--                                                  .. 10 studs (cube 5.8), less for a tall or wide
--                                                  creature (none taller than 5.4, wider than 8).
--                                                  PierBuilder.setExhibit builds with it.
--   FishFactory.lengthOf(model) -> number          the longest side this model was built with
--   FishFactory.glowColor(speciesId) -> Color3     the creature's glow colour
--   FishFactory.pose(model, rootCFrame, t, opts?)  opts = { flick, puff, speed, scale }
--   FishFactory.setSilhouette(model, alpha)        0 = true colours .. 1 = near-black navy silhouette
--   FishFactory.setTransparency(model, alpha)      0 = opaque .. 1 = invisible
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

local function findAsset(key)
	local assets = ReplicatedStorage:FindFirstChild("OceanAssets")
	local folder = assets and assets:FindFirstChild("Creatures")
	local model = folder and folder:FindFirstChild(key)
	if model and model:IsA("Model") then
		return model
	end
	return nil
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
	local clone = source:Clone()
	local pivot = clone:GetPivot()
	local items = {}
	local lo = V3(math.huge, math.huge, math.huge)
	local hi = V3(-math.huge, -math.huge, -math.huge)
	local texture = ""
	for _, d in ipairs(clone:GetDescendants()) do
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
		local rest = NOSE_FIX * (CF((rel.Position - centre) * k) * rel.Rotation)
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
	return true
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
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") and p ~= root then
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
	return {
		root = root,
		parts = parts,
		halos = halos,
		list = list,
		cfs = cfs,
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
	end
	fresh.tries = tries
	if #fresh.parts >= fresh.expected or tries > 240 then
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
function FishFactory.length(speciesId)
	local rec = resolve(speciesId)
	local cube = rec and tonumber(rec.cube) or DEFAULT_CUBE
	return LENGTH_PER_CUBE * cube
end

function FishFactory.cubeSize(speciesId)
	local rec = resolve(speciesId)
	return rec and tonumber(rec.cube) or DEFAULT_CUBE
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

function FishFactory.tankLength(speciesId)
	local rec, key = resolve(speciesId)
	local cube = rec and tonumber(rec.cube) or DEFAULT_CUBE
	local len = math.clamp(TANK_MIN + (cube - 3) / 2.8 * (TANK_MAX - TANK_MIN), TANK_MIN, TANK_MAX)
	local ok, size = pcall(assetBounds, key)
	if ok and size then
		local longest = math.max(size.X, size.Y, size.Z)
		if longest > 0.05 and size.Y / longest * len > TANK_MAX_HEIGHT then
			len = TANK_MAX_HEIGHT * longest / size.Y
		end
		if longest > 0.05 and size.Z / longest * len > TANK_MAX_WIDTH then
			len = TANK_MAX_WIDTH * longest / size.Z
		end
	end
	return len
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

function FishFactory.build(speciesId, opts)
	local rec, key = resolve(speciesId)
	local target = FishFactory.length(speciesId)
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
	local source = findAsset(key)
	if source then
		local ok, built = pcall(buildReal, model, source, target, glow)
		real = ok and built == true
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
	return model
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
	local flick, puff, speed, scale = 0, 0, 1, 1
	if opts then
		flick = opts.flick or 0
		puff = opts.puff or 0
		speed = opts.speed or 1
		scale = opts.scale or 1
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
		if not rec.halo then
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
		if not rec.halo then
			rec.part.Transparency = alpha
		end
	end
	for i = 1, #data.halos do
		data.halos[i].q = -1
	end
	writeHalos(data, data.glowAt or 0)
	data.root.Transparency = 1
end

return FishFactory
