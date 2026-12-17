--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanMirror.Body (client). Phase 22, decision 5: the poses of OTHER
-- players. The math is the one of DockShow (the lift: a base pose from the bar height, feet
-- planted, two-bone IK onto the bar) and TrainShow (the hang: the body hangs from the shoulders,
-- exact two-bone IK onto the grips, the rep / hop / drop timelines), made per rig and per bar so
-- that it can run for several remote characters at once. Nothing here knows a player: the caller
-- passes a rig (Body.rig(character)), a bar frame and times. Never used on the local character.
--
-- Every joint is written through Motor6D.Transform (or AnimationConstraint.Transform) from
-- RunService.Stepped, which runs AFTER the Animator has written that frame's animation, so the pose
-- wins over the replicated default animations; the root is placed by the caller (CFrame returned).

local Body = {}

local IDENT = CFrame.new()
local UP = Vector3.new(0, 1, 0)
local XAXIS = Vector3.new(1, 0, 0)
local ZAXIS = Vector3.new(0, 0, 1)

----------------------------------------------------------------------------------------
-- easing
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
local function backOut(t, c)
	t = clamp01(t)
	local u = t - 1
	return 1 + (c + 1) * u * u * u + c * u * u
end
Body.clamp01, Body.lerp, Body.smooth = clamp01, lerp, smooth
Body.easeOutQuad, Body.easeOutCubic, Body.easeInOutCubic = easeOutQuad, easeOutCubic, easeInOutCubic

----------------------------------------------------------------------------------------
-- rig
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
Body.JOINT_KEYS = JOINT_KEYS

-- one arm as a planar chain (TrainShow.measureArm)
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
		u = Vector3.new(0, -0.85, 0) - sh.c1.Position
		w = Vector3.new(0, 0, 0)
	end
	local A = math.sqrt(u.X * u.X + u.Y * u.Y)
	local B = math.sqrt(w.X * w.X + w.Y * w.Y)
	if A < 0.2 or A > 5 or B > 5 or -u.Y < 0.15 or (el and (B < 0.2 or -w.Y < 0.15)) then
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
	arm.handX = u.X + w.X
	arm.reachQ = -u.Y - w.Y
	arm.ok = true
	return arm
end

-- joint lookup + limb measurements of a character (nil when it is not a usable humanoid rig)
function Body.rig(char)
	if typeof(char) ~= "Instance" then
		return nil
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
		last = {},
		count = 0,
	}
	for _, d in ipairs(char:GetDescendants()) do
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
				r.count = r.count + 1
			end
		end
	end
	if not r.j.root then
		return nil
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
	-- the lift's arm (DockShow): shoulder -> elbow, elbow -> palm, sideways offset of the hand line
	if r.r15 then
		r.armA, r.armB, r.lat = 0.72, 1.0, 0.4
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
		r.armA, r.armB, r.lat = 1.4, 0, 0.5
	end
	-- the hang's arms (TrainShow)
	r.armR = measureArm(j.rsh, j.rel, j.rwr, 1)
	r.armL = measureArm(j.lsh, j.lel, j.lwr, -1)
	if j.rsh and j.lsh then
		r.shMid = (j.rsh.c0p + j.lsh.c0p) * 0.5
	end
	r.chinAbove, r.headHalfZ, r.chestHalfZ = 0.15, 0.6, 0.5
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
	if r.r15 then
		r.stand = hum.HipHeight + hrp.Size.Y * 0.5
	else
		local leg = char:FindFirstChild("Left Leg")
		local legY = (leg and leg:IsA("BasePart")) and leg.Size.Y or 2
		r.stand = legY + hrp.Size.Y * 0.5 + hum.HipHeight
	end
	r.canHang = r.armR.ok and r.armL.ok and r.shMid ~= nil
	return r
end

function Body.alive(r)
	return r ~= nil and r.hrp.Parent ~= nil and r.char.Parent ~= nil and r.hum.Health > 0
end

-- writes one joint; `cf` in the parent part's axes. k < 1 eases from the last pose written.
local function put(r, key, cf, k)
	local j = r.j[key]
	if not j then
		return IDENT
	end
	local last = r.last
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
Body.put = put

