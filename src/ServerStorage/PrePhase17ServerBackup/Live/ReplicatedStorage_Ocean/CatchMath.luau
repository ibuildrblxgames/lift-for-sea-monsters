--!nonstrict
-- LIFT THE OCEAN! / pure catch maths. No Instances, no randomness of its own:
-- every function is deterministic given its inputs so it can be unit tested with a supplied U.
--
-- ONE luck formula (phase 5): the tier weights, the roll and every percentage live in `LuckyOdds`;
-- rollTier / tierOdds / odds below are thin wrappers around it, so a roll and a displayed chance
-- can never disagree.
--   manual slam    L = (base + food bonus) x (1.5 on a Perfect) x (2 with Royal Feast)  = manualLuck(...)
--   AUTO lift      L = base + food bonus (phase 16: an AUTO lift uses the food on the chain; never
--                  the Perfect x1.5, never Royal Feast); base alone on a bare chain     = manualLuck(base, bonus, false, false)
--   paid 100x slam L = 100 exactly                                                       = boostedLuck(...)
-- Depth luck is RETIRED (phase 9): depthLuck(depth) is 1 for every depth.

local Config = require(script.Parent.Config)
local LuckyOdds = require(script.Parent:WaitForChild("LuckyOdds"))
local Cash = require(script.Parent:WaitForChild("Cash")) -- exact big-number cash (digit strings)
local T = Config.tuning

local CatchMath = {}

-- cumulative base probabilities C[0..n], C[0] = 0, C[n] = 1
local cumulative = { [0] = 0 }
do
	local total = 0
	for _, w in ipairs(T.tierWeights) do
		total = total + w
	end
	local run = 0
	for i, w in ipairs(T.tierWeights) do
		run = run + w
		cumulative[i] = run / total
	end
	cumulative[#T.tierWeights] = 1
end
CatchMath.cumulative = cumulative
CatchMath.tierCount = #T.tierWeights

-- The deepest a lift can go in this build: one step short of the first zone that is not
-- playable yet (48 m while Coral Kingdom is "next build"). The current there always holds.
local maxDepth = math.huge
for _, zone in ipairs(T.zones) do
	if not zone.playable then
		maxDepth = zone.depth - T.metersPerStrength
		break
	end
end
CatchMath.maxDepth = maxDepth

-- The landing depth of a Strength: the kit's rule, reach = 2 m x Strength (Cash.Strength.reach;
-- the plain product for a value that is not a whole Strength), never shallower than minDepth so
-- the very first lift still reaches the Shallows. Nothing else goes into it: no cash, no purchase,
-- no chain, no cap at the last biome.
function CatchMath.depthForStrength(strength)
	local raw = strength * T.metersPerStrength
	local ok, reach = pcall(Cash.Strength.reach, strength)
	if ok and type(reach) == "number" then
		raw = reach
	end
	return math.min(maxDepth, math.max(T.minDepth or 10, raw))
end

-- the same number under the name the server uses for "how deep this Strength lands"
function CatchMath.landingDepth(strength)
	return CatchMath.depthForStrength(strength)
end

-- Depth luck: RETIRED (phase 9, the owner's decision: the game uses the kit's luck formula). Kept
-- as a function so every old caller keeps working: it is 1 at every depth, so multiplying by it
-- changes nothing.
function CatchMath.depthLuck(_depth)
	return 1
end

-- base luck of a lift: 2, or 5 once the Aurora Pearl is owned
function CatchMath.baseLuck(aurora)
	return aurora == true and LuckyOdds.AURORA or LuckyOdds.BASE
end

-- THE luck of a manual slam: (base + food bonus) x (1.5 on a Perfect) x (2 with Royal Feast on)
function CatchMath.manualLuck(base, bonus, perfect, feast)
	return LuckyOdds.BaitMultiplier(base, bonus or 0, perfect == true, feast == true)
end

-- The bouncing slam meter: where the marker is after `heldMs`, 0 (bottom) .. 1 (top). A triangle
-- wave: up in sweepMs, down in sweepMs, and so on. 0 for anything that is not a time.
function CatchMath.meterAt(heldMs)
	if type(heldMs) ~= "number" or heldMs ~= heldMs or heldMs <= 0 or heldMs == math.huge then
		return 0
	end
	local sweep = T.meter.sweepMs
	local phase = (heldMs % (2 * sweep)) / sweep -- 0..2
	if phase > 1 then
		phase = 2 - phase
	end
	return phase
end

