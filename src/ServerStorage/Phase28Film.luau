-- Phase28Film (REVEAL-BC): Edit-only film rig for the Beyond Cosmic biomes. Nothing here touches a live script.
--   Film.reveal(zone, t)  the real OceanReveal catch (RevealQA24 harness clone of RS.OceanReveal) of the zone's
--                         biggest species, Colossal / Secret, POV 1 landscape, posed at sim time t. Returns a
--                         line ending in EYE [x,y,z] AT [x,y,z] for screen_capture.
--   Film.biome(zone, u)   the dive's descent set (RS.OceanStages.zone_NN clone) in a water box with the dive's
--                         zone colours, drift motes, light rays and its group motions; u = 0..1 along a slow
--                         camera move. Returns the same EYE/AT line.
--   Film.finish()         removes everything, restores Lighting and the Studio camera (Fixed / FOV 70).
local Film = {}
local SS = game:GetService("ServerStorage")
local RS = game:GetService("ReplicatedStorage")
local Http = game:GetService("HttpService")
local V, C = Vector3.new, CFrame.new

Film.PICK = {
	[13] = { sp = "117-Thousand-Flame-Wyrm", id = "exp2_thousand_flame_wyrm", name = "Thousand Flame Wyrm" },
	[14] = { sp = "126-The-Orchard-Whale", id = "exp2_the_orchard_whale", name = "The Orchard Whale" },
	[15] = { sp = "135-Skybreaker-Leviathan", id = "exp2_skybreaker_leviathan", name = "Skybreaker Leviathan" },
	[16] = { sp = "144-Royal-Apiary-Whale", id = "exp2_royal_apiary_whale", name = "Royal Apiary Whale" },
	[17] = { sp = "153-Midway-Moon-Dragon", id = "exp2_midway_moon_dragon", name = "Midway Moon Dragon" },
	[18] = { sp = "162-Emperor-Of-The-Pass", id = "exp2_emperor_of_the_pass", name = "Emperor of the Pass" },
	[19] = { sp = "171-The-Hourkeeper", id = "exp2_the_hourkeeper", name = "The Hourkeeper" },
	[20] = { sp = "180-Skyveil-Narwhal", id = "exp2_skyveil_narwhal", name = "Skyveil Narwhal" },
	[21] = { sp = "189-The-Last-Daylily", id = "exp2_the_last_daylily", name = "The Last Daylily" },
	[22] = { sp = "198-The-First-Leviathan", id = "exp2_the_first_leviathan", name = "The First Leviathan" },
}
Film.TIER, Film.SIZE = "Secret", "Colossal"
Film.WINDOW = { t0 = 5.5, t1 = 9.9, fps = 10 } -- 45 frames: just after the cut (5.405), swim-up, hit 8.425, hold to 9.9
-- (before the cut the real Roblox sky shows above the bait set in every biome, old ones too: kept out of the film)
Film.BIOME = { at = V(-30000, 4800, 30000), seconds = 8, fov = 50,
	from = V(-20, 15, 74), to = V(18, 3, 54), lookFrom = V(-6, 3, -12), lookTo = V(7, -3, -16) }
Film.DRIFT = { [13] = "FFF6AD", [14] = "78FFF1", [15] = "50F8FF", [16] = "FFF599", [17] = "52F9F9",
	[18] = "ACFF67", [19] = "68FFF4", [20] = "68FFF8", [21] = "FF8AAB", [22] = "FFF3C5" }

local function ctx() return _G.RevealQA24 end
local function H()
	local h = _G.Phase28FilmH
	if h and ctx() and ctx().run == "film28" then return h end
	h = require(SS.RevealQA24.Harness:Clone())
	_G.Phase28FilmH = h
	h.beginRun("film28")
	-- make sure every catalog id resolves even if Edit's require cache holds an older Cash
	local c = ctx()
	local map = {}
	for id, e in pairs(c.Directory.fish) do if e.catalog then map[e.catalog] = id end end
	local base = c.Cash
	c.Cash = setmetatable({ kitId = setmetatable(map, { __index = base.kitId }) }, { __index = base })
	return h
end
local function eye(cf)
	local p, a = cf.Position, cf.Position + cf.LookVector * 100
	return string.format(" EYE [%.3f,%.3f,%.3f] AT [%.3f,%.3f,%.3f]", p.X, p.Y, p.Z, a.X, a.Y, a.Z)
end

function Film.reveal(zone, t)
	local h = H()
	local c = ctx()
	local pick = assert(Film.PICK[zone], "no pick for zone " .. tostring(zone))
	local key = "film_z" .. zone
	local ci
	for i, cs in ipairs(h.CASES) do if cs.key == key then ci = i end end
	if not ci then
		table.insert(h.CASES, { key = key, sp = pick.sp, tier = Film.TIER, size = Film.SIZE })
		ci = #h.CASES
	end
	local want = key .. "_L_p1"
	if not c.cur or c.cur.name ~= want or t < c.cur.t - 1e-6 then
		h.prepare(ci, 1, "L")
	end
	local r = h.stepTo(t)
	return r .. eye(workspace.CurrentCamera.CFrame)
