--!nonstrict
-- LIFT THE OCEAN! / CubeView (client). The living cube: one translucent water volume with a
-- live animal swimming inside it. Built from CubeFactory + FishFactory, parented under
-- Workspace.OceanLocal (never inside the dive stage) so it survives DiveShow.exit().
--
-- Contract API
--   CubeView.new(speciesId, opts?) -> cube      opts = { size?, mutation?, tier?, cube? }
--                                              tier: the COPY's rolled rarity, 1..6 or its name (phase
--                                              17): the cube and the creature are as big as a copy of
--                                              that rarity, whatever the species. Without it (an old
--                                              caller) the species' legacy tier is used.
--                                              size: "Standard" | "Large" | "Giant" | "Colossal" (the
--                                              creature and its cube grow with it; a number is still
--                                              read as the cube's edge, like opts.cube)
--                                              mutation: "Natural" | "Gilded" | "Prismatic" | "Celestial"
--   cube.model, cube.size (edge, studs), cube.speciesId, cube.fish
--   cube.sizeName, cube.mutation, cube.tier    what it was built with (nil = Standard / Natural)
--   cube:setCFrame(cf) / cube:getCFrame()
--   cube:topCorner(side) -> Vector3            "L" (cube -X) / "R" (cube +X) middle of that top edge
--   cube:step(dt)                              call every frame (whoever holds the cube)
--   cube:setWater(alpha)                       0 = no water .. 1 = formed (values a little above 1
--                                              are accepted and read as a squash overshoot)
--   cube:setSilhouette(alpha)                  1 = dark silhouette .. 0 = full colour
--   cube:setFishFree(cf | nil)                 world CFrame override; nil = back into the cube
--   cube:flick()                               tail double flick (~0.5 s)
--   cube:lookAt(worldPos | nil)
--   cube:drip(strength)                        0..1
--   cube:pulse()
--   cube:setScale(s)                           number or Vector3 (squash helper)
--   cube:destroy()                             idempotent
--
-- Extras (beyond the contract, all optional to call)
--   CubeView.FACING                            +1: the fish's rest heading is the cube's +X (RightVector)
--   cube:setSwim(rate, scale)                  tail-beat rate multiplier + visual scale while free
--   cube:setFishTransparency(alpha)            FishFactory.setTransparency passthrough (cached)
--   cube:hangBubbles(seconds)                  inner bubbles stop rising for a beat
--   cube:puff()                                fire the species special now
--   cube:getFishCFrame()                       last posed world CFrame of the fish Root
--   cube:getScale() -> number                  the scale set with setScale (a Vector3 squash: its mean)
--   cube:fishLength() -> number                length of the creature at scale 1, studs
-- Phase 10: drips leave from the cube's edges as they are shown (a scaled cube drips from its own
-- edges, not from where they would be at full size).

local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))
local CubeFactory = require(Ocean:WaitForChild("CubeFactory"))

local CubeView = {}
CubeView.__index = CubeView

-- canonical rest heading of the fish inside the cube: +1 = cube +X, -1 = cube -X
CubeView.FACING = 1

local MAX_DRIPS = 24
local BUBBLE_COUNT = 5
local FLICK_TIME = 0.5
local PUFF_TIME = 1.3
local PULSE_TIME = 0.35
local FREE_IN = 0.25 -- blend into a nearby free CFrame
local FREE_OUT = 0.6 -- blend back into the loop
local LOOP_SETTLE = 2.6 -- seconds for the idle loop to grow from "hover at the centre"
local WHITE = Color3.new(1, 1, 1)
local BUBBLE_COLOR = Color3.fromRGB(225, 250, 255)
local DRIP_COLOR = Color3.fromRGB(170, 236, 255)
local ZERO = Vector3.new(0, 0, 0)

local function localFolder()
	local f = workspace:FindFirstChild("OceanLocal")
	if not f then
		f = Instance.new("Folder")
		f.Name = "OceanLocal"
		f.Parent = workspace
	end
	return f
end

