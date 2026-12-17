--!nonstrict
-- LIFT THE OCEAN! / TankSwim (client). Swims the creatures of lot 1's aquarium, the big tank
-- under the glass plot floor: Workspace.Ocean.Piers.Pier1.Exhibits.Exhibit<slot>.Fish (built by
-- PierBuilder.setExhibit, replicated). Every slot has its own territory, Config.tankRoam(slot):
-- { center, half (how far the creature's middle may roam), speed (studs per second) }.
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

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))

local L = Config.layout

local TankSwim = {}

local BIND_NAME = "OceanTankSwim"
local SCAN_EVERY = 0.5 -- seconds between looks at the Exhibits folder
local CULL_DISTANCE = 320 -- studs from the camera: beyond this nothing is posed (the dive stage)
local EASE_IN = 2.2 -- seconds a new arrival takes to join its lap
local FLICK_TIME = 0.5

local sin, cos = math.sin, math.cos

local state = {
	started = false,
	scanIn = 0,
	fish = {}, -- slot -> record
	warnAt = 0,
	opts = { flick = 0 },
}

local function clamp01(x)
	return math.clamp(x, 0, 1)
end

local function smooth(t)
	t = clamp01(t)
	return t * t * (3 - 2 * t)
end

local function exhibitsFolder()
	local ocean = Workspace:FindFirstChild("Ocean")
	local piers = ocean and ocean:FindFirstChild("Piers")
	local pier = piers and piers:FindFirstChild("Pier1")
	return pier and pier:FindFirstChild("Exhibits")
end

-- lot-local point -> world (lot 1 sits at Config.layout.origin)
local function world(p)
	local origin = L.origin
	if typeof(origin) == "CFrame" then
		return origin:PointToWorldSpace(p)
	end
	return p
end

local function roamOf(slot)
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
	return world(roam.center), half, tonumber(roam.speed) or 1.4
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

local function newRecord(slot, fish)
	local center, half, speed = roamOf(slot)
	local len = 2
	if type(FishFactory.lengthOf) == "function" then
		local ok, value = pcall(FishFactory.lengthOf, fish)
		if ok and type(value) == "number" and value > 0 then
			len = value
		end
	end
	local big = clamp01((len - 3.5) / 5) -- 0 small .. 1 the largest
	local root = fish.PrimaryPart
	local rec = {
		slot = slot,
		fish = fish,
		center = center,
		half = half,
		len = len,
		seed = slot * 1.7,
		dir = (slot % 2 == 0) and -1 or 1, -- neighbours lap in opposite directions
		-- studs per second along the lap, turned into lap angle per second
		rate = speed * (1 - 0.6 * big) / math.max(1, (half.X + half.Z) * 0.5),
		bank = 0.2 - 0.1 * big,
		a = slot * 2.4,
		t0 = os.clock(),
		from = root and root.CFrame or CFrame.new(center),
		pos = center,
		flickAt = os.clock() + 4 + (slot * 1.3) % 5,
	}
	return rec
end

local function scan()
	local folder = exhibitsFolder()
	local seen = {}
	if folder then
		for _, exhibit in ipairs(folder:GetChildren()) do
			local slot = tonumber(string.match(exhibit.Name, "^Exhibit(%d+)$"))
			local fish = slot and exhibit:FindFirstChild("Fish")
			if fish and fish:IsA("Model") and fish.PrimaryPart then
				seen[slot] = true
				local rec = state.fish[slot]
				if not rec or rec.fish ~= fish then
					state.fish[slot] = newRecord(slot, fish)
				end
			end
		end
	end
	for slot in pairs(state.fish) do
		if not seen[slot] then
			state.fish[slot] = nil
		end
	end
end

local function step(dt)
	dt = math.clamp(tonumber(dt) or (1 / 60), 0, 0.1)
	state.scanIn = state.scanIn - dt
	if state.scanIn <= 0 then
		state.scanIn = SCAN_EVERY
		scan()
	end
	if next(state.fish) == nil then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera then
		local tank = L.tank
		local middle = (tank and typeof(tank.center) == "Vector3") and world(tank.center) or Vector3.new(0, 0, 30)
		if (camera.CFrame.Position - middle).Magnitude > CULL_DISTANCE then
			return
		end
	end

	local now = os.clock()
	local opts = state.opts
	for slot, rec in pairs(state.fish) do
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
			local cf = CFrame.lookAt(pos, pos + vel)
				* CFrame.Angles(0, 0, rec.dir * rec.bank * (0.6 + 0.4 * sin(a * 0.9 + rec.seed)))

			local w = (now - rec.t0) / EASE_IN
			if w < 1 then
				cf = rec.from:Lerp(cf, smooth(w))
			end
			rec.pos = cf.Position

			local flick = 0
			if now >= rec.flickAt then
				local u = (now - rec.flickAt) / FLICK_TIME
				if u >= 1 then
					rec.flickAt = now + 6 + (slot * 2.7 + now) % 5
				else
					flick = sin(u * math.pi)
				end
			end
			opts.flick = flick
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
	table.clear(state.fish)
end

function TankSwim.position(slot)
	local rec = state.fish[tonumber(slot) or 0]
	if rec and rec.fish.Parent then
		return rec.pos
	end
	return nil
end

function TankSwim.popPosition(slot)
	local pos = TankSwim.position(slot)
	if not pos then
		pos = roamOf(tonumber(slot) or 1)
	end
	local floorY = world(Vector3.new(0, L.deckTopY or 0.5, 0)).Y
	return Vector3.new(pos.X, floorY + 0.8, pos.Z)
end

return TankSwim
