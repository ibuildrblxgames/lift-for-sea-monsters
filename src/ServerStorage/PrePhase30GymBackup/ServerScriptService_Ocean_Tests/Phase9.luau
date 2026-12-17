--!nonstrict
-- LIFT THE OCEAN! / self-tests, part four: THE BAIT SHOP. Rewritten in phase 17 for the owner's
-- Bait-and-Fish kit (PERMANENT BAIT): the kit's luck formula, the 12 baits, and the kit's own QA
-- (QA/Ownership.luau, QA/Adapter.luau) ported to the game's BaitService / MarketRoute on stand-in
-- services and a stand-in profile transaction with the game's profile fields (`coins`,
-- `bestLanded`, `bait`); the bag migrations and the lost-answer reconcile.
-- RETIRED with the old kit (phases 9 .. 16): packs of five portions, the one-portion debit of a
-- baited catch, "the fifth portion clears the selection", quote tokens, "AUTO uses the bait".
-- A child of the Tests module, like Phase7 / Phase8: Tests.run() calls the function below with its
-- `test` and helpers, so these tests count in the same "[OceanTests] N passed, M failed".
-- (The same rules through the remotes and LiftService's adapter: ZCases and its children.)
return function(ctx)
	local test, expect, expectEqual, expectNear = ctx.test, ctx.expect, ctx.expectEqual, ctx.expectNear
	local Config, CatchMath, Cash, BigCash, LuckyOdds = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.BigCash, ctx.LuckyOdds
	local Profile, Store = ctx.Profile, ctx.Store
	local ZONES, KOI = ctx.ZONES, ctx.KOI
	local testStore, JSON = ctx.testStore, ctx.JSON
	local folder = script.Parent.Parent -- the server folder the Tests module sits in
	local BaitService = require(folder.BaitService)
	local BaitCatalog = require(folder.BaitCatalog)
	local RoyalFeast = require(folder.RoyalFeast)
	local MarketRoute = require(folder.MarketRoute)
	local Income = Cash.Income
	local Pools = Cash.Pools

	local function zeros(lead, count)
		return lead .. string.rep("0", count)
	end
	local function fmt(x)
		return string.format("%.8f", x)
	end
	local STARFRUIT_PRICE = "32000000000000000000000000000000000000" -- $32Ud

	-- the brief's table: id, name, biome, first landed metres, price (text: eight seconds of the
	-- local Rare's base rate), luck added, and Bait-Prices.csv: Rare+ % at base 2, Rare+ % with Feast
	local FOODS = {
		{ "bread_bite", "Bread Bite", "Shallows", 0, "40", 1, "25.00000000", "40.00000000" },
		{ "reef_shrimp", "Reef Shrimp", "Coral Kingdom", 50, "1600", 2, "30.76923077", "47.05882353" },
		{ "kelp_roll", "Kelp Roll", "Kelp Forest", 200, "200000", 3, "35.71428571", "52.63157895" },
		{ "glow_rings", "Glow Rings", "Twilight Zone", 500, "48000000", 4, "40.00000000", "57.14285714" },
		{ "lantern_roe", "Lantern Roe", "Midnight Zone", 1000, "38400000000", 5, "43.75000000", "60.86956522" },
		{ "crown_claw", "Crown Claw", "Sunken City", 2500, zeros("192", 11), 6, "47.05882353", "64.00000000" },
		{ "abyss_tuna", "Abyss Tuna", "The Abyss", 5000, zeros("144", 14), 8, "52.63157895", "68.96551724" },
		{ "lava_lobster", "Lava Lobster", "Volcanic Trench", 10000, zeros("168", 18), 10, "57.14285714", "72.72727273" },
		{ "frost_snail", "Frost Snail", "Ancient Ocean", 25000, zeros("672", 21), 12, "60.86956522", "75.67567568" },
		{ "trident_sushi", "Trident Sushi", "Atlantis", 50000, zeros("14", 27), 15, "65.38461538", "79.06976744" },
		{ "voidberry", "Voidberry", "The Void", 100000, zeros("192", 30), 18, "68.96551724", "81.63265306" },
		{ "cosmic_starfruit", "Cosmic Starfruit", "Cosmic Ocean", 500000, zeros("32", 36), 22, "72.72727273", "84.21052632" },
		-- (phase 28) Beyond Cosmic: Balance/Progression.json (price = 64 x the biome's Common = 8 x its Rare)
		{ "lantern_mochi", "Lantern Mochi", "Lanternwake", 1000000, zeros("64", 40), 22.5, "73.13432836", "84.48275862" },
		{ "crystal_pear", "Crystal Pear", "Glass Orchard", 2000000, zeros("64", 42), 23, "73.52941176", "84.74576271" },
		{ "storm_waffle", "Storm Waffle", "Thunderhead Reef", 3000000, zeros("64", 44), 23.5, "73.91304348", "85.00000000" },
		{ "honey_dipper", "Honey Dipper", "Honeycomb Hollow", 4000000, zeros("64", 46), 24, "74.28571429", "85.24590164" },
		{ "taffy_twist", "Taffy Twist", "Moonlit Carnival", 5000000, zeros("64", 48), 25, "75.00000000", "85.71428571" },
		{ "bamboo_bao", "Bamboo Bao", "Jade Dragon Pass", 6000000, zeros("64", 50), 25.5, "75.34246575", "85.93750000" },
		{ "cog_cookie", "Cog Cookie", "Clockwork Gulf", 7000000, zeros("64", 52), 26, "75.67567568", "86.15384615" },
		{ "aurora_pop", "Aurora Pop", "Ribbon Aurora", 8000000, zeros("64", 54), 26.5, "76.00000000", "86.36363636" },
		{ "rose_macaron", "Rose Macaron", "Blooming Eclipse", 9000000, zeros("64", 56), 27, "76.31578947", "86.56716418" },
		{ "heart_nectar", "Heart Nectar", "The Worldheart", 10000000, zeros("64", 58), 28, "76.92307692", "86.95652174" },
	}
	local bread, shrimp, roll, star = BaitCatalog[1], BaitCatalog[2], BaitCatalog[3], BaitCatalog[12]

	local function copy(v)
		if type(v) ~= "table" then
			return v
		end
		local t = {}
		for k, x in pairs(v) do
			t[k] = copy(x)
		end
		return t
	end
	local function count(t)
		local n = 0
		for _ in pairs(t) do
			n += 1
		end
		return n
	end

	-- BaitService on stand-ins (the kit's QA/FishMocks.luau + Ownership.luau): a profile transaction
	-- that runs every transform twice (a discarded retry first), stand-in players, policy and
	-- marketplace, the game's stand-in generator (ctx.attemptRandom: w.U / w.S / w.R ...).
	--   w.status  "allowed" | "missing" | "blocked" | "departed" | "error"     (the policy answer)
	--   w.failure "none" | "down" (the write throws) | "ack" (it lands, the answer is lost) | "catch"
	--   w.refuse  canShop says no;  w.owns / w.marketError: the pass check
	--   w.live    the stand-in profile { coins, bestLanded, cosmicStage, bait, catches = { [uid] = copy }, active }
	local function world(options)
		options = options or {}
		local w = { status = "allowed", failure = "none", U = 0.01, owns = false, marketError = false, marketCalls = 0, refuse = false, approved = {} }
		local player = { UserId = 43 }
		w.player = player
		w.current = player
		w.live = { coins = "0", bestLanded = 0, cosmicStage = 0, catches = {} }
		local api = {}
		function api.atomic(uid, fn)
			assert(uid == 43)
			if w.failure == "down" then
				error("Write failed")
			end
			fn(copy(w.live)) -- a discarded retry
			local draft = fn(copy(w.live))
			if not draft then
				return nil, "Declined"
			end
			w.live = copy(draft)
			if w.failure == "ack" then
				error("Write acknowledgment lost")
			end
			return copy(w.live)
		end
		function api.canShop(_, id, serial, price)
			assert(Income.bait[id] == price and serial > 0)
			if w.refuse then
				return false
			end
			w.approved[tostring(serial) .. ":" .. id] = true
			return true
		end
		function api.acceptedAttempt(p, serial)
			return p.active and p.active.serial == serial and p.active or nil
		end
		function api.applyCatch(p, a, fish)
			assert(a.specimenUid == fish.uid and not p.catches[fish.uid])
			assert(CatchMath.receipt(fish, a, p.cosmicStage).tier == fish.tierName)
			if w.failure == "catch" then
				return false
			end
			p.catches[fish.uid], p.active = fish, nil
			return true
		end
		local players = {}
		function players:GetPlayerByUserId(uid)
			return uid == player.UserId and w.current or nil
		end
		local policy = {}
		function policy:GetPolicyInfoForPlayerAsync(_)
			if w.status == "missing" then
				return {}
			end
			if w.status == "error" then
				error("Policy unavailable")
			end
			if w.status == "departed" then
				w.current = nil
			end
			return { ArePaidRandomItemsRestricted = w.status == "blocked" }
		end
		local market = {}
		function market:UserOwnsGamePassAsync(userId, passId)
			w.marketCalls += 1
			assert(userId == player.UserId and passId == 1234)
			if w.marketError then
				error("Access down")
			end
			return w.owns
		end
		w.api = api
		function w.service()
			return BaitService.new(api, {
				feast = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = options.passId or 1234, targetRobux = 599, multiplier = 2 },
				players = players,
				policy = policy,
				marketplace = market,
				rng = { NextInteger = function(_, _, high)
					return high
				end },
				random = ctx.attemptRandom(w),
			})
		end
		w.server = w.service()
		function w.grants()
			return count(w.live.catches)
		end
		function w.approvals()
			return count(w.approved)
		end
		-- the server's accepted manual attempt with the equipped bait / the Feast preference
		function w.attempt(serial, meters)
			return {
				serial = serial, manual = true, auto = false, useCharge = false, perfect = false,
				normalLuck = 2, baitId = w.live.bait.equipped, feast = w.live.bait.feast,
				startStrength = 250000, landedMeters = meters, rollSeed = 1000 + serial,
				specimenUid = serial,
				specimenTickets = { size = 1, mutation = 1, yieldTicket = 1 },
			}
		end
		return w
	end

	test("phase 9 acceptance: the brief's odds come out of the ONE rarity table that is rolled (bare 18.18181818 %, Bread 25 %, Starfruit 72.72727273 % / 84.21052632 % with Feast, 81x = 90 % and 0.009 % Secret, 100x = 91.74311927 % and 0.00917431 %)", function()
		local bare = LuckyOdds.Bait(1, 2, 0, false, false)
		expectEqual(bare.multiplier, 2, "bare luck at the ordinary base")
		expectEqual(fmt(LuckyOdds.RarePlus(bare)), "18.18181818", "bare Rare+")
		local breadPool = LuckyOdds.Bait(1, 2, 1, false, false)
		expectEqual(breadPool.multiplier, 3, "Bread Bite luck")
		expectEqual(fmt(LuckyOdds.RarePlus(breadPool)), "25.00000000", "Bread Bite Rare+")
		local starPool = LuckyOdds.Bait(12, 2, 22, false, false)
		expectEqual(starPool.multiplier, 24, "Cosmic Starfruit luck")
		expectEqual(fmt(LuckyOdds.RarePlus(starPool)), "72.72727273", "Cosmic Starfruit Rare+")
		local starFeast = LuckyOdds.Bait(12, 2, 22, false, true)
		expectEqual(starFeast.multiplier, 48, "Cosmic Starfruit + Feast luck")
		expectEqual(fmt(LuckyOdds.RarePlus(starFeast)), "84.21052632", "Cosmic Starfruit + Feast Rare+")
		local top = LuckyOdds.Bait(12, 5, 22, true, true)
		expectEqual(top.multiplier, 81, "Aurora + Cosmic Starfruit + Perfect + Feast = 81x")
		expectEqual(fmt(LuckyOdds.RarePlus(top)), "90.00000000", "81x Rare+")
		expectEqual(fmt(top.rarity.outcomes[6].percent), "0.00900000", "81x Secret")
		expectEqual(LuckyOdds.Bait(12, 5, 22, true, false).multiplier, 40.5, "without Feast: 40.5x")
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(12, 5, 22, true, false))), "81.81818182", "40.5x Rare+")
		local slam = LuckyOdds.Slam(12, 5, true, true)
		expectEqual(slam.multiplier, 100, "a paid slam is exactly 100 whatever the loadout")
		expectEqual(fmt(LuckyOdds.RarePlus(slam)), "100.00000000", "100x Rare+ (phase 29: Epic or better)")
		expectEqual(fmt(slam.rarity.outcomes[6].percent), "0.05000000", "100x Secret (phase 29)")
		-- Balance.md: bare 2 -> 4, Trident Sushi 17 -> 34
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(1, 2, 0, false, true))), "30.76923077", "bare + Feast")
		expectEqual(fmt(LuckyOdds.Bait(1, 2, 0, false, false).rarity.outcomes[6].percent), "0.00181818", "bare Secret")
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(10, 2, 15, false, false))), "65.38461538", "Trident Sushi")
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(10, 2, 15, false, true))), "79.06976744", "Trident Sushi + Feast")
		-- Catch-Odds.csv, first row: the bare chain at 2
		local csv = { "60.00000000", "21.81818182", "14.54545455", "3.27272727", "0.36181818", "0.00181818" }
		for i, want in ipairs(csv) do
			expectEqual(fmt(bare.rarity.outcomes[i].percent), want, "bare chain, rarity " .. i)
		end
		-- Bait-Prices.csv: every bait at the ordinary base, without and with Feast
		for i, row in ipairs(FOODS) do
			expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(i, 2, row[6], false, false))), row[7], row[2] .. " Rare+")
			expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(i, 2, row[6], false, true))), row[8], row[2] .. " Rare+ with Feast")
		end
		-- the draw and the display are one table: the rarity a ticket picks is the displayed row,
		-- and the six species stay 1 in 6 whatever the luck
		for _, pool in ipairs({ bare, breadPool, starPool, starFeast, top, slam }) do
			-- (phase 29) a paid slam is shown as its own pool (Epic or better), built again here
			local shown = if pool.boosted then LuckyOdds.Slam(pool.stage, 2, false, true) else CatchMath.odds(pool.stage, pool.multiplier)
			expectEqual(shown.rarity.total, pool.rarity.total, "the same tickets")
			for _, share in ipairs({ 1e-9, 0.3, 0.6, 0.7, 0.95, 0.99, 0.9999, 0.999999, 1 }) do
				local ticket = math.clamp(math.ceil(share * pool.rarity.total), 1, pool.rarity.total)
				local row = LuckyOdds.Pick(pool.rarity, ticket)
				expectEqual(row.percent, shown.rarity.outcomes[row.tierIndex].percent, "the rolled chance is the displayed chance")
				expectEqual(row.tier, shown.rarity.outcomes[row.tierIndex].tier, "the rolled rarity is the displayed rarity")
			end
			for i = 1, 6 do
				expectEqual(pool.outcomes[i].weight, 1, "species weight 1 at luck " .. pool.multiplier)
				expectEqual(pool.outcomes[i].id, shown.outcomes[i].id, "the same species")
			end
		end
		-- sizes and mutations: the odds screens read the very weights the rolls use
		local variants = CatchMath.variantTable()
		local wantSizes = { { "Standard", 85 }, { "Large", 12.5 }, { "Giant", 2.4 }, { "Colossal", 0.1 } }
		local wantMutations = { { "Natural", 96 }, { "Gilded", 3 }, { "Prismatic", 0.9 }, { "Celestial", 0.1 } }
		for i = 1, 4 do
			expect(variants.sizes[i].name == wantSizes[i][1] and math.abs(variants.sizes[i].percent - wantSizes[i][2]) < 1e-9, "size " .. i)
			expect(variants.mutations[i].name == wantMutations[i][1] and math.abs(variants.mutations[i].percent - wantMutations[i][2]) < 1e-9, "mutation " .. i)
			expectEqual(Income.sizes[i].weight, wantSizes[i][2] * 100, "Income.sizes weight " .. i)
			expectEqual(Income.mutations[i].weight, wantMutations[i][2] * 100, "Income.mutations weight " .. i)
		end
	end)

	test("the 12 baits: the kit's exact prices, depths and bonuses; every bait is PERMANENT (no uses, no pack); a price is eight seconds of the local Rare's base income; passId is the owner's pass (2121419702)", function()
		expectEqual(#BaitCatalog, 22, "twenty-two baits (phase 28: 12 + 10 Beyond Cosmic)")
		expectEqual(zeros("32", 36), STARFRUIT_PRICE, "$32Ud")
		expectEqual(Cash.short(STARFRUIT_PRICE), "$32Ud", "its label")
		for i, row in ipairs(FOODS) do
			local item = BaitCatalog[i]
			expectEqual(item.id, row[1], "id " .. i)
			expectEqual(item.name, row[2], "name " .. i)
			expectEqual(item.zone, row[3], "biome " .. i)
			expectEqual(item.zone, ZONES[i].name, "biome = the game's zone " .. i)
			expectEqual(item.depth, row[4], "first landed metres " .. i)
			expectEqual(item.depth, ZONES[i].depth, "depth = the zone's entry depth " .. i)
			expectEqual(item.price, row[5], "exact price " .. i)
			expectEqual(item.price, Income.bait[item.id], "price = Income.bait " .. i)
			expectEqual(item.bonus, row[6], "luck added " .. i)
			expect(item.stage == i and item.index == i, "stage, index " .. i)
			expectEqual(item.permanent, true, "permanent " .. i)
			expectEqual(item.uses, nil, "no uses " .. i)
			expectEqual(item.price, BigCash.mulSmall(Pools.zones[i].byTier.Rare, 8), "eight seconds of a local Rare " .. i)
			if i > 1 then
				expect(BigCash.compare(item.price, BaitCatalog[i - 1].price) > 0 and item.bonus > BaitCatalog[i - 1].bonus, "rising " .. i)
			end
			local shown = Profile.foodAt(item.id)
			expect(shown.price == item.price and shown.depth == item.depth and shown.bonus == item.bonus and shown.biome == item.zone and shown.zone == i, "Profile.foodAt " .. i)
			expect(shown.permanent == true and shown.uses == nil, "Profile.foodAt: permanent, no uses " .. i)
		end
		expectEqual(RoyalFeast.passId, 2121419702, "the Royal Feast pass id is the owner's game pass 2121419702 (on sale since phase 18)")
		expectEqual(RoyalFeast.targetRobux, 599, "design price")
		expectEqual(RoyalFeast.multiplier, 2, "2x")
		expectEqual(Config.tuning.aurora.price, "500", "the Aurora Pearl costs $500")
		expectEqual(Config.tuning.bait.uses, nil, "no uses in the tuning any more")
		expectEqual(Config.tuning.bait.permanent, true, "tuning: permanent")
	end)

	test("kit QA (Ownership): permanent ownership migration, ledger, depleted purchase, repeat load and empty placeholders", function()
		-- Positive stock and a committed purchase restore ownership, including used-up packs.
		-- An empty placeholder alone is not purchase evidence.
		local old = { coins = "51", bestLanded = 500000, bait = {
			stock = { [bread.id] = 2, [shrimp.id] = 0, [roll.id] = 0, [star.id] = 0 },
			equipped = bread.id, feast = true,
			lastPurchase = { id = shrimp.id, serial = 70, cost = shrimp.price, units = 5 },
			lastSlam = { serial = 60, uid = "preserved" },
		} }
		local migrated = BaitService.Migrate(old, { [roll.id] = true })
		expect(migrated.version == 2 and migrated.stock == nil and migrated.equipped == bread.id, "version 2, no stock, the selection kept")
		expect(migrated.owned[bread.id] and migrated.owned[shrimp.id] and migrated.owned[roll.id], "a positive count, the last purchase and the ledger own")
		expect(not migrated.owned[star.id] and migrated.feast and migrated.lastSlam.uid == "preserved", "a bare placeholder does not; Feast and the last slam are kept")
		expect(migrated.lastPurchase.serial == 70 and migrated.lastPurchase.permanent == true and old.coins == "51", "the purchase serial is kept, no cash moves")
		local again = BaitService.Migrate(old)
		expect(again.equipped == bread.id and again.owned[roll.id] and again.owned[shrimp.id] and not again.owned[star.id], "repeating changes nothing")
		expect(not pcall(BaitService.Migrate, { bait = { version = 99 } }), "an unknown version is refused")
		expect(not pcall(BaitService.Migrate, { bait = { stock = {}, lastPurchase = { id = bread.id } } }), "a purchase record without a serial is refused, never guessed")
		-- THIS game's schema is sparse (a key exists only after a purchase): SparseHistory verifies every key, even at zero
		local sparse = { coins = "7", bestLanded = 0, bait = { stock = { [roll.id] = 0, [star.id] = 3, no_such_bait = 0, [shrimp.id] = 1.5 }, equipped = roll.id, feast = false, purchaseSerial = 9, slamSerial = 4 } }
		local history = BaitService.SparseHistory(sparse)
		expect(history[roll.id] == true and history[star.id] == true and history.no_such_bait == nil and history[shrimp.id] == nil, "SparseHistory: known baits with a whole count")
		local bag = BaitService.Migrate(sparse, history)
		expect(bag.owned[roll.id] == true and bag.owned[star.id] == true and count(bag.owned) == 2, "a used-up pack is owned for good")
		expect(bag.equipped == roll.id and bag.stock == nil and bag.purchaseSerial == nil and bag.slamSerial == 4 and sparse.coins == "7", "the selection is back on the chain; no refund, no debit")
		local snapshot = JSON.encode(sparse.bait)
		BaitService.Migrate(sparse, BaitService.SparseHistory(sparse))
		expectEqual(JSON.encode(sparse.bait), snapshot, "repeating the migration changes nothing")
		-- an equipped bait that is not owned is cleared
		local lost = BaitService.Migrate({ bait = { stock = {}, equipped = star.id } })
		expectEqual(lost.equipped, nil, "an unowned selection is cleared")
	end)

	test("kit QA (Ownership): all 12 one-tap purchases, exact cash, automatic equip, re-equip, duplicate and stale taps; locked, unaffordable, restricted and invalid requests", function()
		local w = world()
		local svc, player = w.server, w.player
		-- zero-count ownership of the game's sparse schema is recovered without changing an uncommitted profile
		w.live = { coins = "0", bestLanded = star.depth, bait = { stock = { [star.id] = 0 } }, catches = {} }
		expect(svc:ShopState(player, w.live).owned[star.id] and w.live.bait.version == nil, "rendering does not migrate the profile")
		expect(svc:Equip(player, star.id) and w.live.bait.owned[star.id] and w.live.coins == "0", "equipping does, for free")
		w.live = { coins = "0", bestLanded = 0, cosmicStage = 0, catches = {} }
		expect(not svc:Equip(player, bread.id), "a bait that is not owned cannot be equipped")
		expect(not svc:Buy(player, "missing", 1) and not svc:Buy(player, bread.id, 0), "unknown bait, serial 0")
		expect(not svc:Buy(player, bread.id, 1) and w.live.coins == "0", "unaffordable: nothing changes")
		expectEqual(select(2, svc:Buy(player, bread.id, 1)), "NotEnoughCoins", "it says why")
		w.live.coins = star.price
		expect(not svc:Buy(player, star.id, 1) and w.live.coins == star.price, "locked: nothing changes")
		expectEqual(select(2, svc:Buy(player, star.id, 1)), "Locked", "it says why")
		w.refuse = true
		expect(not svc:Buy(player, bread.id, 1) and w.live.coins == star.price, "the host refuses: nothing changes")
		w.refuse = false
		for _, problem in ipairs({ "blocked", "missing", "error" }) do
			w.status = problem
			expect(not svc:Buy(player, bread.id, 1) and not svc:SetFeast(player, true), "restricted: " .. problem)
			expectEqual(w.live.coins, star.price, "no cash moves: " .. problem)
		end
		w.status = "allowed"
		expectEqual(w.approvals(), 0, "nothing was approved so far")
		expectEqual(w.live.bait, nil, "and no bag was written")

		for i, item in ipairs(BaitCatalog) do
			-- each purchase is funded with its exact price at the unlock boundary
			w.live.bestLanded, w.live.coins = item.depth, item.price
			expect(item.permanent and item.uses == nil and Income.bait[item.id] == item.price, "catalog row " .. i)
			local purchased = assert(svc:Buy(player, item.id, i))
			expect(purchased.permanent and purchased.cost == item.price and not purchased.alreadyOwned, "one tap buys " .. item.id)
			expect(w.live.coins == "0" and w.live.bait.equipped == item.id and w.live.bait.owned[item.id], "exact change, owned and equipped: " .. item.id)
			expect(svc:Buy(player, item.id, i) and w.live.coins == "0" and w.approvals() == i, "the same serial again: the saved purchase, nothing twice")
			local state = assert(svc:ShopState(player, w.live))
			expect(state.owned[item.id] and state.equipped == item.id and state.eligible, "shop state: " .. item.id)
			expect(not state.stock and not state.uses and not state.bonus and not state.selected and not state.portions, "no quantity, no counter, no statistic")
			expectEqual(#state.items, 22, "the 22 rows")
			expect(state.items[i].owned == true and state.items[i].equipped == true and state.items[i].permanent == true and state.items[i].price == item.price, "row " .. i)
			expect(state.items[i].stock == nil and state.items[i].uses == nil, "no counter on a row")
			state.owned[item.id] = nil
			expect(w.live.bait.owned[item.id], "the client state is a copy, never the profile")
		end
		expectEqual(w.live.bait.stock, nil, "no stock table is ever written")
		local last = BaitCatalog[#BaitCatalog] -- (phase 28) Heart Nectar, bought last with serial 22
		expect(w.live.bait.equipped == last.id and not svc:Buy(player, bread.id, 12), "a spent serial for another bait is stale")
		expect(not svc:Buy(player, bread.id, 1), "an old serial is stale")
		local duplicate = assert(svc:Buy(player, star.id, #BaitCatalog + 1))
		expect(duplicate.alreadyOwned and duplicate.cost == "0" and w.live.coins == "0", "a Buy of an owned bait costs nothing")
		expect(svc:Equip(player, shrimp.id), "a free switch")
		expect(svc:Buy(player, star.id, #BaitCatalog + 1) and w.live.bait.equipped == shrimp.id, "a replayed purchase does not change the equipment")
		expect(svc:Equip(player, star.id) and w.live.coins == "0", "switching back is free")
		expect(svc:Equip(player, star.id) and w.live.bait.equipped == star.id, "the current selection again is a no-op")
		local info = assert(svc:Quote(player, star.id, w.live, 3, 2, 200))
		expect(info.permanent and info.owned and not info.stock and not info.uses, "the Details quote: permanent, owned, no counter")
		local nsp = if Config.expansionEnabled() then 9 else 6 -- (phase 20) nine species with the expansion
		expect(info.selected.total == nsp and info.selected.rarity.total > info.plain.rarity.total, "six species; the bait moves only the rarity table")
		expectEqual(#LuckyOdds.Variants(info.selected).outcomes, 6 * nsp, "36 pairs (54 with the expansion)")
		expectEqual(info.auto.multiplier, 2, "an AUTO lift: the base alone")
		expectEqual(info.boosted.multiplier, 100, "a paid slam: exactly 100")
		expectEqual(info.current.multiplier, 24, "the current loadout: 2 + 22")
	end)

	test("kit QA (Ownership): Cosmic Starfruit persisted across 8 catches, 8 retries and a reload after catch 5; a stale biome, another bait's attempt and a restricted player are refused", function()
		local w = world()
		local svc, player = w.server, w.player
		w.live.bestLanded, w.live.coins = star.depth, star.price
		assert(svc:Buy(player, star.id, 1))
		local function commit(a, multiplier)
			local prior = w.grants()
			w.live.active = a
			w.U = 0.01 -- Common (the species follows its index: the first of the biome)
			local fish = assert(svc:CommitBait(player, a.serial))
			expect(fish.uid == a.specimenUid and fish.catchMeters == a.landedMeters, "the copy of this attempt at its landing")
			expect(fish.stage == Pools.at(a.landedMeters) and fish.multiplier == multiplier, "its biome and its luck")
			expect(fish.tierName == "Common" and CatchMath.rate(fish, 0) == Pools.minimum(a.landedMeters), "a Common pays the landing's minimum")
			expect(fish.depthVersion == 2 and fish.catchSerial == a.serial and fish.paid == true and fish.route == "Bait", "a v2 copy with its serial and flags")
			expect(fish.unitsAfter == nil and w.live.bait.stock == nil and w.live.bait.equipped == a.baitId, "nothing consumed: still equipped, no counter")
			w.U = 0.999999 -- a retry would roll a Secret if it rolled at all
			local replay = assert(svc:CommitBait(player, a.serial))
			w.U = 0.01
			expect(replay.uid == fish.uid and replay.speciesId == fish.speciesId and replay.tierName == fish.tierName, "a retry replays the committed catch")
			expect(w.grants() == prior + 1 and w.live.coins == "0", "one copy, no cash")
		end
		for serial, meters in ipairs({ 500000, 499999, 49, 50, 199, 200, 25000, 500000 }) do
			commit(w.attempt(serial, meters), 2 + star.bonus)
			if serial == 5 then
				w.live = copy(w.live)
				BaitService.Migrate(w.live) -- a reload: migrating again changes nothing
				w.server = w.service()
				svc = w.server
			end
			expect(w.live.bait.equipped == star.id and w.live.bait.owned[star.id], "still owned and equipped after catch " .. serial)
		end
		expectEqual(w.grants(), 8, "eight copies")
		local stale = w.attempt(9, 500000)
		stale.stage = 1
		w.live.active = stale
		expect(not svc:CommitBait(player, 9) and w.grants() == 8, "a stale biome on the attempt is refused")
		w.live.active = w.attempt(10, 500000)
		w.live.active.baitId = bread.id
		expect(not svc:CommitBait(player, 10) and w.grants() == 8, "an attempt with another bait than the equipped one is refused")
		for label, landing in pairs({ missing = false, fractional = 499999.5, beyond = 500001, negative = -1 }) do
			local bad = w.attempt(10, 500000)
			bad.landedMeters = landing or nil
			w.live.active = bad
			expect(not svc:CommitBait(player, 10) and w.grants() == 8, "a " .. label .. " landing commits nothing")
		end
		local auto = w.attempt(10, 500000)
		auto.manual, auto.auto = false, true
		w.live.active = auto
		expect(not svc:CommitBait(player, 10) and w.grants() == 8, "an AUTO attempt never gets the bait bonus here")
		local charge = w.attempt(10, 500000)
		charge.useCharge = true
		w.live.active = charge
		expect(not svc:CommitBait(player, 10) and w.grants() == 8, "nor does a 100x attempt")
		w.failure = "catch"
		w.live.active = w.attempt(10, 500000)
		expect(not svc:CommitBait(player, 10) and w.grants() == 8, "a refused catch writes nothing")
		w.failure = "none"
		w.status = "blocked"
		w.live.active = w.attempt(11, 500000)
		expect(not svc:CommitBait(player, 11) and not svc:Equip(player, bread.id), "restricted: no baited catch, no equip")
		expect(w.live.bait.owned[star.id] and svc:Equip(player, nil), "ownership stays; removing always works")
		w.status = "allowed"
	end)

	test("kit QA (Ownership): verified Feast alone, combined and revoked; purchase retries never double; a lost answer is Reconcile", function()
		local w = world()
		local svc, player = w.server, w.player
		w.live.bestLanded, w.live.coins = star.depth, star.price
		assert(svc:Buy(player, star.id, 1))
		expect(svc:Equip(player, nil), "a bare chain")
		local function commit(a, multiplier)
			local prior = w.grants()
			w.live.active = a
			local fish = assert(svc:CommitBait(player, a.serial))
			expect(fish.multiplier == multiplier and w.grants() == prior + 1, "luck " .. multiplier)
			expect(fish.feast == (a.feast == true) and fish.baitId == a.baitId, "the copy says what was applied")
			return fish
		end
		expect(not svc:SetFeast(player, true), "Feast cannot be switched on without the pass")
		w.live.active = w.attempt(11, 500000)
		expect(not svc:CommitBait(player, 11), "nothing to boost: a bare attempt without Feast is not a bait catch")
		w.owns = true
		expect(svc:SetFeast(player, true), "owned: switched on")
		commit(w.attempt(12, 500000), 4) -- (2 + 0) x 2
		expect(svc:Equip(player, star.id), "the bait back on the chain")
		local perfect = w.attempt(13, 200)
		perfect.perfect = true
		commit(perfect, (2 + star.bonus) * 1.5 * 2)
		w.owns = false
		w.live.active = w.attempt(14, 500000)
		local refused, why = svc:CommitBait(player, 14)
		expect(refused == nil and why == "Unavailable" and w.grants() == 2, "the pass is gone: a requested Feast commits nothing")
		expect(svc:SetFeast(player, false) and w.live.bait.owned[star.id], "switching off always works; ownership stays")
		commit(w.attempt(15, 500000), 2 + star.bonus)
		-- unconfigured pass (id 0): never asked, never on
		local free = world({ passId = 0 })
		free.owns = true
		expect(not free.server:SetFeast(free.player, true) and free.marketCalls == 0, "pass id 0: Roblox is never asked, Feast never switches on")
		expectEqual(free.server:ShopState(free.player, free.live).feastConfigured, false, "feastConfigured false")
		expectEqual(free.server:ShopState(free.player, free.live).canPromptFeast, false, "nothing to prompt")
		-- a purchase whose write throws: nothing happened; one whose answer is lost: Reconcile, and
		-- the SAME serial then returns the saved purchase (no second debit)
		local r = world()
		r.live.coins = "100"
		r.failure = "down"
		local none, downWhy = r.server:Buy(r.player, bread.id, 1)
		expect(none == nil and downWhy == "Reconcile" and r.live.coins == "100" and r.live.bait == nil, "the write failed: nothing changed")
		r.failure = "ack"
		local lost, lostWhy = r.server:Buy(r.player, bread.id, 1)
		expect(lost == nil and lostWhy == "Reconcile", "the answer was lost: Reconcile")
		expect(r.live.coins == "60" and r.live.bait.owned[bread.id] == true, "... but the write landed")
		r.failure = "none"
		local retry = assert(r.server:Buy(r.player, bread.id, 1))
		expect(retry.serial == 1 and retry.cost == "40" and r.live.coins == "60", "the same serial: the saved purchase, one debit")
		local nextBuy = assert(r.server:Buy(r.player, bread.id, 2))
		expect(nextBuy.alreadyOwned == true and nextBuy.cost == "0" and r.live.coins == "60", "a new tap on an owned bait: free")
		-- a departed player
		r.status = "departed"
		expect(not r.server:Buy(r.player, bread.id, 3) and r.live.coins == "60", "a departed player buys nothing")
	end)

	test("kit QA (Adapter): the Market route: read, wrong price, unknown commands, one-tap buys, free re-equip, the Details quote with 36 pairs, the pass checks, detailsReady", function()
		local w = world()
		local player = w.player
		w.live = { coins = "1640", bestLanded = 500000, cosmicStage = 0, bait = { stock = { kelp_roll = 0 } }, catches = {} }
		local ready = true
		local handler = MarketRoute(w.server, {
			available = function()
				return true
			end,
			locked = function(_, fn)
				return fn()
			end,
			snapshot = function()
				return w.live
			end,
			disclosuresReady = function()
				return ready
			end,
			oddsContext = function()
				return 200, 2
			end,
		})
		local read = assert(handler(player, "read"))
		expect(read.owned.kelp_roll and read.equipped == nil and read.cash == "1640" and not read.profile, "read: the sparse zero is owned, the exact wallet, no profile")
		expect(read.bestLandedMeters == 500000 and read.eligible == true and read.detailsReady == true and #read.items == 22, "read: the public fields")
		expect(read.feastEnabled == false and read.hasFeast == false and read.feastConfigured == true and read.canPromptFeast == true and read.passId == 1234, "read: the pass fields")
		expectEqual(select(2, handler(player, "buy", "bread_bite", "1")), "Refresh", "a displayed price that is not the catalog price")
		expect(not handler(player, "buy", "bad", "40"), "an unknown bait")
		expect(not handler(player, "equip", "bread_bite") and not handler(player, "commit"), "not owned; unknown command")
		local b = assert(handler(player, "buy", "bread_bite", "40"))
		expect(b.owned.bread_bite and b.owned.kelp_roll and b.cash == "1600" and b.equipped == "bread_bite", "one request buys and equips")
		expectEqual(handler(player, "buy", "bread_bite", "40").cash, "1600", "a duplicate tap costs nothing")
		expectEqual(handler(player, "buy", "reef_shrimp", "1600").cash, "0", "another purchase, exact change")
		expectEqual(handler(player, "equip", "bread_bite").equipped, "bread_bite", "a free switch back")
		expectEqual(w.live.coins, "0", "... for nothing")
		local quote = assert(handler(player, "details", "kelp_roll"))
		expect(quote.current.multiplier == 3 and quote.selected.multiplier == 5, "current 2 + 1, selected 2 + 3")
		local nsp = if Config.expansionEnabled() then 9 else 6 -- (phase 20) nine species with the expansion
		expect(#quote.selected.variants.outcomes == 6 * nsp and quote.price == "200000" and quote.permanent, "36 pairs, the price, permanent")
		expect(#quote.selected.outcomes == nsp and #quote.selected.rarity.outcomes == 6, "six species, six rarities")
		expectEqual(quote.stage, 3, "the Kelp Forest at 200 m")
		expect(quote.specimen and #quote.specimen.sizes == 4 and #quote.specimen.mutations == 4 and #quote.specimen.yields == 9, "the independent size / mutation / earnings tables")
		expect(#quote.auto.variants.outcomes == 6 * nsp and #quote.boosted.variants.outcomes == 6 * nsp, "the routes without a bait bonus are disclosed too")
		expect(not handler(player, "setFeast", true), "no pass: not switched on")
		w.owns = true
		expect(handler(player, "setFeast", true).feastEnabled, "the pass: switched on")
		local feast = assert(handler(player, "details", "royal_feast"))
		expect(feast.hasAccess == true and feast.passId == 1234 and feast.selected.multiplier == 6 and feast.withoutFeast.multiplier == 3, "the Feast quote: (2 + 1) x 2 against 3")
		ready = false
		expect(not handler(player, "buy", "kelp_roll", "200000") and not handler(player, "equip", "kelp_roll"), "no Details path: paid modifiers are closed")
		expect(not handler(player, "setFeast", false).feastEnabled, "switching off still works")
		expectEqual(handler(player, "read").detailsReady, false, "detailsReady false")
		expectEqual(w.live.bait.owned.kelp_roll, true, "the sparse zero was migrated by the first committed change")
	end)

	test("migration: a phase 8 save (schema 3) gets its bag once; cash, Strength, the gym, the tank and the depth record are untouched; the old ladder is inert; training ahead never unlocks", function()
		local old = Profile.new(0)
		expect(Profile.dock(old, 0, 1, KOI, { size = "Giant", mutation = "Gilded" }), "a fish in the tank")
		old.slots[1].pinned = true
		old.slots[1].tierName, old.slots[1].tier = nil, 1 -- (as a save of that time: no rarity on the copy)
		old.schema, old.bait, old.baits, old.pearl, old.aurora = 3, 3, { true, true, true }, 5, nil
		old.coins, old.milli, old.strength, old.bestLanded, old.catches = "123456789012345678901234567890", 77, 1300, 2600, 9
		old.gym = { schema = 1, barId = 4, level = 6, xp = 55 }
		old.log = { [KOI] = 9 }
		local function saved()
			return JSON.decode(JSON.encode(old))
		end
		local m = Profile.migrate(saved())
		expectEqual(m.schema, 6, "schema")
		expectEqual(m.coins, old.coins, "cash untouched")
		expectEqual(m.milli, 77, "milli untouched")
		expectEqual(m.strength, 1300, "Strength untouched")
		expectEqual(m.bestLanded, 2600, "the depth record is kept exactly")
		expect(m.gym.barId == 4 and m.gym.level == 6 and m.gym.xp == 55, "the gym untouched")
		expect(m.slots[1].speciesId == KOI and m.slots[1].size == "Giant" and m.slots[1].mutation == "Gilded" and m.slots[1].pinned == true, "the tank untouched")
		expect(m.slots[1].tierName == "Common" and m.slots[1].depthVersion == nil, "the old copy gets its legacy rarity as a label and no version")
		expect(type(m.bait) == "table" and m.bait.version == 2 and next(m.bait.owned) == nil and m.bait.stock == nil and m.bait.equipped == nil and m.bait.feast == false, "an empty version 2 bag, a bare chain, Feast off")
		expect(m.ladderBait == 3 and m.baits[3] == true and m.pearl == 5, "the old ladder stays as inert data")
		expectEqual(m.aurora, false, "no Aurora Pearl")
		m.bait.owned.bread_bite = true
		expect(Profile.migrate(m) == m and m.bait.owned.bread_bite == true and m.ladderBait == 3, "idempotent")
		m.schema = 3 -- (even if the mark were lost)
		expect(Profile.migrate(m).bait.owned.bread_bite == true and m.ladderBait == 3 and m.coins == old.coins, "a second conversion changes nothing")
		local p = Profile.restore(saved(), 0)
		expect(p.schema == 6 and p.coins == old.coins and p.strength == 1300 and p.bestLanded == 2600 and p.gym.barId == 4, "restore migrates")
		expect(p.slots[1].size == "Giant" and p.slots[1].pinned == true and p.catches == 9, "restore keeps the tank and the log")
		expectEqual(Profile.slotRate(p, 1), "5", "the old Giant Gilded Koi keeps its historical rate: $1 x 2.5 x 2")
		expect(p.ladderBait == 3 and p.baits[3] == true and type(p.bait) == "table", "restore keeps the inert ladder beside the bag")
		expectEqual(Profile.baseLuck(p), 2, "the old ladder gives no luck: base 2")
		expectEqual(Profile.baitUnlocked(p, "crown_claw"), true, "2,600 m landed: Crown Claw (2,500 m) is unlocked")
		expectEqual(Profile.baitUnlocked(p, "abyss_tuna"), false, "Abyss Tuna (5,000 m) is not")
		expect(Profile.setStrength(p, 300000), "train far ahead")
		expectEqual((Profile.reach(p)), 600000, "the reach is 600,000 m")
		expectEqual(Profile.baitUnlocked(p, "cosmic_starfruit"), false, "training ahead never unlocks a bait")
		expect(Profile.recordLanding(p, 499999.9), "a landing one metre short")
		expectEqual(Profile.baitUnlocked(p, "cosmic_starfruit"), false, "499,999 m: still locked")
		expect(Profile.recordLanding(p, 500000), "a confirmed landing at 500,000 m")
		expectEqual(Profile.baitUnlocked(p, "cosmic_starfruit"), true, "unlocked for good")
		expect(Profile.recordLanding(p, 10), "a shallow landing later")
		expectEqual(Profile.baitUnlocked(p, "cosmic_starfruit"), true, "... and it stays unlocked")
		-- a save without a depth record gets what its catch log proves, never its Strength
		local bare = saved()
		bare.bestLanded = nil
		bare.log = { [Config.creatures[ZONES[5].id][2].id] = 1 }
		expectEqual(Profile.migrate(bare).bestLanded, ZONES[5].depth, "a catch in zone 5 proves 1,000 m")
		-- through the Store: loaded as version 3, saved as the current version, the untouched save travels along
		local backend = Store.memoryBackend(JSON)
		backend.docs.u_9 = JSON.decode(JSON.encode({ version = 3, rev = 5, savedAt = 0, data = old }))
		local store = testStore({ backend = backend, jobId = "job-A" })
		local loaded, mode = store.load(9)
		expect(mode == "datastore" and loaded.schema == 6 and loaded.coins == old.coins and loaded.gym.barId == 4, "loaded and migrated")
		expectEqual(store.release(9), true, "saved")
		local doc = backend.docs.u_9
		expect(doc.version == 6 and doc.data.schema == 6 and type(doc.data.bait) == "table" and doc.data.bait.version == 2 and doc.data.coins == old.coins, "saved as the current version (6) with its bag")
		expect(doc.backup.version == 3 and doc.backup.data.bait == 3 and doc.backup.data.coins == old.coins, "backup: the untouched version 3 save")
		expectEqual(type(Profile.migrations[3]), "function", "from version 3 (the Bait Shop)")
		expectEqual(type(Profile.migrations[5]), "function", "from version 5 (bait in portions, no rarity on a copy)")
		expectEqual(Store.VERSION, 6, "Store.VERSION")
	end)

	test("reconcile: a bait bought, a baited catch committed and the Aurora Pearl bought in writes whose answers were lost are folded in exactly once; nothing of the bait is consumed", function()
		local base = Profile.new(0)
		base.coins = "1000"
		local stored = JSON.decode(JSON.encode(base))
		stored.coins = "960"
		stored.bait.owned = { bread_bite = true }
		stored.bait.equipped = "bread_bite"
		stored.bait.lastPurchase = { serial = 1, id = "bread_bite", permanent = true, alreadyOwned = false, cost = "40" }
		Profile.reconcile(base, stored)
		expect(base.coins == "960" and base.bait.owned.bread_bite == true and base.bait.equipped == "bread_bite", "the purchase is taken over with its exact debit: owned and equipped")
		expectEqual(base.bait.lastPurchase.serial, 1, "its serial is known now")
		Profile.reconcile(base, stored)
		expect(base.coins == "960" and base.bait.owned.bread_bite == true, "never twice")
		-- a free re-buy (already owned) whose answer was lost: no debit
		stored.bait.lastPurchase = { serial = 2, id = "bread_bite", permanent = true, alreadyOwned = true, cost = "0" }
		Profile.reconcile(base, stored)
		expect(base.coins == "960" and base.bait.lastPurchase.serial == 2, "an already-owned purchase debits nothing")
		-- a baited catch written durably whose answer was lost: its copy, exactly as committed
		local fish = CatchMath.forBaitService({ serial = 1, manual = true, auto = false, useCharge = false, perfect = false, normalLuck = 2, baitId = "bread_bite", feast = false,
			startStrength = 6, landedMeters = 12, rollSeed = 5, specimenUid = 1, specimenTickets = { size = 9000, mutation = 9700, yieldTicket = 10000 } }, 1, 5, 1, function()
			return { NextInteger = function(_, _, high)
				return (high == 6 or high == 9) and 1 or 132001 -- Sunstar Koi, the first Uncommon ticket at L = 3 (six or, with the expansion, nine species)
			end }
		end)
		expect(fish.speciesId == KOI and fish.tierName == "Uncommon" and fish.size == "Large" and fish.mutation == "Gilded" and fish.yieldPct == 400, "the committed copy: an Uncommon Large Gilded 400 % Koi")
		fish.serial, fish.depth = 1, 12
		stored.bait.slamSerial = 1
		stored.bait.lastSlam = fish
		stored.pendingCatch = Profile.pendingFrom(fish, { baitSerial = 1, boosted = false, paid = true })
		stored = JSON.decode(JSON.encode(stored))
		local catches = base.catches
		Profile.reconcile(base, stored)
		expectEqual(base.catches, catches + 1, "the catch is counted")
		expect(base.bait.owned.bread_bite == true and base.bait.equipped == "bread_bite" and base.bait.stock == nil, "nothing of the bait is consumed")
		local pending = base.pendingCatch
		expect(pending.speciesId == KOI and pending.size == "Large" and pending.mutation == "Gilded" and pending.yieldPct == 400, "the catch waits as the pending catch, with its traits")
		expect(pending.tierName == "Uncommon" and pending.tier == 2 and pending.depthVersion == 2 and pending.catchMeters == 12, "... its own rarity and its landing")
		expect(pending.baitSerial == 1 and pending.paid == true, "marked as that slam's, paid-derived")
		expectEqual(Profile.specimenRate(base, pending), "24", "an Uncommon Koi ($2) x 1.5 x 2 x 4")
		expectEqual(base.bestLanded, 12, "its landing is on record")
		Profile.reconcile(base, stored)
		expectEqual(base.catches, catches + 1, "never twice")
		-- the Aurora Pearl
		stored.aurora = true
		stored.paid.aurora = "500"
		Profile.reconcile(base, stored)
		expect(base.aurora == true and base.coins == "460" and base.paid.aurora == "500", "taken over and paid for")
		Profile.reconcile(base, stored)
		expectEqual(base.coins, "460", "never twice")
	end)
end
