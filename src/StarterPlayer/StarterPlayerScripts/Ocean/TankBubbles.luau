--!nonstrict
-- LIFT FOR SEA MONSTERS / Ocean.TankBubbles (client, phase 24). The owner: "in the aquarium tank, add
-- a little bubbles ... looks like they are swimming in clear air". Purely client-side bubbles for the
-- walk-in GLASS aquarium of every lot (Workspace.Ocean.Piers.Pier<k>.Aquarium with Style = "glass"),
-- plus a soft moving light shimmer on the dry tunnel's walkway. Nothing here is replicated or read by
-- any other script: everything lives in one Folder under Workspace.CurrentCamera
-- ("OceanTankBubbles", one sub-folder per tank).
--
-- Per glass tank (rates at full quality, within 80 studs of the camera):
--   3 spot streams rising from the dressing (rocks, the chest, the clam, coral, columns...) in the
--     wings, spread apart (rates 4, 3, 3 per second);
--   2 thin curtains along the dry tunnel's OUTER sides (TUNNEL_GAP studs off its glass, 2.5/s each);
--   a small burst under the lid hatch every 7-13 s, and a bigger one when a new creature arrives
--     (Exhibit<slot>.Arrival, set by PierBuilder when one copy lands in a slot).
-- Every bubble rises straight up (no vertical acceleration) and its Lifetime * Speed never reaches the
-- water surface (it fades out SURFACE_GAP under it). A slow sideways sway (Acceleration, world space,
-- parallel to the tunnel for the curtains) and a squash wobble keep them alive.
--
-- Geometry, each piece read defensively in this order: the Aquarium's world-space attributes
-- (WaterCF/WaterSize, TunnelCF/TunnelSize, WalkCF/WalkSize, HatchCF, SurfaceY, BedY), else the
-- union of its direct-child parts (Water/WaterL/WaterR/WaterBack, Tunnel, Hatch.Cover), else
-- Config.layout.glass moved by Config.layout.lotOffsets[Pier.Lot].
--
-- Cost control: emitters of tanks farther than CULL_DISTANCE from the camera are disabled (rates
-- x0.6 beyond NEAR_DISTANCE), all rates follow the graphics quality (UserGameSettings
-- SavedQualityLevel 1-3 x0.4, 4-6 x0.7), the shimmer runs only for a tunnel within SHIMMER_DISTANCE
-- at quality >= 4. A tank is rebuilt when its Aquarium is rebuilt / its geometry attributes change, and
-- removed when the style is not glass (classic: nothing at all).
--
-- API: TankBubbles.start() -> controller (the LocalScript OceanTankBubbles calls it once).
--      TankBubbles.new(opts) -> controller, for the Edit-mode check: opts.world (where Ocean.Piers is),
--      opts.root (the Folder to build in), opts.Config; controller:watchWorld(),
--      controller:rebuild(pier), controller:step(dt, cameraPosition), controller:report(), controller:destroy().

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TankBubbles = {}

-- a soft ring shipped with every Roblox client (no asset upload, no paid asset)
TankBubbles.TEXTURE = "rbxasset://textures/particles/explosion01_shockwave_main.dds" -- a soft ring: reads as a bubble

local CULL_DISTANCE = 150 -- camera to the water box: no bubbles beyond
local NEAR_DISTANCE = 80 -- beyond: rates x0.6
local SHIMMER_DISTANCE = 30 -- camera to the tunnel: the floor shimmer only this close (own tunnel only)
local SURFACE_GAP = 0.35 -- every bubble is gone this far under the surface
local TUNNEL_GAP = 1.2 -- the curtains stand this far off the tunnel's outer glass
local CLEAR = 0.3 -- extra room on top of a bubble's worst sideways drift (see driftFor)
local SPOT_MIN_APART = 6 -- spot streams are at least this far apart (XZ)
local SPOT_COUNT = 3
local SPOT_RATES = { 4, 3, 3 }
local CURTAIN_RATE = 2.5
local STREAM_SPEED = { 2.0, 2.6 }
local SPOT_SPREAD = 3 -- degrees
local CURTAIN_SPREAD = 2.5
local SWAY = 0.25 -- studs/s^2, the sideways sway's amplitude
local SWAY_PERIOD = { 2.6, 3.6 } -- seconds
local BURST_EVERY = { 7, 13 } -- seconds between two hatch bursts
local BURST_COUNT = 8
local ARRIVAL_COUNT = 16
local BURST_SPEED = { 3.2, 4.2 }
local BURST_SPREAD = 14
local BURST_DEPTH = 7 -- the hatch burst starts this far under the surface (never into the tunnel)
local FAST_TICK = 0.1 -- sway / shimmer / bursts
local SLOW_TICK = 0.5 -- culling / quality

local BUBBLE_A = Color3.fromRGB(236, 252, 255)
local BUBBLE_B = Color3.fromRGB(196, 238, 255)
local SHIMMER = Color3.fromRGB(150, 225, 255)

