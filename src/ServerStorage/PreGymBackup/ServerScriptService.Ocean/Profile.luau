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
--   * Bait: `profile.baits[i] == true` marks an owned bait (always 1..k without gaps because baits are
--     bought in order), `profile.bait` is the equipped index and `profile.pearl` mirrors its luck (the
--     old pearl factor).
--
-- Progression (phase 7; data: Config.levels = Catalog.levels, Config.tuning.zones = Catalog.zones,
-- maths: Cash.Strength, the owner's kit):
--   * Strength = XP. It starts at 0 and only pull-ups raise it: one accepted rep gives the xp of
--     the level the Strength has reached (Strength.rep), doubled by the `strong` pass, overflow kept.
--   * STATIONS ARE FREE: the pull-up station and the slam bar both follow Strength
--     (Strength.level). Nothing is bought; `profile.stationLevel` of old saves is kept but ignored.
--   * Chain (toggle Config.chainTest()): `profile.chainIndex` 1..12 (1 is free). Landing depth =
--     Strength.view(strength, chainIndex).depth, at least 10 m: Profile.reach. The next link is
--     bought with cash in the current deepest biome: Profile.buyChain. Toggle off: 2 m per
--     Strength, never capped (the old behaviour).
--   * Cosmic ranks (toggle Config.cosmicTest()): `profile.cosmicStage` 0..3, bought with cash at a
--     recorded best landed depth (`profile.bestLanded`): Profile.buyCosmic. Toggle off: rank 0.
--   * A lift fishes the deepest zone its landing depth reaches, or an earlier unlocked zone the
--     player picked (`profile.zoneChoice`, nil = deepest); a picked zone is fished near its bottom.
--   * Income: every active creature earns Cash.rate(id, size, mutation, cosmic rank), recalculated
--     whenever it is needed, never frozen; the tank earns Cash.total (x2 once with `rich`).
--   * "rig" is the old name of the pull-up station: rigInfo / nextRig / rigAt / rigCount / buyRig
--     are kept as aliases and every station record also carries `tier` (= level) and `gain`.
--
-- Phase 5 (Lucky Shop, saving):
--   * The whole profile is plain data (numbers, strings, booleans, tables with string keys or
--     arrays) because Store writes it to the data store as it is. Never put anything else in it.
--     `lastAccrue` / `lastTrainAt` are session clocks: Profile.restore resets them after a load.
--   * Luck: `profile.pearl` is the equipped bait's luck (the bait ladder, Config.tuning.baits). A
--     lift's normal luck is bait x tide x CatchMath.depthLuck(depth): Profile.normalLuck / Profile.luck.
--     The roll itself is LuckyOdds (see LiftService).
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
local Strength = Cash.Strength

local T = Config.tuning

local Profile = {}

Profile.SCHEMA = 2 -- `profile.schema`: 2 = big cash (digit strings), chain, Cosmic ranks, variants
Profile.MAX_STRENGTH = 5e6 -- clamp used by the Studio preview tool only (level 15 starts at 1,600,000)
Profile.MAX_COINS = 2 ^ 53 - 1 -- Studio preview: clamp of a NUMBER handed to setCoins (a digit string is exact)
Profile.MAX_COIN_DIGITS = 100 -- Studio preview: longest digit string setCoins takes (BigCash holds 120)
local MAX_ELAPSED_MS = 2592000000 -- one settlement never covers more than 30 days
-- seconds after an accepted rep before the next one is accepted (the client sends every 1.37 s)
Profile.TRAIN_ACCEPT = T.training.accept or math.max(0, T.training.interval - 0.07)

-- catalogues (ordered). The fallbacks keep this module loadable next to an incomplete Config.
local BAITS = T.baits
if type(BAITS) ~= "table" or #BAITS == 0 then
	BAITS = { { id = "Worm", name = "Worm", price = 0, luck = T.startPearl } }
end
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
local STRENGTH_FACTOR = tonumber(MONEY.strengthFactor) or 2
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

-- luck factor of a bait record (never below 1)
local function luckOf(rec)
	local luck = rec.luck
	if not isFinite(luck) or luck < 1 then
		return 1
	end
	return luck
end

-- whole Strength per rep of a level record's pull-up station (never below 1)
local function xpOf(rec)
	local xp = rec.xp
	if not isFinite(xp) or xp < 1 then
		return 1
	end
	return math.floor(xp)
end

-- highest owned bait index (owned baits are always 1..k)
local function highestBait(profile)
	local highest = 0
	for i = 1, #BAITS do
		if profile.baits[i] then
			highest = i
		else
			break
		end
	end
	return highest
end

local function baitRecord(index)
	local rec = BAITS[index]
	return {
		index = index,
		id = rec.id,
		name = rec.name,
		price = priceOf(rec) or "0", -- a digit string
		luck = luckOf(rec),
	}
end

-- the level 1..15 a Strength has reached: the kit's Strength.level (the same thresholds as
-- Catalog.levelForStrength, which answers for anything that is not a whole Strength)
local function levelOf(strength)
	if isInteger(strength) and strength >= 0 then
		local ok, row = pcall(Strength.level, strength)
		if ok and type(row) == "table" and LEVELS[row.tier] then
			return row.tier, row.xp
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
	return level, xpOf(LEVELS[level])
