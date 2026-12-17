--!nonstrict
-- LIFT THE OCEAN! / self-tests, part two (phase 7, converted for phase 8): exact cash, the kit's depth
-- and slam fixtures, reach without a chain, the Cosmic rank tests, sizes and mutations, migration,
-- the bouncing meter, save and rejoin.
-- A child of the Tests module (one script holds at most 200,000 characters). It is not run on its
-- own: Tests.run() requires it and calls the function below with its `test` and helpers, so these
-- tests count in the same "[OceanTests] N passed, M failed" line.
return function(ctx)
	local test, expect, expectEqual, expectNear = ctx.test, ctx.expect, ctx.expectEqual, ctx.expectNear
	local Config, CatchMath, Cash, BigCash = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.BigCash
	local Profile, Store, LiftService = ctx.Profile, ctx.Store, ctx.LiftService
	local T, LEVELS, ZONES = ctx.T, ctx.LEVELS, ctx.ZONES
	local KOI, FOX, PUFF, TURTLE, MARLIN, TITAN, UNKNOWN = ctx.KOI, ctx.FOX, ctx.PUFF, ctx.TURTLE, ctx.MARLIN, ctx.TITAN, ctx.UNKNOWN
	local profileWith, testStore, JSON, cash, ten = ctx.profileWith, ctx.testStore, ctx.JSON, ctx.cash, ctx.ten

	------------------------------------------------------------------------------------
	-- phase 7: exact cash, the kit's Strength fixtures, chain and Cosmic rank tests, variants,
	-- migration, the bouncing meter
	------------------------------------------------------------------------------------
	local SOVEREIGN = "72-Prismwake-Sovereign"
	local MEGALODON = "41-Gilded-Megalodon"

	test("depth and slam fixtures of the kit: 24/25, 84/85, 99/100, 249999/250000, 325000, 750000, 1600000 (reach = 2 x Strength, no chain)", function()
		local S = Cash.Strength
		-- { Strength, slam bar tier, depth, biome reached }
		local rows = {
			{ 24, 1, 48, 1 }, { 25, 2, 50, 2 }, { 84, 2, 168, 2 }, { 85, 3, 170, 2 }, { 99, 3, 198, 2 },
			{ 100, 3, 200, 3 }, { 249999, 12, 499998, 11 }, { 250000, 12, 500000, 12 },
			{ 325000, 13, 650000, 12 }, { 750000, 14, 1500000, 13 }, { 1600000, 15, 3200000, 15 },
			-- (phase 28) Beyond Cosmic: Lanternwake from 1,000,000 m, Thunderhead Reef from 3,000,000 m
			{ 499999, 13, 999998, 12 }, { 500000, 13, 1000000, 13 }, { 5000000, 15, 10000000, 22 },
		}
		for _, row in ipairs(rows) do
			local strength, level, depth, biome = row[1], row[2], row[3], row[4]
			local label = " at Strength " .. strength
			expectEqual(S.slam(strength).tier, level, "kit slam tier" .. label)
			expectEqual(S.reach(strength), depth, "kit reach" .. label)
			local landing = S.landing(strength)
			expectEqual(landing.depth, depth, "kit landing depth" .. label)
			expectEqual(landing.biome, biome, "kit landing biome" .. label)
			local view = S.view(strength)
			expectEqual(view.rawDepth, depth, "kit raw depth" .. label)
			expectEqual(view.depth, depth, "kit depth" .. label)
			expectEqual(view.biome, biome, "kit biome" .. label)
			expectEqual(S.view(strength, 1).depth, depth, "the kit ignores an old chain index" .. label)
			-- the game's own formula, with an obsolete starter chain on file
			local p = Profile.new(0)
			expect(Profile.setStrength(p, strength), "set" .. label)
			p.chainIndex = 1
			local reach, raw = Profile.reach(p)
			expectEqual(reach, depth, "game landing depth" .. label)
			expectEqual(raw, depth, "game raw depth" .. label)
			expectEqual(Profile.unlocked(p), biome, "game biome" .. label)
			expectEqual(Profile.slamLevel(strength), level, "game slam tier" .. label)
			expectEqual(Profile.stationInfo(p).level, 1, "the pull-up bar is the purchased one" .. label)
			expectEqual(Profile.trainGain(p), 1, "Strength per rep on the free bar" .. label)
			expectEqual(Profile.snapshot(p, 0).depth, depth, "snapshot depth" .. label)
			expectEqual(Profile.snapshot(p, 0).rawDepth, depth, "snapshot rawDepth" .. label)
			expectEqual(Profile.snapshot(p, 0).slam.tier, level, "snapshot slam tier" .. label)
		end
		expectEqual(T.metersPerStrength, 2, "two metres per Strength")
		-- the Cosmic rank thresholds are the last three slam bars' depths
		expectEqual(S.eligible(649999), 0, "649,999 m")
		expectEqual(S.eligible(650000), 1, "650,000 m")
		expectEqual(S.eligible(1499999), 1, "1,499,999 m")
		expectEqual(S.eligible(1500000), 2, "1,500,000 m")
		expectEqual(S.eligible(1712513), 2, "the 1,712,513 m reading")
		expectEqual(S.eligible(3199999), 2, "3,199,999 m")
		expectEqual(S.eligible(3200000), 3, "3,200,000 m")
		-- 255,100 Strength: 510,200 m, whatever chain index an old save carries
		local p = Profile.new(0)
		expect(Profile.setStrength(p, 255100), "255,100 Strength")
		p.chainIndex = 11
		local landing, raw = Profile.reach(p)
		expectEqual(landing, 510200, "510,200 m: an old chain index 11 caps nothing")
		expectEqual(raw, 510200, "510,200 m of raw reach")
		expectEqual(Profile.unlocked(p), 12, "Cosmic Ocean at 510,200 m")
		expectEqual(S.view(255100, 11).depth, 510200, "the kit agrees")
		expectEqual(Profile.snapshot(p, 0).depth, 510200, "snapshot depth")
		expectEqual(Profile.snapshot(p, 0).zone.name, "Cosmic Ocean", "snapshot zone")
		-- however strong and whatever is on file: never capped
		expect(Profile.setStrength(p, Profile.MAX_STRENGTH), "the preview clamp")
		for chain = 1, 12 do
			p.chainIndex = chain
			expectEqual((Profile.reach(p)), 2 * Profile.MAX_STRENGTH, "no cap with the old index " .. chain)
			expectEqual(Profile.unlocked(p), 22, "the last biome with the old index " .. chain)
			expectEqual(Cash.Income.reach[chain], ZONES[chain].depth, "the kit's distance " .. chain)
		end
		expectEqual(Cash.Income.chain, nil, "the kit sells no chain")
		-- the first lift still reaches 10 m (the floor only matters below 5 Strength)
		local fresh = Profile.new(0)
		expectEqual((Profile.reach(fresh)), 10, "Strength 0: 10 m")
		for _, pair in ipairs({ { 4, 10 }, { 5, 10 }, { 6, 12 }, { 24, 48 } }) do
			expect(Profile.setStrength(fresh, pair[1]), "Strength " .. pair[1])
			expectEqual((Profile.reach(fresh)), pair[2], "Strength " .. pair[1] .. ": " .. pair[2] .. " m")
			expectEqual(Profile.unlocked(fresh), 1, "the floor never crosses a biome boundary")
		end
		expect(Profile.setStrength(fresh, 25), "Strength 25")
		expectEqual((Profile.reach(fresh)), 50, "Strength 25: 50 m with $0 and nothing bought")
		expectEqual(Profile.unlocked(fresh), 2, "the Coral Kingdom is open")
		for i, name in ipairs(S.names) do
			expectEqual(ZONES[i].name, name, "biome name " .. i)
			expectEqual(ZONES[i].depth, S.depths[i], "biome depth " .. i)
		end
	end)

	test("income: the brief's five checks, the 72 base rates, the transitions and the rounding rule", function()
		-- 1. Sunstar Koi: exactly "1"
		expectEqual(Cash.rate("01-Sunstar-Koi"), "1", "Sunstar Koi")
		expectEqual(Cash.short("1"), "$1", "Sunstar Koi label")
		-- (phase 12: the numbers are the Ocean-Economy kit's base table)
		-- 2. Gilded Megalodon (the species, in The Abyss) in its natural standard form: $14.4Qa
		expectEqual(Config.species[MEGALODON].name, "Gilded Megalodon", "the species")
		expectEqual(Config.species[MEGALODON].zone, "Abyss", "it lives in The Abyss")
		expectEqual(Cash.rate(MEGALODON), "14400000000000000", "Gilded Megalodon")
		expectEqual(Cash.short(Cash.rate(MEGALODON)), "$14.4Qa", "Gilded Megalodon label")
		-- 3. a Cosmic Secret: $125Ud
		expectEqual(Cash.rate(SOVEREIGN), "125" .. string.rep("0", 36), "Cosmic Secret")
		expectEqual(Cash.short(Cash.rate(SOVEREIGN)), "$125Ud", "Cosmic Secret label")
		-- 4. a rank-2 Cosmic Secret: $12.5Dd
		expectEqual(Cash.rate(SOVEREIGN, "Standard", "Natural", 2), "125" .. string.rep("0", 38), "rank-2 Cosmic Secret")
		expectEqual(Cash.short(Cash.rate(SOVEREIGN, "Standard", "Natural", 2)), "$12.5Dd", "rank-2 label")
		-- 5. a max-rank Colossal Celestial Secret: $6.25Td before passes
		expectEqual(Cash.rate(SOVEREIGN, "Colossal", "Celestial", 3), "625" .. string.rep("0", 40), "max-rank Colossal Celestial Secret")
		expectEqual(Cash.short(Cash.rate(SOVEREIGN, "Colossal", "Celestial", 3)), "$6.25Td", "max-rank label")
		-- the same five through a profile (what the game pays), before passes
		local p = Profile.new(0)
		expect(Profile.dock(p, 0, 1, "01-Sunstar-Koi") and Profile.dock(p, 0, 2, MEGALODON) and Profile.dock(p, 0, 3, SOVEREIGN), "dock three")
		expect(Profile.dock(p, 0, 4, SOVEREIGN, { size = "Colossal", mutation = "Celestial" }), "dock the rare one")
		expectEqual(Profile.slotRate(p, 1), "1", "profile: Koi")
		expectEqual(Profile.slotRate(p, 2), "14400000000000000", "profile: Megalodon")
		expectEqual(Profile.slotRate(p, 3), "125" .. string.rep("0", 36), "profile: Cosmic Secret")
		expect(Profile.setCosmic(p, 0, 2), "rank 2")
		expectEqual(Profile.slotRate(p, 3), "125" .. string.rep("0", 38), "profile: rank-2 Cosmic Secret")
		expectEqual(Profile.slotRate(p, 2), "14400000000000000", "a rank only touches Cosmic Ocean creatures")
		expect(Profile.setCosmic(p, 0, 3), "rank 3")
		expectEqual(Profile.slotRate(p, 4), "625" .. string.rep("0", 40), "profile: max-rank Colossal Celestial Secret")
		expectEqual(Profile.snapshot(p, 0).slots[4].rate, "625" .. string.rep("0", 40), "the snapshot carries it")
		-- the inspect screen: every digit and the suffix spelled out
		local digits, word = Cash.full(Cash.rate(SOVEREIGN))
		expectEqual(digits, "$125" .. string.rep(",000", 12), "full digits")
		expectEqual(word, "undecillion", "suffix spelled out")

		-- all 72 creatures earn the kit's base amount; the old numeric rate column is not used
		local count = 0
		for zoneIndex, zone in ipairs(ZONES) do
			if zoneIndex > 12 then
				break -- (phase 28) the 72 original creatures (a Beyond Cosmic species has no legacy tier)
			end
			local list = Config.creatures[zone.id]
			for tier = 1, 6 do
				local id = list[tier].id
				local rate = Cash.rate(id)
				expect(BigCash.valid(rate) and rate ~= "0", "a rate for " .. id)
				-- (phase 17) a species has no rate of its own: without a tier Cash.rate previews its LEGACY tier
				expectEqual(rate, Cash.baseFor(id), "the preview without a tier = the legacy tier of " .. id)
				expectEqual(rate, Cash.Pools.baseFor(Cash.kitId[id], Config.tuning.tierNames[tier]), "kit base of " .. id .. " at its legacy tier")
				expectEqual(Cash.Income.base, nil, "Income.base (a rate per species) is gone")
				expectEqual(Profile.rateOf(Profile.new(0), id), rate, "Profile.rateOf " .. id)
				if tier > 1 then
					expect(BigCash.compare(rate, Cash.rate(list[tier - 1].id)) > 0, "rates rise with the tier in " .. zone.id)
				end
				count = count + 1
			end
			if zoneIndex > 1 then
				local before = Config.creatures[ZONES[zoneIndex - 1].id]
				expect(BigCash.compare(Cash.rate(list[1].id), Cash.rate(before[5].id)) > 0, "a new Common beats the last Legendary: zone " .. zoneIndex)
				expect(BigCash.compare(Cash.rate(list[1].id), Cash.rate(before[4].id)) > 0, "a new Common beats the last Epic: zone " .. zoneIndex)
				expect(BigCash.compare(Cash.rate(list[3].id), Cash.rate(before[6].id)) > 0, "a new Rare overtakes that Secret: zone " .. zoneIndex)
			end
		end
		expectEqual(count, 72, "72 earning creatures")
		-- rounded ONCE, halves up, after multiplying size x mutation x yield (and the depth factor and
		-- the Cosmic rank): the kit's rule since phase 12 (it was a floor before)
		expectEqual(Cash.rate("01-Sunstar-Koi", "Large", "Natural"), "2", "1 x 1.5 = 1.5 rounds up")
		expectEqual(Cash.rate("01-Sunstar-Koi", "Giant", "Natural"), "3", "1 x 2.5 = 2.5 rounds up")
		expectEqual(Cash.rate("01-Sunstar-Koi", "Large", "Gilded"), "3", "1 x 1.5 x 2, not round(1.5) x 2")
		expectEqual(Cash.rate("01-Sunstar-Koi", "Large", "Natural", 0, 115), "2", "1 x 1.5 x 1.15 = 1.725 rounds to 2")
		expectEqual(Cash.rate("01-Sunstar-Koi", "Standard", "Natural", 0, 130), "1", "1.3 rounds down")
		expectEqual(Cash.rate("01-Sunstar-Koi", "Standard", "Natural", 0, 150), "2", "1.5 rounds up")
		expectEqual(Cash.rate("01-Sunstar-Koi", "Colossal", "Celestial"), "50", "1 x 5 x 10")
		expectEqual(Cash.rate("03-Thunderpuff", "Giant", "Prismatic"), "50", "5 x 2.5 x 4")
		-- a cosmetic Mini Buddy earns nothing, whatever it looks like
		expectEqual(Cash.rate("mini_the_last_whale"), nil, "a Mini Buddy is not an earning creature")
		expectEqual(Profile.rateOf(Profile.new(0), "mini_the_last_whale"), "0", "a Mini Buddy earns $0")
		expectEqual(Profile.rateOf(Profile.new(0), UNKNOWN), "0", "an unknown id earns $0")
	end)

	test("tank totals: 8 slots, 11 with the space pass, duplicates of a species earn, the 2x counts once on the sum", function()
		local profile = Profile.new(0)
		local ids = { KOI, KOI, KOI, MEGALODON, SOVEREIGN, SOVEREIGN, TITAN, PUFF }
		local sum = "0"
		for i, id in ipairs(ids) do
			expect(Profile.dock(profile, 0, i, id), "dock " .. i)
			sum = BigCash.add(sum, Cash.rate(id))
		end
		expectEqual(#profile.slots, 8, "8 slots")
		expectEqual(Profile.firstEmptySlot(profile), nil, "all 8 taken")
		expectEqual(Profile.totalRate(profile), sum, "8 slots: the exact sum")
		expectEqual(Profile.totalRate(profile), "250000000000000000000014400000000000133", "8 slots: every digit (3 x $1 + $14.4Qa + 2 x $125Ud + $125 + $5)")
		expectEqual(select(2, Profile.dock(profile, 0, 9, KOI)), "BadSlot", "no slot 9 without the pass")
		expect(Profile.setPass(profile, 0, "space", true), "space on")
		expectEqual(#profile.slots, 11, "11 slots")
		local extra = { { MARLIN, "Giant", "Gilded" }, { SOVEREIGN, "Colossal", "Celestial" }, { KOI, "Standard", "Natural" } }
		for i, row in ipairs(extra) do
			expect(Profile.dock(profile, 0, 8 + i, row[1], { size = row[2], mutation = row[3] }), "dock " .. (8 + i))
			sum = BigCash.add(sum, Cash.rate(row[1], row[2], row[3]))
		end
		expectEqual(Profile.totalRate(profile), sum, "11 slots: the exact sum")
		expectEqual(Profile.snapshot(profile, 0).capacity, 11, "snapshot capacity")
		expect(Profile.setPass(profile, 0, "rich", true), "rich on")
		expectEqual(Profile.totalRate(profile), BigCash.mulSmall(sum, 2), "2x once, on the sum")
		expectEqual(Profile.snapshot(profile, 0).rate, BigCash.mulSmall(sum, 2), "snapshot rate with the pass")
		-- the four Koi are four specimens: each earns
		local koi = 0
		for i = 1, 11 do
			if profile.slots[i].speciesId == KOI then
				koi = koi + 1
				expectEqual(Profile.slotRate(profile, i), "1", "Koi in slot " .. i)
			end
		end
		expectEqual(koi, 4, "four Koi")
	end)

	test("the same specimen can never sit in two slots; a second specimen of the species docks and earns", function()
		local profile = Profile.new(0)
		local uid = Profile.newUid(profile)
		expect(Profile.dock(profile, 0, 1, KOI, { uid = uid }), "dock the specimen")
		expectEqual(profile.slots[1].uid, uid, "it keeps its uid")
		local ok, reason = Profile.dock(profile, 0, 2, KOI, { uid = uid })
		expectEqual(ok, false, "the same uid again")
		expectEqual(reason, "DuplicateSpecimen", "reason")
		expectEqual(profile.slots[2], false, "slot 2 still empty")
		expectEqual(Profile.totalRate(profile), "1", "it earns once")
		expect(Profile.dock(profile, 0, 2, KOI), "another Koi")
		expect(profile.slots[2].uid ~= uid, "the second Koi has its own uid")
		expectEqual(Profile.totalRate(profile), "2", "both Koi earn")
		expect(Profile.dock(profile, 0, 3, FOX), "dock a Clownfox")
		ok, reason = Profile.swap(profile, 0, 3, KOI, { uid = uid })
		expectEqual(ok, false, "swapping the docked specimen in a second time")
		expectEqual(reason, "DuplicateSpecimen", "swap reason")
		expectEqual(profile.slots[3].speciesId, FOX, "slot 3 unchanged")
		ok, reason = Profile.swap(profile, 0, 1, KOI, { uid = uid })
		expectEqual(reason, "DuplicateSpecimen", "not even over itself")
		-- it is not paid out either while it sits in the tank
		ok, reason = Profile.settleCatch(profile, 0, KOI, { uid = uid })
		expectEqual(ok, false, "settling a docked specimen")
		expectEqual(reason, "DuplicateSpecimen", "settle reason")
		expectEqual(profile.coins, "0", "nothing paid")
		-- a new uid is always beyond every uid in use
		local fresh = Profile.newUid(profile)
		for i = 1, 3 do
			expect(profile.slots[i].uid < fresh, "uid " .. i .. " is older")
		end
		-- a save that somehow holds one uid twice comes back with distinct uids
		local data = JSON.decode(JSON.encode(profile))
		data.slots[2].uid = data.slots[1].uid
		local restored = Profile.restore(data, 0)
		expect(restored.slots[1].uid ~= restored.slots[2].uid, "restore hands out uids again")
	end)

	test("the chain shop is gone: no route, no price table, no cap; every biome opens by Strength alone with $0 (both sides of each threshold)", function()
		expectEqual(Profile.buyChain, nil, "no Profile.buyChain")
		expectEqual(Profile.chainInfo, nil, "no Profile.chainInfo")
		expectEqual(Profile.setChain, nil, "no Profile.setChain")
		expectEqual(Cash.Income.chain, nil, "no chain price table in the kit")
		expectEqual(Config.chainTest, nil, "no toggle")
		local profile = Profile.new(0)
		expectEqual(profile.coins, "0", "no cash")
		for index = 2, #ZONES do
			local need = ZONES[index].depth / 2
			local label = " at zone " .. index
			expectEqual(Cash.Strength.depths[index], ZONES[index].depth, "the kit's threshold" .. label)
			expectEqual(Cash.Income.reach[index], ZONES[index].depth, "the kit's distance" .. label)
			-- one Strength short: the biome before
			expect(Profile.setStrength(profile, need - 1), "one short" .. label)
			expectEqual((Profile.reach(profile)), math.max(10, 2 * (need - 1)), "reach one short" .. label)
			expectEqual(Profile.unlocked(profile), index - 1, "biome one short" .. label)
			expectEqual((Profile.fishing(profile)), index - 1, "fished zone one short" .. label)
			expectEqual(Profile.nextZone(profile).index, index, "next zone one short" .. label)
			expectEqual(Profile.nextZone(profile).reps, 3, "one Strength away: 3 reps of 2/5 on the free bar" .. label)
			expectEqual(Cash.Strength.landing(need - 1).biome, index - 1, "the kit's biome one short" .. label)
			-- exactly enough: the biome opens, the dive lands at its threshold
			expect(Profile.setStrength(profile, need), "exactly enough" .. label)
			expectEqual((Profile.reach(profile)), ZONES[index].depth, "reach" .. label)
			expectEqual(Profile.unlocked(profile), index, "biome" .. label)
			local zone, depth = Profile.fishing(profile)
			expectEqual(zone, index, "fished zone" .. label)
			expectEqual(depth, ZONES[index].depth, "dive depth" .. label)
			local snap = Profile.snapshot(profile, 0)
			expectEqual(snap.depth, ZONES[index].depth, "snapshot depth" .. label)
			expectEqual(snap.zone.index, index, "snapshot zone" .. label)
			expectEqual(snap.zonesUnlocked, index, "snapshot zonesUnlocked" .. label)
			expectEqual(Cash.Strength.landing(need).biome, index, "the kit's biome" .. label)
			expect(Profile.recordLanding(profile, depth), "the landing is recorded" .. label)
			expectEqual(profile.bestLanded, ZONES[index].depth, "best landing" .. label)
		end
		expectEqual(profile.coins, "0", "still no cash: nothing was sold on the way down")
		expectEqual(profile.gym.barId, 1, "and nothing was bought: the free bar")
		expectEqual(profile.chainIndex, nil, "no chain index was written")
		expectEqual(profile.paid.chain, nil, "no chain payment was recorded")
		-- a rich account is not deeper: reach ignores the wallet and every purchase
		local rich = profileWith({ KOI })
		expect(Profile.setCoins(rich, 0, ten(40)) and Profile.setStrength(rich, 24), "$10Dd and 24 Strength")
		expectEqual((Profile.reach(rich)), 48, "48 m")
		expect(Profile.setStation(rich, 15), "even on the best bar")
		expectEqual((Profile.reach(rich)), 48, "still 48 m")
		expectEqual(Profile.unlocked(rich), 1, "still the Shallows")
		-- an old chain record on file changes nothing, short or long
		rich.chainIndex = 12
		rich.paid.chain = { c2 = "100" }
		expectEqual((Profile.reach(rich)), 48, "a long old chain adds nothing")
		local old = Profile.new(0)
		old.chainIndex = 1
		expect(Profile.setStrength(old, 250000), "250,000 Strength, the old starter chain, $0")
		expectEqual((Profile.reach(old)), 500000, "500,000 m")
		expectEqual(Profile.unlocked(old), 12, "Cosmic Ocean")
		expectEqual(Profile.snapshot(old, 0).zone.name, "Cosmic Ocean", "snapshot zone")
	end)

	test("buyCosmic: Cosmic Ocean unlocked, the recorded best landed depth, the previous rank, the exact price", function()
		local profile = profileWith({ SOVEREIGN, KOI })
		local base = Cash.rate(SOVEREIGN) -- $125Ud
		-- (phase 12) the kit's Cosmic rank costs: $25Dd / $450Dd / $8.75Td
		local price1, price2, price3 = "25" .. string.rep("0", 39), "45" .. string.rep("0", 40), "875" .. string.rep("0", 40)
		expectEqual(Cash.Income.cosmicCost[1], price1, "$25Dd")
		expectEqual(Cash.Income.cosmicCost[2], price2, "$450Dd")
		expectEqual(Cash.Income.cosmicCost[3], price3, "$8.75Td")
		expectEqual(Cash.short(price1), "$25Dd", "label 1")
		expectEqual(Cash.short(price2), "$450Dd", "label 2")
		expectEqual(Cash.short(price3), "$8.75Td", "its label")
		expect(Profile.setStrength(profile, 1600000), "top Strength: Cosmic Ocean by Strength alone")
		expect(Profile.setCoins(profile, 0, ten(45)), "plenty of cash")
		-- being strong enough is not enough: the depth must have been LANDED
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "NeedDepth", "no landing recorded")
		expect(Profile.recordLanding(profile, 649999), "land at 649,999 m")
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "NeedDepth", "one metre short")
		expect(Profile.recordLanding(profile, 650000), "land at 650,000 m")
		expectEqual(Profile.cosmicInfo(profile).next.depthOk, true, "depthOk")
		local ok, reason, info = Profile.buyCosmic(profile, 0)
		expect(ok, "rank 1 refused: " .. tostring(reason))
		expectEqual(info.stage, 1, "rank 1")
		expectEqual(info.multiplier, 10, "x10")
		expectEqual(info.price, price1, "price paid")
		expectEqual(profile.cosmicStage, 1, "granted")
		expectEqual(profile.paid.cosmic.s1, price1, "recorded with the grant")
		expectEqual(profile.coins, BigCash.sub(ten(45), price1), "debited exactly")
		expectEqual(Profile.slotRate(profile, 1), BigCash.mulSmall(base, 10), "the kept Cosmic creature earns x10")
		expectEqual(Profile.slotRate(profile, 2), "1", "a Shallows creature is untouched")
		-- a shallower landing never lowers the record; the next rank needs 1,500,000 m
		expect(Profile.recordLanding(profile, 100), "a shallow trip")
		expectEqual(profile.bestLanded, 650000, "the record stays")
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "NeedDepth", "rank 2 needs 1,500,000 m")
		expectEqual(select(2, Profile.buyCosmic(profile, 0, 1)), "AlreadyOwned", "the same request again")
		expectEqual(select(2, Profile.buyCosmic(profile, 0, 3)), "NotNext", "skipping a rank")
		expectEqual(select(2, Profile.buyCosmic(profile, 0, 4)), "BadIndex", "no rank 4")
		expectEqual(select(2, Profile.buyCosmic(profile, 0, 0)), "BadIndex", "no rank 0")
		expect(Profile.recordLanding(profile, 1712513), "the 1,712,513 m landing")
		ok, reason, info = Profile.buyCosmic(profile, 0, 2)
		expect(ok, "rank 2 refused: " .. tostring(reason))
		expectEqual(info.multiplier, 100, "x100")
		expectEqual(Profile.slotRate(profile, 1), BigCash.mulSmall(base, 100), "x100 replaces x10")
		expectEqual(Cash.short(Profile.slotRate(profile, 1)), "$12.5Dd", "the $125Ud Sovereign becomes $12.5Dd")
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "NeedDepth", "rank 3 needs 3,200,000 m")
		-- rank 3 at $8.75Td: one dollar short, then exactly enough
		expect(Profile.recordLanding(profile, 3200000), "land at 3,200,000 m")
		expect(Profile.setCoins(profile, 0, BigCash.sub(price3, "1")), "one dollar short of $8.75Td")
		expectEqual(Profile.cosmicInfo(profile).next.canBuy, false, "canBuy one dollar short")
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "NotEnoughCoins", "one dollar short at 43 digits")
		expectEqual(profile.cosmicStage, 2, "still rank 2")
		expectEqual(profile.coins, BigCash.sub(price3, "1"), "nothing charged")
		expect(Profile.setCoins(profile, 0, price3), "exactly $8.75Td")
		expectEqual(Profile.cosmicInfo(profile).next.canBuy, true, "canBuy with exactly enough")
		ok, reason, info = Profile.buyCosmic(profile, 0)
		expect(ok, "rank 3 refused: " .. tostring(reason))
		expectEqual(profile.coins, "0", "exactly enough")
		expectEqual(info.multiplier, 1000, "x1000")
		expectEqual(Cash.short(Profile.slotRate(profile, 1)), "$125Dd", "the Sovereign earns $125Dd")
		expectEqual(Profile.cosmicInfo(profile).next, nil, "no further rank")
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "MaxTier", "rank 3 is the last")
		-- future Cosmic creatures get the rank too; the rank survives shallow trips
		expect(Profile.dock(profile, 0, 3, SOVEREIGN, { size = "Colossal", mutation = "Celestial" }), "a later catch")
		expectEqual(Cash.short(Profile.slotRate(profile, 3)), "$6.25Td", "a later Colossal Celestial Sovereign: $6.25Td")
		expect(Profile.setZone(profile, 1), "fish the Shallows")
		expectEqual(Profile.cosmicStage(profile), 3, "the rank is kept")

		-- income is settled at the OLD rate before the rank changes it
		local saver = profileWith({ SOVEREIGN })
		expect(Profile.setStrength(saver, 400000) and Profile.recordLanding(saver, 800000), "ready for rank 1")
		expect(Profile.setCoins(saver, 0, price1), "exactly the price at t = 0")
		expect(Profile.buyCosmic(saver, 10), "buy at t = 10")
		expectEqual(saver.coins, BigCash.mulSmall(base, 10), "10 s at the old $125Ud/s remain after paying")
		Profile.accrue(saver, 11)
		expectEqual(saver.coins, BigCash.mulSmall(base, 20), "then 1 s at the new $1.25Dd/s")
		-- the rank needs Cosmic Ocean itself: a record alone is not enough when the Strength is short
		local short = profileWith({ KOI })
		expect(Profile.setStrength(short, 249999) and Profile.recordLanding(short, 800000), "one Strength short of Cosmic Ocean")
		expect(Profile.setCoins(short, 0, ten(45)), "plenty of cash")
		expectEqual(select(2, Profile.buyCosmic(short, 0)), "NeedDepth", "Cosmic Ocean is not unlocked")
		expectEqual(Profile.cosmicInfo(short).next.depthOk, false, "depthOk without the unlock")
		-- a rank is income only: it never moves the reach
		expectEqual((Profile.reach(profile)), 3200000, "the reach of the rank 3 owner is 2 x Strength")
		expectEqual((Profile.reach(saver)), 800000, "and so is the rank 1 owner's")
	end)

	test("reach: 2 m per Strength for everybody (at least 10 m), never capped, no toggle; a landing only moves the depth record", function()
		expectEqual(Config.chainTest, nil, "there is no chain toggle to read")
		local profile = profileWith({ KOI })
		expect(Profile.setStrength(profile, 300000), "Strength 300,000")
		expectEqual(profile.chainIndex, nil, "no chain index on file")
		local landing, raw = Profile.reach(profile)
		expectEqual(landing, 600000, "landing = 2 x Strength")
		expectEqual(raw, 600000, "raw depth")
		expectEqual(Profile.unlocked(profile), 12, "every zone by Strength alone")
		for _, strength in ipairs({ 0, 4, 5, 6, 24, 25, 99, 100, 249999, 250000, 1600000, Profile.MAX_STRENGTH }) do
			expect(Profile.setStrength(profile, strength), "Strength " .. strength)
			expectEqual((Profile.reach(profile)), math.max(10, 2 * strength), "the one rule at " .. strength)
			expectEqual((Profile.reach(profile)), CatchMath.depthForStrength(strength), "CatchMath.depthForStrength at " .. strength)
			expectEqual((Profile.reach(profile)), CatchMath.landingDepth(strength), "CatchMath.landingDepth at " .. strength)
			expectEqual(CatchMath.landingDepth(strength, 1), CatchMath.landingDepth(strength), "an old chain argument is ignored at " .. strength)
			expectEqual(Cash.Strength.reach(strength), 2 * strength, "the kit's reach at " .. strength)
			expectEqual(Profile.unlocked(profile), Profile.zonesUnlocked(strength), "zones at " .. strength)
		end
		expect(Profile.setCoins(profile, 0, ten(40)), "plenty of cash")
		expectEqual((Profile.reach(profile)), 2 * Profile.MAX_STRENGTH, "cash changes nothing")
		local snap = Profile.snapshot(profile, 0)
		expectEqual(snap.depth, 2 * Profile.MAX_STRENGTH, "snapshot depth: not capped at 500,000 m")
		expectEqual(snap.rawDepth, 2 * Profile.MAX_STRENGTH, "snapshot rawDepth")
		expectEqual(snap.fishDepth, 2 * Profile.MAX_STRENGTH, "the dive goes all the way")
		expectEqual(snap.zone.name, "The Worldheart", "(phase 28) the last designed biome goes on below 10,000,000 m")
		expectEqual(snap.chain, nil, "no chain in the snapshot")
		-- a landing moves the depth record and nothing else
		expect(Profile.setStrength(profile, 300), "Strength 300 (600 m: zone 4)")
		expect(Profile.recordLanding(profile, 600), "land at 600 m")
		expectEqual(profile.bestLanded, 600, "the record")
		expectEqual(profile.chainIndex, nil, "no chain progress is written")
		expect(Profile.setStrength(profile, 5000), "Strength 5,000")
		expectEqual((Profile.reach(profile)), 10000, "nothing remembered holds the landing")
		expect(Profile.recordLanding(profile, 100), "a shallow trip")
		expectEqual(profile.bestLanded, 600, "the record only rises")
	end)

	test("Cosmic test OFF: rank 0 for everyone, the saved rank is kept, nothing to buy", function()
		expectEqual(Config.cosmicTest(), false, "the toggle reads off")
		local profile = profileWith({ SOVEREIGN })
		profile.cosmicStage = 3
		profile.bestLanded = 3300000
		expect(Profile.setStrength(profile, 1700000), "everything unlocked by Strength")
		expectEqual(Profile.cosmicStage(profile), 0, "the rank that counts is 0")
		expectEqual(Profile.slotRate(profile, 1), Cash.rate(SOVEREIGN), "the plain $125Ud")
		expectEqual(Profile.totalRate(profile), Cash.rate(SOVEREIGN), "tank rate")
		expectEqual(Profile.releaseValue(profile, SOVEREIGN), BigCash.mulSmall(Cash.rate(SOVEREIGN), 20), "release value")
		local info = Profile.cosmicInfo(profile)
		expectEqual(info.enabled, false, "cosmic.enabled")
		expectEqual(info.stage, 0, "cosmic.stage")
		expectEqual(info.multiplier, 1, "cosmic.multiplier")
		expectEqual(info.next, nil, "nothing to buy")
		expect(Profile.setCoins(profile, 0, ten(45)), "plenty of cash")
		expectEqual(select(2, Profile.buyCosmic(profile, 0)), "Unavailable", "buyCosmic with the test off")
		expectEqual(profile.coins, ten(45), "nothing charged")
		expectEqual(profile.cosmicStage, 3, "the saved rank is untouched")
		expectEqual((Profile.reach(profile)), 3400000, "the reach is not capped at 500,000 m")
		-- switched on again, the saved rank counts at once
		Config.cashOverride.cosmic = true
		expectEqual(Profile.cosmicStage(profile), 3, "rank 3 again")
		expectEqual(Profile.slotRate(profile, 1), BigCash.mulSmall(Cash.rate(SOVEREIGN), 1000), "x1000 again")
		Config.cashOverride.cosmic = false
	end, { cosmic = false })

	test("the Cosmic toggle defaults ON and the test override wins; there is no chain toggle", function()
		expectEqual(T.cash.chainTest, nil, "no Config.tuning.cash.chainTest")
		expectEqual(Config.chainTest, nil, "no Config.chainTest")
		expectEqual(T.cash.cosmicTest, true, "Config.tuning.cash.cosmicTest")
		expectEqual(Config.cosmicTest(), true, "cosmic on in a default test")
		Config.cashOverride.cosmic = false
		expectEqual(Config.cosmicTest(), false, "cosmic off")
		Config.cashOverride.cosmic = true
		expectEqual(Config.cosmicTest(), true, "cosmic on")
		-- a strong new profile is held by nothing
		local profile = Profile.new(0)
		expect(Profile.setStrength(profile, 300000), "Strength 300,000")
		expectEqual((Profile.reach(profile)), 600000, "600,000 m with $0 and nothing bought")
		expectEqual(Profile.snapshot(profile, 0).chain, nil, "no chain in the snapshot")
		expectEqual(Profile.snapshot(profile, 0).cosmic.enabled, true, "snapshot cosmic.enabled")
	end)

	-- an old-shape (schema 1) profile exactly as the data store hands it back
	local function oldSave(fields)
		local slots = {}
		for i = 1, T.slots do
			slots[i] = false
		end
		local data = {
			strength = 0, coins = 0, carry = 0, pearl = 1, baits = { true }, bait = 1, stationLevel = 1,
			passes = { strong = false, rich = false, sweep = false, space = false }, trails = { owned = {} },
			LuckyShop = { charges = 0, minis = {}, receipts = {} }, cashReceipts = {}, serial = 0, slots = slots,
			log = {}, catches = 0, firstDockDone = false, lastAccrue = 0, nextUid = 1,
		}
		for key, value in pairs(fields or {}) do
			data[key] = value
		end
		return JSON.decode(JSON.encode(data))
	end
	local function veteran()
		local slots = { { uid = 1, speciesId = KOI, name = "Sunstar Koi", rate = 1, tier = 1, pinned = true }, false, { uid = 2, speciesId = TITAN, name = "Pearlclaw Titan", rate = 50, tier = 6, pinned = false } }
		for i = 4, T.slots do
			slots[i] = false
		end
		return oldSave({
			coins = 1234, carry = 0, strength = 100, stationLevel = 9, catches = 4, firstDockDone = true, slots = slots, nextUid = 3,
			log = { [KOI] = 3, [TITAN] = 1 }, cashReceipts = { c1 = { key = "pack1", productId = 7, coins = 5000 } },
			pendingCatch = { speciesId = PUFF, boosted = false }, baits = { true, true }, bait = 2,
		})
	end

	test("migration: an old save becomes the current schema exactly once (safe, fractional, unsafe, repeated); a bought station becomes the purchased bar", function()
		local said = {}
		local function say(text)
			table.insert(said, text)
		end
		-- a safe whole balance
		local a = veteran()
		local m = Profile.migrate(a, say)
		expectEqual(m, a, "migrated in place")
		expectEqual(m.schema, 6, "schema")
		expectEqual(m.coins, "1234", "coins: Cash.fromLegacy")
		expectEqual(m.milli, 0, "milli")
		expectEqual(m.carry, nil, "carry is gone")
		expectEqual(m.legacyCoins, nil, "nothing to review")
		expectEqual(m.stationLevel, 9, "the bought station level is kept on file")
		expectEqual(m.chainIndex, nil, "no chain index is created")
		expectEqual(m.gym.schema, 1, "gym schema")
		expectEqual(m.gym.barId, 9, "the station bought with cash before phase 7 is the purchased bar")
		expectEqual(m.gym.level, 1, "a new training level")
		expectEqual(m.gym.xp, 0, "a new XP meter")
		expectEqual(m.cosmicStage, 0, "no Cosmic rank")
		expectEqual(m.bestLanded, 0, "best landed: what the catch log proves (Shallows catches: 0 m), never the Strength")
		expectEqual(m.slots[1].size, "Standard", "slot 1 size")
		expectEqual(m.slots[1].mutation, "Natural", "slot 1 mutation")
		expectEqual(m.slots[1].rate, nil, "the frozen rate is dropped")
		expectEqual(m.slots[1].pinned, true, "the pin is kept")
		expectEqual(m.slots[3].speciesId, TITAN, "slot 3 kept")
		expectEqual(m.slots[3].rate, nil, "slot 3: no frozen rate")
		expectEqual(m.pendingCatch.size, "Standard", "pending catch size")
		expectEqual(m.pendingCatch.mutation, "Natural", "pending catch mutation")
		expectEqual(m.cashReceipts.c1.coins, "5000", "purchase history amount as a digit string")
		expectEqual(m.strength, 100, "Strength untouched")
		expectEqual(type(m.bait), "table", "the Bait Shop bag is created")
		expectEqual(next(m.bait.owned), nil, "... empty (phase 17: permanent ownership, nothing owned yet)")
		expect(m.bait.version == 2 and m.bait.stock == nil, "the kit's version 2 bag, no stock table")
		expectEqual(m.ladderBait, 2, "the old ladder's selection is kept as inert data")
		expectEqual(m.baits[2], true, "... and so is what it owned")
		expectEqual(m.aurora, false, "no Aurora Pearl")
		expectEqual(#said, 0, "no warning")
		-- nothing is multiplied by a zone ratio: the Titan earns the kit's $125 (phase 12), the wallet is the old number
		local p = Profile.restore(m, 0)
		expectEqual(p.coins, "1234", "restore: coins")
		expectEqual(Profile.slotRate(p, 3), "125", "restore: the Titan's new rate")
		expectEqual(Profile.totalRate(p), "126", "restore: tank rate")
		expectEqual(Profile.stationInfo(p).level, 9, "the bar in use is the one that was bought (9), not the Strength's tier (3)")
		expectEqual(Profile.stationInfo(p).name, "Trident Temple", "Trident Temple")
		expectEqual(p.gym.level, 1, "level 1")
		expectEqual(p.gym.xp, 0, "XP 0")
		expectEqual(p.stationLevel, 9, "the legacy field stays on file")
		expectEqual((Profile.reach(p)), 200, "the same 200 m as before")
		expectEqual(Profile.unlocked(p), 3, "the same three zones as before")

		-- fractional income is carried forward in thousandths, rounded down
		local b = Profile.migrate(oldSave({ coins = 1000020000, carry = 0.75 }), say)
		expectEqual(b.coins, "1000020000", "fractional: whole dollars")
		expectEqual(b.milli, 750, "fractional: thousandths")
		local c = Profile.migrate(oldSave({ coins = 7, carry = 0.9999 }), say)
		expectEqual(c.coins, "7", "0.9999 rounds down")
		expectEqual(c.milli, 999, "to 999 thousandths")
		local d = Profile.migrate(oldSave({ coins = 5.5, carry = 0.75 }), say)
		expectEqual(d.coins, "6", "5.5 + 0.75 = 6.25")
		expectEqual(d.milli, 250, "6.25: the quarter")
		local e = Profile.migrate(oldSave({ coins = 2 ^ 53 - 1, carry = 0.5 }), say)
		expectEqual(e.coins, "9007199254740991", "the largest safe balance")
		expectEqual(e.milli, 500, "with its fraction")
		local f = Profile.migrate(oldSave({ coins = 12, carry = "x" }), say)
		expectEqual(f.coins, "12", "a broken carry is ignored")
		expectEqual(f.milli, 0, "no thousandths from a broken carry")
		expectEqual(#said, 0, "still no warning")

		-- an unsafe balance is NOT converted: kept for review, the wallet starts at 0, one warning
		for label, bad in pairs({ big = 2 ^ 53, huge = 1e300, negative = -5, text = "12", flag = true }) do
			said = {}
			local u = Profile.migrate(oldSave({ coins = bad, carry = 0.5, strength = 30, catches = 2 }), say)
			expectEqual(u.coins, "0", "unsafe " .. label .. ": the wallet starts at 0")
			expectEqual(u.milli, 0, "unsafe " .. label .. ": milli")
			expectEqual(u.legacyCoins.coins, bad, "unsafe " .. label .. ": the old value is kept for review")
			expectEqual(u.legacyCoins.carry, 0.5, "unsafe " .. label .. ": with its carry")
			expectEqual(#said, 1, "unsafe " .. label .. ": one warning")
			expectEqual(u.strength, 30, "unsafe " .. label .. ": nothing else is lost")
			expectEqual(u.chainIndex, nil, "unsafe " .. label .. ": no chain")
			expectEqual(u.gym.barId, 1, "unsafe " .. label .. ": the free bar")
			-- repeated: nothing changes, nothing is granted or warned twice
			Profile.migrate(u, say)
			Profile.migrate(u, say)
			expectEqual(u.coins, "0", "repeat " .. label .. ": coins")
			expectEqual(u.legacyCoins.coins, bad, "repeat " .. label .. ": review value")
			expectEqual(#said, 1, "repeat " .. label .. ": still one warning")
			local back = Profile.restore(JSON.decode(JSON.encode(u)), 0)
			expectEqual(back.coins, "0", "restore " .. label .. ": coins")
			expectEqual(back.legacyCoins.coins, bad, "restore " .. label .. ": review value survives a save")
			expectEqual(back.strength, 30, "restore " .. label .. ": Strength")
		end
		-- values no data store can hold never crash it either
		for label, bad in pairs({ nan = 0 / 0, inf = math.huge, minus = -math.huge }) do
			said = {}
			local raw = oldSave({})
			raw.coins = bad
			local u = Profile.migrate(raw, say)
			expectEqual(u.coins, "0", label .. ": the wallet starts at 0")
			expectEqual(u.legacyCoins.coins, tostring(bad), label .. ": kept as text")
			expectEqual(#said, 1, label .. ": one warning")
		end

		-- repeated on a good save: twice = once
		said = {}
		local once = Profile.migrate(veteran(), say)
		local twice = Profile.migrate(Profile.migrate(veteran(), say), say)
		for _, key in ipairs({ "coins", "milli", "cosmicStage", "bestLanded", "schema", "stationLevel", "strength" }) do
			expectEqual(twice[key], once[key], "twice = once: " .. key)
		end
		expectEqual(twice.gym.barId, once.gym.barId, "twice = once: the bar")
		expectEqual(twice.gym.level, 1, "twice = once: the level")
		expectEqual(twice.cashReceipts.c1.coins, "5000", "twice: the receipt is converted once")
		-- a phase 7 (schema 2) profile gets its gym once; nothing else is touched. The tier phase 7
		-- showed by itself for its Strength (5,000 -> tier 7) is not a purchase and not a level.
		local converted = { schema = 2, coins = "77", milli = 5, strength = 5000, chainIndex = 1, cosmicStage = 0, bestLanded = 49 }
		Profile.migrate(converted, say)
		expectEqual(converted.schema, 6, "a schema 2 profile becomes the current schema")
		expectEqual(converted.gym.barId, 1, "the free bar: an automatic tier is no purchase")
		expectEqual(converted.gym.level, 1, "level 1")
		expectEqual(converted.gym.xp, 0, "XP 0")
		expectEqual(converted.chainIndex, 1, "the old chain index stays as inert data")
		expectEqual(converted.strength, 5000, "raw Strength untouched")
		expectEqual(converted.coins, "77", "its wallet is untouched")
		expectEqual(converted.milli, 5, "its remainder is untouched")
		converted.gym.barId, converted.gym.level, converted.gym.xp = 4, 9, 70 -- bought and trained since
		converted.schema = 2 -- (even if the mark were lost)
		Profile.migrate(converted, say)
		expectEqual(converted.gym.barId, 4, "an existing gym is never reset: the bar")
		expectEqual(converted.gym.level, 9, "the level")
		expectEqual(converted.gym.xp, 70, "the XP")
		-- restore converts an unmarked save itself and leaves the caller's table alone
		local raw = veteran()
		local restored = Profile.restore(raw, 0)
		expectEqual(restored.coins, "1234", "restore migrates")
		expectEqual(restored.chainIndex, nil, "restore: no chain")
		expectEqual(restored.gym.barId, 9, "restore: the purchased bar")
		expectEqual(raw.coins, 1234, "the caller's table is not changed")
		expectEqual(raw.schema, nil, "the caller's table is not marked")
		-- the reach of an old save is what its Strength gives: nothing is granted, nothing is capped
		for _, row in ipairs({ { 0, 1 }, { 24, 1 }, { 25, 2 }, { 99, 2 }, { 100, 3 }, { 249999, 11 }, { 250000, 12 }, { 499999, 12 }, { 500000, 13 }, { 5e6, 22 } }) do
			local g = Profile.migrate(oldSave({ strength = row[1], catches = 1 }), say)
			expectEqual(g.chainIndex, nil, "no chain index at Strength " .. row[1])
			expectEqual(g.gym.barId, 1, "the free bar (stationLevel 1) at Strength " .. row[1])
			expectEqual(g.bestLanded, 0, "no landing is invented from Strength " .. row[1])
			local gp = Profile.restore(g, 0)
			expectEqual((Profile.reach(gp)), math.max(10, 2 * row[1]), "the reach is what it was at Strength " .. row[1])
			expectEqual(Profile.unlocked(gp), row[2], "the biome by Strength alone at " .. row[1])
		end
		expectEqual(Profile.migrate(oldSave({ strength = 400000 }), say).bestLanded, 0, "no landing on record for a profile that never caught anything")
		local kelpFish = Config.creatures[ZONES[3].id][1].id
		expectEqual(Profile.migrate(oldSave({ strength = 5, catches = 2, log = { [kelpFish] = 1 } }), say).bestLanded, ZONES[3].depth, "a logged catch in zone 3 proves a landing at its entry depth")
		expectEqual(Profile.migrate(oldSave({ strength = "x" }), say).gym.barId, 1, "a broken Strength still gets the free bar")
		expectEqual(Profile.migrate("text", say), "text", "not a table: returned as it is")
		expectEqual(#said, 0, "no warning in all of that")
	end)

	test("Store: a version 1 save is migrated through the versioned hook, saved as the current version and loaded again unchanged", function()
		local backend = Store.memoryBackend(JSON)
		backend.docs.u_5 = JSON.decode(JSON.encode({ version = 1, rev = 7, savedAt = 0, data = veteran() }))
		local a = testStore({ backend = backend, jobId = "job-A" })
		local profile, mode = a.load(5)
		expectEqual(mode, "datastore", "loaded")
		expectEqual(profile.schema, 6, "migrated on load")
		expectEqual(profile.slots[1].yieldPct, 100, "(phase 12) an old creature gets the neutral earnings roll, no random one")
		expectEqual(profile.slots[1].catchMeters, nil, "and no landing is invented for it")
		expectEqual(profile.pendingCatch.yieldPct, 100, "the undecided catch too")
		expectEqual(profile.coins, "1234", "coins")
		expectEqual(profile.chainIndex, nil, "no chain is created")
		expectEqual(profile.gym.barId, 9, "the station bought with cash before phase 7 is the purchased bar")
		expectEqual(profile.gym.level, 1, "a new training level")
		expectEqual(profile.gym.xp, 0, "a new XP meter")
		expectEqual(profile.strength, 100, "raw Strength untouched")
		expectEqual(profile.slots[1].size, "Standard", "variants")
		expectEqual(profile.slots[1].pinned, true, "pin")
		expectEqual(profile.pendingCatch.speciesId, PUFF, "the undecided catch")
		-- loading alone writes only the lock: the stored copy is still the old save (nothing is lost by a crash here)
		expectEqual(backend.docs.u_5.data.coins, 1234, "the stored copy is untouched by loading")
		expectEqual(backend.docs.u_5.version, 1, "still version 1 in the store")
		expectEqual(backend.docs.u_5.lock.job, "job-A", "locked")
		expectEqual(a.release(5), true, "leave at once")
		expectEqual(backend.docs.u_5.version, Store.VERSION, "the first save is version 3")
		expectEqual(Store.VERSION, 6, "Store.VERSION")
		expectEqual(backend.docs.u_5.data.coins, "1234", "stored as a digit string")
		expectEqual(backend.docs.u_5.data.carry, nil, "no carry in the store")
		expectEqual(backend.docs.u_5.data.schema, 6, "marked with the current schema")
		expectEqual(backend.docs.u_5.data.gym.barId, 9, "the gym is stored with the wallet")
		expectEqual(backend.docs.u_5.backups, nil, "one migration, one backup")
		expectEqual(backend.docs.u_5.data.cashReceipts.c1.coins, "5000", "history converted")
		-- the way back: the untouched version 1 save travels with the document from now on
		local backup = backend.docs.u_5.backup
		expectEqual(backup.version, 1, "backup.version")
		expectEqual(backup.data.coins, 1234, "backup: the numeric balance")
		expectEqual(backup.data.stationLevel, 9, "backup: the bought station")
		expectEqual(backup.data.slots[3].rate, 50, "backup: the frozen rate")
		expectEqual(backup.data.schema, nil, "backup: not migrated")
		expectEqual(backup.data.chainIndex, nil, "backup: nothing added")
		local undone = Store.rollbackDoc(backend.docs.u_5)
		expectEqual(undone.version, 1, "rollbackDoc: a version 1 document again")
		expectEqual(undone.data.coins, 1234, "rollbackDoc: the old balance")
		expectEqual(undone.lock, nil, "rollbackDoc: no lock")
		expectEqual(undone.backup, nil, "rollbackDoc: no backup inside")
		expect(undone.data ~= backup.data, "rollbackDoc: a copy")
		expectEqual(Store.rollbackDoc({ version = 2, data = {} }), nil, "rollbackDoc: nothing to go back to")
		-- the player trains far ahead and comes back: no second conversion, the bar is mapped once
		local b = testStore({ backend = backend, jobId = "job-B" })
		local again = b.load(5)
		expectEqual(again.coins, "1234", "coins after the rejoin")
		expectEqual(again.gym.barId, 9, "the purchased bar after the rejoin")
		expect(Profile.setStrength(again, 300000), "train far ahead")
		again.stationLevel = 12 -- (a stray legacy value: never read again)
		expectEqual(b.release(5), true, "save")
		local c = testStore({ backend = backend, jobId = "job-C" })
		local third = c.load(5)
		expectEqual(third.strength, 300000, "Strength kept")
		expectEqual(third.gym.barId, 9, "the bar was mapped once, at migration")
		expectEqual(third.chainIndex, nil, "there is no chain")
		expectEqual((Profile.reach(third)), 600000, "and nothing holds the landing: 600,000 m")
		expectEqual(third.coins, "1234", "coins never doubled")
		expectEqual(third.cashReceipts.c1.coins, "5000", "history never doubled")
		expectEqual(c.save(5), true, "another save")
		expectEqual(backend.docs.u_5.backup.data.coins, 1234, "the backup is carried along unchanged")
		expectEqual(backend.docs.u_5.backup.data.strength, 100, "with the Strength of that day")
		-- a profile born in version 3 has nothing to go back to
		local fresh = c.load(77)
		expectEqual(c.release(77), true, "save a new profile")
		expectEqual(backend.docs.u_77.backup, nil, "no backup for a new profile")
		expectEqual(backend.docs.u_77.backups, nil, "and no later backups")
		expectEqual(fresh.schema, 6, "born in the current schema")
		-- an unsafe old balance survives the store with its review copy (the store's own warning is collected)
		backend.docs.u_6 = JSON.decode(JSON.encode({ version = 1, rev = 1, savedAt = 0, data = oldSave({ coins = 2 ^ 60, strength = 25, catches = 1 }) }))
		local warned = {}
		local realWarn = Profile.migrationWarn
		Profile.migrationWarn = function(text)
			table.insert(warned, text)
		end
		local okLoad, unsafe = pcall(c.load, 6)
		Profile.migrationWarn = realWarn
		expect(okLoad, "load: " .. tostring(unsafe))
		expectEqual(#warned, 1, "the game warns once about the unconverted balance")
		expectEqual(realWarn, warn, "and by default that warning goes to the output")
		expectEqual(unsafe.coins, "0", "unsafe: the wallet starts at 0")
		expectEqual(unsafe.legacyCoins.coins, 2 ^ 60, "unsafe: kept for review")
		expectEqual(c.release(6), true, "save it")
		expectEqual(backend.docs.u_6.data.legacyCoins.coins, 2 ^ 60, "the review copy is stored")
		expectEqual(backend.docs.u_6.data.coins, "0", "with the new wallet")
		-- the game starts its Store with this hook
		local options = LiftService.storeOptions({ backend = false })
		expectEqual(options.migrations, Profile.migrations, "LiftService.storeOptions hands the Store the migration")
		expectEqual(type(Profile.migrations[1]), "function", "from version 1")
		expectEqual(type(Profile.migrations[2]), "function", "from version 2 (the gym)")
		expectEqual(options.backend, nil, "the test asked for no backend")
	end)

	test("reconcile: a Cosmic rank whose save answer was lost is taken over once and paid once; old chain fields and the gym are never taken from the store", function()
		-- a Cosmic rank
		local cosmicBase = profileWith({ SOVEREIGN })
		expect(Profile.setCoins(cosmicBase, 0, ten(42)), "cash")
		local cosmicStored = Store.copy(cosmicBase)
		cosmicStored.cosmicStage = 1
		cosmicStored.paid.cosmic.s1 = Cash.Income.cosmicCost[1]
		cosmicStored.bestLanded = 700000
		expectEqual(Profile.reconcile(cosmicBase, cosmicStored), cosmicBase, "returns base")
		expectEqual(cosmicBase.cosmicStage, 1, "the rank is taken over")
		expectEqual(cosmicBase.coins, BigCash.sub(ten(42), Cash.Income.cosmicCost[1]), "and paid for exactly")
		expectEqual(cosmicBase.bestLanded, 700000, "the depth record only rises")
		Profile.reconcile(cosmicBase, cosmicStored)
		expectEqual(cosmicBase.coins, BigCash.sub(ten(42), Cash.Income.cosmicCost[1]), "a second reconcile charges nothing")
		expectEqual(cosmicBase.cosmicStage, 1, "and grants nothing")
		-- the live profile spent meanwhile: never below zero
		local poor = profileWith({ SOVEREIGN })
		expect(Profile.setCoins(poor, 0, "30"), "little cash")
		Profile.reconcile(poor, cosmicStored)
		expectEqual(poor.cosmicStage, 1, "the rank is still taken over")
		expectEqual(poor.coins, "0", "the wallet stops at zero")
		-- an old chain index in the store is inert: nothing is taken over and nothing is charged
		local base = profileWith({ KOI })
		expect(Profile.setCoins(base, 0, "1000"), "cash")
		local stored = Store.copy(base)
		stored.chainIndex = 2
		stored.coins = "900"
		stored.paid.chain = { c2 = "100" }
		Profile.reconcile(base, stored)
		expectEqual(base.chainIndex, nil, "no chain index appears")
		expectEqual(base.coins, "1000", "nothing is charged for a chain")
		expectEqual(base.paid.chain, nil, "no chain payment appears")
		expectEqual((Profile.reach(base)), 10, "and the reach is the Strength's")
		-- the gym: a bar is bought on the LIVE profile (debit and bar together), so the store's copy
		-- never wins, whichever way it differs
		local live = profileWith({ KOI })
		live.gym.barId = 2 -- bought a moment ago for the $100 it had
		local behind = Store.copy(live)
		behind.gym.barId = 1
		behind.coins = "100"
		Profile.reconcile(live, behind)
		expectEqual(live.gym.barId, 2, "the purchase is not rolled back")
		expectEqual(live.coins, "0", "and not refunded")
		local ahead = Store.copy(live)
		ahead.gym.barId = 9
		ahead.gym.level = 40
		Profile.reconcile(live, ahead)
		expectEqual(live.gym.barId, 2, "a better bar in the store is not taken over")
		expectEqual(live.gym.level, 1, "nor a level")
		expectEqual(live.coins, "0", "nothing charged")
		-- a cash pack that landed without its answer is added once, exactly
		local granted = profileWith({ KOI })
		expect(Profile.setCoins(granted, 0, "500"), "cash")
		local packStore = Store.copy(granted)
		packStore.cashReceipts.p9 = { key = "pack4", productId = 3743927536, coins = "1000000" }
		Profile.reconcile(granted, packStore)
		Profile.reconcile(granted, packStore)
		expectEqual(granted.coins, "1000500", "the pack is added once")
		-- nothing new: nothing changes
		local same = profileWith({ KOI })
		Profile.reconcile(same, Store.copy(same))
		expectEqual(same.coins, "0", "no change")
		expectEqual(same.gym.barId, 1, "no change in the gym")
	end)

	test("sizes and mutations: the weights, the boundaries, a seeded distribution; independent of luck and of each other", function()
		local sizes, mutations = T.sizes, T.mutations
		local want = {
			sizes = { { "Standard", 8500, 1, 1 }, { "Large", 1250, 1.5, 1.22 }, { "Giant", 240, 2.5, 1.55 }, { "Colossal", 10, 5, 1.9 } },
			mutations = { { "Natural", 9600, 1 }, { "Gilded", 300, 2 }, { "Prismatic", 90, 4 }, { "Celestial", 10, 10 } },
		}
		for i, row in ipairs(want.sizes) do
			expectEqual(sizes[i].name, row[1], "size " .. i)
			expectEqual(sizes[i].weight, row[2], "size weight " .. i)
			expectEqual(sizes[i].income, row[3], "size income " .. i)
			expectEqual(sizes[i].scale, row[4], "size scale " .. i)
			expectEqual(Cash.sizes[i], row[1], "the adapter knows size " .. i)
			-- the income factor on the screens is the one the exact maths uses ($1000 base)
			expectEqual(Cash.rate("11-Prism-Bell-Empress", row[1], "Natural"), cash(1400 * row[3]), "exact income of " .. row[1])
		end
		for i, row in ipairs(want.mutations) do
			expectEqual(mutations[i].name, row[1], "mutation " .. i)
			expectEqual(mutations[i].weight, row[2], "mutation weight " .. i)
			expectEqual(mutations[i].income, row[3], "mutation income " .. i)
			expectEqual(Cash.mutations[i], row[1], "the adapter knows mutation " .. i)
			expectEqual(Cash.rate("11-Prism-Bell-Empress", "Standard", row[1]), cash(1400 * row[3]), "exact income of " .. row[1])
		end
		local scales = { 1.00, 1.06, 1.14, 1.26, 1.42, 1.65 }
		for i, scale in ipairs(scales) do
			expectEqual(T.tierScale[i], scale, "tier scale " .. i)
		end
		local odds = CatchMath.variantOdds()
		expectNear(odds.sizes.Standard, 0.85, 1e-12, "P(Standard)")
		expectNear(odds.sizes.Colossal, 0.001, 1e-12, "P(Colossal)")
		expectNear(odds.mutations.Natural, 0.96, 1e-12, "P(Natural)")
		expectNear(odds.mutations.Celestial, 0.001, 1e-12, "P(Celestial)")
		-- (phase 17) the rolls are the kit's tickets 1..10000 (Income.tickets -> Income.newCatch):
		-- boundaries with a supplied ticket, through the game's adapter
		local function caught(sizeTicket, mutationTicket)
			return Cash.newCatch(ctx.KOI, 1, { size = sizeTicket, mutation = mutationTicket, yieldTicket = 1 }, 0, "Common")
		end
		for _, row in ipairs({ { 1, "Standard" }, { 5000, "Standard" }, { 8500, "Standard" }, { 8501, "Large" }, { 9750, "Large" }, { 9751, "Giant" }, { 9990, "Giant" }, { 9991, "Colossal" }, { 10000, "Colossal" } }) do
			expectEqual(caught(row[1], 1).size, row[2], "size at ticket " .. row[1])
		end
		for _, row in ipairs({ { 1, "Natural" }, { 5000, "Natural" }, { 9600, "Natural" }, { 9601, "Gilded" }, { 9900, "Gilded" }, { 9901, "Prismatic" }, { 9990, "Prismatic" }, { 9991, "Celestial" }, { 10000, "Celestial" } }) do
			expectEqual(caught(1, row[1]).mutation, row[2], "mutation at ticket " .. row[1])
		end
		for label, bad in pairs({ zero = 0, past = 10001, half = 1.5, nan = 0 / 0, text = "x" }) do
			expect(not pcall(caught, bad, 1), "a bad size ticket is refused, never replaced: " .. label)
			expect(not pcall(caught, 1, bad), "a bad mutation ticket is refused, never replaced: " .. label)
		end
		expectEqual(CatchMath.rollSize, nil, "the old U-based size roll is gone")
		expectEqual(CatchMath.rollMutation, nil, "the old U-based mutation roll is gone")
		-- a seeded source: 200,000 ticket triples as the kit draws them (Income.tickets: one ticket
		-- per roll, so luck cannot reach them), picked in the kit's tables
		local function pick(rows, ticket)
			for _, row in ipairs(rows) do
				ticket = ticket - row.weight
				if ticket <= 0 then
					return row.name
				end
			end
		end
		local random = Random.new(20261212)
		local n = 200000
		local sizeCount, mutationCount, both = {}, {}, 0
		for _ = 1, n do
			local tickets = Cash.tickets(random)
			local size = pick(Cash.Income.sizes, tickets.size)
			local mutation = pick(Cash.Income.mutations, tickets.mutation)
			sizeCount[size] = (sizeCount[size] or 0) + 1
			mutationCount[mutation] = (mutationCount[mutation] or 0) + 1
			if size == "Large" and mutation == "Gilded" then
				both = both + 1
			end
		end
		local tolerance = { Standard = 0.004, Large = 0.004, Giant = 0.002, Colossal = 0.0004, Natural = 0.003, Gilded = 0.002, Prismatic = 0.001, Celestial = 0.0004 }
		for name, p in pairs(odds.sizes) do
			expectNear((sizeCount[name] or 0) / n, p, tolerance[name], "seeded share of " .. name)
		end
		for name, p in pairs(odds.mutations) do
			expectNear((mutationCount[name] or 0) / n, p, tolerance[name], "seeded share of " .. name)
		end
		expectNear(both / n, 0.125 * 0.03, 0.001, "Large and Gilded together: the product of the two (independent)")
	end)

	test("the slam meter bounces: a triangle wave, the green zone is the top 14 %, never Perfect when nobody stops it", function()
		local M = T.meter
		expectEqual(M.sweepMs, 1200, "sweepMs")
		expectEqual(M.perfectFrom, 0.86, "perfectFrom")
		expectEqual(M.maxMs, 12000, "maxMs")
		expectEqual(M.perfectLuck, 1.5, "perfectLuck")
		expectEqual(M.durationMs, M.sweepMs, "the old name durationMs = one sweep")
		expectEqual(M.perfectStartMs, 1032, "the old name perfectStartMs = the start of the first window")
		expectEqual(M.perfectEndMs, 1200, "the old name perfectEndMs = the top of the first sweep")
		-- the triangle
		for _, row in ipairs({ { 0, 0 }, { 300, 0.25 }, { 600, 0.5 }, { 900, 0.75 }, { 1200, 1 }, { 1500, 0.75 }, { 1800, 0.5 }, { 2400, 0 }, { 3000, 0.5 }, { 3600, 1 }, { 4800, 0 }, { 6000, 1 }, { 11400, 0.5 }, { 12000, 0 } }) do
			expectNear(CatchMath.meterAt(row[1]), row[2], 1e-9, "meterAt " .. row[1] .. " ms")
		end
		for _, t in ipairs({ 1, 137, 599, 1031, 1199 }) do
			expectNear(CatchMath.meterAt(t), t / 1200, 1e-9, "rising at " .. t)
			expectNear(CatchMath.meterAt(2400 - t), t / 1200, 1e-9, "falling mirrors rising at " .. t)
			expectNear(CatchMath.meterAt(t + 2400), CatchMath.meterAt(t), 1e-9, "one bounce later at " .. t)
			expectNear(CatchMath.meterAt(t + 9600), CatchMath.meterAt(t), 1e-9, "four bounces later at " .. t)
		end
		for t = 0, 12000, 7 do
			local at = CatchMath.meterAt(t)
			expect(at >= 0 and at <= 1, "meterAt stays in 0..1 at " .. t)
		end
		for label, bad in pairs({ negative = -5, nan = 0 / 0, inf = math.huge, text = "600" }) do
			expectEqual(CatchMath.meterAt(bad), 0, "meterAt of " .. label)
			expectEqual(CatchMath.isPerfect(bad), false, "isPerfect of " .. label)
		end
		expectEqual(CatchMath.isPerfect(nil), false, "isPerfect of nil")
		-- the Perfect window: the END of the bar, on the way up and on the way back down
		for _, row in ipairs({ { 0, false }, { 150, false }, { 500, false }, { 936, false }, { 1031, false }, { 1032, true }, { 1033, true }, { 1080, true },
			{ 1200, true }, { 1300, true }, { 1367, true }, { 1369, false }, { 1500, false }, { 2400, false }, { 3431, false }, { 3433, true }, { 3600, true },
			{ 3767, true }, { 3769, false }, { 4800, false }, { 6000, true }, { 8400, true }, { 10800, true }, { 10967, true }, { 10969, false }, { 11999, false } }) do
			expectEqual(CatchMath.isPerfect(row[1]), row[2], "isPerfect " .. row[1] .. " ms")
			expectEqual(CatchMath.isPerfect(row[1]), CatchMath.meterAt(row[1]) >= M.perfectFrom, "isPerfect = meterAt >= perfectFrom at " .. row[1])
		end
		-- the green zone is 14 % of the bar: 336 of every 2400 ms
		local perfect = 0
		for t = 0, 2399 do
			if CatchMath.isPerfect(t) then
				perfect = perfect + 1
			end
		end
		expect(perfect >= 335 and perfect <= 337, "milliseconds in the window per bounce: " .. perfect)
		-- nobody stopped it: the auto-release at maxMs (and anything later) is never a Perfect
		expectEqual(CatchMath.isPerfect(M.maxMs), false, "maxMs")
		expectEqual(CatchMath.isPerfect(M.maxMs + 1200), false, "past maxMs, even at a peak")
		expectEqual(CatchMath.meterAt(M.maxMs), 0, "the marker is at the bottom at maxMs")
		-- AUTO lift (450 ms) and a 100x slam (500 ms) are not in the window
		expectEqual(CatchMath.isPerfect(450), false, "AUTO lift at 450 ms")
		expectEqual(CatchMath.isPerfect(500), false, "100x slam at 500 ms")
		expectEqual(CatchMath.timingLuck(CatchMath.isPerfect(1200)), 1.5, "a Perfect gives 1.5x")
		expectEqual(CatchMath.timingLuck(CatchMath.isPerfect(600)), 1, "anything else 1x")
	end)

	test("save and rejoin: wallet, remainder, variants, the gym (bar, level, XP), Cosmic rank and the depth record come back exactly", function()
		local backend = Store.memoryBackend(JSON)
		local a = testStore({ backend = backend, jobId = "job-A" })
		local profile = a.load(21)
		expect(Profile.dock(profile, 0, 1, SOVEREIGN, { size = "Colossal", mutation = "Celestial" }), "dock the rare one")
		expect(Profile.dock(profile, 0, 2, KOI, { size = "Large", mutation = "Prismatic" }), "dock a Koi")
		expect(Profile.pin(profile, 0, 1, true), "pin")
		expect(Profile.setStrength(profile, 1600000), "top Strength")
		profile.gym.barId, profile.gym.level, profile.gym.xp = 6, 21, 345 -- a bought bar, a real level (1,720 XP needed)
		expect(Profile.recordLanding(profile, 3231200), "the deepest landing")
		expect(Profile.setCosmic(profile, 0, 3), "rank 3")
		expect(Profile.setCoins(profile, 0, ten(41)), "a 42-digit balance")
		profile.milli = 999
		profile.paid.cosmic.s3 = Cash.Income.cosmicCost[3]
		profile.pendingCatch = { speciesId = MEGALODON, boosted = false, size = "Giant", mutation = "Gilded", uid = Profile.newUid(profile) }
		local rate = Profile.totalRate(profile)
		expectEqual(rate, BigCash.add("625" .. string.rep("0", 40), "6"), "$6.25Td + $6 (1 x 1.5 x 4)")
		expectEqual(a.release(21), true, "leave")
		local doc = backend.docs.u_21
		expectEqual(doc.data.coins, ten(41), "the wallet is stored as its digit string")
		expectEqual(type(doc.data.coins), "string", "never as a number")
		expectEqual(doc.data.milli, 999, "the remainder is stored")
		expectEqual(doc.data.slots[1].rate, nil, "no rate is stored")

		local b = testStore({ backend = backend, jobId = "job-B" })
		local again = b.load(21)
		expect(again ~= profile, "a new table")
		expectEqual(again.coins, ten(41), "coins")
		expectEqual(again.milli, 999, "milli")
		expectEqual(again.chainIndex, nil, "no chain")
		expectEqual(again.gym.barId, 6, "the purchased bar")
		expectEqual(again.gym.level, 21, "the training level")
		expectEqual(again.gym.xp, 345, "the XP inside it")
		expectEqual(Profile.stationInfo(again).name, "Frostfang", "Frostfang on the plot")
		expectEqual(again.cosmicStage, 3, "Cosmic rank")
		expectEqual(again.bestLanded, 3231200, "best landed")
		expectEqual(again.paid.cosmic.s3, Cash.Income.cosmicCost[3], "what was paid")
		expectEqual(again.slots[1].size, "Colossal", "size")
		expectEqual(again.slots[1].mutation, "Celestial", "mutation")
		expectEqual(again.slots[1].pinned, true, "pin")
		expectEqual(again.slots[2].size, "Large", "second size")
		expectEqual(again.slots[2].mutation, "Prismatic", "second mutation")
		expectEqual(Profile.totalRate(again), rate, "the same income, recalculated")
		expectEqual((Profile.reach(again)), 3200000, "the same reach")
		expectEqual(again.pendingCatch.size, "Giant", "the undecided catch keeps its size")
		expectEqual(again.pendingCatch.mutation, "Gilded", "and its mutation")
		-- no offline income: the earning clock restarts at the load
		local coins, milli = Profile.walletAt(again, again.lastAccrue)
		expectEqual(coins, ten(41), "nothing earned while away")
		expectEqual(milli, 999, "the remainder is as it was")
		-- the undecided catch is settled on the way in, with its variants
		local kind, slot = Profile.settlePending(again, again.lastAccrue)
		expectEqual(kind, "Docked", "docked")
		expectEqual(again.slots[slot].size, "Giant", "docked with its size")
		expectEqual(Profile.slotRate(again, slot), BigCash.mulSmall(Cash.rate(MEGALODON), 5), "8Qa x 2.5 x 2")
		expectEqual(b.closeAll(1), true, "shutdown saves")
	end)
end
