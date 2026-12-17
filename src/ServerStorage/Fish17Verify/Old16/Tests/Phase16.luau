--!nonstrict
-- LIFT THE OCEAN! / self-tests, part nine (phase 16): the odds of the EXACT specimen
-- (CatchMath.specimenOdds / oddsText: species share in the rolled pool x size x mutation x earnings
-- roll, each from the weights the server rolls with) and what an AUTO lift gets (Profile.luck.auto =
-- base + food bonus). A child of the Tests module, like Phase7 .. Phase12Gym: Tests.run() calls the
-- function below with its `test` and helpers. (BaitService's side of "AUTO uses the bait": the last
-- test of Phase9, on its stand-in world. The same rules through the remotes: ZCases.Fish16.)
-- Every expected figure below is worked out from LITERAL weights written in this file, never from
-- the tables of the modules under test.
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, CatchMath, Cash, LuckyOdds = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.LuckyOdds
	local Profile, ZONES, KOI = ctx.Profile, ctx.ZONES, ctx.KOI

	-- the weights as the owner's kits state them (each roll table totals 10,000)
	local TIERS = { 66000, 24000, 8000, 1800, 199, 1 } -- the last four x the lift's luck
	local SIZES = { { "Standard", 8500 }, { "Large", 1250 }, { "Giant", 240 }, { "Colossal", 10 } }
	local MUTATIONS = { { "Natural", 9600 }, { "Gilded", 300 }, { "Prismatic", 90 }, { "Celestial", 10 } }
	local YIELDS = { { 100, 3000 }, { 115, 1800 }, { 130, 1200 }, { 150, 1200 }, { 175, 1000 }, { 200, 800 }, { 250, 500 }, { 300, 300 }, { 400, 200 } }

	local function close(a, b)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= 1e-12 * math.max(math.abs(a), math.abs(b))
	end
	-- the species share of rarity `tier` at luck L, from the literal weights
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

	test("phase 16: CatchMath.oddsText: a whole number with thousands separators from 100 up, at most two decimals below, never '1 in 1' for something above 1, nil for anything that is not a number >= 1", function()
		for _, row in ipairs({
			{ 1, "1 in 1" }, { 1.004, "1 in 1.01" }, { 1.0051, "1 in 1.01" }, { 1.5, "1 in 1.5" }, { 1.6666666, "1 in 1.67" },
			{ 1.8181818, "1 in 1.82" }, { 2, "1 in 2" }, { 6, "1 in 6" }, { 6.0606, "1 in 6.06" }, { 7.4272133, "1 in 7.43" },
			{ 12.5, "1 in 12.5" }, { 10.001, "1 in 10" }, { 90.909, "1 in 90.91" }, { 99.99, "1 in 99.99" }, { 99.994, "1 in 99.99" },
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

	test("phase 16: the weights the caption reads are the weights the server rolls with: 10,000 size tickets, 10,000 mutation tickets and the 10,000 earnings tickets land exactly as the literal tables say", function()
		local sizes, mutations, yields = {}, {}, {}
		for k = 0, 9999 do
			local U = (k + 0.5) / 10000
			local size = CatchMath.rollSize(U)
			local mutation = CatchMath.rollMutation(U)
			local pct = Cash.Income.rollYield(k + 1)
			sizes[size] = (sizes[size] or 0) + 1
			mutations[mutation] = (mutations[mutation] or 0) + 1
			yields[pct] = (yields[pct] or 0) + 1
		end
		local pool = LuckyOdds.Bait(1, 2, 0, false, false)
		for _, row in ipairs(SIZES) do
			expectEqual(sizes[row[1]], row[2], "tickets that roll " .. row[1])
			local odds = CatchMath.specimenOdds(pool, KOI, row[1], "Natural", 100)
			expect(close(odds.parts.size, row[2] / 10000), "the caption's chance of " .. row[1])
		end
		for _, row in ipairs(MUTATIONS) do
			expectEqual(mutations[row[1]], row[2], "tickets that roll " .. row[1])
			local odds = CatchMath.specimenOdds(pool, KOI, "Standard", row[1], 100)
			expect(close(odds.parts.mutation, row[2] / 10000), "the caption's chance of " .. row[1])
		end
		for _, row in ipairs(YIELDS) do
			expectEqual(yields[row[1]], row[2], "tickets that roll " .. row[1] .. " %")
			local odds = CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", row[1])
			expect(close(odds.parts.yield, row[2] / 10000), "the caption's chance of " .. row[1] .. " %")
		end
		expectEqual(#Config.tuning.sizes, 4, "four sizes")
		expectEqual(#Config.tuning.mutations, 4, "four mutations")
		expectEqual(#Cash.Income.yields, 9, "nine earnings rolls")
	end)

	test("phase 16: CatchMath.specimenOdds = 1 / (species share x size x mutation x earnings roll) for EVERY rarity x size x mutation x yield in seven pools (bare, Perfect, food, Feast, the 81x ceiling, AUTO with food, the 100x slam); the 864 specimens of a pool add up to 1; the text states the number", function()
		local pools = {
			{ "bare base 2", LuckyOdds.Bait(1, 2, 0, false, false), 1, 2 },
			{ "Perfect bare 3", LuckyOdds.Bait(1, 2, 0, true, false), 1, 3 },
			{ "Bread Bite Perfect 4.5", LuckyOdds.Bait(2, 2, 1, true, false), 2, 4.5 },
			{ "Aurora + Royal Feast 10", LuckyOdds.Bait(5, 5, 0, false, true), 5, 10 },
			{ "the ceiling 81", LuckyOdds.Bait(12, 5, 22, true, true), 12, 81 },
			{ "AUTO with Cosmic Starfruit 27", LuckyOdds.Bait(12, 5, 22, false, false), 12, 27 },
			{ "the 100x slam", LuckyOdds.Slam(7, 2, false, true), 7, 100 },
		}
		for _, entry in ipairs(pools) do
			local label, pool, stage, L = entry[1], entry[2], entry[3], entry[4]
			expectEqual(pool.multiplier, L, label .. ": the pool's luck")
			local sum, count = 0, 0
			for tier = 1, 6 do
				local id = Config.creatures[ZONES[stage].id][tier].id
				for _, size in ipairs(SIZES) do
					for _, mutation in ipairs(MUTATIONS) do
						for _, yield in ipairs(YIELDS) do
							local chance = share(tier, L) * (size[2] / 10000) * (mutation[2] / 10000) * (yield[2] / 10000)
							local odds = CatchMath.specimenOdds(pool, id, size[1], mutation[1], yield[1])
							local what = label .. ": " .. size[1] .. " " .. mutation[1] .. " " .. yield[1] .. " % tier " .. tier
							expect(type(odds) == "table", what .. ": a figure")
							expect(close(odds.n, 1 / chance), what .. ": n = " .. tostring(odds.n) .. ", wanted " .. tostring(1 / chance))
							expect(close(odds.chance, chance), what .. ": chance")
							expect(odds.n >= 1, what .. ": at least 1")
							expect(close(odds.parts.species, share(tier, L)) and close(odds.parts.species, pool.outcomes[tier].percent / 100), what .. ": the species share is the pool row's")
							expect(close(odds.parts.species * odds.parts.size * odds.parts.mutation * odds.parts.yield, chance), what .. ": the four parts multiply to the chance")
							expectEqual(odds.text, CatchMath.oddsText(odds.n), what .. ": the text is oddsText(n)")
							local number = stated(odds.text)
							expect(number ~= nil and number > 1, what .. ": the text states a number above 1 (" .. tostring(odds.text) .. ")")
							if odds.n >= 100 then
								expect(number == math.floor(odds.n + 0.5), what .. ": a whole number from 100 up (" .. odds.text .. ")")
							else
								expect(math.abs(number - odds.n) <= 0.005 + 1e-9, what .. ": two decimals below 100 (" .. odds.text .. ")")
							end
							sum = sum + odds.chance
							count = count + 1
						end
					end
				end
			end
			expectEqual(count, 864, label .. ": 6 x 4 x 4 x 9 specimens")
			expect(math.abs(sum - 1) <= 1e-9, label .. ": the chances of all specimens add up to 1 (got " .. tostring(sum) .. ")")
		end
	end)

	test("phase 16: the figures the owner will see: a Standard Natural 100 % Common on a Perfect bare slam is 1 in 7.43 (it was '1 in 1.82'); a 400 % Koi 1 in 102; a Giant Gilded Rare 1 in 31,829; a Celestial Secret 1 in 215,686,275; the rarest fish of all 1 in 2,750,000,000,000", function()
		local first = ZONES[1].id
		local id = function(tier)
			return Config.creatures[first][tier].id
		end
		local bare = LuckyOdds.Bait(1, 2, 0, false, false)
		local perfect = LuckyOdds.Bait(1, 2, 0, true, false)
		local function text(pool, tier, size, mutation, pct, scripted)
			local odds = CatchMath.specimenOdds(pool, id(tier), size, mutation, pct, scripted)
			return odds and odds.text or nil
		end
		expectEqual(text(perfect, 1, "Standard", "Natural", 100), "1 in 7.43", "Standard Natural 100 % Common, Perfect bare slam: 1 / (0.55 x 0.85 x 0.96 x 0.30)")
		expectEqual(text(bare, 1, "Standard", "Natural", 100), "1 in 6.81", "the same on an ordinary bare slam: 1 / (0.60 x 0.85 x 0.96 x 0.30)")
		expectEqual(text(bare, 1, "Standard", "Natural", 400), "1 in 102", "a Koi with the 400 % earnings roll: 1 / (0.60 x 0.85 x 0.96 x 0.02)")
		expectEqual(text(perfect, 1, "Standard", "Natural", 400), "1 in 111", "... on a Perfect: 1 / (0.55 x 0.85 x 0.96 x 0.02)")
		expectEqual(text(bare, 3, "Giant", "Gilded", 100), "1 in 31,829", "a Giant Gilded Rare: 1 / (16/110 x 0.024 x 0.03 x 0.30)")
		expectEqual(text(bare, 6, "Standard", "Celestial", 100), "1 in 215,686,275", "a Celestial Secret: 1 / (2/110000 x 0.85 x 0.001 x 0.30)")
		expectEqual(text(bare, 6, "Colossal", "Celestial", 400), "1 in 2,750,000,000,000", "a Colossal Celestial 400 % Secret: 55,000 x 1,000 x 1,000 x 50")
		expectEqual(CatchMath.specimenOdds(bare, id(6), "Colossal", "Celestial", 400).n, 2.75e12, "exactly 2.75e12")
		expect(close(CatchMath.specimenOdds(bare, id(6), "Standard", "Natural", 100, true).n, 55000 / 0.3), "a Secret's share alone is 1 in 55,000")
		-- more luck makes a rare fish LESS unlikely and a common one more unlikely: the caption follows the pool
		local lucky = LuckyOdds.Bait(1, 5, 0, true, true) -- 15
		expect(CatchMath.specimenOdds(lucky, id(6), "Standard", "Natural", 100).n < CatchMath.specimenOdds(bare, id(6), "Standard", "Natural", 100).n, "a Secret is likelier at 15x")
		expect(CatchMath.specimenOdds(lucky, id(1), "Standard", "Natural", 100).n > CatchMath.specimenOdds(bare, id(1), "Standard", "Natural", 100).n, "a Common is rarer at 15x")
	end)

	test("phase 16: the scripted first catch: its Standard size and Natural mutation were not rolled, so only the species share and the earnings roll count (1 in 6.06 at 100 %, 1 in 90.91 at 400 %)", function()
		local pool = LuckyOdds.Bait(1, 2, 0, true, false) -- the first catch celebrates as a Perfect: luck 3
		local sum = 0
		for _, yield in ipairs(YIELDS) do
			local odds = CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", yield[1], true)
			expect(close(odds.n, 1 / (0.55 * yield[2] / 10000)), "first catch at " .. yield[1] .. " %: 1 / (0.55 x " .. yield[2] / 10000 .. ")")
			expect(odds.parts.size == nil and odds.parts.mutation == nil, "no size / mutation part")
			expect(close(odds.parts.species, 0.55) and close(odds.parts.yield, yield[2] / 10000), "species share x earnings roll")
			sum = sum + odds.chance
		end
		expect(math.abs(sum - 0.55) <= 1e-12, "over the nine earnings rolls: the species share")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 100, true).text, "1 in 6.06", "100 %")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 400, true).text, "1 in 90.91", "400 %")
		-- the same fish caught later by a real roll counts all four
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 100, false).text, "1 in 7.43", "rolled: all four")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 100).text, "1 in 7.43", "rolled is the default")
	end)

	test("phase 16: no figure rather than a made-up one: a creature that is not in the rolled pool, an unknown size / mutation / yield, a broken pool", function()
		local pool = LuckyOdds.Bait(1, 2, 0, false, false)
		local elsewhere = Config.creatures[ZONES[2].id][1].id
		expectEqual(CatchMath.specimenOdds(pool, elsewhere, "Standard", "Natural", 100), nil, "a creature of another zone")
		expectEqual(CatchMath.specimenOdds(pool, "NoSuchCreature", "Standard", "Natural", 100), nil, "an unknown creature")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Huge", "Natural", 100), nil, "an unknown size")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Shiny", 100), nil, "an unknown mutation")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 101), nil, "a yield that is not on the table")
		expectEqual(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", nil), nil, "no yield")
		expectEqual(CatchMath.specimenOdds(pool, KOI, nil, nil, 100), nil, "no size / mutation on a rolled catch")
		expectEqual(CatchMath.specimenOdds(nil, KOI, "Standard", "Natural", 100), nil, "no pool")
		expectEqual(CatchMath.specimenOdds({}, KOI, "Standard", "Natural", 100), nil, "an empty table")
		expectEqual(CatchMath.specimenOdds({ outcomes = { { id = KOI, weight = 0 } }, total = 10 }, KOI, "Standard", "Natural", 100), nil, "a weight of 0")
		expectEqual(CatchMath.specimenOdds({ outcomes = { { id = KOI, weight = 20 } }, total = 10 }, KOI, "Standard", "Natural", 100), nil, "a share above 1")
		-- the pool is not changed by being read
		local before = pool.outcomes[1].weight
		CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 100)
		expect(pool.outcomes[1].weight == before and pool.total == 110000, "the pool is untouched")
	end)

	test("phase 16: Profile.luck.auto is what the next AUTO lift really rolls with: base + the bonus of a stocked, unlocked, usable food; the base alone otherwise; never Feast, never Perfect", function()
		local profile = Profile.new(0)
		local mods = { baitEligible = true, feastOwned = true }
		expectEqual(Profile.luck(profile, mods).auto, 2, "a bare chain: the base")
		expect(Profile.setLanded(profile, 50) and Profile.setStock(profile, "reef_shrimp", 2), "two Reef Shrimp portions, unlocked at 50 m")
		profile.bait.equipped = "reef_shrimp"
		local luck = Profile.luck(profile, mods)
		expect(luck.auto == 4 and luck.bonus == 2 and luck.normal == 4 and luck.perfect == 6, "2 + 2: the AUTO lift gets the food, not the Perfect")
		profile.bait.feast = true
		luck = Profile.luck(profile, mods)
		expect(luck.feast == true and luck.normal == 8 and luck.perfect == 12 and luck.auto == 4, "Royal Feast doubles manual slams only: AUTO stays 2 + 2")
		expectEqual(Profile.luck(profile, { baitEligible = false, feastOwned = true }).auto, 2, "not eligible: the base")
		expectEqual(Profile.luck(profile).auto, 2, "nothing known about the player: the base")
		expect(Profile.setAurora(profile, true), "the Aurora Pearl")
		expectEqual(Profile.luck(profile, mods).auto, 7, "5 + 2")
		expectEqual(Profile.snapshot(profile, 0, mods).luck.auto, 7, "the snapshot carries it")
		expectEqual(LuckyOdds.Bait(2, 5, 2, false, false).multiplier, 7, "... and that is the pool an AUTO lift rolls in")
		expect(Profile.setStock(profile, "reef_shrimp", 0), "the last portion gone")
		expectEqual(Profile.luck(profile, mods).auto, 5, "no stock: the base")
		expect(Profile.setStock(profile, "reef_shrimp", 3), "stock again")
		profile.bait.equipped = "reef_shrimp"
		expect(Profile.setLanded(profile, 49), "the record one metre short of the food's depth (preview)")
		expectEqual(Profile.luck(profile, mods).auto, 5, "a food that is not unlocked adds nothing")
		expectEqual(Profile.luck(profile, mods).boosted, 100, "the 100x slam is exactly 100")
	end)
end
