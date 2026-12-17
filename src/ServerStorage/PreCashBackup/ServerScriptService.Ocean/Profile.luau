--!nonstrict
-- LIFT THE OCEAN! / per-player session profile (server only).
-- Plain tables and numbers only: nothing in here touches Instances, players or remotes, so every
-- function can be unit tested with a supplied clock (see Tests.luau).
--
-- Conventions:
--   * `now` is always a finite server time in seconds (LiftService passes os.clock()).
--   * Coins are stored as whole coins (`profile.coins`) plus a fractional carry (`profile.carry`,
--     0 <= carry < 1), so slow rates never lose fractions of a coin.
--   * Every mutating function validates its arguments and returns `ok, reason` (some return more
--     values with details on success). On failure nothing has been changed.
--   * Anything that changes the earning rate accrues at the OLD rate first, and so does anything
--     that spends coins (the shop): accrue, then check the balance, then pay. Coins never go negative.
--   * Bait: `profile.baits[i] == true` marks an owned bait (always 1..k without gaps because baits are
--     bought in order), `profile.bait` is the equipped index and `profile.pearl` mirrors its luck (the
--     old pearl factor).
--
-- Phase 3 progression (data: Config.levels = Catalog.levels, Config.tuning.zones = Catalog.zones):
--   * Strength = XP. It starts at 0 and only pull-ups raise it: one accepted rep gives the `xp` of
--     the owned pull-up station (`profile.stationLevel`, 1..15, bought in order with cash).
--   * The SLAM BAR level is never bought: it is `Catalog.levelForStrength(strength)`.
--   * Depth = CatchMath.depthForStrength(strength) (2 m per Strength, at least 10 m). A lift fishes
--     the deepest zone that depth reaches, or an earlier unlocked zone the player picked
--     (`profile.zoneChoice`, nil = deepest); a picked zone is fished near its bottom.
--   * "rig" is the old name of the pull-up station: rigInfo / nextRig / rigAt / rigCount / buyRig
--     are kept as aliases and every station record also carries `tier` (= level) and `gain` (= xp).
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

local T = Config.tuning

local Profile = {}

Profile.MAX_STRENGTH = 5e6 -- clamp used by the Studio preview tool (level 15 starts at 1,600,000)
Profile.MAX_COINS = 1e12 -- clamp used by the Studio preview tool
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

-- add a (possibly fractional) amount of coins, keeping profile.coins whole
local function credit(profile, amount)
	profile.carry = profile.carry + amount
	local whole = math.floor(profile.carry)
	if whole ~= 0 then
		profile.coins = profile.coins + whole
		profile.carry = profile.carry - whole
	end
end

-- whole, non-negative price of a catalogue record, or nil when the data is unusable
local function priceOf(rec)
	local price = rec.price
	if not isInteger(price) or price < 0 then
		return nil
	end
	return price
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
		price = priceOf(rec) or 0,
		luck = luckOf(rec),
	}
end

-- the pull-up station of a level. `tier` and `gain` are the old rig names of `level` and `xp`.
local function stationRecord(level)
	local rec = LEVELS[level]
	local xp = xpOf(rec)
	return {
		level = level,
		name = rec.pull,
		price = priceOf(rec) or 0,
		xp = xp,
		tier = level,
		gain = xp,
	}
end

-- the owned station level, always a valid index
local function ownedLevel(profile)
	local level = profile.stationLevel
	if not isInteger(level) or not LEVELS[level] then
		return 1
	end
	return level
end

local function zoneRecord(index)
	local zone = ZONES[index]
	return { index = index, id = zone.id, name = zone.name, depth = zone.depth }
end

