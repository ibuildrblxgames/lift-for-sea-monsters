--!nonstrict
-- LIFT THE OCEAN! / Ambience (client). Cheap life for the hub that HubBuilder built on the server:
-- boats and buoys bob, flags and bunting flap, gulls circle, palm crowns sway, the neighbours' fish
-- swim, lamps flicker, the ferris wheel turns, foam laps the sea wall and soft wave crests roll in
-- across the open water and whitecaps flicker far out. One RenderStepped loop, distance culled, safe when Workspace.Hub is
-- missing or rebuilt. HubBuilder tags instances with the attribute `Ambient` (see its header).
-- The wave crests and whitecaps are client-only parts under Workspace.OceanLocal (AmbienceWaves,
-- AmbienceCaps). Crests never come closer than 22 studs to the launch strip, whitecaps never closer
-- than 110 studs to the camera, and both stay off the islands (Workspace.Hub attribute `Isles`).
--
--   Ambience.start()   idempotent
--   Ambience.stop()    puts everything back at rest and disconnects

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ambience = {}

local V3 = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local sin, cos = math.sin, math.cos

-- how far each kind is animated, and on which frames (1 = every frame). Slow motions are spread over
-- several frames (staggered by record id) so only a fraction of the parts move on any one frame;
-- beyond 40% of the cull distance the interval doubles.
local CULL = { bob = 700, flag = 160, sway = 120, gull = 500, fish = 120, lamp = 120, wheel = 1000, foam = 300 }
local EVERY = { bob = 2, flag = 2, sway = 3, gull = 2, fish = 3, lamp = 4, wheel = 3, foam = 3 }
local CREST_COUNT = 20
local CREST_DIA = 3.2
local CREST_RISE = 0.42
local CAP_COUNT = 26 -- distant whitecaps

local started = false
local connections = {}
local records = {}
local restCache = setmetatable({}, { __mode = "k" }) -- part -> rest CFrame
local sizeCache = setmetatable({}, { __mode = "k" }) -- part -> rest Size
local dirty = true
local dirtyAt = 0
local frame = 0
local clock = 0
local warned = false
local FishFactory = nil

local moveParts = {}
local moveCFs = {}
local moveCount = 0

-- open water description (HubBuilder writes these on Workspace.Hub; defaults match Revision A)
local sea = { waterY = -1.5, minX = -100, maxX = 128, minZ = -15, maxZ = 72, isles = {} }
local crests = nil
local caps = nil
local crestRng = Random.new(12)

local function push(part, cf)
	moveCount = moveCount + 1
	moveParts[moveCount] = part
	moveCFs[moveCount] = cf
end

local function restOf(part)
	local cf = restCache[part]
	if not cf then
		cf = part.CFrame
		restCache[part] = cf
	end
	return cf
end

local function num(inst, name, default)
	local v = inst:GetAttribute(name)
	if type(v) == "number" then
		return v
	end
	return default
end

local function vec(inst, name, default)
	local v = inst:GetAttribute(name)
	if typeof(v) == "Vector3" then
		return v
	end
	return default
end

