--!nonstrict
-- LIFT THE OCEAN! / self-tests, part seven, the gym half (phase 12, the owner's Ocean-Economy kit):
-- the kit's 15 bars and level curve in the one Strength module, and the owner's "Fast reps, kit
-- pacing": the server completes a rep every 0.6 s and each is worth exactly 2/5 of the bar's kit
-- rep (1.5 s), with the fifths carried in the saved gym table (gym.carryS, gym.carryX).
-- The kit's section 5 proofs for the gym, counted in the server's own reps (5 reps = 2 kit reps),
-- on the real GymSession / Profile / Store (memory backend). A child of the Tests module, like
-- Phase7 .. Phase11: Tests.run() calls the function below with its `test` and helpers, so these
-- tests count in the same "[OceanTests] N passed, M failed".
-- (The same rules through the remotes: ServerStorage.Server4Staging.ZCases 19 .. 22, 36, 37.)
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Profile, Store, BigCash = ctx.Profile, ctx.Store, ctx.BigCash
	local KOI, profileWith, testStore, JSON = ctx.KOI, ctx.profileWith, ctx.testStore, ctx.JSON
	local Strength, BARS, GymSession = ctx.Strength, ctx.BARS, ctx.GymSession

	local REP = Strength.repSeconds
	local PACE = Strength.pace

	-- the kit's Data/Bars.csv: id, name, exact price as text, Strength per kit rep, XP per kit rep
	local KIT_BARS = {
		{ 1, "Driftwood Dock", "0", 1, 10 },
		{ 2, "Coral Cove", "250", 2, 14 },
		{ 3, "Volt Eel", "80000", 3, 20 },
		{ 4, "Jade Serpent", "40000000", 4, 28 },
		{ 5, "Suncrest", "14000000000", 5, 40 },
		{ 6, "Frostfang", "18000000000000", 7, 58 },
		{ 7, "Kraken Grip", "12000000000000000", 10, 85 },
		{ 8, "Caldera Gate", "12000000000000000000", 15, 125 },
		{ 9, "Trident Temple", "150000000000000000000000", 23, 190 },
		{ 10, "Moonveil", "720000000000000000000000000", 35, 290 },
		{ 11, "Stormwing", "18000000000000000000000000000000", 58, 450 },
		{ 12, "Abyssal Maw", "750000000000000000000000000000000000", 106, 700 },
		{ 13, "Angel\226\128\153s Ascent", "5250000000000000000000000000000000000", 185, 1100 },
		{ 14, "Starforged", "60000000000000000000000000000000000000", 335, 1750 },
		{ 15, "Prism Sovereign", "500000000000000000000000000000000000000000", 640, 2800 },
		-- (phase 30) the Frontier-Gym kit's Server/Strength.luau, appended rows
		{ 16, "Lantern Orchard", "2000000000000000000000000000000000000000000", 1000, 4300 },
		{ 17, "Thunder Hive", "20000000000000000000000000000000000000000000000", 1450, 6100 },
		{ 18, "Jade Carousel", "200000000000000000000000000000000000000000000000000", 2050, 8500 },
		{ 19, "Aurora Clockwork", "2000000000000000000000000000000000000000000000000000000", 2750, 11300 },
		{ 20, "Worldheart Bloom", "20000000000000000000000000000000000000000000000000000000000", 3600, 14600 },
	}
	-- the kit's Data/Uncapped-XP.csv (a sample of its rows): level, minimum total XP, XP to the
	-- next level, kit reps on the starter bar
	local KIT_LEVELS = {
		{ 1, 0, 120, 0 }, { 2, 120, 200, 12 }, { 3, 320, 280, 32 }, { 4, 600, 360, 60 }, { 5, 960, 440, 96 },
		{ 6, 1400, 520, 140 }, { 7, 1920, 600, 192 }, { 8, 2520, 684, 252 }, { 9, 3204, 776, 321 },
		{ 10, 3980, 876, 398 }, { 11, 4856, 984, 486 }, { 12, 5840, 1100, 584 }, { 13, 6940, 1224, 694 },
		{ 14, 8164, 1356, 817 }, { 15, 9520, 1496, 952 }, { 16, 11016, 1644, 1102 }, { 17, 12660, 1800, 1266 },
		{ 18, 14460, 1964, 1446 }, { 19, 16424, 2136, 1643 }, { 20, 18560, 2316, 1856 }, { 25, 32100, 3336, 3210 },
		{ 30, 51140, 4556, 5114 }, { 50, 202300, 11436, 20230 }, { 100, 1455200, 42636, 145520 },
		{ 150, 4758100, 93836, 475810 }, { 200, 11111000, 165036, 1111100 }, { 500, 169278400, 1012236, 16927840 },
		{ 1000, 1343557400, 4024236, 134355740 }, { 10000, 1334335579400, 400240236, 133433557940 },
	}

	-- a session on the profile's real gym view. Tokens "G1", "G2", ...; `roll`: nil = no x2 offers,
	-- a number = what the session's random source answers (0 = an offer 7 s after Start)
	local function sessionOn(profile, roll)
		local serial = 0
		local random = nil
		if roll ~= nil then
			random = function()
				return roll
			end
		end
		return GymSession.new(Profile.gymView(profile), function()
			serial = serial + 1
			return "G" .. serial
		end, random)
	end

	-- `count` reps of the server on a running session, one every 0.6 s from `from`; returns the
	-- last state and the time of the last rep
	local function reps(gym, from, count, mult)
		local state = nil
		for i = 1, count do
			local event
			state, event = gym:step(from + REP * i, "Tick", nil, true, mult or 1)
			expectEqual(event, "Rep", "rep " .. i .. " completes 0.6 s after the one before")
		end
		return state, from + REP * count
	end

	-- every XP point a gym has ever earned: the levels below plus the XP inside the level
	local function totalXp(gym)
		local sum = gym.xp
		for level = 1, gym.level - 1 do
			sum = sum + Strength.needed(level)
		end
		return sum
	end

	-- everything a rep or a purchase could change in the gym, as one text
	local function mark(profile)
		local gym = profile.gym
		return table.concat({ profile.strength, gym.barId, gym.level, gym.xp, gym.carryS, gym.carryX }, "/")
	end

	test("phase 12 tables: the 15 bars are the kit's Data/Bars.csv to the digit; Strength.needed is 120 + 80 (L - 1) + 4 max(0, L - 7)^2 = Data/Uncapped-XP.csv, never below the old curve; the pace is 2/5 of a 1.5 s kit rep", function()
		expectEqual(#BARS, 20, "20 bars (phase 30: + the Frontier-Gym five)")
		expectEqual(#Strength.bars, #KIT_BARS, "the one table")
		for i, row in ipairs(KIT_BARS) do
			local bar = Strength.bar(i)
			expect(bar == BARS[i] and table.isfrozen(bar), "the one frozen copy " .. i)
			expect(bar.id == row[1] and bar.name == row[2], "id and name " .. i)
			expectEqual(bar.price, row[3], "exact price " .. i)
			expect(type(bar.price) == "string" and BigCash.valid(bar.price), "a canonical digit string " .. i)
			expectEqual(bar.strength, row[4], "Strength per kit rep " .. i)
			expectEqual(bar.xp, row[5], "XP per kit rep " .. i)
			expectEqual(Profile.stationAt(i).price, row[3], "the game's catalogue price " .. i)
		end
		for _, row in ipairs(KIT_LEVELS) do
			local level, total, need, kitReps = row[1], row[2], row[3], row[4]
			expectEqual(Strength.needed(level), need, "XP to the next level at level " .. level)
			expectEqual(120 + 80 * (level - 1) + 4 * math.max(0, level - 7) ^ 2, need, "the formula at level " .. level)
			expectEqual(math.ceil(total / 10), kitReps, "kit reps on the starter bar to level " .. level)
			if level <= 200 then
				local sum = 0
				for l = 1, level - 1 do
					sum = sum + Strength.needed(l)
				end
				expectEqual(sum, total, "minimum total XP of level " .. level)
			end
		end
		for level = 1, 2000 do
			local old = 120 + 80 * (level - 1)
			expect(Strength.needed(level) >= old, "never below the old threshold at level " .. level)
			expect(level > 7 or Strength.needed(level) == old, "the first seven levels are the old ones " .. level)
		end
		expect(not pcall(Strength.needed, 0) and not pcall(Strength.needed, 1.5), "no level 0, no half level")
		-- the pace
		expect(table.isfrozen(PACE) and PACE.num == 2 and PACE.den == 5, "Strength.pace = { num = 2, den = 5 }")
		expectEqual(Strength.repSeconds, 0.6, "the server's rep: 0.6 s (animation, pop and UI unchanged)")
		expectEqual(Strength.kitRepSeconds, 1.5, "the kit's rep: 1.5 s")
		expect(math.abs(Strength.repSeconds * PACE.den - Strength.kitRepSeconds * PACE.num) < 1e-12, "5 reps of 0.6 s = 2 kit reps of 1.5 s")
		expectEqual(Strength.bonus.xp, 2, "the x2 XP bonus is still there")
		-- every bar, x1 and x2, with and without the x2 XP bonus, from every possible carry:
		-- each rep awards floor(carry / 5) and keeps carry % 5; 5 reps are 2 kit reps to the point
		for i, bar in ipairs(BARS) do
			for mult = 1, 2 do
				local perMinuteS, perMinuteX = Strength.perMinute(i, mult)
				expectEqual(perMinuteS, 40 * bar.strength * mult, "Strength per minute, bar " .. i .. " x" .. mult)
				expectEqual(perMinuteX, 40 * bar.xp * mult, "XP per minute, bar " .. i .. " x" .. mult)
				for _, bonus in ipairs({ 1, 2 }) do
					for carry = 0, 24 do
						local startS, startX = carry % 5, math.floor(carry / 5)
						local s, level, xp, carryS, carryX = 1000, 300, 7, startS, startX
						for n = 1, 5 do
							local wantS = math.floor((carryS + bar.strength * mult * 2) / 5)
							local wantX = math.floor((carryX + bar.xp * mult * bonus * 2) / 5)
							local ds, dx
							local before = s
							s, level, xp, carryS, carryX, ds, dx = Strength.paced(s, level, xp, i, mult, bonus, carryS, carryX)
							expect(ds == wantS and dx == wantX and s == before + ds, "the whole points of rep " .. n .. ", bar " .. i .. " x" .. mult .. " bonus " .. bonus .. " carry " .. carry)
							expect(carryS >= 0 and carryS <= 4 and carryX >= 0 and carryX <= 4 and carryS % 1 == 0 and carryX % 1 == 0, "the carry stays 0..4")
						end
						local ks, klevel, kxp = Strength.complete(1000, 300, 7, i, mult, bonus)
						ks, klevel, kxp = Strength.complete(ks, klevel, kxp, i, mult, bonus)
						expect(s == ks and level == klevel and xp == kxp, "5 reps = 2 kit reps exactly, bar " .. i .. " x" .. mult .. " bonus " .. bonus .. " carry " .. carry)
						expect(carryS == startS and carryX == startX, "and the carry is what it was, bar " .. i .. " carry " .. carry)
					end
				end
				-- a minute = 100 reps = the per-minute figures, to the point
				local s, level, xp, carryS, carryX = 0, 1, 0, 0, 0
				for _ = 1, 100 do
					s, level, xp, carryS, carryX = Strength.paced(s, level, xp, i, mult, nil, carryS, carryX)
				end
				expect(s == perMinuteS and totalXp({ level = level, xp = xp }) == perMinuteX and carryS == 0 and carryX == 0, "100 reps = one minute, bar " .. i .. " x" .. mult)
			end
		end
		-- a missing carry is 0; a carry outside 0..4 is refused, never rounded
		local s, level, xp, carryS, carryX, ds, dx = Strength.paced(0, 1, 0, 1, 1)
		expect(s == 0 and level == 1 and xp == 4 and carryS == 2 and carryX == 0 and ds == 0 and dx == 4, "the first rep on the free bar: +4 XP, 2 fifths of a Strength")
		for _, bad in ipairs({ 5, -1, 2.5, 0 / 0, math.huge }) do
			expect(not pcall(Strength.paced, 0, 1, 0, 1, 1, nil, bad, 0), "a Strength carry of " .. tostring(bad) .. " is refused")
			expect(not pcall(Strength.paced, 0, 1, 0, 1, 1, nil, 0, bad), "an XP carry of " .. tostring(bad) .. " is refused")
		end
		expect(not pcall(Strength.paced, 0, 1, 0, 1, 3), "no 3x workout")
		expect(not pcall(Strength.paced, 0, 1, 0, 1, 1, 3), "no x3 bonus")
		expect(not pcall(Strength.paced, 0, 1, 0, 21, 1), "no bar 21 (phase 30: 16..20 are the Frontier-Gym bars)")
	end)

	test("kit section 5: $0 on Driftwood Dock: 50 reps (30 s) = level 2, 80 / 200 XP, 20 Strength, 40 m reach, the bar unchanged; 50 m is reachable after the 63rd rep; level 7 after exactly 480 reps", function()
		local profile = profileWith({ KOI })
		expectEqual(profile.coins, "0", "$0")
		local gym = sessionOn(profile)
		local started = gym:step(0, "Start", nil, true, 1)
		expect(started.active and started.level == 1 and started.strength == 0 and not started.affordable, "training at level 1, nothing affordable")
		expectEqual(gym:step(0.599, "Tick", nil, true, 1), nil, "nothing before 0.6 s")
		local ones = 0
		for i = 1, 480 do
			local t = REP * i
			local state, event = gym:step(t, "Tick", nil, true, 1)
			local want = math.floor(2 * i / 5)
			expect(event == "Rep" and state.strength == want and state.reach == 2 * want and state.barId == 1, "rep " .. i .. ": " .. want .. " Strength")
			expectEqual(state.rep.xp, 4, "+4 XP on rep " .. i)
			expect(state.rep.strength == 0 or state.rep.strength == 1, "0 or +1 Strength on rep " .. i)
			ones = ones + state.rep.strength
			if i % 5 == 0 then
				expectEqual(ones, 2, "+1 Strength on 2 of the 5 reps up to " .. i)
				ones = 0
				expect(state.carryS == 0 and state.carryX == 0, "nothing carried after " .. i)
			end
			expectEqual(gym:step(t, "Tick", nil, true, 1), nil, "no second rep in the same instant " .. i)
			if i == 50 then
				expect(math.abs(t - 30) < 1e-9, "the 50th rep completes at 30 s")
				expect(state.level == 2 and state.xp == 80 and state.needed == 200, "50 reps: level 2, 80 / 200 XP")
				expect(state.strength == 20 and state.reach == 40, "20 Strength, 40 m of reach")
				expectEqual((Profile.reach(profile)), 40, "the landing depth is 40 m")
				local snap = Profile.snapshot(profile, 0)
				expect(snap.strength == 20 and snap.depth == 40 and snap.gym.level == 2 and snap.gym.xp == 80 and snap.gym.needed == 200, "the snapshot agrees")
				expect(snap.gym.barId == 1 and snap.gym.barName == "Driftwood Dock" and snap.station.level == 1, "on Driftwood Dock")
			elseif i == 62 then
				expect(state.reach == 48 and Profile.unlocked(profile) == 1, "62 reps: 48 m, the Shallows")
				expectEqual(Profile.repsToStrength(profile, 25), 1, "one more rep to 25 Strength")
			elseif i == 63 then
				expect(state.strength == 25 and state.reach == 50, "the 63rd rep: 25 Strength, 50 m")
				expectEqual(Profile.unlocked(profile), 2, "the Coral Kingdom, with no purchase")
				local zone, depth = Profile.fishing(profile)
				expect(zone == 2 and depth == 50, "the next lift dives 50 m into zone 2")
			elseif i == 479 then
				expect(state.level == 6 and state.xp == 516 and state.needed == 520, "479 reps: level 6, 516 / 520")
			elseif i == 480 then
				expect(state.level == 7 and state.xp == 0 and state.needed == 600, "480 reps (192 kit reps): level 7 exactly")
			end
		end
		expectEqual(profile.gym.barId, 1, "the bar is unchanged: still Driftwood Dock")
		expectEqual(profile.coins, "0", "and nothing was ever charged")
		expectEqual(profile.strength, 192, "192 Strength")
	end)

	test("kit section 5: $249 cannot buy, $250 can; Cancel spends nothing; one Confirm spends $250 once and adds zero Strength, depth and level; a duplicate Confirm does nothing; then every 5 reps give 4 Strength and 28 XP", function()
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile)
		gym:step(0, "Start", nil, true, 1)
		local _, now = reps(gym, 0, 51) -- 20 Strength and 2 fifths, level 2 with 84 XP: something to lose
		gym:step(now + 0.1, "Stop", nil, true, 1)
		local before = mark(profile)
		expectEqual(before, "20/1/2/84/2/0", "51 reps on the free bar")
		-- $249
		profile.coins = "249"
		local poor = gym:step(now + 1, "Sync", nil, true, 1)
		expect(poor.affordable == false and poor.nextName == "Coral Cove" and poor.nextCostLabel == "$250", "$249: Coral Cove ($250) is not affordable")
		local refused = gym:step(now + 2, "Quote", nil, true, 1)
		expect(refused.quote == nil and refused.message == "You need $250.", "$249: no quote")
		expectEqual(gym:step(now + 3, "Buy", "G1", true, 1).purchased, false, "$249: a Confirm without a quote buys nothing")
		expect(profile.coins == "249" and mark(profile) == before, "$249: nothing spent, nothing changed")
		-- $250
		profile.coins = "250"
		local rich = gym:step(now + 4, "Sync", nil, true, 1)
		expect(rich.affordable == true and profile.gym.barId == 1, "$250: affordable, and not bought by looking")
		local quote = gym:step(now + 5, "Quote", nil, true, 1)
		expect(type(quote.quote) == "string" and #quote.quote > 0, "$250: a quote with the server's token")
		expect(profile.coins == "250" and mark(profile) == before, "a quote spends nothing")
		-- Cancel
		gym:step(now + 6, "Cancel", nil, true, 1)
		expectEqual(gym:step(now + 7, "Buy", quote.quote, true, 1).purchased, false, "the cancelled quote buys nothing")
		expect(profile.coins == "250" and mark(profile) == before, "Cancel spent nothing")
		-- one Confirm
		quote = gym:step(now + 8, "Quote", nil, true, 1)
		local bought, event = gym:step(now + 9, "Buy", quote.quote, true, 1)
		expect(event == "Purchase" and bought.purchased == true and bought.barId == 2 and bought.barName == "Coral Cove", "one Confirm buys Coral Cove")
		expectEqual(profile.coins, "0", "$250 spent, once")
		expectEqual(mark(profile), "20/2/2/84/2/0", "zero Strength, zero levels, zero XP added; the carry is as it was")
		expect(bought.strength == 20 and bought.reach == 40 and bought.level == 2 and bought.xp == 84, "the answer says the same: 40 m of reach as before")
		expectEqual((Profile.reach(profile)), 40, "the landing depth did not move")
		-- a duplicate Confirm
		local again, event2 = gym:step(now + 10, "Buy", quote.quote, true, 1)
		expect(again.purchased == false and event2 == nil, "the same Confirm again does nothing")
		expect(profile.coins == "0" and mark(profile) == "20/2/2/84/2/0", "no second charge, no second bar")
		profile.coins = "250"
		expectEqual(gym:step(now + 11, "Buy", quote.quote, true, 1).purchased, false, "not even with the money back in the wallet")
		expect(profile.coins == "250" and profile.gym.barId == 2, "nothing moved")
		profile.coins = "0"
		-- afterwards: Coral Cove's +2 Strength / +14 XP per kit rep = +4 / +28 every 5 reps
		gym:step(now + 20, "Start", nil, true, 1)
		local from = now + 20
		for round = 1, 8 do
			local s0, x0 = profile.strength, totalXp(profile.gym)
			local state
			state, from = reps(gym, from, 5)
			expectEqual(profile.strength - s0, 4, "+4 Strength in 5 reps, round " .. round)
			expectEqual(totalXp(profile.gym) - x0, 28, "+28 XP in 5 reps, round " .. round)
			expect(state.strengthGain == 2 and state.xpGain == 14 and state.strengthPerMinute == 80 and state.xpPerMinute == 560, "the state: +2 / +14 per kit rep, 80 / 560 a minute")
			expect(profile.gym.carryS == 2 and profile.gym.carryX == 0, "the 2 fifths from before the purchase are still carried")
		end
		expectEqual(profile.coins, "0", "training never touches the wallet")
	end)

	test("kit section 5: two players are isolated: their own reps, carry, wallet, quote and bar", function()
		local a, b = profileWith({ KOI }), profileWith({ KOI })
		a.coins, b.coins = "250", "300"
		local ga = GymSession.new(Profile.gymView(a), function()
			return "token-of-A"
		end)
		local gb = GymSession.new(Profile.gymView(b), function()
			return "token-of-B"
		end)
		ga:step(0, "Start", nil, true, 1)
		gb:step(0, "Start", nil, true, 2) -- B has the 2x workout
		for i = 1, 7 do
			ga:step(REP * i, "Tick", nil, true, 1)
			if i <= 3 then
				gb:step(REP * i, "Tick", nil, true, 2)
			end
		end
		expectEqual(mark(a), "2/1/1/28/4/0", "A: 7 reps x1 = 14 fifths, 28 XP")
		expectEqual(mark(b), "2/1/1/24/2/0", "B: 3 reps x2 = 12 fifths, 24 XP")
		ga:step(5, "Stop", nil, true, 1)
		gb:step(5, "Stop", nil, true, 2)
		local qa = ga:step(6, "Quote", nil, true, 1)
		expectEqual(qa.quote, "token-of-A", "A's quote")
		expectEqual(gb:step(6, "Buy", qa.quote, true, 2).purchased, false, "B cannot confirm with A's token")
		expect(b.coins == "300" and b.gym.barId == 1 and mark(b) == "2/1/1/24/2/0", "B's wallet, bar and progress are untouched")
		local qb = gb:step(7, "Quote", nil, true, 2)
		local done = gb:step(8, "Buy", qb.quote, true, 2)
		expect(done.purchased and b.coins == "50" and b.gym.barId == 2, "B bought Coral Cove with B's $250")
		expect(a.coins == "250" and mark(a) == "2/1/1/28/4/0", "A: nothing changed")
		local mine = ga:step(9, "Buy", qa.quote, true, 1)
		expect(mine.purchased and a.coins == "0" and a.gym.barId == 2, "A's own token still buys A's bar")
		expectEqual(mark(b), "2/2/1/24/2/0", "B: nothing changed by A's purchase")
		-- they train on: each on its own bar, multiplier and carry
		ga:step(10, "Start", nil, true, 1)
		gb:step(10, "Start", nil, true, 2)
		reps(ga, 10, 5, 1)
		reps(gb, 10, 5, 2)
		expectEqual(mark(a), "6/2/1/56/4/0", "A: +4 Strength, +28 XP on Coral Cove, the old carry kept")
		expectEqual(mark(b), "10/2/1/80/2/0", "B: +8 Strength, +56 XP with the 2x workout, the old carry kept")
		expect(a.gym ~= b.gym and Profile.gymView(a) ~= Profile.gymView(b), "two profiles, two gyms")
	end)

	test("kit section 5: the level keeps rising past the last bar; the `strong` pass doubles once; the x2 bonus doubles XP only", function()
		-- past the last bar: nothing more to buy, levels and Strength go on
		local top = profileWith({ KOI })
		expect(Profile.setStation(top, #BARS), "own Worldheart Bloom (preview; phase 30: the last bar)")
		top.coins = "9" .. string.rep("0", 60)
		local gym = sessionOn(top)
		local idle = gym:step(0, "Quote", nil, true, 1)
		expect(idle.quote == nil and idle.nextName == nil and idle.affordable == false and idle.nextStrengthPerMinute == nil, "no bar after the last, whatever the wallet")
		gym:step(1, "Start", nil, true, 1)
		local state, now = reps(gym, 1, 2500)
		local halfway = state.level
		expect(halfway > 20 and state.barId == #BARS, "1,000 kit reps on the last bar: level " .. halfway .. ", past the 20 bars")
		state = reps(gym, now, 2500)
		expect(state.level > halfway and state.needed == Strength.needed(state.level), "and it keeps rising: level " .. state.level)
		expectEqual(top.strength, 2000 * 3600, "2,000 kit reps on Worldheart Bloom: 7,200,000 Strength")
		expectEqual(totalXp(top.gym), 2000 * 14600, "and 29,200,000 XP, none lost at any level")
		expectEqual(top.coins, "9" .. string.rep("0", 60), "the wallet is as it was")
		-- strong: both gains doubled exactly once on every bar
		for i, bar in ipairs(BARS) do
			local plain, strong = profileWith({ KOI }), profileWith({ KOI })
			expect(Profile.setStation(plain, i) and Profile.setStation(strong, i), "own bar " .. i)
			expect(Profile.setPass(strong, 0, "strong", true), "own strong")
			expect(Profile.workout(plain) == 1 and Profile.workout(strong) == 2, "x1 and x2")
			local gp, gs = sessionOn(plain), sessionOn(strong)
			gp:step(0, "Start", nil, true, Profile.workout(plain))
			gs:step(0, "Start", nil, true, Profile.workout(strong))
			local sp = reps(gp, 0, 5, 1)
			local ss = reps(gs, 0, 5, 2)
			expect(plain.strength == 2 * bar.strength and totalXp(plain.gym) == 2 * bar.xp, "5 reps x1 = 2 kit reps on bar " .. i)
			expect(strong.strength == 2 * plain.strength and totalXp(strong.gym) == 2 * totalXp(plain.gym), "strong: exactly twice, not four times, on bar " .. i)
			expect(ss.strengthGain == 2 * sp.strengthGain and ss.xpGain == 2 * sp.xpGain and ss.strengthPerMinute == 2 * sp.strengthPerMinute and ss.xpPerMinute == 2 * sp.xpPerMinute, "the shown gains double once on bar " .. i)
			local info = Profile.gymInfo(strong)
			expect(info.strengthGain == 2 * bar.strength and info.xpGain == 2 * bar.xp and info.strengthPerMinute == 80 * bar.strength and info.xpPerMinute == 80 * bar.xp, "snapshot.gym with the pass on bar " .. i)
		end
		-- the x2 bonus: XP only, on a bar whose fifths do not come out even
		for _, i in ipairs({ 1, 2, 6, 13 }) do
			local bar = BARS[i]
			local boosted, twin = profileWith({ KOI }), profileWith({ KOI })
			expect(Profile.setStation(boosted, i) and Profile.setStation(twin, i), "own bar " .. i)
			local gb, gt = sessionOn(boosted, 0), sessionOn(twin)
			gb:step(0, "Start", nil, true, 1)
			gt:step(0, "Start", nil, true, 1)
			reps(gb, 0, 11)
			reps(gt, 0, 11)
			expectEqual(mark(boosted), mark(twin), "the same 11 reps before the offer, bar " .. i)
			local offer = gb:step(7, "Tick", nil, true, 1)
			expect(type(offer.bonus) == "table", "the server offers the bonus at 7 s, bar " .. i)
			local claimed, event = gb:step(7.1, "Bonus", offer.bonus.token, true, 1)
			expect(event == "Bonus" and claimed.xpBoost == 2 and mark(boosted) == mark(twin), "the claim itself grants nothing, bar " .. i)
			expect(claimed.xpGain == bar.xp and claimed.strengthGain == bar.strength and claimed.xpPerMinute == 40 * bar.xp, "the shown gains stay the bar's, bar " .. i)
			local x0 = totalXp(twin.gym)
			for n = 12, 21 do -- ten reps inside the 6 s
				local sb = gb:step(REP * n, "Tick", nil, true, 1)
				local st = gt:step(REP * n, "Tick", nil, true, 1)
				expect(sb.rep.boosted == true and st.rep.boosted == false, "boosted rep " .. n .. ", bar " .. i)
				expectEqual(sb.rep.strength, st.rep.strength, "the same Strength with and without the bonus, rep " .. n .. ", bar " .. i)
			end
			expectEqual(boosted.strength, twin.strength, "Strength: not doubled, bar " .. i)
			expectEqual(boosted.gym.carryS, twin.gym.carryS, "nor its carry, bar " .. i)
			expectEqual(totalXp(twin.gym) - x0, 4 * bar.xp, "ten plain reps = 4 kit reps of XP, bar " .. i)
			expectEqual(totalXp(boosted.gym) - x0, 8 * bar.xp, "ten boosted reps: exactly twice the XP, bar " .. i)
		end
	end)

	test("the carry (gym.carryS, gym.carryX, whole fifths 0..4) is kept over Stop / Start, a new session, a bar purchase, a save and a rejoin: the result equals uninterrupted training; a broken carry is refused, never replaced", function()
		local backend = Store.memoryBackend(JSON)
		local a = testStore({ backend = backend, jobId = "job-A" })
		local profile = a.load(77)
		expect(Profile.dock(profile, 0, 1, KOI), "a Koi")
		local twin = profileWith({ KOI }) -- the same reps in one go, no interruption at all
		local tg = sessionOn(twin)
		tg:step(0, "Start", nil, true, 1)
		reps(tg, 0, 3)
		-- Stop / Start between every rep
		local gym = sessionOn(profile)
		gym:step(0, "Start", nil, true, 1)
		gym:step(0.6, "Tick", nil, true, 1)
		expect(profile.gym.carryS == 2 and profile.strength == 0, "one rep: 2 fifths carried")
		gym:step(0.7, "Stop", nil, true, 1)
		gym:step(5, "Start", nil, true, 1)
		gym:step(5.6, "Tick", nil, true, 1)
		expect(profile.gym.carryS == 4 and profile.strength == 0, "Stop / Start kept them: 4 fifths")
		gym:step(5.7, "Stop", nil, true, 1)
		-- a new session object (what GymServer makes after the profile was held or the player came back)
		gym = sessionOn(profile)
		gym:step(0, "Start", nil, true, 1)
		gym:step(0.6, "Tick", nil, true, 1)
		expectEqual(mark(profile), "1/1/1/12/1/0", "a new session kept them: 6 fifths = 1 Strength and 1 carried")
		expectEqual(mark(profile), mark(twin), "= three reps without a pause")
		gym:step(0.7, "Stop", nil, true, 1)
		-- a purchase
		profile.coins, twin.coins = "250", "250"
		local quote = gym:step(1, "Quote", nil, true, 1)
		expect(gym:step(2, "Buy", quote.quote, true, 1).purchased, "Coral Cove bought")
		expectEqual(mark(profile), "1/2/1/12/1/0", "the purchase kept the carry (and gave nothing)")
		expect(Profile.setStation(twin, 2), "the twin owns it too")
		twin.coins = "0"
		gym:step(3, "Start", nil, true, 1)
		reps(gym, 3, 2)
		tg:step(10, "Stop", nil, true, 1)
		tg:step(11, "Start", nil, true, 1)
		reps(tg, 11, 2)
		expectEqual(mark(profile), "2/2/1/23/4/1", "2 reps on Coral Cove: 1 + 8 fifths of Strength, 56 fifths of XP")
		expectEqual(mark(profile), mark(twin), "= the twin")
		-- a save and a rejoin on another server
		expectEqual(a.release(77), true, "leave: saved")
		local doc = backend.docs.u_77
		expect(doc.data.gym.carryS == 4 and doc.data.gym.carryX == 1, "the stored gym has carryS 4 and carryX 1")
		expect(doc.data.gym.barId == 2 and doc.data.gym.level == 1 and doc.data.gym.xp == 23 and doc.data.strength == 2, "next to bar, level, XP and Strength")
		local b = testStore({ backend = backend, jobId = "job-B" })
		local back = b.load(77)
		expect(back ~= profile, "a new table")
		expectEqual(mark(back), "2/2/1/23/4/1", "everything came back, the carry included")
		expectEqual(GymSession.initialize(Profile.gymView(back)), false, "the saved gym is valid and is not re-initialised")
		local snap = Profile.snapshot(back, 0)
		expect(snap.gym.carryS == 4 and snap.gym.carryX == 1 and snap.gym.pace.num == 2 and snap.gym.pace.den == 5, "the snapshot shows it")
		local gb = sessionOn(back)
		gb:step(0, "Start", nil, true, 1)
		local state = reps(gb, 0, 1)
		reps(tg, 11 + 2 * REP, 1)
		expect(state.rep.strength == 1 and state.rep.xp == 5, "the first rep after the rejoin uses the carry: 8 fifths = +1 Strength, 29 fifths = +5 XP")
		expectEqual(mark(back), "3/2/1/28/3/4", "after the rejoin")
		expectEqual(mark(back), mark(twin), "= six uninterrupted reps")
		-- a missing carry is 0 (a save from before phase 12)
		local old = JSON.decode(JSON.encode(back))
		old.gym.carryS, old.gym.carryX = nil, nil
		local restored = Profile.restore(old, 0)
		expect(restored.gym.carryS == 0 and restored.gym.carryX == 0 and restored.gym.xp == 28 and restored.strength == 3, "no carry in the save: 0, everything else as saved")
		-- a carry this build cannot vouch for: the load is refused, the save is never rewritten
		for label, bad in pairs({ five = 5, negative = -1, fraction = 1.5, text = "2", flag = true }) do
			for _, field in ipairs({ "carryS", "carryX" }) do
				local broken = Profile.new(0)
				broken.gym[field] = bad
				expect(not pcall(GymSession.initialize, Profile.gymView(broken)), "GymSession refuses " .. field .. " = " .. label)
				expect(not pcall(GymSession.new, Profile.gymView(broken), function()
					return "x"
				end), "no session on it: " .. field .. " = " .. label)
				expect(not pcall(Profile.restore, JSON.decode(JSON.encode(broken)), 0), "Profile.restore refuses " .. field .. " = " .. label)
			end
		end
		local kept = Profile.new(0)
		kept.coins = "4242"
		kept.gym.carryS = 9
		backend.docs.u_78 = JSON.decode(JSON.encode({ version = Store.VERSION, rev = 2, savedAt = 0, data = kept }))
		local c, _, warnings = testStore({ backend = backend, jobId = "job-C" })
		local played, mode, reason = c.load(78)
		expect(mode == "session" and reason == "Unreadable", "a save with a broken carry: the player plays this session unsaved")
		expect(played.gym.carryS == 0 and played.coins == "0", "on a new profile")
		expect(backend.docs.u_78.data.gym.carryS == 9 and backend.docs.u_78.data.coins == "4242", "the stored save is untouched")
		expectEqual(c.save(78), false, "and nothing is ever written over it")
		expect(#warnings >= 1, "the Store said so")
	end)

	test("migration: a schema-4 save keeps its bar, its level and the raw XP inside the level exactly (the new threshold is never below the old one); no refund, no second grant; the carry starts at 0", function()
		-- a schema-4 save exactly as the data store hands it back (phase 11: no carry in the gym)
		local function schema4(barId, level, xp, extra)
			local data = Profile.new(0)
			data.schema = 4
			data.strength = 4321
			data.coins = "987654321"
			data.firstDockDone = true
			data.gym = { schema = 1, barId = barId, level = level, xp = xp }
			for key, value in pairs(extra or {}) do
				data[key] = value
			end
			return JSON.decode(JSON.encode(data))
		end
		local rows = {
			{ 1, 1, 0 }, { 1, 1, 119 }, { 2, 2, 199 }, { 3, 7, 599 }, { 4, 8, 679 }, { 6, 21, 1719 },
			{ 9, 16, 4 }, { 12, 100, 8039 }, { 15, 1000, 80039 }, { 15, 123456, 9876519 },
		}
		for _, row in ipairs(rows) do
			local barId, level, xp = row[1], row[2], row[3]
			local label = " (bar " .. barId .. ", level " .. level .. ", " .. xp .. " XP)"
			local oldNeeded = 120 + 80 * (level - 1)
			expect(xp < oldNeeded, "a valid phase 11 save" .. label)
			expect(Strength.needed(level) >= oldNeeded, "the new threshold is not below the old one" .. label)
			-- Profile.migrate (the Store's versioned hook runs it)
			local data = schema4(barId, level, xp)
			Profile.migrate(data)
			expectEqual(data.schema, Profile.SCHEMA, "migrated to the current schema" .. label)
			expect(data.gym.schema == 1 and data.gym.barId == barId and data.gym.level == level and data.gym.xp == xp, "migrate: bar, level and raw XP exactly" .. label)
			expect((data.gym.carryS or 0) == 0 and (data.gym.carryX or 0) == 0, "migrate: no carry is invented" .. label)
			expect(data.strength == 4321 and data.coins == "987654321", "migrate: Strength and wallet untouched: no refund" .. label)
			Profile.migrate(data)
			expect(data.gym.barId == barId and data.gym.level == level and data.gym.xp == xp, "migrate twice: the same" .. label)
			-- Profile.restore of the raw schema-4 save
			local raw = schema4(barId, level, xp)
			local p = Profile.restore(raw, 0)
			expectEqual(p.schema, Profile.SCHEMA, "restore: the current schema" .. label)
			expectEqual(mark(p), table.concat({ 4321, barId, level, xp, 0, 0 }, "/"), "restore: Strength, bar, level and raw XP exactly, carry 0" .. label)
			expectEqual(p.coins, "987654321", "restore: the wallet to the digit" .. label)
			expect(raw.schema == 4 and raw.gym.carryS == nil, "the caller's table is not changed" .. label)
			expectEqual(GymSession.initialize(Profile.gymView(p)), false, "valid, and not initialised a second time" .. label)
			local snap = Profile.snapshot(p, 0)
			expect(snap.gym.barId == barId and snap.gym.level == level and snap.gym.xp == xp and snap.gym.needed == Strength.needed(level), "the snapshot: the same level and XP against the new threshold" .. label)
			expect(snap.station.level == barId and snap.station.gain == BARS[barId].strength and snap.station.xp == BARS[barId].xp, "the owned bar with the kit's gains" .. label)
			-- the first rep afterwards: 2/5 of the kit rep from that exact place, no level skipped
			local gym = sessionOn(p)
			gym:step(0, "Start", nil, true, 1)
			local state = reps(gym, 0, 1)
			local dx = math.floor(BARS[barId].xp * 2 / 5)
			local wantLevel, wantXp = level, xp + dx
			while wantXp >= Strength.needed(wantLevel) do
				wantXp = wantXp - Strength.needed(wantLevel)
				wantLevel = wantLevel + 1
			end
			expect(state.rep.xp == dx and state.level == wantLevel and state.xp == wantXp, "the next rep goes on from there" .. label)
			expectEqual(state.strength, 4321 + math.floor(BARS[barId].strength * 2 / 5), "and Strength too" .. label)
		end
		-- through the Store: a version 4 document is loaded, saved as the current version, and comes back the same
		local backend = Store.memoryBackend(JSON)
		backend.docs.u_9 = JSON.decode(JSON.encode({ version = 4, rev = 5, savedAt = 0, data = schema4(6, 21, 1719, { stationLevel = 3 }) }))
		local a = testStore({ backend = backend, jobId = "job-A" })
		local one, mode = a.load(9)
		expectEqual(mode, "datastore", "loaded from the store")
		expectEqual(mark(one), "4321/6/21/1719/0/0", "bar 6, level 21, 1,719 XP: exactly as saved (the legacy stationLevel 3 is no second grant)")
		expectEqual(one.coins, "987654321", "the wallet: no refund of the bar under the new prices")
		expectEqual(Profile.snapshot(one, 0).gym.needed, 2504, "the meter now reads 1,719 / 2,504 (it was 1,719 / 1,720)")
		expectEqual(backend.docs.u_9.version, 4, "loading alone changes nothing in the store")
		expectEqual(a.save(9), true, "first save")
		local doc = backend.docs.u_9
		expect(doc.version == Store.VERSION and doc.data.schema == Profile.SCHEMA, "saved as the current version")
		expect(doc.data.gym.barId == 6 and doc.data.gym.level == 21 and doc.data.gym.xp == 1719 and doc.data.gym.carryS == 0 and doc.data.gym.carryX == 0, "with the same gym and a carry of 0")
		expect(doc.data.coins == "987654321" and doc.data.strength == 4321, "the same wallet and Strength")
		expectEqual(a.release(9), true, "leave")
		local b = testStore({ backend = backend, jobId = "job-B" })
		expectEqual(mark(b.load(9)), "4321/6/21/1719/0/0", "a second load changes nothing")
	end)

	test("the fields the client reads keep their meaning: gains per kit rep (x workout) in the gym state and the snapshot, the rep event carries the whole amounts of that rep; new exact helpers: per-minute figures, pace, carry; reps-to counts are exact in the server's reps", function()
		local OLD_STATE = { "barId", "barName", "xp", "level", "needed", "strength", "reach", "strengthGain", "xpGain", "cashLabel", "active",
			"nextName", "nextCostLabel", "affordable", "auto", "repSeconds", "reps", "nextStrengthGain", "nextXpGain", "boostLeft", "boostSeconds", "xpBoost" }
		local NEW_STATE = { "pace", "strengthPerMinute", "xpPerMinute", "nextStrengthPerMinute", "nextXpPerMinute", "carryS", "carryX", "kitRepSeconds" }
		local OLD_GYM = { "barId", "barName", "level", "xp", "needed", "strengthGain", "xpGain", "next" }
		for i = 1, 14 do
			local bar, nextBar = BARS[i], BARS[i + 1]
			for mult = 1, 2 do
				local profile = profileWith({ KOI })
				expect(Profile.setStation(profile, i), "own bar " .. i)
				expect(Profile.setPass(profile, 0, "strong", mult == 2), "pass")
				local label = " (bar " .. i .. " x" .. mult .. ")"
				local gym = sessionOn(profile)
				local state = gym:step(0, "Start", nil, true, mult)
				for _, key in ipairs(OLD_STATE) do
					expect(state[key] ~= nil, "the state still has " .. key .. label)
				end
				for _, key in ipairs(NEW_STATE) do
					expect(state[key] ~= nil, "the state has the new " .. key .. label)
				end
				expect(state.strengthGain == bar.strength * mult and state.xpGain == bar.xp * mult, "strengthGain / xpGain: the bar's kit value x workout" .. label)
				expect(state.nextStrengthGain == nextBar.strength * mult and state.nextXpGain == nextBar.xp * mult, "nextStrengthGain / nextXpGain likewise" .. label)
				expect(state.strengthPerMinute == 40 * bar.strength * mult and state.xpPerMinute == 40 * bar.xp * mult, "per minute: 40 kit reps" .. label)
				expect(state.nextStrengthPerMinute == 40 * nextBar.strength * mult and state.nextXpPerMinute == 40 * nextBar.xp * mult, "the next bar per minute" .. label)
				expect(state.pace.num == 2 and state.pace.den == 5 and state.repSeconds == 0.6 and state.kitRepSeconds == 1.5, "pace 2/5, 0.6 s, 1.5 s" .. label)
				expect(state.nextName == nextBar.name and state.nextCostLabel == "$" .. BigCash.short(nextBar.price), "the next bar's name and price label" .. label)
				-- one real minute: 100 reps give exactly the per-minute figures; every rep event is whole and adds up
				local sumS, sumX = 0, 0
				local last
				for n = 1, 100 do
					last = gym:step(REP * n, "Tick", nil, true, mult)
					expect(last.rep.strength % 1 == 0 and last.rep.xp % 1 == 0 and last.rep.strength >= 0 and last.rep.xp >= 0, "whole amounts on rep " .. n .. label)
					sumS, sumX = sumS + last.rep.strength, sumX + last.rep.xp
				end
				expect(sumS == state.strengthPerMinute and sumX == state.xpPerMinute, "100 reps (60 s) = the per-minute figures" .. label)
				expect(profile.strength == sumS and totalXp(profile.gym) == sumX, "and the profile holds exactly that" .. label)
				expect(last.strengthGain == state.strengthGain and last.xpGain == state.xpGain, "the shown gains do not move while training" .. label)
				-- the snapshot
				local snap = Profile.snapshot(profile, 0)
				for _, key in ipairs(OLD_GYM) do
					expect(snap.gym[key] ~= nil, "snapshot.gym still has " .. key .. label)
				end
				expect(snap.gym.strengthGain == state.strengthGain and snap.gym.xpGain == state.xpGain, "snapshot.gym gains = the state's" .. label)
				expect(snap.gym.strengthPerMinute == state.strengthPerMinute and snap.gym.xpPerMinute == state.xpPerMinute, "snapshot.gym per minute" .. label)
				expect(snap.gym.nextStrengthPerMinute == state.nextStrengthPerMinute and snap.gym.nextXpPerMinute == state.nextXpPerMinute, "snapshot.gym next per minute" .. label)
				expect(snap.gym.next.strength == state.nextStrengthGain and snap.gym.next.xp == state.nextXpGain and snap.gym.next.price == nextBar.price, "snapshot.gym.next" .. label)
				expect(snap.gym.next.strengthPerMinute == state.nextStrengthPerMinute and snap.gym.next.xpPerMinute == state.nextXpPerMinute, "snapshot.gym.next per minute" .. label)
				expect(snap.gym.pace.num == 2 and snap.gym.pace.den == 5 and snap.gym.repSeconds == 0.6 and snap.gym.kitRepSeconds == 1.5, "snapshot.gym pace" .. label)
				expect(snap.rig.gain == state.strengthGain and snap.station.gain == state.strengthGain and snap.station.xp == state.xpGain and snap.xpPerRep == state.strengthGain, "rig.gain / station.gain / station.xp / xpPerRep: per kit rep" .. label)
				expect(snap.nextStation.strength == state.nextStrengthGain and snap.nextStation.xp == state.nextXpGain and snap.nextRig.price == nextBar.price, "nextStation / nextRig" .. label)
			end
		end
		-- reps-to counts (snapshot.repsToGate, nextZone.reps, the pier sign): exact in the server's reps, the carry included
		for _, i in ipairs({ 1, 2, 4, 6, 15 }) do
			for mult = 1, 2 do
				for carry = 0, 4 do
					for _, need in ipairs({ 1, 2, 3, 7, 60, 1000 }) do
						local profile = Profile.new(0)
						expect(Profile.setStation(profile, i) and Profile.setPass(profile, 0, "strong", mult == 2), "bar and pass")
						expect(Profile.setStrength(profile, 500), "Strength 500")
						profile.gym.carryS = carry
						local told = Profile.repsToStrength(profile, 500 + need)
						local s, level, xp, carryS, carryX = 500, 1, 0, carry, 0
						local n = 0
						while s < 500 + need do
							s, level, xp, carryS, carryX = Strength.paced(s, level, xp, i, mult, nil, carryS, carryX)
							n = n + 1
						end
						expectEqual(told, n, "reps to +" .. need .. " Strength on bar " .. i .. " x" .. mult .. " with " .. carry .. " fifths carried")
					end
				end
			end
		end
		local fresh = Profile.new(0)
		expect(Profile.repsToStrength(fresh, 0) == 0 and Profile.repsToStrength(fresh, 25) == 63 and Profile.repsToLevel(fresh) == 63, "the free bar: 63 reps to 25 Strength")
		expect(Profile.nextZone(fresh).reps == 63 and Profile.snapshot(fresh, 0).repsToGate == 63, "nextZone.reps and repsToGate say the same")
	end)
end