end

-- the pull-up station of a level (free: it follows Strength). `tier` and `gain` are the old rig
-- names of `level` and `xp`; `at` is the Strength at which the station is reached.
local function stationRecord(level)
	local rec = LEVELS[level]
	local xp = xpOf(rec)
	return {
		level = level,
		name = rec.pull,
		at = rec.at,
		xp = xp,
		tier = level,
		gain = xp,
	}
end

-- the station in use: the level the profile's Strength has reached (never bought)
local function ownedLevel(profile)
	return (levelOf(profile.strength))
end

-- 1 or 2: what the `strong` pass multiplies a rep by
local function workout(profile)
	return hasPass(profile, "strong") and STRENGTH_FACTOR or 1
end

-- exact number of pull-ups from `strength` until `target` Strength is reached, the station (and so
-- the xp per rep) changing on the way exactly as in training
local function repsTo(strength, target, multiplier)
	if not isInteger(strength) or strength < 0 or not isFinite(target) then
		return 0
	end
	local reps, s = 0, strength
	while s < target and reps < 100000 do
		local _, xp = levelOf(s)
		s = s + xp * multiplier
		reps = reps + 1
	end
	return reps
end

local function zoneRecord(index)
	local zone = ZONES[index]
	return { index = index, id = zone.id, name = zone.name, depth = zone.depth }
end

-- the chain index 1..12 the profile owns
local function chainOf(profile)
	local index = profile.chainIndex
	if not isInteger(index) or index < 1 then
		return 1
	end
	return math.min(index, #ZONES)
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

-- a tank record. No rate is stored: income is recalculated from id, size, mutation and Cosmic rank.
local function makeEntry(profile, species, extra)
	return {
		uid = takeUid(profile, extra),
		speciesId = species.id,
		name = species.name,
		tier = species.tier,
		pinned = false,
		size = sizeOf(type(extra) == "table" and extra.size or nil),
		mutation = mutationOf(type(extra) == "table" and extra.mutation or nil),
	}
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
		pearl = luckOf(BAITS[1]), -- luck of the equipped bait (the old pearl factor)
		baits = { true }, -- [index] = true for every owned bait (the first one is free)
		bait = 1, -- equipped bait index
		chainIndex = 1, -- chain length owned: the deepest biome 1..12 the chain reaches (1 is free)
		cosmicStage = 0, -- paid Cosmic rank 0..3 (x1 / x10 / x100 / x1000 on Cosmic Ocean creatures)
		bestLanded = 0, -- deepest confirmed landing in metres (the Cosmic rank test reads it)
		paid = { chain = {}, cosmic = {} }, -- what was paid: chain["c<index>"] / cosmic["s<stage>"] = price (digit string)
		zoneChoice = nil, -- index of an earlier unlocked zone the player wants to fish, nil = deepest
		passes = { strong = false, rich = false, sweep = false, space = false }, -- game passes owned
		trails = { owned = {}, equipped = nil }, -- lift trails: owned[id] = true, equipped = id | nil
		equippedMini = nil, -- Mini Buddy id following the player, or nil
		LuckyShop = { charges = 0, minis = {}, receipts = {} }, -- the Lucky Shop kit's bucket (+ `last`)
		cashReceipts = {}, -- [purchaseId] = { key, productId, coins (digit string) }: cash packs already granted
		serial = 0, -- last boosted-slam serial handed out
		pendingCatch = nil, -- { speciesId, serial | nil, boosted, size, mutation, uid }: caught, not yet docked or released
		slots = slots, -- [i] = false | { uid, speciesId, name, tier, pinned, size, mutation }
		log = {}, -- [speciesId] = times caught
		catches = 0, -- committed lifts this session
		firstDockDone = false,
		lastAccrue = now,
		lastTrainAt = nil,
		nextUid = 1,
	}
end

----------------------------------------------------------------------------------------
-- queries (no mutation)
----------------------------------------------------------------------------------------
-- the Cosmic rank that counts for this profile right now (0 while the Cosmic test is off)
function Profile.cosmicStage(profile)
	return stageOf(profile)
