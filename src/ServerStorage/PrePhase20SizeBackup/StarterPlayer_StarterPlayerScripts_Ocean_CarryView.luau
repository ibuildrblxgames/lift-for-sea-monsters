--!nonstrict
-- LIFT THE OCEAN! / CarryView (client). The player carries his catch: he holds the water cube
-- with the creature inside in both hands, at chest height, and walks freely. The water sloshes,
-- the creature bobs with the steps, the cube drips. Local player only.
--
-- API
--   CarryView.start({ speciesId, tier, size, mutation, cube = cube | nil, reducedMotion = bool | nil })
--        -> true when the carry started (false: no cube given and none could be built)
--        cube   the living cube of the reveal (StarterPlayerScripts.Ocean.CubeView object, e.g. what
--               DockShow.handOver() returned): it is taken over where it hangs, flies into the
--               hands and shrinks to a size two hands can hold. Without it a new cube is built
--               (CubeView.new(speciesId, { size, mutation, tier })) and pops in at the hands.
--        From now on CarryView owns the cube: it steps it, places it and destroys it on stop().
--        Calling start again while carrying replaces the old carry (its cube is destroyed, unless
--        it is the same cube).
--   CarryView.stop(how?)          Ends the carry and puts everything back (arms, cube, loops).
--        how = nil        the cube goes at once
--        how = "release"  (or "sold") a short farewell first: the cube lifts out of the hands, the
--                         water bursts and the creature swims off toward the open sea (about 1 s,
--                         non-yielding; the arms are free at once)
--        Safe to call at any time, any number of times.
--   CarryView.active() -> bool    true from start until stop() or the hand-back by cube()
--   CarryView.cube() -> cube | nil
--        HANDS THE CUBE BACK: returns it and lets go of it (the arms finish with a small toss and
--        come down by themselves; active() is false afterwards). The caller owns the cube again and
--        must drive it at once: DockShow.dockTo(cube, slot, { ..., carry = true }) does (it also
--        grows the cube back to its full size on the way). nil when nothing is carried.
--   CarryView.peek() -> cube | nil     the carried cube WITHOUT handing it back
--   CarryView.setReducedMotion(bool)   calm: no slosh, no step bob, a plain hold
--   CarryView.onEnded = function(reason) | nil   optional: called once when a carry ends:
--        "stopped" | "released" | "handed" | "replaced" | "lost" (the cube was destroyed by someone else)
--
-- Behaviour
--   * The arms: only the shoulders, elbows and wrists are written (Motor6D.Transform, every
--     Stepped, blended in and out), so the character's own Animate keeps walking, jumping and
--     idling under them. R15 arms are solved with a two-bone IK onto the cube's sides, R6 arms
--     point at it. Nothing else of the character is touched: no anchoring, no collision or
--     control changes; stop() leaves the joints at rest for the Animator.
--   * The cube is anchored, non-colliding, massless (never pushes the player). It rides on the
--     chest with a soft spring: it lags when the player starts, stops, turns, jumps and lands.
--   * Death / respawn: the arms let go, the cube waits where it was; when the new character
--     stands, the cube flies into its hands again. The carry only ends by stop() / cube().

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local CarryView = {}
CarryView.onEnded = nil

local player = Players.LocalPlayer

local BIND_NAME = "OceanCarryView"
local IDENT = CFrame.new()
local ZERO = Vector3.new(0, 0, 0)
local XAXIS = Vector3.new(1, 0, 0)
local YAXIS = Vector3.new(0, 1, 0)
local ZAXIS = Vector3.new(0, 0, 1)
local SEA = Vector3.new(0, 0, -1) -- open water (Config: outward is -Z)

local EDGE_MIN, EDGE_MAX = 2.0, 2.9 -- edge of the carried cube, studs (grows a little with the catch)
local BLEND_IN, BLEND_OUT = 0.22, 0.28 -- seconds the arms take to reach / leave the pose
local FLARE = 0.45 -- how far the elbows point outward (radians round the shoulder-hand line)
local FAREWELL = 1.05

local JOINT_KEYS = {
	RightShoulder = "rsh",
	LeftShoulder = "lsh",
	["Right Shoulder"] = "rsh",
	["Left Shoulder"] = "lsh",
	RightElbow = "rel",
	LeftElbow = "lel",
	RightWrist = "rwr",
	LeftWrist = "lwr",
}
local ARM_KEYS = { "rsh", "lsh", "rel", "lel", "rwr", "lwr" }

