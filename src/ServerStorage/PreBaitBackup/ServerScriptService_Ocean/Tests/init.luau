--!nonstrict
-- LIFT THE OCEAN! / self-tests for CatchMath, the Catalog data in Config, Profile and (phase 5)
-- LuckyOdds, Store and LuckyShopServer.
-- Usage: local run = require(script.Parent.Tests); local passed, failed = run()
-- Prints one line per test and a summary line "[OceanTests] N passed, M failed".
-- No Instances, no randomness: every roll uses a supplied U and every clock value is a literal.
-- The phase 5 tests use their own in-memory stores, stand-in players and a stand-in policy
-- service: they never touch the real data store, the real players or any purchase.

local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Catalog = require(Ocean:WaitForChild("Catalog"))
local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local LuckyOdds = require(Ocean:WaitForChild("LuckyOdds"))
local Cash = require(Ocean:WaitForChild("Cash")) -- the exact cash adapter (BigCash, Income, Strength beside it)
local BigCash = Cash.BigCash
local Profile = require(script.Parent.Profile)
local Store = require(script.Parent.Store)
local LuckyProducts = require(script.Parent.LuckyProducts)
local LuckyShopServer = require(script.Parent.LuckyShopServer)
local LiftService = require(script.Parent.LiftService) -- only LiftService.newAdapter is used here
local GymSession = require(script.Parent.GymSession) -- the owner's Gym-Fix kit: the real session
local HttpService = game:GetService("HttpService")

local T = Config.tuning
local LEVELS = Config.levels
local ZONES = T.zones
local Strength = Cash.Strength -- the kit's gym maths (the one copy in ReplicatedStorage.Ocean)
local BARS = Strength.bars -- the 15 pull-up bars: { id, name, price, strength, xp }

-- the first zone's six creatures in rarity order: $1, $2, $5, $12, $25 and $100 per second
-- (Standard, Natural; every rate, balance, price and payout is a canonical digit string)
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
-- Returns the profile and its total rate (a digit string).
local function fullProfile()
	local speciesIds = { KOI, FOX }
	local rate = 1 + 2
	for _ = 3, T.slots do
		table.insert(speciesIds, PUFF)
		rate = rate + 5
	end
	return profileWith(speciesIds), BigCash.fromSafeInteger(rate)
end

-- a small whole number as a cash string (test data only: the game never converts a balance)
local function cash(n)
	return BigCash.fromSafeInteger(n)
end

-- 1 followed by `zeros` zeros: "1Dc" = ten(33), "1Ud" = ten(36), "1Dd" = ten(39)
local function ten(zeros)
	return "1" .. string.rep("0", zeros)
end

-- The kit's gym session on a profile (the real Profile.gymView), with test tokens "Q1", "Q2", ...
local function gymOn(profile)
	local serial = 0
	return GymSession.new(Profile.gymView(profile), function()
		serial = serial + 1
		return "Q" .. serial
	end)
end