end

-- the dive's motions of a frontier stage, read from OceanDive's own table (block "-- N Name")
local function motionsOf(zone)
	local src = RS.OceanDive.Source
	local a = string.find(src, "    { -- " .. zone .. " ", 1, true)
	if not a then return {} end
	local b = string.find(src, "\n    },", a, true)
	local list = {}
	for name, mode, x, y, z, sp, am in string.gmatch(string.sub(src, a, b), '{"([^"]+)", "(%a+)", ([%-%d%.]+), ([%-%d%.]+), ([%-%d%.]+), ([%-%d%.]+), ([%-%d%.]+)}') do
		table.insert(list, { name, mode, tonumber(x), tonumber(y), tonumber(z), tonumber(sp), tonumber(am) })
	end
	return list
end
local function zoneRow(zone)
	local m = RS.OceanDive:Clone()
	local ok, D = pcall(require, m)
	m:Destroy()
	assert(ok, D)
	return D.Zones[zone]
end
local function panel(parent, cf, size, top, bottom, face)
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = bottom
	p.CFrame, p.Size = cf, size
	local g = Instance.new("SurfaceGui")
	g.Face = face
	g.LightInfluence = 0
	g.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	g.CanvasSize = Vector2.new(512, 512)
	g.Parent = p
	local f = Instance.new("Frame")
	f.Size = UDim2.fromScale(1, 1)
	f.BorderSizePixel = 0
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.Parent = g
	local gr = Instance.new("UIGradient")
	gr.Rotation = 90
	gr.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, top), ColorSequenceKeypoint.new(1, bottom) })
	gr.Parent = f
	p.Parent = parent
	return p
end