local function newPart(name, size, color, material, transparency, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = material
	p.Color = color
	p.Transparency = transparency
	if shape then
		p.Shape = shape
	end
	p.Size = size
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

-- raised-cosine bump centred at c with half-width w
local function bump(u, c, w)
	local d = math.abs(u - c)
	if d >= w then
		return 0
	end
	return 0.5 + 0.5 * math.cos(math.pi * d / w)
end

-- how much a part's local axis (given in cube space) is stretched by a per-axis cube scale
local function axisScale(axis, sv)
	return Vector3.new(axis.X * sv.X, axis.Y * sv.Y, axis.Z * sv.Z).Magnitude
end

----------------------------------------------------------------------------------------
-- construction
----------------------------------------------------------------------------------------
function CubeView.new(speciesId, opts)
	opts = opts or {}
	-- the catch cube's edge is creature.cube (Catalog; FishFactory resolves any id a caller
	-- passes), the creature inside is scaled by FishFactory to 0.62 of it
	local rec = Config.species and Config.species[speciesId]
	-- phase 7: the catch's size and mutation (both optional)
	local sizeName = nil
	if type(opts.size) == "string" then
		sizeName = opts.size
	elseif type(opts.sizeName) == "string" then
		sizeName = opts.sizeName
	end
	if sizeName == "Standard" then
		sizeName = nil
	end
	local mutation = (type(opts.mutation) == "string" and opts.mutation ~= "Natural") and opts.mutation or nil
	-- (phase 17) the copy's own rarity decides the size; the species' legacy tier only when the
	-- caller passed none
	local tier = nil
	if type(FishFactory.tierIndex) == "function" then
		tier = FishFactory.tierIndex(opts.tier) or FishFactory.tierIndex(opts.tierName)
	else
		tier = tonumber(opts.tier)
	end
	tier = tier or (rec and tonumber(rec.tier)) or nil
	local size = (type(opts.size) == "number") and opts.size or tonumber(opts.cube)
	if not size and type(FishFactory.cubeSize) == "function" then
		size = tonumber(FishFactory.cubeSize(speciesId, sizeName, tier))
	end
	size = size or (rec and rec.cube) or 3

	local self = setmetatable({}, CubeView)
	self.speciesId = speciesId
	self.size = size
	self.sizeName = sizeName
	self.mutation = mutation
	self.tier = tier
	self._dead = false
	-- start far below the pier so nothing ever flashes at the world origin
	self._cf = CFrame.new(Config.layout.stageOrigin)

	local model = Instance.new("Model")
	model.Name = "CubeView_" .. tostring(speciesId)
	self.model = model

	-- water volume
	local cubeModel = CubeFactory.build(size)
	cubeModel.Name = "Cube"
	CubeFactory.place(cubeModel, CFrame.new())
	self._cube = cubeModel
	self._rest = {} -- { part, offset (CFrame relative to the cube centre), size }
	self._edges = {} -- { part, color }
	for _, d in ipairs(cubeModel:GetDescendants()) do
		if d:IsA("BasePart") then
			table.insert(self._rest, { part = d, offset = d.CFrame, size = d.Size })
			if d.Name == "Edge" then
				table.insert(self._edges, { part = d, color = d.Color })
			end
		end
	end
	CubeFactory.setAlpha(cubeModel, 0)
	cubeModel.Parent = model
	self._hasRipple = type(CubeFactory.ripple) == "function"

	-- the animal
	local fish = FishFactory.build(speciesId, { size = sizeName, mutation = mutation, tier = tier })
	fish.Name = "Fish"
	fish.Parent = model
	self.fish = fish

	local len = FishFactory.length(speciesId, sizeName, tier)
	if type(FishFactory.lengthOf) == "function" then
		len = FishFactory.lengthOf(fish)
	end
	if type(len) ~= "number" or len ~= len or len <= 0 then
		len = size * 0.6
	end
	self._len = len
	-- the fish centre may travel this far from the cube centre along any heading
	local margin = math.max(0, (size - len) / 2)
	self._a = margin * 0.72 -- figure-8 half-length along the cube X axis
	self._b = margin * 0.42 -- figure-8 lobe half-width along the cube Z axis
	self._bob = size * 0.035

	-- own effects (kept OUTSIDE the factory cube model so CubeFactory.setAlpha never touches them)
	local fx = Instance.new("Folder")
	fx.Name = "Fx"
	fx.Parent = model
	self._fx = fx

	self._bubbles = {}
	local spread = size * 0.36
	for _ = 1, BUBBLE_COUNT do
		local d = (0.1 + math.random() * 0.12) * (size / 3)
		local p = newPart("Bubble", Vector3.new(d, d, d), BUBBLE_COLOR, Enum.Material.SmoothPlastic, 1, Enum.PartType.Ball)
		p.Parent = fx
		table.insert(self._bubbles, {
			part = p,
			d = d,
			x = (math.random() * 2 - 1) * spread,
			y = (math.random() * 2 - 1) * size * 0.4,
			z = (math.random() * 2 - 1) * spread,
			speed = 0.25 + math.random() * 0.3,
			ph = math.random() * 6.28,
			hidden = true,
		})
	end

	self._glints = {}
	for i = 1, 4 do
		local p = newPart("Glint", Vector3.new(0.2, 0.2, 0.2), WHITE, Enum.Material.Neon, 1, Enum.PartType.Ball)
		p.Parent = fx
		table.insert(self._glints, {
			part = p,
			sx = (i == 1 or i == 4) and -1 or 1,
			sz = (i <= 2) and 1 or -1,
		})
	end

	local lightPart = newPart("Glow", Vector3.new(0.2, 0.2, 0.2), WHITE, Enum.Material.SmoothPlastic, 1, nil)
	lightPart.Parent = fx
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(190, 245, 255)
	light.Brightness = 0
	light.Range = math.clamp(size * 3.5, 6, 20)
	light.Shadows = false
	light.Enabled = false
	light.Parent = lightPart
	self._lightPart = lightPart
	self._light = light

	self._drips = {}
	self._dripQueue = 0

	-- animation state
	self._t = math.random() * 10
	self._swimSpeed = 1
	self._seed = math.random() * 6.28
	self._theta = 0
	self._thetaRate = 2 * math.pi / (6.5 + math.random() * 1.5)
	self._loopAmp = 0
	self._roll = 0
	self._prevLook = nil
	self._look = nil
	self._lookLast = nil
	self._lookW = 0
	self._free = nil
	self._freeW = 0
	self._freeFrom = nil
	self._freeLocal = CFrame.new()
	self._swimRate = 1
	self._fishScale = 1
	self._flickT = nil
	self._flickV = 0
	self._puffT = nil
	self._puffV = 0
	self._nextPuff = self._t + 4 + math.random() * 4
	self._water = 0
	self._waterApplied = 0
	self._waterScale = 1.22
	self._scale = 1
	self._scaled = false
	self._sv = nil
	self._silApplied = nil
	self._trApplied = nil
	self._hang = 0
	self._pulseT = nil
	self._pulseK = 0
	self._pulseShown = false
	self._opts = { flick = 0, puff = 0, speed = 1, scale = 1 }
	self._fishLocal = CFrame.lookAt(ZERO, Vector3.new(CubeView.FACING, 0, 0))
	self._fishCF = self._cf * self._fishLocal

	model.Parent = localFolder()
	self:_layout()
	return self