local GEOM_ATTRS = { "Style", "WaterCF", "WaterSize", "TunnelCF", "TunnelSize", "WalkCF", "WalkSize", "HatchCF", "SurfaceY", "BedY" }
local WATER_PARTS = { Water = true, WaterL = true, WaterR = true, WaterBack = true }
local TUNNEL_PARTS = { Tunnel = true }
local GEOM_CHILDREN = { Water = true, WaterL = true, WaterR = true, WaterBack = true, Tunnel = true, Hatch = true }
-- the dressing a spot stream may rise from, best first
local SOURCES = { Rock = 1, ChestGold = 1, Chest = 2, Pearl = 1, Clam = 2, CoralTip = 2, Coral = 3, ColumnCap = 3, Column = 3, WreckHull = 3, WreckMast = 4, Bud = 4 }

----------------------------------------------------------------------------------------
-- boxes (world axis-aligned: { min = Vector3, max = Vector3 })
----------------------------------------------------------------------------------------
local function aabb(cf, size)
	local h = size * 0.5
	local rx, ry, rz = cf.XVector, cf.YVector, cf.ZVector
	local ext = Vector3.new(
		math.abs(rx.X) * h.X + math.abs(ry.X) * h.Y + math.abs(rz.X) * h.Z,
		math.abs(rx.Y) * h.X + math.abs(ry.Y) * h.Y + math.abs(rz.Y) * h.Z,
		math.abs(rx.Z) * h.X + math.abs(ry.Z) * h.Y + math.abs(rz.Z) * h.Z
	)
	return { min = cf.Position - ext, max = cf.Position + ext }
end

local function union(a, b)
	if not a then
		return b
	end
	if not b then
		return a
	end
	return { min = a.min:Min(b.min), max = a.max:Max(b.max) }
end

local function center(b)
	return (b.min + b.max) * 0.5
end

local function attrBox(inst, cfName, sizeName)
	local cf, size = inst:GetAttribute(cfName), inst:GetAttribute(sizeName)
	if typeof(cf) == "CFrame" and typeof(size) == "Vector3" and size.X > 0 and size.Y > 0 and size.Z > 0 then
		return aabb(cf, size)
	end
	return nil
end

local function partsBox(inst, names)
	local box = nil
	for _, child in ipairs(inst:GetChildren()) do
		if names[child.Name] and child:IsA("BasePart") then
			box = union(box, aabb(child.CFrame, child.Size))
		end
	end
	return box
end

local function cfgBox(entry, off)
	if type(entry) == "table" and typeof(entry.center) == "Vector3" and typeof(entry.size) == "Vector3" then
		return { min = entry.center + off - entry.size * 0.5, max = entry.center + off + entry.size * 0.5 }
	end
	return nil
end

-- distance from a point to a box (0 inside)
local function boxDistance(b, p)
	local q = p:Max(b.min):Min(b.max)
	return (p - q).Magnitude
end

-- is (x, z) inside the box's footprint grown by m (m < 0 shrinks it)?
local function inFootprint(b, x, z, m)
	return x >= b.min.X - m and x <= b.max.X + m and z >= b.min.Z - m and z <= b.max.Z + m
end

----------------------------------------------------------------------------------------
-- style and geometry
----------------------------------------------------------------------------------------
local function oceanStyle()
	local ok, style = pcall(function()
		local ocean = ReplicatedStorage:FindFirstChild("Ocean")
		return ocean and ocean:GetAttribute("AquariumStyle")
	end)
	return ok and style or nil
end

-- the tank's own Style wins (it is what the server built); then the pier's; then the switch
local function isGlass(pier, aq)
	local s = aq:GetAttribute("Style")
	if s ~= nil then
		return s == "glass"
	end
	s = pier:GetAttribute("AquariumStyle")
	if s ~= nil then
		return s == "glass"
	end
	return oceanStyle() == "glass" and aq:FindFirstChild("WaterL") ~= nil
end

local function lotOf(pier)
	local k = tonumber(pier:GetAttribute("Lot"))
	if not k then
		k = tonumber(string.match(pier.Name, "^Pier(%d+)$"))
	end
	return k
end

