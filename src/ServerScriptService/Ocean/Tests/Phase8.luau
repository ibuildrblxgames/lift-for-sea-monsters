--!nonstrict
-- LIFT THE OCEAN! / self-tests, part three (phase 8, the owner's Gym-Fix brief): the manual gym and
-- the free depth, through the real modules (the kit's Strength / GymSession on Profile.gymView, the
-- real Profile, the real Store on an in-memory backend). The brief's acceptance checks 1 to 4, the
-- kit's own checks (Tests/Check.luau) ported to the game's profile, and the migration cases.
-- A child of the Tests module, like Phase7: Tests.run() requires it and calls the function below
-- with its `test` and helpers, so these tests count in the same "[OceanTests] N passed, M failed".
-- (The same rules through the remotes, the kit's GymServer and LiftService's adapter: the
-- integration cases of the working tools, ServerStorage.Server4Staging.ZCases.)
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, CatchMath, Cash, BigCash = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.BigCash
	local Profile, Store = ctx.Profile, ctx.Store
	local ZONES, KOI = ctx.ZONES, ctx.KOI
	local profileWith, testStore, JSON, ten = ctx.profileWith, ctx.testStore, ctx.JSON, ctx.ten
	local Strength, BARS, GymSession, gymOn, train = ctx.Strength, ctx.BARS, ctx.GymSession, ctx.gymOn, ctx.train

	local function zeros(lead, count)
		return lead .. string.rep("0", count)
	end

	-- the Ocean-Economy kit's Data/Bars.csv (phase 12): id, name, exact cash price (text), Strength
	-- per kit rep, XP per kit rep, label
	local PRICES = {
		{ 1, "Driftwood Dock", "0", 1, 10, "0" },
		{ 2, "Coral Cove", "250", 2, 14, "250" },
		{ 3, "Volt Eel", "80000", 3, 20, "80K" },
		{ 4, "Jade Serpent", "40000000", 4, 28, "40M" },
		{ 5, "Suncrest", zeros("14", 9), 5, 40, "14B" },
		{ 6, "Frostfang", zeros("18", 12), 7, 58, "18T" },
		{ 7, "Kraken Grip", zeros("12", 15), 10, 85, "12Qa" },
		{ 8, "Caldera Gate", zeros("12", 18), 15, 125, "12Qi" },
		{ 9, "Trident Temple", zeros("15", 22), 23, 190, "150Sx" },
		{ 10, "Moonveil", zeros("72", 25), 35, 290, "720Sp" },
		{ 11, "Stormwing", zeros("18", 30), 58, 450, "18No" },
		{ 12, "Abyssal Maw", zeros("75", 34), 106, 700, "750Dc" },
		{ 13, "Angel\226\128\153s Ascent", zeros("525", 34), 185, 1100, "5.25Ud" },
		{ 14, "Starforged", zeros("6", 37), 335, 1750, "60Ud" },
		{ 15, "Prism Sovereign", zeros("5", 41), 640, 2800, "500Dd" },
		-- (phase 30) the Frontier-Gym kit's five Beyond Cosmic bars (Balance/Bar-catalog.csv)
		{ 16, "Lantern Orchard", zeros("2", 42), 1000, 4300, "2Td" },
		{ 17, "Thunder Hive", zeros("2", 46), 1450, 6100, "20Qad" },
		{ 18, "Jade Carousel", zeros("2", 50), 2050, 8500, "200Qid" },
		{ 19, "Aurora Clockwork", zeros("2", 54), 2750, 11300, "2Spd" },
		{ 20, "Worldheart Bloom", zeros("2", 58), 3600, 14600, "20Ocd" },
	}

	-- every XP point a gym has ever earned: the levels below plus the XP inside the level
	local function totalXp(gym)
		local sum = gym.xp
		for level = 1, gym.level - 1 do
			sum = sum + Strength.needed(level)
		end
		return sum
	end
	-- Data/Depths.csv: biome, depth in metres, minimum Strength
	local DEPTHS = {
		{ "Shallows", 0, 0 }, { "Coral Kingdom", 50, 25 }, { "Kelp Forest", 200, 100 }, { "Twilight Zone", 500, 250 },
		{ "Midnight Zone", 1000, 500 }, { "Sunken City", 2500, 1250 }, { "The Abyss", 5000, 2500 },
		{ "Volcanic Trench", 10000, 5000 }, { "Ancient Ocean", 25000, 12500 }, { "Atlantis", 50000, 25000 },
		{ "The Void", 100000, 50000 }, { "Cosmic Ocean", 500000, 250000 },
	}

	-- a phase 7 (schema 2) save exactly as the data store hands it back: no gym yet
	local function phase7Save(fields)
		local data = Profile.new(0)
		data.schema = 2
		data.gym = nil
		data.chainIndex = 1
		data.paid = { chain = {}, cosmic = {} }
		for key, value in pairs(fields or {}) do
			data[key] = value
		end
		return JSON.decode(JSON.encode(data))
	end

	test("gym kit: one Strength and one Income module; the 15 bars are the Ocean-Economy kit's Data/Bars.csv to the digit; the level curve is the kit's; no automatic tier, no chain price", function()
		expectEqual(Cash.Strength, Strength, "the adapter serves the one Strength module")
		expectEqual(Strength.level, nil, "no Strength.level")
		expectEqual(Strength.levels, nil, "no Strength.levels")
		expectEqual(Strength.rep, nil, "no Strength.rep")
		expectEqual(Strength.repsToNext, nil, "no Strength.repsToNext")
		expectEqual(Cash.Income.chain, nil, "no Income.chain")
		expectEqual(Strength.repSeconds, 0.6, "a rep takes 0.6 s (phase 10b: was 1.5 s)")
		expectEqual(#BARS, #PRICES, "20 bars (phase 30)")
		for i, row in ipairs(PRICES) do
			local bar = Strength.bar(i)
			expectEqual(bar, BARS[i], "Strength.bar " .. i)
			expectEqual(bar.id, row[1], "id " .. i)
			expectEqual(bar.name, row[2], "name " .. i)
			expectEqual(bar.price, row[3], "exact price " .. i)
			expect(BigCash.valid(bar.price), "a canonical digit string " .. i)
			expectEqual(bar.strength, row[4], "Strength per rep " .. i)
			expectEqual(bar.xp, row[5], "XP per rep " .. i)
			expectEqual(BigCash.short(bar.price), row[6], "price label " .. i)
			expectEqual(2 * bar.strength, Strength.reach(bar.strength), "extra reach per rep " .. i)
			local ds, dx = Strength.gain(i, 1)
			expectEqual(ds, row[4], "gain x1: Strength " .. i)
			expectEqual(dx, row[5], "gain x1: XP " .. i)
			ds, dx = Strength.gain(i, 2)
			expectEqual(ds, 2 * row[4], "gain x2: Strength " .. i)
			expectEqual(dx, 2 * row[5], "gain x2: XP " .. i)
			expectEqual(Profile.stationAt(i).price, row[3], "the game's catalogue price " .. i)
		end
		expect(not pcall(Strength.bar, 0), "no bar 0")
		expect(not pcall(Strength.bar, 21), "no bar 21")
		expect(not pcall(Strength.gain, 1, 3), "no 3x workout")
		-- the level formula (phase 12): 120 + 80 x (level - 1) + 4 x max(0, level - 7)^2, with no last level
		expectEqual(Strength.needed(1), 120, "level 1 needs 120")
		expectEqual(Strength.needed(2), 200, "level 2 needs 200")
		expectEqual(Strength.needed(7), 600, "level 7 needs 600: the first seven levels are the old ones")
		expectEqual(Strength.needed(8), 684, "level 8 needs 684")
		expectEqual(Strength.needed(15), 1496, "level 15 needs 1,496")
		expectEqual(Strength.needed(16), 1644, "level 16 needs 1,644: levels go on past the 15 designs")
		expectEqual(Strength.needed(1000000), 120 + 80 * 999999 + 4 * 999993 * 999993, "level 1,000,000 exists")
		for level = 1, 400 do
			expect(Strength.needed(level) >= 120 + 80 * (level - 1), "never below the old threshold at level " .. level)
		end
		expect(not pcall(Strength.needed, 0), "no level 0")
		-- the kit's own first check (Tests/Check.luau): 12 biomes, boundaries, short landings
		for i, depth in ipairs({ 0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000 }) do
			expectEqual(Strength.depths[i], depth, "kit depth " .. i)
			expectEqual(Cash.Income.reach[i], depth, "kit income reach " .. i)
			for old = 0, 15 do
				local view = Strength.view(depth / 2, old, 3)
				expect(view.depth == depth and view.biome == i and view.applied == 3, "view with an old chain " .. old .. " at biome " .. i)
				if depth > 0 then
					expectEqual(Strength.view(depth / 2 - 1, old).biome, i - 1, "one Strength short, old chain " .. old .. ", biome " .. i)
					expectEqual(Strength.landing(depth / 2, depth - 1).biome, i - 1, "a short landing, biome " .. i)
				end
			end
		end
		expectEqual(Strength.landing(250000, 500000).biome, 12, "a full landing at 500,000 m")
		expectEqual(Strength.reach(123456789), 246913578, "reach far past the last biome")
		expectEqual(Strength.view(123456789, 1).biome, 22, "(phase 28) the last biome (The Worldheart) goes on")
		expectEqual(Strength.landing(1000000, 1999999).biome, 13, "(phase 28) 1,000,000 Strength landing at 1,999,999 m: Lanternwake")
		expectEqual(Strength.landing(1000000, 2000000).biome, 14, "(phase 28) ... at 2,000,000 m: Glass Orchard")
		expect(not pcall(Strength.landing, 1, 3), "a landing deeper than the reach is refused")
		expect(not pcall(Strength.reach, -1), "a negative Strength is refused")
		expectEqual(Strength.slam(24).tier, 1, "slam tier at 24")
		expectEqual(Strength.slam(25).tier, 2, "slam tier at 25")
		expectEqual(Strength.slam(1600000).tier, 15, "slam tier at 1,600,000")
	end)

	test("acceptance 1: $0, the free bar, no upgrades: 50 reps (30 s = 20 kit reps) = level 2, 80 / 200 XP, 20 Strength, 40 m; the 63rd rep reaches 50 m; 480 reps = level 7 on Driftwood Dock; 2,755 reps (1,102 kit reps) = level 16 and training continues", function()
		local profile = profileWith({ KOI })
		expectEqual(profile.coins, "0", "$0")
		local gym = gymOn(profile)
		local first = gym:step(0, "Start", nil, true, 1)
		expect(first.active and first.level == 1 and not first.affordable, "holding at level 1, nothing affordable")
		for i = 1, 100 do
			gym:step(i / 200, "Start", nil, true, 1) -- a hundred more Start inputs (in the first 0.5 s) change nothing
		end
		expectEqual(gym:step(0.599, "Tick", nil, true, 1), nil, "nothing before 0.6 s")
		for i = 1, 2755 do
			local state, event = gym:step(i * 1.5, "Tick", nil, true, 1)
			local want = math.floor(i * 2 / 5) -- 2 fifths of a Strength a rep, exact
			expect(event == "Rep" and state.strength == want and state.barId == 1 and state.reach == 2 * want, "rep " .. i)
			expect(state.rep.xp == 4 and state.rep.strength == want - math.floor((i - 1) * 2 / 5), "what rep " .. i .. " gave")
			expectEqual(gym:step(i * 1.5, "Tick", nil, true, 1), nil, "no second rep in the same instant " .. i)
			if i == 50 then
				expect(state.level == 2 and state.xp == 80 and state.needed == 200 and state.reach == 40, "50 reps: level 2, 80 / 200 XP, 40 m")
				local snap = Profile.snapshot(profile, 0)
				expectEqual(snap.strength, 20, "snapshot: 20 Strength")
				expectEqual(snap.depth, 40, "snapshot: 40 m")
				expectEqual(snap.gym.level, 2, "snapshot: level 2")
				expectEqual(snap.gym.xp, 80, "snapshot: 80 XP")
				expectEqual(snap.gym.needed, 200, "snapshot: of 200")
				expectEqual(snap.gym.barName, "Driftwood Dock", "snapshot: Driftwood Dock")
				expectEqual((Profile.fishing(profile)), 1, "still fishing the Shallows")
			elseif i == 62 then
				expectEqual(Profile.unlocked(profile), 1, "62 reps: 48 m, the Shallows")
			elseif i == 63 then
				expectEqual(state.reach, 50, "the 63rd rep: 50 m")
				expectEqual((Profile.reach(profile)), 50, "the landing depth is 50 m")
				expectEqual(Profile.unlocked(profile), 2, "the Coral Kingdom, with no purchase")
				local zone, depth = Profile.fishing(profile)
				expect(zone == 2 and depth == 50, "the next lift dives 50 m into zone 2")
				expectEqual(profile.coins, "0", "and $0")
			elseif i == 479 then
				expectEqual(state.level, 6, "479 reps: level 6")
			elseif i == 480 then
				expect(state.level == 7 and state.xp == 0, "480 reps (192 kit reps): level 7 exactly")
				expectEqual(profile.gym.barId, 1, "still Driftwood Dock")
				expectEqual(state.barName, "Driftwood Dock", "by name")
			end
		end
		expect(profile.gym.level == 16 and profile.gym.barId == 1 and profile.gym.xp == 4, "2,755 reps: level 16, the free bar, XP 4 (the kit's own figure for 1,102 reps of 1.5 s)")
		expectEqual(profile.strength, 1102, "1,102 Strength")
		expectEqual(Profile.snapshot(profile, 0).gym.level, 16, "level 16 is visible")
		expectEqual(Profile.snapshot(profile, 0).gym.needed, 1644, "with its own XP meter")
		local more = gym:step(5000, "Tick", nil, true, 1)
		expectEqual(more.xp, 8, "training continues past level 15: the XP meter moves")
		expect(more.strength == 1102 and more.carryS == 2, "and 2 fifths of a Strength are carried")
		expectEqual(profile.coins, "0", "nothing was ever charged")
		gym:step(5001, "Stop", nil, true, 1)
		expectEqual(gym:step(5002, "Tick", nil, true, 1), nil, "released: no rep")
		gym:step(5003, "Start", nil, true, 2)
		expectEqual(gym:step(5005, "Tick", nil, false, 2).active, false, "not at the bar: the hold ends")
		expect(profile.strength == 1102 and profile.gym.xp == 8 and profile.gym.carryS == 2, "and grants nothing")
	end)

	test("acceptance 2: at exactly $250 nothing upgrades by itself; Quote then Cancel spends nothing; Quote then Buy(token) deducts $250 once and equips Coral Cove; only later reps use it (5 reps = +4 Strength, +28 XP); save and rejoin keep it", function()
		local backend = Store.memoryBackend(JSON)
		local a = testStore({ backend = backend, jobId = "job-A" })
		local profile = a.load(31)
		expect(Profile.dock(profile, 0, 1, KOI), "a Koi: $1 per second")
		expect(Profile.setCoins(profile, 0, "250"), "exactly $250")
		local gym = gymOn(profile)
		-- wait, open the menu, train, let the wallet grow: nothing is bought
		local state = gym:step(1, "Sync", nil, true, 1)
		expect(state.affordable and state.barId == 1 and state.nextName == "Coral Cove", "Coral Cove is affordable and not owned")
		gym:step(2, "Start", nil, true, 1)
		for i = 1, 10 do
			Profile.accrue(profile, 2 + 1.5 * i) -- the wallet keeps growing
			local s, event = gym:step(2 + 1.5 * i, "Tick", nil, true, 1)
			expect(event == "Rep" and s.barId == 1 and s.strengthGain == 1 and s.xpGain == 10, "rep " .. i .. " on the free bar")
		end
		expectEqual(profile.coins, "267", "$250 + 17 s of income")
		expectEqual(profile.gym.barId, 1, "still Driftwood Dock with $267")
		for j = 1, 20 do
			state = gym:step(17 + 0.15 * j, "Tick", nil, true, 1) -- (only one in four of these is 0.6 s after the last rep)
		end
		expect(profile.gym.xp == 60 and profile.strength == 6, "15 reps so far: a tick sooner than 0.6 s is no rep")
		for j = 1, 15 do
			state = gym:step(20 + 0.6 * j, "Tick", nil, true, 1)
		end
		expect(state.level == 2 and state.xp == 0 and state.strength == 12, "30 reps (12 kit reps): level 2, 12 Strength")
		expectEqual(profile.gym.barId, 1, "a level-up buys nothing")
		gym:step(30.5, "Stop", nil, true, 1)
		-- Quote, then Cancel
		local quote = gym:step(31, "Quote", nil, true, 1)
		expect(type(quote.quote) == "string" and #quote.quote > 0, "a quote token")
		expect(profile.coins == "267" and profile.gym.barId == 1, "a quote spends nothing")
		gym:step(32, "Cancel", nil, true, 1)
		local late = gym:step(33, "Buy", quote.quote, true, 1)
		expectEqual(late.purchased, false, "a cancelled quote buys nothing")
		expect(profile.coins == "267" and profile.gym.barId == 1, "nothing spent, nothing equipped")
		-- Quote, then Buy with the token
		quote = gym:step(34, "Quote", nil, true, 1)
		local bought, event = gym:step(35, "Buy", quote.quote, true, 1)
		expectEqual(event, "Purchase", "the purchase is committed")
		expectEqual(bought.purchased, true, "purchased")
		expectEqual(profile.coins, "17", "$250 deducted, once")
		expectEqual(profile.gym.barId, 2, "bar 2 equipped")
		expectEqual(bought.barName, "Coral Cove", "Coral Cove")
		expect(profile.strength == 12 and profile.gym.level == 2 and profile.gym.xp == 0, "Strength, level and XP unchanged by the purchase")
		expectEqual(bought.reach, 24, "reach unchanged by the purchase")
		expectEqual(Profile.slamLevel(profile.strength), 1, "slam bar unchanged")
		local again = gym:step(36, "Buy", quote.quote, true, 1)
		expectEqual(again.purchased, false, "the same token again buys nothing")
		expect(profile.coins == "17" and profile.gym.barId == 2, "no second charge, no second bar")
		-- only later reps use Coral Cove: +2 Strength and +14 XP per kit rep = +4 and +28 per 5 reps
		gym:step(37, "Start", nil, true, 1)
		local gotS, gotX = {}, {}
		for j = 1, 5 do
			state = gym:step(37 + j, "Tick", nil, true, 1)
			gotS[j], gotX[j] = state.rep.strength, state.rep.xp
		end
		expectEqual(table.concat(gotS, " "), "0 1 1 1 1", "Strength of the five reps (4 fifths each)")
		expectEqual(table.concat(gotX, " "), "5 6 5 6 6", "XP of the five reps (28 fifths each)")
		expect(state.strength == 16 and state.xp == 28 and state.strengthGain == 2 and state.xpGain == 14, "5 reps on Coral Cove: +4 Strength, +28 XP")
		expect(profile.gym.carryS == 0 and profile.gym.carryX == 0, "and nothing left over")
		-- save, rejoin
		expectEqual(a.release(31), true, "leave")
		expectEqual(backend.docs.u_31.data.gym.barId, 2, "the bar is in the saved document")
		expectEqual(backend.docs.u_31.data.coins, "17", "next to the debited wallet")
		local b = testStore({ backend = backend, jobId = "job-B" })
		local back = b.load(31)
		expect(back ~= profile, "a new table")
		expect(back.gym.barId == 2 and back.gym.level == 2 and back.gym.xp == 28, "bar, level and XP came back")
		expect(back.coins == "17" and back.strength == 16, "wallet and Strength came back")
		expectEqual(Profile.stationInfo(back).name, "Coral Cove", "Coral Cove after the rejoin")
		expectEqual(GymSession.initialize(Profile.gymView(back)), false, "the saved gym is valid and is not re-initialised")
	end)

	test("acceptance 3: an old account (250,000 Strength, the old starter chain, $0) lands at 500,000 m; a rich account with 24 Strength lands at 48 m even after buying better bars; both sides of every threshold of Data/Depths.csv", function()
		-- the old account, exactly as phase 7 saved it
		local old = Profile.restore(phase7Save({ strength = 250000, chainIndex = 1, coins = "0", catches = 3, firstDockDone = true }), 0)
		expectEqual(old.coins, "0", "$0")
		expectEqual(old.chainIndex, 1, "the old starter chain is still on file")
		expectEqual((Profile.reach(old)), 500000, "500,000 m")
		local zone, depth = Profile.fishing(old)
		expect(zone == 12 and depth == 500000, "the next lift dives 500,000 m into Cosmic Ocean")
		local snap = Profile.snapshot(old, 0)
		expect(snap.depth == 500000 and snap.rawDepth == 500000 and snap.fishDepth == 500000, "snapshot metres")
		expectEqual(snap.zone.name, "Cosmic Ocean", "snapshot biome")
		expectEqual(snap.zonesUnlocked, 12, "all twelve biomes")
		expect(Profile.recordLanding(old, depth), "the landing")
		expectEqual(old.bestLanded, 500000, "recorded best landing")
		expectEqual(old.gym.barId, 1, "and the free bar: the tier phase 7 showed was no purchase")
		expect(old.gym.level == 1 and old.gym.xp == 0, "level 1, XP 0")
		expectEqual(old.strength, 250000, "raw Strength untouched")
		-- the rich account
		local rich = profileWith({ KOI })
		expect(Profile.setCoins(rich, 0, ten(40)) and Profile.setStrength(rich, 24), "$10Dd, 24 Strength")
		expectEqual((Profile.reach(rich)), 48, "48 m")
		local gym = gymOn(rich)
		local now = 0
		for bar = 2, 6 do
			local quote = gym:step(now + 1, "Quote", nil, true, 1)
			local state, event = gym:step(now + 2, "Buy", quote.quote, true, 1)
			expect(event == "Purchase" and state.barId == bar, "bought bar " .. bar)
			expectEqual(state.reach, 48, "reach after buying bar " .. bar)
			expectEqual((Profile.reach(rich)), 48, "landing depth after buying bar " .. bar)
			expectEqual(Profile.unlocked(rich), 1, "still the Shallows after buying bar " .. bar)
			now = now + 2
		end
		expectEqual(rich.strength, 24, "buying never gives Strength")
		expect(rich.gym.level == 1 and rich.gym.xp == 0, "nor a level, nor XP")
		expectEqual(Profile.snapshot(rich, 0).depth, 48, "snapshot: 48 m")
		expectEqual(Profile.snapshot(rich, 0).slam.tier, 1, "the slam bar is still tier 1")
		-- Data/Depths.csv, both sides of every threshold, with $0 and with $10Dd
		local poor = Profile.new(0)
		for i, row in ipairs(DEPTHS) do
			local name, metres, need = row[1], row[2], row[3]
			expectEqual(ZONES[i].name, name, "biome name " .. i)
			expectEqual(ZONES[i].depth, metres, "biome depth " .. i)
			expectEqual(Strength.names[i], name, "kit biome name " .. i)
			expectEqual(Strength.depths[i], metres, "kit biome depth " .. i)
			expectEqual(2 * need, metres, "minimum Strength x 2 = depth " .. i)
			for _, account in ipairs({ poor, rich }) do
				expect(Profile.setStrength(account, need), "Strength " .. need)
				expectEqual((Profile.reach(account)), math.max(10, metres), "landing depth at " .. name)
				expectEqual(Profile.unlocked(account), i, "landed biome at " .. name)
				expectEqual((Profile.fishing(account)), i, "fished biome at " .. name)
				expectEqual(Profile.snapshot(account, 0).zone.name, name, "snapshot biome at " .. name)
				expectEqual(Strength.landing(need).biome, i, "kit landing at " .. name)
				if need > 0 then
					expect(Profile.setStrength(account, need - 1), "Strength " .. (need - 1))
					expectEqual((Profile.reach(account)), math.max(10, metres - 2), "one Strength short of " .. name)
					expectEqual(Profile.unlocked(account), i - 1, "the biome before " .. name)
					expectEqual(Profile.snapshot(account, 0).zone.name, DEPTHS[i - 1][1], "snapshot biome one short of " .. name)
					expectEqual(Strength.landing(need - 1).biome, i - 1, "kit landing one short of " .. name)
				end
			end
		end
		expectEqual(poor.coins, "0", "the $0 account never paid for a metre")
		-- past the last threshold the counter goes on
		expect(Profile.setStrength(poor, 250001), "250,001 Strength")
		expectEqual((Profile.reach(poor)), 500002, "500,002 m")
		expectEqual(Profile.snapshot(poor, 0).zone.name, "Cosmic Ocean", "still Cosmic Ocean")
	end)

	test("acceptance 4: two Start inputs do not double a rep; a replayed, expired or foreign quote grants nothing; letting go, walking away or leaving mid-rep grants nothing; two players never change each other's bar or wallet", function()
		-- two Start inputs
		local profile = profileWith({ KOI })
		local gym = gymOn(profile)
		gym:step(10, "Start", nil, true, 1)
		gym:step(10.2, "Start", nil, true, 1) -- a second input: no second timer, no restart
		gym:step(10.4, "Start", nil, true, 1)
		expectEqual(gym:step(10.5, "Tick", nil, true, 1), nil, "not yet")
		local state, event = gym:step(10.6, "Tick", nil, true, 1)
		expect(event == "Rep" and state.reps == 1 and state.rep.xp == 4, "one rep, 0.6 s after the FIRST Start")
		expectEqual(gym:step(10.6, "Tick", nil, true, 1), nil, "and only one")
		expectEqual(gym:step(11.1, "Tick", nil, true, 1), nil, "the next one is 0.6 s later, not sooner")
		expectEqual(profile.gym.carryS, 2, "one rep in all: 2 fifths of a Strength")
		expectEqual(profile.gym.xp, 4, "one rep of XP")
		-- stopping mid-rep, walking away mid-rep, leaving mid-rep
		gym:step(11.15, "Stop", nil, true, 1)
		expectEqual(gym:step(13, "Tick", nil, true, 1), nil, "stopped at 0.55 s: no rep")
		gym:step(14, "Start", nil, true, 1)
		local away = gym:step(14.5, "Tick", nil, false, 1)
		expectEqual(away.active, false, "walked away at 0.5 s: training ends")
		expectEqual(gym:step(14.6, "Tick", nil, true, 1), nil, "and no rep completes behind it")
		gym:step(16, "Start", nil, true, 1)
		gym:clear() -- what GymServer does when the player leaves or the profile is gone
		expectEqual(gym:step(17.5, "Tick", nil, true, 1), nil, "left at mid-rep: nothing")
		expect(profile.strength == 0 and profile.gym.carryS == 2 and profile.gym.xp == 4, "nothing more was granted")
		-- a replayed and an expired quote
		expect(Profile.setCoins(profile, 0, "400"), "$400")
		local quote = gym:step(20, "Quote", nil, true, 1)
		local late = gym:step(35, "Buy", quote.quote, true, 1)
		expectEqual(late.purchased, false, "a quote is dead after 15 s")
		expect(profile.coins == "400" and profile.gym.barId == 1, "an expired quote spends nothing")
		quote = gym:step(40, "Quote", nil, true, 1)
		expectEqual(gym:step(41, "Buy", "not-the-token", true, 1).purchased, false, "a wrong token buys nothing")
		expectEqual(gym:step(42, "Buy", quote.quote, true, 1).purchased, false, "and it used the quote up")
		quote = gym:step(43, "Quote", nil, true, 1)
		expectEqual(gym:step(44, "Buy", nil, true, 1).purchased, false, "no token buys nothing")
		quote = gym:step(45, "Quote", nil, true, 1)
		local bought, purchase = gym:step(59.75, "Buy", quote.quote, true, 1)
		expect(purchase == "Purchase" and bought.barId == 2, "inside the 15 s the token buys once")
		expectEqual(profile.coins, "150", "$250, once")
		for i = 1, 5 do
			expectEqual(gym:step(60 + i, "Buy", quote.quote, true, 1).purchased, false, "replay " .. i)
		end
		expect(profile.coins == "150" and profile.gym.barId == 2, "the replays charged nothing and skipped no bar")
		-- a quote does not survive training or a busy player
		quote = gym:step(70, "Quote", nil, true, 1)
		expectEqual(quote.quote, nil, "$150 is not enough for Volt Eel ($80K): no quote")
		expect(Profile.setCoins(profile, 0, "80000"), "$80K")
		quote = gym:step(71, "Quote", nil, true, 1)
		gym:step(72, "Start", nil, true, 1)
		expectEqual(gym:step(73, "Buy", quote.quote, true, 1).purchased, false, "no buying while holding")
		gym:step(73.5, "Stop", nil, true, 1)
		quote = gym:step(74, "Quote", nil, true, 1)
		expectEqual(gym:step(75, "Buy", quote.quote, false, 1).purchased, false, "no buying away from the bar")
		expect(profile.coins == "80000" and profile.gym.barId == 2, "nothing spent by the refusals")
		-- two players at once
		local a, b = profileWith({ KOI }), profileWith({ KOI })
		expect(Profile.setCoins(a, 0, "250") and Profile.setCoins(b, 0, "200"), "$250 and $200")
		expect(Profile.setStrength(b, 100), "B has 100 Strength")
		local ga = GymSession.new(Profile.gymView(a), function()
			return "token-of-A"
		end)
		local gb = GymSession.new(Profile.gymView(b), function()
			return "token-of-B"
		end)
		ga:step(0, "Start", nil, true, 1)
		gb:step(0, "Buy", "token-of-A", true, 1)
		ga:step(1.5, "Tick", nil, true, 1)
		expect(a.gym.xp == 4 and a.gym.carryS == 2 and b.strength == 100 and b.gym.xp == 0 and b.gym.carryS == 0, "A's rep is A's alone")
		ga:step(2, "Stop", nil, true, 1)
		local qa = ga:step(3, "Quote", nil, true, 1)
		expectEqual(qa.quote, "token-of-A", "A's quote")
		expectEqual(gb:step(3, "Buy", qa.quote, true, 1).purchased, false, "B cannot use A's token")
		expect(b.coins == "200" and b.gym.barId == 1, "B's wallet and bar are untouched")
		local done = ga:step(4, "Buy", qa.quote, true, 1)
		expect(done.purchased and a.coins == "0" and a.gym.barId == 2, "A bought Coral Cove with A's $250")
		expect(b.coins == "200" and b.gym.barId == 1 and b.strength == 100 and b.gym.xp == 0, "B: nothing changed")
		expect(a.gym ~= b.gym and Profile.gymView(a) ~= Profile.gymView(b), "two profiles, two gyms")
	end)

	test("all 19 purchases at the kits' exact prices (phase 30: through Worldheart Bloom): one dollar short refuses, exact change buys once; cancel, expiry, an emptied wallet, away, holding and a repeat grant nothing", function()
		local account = profileWith({ KOI })
		for i = 2, #PRICES do
			local session = gymOn(account)
			local item = Strength.bar(i)
			expectEqual(item.price, PRICES[i][3], "price of bar " .. i)
			expect(Profile.setCoins(account, 0, BigCash.sub(item.price, "1")), "one dollar short of bar " .. i)
			local short = session:step(0, "Quote", nil, true, 1)
			expectEqual(short.quote, nil, "one dollar short: no quote for bar " .. i)
			expectEqual(short.affordable, false, "not affordable " .. i)
			expect(Profile.setCoins(account, 0, item.price), "exactly the price of bar " .. i)
			local enough = session:step(1, "Sync", nil, true, 1)
			expect(enough.affordable and account.gym.barId == i - 1, "affordable, not bought by looking " .. i)
			expectEqual(enough.nextName, item.name, "the next bar's name " .. i)
			expectEqual(enough.nextCostLabel, "$" .. PRICES[i][6], "the next bar's label " .. i)
			local a = session:step(2, "Quote", nil, true, 1)
			expect(a.quote and account.gym.barId == i - 1 and account.coins == item.price, "a quote changes nothing " .. i)
			session:step(2, "Cancel", nil, true, 1)
			expectEqual(session:step(3, "Buy", a.quote, true, 1).purchased, false, "cancelled " .. i)
			local b = session:step(4, "Quote", nil, true, 1)
			expectEqual(session:step(19, "Buy", b.quote, true, 1).purchased, false, "expired " .. i)
			local c = session:step(20, "Quote", nil, true, 1)
			account.coins = "0"
			expectEqual(session:step(21, "Buy", c.quote, true, 1).purchased, false, "the wallet was emptied meanwhile " .. i)
			account.coins = item.price
			local d = session:step(22, "Quote", nil, true, 1)
			expectEqual(session:step(23, "Buy", d.quote, false, 1).purchased, false, "away from the bar " .. i)
			local e = session:step(24, "Quote", nil, true, 1)
			session:step(25, "Start", nil, true, 1)
			expectEqual(session:step(26, "Buy", e.quote, true, 1).purchased, false, "while holding " .. i)
			session:step(26, "Stop", nil, true, 1)
			expect(account.strength == 0 and account.coins == item.price, "nothing lost, nothing gained so far " .. i)
			local f = session:step(27, "Quote", nil, true, 1)
			local ok, event = session:step(28, "Buy", f.quote, true, 1)
			expect(event == "Purchase" and ok.purchased and account.coins == "0" and account.gym.barId == i, "exact change buys bar " .. i)
			expect(ok.strength == 0 and ok.reach == 0 and ok.level == 1 and ok.xp == 0, "the purchase gives no Strength, reach, level or XP " .. i)
			expectEqual(ok.barName, item.name, "equipped " .. i)
			expectEqual(session:step(29, "Buy", f.quote, true, 1).purchased, false, "a repeat " .. i)
			expect(account.gym.barId == i and account.coins == "0", "bought once " .. i)
			expectEqual(Profile.stationInfo(account).level, i, "the game's station is bar " .. i)
		end
		-- the last bar: nothing further to buy, training goes on
		local top = gymOn(account)
		local none = top:step(0, "Quote", nil, true, 1)
		expect(none.quote == nil and none.nextName == nil and none.affordable == false, "no bar after Worldheart Bloom")
		expectEqual(Profile.nextStation(account), nil, "the game agrees")
		top:step(1, "Start", nil, true, 2)
		local rep = top:step(2.5, "Tick", nil, true, 2)
		expect(rep.rep.strength == 2880 and rep.rep.xp == 11680, "the last bar still awards Strength and XP: 2/5 of 3,600 and of 14,600, doubled once at 2x")
		expect(rep.strength == 2880 and rep.level == 16 and rep.xp == 664, "11,680 XP from level 1: level 16 with 664")
	end)

	test("the 2x workout doubles both gains exactly once on every bar; XP carries over a level at any height; exact-integer bounds hold", function()
		for i = 1, 15 do
			local bar = Strength.bar(i)
			for m = 1, 2 do
				local st, lvl, xp = Strength.complete(10, 123456, Strength.needed(123456) - 1, i, m)
				expect(lvl == 123457 and xp == bar.xp * m - 1 and st == 10 + bar.strength * m, "carry on bar " .. i .. " at x" .. m)
			end
			local profile = profileWith({ KOI })
			expect(Profile.setStation(profile, i), "own bar " .. i)
			local one = train(profile, 5, 1) -- five 0.6 s reps = two kit reps, exactly
			expect(profile.strength == 2 * bar.strength and totalXp(profile.gym) == 2 * bar.xp, "two x1 kit reps on bar " .. i)
			expect(profile.gym.carryS == 0 and profile.gym.carryX == 0, "nothing left over on bar " .. i)
			expect(one.strengthGain == bar.strength and one.xpGain == bar.xp, "x1 gains shown on bar " .. i)
			expect(Profile.setPass(profile, 0, "strong", true), "own strong")
			expectEqual(Profile.workout(profile), 2, "a 2x workout")
			local two = train(profile, 5)
			expect(profile.strength == 6 * bar.strength and totalXp(profile.gym) == 6 * bar.xp, "two x2 kit reps on bar " .. i .. ": doubled once")
			expect(two.strengthGain == 2 * bar.strength and two.xpGain == 2 * bar.xp, "x2 gains shown on bar " .. i)
			expectEqual(Profile.snapshot(profile, 0).gym.strengthGain, 2 * bar.strength, "snapshot Strength gain on bar " .. i)
			expectEqual(Profile.snapshot(profile, 0).station.xp, 2 * bar.xp, "snapshot station.xp on bar " .. i)
		end
		-- a hold that started without the pass is not doubled retroactively, and one that started
		-- with it is not doubled when the pass is gone at completion (min of the two)
		local profile = profileWith({ KOI })
		local gym = gymOn(profile)
		gym:step(0, "Start", nil, true, 1)
		gym:step(1.5, "Tick", nil, true, 2)
		expect(profile.gym.carryS == 2 and profile.gym.xp == 4, "started at x1: x1 (2 fifths of a Strength, 4 XP)")
		gym:step(3, "Tick", nil, true, 1)
		expect(profile.gym.carryS == 4 and profile.gym.xp == 8, "lost at completion: x1")
		gym:step(4.5, "Tick", nil, true, 2)
		expect(profile.strength == 1 and profile.gym.carryS == 1 and profile.gym.xp == 12, "started without it: x1")
		gym:step(6, "Tick", nil, true, 2)
		expect(profile.strength == 2 and profile.gym.carryS == 0 and profile.gym.xp == 20, "x2 all the way: x2 (4 fifths, 8 XP)")
		-- 2,000 doubled kit reps on the top bar (the kit's own figure) = 5,000 reps of 0.6 s
		local x = profileWith({ KOI })
		expect(Profile.setStation(x, 15), "the top bar")
		local y = gymOn(x)
		y:step(0, "Start", nil, true, 2)
		for i = 1, 5000 do
			y:step(1.5 * i, "Tick", nil, true, 2)
		end
		expect(x.gym.level > 45 and x.gym.barId == 15 and x.strength == 2560000, "2,000 doubled kit reps: 2,560,000 Strength")
		expectEqual((Profile.reach(x)), 5120000, "5,120,000 m of reach")
		expectEqual(totalXp(x.gym), 11200000, "11,200,000 XP in all: the XP left inside the level is exact")
		expect(x.gym.level == 200 and x.gym.xp == 89000, "level 200 with 89,000 XP")
		-- the bounds: a Strength the exact-integer maths cannot hold is refused, never wrapped
		expect(not pcall(Strength.complete, 2 ^ 52 - 1, 1, 0, 1, 1), "a rep beyond the exact bound is refused")
		expect(not pcall(Strength.complete, 0, 1, 120, 1, 1), "XP outside its level is refused")
		expect(not pcall(Strength.complete, 0.5, 1, 0, 1, 1), "a fractional Strength is refused")
		expect(not pcall(Strength.paced, 2 ^ 52 - 1, 1, 0, 3, 1), "a paced rep beyond the exact bound is refused")
		expect(not pcall(Strength.paced, 0, 1, 120, 1, 1), "paced: XP outside its level is refused")
		expect(not pcall(Strength.paced, 0, 1, 0, 1, 1, nil, 5, 0), "paced: a carry of 5 fifths is refused")
		expect(not pcall(Strength.paced, 0, 1, 0, 1, 1, nil, 0, 0.5), "paced: a fractional carry is refused")
	end)

	test("gym migration: a station bought before phase 7 becomes the bar; everything else starts at the free bar, level 1, XP 0; Strength, cash and the old chain fields are untouched; idempotent", function()
		-- the mapping
		for _, row in ipairs({ { 1, 1 }, { 2, 2 }, { 9, 9 }, { 15, 15 } }) do
			local data = phase7Save({ stationLevel = row[1], strength = 777, coins = "4242" })
			Profile.migrate(data)
			expectEqual(data.schema, Profile.SCHEMA, "the current schema from station " .. row[1])
			expect(data.gym.schema == 1 and data.gym.barId == row[2] and data.gym.level == 1 and data.gym.xp == 0, "station " .. row[1] .. " -> bar " .. row[2] .. ", level 1, XP 0")
			expect(data.strength == 777 and data.coins == "4242", "Strength and cash untouched from station " .. row[1])
			expectEqual(data.stationLevel, row[1], "the legacy field stays " .. row[1])
			expectEqual(data.chainIndex, 1, "the old chain index stays " .. row[1])
		end
		-- (phase 30) 16..20 are real bars now, but no legacy station was ever one of them: never granted
		for label, bad in pairs({ zero = 0, past = 16, frontierTop = 20, beyond = 21, fraction = 2.5, text = "3", flag = true, negative = -2, nan = 0 / 0 }) do
			local data = phase7Save({})
			data.stationLevel = bad
			Profile.migrate(data)
			expectEqual(data.gym.barId, 1, "an unusable station level (" .. label .. ") is no purchase: the free bar")
		end
		local none = phase7Save({ strength = 1600000 }) -- phase 7 showed tier 15 for this Strength, by itself
		Profile.migrate(none)
		expectEqual(none.gym.barId, 1, "no saved station: the free bar, however strong")
		expectEqual(none.gym.level, 1, "and level 1: an automatic tier is not a level")
		-- idempotent: again and again, and after the player has bought and trained
		local data = phase7Save({ stationLevel = 4, strength = 50, coins = "999", paid = { chain = { c2 = "100" }, cosmic = {} }, chainIndex = 2 })
		Profile.migrate(data)
		data.gym.barId, data.gym.level, data.gym.xp = 6, 3, 17
		Profile.migrate(data)
		Profile.migrateGym(data)
		data.schema = 2
		Profile.migrate(data)
		expect(data.gym.barId == 6 and data.gym.level == 3 and data.gym.xp == 17, "an existing gym is never reset")
		expect(data.coins == "999" and data.strength == 50, "nothing else moved")
		expect(data.chainIndex == 2 and data.paid.chain.c2 == "100", "the chain purchase history is left as inert data: not refunded, not converted")
		-- restore: the same mapping for a save that was never migrated, and the caller's table is left alone
		local raw = phase7Save({ stationLevel = 7, strength = 30, coins = "55", chainIndex = 2, paid = { chain = { c2 = "100" }, cosmic = {} } })
		local p = Profile.restore(raw, 0)
		expect(p.gym.barId == 7 and p.gym.level == 1 and p.gym.xp == 0, "restore maps the bought station")
		expect(p.coins == "55" and p.strength == 30, "restore keeps cash and Strength")
		expect(p.chainIndex == 2 and p.paid.chain.c2 == "100", "restore keeps the inert chain fields")
		expectEqual((Profile.reach(p)), 60, "and reads none of them: 60 m")
		expectEqual(raw.gym, nil, "the caller's table is not changed")
		local twice = Profile.restore(JSON.decode(JSON.encode(p)), 0)
		expect(twice.gym.barId == 7 and twice.coins == "55" and twice.schema == Profile.SCHEMA, "a second load changes nothing")
		-- a gym that cannot be vouched for is never reset: the load is refused instead
		for label, bad in pairs({
			schema = { schema = 2, barId = 1, level = 1, xp = 0 }, bar0 = { schema = 1, barId = 0, level = 1, xp = 0 },
			bar21 = { schema = 1, barId = 21, level = 1, xp = 0 }, barFraction = { schema = 1, barId = 1.5, level = 1, xp = 0 }, -- (phase 30: bars 16..20 exist; 21 does not)
			level0 = { schema = 1, barId = 1, level = 0, xp = 0 }, levelFraction = { schema = 1, barId = 1, level = 2.5, xp = 0 },
			xpNegative = { schema = 1, barId = 1, level = 1, xp = -1 }, xpFull = { schema = 1, barId = 1, level = 1, xp = 120 },
			xpFraction = { schema = 1, barId = 1, level = 1, xp = 0.5 }, empty = {}, text = "bar 9",
		}) do
			local broken = Profile.new(0)
			broken.gym = bad
			expect(not pcall(GymSession.initialize, Profile.gymView(broken)), "GymSession.initialize refuses a broken gym: " .. label)
			expect(not pcall(Profile.restore, JSON.decode(JSON.encode(broken)), 0), "Profile.restore refuses it too: " .. label)
		end
		local wallet = Profile.new(0)
		wallet.coins = 5
		expect(not pcall(GymSession.initialize, Profile.gymView(wallet)), "a wallet that is not a digit string is refused")
		-- the view is the profile itself: one wallet, one gym
		local live = Profile.new(0)
		local view = Profile.gymView(live)
		expectEqual(view.Gym, live.gym, "view.Gym is the profile's gym table")
		view.Cash = "12"
		view.Strength = 9
		expect(live.coins == "12" and live.strength == 9, "writes land on the profile")
		live.coins = "13"
		expectEqual(view.Cash, "13", "reads come from the profile")
		expect(not pcall(function()
			view.Wallet = "1"
		end), "the view carries nothing else")
		expectEqual(rawget(view, "Cash"), nil, "the view keeps no copy")
	end)

	test("Store: a phase 7 save gets its gym on load and its untouched copy travels along (backup, or backups.v2 beside an older backup); a broken gym save is left untouched", function()
		local backend = Store.memoryBackend(JSON)
		-- a player who joined in phase 7 (version 2, no backup yet)
		backend.docs.u_1 = JSON.decode(JSON.encode({ version = 2, rev = 3, savedAt = 0, data = phase7Save({ strength = 40, coins = "500" }) }))
		-- a veteran phase 7 had migrated from version 1 (carries the version 1 backup) and who had bought station 5 before
		backend.docs.u_2 = JSON.decode(JSON.encode({
			version = 2, rev = 9, savedAt = 0, data = phase7Save({ strength = 120, coins = "77", stationLevel = 5, chainIndex = 3 }),
			backup = { version = 1, at = 0, data = { coins = 1234, strength = 100, stationLevel = 5 } },
		}))
		local a = testStore({ backend = backend, jobId = "job-A" })
		local one, mode = a.load(1)
		expect(mode == "datastore" and one.schema == Profile.SCHEMA and one.gym.barId == 1, "the phase 7 newcomer: the free bar")
		expectEqual(backend.docs.u_1.data.gym, nil, "loading alone changes nothing in the store")
		expectEqual(a.save(1), true, "first save")
		local doc = backend.docs.u_1
		expect(doc.version == Store.VERSION and doc.data.schema == Profile.SCHEMA and doc.data.gym.barId == 1, "saved as the current version with its gym")
		expect(doc.backup.version == 2 and doc.backup.data.gym == nil and doc.backup.data.coins == "500", "backup: the untouched version 2 save")
		expectEqual(doc.backups, nil, "one migration, one backup")
		local two = a.load(2)
		expect(two.gym.barId == 5 and two.strength == 120 and two.coins == "77", "the veteran: bar 5, Strength and cash untouched")
		expectEqual(a.save(2), true, "first save of the veteran")
		doc = backend.docs.u_2
		expect(doc.backup.version == 1 and doc.backup.data.coins == 1234, "the version 1 backup is kept exactly")
		expect(type(doc.backups) == "table" and doc.backups.v2.version == 2, "the version 2 save travels beside it")
		expect(doc.backups.v2.data.gym == nil and doc.backups.v2.data.coins == "77" and doc.backups.v2.data.chainIndex == 3, "untouched")
		two.coins = "78"
		expectEqual(a.save(2), true, "second save")
		expectEqual(backend.docs.u_2.backups.v2.data.coins, "77", "the copy is written once and never changed")
		local undone = Store.rollbackDoc(backend.docs.u_2, 2)
		expect(undone.version == 2 and undone.data.gym == nil and undone.data.coins == "77", "rollbackDoc(doc, 2): the phase 7 document again")
		expectEqual(Store.rollbackDoc(backend.docs.u_2).version, 1, "rollbackDoc(doc): still the oldest backup")
		expectEqual(Store.rollbackDoc(backend.docs.u_2, 7), nil, "no such version")
		expectEqual(a.closeAll(1), true, "leave")
		-- rejoin: nothing is mapped twice, no further backup
		local b = testStore({ backend = backend, jobId = "job-B" })
		local again = b.load(2)
		again.stationLevel = 14
		expectEqual(b.release(2), true, "save")
		local c = testStore({ backend = backend, jobId = "job-C" })
		expectEqual(c.load(2).gym.barId, 5, "the bar was mapped once")
		expectEqual(backend.docs.u_2.backups.v2.data.coins, "77", "the copy is still the first one")
		-- a gym this build cannot vouch for: the load is refused and the save is left exactly as it is
		local broken = Profile.new(0)
		broken.coins = "999"
		broken.gym = { schema = 1, barId = 99, level = 1, xp = 0 }
		backend.docs.u_3 = JSON.decode(JSON.encode({ version = 3, rev = 2, savedAt = 0, data = broken }))
		local warnings
		c, _, warnings = testStore({ backend = backend, jobId = "job-D" })
		local played, mode3, reason = c.load(3)
		expect(mode3 == "session" and reason == "Unreadable", "the player plays this session unsaved")
		expectEqual(played.gym.barId, 1, "on a new profile")
		expect(backend.docs.u_3.data.gym.barId == 99 and backend.docs.u_3.data.coins == "999", "the stored save is untouched")
		expectEqual(backend.docs.u_3.lock, nil, "and unlocked again")
		expectEqual(c.save(3), false, "nothing is ever written over it")
		expect(#warnings >= 1, "the Store said so")
	end)
end