end

-- dollars per second of ONE creature for this profile, a digit string ("0" for anything that is
-- not an earning creature). Recalculated every time: nothing is frozen at dock time.
function Profile.rateOf(profile, speciesId, size, mutation)
	return Cash.rate(speciesId, sizeOf(size), mutationOf(mutation), stageOf(profile)) or "0"
end

-- dollars per second of the creature in a slot ("0" for an empty slot)
function Profile.slotRate(profile, slotIndex)
	local slot = profile.slots[slotIndex]
	if not slot then
		return "0"
	end
	return Profile.rateOf(profile, slot.speciesId, slot.size, slot.mutation)
end

-- dollars per second of the whole tank, a digit string: the sum of the active creatures, then the
-- `rich` pass doubles the sum once
function Profile.totalRate(profile)
	local active = {}
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot then
			table.insert(active, { id = slot.speciesId, size = slot.size, mutation = slot.mutation })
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
			if best == nil or BigCash.compare(Profile.slotRate(profile, i), Profile.slotRate(profile, best)) < 0 then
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
-- bait queries
----------------------------------------------------------------------------------------
function Profile.baitCount()
	return #BAITS
end

-- copy of a bait: { index, id, name, price, luck }, or nil
function Profile.baitAt(index)
	if not isInteger(index) or not BAITS[index] then
		return nil
	end
	return baitRecord(index)
end

function Profile.ownsBait(profile, index)
	return isInteger(index) and profile.baits[index] == true
end

-- the equipped bait: { index, id, name, luck }
function Profile.baitInfo(profile)
	local index = profile.bait
	if not BAITS[index] then
		index = 1
	end
	local rec = baitRecord(index)
	return { index = rec.index, id = rec.id, name = rec.name, luck = rec.luck }
end

-- the next bait that can be bought: { index, id, name, price, luck }, or nil when all are owned
function Profile.nextBait(profile)
	local index = highestBait(profile) + 1
	if not BAITS[index] then
		return nil
	end
	return baitRecord(index)
end

-- index of the owned bait after the equipped one, wrapping round (the shop prompt cycles with it)
function Profile.cycleBait(profile)
	local owned = highestBait(profile)
	if owned < 1 then
		return 1
	end
	local index = profile.bait + 1
	if index > owned or index < 1 then
		index = 1
	end
	return index
end

----------------------------------------------------------------------------------------
-- levels: the slam bar and the pull-up station (both automatic, by Strength; nothing is bought)
----------------------------------------------------------------------------------------
function Profile.levelCount()
	return #LEVELS
end

-- copy of a level: { level, at, xp, pull, slam, impact }, or nil (no price: stations are free)
function Profile.levelAt(level)
	if not isInteger(level) or not LEVELS[level] then
		return nil
	end
	local rec = LEVELS[level]
	return {
		level = level,
		at = rec.at,
		xp = xpOf(rec),
		pull = rec.pull,
		slam = rec.slam,
		impact = rec.impact,
	}
end

-- level 1..15 of the slam bar AND the pull-up station for a Strength (the kit's Strength.level;
-- the same thresholds as Catalog.levelForStrength)
function Profile.slamLevel(strength)
	if not isFinite(strength) then
		return 1
	end
	return (levelOf(strength))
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

-- exact pull-ups from `strength` to `target` Strength with a x`multiplier` workout (1, or 2 with
-- the `strong` pass; default 1): the xp per rep rises on the way as the stations change
function Profile.repsToStrength(strength, target, multiplier)
	if multiplier ~= 2 then
		multiplier = 1
	end
	return repsTo(strength, target, multiplier)
end

-- pull-ups still needed to reach the next level with a x`multiplier` workout (default 1), or nil
-- at the top level
function Profile.repsToLevel(strength, multiplier)
	if not isFinite(strength) then
		strength = 0
	end
	local nextRec = LEVELS[Profile.slamLevel(strength) + 1]
	if not nextRec then
		return nil
	end
	return Profile.repsToStrength(strength, nextRec.at, multiplier)
end

function Profile.stationCount()
	return #LEVELS
end

-- copy of a level's station: { level, name, at, xp, tier, gain }, or nil
function Profile.stationAt(level)
	if not isInteger(level) or not LEVELS[level] then
		return nil
	end
	return stationRecord(level)
end