end

----------------------------------------------------------------------------------------
-- internals
----------------------------------------------------------------------------------------

-- figure-8 (lemniscate) inside the volume. Returns local position + local heading.
-- While _loopAmp is small the fish simply hovers at the centre facing the canonical way.
function CubeView:_loopPose()
	local amp = smooth(self._loopAmp)
	local th = self._theta
	local s, c = math.sin(th), math.cos(th)
	local f = CubeView.FACING
	local wob = self._t * 0.9 + self._seed

	-- while the species special is playing (a puffer inflating...) drift back toward the centre
	local reach = amp * (1 - 0.8 * self._puffV)
	local px = f * self._a * s * reach
	local pz = self._b * s * c * reach
	local py = math.sin(wob) * self._bob * (0.4 + 0.6 * amp)

	-- path tangent
	local tx = f * self._a * c
	local tz = self._b * (c * c - s * s)
	local tl = math.sqrt(tx * tx + tz * tz)
	if tl < 1e-4 then
		tx, tz, tl = f, 0, 1
	end
	tx, tz = tx / tl, tz / tl

	local hx = f * (1 - amp) + tx * amp
	local hz = tz * amp
	local hl = math.sqrt(hx * hx + hz * hz)
	if hl < 1e-3 then
		hx, hz, hl = f, 0, 1
	end
	hx, hz = hx / hl, hz / hl
	local hy = math.cos(wob) * 0.07

	return Vector3.new(px, py, pz), Vector3.new(hx, hy, hz)