-- Perfect = the marker is in the green zone at the END of the bar (the top 14 %) when it stops.
-- A meter nobody stopped (maxMs or later) is never a Perfect.
function CatchMath.isPerfect(heldMs)
	if type(heldMs) ~= "number" or heldMs ~= heldMs or heldMs < 0 or heldMs >= T.meter.maxMs then
		return false
	end
	return CatchMath.meterAt(heldMs) >= T.meter.perfectFrom
end

function CatchMath.timingLuck(perfect)
	if perfect then
		return T.meter.perfectLuck
	end
	return 1
end

-- L = min(cap, pearl * timing * tide * depthLuck)   (an old helper, kept for its callers; depthLuck is 1)
function CatchMath.effectiveLuck(pearl, timing, tide, depthLuck)
	local l = (pearl or 1) * (timing or 1) * (tide or 1) * (depthLuck or 1)
	if l ~= l or l < 1 then
		l = 1
	end
	return math.min(T.luckCap, l)
end

-- an old helper, kept for its callers: luck before timing x tide (depth luck is 1; never below 1)
function CatchMath.normalLuck(baitLuck, depth, tide)
	local l = (tonumber(baitLuck) or 1) * (tonumber(tide) or 1) * CatchMath.depthLuck(depth)
	if l ~= l or l < 1 then
		l = 1
	end
	return l
end

-- the luck of a paid 100x slam: exactly 100, whatever the rest of the loadout says
function CatchMath.boostedLuck(normalLuck)
	return LuckyOdds.Multiplier(normalLuck, false, true)
end

-- Exactly one uniform U in (0,1). Weights at luck L: Common and Uncommon keep their base weight,
-- Rare and up are multiplied by L; the first tier whose cumulative share reaches U is caught.
-- The last tier is the numerical fallback. (LuckyOdds.TierFor: the one roll of the game.)
function CatchMath.rollTier(U, L)
	return LuckyOdds.TierFor(U, L)
end

-- exact chance (0..1) of each tier at luck L (LuckyOdds.Chances: the same weights as the roll)
function CatchMath.tierOdds(L)
	return LuckyOdds.Chances(L)
end

-- zone index 1..12 of a zone id, or nil
function CatchMath.stageOf(zoneId)
	return LuckyOdds.StageOf(zoneId)
end

-- The six rows { id, name, tier (name), tierIndex, weight, percent } of a zone at a luck value:
-- what a lift with that luck can catch there and how likely. `stage` is a zone index 1..12 or a
-- zone id; `luck` is the lift's final luck (default 1). nil for an unknown zone.
function CatchMath.odds(stage, luck)
	if type(stage) == "string" then
		stage = LuckyOdds.StageOf(stage)
	end
	if type(stage) ~= "number" or stage % 1 ~= 0 or stage < 1 or stage > LuckyOdds.stages then
		return nil
	end
	luck = tonumber(luck) or 1
	if luck ~= luck or luck < 1 then
		luck = 1
	end
	return LuckyOdds.Pool(stage, math.min(luck, LuckyOdds.BOOST_CAP)).outcomes
end

-- "1 in N" for a probability (N >= 1, integer)
function CatchMath.oneIn(p)
	if p <= 0 then
		return math.huge
	end
	return math.max(1, math.floor(1 / p + 0.5))
end

function CatchMath.speciesForTier(zoneId, tier)
	local list = Config.creatures[zoneId]
	return list and list[tier]
end

-- cash for releasing a catch: releaseSeconds (20) x that creature's own rate. `rate` and the
-- result are canonical digit strings (Cash.rate); anything else pays "0".
function CatchMath.releasePayout(rate)
	if not Cash.BigCash.valid(rate) then
		return "0"
	end
	return Cash.BigCash.mulSmall(rate, T.releaseSeconds)
end

