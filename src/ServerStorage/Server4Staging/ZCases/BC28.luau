--!nonstrict
-- SERVER-BC working tool (Edit mode only, NOT part of the game): the integration cases of phase 28
-- (the owner's Beyond Cosmic kit: ten biomes 13..22, 90 species, ten permanent baits). A child of
-- ZCases: ZCases calls the function below with its `cases` table and its helpers.
--   280  module checks: the 22 depth starts (D-1 / D / D+1 of every new threshold, 999,999 /
--        1,000,000 / 9,999,999 / 10,000,000 / 12,345,678 m), the exact Progression.json rates and bait
--        prices, the luck routes (36.75, 99, 100 fixed, AUTO = base, 1 in 495,000), the 54 joint
--        probabilities of every new biome sum to 100 %, the $840Dd example, Double Cash
--   281  all 77,760 Beyond Cosmic trait payouts (90 species x 6 rarities x 4 sizes x 4 mutations x
--        9 yields) against an independent digit-string formula; never below the floor
--   282  historical copies (no map version = the original map, and map 2): a Cosmic copy at
--        1,500,000 m stays Cosmic (stage, rate, sale value, receipt), an old pending catch settles under
--        its own map, a save and a reload keep every field; a new catch there is Lanternwake, map 3
--   283  through the remotes on a fresh profile: a 500,000-Strength lift lands in Lanternwake (map 3,
--        poolSize 9, receipt), Lantern Mochi unlocks for purchase at 1,000,000 m (not before), one tap
--        buys it, a repeat tap costs nothing, a Perfect baited slam rolls at 36.75, the bait works on a
--        shallower slam (24.5 in the Kelp Forest), AUTO stays at the base, Crystal Pear stays locked
--   284  Cosmic ranks are bought with Cosmic Ocean unlocked at ANY deeper Strength (they were tied to the
--        last zone); never a gate for Lanternwake
return function(cases, h)
	local open, ready, zeros = h.open, h.ready, h.zeros
	local TIER = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
	local COEF = { Common = 1, Uncommon = 3, Rare = 8, Epic = 24, Legendary = 64, Secret = 250 }
	local HALF = { Standard = 2, Large = 3, Giant = 5, Colossal = 10 }
	local MUT = { Natural = 1, Gilded = 2, Prismatic = 4, Celestial = 10 }
	local YIELDS = { 100, 115, 130, 150, 175, 200, 250, 300, 400 }
	local STARTS = { 1000000, 2000000, 3000000, 4000000, 5000000, 6000000, 7000000, 8000000, 9000000, 10000000 }
	local NAMES = { "Lanternwake", "Glass Orchard", "Thunderhead Reef", "Honeycomb Hollow", "Moonlit Carnival", "Jade Dragon Pass", "Clockwork Gulf", "Ribbon Aurora", "Blooming Eclipse", "The Worldheart" }
	local BAITS = { { "lantern_mochi", 22.5 }, { "crystal_pear", 23 }, { "storm_waffle", 23.5 }, { "honey_dipper", 24 }, { "taffy_twist", 25 }, { "bamboo_bao", 25.5 }, { "cog_cookie", 26 }, { "aurora_pop", 26.5 }, { "rose_macaron", 27 }, { "heart_nectar", 28 } }

	-- an integer n times 10^k as a canonical digit string
	local function digits(n, k)
		assert(n >= 1 and n % 1 == 0 and k >= 0)
		return string.format("%.0f", n) .. string.rep("0", k)
	end
	-- the Common base of stage s (13..22): 10^(40 + 2 (s - 13))
	local function exponent(s)
		return 40 + 2 * (s - 13)
	end

	cases["280 phase 28: Beyond Cosmic module checks: 22 starts with D-1 / D / D+1 of every new threshold and 999,999 / 1,000,000 / 9,999,999 / 10,000,000 / 12,345,678 m; Progression.json rates and bait prices to the digit; luck 36.75 / 99 / 100 fixed / AUTO base; 1 in 495,000; the 54 joint probabilities sum to 100 % in every new biome; $840Dd and Double Cash"] = function(t)
		local w = open(t, { expansion = true })
		local Cash, Pools, LuckyOdds, CatchMath, BigCash, Catalog = w.Cash, w.Pools, w.LuckyOdds, w.CatchMath, w.Cash.BigCash, require(w.sandboxFolder.Catalog)
		local S = Cash.Strength
		t.equal(#S.depths, 22, "22 starts")
		t.equal(#Pools.zones, 22, "22 pools")
		local species = 0
		for _, zone in ipairs(Pools.zones) do
			species += #zone.all
		end
		t.equal(species, 198, "198 wild species")
		for i, d in ipairs(STARTS) do
			local s = 12 + i
			t.equal(S.depths[s], d, "start " .. s)
			t.equal(S.names[s], NAMES[i], "name " .. s)
			t.equal(Catalog.zones[s].depth, d, "Catalog.zones " .. s)
			for _, row in ipairs({ { d - 1, s - 1 }, { d, s }, { d + 1, s } }) do
				local m, want = row[1], row[2]
				t.equal(S.biome(m), want, m .. " m: biome")
				t.equal(Pools.at(m), want, m .. " m: DepthPools.at")
				local strength = math.ceil(m / 2)
				t.equal(Pools.confirm({ startStrength = strength, landedMeters = m }).biome, want, m .. " m: confirmed landing")
				t.equal(Cash.confirm(strength, m, want).biome, want, m .. " m: Cash.confirm with its stage")
				t.equal(Cash.confirm(strength, m, want == s and s - 1 or s), nil, m .. " m: a stale stage is refused")
			end
			t.equal(Cash.confirm(d / 2 - 1, d, s), nil, "D beyond 2 x Strength is refused: " .. d)
		end
		for _, row in ipairs({ { 999999, 12 }, { 1000000, 13 }, { 9999999, 21 }, { 10000000, 22 }, { 12345678, 22 }, { 2 ^ 52, 22 } }) do
			t.equal(S.biome(row[1]), row[2], string.format("%.0f m", row[1]))
		end
		-- a 1,000,000-Strength lift landing short at 1,999,999 m: Lanternwake (no fallback, no rounding up)
		local a = { kind = "Manual", startStrength = 1000000, landedMeters = 1999999, normalLuck = 2, perfect = false, serial = 1, specimenUid = 1, rollSeed = 77 }
		local f = CatchMath.resolve(a)
		t.check(f.stage == 13 and f.catchMeters == 1999999 and f.mapVersion == 3 and f.depthVersion == 2 and f.poolSize == 9, "1,999,999 m: a Lanternwake copy, map 3, 1 in 9")
		t.equal(Cash.stageOf(f.speciesId), 13, "a Lanternwake species")
		local r = CatchMath.receipt(f, a, 0)
		t.check(r.mapVersion == 3 and r.stage == 13 and r.biomeName == "Lanternwake" and r.minPerSecond == digits(1, 40), "its receipt")
		a.landedMeters = 2000000
		t.equal(CatchMath.resolve(a).stage, 14, "2,000,000 m: Glass Orchard")
		-- rates and prices (Balance/Progression.json)
		for s = 13, 22 do
			local zone = Pools.zones[s]
			t.equal(zone.floor, digits(1, exponent(s)), "floor " .. s)
			for _, tier in ipairs(TIER) do
				t.equal(zone.byTier[tier], digits(COEF[tier], exponent(s)), "rate " .. s .. " " .. tier)
			end
			local bait = w.BaitCatalog[s]
			t.check(bait.id == BAITS[s - 12][1] and bait.bonus == BAITS[s - 12][2] and bait.stage == s and bait.depth == STARTS[s - 12] and bait.zone == NAMES[s - 12], "bait " .. s)
			t.equal(bait.price, digits(64, exponent(s)), "bait price " .. s .. " = 64 x the Common")
			t.equal(bait.sheet, "frontier", "bait " .. s .. " is on the second sheet")
			t.equal(#Pools.pool(s, false), 9, "nine species with the expansion switch off too: " .. s)
		end
		t.equal(#w.BaitCatalog, 22, "22 baits")
		-- luck routes
		t.equal(LuckyOdds.BaitMultiplier(2, 22.5, true, false), 36.75, "Perfect Lantern Mochi from 2")
		local q = LuckyOdds.Bait(13, 2, 22.5, true, false)
		t.check(q.multiplier == 36.75 and q.rarity.total == 4 * 90000 + 40000 * 36.75, "quarter luck: x4 whole tickets (1,830,000)")
		t.equal(LuckyOdds.Bait(13, 2, 22.5, false, false).rarity.total, 2 * 90000 + 20000 * 24.5, "half luck keeps x2")
		t.equal(LuckyOdds.BaitMultiplier(5, 28, true, true), 99, "the strongest Heart Nectar stack")
		t.equal(LuckyOdds.Slam(22, 5, true, true).multiplier, 100, "a paid slam: exactly 100")
		t.equal(LuckyOdds.Slam(22, 2, false, false).multiplier, 2, "AUTO: the base")
		t.check(not pcall(LuckyOdds.BaitMultiplier, 2, 28.5, false, false), "nothing above +28")
		local p2 = LuckyOdds.Pool(22, 2)
		local secret = p2.rarity.outcomes[6]
		t.equal(p2.total * p2.rarity.total / secret.weight, 495000, "a specified Secret at 2x: 1 in 495,000")
		t.equal(p2.rarity.total / secret.weight, 55000, "any Secret at 2x: 1 in 55,000")
		-- the 54 joint probabilities of every new biome, at the game's luck values
		for s = 13, 22 do
			for _, luck in ipairs({ 2, 3, 5, 24.5, 36.75, 49, 73.5, 99, 100 }) do
				local pool = LuckyOdds.Pool(s, luck)
				local v = LuckyOdds.Variants(pool)
				local sum, weights = 0, 0
				for _, row in ipairs(v.outcomes) do
					sum += row.percent
					weights += row.weight
				end
				t.check(#v.outcomes == 54 and weights == v.total and v.total == 9 * pool.rarity.total and math.abs(sum - 100) < 1e-9, "54 pairs sum to 100 %: stage " .. s .. " luck " .. luck)
			end
		end
		-- the income example: Rare, Large, Prismatic Lanternwake at 175 % = $840Dd/s; Double Cash x2 once
		local copy = { speciesId = "109-Wickfin-Puff", uid = 1, size = "Large", mutation = "Prismatic", yieldPct = 175, catchMeters = 1000000, depthVersion = 2, mapVersion = 3, stage = 13, tierName = "Rare", tier = 3 }
		t.equal(Cash.recordRate(copy, 0), digits(84, 40), "$840Dd/s")
		t.equal(Cash.short(Cash.recordRate(copy, 0)), "$840Dd", "its label")
		t.equal(Cash.total({ copy }, 3, true), digits(168, 40), "Double Cash: $1.68Td/s (a Cosmic rank changes nothing here)")
		t.equal(Cash.rate("198-The-First-Leviathan", "Standard", "Natural", 0, 100, 10000000, "Common"), Cash.rate("190-Heartseed", "Standard", "Natural", 0, 100, 12345678, "Common"), "a tiny and an enormous species earn the same")
		w.close()
	end

	cases["281 phase 28: all 77,760 Beyond Cosmic trait payouts (90 species x 6 rarities x 4 sizes x 4 mutations x 9 yields) equal floor((N + 100) / 200) of N = tier base x half-size units x mutation x yield, as exact digit strings, at the biome entry and deeper; never below the floor"] = function(t)
		local w = open(t, { expansion = true })
		local Cash, Catalog = w.Cash, require(w.sandboxFolder.Catalog)
		local n, bad = 0, nil
		t.equal(#Catalog.frontier, 90, "90 rows")
		for _, row in ipairs(Catalog.frontier) do
			local s = row.stage
			local m = STARTS[s - 12] + (if s == 22 then 2345678 else 999999)
			for _, tier in ipairs(TIER) do
				for size, half in pairs(HALF) do
					for mutation, mult in pairs(MUT) do
						for _, pct in ipairs(YIELDS) do
							-- N = coef x 10^k x half x mult x pct; N / 200 is exact here (k >= 40): coef x half x mult x pct x 5 x 10^(k - 3)
							local want = digits(COEF[tier] * half * mult * pct * 5, exponent(s) - 3)
							local got = Cash.rate(row.id, size, mutation, 0, pct, STARTS[s - 12], tier)
							if got ~= want or Cash.rate(row.id, size, mutation, 3, pct, m, tier) ~= want then
								bad = bad or (row.id .. " " .. tier .. " " .. size .. " " .. mutation .. " " .. pct .. ": " .. tostring(got) .. " ~= " .. want)
							end
							n += 1
						end
					end
				end
			end
			task.wait()
		end
		t.check(bad == nil, tostring(bad))
		t.equal(n, 77760, "77,760 payouts")
		w.close()
	end

	cases["282 phase 28: historical copies keep their map: a Cosmic copy at 1,500,000 m with no map version (and one of map 2) stays Cosmic (stage, landing, rarity, rate, sale value, receipt), an old Expansion 01 Cosmic copy and a pre-phase-17 Cosmic copy too; an old pending catch settles under its own map; a save and a reload keep every field; a new catch at that depth is Lanternwake, map 3"] = function(t)
		local w = open(t, { store = "memory", expansion = true })
		local P, Cash, CatchMath, JSON, BigCash = w.Profile, w.Cash, w.CatchMath, t.H.JSON, w.Cash.BigCash
		local WOLF, KITSUNE, SOV = "69-Frostwing-Direwolf", "107-Prismtail-Kitsune", "72-Prismwake-Sovereign"
		local function v2(id, meters, tier, map, serial)
			return { speciesId = id, size = "Standard", mutation = "Natural", yieldPct = 100, catchMeters = meters, depthVersion = 2, mapVersion = map,
				stage = 12, tierName = tier, tier = table.find(TIER, tier), catchSerial = serial, oddsText = "1 in 13", variantWeight = 16000, variantTotal = 6 * 220000, multiplier = 2 }
		end
		local old = P.new(0)
		t.check(P.dock(old, 0, 1, WOLF, v2(WOLF, 1500000, "Rare", nil, 3)), "dock a map-less Cosmic Rare at 1,500,000 m")
		t.check(P.dock(old, 0, 2, WOLF, v2(WOLF, 1500000, "Secret", 2, 4)), "dock a map-2 Cosmic Secret at 1,500,000 m")
		local kit = v2(KITSUNE, 3200000, "Epic", nil, 5)
		kit.poolSize, kit.variantTotal = 9, 9 * 220000
		t.check(P.dock(old, 0, 3, KITSUNE, kit), "dock an Expansion 01 Cosmic Epic at 3,200,000 m")
		t.check(P.dock(old, 0, 4, SOV, { size = "Large", mutation = "Gilded", catchMeters = 2000000, yieldPct = 130 }), "a pre-phase-17 Cosmic copy (no version) at 2,000,000 m")
		local pending = v2(WOLF, 1300000, "Legendary", nil, 6)
		pending.uid = 99
		old.pendingCatch = pending
		old.strength, old.bestLanded = 700000, 1500000
		local data = JSON.decode(JSON.encode(old))
		local p = P.restore(data, 0)
		local want = {
			{ "Rare", nil }, { "Secret", 2 }, { "Epic", nil },
		}
		for i, row in ipairs(want) do
			local slot = p.slots[i]
			t.check(slot.depthVersion == 2 and slot.mapVersion == row[2] and slot.stage == 12 and slot.tierName == row[1], "slot " .. i .. ": v2, its own map, Cosmic, its rarity")
			t.equal(slot.catchMeters, data.slots[i].catchMeters, "slot " .. i .. ": the landing as saved")
			t.equal(P.slotRate(p, i), Cash.baseFor(slot.speciesId, row[1]), "slot " .. i .. ": the Cosmic rate of its rarity")
			t.equal(P.sellValue(p, i), BigCash.mulSmall(Cash.baseFor(slot.speciesId, row[1]), 20), "slot " .. i .. ": sells for 20 s of it")
			t.check(slot.catchSerial ~= nil and slot.oddsText == "1 in 13" and slot.multiplier == 2, "slot " .. i .. ": the saved caption and luck")
		end
		local legacy = p.slots[4]
		t.check(legacy.depthVersion == nil and legacy.catchMeters == 2000000 and legacy.tierName == "Secret" and legacy.yieldPct == 130, "the legacy copy keeps its landing, label and roll")
		t.check(P.slotRate(p, 4) == digits(4875, 35), "Sovereign $125Ud x 1.5 x 2 x 1.3 = $487.5Ud")
		t.check(p.pendingCatch.mapVersion == nil and p.pendingCatch.depthVersion == 2 and p.pendingCatch.catchMeters == 1300000 and p.pendingCatch.stage == 12, "the old pending catch, as saved")
		-- the receipt of an archived copy reads its own map (an old receipt replays without a reroll)
		local slot1 = p.slots[1]
		local r = CatchMath.receipt(slot1, { startStrength = 750000, landedMeters = 1500000, serial = 3 }, 0)
		t.check(r.stage == 12 and r.biomeName == "Cosmic Ocean" and r.mapVersion == nil and r.cashPerSecond == Cash.baseFor(WOLF, "Rare") and r.minPerSecond == digits(5, 35), "its receipt: Cosmic, the Cosmic floor")
		local current = table.clone(slot1)
		current.mapVersion = 3
		t.check(not pcall(CatchMath.receipt, current, { startStrength = 750000, landedMeters = 1500000, serial = 3 }, 0), "the same copy claimed on the current map is refused")
		t.equal(Cash.validMeters(WOLF, 1500000, nil), true, "map-less Cosmic at 1,500,000 m is valid")
		t.equal(Cash.validMeters(WOLF, 1500000, 3), false, "... but not on map 3")
		t.equal(Cash.validMeters(WOLF, 999999, 3), true, "map 3 Cosmic ends at 999,999 m")
		t.equal(Cash.validMeters("109-Wickfin-Puff", 999999, 3), false, "Lanternwake starts at 1,000,000 m")
		-- the pending catch settles under its own map
		local kind = P.settlePending(p, 1)
		t.check(kind ~= nil and p.pendingCatch == nil, "settled: " .. tostring(kind))
		local docked = p.slots[5]
		t.check(docked and docked.speciesId == WOLF and docked.mapVersion == nil and docked.stage == 12 and docked.catchMeters == 1300000 and docked.tierName == "Legendary", "docked as a Cosmic Legendary at 1,300,000 m (its original map)")
		t.equal(P.slotRate(p, 5), Cash.baseFor(WOLF, "Legendary"), "its Cosmic rate")
		-- a save and a reload
		local again = P.restore(JSON.decode(JSON.encode(p)), 0)
		for i = 1, 5 do
			local a, b = p.slots[i], again.slots[i]
			t.check(a.speciesId == b.speciesId and a.mapVersion == b.mapVersion and a.depthVersion == b.depthVersion and a.catchMeters == b.catchMeters and a.tierName == b.tierName and a.yieldPct == b.yieldPct and P.slotRate(again, i) == P.slotRate(p, i), "reloaded slot " .. i)
		end
		-- a new catch at that depth through the remotes: Lanternwake, map 3
		local pl = ready(w, 51)
		w.fire("Preview", pl, "strength", 750000)
		w.lift(pl, 2, 0.5)
		local res = w.last("Result", pl)
		t.check(res ~= nil and res.stage == 13 and res.zoneIndex == 13 and res.mapVersion == 3 and res.catchMeters == 1500000 and res.poolSize == 9, "a new catch at 1,500,000 m: Lanternwake, map 3, 1 in 9")
		t.check(res.receipt ~= nil and res.receipt.mapVersion == 3 and res.receipt.stage == 13, "its receipt says map 3")
		w.close()
	end

	cases["283 phase 28: a fresh profile through the remotes: 500,000 Strength lands at 1,000,000 m in Lanternwake; Lantern Mochi is for sale from that landing on (not at 999,999 m), one tap buys and equips it, a repeat tap costs nothing; a Perfect baited slam rolls at 36.75 with the bait on the receipt; on a shallower slam it adds its bonus (24.5); AUTO stays at the base; Crystal Pear stays locked; a rejoin keeps it"] = function(t)
		local w = open(t, { store = "memory", expansion = true })
		local MOCHI = "640000000000000000000000000000000000000000"
		local p = ready(w, 61)
		w.fire("Preview", p, "strength", 499999) -- 999,998 m: still the Cosmic Ocean
		w.lift(p, 2, 0.5)
		local r1 = w.last("Result", p)
		t.check(r1 and r1.stage == 12 and r1.catchMeters == 999998 and r1.mapVersion == 3, "999,998 m: Cosmic Ocean, map 3")
		w.decide(p, "Release")
		w.fire("Preview", p, "coins", MOCHI)
		local read = w.market(p, "read")
		t.check(read and read.items[13].unlocked == false and read.items[12].unlocked == true and #read.items == 22, "Lantern Mochi is locked below 1,000,000 m")
		t.equal(select(2, w.market(p, "buy", "lantern_mochi", MOCHI)), "Locked", "a locked bait cannot be bought")
		w.fire("Preview", p, "strength", 500000)
		w.lift(p, 3, 0.5)
		local r2 = w.last("Result", p)
		t.check(r2 and r2.stage == 13 and r2.zoneName == "Lanternwake" and r2.catchMeters == 1000000 and r2.poolSize == 9 and r2.mapVersion == 3, "1,000,000 m: Lanternwake")
		t.check(w.Cash.stageOf(r2.speciesId) == 13 and r2.number >= 109 and r2.number <= 117, "a Lanternwake species (109..117)")
		w.decide(p, "Release")
		read = w.market(p, "read")
		t.check(read.bestLandedMeters == 1000000 and read.items[13].unlocked == true and read.items[14].unlocked == false and read.items[13].sheet == "frontier", "Lantern Mochi unlocked by the landing; Crystal Pear not")
		local coins = w.LiftService.getProfile(p).coins
		local bought = w.market(p, "buy", "lantern_mochi", MOCHI)
		t.check(bought and bought.equipped == "lantern_mochi" and bought.owned.lantern_mochi, "one tap buys and equips")
		local after = w.LiftService.getProfile(p).coins
		t.equal(w.Cash.BigCash.sub(coins, after), MOCHI, "exactly $640Dd debited")
		local repeatTap = w.market(p, "buy", "lantern_mochi", MOCHI)
		t.check(repeatTap and w.LiftService.getProfile(p).coins == after, "a repeat tap debits nothing")
		t.equal(select(2, w.market(p, "buy", "crystal_pear", "64" .. string.rep("0", 42))), "Locked", "Crystal Pear stays locked")
		-- a Perfect baited slam (hold 1.0 s)
		w.lift(p, 4, 1.0)
		local r3 = w.last("Result", p)
		t.check(r3 and r3.perfect == true and r3.luck == 36.75 and r3.baitId == "lantern_mochi" and r3.stage == 13, "Perfect + Lantern Mochi from 2: 36.75 (" .. tostring(r3 and r3.luck) .. ")")
		t.check(r3.receipt and r3.receipt.visualBaitId == "lantern_mochi" and r3.receipt.mapVersion == 3, "the receipt names the bait applied")
		t.equal(r3.variantTotal, 9 * (4 * 90000 + 40000 * 36.75), "the quarter-luck tickets (x4)")
		w.decide(p, "Release")
		-- a shallower slam with the deep bait
		w.fire("Preview", p, "strength", 100) -- 200 m: the Kelp Forest
		w.lift(p, 5, 0.5)
		local r4 = w.last("Result", p)
		t.check(r4 and r4.stage == 3 and r4.luck == 24.5 and r4.baitId == "lantern_mochi" and r4.lureId == "lantern_mochi", "a shallow slam keeps the bait: 2 + 22.5 = 24.5 (" .. tostring(r4 and r4.luck) .. ")")
		w.decide(p, "Release")
		w.leave(p)
		local backend = w.backend
		w.close()
		local w2 = open(t, { store = "memory", backend = backend, expansion = true })
		local q = w2.join(61)
		local again = w2.market(q, "read")
		t.check(again and again.owned.lantern_mochi and again.equipped == "lantern_mochi" and again.bestLandedMeters == 1000000, "a rejoin keeps the bait, the selection and the record")
		w2.close()
	end

	cases["284 phase 28: a Cosmic rank needs Cosmic Ocean unlocked and the recorded landing, at any deeper Strength too (it used to require the LAST zone); the depth record, not the rank, unlocks Lanternwake's bait"] = function(t)
		local w = open(t, {})
		local P = w.Profile
		local profile = P.new(0)
		t.check(P.setStrength(profile, 1000000) and P.recordLanding(profile, 2000000), "Strength 1,000,000, landed at 2,000,000 m")
		t.equal(P.unlocked(profile), 14, "Glass Orchard")
		local info = P.cosmicInfo(profile, "0")
		if info.enabled then
			t.check(info.next and info.next.depthOk == true, "the first rank: depthOk at Glass Orchard")
			profile.coins = w.Income.cosmicCost[1]
			local ok, why = P.buyCosmic(profile, 0)
			t.check(ok, "rank 1 bought: " .. tostring(why))
		end
		local shallow = P.new(0)
		t.check(P.setStrength(shallow, 249999) and P.recordLanding(shallow, 800000), "one Strength short of Cosmic Ocean")
		if P.cosmicInfo(shallow, "0").enabled then
			shallow.coins = w.Income.cosmicCost[1]
			t.equal(select(2, P.buyCosmic(shallow, 0)), "NeedDepth", "Cosmic Ocean is not unlocked")
		end
		w.close()
	end
end