-- the station in use (the level the Strength has reached): { level, name, xp, tier, gain }
-- (`xp` is the station's own value; `gain` is what a rep really gives: xp, doubled by `strong`)
function Profile.stationInfo(profile)
	local rec = stationRecord(ownedLevel(profile))
	return { level = rec.level, name = rec.name, xp = rec.xp, tier = rec.tier, gain = Profile.trainGain(profile) }
end

-- the next station, reached by Strength alone (free): { level, name, at, xp, reps, tier, gain },
-- or nil at level 15. `reps` = exact pull-ups still needed; `gain` = what a rep gives there.
function Profile.nextStation(profile)
	local level = ownedLevel(profile) + 1
	if not LEVELS[level] then
		return nil
	end
	local rec = stationRecord(level)
	rec.gain = rec.xp * workout(profile)
	rec.reps = repsTo(profile.strength, rec.at, workout(profile))
	return rec
end

-- Strength one accepted training rep gives: the xp of the level the Strength has reached, doubled
-- by the `strong` pass (exactly what Strength.rep adds)
function Profile.trainGain(profile)
	local _, xp = levelOf(profile.strength)
	return xp * workout(profile)
end

-- 1, or 2 with the `strong` pass: what a rep is multiplied by
function Profile.workout(profile)
	return workout(profile)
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

-- how many zones a Strength reaches with a chain of `chainIndex` (nil = no chain limit: the raw
-- 2 m per Strength)
function Profile.zonesUnlocked(strength, chainIndex)
	return Profile.zoneIndexForDepth(CatchMath.landingDepth(strength, chainIndex))
end

-- How deep this profile lands: landing depth, raw depth (2 m per Strength, exactly).
-- Chain test on: Strength.view(strength, chainIndex).depth, at least minDepth (10 m).
-- Chain test off: the old rule, max(10, 2 x Strength), never capped.
function Profile.reach(profile)
	local chain = nil
	if Config.chainTest() then
		chain = chainOf(profile)
	end
	return CatchMath.landingDepth(profile.strength, chain), profile.strength * T.metersPerStrength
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

-- the next zone still to unlock and the way there:
-- { index, id, name, depth, strength (needed), reps (exact pull-ups still needed, 0 when only the
-- chain is missing) }, or nil when every zone is unlocked
function Profile.nextZone(profile)
	local index = Profile.unlocked(profile) + 1
	local zone = ZONES[index]
	if not zone or zone.playable == false then
		return nil
	end
	local needed = math.ceil(zone.depth / T.metersPerStrength)
	local info = zoneRecord(index)
	info.strength = needed
	info.reps = repsTo(profile.strength, needed, workout(profile))
	return info
end

-- The chain (the snapshot's `chain`): { enabled, index, next = { index, name, price, needStrength,
-- strengthOk, catchOk, canBuy } | nil }. `next` is the link that can be bought now: nil when the
-- test is off or the chain is complete. `coins` = the wallet to judge canBuy with (default: saved).
function Profile.chainInfo(profile, coins)
	local enabled = Config.chainTest()
	local index = chainOf(profile)
	local info = { enabled = enabled, index = index, next = nil }
	local zone = ZONES[index + 1]
	local price = Income.chain[index]
	if enabled and zone and isCash(price) then
		local need = math.ceil(zone.depth / T.metersPerStrength)
		local strengthOk = profile.strength >= need
		local catchOk = Profile.caughtIn(profile, index)
		info.next = {
			index = index + 1,
			name = zone.name,
			price = price,
			needStrength = need,
			strengthOk = strengthOk,
			catchOk = catchOk,
			canBuy = strengthOk and catchOk and BigCash.compare(coins or profile.coins, price) >= 0,
		}
	end
	return info
end

local COSMIC_X = { [0] = 1, 10, 100, 1000 }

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
		local depthOk = Profile.unlocked(profile) >= #ZONES and Strength.eligible(best) >= nextStage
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

-- replace an occupied, unpinned slot. The old creature is archived (no cash).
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

-- what releasing a specimen pays right now: 20 seconds of that creature's own rate (digit string)
function Profile.releaseValue(profile, speciesId, extra)
	local size = type(extra) == "table" and extra.size or nil
	local mutation = type(extra) == "table" and extra.mutation or nil
	return CatchMath.releasePayout(Profile.rateOf(profile, speciesId, size, mutation))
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

-- one pull-up: Strength.rep (the xp of the level reached, x2 with `strong`, overflow kept), at most
-- one per TRAIN_ACCEPT seconds, only after the first dock. success: true, nil, gain, newLevel (nil
-- unless this rep raised the level of the slam bar and the station)
function Profile.train(profile, now)
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not profile.firstDockDone then
		return false, "Locked"
	end
	if profile.lastTrainAt ~= nil and now - profile.lastTrainAt < Profile.TRAIN_ACCEPT then
		return false, "TooFast"
	end
	local before = Profile.slamLevel(profile.strength)
	local gain = Profile.trainGain(profile)
	local trained = profile.strength + gain
	local multiplier = workout(profile)
	if multiplier == 1 or multiplier == 2 then
		local ok, kitStrength, kitGain = pcall(Strength.rep, profile.strength, multiplier)
		if not ok then
			return false, "MaxStrength" -- beyond what the kit's whole-number maths allows
		end
		trained, gain = kitStrength, kitGain
	end
	profile.lastTrainAt = now
	profile.strength = trained
	local after = Profile.slamLevel(profile.strength)
	if after > before then
		return true, nil, gain, after
	end
	return true, nil, gain, nil
