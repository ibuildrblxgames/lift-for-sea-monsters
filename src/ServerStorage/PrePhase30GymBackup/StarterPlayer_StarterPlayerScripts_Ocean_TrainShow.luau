--!nonstrict
-- LIFT THE OCEAN! / TrainShow (client). The pull-up station: the avatar hops up, catches the
-- bar, does REAL pull-ups (one per rep() call) and drops back to the deck.
--
-- Public API (see CONTRACT2.md, "Training show"):
--   TrainShow.init()            idempotent warm-up (pooled particles, player controls)
--   TrainShow.hooks             lead sets: onGrab(), onRepTop(), onDrop()   (extras: onLetGo(), onDone())
--   TrainShow.begin() -> bool   hop to the bar and hang. Movement locked, Animate disabled.
--   TrainShow.rep(gain) -> bool non-yielding: one pull-up (0.54 s at the automatic 0.6 s cadence of
--                               phase 10b: Config.tuning.training.interval). Queues at most one more.
--                               With that cadence the Controller calls rep() when the server has just
--                               completed a rep (Notice "Trained"): the pull then starts 0.4 s later, so
--                               its highest point meets the NEXT completed rep (the gym screen's pops).
--   TrainShow.finish()          non-yielding: let go, land, give the avatar back (~0.4 s).
--   TrainShow.cancel()          immediate hard restore. Idempotent. Safe from death / respawn.
--   TrainShow.isActive() -> bool   true from begin() until the avatar has been given back
--   TrainShow.isHanging() -> bool  true while the hands are on the bar
--   TrainShow.floorCFrame()        floor midpoint between the station's posts, X along the bar,
--                                  Y up: where TidefitFX.Pull wants its origin (scale 1)
--   TrainShow.stationLevel()       level 1..15 of the pull-up station standing there now
--
-- How it is put together
--   * Everything is a pure function of os.clock(): the hop, each rep and the drop are small
--     timelines evaluated every frame. Nothing here yields (hooks run in their own threads).
--   * One Stepped handler owns the avatar while active: it places the anchored
--     HumanoidRootPart and writes every joint's Transform (Motor6D or AnimationConstraint).
--   * The body hangs FROM THE SHOULDERS: the pose picks where the middle of the shoulders is
--     relative to the bar (below it, a little behind it, swung about it), the root is solved
--     backwards from that, and each arm is solved with an exact two-bone IK so the hand
--     centres sit on the bar axis for any avatar proportions.
--   * One render-step callback (just before CameraRig's) drives the training shot through
--     CameraRig.set. CameraRig.begin / finish belong to the Controller.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local CameraRig = require(script.Parent:WaitForChild("CameraRig"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))
local MyLot = require(script.Parent:WaitForChild("MyLot"))

-- (phase 18) Config.layout on the LOCAL PLAYER'S OWN LOT: the pull-up positions (pullup.barCenter,
-- standPos) are already moved to his lot; the rig itself is read from his pier (findBarPart)
local L = MyLot.layout

local TrainShow = {}
TrainShow.hooks = {}

local player = Players.LocalPlayer

----------------------------------------------------------------------------------------
-- constants
----------------------------------------------------------------------------------------
local BIND_NAME = "OceanTrainShow"
local IDENT = CFrame.new()
local UP = Vector3.new(0, 1, 0)
local XAXIS = Vector3.new(1, 0, 0)

-- one rep (seconds): scapular set -> hard pull -> hold at the top -> controlled descent -> settle
local REP_TIME = 0.85
local T_SET = 0.10
local T_PULL = 0.30
local T_HOLD = 0.08
local T_DOWN = 0.27

local HOP_TIME = 0.35 -- plus a little per stud of distance
local HOP_CROUCH = 0.26 -- share of the hop spent crouching
local LAND_TIME = 0.26

-- dead-hang posture
local LEAN0 = 0.05 -- body pitch (legs a touch forward: hollow hang)
local ARCH0 = 0.03 -- waist
local HEAD0 = 0.02 -- head level (it sits just under the bar)
local HIP0 = 0.03
local KNEE0_R = -0.10
local KNEE0_L = -0.14
local ANKLE0 = -0.30 -- feet droop
local SWIVEL_TOP = 0.75 -- how far the elbows roll down/in at the top of the pull (radians)

-- training shot, in the bar's frame (x = along the bar, -z = out to sea)
-- (framed for the owner's stations: posts at +-3.48, up to 11 studs tall and 13 wide. The lens
-- must stay inside the plot: the gate posts stand 10 studs in front of the bar.)
local CAM_OFFSET = Vector3.new(3.2, -2.0, -8.6)
local CAM_LOOK = Vector3.new(0, -1.7, 0)
local CAM_FOV = 66
local CAM_BLEND = 0.7

local WHITE = Color3.fromRGB(255, 255, 255)
local CHALK = Color3.fromRGB(250, 247, 238)
local HOT = Color3.fromRGB(255, 234, 176)
local GOLD = Color3.fromRGB(255, 190, 70)
local DUST = Color3.fromRGB(236, 222, 196)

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

-- 0 -> 1 with a fast start and an overshoot that grows with c
local function backOut(t, c)
	t = clamp01(t)
	local u = t - 1
	return 1 + (c + 1) * u * u * u + c * u * u
end

----------------------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------------------
local T = {
	inited = false,
	active = false,
	phase = "idle", -- idle | hop | hang | drop
	gen = 0,
	bound = false,
	steppedConn = nil,

	av = { active = false, rig = nil, animate = nil, wasAnchored = false, controlsOff = false },
	rigCache = nil,
	controls = nil,

	bar = nil, -- { frame, center, half, radius }
	geo = nil, -- hang numbers for the current avatar on the current bar
	last = {}, -- joint key -> last pose written (parent axes)
	lastRoot = nil,

	hop = nil,
	rep = nil,
	queued = nil,
	queuedAt = 0, -- os.clock() from which the queued rep may start
	drop = nil,
	finishPending = false,
	blendUntil = 0,

	swayOsc = {},
	bounceOsc = {},

	shownPull = 0, -- for the camera
	shownRise = 0,
	effort = 0,
	cam = nil,

	fx = nil,
	em = {},

	errors = 0,
	warnAt = 0,
}

local scratch = { p = 0, e = 0, setB = 0, tuck = 0, kick = 0, top = 0 }

-- forward declarations
local poseHang, poseDrop, startDrop, startRep, hardRestore

----------------------------------------------------------------------------------------
-- small helpers
----------------------------------------------------------------------------------------
local function hook(name)
	local hooks = TrainShow.hooks
	local fn = hooks and hooks[name]
	if type(fn) ~= "function" then
		return
	end
	task.spawn(function()
		local ok, err = pcall(fn)
		if not ok then
			warn("[TrainShow] hook " .. name .. " failed: " .. tostring(err))
		end
	end)
end

local function throttledWarn(where, err)
	local now = os.clock()
	if now - T.warnAt > 2 then
		T.warnAt = now
		warn("[TrainShow] " .. where .. ": " .. tostring(err))
	end
end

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
	local f = T.fx
	if not f or not f.Parent then
		f = Instance.new("Folder")
		f.Name = "TrainShowFx"
		f.Parent = localFolder()
		T.fx = f
		T.em = {}
	end
	return f
end

-- decaying oscillators (the swing after the catch, the dead-hang bounce)
local function addOsc(list, now, amp, k, w)
	if #list >= 4 then
		table.remove(list, 1)
	end
	table.insert(list, { t0 = now, amp = amp, k = k, w = w })
end

local function sumOsc(list, now)
	local v = 0
	for i = #list, 1, -1 do
		local o = list[i]
		local tau = now - o.t0
		if tau > 6 then
			table.remove(list, i)
		elseif tau >= 0 then
			v = v + o.amp * math.exp(-o.k * tau) * math.sin(o.w * tau)
		end
	end
	return v
end

----------------------------------------------------------------------------------------
-- pooled particle emitters (default texture), under Workspace.OceanLocal.TrainShowFx
----------------------------------------------------------------------------------------
local EMITTERS = {
	chalk = {
		Color = ColorSequence.new(CHALK),
		Size = NumberSequence.new(0.25, 0.95),
		Transparency = NumberSequence.new(0.35, 1),
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(2, 6),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, -5, 0),
		Drag = 3,
		LightEmission = 0.1,
		Rotation = NumberRange.new(0, 360),
	},
	spark = {
		Color = ColorSequence.new(HOT, GOLD),
		Size = NumberSequence.new(0.3, 0),
		Transparency = NumberSequence.new(0, 0.6),
		Lifetime = NumberRange.new(0.25, 0.5),
		Speed = NumberRange.new(7, 16),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, -32, 0),
		Drag = 2,
		LightEmission = 1,
		Rotation = NumberRange.new(0, 360),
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
		Rotation = NumberRange.new(0, 360),
	},
}