local C = {
	active = false,
	phase = "none", -- none | fly | hold | wait | toss | farewell
	gen = 0,
	info = nil,
	cube = nil,
	edge = 2, -- carried edge, studs
	scale = 1, -- carried scale of the cube (edge / cube.size)
	scaleNow = 1,
	fishLen = 1,
	calm = false,
	bound = false,
	stepped = nil,
	rig = nil,
	w = 0, -- weight of the arm pose
	arms = "anim", -- "overhead": the arms start from the lock-out of the lift
	armsT = 0,
	hands = nil, -- { R = Vector3, L = Vector3 } in chest space (what Stepped posed the arms for)
	localCF = IDENT, -- cube in chest space
	lastCF = nil, -- where the cube was shown last (world)
	fly = nil,
	wait = nil,
	toss = nil,
	bye = nil,
	t = 0,
	-- springs
	o = ZERO, ov = ZERO, -- cube offset in chest space
	th = Vector2.new(0, 0), thv = Vector2.new(0, 0), -- water surface tilt (pitch, roll)
	q = 0, qv = 0, -- squash
	f = ZERO, fv = ZERO, -- creature inside the cube
	vl = nil, acc = ZERO,
	stride = 0, foot = 1,
	air = false,
	nextDrip = 0,
	speed = 0,
	testCharacter = nil,
	manual = false,
	warnAt = 0,
	sfx = nil,
}

----------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------
local function clamp01(x)
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

local function lerp(a, b, t)
	return a + (b - a) * t
end

local function smooth(x)
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

local function easeOutCubic(x)
	x = clamp01(x)
	local u = 1 - x
	return 1 - u * u * u
end

local function warnOnce(where, err)
	local now = os.clock()
	if now - C.warnAt > 2 then
		C.warnAt = now
		warn("[CarryView] " .. where .. ": " .. tostring(err))
	end
end

local function sound(name, opts)
	if C.sfx == nil then
		C.sfx = false
		pcall(function()
			local module = script.Parent:FindFirstChild("Sfx")
			if module then
				C.sfx = require(module)
			end
		end)
	end
	local sfx = C.sfx
	if type(sfx) == "table" and type(sfx.play) == "function" then
		pcall(sfx.play, name, opts)
	end
end

-- the cube belongs to CubeView: call it defensively
local function cubeCall(cube, method, ...)
	local fn = cube and cube[method]
	if type(fn) ~= "function" then
		return false, nil
	end
	local ok, res = pcall(fn, cube, ...)
	if not ok then
		warnOnce("cube:" .. method, res)
		return false, nil
	end
	return true, res
end

local function cubeAlive(cube)
	if type(cube) ~= "table" or cube._dead == true then
		return false
	end
	local model = cube.model
	if typeof(model) == "Instance" and model.Parent == nil then
		return false
	end
	return true
end

local function ended(reason)
	local fn = CarryView.onEnded
	if type(fn) == "function" then
		task.spawn(function()
			local ok, err = pcall(fn, reason)
			if not ok then
				warn("[CarryView] onEnded failed: " .. tostring(err))
			end
		end)
	end
end

----------------------------------------------------------------------------------------
-- the character
----------------------------------------------------------------------------------------
local function character()
	return C.testCharacter or (player and player.Character)
end

-- joints and measurements of a character's arms (cached per character); nil while it has no
-- humanoid, root, chest or shoulders (still loading) or is dead
local function getRig()
	local char = character()
	if not char or not char.Parent then
		C.rig = nil
		return nil
	end
	local cached = C.rig
	if cached and cached.char == char and cached.chest.Parent and cached.hrp.Parent then
		if cached.hum.Health <= 0 then
			return nil
		end
		return cached
	end
	C.rig = nil
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not hrp or not hrp:IsA("BasePart") then
		return nil
	end
	local r15 = hum.RigType == Enum.HumanoidRigType.R15
	local chest = char:FindFirstChild(r15 and "UpperTorso" or "Torso")
	if not chest or not chest:IsA("BasePart") then
		return nil
	end
	local r = { char = char, hum = hum, hrp = hrp, chest = chest, r15 = r15, j = {} }
	for _, d in ipairs(char:GetDescendants()) do
		-- newer avatars use AnimationConstraint joints with the same Transform / C0 / C1 / Part0 / Part1
		if d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
			local key = JOINT_KEYS[d.Name]
			if key and not r.j[key] and d.Part0 and d.Part1 then
				local c0 = d.C0
				local rot = c0 - c0.Position
				r.j[key] = { m = d, c0p = c0.Position, c1 = d.C1, c1inv = d.C1:Inverse(), rot = rot, rotInv = rot:Inverse(), last = nil }
			end
		end
	end
	local j = r.j
	if not j.rsh or not j.lsh or j.rsh.m.Part0 ~= chest or j.lsh.m.Part0 ~= chest then
		return nil
	end
	if r15 then
		r.armA = 0.72 -- shoulder joint -> elbow joint
		r.armB = 1.0 -- elbow joint -> palm
		r.lat = 0.4 -- how far outboard of the shoulder joint the hand line runs
		if j.rel then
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
		else
			r.armB = 0
			r.armA = 1.7
		end
		r.k = math.clamp((r.armA + r.armB) / 1.72, 0.5, 2.5)
	else
		r.armA = 1.4 -- R6: one straight arm
		r.armB = 0
		r.lat = 0.5
		r.k = math.clamp(chest.Size.Y / 2, 0.5, 2.5)
		r.armA = r.armA * r.k
		r.lat = r.lat * r.k
	end
	r.reach = r.armA + r.armB
	-- R6: the hand is the lower end of the one-piece arm
	local armPart = j.rsh.m.Part1
	r.handDrop = (armPart and armPart:IsA("BasePart")) and math.max(0.3, armPart.Size.Y * 0.5 - 0.1) or 0.9
	r.shoulderY = (j.rsh.c0p.Y + j.lsh.c0p.Y) * 0.5
	r.shoulderX = math.max(0.3, (math.abs(j.rsh.c0p.X) + math.abs(j.lsh.c0p.X)) * 0.5)
	r.depth = math.clamp(chest.Size.Z * 0.5, 0.25, 1.5)
	C.rig = r
	return r