----------------------------------------------------------------------------------------
-- Phase 12 (the owner's Ocean-Economy kit, Server/CatchMath.luau): the kit's helpers under the
-- kit's names, on this game's records. A fish record is a tank slot or a pending catch:
-- { uid (the profile's integer specimen uid), speciesId (or id), size, mutation, yieldPct, catchMeters }.
-- The kit's `resolve` is NOT here: it would be a second roll path (a seeded Odds.Pick plus
-- Income.newCatch rolling size and mutation again). The game rolls a catch once, in LiftService
-- (LuckyOdds.Roll, rollSize / rollMutation below) and stamps it with Cash.stampNew (kit path 4).
----------------------------------------------------------------------------------------

-- dollars per second of ONE committed copy for an owner of Cosmic rank `cosmicStage` (0..3): its
-- species, size, mutation, saved earnings roll and saved landing. A digit string; "0" for anything
-- that does not earn.
function CatchMath.rate(fish, cosmicStage)
	if type(fish) ~= "table" then
		return "0"
	end
	return Cash.rate(fish.speciesId or fish.id, fish.size, fish.mutation, cosmicStage, fish.yieldPct, fish.catchMeters) or "0"
end

-- uid order of two specimens: numbers by value (the profile's integer uids), anything else as text
local function uidBefore(a, b)
	if type(a) == "number" and type(b) == "number" then
		return a < b
	end
	return tostring(a) < tostring(b)
end
CatchMath.uidBefore = uidBefore

-- The best earners among owned copies, best first, at most `slots` of them (the kit takes 3 or 6;
-- this game's tank has 8, or 11 with the `space` pass). Every copy is ranked by its OWN rate
-- (BigCash.compare), ties by uid, so a +4 copy beats a +1 copy of the same species. Returns a new
-- list; nothing is mutated. Every uid must be present and unique.
function CatchMath.best(fishes, slots, cosmicStage)
	assert(type(slots) == "number" and slots % 1 == 0 and slots >= 1, "Invalid slot count")
	local ranked, seen, out = {}, {}, {}
	for _, fish in ipairs(fishes) do
		assert(type(fish) == "table" and fish.uid ~= nil and not seen[fish.uid], "Invalid or repeated specimen UID")
		seen[fish.uid] = true
		table.insert(ranked, { fish = fish, amount = CatchMath.rate(fish, cosmicStage) })
	end
	table.sort(ranked, function(a, b)
		local cmp = Cash.BigCash.compare(a.amount, b.amount)
		if cmp == 0 then
			return uidBefore(a.fish.uid, b.fish.uid)
		end
		return cmp > 0
	end)
	for k = 1, math.min(slots, #ranked) do
		out[k] = ranked[k].fish
	end
	return out
end

-- The scripted first catch: a Standard, Natural Sunstar Koi (the kit's "goldfish") with
-- catchMeters 0 and the ORDINARY earnings roll: tickets = { yieldTicket = 1..10000 } drawn by the
-- server. Returns the specimen record { uid, speciesId, id, size, mutation, yieldPct, catchMeters }.
function CatchMath.firstKoi(uid, tickets)
	local id = Cash.catalogId["goldfish"]
	local yieldPct, catchMeters = Cash.stampNew(id, uid, "Standard", "Natural", 0, tickets.yieldTicket)
	return { uid = uid, speciesId = id, id = id, size = "Standard", mutation = "Natural", yieldPct = yieldPct, catchMeters = catchMeters }
end

-- Sizes and mutations: one uniform U in [0, 1) each, independent of luck and of each other.
-- The whole weights of Config.tuning.sizes / mutations (total 10,000 each) decide.
local function pickNamed(list, U)
	local total = 0
	for _, row in ipairs(list) do
		total = total + row.weight
	end
	if type(U) ~= "number" or U ~= U or U < 0 then
		U = 0
	end
	local ticket = U * total
	local run = 0
	for i, row in ipairs(list) do
		run = run + row.weight
		if ticket < run then
			return row.name, i
		end
	end
	return list[1].name, 1 -- U >= 1 cannot come from Random:NextNumber: the common variant
end

function CatchMath.rollSize(U)
	return pickNamed(T.sizes, U)
end

function CatchMath.rollMutation(U)
	return pickNamed(T.mutations, U)
end

-- exact chance (0..1) of each size / mutation, by name (for the screens and the tests)
function CatchMath.variantOdds()
	local out = { sizes = {}, mutations = {} }
	for key, list in pairs({ sizes = T.sizes, mutations = T.mutations }) do
		local total = 0
		for _, row in ipairs(list) do
			total = total + row.weight
		end
		for _, row in ipairs(list) do
			out[key][row.name] = row.weight / total
		end
	end
	return out
end

-- the same tables in roll order with percentage points, for the odds screens:
-- { sizes = { { name, percent } x 4 }, mutations = { { name, percent } x 4 } }. Read from the very
-- weights rollSize / rollMutation draw from (each roll is independent of luck and of the catch).
function CatchMath.variantTable()
	local out = { sizes = {}, mutations = {} }
	for key, list in pairs({ sizes = T.sizes, mutations = T.mutations }) do
		local total = 0
		for _, row in ipairs(list) do
			total = total + row.weight
		end
		for i, row in ipairs(list) do
			out[key][i] = { name = row.name, percent = 100 * (row.weight / total) }
		end
	end
	return out
end

----------------------------------------------------------------------------------------
-- Phase 16: THE ODDS OF THE EXACT SPECIMEN. The chance of catching exactly this fish with this
-- lift = the product of the independent rolls that really happened for it:
--   species   its weight / the total of the LuckyOdds pool that was rolled (one creature per rarity)
--   size      its weight / the total of Config.tuning.sizes      (rollSize)
--   mutation  its weight / the total of Config.tuning.mutations  (rollMutation)
--   yield     its weight / the total of Income.yields            (the earnings ticket 1..10000)
-- each read from the very table the server rolls with. Nothing here is random or invented, and
-- nothing here rolls, awards or saves anything: it is the caption of a catch that is already saved.
----------------------------------------------------------------------------------------
local function weightIn(list, key, value)
	local total, found = 0, nil
	for _, row in ipairs(list) do
		total = total + row.weight
		if row[key] == value then
			found = row.weight
		end
	end
	return found, total
end

-- "1 in N" for N >= 1: from 100 up a whole number with thousands separators ("1 in 55,000"), below
-- 100 at most two decimals ("1 in 7.43", "1 in 12.5", "1 in 6"). Never "1 in 1" for an N above 1
-- (the smallest text is then "1 in 1.01"). nil for anything that is not a finite number >= 1.
function CatchMath.oddsText(n)
	if type(n) ~= "number" or n ~= n or n < 1 or n == math.huge then
		return nil
	end
	if n < 100 then
		local digits = string.format("%.2f", n)
		if tonumber(digits) < 100 then
			if n > 1 and tonumber(digits) <= 1 then
				digits = "1.01"
			end
			digits = string.gsub(digits, "0+$", "") -- "12.50" -> "12.5", "6.00" -> "6."
			digits = string.gsub(digits, "%.$", "")
			return "1 in " .. digits
		end
	end
	local whole = string.format("%.0f", math.floor(n + 0.5))
	local out = whole
	repeat
		local count
		out, count = string.gsub(out, "^(%d+)(%d%d%d)", "%1,%2")
	until count == 0
	return "1 in " .. out
end

-- The odds of one committed catch. `pool` = the LuckyOdds pool this lift rolled; `scripted` = true
-- for the scripted first catch (its Standard size and Natural mutation were not rolled: only the
-- species share and the earnings roll count). Returns
--   { n (a double >= 1: one in n), chance (= 1 / n), text ("1 in N", CatchMath.oddsText),
--     parts = { species, size | nil, mutation | nil, yield } (each chance 0..1 as rolled) }
-- or nil when the creature is not in that pool (a Studio override from another zone) or a part of
-- the record is not one the tables know: then no figure is shown rather than a made-up one.
function CatchMath.specimenOdds(pool, speciesId, size, mutation, yieldPct, scripted)
	if type(pool) ~= "table" or type(pool.outcomes) ~= "table" or type(pool.total) ~= "number" then
		return nil
	end
	local row = nil
	for _, candidate in ipairs(pool.outcomes) do
		if candidate.id == speciesId then
			row = candidate
			break
		end
	end
	if not row or type(row.weight) ~= "number" or not (row.weight > 0) or not (pool.total >= row.weight) then
		return nil
	end
	-- one division at the end: N = (the totals multiplied) / (the weights multiplied)
	local parts = { species = row.weight / pool.total }
	local totals, weights = pool.total, row.weight
	if scripted ~= true then
		local sizeWeight, sizeTotal = weightIn(T.sizes, "name", size)
		local mutationWeight, mutationTotal = weightIn(T.mutations, "name", mutation)
		if not sizeWeight or not mutationWeight or sizeWeight <= 0 or mutationWeight <= 0 then
			return nil
		end
		parts.size = sizeWeight / sizeTotal
		parts.mutation = mutationWeight / mutationTotal
		totals = totals * sizeTotal * mutationTotal
		weights = weights * sizeWeight * mutationWeight
	end
	local yieldWeight, yieldTotal = weightIn(Cash.yields, "pct", yieldPct)
	if not yieldWeight or yieldWeight <= 0 then
		return nil
	end
	parts.yield = yieldWeight / yieldTotal
	totals = totals * yieldTotal
	weights = weights * yieldWeight
	local n = totals / weights
	if n ~= n or n < 1 or n == math.huge then
		return nil
	end
	return { n = n, chance = 1 / n, text = CatchMath.oddsText(n), parts = parts }
end

-- seconds from release until the name card (the "reveal") for a tier
function CatchMath.revealTime(tier, quick)
	local t = T.timing
	if quick then
		return t.quickTotal
	end
	return t.impact + t.splash + t.cross + t.descend + (t.approach[tier] or t.approach[1]) + t.form + t.ascend + t.pose
end

return CatchMath
