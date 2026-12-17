--!nonstrict
-- LIFT THE OCEAN! / pure-function tests for CatchMath, the Catalog data in Config, and Profile.
-- Usage: local run = require(script.Parent.Tests); local passed, failed = run()
-- Prints one line per test and a summary line "[OceanTests] N passed, M failed".
-- No Instances, no randomness: every roll uses a supplied U and every clock value is a literal.

local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Catalog = require(Ocean:WaitForChild("Catalog"))
local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local Profile = require(script.Parent.Profile)

local T = Config.tuning
local LEVELS = Config.levels
local ZONES = T.zones

-- the first zone's six creatures in rarity order: 1, 2, 4, 9, 20 and 50 coins per second
local FIRST = Config.creatures[ZONES[1].id]
local KOI, FOX, PUFF, TURTLE, MARLIN, TITAN = FIRST[1].id, FIRST[2].id, FIRST[3].id, FIRST[4].id, FIRST[5].id, FIRST[6].id
local UNKNOWN = "NoSuchCreature"

local TAG = "[OceanTests] "

local function expect(condition, message)
	if not condition then
		error(message or "expectation failed", 0)
	end
end

local function near(a, b, tolerance)
	if type(a) ~= "number" or type(b) ~= "number" then
		return false
	end
	return math.abs(a - b) <= (tolerance or 1e-9)
end

local function expectNear(a, b, tolerance, label)
	expect(near(a, b, tolerance), (label or "value") .. ": got " .. tostring(a) .. ", wanted " .. tostring(b))
end

local function expectEqual(a, b, label)
	expect(a == b, (label or "value") .. ": got " .. tostring(a) .. ", wanted " .. tostring(b))
end

-- probability of tier `from` or better at luck L, in percent
local function orBetterPercent(L, from)
	local odds = CatchMath.tierOdds(L)
	local sum = 0
	for i = from, CatchMath.tierCount do
		sum = sum + odds[i]
	end
	return sum * 100
end

-- a profile with the given species docked in slots 1.. at time 0
local function profileWith(speciesIds)
	local profile = Profile.new(0)
	for i, speciesId in ipairs(speciesIds) do
		local ok, reason = Profile.dock(profile, 0, i, speciesId)
		expect(ok, "setup dock failed: " .. tostring(reason))
	end
	return profile
end

-- a profile with every aquarium slot taken at time 0: the tier 1 and tier 2 creatures, then tier 3s.
-- Returns the profile and its total rate.
local function fullProfile()
	local speciesIds = { KOI, FOX }
	local rate = 1 + 2
	for _ = 3, T.slots do
		table.insert(speciesIds, PUFF)
		rate = rate + 4
	end
	return profileWith(speciesIds), rate
end

-- a profile earning 1 coin/s (one tier 1 creature docked at time 0) with `coins` whole coins in the bank
local function shopper(coins)
	local profile = profileWith({ KOI })
	expect(Profile.setCoins(profile, 0, coins), "setup coins")
	return profile
end

