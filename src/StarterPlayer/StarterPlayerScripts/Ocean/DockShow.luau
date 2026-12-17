--!nonstrict
-- LIFT THE OCEAN! / DockShow (client). Everything that happens ON the pier:
-- the charge, the SLAM (impact -> pistons -> weights -> twin splashes), the brace while the
-- camera is under water, the breach of the living cube, lobbing it into the aquarium or
-- releasing it. (Training lives in TrainShow.)
--
-- Public API (see CONTRACT.md section 5):
--   DockShow.init()  DockShow.hooks  DockShow.beginCharge()  DockShow.setCharge(alpha)
--   DockShow.slam(info)  DockShow.breach(cube, info)  DockShow.dockTo(cube, slot, info)
--   DockShow.releaseCatch(cube)  DockShow.finish()  DockShow.cancel()  DockShow.trainRep()
--   DockShow.isBusy()
--   DockShow.contactCFrame()   CFrame on the spring pads' top midway between the two heads
--                              (X along the bar, Y up): where TidefitFX.Slam wants its origin
--   DockShow.barScale()        5 / 4.19: the scale of the slam bar models (and of FX.Slam)
--   DockShow.slamLevel()       level 1..15 of the barbell that is on the rack right now
--   Phase 9 (Bait Shop), see "THE FOOD ON THE CHAIN":
--   DockShow.setBait(bait | nil)   the food that is on the chain at the dock (the equipped food of
--                              the snapshot; nil = bare chain). bait = { id, name, color (hex), x, y,
--                              imageId | nil, atlasId | nil } (ReplicatedStorage.BaitCage.row(foodId))
--   DockShow.slam({ ..., bait = bait | nil })   the confirmed food of THIS slam: it plunges with the
--                              weights; nil (auto lift, 100x slam, bare chain) hides the cage for the slam
--   Phase 16 (no cage): what hangs on the chain is the bait itself, the 3D model the catch
--                              animation shows (ReplicatedStorage.Ocean.BaitModel); bait = nil (nothing
--                              equipped, a slam without food) shows the kit's plain pearl lure
--
--   Phase 10 (carrying the catch), see DockShow.handOver and `carry` in DockShow.dockTo:
--   DockShow.handOver() -> cube | nil   leaves the reveal WITHOUT docking or releasing: the avatar is
--                              free at once, the bar, the weights and the chains ease back to rest
--                              by themselves (as after finish()), the cube stays alive where it
--                              hangs and is returned: from now on the caller drives it (CarryView)
--   DockShow.dockTo(cube, slot, { ..., carry = true })   the cube comes from the player's hands,
--                              wherever he stands: no avatar, no weights; the camera leaves from
--                              the player's own view and comes back to it
--
-- The barbell is rebuilt by the server when the slam level changes (PierBuilder.setSlamLevel
-- bumps Station.Bar's Rev attribute): the rig is read again as soon as DockShow is idle.
--
-- Phase 18 (four plots): the whole show happens on the LOCAL PLAYER'S OWN LOT. The rig is read
-- from his pier (MyLot.waitPier: Workspace.Ocean.Piers.Pier<k>), and `L` below is MyLot.layout:
-- Config.layout with every position entry (feetMarker, cubeUp, tank, hatch ...) already moved to
-- that lot. A world X built from a lot-1 number goes through MyLot.point / MyLot.cframe.
--
-- How it is put together
--   * One state table `S`. Yielding choreography (slam / breach / dockTo / releaseCatch) only
--     WRITES STATE (bar pose, weight positions, cube CFrame, pose overlays) on a clock driven
--     by os.clock(), and is aborted by a generation token (S.gen).
--   * One render-step updater (priority Last) applies the state: phase drivers (charge / brace /
--     held), timed effect animations, cube, weights, chains, camera function.
--   * One Stepped handler moves the bar and writes the avatar's Motor6D.Transform in the same
--     step, so the hands and the bar are always rendered from the same state.
--   * The avatar is procedural: a base body pose is derived from the BAR HEIGHT (waist grip ->
--     overhead lock-out above the rack, waist grip -> folded slam follow-through below it),
--     choreography adds small overlays, the legs are solved so the feet stay planted, and the
--     arms are solved with a two-bone IK so the hands sit on the bar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local CameraRig = require(script.Parent:WaitForChild("CameraRig"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))
local Chain = require(script.Parent:WaitForChild("Chain"))
local MyLot = require(script.Parent:WaitForChild("MyLot"))

local L = MyLot.layout -- Config.layout on the local player's lot (positions moved, sizes as they are)
local TIMING = Config.tuning.timing

local DockShow = {}
DockShow.hooks = {}

local player = Players.LocalPlayer

----------------------------------------------------------------------------------------
-- constants
----------------------------------------------------------------------------------------
local BIND_NAME = "OceanDockShow"
local IDENT = CFrame.new()
local UP = Vector3.new(0, 1, 0)
local XAXIS = Vector3.new(1, 0, 0)
local ZAXIS = Vector3.new(0, 0, 1)
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- stands a cylinder (axis = local X) on end
local SIDES = { "L", "R" }
local SIGN = { L = -1, R = 1 }

local HIT_STOP = 0.05 -- seconds the impact frame is held
local BAR_SCALE = (L.padX or 5) / 4.19 -- slam bar models: heads at +-4.19 sit over the pads at +-padX
local REAL_SPIN = 0.1 -- share of the plate roll a sculpted slam bar keeps (its heads must stay upright)
local REST_SLACK = 0.14 -- chain sag while idle
local PARK_DEPTH = 16 -- weights wait this far under the surface during the dive

local ORANGE = Color3.fromRGB(255, 140, 40)
local HOT = Color3.fromRGB(255, 234, 176)
local WHITE = Color3.fromRGB(255, 255, 255)
local AQUA = Color3.fromRGB(120, 226, 240)
local FOAM = Color3.fromRGB(228, 250, 255)
local DUST = Color3.fromRGB(236, 222, 196)
local NAVY = Color3.fromRGB(20, 40, 90)

----------------------------------------------------------------------------------------
-- easing helpers
----------------------------------------------------------------------------------------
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

local function easeOutBack(t)
	t = clamp01(t)
	local c1 = 1.70158
	local c3 = c1 + 1
	local u = t - 1
	return 1 + c3 * u * u * u + c1 * u * u
end

-- 1 at t = 0 with zero slope, then a decaying oscillation around 0 (overshoot + settle)
local function damped(t, k, w)
	return math.exp(-k * t) * (math.cos(w * t) + (k / w) * math.sin(w * t))
end

----------------------------------------------------------------------------------------
-- pose system: a pose is a table of named body parameters (radians / studs)
----------------------------------------------------------------------------------------
local FIELDS = {
	"squat", -- thigh flexion; knees and ankles are solved so the feet stay planted
	"lean", -- pelvis pitch forward
	"fold", -- waist pitch forward (negative = arched back)
	"twist", -- waist yaw (+ = toward the avatar's left)
	"head", -- neck pitch (+ = look up)
	"headYaw", -- neck yaw
	"rise", -- extra root height (hop)
	"sway", -- root sideways shift
	"stance", -- legs apart
	"armPitch", -- free arms (used while the hands are off the bar)
	"armBend",
	"armOut",
}

local function newPose(values)
	local p = {}
	for _, f in ipairs(FIELDS) do
		p[f] = (values and values[f]) or 0
	end
	return p
end

local function mixPose(out, a, b, t)
	for _, f in ipairs(FIELDS) do
		local x = a[f]
		out[f] = x + (b[f] - x) * t
	end
end

local function clearPose(p)
	for _, f in ipairs(FIELDS) do
		p[f] = 0
	end
end

local function copyPose(p)
	return newPose(p)
end

local function scalePose(out, from, k)
	for _, f in ipairs(FIELDS) do
		out[f] = from[f] * k
	end
end

local POSE = {
	-- relaxed, hands off the bar
	stand = newPose({ armPitch = 0.06, armBend = 0.14, armOut = 0.06 }),
	-- ready: bar on the rack at waist height, hips back, flat back
	grip = newPose({ squat = 0.36, lean = 0.10, fold = 0.30, head = 0.22, stance = 0.07 }),
	-- overhead lock-out
	overhead = newPose({ squat = 0.0, lean = -0.03, fold = -0.12, head = 0.26, stance = 0.09 }),
	-- slam follow-through: knees bent, torso folded over the bar
	slam = newPose({ squat = 0.92, lean = 0.25, fold = 0.62, head = 0.50, stance = 0.12 }),
}

local scratchPose = newPose()

----------------------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------------------
local S = {
	inited = false,
	initing = false,
	bound = false,
	gen = 0, -- generation token: bumped by cancel / finish / a new sequence
	phase = "idle", -- idle | charge | slam | brace | breach | held | dock | release | post | finish

	rig = nil, -- cached instances + rest values (see buildRig)
	geom = nil, -- bar path numbers
	fx = nil, -- Folder under OceanLocal
	extras = nil, -- drum ribs + plate trails that follow the bar
	em = {}, -- pooled particle emitters
	chains = {},
	chainLast = { L = {}, R = {} },
	pathBuf = { L = {}, R = {} },

	bar = { pos = Vector3.new(0, 0, 0), yaw = 0, tilt = 0, spin = 0 },
	barLive = false,
	barShown = IDENT, -- bar frame (without the roll) that is currently on screen
	drum = 0,

	w = {
		L = { mode = "rest", pos = Vector3.new(0, 0, 0), rot = IDENT, shown = nil },
		R = { mode = "rest", pos = Vector3.new(0, 0, 0), rot = IDENT, shown = nil },
	},
	rack = 0, -- rack hooks: 0 = under the shaft, 1 = retracted
	rackT = 0,
	chainDirect = 0, -- 0 = via the guide rollers, 1 = straight from sleeve to weight
	chainSlack = REST_SLACK,
	chainScroll = 0,
	chainSpeed = 0,

	anims = {},
	transient = {},

	cube = nil, -- cube currently held on the chains
	cubeCF = nil,
	docked = nil, -- delivered cube: its fish swims in the tank until the Controller destroys it
	dockedAt = 0,
	nextDrip = 0,

	charge = 0,
	chargeShown = 0,
	braceT0 = 0,
	heldT0 = 0,
	camFn = nil,

	av = {
		active = false,
		rig = nil,
		base = IDENT,
		yaw = 0,
		grip = 0,
		standW = 0,
		add = newPose(),
		animate = nil,
		wasAnchored = false,
		controlsOff = false,
	},
	avRig = nil,
	controls = nil,

	warnAt = 0,
}

local hardRestore -- forward declaration (defined with the sequence helpers)

----------------------------------------------------------------------------------------
-- local instances, timed animations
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

local function fxFolder()
	local f = S.fx
	if not f or not f.Parent then
		f = Instance.new("Folder")
		f.Name = "DockShowFx"
		f.Parent = localFolder()
		S.fx = f
	end
	return f
end

local function fxPart(name, size, cf, color, material, transparency)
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
	p.Parent = fxFolder()
	return p
end

local function transient(inst)
	S.transient[inst] = true
	return inst
end

local function discard(inst)
	S.transient[inst] = nil
	inst:Destroy()
end

-- animate(duration, fn(alpha, elapsed), done?, delay?, kind?)   kind "scene" (default) | "fx"
local function animate(dur, fn, done, delay, kind)
	local a = {
		t0 = os.clock() + (delay or 0),
		dur = math.max(dur, 0.001),
		fn = fn,
		done = done,
		kind = kind or "scene",
	}
	table.insert(S.anims, a)
	return a
end

local function clearAnims(kind)
	local list = S.anims
	for i = #list, 1, -1 do
		if kind == nil or list[i].kind == kind then
			table.remove(list, i)
		end
	end
end

local function stepAnims(now)
	local list = S.anims
	for i = #list, 1, -1 do
		local a = list[i]
		if a and now >= a.t0 then
			local k = math.min(1, (now - a.t0) / a.dur)
			a.fn(k, now - a.t0)
			if k >= 1 then
				local idx = table.find(list, a)
				if idx then
					table.remove(list, idx)
				end
				if a.done then
					a.done()
				end
			end
		end
	end
end

local function hook(name, ...)
	local hooks = DockShow.hooks
	local fn = hooks and hooks[name]
	if type(fn) ~= "function" then
		return
	end
	local args = table.pack(...)
	task.spawn(function()
		local ok, err = pcall(fn, table.unpack(args, 1, args.n))
		if not ok then
			warn("[DockShow] hook " .. name .. " failed: " .. tostring(err))
		end
	end)
end

-- the cube belongs to another module: call it defensively
local cubeWarned = {}
local function cubeCall(cube, method, ...)
	local fn = cube[method]
	if type(fn) ~= "function" then
		return false, nil
	end
	local ok, res = pcall(fn, cube, ...)
	if not ok then
		if not cubeWarned[method] then
			cubeWarned[method] = true
			warn("[DockShow] cube:" .. method .. " failed: " .. tostring(res))
		end
		return false, nil
	end
	return true, res
end

local function cubeCorner(cube, cf, side)
	local ok, v = cubeCall(cube, "topCorner", side)
	if ok and typeof(v) == "Vector3" then
		return v
	end
	local half = (tonumber(cube.size) or 3) * 0.5
	return cf:PointToWorldSpace(Vector3.new(SIGN[side] * half, half, 0))
end

local function cubeSize(cube)
	return tonumber(cube.size) or 3
end

----------------------------------------------------------------------------------------
-- pooled particle emitters (default texture)
----------------------------------------------------------------------------------------
local EMITTERS = {
	spark = {
		Color = ColorSequence.new(HOT, ORANGE),
		Size = NumberSequence.new(0.45, 0),
		Transparency = NumberSequence.new(0, 0.7),
		Lifetime = NumberRange.new(0.22, 0.5),
		Speed = NumberRange.new(16, 34),
		SpreadAngle = Vector2.new(75, 75),
		Acceleration = Vector3.new(0, -70, 0),
		Drag = 1.5,
		LightEmission = 1,
		Rotation = NumberRange.new(0, 360),
	},
	dust = {
		Color = ColorSequence.new(DUST),
		Size = NumberSequence.new(0.8, 2.6),
		Transparency = NumberSequence.new(0.45, 1),
		Lifetime = NumberRange.new(0.35, 0.7),
		Speed = NumberRange.new(5, 11),
		SpreadAngle = Vector2.new(88, 88),
		Acceleration = Vector3.new(0, 2, 0),
		Drag = 3,
		LightEmission = 0,
		Rotation = NumberRange.new(0, 360),
	},
	drops = {
		Color = ColorSequence.new(WHITE, AQUA),
		Size = NumberSequence.new(0.5, 0.12),
		Transparency = NumberSequence.new(0.05, 0.8),
		Lifetime = NumberRange.new(0.5, 0.95),
		Speed = NumberRange.new(20, 38),
		SpreadAngle = Vector2.new(22, 22),
		Acceleration = Vector3.new(0, -75, 0),
		Drag = 0.5,
		LightEmission = 0.3,
		Rotation = NumberRange.new(0, 360),
	},
	puff = {
		Color = ColorSequence.new(WHITE, DUST),
		Size = NumberSequence.new(0.4, 1.2),
		Transparency = NumberSequence.new(0.3, 1),
		Lifetime = NumberRange.new(0.25, 0.45),
		Speed = NumberRange.new(3, 7),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, 3, 0),
		Drag = 4,
		LightEmission = 0.2,
		Rotation = NumberRange.new(0, 360),
	},
}

-- key = unique name (e.g. "sparkL"), kind = entry of EMITTERS
local function getEmitter(key, kind)
	local rec = S.em[key]
	if rec and rec.host.Parent then
		return rec
	end
	local props = EMITTERS[kind or key]
	if not props then
		return nil
	end
	local host = fxPart("Emitter_" .. key, Vector3.new(0.2, 0.2, 0.2), CFrame.new(L.feetMarker), WHITE, nil, 1)
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Rate = 0
	for prop, value in pairs(props) do
		e[prop] = value
	end
	e.Parent = host
	rec = { host = host, e = e }
	S.em[key] = rec
	return rec
end

local function emit(key, kind, pos, count)
	local rec = getEmitter(key, kind)
	if not rec then
		return
	end
	rec.host.CFrame = CFrame.new(pos)
	rec.e:Emit(math.max(1, math.floor(count)))
end

----------------------------------------------------------------------------------------
-- rig discovery (server-built instances; everything is cached with its rest values)
----------------------------------------------------------------------------------------
local function waitChild(parent, name, timeout)
	if not parent then
		return nil
	end
	local child = parent:WaitForChild(name, timeout)
	if not child then
		warn("[DockShow] " .. name .. " not found under " .. parent:GetFullName())
	end
	return child
end

-- world CFrame + size of a BasePart or Model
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
	return math.abs(cf.RightVector:Dot(dir)) * size.X
		+ math.abs(cf.UpVector:Dot(dir)) * size.Y
		+ math.abs(cf.LookVector:Dot(dir)) * size.Z
end

-- which local axis of a part points along `dir`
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

local function buildRig()
	-- the local player's own pier (it exists once the server has built the world; never waits forever)
	local pier, lot = MyLot.waitPier(40)
	if not pier then
		warn("[DockShow] Pier" .. tostring(lot) .. " not found under Workspace.Ocean.Piers")
		return nil
	end
	local station = waitChild(pier, "Station", 10)
	if not station then
		return nil
	end
	local barModel = waitChild(station, "Bar", 10)
	if not barModel or not barModel:IsA("Model") then
		warn("[DockShow] Station.Bar is missing or is not a Model")
		return nil
	end
	waitChild(barModel, "Shaft", 5)
	local realBar = barModel:GetAttribute("Real") == true

	local rest = barModel:GetPivot()
	local restFrame = CFrame.new(rest.Position)
	local rig = {
		pier = pier,
		lot = lot,
		station = station,
		bar = {
			model = barModel,
			rest = rest,
			restFrame = restFrame,
			restRot = rest - rest.Position,
			chainLocal = {},
			sleeve = {},
			plateX = {},
			plateR = 0,
			real = realBar, -- the owner's slam bar model is inside (no drum ribs, almost no roll)
			spinK = realBar and REAL_SPIN or 1,
			level = tonumber(barModel:GetAttribute("Level")) or 1,
			rev = barModel:GetAttribute("Rev"),
		},
		pads = {},
		padX = {},
		pistons = {},
		latches = {},
		rollers = {},
		guides = {},
		weights = {},
		rackBits = {},
	}

	local plateR = 0
	for _, side in ipairs(SIDES) do
		local sign = SIGN[side]

		-- bar: sleeve drum + chain exit + plate
		local sleeve = waitChild(barModel, "Sleeve" .. side, 3)
		local info = { center = Vector3.new(sign * (L.barHalfSleeve + 0.9), 0, 0), radius = 0.42, length = 0.8 }
		local chainWorld = nil
		if sleeve then
			local att = sleeve:FindFirstChild("Chain")
			if att and att:IsA("Attachment") then
				chainWorld = att.WorldPosition
			end
			local cf, size = boxOf(sleeve)
			if cf then
				info.center = restFrame:PointToObjectSpace(cf.Position)
				info.length = math.max(0.3, extentAlong(cf, size, XAXIS))
				info.radius = math.max(0.15, math.max(extentAlong(cf, size, UP), extentAlong(cf, size, ZAXIS)) * 0.5)
			end
		end
		rig.bar.sleeve[side] = info
		if chainWorld then
			rig.bar.chainLocal[side] = restFrame:PointToObjectSpace(chainWorld)
		else
			rig.bar.chainLocal[side] = info.center + Vector3.new(0, -info.radius * 0.7, -info.radius * 0.7)
		end

		local plate = barModel:FindFirstChild("Plate" .. side)
		local pcf, psize = boxOf(plate)
		if pcf then
			rig.bar.plateX[side] = restFrame:PointToObjectSpace(pcf.Position).X
			plateR = math.max(plateR, math.max(extentAlong(pcf, psize, UP), extentAlong(pcf, psize, ZAXIS)) * 0.5)
		else
			rig.bar.plateX[side] = sign * L.barHalfSleeve
		end

		-- spring pad
		local pad = waitChild(station, "Pad" .. side, 3)
		rig.padX[side] = MyLot.point(Vector3.new(sign * L.padX, 0, 0)).X
		if pad then
			local rec = { cap = nil, springs = {}, topY = nil }
			local cap = pad:FindFirstChild("Cap")
			if isPV(cap) then
				rec.cap = { inst = cap, rest = cap:GetPivot() }
				local cf, size = boxOf(cap)
				if cf then
					rec.topY = cf.Position.Y + extentAlong(cf, size, UP) * 0.5
					rig.padX[side] = cf.Position.X
				end
			end
			local spring = pad:FindFirstChild("Spring")
			if spring and spring:IsA("BasePart") then
				local axis = mainAxis(spring.CFrame, UP)
				local height = axisLength(spring.Size, axis)
				if height > 0.05 then
					table.insert(rec.springs, {
						mode = "scale",
						part = spring,
						cf = spring.CFrame,
						size = spring.Size,
						axis = axis,
						height = height,
					})
				end
			elseif spring then
				-- accordion made of several parts: each one sinks in proportion to its height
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
			rig.pads[side] = rec
		end

		-- piston rod
		local piston = waitChild(station, "Piston" .. side, 3)
		if piston and piston:IsA("BasePart") then
			local axis = mainAxis(piston.CFrame, ZAXIS)
			rig.pistons[side] = {
				part = piston,
				cf = piston.CFrame,
				size = piston.Size,
				color = piston.Color,
				material = piston.Material,
				axis = axis,
				len = axisLength(piston.Size, axis),
			}
		end

		-- rail latch
		local rail = waitChild(station, "Rail" .. side, 3)
		local latch = rail and rail:FindFirstChild("Latch")
		if isPV(latch) then
			-- hinge on the end that is farther from the weight; the near end flips up and away
			local restCF = latch:GetPivot()
			local hinge = restCF.Position
			local sign = 1
			local cf, size = boxOf(latch)
			if cf then
				local zHalf = extentAlong(cf, size, ZAXIS) * 0.5
				if cf.Position.Z < L.railZ then
					hinge = cf.Position + Vector3.new(0, 0, -zHalf)
					sign = -1
				else
					hinge = cf.Position + Vector3.new(0, 0, zHalf)
				end
			end
			rig.latches[side] = { inst = latch, rest = restCF, hinge = hinge, sign = sign }
		end

		-- deck guide rollers
		local guide = waitChild(station, "Guide" .. side, 3)
		local guidePos = MyLot.point(Vector3.new(sign * L.padX, L.guideY, L.guideZ))
		if guide then
			local a = guide:FindFirstChild("RollerA")
			local b = guide:FindFirstChild("RollerB")
			if isPV(a) and isPV(b) then
				local ra = a:GetPivot()
				local rb = b:GetPivot()
				local dir = ra.Position - rb.Position
				if dir.Magnitude > 0.01 then
					dir = dir.Unit
				else
					dir = UP
				end
				rig.rollers[side] = { a = { inst = a, rest = ra }, b = { inst = b, rest = rb }, dir = dir }
				guidePos = (ra.Position + rb.Position) * 0.5
			end
		end
		rig.guides[side] = guidePos

		-- weight
		local weight = waitChild(station, "Weight" .. side, 3)
		local wrec = {
			model = nil,
			rest = MyLot.cframe(CFrame.new(sign * L.padX, L.weightRestY, L.railZ)),
			restRot = IDENT,
			topLocal = Vector3.new(0, L.weightSize.Y * 0.5, 0),
			half = L.weightSize.Y * 0.5,
		}
		if weight and weight:IsA("Model") then
			wrec.model = weight
			wrec.rest = weight:GetPivot()
			wrec.restRot = wrec.rest - wrec.rest.Position
			local cf, size = boxOf(weight)
			if cf then
				wrec.half = math.clamp(extentAlong(cf, size, UP) * 0.5, 0.3, 3)
				wrec.topLocal = Vector3.new(0, wrec.half, 0)
			end
			local core = weight.PrimaryPart or weight:FindFirstChild("Core")
			local att = core and core:FindFirstChild("ChainTop")
			if att and att:IsA("Attachment") then
				wrec.topLocal = wrec.rest:PointToObjectSpace(att.WorldPosition)
			end
		end
		rig.weights[side] = wrec
	end

	if plateR < 0.5 or plateR > 3.2 then
		plateR = L.plateRadius
	end
	rig.bar.plateR = plateR

	-- rack hooks / lips under the shaft (every "RackL..." / "RackR..." part except the posts
	-- themselves): they slide back once the bar is lifted so the slam can pass through
	for _, child in ipairs(station:GetChildren()) do
		if child:IsA("BasePart") then
			local name = child.Name
			local head = string.sub(name, 1, 5)
			if #name > 5 and (head == "RackL" or head == "RackR") then
				table.insert(rig.rackBits, { part = child, rest = child.CFrame })
			end
		end
	end

	-- bar path numbers
	local G = {}
	G.barX = rest.Position.X
	G.restY = rest.Position.Y
	G.barZ = rest.Position.Z
	local padTop, n = 0, 0
	for _, side in ipairs(SIDES) do
		local pad = rig.pads[side]
		if pad and pad.topY then
			padTop = padTop + pad.topY
			n = n + 1
		end
	end
	G.padTop = (n > 0) and (padTop / n) or L.padTopY
	if math.abs(G.padTop - L.padTopY) > 0.6 then
		G.padTop = L.padTopY
	end
	-- where the plates really touch the pads (so they never sink through them)
	G.contactY = math.min(G.padTop + plateR, G.restY - 0.25)
	G.lowY = G.contactY - L.padCompress
	G.topY = L.barOverheadY - 0.7
	G.topZ = L.feetMarker.Z - 0.15
	rig.geom = G
	return rig
end

local function rigAlive()
	local rig = S.rig
	-- (phase 18) a rig read from another lot (the server named ours late) is not ours: read again
	return rig ~= nil and rig.bar.model:IsDescendantOf(Workspace) and rig.lot == MyLot.now()
end

----------------------------------------------------------------------------------------
-- scene appliers (all exact at their rest argument)
----------------------------------------------------------------------------------------
local function applyPad(side, c)
	local pad = S.rig.pads[side]
	if not pad then
		return
	end
	if pad.cap then
		if c == 0 then
			pad.cap.inst:PivotTo(pad.cap.rest)
		else
			pad.cap.inst:PivotTo(pad.cap.rest + Vector3.new(0, -c, 0))
		end
	end
	for _, sp in ipairs(pad.springs) do
		if c == 0 then
			sp.part.Size = sp.size
			sp.part.CFrame = sp.cf
		elseif sp.mode == "scale" then
			local f = math.clamp((sp.height - c) / sp.height, 0.2, 1.6)
			local across = 1 + 0.3 * (1 - f)
			sp.part.Size = scaledSize(sp.size, sp.axis, f, across)
			sp.part.CFrame = sp.cf + Vector3.new(0, -sp.height * (1 - f) * 0.5, 0)
		else
			sp.part.CFrame = sp.cf + Vector3.new(0, -c * sp.frac, 0)
		end
	end
end

-- pad compression (studs) `tau` seconds after the plates land: held during the hit-stop,
-- then released as a damped spring that overshoots above rest and settles
local function padCompressAt(tau)
	if tau < 0 then
		return 0
	elseif tau < HIT_STOP then
		return L.padCompress
	end
	return L.padCompress * damped(tau - HIT_STOP, 7, 20)
end

local function applyPiston(side, stretch, glow)
	local p = S.rig.pistons[side]
	if not p then
		return
	end
	if stretch <= 0 and glow <= 0 then
		p.part.Size = p.size
		p.part.CFrame = p.cf
		p.part.Material = p.material
		p.part.Color = p.color
		return
	end
	p.part.Size = scaledSize(p.size, p.axis, 1 + stretch, 1 - 0.2 * math.min(1, stretch))
	p.part.CFrame = p.cf + Vector3.new(0, 0, -p.len * stretch * 0.5) -- grows toward the water
	p.part.Material = Enum.Material.Neon
	p.part.Color = p.color:Lerp(HOT, clamp01(glow))
end

local function applyLatch(side, angle)
	local l = S.rig.latches[side]
	if not l then
		return
	end
	if angle == 0 then
		l.inst:PivotTo(l.rest)
	else
		l.inst:PivotTo(CFrame.new(l.hinge) * CFrame.Angles(angle * l.sign, 0, 0) * CFrame.new(-l.hinge) * l.rest)
	end
end

local function applyRollers(side, spread)
	local r = S.rig.rollers[side]
	if not r then
		return
	end
	if spread == 0 then
		r.a.inst:PivotTo(r.a.rest)
		r.b.inst:PivotTo(r.b.rest)
	else
		r.a.inst:PivotTo(r.a.rest + r.dir * spread)
		r.b.inst:PivotTo(r.b.rest - r.dir * spread)
	end
end

-- r = 0 hooks under the shaft (exact rest) .. 1 slid back out of the bar's way
local function applyRack(r)
	for _, bit in ipairs(S.rig.rackBits) do
		if r == 0 then
			bit.part.CFrame = bit.rest
		else
			bit.part.CFrame = bit.rest + Vector3.new(0, 0, 0.95 * r)
		end
	end
end

local function updateBarExtras(frame)
	local ex = S.extras
	if not ex then
		return
	end
	local rig = S.rig
	local angle = S.drum + S.bar.spin
	for _, rib in ipairs(ex.ribs) do
		local info = rig.bar.sleeve[rib.side]
		rib.part.CFrame = frame
			* CFrame.new(info.center)
			* CFrame.Angles(angle + rib.angle, 0, 0)
			* CFrame.new(0, info.radius + 0.03, 0)
	end
	for _, rec in ipairs(ex.trails) do
		rec.part.CFrame = frame * CFrame.new(rec.x, 0, 0)
	end
end

local function setTrail(level)
	local ex = S.extras
	if not ex then
		return
	end
	local q = math.floor(clamp01(level) * 10 + 0.5)
	if q == ex.trailLevel then
		return
	end
	ex.trailLevel = q
	for _, rec in ipairs(ex.trails) do
		rec.trail.Enabled = q > 0
		if q > 0 then
			rec.trail.Transparency = NumberSequence.new(1 - 0.07 * q, 1)
		end
	end
end

local function buildBarExtras()
	local rig = S.rig
	local ex = { ribs = {}, trails = {}, trailLevel = 0 }
	for _, side in ipairs(SIDES) do
		local info = rig.bar.sleeve[side]
		-- two raised ribs on each sleeve drum make its spin readable (primitive bar only)
		for n = 1, (rig.bar.real and 0 or 2) do
			local rib = fxPart(
				"DrumRib",
				Vector3.new(math.max(0.3, info.length * 0.8), 0.12, 0.2),
				IDENT,
				ORANGE,
				Enum.Material.SmoothPlastic,
				0
			)
			table.insert(ex.ribs, { part = rib, side = side, angle = (n - 1) * math.pi })
		end
		-- an invisible follower on each plate carries a Trail (the slam streak)
		local follower = fxPart("PlateTrail", Vector3.new(0.2, 0.2, 0.2), IDENT, WHITE, nil, 1)
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, rig.bar.plateR, 0)
		a0.Parent = follower
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, -rig.bar.plateR, 0)
		a1.Parent = follower
		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Lifetime = 0.16
		trail.MinLength = 0.05
		trail.LightEmission = 0.6
		trail.Color = ColorSequence.new(HOT, ORANGE)
		trail.Transparency = NumberSequence.new(0.6, 1)
		trail.Enabled = false
		trail.Parent = follower
		table.insert(ex.trails, { part = follower, trail = trail, x = rig.bar.plateX[side] })
	end
	S.extras = ex