end

-- cf: rotation of a joint in its parent part's axes -> the joint's Transform
local function toTransform(j, cf)
	return j.rotInv * cf * j.rot
end

-- two frames that are the same pose (a Transform read back is not bit-identical to the one written)
local function sameCF(a, b)
	return (a.Position - b.Position).Magnitude < 1e-3
		and a.LookVector:Dot(b.LookVector) > 0.99999
		and a.UpVector:Dot(b.UpVector) > 0.99999
end

-- where the palm ends up (chest space) for shoulder / elbow rotations given in parent axes
local function palmOf(r, sign, sCF, eCF)
	local j = r.j
	local sh = (sign > 0) and j.rsh or j.lsh
	local el = (sign > 0) and j.rel or j.lel
	local wr = (sign > 0) and j.rwr or j.lwr
	local upper = CFrame.new(sh.c0p) * sCF * sh.rot * sh.c1inv
	if not el then
		return upper:PointToWorldSpace(Vector3.new(0, -r.handDrop, 0))
	end
	local lower = upper * CFrame.new(el.c0p) * eCF * el.rot * el.c1inv
	if wr then
		return lower:PointToWorldSpace(wr.c0p) - lower.UpVector * 0.28
	end
	return lower:PointToWorldSpace(Vector3.new(0, -math.max(0.2, r.armB - 0.3), 0))
end

-- shoulder and elbow rotations (parent axes) that aim the arm at `hand` (chest space)
local function aimArm(r, sign, hand)
	local sh = (sign > 0) and r.j.rsh or r.j.lsh
	local t = hand - sh.c0p - Vector3.new(r.lat * sign, 0, 0)
	local dist = t.Magnitude
	local dir = (dist > 0.001) and (t / dist) or -YAXIS
	-- swing the hanging arm (-Y) onto `dir`, keeping the elbow hinge sideways
	local xr = XAXIS - dir * dir.X
	if xr.Magnitude < 0.001 then
		xr = ZAXIS
	else
		xr = xr.Unit
	end
	local yv = -dir
	local aim = CFrame.fromMatrix(ZERO, xr, yv, xr:Cross(yv))
	local a, b = r.armA, r.armB
	if b > 0.05 then
		local d = math.clamp(dist, math.abs(a - b) + 0.02, (a + b) * 0.999)
		local alpha = math.acos(math.clamp((a * a + d * d - b * b) / (2 * a * d), -1, 1))
		local inner = math.acos(math.clamp((a * a + b * b - d * d) / (2 * a * b), -1, 1))
		return aim * CFrame.Angles(0, sign * FLARE, 0) * CFrame.Angles(-alpha, 0, 0), CFrame.Angles(math.pi - inner, 0, 0)
	end
	return aim, IDENT
end

-- the same, corrected until the palm really is on `hand` (the arm hangs a little outboard of
-- its shoulder joint and the elbows are turned out, which the plain solution ignores)
local function solveArm(r, sign, hand)
	local aimAt = hand
	local sCF, eCF = aimArm(r, sign, aimAt)
	for _ = 1, 3 do
		local miss = hand - palmOf(r, sign, sCF, eCF)
		if miss.Magnitude < 0.01 then
			break
		end
		aimAt = aimAt + miss
		sCF, eCF = aimArm(r, sign, aimAt)
	end
	return sCF, eCF
end

-- writes one joint: the animation's own pose blended toward `cf` (parent axes) by w
local function writeJoint(j, cf, w)
	if not j then
		return
	end
	local m = j.m
	local cur = m.Transform
	if j.last ~= nil and sameCF(cur, j.last) then
		cur = IDENT -- nothing animated this joint since our last write
	end
	local out = cur:Lerp(toTransform(j, cf), w)
	m.Transform = out
	j.last = out
end

local function releaseJoints(r)
	if not r then
		return
	end
	pcall(function()
		for _, key in ipairs(ARM_KEYS) do
			local j = r.j[key]
			if j and j.last ~= nil then
				if sameCF(j.m.Transform, j.last) then
					j.m.Transform = IDENT
				end
				j.last = nil
			end
		end
	end)
end

----------------------------------------------------------------------------------------
-- where the cube is held (chest space)
----------------------------------------------------------------------------------------
local function holdCenter(r)
	-- upper chest: high enough for the camera behind the player to see it over his shoulders
	return Vector3.new(0, r.shoulderY - 0.3 * r.k, -(r.depth + 0.3 * r.k) - C.edge * 0.5)
end

local function handOnCube(sign)
	local e = C.edge
	return Vector3.new(sign * (e * 0.5 + 0.03), -0.05 * e, 0.25 * e)
