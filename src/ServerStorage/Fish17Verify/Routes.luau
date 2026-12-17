--!nonstrict
-- Fish17Verify.Routes: the luck of every route (decision 2: only a manual slam gets the bait bonus,
-- AUTO = the base, 100x = exactly 100, nothing is consumed), the exact-fish odds line (decision 3)
-- and the kit's species-plus-rarity caption, on real lifts through the sandboxed world.
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	-- (phase 20) the expansion switch of the folders under test (ctx.N = 6 or 9 equally likely species
	-- per biome; ctx.species(stage) = XData's six, then the three of Expansion 01 when it is on)
	local N = ctx.N or 6
	local SP = ctx.species or function(stage)
		return D.zones[stage][8]
	end
	local TIERS = D.tiers
	local KOI = "01-Sunstar-Koi"
	local FEAST = { id = "royal_feast", name = "Royal Feast", passId = 987654321, targetRobux = 599, multiplier = 2 }

	local function weightOf(list, weights, value)
		return weights[assert(table.find(list, value), "unknown " .. tostring(value))]
	end
	-- 1 / (the chance of exactly this copy) from literal weights: species 1/6, rarity at the lift's
	-- luck, size, mutation, earnings roll
	local function exactN(r, gift)
		local n = 10000 / weightOf(D.yields, D.yieldWeights, r.yieldPct)
		if gift then
			return n
		end
		local tickets, total = K.tickets(D, r.luck)
		n *= N * total / tickets[r.tier]
		n *= 10000 / weightOf(D.sizes, D.sizeWeights, r.size)
		n *= 10000 / weightOf(D.mutations, D.mutationWeights, r.mutation)
		return n
	end
	-- the Python caption of the same copy, when its luck is one of the tabulated ones
	local function exactText(r)
		if N ~= 6 then
			return nil -- (phase 20) the Python captions are for six species: with nine, K.caption of the exact n
		end
		local num, den = r.luck, 1
		if num % 1 ~= 0 then
			num, den = num * 2, 2
		end
		local rows = O.exact[string.format("%d/%d", num, den)]
		if not rows then
			return nil
		end
		local text = K.row(rows[r.tier], "|")[K.variantIndex(D, r.size, r.mutation, r.yieldPct)]
		if text == "?" then
			return nil
		end
		return "1 in " .. text
	end
	-- the odds fields of one Result (decision 3)
	local function odds(r, label, gift)
		local n = exactN(r, gift)
		T.ok(K.near(r.oddsN, n, 1e-9), label .. ": oddsN = 1 / (species 1/6 x rarity x size x mutation x earnings roll)", "expected " .. tostring(n) .. ", got " .. tostring(r.oddsN) .. " (luck " .. tostring(r.luck) .. ", " .. tostring(r.tierName) .. ", " .. tostring(r.size) .. ", " .. tostring(r.mutation) .. ", " .. tostring(r.yieldPct) .. " %)")
		local want = (not gift) and exactText(r) or nil
		if gift then
			want = "1 in " .. O.gift[table.find(D.yields, r.yieldPct)]
		end
		T.eq(r.oddsText, want or K.caption(n), label .. ": oddsText" .. (want and " (Python)" or ""))
		T.ok(type(r.oddsParts) == "table", label .. ": oddsParts is a table", K.show(r.oddsParts))
		if gift then
			return
		end
		-- the kit's own caption: species and rarity only
		local tickets, total = K.tickets(D, r.luck)
		T.eq(r.variantWeight, tickets[r.tier], label .. ": variantWeight = the rarity's tickets as the kit computes them (2 x base x luck)")
		T.eq(r.variantTotal, N * total, label .. ": variantTotal = 6 (9) x the rarity total")
		if type(r.variantWeight) == "number" and type(r.variantTotal) == "number" and r.variantWeight > 0 then
			T.ok(K.near(r.variantTotal / r.variantWeight, N * total / tickets[r.tier], 1e-12), label .. ": variantTotal / variantWeight = 6 x total / tickets")
		end
		local kitText = nil
		for _, row in ipairs(O.luck) do
			if row[6] / row[7] == r.luck then
				kitText = if N == 6 then row[10][r.tier] else nil
				break
			end
		end
		if kitText and kitText ~= "?" then
			T.eq(r.variantOddsText, "1 in " .. kitText, label .. ": variantOddsText = the kit's caption (Python)")
		elseif N ~= 6 then
			T.eq(r.variantOddsText, ctx.kitCaption(N * total / tickets[r.tier]), label .. ": variantOddsText = the kit's caption over nine species")
		else
			T.ok(type(r.variantOddsText) == "string" and string.sub(r.variantOddsText, 1, 5) == "1 in ", label .. ": variantOddsText", K.show(r.variantOddsText))
		end
	end
	ctx.odds = odds

	local function buy(w, p, id)
		local bait = ctx.BAIT[id]
		local profile = w.LiftService.getProfile(p)
		if (profile.bestLanded or 0) < bait.depth then
			w.fire("Preview", p, "landed", bait.depth)
		end
		w.fire("Preview", p, "coins", bait.price)
		local got, why = K.market(w, p, "buy", id, bait.price)
		if type(got) ~= "table" or got.equipped ~= id then
			error("could not buy " .. id .. ": " .. tostring(why), 0)
		end
	end

	T.case("R1 decision 2: with a bait on the chain a manual slam rolls at (base + bonus), x1.5 on a Perfect; an AUTO lift rolls at the base (2, or 5 with the Aurora Pearl) and a 100x slam at exactly 100, neither gets the bonus nor a Perfect; the bait stays equipped on every route and Result.lureId names it; baitId only on the manual baited slam; all 12 baits", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 250000)
		w.fire("Preview", p, "charges", 40)
		-- a bare chain first
		local r = K.catch(w, p, {})
		T.ok(r.luck == 2 and r.baitId == nil and r.lureId == nil, "bare chain, manual: luck 2, no baitId, no lureId", K.show(r.luck) .. " " .. K.show(r.baitId) .. " " .. K.show(r.lureId))
		w.decide(p, "Release")
		r = K.catch(w, p, { hold = 1.1 })
		T.ok(r.luck == 3 and r.perfect == true and r.baitId == nil, "bare chain, Perfect: luck 3")
		w.decide(p, "Release")
		for i, zone in ipairs(D.zones) do
			local id, bonus = zone[3], zone[6]
			buy(w, p, id)
			local snap = w.snap(p)
			T.ok(type(snap.luck) == "table" and snap.luck.base == 2 and snap.luck.bonus == bonus and snap.luck.normal == 2 + bonus and snap.luck.perfect == (2 + bonus) * 1.5 and snap.luck.auto == 2 and snap.luck.boosted == 100, id .. ": snapshot.luck = { base 2, bonus, normal, perfect, auto = base, boosted = 100 }", snap.luck and (K.show(snap.luck.base) .. " " .. K.show(snap.luck.bonus) .. " " .. K.show(snap.luck.normal) .. " " .. K.show(snap.luck.perfect) .. " " .. K.show(snap.luck.auto) .. " " .. K.show(snap.luck.boosted)) or "nil")
			-- manual
			r = K.catch(w, p, {})
			T.ok(r.auto == false and r.perfect == false and r.luck == 2 + bonus and r.baitId == id and r.lureId == id, id .. " manual: luck 2 + " .. bonus, K.show(r.luck) .. " " .. K.show(r.baitId) .. " " .. K.show(r.lureId))
			ctx.odds(r, id .. " manual")
			w.decide(p, "Release")
			-- manual Perfect
			r = K.catch(w, p, { hold = 1.1 })
			T.ok(r.perfect == true and r.luck == (2 + bonus) * 1.5 and r.baitId == id and r.lureId == id, id .. " Perfect: luck (2 + " .. bonus .. ") x 1.5", K.show(r.luck) .. " " .. K.show(r.baitId))
			ctx.odds(r, id .. " Perfect")
			w.decide(p, "Release")
			-- AUTO, released where a manual slam would be a Perfect
			r = K.catch(w, p, { auto = true, hold = 1.1 })
			T.ok(r.auto == true and r.perfect == false and r.luck == 2 and r.baitId == nil and r.lureId == id, id .. " AUTO: base luck 2, no bonus, no Perfect, the bait stays on the chain", K.show(r.luck) .. " " .. K.show(r.perfect) .. " " .. K.show(r.baitId) .. " " .. K.show(r.lureId))
			ctx.odds(r, id .. " AUTO")
			w.decide(p, "Release")
			-- 100x
			local charges = w.snap(p).charges
			r = K.catch(w, p, { boosted = true, hold = 1.1 })
			T.ok(r.boosted == true and r.luck == 100 and r.baitId == nil and r.lureId == id, id .. " 100x: exactly 100, no bonus, the bait stays on the chain", K.show(r.luck) .. " " .. K.show(r.baitId) .. " " .. K.show(r.lureId))
			ctx.odds(r, id .. " 100x")
			w.decide(p, "Release")
			snap = w.snap(p)
			T.ok(snap.bait.equipped == id and snap.bait.owned[id] == true, id .. ": still owned and equipped after four lifts")
		end
		-- the Aurora Pearl: base 5
		w.fire("Preview", p, "aurora", true)
		local snap = w.snap(p)
		T.ok(snap.luck.base == 5 and snap.luck.normal == 27 and snap.luck.auto == 5 and snap.luck.perfect == 40.5 and snap.luck.boosted == 100, "Aurora Pearl + Cosmic Starfruit: snapshot.luck base 5, normal 27, perfect 40.5, auto 5, boosted 100", K.show(snap.luck.base) .. " " .. K.show(snap.luck.normal) .. " " .. K.show(snap.luck.auto))
		r = K.catch(w, p, { auto = true })
		T.ok(r.luck == 5 and r.baitId == nil and r.lureId == "cosmic_starfruit", "Aurora AUTO: luck 5", K.show(r.luck))
		ctx.odds(r, "Aurora AUTO")
		w.decide(p, "Release")
		r = K.catch(w, p, { hold = 1.1 })
		T.ok(r.luck == 40.5 and r.baitId == "cosmic_starfruit", "Aurora manual Perfect: (5 + 22) x 1.5 = 40.5", K.show(r.luck))
		ctx.odds(r, "Aurora Perfect")
		w.decide(p, "Release")
		r = K.catch(w, p, { boosted = true })
		T.ok(r.luck == 100 and r.baitId == nil, "Aurora 100x: exactly 100", K.show(r.luck))
		w.decide(p, "Release")
	end)

	T.case("R2 Royal Feast (a world whose pass id is configured and owned): x2 on a manual slam only, with or without a bait; AUTO and 100x never; the preference is free to switch for an owner, refused without the pass; pass id 0 (the game's own): never", function()
		local w = K.open(ctx, { pier = true, feast = FEAST })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "charges", 5)
		-- not owned: refused
		local no, why = K.market(w, p, "setFeast", true)
		T.eq(no, nil, "setFeast(true) without the pass is refused")
		local state = K.market(w, p, "read")
		if T.ok(type(state) == "table", "state") then
			T.eq(state.feastConfigured, true, "feastConfigured (pass id set in this world)")
			T.eq(state.hasFeast, false, "hasFeast false")
			T.eq(state.feastEnabled, false, "feastEnabled false")
			T.eq(state.canPromptFeast, true, "canPromptFeast true")
			T.eq(state.passId, FEAST.passId, "passId is sent when promptable")
		end
		w.owns[FEAST.passId] = true
		w.fire("Preview", p, "feastOwned", nil)
		local on = K.market(w, p, "setFeast", true)
		T.ok(type(on) == "table" and on.feastEnabled == true and on.hasFeast == true, "an owner turns the Feast on", on and (K.show(on.feastEnabled) .. " " .. K.show(on.hasFeast)) or "nil")
		local snap = w.snap(p)
		T.eq(snap.bait and snap.bait.feast, true, "snapshot.bait.feast")
		-- bare chain + Feast
		local r = K.catch(w, p, {})
		T.ok(r.luck == 4 and r.feast == true and r.lureId == nil, "Feast, bare chain, manual: 2 x 2 = 4", K.show(r.luck) .. " " .. K.show(r.feast))
		ctx.odds(r, "Feast bare")
		w.decide(p, "Release")
		buy(w, p, "kelp_roll")
		r = K.catch(w, p, { hold = 1.1 })
		T.ok(r.luck == 15 and r.feast == true and r.baitId == "kelp_roll", "Feast + Kelp Roll, Perfect: (2 + 3) x 1.5 x 2 = 15", K.show(r.luck))
		ctx.odds(r, "Feast + Kelp Roll Perfect")
		w.decide(p, "Release")
		r = K.catch(w, p, { auto = true })
		T.ok(r.luck == 2 and r.feast ~= true and r.baitId == nil and r.lureId == "kelp_roll", "Feast on, AUTO: base 2", K.show(r.luck) .. " " .. K.show(r.feast))
		w.decide(p, "Release")
		r = K.catch(w, p, { boosted = true })
		T.ok(r.luck == 100 and r.feast ~= true and r.baitId == nil, "Feast on, 100x: exactly 100", K.show(r.luck))
		w.decide(p, "Release")
		local off = K.market(w, p, "setFeast", false)
		T.ok(type(off) == "table" and off.feastEnabled == false and off.hasFeast == true, "the owner turns it off without repurchasing")
		r = K.catch(w, p, {})
		T.ok(r.luck == 5 and r.feast ~= true, "Feast off: 2 + 3", K.show(r.luck))
		w.decide(p, "Release")
		-- the entitlement is checked on every catch: the pass is gone, the preference still on
		K.market(w, p, "setFeast", true)
		w.owns[FEAST.passId] = nil
		w.fire("Preview", p, "feastOwned", nil)
		r = K.catch(w, p, {})
		T.ok(r.feast ~= true and (r.luck == 5 or r.luck == 2), "pass revoked: no x2 (the preference alone grants nothing)", K.show(r.luck) .. " " .. K.show(r.feast))
		w.decide(p, "Release")
		-- pass id 0 = the offer is disabled (phase 18: the game's own id is 2121419702 now, so this
		-- world gets a zero-id stand-in)
		local w0 = K.open(ctx, { pier = true, feast = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = 0, targetRobux = 599, multiplier = 2 } })
		local p0 = K.ready(w0, 42)
		T.eq(K.market(w0, p0, "setFeast", true), nil, "pass id 0: setFeast(true) is refused")
		local s0 = K.market(w0, p0, "read")
		T.ok(type(s0) == "table" and s0.feastConfigured == false and s0.hasFeast == false and s0.canPromptFeast == false and s0.passId == nil and s0.feastEnabled == false, "pass id 0: not configured, not owned, not promptable, no pass id")
		T.eq(#w0.prompts, 0, "pass id 0: nothing is prompted")
	end)

	T.case("R3 decision 3 on forced copies: the exact-fish odds line for every size, mutation and earnings roll at luck 2 (manual), 3 (Perfect), 2 (AUTO) and 100 (100x), every rarity: oddsN = the product of the five real chances, oddsText = the Python caption; the kit caption = species x rarity only", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "charges", 200)
		local LAST = { 3000, 4800, 6000, 7200, 8200, 9000, 9500, 9800, 10000 }
		local n = 0
		local species = D.zones[3][8]
		for si, size in ipairs(D.sizes) do
			for mi, mutation in ipairs(D.mutations) do
				for yi, pct in ipairs(D.yields) do
					n += 1
					local route = n % 4
					local tier = (n + si + mi) % 6 + 1
					local options = { species = species[n % 6 + 1][3], tier = TIERS[tier], size = size, mutation = mutation, ticket = LAST[yi] }
					if route == 1 then
						options.hold = 1.1
					elseif route == 2 then
						options.auto = true
					elseif route == 3 then
						options.boosted = true
					end
					local r = K.catch(w, p, options)
					local label = string.format("%s %s %s %d %% route %d", TIERS[tier], size, mutation, pct, route)
					if T.ok(r.tier == tier and r.size == size and r.mutation == mutation and r.yieldPct == pct, label .. ": the copy as forced", K.show(r.tierName) .. " " .. K.show(r.size) .. " " .. K.show(r.mutation) .. " " .. K.show(r.yieldPct)) then
						T.eq(r.luck, ({ [0] = 2, 3, 2, 100 })[route], label .. ": luck")
						ctx.odds(r, label)
						T.ok(r.oddsText ~= "1 in 1", label .. ": never '1 in 1'")
					end
					w.decide(p, "Release")
				end
			end
			task.wait()
		end
		T.eq(n, 144, "144 copies")
	end)

	T.case("R4 the tutorial gift is separate and unchanged: the first lift is a Common Standard Natural Sunstar Koi at $1/s x its earnings roll whatever bait, Feast, AUTO or luck; a roll that did not happen is left out of its odds line; it never counts as a baited slam", function()
		for i, ticket in ipairs({ 1, 3001, 10000 }) do
			local w = K.open(ctx, { pier = true })
			local p = w.join(40 + i)
			w.fire("Preview", p, "yieldTicket", ticket)
			w.U = 0.999
			local r
			if i == 2 then
				w.fire("Begin", p, 1, { auto = true })
				w.wait(0.5)
				w.fire("Release", p, 1, 550, false)
				r = w.last("Result", p)
			else
				r = w.lift(p, 1, i == 3 and 1.1 or 0.5)
			end
			local label = "gift with yield ticket " .. ticket
			if T.ok(type(r) == "table" and r.first == true, label .. ": a first catch") then
				T.eq(r.speciesId, KOI, label .. ": Sunstar Koi")
				T.eq(r.tier, 1, label .. ": tier 1")
				T.eq(r.tierName, "Common", label .. ": Common")
				T.eq(r.size, "Standard", label .. ": Standard")
				T.eq(r.mutation, "Natural", label .. ": Natural")
				T.eq(r.yieldPct, ({ 100, 115, 400 })[i], label .. ": the earnings roll")
				T.eq(r.rate, ({ "1", "1", "4" })[i], label .. ": rate")
				T.eq(r.baitId, nil, label .. ": no bait bonus")
				T.eq(r.catchMeters, 0, label .. ": catchMeters 0")
				local n = 10000 / D.yieldWeights[table.find(D.yields, r.yieldPct)]
				T.ok(K.near(r.oddsN, n, 1e-9), label .. ": oddsN = only the earnings roll (10000 / its weight)", "expected " .. n .. ", got " .. K.show(r.oddsN))
				T.eq(r.oddsText, "1 in " .. O.gift[table.find(D.yields, r.yieldPct)], label .. ": oddsText (Python)")
				local profile = w.LiftService.getProfile(p)
				local pending = profile.pendingCatch
				T.ok(type(pending) == "table" and (pending.tier == "Common" or pending.tier == 1) and pending.size == "Standard" and pending.mutation == "Natural", label .. ": saved as a Common Standard Natural copy")
			end
		end
	end)

	T.case("R5 no rarity or payout from the species: 240 unforced lifts in the Kelp Forest and the Void over the whole range of the server's draws: every Result's rate, payout, label and odds follow the COPY's rolled rarity; all six species and several rarities appear; a species is seen at more than one rarity", function()
		local w = K.open(ctx, {})
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local seenSpecies, seenTier, pairsSeen, bySpecies = {}, {}, {}, {}
		local lifts = 0
		for _, strength in ipairs({ 150, 100000 }) do
			w.fire("Preview", p, "strength", strength)
			for i = 1, 120 do
				w.U = ((i * 0.618034) % 1)
				w.V = ((i * 0.414214) % 1)
				w.Y = (i * 83) % 10000 + 1
				-- the harness's stand-in draws: w.S = the species ticket 1..6, w.U -> the rarity ticket
				w.S = (i * 5) % N + 1
				local options = {}
				if i % 5 == 0 then
					options.auto = true
				elseif i % 7 == 0 then
					w.fire("Preview", p, "charges", 1)
					options.boosted = true
				elseif i % 2 == 0 then
					options.hold = 1.1
				end
				local r = K.catch(w, p, options)
				lifts += 1
				ctx.sound(w, p, r, "lift " .. lifts)
				ctx.odds(r, "lift " .. lifts)
				seenSpecies[r.speciesId] = true
				seenTier[r.tier] = true
				pairsSeen[r.speciesId .. ":" .. tostring(r.tier)] = true
				bySpecies[r.speciesId] = bySpecies[r.speciesId] or {}
				bySpecies[r.speciesId][r.tier] = true
				w.decide(p, "Release")
				if i % 20 == 0 then
					task.wait()
				end
			end
		end
		w.V, w.Y, w.S = 0.5, nil, nil
		local species, tiers, multi = 0, 0, 0
		for _ in pairs(seenSpecies) do
			species += 1
		end
		for _ in pairs(seenTier) do
			tiers += 1
		end
		for _, set in pairs(bySpecies) do
			local k = 0
			for _ in pairs(set) do
				k += 1
			end
			if k > 1 then
				multi += 1
			end
		end
		T.note(string.format("R5: %d lifts gave %d species, %d rarities, %d species seen at more than one rarity (the harness's deterministic stand-in draws)", lifts, species, tiers, multi))
		T.eq(species, 2 * N, "all six (nine) species of both biomes were caught")
		T.ok(tiers >= 4, "at least four rarities were rolled", tostring(tiers))
		T.ok(multi >= 10, "at least ten species were seen at more than one rarity (species and rarity are separate draws)", tostring(multi))
	end)

	T.case("R6 the two draws end to end (the harness hands the server exact tickets): in the Kelp Forest, on six routes (manual 2, Perfect 3, AUTO 2, 100x 100, Kelp Roll 5, Kelp Roll Perfect 7.5), the first and the last ticket of every rarity interval gives that rarity and every species ticket 1..6 gives its species, in every combination; rate, label and odds follow", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		if type(w.invoke) ~= "function" then
			T.note("R6 SKIPPED: this harness has no exact-ticket stand-in (w.rarityTickets / w.species)")
			return
		end
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "landed", 300)
		w.fire("Preview", p, "charges", 100)
		local zone = D.zones[3]
		local routes = {
			{ "manual", {}, K.luckRow(O, 2, 0, false, false, false), false },
			{ "Perfect", { hold = 1.1 }, K.luckRow(O, 2, 0, true, false, false), false },
			{ "AUTO", { auto = true }, K.luckRow(O, 2, 0, false, false, false), false },
			{ "100x", { boosted = true }, K.luckRow(O, 2, 0, false, false, true), false },
			{ "Kelp Roll", {}, K.luckRow(O, 2, 3, false, false, false), true },
			{ "Kelp Roll Perfect", { hold = 1.1 }, K.luckRow(O, 2, 3, true, false, false), true },
			{ "Kelp Roll AUTO", { auto = true }, K.luckRow(O, 2, 0, false, false, false), true },
			{ "Kelp Roll 100x", { boosted = true }, K.luckRow(O, 2, 0, false, false, true), true },
		}
		local n = 0
		for _, route in ipairs(routes) do
			if route[4] and w.snap(p).bait.equipped ~= "kelp_roll" then
				buy(w, p, "kelp_roll")
			end
			local row = route[3]
			local run = 0
			for t, tier in ipairs(TIERS) do
				local first, last = run + 1, run + row[8][t]
				run = last
				for e, ticket in ipairs({ first, last }) do
					n += 1
					local k = (n + t) % N + 1
					w.species = { k }
					w.rarityTickets = { ticket }
					local r = K.catch(w, p, route[2])
					local label = string.format("%s, rarity ticket %d of %d, species ticket %d", route[1], ticket, row[9], k)
					T.eq(r.luck, row[6] / row[7], label .. ": the lift's luck")
					T.eq(r.tierName, tier, label .. ": rarity")
					T.eq(r.speciesId, SP(3)[k][3], label .. ": species")
					T.eq(r.rate, zone[7][t], label .. ": rate (Standard, Natural, 100 %)")
					T.eq(r.variantWeight, row[8][t], label .. ": variantWeight")
					T.eq(r.variantTotal, N * row[9], label .. ": variantTotal")
					ctx.odds(r, label)
					w.decide(p, "Release")
				end
			end
			-- all six species tickets at one rarity ticket: six different species, the same rarity
			local seen = {}
			for k = 1, N do
				w.species = { k }
				w.rarityTickets = { row[8][1] + 1 } -- the first Uncommon ticket
				local r = K.catch(w, p, route[2])
				T.ok(r.speciesId == SP(3)[k][3] and r.tierName == "Uncommon", route[1] .. ": species ticket " .. k .. " -> " .. SP(3)[k][2] .. ", Uncommon", K.show(r.speciesId) .. " " .. K.show(r.tierName))
				seen[r.speciesId] = true
				w.decide(p, "Release")
			end
		end
		w.species, w.rarityTickets = nil, nil
		T.note("R6: " .. n .. " boundary lifts through the remotes")
	end)
end