local B -- the current biome build
local function buildBiome(zone)
	local h = H()
	if B and B.zone == zone and B.root.Parent then return B end
	if B and B.root then B.root:Destroy() end
	h.finishCase()
	local row = zoneRow(zone)
	local hex = Color3.fromHex
	local top, mid, bottom = hex(row.top), hex(row.mid), hex(row.bottom)
	local root = Instance.new("Model")
	root.Name = "FilmBiome" .. zone
	local base = CFrame.new(Film.BIOME.at)
	local stage = RS.OceanStages[string.format("zone_%02d", zone)]:Clone()
	local origin = stage:FindFirstChild("Origin")
	stage.PrimaryPart = origin
	stage:PivotTo(base)
	stage.Parent = root
	-- the water box (no sky can show): walls fade top -> mid -> bottom like the dive's gradient
	local box = Instance.new("Model")
	box.Name = "Water"
	box.Parent = root
	local X, Y0, Y1, Z0, Z1 = 260, -170, 150, -260, 200
	local H2, cy = (Y1 - Y0), (Y0 + Y1) / 2
	panel(box, base * C(0, cy, Z0), V(2 * X, H2, 2), top, bottom, Enum.NormalId.Front)
	panel(box, base * C(0, cy, Z1), V(2 * X, H2, 2), top, bottom, Enum.NormalId.Back)
	panel(box, base * C(-X, cy, (Z0 + Z1) / 2), V(2, H2, Z1 - Z0), top, bottom, Enum.NormalId.Right)
	panel(box, base * C(X, cy, (Z0 + Z1) / 2), V(2, H2, Z1 - Z0), top, bottom, Enum.NormalId.Left)
	panel(box, base * C(0, Y1, (Z0 + Z1) / 2), V(2 * X, 2, Z1 - Z0), top, top, Enum.NormalId.Bottom)
	panel(box, base * C(0, Y0, (Z0 + Z1) / 2), V(2 * X, 2, Z1 - Z0), bottom, bottom, Enum.NormalId.Top)
	-- light rays (zones >= 12 have rays in the dive): long soft neon shafts from above
	local rays = Instance.new("Model")
	rays.Name = "Rays"
	rays.Parent = root
	local rng = Random.new(zone * 97)
	for i = 1, 7 do
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Material = Enum.Material.Neon
		p.Color = top:Lerp(Color3.new(1, 1, 1), .55)
		p.Transparency = .88
		p.Size = V(3 + 5 * rng:NextNumber(), 220, 1.2)
		p.CFrame = base * C(-90 + 30 * i + rng:NextNumber() * 10, 40, -60 - 40 * rng:NextNumber()) * CFrame.Angles(0, 0, math.rad(-22 + 6 * rng:NextNumber()))
		p.Parent = rays
	end
	-- drift motes (the dive's algae colour + accent + white), drifting up with time
	local motes = {}
	local drift, accent = hex(Film.DRIFT[zone] or row.accent), hex(row.accent)
	local mf = Instance.new("Model")
	mf.Name = "Motes"
	mf.Parent = root
	for i = 1, 90 do
		local p = Instance.new("Part")
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
		p.Shape = Enum.PartType.Ball
		p.Material = Enum.Material.Neon
		local d = .25 + .45 * rng:NextNumber()
		p.Size = V(d, d, d)
		p.Color = (i % 4 == 0) and accent or ((i % 3 == 0) and Color3.new(1, 1, 1) or drift)
		p.Transparency = .15 + .4 * rng:NextNumber()
		p.Parent = mf
		motes[i] = { p = p, at = V(-110 + 220 * rng:NextNumber(), -80 + 150 * rng:NextNumber(), -120 + 170 * rng:NextNumber()),
			rise = 1.2 + 2.4 * rng:NextNumber(), wob = rng:NextNumber() * 6.28 }
	end
	-- the dive's motions for this stage
	local movers = {}
	for _, m in ipairs(motionsOf(zone)) do
		local target = stage:FindFirstChild(m[1])
		if target and target:IsA("Model") then
			local pivot = base * C(m[3], m[4], m[5])
			table.insert(movers, { object = target, mode = m[2], pivot = pivot, offset = pivot:Inverse() * target:GetPivot(), speed = m[6], amount = m[7] })
		end
	end
	-- two focus points: the centres of the two biggest set groups (the biome's character pieces)
	local groups = {}
	for _, g in ipairs(stage:GetChildren()) do
		if g:IsA("Model") and string.sub(g.Name, 1, 6) ~= "Detail" then
			local n = 0
			for _, d in ipairs(g:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
			if n > 0 then
				local cf = g:GetBoundingBox()
				table.insert(groups, { n = n, p = base:PointToObjectSpace(cf.Position), name = g.Name })
			end
		end
	end
	table.sort(groups, function(a, b) return a.n > b.n end)
	local A = groups[1] and groups[1].p or V(-10, 0, -20)
	local Bp = groups[2] and groups[2].p or V(10, 0, -20)
	if A.X > Bp.X then A, Bp = Bp, A end
	local function clampP(p) return V(math.clamp(p.X, -40, 40), math.clamp(p.Y, -25, 25), math.clamp(p.Z, -60, 10)) end
	A, Bp = clampP(A), clampP(Bp)
	root.Parent = ctx().folder
	B = { zone = zone, root = root, base = base, movers = movers, motes = motes, A = A, B = Bp,
		focus = { groups[1] and groups[1].name, groups[2] and groups[2].name } }
	return B
end

function Film.biome(zone, u)
	local b = buildBiome(zone)
	u = math.clamp(u, 0, 1)
	local T = u * Film.BIOME.seconds
	for _, m in ipairs(b.movers) do
		local a = T * m.speed
		local v = math.sin(a) * m.amount
		local tr = m.mode == "bob" and C(0, v, 0) or m.mode == "swim" and C(v, 0, 0) or CFrame.Angles(0, 0, m.mode == "spin" and a or v)
		m.object:PivotTo(m.pivot * tr * m.offset)
	end
	for _, m in ipairs(b.motes) do
		local p = m.at + V(math.sin(m.wob + T * .7) * 1.5, T * m.rise, 0)
		m.p.CFrame = b.base * C(p)
	end
	-- the move: a slow arc in front of the set, sweeping its two character pieces, easing in and out
	-- (stage space: the dive's own lens is at (0, 8, 62) looking at the origin) a crane from upper left to
	-- lower right, drifting in, the aim panning across the set: the composition the stage was built for
	local e = u * u * (3 - 2 * u)
	local camP = Film.BIOME.from:Lerp(Film.BIOME.to, e) + V(0, 2.5 * math.sin(math.pi * u), 0)
	local look = Film.BIOME.lookFrom:Lerp(Film.BIOME.lookTo, e)
	local cf = b.base * CFrame.lookAt(camP, look)
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Fixed
	cam.FieldOfView = Film.BIOME.fov
	cam.CFrame = cf
	cam.Focus = cf * C(0, 0, -60)
	ctx().expectCF, ctx().expectFov = cf, cam.FieldOfView
	return string.format("biome z%d u=%.3f focus=%s,%s", zone, u, tostring(b.focus[1]), tostring(b.focus[2])) .. eye(cf)
end

function Film.finish()
	if B and B.root then pcall(function() B.root:Destroy() end) end
	B = nil
	local h = _G.Phase28FilmH
	if h and ctx() then pcall(h.finishRun) end
	_G.Phase28FilmH = nil
	local kit = SS.RevealQA24:FindFirstChild("Kit")
	if kit then kit:Destroy() end
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Fixed
	cam.FieldOfView = 70
	task.delay(0.5, function() cam.CameraType = Enum.CameraType.Fixed cam.FieldOfView = 70 end)
	local left = {}
	for _, c in ipairs(workspace:GetChildren()) do if c ~= workspace.Terrain and c ~= workspace.CurrentCamera then table.insert(left, c.Name) end end
	return "finished; workspace extras: " .. (#left == 0 and "none" or table.concat(left, ","))
end

return Film
