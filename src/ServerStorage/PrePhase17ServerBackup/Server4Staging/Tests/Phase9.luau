--!nonstrict
-- LIFT THE OCEAN! / self-tests, part four (phase 9, the owner's Bait-Market kit): the kit's luck
-- formula, the 12 foods, BaitService on stand-in services and a stand-in profile transaction (the
-- kit's own Server/Tests/Spec.luau ported to the game's profile: `coins`, `bestLanded`, `bait`), the
-- brief's acceptance numbers, the Bait Shop migration and the lost-answer reconcile.
-- A child of the Tests module, like Phase7 / Phase8: Tests.run() calls the function below with its
-- `test` and helpers, so these tests count in the same "[OceanTests] N passed, M failed".
-- (The same rules through the remotes and LiftService's adapter: the integration cases of the
-- working tools, ServerStorage.Server4Staging.ZCases, 23 and up.)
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
	local Income = Cash.Income

	local function zeros(lead, count)
		return lead .. string.rep("0", count)
	end
	local function fmt(x)
		return string.format("%.8f", x)
	end
	local STARFRUIT_PRICE = "32000000000000000000000000000000000000" -- $32Ud (phase 12: the Ocean-Economy kit's Income.bait; it was $40Dc)

	-- the brief's table: id, name, biome, first landed metres, pack price (text; phase 12: the
	-- Ocean-Economy kit's Data/Bait.csv = eight seconds of the local Rare's base rate), luck added,
	-- and Bait-Prices.csv: Rare+ % at base 2, Rare+ % with Feast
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
	}

	-- BaitService on stand-ins (the kit's Tests/Mocks.luau): a profile transaction that runs every
	-- transform twice (a discarded retry first), stand-in players, policy and marketplace.
	-- w.status = "allowed" | "missing" | "blocked" | "departed" | "error"; w.failure = "none" | "down"
	-- | "station" | "ack" | "catch"; w.U = the uniform of the next roll; w.owns / w.marketError.
	local function world(options)
		options = options or {}
		local w = { status = "allowed", failure = "none", U = 0.01, owns = false, marketError = false, marketCalls = 0 }
		local player = { UserId = 43 }
		w.player = player
		w.current = player
		w.live = { coins = "2000", bestLanded = 0, caught = {} }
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
			return w.failure ~= "station" and id ~= nil and serial ~= nil and BigCash.valid(price) and price == Income.bait[id]
		end
		function api.acceptedAttempt(p, serial)
			if p.active and p.active.serial == serial then
				-- (phase 12) like the game's adapter, the accepted attempt carries its specimen: size and
				-- mutation rolled once by the game, ONE yield ticket, the profile's next uid and the landing
				if w.rawAttempt then
					return p.active -- exactly what the test wrote, nothing filled in
				end
				local a = copy(p.active)
				a.size = a.size or "Standard"
				a.mutation = a.mutation or "Natural"
				if a.yieldTicket == nil then
					a.yieldTicket = w.yieldTicket or 1
				end
				a.specimenUid = a.specimenUid or (#p.caught + 1)
				if a.startStrength == nil then
					a.startStrength, a.landedMeters = w.startStrength, w.landedMeters
				end
				return a
			end
			return nil
		end
		function api.applyCatch(p, _, result)
			table.insert(p.caught, result.id)
			p.lastCatch = copy(result) -- (phase 12) what the game's adapter would persist: uid, size, mutation, yieldPct, catchMeters
			p.active = nil
			return w.failure ~= "catch"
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
		w.server = BaitService.new(api, {
			feast = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = options.passId or 1234, targetRobux = 599, multiplier = 2 },
			players = players,
			policy = policy,
			marketplace = market,
			rng = { NextNumber = function()
				return w.U
			end },
		})
		function w.reset(price, depth)
			w.live = { coins = price, bestLanded = depth, caught = {} }
			w.status, w.current, w.owns, w.failure, w.marketError = "allowed", player, false, "none", false
		end
		function w.quote(id, stage, base, feastOwned)
			return w.server:Quote(id, w.live, { stage = stage, base = base, eligible = true, feastOwned = feastOwned })
		end
		return w
	end

	test("phase 9 acceptance: the brief's odds come out of the ONE pool that is rolled (bare 18.18181818 %, Bread 25 %, Starfruit 72.72727273 % / 84.21052632 % with Feast, 81x = 90 % and 0.009 % Secret, 100x = 91.74311927 % and 0.00917431 %)", function()
		local bare = LuckyOdds.Bait(1, 2, 0, false, false)
		expectEqual(bare.multiplier, 2, "bare luck at the ordinary base")
		expectEqual(fmt(LuckyOdds.RarePlus(bare)), "18.18181818", "bare Rare+")
		local bread = LuckyOdds.Bait(1, 2, 1, false, false)
		expectEqual(bread.multiplier, 3, "Bread Bite luck")
		expectEqual(fmt(LuckyOdds.RarePlus(bread)), "25.00000000", "Bread Bite Rare+")
		local star = LuckyOdds.Bait(12, 2, 22, false, false)
		expectEqual(star.multiplier, 24, "Cosmic Starfruit luck")
		expectEqual(fmt(LuckyOdds.RarePlus(star)), "72.72727273", "Cosmic Starfruit Rare+")
		local starFeast = LuckyOdds.Bait(12, 2, 22, false, true)
		expectEqual(starFeast.multiplier, 48, "Cosmic Starfruit + Feast luck")
		expectEqual(fmt(LuckyOdds.RarePlus(starFeast)), "84.21052632", "Cosmic Starfruit + Feast Rare+")
		local top = LuckyOdds.Bait(12, 5, 22, true, true)
		expectEqual(top.multiplier, 81, "Aurora + Cosmic Starfruit + Perfect + Feast = 81x")
		expectEqual(fmt(LuckyOdds.RarePlus(top)), "90.00000000", "81x Rare+")
		expectEqual(fmt(top.outcomes[6].percent), "0.00900000", "81x Secret")
		expectEqual(LuckyOdds.Bait(12, 5, 22, true, false).multiplier, 40.5, "without Feast: 40.5x")
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(12, 5, 22, true, false))), "81.81818182", "40.5x Rare+")
		local slam = LuckyOdds.Slam(12, 54, true, true)
		expectEqual(slam.multiplier, 100, "a paid slam is exactly 100 whatever the loadout")
		expectEqual(fmt(LuckyOdds.RarePlus(slam)), "91.74311927", "100x Rare+")
		expectEqual(fmt(slam.outcomes[6].percent), "0.00917431", "100x Secret")
		-- Balance.md: bare 2 -> 4, Trident Sushi 17 -> 34
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(1, 2, 0, false, true))), "30.76923077", "bare + Feast")
		expectEqual(fmt(LuckyOdds.Bait(1, 2, 0, false, false).outcomes[6].percent), "0.00181818", "bare Secret")
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(10, 2, 15, false, false))), "65.38461538", "Trident Sushi")
		expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(10, 2, 15, false, true))), "79.06976744", "Trident Sushi + Feast")
		-- Catch-Odds.csv, first row: the bare chain at 2
		local csv = { "60.00000000", "21.81818182", "14.54545455", "3.27272727", "0.36181818", "0.00181818" }
		for i, want in ipairs(csv) do
			expectEqual(fmt(bare.outcomes[i].percent), want, "bare chain, tier " .. i)
		end
		-- Bait-Prices.csv: every food at the ordinary base, without and with Feast
		for i, row in ipairs(FOODS) do
			expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(i, 2, row[6], false, false))), row[7], row[2] .. " Rare+")
			expectEqual(fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(i, 2, row[6], false, true))), row[8], row[2] .. " Rare+ with Feast")
		end
		-- the roll and the display are one function: the rolled row is the displayed row
		for _, pool in ipairs({ bare, bread, star, starFeast, top, slam }) do
			local shown = CatchMath.odds(pool.stage, pool.multiplier)
			for _, U in ipairs({ 1e-9, 0.3, 0.6, 0.7, 0.95, 0.99, 0.9999, 0.999999, 1 - 1e-12 }) do
				local row = LuckyOdds.Roll(pool, U)
				expectEqual(row.tierIndex, CatchMath.rollTier(U, pool.multiplier), "the same tier as CatchMath.rollTier at U " .. U)
				expectEqual(row.percent, shown[row.tierIndex].percent, "the rolled chance is the displayed chance")
				expectEqual(row.id, shown[row.tierIndex].id, "the rolled creature is the displayed creature")
			end
		end
		-- sizes and mutations: the odds screens read the very weights the rolls use
		local variants = CatchMath.variantTable()
		local wantSizes = { { "Standard", 85 }, { "Large", 12.5 }, { "Giant", 2.4 }, { "Colossal", 0.1 } }
		local wantMutations = { { "Natural", 96 }, { "Gilded", 3 }, { "Prismatic", 0.9 }, { "Celestial", 0.1 } }
		for i = 1, 4 do
			expect(variants.sizes[i].name == wantSizes[i][1] and math.abs(variants.sizes[i].percent - wantSizes[i][2]) < 1e-9, "size " .. i)
			expect(variants.mutations[i].name == wantMutations[i][1] and math.abs(variants.mutations[i].percent - wantMutations[i][2]) < 1e-9, "mutation " .. i)
			expectNear(variants.sizes[i].percent, 100 * CatchMath.variantOdds().sizes[variants.sizes[i].name], 1e-12, "size odds " .. i)
		end
		expectEqual(CatchMath.rollSize(0.8499), "Standard", "rollSize just under 85 %")
		expectEqual(CatchMath.rollSize(0.85), "Large", "rollSize at 85 %")
		expectEqual(CatchMath.rollMutation(0.9999), "Celestial", "rollMutation in the last 0.1 %")
	end)

	test("the 12 foods: the kit's exact prices, depths and bonuses; a pack costs eight seconds of the local Rare fish's base income; passId is 0", function()
		expectEqual(#BaitCatalog, 12, "twelve foods")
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
			expectEqual(item.price, row[5], "exact pack price " .. i)
			expectEqual(item.price, Income.bait[item.id], "price = Income.bait " .. i)
			expectEqual(item.bonus, row[6], "luck added " .. i)
			expect(item.stage == i and item.index == i and item.uses == 5, "stage, index, five uses " .. i)
			local rare = Config.creatures[ZONES[i].id][3]
			expectEqual(item.price, BigCash.mulSmall(Cash.rate(rare.id, "Standard", "Natural", 0), 8), "eight seconds of " .. rare.name)
			if i > 1 then
				expect(BigCash.compare(item.price, BaitCatalog[i - 1].price) > 0 and item.bonus > BaitCatalog[i - 1].bonus, "rising " .. i)
			end
			local copy = Profile.foodAt(item.id)
			expect(copy.price == item.price and copy.depth == item.depth and copy.bonus == item.bonus and copy.biome == item.zone and copy.zone == i, "Profile.foodAt " .. i)
		end
		expectEqual(RoyalFeast.passId, 0, "the Royal Feast pass id is 0 until the owner sets it")
		expectEqual(RoyalFeast.targetRobux, 599, "design price")
		expectEqual(RoyalFeast.multiplier, 2, "2x")
		expectEqual(Config.tuning.aurora.price, "500", "the Aurora Pearl costs $500")
	end)

	test("kit spec: every quote carries the pools the roll uses (12 foods x 12 biomes x base 2 / 5 x Feast), ticket boundaries included", function()
		local w = world()
		local base6 = { 66000, 24000, 8000, 1800, 199, 1 }
		local function checkPool(p, stage, multiplier, label)
			expectEqual(p.multiplier, multiplier, label .. " multiplier")
			expectEqual(p.total, 90000 + multiplier * 10000, label .. " total")
			local ref = LuckyOdds.Pool(stage, multiplier)
			local run, percent = 0, 0
			for i, row in ipairs(p.outcomes) do
				expectEqual(row.id, Config.creatures[ZONES[stage].id][i].id, label .. " creature " .. i)
				expectEqual(row.weight, base6[i] * (i >= 3 and multiplier or 1), label .. " weight " .. i)
				expect(row.percent > 0 and row.percent == ref.outcomes[i].percent, label .. " percent " .. i)
				expectEqual(LuckyOdds.Roll(ref, (run + 1e-6) / ref.total).id, row.id, label .. " lower boundary " .. i)
				run = run + row.weight
				expectEqual(LuckyOdds.Roll(ref, run / ref.total).id, row.id, label .. " upper boundary " .. i)
				percent = percent + row.percent
			end
			expectNear(percent, 100, 1e-9, label .. " percent sum")
			expectNear(p.rarePlus, 100 * multiplier / (9 + multiplier), 1e-9, label .. " Rare or better = L / (9 + L)")
		end
		local check = { coins = "0", bestLanded = 500000, caught = {}, bait = { stock = {} } }
		for _, item in ipairs(BaitCatalog) do
			check.bait.equipped = item.id
			check.bait.stock[item.id] = 1
			for stage = 1, 12 do
				for _, base in ipairs({ 2, 5 }) do
					for _, enabled in ipairs({ false, true }) do
						check.bait.feast = enabled
						local context = { stage = stage, base = base, eligible = true, feastOwned = enabled }
						local label = item.id .. " stage " .. stage .. " base " .. base .. (enabled and " feast" or "")
						local q = w.server:Quote(item.id, check, context)
						expect(q and q.unlocked and q.price == item.price and q.uses == 5 and q.stock == 1 and q.kind == "bait", label .. " quote")
						local combined = (base + item.bonus) * (enabled and 2 or 1)
						checkPool(q.pools.plain, stage, base, label .. " plain")
						checkPool(q.pools.plainPerfect, stage, base * 1.5, label .. " plainPerfect")
						checkPool(q.pools.current, stage, combined, label .. " current")
						checkPool(q.pools.currentPerfect, stage, combined * 1.5, label .. " currentPerfect")
						checkPool(q.pools.selected, stage, combined, label .. " selected")
						checkPool(q.pools.selectedPerfect, stage, combined * 1.5, label .. " selectedPerfect")
						expect(q.luck.current == combined and q.luck.selected == combined, label .. " luck")
						local buy = w.server:Quote("royal_feast", check, context)
						checkPool(buy.pools.selected, stage, 2 * (base + item.bonus), label .. " feast selected")
						checkPool(buy.pools.selectedPerfect, stage, 3 * (base + item.bonus), label .. " feast selectedPerfect")
						checkPool(buy.pools.withoutFeast, stage, base + item.bonus, label .. " withoutFeast")
						checkPool(buy.pools.withoutFeastPerfect, stage, 1.5 * (base + item.bonus), label .. " withoutFeastPerfect")
						expect(buy.kind == "feast" and buy.owned == enabled and buy.robux == 599 and buy.configured == true and buy.price == nil, label .. " feast quote")
					end
					local slam = LuckyOdds.Slam(stage, base, true, true)
					checkPool({ multiplier = slam.multiplier, total = slam.total, outcomes = slam.outcomes, rarePlus = LuckyOdds.RarePlus(slam) }, stage, 100, "100x stage " .. stage)
				end
			end
			check.bait.stock[item.id] = nil
		end
		-- a player who may not use paid-odds items still gets a quote: nothing applies, nothing can be bought
		check.bait.equipped, check.bait.feast = "cosmic_starfruit", true
		check.bait.stock.cosmic_starfruit = 5
		local closed = w.server:Quote("cosmic_starfruit", check, { stage = 12, base = 2, eligible = false, feastOwned = true })
		expect(closed.eligible == false and closed.pools.current.multiplier == 2 and closed.equipped == nil and closed.feastOn == false, "not eligible: the bare chain")
		expectEqual(closed.stock, 5, "the stock is still shown")
		expectEqual(w.server:Quote("no_such_food", check, { stage = 1, base = 2, eligible = true }), nil, "unknown id")
		expectEqual(w.server:Quote("bread_bite", check, { stage = 13, base = 2, eligible = true }), nil, "unknown biome")
		expectEqual(w.server:Quote("bread_bite", check, { stage = 1, base = 3, eligible = true }), nil, "only the 2x or 5x base")
		-- seen: the player's own log decides
		local seen = w.server:Quote("bread_bite", check, { stage = 1, base = 2, eligible = true, seen = function(id)
			return id == KOI
		end })
		expect(seen.pools.plain.outcomes[1].seen == true and seen.pools.plain.outcomes[6].seen == false, "seen flags")
		expectEqual(#seen.variants.sizes, 4, "four sizes")
		expectEqual(#seen.variants.mutations, 4, "four mutations")
	end)

	test("kit spec: the 12 exact prices; the depth gate at every boundary (one metre short is locked); one dollar short is refused; exact change leaves 0; exactly $32Ud buys five Cosmic Starfruit portions", function()
		local w = world()
		for i, item in ipairs(BaitCatalog) do
			local price = item.price
			expectEqual(price, FOODS[i][5], "price of " .. item.id)
			if item.depth > 0 then
				w.reset(price, item.depth - 1)
				expectEqual(w.quote(item.id, i, 2).unlocked, false, item.id .. " is locked one metre short")
				expectEqual(w.quote(item.id, i, 2).needDepth, item.depth, item.id .. " needDepth")
				local bought, why = w.server:Buy(w.player, item.id, 1)
				expect(bought == nil and why == "Locked", item.id .. " cannot be bought one metre short: " .. tostring(why))
				expect(w.live.coins == price and w.live.bait == nil, item.id .. ": nothing changed")
				if i > 1 then
					expectEqual(w.quote(BaitCatalog[i - 1].id, i, 2).unlocked, true, "the earlier food stays unlocked")
				end
			end
			w.reset(BigCash.sub(price, "1"), item.depth)
			expectEqual(w.quote(item.id, i, 2).unlocked, true, item.id .. " is unlocked at its depth")
			local short, why = w.server:Buy(w.player, item.id, 1)
			expect(short == nil and why == "NotEnoughCoins", item.id .. " one dollar short: " .. tostring(why))
			expect(w.live.coins == BigCash.sub(price, "1") and w.live.bait == nil, item.id .. ": the short wallet is untouched")
			w.reset(price, item.depth)
			local exact = w.server:Buy(w.player, item.id, 1)
			expect(exact and exact.cost == price and exact.units == 5 and exact.equipped == true, item.id .. " bought with exact change")
			expectEqual(w.live.bait.stock[item.id], 5, item.id .. ": five portions")
			expectEqual(w.live.coins, "0", item.id .. ": exact change leaves 0")
			expectEqual(w.live.bait.equipped, item.id, item.id .. ": an empty chain takes the food")
			w.reset(BigCash.add(price, "1"), item.depth + 7)
			expectEqual(w.server:Buy(w.player, item.id, 1).units, 5, item.id .. " bought with a dollar to spare")
			expectEqual(w.live.coins, "1", item.id .. ": one dollar left")
		end
		w.reset(STARFRUIT_PRICE, 500000)
		local pack = w.server:Buy(w.player, "cosmic_starfruit", 1)
		expect(pack and pack.cost == STARFRUIT_PRICE, "the Cosmic Starfruit pack")
		expectEqual(w.live.coins, "0", "exactly $32Ud leaves zero")
		expectEqual(w.live.bait.stock.cosmic_starfruit, 5, "five Cosmic Starfruit portions")
	end)

	test("kit spec: policy failures fail closed; purchase retries never double; a lost answer is Reconcile; equip; five commits use five portions and clear the selection; a manual attempt that also claims AUTO, and a 100x attempt, are refused", function()
		local w = world()
		local a, b = BaitCatalog[1].id, BaitCatalog[2].id
		w.reset("5000", 0)
		for _, scenario in ipairs({ "missing", "blocked", "departed", "error" }) do
			w.status, w.current = scenario, w.player
			expectEqual(w.server:Eligible(w.player), false, "not eligible when " .. scenario)
			w.current = w.player
			expect(not w.server:Buy(w.player, a, 1) and w.live.coins == "5000", "no purchase when " .. scenario)
			w.current = w.player
			expect(not w.server:SetFeast(w.player, true), "no Feast when " .. scenario)
			w.current = w.player
			expect(w.server:FeastAccess(w.player) == nil, "no Feast access when " .. scenario)
		end
		w.reset("5000", 0)
		expect(not w.server:Buy(w.player, "wrong", 1) and not w.server:Buy(w.player, b, 1), "unknown and locked food")
		expect(not w.server:Buy(w.player, a, 0) and not w.server:Buy(w.player, a, 0 / 0) and not w.server:Buy(w.player, a, 1.5), "bad serials")
		expect(not w.server:Equip(w.player, a), "nothing to equip yet")
		for _, e in ipairs({ "down", "station" }) do
			w.failure = e
			local got, why = w.server:Buy(w.player, a, 1)
			expect(got == nil and w.live.bait == nil and w.live.coins == "5000", "nothing bought when " .. e)
			expectEqual(why, e == "down" and "Reconcile" or "Stale", "why when " .. e)
		end
		w.failure = "ack"
		local lost, lostWhy = w.server:Buy(w.player, a, 1)
		expect(lost == nil and lostWhy == "Reconcile", "the answer was lost")
		w.failure = "none"
		local again = w.server:Buy(w.player, a, 1)
		expect(again and again.id == a and w.live.bait.stock[a] == 5, "the same serial returns the saved purchase: five portions, not ten")
		expect(w.live.coins == "4960" and w.live.bait.equipped == a, "debited once, loaded on the empty chain")
		expectEqual(w.server:Buy(w.player, a, 1).serial, 1, "and again: still that purchase")
		expectEqual(w.live.coins, "4960", "still debited once")
		w.live.bestLanded = 50
		expect(not w.server:Buy(w.player, b, 1), "a used serial buys nothing else")
		local second = w.server:Buy(w.player, b, 2)
		expect(second and second.id == b and second.equipped == false, "the second food goes to the bag")
		expect(not w.server:Buy(w.player, a, 1) and w.live.bait.equipped == a, "an old serial is refused; the selection stays")
		expect(w.live.bait.stock[a] == 5 and w.live.bait.stock[b] == 5, "five and five")
		expectEqual(w.live.coins, "3360", "5000 - 40 - 1600")
		expect(w.server:Equip(w.player, b) and w.live.bait.equipped == b, "equip the bag's food")
		expect(w.server:Equip(w.player, nil) and not w.live.bait.equipped, "remove it")
		expect(w.server:Equip(w.player, a), "equip Bread Bite")
		expect(not w.server:Equip(w.player, "wrong"), "unknown food")
		w.live.aurora = true
		local function attempt(n)
			return { serial = n, auto = false, manual = true, useCharge = false, normalLuck = 5, baitId = a, stage = 2, perfect = true, feast = false }
		end
		expect(not w.server:CommitBait(w.player, 1), "no active attempt")
		for key, value in pairs({ auto = true, manual = false, useCharge = true, normalLuck = 2, feast = true, stage = 13, perfect = 1, baitId = b, serial = 2 }) do
			w.live.active = attempt(1)
			w.live.active[key] = value
			expect(not w.server:CommitBait(w.player, 1) and w.live.bait.stock[a] == 5 and #w.live.caught == 0, "refused with " .. key .. " = " .. tostring(value))
		end
		w.live.active = attempt(1)
		w.status = "blocked"
		expect(not w.server:CommitBait(w.player, 1) and not w.server:Equip(w.player, b), "a restricted player uses no food")
		expect(w.server:Equip(w.player, nil) and not w.live.bait.equipped, "... but can always remove it")
		expect(w.live.bait.stock[a] == 5 and w.live.bait.stock[b] == 5, "... and keeps the stock")
		w.status = "allowed"
		expect(w.server:Equip(w.player, a), "equip again")
		for _, e in ipairs({ "catch", "down" }) do
			w.failure = e
			expect(not w.server:CommitBait(w.player, 1) and #w.live.caught == 0 and w.live.bait.stock[a] == 5, "nothing spent when " .. e)
		end
		w.failure = "ack"
		w.U = 1 - 1e-9 -- the Secret of zone 2
		local unsure, unsureWhy = w.server:CommitBait(w.player, 1)
		expect(unsure == nil and unsureWhy == "Reconcile", "the answer was lost")
		w.failure = "none"
		w.U = 0.01 -- a second roll would be a Common: there is none
		local won = w.server:CommitBait(w.player, 1)
		expect(won ~= nil, "the same serial returns the saved catch")
		expectEqual(won.id, Config.creatures[ZONES[2].id][6].id, "the catch rolled the first time")
		expectEqual(won.multiplier, (5 + 1) * 1.5, "luck (5 + 1) x 1.5")
		expect(won.unitsAfter == 4 and won.baitId == a and won.feast == false and won.paidDerived == true, "the saved result")
		expect(w.live.bait.stock[a] == 4 and #w.live.caught == 1, "one portion, one catch")
		for n = 2, 5 do
			w.live.active = attempt(n)
			expectEqual(w.server:CommitBait(w.player, n).id, Config.creatures[ZONES[2].id][1].id, "commit " .. n)
			expectEqual(w.server:CommitBait(w.player, n).unitsAfter, 5 - n, "the repeat of commit " .. n .. " spends nothing more")
		end
		w.live.active = attempt(6)
		expect(not w.server:CommitBait(w.player, 1) and not w.server:CommitBait(w.player, 6), "an old serial, and no food left on the chain")
		expect(not w.live.bait.equipped and w.live.bait.stock[a] == 0 and w.live.bait.stock[b] == 5, "the fifth portion cleared the selection; the bag is untouched")
		expect(#w.live.caught == 5 and not w.server:Equip(w.player, a), "five catches; nothing left to equip")
	end)

	test("kit spec: Royal Feast: ownership only from the pass check (never with pass id 0), the switch proves nothing, pass-only and stacked catches, the recheck on every use, the 81x ceiling", function()
		-- pass id 0: not on sale, Roblox is never asked, nothing can be switched on
		local closed = world({ passId = 0 })
		closed.owns = true
		local offer = closed.server:Quote("royal_feast", closed.live, { stage = 1, base = 2, eligible = true, feastOwned = false })
		expect(offer.configured == false and offer.owned == false and offer.robux == 599, "not on sale yet")
		expectEqual(closed.server:Configured(), false, "not configured")
		expectEqual(closed.server:Owns(closed.player), nil, "no ownership with id 0")
		expect(not closed.server:SetFeast(closed.player, true), "cannot be switched on")
		expectEqual(closed.marketCalls, 0, "the marketplace was never asked")

		local w = world()
		local a, b = BaitCatalog[1].id, BaitCatalog[2].id
		w.reset("5000", 50)
		w.live.aurora = true
		expect(w.server:Buy(w.player, b, 1), "Reef Shrimp")
		expect(w.server:Equip(w.player, nil), "a bare chain")
		local q = w.quote("royal_feast", 2, 5, false)
		expect(q.owned == false and not w.server:SetFeast(w.player, true), "not owned: the switch stays off")
		w.live.bait.feast = true -- a forged preference proves nothing
		w.live.active = { serial = 6, auto = false, manual = true, useCharge = false, normalLuck = 5, stage = 2, perfect = true, feast = true }
		expect(not w.server:CommitBait(w.player, 6), "no Feast effect without ownership")
		w.live.bait.feast = false
		w.owns = true
		expect(w.server:Owns(w.player) == true and w.server:FeastAccess(w.player) == true, "Roblox says owned")
		expect(w.server:SetFeast(w.player, true) and w.live.bait.feast == true, "switched on")
		w.live.active = { serial = 6, auto = false, manual = true, useCharge = false, normalLuck = 5, stage = 2, perfect = true, feast = true }
		w.owns = false
		expect(not w.server:CommitBait(w.player, 6), "ownership is asked again on every use")
		w.owns = true
		w.marketError = true
		expect(not w.server:CommitBait(w.player, 6), "a failing ownership check commits nothing")
		w.marketError = false
		w.status = "blocked"
		expect(not w.server:CommitBait(w.player, 6), "a restricted player gets no Feast")
		expect(w.server:SetFeast(w.player, false), "... but can switch it off")
		w.status = "allowed"
		expect(w.server:SetFeast(w.player, true), "on again")
		local solo = w.server:CommitBait(w.player, 6)
		expect(solo and solo.multiplier == 15 and solo.unitsAfter == nil and solo.feast and solo.paidDerived, "Feast alone: 5 x 1.5 x 2 = 15, no portion")
		expectEqual(w.live.bait.stock[b], 5, "the bag is untouched")
		expect(w.server:Equip(w.player, b), "Reef Shrimp on the chain")
		w.live.active = { serial = 7, auto = false, manual = true, useCharge = false, normalLuck = 5, stage = 2, perfect = true, feast = true, baitId = b }
		expectEqual(w.server:CommitBait(w.player, 7).multiplier, 21, "stacked: (5 + 2) x 1.5 x 2 = 21")
		expectEqual(w.server:CommitBait(w.player, 7).unitsAfter, 4, "one portion, once")
		expect(w.live.bait.stock[b] == 4 and #w.live.caught == 2, "two catches")
		expectEqual(w.live.bait.feast, true, "the preference stays on")
		w.reset(STARFRUIT_PRICE, 500000)
		w.live.aurora = true
		w.owns = true
		expect(w.server:SetFeast(w.player, true), "Feast on")
		expect(w.server:Buy(w.player, "cosmic_starfruit", 1), "Cosmic Starfruit")
		w.live.active = { serial = 1, auto = false, manual = true, useCharge = false, normalLuck = 5, stage = 12, perfect = true, feast = true, baitId = "cosmic_starfruit" }
		local top = w.server:CommitBait(w.player, 1)
		expectEqual(top.multiplier, 81, "the ceiling: (5 + 22) x 1.5 x 2 = 81")
		expectEqual(fmt(top.percent), fmt(LuckyOdds.Bait(12, 5, 22, true, true).outcomes[top.tierIndex].percent), "the saved chance is the pool's")
	end)

	test("phase 12: a baited catch carries exactly the attempt's specimen (size, mutation, ONE yield ticket, uid, landing): BaitService rolls none of them, a replay returns the saved record, an attempt without them is refused and spends nothing", function()
		local w = world()
		local a = BaitCatalog[1].id
		w.reset("5000", 0)
		expect(w.server:Buy(w.player, a, 1), "Bread Bite")
		w.rawAttempt = true
		w.U = 0.01 -- a Common: the Sunstar Koi
		local function attempt(serial, fields)
			local t = { serial = serial, auto = false, manual = true, useCharge = false, normalLuck = 2, baitId = a, stage = 1, perfect = false, feast = false,
				size = "Large", mutation = "Gilded", yieldTicket = 10000, specimenUid = 7, startStrength = 3, landedMeters = 10 }
			for key, value in pairs(fields or {}) do
				t[key] = value
			end
			return t
		end
		w.live.active = attempt(1)
		local got = w.server:CommitBait(w.player, 1)
		expect(got ~= nil and got.id == KOI and got.uid == 7 and got.size == "Large" and got.mutation == "Gilded", "the attempt's uid, size and mutation")
		expect(got.yieldPct == 400 and got.catchMeters == 6, "ticket 10,000 = 400 %; a 10 m dive of a 3 Strength player lands at 6 m")
		expectEqual(Cash.rate(got.id, got.size, got.mutation, 0, got.yieldPct, got.catchMeters), "12", "1 x 1.5 x 2 x 4")
		local handed = w.live.lastCatch
		expect(handed.uid == 7 and handed.size == "Large" and handed.mutation == "Gilded" and handed.yieldPct == 400 and handed.catchMeters == 6, "applyCatch is handed exactly that record")
		expect(w.live.bait.lastSlam.yieldPct == 400 and w.live.bait.lastSlam.uid == 7 and w.live.bait.stock[a] == 4, "saved with the one-portion debit")
		-- a replay of the serial, even with another ticket on the attempt: the saved record, nothing new
		w.live.active = attempt(1, { yieldTicket = 1, size = "Standard" })
		local again = w.server:CommitBait(w.player, 1)
		expect(again.yieldPct == 400 and again.size == "Large" and w.live.bait.stock[a] == 4 and #w.live.caught == 1, "the replay rolls and spends nothing")
		-- an attempt that does not carry its specimen is refused: nothing is rolled here in its place
		local bad = { { "size", false }, { "mutation", false }, { "yieldTicket", false }, { "specimenUid", false }, { "size", "Huge" }, { "mutation", "Shiny" },
			{ "yieldTicket", 0 }, { "yieldTicket", 10001 }, { "yieldTicket", 2.5 }, { "specimenUid", 0 }, { "specimenUid", "7" } }
		for _, row in ipairs(bad) do
			local t = attempt(2)
			if row[2] == false then
				t[row[1]] = nil
			else
				t[row[1]] = row[2]
			end
			w.live.active = t
			local none, why = w.server:CommitBait(w.player, 2)
			expect(none == nil and why == "Rejected", "refused with " .. row[1] .. " = " .. tostring(row[2]) .. ": " .. tostring(why))
			expect(w.live.bait.stock[a] == 4 and #w.live.caught == 1 and w.live.bait.lastSlam.serial == 1, "nothing spent, nothing caught")
		end
		-- every yield comes from the one table: the ticket decides, the roll U does not
		for serial, row in ipairs({ { 1, 100 }, { 3001, 115 }, { 9801, 400 } }) do
			w.live.active = attempt(serial + 1, { yieldTicket = row[1], specimenUid = 7 + serial, size = "Standard", mutation = "Natural" })
			w.U = serial == 2 and 0.999 or 0.01
			local r = w.server:CommitBait(w.player, serial + 1)
			expect(r ~= nil and r.yieldPct == row[2] and r.uid == 7 + serial, "ticket " .. row[1] .. " = " .. row[2] .. " %")
		end
		expectEqual(w.live.bait.stock[a], 1, "four portions used in all")
		-- a landing that is not in the picked creature's biome is not saved (nil = unknown)
		w.live.active = attempt(5, { landedMeters = 80, startStrength = 40, specimenUid = 11 })
		local far = w.server:CommitBait(w.player, 5)
		expect(far ~= nil and far.id == KOI and far.catchMeters == nil and far.yieldPct == 400, "a Shallows creature with an 80 m landing: no landing saved")
		-- the quote carries the disclosure
		local q = w.server:Quote(a, w.live, { stage = 11, base = 2, eligible = true, cosmicStage = 2, targetMeters = 250000 })
		expect(type(q.specimen) == "table" and #q.specimen.yields == 9 and q.specimen.yields[9].pct == 400 and q.specimen.totalPerRoll == 10000, "quote.specimen: the yields")
		expect(q.specimen.depthFactor == 8 and q.specimen.cosmicMultiplier == 100 and #q.specimen.voidBands == 8 and q.price == Income.bait[a], "the depth factor of the target landing, the owner's Cosmic multiplier, the exact price")
		local plain = w.server:Quote(a, w.live, { stage = 1, base = 2, eligible = true })
		expect(plain.specimen.depthFactor == nil and plain.specimen.cosmicMultiplier == 1 and #plain.specimen.voidBands == 0, "without a target landing: the tables only")
	end)

	test("migration: a phase 8 save (schema 3) gets its bag once; cash, Strength, the gym, the tank and the depth record are untouched; the old ladder is inert; training ahead never unlocks", function()
		local old = Profile.new(0)
		expect(Profile.dock(old, 0, 1, KOI, { size = "Giant", mutation = "Gilded" }), "a fish in the tank")
		old.slots[1].pinned = true
		old.schema, old.bait, old.baits, old.pearl, old.aurora = 3, 3, { true, true, true }, 5, nil
		old.coins, old.milli, old.strength, old.bestLanded, old.catches = "123456789012345678901234567890", 77, 1300, 2600, 9
		old.gym = { schema = 1, barId = 4, level = 6, xp = 55 }
		old.log = { [KOI] = 9 }
		local function saved()
			return JSON.decode(JSON.encode(old))
		end
		local m = Profile.migrate(saved())
		expectEqual(m.schema, 5, "schema")
		expectEqual(m.coins, old.coins, "cash untouched")
		expectEqual(m.milli, 77, "milli untouched")
		expectEqual(m.strength, 1300, "Strength untouched")
		expectEqual(m.bestLanded, 2600, "the depth record is kept exactly")
		expect(m.gym.barId == 4 and m.gym.level == 6 and m.gym.xp == 55, "the gym untouched")
		expect(m.slots[1].speciesId == KOI and m.slots[1].size == "Giant" and m.slots[1].mutation == "Gilded" and m.slots[1].pinned == true, "the tank untouched")
		expect(type(m.bait) == "table" and next(m.bait.stock) == nil and m.bait.equipped == nil and m.bait.feast == false, "an empty bag, a bare chain, Feast off")
		expect(m.ladderBait == 3 and m.baits[3] == true and m.pearl == 5, "the old ladder stays as inert data")
		expectEqual(m.aurora, false, "no Aurora Pearl")
		m.bait.stock.bread_bite = 2
		expect(Profile.migrate(m) == m and m.bait.stock.bread_bite == 2 and m.ladderBait == 3, "idempotent")
		m.schema = 3 -- (even if the mark were lost)
		expect(Profile.migrate(m).bait.stock.bread_bite == 2 and m.ladderBait == 3 and m.coins == old.coins, "a second conversion changes nothing")
		local p = Profile.restore(saved(), 0)
		expect(p.schema == 5 and p.coins == old.coins and p.strength == 1300 and p.bestLanded == 2600 and p.gym.barId == 4, "restore migrates")
		expect(p.slots[1].size == "Giant" and p.slots[1].pinned == true and p.catches == 9, "restore keeps the tank and the log")
		expect(p.ladderBait == 3 and p.baits[3] == true and type(p.bait) == "table", "restore keeps the inert ladder beside the bag")
		expectEqual(Profile.baseLuck(p), 2, "the old ladder gives no luck: base 2")
		expectEqual(Profile.baitUnlocked(p, "crown_claw"), true, "2,600 m landed: Crown Claw (2,500 m) is unlocked")
		expectEqual(Profile.baitUnlocked(p, "abyss_tuna"), false, "Abyss Tuna (5,000 m) is not")
		expect(Profile.setStrength(p, 300000), "train far ahead")
		expectEqual((Profile.reach(p)), 600000, "the reach is 600,000 m")
		expectEqual(Profile.baitUnlocked(p, "cosmic_starfruit"), false, "training ahead never unlocks a food")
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
		-- through the Store: loaded as version 3, saved as version 4, the untouched save travels along
		local backend = Store.memoryBackend(JSON)
		backend.docs.u_9 = JSON.decode(JSON.encode({ version = 3, rev = 5, savedAt = 0, data = old }))
		local store = testStore({ backend = backend, jobId = "job-A" })
		local loaded, mode = store.load(9)
		expect(mode == "datastore" and loaded.schema == 5 and loaded.coins == old.coins and loaded.gym.barId == 4, "loaded and migrated")
		expectEqual(store.release(9), true, "saved")
		local doc = backend.docs.u_9
		expect(doc.version == 5 and doc.data.schema == 5 and type(doc.data.bait) == "table" and doc.data.coins == old.coins, "saved as the current version (5) with its bag")
		expect(doc.backup.version == 3 and doc.backup.data.bait == 3 and doc.backup.data.coins == old.coins, "backup: the untouched version 3 save")
		expectEqual(type(Profile.migrations[3]), "function", "from version 3 (the Bait Shop)")
		expectEqual(Store.VERSION, 5, "Store.VERSION")
	end)

	test("reconcile: a pack bought, a baited catch committed and the Aurora Pearl bought in writes whose answers were lost are folded in exactly once", function()
		local base = Profile.new(0)
		base.coins = "1000"
		local stored = JSON.decode(JSON.encode(base))
		stored.coins = "950"
		stored.bait.stock = { bread_bite = 5 }
		stored.bait.equipped = "bread_bite"
		stored.bait.purchaseSerial = 1
		stored.bait.lastPurchase = { serial = 1, id = "bread_bite", units = 5, cost = "50", equipped = true, stock = 5 }
		Profile.reconcile(base, stored)
		expect(base.coins == "950" and base.bait.stock.bread_bite == 5 and base.bait.equipped == "bread_bite", "the purchase is taken over with its exact debit")
		expect(base.bait.lastPurchase.serial == 1 and base.bait.purchaseSerial == 1, "its serial is known now")
		Profile.reconcile(base, stored)
		expect(base.coins == "950" and base.bait.stock.bread_bite == 5, "never twice")
		stored.bait.stock.bread_bite = 4
		stored.bait.slamSerial = 1
		stored.bait.lastSlam = { serial = 1, stage = 1, id = KOI, tier = "Common", tierIndex = 1, baitId = "bread_bite", feast = false, unitsAfter = 4, depth = 12, luck = 3, base = 2, paidDerived = true }
		stored.pendingCatch = { speciesId = KOI, baitSerial = 1, boosted = false, paid = true, size = "Large", mutation = "Gilded", uid = 1 }
		local catches = base.catches
		Profile.reconcile(base, stored)
		expect(base.bait.stock.bread_bite == 4 and base.catches == catches + 1, "the catch is counted and its one portion is spent")
		expect(base.pendingCatch.speciesId == KOI and base.pendingCatch.size == "Large" and base.pendingCatch.mutation == "Gilded", "the catch waits as the pending catch, with its variant")
		expect(base.pendingCatch.baitSerial == 1 and base.pendingCatch.paid == true, "marked as that slam's, paid-derived")
		expectEqual(base.bestLanded, 12, "its landing is on record")
		Profile.reconcile(base, stored)
		expect(base.bait.stock.bread_bite == 4 and base.catches == catches + 1, "never twice")
		-- the fifth portion of a slam whose answer was lost clears the selection
		base.pendingCatch = nil
		base.bait.stock.bread_bite = 1
		stored.bait.lastSlam.serial, stored.bait.lastSlam.unitsAfter = 2, 0
		stored.pendingCatch.baitSerial = 2
		Profile.reconcile(base, stored)
		expect(base.bait.stock.bread_bite == 0 and base.bait.equipped == nil, "the last portion: the selection is cleared")
		-- the Aurora Pearl
		stored.aurora = true
		stored.paid.aurora = "500"
		Profile.reconcile(base, stored)
		expect(base.aurora == true and base.coins == "450" and base.paid.aurora == "500", "taken over and paid for")
		Profile.reconcile(base, stored)
		expectEqual(base.coins, "450", "never twice")
	end)

	test("phase 16: an AUTO attempt with food is committed like a manual baited slam (base + bonus, one portion, the same serial replays the saved catch, a failed write spends nothing, the fifth portion clears the selection); an AUTO attempt never gets a Perfect or Royal Feast and never commits without food; the quote carries the AUTO pools", function()
		local w = world()
		local a, b = BaitCatalog[1].id, BaitCatalog[2].id
		w.reset("5000", 50)
		w.live.aurora = true
		expect(w.server:Buy(w.player, a, 1), "Bread Bite, on the empty chain")
		expect(w.server:Buy(w.player, b, 2), "Reef Shrimp, in the bag")
		w.owns = true
		expect(w.server:SetFeast(w.player, true), "Royal Feast on (owned)")
		local function attempt(n, fields)
			local t = { serial = n, auto = true, manual = false, useCharge = false, normalLuck = 5, baitId = a, stage = 2, perfect = false, feast = false }
			for key, value in pairs(fields or {}) do
				t[key] = value
			end
			return t
		end
		-- what an AUTO attempt may never claim: each one is refused and spends nothing
		for label, fields in pairs({
			["a Perfect"] = { perfect = true },
			["Royal Feast"] = { feast = true },
			["manual as well"] = { manual = true },
			["neither manual nor AUTO"] = { auto = false },
			["a charge"] = { useCharge = true },
			["another food"] = { baitId = b },
			["a wrong base"] = { normalLuck = 2 },
			["a zone that does not exist"] = { stage = 13 },
			["another serial"] = { serial = 2 },
		}) do
			w.live.active = attempt(1, fields)
			expect(not w.server:CommitBait(w.player, 1) and w.live.bait.stock[a] == 5 and #w.live.caught == 0, "an AUTO attempt with " .. label .. " is refused")
		end
		expect(w.server:Equip(w.player, nil), "a bare chain")
		local bare = attempt(1)
		bare.baitId = nil
		w.live.active = bare
		expect(not w.server:CommitBait(w.player, 1) and #w.live.caught == 0, "an AUTO attempt without food is refused: Royal Feast alone never makes an AUTO catch")
		expect(w.server:Equip(w.player, a), "Bread Bite again")
		-- a write whose answer is lost, then the same serial: the saved catch, one portion
		w.live.active = attempt(1)
		w.failure = "ack"
		w.U = 1 - 1e-9 -- the Secret of zone 2
		local unsure, unsureWhy = w.server:CommitBait(w.player, 1)
		expect(unsure == nil and unsureWhy == "Reconcile", "the answer was lost")
		w.failure = "none"
		w.U = 0.01 -- a second roll would be a Common: there is none
		local won = w.server:CommitBait(w.player, 1)
		expect(won ~= nil and won.id == Config.creatures[ZONES[2].id][6].id, "the same serial returns the catch rolled the first time")
		expectEqual(won.multiplier, 6, "luck 5 + 1: no Perfect, no Feast (although Feast is owned and switched on)")
		expect(won.auto == true and won.perfect == false and won.feast == false and won.baitId == a and won.unitsAfter == 4 and won.paidDerived == true, "the saved result says AUTO")
		expectEqual(fmt(won.percent), fmt(LuckyOdds.Bait(2, 5, 1, false, false).outcomes[6].percent), "the saved chance is the AUTO pool's")
		expect(w.live.bait.stock[a] == 4 and #w.live.caught == 1, "one portion, one catch")
		expectEqual(w.server:CommitBait(w.player, 1).unitsAfter, 4, "and again: the saved result")
		expect(w.live.bait.stock[a] == 4 and #w.live.caught == 1, "still one portion and one catch")
		-- a write that fails spends nothing
		for _, e in ipairs({ "catch", "down" }) do
			w.live.active = attempt(2)
			w.failure = e
			expect(not w.server:CommitBait(w.player, 2) and #w.live.caught == 1 and w.live.bait.stock[a] == 4, "nothing spent when " .. e)
		end
		w.failure = "none"
		-- a restricted player uses no food on an AUTO lift either
		w.live.active = attempt(2)
		w.status = "blocked"
		expect(not w.server:CommitBait(w.player, 2) and w.live.bait.stock[a] == 4, "a restricted player: nothing spent")
		w.status = "allowed"
		-- AUTO and manual attempts share the serials and the stock
		for n = 2, 5 do
			local manual = n % 2 == 1
			w.live.active = manual and { serial = n, auto = false, manual = true, useCharge = false, normalLuck = 5, baitId = a, stage = 2, perfect = true, feast = false } or attempt(n)
			local got = w.server:CommitBait(w.player, n)
			expect(got ~= nil and got.unitsAfter == 5 - n and (got.auto == true) == (not manual), "commit " .. n)
			expect(manual == (got.auto == nil), "a manual slam's saved result has no `auto` field (its record is unchanged); an AUTO lift's says true")
			expectEqual(got.multiplier, manual and 9 or 6, "luck of commit " .. n .. " (manual Perfect (5 + 1) x 1.5; AUTO 5 + 1)")
		end
		expect(not w.live.bait.equipped and w.live.bait.stock[a] == 0 and w.live.bait.stock[b] == 5, "the fifth portion cleared the selection; the bag is untouched")
		w.live.active = attempt(6)
		expect(not w.server:CommitBait(w.player, 6) and #w.live.caught == 5, "no food left on the chain: an AUTO attempt commits nothing here")
		-- the quote says what an AUTO lift gets
		w.reset("5000", 50)
		w.live.aurora = true
		expect(w.server:Buy(w.player, a, 1), "Bread Bite on the chain")
		w.live.bait.feast = true
		local q = w.quote(b, 2, 5, true)
		expect(q.pools.auto.multiplier == 6 and q.luck.auto == 6, "pools.auto: the food on the chain, 5 + 1 (Feast is for manual slams)")
		expectEqual(q.pools.current.multiplier, 12, "(the manual slam: (5 + 1) x 2)")
		expect(q.pools.selectedAuto.multiplier == 7 and q.luck.selectedAuto == 7, "pools.selectedAuto: the quoted food, 5 + 2")
		expectEqual(fmt(q.pools.auto.rarePlus), fmt(LuckyOdds.RarePlus(LuckyOdds.Bait(2, 5, 1, false, false))), "the AUTO pool is the pool an AUTO lift rolls in")
		expectEqual(#q.pools.auto.outcomes, 6, "six rows")
		local feastQuote = w.quote("royal_feast", 2, 5, true)
		expect(feastQuote.pools.auto.multiplier == 6 and feastQuote.pools.selectedAuto.multiplier == 6, "the Feast quote: AUTO stays at 5 + 1")
		w.live.bait.equipped = nil
		expectEqual(w.quote(b, 2, 5, true).pools.auto.multiplier, 5, "a bare chain: AUTO is the base")
	end)
end