local function readGeometry(Config, pier, aq)
	local L = Config and Config.layout or nil
	local glass = (L and type(L.glass) == "table") and L.glass or nil
	local k = lotOf(pier)
	local offX = (L and type(L.lotOffsets) == "table" and k and tonumber(L.lotOffsets[k])) or 0
	local off = Vector3.new(offX, 0, 0)
	local g = { source = {} }
	g.water = attrBox(aq, "WaterCF", "WaterSize")
	g.source.water = "attr"
	if not g.water then
		g.water, g.source.water = partsBox(aq, WATER_PARTS), "parts"
	end
	if not g.water and glass then
		g.water, g.source.water = cfgBox(glass.water, off), "config"
	end
	if not g.water then
		return nil
	end
	g.tunnel, g.source.tunnel = attrBox(aq, "TunnelCF", "TunnelSize"), "attr"
	if not g.tunnel then
		g.tunnel, g.source.tunnel = partsBox(aq, TUNNEL_PARTS), "parts"
	end
	if not g.tunnel and glass then
		g.tunnel, g.source.tunnel = cfgBox(glass.tunnel, off), "config"
	end
	g.walk = attrBox(aq, "WalkCF", "WalkSize") or (glass and cfgBox(glass.walk, off)) or nil
	if not g.walk and g.tunnel then
		g.walk = { min = g.tunnel.min + Vector3.new(0.4, 0, 0), max = g.tunnel.max - Vector3.new(0.4, 0.4, 0.4) }
	end
	local hcf = aq:GetAttribute("HatchCF")
	if typeof(hcf) == "CFrame" then
		g.hatch = hcf.Position
	else
		local hatch = aq:FindFirstChild("Hatch")
		local cover = hatch and hatch:FindFirstChild("Cover")
		if cover and cover:IsA("BasePart") then
			g.hatch = cover.Position
		elseif L and type(L.hatch) == "table" and typeof(L.hatch.center) == "Vector3" and glass then
			g.hatch = L.hatch.center + off
		end
	end
	local sy, by = tonumber(aq:GetAttribute("SurfaceY")), tonumber(aq:GetAttribute("BedY"))
	g.surfaceY = sy or g.water.max.Y
	g.bedY = by or g.water.min.Y
	if g.surfaceY - g.bedY < 4 then
		return nil
	end
	return g
end

----------------------------------------------------------------------------------------
-- quality
----------------------------------------------------------------------------------------
local function qualityFactor()
	local ok, level = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel
	end)
	if not ok or typeof(level) ~= "EnumItem" or level == Enum.SavedQualitySetting.Automatic then
		return 1
	end
	local n = tonumber(string.match(level.Name, "%d+")) or 10
	if n <= 3 then
		return 0.4
	elseif n <= 6 then
		return 0.7
	end
	return 1
end
TankBubbles.qualityFactor = qualityFactor

----------------------------------------------------------------------------------------
-- instances
----------------------------------------------------------------------------------------
local function hostPart(parent, name, pos, size)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Locked = true
	p.Transparency = 1
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = CFrame.new(pos)
	pcall(function()
		p.AudioCanCollide = false
	end)
	pcall(function()
		p.EnableFluidForces = false
	end)
	p.Parent = parent
	return p
end

local SIZE_SEQ = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.18),
	NumberSequenceKeypoint.new(0.12, 0.36),
	NumberSequenceKeypoint.new(1, 0.56),
})
local FADE_SEQ = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.08, 0.2),
	NumberSequenceKeypoint.new(0.8, 0.32),
	NumberSequenceKeypoint.new(1, 1),
})
local SQUASH_SEQ = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.2, 0.18),
	NumberSequenceKeypoint.new(0.4, -0.14),
	NumberSequenceKeypoint.new(0.6, 0.16),
	NumberSequenceKeypoint.new(0.8, -0.12),
	NumberSequenceKeypoint.new(1, 0),
})
local BURST_SIZE = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.1),
	NumberSequenceKeypoint.new(0.15, 0.22),
	NumberSequenceKeypoint.new(1, 0.34),
})

-- o: life (max lifetime), speed {min, max}, spread (degrees), size?
local function makeEmitter(host, o)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Bubbles"
	e.Texture = TankBubbles.TEXTURE
	e.Color = ColorSequence.new(BUBBLE_A, BUBBLE_B)
	e.LightEmission = 0.45
	e.LightInfluence = 0.4
	pcall(function()
		e.Brightness = 1.6
	end)
	e.Size = o.size or SIZE_SEQ
	e.Transparency = FADE_SEQ
	pcall(function()
		e.Squash = SQUASH_SEQ
	end)
	e.Lifetime = NumberRange.new(o.life * 0.86, o.life)
	e.Speed = NumberRange.new(o.speed[1], o.speed[2])
	e.SpreadAngle = Vector2.new(o.spread, o.spread)
	e.EmissionDirection = Enum.NormalId.Top
	e.Acceleration = Vector3.zero
	e.Drag = 0
	e.VelocityInheritance = 0
	e.LockedToPart = false
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-20, 20)
	e.Orientation = Enum.ParticleOrientation.FacingCamera
	e.Rate = 0
	e.Enabled = false
	e.Parent = host
	return e
end

-- the longest life that keeps a bubble (vertical speed <= max speed) under the surface
local function lifeFor(g, emitTopY, speedMax)
	return math.max(0.3, (g.surfaceY - SURFACE_GAP - emitTopY) / speedMax)
end