-- key = unique name ("chalkR"), kind = entry of EMITTERS
local function getEmitter(key, kind)
	local folder = fxFolder()
	local rec = T.em[key]
	if rec and rec.host.Parent then
		return rec
	end
	local props = EMITTERS[kind]
	if not props then
		return nil
	end
	local host = Instance.new("Part")
	host.Name = "Emitter_" .. key
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.Transparency = 1
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.CFrame = CFrame.new(L.pullup and L.pullup.barCenter or Vector3.new(0, 8, 0))
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Rate = 0
	for prop, value in pairs(props) do
		e[prop] = value
	end
	e.Parent = host
	host.Parent = folder
	rec = { host = host, e = e }
	T.em[key] = rec
	return rec
end

local function emit(key, kind, pos, count)
	local n = math.floor(count)
	if n < 1 then
		return
	end
	local ok, err = pcall(function()
		local rec = getEmitter(key, kind)
		if rec then
			rec.host.CFrame = CFrame.new(pos)
			rec.e:Emit(n)
		end
	end)
	if not ok then
		throttledWarn("emit", err)
	end
end

local function warmEmitters()
	pcall(function()
		getEmitter("chalkR", "chalk")
		getEmitter("chalkL", "chalk")
		getEmitter("sparkR", "spark")
		getEmitter("sparkL", "spark")
		getEmitter("dust", "dust")
	end)
end

----------------------------------------------------------------------------------------
-- the bar (looked up again on every begin(): the rig is rebuilt when its tier changes)
----------------------------------------------------------------------------------------
local function findBarPart(waitSeconds)
	local pier = MyLot.pier() -- the local player's own pier (never yields)
	local training = pier and pier:FindFirstChild("Training")
	if not training then
		return nil
	end
	local rigModel = training:FindFirstChild("Rig")
	if not rigModel and waitSeconds > 0 then
		rigModel = training:WaitForChild("Rig", waitSeconds)
	end
	if not rigModel then
		return nil
	end
	local bar = rigModel:FindFirstChild("Bar")
	if not bar and waitSeconds > 0 then
		bar = rigModel:WaitForChild("Bar", waitSeconds)
	end
	if bar and bar:IsA("BasePart") then
		return bar
	end
	return nil
end

local function readBar(part)
	local pull = L.pullup or {}
	local center = pull.barCenter or Vector3.new(-9.5, 7.6, 24)
	local length = tonumber(pull.barLength) or 5.5
	local radius = 0.16
	local axis = XAXIS
	if part then
		local size = part.Size
		local cf = part.CFrame
		local ax, len, rad = cf.RightVector, size.X, math.min(size.Y, size.Z) * 0.5
		if size.Y > len then
			ax, len, rad = cf.UpVector, size.Y, math.min(size.X, size.Z) * 0.5
		end
		if size.Z > len then
			ax, len, rad = cf.LookVector, size.Z, math.min(size.X, size.Y) * 0.5
		end
		local flat = Vector3.new(ax.X, 0, ax.Z)
		if flat.Magnitude > 0.7 and len > 1.5 then
			axis = flat.Unit
			center = part.Position
			length = len
			radius = math.clamp(rad, 0.05, 0.5)
		end
	end
	if axis.X < 0 then
		axis = -axis
	end
	return {
		-- x = along the bar, y = up, the avatar hangs looking along -z (out to sea)
		frame = CFrame.fromMatrix(center, axis, UP),
		center = center,
		half = length * 0.5,
		radius = radius,
	}
end

----------------------------------------------------------------------------------------
-- avatar: joints, measurements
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

