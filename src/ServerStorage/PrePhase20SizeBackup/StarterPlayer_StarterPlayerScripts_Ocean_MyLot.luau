--!nonstrict
-- LIFT THE OCEAN! / MyLot (client). Phase 18: four real plots per server, one per player.
-- The ONE place where the client learns which lot is the local player's, and where a lot-1 number
-- of Config.layout becomes a world position on that lot. Built on ReplicatedStorage.Ocean.Lots
-- (lot k = lot 1 moved along X by Config.layout.lotOffsets[k]); nothing here knows an offset.
--
--   MyLot.now() -> k            the local player's lot RIGHT NOW, never yields: the player attribute
--                               "Lot" (set by the server before the first Snapshot), else the lot a
--                               Snapshot named (MyLot.adopt), else 1. Safe in render steps.
--   MyLot.known() -> bool       the server has told us the lot (attribute or snapshot)
--   MyLot.lot(timeout?) -> k    yields until the lot is known, at most `timeout` seconds (default
--                               MyLot.WAIT, counted from the moment this module loaded), then
--                               MyLot.now(). Never hangs: an old server without lots means lot 1.
--   MyLot.adopt(k)              the Controller passes snapshot.lot of every Snapshot (second source,
--                               same value). A Snapshot WITHOUT a lot (a server from before phase
--                               18) settles the question: nobody waits any longer, the lot is 1.
--   MyLot.count                 number of lots (Lots.count)
--   MyLot.pier() -> Model | nil       Workspace.Ocean.Piers.Pier<k> of MyLot.now(), never yields
--   MyLot.pierOf(k) -> Model | nil    any lot's pier, never yields
--   MyLot.waitPier(timeout?) -> Model | nil, k    yields until that pier exists (default 30 s)
--   MyLot.isMine(instance) -> bool    the instance is, or is inside, the local player's pier
--   MyLot.lotOf(instance) -> k | nil  the lot of a pier or of anything inside one (the pier's
--                               attribute Lot, else its name "Pier<k>")
--   MyLot.point(v3) / MyLot.cframe(cf)   a lot-1 world position / CFrame moved to my lot
--   MyLot.toLot1(v3)                    the inverse
--   MyLot.pointOn(k, v3)                the same for any lot (ambient life of the other tanks)
--   MyLot.layout                read-only view of Config.layout ON MY LOT: every POSITION entry
--                               (see POSITIONS below) is already moved to the local player's lot;
--                               sizes, radii, heights, Z lines and half-widths are the same on
--                               every lot and pass through untouched. NOTE the scalars that are an
--                               X distance from the lot's centre line (padX, barHalfSleeve): a
--                               world X built from them needs MyLot.point(Vector3.new(x, y, z)).
--   MyLot.layoutOf(k)           the same view for lot k (a plain table, cached)
--   MyLot.tankRoam(i) / tankHome(i) / bayCubeCenter(i, size)   Config's helpers on my lot
--   MyLot.tankRoamOn(k, i)      Config.tankRoam on lot k
--   MyLot._force(k | nil)       test seam (Studio Edit has no LocalPlayer): pretend to own lot k
--
-- What is NOT moved, on purpose: Config.layout.stageOrigin. The underwater dive stage is a
-- client-only set 420 studs under the map that the camera reaches by a cut (never by a move); it is
-- the same place for every player, whatever lot he owns.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local Lots = require(Ocean:WaitForChild("Lots"))

local MyLot = {}
MyLot.WAIT = 10 -- seconds a start-up may wait for the server to name the lot

local player = Players.LocalPlayer
local loadedAt = os.clock()
local adopted = nil
local settled = false -- a Snapshot came without a lot: this server has no lots, stop waiting
local forced = nil

-- Config.layout entries that are POSITIONS of lot 1 (moved with the lot)
local POSITIONS = {
	origin = true, -- CFrame
	deckCenter = true,
	spawn = true,
	feetMarker = true,
	cubeUp = true,
	tankDrop = true,
	training = true,
	plotSign = true,
	bays = "list", -- array of Vector3
	launchPad = { center = true },
	plot = { center = true },
	tank = { center = true },
	tankAbove = { center = true },
	hatch = { center = true },
	pullup = { barCenter = true, standPos = true, upgradePost = true },
	shop = { pos = true, counter = true },
}

