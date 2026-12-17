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

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))
local MyLot = require(script.Parent:WaitForChild("MyLot"))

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
}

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

local function exhibitsFolder(k)
	local pier = MyLot.pierOf(k)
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
	local tank = L.tank
	if not tank or typeof(tank.center) ~= "Vector3" or typeof(tank.size) ~= "Vector3" then
		return nil, nil
	end
	local c = world(k, tank.center)
	local h = tank.size * 0.5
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
	return rec
end

local function scanLot(k)
	local folder = exhibitsFolder(k)
	local fishOf = lotState(k).fish
	local seen = {}
	if folder then
		for _, exhibit in ipairs(folder:GetChildren()) do
			local slot = tonumber(string.match(exhibit.Name, "^Exhibit(%d+)$"))
			local fish = slot and exhibit:FindFirstChild("Fish")
			if fish and fish:IsA("Model") and fish.PrimaryPart then
				seen[slot] = true
				local rec = fishOf[slot]
				if not rec or rec.fish ~= fish then
					fishOf[slot] = newRecord(k, slot, fish, rec)
				end
			end
		end
	end
	for slot in pairs(fishOf) do
		if not seen[slot] then
			fishOf[slot] = nil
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
		state.scanIn = SCAN_EVERY
		scan()
	end
	state.frame = state.frame + 1
	local camera = Workspace.CurrentCamera
	local eye = camera and camera.CFrame.Position
	local mine = MyLot.now()
	local now = os.clock()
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
				stepLot(ls.fish, lotDt, now)
			end
		end
	end
end

stepLot = function(fishOf, dt, now)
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
		end
	end
end

local function onRender(dt)
	local ok, err = pcall(step, dt)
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
	table.clear(state.lots)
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
		return { size = rec.sizeName or "Standard", mutation = rec.mutation or "Natural", length = rec.len }
	end
	return nil
end

function TankSwim.popPosition(slot)
	local pos = TankSwim.position(slot)
	if not pos then
		pos = roamOf(MyLot.now(), tonumber(slot) or 1)
	end
	local floorY = world(MyLot.now(), Vector3.new(0, L.deckTopY or 0.5, 0)).Y
	return Vector3.new(pos.X, floorY + 0.8, pos.Z)
end

-- (phase 20) offscreen checks: one frame of the swim of every tank, without a render step
TankSwim._step = step
TankSwim._state = state

return TankSwim