end

function CubeView:_spawnDrip()
	local drips = self._drips
	local d = nil
	for i = 1, #drips do
		if not drips[i].active then
			d = drips[i]
			break
		end
	end
	if not d then
		if #drips >= MAX_DRIPS then
			return
		end
		local p = newPart("Drip", Vector3.new(0.1, 0.3, 0.1), DRIP_COLOR, Enum.Material.SmoothPlastic, 1, nil)
		p.Parent = self._fx
		d = { part = p, active = false }
		table.insert(drips, d)
	end
	local h = self.size / 2
	local u = (math.random() * 2 - 1) * h
	local e = math.random(1, 4)
	local lx, lz
	if e == 1 then
		lx, lz = u, h
	elseif e == 2 then
		lx, lz = u, -h
	elseif e == 3 then
		lx, lz = h, u
	else
		lx, lz = -h, u
	end
	local kx, ky, kz = 1, 1, 1
	local sv = self._sv
	if sv then
		kx, ky, kz = sv.X, sv.Y, sv.Z
	end
	local wp = self._cf:PointToWorldSpace(Vector3.new(lx * kx, -h * ky, lz * kz))
	d.x, d.y, d.z = wp.X, wp.Y, wp.Z
	d.vx = (math.random() - 0.5) * 0.8
	d.vz = (math.random() - 0.5) * 0.8
	d.vy = -(0.5 + math.random() * 2.5)
	d.w = 0.07 + math.random() * 0.07
	d.age = 0
	d.life = 0.4 + math.random() * 0.35
	d.active = true
end

-- place everything from the current state without advancing time
function CubeView:_layout()
	if self._dead then
		return
	end
	local cf = self._cf

	-- water volume ------------------------------------------------------------------
	local s = self._scale
	local w = self._waterScale
	local sv = nil
	if type(s) == "number" then
		local k = s * w
		if math.abs(k - 1) >= 0.0015 then
			sv = Vector3.new(k, k, k)
		end
	else
		sv = s * w
	end
	if not sv then
		if self._scaled then
			-- coming back from a squash: put every part back at rest size / rest offset first
			self._scaled = false
			for _, r in ipairs(self._rest) do
				r.part.Size = r.size
				r.part.CFrame = cf * r.offset
			end
		end
		CubeFactory.place(self._cube, cf)
		if self._hasRipple then
			pcall(CubeFactory.ripple, self._cube, self._t)
		end
	else
		self._scaled = true
		for _, r in ipairs(self._rest) do
			local o = r.offset
			local p = o.Position
			local rs = r.size
			r.part.Size = Vector3.new(
				rs.X * axisScale(o.RightVector, sv),
				rs.Y * axisScale(o.UpVector, sv),
				rs.Z * axisScale(o.LookVector, sv)
			)
			r.part.CFrame = cf * (CFrame.new(p.X * sv.X, p.Y * sv.Y, p.Z * sv.Z) * o.Rotation)
		end
	end
	self._sv = sv
	local kx, ky, kz = 1, 1, 1
	if sv then
		kx, ky, kz = sv.X, sv.Y, sv.Z
	end

	-- fish ----------------------------------------------------------------------------
	local world
	if self._free then
		if self._freeW < 1 and self._freeFrom then
			world = self._freeFrom:Lerp(self._free, smooth(self._freeW))
		else
			world = self._free
		end
	else
		local lcf = self._fishLocal
		if self._freeW > 0 then
			lcf = lcf:Lerp(self._freeLocal, smooth(self._freeW))
		end
		world = cf * lcf
	end
	self._fishCF = world
	local o = self._opts
	o.flick = self._flickV
	o.puff = self._puffV
	o.speed = self._swimSpeed
	o.scale = self._fishScale
	o.mode = self._free and "swim" or "idle" -- (phase 20) a new model's CreatureMotion mode (the 72 ignore it)
	FishFactory.pose(self.fish, world, self._t, o)

	-- hanging bubbles -------------------------------------------------------------------
	local a = clamp01(self._water)
	local top = self.size * 0.4
	for _, b in ipairs(self._bubbles) do
		if a <= 0.02 then
			if not b.hidden then
				b.hidden = true
				b.part.Transparency = 1
			end
		else
			b.hidden = false
			local f = (b.y + top) / (2 * top)
			local e = math.min(1, f * 5, (1 - f) * 5)
			local d = math.max(0.02, b.d * e)
			local wx = math.sin(self._t * 2.2 + b.ph) * 0.02 * self.size
			b.part.Size = Vector3.new(d, d, d)
			b.part.Transparency = 1 - 0.62 * a
			b.part.CFrame = cf * CFrame.new((b.x + wx) * kx, b.y * ky, b.z * kz)
		end
	end

	-- glint / pulse ---------------------------------------------------------------------
	local pk = self._pulseK
	if pk > 0 or self._pulseShown then
		self._pulseShown = pk > 0
		local h = self.size / 2
		for _, g in ipairs(self._glints) do
			if pk > 0 then
				local d = self.size * (0.06 + 0.16 * pk)
				g.part.Size = Vector3.new(d, d, d)
				g.part.Transparency = 1 - pk
				g.part.CFrame = cf * CFrame.new(g.sx * h * kx, h * ky, g.sz * h * kz)
			else
				g.part.Transparency = 1
			end
		end
		for _, e in ipairs(self._edges) do
			e.part.Color = e.color:Lerp(WHITE, pk)
		end
		self._lightPart.CFrame = cf
		self._light.Brightness = 2.2 * pk
		self._light.Enabled = pk > 0
	end
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function CubeView:setCFrame(cf)
	if self._dead or not cf then
		return
	end
	self._cf = cf
	self:_layout()