end

-- writes the bar model from S.bar (called from Stepped, together with the avatar)
local function applyBar()
	local rig = S.rig
	local b = S.bar
	local frame = CFrame.new(b.pos) * CFrame.Angles(0, b.yaw, 0) * CFrame.Angles(0, 0, b.tilt)
	S.barShown = frame
	rig.bar.model:PivotTo(frame * CFrame.Angles(b.spin * rig.bar.spinK, 0, 0) * rig.bar.restRot)
	updateBarExtras(frame)
end

local function restoreBar()
	local rig = S.rig
	local b = S.bar
	S.barLive = false
	b.pos = rig.bar.rest.Position
	b.yaw = 0
	b.tilt = 0
	b.spin = 0
	S.barShown = rig.bar.restFrame
	rig.bar.model:PivotTo(rig.bar.rest)
	updateBarExtras(rig.bar.restFrame)
end

-- world point on the authored bar path for a given bar height:
-- over the rack up to waist height, then curving back over the shoulders toward lock-out
local function barPosAt(y)
	local G = S.geom
	local u = clamp01((y - G.restY) / math.max(0.1, G.topY - G.restY))
	return Vector3.new(G.barX, y, G.barZ + (G.topZ - G.barZ) * u * u)
end

local function applyWeights()
	local rig = S.rig
	local cube = S.cube
	local ccf = S.cubeCF
	for _, side in ipairs(SIDES) do
		local W = S.w[side]
		if W.mode ~= "rest" then
			local rw = rig.weights[side]
			if W.mode == "pod" and cube and ccf then
				-- clamp onto the cube's top edge
				local corner = cubeCorner(cube, ccf, side)
				W.pos = corner + ccf.UpVector * (rw.half - 0.35) + ccf.RightVector * (SIGN[side] * 0.3)
				W.rot = ccf - ccf.Position
			end
			local pivot = CFrame.new(W.pos) * W.rot * rw.restRot
			W.shown = pivot
			if rw.model then
				rw.model:PivotTo(pivot)
			end
		end
	end
end

local function updateChains(force)
	local rig = S.rig
	for _, side in ipairs(SIDES) do
		local chain = S.chains[side]
		if chain then
			local rw = rig.weights[side]
			local W = S.w[side]
			local a = S.barShown:PointToWorldSpace(rig.bar.chainLocal[side])
			local c = (W.shown or rw.rest):PointToWorldSpace(rw.topLocal)
			local b = rig.guides[side]
			if S.chainDirect > 0 then
				b = b:Lerp((a + c) * 0.5, clamp01(S.chainDirect))
			end
			local last = S.chainLast[side]
			if
				force
				or a ~= last.a
				or b ~= last.b
				or c ~= last.c
				or S.chainSlack ~= last.slack
				or S.chainScroll ~= last.scroll
			then
				last.a = a
				last.b = b
				last.c = c
				last.slack = S.chainSlack
				last.scroll = S.chainScroll
				local buf = S.pathBuf[side]
				buf[1] = a
				buf[2] = b
				buf[3] = c
				chain:setSlack(S.chainSlack)
				chain:setOffset(S.chainScroll)
				chain:setPath(buf)
			end
		end
	end
end

-- true when the server has rebuilt the barbell since the rig was read (a new slam level)
local function rigStale()
	local rig = S.rig
	if not rig or not rig.bar.model.Parent then
		return false
	end
	return rig.bar.model:GetAttribute("Rev") ~= rig.bar.rev
end

