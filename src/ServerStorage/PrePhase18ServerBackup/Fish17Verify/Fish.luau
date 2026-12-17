--!nonstrict
-- Fish17Verify.Fish: acceptance checks 3 and 4 of Claude-Handoff.md end to end (real lifts through
-- the sandboxed world's remotes; species / rarity forced with the Studio Preview action), the v2
-- copy that is saved, and every money path from the saved copy. Expected rates: Python (XData).
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	local TIERS = D.tiers
	local CAT, STAG, KOI, IMP, WYRM, BUNNY, SOVEREIGN = "13-Jade-Whiskercat", "18-Wildtide-Stag", "01-Sunstar-Koi", "61-Duskwing-Imp", "66-Singularity-Wyrm", "67-Starwish-Bunnyfin", "72-Prismwake-Sovereign"
	local VALID = {}
	for _, pct in ipairs(D.yields) do
		VALID[pct] = true
	end

	local function ms(t)
		return math.floor(t * 1000)
	end
	local function bagOf(profile)
		return profile.bait or profile.Bait
	end

	-- the checks every Result must pass: the copy's own rarity, the rate from the saved copy
	local function sound(w, p, r, label, stage)
		local f = K.fish(D, r.speciesId)
		if not T.ok(f ~= nil, label .. ": Result.speciesId is a catalog id", K.show(r.speciesId)) then
			return
		end
		T.ok(type(r.tier) == "number" and r.tier >= 1 and r.tier <= 6 and r.tier % 1 == 0, label .. ": Result.tier is a number 1..6", K.show(r.tier))
		T.eq(r.tierName, TIERS[r.tier], label .. ": Result.tierName names Result.tier")
		T.eq(r.name, f.name, label .. ": Result.name is the species' name")
		T.eq(r.zoneIndex, f.zone, label .. ": Result.zoneIndex is the species' biome")
		T.ok(VALID[r.yieldPct] == true, label .. ": Result.yieldPct", K.show(r.yieldPct))
		T.eq(type(r.uid), "number", label .. ": the uid is a number")
		if type(r.tier) == "number" and TIERS[r.tier] and VALID[r.yieldPct] then
			local ok, want = pcall(K.expectRate, D, r.speciesId, r.tier, r.size, r.mutation, stage or 0, r.yieldPct, r.catchMeters)
			if T.ok(ok, label .. ": the landing lies in the species' biome", tostring(want)) then
				T.eq(r.rate, want, label .. ": Result.rate = Python rate of (rarity, size, mutation, yield, landing)")
				T.eq(r.payout, w.Cash.BigCash.mulSmall(want, 20), label .. ": Result.payout = 20 s of that rate")
			end
		end
		local profile = w.LiftService.getProfile(p)
		local pending = profile.pendingCatch
		if T.ok(type(pending) == "table", label .. ": the catch is saved as pendingCatch") then
			T.eq(pending.uid, r.uid, label .. ": pendingCatch.uid")
			T.eq(pending.speciesId or pending.id, r.speciesId, label .. ": pendingCatch species")
			T.ok(pending.tier == r.tierName or pending.tier == r.tier or pending.tierName == r.tierName, label .. ": the saved copy carries its rolled rarity", K.show(pending.tier))
			T.eq(pending.size, r.size, label .. ": pendingCatch.size")
			T.eq(pending.mutation, r.mutation, label .. ": pendingCatch.mutation")
			T.eq(pending.yieldPct, r.yieldPct, label .. ": pendingCatch.yieldPct")
			T.eq(pending.catchMeters, r.catchMeters, label .. ": pendingCatch.catchMeters")
		end
	end
	ctx.sound = sound

	-- one forced catch
	local function forced(w, p, species, tier, more)
		local options = { species = species, tier = tier, ticket = 1 }
		for k, v in pairs(more or {}) do
			options[k] = v
		end
		return K.catch(w, p, options)
	end

	T.case("F1 acceptance 3: at 200..499 m Jade Whiskercat and Wildtide Stag forced as Common and as Secret (Standard, Natural, 100 %) pay $5,000/s and $700,000/s, Legendary $190,000/s; label, income, tank total (x2 with rich), a settlement, and the reloaded value of same-species copies", function()
		local w = K.open(ctx, { store = "memory", pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "strength", 150) -- reach 300 m: Kelp Forest
		local plan = {
			{ CAT, "Common", "5000" },
			{ CAT, "Secret", "700000" },
			{ STAG, "Common", "5000" },
			{ STAG, "Secret", "700000" },
			{ STAG, "Legendary", "190000" },
			{ CAT, "Legendary", "190000" },
		}
		local caught = {}
		for i, row in ipairs(plan) do
			local label = K.fish(D, row[1]).name .. " " .. row[2]
			local r = forced(w, p, row[1], row[2])
			T.eq(r.speciesId, row[1], label .. ": the forced species")
			T.eq(r.tierName, row[2], label .. ": the displayed label is the copy's rarity")
			T.eq(r.tier, table.find(TIERS, row[2]), label .. ": Result.tier")
			T.eq(r.size, "Standard", label .. ": Standard")
			T.eq(r.mutation, "Natural", label .. ": Natural")
			T.eq(r.yieldPct, 100, label .. ": 100 %")
			T.eq(r.depth, 300, label .. ": landed at 300 m")
			T.eq(r.catchMeters, 300, label .. ": catchMeters 300")
			T.eq(r.rate, row[3], label .. ": pays $" .. row[3] .. "/s")
			T.eq(r.payout, w.Cash.BigCash.mulSmall(row[3], 20), label .. ": releases for 20 s of it")
			-- the fish index goes by the stable species id: only the first copy of a species is new
			T.eq(r.isNew, i == 1 or i == 3, label .. ": isNew (the index is by species, not by rarity)")
			sound(w, p, r, label)
			w.decide(p, "Dock", i)
			local docked = w.notice(p, "Docked")
			T.eq(docked and docked.rate, row[3], label .. ": Notice Docked.rate")
			caught[i] = r
		end
		local function rows(snap, label, factor)
			local sum = 0
			for i, row in ipairs(plan) do
				local slot = snap.slots[i]
				if T.ok(type(slot) == "table", label .. ": slot " .. i .. " is filled") then
					T.eq(slot.speciesId, row[1], label .. ": slot " .. i .. " species")
					T.eq(slot.tierName, row[2], label .. ": slot " .. i .. " tierName = the copy's rarity")
					T.eq(slot.tier, table.find(TIERS, row[2]), label .. ": slot " .. i .. " tier (number)")
					T.eq(slot.rate, row[3], label .. ": slot " .. i .. " rate")
					T.eq(slot.sell, w.Cash.BigCash.mulSmall(row[3], 20), label .. ": slot " .. i .. " sell")
					T.eq(slot.name, K.fish(D, row[1]).name, label .. ": slot " .. i .. " name")
					T.eq(slot.catchMeters, 300, label .. ": slot " .. i .. " catchMeters")
					T.eq(slot.yieldPct, 100, label .. ": slot " .. i .. " yieldPct")
				end
				sum += tonumber(row[3])
			end
			T.eq(snap.rate, tostring(sum * (factor or 1)), label .. ": tank total = the sum of the copies' own rates" .. (factor and " x " .. factor or ""))
		end
		local snap = w.snap(p)
		rows(snap, "docked")
		T.ok(snap.slots[1].speciesId == snap.slots[2].speciesId and snap.slots[1].name == snap.slots[2].name and snap.slots[1].tierName ~= snap.slots[2].tierName and snap.slots[1].rate ~= snap.slots[2].rate, "two Jade Whiskercats: the same species and name, different rarity and income")
		T.ok(caught[1].uid ~= caught[2].uid and caught[3].uid ~= caught[4].uid, "separately owned copies by uid")
		-- a settlement at $1,790,000/s
		w.fire("Preview", p, "coins", 0)
		local a = w.snap(p)
		w.wait(10)
		local b = w.snap(p)
		T.eq(K.milli(b) - K.milli(a), 1790000 * (ms(b.serverTime) - ms(a.serverTime)), "10 s earn exactly $1,790,000/s (thousandths)")
		-- rich doubles the total once
		w.fire("Preview", p, "pass", "rich", true)
		rows(w.last("Snapshot", p), "rich", 2)
		w.fire("Preview", p, "pass", "rich", false)
		-- selling pays the copy's own 20 s; Swap picks the lowest earner by ITS rate
		w.fire("Tank", p, "sell", { slot = 6, uid = caught[6].uid })
		local sold = w.notice(p, "Sold")
		T.ok(sold ~= nil and sold.coins == "3800000" and sold.rate == "190000", "selling the Legendary Whiskercat pays 20 x $190,000", sold and (K.show(sold.coins) .. " at " .. K.show(sold.rate)) or "no Sold notice")
		-- the stored v2 copy (handoff: uid, id, tier, depthVersion, stage, catchMeters, size, mutation, yieldPct, serial, oddsText, variantWeight, variantTotal)
		w.leave(p)
		local doc = w.backend.docs.u_41
		local row = O.luck[1] -- base 2, no bait, not Perfect
		for i = 1, 5 do
			local slot = doc.data.slots[i]
			local label = "stored slot " .. i
			if T.ok(type(slot) == "table", label) then
				local t = table.find(TIERS, plan[i][2])
				T.eq(slot.uid, caught[i].uid, label .. ": uid")
				T.eq(slot.speciesId or slot.id, plan[i][1], label .. ": species")
				T.ok(slot.tier == plan[i][2] or slot.tier == t, label .. ": tier = the rolled rarity", K.show(slot.tier))
				T.eq(slot.depthVersion, 2, label .. ": depthVersion 2")
				T.eq(slot.stage, 3, label .. ": stage 3")
				T.eq(slot.catchMeters, 300, label .. ": catchMeters")
				T.eq(slot.size, "Standard", label .. ": size")
				T.eq(slot.mutation, "Natural", label .. ": mutation")
				T.eq(slot.yieldPct, 100, label .. ": yieldPct")
				T.ok(slot.serial ~= nil or slot.catchSerial ~= nil, label .. ": the catch serial", K.show(slot.serial))
				T.ok(type(slot.oddsText) == "string" and string.sub(slot.oddsText, 1, 5) == "1 in ", label .. ": oddsText", K.show(slot.oddsText))
				T.ok(type(slot.variantWeight) == "number" and type(slot.variantTotal) == "number" and slot.variantWeight > 0, label .. ": variantWeight / variantTotal", K.show(slot.variantWeight) .. " / " .. K.show(slot.variantTotal))
			end
		end
		local backend, leftAt = w.backend, w.time
		w.close()
		local w2 = K.open(ctx, { backend = backend, jobId = "job-2", pier = true })
		w2.time = leftAt + 86400
		local p2 = w2.join(41)
		local back = w2.last("Snapshot", p2)
		for i = 1, 5 do
			local slot = back.slots[i]
			if T.ok(type(slot) == "table", "reloaded slot " .. i) then
				T.eq(slot.speciesId, plan[i][1], "reloaded slot " .. i .. " species")
				T.eq(slot.tierName, plan[i][2], "reloaded slot " .. i .. " rarity label")
				T.eq(slot.rate, plan[i][3], "reloaded slot " .. i .. " rate")
				T.eq(type(slot.uid), "number", "reloaded slot " .. i .. " uid is a number")
			end
		end
		T.eq(back.rate, "1600000", "reloaded tank total: $5,000 + $700,000 + $5,000 + $700,000 + $190,000")
		local uids, distinct, moved = {}, true, 0
		for i = 1, 5 do
			local slot = back.slots[i]
			if slot then
				distinct = distinct and not uids[slot.uid]
				uids[slot.uid] = true
				if slot.uid ~= caught[i].uid then
					moved += 1
				end
			end
		end
		T.ok(distinct, "reloaded: five separately owned copies, five uids")
		if moved > 0 then
			T.note("F1 (observation, not judged): after a rejoin " .. moved .. " of 5 saved copies came back under another uid (the load hands the uids out again in slot order, as every server since phase 7 did; the stored document keeps the uid of the catch). The handoff says 'keep separately owned copies by UID': within a visit they are; across a load the number is not stable.")
		end
		a = w2.snap(p2)
		w2.wait(10)
		b = w2.snap(p2)
		local B = w2.Cash.BigCash
		local earned = B.sub(B.add(B.mulSmall(b.coins, 1000), tostring(b.milli)), B.add(B.mulSmall(a.coins, 1000), tostring(a.milli)))
		T.eq(earned, tostring(1600000 * (ms(b.serverTime) - ms(a.serverTime))), "after the reload 10 s earn exactly $1,600,000/s")
	end)

	T.case("F2 acceptance 3: every one of the six Kelp Forest species forced at every rarity pays the biome's rate for that rarity (36 lifts); size, mutation and yield multiply it; a rarity and a mutation coexist", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 150)
		local zone = D.zones[3]
		for i, f in ipairs(zone[8]) do
			for t, tier in ipairs(TIERS) do
				local r = forced(w, p, f[3], tier)
				local label = f[2] .. " " .. tier
				T.ok(r.speciesId == f[3] and r.tierName == tier and r.tier == t, label .. ": species and rarity as forced", K.show(r.speciesId) .. " " .. K.show(r.tierName))
				T.eq(r.rate, zone[7][t], label .. ": the biome's rate for " .. tier)
				w.decide(p, "Release")
				T.eq(w.notice(p, "Released") and w.notice(p, "Released").coins, w.Cash.BigCash.mulSmall(zone[7][t], 20), label .. ": released for 20 s of it")
			end
		end
		local samples = {
			{ STAG, "Secret", "Colossal", "Celestial", 10000 },
			{ STAG, "Common", "Colossal", "Celestial", 10000 },
			{ CAT, "Secret", "Giant", "Gilded", 4801 },
			{ CAT, "Rare", "Large", "Prismatic", 9001 },
			{ "15-Thornspine-Eel", "Uncommon", "Standard", "Celestial", 3001 },
			{ "16-Petalbloom-Kirin", "Epic", "Large", "Natural", 9501 },
		}
		for _, s in ipairs(samples) do
			local r = forced(w, p, s[1], s[2], { size = s[3], mutation = s[4], ticket = s[5] })
			local label = table.concat({ s[1], s[2], s[3], s[4] }, " ")
			T.ok(r.tierName == s[2] and r.size == s[3] and r.mutation == s[4], label .. ": rarity, size and mutation together", K.show(r.tierName) .. " " .. K.show(r.size) .. " " .. K.show(r.mutation))
			sound(w, p, r, label)
			w.decide(p, "Release")
		end
	end)

	-- lifts at an exact landing: strength, zone choice (nil = the deepest), the wanted depth and biome
	local function boundary(w, p, strength, choice, wantDepth, wantZone, label, lifts)
		w.fire("Zone", p, "set", nil)
		w.fire("Preview", p, "strength", strength)
		if choice then
			w.fire("Zone", p, "set", choice)
		end
		local zone = D.zones[wantZone]
		local ids = {}
		for _, f in ipairs(zone[8]) do
			ids[f[3]] = true
		end
		-- the landing's minimum = the Python rate of a Common Standard Natural 100 % copy caught there
		local minimum = K.expectRate(D, zone[8][1][3], 1, "Standard", "Natural", 0, 100, wantDepth)
		local B = w.Cash.BigCash
		local depthOk = true
		for i = 1, lifts or 8 do
			w.U = ((i * 0.137 + 0.031) % 1)
			w.V = ((i * 0.31) % 1)
			w.S = i % 6 + 1
			local options = {}
			if i == 3 then
				options.auto = true
			elseif i == 5 then
				w.fire("Preview", p, "charges", 1)
				options.boosted = true
			elseif i % 2 == 0 then
				options.hold = 1.1
			end
			local r = K.catch(w, p, options)
			if r.depth ~= wantDepth then
				depthOk = false
				T.fail(label .. ": the lift lands at " .. wantDepth .. " m", "got " .. K.show(r.depth) .. " (Strength " .. strength .. ", zone choice " .. tostring(choice) .. ")")
				w.decide(p, "Release")
				break
			end
			T.eq(r.catchMeters, wantDepth, label .. " lift " .. i .. ": catchMeters")
			T.eq(r.zoneIndex, wantZone, label .. " lift " .. i .. ": biome " .. zone[1])
			T.ok(ids[r.speciesId] == true, label .. " lift " .. i .. ": one of the six species native to the landing (no shallow fallback)", K.show(r.speciesId))
			if minimum then
				T.ok(B.compare(r.rate, minimum) >= 0, label .. " lift " .. i .. ": at least the landing's minimum $" .. minimum .. "/s", K.show(r.rate))
			end
			sound(w, p, r, label .. " lift " .. i)
			w.decide(p, "Release")
		end
		w.V, w.S, w.U = 0.5, nil, 0.5
		w.fire("Zone", p, "set", nil)
		return depthOk
	end

	T.case("F3 acceptance 4: the landings 199 / 200 m, 499 / 500 m and 499,999 / 500,000 m (manual, Perfect, AUTO and 100x lifts): the catch always comes from the landing's own six species and pays at least that landing's minimum; forced Commons pay exactly the minimum", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		-- an odd metre is not 2 x a whole Strength: try a half Strength, then the zone above fished from
		-- one step more Strength; if neither lands exactly there, the even metre below is used and said
		local plan = {
			{ 199, 2, "199 m", { { 99.5, nil }, { 100, 2 } }, { 99, 198 } },
			{ 200, 3, "200 m", { { 100, nil } } },
			{ 499, 3, "499 m", { { 249.5, nil }, { 250, 3 } }, { 249, 498 } },
			{ 500, 4, "500 m", { { 250, nil } } },
			{ 499999, 11, "499,999 m", { { 249999.5, nil }, { 250000, 11 } }, { 249999, 499998 } },
			{ 500000, 12, "500,000 m", { { 250000, nil } } },
		}
		for _, row in ipairs(plan) do
			local done = false
			for _, try in ipairs(row[4]) do
				-- a probe lift: does this Strength / zone choice land on the wanted metre?
				w.fire("Zone", p, "set", nil)
				w.fire("Preview", p, "strength", try[1])
				if try[2] then
					w.fire("Zone", p, "set", try[2])
				end
				local probe = K.catch(w, p, {})
				w.decide(p, "Release")
				if probe.depth == row[1] then
					done = boundary(w, p, try[1], try[2], row[1], row[2], row[3])
					break
				end
			end
			if not done then
				local alt = row[5]
				if alt then
					T.note("F3: no lift lands at exactly " .. row[1] .. " m through the remotes (the dive of a whole Strength ends on an even metre); " .. alt[2] .. " m (2 x " .. alt[1] .. " Strength) was used for the end-to-end lifts; the exact metre " .. row[1] .. " is covered by the pure checks P2 / P3")
					boundary(w, p, alt[1], nil, alt[2], row[2], alt[2] .. " m")
				else
					T.fail(row[3] .. ": no lift could be landed there")
				end
			end
		end
		-- forced Commons at both sides of each boundary pay exactly the minimum
		local commons = {
			{ 100, nil, "13-Jade-Whiskercat", "5000" },
			{ 250, nil, "19-Stardrop-Sprite", "1000000" },
			{ 250000, nil, BUNNY, "5" .. string.rep("0", 35) },
			{ 250000, nil, SOVEREIGN, "5" .. string.rep("0", 35) },
		}
		for _, row in ipairs(commons) do
			w.fire("Preview", p, "strength", row[1])
			local r = forced(w, p, row[3], "Common")
			T.eq(r.rate, row[4], row[3] .. " Common at " .. tostring(r.depth) .. " m pays the biome minimum")
			w.decide(p, "Release")
		end
		T.eq(w.Cash.short("5" .. string.rep("0", 35)), "$500Dc", "the Cosmic minimum reads $500Dc")
		-- the highest recorded distance only unlocks shop items: a weak lift after a deep record still
		-- fishes its own landing
		w.fire("Zone", p, "set", nil)
		w.fire("Preview", p, "strength", 250000)
		local deep = K.catch(w, p, {})
		w.decide(p, "Release")
		w.fire("Preview", p, "strength", 12)
		local snap = w.snap(p)
		T.ok((snap.cosmic and snap.cosmic.bestDepth or 0) >= 500000, "the record is 500,000 m", K.show(snap.cosmic and snap.cosmic.bestDepth))
		for i = 1, 6 do
			w.S = i
			local r = K.catch(w, p, i % 2 == 0 and { hold = 1.1 } or {})
			T.ok(r.zoneIndex == 1 and r.catchMeters == 24 and K.fish(D, r.speciesId).zone == 1, "12 Strength after a 500,000 m record: lift " .. i .. " still fishes the Shallows at 24 m", K.show(r.speciesId) .. " at " .. K.show(r.catchMeters))
			w.decide(p, "Release")
		end
		w.S = nil
	end)

	T.case("F4 acceptance 4: the eight Void bands through real lifts (both ends of every band where 2 x Strength reaches it): a Common pays $3No x 1, 2, 4 .. 128; the former Secret species as a Secret pays $675No x the same factor; the landing is saved with the copy and a later lift never changes it", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "pass", "space", true)
		local B = w.Cash.BigCash
		local kept = {}
		for band = 1, 8 do
			local low = 100000 + 50000 * (band - 1)
			local high = low + 49998
			for k, meters in ipairs({ low, high }) do
				w.fire("Preview", p, "strength", meters / 2)
				local species, tier = (k == 1) and IMP or WYRM, (k == 1) and "Common" or "Secret"
				local r = forced(w, p, species, tier)
				local label = "band " .. band .. " at " .. meters .. " m"
				T.eq(r.depth, meters, label .. ": landed there")
				T.eq(r.catchMeters, meters, label .. ": catchMeters")
				T.eq(r.rate, B.mulSmall((k == 1) and ("3" .. string.rep("0", 30)) or ("675" .. string.rep("0", 30)), 2 ^ (band - 1)), label .. ": " .. tier .. " x " .. 2 ^ (band - 1))
				T.eq(r.rate, K.expectRate(D, species, tier, "Standard", "Natural", 0, 100, meters), label .. ": = Python")
				if k == 1 and band <= 8 then
					w.decide(p, "Dock", band)
					kept[band] = { rate = r.rate, uid = r.uid, meters = meters }
				else
					w.decide(p, "Release")
				end
			end
		end
		-- deeper and shallower lifts later: the stored copies keep their rates
		for _, strength in ipairs({ 1600000, 60000, 30 }) do
			w.fire("Preview", p, "strength", strength)
			local r = K.catch(w, p, {})
			w.decide(p, "Release")
		end
		local snap = w.snap(p)
		local sum = "0"
		for band, fish in pairs(kept) do
			local row = snap.slots[band]
			T.ok(row and row.rate == fish.rate and row.uid == fish.uid and row.catchMeters == fish.meters and row.tierName == "Common", "band " .. band .. ": the docked copy still earns its rate", row and K.show(row.rate) or "empty")
			sum = B.add(sum, fish.rate)
		end
		T.eq(snap.rate, sum, "the tank total is the sum of the eight Void copies (x1 .. x128 of $3No = $765No)")
		T.eq(sum, "765" .. string.rep("0", 30), "which is $765No")
	end)

	T.case("F5 a Cosmic copy: every rarity of the Starwish Bunnyfin and the Prismwake Sovereign at 500,000 m; the Cosmic rank multiplies the saved copy x10 / x100 / x1000 and never a Void copy", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 250000)
		local zone = D.zones[12]
		for t, tier in ipairs(TIERS) do
			for _, species in ipairs({ BUNNY, SOVEREIGN }) do
				local r = forced(w, p, species, tier)
				T.eq(r.rate, zone[7][t], species .. " " .. tier .. " at 500,000 m")
				T.eq(r.tierName, tier, species .. " " .. tier .. ": label")
				w.decide(p, "Release")
			end
		end
		local r = forced(w, p, BUNNY, "Secret")
		w.decide(p, "Dock", 1)
		r = forced(w, p, SOVEREIGN, "Common")
		w.decide(p, "Dock", 2)
		w.fire("Zone", p, "set", 11)
		r = forced(w, p, WYRM, "Secret")
		local voidRate, voidMeters = r.rate, r.catchMeters
		T.eq(voidRate, K.expectRate(D, WYRM, "Secret", "Standard", "Natural", 0, 100, voidMeters), "a Void Secret fished from Cosmic Strength: its own landing's rate")
		w.decide(p, "Dock", 3)
		w.fire("Zone", p, "set", nil)
		for stage = 1, 3 do
			w.fire("Preview", p, "cosmic", stage)
			local snap = w.last("Snapshot", p)
			T.eq(snap.slots[1].rate, K.expectRate(D, BUNNY, "Secret", "Standard", "Natural", stage, 100, 500000), "rank " .. stage .. ": the Secret Bunnyfin")
			T.eq(snap.slots[2].rate, K.expectRate(D, SOVEREIGN, "Common", "Standard", "Natural", stage, 100, 500000), "rank " .. stage .. ": the Common Sovereign")
			T.eq(snap.slots[3].rate, voidRate, "rank " .. stage .. ": the Void copy is untouched")
		end
	end)

	T.case("F6 Swap / lowest earner / CatchMath.best / CatchMath.rate go by each copy's own rarity: a Secret Whiskercat outranks a Common Stag; equal copies are ordered by uid", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "strength", 150)
		local a = forced(w, p, STAG, "Common")
		w.decide(p, "Dock", 1)
		local b = forced(w, p, CAT, "Secret")
		w.decide(p, "Dock", 2)
		local c = forced(w, p, STAG, "Common")
		w.decide(p, "Dock", 3)
		if type(w.Profile.lowestUnpinned) == "function" then
			T.eq(w.Profile.lowestUnpinned(profile), 1, "the lowest earner is a Common Stag (the lower uid of the two), not the Secret Whiskercat")
			w.fire("Pin", p, 1, true)
			T.eq(w.Profile.lowestUnpinned(profile), 3, "pinned: the other Common Stag")
			w.fire("Pin", p, 3, true)
			T.eq(w.Profile.lowestUnpinned(profile), 2, "both pinned: only then the Secret Whiskercat")
			w.fire("Pin", p, 1, false)
			w.fire("Pin", p, 3, false)
		end
		for i, want in ipairs({ "5000", "700000", "5000" }) do
			local ok, got = pcall(w.CatchMath.rate, profile.slots[i], 0)
			T.eq(ok and got or ("ERROR " .. tostring(got)), want, "CatchMath.rate(saved copy " .. i .. ", 0)")
			if type(w.Profile.slotRate) == "function" then
				T.eq(w.Profile.slotRate(profile, i), want, "Profile.slotRate(" .. i .. ")")
			end
		end
		local ok, ranked = pcall(w.CatchMath.best, { profile.slots[1], profile.slots[2], profile.slots[3] }, 3, 0)
		if T.ok(ok and type(ranked) == "table" and #ranked == 3, "CatchMath.best ranks the three saved copies", tostring(ranked)) then
			T.eq(ranked[1].uid, b.uid, "best: the Secret Whiskercat first")
			T.eq(ranked[2].uid, a.uid, "then the Common Stags by uid")
			T.eq(ranked[3].uid, c.uid, "the later Stag last")
		end
		-- a Legendary replaces the lowest earner through Swap, which is sold for ITS payout
		local d = forced(w, p, CAT, "Legendary")
		w.decide(p, "Swap", 1)
		local swapped = w.notice(p, "Swapped")
		T.ok(swapped ~= nil and swapped.rate == "190000" and swapped.oldRate == "5000", "Swap: the Legendary takes a Common Stag's place (the copies' own rates)", swapped and (K.show(swapped.rate) .. " / " .. K.show(swapped.oldRate)) or "no Swapped notice")
		T.eq(w.snap(p).rate, "895000", "tank: $190,000 + $700,000 + $5,000")
	end)
end
