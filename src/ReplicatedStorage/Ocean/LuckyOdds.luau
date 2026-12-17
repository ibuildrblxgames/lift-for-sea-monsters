--!nonstrict
-- LIFT THE OCEAN! / LuckyOdds (shared, pure). The owner's Bait-and-Fish kit (Server/LuckyOdds.luau,
-- phase 17) merged into the game's module (the Lucky Shop kit of phase 5, the luck formula of phase 9).
-- ONE set of roll tables for the whole game: the server alone rolls (CatchMath.resolve); the client
-- may build the same tables for display.
--
-- A REGULAR OCEAN CATCH IS TWO INDEPENDENT DRAWS (phase 17):
--   1. the species: each of the SIX species native to the landing's biome has exactly 1 in 6, at
--      every luck, on every route (manual, AUTO, baited, 100x). Luck never touches this draw.
--   2. its rarity: Common 66,000 / Uncommon 24,000 / Rare 8,000 x L / Epic 1,800 x L /
--      Legendary 199 x L / Secret 1 x L, where L is the lift's luck. Every species can be any rarity.
--      The weights are doubled to whole tickets (a Perfect multiplies L by 1.5), exactly as the kit
--      does: total = 180,000 + 20,000 x L.
-- A pool = { stage, outcomes = { { id (catalog id), kitId, name, weight = 1, percent = 100 / 6 } x 6 },
--            total = 6, multiplier = L, boosted,
--            rarity = { outcomes = { { tier (name), tierIndex, weight, basePerSecond, percent } x 6 }, total } }
-- LuckyOdds.Variants(pool) = the 36 species x rarity pairs { id, kitId, name, tier, tierIndex, weight, percent }.
--
-- Luck of a lift (the Bait-Market kit's formula, unchanged; depth adds no luck):
--   manual slam      L = (base + bait bonus) x (1.5 on a Perfect) x (2 with Royal Feast on)   Odds.Bait
--                    base = 2, or 5 with the Aurora Pearl; bait bonus = +1 .. +22, 0 on a bare chain
--   AUTO lift        L = base. The equipped bait stays on the chain but adds nothing (phase 17, the
--                    kit's rule; never Feast, never Perfect)                                 Odds.Slam(stage, base, false, false)
--   paid 100x slam   L = 100 exactly: it bypasses bait, Feast and Perfect                    Odds.Slam(stage, base, false, true)
-- Rare or better = L / (9 + L): 18.18181818 % at 2, 25 % at 3, 72.72727273 % at 24, 84.21052632 % at 48,
-- 90 % at 81, 91.74311927 % at 100 (Secret 0.00917431 %) for a display pool. (phase 29) A PAID 100x slam
-- rolls Epic or better only: Epic 90 %, Legendary 9.95 %, Secret 0.05 % (PAID_FLOOR).
--
-- Cosmic Pearl (SEPARATE from ocean fishing, unchanged): one opening draws one of the six Mini
-- Buddies, 40 / 27 / 18 / 10 / 4 / 1 %, never affected by any luck. A mini keeps the legacy tier of
-- its creature as its label.
--
-- Changed from the kit file: the species rows carry this game's creature ids ("01-Sunstar-Koi" ..,
-- with `kitId` beside them; the roster is Config / Catalog, checked against DepthPools at load);
-- rarity rows also carry `tierIndex`; the Mini Buddy rows keep the Lucky Shop kit's shape
-- ("mini_comet_goldfish" .., `creatureId`); the helpers the rest of the game reads are kept
-- (Weights / Chances / Multiplier / BaitMultiplier / RarePlus / Pool / StageOf and the constants).
-- GONE: Odds.Roll and Odds.TierFor (a catch was one uniform U among six rarity-ordered species).
--
-- Phase 20 (Expansion 01, the pack's Server/LuckyOdds.luau ported): the species draw uses the ACTUAL
-- pool length. With the expansion switch off (Config.expansionEnabled(), the default) a pool is the
-- six species exactly as before (byte-identical tables); with it on, the nine of the landing's biome
-- (the six, then its three new species), each 1 in 9. Rarity, luck, Pick and Caption are unchanged.
-- The Cosmic Pearl stays pinned to its six original Mini Buddies (Config.tuning.miniBuddies, by
-- creature number 67..72): it never reads the wild pool.
--
-- Phase 28 (Beyond Cosmic, the kit's Server/LuckyOdds.luau ported): ten more biomes 13..22 with NINE
-- species each (always, not behind the Expansion 01 switch: their pool is their native list), half-point
-- bait bonuses up to +28 (Heart Nectar) and the kit's ticket scale: x2 as before, x4 only when the luck is
-- a quarter (a half-point bait with a Perfect), so every old route keeps its exact ticket counts.

local Config = require(script.Parent:WaitForChild("Config"))
local Cash = require(script.Parent:WaitForChild("Cash")) -- the id map and the kit's DepthPools behind it
local Pools = Cash.Pools
local T = Config.tuning

local Odds = {}

local base = T.tierWeights -- { 66000, 24000, 8000, 1800, 199, 1 }
local tiers = Pools.tiers -- { "Common", .. "Secret" }
local BOOST = (T.boost and T.boost.factor) or 100
local BOOST_CAP = (T.boost and T.boost.cap) or 100000
local CAP = T.luckCap or 1000
local PERFECT = (T.meter and T.meter.perfectLuck) or 1.5
local LUCK = T.luck or {}
local BASE = LUCK.base or 2 -- base luck of every lift
local AURORA = LUCK.aurora or 5 -- ... once the Aurora Pearl is owned
local FEAST = LUCK.feast or 2 -- Royal Feast, on a manual slam
local MAX_BONUS = 28 -- the best bait (phase 28: Heart Nectar; bonuses are whole or half points, 1 .. 28)
local PAID_FLOOR = 4 -- (phase 29, owner) a paid 100x slam rolls Epic or better: Common, Uncommon and Rare have no tickets

do
	local kit = { 66000, 24000, 8000, 1800, 199, 1 }
	assert(#base == #kit and #tiers == #kit and #T.tierNames == #kit, "LuckyOdds: six rarities")
	for i, weight in ipairs(kit) do
		assert(base[i] == weight and T.tierNames[i] == tiers[i], "LuckyOdds: the rarity weights / names are not the kit's")
	end
end

Odds.base = base -- the six base weights
Odds.tiers = tiers -- the six tier names
Odds.BOOST = BOOST -- the luck of a paid slam: exactly this
Odds.BOOST_CAP = BOOST_CAP -- upper bound of any luck value
Odds.CAP = CAP -- cap of an ordinary lift's luck
Odds.PERFECT = PERFECT
Odds.BASE = BASE
Odds.AURORA = AURORA
Odds.FEAST = FEAST
Odds.PAID_FLOOR = PAID_FLOOR -- lowest tier index a paid 100x slam can roll (4 = Epic)

-- roster[stage][i] = creature record { id, name, .. }; stage = zone index 1..12. The same six
-- species, in the same order, as the kit's DepthPools (checked here: one roster, never two).
-- (phase 20) rosterAll[stage] = the nine: the six, then the zone's three new species, in the order
-- of DepthPools' zone.all.
local roster = {}
local rosterAll = {}
local stageOf = {}
for stage, zone in ipairs(T.zones) do
	roster[stage] = Config.creatures[zone.id] or {} -- (phase 28) a Beyond Cosmic zone: its nine species
	rosterAll[stage] = table.clone(roster[stage])
	for _, rec in ipairs(Config.expansionCreatures[zone.id] or {}) do
		table.insert(rosterAll[stage], rec)
	end
	stageOf[zone.id] = stage
end
Odds.stages = #roster
assert(#roster == #Pools.zones, "LuckyOdds: the zones and the depth pools disagree")
local ORIGINAL = Pools.ORIGINAL -- 12: the biomes before Beyond Cosmic (phase 28)
Odds.ORIGINAL = ORIGINAL
for stage, zone in ipairs(Pools.zones) do
	assert(#roster[stage] == #zone.fish and #zone.fish == (if stage <= ORIGINAL then 6 else 9), "LuckyOdds: six species per original biome, nine per Beyond Cosmic biome")
	for i, entry in ipairs(zone.fish) do
		assert(Cash.kitId[roster[stage][i].id] == entry.id, "LuckyOdds: roster and depth pool disagree in biome " .. stage)
	end
	assert(#rosterAll[stage] == #zone.all and #zone.all == 9, "LuckyOdds: nine species per biome with the expansion")
	for i, entry in ipairs(zone.all) do
		assert(Cash.kitId[rosterAll[stage][i].id] == entry.id, "LuckyOdds: expansion roster and depth pool disagree in biome " .. stage)
	end
end

-- (phase 20) is the expansion on right now (Config.expansionEnabled)
function Odds.expansionEnabled()
	return Config.expansionEnabled() == true
end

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

-- THE rarity weights at a luck value: Common and Uncommon keep their base weight, Rare and up are
-- multiplied by the luck. Returns the six weights and their sum (display: any luck from 1 up; the
-- roll itself uses the doubled whole tickets of a pool, the same proportions).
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

-- exact chance (0..1) of each RARITY at a luck value
function Odds.Chances(luck)
	local list, total = Odds.Weights(luck)
	local odds = {}
	for i = 1, #list do
		odds[i] = list[i] / total
	end
	return odds
end

-- the luck a bare lift really uses. normalLuck = the luck before timing. A paid slam (useCharge) is
-- exactly BOOST whatever the rest says.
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

-- THE luck of a manual slam: (base + bait bonus) x Perfect x Feast. base = 2 or 5 (Aurora Pearl),
-- bonus = 0..28 in whole or half points (0 = bare chain; phase 28: Lantern Mochi +22.5 .. Heart
-- Nectar +28), perfect / feast = booleans. Exact: Perfect Lantern Mochi from 2 = 24.5 x 1.5 = 36.75;
-- Heart Nectar from 5 with Perfect and Feast = 33 x 1.5 x 2 = 99.
function Odds.BaitMultiplier(base, bonus, perfect, feast)
	assert(base == BASE or base == AURORA, "Expected the 2x or 5x base luck")
	assert(type(bonus) == "number" and (bonus * 2) % 1 == 0 and bonus >= 0 and bonus <= MAX_BONUS, "Expected a bait bonus of 0..28 in half points")
	assert(type(perfect) == "boolean" and type(feast) == "boolean", "Expected booleans")
	return (base + bonus) * (perfect and PERFECT or 1) * (feast and FEAST or 1)
end

-- The kit's pool: the equally likely species of the landing's biome (six; nine while the expansion
-- is on), and its own weighted rarity table.
local function pool(stage, luck, boosted)
	local zone = assert(Pools.zones[stage], "Invalid landing biome")
	local enabled = Odds.expansionEnabled()
	local entries = assert(if enabled then rosterAll[stage] else roster[stage], "Invalid landing biome")
	local list = Pools.pool(stage, enabled)
	local n = #list
	assert(n > 0 and n == #entries, "Empty landing pool")
	assert(type(luck) == "number" and luck == luck and luck > 0 and luck <= BOOST_CAP, "Bad luck value")
	local fish, rarity = {}, { outcomes = {}, total = 0 }
	for i, entry in ipairs(list) do
		local creature = entries[i]
		fish[i] = { id = creature.id, kitId = entry.id, name = creature.name, weight = 1, percent = 100 / n }
	end
	-- (phase 28, the kit) keep the exact old tickets (x2) unless a half-point bait with a Perfect makes a
	-- quarter (x4): every tier is scaled together, so the normalized probabilities are the same.
	local scale = if (luck * 2) % 1 == 0 then 2 else 4
	for i, tier in ipairs(tiers) do
		-- Integer tickets even with a fractional Perfect multiplier.
		-- (phase 29) a paid 100x slam: the tiers below Epic get no tickets (shown as 0% in every odds table)
		local w = if boosted == true and i < PAID_FLOOR then 0 else scale * base[i] * (if i < 3 then 1 else luck)
		assert(w >= 0 and w % 1 == 0, "Luck must give whole rarity tickets")
		rarity.total += w
		rarity.outcomes[i] = { tier = tier, tierIndex = i, weight = w, basePerSecond = zone.byTier[tier] }
	end
	assert(rarity.total > 0, "Empty rarity table")
	for _, r in ipairs(rarity.outcomes) do
		r.percent = 100 * r.weight / rarity.total
	end
	return { stage = stage, outcomes = fish, total = n, multiplier = luck, rarity = rarity, boosted = boosted == true }
end

-- A lift WITHOUT a bait bonus in `stage` (zone index 1..12): a bare manual slam (x1.5 on a Perfect),
-- an AUTO lift (perfect = false) or a paid 100x slam (useCharge: exactly 100, Perfect ignored).
-- normalLuck = the base luck, 2 or 5.
function Odds.Slam(stage, normalLuck, perfect, useCharge)
	assert(normalLuck == BASE or normalLuck == AURORA, "Expected the 2x or 5x base luck")
	assert(type(perfect) == "boolean" and type(useCharge) == "boolean", "Expected booleans")
	return pool(stage, if useCharge then BOOST else normalLuck * (if perfect then PERFECT else 1), useCharge)
end

-- The pool of ONE manual slam in `stage` with a bait bonus and / or Royal Feast (the kit's Odds.Bait).
-- A bare chain is bonus 0 without Feast.
function Odds.Bait(stage, base, bonus, perfect, feast)
	return pool(stage, Odds.BaitMultiplier(base, bonus, perfect, feast), false)
end

-- display helper: the pool of `stage` at a luck value (same maths; the luck must give whole
-- tickets, which every luck the game can produce does: multiples of 0.5)
function Odds.Pool(stage, luck)
	assert(type(luck) == "number" and luck == luck and luck > 0 and luck < math.huge, "Bad luck value")
	return pool(stage, luck, false)
end

-- Rare or better in a pool, in percentage points (the sum of the Rare .. Secret rarity rows)
function Odds.RarePlus(p)
	local sum = 0
	for i = 3, #p.rarity.outcomes do
		sum = sum + p.rarity.outcomes[i].weight
	end
	return 100 * (sum / p.rarity.total)
end

-- For the separately accessed Details view. Each row describes one species and one tier.
function Odds.Variants(p)
	local rows = {}
	local total = p.total * p.rarity.total
	for _, f in ipairs(p.outcomes) do
		for _, r in ipairs(p.rarity.outcomes) do
			local w = f.weight * r.weight
			table.insert(rows, { id = f.id, kitId = f.kitId, name = f.name, tier = r.tier, tierIndex = r.tierIndex, weight = w, percent = 100 * w / total })
		end
	end
	return { outcomes = rows, total = total }
end

-- The kit's "1 in" caption of a species + rarity pair, before the independent modifiers
-- (variantTotal = 6 x the rarity total, variantWeight = the rarity's weight).
function Odds.Caption(total, weight)
	assert(weight > 0 and total >= weight)
	local n = total / weight
	local s
	if n < 100 then
		s = string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")
	else
		s = string.format("%.0f", math.floor(n + .5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	end
	return "1 in " .. s
end

-- the six Mini Buddies: { id, creatureId, name, tier, tierIndex, percent, number }, by index and by id
-- (phase 20: pinned to their six original creatures by number, never the wild Cosmic pool)
Odds.minis = {}
local pearlWeights, pearlTotal = {}, 0
do
	local byNumber = {}
	for _, rec in pairs(Config.species) do
		byNumber[rec.number] = rec
	end
	for i, mini in ipairs(T.miniBuddies or {}) do
		local rec = assert(byNumber[mini.creature], "Mini Buddy without a creature")
		assert(rec.expansion ~= true and Cash.legacyTier(rec.id) ~= nil, "Mini Buddy must be one of the original creatures")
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

-- THE draw: a whole ticket 1..p.total in a table of weighted rows (a pool's six species, its
-- `rarity` table, the Cosmic Pearl). The two draws of a catch are two different tickets.
function Odds.Pick(p, ticket)
	assert(type(ticket) == "number" and ticket >= 1 and ticket <= p.total and ticket % 1 == 0, "Invalid ticket")
	for _, r in ipairs(p.outcomes) do
		ticket -= r.weight
		if ticket <= 0 then
			return r
		end
	end
	error("Incomplete odds table")
end

-- zone id ("Shallows") -> stage index, or nil
function Odds.StageOf(zoneId)
	return stageOf[zoneId]
end

return Odds
