--!nonstrict
-- LIFT THE OCEAN! / TankSwim (client). Swims the creatures of the aquariums, the big tank under
-- the glass floor of every plot: Workspace.Ocean.Piers.Pier<k>.Exhibits.Exhibit<slot>.Fish (built
-- by PierBuilder.setExhibit, replicated). Every slot has its own territory, Config.tankRoam(slot)
-- moved to its lot: { center, half (how far the creature's middle may roam), speed (studs per second) }.
--
-- Phase 18 (four plots): ALL FOUR tanks swim, the local player's own and the three around it
-- (another player's creatures, or the stand-in neighbour of a vacant lot: the server draws both
-- through the same setExhibit). The API below speaks about the LOCAL PLAYER'S OWN tank only.
-- The own tank is posed every frame, exactly as before. Another lot's tank is posed every frame
-- while the camera is within NEAR_OTHER studs of its middle, else every second frame (the lots take
-- turns), and not at all beyond CULL_DISTANCE: the motion is the same, only its frame rate drops.
--
--   TankSwim.start()             idempotent. One render-step callback; safe before the pier exists.
--   TankSwim.stop()
--   TankSwim.position(slot)      where that slot's creature is right now (Vector3), or nil
--   TankSwim.popPosition(slot)   a point just above the glass floor over that creature (for the
--                                "+$" pops); over the slot's home when the slot has no creature
--
-- Motion: each creature laps a lazy, slowly breathing oval inside its territory, nose along its
-- path, banking into the turn, rising and sinking a little. Large creatures swim slower and
-- bank less. A creature that has just been delivered eases from where it is onto its lap.
--
-- Phase 7 (sizes and mutations): the server builds the creature at its size and in its mutation
-- (PierBuilder.setExhibit(slot, speciesId, { size, mutation })); its model carries the attributes
-- SizeName / Mutation / Extent. Nothing is needed from the Snapshot here. A creature above
-- Standard size swims bigger: its territory's middle moves up or down so its whole body stays
-- between the bed and the surface (FishFactory.tankCenter), and its lap is held off the tank's
-- glass walls by its own half-length / half-width. The mutation dress animates inside
-- FishFactory.pose (nothing runs while the tank is culled).
--   TankSwim.info(slot)          { size, mutation, length } of that slot's creature, or nil
--
-- Phase 20 (natural sizes, decision 4): the server builds every resident at its share of ONE habitat
-- scale for the tank (FishFactory.tankPlan), so a creature can now be up to ~21 long / ~9.7 tall.
-- EVERY creature (not only those above Standard) has its territory's middle moved so its body stays
-- between the bed and the surface, and its lap held off the glass walls, the bed and the surface
-- by its own reach (along its heading, across it, its bank and its sway). A long creature flicks
-- less. A new model (a rig) is posed in mode "aquarium" (CreatureMotion). A creature that the
-- server rebuilt at a new scale picks up its lap from where the old one was.
--
-- Phase 22 (the living aquarium): the creatures' BEHAVIOURS come from the module TankLife (a sibling
-- ModuleScript; without it every creature laps its territory exactly as before): schools of small
-- fish, long bodies weaving between the tank's structures, giants cruising under the whole plot,
-- the FEATURED animal (exhibit attribute Featured = true, set by the server) lapping right under the
-- middle of the glass, curious species drifting up under the lot owner's feet while he stands on his
-- plot, and the ARRIVAL of a new copy (exhibit attribute Arrival = server time, PierBuilder): it swims
-- in from under the hatch, smaller fish move aside and its name pops above the glass for everybody
-- near that plot. Still ONE render step for all four tanks, the same distance throttle, the same
-- reach clamp (TankLife.clamp: the phase-20 rules along the real heading), never a resize.
--   TankSwim.behaviour(slot)     the own tank's slot: { kind, featured, curious, arriving } or nil

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))
local MyLot = require(script.Parent:WaitForChild("MyLot"))
local Players = game:GetService("Players")

-- (phase 22) the behaviours; optional: without the module the old laps run unchanged
local TankLife = nil
do
	local module = script.Parent:FindFirstChild("TankLife")
	if module then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" and type(result.stepLot) == "function" then
			TankLife = result
		else
			warn("[TankSwim] TankLife unavailable: " .. tostring(result))
		end
	end
end

-- Presentation only. A failed or delayed effects module cannot block swimming.
local art, motion
task.defer(function()
	local rig = script.Parent:FindFirstChild("CameraRig")
	if rig then
		local ok, value = pcall(require, rig)
		if ok and type(value) == "table" then motion = value end
	end
	local package = ReplicatedStorage:WaitForChild("Tidebound", 20)
	local shared = package and package:WaitForChild("Shared", 10)
	local mod = shared and shared:WaitForChild("Art", 10)
	if mod then
		local ok, value = pcall(require, mod)
		if ok and type(value) == "table" and type(value.aura) == "function" then art = value end
	end
end)