-- the worst sideways drift of a stream bubble while it rises `height` studs: the spread cone (its
-- slowest climb, its fastest sideways speed) plus the sway (a sine acceleration of amplitude SWAY
-- leaves a bubble a steady sideways speed of at most SWAY / omega and an offset of SWAY / omega^2)
local function driftFor(height, spread, withSway)
	if height <= 0 then
		return 0
	end
	local a = math.rad(spread)
	local t = height / (STREAM_SPEED[1] * math.cos(a))
	local omega = math.pi * 2 / SWAY_PERIOD[2]
	local sway = withSway and SWAY or 0
	return t * (STREAM_SPEED[2] * math.sin(a) + sway / omega) + sway / (omega * omega)
end
TankBubbles.driftFor = driftFor

----------------------------------------------------------------------------------------
-- choosing the spot streams
----------------------------------------------------------------------------------------
-- a spot stream's source (0.6 wide) keeps its bubbles' worst drift off the glass walls over the whole
-- climb, and off the tunnel until they are above its roof
local function spotOk(g, x, y, z)
	local w = g.water
	if y < g.bedY - 0.5 or y > g.surfaceY - 8 then
		return false
	end
	if not inFootprint(w, x, z, -(0.3 + driftFor(g.surfaceY - y, SPOT_SPREAD, true) + CLEAR)) then
		return false
	end
	if g.tunnel and inFootprint(g.tunnel, x, z, 0.3 + driftFor(g.tunnel.max.Y - y, SPOT_SPREAD, true) + CLEAR) then
		return false
	end
	return true
end

