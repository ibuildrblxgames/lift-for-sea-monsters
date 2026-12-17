--!nonstrict
-- Fish17Verify.Resolve: the ONE resolve path (the kit's CatchMath.resolve / forBaitService) as a pure
-- function with scripted draws: 8 routes x 20 depth bands (both ends) x 6 species x 6 rarities x the
-- first and the last ticket of each rarity. The expected species, rarity and rate are the Python
-- tables; the draws are handed in the order the handoff states (species first, then rarity, then
-- size, mutation and the earnings roll). Also: landings that must be rejected.
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	-- (phase 20) the expansion switch of the folders under test (ctx.N = 6 or 9 equally likely species
	-- per biome; ctx.species(stage) = XData's six, then the three of Expansion 01 when it is on)
	local N = ctx.N or 6
	local SP = ctx.species or function(stage)
		return D.zones[stage][8]
	end
	local TIERS = D.tiers

	-- a generator that hands out the given tickets in order (what Random.new(seed) is replaced by)
	local function scripted(queue)
		return function(_seed, _pool)
			local g = {}
			function g:NextInteger(low, high)
				local v = table.remove(queue, 1)
				if v == nil then
					error("the resolve path drew more than five tickets", 0)
				end
				if v < low or v > high then
					error("ticket " .. tostring(v) .. " outside " .. low .. ".." .. high .. " (draw order differs)", 0)
				end
				return v
			end
			function g:NextNumber()
				return 0.5
			end
			return g
		end
	end

	-- depth bands: { zone, low, high }
	local bands = {}
	for z = 1, 10 do
		table.insert(bands, { z, D.zones[z][2], D.zones[z + 1][2] - 1 })
	end
	for band = 0, 7 do
		table.insert(bands, { 11, 100000 + 50000 * band, 149999 + 50000 * band })
	end
	table.insert(bands, { 12, 500000, 3200000 })

	-- routes: name, luck row (base, zone) -> row of XOdds, and the attempt
	local routes = {
		{ "Manual", function(base)
			return K.luckRow(O, base, 0, false, false, false)
		end, { kind = "Manual", perfect = false } },
		{ "Manual Perfect", function(base)
			return K.luckRow(O, base, 0, true, false, false)
		end, { kind = "Manual", perfect = true } },
		{ "Auto", function(base)
			return K.luckRow(O, base, 0, false, false, false)
		end, { kind = "Auto", perfect = false } },
		{ "Charge (100x)", function(_base)
			return K.luckRow(O, 2, 0, false, false, true)
		end, { kind = "Charge", perfect = false } },
		{ "Bait", function(base, zone)
			return K.luckRow(O, base, D.zones[zone][6], false, false, false)
		end, { bait = true, perfect = false, feast = false } },
		{ "Bait Perfect", function(base, zone)
			return K.luckRow(O, base, D.zones[zone][6], true, false, false)
		end, { bait = true, perfect = true, feast = false } },
		{ "Bait + Feast", function(base, zone)
			return K.luckRow(O, base, D.zones[zone][6], false, true, false)
		end, { bait = true, perfect = false, feast = true } },
		{ "Feast alone, Perfect", function(base)
			return K.luckRow(O, base, 0, true, true, false)
		end, { bait = false, perfect = true, feast = true } },
	}

	local function attempt(route, zone, meters, base, serial, uid)
		local shape = route[3]
		local a = {
			serial = serial, startStrength = math.ceil(meters / 2), landedMeters = meters, stage = zone,
			normalLuck = base, perfect = shape.perfect, specimenUid = uid, rollSeed = 12345,
		}
		if shape.kind then
			a.kind = shape.kind
			return a, false, 0
		end
		a.kind = "Manual"
		a.manual, a.auto, a.useCharge = true, false, false
		a.feast = shape.feast
		a.baitId = shape.bait and D.zones[zone][3] or nil
		return a, true, shape.bait and D.zones[zone][6] or 0
	end

	T.case("X1 the one resolve path with scripted draws: 8 routes (Manual, Perfect, Auto, 100x, Bait, Bait Perfect, Bait + Feast, Feast alone) x 20 depth bands at both ends x 6 species x 6 rarities x the first and last ticket of the rarity: species = the ticket's species of the landing's biome, rarity = the ticket's interval at that route's luck, rate = Python (Void bands, Cosmic floor), the kit caption, the v2 copy", function()
		local load = K.modules(ctx)
		local CatchMath, Cash = load("CatchMath"), load("Cash")
		if type(CatchMath.resolve) ~= "function" or type(CatchMath.forBaitService) ~= "function" then
			T.fail("CatchMath.resolve / CatchMath.forBaitService are not exposed (the handoff: resolve ordinary Manual, Auto and Charge attempts once using CatchMath.resolve)")
			return
		end
		local n, serial = 0, 0
		for b, band in ipairs(bands) do
			local zone = band[1]
			local base = (b % 2 == 1) and 2 or 5
			for _, route in ipairs(routes) do
				local row = route[2](base, zone)
				local luck = row[6] / row[7]
				for e, meters in ipairs({ band[2], band[3] }) do
					local run = 0
					for t, tier in ipairs(TIERS) do
						local first, last = run + 1, run + row[8][t]
						run = last
						for k = 1, N do
							for _, ticket in ipairs({ first, last }) do
								serial += 1
								local a, boosted, bonus = attempt(route, zone, meters, base, serial, serial)
								local random = scripted({ k, ticket, 1, 1, 1 })
								local ok, fish
								if boosted then
									ok, fish = pcall(CatchMath.forBaitService, a, bonus, 12345, serial, random)
								else
									ok, fish = pcall(CatchMath.resolve, a, random)
								end
								n += 1
								local label = string.format("%s at %d m, species ticket %d, rarity ticket %d of %d", route[1], meters, k, ticket, row[9])
								if not ok or type(fish) ~= "table" then
									T.fail(label .. ": resolves", tostring(fish))
								else
									local f = SP(zone)[k]
									local want = K.expectRate(D, K.fish(D, f[3]) and f[3] or D.zones[zone][8][1][3], t, "Standard", "Natural", 0, 100, meters) -- (phase 20) a new species earns what its biome's species earn
									local okRate, rate = pcall(CatchMath.rate, fish, 0)
									local good = (fish.speciesId == f[3] or fish.id == f[3] or fish.id == f[1])
										and (fish.tierName == tier or fish.tier == tier)
										and okRate and rate == want
										and fish.catchMeters == meters and fish.stage == zone and fish.depthVersion == 2
										and fish.size == "Standard" and fish.mutation == "Natural" and fish.yieldPct == 100
										and fish.variantWeight == row[8][t] and fish.variantTotal == N * row[9]
										and fish.multiplier == luck
										and (if N == 6 then (row[10][t] == "?" or fish.oddsText == "1 in " .. row[10][t]) else fish.oddsText == ctx.kitCaption(N * row[9] / row[8][t]))
									T.ok(good, label .. ": " .. f[2] .. " " .. tier .. " at $" .. want .. "/s", string.format("got %s %s rate %s, landing %s, stage %s, v%s, weight %s / %s, luck %s, caption %s (wanted luck %s, weight %d / %d, caption 1 in %s)", K.show(fish.speciesId or fish.id), K.show(fish.tierName or fish.tier), K.show(rate), K.show(fish.catchMeters), K.show(fish.stage), K.show(fish.depthVersion), K.show(fish.variantWeight), K.show(fish.variantTotal), K.show(fish.multiplier), K.show(fish.oddsText), tostring(luck), row[8][t], N * row[9], row[10][t]))
								end
							end
						end
					end
				end
			end
			task.wait()
		end
		T.note("X1: " .. n .. " scripted catches through CatchMath.resolve / forBaitService")
	end)

	T.case("X2 the specimen draws of the same path: every boundary ticket of the size, mutation and earnings rolls gives its row, whatever the species and rarity; the rate is Python's for the full copy; two catches with the same tickets are the same copy (replay)", function()
		local load = K.modules(ctx)
		local CatchMath = load("CatchMath")
		if type(CatchMath.resolve) ~= "function" then
			T.fail("CatchMath.resolve is not exposed")
			return
		end
		local function bounds(weights)
			local list, run = {}, 0
			for i, w in ipairs(weights) do
				table.insert(list, { i, run + 1 })
				table.insert(list, { i, run + w })
				run += w
			end
			return list
		end
		local row = K.luckRow(O, 2, 0, false, false, false)
		local serial = 0
		local function one(zone, meters, k, t, sizeTicket, mutationTicket, yieldTicket)
			serial += 1
			local before = 0
			for i = 1, t - 1 do
				before += row[8][i]
			end
			local a = { kind = "Manual", serial = serial, startStrength = math.ceil(meters / 2), landedMeters = meters, stage = zone, normalLuck = 2, perfect = false, specimenUid = serial, rollSeed = 777 }
			return pcall(CatchMath.resolve, a, scripted({ k, before + 1, sizeTicket, mutationTicket, yieldTicket }))
		end
		local n = 0
		for _, place in ipairs({ { 3, 300 }, { 11, 275000 }, { 12, 500000 } }) do
			for _, s in ipairs(bounds(D.sizeWeights)) do
				for _, m in ipairs(bounds(D.mutationWeights)) do
					for _, y in ipairs(bounds(D.yieldWeights)) do
						n += 1
						local k, t = n % N + 1, (n // 6) % 6 + 1
						local ok, fish = one(place[1], place[2], k, t, s[2], m[2], y[2])
						local f = SP(place[1])[k]
						local label = string.format("zone %d, %s %s, tickets %d / %d / %d", place[1], f[2], TIERS[t], s[2], m[2], y[2])
						if not ok or type(fish) ~= "table" then
							T.fail(label .. ": resolves", tostring(fish))
						else
							local want = K.expectRate(D, K.fish(D, f[3]) and f[3] or D.zones[place[1]][8][1][3], t, D.sizes[s[1]], D.mutations[m[1]], 0, D.yields[y[1]], place[2])
							local okRate, rate = pcall(CatchMath.rate, fish, 0)
							T.ok(fish.size == D.sizes[s[1]] and fish.mutation == D.mutations[m[1]] and fish.yieldPct == D.yields[y[1]] and okRate and rate == want, label .. ": " .. D.sizes[s[1]] .. " " .. D.mutations[m[1]] .. " " .. D.yields[y[1]] .. " % at $" .. want .. "/s", K.show(fish.size) .. " " .. K.show(fish.mutation) .. " " .. K.show(fish.yieldPct) .. " " .. K.show(rate))
						end
					end
				end
			end
			task.wait()
		end
		T.note("X2: " .. n .. " specimen boundary catches")
		-- replay: the same attempt and the same tickets give the same copy
		local a = { kind = "Manual", serial = 9, startStrength = 150, landedMeters = 300, stage = 3, normalLuck = 2, perfect = false, specimenUid = 9, rollSeed = 4242 }
		local ok1, one1 = pcall(CatchMath.resolve, a)
		local ok2, one2 = pcall(CatchMath.resolve, a)
		if T.ok(ok1 and ok2 and type(one1) == "table", "resolve with the server's own generator (Random.new(seed))", tostring(one1)) then
			local diffs = {}
			K.deepEqual(one1, one2, "fish", diffs)
			T.ok(#diffs == 0, "the same persisted seed and uid replay the same copy (a retry never rerolls)", table.concat(diffs, "; "))
			local a2 = table.clone(a)
			a2.rollSeed = 4243
			local seen = {}
			for seed = 1, 400 do
				a2.rollSeed = seed
				local ok, fish = pcall(CatchMath.resolve, a2)
				if ok then
					seen[fish.speciesId or fish.id] = (seen[fish.speciesId or fish.id] or 0) + 1
				end
			end
			local kinds, least, most = 0, math.huge, 0
			for _, count in pairs(seen) do
				kinds += 1
				least, most = math.min(least, count), math.max(most, count)
			end
			T.eq(kinds, N, "400 seeds at 300 m: all six (nine) Kelp Forest species appear")
			T.ok(kinds == N and least >= 35 * 6 / N and most <= 105 * 6 / N, "400 seeds: every species between 35 and 105 times (1/6 each = 66.7; a sanity range, not a probability estimate)", "least " .. tostring(least) .. ", most " .. tostring(most))
		end
	end)

	T.case("X3 a missing, stale or impossible landing is rejected, never answered with a shallower fish; a bait or Feast on a plain route, a bad route, a bad seed or a bad uid are rejected", function()
		local load = K.modules(ctx)
		local CatchMath = load("CatchMath")
		if type(CatchMath.resolve) ~= "function" then
			T.fail("CatchMath.resolve is not exposed")
			return
		end
		local function base()
			return { kind = "Manual", serial = 1, startStrength = 150, landedMeters = 300, stage = 3, normalLuck = 2, perfect = false, specimenUid = 1, rollSeed = 99 }
		end
		T.ok((pcall(CatchMath.resolve, base())), "the reference attempt resolves")
		local bad = {
			{ "landing missing", function(a)
				a.landedMeters = nil
			end },
			{ "starting Strength missing", function(a)
				a.startStrength = nil
			end },
			{ "landing deeper than 2 x Strength (301 m with 150)", function(a)
				a.landedMeters = 301
				a.stage = nil
			end },
			{ "landing 500 m with 150 Strength", function(a)
				a.landedMeters = 500
				a.stage = 4
			end },
			{ "a fractional landing", function(a)
				a.landedMeters = 250.5
			end },
			{ "a negative landing", function(a)
				a.landedMeters = -1
				a.stage = nil
			end },
			{ "a stale biome (stage 2 for a 300 m landing)", function(a)
				a.stage = 2
			end },
			{ "a stale biome (stage 4 for a 300 m landing)", function(a)
				a.stage = 4
			end },
			{ "an unknown route", function(a)
				a.kind = "Pearl"
			end },
			{ "a bait on the plain route", function(a)
				a.baitId = "kelp_roll"
			end },
			{ "Feast on the plain route", function(a)
				a.feast = true
			end },
			{ "no seed", function(a)
				a.rollSeed = nil
			end },
			{ "seed 0", function(a)
				a.rollSeed = 0
			end },
			{ "a fractional seed", function(a)
				a.rollSeed = 1.5
			end },
			{ "no serial", function(a)
				a.serial = nil
			end },
		}
		for _, case in ipairs(bad) do
			local a = base()
			case[2](a)
			local ok, fish = pcall(CatchMath.resolve, a)
			T.ok(not ok, case[1] .. ": rejected", ok and ("resolved to " .. K.show(type(fish) == "table" and (fish.speciesId or fish.id))) or nil)
		end
		-- the tutorial gift only for the pending tutorial attempt in the Shallows
		if type(CatchMath.firstKoi) == "function" then
			local gift = { kind = "Tutorial", tutorialPending = true, serial = 1, startStrength = 1, landedMeters = 0, specimenUid = 1 }
			local ok, fish = pcall(CatchMath.firstKoi, 1, { yieldTicket = 10000 }, gift)
			if T.ok(ok and type(fish) == "table", "the tutorial gift for the pending tutorial attempt", tostring(fish)) then
				T.ok((fish.speciesId == "01-Sunstar-Koi" or fish.id == "goldfish") and (fish.tierName == "Common" or fish.tier == "Common") and fish.size == "Standard" and fish.mutation == "Natural" and fish.yieldPct == 400, "a Common Standard Natural Sunstar Koi with the ordinary earnings roll")
				local okRate, rate = pcall(CatchMath.rate, fish, 0)
				T.eq(okRate and rate, "4", "its rate: $4/s at 400 %")
			end
			for _, case in ipairs({ { "not pending", function(a)
				a.tutorialPending = false
			end }, { "another route", function(a)
				a.kind = "Manual"
			end }, { "outside the Shallows", function(a)
				a.startStrength, a.landedMeters = 100, 60
			end }, { "with a bait", function(a)
				a.baitId = "bread_bite"
			end }, { "as a 100x slam", function(a)
				a.useCharge = true
			end } }) do
				local a = table.clone(gift)
				case[2](a)
				T.ok(not pcall(CatchMath.firstKoi, 1, { yieldTicket = 1 }, a), "tutorial gift " .. case[1] .. ": rejected")
			end
		else
			T.fail("CatchMath.firstKoi is not exposed")
		end
	end)
end