local L = Config.layout -- lot 1's numbers; world(k, p) moves a point to lot k

local TankSwim = {}

local BIND_NAME = "OceanTankSwim"
local SCAN_EVERY = 0.5 -- seconds between looks at the Exhibits folder
local CULL_DISTANCE = 320 -- studs from the camera: beyond this nothing is posed (the dive stage)
local NEAR_OTHER = 70 -- another lot's tank: every frame inside this distance, every second frame beyond
local EASE_IN = 2.2 -- seconds a new arrival takes to join its lap
local FLICK_TIME = 0.5

local sin, cos = math.sin, math.cos

local state = {
	started = false,
	scanIn = 0,
	lots = {}, -- lot -> { fish = { slot -> record }, owed = seconds not yet swum (a skipped frame) }
	frame = 0,
	warnAt = 0,
	opts = { flick = 0 },
	pops = {}, -- (phase 22) arrival name pops on screen
	played = setmetatable({}, { __mode = "k" }), -- exhibit -> its arrival was shown
	test = nil, -- offscreen checks only: { pierOf(k), now(), serverNow(), eye, owner(k), popParent }
}

-- (phase 22) clocks and the world, through the offscreen-check seam when one is set
local function clock()
	local t = state.test
	return (t and t.now) and t.now() or os.clock()
end

local function serverNow()
	local t = state.test
	if t and t.serverNow then
		return t.serverNow()
	end
	local ok, value = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return ok and value or os.time()
end

local function lotState(k)
	local ls = state.lots[k]
	if not ls then
		ls = { fish = {}, owed = 0 }
		state.lots[k] = ls
	end
	return ls
end

-- the records of the local player's own tank
local function myFish()
	return lotState(MyLot.now()).fish
end

local function clamp01(x)
	return math.clamp(x, 0, 1)
end

local function smooth(t)
	t = clamp01(t)
	return t * t * (3 - 2 * t)
end

local function pierOf(k)
	local t = state.test
	if t and t.pierOf then
		return t.pierOf(k)
	end
	return MyLot.pierOf(k)
end

local function exhibitsFolder(k)
	local pier = pierOf(k)
	return pier and pier:FindFirstChild("Exhibits")
end

-- lot-local point -> world on lot k (lot 1 sits at Config.layout.origin, lot k at its offset)
local function world(k, p)
	local origin = L.origin
	if typeof(origin) == "CFrame" then
		p = origin:PointToWorldSpace(p)
	end
	return MyLot.pointOn(k, p)
end

local function roamOf(k, slot, extent)
	local roam = nil
	if type(Config.tankRoam) == "function" then
		local ok, result = pcall(Config.tankRoam, slot)
		if ok and type(result) == "table" and typeof(result.center) == "Vector3" then
			roam = result
		end
	end
	if not roam then
		local home = Vector3.new(0, -6, 30)
		if type(Config.tankHome) == "function" then
			local ok, result = pcall(Config.tankHome, slot)
			if ok and typeof(result) == "Vector3" then
				home = result
			end
		end
		roam = { center = home, half = Vector3.new(1.5, 0.3, 1.5), speed = 1.4 }
	end
	local half = typeof(roam.half) == "Vector3" and roam.half or Vector3.new(1.5, 0.3, 1.5)
	local center = roam.center
	if extent and type(FishFactory.tankCenter) == "function" then
		-- a tall creature: the middle of its territory moves so its body stays inside the water
		local ok, moved = pcall(FishFactory.tankCenter, center, extent.Y, extent.Z)
		if ok and typeof(moved) == "Vector3" then
			center = moved
		end
	end
	return world(k, center), half, tonumber(roam.speed) or 1.4
end

-- lot k's tank water volume in world axes (the lots are axis-aligned): lower and upper corner, or nil
local function tankBox(k)
	local glass = L.glass
	if type(glass) == "table" and type(glass.water) == "table" and typeof(glass.water.center) == "Vector3" then
		-- (phase 23) the glass room: all its water (the tunnel through it: obstacleBox)
		local c = world(k, glass.water.center)
		local h = glass.water.size * 0.5
		return c - h, c + h
	end
	local tank = L.tank
	if not tank or typeof(tank.center) ~= "Vector3" or typeof(tank.size) ~= "Vector3" then
		return nil, nil
	end
	local c = world(k, tank.center)
	local h = tank.size * 0.5
	return c - h, c + h
end