local function chooseSpots(g, aq, count)
	local cands, seeds = {}, {}
	for _, child in ipairs(aq:GetChildren()) do
		if child:IsA("BasePart") then
			local pri = SOURCES[child.Name]
			if pri then
				local b = aabb(child.CFrame, child.Size)
				local p = Vector3.new(child.Position.X, b.max.Y + 0.1, child.Position.Z)
				if spotOk(g, p.X, p.Y, p.Z) then
					table.insert(cands, { pos = p, pri = pri, name = child.Name })
				end
			elseif child.Name == "Bubbler" then
				table.insert(seeds, child.Position) -- someone else's bubble column: keep apart from it
			end
		end
	end
	-- fallbacks on the bed of the wings (front and back of each)
	local w = g.water
	local tx0 = g.tunnel and g.tunnel.min.X or center(w).X
	local tx1 = g.tunnel and g.tunnel.max.X or center(w).X
	local wl, wr = (w.min.X + tx0) * 0.5, (tx1 + w.max.X) * 0.5
	for _, f in ipairs({ { wl, 0.25 }, { wr, 0.75 }, { wr, 0.3 }, { wl, 0.7 } }) do
		local z = w.min.Z + (w.max.Z - w.min.Z) * f[2]
		local p = Vector3.new(f[1], g.bedY + 0.1, z)
		if spotOk(g, p.X, p.Y, p.Z) then
			table.insert(cands, { pos = p, pri = 9, name = "Bed" })
		end
	end
	table.sort(cands, function(a, b)
		if a.pri ~= b.pri then
			return a.pri < b.pri
		end
		if a.pos.X ~= b.pos.X then
			return a.pos.X < b.pos.X
		end
		return a.pos.Z < b.pos.Z
	end)
	local chosen = {}
	local midX = center(w).X
	-- how many more streams the point's wing already has than the other wing
	local function crowd(p)
		local same = 0
		for _, c in ipairs(chosen) do
			if (c.pos.X < midX) == (p.X < midX) then
				same += 1
			end
		end
		return math.max(0, same - (#chosen - same))
	end
	local function apart(p)
		local best = math.huge
		for _, s in ipairs(seeds) do
			best = math.min(best, Vector2.new(p.X - s.X, p.Z - s.Z).Magnitude)
		end
		for _, c in ipairs(chosen) do
			best = math.min(best, Vector2.new(p.X - c.pos.X, p.Z - c.pos.Z).Magnitude)
		end
		return best
	end
	while #chosen < count do
		local pick, pickScore = nil, -1
		for _, c in ipairs(cands) do
			if not c.used then
				local d = apart(c.pos)
				if d >= SPOT_MIN_APART then
					-- far apart first; a better source counts as 4 studs farther, a crowded wing 8 nearer
					local score = math.min(d, 40) + (10 - c.pri) * 4 - 8 * crowd(c.pos)
					if score > pickScore then
						pick, pickScore = c, score
					end
				end
			end
		end
		if not pick then
			break
		end
		pick.used = true
		table.insert(chosen, pick)
	end
	return chosen
end

----------------------------------------------------------------------------------------
-- one tank
----------------------------------------------------------------------------------------
local function buildTank(self, pier, aq, g)
	local k = lotOf(pier) or 0
	local folder = Instance.new("Folder")
	folder.Name = "Tank" .. tostring(k)
	local tank = {
		pier = pier,
		aq = aq,
		g = g,
		folder = folder,
		streams = {},
		conns = {},
		visible = false,
		rateMul = -1,
		builtAt = os.clock(),
		nextBurst = 3 + math.random() * 4,
		lot = k,
	}
	local rng = Random.new(k * 7919 + 17)
	local function sway(axis)
		return { axis = axis, phase = rng:NextNumber(0, math.pi * 2), omega = math.pi * 2 / rng:NextNumber(SWAY_PERIOD[1], SWAY_PERIOD[2]) }
	end

	-- spot streams
	local spots = chooseSpots(g, aq, SPOT_COUNT)
	for i, spot in ipairs(spots) do
		local host = hostPart(folder, "Spot" .. i, spot.pos, Vector3.new(0.6, 0.2, 0.6))
		local top = spot.pos.Y + 0.1
		local life = lifeFor(g, top, STREAM_SPEED[2])
		local e = makeEmitter(host, { life = life, speed = STREAM_SPEED, spread = SPOT_SPREAD })
		local s = sway(Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit)
		s.kind, s.em, s.base, s.host, s.source, s.life, s.topY, s.spread = "spot", e, SPOT_RATES[i] or 3, host, spot.name, life, top, SPOT_SPREAD
		table.insert(tank.streams, s)
	end

	-- curtains along the tunnel's outer sides (their sway runs along the tunnel, never toward it; the
	-- ends keep the worst drift off the front and back glass)
	local t, w = g.tunnel, g.water
	if t then
		local endGap = driftFor(g.surfaceY - g.bedY, CURTAIN_SPREAD, true) + CLEAR
		local sideGap = driftFor(g.surfaceY - g.bedY, CURTAIN_SPREAD, false) + CLEAR
		local za, zb = math.max(t.min.Z, w.min.Z + endGap), math.min(t.max.Z, w.max.Z - endGap)
		local okTunnel = driftFor(t.max.Y - g.bedY, CURTAIN_SPREAD, false) + 0.15 + CLEAR * 0.5 <= TUNNEL_GAP
		for side = -1, 1, 2 do
			local x = side < 0 and (t.min.X - TUNNEL_GAP) or (t.max.X + TUNNEL_GAP)
			if okTunnel and zb - za > 2 and x - 0.15 - sideGap > w.min.X and x + 0.15 + sideGap < w.max.X then
				local pos = Vector3.new(x, g.bedY + 0.1, (za + zb) * 0.5)
				local host = hostPart(folder, side < 0 and "CurtainL" or "CurtainR", pos, Vector3.new(0.3, 0.2, zb - za))
				local top = pos.Y + 0.1
				local life = lifeFor(g, top, STREAM_SPEED[2])
				local e = makeEmitter(host, { life = life, speed = STREAM_SPEED, spread = CURTAIN_SPREAD })
				local s = sway(Vector3.new(0, 0, 1)) -- parallel to the tunnel: never toward it
				s.kind, s.em, s.base, s.host, s.source, s.life, s.topY, s.spread = "curtain", e, CURTAIN_RATE, host, "tunnel side", life, top, CURTAIN_SPREAD
				table.insert(tank.streams, s)
			end
		end
	end

	-- the hatch burst
	if g.hatch then
		local y = g.surfaceY - BURST_DEPTH
		if t and inFootprint(t, g.hatch.X, g.hatch.Z, 1) then
			y = math.max(y, t.max.Y + 1.5)
		end
		if y < g.surfaceY - 1.5 and inFootprint(w, g.hatch.X, g.hatch.Z, -1) then
			local host = hostPart(folder, "HatchBurst", Vector3.new(g.hatch.X, y, g.hatch.Z), Vector3.new(1.6, 0.2, 1.6))
			local top = y + 0.1
			local life = lifeFor(g, top, BURST_SPEED[2])
			local e = makeEmitter(host, { life = life, speed = BURST_SPEED, spread = BURST_SPREAD, size = BURST_SIZE })
			tank.burst = { em = e, host = host, life = life, topY = top, spread = BURST_SPREAD, speed = BURST_SPEED }
		end
	end

	-- the shimmer on the walkway: a light under the roof breathing, two soft patches drifting along
	local wk = g.walk
	if wk and wk.max.Y - wk.min.Y > 3 and wk.max.Z - wk.min.Z > 4 then
		local c = center(wk)
		local hostY = wk.max.Y - 0.3
		local host = hostPart(folder, "Shimmer", Vector3.new(c.X, hostY, c.Z), Vector3.new(math.max(1, wk.max.X - wk.min.X - 0.4), 0.1, math.max(1, wk.max.Z - wk.min.Z - 0.6)))
		local sl = Instance.new("SurfaceLight")
		sl.Name = "Caustic"
		sl.Face = Enum.NormalId.Bottom
		sl.Angle = 80
		sl.Range = hostY - wk.min.Y + 1
		sl.Brightness = 0.35
		sl.Color = SHIMMER
		sl.Shadows = false
		sl.Enabled = false
		sl.Parent = host
		local patches = {}
		for i = 1, 2 do
			local a = Instance.new("Attachment")
			a.Name = "Patch" .. i
			a.Position = Vector3.new(0, wk.min.Y + 1.1 - hostY, 0)
			a.Parent = host
			local pl = Instance.new("PointLight")
			pl.Name = "Caustic"
			pl.Range = 5
			pl.Brightness = 0.5
			pl.Color = SHIMMER
			pl.Shadows = false
			pl.Enabled = false
			pl.Parent = a
			table.insert(patches, { att = a, light = pl, k = i })
		end
		tank.shimmer = {
			host = host,
			surface = sl,
			patches = patches,
			on = false,
			box = t or wk,
			halfX = math.max(0, (wk.max.X - wk.min.X) * 0.5 - 1.2),
			halfZ = math.max(0, (wk.max.Z - wk.min.Z) * 0.5 - 2),
			y = wk.min.Y + 1.1 - hostY,
		}
	end

	-- a creature arriving through the hatch: a bigger burst (Exhibit<slot>.Arrival = server time)
	local function watchExhibit(ex)
		table.insert(tank.conns, ex:GetAttributeChangedSignal("Arrival"):Connect(function()
			self:arrival(tank, ex)
		end))
		task.defer(function()
			self:arrival(tank, ex)
		end)
	end
	local exhibits = pier:FindFirstChild("Exhibits")
	if exhibits then
		for _, ex in ipairs(exhibits:GetChildren()) do
			watchExhibit(ex)
		end
		table.insert(tank.conns, exhibits.ChildAdded:Connect(watchExhibit))
	end

	folder.Parent = self.root
	return tank
end

function TankBubbles.arrivalFresh(ex)
	local at = tonumber(ex:GetAttribute("Arrival"))
	if not at then
		return false
	end
	local ok, now = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return ok and math.abs(now - at) < 4
end

----------------------------------------------------------------------------------------
-- the controller
----------------------------------------------------------------------------------------
local Controller = {}
Controller.__index = Controller

function TankBubbles.new(opts)
	opts = opts or {}
	local self = setmetatable({}, Controller)
	self.opts = opts
	self.world = opts.world or Workspace
	self.Config = opts.Config
	self.tanks = {} -- [pier] = tank
	self.watched = {} -- [pier] = { connections }
	self.aqHooks = {} -- [pier] = { aq, conns }
	self.pending = {}
	self.conns = {}
	self.quality = qualityFactor()
	self.clock = 0
	self.fastT, self.slowT = 0, SLOW_TICK
	self.burstsFired = 0
	if opts.root then
		self.root = opts.root
	else
		local root = Instance.new("Folder")
		root.Name = "OceanTankBubbles"
		root.Parent = Workspace.CurrentCamera
		self.root = root
		table.insert(self.conns, Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
			if Workspace.CurrentCamera and self.root then
				self.root.Parent = Workspace.CurrentCamera
			end
		end))
	end
	return self