-- One arm as a planar chain. Raise the arm overhead (a half turn about the shoulder's X axis)
-- and look at it from behind: x = sideways (parent +X), q = along the raised arm. The upper
-- bone runs shoulder joint -> elbow joint, the lower bone elbow joint -> centre of the hand.
local function measureArm(sh, el, wr, sign)
	local arm = { sign = sign, ok = false, oneBone = false }
	if not sh then
		return arm
	end
	local u, w
	if el then
		u = el.c0p - sh.c1.Position
		if wr then
			w = wr.c0p - el.c1.Position - wr.c1.Position
		else
			w = Vector3.new(0, -0.9, 0) - el.c1.Position
		end
	else
		-- one straight arm (R6): shoulder joint -> palm
		u = Vector3.new(0, -0.85, 0) - sh.c1.Position
		w = Vector3.new(0, 0, 0)
	end
	local A = math.sqrt(u.X * u.X + u.Y * u.Y)
	local B = math.sqrt(w.X * w.X + w.Y * w.Y)
	if A < 0.2 or A > 5 or B > 5 or -u.Y < 0.15 or (el and (B < 0.2 or -w.Y < 0.15)) then
		-- unusual rig: fall back to blocky R15 proportions
		u = Vector3.new(sign * 0.5, -0.73, 0)
		w = el and Vector3.new(0, -0.95, 0) or Vector3.new(0, 0, 0)
		A = math.sqrt(u.X * u.X + u.Y * u.Y)
		B = math.sqrt(w.X * w.X + w.Y * w.Y)
	end
	arm.A = A
	arm.B = B
	arm.oneBone = B <= 0.05
	arm.phiU = math.atan2(-u.Y, u.X)
	arm.phiW = arm.oneBone and (math.pi * 0.5) or math.atan2(-w.Y, w.X)
	arm.zc = u.Z + w.Z
	arm.handX = u.X + w.X -- sideways offset of the hand from the shoulder joint, arm straight up
	arm.reachQ = -u.Y - w.Y -- how far above the shoulder joint the hand centre is, arm straight up
	arm.ok = true
	return arm
end

-- joint lookup + limb measurements for a character (cached per character)
local function getRig(char)
	local cached = T.rigCache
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
		-- classic rigs use Motor6D, newer avatars AnimationConstraint: same Transform/C0/C1/Part0/Part1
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
					part1 = d.Part1,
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

	r.armR = measureArm(j.rsh, j.rel, j.rwr, 1)
	r.armL = measureArm(j.lsh, j.lel, j.lwr, -1)
	if j.rsh and j.lsh then
		r.shMid = (j.rsh.c0p + j.lsh.c0p) * 0.5 -- middle of the shoulders, chest axes
	end

	-- how far the chin sits above the shoulder line, and how deep head and chest are
	r.chinAbove = 0.15
	r.headHalfZ = 0.6
	r.chestHalfZ = 0.5
	if j.neck and r.shMid then
		local headPart = j.neck.part1
		local centre = j.neck.c0p - j.neck.c1.Position
		if headPart and headPart:IsA("BasePart") then
			r.chinAbove = math.clamp(centre.Y - headPart.Size.Y * 0.5 - r.shMid.Y, -0.3, 0.8)
			r.headHalfZ = math.clamp(headPart.Size.Z * 0.5, 0.3, 0.9)
		end
	end
	if j.rsh then
		local chest = j.rsh.m.Part0
		if chest and chest:IsA("BasePart") then
			r.chestHalfZ = math.clamp(chest.Size.Z * 0.5, 0.25, 0.8)
		end
	end

	-- standing height of the root above the floor
	if r.r15 then
		r.stand = hum.HipHeight + hrp.Size.Y * 0.5
	else
		local leg = char:FindFirstChild("Left Leg")
		local legY = (leg and leg:IsA("BasePart")) and leg.Size.Y or 2
		r.stand = legY + hrp.Size.Y * 0.5 + hum.HipHeight
	end
	T.rigCache = r
	return r
end

local function getControls()
	if T.controls then
		return T.controls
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
		T.controls = controls
	end
	return T.controls
end

-- writes one joint. `cf` is expressed in the parent part's axes (C0 rotation removed);
-- k < 1 eases from the last pose written (used while the avatar is off the bar).
-- Returns the Transform that was written (for forward kinematics).
local function put(r, key, cf, k)
	local j = r.j[key]
	if not j then
		return IDENT
	end
	local last = T.last
	if k and k < 1 then
		local prev = last[key]
		if prev then
			cf = prev:Lerp(cf, k)
		end
	end
	last[key] = cf
	local t = j.rotInv * cf * j.rot
	j.m.Transform = t
	return t
end

-- chest CFrame relative to the HumanoidRootPart for the given root / waist Transforms
local function chestRelOf(r, rootT, waistT)
	local j = r.j
	local cf = IDENT
	if j.root then
		cf = cf * j.root.c0 * rootT * j.root.c1inv
	end
	if j.waist then
		cf = cf * j.waist.c0 * waistT * j.waist.c1inv
	end
	return cf
end

local function releaseAvatar()
	local av = T.av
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
	end)
	pcall(function()
		if r.hrp.Parent then
			r.hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
			r.hrp.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
			r.hrp.Anchored = av.wasAnchored
		end
	end)
	pcall(function()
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
	table.clear(T.last)
	T.lastRoot = nil
end

-- lock movement, stop the Animate script, anchor the root where it is
local function takeAvatar(r)
	local av = T.av
	if av.active then
		releaseAvatar()
	end
	av.rig = r
	av.active = true
	table.clear(T.last)

	pcall(function()
		local controls = getControls()
		if controls then
			controls:Disable()
			av.controlsOff = true
		end
	end)
	pcall(function()
		local animScript = r.char:FindFirstChild("Animate")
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

	av.wasAnchored = r.hrp.Anchored
	r.hrp.Anchored = true
	r.hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	r.hrp.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
end

----------------------------------------------------------------------------------------
-- arms
----------------------------------------------------------------------------------------
-- Exact two-bone solve. `tl` = hand target in the shoulder joint's frame (parent axes).
-- The arm works in the plane that holds the parent's X axis and the target, with the elbow
-- on the outside. Returns shoulder and elbow rotations (parent axes) for put().
local function solveArm(arm, tl)
	local ty, tz = tl.Y, tl.Z
	local r = math.sqrt(ty * ty + tz * tz)
	local psi = math.pi -- how far the arm plane is raised about the shoulder's X axis
	local q = r
	if r > 0.001 then
		local s = math.clamp(arm.zc / r, -0.9, 0.9)
		psi = math.atan2(-tz, -ty) + math.asin(s)
		q = r * math.sqrt(1 - s * s)
	end
	local tx = tl.X
	local D = math.sqrt(tx * tx + q * q)
	local phiT = (D > 0.001) and math.atan2(q, tx) or (math.pi * 0.5)
	local A, B = arm.A, arm.B
	if arm.oneBone then
		return CFrame.Angles(psi, 0, 0) * CFrame.Angles(0, 0, -(phiT - arm.phiU)), IDENT
	end
	D = math.clamp(D, math.abs(A - B) + 0.02, (A + B) * 0.999)
	local alpha = math.acos(math.clamp((A * A + D * D - B * B) / (2 * A * D), -1, 1))
	local phiE = phiT - arm.sign * alpha -- elbow on the outside
	local th1 = phiE - arm.phiU
	local ex, eq = A * math.cos(phiE), A * math.sin(phiE)
	local phiF = math.atan2(D * math.sin(phiT) - eq, D * math.cos(phiT) - ex)
	local th2 = phiF - th1 - arm.phiW
	return CFrame.Angles(psi, 0, 0) * CFrame.Angles(0, 0, -th1), CFrame.Angles(0, 0, -th2)
end

-- shoulder / elbow rotations that put this arm's hand on its grip point of the bar.
-- `swivel` rolls the elbow about the shoulder -> hand line (down and in as the body rises).
local function gripSolve(r, arm, sh, chestCF, swivel)
	local sp = chestCF * CFrame.new(sh.c0p)
	local world = T.bar.frame * Vector3.new(arm.sign * T.geo.grip, 0, 0)
	local tl = sp:PointToObjectSpace(world)
	local sCF, eCF = solveArm(arm, tl)
	if swivel ~= 0 and tl.Magnitude > 0.05 then
		sCF = CFrame.fromAxisAngle(tl.Unit, arm.sign * swivel) * sCF
	end
	return sCF, eCF
end

-- hands locked to the bar
local function gripArms(r, chestCF, swivel)
	local j = r.j
	if j.rsh then
		local sCF, eCF = gripSolve(r, r.armR, j.rsh, chestCF, swivel)
		put(r, "rsh", sCF)
		put(r, "rel", eCF)
	end
	if j.lsh then
		local sCF, eCF = gripSolve(r, r.armL, j.lsh, chestCF, swivel)
		put(r, "lsh", sCF)
		put(r, "lel", eCF)
	end
end

-- free arms (off the bar). pitch + = forward / up, out + = away from the body.
-- grip 0..1 blends toward the bar (the reach during the hop).
local function freeArm(r, arm, shKey, elKey, chestCF, pitch, out, bend, grip, k)
	local sh = r.j[shKey]
	if not sh then
		return
	end
	local sCF = CFrame.Angles(pitch, 0, 0) * CFrame.Angles(0, 0, arm.sign * out)
	local eCF = CFrame.Angles(bend, 0, 0)
	if grip > 0.001 then
		local gs, ge = gripSolve(r, arm, sh, chestCF, 0)
		if grip >= 0.999 then
			sCF, eCF = gs, ge
		else
			sCF = sCF:Lerp(gs, grip)
			eCF = eCF:Lerp(ge, grip)
		end
	end
	put(r, shKey, sCF, k)
	put(r, elKey, eCF, k)
end

local function freeArms(r, chestCF, pitch, out, bend, grip, k)
	freeArm(r, r.armR, "rsh", "rel", chestCF, pitch, out, bend, grip, k)
	freeArm(r, r.armL, "lsh", "lel", chestCF, pitch, out, bend, grip, k)
end

----------------------------------------------------------------------------------------
-- legs
----------------------------------------------------------------------------------------
-- feet planted: thigh angle `squat`, knees and ankles solved so the feet stay under the hips.
-- Returns the root joint Transform.
local function plantLegs(r, squat, lean, k)
	if r.r15 then
		local h = math.clamp(squat, 0, 1.3)
		local s = -math.asin(math.clamp(r.thigh / r.shin * math.sin(h), -0.98, 0.98))
		local drop = r.thigh * (1 - math.cos(h)) + r.shin * (1 - math.cos(s))
		local rootT = put(r, "root", CFrame.new(0, -drop, 0) * CFrame.Angles(-lean, 0, 0), k)
		put(r, "rhip", CFrame.Angles(0, 0, 0.05) * CFrame.Angles(h + lean, 0, 0), k)
		put(r, "lhip", CFrame.Angles(0, 0, -0.05) * CFrame.Angles(h + lean, 0, 0), k)
		put(r, "rknee", CFrame.Angles(s - h, 0, 0), k)
		put(r, "lknee", CFrame.Angles(s - h, 0, 0), k)
		put(r, "rank", CFrame.Angles(-s, 0, 0), k)
		put(r, "lank", CFrame.Angles(-s, 0, 0), k)
		return rootT
	end
	-- R6: no knees
	local rootT = put(r, "root", CFrame.Angles(-lean, 0, 0), k)
	put(r, "rhip", CFrame.Angles(lean, 0, 0), k)
	put(r, "lhip", CFrame.Angles(lean, 0, 0), k)
	return rootT
end

-- legs hanging free. hip + = thigh forward, knee - = shin back, ankle - = toes down.
local function freeLegs(r, hipR, kneeR, hipL, kneeL, ankle, k)
	put(r, "rhip", CFrame.Angles(0, 0, 0.04) * CFrame.Angles(hipR, 0, 0), k)
	put(r, "lhip", CFrame.Angles(0, 0, -0.04) * CFrame.Angles(hipL, 0, 0), k)
	put(r, "rknee", CFrame.Angles(kneeR, 0, 0), k)
	put(r, "lknee", CFrame.Angles(kneeL, 0, 0), k)
	put(r, "rank", CFrame.Angles(ankle, 0, 0), k)
	put(r, "lank", CFrame.Angles(ankle, 0, 0), k)
end

----------------------------------------------------------------------------------------
-- hang geometry
----------------------------------------------------------------------------------------
-- Root CFrame that puts the middle of the shoulders `q` below and `zb` behind the bar axis,
-- with the whole body swung by `sway` about the bar and pitched back by `pitch`
-- (positive = legs forward / shoulders back).
local function hangRoot(r, chestRel, q, zb, sway, pitch)
	local s = CFrame.Angles(sway, 0, 0) * Vector3.new(0, -q, zb)
	local rot = CFrame.Angles(sway + pitch, 0, 0)
	local mid = chestRel * r.shMid
	return T.bar.frame * (CFrame.new(s - rot * mid) * rot)
end

local function floorUnder(r, pos)
	local y = L.deckTopY or 0.5
	pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local list = { r.char }
		local own = Workspace:FindFirstChild("OceanLocal")
		if own then
			table.insert(list, own)
		end
		local origin = Vector3.new(pos.X, y + 2.5, pos.Z)
		for _ = 1, 5 do
			params.FilterDescendantsInstances = list
			local hit = Workspace:Raycast(origin, Vector3.new(0, -4, 0), params)
			if not hit then
				break
			end
			if hit.Instance.CanCollide then
				local hy = hit.Position.Y
				if hy >= y - 0.2 and hy <= y + 0.8 then
					y = hy
				end
				break
			end
			-- decoration (inlays, ropes): look through it
			table.insert(list, hit.Instance)
		end
	end)
	return y
end

-- numbers for this avatar hanging from this bar
local function measureHang(r, bar)
	local j = r.j
	local g = {}
	local natural = (math.abs(j.rsh.c0p.X + r.armR.handX) + math.abs(j.lsh.c0p.X + r.armL.handX)) * 0.5
	g.grip = math.clamp(natural + 0.12, 0.55, math.max(0.55, bar.half - 0.3))
	-- straight-arm reach from the shoulder line to the bar with the hands on those grips
	local reach = math.huge
	for _, rec in ipairs({ { r.armR, j.rsh }, { r.armL, j.lsh } }) do
		local arm, sh = rec[1], rec[2]
		local dx = math.abs(arm.sign * g.grip - sh.c0p.X) - math.abs(arm.handX)
		local reachHere
		if arm.oneBone then
			local tx = arm.sign * g.grip - sh.c0p.X
			reachHere = math.sqrt(math.max(0.2, arm.A * arm.A - tx * tx))
		else
			reachHere = math.sqrt(math.max(0.2, arm.reachQ * arm.reachQ - dx * dx))
		end
		reach = math.min(reach, reachHere)
	end
	g.oneBone = r.armR.oneBone or r.armL.oneBone
	g.reach = reach
	g.r0 = g.oneBone and reach or (reach * 0.985) -- dead hang: arms a hair short of straight
	g.zb0 = g.r0 * 0.13
	g.q0 = math.sqrt(g.r0 * g.r0 - g.zb0 * g.zb0)
	-- top of the pull: chin at the bar (the head tilt carries it over)
	g.qTop = math.min(math.clamp(r.chinAbove + 0.1, 0.15, 0.45), g.q0 * 0.5)
	if g.oneBone then
		g.qTop = g.q0 * 0.55
	end
	g.rise = g.q0 - g.qTop
	g.zbTop = math.clamp(math.max(r.chestHalfZ, r.headHalfZ - 0.1) + 0.24, 0.45, 0.95)
	-- where the avatar stands after letting go
	local under = bar.frame * Vector3.new(0, 0, g.zb0)
	g.floorY = floorUnder(r, under)
	g.standY = g.floorY + r.stand
	return g
end

-- root CFrame of the plain dead hang (no sway, no bounce)
local function deadHangRoot(r)
	local g = T.geo
	local j = r.j
	local rootT = j.root and (j.root.rotInv * j.root.rot) or IDENT
	local waistCF = CFrame.Angles(ARCH0, 0, 0)
	local waistT = j.waist and (j.waist.rotInv * waistCF * j.waist.rot) or IDENT
	return hangRoot(r, chestRelOf(r, rootT, waistT), g.q0, g.zb0, 0, LEAN0)
end

----------------------------------------------------------------------------------------
-- rep timeline
----------------------------------------------------------------------------------------
-- 0 (tier 1) .. 1 (best rig): how punchy a rep is
local function effortOf(gain)
	gain = math.max(1, tonumber(gain) or 1)
	-- phase 3: gain = the station's XP per rep (5 .. 50,000 over the 15 levels)
	local levels = Config.levels
	if type(levels) == "table" and type(levels[1]) == "table" and tonumber(levels[1].xp) then
		local lo = math.max(1, tonumber(levels[1].xp))
		local hi = lo
		for _, rec in ipairs(levels) do
			local v = type(rec) == "table" and tonumber(rec.xp) or nil
			if v and v > hi then
				hi = v
			end
		end
		if hi > lo then
			return clamp01(math.log(math.max(1, gain / lo)) / math.log(hi / lo))
		end
	end
	local top = 1000
	local rigs = Config.tuning and Config.tuning.rigs
	if type(rigs) == "table" then
		local m = 1
		for _, rec in ipairs(rigs) do
			local v = type(rec) == "table" and tonumber(rec.gain) or nil
			if v and v > m then
				m = v
			end
		end
		if m > 1 then
			top = m
		end
	end
	return clamp01(math.log(gain) / math.log(math.max(2, top)))
end

startRep = function(gain, now)
	local F = effortOf(gain)
	local tSet, tPullBase, tHold, tDown, total = T_SET, T_PULL, T_HOLD, T_DOWN, REP_TIME
	local training = Config.tuning and Config.tuning.training
	local interval = type(training) == "table" and tonumber(training.interval) or 1
	local fast = false
	if interval >= 1.2 then
		-- the owner's standard pull-up: the peak at 0.56 s, the recovery over before 1.37 s
		tSet, tPullBase, tHold, tDown = 0.14, 0.42, 0.12, 0.40
		total = math.clamp(interval - 0.09, 1.1, 1.3)
	elseif interval <= 0.8 then
		-- phase 10b, automatic training (the server completes a rep every 0.6 s): a snappy pull-up
		-- that fits the cadence with a breath to spare. A short set (the anticipation), a quick pull
		-- with a little overshoot, a blink at the top, a fast drop and a small settle.
		local k = math.clamp(interval / 0.6, 0.85, 1.3)
		tSet, tPullBase, tHold, tDown = 0.07 * k, 0.17 * k, 0.05 * k, 0.17 * k
		total = math.max(tSet + tPullBase + tHold + tDown + 0.06, interval - 0.06)
		fast = true
	end
	local tPull = tPullBase - (fast and 0.03 or 0.07) * F -- a stronger rig snaps up faster
	T.rep = {
		t0 = now,
		F = F,
		tSet = tSet,
		tPull = tPull,
		tHold = tHold,
		tDown = tDown,
		tEnd = tSet + tPull + tHold + tDown,
		total = total,
		fast = fast,
		tRelax = fast and math.max(0.04, total - (tSet + tPull + tHold + tDown)) or 0.1,
		over = (fast and 1.15 or 0.8) + 0.9 * F,
		riseK = 1 + 0.04 * F,
		pulled = false,
		topped = false,
		bottomed = false,
	}
	T.effort = F
end

-- With the automatic cadence (a server rep every `interval` <= 0.8 s): how long a pull-up asked
-- for now has to wait so that its highest point comes one interval from now. 0 with the slower cadences.
local function repLead()
	local training = Config.tuning and Config.tuning.training
	local interval = type(training) == "table" and tonumber(training.interval) or 1
	if interval > 0.8 then
		return 0
	end
	local k = math.clamp(interval / 0.6, 0.85, 1.3)
	return math.max(0, interval - 0.2 * k) -- (the chin is highest about 0.18 s into the fast rep)
end

-- body channels at time t of a rep:
--   p     height (0 dead hang .. 1 chin over the bar)
--   e     engaged posture (shoulders set, chest up, leaning back)
--   setB  anticipation (legs drift back before the pull)
--   tuck  knees tucked      kick  the little leg drive      top  head over the bar
local function repChannels(rep, t, C)
	local a = rep.tSet
	local b = a + rep.tPull
	local c = b + rep.tHold
	local d = c + rep.tDown
	if t < a then
		local s = smooth(t / a)
		C.p = 0.06 * s
		C.e = s
		C.setB = s
		C.tuck = 0
		C.kick = 0
		C.top = 0
	elseif t < b then
		local u = (t - a) / rep.tPull
		C.p = 0.06 + 0.94 * backOut(u, rep.over)
		C.e = 1
		C.setB = 1 - smooth(u / 0.5)
		C.tuck = smooth(u)
		C.kick = math.sin(math.pi * clamp01(u / 0.7))
		C.top = smooth((u - 0.6) / 0.4)
	elseif t < c then
		local u = (t - b) / rep.tHold
		C.p = 1 + 0.012 * math.sin(math.pi * u)
		C.e = 1
		C.setB = 0
		C.tuck = 1
		C.kick = 0
		C.top = 1
	elseif t < d then
		local v = (t - c) / rep.tDown
		C.p = 1 - (0.3 * v + 0.7 * v * v) -- gravity takes over
		C.e = 1 -- stay back until the head is under the bar again
		C.setB = 0
		C.tuck = 1 - smooth(v * 1.15)
		C.kick = 0
		C.top = 1 - smooth(v / 0.35)
	else
		-- arms long again: swing back in under the bar
		C.p = 0
		C.e = 1 - smooth((t - d) / (rep.tRelax or 0.1))
		C.setB = 0
		C.tuck = 0
		C.kick = 0
		C.top = 0
	end
end

local function gripPoint(sign)
	return T.bar.frame * Vector3.new(sign * T.geo.grip, 0, 0)
end

local function repTop(rep)
	local F = rep.F
	if rep.fast then
		-- a rep every 0.6 s: the same beats, lighter (the gym screen plays the pop of every rep)
		Sfx.play("rep", { pitch = 1 + 0.12 * F, volume = 0.5 + 0.15 * F, pitchJitter = 0.02 })
		CameraRig.punch(1.2 + 2 * F, 0.16)
		CameraRig.shake(0.03 + 0.06 * F, 0.14, 24)
	else
		Sfx.play("rep", { pitch = 0.94 + 0.12 * F, volume = 0.7 + 0.2 * F, pitchJitter = 0.02 })
		CameraRig.punch(2 + 3.5 * F, 0.22)
		CameraRig.shake(0.05 + 0.1 * F, 0.2, 24)
	end
	local up = Vector3.new(0, T.bar.radius + 0.1, 0)
	emit("chalkR", "chalk", gripPoint(1) + up, 5 + 8 * F)
	emit("chalkL", "chalk", gripPoint(-1) + up, 5 + 8 * F)
	emit("sparkR", "spark", gripPoint(1) + up, 2 + 14 * F)
	emit("sparkL", "spark", gripPoint(-1) + up, 2 + 14 * F)
	hook("onRepTop")
end

----------------------------------------------------------------------------------------
-- phases
----------------------------------------------------------------------------------------
local function enterHang(now)
	local h = T.hop
	T.hop = nil
	T.phase = "hang"
	T.blendUntil = now + 0.12
	-- the catch: a little swing that damps out, and the arms take the weight
	local swing = math.clamp(0.07 + 0.02 * (h and h.dist or 0), 0.07, 0.2) * ((h and h.dir) or 1)
	addOsc(T.swayOsc, now, swing, 1.6, 5.2)
	addOsc(T.bounceOsc, now, 0.05, 7, 20)
	Sfx.play("rep", { pitch = 0.75, volume = 0.4, pitchJitter = 0.02 })
	local up = Vector3.new(0, T.bar.radius + 0.1, 0)
	emit("chalkR", "chalk", gripPoint(1) + up, 6)
	emit("chalkL", "chalk", gripPoint(-1) + up, 6)
	hook("onGrab")
	local gain = T.queued
	T.queued = nil
	if T.finishPending then
		startDrop(now)
	elseif gain then
		startRep(gain, now)
	end
end

-- from standing: crouch, jump, reach, catch
local function poseHop(r, now, dt)
	local h = T.hop
	local u = (now - h.t0) / h.dur
	if u >= 1 then
		enterHang(now)
		if T.phase == "hang" then
			poseHang(r, now, dt)
		else
			poseDrop(r, now, dt)
		end
		return
	end
	local k = math.min(1, dt * 26)
	local rot = h.fromRot:Lerp(h.toRot, smooth(u / 0.8))
	local rootCF, rootT, waistT
	local pitch, out, bend, grip
	if u < HOP_CROUCH then
		-- anticipation: sink, arms swing back, eyes on the bar
		local s = math.sin(u / HOP_CROUCH * math.pi * 0.5)
		rootCF = CFrame.new(h.from) * rot
		rootT = plantLegs(r, 0.62 * s, 0.14 * s, k)
		waistT = put(r, "waist", CFrame.Angles(-0.18 * s, 0, 0), k)
		put(r, "neck", CFrame.Angles(0.28 * s, 0, 0), k)
		pitch, out, bend, grip = -0.7 * s, 0.12, 0.25, 0
	else
		local v = (u - HOP_CROUCH) / (1 - HOP_CROUCH)
		local flat = h.from:Lerp(h.to, 1 - (1 - v) ^ 1.5)
		local y = lerp(h.from.Y, h.to.Y, easeOutQuad(v))
		rootCF = CFrame.new(flat.X, y, flat.Z) * rot
		local settle = smooth((v - 0.55) / 0.45)
		if v < 0.2 then
			-- the legs snap straight at take-off
			local ext = easeOutCubic(v / 0.2)
			rootT = plantLegs(r, 0.62 * (1 - ext), 0.14 * (1 - ext), k)
		else
			-- then trail behind and relax into the hang
			local trail = math.sin(math.pi * clamp01((v - 0.2) / 0.7))
			rootT = put(r, "root", IDENT, k)
			local hip = lerp(-0.24 * trail, HIP0 - 0.5 * LEAN0, settle)
			freeLegs(
				r,
				hip,
				lerp(-0.55 * trail, KNEE0_R, settle),
				hip + 0.06 * trail,
				lerp(-0.35 * trail, KNEE0_L, settle),
				lerp(-0.45 * trail, ANKLE0, settle),
				k
			)
		end
		waistT = put(r, "waist", CFrame.Angles(lerp(-0.18 * (1 - easeOutCubic(v / 0.3)), ARCH0, settle), 0, 0), k)
		put(r, "neck", CFrame.Angles(lerp(0.3, HEAD0, settle), 0, 0), k)
		pitch = lerp(-0.7, 2.95, easeInOutCubic(v / 0.75))
		out = lerp(0.12, 0.2, v)
		bend = lerp(0.25, 0.08, v)
		grip = smooth((v - 0.6) / 0.35)
	end
	r.hrp.CFrame = rootCF
	T.lastRoot = rootCF
	freeArms(r, rootCF * chestRelOf(r, rootT, waistT), pitch, out, bend, grip, k)
	T.shownPull = 0
	T.shownRise = 0
end

-- hanging from the bar: idle hang, the reps, the sway
poseHang = function(r, now, dt)
	local g = T.geo
	local C = scratch
	local rep = T.rep
	if rep then
		local t = now - rep.t0
		repChannels(rep, t, C)
		-- events fire in order, so one long frame cannot skip any of them
		if not rep.pulled and t >= rep.tSet then
			rep.pulled = true
			Sfx.play("whoosh", { pitch = (rep.fast and 1.3 or 1.1) + 0.25 * rep.F, volume = (rep.fast and 0.3 or 0.5) * (0.7 + 0.3 * rep.F) })
		end
		if not rep.topped and t >= rep.tSet + rep.tPull then
			rep.topped = true
			repTop(rep)
		end
		if T.finishPending and rep.topped and t >= rep.tSet + rep.tPull + rep.tHold then
			startDrop(now)
			poseDrop(r, now, dt)
			return
		end
		if not rep.bottomed and t >= rep.tEnd then
			rep.bottomed = true
			-- dead-hang bounce, and a slow pendulum sway that damps out
			if rep.fast then
				-- the small settle: a quick dead-hang bounce; the sway stays small (the reps follow closely)
				addOsc(T.bounceOsc, now, 0.045 + 0.015 * rep.F, 9, 26)
				addOsc(T.swayOsc, now, 0.022 + 0.014 * rep.F, 2.2, 5.2)
				Sfx.play("thud", { volume = 0.14, pitch = 1.6 })
			else
				addOsc(T.bounceOsc, now, 0.055 + 0.02 * rep.F, 7, 21)
				addOsc(T.swayOsc, now, 0.05 + 0.03 * rep.F, 1.4, 4.4)
				Sfx.play("thud", { volume = 0.25, pitch = 1.5 })
			end
		end
		if t >= rep.total then
			T.rep = nil
			if T.queued and now >= (T.queuedAt or 0) then
				local gain = T.queued
				T.queued = nil
				startRep(gain, now)
			end
		end
	else
		C.p, C.e, C.setB, C.tuck, C.kick, C.top = 0, 0, 0, 0, 0, 0
		if T.finishPending then
			startDrop(now)
			poseDrop(r, now, dt)
			return
		end
		-- a rep that was waiting for its moment (the automatic cadence: see TrainShow.rep)
		if T.queued and now >= (T.queuedAt or 0) then
			local gain = T.queued
			T.queued = nil
			startRep(gain, now)
		end
	end

	local p, e = C.p, C.e
	local sway = sumOsc(T.swayOsc, now) + 0.012 * math.sin(now * 0.9)
	local bounce = sumOsc(T.bounceOsc, now) -- studs, + = lower
	local q = g.q0 - g.rise * p * (rep and rep.riseK or 1) + bounce + 0.012 * math.sin(now * 2.1)
	local zb = g.zb0 + (g.zbTop - g.zb0) * (0.45 * e + 0.55 * smooth(p / 0.18))
	if g.oneBone then
		-- a rigid arm keeps the shoulders on a circle about the bar
		q = math.min(q, g.reach)
		zb = math.sqrt(math.max(0, g.reach * g.reach - q * q))
	else
		local rr = math.sqrt(q * q + zb * zb)
		local limit = g.reach * 0.998
		if rr > limit then
			q = q * limit / rr
			zb = zb * limit / rr
		end
	end
	T.shownPull = p
	T.shownRise = g.q0 - q

	local lean = LEAN0 + 0.06 * e + 0.09 * smooth(p)
	local arch = ARCH0 + 0.07 * e + 0.03 * p
	local nod = math.clamp(bounce * 3, -0.2, 0.25)
	-- the head stays nearly level in the world while the torso leans back; chin up at the top
	local head = HEAD0 + 0.04 * e + 0.2 * C.top - (lean - LEAN0) - (arch - ARCH0) - nod

	-- ease out of the hop for a moment; after that every joint is written exactly
	local k = nil
	if now < T.blendUntil then
		k = math.min(1, dt * 30)
	end
	local rootT = put(r, "root", IDENT, k)
	local waistT = put(r, "waist", CFrame.Angles(arch, 0, 0), k)
	put(r, "neck", CFrame.Angles(head, 0, 0), k)

	-- legs: drift back in the set, drive and tuck in the pull, trail the swing
	local hang = HIP0 - 0.5 * lean - 0.5 * sway
	freeLegs(
		r,
		hang - 0.16 * C.setB + 0.22 * C.kick + 0.34 * C.tuck,
		KNEE0_R - 0.16 * C.setB + 0.08 * C.kick - 0.75 * C.tuck,
		hang - 0.10 * C.setB + 0.12 * C.kick + 0.22 * C.tuck,
		KNEE0_L - 0.24 * C.setB + 0.04 * C.kick - 0.50 * C.tuck,
		ANKLE0 + 0.2 * C.tuck,
		k
	)

	local chestRel = chestRelOf(r, rootT, waistT)
	local rootCF = hangRoot(r, chestRel, q, zb, sway, lean)
	r.hrp.CFrame = rootCF
	T.lastRoot = rootCF
	gripArms(r, rootCF * chestRel, SWIVEL_TOP * smooth((p - 0.2) / 0.8))
end

startDrop = function(now)
	local r = T.av.rig
	local bar = T.bar
	local g = T.geo
	local from = T.lastRoot or r.hrp.CFrame
	local to = bar.frame * CFrame.new(0, g.standY - bar.center.Y, g.zb0)
	local height = math.max(0, from.Position.Y - to.Position.Y)
	T.drop = {
		t0 = now,
		from = from.Position,
		fromRot = from.Rotation,
		to = to,
		fall = math.clamp(math.sqrt(2 * height / 110), 0.1, 0.26),
		landed = false,
	}
	T.phase = "drop"
	T.hop = nil
	T.rep = nil
	T.queued = nil
	T.finishPending = false
	hook("onLetGo")
end

-- let go, short fall, land with a knee bend and an arm swing, give the avatar back
poseDrop = function(r, now, dt)
	local d = T.drop
	local tau = now - d.t0
	local k = math.min(1, dt * 24)
	local to = d.to
	local rootCF, rootT, waistT
	local pitch, out, bend
	if tau < d.fall then
		local u = tau / d.fall
		local flat = d.from:Lerp(to.Position, u)
		local y = lerp(d.from.Y, to.Position.Y, u * u)
		rootCF = CFrame.new(flat.X, y, flat.Z) * d.fromRot:Lerp(to.Rotation, smooth(u))
		-- the legs reach for the deck
		local ready = smooth((u - 0.4) / 0.6)
		rootT = put(r, "root", IDENT, k)
		waistT = put(r, "waist", CFrame.Angles(-0.06, 0, 0), k)
		put(r, "neck", CFrame.Angles(-0.18, 0, 0), k)
		freeLegs(r, lerp(0.3, 0, ready), lerp(-0.6, 0, ready), lerp(0.2, 0, ready), lerp(-0.45, 0, ready), lerp(-0.3, 0, ready), k)
		pitch, out, bend = lerp(2.8, 2.1, u), 0.35, 0.35
	else
		if not d.landed then
			d.landed = true
			Sfx.play("thud", { volume = 0.9, pitch = 1.1 })
			CameraRig.shake(0.1, 0.2, 22)
			emit("dust", "dust", Vector3.new(to.Position.X, T.geo.floorY + 0.1, to.Position.Z), 10)
			hook("onDrop")
		end
		local v = (tau - d.fall) / LAND_TIME
		if v >= 1 then
			-- upright on the deck: give everything back
			r.hrp.CFrame = to
			hardRestore()
			hook("onDone")
			return
		end
		rootCF = to
		local squat
		if v < 0.25 then
			squat = 0.85 * easeOutQuad(v / 0.25)
		else
			squat = 0.85 * (1 - smooth((v - 0.25) / 0.75))
		end
		rootT = plantLegs(r, squat, 0.2 * squat, k)
		waistT = put(r, "waist", CFrame.Angles(-0.28 * squat, 0, 0), k)
		put(r, "neck", CFrame.Angles(0.1 - 0.3 * squat, 0, 0), k)
		if v < 0.3 then
			pitch = lerp(2.1, -0.5, easeOutCubic(v / 0.3))
		else
			pitch = lerp(-0.5, 0.06, smooth((v - 0.3) / 0.7))
		end
		out = lerp(0.35, 0.06, smooth(v))
		bend = lerp(0.35, 0.14, smooth(v))
	end
	r.hrp.CFrame = rootCF
	T.lastRoot = rootCF
	freeArms(r, rootCF * chestRelOf(r, rootT, waistT), pitch, out, bend, 0, k)
	T.shownPull = 0
	T.shownRise = 0
end

----------------------------------------------------------------------------------------
-- per-frame drivers
----------------------------------------------------------------------------------------
local function stepAvatar(dt)
	if not T.active then
		return
	end
	local r = T.av.rig
	if not r or not r.hrp.Parent or r.hum.Health <= 0 or (player and player.Character ~= r.char) then
		hardRestore()
		return
	end
	local now = os.clock()
	local phase = T.phase
	if phase == "hop" then
		poseHop(r, now, dt)
	elseif phase == "hang" then
		poseHang(r, now, dt)
	elseif phase == "drop" then
		poseDrop(r, now, dt)
	end
end

local function onStepped(_, dt)
	dt = math.clamp(tonumber(dt) or (1 / 60), 0.001, 0.1)
	local ok, err = pcall(stepAvatar, dt)
	if ok then
		T.errors = 0
		return
	end
	throttledWarn("stepped", err)
	T.errors = T.errors + 1
	if T.errors >= 3 then
		-- never leave the avatar frozen in the air
		pcall(hardRestore)
	end
end

-- low three-quarter front shot from the seaward side, slow drift, a push-in on every rep
local function stepCamera(dt)
	local cam = T.cam
	local bar = T.bar
	if not cam or not bar or not T.active then
		return
	end
	local now = os.clock()
	local t = now - cam.t0
	local calm = CameraRig.reducedMotion
	local posL = CAM_OFFSET
	local lookL = CAM_LOOK
	local fov = CAM_FOV
	if not calm then
		local target = clamp01(T.shownPull) * (0.5 + 0.5 * T.effort)
		local rate = (target > cam.push) and 14 or 5
		cam.push = cam.push + (target - cam.push) * math.min(1, dt * rate)
		cam.lift = cam.lift + (T.shownRise - cam.lift) * math.min(1, dt * 8)
		posL = posL + Vector3.new(math.sin(t * 0.31) * 0.5, math.sin(t * 0.23 + 1) * 0.2, math.sin(t * 0.19 + 2) * 0.35)
		lookL = lookL + Vector3.new(0, 0.3 * cam.lift, 0)
		posL = posL + (lookL - posL).Unit * (0.9 * cam.push)
		fov = fov - 2 * cam.push
	end
	local cf = CFrame.lookAt(bar.frame * posL, bar.frame * lookL)
	local k = easeInOutCubic(t / CAM_BLEND)
	if k < 1 then
		cf = cam.c0:Lerp(cf, k)
		fov = lerp(cam.fov0, fov, k)
	end
	CameraRig.set(cf, fov)
end

local function onRender(dt)
	dt = math.clamp(tonumber(dt) or (1 / 60), 0.001, 0.1)
	local ok, err = pcall(stepCamera, dt)
	if not ok then
		throttledWarn("camera", err)
	end
end

local function bindLoops()
	if T.bound then
		return
	end
	T.bound = true
	T.steppedConn = RunService.Stepped:Connect(onStepped)
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value - 1, onRender)
end