end

local function overheadHand(r, sign)
	return Vector3.new(sign * (r.shoulderX + r.lat), r.shoulderY + r.reach * 0.95, -0.15 * r.k)
end

----------------------------------------------------------------------------------------
-- springs (Stepped)
----------------------------------------------------------------------------------------
local function clampAxis(x, v, lo, hi)
	if x < lo then
		return lo, math.max(v, 0)
	elseif x > hi then
		return hi, math.min(v, 0)
	end
	return x, v
end

local function resetSprings()
	C.o, C.ov = ZERO, ZERO
	C.th, C.thv = Vector2.new(0, 0), Vector2.new(0, 0)
	C.q, C.qv = 0, 0
	C.f, C.fv = ZERO, ZERO
	C.vl = nil
	C.acc = ZERO
	C.air = false
end

-- a knock: the catch, a landing, a jump
local function knock(down, slosh)
	C.ov = C.ov + Vector3.new(0, -down, 0)
	C.qv = C.qv - down * 0.8
	C.fv = C.fv + Vector3.new(0, -down * 0.6, 0)
	C.thv = C.thv + Vector2.new((math.random() - 0.5) * slosh, ((math.random() < 0.5) and -1 or 1) * slosh)
end

local function springs(r, dt)
	if C.calm then
		resetSprings()
		C.speed = 0
		return
	end
	-- how the chest accelerates, in its own axes (turning counts: the velocity swings round)
	local v = r.hrp.AssemblyLinearVelocity
	local vl = r.hrp.CFrame:VectorToObjectSpace(v)
	local a = ZERO
	if C.vl and dt > 1e-4 then
		a = (vl - C.vl) / dt
		local mag = a.Magnitude
		if mag > 220 then
			a = a * (220 / mag)
		end
	end
	C.vl = vl
	C.acc = C.acc + (a - C.acc) * math.min(1, dt * 18)
	a = C.acc
	local speed = math.sqrt(v.X * v.X + v.Z * v.Z)
	C.speed = speed
	local walk = clamp01(speed / 16)

	-- jumps and landings
	local state = r.hum:GetState()
	local air = state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping
	if air ~= C.air then
		C.air = air
		if air then
			knock(1.1, 0.5)
			cubeCall(C.cube, "flick")
		else
			knock(2.0, 1.6)
			cubeCall(C.cube, "drip", 0.4)
			cubeCall(C.cube, "flick")
			sound("bubble", { volume = 0.5, pitch = 1.5 })
		end
	end

	-- steps: every footfall dips the cube, rocks the water and may shake a drip loose
	local bob = ZERO
	if not air and walk > 0.08 then
		local before = C.stride
		C.stride = before + dt * (speed / 16) * (2 * math.pi / 0.7)
		local s = math.sin(C.stride)
		bob = Vector3.new(0.05 * s * walk, -0.07 * math.abs(s) * walk, 0)
		if math.floor(before / math.pi) ~= math.floor(C.stride / math.pi) then
			C.foot = -C.foot
			C.thv = C.thv + Vector2.new(0.25 * walk, C.foot * 0.9 * walk)
			C.fv = C.fv + Vector3.new(0, -0.5 * walk, 0)
			if C.foot > 0 and os.clock() >= C.nextDrip then
				C.nextDrip = os.clock() + 0.5
				cubeCall(C.cube, "drip", 0)
			end
		end
	end

	local n = (dt > 0.02) and 2 or 1
	local h = dt / n
	for _ = 1, n do
		-- the cube on the chest: K 150, damping ratio 0.5
		local acc = (bob - C.o) * 150 - C.ov * 12.2 - a * 0.5
		C.ov = C.ov + acc * h
		C.o = C.o + C.ov * h
		-- the water surface: K 70, damping ratio 0.16 (it keeps rocking)
		local tacc = -C.th * 70 - C.thv * 2.7 + Vector2.new(a.Z, -a.X) * 0.12
		C.thv = C.thv + tacc * h
		C.th = C.th + C.thv * h
		-- squash: K 220, damping ratio 0.3
		local qacc = -C.q * 220 - C.qv * 8.9 - a.Y * 0.11
		C.qv = C.qv + qacc * h
		C.q = C.q + C.qv * h
		-- the creature inside: K 60, damping ratio 0.4
		local facc = -C.f * 60 - C.fv * 6.2 - a * 0.35
		C.fv = C.fv + facc * h
		C.f = C.f + C.fv * h
	end

	local ox, oy, oz = C.o.X, C.o.Y, C.o.Z
	local vx, vy, vz = C.ov.X, C.ov.Y, C.ov.Z
	ox, vx = clampAxis(ox, vx, -0.3, 0.3)
	oy, vy = clampAxis(oy, vy, -0.38, 0.3)
	oz, vz = clampAxis(oz, vz, -0.35, 0.12) -- never into the chest
	C.o, C.ov = Vector3.new(ox, oy, oz), Vector3.new(vx, vy, vz)
	C.th = Vector2.new(math.clamp(C.th.X, -0.32, 0.32), math.clamp(C.th.Y, -0.32, 0.32))
	C.q = math.clamp(C.q, -0.16, 0.16)
	local m = math.max(0.04, (C.edge - C.fishLen * C.scale) * 0.4) -- room the creature has
	C.f = Vector3.new(math.clamp(C.f.X, -m, m), math.clamp(C.f.Y, -m * 0.7, m * 0.7), math.clamp(C.f.Z, -m, m))