end

function Controller:clearTank(pier)
	local tank = self.tanks[pier]
	if not tank then
		return
	end
	self.tanks[pier] = nil
	for _, c in ipairs(tank.conns) do
		c:Disconnect()
	end
	tank.folder:Destroy()
end

-- the pier's current Aquarium: rebuilt / restyled / its geometry changed -> look again (kept while the
-- style is classic too, so switching it back to glass is seen)
function Controller:unhookAquarium(pier)
	local hook = self.aqHooks[pier]
	self.aqHooks[pier] = nil
	if hook then
		for _, c in ipairs(hook.conns) do
			c:Disconnect()
		end
	end
end

function Controller:hookAquarium(pier, aq)
	local conns = {}
	self.aqHooks[pier] = { aq = aq, conns = conns }
	table.insert(conns, aq.AncestryChanged:Connect(function()
		if aq.Parent ~= pier then
			self:schedule(pier)
		end
	end))
	for _, name in ipairs(GEOM_ATTRS) do
		table.insert(conns, aq:GetAttributeChangedSignal(name):Connect(function()
			self:schedule(pier)
		end))
	end
	local function geomChild(child)
		if GEOM_CHILDREN[child.Name] then
			self:schedule(pier)
		end
	end
	table.insert(conns, aq.ChildAdded:Connect(geomChild))
	table.insert(conns, aq.ChildRemoved:Connect(geomChild))
end

function Controller:rebuild(pier)
	self:clearTank(pier)
	self:unhookAquarium(pier)
	if self.dead or not pier.Parent then
		return nil
	end
	local aq = pier:FindFirstChild("Aquarium")
	if not aq then
		return nil
	end
	self:hookAquarium(pier, aq)
	if not isGlass(pier, aq) then
		return nil
	end
	local g = readGeometry(self.Config, pier, aq)
	if not g then
		return nil
	end
	local ok, tank = pcall(buildTank, self, pier, aq, g)
	if not ok then
		warn("[TankBubbles] " .. pier.Name .. ": " .. tostring(tank))
		return nil
	end
	self.tanks[pier] = tank
	self.slowT = SLOW_TICK -- cull at the next step
	return tank