end

-- buy the NEXT bait (sequential, one time each) and equip it. Settles first, then needs the whole
-- price in the wallet (exact comparison). success: true, nil, { index, id, name, price, luck }
-- failure: "BadTime" | "BadIndex" | "AlreadyOwned" | "NotNext" | "Unavailable" | "NotEnoughCoins"
-- (a refusal for coins has still banked the coins earned so far: the balance itself is unchanged)
function Profile.buyBait(profile, now, index)
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not isInteger(index) or index < 1 or index > #BAITS then
		return false, "BadIndex"
	end
	if profile.baits[index] then
		return false, "AlreadyOwned"
	end
	if index ~= highestBait(profile) + 1 then
		return false, "NotNext"
	end
	local price = priceOf(BAITS[index])
	if not price then
		return false, "Unavailable"
	end
	Profile.accrue(profile, now) -- bank what was earned before spending
	if BigCash.compare(profile.coins, price) < 0 then
		return false, "NotEnoughCoins"
	end
	profile.coins = BigCash.sub(profile.coins, price)
	profile.baits[index] = true
	profile.bait = index
	local info = baitRecord(index)
	profile.pearl = info.luck
	return true, nil, info
end

-- use an OWNED bait. success: true, nil, { index, id, name, luck }
-- failure: "BadIndex" | "NotOwned"
function Profile.equipBait(profile, index)
	if not isInteger(index) or index < 1 or index > #BAITS then
		return false, "BadIndex"
	end
	if profile.baits[index] ~= true then
		return false, "NotOwned"
	end
	local rec = baitRecord(index)
	profile.bait = index
	profile.pearl = rec.luck
	return true, nil, { index = rec.index, id = rec.id, name = rec.name, luck = rec.luck }
end

-- Stations are FREE (phase 7 decision 1): they follow Strength by themselves, so there is nothing
-- to buy. Always refuses with "Free"; nothing is charged and nothing changes.
function Profile.buyStation(_profile, _now)
	return false, "Free"
end

-- Buy the NEXT chain link with tank cash, in the current deepest biome (the chain test).
-- One transaction: settle at the old rate, then verify, then debit and grant together.
-- `expect` (optional) = the chain index the caller means to own afterwards: a repeat of a request
-- that already went through is then refused ("AlreadyOwned") instead of buying a further link.
-- success: true, nil, { index (the new chain index), id, name (the biome it opens), price }
-- failure: "BadTime" | "Unavailable" (test off) | "BadIndex" | "AlreadyOwned" | "NotNext" |
--          "MaxTier" (the chain is complete) | "NeedStrength" | "NeedCatch" | "NotEnoughCoins"
function Profile.buyChain(profile, now, expect)
	if not isFinite(now) then
		return false, "BadTime"
	end
	if not Config.chainTest() then
		return false, "Unavailable"
	end
	local index = chainOf(profile)
	if expect ~= nil then
		if not isInteger(expect) or expect < 2 or expect > #ZONES then
			return false, "BadIndex"
		end
		if expect <= index then
			return false, "AlreadyOwned"
		end
		if expect ~= index + 1 then
			return false, "NotNext" -- a chain length is never skipped
		end
	end
	local zone = ZONES[index + 1]
	local price = Income.chain[index]
	if not zone or not isCash(price) then
		return false, "MaxTier"
	end
	Profile.accrue(profile, now) -- settle before spending
	if profile.strength < math.ceil(zone.depth / T.metersPerStrength) then
		return false, "NeedStrength"
	end
	if not Profile.caughtIn(profile, index) then
		return false, "NeedCatch" -- a confirmed first catch in the current deepest biome
	end
	if BigCash.compare(profile.coins, price) < 0 then
		return false, "NotEnoughCoins"
	end
	profile.coins = BigCash.sub(profile.coins, price)
	profile.chainIndex = index + 1
	if type(profile.paid) ~= "table" then
		profile.paid = { chain = {}, cosmic = {} }
	end
	if type(profile.paid.chain) ~= "table" then
		profile.paid.chain = {}
	end
	profile.paid.chain["c" .. tostring(index + 1)] = price
	return true, nil, { index = index + 1, id = zone.id, name = zone.name, price = price }
