--!nonstrict
-- LIFT THE OCEAN! / per-player session profile (server only).
-- Plain tables and numbers only: nothing in here touches Instances, players or remotes, so every
-- function can be unit tested with a supplied clock (see Tests.luau).
--
-- Conventions:
--   * `now` is always a finite server time in seconds (LiftService passes os.clock()).
--   * CASH IS EXACT (phase 7): `profile.coins` is a canonical digit string ("0", "8000000000000000")
--     and `profile.milli` (0..999) the thousandths of a dollar still owed. Every credit, debit and
--     comparison goes through Cash / BigCash; no number ever holds a balance, a price, a rate, a
--     grant or a payout. Income is settled in whole milliseconds of the server clock (Profile.accrue).
--   * Every mutating function validates its arguments and returns `ok, reason` (some return more
--     values with details on success). On failure nothing has been changed.
--   * Anything that changes the earning rate accrues at the OLD rate first, and so does anything
--     that spends coins (the shop): accrue, then check the balance, then pay. Coins never go negative.
--   * Bait Shop (phase 17, the owner's Bait-and-Fish kit: PERMANENT BAIT): `profile.bait` is the bag
--     { version = 2, owned = { [baitId] = true }, equipped = baitId | nil, feast = bool (a saved
--     preference only: it never proves ownership), slamSerial, lastPurchase, lastSlam }. A bait is
--     bought once and owned for good; nothing is ever consumed by a slam. Buying, equipping and the
--     manual baited catch are the kit's BaitService, inside the profile transaction. An older bag
--     ({ stock = { [id] = portions }, .. }, phases 9 .. 16) is converted once by BaitService.Migrate
--     (Profile.migrate, schema 5 -> 6).
--   * INDEPENDENT RARITY (phase 17): a species has no rarity of its own. A COPY (a tank slot,
--     `pendingCatch`) carries its own rolled rarity: `tierName` ("Common" .. "Secret") and `tier`
--     (1..6), and, when it was caught in this phase or later, `depthVersion` 2, `stage`, `catchMeters`,
--     `catchSerial`, the kit's caption (`oddsText`, `variantWeight`, `variantTotal`) and its flags.
--     Its rate is Cash.recordRate(copy): never looked up from the species. A copy saved before keeps
--     its historical rate and shows the rarity its species had (Cash.legacyTier) as its label.
--     `profile.aurora` = the Aurora Pearl is owned (base luck 5 instead of 2). The old 5-rung bait
--     ladder is gone: `baits` / `ladderBait` / `pearl` of older saves are inert data, never read.
--
-- Progression (phase 8, the owner's three rules; data: the kit's Cash.Strength, Config.levels =
-- Catalog.levels for the slam bar's names, Config.tuning.zones = Catalog.zones):
--   * REACH IS NEVER SOLD. Landing depth = 2 m x Strength (at least 10 m), with zero cash and no
--     purchases, never capped: Profile.reach. There is no chain to buy; `chainIndex` / `paid.chain`
--     of phase 7 saves are kept as inert data and never read.
--   * ONLY A CONFIRMED PURCHASE CHANGES THE PULL-UP BAR. `profile.gym = { schema = 1, barId, level,
--     xp }`: `barId` 1..20 (phase 30: 1..#Strength.bars) is the bar that was bought (1 is free); earning cash, gaining Strength or
--     XP, levelling up, opening a menu or rejoining never changes it. The purchase itself is the
--     kit's GymSession (Quote -> Buy with the server's token), working on Profile.gymView.
--   * LEVELS HAVE NO END. `gym.level` (1, 2, ... 16, ...) and `gym.xp` inside it: a level needs
--     120 + 80 x (level - 1) + 4 x max(0, level - 7)^2 XP (Strength.needed), overflow carries.
--     A bar gives its Strength and XP per KIT rep of 1.5 s (both doubled once by the `strong`
--     pass). The server completes a rep every 0.6 s, worth exactly Strength.pace = 2/5 of that
--     (phase 12, "Fast reps, kit pacing"): the fifths that are not a whole point yet are saved in
--     `gym.carryS` / `gym.carryX` (0..4, missing = 0). Strength.paced, only ever called by
--     GymSession on the server's clock. Slams give neither.
--   * The slam bar is cosmetic: its tier follows Strength (Strength.slam, the Catalog thresholds).
--   * Cosmic ranks (toggle Config.cosmicTest()): `profile.cosmicStage` 0..3, bought with cash at a
--     recorded best landed depth (`profile.bestLanded`): Profile.buyCosmic. Toggle off: rank 0.
--     They multiply income only and never touch reach.
--   * A lift fishes the deepest zone its landing depth reaches, or an earlier unlocked zone the
--     player picked (`profile.zoneChoice`, nil = deepest); a picked zone is fished near its bottom.
--   * Income: every active creature earns Cash.rate(id, size, mutation, cosmic rank), recalculated
--     whenever it is needed, never frozen; the tank earns Cash.total (x2 once with `rich`).
--   * ONE EARNINGS ROLL PER FISH (phase 12, the owner's Ocean-Economy kit). A committed catch (a
--     tank slot, `pendingCatch`) carries `yieldPct` (100, 115, 130, 150, 175, 200, 250, 300 or 400)
--     and `catchMeters` (the validated landing of that catch in whole metres, nil = unknown). They
--     are written once, when the catch is committed (LiftService: Cash.stampNew = Income.stampNew),
--     and never recalculated: showing, docking, carrying, replacing, swapping, pinning, saving, a
--     rejoin, a deeper or shallower later landing and a settlement all read the saved record.
--     Every money path goes through Cash.rate(id, size, mutation, Cosmic rank, yieldPct,
--     catchMeters): rateOf / slotRate / totalRate, the Release / Sell / Replace payouts, the
--     snapshot rows. Only a Void catch has a depth factor (x2 per 50,000 m from 100,000 m).
--     A save from before (schema 4) gets yieldPct 100 without a roll and no catchMeters
--     (Profile.migrateSpecimens); a malformed specimen record fails Profile.restore, so the Store
--     reports it and leaves the stored save untouched.
--   * "rig" / "station" are old names of the pull-up bar: stationInfo / nextStation / stationAt /
--     stationCount and the rig* aliases describe the PURCHASED bar and the next one to buy.
--
-- Phase 5 (Lucky Shop, saving):
--   * The whole profile is plain data (numbers, strings, booleans, tables with string keys or
--     arrays) because Store writes it to the data store as it is. Never put anything else in it.
--     `lastAccrue` is a session clock: Profile.restore resets it after a load.
--   * Luck (phase 9): L = (base + food bonus) x (1.5 on a Perfect) x (2 with Royal Feast), base = 2
--     or 5 with the Aurora Pearl: Profile.luck. Depth adds no luck. The roll itself is LuckyOdds
--     (see LiftService).
--   * `profile.LuckyShop` is the Lucky Shop kit's bucket { charges, minis, receipts, last }: only
--     LuckyShopServer writes it, inside Store.atomic. `profile.cashReceipts` is the same idea for
--     cash packs. `profile.serial` is the last boosted-slam serial handed out (only ever rises).
--   * `profile.pendingCatch` = a committed catch that has not been docked or released yet; it is
--     saved, so a catch (above all a paid one) survives a disconnect: Profile.settlePending.
--   * Passes (`profile.passes`): strong = 2x Strength per rep, rich = 2x tank income, sweep = AUTO
--     lift allowed, space = +3 tank slots. Trails and Mini Buddies are cosmetic only.

local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local LuckyOdds = require(Ocean:WaitForChild("LuckyOdds"))
local Cash = require(Ocean:WaitForChild("Cash"))
local BigCash = Cash.BigCash
local Income = Cash.Income
local Strength = Cash.Strength -- the kit's gym maths: bars, slam, reach, needed, gain, complete
local BaitCatalog = require(script.Parent.BaitCatalog) -- the 12 permanent baits of the Bait Shop (the owner's Bait-and-Fish kit)
local BaitService = require(script.Parent.BaitService) -- the kit's service: Profile uses its Migrate / SparseHistory (the one bag migration) only
local RoyalFeast = require(script.Parent.RoyalFeast) -- the Royal Feast pass: id, design price
local GymSession = require(script.Parent.GymSession) -- the kit's gym session: Profile uses its initialize (validation) only
local BARS = Strength.bars -- the 20 pull-up bars (phase 30: + the five Frontier-Gym bars): { id, name, price (digit string), strength, xp }
-- (phase 22) the ONE source of a creature's VISUAL length (shared, presentation math only): the
-- "largest" record. Looked up lazily; a folder without it (an old test sandbox) has no length.
local sizingModule = nil
local function Sizing()
	if sizingModule == nil then
		sizingModule = false
		local found = Ocean:FindFirstChild("CreatureSizing")
		if not found then
			local live = game:GetService("ReplicatedStorage"):FindFirstChild("Ocean")
			found = live and live:FindFirstChild("CreatureSizing") or nil
		end
		if found then
			local ok, module = pcall(require, found)
			if ok and type(module) == "table" and type(module.span) == "function" then
				sizingModule = module
			end
		end
	end
	return sizingModule or nil
end

local T = Config.tuning

local Profile = {}

Profile.SCHEMA = 6 -- `profile.schema`: 2 = big cash (digit strings), Cosmic ranks, variants; 3 = the manual gym (`gym`); 4 = the Bait Shop bag (`bait`), `aurora`; 5 = one earnings roll per fish (`yieldPct`, `catchMeters` on every slot and on `pendingCatch`); 6 = permanent bait (`bait.version` 2, `bait.owned`) and a rarity on every copy (`tierName`, `tier`; `depthVersion` 2 on copies caught since)
Profile.MAX_STRENGTH = 5e6 -- clamp used by the Studio preview tool only (the game itself has no Strength cap below the kit's exact-integer bound)
Profile.MAX_GYM_LEVEL = 1e7 -- clamp used by the Studio preview tool only (the training level has no upper end; phase 12: was 1e9, but the kit's level curve 120 + 80 (L - 1) + 4 (L - 7)^2 is an exact whole number only up to about level 47,400,000, and Strength.needed refuses anything beyond)
Profile.MAX_COINS = 2 ^ 53 - 1 -- Studio preview: clamp of a NUMBER handed to setCoins (a digit string is exact)
Profile.MAX_COIN_DIGITS = 100 -- Studio preview: longest digit string setCoins takes (BigCash holds 120)
local MAX_ELAPSED_MS = 2592000000 -- one settlement never covers more than 30 days

-- catalogues (ordered). The fallbacks keep this module loadable next to an incomplete Config.
-- the 12 permanent baits of the Bait Shop: { id, index, name, stage, depth, zone, zoneId, price, permanent, bonus, .. }
local FOODS = BaitCatalog
local foodById = {}
for _, food in ipairs(FOODS) do
	foodById[food.id] = food
end
local BASE_LUCK = LuckyOdds.BASE -- 2
local AURORA_LUCK = LuckyOdds.AURORA -- 5
local AURORA_PRICE = (type(T.aurora) == "table" and T.aurora.price) or "500"
local AURORA_NAME = (type(T.aurora) == "table" and T.aurora.name) or "Aurora Pearl"
Profile.MAX_LANDED = 1e9 -- clamp used by the Studio preview tool only
local TRAILS = T.trails
if type(TRAILS) ~= "table" then
	TRAILS = {}
end
local trailById = {}
for _, trail in ipairs(TRAILS) do
	trailById[trail.id] = trail
end
local MONEY = T.monetization
if type(MONEY) ~= "table" then
	MONEY = {}
end
local PASS_KEYS = { "strong", "rich", "sweep", "space" }
local CASH_FACTOR = tonumber(MONEY.cashFactor) or 2
local EXTRA_SLOTS = tonumber(MONEY.extraSlots) or 3
Profile.PASS_KEYS = PASS_KEYS
local LEVELS = Config.levels
if type(LEVELS) ~= "table" or #LEVELS == 0 then
	LEVELS = {
		{ level = 1, at = 0, xp = T.training.gain or 1, price = 0, pull = T.training.name or "Pull-up bar", slam = "Barbell", impact = "Ripples" },
	}
end
local ZONES = T.zones
if type(ZONES) ~= "table" or #ZONES == 0 then
	ZONES = { { id = "Shallows", name = "Shallows", depth = 0, rate = 1, playable = true } }
end

----------------------------------------------------------------------------------------
-- small validators (also used by LiftService)
----------------------------------------------------------------------------------------
function Profile.isFinite(x)
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

function Profile.isInteger(x)
	return Profile.isFinite(x) and x == math.floor(x)
end

local isFinite = Profile.isFinite
local isInteger = Profile.isInteger

local function validSlot(profile, slotIndex)
	return isInteger(slotIndex) and slotIndex >= 1 and slotIndex <= #profile.slots
end

local function deepCopy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = deepCopy(v)
	end
	return out
end

local function hasPass(profile, key)
	return type(profile.passes) == "table" and profile.passes[key] == true
end

local function speciesRecord(speciesId)
	if type(speciesId) ~= "string" then
		return nil
	end
	return Config.species[speciesId]
end

local isCash = BigCash.valid

-- add an exact amount (a digit string) to the wallet
local function credit(profile, amount)
	profile.coins = BigCash.add(profile.coins, amount)
end

-- the price of a catalogue record as a digit string, or nil when the data is unusable
local function priceOf(rec)
	local price = rec.price
	if not isCash(price) then
		return nil
	end
	return price
end

local SIZE_OK, MUTATION_OK = {}, {}
for _, name in ipairs(Cash.sizes) do
	SIZE_OK[name] = true
end
for _, name in ipairs(Cash.mutations) do
	MUTATION_OK[name] = true
end
local function sizeOf(value)
	return SIZE_OK[value] and value or "Standard"
end
local function mutationOf(value)
	return MUTATION_OK[value] and value or "Natural"
end
-- (phase 12) the saved earnings roll of a specimen: one of the kit's nine (100 .. 400); a record
-- without one (made before the roll existed, a Studio fill) is the neutral 100
local function yieldOf(value)
	return Cash.validYield(value) and value or 100
end
-- (phase 12) the saved landing of a specimen: whole metres inside that creature's own biome, else
-- nil = unknown (a neutral depth factor)
local function metersOf(speciesId, value)
	if value ~= nil and Cash.validMeters(speciesId, value) then
		return value
	end
	return nil
end

-- the Cosmic rank that counts: the saved one while the Cosmic test is on, else 0 for everyone
local function stageOf(profile)
	if not Config.cosmicTest() then
		return 0
	end
	local stage = profile.cosmicStage
	if stage == 1 or stage == 2 or stage == 3 then
		return stage
	end
	return 0
end

-- the saved Cosmic rank 0..3 (whatever the toggle says)
local function savedStage(profile)
	local stage = profile.cosmicStage
	if stage == 1 or stage == 2 or stage == 3 then
		return stage
	end
	return 0
end

-- the Bait Shop bag of a new profile (the kit's version 2: permanent ownership, no quantities)
local function newBag()
	return { version = 2, owned = {}, equipped = nil, feast = false, slamSerial = 0, lastPurchase = nil, lastSlam = nil }
end

-- the bag of a profile: what was saved, or (for a table that has none) an empty one, read only
local NO_BAG = table.freeze({ version = 2, owned = table.freeze({}), feast = false, slamSerial = 0 })
local function bagOf(profile)
	local bag = profile.bait
	if type(bag) == "table" and type(bag.owned) == "table" then
		return bag
	end
	return NO_BAG
end

-- the bag, created when the profile has none (mutating callers). A bag that is still in the old
-- shape (stock / portions) is converted by the kit's one rule, never replaced by an empty one.
local function ensureBag(profile)
	if type(profile.bait) == "table" and type(profile.bait.owned) ~= "table" then
		BaitService.Migrate(profile, BaitService.SparseHistory(profile))
	end
	if type(profile.bait) ~= "table" or type(profile.bait.owned) ~= "table" then
		profile.bait = newBag()
	end
	return profile.bait
end

-- the highest CONFIRMED landing in whole metres (0 for a new player)
local function landedOf(profile)
	local best = profile.bestLanded
	if isFinite(best) and best > 0 then
		return math.floor(best)
	end
	return 0
end

-- a food is unlocked for good by a confirmed landing at its depth (training ahead never unlocks)
local function foodUnlocked(profile, food)
	return landedOf(profile) >= food.depth
end

-- is this bait owned (bought once, for good)?
local function ownedOf(profile, id)
	return bagOf(profile).owned[id] == true
end

-- the bait on the chain: its catalogue row, or nil (a bare chain, or a selection that is not owned).
-- Ownership and the selection do not depend on the depth record, the pass or the policy.
local function equippedFood(profile)
	local food = foodById[bagOf(profile).equipped]
	if food and ownedOf(profile, food.id) then
		return food
	end
	return nil
end

-- what the server knows about the player's paid-odds rights (the snapshot extras / LiftService):
-- eligible (policy: paid random items allowed), owned (Royal Feast ownership confirmed AND eligible)
local function modsOf(mods)
	if type(mods) ~= "table" then
		return false, false
	end
	local eligible = mods.baitEligible == true
	return eligible, eligible and mods.feastOwned == true
end

-- tier 1..15 of the SLAM BAR a Strength shows: the kit's Strength.slam (the same thresholds as
-- Catalog.levelForStrength, which answers for anything that is not a whole Strength). Cosmetic.
local function slamOf(strength)
	if isInteger(strength) and strength >= 0 then
		local ok, row = pcall(Strength.slam, strength)
		if ok and type(row) == "table" and LEVELS[row.tier] then
			return row.tier
		end
	end
	local level = 1
	if isFinite(strength) then
		for i = #LEVELS, 2, -1 do
			if strength >= LEVELS[i].at then
				level = i
				break
			end
		end
	end
	return level
end

-- the gym state of a profile, { schema = 1, barId, level, xp, carryS, carryX }: what was saved, or
-- (for a table that has none, which a loaded profile never is) the free bar at level 1 without
-- changing anything
local NO_GYM = table.freeze({ schema = 1, barId = 1, level = 1, xp = 0, carryS = 0, carryX = 0 })
local function gymOf(profile)
	local gym = profile.gym
	if
		type(gym) == "table"
		and isInteger(gym.barId)
		and BARS[gym.barId]
		and isInteger(gym.level)
		and gym.level >= 1
		and isInteger(gym.xp)
		and gym.xp >= 0
	then
		return gym
	end
	return NO_GYM
end

-- the saved rep carry of a gym table, in fifths (Strength.pace.den): carryS, carryX, each a whole
-- number 0..4 (a missing field is 0)
local function carryOf(gym)
	local den = Strength.pace.den
	local carryS, carryX = gym.carryS, gym.carryX
	if not (isInteger(carryS) and carryS >= 0 and carryS < den) then
		carryS = 0
	end
	if not (isInteger(carryX) and carryX >= 0 and carryX < den) then
		carryX = 0
	end
	return carryS, carryX
end

-- the PURCHASED pull-up bar 1..15: only a confirmed purchase changes it (never Strength, XP, the
-- level or cash)
local function barOf(profile)
	return gymOf(profile).barId
end

-- 1 or 2: what the `strong` pass multiplies both gains of a rep by, once
local function workout(profile)
	return hasPass(profile, "strong") and 2 or 1
end

-- Strength and XP one KIT rep (1.5 s of training) gives on bar `barId` with a x`multiplier` workout
-- (Strength.gain). A rep of the server (0.6 s) is worth Strength.pace = 2/5 of it.
local function gainsOf(barId, multiplier)
	local ok, strength, xp = pcall(Strength.gain, barId, multiplier)
	if ok then
		return strength, xp
	end
	return BARS[1].strength * multiplier, BARS[1].xp * multiplier
end

-- Strength and XP one minute of training gives on bar `barId` (Strength.perMinute: 40 kit reps)
local function perMinuteOf(barId, multiplier)
	local ok, strength, xp = pcall(Strength.perMinute, barId, multiplier)
	if ok then
		return strength, xp
	end
	return BARS[1].strength * multiplier * 40, BARS[1].xp * multiplier * 40
end

-- XP a training level needs (Strength.needed: 120 + 80 x (level - 1) + 4 x max(0, level - 7)^2)
local function neededFor(level)
	local ok, needed = pcall(Strength.needed, level)
	if ok then
		return needed
	end
	return 120
end

-- a bar as the snapshot's `station` shows it: `level` / `tier` = the bar id, `xp` = XP per kit rep,
-- `gain` = Strength per kit rep (1.5 s of training; both with a x`multiplier` workout)
local function stationRecord(barId, multiplier)
	local strength, xp = gainsOf(barId, multiplier)
	return {
		level = barId,
		name = BARS[barId].name,
		xp = xp,
		tier = barId,
		gain = strength,
	}
end

-- exact reps OF THE SERVER (one every Strength.repSeconds, each worth Strength.pace of a kit rep)
-- from `strength` until `target` Strength is reached at `gain` Strength per kit rep, with `carry`
-- fifths already held (gym.carryS; nil = 0): the smallest n with carry + n x gain x num >= need x den
local function repsTo(strength, target, gain, carry)
	if not isInteger(strength) or strength < 0 or not isFinite(target) or not isFinite(gain) or gain < 1 then
		return 0
	end
	if target <= strength then
		return 0
	end
	local pace = Strength.pace
	local held = (isInteger(carry) and carry >= 0 and carry < pace.den) and carry or 0
	local need = math.ceil(target) - strength
	return math.ceil((need * pace.den - held) / (gain * pace.num))
end

local function zoneRecord(index)
	local zone = ZONES[index]
	return { index = index, id = zone.id, name = zone.name, depth = zone.depth }
end

-- a specimen's own uid: `extra.uid` (handed out when it was caught) or a new one
local function takeUid(profile, extra)
	local uid = type(extra) == "table" and extra.uid or nil
	if isInteger(uid) and uid >= 1 then
		if uid >= profile.nextUid then
			profile.nextUid = uid + 1
		end
		return uid
	end
	uid = profile.nextUid
	profile.nextUid = uid + 1
	return uid
end

-- is the specimen `extra.uid` already in the tank? (the same specimen never sits in two slots)
local function uidDocked(profile, extra)
	local uid = type(extra) == "table" and extra.uid or nil
	if uid == nil then
		return false
	end
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot and slot.uid == uid then
			return true
		end
	end
	return false
end

-- The COPY fields of a specimen record (a resolved catch, a pending catch, a tank slot), validated
-- and copied: nothing is rolled, recalculated or invented here.
--   * a copy made since phase 17 (`depthVersion` 2 with a known rarity and a landing inside its
--     species' biome): its own rolled rarity (`tierName`, `tier` 1..6), `stage`, `catchMeters`, the
--     kit's caption and its flags, exactly as resolved;
--   * anything else is an OLD copy: the rarity its species had before phase 17 as its label
--     (Cash.legacyTier) and no version, so its rate stays the historical one.
-- (phase 20) `poolSize`: the number of equally likely species the copy was rolled among (only on a copy
-- rolled among nine with the expansion on; absent = six)
local COPY_EXTRAS = { "catchSerial", "oddsText", "variantWeight", "variantTotal", "multiplier", "baitId", "feast", "route", "preview", "outOfPool", "gift", "poolSize" }
local function copyOf(species, record)
	record = type(record) == "table" and record or {}
	local rank = record.evolution
	local paid = record.paid == true or record.paidDerived == true or nil
	local out = {
		size = sizeOf(record.size),
		mutation = mutationOf(record.mutation),
		paid = paid, -- preserve the game's original trade/gift restriction after fusion
		paidDerived = paid,
		evolution = isInteger(rank) and rank >= 1 and rank <= 4 and rank or nil,
		yieldPct = yieldOf(record.yieldPct), -- (phase 12) the saved earnings roll of THIS copy: copied, never rolled here
	}
	local name = Cash.tierName(record.tierName)
	-- (phase 28) the map the copy was caught on: 3 (every catch since Beyond Cosmic), 2, or nil = the
	-- original map (kept as saved; its landing is checked on that map, Cash.validMeters)
	local map = record.mapVersion
	if map ~= nil and map ~= 2 and map ~= Cash.currentMap then
		map = false -- an unknown map: not a valid current copy
	end
	if record.depthVersion == 2 and name and map ~= false and record.catchMeters ~= nil and Cash.validMeters(species.id, record.catchMeters, map) then
		out.depthVersion = 2
		out.mapVersion = map
		out.tierName, out.tier = name, Cash.tierIndex[name] -- the COPY's rolled rarity
		out.stage = Cash.stageOf(species.id)
		out.catchMeters = record.catchMeters
		for _, key in ipairs(COPY_EXTRAS) do
			local value = record[key]
			if type(value) == "string" or type(value) == "boolean" or (type(value) == "number" and isFinite(value)) then
				out[key] = value
			end
		end
	else
		local legacyName, legacyIndex = Cash.legacyTier(species.id)
		out.tierName, out.tier = legacyName, legacyIndex or species.tier -- the label of an old copy
		out.catchMeters = metersOf(species.id, record.catchMeters) -- (phase 12) the landing it was caught at, nil = unknown
	end
	return out
end

-- a tank record. No rate is stored: income is recalculated from the saved copy and the Cosmic rank.
local function makeEntry(profile, species, extra)
	local entry = copyOf(species, extra)
	entry.uid = takeUid(profile, extra)
	entry.speciesId = species.id
	entry.name = species.name
	entry.pinned = false
	return entry
end

-- The pending-catch record of a resolved catch `fish` (CatchMath.resolve / forBaitService /
-- firstKoi): its copy fields, species and uid, plus `extra` (serial / baitSerial / boosted / paid).
function Profile.pendingFrom(fish, extra)
	local species = speciesRecord(type(fish) == "table" and (fish.speciesId or fish.id) or nil)
	if not species then
		return nil
	end
	local pending = copyOf(species, fish)
	pending.speciesId = species.id
	pending.uid = fish.uid
	if type(extra) == "table" then
		for key, value in pairs(extra) do
			pending[key] = value
		end
	end
	return pending
end

-- Studio preview / tests: the copy fields of a made-up v2 copy of a species at a rarity (default:
-- the species' legacy tier), stamped at the entry depth of its own biome, Standard / Natural / 100 %
-- unless `extra` = { size, mutation, yieldPct, tier } says otherwise. No cash, no roll.
function Profile.previewCopy(speciesId, extra)
	local species = speciesRecord(speciesId)
	if not species then
		return nil
	end
	extra = type(extra) == "table" and extra or {}
	local stage = Cash.stageOf(species.id)
	-- (phase 20) a new species has no legacy tier: Common unless a rarity is given
	local name = Cash.tierName(extra.tier or extra.tierName) or Cash.legacyTier(species.id) or "Common"
	local out = copyOf(species, {
		size = extra.size, mutation = extra.mutation, yieldPct = extra.yieldPct,
		evolution = extra.evolution,
		depthVersion = 2, mapVersion = Cash.currentMap, tierName = name, catchMeters = Cash.Pools.zones[stage].start, preview = true,
	})
	out.uid = extra.uid
	return out
end

----------------------------------------------------------------------------------------
-- (phase 22) personal records and the featured animal: READ-ONLY OBSERVATIONS of saved copies.
-- Nothing here changes money, odds, Strength or a saved trait, and nothing is ever rolled.
--   profile.records = {
--     largest     = { uid, speciesId, tier, tierName, size, mutation, length (studs), at, backfilled } | nil
--     richest     = { uid, speciesId, tier, tierName, size, mutation, rate (digit string $/s), at, backfilled } | nil
--     deepest     = { uid, speciesId, tier, tierName, size, mutation, meters (whole), at, backfilled } | nil
--     firstSecret = { uid, speciesId, tier = 6, tierName, size, mutation, at, backfilled } | nil
--     biomes      = { bool x #zones } (dense; [stage] = true: that biome's CURRENT pool all caught)
--     favourite   = "largest" | "richest" | "deepest" | "firstSecret" | "biomes" | nil }
--   * "largest" = the copy's VISUAL length (ReplicatedStorage.Ocean.CreatureSizing: natural span x
--     visual size factor x mild rarity factor), never its income size factor; "richest" = the copy's
--     own rate when it was caught (Profile.specimenRate, exact BigCash compare); "deepest" = its
--     catchMeters; "firstSecret" = the first copy with tier 6; a biome = every species of its
--     current pool (Config.poolOf) in the catch log.
--   * A record changes only when a copy is STRICTLY greater (ties keep the older one); records
--     never shrink; `at` = os.time() of the catch (nil when back-filled).
--   * `uid` is the copy's uid of this session (uids are handed out again at every load: Profile.restore
--     remaps it to the copy's new uid while the copy is in the tank or pending, else nil).
--   * profile.recordsVersion = 1: the ONE back-fill of an old save is done (Profile.backfillRecords).
--   * profile.featured = uid | nil: a copy in the tank (cleared when it leaves the tank).
----------------------------------------------------------------------------------------
Profile.RECORDS_VERSION = 1
Profile.RECORD_KEYS = { "largest", "richest", "deepest", "firstSecret", "biomes" } -- what `favourite` may name
local RECORD_KEY = { largest = true, richest = true, deepest = true, firstSecret = true, biomes = true }
local LENGTH_EPSILON = 1e-9 -- studs: a length must beat the record by more than this (a tie keeps the older copy)
local SECRET_TIER = 6

local function stageCount()
	return #ZONES
end

function Profile.newRecords()
	local biomes = {}
	for i = 1, stageCount() do
		biomes[i] = false
	end
	return { biomes = biomes }
end

-- the profile's records table (made / repaired in place: biomes is always the dense array)
local function recordsOf(profile)
	local records = profile.records
	if type(records) ~= "table" then
		records = Profile.newRecords()
		profile.records = records
	end
	if type(records.biomes) ~= "table" then
		records.biomes = Profile.newRecords().biomes
	end
	for i = 1, stageCount() do
		records.biomes[i] = records.biomes[i] == true
	end
	return records
end

-- the visual length in studs of a copy (CreatureSizing.span(id, size, rarity)), or nil
function Profile.recordLength(copy)
	local sizing = Sizing()
	if not sizing or type(copy) ~= "table" or not speciesRecord(copy.speciesId) then
		return nil
	end
	local ok, length = pcall(sizing.span, copy.speciesId, sizeOf(copy.size), copy.tierName or copy.tier)
	if ok and isFinite(length) and length > 0 then
		return length
	end
	return nil
end

-- every species of the biome `stage`'s CURRENT pool (6, or 9 with the expansion on) is in the log
local function biomeComplete(profile, stage)
	local zone = ZONES[stage]
	if not zone then
		return false
	end
	local pool = Config.poolOf and Config.poolOf(zone.id) or Config.creatures[zone.id]
	if type(pool) ~= "table" or #pool == 0 then
		return false
	end
	for _, rec in ipairs(pool) do
		local count = profile.log[rec.id]
		if not (isInteger(count) and count >= 1) then
			return false
		end
	end
	return true
end

-- the biome stage of a species, or nil
local function stageOfSpecies(speciesId)
	local ok, stage = pcall(Cash.stageOf, speciesId)
	if ok and isInteger(stage) and ZONES[stage] then
		return stage
	end
	local species = speciesRecord(speciesId)
	return species and LuckyOdds.StageOf and LuckyOdds.StageOf(species.zone) or nil
end

-- a record entry of a copy (its identity and traits; the measure is added by the caller)
local function recordEntry(copy, at, backfilled)
	return {
		uid = isInteger(copy.uid) and copy.uid or nil,
		speciesId = copy.speciesId,
		tier = copy.tier,
		tierName = copy.tierName or Cash.tierNames[copy.tier],
		size = sizeOf(copy.size),
		mutation = mutationOf(copy.mutation),
		at = (not backfilled and isFinite(at)) and math.floor(at) or nil,
		backfilled = backfilled == true or nil,
	}
end

-- compare one copy with the largest / richest / deepest / firstSecret records; returns the keys it
-- beat (an empty record is filled silently: nothing was beaten) and the entries it replaced
local function considerCopy(profile, records, copy, at, backfilled, listed, before)
	if type(copy) ~= "table" or not speciesRecord(copy.speciesId) then
		return
	end
	local length = Profile.recordLength(copy)
	if length then
		local old = records.largest
		if type(old) ~= "table" or not isFinite(old.length) or length > old.length + LENGTH_EPSILON then
			local entry = recordEntry(copy, at, backfilled)
			entry.length = length
			records.largest = entry
			if type(old) == "table" and isFinite(old.length) then
				table.insert(listed, "largest")
				before.largest = old
			end
		end
	end
	local rate = Profile.specimenRate(profile, copy, copy.speciesId)
	if isCash(rate) and rate ~= "0" then
		local old = records.richest
		local oldOk = type(old) == "table" and isCash(old.rate)
		if not oldOk or BigCash.compare(rate, old.rate) > 0 then
			local entry = recordEntry(copy, at, backfilled)
			entry.rate = rate
			records.richest = entry
			if oldOk then
				table.insert(listed, "richest")
				before.richest = old
			end
		end
	end
	local meters = copy.catchMeters
	if isInteger(meters) and meters >= 0 then
		local old = records.deepest
		local oldOk = type(old) == "table" and isInteger(old.meters)
		if not oldOk or meters > old.meters then
			local entry = recordEntry(copy, at, backfilled)
			entry.meters = meters
			records.deepest = entry
			if oldOk then
				table.insert(listed, "deepest")
				before.deepest = old
			end
		end
	end
	if copy.tier == SECRET_TIER and type(records.firstSecret) ~= "table" then
		records.firstSecret = recordEntry(copy, at, backfilled)
		table.insert(listed, "firstSecret")
	end
end

-- A copy was just caught (every route; called once per committed catch, after Profile.recordCatch):
-- the records it sets. `copy` = the saved copy (profile.pendingCatch), `at` = os.time().
-- Returns newRecords (array of "largest" | "richest" | "deepest" | "firstSecret" | "biome", in that
-- order) | nil, recordsBefore ({ [key] = the beaten entry }) | nil, biomeCompleted (stage) | nil.
function Profile.noteCatch(profile, copy, at)
	local records = recordsOf(profile)
	if type(copy) ~= "table" or not speciesRecord(copy.speciesId) then
		return nil, nil, nil
	end
	local listed, before = {}, {}
	considerCopy(profile, records, copy, at, false, listed, before)
	local completed = nil
	local stage = stageOfSpecies(copy.speciesId)
	-- "biome": THIS catch (its species' first) completed its biome's current pool
	if stage and profile.log[copy.speciesId] == 1 and biomeComplete(profile, stage) then
		records.biomes[stage] = true
		table.insert(listed, "biome")
		completed = stage
	end
	return (#listed > 0) and listed or nil, next(before) ~= nil and before or nil, completed
end

-- The ONE back-fill of an old save (records start empty): from the copies the save holds (tank,
-- pending catch) with their saved traits, and the catch log for the biomes. Never rerolls, never
-- invents a moment (`at` stays nil, `backfilled` = true). Idempotent: done once
-- (profile.recordsVersion), and a second run changes nothing. Returns whether it ran.
function Profile.backfillRecords(profile)
	if profile.recordsVersion == Profile.RECORDS_VERSION then
		recordsOf(profile)
		return false
	end
	local records = recordsOf(profile)
	local copies = {}
	for i = 1, #profile.slots do
		if profile.slots[i] then
			table.insert(copies, profile.slots[i])
		end
	end
	if type(profile.pendingCatch) == "table" then
		table.insert(copies, profile.pendingCatch)
	end
	-- the first Secret: the lowest saved catchSerial (copies without one after, in tank order)
	local secrets = {}
	for order, copy in ipairs(copies) do
		if copy.tier == SECRET_TIER then
			table.insert(secrets, { copy = copy, serial = isInteger(copy.catchSerial) and copy.catchSerial or math.huge, order = order })
		end
	end
	table.sort(secrets, function(a, b)
		if a.serial ~= b.serial then
			return a.serial < b.serial
		end
		return a.order < b.order
	end)
	if secrets[1] and type(records.firstSecret) ~= "table" then
		records.firstSecret = recordEntry(secrets[1].copy, nil, true)
	end
	for _, copy in ipairs(copies) do
		considerCopy(profile, records, copy, nil, true, {}, {})
	end
	for stage = 1, stageCount() do
		if biomeComplete(profile, stage) then
			records.biomes[stage] = true
		end
	end
	profile.recordsVersion = Profile.RECORDS_VERSION
	return true
end

-- the slot index of the copy `uid` in the tank, or nil
local function slotOfUid(profile, uid)
	if not isInteger(uid) then
		return nil
	end
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot and slot.uid == uid then
			return i
		end
	end
	return nil
end

-- the featured copy's uid while it is in the tank (else nil); nothing is changed
function Profile.featuredUid(profile)
	local uid = profile.featured
	if slotOfUid(profile, uid) then
		return uid
	end
	return nil
end

-- the featured copy left the tank (sold, replaced, swapped, reset): forget it. Returns whether it changed.
function Profile.checkFeatured(profile)
	if profile.featured ~= nil and not slotOfUid(profile, profile.featured) then
		profile.featured = nil
		return true
	end
	return false
end

-- Showcase "feature": uid of a copy in the tank, or nil for none.
-- success: true, nil, slotIndex | nil      failure: false, "BadArguments" | "NotInTank"
function Profile.setFeatured(profile, uid)
	if uid == nil then
		profile.featured = nil
		return true, nil, nil
	end
	if not (isInteger(uid) and uid >= 1) then
		return false, "BadArguments"
	end
	local slot = slotOfUid(profile, uid)
	if not slot then
		return false, "NotInTank"
	end
	profile.featured = uid
	return true, nil, slot
end

-- does the record `key` exist (biomes: at least one complete biome)?
local function recordExists(records, key)
	if key == "biomes" then
		for _, done in ipairs(records.biomes) do
			if done == true then
				return true
			end
		end
		return false
	end
	return type(records[key]) == "table"
end

-- Showcase "favourite": a record key, or nil for none.
-- success: true      failure: false, "BadArguments" | "UnknownKey" | "NoRecord"
function Profile.setFavourite(profile, key)
	local records = recordsOf(profile)
	if key == nil then
		records.favourite = nil
		return true
	end
	if type(key) ~= "string" then
		return false, "BadArguments"
	end
	if not RECORD_KEY[key] then
		return false, "UnknownKey"
	end
	if not recordExists(records, key) then
		return false, "NoRecord"
	end
	records.favourite = key
	return true
end

-- a copy of the records for a payload (snapshot.records, Result.records)
function Profile.recordsView(profile)
	return deepCopy(recordsOf(profile))
end

local PLAQUE_TITLES = { largest = "LARGEST CATCH", richest = "TOP EARNER", deepest = "DEEPEST CATCH", firstSecret = "FIRST SECRET", biomes = "BIOMES COMPLETE" }

local function plaqueCommas(n)
	local digits = string.format("%d", math.floor(n + 0.5))
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return out
end

-- The plot plaque of the favourite record (decision 3), or nil when none is chosen / it does not exist:
-- { key, title, text, speciesId | nil, tier | nil, tierName | nil, owner }
function Profile.plaque(profile, owner)
	local records = recordsOf(profile)
	local key = records.favourite
	if not RECORD_KEY[key] or not recordExists(records, key) then
		return nil
	end
	local plaque = { key = key, title = PLAQUE_TITLES[key], owner = type(owner) == "string" and owner or nil }
	if key == "biomes" then
		local done = 0
		for _, complete in ipairs(records.biomes) do
			if complete == true then
				done = done + 1
			end
		end
		plaque.text = string.format("%d of %d biomes", done, stageCount())
		return plaque
	end
	local entry = records[key]
	local species = speciesRecord(entry.speciesId)
	local name = species and species.name or tostring(entry.speciesId)
	local rarity = type(entry.tierName) == "string" and entry.tierName or Cash.tierNames[entry.tier] or ""
	local label = rarity ~= "" and (rarity .. " " .. name) or name
	plaque.speciesId = entry.speciesId
	plaque.tier = entry.tier
	plaque.tierName = entry.tierName
	if key == "largest" then
		plaque.text = string.format("%s · %.1f studs", label, entry.length)
	elseif key == "richest" then
		local ok, short = pcall(BigCash.short, entry.rate)
		plaque.text = string.format("%s · $%s/s", label, ok and short or tostring(entry.rate))
	elseif key == "deepest" then
		plaque.text = string.format("%s · %s m", label, plaqueCommas(entry.meters))
	else
		plaque.text = label
	end
	return plaque
end

-- a saved record entry, validated (Profile.restore); `uidMap` = [saved uid] = this session's uid
local function savedRecordEntry(value, measure, uidMap)
	if type(value) ~= "table" or not speciesRecord(value.speciesId) then
		return nil
	end
	local tierName = Cash.tierName(value.tierName or value.tier)
	if not tierName then
		return nil
	end
	local entry = {
		uid = isInteger(value.uid) and uidMap[value.uid] or nil,
		speciesId = value.speciesId,
		tier = Cash.tierIndex[tierName],
		tierName = tierName,
		size = sizeOf(value.size),
		mutation = mutationOf(value.mutation),
		at = isFinite(value.at) and math.floor(value.at) or nil,
		backfilled = value.backfilled == true or nil,
	}
	if measure == "length" then
		if not (isFinite(value.length) and value.length > 0) then
			return nil
		end
		entry.length = value.length
	elseif measure == "rate" then
		if not isCash(value.rate) then
			return nil
		end
		entry.rate = value.rate
	elseif measure == "meters" then
		if not (isInteger(value.meters) and value.meters >= 0) then
			return nil
		end
		entry.meters = value.meters
	end
	return entry
end

-- the saved records, validated field by field (unknown or broken entries are dropped, never repaired)
local function savedRecords(data, uidMap)
	local records = Profile.newRecords()
	local saved = data.records
	if type(saved) ~= "table" then
		return records
	end
	records.largest = savedRecordEntry(saved.largest, "length", uidMap)
	records.richest = savedRecordEntry(saved.richest, "rate", uidMap)
	records.deepest = savedRecordEntry(saved.deepest, "meters", uidMap)
	local secret = savedRecordEntry(saved.firstSecret, nil, uidMap)
	if secret and secret.tier == SECRET_TIER then
		records.firstSecret = secret
	end
	if type(saved.biomes) == "table" then
		for key, done in pairs(saved.biomes) do
			local stage = tonumber(key)
			if done == true and isInteger(stage) and stage >= 1 and stage <= stageCount() then
				records.biomes[stage] = true
			end
		end
	end
	if RECORD_KEY[saved.favourite] then
		records.favourite = saved.favourite
	end
	return records
end

----------------------------------------------------------------------------------------
-- construction
----------------------------------------------------------------------------------------
function Profile.new(now)
	if not isFinite(now) then
		now = 0
	end
	local slots = {}
	for i = 1, T.slots do
		slots[i] = false
	end
	return {
		schema = Profile.SCHEMA, -- shape of this table (Profile.migrate brings older saves up to it)
		strength = T.startStrength, -- = XP; only training raises it
		coins = isCash(T.startCoins) and T.startCoins or "0", -- the wallet: whole dollars, a digit string
		milli = 0, -- thousandths of a dollar still owed, 0..999
		aurora = false, -- the Aurora Pearl (a one-time cash upgrade): base luck 5 instead of 2
		bait = newBag(), -- the Bait Shop bag: { version = 2, owned = { [baitId] = true }, equipped = baitId | nil, feast = bool (preference), slamSerial, lastPurchase, lastSlam }
		gym = { schema = 1, barId = 1, level = 1, xp = 0, carryS = 0, carryX = 0 }, -- the gym: the PURCHASED pull-up bar 1..15 (1 is free), the training level (no upper end), the XP inside it, and the rep carry in fifths (0..4: what the 0.6 s reps have earned but not yet paid out as a whole Strength / XP point)
		cosmicStage = 0, -- paid Cosmic rank 0..3 (x1 / x10 / x100 / x1000 on Cosmic Ocean creatures)
		bestLanded = 0, -- highest CONFIRMED landing in whole metres (unlocks the foods; the Cosmic rank test reads it)
		paid = { cosmic = {} }, -- what was paid: cosmic["s<stage>"] = price (digit string), aurora = price
		zoneChoice = nil, -- index of an earlier unlocked zone the player wants to fish, nil = deepest
		passes = { strong = false, rich = false, sweep = false, space = false }, -- game passes owned
		trails = { owned = {}, equipped = nil }, -- lift trails: owned[id] = true, equipped = id | nil
		equippedMini = nil, -- Mini Buddy id following the player, or nil
		LuckyShop = { charges = 0, minis = {}, receipts = {} }, -- the Lucky Shop kit's bucket (+ `last`)
		cashReceipts = {}, -- [purchaseId] = { key, productId, coins (digit string) }: cash packs already granted
		serial = 0, -- last boosted-slam serial handed out
		manualSequence = 0, -- committed ordinary manual catches, independent of numeric tank UIDs
		pendingCatch = nil, -- { speciesId, serial | nil, baitSerial | nil, boosted, paid, uid + the copy fields of a slot }: caught, not yet docked or released
		slots = slots, -- [i] = false | { uid, speciesId, name, pinned, tier (1..6) + tierName: the COPY's rarity, size, mutation, paid, yieldPct, catchMeters | nil, and for a copy caught since phase 17: depthVersion = 2, stage, catchSerial, oddsText, variantWeight, variantTotal, multiplier, baitId, feast, route } (uid: handed out per visit, unique in the profile)
		log = {}, -- [speciesId] = times caught
		catches = 0, -- committed lifts this session
		firstDockDone = false,
		lastAccrue = now,
		nextUid = 1,
		records = Profile.newRecords(), -- (phase 22) personal records: { largest, richest, deepest, firstSecret, biomes = { bool x 12 }, favourite } (see "records" below)
		recordsVersion = Profile.RECORDS_VERSION, -- (phase 22) 1 = the one back-fill of an old save is done (a new profile has nothing to back-fill)
		featured = nil, -- (phase 22) uid of the tank copy that swims nearest the viewing area, nil = none
	}
end

----------------------------------------------------------------------------------------
-- queries (no mutation)
----------------------------------------------------------------------------------------
-- the Cosmic rank that counts for this profile right now (0 while the Cosmic test is off)
function Profile.cosmicStage(profile)
	return stageOf(profile)
end

-- dollars per second of a species AT A RARITY with the given traits for this profile, a digit
-- string ("0" for anything that is not an earning creature): previews and callers that hold the
-- fields. `tier` = the rarity (a name or 1..6); without one the species' legacy tier. A saved copy
-- is Profile.specimenRate.
function Profile.rateOf(profile, speciesId, size, mutation, yieldPct, catchMeters, tier)
	return Cash.rate(speciesId, sizeOf(size), mutationOf(mutation), stageOf(profile), yieldPct, catchMeters, tier) or "0"
end

-- dollars per second of ONE saved copy (a tank slot, a pending catch, a resolved catch): its own
-- species, ITS OWN rarity, size, mutation, saved earnings roll and saved landing (Cash.recordRate).
-- An old copy earns its historical rate. `speciesId` = the species when the record carries none.
-- A record the kit cannot vouch for earns "0" (it is not replaced).
function Profile.specimenRate(profile, record, speciesId)
	if type(record) ~= "table" then
		return "0"
	end
	return Cash.recordRate(record, stageOf(profile), speciesId) or "0"
end

-- dollars per second of the creature in a slot ("0" for an empty slot)
function Profile.slotRate(profile, slotIndex)
	local slot = profile.slots[slotIndex]
	if not slot then
		return "0"
	end
	return Profile.specimenRate(profile, slot)
end

-- dollars per second of the whole tank, a digit string: the sum of the active creatures, then the
-- `rich` pass doubles the sum once
function Profile.totalRate(profile)
	local active = {}
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot then
			table.insert(active, slot) -- the saved copy itself: Cash.total reads its own record
		end
	end
	local rich = hasPass(profile, "rich")
	if CASH_FACTOR == 2 then
		return Cash.total(active, stageOf(profile), rich)
	end
	local total = Cash.total(active, stageOf(profile), false)
	if rich then
		total = BigCash.mulSmall(total, CASH_FACTOR)
	end
	return total
end

-- whole milliseconds of the session clock at the last settlement
local function lastMs(profile)
	local last = profile.lastAccrue
	if not isFinite(last) then
		return 0
	end
	return math.ceil(last * 1000 - 1e-6)
end

-- whole milliseconds earned between the last settlement and `now` (never negative, bounded)
local function elapsedMs(profile, now)
	local elapsed = math.floor(now * 1000) - lastMs(profile)
	if elapsed <= 0 then
		return 0
	end
	return math.min(elapsed, MAX_ELAPSED_MS)
end

-- the exact wallet at `now` without changing the profile: coins (digit string), milli (0..999)
function Profile.walletAt(profile, now)
	local coins, milli = profile.coins, profile.milli
	if isFinite(now) then
		local elapsed = elapsedMs(profile, now)
		if elapsed > 0 then
			local ok, newCoins, newMilli = pcall(Cash.settle, coins, Profile.totalRate(profile), elapsed, milli)
			if ok then
				coins, milli = newCoins, newMilli
			end
		end
	end
	return coins, milli
end
Profile.coinsAt = Profile.walletAt -- the old name

-- can the wallet pay `price` (a digit string) right now?
function Profile.canAfford(profile, price)
	return isCash(price) and BigCash.compare(profile.coins, price) >= 0
end

function Profile.firstEmptySlot(profile)
	for i = 1, #profile.slots do
		if not profile.slots[i] then
			return i
		end
	end
	return nil
end

-- index of the lowest earning slot that is occupied and not pinned (ties: lowest index), or nil
function Profile.lowestUnpinned(profile)
	local best = nil
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot and not slot.pinned then
			local cmp = best == nil and -1 or BigCash.compare(Profile.slotRate(profile, i), Profile.slotRate(profile, best))
			-- (phase 12) every copy by its OWN rate (a +4 copy beats a +1 copy of the same species);
			-- equal earners: the lower uid
			if cmp < 0 or (cmp == 0 and CatchMath.uidBefore(slot.uid, profile.slots[best].uid)) then
				best = i
			end
		end
	end
	return best
end

function Profile.logCount(profile, speciesId)
	return profile.log[speciesId] or 0
end

----------------------------------------------------------------------------------------
-- the Bait Shop (phase 9): the 12 foods, the bag, the Aurora Pearl, luck
----------------------------------------------------------------------------------------
function Profile.foodCount()
	return #FOODS
end

-- copy of a bait by id or catalogue index: { id, index, name, biome, zone (index), depth, price
-- (digit string), bonus, permanent = true }, or nil
function Profile.foodAt(key)
	local food = foodById[key] or (isInteger(key) and FOODS[key]) or nil
	if not food then
		return nil
	end
	return { id = food.id, index = food.index, name = food.name, biome = food.zone, zone = food.stage, depth = food.depth, price = food.price, bonus = food.bonus, permanent = true }
end

-- base luck of every lift of this profile: 2, or 5 once the Aurora Pearl is owned
function Profile.baseLuck(profile)
	return profile.aurora == true and AURORA_LUCK or BASE_LUCK
end

function Profile.baitUnlocked(profile, id)
	local food = foodById[id]
	return food ~= nil and foodUnlocked(profile, food)
end

-- is this bait owned? (bought once, for good; false for anything else)
function Profile.baitOwned(profile, id)
	return foodById[id] ~= nil and ownedOf(profile, id)
end

-- the bait on the chain: id, catalogue row; or nil (a bare chain). It is there on every lift
-- (the Result's `lureId`); only a manual slam gets its bonus.
function Profile.baitEquipped(profile)
	local food = equippedFood(profile)
	if food then
		return food.id, food
	end
	return nil
end

-- catalogue index 1..12 of the food on the chain, 0 = bare (PierBuilder.setBait)
function Profile.baitIndex(profile)
	local food = equippedFood(profile)
	return food and food.index or 0
end

-- how many foods are unlocked, 1..12 (they unlock in catalogue order; PierBuilder.setBait dims the rest)
function Profile.foodsUnlocked(profile)
	local count = 0
	for _, food in ipairs(FOODS) do
		if foodUnlocked(profile, food) then
			count = count + 1
		end
	end
	return count
end

-- the saved Royal Feast preference (it proves nothing: see Profile.luck)
function Profile.feastOn(profile)
	return bagOf(profile).feast == true
end

-- hand out the next manual-slam serial of the bag (durable with the profile, only ever rises)
function Profile.nextSlamSerial(profile)
	local bag = ensureBag(profile)
	local last = (isInteger(bag.slamSerial) and bag.slamSerial > 0) and bag.slamSerial or 0
	if type(bag.lastSlam) == "table" and isInteger(bag.lastSlam.serial) and bag.lastSlam.serial > last then
		last = bag.lastSlam.serial
	end
	bag.slamSerial = last + 1
	return bag.slamSerial
end

-- The luck values the next lift of this profile can use (the snapshot's `luck` table). `mods` =
-- { baitEligible, feastOwned } as the server knows them (missing = neither: fail closed).
--   base     2, or 5 with the Aurora Pearl
--   bonus    the equipped bait's bonus (+1 .. +22); 0 on a bare chain or when bait may not be used
--   feast    Royal Feast APPLIES: switched on, owned and eligible
--   normal   (base + bonus) x (2 with Feast)         a manual slam
--   perfect  normal x 1.5                             a manual slam released on a Perfect
--   auto     base                                     an AUTO lift (phase 17, the kit's rule: the bait
--                                                     stays on the chain and adds nothing; never Feast,
--                                                     never the Perfect x1.5)
--   boosted  100                                      a paid 100x Luck Slam, exactly
function Profile.luck(profile, mods)
	local eligible, owned = modsOf(mods)
	local base = Profile.baseLuck(profile)
	local food = eligible and equippedFood(profile) or nil
	local bonus = food and food.bonus or 0
	local feast = owned and bagOf(profile).feast == true
	return {
		base = base,
		bonus = bonus,
		feast = feast,
		normal = LuckyOdds.BaitMultiplier(base, bonus, false, feast),
		perfect = LuckyOdds.BaitMultiplier(base, bonus, true, feast),
		auto = base, -- what the next AUTO lift really rolls with: the base alone
		boosted = LuckyOdds.BOOST,
	}
end

-- the luck of a manual slam before timing: (base + food bonus) x Feast. Without `mods` (a table):
-- the base alone.
function Profile.normalLuck(profile, mods)
	return Profile.luck(profile, mods).normal
end

-- the snapshot's `bait`: { version = 2, equipped = id | nil, owned = { [id] = true }, feast = bool (the
-- saved preference) } and, kept for old readers, id (= equipped), name, luck = luck.normal, index = 0
function Profile.baitInfo(profile, mods)
	local food = equippedFood(profile)
	local owned = {}
	for _, rec in ipairs(FOODS) do
		if ownedOf(profile, rec.id) then
			owned[rec.id] = true
		end
	end
	return {
		version = 2,
		equipped = food and food.id or nil,
		owned = owned,
		feast = bagOf(profile).feast == true,
		id = food and food.id or nil,
		name = food and food.name or "Bare chain",
		luck = Profile.luck(profile, mods).normal,
		index = 0,
	}
end

-- the snapshot's `aurora`: { owned, price (digit string) }
function Profile.auroraInfo(profile)
	return { owned = profile.aurora == true, price = AURORA_PRICE }
end

-- The snapshot's `baitShop` (kept so nothing that reads it errors; the shop itself is the `Market`
-- remote): { eligible, bestLanded, equipped = id | nil, feast = { on, owned, configured, robux },
-- items = { { id, index, name, biome, zone (index), depth, price, bonus, permanent = true, unlocked,
-- owned, equipped } x 12 } }. No stock, no portions: a bait is permanent.
-- `mods` = { baitEligible, feastOwned, feastConfigured, feastRobux }.
function Profile.baitShop(profile, mods)
	local eligible = modsOf(mods)
	local food = equippedFood(profile)
	local items = {}
	for i, rec in ipairs(FOODS) do
		items[i] = {
			id = rec.id,
			index = i,
			name = rec.name,
			biome = rec.zone,
			zone = rec.stage,
			depth = rec.depth,
			price = rec.price,
			bonus = rec.bonus,
			permanent = true,
			unlocked = ownedOf(profile, rec.id) or foodUnlocked(profile, rec),
			owned = ownedOf(profile, rec.id),
			equipped = food ~= nil and food.id == rec.id,
		}
	end
	local known = type(mods) == "table" and mods or {}
	return {
		eligible = eligible,
		bestLanded = landedOf(profile),
		equipped = food and food.id or nil,
		feast = {
			on = bagOf(profile).feast == true,
			owned = known.feastOwned == true,
			configured = known.feastConfigured == true,
			robux = tonumber(known.feastRobux) or RoyalFeast.targetRobux,
		},
		items = items,
	}
end

----------------------------------------------------------------------------------------
-- the slam bar (cosmetic: its tier follows Strength by itself; nothing is bought)
----------------------------------------------------------------------------------------
function Profile.levelCount()
	return #LEVELS
end

-- copy of a slam bar tier: { level, at, pull, slam, impact }, or nil
function Profile.levelAt(level)
	if not isInteger(level) or not LEVELS[level] then
		return nil
	end
	local rec = LEVELS[level]
	return {
		level = level,
		at = rec.at,
		pull = rec.pull,
		slam = rec.slam,
		impact = rec.impact,
	}
end

-- tier 1..15 of the SLAM BAR for a Strength (the kit's Strength.slam; the same thresholds as
-- Catalog.levelForStrength). Cosmetic only: it never selects a pull-up bar.
function Profile.slamLevel(strength)
	if not isFinite(strength) then
		return 1
	end
	return slamOf(strength)
end

-- the slam bar at a Strength and the way to the next one:
-- { index, name, impact, at, count, progress (0..1), nextAt | nil, nextName | nil, toNext | nil }
-- (`toNext` = Strength still missing; at the top level progress is 1 and the next* fields are nil)
function Profile.levelInfo(strength)
	if not isFinite(strength) then
		strength = 0
	end
	local index = Profile.slamLevel(strength)
	local rec = LEVELS[index]
	local info = {
		index = index,
		name = rec.slam,
		impact = rec.impact,
		at = rec.at,
		count = #LEVELS,
		progress = 1,
	}
	local nextRec = LEVELS[index + 1]
	if nextRec then
		info.nextAt = nextRec.at
		info.nextName = nextRec.slam
		info.toNext = math.max(0, nextRec.at - strength)
		local span = nextRec.at - rec.at
		if span > 0 then
			info.progress = math.clamp((strength - rec.at) / span, 0, 1)
		else
			info.progress = 0
		end
	end
	return info
end

-- the same bar in the kit's words: { tier, name, at, nextAt | nil } (Strength.slam; cosmetic only)
function Profile.slamInfo(strength)
	if not isFinite(strength) then
		strength = 0
	end
	local tier = slamOf(strength)
	local rec = LEVELS[tier]
	local nextRec = LEVELS[tier + 1]
	return { tier = tier, name = rec.slam, at = rec.at, nextAt = nextRec and nextRec.at or nil }
end

-- exact reps of the server (one every 0.6 s) on the OWNED bar (x2 with the `strong` pass) until
-- `target` Strength is reached, the saved carry included
function Profile.repsToStrength(profile, target)
	return repsTo(profile.strength, target, Profile.trainGain(profile), (carryOf(gymOf(profile))))
end

-- reps on the owned bar still needed for the next SLAM bar, or nil at the top tier
function Profile.repsToLevel(profile)
	local nextRec = LEVELS[Profile.slamLevel(profile.strength) + 1]
	if not nextRec then
		return nil
	end
	return Profile.repsToStrength(profile, nextRec.at)
end

----------------------------------------------------------------------------------------
-- the pull-up bars (the kit's Strength.bars) and the gym state `profile.gym`
----------------------------------------------------------------------------------------
function Profile.stationCount()
	return #BARS
end

-- copy of a bar of the catalogue: { level, tier, id, name, price (digit string), strength, xp },
-- or nil (`strength` / `xp`: what one rep gives without a pass)
function Profile.stationAt(id)
	if not isInteger(id) or not BARS[id] then
		return nil
	end
	local bar = BARS[id]
	return { level = id, tier = id, id = id, name = bar.name, price = bar.price, strength = bar.strength, xp = bar.xp }
end

-- the PURCHASED bar: { level = barId, tier = barId, name, xp (XP per rep), gain (Strength per rep) }
-- (both gains as a rep really gives them: doubled once by the `strong` pass)
function Profile.stationInfo(profile)
	return stationRecord(barOf(profile), workout(profile))
end

-- the next bar that can be bought: { level, tier, name, price (digit string), strength, xp }, or
-- nil when bar 15 is owned. One exact price in cash; no Strength, level, biome or chain is needed.
-- (`strength` / `xp`: what a rep would really give there, the `strong` pass included)
function Profile.nextStation(profile)
	local id = barOf(profile) + 1
	local bar = BARS[id]
	if not bar then
		return nil
	end
	local strength, xp = gainsOf(id, workout(profile))
	return { level = id, tier = id, name = bar.name, price = bar.price, strength = strength, xp = xp }
end

-- Strength one KIT rep (1.5 s of training) gives: the owned bar's, doubled by the `strong` pass
function Profile.trainGain(profile)
	return (gainsOf(barOf(profile), workout(profile)))
end

-- XP one KIT rep (1.5 s of training) gives: the owned bar's, doubled by the `strong` pass
function Profile.trainXp(profile)
	local _, xp = gainsOf(barOf(profile), workout(profile))
	return xp
end

-- 1, or 2 with the `strong` pass: what both gains of a rep are multiplied by, once
function Profile.workout(profile)
	return workout(profile)
end

-- The gym of the snapshot: { barId, barName, level, xp, needed, strengthGain, xpGain, next =
-- { id, name, price (digit string), strength, xp, strengthPerMinute, xpPerMinute } | nil,
-- strengthPerMinute, xpPerMinute, nextStrengthPerMinute | nil, nextXpPerMinute | nil,
-- pace = { num, den }, repSeconds, kitRepSeconds, carryS, carryX }. `level` has no upper end;
-- `needed` is the XP of the current level (Strength.needed); the gains include the `strong` pass
-- and are per KIT rep (kitRepSeconds = 1.5 s of training): a rep of the server (repSeconds) gives
-- pace.num / pace.den of them, the fifths still owed are carryS / carryX. The per-minute figures
-- are exact (40 kit reps = 100 server reps).
function Profile.gymInfo(profile)
	local gym = gymOf(profile)
	local multiplier = workout(profile)
	local strength, xp = gainsOf(gym.barId, multiplier)
	local perMinuteS, perMinuteX = perMinuteOf(gym.barId, multiplier)
	local carryS, carryX = carryOf(gym)
	local info = {
		strengthPerMinute = perMinuteS,
		xpPerMinute = perMinuteX,
		pace = { num = Strength.pace.num, den = Strength.pace.den },
		repSeconds = Strength.repSeconds,
		kitRepSeconds = Strength.kitRepSeconds,
		carryS = carryS,
		carryX = carryX,
		barId = gym.barId,
		barName = BARS[gym.barId].name,
		level = gym.level,
		xp = gym.xp,
		needed = neededFor(gym.level),
		strengthGain = strength,
		xpGain = xp,
		next = nil,
	}
	local offer = BARS[gym.barId + 1]
	if offer then
		local nextStrength, nextXp = gainsOf(offer.id, multiplier)
		local nextPerMinuteS, nextPerMinuteX = perMinuteOf(offer.id, multiplier)
		info.next = {
			id = offer.id, name = offer.name, price = offer.price, strength = nextStrength, xp = nextXp,
			strengthPerMinute = nextPerMinuteS, xpPerMinute = nextPerMinuteX,
		}
		info.nextStrengthPerMinute = nextPerMinuteS
		info.nextXpPerMinute = nextPerMinuteX
	end
	return info
end

-- The profile as the kit's GymSession / GymServer want it: `Cash` <-> `coins`, `Strength` <->
-- `strength`, `Gym` <-> `gym`. A VIEW of the real profile (every read and write goes straight to
-- it), never a copy and never a second wallet. LiftService keeps one per loaded profile.
local VIEW_FIELDS = { Cash = "coins", Strength = "strength", Gym = "gym" }
function Profile.gymView(profile)
	return setmetatable({}, {
		__index = function(_, key)
			local field = VIEW_FIELDS[key]
			if field then
				return profile[field]
			end
			return nil
		end,
		__newindex = function(_, key, value)
			local field = VIEW_FIELDS[key]
			if not field then
				error("the gym view carries Cash, Strength and Gym only", 2)
			end
			profile[field] = value
		end,
	})
end

----------------------------------------------------------------------------------------
-- zones
----------------------------------------------------------------------------------------
function Profile.zoneCount()
	return #ZONES
end

-- copy of a zone: { index, id, name, depth }, or nil
function Profile.zoneAt(index)
	if not isInteger(index) or not ZONES[index] then
		return nil
	end
	return zoneRecord(index)
end

-- index of the deepest zone a depth reaches (zones are ordered shallowest first)
function Profile.zoneIndexForDepth(depth)
	local index = 1
	if not isFinite(depth) then
		return index
	end
	for i = 2, #ZONES do
		local zone = ZONES[i]
		if zone.playable == false or depth < zone.depth then
			break
		end
		index = i
	end
	return index
end

-- how many zones a Strength reaches (the deepest zone its landing depth reaches)
function Profile.zonesUnlocked(strength)
	return Profile.zoneIndexForDepth(CatchMath.landingDepth(strength))
end

-- How deep this profile lands: landing depth, raw depth. ONE rule (phase 8): reach = 2 x Strength
-- (the kit's Strength.reach), never shallower than minDepth (10 m) and never capped: not by cash,
-- not by a purchase, not at 500,000 m and not at the last biome. The landed biome, the fish, the
-- shown metres, the recorded best landing and the snapshot all come from this one number.
function Profile.reach(profile)
	return CatchMath.landingDepth(profile.strength), profile.strength * T.metersPerStrength
end

-- how many zones this profile can fish (the deepest zone its landing depth reaches)
function Profile.unlocked(profile)
	return Profile.zoneIndexForDepth((Profile.reach(profile)))
end

-- has the player a confirmed catch in zone `zoneIndex`? (the journal counts every committed catch)
function Profile.caughtIn(profile, zoneIndex)
	local zone = ZONES[zoneIndex]
	local list = zone and Config.creatures[zone.id] or nil
	if not list then
		return false
	end
	for _, species in ipairs(list) do
		if (profile.log[species.id] or 0) >= 1 then
			return true
		end
	end
	-- (phase 20) a catch of one of the zone's new species counts too (whatever the switch says now)
	for _, species in ipairs(Config.expansionCreatures and Config.expansionCreatures[zone.id] or {}) do
		if (profile.log[species.id] or 0) >= 1 then
			return true
		end
	end
	return false
end

-- where the next lift fishes: zone index, dive depth in metres.
-- Default: the deepest unlocked zone at the full depth. With a valid `zoneChoice` (an earlier
-- zone): that zone, near its bottom but clear of the next gate's near-miss band.
function Profile.fishing(profile)
	local reach = Profile.reach(profile)
	local unlocked = Profile.zoneIndexForDepth(reach)
	local choice = profile.zoneChoice
	if isInteger(choice) and choice >= 1 and choice < unlocked then
		local floor = math.max(ZONES[choice].depth, T.minDepth or 0)
		local ceiling = ZONES[choice + 1].depth - (T.nearMissMeters or 0) - 1
		return choice, math.min(reach, math.max(floor, ceiling))
	end
	return unlocked, reach
end

-- (phase 12) What the next catch would be stamped with: the zone it fishes and the landing it
-- would record: the dive depth, never more than 2 x Strength, whole metres (nil when that does not
-- lie in the fished zone). Display / disclosure only: a catch is stamped by LiftService.
function Profile.catchDepth(profile)
	local zoneIndex, depth = Profile.fishing(profile)
	local okReach, reach = pcall(Strength.reach, profile.strength)
	if not okReach or not isFinite(depth) then
		return zoneIndex, nil
	end
	local meters = math.floor(math.min(depth, reach))
	if meters < 0 or Profile.zoneIndexForDepth(math.max(meters, 0)) ~= zoneIndex then
		return zoneIndex, nil
	end
	return zoneIndex, meters
end

-- (phase 12) The specimen disclosure of the odds payloads (the snapshot's `specimen`, a bait quote,
-- a 100x slam offer): Income.disclosure for the owner's Cosmic rank, the zone the next lift
-- fishes and the landing it would record: { sizes, mutations, yields (weights of 10,000 each),
-- totalPerRoll, voidBands (Void only), depthFactor, targetMeters, cosmicMultiplier, cosmicOnlyIn,
-- rounding }.
function Profile.specimenInfo(profile)
	local zoneIndex, meters = Profile.catchDepth(profile)
	return Cash.disclosure(stageOf(profile), zoneIndex, meters)
end

-- the next zone still to unlock and the way there:
-- { index, id, name, depth, strength (needed), reps (exact reps still needed on the owned bar) },
-- or nil when every zone is unlocked
function Profile.nextZone(profile)
	local index = Profile.unlocked(profile) + 1
	local zone = ZONES[index]
	if not zone or zone.playable == false then
		return nil
	end
	local needed = math.ceil(zone.depth / T.metersPerStrength)
	local info = zoneRecord(index)
	info.strength = needed
	info.reps = Profile.repsToStrength(profile, needed) -- (phase 12: the same count, the saved rep carry included)
	return info
end

local COSMIC_X = { [0] = 1, 10, 100, 1000 }
-- (phase 28) the zone index of Cosmic Ocean (12): a Cosmic rank needs Cosmic Ocean unlocked (it was the
-- last zone before Beyond Cosmic; it is no longer #ZONES). Never a gate for the deeper biomes.
local COSMIC_INDEX = 12
for i, zone in ipairs(ZONES) do
	if zone.id == "Cosmic" then
		COSMIC_INDEX = i
	end
end

-- The Cosmic ranks (the snapshot's `cosmic`): { enabled, stage, multiplier, bestDepth, next =
-- { stage, multiplier, price, needDepth, depthOk, canBuy } | nil }. `stage` is the rank that counts
-- (0 while the test is off); `next` is nil when the test is off or rank 3 is owned.
function Profile.cosmicInfo(profile, coins)
	local enabled = Config.cosmicTest()
	local stage = stageOf(profile)
	local best = isFinite(profile.bestLanded) and math.max(0, math.floor(profile.bestLanded)) or 0
	local info = { enabled = enabled, stage = stage, multiplier = COSMIC_X[stage], bestDepth = best, next = nil }
	local nextStage = stage + 1
	local price = Income.cosmicCost[nextStage]
	local needDepth = Income.cosmicReach[nextStage]
	if enabled and isCash(price) and needDepth then
		local depthOk = Profile.unlocked(profile) >= COSMIC_INDEX and Strength.eligible(best) >= nextStage
		info.next = {
			stage = nextStage,
			multiplier = COSMIC_X[nextStage],
			price = price,
			needDepth = needDepth,
			depthOk = depthOk,
			canBuy = depthOk and BigCash.compare(coins or profile.coins, price) >= 0,
		}
	end
	return info
end

----------------------------------------------------------------------------------------
-- mutations (all return ok, reason)
----------------------------------------------------------------------------------------

-- Settle the income earned since the last settlement at the CURRENT (old) rate: whole milliseconds
-- of the server clock, the remainder kept in `milli` (thousandths of a dollar). Call it before
-- anything that changes the rate or spends cash. The wallet only ever grows here.
function Profile.accrue(profile, now)
	if not isFinite(now) then
		return false, "BadTime"
	end
	local elapsed = elapsedMs(profile, now)
	if elapsed > 0 then
		local ok, coins, milli = pcall(Cash.settle, profile.coins, Profile.totalRate(profile), elapsed, profile.milli)
		if ok then
			profile.coins, profile.milli = coins, milli
		end -- (not ok = the 120-digit ceiling of BigCash: the wallet stays where it is)
	end
	if math.floor(now * 1000) > lastMs(profile) then
		profile.lastAccrue = math.floor(now * 1000) / 1000
	end
	return true
end

-- put a new creature in an EMPTY slot. `extra` = { size, mutation, uid } of the specimen (default:
-- Standard, Natural, a new uid). The same specimen (uid) can never sit in two slots.
function Profile.dock(profile, now, slotIndex, speciesId, extra)
	local species = speciesRecord(speciesId)
	if not species then
		return false, "UnknownSpecies"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not validSlot(profile, slotIndex) then
		return false, "BadSlot"
	end
	if profile.slots[slotIndex] then
		return false, "SlotOccupied"
	end
	if uidDocked(profile, extra) then
		return false, "DuplicateSpecimen"
	end
	Profile.accrue(profile, now) -- old rate first
	profile.slots[slotIndex] = makeEntry(profile, species, extra)
	profile.firstDockDone = true
	return true
end

-- replace an occupied, unpinned slot. The old creature is simply gone: it is not kept anywhere
-- and pays nothing (Decision "Swap": AUTO lifts and old clients; Profile.replace sells it instead).
-- success: true, nil, { oldSpeciesId, oldName, oldRate, newRate, gain, loss }   (rates of the two
-- creatures and the change of the tank rate before passes: one of gain / loss is "0"; digit strings)
function Profile.swap(profile, now, slotIndex, speciesId, extra)
	local species = speciesRecord(speciesId)
	if not species then
		return false, "UnknownSpecies"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not validSlot(profile, slotIndex) then
		return false, "BadSlot"
	end
	local old = profile.slots[slotIndex]
	if not old then
		return false, "SlotEmpty"
	end
	if old.pinned then
		return false, "SlotPinned"
	end
	if uidDocked(profile, extra) then
		return false, "DuplicateSpecimen"
	end
	Profile.accrue(profile, now) -- old rate first
	local oldRate = Profile.slotRate(profile, slotIndex)
	profile.slots[slotIndex] = makeEntry(profile, species, extra)
	profile.firstDockDone = true
	Profile.checkFeatured(profile) -- (phase 22) the swapped-out copy is not featured any more
	local newRate = Profile.slotRate(profile, slotIndex)
	local gain, loss = "0", "0"
	if BigCash.compare(newRate, oldRate) >= 0 then
		gain = BigCash.sub(newRate, oldRate)
	else
		loss = BigCash.sub(oldRate, newRate)
	end
	return true, nil, {
		oldSpeciesId = old.speciesId,
		oldName = old.name,
		oldRate = oldRate,
		newRate = newRate,
		gain = gain,
		loss = loss,
	}
end

-- what releasing a specimen pays right now: 20 seconds of that COPY's own rate (digit string).
-- `extra` = the saved copy (its rarity, size, mutation, earnings roll and landing).
function Profile.releaseValue(profile, speciesId, extra)
	return CatchMath.releasePayout(Profile.specimenRate(profile, type(extra) == "table" and extra or {}, speciesId))
end

-- let a caught creature go for cash (`extra` = { size, mutation } of the specimen).
-- success: true, nil, payout (digit string)
function Profile.release(profile, now, speciesId, extra)
	local species = speciesRecord(speciesId)
	if not species then
		return false, "UnknownSpecies"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	Profile.accrue(profile, now)
	local payout = Profile.releaseValue(profile, speciesId, extra)
	credit(profile, payout)
	return true, nil, payout
end

-- what selling the creature in a slot pays right now: exactly what Profile.release pays for that
-- creature (20 s of its own rate with its size, its mutation and the Cosmic rank), a digit string;
-- nil for an empty slot
function Profile.sellValue(profile, slotIndex)
	local slot = profile.slots[slotIndex]
	if not slot then
		return nil
	end
	return Profile.releaseValue(profile, slot.speciesId, slot)
end

-- Sell the creature in a slot (phase 10, the Tank screen). The slot must hold exactly the specimen
-- `uid` (so a repeated or late message can never sell the next creature) and must not be pinned.
-- ONE step: the income is settled at the old rate, the payout (Profile.sellValue) is added and the
-- slot is emptied; a refusal pays nothing and leaves the tank as it was.
-- success: true, nil, { slot, uid, speciesId, name, tier, size, mutation, rate, coins }   (rate: its
--          own $/s until now; coins: the payout; both digit strings)
-- failure: false, "BadTime" | "BadArguments" | "BadSlot" | "SlotEmpty" | "SlotChanged" (another
--          specimen sits there) | "SlotPinned" | "WalletFull" (the 120-digit ceiling of BigCash)
function Profile.sell(profile, now, slotIndex, uid)
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not (isInteger(uid) and uid >= 1) then
		return false, "BadArguments"
	end
	if not validSlot(profile, slotIndex) then
		return false, "BadSlot"
	end
	local slot = profile.slots[slotIndex]
	if not slot then
		return false, "SlotEmpty"
	end
	if slot.uid ~= uid then
		return false, "SlotChanged"
	end
	if slot.pinned then
		return false, "SlotPinned"
	end
	Profile.accrue(profile, now) -- what it earned until now, at the old rate
	local rate = Profile.slotRate(profile, slotIndex)
	local payout = Profile.releaseValue(profile, slot.speciesId, slot)
	local ok, wallet = pcall(BigCash.add, profile.coins, payout)
	if not ok then
		return false, "WalletFull"
	end
	profile.coins = wallet
	profile.slots[slotIndex] = false
	Profile.checkFeatured(profile) -- (phase 22) a sold featured copy is not featured any more
	return true, nil, {
		slot = slotIndex,
		uid = slot.uid,
		speciesId = slot.speciesId,
		name = slot.name,
		tier = slot.tier, -- the COPY's rarity 1..6
		tierName = slot.tierName,
		size = sizeOf(slot.size),
		mutation = mutationOf(slot.mutation),
		yieldPct = slot.yieldPct,
		catchMeters = slot.catchMeters,
		rate = rate,
		coins = payout,
	}
end

-- Sell the creature in an occupied, unpinned slot AND dock a caught one there (phase 10, Decision
-- "Replace"): the payout of Profile.sell and the docking of Profile.swap in ONE step. `extra` =
-- { size, mutation, uid } of the new specimen; `expectUid` (optional) = the uid the caller believes
-- sits in the slot. A refusal pays nothing and changes no slot.
-- success: true, nil, { oldSpeciesId, oldName, oldRate, newRate, gain, loss (as Profile.swap),
--          sold (the payout, a digit string), oldUid, oldTier, oldSize, oldMutation }
-- failure: false, "UnknownSpecies" | "BadTime" | "BadSlot" | "SlotEmpty" | "SlotChanged" |
--          "SlotPinned" | "DuplicateSpecimen" | "WalletFull"
function Profile.replace(profile, now, slotIndex, speciesId, extra, expectUid)
	local species = speciesRecord(speciesId)
	if not species then
		return false, "UnknownSpecies"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not validSlot(profile, slotIndex) then
		return false, "BadSlot"
	end
	local old = profile.slots[slotIndex]
	if not old then
		return false, "SlotEmpty"
	end
	if expectUid ~= nil and old.uid ~= expectUid then
		return false, "SlotChanged"
	end
	if old.pinned then
		return false, "SlotPinned"
	end
	if uidDocked(profile, extra) then
		return false, "DuplicateSpecimen"
	end
	Profile.accrue(profile, now) -- old rate first
	local oldRate = Profile.slotRate(profile, slotIndex)
	local payout = Profile.releaseValue(profile, old.speciesId, old)
	local ok, wallet = pcall(BigCash.add, profile.coins, payout)
	if not ok then
		return false, "WalletFull"
	end
	profile.coins = wallet
	profile.slots[slotIndex] = makeEntry(profile, species, extra)
	profile.firstDockDone = true
	Profile.checkFeatured(profile) -- (phase 22) the sold copy is not featured any more
	local newRate = Profile.slotRate(profile, slotIndex)
	local gain, loss = "0", "0"
	if BigCash.compare(newRate, oldRate) >= 0 then
		gain = BigCash.sub(newRate, oldRate)
	else
		loss = BigCash.sub(oldRate, newRate)
	end
	return true, nil, {
		oldSpeciesId = old.speciesId,
		oldName = old.name,
		oldRate = oldRate,
		newRate = newRate,
		gain = gain,
		loss = loss,
		sold = payout,
		oldUid = old.uid,
		oldTier = old.tier, -- the sold COPY's rarity 1..6
		oldTierName = old.tierName,
		oldSize = sizeOf(old.size),
		oldMutation = mutationOf(old.mutation),
	}
end

function Profile.pin(profile, now, slotIndex, pinned)
	if type(pinned) ~= "boolean" then
		return false, "BadArguments"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not validSlot(profile, slotIndex) then
		return false, "BadSlot"
	end
	local slot = profile.slots[slotIndex]
	if not slot then
		return false, "SlotEmpty"
	end
	Profile.accrue(profile, now)
	slot.pinned = pinned
	return true
end

-- (Training: there is no Profile.train any more. A rep is completed only by the kit's GymSession,
-- on the server's clock, working on Profile.gymView(profile): see LiftService.)

-- The old 5-rung bait ladder is gone (phase 9): food is bought in packs through the Bait Shop
-- (BaitService: quote -> buy with the server's token). Always refuses with "Gone"; nothing is
-- charged and nothing changes.
function Profile.buyBait(_profile, _now, _index)
	return false, "Gone"
end

function Profile.equipBait(_profile, _index)
	return false, "Gone"
end

-- Buy the Aurora Pearl with cash, once: base luck 2 -> 5 for good. Settles first, then needs the
-- whole price in the wallet (exact comparison).
-- success: true, nil, { name, price, base }      failure: "BadTime" | "AlreadyOwned" | "Unavailable" | "NotEnoughCoins"
function Profile.buyAurora(profile, now)
	if not isFinite(now) then
		return false, "BadTime"
	end
	if profile.aurora == true then
		return false, "AlreadyOwned"
	end
	if not isCash(AURORA_PRICE) then
		return false, "Unavailable"
	end
	Profile.accrue(profile, now) -- bank what was earned before spending
	if BigCash.compare(profile.coins, AURORA_PRICE) < 0 then
		return false, "NotEnoughCoins"
	end
	profile.coins = BigCash.sub(profile.coins, AURORA_PRICE)
	profile.aurora = true
	if type(profile.paid) ~= "table" then
		profile.paid = { cosmic = {} }
	end
	profile.paid.aurora = AURORA_PRICE
	return true, nil, { name = AURORA_NAME, price = AURORA_PRICE, base = AURORA_LUCK }
end

-- The old shop routes are gone (phase 8). A pull-up bar is bought only through the gym's own
-- Quote -> Buy(token) confirmation (the kit's GymSession, bound in LiftService), and chain reach
-- is never sold: there is no buyChain. Always refuses with "Gone"; nothing is charged and nothing
-- changes.
function Profile.buyStation(_profile, _now)
	return false, "Gone"
end

-- Buy the NEXT Cosmic rank with cash (the Cosmic rank test): ranks 1..3 in order, once each, at a
-- recorded best landed depth of 650,000 / 1,500,000 / 3,200,000 m, with Cosmic Ocean unlocked.
-- Settles at the OLD rate first (the rank changes the income of every Cosmic Ocean creature).
-- `expect` (optional) = the rank the caller means to own afterwards: a repeat of a request that
-- already went through is then refused ("AlreadyOwned") instead of buying a further rank.
-- success: true, nil, { stage, multiplier, name, price }
-- failure: "BadTime" | "Unavailable" (test off) | "BadIndex" | "AlreadyOwned" | "NotNext" |
--          "MaxTier" (rank 3 is owned) | "NeedDepth" | "NotEnoughCoins"
function Profile.buyCosmic(profile, now, expect)
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not Config.cosmicTest() then
		return false, "Unavailable"
	end
	local stage = savedStage(profile)
	if expect ~= nil then
		if not isInteger(expect) or expect < 1 or expect > #Income.cosmicCost then
			return false, "BadIndex"
		end
		if expect <= stage then
			return false, "AlreadyOwned"
		end
		if expect ~= stage + 1 then
			return false, "NotNext" -- the previous rank comes first
		end
	end
	local nextStage = stage + 1
	local price = Income.cosmicCost[nextStage]
	if not isCash(price) then
		return false, "MaxTier"
	end
	Profile.accrue(profile, now) -- settle at the old rate before the rate changes
	local best = isFinite(profile.bestLanded) and math.max(0, math.floor(profile.bestLanded)) or 0
	if Profile.unlocked(profile) < COSMIC_INDEX or Strength.eligible(best) < nextStage then
		return false, "NeedDepth"
	end
	if BigCash.compare(profile.coins, price) < 0 then
		return false, "NotEnoughCoins"
	end
	profile.coins = BigCash.sub(profile.coins, price)
	profile.cosmicStage = nextStage
	if type(profile.paid) ~= "table" then
		profile.paid = { cosmic = {} }
	end
	if type(profile.paid.cosmic) ~= "table" then
		profile.paid.cosmic = {}
	end
	profile.paid.cosmic["s" .. tostring(nextStage)] = price
	return true, nil, {
		stage = nextStage,
		multiplier = COSMIC_X[nextStage],
		name = "Cosmic " .. tostring(COSMIC_X[nextStage]) .. "x",
		price = price,
	}
end

-- A confirmed landing at `depth` metres: the depth record only ever rises (the Cosmic ranks read it).
function Profile.recordLanding(profile, depth)
	if not isFinite(depth) or depth < 0 then
		return false, "BadArguments"
	end
	depth = math.floor(depth)
	if not isFinite(profile.bestLanded) or depth > profile.bestLanded then
		profile.bestLanded = depth
	end
	return true
end

-- pick the zone to fish: an unlocked zone index, or nil for "the deepest I can reach".
-- Picking the deepest unlocked zone is the same as nil (the choice then follows new unlocks).
-- success: true, nil, zoneIndex (the zone the next lift fishes)
-- failure: "BadIndex" | "ZoneLocked"
function Profile.setZone(profile, index)
	if index ~= nil then
		if not isInteger(index) or index < 1 or index > #ZONES then
			return false, "BadIndex"
		end
		local unlocked = Profile.unlocked(profile)
		if index > unlocked then
			return false, "ZoneLocked"
		end
		if index == unlocked then
			index = nil
		end
	end
	profile.zoneChoice = index
	return true, nil, (Profile.fishing(profile))
end

function Profile.addStrength(profile, amount)
	if not isInteger(amount) or amount < 1 then
		return false, "BadArguments"
	end
	profile.strength = profile.strength + amount
	return true
end

-- Studio preview: set Strength to a clamped integer 0..MAX_STRENGTH (a zone choice that is no
-- longer an earlier unlocked zone is dropped)
function Profile.setStrength(profile, value)
	if not isFinite(value) then
		return false, "BadArguments"
	end
	profile.strength = math.clamp(math.floor(value + 0.5), 0, Profile.MAX_STRENGTH)
	local choice = profile.zoneChoice
	if choice ~= nil and not (isInteger(choice) and choice >= 1 and choice < Profile.unlocked(profile)) then
		profile.zoneChoice = nil
	end
	return true
end

-- Studio preview: own the pull-up bar with a clamped id 1..15 (no cash involved; Strength, the
-- training level and its XP stay as they are)
function Profile.setStation(profile, value)
	if not isFinite(value) or type(profile.gym) ~= "table" then
		return false, "BadArguments"
	end
	profile.gym.barId = math.clamp(math.floor(value + 0.5), 1, #BARS)
	return true
end

-- Studio preview: set the wallet (earning restarts at `now`, the remainder is dropped). `value` is
-- a canonical digit string of up to MAX_COIN_DIGITS digits (exact), or a number (floored and
-- clamped to 0..MAX_COINS, the largest whole number a Luau number holds exactly).
function Profile.setCoins(profile, now, value)
	if not isFinite(now) then
		return false, "BadArguments"
	end
	local coins = nil
	if type(value) == "string" then
		if not isCash(value) or #value > Profile.MAX_COIN_DIGITS then
			return false, "BadArguments"
		end
		coins = value
	elseif isFinite(value) then
		coins = BigCash.fromSafeInteger(math.clamp(math.floor(value), 0, Profile.MAX_COINS))
	else
		return false, "BadArguments"
	end
	Profile.accrue(profile, now)
	profile.coins = coins
	profile.milli = 0
	return true
end

-- Studio preview: set the shown training level to a clamped whole number 1..MAX_GYM_LEVEL; the XP
-- meter starts again at 0. No cash, no Strength and no bar involved.
function Profile.setGymLevel(profile, value)
	if not isFinite(value) or type(profile.gym) ~= "table" then
		return false, "BadArguments"
	end
	profile.gym.level = math.clamp(math.floor(value + 0.5), 1, Profile.MAX_GYM_LEVEL)
	profile.gym.xp = 0
	return true
end

-- Studio preview: own Cosmic rank 0..3 (clamped; no cash involved). Settles at the old rate first.
function Profile.setCosmic(profile, now, value)
	if not isFinite(value) or not isFinite(now) then
		return false, "BadArguments"
	end
	Profile.accrue(profile, now)
	profile.cosmicStage = math.clamp(math.floor(value + 0.5), 0, #Income.cosmicCost)
	return true
end

-- Studio preview: set the best confirmed landing to a clamped whole number of metres (it may go
-- down: ownership and the selection stay, a bait is owned for good)
function Profile.setLanded(profile, value)
	if not isFinite(value) then
		return false, "BadArguments"
	end
	profile.bestLanded = math.clamp(math.floor(value), 0, Profile.MAX_LANDED)
	return true
end

-- Studio preview: own (true) or no longer own (false) a permanent bait, no cash. The selection is
-- cleared when the equipped bait is taken away, never changed otherwise.
function Profile.setOwned(profile, id, owned)
	if not foodById[id] or type(owned) ~= "boolean" then
		return false, "BadArguments"
	end
	local bag = ensureBag(profile)
	bag.owned[id] = owned or nil
	if not owned and bag.equipped == id then
		bag.equipped = nil
	end
	return true
end

-- Studio preview "stock" { id, n } (the old action, kept): n > 0 owns the bait, n = 0 takes it away.
-- There are no portions any more: the number only says owned or not.
function Profile.setStock(profile, id, value)
	if not foodById[id] or not isFinite(value) then
		return false, "BadArguments"
	end
	return Profile.setOwned(profile, id, math.floor(value + 0.5) > 0)
end

-- Studio preview: own / do not own the Aurora Pearl (no cash)
function Profile.setAurora(profile, owned)
	if type(owned) ~= "boolean" then
		return false, "BadArguments"
	end
	profile.aurora = owned
	return true
end

-- count a committed catch in the journal
function Profile.recordCatch(profile, speciesId)
	if not speciesRecord(speciesId) then
		return false, "UnknownSpecies"
	end
	profile.log[speciesId] = (profile.log[speciesId] or 0) + 1
	profile.catches = profile.catches + 1
	return true
end

----------------------------------------------------------------------------------------
-- phase 5: luck, trails, Mini Buddies, passes, paid state, saving
----------------------------------------------------------------------------------------

function Profile.trailCount()
	return #TRAILS
end

-- copy of a trail: { id, name, price (digit string) }, or nil
function Profile.trailAt(id)
	local rec = type(id) == "string" and trailById[id] or nil
	if not rec then
		return nil
	end
	return { id = rec.id, name = rec.name, price = priceOf(rec) or "0" }
end

function Profile.ownsTrail(profile, id)
	return type(id) == "string" and type(profile.trails) == "table" and profile.trails.owned[id] == true
end

-- buy a lift trail with cash (any order, one time each) and equip it.
-- success: true, nil, { id, name, price }
-- failure: "BadTime" | "BadTrail" | "AlreadyOwned" | "Unavailable" | "NotEnoughCoins"
function Profile.buyTrail(profile, now, id)
	if not isFinite(now) then
		return false, "BadTime"
	end
	local rec = type(id) == "string" and trailById[id] or nil
	if not rec then
		return false, "BadTrail"
	end
	if profile.trails.owned[id] then
		return false, "AlreadyOwned"
	end
	local price = priceOf(rec)
	if not price then
		return false, "Unavailable"
	end
	Profile.accrue(profile, now) -- bank what was earned before spending
	if BigCash.compare(profile.coins, price) < 0 then
		return false, "NotEnoughCoins"
	end
	profile.coins = BigCash.sub(profile.coins, price)
	profile.trails.owned[id] = true
	profile.trails.equipped = id
	return true, nil, { id = rec.id, name = rec.name, price = price }
end

-- use an owned trail, or none (id = nil). success: true, nil, { id, name } | nil
-- failure: "BadTrail" | "NotOwned"
function Profile.equipTrail(profile, id)
	if id == nil then
		profile.trails.equipped = nil
		return true, nil, nil
	end
	local rec = type(id) == "string" and trailById[id] or nil
	if not rec then
		return false, "BadTrail"
	end
	if profile.trails.owned[id] ~= true then
		return false, "NotOwned"
	end
	profile.trails.equipped = id
	return true, nil, { id = rec.id, name = rec.name }
end

-- saved 100x slam charges
function Profile.charges(profile)
	local bucket = profile.LuckyShop
	if type(bucket) == "table" and isInteger(bucket.charges) and bucket.charges > 0 then
		return bucket.charges
	end
	return 0
end

-- how many of a Mini Buddy the player has won
function Profile.miniCount(profile, miniId)
	local bucket = profile.LuckyShop
	if type(bucket) ~= "table" or type(bucket.minis) ~= "table" or type(miniId) ~= "string" then
		return 0
	end
	local count = bucket.minis[miniId]
	if isInteger(count) and count > 0 then
		return count
	end
	return 0
end

-- let an owned Mini Buddy follow the player, or none (miniId = nil). Cosmetic only.
-- success: true, nil, { id, creatureId, name } | nil      failure: "BadMini" | "NotOwned"
function Profile.equipMini(profile, miniId)
	if miniId == nil then
		profile.equippedMini = nil
		return true, nil, nil
	end
	local rec = type(miniId) == "string" and LuckyOdds.minis[miniId] or nil
	if not rec then
		return false, "BadMini"
	end
	if Profile.miniCount(profile, miniId) < 1 then
		return false, "NotOwned"
	end
	profile.equippedMini = miniId
	return true, nil, { id = rec.id, creatureId = rec.creatureId, name = rec.name }
end

function Profile.hasPass(profile, key)
	return hasPass(profile, key)
end

-- tank capacity: Config.tuning.slots, +3 with the `space` pass. Grows at once; only shrinks by
-- dropping EMPTY slots at the end (a creature is never removed).
local function resizeSlots(profile)
	local target = T.slots + (hasPass(profile, "space") and EXTRA_SLOTS or 0)
	while #profile.slots < target do
		table.insert(profile.slots, false)
	end
	while #profile.slots > target and profile.slots[#profile.slots] == false do
		table.remove(profile.slots)
	end
end

-- record whether a game pass is owned. Accrues first (the `rich` pass changes the earning rate).
-- success: true      failure: "BadArguments" | "BadTime"
function Profile.setPass(profile, now, key, owned)
	if type(owned) ~= "boolean" or type(key) ~= "string" or table.find(PASS_KEYS, key) == nil then
		return false, "BadArguments"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	if type(profile.passes) ~= "table" then
		profile.passes = {}
	end
	if (profile.passes[key] == true) == owned then
		return true
	end
	Profile.accrue(profile, now) -- old rate first
	profile.passes[key] = owned
	if key == "space" then
		resizeSlots(profile)
	end
	return true
end

-- Studio preview: set the saved 100x slam charges to a clamped whole number 0..9999
function Profile.setCharges(profile, value)
	if not isFinite(value) then
		return false, "BadArguments"
	end
	if type(profile.LuckyShop) ~= "table" then
		profile.LuckyShop = { charges = 0, minis = {}, receipts = {} }
	end
	profile.LuckyShop.charges = math.clamp(math.floor(value + 0.5), 0, 9999)
	return true
end

-- Studio preview: back to a new profile IN PLACE (the Store owns the table, so it is never
-- replaced). Purchase history (receipts, the last boosted result, the serial) is kept; everything
-- else starts again.
function Profile.reset(profile, now)
	local fresh = Profile.new(now)
	local bucket = profile.LuckyShop
	if type(bucket) == "table" then
		if type(bucket.receipts) == "table" then
			fresh.LuckyShop.receipts = bucket.receipts
		end
		fresh.LuckyShop.last = bucket.last
	end
	if type(profile.cashReceipts) == "table" then
		fresh.cashReceipts = profile.cashReceipts
	end
	if isInteger(profile.serial) and profile.serial > 0 then
		fresh.serial = profile.serial
	end
	fresh.manualSequence = profile.manualSequence or 0
	local oldBag = bagOf(profile)
	fresh.bait.slamSerial = isInteger(oldBag.slamSerial) and oldBag.slamSerial or 0
	fresh.bait.lastPurchase = oldBag.lastPurchase
	fresh.bait.lastSlam = oldBag.lastSlam
	for key in pairs(profile) do
		profile[key] = nil
	end
	for key, value in pairs(fresh) do
		profile[key] = value
	end
	return true
end

-- hand out the next boosted-slam serial (durable with the profile, only ever rises)
function Profile.nextSerial(profile)
	local last = 0
	if isInteger(profile.serial) and profile.serial > 0 then
		last = profile.serial
	end
	local bucket = profile.LuckyShop
	if type(bucket) == "table" and type(bucket.last) == "table" and isInteger(bucket.last.serial) and bucket.last.serial > last then
		last = bucket.last.serial
	end
	profile.serial = last + 1
	return profile.serial
end

-- hand out the uid of a specimen that was just caught (it keeps it when it is docked)
function Profile.newUid(profile)
	local uid = profile.nextUid
	profile.nextUid = uid + 1
	return uid
end

-- put a caught creature where it belongs without asking: the first empty slot, else release it
-- for cash. `extra` = { size, mutation, uid } of the specimen.
-- success: true, nil, "Docked" | "Released", slotIndex | payout (digit string)
function Profile.settleCatch(profile, now, speciesId, extra)
	if not speciesRecord(speciesId) then
		return false, "UnknownSpecies"
	end
	if uidDocked(profile, extra) then
		return false, "DuplicateSpecimen" -- it is in the tank already: neither docked again nor paid out
	end
	local slot = Profile.firstEmptySlot(profile)
	if slot then
		local ok = Profile.dock(profile, now, slot, speciesId, extra)
		if ok then
			return true, nil, "Docked", slot
		end
	end
	local ok, reason, coins = Profile.release(profile, now, speciesId, extra)
	if ok then
		return true, nil, "Released", coins
	end
	return false, reason
end

-- a committed catch that was never docked or released (the player left, the server stopped):
-- settle it now. Returns "Docked" | "Released", slotIndex | coins, speciesId; or nil when there was none.
function Profile.settlePending(profile, now)
	local pending = profile.pendingCatch
	profile.pendingCatch = nil
	if type(pending) ~= "table" then
		return nil
	end
	local ok, _, kind, value = Profile.settleCatch(profile, now, pending.speciesId, pending)
	if not ok then
		return nil
	end
	return kind, value, pending.speciesId
end

-- a verified cash pack: add the cash (`coins`, a digit string) and remember the purchase, once.
-- Run inside Store.atomic.
-- success: true, nil, granted (false when this purchase was already granted)
function Profile.grantCash(profile, purchaseId, key, productId, coins)
	if type(purchaseId) ~= "string" or #purchaseId == 0 or not isCash(coins) or coins == "0" then
		return false, "BadArguments"
	end
	if type(profile.cashReceipts) ~= "table" then
		profile.cashReceipts = {}
	end
	if profile.cashReceipts[purchaseId] ~= nil then
		return true, nil, false
	end
	profile.coins = BigCash.add(profile.coins, coins)
	profile.cashReceipts[purchaseId] = { key = key, productId = productId, coins = coins }
	return true, nil, true
end

----------------------------------------------------------------------------------------
-- migration. Store runs it through its versioned hook (LiftService.storeOptions) and
-- Profile.restore runs it again for anything that is not marked with the current schema, so it is
-- IDEMPOTENT: a converted profile is returned untouched, nothing is ever granted or converted
-- twice, and nothing is erased. Works on `data` in place and returns it. `say(text)` receives the
-- one warning of an unconvertible balance (default: warn).
-- Schema 1 -> 2 (saves made before phase 7: numeric coins + carry, frozen slot rates):
--   * wallet: `coins` (whole) + `carry` (fraction) -> Cash.fromLegacy: digit string + thousandths,
--     rounded DOWN. A balance that is not a finite number from 0 to below 2^53 is NOT converted:
--     the old values stay in `legacyCoins` for review and the wallet starts at "0".
--   * slots / pending catch: size "Standard", mutation "Natural" when missing; the frozen numeric
--     `rate` is dropped (income is recalculated).
--   * `cosmicStage` 0. `bestLanded`: the current landing depth.
--   * cash-pack history: amounts become digit strings.
-- Schema 2 -> 3 (phase 8, the manual gym): Profile.migrateGym
--   * `gym = { schema = 1, barId, level = 1, xp = 0 }` when missing. `barId` = the saved
--     `stationLevel` 1..15, the station that was BOUGHT WITH CASH before phase 7 (phase 7 kept the
--     field as saved and never changed it by itself), else 1. The tier the automatic phase 7 code
--     showed was never saved and is never treated as a purchase or as a level.
--   * Strength, the wallet, fish, passes and the depth record are untouched.
--   * `chainIndex` and `paid.chain` (the paid chain of phase 7) stay in the save exactly as they
--     are: never read, never refunded, never converted.
----------------------------------------------------------------------------------------
local function reviewValue(value)
	if type(value) == "number" then
		if isFinite(value) then
			return value
		end
		return tostring(value) -- "inf" / "nan": a data store cannot hold those as numbers
	elseif type(value) == "string" then
		return string.sub(value, 1, 200)
	elseif type(value) == "boolean" then
		return value
	elseif value == nil then
		return nil
	end
	return "<" .. type(value) .. ">"
end

-- The deepest landing a save can PROVE without a depth record: the entry depth of the deepest zone
-- it has a logged catch in (every committed catch is counted in `log`). Never Strength: training
-- ahead proves nothing.
local function confirmedDepth(data)
	local best = 0
	if type(data.log) == "table" then
		for _, zone in ipairs(ZONES) do
			local list = Config.creatures[zone.id]
			if list and zone.depth > best then
				for _, species in ipairs(list) do
					local count = data.log[species.id]
					if isInteger(count) and count >= 1 then
						best = zone.depth
						break
					end
				end
			end
		end
	end
	return best
end

-- Schema 3 -> 4 (phase 9, the Bait Shop): give a save its bag, once. Idempotent.
--   * `bait` of an older save is the equipped index of the old 5-rung ladder (a number): it moves to
--     `ladderBait` and stays there, with `baits` and `pearl`, as inert data (never read, never
--     refunded, never converted). `bait` becomes the empty bag; `aurora` false.
--   * `bestLanded` is kept exactly as saved (it has recorded every confirmed landing since phase 7).
--     A save without one gets the depth its catch log proves (confirmedDepth), never one derived
--     from Strength.
--   * Cash, Strength, the gym, the tank, passes, receipts and everything else are untouched.
function Profile.migrateBait(data)
	if type(data) ~= "table" then
		return data
	end
	if type(data.bait) ~= "table" then
		if data.bait ~= nil and data.ladderBait == nil then
			data.ladderBait = reviewValue(data.bait)
		end
		data.bait = newBag()
	end
	if data.aurora ~= true then
		data.aurora = false
	end
	if not (isFinite(data.bestLanded) and data.bestLanded >= 0) then
		data.bestLanded = confirmedDepth(data)
	end
	return data
end

-- the pull-up bar a save has PAID for: `stationLevel` (stations were bought with cash before phase 7;
-- phase 7 kept the field as saved and never changed it by itself), else the free bar
-- (phase 30) only the 15 stations that existed then can have been bought: a saved 16..20 is no
-- purchase (the Frontier-Gym bars are bought in the gym, never granted by a migration)
local LEGACY_STATIONS = 15
local function purchasedBar(data)
	local level = data.stationLevel
	if isInteger(level) and level >= 1 and level <= LEGACY_STATIONS and BARS[level] then
		return level
	end
	return 1
end

-- Schema 2 -> 3: give a save its gym state, once. An existing `gym` is never touched (it is
-- validated by Profile.restore), so running this again changes nothing.
function Profile.migrateGym(data)
	if type(data) ~= "table" or data.gym ~= nil then
		return data
	end
	data.gym = { schema = 1, barId = purchasedBar(data), level = 1, xp = 0, carryS = 0, carryX = 0 }
	return data
end

-- Schema 5 -> 6 (phase 17, the owner's Bait-and-Fish kit), once, idempotent:
--   * THE BAG: BaitService.Migrate(data, BaitService.SparseHistory(data)), the kit's rule. This
--     game's `stock` table is sparse (a key exists only after a purchase or a Studio preview), so
--     every known bait with a whole count, EVEN ZERO (a pack that was used up), becomes owned for
--     good; so does the last committed purchase. The equipped bait is kept when it is owned, the
--     Feast preference and the last slam are kept, `stock` (and the old offer counter
--     `purchaseSerial`) are dropped. No refund, no debit, no reroll. A bag the kit cannot vouch for
--     (an unknown version, a broken purchase record) THROWS: the load fails, the Store says so and
--     the stored save stays exactly as it is.
--   * THE COPIES (every tank slot, a pending catch): Income.migrate through Cash.migrate. An existing
--     copy gets the rarity its species had as its LABEL (`tierName`, `tier`), keeps its yieldPct
--     (missing = 100) and its landing, gets no `depthVersion`: so it keeps its historical rate. It
--     is never rerolled. A copy that already has a label is not touched.
function Profile.migrateRarity(data)
	if type(data) ~= "table" then
		return data
	end
	if type(data.bait) == "table" and data.bait.version ~= 2 then
		BaitService.Migrate(data, BaitService.SparseHistory(data))
	end
	local function label(record)
		if type(record) == "table" and record.depthVersion == nil and record.tierName == nil and speciesRecord(record.speciesId) then
			local ok, fields = Cash.migrate(record.speciesId, "migrate", record)
			if ok then
				record.tierName, record.tier = fields.tierName, fields.tier
				if record.yieldPct == nil then
					record.yieldPct = fields.yieldPct
				end
			end
		end
	end
	if type(data.slots) == "table" then
		for _, slot in pairs(data.slots) do
			label(slot)
		end
	end
	label(data.pendingCatch)
	return data
end

-- Schema 4 -> 5 (phase 12, the owner's Ocean-Economy kit): one earnings roll per fish, once. Idempotent.
--   * every tank slot and a pending catch WITHOUT a `yieldPct` gets 100 (Income.migrate: the neutral
--     rate, NO roll); a `yieldPct` that is there is never touched.
--   * `catchMeters` is never invented: a record without one keeps none (never today's depth record,
--     never the current reach).
--   * nothing else changes: the wallet, the Cosmic rank, `paid`, the gym, the bag, passes, receipts.
--     (No interval is ever paid at the new rates retroactively: there is no offline income, the
--     session clock `lastAccrue` restarts at the load, see Profile.restore.)
--   * a record the kit cannot vouch for is left exactly as it is: Profile.restore then fails on it,
--     the Store reports the save and leaves it untouched.
function Profile.migrateSpecimens(data)
	if type(data) ~= "table" then
		return data
	end
	local function stamp(record)
		if type(record) == "table" and record.yieldPct == nil and speciesRecord(record.speciesId) then
			local ok, fields = Cash.migrate(record.speciesId, "migrate", { size = record.size, mutation = record.mutation, catchMeters = record.catchMeters })
			if ok then
				record.yieldPct = fields.yieldPct
			end
		end
	end
	if type(data.slots) == "table" then
		for _, slot in pairs(data.slots) do
			stamp(slot)
		end
	end
	stamp(data.pendingCatch)
	return data
end

function Profile.migrate(data, say)
	if type(data) ~= "table" or data.schema == Profile.SCHEMA then
		return data
	end
	if data.schema ~= 2 and data.schema ~= 3 and data.schema ~= 4 and data.schema ~= 5 then
		-- schema 1 -> 2 (below): everything inside this block is the phase 7 conversion

	-- the wallet: an old save holds a NUMBER (missing = a new player). Anything else, a digit
	-- string included, is not a balance this code can vouch for: it is kept for review.
	do
		local whole, milli, ok = "0", 0, true
		if data.coins ~= nil then
			whole, milli, ok = Cash.fromLegacy(data.coins)
		end
		if ok then
			local carry = data.carry
			if isFinite(carry) and carry >= 0 and carry < 1 then
				milli = milli + math.floor(carry * 1000) -- thousandths, rounded down
			end
			if milli >= 1000 then
				whole = BigCash.add(whole, "1")
				milli = milli - 1000
			end
			data.coins, data.milli = whole, milli
		else
			data.legacyCoins = { coins = reviewValue(data.coins), carry = reviewValue(data.carry) }
			data.coins, data.milli = "0", 0
			(say or warn)("[Profile] a saved balance could not be converted exactly (" .. tostring(data.legacyCoins.coins) .. "): it is kept in legacyCoins for review and the wallet starts at 0")
		end
	end
	data.carry = nil

	-- creatures: variants, no frozen rate
	if type(data.slots) == "table" then
		for _, slot in pairs(data.slots) do
			if type(slot) == "table" then
				slot.size = sizeOf(slot.size)
				slot.mutation = mutationOf(slot.mutation)
				slot.rate = nil
			end
		end
	end
	if type(data.pendingCatch) == "table" then
		data.pendingCatch.size = sizeOf(data.pendingCatch.size)
		data.pendingCatch.mutation = mutationOf(data.pendingCatch.mutation)
	end

	-- Cosmic rank, depth record (a chain index is neither created nor read any more)
	local strength = (isInteger(data.strength) and data.strength >= 0) and data.strength or 0
	local landing = CatchMath.depthForStrength(strength)
	if not (data.cosmicStage == 0 or data.cosmicStage == 1 or data.cosmicStage == 2 or data.cosmicStage == 3) then
		data.cosmicStage = 0
	end
	if not (isFinite(data.bestLanded) and data.bestLanded >= 0) then
		-- (phase 9) never from Strength: only a logged catch proves a landing
		data.bestLanded = confirmedDepth(data)
	end

	-- purchase history: cash amounts as digit strings
	if type(data.cashReceipts) == "table" then
		for _, record in pairs(data.cashReceipts) do
			if type(record) == "table" and not isCash(record.coins) then
				local amount, _, ok = Cash.fromLegacy(record.coins)
				if ok then
					record.coins = amount
				else
					record.legacyCoins = reviewValue(record.coins)
					record.coins = "0"
				end
			end
		end
	end

		data.schema = 2
	end

	-- schema 2 -> 3: the manual gym
	Profile.migrateGym(data)
	-- schema 3 -> 4: the Bait Shop bag
	Profile.migrateBait(data)
	-- schema 4 -> 5: one earnings roll per fish (old records: 100, no roll; no landing invented)
	Profile.migrateSpecimens(data)
	-- schema 5 -> 6: permanent bait (the kit's bag migration) and a rarity label on every old copy
	Profile.migrateRarity(data)
	data.schema = Profile.SCHEMA
	return data
end

-- where the one warning of an unconvertible balance goes when the game itself migrates a save
-- (tests point it at a collector)
Profile.migrationWarn = warn

-- Store's versioned hook: [fromVersion] = function(data) -> data (each runs the whole idempotent chain)
local function migrateSave(data)
	return Profile.migrate(data, Profile.migrationWarn)
end
Profile.migrations = {
	[1] = migrateSave, -- before phase 7: numeric coins
	[2] = migrateSave, -- phase 7: no gym yet
	[3] = migrateSave, -- phase 8: the bait ladder, no bag yet
	[4] = migrateSave, -- phase 9 .. 11: no earnings roll per fish yet (yieldPct / catchMeters)
	[5] = migrateSave, -- phase 12 .. 16: bait in portions (`stock`), no rarity on a copy
}

-- The copy fields of a saved record, validated by the kit (Income.migrate through Cash.migrate):
-- yieldPct (a missing one is the neutral 100, no roll), catchMeters (nil stays nil for an old
-- copy), and for a copy caught since phase 17 its own rarity, stage and landing. A record the kit
-- cannot vouch for (an unknown yield, a landing that is no whole metre inside the creature's own
-- biome, a v2 copy without a valid rarity) is NOT repaired: this throws, so Profile.restore fails,
-- the Store says so ("a saved profile could not be read") and the stored save stays exactly as it is.
local function savedSpecimen(species, record, where)
	local ok, fields = Cash.migrate(species.id, where, record)
	if not ok then
		error(string.format("saved specimen is malformed (%s, %s: yieldPct %s, catchMeters %s, rarity %s, version %s, reason %s)", where, tostring(species.id),
			tostring(reviewValue(record.yieldPct)), tostring(reviewValue(record.catchMeters)), tostring(reviewValue(record.tierName)), tostring(reviewValue(record.depthVersion)), tostring(fields)), 0)
	end
	local copy = table.clone(record)
	copy.yieldPct, copy.catchMeters = fields.yieldPct, fields.catchMeters
	copy.tierName, copy.depthVersion = fields.tierName, fields.depthVersion
	return copyOf(species, copy) -- as saved; never rolled, never invented
end

-- Bait Run uses stable run tokens. Tank UIDs are session-local, so a quote
-- cannot authorize a fusion after restore. A receipt may only be replayed.
local function restoreTidebound(p, data)
	local sequence = data.manualSequence
	if sequence ~= nil then
		assert(isInteger(sequence) and sequence >= 0 and sequence < 2^53, "Invalid manual catch sequence")
		p.manualSequence = sequence
	end
	if data.tidebound == nil then return end
	local state = deepCopy(data.tidebound)
	assert(type(state) == "table" and (state.version == nil or state.version == 1), "Unsupported Tidebound save")
	state.quote = nil
	if state.counter == nil then state.counter = 0 end
	assert(isInteger(state.counter) and state.counter >= 0 and state.counter <= 4, "Invalid Bait Run progress")
	if state.lastSerial ~= nil then
		assert(isInteger(state.lastSerial) and state.lastSerial >= 0 and state.lastSerial < 2^53, "Invalid Bait Run serial")
		p.manualSequence = math.max(p.manualSequence, state.lastSerial)
	end
	for _, key in ipairs({ "bites", "skips", "fusions" }) do
		local history = state[key]
		if history ~= nil then
			assert(type(history) == "table" and #history <= 12, "Invalid Tidebound receipt history")
			for _, entry in ipairs(history) do
				assert(type(entry.token) == "string" and type(entry.response) == "table" and entry.response.ok == true, "Invalid Tidebound receipt")
			end
		end
	end
	if state.offers ~= nil then
		assert(type(state.offers) == "table" and #state.offers <= 3, "Invalid Bait Run queue")
		for _, offer in ipairs(state.offers) do
			assert(type(offer.uid) == "string" and isCash(offer.bonus) and isFinite(offer.expiresAt), "Invalid Bait Run offer")
		end
	end
	p.tidebound = state
end

-- Turn loaded data into a valid profile for this build (Store calls it after a load). Everything
-- is checked field by field; unknown creatures, trails and minis are dropped; receipts and the
-- last boosted result are kept exactly as saved. Throws when `data` is not a table.
function Profile.restore(data, now)
	if type(data) ~= "table" then
		error("saved profile is not a table", 0)
	end
	if data.schema ~= Profile.SCHEMA then
		data = Profile.migrate(deepCopy(data), Profile.migrationWarn) -- an older save: converted once (see Profile.migrate)
	end
	local p = Profile.new(now)
	restoreTidebound(p, data)
	if isInteger(data.strength) and data.strength >= 0 then
		p.strength = data.strength
	end
	if isCash(data.coins) then
		p.coins = data.coins
	end
	if isInteger(data.milli) and data.milli >= 0 and data.milli < 1000 then
		p.milli = data.milli
	end
	if data.legacyCoins ~= nil then
		p.legacyCoins = deepCopy(data.legacyCoins) -- an unconverted old balance, kept for review
	end
	if data.chainIndex ~= nil then
		p.chainIndex = reviewValue(data.chainIndex) -- the paid chain of phase 7: inert, kept as saved, never read
	end
	if data.cosmicStage == 1 or data.cosmicStage == 2 or data.cosmicStage == 3 then
		p.cosmicStage = data.cosmicStage
	end
	if isFinite(data.bestLanded) and data.bestLanded >= 0 then
		p.bestLanded = math.floor(data.bestLanded)
	end
	if type(data.paid) == "table" then
		if type(data.paid.cosmic) == "table" then
			for key, price in pairs(data.paid.cosmic) do
				if type(key) == "string" and isCash(price) then
					p.paid.cosmic[key] = price
				end
			end
		end
		if type(data.paid.chain) == "table" then
			-- what was paid for chain links in phase 7: inert history (never read by the game, never
			-- refunded or converted here), kept for a later decision
			local history = {}
			for key, price in pairs(data.paid.chain) do
				if type(key) == "string" and isCash(price) then
					history[key] = price
				end
			end
			if next(history) ~= nil then
				p.paid.chain = history
			end
		end
	end
	p.aurora = data.aurora == true
	if type(data.paid) == "table" and isCash(data.paid.aurora) then
		p.paid.aurora = data.paid.aurora
	end
	-- the Bait Shop bag, field by field: known baits only, ownership exactly as saved, a selection
	-- only when it is owned; the slam serial and the last purchase / slam exactly as saved
	local bag = type(data.bait) == "table" and data.bait or nil
	if bag then
		if bag.version ~= 2 then
			-- (Profile.migrate converts every older save; a bag that is still in the old shape here is
			-- converted by the very same rule, on a copy)
			local holder = { bait = deepCopy(bag) }
			bag = BaitService.Migrate(holder, BaitService.SparseHistory(holder))
		end
		if type(bag.owned) == "table" then
			for id, owned in pairs(bag.owned) do
				if foodById[id] and owned == true then
					p.bait.owned[id] = true
				end
			end
		end
		local chosen = foodById[bag.equipped]
		if chosen and p.bait.owned[chosen.id] == true then
			p.bait.equipped = chosen.id
		end
		p.bait.feast = bag.feast == true
		if isInteger(bag.slamSerial) and bag.slamSerial >= 0 then
			p.bait.slamSerial = bag.slamSerial
		end
		if type(bag.lastPurchase) == "table" and isInteger(bag.lastPurchase.serial) then
			p.bait.lastPurchase = deepCopy(bag.lastPurchase)
		end
		if type(bag.lastSlam) == "table" and isInteger(bag.lastSlam.serial) then
			p.bait.lastSlam = deepCopy(bag.lastSlam)
			p.bait.slamSerial = math.max(p.bait.slamSerial, bag.lastSlam.serial)
		end
	end
	-- the old 5-rung ladder of an older save: inert, kept as saved, never read
	if type(data.baits) == "table" and data.baits[2] == true then
		local kept = {}
		for i, owned in ipairs(data.baits) do
			kept[i] = owned == true
		end
		p.baits = kept
	end
	local ladder = data.ladderBait
	if ladder == nil and type(data.bait) == "number" then
		ladder = data.bait
	end
	if ladder ~= nil and ladder ~= 1 then
		p.ladderBait = reviewValue(ladder)
	end
	if isInteger(data.stationLevel) and LEVELS[data.stationLevel] then
		p.stationLevel = data.stationLevel -- a station bought before phase 7: kept as saved (Profile.migrateGym reads it once)
	end
	-- the gym: exactly as saved. A save without one gets it here by the rule of Profile.migrateGym.
	-- GymSession.initialize validates what is there and throws on anything it cannot vouch for, so a
	-- broken gym save is never reset or overwritten (Store then leaves the stored profile untouched).
	p.gym = nil
	if data.gym ~= nil then
		local saved = type(data.gym) == "table" and data.gym or {}
		-- (phase 12) the rep carry in fifths: as saved; a save from before it has none = 0. A carry
		-- that is not a whole number 0..4 fails the validation below like any other broken gym field.
		local carryS, carryX = saved.carryS, saved.carryX
		if carryS == nil then
			carryS = 0
		end
		if carryX == nil then
			carryX = 0
		end
		p.gym = { schema = saved.schema, barId = saved.barId, level = saved.level, xp = saved.xp, carryS = carryS, carryX = carryX }
	end
	GymSession.initialize(Profile.gymView(p), purchasedBar(data))
	if type(data.passes) == "table" then
		for _, key in ipairs(PASS_KEYS) do
			p.passes[key] = data.passes[key] == true
		end
	end
	resizeSlots(p)

	-- the tank: names come from the current catalogue, uids are handed out again (so no uid can ever
	-- be in two slots); every copy keeps its own rarity, size, mutation, earnings roll and landing
	-- exactly as saved; income is recalculated from that record
	local uidMap, slotUidMap = {}, {} -- (phase 22) [saved uid] = this session's uid (records, featured)
	if type(data.slots) == "table" then
		local highest = 0
		for index, slot in pairs(data.slots) do
			if isInteger(index) and index >= 1 and index <= 64 and type(slot) == "table" and speciesRecord(slot.speciesId) and index > highest then
				highest = index
			end
		end
		while #p.slots < highest do
			table.insert(p.slots, false) -- never drop a creature (a pass that is not seen any more)
		end
		for index = 1, highest do
			local slot = data.slots[index]
			local species = type(slot) == "table" and speciesRecord(slot.speciesId) or nil
			if species then
				local copy = savedSpecimen(species, slot, "slot " .. index) -- as saved; never rolled, never invented
				copy.uid = nil
				local entry = makeEntry(p, species, copy)
				entry.pinned = slot.pinned == true
				p.slots[index] = entry
				if isInteger(slot.uid) then
					uidMap[slot.uid] = entry.uid
					slotUidMap[slot.uid] = entry.uid
				end
				p.firstDockDone = true
			end
		end
	end
	if type(data.log) == "table" then
		for speciesId, count in pairs(data.log) do
			if speciesRecord(speciesId) and isInteger(count) and count >= 1 then
				p.log[speciesId] = count
			end
		end
	end
	if isInteger(data.catches) and data.catches >= 0 then
		p.catches = data.catches
	end
	if data.firstDockDone == true then
		p.firstDockDone = true
	end
	if isInteger(data.zoneChoice) and data.zoneChoice >= 1 and data.zoneChoice < Profile.unlocked(p) then
		p.zoneChoice = data.zoneChoice
	end

	if type(data.trails) == "table" then
		if type(data.trails.owned) == "table" then
			for id, owned in pairs(data.trails.owned) do
				if owned == true and trailById[id] then
					p.trails.owned[id] = true
				end
			end
		end
		if p.trails.owned[data.trails.equipped] == true then
			p.trails.equipped = data.trails.equipped
		end
	end

	local bucket = data.LuckyShop
	if type(bucket) == "table" then
		if isInteger(bucket.charges) and bucket.charges >= 0 then
			p.LuckyShop.charges = bucket.charges
		end
		if type(bucket.minis) == "table" then
			for miniId, count in pairs(bucket.minis) do
				if type(miniId) == "string" and LuckyOdds.minis[miniId] and isInteger(count) and count >= 1 then
					p.LuckyShop.minis[miniId] = count
				end
			end
		end
		if type(bucket.receipts) == "table" then
			p.LuckyShop.receipts = deepCopy(bucket.receipts) -- purchase history is never dropped
		end
		if type(bucket.last) == "table" and isInteger(bucket.last.serial) then
			p.LuckyShop.last = deepCopy(bucket.last)
		end
	end
	if Profile.miniCount(p, data.equippedMini) >= 1 then
		p.equippedMini = data.equippedMini
	end
	if type(data.cashReceipts) == "table" then
		p.cashReceipts = deepCopy(data.cashReceipts)
	end
	if isInteger(data.serial) and data.serial >= 0 then
		p.serial = data.serial
	end
	if p.LuckyShop.last and p.LuckyShop.last.serial > p.serial then
		p.serial = p.LuckyShop.last.serial
	end
	if type(data.pendingCatch) == "table" and speciesRecord(data.pendingCatch.speciesId) then
		local pending = savedSpecimen(speciesRecord(data.pendingCatch.speciesId), data.pendingCatch, "pendingCatch") -- the copy as saved with the catch
		pending.speciesId = data.pendingCatch.speciesId
		pending.serial = isInteger(data.pendingCatch.serial) and data.pendingCatch.serial or nil
		pending.baitSerial = isInteger(data.pendingCatch.baitSerial) and data.pendingCatch.baitSerial or nil
		pending.boosted = data.pendingCatch.boosted == true
		pending.paid = (pending.paid == true or data.pendingCatch.boosted == true) or nil
		pending.paidDerived = pending.paid
		pending.uid = Profile.newUid(p)
		p.pendingCatch = pending
		if isInteger(data.pendingCatch.uid) then
			uidMap[data.pendingCatch.uid] = pending.uid
		end
	end
	-- (phase 22) records and the featured copy, as saved, their uids moved to this session's
	-- numbering; an old save (no recordsVersion) is back-filled ONCE from what it holds
	p.records = savedRecords(data, uidMap)
	p.recordsVersion = data.recordsVersion == Profile.RECORDS_VERSION and Profile.RECORDS_VERSION or nil
	p.featured = isInteger(data.featured) and slotUidMap[data.featured] or nil
	Profile.backfillRecords(p)
	return p
end

-- Apply a revalidated, server-only receipt inside a private transaction draft.
-- Normal fusions preserve the surviving slot. A full tank may include the
-- freshly caught fish in the trio. If that copy wins, dock it in the lower
-- of the two vacated slots without constructing a new identity or a new roll.
-- The caller settles time at the old rate first. No cash or extra catch here.
function Profile.applyFusion(profile, receipt)
	local result, used = receipt.fish, receipt.removed
	assert(receipt.ok == true and #used == 2 and isInteger(result.evolution)
		and result.evolution >= 1 and result.evolution <= 4, "Invalid fusion receipt")
	local carried = receipt.carriedUid
	local pending = profile.pendingCatch
	if carried ~= nil then
		assert(pending and tostring(pending.uid) == carried and not Profile.firstEmptySlot(profile)
			and not uidDocked(profile, pending), "Carried fish unavailable")
	end
	local indexes, seen = {}, {}
	local paid, survivor, best = false, nil, nil
	local stage = Profile.cosmicStage(profile)
	for i = 1, 3 do
		local key = if i == 1 then result.uid else used[i - 1]
		local uid = tonumber(key)
		assert(isInteger(uid) and uid > 0 and tostring(uid) == key and not seen[key], "Invalid fusion UID")
		seen[key] = true
		local index = if key == carried then 0 else slotOfUid(profile, uid)
		assert(index, "Fusion input no longer present")
		local row = if index == 0 then pending else profile.slots[index]
		assert(row.speciesId == result.id and (row.evolution or 0) + 1 == result.evolution
			and not row.pinned and not row.locked and profile.featured ~= uid, "Fusion input changed")
		local rate = assert(Cash.baseRecordRate(row, stage))
		if i == 1 then
			survivor, best = row, rate
		else
			assert(row.tier == survivor.tier and BigCash.compare(best, rate) >= 0, "Fusion specimen mismatch")
		end
		paid = paid or row.paid == true or row.paidDerived == true
		indexes[i] = index
	end
	assert(carried == nil or seen[carried], "Carried fish not in fusion")

	local keep = indexes[1]
	if keep == 0 then
		keep = math.min(indexes[2], indexes[3])
		survivor = makeEntry(profile, assert(speciesRecord(result.id)), pending)
	end
	survivor.evolution = result.evolution
	if paid then survivor.paid, survivor.paidDerived = true, true end
	for i = 2, 3 do
		if indexes[i] ~= 0 then profile.slots[indexes[i]] = false end
	end
	profile.slots[keep] = survivor
	if carried ~= nil then profile.pendingCatch = nil end
	if profile.tidebound then profile.tidebound.quote = nil end
	Profile.checkFeatured(profile)
	return true, keep
end

-- Store detected a newer *same-session* revision after a lost acknowledgement.
-- New receipts are a suffix of a bounded FIFO, never a reason to copy a wallet
-- or a tank from storage. Anchor the suffix at the last receipt we did see.
local function mergeHistory(mine, theirs, key, apply)
	local saved = theirs[key]
	if not saved or #saved == 0 then return end
	local live = mine[key] or {}
	local start = 1
	if #live > 0 then
		for _, known in ipairs(live) do
			if known.token == saved[#saved].token then return end
		end
		for i = #saved, 1, -1 do
			if saved[i].token == live[#live].token then
				start = i + 1
				break
			end
		end
		-- Never guess which old, evicted receipts have paid out.
		assert(start > 1, "Tidebound receipt histories diverged")
	end
	for i = start, #saved do
		local entry = saved[i]
		assert(entry.response.ok == true and type(entry.token) == "string", "Invalid Tidebound commit")
		apply(entry.token, entry.response)
	end
	mine[key] = deepCopy(saved)
end

local function reconcileTidebound(base, stored)
	local theirs = stored.tidebound
	if not theirs then return end
	local mine = base.tidebound or { version = 1, counter = 0 }
	base.tidebound = mine
	base.manualSequence = math.max(base.manualSequence or 0, stored.manualSequence or 0, theirs.lastSerial or 0)
	if (theirs.lastSerial or 0) > (mine.lastSerial or 0) then
		-- An unacknowledged manual bait catch may also have created an offer.
		mine.lastSerial, mine.counter = theirs.lastSerial, theirs.counter
		mine.offers = deepCopy(theirs.offers or {})
	end
	mergeHistory(mine, theirs, "bites", function(token, reply)
		if reply.won then
			assert(isCash(reply.reward), "Invalid Bait Run grant")
			credit(base, reply.reward)
		end
		local offers = mine.offers or {}
		for i = #offers, 1, -1 do
			if offers[i].uid == token then table.remove(offers, i) end
		end
	end)
	mergeHistory(mine, theirs, "fusions", function(_, reply)
		Profile.applyFusion(base, reply)
	end)
end

-- Store calls this when the data store holds a write of ours that this server never saw confirmed
-- (a lost acknowledgement). `base` is a copy of the live profile, `stored` what the store holds.
-- Paid state that only the store knows about is folded into `base`; everything else stays as it
-- is in `base`. Safe to call when nothing is new (then nothing changes). Returns base.
--   * LuckyShop bucket: taken from `stored` when it knows a receipt or a boosted serial that
--     `base` does not (the bucket only ever changes inside Store.atomic, so it is then strictly newer);
--     the catch of such a boosted slam is counted and left as `pendingCatch` (or settled at once
--     when another catch is already pending).
--   * cash packs: receipts unknown to `base` are added with their cash (exact).
--   * a Cosmic rank the store has and `base` has not (a purchase whose acknowledgement was
--     lost): taken over, and what the store says was paid for it is debited (never below zero),
--     so the purchase is neither lost nor free.
--   * the gym (bar, level, xp, the rep carry) and the old chain fields are never taken from `stored`: a bar is
--     bought on the live profile itself (debit and bar together), so `base` is never behind.
function Profile.reconcile(base, stored)
	if type(stored) ~= "table" then
		return base
	end
	reconcileTidebound(base, stored)
	if type(base.LuckyShop) ~= "table" then
		base.LuckyShop = { charges = 0, minis = {}, receipts = {} }
	end
	local mine = base.LuckyShop
	local theirs = stored.LuckyShop
	if type(theirs) == "table" then
		local mySerial = (type(mine.last) == "table" and isInteger(mine.last.serial)) and mine.last.serial or 0
		local theirSerial = (type(theirs.last) == "table" and isInteger(theirs.last.serial)) and theirs.last.serial or 0
		local ahead = theirSerial > mySerial
		if not ahead and type(theirs.receipts) == "table" then
			for purchaseId in pairs(theirs.receipts) do
				if type(mine.receipts) ~= "table" or mine.receipts[purchaseId] == nil then
					ahead = true
					break
				end
			end
		end
		if ahead then
			base.LuckyShop = deepCopy(theirs)
			if theirSerial > mySerial then
				local speciesId = theirs.last.id
				if speciesRecord(speciesId) then
					Profile.recordCatch(base, speciesId)
					-- the copy resolved for that slam was saved with it (the pending catch of that write, or
					-- the result's own `catch`): its rarity, traits and landing; never a new roll
					local saved = stored.pendingCatch
					local same = type(saved) == "table" and saved.serial == theirSerial
					local source = (same and saved) or (type(theirs.last.catch) == "table" and theirs.last.catch) or {}
					local specimen = copyOf(speciesRecord(speciesId), source)
					specimen.speciesId = speciesId
					specimen.serial = theirSerial
					specimen.boosted = true
					specimen.paid = true
					specimen.uid = Profile.newUid(base)
					if base.pendingCatch == nil then
						base.pendingCatch = specimen
					else
						Profile.settleCatch(base, base.lastAccrue, speciesId, specimen)
					end
				end
				if not isInteger(base.serial) or base.serial < theirSerial then
					base.serial = theirSerial
				end
			end
		end
	end
	if type(stored.cashReceipts) == "table" then
		if type(base.cashReceipts) ~= "table" then
			base.cashReceipts = {}
		end
		for purchaseId, record in pairs(stored.cashReceipts) do
			if base.cashReceipts[purchaseId] == nil and type(record) == "table" then
				base.cashReceipts[purchaseId] = deepCopy(record)
				if isCash(record.coins) then
					base.coins = BigCash.add(base.coins, record.coins)
				end
			end
		end
	end

	-- a Cosmic rank bought in a write whose answer never arrived
	if type(base.paid) ~= "table" then
		base.paid = { cosmic = {} }
	end
	local function takeOver(field, group, prefix, mine, theirs)
		if not (isInteger(theirs) and theirs > mine) then
			return
		end
		if type(base.paid[group]) ~= "table" then
			base.paid[group] = {}
		end
		local records = type(stored.paid) == "table" and type(stored.paid[group]) == "table" and stored.paid[group] or {}
		for step = mine + 1, theirs do
			local key = prefix .. tostring(step)
			local price = records[key]
			if isCash(price) and base.paid[group][key] == nil then
				base.paid[group][key] = price
				if BigCash.compare(base.coins, price) >= 0 then
					base.coins = BigCash.sub(base.coins, price)
				else
					base.coins = "0"
				end
			end
		end
		base[field] = theirs
	end
	if stored.cosmicStage == 1 or stored.cosmicStage == 2 or stored.cosmicStage == 3 then
		takeOver("cosmicStage", "cosmic", "s", savedStage(base), stored.cosmicStage)
	end
	-- the Aurora Pearl bought in a write whose answer never arrived: taken over and paid for
	if stored.aurora == true and base.aurora ~= true then
		base.aurora = true
		local price = type(stored.paid) == "table" and stored.paid.aurora or nil
		if isCash(price) and base.paid.aurora == nil then
			base.paid.aurora = price
			base.coins = BigCash.compare(base.coins, price) >= 0 and BigCash.sub(base.coins, price) or "0"
		end
	end
	-- the Bait Shop: a bait bought, or (only when baited catches are written durably) a baited catch
	-- committed, in a write whose answer never arrived (the store knows a purchase / slam serial
	-- that `base` does not). The purchase is taken over with its exact debit: the bait is owned for
	-- good and equipped, as the purchase did. The catch is counted and left as `pendingCatch` (or
	-- settled at once when another catch is pending). NOTHING of the bait is consumed. Never twice:
	-- the serial is then known to `base`.
	local theirBag = stored.bait
	if type(theirBag) == "table" then
		local myBag = ensureBag(base)
		local bought = theirBag.lastPurchase
		local myBought = (type(myBag.lastPurchase) == "table" and isInteger(myBag.lastPurchase.serial)) and myBag.lastPurchase.serial or 0
		if type(bought) == "table" and isInteger(bought.serial) and bought.serial > myBought and foodById[bought.id] then
			if isCash(bought.cost) and myBag.owned[bought.id] ~= true then
				base.coins = BigCash.compare(base.coins, bought.cost) >= 0 and BigCash.sub(base.coins, bought.cost) or "0"
			end
			myBag.owned[bought.id] = true
			myBag.equipped = bought.id
			myBag.lastPurchase = deepCopy(bought)
		end
		local slam = theirBag.lastSlam
		local mySlam = (type(myBag.lastSlam) == "table" and isInteger(myBag.lastSlam.serial)) and myBag.lastSlam.serial or 0
		if type(slam) == "table" and isInteger(slam.serial) and slam.serial > mySlam then
			local slamSpecies = speciesRecord(slam.speciesId or slam.id)
			if slamSpecies then
				Profile.recordCatch(base, slamSpecies.id)
				local saved = stored.pendingCatch
				local same = type(saved) == "table" and saved.baitSerial == slam.serial
				local specimen = copyOf(slamSpecies, same and saved or slam) -- the copy BaitService committed; never a new roll
				specimen.speciesId = slamSpecies.id
				specimen.baitSerial = slam.serial
				specimen.boosted = false
				specimen.paid = true
				specimen.uid = Profile.newUid(base)
				if base.pendingCatch == nil then
					base.pendingCatch = specimen
				else
					Profile.settleCatch(base, base.lastAccrue, slamSpecies.id, specimen)
				end
				if isFinite(slam.depth) then
					Profile.recordLanding(base, slam.depth)
				end
			end
			myBag.lastSlam = deepCopy(slam)
			if not isInteger(myBag.slamSerial) or myBag.slamSerial < slam.serial then
				myBag.slamSerial = slam.serial
			end
		end
	end
	if isFinite(stored.bestLanded) and (not isFinite(base.bestLanded) or stored.bestLanded > base.bestLanded) then
		base.bestLanded = math.floor(stored.bestLanded)
	end
	return base
end

-- old names (phase 2 called the pull-up station a "rig")
Profile.rigCount = Profile.stationCount
Profile.rigAt = Profile.stationAt
Profile.rigInfo = Profile.stationInfo
Profile.nextRig = Profile.nextStation
Profile.buyRig = Profile.buyStation

----------------------------------------------------------------------------------------
-- the `snapshot` table of the contract. Does not mutate the profile.
-- extras = { state = "Idle"|"Charging"|"Pending", pending = result | nil, studio = boolean }
----------------------------------------------------------------------------------------
function Profile.snapshot(profile, now, extras)
	extras = extras or {}
	if not isFinite(now) then
		now = profile.lastAccrue
	end

	local strength = profile.strength
	local reach, rawDepth = Profile.reach(profile) -- the landing depth (2 x Strength, at least 10 m), 2 x Strength
	local unlocked = Profile.zoneIndexForDepth(reach)
	local zoneIndex, fishDepth = Profile.fishing(profile)
	local coins, milli = Profile.walletAt(profile, now) -- settled up to `now` (nothing is changed)
	local zoneChoice = nil
	if zoneIndex ~= unlocked then
		zoneChoice = zoneIndex
	end

	local station = Profile.stationInfo(profile)
	local nextStation = Profile.nextStation(profile)
	local nextRig = deepCopy(nextStation)

	-- phase 5
	local luck = Profile.luck(profile, extras) -- extras carry baitEligible / feastOwned / feastConfigured
	local minis = {}
	for _, mini in ipairs(LuckyOdds.minis) do
		local count = Profile.miniCount(profile, mini.id)
		if count > 0 then
			minis[mini.id] = count
		end
	end
	local passes = {}
	for _, key in ipairs(PASS_KEYS) do
		passes[key] = hasPass(profile, key)
	end
	local trailsOwned = {}
	for id, owned in pairs(profile.trails.owned) do
		if owned == true then
			trailsOwned[id] = true
		end
	end

	-- the slam bar: `gate` / `repsToGate` describe the NEXT SLAM BAR (cosmetic; the next zone is `nextZone`)
	local levelInfo = Profile.levelInfo(strength)
	local gateInfo = nil
	if levelInfo.nextAt then
		gateInfo = {
			name = levelInfo.nextName,
			depth = levelInfo.nextAt * T.metersPerStrength,
			level = levelInfo.index + 1,
			at = levelInfo.nextAt,
		}
	end

	local slots = {}
	local featured = Profile.featuredUid(profile) -- (phase 22) the featured copy while it is in the tank
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot then
			slots[i] = {
				featured = (featured ~= nil and slot.uid == featured) or nil, -- (phase 22) true on the featured copy's row
				uid = slot.uid,
				speciesId = slot.speciesId,
				evolution = slot.evolution or 0,
				name = slot.name,
				rate = Profile.slotRate(profile, i), -- digit string: this creature's own $/s right now
				sell = Profile.releaseValue(profile, slot.speciesId, slot), -- digit string: what selling it pays right now (= what Release pays for it)
				tier = slot.tier, -- the COPY's rarity 1..6 (never looked up from the species)
				tierName = slot.tierName or Cash.tierNames[slot.tier], -- "Common" .. "Secret"
				legacy = slot.depthVersion ~= 2 or nil, -- true = a copy saved before phase 17 (its historical rate, the species' old rarity as its label)
				variantOddsText = slot.oddsText, -- the kit's species-plus-rarity caption saved with the copy ("1 in 330,000") | nil
				variantWeight = slot.variantWeight,
				variantTotal = slot.variantTotal,
				poolSize = slot.poolSize, -- (phase 20) only on a copy rolled among nine species (absent = six)
				pinned = slot.pinned,
				size = sizeOf(slot.size),
				mutation = mutationOf(slot.mutation),
				yieldPct = yieldOf(slot.yieldPct), -- (phase 12) this copy's saved earnings roll, 100 .. 400 (already inside `rate` and `sell`)
				catchMeters = slot.catchMeters, -- (phase 12) the landing it was caught at, whole metres | nil = unknown
			}
		else
			slots[i] = false
		end
	end

	local log = {}
	for speciesId, count in pairs(profile.log) do
		log[speciesId] = count
	end

	return {
		serverTime = now,
		strength = strength,
		depth = reach, -- the landing depth: 2 x Strength (never less than 10 m). Cash never changes it.
		rawDepth = rawDepth, -- 2 x Strength, exactly
		fishDepth = fishDepth, -- how deep the next lift dives (less than `depth` only with a zoneChoice)
		coins = coins, -- the wallet at serverTime: whole dollars, a digit string
		milli = milli, -- ... and the thousandths still owed, 0..999
		rate = Profile.totalRate(profile), -- tank $/s, passes included, a digit string. The live balance
		-- on the client is Cash.settle(coins, rate, msSinceThisSnapshot, milli).
		cosmic = Profile.cosmicInfo(profile, coins), -- { enabled, stage, multiplier, bestDepth, next = { stage, multiplier, price, needDepth, depthOk, canBuy } | nil }
		pearl = luck.normal, -- = luck.normal (the old name)
		luck = luck, -- { base, bonus, feast (applied), normal, perfect, auto (= base: an AUTO lift gets no bait bonus, no Feast, no Perfect), boosted = 100 }: the luck the next lift can use (Profile.luck)
		aurora = Profile.auroraInfo(profile), -- { owned, price = "500" }: the Aurora Pearl (base luck 2 -> 5)
		baitShop = Profile.baitShop(profile, extras), -- { eligible, bestLanded, equipped, feast = { on, owned, configured, robux }, items x 12 { .., permanent, unlocked, owned, equipped } } (no stock / portions; the shop is the `Market` remote)
		specimen = Profile.specimenInfo(profile), -- (phase 12) the earnings-roll disclosure for the next lift: { sizes, mutations, yields, totalPerRoll, voidBands, depthFactor, targetMeters, cosmicMultiplier, cosmicOnlyIn, rounding }
		lucky = {
			charges = Profile.charges(profile), -- saved 100x slam charges
			minis = minis, -- { [miniId] = count }
			equippedMini = profile.equippedMini, -- miniId | nil
			secretSeen = (minis.mini_the_last_whale or 0) > 0,
			eligible = extras.eligible == true, -- paid random items allowed for this player (policy)
			products = extras.products or {}, -- { [key] = { id, configured, price?, kind, ... } }
		},
		passes = passes, -- { strong, rich, sweep, space }
		autoAllowed = passes.sweep, -- AUTO lift needs the `sweep` pass
		trails = { owned = trailsOwned, equipped = profile.trails.equipped },
		xpPerRep = station.gain, -- Strength per KIT rep = 1.5 s of training (the owned bar, x2 with `strong`); a 0.6 s rep gives 2/5 of it: see gym.pace
		saved = extras.saved == true, -- the profile is backed by the data store
		saveMode = extras.saveMode or "session", -- "datastore" | "session"
		bait = Profile.baitInfo(profile, extras), -- { version = 2, equipped = id | nil, owned = { [id] = true }, feast = bool } (+ id, name, luck, index: kept for old readers)
		level = levelInfo, -- slam bar (cosmetic, by Strength): { index, name, impact, at, nextAt | nil, progress, nextName | nil, toNext | nil, count }
		slam = Profile.slamInfo(strength), -- the same bar in the kit's words: { tier, name, at, nextAt | nil } (Strength.slam)
		gym = Profile.gymInfo(profile), -- { barId, barName, level, xp, needed, strengthGain, xpGain, next = { id, name, price, strength, xp, ...PerMinute } | nil, strengthPerMinute, xpPerMinute, next*PerMinute, pace, repSeconds, kitRepSeconds, carryS, carryX }
		station = station, -- the PURCHASED pull-up bar: { level = barId, tier = barId, name, xp (XP per kit rep), gain (Strength per kit rep) }
		nextStation = nextStation, -- the next bar to buy: { level, tier, name, price (digit string), strength, xp } | nil when bar 15 is owned
		rig = Profile.stationInfo(profile), -- old name of `station` (same fields, its own table)
		nextRig = nextRig, -- old name of `nextStation`
		zone = zoneRecord(zoneIndex), -- the zone the next lift fishes: { index, id, name, depth }
		zonesUnlocked = unlocked, -- zones 1..zonesUnlocked can be fished
		zoneChoice = zoneChoice, -- index of the earlier zone the player picked, nil = deepest
		nextZone = Profile.nextZone(profile), -- { index, id, name, depth, strength, reps } | nil
		capacity = #profile.slots,
		slots = slots,
		log = log,
		firstDockDone = profile.firstDockDone,
		state = extras.state or "Idle",
		pending = extras.pending,
		quickUnlocked = profile.firstDockDone,
		repsToGate = Profile.repsToLevel(profile), -- exact reps of the server (0.6 s each) on the owned bar to the next SLAM bar | nil
		gate = gateInfo, -- next slam level: { name (slam bar), depth (= at x 2), level, at } | nil
		studio = extras.studio == true,
		records = Profile.recordsView(profile), -- (phase 22) personal records: { largest, richest, deepest, firstSecret, biomes = { bool x 12 }, favourite } (Profile "records")
		featured = featured, -- (phase 22) uid of the featured tank copy | nil
		-- (phase 20) present ONLY while the expansion is on (absent when off: today's snapshot exactly)
		expansion = if Config.expansionEnabled and Config.expansionEnabled() then { enabled = true, perBiome = 9 } else nil,
	}
end

return Profile
