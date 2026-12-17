--!nonstrict
-- Exp20Verify.World: the expansion end to end through the sandboxed server (ZHarness worlds) with
-- the switch of decision 2 ON (sandbox attribute; Config mode in part) and OFF: the pool every attempt
-- is rolled in, forced draws of all nine species in every biome at the first and the last metre,
-- the Result (ids, rarity, rate, exact-fish odds 1 in 9), Details quotes and the 100x offer, the Pearl,
-- new copies saved / reloaded / shown / earning with the switch off (off -> on -> off), old saves.
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	local TIERS = D.tiers
	local VALID = {}
	for _, pct in ipairs(D.yields) do
		VALID[pct] = true
	end

	-- every attempt's pool, as the server hands it to the generator (CatchMath.resolve's `chances`)
	if not ctx.H.__exp20spy then
		local orig = ctx.H.random
		ctx.H.random = function(w)
			local g = orig(w)
			return function(seed, chances, attempt)
				w.pools = w.pools or {}
				table.insert(w.pools, chances)
				return g(seed, chances, attempt)
			end
		end
		ctx.H.__exp20spy = true
	end

	local function idsOf(chances)
		local ids = {}
		if type(chances) == "table" and type(chances.outcomes) == "table" then
			for i, o in ipairs(chances.outcomes) do
				ids[i] = o.id
			end
		end
		return ids
	end

	local function zoneOf(meters)
		local z = 1
		for i, zone in ipairs(D.zones) do
			if meters >= zone[2] then
				z = i
			end
		end
		return z
	end

	local function sound(w, r, label, rank)
		local f = K.fish(D, r.speciesId)
		if not T.ok(f ~= nil, label .. ": Result.speciesId is a catalog id", K.show(r.speciesId)) then
			return nil
		end
		T.ok(type(r.tier) == "number" and TIERS[r.tier] ~= nil, label .. ": Result.tier 1..6", K.show(r.tier))
		T.eq(r.tierName, TIERS[r.tier], label .. ": Result.tierName")
		T.eq(r.name, f.name, label .. ": Result.name")
		T.eq(r.zoneIndex, f.zone, label .. ": Result.zoneIndex = the species' biome")
		T.eq(zoneOf(r.catchMeters or -1), f.zone, label .. ": the landing lies in the species' biome")
		T.ok(VALID[r.yieldPct] == true, label .. ": Result.yieldPct", K.show(r.yieldPct))
		if TIERS[r.tier] and VALID[r.yieldPct] then
			local ok, want = pcall(K.expectRate, D, r.speciesId, r.tier, r.size, r.mutation, rank or 0, r.yieldPct, r.catchMeters)
			if T.ok(ok, label .. ": a Python rate", tostring(want)) then
				T.eq(r.rate, want, label .. ": Result.rate = Python")
				T.eq(r.payout, w.Cash.BigCash.mulSmall(want, 20), label .. ": Result.payout = 20 s")
			end
		end
		return f
	end
	ctx.sound20 = sound

	T.case("W1 switch ON (sandbox attribute): in every biome at its first and last metre, manual and Perfect slams with the species draw 1..9 and every rarity: the attempt is rolled in the nine-species pool of the landing (old six then the three new, equal weights), the Result is that species with the drawn rarity, its Python rate and the exact-fish odds '1 in' 9 x total / weight x specimen (phase 16 caption); the stored copy is v2 with that rarity", function()
		local plan = ctx.strengths and ctx.strengths() or { 1, 100, 1000, 10000, 100000 }
		local w = K.open(ctx, { pier = true, expansion = "on" })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local seen, k = {}, 0
		for si, s in ipairs(plan) do
			w.fire("Preview", p, "strength", s)
			for j = 1, 9 do
				k += 1
				local t = (si + j) % 6 + 1
				local perfect = j % 2 == 0
				w.species, w.rarities, w.variants, w.yieldTickets = { j }, { t }, { 0.5, 0.5 }, { 1 }
				w.pools = {}
				local ok, r = pcall(K.catch, w, p, { hold = perfect and 1.1 or 0.5 })
				local label = "strength " .. s .. " draw " .. j .. " " .. TIERS[t] .. (perfect and " Perfect" or "")
				if T.ok(ok and type(r) == "table", label .. ": a Result", tostring(r)) then
					local z = zoneOf(r.catchMeters or 0)
					local chances = w.pools[#w.pools]
					local ids = idsOf(chances)
					T.eq(#ids, 9, label .. ": the pool has nine species")
					local equal = type(chances) == "table" and chances.outcomes ~= nil
					if equal then
						for i, o in ipairs(chances.outcomes) do
							local want = D.zones[z][8][i]
							equal = equal and want ~= nil and (o.id == want[1] or o.id == want[3]) and o.weight == chances.outcomes[1].weight
						end
					end
					T.ok(equal, label .. ": the pool = the landing biome's nine species at equal weight", table.concat(ids, ","))
					local want = D.zones[z][8][j]
					T.eq(r.speciesId, want[3], label .. ": the species of draw " .. j)
					T.eq(r.tierName, TIERS[t], label .. ": the drawn rarity")
					T.eq(r.size, "Standard", label .. ": Standard")
					T.eq(r.mutation, "Natural", label .. ": Natural")
					T.eq(r.yieldPct, 100, label .. ": 100 %")
					sound(w, r, label)
					local luck = perfect and "3/1" or "2/1"
					local caption = string.split(O.exact9[luck][t], "|")[1]
					T.eq(r.oddsText, "1 in " .. caption, label .. ": oddsText (1 in 9 for the species)")
					T.ok(K.near(r.oddsN, O.n9[luck][t], 1e-9), label .. ": oddsN = " .. O.n9[luck][t], K.show(r.oddsN))
					local profile = w.LiftService.getProfile(p)
					local pending = profile and profile.pendingCatch
					if T.ok(type(pending) == "table", label .. ": pendingCatch") then
						T.ok(pending.tier == TIERS[t] or pending.tier == t, label .. ": the saved copy's rarity", K.show(pending.tier))
						T.eq(pending.depthVersion, 2, label .. ": depthVersion 2")
						T.eq(pending.speciesId or pending.id, want[3], label .. ": the saved species")
					end
					seen[want[3]] = true
					w.wait(30)
					w.fire("Decision", p, r.catchId, "Release")
				end
			end
			task.wait()
		end
		local newSeen = 0
		for _, row in ipairs(D.new) do
			if seen[row[1]] then
				newSeen += 1
			end
		end
		T.eq(newSeen, 36, "all 36 new species were caught")
	end)

	T.case("W2 switch ON in Config (Config.expansion.enabled = true, no attribute) and the attribute = false overriding a Config = true: the pool follows the switch (nine species / six species)", function()
		local plan = ctx.strengths and ctx.strengths() or { 1, 100 }
		for _, case in ipairs({ { "config", 9 }, { "off", 6 } }) do
			local w = K.open(ctx, { pier = true, expansion = case[1] })
			if case[1] == "off" then
				-- Config on, attribute false: the attribute overrides
				local okSet = pcall(function()
					w.Config.expansion.enabled = true
				end)
				T.ok(okSet and w.Config.expansion.enabled == true, "the loaded Config.expansion.enabled can be set to true for the override case")
			end
			local p = K.ready(w, 41)
			K.sellAll(w, p)
			for si = 1, #plan, 4 do
				w.fire("Preview", p, "strength", plan[si])
				w.species, w.rarities = { case[2] }, { 1 }
				w.pools = {}
				local ok, r = pcall(K.catch, w, p, {})
				if T.ok(ok, case[1] .. " strength " .. plan[si] .. ": a Result", tostring(r)) then
					T.eq(#idsOf(w.pools[#w.pools]), case[2], case[1] .. " strength " .. plan[si] .. ": pool size")
					local f = K.fish(D, r.speciesId)
					T.eq(f and f.new, case[2] == 9, case[1] .. ": draw " .. case[2] .. " is " .. (case[2] == 9 and "a new" or "an old") .. " species")
					w.wait(30)
					w.fire("Decision", p, r.catchId, "Release")
				end
			end
		end
	end)

	T.case("W3 switch OFF (as shipped): 300 lifts across every biome with species draws 1..6 and random rarity / specimen tickets on manual, Perfect, AUTO and 100x routes never roll in a pool with a new species and never give one; the Pearl receipt gives one of the six original mini buddies", function()
		local plan = ctx.strengths and ctx.strengths() or { 1, 100, 1000 }
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "charges", 500)
		local rng = Random.new(20)
		local n, bad = 0, 0
		for i = 1, 300 do
			w.fire("Preview", p, "strength", plan[(i - 1) % #plan + 1])
			w.species = { (i - 1) % 6 + 1 }
			w.rarityTickets = nil
			w.U = rng:NextNumber()
			w.variants = { rng:NextNumber(), rng:NextNumber() }
			w.yieldTickets = { rng:NextInteger(1, 10000) }
			w.pools = {}
			local route = i % 4
			local ok, r = pcall(K.catch, w, p, { hold = route == 1 and 1.1 or 0.5, auto = route == 2, boosted = route == 3 })
			if ok and r then
				n += 1
				local ids = idsOf(w.pools[#w.pools])
				local clean = #ids == 6
				for _, id in ipairs(ids) do
					local f = K.fish(D, id)
					clean = clean and f ~= nil and not f.new
				end
				local f = K.fish(D, r.speciesId)
				if clean and f and not f.new then
					T.pass()
				else
					bad += 1
					T.fail("lift " .. i .. ": a new species reached the pool / the catch with the switch off", table.concat(ids, ",") .. " -> " .. K.show(r.speciesId))
				end
				w.wait(30)
				w.fire("Decision", p, r.catchId, "Release")
			end
			if i % 25 == 0 then
				task.wait()
			end
		end
		T.ok(n >= 280, "at least 280 of 300 lifts gave a Result", tostring(n))
		w.clear()
		w.fire("Preview", p, "receipt", "pearl_1")
		local text = K.canon(K.transcript(ctx.H, w))
		T.ok(string.find(text, "exp1_", 1, true) == nil and string.find(text, "mini_exp", 1, true) == nil, "the Pearl receipt names no new species")
		local any = false
		for _, id in ipairs(D.pearlIds) do
			any = any or string.find(text, "mini_" .. id, 1, true) ~= nil
		end
		T.ok(any, "the Pearl receipt gave one of the six original mini buddies", string.sub(text, 1, 300))
	end)

	T.case("W4 switch ON: the Details quote (Market 'details', Bread Bite owned) at a Kelp Forest and a Void landing has nine species at 1/9, six rarities, 54 pairs; the Lucky Shop 100x offer pools (no bait; regular / perfect / boosted) have nine species at 1/9 and the rarity tickets of luck 2 / 3 / 100; the Pearl offer and a Pearl receipt stay the six original buddies", function()
		local w = K.open(ctx, { pier = true, expansion = "on" })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "coins", "1" .. string.rep("0", 40))
		K.market(w, p, "buy", "bread_bite", "40")
		local function pool(got, label, stage, row)
			if not T.ok(type(got) == "table" and type(got.outcomes) == "table", label .. " is a pool") then
				return
			end
			T.eq(#got.outcomes, 9, label .. ": nine species")
			for i, f in ipairs(D.zones[stage][8]) do
				local o = got.outcomes[i] or {}
				T.ok((o.id == f[1] or o.id == f[3]) and K.near(o.percent, 100 / 9) and o.weight == got.outcomes[1].weight, label .. " species " .. i .. " " .. f[2] .. " at 1/9", K.show(o.id) .. " " .. K.show(o.percent))
			end
			if T.ok(type(got.rarity) == "table" and #got.rarity.outcomes == 6, label .. ": six rarities") and row then
				for t, tier in ipairs(TIERS) do
					local o = got.rarity.outcomes[t]
					T.ok(o.tier == tier and K.near(o.percent, 100 * row[8][t] / row[9]), label .. " " .. tier .. " percent", K.show(o.percent))
				end
			end
			if got.variants ~= nil then
				T.ok(type(got.variants.outcomes) == "table" and #got.variants.outcomes == 54, label .. ".variants: 54 pairs", K.show(got.variants.outcomes and #got.variants.outcomes))
			end
		end
		for _, case in ipairs({ { 150, 3 }, { 60000, 11 } }) do
			w.fire("Preview", p, "strength", case[1])
			local q, why = K.market(w, p, "details", "bread_bite")
			if T.ok(type(q) == "table", "details at strength " .. case[1], tostring(why)) then
				if T.eq(q.stage, case[2], "details at strength " .. case[1] .. ": stage") then
					pool(q.plain, "details.plain (zone " .. case[2] .. ")", case[2], K.luckRow(O, 2, 0, false, false, false))
					pool(q.selectedPerfect, "details.selectedPerfect (zone " .. case[2] .. ")", case[2], K.luckRow(O, 2, 1, true, false, false))
				end
			end
		end
		w = K.open(ctx, { pier = true, expansion = "on" })
		p = K.ready(w, 41)
		w.fire("Preview", p, "strength", 150)
		local keys = {}
		for key, product in pairs(w.Products) do
			if type(product) == "table" then
				keys[product.kind or "?"] = keys[product.kind or "?"] or key
			end
		end
		w.clear()
		w.fire("Shop", p, "offer", keys.slam)
		local a, b = w.last("ShopOffer", p)
		local offer = type(b) == "table" and b or a
		if T.ok(type(offer) == "table", "a 100x ShopOffer", "Denied " .. tostring(w.denied(p))) then
			pool(offer.regular, "offer.regular", 3, K.luckRow(O, 2, 0, false, false, false))
			pool(offer.perfect, "offer.perfect", 3, K.luckRow(O, 2, 0, true, false, false))
			pool(offer.boosted, "offer.boosted", 3, K.luckRow(O, 2, 0, false, false, true))
		end
		w.clear()
		w.fire("Shop", p, "offer", keys.pearl)
		local c, d = w.last("ShopOffer", p)
		local pearl = type(d) == "table" and d or c
		local text = K.canon(pearl)
		T.ok(pearl ~= nil and string.find(text, "exp1_", 1, true) == nil, "the Pearl offer names no new species", string.sub(text, 1, 200))
		for _, id in ipairs(D.pearlIds) do
			T.ok(string.find(text, "mini_" .. id, 1, true) ~= nil, "the Pearl offer lists mini_" .. id)
		end
		w.clear()
		w.fire("Preview", p, "receipt", "pearl_1")
		local after = K.canon(K.transcript(ctx.H, w))
		T.ok(string.find(after, "exp1_", 1, true) == nil, "a Pearl receipt with the switch on names no new species")
	end)

	-- catch one forced copy (draw index j at strength s) and dock it into slot `slot`
	local function catchInto(w, p, s, j, t, slot, variants, ticket)
		w.fire("Preview", p, "strength", s)
		w.species, w.rarities, w.variants, w.yieldTickets = { j }, { t }, variants or { 0.5, 0.5 }, { ticket or 1 }
		local r = K.catch(w, p, {})
		w.wait(30)
		w.fire("Decision", p, r.catchId, "Dock", slot)
		return r
	end

	T.case("W5 decision 2 / 7, off -> on -> off: copies of new species caught with the switch ON (Kelp Forest Common, Void Secret Giant Prismatic 175 %, Cosmic Legendary, Shallows Epic) are saved as v2 copies, load after a rejoin with the switch OFF, are shown in the tank with their own rate (Python), earn exactly the tank total for 10 s, sell for 20 s of their rate; on again and off again they are unchanged; old copies beside them keep their rates", function()
		local plan, M = nil, nil
		if ctx.strengths then
			plan, M = ctx.strengths()
		end
		-- the smallest (or, last = true, the largest) planned strength that lands in the zone
		local function strengthFor(zone, last)
			local found = nil
			for _, s in ipairs(plan) do
				if zoneOf(M.depthForStrength(s)) == zone then
					if not last then
						return s
					end
					found = s
				end
			end
			return found
		end
		local w = K.open(ctx, { store = "memory", pier = true, expansion = "on" })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local wanted = {
			{ 3, 7, 1, nil, nil },
			{ 11, 9, 6, { 0.995, 0.995 }, 5001 },
			{ 12, 8, 5, nil, 9900 },
			{ 1, 7, 4, nil, nil },
			{ 3, 2, 6, nil, nil },
		}
		local caught = {}
		for i, row in ipairs(wanted) do
			local s = strengthFor(row[1], row[1] == 11)
			local ok, r = pcall(catchInto, w, p, s, row[2], row[3], i, row[4], row[5])
			if T.ok(ok, "catch " .. i .. " (zone " .. row[1] .. ", draw " .. row[2] .. ")", tostring(r)) then
				T.eq(r.speciesId, D.zones[row[1]][8][row[2]][3], "catch " .. i .. ": species")
				sound(w, r, "catch " .. i)
				caught[i] = r
			end
		end
		local function check(world, pl, label)
			local snap = world.snap(pl)
			local total = 0
			for i, r in ipairs(caught) do
				local slot = snap.slots[i]
				if T.ok(type(slot) == "table", label .. ": slot " .. i .. " holds " .. r.speciesId) then
					T.eq(slot.speciesId, r.speciesId, label .. ": slot " .. i .. " species")
					T.eq(slot.name, r.name, label .. ": slot " .. i .. " name")
					T.eq(slot.tierName, r.tierName, label .. ": slot " .. i .. " rarity")
					T.eq(slot.size, r.size, label .. ": slot " .. i .. " size")
					T.eq(slot.mutation, r.mutation, label .. ": slot " .. i .. " mutation")
					T.eq(slot.yieldPct, r.yieldPct, label .. ": slot " .. i .. " yield")
					T.eq(slot.catchMeters, r.catchMeters, label .. ": slot " .. i .. " landing")
					local want = K.expectRate(D, r.speciesId, r.tier, r.size, r.mutation, 0, r.yieldPct, r.catchMeters)
					T.eq(slot.rate, want, label .. ": slot " .. i .. " rate = Python")
					total += tonumber(want) or 0
				end
			end
			T.ok(snap.rate ~= nil and math.abs((tonumber(snap.rate) or -1) - total) <= total * 1e-12, label .. ": the tank total = the sum of the copies' rates", K.show(snap.rate) .. " vs " .. tostring(total))
			return snap
		end
		local first = check(w, p, "switch on, same visit")
		w.leave(p)
		local doc = w.backend.docs.u_41
		local stored = doc and doc.data and doc.data.slots or {}
		for i, r in ipairs(caught) do
			local slot = stored[i]
			if T.ok(type(slot) == "table", "stored slot " .. i) then
				T.eq(slot.speciesId or slot.id, r.speciesId, "stored slot " .. i .. ": species (catalog id)")
				T.ok(slot.tier == r.tierName or slot.tier == r.tier, "stored slot " .. i .. ": rarity", K.show(slot.tier))
				T.eq(slot.depthVersion, 2, "stored slot " .. i .. ": depthVersion 2")
				T.eq(slot.stage, K.fish(D, r.speciesId).zone, "stored slot " .. i .. ": stage")
			end
		end
		local backend = w.backend
		w.close()
		local storedText = K.canon(stored)
		local states = { { nil, "off (shipped)" }, { "on", "on again" }, { "off", "off again (attribute false)" } }
		for n, st in ipairs(states) do
			local w2 = K.open(ctx, { backend = backend, jobId = "job-" .. n, pier = true, expansion = st[1] })
			w2.time = 200000 * n
			local p2 = w2.join(41)
			local snap = check(w2, p2, "rejoin " .. st[2])
			local B = w2.Cash.BigCash
			if n == 1 then
				-- the Index data of the snapshot (snapshot.log) still records the new species caught
				local logText = K.canon(snap.log)
				for _, r in ipairs(caught) do
					T.ok(string.find(logText, r.speciesId, 1, true) ~= nil, "rejoin off: the Index data (snapshot.log) records " .. r.speciesId, string.sub(logText, 1, 160))
				end
				-- income: 10 s at the tank total, exact (thousandths)
				local a = w2.snap(p2)
				w2.wait(10)
				local b = w2.snap(p2)
				local earned = B.sub(B.add(B.mulSmall(b.coins, 1000), tostring(b.milli)), B.add(B.mulSmall(a.coins, 1000), tostring(a.milli)))
				local ms = math.floor(b.serverTime * 1000 + 0.5) - math.floor(a.serverTime * 1000 + 0.5)
				T.eq(earned, B.mulSmall(a.rate, ms), "rejoin off: the wallet earns the tank total (" .. tostring(a.rate) .. "/s) for " .. ms .. " ms exactly")
			elseif n == 3 then
				local slot1 = snap.slots[1]
				w2.fire("Tank", p2, "sell", { slot = 1, uid = slot1.uid })
				local sold = w2.notice(p2, "Sold")
				T.ok(sold ~= nil and sold.coins == B.mulSmall(slot1.rate, 20), "off again: selling the new copy in slot 1 pays 20 s of its rate", sold and K.show(sold.coins) or "no Sold notice")
			end
			w2.leave(p2)
			backend = w2.backend
			w2.close()
		end
		T.ok(first ~= nil, "the visit with the switch on finished")
		T.note("W5: the stored new copies: " .. string.sub(storedText, 1, 400))
	end)

	T.case("W6 decision 7, old saves unchanged: a document written by the server from before phase 20 (a visit with copies in every biome) loads on the candidate with the switch OFF and ON: the same tank rows (species, rarity, size, mutation, yield, landing, rate), tank total and wallet as on the old server's rejoin; the stored document keeps every value it had (schema only grows)", function()
		if not (ctx.visit and ctx.strengths) then
			T.fail("needs Diff (ctx.visit)")
			return
		end
		local plan = ctx.strengths()
		local w = K.openOld(ctx, { store = "memory", pier = true })
		ctx.visit(w, {}, plan)
		local docs = ctx.H.JSON.encode(w.backend.docs)
		local Store19 = w.Store
		w.close()
		local function fresh()
			local b = Store19.memoryBackend(ctx.H.JSON)
			b.docs = ctx.H.JSON.decode(docs)
			return b
		end
		local function rows(snap)
			local out = {}
			for i, slot in pairs(snap.slots or {}) do
				if type(slot) == "table" then
					out[tostring(i)] = { slot.speciesId, slot.tierName, slot.tier, slot.size, slot.mutation, slot.yieldPct, slot.catchMeters, slot.rate, slot.name }
				end
			end
			return out
		end
		local refBackend = fresh()
		local refW = K.openOld(ctx, { backend = refBackend, jobId = "job-n", pier = true })
		refW.time = 300000
		local rp = refW.join(41)
		local ref = refW.snap(rp)
		refW.leave(rp)
		refW.close()
		-- the old server's own document after the same rejoin: what the candidate must keep
		local before = refBackend.docs.u_41
		for _, mode in ipairs({ { nil, "off" }, { "on", "on" } }) do
			local backend = fresh()
			local nw = K.open(ctx, { backend = backend, jobId = "job-n", pier = true, expansion = mode[1] })
			nw.time = 300000
			local np = nw.join(41)
			local snap = nw.snap(np)
			T.eq(K.canon(rows(snap)), K.canon(rows(ref)), mode[2] .. ": the tank rows equal the old server's")
			T.eq(snap.rate, ref.rate, mode[2] .. ": tank total")
			T.eq(snap.coins, ref.coins, mode[2] .. ": wallet")
			nw.leave(np)
			local after = backend.docs.u_41
			-- every value the old document had is still there (new keys may be added)
			local diffs = {}
			local function sub(a, b, path)
				if type(a) == "table" then
					if type(b) ~= "table" then
						table.insert(diffs, path .. " became " .. type(b))
						return
					end
					for k, v in pairs(a) do
						sub(v, b[k], path .. "." .. tostring(k))
					end
				elseif a ~= b then
					table.insert(diffs, path .. ": " .. K.show(a) .. " -> " .. K.show(b))
				end
			end
			local volatile = { lock = true, rev = true, savedAt = true, updatedAt = true, session = true, lastSeen = true, lastJob = true, jobId = true, time = true }
			for k, v in pairs(before.data or {}) do
				if not volatile[k] then
					sub(v, after.data and after.data[k], "data." .. k)
				end
			end
			T.ok(#diffs == 0, mode[2] .. ": the stored document keeps every old value (" .. #diffs .. " changed)", table.concat(diffs, "; ", 1, math.min(#diffs, 12)))
			nw.close()
		end
	end)
end
