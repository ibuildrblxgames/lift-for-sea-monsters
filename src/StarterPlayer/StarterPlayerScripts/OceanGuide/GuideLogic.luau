--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanGuide.GuideLogic (client, pure: no instances, no services).
-- Phase 22: the ground guide for new players. Decides WHICH step of the guide a player is on from
-- the server's Snapshot alone (plus a few client events), so it needs no server change and a
-- returning player with progress never sees it.
--
--   Logic.newState() -> state            one per session (the guide's memory: kept for the session)
--   Logic.read(snapshot) -> facts        what the snapshot says (pure; never errors on odd input)
--   Logic.observe(state, snapshot)       feed every Snapshot (the first one decides "returning player")
--   Logic.event(state, kind)             "result" (a catch arrived) | "rep" (a pull-up rep was done)
--                                        | "purchase" (a bait or a bar was bought)
--   Logic.step(state) -> 0 | 1 | 2 | 3   0 = nothing to show (finished, or waiting for data)
--   Logic.targets(state, afford) -> { "bar" } | { "gym" } | { "bait"?, "upgrade"? } | {}
--                                        afford(priceDigits) -> bool: the LIVE wallet covers it
--
-- Step rules
--   1  no catch yet (log empty, tank empty, nothing pending, no Result this session) -> the slam bar
--   2  has a catch, has not trained (Strength 0, gym level 1, gym xp 0, no rep this session) -> PadGym
--   3  caught + trained, nothing bought yet (no bait owned, pull-up bar 1, no Aurora / Cosmic rank):
--      the bait stall when the wallet covers the cheapest unlocked, unowned bait (only when the shop
--      may sell to this player: baitShop.eligible ~= false), the pull-up UPGRADE when it covers the
--      next bar (gym.next.price). Nothing while neither is affordable (the step waits).
--   finished  the first purchase (snapshot or event), or a RETURNING player: the FIRST snapshot of the
--      session already shows a purchase, at least EXPERIENCED_CATCHES catches in the log, or a gym
--      level of at least EXPERIENCED_GYM_LEVEL. Kept for the whole session (state.finished).

local Logic = {}

Logic.EXPERIENCED_CATCHES = 6
Logic.EXPERIENCED_GYM_LEVEL = 4

local function isDigits(s)
	return type(s) == "string" and #s > 0 and #s < 200 and string.match(s, "^%d+$") ~= nil
end

-- a price / wallet as a canonical digit string (numbers from an old server accepted), or nil
local function digits(v)
	if type(v) == "number" and v == v and v >= 0 and v < 2 ^ 53 then
		return string.format("%d", math.floor(v))
	end
	if isDigits(v) then
		local s = string.gsub(v, "^0+", "")
		return s == "" and "0" or s
	end
	return nil
end
Logic.digits = digits

-- compare two digit strings: -1, 0, 1
local function cmp(a, b)
	if #a ~= #b then
		return #a < #b and -1 or 1
	end
	if a == b then
		return 0
	end
	return a < b and -1 or 1
end
Logic.compare = cmp

local function num(v)
	return (type(v) == "number" and v == v) and v or nil
end

function Logic.read(snap)
	local f = {
		ok = type(snap) == "table",
		catches = 0,
		caught = false,
		pending = false,
		busy = false,
		trained = false,
		bought = false,
		gymLevel = 1,
		coins = nil,
		milli = 0,
		rate = "0",
		baitPrice = nil,
		baitId = nil,
		barPrice = nil,
	}
	if not f.ok then
		return f
	end

	-- catches: the log (species -> times caught), the tank, a pending catch, the first dock
	if type(snap.log) == "table" then
		for _, count in pairs(snap.log) do
			local n = num(count)
			if n and n > 0 then
				f.catches += n
			end
		end
	end
	local inTank = false
	if type(snap.slots) == "table" then
		for _, slot in pairs(snap.slots) do
			if type(slot) == "table" then
				inTank = true
				break
			end
		end
	end
	f.pending = snap.pending ~= nil and snap.pending ~= false
	f.caught = f.catches > 0 or inTank or f.pending or snap.firstDockDone == true
	f.busy = type(snap.state) == "string" and snap.state ~= "Idle" and snap.state ~= ""

	-- training: Strength only comes from pull-ups; the gym level / xp / rep carry
	local gym = type(snap.gym) == "table" and snap.gym or {}
	local strength = num(snap.strength) or 0
	f.gymLevel = num(gym.level) or 1
	f.trained = strength > 0
		or f.gymLevel > 1
		or (num(gym.xp) or 0) > 0
		or (num(gym.carryS) or 0) > 0
		or (num(gym.carryX) or 0) > 0

	-- purchases: a bait owned, a pull-up bar above the free one, the Aurora Pearl, a Cosmic rank
	local bait = type(snap.bait) == "table" and snap.bait or {}
	if type(bait.owned) == "table" then
		for _, owned in pairs(bait.owned) do
			if owned == true then
				f.bought = true
				break
			end
		end
	end
	local barId = num(gym.barId) or (type(snap.station) == "table" and num(snap.station.level)) or 1
	if barId > 1 then
		f.bought = true
	end
	if type(snap.aurora) == "table" and snap.aurora.owned == true then
		f.bought = true
	end
	if type(snap.cosmic) == "table" and (num(snap.cosmic.stage) or 0) > 0 then
		f.bought = true
	end

	-- the wallet (live balance = Cash.settle(coins, rate, ms since the snapshot, milli))
	f.coins = digits(snap.coins)
	f.milli = num(snap.milli) or 0
	f.rate = digits(snap.rate) or "0"

	-- the cheapest bait the shop would sell now: unlocked, not owned (only if the shop may sell)
	local shop = type(snap.baitShop) == "table" and snap.baitShop or nil
	if shop and shop.eligible ~= false and type(shop.items) == "table" then
		for _, item in ipairs(shop.items) do
			if type(item) == "table" and item.owned ~= true and item.unlocked == true then
				local price = digits(item.price)
				if price and (f.baitPrice == nil or cmp(price, f.baitPrice) < 0) then
					f.baitPrice = price
					f.baitId = item.id
				end
			end
		end
	end

	-- the next pull-up bar (snapshot.gym.next, else the old name nextStation)
	local nextBar = type(gym.next) == "table" and gym.next or (type(snap.nextStation) == "table" and snap.nextStation or nil)
	if nextBar then
		f.barPrice = digits(nextBar.price)
	end
	return f
end

function Logic.newState()
	return {
		started = false, -- a snapshot has been seen
		finished = false, -- the guide is over for this session
		why = nil, -- "returning" | "bought"
		caught = false,
		trained = false,
		bought = false,
		facts = nil, -- the last Logic.read
	}
end

function Logic.observe(state, snap)
	local f = Logic.read(snap)
	if not f.ok then
		return state
	end
	if not state.started then
		state.started = true
		if f.bought or f.catches >= Logic.EXPERIENCED_CATCHES or f.gymLevel >= Logic.EXPERIENCED_GYM_LEVEL then
			state.finished = true
			state.why = "returning"
		end
	end
	state.caught = state.caught or f.caught
	state.trained = state.trained or f.trained
	if f.bought and not state.bought then
		state.bought = true
	end
	if state.bought and not state.finished then
		state.finished = true
		state.why = "bought"
	end
	state.facts = f
	return state
end

function Logic.event(state, kind)
	if kind == "result" then
		state.caught = true
	elseif kind == "rep" then
		state.trained = true
	elseif kind == "purchase" then
		state.bought = true
		if not state.finished then
			state.finished = true
			state.why = "bought"
		end
	end
	return state
end

function Logic.step(state)
	if state.finished or not state.started then
		return 0
	end
	if not state.caught then
		return 1
	end
	if not state.trained then
		return 2
	end
	return 3
end

function Logic.targets(state, afford)
	local step = Logic.step(state)
	if step == 1 then
		return { "bar" }
	elseif step == 2 then
		return { "gym" }
	elseif step == 3 then
		local f = state.facts or {}
		local out = {}
		if f.baitPrice and type(afford) == "function" and afford(f.baitPrice) then
			table.insert(out, "bait")
		end
		if f.barPrice and type(afford) == "function" and afford(f.barPrice) then
			table.insert(out, "upgrade")
		end
		return out
	end
	return {}
end

return Logic