end

----------------------------------------------------------------------------------------
-- Stepped: springs + the arms
----------------------------------------------------------------------------------------
local function endCarryLoops() end -- forward declaration (defined below)

local function simStep(dt)
	dt = math.clamp(tonumber(dt) or 0, 0, 0.05)
	C.t = C.t + dt
	local r = getRig()
	local phase = C.phase

	if not r then
		-- no living character: the arms are nobody's, the cube waits
		releaseJoints(C.rig)
		C.w = 0
		if C.active and (phase == "hold" or phase == "fly") then
			C.phase = "wait"
			C.wait = { cf = C.lastCF, t0 = C.t }
			resetSprings()
		elseif phase == "toss" then
			C.phase = "none"
		end
		if not C.active and C.phase ~= "farewell" then
			endCarryLoops()
		end
		return
	end
	if C.active and phase == "wait" and C.cube then
		-- a (new) character stands: the cube comes to its hands
		C.phase = "fly"
		phase = "fly"
		C.arms = "anim"
		C.armsT = 0
		C.fly = { from = (C.wait and C.wait.cf) or C.lastCF, t = 0, dur = nil, scale0 = C.scaleNow }
		C.wait = nil
		resetSprings()
	end

	local holding = phase == "hold" or phase == "fly"
	if phase == "hold" then
		springs(r, dt)
	end

	-- weight of the pose
	if holding then
		C.w = math.min(1, C.w + dt / BLEND_IN)
	else
		C.w = math.max(0, C.w - dt / BLEND_OUT)
	end

	-- the cube in chest space, and where the hands go
	local center = holdCenter(r)
	local lcf = CFrame.new(center + C.o) * CFrame.Angles(C.o.Z * 0.5, 0, -C.o.X * 0.5)
	C.localCF = lcf
	local hr = lcf:PointToWorldSpace(handOnCube(1))
	local hl = lcf:PointToWorldSpace(handOnCube(-1))
	if phase == "fly" and C.fly then
		C.armsT = C.armsT + dt
		local u = smooth(C.armsT / math.max(0.2, C.fly.dur or 0.5))
		if C.arms == "overhead" then
			-- from the lock-out of the lift down to the catch
			hr = overheadHand(r, 1):Lerp(hr, u)
			hl = overheadHand(r, -1):Lerp(hl, u)
		else
			-- reach out for it, a little wide and high
			local wide = (1 - u) * 0.35
			hr = hr + Vector3.new(wide, wide * 0.8, -wide * 0.5)
			hl = hl + Vector3.new(-wide, wide * 0.8, -wide * 0.5)
		end
	elseif phase == "toss" and C.toss then
		local u = clamp01((C.t - C.toss.t0) / BLEND_OUT)
		local up = Vector3.new(0, 0.9 * easeOutCubic(u), -0.35 * u)
		hr = C.toss.hr + up
		hl = C.toss.hl + up
	elseif phase == "farewell" and C.bye then
		hr = C.bye.hr
		hl = C.bye.hl
	end
	C.hands = { R = hr, L = hl }

	local w = C.w
	if C.arms == "overhead" and phase == "fly" then
		w = 1 -- the arms come straight from the bar: no blend from the idle pose
		C.w = 1
	end
	if w > 0 then
		local j = r.j
		local sR, eR = solveArm(r, 1, hr)
		local sL, eL = solveArm(r, -1, hl)
		writeJoint(j.rsh, sR, w)
		writeJoint(j.lsh, sL, w)
		writeJoint(j.rel, eR, w)
		writeJoint(j.lel, eL, w)
		writeJoint(j.rwr, IDENT, w)
		writeJoint(j.lwr, IDENT, w)
	elseif not holding then
		releaseJoints(r)
		if phase == "toss" then
			C.phase = "none"
		end
	end

	if not C.active and C.w <= 0 and C.phase ~= "farewell" then
		endCarryLoops()
	end
end

----------------------------------------------------------------------------------------
-- RenderStepped: the cube
----------------------------------------------------------------------------------------
local function findTop(cube)
	local top = C.top
	if top and top.cube == cube then
		return top
	end
	top = { cube = cube, slab = nil, ripples = {} }
	pcall(function()
		local model = cube.model
		local inner = model and model:FindFirstChild("Cube")
		if inner then
			for _, p in ipairs(inner:GetChildren()) do
				if p:IsA("BasePart") then
					if p.Name == "TopHighlight" then
						top.slab = p
					elseif p.Name == "Ripple" then
						table.insert(top.ripples, p)
					end
				end
			end
		end
	end)
	C.top = top
	return top
end