-- every joint back to identity (the Animator takes over again on its next step)
function Body.release(r, keys)
	if not r then
		return
	end
	for key, j in pairs(r.j) do
		if not keys or keys[key] then
			pcall(function()
				j.m.Transform = IDENT
			end)
			r.last[key] = nil
		end
	end
end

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
Body.chestRelOf = chestRelOf

----------------------------------------------------------------------------------------
-- THE LIFT (DockShow's procedural body: base pose from the bar height + overlays)
----------------------------------------------------------------------------------------
local FIELDS = { "squat", "lean", "fold", "twist", "head", "headYaw", "rise", "sway", "stance", "armPitch", "armBend", "armOut" }
Body.FIELDS = FIELDS

local function newPose(values)
	local p = {}
	for _, f in ipairs(FIELDS) do
		p[f] = (values and values[f]) or 0
	end
	return p
end
Body.newPose = newPose

local function mixPose(out, a, b, t)
	for _, f in ipairs(FIELDS) do
		local x = a[f]
		out[f] = x + (b[f] - x) * t
	end
end

function Body.clearPose(p)
	for _, f in ipairs(FIELDS) do
		p[f] = 0
	end
end

local POSE = {
	stand = newPose({ armPitch = 0.06, armBend = 0.14, armOut = 0.06 }),
	grip = newPose({ squat = 0.36, lean = 0.10, fold = 0.30, head = 0.22, stance = 0.07 }),
	overhead = newPose({ squat = 0.0, lean = -0.03, fold = -0.12, head = 0.26, stance = 0.09 }),
	slam = newPose({ squat = 0.92, lean = 0.25, fold = 0.62, head = 0.50, stance = 0.12 }),
}
Body.POSE = POSE

-- the deck-level standing CFrame of this rig at a feet marker, looking along -Z (out to sea)
function Body.liftBase(r, feet, deckTopY)
	return CFrame.new(feet.X, deckTopY + r.stand, feet.Z)
end

-- how high this avatar presses the bar (DockShow.measureTop); G = { restY, topY, barOverheadY }
function Body.measureTop(r, base, restY, barOverheadY)
	local top = barOverheadY - 0.7
	local j = r.j
	local cf = base
	if j.root then
		cf = cf * j.root.c0 * j.root.c1inv
	end
	if j.waist then
		cf = cf * j.waist.c0 * j.waist.c1inv
	end
	if j.rsh then
		local shoulderY = (cf * CFrame.new(j.rsh.c0p)).Position.Y
		top = math.clamp(shoulderY + (r.armA + r.armB) * 0.95, restY + 1.6, math.max(restY + 1.6, barOverheadY))
	end
	return top
end

-- one arm: free pose blended toward a two-bone IK that puts the hand on the bar line `bar`
local function poseArmToBar(r, shoulder, elbow, parentCF, sign, P, grip, bar)
	if not shoulder then
		return
	end
	local sCF = CFrame.Angles(0, 0, sign * P.armOut) * CFrame.Angles(P.armPitch, 0, 0)
	local eCF = CFrame.Angles(P.armBend, 0, 0)
	if grip > 0.001 and bar then
		local sp = parentCF * CFrame.new(shoulder.c0p)
		local lat = r.lat * sign
		local axis = bar.RightVector
		local anchor = sp:PointToWorldSpace(Vector3.new(lat, 0, 0))
		local target = bar.Position + axis * (anchor - bar.Position):Dot(axis)
		local t = sp:PointToObjectSpace(target) - Vector3.new(lat, 0, 0)
		local dist = t.Magnitude
		local dir = (dist > 0.001) and (t / dist) or Vector3.new(0, -1, 0)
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
			sCF, eCF = ikS, ikE
		else
			sCF = sCF:Lerp(ikS, grip)
			eCF = eCF:Lerp(ikE, grip)
		end
	end
	put(r, (sign > 0) and "rsh" or "lsh", sCF)
	if elbow then
		put(r, (sign > 0) and "rel" or "lel", eCF)
	end
end

local scratch = newPose()

-- The lift pose. A = { base, yaw, barFrame (bar centre, X along the bar), barY, restY, topY, lowY,
-- add (overlay pose), standW (0..1 toward the relaxed stand), grip (0..1 hands on the bar) }.
-- Writes every joint and returns the root CFrame (the caller places the root).
function Body.poseLift(r, A)
	local P = scratch
	local y = A.barY
	if y >= A.restY then
		mixPose(P, POSE.grip, POSE.overhead, smooth((y - A.restY) / math.max(0.1, A.topY - A.restY)))
		P.rise = P.rise + math.max(0, y - A.topY)
	else
		mixPose(P, POSE.grip, POSE.slam, clamp01((A.restY - y) / math.max(0.1, A.restY - A.lowY)))
	end
	local add = A.add
	if add then
		for _, f in ipairs(FIELDS) do
			P[f] = P[f] + add[f]
		end
	end
	if A.standW and A.standW > 0 then
		mixPose(P, P, POSE.stand, clamp01(A.standW))
	end
	local rootCF = A.base * CFrame.Angles(0, A.yaw or 0, 0)
	local j = r.j
	local chestCF
	if r.r15 then
		local h = math.clamp(P.squat, 0, 1.3)
		local s = -math.asin(math.clamp(r.thigh / r.shin * math.sin(h), -0.98, 0.98))
		local drop = r.thigh * (1 - math.cos(h)) + r.shin * (1 - math.cos(s))
		local rootT = put(r, "root", CFrame.new(P.sway, P.rise - drop, 0) * CFrame.Angles(-P.lean, 0, 0))
		local waistT = put(r, "waist", CFrame.Angles(0, P.twist, 0) * CFrame.Angles(-P.fold, 0, 0))
		put(r, "neck", CFrame.Angles(0, P.headYaw, 0) * CFrame.Angles(P.head, 0, 0))
		put(r, "rhip", CFrame.Angles(0, 0, P.stance) * CFrame.Angles(h + P.lean, 0, 0))
		put(r, "lhip", CFrame.Angles(0, 0, -P.stance) * CFrame.Angles(h + P.lean, 0, 0))
		put(r, "rknee", CFrame.Angles(s - h, 0, 0))
		put(r, "lknee", CFrame.Angles(s - h, 0, 0))
		put(r, "rank", CFrame.Angles(-s, 0, 0))
		put(r, "lank", CFrame.Angles(-s, 0, 0))
		put(r, "rwr", IDENT)
		put(r, "lwr", IDENT)
		chestCF = rootCF * chestRelOf(r, rootT, waistT)
		poseArmToBar(r, j.rsh, j.rel, chestCF, 1, P, A.grip or 1, A.barFrame)
		poseArmToBar(r, j.lsh, j.lel, chestCF, -1, P, A.grip or 1, A.barFrame)
	else
		local pitch = P.lean + P.fold * 0.6
		local rootT = put(r, "root", CFrame.new(P.sway, P.rise, 0) * CFrame.Angles(0, P.twist * 0.5, 0) * CFrame.Angles(-pitch, 0, 0))
		put(r, "neck", CFrame.Angles(0, P.headYaw, 0) * CFrame.Angles(P.head, 0, 0))
		put(r, "rhip", CFrame.Angles(pitch, 0, 0))
		put(r, "lhip", CFrame.Angles(pitch, 0, 0))
		chestCF = rootCF * chestRelOf(r, rootT, IDENT)
		poseArmToBar(r, j.rsh, nil, chestCF, 1, P, A.grip or 1, A.barFrame)
		poseArmToBar(r, j.lsh, nil, chestCF, -1, P, A.grip or 1, A.barFrame)
	end
	return rootCF
end

-- Arms only (the carry): the hands on a virtual bar `barFrame` in front of the chest, nothing
-- else of the body is written, so the replicated walk / idle keeps playing under the arms.
local ARM_KEYS = { rsh = true, lsh = true, rel = true, lel = true, rwr = true, lwr = true }
Body.ARM_KEYS = ARM_KEYS
function Body.poseArms(r, rootCF, barFrame, grip)
	local j = r.j
	local P = scratch
	Body.clearPose(P)
	P.armPitch, P.armBend, P.armOut = 0.06, 0.14, 0.06
	-- the chest as the Animator left it this frame is close to the rest chest: use the rest chain
	local chestCF = rootCF * chestRelOf(r, IDENT, IDENT)
	poseArmToBar(r, j.rsh, r.r15 and j.rel or nil, chestCF, 1, P, grip, barFrame)
	poseArmToBar(r, j.lsh, r.r15 and j.lel or nil, chestCF, -1, P, grip, barFrame)
end

----------------------------------------------------------------------------------------
-- THE PULL-UP (TrainShow's hang, per gym state `g`)
--   g = { bar = { frame, center, half, radius }, geo = measureHang(...), swayOsc, bounceOsc,
--         phase = "hop" | "hang" | "drop" | "done", hop, rep, queued, drop, blendUntil, ev(name, data) }
----------------------------------------------------------------------------------------
local REP_TIME = 0.85
local T_SET, T_PULL, T_HOLD, T_DOWN = 0.10, 0.30, 0.08, 0.27
local HOP_TIME = 0.35
local HOP_CROUCH = 0.26
local LAND_TIME = 0.26
local LEAN0, ARCH0, HEAD0, HIP0 = 0.05, 0.03, 0.02, 0.03
local KNEE0_R, KNEE0_L, ANKLE0 = -0.10, -0.14, -0.30
local SWIVEL_TOP = 0.75
Body.HOP_CROUCH = HOP_CROUCH

-- the bar of a pull-up rig part (TrainShow.readBar); `fallback` = { center, length }
function Body.readBar(part, fallback)
	local center = fallback and fallback.center or Vector3.new(-11, 7.7, 10)
	local length = fallback and tonumber(fallback.length) or 6.9
	local radius = 0.16
	local axis = XAXIS
	if part and part:IsA("BasePart") then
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
	return { frame = CFrame.fromMatrix(center, axis, UP), center = center, half = length * 0.5, radius = radius }
end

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

local function solveArm(arm, tl)
	local ty, tz = tl.Y, tl.Z
	local rr = math.sqrt(ty * ty + tz * tz)
	local psi = math.pi
	local q = rr
	if rr > 0.001 then
		local s = math.clamp(arm.zc / rr, -0.9, 0.9)
		psi = math.atan2(-tz, -ty) + math.asin(s)
		q = rr * math.sqrt(1 - s * s)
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
	local phiE = phiT - arm.sign * alpha
	local th1 = phiE - arm.phiU
	local ex, eq = A * math.cos(phiE), A * math.sin(phiE)
	local phiF = math.atan2(D * math.sin(phiT) - eq, D * math.cos(phiT) - ex)
	local th2 = phiF - th1 - arm.phiW
	return CFrame.Angles(psi, 0, 0) * CFrame.Angles(0, 0, -th1), CFrame.Angles(0, 0, -th2)
end

local function gripSolve(g, arm, sh, chestCF, swivel)
	local sp = chestCF * CFrame.new(sh.c0p)
	local world = g.bar.frame * Vector3.new(arm.sign * g.geo.grip, 0, 0)
	local tl = sp:PointToObjectSpace(world)
	local sCF, eCF = solveArm(arm, tl)
	if swivel ~= 0 and tl.Magnitude > 0.05 then
		sCF = CFrame.fromAxisAngle(tl.Unit, arm.sign * swivel) * sCF
	end
	return sCF, eCF
end

local function gripArms(r, g, chestCF, swivel)
	local j = r.j
	if j.rsh then
		local sCF, eCF = gripSolve(g, r.armR, j.rsh, chestCF, swivel)
		put(r, "rsh", sCF)
		put(r, "rel", eCF)
	end
	if j.lsh then
		local sCF, eCF = gripSolve(g, r.armL, j.lsh, chestCF, swivel)
		put(r, "lsh", sCF)
		put(r, "lel", eCF)
	end
end

local function freeArm(r, g, arm, shKey, elKey, chestCF, pitch, out, bend, grip, k)
	local sh = r.j[shKey]
	if not sh then
		return
	end
	local sCF = CFrame.Angles(pitch, 0, 0) * CFrame.Angles(0, 0, arm.sign * out)
	local eCF = CFrame.Angles(bend, 0, 0)
	if grip > 0.001 then
		local gs, ge = gripSolve(g, arm, sh, chestCF, 0)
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

local function freeArms(r, g, chestCF, pitch, out, bend, grip, k)
	freeArm(r, g, r.armR, "rsh", "rel", chestCF, pitch, out, bend, grip, k)
	freeArm(r, g, r.armL, "lsh", "lel", chestCF, pitch, out, bend, grip, k)
end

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
	local rootT = put(r, "root", CFrame.Angles(-lean, 0, 0), k)
	put(r, "rhip", CFrame.Angles(lean, 0, 0), k)
	put(r, "lhip", CFrame.Angles(lean, 0, 0), k)
	return rootT
end

local function freeLegs(r, hipR, kneeR, hipL, kneeL, ankle, k)
	put(r, "rhip", CFrame.Angles(0, 0, 0.04) * CFrame.Angles(hipR, 0, 0), k)
	put(r, "lhip", CFrame.Angles(0, 0, -0.04) * CFrame.Angles(hipL, 0, 0), k)
	put(r, "rknee", CFrame.Angles(kneeR, 0, 0), k)
	put(r, "lknee", CFrame.Angles(kneeL, 0, 0), k)
	put(r, "rank", CFrame.Angles(ankle, 0, 0), k)
	put(r, "lank", CFrame.Angles(ankle, 0, 0), k)
end

local function hangRoot(r, g, chestRel, q, zb, sway, pitch)
	local s = CFrame.Angles(sway, 0, 0) * Vector3.new(0, -q, zb)
	local rot = CFrame.Angles(sway + pitch, 0, 0)
	local mid = chestRel * r.shMid
	return g.bar.frame * (CFrame.new(s - rot * mid) * rot)
end

-- numbers for this avatar hanging from this bar; floorY = the deck under the bar
function Body.measureHang(r, bar, floorY)
	local j = r.j
	local g = {}
	local natural = (math.abs(j.rsh.c0p.X + r.armR.handX) + math.abs(j.lsh.c0p.X + r.armL.handX)) * 0.5
	g.grip = math.clamp(natural + 0.12, 0.55, math.max(0.55, bar.half - 0.3))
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
	g.r0 = g.oneBone and reach or (reach * 0.985)
	g.zb0 = g.r0 * 0.13
	g.q0 = math.sqrt(g.r0 * g.r0 - g.zb0 * g.zb0)
	g.qTop = math.min(math.clamp(r.chinAbove + 0.1, 0.15, 0.45), g.q0 * 0.5)
	if g.oneBone then
		g.qTop = g.q0 * 0.55
	end
	g.rise = g.q0 - g.qTop
	g.zbTop = math.clamp(math.max(r.chestHalfZ, r.headHalfZ - 0.1) + 0.24, 0.45, 0.95)
	g.floorY = floorY
	g.standY = floorY + r.stand
	return g
end

function Body.deadHangRoot(r, g)
	local j = r.j
	local rootT = j.root and (j.root.rotInv * j.root.rot) or IDENT
	local waistCF = CFrame.Angles(ARCH0, 0, 0)
	local waistT = j.waist and (j.waist.rotInv * waistCF * j.waist.rot) or IDENT
	return hangRoot(r, g, chestRelOf(r, rootT, waistT), g.geo.q0, g.geo.zb0, 0, LEAN0)
end

-- the stand-up spot after letting go (TrainShow.startDrop's `to`)
function Body.standSpot(g)
	local bar = g.bar
	return bar.frame * CFrame.new(0, g.geo.standY - bar.center.Y, g.geo.zb0)
end

local function ev(g, name, data)
	local fn = g.ev
	if fn then
		pcall(fn, name, data)
	end
end

-- 0 (first level) .. 1 (top level): how punchy a rep is (GymLevel 1..15)
function Body.effortOfLevel(level)
	return clamp01(((tonumber(level) or 1) - 1) / 14)
end

-- interval = the server's rep cadence (Config.tuning.training.interval)
function Body.startRep(g, F, now, interval)
	local tSet, tPullBase, tHold, tDown, total = T_SET, T_PULL, T_HOLD, T_DOWN, REP_TIME
	interval = tonumber(interval) or 0.6
	local fast = false
	if interval >= 1.2 then
		tSet, tPullBase, tHold, tDown = 0.14, 0.42, 0.12, 0.40
		total = math.clamp(interval - 0.09, 1.1, 1.3)
	elseif interval <= 0.8 then
		local k = math.clamp(interval / 0.6, 0.85, 1.3)
		tSet, tPullBase, tHold, tDown = 0.07 * k, 0.17 * k, 0.05 * k, 0.17 * k
		total = math.max(tSet + tPullBase + tHold + tDown + 0.06, interval - 0.06)
		fast = true
	end
	local tPull = tPullBase - (fast and 0.03 or 0.07) * F
	g.rep = {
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
		topped = false,
		bottomed = false,
	}
end

local function repChannels(rep, t, C)
	local a = rep.tSet
	local b = a + rep.tPull
	local c = b + rep.tHold
	local d = c + rep.tDown
	if t < a then
		local s = smooth(t / a)
		C.p, C.e, C.setB, C.tuck, C.kick, C.top = 0.06 * s, s, s, 0, 0, 0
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
		C.p, C.e, C.setB, C.tuck, C.kick, C.top = 1 + 0.012 * math.sin(math.pi * u), 1, 0, 1, 0, 1
	elseif t < d then
		local v = (t - c) / rep.tDown
		C.p = 1 - (0.3 * v + 0.7 * v * v)
		C.e = 1
		C.setB = 0
		C.tuck = 1 - smooth(v * 1.15)
		C.kick = 0
		C.top = 1 - smooth(v / 0.35)
	else
		C.p, C.e, C.setB, C.tuck, C.kick, C.top = 0, 1 - smooth((t - d) / (rep.tRelax or 0.1)), 0, 0, 0, 0
	end
end
Body.repChannels = repChannels

-- start the hop from where the root is now (from = CFrame)
function Body.startHop(r, g, from, now)
	local goal = Body.deadHangRoot(r, g)
	local look = from.LookVector
	local delta = g.bar.frame:VectorToObjectSpace(goal.Position - from.Position)
	local dist = math.sqrt(delta.X * delta.X + delta.Z * delta.Z)
	g.phase = "hop"
	g.hop = {
		t0 = now,
		dur = math.clamp(HOP_TIME + 0.03 * dist, HOP_TIME, 0.6),
		from = from.Position,
		fromRot = CFrame.Angles(0, math.atan2(-look.X, -look.Z), 0),
		to = goal.Position,
		toRot = goal.Rotation,
		dist = dist,
		dir = (delta.Z > 0.5) and -1 or 1,
	}
	g.rep = nil
	g.drop = nil
	g.swayOsc = g.swayOsc or {}
	g.bounceOsc = g.bounceOsc or {}
	table.clear(g.swayOsc)
	table.clear(g.bounceOsc)
end

-- straight into the dead hang (joined late / came into range during the session)
function Body.startHang(g, now)
	g.phase = "hang"
	g.hop = nil
	g.rep = nil
	g.drop = nil
	g.blendUntil = now + 0.15
	g.swayOsc = g.swayOsc or {}
	g.bounceOsc = g.bounceOsc or {}
end

local function enterHang(g, now)
	local h = g.hop
	g.hop = nil
	g.phase = "hang"
	g.blendUntil = now + 0.12
	local swing = math.clamp(0.07 + 0.02 * (h and h.dist or 0), 0.07, 0.2) * ((h and h.dir) or 1)
	addOsc(g.swayOsc, now, swing, 1.6, 5.2)
	addOsc(g.bounceOsc, now, 0.05, 7, 20)
	ev(g, "grab")
end

function Body.startDrop(r, g, now, fromCF)
	local bar = g.bar
	local to = Body.standSpot(g)
	local from = fromCF or g.lastRoot or r.hrp.CFrame
	local height = math.max(0, from.Position.Y - to.Position.Y)
	g.drop = {
		t0 = now,
		from = from.Position,
		fromRot = from.Rotation,
		to = to,
		fall = math.clamp(math.sqrt(2 * height / 110), 0.1, 0.26),
		landed = false,
	}
	g.phase = "drop"
	g.hop = nil
	g.rep = nil
	g.queued = nil
	g.finishPending = false
	local _ = bar
end

local C = { p = 0, e = 0, setB = 0, tuck = 0, kick = 0, top = 0 }

local poseHang, poseDrop

local function poseHop(r, g, now, dt)
	local h = g.hop
	local u = (now - h.t0) / h.dur
	if u >= 1 then
		enterHang(g, now)
		return poseHang(r, g, now, dt)
	end
	local k = math.min(1, dt * 26)
	local rot = h.fromRot:Lerp(h.toRot, smooth(u / 0.8))
	local rootCF, rootT, waistT
	local pitch, out, bend, grip
	if u < HOP_CROUCH then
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
			local ext = easeOutCubic(v / 0.2)
			rootT = plantLegs(r, 0.62 * (1 - ext), 0.14 * (1 - ext), k)
		else
			local trail = math.sin(math.pi * clamp01((v - 0.2) / 0.7))
			rootT = put(r, "root", IDENT, k)
			local hip = lerp(-0.24 * trail, HIP0 - 0.5 * LEAN0, settle)
			freeLegs(r, hip, lerp(-0.55 * trail, KNEE0_R, settle), hip + 0.06 * trail, lerp(-0.35 * trail, KNEE0_L, settle), lerp(-0.45 * trail, ANKLE0, settle), k)
		end
		waistT = put(r, "waist", CFrame.Angles(lerp(-0.18 * (1 - easeOutCubic(v / 0.3)), ARCH0, settle), 0, 0), k)
		put(r, "neck", CFrame.Angles(lerp(0.3, HEAD0, settle), 0, 0), k)
		pitch = lerp(-0.7, 2.95, easeInOutCubic(v / 0.75))
		out = lerp(0.12, 0.2, v)
		bend = lerp(0.25, 0.08, v)
		grip = smooth((v - 0.6) / 0.35)
	end
	g.lastRoot = rootCF
	freeArms(r, g, rootCF * chestRelOf(r, rootT, waistT), pitch, out, bend, grip, k)
	return rootCF
end

poseHang = function(r, g, now, dt)
	local geo = g.geo
	local rep = g.rep
	if rep then
		local t = now - rep.t0
		repChannels(rep, t, C)
		if not rep.topped and t >= rep.tSet + rep.tPull then
			rep.topped = true
			ev(g, "top", rep.F)
		end
		if g.finishPending and rep.topped and t >= rep.tSet + rep.tPull + rep.tHold then
			Body.startDrop(r, g, now)
			return poseDrop(r, g, now, dt)
		end
		if not rep.bottomed and t >= rep.tEnd then
			rep.bottomed = true
			if rep.fast then
				addOsc(g.bounceOsc, now, 0.045 + 0.015 * rep.F, 9, 26)
				addOsc(g.swayOsc, now, 0.022 + 0.014 * rep.F, 2.2, 5.2)
			else
				addOsc(g.bounceOsc, now, 0.055 + 0.02 * rep.F, 7, 21)
				addOsc(g.swayOsc, now, 0.05 + 0.03 * rep.F, 1.4, 4.4)
			end
		end
		if t >= rep.total then
			g.rep = nil
			if g.queued then
				local F = g.queued
				g.queued = nil
				Body.startRep(g, F, now, g.interval)
			end
		end
	else
		C.p, C.e, C.setB, C.tuck, C.kick, C.top = 0, 0, 0, 0, 0, 0
		if g.finishPending then
			Body.startDrop(r, g, now)
			return poseDrop(r, g, now, dt)
		end
		if g.queued then
			local F = g.queued
			g.queued = nil
			Body.startRep(g, F, now, g.interval)
		end
	end
	local p, e = C.p, C.e
	local sway = sumOsc(g.swayOsc, now) + 0.012 * math.sin(now * 0.9)
	local bounce = sumOsc(g.bounceOsc, now)
	local q = geo.q0 - geo.rise * p * (rep and rep.riseK or 1) + bounce + 0.012 * math.sin(now * 2.1)
	local zb = geo.zb0 + (geo.zbTop - geo.zb0) * (0.45 * e + 0.55 * smooth(p / 0.18))
	if geo.oneBone then
		q = math.min(q, geo.reach)
		zb = math.sqrt(math.max(0, geo.reach * geo.reach - q * q))
	else
		local rr = math.sqrt(q * q + zb * zb)
		local limit = geo.reach * 0.998
		if rr > limit then
			q = q * limit / rr
			zb = zb * limit / rr
		end
	end
	g.shownPull = p
	local lean = LEAN0 + 0.06 * e + 0.09 * smooth(p)
	local arch = ARCH0 + 0.07 * e + 0.03 * p
	local nod = math.clamp(bounce * 3, -0.2, 0.25)
	local head = HEAD0 + 0.04 * e + 0.2 * C.top - (lean - LEAN0) - (arch - ARCH0) - nod
	local k = nil
	if now < (g.blendUntil or 0) then
		k = math.min(1, dt * 30)
	end
	local rootT = put(r, "root", IDENT, k)
	local waistT = put(r, "waist", CFrame.Angles(arch, 0, 0), k)
	put(r, "neck", CFrame.Angles(head, 0, 0), k)
	put(r, "rwr", IDENT, k)
	put(r, "lwr", IDENT, k)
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
	local rootCF = hangRoot(r, g, chestRel, q, zb, sway, lean)
	g.lastRoot = rootCF
	gripArms(r, g, rootCF * chestRel, SWIVEL_TOP * smooth((p - 0.2) / 0.8))
	return rootCF
end

poseDrop = function(r, g, now, dt)
	local d = g.drop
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
		local ready = smooth((u - 0.4) / 0.6)
		rootT = put(r, "root", IDENT, k)
		waistT = put(r, "waist", CFrame.Angles(-0.06, 0, 0), k)
		put(r, "neck", CFrame.Angles(-0.18, 0, 0), k)
		freeLegs(r, lerp(0.3, 0, ready), lerp(-0.6, 0, ready), lerp(0.2, 0, ready), lerp(-0.45, 0, ready), lerp(-0.3, 0, ready), k)
		pitch, out, bend = lerp(2.8, 2.1, u), 0.35, 0.35
	else
		if not d.landed then
			d.landed = true
			ev(g, "land", to.Position)
		end
		local v = (tau - d.fall) / LAND_TIME
		if v >= 1 then
			g.phase = "done"
			g.lastRoot = to
			return to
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
	g.lastRoot = rootCF
	freeArms(r, g, rootCF * chestRelOf(r, rootT, waistT), pitch, out, bend, 0, k)
	return rootCF
end

-- one frame of the gym; returns the root CFrame (nil once the drop has finished: g.phase "done")
function Body.poseGym(r, g, now, dt)
	local phase = g.phase
	if phase == "hop" then
		return poseHop(r, g, now, dt)
	elseif phase == "hang" then
		return poseHang(r, g, now, dt)
	elseif phase == "drop" then
		return poseDrop(r, g, now, dt)
	end
	return nil
end

-- a rep the server completed: one pull-up (at most one more queued)
function Body.queueRep(g, F, now)
	if g.phase ~= "hop" and g.phase ~= "hang" then
		return false
	end
	if g.phase == "hop" or g.rep then
		g.queued = math.max(g.queued or 0, F)
		return true
	end
	Body.startRep(g, F, now, g.interval)
	return true
end

-- let go (finishes a pull that is on its way up first)
function Body.finishGym(r, g, now)
	if g.phase == "hop" then
		local h = g.hop
		if h and (now - h.t0) / h.dur < HOP_CROUCH then
			g.phase = "done"
			return
		end
		Body.startDrop(r, g, now)
		return
	end
	if g.phase ~= "hang" then
		return
	end
	local rep = g.rep
	if rep and (now - rep.t0) < rep.tSet + rep.tPull + rep.tHold then
		g.finishPending = true
		return
	end
	Body.startDrop(r, g, now)
end

return Body