local function unbindLoops()
	if not T.bound then
		return
	end
	T.bound = false
	local conn = T.steppedConn
	T.steppedConn = nil
	if conn then
		conn:Disconnect()
	end
	pcall(function()
		RunService:UnbindFromRenderStep(BIND_NAME)
	end)
end

-- everything back, immediately: joints, Animate, movement, anchoring. Idempotent.
hardRestore = function()
	T.gen = T.gen + 1
	T.active = false
	T.phase = "idle"
	T.hop = nil
	T.rep = nil
	T.queued = nil
	T.drop = nil
	T.finishPending = false
	T.cam = nil
	T.shownPull = 0
	T.shownRise = 0
	T.errors = 0
	table.clear(T.swayOsc)
	table.clear(T.bounceOsc)
	unbindLoops()
	releaseAvatar()
end

-- DockShow owns the avatar during a lift: never start on top of it
local function dockBusy()
	local ok, busy = pcall(function()
		local module = script.Parent:FindFirstChild("DockShow")
		if not module then
			return false
		end
		return require(module).isBusy()
	end)
	return ok and busy == true
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function TrainShow.init()
	if T.inited then
		return true
	end
	T.inited = true
	warmEmitters()
	getControls()
	return true
end

function TrainShow.isActive()
	return T.active
