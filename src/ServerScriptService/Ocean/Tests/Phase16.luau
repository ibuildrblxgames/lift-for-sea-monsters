--!nonstrict
-- LIFT THE OCEAN! / self-tests, part nine (phase 16, rewritten in phase 17): THE ODDS OF THE EXACT
-- FISH (CatchMath.specimenOdds / oddsText). Since phase 17 the chance of exactly one copy is
--   species (1 in 6) x its rolled rarity x size x mutation x earnings roll
-- each from the weights the server rolls with; the tutorial gift rolled only its earnings roll.
-- And what an AUTO lift gets: the base luck alone (phase 17 undid "AUTO uses the bait").
-- A child of the Tests module, like Phase7 .. Phase12Gym: Tests.run() calls the function below with
-- its `test` and helpers. (The same rules through the remotes: ZCases.Fish17.)
-- Every expected figure below is worked out from LITERAL weights written in this file, never from
-- the tables of the modules under test.
-- RETIRED with the old economy: the species share of a rarity-ordered pool (a species WAS a rarity),
-- the scripted first catch's "species share x earnings roll", AUTO = base + bait bonus.
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, CatchMath, Cash, LuckyOdds = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.LuckyOdds
	local Profile, ZONES, KOI = ctx.Profile, ctx.ZONES, ctx.KOI

	-- the weights as the owner's kits state them (each roll table totals 10,000)
	local TIERS = { 66000, 24000, 8000, 1800, 199, 1 } -- the last four x the lift's luck
	local NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
	local SIZES = { { "Standard", 8500 }, { "Large", 1250 }, { "Giant", 240 }, { "Colossal", 10 } }
	local MUTATIONS = { { "Natural", 9600 }, { "Gilded", 300 }, { "Prismatic", 90 }, { "Celestial", 10 } }
	local YIELDS = { { 100, 3000 }, { 115, 1800 }, { 130, 1200 }, { 150, 1200 }, { 175, 1000 }, { 200, 800 }, { 250, 500 }, { 300, 300 }, { 400, 200 } }

	local function close(a, b)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= 1e-12 * math.max(math.abs(a), math.abs(b))
	end
	-- the chance of rarity `tier` at luck L, from the literal weights
	local function share(tier, L)
		local total = 0
		for i, weight in ipairs(TIERS) do
			total = total + (i >= 3 and weight * L or weight)
		end
		return (tier >= 3 and TIERS[tier] * L or TIERS[tier]) / total
	end
	-- the number a "1 in N" text states
	local function stated(text)
		local digits = string.match(text, "^1 in ([%d,%.]+)$")
		return digits and tonumber((string.gsub(digits, ",", ""))) or nil
	end
	-- a saved v2 copy as CatchMath.resolve leaves it, from literal weights: the species `place` (1..6)
	-- of zone `stage` at rarity `tier` rolled at luck L (variantWeight = the rarity's doubled tickets,
	-- variantTotal = 6 species x the doubled rarity total)
	local function copyAt(stage, place, tier, size, mutation, pct, L)
		return {
			depthVersion = 2, speciesId = Config.creatures[ZONES[stage].id][place].id, tierName = NAMES[tier], tier = tier,
			size = size, mutation = mutation, yieldPct = pct,
			variantWeight = 2 * TIERS[tier] * (tier >= 3 and L or 1), variantTotal = 6 * (180000 + 20000 * L),
		}
	end

	test("phase 16 / 25: CatchMath.oddsText: always a whole number (phase 25: no decimals below 100 either), rounded to the nearest, with thousands separators, never '1 in 1' for something above 1 (then '1 in 2'), nil for anything that is not a number >= 1", function()
		for _, row in ipairs({
			{ 1, "1 in 1" }, { 1.004, "1 in 2" }, { 1.0051, "1 in 2" }, { 1.5, "1 in 2" }, { 1.6666666, "1 in 2" },
			{ 1.8181818, "1 in 2" }, { 2, "1 in 2" }, { 2.4999, "1 in 2" }, { 2.5, "1 in 3" }, { 3.3333333, "1 in 3" }, { 6, "1 in 6" }, { 6.0606, "1 in 6" }, { 7.4272133, "1 in 7" },
			{ 12.5, "1 in 13" }, { 10.001, "1 in 10" }, { 44.5632799, "1 in 45" }, { 90.909, "1 in 91" }, { 99.49, "1 in 99" }, { 99.5, "1 in 100" }, { 99.99, "1 in 100" }, { 99.994, "1 in 100" },
			{ 99.995, "1 in 100" }, { 99.9999, "1 in 100" }, { 100, "1 in 100" }, { 100.4, "1 in 100" }, { 100.5, "1 in 101" },
			{ 102.124183, "1 in 102" }, { 999.5, "1 in 1,000" }, { 1000, "1 in 1,000" }, { 31828.7, "1 in 31,829" },
			{ 55000, "1 in 55,000" }, { 999999.4, "1 in 999,999" }, { 1234567.4, "1 in 1,234,567" },
			{ 215686274.5098, "1 in 215,686,275" }, { 2.75e12, "1 in 2,750,000,000,000" },
		}) do
			expectEqual(CatchMath.oddsText(row[1]), row[2], "oddsText(" .. tostring(row[1]) .. ")")
		end
		for _, bad in ipairs({ 0, 0.5, 0.999999, -3, 0 / 0, math.huge, -math.huge }) do
			expectEqual(CatchMath.oddsText(bad), nil, "oddsText(" .. tostring(bad) .. ")")
		end
		expectEqual(CatchMath.oddsText("7"), nil, "a text is not a number")
		expectEqual(CatchMath.oddsText(nil), nil, "nil")
	end)

	test("phase 17: the weights the caption reads are the weights the server rolls with: 10,000 size tickets, 10,000 mutation tickets and the 10,000 earnings tickets land exactly as the literal tables say (Income.newCatch)", function()
		local sizes, mutations, yields = {}, {}, {}
		for ticket = 1, 10000 do
			local caught = Cash.newCatch(KOI, 1, { size = ticket, mutation = ticket, yieldTicket = ticket }, 0, "Common")
			sizes[caught.size] = (sizes[caught.size] or 0) + 1
			mutations[caught.mutation] = (mutations[caught.mutation] or 0) + 1
			yields[caught.yieldPct] = (yields[caught.yieldPct] or 0) + 1
		end
		for _, row in ipairs(SIZES) do
			expectEqual(sizes[row[1]], row[2], "tickets that roll " .. row[1])
			local odds = CatchMath.specimenOdds(copyAt(1, 1, 1, row[1], "Natural", 100, 2))
			expect(close(odds.parts.size, row[2] / 10000), "the caption's chance of " .. row[1])
		end
		for _, row in ipairs(MUTATIONS) do
			expectEqual(mutations[row[1]], row[2], "tickets that roll " .. row[1])
			local odds = CatchMath.specimenOdds(copyAt(1, 1, 1, "Standard", row[1], 100, 2))
			expect(close(odds.parts.mutation, row[2] / 10000), "the caption's chance of " .. row[1])
		end
		for _, row in ipairs(YIELDS) do
			expectEqual(yields[row[1]], row[2], "tickets that roll " .. row[1] .. " %")
			local odds = CatchMath.specimenOdds(copyAt(1, 1, 1, "Standard", "Natural", row[1], 2))
			expect(close(odds.parts.yield, row[2] / 10000), "the caption's chance of " .. row[1] .. " %")
		end
		expectEqual(#Cash.Income.sizes, 4, "four sizes")
		expectEqual(#Cash.Income.mutations, 4, "four mutations")
		expectEqual(#Cash.Income.yields, 9, "nine earnings rolls")
	end)

	test("phase 17: CatchMath.specimenOdds = 1 / (1/6 x rarity x size x mutation x earnings roll) for EVERY rarity x size x mutation x yield in seven pools (bare, Perfect, bait, Feast, the 81x ceiling, AUTO at the base, the 100x slam), read from the pool the server rolls in; the 864 x 6 copies of a pool add up to 1", function()
		local pools = {
			{ "bare base 2", LuckyOdds.Bait(1, 2, 0, false, false), 1, 2 },
			{ "Perfect bare 3", LuckyOdds.Bait(1, 2, 0, true, false), 1, 3 },
			{ "Bread Bite Perfect 4.5", LuckyOdds.Bait(2, 2, 1, true, false), 2, 4.5 },
			{ "Aurora + Royal Feast 10", LuckyOdds.Bait(5, 5, 0, false, true), 5, 10 },
			{ "the ceiling 81", LuckyOdds.Bait(12, 5, 22, true, true), 12, 81 },
			{ "AUTO with the Aurora Pearl 5", LuckyOdds.Slam(12, 5, false, false), 12, 5 },
			-- (phase 29) the paid 100x slam (Epic or better) is checked in Tests' one-formula case
		}
		for _, entry in ipairs(pools) do
			local label, pool, stage, L = entry[1], entry[2], entry[3], entry[4]
			expectEqual(pool.multiplier, L, label .. ": the pool's luck")
			expectEqual(pool.rarity.total, 180000 + 20000 * L, label .. ": the rarity tickets")
			local sum, count = 0, 0
			for tier = 1, 6 do
				local place = (tier + stage) % pool.total + 1 -- any species: its place has nothing to do with its rarity
				local row = pool.rarity.outcomes[tier]
				for _, size in ipairs(SIZES) do
					for _, mutation in ipairs(MUTATIONS) do
						for _, yield in ipairs(YIELDS) do
							local chance = (1 / pool.total) * share(tier, L) * (size[2] / 10000) * (mutation[2] / 10000) * (yield[2] / 10000)
							-- the copy as the resolve path saves it: the weights of the pool that was rolled
							local fish = { depthVersion = 2, speciesId = pool.outcomes[place].id, tierName = row.tier, tier = tier, size = size[1], mutation = mutation[1], yieldPct = yield[1],
								variantWeight = row.weight, variantTotal = pool.total * pool.rarity.total, poolSize = if pool.total ~= 6 then pool.total else nil }
							local odds = CatchMath.specimenOdds(fish)
							local what = label .. ": " .. size[1] .. " " .. mutation[1] .. " " .. yield[1] .. " % " .. row.tier
							expect(type(odds) == "table", what .. ": a figure")
							expect(close(odds.n, 1 / chance), what .. ": n = " .. tostring(odds.n) .. ", wanted " .. tostring(1 / chance))
							expect(close(odds.chance, chance), what .. ": chance")
							expect(odds.n >= pool.total, what .. ": never likelier than the species draw alone")
							expect(close(odds.parts.species, 1 / pool.total), what .. ": the species is 1 in 6 (1 in 9 with the expansion)")
							expect(close(odds.parts.rarity, share(tier, L)) and close(odds.parts.rarity, row.percent / 100), what .. ": the rarity chance is the pool row's")
							expect(close(odds.parts.species * odds.parts.rarity * odds.parts.size * odds.parts.mutation * odds.parts.yield, chance), what .. ": the five parts multiply to the chance")
							expectEqual(odds.text, CatchMath.oddsText(odds.n), what .. ": the text is oddsText(n)")
							local number = stated(odds.text)
							expect(number ~= nil and number > 1, what .. ": the text states a number above 1 (" .. tostring(odds.text) .. ")")
							-- (phase 25) a whole number at every size: N rounded to the nearest (never below 2 for N above 1)
							expect(number == math.max(2, math.floor(odds.n + 0.5)), what .. ": a whole number (" .. odds.text .. ")")
							sum = sum + odds.chance
							count = count + 1
						end
					end
				end
			end
			expectEqual(count, 864, label .. ": 6 x 4 x 4 x 9 copies of one species")
			expect(math.abs(pool.total * sum - 1) <= 1e-9, label .. ": over the six (nine) species the chances of all copies add up to 1 (got " .. tostring(pool.total * sum) .. ")")
		end
	end)

	test("phase 17: the figures the owner will see: a Standard Natural 100 % Common on a Perfect bare slam is 1 in 45 (44.56, shown whole since phase 25); a 400 % Common 1 in 613; a Giant Gilded Rare 1 in 190,972; a Celestial Secret 1 in 1,294,117,647; the rarest fish of all 1 in 16,500,000,000,000; the kit's own caption beside it", function()
		local function text(L, tier, size, mutation, pct)
			local odds = CatchMath.specimenOdds(copyAt(1, 3, tier, size, mutation, pct, L))
			return odds and odds.text or nil
		end
		expectEqual(text(3, 1, "Standard", "Natural", 100), "1 in 45", "Standard Natural 100 % Common, Perfect bare slam: 6 / (0.55 x 0.85 x 0.96 x 0.30)")
		expect(close(CatchMath.specimenOdds(copyAt(1, 3, 1, "Standard", "Natural", 100, 3)).n, 6 / (0.55 * 0.85 * 0.96 * 0.30)), "... the figure itself keeps every decimal (44.56...)")
		expectEqual(text(2, 1, "Standard", "Natural", 100), "1 in 41", "the same on an ordinary bare slam: 6 / (0.60 x 0.85 x 0.96 x 0.30)")
		expectEqual(text(2, 1, "Standard", "Natural", 400), "1 in 613", "a Common with the 400 % earnings roll: 6 / (0.60 x 0.85 x 0.96 x 0.02)")
		expectEqual(text(3, 1, "Standard", "Natural", 400), "1 in 668", "... on a Perfect: 6 / (0.55 x 0.85 x 0.96 x 0.02)")
		expectEqual(text(2, 3, "Giant", "Gilded", 100), "1 in 190,972", "a Giant Gilded Rare: 6 / (16/110 x 0.024 x 0.03 x 0.30)")
		expectEqual(text(2, 6, "Standard", "Celestial", 100), "1 in 1,294,117,647", "a Celestial Secret: 6 / (2/110000 x 0.85 x 0.001 x 0.30)")
		expectEqual(text(2, 6, "Colossal", "Celestial", 400), "1 in 16,500,000,000,000", "a Colossal Celestial 400 % Secret: 6 x 55,000 x 1,000 x 1,000 x 50")
		expectEqual(CatchMath.specimenOdds(copyAt(1, 3, 6, "Colossal", "Celestial", 400, 2)).n, 1.65e13, "exactly 1.65e13")
		-- the kit's own caption (species + rarity, before the independent modifiers) is a different, smaller figure
		expectEqual(LuckyOdds.Caption(6 * 220000, 4), "1 in 330,000", "the kit's caption of a Secret at the base luck")
		expectEqual(LuckyOdds.Caption(6 * 220000, 132000), "1 in 10", "... of a Common")
		expectEqual(LuckyOdds.Caption(6 * 240000, 132000), "1 in 10.91", "... of a Common on a Perfect")
		expectEqual(LuckyOdds.Caption(6 * 2180000, 200), "1 in 65,400", "... of a Secret on a 100x slam")
		-- more luck makes a rare fish LESS unlikely and a common one more unlikely; the species never moves
		local lucky, bare = 15, 2
		expect(CatchMath.specimenOdds(copyAt(1, 2, 6, "Standard", "Natural", 100, lucky)).n < CatchMath.specimenOdds(copyAt(1, 2, 6, "Standard", "Natural", 100, bare)).n, "a Secret is likelier at 15x")
		expect(CatchMath.specimenOdds(copyAt(1, 2, 1, "Standard", "Natural", 100, lucky)).n > CatchMath.specimenOdds(copyAt(1, 2, 1, "Standard", "Natural", 100, bare)).n, "a Common is rarer at 15x")
		for place = 1, 6 do
			expectEqual(CatchMath.specimenOdds(copyAt(3, place, 4, "Large", "Natural", 150, 7.5)).n, CatchMath.specimenOdds(copyAt(3, 1, 4, "Large", "Natural", 150, 7.5)).n, "every species of the biome has the same odds: place " .. place)
		end
	end)

	test("phase 17: the tutorial gift: no species, rarity, size or mutation was rolled for it, so only the earnings roll counts (1 in 3 at 100 %: 3.33 shown whole since phase 25, 1 in 50 at 400 %); the same Koi caught later by a real roll counts all five", function()
		local sum = 0
		for index, yield in ipairs(YIELDS) do
			local ticket = 0
			for i = 1, index - 1 do
				ticket = ticket + YIELDS[i][2]
			end
			local gift = CatchMath.firstKoi(1, { yieldTicket = ticket + 1 }, { kind = "Tutorial", tutorialPending = true, serial = 1, startStrength = 0, landedMeters = 0 })
			expect(gift.gift == true and gift.speciesId == KOI and gift.tierName == "Common" and gift.size == "Standard" and gift.mutation == "Natural" and gift.yieldPct == yield[1], "the gift at " .. yield[1] .. " %")
			expect(gift.depthVersion == 2 and gift.catchMeters == 0 and gift.stage == 1 and gift.route == "Tutorial" and gift.paid == false, "a v2 copy in the Shallows")
			expect(gift.oddsText == nil and gift.variantWeight == nil and gift.variantTotal == nil, "the kit saves no species-plus-rarity caption for it")
			local odds = CatchMath.specimenOdds(gift)
			expect(close(odds.n, 10000 / yield[2]), "the gift at " .. yield[1] .. " %: 1 / " .. yield[2] / 10000)
			expect(odds.parts.species == nil and odds.parts.rarity == nil and odds.parts.size == nil and odds.parts.mutation == nil, "no part for a roll that did not happen")
			expect(close(odds.parts.yield, yield[2] / 10000), "the earnings roll")
			sum = sum + odds.chance
		end
		expect(math.abs(sum - 1) <= 1e-12, "over the nine earnings rolls: 1")
		local function gift(ticket)
			return CatchMath.firstKoi(1, { yieldTicket = ticket }, { kind = "Tutorial", tutorialPending = true, serial = 1, startStrength = 0, landedMeters = 0 })
		end
		expectEqual(CatchMath.specimenOdds(gift(1)).text, "1 in 3", "100 %")
		expectEqual(CatchMath.specimenOdds(gift(10000)).text, "1 in 50", "400 %")
		expectEqual(CatchMath.rate(gift(1), 0), "1", "$1/s")
		expectEqual(CatchMath.rate(gift(10000), 0), "4", "$4/s")
		-- the same fish caught later by a real roll counts all five
		expectEqual(CatchMath.specimenOdds(copyAt(1, 1, 1, "Standard", "Natural", 100, 3)).text, "1 in 45", "rolled on a Perfect: all five")
		-- the gift needs the server's pending tutorial attempt in the Shallows, and nothing else
		local good = { kind = "Tutorial", tutorialPending = true, serial = 1, startStrength = 25, landedMeters = 49 }
		expectEqual(CatchMath.firstKoi(1, { yieldTicket = 1 }, good).catchMeters, 49, "the deepest metre of the Shallows")
		for label, change in pairs({
			deep = { landedMeters = 50 }, notPending = { tutorialPending = false }, wrongKind = { kind = "Manual" }, noSerial = { serial = false },
			bait = { baitId = "bread_bite" }, feast = { feast = true }, auto = { auto = true }, charge = { useCharge = true }, beyond = { landedMeters = 51 },
		}) do
			local a = table.clone(good)
			for key, value in pairs(change) do
				a[key] = value or nil
			end
			expect(not pcall(CatchMath.firstKoi, 1, { yieldTicket = 1 }, a), "refused: " .. label)
		end
		expect(not pcall(CatchMath.firstKoi, 1, { yieldTicket = 1 }), "no attempt at all")
		expect(not pcall(CatchMath.firstKoi, 1, {}, good), "no earnings ticket")
	end)

	test("phase 17: no figure rather than a made-up one: a copy that was not rolled in its lift's pool, an old copy without saved weights, an unknown size / mutation / yield, broken weights", function()
		local fine = copyAt(1, 1, 1, "Standard", "Natural", 100, 2)
		expect(CatchMath.specimenOdds(fine) ~= nil, "a good copy has a figure")
		local function with(change)
			local fish = table.clone(fine)
			for key, value in pairs(change) do
				fish[key] = value or nil
			end
			return CatchMath.specimenOdds(fish)
		end
		expectEqual(with({ outOfPool = true }), nil, "a Studio override from another biome")
		expectEqual(with({ depthVersion = false }), nil, "a copy saved before phase 17 (no weights were saved)")
		expectEqual(with({ variantWeight = false }), nil, "no rarity weight")
		expectEqual(with({ variantTotal = false }), nil, "no total")
		expectEqual(with({ variantWeight = 0 }), nil, "a weight of 0")
		expectEqual(with({ variantWeight = 2000000 }), nil, "a share above 1")
		expectEqual(with({ size = "Huge" }), nil, "an unknown size")
		expectEqual(with({ mutation = "Shiny" }), nil, "an unknown mutation")
		expectEqual(with({ yieldPct = 101 }), nil, "a yield that is not on the table")
		expectEqual(with({ yieldPct = false }), nil, "no yield")
		expectEqual(with({ size = false }), nil, "no size on a rolled catch")
		expectEqual(CatchMath.specimenOdds(nil), nil, "no copy")
		expectEqual(CatchMath.specimenOdds({}), nil, "an empty table")
		-- the copy is not changed by being read
		local before = fine.variantWeight
		CatchMath.specimenOdds(fine)
		expect(fine.variantWeight == before and fine.variantTotal == 6 * 220000, "the copy is untouched")
	end)

	test("phase 17: Profile.luck.auto is what the next AUTO lift really rolls with: the base alone, whatever bait is on the chain; never Feast, never Perfect", function()
		local profile = Profile.new(0)
		local mods = { baitEligible = true, feastOwned = true }
		expectEqual(Profile.luck(profile, mods).auto, 2, "a bare chain: the base")
		expect(Profile.setLanded(profile, 50) and Profile.setStock(profile, "reef_shrimp", 2), "Reef Shrimp owned (preview)")
		profile.bait.equipped = "reef_shrimp"
		local luck = Profile.luck(profile, mods)
		expect(luck.auto == 2 and luck.bonus == 2 and luck.normal == 4 and luck.perfect == 6, "the manual slam gets 2 + 2; the AUTO lift the base")
		profile.bait.feast = true
		luck = Profile.luck(profile, mods)
		expect(luck.feast == true and luck.normal == 8 and luck.perfect == 12 and luck.auto == 2, "Royal Feast doubles manual slams only: AUTO stays 2")
		expectEqual(Profile.luck(profile, { baitEligible = false, feastOwned = true }).auto, 2, "not eligible: the base")
		expectEqual(Profile.luck(profile).auto, 2, "nothing known about the player: the base")
		expect(Profile.setAurora(profile, true), "the Aurora Pearl")
		expectEqual(Profile.luck(profile, mods).auto, 5, "5 with the Aurora Pearl")
		expectEqual(Profile.snapshot(profile, 0, mods).luck.auto, 5, "the snapshot carries it")
		expectEqual(LuckyOdds.Slam(2, 5, false, false).multiplier, 5, "... and that is the pool an AUTO lift rolls in")
		expectEqual(Profile.luck(profile, mods).normal, 14, "the manual slam keeps (5 + 2) x 2")
		expect(Profile.setLanded(profile, 49), "the record one metre short of the bait's depth (preview)")
		expectEqual(Profile.luck(profile, mods).bonus, 2, "an owned bait stays usable: ownership does not depend on the depth record")
		expectEqual(Profile.baitEquipped(profile), "reef_shrimp", "and it stays on the chain")
		expectEqual(Profile.luck(profile, mods).boosted, 100, "the 100x slam is exactly 100")
	end)
end