end

-- Buy the NEXT Cosmic rank with cash (the Cosmic rank test): ranks 1..3 in order, once each, at a
-- recorded best landed depth of 650,000 / 1,500,000 / 3,200,000 m, with Cosmic Ocean unlocked.
-- Settles at the OLD rate first (the rank changes the income of every Cosmic Ocean creature).
-- `expect` (optional) = the rank the caller means to own afterwards (see buyChain).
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
	if Profile.unlocked(profile) < #ZONES or Strength.eligible(best) < nextStage then
		return false, "NeedDepth"
	end
	if BigCash.compare(profile.coins, price) < 0 then
		return false, "NotEnoughCoins"
	end
	profile.coins = BigCash.sub(profile.coins, price)
	profile.cosmicStage = nextStage
	if type(profile.paid) ~= "table" then
		profile.paid = { chain = {}, cosmic = {} }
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

-- A confirmed landing at `depth` metres: the depth record only ever rises. While the chain test is
-- OFF every zone the landing's raw reach opens is also remembered as chain progress, so turning
-- the test on never takes a reached layer away.
function Profile.recordLanding(profile, depth)
	if not isFinite(depth) or depth < 0 then
		return false, "BadArguments"
	end
	depth = math.floor(depth)
	if not isFinite(profile.bestLanded) or depth > profile.bestLanded then
		profile.bestLanded = depth
	end
	if not Config.chainTest() then
		local reached = Profile.zonesUnlocked(profile.strength)
		if reached > chainOf(profile) then
			profile.chainIndex = reached
		end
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