end

function TrainShow.isHanging()
	return T.active and T.phase == "hang"
end

-- Floor midpoint between the two posts of the pull-up station: X along the bar, Y up.
-- (TidefitFX.Pull(level, TrainShow.floorCFrame(), 1, lowFX, soundParent))
function TrainShow.floorCFrame()
	local pull = L.pullup or {}
	local stand = pull.standPos or Vector3.new(-9.5, 0.5, 24)
	local bar = readBar(findBarPart(0))
	local x = bar.frame.RightVector
	return CFrame.fromMatrix(Vector3.new(bar.center.X, stand.Y, bar.center.Z), Vector3.new(x.X, 0, x.Z).Unit, UP)
end

-- level 1..15 of the pull-up station that stands on the plot right now
function TrainShow.stationLevel()
	local part = findBarPart(0)
	local rigModel = part and part.Parent
	local level = rigModel and (rigModel:GetAttribute("Level") or rigModel:GetAttribute("Tier"))
	return tonumber(level) or 1
end

-- Hop up and grab the bar. Returns true when the show started (or is already running),
-- false when it cannot start right now (no live R15/R6 character, a lift is running, or the
-- avatar is still landing from the previous session).
function TrainShow.begin()
	if T.active then
		return T.phase ~= "drop"
	end
	TrainShow.init()
	local char = player and player.Character
	if not char then
		return false
	end
	local r = getRig(char)
	if not r or r.hum.Health <= 0 or not r.armR.ok or not r.armL.ok or not r.shMid then
		return false
	end
	if dockBusy() then
		return false
	end

	-- the bar may have been rebuilt (rig tier): look it up now, fall back to the layout
	T.gen = T.gen + 1
	local gen = T.gen
	local part = findBarPart(0)
	if not part then
		local ok, found = pcall(findBarPart, 0.2)
		part = ok and found or nil
		if T.gen ~= gen or T.active or r.hum.Health <= 0 or not r.hrp.Parent then
			return T.active
		end
	end
	local bar = readBar(part)
	T.bar = bar
	T.barPart = part
	T.barRev = part and part.Parent and part.Parent:GetAttribute("Rev") or nil
	T.geo = measureHang(r, bar)

	takeAvatar(r)
	T.active = true
	T.phase = "hop"
	T.rep = nil
	T.queued = nil
	T.drop = nil
	T.finishPending = false
	T.errors = 0
	table.clear(T.swayOsc)
	table.clear(T.bounceOsc)

	local now = os.clock()
	local start = r.hrp.CFrame
	local goal = deadHangRoot(r)
	local look = start.LookVector
	local delta = bar.frame:VectorToObjectSpace(goal.Position - start.Position)
	local dist = math.sqrt(delta.X * delta.X + delta.Z * delta.Z)
	T.hop = {
		t0 = now,
		dur = math.clamp(HOP_TIME + 0.03 * dist, HOP_TIME, 0.6),
		from = start.Position,
		fromRot = CFrame.Angles(0, math.atan2(-look.X, -look.Z), 0),
		to = goal.Position,
		toRot = goal.Rotation,
		dist = dist,
		dir = (delta.Z > 0.5) and -1 or 1, -- which way the catch swings
	}
	T.lastRoot = start
	T.shownPull = 0
	T.shownRise = 0
	T.effort = 0
	T.cam = {
		t0 = now,
		c0 = CameraRig.getCFrame(),
		fov0 = CameraRig.getFov(),
		push = 0,
		lift = 0,
	}
	bindLoops()
	Sfx.play("whoosh", { pitch = 0.9, volume = 0.6 })
	return true
