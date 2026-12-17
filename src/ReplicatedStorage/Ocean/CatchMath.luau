--!nonstrict
-- LIFT THE OCEAN! / pure catch maths. No Instances, no randomness of its own:
-- every function is deterministic given its inputs so it can be unit tested with a supplied U.
--
-- ONE luck formula (phase 5): the rarity weights, the draws and every percentage live in `LuckyOdds`;
-- tierOdds / odds below are thin wrappers around it, so a roll and a displayed chance can never disagree.
--   manual slam    L = (base + bait bonus) x (1.5 on a Perfect) x (2 with Royal Feast)  = manualLuck(...)
--   AUTO lift      L = base (phase 17, the kit's rule: the equipped bait stays on the chain and adds
--                  nothing; never the Perfect x1.5, never Royal Feast)
--   paid 100x slam L = 100 exactly                                                       = boostedLuck(...)
-- Depth luck is RETIRED (phase 9): depthLuck(depth) is 1 for every depth.
--
-- Phase 17 (the owner's Bait-and-Fish kit, Server/CatchMath.luau merged in): ONE RESOLVE PATH.
-- Every regular ocean catch (manual, AUTO, 100x: CatchMath.resolve; a manual slam with bait and / or
-- Royal Feast: CatchMath.forBaitService, called by BaitService) is resolved here, once, from the
-- server's accepted attempt and its private seed:
--   1. the species: one ticket 1..6 among the six species of the CONFIRMED landing's biome (1 in 6 each);
--   2. its rarity: a second, independent ticket in the luck-weighted rarity table of that pool;
--   3. size, mutation and the earnings roll: the kit's Income.tickets (three tickets 1..10000).
-- The result is the full v2 copy the game saves (its own rarity, landing, traits, the kit's
-- species-plus-rarity caption). The one free tutorial gift (CatchMath.firstKoi) and the Cosmic Pearl
-- mini buddies are separate and roll no species and no rarity.
--
-- Phase 28 (Beyond Cosmic, the kit's Server/CatchMath.luau merged): ten more biomes (13..22, nine
-- species each, 1 in 9); every new catch is stamped mapVersion 3 (with depthVersion 2) and its public
-- receipt carries mapVersion and visualBaitId (the bait applied). A copy saved before keeps its map.
-- Phase 20 (Expansion 01): the species draw is among the ACTUAL pool (six, or nine while the expansion
-- switch is on: LuckyOdds). A copy rolled among a pool that is not six also saves `poolSize` (the
-- number of equally likely species); a copy without it was rolled among six (every copy made with the
-- switch off is byte-identical to before).

local Config = require(script.Parent.Config)
local LuckyOdds = require(script.Parent:WaitForChild("LuckyOdds"))
local Cash = require(script.Parent:WaitForChild("Cash")) -- exact big-number cash (digit strings)
local Income = Cash.Income
local Pools = Cash.Pools -- the kit's DepthPools: the six species of each biome, the confirmed landing
local T = Config.tuning

-- One copy of the size / mutation tables: the roll reads the kit's Income tables (Income.newCatch);
-- Config.tuning.sizes / mutations only add what the screens need (scale). They must say the same.
for key, rows in pairs({ sizes = Income.sizes, mutations = Income.mutations }) do
	local shown = T[key]
	assert(type(shown) == "table" and #shown == #rows, "CatchMath: Config.tuning." .. key .. " does not match Income." .. key)
	for i, row in ipairs(rows) do
		assert(shown[i].name == row.name and shown[i].weight == row.weight and shown[i].income == row.incomeMultiplier,
			"CatchMath: Config.tuning." .. key .. " does not match Income." .. key)
	end
end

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

-- exact chance (0..1) of each RARITY at luck L (LuckyOdds.Chances: the same weights as the rarity
-- draw). The species draw is separate: 1 in 6 for every species of the landing's biome.
function CatchMath.tierOdds(L)
	return LuckyOdds.Chances(L)
end

-- zone index 1..12 of a zone id, or nil
function CatchMath.stageOf(zoneId)
	return LuckyOdds.StageOf(zoneId)
end

-- The pool of a zone at a luck value (LuckyOdds.Pool): { outcomes = six equally likely species,
-- rarity = { outcomes = six weighted rarities, total }, total = 6, multiplier, stage }. `stage` is a
-- zone index 1..12 or a zone id; `luck` is the lift's final luck (default 1). nil for an unknown
-- zone or a luck that gives no whole tickets.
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
	local ok, pool = pcall(LuckyOdds.Pool, stage, math.min(luck, LuckyOdds.BOOST_CAP))
	return ok and pool or nil
end

-- "1 in N" for a probability (N >= 1, integer)
function CatchMath.oneIn(p)
	if p <= 0 then
		return math.huge
	end
	return math.max(1, math.floor(1 / p + 0.5))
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
-- The kit's helpers under the kit's names, on this game's records. A fish record is a saved copy (a
-- tank slot, a pending catch): { uid (the profile's integer specimen uid), speciesId (or id), size,
-- mutation, yieldPct, catchMeters, and for a copy made since phase 17: depthVersion = 2, tierName,
-- tier (1..6), stage, catchSerial, oddsText, variantWeight, variantTotal, flags }.
----------------------------------------------------------------------------------------

-- dollars per second of ONE saved copy for an owner of Cosmic rank `cosmicStage` (0..3): its
-- species, ITS OWN rarity (an old copy: the species' old index, its historical rate), size,
-- mutation, saved earnings roll and saved landing. A digit string; "0" for anything that does not earn.
function CatchMath.rate(fish, cosmicStage)
	if type(fish) ~= "table" then
		return "0"
	end
	return Cash.recordRate(fish, cosmicStage) or "0"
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
-- (BigCash.compare), ties by uid: a Secret copy beats a Common copy of the same species. Returns a
-- new list; nothing is mutated. Every uid must be present and unique.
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

-- the confirmed landing of an attempt (DepthPools.confirm): whole metres from 0 to 2 x the Strength
-- the lift started with, in the biome the attempt names (when it names one). Throws otherwise.
local function confirm(a)
	return Pools.confirm(a)
end

-- One authoritative result (the kit's Catch.receipt): the PUBLIC receipt of a saved copy for the
-- attempt that caught it, validated: the copy belongs to this attempt's confirmed landing, carries
-- its serial and uid, lives in that biome and pays at least the landing's minimum. No RNG state.
--   { serial, uid (text), id (the kit's species id), speciesId (catalog id), name, tier (the COPY's
--     rarity, a name), tierIndex, oddsText (the kit's species-plus-rarity "1 in N" | nil), variantWeight,
--     variantTotal, stage, biomeName, catchMeters, minPerSecond, cashPerSecond (digit strings),
--     size, mutation, yieldPct, multiplier (the luck rolled with) }
-- A Studio preview copy of a species that does not live at the landing (`outOfPool`) is checked
-- against its own biome only. Throws on anything else that does not fit.
function CatchMath.receipt(fish, a, cosmicStage)
	local landing = confirm(a)
	assert(type(fish) == "table" and fish.depthVersion == 2, "Stored copy is not a current catch")
	local id = fish.speciesId or fish.id
	local kit = assert(Cash.kitId[id], "Unknown species")
	-- (phase 28) a copy is checked on the map it was caught on: a new catch (mapVersion 3) against the
	-- current pools; a copy committed before Beyond Cosmic (no map version) keeps its own biome (an
	-- archived Cosmic catch at 1,500,000 m stays Cosmic) and its exact landing.
	local current = fish.mapVersion == Cash.currentMap
	if fish.outOfPool ~= true then
		assert(fish.catchMeters == landing.depth and (not current or fish.stage == landing.biome), "Stored copy does not belong to the current landing")
	end
	assert(fish.catchSerial == a.serial and (a.specimenUid == nil or fish.uid == a.specimenUid), "Wrong catch identity")
	local at = Income.recordMeters(kit, fish.catchMeters, fish.mapVersion)
	local species = Pools.check(kit, at)
	assert(fish.stage == species.stage, "Stored copy is outside its own biome")
	local amount = assert(Cash.recordRate(fish, cosmicStage, id), "Stored copy has no rate")
	local floor = Pools.minimum(at)
	assert(Cash.BigCash.compare(amount, floor) >= 0, "Payout below depth minimum")
	local shown = Config.species[id]
	return {
		serial = fish.catchSerial, uid = tostring(fish.uid), id = kit, speciesId = id,
		name = shown and shown.name or species.name, tier = fish.tierName, tierIndex = fish.tier,
		oddsText = fish.oddsText, variantWeight = fish.variantWeight, variantTotal = fish.variantTotal,
		stage = fish.stage, biomeName = Pools.zones[fish.stage].label, catchMeters = fish.catchMeters,
		minPerSecond = floor, cashPerSecond = amount, size = fish.size, mutation = fish.mutation,
		yieldPct = fish.yieldPct, multiplier = fish.multiplier,
		-- (phase 28, the kit's receipt) the bait applied to this catch (nil on AUTO, a 100x slam, the gift,
		-- a bare chain) and the map the copy was caught on (3 for every new catch; nil = the original map)
		visualBaitId = fish.baitId, mapVersion = fish.mapVersion, depthVersion = fish.depthVersion,
	}
end

-- the first ticket 1..10000 of a named row (Studio preview: a fixed size / mutation)
local function ticketFor(rows, name)
	local before = 0
	for _, row in ipairs(rows) do
		if row.name == name then
			return before + 1
		end
		before += row.weight
	end
	return nil
end

-- THE resolve of a regular catch. `boosted` = through the bait transaction (bait bonus and / or
-- Feast); `random` = function(seed) -> { NextInteger } (default Random.new; tests hand in their own).
local function resolve(a, boosted, bonus, seed, uid, random)
	local landing = confirm(a)
	assert(type(seed) == "number" and seed % 1 == 0 and seed > 0 and seed <= 2147483646, "Bad server roll seed")
	assert(type(a.perfect) == "boolean" and a.serial ~= nil, "Incomplete server attempt")
	assert(type(uid) == "number" and uid % 1 == 0 and uid >= 1, "Invalid specimen UID")
	local chances
	if boosted then
		assert(a.manual == true and a.auto == false and a.useCharge == false and (a.baitId or a.feast))
		chances = LuckyOdds.Bait(landing.biome, a.normalLuck, bonus, a.perfect, a.feast == true)
	else
		assert(a.kind == "Manual" or a.kind == "Auto" or a.kind == "Charge", "Invalid slam route")
		assert(a.baitId == nil and not a.feast, "Route bait or Feast through the bait transaction")
		chances = LuckyOdds.Slam(landing.biome, a.normalLuck, a.kind == "Manual" and a.perfect, a.kind == "Charge")
	end
	-- (a generator handed in by a test also gets the pool it is asked to draw in)
	local rng = if random then random(seed, chances, a) else Random.new(seed)
	-- These are two different draws. Never reuse, scale or split a single ticket.
	local species = LuckyOdds.Pick(chances, rng:NextInteger(1, chances.total))
	local rarity = LuckyOdds.Pick(chances.rarity, rng:NextInteger(1, chances.rarity.total))
	local tickets = a.specimenTickets or Cash.tickets(rng)

	-- Studio preview only (LiftService sets `forced` in Studio, never on a live server): a fixed
	-- species, rarity, size, mutation or earnings ticket replaces that draw AFTER all five were made.
	-- A species that does not live at this landing is stamped at the entry depth of its own biome
	-- (the one depth every record of that species can have) and flagged `outOfPool`.
	local depth, stage, outOfPool = landing.depth, landing.biome, false
	local forced = a.forced
	if type(forced) == "table" then
		if forced.speciesId ~= nil then
			local wanted = nil
			for _, row in ipairs(chances.outcomes) do
				if row.id == forced.speciesId then
					wanted = row
				end
			end
			if not wanted then
				-- (phase 20) a new species is never previewed while the expansion is off
				assert(not Cash.isExpansion(forced.speciesId) or LuckyOdds.expansionEnabled(), "Expansion species are switched off")
				local own = assert(Cash.stageOf(forced.speciesId), "Unknown preview species")
				local shown = assert(Config.species[forced.speciesId], "Unknown preview species")
				wanted = { id = forced.speciesId, kitId = Cash.kitId[forced.speciesId], name = shown.name, weight = 1 }
				stage, depth, outOfPool = own, Pools.zones[own].start, true
			end
			species = wanted
		end
		if forced.tier ~= nil then
			local name = assert(Cash.tierName(forced.tier), "Unknown preview rarity")
			rarity = chances.rarity.outcomes[Cash.tierIndex[name]]
		end
		if forced.size ~= nil or forced.mutation ~= nil or forced.yieldTicket ~= nil then
			tickets = table.clone(tickets)
			tickets.size = (forced.size ~= nil and ticketFor(Income.sizes, forced.size)) or tickets.size
			tickets.mutation = (forced.mutation ~= nil and ticketFor(Income.mutations, forced.mutation)) or tickets.mutation
			tickets.yieldTicket = forced.yieldTicket or tickets.yieldTicket
		end
	end

	local fish = Cash.newCatch(species.id, uid, tickets, depth, rarity.tier)
	assert(fish.stage == stage and fish.tierName == rarity.tier and fish.depthVersion == 2 and fish.mapVersion == Cash.currentMap)
	fish.uid = uid
	fish.speciesId, fish.id, fish.name = species.id, species.id, species.name
	fish.variantWeight = rarity.weight
	fish.variantTotal = chances.total * chances.rarity.total
	if chances.total ~= 6 then
		fish.poolSize = chances.total -- (phase 20) rolled among nine: 1 in poolSize per species
	end
	fish.oddsText = LuckyOdds.Caption(fish.variantTotal, fish.variantWeight)
	fish.catchSerial = a.serial
	fish.multiplier = chances.multiplier
	fish.paid = boosted or a.kind == "Charge" -- (the kit's paidDerived) caught with a paid-odds item
	fish.route = boosted and "Bait" or a.kind
	if boosted then
		fish.baitId = a.baitId
		fish.feast = a.feast == true
	end
	if type(forced) == "table" then
		fish.preview = true
		fish.outOfPool = outOfPool or nil
	end
	CatchMath.receipt(fish, a, 0) -- require even the unboosted payout to meet the floor
	return fish
end

-- A regular catch without a bait bonus: a = { kind = "Manual" | "Auto" | "Charge", startStrength,
-- landedMeters (the confirmed whole-metre landing), normalLuck (2 | 5), perfect, serial,
-- specimenUid (the profile's next integer uid), rollSeed (the attempt's private seed, 1 .. 2^31 - 2),
-- stage (optional: must be the landing's biome), specimenTickets (optional), forced (Studio only) }.
-- Manual: L = base x 1.5 on a Perfect. Auto: L = base. Charge: L = 100. Deterministic for a seed:
-- a retry of the same attempt gives the same copy.
function CatchMath.resolve(a, random)
	return resolve(a, false, 0, a.rollSeed, a.specimenUid, random)
end

-- Internal math only: a manual slam with a bait bonus and / or Royal Feast. BaitService still
-- checks permanent ownership and eligibility.
function CatchMath.forBaitService(a, bonus, seed, uid, random)
	return resolve(a, true, bonus, seed, uid, random)
end

-- Only the one free onboarding gift: a Common, Standard, Natural Sunstar Koi (the kit's "goldfish")
-- with the ORDINARY earnings roll (tickets = { yieldTicket = 1..10000 }), for the server's pending
-- tutorial attempt a = { kind = "Tutorial", tutorialPending = true, serial, startStrength,
-- landedMeters (in the Shallows) }. No species draw, no rarity draw. Never a recovery branch.
function CatchMath.firstKoi(uid, tickets, a)
	assert(type(a) == "table" and a.kind == "Tutorial" and a.tutorialPending == true and a.serial ~= nil,
		"Starter fish requires the server's pending tutorial attempt")
	assert(type(uid) == "number" and uid % 1 == 0 and uid >= 1, "Invalid specimen UID")
	local landing = confirm(a)
	assert(landing.biome == 1 and not a.baitId and not a.feast and not a.auto and not a.useCharge,
		"Tutorial fish is restricted to the Shallows")
	local id = Cash.catalogId["goldfish"]
	local fish = Cash.stampNew(id, uid, "Standard", "Natural", landing.depth, tickets.yieldTicket, "Common")
	fish.uid = uid
	fish.speciesId, fish.id, fish.name = id, id, Config.species[id] and Config.species[id].name or "Sunstar Koi"
	fish.catchSerial = a.serial
	fish.paid = false
	fish.route = "Tutorial"
	fish.gift = true -- no species or rarity was rolled for it
	CatchMath.receipt(fish, a, 0)
	return fish
end

-- exact chance (0..1) of each size / mutation, by name (for the screens and the tests): the very
-- weights Income.newCatch draws from
function CatchMath.variantOdds()
	local out = { sizes = {}, mutations = {} }
	for key, list in pairs({ sizes = Income.sizes, mutations = Income.mutations }) do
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
-- { sizes = { { name, percent } x 4 }, mutations = { { name, percent } x 4 } }.
function CatchMath.variantTable()
	local out = { sizes = {}, mutations = {} }
	for key, list in pairs({ sizes = Income.sizes, mutations = Income.mutations }) do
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
-- THE ODDS OF THE EXACT FISH (phase 16; phase 17: with the independent rarity). The chance of
-- catching exactly this copy with this lift = the product of the independent draws that really
-- happened for it:
--   species   1 in 6 (the pool of the landing's biome)
--   rarity    its weight / the total of the rarity table that was rolled  }  together: the copy's
--                                                                         }  variantWeight / variantTotal
--   size      its weight / 10,000 (Income.sizes)
--   mutation  its weight / 10,000 (Income.mutations)
--   yield     its weight / 10,000 (Income.yields, the earnings roll)
-- each read from the very table the server rolled with. Nothing here is random or invented, and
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

-- "1 in N" for N >= 1: always a whole number (phase 25, the owner: no decimals), rounded to the
-- nearest, with thousands separators ("1 in 45", "1 in 3", "1 in 55,000"). Never "1 in 1" for an N
-- above 1 (it is then "1 in 2"); exactly 1 is "1 in 1". nil for anything that is not a finite
-- number >= 1. Presentation only: N itself (oddsN, the chance) is never rounded.
function CatchMath.oddsText(n)
	if type(n) ~= "number" or n ~= n or n < 1 or n == math.huge then
		return nil
	end
	local rounded = math.floor(n + 0.5)
	if n > 1 and rounded < 2 then
		rounded = 2
	end
	local whole = string.format("%.0f", rounded)
	local out = whole
	repeat
		local count
		out, count = string.gsub(out, "^(%d+)(%d%d%d)", "%1,%2")
	until count == 0
	return "1 in " .. out
end

-- (phase 20) the number of equally likely species a saved copy was rolled among: its `poolSize`
-- (nine with the expansion on), else six (every copy rolled before phase 20 or with the switch off)
function CatchMath.poolSize(fish)
	local n = type(fish) == "table" and fish.poolSize or nil
	if type(n) == "number" and n == n and n >= 1 and n % 1 == 0 then
		return n
	end
	return 6
end

-- The odds of one saved copy `fish` (as CatchMath.resolve / firstKoi made it). Returns
--   { n (a double >= 1: one in n), chance (= 1 / n), text ("1 in N", CatchMath.oddsText),
--     parts = { species (1 / 6), rarity, size, mutation, yield } (each chance 0..1 as rolled) }
-- The tutorial gift (`gift`): no species, rarity, size or mutation was rolled, so parts = { yield }
-- and n = 1 / yield. nil for a copy that was not rolled in its lift's pool (a Studio override from
-- another biome: `outOfPool`), for an old copy (no saved weights) and for any part the tables do
-- not know: then no figure is shown rather than a made-up one.
function CatchMath.specimenOdds(fish)
	if type(fish) ~= "table" or fish.outOfPool == true then
		return nil
	end
	local parts = {}
	local totals, weights = 1, 1
	if fish.gift ~= true then
		local weight, total = fish.variantWeight, fish.variantTotal
		if fish.depthVersion ~= 2 or type(weight) ~= "number" or type(total) ~= "number" or not (weight > 0) or not (total >= weight) then
			return nil
		end
		-- LuckyOdds: `poolSize` equally likely species (six when the copy does not say: variantTotal =
		-- poolSize x the rarity total)
		local species = CatchMath.poolSize(fish)
		parts.species = 1 / species
		parts.rarity = weight * species / total
		totals, weights = total, weight
		local sizeWeight, sizeTotal = weightIn(Income.sizes, "name", fish.size)
		local mutationWeight, mutationTotal = weightIn(Income.mutations, "name", fish.mutation)
		if not sizeWeight or not mutationWeight or sizeWeight <= 0 or mutationWeight <= 0 then
			return nil
		end
		parts.size = sizeWeight / sizeTotal
		parts.mutation = mutationWeight / mutationTotal
		totals = totals * sizeTotal * mutationTotal
		weights = weights * sizeWeight * mutationWeight
	end
	local yieldWeight, yieldTotal = weightIn(Cash.yields, "pct", fish.yieldPct)
	if not yieldWeight or yieldWeight <= 0 then
		return nil
	end
	parts.yield = yieldWeight / yieldTotal
	-- one division at the end: N = (the totals multiplied) / (the weights multiplied)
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