local function run()
	local passed, failed = 0, 0

	local function test(name, body)
		local ok, err = pcall(body)
		if ok then
			passed = passed + 1
			print(TAG .. "PASS  " .. name)
		else
			failed = failed + 1
			warn(TAG .. "FAIL  " .. name .. "  ->  " .. tostring(err))
		end
	end

	------------------------------------------------------------------------------------
	-- CatchMath
	------------------------------------------------------------------------------------
	test("cumulative table matches the design weights", function()
		local want = { 0.66, 0.90, 0.98, 0.998, 0.99999, 1 }
		expectEqual(CatchMath.tierCount, 6, "tierCount")
		expectEqual(CatchMath.cumulative[0], 0, "C[0]")
		for i = 1, 6 do
			expectNear(CatchMath.cumulative[i], want[i], 1e-12, "C[" .. i .. "]")
		end
	end)

	test("rollTier boundaries at L = 1 (just below / at / just above each edge)", function()
		local eps = 1e-9
		for i = 1, 5 do
			local edge = CatchMath.cumulative[i]
			expectEqual(CatchMath.rollTier(edge - eps, 1), i, "U just below " .. edge)
			expectEqual(CatchMath.rollTier(edge, 1), i, "U at " .. edge)
			expectEqual(CatchMath.rollTier(edge + eps, 1), i + 1, "U just above " .. edge)
		end
		expectEqual(CatchMath.rollTier(1e-12, 1), 1, "U near 0")
		expectEqual(CatchMath.rollTier(0.5, 1), 1, "U 0.5")
		expectEqual(CatchMath.rollTier(0.999995, 1), 6, "U 0.999995")
	end)

	test("rollTier multiplies only the Rare-and-up weights by the luck (L = 1.5)", function()
		local total = 66000 + 24000 + 1.5 * (8000 + 1800 + 199 + 1)
		local edge = 66000 / total
		expectEqual(CatchMath.rollTier(0.60, 1), 1, "U 0.60 at L 1")
		expectEqual(CatchMath.rollTier(edge - 1e-9, 1.5), 1, "just below the Common edge")
		expectEqual(CatchMath.rollTier(edge + 1e-9, 1.5), 2, "just above the Common edge")
		local rare = (66000 + 24000 + 1.5 * 8000) / total
		expectEqual(CatchMath.rollTier(rare - 1e-9, 1.5), 3, "just below the Rare edge")
		expectEqual(CatchMath.rollTier(rare + 1e-9, 1.5), 4, "just above the Rare edge")
	end)

	test("rollTier at L = 7.5 and at the deepest luck", function()
		local total = 66000 + 24000 + 7.5 * (8000 + 1800 + 199 + 1)
		expectEqual(CatchMath.rollTier(0.04, 7.5), 1, "U 0.04")
		expectEqual(CatchMath.rollTier(66000 / total + 1e-9, 7.5), 2, "just above the Common edge")
		expectEqual(CatchMath.rollTier(0.60, 7.5), 3, "U 0.60")
		expectEqual(CatchMath.rollTier(1 - 7.5 / total + 1e-9, 7.5), 6, "inside the Secret band")
		expectEqual(CatchMath.rollTier(1 - 7.5 / total - 1e-9, 7.5), 5, "just below the Secret band")
		-- commons never vanish, however lucky the dive
		local deep = CatchMath.tierOdds(44.2)
		expectEqual(deep[1] > 0.10, true, "Common is still above 10% at 44.2x")
	end)

	test("rollTier falls back to the last tier", function()
		expectEqual(CatchMath.rollTier(1, 1), 6, "U = 1")
		expectEqual(CatchMath.rollTier(1.0000001, 1), 6, "U above 1")
		expectEqual(CatchMath.rollTier(0 / 0, 1), 6, "U NaN")
		expectEqual(CatchMath.rollTier(2, 7.5), 6, "U = 2 at L 7.5")
	end)

	test("tierOdds sum to 1", function()
		for _, L in ipairs({ 1, 1.5, 1.875, 5, 7.5, 1000 }) do
			local odds = CatchMath.tierOdds(L)
			local sum = 0
			for i = 1, CatchMath.tierCount do
				expect(odds[i] >= 0, "negative odds at L " .. L)
				sum = sum + odds[i]
			end
			expectNear(sum, 1, 1e-9, "sum at L " .. L)
		end
	end)

	test("tierOdds match the design table at L = 1", function()
		local odds = CatchMath.tierOdds(1)
		expectNear(odds[1], 0.66, 1e-9, "Common")
		expectNear(odds[2], 0.24, 1e-9, "Uncommon")
		expectNear(odds[3], 0.08, 1e-9, "Rare")
		expectNear(orBetterPercent(1, 4), 2.000, 0.0005, "Epic or better %")
		expectNear(orBetterPercent(1, 5), 0.200, 0.0005, "Legendary or better %")
		expectNear(orBetterPercent(1, 6), 0.00100, 0.0005, "Secret %")
		expectNear(orBetterPercent(1, 6), 0.00100, 0.000001, "Secret % (tight)")
	end)

	test("tierOdds match the weights at L = 1.5, 5 and 100", function()
		for _, L in ipairs({ 1.5, 5, 100 }) do
			local total = 66000 + 24000 + L * (8000 + 1800 + 199 + 1)
			local odds = CatchMath.tierOdds(L)
			expectNear(odds[1], 66000 / total, 1e-12, "Common at L " .. L)
			expectNear(odds[2], 24000 / total, 1e-12, "Uncommon at L " .. L)
			expectNear(odds[3], L * 8000 / total, 1e-12, "Rare at L " .. L)
			expectNear(odds[4], L * 1800 / total, 1e-12, "Epic at L " .. L)
			expectNear(odds[5], L * 199 / total, 1e-12, "Legendary at L " .. L)
			expectNear(odds[6], L * 1 / total, 1e-12, "Secret at L " .. L)
		end
		local boosted = CatchMath.tierOdds(100)
		expectNear(boosted[3] + boosted[4] + boosted[5] + boosted[6], 0.9174311927, 1e-9, "Rare or better at 100x")
		expectNear(boosted[6], 0.0000917431, 1e-9, "Secret at 100x")
	end)

	test("depth is 2 m per Strength but never less than 10 m; depthLuck, timingLuck, effectiveLuck", function()
		expectEqual(T.minDepth, 10, "minDepth")
		expectEqual(T.metersPerStrength, 2, "metersPerStrength")
		expectEqual(CatchMath.depthForStrength(0), 10, "depth at Strength 0")
		expectEqual(CatchMath.depthForStrength(4), 10, "depth at 4")
		expectEqual(CatchMath.depthForStrength(5), 10, "depth at 5")
		expectEqual(CatchMath.depthForStrength(6), 12, "depth at 6")
		expectEqual(CatchMath.depthForStrength(25), 50, "depth at 25")
		expectEqual(CatchMath.maxDepth, math.huge, "no depth cap: every zone is playable")
		expectEqual(CatchMath.depthForStrength(1600000), 3200000, "depth at the top level")
		expectEqual(CatchMath.depthForStrength(Profile.MAX_STRENGTH), 2 * Profile.MAX_STRENGTH, "depth at the preview clamp")
		expectNear(CatchMath.depthLuck(0), 1, 1e-12, "depthLuck 0 m")
		expectNear(CatchMath.depthLuck(10), 1.72, 1e-12, "depthLuck 10 m")
		expectNear(CatchMath.depthLuck(48), 4.456, 1e-12, "depthLuck 48 m")
		expectNear(CatchMath.depthLuck(-5), 1, 1e-12, "depthLuck negative depth")
		expectEqual(CatchMath.timingLuck(true), 1.5, "timingLuck perfect")
		expectEqual(CatchMath.timingLuck(false), 1, "timingLuck normal")
		expectNear(CatchMath.effectiveLuck(1, 1.5, 1, 1.25), 1.875, 1e-12, "L = 1 x 1.5 x 1 x 1.25")
		expectEqual(CatchMath.effectiveLuck(1, 1, 1, 0.5), 1, "luck floor")
		expectEqual(CatchMath.effectiveLuck(100, 1.5, 10, 2), 1000, "luck cap")
		-- depth luck climbs all the way down: +3.6 per zone passed
		expectNear(CatchMath.depthLuck(50), 4.6, 1e-12, "depthLuck at the Coral gate")
		expectNear(CatchMath.depthLuck(125), 6.4, 1e-12, "depthLuck half way through Coral")
		expectNear(CatchMath.depthLuck(10000), 26.2, 1e-12, "depthLuck at the Volcanic gate")
		expectNear(CatchMath.depthLuck(500000), 40.6, 1e-12, "depthLuck at the Cosmic gate")
		expectNear(CatchMath.depthLuck(1000000), 44.2, 1e-12, "depthLuck tops out in the last zone")
		expectNear(CatchMath.depthLuck(CatchMath.depthForStrength(Profile.MAX_STRENGTH)), 44.2, 1e-12, "depthLuck at the deepest dive")
		local deep = CatchMath.effectiveLuck(30, 1.5, 1, CatchMath.depthLuck(CatchMath.depthForStrength(Profile.MAX_STRENGTH)))
		expectEqual(deep, T.luckCap, "luck at the deepest dive with the best bait is the cap")
	end)

	test("revealTime, oneIn, releasePayout, speciesForTier", function()
		expectNear(CatchMath.revealTime(1, false), 8.26, 1e-9, "Common reveal")
		expectNear(CatchMath.revealTime(4, false), 9.66, 1e-9, "Epic reveal")
		expectNear(CatchMath.revealTime(6, false), 11.06, 1e-9, "Secret reveal")
		expectNear(CatchMath.revealTime(6, true), 2.0, 1e-9, "Quick Lift")
		expectEqual(CatchMath.oneIn(0.02), 50, "1 in 50")
		expectEqual(CatchMath.oneIn(0.00001), 100000, "1 in 100000")
		expectEqual(CatchMath.oneIn(1), 1, "1 in 1")
		expectEqual(CatchMath.releasePayout(4), 80, "release 4/s")
		expectEqual(CatchMath.speciesForTier("Shallows", 1).id, "01-Sunstar-Koi", "Shallows tier 1")
		expectEqual(CatchMath.speciesForTier("Shallows", 6).id, "06-Pearlclaw-Titan", "Shallows tier 6")
		expectEqual(CatchMath.speciesForTier("Cosmic", 6).id, "72-Prismwake-Sovereign", "Cosmic tier 6")
		for zoneIndex, zone in ipairs(ZONES) do
			for tier = 1, CatchMath.tierCount do
				local species = CatchMath.speciesForTier(zone.id, tier)
				expect(species ~= nil, "a creature for " .. zone.id .. " tier " .. tier)
				expectEqual(species.tier, tier, zone.id .. " tier " .. tier)
				expectEqual(species.number, (zoneIndex - 1) * 6 + tier, zone.id .. " tier " .. tier .. " number")
			end
		end
		expectEqual(CatchMath.speciesForTier("Nowhere", 1), nil, "unknown zone")
	end)

	------------------------------------------------------------------------------------
	-- Catalog data as Config serves it
	------------------------------------------------------------------------------------
	test("Config serves the Catalog: 15 levels, 12 zones, 72 creatures (six per zone, index = tier)", function()
		expectEqual(Config.levels, Catalog.levels, "Config.levels is Catalog.levels")
		expectEqual(T.zones, Catalog.zones, "tuning.zones is Catalog.zones")
		expectEqual(#LEVELS, 15, "levels")
		expectEqual(#ZONES, 12, "zones")
		expectEqual(#Catalog.creatures, 72, "catalogue creatures")

		for i, level in ipairs(LEVELS) do
			expectEqual(level.level, i, "level number " .. i)
			expect(Profile.isInteger(level.at) and level.at >= 0, "level " .. i .. " at")
			expect(Profile.isInteger(level.xp) and level.xp >= 1, "level " .. i .. " xp")
			expect(Profile.isInteger(level.price) and level.price >= 0, "level " .. i .. " price")
			expect(type(level.pull) == "string" and #level.pull > 0, "level " .. i .. " station name")
			expect(type(level.slam) == "string" and #level.slam > 0, "level " .. i .. " slam bar name")
			expect(type(level.impact) == "string" and #level.impact > 0, "level " .. i .. " impact")
			if i > 1 then
				expect(level.at > LEVELS[i - 1].at, "level thresholds rise: " .. i)
				expect(level.xp > LEVELS[i - 1].xp, "station xp rises: " .. i)
				expect(level.price > LEVELS[i - 1].price, "station prices rise: " .. i)
			end
		end
		expectEqual(LEVELS[1].at, 0, "level 1 from Strength 0")
		expectEqual(LEVELS[1].price, 0, "the first station is free")
		expectEqual(LEVELS[2].at, 25, "level 2 at 25")
		expectEqual(LEVELS[3].at, 85, "level 3 at 85")
		expectEqual(LEVELS[4].at, 225, "level 4 at 225")

		local zoneIds = {}
		for i, zone in ipairs(ZONES) do
			expect(type(zone.id) == "string" and not zoneIds[zone.id], "zone id is unique: " .. i)
			zoneIds[zone.id] = true
			expect(type(zone.name) == "string" and #zone.name > 0, "zone name: " .. i)
			expectEqual(zone.playable, true, "zone " .. zone.id .. " is playable")
			if i > 1 then
				expect(zone.depth > ZONES[i - 1].depth, "zone depths rise: " .. i)
			end
		end
		expectEqual(ZONES[1].depth, 0, "the first zone starts at the surface")
		expectEqual(ZONES[1].id, "Shallows", "first zone")
		expectEqual(ZONES[12].id, "Cosmic", "last zone")
		expectEqual(ZONES[12].depth, 500000, "last zone depth")

		local count = 0
		for _ in pairs(Config.species) do
			count = count + 1
		end
		expectEqual(count, 72, "Config.species holds exactly the 72 catalogue creatures")
		local zoneLists = 0
		for _ in pairs(Config.creatures) do
			zoneLists = zoneLists + 1
		end
		expectEqual(zoneLists, 12, "one creature list per zone")
		for zoneIndex, zone in ipairs(ZONES) do
			local list = Config.creatures[zone.id]
			expect(type(list) == "table", "creature list of " .. zone.id)
			expectEqual(#list, 6, "six creatures in " .. zone.id)
			for i, rec in ipairs(list) do
				local label = zone.id .. " #" .. i
				local src = Catalog.creatures[(zoneIndex - 1) * 6 + i]
				expectEqual(rec.id, src.id, label .. " id")
				expectEqual(rec.name, src.name, label .. " name")
				expectEqual(rec.nickname, src.nickname, label .. " nickname")
				expectEqual(rec.number, (zoneIndex - 1) * 6 + i, label .. " number")
				expectEqual(rec.zone, zone.id, label .. " zone")
				expectEqual(rec.index, i, label .. " index")
				expectEqual(rec.tier, i, label .. " tier = index")
				expectEqual(rec.rate, src.rate, label .. " rate")
				expectEqual(rec.cube, src.cube, label .. " cube")
				expectEqual(rec.span, src.span, label .. " span")
				expectEqual(rec.glow, src.glow, label .. " glow")
				expect(typeof(rec.glowColor) == "Color3", label .. " glowColor")
				expect(Profile.isFinite(rec.rate) and rec.rate > 0, label .. " earns")
				expect(Profile.isFinite(rec.cube) and rec.cube > 0, label .. " cube size")
				expectEqual(Config.species[rec.id], rec, label .. " is the species record")
				if i > 1 then
					expect(rec.rate > list[i - 1].rate, label .. " earns more than the tier below")
				end
			end
		end
		expectEqual(Config.species["01-Sunstar-Koi"].name, "Sunstar Koi", "creature 1")
		expectEqual(Config.species["72-Prismwake-Sovereign"].rate, 1000000, "creature 72 rate")
	end)

	test("phase 3 tuning: Strength starts at 0, lifts give none, 1.37 s reps, the old tables are gone", function()
		expectEqual(T.startStrength, 0, "startStrength")
		expectEqual(T.strengthPerLift, 0, "strengthPerLift")
		expectEqual(T.training.interval, 1.37, "training interval")
		expectNear(Profile.TRAIN_ACCEPT, 1.30, 1e-9, "reps are accepted from 1.30 s")
		expect(Profile.TRAIN_ACCEPT < T.training.interval, "the server accepts the client's rhythm")
		expectEqual(T.training.gain, LEVELS[1].xp, "training.gain is the first station's xp")
		expectEqual(T.training.name, LEVELS[1].pull, "training.name is the first station")
		expectEqual(T.rigs, nil, "the phase 2 rigs table is gone")
		expectEqual(Config.levelForStrength, Catalog.levelForStrength, "Config.levelForStrength")
		for id, rec in pairs(Config.species) do
			expectEqual(string.match(id, "^%d%d%-") ~= nil, true, "catalogue id: " .. tostring(id))
			expect(rec.number ~= nil, "catalogue record: " .. tostring(id))
		end
		expectEqual(Profile.MAX_STRENGTH, 5e6, "MAX_STRENGTH")
		expect(Profile.MAX_STRENGTH >= LEVELS[#LEVELS].at, "the preview clamp reaches the top level")
	end)

	------------------------------------------------------------------------------------
	-- Profile
	------------------------------------------------------------------------------------
	test("Profile.new starts at Strength 0, 0 coins, 1x pearl, the first station, every aquarium slot empty", function()
		local profile = Profile.new(100)
		expectEqual(profile.strength, 0, "strength")
		expectEqual(profile.coins, 0, "coins")
		expectEqual(profile.pearl, 1, "pearl")
		expectEqual(profile.stationLevel, 1, "station level")
		expectEqual(profile.zoneChoice, nil, "zone choice")
		expectEqual(T.slots, 8, "aquarium capacity")
		expectEqual(#profile.slots, T.slots, "slot count")
		for i = 1, T.slots do
			expectEqual(profile.slots[i], false, "slot " .. i .. " empty")
		end
		expectEqual(Profile.totalRate(profile), 0, "rate")
		expectEqual(Profile.firstEmptySlot(profile), 1, "first empty slot")
		expectEqual(Profile.lowestUnpinned(profile), nil, "lowest unpinned")
		expectEqual(profile.firstDockDone, false, "firstDockDone")
		Profile.accrue(profile, 500)
		expectEqual(Profile.coinsAt(profile, 900), 0, "no rate, no coins")
	end)

	test("accrual keeps the fractional carry (rate 1, 0.4 s x 3 = 1.2 coins, display 1)", function()
		local profile = profileWith({ KOI })
		Profile.accrue(profile, 0.4)
		expectEqual(profile.coins, 0, "whole coins after 0.4 s")
		Profile.accrue(profile, 0.8)
		expectEqual(profile.coins, 0, "whole coins after 0.8 s")
		Profile.accrue(profile, 1.2)
		expectEqual(profile.coins, 1, "whole coins after 1.2 s")
		expectNear(profile.carry, 0.2, 1e-9, "carry")
		expectNear(Profile.coinsAt(profile, 1.2), 1.2, 1e-9, "float balance")
		expectNear(Profile.coinsAt(profile, 2.2), 2.2, 1e-9, "coinsAt extrapolates")
		expectEqual(profile.coins, 1, "coinsAt does not mutate")
		-- time never runs backwards and bad clocks are refused
		Profile.accrue(profile, 0.5)
		expectNear(Profile.coinsAt(profile, 1.2), 1.2, 1e-9, "older clock ignored")
		local ok, reason = Profile.accrue(profile, 0 / 0)
		expectEqual(ok, false, "NaN clock refused")
		expectEqual(reason, "BadTime", "NaN clock reason")
	end)

	test("dock sets the rate, the slot record and firstDockDone", function()
		local profile = Profile.new(0)
		local ok, reason = Profile.dock(profile, 0, 1, KOI)
		expect(ok, "dock refused: " .. tostring(reason))
		expectEqual(Profile.totalRate(profile), 1, "rate after the tier 1 creature")
		expectEqual(profile.firstDockDone, true, "firstDockDone")
		expectEqual(Profile.firstEmptySlot(profile), 2, "first empty slot")
		local slot = profile.slots[1]
		expectEqual(slot.speciesId, KOI, "speciesId")
		expectEqual(slot.name, FIRST[1].name, "name")
		expectEqual(slot.rate, 1, "slot rate")
		expectEqual(slot.tier, 1, "tier")
		expectEqual(slot.pinned, false, "pinned")
		expect(Profile.dock(profile, 0, 3, PUFF), "dock slot 3")
		expectEqual(Profile.totalRate(profile), 5, "rate after the tier 3 creature")
		expect(profile.slots[1].uid ~= profile.slots[3].uid, "uids are unique")
	end)

	test("dock validates its arguments and changes nothing on failure", function()
		local profile = profileWith({ KOI })
		local ok, reason = Profile.dock(profile, 0, 1, FOX)
		expectEqual(ok, false, "occupied slot")
		expectEqual(reason, "SlotOccupied", "occupied reason")
		expectEqual(Profile.dock(profile, 0, 0, FOX), false, "slot 0")
		expectEqual(Profile.dock(profile, 0, T.slots + 1, FOX), false, "slot past the last")
		expectEqual(Profile.dock(profile, 0, 1.5, FOX), false, "slot 1.5")
		expectEqual(Profile.dock(profile, 0, "2", FOX), false, "slot as string")
		expectEqual(Profile.dock(profile, 0, 0 / 0, FOX), false, "slot NaN")
		expectEqual(Profile.dock(profile, 0, 2, UNKNOWN), false, "unknown species")
		expectEqual(Profile.dock(profile, 0, 2, nil), false, "nil species")
		expectEqual(Profile.dock(profile, 0, 2, 1), false, "species as a number")
		expectEqual(Profile.dock(profile, math.huge, 2, FOX), false, "infinite clock")
		expectEqual(Profile.totalRate(profile), 1, "rate unchanged")
		expectEqual(profile.slots[2], false, "slot 2 still empty")
	end)

	test("accrue happens at the OLD rate before a dock changes it", function()
		local profile = profileWith({ KOI }) -- 1/s from t = 0
		expect(Profile.dock(profile, 10, 2, PUFF), "dock at t = 10") -- now 5/s
		expectEqual(profile.coins, 10, "10 s at 1/s, not at 5/s")
		Profile.accrue(profile, 12)
		expectEqual(profile.coins, 20, "then 2 s at 5/s")
	end)

	test("swap archives the old creature without coins and reports the net change", function()
		local profile, rate = fullProfile() -- 1 + 2 + 4 + 4 + ...
		expectEqual(Profile.totalRate(profile), rate, "rate of a full aquarium")
		expectEqual(Profile.firstEmptySlot(profile), nil, "aquarium is full")
		expectEqual(Profile.lowestUnpinned(profile), 1, "lowest earner")
		local ok, reason, info = Profile.swap(profile, 0, 1, TURTLE)
		expect(ok, "swap refused: " .. tostring(reason))
		expectEqual(info.oldSpeciesId, KOI, "old species")
		expectEqual(info.oldName, FIRST[1].name, "old name")
		expectEqual(info.net, 8, "net change per second")
		expectEqual(profile.coins, 0, "no coins for the archived creature")
		expectNear(Profile.coinsAt(profile, 0), 0, 1e-9, "float balance")
		expectEqual(profile.slots[1].speciesId, TURTLE, "new occupant")
		expectEqual(Profile.totalRate(profile), rate + 8, "rate after swap")
		expectEqual(Profile.lowestUnpinned(profile), 2, "new lowest earner")
	end)

	test("swap accrues at the old rate first and refuses an empty slot", function()
		local profile = profileWith({ KOI, FOX }) -- 3/s
		expect(Profile.swap(profile, 10, 1, MARLIN), "swap at t = 10") -- now 22/s
		expectEqual(profile.coins, 30, "10 s at 3/s")
		Profile.accrue(profile, 11)
		expectEqual(profile.coins, 52, "then 1 s at 22/s")
		local ok, reason = Profile.swap(profile, 11, 3, KOI)
		expectEqual(ok, false, "empty slot")
		expectEqual(reason, "SlotEmpty", "empty slot reason")
	end)

	test("a pinned slot cannot be swapped", function()
		local profile = profileWith({ KOI, FOX, PUFF })
		expect(Profile.pin(profile, 0, 1, true), "pin slot 1")
		expectEqual(profile.slots[1].pinned, true, "pinned flag")
		local ok, reason = Profile.swap(profile, 0, 1, MARLIN)
		expectEqual(ok, false, "swap into a pinned slot")
		expectEqual(reason, "SlotPinned", "pinned reason")
		expectEqual(profile.slots[1].speciesId, KOI, "occupant unchanged")
		expectEqual(Profile.totalRate(profile), 7, "rate unchanged")
		expectEqual(Profile.lowestUnpinned(profile), 2, "lowest unpinned skips the pinned slot")
		expect(Profile.pin(profile, 0, 2, true), "pin slot 2")
		expect(Profile.pin(profile, 0, 3, true), "pin slot 3")
		expectEqual(Profile.lowestUnpinned(profile), nil, "all pinned")
		expect(Profile.pin(profile, 0, 1, false), "unpin slot 1")
		expect(Profile.swap(profile, 0, 1, MARLIN), "swap after unpin")
		expectEqual(profile.slots[1].pinned, false, "the new occupant starts unpinned")
	end)

	test("pin validates its arguments", function()
		local profile = profileWith({ KOI })
		expectEqual(Profile.pin(profile, 0, 2, true), false, "empty slot")
		expectEqual(Profile.pin(profile, 0, 1, "yes"), false, "non-boolean")
		expectEqual(Profile.pin(profile, 0, 1, nil), false, "nil flag")
		expectEqual(Profile.pin(profile, 0, T.slots + 1, true), false, "slot out of range")
		expectEqual(Profile.pin(profile, 0, 0, true), false, "slot 0")
		expectEqual(profile.slots[1].pinned, false, "unchanged")
	end)

	test("release pays 20 x rate after accruing", function()
		local profile = profileWith({ KOI }) -- 1/s
		local ok, reason, paid = Profile.release(profile, 2.5, PUFF)
		expect(ok, "release refused: " .. tostring(reason))
		expectEqual(paid, 80, "payout for a 4/s catch")
		expectEqual(profile.coins, 82, "2 accrued + 80")
		expectNear(Profile.coinsAt(profile, 2.5), 82.5, 1e-9, "float balance keeps the half coin")
		expectEqual(Profile.totalRate(profile), 1, "rate unchanged")
		local _, _, titan = Profile.release(profile, 2.5, TITAN)
		expectEqual(titan, 1000, "payout for a 50/s catch")
		expectEqual(Profile.release(profile, 2.5, UNKNOWN), false, "unknown species")
		expectEqual(profile.coins, 1082, "nothing paid for an unknown species")
	end)

	test("the deepest creatures earn and pay in whole coins (1,000,000 /s)", function()
		local best = Config.creatures[ZONES[#ZONES].id][6]
		expectEqual(best.rate, 1000000, "the top creature's rate")
		local ids = {}
		for i = 1, T.slots do
			ids[i] = best.id
		end
		local profile = profileWith(ids)
		expectEqual(Profile.totalRate(profile), T.slots * 1000000, "rate of a full top aquarium")
		Profile.accrue(profile, 3600.25)
		expectEqual(profile.coins, T.slots * 1000000 * 3600.25, "an hour and a quarter second, exactly")
		expectEqual(profile.carry, 0, "no fraction left")
		local before = profile.coins
		local ok, _, paid = Profile.release(profile, 3600.25, best.id)
		expect(ok, "release")
		expectEqual(paid, 20000000, "20 s of 1,000,000 /s")
		expectEqual(profile.coins, before + 20000000, "paid in full")
		local snap = Profile.snapshot(profile, 3601.25)
		expectEqual(snap.coins, before + 20000000 + T.slots * 1000000, "snapshot coins one second later")
	end)

	test("log counts and Strength changes", function()
		local profile = Profile.new(0)
		expectEqual(Profile.logCount(profile, KOI), 0, "unseen species")
		expect(Profile.recordCatch(profile, KOI), "record 1")
		expect(Profile.recordCatch(profile, KOI), "record 2")
		expect(Profile.recordCatch(profile, MARLIN), "record 3")
		expectEqual(Profile.logCount(profile, KOI), 2, "tier 1 count")
		expectEqual(Profile.logCount(profile, MARLIN), 1, "tier 5 count")
		expectEqual(profile.catches, 3, "total catches")
		expectEqual(Profile.recordCatch(profile, UNKNOWN), false, "unknown species")
		expectEqual(profile.catches, 3, "total unchanged")
		expectEqual(profile.strength, 0, "catches give no Strength")
		expect(Profile.addStrength(profile, 1), "+1 Strength")
		expectEqual(profile.strength, 1, "strength after +1")
		expectEqual(Profile.addStrength(profile, 0), false, "zero gain")
		expectEqual(Profile.addStrength(profile, 0.5), false, "fractional gain")
		expectEqual(Profile.addStrength(profile, -3), false, "negative gain")
		expectEqual(Profile.addStrength(profile, math.huge), false, "infinite gain")
		expectEqual(profile.strength, 1, "strength unchanged")
		expect(Profile.setStrength(profile, 9e9), "preview strength")
		expectEqual(profile.strength, 5e6, "clamped high")
		expect(Profile.setStrength(profile, -4), "preview strength low")
		expectEqual(profile.strength, 0, "clamped low")
		expect(Profile.setStrength(profile, 24.4), "preview strength rounded")
		expectEqual(profile.strength, 24, "rounded")
		expect(Profile.setStrength(profile, 1600000), "preview strength at the top level")
		expectEqual(profile.strength, 1600000, "large values are kept exactly")
		expectEqual(Profile.setStrength(profile, 0 / 0), false, "NaN strength")
		expectEqual(Profile.setStrength(profile, "9"), false, "string strength")
		expectEqual(profile.strength, 1600000, "unchanged by refusals")
	end)

	test("training needs the first dock and 1.30 s between reps", function()
		local xp = LEVELS[1].xp
		local profile = Profile.new(0)
		local ok, reason = Profile.train(profile, 1)
		expectEqual(ok, false, "locked before the first dock")
		expectEqual(reason, "Locked", "locked reason")
		expect(Profile.dock(profile, 1, 1, KOI), "first dock")
		expect(Profile.train(profile, 10), "first rep")
		expectEqual(profile.strength, xp, "strength after 1 rep")
		ok, reason = Profile.train(profile, 11.25)
		expectEqual(ok, false, "1.25 s is too fast")
		expectEqual(reason, "TooFast", "too fast reason")
		expectEqual(profile.strength, xp, "strength unchanged")
		expect(Profile.train(profile, 11.31), "1.31 s is allowed")
		expect(Profile.train(profile, 11.31 + T.training.interval), "the client's 1.37 s rhythm is allowed")
		expectEqual(profile.strength, 3 * xp, "strength after 3 reps")
		ok, reason = Profile.train(profile, 0 / 0)
		expectEqual(ok, false, "NaN clock")
		expectEqual(reason, "BadTime", "NaN clock reason")
		expectEqual(profile.strength, 3 * xp, "strength unchanged by a bad clock")
	end)

	------------------------------------------------------------------------------------
	-- Levels: the slam bar follows Strength, the pull-up stations are bought
	------------------------------------------------------------------------------------
	test("the slam level follows Strength (25, 85, 225 ...) exactly like Catalog.levelForStrength", function()
		expectEqual(Profile.levelCount(), 15, "levelCount")
		expectEqual(Profile.slamLevel(0), 1, "Strength 0")
		expectEqual(Profile.slamLevel(24), 1, "Strength 24")
		expectEqual(Profile.slamLevel(25), 2, "Strength 25")
		expectEqual(Profile.slamLevel(84), 2, "Strength 84")
		expectEqual(Profile.slamLevel(85), 3, "Strength 85")
		expectEqual(Profile.slamLevel(225), 4, "Strength 225")
		expectEqual(Profile.slamLevel(1599999), 14, "one short of the top")
		expectEqual(Profile.slamLevel(1600000), 15, "the top level")
		expectEqual(Profile.slamLevel(Profile.MAX_STRENGTH), 15, "the preview clamp")
		expectEqual(Profile.slamLevel(-5), 1, "negative Strength")
		expectEqual(Profile.slamLevel(0 / 0), 1, "NaN Strength")
		expectEqual(Profile.slamLevel(nil), 1, "nil Strength")
		for i, level in ipairs(LEVELS) do
			expectEqual(Profile.slamLevel(level.at), i, "at the threshold of level " .. i)
			expectEqual(Profile.slamLevel(level.at + 1), i, "just past the threshold of level " .. i)
			if i > 1 then
				expectEqual(Profile.slamLevel(level.at - 1), i - 1, "just short of level " .. i)
			end
			for _, strength in ipairs({ level.at - 1, level.at, level.at + 1 }) do
				if strength >= 0 then
					expectEqual(Profile.slamLevel(strength), Catalog.levelForStrength(strength), "Catalog agrees at " .. strength)
				end
			end
		end

		local second = Profile.levelAt(2)
		expectEqual(second.level, 2, "levelAt.level")
		expectEqual(second.at, LEVELS[2].at, "levelAt.at")
		expectEqual(second.xp, LEVELS[2].xp, "levelAt.xp")
		expectEqual(second.price, LEVELS[2].price, "levelAt.price")
		expectEqual(second.pull, LEVELS[2].pull, "levelAt.pull")
		expectEqual(second.slam, LEVELS[2].slam, "levelAt.slam")
		expectEqual(second.impact, LEVELS[2].impact, "levelAt.impact")
		expect(second ~= LEVELS[2], "levelAt returns a copy")
		expectEqual(Profile.levelAt(0), nil, "levelAt 0")
		expectEqual(Profile.levelAt(16), nil, "levelAt past the end")
		expectEqual(Profile.levelAt(1.5), nil, "levelAt fraction")
		expectEqual(Profile.levelAt("2"), nil, "levelAt string")
	end)

	test("levelInfo gives the bar, the next threshold and the progress towards it", function()
		local info = Profile.levelInfo(0)
		expectEqual(info.index, 1, "index at 0")
		expectEqual(info.name, LEVELS[1].slam, "name at 0")
		expectEqual(info.impact, LEVELS[1].impact, "impact at 0")
		expectEqual(info.at, 0, "at")
		expectEqual(info.nextAt, 25, "nextAt")
		expectEqual(info.nextName, LEVELS[2].slam, "nextName")
		expectEqual(info.toNext, 25, "toNext")
		expectEqual(info.progress, 0, "progress at 0")
		expectEqual(info.count, 15, "count")
		info = Profile.levelInfo(10)
		expectNear(info.progress, 0.4, 1e-12, "progress at 10")
		expectEqual(info.toNext, 15, "toNext at 10")
		info = Profile.levelInfo(25)
		expectEqual(info.index, 2, "index at 25")
		expectEqual(info.name, LEVELS[2].slam, "name at 25")
		expectEqual(info.at, 25, "at 25")
		expectEqual(info.nextAt, 85, "nextAt at 25")
		expectEqual(info.progress, 0, "progress restarts")
		info = Profile.levelInfo(55)
		expectNear(info.progress, 0.5, 1e-12, "progress at 55")
		expectEqual(info.toNext, 30, "toNext at 55")
		info = Profile.levelInfo(84)
		expect(info.progress < 1 and info.progress > 0.98, "almost there at 84")
		for _, strength in ipairs({ 1600000, 4000000 }) do
			info = Profile.levelInfo(strength)
			expectEqual(info.index, 15, "top index at " .. strength)
			expectEqual(info.name, LEVELS[15].slam, "top name")
			expectEqual(info.nextAt, nil, "no next threshold")
			expectEqual(info.nextName, nil, "no next name")
			expectEqual(info.toNext, nil, "nothing left")
			expectEqual(info.progress, 1, "progress is full at the top")
		end
		expectEqual(Profile.levelInfo(0 / 0).index, 1, "NaN Strength")
	end)

	test("repsToLevel counts the pull-ups to the next slam level at the station's xp", function()
		expectEqual(Profile.repsToLevel(0, 5), 5, "0 -> 25 at 5")
		expectEqual(Profile.repsToLevel(0, 1), 25, "0 -> 25 at 1")
		expectEqual(Profile.repsToLevel(20, 5), 1, "20 -> 25 at 5")
		expectEqual(Profile.repsToLevel(21, 5), 1, "21 -> 25 rounds up")
		expectEqual(Profile.repsToLevel(24, 5), 1, "24 -> 25")
		expectEqual(Profile.repsToLevel(25, 5), 12, "25 -> 85 at 5")
		expectEqual(Profile.repsToLevel(25, 10), 6, "25 -> 85 at 10")
		expectEqual(Profile.repsToLevel(25, 7), 9, "25 -> 85 at 7 rounds up")
		expectEqual(Profile.repsToLevel(0, 50000), 1, "one rep is enough")
		expectEqual(Profile.repsToLevel(0, nil), 25, "no xp given")
		expectEqual(Profile.repsToLevel(0, 0), 25, "bad xp 0")
		expectEqual(Profile.repsToLevel(0, 0 / 0), 25, "bad xp NaN")
		expectEqual(Profile.repsToLevel(1600000, 50000), nil, "the top level has no next")
		expectEqual(Profile.repsToLevel(Profile.MAX_STRENGTH, 1), nil, "past the top")
		expectEqual(Profile.repsToLevel(1599999, 50000), 1, "one short of the top")
		expectEqual(Profile.repsToLevel(750000, 24000), math.ceil(850000 / 24000), "level 14 -> 15")
	end)

	test("a rep that crosses a threshold reports the new slam level", function()
		local profile = profileWith({ KOI })
		local xp = LEVELS[1].xp -- 5 per rep: the fifth rep reaches 25
		for rep = 1, 4 do
			local ok, reason, gain, leveled = Profile.train(profile, 10 + 2 * rep)
			expect(ok, "rep " .. rep .. " refused: " .. tostring(reason))
			expectEqual(gain, xp, "gain of rep " .. rep)
			expectEqual(leveled, nil, "no level-up on rep " .. rep)
		end
		expectEqual(profile.strength, 20, "strength after 4 reps")
		expectEqual(Profile.slamLevel(profile.strength), 1, "still level 1")
		local ok, reason, gain, leveled = Profile.train(profile, 20)
		expect(ok, "fifth rep refused: " .. tostring(reason))
		expectEqual(profile.strength, 25, "strength after 5 reps")
		expectEqual(leveled, 2, "the fifth rep reaches level 2")
		ok, reason, gain, leveled = Profile.train(profile, 22)
		expect(ok, "sixth rep refused: " .. tostring(reason))
		expectEqual(leveled, nil, "no level-up on the sixth rep")
		-- a refused rep reports nothing
		ok, reason, gain, leveled = Profile.train(profile, 22.5)
		expectEqual(ok, false, "too fast")
		expectEqual(gain, nil, "no gain")
		expectEqual(leveled, nil, "no level")
		-- one rep on the best station jumps several levels at once: the report is the level reached
		expect(Profile.setStation(profile, 15), "preview station 15")
		ok, reason, gain, leveled = Profile.train(profile, 30)
		expect(ok, "big rep refused: " .. tostring(reason))
		expectEqual(gain, LEVELS[15].xp, "the best station's xp")
		expectEqual(profile.strength, 30 + LEVELS[15].xp, "strength after the big rep")
		expectEqual(leveled, Catalog.levelForStrength(30 + LEVELS[15].xp), "level reached")
		expect(leveled > 3, "several levels in one rep")
	end)

	------------------------------------------------------------------------------------
	-- Zones
	------------------------------------------------------------------------------------
	test("zones unlock by depth: the deepest zone whose depth the dive reaches", function()
		expectEqual(Profile.zoneCount(), 12, "zoneCount")
		expectEqual(Profile.zoneIndexForDepth(0), 1, "0 m")
		expectEqual(Profile.zoneIndexForDepth(10), 1, "10 m")
		expectEqual(Profile.zoneIndexForDepth(49.9), 1, "49.9 m")
		expectEqual(Profile.zoneIndexForDepth(50), 2, "50 m")
		expectEqual(Profile.zoneIndexForDepth(199), 2, "199 m")
		expectEqual(Profile.zoneIndexForDepth(200), 3, "200 m")
		expectEqual(Profile.zoneIndexForDepth(499999), 11, "499,999 m")
		expectEqual(Profile.zoneIndexForDepth(500000), 12, "500,000 m")
		expectEqual(Profile.zoneIndexForDepth(1e9), 12, "deeper than everything")
		expectEqual(Profile.zoneIndexForDepth(-5), 1, "negative depth")
		expectEqual(Profile.zoneIndexForDepth(0 / 0), 1, "NaN depth")
		expectEqual(Profile.zonesUnlocked(0), 1, "Strength 0 (10 m)")
		expectEqual(Profile.zonesUnlocked(24), 1, "Strength 24 (48 m)")
		expectEqual(Profile.zonesUnlocked(25), 2, "Strength 25 (50 m)")
		expectEqual(Profile.zonesUnlocked(99), 2, "Strength 99")
		expectEqual(Profile.zonesUnlocked(100), 3, "Strength 100 (200 m)")
		expectEqual(Profile.zonesUnlocked(Profile.MAX_STRENGTH), 12, "the preview clamp")
		for i = 2, #ZONES do
			local needed = math.ceil(ZONES[i].depth / T.metersPerStrength)
			expectEqual(Profile.zonesUnlocked(needed), i, "Strength " .. needed .. " reaches zone " .. i)
			expectEqual(Profile.zonesUnlocked(needed - 1), i - 1, "Strength " .. (needed - 1) .. " stops at zone " .. (i - 1))
			expectEqual(Config.zoneForDepth(ZONES[i].depth).id, ZONES[i].id, "Config.zoneForDepth agrees at zone " .. i)
		end
		local coral = Profile.zoneAt(2)
		expectEqual(coral.index, 2, "zoneAt.index")
		expectEqual(coral.id, ZONES[2].id, "zoneAt.id")
		expectEqual(coral.name, ZONES[2].name, "zoneAt.name")
		expectEqual(coral.depth, 50, "zoneAt.depth")
		expect(coral ~= ZONES[2], "zoneAt returns a copy")
		expectEqual(Profile.zoneAt(0), nil, "zoneAt 0")
		expectEqual(Profile.zoneAt(13), nil, "zoneAt past the end")
		expectEqual(Profile.zoneAt("2"), nil, "zoneAt string")
	end)

	test("nextZone names the next zone to unlock and the pull-ups to it", function()
		local nextZone = Profile.nextZone(0, 5)
		expectEqual(nextZone.index, 2, "index")
		expectEqual(nextZone.id, ZONES[2].id, "id")
		expectEqual(nextZone.name, ZONES[2].name, "name")
		expectEqual(nextZone.depth, 50, "depth")
		expectEqual(nextZone.strength, 25, "Strength needed")
		expectEqual(nextZone.reps, 5, "reps at 5 per rep")
		expectEqual(Profile.nextZone(24, 5).reps, 1, "one rep short")
		expectEqual(Profile.nextZone(0, nil).reps, 25, "no xp given")
		nextZone = Profile.nextZone(25, 5)
		expectEqual(nextZone.index, 3, "after the Coral Kingdom")
		expectEqual(nextZone.strength, 100, "Strength for 200 m")
		expectEqual(nextZone.reps, 15, "reps from 25 to 100")
		expectEqual(Profile.nextZone(250000, 1), nil, "nothing beyond the last zone")
		expectEqual(Profile.nextZone(Profile.MAX_STRENGTH, 1), nil, "nothing beyond the last zone (clamp)")
	end)

	test("fishing: the deepest zone by default, an earlier unlocked zone on request", function()
		local profile = Profile.new(0)
		local zone, depth = Profile.fishing(profile)
		expectEqual(zone, 1, "zone at Strength 0")
		expectEqual(depth, 10, "depth at Strength 0")
		local ok, reason = Profile.setZone(profile, 2)
		expectEqual(ok, false, "zone 2 is locked at Strength 0")
		expectEqual(reason, "ZoneLocked", "locked reason")
		local chosen
		ok, reason, chosen = Profile.setZone(profile, 1)
		expect(ok, "picking the only zone: " .. tostring(reason))
		expectEqual(chosen, 1, "zone fished")
		expectEqual(profile.zoneChoice, nil, "the deepest zone is no choice")

		expect(Profile.setStrength(profile, 100), "Strength 100") -- 200 m: Kelp Forest (zone 3)
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 3, "deepest zone at Strength 100")
		expectEqual(depth, 200, "full depth")

		ok, reason = Profile.setZone(profile, 4)
		expectEqual(ok, false, "zone 4 is locked")
		expectEqual(reason, "ZoneLocked", "locked reason")
		for label, bad in pairs({ zero = 0, past = 13, fraction = 1.5, text = "2", nan = 0 / 0, inf = math.huge, negative = -1, flag = true }) do
			ok, reason = Profile.setZone(profile, bad)
			expectEqual(ok, false, "index " .. label)
			expectEqual(reason, "BadIndex", "index " .. label .. " reason")
		end
		expectEqual(profile.zoneChoice, nil, "refusals change nothing")

		ok, reason, chosen = Profile.setZone(profile, 1)
		expect(ok, "pick zone 1: " .. tostring(reason))
		expectEqual(chosen, 1, "zone fished after picking 1")
		expectEqual(profile.zoneChoice, 1, "choice stored")
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 1, "fishing zone 1")
		expectEqual(depth, ZONES[2].depth - T.nearMissMeters - 1, "near the bottom of zone 1, clear of the gate")
		expectEqual(depth, 45, "45 m")
		expect(depth < ZONES[2].depth - T.nearMissMeters, "not a near miss")
		expectEqual(Profile.zoneIndexForDepth(depth), 1, "that depth is inside zone 1")

		expect(Profile.setZone(profile, 2), "pick zone 2")
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 2, "fishing zone 2")
		expectEqual(depth, 195, "195 m")
		expectEqual(Profile.zoneIndexForDepth(depth), 2, "that depth is inside zone 2")

		ok, reason, chosen = Profile.setZone(profile, 3)
		expect(ok, "pick the deepest zone")
		expectEqual(chosen, 3, "zone fished")
		expectEqual(profile.zoneChoice, nil, "picking the deepest zone clears the choice")

		expect(Profile.setZone(profile, 2), "pick zone 2 again")
		ok, reason, chosen = Profile.setZone(profile, nil)
		expect(ok, "nil = deepest")
		expectEqual(chosen, 3, "back to the deepest zone")
		expectEqual(profile.zoneChoice, nil, "choice cleared")
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 3, "deepest again")
		expectEqual(depth, 200, "full depth again")

		-- the choice stays while the player gets stronger ...
		expect(Profile.setZone(profile, 2), "pick zone 2 once more")
		expect(Profile.setStrength(profile, 5000), "Strength 5000")
		expectEqual(Profile.zonesUnlocked(profile.strength), 8, "zone 8 at 10,000 m")
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 2, "still fishing zone 2")
		expectEqual(depth, 195, "still 195 m")
		-- ... and is dropped when it is no longer an EARLIER unlocked zone
		expect(Profile.setStrength(profile, 30), "Strength 30") -- 60 m: zone 2 is the deepest now
		expectEqual(profile.zoneChoice, nil, "choice dropped")
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 2, "deepest zone at Strength 30")
		expectEqual(depth, 60, "full depth at Strength 30")
		-- a stale or invalid stored choice is ignored
		profile.zoneChoice = 9
		zone, depth = Profile.fishing(profile)
		expectEqual(zone, 2, "locked choice ignored")
		expectEqual(depth, 60, "full depth with a locked choice")
		profile.zoneChoice = "1"
		expectEqual((Profile.fishing(profile)), 2, "non-number choice ignored")
	end)

	test("snapshot has the contract shape and does not mutate", function()
		local profile = profileWith({ KOI })
		Profile.recordCatch(profile, KOI)
		local pending = { catchId = 7 }
		local snap = Profile.snapshot(profile, 2.5, { state = "Pending", pending = pending, studio = true })
		expectEqual(snap.serverTime, 2.5, "serverTime")
		expectEqual(snap.strength, 0, "strength")
		expectEqual(snap.depth, 10, "depth")
		expectEqual(snap.fishDepth, 10, "fishDepth")
		expectNear(snap.coins, 2.5, 1e-9, "coins at serverTime")
		expectEqual(snap.rate, 1, "rate")
		expectEqual(snap.pearl, 1, "pearl")
		expectEqual(#snap.slots, T.slots, "slots")
		expectEqual(snap.slots[1].speciesId, KOI, "slot 1 species")
		expectEqual(snap.slots[1].name, FIRST[1].name, "slot 1 name")
		expectEqual(snap.slots[1].rate, 1, "slot 1 rate")
		expectEqual(snap.slots[1].tier, 1, "slot 1 tier")
		expectEqual(snap.slots[1].pinned, false, "slot 1 pinned")
		expect(snap.slots[1].uid ~= nil, "slot 1 uid")
		for i = 2, T.slots do
			expectEqual(snap.slots[i], false, "slot " .. i .. " empty")
		end
		expectEqual(snap.log[KOI], 1, "log")
		expectEqual(snap.firstDockDone, true, "firstDockDone")
		expectEqual(snap.quickUnlocked, true, "quickUnlocked")
		expectEqual(snap.state, "Pending", "state")
		expectEqual(snap.pending, pending, "pending")
		expectEqual(snap.studio, true, "studio")
		-- the slam bar and the way to the next one
		expectEqual(snap.level.index, 1, "level.index")
		expectEqual(snap.level.name, LEVELS[1].slam, "level.name")
		expectEqual(snap.level.impact, LEVELS[1].impact, "level.impact")
		expectEqual(snap.level.at, 0, "level.at")
		expectEqual(snap.level.nextAt, 25, "level.nextAt")
		expectEqual(snap.level.progress, 0, "level.progress")
		expectEqual(snap.level.toNext, 25, "level.toNext")
		expectEqual(snap.level.count, 15, "level.count")
		expectEqual(snap.repsToGate, 5, "repsToGate = pull-ups to the next slam level")
		expectEqual(snap.gate.name, LEVELS[2].slam, "gate is the next slam bar")
		expectEqual(snap.gate.depth, 50, "gate depth = at x 2")
		expectEqual(snap.gate.level, 2, "gate level")
		expectEqual(snap.gate.at, 25, "gate at")
		-- the station
		expectEqual(snap.station.level, 1, "station.level")
		expectEqual(snap.station.name, LEVELS[1].pull, "station.name")
		expectEqual(snap.station.xp, LEVELS[1].xp, "station.xp")
		expectEqual(snap.nextStation.level, 2, "nextStation.level")
		expectEqual(snap.nextStation.name, LEVELS[2].pull, "nextStation.name")
		expectEqual(snap.nextStation.price, LEVELS[2].price, "nextStation.price")
		expectEqual(snap.nextStation.xp, LEVELS[2].xp, "nextStation.xp")
		-- the zone
		expectEqual(snap.zone.index, 1, "zone index")
		expectEqual(snap.zone.id, "Shallows", "zone id")
		expectEqual(snap.zone.name, "Shallows", "zone name")
		expectEqual(snap.zone.depth, 0, "zone depth")
		expectEqual(snap.zonesUnlocked, 1, "zonesUnlocked")
		expectEqual(snap.zoneChoice, nil, "zoneChoice")
		expectEqual(snap.nextZone.index, 2, "nextZone.index")
		expectEqual(snap.nextZone.id, ZONES[2].id, "nextZone.id")
		expectEqual(snap.nextZone.depth, 50, "nextZone.depth")
		expectEqual(snap.nextZone.reps, 5, "nextZone.reps")
		-- copies, not references, and no accrual as a side effect
		expect(snap.slots ~= profile.slots and snap.slots[1] ~= profile.slots[1], "slots are copied")
		expect(snap.log ~= profile.log, "log is copied")
		expect(snap.zone ~= ZONES[1], "zone is copied")
		expect(snap.rig ~= snap.station, "rig is its own table")
		expectEqual(profile.coins, 0, "snapshot did not accrue")
		local fresh = Profile.snapshot(Profile.new(0), 0)
		expectEqual(fresh.state, "Idle", "default state")
		expectEqual(fresh.pending, nil, "default pending")
		expectEqual(fresh.studio, false, "default studio")
		expectEqual(fresh.quickUnlocked, false, "quick locked before the first dock")
		expectEqual(fresh.strength, 0, "fresh strength")
		expectEqual(fresh.depth, 10, "fresh depth")
	end)

	test("snapshot follows Strength, the station and the zone choice up to the top", function()
		local profile = shopper(1e12)
		expect(Profile.setStrength(profile, 100), "Strength 100")
		expect(Profile.buyStation(profile, 0), "station 2")
		expect(Profile.buyStation(profile, 0), "station 3")
		expect(Profile.setZone(profile, 1), "fish zone 1")
		local snap = Profile.snapshot(profile, 0)
		expectEqual(snap.strength, 100, "strength")
		expectEqual(snap.depth, 200, "depth is the full reach")
		expectEqual(snap.fishDepth, 45, "fishDepth is the chosen zone's dive")
		expectEqual(snap.zone.index, 1, "zone.index")
		expectEqual(snap.zone.id, ZONES[1].id, "zone.id")
		expectEqual(snap.zonesUnlocked, 3, "zonesUnlocked")
		expectEqual(snap.zoneChoice, 1, "zoneChoice")
		expectEqual(snap.level.index, 3, "level.index")
		expectEqual(snap.level.name, LEVELS[3].slam, "level.name")
		expectEqual(snap.level.at, 85, "level.at")
		expectEqual(snap.level.nextAt, 225, "level.nextAt")
		expectNear(snap.level.progress, 15 / 140, 1e-12, "level.progress")
		expectEqual(snap.level.toNext, 125, "level.toNext")
		expectEqual(snap.station.level, 3, "station.level")
		expectEqual(snap.station.xp, LEVELS[3].xp, "station.xp")
		expectEqual(snap.repsToGate, math.ceil(125 / LEVELS[3].xp), "repsToGate at the station's xp")
		expectEqual(snap.gate.name, LEVELS[4].slam, "gate name")
		expectEqual(snap.gate.depth, 450, "gate depth")
		expectEqual(snap.nextStation.level, 4, "nextStation.level")
		expectEqual(snap.nextStation.price, LEVELS[4].price, "nextStation.price")
		expectEqual(snap.nextZone.index, 4, "nextZone is beyond the deepest unlocked zone, not the chosen one")
		expectEqual(snap.nextZone.strength, 250, "nextZone.strength")
		expectEqual(snap.nextZone.reps, math.ceil(150 / LEVELS[3].xp), "nextZone.reps")
		expectEqual(profile.zoneChoice, 1, "snapshot did not change the choice")

		expect(Profile.setZone(profile, nil), "deepest again")
		snap = Profile.snapshot(profile, 0)
		expectEqual(snap.zone.index, 3, "zone follows the depth")
		expectEqual(snap.zoneChoice, nil, "no choice")
		expectEqual(snap.fishDepth, 200, "fishDepth = depth")

		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "top Strength")
		expect(Profile.setStation(profile, 15), "top station")
		local top = Profile.snapshot(profile, 0)
		expectEqual(top.strength, 5e6, "top strength")
		expectEqual(top.depth, 1e7, "top depth")
		expectEqual(top.level.index, 15, "top level")
		expectEqual(top.level.name, LEVELS[15].slam, "top slam bar")
		expectEqual(top.level.nextAt, nil, "no next threshold")
		expectEqual(top.level.progress, 1, "full progress")
		expectEqual(top.gate, nil, "no gate at the top")
		expectEqual(top.repsToGate, nil, "no reps at the top")
		expectEqual(top.station.level, 15, "top station")
		expectEqual(top.nextStation, nil, "no next station")
		expectEqual(top.nextRig, nil, "no next rig")
		expectEqual(top.zonesUnlocked, 12, "every zone unlocked")
		expectEqual(top.zone.id, ZONES[12].id, "the last zone")
		expectEqual(top.nextZone, nil, "no next zone")
	end)

	------------------------------------------------------------------------------------
	-- Shop: baits and pull-up stations
	------------------------------------------------------------------------------------
	test("shop catalogue: baits and the 15 stations are ordered, priced and named as designed", function()
		local baits = T.baits
		expect(type(baits) == "table" and #baits >= 2, "at least two baits")
		expectEqual(Profile.baitCount(), #baits, "baitCount")
		expectEqual(baits[1].price, 0, "the first bait is free")
		expectEqual(baits[1].luck, 1, "the first bait is 1x")
		local seen = {}
		for i, bait in ipairs(baits) do
			expect(type(bait.id) == "string" and not seen[bait.id], "bait id is unique: " .. i)
			seen[bait.id] = true
			expect(type(bait.name) == "string" and #bait.name > 0, "bait name: " .. i)
			expect(Profile.isInteger(bait.price) and bait.price >= 0, "bait price is a whole number: " .. i)
			expect(Profile.isFinite(bait.luck) and bait.luck >= 1, "bait luck: " .. i)
			if i > 1 then
				expect(bait.price > baits[i - 1].price, "bait prices rise: " .. i)
				expect(bait.luck > baits[i - 1].luck, "bait luck rises: " .. i)
			end
		end
		expectEqual(Profile.baitAt(2).id, baits[2].id, "baitAt id")
		expectEqual(Profile.baitAt(2).price, baits[2].price, "baitAt price")
		expectEqual(Profile.baitAt(0), nil, "baitAt 0")
		expectEqual(Profile.baitAt(#baits + 1), nil, "baitAt past the end")
		expectEqual(Profile.baitAt(1.5), nil, "baitAt fraction")

		expectEqual(Profile.stationCount(), 15, "stationCount")
		for i, level in ipairs(LEVELS) do
			local station = Profile.stationAt(i)
			expectEqual(station.level, i, "station level " .. i)
			expectEqual(station.name, level.pull, "station name " .. i)
			expectEqual(station.price, level.price, "station price " .. i)
			expectEqual(station.xp, level.xp, "station xp " .. i)
			expectEqual(station.tier, i, "station tier (old name) " .. i)
			expectEqual(station.gain, level.xp, "station gain (old name) " .. i)
		end
		expectEqual(Profile.stationAt(1).price, 0, "the first station is free")
		expectEqual(Profile.stationAt(16), nil, "stationAt past the end")
		expectEqual(Profile.stationAt(0), nil, "stationAt 0")
		expectEqual(Profile.stationAt("2"), nil, "stationAt string")
		-- the phase 2 names still work
		expectEqual(Profile.rigCount(), 15, "rigCount")
		expectEqual(Profile.rigAt(15).name, LEVELS[15].pull, "rigAt name")
		expectEqual(Profile.rigAt(16), nil, "rigAt past the end")
		expectEqual(Profile.buyRig, Profile.buyStation, "buyRig is buyStation")
		expectEqual(Profile.rigInfo, Profile.stationInfo, "rigInfo is stationInfo")
		expectEqual(Profile.nextRig, Profile.nextStation, "nextRig is nextStation")
	end)

	test("a new profile owns the first bait and the first station", function()
		local profile = Profile.new(0)
		expectEqual(profile.bait, 1, "equipped bait")
		expectEqual(profile.stationLevel, 1, "station level")
		expectEqual(Profile.ownsBait(profile, 1), true, "owns bait 1")
		expectEqual(Profile.ownsBait(profile, 2), false, "does not own bait 2")
		expectEqual(Profile.ownsBait(profile, "1"), false, "ownsBait with a string")
		local bait = Profile.baitInfo(profile)
		expectEqual(bait.index, 1, "bait index")
		expectEqual(bait.id, T.baits[1].id, "bait id")
		expectEqual(bait.name, T.baits[1].name, "bait name")
		expectEqual(bait.luck, 1, "bait luck")
		expectEqual(profile.pearl, bait.luck, "pearl is the bait's luck")
		local nextBait = Profile.nextBait(profile)
		expectEqual(nextBait.index, 2, "next bait index")
		expectEqual(nextBait.price, T.baits[2].price, "next bait price")
		expectEqual(Profile.cycleBait(profile), 1, "nothing to cycle to")
		local station = Profile.stationInfo(profile)
		expectEqual(station.level, 1, "station level")
		expectEqual(station.name, LEVELS[1].pull, "station name")
		expectEqual(station.xp, LEVELS[1].xp, "station xp")
		expectEqual(station.tier, 1, "station tier (old name)")
		expectEqual(station.gain, LEVELS[1].xp, "station gain (old name)")
		expectEqual(Profile.trainGain(profile), LEVELS[1].xp, "train gain")
		local nextStation = Profile.nextStation(profile)
		expectEqual(nextStation.level, 2, "next station level")
		expectEqual(nextStation.name, LEVELS[2].pull, "next station name")
		expectEqual(nextStation.price, LEVELS[2].price, "next station price")
		expectEqual(nextStation.xp, LEVELS[2].xp, "next station xp")
		expectEqual(nextStation.tier, 2, "next station tier (old name)")
		expectEqual(nextStation.gain, LEVELS[2].xp, "next station gain (old name)")
		-- a broken stored level falls back to the first station
		profile.stationLevel = 99
		expectEqual(Profile.stationInfo(profile).level, 1, "invalid level falls back")
		expectEqual(Profile.trainGain(profile), LEVELS[1].xp, "train gain with an invalid level")
	end)

	test("buyBait pays the price once, equips the bait and its luck feeds the catch", function()
		local price = T.baits[2].price
		local luck = T.baits[2].luck
		local profile = shopper(price + 7)
		local ok, reason, info = Profile.buyBait(profile, 0, 2)
		expect(ok, "buy refused: " .. tostring(reason))
		expectEqual(info.index, 2, "info.index")
		expectEqual(info.id, T.baits[2].id, "info.id")
		expectEqual(info.name, T.baits[2].name, "info.name")
		expectEqual(info.price, price, "info.price")
		expectEqual(info.luck, luck, "info.luck")
		expectEqual(profile.coins, 7, "coins left")
		expectEqual(Profile.ownsBait(profile, 2), true, "owned")
		expectEqual(profile.bait, 2, "bought bait is equipped")
		expectEqual(profile.pearl, luck, "pearl follows the bait")
		expectNear(CatchMath.effectiveLuck(profile.pearl, 1.5, 1, 1.25), luck * 1.875, 1e-9, "luck with the bait")
		expectEqual(Profile.nextBait(profile).index, 3, "next bait")
		-- one time only
		ok, reason = Profile.buyBait(profile, 0, 2)
		expectEqual(ok, false, "second purchase")
		expectEqual(reason, "AlreadyOwned", "second purchase reason")
		ok, reason = Profile.buyBait(profile, 0, 1)
		expectEqual(ok, false, "buying the free bait")
		expectEqual(reason, "AlreadyOwned", "free bait reason")
		expectEqual(profile.coins, 7, "nothing more was spent")
	end)

	test("buyBait without enough coins changes nothing; coins are accrued before spending", function()
		local price = T.baits[2].price
		local profile = shopper(price - 1) -- earning 1 coin/s
		local ok, reason = Profile.buyBait(profile, 0, 2)
		expectEqual(ok, false, "one coin short")
		expectEqual(reason, "NotEnoughCoins", "reason")
		expectEqual(profile.coins, price - 1, "coins unchanged")
		expectEqual(Profile.ownsBait(profile, 2), false, "not owned")
		expectEqual(profile.bait, 1, "bait unchanged")
		expectEqual(profile.pearl, 1, "pearl unchanged")
		ok, reason = Profile.buyBait(profile, 0.5, 2)
		expectEqual(ok, false, "half a coin short")
		expectEqual(reason, "NotEnoughCoins", "reason at 0.5 s")
		expectNear(Profile.coinsAt(profile, 0.5), price - 0.5, 1e-9, "the balance is untouched by a refusal")
		-- the coin earned by t = 1 is banked first, so the purchase goes through with exactly enough
		ok, reason = Profile.buyBait(profile, 1, 2)
		expect(ok, "buy refused at t = 1: " .. tostring(reason))
		expectEqual(profile.coins, 0, "exactly enough")
		expect(profile.coins >= 0 and profile.carry >= 0, "never negative")
		expectNear(Profile.coinsAt(profile, 1), 0, 1e-9, "float balance")
		expectNear(Profile.coinsAt(profile, 3), 2, 1e-9, "earning carries on")
	end)

	test("buyBait is strictly in order and validates its arguments", function()
		local profile = shopper(1e9)
		local ok, reason = Profile.buyBait(profile, 0, 3)
		expectEqual(ok, false, "skipping a bait")
		expectEqual(reason, "NotNext", "skip reason")
		ok, reason = Profile.buyBait(profile, 0, #T.baits)
		expectEqual(ok, false, "jumping to the best bait")
		expectEqual(reason, "NotNext", "jump reason")
		for label, bad in pairs({ zero = 0, past = #T.baits + 1, fraction = 2.5, text = "2", nan = 0 / 0, inf = math.huge, negative = -1 }) do
			ok, reason = Profile.buyBait(profile, 0, bad)
			expectEqual(ok, false, "index " .. label)
			expectEqual(reason, "BadIndex", "index " .. label .. " reason")
		end
		ok, reason = Profile.buyBait(profile, 0, nil)
		expectEqual(reason, "BadIndex", "nil index reason")
		ok, reason = Profile.buyBait(profile, 0 / 0, 2)
		expectEqual(ok, false, "NaN clock")
		expectEqual(reason, "BadTime", "NaN clock reason")
		expectEqual(Profile.buyBait(profile, math.huge, 2), false, "infinite clock")
		expectEqual(profile.coins, 1e9, "nothing spent")
		expectEqual(Profile.ownsBait(profile, 2), false, "nothing bought")
		-- in order, all the way
		local spent = 0
		for i = 2, #T.baits do
			ok, reason = Profile.buyBait(profile, 0, i)
			expect(ok, "bait " .. i .. " refused: " .. tostring(reason))
			spent = spent + T.baits[i].price
			expectEqual(profile.bait, i, "equipped " .. i)
			expectEqual(profile.pearl, T.baits[i].luck, "pearl " .. i)
		end
		expectEqual(profile.coins, 1e9 - spent, "total spent")
		expectEqual(Profile.nextBait(profile), nil, "nothing left to buy")
	end)

	test("equipBait works for owned baits only and costs nothing", function()
		local profile = shopper(1e9)
		local ok, reason, info = Profile.equipBait(profile, 2)
		expectEqual(ok, false, "not owned yet")
		expectEqual(reason, "NotOwned", "not owned reason")
		expectEqual(profile.bait, 1, "bait unchanged")
		expect(Profile.buyBait(profile, 0, 2), "buy 2")
		expect(Profile.buyBait(profile, 0, 3), "buy 3")
		local coins = profile.coins
		expectEqual(profile.bait, 3, "newest bait equipped")
		expectEqual(Profile.cycleBait(profile), 1, "cycle wraps to the first")
		ok, reason, info = Profile.equipBait(profile, 1)
		expect(ok, "equip 1 refused: " .. tostring(reason))
		expectEqual(info.index, 1, "info.index")
		expectEqual(info.id, T.baits[1].id, "info.id")
		expectEqual(info.luck, T.baits[1].luck, "info.luck")
		expectEqual(profile.bait, 1, "bait 1 equipped")
		expectEqual(profile.pearl, T.baits[1].luck, "pearl back to 1x")
		expectEqual(Profile.cycleBait(profile), 2, "cycle to 2")
		expect(Profile.equipBait(profile, 3), "equip 3")
		expect(Profile.equipBait(profile, 3), "equipping the equipped bait is fine")
		expectEqual(profile.pearl, T.baits[3].luck, "pearl of bait 3")
		expectEqual(Profile.ownsBait(profile, 1), true, "still owns bait 1")
		ok, reason = Profile.equipBait(profile, 4)
		expectEqual(ok, false, "bait 4 is not owned")
		expectEqual(reason, "NotOwned", "bait 4 reason")
		for label, bad in pairs({ zero = 0, past = 99, fraction = 1.5, text = "1", nan = 0 / 0 }) do
			ok, reason = Profile.equipBait(profile, bad)
			expectEqual(ok, false, "index " .. label)
			expectEqual(reason, "BadIndex", "index " .. label .. " reason")
		end
		expectEqual(Profile.equipBait(profile, nil), false, "nil index")
		expectEqual(profile.bait, 3, "bait unchanged by refusals")
		expectEqual(profile.coins, coins, "equipping is free")
	end)

	test("buyStation buys the next level only, needs the cash and accrues first", function()
		local price = LEVELS[2].price
		local profile = shopper(price - 1) -- earning 1 coin/s
		local ok, reason, info = Profile.buyStation(profile, 0)
		expectEqual(ok, false, "one coin short")
		expectEqual(reason, "NotEnoughCoins", "reason")
		expectEqual(profile.stationLevel, 1, "level unchanged")
		expectEqual(profile.coins, price - 1, "coins unchanged")
		expectEqual(Profile.buyStation(profile, 0 / 0), false, "NaN clock")
		ok, reason, info = Profile.buyStation(profile, 1) -- the coin earned meanwhile is banked first
		expect(ok, "buy refused at t = 1: " .. tostring(reason))
		expectEqual(info.level, 2, "info.level")
		expectEqual(info.name, LEVELS[2].pull, "info.name")
		expectEqual(info.price, price, "info.price")
		expectEqual(info.xp, LEVELS[2].xp, "info.xp")
		expectEqual(info.tier, 2, "info.tier (old name)")
		expectEqual(info.gain, LEVELS[2].xp, "info.gain (old name)")
		expectEqual(profile.coins, 0, "exactly enough")
		expectEqual(profile.stationLevel, 2, "level 2")
		expectEqual(Profile.stationInfo(profile).name, LEVELS[2].pull, "station in use")
		expectEqual(Profile.trainGain(profile), LEVELS[2].xp, "train gain")
		expectEqual(Profile.nextStation(profile).level, 3, "next station")
		expectEqual(profile.strength, 0, "buying a station gives no Strength")
		expectEqual(Profile.slamLevel(profile.strength), 1, "and does not change the slam bar")
		-- all the way to the top, one level at a time (the old name buyRig does the same thing)
		expect(Profile.setCoins(profile, 1, 1e12), "top up")
		local spent = 0
		for level = 3, #LEVELS do
			if level % 2 == 0 then
				ok, reason, info = Profile.buyRig(profile, 1)
			else
				ok, reason, info = Profile.buyStation(profile, 1)
			end
			expect(ok, "level " .. level .. " refused: " .. tostring(reason))
			expectEqual(info.level, level, "bought level")
			expectEqual(profile.stationLevel, level, "owned level")
			spent = spent + LEVELS[level].price
		end
		expectEqual(profile.coins, 1e12 - spent, "total spent")
		expectEqual(Profile.nextStation(profile), nil, "no station above the top")
		ok, reason = Profile.buyStation(profile, 1)
		expectEqual(ok, false, "past the top")
		expectEqual(reason, "MaxTier", "past the top reason")
		expectEqual(profile.coins, 1e12 - spent, "nothing more was spent")
		expectEqual(Profile.trainGain(profile), LEVELS[#LEVELS].xp, "top xp")
	end)

	test("training gives the owned station's xp per accepted rep", function()
		local profile = shopper(1e12)
		local xp1, xp2, xp5 = LEVELS[1].xp, LEVELS[2].xp, LEVELS[5].xp
		local ok, reason, gain = Profile.train(profile, 10)
		expect(ok, "rep refused: " .. tostring(reason))
		expectEqual(gain, xp1, "first station xp")
		expectEqual(profile.strength, xp1, "strength after a first station rep")
		expect(Profile.buyStation(profile, 10), "buy station 2")
		ok, reason, gain = Profile.train(profile, 12)
		expect(ok, "station 2 rep refused: " .. tostring(reason))
		expectEqual(gain, xp2, "station 2 xp")
		expectEqual(profile.strength, xp1 + xp2, "strength after a station 2 rep")
		ok, reason = Profile.train(profile, 12.5)
		expectEqual(ok, false, "too fast")
		expectEqual(reason, "TooFast", "too fast reason")
		expectEqual(profile.strength, xp1 + xp2, "a refused rep gives nothing")
		for _ = 3, 5 do
			expect(Profile.buyStation(profile, 12.5), "buy up to station 5")
		end
		ok, reason, gain = Profile.train(profile, 14)
		expect(ok, "station 5 rep refused: " .. tostring(reason))
		expectEqual(gain, xp5, "station 5 xp")
		expectEqual(profile.strength, xp1 + xp2 + xp5, "strength after a station 5 rep")
		expectEqual(CatchMath.depthForStrength(profile.strength), 2 * (xp1 + xp2 + xp5), "depth follows Strength")
		expectEqual(CatchMath.depthForStrength(profile.strength + 1e6), 2 * (profile.strength + 1e6), "depth is not capped")
	end)

	test("setStation and setCoins (Studio preview) clamp their values", function()
		local profile = profileWith({ KOI }) -- 1 coin/s
		expect(Profile.setStation(profile, 7), "station 7")
		expectEqual(profile.stationLevel, 7, "level 7")
		expect(Profile.setStation(profile, 99), "station 99")
		expectEqual(profile.stationLevel, 15, "clamped high")
		expect(Profile.setStation(profile, -3), "station -3")
		expectEqual(profile.stationLevel, 1, "clamped low")
		expect(Profile.setStation(profile, 3.6), "station 3.6")
		expectEqual(profile.stationLevel, 4, "rounded")
		expectEqual(Profile.setStation(profile, 0 / 0), false, "NaN station")
		expectEqual(Profile.setStation(profile, "3"), false, "string station")
		expectEqual(profile.stationLevel, 4, "unchanged by refusals")

		Profile.accrue(profile, 0.5)
		expect(Profile.setCoins(profile, 2, 123.9), "set 123.9")
		expectEqual(profile.coins, 123, "whole coins")
		expectEqual(profile.carry, 0, "carry dropped")
		expectNear(Profile.coinsAt(profile, 2), 123, 1e-9, "balance at the set time")
		expectNear(Profile.coinsAt(profile, 3), 124, 1e-9, "earning carries on from there")
		expect(Profile.setCoins(profile, 2, -5), "set negative")
		expectEqual(profile.coins, 0, "clamped low")
		expect(Profile.setCoins(profile, 2, 1e15), "set huge")
		expectEqual(profile.coins, 1e12, "clamped high")
		expectEqual(Profile.MAX_COINS, 1e12, "MAX_COINS")
		expect(Profile.MAX_COINS >= LEVELS[#LEVELS].price, "the preview clamp can buy the top station")
		expectEqual(Profile.setCoins(profile, 2, 0 / 0), false, "NaN")
		expectEqual(Profile.setCoins(profile, 2, math.huge), false, "infinite")
		expectEqual(Profile.setCoins(profile, 2, "9"), false, "string")
		expectEqual(Profile.setCoins(profile, 2, nil), false, "nil")
		expectEqual(Profile.setCoins(profile, 0 / 0, 9), false, "NaN clock")
		expectEqual(profile.coins, 1e12, "unchanged by refusals")
	end)

	test("snapshot carries bait, baitsOwned, nextBait, station, nextStation, the rig aliases and capacity", function()
		local profile = shopper(1e12)
		local fresh = Profile.snapshot(profile, 0)
		expectEqual(fresh.capacity, T.slots, "capacity")
		expectEqual(fresh.bait.index, 1, "bait.index")
		expectEqual(fresh.bait.id, T.baits[1].id, "bait.id")
		expectEqual(fresh.bait.name, T.baits[1].name, "bait.name")
		expectEqual(fresh.bait.luck, 1, "bait.luck")
		expectEqual(fresh.pearl, fresh.bait.luck, "pearl = bait luck")
		expectEqual(#fresh.baitsOwned, 1, "one bait owned")
		expectEqual(fresh.baitsOwned[1], true, "baitsOwned[1]")
		expectEqual(fresh.baitsOwned[2], nil, "baitsOwned[2]")
		expectEqual(fresh.nextBait.index, 2, "nextBait.index")
		expectEqual(fresh.nextBait.name, T.baits[2].name, "nextBait.name")
		expectEqual(fresh.nextBait.price, T.baits[2].price, "nextBait.price")
		expectEqual(fresh.nextBait.luck, T.baits[2].luck, "nextBait.luck")
		expectEqual(fresh.station.level, 1, "station.level")
		expectEqual(fresh.station.name, LEVELS[1].pull, "station.name")
		expectEqual(fresh.station.xp, LEVELS[1].xp, "station.xp")
		expectEqual(fresh.rig.tier, 1, "rig.tier")
		expectEqual(fresh.rig.name, LEVELS[1].pull, "rig.name")
		expectEqual(fresh.rig.gain, LEVELS[1].xp, "rig.gain")
		expectEqual(fresh.nextRig.tier, 2, "nextRig.tier")
		expectEqual(fresh.nextRig.name, LEVELS[2].pull, "nextRig.name")
		expectEqual(fresh.nextRig.price, LEVELS[2].price, "nextRig.price")
		expectEqual(fresh.nextRig.gain, LEVELS[2].xp, "nextRig.gain")
		expectEqual(fresh.repsToGate, math.ceil(LEVELS[2].at / LEVELS[1].xp), "repsToGate with the first station")

		expect(Profile.buyBait(profile, 0, 2), "buy bait 2")
		expect(Profile.buyBait(profile, 0, 3), "buy bait 3")
		expect(Profile.equipBait(profile, 2), "equip bait 2")
		expect(Profile.buyStation(profile, 0), "buy station 2")
		local coins = profile.coins
		local snap = Profile.snapshot(profile, 0)
		expectEqual(snap.bait.index, 2, "equipped bait")
		expectEqual(snap.bait.id, T.baits[2].id, "equipped bait id")
		expectEqual(snap.pearl, T.baits[2].luck, "pearl = equipped bait's luck")
		expectEqual(#snap.baitsOwned, 3, "three baits owned")
		expectEqual(snap.baitsOwned[3], true, "baitsOwned[3]")
		expectEqual(snap.nextBait.index, 4, "next bait")
		expectEqual(snap.station.level, 2, "station level 2")
		expectEqual(snap.station.xp, LEVELS[2].xp, "station xp")
		expectEqual(snap.rig.tier, 2, "rig tier 2")
		expectEqual(snap.rig.gain, LEVELS[2].xp, "rig gain")
		expectEqual(snap.nextStation.level, 3, "next station")
		expectEqual(snap.nextRig.tier, 3, "next rig")
		expectEqual(snap.repsToGate, math.ceil(LEVELS[2].at / LEVELS[2].xp), "repsToGate with the second station")
		expectNear(snap.coins, coins, 1e-9, "coins")
		expect(snap.baitsOwned ~= profile.baits, "baitsOwned is a copy")
		expectEqual(profile.coins, coins, "snapshot did not change the coins")
		expectEqual(profile.bait, 2, "snapshot did not change the bait")

		for i = 4, #T.baits do
			expect(Profile.buyBait(profile, 0, i), "buy bait " .. i)
		end
		for level = 3, #LEVELS do
			expect(Profile.buyStation(profile, 0), "buy station " .. level)
		end
		local top = Profile.snapshot(profile, 0)
		expectEqual(top.nextBait, nil, "no next bait")
		expectEqual(top.nextStation, nil, "no next station")
		expectEqual(top.nextRig, nil, "no next rig")
		expectEqual(#top.baitsOwned, #T.baits, "all baits owned")
		expectEqual(top.bait.index, #T.baits, "best bait equipped")
		expectEqual(top.station.level, #LEVELS, "top station")
		expectEqual(top.station.name, LEVELS[#LEVELS].pull, "top station name")
		expectEqual(top.rig.tier, #LEVELS, "top rig")
		expectEqual(top.repsToGate, 1, "one rep on the top station reaches level 2")
	end)

	local summary = TAG .. passed .. " passed, " .. failed .. " failed"
	if failed > 0 then
		warn(summary)
	else
		print(summary)
	end
	return passed, failed
end

return run