end

function CubeView:getCFrame()
	return self._cf
end

function CubeView:getFishCFrame()
	return self._fishCF
end

function CubeView:topCorner(side)
	local h = self.size / 2
	local kx, ky = 1, 1
	local sv = self._sv
	if sv then
		kx, ky = sv.X, sv.Y
	end
	local x = (side == "L") and -h or h
	return self._cf:PointToWorldSpace(Vector3.new(x * kx, h * ky, 0))
end

function CubeView:step(dt)
	if self._dead then
		return
	end
	dt = math.clamp(tonumber(dt) or 0, 0, 0.1)
	self._t += dt
	local t = self._t

	-- tail flick: quick double pulse
	local flick = 0
	if self._flickT then
		self._flickT += dt
		local u = self._flickT / FLICK_TIME
		if u >= 1 then
			self._flickT = nil
		else
			flick = math.max(bump(u, 0.2, 0.18), 0.85 * bump(u, 0.66, 0.2))
		end
	end
	self._flickV = flick

	-- species special: occasionally in idle, or on demand
	local puff = 0
	if self._puffT then
		self._puffT += dt
		local u = self._puffT / PUFF_TIME
		if u >= 1 then
			self._puffT = nil
			self._nextPuff = t + 5 + math.random() * 5
		elseif u < 0.25 then
			puff = smooth(u / 0.25)
		elseif u < 0.7 then
			puff = 1
		else
			puff = 1 - smooth((u - 0.7) / 0.3)
		end
	elseif not self._free and self._freeW <= 0 and self._water >= 0.99 and t >= self._nextPuff then
		self._puffT = 0
	end
	self._puffV = puff

	-- free <-> loop blending, idle loop progress
	if self._free then
		if self._freeW < 1 then
			self._freeW = math.min(1, self._freeW + dt / FREE_IN)
		end
	else
		if self._freeW > 0 then
			self._freeW = math.max(0, self._freeW - dt / FREE_OUT)
		end
		self._swimRate += (1 - self._swimRate) * math.min(1, dt * 4)
		self._fishScale += (1 - self._fishScale) * math.min(1, dt * 6)
		self._loopAmp = math.min(1, self._loopAmp + dt / LOOP_SETTLE)
		self._theta += dt * self._thetaRate * (0.25 + 0.75 * smooth(self._loopAmp))
	end
	-- FishFactory integrates the swim phase itself, so the rate can change freely
	self._swimSpeed = self._swimRate * (1 + 0.6 * flick)

	-- in-cube pose (loop, optionally turned toward a look target)
	local pos, head = self:_loopPose()
	local lcf = CFrame.lookAt(pos, pos + head)
	if self._look then
		self._lookW = math.min(1, self._lookW + dt / 0.35)
	else
		self._lookW = math.max(0, self._lookW - dt / 0.5)
	end
	if self._lookW > 0 and self._lookLast then
		local target = self._cf:PointToObjectSpace(self._lookLast)
		local lp = pos * 0.35 -- drift toward the centre while looking so the nose never pokes out
		local dv = target - lp
		if dv.Magnitude > 0.05 then
			dv = dv.Unit
			local y = math.clamp(dv.Y, -0.5, 0.5)
			local hx, hz = dv.X, dv.Z
			local hl = math.sqrt(hx * hx + hz * hz)
			if hl < 0.05 then
				hx, hz = head.X, head.Z
				hl = math.sqrt(hx * hx + hz * hz)
			end
			if hl > 1e-3 then
				local k = math.sqrt(1 - y * y) / hl
				local dir = Vector3.new(hx * k, y, hz * k)
				lcf = lcf:Lerp(CFrame.lookAt(lp, lp + dir), smooth(self._lookW))
			end
		end
	end

	-- bank through turns
	local lv = lcf.LookVector
	local prev = self._prevLook
	if prev and dt > 0 then
		local turn = (prev.Z * lv.X - prev.X * lv.Z) / dt
		local goal = math.clamp(turn * 0.2, -0.45, 0.45)
		self._roll += (goal - self._roll) * math.min(1, dt * 7)
	end
	self._prevLook = lv
	self._fishLocal = lcf * CFrame.Angles(0, 0, self._roll)

	-- hanging bubbles drift up and wrap
	if self._hang > 0 then
		self._hang = math.max(0, self._hang - dt)
	else
		local top = self.size * 0.4
		local spread = self.size * 0.36
		for _, b in ipairs(self._bubbles) do
			b.y += b.speed * dt
			if b.y > top then
				b.y = -top
				b.x = (math.random() * 2 - 1) * spread
				b.z = (math.random() * 2 - 1) * spread
				b.speed = 0.25 + math.random() * 0.3
			end
		end
	end

	-- edge glint
	if self._pulseT then
		self._pulseT += dt
		local u = self._pulseT / PULSE_TIME
		if u >= 1 then
			self._pulseT = nil
			self._pulseK = 0
		else
			self._pulseK = (1 - u) * (1 - u)
		end
	end

	-- drips (world space, pooled, capped)
	local q = self._dripQueue
	if q > 0 then
		local n = math.min(q, 4)
		self._dripQueue = q - n
		for _ = 1, n do
			self:_spawnDrip()
		end
	end
	local drips = self._drips
	for i = 1, #drips do
		local d = drips[i]
		if d.active then
			d.age += dt
			if d.age >= d.life then
				d.active = false
				d.part.Transparency = 1
			else
				d.vy -= 34 * dt
				d.x += d.vx * dt
				d.y += d.vy * dt
				d.z += d.vz * dt
				local len = math.clamp(0.18 - d.vy * 0.05, 0.18, 1.3)
				local u = d.age / d.life
				d.part.Size = Vector3.new(d.w, len, d.w)
				d.part.CFrame = CFrame.new(d.x, d.y + len * 0.5, d.z)
				d.part.Transparency = 0.2 + 0.8 * u * u
			end
		end
	end

	self:_layout()