-- every BasePart under `root` with its rest CFrame
local function rigid(root)
	local parts, rests = {}, {}
	if root:IsA("BasePart") then
		parts[1] = root
		rests[1] = restOf(root)
	end
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then
			parts[#parts + 1] = d
			rests[#rests + 1] = restOf(d)
		end
	end
	return parts, rests
end

local function centreOf(parts, rests)
	if #parts == 0 then
		return V3(0, 0, 0)
	end
	return rests[1].Position
end

----------------------------------------------------------------------------------------
-- records
----------------------------------------------------------------------------------------
local makers = {}

function makers.bob(inst)
	local parts, rests = rigid(inst)
	if #parts == 0 then
		return nil
	end
	local pivot = centreOf(parts, rests)
	if inst:IsA("Model") and inst.PrimaryPart then
		pivot = restOf(inst.PrimaryPart).Position
	end
	return {
		parts = parts, rests = rests, pos = pivot,
		amp = num(inst, "BobAmp", 0.3), speed = num(inst, "BobSpeed", 1.2), tilt = num(inst, "BobTilt", 0.06),
		phase = num(inst, "Phase", 0),
	}
end

function makers.sway(inst)
	local parts, rests = rigid(inst)
	if #parts == 0 then
		return nil
	end
	local pivot = vec(inst, "Pivot", centreOf(parts, rests))
	return {
		parts = parts, rests = rests, pos = pivot,
		amp = num(inst, "Amp", 0.05), speed = num(inst, "Speed", 1), phase = num(inst, "Phase", 0),
	}
end

function makers.flag(inst)
	if not inst:IsA("BasePart") then
		return nil
	end
	local rest = restOf(inst)
	local hinge = vec(inst, "Hinge", V3(0, 0, 0))
	local axis = vec(inst, "FlagAxis", V3(0, 1, 0))
	if axis.Magnitude < 0.01 then
		axis = V3(0, 1, 0)
	end
	return {
		part = inst, pos = rest.Position, pre = rest * CF(hinge), post = CF(-hinge), axis = axis.Unit,
		amp = num(inst, "Amp", 0.3), speed = num(inst, "Speed", 4), phase = num(inst, "Phase", 0),
	}
end

function makers.gull(inst)
	local body = inst:FindFirstChild("Body")
	if not body or not body:IsA("BasePart") then
		return nil
	end
	local bodyRest = restOf(body)
	local inv = bodyRest:Inverse()
	local others, offsets = {}, {}
	local wingL, wingR = inst:FindFirstChild("WingL"), inst:FindFirstChild("WingR")
	for _, d in ipairs(inst:GetChildren()) do
		if d:IsA("BasePart") and d ~= body and d ~= wingL and d ~= wingR then
			others[#others + 1] = d
			offsets[#offsets + 1] = inv * restOf(d)
		end
	end
	if wingL then
		restOf(wingL)
	end
	if wingR then
		restOf(wingR)
	end
	local center = vec(inst, "Center", bodyRest.Position)
	return {
		body = body, wingL = wingL, wingR = wingR, others = others, offsets = offsets, pos = center,
		radius = num(inst, "Radius", 20), speed = num(inst, "Speed", 0.3), phase = num(inst, "Phase", 0),
	}
end

function makers.fish(inst)
	if not inst:IsA("Model") then
		return nil
	end
	local root = inst:FindFirstChild("Root")
	local home = vec(inst, "Home", root and root:IsA("BasePart") and root.Position or nil)
	if not home then
		return nil
	end
	return {
		model = inst, pos = home, home = home, roam = vec(inst, "Roam", V3(1.5, 0.4, 0.7)),
		speed = num(inst, "Speed", 0.5), phase = num(inst, "Phase", 0),
	}
end

function makers.lamp(inst)
	local light = inst:FindFirstChild("Glow")
	if not light or not light:IsA("PointLight") then
		return nil
	end
	local base = light:GetAttribute("BaseBrightness")
	if type(base) ~= "number" then
		base = light.Brightness
		light:SetAttribute("BaseBrightness", base)
	end
	return { light = light, pos = inst:IsA("BasePart") and inst.Position or V3(0, 0, 0), base = base, phase = inst:IsA("BasePart") and inst.Position.X or 0 }
end

function makers.foam(inst)
	if not inst:IsA("BasePart") then
		return nil
	end
	local size = sizeCache[inst]
	if not size then
		size = inst.Size
		sizeCache[inst] = size
	end
	local baseT = inst:GetAttribute("BaseTransparency")
	if type(baseT) ~= "number" then
		baseT = inst.Transparency
		inst:SetAttribute("BaseTransparency", baseT)
	end
	local rest = restOf(inst)
	return { part = inst, pos = rest.Position, rest = rest, size = size, baseT = baseT, round = inst.Shape == Enum.PartType.Cylinder, phase = num(inst, "Phase", 0), slide = vec(inst, "Slide", V3(0, 0, -0.35)) }
end

function makers.wheel(inst)
	local rotor = inst:FindFirstChild("Rotor")
	local carsFolder = inst:FindFirstChild("Cars")
	if not rotor then
		return nil
	end
	local parts, rests = rigid(rotor)
	local pivot = vec(inst, "Pivot", centreOf(parts, rests))
	local axis = vec(inst, "Axis", V3(0, 0, 1))
	local cars = {}
	if carsFolder then
		for _, car in ipairs(carsFolder:GetChildren()) do
			local cp, cr = rigid(car)
			local hang = vec(car, "Hang", centreOf(cp, cr))
			cars[#cars + 1] = { parts = cp, rests = cr, arm = hang - pivot }
		end
	end
	return { parts = parts, rests = rests, pos = pivot, axis = axis.Unit, rate = num(inst, "Rate", 0.1), cars = cars }
end

----------------------------------------------------------------------------------------
-- per-kind updates. t = seconds. They only queue CFrames (push) or write cheap properties.
----------------------------------------------------------------------------------------
local updaters = {}

function updaters.bob(r, t)
	local a = t * r.speed + r.phase
	local p = r.pos
	local T = CF(p.X, p.Y + sin(a) * r.amp, p.Z) * ANG(sin(a * 0.83 + 1.3) * r.tilt, 0, cos(a * 0.67) * r.tilt) * CF(-p.X, -p.Y, -p.Z)
	local parts, rests = r.parts, r.rests
	for i = 1, #parts do
		push(parts[i], T * rests[i])
	end
end

function updaters.sway(r, t)
	local a = t * r.speed + r.phase
	local p = r.pos
	local T = CF(p) * ANG(sin(a) * r.amp, 0, cos(a * 0.8) * r.amp) * CF(-p.X, -p.Y, -p.Z)
	local parts, rests = r.parts, r.rests
	for i = 1, #parts do
		push(parts[i], T * rests[i])
	end
end

function updaters.flag(r, t)
	local a = t * r.speed + r.phase
	local angle = r.amp * (sin(a) + 0.35 * sin(a * 2.7 + 1))
	push(r.part, r.pre * CFrame.fromAxisAngle(r.axis, angle) * r.post)
end

function updaters.gull(r, t)
	local a = r.phase + t * r.speed
	local c = r.pos
	local pos = V3(c.X + cos(a) * r.radius, c.Y + sin(t * 0.6 + r.phase) * 2.5, c.Z + sin(a) * r.radius)
	local dir = (r.speed >= 0) and 1 or -1
	local fwd = V3(-sin(a) * dir, 0, cos(a) * dir)
	local bodyCF = CFrame.lookAt(pos, pos + fwd) * ANG(0, 0, 0.32 * dir)
	push(r.body, bodyCF)
	for i = 1, #r.others do
		push(r.others[i], bodyCF * r.offsets[i])
	end
	-- flap in bursts, glide in between
	local burst = math.max(0, sin(t * 0.45 + r.phase * 2))
	local flap = sin(t * 8 + r.phase) * 0.6 * burst + 0.12
	if r.wingL then
		push(r.wingL, bodyCF * CF(-0.4, 0.15, 0) * ANG(0, 0, -flap) * CF(-1.3, 0, 0))
	end
	if r.wingR then
		push(r.wingR, bodyCF * CF(0.4, 0.15, 0) * ANG(0, 0, flap) * CF(1.3, 0, 0))
	end
end

function updaters.fish(r, t)
	if not FishFactory then
		return
	end
	local a = r.phase + t * r.speed
	local roam = r.roam
	local pos = r.home + V3(cos(a) * roam.X, sin(a * 2.3 + r.phase) * roam.Y, sin(a) * roam.Z)
	local tangent = V3(-sin(a) * roam.X, 0, cos(a) * roam.Z)
	FishFactory.pose(r.model, CFrame.lookAt(pos, pos + tangent), t)
end

function updaters.lamp(r, t)
	r.light.Brightness = r.base * (0.93 + 0.07 * math.noise(t * 2.2, r.phase * 0.37))
end

function updaters.foam(r, t)
	local k = sin(t * 0.9 + r.phase)
	local part = r.part
	part.Transparency = math.clamp(r.baseT + 0.22 + 0.24 * k, 0, 1)
	if r.round then
		-- a ring swells a little as it fades, like foam spreading
		local s = 1 + 0.035 * (1 + k)
		part.Size = V3(r.size.X, r.size.Y * s, r.size.Z * s)
	else
		-- a strip slides out from the land and back as it brightens and fades
		push(part, r.rest * CF(r.slide * (1 - k)))
	end
end

function updaters.wheel(r, t)
	local p = r.pos
	local R = CFrame.fromAxisAngle(r.axis, t * r.rate)
	local T = CF(p) * R * CF(-p.X, -p.Y, -p.Z)
	local parts, rests = r.parts, r.rests
	for i = 1, #parts do
		push(parts[i], T * rests[i])
	end
	for _, car in ipairs(r.cars) do
		local shift = R * car.arm - car.arm
		local cp, cr = car.parts, car.rests
		for i = 1, #cp do
			push(cp[i], cr[i] + shift)
		end
	end
end

----------------------------------------------------------------------------------------
-- scanning (and putting things back before a rescan, so rest poses are never captured mid-move)
----------------------------------------------------------------------------------------
local function restoreAll()
	for part, cf in pairs(restCache) do
		if part.Parent then
			part.CFrame = cf
		end
	end
	for part, size in pairs(sizeCache) do
		if part.Parent then
			part.Size = size
			local baseT = part:GetAttribute("BaseTransparency")
			if type(baseT) == "number" then
				part.Transparency = baseT
			end
		end
	end
end

local function rescan()
	dirty = false
	pcall(restoreAll)
	records = {}
	if not FishFactory then
		local ocean = ReplicatedStorage:FindFirstChild("Ocean")
		local module = ocean and ocean:FindFirstChild("FishFactory")
		if module then
			local ok, result = pcall(require, module)
			if ok and type(result) == "table" then
				FishFactory = result
			end
		end
	end
	local hub = workspace:FindFirstChild("Hub")
	if not hub then
		return
	end
	sea.waterY = num(hub, "WaterY", sea.waterY)
	local pmin, pmax = hub:GetAttribute("PlazaMin"), hub:GetAttribute("PlazaMax")
	if typeof(pmin) == "Vector3" and typeof(pmax) == "Vector3" then
		sea.minX, sea.maxX, sea.minZ, sea.maxZ = pmin.X, pmax.X, pmin.Z, pmax.Z
	end
	-- land to keep crests and whitecaps off: "x,z,r;x,z,r;..."
	local isles = {}
	local spots = hub:GetAttribute("Isles")
	if type(spots) == "string" then
		for x, z, r in string.gmatch(spots, "(-?%d+),(-?%d+),(-?%d+)") do
			isles[#isles + 1] = { tonumber(x), tonumber(z), tonumber(r) }
		end
	end
	sea.isles = isles
	local id = 0
	for _, inst in ipairs(hub:GetDescendants()) do
		local kind = inst:GetAttribute("Ambient")
		local maker = type(kind) == "string" and makers[kind] or nil
		if maker then
			local ok, rec = pcall(maker, inst)
			if ok and rec then
				id = id + 1
				rec.kind = kind
				rec.id = id
				rec.inst = inst
				rec.update = updaters[kind]
				rec.range = CULL[kind] or 300
				rec.every = EVERY[kind] or 2
				records[#records + 1] = rec
			end
		end
	end
end

local function markDirty(delay)
	dirty = true
	dirtyAt = os.clock() + (delay or 0.5)
end

----------------------------------------------------------------------------------------
-- wave crests: long low swells that rise, roll toward the island and sink again. Each one is two
-- shallow cylinders meeting at the peak and dipping under the surface at both ends (no end caps).
----------------------------------------------------------------------------------------
local function localFolder()
	local f = workspace:FindFirstChild("OceanLocal")
	if not f then
		f = Instance.new("Folder")
		f.Name = "OceanLocal"
		f.Parent = workspace
	end
	return f
end

local function openWater(x, z)
	if x > sea.minX - 78 and x < sea.maxX + 78 and z > sea.minZ - 5 and z < sea.maxZ + 90 then
		return false
	end
	local isles = sea.isles
	for i = 1, #isles do
		local it = isles[i]
		local dx, dz = x - it[1], z - it[2]
		local r = it[3] + 8
		if dx * dx + dz * dz < r * r then
			return false
		end
	end
	return true
end

local function ensureCrests()
	if crests and crests.folder.Parent then
		return crests
	end
	local folder = Instance.new("Folder")
	folder.Name = "AmbienceWaves"
	local list = {}
	local function half()
		local p = Instance.new("Part")
		p.Name = "Crest"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Shape = Enum.PartType.Cylinder
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.fromRGB(176, 240, 230)
		p.Transparency = 1
		p.Size = V3(15, CREST_DIA, CREST_DIA)
		p.CFrame = CF(0, -200, 0)
		p.Parent = folder
		return p
	end
	for i = 1, CREST_COUNT do
		list[i] = { a = half(), b = half(), life = 0, age = i * 0.37, x = 0, z = 0, yaw = 0, len = 30, tilt = 0.03, speed = 5, alive = false }
	end
	folder.Parent = localFolder()
	crests = { folder = folder, list = list }
	return crests
end

local function updateCrests(dt, camPos)
	local c = ensureCrests()
	local y = sea.waterY - CREST_DIA * 0.5
	for _, w in ipairs(c.list) do
		w.age = w.age + dt
		if w.age >= w.life then
			-- respawn somewhere on open water round the camera (mostly out in front of the strip)
			w.alive = false
			for _ = 1, 3 do
				-- a fan that widens with distance, most of it out in front of the launch strip
				local out = 24 + crestRng:NextNumber() ^ 1.4 * 230
				local z = camPos.Z + ((crestRng:NextNumber() < 0.8) and -out or out * 0.4)
				local x = camPos.X + crestRng:NextNumber(-1, 1) * (50 + out * 0.9)
				local away = V3(x - camPos.X, 0, z - camPos.Z).Magnitude
				if away > 16 and openWater(x, z) and openWater(x, z + 12) and openWater(x - 26, z + 8) and openWater(x + 26, z + 8) and openWater(x, z + 44) then
					w.x, w.z = x, z
					w.alive = true
					break
				end
			end
			w.age = 0
			w.life = crestRng:NextNumber(4.5, 7.5)
			w.len = crestRng:NextNumber(26, 60)
			w.yaw = crestRng:NextNumber(-0.16, 0.16)
			w.speed = crestRng:NextNumber(4, 6.5)
			if w.alive then
				w.a.Size = V3(w.len * 0.5 + 0.3, CREST_DIA, CREST_DIA)
				w.b.Size = w.a.Size
				w.tilt = math.atan(2.4 * CREST_RISE / (w.len * 0.5))
			else
				w.a.Transparency = 1
				w.b.Transparency = 1
				w.life = 0.6
			end
		end
		if w.alive then
			local k = w.age / w.life
			local z = w.z + w.age * w.speed
			local fade = sin(k * math.pi)
			-- sink away before reaching the island: the last 22 studs in front of the launch strip stay
			-- clean for the slam, the dive and the breach
			if w.x > sea.minX - 90 and w.x < sea.maxX + 90 and z < sea.maxZ then
				fade = fade * math.clamp((sea.minZ - 22 - z) / 14, 0, 1)
			end
			local alpha = 1 - 0.5 * fade
			w.a.Transparency = alpha
			w.b.Transparency = alpha
			-- sunk at birth and death, crown CREST_RISE above the surface at its peak
			local base = CF(w.x, y + CREST_RISE * (2.2 * fade - 1.2), z) * ANG(0, w.yaw, 0)
			push(w.a, base * ANG(0, 0, w.tilt) * CF(-w.len * 0.25, 0, 0))
			push(w.b, base * ANG(0, 0, -w.tilt) * CF(w.len * 0.25, 0, 0))
		end
	end
end

----------------------------------------------------------------------------------------
-- whitecaps: small white flecks that break and fade far out on the open water (never near the camera)
----------------------------------------------------------------------------------------
local function ensureCaps()
	if caps and caps.folder.Parent then
		return caps
	end
	local folder = Instance.new("Folder")
	folder.Name = "AmbienceCaps"
	local list = {}
	for i = 1, CAP_COUNT do
		local p = Instance.new("Part")
		p.Name = "Whitecap"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.fromRGB(255, 255, 255)
		p.Transparency = 1
		p.Size = V3(8, 0.1, 1)
		p.CFrame = CF(0, -200, 0)
		p.Parent = folder
		list[i] = { part = p, life = 0, age = i * 0.23, x = 0, z = 0, yaw = 0, alive = false }
	end
	folder.Parent = localFolder()
	caps = { folder = folder, list = list }
	return caps
end

local function updateCaps(dt, camPos)
	local c = ensureCaps()
	local y = sea.waterY + 0.16
	local list = c.list
	for i = 1, #list do
		local w = list[i]
		w.age = w.age + dt
		if w.age >= w.life then
			w.alive = false
			local out = 110 + crestRng:NextNumber() ^ 1.3 * 420
			local a = crestRng:NextNumber() * 6.2832
			local x, z = camPos.X + cos(a) * out, camPos.Z + sin(a) * out
			if openWater(x, z) and openWater(x - 7, z) and openWater(x + 7, z) then
				local grow = 0.7 + out / 400
				w.x, w.z = x, z
				w.yaw = crestRng:NextNumber(-0.25, 0.25)
				w.part.Size = V3(crestRng:NextNumber(5, 12) * grow, 0.1, crestRng:NextNumber(0.8, 1.5) * grow)
				w.alive = true
			else
				w.part.Transparency = 1
			end
			w.age = 0
			w.life = w.alive and crestRng:NextNumber(2.2, 4.2) or 0.5
		end
		if w.alive and (frame + i) % 2 == 0 then
			w.part.Transparency = 1 - 0.75 * sin(w.age / w.life * math.pi)
			push(w.part, CF(w.x, y, w.z + w.age * 1.6) * ANG(0, w.yaw, 0))
		end
	end
end

----------------------------------------------------------------------------------------
-- the loop
----------------------------------------------------------------------------------------
local function step(dt)
	frame = frame + 1
	clock = clock + math.min(dt, 0.1)
	if dirty and os.clock() >= dirtyAt then
		rescan()
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local camPos = camera.CFrame.Position
	local t = clock
	moveCount = 0
	table.clear(moveParts)
	table.clear(moveCFs)
	for i = 1, #records do
		local r = records[i]
		local d = (r.pos - camPos).Magnitude
		if d < r.range then
			local every = r.every
			if d > r.range * 0.4 then
				every = every * 2
			end
			if every <= 1 or (frame + r.id) % every == 0 then
				r.update(r, t)
			end
		end
	end
	if camPos.Y > -60 then
		updateCrests(dt, camPos)
		updateCaps(dt, camPos)
	end
	if moveCount > 0 then
		workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function safeStep(dt)
	local ok, err = pcall(step, dt)
	if not ok then
		-- most likely the Hub was rebuilt under us: drop everything and scan again shortly
		records = {}
		markDirty(1)
		if not warned then
			warned = true
			warn("[Ocean] Ambience step failed (will rescan): " .. tostring(err))
		end
	end
end
Ambience._step = safeStep -- for tests
function Ambience._stats()
	local byKind = {}
	for _, r in ipairs(records) do
		byKind[r.kind] = (byKind[r.kind] or 0) + 1
	end
	return { records = #records, moved = moveCount, byKind = byKind, failed = warned }
end

local function watchHub(hub)
	connections[#connections + 1] = hub.DescendantAdded:Connect(function()
		markDirty(0.6)
	end)
	connections[#connections + 1] = hub.DescendantRemoving:Connect(function(inst)
		if inst:GetAttribute("Ambient") ~= nil or inst:IsA("Model") then
			records = {}
			markDirty(0.6)
		end
	end)
end

function Ambience.start()
	if started then
		return
	end
	started = true
	connections[#connections + 1] = workspace.ChildAdded:Connect(function(child)
		if child.Name == "Hub" then
			records = {}
			watchHub(child)
			markDirty(1)
		end
	end)
	connections[#connections + 1] = workspace.ChildRemoved:Connect(function(child)
		if child.Name == "Hub" then
			records = {}
			markDirty(1)
		end
	end)
	local hub = workspace:FindFirstChild("Hub")
	if hub then
		watchHub(hub)
	end
	markDirty(1)
	local signal = RunService:IsClient() and RunService.RenderStepped or RunService.Heartbeat
	connections[#connections + 1] = signal:Connect(safeStep)
end

function Ambience.stop()
	if not started then
		return
	end
	started = false
	for _, c in ipairs(connections) do
		c:Disconnect()
	end
	connections = {}
	records = {}
	pcall(restoreAll)
	if crests then
		crests.folder:Destroy()
		crests = nil
	end
	if caps then
		caps.folder:Destroy()
		caps = nil
	end
	dirty = true
end

return Ambience