-- the water surface rocks: the cube's own top highlight and ripple strips tilt after CubeView
-- has placed them for this frame
local function slosh(cube, cubeCF)
	local th = C.th
	if math.abs(th.X) < 0.004 and math.abs(th.Y) < 0.004 then
		return
	end
	local top = findTop(cube)
	local slab = top.slab
	if not slab or not slab.Parent then
		return
	end
	local flatCF = slab.CFrame
	local pivot = cubeCF.Rotation + flatCF.Position
	local tilted = pivot * CFrame.Angles(th.X, 0, th.Y)
	for _, p in ipairs(top.ripples) do
		if p.Parent then
			p.CFrame = tilted * pivot:ToObjectSpace(p.CFrame)
		end
	end
	slab.CFrame = tilted * pivot:ToObjectSpace(flatCF)
end

-- places the cube and the creature for this frame and steps the cube
local function showCube(cube, cf, scale, dt, swim)
	local q = C.q
	if math.abs(q) > 0.003 then
		cubeCall(cube, "setScale", Vector3.new(scale * (1 - 0.5 * q), scale * (1 + q), scale * (1 - 0.5 * q)))
	else
		cubeCall(cube, "setScale", scale)
	end
	C.scaleNow = scale
	C.lastCF = cf
	cubeCall(cube, "setCFrame", cf)
	-- the creature: hovering in the middle, pushed about by the motion, nose along the cube's +X
	local k = scale / math.max(0.05, C.scale)
	local t = C.t
	local f = C.f
	local m = math.max(0.04, (C.edge - C.fishLen * C.scale) * 0.4)
	local pos = Vector3.new(
		f.X + math.sin(t * 0.6) * m * 0.35,
		f.Y + math.sin(t * 0.9 + 1.3) * C.edge * 0.035,
		f.Z + math.sin(t * 0.45 + 0.7) * m * 0.25
	) * k
	local fv = C.fv
	local dir = Vector3.new(1, math.clamp(fv.Y * 0.12, -0.35, 0.35), math.clamp(fv.Z * 0.15 + math.sin(t * 0.5) * 0.12, -0.5, 0.5))
	cubeCall(cube, "setFishFree", cf * CFrame.lookAt(pos, pos + dir))
	cubeCall(cube, "setSwim", swim or (1 + 0.6 * clamp01(C.speed / 16)), scale)
	cubeCall(cube, "step", dt)
	slosh(cube, cf)
end

local function finishCarry(reason, destroy)
	local cube = C.cube
	C.cube = nil
	C.active = false
	C.fly = nil
	C.wait = nil
	C.bye = nil
	C.top = nil
	if C.phase ~= "toss" then
		C.phase = "none"
	end
	if cube and destroy then
		cubeCall(cube, "destroy")
	end
	if reason then
		ended(reason)
	end
end

local function renderStep(dt)
	dt = math.clamp(tonumber(dt) or 0, 0, 0.1)
	local cube = C.cube
	if not cube then
		return
	end
	if not cubeAlive(cube) then
		-- somebody else destroyed it: the carry is over
		finishCarry("lost", false)
		return
	end
	local phase = C.phase
	local r = C.rig
	local chest = r and r.chest
	if chest and not chest.Parent then
		chest = nil
	end

	if phase == "hold" and chest then
		showCube(cube, chest.CFrame * C.localCF, C.scale, dt)
		-- an idle drip now and then
		if os.clock() >= C.nextDrip and C.speed < 2 then
			C.nextDrip = os.clock() + 1.4 + math.random() * 0.9
			cubeCall(cube, "drip", 0)
		end
	elseif phase == "fly" and chest and C.fly then
		local fly = C.fly
		local to = chest.CFrame * C.localCF
		local from = fly.from or to
		if not fly.dur then
			local dist = (to.Position - from.Position).Magnitude
			fly.dur = math.clamp(0.4 + dist * 0.012, 0.45, 0.8)
			fly.arc = math.clamp(dist * 0.18, 0.35, 3)
		end
		fly.t = fly.t + dt
		local u = clamp01(fly.t / fly.dur)
		local e = smooth(u)
		local pos = from.Position:Lerp(to.Position, e) + Vector3.new(0, fly.arc * math.sin(math.pi * u), 0)
		local cf = from.Rotation:Lerp(to.Rotation, e) + pos
		showCube(cube, cf, lerp(fly.scale0 or 1, C.scale, e), dt, 1.6)
		if fly.water then
			cubeCall(cube, "setWater", smooth(u * 1.5))
		end
		if u >= 1 then
			-- caught
			C.phase = "hold"
			C.fly = nil
			C.arms = "anim"
			if not C.calm then
				knock(2.4, 1.4)
			end
			cubeCall(cube, "setWater", 1)
			cubeCall(cube, "pulse")
			cubeCall(cube, "drip", 0.45)
			cubeCall(cube, "flick")
			C.nextDrip = os.clock() + 0.6
			sound("thud", { volume = 0.35, pitch = 1.7 })
			sound("bubble", { volume = 0.5, pitch = 1.2 })
		end
	elseif phase == "farewell" and C.bye then
		local bye = C.bye
		bye.t = bye.t + dt
		local u = clamp01(bye.t / FAREWELL)
		local lift = easeOutCubic(u / 0.3)
		local cf = bye.cf + Vector3.new(0, 1.1 * lift, 0)
		local burst = clamp01((u - 0.3) / 0.25)
		C.q = 0
		cubeCall(cube, "setScale", C.scale * (1 + 0.45 * easeOutCubic(burst)))
		cubeCall(cube, "setCFrame", cf)
		if u >= 0.3 then
			if not bye.popped then
				bye.popped = true
				cubeCall(cube, "pulse")
				cubeCall(cube, "drip", 1)
				cubeCall(cube, "flick")
				sound("splash", { volume = 0.45, pitch = 1.5 })
			end
			cubeCall(cube, "setWater", 1 - easeOutCubic(burst))
			-- the creature swims off toward the open sea, up and away, and is gone
			local v = clamp01((u - 0.3) / 0.7)
			local e = v * v * (3 - 2 * v)
			local pos = cf.Position + bye.sea * (9 * e) + Vector3.new(0, 2.2 * math.sin(math.pi * 0.5 * e), 0)
			local ahead = pos + bye.sea + Vector3.new(0, 0.35 * (1 - e), 0)
			cubeCall(cube, "setFishFree", CFrame.lookAt(pos, ahead))
			cubeCall(cube, "setSwim", 3, C.scale * (1 - 0.6 * e))
			cubeCall(cube, "setFishTransparency", smooth((v - 0.45) / 0.55))
		end
		cubeCall(cube, "step", dt)
		if u >= 1 then
			finishCarry(nil, true)
			if C.w <= 0 then
				endCarryLoops()
			end
		end
	else
		-- waiting for a character (dead, respawning): hover where it was
		local wait = C.wait
		local cf = (wait and wait.cf) or C.lastCF
		if cf then
			local t = C.t - ((wait and wait.t0) or 0)
			C.q = 0
			showCube(cube, cf + Vector3.new(0, math.sin(t * 1.7) * 0.1, 0), C.scaleNow, dt, 1)
		end
	end