end

function CubeView:setWater(alpha)
	if self._dead then
		return
	end
	alpha = math.clamp(tonumber(alpha) or 0, 0, 1.3)
	self._water = alpha
	local a = math.min(alpha, 1)
	local last = self._waterApplied
	if math.abs(a - last) > 0.002 or ((a == 0 or a == 1) and a ~= last) then
		self._waterApplied = a
		CubeFactory.setAlpha(self._cube, a)
	end
	-- scale-in illusion: the water folds INWARD as it forms (a slightly larger, fainter volume
	-- contracts onto the cube); alpha > 1 reads as a small squash past the rest size
	if alpha <= 1 then
		self._waterScale = 1.22 - 0.22 * alpha
	else
		self._waterScale = 1 - (alpha - 1) * 0.9
	end
end

function CubeView:setSilhouette(alpha)
	if self._dead then
		return
	end
	alpha = math.clamp(tonumber(alpha) or 0, 0, 1)
	local last = self._silApplied
	if last == nil or math.abs(alpha - last) > 0.004 or ((alpha == 0 or alpha == 1) and alpha ~= last) then
		self._silApplied = alpha
		FishFactory.setSilhouette(self.fish, alpha)
	end
end

function CubeView:setFishTransparency(alpha)
	if self._dead then
		return
	end
	alpha = math.clamp(tonumber(alpha) or 0, 0, 1)
	local last = self._trApplied
	if last == nil or math.abs(alpha - last) > 0.004 or ((alpha == 0 or alpha == 1) and alpha ~= last) then
		self._trApplied = alpha
		FishFactory.setTransparency(self.fish, alpha)
	end