-- (phase 23) the glass room's dry tunnel on lot k (`which` = "tunnel": its outer glass, "walk": the
-- walkway inside), lower and upper corner; nil for the classic tank
local function glassBox(k, which)
	local glass = L.glass
	local b = type(glass) == "table" and glass[which]
	if type(b) ~= "table" or typeof(b.center) ~= "Vector3" or typeof(b.size) ~= "Vector3" then
		return nil, nil
	end
	local c = world(k, b.center)
	local h = b.size * 0.5
	return c - h, c + h
end

-- point of a record's lap at lap angle `a` (lot axes; the tank is axis-aligned)
local function lapPoint(rec, a)
	local h = rec.half
	local s = rec.seed
	local breatheX = 0.72 + 0.28 * sin(a * 0.37 + s)
	local breatheZ = 0.78 + 0.22 * sin(a * 0.53 + s * 2.3)
	return rec.center + Vector3.new(
		h.X * sin(a) * breatheX,
		h.Y * sin(a * 0.61 + s * 3.1),
		h.Z * cos(a) * breatheZ
	)
end

-- FishFactory moves individual parts, and jointed rigs have their own pose cache.
-- Keep the effects in a local sibling model so its geometry never alters either
-- that cache or the tank's habitat scale. The aura art faces -X and residents -Z.
local ALIGN = CFrame.Angles(0, -math.pi / 2, 0)
local function releaseAura(rec)
	local fx = rec and rec.fx
	if not fx then return end
	rec.fx = nil
	if fx.stop then pcall(fx.stop) end
	fx.model:Destroy()
end

local function mountAura(rec, reduced)
	local model = Instance.new("Model")
	model.Name = "EvolutionFX"
	local root = Instance.new("Part")
	root.Name = "Frame"
	root.Anchored, root.Transparency, root.CastShadow = true, 1, false
	root.CanCollide, root.CanTouch, root.CanQuery = false, false, false
	local e = rec.extent
	local longest = math.max(e.X, e.Y, e.Z, 0.1)
	-- Compact the decoration on enormous fish and leave glass clearance.
	local room = rec.hi and rec.lo and rec.hi - rec.lo
	local limit = room and math.min(room.Y * 0.52, room.X * 0.48, room.Z * 0.48) or longest
	local scale = math.min(1, limit / longest)
	root.Size = Vector3.new(e.Z, e.Y, e.X) * scale
	root.CFrame = rec.fish.PrimaryPart.CFrame * ALIGN
	root.Parent = model
	model.PrimaryPart = root
	local ok, stop, draw = pcall(art.aura, model, rec.evolution, reduced, true)
	if not ok or type(stop) ~= "function" then
		model:Destroy()
		rec.fxFailed = true
		warn("[TankSwim] evolution effect unavailable", stop)
		return
	end
	local reach = longest * scale
	local high = root.Size.Y * 0.5
	if rec.evolution == 2 then high = 0.58 * reach
	elseif rec.evolution == 3 then high = high * 0.88 + 0.55 * reach
	elseif rec.evolution == 4 then high += 0.33 * reach
	else high += 0.16 * reach end
	rec.fx = { model = model, root = root, stop = stop, draw = draw,
		high = math.min(high + 0.08 * reach, room and room.Y * 0.49 or math.huge),
		reduced = reduced, last = -math.huge }
	model.Parent = rec.exhibit
end

local function poseAura(rec, cf, now)
	local fx = rec.fx
	if not fx or not fx.model.Parent or not fx.root.Parent then return end
	if now - fx.last < 1 / 30 then return end
	fx.last = now
	local frame = cf * ALIGN
	if rec.hi and rec.lo then
		local y = frame.Position.Y
		local limit = math.clamp(y, rec.lo.Y + fx.high, rec.hi.Y - fx.high)
		frame += Vector3.new(0, limit - y, 0)
	end
	if fx.draw then
		fx.root.CFrame = frame
		fx.draw(fx.reduced and 0 or now + rec.seed)
	else
		-- Compatibility with the original kit's self-animated aura.
		fx.model:PivotTo(frame)
	end
end

