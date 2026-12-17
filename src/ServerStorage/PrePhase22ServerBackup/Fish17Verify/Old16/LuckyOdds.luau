--!nonstrict
-- LIFT THE OCEAN! / LuckyOdds (shared, pure). Based on the owner's Lucky Shop kit (Server/LuckyOdds.luau).
-- ONE formula for the whole game: this code makes every catch roll and every percentage that is
-- shown anywhere (CatchMath.rollTier / tierOdds / odds are thin wrappers around it). The server
-- alone rolls; the client may build the same tables for display.
--
-- Catch weights (Config.tuning.tierWeights): Common 66,000 / Uncommon 24,000 / Rare 8,000 /
-- Epic 1,800 / Legendary 199 / Secret 1. The last four are multiplied by the lift's luck, then each
-- weight is divided by the sum.
--
-- Luck of a lift (phase 9, the owner's Bait-Market kit; depth adds no luck any more):
--   manual slam      L = (base + food bonus) x (1.5 on a Perfect) x (2 with Royal Feast on)   Odds.Bait
--                    base = 2, or 5 with the Aurora Pearl; food bonus = +1 .. +22, 0 on a bare chain
--   AUTO lift        L = base + food bonus (phase 16: the food on the chain, one portion; never
--                    Feast, never Perfect). A bare chain: the base alone      Odds.Bait(stage, base, bonus, false, false)
--   paid 100x slam   L = 100 exactly: it bypasses food, Feast and Perfect                    Odds.Slam(.., true)
-- Rare or better = L / (9 + L): 18.18181818 % at 2, 25 % at 3, 72.72727273 % at 24, 84.21052632 % at 48,
-- 90 % at 81, 91.74311927 % at 100 (Secret 0.00917431 %).
--
-- Cosmic Pearl: one opening draws one of the six Mini Buddies, 40 / 27 / 18 / 10 / 4 / 1 %, never
-- affected by any luck.
--
-- Changed from the kit file: the roster comes from Config / Catalog, so every outcome id is one of
-- this game's creature ids ("01-Sunstar-Koi" .. "72-Prismwake-Sovereign"); the luck is any number
-- from 1 up (not just 2 or 5), so catch weights are real numbers and a catch is rolled with one
-- uniform U (Odds.Roll) instead of a whole ticket; rows also carry `tierIndex`; Mini Buddy rows keep
-- the kit's ids ("mini_comet_goldfish" ..) and carry `creatureId`.

local Config = require(script.Parent:WaitForChild("Config"))
local T = Config.tuning

local Odds = {}

local base = T.tierWeights -- { 66000, 24000, 8000, 1800, 199, 1 }
local tiers = T.tierNames -- { "Common", .. "Secret" }
local BOOST = (T.boost and T.boost.factor) or 100
local BOOST_CAP = (T.boost and T.boost.cap) or 100000
local CAP = T.luckCap or 1000
local PERFECT = (T.meter and T.meter.perfectLuck) or 1.5
local LUCK = T.luck or {}
local BASE = LUCK.base or 2 -- base luck of every lift
local AURORA = LUCK.aurora or 5 -- ... once the Aurora Pearl is owned
local FEAST = LUCK.feast or 2 -- Royal Feast, on a manual slam
local MAX_BONUS = 22 -- the best food (Cosmic Starfruit)

Odds.base = base -- the six base weights
Odds.tiers = tiers -- the six tier names
Odds.BOOST = BOOST -- the luck of a paid slam: exactly this
Odds.BOOST_CAP = BOOST_CAP -- upper bound of any luck value
Odds.CAP = CAP -- cap of an ordinary lift's luck
Odds.PERFECT = PERFECT
Odds.BASE = BASE
Odds.AURORA = AURORA
Odds.FEAST = FEAST

-- roster[stage][tier] = creature record { id, name, .. }; stage = zone index 1..12
local roster = {}
local stageOf = {}
for stage, zone in ipairs(T.zones) do
	roster[stage] = Config.creatures[zone.id] or {}
	stageOf[zone.id] = stage
end
Odds.stages = #roster

local function cleanLuck(luck)
	luck = tonumber(luck) or 1
	if luck ~= luck or luck < 1 then
		return 1
	end
	if luck > BOOST_CAP then
		return BOOST_CAP
	end
	return luck
end

-- THE weights at a luck value: Common and Uncommon keep their base weight, Rare and up are
-- multiplied by the luck. Returns the six weights and their sum.
function Odds.Weights(luck)
	luck = cleanLuck(luck)
	local list, total = {}, 0
	for i, w in ipairs(base) do
		local v = (i >= 3) and w * luck or w
		list[i] = v
		total = total + v
	end
	return list, total
end

-- THE roll: exactly one uniform U in (0,1); the first index whose cumulative share reaches U.
-- The last index is the numerical fallback (U >= 1, NaN).
local function pickIndex(list, total, U)
	local run = 0
	for i = 1, #list do
		run = run + list[i]
		if run / total >= U then
			return i
		end
	end
	return #list
end

-- tier index 1..6 for a uniform U at a luck value
function Odds.TierFor(U, luck)
	local list, total = Odds.Weights(luck)
	return pickIndex(list, total, U)
end

-- exact chance (0..1) of each tier at a luck value
function Odds.Chances(luck)
	local list, total = Odds.Weights(luck)
	local odds = {}
	for i = 1, #list do
		odds[i] = list[i] / total
	end
	return odds
end

-- the luck a lift really uses (see the header). normalLuck = the luck before timing ((base + food
-- bonus) x Feast). A paid slam (useCharge) is exactly BOOST whatever the rest says.
function Odds.Multiplier(normalLuck, perfect, useCharge)
	if useCharge then
		return BOOST
	end
	local normal = tonumber(normalLuck) or 1
	if normal ~= normal or normal < 1 then
		normal = 1
	end
	return math.min(CAP, normal * (perfect and PERFECT or 1))
end

-- THE luck of a manual slam: (base + food bonus) x Perfect x Feast. base = 2 or 5 (Aurora Pearl),
-- bonus = a whole number 0..22 (0 = bare chain), perfect / feast = booleans.
function Odds.BaitMultiplier(base, bonus, perfect, feast)
	assert(base == BASE or base == AURORA, "Expected the 2x or 5x base luck")
	assert(type(bonus) == "number" and bonus % 1 == 0 and bonus >= 0 and bonus <= MAX_BONUS, "Expected a food bonus of 0..22")
	assert(type(perfect) == "boolean" and type(feast) == "boolean", "Expected booleans")
	return (base + bonus) * (perfect and PERFECT or 1) * (feast and FEAST or 1)
end

-- a pool: { outcomes = { { id, name, tier, tierIndex, weight, percent } x 6 }, weights, total,
--           multiplier (the luck used), stage, boosted }
local function catchPool(stage, luck, boosted)
	local entries = assert(roster[stage], "Expected a server-selected zone from 1 to 12")
	luck = cleanLuck(luck)
	local list, total = Odds.Weights(luck)
	local rows = {}
	for i = 1, #list do
		local creature = assert(entries[i], "Incomplete zone roster")
		rows[i] = {
			id = creature.id,
			name = creature.name,
			tier = tiers[i],
			tierIndex = i,
			weight = list[i],
			percent = 100 * (list[i] / total), -- exactly 100 x Odds.Chances(luck)[i]
		}
	end
	return { outcomes = rows, weights = list, total = total, multiplier = luck, stage = stage, boosted = boosted == true }
end

-- one catch in `stage` (zone index 1..12). normalLuck = the luck before timing (>= 1);
-- perfect = a Perfect release; useCharge = a paid 100x slam (then Perfect is ignored).
function Odds.Slam(stage, normalLuck, perfect, useCharge)
	assert(type(normalLuck) == "number" and normalLuck == normalLuck and normalLuck >= 1, "Expected a normal luck of 1 or more")
	return catchPool(stage, Odds.Multiplier(normalLuck, perfect == true, useCharge == true), useCharge == true)
end

-- The pool of ONE manual slam in `stage` (the kit's Odds.Bait): the catch is rolled in it with
-- Odds.Roll and every percentage shown for that loadout is read from it. A bare chain is bonus 0
-- without Feast; an AUTO lift is (stage, base, bonus, false, false) (phase 16: it uses the food).
function Odds.Bait(stage, base, bonus, perfect, feast)
	return catchPool(stage, Odds.BaitMultiplier(base, bonus, perfect, feast), false)
end

-- Rare or better in a pool, in percentage points (the sum of the Rare .. Secret rows)
function Odds.RarePlus(pool)
	local sum = 0
	for i = 3, #pool.weights do
		sum = sum + pool.weights[i]
	end
	return 100 * (sum / pool.total)
end

-- display helper: the pool of `stage` at any luck value (same maths as Slam)
function Odds.Pool(stage, luck)
	assert(type(luck) == "number" and luck == luck and luck > 0 and luck < math.huge, "Bad luck value")
	return catchPool(stage, luck, false)
end

-- the six Mini Buddies: { id, creatureId, name, tier, tierIndex, percent, number }, by index and by id
Odds.minis = {}
local pearlWeights, pearlTotal = {}, 0
do
	local byNumber = {}
	for _, rec in pairs(Config.species) do
		byNumber[rec.number] = rec
	end
	for i, mini in ipairs(T.miniBuddies or {}) do
		local rec = assert(byNumber[mini.creature], "Mini Buddy without a creature")
		pearlWeights[i] = mini.percent
		pearlTotal = pearlTotal + mini.percent
		Odds.minis[i] = { id = mini.id, creatureId = rec.id, name = rec.name, tier = tiers[i], tierIndex = i, number = rec.number }
		Odds.minis[mini.id] = Odds.minis[i]
	end
	for i, mini in ipairs(Odds.minis) do
		mini.percent = 100 * pearlWeights[i] / pearlTotal
	end
end

-- one Cosmic Pearl opening: whole weights 40 / 27 / 18 / 10 / 4 / 1 (total 100)
function Odds.Pearl()
	local rows = {}
	for i, mini in ipairs(Odds.minis) do
		rows[i] = {
			id = mini.id,
			name = mini.name,
			tier = mini.tier,
			tierIndex = i,
			weight = pearlWeights[i],
			percent = mini.percent,
			creatureId = mini.creatureId,
		}
	end
	return { outcomes = rows, weights = table.clone(pearlWeights), total = pearlTotal, multiplier = 1 }
end

-- whole-ticket draw (the Cosmic Pearl): ticket is a whole number 1..pool.total
function Odds.Pick(pool, ticket)
	assert(ticket >= 1 and ticket <= pool.total and ticket % 1 == 0, "Invalid ticket")
	for _, r in ipairs(pool.outcomes) do
		ticket -= r.weight
		if ticket <= 0 then
			return r
		end
	end
	error("Incomplete pool")
end

-- uniform draw (every catch): U in (0,1) -> the row of the pool, by the same rule as TierFor
function Odds.Roll(pool, U)
	return pool.outcomes[pickIndex(pool.weights, pool.total, U)]
end

-- zone id ("Shallows") -> stage index, or nil
function Odds.StageOf(zoneId)
	return stageOf[zoneId]
end

return Odds