end

function CubeView:setSwim(rate, scale)
	if self._dead then
		return
	end
	self._swimRate = math.clamp(tonumber(rate) or 1, 0.1, 8)
	-- (phase 20) up to 16: a natural-sized creature can grow from its cube into a much bigger tank size
	self._fishScale = math.clamp(tonumber(scale) or 1, 0.05, 16)
end

function CubeView:setFishFree(cf)
	if self._dead then
		return
	end
	if cf then
		if not self._free then
			-- entering: blend when the target is close to where the fish already is, else snap
			local cur = self._fishCF
			if cur and (cur.Position - cf.Position).Magnitude <= self.size * 1.5 then
				self._freeFrom = cur
				self._freeW = 0
			else
				self._freeFrom = nil
				self._freeW = 1
			end
		end
		self._free = cf
	elseif self._free then
		-- leaving: from now on the fish is cube-relative, so the cube can be moved anywhere
		local from = self._free
		if self._freeW < 1 and self._freeFrom and self._fishCF then
			from = self._fishCF -- still blending in: leave from where the fish visibly is
		end
		self._freeLocal = self._cf:ToObjectSpace(from)
		self._free = nil
		self._freeFrom = nil
		self._freeW = 1
		self._theta = 0
		self._loopAmp = 0
		self._roll = 0
		self._prevLook = nil
	end
end

function CubeView:flick()
	if self._dead then
		return
	end
	self._flickT = 0
end

function CubeView:puff()
	if self._dead then
		return
	end
	if not self._puffT then
		self._puffT = 0
	end
end

function CubeView:lookAt(worldPos)
	if self._dead then
		return
	end
	self._look = worldPos
	if worldPos then
		self._lookLast = worldPos
	end
end

function CubeView:drip(strength)
	if self._dead then
		return
	end
	strength = math.clamp(tonumber(strength) or 0.5, 0, 1)
	self._dripQueue = math.min(MAX_DRIPS, self._dripQueue + math.floor(4 + 14 * strength + 0.5))
end

function CubeView:pulse()
	if self._dead then
		return
	end
	self._pulseT = 0
	self._pulseK = 1
end

function CubeView:hangBubbles(seconds)
	if self._dead then
		return
	end
	self._hang = math.max(self._hang, tonumber(seconds) or 0.12)
end

function CubeView:setScale(s)
	if self._dead then
		return
	end
	if type(s) == "number" then
		self._scale = math.clamp(s, 0.05, 4)
	elseif typeof(s) == "Vector3" then
		self._scale = s
	else
		self._scale = 1
	end
end

function CubeView:getScale()
	local s = self._scale
	if typeof(s) == "Vector3" then
		return (s.X + s.Y + s.Z) / 3
	end
	return tonumber(s) or 1
end

function CubeView:fishLength()
	return self._len
end

function CubeView:destroy()
	if self._dead then
		return
	end
	self._dead = true
	self._free = nil
	self._look = nil
	self._dripQueue = 0
	local model = self.model
	if model then
		pcall(function()
			model:Destroy()
		end)
	end
	self._rest = {}
	self._edges = {}
	self._bubbles = {}
	self._glints = {}
	self._drips = {}
end

return CubeView