-- Reads the station again after the server rebuilt the barbell: new rest height, head radius,
-- chain exits, rack hooks. Only while idle (everything is at rest then, and rest poses are
-- what buildRig reads). The chains, the emitters and the avatar are left alone.
local function refreshRig()
	if not S.inited or S.refreshing or S.phase ~= "idle" or S.av.active or not rigAlive() then
		return false
	end
	S.refreshing = true
	local ok, rig = pcall(buildRig)
	S.refreshing = false
	if not ok or not rig then
		if not ok then
			warn("[DockShow] could not re-read the station: " .. tostring(rig))
		end
		return false
	end
	if not S.inited or S.phase ~= "idle" or S.av.active then
		return false -- something started while buildRig was waiting: try again later
	end
	local ex = S.extras
	S.extras = nil
	if ex then
		for _, rib in ipairs(ex.ribs) do
			rib.part:Destroy()
		end
		for _, rec in ipairs(ex.trails) do
			rec.part:Destroy()
		end
	end
	S.rig = rig
	S.geom = rig.geom
	S.barShown = rig.bar.restFrame
	S.bar.pos = rig.bar.rest.Position
	S.bar.yaw = 0
	S.bar.tilt = 0
	S.bar.spin = 0
	S.barLive = false
	for _, side in ipairs(SIDES) do
		local rw = rig.weights[side]
		local W = S.w[side]
		W.mode = "rest"
		W.pos = rw.rest.Position
		W.rot = IDENT
		W.shown = rw.rest
	end
	S.rack = 0
	S.rackT = 0
	buildBarExtras()
	updateBarExtras(rig.bar.restFrame)
	updateChains(true)
	return true
end

-- pads, pistons, latches, rollers, weights and chain settings back to rest (exact)
local function restoreScene()
	local rig = S.rig
	if not rig then
		return
	end
	for _, side in ipairs(SIDES) do
		applyPad(side, 0)
		applyPiston(side, 0, 0)
		applyLatch(side, 0)
		applyRollers(side, 0)
		local rw = rig.weights[side]
		local W = S.w[side]
		W.mode = "rest"
		W.pos = rw.rest.Position
		W.rot = IDENT
		W.shown = rw.rest
		if rw.model then
			rw.model:PivotTo(rw.rest)
		end
	end
	S.rack = 0
	S.rackT = 0
	applyRack(0)
	S.chainDirect = 0
	S.chainSlack = REST_SLACK
	S.chainSpeed = 0
end

-- weights leave the cube (or the deep) and reel back onto their rails
local function returnWeights(dur)
	local rig = S.rig
	local from = {}
	for _, side in ipairs(SIDES) do
		local W = S.w[side]
		W.mode = "free"
		from[side] = { pos = W.pos, rot = W.rot }
	end
	local direct0 = S.chainDirect
	animate(dur, function(k)
		local e = easeInOutCubic(k)
		for _, side in ipairs(SIDES) do
			local W = S.w[side]
			local restPos = rig.weights[side].rest.Position
			W.pos = from[side].pos:Lerp(restPos, e) + Vector3.new(0, 1.2 * math.sin(math.pi * e), 0)
			W.rot = from[side].rot:Lerp(IDENT, e)
		end
		S.chainDirect = direct0 * (1 - e)
	end, function()
		for _, side in ipairs(SIDES) do
			local rw = rig.weights[side]
			local W = S.w[side]
			W.mode = "rest"
			W.pos = rw.rest.Position
			W.rot = IDENT
			W.shown = rw.rest
			if rw.model then
				rw.model:PivotTo(rw.rest)
			end
			applyLatch(side, 0)
			applyRollers(side, 0)
		end
		S.chainDirect = 0
		S.chainSlack = REST_SLACK
		Sfx.play("clack", { pitch = 0.85 })
	end)
end

----------------------------------------------------------------------------------------
-- avatar
----------------------------------------------------------------------------------------
local JOINT_KEYS = {
	Root = "root",
	RootJoint = "root",
	Waist = "waist",
	Neck = "neck",
	RightShoulder = "rsh",
	LeftShoulder = "lsh",
	["Right Shoulder"] = "rsh",
	["Left Shoulder"] = "lsh",
	RightElbow = "rel",
	LeftElbow = "lel",
	RightWrist = "rwr",
	LeftWrist = "lwr",
	RightHip = "rhip",
	LeftHip = "lhip",
	["Right Hip"] = "rhip",
	["Left Hip"] = "lhip",
	RightKnee = "rknee",
	LeftKnee = "lknee",
	RightAnkle = "rank",
	LeftAnkle = "lank",
}

-- joint lookup + limb measurements for a character (cached per character)
local function getRig(char)
	local cached = S.avRig
	if cached and cached.char == char and cached.hrp.Parent then
		return cached
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp or not hrp:IsA("BasePart") then
		return nil
	end
	local r = {
		char = char,
		hum = hum,
		hrp = hrp,
		r15 = hum.RigType == Enum.HumanoidRigType.R15,
		j = {},
	}
	for _, d in ipairs(char:GetDescendants()) do
		-- newer avatars use AnimationConstraint joints; they expose the same Transform/C0/C1/Part0/Part1
		if d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
			local key = JOINT_KEYS[d.Name]
			if key and not r.j[key] and d.Part0 and d.Part1 then
				local c0 = d.C0
				local rot = c0 - c0.Position
				r.j[key] = {
					m = d,
					c0 = c0,
					c1 = d.C1,
					c1inv = d.C1:Inverse(),
					c0p = c0.Position,
					rot = rot,
					rotInv = rot:Inverse(),
				}
			end
		end
	end

	local j = r.j
	r.thigh = 0.82
	r.shin = 0.93
	if j.rhip and j.rknee then
		local v = math.abs(j.rknee.c0p.Y - j.rhip.c1.Position.Y)
		if v > 0.2 and v < 4 then
			r.thigh = v
		end
	end
	if j.rknee and j.rank then
		local v = math.abs(j.rank.c0p.Y - j.rknee.c1.Position.Y)
		if v > 0.2 and v < 4 then
			r.shin = v
		end
	end
	if r.r15 then
		r.armA = 0.72 -- shoulder joint -> elbow joint
		r.armB = 1.0 -- elbow joint -> palm
		r.lat = 0.4 -- how far outboard of the shoulder joint the hand line sits
		if j.rsh and j.rel then
			local va = j.rel.c0p - j.rsh.c1.Position
			local a = math.abs(va.Y)
			local lat = va.X
			if a > 0.2 and a < 4 then
				r.armA = a
				if j.rwr then
					local vb = j.rwr.c0p - j.rel.c1.Position
					local b = math.abs(vb.Y)
					if b > 0.2 and b < 4 then
						r.armB = b + 0.28
						lat = lat + vb.X
					end
				end
				r.lat = math.clamp(lat, -0.2, 0.9)
			end
		end
	else
		r.armA = 1.4 -- R6: one straight arm
		r.armB = 0
		r.lat = 0.5
	end
	S.avRig = r
	return r
end

local function getControls()
	if S.controls then
		return S.controls
	end
	local ok, controls = pcall(function()
		local scripts = player and player:FindFirstChild("PlayerScripts")
		local module = scripts and scripts:FindFirstChild("PlayerModule")
		if not module then
			return nil
		end
		return require(module):GetControls()
	end)
	if ok and controls then
		S.controls = controls
	end
	return S.controls
end

local function setJ(j, cf)
	if not j then
		return IDENT
	end
	-- `cf` is expressed in the parent part's axes; convert into the joint's own C0 frame
	local t = j.rotInv * cf * j.rot
	j.m.Transform = t
	return t
end

local function releaseAvatar()
	local av = S.av
	if not av.active then
		return
	end
	av.active = false
	local r = av.rig
	av.rig = nil
	pcall(function()
		for _, j in pairs(r.j) do
			j.m.Transform = IDENT
		end
		if r.hrp.Parent then
			r.hrp.Anchored = av.wasAnchored
		end
		local animScript = av.animate
		if animScript and animScript.Parent then
			animScript.Disabled = false
		end
	end)
	av.animate = nil
	if av.controlsOff then
		av.controlsOff = false
		pcall(function()
			local controls = getControls()
			if controls then
				controls:Enable()
			end
		end)
	end
	av.grip = 0
	av.standW = 0
	av.yaw = 0
	clearPose(av.add)
end

-- snap to the feet marker facing -Z, lock movement, stop the Animate script
local function takeAvatar()
	local av = S.av
	local char = player and player.Character
	if not char then
		return false
	end
	local r = getRig(char)
	if not r or r.hum.Health <= 0 then
		return false
	end
	if av.active and av.rig == r then
		return true
	end
	if av.active then
		releaseAvatar()
	end

	av.rig = r
	av.active = true
	av.yaw = 0
	av.grip = 0
	av.standW = 0
	clearPose(av.add)

	pcall(function()
		local controls = getControls()
		if controls then
			controls:Disable()
			av.controlsOff = true
		end
	end)

	pcall(function()
		local animScript = char:FindFirstChild("Animate")
		if animScript and animScript:IsA("BaseScript") then
			av.animate = animScript
			animScript.Disabled = true
		end
		local animator = r.hum:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				track:Stop(0)
			end
		end
	end)

	-- standing height of the root above the deck
	local stand
	if r.r15 then
		stand = r.hum.HipHeight + r.hrp.Size.Y * 0.5
	else
		local leg = char:FindFirstChild("Left Leg")
		local legY = (leg and leg:IsA("BasePart")) and leg.Size.Y or 2
		stand = legY + r.hrp.Size.Y * 0.5 + r.hum.HipHeight
	end
	local y = L.deckTopY + stand
	if r.hum.FloorMaterial ~= Enum.Material.Air then
		local cur = r.hrp.Position.Y
		if math.abs(cur - y) < 0.8 then
			y = cur
		end
	end
	av.base = CFrame.new(L.feetMarker.X, y, L.feetMarker.Z) -- identity rotation looks along -Z

	av.wasAnchored = r.hrp.Anchored
	r.hrp.Anchored = true
	r.hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	r.hrp.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	r.hrp.CFrame = av.base
	return true
end

-- how high this avatar can press the bar
local function measureTop()
	local G = S.geom
	G.topY = L.barOverheadY - 0.7
	G.topZ = L.feetMarker.Z - 0.15
	local av = S.av
	local r = av.active and av.rig or nil
	if r then
		local j = r.j
		local cf = av.base
		if j.root then
			cf = cf * j.root.c0 * j.root.c1inv
		end
		if j.waist then
			cf = cf * j.waist.c0 * j.waist.c1inv
		end
		if j.rsh then
			local shoulderY = (cf * CFrame.new(j.rsh.c0p)).Position.Y
			G.topY = math.clamp(shoulderY + (r.armA + r.armB) * 0.95, G.restY + 1.6, math.max(G.restY + 1.6, L.barOverheadY))
		end
	end
end

-- one arm: free pose blended toward a two-bone IK that puts the hand on the bar
local function poseArm(r, shoulder, elbow, parentCF, sign, P, grip)
	if not shoulder then
		return
	end
	local sCF = CFrame.Angles(0, 0, sign * P.armOut) * CFrame.Angles(P.armPitch, 0, 0)
	local eCF = CFrame.Angles(P.armBend, 0, 0)
	if grip > 0.001 then
		local sp = parentCF * CFrame.new(shoulder.c0p) -- shoulder joint, parent axes
		local lat = r.lat * sign
		local bar = S.barShown
		local axis = bar.RightVector
		local anchor = sp:PointToWorldSpace(Vector3.new(lat, 0, 0))
		local target = bar.Position + axis * (anchor - bar.Position):Dot(axis) -- nearest point of the bar
		local t = sp:PointToObjectSpace(target) - Vector3.new(lat, 0, 0)
		local dist = t.Magnitude
		local dir = (dist > 0.001) and (t / dist) or Vector3.new(0, -1, 0)

		-- rotation that swings the hanging arm (-Y) onto `dir`, keeping the elbow hinge sideways
		local xr = XAXIS - dir * dir.X
		if xr.Magnitude < 0.001 then
			xr = ZAXIS
		else
			xr = xr.Unit
		end
		local yv = -dir
		local aim = CFrame.fromMatrix(Vector3.new(0, 0, 0), xr, yv, xr:Cross(yv))

		local a, b = r.armA, r.armB
		local ikS = aim
		local ikE = IDENT
		if b > 0.05 then
			local d = math.clamp(dist, math.abs(a - b) + 0.02, (a + b) * 0.999)
			local alpha = math.acos(math.clamp((a * a + d * d - b * b) / (2 * a * d), -1, 1))
			local inner = math.acos(math.clamp((a * a + b * b - d * d) / (2 * a * b), -1, 1))
			ikS = aim * CFrame.Angles(-alpha, 0, 0)
			ikE = CFrame.Angles(math.pi - inner, 0, 0)
		end
		if grip >= 0.999 then
			sCF = ikS
			eCF = ikE
		else
			sCF = sCF:Lerp(ikS, grip)
			eCF = eCF:Lerp(ikE, grip)
		end
	end
	setJ(shoulder, sCF)
	setJ(elbow, eCF)
end

-- called from Stepped while DockShow owns the avatar
local function poseAvatar()
	local av = S.av
	local r = av.rig
	if not r or not r.hrp.Parent or r.hum.Health <= 0 then
		return
	end
	local G = S.geom
	local P = scratchPose

	-- base pose from the bar height
	local y = S.bar.pos.Y
	if y >= G.restY then
		mixPose(P, POSE.grip, POSE.overhead, smooth((y - G.restY) / math.max(0.1, G.topY - G.restY)))
		P.rise = P.rise + math.max(0, y - G.topY)
	else
		mixPose(P, POSE.grip, POSE.slam, clamp01((G.restY - y) / math.max(0.1, G.restY - G.lowY)))
	end
	local add = av.add
	for _, f in ipairs(FIELDS) do
		P[f] = P[f] + add[f]
	end
	if av.standW > 0 then
		mixPose(P, P, POSE.stand, clamp01(av.standW))
	end

	local rootCF = av.base * CFrame.Angles(0, av.yaw, 0)
	r.hrp.CFrame = rootCF
	local j = r.j
	local chestCF

	if r.r15 then
		-- legs: thigh angle h, shin angle s chosen so the ankle stays under the hip
		local h = math.clamp(P.squat, 0, 1.3)
		local s = -math.asin(math.clamp(r.thigh / r.shin * math.sin(h), -0.98, 0.98))
		local drop = r.thigh * (1 - math.cos(h)) + r.shin * (1 - math.cos(s))
		local rootT = setJ(j.root, CFrame.new(P.sway, P.rise - drop, 0) * CFrame.Angles(-P.lean, 0, 0))
		local waistT = setJ(j.waist, CFrame.Angles(0, P.twist, 0) * CFrame.Angles(-P.fold, 0, 0))
		setJ(j.neck, CFrame.Angles(0, P.headYaw, 0) * CFrame.Angles(P.head, 0, 0))
		setJ(j.rhip, CFrame.Angles(0, 0, P.stance) * CFrame.Angles(h + P.lean, 0, 0))
		setJ(j.lhip, CFrame.Angles(0, 0, -P.stance) * CFrame.Angles(h + P.lean, 0, 0))
		setJ(j.rknee, CFrame.Angles(s - h, 0, 0))
		setJ(j.lknee, CFrame.Angles(s - h, 0, 0))
		setJ(j.rank, CFrame.Angles(-s, 0, 0))
		setJ(j.lank, CFrame.Angles(-s, 0, 0))

		chestCF = rootCF
		if j.root then
			chestCF = chestCF * j.root.c0 * rootT * j.root.c1inv
		end
		if j.waist then
			chestCF = chestCF * j.waist.c0 * waistT * j.waist.c1inv
		end
		poseArm(r, j.rsh, j.rel, chestCF, 1, P, av.grip)
		poseArm(r, j.lsh, j.lel, chestCF, -1, P, av.grip)
	else
		-- R6: no knees or waist. Pitch the torso, keep the legs under it, aim the arms at the bar.
		local pitch = P.lean + P.fold * 0.6
		local rootT = setJ(j.root, CFrame.new(P.sway, P.rise, 0) * CFrame.Angles(0, P.twist * 0.5, 0) * CFrame.Angles(-pitch, 0, 0))
		setJ(j.neck, CFrame.Angles(0, P.headYaw, 0) * CFrame.Angles(P.head, 0, 0))
		setJ(j.rhip, CFrame.Angles(pitch, 0, 0))
		setJ(j.lhip, CFrame.Angles(pitch, 0, 0))
		chestCF = rootCF
		if j.root then
			chestCF = chestCF * j.root.c0 * rootT * j.root.c1inv
		end
		poseArm(r, j.rsh, nil, chestCF, 1, P, av.grip)
		poseArm(r, j.lsh, nil, chestCF, -1, P, av.grip)
	end
end

local function headPosition()
	local r = S.av.rig
	if r then
		local head = r.char:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			return head.Position
		end
	end
	return L.feetMarker + Vector3.new(0, 4.6, 0)
end

----------------------------------------------------------------------------------------
-- VFX (primitive parts + pooled emitters, all under OceanLocal.DockShowFx)
----------------------------------------------------------------------------------------
-- flat disc that expands and fades
local function ringFx(pos, d0, d1, dur, color, alpha0, delay, thickness)
	local th = thickness or 0.1
	local p = fxPart("Ring", Vector3.new(th, d0, d0), CFrame.new(pos) * UPRIGHT, color, Enum.Material.Neon, 1)
	p.Shape = Enum.PartType.Cylinder
	transient(p)
	animate(dur, function(k)
		local d = lerp(d0, d1, easeOutCubic(k))
		p.Size = Vector3.new(th, d, d)
		p.Transparency = lerp(alpha0, 1, k * k)
	end, function()
		discard(p)
	end, delay, "fx")
end