end

----------------------------------------------------------------------------------------
-- loops
----------------------------------------------------------------------------------------
local function onStepped(_, dt)
	local ok, err = pcall(simStep, dt)
	if not ok then
		warnOnce("stepped", err)
	end
end

local function onRender(dt)
	local ok, err = pcall(renderStep, dt)
	if not ok then
		warnOnce("render", err)
	end
end

local function bindLoops()
	if C.bound or C.manual then
		return
	end
	C.bound = true
	C.stepped = RunService.Stepped:Connect(onStepped)
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Last.Value - 1, onRender)
end

endCarryLoops = function()
	releaseJoints(C.rig)
	C.w = 0
	C.hands = nil
	C.toss = nil
	if C.phase == "toss" then
		C.phase = "none"
	end
	if not C.bound then
		return
	end
	C.bound = false
	if C.stepped then
		C.stepped:Disconnect()
		C.stepped = nil
	end
	pcall(function()
		RunService:UnbindFromRenderStep(BIND_NAME)
	end)
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
local function carryEdge(size)
	local k = 1
	local top = EDGE_MAX
	local r = getRig()
	if r then
		k = math.clamp(r.k, 0.75, 1.5)
		if not r.r15 then
			top = 2.4 -- R6 arms do not bend: they cannot get round a wider cube
		end
	end
	return math.clamp(EDGE_MIN + 0.13 * ((tonumber(size) or 3) - 3), EDGE_MIN, top) * k
end

