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
-- (phase 20) the expansion switch of the folder these modules run in: NSP() equally likely species per
-- biome (6 off, 9 on); POOL(zoneId) = the species a lift there rolls in (Config.poolOf)
local function NSP()
	return if Config.expansionEnabled() then 9 else 6
end
local function POOL(zoneId)
	return Config.poolOf(zoneId)
end
-- (phase 28) Beyond Cosmic: 22 zones. ORIGINAL = the 12 biomes before it (six species with a legacy
-- order, the Expansion 01 switch); a Beyond Cosmic biome always rolls its nine (NSPZ(stage)).
local ORIGINAL = 12
local function NSPZ(stage)
	return if stage > ORIGINAL then 9 else NSP()
end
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

-- the first zone's six creatures in rarity order: $1, $2, $5, $12, $32 and $125 per second (phase 12: the Ocean-Economy kit's base rates)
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

-- `count` complete reps on the profile's OWN bar through the kit's session: one Start at 0 s, then one
-- rep per scheduler tick, a tick every 1.5 s of the supplied clock (a rep takes 0.6 s). `mult` = 1 | 2 (default: what the profile's passes give).
-- (Phase 12: each of these reps is worth Strength.pace = 2/5 of the bar's kit rep, the fifths are carried in profile.gym: 5 reps = 2 kit reps.)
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

-- (phase 17) The stand-in generator of ONE attempt: what LuckyShopServer / BaitService get instead
-- of Random.new in these tests (CatchMath.resolve hands it the pool it draws in). `w` holds the
-- knobs. The draws of a catch, in the order they are made:
--   species 1..6       the queue w.species, else w.S; when neither is set: the SAME index as the
--                      rarity drawn next (the tests written before phase 17, where a zone's
--                      creature index was its rarity, keep their fish)
--   rarity 1..total    the queue w.rarities / w.R (a tier index: its first ticket), else the queue
--                      w.rarityTickets (exact tickets), else from w.U as before: ceil(U x total)
--   size, mutation     the queue w.variants = { sizeU, mutationU, .. }, else w.V (0.5 = Standard / Natural)
--   earnings roll      the queue w.yieldTickets, else w.Y, else w.yieldTicket, else 1 (= 100 %)
local function attemptRandom(w)
	return function(seed, chances, attempt)
		local onlyYield = type(attempt) == "table" and attempt.kind == "Tutorial" -- (the tutorial gift draws ONE ticket: its earnings roll)
		w.seeds = w.seeds or {}
		table.insert(w.seeds, seed)
		local function take(queue)
			if type(w[queue]) == "table" and #w[queue] > 0 then
				return table.remove(w[queue], 1)
			end
			return nil
		end
		local rarityTicket, rarityIndex = nil, nil
		if type(chances) == "table" and type(chances.rarity) == "table" then
			local rows, total = chances.rarity.outcomes, chances.rarity.total
			local wanted = take("rarities") or w.R
			if wanted ~= nil then
				local before = 0
				for i = 1, wanted - 1 do
					before += rows[i].weight
				end
				rarityTicket, rarityIndex = before + 1, wanted
			else
				local exact = take("rarityTickets")
				if exact == nil then
					exact = math.clamp(math.ceil((tonumber(w.U) or 0.5) * total), 1, total)
				end
				rarityTicket = exact
				local run = 0
				for i, row in ipairs(rows) do
					run += row.weight
					if exact <= run then
						rarityIndex = i
						break
					end
				end
			end
		end
		local small, speciesDrawn, rarityDrawn = 0, false, false
		local generator = {}
		function generator:NextInteger(low, high)
			w.draws = (w.draws or 0) + 1
			if type(chances) == "table" and low == 1 and high == chances.total and small == 0 and not speciesDrawn then
				speciesDrawn = true
				return take("species") or w.S or rarityIndex or 1
			end
			if type(chances) == "table" and low == 1 and high == chances.rarity.total and not rarityDrawn then
				rarityDrawn = true
				return rarityTicket
			end
			small += 1
			if small <= 2 and not onlyYield then
				local U = take("variants") or w.V or 0.5
				return math.clamp(math.floor(U * high) + 1, low, high)
			end
			return take("yieldTickets") or w.Y or w.yieldTicket or 1
		end
		function generator:NextNumber()
			return tonumber(w.U) or 0.5
		end
		return generator
	end
end

-- The Lucky Shop kit's test world (Server/Tests/Mocks.luau + Spec.luau), on the game's real parts:
-- one player (UserId 41), a switchable policy service, a Store on a memory backend, the game's
-- real adapter (LiftService.newAdapter) and a LuckyShopServer with the test product ids 1..6.
--   world.mode     "allow" | "block" | "empty" | "error" | "depart"   (the policy answer)
--   world.current  the player object the Players service finds (nil = not in the server)
--   world.U        the rarity every catch draws, as a share 0..1 of the rarity tickets (default: just
--                  under 1 = Secret; the species follows the rarity's index unless world.S says
--                  otherwise: see attemptRandom above)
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
	shop.random = attemptRandom(world) -- (phase 17) what a paid slam is resolved with
	world.shop = shop
	world.players = players
	world.policy = policy

	function world.receipt(productId, purchaseId)
		return shop:Receipt({ PlayerId = 41, ProductId = productId, PurchaseId = purchaseId })
	end
	function world.approve(serial)
		world.session.state = "Charging"
		-- (phase 17) the attempt carries its private seed (commitBoosted fixes it at Begin); size, mutation
		-- and the earnings roll are the kit's tickets, drawn from it inside the one resolve path
		world.session.boost = { serial = serial, committing = true, rollSeed = 1000 + serial }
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

	test("the rarity draw: the first and the last ticket of every rarity at L = 2, 3, 5, 7.5, 24, 81 and 100 (66,000 / 24,000 / 8,000 L / 1,800 L / 199 L / L, doubled to whole tickets)", function()
		local weights = { 66000, 24000, 8000, 1800, 199, 1 }
		for _, luck in ipairs({ 2, 3, 5, 7.5, 24, 81, 100 }) do
			local pool = LuckyOdds.Pool(3, luck)
			expectEqual(pool.rarity.total, 180000 + 20000 * luck, "rarity total at L " .. luck)
			local before = 0
			for i, name in ipairs(T.tierNames) do
				local w = 2 * weights[i] * (i >= 3 and luck or 1)
				expectEqual(pool.rarity.outcomes[i].weight, w, name .. " tickets at L " .. luck)
				expectEqual(w % 1, 0, "whole tickets")
				expectEqual(LuckyOdds.Pick(pool.rarity, before + 1).tier, name, "first ticket of " .. name)
				expectEqual(LuckyOdds.Pick(pool.rarity, before + w).tier, name, "last ticket of " .. name)
				if i < 6 then
					expectEqual(LuckyOdds.Pick(pool.rarity, before + w + 1).tier, T.tierNames[i + 1], "one past " .. name)
				end
				before = before + w
			end
			expectEqual(before, pool.rarity.total, "the tickets add up")
			expect(not pcall(LuckyOdds.Pick, pool.rarity, 0), "ticket 0")
			expect(not pcall(LuckyOdds.Pick, pool.rarity, pool.rarity.total + 1), "one past the last ticket")
			expect(not pcall(LuckyOdds.Pick, pool.rarity, 1.5), "half a ticket")
		end
		-- commons never vanish, however lucky the dive
		expectEqual(CatchMath.tierOdds(44.2)[1] > 0.10, true, "Common is still above 10% at 44.2x")
	end)

	test("the species draw: six tickets, one species each, 1 in 6 in every biome at every luck (2, 7.5, 81, 100); luck changes only the rarity table", function()
		for stage, zone in ipairs(ZONES) do
			for _, luck in ipairs({ 2, 7.5, 81, 100 }) do
				local pool = LuckyOdds.Pool(stage, luck)
				local n = NSPZ(stage) -- (phase 28) nine in every Beyond Cosmic biome
				expectEqual(pool.total, n, "six tickets (nine with the expansion)")
				expectEqual(#pool.outcomes, n, "six species (nine with the expansion)")
				for ticket = 1, n do
					local row = LuckyOdds.Pick(pool, ticket)
					expectEqual(row.id, POOL(zone.id)[ticket].id, zone.id .. " ticket " .. ticket)
					expectEqual(row.weight, 1, "weight 1")
					expectNear(row.percent, 100 / n, 1e-12, "1 in 6 (1 in 9 with the expansion)")
					expectEqual(row.tier, nil, "a species has no rarity of its own")
				end
				expect(not pcall(LuckyOdds.Pick, pool, 0) and not pcall(LuckyOdds.Pick, pool, n + 1), "tickets outside 1..6 (1..9)")
			end
		end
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
		expectEqual(CatchMath.depthLuck(10), 1, "depthLuck 10 m: retired, 1 at every depth")
		expectEqual(CatchMath.depthLuck(48), 1, "depthLuck 48 m")
		expectNear(CatchMath.depthLuck(-5), 1, 1e-12, "depthLuck negative depth")
		expectEqual(CatchMath.timingLuck(true), 1.5, "timingLuck perfect")
		expectEqual(CatchMath.timingLuck(false), 1, "timingLuck normal")
		expectNear(CatchMath.effectiveLuck(1, 1.5, 1, 1.25), 1.875, 1e-12, "L = 1 x 1.5 x 1 x 1.25")
		expectEqual(CatchMath.effectiveLuck(1, 1, 1, 0.5), 1, "luck floor")
		expectEqual(CatchMath.effectiveLuck(100, 1.5, 10, 2), 1000, "luck cap")
		-- depth luck is retired (phase 9): 1 at every depth, so nothing multiplies luck by depth
		for _, depth in ipairs({ 50, 125, 10000, 500000, 1000000, CatchMath.depthForStrength(Profile.MAX_STRENGTH) }) do
			expectEqual(CatchMath.depthLuck(depth), 1, "depthLuck at " .. depth .. " m")
		end
		expectEqual(CatchMath.baseLuck(false), 2, "base luck")
		expectEqual(CatchMath.baseLuck(true), 5, "base luck with the Aurora Pearl")
		expectEqual(CatchMath.manualLuck(5, 22, true, true), 81, "Aurora + Cosmic Starfruit + Perfect + Feast")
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
		-- (phase 17) a species has no rarity: CatchMath.speciesForTier is gone. Every species has all six
		-- base rates (Cash.baseFor), rising with the rarity; the list order is only the legacy tier.
		expectEqual(CatchMath.speciesForTier, nil, "speciesForTier is gone")
		expectEqual(CatchMath.rollTier, nil, "rollTier is gone")
		for zoneIndex, zone in ipairs(ZONES) do
			if zoneIndex > ORIGINAL then
				-- (phase 28) a Beyond Cosmic species has no legacy tier: all six base rates, rising
				for index, species in ipairs(Config.creatures[zone.id]) do
					expectEqual(species.number, 108 + (zoneIndex - ORIGINAL - 1) * 9 + index, zone.id .. " place " .. index .. " number")
					expectEqual(Cash.legacyTier(species.id), nil, "no legacy tier: " .. species.id)
					expectEqual(Cash.baseFor(species.id), nil, "no tier = no base for a new species")
					local previous = nil
					for tier = 1, 6 do
						local base = Cash.baseFor(species.id, T.tierNames[tier])
						expect(BigCash.valid(base) and (previous == nil or BigCash.compare(base, previous) > 0), species.id .. " base as " .. T.tierNames[tier])
						previous = base
					end
				end
				continue
			end
			for index = 1, CatchMath.tierCount do
				local species = Config.creatures[zone.id][index]
				expect(species ~= nil, "a creature for " .. zone.id .. " place " .. index)
				expectEqual(species.number, (zoneIndex - 1) * 6 + index, zone.id .. " place " .. index .. " number")
				expectEqual(select(2, Cash.legacyTier(species.id)), index, "legacy tier = the old list order")
				local previous = nil
				for tier = 1, 6 do
					local base = Cash.baseFor(species.id, T.tierNames[tier])
					expect(BigCash.valid(base), species.id .. " has a base rate as " .. T.tierNames[tier])
					expectEqual(Cash.baseFor(species.id, tier), base, "a tier index names the same rarity")
					expect(previous == nil or BigCash.compare(base, previous) > 0, "the rarer, the more")
					previous = base
				end
				expectEqual(Cash.baseFor(species.id), Cash.baseFor(species.id, index), "no tier = the legacy tier")
			end
		end
		expectEqual(Cash.baseFor("Nowhere", "Common"), nil, "unknown species")
		expectEqual(Cash.baseFor(KOI, "Mythic"), nil, "unknown rarity")
	end)

	------------------------------------------------------------------------------------
	-- Catalog data as Config serves it
	------------------------------------------------------------------------------------
	test("Config serves the Catalog: 15 levels, 12 zones, 72 creatures (six per zone, index = tier)", function()
		expectEqual(Config.levels, Catalog.levels, "Config.levels is Catalog.levels")
		expectEqual(T.zones, Catalog.zones, "tuning.zones is Catalog.zones")
		expectEqual(#LEVELS, 15, "levels")
		expectEqual(#ZONES, 22, "zones (phase 28: 12 + 10 Beyond Cosmic)")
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
		expectEqual(ZONES[12].id, "Cosmic", "the last original zone")
		expectEqual(ZONES[12].depth, 500000, "the last original zone's depth")
		expectEqual(ZONES[13].id, "Lanternwake", "the first Beyond Cosmic zone")
		expectEqual(ZONES[13].depth, 1000000, "Lanternwake depth")
		expectEqual(ZONES[22].id, "Worldheart", "the last zone")
		expectEqual(ZONES[22].depth, 10000000, "the last zone depth")

		-- (phase 20) Config.species also holds the 36 species of Expansion 01 (Catalog.expansion); the
		-- per-zone lists Config.creatures stay the six
		local count, added, frontier = 0, 0, 0
		for _, rec in pairs(Config.species) do
			count = count + 1
			if rec.frontier == true then
				frontier = frontier + 1
				expect(rec.tier == nil and rec.rate == nil and rec.cube == nil and rec.span == nil, "a frontier species has no legacy columns: " .. rec.id)
			elseif rec.expansion == true then
				added = added + 1
				expect(rec.tier == nil and rec.rate == nil and rec.cube == nil and rec.span == nil, "a new species has no legacy columns: " .. rec.id)
			end
		end
		expectEqual(count, 198, "Config.species holds the 72 catalogue creatures, the 36 of the expansion and the 90 of Beyond Cosmic")
		expectEqual(added, 36, "36 expansion records")
		expectEqual(frontier, 90, "90 Beyond Cosmic records")
		local zoneLists = 0
		for _ in pairs(Config.creatures) do
			zoneLists = zoneLists + 1
		end
		expectEqual(zoneLists, 22, "one creature list per zone")
		for zoneIndex, zone in ipairs(ZONES) do
			local list = Config.creatures[zone.id]
			if zoneIndex > ORIGINAL then
				-- (phase 28) nine Beyond Cosmic species, numbers 109..198 in the kit's order
				expectEqual(#list, 9, "nine creatures in " .. zone.id)
				for i, rec in ipairs(list) do
					local src = Catalog.frontier[(zoneIndex - ORIGINAL - 1) * 9 + i]
					expectEqual(rec.id, src.id, zone.id .. " #" .. i .. " id")
					expectEqual(rec.number, 108 + (zoneIndex - ORIGINAL - 1) * 9 + i, zone.id .. " #" .. i .. " number")
					expectEqual(rec.index, i, zone.id .. " #" .. i .. " index")
					expectEqual(rec.zone, zone.id, zone.id .. " #" .. i .. " zone")
					expectEqual(rec.stage, zoneIndex, zone.id .. " #" .. i .. " stage")
					expectEqual(Config.species[rec.id], rec, zone.id .. " #" .. i .. " is the species record")
				end
				continue
			end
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

	test("tuning: Strength starts at 0, lifts give none, a rep takes 0.6 s on the server's clock, the old tables are gone", function()
		expectEqual(T.startStrength, 0, "startStrength")
		expectEqual(T.strengthPerLift, 0, "strengthPerLift")
		expectEqual(T.training.interval, 0.6, "training interval (the client animation reads it)")
		expectEqual(T.training.interval, Strength.repSeconds, "= the kit's rep time")
		expectEqual(T.training.accept, nil, "no client-timed accept window any more")
		expectEqual(T.training.gain, BARS[1].strength, "training.gain is the free bar's Strength per rep")
		expectEqual(T.training.name, BARS[1].name, "training.name is the free bar")
		expectEqual(T.cash.chainTest, nil, "no chain toggle")
		expectEqual(Config.chainTest, nil, "no Config.chainTest")
		expectEqual(T.rigs, nil, "the phase 2 rigs table is gone")
		expectEqual(Config.levelForStrength, Catalog.levelForStrength, "Config.levelForStrength")
		for id, rec in pairs(Config.species) do
			expectEqual(string.match(id, "^%d%d%d?%-") ~= nil, true, "catalogue id: " .. tostring(id))
			expect(rec.number ~= nil, "catalogue record: " .. tostring(id))
		end
		expectEqual(Profile.MAX_STRENGTH, 5e6, "MAX_STRENGTH")
		expect(Profile.MAX_STRENGTH >= LEVELS[#LEVELS].at, "the preview clamp reaches the top level")
	end)

	------------------------------------------------------------------------------------
	-- Profile
	------------------------------------------------------------------------------------
	test("Profile.new starts at Strength 0, $0, an empty bag, the free bar at level 1, no chain, Cosmic rank 0, every aquarium slot empty", function()
		local profile = Profile.new(100)
		expectEqual(profile.schema, 6, "schema")
		expectEqual(Profile.SCHEMA, 6, "Profile.SCHEMA")
		expectEqual(profile.strength, 0, "strength")
		expectEqual(profile.coins, "0", "coins: a digit string")
		expectEqual(profile.milli, 0, "milli")
		expectEqual(profile.carry, nil, "no float carry any more")
		expectEqual(T.startCoins, "0", "startCoins is a digit string")
		expectEqual(profile.pearl, nil, "no pearl field any more")
		expectEqual(type(profile.bait), "table", "the bag")
		expectEqual(profile.aurora, false, "no Aurora Pearl")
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
		expect(Profile.swap(profile, 10, 1, MARLIN), "swap at t = 10") -- now $34/s (the Marlin earns $32)
		expectEqual(profile.coins, "30", "10 s at $3/s")
		Profile.accrue(profile, 11)
		expectEqual(profile.coins, "64", "then 1 s at $34/s")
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
		expectEqual(titan, "2500", "payout for a $125/s catch")
		expectEqual(Profile.release(profile, 2.5, UNKNOWN), false, "unknown species")
		expectEqual(profile.coins, "2602", "nothing paid for an unknown species")
		-- the specimen's own size and mutation count: Giant x2.5, Prismatic x4 on $5 = $50/s
		expectEqual(Profile.releaseValue(profile, PUFF, { size = "Giant", mutation = "Prismatic" }), "1000", "release value of a Giant Prismatic")
		local _, _, rare = Profile.release(profile, 2.5, PUFF, { size = "Giant", mutation = "Prismatic" })
		expectEqual(rare, "1000", "payout of a Giant Prismatic")
		expectEqual(profile.coins, "3602", "paid in full")
		-- the `rich` pass doubles the tank, not a release
		expect(Profile.setPass(profile, 2.5, "rich", true), "own rich")
		expectEqual(Profile.releaseValue(profile, PUFF), "100", "release value is not doubled by the pass")
	end)

	test("the deepest creatures earn and pay exactly ($125Ud /s each, 39 digits)", function()
		local best = Config.creatures[ZONES[ORIGINAL].id][6] -- (phase 28) the deepest ORIGINAL creature (Cosmic)
		local one = "125" .. string.rep("0", 36)
		expectEqual(Cash.rate(best.id), one, "the top creature's rate")
		expectEqual(Cash.short(one), "$125Ud", "its short label")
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
		expectEqual(paid, "25" .. string.rep("0", 38), "20 s of $125Ud/s = $2.5Dd")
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

	test("training is the kit's session: nothing on Start, one rep per 0.6 s of the server's clock, no Profile.train", function()
		expectEqual(Profile.train, nil, "the client-timed Profile.train is gone")
		expectEqual(Profile.TRAIN_ACCEPT, nil, "and its 1.30 s window")
		expectEqual(Strength.repSeconds, 0.6, "the kit's rep time")
		local profile = profileWith({ KOI })
		local gym = gymOn(profile)
		local state = gym:step(10, "Start", nil, true, 1)
		expectEqual(state.active, true, "training")
		expectEqual(profile.strength, 0, "nothing on Start")
		expectEqual(profile.gym.xp, 0, "no XP on Start")
		expectEqual(gym:step(10.5, "Tick", nil, true, 1), nil, "0.5 s is too early")
		expectEqual(gym:step(10.599, "Tick", nil, true, 1), nil, "0.599 s is too early")
		expectEqual(profile.strength, 0, "strength unchanged")
		local done, event = gym:step(10.6, "Tick", nil, true, 1)
		expectEqual(event, "Rep", "the rep completes at 0.6 s")
		expectEqual(profile.strength, 0, "the first rep on the free bar: 2 fifths of a Strength, no whole point yet")
		expectEqual(profile.gym.carryS, 2, "the 2 fifths are carried in the save")
		expectEqual(done.rep.strength, 0, "the rep says so")
		expectEqual(done.xp, 4, "4 XP: 2/5 of the bar's 10")
		expectEqual(gym:step(10.6, "Tick", nil, true, 1), nil, "the same instant grants nothing more")
		gym:step(13, "Tick", nil, true, 1)
		gym:step(14.5, "Tick", nil, true, 1)
		expectEqual(profile.strength, 1, "strength after 3 reps: 6 fifths = 1, and 1 carried")
		expectEqual(profile.gym.xp, 12, "XP after 3 reps")
		-- a delayed frame completes ONE rep, never a backlog
		gym:step(100, "Tick", nil, true, 1)
		expectEqual(profile.gym.xp, 16, "one rep, not a backlog")
		expectEqual(profile.strength, 1, "4 reps: 8 fifths")
		-- not allowed at the bar (the adapter's canUse: tutorial gate, distance, busy): training
		-- ends and nothing is granted
		local away = gym:step(101.75, "Tick", nil, false, 1)
		expectEqual(away.active, false, "training ended")
		expectEqual(profile.gym.xp, 16, "nothing granted")
		expectEqual(gym:step(200, "Tick", nil, true, 1), nil, "and no timer is left behind")
		expect(not pcall(gym.step, gym, 0 / 0, "Tick", nil, true, 1), "a NaN clock is refused")
		expect(profile.strength == 1 and profile.gym.xp == 16 and profile.gym.carryS == 3, "unchanged by a bad clock")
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
		expectEqual(Profile.repsToLevel(profile), 63, "0 -> 25 on the free bar: 63 reps of 2/5 Strength (62 give 24.8)")
		expect(Profile.setPass(profile, 0, "strong", true), "own strong")
		expectEqual(Profile.repsToLevel(profile), 32, "0 -> 25 with the 2x workout: 4/5 a rep, rounded up")
		expect(Profile.setPass(profile, 0, "strong", false), "no pass again")
		expect(Profile.setStrength(profile, 20), "Strength 20")
		expectEqual(Profile.repsToLevel(profile), 13, "20 -> 25")
		expect(Profile.setStrength(profile, 24), "Strength 24")
		expectEqual(Profile.repsToLevel(profile), 3, "24 -> 25")
		profile.gym.carryS = 3
		expectEqual(Profile.repsToLevel(profile), 1, "24 and 3 fifths -> 25: the saved carry counts")
		profile.gym.carryS = 0
		expect(Profile.setStrength(profile, 25), "Strength 25")
		expectEqual(Profile.repsToLevel(profile), 150, "25 -> 85 on the free bar (60 kit reps): the bar did not change by itself")
		expect(Profile.setStation(profile, 2), "own bar 2")
		expectEqual(Profile.repsToLevel(profile), 75, "25 -> 85 on bar 2 (30 kit reps)")
		expect(Profile.setStrength(profile, 82), "Strength 82")
		expectEqual(Profile.repsToLevel(profile), 4, "82 -> 85 on bar 2 rounds up")
		expect(Profile.setStation(profile, 4), "own bar 4")
		expect(Profile.setStrength(profile, 25), "Strength 25 again")
		expectEqual(Profile.repsToLevel(profile), 38, "25 -> 85 on bar 4 (4 per kit rep)")
		expect(Profile.setStation(profile, 15), "own bar 15")
		expect(Profile.setStrength(profile, 750000), "Strength 750,000")
		expectEqual(Profile.repsToLevel(profile), math.ceil(850000 * 5 / (640 * 2)), "slam tier 14 -> 15 on the top bar (256 Strength a rep)")
		expect(Profile.setStrength(profile, 1599999), "one short of the top slam bar")
		expectEqual(Profile.repsToLevel(profile), 1, "one rep")
		expect(Profile.setStrength(profile, 1600000), "the top slam bar")
		expectEqual(Profile.repsToLevel(profile), nil, "the top slam bar has no next")
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "past the top")
		expectEqual(Profile.repsToLevel(profile), nil, "past the top")
		-- to any Strength
		local walker = Profile.new(0)
		expectEqual(Profile.repsToStrength(walker, 250000), 625000, "the free bar: 5 reps per 2 Strength, all the way to 500,000 m")
		expectEqual(Profile.repsToStrength(walker, 100), 250, "250 reps (100 kit reps) to 200 m")
		expect(Profile.setStation(walker, 15), "the top bar")
		expectEqual(Profile.repsToStrength(walker, 250000), 977, "the top bar: 977 reps of 256")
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
		local state = train(profile, 62)
		expectEqual(profile.strength, 24, "strength after 62 reps (24.8)")
		expectEqual(state.strengthGain, 1, "1 Strength per kit rep")
		expectEqual(Profile.slamLevel(profile.strength), 1, "still slam tier 1")
		train(profile, 1)
		expectEqual(profile.strength, 25, "strength after 63 reps (the carry went through a new session)")
		expectEqual(Profile.slamLevel(profile.strength), 2, "the 63rd rep reaches slam tier 2")
		expectEqual(Profile.stationInfo(profile).level, 1, "the pull-up bar did not follow: no purchase")
		expectEqual(profile.gym.barId, 1, "saved bar unchanged")
		state = train(profile, 2)
		expectEqual(profile.strength, 26, "65 reps = 26 kit reps: still 1 a kit rep")
		expectEqual(state.barName, "Driftwood Dock", "on Driftwood Dock")
		-- 65 reps x 4 XP = 260: level 1 took 120, level 2 holds 140 of 200
		expectEqual(profile.gym.level, 2, "level 2")
		expectEqual(profile.gym.xp, 140, "140 XP inside level 2")
		expectEqual(state.needed, 200, "level 2 needs 200")
		-- overflow is kept: bar 2 gives 28 fifths of XP a rep = 5 and 3 fifths; 118 + 5 = 123 crosses
		-- 120 and carries 3 into level 2; the fifths wait in the save
		local carry = profileWith({ KOI })
		expect(Profile.setStation(carry, 2), "bar 2")
		carry.gym.xp = 118
		state = train(carry, 1)
		expectEqual(carry.gym.level, 2, "level 2 reached")
		expectEqual(carry.gym.xp, 3, "3 XP carried over")
		expectEqual(carry.strength, 0, "bar 2: 4 fifths of a Strength, no whole point yet")
		expect(carry.gym.carryS == 4 and carry.gym.carryX == 3, "the fifths are saved: 4 of Strength, 3 of XP")
		state = train(carry, 1)
		expect(carry.strength == 1 and carry.gym.xp == 9, "the next rep (a new session): 8 fifths = +1 Strength, 31 fifths = +6 XP")
		expect(carry.gym.carryS == 3 and carry.gym.carryX == 1 and state.rep.strength == 1 and state.rep.xp == 6, "and the rest is carried again")
		-- the carry loop is exact at any level (Strength.complete, one whole kit rep):
		local s, level, xp = Strength.complete(10, 123456, Strength.needed(123456) - 1, 15, 2)
		expectEqual(level, 123457, "level 123,457 follows 123,456")
		expectEqual(xp, 5599, "5,600 XP - 1 carried")
		expectEqual(s, 10 + 1280, "Strength of the doubled top bar")
		-- the preview tool owns a bar without touching Strength; a rep there gives that bar's gains
		expect(Profile.setStation(profile, 14), "preview bar 14")
		expectEqual(profile.strength, 26, "Strength untouched by the bar")
		state = train(profile, 1)
		expectEqual(state.strengthGain, 335, "bar 14: 335 Strength per kit rep")
		expectEqual(state.xpGain, 1750, "bar 14: 1,750 XP per kit rep")
		expectEqual(profile.strength, 26 + 134, "strength after the big rep: 2/5 of 335 = 134")
		expect(state.rep.xp == 700 and profile.gym.level == 5 and profile.gym.xp == 0, "140 + 700 XP: levels 2, 3 and 4 filled exactly, level 5 at 0")
		expectEqual(state.rep.levels, 3, "three levels in one rep")
	end)

	------------------------------------------------------------------------------------
	-- Zones
	------------------------------------------------------------------------------------
	test("zones unlock by depth: the deepest zone whose depth the dive reaches", function()
		expectEqual(Profile.zoneCount(), 22, "zoneCount")
		expectEqual(Profile.zoneIndexForDepth(0), 1, "0 m")
		expectEqual(Profile.zoneIndexForDepth(10), 1, "10 m")
		expectEqual(Profile.zoneIndexForDepth(49.9), 1, "49.9 m")
		expectEqual(Profile.zoneIndexForDepth(50), 2, "50 m")
		expectEqual(Profile.zoneIndexForDepth(199), 2, "199 m")
		expectEqual(Profile.zoneIndexForDepth(200), 3, "200 m")
		expectEqual(Profile.zoneIndexForDepth(499999), 11, "499,999 m")
		expectEqual(Profile.zoneIndexForDepth(500000), 12, "500,000 m")
		expectEqual(Profile.zoneIndexForDepth(999999), 12, "999,999 m (phase 28)")
		expectEqual(Profile.zoneIndexForDepth(1000000), 13, "1,000,000 m: Lanternwake")
		expectEqual(Profile.zoneIndexForDepth(9999999), 21, "9,999,999 m")
		expectEqual(Profile.zoneIndexForDepth(10000000), 22, "10,000,000 m: The Worldheart")
		expectEqual(Profile.zoneIndexForDepth(1e9), 22, "deeper than everything")
		expectEqual(Profile.zoneIndexForDepth(-5), 1, "negative depth")
		expectEqual(Profile.zoneIndexForDepth(0 / 0), 1, "NaN depth")
		expectEqual(Profile.zonesUnlocked(0), 1, "Strength 0 (10 m)")
		expectEqual(Profile.zonesUnlocked(24), 1, "Strength 24 (48 m)")
		expectEqual(Profile.zonesUnlocked(25), 2, "Strength 25 (50 m)")
		expectEqual(Profile.zonesUnlocked(99), 2, "Strength 99")
		expectEqual(Profile.zonesUnlocked(100), 3, "Strength 100 (200 m)")
		expectEqual(Profile.zonesUnlocked(Profile.MAX_STRENGTH), 22, "the preview clamp (10,000,000 m)")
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
		expectEqual(Profile.zoneAt(23), nil, "zoneAt past the end")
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
		expectEqual(nextZone.reps, 63, "reps on the free bar (2/5 Strength each)")
		expect(Profile.setStrength(profile, 24), "Strength 24")
		expectEqual(Profile.nextZone(profile).reps, 3, "one Strength short: 3 reps")
		-- strong enough: zone 2 is open at once, with $0 and nothing bought
		expect(Profile.setStrength(profile, 25), "Strength 25")
		expectEqual(profile.coins, "0", "no cash")
		expectEqual(Profile.unlocked(profile), 2, "the Coral Kingdom is open")
		nextZone = Profile.nextZone(profile)
		expectEqual(nextZone.index, 3, "after the Coral Kingdom")
		expectEqual(nextZone.strength, 100, "Strength for 200 m")
		expectEqual(nextZone.reps, 188, "25 -> 100 on the free bar (75 kit reps, rounded up)")
		expect(Profile.setPass(profile, 0, "strong", true), "own strong")
		expectEqual(Profile.nextZone(profile).reps, 94, "25 -> 100 at 2 per kit rep, rounded up")
		expect(Profile.setStation(profile, 3), "own bar 3 (preview)")
		expectEqual(Profile.nextZone(profile).reps, 32, "25 -> 100 at 6 per kit rep, rounded up")
		expect(Profile.setStrength(profile, 250000), "Strength 250,000")
		expectEqual(Profile.nextZone(profile).index, 13, "(phase 28) Lanternwake after the Cosmic Ocean")
		expectEqual(Profile.nextZone(profile).strength, 500000, "Strength for 1,000,000 m")
		expect(Profile.setStrength(profile, 5000000), "Strength 5,000,000")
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
		for label, bad in pairs({ zero = 0, past = 23, fraction = 1.5, text = "2", nan = 0 / 0, inf = math.huge, negative = -1, flag = true }) do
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
		expectEqual(snap.pearl, 2, "pearl = luck.normal: the base, 2")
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
		expectEqual(snap.repsToGate, 63, "repsToGate = reps on the owned bar to the next slam bar")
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
		expectEqual(snap.nextStation.price, "250", "nextStation.price: a digit string")
		expectEqual(snap.nextStation.strength, 2, "nextStation.strength")
		expectEqual(snap.nextStation.xp, 14, "nextStation.xp")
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
		expectEqual(snap.gym.next.price, "250", "gym.next.price")
		expectEqual(snap.gym.next.strength, 2, "gym.next.strength")
		expectEqual(snap.gym.next.xp, 14, "gym.next.xp")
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
		expectEqual(snap.cosmic.next.price, "25" .. string.rep("0", 39), "cosmic.next.price ($25Dd)")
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
		expectEqual(snap.nextZone.reps, 63, "nextZone.reps on the free bar")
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
		expectEqual(snap.repsToGate, 313, "repsToGate on the free bar: 100 -> 225 at 2/5 a rep")
		expectEqual(snap.rawDepth, 200, "rawDepth")
		expectEqual(snap.chain, nil, "there is no chain in the snapshot")
		expectEqual(snap.gate.name, LEVELS[4].slam, "gate name")
		expectEqual(snap.gate.depth, 450, "gate depth")
		expectEqual(snap.nextStation.level, 2, "nextStation.level")
		expectEqual(snap.nextStation.price, "250", "nextStation.price")
		expectEqual(snap.nextStation.at, nil, "no Strength threshold")
		expectEqual(snap.slam.tier, 3, "slam.tier")
		expectEqual(snap.slam.name, LEVELS[3].slam, "slam.name")
		expectEqual(snap.slam.at, 85, "slam.at")
		expectEqual(snap.slam.nextAt, 225, "slam.nextAt")
		expectEqual(snap.nextZone.index, 4, "nextZone is beyond the deepest unlocked zone, not the chosen one")
		expectEqual(snap.nextZone.strength, 250, "nextZone.strength")
		expectEqual(snap.nextZone.reps, 375, "nextZone.reps on the free bar: 100 -> 250")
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
		expectEqual(top.zonesUnlocked, 22, "every zone unlocked")
		expectEqual(top.zone.id, ZONES[22].id, "the last zone")
		expectEqual(top.nextZone, nil, "no next zone")
	end)

	------------------------------------------------------------------------------------
	-- Shop: baits and pull-up stations
	------------------------------------------------------------------------------------
	test("shop catalogue: baits are ordered and priced in digit strings; the 20 pull-up bars (phase 30: + the Frontier-Gym five) carry the kits' exact prices and gains", function()
		-- the old 5-rung ladder is inert data; the shop sells the 12 foods of the Bait-Market kit
		expectEqual(Profile.foodCount(), 22, "foodCount (phase 28: 12 + 10 Beyond Cosmic)")
		local previous = nil
		for i = 1, 22 do
			local food = Profile.foodAt(i)
			expect(type(food.id) == "string" and Profile.foodAt(food.id).index == i, "food id: " .. i)
			expect(BigCash.valid(food.price) and food.price == Cash.Income.bait[food.id], "food price is Income.bait: " .. i)
			expectEqual(food.permanent, true, "a bait is permanent: " .. i)
			expectEqual(food.uses, nil, "no uses, no portions: " .. i)
			expectEqual(food.depth, ZONES[i].depth, "unlock depth = the zone's entry depth: " .. i)
			if previous then
				expect(BigCash.compare(food.price, previous.price) > 0 and food.bonus > previous.bonus, "prices and bonuses rise: " .. i)
			end
			previous = food
		end
		expectEqual(Profile.foodAt(0), nil, "foodAt 0")
		expectEqual(Profile.foodAt(23), nil, "foodAt past the end")
		expectEqual(Profile.foodAt("worm"), nil, "foodAt unknown id")

		expectEqual(Profile.stationCount(), 20, "stationCount (phase 30: 15 + the five Frontier-Gym bars)")
		expectEqual(#BARS, 20, "20 bars")
		-- (phase 30) the Frontier-Gym kit's Balance/Bar-catalog.csv, to the digit
		for i, row in ipairs({
			{ 16, "Lantern Orchard", "2" .. string.rep("0", 42), 1000, 4300 },
			{ 17, "Thunder Hive", "2" .. string.rep("0", 46), 1450, 6100 },
			{ 18, "Jade Carousel", "2" .. string.rep("0", 50), 2050, 8500 },
			{ 19, "Aurora Clockwork", "2" .. string.rep("0", 54), 2750, 11300 },
			{ 20, "Worldheart Bloom", "2" .. string.rep("0", 58), 3600, 14600 },
		}) do
			local station = Profile.stationAt(row[1])
			expect(station and station.id == row[1] and station.name == row[2], "Frontier bar " .. row[1])
			expect(station.price == row[3] and BigCash.valid(station.price), "Frontier price, exact digits " .. row[1])
			expect(station.strength == row[4] and station.xp == row[5], "Frontier gains " .. row[1])
			expect(BigCash.compare(station.price, BARS[row[1] - 1].price) > 0 and station.strength > BARS[row[1] - 1].strength and station.xp > BARS[row[1] - 1].xp, "price and gains rise " .. row[1])
			expectEqual(station.at, nil, "no depth or Strength gate " .. row[1])
		end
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
			expectEqual(station.xp, ({ 10, 14, 20, 28, 40, 58, 85, 125, 190, 290, 450, 700, 1100, 1750, 2800 })[i], "XP per kit rep: the kit's Data/Bars.csv " .. i)
			expectEqual(station.strength, ({ 1, 2, 3, 4, 5, 7, 10, 15, 23, 35, 58, 106, 185, 335, 640 })[i], "Strength per kit rep: the kit's Data/Bars.csv " .. i)
			if i > 1 then
				expect(BigCash.compare(bar.price, BARS[i - 1].price) > 0, "bar prices rise " .. i)
				expect(bar.strength > BARS[i - 1].strength, "Strength per rep rises " .. i)
				expect(bar.xp > BARS[i - 1].xp, "XP per rep rises " .. i)
			end
		end
		expectEqual(Profile.stationAt(1).price, "0", "the first bar is free")
		expectEqual(Profile.stationAt(2).price, "250", "Coral Cove costs $250")
		expectEqual(Profile.stationAt(15).price, "5" .. string.rep("0", 41), "Prism Sovereign costs $500Dd")
		expectEqual(Profile.stationAt(15).strength, 640, "and gives 640 Strength per kit rep")
		for _, trail in ipairs(T.trails) do
			expect(BigCash.valid(trail.price), "trail price is a canonical digit string: " .. trail.id)
		end
		expectEqual(T.baits[2].price, "40", "Shrimp")
		expectEqual(T.baits[5].price, "75000", "Golden Lure")
		expectEqual(Profile.stationAt(21), nil, "stationAt past the end")
		expectEqual(Profile.stationAt(0), nil, "stationAt 0")
		expectEqual(Profile.stationAt("2"), nil, "stationAt string")
		-- the phase 2 names still work
		expectEqual(Profile.rigCount(), 20, "rigCount")
		expectEqual(Profile.rigAt(20).name, BARS[20].name, "rigAt name")
		expectEqual(Profile.rigAt(21), nil, "rigAt past the end")
		expectEqual(Profile.buyRig, Profile.buyStation, "buyRig is buyStation")
		expectEqual(Profile.rigInfo, Profile.stationInfo, "rigInfo is stationInfo")
		expectEqual(Profile.nextRig, Profile.nextStation, "nextRig is nextStation")
	end)

	test("a new profile has an empty bag, a bare chain and the free pull-up bar at level 1, XP 0", function()
		local profile = Profile.new(0)
		expectEqual(type(profile.bait), "table", "the bag")
		expectEqual(profile.stationLevel, nil, "no legacy station level")
		expectEqual(profile.gym.schema, 1, "gym.schema")
		expectEqual(profile.gym.barId, 1, "gym.barId: Driftwood Dock")
		expectEqual(profile.gym.level, 1, "gym.level")
		expectEqual(profile.gym.xp, 0, "gym.xp")
		expectEqual(profile.bait.version, 2, "the bag is the kit's version 2")
		expectEqual(next(profile.bait.owned), nil, "an empty bag: nothing owned")
		expectEqual(profile.bait.stock, nil, "no stock table any more")
		expectEqual(profile.bait.equipped, nil, "a bare chain")
		expectEqual(profile.bait.feast, false, "Feast switched off")
		local bait = Profile.baitInfo(profile)
		expectEqual(bait.index, 0, "bait index (kept for old readers)")
		expectEqual(bait.id, nil, "no food")
		expectEqual(bait.name, "Bare chain", "bait name")
		expectEqual(bait.luck, 2, "bare luck = the base")
		expectEqual(Profile.baitIndex(profile), 0, "catalogue index 0 = bare")
		expectEqual(Profile.baitUnlocked(profile, "bread_bite"), true, "Bread Bite is unlocked from the start")
		expectEqual(Profile.baitUnlocked(profile, "reef_shrimp"), false, "Reef Shrimp needs a landing at 50 m")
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
		expectEqual(nextStation.price, "250", "the next bar's one exact price")
		expectEqual(nextStation.at, nil, "no Strength threshold")
		expectEqual(nextStation.reps, nil, "no reps lead to it")
		expectEqual(nextStation.strength, 2, "next bar Strength per rep")
		expectEqual(nextStation.xp, 14, "next bar XP per kit rep")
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

	test("the old bait ladder is gone: Profile.buyBait / equipBait answer Gone, charge nothing and change nothing", function()
		local profile = shopper("1000000")
		local before = HttpService:JSONEncode(profile)
		for index = 1, 5 do
			local ok, reason = Profile.buyBait(profile, 0, index)
			expectEqual(ok, false, "buyBait " .. index)
			expectEqual(reason, "Gone", "buyBait reason " .. index)
			ok, reason = Profile.equipBait(profile, index)
			expectEqual(ok, false, "equipBait " .. index)
			expectEqual(reason, "Gone", "equipBait reason " .. index)
		end
		expectEqual(HttpService:JSONEncode(profile), before, "nothing changed")
		expectEqual(profile.coins, "1000000", "nothing charged")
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
			expectEqual(nextStation.price, "250", "its one exact price " .. i)
			expectEqual(nextStation.at, nil, "no Strength threshold " .. i)
			expectEqual(nextStation.reps, nil, "no reps lead to it " .. i)
		end
		-- nor does the training level, however high
		expect(Profile.setGymLevel(profile, 500), "level 500")
		expectEqual(Profile.stationInfo(profile).level, 1, "level 500 on the free bar")
		expectEqual(Profile.snapshot(profile, 0).gym.barId, 1, "the snapshot agrees")
		expectEqual(profile.coins, ten(12), "still nothing charged")
	end)

	test("training is the kit's pace on the OWNED bar: 378 reps of 2/5 on the free bar give 151 Strength (the old 151 reps to Cosmic are gone); the 2x workout doubles both gains once", function()
		local profile = profileWith({ KOI })
		for rep = 1, 378 do
			local state = train(profile, 1)
			local want = math.floor(rep * 2 / 5) -- every rep carries 2 fifths; a new session each time: the carry is in the profile
			expectEqual(profile.strength, want, "strength after rep " .. rep)
			expectEqual(state.strengthGain, 1, "gain per kit rep at rep " .. rep)
			expectEqual(state.reach, 2 * want, "reach after rep " .. rep)
			if rep == 63 then
				expectEqual(Profile.slamLevel(profile.strength), 2, "63 reps reach the second SLAM bar")
				expectEqual(profile.gym.barId, 1, "and leave the pull-up bar alone")
			end
		end
		expectEqual(profile.strength, 151, "378 reps: 151 Strength (not 255,100)")
		expectEqual(profile.gym.barId, 1, "still Driftwood Dock")
		expectEqual(Profile.unlocked(profile), 3, "302 m: Kelp Forest, with no purchase")
		expectEqual(CatchMath.depthForStrength(profile.strength), 302, "302 m of reach")
		expectEqual(CatchMath.depthForStrength(255100), 510200, "510,200 m of reach at 255,100 Strength")
		expectEqual(CatchMath.depthForStrength(255100 + 1e6), 2 * (255100 + 1e6), "the depth is not capped")
		-- 378 reps x 4 XP = 1512 XP: 120 + 200 + 280 + 360 + 440 = 1400 -> level 6 with 112 XP
		expectEqual(profile.gym.level, 6, "level after 378 reps")
		expectEqual(profile.gym.xp, 112, "XP inside level 6")
		-- the 2x workout doubles both gains, once
		local strong = profileWith({ KOI })
		expect(Profile.setPass(strong, 0, "strong", true), "own strong")
		local state = train(strong, 195) -- = 78 kit reps
		expectEqual(state.strengthGain, 2, "2 Strength per kit rep")
		expectEqual(state.xpGain, 20, "20 XP per kit rep")
		expectEqual(strong.strength, 156, "195 doubled reps (78 kit reps): 156 Strength")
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
		expectEqual(Profile.stationInfo(profile).level, #BARS, "clamped high (the last bar, 20)")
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
		expect(pcall(Strength.needed, Profile.MAX_GYM_LEVEL) and pcall(gymOn, profile), "the kit's level curve is exact at the clamp: the gym works there")
		expectEqual(Profile.snapshot(profile, 0).gym.needed, Strength.needed(Profile.MAX_GYM_LEVEL), "and the snapshot shows its XP target")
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
		expectEqual(fresh.bait.index, 0, "bait.index (kept for old readers)")
		expectEqual(fresh.bait.id, nil, "bait.id: a bare chain")
		expectEqual(fresh.bait.name, "Bare chain", "bait.name")
		expectEqual(fresh.bait.luck, 2, "bait.luck = luck.normal")
		expectEqual(fresh.pearl, fresh.luck.normal, "pearl = luck.normal")
		expectEqual(fresh.baitsOwned, nil, "baitsOwned is gone")
		expectEqual(fresh.nextBait, nil, "nextBait is gone")
		expectEqual(#fresh.baitShop.items, 22, "the 22 foods")
		expectEqual(fresh.aurora.owned, false, "aurora.owned")
		expectEqual(fresh.aurora.price, "500", "aurora.price")
		expectEqual(fresh.station.level, 1, "station.level = the owned bar")
		expectEqual(fresh.station.name, BARS[1].name, "station.name")
		expectEqual(fresh.station.xp, BARS[1].xp, "station.xp = XP per rep")
		expectEqual(fresh.station.gain, BARS[1].strength, "station.gain = Strength per rep")
		expectEqual(fresh.rig.tier, 1, "rig.tier")
		expectEqual(fresh.rig.name, BARS[1].name, "rig.name")
		expectEqual(fresh.rig.gain, BARS[1].strength, "rig.gain")
		expectEqual(fresh.nextRig.tier, 2, "nextRig.tier")
		expectEqual(fresh.nextRig.name, BARS[2].name, "nextRig.name")
		expectEqual(fresh.nextRig.price, "250", "nextRig.price: the exact digit string")
		expectEqual(fresh.nextRig.at, nil, "no Strength threshold: a bar is bought")
		expectEqual(fresh.nextRig.reps, nil, "no reps lead to a bar")
		expectEqual(fresh.coins, "1000000000000", "coins: a digit string")
		expectEqual(type(fresh.baitShop.items[1].price), "string", "a food price is a digit string")
		expectEqual(fresh.nextRig.strength, BARS[2].strength, "nextRig.strength")
		expectEqual(fresh.nextRig.xp, BARS[2].xp, "nextRig.xp")
		expectEqual(fresh.repsToGate, 63, "repsToGate on the free bar: 63 reps of 2/5 Strength")

		expectEqual(fresh.bait.version, 2, "bait.version")
		expectEqual(fresh.bait.equipped, nil, "bait.equipped: a bare chain")
		expectEqual(next(fresh.bait.owned), nil, "bait.owned: nothing yet")
		expectEqual(fresh.bait.feast, false, "bait.feast: the saved preference")
		expectEqual(fresh.baitShop.portions, nil, "baitShop.portions is gone")
		for i, row in ipairs(fresh.baitShop.items) do
			expectEqual(row.stock, nil, "no stock on a row: " .. i)
			expectEqual(row.uses, nil, "no uses on a row: " .. i)
			expectEqual(row.permanent, true, "permanent: " .. i)
			expectEqual(row.owned, false, "not owned yet: " .. i)
			expectEqual(row.equipped, false, "not equipped: " .. i)
			expectEqual(row.unlocked, i == 1, "only Bread Bite is unlocked at 0 m: " .. i)
		end
		expect(Profile.setStock(profile, "bread_bite", 5), "own Bread Bite (preview)")
		profile.bait.equipped = "bread_bite"
		expect(Profile.setStrength(profile, LEVELS[2].at), "Strength 25: the slam bar moves, the pull-up bar does not")
		expectEqual(Profile.snapshot(profile, 0).station.level, 1, "still the free bar, with $1T in the wallet")
		expect(Profile.setStation(profile, 2), "own bar 2 (preview)")
		local coins = profile.coins
		local snap = Profile.snapshot(profile, 0)
		expectEqual(snap.bait.id, "bread_bite", "equipped food")
		expectEqual(snap.bait.name, "Bread Bite", "equipped food name")
		expectEqual(snap.baitShop.equipped, "bread_bite", "baitShop.equipped")
		expectEqual(snap.baitShop.items[1].owned, true, "baitShop row: owned")
		expectEqual(snap.baitShop.items[1].equipped, true, "baitShop row: equipped")
		expectEqual(snap.bait.equipped, "bread_bite", "bait.equipped")
		expectEqual(snap.bait.owned.bread_bite, true, "bait.owned")
		expect(snap.bait.owned ~= profile.bait.owned, "bait.owned is a copy")
		expectEqual(snap.pearl, 2, "not eligible (no extras): the food adds nothing")
		expectEqual(Profile.snapshot(profile, 0, { baitEligible = true }).pearl, 3, "eligible: base 2 + Bread Bite 1")
		expectEqual(snap.station.level, 2, "bar 2")
		expectEqual(snap.station.xp, BARS[2].xp, "bar 2: XP per rep")
		expectEqual(snap.rig.tier, 2, "rig tier 2")
		expectEqual(snap.rig.gain, BARS[2].strength, "rig gain: Strength per rep")
		expectEqual(snap.nextStation.level, 3, "next bar")
		expectEqual(snap.nextRig.tier, 3, "next rig")
		expectEqual(snap.repsToGate, 75, "repsToGate on bar 2: 25 -> 85 at 4/5 per rep")
		expectEqual(snap.coins, coins, "coins")
		expect(snap.baitShop.items ~= nil and snap.baitShop ~= profile.bait, "baitShop is a copy")
		expectEqual(profile.coins, coins, "snapshot did not change the coins")
		expectEqual(profile.bait.equipped, "bread_bite", "snapshot did not change the bag")

		expect(Profile.setStation(profile, #BARS), "own the top bar (preview)")
		expect(Profile.setStrength(profile, LEVELS[#LEVELS].at), "Strength for the top slam bar")
		local top = Profile.snapshot(profile, 0)
		expectEqual(top.nextBait, nil, "no nextBait field")
		expectEqual(top.nextStation, nil, "no next bar")
		expectEqual(top.nextRig, nil, "no next rig")
		expectEqual(top.gym.next, nil, "no next bar in the gym table")
		expectEqual(top.baitsOwned, nil, "no baitsOwned field")
		expectEqual(top.station.level, #BARS, "top bar (phase 30: 20)")
		expectEqual(top.station.name, BARS[#BARS].name, "top bar name")
		expectEqual(top.rig.tier, #BARS, "top rig")
		expectEqual(top.repsToGate, nil, "no next slam bar at the top")
	end)

	------------------------------------------------------------------------------------
	-- phase 5: one luck formula (LuckyOdds; CatchMath wraps it)
	------------------------------------------------------------------------------------
	test("LuckyOdds roster is the Catalog and the kit's DepthPools: 12 zones x 6 species with this game's ids; a pool = six equal species and its own rarity table", function()
		expectEqual(LuckyOdds.stages, 22, "stages")
		for stage, zone in ipairs(ZONES) do
			expectEqual(LuckyOdds.StageOf(zone.id), stage, "StageOf " .. zone.id)
			for _, luck in ipairs({ 2, 3, 7.5, 100 }) do
				local pool = LuckyOdds.Pool(stage, luck)
				expectEqual(#pool.outcomes, NSPZ(stage), "six species (nine with the expansion)")
				expectEqual(pool.total, NSPZ(stage), "six species tickets (nine with the expansion)")
				expectEqual(pool.stage, stage, "stage")
				local speciesSum = 0
				for i, row in ipairs(pool.outcomes) do
					local species = POOL(zone.id)[i]
					expectEqual(row.id, species.id, zone.id .. " species " .. i .. " id")
					expectEqual(row.kitId, Cash.kitId[species.id], zone.id .. " species " .. i .. " kit id")
					expectEqual(row.kitId, Cash.Pools.pool(stage, Config.expansionEnabled())[i].id, "the same roster as the kit's DepthPools")
					expectEqual(row.name, species.name, zone.id .. " species " .. i .. " name")
					expectEqual(row.weight, 1, "every species weighs 1")
					speciesSum = speciesSum + row.percent
				end
				expectNear(speciesSum, 100, 1e-9, "species percent sum")
				expectEqual(#pool.rarity.outcomes, 6, "six rarities")
				local sum, upper = 0, 0
				for i, row in ipairs(pool.rarity.outcomes) do
					expectEqual(row.tier, T.tierNames[i], "tier name")
					expectEqual(row.tierIndex, i, "tierIndex")
					expectEqual(row.weight, 2 * T.tierWeights[i] * (i >= 3 and luck or 1), "weight (doubled to whole tickets)")
					expectEqual(row.basePerSecond, Cash.Pools.zones[stage].byTier[row.tier], "the biome's base rate at that rarity")
					upper = upper + row.weight
					sum = sum + row.percent
				end
				expectNear(sum, 100, 1e-9, "percent sum")
				expectEqual(upper, pool.rarity.total, "total")
				expectEqual(pool.multiplier, luck, "multiplier")
				local variants = LuckyOdds.Variants(pool)
				expectEqual(#variants.outcomes, 6 * NSPZ(stage), "36 species x rarity pairs (54 with the expansion)")
				expectEqual(variants.total, NSPZ(stage) * pool.rarity.total, "variant total")
			end
		end
		expectEqual((pcall(LuckyOdds.Slam, 23, 2, false, true)), false, "zone 23 does not exist")
		expectEqual((pcall(LuckyOdds.Slam, 1, 0.5, false, false)), false, "only the 2x or 5x base luck")
		expectEqual((pcall(LuckyOdds.Slam, 1, 24, false, false)), false, "a bait bonus goes through Bait, never through Slam")
		expectEqual((pcall(LuckyOdds.Pool, 1, 1.72)), false, "a luck that gives no whole tickets is refused")
		expectEqual(LuckyOdds.Roll, nil, "the one-U roll among rarity-ordered species is gone")
		expectEqual(LuckyOdds.TierFor, nil, "... and so is TierFor")
		expectEqual(Config.species[LuckyOdds.Pool(2, 2).outcomes[6].id].number, 12, "zone 2's sixth species is creature 12")
	end)

	test("one formula: CatchMath.tierOdds / odds and the LuckyOdds pools agree exactly", function()
		local lucks = { 1, 1.5, 2, 3, 5, 7.5, 24, 40.5, 81, 100 }
		for _, luck in ipairs(lucks) do
			local odds = CatchMath.tierOdds(luck)
			local pool = CatchMath.odds(3, luck)
			local byId = CatchMath.odds(ZONES[3].id, luck)
			local direct = LuckyOdds.Pool(3, luck)
			expectEqual(#pool.rarity.outcomes, 6, "six rarities")
			for i = 1, 6 do
				expectNear(pool.rarity.outcomes[i].percent, 100 * odds[i], 1e-9, "rarity percent = 100 x tierOdds at L " .. luck)
				expectEqual(pool.rarity.outcomes[i].percent, direct.rarity.outcomes[i].percent, "odds = pool at L " .. luck)
				expectEqual(byId.outcomes[i].id, pool.outcomes[i].id, "zone id and zone index give the same species")
				expectEqual(pool.outcomes[i].id, Config.creatures[ZONES[3].id][i].id, "species id")
			end
		end
		expectEqual(CatchMath.odds(23, 1), nil, "no zone 23")
		expectEqual(CatchMath.odds("Nowhere", 1), nil, "unknown zone id")
		expectEqual(CatchMath.odds(3, 1.72), nil, "a luck without whole tickets has no pool")
		expectEqual(CatchMath.stageOf(ZONES[12].id), 12, "stageOf")
		expectEqual(CatchMath.odds(1).rarity.outcomes[1].percent, 66, "default luck 1")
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
				local rows = CatchMath.odds(stage, luck).rarity.outcomes
				for i = 1, 6 do
					expectNear(rows[i].percent, want[i], 5.0001e-9, "zone " .. stage .. " tier " .. i .. " at L " .. luck)
				end
			end
		end
		-- a paid slam rolls its rarity at exactly 100, whatever the base: the kit's figures
		local boosted = LuckyOdds.Slam(7, 2, false, true)
		expectEqual(boosted.multiplier, 100, "exactly 100")
		-- (phase 29) Epic or better: Common / Uncommon / Rare hold no tickets on a paid slam
		expectEqual(boosted.rarity.total, 2 * 200000, "rarity tickets at 100 (doubled), Epic and up only")
		expectEqual(LuckyOdds.Slam(7, 5, true, true).rarity.total, 2 * 200000, "the same with the Aurora Pearl and a Perfect")
		local rows = boosted.rarity.outcomes
		for i = 1, 3 do
			expectEqual(rows[i].weight, 0, rows[i].tier .. " has no tickets on a paid slam")
		end
		expectNear(rows[4].percent, 90, 1e-9, "Epic")
		expectNear(rows[5].percent, 9.95, 1e-9, "Legendary")
		expectNear(LuckyOdds.RarePlus(boosted), 100, 1e-9, "RarePlus")
		expectNear(rows[6].percent, 0.05, 1e-12, "Secret")
		expectEqual(LuckyOdds.Pick(boosted.rarity, 1).tier, "Epic", "the first ticket is Epic")
		expect(LuckyOdds.Pool(7, 100).rarity.outcomes[1].weight > 0, "the display pool at 100 (not a paid slam) keeps every tier")
		expect(rows[6].percent > 0, "a positive chance is never zero")
		for i = 1, NSP() do
			expectNear(boosted.outcomes[i].percent, 100 / NSP(), 1e-12, "every species is 1 in 6 (1 in 9 with the expansion) even at 100x")
		end
	end)

	test("luck of a lift: (base + food bonus) x Perfect 1.5 x Feast 2; a paid slam is exactly 100; depth adds nothing", function()
		expectEqual(CatchMath.normalLuck(2, 10), 2, "the old helper: depth adds nothing")
		expectEqual(CatchMath.normalLuck(2, 1000000), 2, "... at any depth")
		expectEqual(CatchMath.normalLuck(2, 10, 3), 6, "tide multiplies")
		expectEqual(CatchMath.normalLuck(0.1, 0), 1, "never below 1")
		expectEqual(LuckyOdds.BaitMultiplier(2, 0, false, false), 2, "bare")
		expectEqual(LuckyOdds.BaitMultiplier(2, 0, true, false), 3, "bare, Perfect")
		expectEqual(LuckyOdds.BaitMultiplier(2, 1, false, false), 3, "Bread Bite")
		expectEqual(LuckyOdds.BaitMultiplier(2, 22, false, false), 24, "Cosmic Starfruit")
		expectEqual(LuckyOdds.BaitMultiplier(2, 22, false, true), 48, "Cosmic Starfruit + Feast")
		expectEqual(LuckyOdds.BaitMultiplier(5, 22, true, false), 40.5, "Aurora + Cosmic Starfruit + Perfect")
		expectEqual(LuckyOdds.BaitMultiplier(5, 22, true, true), 81, "Aurora + Cosmic Starfruit + Perfect + Feast")
		expectEqual(CatchMath.manualLuck(5, 22, true, true), 81, "CatchMath.manualLuck is the same number")
		expect(not pcall(LuckyOdds.BaitMultiplier, 3, 0, false, false), "only the 2x or 5x base")
		expect(not pcall(LuckyOdds.BaitMultiplier, 2, 28.5, false, false), "no bonus above 28 (phase 28: Heart Nectar)")
		expect(not pcall(LuckyOdds.BaitMultiplier, 2, 1.25, false, false), "whole or half bonuses only")
		expectEqual(LuckyOdds.BaitMultiplier(2, 22.5, true, false), 36.75, "(phase 28) Perfect Lantern Mochi from 2")
		expectEqual(LuckyOdds.BaitMultiplier(5, 28, true, true), 99, "(phase 28) the strongest Heart Nectar stack")
		expectEqual(LuckyOdds.Multiplier(2, false, false), 2, "normal")
		expectEqual(LuckyOdds.Multiplier(2, true, false), 3, "perfect")
		expectEqual(LuckyOdds.Multiplier(2, false, true), 100, "a paid slam: exactly 100")
		expectEqual(LuckyOdds.Multiplier(48, true, true), 100, "... whatever the loadout and the timing")
		expectEqual(LuckyOdds.Multiplier(900, true, false), 1000, "ordinary cap")
		expectEqual(CatchMath.boostedLuck(48), 100, "boostedLuck")
		expectEqual(LuckyOdds.Slam(1, 2, true, false).multiplier, 3, "Slam uses Multiplier")
		expectEqual(LuckyOdds.Slam(1, 5, true, true).multiplier, 100, "no Perfect and no base on a paid slam")
		expectEqual(LuckyOdds.Slam(1, 5, false, false).multiplier, 5, "an AUTO lift: the base alone")
		expectEqual(LuckyOdds.Bait(12, 5, 22, true, true).multiplier, 81, "Bait uses BaitMultiplier")
		-- a paid slam beats every permanent loadout
		for _, base in ipairs({ 2, 5 }) do
			for bonus = 0, 22 do
				local best = LuckyOdds.BaitMultiplier(base, bonus, true, true)
				expect(best <= 81, "the best free luck is 81: " .. best)
				local freeOdds, paidOdds = CatchMath.tierOdds(best), CatchMath.tierOdds(100)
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

	test("Profile.luck and the snapshot's luck table: base, food bonus, Feast applied, auto, boosted 100; fail closed without eligibility", function()
		local profile = shopper(1e12)
		local luck = Profile.luck(profile)
		expectEqual(luck.base, 2, "base")
		expectEqual(luck.bonus, 0, "bonus")
		expectEqual(luck.feast, false, "feast")
		expectEqual(luck.normal, 2, "normal")
		expectEqual(luck.perfect, 3, "perfect")
		expectEqual(luck.auto, 2, "auto = base on a bare chain")
		expectEqual(luck.boosted, 100, "boosted")
		expectEqual(Profile.normalLuck(profile), 2, "normalLuck")
		local snap = Profile.snapshot(profile, 0)
		for _, key in ipairs({ "base", "bonus", "feast", "normal", "perfect", "auto", "boosted" }) do
			expectEqual(snap.luck[key], luck[key], "snapshot luck." .. key)
		end
		expectEqual(snap.pearl, 2, "pearl = luck.normal")
		expectEqual(snap.luck.depth, nil, "no depth luck any more")
		-- Cosmic Starfruit on the chain, Feast switched on
		expect(Profile.setLanded(profile, 500000), "landed at 500,000 m (preview)")
		expect(Profile.setStock(profile, "cosmic_starfruit", 5), "own Cosmic Starfruit (preview)")
		profile.bait.equipped = "cosmic_starfruit"
		profile.bait.feast = true
		local closed = Profile.luck(profile)
		expectEqual(closed.bonus, 0, "not eligible: the food adds nothing")
		expectEqual(closed.feast, false, "not eligible: no Feast")
		expectEqual(closed.normal, 2, "not eligible: the bare base")
		expectEqual(closed.auto, 2, "not eligible: an AUTO lift gets the bare base too")
		local food = Profile.luck(profile, { baitEligible = true })
		expectEqual(food.bonus, 22, "bonus +22")
		expectEqual(food.feast, false, "the switch alone proves nothing")
		expectEqual(food.normal, 24, "24")
		expectEqual(food.perfect, 36, "36")
		expectEqual(food.auto, 2, "(phase 17) auto = the base alone: the bait stays on the chain and adds nothing")
		local feast = Profile.luck(profile, { baitEligible = true, feastOwned = true })
		expectEqual(feast.feast, true, "Feast applies: on, owned, eligible")
		expectEqual(feast.normal, 48, "48")
		expectEqual(feast.perfect, 72, "72")
		expectEqual(feast.auto, 2, "(phase 17) auto: never the bait, never Royal Feast, never a Perfect")
		expectEqual(Profile.luck(profile, { baitEligible = false, feastOwned = true }).normal, 2, "owned but not eligible: nothing applies")
		expect(Profile.setAurora(profile, true), "Aurora Pearl (preview)")
		local top = Profile.snapshot(profile, 0, { baitEligible = true, feastOwned = true }).luck
		expectEqual(top.base, 5, "base 5")
		expectEqual(top.normal, 54, "(5 + 22) x 2")
		expectEqual(top.perfect, 81, "81x: the ceiling")
		expectEqual(top.auto, 5, "(phase 17) auto = the base (5 with the Aurora Pearl)")
		expectEqual(top.boosted, 100, "boosted")
		-- depth changes nothing
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "max Strength")
		expectEqual(Profile.snapshot(profile, 0, { baitEligible = true, feastOwned = true }).luck.perfect, 81, "the same at the deepest dive")
		-- a lower depth record takes nothing away: a bait is owned for good
		expect(Profile.setLanded(profile, 0), "the depth record set back (preview)")
		expectEqual(profile.bait.equipped, "cosmic_starfruit", "still equipped")
		expectEqual(Profile.luck(profile, { baitEligible = true }).bonus, 22, "still +22")
		-- the preview takes the bait away: the bonus goes with it
		expect(Profile.setStock(profile, "cosmic_starfruit", 0), "not owned any more (preview)")
		expectEqual(Profile.luck(profile, { baitEligible = true }).bonus, 0, "nothing owned adds nothing")
		expectEqual(profile.bait.equipped, nil, "the selection is cleared")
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
		local state = train(profile, 5) -- five 0.6 s reps = two kit reps
		expectEqual(state.strengthGain, 2, "the kit's session agrees")
		expectEqual(profile.strength, 4, "Strength after two doubled kit reps")
		expectEqual(profile.gym.xp, 40, "XP after two doubled kit reps: doubled once, not twice")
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
		expectEqual(snap.gym.next.xp, 28, "and so does its XP")
		expect(snap.gym.strengthPerMinute == 80 and snap.gym.xpPerMinute == 800, "per minute with the pass: 40 kit reps x 2 Strength / x 20 XP")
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
		expect(Profile.setStock(saved, "bread_bite", 3), "the bag")
		saved.bait.equipped = "bread_bite"
		saved.bait.feast = true
		saved.bait.owned.no_such_food = true
		saved.bait.owned.reef_shrimp = true -- stays owned although its depth is not reached (any more)
		saved.bait.lastPurchase = { serial = 4, id = "bread_bite", permanent = true, alreadyOwned = false, cost = "40" }
		saved.aurora = true
		saved.baits = { true, true, true } -- the old ladder of an older save: inert data
		saved.ladderBait = 2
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
		expectEqual(p.schema, 6, "schema")
		expectEqual(p.chainIndex, 3, "the old chain index is kept as inert data")
		expectEqual(p.cosmicStage, 2, "Cosmic rank")
		expectEqual(p.bestLanded, 1712513, "best landed depth")
		expectEqual(p.paid.chain.c2, "100", "what was paid for the chain is kept as inert history")
		expectEqual(p.carry, nil, "no carry")
		expectEqual(p.bait.equipped, "bread_bite", "equipped food")
		expectEqual(p.bait.version, 2, "the bag is version 2")
		expectEqual(p.bait.owned.bread_bite, true, "ownership kept")
		expectEqual(p.bait.owned.reef_shrimp, true, "a bait owned below the depth record is kept")
		expectEqual(p.bait.owned.no_such_food, nil, "an unknown bait is dropped")
		expectEqual(p.bait.stock, nil, "no stock table")
		expectEqual(p.bait.feast, true, "the Feast preference is kept")
		expectEqual(p.bait.lastPurchase.serial, 4, "the last purchase is kept")
		expectEqual(p.bait.purchaseSerial, nil, "no separate purchase counter any more")
		expectEqual(p.aurora, true, "the Aurora Pearl is kept")
		expectEqual(p.pearl, nil, "no pearl field")
		expectEqual(p.baits[3], true, "the old ladder stays as inert data")
		expectEqual(p.ladderBait, 2, "... with its old selection")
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
		expectEqual(doc.data.schema, 6, "stored schema")
		expectEqual(Store.VERSION, 6, "Store.VERSION")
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
		-- zone 2 with Kelp Roll on the chain (2 + 3): a Perfect is x 1.5, a paid slam is exactly 100
		local slam = world.shop:Offer(world.player, "slam_1", 2, { base = 2, bonus = 3, feast = false })
		expectEqual(slam.stage, 2, "stage")
		expectEqual(slam.regular.multiplier, 5, "regular")
		expectEqual(slam.perfect.multiplier, 7.5, "perfect")
		expectEqual(slam.boosted.multiplier, 100, "boosted = exactly 100")
		expectEqual(world.shop:Offer(world.player, "slam_1", 2, 2).regular.multiplier, 2, "a number = the base alone")
		for _, name in ipairs({ "regular", "perfect", "boosted" }) do
			local pool = slam[name]
			expectEqual(#pool.outcomes, NSP(), name .. ": six species (nine with the expansion)")
			for i = 1, NSP() do
				expectEqual(Config.species[pool.outcomes[i].id].number, POOL("Coral")[i].number, name .. ": zone 2 species " .. i)
				expectNear(pool.outcomes[i].percent, 100 / NSP(), 1e-12, name .. ": 1 in 6 (1 in 9)")
			end
			expectEqual(#pool.rarity.outcomes, 6, name .. ": six rarities")
			expectEqual(#pool.variants.outcomes, 6 * NSP(), name .. ": the 36 pairs (54)")
			expectEqual(pool.variants.total, NSP() * pool.rarity.total, name .. ": variant total")
		end
		expect(slam.boosted.rarity.outcomes[6].percent > slam.perfect.rarity.outcomes[6].percent, "boosted beats a Perfect")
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
		expectEqual(result.luck, 100, "a paid slam is exactly 100")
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

	test("a paid slam rolls its rarity at exactly 100 through the one resolve path (kind Charge); the saved result and its copy say so", function()
		local world = kitWorld()
		local profile = world.profile
		expectEqual(world.receipt(6, "s10"), GRANTED, "slam x10")
		-- the Shallows: whatever the loadout, the luck is 100
		for serial, U in ipairs({ 0.01, 0.04, 0.5, 0.95, 0.9995 }) do
			world.U = U
			world.S = (serial % NSP()) + 1 -- the species is its own draw: any of the six (nine)
			world.approve(serial)
			local result = world.shop:CommitSlam(world.player, serial)
			expect(result ~= nil, "slam at U " .. U)
			local pool = LuckyOdds.Slam(1, 2, false, true)
			local rarity = LuckyOdds.Pick(pool.rarity, math.ceil(U * pool.rarity.total))
			expectEqual(result.luck, 100, "luck")
			expectEqual(result.luck, pool.multiplier, "luck = the pool's multiplier")
			expectEqual(result.id, pool.outcomes[world.S].id, "the species is the species ticket's, whatever the rarity")
			expectEqual(result.tier, rarity.tier, "the rarity is the rarity ticket's")
			expectEqual(result.tierIndex, rarity.tierIndex, "tierIndex")
			expectNear(result.percent, rarity.percent, 1e-9, "percent = the displayed odds of that rarity")
			expectEqual(result.multiplier, 100, "multiplier")
			local copy = result.catch
			expectEqual(copy.depthVersion, 2, "the copy is a v2 record")
			expectEqual(copy.tierName, rarity.tier, "the copy carries its rarity")
			expectEqual(copy.route, "Charge", "route")
			expectEqual(copy.paid, true, "caught with a paid-odds item")
			expectEqual(copy.variantWeight, rarity.weight, "variantWeight")
			expectEqual(copy.variantTotal, NSP() * pool.rarity.total, "variantTotal")
			expectEqual(copy.oddsText, LuckyOdds.Caption(copy.variantTotal, copy.variantWeight), "the kit's caption")
			expectEqual(profile.pendingCatch.tierName, rarity.tier, "the pending catch is that copy")
			expectEqual(Profile.specimenRate(profile, profile.pendingCatch), Cash.baseFor(result.id, rarity.tier), "its rate is its own rarity's")
			world.settle()
		end
		world.S = nil
		-- the best loadout at the deepest dive changes nothing: a paid slam is 100, never more
		expect(Profile.setAurora(profile, true) and Profile.setLanded(profile, 500000) and Profile.setStock(profile, "cosmic_starfruit", 5), "Aurora Pearl, Cosmic Starfruit")
		profile.bait.equipped = "cosmic_starfruit"
		profile.bait.feast = true
		expect(Profile.setStrength(profile, Profile.MAX_STRENGTH), "max Strength")
		expectEqual(Profile.unlocked(profile), 22, "(phase 28) Strength alone reaches The Worldheart: nothing to own")
		world.U = 0.5
		world.approve(6)
		local deep = world.shop:CommitSlam(world.player, 6)
		expectEqual(deep.luck, 100, "exactly 100")
		expectEqual(world.profile.bait.owned.cosmic_starfruit, true, "a paid slam takes nothing of the bait")
		expectEqual(world.profile.bait.equipped, "cosmic_starfruit", "... and keeps it on the chain")
		expectEqual(deep.stage, 22, "zone 22")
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


	------------------------------------------------------------------------------------
	-- phase 9 (the Bait Shop, Royal Feast, the kit's luck formula: the brief's acceptance numbers,
	-- the kit's own spec on the game's profile, the migration, the reconcile): the child module
	-- `Phase9`, run the same way.
	------------------------------------------------------------------------------------
	local phase9 = script:FindFirstChild("Phase9")
	local loaded9, body9 = false, "the child module Tests.Phase9 is missing"
	if phase9 then
		loaded9, body9 = pcall(require, phase9)
	end
	if loaded9 and type(body9) == "function" then
		body9({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash, LuckyOdds = LuckyOdds,
			Profile = Profile, Store = Store, T = T, ZONES = ZONES, KOI = KOI, TITAN = TITAN,
			profileWith = profileWith, testStore = testStore, JSON = JSON, attemptRandom = attemptRandom,
		})
	else
		test("the phase 9 tests are present and load (Tests.Phase9)", function()
			error(tostring(body9), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 10 (selling from the tank, Decision "Replace", the carry deadline's settings): the
	-- child module `Phase10`, run the same way.
	------------------------------------------------------------------------------------
	local phase10 = script:FindFirstChild("Phase10")
	local loaded10, body10 = false, "the child module Tests.Phase10 is missing"
	if phase10 then
		loaded10, body10 = pcall(require, phase10)
	end
	if loaded10 and type(body10) == "function" then
		body10({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash,
			Profile = Profile, Store = Store, T = T, ZONES = ZONES, KOI = KOI, TITAN = TITAN,
			profileWith = profileWith, Remotes = require(Ocean:WaitForChild("Remotes")),
		})
	else
		test("the phase 10 tests are present and load (Tests.Phase10)", function()
			error(tostring(body10), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 12, the fish half (the owner's Ocean-Economy kit: one earnings roll per fish; the kit's
	-- tables in the one Income module, yieldPct / catchMeters on every committed catch, the Void
	-- depth bands, the schema 4 -> 5 migration, the disclosure): the child module `Phase12`, run
	-- the same way.
	------------------------------------------------------------------------------------
	local phase12 = script:FindFirstChild("Phase12")
	local loaded12, body12 = false, "the child module Tests.Phase12 is missing"
	if phase12 then
		loaded12, body12 = pcall(require, phase12)
	end
	if loaded12 and type(body12) == "function" then
		body12({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash, LuckyOdds = LuckyOdds,
			Profile = Profile, Store = Store, LiftService = LiftService, T = T, ZONES = ZONES,
			KOI = KOI, FOX = FOX, PUFF = PUFF, TURTLE = TURTLE, MARLIN = MARLIN, TITAN = TITAN,
			profileWith = profileWith, testStore = testStore, JSON = JSON, kitWorld = kitWorld,
		})
	else
		test("the phase 12 fish tests are present and load (Tests.Phase12)", function()
			error(tostring(body12), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 10b (the pull-up bar like the reference: automatic reps every 0.6 s, the x2 XP bonus
	-- with the server's single-use tokens): the child module `Phase11`, run the same way.
	------------------------------------------------------------------------------------
	local phase11 = script:FindFirstChild("Phase11")
	local loaded11, body11 = false, "the child module Tests.Phase11 is missing"
	if phase11 then
		loaded11, body11 = pcall(require, phase11)
	end
	if loaded11 and type(body11) == "function" then
		body11({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, Cash = Cash, BigCash = BigCash, Profile = Profile, T = T, KOI = KOI,
			profileWith = profileWith, Strength = Strength, BARS = BARS, GymSession = GymSession,
		})
	else
		test("the phase 11 tests are present and load (Tests.Phase11)", function()
			error(tostring(body11), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 12, the gym half (the Ocean-Economy kit's 15 bars and level curve; "Fast reps, kit
	-- pacing": a 0.6 s rep = 2/5 of the kit's 1.5 s rep with an exact saved carry in fifths; the
	-- kit's section 5 proofs for the gym): the child module `Phase12Gym`, run the same way.
	------------------------------------------------------------------------------------
	local phase12Gym = script:FindFirstChild("Phase12Gym")
	local loaded12Gym, body12Gym = false, "the child module Tests.Phase12Gym is missing"
	if phase12Gym then
		loaded12Gym, body12Gym = pcall(require, phase12Gym)
	end
	if loaded12Gym and type(body12Gym) == "function" then
		body12Gym({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, Cash = Cash, BigCash = BigCash, Profile = Profile, Store = Store, T = T, KOI = KOI,
			profileWith = profileWith, testStore = testStore, JSON = JSON,
			Strength = Strength, BARS = BARS, GymSession = GymSession,
		})
	else
		test("the phase 12 gym tests are present and load (Tests.Phase12Gym)", function()
			error(tostring(body12Gym), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 16 (the odds of the exact fish: CatchMath.specimenOdds / oddsText, since phase 17 with the
	-- independent rarity; what an AUTO lift gets: the base alone): the child module `Phase16`, run the same way.
	------------------------------------------------------------------------------------
	local phase16 = script:FindFirstChild("Phase16")
	local loaded16, body16 = false, "the child module Tests.Phase16 is missing"
	if phase16 then
		loaded16, body16 = pcall(require, phase16)
	end
	if loaded16 and type(body16) == "function" then
		body16({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash, LuckyOdds = LuckyOdds,
			Profile = Profile, T = T, ZONES = ZONES, KOI = KOI,
		})
	else
		test("the phase 16 tests are present and load (Tests.Phase16)", function()
			error(tostring(body16), 0)
		end)
	end

	------------------------------------------------------------------------------------
	-- phase 17 (the owner's Bait-and-Fish kit: independent fish rarity; the kit's QA Matrix / Routes /
	-- Invalid / captions ported, the schema 5 -> 6 migration): the child module `Phase17`, run the same
	-- way. (The kit's bait-shop QA, Ownership / Adapter: the child `Phase9`.)
	------------------------------------------------------------------------------------
	local phase17 = script:FindFirstChild("Phase17")
	local loaded17, body17 = false, "the child module Tests.Phase17 is missing"
	if phase17 then
		loaded17, body17 = pcall(require, phase17)
	end
	if loaded17 and type(body17) == "function" then
		body17({
			test = test, expect = expect, expectEqual = expectEqual, expectNear = expectNear,
			Config = Config, CatchMath = CatchMath, Cash = Cash, BigCash = BigCash, LuckyOdds = LuckyOdds,
			Profile = Profile, Store = Store, LiftService = LiftService, T = T, ZONES = ZONES, KOI = KOI,
			profileWith = profileWith, testStore = testStore, JSON = JSON, kitWorld = kitWorld, attemptRandom = attemptRandom,
		})
	else
		test("the phase 17 tests are present and load (Tests.Phase17)", function()
			error(tostring(body17), 0)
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