-- column that shoots up from `pos`, hangs, then collapses and thins
local function columnFx(pos, dia, height, dur, color, alpha0, delay)
	local p = fxPart("Splash", Vector3.new(0.1, dia, dia), CFrame.new(pos) * UPRIGHT, color, Enum.Material.SmoothPlastic, 1)
	p.Shape = Enum.PartType.Cylinder
	transient(p)
	animate(dur, function(k)
		local up = easeOutCubic(k / 0.3)
		local fall = easeInQuad((k - 0.35) / 0.65)
		local h = math.max(0.1, height * up * (1 - 0.8 * fall))
		local d = dia * (0.7 + 0.3 * up) * (1 - 0.5 * fall)
		p.Size = Vector3.new(h, d, d)
		p.CFrame = CFrame.new(pos.X, pos.Y + h * 0.5, pos.Z) * UPRIGHT
		p.Transparency = lerp(alpha0, 1, fall)
	end, function()
		discard(p)
	end, delay, "fx")
end

local function impactFx(side, F)
	local G = S.geom
	local pos = Vector3.new(S.rig.padX[side], G.padTop - L.padCompress * 0.5, G.barZ)
	ringFx(pos, 2.2, 6.5 + 4 * F, 0.26, HOT, 0.1, 0, 0.14)
	ringFx(pos, 1.6, 9 + 6 * F, 0.42, WHITE, 0.45, 0.03, 0.08)
	emit("spark" .. side, "spark", pos + Vector3.new(0, 0.2, 0), 10 + 16 * F)
	emit("dust" .. side, "dust", pos, 7 + 8 * F)
end

-- pistons flash toward the water and the guide rollers jump apart
local function firePistons(F)
	for _, side in ipairs(SIDES) do
		animate(0.26, function(k)
			local s
			if k < 0.25 then
				s = easeOutCubic(k / 0.25)
			else
				s = 1 - easeInOutCubic((k - 0.25) / 0.75)
			end
			applyPiston(side, (0.28 + 0.2 * F) * s, s)
		end, function()
			applyPiston(side, 0, 0)
		end)
		animate(0.12, function(k)
			applyRollers(side, 0.28 * easeOutBack(k))
		end)
	end
end

local function openLatches()
	for _, side in ipairs(SIDES) do
		animate(0.08, function(k)
			applyLatch(side, 1.35 * easeOutBack(k))
		end)
	end
end

-- twin-column splash + ripples, strictly at the waterline
local function splashFx(x, z, scale, F)
	local pos = Vector3.new(x, L.waterY, z)
	columnFx(pos, 1.5 * scale, (4.5 + 5 * F) * scale, 0.55, AQUA, 0.35, 0)
	columnFx(pos, 0.8 * scale, (6 + 7 * F) * scale, 0.45, FOAM, 0.1, 0)
	local rp = Vector3.new(x, L.waterY + 0.06, z)
	ringFx(rp, 1.5 * scale, (7 + 4 * F) * scale, 0.6, FOAM, 0.25, 0, 0.08)
	ringFx(rp, 1.0 * scale, (10 + 6 * F) * scale, 0.85, WHITE, 0.55, 0.1, 0.06)
end

local function breachFx(x, z, size)
	local rp = Vector3.new(x, L.waterY + 0.06, z)
	ringFx(rp, size * 1.2, size * 4.2, 0.7, FOAM, 0.2, 0, 0.1)
	ringFx(rp, size * 1.0, size * 6.0, 1.0, WHITE, 0.5, 0.12, 0.06)
	ringFx(rp, size * 0.8, size * 7.5, 1.3, AQUA, 0.6, 0.25, 0.05)
	local reach = size * 0.5 + 0.35
	for i = 0, 7 do
		local ang = i * math.pi / 4
		local corner = (i % 2 == 1)
		local dist = corner and reach * 1.35 or reach
		local pos = Vector3.new(x + math.cos(ang) * dist, L.waterY, z + math.sin(ang) * dist)
		if corner then
			columnFx(pos, 0.6, size * 1.1 + 1.5, 0.5, AQUA, 0.3, 0.03)
		else
			columnFx(pos, 0.95, size * 1.6 + 2.2, 0.62, FOAM, 0.12, 0)
		end
	end
	emit("breach", "drops", rp, 36)
end

----------------------------------------------------------------------------------------
-- phase 7: the rarer the catch, the bigger its reveal (a ladder by tier, then the mutation's
-- flourish on top). Parts, pooled emitters and one short-lived post effect; reduced motion keeps
-- the fades and drops the shake, the flash and the slow-motion beat.
----------------------------------------------------------------------------------------
local GOLD = Color3.fromRGB(255, 210, 74)
local STAR_BLUE = Color3.fromRGB(185, 243, 255)
local SIZE_GROW = { Large = 1.1, Giant = 1.22, Colossal = 1.4 }

EMITTERS.flecks = {
	Color = ColorSequence.new(Color3.fromRGB(255, 244, 190), GOLD),
	Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.34), NumberSequenceKeypoint.new(0.7, 0.26), NumberSequenceKeypoint.new(1, 0) }),
	Transparency = NumberSequence.new(0, 0.4),
	Lifetime = NumberRange.new(1.3, 2.3),
	Speed = NumberRange.new(9, 20),
	SpreadAngle = Vector2.new(70, 70),
	Acceleration = Vector3.new(0, -22, 0),
	Drag = 1.2,
	LightEmission = 0.9,
	Rotation = NumberRange.new(0, 360),
}
EMITTERS.stars = {
	Color = ColorSequence.new(WHITE, STAR_BLUE),
	Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.2, 0.42), NumberSequenceKeypoint.new(1, 0) }),
	Transparency = NumberSequence.new(0, 0.6),
	Lifetime = NumberRange.new(1.0, 1.9),
	Speed = NumberRange.new(14, 34),
	SpreadAngle = Vector2.new(9, 9),
	Acceleration = Vector3.new(0, 6, 0),
	Drag = 0.6,
	LightEmission = 1,
	Rotation = NumberRange.new(0, 360),
}
EMITTERS.burst = {
	Color = ColorSequence.new(WHITE, AQUA),
	Size = NumberSequence.new(0.35, 0.9),
	Transparency = NumberSequence.new(0.15, 1),
	Lifetime = NumberRange.new(0.7, 1.4),
	Speed = NumberRange.new(26, 52),
	SpreadAngle = Vector2.new(180, 180),
	Acceleration = Vector3.new(0, 4, 0),
	Drag = 2.2,
	LightEmission = 0.5,
	Rotation = NumberRange.new(0, 360),
}

-- a frame at `pos` whose XY plane faces the lens
local function lensFrame(pos, lens)
	local dir = lens - pos
	if dir.Magnitude < 0.1 then
		dir = ZAXIS
	end
	return CFrame.lookAt(pos, pos + dir)
end

-- a ring of thin bars that faces the lens, expands and fades: a shock ring
local function shockFx(pos, lens, r0, r1, dur, color, alpha0, delay, thick)
	local frame = lensFrame(pos, lens)
	local n = 28
	local bars = {}
	for i = 1, n do
		bars[i] = transient(fxPart("Shock", Vector3.new(0.1, 0.1, 0.1), frame, color, Enum.Material.Neon, 1))
	end
	animate(dur, function(k)
		local r = lerp(r0, r1, easeOutCubic(k))
		local seg = 2 * math.pi * r / n * 1.04
		local th = (thick or 0.22) * (1 - 0.6 * k)
		local tr = lerp(alpha0, 1, k * k)
		for i = 1, n do
			local b = bars[i]
			b.Size = Vector3.new(seg, th, th)
			b.CFrame = frame * CFrame.Angles(0, 0, (i / n) * 2 * math.pi) * CFrame.new(0, r, 0)
			b.Transparency = tr
		end
	end, function()
		for i = 1, n do
			discard(bars[i])
		end
	end, delay, "fx")
end

-- beams that shoot out from `pos` in the plane facing the lens, then thin and fade
local function rayBurstFx(pos, lens, count, reach, startR, dur, colorA, colorB, delay)
	local frame = lensFrame(pos, lens)
	for i = 1, count do
		local a = (i / count) * 2 * math.pi + (i % 2) * 0.13
		local full = reach * (0.7 + 0.3 * ((i * 7) % 5) / 4)
		local p = transient(fxPart("Ray", Vector3.new(0.1, 0.1, 0.1), frame, (i % 2 == 0) and colorA or colorB, Enum.Material.Neon, 1))
		animate(dur, function(k)
			local len = math.max(0.1, full * easeOutCubic(math.min(1, k / 0.35)))
			local w = 0.5 * (1 - k) + 0.05
			p.Size = Vector3.new(w, len, w * 0.4)
			p.CFrame = frame * CFrame.Angles(0, 0, a) * CFrame.new(0, startR + full * 0.18 * k + len * 0.5, 0)
			p.Transparency = lerp(0.15, 1, k * k)
		end, function()
			discard(p)
		end, (delay or 0) + (i % 3) * 0.02, "fx")
	end
end

-- a coloured light that fades out
local function glowFx(pos, color, brightness, range, dur)
	local host = transient(fxPart("RevealGlow", Vector3.new(0.2, 0.2, 0.2), CFrame.new(pos), color, nil, 1))
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = math.clamp(range, 4, 60)
	light.Shadows = false
	light.Brightness = brightness
	light.Parent = host
	animate(dur, function(k)
		light.Brightness = brightness * (1 - k) * (1 - k)
	end, function()
		discard(host)
	end, 0, "fx")
end

-- one short-lived ColorCorrectionEffect on the camera, driven by fn(alpha, effect, elapsed)
local function gradeFx(dur, fn)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "OceanReveal"
	cc.Parent = cam
	game:GetService("Debris"):AddItem(cc, dur + 1.5) -- never left behind, whatever cancels the show
	animate(dur, function(k, e)
		fn(k, cc, e)
	end, function()
		cc:Destroy()
	end, 0, "fx")
end

-- cinematic bars for `hold` seconds (under the HUD)
local function letterboxFx(hold)
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	if not pg then
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "OceanCine"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 6
	local bars = {}
	for j = 1, 2 do
		local f = Instance.new("Frame")
		f.Name = "Bar"
		f.BorderSizePixel = 0
		f.BackgroundColor3 = Color3.new(0, 0, 0)
		f.AnchorPoint = Vector2.new(0, j - 1)
		f.Position = UDim2.fromScale(0, j - 1)
		f.Size = UDim2.fromScale(1, 0)
		f.Parent = gui
		bars[j] = f
	end
	gui.Parent = pg
	game:GetService("Debris"):AddItem(gui, hold + 2)
	animate(hold, function(_, e)
		local a = math.min(smooth(e / 0.22), 1 - smooth((e - (hold - 0.3)) / 0.3))
		for j = 1, 2 do
			bars[j].Size = UDim2.fromScale(1, 0.085 * a)
		end
	end, function()
		gui:Destroy()
	end, 0, "fx")
end

-- at the breach, on the water: Rare and up colour it, Legendary and up flash it
local function revealWaterFx(x, z, size, tier, color)
	local rp = Vector3.new(x, L.waterY + 0.06, z)
	if tier >= 3 then
		ringFx(rp, size * 1.3, size * (7 + tier), 1.1, color, 0.3, 0.06, 0.09)
		for i = 1, 4 do
			local sx = (i <= 2) and -1 or 1
			local sz = (i % 2 == 0) and -1 or 0.2
			-- shafts of light in the tier's colour behind and beside the cube
			columnFx(Vector3.new(x + sx * size * (0.75 + 0.1 * i), L.waterY, z + sz * size * 0.7), 0.42, size * 2 + 5 + tier, 0.95, color, 0.4, 0.04 * i)
		end
	end
	if tier >= 5 and CameraRig.reducedMotion ~= true then
		local flash = transient(fxPart("WaterFlash", Vector3.new(0.06, 10, 10), CFrame.new(rp) * UPRIGHT, color, Enum.Material.Neon, 1))
		flash.Shape = Enum.PartType.Cylinder
		animate(0.8, function(k)
			-- a quick wash of the tier's colour over the sea round the cube, gone in under a second
			local d = lerp(size * 2, 80 + 30 * (tier - 5), easeOutCubic(k))
			flash.Size = Vector3.new(0.06, d, d)
			flash.Transparency = lerp(0.62, 1, k)
		end, function()
			discard(flash)
		end, 0, "fx")
	end
	if tier >= 6 then
		for i = 0, 11 do
			local ang = i * math.pi / 6
			columnFx(Vector3.new(x + math.cos(ang) * size * 1.6, L.waterY, z + math.sin(ang) * size * 1.6), 0.8, size * 2.4 + 5, 0.8, (i % 2 == 0) and color or FOAM, 0.2, 0.05 + 0.015 * i)
		end
		emit("breach", "drops", rp, 60)
	end
end

-- at the top of the breach, round the cube: rim light, shock ring, rays, the mutation's flourish
local function revealApexFx(pos, size, tier, mutation, sizeName, color)
	local calm = CameraRig.reducedMotion == true
	local lens = CameraRig.getCFrame().Position
	local grow = SIZE_GROW[sizeName] or 1
	if tier >= 3 then
		glowFx(pos + Vector3.new(0, size * 0.25, -size * 0.75), color, 2.2 + 0.8 * (tier - 3), size * 3.2 + 8, 1.4)
	end
	-- reduced motion: the lights and fades stay, the rings, rays and blasts do not
	if tier >= 4 and not calm then
		shockFx(pos, lens, size * 0.7, size * (3.2 + 0.5 * tier) * grow, 0.7, color, 0.1, 0, 0.26)
		shockFx(pos, lens, size * 0.5, size * (2.2 + 0.4 * tier) * grow, 0.9, WHITE, 0.35, 0.1, 0.14)
	end
	if tier >= 5 and not calm then
		rayBurstFx(pos, lens, 12 + (tier - 5) * 6, size * (3.4 + (tier - 5) * 1.6) * grow, size * 0.62, 0.95, color, WHITE, 0)
		CameraRig.shake(0.5 + 0.25 * (tier - 5), 0.5, 18)
	end
	if tier >= 6 and not calm then
		-- Secret: a second, wider wave, and the air round the cube blown outward
		rayBurstFx(pos, lens, 16, size * 6.5 * grow, size * 0.62, 1.3, WHITE, color, 0.16)
		shockFx(pos, lens, size, size * 8 * grow, 1.1, color, 0.2, 0.2, 0.34)
		emit("revealBurst", "burst", pos, 70)
	end
	if grow > 1 and not calm then
		CameraRig.shake(0.18 * grow, 0.3, 16) -- a big one lands heavier
	end

	if mutation == "Gilded" then
		-- a shower of gold flecks
		emit("flecks", "flecks", pos + Vector3.new(0, size * 0.5, 0), 70)
		ringFx(Vector3.new(pos.X, L.waterY + 0.08, pos.Z), size, size * 6, 1.0, GOLD, 0.3, 0.05, 0.08)
		glowFx(pos, GOLD, 2.4, size * 3 + 8, 1.6)
	elseif mutation == "Prismatic" then
		-- a rainbow ring: six rings, one per colour, a beat apart (reduced motion: a soft glow)
		if calm then
			glowFx(pos, Color3.fromHSV(0.8, 0.6, 1), 2.2, size * 3 + 8, 1.6)
		else
			for i = 0, 5 do
				shockFx(pos, lens, size * 0.6, size * (3.6 + 0.35 * i) * grow, 0.85, Color3.fromHSV(i / 6, 0.75, 1), 0.15, 0.05 * i, 0.2)
			end
		end
	elseif mutation == "Celestial" then
		-- a column of starlight behind the cube, stars rising through it
		local base = Vector3.new(pos.X, pos.Y - size * 0.5, pos.Z - size * 0.85)
		local col = transient(fxPart("StarColumn", Vector3.new(1, size, size), CFrame.new(base) * UPRIGHT, STAR_BLUE, Enum.Material.Neon, 1))
		col.Shape = Enum.PartType.Cylinder
		animate(1.5, function(k)
			local h = 4 + 90 * easeOutCubic(math.min(1, k / 0.25))
			local d = size * (0.6 - 0.48 * smooth((k - 0.3) / 0.7))
			col.Size = Vector3.new(h, d, d)
			col.CFrame = CFrame.new(base.X, base.Y + h * 0.5, base.Z) * UPRIGHT
			col.Transparency = lerp(0.66, 1, smooth((k - 0.35) / 0.65))
		end, function()
			discard(col)
		end, 0, "fx")
		emit("stars", "stars", pos + Vector3.new(0, size * 0.5, 0), 46)
		glowFx(pos, STAR_BLUE, 2.6, size * 3 + 10, 1.8)
	end
end

-- white streaks racing along the chain from the sleeve drum to the guide
local function speedLines(side)
	local rig = S.rig
	local a = S.barShown:PointToWorldSpace(rig.bar.chainLocal[side])
	local b = rig.guides[side]
	local d = b - a
	if d.Magnitude < 0.5 then
		return
	end
	for i = 1, 3 do
		local p = transient(fxPart("Streak", Vector3.new(0.07, 0.07, 1), IDENT, WHITE, Enum.Material.Neon, 1))
		local off = Vector3.new((i - 2) * 0.22, 0.18, 0)
		animate(0.13, function(k)
			local pos = a:Lerp(b, k) + off
			p.CFrame = CFrame.lookAt(pos, pos + d)
			p.Size = Vector3.new(0.07, 0.07, 0.8 + 1.6 * math.sin(math.pi * k))
			p.Transparency = 0.2 + 0.8 * k * k
		end, function()
			discard(p)
		end, (i - 1) * 0.045, "fx")
	end
end

