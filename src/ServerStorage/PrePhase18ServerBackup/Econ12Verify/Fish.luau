--!nonstrict
-- Econ12Verify.Fish: kit section 5 (catches, specimens, money paths) end to end through the
-- sandboxed world's remotes (Begin / Release / Decision / Tank / Shop / BaitOffer / Preview).
-- Expected rates come from XRates (Python), never from the module under test.
-- (phase 17, SERVER job) The Python rates are those of a species AT ITS HISTORICAL RARITY. The
-- harness' stand-in draws keep a catch's rarity at its species' old place in the biome (see
-- ZHarness) and `catch` below forces a species WITH that rarity, so the groups F1 .. F4, F6, F9
-- and F11 still compare every rate with Python. Changed on purpose by phase 17:
--   F2  the stored document is version 6 (was 5)
--   F4  a creature forced from another biome is stamped at ITS OWN biome's first metre (it saved
--       no landing before)
--   F5  REWRITTEN: a bait is never used up; AUTO and the 100x slam leave it on the chain and get no
--       bonus (it was: AUTO uses one portion at base + bonus)
--   F7  REWRITTEN (the bait part): one tap on the Market remote buys AND equips a permanent bait for
--       its exact price (it was: a quote, then a pack of 5 portions)
--   F8  the odds data of a bait is the Market "details" quote (it was: the BaitOffer remote)
--   F10 the bait-quote part: the old quote path is gone (Denied "Gone", nothing bought)
--   F11 the bait is equipped through the Market remote
return function(ctx)
	local T, K, R, X = ctx.T, ctx.K, ctx.R, ctx.X
	local KOI, IMP, BUNNY, SOVEREIGN = "01-Sunstar-Koi", "61-Duskwing-Imp", "67-Starwish-Bunnyfin", "72-Prismwake-Sovereign"
	local VALID = { [100] = true, [115] = true, [130] = true, [150] = true, [175] = true, [200] = true, [250] = true, [300] = true, [400] = true }

	local function E(id, size, mutation, stage, pct, meters)
		return K.expectRate(R, id, size, mutation, stage, pct, meters)
	end
	-- one whole lift; options { ticket, species, size, mutation, hold }
	local function catch(w, p, options)
		options = options or {}
		w.seqNo = (w.seqNo or 1) + 1
		if options.ticket ~= nil then
			w.fire("Preview", p, "yieldTicket", options.ticket)
		end
		if options.species then
			-- (phase 17) with the species' historical rarity, so that the Python rate applies
			local tier = options.tier or (type(w.Cash.legacyTier) == "function" and (w.Cash.legacyTier(options.species))) or nil
			w.fire("Preview", p, "species", options.species, { size = options.size or "Standard", mutation = options.mutation or "Natural", tier = tier })
		end
		local r = w.lift(p, w.seqNo, options.hold or 0.5)
		if r == nil or r.seq ~= w.seqNo then
			error("lift " .. w.seqNo .. " gave no Result (Denied: " .. tostring(w.denied(p)) .. ")", 0)
		end
		return r
	end
	local function ms(t)
		return math.floor(t * 1000)
	end
	-- the common checks of a catch result against the committed record
	local function sound(w, p, r, label, stage)
		local profile = w.LiftService.getProfile(p)
		T.ok(VALID[r.yieldPct] == true, label .. ": Result.yieldPct is one of the nine yields", K.show(r.yieldPct))
		local pending = profile.pendingCatch
		if T.ok(type(pending) == "table", label .. ": the catch is saved as pendingCatch") then
			T.eq(pending.yieldPct, r.yieldPct, label .. ": pendingCatch.yieldPct = Result.yieldPct")
			T.eq(pending.catchMeters, r.catchMeters, label .. ": pendingCatch.catchMeters = Result.catchMeters")
			T.eq(pending.size, r.size, label .. ": pendingCatch.size")
			T.eq(pending.mutation, r.mutation, label .. ": pendingCatch.mutation")
			T.eq(pending.uid, r.uid, label .. ": pendingCatch.uid")
		end
		T.eq(type(r.uid), "number", label .. ": the uid stays a number")
		if VALID[r.yieldPct] then
			local ok, want = pcall(E, r.speciesId, r.size, r.mutation, stage or 0, r.yieldPct, r.catchMeters)
			if T.ok(ok, label .. ": the saved landing lies in the species' biome", tostring(want)) then
				T.eq(r.rate, want, label .. ": Result.rate = Python rate of the committed record")
				T.eq(r.payout, w.Cash.BigCash.mulSmall(want, 20), label .. ": Result.payout = 20 s of that rate")
			end
		end
	end

	T.case("F1 250,000 Strength reaches 500,000 m with any saved bar and $0; 249,999 does not; the Cosmic pool starts at 500,000 m", function()
		local w = K.open(ctx)
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		for _, bar in ipairs({ 1, 8, 15 }) do
			w.fire("Preview", p, "station", bar)
			w.fire("Preview", p, "coins", 0)
			w.fire("Preview", p, "strength", 249999)
			local snap = w.last("Snapshot", p)
			T.eq(snap.rawDepth, 499998, "bar " .. bar .. ": 249,999 Strength reaches 499,998 m")
			T.eq(snap.zonesUnlocked, 11, "bar " .. bar .. ": The Void, not yet the Cosmic Ocean")
			w.fire("Preview", p, "strength", 250000)
			snap = w.last("Snapshot", p)
			T.eq(snap.coins, "0", "bar " .. bar .. ": $0")
			T.eq(snap.rawDepth, 500000, "bar " .. bar .. ": 250,000 Strength reaches 500,000 m")
			T.eq(snap.depth, 500000, "bar " .. bar .. ": the landing is 500,000 m")
			T.eq(snap.zonesUnlocked, 12, "bar " .. bar .. ": all 12 zones")
			T.eq(snap.zone.index, 12, "bar " .. bar .. ": the next lift fishes the Cosmic Ocean")
			T.eq(snap.station.level, bar, "bar " .. bar .. ": the bar is as saved")
			w.U = 0.5
			local r = catch(w, p, { ticket = 1 })
			T.eq(r.depth, 500000, "bar " .. bar .. ": the lift lands at 500,000 m")
			T.eq(r.zoneIndex, 12, "bar " .. bar .. ": a Cosmic Ocean creature")
			T.ok(type(r.number) == "number" and r.number >= 67 and r.number <= 72, "bar " .. bar .. ": creature 67..72", K.show(r.number))
			T.eq(r.catchMeters, 500000, "bar " .. bar .. ": Result.catchMeters 500000")
			T.eq(r.yieldPct, 100, "bar " .. bar .. ": yield ticket 1 = 100 %")
			sound(w, p, r, "bar " .. bar)
			w.decide(p, "Release")
		end
	end)

	T.case("F2 two Standard Natural Sunstar Koi with yield tickets 1 and 10000: $1/s and $4/s, $5/s together, $10/s with rich; the same after moving slots, save, rejoin and a settlement", function()
		local w = K.open(ctx, { store = "memory", pier = true })
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "yieldTicket", 1)
		local r1 = w.lift(p, 1, 0.5)
		T.ok(r1 ~= nil and r1.first == true and r1.speciesId == KOI and r1.size == "Standard" and r1.mutation == "Natural", "the scripted first catch: a Standard Natural Sunstar Koi")
		T.eq(r1.yieldPct, 100, "ticket 1: 100 %")
		T.eq(r1.rate, "1", "ticket 1: $1/s")
		T.eq(r1.payout, "20", "ticket 1: releases for $20")
		T.eq(r1.catchMeters, 0, "the first catch: catchMeters 0")
		sound(w, p, r1, "Koi 1")
		w.decide(p, "Dock", 1)
		local r2 = catch(w, p, { ticket = 10000, species = KOI })
		T.ok(r2.speciesId == KOI and r2.size == "Standard" and r2.mutation == "Natural", "the second Koi looks the same: Standard Natural")
		T.eq(r2.yieldPct, 400, "ticket 10000: 400 %")
		T.eq(r2.rate, "4", "ticket 10000: $4/s")
		T.eq(r2.payout, "80", "ticket 10000: releases for $80")
		T.ok(r2.uid ~= r1.uid, "two copies, two uids")
		sound(w, p, r2, "Koi 2")
		w.decide(p, "Dock", 5)
		T.eq(w.notice(p, "Docked") and w.notice(p, "Docked").rate, "4", "Notice Docked.rate of the $4 copy")
		local snap = w.snap(p)
		local function rows(s, a, b, ra, rb, total, label)
			T.eq(s.slots[a] and s.slots[a].rate, ra, label .. ": slot " .. a .. " rate")
			T.eq(s.slots[b] and s.slots[b].rate, rb, label .. ": slot " .. b .. " rate")
			T.eq(s.rate, total, label .. ": tank rate")
		end
		rows(snap, 1, 5, "1", "4", "5", "docked")
		T.eq(snap.slots[1].sell, "20", "the $1 copy sells for $20")
		T.eq(snap.slots[5].sell, "80", "the $4 copy sells for $80")
		T.eq(snap.slots[1].yieldPct, 100, "snapshot row 1 carries yieldPct")
		T.eq(snap.slots[5].yieldPct, 400, "snapshot row 5 carries yieldPct")
		T.eq(snap.slots[5].catchMeters, r2.catchMeters, "snapshot row 5 carries catchMeters")
		T.ok(snap.slots[1].speciesId == snap.slots[5].speciesId and snap.slots[1].size == snap.slots[5].size and snap.slots[1].mutation == snap.slots[5].mutation and snap.slots[1].name == snap.slots[5].name and snap.slots[1].tier == snap.slots[5].tier, "the two rows are the same creature, size and mutation")
		-- a settlement at $5/s
		local function settles(world, player, rate, label)
			local a = world.snap(player)
			world.wait(10)
			local b = world.snap(player)
			T.eq(K.milli(b) - K.milli(a), rate * (ms(b.serverTime) - ms(a.serverTime)), label .. ": 10 s earn exactly " .. rate .. " $/s (thousandths)")
		end
		settles(w, p, 5, "two Koi")
		-- rich: the total doubles once, the copies keep their own rates
		w.fire("Preview", p, "pass", "rich", true)
		rows(w.last("Snapshot", p), 1, 5, "1", "4", "10", "rich")
		settles(w, p, 10, "rich")
		w.fire("Preview", p, "pass", "rich", false)
		rows(w.last("Snapshot", p), 1, 5, "1", "4", "5", "rich off")
		-- pin, a zone choice, a later bigger Strength: nothing is recalculated
		w.fire("Pin", p, 5, true)
		rows(w.last("Snapshot", p), 1, 5, "1", "4", "5", "pinned")
		w.fire("Pin", p, 5, false)
		w.fire("Preview", p, "strength", 400)
		rows(w.last("Snapshot", p), 1, 5, "1", "4", "5", "after more Strength")
		w.fire("Zone", p, "set", 1)
		rows(w.last("Snapshot", p), 1, 5, "1", "4", "5", "zone 1 chosen")
		-- moving slots: a third Koi (250 %, $3/s) replaces slot 1 (the $1 copy is sold for ITS payout)
		local r3 = catch(w, p, { ticket = 9001, species = KOI })
		T.eq(r3.yieldPct, 250, "ticket 9001: 250 %")
		T.eq(r3.rate, "3", "a 250 % Koi: $3/s (2.5 rounds up)")
		w.wait(30)
		w.fire("Decision", p, r3.catchId, "Replace", 1, r1.uid)
		local swapped = w.notice(p, "Swapped")
		T.ok(swapped ~= nil and swapped.sold == "20", "Replace sells the $1 copy for $20", swapped and K.show(swapped.sold) or "no Swapped notice")
		T.eq(swapped and swapped.rate, "3", "Swapped.rate: the new copy's own rate")
		T.eq(swapped and swapped.oldRate, "1", "Swapped.oldRate: the sold copy's own rate")
		rows(w.snap(p), 1, 5, "3", "4", "7", "after Replace")
		-- a fourth Koi (115 %, $1/s) is docked in slot 2, then swapped away by a 175 % one ($2/s)
		local r4 = catch(w, p, { ticket = 3001, species = KOI })
		T.eq(r4.yieldPct, 115, "ticket 3001: 115 %")
		T.eq(r4.rate, "1", "a 115 % Koi: $1/s")
		w.decide(p, "Dock", 2)
		T.eq(w.snap(p).rate, "8", "three copies: $3 + $1 + $4")
		local r5 = catch(w, p, { ticket = 7201, species = KOI })
		T.eq(r5.yieldPct, 175, "ticket 7201: 175 %")
		T.eq(r5.rate, "2", "a 175 % Koi: $2/s")
		w.decide(p, "Swap", 2)
		swapped = w.notice(p, "Swapped")
		T.ok(swapped ~= nil and swapped.rate == "2" and swapped.oldRate == "1", "Swap: the new and the old copy's own rates", swapped and (K.show(swapped.rate) .. " / " .. K.show(swapped.oldRate)) or "no notice")
		snap = w.snap(p)
		T.eq(snap.rate, "9", "three copies: $3 + $2 + $4")
		settles(w, p, 9, "three Koi")
		-- the Tank remote: selling a copy pays 20 s of ITS rate
		w.fire("Tank", p, "sell", { slot = 2, uid = r5.uid })
		local sold = w.notice(p, "Sold")
		T.ok(sold ~= nil and sold.coins == "40" and sold.rate == "2", "Tank sell: the $2 copy pays $40", sold and (K.show(sold.coins) .. " at " .. K.show(sold.rate)) or "no Sold notice")
		rows(w.snap(p), 1, 5, "3", "4", "7", "after the sale")
		-- save, leave, a day later another server
		local left = w.snap(p)
		w.leave(p)
		local doc = w.backend.docs.u_41
		T.eq(doc.version, 6, "the stored document is version 6 (phase 17)")
		T.eq(doc.data.schema, 6, "profile.schema 6")
		T.ok(doc.data.slots[1].tierName == "Common" and doc.data.slots[5].tierName == "Common" and doc.data.slots[5].depthVersion == 2, "the copies are stored with their own rarity")
		T.eq(doc.data.slots[1].yieldPct, 250, "stored slot 1 yieldPct")
		T.eq(doc.data.slots[5].yieldPct, 400, "stored slot 5 yieldPct")
		T.eq(doc.data.slots[5].catchMeters, r2.catchMeters, "stored slot 5 catchMeters")
		T.eq(doc.data.slots[5].uid, r2.uid, "stored slot 5 uid (a number)")
		local storedCoins, storedMilli = doc.data.coins, doc.data.milli
		T.ok(tonumber(storedCoins) >= tonumber(left.coins), "the wallet was settled on leaving")
		local backend, leftAt = w.backend, w.time
		w.close()
		local w2 = K.open(ctx, { backend = backend, jobId = "job-2", pier = true })
		w2.time = leftAt + 86400
		local p2 = w2.join(41)
		local back = w2.last("Snapshot", p2)
		rows(back, 1, 5, "3", "4", "7", "after the rejoin")
		T.eq(back.slots[1].yieldPct, 250, "rejoin: slot 1 yieldPct")
		T.eq(back.slots[5].yieldPct, 400, "rejoin: slot 5 yieldPct")
		T.eq(type(back.slots[5].uid), "number", "rejoin: the uid is a number")
		T.ok(back.slots[5].uid ~= back.slots[1].uid, "rejoin: two copies, two uids")
		T.eq(back.coins, storedCoins, "no offline income: a day later the wallet is exactly the stored one")
		T.eq(back.milli, storedMilli, "and the thousandths too")
		settles(w2, p2, 7, "after the rejoin")
		w2.fire("Preview", p2, "pass", "rich", true)
		T.eq(w2.last("Snapshot", p2).rate, "14", "rich after the rejoin: $14/s")
		settles(w2, p2, 14, "rich after the rejoin")
	end)

	T.case("F3 a +4 copy beats a +1 copy of the same species: the lowest earner (Swap) and CatchMath.best go by each copy's own rate (BigCash.compare), ties by uid", function()
		local w = K.open(ctx)
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "yieldTicket", 10000)
		local r1 = w.lift(p, 1, 0.5)
		T.eq(r1.rate, "4", "the first Koi: $4/s (ticket 10000)")
		w.decide(p, "Dock", 1)
		-- seven catches released: the next uids are large enough to tell number order from text order
		for _ = 1, 7 do
			catch(w, p, { ticket = 1, species = KOI })
			w.decide(p, "Release")
		end
		local a = catch(w, p, { ticket = 1, species = KOI })
		w.decide(p, "Dock", 3)
		local b = catch(w, p, { ticket = 1, species = KOI })
		w.decide(p, "Dock", 2)
		T.ok(a.uid < b.uid, "uids grow: " .. tostring(a.uid) .. " then " .. tostring(b.uid))
		T.ok(tostring(a.uid) > tostring(b.uid), "(as text they sort the other way round: " .. tostring(a.uid) .. " / " .. tostring(b.uid) .. ")")
		local snap = w.snap(p)
		T.eq(snap.slots[1].rate, "4", "slot 1: the +4 copy")
		T.eq(snap.slots[2].rate, "1", "slot 2: a +1 copy")
		T.eq(snap.slots[3].rate, "1", "slot 3: a +1 copy")
		if type(w.Profile.lowestUnpinned) == "function" then
			T.eq(w.Profile.lowestUnpinned(profile), 3, "the lowest earner: a +1 copy, and of the two equal ones the lower uid (slot 3)")
			w.fire("Pin", p, 3, true)
			T.eq(w.Profile.lowestUnpinned(profile), 2, "slot 3 pinned: the other +1 copy")
			w.fire("Pin", p, 2, true)
			T.eq(w.Profile.lowestUnpinned(profile), 1, "both pinned: only then the +4 copy")
			w.fire("Pin", p, 2, false)
			w.fire("Pin", p, 3, false)
		else
			T.fail("Profile.lowestUnpinned is missing")
		end
		local best = w.CatchMath.best
		if T.ok(type(best) == "function", "CatchMath.best exists (kit helper)") then
			-- (our CatchMath takes the game's records: catalog ids and the profile's integer uids)
			local function fish(uid, pct)
				return { uid = uid, speciesId = KOI, id = KOI, size = "Standard", mutation = "Natural", yieldPct = pct, catchMeters = 0 }
			end
			local ok, ranked = pcall(best, { fish(10, 100), fish(2, 400), fish(9, 100) }, 3, 0)
			if T.ok(ok and type(ranked) == "table", "CatchMath.best ranks three copies", tostring(ranked)) then
				T.eq(ranked[1] and ranked[1].uid, 2, "best: the +4 copy first")
				T.eq(ranked[2] and ranked[2].uid, 9, "then the equal ones by uid: 9 before 10 (number order)")
				T.eq(ranked[3] and ranked[3].uid, 10, "uid 10 last")
				local okTwo, two = pcall(best, { fish(10, 100), fish(2, 400), fish(9, 100) }, 2, 0)
				T.ok(okTwo and #two == 2 and two[1].uid == 2 and two[2].uid == 9, "best of two slots: the +4 copy and the lower-uid +1 copy")
			end
		end
	end)

	T.case("F4 Void bands through real lifts: 149,998 / 150,000 m, 499,998 / 500,000 m; the landing is saved with the catch; a stored fish never changes after a deeper or shallower later landing; (phase 17) an override from another biome is stamped at its own biome's first metre", function()
		local w = K.open(ctx)
		local B = w.Cash.BigCash
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local profile = w.LiftService.getProfile(p)
		local kept = {}
		local function at(strength, species, slot, wantDepth, label)
			w.fire("Preview", p, "strength", strength)
			local r = catch(w, p, { ticket = 1, species = species })
			T.eq(r.depth, wantDepth, label .. ": the lift lands at " .. wantDepth .. " m")
			T.eq(r.catchMeters, wantDepth, label .. ": Result.catchMeters")
			T.eq(r.rate, E(species, "Standard", "Natural", 0, 100, wantDepth), label .. ": Result.rate = Python")
			sound(w, p, r, label)
			w.decide(p, "Dock", slot)
			kept[slot] = { rate = r.rate, meters = wantDepth, uid = r.uid }
			return r
		end
		local a = at(74999, IMP, 1, 149998, "149,998 m")
		local b = at(75000, IMP, 2, 150000, "150,000 m")
		T.eq(a.rate, "3000000000000000000000000000000", "a Duskwing Imp at 149,998 m: $3No")
		T.eq(b.rate, "6000000000000000000000000000000", "at 150,000 m: $6No (x2)")
		local c = at(249999, IMP, 3, 499998, "499,998 m")
		T.eq(c.rate, "384000000000000000000000000000000", "at 499,998 m: $384No (x128)")
		local d = at(250000, BUNNY, 4, 500000, "500,000 m")
		T.eq(d.rate, "500000000000000000000000000000000000", "a Starwish Bunnyfin at 500,000 m: its own base, no depth factor")
		at(100000 / 2, IMP, 5, 100000, "100,000 m")
		at(200000, "66-Singularity-Wyrm", 6, 400000, "400,000 m")
		local function unchanged(label)
			local snap = w.snap(p)
			local sum = "0"
			for slot, fish in pairs(kept) do
				local row = snap.slots[slot]
				T.ok(row and row.rate == fish.rate and row.uid == fish.uid, label .. ": slot " .. slot .. " still earns its rate", row and K.show(row.rate) or "empty")
				T.eq(row and row.catchMeters, fish.meters, label .. ": slot " .. slot .. " snapshot catchMeters")
				T.eq(profile.slots[slot] and profile.slots[slot].catchMeters, fish.meters, label .. ": slot " .. slot .. " saved catchMeters")
				sum = B.add(sum, fish.rate)
			end
			T.eq(snap.rate, sum, label .. ": the tank rate is the sum of the copies' own rates")
		end
		unchanged("at once")
		-- fishing the Void from Cosmic Strength (an earlier zone chosen): the real, shallower landing counts
		w.fire("Preview", p, "strength", 250000)
		w.fire("Zone", p, "set", 11)
		local r = catch(w, p, { ticket = 1 })
		T.eq(r.zoneIndex, 11, "zone 11 chosen: a Void creature")
		T.ok(type(r.depth) == "number" and r.depth >= 450000 and r.depth <= 499999, "the dive stays above the Cosmic gate", K.show(r.depth))
		T.eq(r.catchMeters, r.depth, "catchMeters = the landing this lift really used")
		sound(w, p, r, "Void from Cosmic Strength")
		w.decide(p, "Release")
		w.fire("Zone", p, "set", nil)
		-- a Studio override from another biome: (phase 17) the copy is stamped at the first metre of
		-- ITS OWN biome (a v2 copy needs a landing inside its biome); it saved no landing before
		r = catch(w, p, { ticket = 1, species = IMP })
		T.eq(r.depth, 500000, "the override lift lands at 500,000 m")
		T.eq(r.catchMeters, 100000, "a Void creature forced at a Cosmic landing is stamped at 100,000 m, the Void's first metre")
		T.eq(r.rate, "3000000000000000000000000000000", "and earns its neutral rate ($3No)")
		T.ok(r.oddsText == nil and r.oddsN == nil, "it was not rolled in this lift's pool: no exact-odds figure")
		w.decide(p, "Release")
		-- the 10 m floor of the dive is not a landing the Strength reached: 3 Strength = 6 m
		w.fire("Preview", p, "strength", 3)
		r = catch(w, p, { ticket = 1 })
		T.eq(r.depth, 10, "3 Strength: the dive shows the 10 m floor")
		T.eq(r.catchMeters, 6, "3 Strength: catchMeters = min(landing, 2 x Strength) = 6")
		w.decide(p, "Release")
		unchanged("after 500,000 m")
		-- deeper, then shallower, then almost no Strength
		for _, strength in ipairs({ 1600000, 60000, 26, 0 }) do
			w.fire("Preview", p, "strength", strength)
			r = catch(w, p, { ticket = 5000 })
			sound(w, p, r, "a later lift at Strength " .. strength)
			w.decide(p, "Release")
			unchanged("after a later lift at Strength " .. strength)
		end
		local snap = w.snap(p)
		T.eq(snap.cosmic.bestDepth, 3200000, "the depth record moved on to 3,200,000 m")
		-- the Cosmic rank does not touch Void copies
		w.fire("Preview", p, "cosmic", 3)
		snap = w.last("Snapshot", p)
		T.eq(snap.slots[3].rate, kept[3].rate, "rank 3: the Void copy keeps its rate")
		T.eq(snap.slots[4].rate, E(BUNNY, "Standard", "Natural", 3, 100, 500000), "rank 3: the Cosmic copy earns x1000")
	end)

	T.case("F5 (phase 17) a bait is never used up: the 100x slam and an AUTO lift leave it on the chain and get no bonus (AUTO = the base, 100x = exactly 100); a manual baited slam rolls at base + bonus with ONE size / mutation roll and one yield ticket; every route stamps the record once", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
		T.ok(w.market(p, "equip", "bread_bite") ~= nil, "Bread Bite equipped through the Market remote")
		local shop = w.snap(p)
		T.ok(shop.bait.equipped == "bread_bite" and shop.bait.owned.bread_bite == true and shop.baitShop.portions == nil, "the bait is on the chain; there is no portion counter")
		local function stillThere(label)
			T.ok(profile.bait.equipped == "bread_bite" and profile.bait.owned.bread_bite == true and profile.bait.stock == nil, label .. ": the bait is still owned and equipped, no stock")
		end
		-- AUTO: the base alone
		w.U = 0.5
		w.fire("Preview", p, "yieldTicket", 7201)
		w.fire("Begin", p, 2, { auto = true })
		w.wait(0.45)
		w.fire("Release", p, 2, 500, false)
		local auto = w.last("Result", p)
		if T.ok(auto ~= nil and auto.seq == 2 and auto.auto == true, "an AUTO lift") then
			-- (phase 17, the kit's rule; phase 16 had: base + bonus and one portion)
			T.eq(auto.baitId, nil, "AUTO: no bait bonus was applied")
			T.eq(auto.lureId, "bread_bite", "AUTO: the bait stays on the chain")
			T.eq(auto.luck, 2, "AUTO: the base 2 (not 2 + 1)")
			T.eq(auto.perfect, false, "AUTO: never a Perfect")
			T.eq(auto.feast, false, "AUTO: no Feast")
			T.eq(auto.portionsLeft, nil, "AUTO: no portion counter")
			T.eq(profile.pendingCatch and profile.pendingCatch.paid, nil, "AUTO: not caught with a paid-odds item")
			T.eq(auto.yieldPct, 175, "AUTO: yield ticket 7201 = 175 %")
			stillThere("AUTO")
			sound(w, p, auto, "AUTO")
			w.decide(p, "Release")
		end
		-- the 100x slam
		w.fire("Preview", p, "charges", 1)
		w.fire("Preview", p, "yieldTicket", 9801)
		w.fire("Begin", p, 3, { boosted = true })
		w.wait(0.5)
		w.fire("Release", p, 3, 550, false)
		local slam = w.last("Result", p)
		if T.ok(slam ~= nil and slam.seq == 3 and slam.boosted == true, "a 100x slam") then
			T.eq(slam.luck, 100, "100x: luck exactly 100")
			T.eq(slam.multiplier, 100, "100x: multiplier 100")
			T.eq(slam.baitId, nil, "100x: no bait bonus")
			T.eq(slam.lureId, "bread_bite", "100x: the bait stays on the chain")
			stillThere("100x")
			T.eq(slam.chargesAfter, 0, "one charge spent")
			T.eq(slam.yieldPct, 400, "100x: yield ticket 9801 = 400 %")
			sound(w, p, slam, "100x")
			w.decide(p, "Dock", 2)
			T.eq(w.snap(p).slots[2].rate, slam.rate, "100x: the docked copy earns the Result's rate")
			T.eq(profile.slots[2].yieldPct, 400, "100x: the slot keeps yieldPct 400")
		end
		-- a baited manual slam: Giant / Gilded from the variant stream, two spare draws must stay unused
		w.variants = { 0.99, 0.97, 0.123, 0.456 }
		w.fire("Preview", p, "yieldTicket", 4801)
		w.fire("Begin", p, 4)
		w.wait(0.5)
		local results = w.count("Result", p)
		w.fire("Release", p, 4, 550, false)
		w.fire("Release", p, 4, 550, false)
		local baited = w.last("Result", p)
		if T.ok(baited ~= nil and baited.seq == 4 and baited.baitId == "bread_bite", "a baited slam") then
			T.eq(w.count("Result", p), results + 1, "one Result for two Release messages")
			T.eq(baited.luck, 3, "a manual slam with Bread Bite: 2 + 1")
			T.eq(baited.portionsLeft, nil, "no portion counter")
			stillThere("a baited slam")
			T.eq(baited.size, "Giant", "size from the one variant roll")
			T.eq(baited.mutation, "Gilded", "mutation from the one variant roll")
			T.eq(type(w.variants) == "table" and #w.variants or -1, 2, "exactly two variant draws were used (no second roll in BaitService)")
			T.eq(baited.yieldPct, 130, "baited: yield ticket 4801 = 130 %")
			T.eq(profile.pendingCatch and profile.pendingCatch.paid, true, "marked paid-derived")
			sound(w, p, baited, "baited")
			w.variants = nil
			w.decide(p, "Dock", 3)
			local slot = profile.slots[3]
			T.ok(slot and slot.size == "Giant" and slot.mutation == "Gilded" and slot.yieldPct == 130 and slot.catchMeters == baited.catchMeters and slot.uid == baited.uid and slot.tierName == baited.tierName, "the slot holds exactly the committed record")
			T.eq(w.snap(p).slots[3].rate, baited.rate, "and earns the Result's rate")
		end
		w.variants = nil
		-- the yield ticket was for ONE catch: the next catch rolls for itself and is sound again
		w.seqNo = 4
		local plain = catch(w, p, {})
		sound(w, p, plain, "a later catch without a fixed ticket")
		w.decide(p, "Release")
		stillThere("after four more lifts")
		-- a fixed ticket outside 1..10000 is refused
		for _, bad in ipairs({ 0, 10001, 2.5, "x" }) do
			w.clear()
			w.fire("Preview", p, "yieldTicket", bad)
			T.eq(w.denied(p), "BadArguments", "Preview yieldTicket " .. tostring(bad) .. " is refused")
		end
	end)

	T.case("F6 Release / Sell / Replace pay 20 s of THAT copy's rate; earned income is settled at the old rate before a roster, pass or Cosmic rank change", function()
		local w = K.open(ctx)
		local p = w.join(41)
		w.fire("Preview", p, "yieldTicket", 10000)
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		-- Release pays the copy's own 20 s
		local r = catch(w, p, { ticket = 9001, species = KOI })
		T.eq(r.payout, "60", "a $3 Koi releases for $60")
		w.decide(p, "Release")
		T.eq(w.notice(p, "Released") and w.notice(p, "Released").coins, "60", "Released.coins")
		-- roster change: $4/s until the dock, $7/s after it
		local a = w.snap(p)
		w.wait(10)
		r = catch(w, p, { ticket = 9501, species = KOI })
		T.eq(r.rate, "3", "a 300 % Koi: $3/s")
		w.decide(p, "Dock", 2)
		local tDock = w.time
		w.wait(5)
		local b = w.snap(p)
		T.eq(K.milli(b) - K.milli(a), 4 * (ms(tDock) - ms(a.serverTime)) + 7 * (ms(b.serverTime) - ms(tDock)), "docking a second copy: the time before it is paid at $4/s, after it at $7/s")
		-- pass change: $7/s until rich, $14/s after
		a = w.snap(p)
		w.wait(10)
		w.fire("Preview", p, "pass", "rich", true)
		local tPass = w.time
		w.wait(5)
		b = w.snap(p)
		T.eq(K.milli(b) - K.milli(a), 7 * (ms(tPass) - ms(a.serverTime)) + 14 * (ms(b.serverTime) - ms(tPass)), "turning rich on: the time before it is paid at $7/s, after it at $14/s")
		w.fire("Preview", p, "pass", "rich", false)
		-- Tank sell and Replace
		local snap = w.snap(p)
		w.fire("Tank", p, "sell", { slot = 1, uid = snap.slots[1].uid })
		T.eq(w.notice(p, "Sold") and w.notice(p, "Sold").coins, "80", "Tank sell: the $4 copy pays $80")
		r = catch(w, p, { ticket = 1, species = KOI })
		w.wait(30)
		w.fire("Decision", p, r.catchId, "Replace", 2, snap.slots[2].uid)
		T.eq(w.notice(p, "Swapped") and w.notice(p, "Swapped").sold, "60", "Replace: the $3 copy is sold for $60")
		-- Cosmic rank change: only a Prismwake Sovereign in the tank ($125Ud/s, then x10)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 250000)
		r = catch(w, p, { ticket = 1, species = SOVEREIGN })
		T.eq(r.rate, "125" .. string.rep("0", 36), "a Standard Natural Sovereign: $125Ud/s")
		w.decide(p, "Dock", 1)
		w.fire("Preview", p, "coins", 0)
		a = w.snap(p)
		w.wait(10)
		w.fire("Preview", p, "cosmic", 1)
		local tRank = w.time
		T.eq(w.last("Snapshot", p).slots[1].rate, "125" .. string.rep("0", 37), "rank 1: $1.25Dd/s")
		w.wait(5)
		b = w.snap(p)
		-- every amount is a multiple of 10^33 here (rate x ms / 1000): compare the heads as whole numbers
		local function head(s)
			if s == "0" then
				return 0
			end
			if #s <= 33 or string.sub(s, -33) ~= string.rep("0", 33) then
				return nil
			end
			return tonumber(string.sub(s, 1, #s - 33))
		end
		local ha, hb = head(a.coins), head(b.coins)
		if T.ok(ha ~= nil and hb ~= nil and a.milli == 0 and b.milli == 0, "the wallet is a whole multiple of 10^33", K.show(a.coins) .. " -> " .. K.show(b.coins)) then
			T.eq(hb - ha, 125 * (ms(tRank) - ms(a.serverTime)) + 1250 * (ms(b.serverTime) - ms(tRank)), "buying a Cosmic rank: the time before it is paid at x1, after it at x10 (in 10^33 dollars)")
		end
	end)

	T.case("F7 the one Income table feeds the shops: 12 bait prices ((phase 17) one tap on the Market remote buys and equips a PERMANENT bait: the exact price leaves $0), 3 Cosmic costs at 650,000 / 1,500,000 / 3,200,000 m, the Aurora Pearl stays $500", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local profile = w.LiftService.getProfile(p)
		local snap = w.snap(p)
		T.eq(#snap.baitShop.items, 12, "12 foods")
		T.eq(snap.aurora and snap.aurora.price, "500", "the Aurora Pearl: $500")
		for i, food in ipairs(X.bait) do
			local item = snap.baitShop.items[i] or {}
			T.eq(item.id, food[1], "food " .. i .. " id")
			T.eq(item.name, food[2], "food " .. i .. " name")
			T.eq(item.price, food[5], "food " .. i .. " pack price (snapshot.baitShop)")
			T.eq(item.bonus, food[6], "food " .. i .. " added luck (unchanged)")
			T.eq(item.depth, food[4], "food " .. i .. " first landing")
			T.ok(item.permanent == true and item.uses == nil and item.stock == nil, "food " .. i .. ": permanent, no pack size")
			w.fire("Preview", p, "landed", food[4])
			w.fire("Preview", p, "coins", food[5])
			local short, shortWhy = w.market(p, "buy", food[1], w.Cash.BigCash.add(food[5], "1"))
			T.ok(short == nil and shortWhy == "Refresh" and profile.coins == food[5], "food " .. i .. ": a displayed price one dollar off is refused (Refresh), nothing spent")
			local state, why = w.market(p, "buy", food[1], food[5])
			if T.ok(type(state) == "table", "food " .. i .. ": one tap buys it", tostring(why)) then
				local bought = w.notice(p, "Bought")
				T.ok(bought ~= nil and bought.id == food[1] and bought.price == food[5] and bought.permanent == true and bought.stock == nil, "food " .. i .. ": bought for its exact price, for good", bought and K.show(bought.price) or ("Denied " .. tostring(w.denied(p))))
				T.ok(state.owned[food[1]] == true and state.equipped == food[1] and state.cash == "0", "food " .. i .. ": owned, equipped, cash 0 in the shop state")
				T.eq(profile.coins, "0", "food " .. i .. ": the exact price leaves $0")
				T.ok(w.count("BaitOffer", p) == 0 and #w.prompts == 0, "food " .. i .. ": no quote, no prompt")
			end
			w.clear()
		end
		-- Cosmic ranks (the Cosmic Ocean must be reachable: 250,000 Strength; the rank needs the LANDED depth)
		w.fire("Preview", p, "strength", 250000)
		for stage, c in ipairs(X.cosmic) do
			snap = w.snap(p)
			T.eq(snap.cosmic.next and snap.cosmic.next.price, c[2], "Cosmic rank " .. stage .. " price (snapshot.cosmic.next)")
			T.eq(snap.cosmic.next and snap.cosmic.next.stage, stage, "Cosmic rank " .. stage .. " is next")
			w.fire("Preview", p, "landed", c[1] - 1)
			w.fire("Preview", p, "coins", c[2])
			w.fire("Shop", p, "buyCosmic")
			T.eq(w.denied(p), "NeedDepth", "rank " .. stage .. ": one metre short of " .. c[1] .. " m is refused")
			T.eq(w.notice(p, "Denied") and w.notice(p, "Denied").needDepth, c[1], "rank " .. stage .. ": Denied.needDepth")
			w.fire("Preview", p, "landed", c[1])
			w.clear()
			w.fire("Shop", p, "buyCosmic")
			local bought = w.notice(p, "Bought")
			T.ok(bought ~= nil and bought.kind == "cosmic" and bought.stage == stage and bought.price == c[2] and bought.multiplier == c[3], "rank " .. stage .. ": bought for its exact price", bought and K.show(bought.price) or ("Denied " .. tostring(w.denied(p))))
			T.eq(profile.coins, "0", "rank " .. stage .. ": the exact price leaves $0")
			T.eq(profile.paid and profile.paid.cosmic and profile.paid.cosmic["s" .. stage], c[2], "rank " .. stage .. ": the price paid is on record")
		end
	end)

	T.case("F8 odds data: (phase 17) the bait Details quote of the Market remote, the Lucky Shop / 100x odds payload and the snapshot carry specimen = Income.disclosure (sizes, mutations, yields, Void bands, Cosmic multiplier)", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		local function find(value, depth, path, seen)
			if type(value) ~= "table" or depth > 5 or seen[value] then
				return nil
			end
			seen[value] = true
			if type(value.specimen) == "table" then
				return value.specimen, path .. ".specimen"
			end
			for k, v in pairs(value) do
				local hit, where = find(v, depth + 1, path .. "." .. tostring(k), seen)
				if hit then
					return hit, where
				end
			end
			return nil
		end
		local function good(spec, label, multiplier, bands)
			if not T.ok(type(spec) == "table", label .. ": carries `specimen`") then
				return
			end
			T.eq(type(spec.yields) == "table" and #spec.yields or 0, 9, label .. ": 9 yields")
			for i, y in ipairs(X.yields) do
				local row = type(spec.yields) == "table" and spec.yields[i] or {}
				T.ok(row.pct == y[1] and row.weight == y[2], label .. ": yield " .. y[1] .. " % weight " .. y[2])
			end
			for i, s in ipairs(X.sizes) do
				local row = type(spec.sizes) == "table" and spec.sizes[i] or {}
				T.ok(row.name == s[1] and row.weight == s[2], label .. ": size " .. s[1] .. " weight " .. s[2])
			end
			for i, s in ipairs(X.mutations) do
				local row = type(spec.mutations) == "table" and spec.mutations[i] or {}
				T.ok(row.name == s[1] and row.weight == s[2], label .. ": mutation " .. s[1] .. " weight " .. s[2])
			end
			T.eq(spec.cosmicMultiplier, multiplier, label .. ": Cosmic multiplier")
			T.eq(spec.totalPerRoll, 10000, label .. ": totalPerRoll")
			if bands ~= nil then
				T.eq(type(spec.voidBands) == "table" and #spec.voidBands or -1, bands, label .. ": Void bands listed")
			end
		end
		-- the snapshot
		local snap = w.snap(p)
		local spec, where = find(snap, 0, "snapshot", {})
		good(spec, "snapshot (" .. tostring(where) .. ")", 1, nil)
		-- the Bait Shop quote, in the Shallows and in the Void
		local q = w.market(p, "details", "bread_bite")
		good(type(q) == "table" and q.specimen or nil, "Market details quote (Shallows)", 1, 0)
		w.fire("Preview", p, "strength", 75000)
		w.fire("Preview", p, "landed", 150000)
		w.fire("Preview", p, "cosmic", 2)
		q = w.market(p, "details", "voidberry")
		good(type(q) == "table" and q.specimen or nil, "Market details quote (The Void, rank 2)", 100, 8)
		T.eq(w.count("BaitOffer", p), 0, "the retired BaitOffer remote is never fired")
		if type(q) == "table" and type(q.specimen) == "table" then
			T.eq(q.specimen.targetMeters, 150000, "Void quote: targetMeters = the landing the next slam uses")
			T.eq(q.specimen.depthFactor, 2, "Void quote: depthFactor x2 at 150,000 m")
			for i, band in ipairs(q.specimen.voidBands or {}) do
				local row = X.void[i]
				T.ok(band.minMeters == row[1] and band.maxMeters == row[2] and band.multiplier == row[3], "Void quote: band " .. i .. " = Void.csv")
			end
		end
		-- the Lucky Shop offer (the 100x slam odds payload)
		local mark = #w.sent
		w.fire("Shop", p, "offer", "slam_1")
		local found, path = nil, nil
		for i = mark + 1, #w.sent do
			local m = w.sent[i]
			if m.player == p and m.name ~= "Snapshot" then
				for a = 1, m.args.n or #m.args do
					local hit, at = find(m.args[a], 0, m.name .. "[" .. a .. "]", {})
					if hit then
						found, path = hit, at
					end
				end
			end
		end
		good(found, "Lucky Shop offer slam_1 (" .. tostring(path) .. ")", 100, nil)
	end)

	T.case("F10 the committed record goes through Carry, the carry deadline, the decision deadline and leaving unchanged; a gym price quote expires; (phase 17) the old bait quote path is gone", function()
		local w = K.open(ctx, { store = "memory", pier = true })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		-- Carry, then Dock
		local r = catch(w, p, { ticket = 10000, species = KOI })
		w.wait(30)
		w.fire("Decision", p, r.catchId, "Carry")
		T.ok(w.notice(p, "Carrying") ~= nil, "the catch is carried")
		T.eq(profile.pendingCatch and profile.pendingCatch.yieldPct, 400, "carried: pendingCatch.yieldPct stays 400")
		T.eq(w.last("Snapshot", p).pending and w.last("Snapshot", p).pending.rate, "4", "carried: snapshot.pending.rate")
		w.fire("Decision", p, r.catchId, "Dock", 2)
		T.eq(profile.slots[2] and profile.slots[2].yieldPct, 400, "docked from the hand: yieldPct 400")
		T.eq(w.snap(p).slots[2].rate, "4", "docked from the hand: $4/s")
		-- Carry, then Release from the hand
		r = catch(w, p, { ticket = 9001, species = KOI })
		w.wait(30)
		w.fire("Decision", p, r.catchId, "Carry")
		w.fire("Decision", p, r.catchId, "Release")
		T.eq(w.notice(p, "Released") and w.notice(p, "Released").coins, "60", "released from the hand: 20 s of its own $3/s")
		-- leaving with an undecided catch: it is docked with its record
		r = catch(w, p, { ticket = 9501, species = KOI, size = "Large", mutation = "Gilded" })
		T.eq(r.yieldPct, 300, "ticket 9501: 300 %")
		T.eq(r.rate, K.expectRate(R, KOI, "Large", "Gilded", 0, 300, r.catchMeters), "a Large Gilded Koi at 300 %: Python rate")
		w.leave(p)
		local doc = w.backend.docs.u_41
		local found = nil
		for _, slot in ipairs(doc.data.slots) do
			if slot and slot.size == "Large" and slot.mutation == "Gilded" then
				found = slot
			end
		end
		T.eq(doc.data.pendingCatch, nil, "leaving settles the pending catch")
		T.ok(found ~= nil and found.yieldPct == 300 and found.catchMeters == r.catchMeters, "the catch was docked on leaving with its saved yield and landing", found and K.show(found.yieldPct) or "not in the stored tank")
		local backend, leftAt = w.backend, w.time
		w.close()
		-- quotes expire
		local w2 = K.open(ctx, { backend = backend, jobId = "job-2", pier = true })
		w2.time = leftAt + 60
		local p2 = w2.join(41)
		local profile2 = w2.LiftService.getProfile(p2)
		w2.fire("Preview", p2, "coins", 1000)
		-- (phase 17) there is no bait quote to expire: the old path answers "Gone" and buys nothing
		w2.fire("Shop", p2, "baitQuote", "bread_bite")
		local gotId, q = w2.last("BaitOffer", p2)
		T.ok(gotId == "bread_bite" and q == nil, "a stale client's baitQuote is answered with no quote")
		w2.wait(21)
		w2.fire("Shop", p2, "baitBuy", { id = "bread_bite", key = "x" })
		T.eq(w2.denied(p2), "Gone", "the old baitBuy is gone")
		T.ok(profile2.bait.owned.bread_bite == nil and profile2.bait.stock == nil and profile2.coins == "1000", "and buys nothing")
		w2.move(p2, "training")
		local quote = w2.gym(p2, "Quote")
		T.ok(quote ~= nil and type(quote.quote) == "string", "a gym quote at $1000+")
		local bars = profile2.gym.barId
		local late = w2.gym(p2, "Buy", quote and quote.quote or "x", 16)
		T.ok(late == nil or late.purchased == false, "a gym quote older than 15 s buys nothing")
		T.eq(profile2.gym.barId, bars, "the bar is unchanged")
	end)

	T.case("F11 one server yield ticket per committed catch on every route (first Koi, manual, Perfect, AUTO, 100x, baited); none for a cancelled or refused lift: nine tickets give the nine yields in order", function()
		local w = K.open(ctx, { pier = true })
		local tickets = { 1, 3001, 4801, 6001, 7201, 8201, 9001, 9501, 9801 }
		local wantPct = { 100, 115, 130, 150, 175, 200, 250, 300, 400 }
		w.yieldTickets = table.clone(tickets) -- the harness's stand-in for the server's own yield stream
		local p = w.join(41)
		local got, seq = {}, 0
		local function lift(hold, options, label)
			seq += 1
			w.fire("Begin", p, seq, options)
			w.wait(hold)
			w.fire("Release", p, seq, hold * 1000 + 50, false)
			local r = w.last("Result", p)
			if r == nil or r.seq ~= seq then
				error(label .. ": no Result (Denied " .. tostring(w.denied(p)) .. ")", 0)
			end
			table.insert(got, r)
			local n = #got
			T.eq(r.yieldPct, wantPct[n], label .. ": ticket " .. tostring(tickets[n]) .. " = " .. tostring(wantPct[n]) .. " %")
			T.eq(#w.yieldTickets, #tickets - n, label .. ": one ticket per catch so far")
			T.eq(r.rate, K.expectRate(R, r.speciesId, r.size, r.mutation, 0, r.yieldPct, r.catchMeters), label .. ": rate = Python")
			return r
		end
		w.U = 0.5
		lift(0.5, nil, "the first Koi")
		if #w.yieldTickets ~= #tickets - 1 then
			T.note("F11: this harness has no w.yieldTickets stand-in for the server's yield stream: the rest is skipped")
			return
		end
		w.decide(p, "Dock", 1)
		lift(0.5, nil, "a manual slam")
		w.decide(p, "Release")
		seq += 1
		w.fire("Begin", p, seq)
		w.fire("Cancel", p, seq)
		T.eq(#w.yieldTickets, 7, "a cancelled lift draws no ticket")
		local perfect = lift(1.1, nil, "a Perfect slam")
		T.eq(perfect.perfect, true, "(it was a Perfect)")
		w.decide(p, "Release")
		local auto = lift(0.45, { auto = true }, "an AUTO lift")
		T.eq(auto.auto, true, "(it was an AUTO lift)")
		w.decide(p, "Release")
		seq += 1
		w.fire("Begin", p, seq, { boosted = true })
		w.fire("Release", p, seq, 100, false)
		w.fire("Cancel", p, seq)
		T.eq(#w.yieldTickets, 5, "a 100x slam without a charge draws no ticket")
		T.eq(w.last("Result", p).seq, auto.seq, "and gives no Result")
		w.fire("Preview", p, "charges", 2)
		local slam = lift(0.5, { boosted = true }, "a 100x slam")
		T.eq(slam.boosted, true, "(it was a 100x slam)")
		w.decide(p, "Release")
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
		w.market(p, "equip", "bread_bite")
		local baited = lift(0.5, nil, "a baited slam")
		T.eq(baited.baitId, "bread_bite", "(it used the bait's bonus)")
		w.decide(p, "Release")
		lift(1.1, nil, "a baited Perfect slam")
		w.decide(p, "Release")
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 0 }) -- (phase 17: a bare chain again)
		lift(0.5, nil, "a bare slam")
		w.decide(p, "Release")
		lift(0.5, { boosted = true }, "a second 100x slam")
		w.decide(p, "Release")
		T.eq(#w.yieldTickets, 0, "nine catches drew nine tickets")
	end)

	T.case("F9 a live server has no yieldTicket: the Preview remote is not connected and a fired Preview changes nothing; the catch still gets one valid yield", function()
		local w = K.open(ctx, { isStudio = false, store = "memory", forcePreviewRemote = true })
		T.eq(#w.events.Preview.OnServerEvent.handlers, 0, "Preview is not connected on a live server")
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "yieldTicket", 1)
		w.fire("Preview", p, "coins", 99)
		T.eq(profile.coins, "0", "Preview does nothing on a live server")
		w.yieldTickets = { 10000 } -- the harness's stand-in for the server's own yield stream
		local r = w.lift(p, 1, 0.5)
		if r and type(w.yieldTickets) == "table" and #w.yieldTickets == 0 then
			T.eq(r.yieldPct, 400, "the server's own ticket 10000 (not the Preview's 1) decides: 400 %")
			T.eq(r.rate, "4", "a $4/s first Koi")
		end
		T.ok(r ~= nil and VALID[r.yieldPct] == true, "the first Koi on a live server has a valid yield", r and K.show(r.yieldPct) or "no Result")
		if r then
			T.eq(r.rate, E(KOI, "Standard", "Natural", 0, r.yieldPct, 0), "and earns the rate of that yield")
			T.eq(r.catchMeters, 0, "catchMeters 0")
		end
	end)
end
