--!nonstrict
-- Econ12Verify.Pure: the tables and the pure math of the candidate folders against the kit's data
-- (Data/Economy.json, the CSVs) and exact Python arithmetic (XRates / XTables / XMore).
-- (phase 17, SERVER job) A species has no rarity of its own any more: Income.rate / distribution /
-- the records take the COPY's rarity. The Python tables of this checker are the rates of every
-- species AT ITS HISTORICAL RARITY (DepthPools.legacyTier), i.e. exactly what a copy caught before
-- phase 17 must keep earning. P1, R1 .. R4 and P4 were REWRITTEN to ask the real Income with that
-- rarity filled in (the `Legacy` view below): together they prove "old copies keep their
-- historical rate" for every Python value. P6 was REWRITTEN for the v2 record (rarity, landing).
-- The new species x rarity schedule (432 rates) is checked by the game's suite (Tests.Phase17).
return function(ctx)
	local T, K, R, X, M = ctx.T, ctx.K, ctx.R, ctx.X, ctx.M
	local folder = ctx.H.sandbox(ctx.server, ctx.shared)
	local function try(name)
		local ok, value = pcall(function()
			return require(folder[name])
		end)
		return ok and value or nil, ok and nil or tostring(value)
	end
	local Income, incomeError = try("Income")
	local Strength, strengthError = try("Strength")
	local BigCash = try("BigCash")
	local Cash, cashError = try("Cash")

	local function call(fn, ...)
		local ok, value = pcall(fn, ...)
		if ok then
			return value
		end
		return "error: " .. tostring(value)
	end
	local function fails(fn, ...)
		return not pcall(fn, ...)
	end
	local function count(t)
		local n = 0
		for _ in pairs(t) do
			n += 1
		end
		return n
	end

	T.case("P0 the modules load (Income, Strength, BigCash, Cash)", function()
		T.ok(Income ~= nil, "Income loads", incomeError)
		T.ok(Strength ~= nil, "Strength loads", strengthError)
		T.ok(BigCash ~= nil, "BigCash loads")
		T.ok(Cash ~= nil, "Cash loads", cashError)
	end)
	if not (Income and Strength and BigCash and Cash) then
		folder:Destroy()
		return
	end

	-- (phase 17) the Legacy view: the real Income, asked for a copy at its species' historical rarity
	local RealIncome = Income
	local Pools = Cash.Pools
	local function legacy(id)
		return type(Pools) == "table" and Pools.legacyTier[id] or nil
	end
	do
		local base = {}
		if type(Pools) == "table" then
			for id in pairs(Pools.byId) do
				if Pools.legacyTier[id] then -- (phase 20) the 36 species of Expansion 01 have no historical rarity
					base[id] = Pools.baseFor(id, Pools.legacyTier[id])
				end
			end
		end
		Income = setmetatable({
			base = base,
			rate = function(id, size, mutation, stage, pct, meters)
				return RealIncome.rate(id, size, mutation, stage, pct, meters, legacy(id))
			end,
			distribution = function(id, stage, size, mutation, double, meters)
				return RealIncome.distribution(id, stage, size, mutation, double, meters, legacy(id))
			end,
		}, { __index = RealIncome })
	end

	T.case("P1 (phase 17) the 72 HISTORICAL base rates (DepthPools.baseFor at each species' legacy rarity) = Economy.json / Fish-Rates.csv; best copy = 4x; none below the old rate; a rate without a rarity is refused", function()
		T.ok(type(Pools) == "table", "Cash.Pools (the kit's DepthPools) is there")
		T.eq(RealIncome.base, nil, "Income.base is gone (a species has no rate of its own)")
		T.ok(fails(RealIncome.rate, "goldfish", "Standard", "Natural", 0, 100, 0), "Income.rate without a rarity is refused")
		T.ok(fails(RealIncome.rate, "goldfish", "Standard", "Natural", 0, 100, 0, "Mythic"), "Income.rate with an unknown rarity is refused")
		local names = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
		for i, f in ipairs(R.fish) do
			T.eq(legacy(f[1]), names[(i - 1) % 6 + 1], "the historical rarity of " .. f[1] .. " is its old place in the biome")
		end
		T.eq(count(Income.base), 72, "72 historical base rates")
		local old = nil
		if ctx.backup then
			local shared = ctx.backup:FindFirstChild("ReplicatedStorage_Ocean")
			local ok, source = pcall(function()
				local f = Instance.new("Folder")
				shared.BigCash:Clone().Parent = f
				shared.Income:Clone().Parent = f
				return require(f.Income)
			end)
			old = ok and source or nil
		end
		T.ok(old ~= nil, "the pre-economy Income of PreEconomyBackup loads (for 'no lower than old')")
		for _, f in ipairs(R.fish) do
			T.eq(Income.base[f[1]], f[4], "Income.base." .. f[1])
			T.eq(Cash.kitId[f[2]], f[1], "Cash.kitId[" .. f[2] .. "]")
			T.eq(call(Income.rate, f[1], "Standard", "Natural", 0, 400, nil), BigCash.mulSmall(f[4], 4), "best same-look copy of " .. f[1] .. " = 4 x base")
			if old and old.base[f[1]] and type(Income.base[f[1]]) == "string" then
				T.ok(BigCash.compare(Income.base[f[1]], old.base[f[1]]) >= 0, f[1] .. ": the new base is not below the old one")
			end
		end
		for _, row in ipairs(M.bestCopy) do
			T.eq(Income.base[row[1]], row[2], "Balance.md base of " .. row[1])
			T.eq(call(Income.rate, row[1], "Standard", "Natural", 0, 400, nil), row[3], "Balance.md best identical copy of " .. row[1])
		end
	end)

	T.case("P2 Income.bait (12 pack prices), Income.cosmicCost / cosmicReach, Income.reach = Economy.json / Bait.csv / Cosmic.csv", function()
		T.eq(count(Income.bait), 12, "12 entries in Income.bait")
		for _, b in ipairs(X.bait) do
			T.eq(Income.bait[b[1]], b[5], "Income.bait." .. b[1])
		end
		T.eq(#Income.cosmicCost, 3, "3 Cosmic costs")
		for i, c in ipairs(X.cosmic) do
			T.eq(Income.cosmicCost[i], c[2], "Income.cosmicCost[" .. i .. "]")
			T.eq(Income.cosmicReach[i], c[1], "Income.cosmicReach[" .. i .. "]")
			T.eq(Strength.cosmic[i], c[1], "Strength.cosmic[" .. i .. "]")
		end
		for i, d in ipairs(X.zoneDepth) do
			T.eq(Income.reach[i], d, "Income.reach[" .. i .. "]")
			T.eq(Strength.depths[i], d, "Strength.depths[" .. i .. "]")
		end
		T.eq(#Income.reach, 12, "12 biomes")
	end)

	T.case("P3 Income.yields 30/18/12/12/10/8/5/3/2 %, sizes, mutations; all 10000 yield tickets; ticket bounds", function()
		T.eq(#Income.yields, #X.yields, "9 yields")
		for i, y in ipairs(X.yields) do
			local row = Income.yields[i] or {}
			T.eq(row.pct, y[1], "yields[" .. i .. "].pct")
			T.eq(row.weight, y[2], "yields[" .. i .. "].weight")
		end
		for i, s in ipairs(X.sizes) do
			local row = Income.sizes[i] or {}
			T.eq(row.name, s[1], "sizes[" .. i .. "].name")
			T.eq(row.weight, s[2], "sizes[" .. i .. "].weight")
		end
		for i, s in ipairs(X.mutations) do
			local row = Income.mutations[i] or {}
			T.eq(row.name, s[1], "mutations[" .. i .. "].name")
			T.eq(row.weight, s[2], "mutations[" .. i .. "].weight")
		end
		local ticket = 0
		for _, y in ipairs(X.yields) do
			local bad = 0
			for _ = 1, y[2] do
				ticket += 1
				if call(Income.rollYield, ticket) ~= y[1] then
					bad += 1
				end
			end
			T.eq(bad, 0, "tickets up to " .. ticket .. " give " .. y[1] .. " % (" .. y[2] .. " tickets)")
		end
		T.eq(ticket, 10000, "10000 tickets")
		T.eq(call(Income.rollYield, 1), 100, "ticket 1 = 100 %")
		T.eq(call(Income.rollYield, 10000), 400, "ticket 10000 = 400 %")
		for _, bad in ipairs({ 0, 10001, 1.5, -1, "1" }) do
			T.ok(fails(Income.rollYield, bad), "ticket " .. tostring(bad) .. " is refused")
		end
		T.ok(fails(Income.rollYield, nil), "a missing ticket is refused")
	end)

	T.case("R1 (phase 17: at the historical rarity) Income.rate = Python for 72 species x 4 sizes x 4 mutations x 9 yields x Cosmic rank 0..3 (41472 values, catchMeters nil)", function()
		for fi, f in ipairs(R.fish) do
			local kit, zone = f[1], f[3]
			local base = K.row(f[5])
			for stage = 0, 3 do
				local want = base
				if stage > 0 and zone == 12 then
					want = K.row(R.cosmic[stage][kit])
				end
				local i = 0
				for _, size in ipairs(R.sizes) do
					for _, mutation in ipairs(R.mutations) do
						for _, pct in ipairs(R.yields) do
							i += 1
							local ok, got = pcall(Income.rate, kit, size, mutation, stage, pct, nil)
							if ok and got == want[i] then
								T.pass()
							else
								T.eq(ok and got or ("error: " .. tostring(got)), want[i], string.format("Income.rate(%q, %q, %q, %d, %d, nil)", kit, size, mutation, stage, pct))
							end
						end
					end
				end
			end
			if fi % 6 == 0 then
				task.wait()
			end
		end
	end)

	T.case("R2 (phase 17: no rarity given = the historical one) Cash.rate (the adapter, catalog ids) = Python: 72 x 4 x 4 x 9 at rank 0, Cosmic ranks, missing yield = 100 %", function()
		for fi, f in ipairs(R.fish) do
			local kit, ours, zone = f[1], f[2], f[3]
			local want = K.row(f[5])
			local i = 0
			for _, size in ipairs(R.sizes) do
				for _, mutation in ipairs(R.mutations) do
					for _, pct in ipairs(R.yields) do
						i += 1
						local ok, got = pcall(Cash.rate, ours, size, mutation, 0, pct, nil)
						if ok and got == want[i] then
							T.pass()
						else
							T.eq(ok and got or ("error: " .. tostring(got)), want[i], string.format("Cash.rate(%q, %q, %q, 0, %d, nil)", ours, size, mutation, pct))
						end
					end
					-- a record without a yield (an old save) earns the neutral 100 %
					T.eq(call(Cash.rate, ours, size, mutation, 0, nil, nil), want[i - 8], string.format("Cash.rate(%q, %q, %q, 0, nil, nil) = the 100 %% value", ours, size, mutation))
					T.eq(call(Income.rate, kit, size, mutation, 0, nil, nil), want[i - 8], string.format("Income.rate(%q, %q, %q, 0, nil, nil) = the 100 %% value", kit, size, mutation))
				end
			end
			if zone == 12 then
				for stage = 1, 3 do
					local row = K.row(R.cosmic[stage][kit])
					T.eq(call(Cash.rate, ours, "Colossal", "Celestial", stage, 400, nil), row[144], "Cash.rate " .. ours .. " Colossal Celestial 400 % at rank " .. stage)
					T.eq(call(Cash.rate, ours, "Standard", "Natural", stage, 115, 500000), row[2], "Cash.rate " .. ours .. " Standard Natural 115 % at rank " .. stage .. ", caught at 500000 m")
				end
			end
			if fi % 12 == 0 then
				task.wait()
			end
		end
	end)

	T.case("R3 the Void: x2 per 50,000 m from 100,000 m (128x at 450,000..499,999): 8 bands x 6 species x 144 variants at both ends = Python; Void.csv", function()
		for band = 0, 7 do
			local lo = 100000 + 50000 * band
			local hi = lo + 49999
			for _, f in ipairs(R.fish) do
				if f[3] == 11 then
					local kit = f[1]
					local want = K.row(R.void[band][kit])
					T.eq(call(Income.depthMultiplier, kit, lo), 2 ^ band, "depthMultiplier(" .. kit .. ", " .. lo .. ")")
					T.eq(call(Income.depthMultiplier, kit, hi), 2 ^ band, "depthMultiplier(" .. kit .. ", " .. hi .. ")")
					local i = 0
					for _, size in ipairs(R.sizes) do
						for _, mutation in ipairs(R.mutations) do
							for _, pct in ipairs(R.yields) do
								i += 1
								for _, meters in ipairs({ lo, hi }) do
									local ok, got = pcall(Income.rate, kit, size, mutation, 0, pct, meters)
									if ok and got == want[i] then
										T.pass()
									else
										T.eq(ok and got or ("error: " .. tostring(got)), want[i], string.format("Income.rate(%q, %q, %q, 0, %d, %d)", kit, size, mutation, pct, meters))
									end
								end
							end
						end
					end
					-- the paid Cosmic rank never touches a Void creature; the adapter agrees
					T.eq(call(Income.rate, kit, "Giant", "Prismatic", 3, 250, lo + 12345), want[(2 * 4 + 2) * 9 + 7], "rank 3 leaves " .. kit .. " alone in band " .. band)
					T.eq(call(Cash.rate, f[2], "Large", "Gilded", 0, 175, hi), want[(1 * 4 + 1) * 9 + 5], "Cash.rate " .. f[2] .. " Large Gilded 175 % at " .. hi .. " m")
				end
			end
			local row = X.void[band + 1]
			T.eq(row[1], lo, "Void.csv band " .. band .. " from")
			T.eq(call(Income.rate, "ink_minnow", "Standard", "Natural", 0, 100, row[1]), row[4], "Void.csv Duskwing Imp at " .. row[1] .. " m")
			T.eq(call(Income.rate, "event_horizon", "Standard", "Natural", 0, 100, row[2]), row[5], "Void.csv Singularity Wyrm at " .. row[2] .. " m")
			task.wait()
		end
		-- the named boundaries
		T.eq(call(Income.depthMultiplier, "ink_minnow", 149999), 1, "149,999 m: x1")
		T.eq(call(Income.depthMultiplier, "ink_minnow", 150000), 2, "150,000 m: x2")
		T.eq(call(Income.depthMultiplier, "ink_minnow", 499999), 128, "499,999 m: x128")
		T.ok(fails(Income.depthMultiplier, "ink_minnow", 500000), "500,000 m is not a Void landing (refused for a Void creature)")
		T.ok(fails(Income.depthMultiplier, "ink_minnow", 99999), "99,999 m is not a Void landing")
		T.eq(call(Income.depthMultiplier, "comet_goldfish", 500000), 1, "500,000 m starts the Cosmic pool at x1")
		T.eq(call(Income.depthMultiplier, "comet_goldfish", 3200000), 1, "no depth factor in the Cosmic Ocean")
		T.ok(fails(Income.depthMultiplier, "comet_goldfish", 499999), "499,999 m is not a Cosmic landing")
		T.eq(call(Income.depthMultiplier, "ink_minnow", nil), 1, "an unknown old landing (nil) is neutral")
		T.eq(call(Income.rate, "ink_minnow", "Standard", "Natural", 0, 100, 150000), "6000000000000000000000000000000", "Duskwing Imp at 150,000 m: $6No")
		T.eq(call(Income.rate, "ink_minnow", "Standard", "Natural", 0, 100, 149999), "3000000000000000000000000000000", "Duskwing Imp at 149,999 m: $3No")
		T.eq(call(Income.rate, "event_horizon", "Standard", "Natural", 0, 100, 499999), "86400000000000000000000000000000000", "Singularity Wyrm at 499,999 m: $86.4Dc")
		T.eq(call(Income.rate, "comet_goldfish", "Standard", "Natural", 0, 100, 500000), "500000000000000000000000000000000000", "Starwish Bunnyfin at 500,000 m: its own base")
	end)

	T.case("R4 depth is neutral outside the Void; landings outside the species' biome, bad yields, ranks, ids and variants are refused", function()
		for _, f in ipairs(R.fish) do
			local kit, zone = f[1], f[3]
			if zone ~= 11 then
				local first = X.zoneDepth[zone]
				local last = X.zoneDepth[zone + 1] and (X.zoneDepth[zone + 1] - 1) or 3200000
				local want = K.row(f[5])
				T.eq(call(Income.rate, kit, "Standard", "Natural", 0, 100, first), want[1], kit .. " at its first metre " .. first)
				T.eq(call(Income.rate, kit, "Colossal", "Celestial", 0, 400, last), want[144], kit .. " at its last metre " .. last)
				if zone > 1 then
					T.ok(fails(Income.rate, kit, "Standard", "Natural", 0, 100, first - 1), kit .. ": a landing one metre above its biome is refused")
				end
				if X.zoneDepth[zone + 1] then
					T.ok(fails(Income.rate, kit, "Standard", "Natural", 0, 100, last + 1), kit .. ": a landing one metre below its biome is refused")
				end
			end
		end
		for _, pct in ipairs({ 0, 99, 101, 120, 350, 401, 1000, 100.5, "100", true }) do
			T.ok(fails(Income.rate, "goldfish", "Standard", "Natural", 0, pct, nil), "yieldPct " .. tostring(pct) .. " is refused")
		end
		for _, stage in ipairs({ -1, 4, 1.5, "1" }) do
			T.ok(fails(Income.rate, "the_last_whale", "Standard", "Natural", stage, 100, nil), "Cosmic rank " .. tostring(stage) .. " is refused")
		end
		T.ok(fails(Income.rate, "goldfish", "Standard", "Natural", 0, 100, 0.5), "a fractional landing is refused")
		T.ok(fails(Income.rate, "goldfish", "Standard", "Natural", 0, 100, -1), "a negative landing is refused")
		T.ok(fails(Income.rate, "goldfish", "Standard", "Natural", 0, 100, "0"), "a landing that is not a number is refused")
		T.ok(fails(Income.rate, "no_such_fish", "Standard", "Natural", 0, 100, nil), "an unknown id is refused")
		T.ok(fails(Income.rate, "goldfish", "Huge", "Natural", 0, 100, nil), "an unknown size is refused")
		T.ok(fails(Income.rate, "goldfish", "Standard", "Shiny", 0, 100, nil), "an unknown mutation is refused")
		-- one rounding, halves up
		local koi = { [100] = "1", [115] = "1", [130] = "1", [150] = "2", [175] = "2", [200] = "2", [250] = "3", [300] = "3", [400] = "4" }
		for pct, want in pairs(koi) do
			T.eq(call(Income.rate, "goldfish", "Standard", "Natural", 0, pct, 0), want, "Standard Natural Koi at " .. pct .. " %")
		end
		T.eq(call(Income.rate, "goldfish", "Large", "Natural", 0, 100, nil), "2", "Large Koi: 1.5 rounds up to 2")
		T.eq(call(Income.rate, "goldfish", "Giant", "Natural", 0, 100, nil), "3", "Giant Koi: 2.5 rounds up to 3")
		T.eq(call(Income.rate, "goldfish", "Large", "Natural", 0, 115, nil), "2", "Large Koi at 115 %: 1.725 -> 2 (one rounding)")
		T.eq(call(Income.rate, "goldfish", "Giant", "Natural", 0, 130, nil), "3", "Giant Koi at 130 %: 3.25 -> 3 (not 3 x 1.3 rounded twice)")
		T.eq(call(Income.rate, "goldfish", "Large", "Natural", 0, 175, nil), "3", "Large Koi at 175 %: 2.625 -> 3")
		T.eq(call(Income.rate, "clownfish", "Large", "Natural", 0, 115, nil), "3", "Large Clownfox at 115 %: 3.45 -> 3")
		T.eq(type(call(Income.rate, "goldfish", "Standard", "Natural", 0, 100, nil)), "string", "a rate is a digit string")
	end)

	T.case("P4 same-look odds (Same-Look-Odds.csv, 640 rows): 60 / 30 / 8 / 2 for a $1 Koi; every species at its biome's first metre", function()
		T.eq(X.sameLookRows, 640, "640 rows in the CSV")
		for fi, f in ipairs(R.fish) do
			local kit, zone = f[1], f[3]
			local want = {}
			for _, token in ipairs(string.split(X.sameLook[kit], " ")) do
				local amount, weight = string.match(token, "^(%w+):(%d+)$")
				table.insert(want, { K.expand(amount), tonumber(weight) })
			end
			-- (a) the 10000 yield tickets through rollYield and rate
			local byAmount, order = {}, {}
			for _, y in ipairs(X.yields) do
				local amount = call(Income.rate, kit, "Standard", "Natural", 0, y[1], X.zoneDepth[zone])
				if byAmount[amount] == nil then
					byAmount[amount] = 0
					table.insert(order, amount)
				end
				byAmount[amount] += y[2]
			end
			T.eq(#order, #want, kit .. ": number of distinct same-look rates")
			for _, row in ipairs(want) do
				T.eq(byAmount[row[1]], row[2], kit .. ": tickets paying " .. row[1])
			end
			-- (b) Income.distribution, the disclosure helper
			if type(Income.distribution) == "function" then
				local ok, dist = pcall(Income.distribution, kit, 0, "Standard", "Natural", false, X.zoneDepth[zone])
				if T.ok(ok and type(dist) == "table", kit .. ": Income.distribution answers", tostring(dist)) then
					T.eq(dist.total, 10000, kit .. ": distribution.total")
					T.eq(#dist.amounts, #want, kit .. ": distribution.amounts rows")
					for i, row in ipairs(want) do
						local got = dist.amounts[i] or {}
						T.eq(got.amount, row[1], kit .. ": distribution amount " .. i)
						T.eq(got.weight, row[2], kit .. ": distribution weight " .. i)
					end
				end
			else
				T.fail(kit .. ": Income.distribution is missing")
			end
			if fi % 12 == 0 then
				task.wait()
			end
		end
		-- the full 144-outcome table of one species sums to 10^12 and doubles with double cash
		if type(Income.distribution) == "function" then
			local ok, all = pcall(Income.distribution, "goldfish", 0, nil, nil, true, 0)
			if T.ok(ok, "distribution(goldfish, 0, nil, nil, true, 0)", tostring(all)) then
				T.eq(all.total, 1e12, "total 10^12")
				T.eq(#all.details, 144, "144 detailed outcomes")
				local sum = 0
				for _, row in ipairs(all.amounts) do
					sum += row.weight
				end
				T.eq(sum, 1e12, "the merged weights sum to the total")
				T.eq(all.amounts[1].amount, "2", "double cash: the smallest Koi pays $2")
				T.eq(all.amounts[1].weight, 8500 * 9600 * 6000, "its weight")
				T.eq(all.amounts[#all.amounts].amount, "400", "the largest: Colossal Celestial 400 % = $200, doubled")
				T.eq(all.amounts[#all.amounts].weight, 10 * 10 * 200, "its weight")
			end
		end
	end)

	T.case("P5 Income.disclosure (stage, zone, targetMeters): sizes, mutations, yields, 8 Void bands, Cosmic multiplier", function()
		if not T.ok(type(Income.disclosure) == "function", "Income.disclosure exists") then
			return
		end
		for stage, boost in pairs({ [0] = 1, 10, 100, 1000 }) do
			local d = Income.disclosure(stage, 11, nil)
			T.eq(d.cosmicMultiplier, boost, "cosmicMultiplier at rank " .. stage)
			T.eq(d.totalPerRoll, 10000, "totalPerRoll")
			T.eq(#d.voidBands, 8, "8 Void bands")
			for i, band in ipairs(d.voidBands) do
				local row = X.void[i]
				T.ok(band.minMeters == row[1] and band.maxMeters == row[2] and band.multiplier == row[3], "band " .. i .. " = Void.csv", K.show(band.minMeters) .. ".." .. K.show(band.maxMeters) .. " x" .. K.show(band.multiplier))
			end
			T.eq(#d.yields, 9, "9 yields")
			T.eq(#d.sizes, 4, "4 sizes")
			T.eq(#d.mutations, 4, "4 mutations")
			for i, y in ipairs(X.yields) do
				T.ok(d.yields[i].pct == y[1] and d.yields[i].weight == y[2], "disclosed yield " .. i)
			end
		end
		T.eq(Income.disclosure(0, 11, 150000).depthFactor, 2, "depthFactor at 150,000 m")
		T.eq(Income.disclosure(0, 11, 499999).depthFactor, 128, "depthFactor at 499,999 m")
		T.eq(Income.disclosure(0, 12, 500000).depthFactor, 1, "depthFactor at 500,000 m (Cosmic)")
		T.eq(Income.disclosure(0, 1, 0).depthFactor, 1, "depthFactor in the Shallows")
		T.eq(#Income.disclosure(0, 1, 0).voidBands, 0, "no bands outside the Void")
	end)

	T.case("P6 (phase 17) Income.stampNew / migrate / tickets on the v2 record: one roll, never a second; the rarity is saved with the copy; old copies get 100 % and their historical rarity without a roll; bad records are refused", function()
		local rec = { uid = "7", id = "goldfish", tier = "Secret", size = "Standard", mutation = "Natural", catchMeters = 0 }
		T.eq(call(function()
			return RealIncome.stampNew(rec, 10000).yieldPct
		end), 400, "stampNew with ticket 10000 = 400 %")
		T.ok(rec.depthVersion == 2 and rec.stage == 1 and rec.tier == "Secret", "the stamped copy: depthVersion 2, its biome, its own rarity")
		T.eq(call(function()
			return RealIncome.stampNew(rec, 1).yieldPct
		end), 400, "a second stampNew keeps the saved yield")
		T.eq(call(RealIncome.recordRate, rec, 0), "500", "a Secret Sunstar Koi at 400 %: $125 x 4 (the copy's rarity, not the species')")
		local old = { uid = "8", id = "ink_minnow", size = "Giant", mutation = "Gilded" }
		T.eq(call(function()
			return RealIncome.migrate(old).yieldPct
		end), 100, "migrate: a missing yield becomes 100")
		T.eq(old.catchMeters, nil, "migrate: the unknown landing stays nil")
		T.eq(old.tier, "Common", "migrate: an old copy gets the species' historical rarity as its label")
		T.eq(old.depthVersion, nil, "migrate: an old copy does not become a v2 copy")
		T.eq(call(RealIncome.recordRate, old, 0), call(Income.rate, "ink_minnow", "Giant", "Gilded", 0, 100, nil), "migrate: it earns what it earned")
		local before = call(RealIncome.recordRate, old, 0)
		RealIncome.migrate(old)
		T.ok(old.tier == "Common" and old.yieldPct == 100 and call(RealIncome.recordRate, old, 0) == before, "migrate twice: nothing changes")
		local kept = { uid = "9", id = "goldfish", size = "Standard", mutation = "Natural", yieldPct = 250, catchMeters = 12 }
		T.eq(call(function()
			return RealIncome.migrate(kept).yieldPct
		end), 250, "migrate keeps a saved yield")
		T.eq(kept.catchMeters, 12, "migrate keeps a saved landing")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", yieldPct = 123 }), "migrate refuses a yield that is not on the table")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Tiny", mutation = "Natural" }), "migrate refuses an unknown size")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "nope", size = "Standard", mutation = "Natural" }), "migrate refuses an unknown id")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", catchMeters = 50 }), "migrate refuses a landing outside the species' biome")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", depthVersion = 2, stage = 1, tier = "Mythic", yieldPct = 100, catchMeters = 0 }), "a v2 copy with an unknown rarity is refused")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", depthVersion = 2, stage = 1, yieldPct = 100, catchMeters = 0 }), "a v2 copy without a rarity is refused")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", depthVersion = 2, stage = 2, tier = "Common", yieldPct = 100, catchMeters = 0 }), "a v2 copy with the wrong biome is refused")
		T.ok(fails(RealIncome.migrate, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", depthVersion = 3, stage = 1, tier = "Common", yieldPct = 100, catchMeters = 0 }), "an unknown record version is refused")
		T.ok(fails(RealIncome.stampNew, { uid = "", id = "goldfish", tier = "Common", size = "Standard", mutation = "Natural", catchMeters = 0 }, 1), "stampNew refuses an empty uid")
		T.ok(fails(RealIncome.stampNew, { uid = "1", id = "goldfish", tier = "Common", size = "Standard", mutation = "Natural", catchMeters = 0 }, 0), "stampNew refuses ticket 0")
		T.ok(fails(RealIncome.stampNew, { uid = "1", id = "goldfish", tier = "Common", size = "Standard", mutation = "Natural", catchMeters = 0 }, nil), "stampNew refuses a missing ticket")
		T.ok(fails(RealIncome.stampNew, { uid = "1", id = "goldfish", size = "Standard", mutation = "Natural", catchMeters = 0 }, 1), "stampNew refuses a catch without a rarity")
		T.ok(fails(RealIncome.stampNew, { uid = "1", id = "goldfish", tier = "Common", size = "Standard", mutation = "Natural" }, 1), "stampNew refuses a catch without a landing")
		T.ok(fails(RealIncome.stampNew, { uid = "1", id = "goldfish", tier = "Common", size = "Standard", mutation = "Natural", catchMeters = 50 }, 1), "stampNew refuses a landing outside the species' biome")
		if type(RealIncome.tickets) == "function" then
			local draws = {}
			local t = RealIncome.tickets({ NextInteger = function(_, lo, hi)
				table.insert(draws, lo .. ".." .. hi)
				return hi
			end })
			T.eq(t.yieldTicket, 10000, "Income.tickets draws the yield ticket 1..10000")
			T.eq(table.concat(draws, " "), "1..10000 1..10000 1..10000", "three draws: size, mutation, earnings roll")
		end
	end)

	T.case("P7 Cash.settle / Income.settle: exact earnings in thousandths (Python), no rounding up", function()
		for i, c in ipairs(M.settle) do
			local ok, wallet, fraction = pcall(Cash.settle, c[1], c[2], c[3], c[4])
			T.ok(ok, "settle case " .. i .. " runs", tostring(wallet))
			if ok then
				T.eq(wallet, c[5], "settle case " .. i .. ": wallet (" .. c[2] .. "/s for " .. c[3] .. " ms)")
				T.eq(fraction, c[6], "settle case " .. i .. ": thousandths carried")
			end
		end
	end)

	T.case("P8 Cash.total: the sum of the copies' own rates, x2 once with double cash; 8 and 11 slots", function()
		local function koi(uid, pct, extra)
			local fish = { id = "01-Sunstar-Koi", size = "Standard", mutation = "Natural", yieldPct = pct, catchMeters = 0, uid = uid }
			for k, v in pairs(extra or {}) do
				fish[k] = v
			end
			return fish
		end
		T.eq(call(Cash.total, { koi(1, 100), koi(2, 400) }, 0, false), "5", "$1 + $4 = $5")
		T.eq(call(Cash.total, { koi(1, 100), koi(2, 400) }, 0, true), "10", "$10 with double cash")
		local eight, eleven = {}, {}
		for i = 1, 11 do
			if i <= 8 then
				table.insert(eight, koi(i, 400))
			end
			table.insert(eleven, koi(i, 250))
		end
		T.eq(call(Cash.total, eight, 0, false), "32", "8 slots of $4")
		T.eq(call(Cash.total, eleven, 0, true), "66", "11 slots of $3, doubled once")
		local void = { id = "66-Singularity-Wyrm", size = "Colossal", mutation = "Celestial", yieldPct = 400, catchMeters = 499999, uid = 3 }
		local want = K.expectRate(R, "66-Singularity-Wyrm", "Colossal", "Celestial", 0, 400, 499999)
		T.eq(call(Cash.total, { void }, 3, false), want, "one top Void copy: its own rate")
		T.eq(call(Cash.total, { void, koi(1, 100) }, 0, true), BigCash.mulSmall(BigCash.add(want, "1"), 2), "sum, then x2 once")
	end)

	T.case("S1 Strength.bars: 15 bars (id, name, price, Strength, XP per kit rep) = Economy.json / Bars.csv; repSeconds 0.6; pace 2/5", function()
		T.eq(#Strength.bars, 15, "15 bars")
		for i, b in ipairs(X.bars) do
			local bar = Strength.bars[i] or {}
			T.eq(bar.id, b[1], "bar " .. i .. " id")
			T.eq(bar.name, b[2], "bar " .. i .. " name")
			T.eq(bar.price, b[3], "bar " .. i .. " price")
			T.eq(bar.strength, b[4], "bar " .. i .. " Strength per kit rep")
			T.eq(bar.xp, b[5], "bar " .. i .. " XP per kit rep")
			for mult = 1, 2 do
				local ok, ds, dx = pcall(Strength.gain, i, mult)
				T.ok(ok and ds == b[4] * mult and dx == b[5] * mult, "Strength.gain(" .. i .. ", " .. mult .. ") = the kit value x the workout multiplier", tostring(ds) .. " / " .. tostring(dx))
			end
		end
		T.eq(Strength.repSeconds, 0.6, "Strength.repSeconds (decision 2: the fast rep stays)")
		T.eq(type(Strength.pace) == "table" and Strength.pace.num or nil, 2, "Strength.pace.num")
		T.eq(type(Strength.pace) == "table" and Strength.pace.den or nil, 5, "Strength.pace.den")
		for _, s in ipairs(M.slamArt) do
			local art = call(Strength.slam, s[2])
			T.ok(type(art) == "table" and art.tier == s[1] and art.slam == s[3], "slam art at Strength " .. s[2] .. " = " .. s[3])
			if s[2] > 0 then
				local below = call(Strength.slam, s[2] - 1)
				T.ok(type(below) == "table" and below.tier == s[1] - 1, "slam art one below " .. s[2])
			end
		end
	end)

	T.case("S2 Strength.needed(L) = 120 + 80 (L - 1) + 4 max(0, L - 7)^2 (Python, L = 1..600 and far out); Uncapped-XP.csv; never below the old curve", function()
		for level, want in ipairs(X.needed) do
			local got = call(Strength.needed, level)
			if got == want then
				T.pass()
			else
				T.eq(got, want, "Strength.needed(" .. level .. ")")
			end
			T.ok(type(got) == "number" and got >= 120 + 80 * (level - 1), "needed(" .. level .. ") is not below the old 120 + 80 (L - 1)")
		end
		for _, row in ipairs(X.neededFar) do
			T.eq(call(Strength.needed, row[1]), row[2], "Strength.needed(" .. row[1] .. ")")
		end
		for _, row in ipairs(M.oldNew) do
			T.eq(call(Strength.needed, row[1]), row[3], "needed(" .. row[1] .. ")")
		end
		local total, level = 0, 1
		for _, row in ipairs(X.uncapped) do
			while level < row[1] do
				total += call(Strength.needed, level)
				level += 1
			end
			T.eq(total, row[2], "Uncapped-XP.csv: minimum total XP of level " .. row[1])
			T.eq(call(Strength.needed, row[1]), row[3], "Uncapped-XP.csv: XP to next at level " .. row[1])
		end
		T.ok(fails(Strength.needed, 0), "level 0 is refused")
		T.ok(fails(Strength.needed, 1.5), "a fractional level is refused")
	end)

	T.case("S3 free depth: reach = 2 x Strength, no cap, no cash; biome boundaries; 250,000 Strength reaches 500,000 m; landings are validated", function()
		T.eq(call(Strength.reach, 250000), 500000, "reach(250000)")
		T.eq(call(Strength.reach, 1600000), 3200000, "reach(1600000): no cap at the last biome")
		T.eq(call(Strength.reach, 0), 0, "reach(0)")
		for i, depth in ipairs(X.zoneDepth) do
			T.eq(call(Strength.biome, depth), i, "biome(" .. depth .. ")")
			if depth > 0 then
				T.eq(call(Strength.biome, depth - 1), i - 1, "biome(" .. (depth - 1) .. ")")
			end
		end
		local land = call(Strength.landing, 250000, 500000)
		T.ok(type(land) == "table" and land.depth == 500000 and land.biome == 12, "landing(250000, 500000) = Cosmic Ocean")
		land = call(Strength.landing, 250000, 499999)
		T.ok(type(land) == "table" and land.depth == 499999 and land.biome == 11, "landing(250000, 499999) = The Void")
		land = call(Strength.landing, 75000, nil)
		T.ok(type(land) == "table" and land.depth == 150000 and land.biome == 11, "landing(75000) = 150,000 m")
		T.ok(fails(Strength.landing, 74999, 150000), "a landing deeper than 2 x Strength is refused")
		T.ok(fails(Strength.landing, 10, 2.5), "a fractional landing is refused")
		T.eq(call(Strength.eligible, 649999), 0, "Cosmic rank eligibility below 650,000 m")
		T.eq(call(Strength.eligible, 650000), 1, "at 650,000 m")
		T.eq(call(Strength.eligible, 1500000), 2, "at 1,500,000 m")
		T.eq(call(Strength.eligible, 3200000), 3, "at 3,200,000 m")
	end)

	T.case("S4 kit Strength.complete (one kit rep): 20 reps = level 2, 80 / 200 XP, 20 Strength; level 7 after 192 starter reps; carries overflow", function()
		if type(Strength.complete) ~= "function" then
			T.note("Strength.complete (the kit's 1.5 s rep) is not exported by this Strength: S4 skipped")
			return
		end
		local s, level, xp = 0, 1, 0
		local ok = true
		for rep = 1, 192 do
			local good, a, b, c = pcall(Strength.complete, s, level, xp, 1, 1)
			if not good then
				ok = false
				T.fail("Strength.complete failed at kit rep " .. rep, tostring(a))
				break
			end
			s, level, xp = a, b, c
			if rep == 20 then
				T.ok(s == 20 and level == 2 and xp == 80, "20 kit reps: 20 Strength, level 2, 80 XP", s .. " / " .. level .. " / " .. xp)
			elseif rep == 25 then
				T.eq(call(Strength.reach, s), 50, "25 kit reps reach 50 m")
			elseif rep == 191 then
				T.eq(level, 6, "191 kit reps: still level 6")
			end
		end
		if ok then
			T.ok(s == 192 and level == 7 and xp == 0, "192 kit reps: level 7 exactly", s .. " / " .. level .. " / " .. xp)
		end
	end)

	T.case("S5 the paced completion function of Strength (fast rep with the carry in fifths) = Python: 15 bars x multiplier 1, 2 x bonus off / on, 25 reps each and 1000 reps", function()
		-- the function is found by its behaviour: (strength, level, xp, barId, multiplier, carryS, carryX, bonus)
		local paced = type(Strength.paced) == "function" and Strength.paced or nil
		local name = paced and "paced" or nil
		if paced == nil then
			for key, value in pairs(Strength) do
				if type(value) == "function" and (string.find(string.lower(key), "pace") or string.find(string.lower(key), "fast") or string.find(string.lower(key), "rep")) then
					name = key
					paced = value
				end
			end
		end
		if not T.ok(paced ~= nil, "Strength exports a paced completion function", "none found (looked for a function whose name contains pace / fast / rep)") then
			return
		end
		ctx.pacedName = name
		-- learn its calling convention from the documented first rep on bar 1: +4 XP, +0 Strength, carry 2 / 0
		local shapes = {
			function(s, level, xp, bar, mult, cs, cx, bonus)
				return paced(s, level, xp, bar, mult, cs, cx, bonus and 2 or 1)
			end,
			function(s, level, xp, bar, mult, cs, cx, bonus)
				return paced(s, level, xp, bar, mult, bonus and 2 or 1, cs, cx)
			end,
			function(s, level, xp, bar, mult, cs, cx, bonus)
				return paced(s, level, xp, cs, cx, bar, mult, bonus and 2 or 1)
			end,
			function(s, level, xp, bar, mult, cs, cx, bonus)
				return paced(s, level, xp, bar, mult, cs, cx, bonus == true)
			end,
			function(s, level, xp, bar, mult, cs, cx, bonus)
				return paced(s, level, xp, bar, mult, bonus == true, cs, cx)
			end,
		}
		local use = nil
		for _, shape in ipairs(shapes) do
			local ok, a, b, c, d, e = pcall(shape, 0, 1, 0, 1, 1, 0, 0, false)
			if ok and type(a) == "number" then
				local okBonus, _, _, c2 = pcall(shape, 0, 1, 0, 1, 1, 0, 0, true)
				if a == 0 and b == 1 and c == 4 and d == 2 and e == 0 and okBonus and c2 == 8 then
					use = shape
					break
				end
			end
		end
		if not T.ok(use ~= nil, "Strength." .. tostring(name) .. ": the first fast rep on bar 1 returns Strength 0, level 1, XP 4, carry 2 / 0 (8 XP with the bonus)", "no known argument order gives that; the function's result order must be (strength, level, xp, carryS, carryX)") then
			return
		end
		for bar = 1, 15 do
			for mult = 1, 2 do
				for bonus = 0, 1 do
					local want = X.paced[bar][mult][bonus]
					local gains = K.pairsOf(want.gains)
					local s, level, xp, cs, cx = 0, 1, 0, 0, 0
					local label = string.format("bar %d x%d bonus %d", bar, mult, bonus)
					local ok = true
					for rep = 1, 1000 do
						local total0 = xp
						for l = 1, level - 1 do
							total0 += X.needed[l] or 0
						end
						local good, a, b, c, d, e = pcall(use, s, level, xp, bar, mult, cs, cx, bonus == 1)
						if not good then
							T.fail(label .. ": rep " .. rep .. " failed", tostring(a))
							ok = false
							break
						end
						if rep <= 25 then
							local total1 = c
							for l = 1, b - 1 do
								total1 += X.needed[l] or 0
							end
							T.ok(a - s == gains[rep][1] and total1 - total0 == gains[rep][2], label .. ": rep " .. rep .. " gives +" .. gains[rep][1] .. " Strength, +" .. gains[rep][2] .. " XP", "+" .. (a - s) .. " / +" .. (total1 - total0))
						end
						s, level, xp, cs, cx = a, b, c, d, e
						if rep == 25 then
							local w = want.s25
							T.ok(s == w[1] and level == w[2] and xp == w[3] and cs == w[4] and cx == w[5], label .. ": state after 25 reps", table.concat({ s, level, xp, cs, cx }, " / ") .. " wanted " .. table.concat(w, " / "))
						end
					end
					if ok then
						local w = want.s1000
						T.ok(s == w[1] and level == w[2] and xp == w[3] and cs == w[4] and cx == w[5], label .. ": state after 1000 reps (= 400 kit reps)", table.concat({ s, level, xp, cs, cx }, " / ") .. " wanted " .. table.concat(w, " / "))
					end
				end
			end
			task.wait()
		end
		-- the level keeps rising past the last bar
		local s, level, xp, cs, cx = 0, 1, 0, 0, 0
		for rep = 1, X.bar15long.reps do
			s, level, xp, cs, cx = use(s, level, xp, 15, 1, cs, cx, false)
			if rep % 4000 == 0 then
				task.wait()
			end
		end
		local w = X.bar15long.state
		T.ok(s == w[1] and level == w[2] and xp == w[3] and cs == w[4] and cx == w[5], "20000 fast reps on Prism Sovereign: level " .. w[2] .. " (no ceiling at 15)", table.concat({ s, level, xp, cs, cx }, " / "))
	end)

	folder:Destroy()
end