----------------------------------------------------------------------------------------
-- camera shots (always through CameraRig)
----------------------------------------------------------------------------------------
-- low three-quarter hero shot from behind-right: avatar, whole bar, both pads, rails, open water
local function heroCam(a)
	local f = L.feetMarker
	local pos = Vector3.new(f.X + 8.5 - 0.9 * a, 4.2 - 0.5 * a, f.Z + 8.5 - 1.0 * a)
	local look = Vector3.new(f.X - 0.5, 3.6 + 0.9 * a, L.barZ - 1.2)
	return CFrame.lookAt(pos, look), 68 - 5 * a
end

-- Reveal shot. Low and behind-right, so that in the very first frame the whole avatar and both
-- bar ends are in view, the cube appears in the gap between the avatar and the right plate, and
-- (because the lens sits below the cube's bottom face) there is sky between the sea and the cube.
local function revealCam()
	local f = L.feetMarker
	local up = L.cubeUp
	local G = S.geom
	local camZ = f.Z + 13
	local barZ = G and G.topZ or (f.Z - 0.15)
	local frac = (camZ - barZ) / math.max(1, camZ - up.Z)
	local camX = f.X + 3.0 / math.max(0.2, 1 - frac)
	local pos = Vector3.new(camX, L.deckTopY + 1.5, camZ)
	local look = Vector3.new(f.X + (camX - f.X) * 0.2, up.Y - 1.0, (f.Z + up.Z) * 0.5 - 0.5)
	return CFrame.lookAt(pos, look), 70
end

local function behindCam()
	local f = L.feetMarker
	return CFrame.lookAt(Vector3.new(f.X + 4, 6.5, f.Z + 11), Vector3.new(f.X, 3.5, f.Z - 4)), 70
end

-- yaw / pitch of a camera frame (yaw + turns toward -X, pitch + looks up), and the short way
-- round between two angles
local function yawPitchOf(cf)
	local lv = cf.LookVector
	return math.atan2(-lv.X, -lv.Z), math.asin(math.clamp(lv.Y, -1, 1))
end

local function lerpAngle(a, b, t)
	local d = (b - a + math.pi) % (2 * math.pi) - math.pi
	return a + d * t
end

local function startChargeCam()
	local c0 = CameraRig.getCFrame()
	local fov0 = CameraRig.getFov()
	local t0 = os.clock()
	S.camFn = function(now)
		local k = easeOutCubic((now - t0) / 0.5)
		local a = CameraRig.reducedMotion and 0 or S.chargeShown
		local cf, fov = heroCam(a)
		return c0:Lerp(cf, k), lerp(fov0, fov, k)
	end
end

-- whip from the hero shot, up over the bar, and dive between the two rails toward the water
local function startChaseCam(impactAt, F)
	local f = L.feetMarker
	if CameraRig.reducedMotion then
		S.camFn = nil
		CameraRig.tween(
			CFrame.lookAt(Vector3.new(f.X + 5, 4.4, f.Z + 4), Vector3.new(f.X, 0, L.railZ)),
			70,
			TIMING.splash,
			Enum.EasingStyle.Quad,
			Enum.EasingDirection.Out
		)
		return
	end
	local c0 = CameraRig.getCFrame()
	local fov0 = CameraRig.getFov()
	local p0 = c0.Position
	local look0 = p0 + c0.LookVector * 14
	local p1 = Vector3.new(f.X, L.deckTopY + 1.5, L.barZ - 1.6)
	local look1 = Vector3.new(f.X, L.waterY - 0.7, L.railZ - 0.8)
	local ctrl = Vector3.new(f.X + 4.2, L.deckTopY + 6.9, L.barZ + 0.5)
	local tA = impactAt + HIT_STOP
	local tB = impactAt + TIMING.splash
	S.camFn = function(now)
		local k = clamp01((now - tA) / math.max(0.01, tB - tA))
		local e = easeInOutCubic(k)
		local a = p0:Lerp(ctrl, e)
		local b = ctrl:Lerp(p1, e)
		local pos = a:Lerp(b, e)
		local look = look0:Lerp(look1, easeOutCubic(k))
		return CFrame.lookAt(pos, look), lerp(fov0, 90 + 4 * F, e)
	end
end

----------------------------------------------------------------------------------------
-- per-frame drivers
----------------------------------------------------------------------------------------
-- charge: the body dips, then the bar travels rack -> overhead; knees drive; plates tremble
local function driveCharge(now, dt)
	local G = S.geom
	S.chargeShown = S.chargeShown + (S.charge - S.chargeShown) * math.min(1, dt * 28)
	local a = S.chargeShown
	-- the bar stays on the rack for the first beat while the body dips under it (anticipation)
	local u = clamp01((a - 0.1) / 0.9)
	local lift = smooth(u) * 0.55 + u * 0.45
	local y = G.restY + (G.topY - G.restY) * lift
	if S.rackT == 0 and y > G.restY + 0.3 then
		S.rackT = 1
		Sfx.play("clack", { volume = 0.5, pitch = 1.3 })
	end

	local b = S.bar
	b.pos = barPosAt(y)
	b.yaw = 0
	b.tilt = math.sin(now * 6.5) * 0.016 * a + math.sin(now * 29) * 0.006 * a * a
	b.spin = -0.55 * lift + math.sin(now * 5) * 0.03 * a

	local add = S.av.add
	add.squat = 0.42 * math.sin(math.pi * clamp01(a / 0.34))
	add.fold = 0.12 * math.sin(math.pi * clamp01(a / 0.3)) - 0.10 * u * u
	add.lean = -0.04 * u * u
	add.head = 0.12 * u
	setTrail(0.25 + 0.6 * a)
end

-- brace: after the impact the bar rides the rebounding pads and the avatar holds it low
local function driveBrace(now, dt)
	local G = S.geom
	local tau = now - S.braceT0
	local b = S.bar
	b.pos = Vector3.new(G.barX, G.contactY - padCompressAt(tau), G.barZ)
	b.yaw = 0
	b.tilt = (tau > HIT_STOP) and math.sin(now * 23) * 0.004 or 0
	local jolt = math.exp(-6 * math.max(0, tau - HIT_STOP))
	local add = S.av.add
	add.squat = 0.12 * jolt
	add.head = -0.25 * jolt
	add.fold = 0.06 * jolt
	-- the chains keep paying out for a while, then stop
	if tau > 2.6 and S.chainSpeed ~= 0 then
		S.chainSpeed = S.chainSpeed * math.max(0, 1 - dt * 3)
		if S.chainSpeed < 0.5 then
			S.chainSpeed = 0
		end
	end
end

-- held: the cube hangs on taut chains, bobbing and dripping; the avatar holds the lock-out
local function driveHeld(now)
	local G = S.geom
	local t = now - S.heldT0
	local up = L.cubeUp
	S.cubeCF = CFrame.new(up.X, up.Y + math.sin(t * 1.7) * 0.12, up.Z)
		* CFrame.Angles(math.sin(t * 1.1) * 0.02, 0, math.sin(t * 0.9) * 0.025)
	local b = S.bar
	b.pos = barPosAt(G.topY + math.sin(t * 1.7 - 0.6) * 0.035)
	b.yaw = 0
	b.tilt = math.sin(t * 2.3) * 0.01
	if now >= S.nextDrip and S.cube then
		S.nextDrip = now + 0.45
		cubeCall(S.cube, "drip", math.max(0.2, 0.45 * math.exp(-t * 0.25)))
	end
end

local function stepDocked(now, dt)
	local cube = S.docked
	if not cube then
		return
	end
	local alive = (now - S.dockedAt) < 30
	local model = cube.model
	if alive and typeof(model) == "Instance" and model.Parent == nil then
		alive = false
	end
	if alive then
		alive = cubeCall(cube, "step", dt)
	end
	if not alive then
		S.docked = nil
	end
end

----------------------------------------------------------------------------------------
-- THE FOOD ON THE CHAIN (phase 9, Bait Shop)
-- The equipped food hangs in the kit's cage (ReplicatedStorage.BaitCage: gold swivel, turquoise
-- frame, the icon toward the camera) on a short bridle strung between the two chain ends: on
-- show at the dock, and it plunges with the weights on a slam, trailing sparks of its colour
-- (none with reduced motion). Food.idle is the food at the dock (DockShow.setBait), Food.run the
-- confirmed food of the running slam (DockShow.slam's info.bait; nil hides the cage for that
-- slam). The cage is hidden from the breach until the scene is back at rest. Everything here is
-- optional: without the module or on any error the dock plays on with bare chains.
-- Phase 16 (no cage): the basket is gone. The bait itself hangs on the bridle: the 3D model the
-- catch animation shows (BaitCage with options.lure builds it through
-- ReplicatedStorage.Ocean.BaitModel from the owner's kit), hooked by its top, with all of the
-- basket's living motion and its trail. Without food (nothing equipped, a slam without food) it
-- is the kit's plain pearl lure (Food.plain). Food.LURE is its scale (0.73: a link of the dock's
-- chains is 0.42 wide, the kit's 0.576, so it is as big next to the chain as in the catch
-- animation); Food.SCALE stays the scale of the motion. Without BaitModel or the kit: the
-- basket, and nothing without food, as before.
----------------------------------------------------------------------------------------
local Food = { SCALE = 0.9, LURE = 0.73, DROP = 0.35, idle = nil, run = nil, kit = nil, live = nil, fails = 0 }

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
	warn("[DockShow] ReplicatedStorage.BaitCage is not usable; no food cage on the chain")
	return nil
end

-- a complete food row from whatever the caller passed; nil = no food
function Food.resolve(bait)
	if bait == nil then
		return nil
	end
	local kit = Food.module()
	if not kit then
		return nil
	end
	local ok, row = pcall(kit.resolve, bait)
	if ok and type(row) == "table" then
		return row
	end
	return nil
end

-- phase 16: what hangs on the chain without food: the kit's plain pearl lure, wherever the bait
-- itself can be drawn (else nil: nothing, as before)
function Food.plain()
	local kit = Food.module()
	if kit and type(kit.lureReady) == "function" and type(kit.Plain) == "table" then
		local ok, ready = pcall(kit.lureReady)
		if ok and ready == true then
			return kit.Plain
		end
	end
	return nil
end

function Food.drop()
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

function Food.ensure()
	local live = Food.live
	if live then
		-- (phase 16: a basket that was made before the bait itself could be drawn is replaced once it can)
		if live.folder.Parent and live.cage and not live.cage.closed and (live.cage.lured or not Food.plain()) then
			return live
		end
		Food.drop()
	end
	local kit = Food.module()
	if not kit then
		return nil
	end
	local folder = Instance.new("Folder")
	folder.Name = "DockFood"
	local function bit(name, transparency)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.SmoothPlastic
		p.Color = FOAM
		p.Transparency = transparency
		p.Size = Vector3.new(0.06, 0.06, 0.2)
		p.Parent = folder
		return p
	end
	live = { folder = folder, anchor = bit("Hook", 1), lines = { bit("Bridle", 0.15), bit("Bridle", 0.15) }, key = nil, trail = false }
	folder.Parent = localFolder()
	Food.live = live
	-- (phase 16) lure: the bait itself instead of the basket, wherever it can be drawn
	live.cage = kit.new(live.anchor, { scale = Food.SCALE, lure = true, lureScale = Food.LURE, reduceMotion = CameraRig.reducedMotion == true, parent = folder })
	return live
end

-- every render frame, after the weights and the chains
function Food.step()
	local rig = S.rig
	local phase = S.phase
	local want = nil
	if rig and S.inited then
		if phase == "slam" or phase == "brace" then
			want = Food.run or Food.plain() -- the confirmed food of this slam (phase 16: else the plain pearl)
		elseif phase == "idle" or phase == "charge" then
			want = Food.idle or Food.plain()
		end
	end
	local live = Food.live
	if not want then
		if live and live.key then
			live.key = nil
			live.trail = false
			live.cage:SetBait(nil) -- hidden (the whole cage)
			for _, line in ipairs(live.lines) do
				line.Transparency = 1
			end
		end
		if live and phase == "idle" and not Food.idle then
			Food.drop() -- nothing on the chain at the dock: nothing is left behind in Workspace
		end
		return
	end
	live = Food.ensure()
	if not live then
		return
	end
	local wL, wR = rig.weights.L, rig.weights.R
	local cL = (S.w.L.shown or wL.rest):PointToWorldSpace(wL.topLocal)
	local cR = (S.w.R.shown or wR.rest):PointToWorldSpace(wR.topLocal)
	local hook = (cL + cR) * 0.5 - Vector3.new(0, Food.DROP, 0)
	live.anchor.CFrame = CFrame.new(hook)
	local key = tostring(want.id) .. "|" .. tostring(want.name)
	if live.key ~= key then
		live.key = key
		live.trail = false
		live.cage:SetBait(want) -- (also clears the trail)
		for _, line in ipairs(live.lines) do
			line.Transparency = 0.15
		end
	end
	-- the trail belongs to the plunge
	local restTop = (wL.rest:PointToWorldSpace(wL.topLocal).Y + wR.rest:PointToWorldSpace(wR.topLocal).Y) * 0.5
	local plunging = (phase == "slam" or phase == "brace") and (cL.Y + cR.Y) * 0.5 < restTop - 0.4
	if plunging ~= live.trail then
		live.trail = plunging
		live.cage.reduceMotion = CameraRig.reducedMotion == true
		live.cage:SetDescending(plunging)
	end
	if live.cage.Follow then
		live.cage:Follow() -- the hook moved this frame: the cage goes with it now
	end
	-- the bridle, from the two chain ends: to the ring's top (the basket) or (phase 16) onto the
	-- bait's own hook, wherever it has swung to this frame
	local top = (live.cage.lured and live.cage.ringTop) or (hook + Vector3.new(0, 0.3 * Food.SCALE, 0))
	for i = 1, 2 do
		local from = (i == 1) and cL or cR
		local d = top - from
		local len = d.Magnitude
		if len > 0.05 and math.abs(d.Y) < len * 0.99 then
			live.lines[i].Size = Vector3.new(0.06, 0.06, len)
			live.lines[i].CFrame = CFrame.lookAt(from + d * 0.5, top)
		end
	end
	Food.fails = 0
end

local function renderStep(dt)
	local now = os.clock()
	if dt > 0.1 then
		dt = 0.1
	end

	if not S.inited then
		stepAnims(now)
		return
	end

	local phase = S.phase
	if phase == "idle" and now >= (S.staleCheckAt or 0) then
		-- a new slam level: wait a beat so the whole rebuild has replicated, then read it
		S.staleCheckAt = now + 0.2
		if rigStale() then
			if not S.staleSince then
				S.staleSince = now
			elseif now - S.staleSince > 0.3 then
				S.staleSince = nil
				task.spawn(refreshRig)
			end
		else
			S.staleSince = nil
		end
	end
	if phase == "charge" then
		driveCharge(now, dt)
	elseif phase == "brace" then
		driveBrace(now, dt)
	elseif phase == "held" then
		driveHeld(now)
	end

	stepAnims(now)

	if S.rack ~= S.rackT then
		local step = dt * 12.5
		if S.rack < S.rackT then
			S.rack = math.min(S.rackT, S.rack + step)
		else
			S.rack = math.max(S.rackT, S.rack - step)
		end
		applyRack(easeOutQuad(S.rack))
	end

	local cube = S.cube
	if cube and S.cubeCF then
		cubeCall(cube, "setCFrame", S.cubeCF)
		cubeCall(cube, "step", dt * (S.cubeRate or 1)) -- cubeRate: the slow-motion beat of a rare reveal
	end
	stepDocked(now, dt)

	applyWeights()

	if S.chainSpeed ~= 0 then
		S.chainScroll = S.chainScroll + S.chainSpeed * dt
		S.drum = S.drum + S.chainSpeed * dt / math.max(0.2, S.rig.bar.sleeve.L.radius)
	end
	updateChains(false)

	if (Food.idle or Food.run or Food.live or Food.plain()) and not pcall(Food.step) then
		-- a broken cage never breaks the dock; after three failures in a row it stays off
		Food.drop()
		Food.fails = Food.fails + 1
		if Food.fails >= 3 then
			Food.kit = false
			Food.idle = nil
			Food.run = nil
		end
	end

	local camFn = S.camFn
	if camFn then
		local cf, fov = camFn(now, dt)
		if cf then
			CameraRig.set(cf, fov)
		end
	end
end

local function throttledWarn(where, err)
	local now = os.clock()
	if now - S.warnAt > 2 then
		S.warnAt = now
		warn("[DockShow] " .. where .. ": " .. tostring(err))
	end
end

local function onRender(dt)
	local ok, err = pcall(renderStep, dt)
	if not ok then
		throttledWarn("render step", err)
	end
end

local function steppedStep()
	if S.inited and S.barLive then
		applyBar()
	end
	if S.av.active then
		poseAvatar()
	end
end

local function onStepped()
	local ok, err = pcall(steppedStep)
	if not ok then
		throttledWarn("stepped", err)
	end
end

local function ensureLoop()
	if S.bound then
		return
	end
	S.bound = true
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Last.Value, onRender)
	S.steppedConn = RunService.Stepped:Connect(onStepped)
end

----------------------------------------------------------------------------------------
-- sequence helpers
----------------------------------------------------------------------------------------
-- (phase 18) the station is gone, was rebuilt as a new model, or is not the local player's (the
-- server named his lot late): read it again in the background, at most once every 3 seconds. The
-- call that found it missing still fails, as before; the next one has a rig.
local function reinit()
	local now = os.clock()
	if S.initing or now < (S.reinitAt or 0) then
		return
	end
	S.reinitAt = now + 3
	task.spawn(function()
		pcall(DockShow.init)
	end)
end