-- `count` complete reps on the profile's OWN bar through the kit's session: a hold from 0 s, one
-- rep every 1.5 s of the supplied clock. `mult` = 1 | 2 (default: what the profile's passes give).
-- Returns the last state.
local function train(profile, count, mult)
	mult = mult or Profile.workout(profile)
	local gym = gymOn(profile)
	gym:step(0, "Start", nil, true, mult)
	local state = nil
	for i = 1, count do
		local event
		state, event = gym:step(1.5 * i, "Tick", nil, true, mult)
		expectEqual(event, "Rep", "rep " .. i .. " completes")
	end
	return state
end

-- a profile earning $1/s (one tier 1 creature docked at time 0) with `coins` in the bank
-- (`coins`: a whole number or a digit string)
local function shopper(coins)
	local profile = profileWith({ KOI })
	expect(Profile.setCoins(profile, 0, coins), "setup coins")
	return profile
end

----------------------------------------------------------------------------------------
-- phase 5 helpers
----------------------------------------------------------------------------------------
local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
local PENDING = Enum.ProductPurchaseDecision.NotProcessedYet

-- the JSON round trip every profile makes through the real data store
local JSON = {
	encode = function(value)
		return HttpService:JSONEncode(value)
	end,
	decode = function(text)
		return HttpService:JSONDecode(text)
	end,
}

local function quiet() end

-- A store on an in-memory backend with the game's profile hooks. Its warnings are collected, not
-- printed. options = { backend, sessionOnly, jobId, isStudio, time }
-- Returns store, backend, warnings.
local function testStore(options)
	options = options or {}
	local warnings = {}
	local backend = options.backend
	if backend == nil and not options.sessionOnly then
		backend = Store.memoryBackend(JSON)
	end
	local store = Store.new({
		backend = backend,
		jobId = options.jobId or "job-A",
		isStudio = options.isStudio == true,
		create = function()
			return Profile.new(0)
		end,
		restore = function(data)
			return Profile.restore(data, 0)
		end,
		migrations = Profile.migrations, -- as the game does (LiftService.storeOptions)
		reconcile = Profile.reconcile,
		time = options.time,
		wait = quiet,
		loadAttempts = 2,
		warn = function(text)
			table.insert(warnings, text)
		end,
	})
	return store, backend, warnings
end

-- The Lucky Shop kit's test world (Server/Tests/Mocks.luau + Spec.luau), on the game's real parts:
-- one player (UserId 41), a switchable policy service, a Store on a memory backend, the game's
-- real adapter (LiftService.newAdapter) and a LuckyShopServer with the test product ids 1..6.
--   world.mode     "allow" | "block" | "empty" | "error" | "depart"   (the policy answer)
--   world.current  the player object the Players service finds (nil = not in the server)
--   world.U        the uniform number every catch roll draws (default: just under 1 = the rarest)
--   world.receipt(productId, purchaseId) -> decision, record
--   world.approve(serial)  the server approved a boosted attempt and Release is committing it
--   world.settle()         the catch was docked / released, the attempt is over
local function kitWorld(options)
	options = options or {}
	local world = { mode = "allow", U = 1 - 1e-9 }
	local player = { UserId = 41, Name = "Tester", Parent = true }
	world.player = player
	world.current = player

	local players = {}
	function players:GetPlayerByUserId(userId)
		if userId == player.UserId then
			return world.current
		end
		return nil
	end
	local policy = {}
	function policy:GetPolicyInfoForPlayerAsync(_)
		if world.mode == "error" then
			error("policy down", 0)
		end
		if world.mode == "empty" then
			return {}
		end
		if world.mode == "depart" then
			world.current = nil
		end
		return { ArePaidRandomItemsRestricted = world.mode == "block" }
	end

	world.store, world.backend, world.warnings = testStore({ isStudio = options.isStudio })
	world.profile = world.store.load(41)
	world.session = { player = player, state = "Idle", boost = nil }
	world.adapter = LiftService.newAdapter(world.store.atomic, function(userId)
		if userId == 41 then
			return world.session
		end
		return nil
	end)
	world.products = {
		pearl_1 = { id = 1, targetRobux = 50, kind = "pearl", count = 1 },
		pearl_3 = { id = 2, targetRobux = 150, kind = "pearl", count = 3 },
		pearl_10 = { id = 3, targetRobux = 500, kind = "pearl", count = 10 },
		slam_1 = { id = 4, targetRobux = 9, kind = "slam", count = 1 },
		slam_3 = { id = 5, targetRobux = 25, kind = "slam", count = 3 },
		slam_10 = { id = 6, targetRobux = 50, kind = "slam", count = 10 },
	}
	local shop = LuckyShopServer.new(world.adapter, world.products)
	shop.players = players
	shop.policy = policy
	shop.rng = {
		NextInteger = function(_, _, max)
			return max -- the last ticket: the rarest outcome
		end,
		NextNumber = function()
			return world.U
		end,
	}
	world.shop = shop
	world.players = players
	world.policy = policy

	function world.receipt(productId, purchaseId)
		return shop:Receipt({ PlayerId = 41, ProductId = productId, PurchaseId = purchaseId })
	end
	function world.approve(serial)
		world.session.state = "Charging"
		world.session.boost = { serial = serial, committing = true }
	end
	function world.settle()
		world.session.state = "Idle"
		world.session.boost = nil
		Profile.settlePending(world.profile, 0)
	end
	function world.charges()
		return world.profile.LuckyShop.charges
	end
	return world
end

local function run()
	local passed, failed = 0, 0

	-- Every test runs with the Cosmic rank test ON (the shipped default), whatever the Studio
	-- attribute says; `toggles` = { cosmic = false } switches it off for that test. The override
	-- is put back afterwards. (There is no chain toggle any more.)
	local function test(name, body, toggles)
		local savedCosmic = Config.cashOverride.cosmic
		Config.cashOverride.cosmic = not (toggles and toggles.cosmic == false)
		local ok, err = pcall(body)
		Config.cashOverride.cosmic = savedCosmic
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
		expectNear(CatchMath.revealTime(1, false), 7.26, 1e-9, "Common reveal")
		expectNear(CatchMath.revealTime(4, false), 9.66, 1e-9, "Epic reveal")
		expectNear(CatchMath.revealTime(6, false), 11.06, 1e-9, "Secret reveal")
		expectNear(CatchMath.revealTime(6, true), 2.0, 1e-9, "Quick Lift")
		expectEqual(CatchMath.oneIn(0.02), 50, "1 in 50")
		expectEqual(CatchMath.oneIn(0.00001), 100000, "1 in 100000")
		expectEqual(CatchMath.oneIn(1), 1, "1 in 1")
		expectEqual(CatchMath.releasePayout("4"), "80", "release $4/s")
		expectEqual(CatchMath.releasePayout("5" .. string.rep("0", 36)), "1" .. string.rep("0", 38), "release $5Ud/s pays $100Ud, exactly")
		expectEqual(CatchMath.releasePayout("0"), "0", "release of nothing")
		expectEqual(CatchMath.releasePayout(4), "0", "a number is not a rate")
		expectEqual(CatchMath.releasePayout("4.5"), "0", "not a canonical amount")
		expectEqual(T.releaseSeconds, 20, "release pays 20 seconds")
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

	test("tuning: Strength starts at 0, lifts give none, a rep takes 1.5 s on the server's clock, the old tables are gone", function()
		expectEqual(T.startStrength, 0, "startStrength")
		expectEqual(T.strengthPerLift, 0, "strengthPerLift")
		expectEqual(T.training.interval, 1.5, "training interval (the client animation reads it)")
		expectEqual(T.training.interval, Strength.repSeconds, "= the kit's rep time")
		expectEqual(T.training.accept, nil, "no client-timed accept window any more")
		expectEqual(T.training.gain, BARS[1].strength, "training.gain is the free bar's Strength per rep")
		expectEqual(T.training.name, BARS[1].name, "training.name is the free bar")
		expectEqual(T.cash.chainTest, nil, "no chain toggle")
		expectEqual(Config.chainTest, nil, "no Config.chainTest")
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
	test("Profile.new starts at Strength 0, $0, 1x pearl, the free bar at level 1, no chain, Cosmic rank 0, every aquarium slot empty", function()
		local profile = Profile.new(100)
		expectEqual(profile.schema, 3, "schema")
		expectEqual(Profile.SCHEMA, 3, "Profile.SCHEMA")
		expectEqual(profile.strength, 0, "strength")
		expectEqual(profile.coins, "0", "coins: a digit string")
		expectEqual(profile.milli, 0, "milli")
		expectEqual(profile.carry, nil, "no float carry any more")
		expectEqual(T.startCoins, "0", "startCoins is a digit string")
		expectEqual(profile.pearl, 1, "pearl")
		expectEqual(profile.stationLevel, nil, "no legacy station level")
		expectEqual(profile.chainIndex, nil, "no chain: reach is never sold")
		expectEqual(profile.paid.chain, nil, "no chain payments")
		expectEqual(profile.gym.barId, 1, "the free pull-up bar")
		expectEqual(profile.gym.level, 1, "training level 1")
		expectEqual(profile.gym.xp, 0, "XP 0")
		expectEqual((Profile.reach(profile)), 10, "reach: the 10 m floor at Strength 0")
		expectEqual(profile.cosmicStage, 0, "no Cosmic rank")
		expectEqual(profile.bestLanded, 0, "no landing yet")
		expectEqual(profile.zoneChoice, nil, "zone choice")
		expectEqual(T.slots, 8, "aquarium capacity")
		expectEqual(#profile.slots, T.slots, "slot count")
		for i = 1, T.slots do
			expectEqual(profile.slots[i], false, "slot " .. i .. " empty")
		end
		expectEqual(Profile.totalRate(profile), "0", "rate")
		expectEqual(Profile.firstEmptySlot(profile), 1, "first empty slot")
		expectEqual(Profile.lowestUnpinned(profile), nil, "lowest unpinned")
		expectEqual(profile.firstDockDone, false, "firstDockDone")
		Profile.accrue(profile, 500)
		local coins, milli = Profile.coinsAt(profile, 900)
		expectEqual(coins, "0", "no rate, no cash")
		expectEqual(milli, 0, "no rate, no remainder")
	end)

	test("income settles in whole milliseconds and keeps the remainder in thousandths (rate 1, 0.4 s x 3 = $1.200)", function()
		local profile = profileWith({ KOI })
		Profile.accrue(profile, 0.4)
		expectEqual(profile.coins, "0", "whole dollars after 0.4 s")
		expectEqual(profile.milli, 400, "thousandths after 0.4 s")
		Profile.accrue(profile, 0.8)
		expectEqual(profile.coins, "0", "whole dollars after 0.8 s")
		expectEqual(profile.milli, 800, "thousandths after 0.8 s")
		Profile.accrue(profile, 1.2)
		expectEqual(profile.coins, "1", "whole dollars after 1.2 s")
		expectEqual(profile.milli, 200, "the remainder is kept")
		local coins, milli = Profile.walletAt(profile, 1.2)
		expectEqual(coins, "1", "walletAt now")
		expectEqual(milli, 200, "walletAt now: remainder")
		coins, milli = Profile.coinsAt(profile, 2.2)
		expectEqual(coins, "2", "walletAt extrapolates")
		expectEqual(milli, 200, "walletAt extrapolates the remainder")
		expectEqual(profile.coins, "1", "walletAt does not mutate")
		expectEqual(profile.milli, 200, "walletAt does not mutate the remainder")
		-- time never runs backwards and bad clocks are refused
		Profile.accrue(profile, 0.5)
		coins, milli = Profile.walletAt(profile, 1.2)
		expectEqual(coins, "1", "older clock ignored")
		expectEqual(milli, 200, "older clock ignored: remainder")
		local ok, reason = Profile.accrue(profile, 0 / 0)
		expectEqual(ok, false, "NaN clock refused")
		expectEqual(reason, "BadTime", "NaN clock reason")
		-- many tiny steps earn exactly what one step earns: no millisecond is lost or invented
		local steps = profileWith({ KOI, FOX }) -- $3/s
		for i = 1, 1024 do
			Profile.accrue(steps, i / 1024)
		end
		expectEqual(steps.coins, "3", "1024 steps to 1 s at $3/s")
		expectEqual(steps.milli, 0, "1024 steps: no remainder")
		-- a rate that does not divide: $1/s for 1 ms at a time
		local drip = profileWith({ KOI })
		for i = 1, 999 do
			Profile.accrue(drip, i / 1000)
		end
		expectEqual(drip.coins, "0", "999 ms at $1/s is not a dollar yet")
		expect(drip.milli >= 998 and drip.milli <= 999, "999 ms: " .. tostring(drip.milli) .. " thousandths")
		Profile.accrue(drip, 2)
		expectEqual(drip.coins, "2", "2 s at $1/s")
		expectEqual(drip.milli, 0, "2 s: no remainder")
		-- a long absence is settled in the adapter's bounded steps, exactly: 3 days at $3/s
		local long = profileWith({ KOI, FOX })
		Profile.accrue(long, 259200)
		expectEqual(long.coins, "777600", "3 days at $3/s")
		-- the wallet never holds a number
		expectEqual(type(long.coins), "string", "coins is a string")
		expectEqual(BigCash.valid(long.coins), true, "a canonical digit string")
	end)

	test("dock sets the slot record (no frozen rate) and firstDockDone; the rate is recalculated", function()
		local profile = Profile.new(0)
		local ok, reason = Profile.dock(profile, 0, 1, KOI)
		expect(ok, "dock refused: " .. tostring(reason))
		expectEqual(Profile.totalRate(profile), "1", "rate after the tier 1 creature")
		expectEqual(profile.firstDockDone, true, "firstDockDone")
		expectEqual(Profile.firstEmptySlot(profile), 2, "first empty slot")
		local slot = profile.slots[1]
		expectEqual(slot.speciesId, KOI, "speciesId")
		expectEqual(slot.name, FIRST[1].name, "name")
		expectEqual(slot.rate, nil, "no rate is frozen in the slot")
		expectEqual(slot.size, "Standard", "default size")
		expectEqual(slot.mutation, "Natural", "default mutation")
		expectEqual(Profile.slotRate(profile, 1), "1", "slot rate, recalculated")
		expectEqual(Profile.slotRate(profile, 2), "0", "an empty slot earns nothing")
		expectEqual(slot.tier, 1, "tier")
		expectEqual(slot.pinned, false, "pinned")
		expect(Profile.dock(profile, 0, 3, PUFF), "dock slot 3")
		expectEqual(Profile.totalRate(profile), "6", "rate after the tier 3 creature")
		expect(profile.slots[1].uid ~= profile.slots[3].uid, "uids are unique")
		-- a specimen keeps its size and mutation: Large x1.5, Gilded x2 (floor once after multiplying)
		expect(Profile.dock(profile, 0, 4, PUFF, { size = "Large", mutation = "Gilded" }), "dock a Large Gilded")
		expectEqual(profile.slots[4].size, "Large", "size kept")
		expectEqual(profile.slots[4].mutation, "Gilded", "mutation kept")
		expectEqual(Profile.slotRate(profile, 4), "15", "5 x 1.5 x 2")
		expectEqual(Profile.totalRate(profile), "21", "1 + 5 + 15")
		-- an unknown variant falls back to the common one
		expect(Profile.dock(profile, 0, 5, KOI, { size = "Huge", mutation = 7 }), "dock with bad variants")
		expectEqual(profile.slots[5].size, "Standard", "bad size -> Standard")
		expectEqual(profile.slots[5].mutation, "Natural", "bad mutation -> Natural")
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
		expectEqual(Profile.totalRate(profile), "1", "rate unchanged")
		expectEqual(profile.slots[2], false, "slot 2 still empty")
	end)

	test("income is settled at the OLD rate before a dock changes it", function()
		local profile = profileWith({ KOI }) -- $1/s from t = 0
		expect(Profile.dock(profile, 10, 2, PUFF), "dock at t = 10") -- now $6/s
		expectEqual(profile.coins, "10", "10 s at $1/s, not at $6/s")
		Profile.accrue(profile, 12)
		expectEqual(profile.coins, "22", "then 2 s at $6/s")
	end)

	test("swap archives the old creature without cash and reports both rates and the change", function()
		local profile, rate = fullProfile() -- 1 + 2 + 5 + 5 + ...
		expectEqual(Profile.totalRate(profile), rate, "rate of a full aquarium")
		expectEqual(Profile.firstEmptySlot(profile), nil, "aquarium is full")
		expectEqual(Profile.lowestUnpinned(profile), 1, "lowest earner")
		local ok, reason, info = Profile.swap(profile, 0, 1, TURTLE)
		expect(ok, "swap refused: " .. tostring(reason))
		expectEqual(info.oldSpeciesId, KOI, "old species")
		expectEqual(info.oldName, FIRST[1].name, "old name")
		expectEqual(info.oldRate, "1", "the replaced creature's rate")
		expectEqual(info.newRate, "12", "the new creature's rate")
		expectEqual(info.gain, "11", "gain per second")
		expectEqual(info.loss, "0", "no loss")
		expectEqual(profile.coins, "0", "no cash for the archived creature")
		expectEqual(profile.slots[1].speciesId, TURTLE, "new occupant")
		expectEqual(Profile.totalRate(profile), BigCash.add(rate, "11"), "rate after swap")
		expectEqual(Profile.lowestUnpinned(profile), 2, "new lowest earner")
		-- swapping down is allowed and reported as a loss
		ok, reason, info = Profile.swap(profile, 0, 1, KOI)
		expect(ok, "swap down refused: " .. tostring(reason))
		expectEqual(info.gain, "0", "no gain")
		expectEqual(info.loss, "11", "loss per second")
		expectEqual(Profile.totalRate(profile), rate, "back to the first rate")
		-- the lowest earner is found by exact comparison, not by text: a Colossal Celestial Koi ($50/s)
		-- out-earns a $5 Thunderpuff although "50" < "5..." would never be compared as text
		expect(Profile.swap(profile, 0, 1, KOI, { size = "Colossal", mutation = "Celestial" }), "swap in the rare Koi")
		expectEqual(Profile.slotRate(profile, 1), "50", "1 x 5 x 10")
		expectEqual(Profile.lowestUnpinned(profile), 2, "the $2 creature is the lowest now")
	end)

	test("swap settles at the old rate first and refuses an empty slot", function()
		local profile = profileWith({ KOI, FOX }) -- $3/s
		expect(Profile.swap(profile, 10, 1, MARLIN), "swap at t = 10") -- now $27/s
		expectEqual(profile.coins, "30", "10 s at $3/s")
		Profile.accrue(profile, 11)
		expectEqual(profile.coins, "57", "then 1 s at $27/s")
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
		expectEqual(Profile.totalRate(profile), "8", "rate unchanged")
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

	test("release pays 20 x that creature's own rate after settling", function()
		local profile = profileWith({ KOI }) -- $1/s
		local ok, reason, paid = Profile.release(profile, 2.5, PUFF)
		expect(ok, "release refused: " .. tostring(reason))
		expectEqual(paid, "100", "payout for a $5/s catch")
		expectEqual(profile.coins, "102", "2 settled + 100")
		expectEqual(profile.milli, 500, "the half dollar stays in the remainder")
		expectEqual(Profile.totalRate(profile), "1", "rate unchanged")
		local _, _, titan = Profile.release(profile, 2.5, TITAN)
		expectEqual(titan, "2000", "payout for a $100/s catch")
		expectEqual(Profile.release(profile, 2.5, UNKNOWN), false, "unknown species")
		expectEqual(profile.coins, "2102", "nothing paid for an unknown species")
		-- the specimen's own size and mutation count: Giant x2.5, Prismatic x4 on $5 = $50/s
		expectEqual(Profile.releaseValue(profile, PUFF, { size = "Giant", mutation = "Prismatic" }), "1000", "release value of a Giant Prismatic")
		local _, _, rare = Profile.release(profile, 2.5, PUFF, { size = "Giant", mutation = "Prismatic" })
		expectEqual(rare, "1000", "payout of a Giant Prismatic")
		expectEqual(profile.coins, "3102", "paid in full")
		-- the `rich` pass doubles the tank, not a release
		expect(Profile.setPass(profile, 2.5, "rich", true), "own rich")
		expectEqual(Profile.releaseValue(profile, PUFF), "100", "release value is not doubled by the pass")
	end)

	test("the deepest creatures earn and pay exactly ($5Ud /s each, 37 digits)", function()
		local best = Config.creatures[ZONES[#ZONES].id][6]
		local one = "5" .. string.rep("0", 36)
		expectEqual(Cash.rate(best.id), one, "the top creature's rate")
		expectEqual(Cash.short(one), "$5Ud", "its short label")
		local ids = {}
		for i = 1, T.slots do
			ids[i] = best.id
		end
		local profile = profileWith(ids)
		local total = BigCash.mulSmall(one, T.slots)
		expectEqual(Profile.totalRate(profile), total, "rate of a full top aquarium")
		Profile.accrue(profile, 3600.25)
		local expected = (BigCash.divSmall(BigCash.mulSmall(total, 3600250), 1000))
		expectEqual(profile.coins, expected, "an hour and a quarter second, exactly")
		expectEqual(profile.milli, 0, "no fraction left")
		local before = profile.coins
		local ok, _, paid = Profile.release(profile, 3600.25, best.id)
		expect(ok, "release")
		expectEqual(paid, "1" .. string.rep("0", 38), "20 s of $5Ud/s = $100Ud")
		expectEqual(profile.coins, BigCash.add(before, paid), "paid in full")
		local snap = Profile.snapshot(profile, 3601.25)
		expectEqual(snap.coins, BigCash.add(BigCash.add(before, paid), total), "snapshot coins one second later")
		expectEqual(snap.milli, 0, "snapshot milli")
		expectEqual(snap.rate, total, "snapshot rate")
		expectEqual(profile.coins, BigCash.add(before, paid), "the snapshot settled nothing")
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

	test("training is the kit's session: nothing on Start, one rep per 1.5 s of the server's clock, no Profile.train", function()
		expectEqual(Profile.train, nil, "the client-timed Profile.train is gone")
		expectEqual(Profile.TRAIN_ACCEPT, nil, "and its 1.30 s window")
		expectEqual(Strength.repSeconds, 1.5, "the kit's rep time")
		local profile = profileWith({ KOI })
		local gym = gymOn(profile)
		local state = gym:step(10, "Start", nil, true, 1)
		expectEqual(state.active, true, "holding")
		expectEqual(profile.strength, 0, "nothing on button down")
		expectEqual(profile.gym.xp, 0, "no XP on button down")
		expectEqual(gym:step(11.25, "Tick", nil, true, 1), nil, "1.25 s is too early")
		expectEqual(gym:step(11.499, "Tick", nil, true, 1), nil, "1.499 s is too early")
		expectEqual(profile.strength, 0, "strength unchanged")
		local done, event = gym:step(11.5, "Tick", nil, true, 1)
		expectEqual(event, "Rep", "the rep completes at 1.5 s")
		expectEqual(profile.strength, 1, "strength after 1 rep on the free bar")
		expectEqual(done.xp, 10, "10 XP")
		expectEqual(gym:step(11.5, "Tick", nil, true, 1), nil, "the same instant grants nothing more")
		gym:step(13, "Tick", nil, true, 1)
		gym:step(14.5, "Tick", nil, true, 1)
		expectEqual(profile.strength, 3, "strength after 3 reps")
		-- a delayed frame completes ONE rep, never a backlog
		gym:step(100, "Tick", nil, true, 1)
		expectEqual(profile.strength, 4, "one rep, not a backlog")
		-- not allowed at the bar (the adapter's canUse: tutorial gate, distance, busy): the hold
		-- ends and nothing is granted
		local away = gym:step(101.75, "Tick", nil, false, 1)
		expectEqual(away.active, false, "the hold ended")
		expectEqual(profile.strength, 4, "nothing granted")
		expectEqual(gym:step(200, "Tick", nil, true, 1), nil, "and no timer is left behind")
		expect(not pcall(gym.step, gym, 0 / 0, "Tick", nil, true, 1), "a NaN clock is refused")
		expectEqual(profile.strength, 4, "unchanged by a bad clock")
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
		expectEqual(second.xp, nil, "levelAt has no xp: gains belong to the purchased bar")
		expectEqual(second.price, nil, "levelAt has no price")
		-- the kit's Strength module agrees with the Catalog at every slam tier (thresholds, names)
		expectEqual(#Strength.slamArt, #LEVELS, "the kit has 15 slam bars")
		for i, row in ipairs(Strength.slamArt) do
			expectEqual(row.tier, i, "kit tier " .. i)
			expectEqual(row.at, LEVELS[i].at, "kit threshold " .. i)
			expectEqual((string.gsub(row.slam, "\226\128\153", "'")), LEVELS[i].slam, "kit slam bar name " .. i)
			expectEqual(Strength.slam(row.at).tier, i, "kit slam bar at its threshold " .. i)
			if i > 1 then
				expectEqual(Strength.slam(row.at - 1).tier, i - 1, "kit slam bar one short of " .. i)
			end
		end
		-- the old automatic tier lookup is gone from the kit
		expectEqual(Strength.level, nil, "no Strength.level")
		expectEqual(Strength.levels, nil, "no Strength.levels")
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

	test("repsToLevel / repsToStrength count the exact reps on the OWNED bar (no station changes on the way)", function()
		local profile = Profile.new(0)
		expectEqual(Profile.repsToLevel(profile), 25, "0 -> 25 at 1 per rep on the free bar")
		expect(Profile.setPass(profile, 0, "strong", true), "own strong")
		expectEqual(Profile.repsToLevel(profile), 13, "0 -> 25 with the 2x workout, rounded up")
		expect(Profile.setPass(profile, 0, "strong", false), "no pass again")
		expect(Profile.setStrength(profile, 20), "Strength 20")
		expectEqual(Profile.repsToLevel(profile), 5, "20 -> 25")
		expect(Profile.setStrength(profile, 24), "Strength 24")
		expectEqual(Profile.repsToLevel(profile), 1, "24 -> 25")
		expect(Profile.setStrength(profile, 25), "Strength 25")
		expectEqual(Profile.repsToLevel(profile), 60, "25 -> 85 at 1 per rep: the bar did not change by itself")
		expect(Profile.setStation(profile, 2), "own bar 2")
		expectEqual(Profile.repsToLevel(profile), 30, "25 -> 85 at 2 per rep")
		expect(Profile.setStrength(profile, 82), "Strength 82")
		expectEqual(Profile.repsToLevel(profile), 2, "82 -> 85 at 2 per rep rounds up")
		expect(Profile.setStation(profile, 4), "own bar 4")
		expect(Profile.setStrength(profile, 25), "Strength 25 again")
		expectEqual(Profile.repsToLevel(profile), 12, "25 -> 85 at 5 per rep")
		expect(Profile.setStation(profile, 15), "own bar 15")
		expect(Profile.setStrength(profile, 750000), "Strength 750,000")
		expectEqual(Profile.repsToLevel(profile), math.ceil(850000 / 7500), "slam tier 14 -> 15 on the top bar")
		expect(Profile.setStrength(profile, 1599999), "one short of the top slam bar")
		expectEqual(Profile.repsToLevel(profile), 1, "one rep")
		expect(Profile.setStrength(profile, 1600000), "the top slam bar")
		expectEqual(Profile.repsToLevel(profile), nil, "the top slam bar has no next")
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "past the top")
		expectEqual(Profile.repsToLevel(profile), nil, "past the top")
		-- to any Strength
		local walker = Profile.new(0)
		expectEqual(Profile.repsToStrength(walker, 250000), 250000, "the free bar: one rep per Strength, all the way to 500,000 m")
		expectEqual(Profile.repsToStrength(walker, 100), 100, "100 reps to 200 m")
		expect(Profile.setStation(walker, 15), "the top bar")
		expectEqual(Profile.repsToStrength(walker, 250000), 34, "the top bar: 34 reps of 7,500")
		expect(Profile.setStrength(walker, 100), "Strength 100")
		expectEqual(Profile.repsToStrength(walker, 100), 0, "already there")
		expectEqual(Profile.repsToStrength(walker, 50), 0, "past it")
		walker.strength = 0.5
		expectEqual(Profile.repsToStrength(walker, 50), 0, "not a whole Strength")
		-- the old kit's counters are gone with its automatic stations
		expectEqual(Strength.repsToNext, nil, "no Strength.repsToNext")
		expectEqual(Strength.rep, nil, "no Strength.rep")
	end)

	test("a rep that crosses a slam threshold changes the slam bar only; the next rep still uses the OWNED bar; XP overflow carries", function()
		local profile = profileWith({ KOI })
		local state = train(profile, 24)
		expectEqual(profile.strength, 24, "strength after 24 reps")
		expectEqual(state.strengthGain, 1, "1 Strength per rep")
		expectEqual(Profile.slamLevel(profile.strength), 1, "still slam tier 1")
		train(profile, 1)
		expectEqual(profile.strength, 25, "strength after 25 reps")
		expectEqual(Profile.slamLevel(profile.strength), 2, "the 25th rep reaches slam tier 2")
		expectEqual(Profile.stationInfo(profile).level, 1, "the pull-up bar did not follow: no purchase")
		expectEqual(profile.gym.barId, 1, "saved bar unchanged")
		state = train(profile, 1)
		expectEqual(profile.strength, 26, "the 26th rep still gives 1")
		expectEqual(state.barName, "Driftwood Dock", "on Driftwood Dock")
		-- 26 reps x 10 XP = 260: level 1 took 120, level 2 holds 140 of 200
		expectEqual(profile.gym.level, 2, "level 2")
		expectEqual(profile.gym.xp, 140, "140 XP inside level 2")
		expectEqual(state.needed, 200, "level 2 needs 200")
		-- overflow is kept: 115 + 11 = 126 crosses 120 and carries 6 into level 2
		local carry = profileWith({ KOI })
		expect(Profile.setStation(carry, 2), "bar 2")
		carry.gym.xp = 115
		state = train(carry, 1)
		expectEqual(carry.gym.level, 2, "level 2 reached")
		expectEqual(carry.gym.xp, 6, "6 XP carried over")
		expectEqual(carry.strength, 2, "+2 Strength on bar 2")
		-- a single rep can cross several levels on a strong bar at a low level? No: 24 XP never
		-- reaches 120. But the carry loop is exact at any level (Strength.complete):
		local s, level, xp = Strength.complete(10, 123456, Strength.needed(123456) - 1, 15, 2)
		expectEqual(level, 123457, "level 123,457 follows 123,456")
		expectEqual(xp, 47, "48 XP - 1 carried")
		expectEqual(s, 10 + 15000, "Strength of the doubled top bar")
		-- the preview tool owns a bar without touching Strength; a rep there gives that bar's gains
		expect(Profile.setStation(profile, 14), "preview bar 14")
		expectEqual(profile.strength, 26, "Strength untouched by the bar")
		state = train(profile, 1)
		expectEqual(state.strengthGain, 3000, "bar 14: 3,000 Strength per rep")
		expectEqual(state.xpGain, 23, "bar 14: 23 XP per rep")
		expectEqual(profile.strength, 3026, "strength after the big rep")
		expectEqual(profile.gym.xp, 163, "140 + 23")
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

	test("nextZone names the next zone to unlock and the exact reps on the owned bar; Strength alone opens it", function()
		local profile = Profile.new(0)
		local nextZone = Profile.nextZone(profile)
		expectEqual(nextZone.index, 2, "index")
		expectEqual(nextZone.id, ZONES[2].id, "id")
		expectEqual(nextZone.name, ZONES[2].name, "name")
		expectEqual(nextZone.depth, 50, "depth")
		expectEqual(nextZone.strength, 25, "Strength needed")
		expectEqual(nextZone.reps, 25, "reps at 1 per rep on the free bar")
		expect(Profile.setStrength(profile, 24), "Strength 24")
		expectEqual(Profile.nextZone(profile).reps, 1, "one rep short")
		-- strong enough: zone 2 is open at once, with $0 and nothing bought
		expect(Profile.setStrength(profile, 25), "Strength 25")
		expectEqual(profile.coins, "0", "no cash")
		expectEqual(Profile.unlocked(profile), 2, "the Coral Kingdom is open")
		nextZone = Profile.nextZone(profile)
		expectEqual(nextZone.index, 3, "after the Coral Kingdom")
		expectEqual(nextZone.strength, 100, "Strength for 200 m")
		expectEqual(nextZone.reps, 75, "25 -> 100 at 1 per rep")
		expect(Profile.setPass(profile, 0, "strong", true), "own strong")
		expectEqual(Profile.nextZone(profile).reps, 38, "25 -> 100 at 2 per rep, rounded up")
		expect(Profile.setStation(profile, 3), "own bar 3 (preview)")
		expectEqual(Profile.nextZone(profile).reps, 13, "25 -> 100 at 6 per rep, rounded up")
		expect(Profile.setStrength(profile, 250000), "Strength 250,000")
		expectEqual(Profile.nextZone(profile), nil, "nothing beyond the last zone")
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "the preview clamp")
		expectEqual(Profile.nextZone(profile), nil, "nothing beyond the last zone (clamp)")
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
		expectEqual(snap.coins, "2", "coins at serverTime: whole dollars, a digit string")
		expectEqual(snap.milli, 500, "milli at serverTime")
		expectEqual(snap.rate, "1", "rate: a digit string")
		expectEqual(snap.rawDepth, 0, "rawDepth = 2 x Strength")
		-- the client's live balance: Cash.settle(coins, rate, ms since the snapshot, milli)
		local liveCoins, liveMilli = Cash.settle(snap.coins, snap.rate, 1750, snap.milli)
		expectEqual(liveCoins, "4", "live balance 1.75 s later")
		expectEqual(liveMilli, 250, "live remainder 1.75 s later")
		local sameCoins, sameMilli = Profile.walletAt(profile, 4.25)
		expectEqual(sameCoins, liveCoins, "the server agrees")
		expectEqual(sameMilli, liveMilli, "the server agrees on the remainder")
		expectEqual(snap.pearl, 1, "pearl")
		expectEqual(#snap.slots, T.slots, "slots")
		expectEqual(snap.slots[1].speciesId, KOI, "slot 1 species")
		expectEqual(snap.slots[1].name, FIRST[1].name, "slot 1 name")
		expectEqual(snap.slots[1].rate, "1", "slot 1 rate: a digit string")
		expectEqual(snap.slots[1].size, "Standard", "slot 1 size")
		expectEqual(snap.slots[1].mutation, "Natural", "slot 1 mutation")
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
		expectEqual(snap.repsToGate, 25, "repsToGate = reps on the owned bar to the next slam bar")
		expectEqual(snap.gate.name, LEVELS[2].slam, "gate is the next slam bar")
		expectEqual(snap.gate.depth, 50, "gate depth = at x 2")
		expectEqual(snap.gate.level, 2, "gate level")
		expectEqual(snap.gate.at, 25, "gate at")
		-- the purchased bar and the next one to buy
		expectEqual(snap.station.level, 1, "station.level = barId")
		expectEqual(snap.station.tier, 1, "station.tier = barId")
		expectEqual(snap.station.name, BARS[1].name, "station.name")
		expectEqual(snap.station.xp, 10, "station.xp = XP per rep")
		expectEqual(snap.station.gain, 1, "station.gain = Strength per rep")
		expectEqual(snap.nextStation.level, 2, "nextStation.level")
		expectEqual(snap.nextStation.tier, 2, "nextStation.tier")
		expectEqual(snap.nextStation.name, BARS[2].name, "nextStation.name")
		expectEqual(snap.nextStation.price, "100", "nextStation.price: a digit string")
		expectEqual(snap.nextStation.strength, 2, "nextStation.strength")
		expectEqual(snap.nextStation.xp, 11, "nextStation.xp")
		expectEqual(snap.nextStation.at, nil, "nextStation has no Strength threshold")
		expectEqual(snap.nextStation.reps, nil, "nextStation has no reps")
		-- the gym: the shown level has no denominator, the XP meter is xp / needed
		expectEqual(snap.gym.barId, 1, "gym.barId")
		expectEqual(snap.gym.barName, "Driftwood Dock", "gym.barName")
		expectEqual(snap.gym.level, 1, "gym.level")
		expectEqual(snap.gym.xp, 0, "gym.xp")
		expectEqual(snap.gym.needed, 120, "gym.needed")
		expectEqual(snap.gym.strengthGain, 1, "gym.strengthGain")
		expectEqual(snap.gym.xpGain, 10, "gym.xpGain")
		expectEqual(snap.gym.next.id, 2, "gym.next.id")
		expectEqual(snap.gym.next.name, "Coral Cove", "gym.next.name")
		expectEqual(snap.gym.next.price, "100", "gym.next.price")
		expectEqual(snap.gym.next.strength, 2, "gym.next.strength")
		expectEqual(snap.gym.next.xp, 11, "gym.next.xp")
		expectEqual(snap.gym.count, nil, "no level count")
		expectEqual(snap.gym.maxLevel, nil, "no final level")
		-- the slam bar in the kit's words
		expectEqual(snap.slam.tier, 1, "slam.tier")
		expectEqual(snap.slam.name, LEVELS[1].slam, "slam.name")
		expectEqual(snap.slam.at, 0, "slam.at")
		expectEqual(snap.slam.nextAt, 25, "slam.nextAt")
		-- no chain; the Cosmic ranks
		expectEqual(snap.chain, nil, "the chain is gone from the snapshot")
		expectEqual(snap.cosmic.enabled, true, "cosmic.enabled")
		expectEqual(snap.cosmic.stage, 0, "cosmic.stage")
		expectEqual(snap.cosmic.multiplier, 1, "cosmic.multiplier")
		expectEqual(snap.cosmic.bestDepth, 0, "cosmic.bestDepth")
		expectEqual(snap.cosmic.next.stage, 1, "cosmic.next.stage")
		expectEqual(snap.cosmic.next.multiplier, 10, "cosmic.next.multiplier")
		expectEqual(snap.cosmic.next.price, "5" .. string.rep("0", 37), "cosmic.next.price ($50Ud)")
		expectEqual(snap.cosmic.next.needDepth, 650000, "cosmic.next.needDepth")
		expectEqual(snap.cosmic.next.depthOk, false, "cosmic.next.depthOk")
		expectEqual(snap.cosmic.next.canBuy, false, "cosmic.next.canBuy")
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
		expectEqual(snap.nextZone.reps, 25, "nextZone.reps on the free bar")
		-- copies, not references, and no accrual as a side effect
		expect(snap.slots ~= profile.slots and snap.slots[1] ~= profile.slots[1], "slots are copied")
		expect(snap.log ~= profile.log, "log is copied")
		expect(snap.zone ~= ZONES[1], "zone is copied")
		expect(snap.rig ~= snap.station, "rig is its own table")
		expectEqual(profile.coins, "0", "snapshot did not settle")
		expectEqual(profile.milli, 0, "snapshot did not settle the remainder")
		local fresh = Profile.snapshot(Profile.new(0), 0)
		expectEqual(fresh.state, "Idle", "default state")
		expectEqual(fresh.pending, nil, "default pending")
		expectEqual(fresh.studio, false, "default studio")
		expectEqual(fresh.quickUnlocked, false, "quick locked before the first dock")
		expectEqual(fresh.strength, 0, "fresh strength")
		expectEqual(fresh.depth, 10, "fresh depth")
	end)

	test("snapshot follows Strength (depth, slam bar, zones) and the zone choice up to the top; the pull-up bar stays the purchased one", function()
		local profile = shopper(1e12)
		expect(Profile.setStrength(profile, 100), "Strength 100") -- slam bar tier 3 (from 85); the pull-up bar stays the free one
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
		expectEqual(snap.station.level, 1, "station.level: the free bar, whatever the Strength and the wallet")
		expectEqual(snap.station.xp, BARS[1].xp, "station.xp")
		expectEqual(snap.repsToGate, 125, "repsToGate on the free bar")
		expectEqual(snap.rawDepth, 200, "rawDepth")
		expectEqual(snap.chain, nil, "there is no chain in the snapshot")
		expectEqual(snap.gate.name, LEVELS[4].slam, "gate name")
		expectEqual(snap.gate.depth, 450, "gate depth")
		expectEqual(snap.nextStation.level, 2, "nextStation.level")
		expectEqual(snap.nextStation.price, "100", "nextStation.price")
		expectEqual(snap.nextStation.at, nil, "no Strength threshold")
		expectEqual(snap.slam.tier, 3, "slam.tier")
		expectEqual(snap.slam.name, LEVELS[3].slam, "slam.name")
		expectEqual(snap.slam.at, 85, "slam.at")
		expectEqual(snap.slam.nextAt, 225, "slam.nextAt")
		expectEqual(snap.nextZone.index, 4, "nextZone is beyond the deepest unlocked zone, not the chosen one")
		expectEqual(snap.nextZone.strength, 250, "nextZone.strength")
		expectEqual(snap.nextZone.reps, 150, "nextZone.reps on the free bar")
		expectEqual(profile.zoneChoice, 1, "snapshot did not change the choice")

		expect(Profile.setZone(profile, nil), "deepest again")
		snap = Profile.snapshot(profile, 0)
		expectEqual(snap.zone.index, 3, "zone follows the depth")
		expectEqual(snap.zoneChoice, nil, "no choice")
		expectEqual(snap.fishDepth, 200, "fishDepth = depth")

		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "top Strength")
		local top = Profile.snapshot(profile, 0)
		expectEqual(top.strength, 5e6, "top strength")
		expectEqual(top.depth, 1e7, "top depth")
		expectEqual(top.level.index, 15, "top level")
		expectEqual(top.level.name, LEVELS[15].slam, "top slam bar")
		expectEqual(top.level.nextAt, nil, "no next threshold")
		expectEqual(top.level.progress, 1, "full progress")
		expectEqual(top.gate, nil, "no gate at the top")
		expectEqual(top.repsToGate, nil, "no reps at the top")
		expectEqual(top.station.level, 1, "the pull-up bar is still the free one at the top Strength")
		expectEqual(top.nextStation.level, 2, "and the next one is still there to buy")
		expectEqual(top.nextRig.level, 2, "nextRig too")
		expectEqual(top.slam.tier, 15, "slam.tier at the top")
		expectEqual(top.slam.nextAt, nil, "no next slam bar")
		expectEqual(top.gym.level, 1, "the training level did not move with the preview Strength")
		expectEqual(top.zonesUnlocked, 12, "every zone unlocked")
		expectEqual(top.zone.id, ZONES[12].id, "the last zone")
		expectEqual(top.nextZone, nil, "no next zone")
	end)

	------------------------------------------------------------------------------------
	-- Shop: baits and pull-up stations
	------------------------------------------------------------------------------------
	test("shop catalogue: baits are ordered and priced in digit strings; the 15 pull-up bars carry the kit's exact prices and gains", function()
		local baits = T.baits
		expect(type(baits) == "table" and #baits >= 2, "at least two baits")
		expectEqual(Profile.baitCount(), #baits, "baitCount")
		expectEqual(baits[1].price, "0", "the first bait is free")
		expectEqual(baits[1].luck, 1, "the first bait is 1x")
		local seen = {}
		for i, bait in ipairs(baits) do
			expect(type(bait.id) == "string" and not seen[bait.id], "bait id is unique: " .. i)
			seen[bait.id] = true
			expect(type(bait.name) == "string" and #bait.name > 0, "bait name: " .. i)
			expect(BigCash.valid(bait.price), "bait price is a canonical digit string: " .. i)
			expect(Profile.isFinite(bait.luck) and bait.luck >= 1, "bait luck: " .. i)
			if i > 1 then
				expect(BigCash.compare(bait.price, baits[i - 1].price) > 0, "bait prices rise: " .. i)
				expect(bait.luck > baits[i - 1].luck, "bait luck rises: " .. i)
			end
		end
		expectEqual(Profile.baitAt(2).id, baits[2].id, "baitAt id")
		expectEqual(Profile.baitAt(2).price, baits[2].price, "baitAt price")
		expectEqual(Profile.baitAt(0), nil, "baitAt 0")
		expectEqual(Profile.baitAt(#baits + 1), nil, "baitAt past the end")
		expectEqual(Profile.baitAt(1.5), nil, "baitAt fraction")

		expectEqual(Profile.stationCount(), 15, "stationCount")
		expectEqual(#BARS, 15, "the kit has 15 bars")
		for i, level in ipairs(LEVELS) do
			local station = Profile.stationAt(i)
			local bar = BARS[i]
			expectEqual(station.level, i, "bar id " .. i)
			expectEqual(station.id, i, "bar id (kit name) " .. i)
			expectEqual(station.tier, i, "bar tier (old name) " .. i)
			expectEqual(station.name, bar.name, "bar name " .. i)
			expectEqual((string.gsub(bar.name, "\226\128\153", "'")), level.pull, "the Catalog's model of the same index " .. i)
			expectEqual(station.price, bar.price, "bar price " .. i)
			expect(BigCash.valid(station.price), "bar price is a canonical digit string " .. i)
			expectEqual(station.at, nil, "no Strength threshold " .. i)
			expectEqual(station.strength, bar.strength, "Strength per rep " .. i)
			expectEqual(station.xp, bar.xp, "XP per rep " .. i)
			expectEqual(station.xp, 9 + i, "XP per rep is 10 .. 24 " .. i)
			if i > 1 then
				expect(BigCash.compare(bar.price, BARS[i - 1].price) > 0, "bar prices rise " .. i)
				expect(bar.strength > BARS[i - 1].strength, "Strength per rep rises " .. i)
			end
		end
		expectEqual(Profile.stationAt(1).price, "0", "the first bar is free")
		expectEqual(Profile.stationAt(2).price, "100", "Coral Cove costs $100")
		expectEqual(Profile.stationAt(15).price, ten(39), "Prism Sovereign costs $1Dd")
		expectEqual(Profile.stationAt(15).strength, 7500, "and gives 7,500 Strength per rep")
		for _, trail in ipairs(T.trails) do
			expect(BigCash.valid(trail.price), "trail price is a canonical digit string: " .. trail.id)
		end
		expectEqual(T.baits[2].price, "40", "Shrimp")
		expectEqual(T.baits[5].price, "75000", "Golden Lure")
		expectEqual(Profile.stationAt(16), nil, "stationAt past the end")
		expectEqual(Profile.stationAt(0), nil, "stationAt 0")
		expectEqual(Profile.stationAt("2"), nil, "stationAt string")
		-- the phase 2 names still work
		expectEqual(Profile.rigCount(), 15, "rigCount")
		expectEqual(Profile.rigAt(15).name, BARS[15].name, "rigAt name")
		expectEqual(Profile.rigAt(16), nil, "rigAt past the end")
		expectEqual(Profile.buyRig, Profile.buyStation, "buyRig is buyStation")
		expectEqual(Profile.rigInfo, Profile.stationInfo, "rigInfo is stationInfo")
		expectEqual(Profile.nextRig, Profile.nextStation, "nextRig is nextStation")
	end)

	test("a new profile owns the first bait and the free pull-up bar at level 1, XP 0", function()
		local profile = Profile.new(0)
		expectEqual(profile.bait, 1, "equipped bait")
		expectEqual(profile.stationLevel, nil, "no legacy station level")
		expectEqual(profile.gym.schema, 1, "gym.schema")
		expectEqual(profile.gym.barId, 1, "gym.barId: Driftwood Dock")
		expectEqual(profile.gym.level, 1, "gym.level")
		expectEqual(profile.gym.xp, 0, "gym.xp")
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
		expectEqual(station.level, 1, "bar id")
		expectEqual(station.name, BARS[1].name, "bar name")
		expectEqual(station.name, "Driftwood Dock", "the free bar")
		expectEqual(station.xp, 10, "XP per rep")
		expectEqual(station.tier, 1, "tier (old name)")
		expectEqual(station.gain, 1, "Strength per rep")
		expectEqual(Profile.trainGain(profile), 1, "train gain")
		expectEqual(Profile.trainXp(profile), 10, "train XP")
		local nextStation = Profile.nextStation(profile)
		expectEqual(nextStation.level, 2, "next bar id")
		expectEqual(nextStation.name, "Coral Cove", "next bar name")
		expectEqual(nextStation.price, "100", "the next bar's one exact price")
		expectEqual(nextStation.at, nil, "no Strength threshold")
		expectEqual(nextStation.reps, nil, "no reps lead to it")
		expectEqual(nextStation.strength, 2, "next bar Strength per rep")
		expectEqual(nextStation.xp, 11, "next bar XP per rep")
		expectEqual(nextStation.tier, 2, "next bar tier (old name)")
		-- a station level lying about in an old save does not move the bar of a loaded profile
		profile.stationLevel = 99
		expectEqual(Profile.stationInfo(profile).level, 1, "an invalid legacy level is ignored")
		profile.stationLevel = 9
		expectEqual(Profile.stationInfo(profile).level, 1, "a valid legacy level is not read either (the migration read it once)")
		expectEqual(Profile.trainGain(profile), 1, "train gain unchanged")
		-- a gym table that makes no sense is never read as a better bar
		profile.gym = { schema = 1, barId = 99, level = 1, xp = 0 }
		expectEqual(Profile.stationInfo(profile).level, 1, "an impossible bar falls back to the free one")
	end)

	test("buyBait pays the price once, equips the bait and its luck feeds the catch", function()
		local price = T.baits[2].price
		local luck = T.baits[2].luck
		local profile = shopper(BigCash.add(price, "7"))
		local ok, reason, info = Profile.buyBait(profile, 0, 2)
		expect(ok, "buy refused: " .. tostring(reason))
		expectEqual(info.index, 2, "info.index")
		expectEqual(info.id, T.baits[2].id, "info.id")
		expectEqual(info.name, T.baits[2].name, "info.name")
		expectEqual(info.price, price, "info.price")
		expectEqual(info.luck, luck, "info.luck")
		expectEqual(profile.coins, "7", "coins left")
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
		expectEqual(profile.coins, "7", "nothing more was spent")
	end)

	test("buyBait one dollar short changes nothing; income is settled before spending (exact)", function()
		local price = T.baits[2].price
		local profile = shopper(BigCash.sub(price, "1")) -- earning $1/s
		local ok, reason = Profile.buyBait(profile, 0, 2)
		expectEqual(ok, false, "one dollar short")
		expectEqual(reason, "NotEnoughCoins", "reason")
		expectEqual(profile.coins, BigCash.sub(price, "1"), "coins unchanged")
		expectEqual(Profile.ownsBait(profile, 2), false, "not owned")
		expectEqual(profile.bait, 1, "bait unchanged")
		expectEqual(profile.pearl, 1, "pearl unchanged")
		ok, reason = Profile.buyBait(profile, 0.5, 2)
		expectEqual(ok, false, "half a dollar short")
		expectEqual(reason, "NotEnoughCoins", "reason at 0.5 s")
		local coins, milli = Profile.coinsAt(profile, 0.5)
		expectEqual(coins, BigCash.sub(price, "1"), "the balance is untouched by a refusal")
		expectEqual(milli, 500, "the half dollar is in the remainder")
		-- the dollar earned by t = 1 is settled first, so the purchase goes through with exactly enough
		ok, reason = Profile.buyBait(profile, 1, 2)
		expect(ok, "buy refused at t = 1: " .. tostring(reason))
		expectEqual(profile.coins, "0", "exactly enough")
		expectEqual(profile.milli, 0, "nothing left over")
		coins = Profile.coinsAt(profile, 3)
		expectEqual(coins, "2", "earning carries on")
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
		expectEqual(profile.coins, "1000000000", "nothing spent")
		expectEqual(Profile.ownsBait(profile, 2), false, "nothing bought")
		-- in order, all the way
		local spent = "0"
		for i = 2, #T.baits do
			ok, reason = Profile.buyBait(profile, 0, i)
			expect(ok, "bait " .. i .. " refused: " .. tostring(reason))
			spent = BigCash.add(spent, T.baits[i].price)
			expectEqual(profile.bait, i, "equipped " .. i)
			expectEqual(profile.pearl, T.baits[i].luck, "pearl " .. i)
		end
		expectEqual(profile.coins, BigCash.sub("1000000000", spent), "total spent")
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

	test("the old shop routes are gone: buyStation / buyRig answer Gone and charge nothing; no Strength, level or wallet ever selects another bar", function()
		local profile = shopper(ten(12))
		local ok, reason, info = Profile.buyStation(profile, 0)
		expectEqual(ok, false, "nothing to buy here")
		expectEqual(reason, "Gone", "reason")
		expectEqual(info, nil, "no purchase record")
		ok, reason = Profile.buyRig(profile, 1)
		expectEqual(ok, false, "the old name")
		expectEqual(reason, "Gone", "the old name's reason")
		expectEqual(Profile.buyStation(profile, 0 / 0), false, "NaN clock")
		expectEqual(Profile.buyChain, nil, "there is no buyChain")
		expectEqual(Profile.chainInfo, nil, "and no chain description")
		expectEqual(profile.coins, ten(12), "nothing was charged")
		expectEqual(profile.gym.barId, 1, "nothing was bought")
		expectEqual(profile.strength, 0, "and no Strength was given")
		-- the bar in use is the PURCHASED one at every slam threshold: the automatic lookup is gone
		for i, level in ipairs(LEVELS) do
			expect(Profile.setStrength(profile, level.at), "Strength " .. level.at)
			local station = Profile.stationInfo(profile)
			expectEqual(station.level, 1, "the free bar at the threshold of slam tier " .. i)
			expectEqual(station.name, BARS[1].name, "bar name " .. i)
			expectEqual(Profile.trainGain(profile), 1, "Strength per rep " .. i)
			expectEqual(Profile.trainXp(profile), 10, "XP per rep " .. i)
			expectEqual(Profile.slamLevel(profile.strength), i, "the slam bar follows Strength " .. i)
			local nextStation = Profile.nextStation(profile)
			expectEqual(nextStation.level, 2, "the next bar is still bar 2 " .. i)
			expectEqual(nextStation.price, "100", "its one exact price " .. i)
			expectEqual(nextStation.at, nil, "no Strength threshold " .. i)
			expectEqual(nextStation.reps, nil, "no reps lead to it " .. i)
		end
		-- nor does the training level, however high
		expect(Profile.setGymLevel(profile, 500), "level 500")
		expectEqual(Profile.stationInfo(profile).level, 1, "level 500 on the free bar")
		expectEqual(Profile.snapshot(profile, 0).gym.barId, 1, "the snapshot agrees")
		expectEqual(profile.coins, ten(12), "still nothing charged")
	end)

	test("training is the kit's Strength.complete on the OWNED bar: 151 reps on the free bar give 151 Strength (the old 151 reps to Cosmic are gone); the 2x workout doubles both gains once", function()
		local profile = profileWith({ KOI })
		for rep = 1, 151 do
			local state = train(profile, 1)
			expectEqual(profile.strength, rep, "strength after rep " .. rep)
			expectEqual(state.strengthGain, 1, "gain of rep " .. rep)
			expectEqual(state.reach, 2 * rep, "reach after rep " .. rep)
			if rep == 25 then
				expectEqual(Profile.slamLevel(profile.strength), 2, "25 reps reach the second SLAM bar")
				expectEqual(profile.gym.barId, 1, "and leave the pull-up bar alone")
			end
		end
		expectEqual(profile.strength, 151, "151 reps: 151 Strength (not 255,100)")
		expectEqual(profile.gym.barId, 1, "still Driftwood Dock")
		expectEqual(Profile.unlocked(profile), 3, "302 m: Kelp Forest, with no purchase")
		expectEqual(CatchMath.depthForStrength(profile.strength), 302, "302 m of reach")
		expectEqual(CatchMath.depthForStrength(255100), 510200, "510,200 m of reach at 255,100 Strength")
		expectEqual(CatchMath.depthForStrength(255100 + 1e6), 2 * (255100 + 1e6), "the depth is not capped")
		-- 151 reps x 10 XP = 1510 XP: 120 + 200 + 280 + 360 + 440 = 1400 -> level 6 with 110 XP
		expectEqual(profile.gym.level, 6, "level after 151 reps")
		expectEqual(profile.gym.xp, 110, "XP inside level 6")
		-- the 2x workout doubles both gains, once
		local strong = profileWith({ KOI })
		expect(Profile.setPass(strong, 0, "strong", true), "own strong")
		local state = train(strong, 78)
		expectEqual(state.strengthGain, 2, "2 Strength per rep")
		expectEqual(state.xpGain, 20, "20 XP per rep")
		expectEqual(strong.strength, 156, "78 doubled reps: 156 Strength")
		expectEqual(strong.gym.level, 6, "1560 XP: level 6")
		expectEqual(strong.gym.xp, 160, "with 160 XP")
		expectEqual(Profile.trainGain(strong), 2, "trainGain with the pass")
		expectEqual(Profile.trainXp(strong), 20, "trainXp with the pass")
	end)

	test("setStation, setCoins, setGymLevel and setCosmic (Studio preview) clamp their values", function()
		local profile = profileWith({ KOI }) -- $1/s
		expect(Profile.setStation(profile, 7), "bar 7")
		expectEqual(profile.gym.barId, 7, "bar 7 owned")
		expectEqual(profile.strength, 0, "Strength untouched")
		expectEqual(Profile.stationInfo(profile).level, 7, "bar 7 in use")
		expect(Profile.setStation(profile, 99), "bar 99")
		expectEqual(Profile.stationInfo(profile).level, 15, "clamped high")
		expect(Profile.setStation(profile, -3), "bar -3")
		expectEqual(Profile.stationInfo(profile).level, 1, "clamped low")
		expect(Profile.setStation(profile, 3.6), "bar 3.6")
		expectEqual(Profile.stationInfo(profile).level, 4, "rounded")
		expectEqual(Profile.setStation(profile, 0 / 0), false, "NaN bar")
		expectEqual(Profile.setStation(profile, "3"), false, "string bar")
		expectEqual(profile.gym.barId, 4, "unchanged by refusals")
		expectEqual(profile.strength, 0, "still no Strength")
		expectEqual(profile.gym.level, 1, "and no level")
		expectEqual(profile.stationLevel, nil, "no legacy station level is written")

		Profile.accrue(profile, 0.5)
		expect(Profile.setCoins(profile, 2, 123.9), "set 123.9")
		expectEqual(profile.coins, "123", "whole dollars")
		expectEqual(profile.milli, 0, "remainder dropped")
		expectEqual((Profile.coinsAt(profile, 2)), "123", "balance at the set time")
		expectEqual((Profile.coinsAt(profile, 3)), "124", "earning carries on from there")
		expect(Profile.setCoins(profile, 2, -5), "set negative")
		expectEqual(profile.coins, "0", "clamped low")
		expect(Profile.setCoins(profile, 2, 1e15), "set 1e15")
		expectEqual(profile.coins, "1000000000000000", "a safe whole number is exact")
		expect(Profile.setCoins(profile, 2, 1e300), "set a huge number")
		expectEqual(profile.coins, "9007199254740991", "a number is clamped to 2^53 - 1")
		expectEqual(Profile.MAX_COINS, 2 ^ 53 - 1, "MAX_COINS")
		-- a digit string is taken exactly, however large
		expect(Profile.setCoins(profile, 2, "9"), "set the string 9")
		expectEqual(profile.coins, "9", "string 9")
		expect(Profile.setCoins(profile, 2, ten(39)), "set $1Dd")
		expectEqual(profile.coins, ten(39), "40 digits, exact")
		expectEqual((Profile.coinsAt(profile, 3)), BigCash.add(ten(39), "1"), "earning carries on from a huge balance")
		for label, bad in pairs({ nan = 0 / 0, inf = math.huge, zeros = "09", exponent = "1e9", negative = "-4", empty = "", fraction = "1.5", long = string.rep("9", 101), flag = true, list = {} }) do
			expectEqual(Profile.setCoins(profile, 2, bad), false, "refused: " .. label)
		end
		expectEqual(Profile.setCoins(profile, 2, nil), false, "nil")
		expectEqual(Profile.setCoins(profile, 0 / 0, 9), false, "NaN clock")
		expectEqual(profile.coins, ten(39), "unchanged by refusals")

		expectEqual(Profile.setChain, nil, "there is no chain to own")
		expect(Profile.setGymLevel(profile, 16), "level 16")
		expectEqual(profile.gym.level, 16, "level 16 shown")
		expectEqual(profile.gym.xp, 0, "the XP meter restarts")
		expect(Profile.setGymLevel(profile, -4), "level -4")
		expectEqual(profile.gym.level, 1, "clamped low")
		expect(Profile.setGymLevel(profile, 7.6), "level 7.6")
		expectEqual(profile.gym.level, 8, "rounded")
		expect(Profile.setGymLevel(profile, 1e12), "level 1e12")
		expectEqual(profile.gym.level, Profile.MAX_GYM_LEVEL, "the preview clamp")
		expectEqual(Profile.setGymLevel(profile, 0 / 0), false, "NaN level")
		expectEqual(Profile.setGymLevel(profile, "3"), false, "string level")
		expectEqual(profile.gym.barId, 4, "the level never touches the bar")

		expect(Profile.setCosmic(profile, 2, 2), "rank 2")
		expectEqual(profile.cosmicStage, 2, "rank 2 owned")
		expect(Profile.setCosmic(profile, 2, 9), "rank 9")
		expectEqual(profile.cosmicStage, 3, "clamped high")
		expect(Profile.setCosmic(profile, 2, -1), "rank -1")
		expectEqual(profile.cosmicStage, 0, "clamped low")
		expectEqual(Profile.setCosmic(profile, 2, 0 / 0), false, "NaN rank")
		expectEqual(Profile.setCosmic(profile, 2, "1"), false, "string rank")
		expectEqual(Profile.setCosmic(profile, 0 / 0, 1), false, "NaN clock")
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
		expectEqual(fresh.station.level, 1, "station.level = the owned bar")
		expectEqual(fresh.station.name, BARS[1].name, "station.name")
		expectEqual(fresh.station.xp, BARS[1].xp, "station.xp = XP per rep")
		expectEqual(fresh.station.gain, BARS[1].strength, "station.gain = Strength per rep")
		expectEqual(fresh.rig.tier, 1, "rig.tier")
		expectEqual(fresh.rig.name, BARS[1].name, "rig.name")
		expectEqual(fresh.rig.gain, BARS[1].strength, "rig.gain")
		expectEqual(fresh.nextRig.tier, 2, "nextRig.tier")
		expectEqual(fresh.nextRig.name, BARS[2].name, "nextRig.name")
		expectEqual(fresh.nextRig.price, "100", "nextRig.price: the exact digit string")
		expectEqual(fresh.nextRig.at, nil, "no Strength threshold: a bar is bought")
		expectEqual(fresh.nextRig.reps, nil, "no reps lead to a bar")
		expectEqual(fresh.coins, "1000000000000", "coins: a digit string")
		expectEqual(type(fresh.nextBait.price), "string", "nextBait.price is a digit string")
		expectEqual(fresh.nextRig.strength, BARS[2].strength, "nextRig.strength")
		expectEqual(fresh.nextRig.xp, BARS[2].xp, "nextRig.xp")
		expectEqual(fresh.repsToGate, 25, "repsToGate on the free bar: 25 reps of 1 Strength")

		expect(Profile.buyBait(profile, 0, 2), "buy bait 2")
		expect(Profile.buyBait(profile, 0, 3), "buy bait 3")
		expect(Profile.equipBait(profile, 2), "equip bait 2")
		expect(Profile.setStrength(profile, LEVELS[2].at), "Strength 25: the slam bar moves, the pull-up bar does not")
		expectEqual(Profile.snapshot(profile, 0).station.level, 1, "still the free bar, with $1T in the wallet")
		expect(Profile.setStation(profile, 2), "own bar 2 (preview)")
		local coins = profile.coins
		local snap = Profile.snapshot(profile, 0)
		expectEqual(snap.bait.index, 2, "equipped bait")
		expectEqual(snap.bait.id, T.baits[2].id, "equipped bait id")
		expectEqual(snap.pearl, T.baits[2].luck, "pearl = equipped bait's luck")
		expectEqual(#snap.baitsOwned, 3, "three baits owned")
		expectEqual(snap.baitsOwned[3], true, "baitsOwned[3]")
		expectEqual(snap.nextBait.index, 4, "next bait")
		expectEqual(snap.station.level, 2, "bar 2")
		expectEqual(snap.station.xp, BARS[2].xp, "bar 2: XP per rep")
		expectEqual(snap.rig.tier, 2, "rig tier 2")
		expectEqual(snap.rig.gain, BARS[2].strength, "rig gain: Strength per rep")
		expectEqual(snap.nextStation.level, 3, "next bar")
		expectEqual(snap.nextRig.tier, 3, "next rig")
		expectEqual(snap.repsToGate, 30, "repsToGate on bar 2: 25 -> 85 at 2 per rep")
		expectEqual(snap.coins, coins, "coins")
		expect(snap.baitsOwned ~= profile.baits, "baitsOwned is a copy")
		expectEqual(profile.coins, coins, "snapshot did not change the coins")
		expectEqual(profile.bait, 2, "snapshot did not change the bait")

		for i = 4, #T.baits do
			expect(Profile.buyBait(profile, 0, i), "buy bait " .. i)
		end
		expect(Profile.setStation(profile, 15), "own the top bar (preview)")
		expect(Profile.setStrength(profile, LEVELS[#LEVELS].at), "Strength for the top slam bar")
		local top = Profile.snapshot(profile, 0)
		expectEqual(top.nextBait, nil, "no next bait")
		expectEqual(top.nextStation, nil, "no next bar")
		expectEqual(top.nextRig, nil, "no next rig")
		expectEqual(top.gym.next, nil, "no next bar in the gym table")
		expectEqual(#top.baitsOwned, #T.baits, "all baits owned")
		expectEqual(top.bait.index, #T.baits, "best bait equipped")
		expectEqual(top.station.level, 15, "top bar")
		expectEqual(top.station.name, BARS[15].name, "top bar name")
		expectEqual(top.rig.tier, 15, "top rig")
		expectEqual(top.repsToGate, nil, "no next slam bar at the top")
	end)

	------------------------------------------------------------------------------------
	-- phase 5: one luck formula (LuckyOdds; CatchMath wraps it)
	------------------------------------------------------------------------------------
	test("LuckyOdds roster is the Catalog: 12 zones x 6 creatures with this game's ids, pools add up", function()
		expectEqual(LuckyOdds.stages, 12, "stages")
		for stage, zone in ipairs(ZONES) do
			expectEqual(LuckyOdds.StageOf(zone.id), stage, "StageOf " .. zone.id)
			for _, luck in ipairs({ 1, 1.72, 7.5, 100, 4132 }) do
				local pool = LuckyOdds.Pool(stage, luck)
				expectEqual(#pool.outcomes, 6, "six outcomes")
				local sum, upper = 0, 0
				for i, row in ipairs(pool.outcomes) do
					local species = Config.creatures[zone.id][i]
					expectEqual(row.id, species.id, zone.id .. " tier " .. i .. " id")
					expectEqual(row.name, species.name, zone.id .. " tier " .. i .. " name")
					expectEqual(row.tier, T.tierNames[i], "tier name")
					expectEqual(row.tierIndex, i, "tierIndex")
					expectEqual(row.weight, T.tierWeights[i] * (i >= 3 and luck or 1), "weight")
					-- the roll picks this row just above the previous edge and at its own edge
					expectEqual(LuckyOdds.Roll(pool, (upper + row.weight * 0.5) / pool.total).id, row.id, "middle of the band")
					upper = upper + row.weight
					sum = sum + row.percent
				end
				expectNear(sum, 100, 1e-9, "percent sum")
				expectNear(upper, pool.total, 1e-6, "total")
				expectEqual(pool.multiplier, luck, "multiplier")
			end
		end
		expectEqual((pcall(LuckyOdds.Slam, 13, 1, false, true)), false, "zone 13 does not exist")
		expectEqual((pcall(LuckyOdds.Slam, 1, 0.5, false, false)), false, "a normal luck below 1 is refused")
		expectEqual(Config.species[LuckyOdds.Pool(2, 1).outcomes[6].id].number, 12, "zone 2 Secret is creature 12")
	end)

	test("one formula: CatchMath.rollTier / tierOdds / odds and the LuckyOdds pools agree exactly", function()
		local lucks = { 1, 1.5, 1.72, 2.58, 5, 7.5, 44.2, 100, 172, 1000, 4420, 100000 }
		local us = { 1e-12, 0.01, 0.05, 0.2, 0.36, 0.5, 0.66, 0.7, 0.9, 0.95, 0.98, 0.99, 0.998, 0.9999, 0.99999, 0.999999, 1 - 1e-12 }
		for _, luck in ipairs(lucks) do
			local odds = CatchMath.tierOdds(luck)
			local rows = CatchMath.odds(3, luck)
			local byId = CatchMath.odds(ZONES[3].id, luck)
			local pool = LuckyOdds.Pool(3, luck)
			expectEqual(#rows, 6, "six rows")
			for i = 1, 6 do
				expectEqual(rows[i].percent, 100 * odds[i], "odds percent = 100 x tierOdds at L " .. luck)
				expectEqual(rows[i].percent, pool.outcomes[i].percent, "odds = pool at L " .. luck)
				expectEqual(byId[i].id, rows[i].id, "zone id and zone index give the same rows")
				expectEqual(rows[i].id, Config.creatures[ZONES[3].id][i].id, "row id")
			end
			for _, U in ipairs(us) do
				local tier = CatchMath.rollTier(U, luck)
				expectEqual(LuckyOdds.Roll(pool, U).tierIndex, tier, "Roll = rollTier at L " .. luck .. " U " .. U)
				expectEqual(LuckyOdds.TierFor(U, luck), tier, "TierFor = rollTier")
			end
		end
		expectEqual(CatchMath.odds(13, 1), nil, "no zone 13")
		expectEqual(CatchMath.odds("Nowhere", 1), nil, "unknown zone id")
		expectEqual(CatchMath.stageOf(ZONES[12].id), 12, "stageOf")
		expectEqual(CatchMath.odds(1)[1].percent, 66, "default luck 1")
	end)

	test("exact odds match the kit's Catch-Odds table at luck 1, 2, 3, 5, 7.5 and 100", function()
		local table_ = {
			[1] = { 66.00000000, 24.00000000, 8.00000000, 1.80000000, 0.19900000, 0.00100000 },
			[2] = { 60.00000000, 21.81818182, 14.54545455, 3.27272727, 0.36181818, 0.00181818 },
			[3] = { 55.00000000, 20.00000000, 20.00000000, 4.50000000, 0.49750000, 0.00250000 },
			[5] = { 47.14285714, 17.14285714, 28.57142857, 6.42857143, 0.71071429, 0.00357143 },
			[7.5] = { 40.00000000, 14.54545455, 36.36363636, 8.18181818, 0.90454545, 0.00454545 },
			[100] = { 6.05504587, 2.20183486, 73.39449541, 16.51376147, 1.82568807, 0.00917431 },
		}
		for luck, want in pairs(table_) do
			for stage = 1, 12 do
				local rows = CatchMath.odds(stage, luck)
				for i = 1, 6 do
					expectNear(rows[i].percent, want[i], 5.0001e-9, "zone " .. stage .. " tier " .. i .. " at L " .. luck)
				end
			end
		end
		-- a slam whose lift has a normal luck of exactly 1 rolls at exactly 100: the kit's figures
		local boosted = LuckyOdds.Slam(7, 1, false, true)
		expectEqual(boosted.multiplier, 100, "1 x 100")
		expectEqual(boosted.total, 1090000, "total weight at 100")
		local rows = boosted.outcomes
		expectNear(rows[3].percent + rows[4].percent + rows[5].percent + rows[6].percent, 91.74311927, 5e-9, "Rare or better")
		expectNear(rows[6].percent, 0.009174311926605505, 1e-12, "Secret")
		expect(rows[6].percent > 0, "a positive chance is never zero")
	end)

	test("luck of a lift: bait x depth luck, Perfect x 1.5 (cap 1000), a paid slam x 100 (cap 100000, no Perfect)", function()
		expectNear(CatchMath.normalLuck(1, 10), 1.72, 1e-12, "Worm at 10 m")
		expectNear(CatchMath.normalLuck(30, 1000000), 30 * 44.2, 1e-9, "Golden Lure at the bottom (not capped)")
		expectNear(CatchMath.normalLuck(2, 10, 3), 2 * 3 * 1.72, 1e-12, "tide multiplies")
		expectEqual(CatchMath.normalLuck(0.1, 0), 1, "never below 1")
		expectNear(LuckyOdds.Multiplier(1.72, false, false), 1.72, 1e-12, "normal")
		expectNear(LuckyOdds.Multiplier(1.72, true, false), 2.58, 1e-12, "perfect")
		expectNear(LuckyOdds.Multiplier(1.72, false, true), 172, 1e-9, "boosted")
		expectNear(LuckyOdds.Multiplier(1.72, true, true), 172, 1e-9, "Perfect is ignored on a boosted slam")
		expectEqual(LuckyOdds.Multiplier(900, true, false), 1000, "ordinary cap")
		expectEqual(LuckyOdds.Multiplier(1326, false, false), 1000, "ordinary cap, normal")
		expectEqual(LuckyOdds.Multiplier(1326, false, true), 100000, "boosted cap")
		expectEqual(CatchMath.boostedLuck(44.2), 4420, "boostedLuck")
		expectEqual(CatchMath.effectiveLuck(1, 1.5, 1, 1.72), LuckyOdds.Multiplier(1.72, true, false), "effectiveLuck is the same number")
		expectEqual(LuckyOdds.Slam(1, 1.72, true, false).multiplier, LuckyOdds.Multiplier(1.72, true, false), "Slam uses Multiplier")
		expectEqual(LuckyOdds.Slam(1, 1.72, true, true).multiplier, LuckyOdds.Slam(1, 1.72, false, true).multiplier, "no Perfect on a slam")
		-- a paid slam is never worse than the best free lift at the same spot
		for _, bait in ipairs(T.baits) do
			for _, depth in ipairs({ 10, 49, 50, 3000, 250000, 1000000, 10000000 }) do
				local normal = CatchMath.normalLuck(bait.luck, depth)
				local free = LuckyOdds.Multiplier(normal, true, false)
				local paid = LuckyOdds.Multiplier(normal, false, true)
				expect(paid >= free * 60, bait.id .. " at " .. depth .. " m: paid " .. paid .. " vs free " .. free)
				local freeOdds, paidOdds = CatchMath.tierOdds(free), CatchMath.tierOdds(paid)
				expect(paidOdds[6] > freeOdds[6], "better Secret chance")
				expect(paidOdds[1] < freeOdds[1], "fewer Commons")
			end
		end
	end)

	test("Cosmic Pearl: all 100 tickets give 40 / 27 / 18 / 10 / 4 / 1 and the Mini Buddies are creatures 67..72", function()
		local pool = LuckyOdds.Pearl()
		expectEqual(pool.total, 100, "total")
		local want = { 40, 27, 18, 10, 4, 1 }
		local ids = { "mini_comet_goldfish", "mini_orbit_jelly", "mini_aurora_manta", "mini_meteor_shark", "mini_constellation_serpent", "mini_the_last_whale" }
		local counts = {}
		for ticket = 1, 100 do
			local id = LuckyOdds.Pick(pool, ticket).id
			counts[id] = (counts[id] or 0) + 1
		end
		for i = 1, 6 do
			local row = pool.outcomes[i]
			expectEqual(row.id, ids[i], "mini id " .. i)
			expectEqual(row.percent, want[i], "percent " .. i)
			expectEqual(counts[row.id], want[i], "tickets " .. i)
			expectEqual(Config.species[row.creatureId].number, 66 + i, "creature of " .. row.id)
			expectEqual(row.name, Config.species[row.creatureId].name, "name")
			expectEqual(LuckyOdds.minis[row.id].creatureId, row.creatureId, "minis by id")
			expectEqual(LuckyOdds.minis[i].percent, want[i], "minis by index")
		end
		expectEqual((pcall(LuckyOdds.Pick, pool, 0)), false, "ticket 0")
		expectEqual((pcall(LuckyOdds.Pick, pool, 101)), false, "ticket 101")
		expectEqual((pcall(LuckyOdds.Pick, pool, 1.5)), false, "ticket 1.5")
	end)

	test("Profile.luck and the snapshot's luck table follow the bait, the fished depth and the caps", function()
		local profile = shopper(1e12)
		local luck = Profile.luck(profile)
		expectEqual(luck.bait, 1, "bait")
		expectNear(luck.depth, 1.72, 1e-12, "depth luck at 10 m")
		expectNear(luck.normal, 1.72, 1e-12, "normal")
		expectNear(luck.perfect, 2.58, 1e-12, "perfect")
		expectNear(luck.boosted, 172, 1e-9, "boosted")
		expectNear(Profile.normalLuck(profile), 1.72, 1e-12, "normalLuck")
		local snap = Profile.snapshot(profile, 0)
		for _, key in ipairs({ "bait", "depth", "normal", "perfect", "boosted" }) do
			expectEqual(snap.luck[key], luck[key], "snapshot luck." .. key)
		end
		expectEqual(snap.pearl, 1, "pearl is still the bait's luck")
		expectEqual(snap.aurora, nil, "there is no aurora field")
		-- Squid (5x) at the Coral gate: 5 x 4.6
		expect(Profile.buyBait(profile, 0, 2), "bait 2")
		expect(Profile.buyBait(profile, 0, 3), "bait 3")
		expect(Profile.setStrength(profile, 25), "Strength 25")
		local coral = Profile.snapshot(profile, 0).luck
		expectEqual(coral.bait, 5, "bait 5x")
		expectNear(coral.depth, 4.6, 1e-12, "depth luck at 50 m")
		expectNear(coral.normal, 23, 1e-9, "normal")
		expectNear(coral.perfect, 34.5, 1e-9, "perfect")
		expectNear(coral.boosted, 2300, 1e-6, "boosted")
		-- an earlier zone picked by the player is fished shallower: less depth luck
		expect(Profile.setZone(profile, 1), "fish the Shallows")
		local _, fishDepth = Profile.fishing(profile)
		local shallow = Profile.snapshot(profile, 0)
		expectEqual(shallow.luck.depth, CatchMath.depthLuck(fishDepth), "depth luck at the fished depth")
		expect(shallow.luck.normal < coral.normal, "shallower = less luck")
		expect(Profile.setZone(profile, nil), "the deepest zone again")
		-- the best bait at the deepest dive hits both caps
		for i = 4, #T.baits do
			expect(Profile.buyBait(profile, 0, i), "bait " .. i)
		end
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "max Strength")
		local deep = Profile.snapshot(profile, 0).luck
		expectEqual(deep.bait, 30, "Golden Lure")
		expectNear(deep.depth, 44.2, 1e-12, "deepest depth luck")
		expectEqual(deep.normal, 1000, "normal cap")
		expectEqual(deep.perfect, 1000, "perfect cap")
		expectEqual(deep.boosted, 100000, "boosted cap")
		expectNear(Profile.normalLuck(profile), 1326, 1e-9, "normalLuck itself is not capped")
	end)

	------------------------------------------------------------------------------------
	-- phase 5: passes, trails, Mini Buddies, cash packs, saved data
	------------------------------------------------------------------------------------
	test("Config has the owner's product, pass and cash-pack ids", function()
		local want = { pearl_1 = 3743922959, pearl_3 = 3743923195, pearl_10 = 3743923225, slam_1 = 3743923256, slam_3 = 3743923284, slam_10 = 3743923321 }
		local counts = { pearl_1 = 1, pearl_3 = 3, pearl_10 = 10, slam_1 = 1, slam_3 = 3, slam_10 = 10 }
		for key, id in pairs(want) do
			expectEqual(LuckyProducts[key].id, id, key .. " id")
			expectEqual(LuckyProducts[key].count, counts[key], key .. " count")
			expectEqual(LuckyProducts[key].kind, string.sub(key, 1, 4) == "slam" and "slam" or "pearl", key .. " kind")
		end
		local money = T.monetization
		expectEqual(Config.Monetization, money, "Config.Monetization")
		expectEqual(money.passes.strong.id, 2120505594, "strong")
		expectEqual(money.passes.rich.id, 2122167406, "rich")
		expectEqual(money.passes.sweep.id, 2120325495, "sweep")
		expectEqual(money.passes.space.id, 2121705420, "space")
		local packs = { pack1 = { 3743927452, "5000" }, pack2 = { 3743927480, "20000" }, pack3 = { 3743927505, "100000" }, pack4 = { 3743927536, "1000000" } }
		for key, pack in pairs(packs) do
			expectEqual(money.packs[key].id, pack[1], key .. " id")
			expectEqual(money.packs[key].coins, pack[2], key .. " coins (a digit string)")
			expectEqual(BigCash.valid(money.packs[key].coins), true, key .. " coins are canonical")
		end
		expectEqual(#T.baits, 5, "the bait ladder is untouched")
		expectEqual(T.baits[5].luck, 30, "Golden Lure 30x")
	end)

	test("passes: strong doubles Strength and XP per rep (once), rich doubles tank income, space gives 11 slots, sweep is a flag", function()
		local profile = profileWith({ KOI, FOX }) -- $1 + $2 per second
		expectEqual(Profile.trainGain(profile), 1, "gain without passes")
		expectEqual(Profile.workout(profile), 1, "a 1x workout")
		expectEqual(Profile.totalRate(profile), "3", "rate without passes")
		expect(Profile.setPass(profile, 10, "rich", true), "rich on")
		expectEqual(profile.coins, "30", "10 s at the old rate were settled first")
		expectEqual(Profile.totalRate(profile), "6", "rich doubles the tank income, once, on the sum")
		expectEqual(Profile.slotRate(profile, 1), "1", "a creature's own rate is unchanged")
		Profile.accrue(profile, 11)
		expectEqual(profile.coins, "36", "then 1 s at the doubled rate")
		expect(Profile.setPass(profile, 10, "strong", true), "strong on")
		expectEqual(Profile.trainGain(profile), 2, "strong doubles the Strength per rep")
		expectEqual(Profile.trainXp(profile), 20, "and the XP per rep")
		expectEqual(Profile.workout(profile), 2, "a 2x workout")
		local state = train(profile, 1)
		expectEqual(state.strengthGain, 2, "the kit's session agrees")
		expectEqual(profile.strength, 2, "Strength after one doubled rep")
		expectEqual(profile.gym.xp, 20, "XP after one doubled rep: doubled once, not twice")
		expectEqual(Profile.stationAt(1).xp, 10, "the bar's own XP")
		expectEqual(Profile.stationInfo(profile).xp, 20, "what a rep really gives: XP")
		expectEqual(Profile.stationInfo(profile).gain, 2, "what a rep really gives: Strength")
		expectEqual(#profile.slots, T.slots, "8 slots")
		expect(Profile.setPass(profile, 20, "space", true), "space on")
		expectEqual(#profile.slots, T.slots + 3, "11 slots")
		expect(Profile.dock(profile, 20, 11, PUFF), "dock in slot 11")
		expectEqual(select(2, Profile.dock(profile, 20, 12, PUFF)), "BadSlot", "no slot 12")
		local snap = Profile.snapshot(profile, 20)
		expectEqual(snap.capacity, 11, "capacity")
		expectEqual(#snap.slots, 11, "snapshot slots")
		expectEqual(snap.passes.strong, true, "passes.strong")
		expectEqual(snap.passes.rich, true, "passes.rich")
		expectEqual(snap.passes.space, true, "passes.space")
		expectEqual(snap.passes.sweep, false, "passes.sweep")
		expectEqual(snap.autoAllowed, false, "AUTO needs sweep")
		expectEqual(snap.xpPerRep, 2, "xpPerRep: Strength per rep, doubled")
		expectEqual(snap.gym.strengthGain, 2, "gym.strengthGain includes the pass")
		expectEqual(snap.gym.xpGain, 20, "gym.xpGain includes the pass")
		expectEqual(snap.gym.next.strength, 4, "the next bar's gain includes the pass")
		expectEqual(snap.gym.next.xp, 22, "and so does its XP")
		expectEqual(snap.rate, "16", "snapshot rate: 2 x (1 + 2 + 5)")
		expectEqual(snap.slots[11].rate, "5", "a slot's rate is the creature's own, not doubled")
		expect(Profile.setPass(profile, 20, "sweep", true), "sweep on")
		expectEqual(Profile.snapshot(profile, 20).autoAllowed, true, "AUTO allowed")
		-- a pass that is gone never removes a creature: only empty slots at the end go
		expect(Profile.setPass(profile, 20, "space", false), "space off")
		expectEqual(#profile.slots, 11, "slot 11 is occupied: kept")
		local empty = Profile.new(0)
		Profile.setPass(empty, 0, "space", true)
		Profile.setPass(empty, 0, "space", false)
		expectEqual(#empty.slots, T.slots, "empty extra slots go")
		expectEqual((Profile.setPass(profile, 0, "nope", true)), false, "unknown pass")
		expectEqual((Profile.setPass(profile, 0, "rich", 1)), false, "not a boolean")
	end)

	test("trails are bought with cash in any order and equipped; a Mini Buddy needs one in the inventory", function()
		local profile = shopper(200)
		expectEqual(Profile.trailCount(), 3, "three trails")
		local ok, _, info = Profile.buyTrail(profile, 0, "sun")
		expect(ok, "buy sun")
		expectEqual(info.price, "120", "sun price")
		expectEqual(profile.coins, "80", "paid")
		expectEqual(profile.trails.equipped, "sun", "equipped at once")
		expectEqual(select(2, Profile.buyTrail(profile, 0, "sun")), "AlreadyOwned", "twice")
		expectEqual(select(2, Profile.buyTrail(profile, 0, "stars")), "NotEnoughCoins", "180 with 80")
		expectEqual(select(2, Profile.buyTrail(profile, 0, "laser")), "BadTrail", "unknown")
		expect(Profile.buyTrail(profile, 0, "bubble"), "buy bubble")
		expectEqual(profile.coins, "20", "paid 60")
		expectEqual(Profile.trailAt("stars").price, "180", "trailAt price is a digit string")
		expect(Profile.equipTrail(profile, "sun"), "equip sun")
		expectEqual(profile.trails.equipped, "sun", "sun on")
		expectEqual(select(2, Profile.equipTrail(profile, "stars")), "NotOwned", "not owned")
		expect(Profile.equipTrail(profile, nil), "none")
		expectEqual(profile.trails.equipped, nil, "no trail")

		expectEqual(select(2, Profile.equipMini(profile, "mini_orbit_jelly")), "NotOwned", "no jelly yet")
		expectEqual(select(2, Profile.equipMini(profile, "mini_nope")), "BadMini", "unknown mini")
		profile.LuckyShop.minis.mini_orbit_jelly = 2
		local okMini, _, mini = Profile.equipMini(profile, "mini_orbit_jelly")
		expect(okMini, "equip jelly")
		expectEqual(Config.species[mini.creatureId].number, 68, "creature 68")
		local rate = Profile.totalRate(profile)
		local snap = Profile.snapshot(profile, 0)
		expectEqual(snap.lucky.minis.mini_orbit_jelly, 2, "lucky.minis")
		expectEqual(snap.lucky.equippedMini, "mini_orbit_jelly", "lucky.equippedMini")
		expectEqual(snap.lucky.secretSeen, false, "secret not seen")
		expectEqual(snap.lucky.charges, 0, "charges")
		expectEqual(snap.lucky.eligible, false, "eligible is false until the policy says yes")
		expectEqual(snap.trails.owned.sun, true, "trails.owned.sun")
		expectEqual(snap.trails.owned.bubble, true, "trails.owned.bubble")
		expectEqual(snap.trails.owned.stars, nil, "stars not owned")
		expectEqual(snap.trails.equipped, nil, "trails.equipped")
		expectEqual(snap.saved, false, "saved defaults to false")
		expectEqual(snap.saveMode, "session", "saveMode default")
		expectEqual(snap.rate, rate, "cosmetics do not change the income")
		expectEqual(snap.luck.normal, Profile.luck(Profile.new(0)).normal, "... or the luck")
		profile.LuckyShop.minis.mini_the_last_whale = 1
		local seen = Profile.snapshot(profile, 0, { eligible = true, saved = true, saveMode = "datastore", products = { slam_1 = { id = 4 } } })
		expectEqual(seen.lucky.secretSeen, true, "secret seen")
		expectEqual(seen.lucky.eligible, true, "eligible from extras")
		expectEqual(seen.lucky.products.slam_1.id, 4, "products from extras")
		expectEqual(seen.saved, true, "saved")
		expectEqual(seen.saveMode, "datastore", "saveMode")
		expect(Profile.equipMini(profile, nil), "no buddy")
		expectEqual(profile.equippedMini, nil, "buddy off")
	end)

	test("cash packs are granted once per purchase id; slam charges and the serial only move as designed", function()
		local profile = Profile.new(0)
		local ok, _, granted = Profile.grantCash(profile, "buy-1", "pack2", 3743927480, "20000")
		expect(ok and granted == true, "first grant")
		expectEqual(profile.coins, "20000", "coins")
		local ok2, _, again = Profile.grantCash(profile, "buy-1", "pack2", 3743927480, "20000")
		expect(ok2 and again == false, "the same purchase is not granted twice")
		expectEqual(profile.coins, "20000", "coins unchanged")
		expectEqual(profile.cashReceipts["buy-1"].coins, "20000", "receipt kept, the amount as a digit string")
		expectEqual((Profile.grantCash(profile, "", "pack2", 1, "5")), false, "empty purchase id")
		expectEqual((Profile.grantCash(profile, "buy-2", "pack2", 1, "0")), false, "no cash")
		expectEqual((Profile.grantCash(profile, "buy-2", "pack2", 1, 20000)), false, "a number is not a grant")
		expectEqual((Profile.grantCash(profile, "buy-2", "pack2", 1, "020")), false, "not canonical")
		expectEqual(profile.coins, "20000", "nothing granted by the refusals")
		-- a grant into a huge balance is exact
		local rich = Profile.new(0)
		Profile.setCoins(rich, 0, ten(39))
		expect(Profile.grantCash(rich, "buy-9", "pack4", 3743927536, "1000000"), "grant into $1Dd")
		expectEqual(rich.coins, BigCash.add(ten(39), "1000000"), "exact at 40 digits")
		expectEqual(Profile.charges(profile), 0, "no charges")
		expect(Profile.setCharges(profile, 3), "preview charges")
		expectEqual(Profile.charges(profile), 3, "three charges")
		Profile.setCharges(profile, 1e9)
		expectEqual(Profile.charges(profile), 9999, "clamped")
		expectEqual(Profile.nextSerial(profile), 1, "first serial")
		expectEqual(Profile.nextSerial(profile), 2, "second serial")
		profile.LuckyShop.last = { serial = 9 }
		expectEqual(Profile.nextSerial(profile), 10, "never at or below the last committed serial")
		-- the Studio reset keeps the purchase history and nothing else
		profile.LuckyShop.receipts.r1 = { key = "slam_3", productId = 5, results = {} }
		Profile.dock(profile, 0, 1, KOI)
		expect(Profile.reset(profile, 5), "reset")
		expectEqual(profile.coins, "0", "coins reset")
		expectEqual(profile.slots[1], false, "tank reset")
		expectEqual(Profile.charges(profile), 0, "charges reset")
		expectEqual(profile.LuckyShop.receipts.r1.productId, 5, "paid-random receipts kept")
		expectEqual(profile.cashReceipts["buy-1"].coins, "20000", "cash receipts kept")
		expectEqual(profile.serial, 10, "serial kept")
		expectEqual(profile.LuckyShop.last.serial, 9, "last boosted result kept")
	end)

	test("restore keeps what was saved, drops what this build does not know, never drops purchase history", function()
		local saved = shopper(1e9)
		expect(Profile.setStrength(saved, 100), "Strength")
		expect(Profile.buyBait(saved, 0, 2) and Profile.buyBait(saved, 0, 3) and Profile.equipBait(saved, 2), "baits")
		saved.stationLevel = 3 -- a station bought before phase 7 (the gym below was saved later: it wins)
		saved.gym = { schema = 1, barId = 5, level = 7, xp = 33 } -- a bought bar, a real level
		saved.chainIndex = 3 -- a chain bought in phase 7: inert data now
		expect(Profile.setCosmic(saved, 0, 2), "Cosmic rank 2")
		saved.bestLanded = 1712513
		saved.paid.chain = { c2 = "100" } -- what phase 7 recorded for it
		saved.milli = 250
		expect(Profile.setPass(saved, 0, "space", true) and Profile.setPass(saved, 0, "rich", true), "passes")
		expect(Profile.dock(saved, 0, 10, TURTLE, { size = "Giant", mutation = "Gilded" }), "slot 10")
		expect(Profile.pin(saved, 0, 10, true), "pin")
		expect(Profile.recordCatch(saved, KOI) and Profile.recordCatch(saved, TURTLE), "journal")
		expect(Profile.buyTrail(saved, 0, "stars"), "trail")
		expect(Profile.setZone(saved, 1), "zone choice")
		saved.LuckyShop.charges = 4
		saved.LuckyShop.minis.mini_orbit_jelly = 1
		saved.LuckyShop.minis.mini_retired = 3
		saved.LuckyShop.receipts.r1 = { key = "slam_3", productId = 5, results = {} }
		saved.LuckyShop.last = { serial = 6, stage = 2, id = MARLIN, tier = "Legendary", multiplier = 100, chargesAfter = 4 }
		saved.equippedMini = "mini_orbit_jelly"
		saved.cashReceipts.c1 = { key = "pack1", productId = 7, coins = "5000" }
		saved.serial = 5
		saved.pendingCatch = { speciesId = PUFF, boosted = false, size = "Large", mutation = "Natural", uid = 77 }
		local coins = saved.coins

		local data = JSON.decode(JSON.encode(saved))
		data.slots[2] = { speciesId = UNKNOWN, pinned = true }
		data.log.Ghost = 5
		data.trails.owned.laser = true
		data.junk = "ignored"
		local p = Profile.restore(data, 50)
		expectEqual(p.strength, 100, "strength")
		expectEqual(p.coins, coins, "coins")
		expectEqual(type(p.coins), "string", "coins is a digit string")
		expectEqual(p.milli, 250, "milli")
		expectEqual(p.schema, 3, "schema")
		expectEqual(p.chainIndex, 3, "the old chain index is kept as inert data")
		expectEqual(p.cosmicStage, 2, "Cosmic rank")
		expectEqual(p.bestLanded, 1712513, "best landed depth")
		expectEqual(p.paid.chain.c2, "100", "what was paid for the chain is kept as inert history")
		expectEqual(p.carry, nil, "no carry")
		expectEqual(p.bait, 2, "equipped bait")
		expectEqual(p.pearl, T.baits[2].luck, "pearl follows the bait")
		expectEqual(p.baits[3], true, "bait 3 owned")
		expectEqual(p.baits[4], nil, "bait 4 not owned")
		expectEqual(p.stationLevel, 3, "a station bought before phase 7 is kept as saved")
		expectEqual(Profile.stationInfo(p).level, 5, "the bar in use is the saved gym's: not the legacy field, not the Strength's tier")
		expectEqual(p.gym.schema, 1, "gym schema")
		expectEqual(p.gym.barId, 5, "the purchased bar")
		expectEqual(p.gym.level, 7, "the training level")
		expectEqual(p.gym.xp, 33, "the XP inside it")
		expectEqual((Profile.reach(p)), 200, "reach = 2 x Strength: the old chain index caps nothing")
		expectEqual(Profile.unlocked(p), 3, "zone 3 by Strength alone")
		expectEqual(p.passes.space, true, "space pass")
		expectEqual(#p.slots, T.slots + 3, "11 slots")
		expectEqual(p.slots[1].speciesId, KOI, "slot 1")
		expectEqual(p.slots[2], false, "an unknown creature is dropped")
		expectEqual(p.slots[10].speciesId, TURTLE, "slot 10")
		expectEqual(p.slots[10].pinned, true, "pin kept")
		expectEqual(p.slots[10].rate, nil, "no frozen rate")
		expectEqual(p.slots[10].size, "Giant", "size kept")
		expectEqual(p.slots[10].mutation, "Gilded", "mutation kept")
		expectEqual(Profile.slotRate(p, 10), "60", "12 x 2.5 x 2, recalculated")
		expectEqual(p.slots[1].size, "Standard", "default size kept")
		expectEqual(p.firstDockDone, true, "firstDockDone")
		expectEqual(p.log[KOI], 1, "journal")
		expectEqual(p.log.Ghost, nil, "unknown journal entry dropped")
		expectEqual(p.catches, 2, "catches")
		expectEqual(p.zoneChoice, 1, "zone choice")
		expectEqual(p.trails.owned.stars, true, "trail")
		expectEqual(p.trails.owned.laser, nil, "unknown trail dropped")
		expectEqual(p.trails.equipped, "stars", "trail equipped")
		expectEqual(p.LuckyShop.charges, 4, "charges")
		expectEqual(p.LuckyShop.minis.mini_orbit_jelly, 1, "mini")
		expectEqual(p.LuckyShop.minis.mini_retired, nil, "unknown mini dropped")
		expectEqual(p.LuckyShop.receipts.r1.productId, 5, "receipts kept")
		expectEqual(p.LuckyShop.last.serial, 6, "last boosted result kept")
		expectEqual(p.equippedMini, "mini_orbit_jelly", "buddy")
		expectEqual(p.cashReceipts.c1.coins, "5000", "cash receipts kept")
		expectEqual(p.serial, 6, "serial is at least the last committed one")
		expectEqual(p.lastAccrue, 50, "the earning clock restarts")
		expectEqual(p.pendingCatch.speciesId, PUFF, "undecided catch kept")
		expectEqual(p.pendingCatch.size, "Large", "its size kept")
		expectEqual(p.pendingCatch.mutation, "Natural", "its mutation kept")
		expect(Profile.isInteger(p.pendingCatch.uid), "it has a uid")
		for i = 1, #p.slots do
			expect(not p.slots[i] or p.slots[i].uid ~= p.pendingCatch.uid, "no slot shares its uid " .. i)
		end
		expectEqual((pcall(Profile.restore, "text", 0)), false, "not a table")
		-- the undecided catch goes into the first empty slot; with a full tank it is released for coins
		local kind, slot, speciesId = Profile.settlePending(p, 50)
		expectEqual(kind, "Docked", "docked")
		expectEqual(slot, 2, "first empty slot")
		expectEqual(speciesId, PUFF, "species")
		expectEqual(p.slots[2].size, "Large", "docked with its size")
		expectEqual(p.pendingCatch, nil, "nothing pending")
		expectEqual(Profile.settlePending(p, 50), nil, "nothing to settle")
		local full = fullProfile()
		full.pendingCatch = { speciesId = PUFF, boosted = true, serial = 1 }
		local kind2, paid = Profile.settlePending(full, 0)
		expectEqual(kind2, "Released", "released")
		expectEqual(paid, "100", "20 x $5")
		expectEqual(full.coins, "100", "cash paid")
	end)

	------------------------------------------------------------------------------------
	-- phase 5: Store (persistence) on an in-memory backend with a JSON round trip
	------------------------------------------------------------------------------------
	test("Store: a profile is created, autosaved, released and loaded again by another server", function()
		local backend = Store.memoryBackend(JSON)
		local a = testStore({ backend = backend, jobId = "job-A" })
		local profile, mode = a.load(7)
		expectEqual(mode, "datastore", "mode")
		expectEqual(Store.key(7), "u_7", "key")
		expectEqual(a.info(7).saved, true, "info.saved")
		expectEqual(a.get(7), profile, "get returns the live table")
		expectEqual(a.load(7), profile, "a second load hands out the same table")
		expect(Profile.dock(profile, 0, 1, KOI), "dock")
		expect(Profile.setCoins(profile, 0, 1234), "coins")
		expect(Profile.setStrength(profile, 100), "strength")
		expectEqual(a.save(7), true, "autosave")
		local doc = backend.docs.u_7
		expectEqual(doc.data.coins, "1234", "stored coins: a digit string")
		expectEqual(doc.data.schema, 3, "stored schema")
		expectEqual(Store.VERSION, 3, "Store.VERSION")
		expectEqual(doc.data.gym.barId, 1, "the gym is saved with the profile")
		expectEqual(doc.data.gym.schema, 1, "stored gym schema")
		expectEqual(doc.lock.job, "job-A", "session lock")
		expectEqual(doc.version, Store.VERSION, "schema version")
		local rev = doc.rev
		profile.coins = "2000"
		expectEqual(a.autosave(0), 1, "one profile due")
		expectEqual(backend.docs.u_7.rev, rev + 1, "rev rises with every write")
		profile.coins = "3000"
		expectEqual(a.release(7), true, "final save")
		expectEqual(backend.docs.u_7.lock, nil, "the lock is given back")
		expectEqual(backend.docs.u_7.data.coins, "3000", "final state stored")
		expectEqual(a.get(7), nil, "gone from this server")
		expectEqual(a.save(7), false, "nothing to save any more")

		local b = testStore({ backend = backend, jobId = "job-B" })
		local again, mode2 = b.load(7)
		expectEqual(mode2, "datastore", "second server")
		expect(again ~= profile, "a new table")
		expectEqual(again.coins, "3000", "coins")
		expectEqual(again.strength, 100, "strength")
		expectEqual(again.slots[1].speciesId, KOI, "tank")
		expectEqual(again.firstDockDone, true, "firstDockDone")
		expectEqual(backend.docs.u_7.lock.job, "job-B", "lock taken")
		expectEqual(b.closeAll(1), true, "shutdown saves everybody")
		expectEqual(backend.docs.u_7.lock, nil, "lock given back at shutdown")
	end)

	test("Store: a profile locked by another server is left alone; a stale lock is taken over", function()
		local now = 1000
		local function time()
			return now
		end
		local backend = Store.memoryBackend(JSON)
		local b = testStore({ backend = backend, jobId = "job-B", time = time })
		local first = b.load(7)
		first.coins = "50"
		expectEqual(b.save(7), true, "job-B saves")
		local c, _, cWarnings = testStore({ backend = backend, jobId = "job-C", time = time })
		local held, heldMode, why = c.load(7)
		expectEqual(heldMode, "session", "not taken")
		expectEqual(why, "Locked", "reason")
		expectEqual(held.coins, "0", "a fresh session-only profile")
		expectEqual(c.canGrant(7), false, "a live server takes no paid grant into an unsaved profile")
		expectEqual((c.atomic(7, function(draft)
			return draft
		end)), nil, "no transaction")
		expectEqual(backend.docs.u_7.lock.job, "job-B", "the lock was left alone")
		expectEqual(#cWarnings, 1, "one warning")
		-- the other server died: its lock goes stale
		now = now + Store.STALE_SECONDS + 1
		local d = testStore({ backend = backend, jobId = "job-D", time = time })
		local taken, takenMode = d.load(7)
		expectEqual(takenMode, "datastore", "stale lock taken")
		expectEqual(taken.coins, "50", "its data")
		expectEqual(backend.docs.u_7.lock.job, "job-D", "new owner")
		-- job-B is still alive after all: its next write notices and stops saving for that player
		first.coins = "999"
		expectEqual(b.save(7), false, "no write without the lock")
		expectEqual(b.info(7).mode, "session", "job-B stopped saving")
		expectEqual(b.info(7).reason, "LockLost", "reason")
		expectEqual(backend.docs.u_7.data.coins, "50", "job-D's copy is untouched")
	end)

	test("Store.atomic: isolated draft, commit only on durable success, nil and errors abort", function()
		local store, backend = testStore()
		local live = store.load(9)
		local seen = nil
		local saved = store.atomic(9, function(draft)
			seen = draft
			draft.coins = "500"
			return draft
		end)
		expect(seen ~= nil and seen ~= live, "the transform works on a draft, never on the live profile")
		expectEqual(saved.coins, "500", "the saved profile is returned")
		expect(saved ~= live, "as a copy")
		expectEqual(live.coins, "500", "the live table is updated in place")
		expectEqual(store.get(9), live, "same live table")
		expectEqual(backend.docs.u_9.data.coins, "500", "stored")
		local result, reason = store.atomic(9, function(draft)
			draft.coins = "9999"
			return nil
		end)
		expectEqual(result, nil, "nil aborts")
		expectEqual(reason, "Declined", "reason")
		expectEqual(live.coins, "500", "nothing visible")
		expectEqual(backend.docs.u_9.data.coins, "500", "nothing stored")
		local result2, reason2 = store.atomic(9, function()
			error("boom", 0)
		end)
		expectEqual(result2, nil, "an error aborts")
		expectEqual(reason2, "TransformError", "reason")
		backend.fail = "before"
		local result3, reason3 = store.atomic(9, function(draft)
			draft.coins = "700"
			return draft
		end)
		expectEqual(result3, nil, "a failed save commits nothing")
		expectEqual(reason3, "SaveFailed", "reason")
		expectEqual(live.coins, "500", "live unchanged")
		backend.fail = nil
		-- a save whose answer is lost is confirmed by reading the store back
		backend.fail = "after"
		local result4 = store.atomic(9, function(draft)
			draft.coins = "800"
			return draft
		end)
		backend.fail = nil
		expect(result4 ~= nil, "confirmed")
		expectEqual(live.coins, "800", "committed once")
		expectEqual(select(2, store.atomic(123, function(draft)
			return draft
		end)), "NoProfile", "unknown player")
	end)

	test("Store: gameplay that arrives while an atomic write is in flight waits for it and is not lost", function()
		local store, backend = testStore()
		local live = store.load(11)
		live.coins = "10"
		local inFlight = nil
		backend.hook = function()
			inFlight = coroutine.running()
			coroutine.yield() -- the write is on its way to the data store
		end
		local saved = nil
		task.spawn(function()
			saved = store.atomic(11, function(draft)
				draft.LuckyShop.charges = draft.LuckyShop.charges + 3
				return draft
			end)
		end)
		expect(inFlight ~= nil, "the write is in flight")
		backend.hook = nil
		expectEqual(store.info(11).held, true, "gameplay is held")
		local order = {}
		-- a remote handler (it goes through whenIdle) earns 5 coins meanwhile
		store.whenIdle(11, function()
			live.coins = BigCash.add(live.coins, "5")
			table.insert(order, "gameplay")
		end)
		expectEqual(live.coins, "10", "held: not run on the profile the transaction copied")
		-- a second transaction queues behind the first
		local second = nil
		task.spawn(function()
			second = store.atomic(11, function(draft)
				draft.coins = BigCash.add(draft.coins, "100")
				table.insert(order, "second")
				return draft
			end)
		end)
		expectEqual(second, nil, "the second transaction waits")
		task.spawn(inFlight) -- the data store answers
		expect(saved ~= nil, "first transaction committed")
		expectEqual(saved.LuckyShop.charges, 3, "its result")
		expect(second ~= nil, "second transaction committed")
		expectEqual(order[1], "gameplay", "held gameplay ran before the next transaction took its draft")
		expectEqual(live.LuckyShop.charges, 3, "charges kept")
		expectEqual(live.coins, "115", "10 + 5 (held gameplay) + 100 (second transaction): nothing lost")
		expectEqual(backend.docs.u_11.data.coins, "115", "and stored")
		expectEqual(store.info(11).held, false, "gate open again")
		local ran = false
		store.whenIdle(11, function()
			ran = true
		end)
		expectEqual(ran, true, "whenIdle runs at once when nothing is in flight")
	end)

	test("Store: without a data store profiles are session-only, it warns once, paid writes only in Studio", function()
		local live, _, warnings = testStore({ sessionOnly = true, isStudio = false })
		local p, mode, reason = live.load(1)
		expectEqual(mode, "session", "mode")
		expectEqual(reason, "NoDataStore", "reason")
		live.load(2)
		live.load(3)
		expectEqual(#warnings, 1, "one warning for the whole server, not one per player")
		expectEqual(live.sessionOnly(), true, "sessionOnly")
		expectEqual(live.info(1).saved, false, "not saved")
		expectEqual(live.info(1).mode, "session", "info.mode")
		expectEqual(live.canGrant(1), false, "live server: no paid grant without the data store")
		local r, why = live.atomic(1, function(draft)
			draft.coins = "5"
			return draft
		end)
		expectEqual(r, nil, "no transaction")
		expectEqual(why, "NotSaved", "reason")
		expectEqual(p.coins, "0", "nothing granted")
		p.coins = "12" -- ordinary gameplay still works on the session profile
		expectEqual(live.get(1).coins, "12", "gameplay goes on")
		expectEqual(live.save(1), false, "nothing to save to")
		expectEqual(live.autosave(0), 0, "autosave has nothing to do")
		expectEqual(live.release(1), true, "release is quiet")
		expectEqual(live.closeAll(1), true, "shutdown is quiet")
		expectEqual(#warnings, 1, "still one warning")

		-- Studio: the same fallback takes paid writes so the owner can test them
		local studio, _, studioWarnings = testStore({ sessionOnly = true, isStudio = true })
		local q = studio.load(1)
		expectEqual(studio.canGrant(1), true, "Studio may grant")
		local saved = studio.atomic(1, function(draft)
			draft.coins = "5"
			return draft
		end)
		expectEqual(saved.coins, "5", "transaction result")
		expectEqual(q.coins, "5", "live profile updated in place")
		expectEqual((studio.atomic(1, function()
			return nil
		end)), nil, "nil still aborts")
		expectEqual(q.coins, "5", "unchanged by the abort")
		expectEqual(#studioWarnings, 1, "one warning")

		-- a data store that cannot be reached from Studio (no API access): fall back at the first
		-- load, warn once, never ask again
		local broken = Store.memoryBackend(JSON)
		broken.fail = "before"
		local s3, _, w3 = testStore({ backend = broken, isStudio = true })
		local _, m3, r3 = s3.load(1)
		expectEqual(m3, "session", "fallback")
		expectEqual(r3, "NoApiAccess", "reason")
		s3.load(2)
		s3.load(3)
		expectEqual(#w3, 1, "one warning")
		expectEqual(broken.calls, 1, "the data store is not asked again")
		expectEqual(s3.canGrant(2), true, "Studio may still grant")

		-- a live server whose load fails: that player plays unsaved and takes no paid grant
		local down = Store.memoryBackend(JSON)
		down.fail = "before"
		local s4 = testStore({ backend = down, isStudio = false })
		local _, m4, r4 = s4.load(1)
		expectEqual(m4, "session", "session")
		expectEqual(r4, "LoadFailed", "reason")
		expectEqual(s4.canGrant(1), false, "no paid grant")
		expectEqual(down.docs.u_1, nil, "nothing written")
	end)

	------------------------------------------------------------------------------------
	-- phase 5: the Lucky Shop kit's Spec, on the game's Store, Profile and adapter
	------------------------------------------------------------------------------------
	test("kit: products with id 0 cannot be offered; target prices; duplicate product ids are refused", function()
		local world = kitWorld()
		local keys = { "pearl_1", "pearl_3", "pearl_10", "slam_1", "slam_3", "slam_10" }
		local zero = {}
		for _, key in ipairs(keys) do
			local spec = world.products[key]
			zero[key] = { id = 0, targetRobux = spec.targetRobux, kind = spec.kind, count = spec.count }
		end
		local disabled = LuckyShopServer.new(world.adapter, zero)
		disabled.players, disabled.policy = world.players, world.policy
		for i, key in ipairs(keys) do
			expectEqual(disabled:Offer(world.player, key, 2, 2), nil, key .. " with id 0")
			expectEqual(LuckyProducts[key].targetRobux, ({ 50, 150, 500, 9, 25, 50 })[i], key .. " target price")
		end
		expectEqual(disabled:Receipt({ PlayerId = 41, ProductId = 0, PurchaseId = "x" }), nil, "id 0 is nobody's receipt")
		zero.slam_3.id = 5
		zero.slam_10.id = 5
		expectEqual((pcall(LuckyShopServer.new, world.adapter, zero)), false, "duplicate ids")
		expectEqual((pcall(LuckyShopServer.new, { atomic = quiet }, zero)), false, "an incomplete adapter")
		expectEqual(world.shop:Offer(world.player, "nope", 2, 2), nil, "unknown key")
	end)

	test("kit: offers carry the real tables; a blocked, missing or failing policy and a departed player fail closed", function()
		local world = kitWorld()
		local pearl = world.shop:Offer(world.player, "pearl_3", 2, 2)
		expectEqual(pearl.productId, 2, "productId")
		expectEqual(pearl.count, 3, "count")
		expectEqual(pearl.kind, "pearl", "kind")
		expectEqual(pearl.perOpen.total, 100, "pearl pool")
		expectEqual(pearl.perOpen.outcomes[6].percent, 1, "the Secret Mini Buddy is 1%")
		-- zone 2 at the Coral gate with the Worm: normal luck 4.6
		local slam = world.shop:Offer(world.player, "slam_1", 2, 4.6)
		expectEqual(slam.stage, 2, "stage")
		expectNear(slam.regular.multiplier, 4.6, 1e-12, "regular")
		expectNear(slam.perfect.multiplier, 6.9, 1e-12, "perfect")
		expectNear(slam.boosted.multiplier, 460, 1e-9, "boosted = x 100")
		expectEqual(Config.species[slam.boosted.outcomes[6].id].number, 12, "zone 2 Secret")
		expect(slam.boosted.outcomes[6].percent > slam.perfect.outcomes[6].percent, "boosted beats a Perfect")
		expectEqual(world.shop:Eligible(world.player), true, "eligible")
		expectEqual(world.shop:Eligible(nil), false, "no player")
		for _, mode in ipairs({ "block", "empty", "error", "depart" }) do
			world.mode = mode
			expectEqual(world.shop:Offer(world.player, "slam_1", 2, 2), nil, "offer under " .. mode)
			world.current = world.player
			expectEqual(world.receipt(3, "held"), PENDING, "receipt under " .. mode)
			expectEqual(world.charges(), 0, "no charges under " .. mode)
			expectEqual(next(world.profile.LuckyShop.minis), nil, "no minis under " .. mode)
			expectEqual(next(world.profile.LuckyShop.receipts), nil, "no receipt saved under " .. mode)
			world.current = world.player
		end
		-- the same purchase is granted as soon as the policy allows it again
		world.mode = "allow"
		expectEqual(world.receipt(3, "held"), GRANTED, "granted later")
		expectEqual(world.profile.LuckyShop.minis.mini_the_last_whale, 10, "ten openings")
	end)

	test("kit: receipts: unknown product, malformed, missing player, lost save, lost acknowledgement, repeats", function()
		local world = kitWorld()
		local receipt = world.receipt
		local bucket = world.profile.LuckyShop
		expectEqual(receipt(88, "unknown"), nil, "an unknown product is left to the other handlers")
		expectEqual(receipt(3, ""), PENDING, "empty purchase id")
		expectEqual(world.shop:Receipt({ PlayerId = 0, ProductId = 3, PurchaseId = "p" }), PENDING, "player id 0")
		expectEqual(world.shop:Receipt({ PlayerId = 42, ProductId = 3, PurchaseId = "p" }), PENDING, "another player")
		world.current = nil
		expectEqual(receipt(1, "missing"), PENDING, "the player is not in the server")
		world.current = world.player
		-- the save fails before it lands: nothing granted, the receipt stays pending
		world.backend.fail = "before"
		expectEqual(receipt(1, "a"), PENDING, "save unavailable")
		expectEqual(next(world.profile.LuckyShop.minis), nil, "nothing granted")
		-- the save lands, its answer is lost and the store cannot be read back: still pending ...
		world.backend.fail = "after"
		world.backend.failRead = true
		expectEqual(receipt(1, "a"), PENDING, "acknowledgement lost")
		expectEqual(world.backend.docs.u_41.data.LuckyShop.minis.mini_the_last_whale, 1, "... although the store has the grant")
		-- ... and the next delivery finds it there: granted once, the same saved result
		world.backend.fail = nil
		world.backend.failRead = false
		local decision, record = receipt(1, "a")
		expectEqual(decision, GRANTED, "redelivery")
		expectEqual(record.results[1], "mini_the_last_whale", "the saved result")
		expectEqual(world.profile.LuckyShop.minis.mini_the_last_whale, 1, "granted exactly once")
		expectEqual(receipt(2, "a"), PENDING, "the same purchase id under another product is never acknowledged")
		expectEqual(receipt(2, "p3"), GRANTED, "pearl x3")
		expectEqual(receipt(3, "p10"), GRANTED, "pearl x10")
		expectEqual(world.profile.LuckyShop.minis.mini_the_last_whale, 14, "1 + 3 + 10")
		expectEqual(receipt(4, "s1"), GRANTED, "slam x1")
		expectEqual(receipt(5, "s3"), GRANTED, "slam x3")
		expectEqual(receipt(6, "s10"), GRANTED, "slam x10")
		local again, saved = receipt(6, "s10")
		expectEqual(again, GRANTED, "a repeated receipt is acknowledged again")
		expectEqual(saved.key, "slam_10", "with its saved record")
		expectEqual(world.charges(), 14, "1 + 3 + 10: the repeat granted nothing")
		expectEqual(world.backend.docs.u_41.data.LuckyShop.charges, 14, "stored")
		expectEqual(world.backend.docs.u_41.data.LuckyShop.receipts.s10.productId, 6, "the receipt is saved with the grant")
		-- a restricted player: an already saved purchase is acknowledged again, a new grant waits
		world.mode = "block"
		expectEqual(receipt(6, "s10"), GRANTED, "old purchase under a restriction")
		expectEqual(receipt(5, "s4"), PENDING, "new purchase under a restriction")
		expectEqual(world.charges(), 14, "no new charges")
		-- spending is closed too; the saved charges stay
		world.approve(1)
		local result, reason = world.shop:CommitSlam(world.player, 1)
		expectEqual(result, nil, "no slam under a restriction")
		expectEqual(reason, "Unavailable", "reason")
		expectEqual(world.charges(), 14, "charges stay saved")
		expect(bucket ~= nil, "bucket")
	end)

	test("kit: three charges -> spend one -> two remain; replaying the serial returns the saved catch, no second spend", function()
		local world = kitWorld()
		local profile = world.profile
		expect(Profile.setStrength(profile, 25), "reach the Coral Kingdom (zone 2) at 50 m")
		expectEqual(Profile.unlocked(profile), 2, "Strength alone reaches the Coral Kingdom: nothing to own")
		expectEqual(world.receipt(5, "s3"), GRANTED, "slam x3")
		expectEqual(world.charges(), 3, "three charges")
		local serial = Profile.nextSerial(profile)
		world.approve(serial)
		local result, reason = world.shop:CommitSlam(world.player, serial)
		expect(result ~= nil, "committed: " .. tostring(reason))
		expectEqual(Config.species[result.id].number, 12, "the rarest of zone 2 (U just under 1)")
		expectEqual(result.stage, 2, "stage")
		expectEqual(result.serial, serial, "serial")
		expectEqual(result.multiplier, 100, "multiplier")
		expectEqual(result.chargesAfter, 2, "chargesAfter")
		expectNear(result.luck, 460, 1e-9, "Worm 1 x depth luck 4.6 x 100")
		expectEqual(result.depth, 50, "depth")
		expectEqual(world.charges(), 2, "two remain")
		expectEqual(profile.log[result.id], 1, "the catch is in the journal")
		expectEqual(profile.catches, 1, "one catch")
		expectEqual(profile.pendingCatch.speciesId, result.id, "the catch waits for its decision")
		expectEqual(profile.pendingCatch.serial, serial, "with its serial")
		expectEqual(profile.pendingCatch.boosted, true, "boosted")
		expectEqual(world.backend.docs.u_41.data.LuckyShop.charges, 2, "catch and debit are stored together")
		expectEqual(world.backend.docs.u_41.data.pendingCatch.speciesId, result.id, "stored catch")
		-- the same serial again (a retry after a timeout): the saved result, nothing spent
		local again = world.shop:CommitSlam(world.player, serial)
		expectEqual(again.id, result.id, "replay")
		expectEqual(again.chargesAfter, 2, "replay chargesAfter")
		expectEqual(world.charges(), 2, "still two")
		expectEqual(profile.catches, 1, "still one catch")
		world.settle()
		expectEqual(profile.pendingCatch, nil, "settled")
		expectEqual(world.shop:CommitSlam(world.player, serial).id, result.id, "the replay still works after the attempt is over")
		expectEqual(world.charges(), 2, "and still spends nothing")
	end)

	test("kit: no accepted manual attempt, no spend: ordinary and auto lifts, wrong serial, refused catch, failed save", function()
		local world = kitWorld()
		local profile = world.profile
		expectEqual(world.receipt(5, "s3"), GRANTED, "slam x3")
		local function refused(label)
			local result, reason = world.shop:CommitSlam(world.player, 1)
			expectEqual(result, nil, label)
			expectEqual(world.charges(), 3, label .. ": charges")
			expectEqual(profile.catches, 0, label .. ": catches")
			expectEqual(profile.pendingCatch, nil, label .. ": pending catch")
			expectEqual(world.backend.docs.u_41.data.LuckyShop.charges, 3, label .. ": stored charges")
			return reason
		end
		-- an ordinary or AUTO lift is charging: it has no boosted attempt at all
		world.session.state = "Charging"
		world.session.boost = nil
		refused("ordinary / auto lift")
		-- a boosted charge that Release has not committed (cancelled, timed out, auto-released)
		world.session.boost = { serial = 1, committing = false }
		refused("not released by the player")
		-- the serial of another attempt
		world.approve(2)
		refused("another attempt's serial")
		-- not charging (the attempt was interrupted)
		world.approve(1)
		world.session.state = "Idle"
		refused("interrupted attempt")
		-- the player object is gone
		world.approve(1)
		world.player.Parent = nil
		refused("player gone")
		world.player.Parent = true
		-- not in the server any more
		world.current = nil
		expectEqual(refused("departed"), "Unavailable", "departed: reason")
		world.current = world.player
		-- invalid serials never reach the store
		expectEqual(select(2, world.shop:CommitSlam(world.player, 0)), "InvalidAttempt", "serial 0")
		expectEqual(select(2, world.shop:CommitSlam(world.player, 1.5)), "InvalidAttempt", "serial 1.5")
		expectEqual(select(2, world.shop:CommitSlam(world.player, "1")), "InvalidAttempt", "serial as text")
		-- the catch cannot be applied (another catch is still undecided): catch AND spend are cancelled
		profile.pendingCatch = { speciesId = KOI, boosted = false }
		local result = world.shop:CommitSlam(world.player, 1)
		expectEqual(result, nil, "refused catch")
		expectEqual(world.charges(), 3, "refused catch: charges")
		expectEqual(profile.catches, 0, "refused catch: catches")
		profile.pendingCatch = nil
		-- the save fails: nothing spent, nothing caught
		world.backend.fail = "before"
		refused("save unavailable")
		world.backend.fail = nil
		-- the save lands but its answer is lost: the SAME serial is asked again and returns the saved
		-- catch; one charge spent in total
		world.backend.fail = "after"
		world.backend.failRead = true
		expectEqual(world.shop:CommitSlam(world.player, 1), nil, "unconfirmed")
		world.backend.fail = nil
		world.backend.failRead = false
		local landed = world.shop:CommitSlam(world.player, 1)
		expect(landed ~= nil, "the retry finds the saved catch")
		expectEqual(landed.chargesAfter, 2, "chargesAfter")
		expectEqual(world.charges(), 2, "exactly one charge spent")
		expectEqual(profile.catches, 1, "exactly one catch")
		expectEqual(profile.log[landed.id], 1, "in the journal once")
		expectEqual(profile.pendingCatch.serial, 1, "waiting for its decision")
	end)

	test("kit: 14 charges give 14 confirmed catches; a stale serial and an empty balance are refused", function()
		local world = kitWorld()
		local profile = world.profile
		expect(Profile.setStrength(profile, 300000), "reach the Cosmic Ocean (zone 12)")
		expectEqual(Profile.unlocked(profile), 12, "Strength alone reaches the Cosmic Ocean: nothing to own")
		expectEqual(world.receipt(4, "s1"), GRANTED, "slam x1")
		expectEqual(world.receipt(5, "s3"), GRANTED, "slam x3")
		expectEqual(world.receipt(6, "s10"), GRANTED, "slam x10")
		local secret = Config.creatures[ZONES[12].id][6].id
		for serial = 1, 14 do
			world.approve(serial)
			local result = world.shop:CommitSlam(world.player, serial)
			expect(result ~= nil, "slam " .. serial)
			expectEqual(result.id, secret, "slam " .. serial .. " catch")
			expectEqual(result.stage, 12, "stage")
			expectEqual(result.chargesAfter, 14 - serial, "chargesAfter " .. serial)
			world.settle()
		end
		world.approve(15)
		expectEqual(world.shop:CommitSlam(world.player, 1), nil, "a stale serial")
		expectEqual(world.shop:CommitSlam(world.player, 15), nil, "no charges left")
		expectEqual(world.charges(), 0, "all spent")
		expectEqual(profile.catches, 14, "14 catches")
		expectEqual(profile.log[secret], 14, "14 in the journal")
		expectEqual(profile.pendingCatch, nil, "nothing pending")
	end)

	test("a paid slam rolls at the lift's own luck x 100 with one uniform U; the saved result says so", function()
		local world = kitWorld()
		local profile = world.profile
		expectEqual(world.receipt(6, "s10"), GRANTED, "slam x10")
		-- the Shallows at 10 m with the Worm: 1.72 x 100 = 172
		for serial, U in ipairs({ 0.01, 0.04, 0.5, 0.95, 0.9995 }) do
			world.U = U
			world.approve(serial)
			local result = world.shop:CommitSlam(world.player, serial)
			expect(result ~= nil, "slam at U " .. U)
			local pool = LuckyOdds.Slam(1, CatchMath.normalLuck(1, 10), false, true)
			expectNear(result.luck, 172, 1e-9, "luck")
			expectNear(result.luck, pool.multiplier, 1e-9, "luck = the pool's multiplier")
			expectEqual(result.id, LuckyOdds.Roll(pool, U).id, "the catch is LuckyOdds.Roll on that pool at U " .. U)
			expectEqual(result.tierIndex, CatchMath.rollTier(U, result.luck), "same tier as CatchMath.rollTier")
			expectNear(result.percent, CatchMath.odds(1, pool.multiplier)[result.tierIndex].percent, 1e-9, "percent = the displayed odds")
			expectEqual(result.multiplier, 100, "multiplier")
			world.settle()
		end
		-- the best bait at the deepest dive: 30 x 44.2 x 100 is capped at 100000
		expect(Profile.setCoins(profile, 0, 1e12), "coins")
		for i = 2, #T.baits do
			expect(Profile.buyBait(profile, 0, i), "bait " .. i)
		end
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "max Strength")
		expectEqual(Profile.unlocked(profile), 12, "Strength alone reaches the Cosmic Ocean: nothing to own")
		world.U = 0.5
		world.approve(6)
		local deep = world.shop:CommitSlam(world.player, 6)
		expectEqual(deep.luck, 100000, "boosted cap")
		expectEqual(deep.stage, 12, "zone 12")
		expectEqual(world.charges(), 4, "six spent")
	end)

	------------------------------------------------------------------------------------
	-- phase 7 (exact cash, the kit's depth and slam fixtures, the Cosmic rank tests, variants,
	-- migration, the bouncing meter): these tests live in the child module `Phase7`, because one
	-- script holds at most 200,000 characters. They run here, with the same `test` and helpers.
	------------------------------------------------------------------------------------
	local phase7 = script:FindFirstChild("Phase7")
	local loaded, body = false, "the child module Tests.Phase7 is missing"
	if phase7 then
		loaded, body = pcall(require, phase7)
	end
	if loaded and type(body) == "function" then
		body({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash, Profile = Profile, Store = Store,
			LiftService = LiftService, T = T, LEVELS = LEVELS, ZONES = ZONES,
			KOI = KOI, FOX = FOX, PUFF = PUFF, TURTLE = TURTLE, MARLIN = MARLIN, TITAN = TITAN, UNKNOWN = UNKNOWN,
			profileWith = profileWith, testStore = testStore, JSON = JSON, cash = cash, ten = ten,
			Strength = Strength, BARS = BARS, GymSession = GymSession, gymOn = gymOn, train = train, shopper = shopper,
		})
	else
		test("the phase 7 tests are present and load (Tests.Phase7)", function()
			error(tostring(body), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 8 (the manual gym and the free depth: the brief's acceptance checks, the kit's own
	-- checks on the real profile, the gym migration): the child module `Phase8`, run the same way.
	------------------------------------------------------------------------------------
	local phase8 = script:FindFirstChild("Phase8")
	local loaded8, body8 = false, "the child module Tests.Phase8 is missing"
	if phase8 then
		loaded8, body8 = pcall(require, phase8)
	end
	if loaded8 and type(body8) == "function" then
		body8({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash, Profile = Profile, Store = Store,
			T = T, LEVELS = LEVELS, ZONES = ZONES, KOI = KOI,
			profileWith = profileWith, testStore = testStore, JSON = JSON, cash = cash, ten = ten,
			Strength = Strength, BARS = BARS, GymSession = GymSession, gymOn = gymOn, train = train,
		})
	else
		test("the phase 8 tests are present and load (Tests.Phase8)", function()
			error(tostring(body8), 0)
		end)
	end


	local summary = TAG .. passed .. " passed, " .. failed .. " failed"
	if failed > 0 then
		warn(summary)
	else
		print(summary)
	end
	return passed, failed
end

return run