local function makeEntry(profile, species)
	local uid = profile.nextUid
	profile.nextUid = uid + 1
	return {
		uid = uid,
		speciesId = species.id,
		name = species.name,
		rate = species.rate,
		tier = species.tier,
		pinned = false,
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
	local startWhole = math.floor(T.startCoins)
	return {
		strength = T.startStrength, -- = XP; only training raises it
		coins = startWhole, -- whole coins (what an integer display shows)
		carry = T.startCoins - startWhole, -- fraction of a coin, 0 <= carry < 1
		pearl = luckOf(BAITS[1]), -- luck of the equipped bait (the old pearl factor)
		baits = { true }, -- [index] = true for every owned bait (the first one is free)
		bait = 1, -- equipped bait index
		stationLevel = 1, -- best owned pull-up station (the first one is free); training uses it
		zoneChoice = nil, -- index of an earlier unlocked zone the player wants to fish, nil = deepest
		passes = { strong = false, rich = false, sweep = false, space = false }, -- game passes owned
		trails = { owned = {}, equipped = nil }, -- lift trails: owned[id] = true, equipped = id | nil
		equippedMini = nil, -- Mini Buddy id following the player, or nil
		LuckyShop = { charges = 0, minis = {}, receipts = {} }, -- the Lucky Shop kit's bucket (+ `last`)
		cashReceipts = {}, -- [purchaseId] = { key, productId, coins }: cash packs already granted
		serial = 0, -- last boosted-slam serial handed out
		pendingCatch = nil, -- { speciesId, serial | nil, boosted }: caught, not yet docked or released
		slots = slots, -- [i] = false | { uid, speciesId, name, rate, tier, pinned }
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
-- coins per second of the whole tank (doubled by the `rich` pass)
function Profile.totalRate(profile)
	local rate = 0
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		if slot then
			rate = rate + slot.rate
		end
	end
	if hasPass(profile, "rich") then
		rate = rate * CASH_FACTOR
	end
	return rate
end

-- exact (float) balance at `now` without changing the profile
function Profile.coinsAt(profile, now)
	local dt = 0
	if isFinite(now) and now > profile.lastAccrue then
		dt = now - profile.lastAccrue
	end
	return profile.coins + profile.carry + Profile.totalRate(profile) * dt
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
			if best == nil or slot.rate < profile.slots[best].rate then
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
-- levels: the slam bar (automatic, by Strength) and the pull-up stations (bought)
----------------------------------------------------------------------------------------
function Profile.levelCount()
	return #LEVELS
end

-- copy of a level: { level, at, xp, price, pull, slam, impact }, or nil
function Profile.levelAt(level)
	if not isInteger(level) or not LEVELS[level] then
		return nil
	end
	local rec = LEVELS[level]
	return {
		level = level,
		at = rec.at,
		xp = xpOf(rec),
		price = priceOf(rec) or 0,
		pull = rec.pull,
		slam = rec.slam,
		impact = rec.impact,
	}
end

-- slam bar level 1..15 for a Strength (= Catalog.levelForStrength)
function Profile.slamLevel(strength)
	if not isFinite(strength) then
		return 1
	end
	local level = nil
	if type(Config.levelForStrength) == "function" then
		level = Config.levelForStrength(strength)
	end
	if not isInteger(level) or not LEVELS[level] then
		level = 1
		for i = #LEVELS, 2, -1 do
			if strength >= LEVELS[i].at then
				level = i
				break
			end
		end
	end
	return level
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

-- pull-ups still needed to reach the next slam level at `xp` Strength per rep (default 1),
-- or nil at the top level
function Profile.repsToLevel(strength, xp)
	if not isFinite(strength) then
		strength = 0
	end
	local nextRec = LEVELS[Profile.slamLevel(strength) + 1]
	if not nextRec then
		return nil
	end
	local perRep = 1
	if isFinite(xp) and xp >= 1 then
		perRep = xp
	end
	return math.ceil(math.max(0, nextRec.at - strength) / perRep)
end

function Profile.stationCount()
	return #LEVELS
end

-- copy of a level's station: { level, name, price, xp, tier, gain }, or nil
function Profile.stationAt(level)
	if not isInteger(level) or not LEVELS[level] then
		return nil
	end
	return stationRecord(level)
end

-- the station in use (always the best owned): { level, name, xp, tier, gain }
-- (`xp` is the station's own value; `gain` is what a rep really gives: xp, doubled by `strong`)
function Profile.stationInfo(profile)
	local rec = stationRecord(ownedLevel(profile))
	return { level = rec.level, name = rec.name, xp = rec.xp, tier = rec.tier, gain = Profile.trainGain(profile) }
end

-- the next station that can be bought: { level, name, price, xp, tier, gain }, or nil at the top
function Profile.nextStation(profile)
	local level = ownedLevel(profile) + 1
	if not LEVELS[level] then
		return nil
	end
	local rec = stationRecord(level)
	if hasPass(profile, "strong") then
		rec.gain = rec.xp * STRENGTH_FACTOR
	end
	return rec
end

-- Strength one accepted training rep gives: the owned station's xp, doubled by the `strong` pass
function Profile.trainGain(profile)
	local xp = xpOf(LEVELS[ownedLevel(profile)])
	if hasPass(profile, "strong") then
		xp = xp * STRENGTH_FACTOR
	end
	return xp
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

-- how many zones a Strength has unlocked (= the index of the deepest zone its depth reaches)
function Profile.zonesUnlocked(strength)
	return Profile.zoneIndexForDepth(CatchMath.depthForStrength(strength))
end

-- where the next lift fishes: zone index, dive depth in metres.
-- Default: the deepest unlocked zone at the full depth. With a valid `zoneChoice` (an earlier
-- zone): that zone, near its bottom but clear of the next gate's near-miss band.
function Profile.fishing(profile)
	local reach = CatchMath.depthForStrength(profile.strength)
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
-- { index, id, name, depth, strength (needed), reps (at `xp` per rep, default 1) }, or nil
function Profile.nextZone(strength, xp)
	if not isFinite(strength) then
		strength = 0
	end
	local index = Profile.zonesUnlocked(strength) + 1
	local zone = ZONES[index]
	if not zone or zone.playable == false then
		return nil
	end
	local needed = math.ceil(zone.depth / T.metersPerStrength)
	local perRep = 1
	if isFinite(xp) and xp >= 1 then
		perRep = xp
	end
	local info = zoneRecord(index)
	info.strength = needed
	info.reps = math.ceil(math.max(0, needed - strength) / perRep)
	return info
end

----------------------------------------------------------------------------------------
-- mutations (all return ok, reason)
----------------------------------------------------------------------------------------

-- bank the coins earned since the last accrual at the current rate
function Profile.accrue(profile, now)
	if not isFinite(now) then
		return false, "BadTime"
	end
	local dt = now - profile.lastAccrue
	if dt > 0 then
		credit(profile, Profile.totalRate(profile) * dt)
		profile.lastAccrue = now
	end
	return true
end

-- put a new creature in an EMPTY slot
function Profile.dock(profile, now, slotIndex, speciesId)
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
	Profile.accrue(profile, now) -- old rate first
	profile.slots[slotIndex] = makeEntry(profile, species)
	profile.firstDockDone = true
	return true
end

-- replace an occupied, unpinned slot. The old creature is archived (no coins).
-- success: true, nil, { oldSpeciesId, oldName, net }   (net = change in coins/s)
function Profile.swap(profile, now, slotIndex, speciesId)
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
	Profile.accrue(profile, now) -- old rate first
	profile.slots[slotIndex] = makeEntry(profile, species)
	profile.firstDockDone = true
	return true, nil, {
		oldSpeciesId = old.speciesId,
		oldName = old.name,
		net = species.rate - old.rate,
	}
end

-- let a caught creature go for coins. success: true, nil, coinsPaid
function Profile.release(profile, now, speciesId)
	local species = speciesRecord(speciesId)
	if not species then
		return false, "UnknownSpecies"
	end
	if not isFinite(now) then
		return false, "BadTime"
	end
	Profile.accrue(profile, now)
	local payout = CatchMath.releasePayout(species.rate)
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

-- one pull-up (+ the owned station's xp in Strength), at most one per TRAIN_ACCEPT seconds, only
-- after the first dock. success: true, nil, gain, newSlamLevel (nil unless this rep raised the
-- slam bar level)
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
	local gain = Profile.trainGain(profile)
	local before = Profile.slamLevel(profile.strength)
	profile.lastTrainAt = now
	profile.strength = profile.strength + gain
	local after = Profile.slamLevel(profile.strength)
	if after > before then
		return true, nil, gain, after
	end
	return true, nil, gain, nil
end

-- buy the NEXT bait (sequential, one time each) and equip it. Accrues first, then needs the whole
-- price in banked coins. success: true, nil, { index, id, name, price, luck }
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
	if profile.coins < price then
		return false, "NotEnoughCoins"
	end
	profile.coins = profile.coins - price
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

-- buy the next pull-up station (sequential, one time each; training uses it from the next rep).
-- success: true, nil, { level, name, price, xp, tier, gain }
-- failure: "BadTime" | "MaxTier" (the top station is owned) | "Unavailable" | "NotEnoughCoins"
function Profile.buyStation(profile, now)
	if not isFinite(now) then
		return false, "BadTime"
	end
	local level = ownedLevel(profile) + 1
	local rec = LEVELS[level]
	if not rec then
		return false, "MaxTier"
	end
	local price = priceOf(rec)
	if not price then
		return false, "Unavailable"
	end
	Profile.accrue(profile, now) -- bank what was earned before spending
	if profile.coins < price then
		return false, "NotEnoughCoins"
	end
	profile.coins = profile.coins - price
	profile.stationLevel = level
	return true, nil, stationRecord(level)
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
		local unlocked = Profile.zonesUnlocked(profile.strength)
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
	if choice ~= nil and not (isInteger(choice) and choice >= 1 and choice < Profile.zonesUnlocked(profile.strength)) then
		profile.zoneChoice = nil
	end
	return true
end

-- Studio preview: own the pull-up stations up to a clamped level 1..15 (no coins involved)
function Profile.setStation(profile, value)
	if not isFinite(value) then
		return false, "BadArguments"
	end
	profile.stationLevel = math.clamp(math.floor(value + 0.5), 1, #LEVELS)
	return true
end

-- Studio preview: set the balance to a clamped whole number 0..MAX_COINS (earning restarts at `now`)
function Profile.setCoins(profile, now, value)
	if not isFinite(value) or not isFinite(now) then
		return false, "BadArguments"
	end
	Profile.accrue(profile, now)
	profile.coins = math.clamp(math.floor(value), 0, Profile.MAX_COINS)
	profile.carry = 0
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

-- copy of a trail: { id, name, price }, or nil
function Profile.trailAt(id)
	local rec = type(id) == "string" and trailById[id] or nil
	if not rec then
		return nil
	end
	return { id = rec.id, name = rec.name, price = priceOf(rec) or 0 }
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
	if profile.coins < price then
		return false, "NotEnoughCoins"
	end
	profile.coins = profile.coins - price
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

-- put a caught creature where it belongs without asking: the first empty slot, else release it
-- for coins. success: true, nil, "Docked" | "Released", slotIndex | coins
function Profile.settleCatch(profile, now, speciesId)
	if not speciesRecord(speciesId) then
		return false, "UnknownSpecies"
	end
	local slot = Profile.firstEmptySlot(profile)
	if slot then
		local ok = Profile.dock(profile, now, slot, speciesId)
		if ok then
			return true, nil, "Docked", slot
		end
	end
	local ok, reason, coins = Profile.release(profile, now, speciesId)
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
	local ok, _, kind, value = Profile.settleCatch(profile, now, pending.speciesId)
	if not ok then
		return nil
	end
	return kind, value, pending.speciesId
end

-- a verified cash pack: add the coins and remember the purchase, once. Run inside Store.atomic.
-- success: true, nil, granted (false when this purchase was already granted)
function Profile.grantCash(profile, purchaseId, key, productId, coins)
	if type(purchaseId) ~= "string" or #purchaseId == 0 or not isInteger(coins) or coins < 1 then
		return false, "BadArguments"
	end
	if type(profile.cashReceipts) ~= "table" then
		profile.cashReceipts = {}
	end
	if profile.cashReceipts[purchaseId] ~= nil then
		return true, nil, false
	end
	profile.coins = profile.coins + coins
	profile.cashReceipts[purchaseId] = { key = key, productId = productId, coins = coins }
	return true, nil, true
end

-- Turn loaded data into a valid profile for this build (Store calls it after a load). Everything
-- is checked field by field; unknown creatures, trails and minis are dropped; receipts and the
-- last boosted result are kept exactly as saved. Throws when `data` is not a table.
function Profile.restore(data, now)
	if type(data) ~= "table" then
		error("saved profile is not a table", 0)
	end
	local p = Profile.new(now)
	if isInteger(data.strength) and data.strength >= 0 then
		p.strength = data.strength
	end
	if isFinite(data.coins) and data.coins >= 0 then
		p.coins = math.floor(data.coins)
	end
	if isFinite(data.carry) and data.carry >= 0 and data.carry < 1 then
		p.carry = data.carry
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
		p.stationLevel = data.stationLevel
	end
	if type(data.passes) == "table" then
		for _, key in ipairs(PASS_KEYS) do
			p.passes[key] = data.passes[key] == true
		end
	end
	resizeSlots(p)

	-- the tank: rates and names come from the current catalogue, uids are handed out again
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
				local entry = makeEntry(p, species)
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
	if isInteger(data.zoneChoice) and data.zoneChoice >= 1 and data.zoneChoice < Profile.zonesUnlocked(p.strength) then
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
--   * cash packs: receipts unknown to `base` are added with their coins.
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
					if base.pendingCatch == nil then
						base.pendingCatch = { speciesId = speciesId, serial = theirSerial, boosted = true }
					else
						Profile.settleCatch(base, base.lastAccrue, speciesId)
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
				if isInteger(record.coins) and record.coins > 0 then
					base.coins = base.coins + record.coins
				end
			end
		end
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
	local reach = CatchMath.depthForStrength(strength)
	local unlocked = Profile.zoneIndexForDepth(reach)
	local zoneIndex, fishDepth = Profile.fishing(profile)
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
				rate = slot.rate,
				tier = slot.tier,
				pinned = slot.pinned,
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
		depth = reach, -- the deepest this Strength reaches
		fishDepth = fishDepth, -- how deep the next lift dives (less than `depth` only with a zoneChoice)
		coins = Profile.coinsAt(profile, now),
		rate = Profile.totalRate(profile),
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
		nextBait = nextBait, -- { index, name, price, luck } | nil
		level = levelInfo, -- slam bar: { index, name, impact, at, nextAt | nil, progress, nextName | nil, toNext | nil, count }
		station = station, -- owned pull-up station: { level, name, xp, tier, gain }
		nextStation = nextStation, -- { level, name, price, xp, tier, gain } | nil
		rig = Profile.stationInfo(profile), -- old name of `station` (same fields, its own table)
		nextRig = nextRig, -- old name of `nextStation`
		zone = zoneRecord(zoneIndex), -- the zone the next lift fishes: { index, id, name, depth }
		zonesUnlocked = unlocked, -- zones 1..zonesUnlocked can be fished
		zoneChoice = zoneChoice, -- index of the earlier zone the player picked, nil = deepest
		nextZone = Profile.nextZone(strength, station.gain), -- { index, id, name, depth, strength, reps } | nil
		capacity = #profile.slots,
		slots = slots,
		log = log,
		firstDockDone = profile.firstDockDone,
		state = extras.state or "Idle",
		pending = extras.pending,
		quickUnlocked = profile.firstDockDone,
		repsToGate = Profile.repsToLevel(strength, station.gain), -- pull-ups to the next slam level | nil
		gate = gateInfo, -- next slam level: { name (slam bar), depth (= at x 2), level, at } | nil
		studio = extras.studio == true,
	}
end

return Profile