local function ready()
	if not S.inited then
		reinit()
		return false
	end
	if not rigAlive() then
		-- the pier was rebuilt: DockShow.init() has to run again
		S.inited = false
		reinit()
		return false
	end
	if S.phase == "idle" and rigStale() then
		-- a lift starts right after a level-up: never run it on the old bar's numbers
		refreshRig()
	end
	return true
end

-- one render frame; false when the sequence was cancelled meanwhile
local function frame(gen)
	RunService.RenderStepped:Wait()
	return S.gen == gen
end

-- everything back to rest, immediately and exactly; the avatar is released
hardRestore = function()
	clearAnims("scene")
	S.camFn = nil
	S.cube = nil
	S.cubeCF = nil
	S.charge = 0
	S.chargeShown = 0
	if S.rig then
		local ok, err = pcall(function()
			restoreScene()
			restoreBar()
			setTrail(0)
			updateChains(true)
		end)
		if not ok then
			warn("[DockShow] restore failed: " .. tostring(err))
		end
	end
	S.barLive = false
	releaseAvatar()
	S.phase = "idle"
end

-- the pull-up show (TrainShow) owns the avatar while training: make it let go before a lift
local function cancelTraining()
	pcall(function()
		local module = script.Parent:FindFirstChild("TrainShow")
		if module then
			local TrainShow = require(module)
			if TrainShow.isActive() then
				TrainShow.cancel()
			end
		end
	end)
end

-- start of a lift: scene at rest, avatar on the marker with its hands on the bar
local function startSequence()
	S.gen = S.gen + 1
	clearAnims("scene")
	restoreScene()
	S.cube = nil
	S.cubeCF = nil
	S.camFn = nil
	local b = S.bar
	b.pos = S.rig.bar.rest.Position
	b.yaw = 0
	b.tilt = 0
	b.spin = 0
	cancelTraining()
	local have = takeAvatar()
	measureTop()
	local av = S.av
	av.yaw = 0
	av.standW = 0
	clearPose(av.add)
	S.barLive = true
	if have then
		local g0 = av.grip
		animate(0.16, function(k)
			av.grip = lerp(g0, 1, easeOutQuad(k))
		end)
	end
end

-- moves the bar along its authored path, swung by `yaw` around the avatar
local function setBarSwing(y, yaw, tilt)
	local f = L.feetMarker
	local p = barPosAt(y)
	local rel = CFrame.Angles(0, yaw, 0):VectorToWorldSpace(Vector3.new(p.X - f.X, 0, p.Z - f.Z))
	local b = S.bar
	b.pos = Vector3.new(f.X + rel.X, p.Y, f.Z + rel.Z)
	b.yaw = yaw
	b.tilt = tilt
	S.av.yaw = yaw
end

local function teardown()
	S.gen = S.gen + 1
	clearAnims(nil)
	if S.rig then
		pcall(hardRestore)
	end
	for _, side in ipairs(SIDES) do
		local chain = S.chains[side]
		if chain then
			chain:destroy()
		end
		S.chains[side] = nil
		S.chainLast[side] = {}
	end
	Food.drop() -- the food cage goes with the chains
	if S.fx then
		S.fx:Destroy()
	end
	S.fx = nil
	S.extras = nil
	S.em = {}
	table.clear(S.transient)
	S.rig = nil
	S.geom = nil
	S.inited = false
	S.phase = "idle"
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function DockShow.init()
	if S.inited and rigAlive() then
		return true
	end
	if S.initing then
		local t0 = os.clock()
		while S.initing and os.clock() - t0 < 60 do
			task.wait(0.1)
		end
		return S.inited
	end
	S.initing = true
	if S.rig then
		teardown()
	end

	local ok, rig = pcall(buildRig)
	if not ok then
		warn("[DockShow] init failed: " .. tostring(rig))
		rig = nil
	end
	if rig then
		S.rig = rig
		S.geom = rig.geom
		S.barShown = rig.bar.restFrame
		S.bar.pos = rig.bar.rest.Position
		S.bar.yaw = 0
		S.bar.tilt = 0
		S.bar.spin = 0
		S.barLive = false
		for _, side in ipairs(SIDES) do
			local rw = rig.weights[side]
			local W = S.w[side]
			W.mode = "rest"
			W.pos = rw.rest.Position
			W.rot = IDENT
			W.shown = rw.rest
			S.chains[side] = Chain.new({ links = 14, name = "DockChain" .. side })
			S.chainLast[side] = {}
			-- pre-warm the pooled emitters so the first burst is not created on the impact frame
			getEmitter("spark" .. side, "spark")
			getEmitter("dust" .. side, "dust")
			getEmitter("drops" .. side, "drops")
		end
		getEmitter("breach", "drops")
		getEmitter("puff", "puff")
		S.chainDirect = 0
		S.chainSlack = REST_SLACK
		S.chainSpeed = 0
		buildBarExtras()
		updateBarExtras(rig.bar.restFrame)
		updateChains(true)
		pcall(function()
			local scripts = player and player:FindFirstChild("PlayerScripts")
			if scripts then
				scripts:WaitForChild("PlayerModule", 5)
			end
			getControls()
		end)
		S.phase = "idle"
		S.inited = true
		ensureLoop()
	end
	S.initing = false
	return S.inited
end

function DockShow.isBusy()
	return S.phase ~= "idle"
end

-- CFrame on the top of the spring pads, midway between the two heads: X along the bar, Y up.
-- (TidefitFX.Slam(level, DockShow.contactCFrame(), DockShow.barScale(), lowFX, soundParent))
function DockShow.contactCFrame()
	local G = S.geom
	if G then
		return CFrame.new(G.barX, G.padTop, G.barZ)
	end
	return MyLot.cframe(CFrame.new(0, L.padTopY, L.barZ))
end

-- scale of the slam bar models: their heads (+-4.19 at scale 1) sit over the pads at +-padX
function DockShow.barScale()
	return BAR_SCALE
end

-- level 1..15 of the barbell that is on the rack right now
function DockShow.slamLevel()
	local rig = S.rig
	if rig and rig.bar.model.Parent then
		return tonumber(rig.bar.model:GetAttribute("Level")) or rig.bar.level or 1
	end
	return 1
end

-- Phase 9: the food that is on the chain at the dock (nil = bare chain). Non-yielding, never throws.
function DockShow.setBait(bait)
	Food.idle = Food.resolve(bait)
end

function DockShow.beginCharge()
	if not ready() then
		return
	end
	startSequence()
	S.phase = "charge"
	S.charge = 0
	S.chargeShown = 0
	setTrail(0.25)
	Sfx.play("charge")
	startChargeCam()
end

function DockShow.setCharge(alpha)
	if S.phase ~= "charge" then
		return
	end
	S.charge = clamp01(tonumber(alpha) or 0)
end

-- YIELDS impact + splash (0.57 s)
function DockShow.slam(info)
	if not ready() then
		return
	end
	info = info or {}
	Food.run = Food.resolve(info.bait) -- phase 9: the confirmed food of this slam (nil = no cage)
	if S.phase ~= "charge" then
		startSequence() -- slam without a charge: start from the rack
	end
	local gen = S.gen
	local G = S.geom
	local rig = S.rig
	local strength = tonumber(info.strength) or Config.tuning.startStrength
	local F = clamp01((strength - 5) / 20) -- 0 = modest, 1 = thunderous
	local add = S.av.add
	local b = S.bar

	S.phase = "slam"
	S.rackT = 1
	setTrail(1)
	Sfx.play("whoosh", { pitch = 1.15 - 0.2 * F })

	-- 0 .. impact: short wind-up (hop), then the whip
	local T1 = TIMING.impact
	local t0 = os.clock()
	local y0 = b.pos.Y
	local peak = math.min(math.max(y0 + 0.3, G.restY + 1.5), G.topY + 0.4)
	if peak < y0 then
		peak = y0
	end
	local tUp = math.min(math.clamp(0.05 + (peak - y0) * 0.06, 0.05, 0.14), T1 * 0.5)
	local spin0 = b.spin
	local tilt0 = b.tilt
	local add0 = copyPose(add)
	while true do
		local t = os.clock() - t0
		if t >= T1 then
			break
		end
		local y
		local p = 0
		if t < tUp then
			y = lerp(y0, peak, easeOutQuad(t / tUp))
		else
			p = (t - tUp) / (T1 - tUp)
			y = lerp(peak, G.contactY, p ^ 2.6)
		end
		b.pos = barPosAt(y)
		b.yaw = 0
		b.tilt = tilt0 * (1 - p)
		b.spin = spin0 - 2.4 * p * p
		scalePose(add, add0, 1 - p)
		local arch = clamp01(t / tUp) * (1 - p)
		add.fold = add.fold - 0.16 * arch
		add.head = add.head + 0.12 * arch
		if not frame(gen) then
			return
		end
	end

	-- IMPACT (0.29): one frame snaps the plates into the pads, then the hit-stop holds it
	local impactAt = t0 + T1
	b.pos = Vector3.new(G.barX, G.lowY, G.barZ)
	b.yaw = 0
	b.tilt = 0
	clearPose(add)
	S.braceT0 = impactAt
	S.phase = "brace"
	S.chainSlack = 0
	setTrail(0)
	for _, side in ipairs(SIDES) do
		animate(0.9, function(_, elapsed)
			applyPad(side, padCompressAt(elapsed))
		end, function()
			applyPad(side, 0)
		end, 0.016)
		impactFx(side, F)
	end
	CameraRig.shake(0.22 + 0.5 * F, 0.32, 26)
	CameraRig.punch(3 + 6 * F, 0.28)
	Sfx.play("slam", { volume = 0.75 + 0.5 * F, pitch = 1.1 - 0.3 * F })
	hook("onImpact")

	while os.clock() < impactAt + HIT_STOP do
		if not frame(gen) then
			return
		end
	end

	-- pistons flash toward the water, rollers spread, the camera whips after the weights
	firePistons(F)
	Sfx.play("spring", { pitch = 1.05 - 0.2 * F })
	hook("onPistons")
	startChaseCam(impactAt, F)

	-- impact .. splash: weights rattle, the latch flips, they jump (heavy ones hang), then fire down
	local D = TIMING.splash
	local tLatch = math.min(0.085, D * 0.3) -- latch flips open
	local tCock = 0.04 -- the freed weight jumps up against the rail
	local tDrop = tLatch + tCock + ((strength >= 20) and 0.08 or 0) -- heavy weights hang for a beat
	if tDrop > D - 0.07 then
		tDrop = D - 0.07
	end
	local cockH = 0.22 + 0.2 * F
	local pw = 2.4 + 0.8 * F
	local restW = { L = rig.weights.L.rest.Position, R = rig.weights.R.rest.Position }
	local halfW = rig.weights.L.half
	local ySplash = L.waterY + halfW -- weight centre when its bottom touches the water
	local fall = math.max(0.2, restW.L.Y - ySplash)
	local latched = true
	local dropped = false
	local streaks = {}
	for _, side in ipairs(SIDES) do
		S.w[side].mode = "free"
		S.w[side].rot = IDENT
	end
	while true do
		local now = os.clock()
		local tau = now - impactAt
		if tau >= D then
			break
		end
		local off
		if tau < tDrop then
			if latched and tau >= tLatch then
				latched = false
				openLatches()
			end
			off = cockH * easeOutCubic((tau - tLatch) / tCock)
		else
			if latched then
				latched = false
				openLatches()
			end
			if not dropped then
				dropped = true
				Sfx.play("whoosh", { pitch = 1.4 - 0.3 * F, volume = 0.8 })
				for _, side in ipairs(SIDES) do
					speedLines(side)
					emit("spark" .. side, "spark", S.barShown:PointToWorldSpace(rig.bar.chainLocal[side]), 5 + 6 * F)
					streaks[side] = transient(fxPart("Harpoon", Vector3.new(0.14, 0.2, 0.14), IDENT, WHITE, Enum.Material.Neon, 1))
				end
			end
			local p = (tau - tDrop) / (D - tDrop)
			off = cockH - (cockH + fall) * p ^ pw
			S.chainSpeed = (cockH + fall) * pw * p ^ (pw - 1) / (D - tDrop)
		end
		for _, side in ipairs(SIDES) do
			local r0 = restW[side]
			local jx = dropped and 0 or math.sin(now * 90 + SIGN[side]) * 0.025
			S.w[side].pos = Vector3.new(r0.X + jx, r0.Y + off, r0.Z)
			local st = streaks[side]
			if st then
				local len = math.clamp((cockH - off) * 1.6, 0.2, 3.2)
				st.Size = Vector3.new(0.14, len, 0.14)
				st.CFrame = CFrame.new(r0.X, r0.Y + off + halfW + len * 0.5, r0.Z)
				st.Transparency = 0.25
			end
		end
		if not frame(gen) then
			return
		end
	end

	-- SPLASH (0.57): exactly at the waterline
	local vEnd = (cockH + fall) * pw / (D - tDrop)
	local vSink = math.max(vEnd, 26 + 30 * F)
	local scale = 0.85 + 0.45 * F
	for _, side in ipairs(SIDES) do
		local r0 = restW[side]
		S.w[side].pos = Vector3.new(r0.X, r0.Y - fall, r0.Z)
		splashFx(r0.X, r0.Z, scale, F)
		emit("drops" .. side, "drops", Vector3.new(r0.X, L.waterY + 0.1, r0.Z), 16 + 14 * F)
		local st = streaks[side]
		if st then
			animate(0.12, function(k)
				st.Transparency = lerp(0.25, 1, k)
			end, function()
				discard(st)
			end, 0, "fx")
		end
	end
	CameraRig.shake(0.12 + 0.25 * F, 0.25, 20)
	Sfx.play("splash", { volume = 0.8 + 0.4 * F, pitch = 1.1 - 0.25 * F })
	hook("onSplash")

	-- the weights keep diving (the chains stay attached and keep running)
	local parkY = L.waterY - PARK_DEPTH
	S.chainSpeed = vSink
	animate(0.6, function(_, elapsed)
		for _, side in ipairs(SIDES) do
			local r0 = restW[side]
			local y = math.max(parkY, r0.Y - fall - vSink * elapsed - 30 * elapsed * elapsed)
			S.w[side].pos = Vector3.new(r0.X, y, r0.Z)
		end
	end)

	S.camFn = nil -- the camera has reached the water; DiveShow takes over from here
end