end

-- One pull-up. Non-yielding. While a rep is running (or the avatar is still hopping up) at
-- most one more is queued. Returns false when no rep can be shown (not on the bar).
function TrainShow.rep(gain)
	if not T.active or T.finishPending or (T.phase ~= "hop" and T.phase ~= "hang") then
		return false
	end
	gain = tonumber(gain) or 1
	-- a new station was bought while hanging: the bar keeps its place, read its size again
	local rigModel = T.barPart and T.barPart.Parent
	if rigModel and rigModel:GetAttribute("Rev") ~= T.barRev then
		T.barRev = rigModel:GetAttribute("Rev")
		T.bar = readBar(T.barPart)
	end
	-- Automatic training calls this when the server has just completed a rep, and the next one
	-- completes one interval later: start the pull late enough that its TOP meets that moment (the
	-- gain pops and the pop sound of the gym screen land on the chin-over-bar beat).
	local now = os.clock()
	local lead = (T.phase == "hang") and repLead() or 0
	if T.phase == "hop" or T.rep or lead > 0 then
		T.queued = math.max(T.queued or 0, gain)
		T.queuedAt = now + lead
		return true
	end
	startRep(gain, now)
	return true
end

-- Let go and land. Non-yielding; the avatar is given back about 0.4 s later (isActive()
-- turns false, hooks.onDone fires). Does not touch CameraRig.finish.
function TrainShow.finish()
	if not T.active or T.phase == "drop" then
		return
	end
	local now = os.clock()
	T.queued = nil
	if T.phase == "hop" then
		local h = T.hop
		if h and (now - h.t0) / h.dur < HOP_CROUCH then
			-- still on the ground
			hardRestore()
			hook("onDone")
		else
			startDrop(now)
		end
		return
	end
	local rep = T.rep
	if rep and (now - rep.t0) < rep.tSet + rep.tPull + rep.tHold then
		-- finish the pull first: the rep counts, then let go from the top
		T.finishPending = true
		return
	end
	startDrop(now)
end

-- Immediate hard restore (death, respawn, a lift starting). Idempotent.
function TrainShow.cancel()
	hardRestore()
end

return TrainShow
