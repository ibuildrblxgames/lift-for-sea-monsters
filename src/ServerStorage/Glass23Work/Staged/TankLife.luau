--!nonstrict
-- LIFT THE OCEAN! / TankLife (client, phase 22: "make the glass-floor aquarium the reward").
-- The behaviours of the creatures in the four tanks. TankSwim owns the ONE render step, the scan
-- of the Exhibits folders, the distance throttle and every pose; for each lot it hands its records
-- to TankLife.stepLot, which moves every creature and returns nothing: rec.p (position), rec.h
-- (heading, unit) and rec.roll are what TankSwim poses. Nothing here resizes a creature: every body
-- keeps the size the server built it at (the tank's ONE habitat scale, phase 20).
--
-- Families (TankLife.plan, from the built model and the copy's attributes; deterministic):
--   "school"  small residents (shown length <= SMALL_LEN studs, not long-bodied): two or more swim
--             together as a school (at most SCHOOL_MAX each) in formation behind one anchor that laps
--             the upper water; a lone small one roams
--   "weave"   long bodies (nose to tail >= LONG_ASPECT x its width and height, or an eel / wyrm /
--             serpent / dragon / basilisk / mosasaur / sturgeon): a closed slalom that passes left and
--             right of the tank's own structures (wreck, chest, clam, columns, rock piles: read from
--             Pier<k>.Aquarium), low over the bed
--   "cruise"  giants (largest side >= GIANT_SIDE studs at the tank's scale): one slow loop under the
--             whole plot, as high as the glass allows (lower when a featured creature is above it)
--   "roam"    everyone else: the lap in its own territory (Config.tankRoam), as before phase 22
--   featured  (exhibit attribute Featured = true): a lap right under the middle of the glass, the
--             viewing area; a featured giant keeps its cruise, at the top
--   curious   some species (TankLife.isCurious): while the lot's OWNER stands on his own plot above the
--             glass, a curious roamer / weaver / featured creature drifts up under his feet
-- Everybody gives way to bigger bodies (a soft push, the smaller one moves more) and, while one
-- ARRIVES, every smaller creature moves aside. The walls, the bed and the surface: every position goes
-- through TankSwim's reach clamp (TankLife.clamp: the phase-20 rules, along the real heading).
--
-- Arrival (exhibit attribute Arrival = server time, stamped by PierBuilder when ONE new copy lands in
-- a slot): the creature swims in from under the hatch to the middle of the glass and then on to its
-- family's path; smaller creatures move aside; its name pops above the glass (TankLife.namePop, for
-- everybody whose camera is near that plot).

local Players = game:GetService("Players")

local TankLife = {}

TankLife.SMALL_LEN = 3.2 -- studs at the tank's scale: a school fish
TankLife.SCHOOL_MAX = 6
TankLife.LONG_ASPECT = 2.0
TankLife.GIANT_SIDE = 9 -- studs at the tank's scale (the tank is 32 x 13.8 x 30)
TankLife.GIANT_NATURAL = 50 -- studs: a giant by nature (CreatureSizing's visual length) ...
TankLife.GIANT_SHOWN = 6 -- ... cruises when it is at least this big in the tank
TankLife.LONG_NAMED = 1.3 -- an eel / wyrm / dragon ... weaves when at least this much longer than wide
TankLife.ARRIVE_FRESH = 6 -- seconds: an Arrival stamp older than this is history (a late joiner)
TankLife.NAME_TIME = 3.4 -- seconds the arrival's name stays up
TankLife.NAME_DISTANCE = 75 -- studs from the camera to that tank: the plot and its neighbours (44 apart)

local sin, cos, abs, sqrt, exp = math.sin, math.cos, math.abs, math.sqrt, math.exp
local clamp = math.clamp
local V3 = Vector3.new
local ZERO = Vector3.zero

local LONG_WORDS = { "eel", "wyrm", "serpent", "dragon", "basilisk", "mosasaur", "sturgeon" }
local CURIOUS_WORDS = {
	"otter", "cat", "dumbo", "turtle", "chick", "fox", "hippocamp", "puff", "sprite", "bun", "bunnyfin",
	"octopus", "imp", "walrus", "hound", "gecko", "cuttle", "nautilus", "cherub", "lynx", "unicorn",
	"hermit", "seahorse", "dumpling", "pea", "seahound", "whelp", "squid",
}

local TIER_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }

local function smooth(t)
	t = clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function words(text)
	local list = {}
	for w in string.gmatch(string.lower(tostring(text or "")), "[%a]+") do
		list[#list + 1] = w
	end
	return list
end

-- does any word of `text` end with one of `keys`
local function hasWord(text, keys)
	for _, w in ipairs(words(text)) do
		for _, key in ipairs(keys) do
			if #w >= #key and string.sub(w, -#key) == key then
				return true
			end
		end
	end
	return false
end

function TankLife.isCurious(name, family)
	return hasWord(name, CURIOUS_WORDS) or hasWord(family, CURIOUS_WORDS)
end

function TankLife.isLongName(name, family)
	return hasWord(name, LONG_WORDS) or hasWord(family, LONG_WORDS)
end

-- the family of one record (before schools are formed): "school" | "weave" | "cruise" | "roam".
-- Long: a slim body (nose to tail >= LONG_ASPECT x its width and height), or an eel / wyrm / dragon ...
-- that is at least LONG_NAMED x as long as it is wide (a coiled wyrm is a giant, not a weaver).
-- Giant: its largest side at the tank's scale is GIANT_SIDE studs or more, or the species is a giant
-- by nature (rec.natural: its visual length, CreatureSizing, >= GIANT_NATURAL studs) and still at
-- least GIANT_SHOWN studs here.
function TankLife.kindOf(rec)
	local e = rec.extent or V3(rec.len * 0.62, rec.len * 0.62, rec.len)
	local side = math.max(e.X, e.Y)
	local aspect = e.Z / math.max(side, 1e-3)
	local long = aspect >= TankLife.LONG_ASPECT or (aspect >= TankLife.LONG_NAMED and TankLife.isLongName(rec.name, rec.family))
	local biggest = math.max(e.X, e.Y, e.Z)
	local giant = biggest >= TankLife.GIANT_SIDE or ((tonumber(rec.natural) or 0) >= TankLife.GIANT_NATURAL and biggest >= TankLife.GIANT_SHOWN)
	if long then
		return "weave"
	elseif giant then
		return "cruise"
	elseif rec.len <= TankLife.SMALL_LEN then
		return "school"
	end
	return "roam"
end

----------------------------------------------------------------------------------------
-- the weave path: a closed slalom through the tank's structures
----------------------------------------------------------------------------------------
local LANDMARK_PARTS = { WreckHull = 2.2, Chest = 1.6, Clam = 1.5, Column = 0.9, ColumnFallen = 1.2, Rock = 0, Coral = 0 }

-- lot-local landmarks { x, z, r, top } of a pier's tank (merged when closer than 3.5 studs), or nil
function TankLife.landmarks(pier, offset)
	local aq = pier and pier:FindFirstChild("Aquarium")
	if not aq then
		return nil
	end
	local raw = {}
	for _, part in ipairs(aq:GetChildren()) do
		local r = part:IsA("BasePart") and LANDMARK_PARTS[part.Name]
		if r then
			local size = part.Size
			local radius = r > 0 and r or math.max(size.X, size.Z) * 0.5
			if part.Name ~= "Rock" or size.X >= 2.4 then
				local p = part.Position - offset
				raw[#raw + 1] = { x = p.X, z = p.Z, r = radius, top = p.Y + size.Y * 0.5 }
			end
		end
	end
	local merged = {}
	for _, m in ipairs(raw) do
		local into = nil
		for _, g in ipairs(merged) do
			if (g.x - m.x) ^ 2 + (g.z - m.z) ^ 2 < 3.5 * 3.5 then
				into = g
				break
			end
		end
		if into then
			local n = into.n + 1
			into.x = (into.x * into.n + m.x) / n
			into.z = (into.z * into.n + m.z) / n
			into.r = math.max(into.r, m.r)
			into.top = math.max(into.top, m.top)
			into.n = n
		else
			merged[#merged + 1] = { x = m.x, z = m.z, r = m.r, top = m.top, n = 1 }
		end
	end
	if #merged < 3 then
		return nil
	end
	return merged
end

-- lot-local waypoints around the tank centre `c` (Vector3) inside half-room `hx`, `hz`: each landmark
-- is passed on alternate sides (inside / outside of it, seen from the middle)
function TankLife.weavePoints(marks, c, hx, hz)
	table.sort(marks, function(a, b)
		return math.atan2(a.z - c.Z, a.x - c.X) < math.atan2(b.z - c.Z, b.x - c.X)
	end)
	local points = {}
	for i, m in ipairs(marks) do
		local dx, dz = m.x - c.X, m.z - c.Z
		local d = sqrt(dx * dx + dz * dz)
		if d < 1e-3 then
			dx, dz, d = 1, 0, 1
		end
		local side = (i % 2 == 0) and 1 or -1
		local gap = m.r + 2.2
		local x = m.x + dx / d * gap * side
		local z = m.z + dz / d * gap * side
		x = clamp(x, c.X - hx + 2, c.X + hx - 2)
		z = clamp(z, c.Z - hz + 2, c.Z + hz - 2)
		points[#points + 1] = { x = x, z = z, top = m.top }
	end
	-- an odd count would put two neighbours on the same side: the slalom still closes
	return points
end

local function catmull(p0, p1, p2, p3, t)
	local t2, t3 = t * t, t * t * t
	return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
end

-- world point of the closed spline `pts` (world Vector3 list) at parameter u in [0, #pts)
local function splineAt(pts, u)
	local n = #pts
	local i = math.floor(u)
	local t = u - i
	local function P(j)
		return pts[(j % n) + 1]
	end
	return catmull(P(i - 1), P(i), P(i + 1), P(i + 2), t), (P(i + 1) - P(i)).Magnitude
end
TankLife._splineAt = splineAt

----------------------------------------------------------------------------------------
-- the reach clamp (phase 20 rules, TankSwim's): the body's middle stays its own reach away from the
-- glass walls (along its heading and across it), and between the bed and the surface
----------------------------------------------------------------------------------------
function TankLife.clamp(rec, pos, h)
	local lo, hi = rec.lo, rec.hi
	if not lo then
		return pos
	end
	local flat = sqrt(h.X * h.X + h.Z * h.Z)
	local hx, hz = 1, 0
	if flat > 1e-5 then
		hx, hz = abs(h.X) / flat, abs(h.Z) / flat
	end
	local slack = 0.5 + rec.swing
	local ex = hx * rec.halfLen + hz * rec.halfWid + slack
	local ez = hz * rec.halfLen + hx * rec.halfWid + slack
	local x, z = pos.X, pos.Z
	if hi.X - lo.X > 2 * ex then
		x = clamp(x, lo.X + ex, hi.X - ex)
	else
		x = (lo.X + hi.X) * 0.5
	end
	if hi.Z - lo.Z > 2 * ez then
		z = clamp(z, lo.Z + ez, hi.Z - ez)
	else
		z = (lo.Z + hi.Z) * 0.5
	end
	-- a nose-up beyond the 0.08 rad the reach already holds lifts the body's ends further
	local pitch = math.asin(clamp(h.Y, -1, 1))
	local ey = rec.reachY + math.max(0, rec.halfLen * (abs(sin(pitch)) - 0.08))
	local y = pos.Y
	if hi.Y - lo.Y > 2 * ey then
		y = clamp(y, lo.Y + ey, hi.Y - ey)
	else
		y = (lo.Y + hi.Y) * 0.5
	end
	-- (phase 23) the glass room: the dry tunnel (rec.obsLo / obsHi, its outer glass) stands in the
	-- water from the floor up. The body's middle stays its reach away from it like from a wall: a
	-- middle that got into that margin goes out the nearest way that fits (over the roof, to the
	-- left or right wing, or behind the end wall), and keeps the side it took unless another one
	-- is clearly nearer (no flicking from side to side).
	local olo, ohi = rec.obsLo, rec.obsHi
	if olo then
		local axl, axh = olo.X - ex, ohi.X + ex
		local ayh = ohi.Y + ey
		local azl, azh = olo.Z - ez, ohi.Z + ez
		if x > axl and x < axh and y < ayh and z > azl and z < azh then
			local cost = {
				up = (ayh <= hi.Y - ey + 1e-3) and (ayh - y) or nil,
				left = (axl >= lo.X + ex - 1e-3) and (x - axl) or nil,
				right = (axh <= hi.X - ex + 1e-3) and (axh - x) or nil,
				back = (azh <= hi.Z - ez + 1e-3) and (azh - z) or nil,
			}
			local best, bestCost = nil, math.huge
			for side, c in pairs(cost) do
				if c < bestCost or (c == bestCost and side == "up") then
					best, bestCost = side, c
				end
			end
			local last = rec.obsSide
			if last and last ~= best and cost[last] and cost[last] < bestCost + 1.5 then
				best = last
			end
			if best == "left" then
				x = axl
			elseif best == "right" then
				x = axh
			elseif best == "back" then
				z = azh
			else
				-- over the roof; a body whose reach (its bank and sway margins included) is more than
				-- the room over the roof leaves is centred in that room: never into the tunnel (the
				-- shared habitat scale keeps every body's real height inside it)
				best = "up"
				if ayh <= hi.Y - ey then
					y = ayh
				else
					y = (ohi.Y + hi.Y) * 0.5
				end
			end
			rec.obsSide = best
		end
	end
	return V3(x, y, z)
end

----------------------------------------------------------------------------------------
-- plan: who is in which family, the schools, the weave order, the cruise loops
----------------------------------------------------------------------------------------
-- ls = TankSwim's lot state { fish = { slot -> rec } }, ctx = the lot's frame (see TankSwim.ctxOf)
function TankLife.plan(ls, ctx)
	local recs = {}
	for _, rec in pairs(ls.fish) do
		recs[#recs + 1] = rec
	end
	table.sort(recs, function(a, b)
		return a.slot < b.slot
	end)
	local featuredNonGiant = nil
	local smalls, weavers, giants = {}, {}, {}
	for _, rec in ipairs(recs) do
		local kind = TankLife.kindOf(rec)
		rec.baseKind = kind
		rec.school = nil
		if rec.featured and kind ~= "cruise" then
			rec.kind = "featured"
			featuredNonGiant = rec
		elseif kind == "school" then
			smalls[#smalls + 1] = rec
			rec.kind = "school"
		elseif kind == "weave" then
			weavers[#weavers + 1] = rec
			rec.kind = "weave"
		elseif kind == "cruise" then
			giants[#giants + 1] = rec
			rec.kind = "cruise"
		else
			rec.kind = "roam"
		end
		-- giants keep to their loop; school fish stay with their school
		rec.curiousOk = rec.curious == true and (rec.kind == "roam" or rec.kind == "weave" or rec.kind == "featured")
	end
	-- schools: two or more small fish; at most SCHOOL_MAX in one, the rest share out evenly
	ls.schools = {}
	if #smalls == 1 then
		smalls[1].kind = "roam"
		smalls[1].curiousOk = smalls[1].curious == true
	elseif #smalls >= 2 then
		local count = math.ceil(#smalls / TankLife.SCHOOL_MAX)
		for s = 1, count do
			local old = ls.schoolKeep and ls.schoolKeep[s]
			ls.schools[s] = {
				index = s,
				members = {},
				a = old and old.a or (s * 2.1 + ctx.k * 0.7),
				dir = (s % 2 == 1) and 1 or -1,
				spacing = 1.2,
			}
		end
		for i, rec in ipairs(smalls) do
			local school = ls.schools[(i - 1) % count + 1]
			school.members[#school.members + 1] = rec
			rec.school = school
			rec.schoolIdx = #school.members
		end
		for _, school in ipairs(ls.schools) do
			local biggest = 0
			for _, rec in ipairs(school.members) do
				biggest = math.max(biggest, rec.len)
			end
			school.spacing = 1.05 * math.max(biggest, 1.2)
		end
	end
	ls.schoolKeep = ls.schools
	-- weavers: one slalom, the weavers spread along it
	ls.weave = nil
	if #weavers > 0 and ctx.marks then
		local pts = TankLife.weavePoints(ctx.marks, ctx.localCenter, ctx.room.X * 0.5, ctx.room.Z * 0.5)
		if ctx.obsHi then
			-- (phase 23) the glass room: a waypoint over the tunnel's band is lifted over its roof
			local olo, ohi = ctx.obsLo, ctx.obsHi
			for _, p in ipairs(pts) do
				local wx = ctx.offset.X + p.x
				if wx > olo.X - 2.5 and wx < ohi.X + 2.5 and ctx.offset.Z + p.z < ohi.Z + 2.5 then
					p.top = math.max(p.top, ohi.Y + 0.8)
				end
			end
		end
		if #pts >= 3 then
			local world = {}
			for _, p in ipairs(pts) do
				world[#world + 1] = ctx.offset + V3(p.x, 0, p.z)
			end
			ls.weave = { pts = world, tops = pts }
			for i, rec in ipairs(weavers) do
				if rec.wu == nil then
					rec.wu = ((i - 1) / #weavers) * #world
				end
				rec.wLift = (i - 1) * 1.4
			end
		end
	end
	if not ls.weave then
		for _, rec in ipairs(weavers) do
			rec.kind = "roam"
		end
	end
	-- giants: one loop each, the second one lower and half a turn behind
	for i, rec in ipairs(giants) do
		rec.giantIdx = i
		if rec.ca == nil then
			rec.ca = (i - 1) * math.pi + ctx.k * 0.9
		end
	end
	ls.featuredAbove = featuredNonGiant
	ls.planned = true
end

----------------------------------------------------------------------------------------
-- step
----------------------------------------------------------------------------------------
-- the lap of a centre / half box (TankSwim's breathing oval)
local function lap(center, half, a, s)
	local breatheX = 0.72 + 0.28 * sin(a * 0.37 + s)
	local breatheZ = 0.78 + 0.22 * sin(a * 0.53 + s * 2.3)
	return center + V3(half.X * sin(a) * breatheX, half.Y * sin(a * 0.61 + s * 3.1), half.Z * cos(a) * breatheZ)
end
TankLife._lap = lap

-- formation of a school, in the anchor's frame (+Z = behind it), in units of the school's spacing
local FORMATION = {
	V3(0, 0, 0), V3(-1, 0.25, 0.9), V3(1, -0.2, 1), V3(0, 0.45, 1.9), V3(-1.15, -0.3, 2.2), V3(1.2, 0.3, 2.3),
}

-- top of the water a body of this record can reach (its centre)
local function topFor(rec, ctx)
	return ctx.hi.Y - rec.reachY
end

local function behaviourTarget(rec, ls, ctx, dt, now)
	local kind = rec.kind
	local c = ctx.center
	if kind == "featured" then
		-- a lap right under the middle of the glass: the viewing area
		rec.fa = (rec.fa or rec.slot * 1.3) + rec.dir * dt * 0.95 / 2.6
		if ctx.obsHi then
			-- (phase 23) the glass room: the viewing area is the tunnel: a lap along its roof, right
			-- over the heads of whoever walks in
			local olo, ohi = ctx.obsLo, ctx.obsHi
			local along = math.max(0.3, math.min(6, (ohi.Z - olo.Z) * 0.5 - rec.halfLen - 1))
			local halfG = V3(math.max(0.3, math.min(2.4, (ohi.X - olo.X) * 0.5)), 0.2, along)
			return lap(V3((olo.X + ohi.X) * 0.5, ohi.Y + rec.reachY + 0.5, (olo.Z + ohi.Z) * 0.5), halfG, rec.fa, rec.seed), 1.6
		end
		local half = V3(math.max(0.3, math.min(2.8, ctx.room.X * 0.5 - rec.halfLen - 1.5)), 0.2, math.max(0.3, math.min(2.4, ctx.room.Z * 0.5 - rec.halfLen - 1.5)))
		return lap(V3(c.X, topFor(rec, ctx) - 0.1, c.Z), half, rec.fa, rec.seed), 1.6
	elseif kind == "school" and rec.school then
		local school = rec.school
		local anchor = school.anchorCF
		if not anchor or school.stepAt ~= now then
			-- the school's anchor laps the upper water (one move per frame for the whole school)
			school.stepAt = now
			local adt = dt
			school.a = school.a + school.dir * adt * 2.0 / 7.5
			-- (a featured animal has the water right under the glass: the schools lap below it)
			local ymid = ctx.hi.Y - 2.6 - (school.index - 1) * 3.2 - (ls.featuredAbove and 3 or 0)
			local centre = V3(c.X, ymid, c.Z)
			local half = V3(9.5, 0.7, 9)
			local p = lap(centre, half, school.a, school.index * 1.9)
			local ahead = lap(centre, half, school.a + school.dir * 0.03, school.index * 1.9)
			local fwd = ahead - p
			if fwd.Magnitude < 1e-4 then
				fwd = V3(1, 0, 0)
			end
			fwd = V3(fwd.X, fwd.Y * 0.3, fwd.Z)
			anchor = CFrame.lookAt(p, p + fwd)
			school.anchorCF = anchor
		end
		local off = FORMATION[(rec.schoolIdx - 1) % #FORMATION + 1] * school.spacing
		local i = rec.schoolIdx
		local wob = V3(sin(now * 0.9 + i * 1.7), 0.5 * sin(now * 1.3 + i * 2.3), sin(now * 0.7 + i * 3.1)) * (0.22 * school.spacing)
		return anchor:PointToWorldSpace(off) + wob, 2.6
	elseif kind == "weave" and ls.weave then
		local pts = ls.weave.pts
		local n = #pts
		local _, seg = splineAt(pts, rec.wu)
		local speed = 1.9 * (1 - 0.35 * rec.big)
		rec.wu = (rec.wu + speed * dt / math.max(seg, 1)) % n
		local p = splineAt(pts, rec.wu)
		-- low over the bed, a little over the structure it passes
		local idx = math.floor(rec.wu) % n + 1
		local top = ls.weave.tops[idx].top
		local y = math.max(ctx.lo.Y + rec.reachY, top + 0.8 + rec.reachY * 0.5) + rec.wLift + 0.6 * sin(rec.wu * 1.7 + rec.seed)
		return V3(p.X, y, p.Z), speed + 0.8
	elseif kind == "cruise" then
		-- one slow loop under the whole plot
		local slack = 1 + rec.swing
		local rx = math.max(0.3, ctx.room.X * 0.5 - rec.halfWid - slack)
		local rz = math.max(0.3, ctx.room.Z * 0.5 - rec.halfWid - slack)
		local rate = math.min(0.16, 1.0 / math.max(1, (rx + rz) * 0.5))
		rec.ca = rec.ca + rec.dir * rate * dt
		local y = topFor(rec, ctx) - 0.2
		local above = ls.featuredAbove
		if above and above ~= rec and not ctx.obsHi then -- (phase 23: in the glass room it swims below)
			y = y - (above.reachY * 2 + 0.8)
		end
		y = y - ((rec.giantIdx or 1) - 1) * 2.5
		return V3(c.X + rx * sin(rec.ca), y, c.Z + rz * cos(rec.ca)), 1.4
	end
	-- roam: the lap of its own territory (Config.tankRoam), as before
	rec.a = rec.a + rec.dir * rec.rate * dt
	return lap(rec.center, rec.half, rec.a, rec.seed), math.max(1.2, rec.rate * math.max(1, (rec.half.X + rec.half.Z) * 0.5) * 1.6)
end

local function bezier(a, b, c, t)
	local u = 1 - t
	return a * (u * u) + b * (2 * u * t) + c * (t * t)
end

-- the arrival: from under the hatch to the middle of the glass
function TankLife.startArrival(rec, ctx, now)
	local top = topFor(rec, ctx)
	if ctx.obsHi then
		-- (phase 23) the glass room: in through the hatch in the lid, down to just over the tunnel
		local olo, ohi = ctx.obsLo, ctx.obsHi
		local mid = (olo.Z + ohi.Z) * 0.5
		local g0 = V3(ctx.hatch.X, top, ctx.hatch.Z)
		local g1 = V3(ctx.hatch.X + 2 * rec.dir, (top + ohi.Y + rec.reachY) * 0.5, (ctx.hatch.Z + mid) * 0.5 + 1)
		local g2 = V3((olo.X + ohi.X) * 0.5, ohi.Y + rec.reachY + 0.6, mid + 2)
		rec.arrive = { t0 = now, d = clamp(3.4 + 0.14 * rec.len, 3.4, 6), p0 = g0, p1 = g1, p2 = g2 }
		rec.p = TankLife.clamp(rec, g0, V3(0, 0, 1))
		rec.v = V3(0, -0.6, 0.3)
		rec.h = V3(0, 0, 1)
		return
	end
	local hz = ctx.hatch.Z
	local c = ctx.center
	local startZ = math.min(hz + 1.5, ctx.hi.Z - rec.halfLen - 0.5 - rec.swing)
	local p0 = V3(ctx.hatch.X, top, startZ)
	local p1 = V3(c.X + 1.5 * rec.dir, top - math.min(2.5, (ctx.hi.Y - ctx.lo.Y) * 0.15), (startZ + c.Z) * 0.5)
	local p2 = V3(c.X, top - 0.2, c.Z - math.min(3, rec.halfLen))
	local duration = clamp(3.2 + 0.14 * rec.len, 3.2, 6)
	rec.arrive = { t0 = now, d = duration, p0 = p0, p1 = p1, p2 = p2 }
	rec.p = TankLife.clamp(rec, p0, V3(0, 0, -1))
	rec.v = V3(0, 0, -0.6)
	rec.h = V3(0, 0, -1)
end

-- the most a body may nose up or down: a long body stays level-ish (0.08 rad, what its reach holds),
-- and a body that fills the tank's height stays as level as the water leaves room for
local function pitchCap(rec)
	local cap = rec.len >= 6 and 0.08 or 0.3
	if rec.lo and rec.halfLen > 1e-3 then
		local room = (rec.hi.Y - rec.lo.Y) * 0.5 - (rec.reachY - rec.halfLen * 0.08)
		if rec.obsHi then
			-- (phase 23) the glass room: a body that only fits over the tunnel keeps to that room
			room = math.min(room, (rec.hi.Y - rec.obsHi.Y) * 0.5 - (rec.reachY - rec.halfLen * 0.08))
		end
		cap = math.min(cap, math.asin(clamp(room / rec.halfLen, 0, 1)))
	end
	rec.maxPitch = math.max(0, cap)
	return rec.maxPitch
end

-- one step of a lot: every record's rec.p / rec.h / rec.roll
-- ctx: { k, lo, hi, center, room, offset, hatch, localCenter, owner (Vector3 | nil), marks }
function TankLife.stepLot(ls, ctx, dt, now)
	if not ls.planned then
		TankLife.plan(ls, ctx)
	end
	local list = ls.list
	if not list then
		list = {}
		for _, rec in pairs(ls.fish) do
			list[#list + 1] = rec
		end
		table.sort(list, function(a, b)
			return a.slot < b.slot
		end)
		ls.list = list
	end
	local n = #list
	-- 1. where each one wants to be
	for i = 1, n do
		local rec = list[i]
		local target, vmax = behaviourTarget(rec, ls, ctx, dt, now)
		local arr = rec.arrive
		if arr then
			local u = (now - arr.t0) / arr.d
			if u >= 1 then
				rec.arrive = nil
			else
				target = bezier(arr.p0, arr.p1, arr.p2, smooth(u))
				vmax = 7
			end
		end
		-- curiosity: the owner stands on his plot above the glass
		local want = (rec.curiousOk and ctx.owner) and 1 or 0
		rec.cw = (rec.cw or 0) + (want - (rec.cw or 0)) * math.min(1, dt * (want > 0 and 0.7 or 1.1))
		if rec.cw > 0.002 and ctx.owner then
			local o = ctx.owner
			local hover = V3(sin(now * 0.8 + rec.seed) * 1.2, 0, cos(now * 0.6 + rec.seed) * 1.2)
			local up = V3(o.X, topFor(rec, ctx) - 0.1, o.Z) + hover
			if ctx.obsHi then
				-- (phase 23) the owner walks in the tunnel: over its roof above him, or (every other
				-- one) at its side wall beside him, from the wing it swims in
				local olo, ohi = ctx.obsLo, ctx.obsHi
				if rec.slot % 2 == 1 then
					up = V3(o.X + hover.X * 0.5, ohi.Y + rec.reachY + 0.2, o.Z + hover.Z)
				else
					local right = rec.p.X >= (olo.X + ohi.X) * 0.5
					local x = right and (ohi.X + rec.halfWid + rec.swing + 0.8) or (olo.X - rec.halfWid - rec.swing - 0.8)
					up = V3(x, math.max(ctx.lo.Y + rec.reachY, o.Y + 0.5), o.Z + hover.Z)
				end
			end
			target = target:Lerp(up, smooth(rec.cw))
		end
		rec.target = target
		rec.vmax = vmax
	end
	-- 2. give way: the smaller one moves more; while one arrives every smaller one moves aside
	for i = 1, n do
		list[i].pushNow = ZERO
		list[i].yield = false
	end
	for i = 1, n - 1 do
		local a = list[i]
		for j = i + 1, n do
			local b = list[j]
			if not (a.school ~= nil and a.school == b.school) then
				local d = a.p - b.p
				local dist = d.Magnitude
				local ra, rb = a.radius, b.radius
				local reach = ra + rb + 0.4
				local wa, wb
				if b.arrive and rb >= ra then
					-- b arrives: a (smaller) moves aside, quickly and by more
					reach = reach + 3
					wa, wb = 1.5, 0
					a.yield = a.yield or dist < reach
				elseif a.arrive and ra >= rb then
					reach = reach + 3
					wa, wb = 0, 1.5
					b.yield = b.yield or dist < reach
				else
					local ma, mb = ra * ra * ra, rb * rb * rb
					wa, wb = mb / (ma + mb), ma / (ma + mb)
				end
				if dist < reach then
					local dir = dist > 1e-3 and d / dist or V3(1, 0, 0)
					local push = (reach - dist)
					a.pushNow = a.pushNow + dir * push * wa
					b.pushNow = b.pushNow - dir * push * wb
				end
			end
		end
	end
	-- 3. swim: steer toward the target, turn the heading at a body's pace, bank into the turn, clamp
	for i = 1, n do
		local rec = list[i]
		rec.push = rec.push:Lerp(rec.pushNow, math.min(1, dt * (rec.yield and 8 or 3)))
		local target = rec.target + rec.push
		if rec.yield then
			rec.vmax = math.max(rec.vmax, 5.5) -- out of the newcomer's way
		end
		local tau = 0.6 + 0.05 * rec.len
		local want = (target - rec.p) / tau
		local m = want.Magnitude
		if m > rec.vmax then
			want = want * (rec.vmax / m)
		end
		rec.v = rec.v + (want - rec.v) * (1 - exp(-dt * 3.2 / (1 + 0.06 * rec.len)))
		local p = rec.p + rec.v * dt
		-- heading: along the motion, the pitch held small, turning at most `turn` rad/s
		local dir = rec.v
		local speed = dir.Magnitude
		local h = rec.h
		if speed > 0.05 then
			local flat = sqrt(dir.X * dir.X + dir.Z * dir.Z)
			local maxPitch = rec.maxPitch or pitchCap(rec)
			local pitch = clamp(math.atan2(dir.Y, math.max(flat, 1e-4)), -maxPitch, maxPitch)
			local fx, fz = 0, -1
			if flat > 1e-4 then
				fx, fz = dir.X / flat, dir.Z / flat
			else
				local hf = sqrt(h.X * h.X + h.Z * h.Z)
				if hf > 1e-4 then
					fx, fz = h.X / hf, h.Z / hf
				end
			end
			local wantH = V3(fx * cos(pitch), sin(pitch), fz * cos(pitch))
			local dot = clamp(h:Dot(wantH), -1, 1)
			local angle = math.acos(dot)
			local turn = 2.4 / (1 + 0.1 * rec.len) * dt
			local before = math.atan2(-h.X, -h.Z)
			if angle <= turn or angle < 1e-4 then
				h = wantH
			else
				local axis = h:Cross(wantH)
				if axis.Magnitude < 1e-5 then
					axis = V3(0, 1, 0)
				end
				h = (CFrame.fromAxisAngle(axis.Unit, turn) * h).Unit
			end
			-- bank into the turn (never more than the reach clamp allows: rec.bank)
			local after = math.atan2(-h.X, -h.Z)
			local yawRate = (after - before)
			if yawRate > math.pi then
				yawRate = yawRate - 2 * math.pi
			elseif yawRate < -math.pi then
				yawRate = yawRate + 2 * math.pi
			end
			yawRate = yawRate / math.max(dt, 1e-3)
			local rollWant = clamp(-yawRate * 0.6, -rec.bank, rec.bank)
			rec.roll = rec.roll + (rollWant - rec.roll) * math.min(1, dt * 2.5)
		end
		-- the pitch of the heading is never more than the body allows (a big body stays level)
		local maxPitch = rec.maxPitch or pitchCap(rec)
		if abs(h.Y) > sin(maxPitch) then
			local flat = sqrt(h.X * h.X + h.Z * h.Z)
			local fx, fz = 0, -1
			if flat > 1e-4 then
				fx, fz = h.X / flat, h.Z / flat
			end
			local s = (h.Y > 0) and maxPitch or -maxPitch
			h = V3(fx * cos(s), sin(s), fz * cos(s))
		end
		rec.h = h
		local clamped = TankLife.clamp(rec, p, h)
		if (clamped - p).Magnitude > 1e-4 then
			-- the wall stops the motion into it
			local into = clamped - p
			local u = into.Unit
			local vn = rec.v:Dot(u)
			if vn < 0 then
				rec.v = rec.v - u * vn
			end
		end
		rec.p = clamped
	end
end

----------------------------------------------------------------------------------------
-- the arrival's name pop (a BillboardGui above the glass, following the creature)
----------------------------------------------------------------------------------------
local FONT = nil
pcall(function()
	FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
end)

local function pops()
	local player = Players.LocalPlayer
	local gui = player and player:FindFirstChildOfClass("PlayerGui")
	return gui
end

-- rec = the arriving record; deckY = world Y of the glass; returns a pop record or nil
function TankLife.namePop(rec, deckY, parent)
	parent = parent or pops()
	local root = rec.fish and rec.fish.PrimaryPart
	if not parent or not root then
		return nil
	end
	local tier = clamp(math.floor(tonumber(rec.tier) or 1), 1, 6)
	local bb = Instance.new("BillboardGui")
	bb.Name = "OceanTankArrival"
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = TankLife.NAME_DISTANCE
	bb.Size = UDim2.fromOffset(340, 86)
	bb.ResetOnSpawn = false
	bb.Adornee = root
	bb.StudsOffsetWorldSpace = V3(0, math.max(1.5, deckY + 2.8 - root.Position.Y), 0)
	local frame = Instance.new("Frame")
	frame.Name = "Body"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = bb
	local scale = Instance.new("UIScale")
	scale.Scale = 0.3
	scale.Parent = frame
	local function label(name, text, y, h, color, stroke)
		local t = Instance.new("TextLabel")
		t.Name = name
		t.BackgroundTransparency = 1
		t.Position = UDim2.fromScale(0, y)
		t.Size = UDim2.fromScale(1, h)
		t.Text = text
		t.TextScaled = true
		t.TextColor3 = color
		if FONT then
			t.FontFace = FONT
		else
			t.Font = Enum.Font.FredokaOne
		end
		local s = Instance.new("UIStroke")
		s.Thickness = stroke
		s.Color = Color3.fromRGB(8, 8, 26)
		s.Parent = t
		t.Parent = frame
		return t, s
	end
	local tint = Color3.fromHex(TIER_HEX[tier])
	local top, topStroke = label("Tag", "NEW IN THE AQUARIUM", 0, 0.3, Color3.fromRGB(255, 240, 160), 2)
	local name, nameStroke = label("CreatureName", string.upper(tostring(rec.name or "?")), 0.3, 0.7, tint, 3.5)
	bb.Parent = parent
	return { gui = bb, scale = scale, labels = { top, name }, strokes = { topStroke, nameStroke }, t0 = nil, rec = rec, deckY = deckY }
end

-- advance a pop: false when it is finished (and destroyed)
function TankLife.stepPop(pop, now)
	local gui = pop.gui
	if not gui or not gui.Parent then
		return false
	end
	pop.t0 = pop.t0 or now
	local t = now - pop.t0
	local total = TankLife.NAME_TIME
	if t >= total or not (pop.rec.fish and pop.rec.fish.Parent) then
		gui:Destroy()
		return false
	end
	local root = pop.rec.fish.PrimaryPart
	if root then
		gui.StudsOffsetWorldSpace = V3(0, math.max(1.5, pop.deckY + 2.8 - root.Position.Y), 0)
	end
	local s
	if t < 0.22 then
		s = 0.3 + 0.85 * (t / 0.22)
	elseif t < 0.4 then
		s = 1.15 - 0.15 * ((t - 0.22) / 0.18)
	else
		s = 1
	end
	pop.scale.Scale = s
	local fade = smooth((t - (total - 0.6)) / 0.6)
	for _, l in ipairs(pop.labels) do
		l.TextTransparency = fade
	end
	for _, st in ipairs(pop.strokes) do
		st.Transparency = fade
	end
	return true
end

return TankLife