-- YIELDS ascend + pose (1.48 s; quick 0.7 s)
function DockShow.breach(cube, info)
	if not ready() or not cube then
		return
	end
	info = info or {}
	if S.phase ~= "brace" then
		-- no slam before this breach: set the stage as if one had happened
		startSequence()
		S.bar.pos = Vector3.new(S.geom.barX, S.geom.contactY, S.geom.barZ)
		S.braceT0 = os.clock() - 5
	end
	local gen = S.gen
	local G = S.geom
	local quick = info.quick == true
	local A = quick and 0.30 or TIMING.ascend
	local Pz = quick and 0.40 or TIMING.pose
	local size = cubeSize(cube)
	local up = L.cubeUp
	local startY = L.waterY - size * 0.5 - 0.6
	local peakY = up.Y + 0.8
	local add = S.av.add
	local b = S.bar
	-- phase 7: tier, size and mutation of the catch (all optional; the cube remembers its own)
	local tier = math.clamp(math.floor(tonumber(info.tier) or tonumber(cube.tier) or 1), 1, 6)
	local sizeName = (type(info.size) == "string") and info.size or cube.sizeName
	local mutation = (type(info.mutation) == "string") and info.mutation or cube.mutation
	local calm = CameraRig.reducedMotion == true
	local tierColor = (Config.tierColors and Config.tierColors[tier]) or WHITE

	-- the cut comes first: the very first frame is the reveal shot
	S.camFn = nil
	CameraRig.set(revealCam())

	-- Legendary and up: cinematic bars for the whole reveal. Epic and up: the scene dims round the
	-- catch and takes the tier's colour; a Secret goes dark first, then flashes (never when calm).
	if tier >= 5 and not quick then
		letterboxFx(A + Pz)
	end
	if tier >= 4 then
		local total = A + Pz
		local hit = A * 0.12
		local dark = (tier >= 6) and 0.3 or ((tier == 5) and 0.14 or 0.08)
		local flash = (tier >= 6) and 0.85 or ((tier == 5) and 0.4 or 0)
		gradeFx(total, function(_, cc, e)
			local fade = 1 - smooth((e - total * 0.45) / (total * 0.5))
			local bright = -dark * fade
			if not calm and flash > 0 and e >= hit then
				bright = bright + flash * math.exp(-(e - hit) * 7)
			end
			cc.Brightness = bright
			cc.Contrast = 0.12 * fade
			cc.TintColor = WHITE:Lerp(tierColor, ((tier >= 5) and 0.35 or 0.2) * fade)
		end)
	end

	S.phase = "breach"
	S.rackT = 1
	S.cube = cube
	S.cubeCF = CFrame.new(up.X, startY, up.Z)
	cubeCall(cube, "setCFrame", S.cubeCF)
	for _, side in ipairs(SIDES) do
		S.w[side].mode = "pod"
	end
	S.chainDirect = 1
	S.chainSlack = 0
	S.chainSpeed = 0
	clearPose(add)
	setTrail(0.5)
	Sfx.play("whoosh", { pitch = 0.8 })

	local function doBreach()
		breachFx(up.X, up.Z, size)
		revealWaterFx(up.X, up.Z, size, tier, tierColor)
		cubeCall(cube, "drip", 1)
		cubeCall(cube, "pulse")
		CameraRig.shake(0.35, 0.4, 20)
		CameraRig.punch(5, 0.3)
		Sfx.play("breach")
		hook("onBreach")
	end

	-- ascend: a beat of strain under the surface, then the cube bursts out and overshoots
	local t0 = os.clock()
	local barFrom = b.pos.Y
	local spin0 = b.spin
	local breached = false
	local kB = 0.12
	while true do
		local t = os.clock() - t0
		if t >= A then
			break
		end
		local k = t / A
		local y
		if k < kB then
			y = startY + 0.6 * easeInQuad(k / kB)
		else
			y = lerp(startY + 0.6, peakY, easeOutCubic((k - kB) / (1 - kB)))
			if not breached then
				breached = true
				doBreach()
			end
		end
		local wob = 1 - k
		S.cubeCF = CFrame.new(up.X, y, up.Z)
			* CFrame.Angles(math.sin(t * 31) * 0.035 * wob, 0, math.sin(t * 26) * 0.045 * wob)

		-- legs drive, then the arms lock out
		local bk = smooth(t / (A * 0.92))
		b.pos = barPosAt(lerp(barFrom, G.topY, bk))
		b.yaw = 0
		b.tilt = math.sin(t * 40) * 0.01 * (1 - bk)
		b.spin = spin0 + 0.5 * bk
		add.squat = 0.3 * (1 - bk) * (1 - bk)
		add.fold = -0.1 * bk
		add.head = 0.2 * bk
		if not frame(gen) then
			return
		end
	end
	if not breached then
		doBreach()
	end

	-- pose: settle with a bounce, glint, drips, the fish flicks and looks at its captor
	local t1 = t0 + A
	local kd = quick and 7 or 4.5
	local wd = quick and 14 or 10
	local flicked, looked, pulsed, dripped = false, false, false, false
	cubeCall(cube, "pulse")
	cubeCall(cube, "drip", 0.7)
	-- the top of the breach is the reveal: the tier's ladder and the mutation's flourish
	revealApexFx(Vector3.new(up.X, peakY, up.Z), size, tier, mutation, sizeName, tierColor)
	-- Legendary and up: a slow-motion beat as the cube hangs at the top (the pose still ends on time)
	local beat = (tier >= 5 and not quick and not calm) and 0.32 or 0
	local slow = 0.28
	while true do
		local real = os.clock() - t1
		if real >= Pz then
			S.cubeRate = nil
			break
		end
		local tau = real
		if beat > 0 then
			if real < beat then
				tau = real * slow
				S.cubeRate = slow
			else
				tau = beat * slow + (real - beat) * (Pz - beat * slow) / (Pz - beat)
				S.cubeRate = nil
			end
		end
		local y = up.Y + 0.8 * damped(tau, kd, wd)
		S.cubeCF = CFrame.new(up.X, y, up.Z) * CFrame.Angles(0, 0, math.sin(tau * 9) * 0.03 * math.exp(-4 * tau))
		-- tiny settle at lock-out
		b.pos = barPosAt(G.topY - 0.14 * math.exp(-9 * tau) * math.sin(tau * 16))
		b.tilt = 0
		add.squat = 0.1 * math.exp(-9 * tau) * math.sin(tau * 16)
		add.fold = -0.1
		add.head = 0.2
		local f = tau / Pz
		if not flicked and f >= 0.12 then
			flicked = true
			cubeCall(cube, "flick")
		end
		if not dripped and f >= 0.3 then
			dripped = true
			cubeCall(cube, "drip", 0.5)
		end
		if not looked and f >= 0.4 then
			looked = true
			cubeCall(cube, "lookAt", headPosition())
		end
		if not pulsed and f >= 0.5 then
			pulsed = true
			cubeCall(cube, "pulse")
		end
		if not frame(gen) then
			S.cubeRate = nil
			return
		end
	end
	S.cubeRate = nil
	if not flicked then
		cubeCall(cube, "flick")
	end
	if not looked then
		cubeCall(cube, "lookAt", headPosition())
	end

	-- hand over to the held driver (keeps the scene alive every frame)
	add.squat = 0
	add.fold = -0.1
	add.head = 0.2
	setTrail(0)
	S.heldT0 = os.clock()
	S.nextDrip = S.heldT0 + 0.3
	S.phase = "held"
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