-- Studio preview: stand on the pull-up station of a clamped level 1..15. Stations follow Strength,
-- so this sets Strength to that level's threshold (no cash involved).
function Profile.setStation(profile, value)
	if not isFinite(value) then
		return false, "BadArguments"
	end
	local level = math.clamp(math.floor(value + 0.5), 1, #LEVELS)
	return Profile.setStrength(profile, LEVELS[level].at)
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

-- Studio preview: own the chain up to a clamped index 1..12 (no cash involved)
function Profile.setChain(profile, value)
	if not isFinite(value) then
		return false, "BadArguments"
	end
	profile.chainIndex = math.clamp(math.floor(value + 0.5), 1, #ZONES)
	local choice = profile.zoneChoice
	if choice ~= nil and not (isInteger(choice) and choice >= 1 and choice < Profile.unlocked(profile)) then
		profile.zoneChoice = nil
	end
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

-- The luck of a lift before timing: the equipped bait's luck x tide x the depth luck at `depth`
-- (default: the depth the next lift fishes; tide is 1 in this build). Never below 1, not capped.
function Profile.normalLuck(profile, depth, tide)
	if not isFinite(depth) then
		local _, fishDepth = Profile.fishing(profile)
		depth = fishDepth
	end
	return CatchMath.normalLuck(profile.pearl, depth, tide)
end

-- The luck values a lift of this profile can use (the snapshot's `luck` table):
--   bait     the equipped bait's luck
--   depth    CatchMath.depthLuck at `depth` (default: the depth the next lift fishes)
--   normal   min(1000, bait x tide x depth)          an ordinary lift
--   perfect  min(1000, bait x tide x depth x 1.5)    an ordinary lift released on a Perfect
--   boosted  min(100000, bait x tide x depth x 100)  a paid 100x Luck Slam (no Perfect)
function Profile.luck(profile, depth, tide)
	if not isFinite(depth) then
		local _, fishDepth = Profile.fishing(profile)
		depth = fishDepth
	end
	local normal = CatchMath.normalLuck(profile.pearl, depth, tide)
	return {
		bait = profile.pearl,
		depth = CatchMath.depthLuck(depth),
		normal = LuckyOdds.Multiplier(normal, false, false),
		perfect = LuckyOdds.Multiplier(normal, true, false),
		boosted = LuckyOdds.Multiplier(normal, false, true),
	}
end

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
-- migration: saves made before phase 7 (schema 1: numeric coins + carry, frozen slot rates, bought
-- stations) -> schema 2. Store runs it through its versioned hook (LiftService.storeOptions) and
-- Profile.restore runs it again for anything that is not marked schema 2, so it is IDEMPOTENT:
-- a converted profile is returned untouched, nothing is ever granted or converted twice, and
-- nothing is erased. Works on `data` in place and returns it. `say(text)` receives the one
-- warning of an unconvertible balance (default: warn).
--   * wallet: `coins` (whole) + `carry` (fraction) -> Cash.fromLegacy: digit string + thousandths,
--     rounded DOWN. A balance that is not a finite number from 0 to below 2^53 is NOT converted:
--     the old values stay in `legacyCoins` for review and the wallet starts at "0".
--   * slots / pending catch: size "Standard", mutation "Natural" when missing; the frozen numeric
--     `rate` is dropped (income is recalculated).
--   * `stationLevel` (stations were bought): kept as saved, ignored from now on.
--   * `chainIndex`: the biome the profile already reaches by Strength (every chain length already
--     reached is granted, free). `cosmicStage` 0. `bestLanded`: the current landing depth.
--   * cash-pack history: amounts become digit strings.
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

function Profile.migrate(data, say)
	if type(data) ~= "table" or data.schema == Profile.SCHEMA then
		return data
	end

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

	-- chain, Cosmic rank, depth record
	local strength = (isInteger(data.strength) and data.strength >= 0) and data.strength or 0
	local landing = CatchMath.depthForStrength(strength)
	if not (isInteger(data.chainIndex) and data.chainIndex >= 1 and data.chainIndex <= #ZONES) then
		data.chainIndex = Profile.zoneIndexForDepth(landing)
	end
	if not (data.cosmicStage == 0 or data.cosmicStage == 1 or data.cosmicStage == 2 or data.cosmicStage == 3) then
		data.cosmicStage = 0
	end
	if not (isFinite(data.bestLanded) and data.bestLanded >= 0) then
		local landed = (isInteger(data.catches) and data.catches >= 1) or data.firstDockDone == true
		data.bestLanded = landed and math.floor(landing) or 0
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

	data.schema = Profile.SCHEMA
	return data
end

-- where the one warning of an unconvertible balance goes when the game itself migrates a save
-- (tests point it at a collector)
Profile.migrationWarn = warn

-- Store's versioned hook: [fromVersion] = function(data) -> data
Profile.migrations = {
	[1] = function(data)
		return Profile.migrate(data, Profile.migrationWarn)
	end,
}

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
	if isInteger(data.chainIndex) and data.chainIndex >= 1 and data.chainIndex <= #ZONES then
		p.chainIndex = data.chainIndex
	end
	if data.cosmicStage == 1 or data.cosmicStage == 2 or data.cosmicStage == 3 then
		p.cosmicStage = data.cosmicStage
	end
	if isFinite(data.bestLanded) and data.bestLanded >= 0 then
		p.bestLanded = math.floor(data.bestLanded)
	end
	if type(data.paid) == "table" then
		for _, group in ipairs({ "chain", "cosmic" }) do
			if type(data.paid[group]) == "table" then
				for key, price in pairs(data.paid[group]) do
					if type(key) == "string" and isCash(price) then
						p.paid[group][key] = price
					end
				end
			end
		end
	end
	if type(data.baits) == "table" then
		for i = 2, #BAITS do
			if data.baits[i] == true and p.baits[i - 1] == true then
				p.baits[i] = true
			end
		end
	end
	if isInteger(data.bait) and p.baits[data.bait] == true then
		p.bait = data.bait
	end
	p.pearl = luckOf(BAITS[p.bait])
	if isInteger(data.stationLevel) and LEVELS[data.stationLevel] then
		p.stationLevel = data.stationLevel -- a station bought before phase 7: kept, ignored
	end
	if type(data.passes) == "table" then
		for _, key in ipairs(PASS_KEYS) do
			p.passes[key] = data.passes[key] == true
		end
	end
	resizeSlots(p)

	-- the tank: names and tiers come from the current catalogue, uids are handed out again (so no
	-- uid can ever be in two slots); size and mutation are kept, income is recalculated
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
				local entry = makeEntry(p, species, { size = slot.size, mutation = slot.mutation })
				entry.pinned = slot.pinned == true
				p.slots[index] = entry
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
		p.pendingCatch = {
			speciesId = data.pendingCatch.speciesId,
			serial = isInteger(data.pendingCatch.serial) and data.pendingCatch.serial or nil,
			boosted = data.pendingCatch.boosted == true,
			size = sizeOf(data.pendingCatch.size),
			mutation = mutationOf(data.pendingCatch.mutation),
			uid = Profile.newUid(p),
		}
	end
	return p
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
--   * chain links and Cosmic ranks the store has and `base` has not (a purchase whose
--     acknowledgement was lost): taken over, and what the store says was paid for them is debited
--     (never below zero), so the purchase is neither lost nor free.
function Profile.reconcile(base, stored)
	if type(stored) ~= "table" then
		return base
	end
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
					-- the size and mutation rolled for that slam were saved with it
					local saved = stored.pendingCatch
					local same = type(saved) == "table" and saved.serial == theirSerial
					local specimen = {
						speciesId = speciesId,
						serial = theirSerial,
						boosted = true,
						size = sizeOf(same and saved.size or nil),
						mutation = mutationOf(same and saved.mutation or nil),
						uid = Profile.newUid(base),
					}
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

	-- chain links / Cosmic ranks bought in a write whose answer never arrived
	if type(base.paid) ~= "table" then
		base.paid = { chain = {}, cosmic = {} }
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
	if isInteger(stored.chainIndex) and stored.chainIndex <= #ZONES then
		takeOver("chainIndex", "chain", "c", chainOf(base), stored.chainIndex)
	end
	if stored.cosmicStage == 1 or stored.cosmicStage == 2 or stored.cosmicStage == 3 then
		takeOver("cosmicStage", "cosmic", "s", savedStage(base), stored.cosmicStage)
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
	local reach, rawDepth = Profile.reach(profile) -- the chain-limited landing depth, 2 x Strength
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
	local luck = Profile.luck(profile, fishDepth)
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

	-- the slam bar: `gate` / `repsToGate` now describe the NEXT SLAM LEVEL (the next zone is `nextZone`)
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

	local baitsOwned = {}
	for i = 1, highestBait(profile) do
		baitsOwned[i] = true
	end
	local nextBait = Profile.nextBait(profile)
	if nextBait then
		nextBait = { index = nextBait.index, name = nextBait.name, price = nextBait.price, luck = nextBait.luck }
	end

	local slots = {}
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot then
			slots[i] = {
				uid = slot.uid,
				speciesId = slot.speciesId,
				name = slot.name,
				rate = Profile.slotRate(profile, i), -- digit string: this creature's own $/s right now
				tier = slot.tier,
				pinned = slot.pinned,
				size = sizeOf(slot.size),
				mutation = mutationOf(slot.mutation),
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
		depth = reach, -- the landing depth: what this Strength reaches with the chain owned
		rawDepth = rawDepth, -- 2 x Strength, whatever the chain allows
		fishDepth = fishDepth, -- how deep the next lift dives (less than `depth` only with a zoneChoice)
		coins = coins, -- the wallet at serverTime: whole dollars, a digit string
		milli = milli, -- ... and the thousandths still owed, 0..999
		rate = Profile.totalRate(profile), -- tank $/s, passes included, a digit string. The live balance
		-- on the client is Cash.settle(coins, rate, msSinceThisSnapshot, milli).
		chain = Profile.chainInfo(profile, coins), -- { enabled, index, next = { index, name, price, needStrength, strengthOk, catchOk, canBuy } | nil }
		cosmic = Profile.cosmicInfo(profile, coins), -- { enabled, stage, multiplier, bestDepth, next = { stage, multiplier, price, needDepth, depthOk, canBuy } | nil }
		pearl = profile.pearl, -- = the equipped bait's luck
		luck = luck, -- { bait, depth, normal, perfect, boosted }: the luck the next lift can use (Profile.luck)
		lucky = {
			charges = Profile.charges(profile), -- saved 100x slam charges
			minis = minis, -- { [miniId] = count }
			equippedMini = profile.equippedMini, -- miniId | nil
			secretSeen = (minis.mini_the_last_whale or 0) > 0,
			eligible = extras.eligible == true, -- paid random items allowed for this player (policy)
			products = extras.products or {}, -- { [key] = { id, configured, price?, kind, ... } }
		},
		passes = passes, -- { strong, rich, sweep, space }
		autoAllowed = passes.sweep, -- AUTO lift needs the `sweep` pass (AFK pull-ups are always free)
		trails = { owned = trailsOwned, equipped = profile.trails.equipped },
		xpPerRep = station.gain, -- Strength one pull-up really gives (station xp, x2 with `strong`)
		saved = extras.saved == true, -- the profile is backed by the data store
		saveMode = extras.saveMode or "session", -- "datastore" | "session"
		bait = Profile.baitInfo(profile), -- { index, id, name, luck }
		baitsOwned = baitsOwned, -- { [index] = true }
		nextBait = nextBait, -- { index, name, price (digit string), luck } | nil
		level = levelInfo, -- slam bar: { index, name, impact, at, nextAt | nil, progress, nextName | nil, toNext | nil, count }
		station = station, -- the pull-up station in use (free, by Strength): { level, name, xp, tier, gain }
		nextStation = nextStation, -- { level, name, at, xp, reps, tier, gain } | nil at level 15 (no price)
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
		repsToGate = Profile.repsToLevel(strength, workout(profile)), -- exact pull-ups to the next level | nil
		gate = gateInfo, -- next slam level: { name (slam bar), depth (= at x 2), level, at } | nil
		studio = extras.studio == true,
	}
end

return Profile