end

function Controller:schedule(pier, delay)
	if self.dead then
		return
	end
	local token = (self.pending[pier] or 0) + 1
	self.pending[pier] = token
	task.delay(delay or 0.4, function()
		if self.pending[pier] == token and not self.dead then
			self.pending[pier] = nil
			self:rebuild(pier)
		end
	end)
end

function Controller:unwatch(pier)
	local conns = self.watched[pier]
	if conns then
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
	end
	self.watched[pier] = nil
	self.pending[pier] = nil
	self:unhookAquarium(pier)
	self:clearTank(pier)
end

function Controller:watchPier(pier)
	if self.watched[pier] or not string.match(pier.Name, "^Pier%d+$") then
		return
	end
	local conns = {}
	self.watched[pier] = conns
	local function poke(child)
		if child.Name == "Aquarium" or child.Name == "Exhibits" then
			self:schedule(pier)
		end
	end
	table.insert(conns, pier.ChildAdded:Connect(poke))
	table.insert(conns, pier.ChildRemoved:Connect(poke))
	table.insert(conns, pier:GetAttributeChangedSignal("AquariumStyle"):Connect(function()
		self:schedule(pier)
	end))
	table.insert(conns, pier.AncestryChanged:Connect(function()
		if not pier:IsDescendantOf(self.world) then
			self:unwatch(pier)
		end
	end))
	self:schedule(pier, 0.2)
end

function Controller:watchPiers(piers)
	for _, pier in ipairs(piers:GetChildren()) do
		self:watchPier(pier)
	end
	table.insert(self.conns, piers.ChildAdded:Connect(function(pier)
		self:watchPier(pier)
	end))
end

function Controller:watchOcean(ocean)
	local piers = ocean:FindFirstChild("Piers")
	if piers then
		self:watchPiers(piers)
	end
	table.insert(self.conns, ocean.ChildAdded:Connect(function(child)
		if child.Name == "Piers" then
			self:watchPiers(child)
		end
	end))
end

function Controller:watchWorld()
	local world = self.world
	for _, child in ipairs(world:GetChildren()) do
		if child.Name == "Ocean" then
			self:watchOcean(child)
		end
	end
	table.insert(self.conns, world.ChildAdded:Connect(function(child)
		if child.Name == "Ocean" then
			self:watchOcean(child)
		end
	end))
	-- the switch: every pier looks again
	local ocean = ReplicatedStorage:FindFirstChild("Ocean")
	if ocean then
		table.insert(self.conns, ocean:GetAttributeChangedSignal("AquariumStyle"):Connect(function()
			for pier in pairs(self.watched) do
				self:schedule(pier)
			end
		end))
	end
end

function Controller:emitBurst(tank, count)
	local b = tank.burst
	if not b or not tank.visible or self.dead then
		return
	end
	local n = math.max(2, math.floor(count * self.quality + 0.5))
	b.em:Emit(n)
	self.burstsFired += 1
end

function Controller:arrival(tank, ex)
	if self.tanks[tank.pier] ~= tank or not TankBubbles.arrivalFresh(ex) then
		return
	end
	if tank.lastArrival == ex:GetAttribute("Arrival") then
		return
	end
	tank.lastArrival = ex:GetAttribute("Arrival")
	self:emitBurst(tank, ARRIVAL_COUNT)
	task.delay(0.7, function()
		if self.tanks[tank.pier] == tank then
			self:emitBurst(tank, ARRIVAL_COUNT * 0.5)
		end
	end)
end

-- culling and quality
function Controller:cull(camPos)
	self.quality = qualityFactor()
	for _, tank in pairs(self.tanks) do
		local d = boxDistance(tank.g.water, camPos)
		local visible = d <= CULL_DISTANCE
		local mul = visible and self.quality * (d <= NEAR_DISTANCE and 1 or 0.6) or 0
		tank.distance = d
		if visible ~= tank.visible or mul ~= tank.rateMul then
			tank.visible, tank.rateMul = visible, mul
			for _, s in ipairs(tank.streams) do
				s.em.Rate = s.base * mul
				s.em.Enabled = visible
			end
		end
		local sh = tank.shimmer
		if sh then
			local on = visible and self.quality >= 0.7 and boxDistance(sh.box, camPos) <= SHIMMER_DISTANCE
			if on ~= sh.on then
				sh.on = on
				sh.surface.Enabled = on
				for _, p in ipairs(sh.patches) do
					p.light.Enabled = on
				end
			end
		end
	end
end