local function newRecord(k, slot, fish, old)
	local len = 2
	if type(FishFactory.lengthOf) == "function" then
		local ok, value = pcall(FishFactory.lengthOf, fish)
		if ok and type(value) == "number" and value > 0 then
			len = value
		end
	end
	-- phase 7: a creature above Standard size keeps its whole body inside the tank (phase 20: every one)
	local sizeName = fish:GetAttribute("SizeName")
	local grown = type(sizeName) == "string" and sizeName ~= "Standard"
	local extent = nil
	if type(FishFactory.extentOf) == "function" then
		local ok, value = pcall(FishFactory.extentOf, fish)
		if ok and typeof(value) == "Vector3" then
			extent = value
		end
	end
	local center, half, speed = roamOf(k, slot, extent)
	local lo, hi = nil, nil
	if extent then
		lo, hi = tankBox(k)
	end
	-- (phase 20) a mutation's dress reaches past the body (Celestial stars orbit it): the lap keeps
	-- body and dress inside the water, and a dress too big for the tank is drawn smaller
	local dressScale, reach = 1, nil
	if extent and type(FishFactory.tankReach) == "function" then
		local okR, k2, half = pcall(FishFactory.tankReach, fish)
		if okR and type(k2) == "number" and typeof(half) == "Vector3" then
			dressScale, reach = k2, half
		end
	end
	local big = clamp01((len - 3.5) / 5) -- 0 small .. 1 the largest
	local root = fish.PrimaryPart
	-- (phase 20) the sway a body has beyond its rest box: FishFactory.pose turns it about a point 0.16
	-- of its length ahead of its middle, by up to 0.11 rad of tail beat plus 0.42 rad of flick (a
	-- long body flicks less); a rig (CreatureMotion: measured <= 0.09 L across, 0.13 L up in "aquarium") gets 0.12 L / 0.15 L
	local flickAmp = math.clamp(8 / math.max(len, 1e-3), 0, 1)
	local rig = fish:GetAttribute("Rig") == true
	-- a corner of the body (or its dress) furthest from the turning point swings the most
	local across = reach and reach.X or (extent and extent.X * 0.5) or 0
	local swing = math.sqrt(across * across + (0.66 * len) ^ 2) * math.sin(0.11 + 0.42 * flickAmp) + (rig and 0.12 * len or 0)
	local bank = 0.2 - 0.1 * big
	local from = root and root.CFrame or CFrame.new(center)
	local t0 = os.clock()
	if old and old.fish ~= fish and old.pos then
		-- rebuilt by the server at a new habitat scale: it eases on from where the old body was
		from = CFrame.lookAt(old.pos, old.pos + (old.head or Vector3.new(0, 0, -1)))
	end
	local rec = {
		slot = slot,
		fish = fish,
		center = center,
		half = half,
		len = len,
		seed = slot * 1.7 + (k - 1) * 0.37, -- (phase 18) the four tanks do not lap in step (lot 1 as before)
		dir = (slot % 2 == 0) and -1 or 1, -- neighbours lap in opposite directions
		-- studs per second along the lap, turned into lap angle per second
		rate = speed * (1 - 0.6 * big) / math.max(1, (half.X + half.Z) * 0.5),
		bank = bank,
		a = (old and old.a) or (slot * 2.4 + (k - 1) * 1.1),
		t0 = t0,
		from = from,
		pos = center,
		flickAmp = flickAmp,
		swing = swing,
		rig = rig,
		flickAt = os.clock() + 4 + (slot * 1.3) % 5,
		sizeName = grown and sizeName or nil,
		mutation = fish:GetAttribute("Mutation"),
		-- wall clearance (only for a creature above Standard size)
		lo = lo,
		hi = hi,
		halfLen = reach and reach.Z or extent and extent.Z * 0.5 or 0,
		halfWid = reach and reach.X or extent and extent.X * 0.5 or 0,
		dressScale = dressScale,
		-- (phase 20) how far the body reaches above / below its middle: half its height, its bank (and
		-- a flick's roll) turning half its width upright, a nose-up of 0.08 rad, the bob, a margin
		reachY = extent and (math.max(extent.Y * 0.5 + extent.X * 0.5 * math.sin(bank + 0.17) + extent.Z * 0.5 * 0.08, reach and (reach.Y + reach.X * math.sin(bank + 0.17)) or 0) + 0.02 * len + 0.3 + (rig and 0.15 * len or 0)) or 0,
	}
	-- (phase 22) what TankLife needs: who it is, how big it is, where it is
	local exhibit = fish.Parent
	local speciesId = exhibit and exhibit:GetAttribute("SpeciesId")
	local name = exhibit and exhibit:GetAttribute("Name")
	if type(name) ~= "string" or name == "" then
		name = string.gsub(string.gsub(tostring(speciesId or "?"), "^%d+%-", ""), "[-_]", " ")
	end
	local family = fish:GetAttribute("Family")
	rec.exhibit = exhibit
	rec.k = k
	rec.obsLo, rec.obsHi = glassBox(k, "tunnel") -- (phase 23) nil for the classic tank
	rec.name = name
	rec.family = type(family) == "string" and family or nil
	rec.tier = exhibit and tonumber(exhibit:GetAttribute("Tier")) or 1
	rec.extent = extent or Vector3.new(len * 0.62, len * 0.62, len)
	rec.big = big
	rec.radius = 0.9 * math.max(rec.halfLen, rec.halfWid, rec.extent.Y * 0.5, 0.4)
	rec.featured = exhibit ~= nil and exhibit:GetAttribute("Featured") == true
	if type(FishFactory.visualLength) == "function" and exhibit then
		-- its natural visual length (a giant by nature cruises even when the tank shows it smaller)
		local okN, natural = pcall(FishFactory.visualLength, speciesId, exhibit:GetAttribute("SizeName"), rec.tier)
		rec.natural = okN and tonumber(natural) or nil
	end
	rec.curious = TankLife ~= nil and TankLife.isCurious(name .. " " .. tostring(speciesId), rec.family) or false
	if old and old.p then
		-- the same slot drawn again (a new habitat scale, a redraw): it carries on from where it was
		rec.p, rec.v, rec.h, rec.roll = old.p, old.v, old.h, old.roll
		rec.push, rec.cw, rec.arrive = old.push, old.cw, old.arrive
		rec.wu, rec.ca, rec.fa = old.wu, old.ca, old.fa
	else
		local cf = root and root.CFrame or CFrame.new(center)
		local look = cf.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		rec.p = cf.Position
		rec.v = Vector3.zero
		rec.h = flat.Magnitude > 1e-3 and flat.Unit or Vector3.new(0, 0, -1)
		rec.roll = 0
		rec.push = Vector3.zero
		rec.cw = 0
	end
	rec.bornAt = os.clock()
	return rec
end

local ctxOf -- (phase 22) a lot's frame for TankLife (below)
local startArrival

local function scanLot(k)
	local folder = exhibitsFolder(k)
	local camera = Workspace.CurrentCamera
	local eye = (state.test and state.test.eye) or (camera and camera.CFrame.Position)
	local reduced = motion and motion.reducedMotion == true or false
	local ls = lotState(k)
	local fishOf = ls.fish
	local seen = {}
	local changed = false
	if folder then
		for _, exhibit in ipairs(folder:GetChildren()) do
			local slot = tonumber(string.match(exhibit.Name, "^Exhibit(%d+)$"))
			local fish = slot and exhibit:FindFirstChild("Fish")
			if fish and fish:IsA("Model") and fish.PrimaryPart then
				seen[slot] = true
				local rec = fishOf[slot]
				local evolution = tonumber(exhibit:GetAttribute("Evolution")) or 0
				if evolution % 1 ~= 0 or evolution < 0 or evolution > 4 then evolution = 0 end
				if not rec or rec.fish ~= fish or rec.evolution ~= evolution then
					releaseAura(rec)
					rec = newRecord(k, slot, fish, rec)
					rec.evolution = evolution
					fishOf[slot] = rec
					changed = true
				else
					-- (phase 22) the featured animal changes without a rebuild (an attribute)
					local featured = exhibit:GetAttribute("Featured") == true
					if featured ~= rec.featured then
						rec.featured = featured
						changed = true
					end
				end
				if evolution > 0 and art and not rec.fxFailed then
					-- Distance hysteresis avoids repeatedly rebuilding one fish at the boundary.
					local near = not eye or (eye - rec.pos).Magnitude <= (rec.fx and 140 or 116)
					if rec.fx and (not near or not rec.fx.model.Parent or rec.fx.reduced ~= reduced) then
						releaseAura(rec)
					end
					if near and not rec.fx then mountAura(rec, reduced) end
				end
				-- (phase 22) a new copy just landed in this slot: its arrival (once per exhibit; the stamp
				-- may reach us a moment after the creature: a young one is looked at again soon)
				if TankLife and not state.played[exhibit] then
					local at = exhibit:GetAttribute("Arrival")
					if type(at) == "number" then
						state.played[exhibit] = true
						local age = serverNow() - at
						if age > -2 and age < TankLife.ARRIVE_FRESH then
							startArrival(k, ls, rec)
						end
					elseif os.clock() - rec.bornAt > 1.5 then
						state.played[exhibit] = true
					else
						state.quick = true
					end
				end
			end
		end
	end
	for slot in pairs(fishOf) do
		if not seen[slot] then
			releaseAura(fishOf[slot])
			fishOf[slot] = nil
			changed = true
		end
	end
	if changed then
		ls.planned = false -- TankLife groups the families again
		ls.list = nil
	end
	-- (phase 22) a creature added to this tank is looked at on the next frame (its arrival)
	if folder ~= ls.folder then
		if ls.added then
			ls.added:Disconnect()
			ls.added = nil
		end
		ls.folder = folder
		if folder and TankLife then
			ls.added = folder.ChildAdded:Connect(function()
				state.scanIn = 0
			end)
		end
	end
end

local function scan()
	for k = 1, MyLot.count do
		scanLot(k)
	end
end

local stepLot

local function step(dt)
	dt = math.clamp(tonumber(dt) or (1 / 60), 0, 0.1)
	state.scanIn = state.scanIn - dt
	if state.scanIn <= 0 then
		state.quick = false
		scan()
		state.scanIn = state.quick and 0.1 or SCAN_EVERY
	end
	state.frame = state.frame + 1
	local camera = Workspace.CurrentCamera
	local eye = camera and camera.CFrame.Position
	if state.test and state.test.eye then
		eye = state.test.eye
	end
	local mine = MyLot.now()
	local now = clock()
	for k = 1, MyLot.count do
		local ls = state.lots[k]
		if ls and next(ls.fish) ~= nil then
			local far = 0
			if eye then
				local tank = L.tank
				local middle = world(k, (tank and typeof(tank.center) == "Vector3") and tank.center or Vector3.new(0, 0, 30))
				far = (eye - middle).Magnitude
			end
			if far > CULL_DISTANCE then
				ls.owed = 0
			elseif k ~= mine and far > NEAR_OTHER and (state.frame + k) % 2 == 1 then
				-- another lot, not close: this frame is skipped, the next one swims both
				ls.owed = math.min(ls.owed + dt, 0.1)
			else
				local lotDt = dt + ls.owed
				ls.owed = 0
				stepLot(k, ls, lotDt, now)
			end
		end
	end
end

-- (phase 22) a lot through TankLife: every creature's p / h / roll, then the pose; a lot whose
-- behaviours failed once falls back to the laps below for good (warned once)
local function lifeLot(k, ls, dt, now)
	local ctx = ctxOf(k, ls, now)
	if not ctx then
		return false
	end
	local ok, err = pcall(TankLife.stepLot, ls, ctx, dt, now)
	if not ok then
		ls.legacy = true
		warn("[TankSwim] lot " .. k .. " behaviours stopped: " .. tostring(err))
		return false
	end
	local opts = state.opts
	for slot, rec in pairs(ls.fish) do
		local fish = rec.fish
		if fish.Parent then
			local p, h = rec.p, rec.h
			local cf = CFrame.lookAt(p, p + h) * CFrame.Angles(0, 0, rec.roll or 0)
			rec.pos = p
			rec.head = h
			local flick = 0
			if now >= rec.flickAt then
				local u = (now - rec.flickAt) / FLICK_TIME
				if u >= 1 then
					rec.flickAt = now + 6 + (slot * 2.7 + now) % 5
				else
					flick = sin(u * math.pi)
				end
			end
			opts.flick = flick * (rec.flickAmp or 1)
			opts.mode = "aquarium"
			opts.dressScale = rec.dressScale or 1
			FishFactory.pose(fish, cf, now + slot, opts)
			if rec.fx then poseAura(rec, cf, now) end
		end
	end
	return true
end

stepLot = function(k, ls, dt, now)
	if TankLife and not ls.legacy and lifeLot(k, ls, dt, now) then
		return
	end
	local fishOf = ls.fish
	local opts = state.opts
	for slot, rec in pairs(fishOf) do
		local fish = rec.fish
		if fish.Parent then
			rec.a = rec.a + rec.dir * rec.rate * dt
			local a = rec.a
			local pos = lapPoint(rec, a)
			local ahead = lapPoint(rec, a + rec.dir * 0.03)
			local vel = ahead - pos
			if vel.Magnitude < 1e-4 then
				vel = Vector3.new(1, 0, 0)
			end
			-- the climb is real but gentle: flatten the nose a little
			vel = Vector3.new(vel.X, vel.Y * 0.6, vel.Z)
			if rec.lo then
				-- a big body: its middle stays at least its own reach (along its heading and across
				-- it) away from the glass, so it glides along a wall instead of through it
				local flat = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
				local hx, hz = 1, 0
				if flat > 1e-5 then
					hx, hz = math.abs(vel.X) / flat, math.abs(vel.Z) / flat
				end
				local slack = 0.5 + rec.swing -- the body also sways as it swims (phase 20: its real swing)
				local ex = hx * rec.halfLen + hz * rec.halfWid + slack
				local ez = hz * rec.halfLen + hx * rec.halfWid + slack
				local lo, hi = rec.lo, rec.hi
				local x, z = pos.X, pos.Z
				if hi.X - lo.X > 2 * ex then
					x = math.clamp(x, lo.X + ex, hi.X - ex)
				else
					x = (lo.X + hi.X) * 0.5
				end
				if hi.Z - lo.Z > 2 * ez then
					z = math.clamp(z, lo.Z + ez, hi.Z - ez)
				else
					z = (lo.Z + hi.Z) * 0.5
				end
				-- (phase 20) and between the bed and the surface
				local y = pos.Y
				local ey = rec.reachY
				if hi.Y - lo.Y > 2 * ey then
					y = math.clamp(y, lo.Y + ey, hi.Y - ey)
				else
					y = (lo.Y + hi.Y) * 0.5
				end
				-- (phase 23) the glass room: over the dry tunnel, never into it
				local olo, ohi = rec.obsLo, rec.obsHi
				if olo and x > olo.X - ex and x < ohi.X + ex and z > olo.Z - ez and z < ohi.Z + ez and y < ohi.Y + ey then
					y = (ohi.Y + ey <= hi.Y - ey) and (ohi.Y + ey) or (ohi.Y + hi.Y) * 0.5
				end
				pos = Vector3.new(x, y, z)
			end
			local cf = CFrame.lookAt(pos, pos + vel)
				* CFrame.Angles(0, 0, rec.dir * rec.bank * (0.6 + 0.4 * sin(a * 0.9 + rec.seed)))

			local w = (now - rec.t0) / EASE_IN
			if w < 1 then
				cf = rec.from:Lerp(cf, smooth(w))
			end
			rec.pos = cf.Position
			rec.head = cf.LookVector

			local flick = 0
			if now >= rec.flickAt then
				local u = (now - rec.flickAt) / FLICK_TIME
				if u >= 1 then
					rec.flickAt = now + 6 + (slot * 2.7 + now) % 5
				else
					flick = sin(u * math.pi)
				end
			end
			opts.flick = flick * (rec.flickAmp or 1)
			opts.mode = "aquarium" -- (phase 20) a rig's CreatureMotion mode (the 72 ignore it)
			opts.dressScale = rec.dressScale or 1
			FishFactory.pose(fish, cf, now + slot, opts)
			if rec.fx then poseAura(rec, cf, now) end
		end
	end
end

----------------------------------------------------------------------------------------
-- (phase 22) a lot's frame for TankLife, the owner on his plot, arrivals and their name pops
----------------------------------------------------------------------------------------
local OWNER_EVERY = 0.2 -- seconds between looks at where the lot's owner stands

local function ownerOn(k, ctx)
	local t = state.test
	if t and t.owner then
		return t.owner(k)
	end
	local pier = ctx.pier
	local id = pier and pier:GetAttribute("OwnerUserId")
	if type(id) ~= "number" or id == 0 then
		return nil
	end
	local player = Players:GetPlayerByUserId(id)
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil
	end
	local p = root.Position
	if ctx.walkLo then
		-- (phase 23) the glass room: he stands in its tunnel, under the water
		local a, b = ctx.walkLo, ctx.walkHi
		if p.X >= a.X and p.X <= b.X and p.Z >= a.Z and p.Z <= b.Z and p.Y >= ctx.deckY - 1 and p.Y <= ctx.deckY + 9 then
			return p
		end
		return nil
	end
	local d = p - ctx.plotCenter
	-- standing on his own plot, above the glass (not under it, not flying high over it)
	if math.abs(d.X) <= ctx.plotHalf.X and math.abs(d.Z) <= ctx.plotHalf.Z and p.Y >= ctx.deckY - 1 and p.Y <= ctx.deckY + 9 then
		return p
	end
	return nil
end

ctxOf = function(k, ls, now)
	local pier = pierOf(k)
	if not pier then
		return nil
	end
	local ctx = ls.ctx
	if not ctx or ctx.pier ~= pier then
		local lo, hi = tankBox(k)
		if not lo then
			return nil
		end
		local tank = L.tank
		local offset = world(k, Vector3.zero)
		local hatch = (L.hatch and typeof(L.hatch.center) == "Vector3") and L.hatch.center or Vector3.new(0, 0.5, 41.25)
		local plot = L.plot or { center = tank.center, size = tank.size }
		ctx = {
			k = k,
			pier = pier,
			lo = lo,
			hi = hi,
			center = (lo + hi) * 0.5,
			room = hi - lo,
			offset = offset,
			localCenter = tank.center,
			hatch = world(k, hatch),
			deckY = world(k, Vector3.new(0, L.deckTopY or 0.5, 0)).Y,
			plotCenter = world(k, plot.center),
			plotHalf = plot.size * 0.5,
			marks = TankLife.landmarks(pier, offset),
			ownerAt = -1,
			-- (phase 23) the glass room's tunnel (nil for the classic tank)
			obsLo = (glassBox(k, "tunnel")),
			obsHi = select(2, glassBox(k, "tunnel")),
			walkLo = (glassBox(k, "walk")),
			walkHi = select(2, glassBox(k, "walk")),
			owner = nil,
		}
		ls.ctx = ctx
		ls.planned = false
	end
	if not ctx.marks and (now - (ctx.marksAt or -10) >= 2 or now < (ctx.marksAt or 0)) then
		-- the tank's structures had not all arrived yet (replication): look again, then plan again
		ctx.marksAt = now
		ctx.marks = TankLife.landmarks(pier, ctx.offset)
		if ctx.marks then
			ls.planned = false
		end
	end
	if now - ctx.ownerAt >= OWNER_EVERY or now < ctx.ownerAt then
		ctx.ownerAt = now
		local ok, p = pcall(ownerOn, k, ctx)
		ctx.owner = ok and p or nil
	end
	return ctx
end

-- a new copy landed in lot k's tank: it swims in from under the hatch, its name pops above the glass
startArrival = function(k, ls, rec)
	local now = clock()
	local ctx = ctxOf(k, ls, now)
	if not ctx then
		return
	end
	local ok, err = pcall(TankLife.startArrival, rec, ctx, now)
	if not ok then
		warn("[TankSwim] arrival: " .. tostring(err))
		return
	end
	-- the name: for everybody whose camera is near that plot
	local camera = Workspace.CurrentCamera
	local eye = (state.test and state.test.eye) or (camera and camera.CFrame.Position)
	if eye and (eye - ctx.center).Magnitude <= TankLife.NAME_DISTANCE then
		local okP, pop = pcall(TankLife.namePop, rec, ctx.deckY, state.test and state.test.popParent or nil)
		if okP and pop then
			table.insert(state.pops, pop)
		end
	end
end

local function stepPops()
	local pops = state.pops
	if #pops == 0 then
		return
	end
	local now = clock()
	for i = #pops, 1, -1 do
		local ok, alive = pcall(TankLife.stepPop, pops[i], now)
		if not ok or not alive then
			table.remove(pops, i)
		end
	end
end

local function onRender(dt)
	local ok, err = pcall(step, dt)
	if TankLife then
		pcall(stepPops)
	end
	if not ok then
		local now = os.clock()
		if now - state.warnAt > 5 then
			state.warnAt = now
			warn("[TankSwim] " .. tostring(err))
		end
	end
end

function TankSwim.start()
	if state.started then
		return
	end
	state.started = true
	state.scanIn = 0
	-- after the Controller's own render-step work, so a creature is posed once per frame by us
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Last.Value + 1, onRender)
end