function CarryView.start(info)
	info = (type(info) == "table") and info or {}
	local cube = info.cube
	if cube ~= nil and not cubeAlive(cube) then
		cube = nil
	end
	if C.cube and C.cube ~= cube then
		-- a carry is running with another cube: it ends here
		releaseJoints(C.rig)
		finishCarry("replaced", true)
	end
	if info.reducedMotion ~= nil then
		C.calm = info.reducedMotion == true
	end

	local built = false
	if not cube then
		if info.speciesId == nil then
			return false -- nothing to carry
		end
		local ok, res = pcall(function()
			local CubeView = require(script.Parent:WaitForChild("CubeView", 5))
			return CubeView.new(info.speciesId, { size = info.size, mutation = info.mutation, tier = info.tier })
		end)
		if not ok or type(res) ~= "table" then
			warn("[CarryView] could not build the cube: " .. tostring(res))
			return false
		end
		cube = res
		built = true
	end

	C.gen = C.gen + 1
	C.cube = cube
	C.info = { speciesId = info.speciesId, tier = info.tier, size = info.size, mutation = info.mutation }
	C.active = true
	C.top = nil
	C.bye = nil
	C.toss = nil
	C.wait = nil
	C.t = 0
	C.nextDrip = os.clock() + 0.8
	resetSprings()

	-- nothing of the cube may ever push the player
	pcall(function()
		for _, d in ipairs(cube.model:GetDescendants()) do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanTouch = false
				d.CanQuery = false
				d.Massless = true
			end
		end
	end)

	local size = tonumber(cube.size) or 3
	C.edge = carryEdge(size)
	C.scale = math.clamp(C.edge / math.max(0.5, size), 0.05, 1)
	local okLen, len = cubeCall(cube, "fishLength")
	if not okLen or type(len) ~= "number" then
		len = tonumber(cube._len) or size * 0.6
	end
	C.fishLen = len
	cubeCall(cube, "lookAt", nil)
	cubeCall(cube, "setSilhouette", 0)

	local scale0 = 1
	local okS, s = cubeCall(cube, "getScale")
	if okS and type(s) == "number" then
		scale0 = s
	end
	local from = nil
	if built then
		-- a fresh cube: it forms just above the hands
		scale0 = C.scale * 0.35
		cubeCall(cube, "setWater", 0)
	else
		local okC, cf = cubeCall(cube, "getCFrame")
		if okC and typeof(cf) == "CFrame" then
			from = cf
		end
		cubeCall(cube, "setWater", 1)
	end
	C.scaleNow = scale0
	C.lastCF = from
	C.arms = (not built and info.arms ~= "anim") and "overhead" or "anim"
	C.armsT = 0
	C.w = 0
	C.fly = { from = from, t = 0, dur = nil, scale0 = scale0, water = built, lift = built }

	local r = getRig()
	if r then
		C.phase = "fly"
		local lcf = CFrame.new(holdCenter(r))
		C.localCF = lcf
		if built then
			-- starts a little above where it will be held
			C.fly.from = r.chest.CFrame * lcf + Vector3.new(0, 1.3, 0)
			C.lastCF = C.fly.from
		end
	else
		-- no character yet: wait for one (the cube hovers where it is, or stays hidden)
		C.phase = "wait"
		C.wait = { cf = from, t0 = 0 }
		if built then
			cubeCall(cube, "setWater", 1)
		end
	end
	bindLoops()
	return true
end

function CarryView.stop(how)
	local cube = C.cube
	if not cube then
		-- nothing carried (any more): only make sure the arms and the loops are free
		C.active = false
		if C.phase ~= "farewell" then
			endCarryLoops()
			C.phase = "none"
		end
		return
	end
	if (how == "release" or how == "sold") and cubeAlive(cube) and C.lastCF and C.phase ~= "farewell" then
		-- the farewell: the render loop plays it out, then destroys the cube
		local r = getRig()
		local hands = C.hands
		C.active = false
		C.phase = "farewell"
		C.bye = {
			t = 0,
			cf = C.lastCF,
			sea = SEA,
			hr = hands and hands.R or ZERO,
			hl = hands and hands.L or ZERO,
		}
		if not r or not hands then
			C.w = 0
		end
		C.fly = nil
		C.wait = nil
		cubeCall(cube, "lookAt", nil)
		ended("released")
		bindLoops()
		return
	end
	if C.phase == "farewell" then
		C.w = 0
	end
	finishCarry("stopped", true)
	endCarryLoops()
	C.phase = "none"
end

function CarryView.active()
	return C.active == true
end

function CarryView.peek()
	if C.active and C.cube and cubeAlive(C.cube) then
		return C.cube
	end
	return nil
end

function CarryView.cube()
	local cube = C.cube
	if not cube or not C.active then
		return nil
	end
	if not cubeAlive(cube) then
		finishCarry("lost", false)
		return nil
	end
	-- let go: the creature is the cube's own again, the squash is taken out; the scale stays
	-- (DockShow.dockTo grows the cube back while it flies, at the pace the creature grows)
	local scale = C.scaleNow
	cubeCall(cube, "setFishFree", nil)
	cubeCall(cube, "setSwim", 1, scale)
	cubeCall(cube, "setScale", scale)
	cubeCall(cube, "lookAt", nil)
	if C.lastCF then
		cubeCall(cube, "setCFrame", C.lastCF)
	end
	local hands = C.hands
	C.phase = "toss"
	C.toss = { t0 = C.t, hr = hands and hands.R or ZERO, hl = hands and hands.L or ZERO }
	if not hands then
		C.w = 0
	end
	finishCarry("handed", false)
	if C.w <= 0 then
		endCarryLoops()
	end
	return cube
end

function CarryView.setReducedMotion(on)
	C.calm = on == true
end

-- Test seams (Studio Edit has no LocalPlayer and no running game loop). Not used by the game.
--   CarryView._test({ character = Model | nil, manual = bool })   manual: no loops, call _sim / _render
--   CarryView._sim(dt)  CarryView._render(dt)  CarryView._state() -> the internal state table
function CarryView._test(options)
	options = options or {}
	C.testCharacter = options.character
	C.rig = nil
	if options.manual ~= nil then
		C.manual = options.manual == true
	end
end

function CarryView._sim(dt)
	simStep(dt)
end

function CarryView._render(dt)
	renderStep(dt)
end

function CarryView._state()
	return C
end

-- the arms never stay posed on a character that is going away
if player then
	player.CharacterRemoving:Connect(function()
		releaseJoints(C.rig)
		C.rig = nil
	end)
end

return CarryView