function Controller:animate(t)
	for _, tank in pairs(self.tanks) do
		if tank.visible then
			for _, s in ipairs(tank.streams) do
				s.em.Acceleration = s.axis * (SWAY * math.sin(s.omega * t + s.phase))
			end
			local sh = tank.shimmer
			if sh and sh.on then
				sh.surface.Brightness = 0.35 * (0.75 + 0.15 * math.sin(1.3 * t) + 0.1 * math.sin(3.1 * t + 1))
				for _, p in ipairs(sh.patches) do
					local ph = p.k * math.pi
					p.att.Position = Vector3.new(sh.halfX * math.sin(0.61 * t + ph * 0.7), sh.y, sh.halfZ * math.sin(0.23 * t + ph))
					p.light.Brightness = 0.5 + 0.15 * math.sin(2.3 * t + ph)
				end
			end
		end
	end
end

function Controller:step(dt, camPos)
	if self.dead then
		return
	end
	self.clock += dt
	self.slowT += dt
	if self.slowT >= SLOW_TICK then
		self.slowT = 0
		self:cull(camPos)
	end
	self.fastT += dt
	if self.fastT >= FAST_TICK then
		local elapsed = self.fastT
		self.fastT = 0
		self:animate(self.clock)
		for _, tank in pairs(self.tanks) do
			if tank.burst and tank.visible and self.quality >= 0.4 then
				tank.nextBurst -= elapsed
				if tank.nextBurst <= 0 then
					tank.nextBurst = BURST_EVERY[1] + math.random() * (BURST_EVERY[2] - BURST_EVERY[1])
					self:emitBurst(tank, BURST_COUNT)
				end
			end
		end
	end
end

-- what is built (the Edit-mode check reads this)
function Controller:report()
	local out = {}
	for pier, tank in pairs(self.tanks) do
		local r = {
			pier = pier.Name,
			lot = tank.lot,
			water = tank.g.water,
			tunnel = tank.g.tunnel,
			walk = tank.g.walk,
			hatch = tank.g.hatch,
			surfaceY = tank.g.surfaceY,
			bedY = tank.g.bedY,
			source = tank.g.source,
			visible = tank.visible,
			distance = tank.distance,
			streams = {},
			shimmer = tank.shimmer and tank.shimmer.on or false,
		}
		for _, s in ipairs(tank.streams) do
			table.insert(r.streams, {
				kind = s.kind,
				source = s.source,
				host = s.host,
				em = s.em,
				base = s.base,
				rate = s.em.Rate,
				enabled = s.em.Enabled,
				life = s.life,
				topY = s.topY,
				spread = s.spread,
				speed = STREAM_SPEED[2],
				sway = SWAY,
				swayOmega = s.omega,
				swayAxis = s.axis,
			})
		end
		if tank.burst then
			r.burst = { host = tank.burst.host, em = tank.burst.em, life = tank.burst.life, topY = tank.burst.topY, spread = tank.burst.spread, speed = tank.burst.speed[2] }
		end
		table.insert(out, r)
	end
	table.sort(out, function(a, b)
		return (a.lot or 0) < (b.lot or 0)
	end)
	return out
end

function Controller:destroy()
	self.dead = true
	for _, c in ipairs(self.conns) do
		c:Disconnect()
	end
	self.conns = {}
	for pier in pairs(self.watched) do
		self:unwatch(pier)
	end
	for pier in pairs(self.tanks) do
		self:clearTank(pier)
	end
	if not self.opts.root and self.root then
		self.root:Destroy()
	end
	self.root = nil
end

----------------------------------------------------------------------------------------
-- the game's entry point (the LocalScript OceanTankBubbles)
----------------------------------------------------------------------------------------
local running = nil

function TankBubbles.start()
	if running then
		return running
	end
	local Config = nil
	local ocean = ReplicatedStorage:WaitForChild("Ocean", 60)
	local cfg = ocean and ocean:WaitForChild("Config", 60)
	if cfg then
		local ok, mod = pcall(require, cfg)
		Config = ok and mod or nil
	end
	local self = TankBubbles.new({ Config = Config })
	running = self
	self:watchWorld()
	table.insert(self.conns, RunService.Heartbeat:Connect(function(dt)
		local cam = Workspace.CurrentCamera
		if cam then
			self:step(dt, cam.CFrame.Position)
		end
	end))
	return self
end

TankBubbles.readGeometry = readGeometry
TankBubbles.isGlass = isGlass
TankBubbles.constants = {
	CULL_DISTANCE = CULL_DISTANCE,
	NEAR_DISTANCE = NEAR_DISTANCE,
	SHIMMER_DISTANCE = SHIMMER_DISTANCE,
	SURFACE_GAP = SURFACE_GAP,
	TUNNEL_GAP = TUNNEL_GAP,
	CLEAR = CLEAR,
	SPOT_RATES = SPOT_RATES,
	CURTAIN_RATE = CURTAIN_RATE,
	STREAM_SPEED = STREAM_SPEED,
	SWAY = SWAY,
	SWAY_PERIOD = SWAY_PERIOD,
	SPOT_SPREAD = SPOT_SPREAD,
	CURTAIN_SPREAD = CURTAIN_SPREAD,
	BURST_COUNT = BURST_COUNT,
	ARRIVAL_COUNT = ARRIVAL_COUNT,
}

return TankBubbles
