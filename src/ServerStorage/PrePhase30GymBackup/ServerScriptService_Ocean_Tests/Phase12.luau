--!nonstrict
-- LIFT THE OCEAN! / self-tests, part seven (phase 12, the owner's Ocean-Economy kit, job FISH): one
-- earnings roll per fish. The kit's tables in the ONE Income module, the specimen record (yieldPct,
-- catchMeters) through Cash / CatchMath / Profile, the Void depth bands, the kit's section 5 proofs
-- on the profile, the schema 4 -> 5 migration (decision 6), the disclosure, the 100x slam adapter.
-- A child of the Tests module, like Phase7 .. Phase11: Tests.run() calls the function below with its
-- `test` and helpers. (The same rules through the remotes: ZCases.Fish12, cases 50 and up. The gym:
-- Phase12Gym.)
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, CatchMath, Cash, BigCash = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.BigCash
	local Profile, Store = ctx.Profile, ctx.Store
	local T, ZONES, KOI, FOX, PUFF, TITAN = ctx.T, ctx.ZONES, ctx.KOI, ctx.FOX, ctx.PUFF, ctx.TITAN
	local testStore, JSON, kitWorld = ctx.testStore, ctx.JSON, ctx.kitWorld
	local Income = Cash.Income
	local IMP = Config.creatures[ZONES[11].id][1].id -- Duskwing Imp, the Void's Common: $3No
	local WYRM = Config.creatures[ZONES[11].id][6].id -- Singularity Wyrm, the Void's Secret: $675No
	local ORCA = Config.creatures[ZONES[10].id][6].id -- Atlantis' Secret
	local BUNNY = Config.creatures[ZONES[12].id][1].id -- Starwish Bunnyfin, the Cosmic Common: $500Dc
	local SOVEREIGN = Config.creatures[ZONES[12].id][6].id

	local function zeros(lead, count)
		return lead .. string.rep("0", count)
	end
	-- a Standard Natural Sunstar Koi caught with yield ticket `ticket`, docked in `slot`
	local function dockKoi(profile, slot, ticket)
		-- (phase 17) the tutorial gift needs the server's pending tutorial attempt (a Shallows landing)
		local uid = Profile.newUid(profile)
		local fish = CatchMath.firstKoi(uid, { yieldTicket = ticket }, { kind = "Tutorial", tutorialPending = true, serial = uid, startStrength = 0, landedMeters = 0 })
		local ok, reason = Profile.dock(profile, profile.lastAccrue, slot, KOI, fish)
		expect(ok, "dock the Koi: " .. tostring(reason))
		return fish
	end
	-- two plain values are the same data (tables: the same keys with the same values, whatever the order)
	local function same(a, b)
		if type(a) ~= "table" or type(b) ~= "table" then
			return a == b
		end
		for key, value in pairs(a) do
			if not same(value, b[key]) then
				return false
			end
		end
		for key in pairs(b) do
			if a[key] == nil then
				return false
			end
		end
		return true
	end
	local function rejects(label, fn, ...)
		expect(not pcall(fn, ...), label .. ": expected a rejection")
	end

	test("phase 12 tables: 72 base rates, 12 pack prices (8 s of the local Rare), the Cosmic costs, the nine yields 30/18/12/12/10/8/5/3/2 %, one copy of the size and mutation weights", function()
		-- (phase 17) a species has no rate of its own: 72 species x 6 rarities = 432 base rates (DepthPools)
		local count, pairsCount = 0, 0
		for kit, entry in pairs(Cash.Pools.byId) do
			count += 1
			expect(Cash.catalogId[kit] ~= nil, "a creature for " .. kit)
			for _, tier in ipairs(Cash.Pools.tiers) do
				local amount = Cash.Pools.baseFor(kit, tier)
				expect(BigCash.valid(amount) and amount ~= "0" and amount == Cash.Pools.zones[entry.stage].byTier[tier], "a rate for " .. kit .. " as " .. tier)
				pairsCount += 1
			end
		end
		expectEqual(count, 198, "198 species (phase 20: the 72 and the 36 of the expansion, which earn the same; phase 28: + the 90 of Beyond Cosmic)")
		expectEqual(pairsCount, 1188, "1188 species x rarity base rates")
		expectEqual(Income.base, nil, "Income.base is gone")
		local spots = { { KOI, "1" }, { FOX, "2" }, { PUFF, "5" }, { TITAN, "125" }, { "05-Dawnbreaker-Marlin", "32" }, { "07-Moonbow-Tang", "40" },
			{ "41-Gilded-Megalodon", "14400000000000000" }, { IMP, zeros("3", 30) }, { WYRM, zeros("675", 30) }, { BUNNY, zeros("5", 35) }, { SOVEREIGN, zeros("125", 36) } }
		for _, row in ipairs(spots) do
			expectEqual(Cash.rate(row[1]), row[2], "base rate of " .. row[1] .. " at its legacy tier")
			expectEqual(Cash.baseFor(row[1]), row[2], "Cash.baseFor without a tier")
		end
		local packs = { "40", "1600", "200000", "48000000", "38400000000", "19200000000000", "14400000000000000", "168000000000000000000",
			"672000000000000000000000", "14000000000000000000000000000", "192000000000000000000000000000000", "32000000000000000000000000000000000000" }
		expectEqual(Profile.foodCount(), 22, "twenty-two foods (phase 28)")
		for i, price in ipairs(packs) do
			local item = Profile.foodAt(i)
			expectEqual(item.price, price, "pack price " .. i)
			expectEqual(item.price, Income.bait[item.id], "read from Income.bait " .. i)
			expectEqual(item.price, BigCash.mulSmall(Cash.rate(Config.creatures[ZONES[i].id][3].id), 8), "eight seconds of the local Rare " .. i)
		end
		expectEqual(Income.cosmicCost[1], zeros("25", 39), "$25Dd")
		expectEqual(Income.cosmicCost[2], zeros("45", 40), "$450Dd")
		expectEqual(Income.cosmicCost[3], zeros("875", 40), "$8.75Td")
		expect(Income.cosmicReach[1] == 650000 and Income.cosmicReach[2] == 1500000 and Income.cosmicReach[3] == 3200000, "at 650,000 / 1,500,000 / 3,200,000 m")
		local info = Profile.cosmicInfo(Profile.new(0))
		expect(info.next.price == Income.cosmicCost[1] and info.next.needDepth == 650000, "Profile.cosmicInfo reads the one table")
		-- the nine yields: every ticket 1..10000 once
		local want = { { 100, 3000 }, { 115, 1800 }, { 130, 1200 }, { 150, 1200 }, { 175, 1000 }, { 200, 800 }, { 250, 500 }, { 300, 300 }, { 400, 200 } }
		local seen = {}
		for ticket = 1, 10000 do
			local pct = Income.rollYield(ticket)
			seen[pct] = (seen[pct] or 0) + 1
		end
		local run = 0
		for i, row in ipairs(want) do
			expect(Income.yields[i].pct == row[1] and Income.yields[i].weight == row[2], "yield row " .. i)
			expectEqual(seen[row[1]], row[2], "tickets giving " .. row[1] .. " %")
			expectEqual(Income.rollYield(run + 1), row[1], "first ticket of " .. row[1])
			run += row[2]
			expectEqual(Income.rollYield(run), row[1], "last ticket of " .. row[1])
			expectEqual(Cash.validYield(row[1]), true, "a saved yield " .. row[1])
		end
		expectEqual(run, 10000, "the weights sum to 10,000")
		for _, bad in ipairs({ 0, 10001, 1.5, -1, "3" }) do
			rejects("ticket " .. tostring(bad), Income.rollYield, bad)
		end
		expect(not Cash.validYield(123) and not Cash.validYield(nil) and not Cash.validYield("100"), "anything else is no yield")
		-- the rolled weights (Config.tuning, unchanged) are the kit's disclosed weights: one truth
		for key, list in pairs({ sizes = Income.sizes, mutations = Income.mutations }) do
			expectEqual(#T[key], #list, key .. ": four rows")
			for i, row in ipairs(list) do
				expect(T[key][i].name == row.name and T[key][i].weight == row.weight and T[key][i].income == row.incomeMultiplier, key .. " row " .. i .. " is the same in Config and Income")
			end
		end
		expect(T.sizes[1].weight == 8500 and T.sizes[2].weight == 1250 and T.sizes[3].weight == 240 and T.sizes[4].weight == 10, "sizes 8500 / 1250 / 240 / 10")
		expect(T.mutations[1].weight == 9600 and T.mutations[2].weight == 300 and T.mutations[3].weight == 90 and T.mutations[4].weight == 10, "mutations 9600 / 300 / 90 / 10")
		expectEqual(Config.tuning.aurora.price, "500", "the Aurora Pearl stays $500")
	end)

	test("phase 12 rate: base x size x mutation x yield x depth x Cosmic, rounded once, halves up; a $1 Koi earns $1 / $2 / $3 / $4 with 60 / 30 / 8 / 2 %", function()
		local byPct = { [100] = "1", [115] = "1", [130] = "1", [150] = "2", [175] = "2", [200] = "2", [250] = "3", [300] = "3", [400] = "4" }
		for pct, want in pairs(byPct) do
			expectEqual(Cash.rate(KOI, "Standard", "Natural", 0, pct), want, "a $1 Koi at " .. pct .. " %")
		end
		expectEqual(Cash.rate(KOI, "Standard", "Natural", 0, nil), "1", "no saved yield = 100 %")
		expectEqual(Cash.rate(KOI, "Large", "Gilded", 0, 150), "5", "1 x 1.5 x 2 x 1.5 = 4.5 rounds up, once")
		expectEqual(Cash.rate(PUFF, "Giant", "Prismatic", 0, 175), "88", "5 x 2.5 x 4 x 1.75 = 87.5 rounds up")
		expectEqual(Cash.rate(TITAN, "Standard", "Natural", 0, 400), "500", "the best identical Titan: $500")
		expectEqual(Cash.rate(SOVEREIGN, "Colossal", "Celestial", 3, 400), zeros("25", 42), "125Ud x 5 x 10 x 4 x 1000")
		expectEqual(Cash.rate(IMP, "Standard", "Natural", 3, 400, 450000), BigCash.mulSmall(zeros("3", 30), 4 * 128), "a Void catch: yield and band, no Cosmic boost")
		local r, why = Cash.rate(KOI, "Standard", "Natural", 0, 123)
		expect(r == nil and why == "BadSpecimen", "an unknown yield is not replaced")
		r, why = Cash.rate(KOI, "Standard", "Natural", 0, 100, 60)
		expect(r == nil and why == "BadSpecimen", "a landing outside the creature's biome is not replaced")
		expectEqual(Profile.rateOf(Profile.new(0), KOI, "Standard", "Natural", 123), "0", "such a record earns nothing")
		-- the same-look odds of a $1 Koi (Data/Same-Look-Odds.csv)
		local d = Cash.distribution(KOI, 0, "Standard", "Natural")
		expect(d.total == 10000 and #d.details == 9 and #d.amounts == 4, "nine rolls, four dollar amounts")
		for i, percent in ipairs({ 60, 30, 8, 2 }) do
			expect(d.amounts[i].amount == tostring(i) and d.amounts[i].percent == percent, "$" .. i .. "/s: " .. percent .. " %")
		end
		local full = Cash.distribution(SOVEREIGN, 3)
		local sum = 0
		for _, row in ipairs(full.details) do
			sum += row.weight
		end
		expect(#full.details == 144 and sum == full.total and full.total == 1e12, "144 outcomes, integer weights")
		local doubled = Cash.distribution(KOI, 0, "Standard", "Natural", true)
		expectEqual(doubled.amounts[4].amount, "8", "with double cash the same four rows pay x2")
	end)

	test("kit section 5: two Standard Natural Sunstar Koi with yield tickets 1 and 10,000 earn $1/s and $4/s, $5/s together, $10/s with rich; the same after moving slots, a save, a rejoin and a settlement", function()
		local store, backend = testStore()
		local profile = store.load(41)
		local a = dockKoi(profile, 1, 1)
		local b = dockKoi(profile, 2, 10000)
		expect(a.size == "Standard" and a.mutation == "Natural" and b.size == "Standard" and b.mutation == "Natural", "identical to look at")
		expect(a.yieldPct == 100 and b.yieldPct == 400 and a.catchMeters == 0 and b.catchMeters == 0, "100 % and 400 %, catchMeters 0")
		expectEqual(Profile.slotRate(profile, 1), "1", "$1/s")
		expectEqual(Profile.slotRate(profile, 2), "4", "$4/s")
		expectEqual(Profile.totalRate(profile), "5", "$5/s together")
		expectEqual(CatchMath.rate(profile.slots[2], 0), "4", "CatchMath.rate reads the record")
		local snap = Profile.snapshot(profile, 0)
		expect(snap.slots[1].rate == "1" and snap.slots[2].rate == "4" and snap.rate == "5", "snapshot rates")
		expect(snap.slots[1].sell == "20" and snap.slots[2].sell == "80", "sell = 20 s of that copy's rate")
		expect(snap.slots[2].yieldPct == 400 and snap.slots[2].catchMeters == 0 and snap.slots[1].yieldPct == 100, "rows carry yieldPct and catchMeters")
		-- a settlement: 10 s at $5/s
		Profile.accrue(profile, 10)
		expectEqual(profile.coins, "50", "10 s at $5/s")
		-- rich: settled first at the old rate, then x2 once on the sum
		expect(Profile.setPass(profile, 20, "rich", true), "rich")
		expectEqual(profile.coins, "100", "20 s at $5/s before the pass counts")
		expectEqual(Profile.totalRate(profile), "10", "$10/s with rich")
		expect(Profile.slotRate(profile, 2) == "4" and Profile.sellValue(profile, 2) == "80", "the pass never touches a copy's own rate or payout")
		Profile.accrue(profile, 20.5)
		expect(profile.coins == "105" and profile.milli == 0, "half a second at $10/s")
		-- moving slots: the 400 % copy is taken out of slot 2 and docked in slot 7 as the same specimen
		local moved = profile.slots[2]
		profile.slots[2] = false
		expect(Profile.dock(profile, 20.5, 7, KOI, moved), "dock it in slot 7")
		expect(profile.slots[7].uid == moved.uid and profile.slots[7].yieldPct == 400 and Profile.slotRate(profile, 7) == "4", "the same copy, the same $4/s")
		expectEqual(Profile.totalRate(profile), "10", "still $10/s")
		-- a save and a rejoin on another server
		expectEqual(store.save(41), true, "saved")
		local doc = backend.docs.u_41
		expect(doc.version == 6 and doc.data.schema == 6, "version 6")
		expect(doc.data.slots[7].tierName == "Common" and doc.data.slots[7].depthVersion == 2, "the copy's rarity is in the save")
		expect(doc.data.slots[7].yieldPct == 400 and doc.data.slots[7].catchMeters == 0 and doc.data.slots[1].yieldPct == 100, "the roll is in the save")
		expectEqual(doc.data.slots[7].rate, nil, "no rate is stored")
		local coins = profile.coins
		expectEqual(store.release(41), true, "leave")
		local other = testStore({ backend = backend, jobId = "job-B" })
		local back = other.load(41)
		expect(back.slots[1].yieldPct == 100 and back.slots[7].yieldPct == 400 and back.slots[7].catchMeters == 0, "the rejoin has the same two copies")
		expect(Profile.slotRate(back, 1) == "1" and Profile.slotRate(back, 7) == "4" and Profile.totalRate(back) == "10", "$1, $4, $10 after the rejoin")
		expectEqual(back.coins, coins, "the wallet is the saved one: nothing is paid for the time away")
		Profile.accrue(back, 3)
		expectEqual(back.coins, BigCash.add(coins, "30"), "3 s at $10/s after the rejoin")
		-- nothing recalculates the roll: pinning, a Cosmic rank, a deeper record, more Strength
		expect(Profile.pin(back, 3, 7, true) and Profile.setCosmic(back, 3, 3) and Profile.recordLanding(back, 3200000), "pin, rank 3, a deep record")
		expect(Profile.setStrength(back, 1600000), "and a lot of Strength")
		expect(back.slots[7].yieldPct == 400 and back.slots[7].catchMeters == 0 and Profile.slotRate(back, 7) == "4", "the Koi is what it was")
	end)

	test("a +4 copy beats a +1 copy of the same species: CatchMath.best ranks every copy by its own rate (ties by uid) and Swap's lowest earner is the +1 copy", function()
		local profile = Profile.new(0)
		local plus4 = dockKoi(profile, 1, 10000) -- uid 1, $4
		local plus1 = dockKoi(profile, 2, 1) -- uid 2, $1
		local twin = dockKoi(profile, 3, 3000) -- uid 3, $1 (the last 100 % ticket)
		expect(Profile.dock(profile, 0, 4, FOX), "a $2 Clownfox")
		local owned = {}
		for i = 1, 4 do
			owned[i] = profile.slots[i]
		end
		local best = CatchMath.best(owned, 3, 0)
		expectEqual(#best, 3, "three slots")
		expect(best[1].uid == plus4.uid and best[2].speciesId == FOX and best[3].uid == plus1.uid, "$4 Koi, $2 Clownfox, then the $1 Koi with the lower uid")
		local all = CatchMath.best({ owned[3], owned[2], owned[4], owned[1] }, 8, 0)
		expect(#all == 4 and all[1].uid == plus4.uid and all[3].uid == plus1.uid and all[4].uid == twin.uid, "stable whatever the order handed in; 8 slots are fine")
		expectEqual(#CatchMath.best(owned, 11, 0), 4, "11 slots too")
		rejects("a repeated uid", CatchMath.best, { owned[1], owned[1] }, 3, 0)
		rejects("no uid", CatchMath.best, { { speciesId = KOI } }, 3, 0)
		expect(profile.slots[1] == owned[1] and profile.slots[4] == owned[4], "nothing was mutated")
		-- Swap: the lowest earner is the +1 copy (lowest uid among equals), never the +4 copy of the same species
		expectEqual(Profile.lowestUnpinned(profile), 2, "the +1 Koi")
		expect(Profile.pin(profile, 0, 2, true), "pin it")
		expectEqual(Profile.lowestUnpinned(profile), 3, "then its twin")
		local ok, _, info = Profile.swap(profile, 0, 3, KOI, { yieldPct = 250, uid = Profile.newUid(profile) })
		expect(ok and info.oldRate == "1" and info.newRate == "3" and info.gain == "2", "a 250 % Koi replaces it: +$2/s")
		expectEqual(Profile.totalRate(profile), "10", "4 + 1 + 3 + 2")
		-- Release / Sell / Replace pay 20 s of THAT copy's rate
		expectEqual(Profile.releaseValue(profile, KOI, { yieldPct = 400 }), "80", "release value of a +4 copy")
		expectEqual(Profile.releaseValue(profile, KOI, { yieldPct = 100 }), "20", "and of a +1 copy")
		local sold
		ok, _, sold = Profile.sell(profile, 0, 1, plus4.uid)
		expect(ok and sold.coins == "80" and sold.rate == "4" and sold.yieldPct == 400 and sold.catchMeters == 0, "selling the +4 copy pays $80")
		local _, _, replaced = Profile.replace(profile, 0, 3, FOX, nil)
		expect(replaced.sold == "60" and replaced.oldRate == "3", "replacing the 250 % Koi pays 20 x $3")
		expectEqual(profile.coins, "140", "80 + 60")
	end)

	test("Void depth bands: x1 at 100,000 m, x2 per 50,000 m, x128 at 450,000 .. 499,999 m; the boundaries 149,999 / 150,000 and 499,999 / 500,000; only Void catches; a stored fish never changes", function()
		local base = Cash.rate(IMP)
		for band = 0, 7 do
			local lo, hi = 100000 + 50000 * band, 149999 + 50000 * band
			for _, meters in ipairs({ lo, hi }) do
				expectEqual(Cash.depthFactor(IMP, meters), 2 ^ band, "factor at " .. meters)
				expectEqual(Cash.rate(IMP, "Standard", "Natural", 0, 100, meters), BigCash.mulSmall(base, 2 ^ band), "rate at " .. meters)
			end
		end
		expectEqual(Cash.rate(IMP, "Standard", "Natural", 0, 100, 149999), base, "149,999 m: still x1")
		expectEqual(Cash.rate(IMP, "Standard", "Natural", 0, 100, 150000), BigCash.mulSmall(base, 2), "150,000 m: x2")
		expectEqual(Cash.rate(WYRM, "Standard", "Natural", 0, 100, 499999), BigCash.mulSmall(Cash.rate(WYRM), 128), "499,999 m: x128")
		expectEqual(Cash.rate(IMP, "Standard", "Natural", 0, 100, nil), base, "an unknown landing is neutral")
		expect(Cash.rate(IMP, "Standard", "Natural", 0, 100, 500000) == nil and not Cash.validMeters(IMP, 500000), "500,000 m is no Void landing")
		expect(not Cash.validMeters(IMP, 99999) and not Cash.validMeters(IMP, 150000.5) and not Cash.validMeters(IMP, -1) and not Cash.validMeters(IMP, "150000"), "nor are these")
		expect(Cash.validMeters(BUNNY, 500000) and Cash.depthFactor(BUNNY, 500000) == 1 and Cash.depthFactor(BUNNY, 3200000) == 1, "500,000 m starts the Cosmic pool: its own base, no depth factor")
		expectEqual(Cash.rate(BUNNY, "Standard", "Natural", 0, 100, 500000), zeros("5", 35), "$500Dc")
		expect(Cash.depthFactor(KOI, 49) == 1 and Cash.depthFactor(ORCA, 99999) == 1, "no other biome has a depth factor")
		-- the landing a catch is stamped with: min(the depth used, 2 x the Strength it started with), in its biome
		expectEqual(Cash.catchMeters(IMP, 75000, 149999), 149999, "a 149,999 m dive of a 75,000 Strength player")
		expectEqual(Cash.catchMeters(IMP, 75000, 150000), 150000, "150,000 m")
		expectEqual(Cash.catchMeters(IMP, 74999, 150000), 149998, "never deeper than 2 x Strength")
		expectEqual(Cash.catchMeters(IMP, 250000, 499999), 499999, "499,999 m")
		expectEqual(Cash.catchMeters(IMP, 250000, 500000), nil, "500,000 m is not in the Void: no landing for a Void creature")
		expectEqual(Cash.catchMeters(BUNNY, 250000, 500000), 500000, "but it is the Cosmic Ocean's first metre")
		expectEqual(Cash.catchMeters(KOI, 2, 10), 4, "the 10 m minimum dive of a weak player is stamped as 2 x Strength")
		expectEqual(Cash.catchMeters(KOI, 0, 10), 0, "Strength 0: 0 m")
		expectEqual(Cash.catchMeters(KOI, 75000, 150000), nil, "a Studio species override from another biome: unknown")
		expect(Cash.catchMeters(IMP, 75000, nil) == nil and Cash.catchMeters(IMP, -1, 100000) == nil and Cash.catchMeters("mini_the_last_whale", 9, 10) == nil, "nonsense is unknown")
		-- stampNew validates the pair like the kit
		rejects("a Koi at 50 m", Cash.stampNew, KOI, 1, "Standard", "Natural", 50, 1, "Common")
		rejects("a Bunnyfin at 499,999 m", Cash.stampNew, BUNNY, 1, "Standard", "Natural", 499999, 1, "Common")
		rejects("no ticket", Cash.stampNew, KOI, 1, "Standard", "Natural", 0, nil, "Common")
		rejects("a Mini Buddy", Cash.stampNew, "mini_the_last_whale", 1, "Standard", "Natural", 0, 1, "Common")
		rejects("no rarity", Cash.stampNew, KOI, 1, "Standard", "Natural", 0, 1, nil)
		rejects("an unknown rarity", Cash.stampNew, KOI, 1, "Standard", "Natural", 0, 1, "Mythic")
		expectEqual(Cash.stampNew(KOI, 1, "Standard", "Natural", 0, 1, "Secret").tierName, "Secret", "a Koi can be a Secret")
		-- a stored fish never changes after a deeper or a shallower later landing
		local profile = Profile.new(0)
		expect(Profile.setStrength(profile, 75000), "75,000 Strength")
		local stamped = Cash.stampNew(IMP, 1, "Standard", "Natural", Cash.catchMeters(IMP, 75000, 150000), 10000, "Common")
		local pct, meters = stamped.yieldPct, stamped.catchMeters
		expect(pct == 400 and meters == 150000 and stamped.depthVersion == 2 and stamped.stage == 11, "stamped at 150,000 m with ticket 10,000")
		stamped.uid = 1
		expect(Profile.dock(profile, 0, 1, IMP, stamped), "dock")
		local rate = BigCash.mulSmall(base, 8)
		expectEqual(Profile.slotRate(profile, 1), rate, "x4 yield x2 band")
		for _, strength in ipairs({ 249999, 250000, 1600000, 50000, 0 }) do
			expect(Profile.setStrength(profile, strength), "Strength " .. strength)
			Profile.recordLanding(profile, 2 * strength)
			expect(Profile.slotRate(profile, 1) == rate and profile.slots[1].catchMeters == 150000 and Profile.snapshot(profile, 0).slots[1].rate == rate, "unchanged at Strength " .. strength)
		end
		expectEqual(profile.bestLanded, 3200000, "the depth record moved; the fish did not")
	end)

	test("kit section 5: 250,000 Strength reaches 500,000 m with any saved bar and $0", function()
		for barId = 1, 15 do
			local profile = Profile.new(0)
			expect(Profile.setStation(profile, barId), "own bar " .. barId)
			expect(Profile.setStrength(profile, 250000), "250,000 Strength")
			expectEqual(profile.coins, "0", "$0")
			local reach, raw = Profile.reach(profile)
			expect(reach == 500000 and raw == 500000, "500,000 m with bar " .. barId)
			expectEqual(Profile.unlocked(profile), 12, "Cosmic Ocean with bar " .. barId)
			local zone, meters = Profile.catchDepth(profile)
			expect(zone == 12 and meters == 500000, "the next catch lands at 500,000 m in the Cosmic Ocean")
			expect(Profile.setStrength(profile, 249999), "one Strength less")
			zone, meters = Profile.catchDepth(profile)
			expect(zone == 11 and meters == 499998 and Profile.specimenInfo(profile).depthFactor == 128, "499,998 m: the Void's last band, x128")
		end
	end)

	test("decision 6: a schema 4 save migrates once: every fish and the pending catch get yieldPct 100 without a roll, no landing is invented, wallet / rank / paid / bar / level / XP / bag / passes stay exactly, the version 4 save is kept, and no interval is paid at the new rates retroactively", function()
		local old = Profile.new(0)
		old.schema = 4
		old.coins, old.milli, old.strength, old.bestLanded, old.catches = "123456789012345678901234567890", 250, 60000, 123456, 9
		old.cosmicStage = 2
		old.paid = { cosmic = { s1 = zeros("5", 37), s2 = zeros("2", 39) }, aurora = "500" } -- what was paid at the OLD prices
		old.aurora = true
		old.gym = { schema = 1, barId = 7, level = 12, xp = 345 }
		old.passes = { strong = false, rich = true, sweep = false, space = true }
		old.bait = { stock = { bread_bite = 3, voidberry = 2 }, equipped = "bread_bite", feast = false, purchaseSerial = 4, slamSerial = 2,
			lastPurchase = { serial = 4, id = "bread_bite", units = 5, cost = "50", equipped = true, stock = 5 } }
		old.slots = { { uid = 1, speciesId = KOI, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural" },
			{ uid = 2, speciesId = TITAN, name = "x", tier = 6, pinned = true, size = "Giant", mutation = "Gilded", paid = true },
			{ uid = 3, speciesId = WYRM, name = "x", tier = 6, pinned = false, size = "Standard", mutation = "Natural" }, false, false, false, false, false, false, false, false }
		old.pendingCatch = { speciesId = PUFF, serial = 3, boosted = true, paid = true, size = "Large", mutation = "Natural", uid = 4 }
		old.nextUid = 5
		old.lastAccrue = 5000 -- the session clock of the server that saved it
		old.log = { [KOI] = 5, [TITAN] = 1, [WYRM] = 1, [PUFF] = 2 }
		old = JSON.decode(JSON.encode(old))
		local before = JSON.encode(old)

		-- the migration itself
		local m = Profile.migrate(JSON.decode(before))
		expectEqual(m.schema, 6, "schema 6")
		for i = 1, 3 do
			expect(m.slots[i].yieldPct == 100 and m.slots[i].catchMeters == nil, "slot " .. i .. ": 100 %, no landing")
			expect(m.slots[i].tierName == T.tierNames[old.slots[i].tier] and m.slots[i].tier == old.slots[i].tier and m.slots[i].depthVersion == nil, "slot " .. i .. ": (phase 17) its legacy rarity as a label, no version, never rerolled")
			expect(m.slots[i].size == old.slots[i].size and m.slots[i].mutation == old.slots[i].mutation and m.slots[i].speciesId == old.slots[i].speciesId, "slot " .. i .. ": the creature is what it was")
		end
		expect(m.pendingCatch.yieldPct == 100 and m.pendingCatch.catchMeters == nil and m.pendingCatch.size == "Large", "the pending catch too")
		for _, key in ipairs({ "coins", "milli", "strength", "bestLanded", "cosmicStage", "aurora", "catches", "nextUid" }) do
			expectEqual(m[key], old[key], key .. " exactly as saved")
		end
		for _, key in ipairs({ "paid", "gym", "passes", "log" }) do
			expect(same(m[key], old[key]), key .. " exactly as saved")
		end
		-- (phase 17) the bag becomes permanent ownership by the kit's rule: what was ever bought is owned for good
		expect(m.bait.version == 2 and m.bait.stock == nil and m.bait.purchaseSerial == nil, "the bag: version 2, no stock, no offer counter")
		expect(m.bait.owned.bread_bite == true and m.bait.owned.voidberry == true and m.bait.equipped == "bread_bite" and m.bait.feast == false and m.bait.slamSerial == 2, "owned, the selection, the Feast preference and the slam serial")
		expect(m.bait.lastPurchase.serial == 4 and m.bait.lastPurchase.id == "bread_bite" and m.bait.lastPurchase.cost == "50" and m.bait.lastPurchase.permanent == true, "the last purchase keeps its serial and its price")
		local once = JSON.decode(JSON.encode(m))
		m.schema = 4 -- (even if the mark were lost)
		m.slots[2].yieldPct = 250
		Profile.migrate(m)
		expect(m.slots[2].yieldPct == 250 and m.slots[1].yieldPct == 100, "a second run rolls nothing and overwrites nothing")
		m.slots[2].yieldPct = 100
		expect(same(JSON.decode(JSON.encode(m)), once), "idempotent")
		expectEqual(type(Profile.migrations[4]), "function", "the Store's hook from version 4")

		-- restore: a valid profile; the session clock restarts, so the time away earns nothing
		local p = Profile.restore(JSON.decode(before), 777)
		expect(p.schema == 6 and p.coins == old.coins and p.milli == 250 and p.cosmicStage == 2, "wallet and rank")
		expect(p.gym.barId == 7 and p.gym.level == 12 and p.gym.xp == 345, "bar, level and raw in-level XP")
		expect(p.paid.cosmic.s1 == zeros("5", 37) and p.paid.cosmic.s2 == zeros("2", 39) and p.paid.aurora == "500", "the spend history keeps the old prices: no refund, no second charge")
		expect(p.bait.owned.bread_bite == true and p.bait.owned.voidberry == true and p.bait.stock == nil and p.bait.equipped == "bread_bite" and p.bait.lastPurchase.cost == "50", "the bag and its last purchase")
		expect(p.slots[1].tierName == "Common" and p.slots[2].tierName == "Secret" and p.slots[3].tierName == "Secret" and p.pendingCatch.tierName == "Rare", "every old copy shows the rarity its species had")
		expect(p.passes.rich == true and p.passes.space == true and #p.slots == 11, "passes and slots")
		expect(p.slots[2].pinned == true and p.slots[2].paid == true and p.slots[2].size == "Giant" and p.slots[2].yieldPct == 100, "the Titan")
		expect(p.pendingCatch.yieldPct == 100 and p.pendingCatch.catchMeters == nil and p.pendingCatch.serial == 3, "the pending catch")
		expectEqual(p.lastAccrue, 777, "the session clock restarts at the load")
		local coins, milli = Profile.walletAt(p, 777)
		expect(coins == old.coins and milli == 250, "no income for the interval before the load, at any rate")
		Profile.accrue(p, 777)
		expect(p.coins == old.coins and p.milli == 250, "and settling changes nothing")
		-- from now on: the kit's rates. Koi $1 + Giant Gilded Titan 125 x 2.5 x 2 = $625 + Wyrm $675No (no landing: x1), x2 with rich
		local rate = BigCash.mulSmall(BigCash.add(zeros("675", 30), "626"), 2)
		expectEqual(Profile.totalRate(p), rate, "the new tank rate")
		Profile.accrue(p, 778)
		expectEqual(p.coins, BigCash.add(old.coins, rate), "one second later: one second of the new rate")
		expectEqual(p.milli, 250, "the remainder is kept")

		-- through the Store: loaded as version 4, saved as version 5, the untouched save travels along
		local backend = Store.memoryBackend(JSON)
		backend.docs.u_9 = JSON.decode(JSON.encode({ version = 4, rev = 5, savedAt = 0, data = JSON.decode(before) }))
		local store = testStore({ backend = backend })
		local loaded, mode = store.load(9)
		expect(mode == "datastore" and loaded.schema == 6 and loaded.coins == old.coins and loaded.slots[3].yieldPct == 100, "loaded and migrated")
		expectEqual(backend.docs.u_9.version, 4, "loading writes only the lock")
		expectEqual(store.release(9), true, "leave")
		local doc = backend.docs.u_9
		expect(doc.version == 6 and doc.data.schema == 6 and doc.data.coins == old.coins, "saved as version 6, the wallet untouched")
		expect(doc.data.slots[1].yieldPct == 100 and doc.data.slots[3].catchMeters == nil, "with the neutral roll and no invented landing")
		expect(doc.backup.version == 4 and doc.backup.data.slots[1].yieldPct == nil and doc.backup.data.coins == old.coins and doc.backup.data.schema == 4, "backup: the untouched version 4 save")
		expectEqual(Store.VERSION, 6, "Store.VERSION")
		expectEqual(Profile.SCHEMA, 6, "Profile.SCHEMA")
	end)

	test("decision 6: a malformed specimen record fails validation and is reported; the stored save is left untouched, never silently repaired", function()
		local function saveWith(change)
			local data = Profile.new(0)
			data.coins = "777"
			data.slots[1] = { uid = 1, speciesId = KOI, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 400, catchMeters = 0 }
			data.slots[2] = { uid = 2, speciesId = IMP, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 115, catchMeters = 150000 }
			data.nextUid = 3
			change(data)
			return JSON.decode(JSON.encode(data))
		end
		-- a good save loads: the rolls and landings exactly as saved
		local good = Profile.restore(saveWith(function() end), 0)
		expect(good.slots[1].yieldPct == 400 and good.slots[1].catchMeters == 0 and good.slots[2].yieldPct == 115 and good.slots[2].catchMeters == 150000, "a good save keeps its records")
		expectEqual(Profile.slotRate(good, 2), BigCash.mulSmall(Cash.rate(IMP, "Standard", "Natural", 0, 115), 2), "and its band")
		local bad = {
			{ "an unknown yield", function(d) d.slots[1].yieldPct = 123 end },
			{ "a yield that is text", function(d) d.slots[1].yieldPct = "400" end },
			{ "a Koi landed at 60 m", function(d) d.slots[1].catchMeters = 60 end },
			{ "a Void fish landed at 99,999 m", function(d) d.slots[2].catchMeters = 99999 end },
			{ "a Void fish landed at 500,000 m", function(d) d.slots[2].catchMeters = 500000 end },
			{ "a fraction of a metre", function(d) d.slots[2].catchMeters = 150000.5 end },
			{ "a pending catch with an unknown yield", function(d) d.pendingCatch = { speciesId = PUFF, size = "Standard", mutation = "Natural", uid = 3, yieldPct = 999 } end },
		}
		for _, row in ipairs(bad) do
			local ok, err = pcall(Profile.restore, saveWith(row[2]), 0)
			expect(not ok and string.find(tostring(err), "saved specimen is malformed", 1, true) ~= nil, row[1] .. ": Profile.restore says so (" .. tostring(err) .. ")")
			local backend = Store.memoryBackend(JSON)
			backend.docs.u_7 = JSON.decode(JSON.encode({ version = 5, rev = 3, savedAt = 0, data = saveWith(row[2]) }))
			local stored = JSON.decode(JSON.encode(backend.docs.u_7.data))
			local store, _, warnings = testStore({ backend = backend })
			local profile, mode, reason = store.load(7)
			expect(mode == "session" and reason == "Unreadable", row[1] .. ": the Store does not adopt it")
			expect(#warnings >= 1 and string.find(warnings[1], "could not be read", 1, true) ~= nil and string.find(warnings[1], "malformed", 1, true) ~= nil, row[1] .. ": reported")
			expectEqual(profile.coins, "0", row[1] .. ": the visit runs on a new session profile")
			store.release(7)
			expect(same(backend.docs.u_7.data, stored) and backend.docs.u_7.version == 5, row[1] .. ": the stored save is exactly what it was")
		end
		-- the same rule when an old save is migrated: a broken landing is not papered over
		local ok = pcall(Profile.restore, saveWith(function(d)
			d.schema = 4
			d.slots[1].yieldPct = nil
			d.slots[1].catchMeters = 60
		end), 0)
		expectEqual(ok, false, "a schema 4 record with a landing outside its biome")
	end)

	test("decision 7: the specimen disclosure (sizes, mutations, yields, Void bands, depth factor, Cosmic multiplier) rides on the snapshot; Profile.specimenInfo = Income.disclosure", function()
		local profile = Profile.new(0)
		local info = Profile.snapshot(profile, 0).specimen
		expect(type(info) == "table" and info.totalPerRoll == 10000 and info.rounding == "halfUpOnce" and info.cosmicOnlyIn == 12, "the snapshot carries it")
		for _, key in ipairs({ "sizes", "mutations", "yields" }) do
			local sum = 0
			for _, row in ipairs(info[key]) do
				sum += row.weight
			end
			expectEqual(sum, 10000, key .. " sum to 10,000")
		end
		expect(#info.yields == 9 and info.yields[1].pct == 100 and info.yields[9].pct == 400 and info.yields[9].weight == 200, "the nine yields")
		expect(#info.voidBands == 0 and info.depthFactor == 1 and info.targetMeters == 0 and info.cosmicMultiplier == 1, "Shallows at Strength 0: no bands, x1, 0 m")
		expect(Profile.setStrength(profile, 75000), "75,000 Strength")
		info = Profile.specimenInfo(profile)
		expect(#info.voidBands == 8 and info.depthFactor == 2 and info.targetMeters == 150000, "the Void at 150,000 m: x2")
		for band = 0, 7 do
			local row = info.voidBands[band + 1]
			expect(row.minMeters == 100000 + 50000 * band and row.maxMeters == 149999 + 50000 * band and row.multiplier == 2 ^ band, "band " .. band)
		end
		expect(Profile.setZone(profile, 10), "fish Atlantis instead")
		info = Profile.specimenInfo(profile)
		expect(#info.voidBands == 0 and info.depthFactor == 1 and info.targetMeters ~= nil and info.targetMeters < 100000, "an earlier zone: its own landing, no factor")
		expect(Profile.setZone(profile, nil) and Profile.setStrength(profile, 1600000) and Profile.setCosmic(profile, 0, 3), "Cosmic Ocean, rank 3")
		info = Profile.specimenInfo(profile)
		expect(info.cosmicMultiplier == 1000 and info.depthFactor == 1 and info.targetMeters == 3200000 and #info.voidBands == 0, "x1000, no depth factor at 3,200,000 m")
		expect(same(Profile.snapshot(profile, 0).specimen, info), "the snapshot's copy")
	end)

	test("a 100x slam is stamped once, inside its transaction, from the ticket saved on the attempt: a replay returns the saved catch, an attempt without a ticket commits nothing", function()
		local world = kitWorld()
		expectEqual(world.receipt(5, "p1"), Enum.ProductPurchaseDecision.PurchaseGranted, "three charges")
		expect(Profile.setStrength(world.profile, 75000), "75,000 Strength: the Void at 150,000 m")
		world.U = 0.01 -- (phase 29) the first tickets of a paid slam are Epic: it never rolls below Epic
		world.yieldTicket = 10000
		local serial = Profile.nextSerial(world.profile)
		world.approve(serial)
		local last = world.shop:CommitSlam(world.player, serial)
		expect(last ~= nil and last.tier == "Epic", "committed an Epic: " .. tostring(last and last.id) .. " " .. tostring(last and last.tier))
		local ID, TIER = last.id, last.tier
		local pending = world.profile.pendingCatch
		expect(pending.serial == serial and pending.yieldPct == 400 and pending.catchMeters == 150000 and pending.size == "Standard", "the pending catch carries its roll and its landing")
		expectEqual(Profile.specimenRate(world.profile, pending), BigCash.mulSmall(Cash.baseFor(ID, TIER), 8), "x4 x2")
		expectEqual(world.charges(), 2, "one charge")
		local stored = world.backend.docs.u_41.data.pendingCatch
		expect(stored.yieldPct == 400 and stored.catchMeters == 150000, "saved in the same write as the charge")
		-- a replay with another ticket on the session: the saved catch, nothing new
		world.yieldTicket, world.U = 1, 0.999999 -- (a replay would roll a 100 % Secret if it rolled at all)
		local again = world.shop:CommitSlam(world.player, serial)
		expect(again ~= nil and again.serial == serial and world.charges() == 2 and world.profile.pendingCatch.yieldPct == 400 and world.profile.pendingCatch.tierName == TIER, "the replay rolls nothing")
		world.U = 0.01
		expectEqual(world.profile.catches, 1, "one catch")
		world.settle()
		expect(world.profile.slots[1].yieldPct == 400 and world.profile.slots[1].catchMeters == 150000 and world.profile.slots[1].paid == true, "docked as the same record")
		-- (phase 17) an attempt the resolve path cannot vouch for (a seed that is no seed) is not committed
		local next = Profile.nextSerial(world.profile)
		world.session.state = "Charging"
		world.session.boost = { serial = next, committing = true, rollSeed = 0 }
		expect(world.shop:CommitSlam(world.player, next) == nil and world.charges() == 2 and world.profile.pendingCatch == nil and world.profile.catches == 1, "a bad seed: no catch, no charge spent")
		-- a later slam at another depth does not touch the docked fish
		expect(Profile.setStrength(world.profile, 249999), "deeper")
		world.yieldTicket = 1
		world.approve(next)
		expect(world.shop:CommitSlam(world.player, next) ~= nil, "the slam at 499,998 m")
		expect(world.profile.pendingCatch.catchMeters == 499998 and world.profile.pendingCatch.yieldPct == 100, "its own landing and roll")
		expectEqual(Profile.slotRate(world.profile, 1), BigCash.mulSmall(Cash.baseFor(ID, TIER), 8), "the first fish is what it was")
	end)

	test("reconcile: a paid catch whose answer was lost is folded in with the roll and the landing saved with it, once", function()
		local base = Profile.new(0)
		local stored = Store.copy(base)
		stored.bait.lastSlam = { serial = 1, stage = 1, id = KOI, feast = true, depth = 10, uid = 1, size = "Large", mutation = "Gilded", yieldPct = 300, catchMeters = 0 }
		stored.bait.slamSerial = 1
		stored.pendingCatch = { speciesId = KOI, baitSerial = 1, boosted = false, paid = true, size = "Large", mutation = "Gilded", uid = 1, yieldPct = 300, catchMeters = 0 }
		Profile.reconcile(base, stored)
		local pending = base.pendingCatch
		expect(pending and pending.baitSerial == 1 and pending.yieldPct == 300 and pending.catchMeters == 0 and pending.size == "Large" and pending.mutation == "Gilded", "the baited catch as BaitService committed it")
		expectEqual(Profile.specimenRate(base, pending), "9", "1 x 1.5 x 2 x 3")
		Profile.reconcile(base, stored)
		expectEqual(base.catches, 1, "never twice")
		-- the store no longer holds that pending catch: the slam record itself still knows the specimen
		local other = Profile.new(0)
		stored.pendingCatch = nil
		Profile.reconcile(other, stored)
		expect(other.pendingCatch.yieldPct == 300 and other.pendingCatch.size == "Large", "from lastSlam")
		-- a 100x slam
		local boosted = Profile.new(0)
		local held = Store.copy(boosted)
		held.LuckyShop.last = { serial = 4, stage = 1, id = TITAN, chargesAfter = 0 }
		held.pendingCatch = { speciesId = TITAN, serial = 4, boosted = true, paid = true, size = "Standard", mutation = "Natural", uid = 1, yieldPct = 175, catchMeters = 8 }
		Profile.reconcile(boosted, held)
		expect(boosted.pendingCatch.serial == 4 and boosted.pendingCatch.yieldPct == 175 and boosted.pendingCatch.catchMeters == 8, "the boosted catch with its saved roll")
		expectEqual(Profile.specimenRate(boosted, boosted.pendingCatch), "219", "125 x 1.75 = 218.75 rounds up")
		Profile.settlePending(boosted, 0)
		expect(boosted.slots[1].yieldPct == 175 and boosted.slots[1].catchMeters == 8 and Profile.slotRate(boosted, 1) == "219", "settled into the tank as the same record")
	end)
end
