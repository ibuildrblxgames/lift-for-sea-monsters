--!nonstrict
-- Fish17Verify.Pure: the tables and the math of the Bait-and-Fish package as pure functions of the
-- candidate's modules (DepthPools, Cash, Income, LuckyOdds, CatchMath, BaitCatalog), against the
-- Python tables XData / XOdds (from Data/Pools.json, Data/Variants.csv and the handoff).
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	-- (phase 20) the expansion switch of the folders under test (ctx.N = 6 or 9 equally likely species
	-- per biome; ctx.species(stage) = XData's six, then the three of Expansion 01 when it is on)
	local N = ctx.N or 6
	local SP = ctx.species or function(stage)
		return D.zones[stage][8]
	end
	local TIERS = D.tiers

	T.case("P0 the modules of the package exist and load: DepthPools (shared), MarketRoute (server), Income, LuckyOdds, CatchMath, Cash, BaitCatalog, BaitService, RoyalFeast", function()
		T.ok(ctx.shared:FindFirstChild("DepthPools") ~= nil, "DepthPools is a shared module (decision 1)", "not in " .. ctx.shared:GetFullName())
		T.ok(ctx.server:FindFirstChild("MarketRoute") ~= nil, "MarketRoute is a server module (decision 1)", "not in " .. ctx.server:GetFullName())
		local load = K.modules(ctx)
		for _, name in ipairs({ "DepthPools", "Income", "LuckyOdds", "CatchMath", "Cash", "BigCash", "Strength", "BaitCatalog", "RoyalFeast" }) do
			local ok, m = pcall(load, name)
			T.ok(ok and type(m) == "table", name .. " loads", tostring(m))
		end
	end)

	T.case("P1 all 432 species x rarity base rates = Pools.json / Variants.csv: DepthPools.baseFor, Cash.baseFor(catalog id, rarity), Cash.rate(.., rarity) of a Standard Natural 100 % copy; every species can be every rarity", function()
		local load = K.modules(ctx)
		local Pools, Cash = load("DepthPools"), load("Cash")
		T.ok(type(Cash.baseFor) == "function", "Cash.baseFor exists (decision 4)")
		local n = 0
		for z, zone in ipairs(D.zones) do
			for _, f in ipairs(zone[8]) do
				for t, tier in ipairs(TIERS) do
					local want = zone[7][t]
					local ok, got = pcall(Pools.baseFor, f[1], tier)
					if not ok then
						ok, got = pcall(Pools.baseFor, f[3], tier)
					end
					T.eq(ok and got or ("ERROR " .. tostring(got)), want, "DepthPools.baseFor(" .. f[1] .. ", " .. tier .. ")")
					local ok2, got2 = pcall(Cash.baseFor, f[3], tier)
					T.eq(ok2 and got2 or ("ERROR " .. tostring(got2)), want, "Cash.baseFor(" .. f[3] .. ", " .. tier .. ")")
					local ok3, got3 = pcall(Cash.rate, f[3], "Standard", "Natural", 0, 100, nil, tier)
					T.eq(ok3 and got3 or ("ERROR " .. tostring(got3)), want, "Cash.rate(" .. f[3] .. ", Standard, Natural, 0, 100, nil, " .. tier .. ")")
					n += 1
				end
			end
			task.wait()
		end
		T.eq(n, 432, "432 pairs checked")
		-- the handoff's examples
		T.eq(Cash.baseFor("13-Jade-Whiskercat", "Common"), "5000", "Jade Whiskercat Common $5,000/s")
		T.eq(Cash.baseFor("13-Jade-Whiskercat", "Secret"), "700000", "Jade Whiskercat Secret $700,000/s")
		T.eq(Cash.baseFor("18-Wildtide-Stag", "Common"), "5000", "Wildtide Stag Common $5,000/s")
		T.eq(Cash.baseFor("18-Wildtide-Stag", "Secret"), "700000", "Wildtide Stag Secret $700,000/s")
		T.eq(Cash.baseFor("18-Wildtide-Stag", "Legendary"), "190000", "Legendary $190,000/s")
		T.eq(Cash.baseFor("67-Starwish-Bunnyfin", "Common"), "5" .. string.rep("0", 35), "the Cosmic minimum: $500Dc/s")
		T.eq(Cash.short and Cash.short("5" .. string.rep("0", 35)), "$500Dc", "which reads $500Dc")
		-- nothing that is not a rarity
		for _, bad in ipairs({ "Mythic", "common", "", 7, 0 }) do
			local ok, got = pcall(Cash.baseFor, "13-Jade-Whiskercat", bad)
			T.ok(not ok or got == nil, "Cash.baseFor refuses the rarity " .. K.show(bad), K.show(got))
		end
	end)

	T.case("P2 DepthPools: 12 biomes, six exclusive species each (ids, names, order = the data), floors = the Common rate, first metres, legacy rarity = the species' old place", function()
		local load = K.modules(ctx)
		local Pools = load("DepthPools")
		T.eq(#Pools.zones, 12, "12 zones")
		local seen = {}
		for z, zone in ipairs(D.zones) do
			local got = Pools.zones[z] or {}
			T.eq(got.start, zone[2], "zone " .. z .. " first metre")
			T.eq(got.label, zone[1], "zone " .. z .. " name")
			T.eq(got.floor, zone[7][1], "zone " .. z .. " floor = its Common rate")
			T.eq(type(got.fish) == "table" and #got.fish or -1, 6, "zone " .. z .. ": six species")
			for i, f in ipairs(zone[8]) do
				local row = type(got.fish) == "table" and got.fish[i] or {}
				T.ok(row.id == f[1] or row.id == f[3], "zone " .. z .. " species " .. i .. " id", K.show(row.id))
				T.eq(row.name, f[2], "zone " .. z .. " species " .. i .. " name")
				T.ok(not seen[row.id], "species " .. tostring(row.id) .. " is in one biome only")
				seen[row.id or 0] = true
				local legacy = Pools.legacyTier and (Pools.legacyTier[f[1]] or Pools.legacyTier[f[3]])
				T.eq(legacy, TIERS[i], f[2] .. ": legacy rarity")
			end
			for t, tier in ipairs(TIERS) do
				T.eq(type(got.byTier) == "table" and got.byTier[tier] or nil, zone[7][t], "zone " .. z .. " byTier." .. tier)
			end
		end
		for _, row in ipairs(D.minimums) do
			local ok, zone = pcall(Pools.at, row[1])
			T.eq(ok and zone or tostring(zone), row[2], "DepthPools.at(" .. row[1] .. ")")
			local ok2, minimum = pcall(Pools.minimum, row[1])
			T.eq(ok2 and minimum or tostring(minimum), K.expand(row[3]), "DepthPools.minimum(" .. row[1] .. ")")
		end
	end)

	T.case("P3 Cash.rate with the copy's rarity = Python: 12 biomes x 6 rarities x 4 sizes x 4 mutations x 9 yields (every species in turn), Cosmic ranks 1..3, the eight Void bands at both ends", function()
		local load = K.modules(ctx)
		local Cash = load("Cash")
		local n = 0
		for z, zone in ipairs(D.zones) do
			for t, tier in ipairs(TIERS) do
				local want = K.row(D.rates[z][t])
				local k = 0
				for _, size in ipairs(D.sizes) do
					for _, mutation in ipairs(D.mutations) do
						for _, pct in ipairs(D.yields) do
							k += 1
							local id = zone[8][(k + t) % 6 + 1][3]
							local ok, got = pcall(Cash.rate, id, size, mutation, 0, pct, nil, tier)
							T.eq(ok and got or ("ERROR " .. tostring(got)), want[k], string.format("Cash.rate(%s, %s, %s, 0, %d, nil, %s)", id, size, mutation, pct, tier))
							n += 1
						end
					end
				end
			end
			task.wait()
		end
		-- Cosmic ranks
		for stage = 1, 3 do
			for t, tier in ipairs(TIERS) do
				local want = K.row(D.cosmic[stage][t])
				local k = 0
				for _, size in ipairs(D.sizes) do
					for _, mutation in ipairs(D.mutations) do
						for _, pct in ipairs(D.yields) do
							k += 1
							local id = D.zones[12][8][(k + t) % 6 + 1][3]
							local ok, got = pcall(Cash.rate, id, size, mutation, stage, pct, 500000 + k, tier)
							T.eq(ok and got or ("ERROR " .. tostring(got)), want[k], string.format("Cash.rate(%s, %s, %s, rank %d, %d, %d m, %s)", id, size, mutation, stage, pct, 500000 + k, tier))
							n += 1
						end
					end
				end
			end
			task.wait()
		end
		-- the Void
		for band = 1, 8 do
			local low, high = 100000 + 50000 * (band - 1), 149999 + 50000 * (band - 1)
			for t, tier in ipairs(TIERS) do
				local want = K.row(D.void[band][t])
				local k = 0
				for _, size in ipairs(D.sizes) do
					for _, mutation in ipairs(D.mutations) do
						for _, pct in ipairs(D.yields) do
							k += 1
							local id = D.zones[11][8][(k + t) % 6 + 1][3]
							for _, meters in ipairs({ low, high }) do
								local ok, got = pcall(Cash.rate, id, size, mutation, (k % 4), pct, meters, tier)
								T.eq(ok and got or ("ERROR " .. tostring(got)), want[k], string.format("Cash.rate(%s, %s, %s, %d, %d, %d m, %s)", id, size, mutation, k % 4, pct, meters, tier))
								n += 1
							end
						end
					end
				end
			end
			task.wait()
		end
		T.note("P3: " .. n .. " rates compared with Python")
		-- band multipliers on the handoff's own numbers
		T.eq(Cash.rate("61-Duskwing-Imp", "Standard", "Natural", 0, 100, 100000, "Common"), "3" .. string.rep("0", 30), "Void entry, Common: $3No")
		T.eq(Cash.rate("61-Duskwing-Imp", "Standard", "Natural", 0, 100, 499999, "Common"), "384" .. string.rep("0", 30), "Void 499,999 m, Common: x128")
		T.eq(Cash.rate("66-Singularity-Wyrm", "Standard", "Natural", 0, 100, 499999, "Common"), "384" .. string.rep("0", 30), "the former Secret species as a Common at 499,999 m: the same $384No")
		T.eq(Cash.rate("67-Starwish-Bunnyfin", "Standard", "Natural", 0, 100, 500000, "Common"), "5" .. string.rep("0", 35), "500,000 m, Common: $500Dc, no depth factor")
		-- a landing outside the species' biome is refused, never priced from a shallower pool
		for _, case in ipairs({ { "13-Jade-Whiskercat", 199 }, { "13-Jade-Whiskercat", 500 }, { "61-Duskwing-Imp", 500000 }, { "67-Starwish-Bunnyfin", 499999 }, { "07-Moonbow-Tang", 200 } }) do
			local ok, got = pcall(Cash.rate, case[1], "Standard", "Natural", 0, 100, case[2], "Common")
			T.ok(not ok or got == nil, case[1] .. " at " .. case[2] .. " m is refused (no shallow fallback)", K.show(got))
		end
	end)

	T.case("P4 without a rarity the species' legacy rarity is used (old callers and old copies keep their historical rate): Cash.rate(id, size, mutation, rank, yield, metres) for all 72 species = the legacy row; = the pre-phase-17 Cash.rate", function()
		local load = K.modules(ctx)
		local Cash = load("Cash")
		local OldCash = nil
		if ctx.old then
			local folder = ctx.H16.sandbox(ctx.old, ctx.old)
			table.insert(T.worlds, { close = function()
				folder:Destroy()
			end })
			OldCash = require(folder.Cash)
		end
		local n = 0
		for z, zone in ipairs(D.zones) do
			for i, f in ipairs(zone[8]) do
				local want = K.row(D.rates[z][i])
				local k = 0
				for _, size in ipairs(D.sizes) do
					for _, mutation in ipairs(D.mutations) do
						for _, pct in ipairs(D.yields) do
							k += 1
							if (k + i) % 5 == 0 or k == 1 then
								local ok, got = pcall(Cash.rate, f[3], size, mutation, 0, pct, nil)
								T.eq(ok and got or ("ERROR " .. tostring(got)), want[k], string.format("Cash.rate(%s, %s, %s, 0, %d) without a rarity", f[3], size, mutation, pct))
								if OldCash then
									T.eq(ok and got or nil, OldCash.rate(f[3], size, mutation, 0, pct, nil), string.format("= the old server's rate (%s, %s, %s, %d)", f[3], size, mutation, pct))
								end
								n += 1
							end
						end
					end
				end
				T.eq(Cash.baseFor(f[3]), zone[7][i], "Cash.baseFor(" .. f[3] .. ") without a rarity = its legacy rarity's base")
			end
			task.wait()
		end
		T.note("P4: " .. n .. " legacy rates")
	end)

	-- the pool of a loadout from the candidate's LuckyOdds (the kit's Odds.Bait / Odds.Slam)
	local function poolOf(Odds, stage, row)
		if row[5] == 1 then
			return Odds.Slam(stage, row[1], false, true)
		end
		return Odds.Bait(stage, row[1], row[2], row[3] == 1, row[4] == 1)
	end
	ctx.poolOf = poolOf

	T.case("P5 LuckyOdds at every luck (2 / 5 base x 13 bonuses x Perfect x Feast, and 100x) in all 12 biomes: six species of exactly 1/6 each, six rarities with tickets 66000 : 24000 : 8000L : 1800L : 199L : L, base rate per rarity, 36 variants", function()
		local load = K.modules(ctx)
		local Odds = load("LuckyOdds")
		local n = 0
		for r, row in ipairs(O.luck) do
			local label = string.format("luck %d/%d (base %d +%d%s%s%s)", row[6], row[7], row[1], row[2], row[3] == 1 and " Perfect" or "", row[4] == 1 and " Feast" or "", row[5] == 1 and " 100x" or "")
			for stage = 1, 12 do
				if r <= 12 or r >= #O.luck - 1 or (r + stage) % 4 == 0 then
					local ok, pool = pcall(poolOf, Odds, stage, row)
					if not T.ok(ok and type(pool) == "table", label .. " zone " .. stage .. ": a pool", tostring(pool)) then
						break
					end
					local zone = D.zones[stage]
					-- species
					T.eq(#pool.outcomes, N, label .. " zone " .. stage .. ": six species (nine with the expansion)")
					local w1 = pool.outcomes[1] and pool.outcomes[1].weight
					local sum = 0
					for i, f in ipairs(SP(stage)) do
						local o = pool.outcomes[i] or {}
						T.ok(o.id == f[1] or o.id == f[3], label .. " zone " .. stage .. " species " .. i .. " id", K.show(o.id))
						T.ok(type(o.weight) == "number" and o.weight > 0 and o.weight == w1, label .. " zone " .. stage .. " species " .. i .. ": the same weight as the others", K.show(o.weight))
						T.ok(K.near(o.percent, 100 / N), label .. " zone " .. stage .. " species " .. i .. ": 16.666.. %", K.show(o.percent))
						sum += (o.weight or 0)
					end
					T.eq(pool.total, sum, label .. " zone " .. stage .. ": species total = the sum of six equal weights")
					T.ok(K.near(pool.multiplier, row[6] / row[7]), label .. " zone " .. stage .. ": multiplier", K.show(pool.multiplier))
					-- rarities
					local rarity = pool.rarity
					if T.ok(type(rarity) == "table" and type(rarity.outcomes) == "table" and #rarity.outcomes == 6, label .. " zone " .. stage .. ": pool.rarity has six outcomes") then
						local scale = rarity.total / row[9]
						for t, tier in ipairs(TIERS) do
							local o = rarity.outcomes[t]
							T.eq(o.tier, tier, label .. " zone " .. stage .. " rarity " .. t .. " name")
							T.eq(o.weight, row[8][t] * scale, label .. " zone " .. stage .. " " .. tier .. " tickets (x " .. scale .. ")")
							T.ok(o.weight % 1 == 0, label .. " zone " .. stage .. " " .. tier .. ": whole tickets", K.show(o.weight))
							T.ok(K.near(o.percent, 100 * row[8][t] / row[9]), label .. " zone " .. stage .. " " .. tier .. " percent", K.show(o.percent))
							T.eq(o.basePerSecond, zone[7][t], label .. " zone " .. stage .. " " .. tier .. " basePerSecond")
						end
						T.eq(rarity.total, row[9] * scale, label .. " zone " .. stage .. ": rarity total")
						-- 36 variants
						if type(Odds.Variants) == "function" then
							local v = Odds.Variants(pool)
							T.eq(#v.outcomes, 6 * N, label .. " zone " .. stage .. ": 36 variants (54 with the expansion)")
							T.eq(v.total, pool.total * rarity.total, label .. " zone " .. stage .. ": variants total")
							local k = 0
							for i, f in ipairs(SP(stage)) do
								for t, tier in ipairs(TIERS) do
									k += 1
									local o = v.outcomes[k] or {}
									T.ok((o.id == f[1] or o.id == f[3]) and o.tier == tier and o.weight == pool.outcomes[i].weight * rarity.outcomes[t].weight and K.near(o.percent, 100 * row[8][t] / row[9] / N), label .. " zone " .. stage .. " variant " .. f[2] .. " " .. tier, K.show(o.id) .. " " .. K.show(o.tier) .. " " .. K.show(o.weight) .. " " .. K.show(o.percent))
								end
							end
						else
							T.fail("LuckyOdds.Variants is missing")
						end
					end
					n += 1
				end
			end
			task.wait()
		end
		T.note("P5: " .. n .. " pools")
	end)

	T.case("P6 every rarity ticket boundary: the first and the last ticket of each of the six intervals picks that rarity, at every luck; every species ticket 1..6 picks its species; tickets outside are refused; the two draws are independent tables", function()
		local load = K.modules(ctx)
		local Odds = load("LuckyOdds")
		local n = 0
		for r, row in ipairs(O.luck) do
			local label = string.format("luck %d/%d", row[6], row[7])
			local stage = (r - 1) % 12 + 1
			local pool = poolOf(Odds, stage, row)
			local rarity = pool.rarity
			local scale = rarity.total / row[9]
			local run = 0
			for t, tier in ipairs(TIERS) do
				local first, last = run * scale + 1, (run + row[8][t]) * scale
				run += row[8][t]
				for _, ticket in ipairs({ first, last }) do
					local ok, hit = pcall(Odds.Pick, rarity, ticket)
					T.eq(ok and type(hit) == "table" and hit.tier or ("ERROR " .. tostring(hit)), tier, label .. ": rarity ticket " .. ticket .. " of " .. rarity.total)
					n += 1
				end
			end
			for _, bad in ipairs({ 0, rarity.total + 1, 1.5 }) do
				T.ok(not pcall(Odds.Pick, rarity, bad), label .. ": rarity ticket " .. bad .. " is refused")
			end
			local zone = D.zones[stage]
			local per = pool.total / N
			for i, f in ipairs(SP(stage)) do
				for _, ticket in ipairs({ (i - 1) * per + 1, i * per }) do
					local ok, hit = pcall(Odds.Pick, pool, ticket)
					T.ok(ok and type(hit) == "table" and (hit.id == f[1] or hit.id == f[3]), label .. " zone " .. stage .. ": species ticket " .. ticket .. " -> " .. f[2], ok and K.show(hit.id) or tostring(hit))
					n += 1
				end
			end
			T.ok(not pcall(Odds.Pick, pool, 0) and not pcall(Odds.Pick, pool, pool.total + 1), label .. ": species tickets outside 1.." .. pool.total .. " are refused")
		end
		T.note("P6: " .. n .. " boundary tickets")
	end)

	T.case("P7 the specimen rolls are unchanged: sizes 8500 / 1250 / 240 / 10, mutations 9600 / 300 / 90 / 10, yields 3000 / 1800 / 1200 / 1200 / 1000 / 800 / 500 / 300 / 200 of 10,000; every boundary ticket; Income.disclosure: eight Void bands", function()
		local load = K.modules(ctx)
		local Income, Cash = load("Income"), load("Cash")
		for i, name in ipairs(D.sizes) do
			local row = Income.sizes[i] or {}
			T.ok(row.name == name and row.weight == D.sizeWeights[i], "size " .. i, K.show(row.name) .. " " .. K.show(row.weight))
		end
		T.eq(#Income.sizes, 4, "four sizes")
		for i, name in ipairs(D.mutations) do
			local row = Income.mutations[i] or {}
			T.ok(row.name == name and row.weight == D.mutationWeights[i], "mutation " .. i, K.show(row.name) .. " " .. K.show(row.weight))
		end
		T.eq(#Income.mutations, 4, "four mutations")
		local run = 0
		for i, pct in ipairs(D.yields) do
			local row = Income.yields[i] or {}
			T.ok(row.pct == pct and row.weight == D.yieldWeights[i], "yield " .. i, K.show(row.pct) .. " " .. K.show(row.weight))
			T.eq(Income.rollYield(run + 1), pct, "yield ticket " .. (run + 1))
			run += D.yieldWeights[i]
			T.eq(Income.rollYield(run), pct, "yield ticket " .. run)
		end
		T.eq(#Income.yields, 9, "nine yields")
		T.ok(not pcall(Income.rollYield, 0) and not pcall(Income.rollYield, 10001), "yield tickets outside 1..10000 are refused")
		-- sizes and mutations through the kit's Income.newCatch (tickets = { size, mutation, yieldTicket })
		if type(Income.newCatch) == "function" then
			local function made(sizeTicket, mutationTicket)
				local ok, fish = pcall(Income.newCatch, "kelp_bass", "u1", { size = sizeTicket, mutation = mutationTicket, yieldTicket = 1 }, 250, "Epic")
				if not ok then
					ok, fish = pcall(Income.newCatch, "13-Jade-Whiskercat", "u1", { size = sizeTicket, mutation = mutationTicket, yieldTicket = 1 }, 250, "Epic")
				end
				return ok and fish or { error = tostring(fish) }
			end
			local a = 0
			for i, name in ipairs(D.sizes) do
				local first, last = made(a + 1, 1), made(a + D.sizeWeights[i], 1)
				T.ok(first.size == name and last.size == name, "size tickets " .. (a + 1) .. " and " .. (a + D.sizeWeights[i]) .. " -> " .. name, K.show(first.size or first.error) .. " / " .. K.show(last.size))
				a += D.sizeWeights[i]
			end
			a = 0
			for i, name in ipairs(D.mutations) do
				local first, last = made(1, a + 1), made(1, a + D.mutationWeights[i])
				T.ok(first.mutation == name and last.mutation == name, "mutation tickets " .. (a + 1) .. " and " .. (a + D.mutationWeights[i]) .. " -> " .. name, K.show(first.mutation or first.error) .. " / " .. K.show(last.mutation))
				a += D.mutationWeights[i]
			end
			local fish = made(1, 1)
			T.ok(fish.tier == "Epic" and fish.depthVersion == 2 and fish.stage == 3 and fish.catchMeters == 250 and fish.yieldPct == 100, "Income.newCatch stamps a v2 copy: rarity, depthVersion 2, stage, landing, yield", K.show(fish.tier) .. " " .. K.show(fish.depthVersion) .. " " .. K.show(fish.stage) .. " " .. K.show(fish.error))
		else
			T.note("P7: Income.newCatch is not exposed under the kit's name; the size / mutation tickets are checked end to end instead (group R)")
		end
		local info = Income.disclosure(0, 11, 100000)
		T.eq(#info.voidBands, 8, "eight Void bands")
		for i = 0, 7 do
			local band = info.voidBands[i + 1] or {}
			T.ok(band.minMeters == 100000 + 50000 * i and band.maxMeters == 149999 + 50000 * i and band.multiplier == 2 ^ i, "Void band " .. (i + 1), K.show(band.minMeters) .. " .. " .. K.show(band.maxMeters) .. " x" .. K.show(band.multiplier))
		end
		T.eq(info.totalPerRoll, 10000, "10,000 tickets per roll")
		T.eq(Income.disclosure(0, 12, 500000).minimumPerSecond, "5" .. string.rep("0", 35), "disclosure at 500,000 m: the minimum is $500Dc/s")
		T.eq(Income.disclosure(0, 11, 499999).minimumPerSecond, "384" .. string.rep("0", 30), "disclosure at 499,999 m: the minimum is 128 x $3No")
	end)

	T.case("P8 the 12 permanent baits: id, name, biome, unlock metre, price, bonus = Pools.json; permanent, no uses / pack size anywhere in the catalog; Royal Feast: pass id 0, x2, 599", function()
		local load = K.modules(ctx)
		local Catalog, Feast, Income = load("BaitCatalog"), load("RoyalFeast"), load("Income")
		local list = Catalog
		if type(Catalog) == "table" and Catalog[1] == nil and type(Catalog.list) == "table" then
			list = Catalog.list
		elseif type(Catalog) == "table" and Catalog[1] == nil and type(Catalog.items) == "table" then
			list = Catalog.items
		end
		T.eq(#list, 12, "12 baits")
		for i, zone in ipairs(D.zones) do
			local item = list[i] or {}
			T.eq(item.id, zone[3], "bait " .. i .. " id")
			T.eq(item.name, zone[4], "bait " .. i .. " name")
			T.eq(item.price, zone[5], "bait " .. i .. " price")
			T.eq(item.bonus, zone[6], "bait " .. i .. " bonus")
			T.eq(item.depth, zone[2], "bait " .. i .. " unlock metre")
			T.eq(item.stage, i, "bait " .. i .. " stage")
			T.eq(item.permanent, true, "bait " .. i .. " is permanent")
			T.ok(item.uses == nil and item.portions == nil and item.pack == nil and item.count == nil, "bait " .. i .. ": no uses / portions / pack size", K.show(item.uses) .. " " .. K.show(item.portions))
			T.eq(Income.bait[zone[3]], zone[5], "Income.bait." .. zone[3])
		end
		T.eq(Feast.passId, 2121419702, "RoyalFeast.passId is the owner's pass 2121419702 (phase 18: on sale; it was 0 = offer disabled in phase 17)")
		T.eq(Feast.multiplier, 2, "Royal Feast x2")
		T.eq(Feast.id, "royal_feast", "Royal Feast id")
		T.eq(Feast.targetRobux, 599, "Royal Feast 599")
	end)

	T.case("P9 Pearl mini buddies unchanged: LuckyOdds.Pearl() = the pre-phase-17 table (ids, names, rarity labels, weights 40 / 27 / 18 / 10 / 4 / 1 of 100) and all 100 tickets pick the same buddy; Config.tuning.miniBuddies the same", function()
		local load = K.modules(ctx)
		local Odds, Config = load("LuckyOdds"), load("Config")
		local pearl = Odds.Pearl()
		T.eq(#pearl.outcomes, 6, "six Mini Buddies")
		T.eq(pearl.total, 100, "100 tickets")
		for i, weight in ipairs(D.pearl) do
			local o = pearl.outcomes[i] or {}
			T.eq(o.weight, weight, "Mini Buddy " .. i .. " weight")
			T.eq(o.percent, weight, "Mini Buddy " .. i .. " percent")
			T.eq(o.id, "mini_" .. D.zones[12][8][i][1], "Mini Buddy " .. i .. " id")
			T.eq(o.name, D.zones[12][8][i][2], "Mini Buddy " .. i .. " name")
			T.eq(o.tier, TIERS[i], "Mini Buddy " .. i .. " keeps its rarity label")
		end
		if ctx.old then
			local folder = ctx.H16.sandbox(ctx.old, ctx.old)
			table.insert(T.worlds, { close = function()
				folder:Destroy()
			end })
			local OldOdds, OldConfig = require(folder.LuckyOdds), require(folder.Config)
			local diffs = {}
			K.deepEqual(OldOdds.Pearl(), pearl, "Pearl()", diffs)
			T.ok(#diffs == 0, "LuckyOdds.Pearl() is exactly the old table", table.concat(diffs, "; "))
			local same = true
			local old = OldOdds.Pearl()
			for ticket = 1, 100 do
				same = same and OldOdds.Pick(old, ticket).id == Odds.Pick(pearl, ticket).id
			end
			T.ok(same, "all 100 Pearl tickets pick the same buddy as before")
			diffs = {}
			K.deepEqual(OldConfig.tuning.miniBuddies, Config.tuning.miniBuddies, "miniBuddies", diffs)
			T.ok(#diffs == 0, "Config.tuning.miniBuddies unchanged", table.concat(diffs, "; "))
			diffs = {}
			K.deepEqual(OldOdds.minis, Odds.minis, "minis", diffs)
			T.ok(#diffs == 0, "LuckyOdds.minis unchanged", table.concat(diffs, "; "))
		else
			T.note("P9: Fish17Verify.Old16 is missing: the comparison with the old Pearl table was skipped")
		end
	end)
end
