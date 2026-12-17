--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanMirror.Mirror (client). Phase 22, decision 5: VISIBLE NEIGHBOURS.
-- Every client shows the OTHER players on their own lots: the barbell going up while they charge,
-- the slam + splash on release, their cube breaching when their catch comes up, the catch held
-- overhead and then lobbed into their aquarium / let go / carried, and their avatar hanging and
-- doing pull-ups on their own rig at their rep pace.
--
-- Why they looked AFK: the local player's own show is client-only. DockShow / TrainShow anchor the
-- HumanoidRootPart ON THE OWNER'S CLIENT (an anchored root sends no physics updates, so the
-- others keep the last replicated position: standing at the bar or on the gym pad), disable the
-- Animate script and stop every track (the stop replicates, so the others see the bare rest pose),
-- and write Motor6D.Transform every frame (Transform never replicates). The barbell, weights, pads,
-- splashes and the cube are moved / created locally too (local changes never replicate). So the
-- other clients saw a motionless avatar beside a motionless barbell.
--
-- How this works: the server publishes the activity as replicated player attributes (Act, ActAt,
-- LiftSeq, SlamAt, SlamDepth, CatchAt, GymRep, GymLevel, SlamLevel; see work/server22/PAYLOADS.md,
-- section 6). For each OTHER player this module rebuilds the show from those attributes alone,
-- purely client-side and on that player's own lot (Lots.of(player)) and character:
--   * the pose is procedural (OceanMirror.Body: DockShow's lift math and TrainShow's hang math),
--     written to Motor6D.Transform on RunService.Stepped, which runs after the Animator has
--     written this frame's (replicated) animation: the pose wins every frame, no animation asset;
--   * the root is placed where the owner's own client keeps it (the feet marker of his lot for a
--     lift, under his pull-up bar for the gym), on Stepped and again just before rendering, since
--     the replicated root stays where it was when the owner anchored it;
--   * the bar, weights, pads and rack of HIS lot are moved locally (PivotTo) and put back exactly;
--   * splashes, the chain lines and the cube are local parts under Workspace.OceanMirrorFx.
-- Never: the local player (character, lot, DockShow / TrainShow), a camera, a reveal shot, a sound
-- louder than ambient. Distance-culled (nothing is posed or moved when the lot is far from the
-- camera, e.g. during the local player's own dive). Cleaned up on leave / respawn / rebuild.
--
-- API (OceanMirror LocalScript):  local m = Mirror.new(deps); m:start()   m:stop()
-- Test seams: Mirror.new(deps) with deps.clock, deps.serverNow, deps.cameraPos, deps.fxParent,
-- deps.quiet; m:track(subject, character, lot) / m:untrack(subject); m:step(dt); m:render().

local Mirror = {}
Mirror.__index = Mirror

local IDENT = CFrame.new()
local UP = Vector3.new(0, 1, 0)
local SIDES = { "L", "R" }
local SIGN = { L = -1, R = 1 }

local RANGE_ON = 230 -- studs from the camera to the lot's bar: show inside this
local RANGE_OFF = 260 -- and stop beyond this
local SOUND_RANGE = 110 -- quiet positional sounds only this close
local SOUND_K = 0.32 -- neighbour sounds at a third of the owner's own volume
local HIT_STOP = 0.05
local REST_SLACK = 0
local PARK_DEPTH = 14
local REVEAL_SECONDS = 9.92
local CUBE_EDGE = 3.2
local CARRY_EDGE = 2.2

local WHITE = Color3.fromRGB(255, 255, 255)
local AQUA = Color3.fromRGB(120, 226, 240)
local FOAM = Color3.fromRGB(228, 250, 255)
local HOT = Color3.fromRGB(255, 234, 176)
local ORANGE = Color3.fromRGB(255, 140, 40)
local DUST = Color3.fromRGB(236, 222, 196)
local CHALK = Color3.fromRGB(250, 247, 238)
local GLASS = Color3.fromRGB(120, 214, 245)
local SHADE = Color3.fromRGB(18, 38, 66)
local CHAINC = Color3.fromRGB(70, 74, 82)

local ATTRS = { "Act", "ActAt", "LiftSeq", "SlamAt", "SlamDepth", "CatchAt", "GymRep", "GymLevel", "SlamLevel" }
Mirror.ATTRS = ATTRS

----------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------
local Body -- set by Mirror.new (deps.Body)

local function clamp01(x)
	return math.clamp(x, 0, 1)
end
local function lerp(a, b, t)
	return a + (b - a) * t
end
local function smooth(t)
	t = clamp01(t)
	return t * t * (3 - 2 * t)
end
local function easeInQuad(t)
	t = clamp01(t)
	return t * t
end
local function easeOutQuad(t)
	t = clamp01(t)
	return 1 - (1 - t) * (1 - t)
end
local function easeOutCubic(t)
	t = clamp01(t)
	local u = 1 - t
	return 1 - u * u * u
end
local function easeInOutCubic(t)
	t = clamp01(t)
	if t < 0.5 then
		return 4 * t * t * t
	end
	local u = -2 * t + 2
	return 1 - u * u * u / 2
end
local function damped(t, k, w)
	return math.exp(-k * t) * (math.cos(w * t) + (k / w) * math.sin(w * t))
end

-- (AQUAQA24) THE GLASS AQUARIUM'S LOB (Config.layout.hatch.frontZ / clearY: the room stands ON the
-- plot, its hatch in the lid). A cube thrown from p0 to p1 rises until its whole tumbling extent
-- (rot(u), edge(u): the box the turning cube fills) clears the room's top front edge and its lid,
-- sampled along the flight; only inside the hatch's opening may it go down. pos(u) =
-- p0:Lerp(p1, ease(u)) + bump * arc(u). From beside, behind or inside the room, where no arc can
-- clear it, it goes out (out of the tunnel's mouth, else to the nearest side), up and then across:
-- returns nil, over(u) (the position), the length of that path. Else returns the bump to use.
-- (AQUAQA24 follow-up) A start more than the room's half width sideways from its centre line (a
-- neighbour's plot, between two plots) always goes up first: the rise is above every room before
-- it crosses. The step out is taken from whichever room (own or a neighbour's, lotOffsets) the
-- start is at, sized for edge0 (the cube's edge at the start: a carried cube is hand-sized), and
-- the last value returned is the share of the path until the top of the rise (a caller keeps a
-- carried cube hand-sized until then).
local function glassLob(hatch, glass, p0, p1, bump, arc, ease, rot, edge, edge0, offsets)
	local lidY, frontZ, clearY = hatch.center.Y, hatch.frontZ, hatch.clearY
	local hx, hz, hr = hatch.center.X, hatch.center.Z, tonumber(hatch.radius) or 2.5
	local water = type(glass) == "table" and glass.water or nil
	local halfX = (water and water.size.X * 0.5 or 15.4) + 0.4
	local backZ = (water and water.center.Z + water.size.Z * 0.5 or 44.6) + 0.4
	local tun = type(glass) == "table" and glass.tunnel or nil
	local tunHalf = tun and tun.size.X * 0.5 or 4
	local tunEnd = tun and tun.center.Z + tun.size.Z * 0.5 or 41.4
	local tunLo = tun and tun.center.Y - tun.size.Y * 0.5 or 0.5
	local tunHi = tun and tun.center.Y + tun.size.Y * 0.5 or 10.6
	local function ext(u)
		local cf, h = rot(u), edge(u) * 0.5
		local a, b, c = cf.RightVector, cf.UpVector, cf.LookVector
		return h * (math.abs(a.X) + math.abs(b.X) + math.abs(c.X)),
			h * (math.abs(a.Y) + math.abs(b.Y) + math.abs(c.Y)),
			h * (math.abs(a.Z) + math.abs(b.Z) + math.abs(c.Z))
	end
	local best = bump
	if math.abs(p0.X - hx) > halfX + 0.2 then
		best = nil -- sideways (beside the room, a neighbour's plot): never a plain arc
	end
	for i = 0, best and 64 or -1 do
		local u = i / 64
		local base = p0:Lerp(p1, ease(u))
		local ex, ey, ez = ext(u)
		local overRoom = base.Z + ez > frontZ - 0.3 and base.Z - ez < backZ + 0.3 and math.abs(base.X - hx) - ex < halfX + 0.3
		local inHole = base.Y - ey > lidY - 1 and math.max(math.abs(base.X - hx) + ex, math.abs(base.Z - hz) + ez) <= hr
		if overRoom and not inHole then
			local req = (math.abs(base.Z - frontZ) <= ez + 0.5) and clearY + 0.15 or lidY + 0.45
			local need = req + ey - base.Y
			if need > 0 then
				local a = arc(u)
				if a < 0.03 then
					best = nil
					break
				end
				best = math.max(best, need / a)
			end
		end
	end
	if best and best <= 40 then
		return best, nil, 0
	end
	local e0 = edge(0) * 0.87
	local es = (tonumber(edge0) or edge(0)) * 0.87 -- the cube at the start
	local pts = { p0 }
	local p = p0
	-- the room the start is at: its own, or a neighbour's (the same room on every lot)
	local cx = hx
	if type(offsets) == "table" then
		for _, oa in pairs(offsets) do
			for _, ob in pairs(offsets) do
				if type(oa) == "number" and type(ob) == "number" then
					local c = hx + oa - ob
					if math.abs(p0.X - c) < math.abs(p0.X - cx) then
						cx = c
					end
				end
			end
		end
	end
	local dx = p.X - cx
	if math.abs(dx) < halfX + es + 0.3 and p.Z > frontZ - es - 0.3 and p.Z < backZ + es + 0.3 and p.Y - es < clearY then
		local q
		if math.abs(dx) < tunHalf and p.Z > frontZ and p.Z < tunEnd and p.Y < tunHi then
			-- in the tunnel: along its middle and out of its mouth
			q = Vector3.new(cx, math.clamp(p.Y, tunLo + 1.8, tunHi - 2.2), frontZ - es - 0.8)
		else
			local outL, outR = cx - halfX - es - 0.8, cx + halfX + es + 0.8
			local outF, outB = frontZ - es - 0.8, backZ + es + 0.8
			local opts = {
				{ math.abs(p.X - outL), Vector3.new(outL, p.Y, p.Z) },
				{ math.abs(outR - p.X), Vector3.new(outR, p.Y, p.Z) },
				{ math.abs(p.Z - outF), Vector3.new(p.X, p.Y, outF) },
				{ math.abs(outB - p.Z), Vector3.new(p.X, p.Y, outB) },
			}
			table.sort(opts, function(m, n)
				return m[1] < n[1]
			end)
			q = opts[1][2]
		end
		pts[#pts + 1] = q
		p = q
	end
	local liftY = math.max(clearY, p1.Y) + e0 + 0.6
	if p.Y < liftY then
		pts[#pts + 1] = Vector3.new(p.X, liftY, p.Z)
	end
	local top = #pts
	pts[#pts + 1] = Vector3.new(p1.X, math.max(liftY, p.Y), p1.Z)
	pts[#pts + 1] = p1
	local lens, total = {}, 0
	for i = 2, #pts do
		lens[i] = (pts[i] - pts[i - 1]).Magnitude
		total = total + lens[i]
	end
	-- (the share of the path until the top of the rise, for a caller that keeps the cube small)
	local exitEu = 0
	for i = 2, top do
		exitEu = exitEu + lens[i]
	end
	exitEu = total > 0 and exitEu / total or 0
	return nil, function(u)
		local d = math.clamp(ease(u), 0, 1) * total
		for i = 2, #pts do
			if d <= lens[i] or i == #pts then
				return pts[i - 1]:Lerp(pts[i], lens[i] > 1e-3 and math.clamp(d / lens[i], 0, 1) or 1)
			end
			d = d - lens[i]
		end
		return p1
	end, total, exitEu
end

local function boxOf(inst)
	if not inst then
		return nil, nil
	end
	if inst:IsA("BasePart") then
		return inst.CFrame, inst.Size
	end
	if inst:IsA("Model") then
		local ok, cf, size = pcall(inst.GetBoundingBox, inst)
		if ok then
			return cf, size
		end
	end
	return nil, nil
end

local function extentAlong(cf, size, dir)
	return math.abs(cf.RightVector:Dot(dir)) * size.X + math.abs(cf.UpVector:Dot(dir)) * size.Y + math.abs(cf.LookVector:Dot(dir)) * size.Z
end

local function mainAxis(cf, dir)
	local x = math.abs(cf.RightVector:Dot(dir))
	local y = math.abs(cf.UpVector:Dot(dir))
	local z = math.abs(cf.LookVector:Dot(dir))
	if x >= y and x >= z then
		return "X"
	elseif y >= z then
		return "Y"
	end
	return "Z"
end

local function axisLength(size, axis)
	if axis == "X" then
		return size.X
	elseif axis == "Y" then
		return size.Y
	end
	return size.Z
end

local function scaledSize(size, axis, along, across)
	if axis == "X" then
		return Vector3.new(size.X * along, size.Y * across, size.Z * across)
	elseif axis == "Y" then
		return Vector3.new(size.X * across, size.Y * along, size.Z * across)
	end
	return Vector3.new(size.X * across, size.Y * across, size.Z * along)
end

local function isPV(inst)
	return inst ~= nil and inst:IsA("PVInstance")
end

----------------------------------------------------------------------------------------
-- construction
----------------------------------------------------------------------------------------
-- deps = { Body, Config, Lots, MyLot, CatchMath?, Sfx?, OceanDive?, revealSeconds?, localPlayer?,
--          clock?, serverNow?, cameraPos?, fxParent?, quiet? }
function Mirror.new(deps)
	local self = setmetatable({}, Mirror)
	self.deps = deps
	Body = deps.Body
	self.Config = deps.Config
	self.Lots = deps.Lots
	self.MyLot = deps.MyLot
	self.CatchMath = deps.CatchMath
	self.Sfx = deps.Sfx
	self.OceanDive = deps.OceanDive
	self.revealSeconds = tonumber(deps.revealSeconds) or REVEAL_SECONDS
	self.localPlayer = deps.localPlayer
	self.clock = deps.clock or os.clock
	self.serverNow = deps.serverNow or function()
		return workspace:GetServerTimeNow()
	end
	self.cameraPos = deps.cameraPos or function()
		local cam = workspace.CurrentCamera
		return cam and cam.CFrame.Position or nil
	end
	self.fxParent = deps.fxParent
	self.quiet = deps.quiet == true
	self.sessions = {} -- [subject] = session
	self.conns = {}
	self.errors = 0
	self.warnAt = 0
	local tuning = self.Config.tuning or {}
	self.timing = tuning.timing or {}
	local training = tuning.training
	self.interval = type(training) == "table" and tonumber(training.interval) or 0.6
	return self
end

function Mirror:warn(where, err)
	local now = os.clock()
	if now - self.warnAt > 5 then
		self.warnAt = now
		warn("[OceanMirror] " .. where .. ": " .. tostring(err))
	end
end

function Mirror:fxFolder()
	local f = self.fx
	if f and f.Parent then
		return f
	end
	local parent = self.fxParent or workspace
	f = parent:FindFirstChild("OceanMirrorFx")
	if not f then
		f = Instance.new("Folder")
		f.Name = "OceanMirrorFx"
		f.Parent = parent
	end
	self.fx = f
	return f
end

local function newPart(parent, name, size, cf, color, material, transparency)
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
	p.Color = color or WHITE
	p.Transparency = transparency or 0
	p.Size = size
	p.CFrame = cf
	p.Parent = parent
	return p
end

----------------------------------------------------------------------------------------
-- a lot's equipment (read from the server-built pier; every rest value cached)
----------------------------------------------------------------------------------------
local function readScene(pier, layout)
	local station = pier and pier:FindFirstChild("Station")
	local barModel = station and station:FindFirstChild("Bar")
	if not barModel or not barModel:IsA("Model") or not barModel:FindFirstChild("Shaft") then
		return nil
	end
	local rest = barModel:GetPivot()
	local restFrame = CFrame.new(rest.Position)
	local sc = {
		station = station,
		bar = barModel,
		rev = barModel:GetAttribute("Rev"),
		rest = rest,
		restFrame = restFrame,
		restRot = rest - rest.Position,
		spinK = (barModel:GetAttribute("Real") == true) and 0.1 or 1,
		chainLocal = {},
		pads = {},
		padX = {},
		weights = {},
		rackBits = {},
		dirty = false,
	}
	local plateR = 0
	local center = layout.feetMarker
	for _, side in ipairs(SIDES) do
		local sign = SIGN[side]
		local sleeve = barModel:FindFirstChild("Sleeve" .. side)
		local att = sleeve and sleeve:FindFirstChild("Chain")
		if att and att:IsA("Attachment") then
			sc.chainLocal[side] = restFrame:PointToObjectSpace(att.WorldPosition)
		else
			sc.chainLocal[side] = Vector3.new(sign * ((layout.barHalfSleeve or 5) + 0.9), -0.3, -0.3)
		end
		local plate = barModel:FindFirstChild("Plate" .. side)
		local pcf, psize = boxOf(plate)
		if pcf then
			plateR = math.max(plateR, math.max(extentAlong(pcf, psize, UP), extentAlong(pcf, psize, Vector3.new(0, 0, 1))) * 0.5)
		end
		sc.padX[side] = center.X + sign * (layout.padX or 5)
		local pad = station:FindFirstChild("Pad" .. side)
		if pad then
			local rec = { cap = nil, springs = {}, topY = nil }
			local cap = pad:FindFirstChild("Cap")
			if isPV(cap) then
				rec.cap = { inst = cap, rest = cap:GetPivot() }
				local cf, size = boxOf(cap)
				if cf then
					rec.topY = cf.Position.Y + extentAlong(cf, size, UP) * 0.5
					sc.padX[side] = cf.Position.X
				end
			end
			local spring = pad:FindFirstChild("Spring")
			if spring and spring:IsA("BasePart") then
				local axis = mainAxis(spring.CFrame, UP)
				local height = axisLength(spring.Size, axis)
				if height > 0.05 then
					table.insert(rec.springs, { mode = "scale", part = spring, cf = spring.CFrame, size = spring.Size, axis = axis, height = height })
				end
			elseif spring then
				local parts = {}
				local lo, hi = math.huge, -math.huge
				for _, d in ipairs(spring:GetDescendants()) do
					if d:IsA("BasePart") then
						table.insert(parts, d)
						lo = math.min(lo, d.Position.Y)
						hi = math.max(hi, d.Position.Y)
					end
				end
				for _, d in ipairs(parts) do
					local frac = 1
					if hi - lo > 0.01 then
						frac = 0.25 + 0.75 * (d.Position.Y - lo) / (hi - lo)
					end
					table.insert(rec.springs, { mode = "shift", part = d, cf = d.CFrame, size = d.Size, frac = frac })
				end
			end
			sc.pads[side] = rec
		end
		local weight = station:FindFirstChild("Weight" .. side)
		if weight and weight:IsA("Model") then
			local wrest = weight:GetPivot()
			local wrec = { model = weight, rest = wrest, restRot = wrest - wrest.Position, half = (layout.weightSize and layout.weightSize.Y or 1.6) * 0.5 }
			wrec.topLocal = Vector3.new(0, wrec.half, 0)
			local cf, size = boxOf(weight)
			if cf then
				wrec.half = math.clamp(extentAlong(cf, size, UP) * 0.5, 0.3, 3)
				wrec.topLocal = Vector3.new(0, wrec.half, 0)
			end
			local core = weight.PrimaryPart or weight:FindFirstChild("Core")
			local top = core and core:FindFirstChild("ChainTop")
			if top and top:IsA("Attachment") then
				wrec.topLocal = wrest:PointToObjectSpace(top.WorldPosition)
			end
			sc.weights[side] = wrec
		end
	end
	if plateR < 0.5 or plateR > 3.2 then
		plateR = layout.plateRadius or 1.4
	end
	for _, child in ipairs(station:GetChildren()) do
		if child:IsA("BasePart") then
			local name = child.Name
			local head = string.sub(name, 1, 5)
			if #name > 5 and (head == "RackL" or head == "RackR") then
				table.insert(sc.rackBits, { part = child, rest = child.CFrame })
			end
		end
	end
	local G = {}
	G.barX = rest.Position.X
	G.restY = rest.Position.Y
	G.barZ = rest.Position.Z
	local padTop, n = 0, 0
	for _, side in ipairs(SIDES) do
		local pad = sc.pads[side]
		if pad and pad.topY then
			padTop = padTop + pad.topY
			n = n + 1
		end
	end
	G.padTop = (n > 0) and (padTop / n) or layout.padTopY
	if math.abs(G.padTop - layout.padTopY) > 0.6 then
		G.padTop = layout.padTopY
	end
	G.contactY = math.min(G.padTop + plateR, G.restY - 0.25)
	G.lowY = G.contactY - (layout.padCompress or 0.45)
	G.topY = layout.barOverheadY - 0.7
	G.topZ = layout.feetMarker.Z - 0.15
	sc.G = G
	return sc
end
Mirror._readScene = readScene

local function sceneAlive(sc)
	return sc ~= nil and sc.bar.Parent ~= nil and sc.station.Parent ~= nil
end

local function applyPad(sc, side, c)
	local pad = sc.pads[side]
	if not pad then
		return
	end
	if pad.cap and pad.cap.inst.Parent then
		pad.cap.inst:PivotTo((c == 0) and pad.cap.rest or (pad.cap.rest + Vector3.new(0, -c, 0)))
	end
	for _, sp in ipairs(pad.springs) do
		if sp.part.Parent then
			if c == 0 then
				sp.part.Size = sp.size
				sp.part.CFrame = sp.cf
			elseif sp.mode == "scale" then
				local f = math.clamp((sp.height - c) / sp.height, 0.2, 1.6)
				sp.part.Size = scaledSize(sp.size, sp.axis, f, 1 + 0.3 * (1 - f))
				sp.part.CFrame = sp.cf + Vector3.new(0, -sp.height * (1 - f) * 0.5, 0)
			else
				sp.part.CFrame = sp.cf + Vector3.new(0, -c * sp.frac, 0)
			end
		end
	end
end

local function applyRack(sc, r)
	for _, bit in ipairs(sc.rackBits) do
		if bit.part.Parent then
			bit.part.CFrame = (r == 0) and bit.rest or (bit.rest + Vector3.new(0, 0, 0.95 * r))
		end
	end
end

-- everything of the lot back to its exact rest
local function restoreScene(sc)
	if not sc or not sc.dirty then
		return
	end
	sc.dirty = false
	pcall(function()
		if sc.bar.Parent then
			sc.bar:PivotTo(sc.rest)
		end
		for _, side in ipairs(SIDES) do
			applyPad(sc, side, 0)
			local w = sc.weights[side]
			if w and w.model.Parent then
				w.model:PivotTo(w.rest)
			end
		end
		applyRack(sc, 0)
	end)
	sc.padC = nil
	sc.rackR = nil
end

----------------------------------------------------------------------------------------
-- fx (all local parts, short-lived)
----------------------------------------------------------------------------------------
local EMITTERS = {
	spark = {
		Color = ColorSequence.new(HOT, ORANGE),
		Size = NumberSequence.new(0.4, 0),
		Transparency = NumberSequence.new(0, 0.7),
		Lifetime = NumberRange.new(0.2, 0.45),
		Speed = NumberRange.new(14, 28),
		SpreadAngle = Vector2.new(75, 75),
		Acceleration = Vector3.new(0, -70, 0),
		Drag = 1.5,
		LightEmission = 1,
	},
	drops = {
		Color = ColorSequence.new(WHITE, AQUA),
		Size = NumberSequence.new(0.5, 0.12),
		Transparency = NumberSequence.new(0.05, 0.8),
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new(18, 34),
		SpreadAngle = Vector2.new(22, 22),
		Acceleration = Vector3.new(0, -75, 0),
		Drag = 0.5,
		LightEmission = 0.3,
	},
	chalk = {
		Color = ColorSequence.new(CHALK),
		Size = NumberSequence.new(0.25, 0.9),
		Transparency = NumberSequence.new(0.35, 1),
		Lifetime = NumberRange.new(0.3, 0.55),
		Speed = NumberRange.new(2, 6),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, -5, 0),
		Drag = 3,
		LightEmission = 0.1,
	},
	dust = {
		Color = ColorSequence.new(DUST),
		Size = NumberSequence.new(0.6, 2.0),
		Transparency = NumberSequence.new(0.5, 1),
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(4, 9),
		SpreadAngle = Vector2.new(88, 88),
		Acceleration = Vector3.new(0, 2, 0),
		Drag = 3,
		LightEmission = 0,
	},
}

function Mirror:emit(s, kind, pos, count)
	local em = s.em
	local rec = em[kind]
	if not rec or not rec.host.Parent then
		local props = EMITTERS[kind]
		if not props then
			return
		end
		local host = newPart(self:fxFolder(), "MirrorEmitter", Vector3.new(0.2, 0.2, 0.2), CFrame.new(pos), WHITE, nil, 1)
		local e = Instance.new("ParticleEmitter")
		e.Enabled = false
		e.Rate = 0
		for prop, value in pairs(props) do
			e[prop] = value
		end
		e.Parent = host
		rec = { host = host, e = e }
		em[kind] = rec
	end
	rec.host.CFrame = CFrame.new(pos)
	rec.e:Emit(math.max(1, math.floor(count)))
end

-- animate(s, dur, fn(k, elapsed), done?, delay?) on the session's clock
function Mirror:animate(s, dur, fn, done, delay)
	table.insert(s.anims, { t0 = self.clock() + (delay or 0), dur = math.max(dur, 0.001), fn = fn, done = done })
end

local function stepAnims(s, now)
	local list = s.anims
	for i = #list, 1, -1 do
		local a = list[i]
		if a and now >= a.t0 then
			local k = math.min(1, (now - a.t0) / a.dur)
			local ok = pcall(a.fn, k, now - a.t0)
			if k >= 1 or not ok then
				local idx = table.find(list, a)
				if idx then
					table.remove(list, idx)
				end
				if a.done then
					pcall(a.done)
				end
			end
		end
	end
end

function Mirror:transient(s, part)
	s.parts[part] = true
	return part
end

local function discard(s, part)
	s.parts[part] = nil
	part:Destroy()
end

local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)

function Mirror:ringFx(s, pos, d0, d1, dur, color, alpha0, delay, thickness)
	local th = thickness or 0.1
	local p = self:transient(s, newPart(self:fxFolder(), "MirrorRing", Vector3.new(th, d0, d0), CFrame.new(pos) * UPRIGHT, color, Enum.Material.Neon, 1))
	p.Shape = Enum.PartType.Cylinder
	self:animate(s, dur, function(k)
		local d = lerp(d0, d1, easeOutCubic(k))
		p.Size = Vector3.new(th, d, d)
		p.Transparency = lerp(alpha0, 1, k * k)
	end, function()
		discard(s, p)
	end, delay)
end

function Mirror:columnFx(s, pos, dia, height, dur, color, alpha0, delay)
	local p = self:transient(s, newPart(self:fxFolder(), "MirrorSplash", Vector3.new(0.1, dia, dia), CFrame.new(pos) * UPRIGHT, color, Enum.Material.SmoothPlastic, 1))
	p.Shape = Enum.PartType.Cylinder
	self:animate(s, dur, function(k)
		local up = easeOutCubic(k / 0.3)
		local fall = easeInQuad((k - 0.35) / 0.65)
		local h = math.max(0.1, height * up * (1 - 0.8 * fall))
		local d = dia * (0.7 + 0.3 * up) * (1 - 0.5 * fall)
		p.Size = Vector3.new(h, d, d)
		p.CFrame = CFrame.new(pos.X, pos.Y + h * 0.5, pos.Z) * UPRIGHT
		p.Transparency = lerp(alpha0, 1, fall)
	end, function()
		discard(s, p)
	end, delay)
end

function Mirror:splashFx(s, x, z, scale)
	local wy = s.layout.waterY
	local pos = Vector3.new(x, wy, z)
	self:columnFx(s, pos, 1.5 * scale, 5.5 * scale, 0.55, AQUA, 0.35, 0)
	self:columnFx(s, pos, 0.8 * scale, 7.5 * scale, 0.45, FOAM, 0.1, 0)
	self:ringFx(s, Vector3.new(x, wy + 0.06, z), 1.5 * scale, 8 * scale, 0.6, FOAM, 0.25, 0, 0.08)
	self:emit(s, "drops", Vector3.new(x, wy + 0.1, z), 14)
end

function Mirror:sound(s, name, pos, volume, pitch)
	if self.quiet or not self.Sfx then
		return
	end
	local eye = self.cameraPos()
	if not eye or (eye - pos).Magnitude > SOUND_RANGE then
		return
	end
	pcall(self.Sfx.play, name, { at = pos, volume = (volume or 1) * SOUND_K, pitch = pitch })
end

----------------------------------------------------------------------------------------
-- the cube (a generic water cube with a dark silhouette: no species is broadcast)
----------------------------------------------------------------------------------------
function Mirror:newCube(s)
	local m = Instance.new("Model")
	m.Name = "MirrorCube"
	local glass = newPart(m, "Water", Vector3.new(CUBE_EDGE, CUBE_EDGE, CUBE_EDGE), IDENT, GLASS, Enum.Material.Glass, 0.45)
	local shade = newPart(m, "Silhouette", Vector3.new(1, 1, 1), IDENT, SHADE, Enum.Material.SmoothPlastic, 0.2)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = shade
	m.PrimaryPart = glass
	m.Parent = self:fxFolder()
	s.parts[m] = true
	return { model = m, glass = glass, shade = shade, edge = CUBE_EDGE, cf = IDENT, t0 = self.clock(), alpha = 0 }
end

local function placeCube(cube, cf, edge, fade, now)
	cube.cf = cf
	cube.edge = edge
	local e = math.max(0.05, edge)
	if cube.glass.Size.X ~= e then
		cube.glass.Size = Vector3.new(e, e, e)
		cube.shade.Size = Vector3.new(e * 0.62, e * 0.26, e * 0.3)
	end
	cube.glass.CFrame = cf
	local t = now - cube.t0
	cube.shade.CFrame = cf * CFrame.Angles(0, math.sin(t * 1.3) * 0.5, math.sin(t * 4.1) * 0.06)
	local a = clamp01(fade or 0)
	if a ~= cube.alpha then
		cube.alpha = a
		cube.glass.Transparency = lerp(0.45, 1, a)
		cube.shade.Transparency = lerp(0.2, 1, a)
	end
end

local function dropCube(s, cube)
	if cube and cube.model then
		s.parts[cube.model] = nil
		cube.model:Destroy()
	end
end

----------------------------------------------------------------------------------------
-- sessions
----------------------------------------------------------------------------------------
-- subject: a Player (or, in tests, any Instance carrying the same attributes)
function Mirror:track(subject, character, lot)
	if self.sessions[subject] then
		return self.sessions[subject]
	end
	if self.localPlayer and subject == self.localPlayer then
		return nil -- never the local player
	end
	local s = {
		subject = subject,
		char = character,
		lotOverride = lot,
		lot = nil,
		inited = false,
		last = {},
		anims = {},
		parts = {},
		em = {},
		near = false,
		lift = nil,
		gym = nil,
		carry = nil,
		rootCF = nil,
		exChangedAt = -math.huge,
		conns = {},
	}
	self.sessions[subject] = s
	return s
end

local function disconnectAll(list)
	for i = #list, 1, -1 do
		local c = list[i]
		list[i] = nil
		pcall(function()
			c:Disconnect()
		end)
	end
end

-- stop showing anything for this session (state kept unless `forget`)
function Mirror:quiet_(s)
	if s.rig then
		Body.release(s.rig)
	end
	s.rootCF = nil
	restoreScene(s.scene)
	for _, side in ipairs(SIDES) do
		local ch = s.chain and s.chain[side]
		if ch then
			ch.Transparency = 1
		end
	end
	if s.lift and s.lift.cube then
		dropCube(s, s.lift.cube)
		s.lift.cube = nil
	end
	if s.carry and s.carry.cube then
		dropCube(s, s.carry.cube)
		s.carry.cube = nil
	end
end

function Mirror:clearSession(s)
	pcall(function()
		self:quiet_(s)
	end)
	table.clear(s.anims)
	for part in pairs(s.parts) do
		pcall(function()
			part:Destroy()
		end)
	end
	table.clear(s.parts)
	for _, rec in pairs(s.em) do
		pcall(function()
			rec.host:Destroy()
		end)
	end
	table.clear(s.em)
	s.chain = nil
	s.lift = nil
	s.gym = nil
	s.carry = nil
	disconnectAll(s.conns)
end

function Mirror:untrack(subject)
	local s = self.sessions[subject]
	if not s then
		return
	end
	self.sessions[subject] = nil
	self:clearSession(s)
end

-- a new character (respawn): drop every show of the old one; nothing restarts until the next activity
function Mirror:setCharacter(subject, character)
	local s = self.sessions[subject]
	if not s then
		return
	end
	pcall(function()
		self:quiet_(s)
	end)
	table.clear(s.anims)
	s.lift = nil
	s.gym = nil
	s.carry = nil
	s.rig = nil
	s.char = character
end

----------------------------------------------------------------------------------------
-- timelines
----------------------------------------------------------------------------------------
function Mirror:toLocal(serverT)
	if type(serverT) ~= "number" then
		return nil
	end
	return serverT - self.serverNow() + self.clock()
end

-- seconds from the release to the owner's breach (his dive + reveal + reel-up), an estimate:
-- the server cannot know when his client shows the breach
function Mirror:diveSeconds(depth)
	depth = math.max(0, tonumber(depth) or 0)
	local descend = tonumber(self.timing.descend) or 1.75
	if self.OceanDive == nil and type(self.deps.loadDive) == "function" then
		-- the kit modules are loaded lazily (the Controller has required them long before a lift)
		local ok, dive, seconds = pcall(self.deps.loadDive)
		self.OceanDive = (ok and type(dive) == "table") and dive or false
		if ok and tonumber(seconds) then
			self.revealSeconds = tonumber(seconds)
		end
	end
	local Dive = self.OceanDive
	if Dive and type(Dive.ZoneAt) == "function" then
		local ok, zone = pcall(Dive.ZoneAt, depth)
		if ok and type(zone) == "number" then
			descend = math.clamp(1.2 + 0.75 * zone, descend, 10.5)
		end
	end
	return 0.35 + descend + self.revealSeconds + 1.2
end

local function attr(s, name)
	local ok, v = pcall(s.subject.GetAttribute, s.subject, name)
	return ok and v or nil
end

function Mirror:ensureRig(s)
	local r = s.rig
	if r and Body.alive(r) and r.char == s.char then
		return r
	end
	s.rig = nil
	if not s.char then
		return nil
	end
	r = Body.rig(s.char)
	if r and Body.alive(r) then
		s.rig = r
		return r
	end
	return nil
end

function Mirror:ensureScene(s)
	local sc = s.scene
	if sceneAlive(sc) then
		if sc.rev == sc.bar:GetAttribute("Rev") or sc.dirty then
			return sc
		end
	end
	if sc then
		restoreScene(sc)
	end
	s.scene = nil
	local pier = self.Lots.pier(s.lot)
	if not pier then
		return nil
	end
	sc = readScene(pier, s.layout)
	s.scene = sc
	return sc
end

-- The catch lands in the tank: PierBuilder.setExhibit adds a new model "Exhibit<slot>" to the lot's
-- Exhibits (dock, swap, replace). Nothing is added when the catch is let go / sold.
function Mirror:ensureWatch(s)
	local w = s.watch
	if w and w.Parent then
		return
	end
	disconnectAll(s.conns)
	s.watch = nil
	local pier = self.Lots.pier(s.lot)
	local ex = pier and pier:FindFirstChild("Exhibits")
	if not ex then
		return
	end
	s.watch = ex
	table.insert(s.conns, ex.ChildAdded:Connect(function(child)
		if string.match(child.Name, "^Exhibit%d+$") then
			s.exChangedAt = self.clock()
		end
	end))
end

-- the lift's bar path: over the rack up to waist height, then back over the shoulders
local function barPosAt(G, y, topY)
	local u = clamp01((y - G.restY) / math.max(0.1, topY - G.restY))
	return Vector3.new(G.barX, y, G.barZ + (G.topZ - G.barZ) * u * u)
end

-- start the lift show (charge, or straight into the slam)
function Mirror:startLift(s, chargeAt)
	if s.gym then
		s.gym = nil
		if s.rig then
			Body.release(s.rig)
		end
	end
	if s.carry then
		self:endCarry(s, "gone")
	end
	local L = s.lift
	if L and L.cube then
		dropCube(s, L.cube)
	end
	s.lift = {
		phase = "charge",
		chargeAt = chargeAt or self.clock(),
		y = nil, -- bar height last shown
		spin = 0,
		tilt = 0,
		add = Body.newPose(),
		standW = 0,
		w = {},
		chainOn = false,
	}
	return s.lift
end

function Mirror:onSlam(s, slamAtL, depth, catchAtL)
	local now = self.clock()
	local L = s.lift
	if not L or (L.phase ~= "charge" and L.phase ~= "slam") then
		L = self:startLift(s, now)
	end
	-- a release we hear about late (came into range, network): skip what is long over
	local t0 = now
	if slamAtL and now - slamAtL > 0.6 then
		t0 = slamAtL
	end
	L.phase = "slam"
	L.slamT0 = t0
	L.slamY0 = L.y
	L.depth = depth
	L.impacted = false
	L.splashed = false
	L.breachAt = t0 + self:diveSeconds(depth)
	if catchAtL and catchAtL > L.breachAt then
		L.breachAt = catchAtL
	end
	L.spin0 = L.spin or 0
end

-- the end of the lift: how = "carry" | "idle" | "cancel"
function Mirror:endLift(s, how)
	local L = s.lift
	if not L or L.ending then
		return
	end
	local now = self.clock()
	if L.phase == "charge" then
		how = "cancel"
	end
	L.ending = { how = how, t0 = now, decided = nil }
	if (how == "carry" or how == "idle") and not L.cube then
		-- the owner decided before our estimated breach: show a quick breach first
		L.breachAt = now
		L.quick = true
		L.ending.t0 = now + 0.75
	end
end

function Mirror:endCarry(s, how)
	local K = s.carry
	if not K or K.ending then
		return
	end
	K.ending = { how = how, t0 = self.clock() }
end

----------------------------------------------------------------------------------------
-- per frame: the lift
----------------------------------------------------------------------------------------
function Mirror:chainParts(s)
	if s.chain then
		return s.chain
	end
	local ch = {}
	for _, side in ipairs(SIDES) do
		local p = newPart(self:fxFolder(), "MirrorChain" .. side, Vector3.new(0.16, 0.16, 1), IDENT, CHAINC, Enum.Material.DiamondPlate, 1)
		s.parts[p] = true
		ch[side] = p
	end
	s.chain = ch
	return ch
end

function Mirror:stepLift(s, r, sc, now, dt)
	local L = s.lift
	local G = sc.G
	local lay = s.layout
	local T1 = tonumber(self.timing.impact) or 0.29
	local D = tonumber(self.timing.splash) or 0.28
	local base = Body.liftBase(r, lay.feetMarker, lay.deckTopY)
	if not L.topY then
		L.topY = Body.measureTop(r, base, G.restY, lay.barOverheadY)
	end
	local topY = L.topY
	local add = L.add
	Body.clearPose(add)
	local y, tilt, spin = G.restY, 0, L.spin or 0
	local rack = 0
	local padC = 0
	local grip = 1
	local wmode = "rest"
	local wpos = {}
	local cubeCF, cubeEdge, cubeFade = nil, CUBE_EDGE, 0
	local phase = L.phase

	-- catch up silently on what is long over (joined late, or the lot was out of range)
	if phase == "slam" and now - L.slamT0 > T1 + D + 1.0 then
		phase = "brace"
		L.phase = "brace"
		L.impacted, L.splashed = true, true
		L.impactT = L.slamT0 + T1
	end
	-- the breach takes over the brace when its time has come
	if (phase == "slam" or phase == "brace") and L.breachAt and now >= L.breachAt and (phase == "brace" or L.splashed) then
		L.breachY0 = L.y or G.contactY
		if now - L.breachAt > 1.5 and not L.quick then
			phase = "held"
			L.phase = "held"
			L.heldT0 = now
			L.breached = true
		else
			phase = "breach"
			L.phase = "breach"
			L.breachT0 = math.max(L.breachAt, now - 0.2)
			L.breached = false
		end
	end

	if phase == "charge" then
		-- the meter bounces (CatchMath.meterAt): the bar follows it, rack -> overhead
		local held = math.max(0, now - L.chargeAt)
		local a = 0
		if self.CatchMath and type(self.CatchMath.meterAt) == "function" then
			local ok, v = pcall(self.CatchMath.meterAt, held * 1000)
			a = ok and tonumber(v) or 0
		else
			a = clamp01(held / 1.2)
		end
		L.shown = (L.shown or 0) + (a - (L.shown or 0)) * math.min(1, dt * 28)
		local sh = L.shown
		local u = clamp01((sh - 0.1) / 0.9)
		local lift = smooth(u) * 0.55 + u * 0.45
		y = G.restY + (topY - G.restY) * lift
		tilt = math.sin(now * 6.5) * 0.016 * sh + math.sin(now * 29) * 0.006 * sh * sh
		spin = -0.55 * lift + math.sin(now * 5) * 0.03 * sh
		add.squat = 0.42 * math.sin(math.pi * clamp01(sh / 0.34))
		add.fold = 0.12 * math.sin(math.pi * clamp01(sh / 0.3)) - 0.10 * u * u
		add.lean = -0.04 * u * u
		add.head = 0.12 * u
		rack = (y > G.restY + 0.3) and 1 or 0
		-- blend in from the stand during the first beat
		L.standW = 1 - smooth(held / 0.25)
	elseif phase == "slam" then
		local t = now - L.slamT0
		local y0 = L.slamY0 or G.restY
		local peak = math.min(math.max(y0 + 0.3, G.restY + 1.5), topY + 0.4)
		if peak < y0 then
			peak = y0
		end
		local tUp = math.min(math.clamp(0.05 + (peak - y0) * 0.06, 0.05, 0.14), T1 * 0.5)
		rack = 1
		L.standW = 0
		if t < T1 then
			local p = 0
			if t < tUp then
				y = lerp(y0, peak, easeOutQuad(t / tUp))
			else
				p = (t - tUp) / (T1 - tUp)
				y = lerp(peak, G.contactY, p ^ 2.6)
			end
			spin = (L.spin0 or 0) - 2.4 * p * p
			local arch = clamp01(t / tUp) * (1 - p)
			add.fold = -0.16 * arch
			add.head = 0.12 * arch
		else
			local tau = t - T1
			if not L.impacted then
				L.impacted = true
				L.impactT = L.slamT0 + T1
				for _, side in ipairs(SIDES) do
					local pos = Vector3.new(sc.padX[side], G.padTop - 0.2, G.barZ)
					self:ringFx(s, pos, 2.2, 7.5, 0.26, HOT, 0.1, 0, 0.14)
					self:emit(s, "spark", pos + Vector3.new(0, 0.2, 0), 12)
					self:emit(s, "dust", pos, 8)
				end
				self:sound(s, "slam", Vector3.new(G.barX, G.padTop, G.barZ), 0.9, 1.0)
			end
			y = G.contactY - self:padCompressAt(tau, lay)
			padC = self:padCompressAt(tau, lay)
			local jolt = math.exp(-6 * math.max(0, tau - HIT_STOP))
			add.squat = 0.12 * jolt
			add.head = -0.25 * jolt
			add.fold = 0.06 * jolt
			-- the weights rattle, jump, then fire down onto the water
			wmode = "free"
			local tDrop = math.min(0.085, D * 0.3) + 0.04
			local cockH = 0.3
			for _, side in ipairs(SIDES) do
				local w = sc.weights[side]
				if w then
					local r0 = w.rest.Position
					local fall = math.max(0.2, r0.Y - (lay.waterY + w.half))
					local off
					if tau < tDrop then
						off = cockH * easeOutCubic(tau / tDrop)
					elseif tau < D then
						off = cockH - (cockH + fall) * ((tau - tDrop) / (D - tDrop)) ^ 2.6
					else
						local e = tau - D
						off = math.max(-(fall + PARK_DEPTH), -fall - 26 * e - 30 * e * e)
					end
					wpos[side] = Vector3.new(r0.X, r0.Y + off, r0.Z)
				end
			end
			if not L.splashed and tau >= D then
				L.splashed = true
				for _, side in ipairs(SIDES) do
					local w = sc.weights[side]
					if w then
						self:splashFx(s, w.rest.Position.X, w.rest.Position.Z, 1.0)
					end
				end
				self:sound(s, "splash", Vector3.new(G.barX, lay.waterY, lay.railZ or G.barZ), 0.9, 1.0)
			end
			if tau >= D + 0.7 then
				L.phase = "brace"
			end
		end
	elseif phase == "brace" then
		local tau = now - (L.impactT or now)
		y = G.contactY - self:padCompressAt(tau, lay)
		padC = self:padCompressAt(tau, lay)
		rack = 1
		-- holding the bar low while the chains run (breathing, a little strain)
		add.squat = 0.06 + 0.03 * math.sin(now * 1.7)
		add.head = -0.1 + 0.05 * math.sin(now * 0.9)
		add.fold = 0.05
		tilt = math.sin(now * 23) * 0.003
		wmode = "park"
	elseif phase == "breach" or phase == "held" then
		rack = 1
		wmode = "pod"
		local up = lay.cubeUp
		local A = L.quick and 0.3 or (tonumber(self.timing.ascend) or 0.48)
		local Pz = L.quick and 0.4 or (tonumber(self.timing.pose) or 1)
		local t = now - (L.breachT0 or now)
		if not L.cube and not (L.ending and L.ending.d0) then
			L.cube = self:newCube(s)
		end
		local startY = lay.waterY - CUBE_EDGE * 0.5 - 0.6
		local peakY = up.Y + 0.8
		if phase == "breach" and t < A then
			local k = t / A
			local cy
			if k < 0.12 then
				cy = startY + 0.6 * easeInQuad(k / 0.12)
			else
				cy = lerp(startY + 0.6, peakY, easeOutCubic((k - 0.12) / 0.88))
				if not L.breached then
					L.breached = true
					self:breachFx(s, up.X, up.Z)
				end
			end
			local wob = 1 - k
			cubeCF = CFrame.new(up.X, cy, up.Z) * CFrame.Angles(math.sin(t * 31) * 0.035 * wob, 0, math.sin(t * 26) * 0.045 * wob)
			local bk = smooth(t / (A * 0.92))
			y = lerp(L.breachY0 or G.contactY, topY, bk)
			add.squat = 0.3 * (1 - bk) * (1 - bk)
			add.fold = -0.1 * bk
			add.head = 0.2 * bk
		elseif phase == "breach" and t < A + Pz then
			if not L.breached then
				L.breached = true
				self:breachFx(s, up.X, up.Z)
			end
			local tau = t - A
			local cy = up.Y + 0.8 * damped(tau, L.quick and 7 or 4.5, L.quick and 14 or 10)
			cubeCF = CFrame.new(up.X, cy, up.Z) * CFrame.Angles(0, 0, math.sin(tau * 9) * 0.03 * math.exp(-4 * tau))
			y = topY - 0.14 * math.exp(-9 * tau) * math.sin(tau * 16)
			add.squat = 0.1 * math.exp(-9 * tau) * math.sin(tau * 16)
			add.fold = -0.1
			add.head = 0.2
		else
			if L.phase ~= "held" then
				L.phase = "held"
				L.heldT0 = now
			end
			local th = now - (L.heldT0 or now)
			cubeCF = CFrame.new(up.X, up.Y + math.sin(th * 1.7) * 0.12, up.Z) * CFrame.Angles(math.sin(th * 1.1) * 0.02, 0, math.sin(th * 0.9) * 0.025)
			y = topY + math.sin(th * 1.7 - 0.6) * 0.035
			tilt = math.sin(th * 2.3) * 0.01
			add.fold = -0.1
			add.head = 0.2
		end
	end

	-- THE END of the lift: the bar goes back to the rack, the weights home, the cube away
	local E = L.ending
	local finished = false
	if E and now >= E.t0 then
		local te = now - E.t0
		if E.how == "idle" and not E.decided then
			-- docked into the tank (the lot's exhibits change) or let go?
			if s.exChangedAt >= E.t0 - 2.5 then
				E.decided = "dock"
			elseif te >= 0.6 then
				E.decided = "release"
			end
		elseif not E.decided then
			E.decided = E.how
		end
		if E.decided then
			if not E.d0 then
				E.d0 = now
				E.y0 = y
				E.cube0 = L.cube and L.cube.cf or nil
				E.w0 = {}
				for _, side in ipairs(SIDES) do
					E.w0[side] = L.wshown and L.wshown[side] or (sc.weights[side] and sc.weights[side].rest.Position)
				end
				if E.decided == "carry" and L.cube then
					-- the cube flies into the hands: the carry takes it over
					s.carry = { t0 = now, cube = L.cube, from = L.cube.cf, fromEdge = L.cube.edge }
					L.cube = nil
				end
			end
			local td = now - E.d0
			local k = smooth(td / 0.5)
			y = lerp(E.y0 or y, G.restY, k)
			tilt, spin = 0, lerp(L.spin or 0, 0, k)
			add.squat, add.fold, add.head = 0, 0, 0
			L.standW = k
			rack = 1 - smooth((td - 0.35) / 0.2)
			wmode = "home"
			local kw = easeInOutCubic(td / 0.6)
			for _, side in ipairs(SIDES) do
				local w = sc.weights[side]
				local from = E.w0[side]
				if w and from then
					wpos[side] = from:Lerp(w.rest.Position, kw) + Vector3.new(0, 1.2 * math.sin(math.pi * kw), 0)
				end
			end
			cubeCF = nil
			if L.cube then
				local c0 = E.cube0 or L.cube.cf
				if E.decided == "dock" then
					-- the lob into the plot's hatch
					local hatch = lay.hatch and lay.hatch.center or (lay.tankDrop or c0.Position)
					local u = clamp01(td / 1.5)
					local p0, p1 = c0.Position, hatch + Vector3.new(0, 1.5, 0)
					local bump, over = 14, nil
					local lh = lay.hatch
					if lh and type(lh.frontZ) == "number" and type(lh.clearY) == "number" then
						-- (phase 23, AQUAQA24) the glass aquarium: the tumbling cube's whole extent over the
						-- room's front edge into the hatch in its lid; up and over from beside / behind
						if not E.glassLob or E.glassLob.key ~= p0 then
							local b, o = glassLob(lh, lay.glass, p0, p1, bump, function(v)
								return math.sin(math.pi * v)
							end, function(v)
								return v
							end, function(v)
								return CFrame.Angles(v * 2.2, 0, v * 0.6)
							end, function(v)
								return CUBE_EDGE * (1 - 0.55 * smooth((v * 1.5 - 1.2) / 0.3))
							end, nil, lay.lotOffsets)
							E.glassLob = { key = p0, bump = b, over = o }
						end
						bump, over = E.glassLob.bump or bump, E.glassLob.over
					end
					local pos = over and over(u) or (p0:Lerp(p1, u) + Vector3.new(0, bump * math.sin(math.pi * u), 0))
					cubeCF = CFrame.new(pos) * CFrame.Angles(u * 2.2, 0, u * 0.6)
					cubeEdge = CUBE_EDGE * (1 - 0.55 * smooth((td - 1.2) / 0.3))
					cubeFade = smooth((td - 1.3) / 0.25)
					if td >= 1.5 and not E.landed then
						E.landed = true
						self:ringFx(s, hatch + Vector3.new(0, 0.1, 0), 1.5, 6, 0.5, FOAM, 0.3, 0, 0.08)
						self:emit(s, "drops", hatch + Vector3.new(0, 0.3, 0), 10)
					end
				else
					-- let go: back into the sea with a splash
					local u = clamp01(td / 0.55)
					local pos = c0.Position:Lerp(Vector3.new(c0.Position.X, lay.waterY - 1, c0.Position.Z), easeInQuad(u))
					cubeCF = CFrame.new(pos)
					cubeFade = smooth((u - 0.7) / 0.3)
					if u >= 0.85 and not E.landed then
						E.landed = true
						self:splashFx(s, pos.X, pos.Z, 1.2)
					end
				end
			end
			if td >= ((E.decided == "dock") and 1.7 or 0.9) or (td >= 0.65 and not L.cube) then
				finished = true
			end
		end
	end

	-- APPLY: bar, pads, rack, weights, chains, cube, body
	sc.dirty = true
	L.y = y
	L.spin = spin
	L.tilt = tilt
	local barPos = barPosAt(G, y, topY)
	local frame = CFrame.new(barPos) * CFrame.Angles(0, 0, tilt)
	if sc.bar.Parent then
		sc.bar:PivotTo(frame * CFrame.Angles(spin * sc.spinK, 0, 0) * sc.restRot)
	end
	if padC ~= (sc.padC or 0) then
		sc.padC = padC
		for _, side in ipairs(SIDES) do
			applyPad(sc, side, padC)
		end
	end
	if rack ~= (sc.rackR or 0) then
		sc.rackR = rack
		applyRack(sc, rack)
	end
	L.wshown = L.wshown or {}
	local chains = (wmode ~= "rest") and self:chainParts(s) or s.chain
	for _, side in ipairs(SIDES) do
		local w = sc.weights[side]
		local pos = nil
		if w then
			if wmode == "free" or wmode == "home" then
				pos = wpos[side]
			elseif wmode == "park" then
				local r0 = w.rest.Position
				pos = Vector3.new(r0.X, lay.waterY - PARK_DEPTH, r0.Z)
			elseif wmode == "pod" and cubeCF then
				local half = CUBE_EDGE * 0.5
				pos = cubeCF:PointToWorldSpace(Vector3.new(SIGN[side] * (half - 0.3), half + w.half - 0.35, 0))
			elseif wmode == "pod" then
				pos = L.wshown[side]
			end
			if pos and w.model.Parent then
				w.model:PivotTo(CFrame.new(pos) * w.restRot)
				L.wshown[side] = pos
			end
		end
		local ch = chains and chains[side]
		if ch then
			if pos and w then
				local a = frame:PointToWorldSpace(sc.chainLocal[side])
				local c = pos + w.restRot:VectorToWorldSpace(w.topLocal)
				local len = (c - a).Magnitude
				if len > 0.2 then
					ch.Size = Vector3.new(0.16, 0.16, len)
					ch.CFrame = CFrame.lookAt((a + c) * 0.5, c)
					ch.Transparency = 0
				else
					ch.Transparency = 1
				end
			else
				ch.Transparency = 1
			end
		end
	end
	if L.cube then
		if cubeCF then
			placeCube(L.cube, cubeCF, cubeEdge, cubeFade, now)
			if L.phase == "held" and now >= (L.nextDrip or 0) then
				L.nextDrip = now + 0.6
				self:emit(s, "drops", cubeCF.Position - Vector3.new(0, CUBE_EDGE * 0.5, 0), 2)
			end
		elseif not E then
			placeCube(L.cube, L.cube.cf, L.cube.edge, 1, now)
		end
	end

	local rootCF = Body.poseLift(r, {
		base = base,
		yaw = 0,
		barFrame = frame,
		barY = y,
		restY = G.restY,
		topY = topY,
		lowY = G.lowY,
		add = add,
		standW = L.standW,
		grip = 1 - smooth(((L.standW or 0) - 0.6) / 0.4),
	})
	s.rootCF = rootCF

	if finished then
		if L.cube then
			dropCube(s, L.cube)
			L.cube = nil
		end
		for _, side in ipairs(SIDES) do
			local ch = s.chain and s.chain[side]
			if ch then
				ch.Transparency = 1
			end
		end
		restoreScene(sc)
		Body.release(r)
		s.lift = nil
		s.rootCF = nil
		-- leave the root where the owner's client leaves it: standing on the feet marker
		pcall(function()
			r.hrp.CFrame = base
		end)
	end
end

function Mirror:padCompressAt(tau, lay)
	local c = lay.padCompress or 0.45
	if tau < 0 then
		return 0
	elseif tau < HIT_STOP then
		return c
	end
	local v = c * damped(tau - HIT_STOP, 7, 20)
	if tau > 1.2 then
		return 0
	end
	return v
end

function Mirror:breachFx(s, x, z)
	local wy = s.layout.waterY
	local rp = Vector3.new(x, wy + 0.06, z)
	local size = CUBE_EDGE
	self:ringFx(s, rp, size * 1.2, size * 4.2, 0.7, FOAM, 0.2, 0, 0.1)
	self:ringFx(s, rp, size * 1.0, size * 6.0, 1.0, WHITE, 0.5, 0.12, 0.06)
	local reach = size * 0.5 + 0.35
	for i = 0, 3 do
		local ang = i * math.pi / 2
		self:columnFx(s, Vector3.new(x + math.cos(ang) * reach, wy, z + math.sin(ang) * reach), 0.95, size * 1.6 + 2.2, 0.62, FOAM, 0.12, 0)
	end
	self:emit(s, "drops", rp, 24)
	self:sound(s, "breach", rp, 0.9, 1.0)
end

----------------------------------------------------------------------------------------
-- per frame: the pull-up rig
----------------------------------------------------------------------------------------
function Mirror:startGym(s, r, actAtL)
	local pier = self.Lots.pier(s.lot)
	local training = pier and pier:FindFirstChild("Training")
	local rigModel = training and training:FindFirstChild("Rig")
	local part = rigModel and rigModel:FindFirstChild("Bar")
	local pull = s.layout.pullup or {}
	local bar = Body.readBar(part, { center = pull.barCenter, length = pull.barLength })
	local floorY = (pull.standPos and pull.standPos.Y) or s.layout.deckTopY or 0.5
	local g = {
		bar = bar,
		geo = Body.measureHang(r, bar, floorY),
		interval = self.interval,
		swayOsc = {},
		bounceOsc = {},
		F = Body.effortOfLevel(attr(s, "GymLevel")),
		part = part,
		rev = rigModel and rigModel:GetAttribute("Rev") or nil,
	}
	g.ev = function(name, data)
		if name == "grab" or name == "top" then
			local up = Vector3.new(0, bar.radius + 0.1, 0)
			local n = (name == "top") and (4 + 6 * (tonumber(data) or 0)) or 5
			self:emit(s, "chalk", bar.frame * Vector3.new(g.geo.grip, 0, 0) + up, n)
			self:emit(s, "chalk", bar.frame * Vector3.new(-g.geo.grip, 0, 0) + up, n)
		elseif name == "land" and typeof(data) == "Vector3" then
			self:emit(s, "dust", Vector3.new(data.X, g.geo.floorY + 0.1, data.Z), 8)
		end
	end
	local now = self.clock()
	local from = r.hrp.CFrame
	-- the replicated root normally stands on the gym pad; anything far away hops from the pad
	if (from.Position - Body.standSpot(g).Position).Magnitude > 14 then
		from = Body.standSpot(g)
	end
	if actAtL and now - actAtL > 0.7 then
		Body.startHang(g, now)
	else
		Body.startHop(r, g, from, now)
	end
	s.gym = g
	return g
end

function Mirror:stepGym(s, r, now, dt)
	local g = s.gym
	-- a new station was bought while hanging: read its bar again
	local part = g.part
	if part and part.Parent and part.Parent:GetAttribute("Rev") ~= g.rev then
		g.rev = part.Parent:GetAttribute("Rev")
		local pull = s.layout.pullup or {}
		g.bar = Body.readBar(part, { center = pull.barCenter, length = pull.barLength })
	elseif part and not part.Parent then
		local pier = self.Lots.pier(s.lot)
		local rigModel = pier and pier:FindFirstChild("Training") and pier.Training:FindFirstChild("Rig")
		local fresh = rigModel and rigModel:FindFirstChild("Bar")
		if fresh then
			g.part = fresh
			g.rev = rigModel:GetAttribute("Rev")
			local pull = s.layout.pullup or {}
			g.bar = Body.readBar(fresh, { center = pull.barCenter, length = pull.barLength })
		end
	end
	local rootCF = Body.poseGym(r, g, now, dt)
	if g.phase == "done" or not rootCF then
		local spot = g.lastRoot or Body.standSpot(g)
		Body.release(r)
		s.gym = nil
		s.rootCF = nil
		pcall(function()
			r.hrp.CFrame = spot
		end)
		return
	end
	s.rootCF = rootCF
end

----------------------------------------------------------------------------------------
-- per frame: carrying the catch (arms only; the replicated walk keeps playing)
----------------------------------------------------------------------------------------
function Mirror:stepCarry(s, r, now, dt)
	local K = s.carry
	if not K.cube then
		K.cube = self:newCube(s)
		K.from = nil
	end
	local root = (s.lift and s.rootCF) or r.hrp.CFrame
	local flat = root.LookVector * Vector3.new(1, 0, 1)
	local yaw = (flat.Magnitude > 0.01) and CFrame.lookAt(Vector3.new(0, 0, 0), flat) or IDENT
	local hold = CFrame.new(root.Position) * yaw * CFrame.new(0, 0.35, -1.55)
	local grip = smooth((now - K.t0) / 0.25)
	local cf, edge, fade = hold, CARRY_EDGE, 0
	if K.from and now - K.t0 < 0.45 then
		local u = easeInOutCubic((now - K.t0) / 0.45)
		cf = K.from:Lerp(hold, u)
		edge = lerp(K.fromEdge or CUBE_EDGE, CARRY_EDGE, u)
	end
	local E = K.ending
	local done = false
	if E then
		local te = now - E.t0
		if E.how == "idle" and not E.decided then
			if s.exChangedAt >= E.t0 - 2.5 then
				E.decided = "dock"
			elseif te >= 0.6 then
				E.decided = "release"
			end
		elseif not E.decided then
			E.decided = E.how
		end
		grip = 1 - smooth(te / 0.3)
		if E.decided then
			if not E.d0 then
				E.d0 = now
				E.cube0 = K.cube.cf
			end
			local td = now - E.d0
			local lay = s.layout
			if E.decided == "dock" then
				local hatch = lay.hatch and lay.hatch.center or E.cube0.Position
				local u = clamp01(td / 1.2)
				local bump, over = 8, nil
				local q0, q1 = E.cube0.Position, hatch + Vector3.new(0, 1.5, 0)
				local lh = lay.hatch
				if lh and type(lh.frontZ) == "number" and type(lh.clearY) == "number" then
					-- (phase 23, AQUAQA24) the glass aquarium: the turning cube's whole extent over the
					-- room's front edge into the hatch in its lid; up and over from beside / behind / inside
					if not E.glassLob or E.glassLob.key ~= q0 then
						local b, o = glassLob(lh, lay.glass, q0, q1, bump, function(v)
							return math.sin(math.pi * v)
						end, function(v)
							return v
						end, function(v)
							return CFrame.Angles(v * 2, 0, 0)
						end, function(v)
							return CARRY_EDGE * (1 - 0.5 * smooth((v * 1.2 - 0.9) / 0.3))
						end, nil, lay.lotOffsets)
						E.glassLob = { key = q0, bump = b, over = o }
					end
					bump, over = E.glassLob.bump or bump, E.glassLob.over
				end
				local pos = over and over(u) or (q0:Lerp(q1, u) + Vector3.new(0, bump * math.sin(math.pi * u), 0))
				cf = CFrame.new(pos) * CFrame.Angles(u * 2, 0, 0)
				edge = CARRY_EDGE * (1 - 0.5 * smooth((td - 0.9) / 0.3))
				fade = smooth((td - 1.0) / 0.2)
				if td >= 1.2 and not E.landed then
					E.landed = true
					self:ringFx(s, hatch + Vector3.new(0, 0.1, 0), 1.5, 6, 0.5, FOAM, 0.3, 0, 0.08)
				end
				done = td >= 1.25
			elseif E.decided == "gone" then
				done = true
			else
				-- let go: up out of the hands, burst
				local u = clamp01(td / 0.6)
				cf = E.cube0 + Vector3.new(0, 2 * easeOutCubic(u), 0)
				fade = smooth((u - 0.5) / 0.5)
				if u >= 0.5 and not E.landed then
					E.landed = true
					self:emit(s, "drops", cf.Position, 14)
				end
				done = td >= 0.6
			end
		end
	end
	if done then
		dropCube(s, K.cube)
		K.cube = nil
		Body.release(r, Body.ARM_KEYS)
		s.carry = nil
		return
	end
	placeCube(K.cube, cf, edge, fade, now)
	if grip > 0.01 then
		local half = edge * 0.5
		local barFrame = hold * CFrame.new(0, -0.05, half * 0.15)
		Body.poseArms(r, CFrame.new(root.Position) * yaw, barFrame, grip)
	else
		Body.release(r, Body.ARM_KEYS)
	end
end

----------------------------------------------------------------------------------------
-- the frame
----------------------------------------------------------------------------------------
function Mirror:readAttrs(s)
	local a = {}
	for _, name in ipairs(ATTRS) do
		a[name] = attr(s, name)
	end
	return a
end

-- attribute changes -> timeline events (polled every frame: cheap, order-proof)
function Mirror:sync(s, now)
	local a = self:readAttrs(s)
	local last = s.last
	local act = (type(a.Act) == "string") and a.Act or "idle"
	if not s.inited then
		s.inited = true
		for _, name in ipairs(ATTRS) do
			last[name] = a[name]
		end
		last.Act = act
		-- joined / came into being during an activity: pick it up where it is
		local actAtL = self:toLocal(a.ActAt) or now
		if act == "charge" then
			self:startLift(s, actAtL)
		elseif act == "lift" then
			local slamL = self:toLocal(a.SlamAt)
			self:startLift(s, now)
			self:onSlam(s, slamL or (now - 5), a.SlamDepth, self:toLocal(a.CatchAt))
			if slamL and now - slamL < 0.6 then
				s.lift.slamT0 = now
			end
		elseif act == "gym" then
			s.pendingGym = actAtL
		elseif act == "carry" then
			s.carry = { t0 = now }
		end
		return
	end
	if a.LiftSeq ~= last.LiftSeq then
		last.LiftSeq = a.LiftSeq
		if type(a.LiftSeq) == "number" then
			self:onSlam(s, self:toLocal(a.SlamAt), a.SlamDepth, self:toLocal(a.CatchAt))
		end
	end
	if a.CatchAt ~= last.CatchAt then
		last.CatchAt = a.CatchAt
		local L = s.lift
		local c = self:toLocal(a.CatchAt)
		if L and c and L.breachAt and c > L.breachAt and not L.cube then
			L.breachAt = c
		end
	end
	if act ~= last.Act then
		local old = last.Act
		last.Act = act
		local actAtL = self:toLocal(a.ActAt) or now
		if old == "gym" and s.gym and s.rig then
			Body.finishGym(s.rig, s.gym, now)
		end
		s.pendingGym = nil
		if act == "charge" then
			self:startLift(s, actAtL)
		elseif act == "lift" then
			if not s.lift then
				self:startLift(s, now)
				self:onSlam(s, self:toLocal(a.SlamAt), a.SlamDepth, self:toLocal(a.CatchAt))
			end
		elseif act == "carry" then
			if s.lift then
				self:endLift(s, "carry")
			else
				s.carry = { t0 = now }
			end
		elseif act == "gym" then
			if s.lift then
				self:endLift(s, "cancel")
			end
			s.pendingGym = actAtL
		else -- idle (or anything unknown)
			if s.lift then
				self:endLift(s, (old == "charge") and "cancel" or "idle")
			end
			if s.carry then
				self:endCarry(s, "idle")
			end
		end
	end
	if a.GymRep ~= last.GymRep then
		local before = last.GymRep
		last.GymRep = a.GymRep
		if act == "gym" and s.gym and type(a.GymRep) == "number" and type(before) == "number" and a.GymRep > before then
			s.gym.F = Body.effortOfLevel(a.GymLevel)
			Body.queueRep(s.gym, s.gym.F, now)
		end
	end
end

function Mirror:stepSession(s, now, dt)
	-- the lot of this player (never the local player's)
	local lot = s.lotOverride or self.Lots.of(s.subject)
	if not lot then
		return
	end
	if self.localPlayer and self.Lots.of(self.localPlayer) == lot then
		return
	end
	if lot ~= s.lot then
		self:quiet_(s)
		s.scene = nil
		disconnectAll(s.conns)
		s.watch = nil
		s.lot = lot
		s.layout = self.MyLot.layoutOf(lot)
	end
	self:sync(s, now)
	stepAnims(s, now)

	local busy = s.lift ~= nil or s.gym ~= nil or s.carry ~= nil or s.pendingGym ~= nil
	if not busy then
		return
	end
	-- distance cull: the lot's bar from the camera
	local eye = self.cameraPos()
	local anchor = s.layout.feetMarker
	local d = eye and (eye - anchor).Magnitude or 0
	local near = d <= (s.near and RANGE_OFF or RANGE_ON)
	if not near then
		if s.near then
			self:quiet_(s)
			if s.gym then
				-- come back to a plain hang when in range again
				s.pendingGym = self.clock() - 5
				s.gym = nil
			end
		end
		s.near = false
		-- the timelines still advance: ends resolve without anything to show
		if s.lift and s.lift.ending and now - s.lift.ending.t0 > 2 then
			s.lift = nil
		end
		if s.carry and s.carry.ending then
			s.carry = nil
		end
		return
	end
	s.near = true
	self:ensureWatch(s)
	local r = self:ensureRig(s)
	if not r then
		s.rootCF = nil
		return
	end
	if s.pendingGym and not s.lift then
		if r.canHang then
			self:startGym(s, r, s.pendingGym)
		end
		s.pendingGym = nil
	end
	if s.lift then
		local sc = self:ensureScene(s)
		if sc then
			self:stepLift(s, r, sc, now, dt)
		end
	elseif s.gym then
		self:stepGym(s, r, now, dt)
	end
	if s.carry and (not s.lift or s.lift.ending) then
		self:stepCarry(s, r, now, dt)
	end
	-- the root where the owner's own client keeps it (again just before rendering)
	if s.rootCF then
		r.hrp.CFrame = s.rootCF
	end
end

-- RunService.Stepped: after the Animator, before physics
function Mirror:step(dt)
	dt = math.clamp(tonumber(dt) or (1 / 60), 0.001, 0.1)
	local now = self.clock()
	for _, s in pairs(self.sessions) do
		local ok, err = pcall(self.stepSession, self, s, now, dt)
		if not ok then
			self:warn("step", err)
			s.errors = (s.errors or 0) + 1
			if s.errors >= 3 then
				-- never leave a neighbour frozen in the air: drop his show
				s.errors = 0
				pcall(function()
					self:quiet_(s)
				end)
				s.lift, s.gym, s.carry, s.pendingGym = nil, nil, nil, nil
			end
		else
			s.errors = 0
		end
	end
end

-- just before rendering: the root again (the replicated root may have been re-applied)
function Mirror:render()
	for _, s in pairs(self.sessions) do
		local cf = s.rootCF
		local r = s.rig
		if cf and r and r.hrp.Parent then
			pcall(function()
				r.hrp.CFrame = cf
			end)
		end
	end
end

----------------------------------------------------------------------------------------
-- live wiring (the LocalScript)
----------------------------------------------------------------------------------------
function Mirror:start()
	if self.started then
		return
	end
	self.started = true
	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local me = self.localPlayer
	local function add(player)
		if player == me then
			return
		end
		self:track(player, player.Character)
		table.insert(self.conns, player.CharacterAdded:Connect(function(char)
			self:setCharacter(player, char)
		end))
		table.insert(self.conns, player.CharacterRemoving:Connect(function()
			self:setCharacter(player, nil)
		end))
	end
	for _, player in ipairs(Players:GetPlayers()) do
		add(player)
	end
	table.insert(self.conns, Players.PlayerAdded:Connect(add))
	table.insert(self.conns, Players.PlayerRemoving:Connect(function(player)
		self:untrack(player)
	end))
	table.insert(self.conns, RunService.Stepped:Connect(function(_, dt)
		self:step(dt)
	end))
	RunService:BindToRenderStep("OceanMirror", Enum.RenderPriority.First.Value, function()
		self:render()
	end)
end

function Mirror:stop()
	if not self.started then
		return
	end
	self.started = false
	disconnectAll(self.conns)
	pcall(function()
		game:GetService("RunService"):UnbindFromRenderStep("OceanMirror")
	end)
	for subject in pairs(self.sessions) do
		self:untrack(subject)
	end
end

return Mirror