local function valid(k)
	return Lots.valid(k)
end

function MyLot.now()
	if forced then
		return forced
	end
	local k = Lots.of(player)
	if k then
		return k
	end
	return adopted or 1
end

function MyLot.known()
	return forced ~= nil or Lots.of(player) ~= nil or adopted ~= nil or settled
end

function MyLot.adopt(k)
	if valid(k) then
		adopted = k
	elseif k == nil then
		settled = true
	end
end

function MyLot.lot(timeout)
	local deadline = loadedAt + (tonumber(timeout) or MyLot.WAIT)
	while not MyLot.known() and os.clock() < deadline do
		task.wait(0.05)
	end
	return MyLot.now()
end

MyLot.count = Lots.count

function MyLot.pier()
	return Lots.pier(MyLot.now())
end

function MyLot.pierOf(k)
	return Lots.pier(k)
end

function MyLot.waitPier(timeout)
	MyLot.lot()
	local deadline = os.clock() + (tonumber(timeout) or 30)
	local pier = MyLot.pier()
	while not pier and os.clock() < deadline do
		task.wait(0.05)
		pier = MyLot.pier()
	end
	return pier, MyLot.now()
end

-- the lot of a pier model or of anything inside one
function MyLot.lotOf(instance)
	if typeof(instance) ~= "Instance" then
		return nil
	end
	local k = Lots.ofInstance(instance)
	if k then
		return k
	end
	-- a pier without the Lot attribute (an older PierBuilder): its name says it
	local node = instance
	while node and node ~= game do
		local parent = node.Parent
		if parent and parent.Name == "Piers" then
			local n = tonumber(string.match(node.Name, "^Pier(%d+)$"))
			return valid(n) and n or nil
		end
		node = parent
	end
	return nil
end

function MyLot.isMine(instance)
	return MyLot.lotOf(instance) == MyLot.now()
end

function MyLot.point(position)
	return Lots.point(MyLot.now(), position)
end

function MyLot.cframe(cf)
	return Lots.cframe(MyLot.now(), cf)
end

function MyLot.toLot1(position)
	return Lots.toLot1(MyLot.now(), position)
end

function MyLot.pointOn(k, position)
	return Lots.point(k, position)
end

----------------------------------------------------------------------------------------
-- Config.layout on a lot
----------------------------------------------------------------------------------------
local views = {} -- [k] = table

local function moved(k, value)
	if typeof(value) == "Vector3" then
		return Lots.point(k, value)
	elseif typeof(value) == "CFrame" then
		return Lots.cframe(k, value)
	end
	return value
end

local function build(k)
	local src = Config.layout or {}
	local view = {}
	for key, value in pairs(src) do
		local rule = POSITIONS[key]
		if rule == true then
			view[key] = moved(k, value)
		elseif rule == "list" and type(value) == "table" then
			local list = {}
			for i, v in ipairs(value) do
				list[i] = moved(k, v)
			end
			view[key] = table.freeze(list)
		elseif type(rule) == "table" and type(value) == "table" then
			local sub = {}
			for name, v in pairs(value) do
				sub[name] = (rule[name] == true) and moved(k, v) or v
			end
			view[key] = table.freeze(sub)
		else
			view[key] = value
		end
	end
	return table.freeze(view)
end

function MyLot.layoutOf(k)
	if not valid(k) then
		k = 1
	end
	local view = views[k]
	if not view then
		view = build(k)
		views[k] = view
	end
	return view
end

MyLot.layout = setmetatable({}, {
	__index = function(_, key)
		return MyLot.layoutOf(MyLot.now())[key]
	end,
	__newindex = function()
		error("MyLot.layout is read-only", 2)
	end,
})

function MyLot.tankRoamOn(k, index)
	local roam = Config.tankRoam(index)
	local out = table.clone(roam)
	out.center = Lots.point(k, roam.center)
	return out
end

function MyLot.tankRoam(index)
	return MyLot.tankRoamOn(MyLot.now(), index)
end

function MyLot.tankHome(index)
	return MyLot.point(Config.tankHome(index))
end

function MyLot.bayCubeCenter(index, size)
	return MyLot.point(Config.bayCubeCenter(index, size))
end

function MyLot._force(k)
	forced = valid(k) and k or nil
end

return MyLot
