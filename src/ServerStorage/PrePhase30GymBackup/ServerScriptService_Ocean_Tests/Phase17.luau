--!nonstrict
-- LIFT THE OCEAN! / self-tests, part ten (phase 17, the owner's Bait-and-Fish kit): INDEPENDENT FISH
-- RARITY. The kit's own QA ported to the game's modules and ids:
--   QA/Matrix.luau   21,888 exact endpoint catches (8 routes, 19 depth bands, all 432 species x rarity
--                    pairs, the first and the last ticket of every rarity), the 72 old species rates
--                    under both legacy save shapes, mixed-tier copies, best slots, saved totals
--   QA/Routes.luau   Manual / AUTO / 100x, replay by seed, the tutorial gift, equip-best per uid
--   QA/Invalid.luau  missing, stale or impossible landings, mismatched saves and receipts, the
--                    starter guard, Pearl separation, the high-depth cap, individual yields
--   QA/Adapter.luau  (second half) all 432 catch captions and receipts
-- and the phase's own rules on the profile: the schema 5 -> 6 migration (sparse and prefilled bags,
-- old copies keep their historical rate, repeated), the saved v2 copy through every money path.
-- (The bait shop half of the kit's QA: Tests.Phase9. The same rules through the remotes: ZCases.Fish17.)
-- A child of the Tests module: Tests.run() calls the function below with its `test` and helpers.
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, CatchMath, Cash, BigCash, LuckyOdds = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.BigCash, ctx.LuckyOdds
	local Profile, Store = ctx.Profile, ctx.Store
	local T, ZONES, KOI = ctx.T, ctx.ZONES, ctx.KOI
	local testStore, JSON = ctx.testStore, ctx.JSON
	local Income, Pools = Cash.Income, Cash.Pools
	local NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
	local WEIGHTS = { 66000, 24000, 8000, 1800, 199, 1 }
	local CAT, STAG = "13-Jade-Whiskercat", "18-Wildtide-Stag"
	-- (phase 20) the expansion switch of this sandbox: N equally likely species per biome (6 off, 9 on;
	-- with it on, the Matrix below is the pack's 32,832 endpoint catches over all 648 pairs)
	local ON = Config.expansionEnabled()
	local N = if ON then 9 else 6
	local function roster(stage)
		return Pools.pool(stage, ON)
	end

	local function rejects(label, fn, ...)
		expect(not pcall(fn, ...), label .. ": expected a rejection")
	end
	-- a generator that hands out fixed tickets: species, rarity, then (size, mutation, yield) = `small`
	local function fixed(speciesTicket, rarityTicket, small, counter)
		return function(_seed, chances)
			local calls = 0
			return { NextInteger = function(_, low, high)
				calls += 1
				if counter then
					counter.calls = calls
				end
				if calls == 1 then
					assert(low == 1 and high == chances.total and (high == N or high == 9), "the first draw is the species: 1..6 (1..9 with the expansion or in a Beyond Cosmic biome)")
					return speciesTicket
				elseif calls == 2 then
					assert(low == 1 and high == chances.rarity.total, "the second draw is the rarity: 1..total")
					return rarityTicket == "last" and high or rarityTicket
				end
				assert(low == 1 and high == 10000, "then the kit's three specimen tickets")
				return small == "last" and high or (small or 1)
			end }
		end
	end
	local lowest = fixed(1, 1, 1)
	local highest = fixed(N, "last", "last")

	test("kit QA (Matrix): 21,888 exact endpoint catches: 8 routes x 19 depth bands x all 432 species and rarity pairs x the first and the last ticket of every rarity x both ends of the band; two independent draws, exact weights, rate, minimum and caption", function()
		local routes = {
			{ "Manual", 2, false, false, 0, 2 }, { "Manual", 5, true, false, 0, 7.5 },
			{ "Auto", 5, true, false, 0, 5 }, { "Charge", 2, false, false, 0, 100 },
			{ "Bait", 2, false, false, 3, 5 }, { "Bait", 2, false, true, 0, 4 },
			{ "Bait", 2, false, true, 22, 48 }, { "Bait", 5, true, true, 22, 81 },
		}
		local n, groups, seen = 0, 0, {}
		local skipped = 0 -- (phase 29) paid-slam pairs below Epic have no tickets: nothing to catch there
		local counter = {}
		for stage, zone in ipairs(Pools.zones) do
			if stage > 12 then
				break -- (phase 28) the ORIGINAL twelve pools, exactly as before (Cosmic now ends at 999,999 m)
			end
			local first = zone.start
			local cap = (Pools.zones[stage + 1] or { start = 3200001 }).start - 1
			for _, fish in ipairs(roster(stage)) do
				expect(fish.tier == nil and fish.base == nil and not seen[fish.id], "a species has no rarity and no rate of its own")
				seen[fish.id] = true
			end
			for band = 0, (stage == 11 and 7 or 0) do
				local lo = first + 50000 * band
				local hi = if stage == 11 then first + 50000 * band + 49999 else cap
				groups += 1
				for _, route in ipairs(routes) do
					local mode, luck, perfect, feast, bonus, target = table.unpack(route)
					local food = mode == "Bait"
					local pool = if food then LuckyOdds.Bait(stage, luck, bonus, perfect, feast)
						else LuckyOdds.Slam(stage, luck, mode == "Manual" and perfect, mode == "Charge")
					local paid = mode == "Charge" -- (phase 29) a paid 100x slam: Epic or better only
					local expectedTotal = if paid then 4000 * target else 180000 + 20000 * target
					expect(pool.total == N and #pool.outcomes == N and pool.multiplier == target, mode .. ": six (nine) species, luck " .. target)
					expectEqual(pool.rarity.total, expectedTotal, mode .. ": rarity tickets")
					local expanded = LuckyOdds.Variants(pool)
					local byId, total = {}, 0
					for _, v in ipairs(expanded.outcomes) do
						byId[v.id] = (byId[v.id] or 0) + v.weight
						total += v.weight
					end
					expect(#expanded.outcomes == 6 * N and expanded.total == total and total == N * expectedTotal, "36 (54) pairs add up")
					for ix, entry in ipairs(roster(stage)) do
						local id = Cash.catalogId[entry.id]
						expect(byId[id] == expectedTotal and pool.outcomes[ix].weight == 1 and pool.outcomes[ix].id == id, "equal species odds: " .. id)
						local weightSoFar = 0
						for j, tier in ipairs(NAMES) do
							local w = if paid and j < LuckyOdds.PAID_FLOOR then 0 else 2 * WEIGHTS[j] * (if j < 3 then 1 else target)
							if w == 0 then
								expectEqual(pool.rarity.outcomes[j].weight, 0, tier .. " has no tickets on a paid slam")
								skipped += 4
							end
							for _, ticket in ipairs(if w == 0 then {} else { weightSoFar + 1, weightSoFar + w }) do
								for _, m in ipairs({ lo, hi }) do
									local a = { kind = mode, startStrength = 1600000, landedMeters = m, specimenUid = ix, serial = 1,
										normalLuck = luck, perfect = perfect, feast = feast, manual = food, auto = false, useCharge = false,
										baitId = if bonus == 3 then "kelp_roll" elseif bonus == 22 then "cosmic_starfruit" else nil,
										rollSeed = 9812, specimenTickets = { size = 1, mutation = 1, yieldTicket = 1 } }
									local random = fixed(ix, ticket, 1, counter)
									local f = if food then CatchMath.forBaitService(a, bonus, a.rollSeed, a.specimenUid, random) else CatchMath.resolve(a, random)
									if not (counter.calls == 2 and f.speciesId == id and f.tierName == tier and f.tier == j and f.depthVersion == 2) then
										error(string.format("%s stage %d species %d %s ticket %d at %d m: got %s %s", mode, stage, ix, tier, ticket, m, tostring(f.speciesId), tostring(f.tierName)), 0)
									end
									local receipt = CatchMath.receipt(f, a, 0)
									if not (receipt.tier == tier and receipt.id == entry.id and receipt.speciesId == id and receipt.stage == stage
										and receipt.variantWeight == w and receipt.variantTotal == expectedTotal * N
										and receipt.cashPerSecond == BigCash.mulSmall(zone.byTier[tier], 2 ^ band)
										and receipt.minPerSecond == BigCash.mulSmall(zone.floor, 2 ^ band)
										and receipt.oddsText == LuckyOdds.Caption(N * expectedTotal, w)) then
										error(string.format("%s stage %d species %d %s at %d m: bad receipt (%s/s, min %s, %s)", mode, stage, ix, tier, m, tostring(receipt.cashPerSecond), tostring(receipt.minPerSecond), tostring(receipt.oddsText)), 0)
									end
									n += 1
								end
							end
							weightSoFar += w
						end
						expectEqual(weightSoFar, expectedTotal, "the rarity tickets add up")
					end
				end
			end
		end
		expectEqual(groups, 19, "19 depth bands")
		expectEqual(n + skipped, 21888 * N / 6, "21,888 exact endpoint catches (32,832 with the expansion), less the paid slam's empty tiers")
	end)

	test("kit QA (Matrix): the 72 old species rates are preserved under both legacy save shapes, independent of the new tiers; an old copy is never rerolled", function()
		local legacy = 0
		for stage, zone in ipairs(Pools.zones) do
			if stage > 12 then
				break -- (phase 28) only the 72 original species have a legacy rarity
			end
			for ix, fish in ipairs(zone.fish) do
				local id = Cash.catalogId[fish.id]
				local oldRate = zone.byTier[NAMES[ix]]
				-- a copy of phases 12 .. 16: its earnings roll and its landing, no rarity, no version
				local saved = { speciesId = id, uid = ix, size = "Standard", mutation = "Natural", yieldPct = 100, catchMeters = zone.start }
				expectEqual(Cash.recordRate(saved, 0), oldRate, "the historical rate of " .. id)
				local ok, fields = Cash.migrate(id, ix, saved)
				expect(ok and fields.tierName == NAMES[ix] and fields.tier == ix and fields.depthVersion == nil and fields.yieldPct == 100 and fields.catchMeters == zone.start, "its legacy rarity as a label: " .. id)
				-- the original shape (before phase 12): size and mutation only
				local original = { speciesId = id, uid = 100 + ix, size = "Standard", mutation = "Natural" }
				expectEqual(Cash.recordRate(original, 0), oldRate, "the original record of " .. id)
				local okOriginal, first = Cash.migrate(id, 100 + ix, original)
				expect(okOriginal and first.tierName == NAMES[ix] and first.yieldPct == 100 and first.catchMeters == nil, "migrated without a roll and without a landing: " .. id)
				-- a label never changes an old copy's rate: whatever it says, the species' old index decides
				for _, label in ipairs(NAMES) do
					expectEqual(Cash.recordRate({ speciesId = id, uid = 1, size = "Standard", mutation = "Natural", tierName = label, tier = 1 }, 0), oldRate, id .. " labelled " .. label .. " keeps its historical rate")
				end
				-- the tank entry made from it (Profile.dock without a copy record) is such an old copy too
				local profile = Profile.new(0)
				expect(Profile.dock(profile, 0, 1, id, saved), "dock " .. id)
				expect(profile.slots[1].tierName == NAMES[ix] and profile.slots[1].depthVersion == nil and Profile.slotRate(profile, 1) == oldRate, "docked as an old copy: " .. id)
				expectEqual(Cash.rate(id), oldRate, "Cash.rate without a tier previews the legacy tier of " .. id)
				legacy += 1
			end
		end
		expectEqual(legacy, 72, "72 species")
	end)

	test("kit QA (Matrix): mixed-tier copies of one species, best slots, saved totals, trait combinations, the caption and the separate Pearl table; acceptance check 3: Jade Whiskercat and Wildtide Stag as Common / Secret pay $5,000/s / $700,000/s, Legendary $190,000/s", function()
		local function copy(id, tier, uid, extra)
			local fish = Cash.newCatch(id, uid, { size = 1, mutation = 1, yieldTicket = 1 }, 200, tier)
			fish.uid, fish.speciesId = uid, id
			for key, value in pairs(extra or {}) do
				fish[key] = value
			end
			return fish
		end
		local a, b, c, d = copy(CAT, "Secret", 1), copy(STAG, "Common", 2), copy(STAG, "Secret", 3), copy(CAT, "Legendary", 4)
		expectEqual(Cash.total({ a, b, c }, 0, false), "1405000", "Secret Whiskercat + Common Stag + Secret Stag")
		expectEqual(Cash.total({ a, b, c }, 0, true), "2810000", "doubled once by the 2x cash pass")
		local best = CatchMath.best({ b, a, d, c }, 3, 0)
		expect(best[1].uid == 1 and best[2].uid == 3 and best[3].uid == 4, "best three: the two Secrets (by uid), then the Legendary")
		expect(CatchMath.rate(a, 0) == "700000" and CatchMath.rate(b, 0) == "5000" and CatchMath.rate(d, 0) == "190000", "$700,000 / $5,000 / $190,000")
		-- acceptance check 3, every landing of the Kelp Forest's ends
		for _, meters in ipairs({ 200, 499 }) do
			for _, id in ipairs({ CAT, STAG }) do
				for tier, want in pairs({ Common = "5000", Uncommon = "10000", Rare = "25000", Epic = "70000", Legendary = "190000", Secret = "700000" }) do
					local fish = Cash.newCatch(id, 1, { size = 1, mutation = 1, yieldTicket = 1 }, meters, tier)
					fish.uid, fish.speciesId = 1, id
					expectEqual(CatchMath.rate(fish, 0), want, "a Standard Natural 100 % " .. tier .. " " .. id .. " at " .. meters .. " m")
					expectEqual(Cash.baseFor(id, tier), want, "Cash.baseFor " .. id .. " " .. tier)
					expectEqual(Cash.rate(id, "Standard", "Natural", 0, 100, meters, tier), want, "Cash.rate with the tier")
				end
			end
		end
		-- on the profile: two same-species copies, the labels, the tank total, a reload
		local store, backend = testStore()
		local profile = store.load(41)
		expect(Profile.dock(profile, 0, 1, STAG, copy(STAG, "Common", Profile.newUid(profile))), "dock the Common Stag")
		expect(Profile.dock(profile, 0, 2, STAG, copy(STAG, "Secret", Profile.newUid(profile))), "dock the Secret Stag")
		expect(Profile.dock(profile, 0, 3, CAT, copy(CAT, "Secret", Profile.newUid(profile))), "dock the Secret Whiskercat")
		expect(Profile.dock(profile, 0, 4, CAT, copy(CAT, "Common", Profile.newUid(profile))), "dock the Common Whiskercat")
		local snap = Profile.snapshot(profile, 0)
		expect(snap.slots[1].tierName == "Common" and snap.slots[1].tier == 1 and snap.slots[1].rate == "5000" and snap.slots[1].sell == "100000", "row 1: a Common Stag, $5,000/s")
		expect(snap.slots[2].tierName == "Secret" and snap.slots[2].tier == 6 and snap.slots[2].rate == "700000" and snap.slots[2].sell == "14000000", "row 2: a Secret Stag, $700,000/s")
		expect(snap.slots[1].speciesId == snap.slots[2].speciesId and snap.slots[1].name == snap.slots[2].name, "the same species, the same name")
		expect(snap.slots[3].tierName == "Secret" and snap.slots[3].rate == "700000" and snap.slots[4].tierName == "Common" and snap.slots[4].rate == "5000", "the Whiskercat as Secret and as Common")
		expectEqual(snap.rate, "1410000", "the tank total: 5,000 + 700,000 + 700,000 + 5,000")
		expectEqual(Profile.totalRate(profile), "1410000", "Profile.totalRate")
		expectEqual(Profile.lowestUnpinned(profile), 1, "the lowest earner: the Common Stag with the lower uid")
		expectEqual(store.save(41), true, "saved")
		expect(backend.docs.u_41.data.slots[2].tierName == "Secret" and backend.docs.u_41.data.slots[2].depthVersion == 2 and backend.docs.u_41.data.slots[2].catchMeters == 200 and backend.docs.u_41.data.slots[2].stage == 3, "the copy's rarity is in the save")
		expectEqual(backend.docs.u_41.data.slots[2].rate, nil, "no rate is stored")
		expectEqual(store.release(41), true, "leave")
		local back = testStore({ backend = backend, jobId = "job-B" }).load(41)
		expect(back.slots[1].tierName == "Common" and back.slots[2].tierName == "Secret" and back.slots[2].tier == 6, "reloaded: the two Stags keep their own rarities")
		expect(Profile.slotRate(back, 1) == "5000" and Profile.slotRate(back, 2) == "700000" and Profile.totalRate(back) == "1410000", "reloaded: $5,000, $700,000, total $1,410,000")
		local _, _, sold = Profile.sell(back, 0, 2, back.slots[2].uid)
		expect(sold.tier == 6 and sold.tierName == "Secret" and sold.rate == "700000" and sold.coins == "14000000", "selling the Secret Stag pays 20 s of ITS rate")
		local _, _, replaced = Profile.replace(back, 0, 1, CAT, copy(CAT, "Legendary", Profile.newUid(back)))
		expect(replaced.oldTier == 1 and replaced.oldTierName == "Common" and replaced.sold == "100000" and replaced.newRate == "190000", "replacing the Common Stag with a Legendary Whiskercat")
		-- the kit's guards and tables
		rejects("an unknown rarity", copy, CAT, "Unknown", 9)
		rejects("no rarity", copy, CAT, nil, 9)
		local dist = Cash.distribution(STAG, 0, nil, nil, false, 200, "Common")
		expect(#dist.details == 144 and dist.amounts[1].amount == "5000", "144 trait combinations of a Common Stag, from $5,000")
		expectEqual(Cash.distribution(STAG, 0, nil, nil, false, 200, "Secret").amounts[1].amount, "700000", "... of a Secret Stag, from $700,000")
		local pearl = LuckyOdds.Pearl()
		expectEqual(pearl.total, 100, "the Pearl: 100 tickets")
		for i, w in ipairs({ 40, 27, 18, 10, 4, 1 }) do
			expect(pearl.outcomes[i].weight == w and pearl.outcomes[i].tier == NAMES[i], "the Pearl row " .. i .. " is unchanged")
			expect(Cash.kitId[pearl.outcomes[i].id] == nil and Pools.byId[pearl.outcomes[i].id] == nil, "a mini buddy is not an ocean species")
			expectEqual(pearl.outcomes[i].creatureId, Config.creatures[ZONES[12].id][i].id, "it shows the Cosmic creature " .. i)
		end
		expectEqual(LuckyOdds.Caption(1320000, 4), "1 in 330,000", "the caption")
	end)

	test("kit QA (Routes): Manual, AUTO, 100x, replay by seed, tutorial income, equip-best per uid, reloaded rate and validated landings", function()
		local a = { startStrength = 250000, landedMeters = 150000, rollSeed = 999, specimenUid = 1, kind = "Manual", perfect = true, normalLuck = 5, serial = 7 }
		local f = CatchMath.resolve(a, highest)
		expect(f.stage == 11 and f.multiplier == 7.5 and f.yieldPct == 400 and Cash.depthFactor(f.speciesId, f.catchMeters) == 2, "a Perfect manual slam with the Aurora Pearl in the Void's second band")
		expect(f.tierName == "Secret" and f.size == "Colossal" and f.mutation == "Celestial" and f.route == "Manual" and f.paid == false, "the last ticket of every draw")
		-- the real generator: the same seed resolves the same copy, another seed is free to differ
		local one, two = CatchMath.resolve(a), CatchMath.resolve(a)
		for _, key in ipairs({ "speciesId", "tierName", "size", "mutation", "yieldPct", "uid", "catchMeters", "variantWeight", "variantTotal", "oddsText" }) do
			expectEqual(one[key], two[key], "a retry with the same seed: " .. key)
		end
		a.kind = "Auto"
		expectEqual(CatchMath.resolve(a, highest).multiplier, 5, "AUTO: the base, no Perfect")
		a.baitId = "cosmic_starfruit"
		rejects("AUTO with a bait bonus", CatchMath.resolve, a, highest)
		a.baitId = nil
		a.kind, a.landedMeters = "Charge", 500000
		local charge = CatchMath.resolve(a, highest)
		expect(charge.multiplier == 100 and charge.stage == 12 and charge.paid == true and charge.route == "Charge", "a 100x slam: exactly 100, paid-derived")
		a.feast = true
		rejects("Feast on a bare route", CatchMath.resolve, a, highest)
		a.feast = nil
		a.landedMeters = 500001
		rejects("a landing beyond 2 x Strength", CatchMath.resolve, a, highest)
		a.landedMeters = 500000
		a.rollSeed = 0
		rejects("a seed that is no seed", CatchMath.resolve, a, highest)
		a.rollSeed, a.kind = 999, "Tutorial"
		rejects("the tutorial is not a regular route", CatchMath.resolve, a, highest)
		-- the tutorial gift and equip-best
		local items = {}
		for k, ticket in ipairs({ 1, 10000, 9000, 2000 }) do
			table.insert(items, CatchMath.firstKoi(k, { yieldTicket = ticket }, { kind = "Tutorial", tutorialPending = true, serial = k, startStrength = 1, landedMeters = 0 }))
		end
		local top = CatchMath.best(items, 3, 0)
		expect(#items == 4 and top[1].uid == 2 and top[2].uid == 3 and top[3].uid == 1, "best three by their own rate, ties by uid")
		expect(Cash.total(top, 0, false) == "7" and Cash.total(top, 0, true) == "14", "$4 + $2 + $1, doubled once")
		rejects("the same copy twice", CatchMath.best, { f, f }, 3, 0)
		expectEqual(CatchMath.rate({ uid = 9, speciesId = KOI, size = "Standard", mutation = "Natural" }, 0), "1", "an original record")
		local before = CatchMath.rate(f, 0)
		local okMigrate, fields = Cash.migrate(f.speciesId, f.uid, f)
		expect(okMigrate and fields.tierName == f.tierName and fields.depthVersion == 2 and before == CatchMath.rate(f, 0), "migrating a v2 copy changes nothing")
	end)

	test("kit QA (Invalid): missing, stale or impossible landings, mismatched saves and receipts, legacy read, starter guard, Pearl separation, high-depth cap and individual yields; no shallow fallback", function()
		local a = { kind = "Manual", startStrength = 250000, landedMeters = 500000, normalLuck = 2, perfect = false,
			serial = 7, specimenUid = 1, rollSeed = 123, specimenTickets = { size = 1, mutation = 1, yieldTicket = 1 } }
		for _, kind in ipairs({ "Manual", "Auto", "Charge" }) do
			local b = table.clone(a)
			b.kind = kind
			for _, bad in ipairs({ false, "500000", 0 / 0, math.huge, -1, 499999.99, 500001 }) do
				b.landedMeters = bad
				rejects(kind .. " landing " .. tostring(bad), CatchMath.resolve, b, lowest)
			end
			b.landedMeters = nil
			rejects(kind .. " without a landing", CatchMath.resolve, b, lowest)
			b.landedMeters = 500000
			b.stage = 1
			rejects(kind .. " with a stale biome", CatchMath.resolve, b, lowest)
			b.stage = nil
			b.startStrength = 249999
			rejects(kind .. " beyond 2 x Strength", CatchMath.resolve, b, lowest)
			b.startStrength = 250000
			b.landedMeters = 49
			expectEqual(CatchMath.resolve(b, lowest).speciesId, KOI, kind .. " at 49 m: a Shallows species")
			-- no shallow fallback: every landing fishes its own biome, whatever the ticket
			for _, row in ipairs({ { 199, 2 }, { 200, 3 }, { 499, 3 }, { 500, 4 }, { 499999, 11 }, { 500000, 12 } }) do
				b.landedMeters = row[1]
				for ticket = 1, N do
					local fish = CatchMath.resolve(b, fixed(ticket, 1, 1))
					expect(fish.stage == row[2] and fish.speciesId == Config.poolOf(ZONES[row[2]].id)[ticket].id and fish.catchMeters == row[1], kind .. " at " .. row[1] .. " m, ticket " .. ticket)
				end
			end
		end
		local f = CatchMath.resolve(a, lowest)
		local r = CatchMath.receipt(f, a, 0)
		expect(r.id == "comet_goldfish" and r.speciesId == "67-Starwish-Bunnyfin" and r.name == "Starwish Bunnyfin" and r.stage == 12 and r.biomeName == "Cosmic Ocean", "the Cosmic Common")
		expect(BigCash.short(r.cashPerSecond) == "500Dc" and r.cashPerSecond == r.minPerSecond, "the Cosmic minimum at entry: $500Dc/s")
		expect(r.uid == "1" and r.serial == 7 and r.tier == "Common" and r.catchMeters == 500000, "the public receipt")
		local changed = table.clone(a)
		changed.landedMeters = 500001
		changed.startStrength = 250001
		rejects("a receipt for another landing", CatchMath.receipt, f, changed, 0)
		changed.landedMeters = 500000
		changed.specimenUid = 2
		rejects("a receipt for another specimen", CatchMath.receipt, f, changed, 0)
		changed.specimenUid = 1
		changed.serial = 8
		rejects("a receipt for another attempt", CatchMath.receipt, f, changed, 0)
		for _, key in ipairs({ "catchMeters", "yieldPct", "stage", "tierName" }) do
			local damaged = table.clone(f)
			damaged[key] = nil
			expectEqual(Cash.recordRate(damaged, 0), nil, "a v2 copy without " .. key .. " has no rate")
			expectEqual(CatchMath.rate(damaged, 0), "0", "... and earns nothing rather than a guess")
			expectEqual((Cash.migrate(damaged.speciesId, 1, damaged)), false, "... and fails validation")
		end
		local wrong = table.clone(f)
		wrong.speciesId, wrong.id = KOI, KOI
		expectEqual(Cash.recordRate(wrong, 0), nil, "a Koi with a Cosmic landing")
		rejects("a receipt for the wrong species", CatchMath.receipt, wrong, a, 0)
		local tickets = { size = 1, mutation = 1, yieldTicket = 1 }
		rejects("a new catch without a landing", Cash.newCatch, KOI, 1, tickets, nil, "Common")
		rejects("a Koi at 500,000 m", Cash.newCatch, KOI, 1, tickets, 500000, "Common")
		rejects("a mini buddy", Cash.newCatch, "mini_comet_goldfish", 1, tickets, 500000, "Common")
		rejects("a new catch without a rarity", Cash.newCatch, KOI, 1, tickets, 0, nil)
		expectEqual(Cash.recordRate({ uid = 1, speciesId = KOI, size = "Standard", mutation = "Natural" }, 0), "1", "a legacy Koi")
		for _, mini in ipairs(LuckyOdds.Pearl().outcomes) do
			expect(Pools.byId[mini.id] == nil and Cash.kitId[mini.id] == nil, "the Pearl is separate: " .. mini.id)
		end
		expectEqual(Cash.minimum(2 ^ 53 - 2), Cash.minimum(10000000), "(phase 28) no cap above The Worldheart's entry")
		expectEqual(Cash.minimum(999999), Cash.minimum(500000), "(phase 28) Cosmic Ocean ends at 999,999 m")
		expectEqual(Cash.minimum(499999), BigCash.mulSmall(Pools.zones[11].floor, 128), "the last Void band: x128")
		expectEqual(CatchMath.rate(f, 3), BigCash.mulSmall(r.cashPerSecond, 1000), "Cosmic rank 3: x1000")
		local rich = table.clone(f)
		rich.yieldPct = 400
		expectEqual(CatchMath.rate(rich, 0), BigCash.mulSmall(r.cashPerSecond, 4), "the 400 % copy: x4")
		-- the eight Void bands, at both ends, for a Common and a Secret of the same species
		for band = 0, 7 do
			for _, meters in ipairs({ 100000 + 50000 * band, 149999 + 50000 * band }) do
				local b = table.clone(a)
				b.landedMeters = meters
				local common = CatchMath.resolve(b, fixed(4, 1, 1))
				local secret = CatchMath.resolve(b, fixed(4, "last", 1))
				expect(common.speciesId == secret.speciesId and common.tierName == "Common" and secret.tierName == "Secret", "the same Void species as Common and as Secret")
				expectEqual(CatchMath.rate(common, 0), BigCash.mulSmall(Pools.zones[11].byTier.Common, 2 ^ band), "Void band " .. band .. " at " .. meters .. " m: Common")
				expectEqual(CatchMath.rate(secret, 0), BigCash.mulSmall(Pools.zones[11].byTier.Secret, 2 ^ band), "Void band " .. band .. " at " .. meters .. " m: Secret")
				expectEqual(Cash.minimum(meters), BigCash.mulSmall(Pools.zones[11].floor, 2 ^ band), "its minimum")
			end
		end
	end)

	test("kit QA (Adapter): all 432 catch captions and receipts: the copy's own rarity, the kit's species-plus-rarity caption, the biome binding; mutations do not change the rarity", function()
		local count = 0
		local expected = 0
		for stage, zone in ipairs(Pools.zones) do
			local pool = LuckyOdds.Slam(stage, 2, false, false)
			local N = #roster(stage) -- (phase 28) nine in every Beyond Cosmic biome (all 90 x 6 checked here)
			expected += 6 * N
			for ix, entry in ipairs(roster(stage)) do
				for j, tier in ipairs(NAMES) do
					local before = 0
					for k = 1, j - 1 do
						before += pool.rarity.outcomes[k].weight
					end
					local a = { kind = "Manual", serial = 1, landedMeters = zone.start, startStrength = math.max(250000, zone.start / 2), normalLuck = 2, perfect = false, specimenUid = 1, rollSeed = 5 }
					local fish = CatchMath.resolve(a, fixed(ix, before + 1, j == 6 and "last" or 1))
					local receipt = CatchMath.receipt(fish, a, 0)
					expect(receipt.tier == tier and fish.tier == j and receipt.tierIndex == j, "the rolled rarity")
					expect(receipt.id == entry.id and receipt.speciesId == Cash.catalogId[entry.id] and receipt.stage == stage and receipt.catchMeters == zone.start and receipt.biomeName == zone.label, "species and biome")
					expect(receipt.name == Config.species[receipt.speciesId].name, "the game's name")
					expectEqual(receipt.oddsText, LuckyOdds.Caption(N * pool.rarity.total, pool.rarity.outcomes[j].weight), "the kit's caption")
					expectEqual(fish.oddsText, receipt.oddsText, "saved on the copy")
					expect(receipt.variantWeight == pool.rarity.outcomes[j].weight and receipt.variantTotal == N * pool.rarity.total, "exact weights")
					if j == 6 then
						expect(fish.mutation == "Celestial" and fish.size == "Colossal" and receipt.tier == "Secret", "a mutation and a rarity coexist")
					end
					local exact = CatchMath.specimenOdds(fish)
					expect(exact ~= nil and exact.parts.species == 1 / N and math.abs(exact.parts.rarity - pool.rarity.outcomes[j].percent / 100) < 1e-15, "the exact-fish odds read the same table")
					count += 1
				end
			end
		end
		expectEqual(count, expected, "432 species x rarity pairs (648 with the expansion), + 540 Beyond Cosmic pairs (phase 28)")
		expectEqual(expected, 72 * N + 540, "the 90 Beyond Cosmic species x 6 rarities")
	end)

	test("Studio preview forcing (CatchMath.resolve `forced`): a species, a rarity, a size, a mutation and an earnings ticket replace their draws; a species of another biome is stamped at its own biome's entry depth and gets no odds figure", function()
		local a = { kind = "Manual", serial = 3, landedMeters = 250, startStrength = 200, normalLuck = 2, perfect = false, specimenUid = 4, rollSeed = 77 }
		local function forcedCatch(forced)
			local b = table.clone(a)
			b.forced = forced
			return CatchMath.resolve(b, lowest), b
		end
		for _, id in ipairs({ CAT, STAG }) do
			for tier, want in pairs({ Common = "5000", Secret = "700000", Legendary = "190000" }) do
				local fish, b = forcedCatch({ speciesId = id, tier = tier })
				expect(fish.speciesId == id and fish.tierName == tier and fish.catchMeters == 250 and fish.stage == 3 and fish.preview == true and fish.outOfPool == nil, "forced " .. tier .. " " .. id)
				expectEqual(CatchMath.rate(fish, 0), want, "its rate")
				expectEqual(CatchMath.receipt(fish, b, 0).tier, tier, "its receipt")
				expect(CatchMath.specimenOdds(fish) ~= nil, "captioned as if it had been rolled")
			end
		end
		local traits = forcedCatch({ size = "Giant", mutation = "Prismatic", yieldTicket = 10000, tier = 3 })
		expect(traits.size == "Giant" and traits.mutation == "Prismatic" and traits.yieldPct == 400 and traits.tierName == "Rare" and traits.speciesId == CAT, "size, mutation, earnings ticket and a rarity by index; the species is still the drawn one")
		local far, b = forcedCatch({ speciesId = "72-Prismwake-Sovereign", tier = "Common" })
		expect(far.stage == 12 and far.catchMeters == 500000 and far.outOfPool == true and far.tierName == "Common", "a Cosmic species forced at 250 m: its own biome's entry depth")
		expectEqual(CatchMath.rate(far, 0), Pools.zones[12].byTier.Common, "the Cosmic Common rate")
		expectEqual(CatchMath.specimenOdds(far), nil, "no odds figure: it was not in this lift's pool")
		expect(CatchMath.receipt(far, b, 0).stage == 12, "its receipt names its own biome")
		rejects("an unknown forced species", forcedCatch, { speciesId = "NoSuchFish" })
		rejects("an unknown forced rarity", forcedCatch, { tier = "Mythic" })
	end)

	test("decision 5: a schema 5 save migrates once: the sparse bag becomes permanent ownership (a used-up pack too), a prefilled-zero bag is owned by this game's sparse rule, equipped / Feast / the last slam are kept, every old copy keeps its historical rate and gets its legacy rarity as a label; repeating changes nothing; no refund, no debit, no reroll", function()
		local old = Profile.new(0)
		old.schema = 5
		old.coins, old.milli, old.strength, old.bestLanded, old.catches = "987654321987654321", 123, 60000, 123456, 9
		old.bait = { stock = { bread_bite = 3, kelp_roll = 0, voidberry = 5 }, equipped = "voidberry", feast = true, purchaseSerial = 7, slamSerial = 12,
			lastPurchase = { serial = 6, id = "voidberry", units = 5, cost = "192000000000000000000000000000000", equipped = true, stock = 5 },
			lastSlam = { serial = 12, stage = 3, id = CAT, tier = "Common", tierIndex = 1, baitId = "voidberry", feast = false, unitsAfter = 5, depth = 250, luck = 20, base = 2, uid = 4, size = "Standard", mutation = "Natural", yieldPct = 130, catchMeters = 250 } }
		old.slots = {
			{ uid = 1, speciesId = KOI, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 400, catchMeters = 0 },
			{ uid = 2, speciesId = STAG, name = "x", tier = 6, pinned = true, size = "Giant", mutation = "Gilded", yieldPct = 175, catchMeters = 321, paid = true },
			{ uid = 3, speciesId = "61-Duskwing-Imp", name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 100, catchMeters = 150000 },
			{ uid = 5, speciesId = CAT, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 100 },
			false, false, false, false }
		old.pendingCatch = { speciesId = "15-Thornspine-Eel", baitSerial = 12, boosted = false, paid = true, size = "Large", mutation = "Natural", uid = 4, yieldPct = 130, catchMeters = 250 }
		old.nextUid = 6
		old.log = { [KOI] = 5, [STAG] = 1, [CAT] = 2 }
		old = JSON.decode(JSON.encode(old))
		local before = JSON.encode(old)
		-- the historical rates, from the literal numbers of the old economy
		local historic = { "4", "6125000", "6000000000000000000000000000000", "5000" } -- $1 x 4; $700,000 x 2.5 x 2 x 1.75; $3No x 2 (150,000 m); $5,000
		local m = Profile.migrate(JSON.decode(before))
		expectEqual(m.schema, 6, "schema 6")
		for _, key in ipairs({ "coins", "milli", "strength", "bestLanded", "catches", "nextUid" }) do
			expectEqual(m[key], old[key], key .. " exactly as saved")
		end
		expect(m.bait.version == 2 and m.bait.stock == nil and m.bait.purchaseSerial == nil, "the bag: version 2, no stock")
		expect(m.bait.owned.bread_bite == true and m.bait.owned.kelp_roll == true and m.bait.owned.voidberry == true, "every bait ever bought is owned, the used-up Kelp Roll too")
		local ownedCount = 0
		for _ in pairs(m.bait.owned) do
			ownedCount += 1
		end
		expectEqual(ownedCount, 3, "and nothing else")
		expect(m.bait.equipped == "voidberry" and m.bait.feast == true and m.bait.slamSerial == 12, "equipped, the Feast preference and the slam serial are kept")
		expect(m.bait.lastSlam.serial == 12 and m.bait.lastSlam.id == CAT and m.bait.lastSlam.yieldPct == 130, "the last slam is kept as saved")
		expect(m.bait.lastPurchase.serial == 6 and m.bait.lastPurchase.id == "voidberry" and m.bait.lastPurchase.permanent == true and m.bait.lastPurchase.cost == old.bait.lastPurchase.cost, "the last purchase keeps its serial and price")
		local labels = { "Common", "Secret", "Common", "Common" }
		for i = 1, 4 do
			expect(m.slots[i].tierName == labels[i] and m.slots[i].depthVersion == nil, "slot " .. i .. ": its legacy rarity as a label, no version")
			expect(m.slots[i].yieldPct == old.slots[i].yieldPct and m.slots[i].catchMeters == old.slots[i].catchMeters and m.slots[i].size == old.slots[i].size and m.slots[i].mutation == old.slots[i].mutation, "slot " .. i .. ": nothing rerolled")
		end
		expect(m.pendingCatch.tierName == "Rare" and m.pendingCatch.yieldPct == 130 and m.pendingCatch.catchMeters == 250 and m.pendingCatch.depthVersion == nil, "the pending catch too")
		local once = JSON.encode(m)
		m.schema = 5 -- (even if the mark were lost)
		Profile.migrate(m)
		expectEqual(JSON.encode(m), once, "repeating the migration changes nothing")
		expectEqual(Profile.migrate(m), m, "a current profile is returned untouched")

		local p = Profile.restore(JSON.decode(before), 500)
		expect(p.schema == 6 and p.coins == old.coins and p.milli == 123, "restore: the wallet, to the thousandth")
		for i = 1, 4 do
			expectEqual(Profile.slotRate(p, i), historic[i], "slot " .. i .. " keeps its historical rate")
			expectEqual(p.slots[i].tierName, labels[i], "slot " .. i .. " label")
		end
		expectEqual(Profile.totalRate(p), BigCash.add(BigCash.add(BigCash.add("4", "6125000"), historic[3]), "5000"), "the tank total is what it was")
		expect(p.bait.owned.kelp_roll == true and p.bait.equipped == "voidberry" and p.bait.feast == true and p.bait.stock == nil, "restore: the bag")
		expectEqual(Profile.baitEquipped(p), "voidberry", "the bait is on the chain")
		expectEqual(Profile.luck(p, { baitEligible = true }).normal, 20, "2 + 18")
		expectEqual(Profile.specimenRate(p, p.pendingCatch), "48750", "the pending Large Thornspine Eel: $25,000 x 1.5 x 1.3")
		-- a prefilled-zero bag (every key present): by THIS game's sparse rule every key is a purchase
		local prefilled = JSON.decode(before)
		prefilled.bait.stock = {}
		for _, food in ipairs({ "bread_bite", "reef_shrimp", "kelp_roll", "glow_rings", "lantern_roe", "crown_claw", "abyss_tuna", "lava_lobster", "frost_snail", "trident_sushi", "voidberry", "cosmic_starfruit" }) do
			prefilled.bait.stock[food] = 0
		end
		prefilled.bait.lastPurchase, prefilled.bait.equipped = nil, "glow_rings"
		local all = Profile.migrate(prefilled).bait
		local n = 0
		for _ in pairs(all.owned) do
			n += 1
		end
		expect(n == 12 and all.equipped == "glow_rings", "decision 5: a key in the sparse stock table is a purchase, even at 0")
		-- ... while the kit's plain rule (no history) owns nothing from bare zeros
		local BaitService = require(script.Parent.Parent.BaitService)
		local plain = JSON.decode(before)
		plain.bait.stock = { bread_bite = 0, kelp_roll = 0 }
		plain.bait.lastPurchase, plain.bait.equipped = nil, "bread_bite"
		local bare = BaitService.Migrate(plain)
		expect(next(bare.owned) == nil and bare.equipped == nil, "BaitService.Migrate without a history: empty placeholders prove nothing")
		-- a bag the kit cannot vouch for fails the load instead of being replaced
		local broken = JSON.decode(before)
		broken.bait.lastPurchase = { id = "voidberry" }
		rejects("a purchase record without a serial", Profile.migrate, broken)
		rejects("... and restore", Profile.restore, JSON.decode(JSON.encode(broken)), 0)
		-- through the Store: loaded as version 5, saved as version 6, the untouched save travels along
		local backend = Store.memoryBackend(JSON)
		backend.docs.u_9 = JSON.decode(JSON.encode({ version = 5, rev = 5, savedAt = 0, data = JSON.decode(before) }))
		local store = testStore({ backend = backend })
		local loaded, mode = store.load(9)
		expect(mode == "datastore" and loaded.schema == 6 and loaded.coins == old.coins and loaded.bait.owned.kelp_roll == true, "loaded and migrated")
		expectEqual(backend.docs.u_9.version, 5, "loading writes only the lock")
		expectEqual(store.release(9), true, "leave")
		local doc = backend.docs.u_9
		expect(doc.version == 6 and doc.data.schema == 6 and doc.data.coins == old.coins and doc.data.bait.version == 2 and doc.data.bait.stock == nil, "saved as version 6")
		expect(doc.data.slots[2].tierName == "Secret" and doc.data.slots[2].depthVersion == nil and doc.data.slots[2].yieldPct == 175, "the old copy with its label")
		expect(doc.backup.version == 5 and doc.backup.data.schema == 5 and doc.backup.data.bait.stock.kelp_roll == 0 and doc.backup.data.coins == old.coins, "backup: the untouched version 5 save")
		-- a second load of the saved version 6 document changes nothing
		local again = testStore({ backend = backend, jobId = "job-B" })
		local second = again.load(9)
		expect(second.schema == 6 and second.bait.owned.kelp_roll == true and second.bait.equipped == "voidberry" and Profile.slotRate(second, 2) == "6125000" and second.coins == old.coins, "loaded again: the same")
		expectEqual(Store.VERSION, 6, "Store.VERSION")
	end)

	test("a malformed v2 copy fails validation and is reported; the stored save is left untouched, never silently repaired or rerolled", function()
		local good = Profile.new(0)
		local fish = Cash.newCatch(STAG, 1, { size = 1, mutation = 1, yieldTicket = 1 }, 250, "Secret")
		fish.uid = 1
		expect(Profile.dock(good, 0, 1, STAG, fish), "a Secret Stag")
		for label, change in pairs({ noRarity = { tierName = false }, badRarity = { tierName = "Mythic" }, noLanding = { catchMeters = false }, wrongBiome = { catchMeters = 500 }, badYield = { yieldPct = 123 }, badVersion = { depthVersion = 3 } }) do
			local data = JSON.decode(JSON.encode(good))
			for key, value in pairs(change) do
				data.slots[1][key] = value or nil
			end
			rejects("restore with " .. label, Profile.restore, data, 0)
		end
		local fine = Profile.restore(JSON.decode(JSON.encode(good)), 0)
		expect(fine.slots[1].tierName == "Secret" and Profile.slotRate(fine, 1) == "700000", "the good save loads")
	end)
end