function TankSwim.stop()
	if not state.started then
		return
	end
	state.started = false
	pcall(function()
		RunService:UnbindFromRenderStep(BIND_NAME)
	end)
	for _, ls in pairs(state.lots) do
		for _, rec in pairs(ls.fish) do releaseAura(rec) end
		if ls.added then
			ls.added:Disconnect()
		end
	end
	table.clear(state.lots)
	for _, pop in ipairs(state.pops) do
		pcall(function()
			pop.gui:Destroy()
		end)
	end
	table.clear(state.pops)
end

function TankSwim.position(slot)
	local rec = myFish()[tonumber(slot) or 0]
	if rec and rec.fish.Parent then
		return rec.pos
	end
	return nil
end

function TankSwim.info(slot)
	local rec = myFish()[tonumber(slot) or 0]
	if rec and rec.fish.Parent then
		return { size = rec.sizeName or "Standard", mutation = rec.mutation or "Natural", evolution = rec.evolution, length = rec.len }
	end
	return nil
end

function TankSwim.popPosition(slot)
	local pos = TankSwim.position(slot)
	if not pos then
		pos = roamOf(MyLot.now(), tonumber(slot) or 1)
	end
	if L.glass then
		return pos + Vector3.new(0, 2, 0) -- (phase 23) the glass room: just over the creature
	end
	local floorY = world(MyLot.now(), Vector3.new(0, L.deckTopY or 0.5, 0)).Y
	return Vector3.new(pos.X, floorY + 0.8, pos.Z)
end

-- (phase 22) the behaviour of a slot of the own tank (for the panel / checks)
function TankSwim.behaviour(slot)
	local rec = myFish()[tonumber(slot) or 0]
	if rec and rec.fish.Parent then
		return { kind = rec.kind or "roam", featured = rec.featured == true, curious = rec.curious == true, arriving = rec.arrive ~= nil }
	end
	return nil
end

-- (phase 20) offscreen checks: one frame of the swim of every tank, without a render step
TankSwim._step = step
TankSwim._state = state
TankSwim._life = TankLife
TankSwim._stepPops = stepPops
-- (phase 22) offscreen checks: the seam (pierOf, now, serverNow, eye, owner, popParent) or nil
function TankSwim._test(seam)
	state.test = seam
	for _, ls in pairs(state.lots) do
		for _, rec in pairs(ls.fish) do releaseAura(rec) end
		if ls.added then
			ls.added:Disconnect()
		end
	end
	table.clear(state.lots)
	state.scanIn = 0
end

return TankSwim