-- YIELDS about 4.5 s. The big lob: the avatar heaves the bar, the cube sails high over the plaza
-- into the plot, brakes above the hatch in the glass floor (Config.bayCubeCenter), tips over
-- and pours: the water lets go as a short stream through the opening, the animal drops through
-- into the aquarium under the floor (splash and ripples on the tank's surface, hooks.onLand(slot)),
-- grows to its tank size and swims off under the glass to Config.tankHome(slot). The camera
-- whips round to look down at the hatch, then eases back behind the avatar. Leaves the emptied
-- cube (water invisible, its creature at home in the tank) for the Controller to destroy.
-- (Without Config.layout.hatch it is the old delivery over the rim of an open-topped tank.)
function DockShow.dockTo(cube, slotIndex, info)
	if not ready() or not cube then
		return
	end
	info = info or {}
	local gen = S.gen
	local G = S.geom
	local size = cubeSize(cube)
	local slot = slotIndex
	local carry = info.carry == true -- phase 10: the cube comes from the player's hands (see below)
	-- (phase 18) the hatch and the territory of the local player's own tank
	local okT, target = pcall(MyLot.bayCubeCenter, slot, size)
	if not okT or typeof(target) ~= "Vector3" then
		warn("[DockShow] dockTo: bad slot " .. tostring(slotIndex))
		slot = 1
		target = MyLot.bayCubeCenter(1, size)
	end
	local okH, home = pcall(MyLot.tankHome, slot)
	if not okH or typeof(home) ~= "Vector3" then
		home = Vector3.new(target.X, L.tank.center.Y, target.Z)
	end
	local tank = L.tank
	local surfaceY = tank.center.Y + tank.size.Y * 0.5
	-- the hatch in the glass plot floor (the tank is under it); floorY = what the cube must clear
	local hatch = L.hatch
	local floorY = hatch and hatch.center.Y or surfaceY
	local dropX, dropZ = target.X, target.Z
	target = Vector3.new(target.X, math.max(target.Y, floorY + size * 0.5 + 0.5), target.Z)
	-- (phase 17) the COPY's rarity: what the Controller passes (Result.tier), else what the cube was built with
	local copyTier = math.clamp(math.floor(tonumber(info.tier) or tonumber(cube.tier) or 1), 1, 6)
	local big = clamp01((copyTier - 1) / 5)
	-- in the tank the creature is much bigger than in its cube: it grows as it dives
	local grow = 1
	if hatch then
		pcall(function()
			local FishFactory = require(Ocean:WaitForChild("FishFactory"))
			-- phase 7: a bigger size swims bigger in the tank too (info.size, or what the cube was built with)
			local sizeName = (type(info.size) == "string") and info.size or cube.sizeName
			-- (phase 17) by the copy's rarity, exactly like the exhibit the server builds for it
			-- (phase 20) at its share of this tank's ONE habitat scale (FishFactory.tankPlan over the
			-- residents of the local player's tank with this one in its slot): the length the server's
			-- exhibit will have; it grows (or shrinks) into it as it dives, and rests inside the water
			local tankLen = nil
			if type(FishFactory.tankPlan) == "function" then
				local list = {}
				local pier = MyLot.pier()
				local exhibits = pier and pier:FindFirstChild("Exhibits")
				if exhibits then
					for _, ex in ipairs(exhibits:GetChildren()) do
						local s = tonumber(string.match(ex.Name, "^Exhibit(%d+)$"))
						local id = ex:GetAttribute("SpeciesId")
						if s and s ~= slot and id ~= nil then
							list[#list + 1] = { slot = s, id = id, size = ex:GetAttribute("SizeName"), tier = ex:GetAttribute("Tier"), mutation = ex:GetAttribute("Mutation") }
						end
					end
				end
				local mutation = (type(info.mutation) == "string") and info.mutation or cube.mutation
				list[#list + 1] = { slot = slot, id = cube.speciesId, size = sizeName, tier = copyTier, mutation = mutation }
				local entry = FishFactory.tankPlan(list).bySlot[slot]
				tankLen = entry and entry.length
			end
			tankLen = tankLen or FishFactory.tankLength(cube.speciesId, sizeName, copyTier)
			grow = math.clamp(tankLen / FishFactory.lengthOf(cube.fish), 0.05, 16)
			if type(FishFactory.tankRest) == "function" and type(FishFactory.extentOf) == "function" then
				home = MyLot.point(FishFactory.tankRest(Config.tankHome(slot), FishFactory.extentOf(cube.fish) * grow))
			elseif sizeName and sizeName ~= "Standard" and type(FishFactory.tankCenter) == "function" then
				-- it arrives where the server's exhibit will stand: a tall body rests clear of the
				-- bed and the surface
				local extent = FishFactory.extentOf(cube.fish) * grow
				home = FishFactory.tankCenter(home, extent.Y, extent.Z)
			end
		end)
	end

	S.phase = "dock"
	S.cube = cube
	if not S.cubeCF then
		local okC, cf = cubeCall(cube, "getCFrame")
		S.cubeCF = (okC and typeof(cf) == "CFrame") and cf or CFrame.new(L.cubeUp)
	end
	local from = S.cubeCF.Position
	local f = L.feetMarker
	local turn = (target.X - f.X < 0) and 1 or -1 -- +yaw turns toward -X
	local side = (target.X > tank.center.X) and 1 or -1 -- the cube tips toward the middle of the tank
	if hatch then
		-- it stops beside the opening, so the low edge of the tipped cube hangs over its middle
		target = target + Vector3.new(side * size * 0.55, 0, 0)
	end
	local yawT = turn * 1.15
	local pull = from + (carry and Vector3.new(0, -0.4, 0) or Vector3.new(0, -0.6, 0.9))
	local span = Vector3.new(target.X - pull.X, 0, target.Z - pull.Z).Magnitude
	local W = 0.25 -- wind-up
	local FL = math.clamp(0.55 + span * 0.015, carry and 0.65 or 0.8, 1.7) -- flight
	local TIP, POUR, R = 0.32, hatch and 1.5 or 0.7, 0.75
	local kS = hatch and 0.3 or 0.4 -- share of the pour the animal takes to slide out of the cube
	local H = math.clamp(span * 0.225, carry and 2.2 or 5, 16) -- how far the arc rises above the straight line
	local glassOver, growT0 = nil, 0
	if hatch and type(hatch.frontZ) == "number" and type(hatch.clearY) == "number" then
		-- (phase 23, AQUAQA24) the glass aquarium stands ON the plot, its hatch in the lid: the cube
		-- pours from high enough that its tipped corners (and the bounce) stay clear of the lid and
		-- the hatch's brass rim, and the arc clears the room's top front edge with the turning cube's
		-- whole extent; from beside, behind or inside the room it goes up first, then across
		target = Vector3.new(target.X, math.max(target.Y, hatch.center.Y + 1.3 + size * 0.75), target.Z)
		local function ease(u)
			return 1.15 * u + 0.4 * u * u - 0.55 * u * u * u
		end
		-- (a carried cube is hand-sized at the start: it swells back in flight)
		local okS, s0 = cubeCall(cube, "getScale")
		local edge0 = size * ((okS and type(s0) == "number") and math.clamp(s0, 0.05, 1) or 1)
		local Hn, over, len, exitEu = glassLob(hatch, L.glass, pull, target, H, function(u)
			local e = ease(u)
			return 4 * e * (1 - e)
		end, ease, function(u)
			return CFrame.Angles(0, turn * 2 * math.pi * smooth(u), 0) * CFrame.Angles(math.sin(math.pi * u) * 0.35, 0, math.sin(2 * math.pi * u) * 0.12)
		end, function()
			return size
		end, edge0, L.lotOffsets)
		if Hn then
			H = Hn
		else
			glassOver = over
			FL = math.clamp(len * 0.03, FL, 2.2)
			if exitEu and exitEu > 0 then
				-- a carried cube stays hand-sized until the top of the rise (out of the tunnel's
				-- mouth, away from the wall it was held at, above every room)
				local uo = 0
				while uo < 1 and ease(uo) < exitEu do
					uo = uo + 0.01
				end
				growT0 = W + FL * uo
			end
		end
	end
	local tFly = W
	local tTip = tFly + FL
	local tPour = tTip + TIP
	local tBack = tPour + POUR
	local total = tBack + R
	local add = S.av.add
	local calm = CameraRig.reducedMotion
	local t0 = os.clock()
	local barTop = S.bar.pos.Y
	local heldY = barTop

	-- camera: tilt up after the launch, whip round while the cube sails overhead, frame the tank
	-- so the cube drops into shot for the pour and the splash, then ease back behind the avatar
	local camTo, camLook
	local camArc = 4
	if hatch then
		-- from inside the plot, looking down at the hatch: the cube tips in the top of the frame,
		-- the animal drops through the floor and swims off under the glass
		camTo = Vector3.new(dropX + 1.5, floorY + 6.7, dropZ - 13)
		camLook = Vector3.new(dropX, floorY - 1.2, dropZ)
		camArc = 6.5 -- the way round goes over the name board on the plot gate
	else
		local front = tank.center.Z - tank.size.Z * 0.5
		camTo = Vector3.new(tank.center.X + (target.X - tank.center.X) * 0.35, surfaceY + 2.2, front - 20)
		camLook = Vector3.new(target.X, surfaceY + 0.4, tank.center.Z)
	end
	local camPush = (camLook - camTo).Unit * 1.6
	local backCF, backFov = behindCam()
	-- Phase 10 (carry): the cube comes from the player's hands, wherever he stands. Nothing holds
	-- the avatar and no weights hang on the cube; the camera leaves from the player's own view
	-- and returns to it, moved by however far he has walked meanwhile.
	local carryRoot, carryFrom = nil, nil
	if carry then
		if not CameraRig.isActive() then
			CameraRig.begin() -- the caller gives the camera back (CameraRig.finish), as after any dock
		end
		local char = player and player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			carryRoot, carryFrom = root, root.Position
		end
		backCF, backFov = CameraRig.getCFrame(), CameraRig.getFov()
		camArc = math.clamp((backCF.Position - camTo).Magnitude * 0.12, 0, 6.5)
	end
	local function backNow()
		if carryRoot and carryRoot.Parent then
			return backCF + (carryRoot.Position - carryFrom)
		end
		return backCF
	end
	S.camFn = nil
	if not calm then
		local c0 = CameraRig.getCFrame()
		local fov0 = CameraRig.getFov()
		local yaw0, pitch0 = yawPitchOf(c0)
		local yaw1, pitch1 = yawPitchOf(CFrame.lookAt(camTo, camLook))
		local yawB, pitchB = yawPitchOf(backCF)
		local panA = tFly + 0.1
		local panB = panA + math.min(0.95, FL * 0.65)
		S.camFn = function(now)
			local t = now - t0
			local pos, yaw, pitch, fov
			if t < tBack then
				local e = easeInOutCubic((t - panA) / (panB - panA))
				local arc = math.sin(math.pi * e)
				-- watch the cube climb, then come round ahead of it (up and over the plot gate)
				local climb = smooth((t - tFly) / 0.3) * (1 - e)
				local push = smooth((t - tTip) / (tBack - tTip)) * e
				pos = c0.Position:Lerp(camTo, e) + Vector3.new(0, camArc * arc, 0) + camPush * push
				yaw = lerpAngle(yaw0, yaw1, e)
				pitch = lerp(pitch0, pitch1, e) + 0.3 * climb + 0.35 * arc
				-- once round, tilt up to pick the cube out of the sky and follow it down to the tank
				local ccf = S.cubeCF
				if ccf and t < tTip + 0.3 then
					local d = ccf.Position - pos
					local ahead = math.sqrt(d.X * d.X + d.Z * d.Z)
					local want = math.clamp(math.atan2(d.Y, math.max(ahead, 1)) - 0.1, pitch1, pitch1 + 0.45)
					local w = smooth((e - 0.6) / 0.4) * (1 - smooth((t - tTip) / 0.3))
					pitch = pitch + (want - pitch1) * w
				end
				fov = lerp(fov0, 56, e)
			else
				local e = easeInOutCubic((t - tBack) / R)
				pos = (camTo + camPush):Lerp(backNow().Position, e) + Vector3.new(0, (carry and 1 or 3) * math.sin(math.pi * e), 0)
				yaw = lerpAngle(yaw1, yawB, e)
				pitch = lerp(pitch1, pitchB, e)
				fov = lerp(56, backFov, e)
			end
			return CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0), fov
		end
	end

	local detached, arrived, poured, misted, landed, delivered = carry, false, false, false, false, false
	-- a carried cube was shrunk to fit the hands (CarryView): it swells back to its full size
	-- while it flies, at the pace its creature grows back (CubeView relaxes that by itself)
	local scale0 = nil
	do
		local okS, s = cubeCall(cube, "getScale")
		if okS and type(s) == "number" and math.abs(s - 1) > 0.01 then
			scale0 = s
		end
	end
	local panned = false
	local fishFrom, lip, entry = nil, nil, nil
	local streamA, streamB = nil, nil

	-- the cube is empty: its fish stays in the tank, the scene lets go of it
	local function deliver()
		if delivered then
			return
		end
		delivered = true
		if not detached then
			detached = true
			returnWeights(0.3)
		end
		if not landed then
			landed = true
			hook("onLand", slotIndex)
		end
		if streamA then
			discard(streamA)
			streamA = nil
		end
		if streamB then
			discard(streamB)
			streamB = nil
		end
		cubeCall(cube, "lookAt", nil)
		cubeCall(cube, "setWater", 0)
		cubeCall(cube, "setScale", 1)
		cubeCall(cube, "setSwim", 1, grow)
		cubeCall(cube, "setFishFree", CFrame.new(home))
		S.cube = nil
		S.cubeCF = nil
		S.docked = cube
		S.dockedAt = os.clock()
		if calm then
			CameraRig.tween(backNow(), backFov, R, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		end
	end

	while true do
		local t = os.clock() - t0
		if t >= total then
			break
		end

		-- the avatar: wind up, heave with a hop, follow through and watch, then back to the rack
		if t < tFly then
			local e = math.sin(t / W * math.pi * 0.5)
			add.squat = 0.34 * e
			add.fold = 0.1 * e
			add.twist = -turn * 0.18 * e
			setBarSwing(barTop - 0.35 * e, -turn * 0.18 * e, 0)
		elseif t < tBack then
			local tf = t - tFly
			local s = easeOutCubic(tf / 0.35)
			local swoop = math.sin(math.pi * clamp01(tf / 0.5))
			local ease = smooth((tf - 0.6) / 0.8)
			add.squat = 0.34 * (1 - s)
			add.rise = 0.28 * math.sin(math.pi * clamp01(tf / 0.42))
			add.fold = lerp(0.1, -0.22, s) + 0.14 * ease
			add.twist = lerp(-turn * 0.18, turn * 0.55, s)
			add.headYaw = turn * 0.7 * smooth(tf / 0.5)
			add.head = 0.25 * s - 0.1 * ease
			heldY = barTop - 0.35 * (1 - s) + 0.3 * swoop - 0.45 * ease
			setBarSwing(heldY, lerp(-turn * 0.18, yawT, s), turn * 0.2 * swoop)
			if calm and not panned and tf >= 0.1 then
				panned = true
				CameraRig.tween(CFrame.lookAt(camTo, camLook), 56, 0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
			end
		else
			local s = easeInOutCubic((t - tBack) / R)
			add.squat = 0
			add.rise = 0
			add.fold = -0.08 * (1 - s)
			add.twist = turn * 0.55 * (1 - s)
			add.headYaw = turn * 0.7 * (1 - s)
			add.head = 0.15 * (1 - s)
			setBarSwing(lerp(heldY, G.restY, s), yawT * (1 - s), 0)
		end

		if scale0 and t < tPour then
			cubeCall(cube, "setScale", lerp(scale0, 1, 1 - math.exp(-6 * math.max(0, t - growT0))))
		end

		-- the cube
		if t < tFly then
			-- anticipation: tugged down and toward the avatar
			local e = math.sin(t / W * math.pi * 0.5)
			S.cubeCF = CFrame.new(from:Lerp(pull, e)) * CFrame.Angles(0.06 * e, 0, 0)
		elseif t < tTip then
			-- the lob: fast off the bar, one lazy turn, braking onto its spot above the tank
			local u = (t - tFly) / FL
			local eu = 1.15 * u + 0.4 * u * u - 0.55 * u * u * u
			local pos = pull:Lerp(target, eu) + Vector3.new(0, 4 * H * eu * (1 - eu), 0)
			if glassOver then
				pos = glassOver(u) -- (AQUAQA24) up and over the glass room
			end
			S.cubeCF = CFrame.new(pos)
				* CFrame.Angles(0, turn * 2 * math.pi * smooth(u), 0)
				* CFrame.Angles(math.sin(math.pi * u) * 0.35, 0, math.sin(2 * math.pi * u) * 0.12)
			if not detached and u >= 0.1 then
				detached = true
				returnWeights(0.5)
				Sfx.play("whoosh", { pitch = 0.75, volume = 1.1 })
			end
		elseif t < tBack then
			if not detached then
				detached = true
				returnWeights(0.3)
			end
			if not arrived then
				arrived = true
				cubeCall(cube, "lookAt", nil)
				cubeCall(cube, "pulse")
				cubeCall(cube, "drip", 0.6)
				Sfx.play("thud", { volume = 0.5, pitch = 1.4 })
			end
			-- brakes with a bounce and tips over toward the middle of the tank
			local tau = t - tTip
			local k = clamp01(tau / TIP)
			local y = target.Y + size * 0.22 * easeOutCubic(k) - 0.6 * math.exp(-8 * tau) * math.sin(17 * tau)
			local roll = side * (1.95 * easeOutBack(k) + 0.05 * math.sin(tau * 9) * math.exp(-3 * tau))
			S.cubeCF = CFrame.new(target.X, y, target.Z) * CFrame.Angles(0, 0, roll)

			if t >= tPour then
				local kp = (t - tPour) / POUR
				if not poured then
					poured = true
					local okF, fcf = cubeCall(cube, "getFishCFrame")
					fishFrom = (okF and typeof(fcf) == "CFrame") and fcf or S.cubeCF
					-- the lip: the low edge of the tipped cube
					lip = Vector3.new(target.X - side * size * 0.55, y - size * 0.4, target.Z)
					if hatch then
						entry = Vector3.new(dropX, surfaceY, dropZ) -- straight down through the opening
					else
						entry = Vector3.new((lip.X + home.X) * 0.5, surfaceY, home.Z)
					end
					streamA = transient(fxPart("Pour", Vector3.new(0.2, 0.2, 0.2), CFrame.new(lip), AQUA, Enum.Material.Glass, 0.35))
					streamB = transient(fxPart("PourCore", Vector3.new(0.1, 0.1, 0.1), CFrame.new(lip), FOAM, Enum.Material.Neon, 0.3))
					cubeCall(cube, "setSwim", 2.4, 1)
					cubeCall(cube, "drip", 1)
					Sfx.play("bubble", { pitch = 0.9, volume = 0.9 })
				end

				-- the water lets go: a short stream that thins as the cube empties
				local head = clamp01(kp / 0.16)
				local tail = smooth((kp - 0.62) / 0.38)
				local topY = lerp(lip.Y, surfaceY, tail)
				local botY = lerp(lip.Y, surfaceY, head * head)
				local len = math.max(0.05, topY - botY)
				local w = math.max(0.06, size * 0.3 * (1 - 0.75 * smooth(kp)))
				local mid = Vector3.new(lip.X, (topY + botY) * 0.5, lip.Z)
				streamA.Size = Vector3.new(w, len, w * 0.8)
				streamA.CFrame = CFrame.new(mid) * CFrame.Angles(0, kp * 3, 0)
				streamA.Transparency = lerp(0.35, 0.85, tail)
				streamB.Size = Vector3.new(w * 0.45, len, w * 0.4)
				streamB.CFrame = CFrame.new(mid) * CFrame.Angles(0, -kp * 5, 0)
				streamB.Transparency = lerp(0.3, 0.9, tail)
				if not misted and head >= 1 then
					misted = true
					local sp = Vector3.new(lip.X, surfaceY + 0.06, lip.Z)
					ringFx(sp, 0.6, math.min(2.6, tank.size.Z - 1), 0.5, FOAM, 0.35, 0, 0.06)
					emit("puff", "puff", sp, 10)
				end
				cubeCall(cube, "setWater", 1 - smooth(kp * 1.2))
				cubeCall(cube, "setScale", 1 - 0.4 * smooth(kp))

				-- the animal slides out, dives nose first and levels out at home, facing the lot
				local pos, cf
				if kp < kS then
					local a = kp / kS
					local p0 = fishFrom.Position
					local flat = p0:Lerp(entry, smooth(a))
					pos = Vector3.new(flat.X, p0.Y + 0.5 * math.sin(math.pi * a) * (1 - a) + (entry.Y - p0.Y) * a * a, flat.Z)
					local dive = CFrame.lookAt(pos, pos + Vector3.new(side * 0.3, -1, 0), Vector3.new(side, 0.3, 0))
					cf = (fishFrom.Rotation + pos):Lerp(dive, smooth(a * 1.6))
				else
					local v = (kp - kS) / (1 - kS)
					local e = easeOutCubic(v)
					pos = Vector3.new(
						lerp(entry.X, home.X, e),
						lerp(entry.Y, home.Y, e) - 0.6 * math.sin(math.pi * v) * (1 - v),
						lerp(entry.Z, home.Z, e)
					)
					local dive = CFrame.lookAt(pos, pos + Vector3.new(side * 0.3, -1, 0), Vector3.new(side, 0.3, 0))
					cf = dive:Lerp(CFrame.new(pos), smooth((v - 0.15) / 0.7))
					if hatch then
						-- under the floor: plunge first, then away under the glass toward home, growing
						-- into its tank size on the way; it arrives level, as the exhibit will stand
						local ev = easeOutCubic(math.min(1, v / 0.55))
						local eh = easeInOutCubic(v)
						pos = Vector3.new(lerp(entry.X, home.X, eh), lerp(entry.Y, home.Y, ev), lerp(entry.Z, home.Z, eh))
						local away = Vector3.new(home.X - entry.X, 0, home.Z - entry.Z)
						if away.Magnitude < 0.5 then
							away = Vector3.new(0, 0, -1)
						end
						local plunge = CFrame.lookAt(pos, pos + Vector3.new(side * 0.3, -1, 0), Vector3.new(side, 0.3, 0))
						cf = plunge:Lerp(CFrame.lookAt(pos, pos + away), smooth((v - 0.15) / 0.4))
						cf = cf:Lerp(CFrame.new(pos), smooth((v - 0.72) / 0.28))
						cubeCall(cube, "setSwim", 2.4 - 1.4 * v, lerp(1, grow, smooth(v / 0.7)))
					end
					if not landed then
						landed = true
						-- splash and ring at the tank's water surface
						local sp = Vector3.new(entry.X, surfaceY, entry.Z)
						local reach = math.max(1.5, math.min(tank.size.Z - 0.8, 3.6 + 1.4 * big))
						columnFx(sp, 0.9 + 0.3 * big, 2.4 + 1.6 * big, 0.5, FOAM, 0.15, 0)
						columnFx(sp, 1.5 + 0.4 * big, 1.5 + 1.0 * big, 0.6, AQUA, 0.4, 0)
						ringFx(sp + Vector3.new(0, 0.06, 0), 1.0, reach, 0.6, FOAM, 0.25, 0, 0.08)
						ringFx(sp + Vector3.new(0, 0.06, 0), 0.8, reach * 0.7, 0.8, WHITE, 0.5, 0.1, 0.06)
						if hatch then
							-- the splash comes up through the opening; a ring of light runs out over the glass
							emit("breach", "drops", Vector3.new(sp.X, floorY + 0.3, sp.Z), 14 + 14 * big)
							ringFx(Vector3.new(sp.X, floorY + 0.14, sp.Z), hatch.radius * 2, hatch.radius * 2 + 5 + 3 * big, 0.7, AQUA, 0.3, 0, 0.1)
						else
							emit("breach", "drops", sp + Vector3.new(0, 0.1, 0), 14 + 14 * big)
						end
						CameraRig.shake(0.1 + 0.12 * big, 0.22, 22)
						Sfx.play("splash", { volume = 0.9, pitch = 1.15 })
						cubeCall(cube, "flick")
						hook("onLand", slotIndex)
					end
				end
				cubeCall(cube, "setFishFree", cf)
			end
		else
			deliver()
		end

		if not frame(gen) then
			return
		end
	end

	deliver()
	S.camFn = nil
	if not calm then
		CameraRig.set(backNow(), backFov)
	end
	clearPose(add)
	setBarSwing(G.restY, 0, 0)
	S.phase = "post"
end

-- YIELDS ~1.0 s
function DockShow.releaseCatch(cube)
	if not ready() or not cube then
		return
	end
	local gen = S.gen
	local G = S.geom
	local size = cubeSize(cube)
	local add = S.av.add

	S.phase = "release"
	S.cube = cube
	if not S.cubeCF then
		local okC, cf = cubeCall(cube, "getCFrame")
		S.cubeCF = (okC and typeof(cf) == "CFrame") and cf or CFrame.new(L.cubeUp)
	end
	local from = S.cubeCF.Position
	local sunkY = L.waterY - size * 0.5 - 0.5
	local barFrom = S.bar.pos.Y
	local T1, T2 = 0.5, 0.5
	local t0 = os.clock()
	local splashed = false
	local detached = false

	local function doSplash()
		splashed = true
		splashFx(from.X, from.Z, math.max(1, size * 0.45), 0.2)
		emit("breach", "drops", Vector3.new(from.X, L.waterY + 0.1, from.Z), 20)
		CameraRig.shake(0.12, 0.22, 20)
		Sfx.play("splash")
	end

	while true do
		local t = os.clock() - t0
		if t >= T1 + T2 then
			break
		end
		if t < T1 then
			-- the bar lowers, the cube sinks back
			local k = t / T1
			local y = lerp(from.Y, sunkY, easeInQuad(k))
			S.cubeCF = CFrame.new(from.X, y, from.Z)
			S.bar.pos = barPosAt(lerp(barFrom, G.restY, easeInOutCubic(k)))
			S.bar.tilt = 0
			scalePose(add, add, 1 - k)
			if not splashed and y - size * 0.5 <= L.waterY then
				doSplash()
			end
		else
			if not splashed then
				doSplash()
			end
			if not detached then
				detached = true
				returnWeights(0.42)
				cubeCall(cube, "flick")
				cubeCall(cube, "lookAt", Vector3.new(from.X, sunkY - 12, from.Z - 40))
				S.bar.pos = barPosAt(G.restY)
				clearPose(add)
			end
			-- the water lets go and the animal swims away, outward and down
			local k = (t - T1) / T2
			cubeCall(cube, "setWater", 1 - easeOutCubic(k * 1.5))
			local e = easeInQuad(k)
			S.cubeCF = CFrame.new(from.X, sunkY - 5 * e, from.Z - 13 * e)
		end
		if not frame(gen) then
			return
		end
	end

	S.cube = nil
	S.cubeCF = nil
	cubeCall(cube, "destroy")
	if not detached then
		returnWeights(0.3)
	end
	S.bar.pos = barPosAt(G.restY)
	clearPose(add)
	S.phase = "post"
end

-- Phase 10 (CARRY). Leaves the reveal without docking or releasing; non-yielding. Only while the
-- cube hangs on the chains (after DockShow.breach: phase "held"; a running breach is cut short).
--   * the avatar is free AT ONCE (movement, Animate, anchoring: as after finish());
--   * the bar, the weights and the chains ease back to rest in 0.35 s by themselves: this call
--     replaces DockShow.finish() (calling finish() afterwards is harmless);
--   * the cube is NOT destroyed and nothing here drives it any more: it is returned, alive, at
--     its place over the water. The caller takes it over in the same frame
--     (CarryView.start({ ..., cube = cube })) or destroys it;
--   * CameraRig is not touched: the caller calls CameraRig.finish().
-- Returns nil (and changes nothing) when there is no cube to hand over.
-- Later, from wherever the player stands: DockShow.dockTo(cube, slot, { ..., carry = true }).
function DockShow.handOver()
	if not S.inited then
		return nil
	end
	local cube = S.cube
	if not cube or (S.phase ~= "held" and S.phase ~= "breach") then
		return nil
	end
	S.cubeRate = nil
	cubeCall(cube, "lookAt", nil)
	if S.cubeCF then
		cubeCall(cube, "setCFrame", S.cubeCF)
	end
	releaseAvatar()
	if rigAlive() then
		DockShow.finish()
	else
		DockShow.cancel()
	end
	return cube
end

-- non-yielding: everything eases back to rest in 0.35 s. Does not touch CameraRig.
function DockShow.finish()
	if not S.inited or S.phase == "idle" or S.phase == "finish" then
		return
	end
	if not rigAlive() then
		DockShow.cancel()
		return
	end
	S.gen = S.gen + 1
	clearAnims("scene")
	S.camFn = nil
	S.cube = nil
	S.cubeCF = nil
	S.phase = "finish"
	S.chainSpeed = 0
	setTrail(0)

	local rig = S.rig
	local b = S.bar
	local av = S.av
	local restPos = rig.bar.rest.Position
	local fromPos, fromYaw, fromTilt, fromSpin = b.pos, b.yaw, b.tilt, b.spin
	local direct0, slack0 = S.chainDirect, S.chainSlack
	local grip0, stand0, yaw0 = av.grip, av.standW, av.yaw
	local add0 = copyPose(av.add)
	local wFrom = {}
	for _, side in ipairs(SIDES) do
		applyPad(side, 0)
		applyPiston(side, 0, 0)
		local W = S.w[side]
		if W.mode ~= "rest" then
			W.mode = "free"
			wFrom[side] = { pos = W.pos, rot = W.rot }
		end
	end

	animate(0.35, function(k)
		local e = easeInOutCubic(k)
		b.pos = fromPos:Lerp(restPos, e)
		b.yaw = fromYaw * (1 - e)
		b.tilt = fromTilt * (1 - e)
		b.spin = fromSpin * (1 - e)
		for _, side in ipairs(SIDES) do
			local wf = wFrom[side]
			if wf then
				local W = S.w[side]
				W.pos = wf.pos:Lerp(rig.weights[side].rest.Position, e)
				W.rot = wf.rot:Lerp(IDENT, e)
			end
		end
		S.chainDirect = direct0 * (1 - e)
		S.chainSlack = lerp(slack0, REST_SLACK, e)
		av.yaw = yaw0 * (1 - e)
		scalePose(av.add, add0, 1 - e)
		-- the hands leave the bar over the last part of the move
		local g = clamp01((k - 0.6) / 0.4)
		av.grip = grip0 * (1 - g)
		av.standW = lerp(stand0, 1, g)
		if k >= 0.8 then
			S.rackT = 0 -- the rack hooks slide back under the shaft as it arrives
		end
	end, function()
		Sfx.play("clack", { pitch = 0.9, volume = 0.7 })
		hardRestore()
	end)
end

-- immediate hard restore of everything; also aborts any running yielding call
function DockShow.cancel()
	S.gen = S.gen + 1
	clearAnims(nil)
	for inst in pairs(S.transient) do
		inst:Destroy()
	end
	table.clear(S.transient)

	hardRestore()
end

-- Training moved to the pull-up bar (see TrainShow). Kept as a harmless no-op for old callers.
function DockShow.trainRep() end

return DockShow
