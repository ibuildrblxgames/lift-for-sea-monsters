--!nonstrict
-- Exp20Verify.Pure: the tables and the math of the expansion as pure functions of the candidate's
-- modules (MonsterCatalog, DepthPools, Cash, Income, LuckyOdds, Catalog, Config), with the switch of
-- decision 2 OFF (as shipped), ON (attribute on the sandbox folder) and ON (Config.expansion.enabled),
-- against the Python tables XData / XOdds.
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	local TIERS = D.tiers
	local MODES = { { nil, "shipped (off)" }, { "on", "attribute on" } }

	local function idIs(got, f)
		return got == f[1] or got == f[3]
	end

	T.case("P0 decision 2 / setup: MonsterCatalog is a shared module; Config.expansion = { enabled = false } as shipped; the live ReplicatedStorage.Ocean attribute ExpansionEnabled is not set to true; every module loads with the switch off, on (attribute) and on (Config)", function()
		T.ok(ctx.shared:FindFirstChild("MonsterCatalog") ~= nil and ctx.shared.MonsterCatalog:IsA("ModuleScript"), "MonsterCatalog is a ModuleScript beside DepthPools", ctx.shared:GetFullName())
		local live = game:GetService("ReplicatedStorage").Ocean:GetAttribute("ExpansionEnabled")
		-- (phase 22, SERVER job) the lead switched the expansion ON after his play-test (CONTRACT22: the
		-- attribute ExpansionEnabled = true stays as it is): the live attribute is a boolean or unset
		T.ok(live == nil or type(live) == "boolean", "the live attribute ExpansionEnabled is unset or a boolean (phase 22: the lead switched it on)", K.show(live))
		local load = K.modules(ctx)
		local Config = load("Config")
		T.ok(type(Config.expansion) == "table" and Config.expansion.enabled == false, "Config.expansion.enabled == false as shipped", K.show(Config.expansion and Config.expansion.enabled))
		for _, mode in ipairs({ "off", "on", "config" }) do
			local ok, err = pcall(function()
				local l = K.modules(ctx, mode)
				for _, name in ipairs({ "MonsterCatalog", "DepthPools", "Income", "LuckyOdds", "CatchMath", "Cash", "BigCash", "Catalog", "Config" }) do
					local okm, m = pcall(l, name)
					T.ok(okm and type(m) == "table", name .. " loads (switch " .. mode .. ")", tostring(m))
				end
			end)
			T.ok(ok, "sandbox with switch " .. mode, tostring(err))
		end
	end)

	T.case("P1 decision 1, the ids: Cash.kitId / Cash.catalogId map all 108 (the 72 exactly as before phase 20; 73-Bubblebun .. 108-Astral-Bloom-Titan to the pack's exp1_ ids, in CreatureSizes.csv order); MonsterCatalog = the pack's 36 rows (id, name, stage, W x H x L, family), three per biome, no rarity; no legacy rarity for a new id", function()
		for _, m in ipairs(MODES) do
			local load = K.modules(ctx, m[1])
			local Cash, Pools, Mon = load("Cash"), load("DepthPools"), load("MonsterCatalog")
			local label = "(" .. m[2] .. ") "
			local count = 0
			for _ in pairs(Cash.kitId) do
				count += 1
			end
			T.eq(count, 108, label .. "Cash.kitId has 108 entries")
			for z, zone in ipairs(D.zones) do
				for i, f in ipairs(zone[8]) do
					T.eq(Cash.kitId[f[3]], f[1], label .. "Cash.kitId[" .. f[3] .. "]")
					T.eq(Cash.catalogId[f[1]], f[3], label .. "Cash.catalogId[" .. f[1] .. "]")
					if f[5] then
						T.eq(Pools.legacyTier[f[1]], nil, label .. "no legacy rarity for " .. f[1])
						T.eq(Pools.legacyTier[f[3]], nil, label .. "no legacy rarity for " .. f[3])
						if type(Cash.legacyTier) == "function" then
							local ok, got = pcall(Cash.legacyTier, f[3])
							T.ok(not ok or got == nil, label .. "Cash.legacyTier(" .. f[3] .. ") is nil", K.show(got))
						end
						local ok, got = pcall(Cash.baseFor, f[3])
						T.ok(not ok or got == nil, label .. "Cash.baseFor(" .. f[3] .. ") without a rarity gives no rate (no fake legacy rarity)", K.show(got))
					end
				end
			end
			-- MonsterCatalog
			local rows = Mon.rows or Mon
			T.eq(type(rows) == "table" and #rows or -1, 36, label .. "MonsterCatalog.rows: 36")
			for n, row in ipairs(D.new) do
				local e = (Mon.byId and (Mon.byId[row[2]] or Mon.byId[row[1]])) or nil
				if T.ok(type(e) == "table", label .. "MonsterCatalog.byId[" .. row[2] .. "]") then
					T.ok(idIs(e.id, { row[2], nil, row[1] }), label .. row[3] .. " id", K.show(e.id))
					T.eq(e.name, row[3], label .. row[2] .. " name")
					T.eq(e.stage, row[4], label .. row[2] .. " stage")
					T.eq(e.family, row[5], label .. row[2] .. " family")
					local d = e.dimensionsStuds or {}
					T.ok(d.width == row[6] and d.height == row[7] and d.length == row[8], label .. row[2] .. " W x H x L", K.show(d.width) .. " x " .. K.show(d.height) .. " x " .. K.show(d.length))
					T.ok(e.rarity == nil and e.tier == nil, label .. row[2] .. ": no rarity on the species")
				end
			end
			if type(Mon.byStage) == "table" then
				for stage = 1, 12 do
					local list = Mon.byStage[stage] or {}
					T.eq(#list, 3, label .. "MonsterCatalog.byStage[" .. stage .. "]: three")
					for j = 1, 3 do
						local want = D.zones[stage][8][6 + j]
						T.ok(list[j] and idIs(list[j].id, want), label .. "byStage[" .. stage .. "][" .. j .. "] = " .. want[1], K.show(list[j] and list[j].id))
					end
				end
			else
				T.fail(label .. "MonsterCatalog.byStage is missing")
			end
			task.wait()
		end
		-- the 72 old pairs are exactly the old map
		if ctx.old then
			local oldLoad = K.modules(ctx, nil, true)
			local OldCash = oldLoad("Cash")
			local load = K.modules(ctx)
			local Cash = load("Cash")
			for ours, kit in pairs(OldCash.kitId) do
				T.eq(Cash.kitId[ours], kit, "old pair " .. ours .. " unchanged")
			end
		end
	end)

	T.case("P2 all 648 species x rarity base rates = CombinedPools.json (both switch states: a saved new copy must earn while the switch is off): Cash.baseFor(catalog id, rarity), DepthPools.baseFor(kit id, rarity), Cash.rate(.., Standard, Natural, 0, 100, own biome's first metre, rarity); the pack's ten worked examples", function()
		for _, m in ipairs(MODES) do
			local load = K.modules(ctx, m[1])
			local Pools, Cash = load("DepthPools"), load("Cash")
			local label = "(" .. m[2] .. ") "
			local n = 0
			for z, zone in ipairs(D.zones) do
				for _, f in ipairs(zone[8]) do
					for t, tier in ipairs(TIERS) do
						local want = zone[7][t]
						local ok, got = pcall(Pools.baseFor, f[1], tier)
						if not ok then
							ok, got = pcall(Pools.baseFor, f[3], tier)
						end
						T.eq(ok and got or ("ERROR " .. tostring(got)), want, label .. "DepthPools.baseFor(" .. f[1] .. ", " .. tier .. ")")
						local ok2, got2 = pcall(Cash.baseFor, f[3], tier)
						T.eq(ok2 and got2 or ("ERROR " .. tostring(got2)), want, label .. "Cash.baseFor(" .. f[3] .. ", " .. tier .. ")")
						local ok3, got3 = pcall(Cash.rate, f[3], "Standard", "Natural", 0, 100, zone[2], tier)
						T.eq(ok3 and got3 or ("ERROR " .. tostring(got3)), want, label .. "Cash.rate(" .. f[3] .. ", Standard, Natural, 0, 100, " .. zone[2] .. " m, " .. tier .. ")")
						n += 1
					end
				end
				task.wait()
			end
			T.eq(n, 648, label .. "648 pairs")
			for _, e in ipairs(D.examples) do
				local f = K.fish(D, e[1])
				local ok, got = pcall(Cash.rate, f.ours, e[3], e[4], e[7], e[5], e[6], e[2])
				T.eq(ok and got or ("ERROR " .. tostring(got)), e[8], label .. "pack example " .. f.name .. " " .. e[2] .. " " .. e[3] .. " " .. e[4] .. " " .. e[5] .. "% at " .. e[6] .. " m")
				local Income = Cash.Income
				if Income and type(Income.rate) == "function" then
					local ok4, got4 = pcall(Income.rate, e[1], e[3], e[4], e[7], e[5], e[6], e[2])
					T.eq(ok4 and got4 or ("ERROR " .. tostring(got4)), e[8], label .. "Income.rate (kit id) example " .. f.name .. " " .. e[2])
				end
			end
			T.eq(Cash.short and Cash.short("21875" .. string.rep("0", 35)), "$2.18Dd", label .. "the formatter shows the Secret Orbit Pea as $2.18Dd")
		end
	end)

	T.case("P3 decision 7, a new species earns exactly what an old one of the same biome earns: every new species x 6 rarities x 4 sizes x 4 mutations x 9 yields at its biome's first and last metre, the eight Void bands at both ends, the Cosmic ranks 0..3 = Python AND = the same call for each old species of the biome in turn; refused outside its biome (both switch states)", function()
		for _, m in ipairs(MODES) do
			local load = K.modules(ctx, m[1])
			local Cash = load("Cash")
			local label = "(" .. m[2] .. ") "
			local n, same = 0, 0
			for z, zone in ipairs(D.zones) do
				local landings = {}
				if z == 11 then
					for band = 0, 7 do
						table.insert(landings, { 100000 + 50000 * band, band + 1, 0 })
						table.insert(landings, { 149999 + 50000 * band, band + 1, 3 })
					end
				elseif z == 12 then
					for rank = 0, 3 do
						table.insert(landings, { 500000 + 7 * rank, nil, rank })
					end
				else
					table.insert(landings, { zone[2], nil, 0 })
					table.insert(landings, { D.zones[z + 1][2] - 1, nil, 2 })
				end
				for j = 7, 9 do
					local f = zone[8][j]
					for t, tier in ipairs(TIERS) do
						for li, land in ipairs(landings) do
							local want
							if z == 11 then
								want = K.row(D.void[land[2]][t])
							elseif z == 12 and land[3] > 0 then
								want = K.row(D.cosmic[land[3]][t])
							else
								want = K.row(D.rates[z][t])
							end
							local k = 0
							for _, size in ipairs(D.sizes) do
								for _, mutation in ipairs(D.mutations) do
									for _, pct in ipairs(D.yields) do
										k += 1
										local ok, got = pcall(Cash.rate, f[3], size, mutation, land[3], pct, land[1], tier)
										got = ok and got or ("ERROR " .. tostring(got))
										if got == want[k] then
											T.pass()
										else
											T.fail(string.format("%sCash.rate(%s, %s, %s, rank %d, %d, %d m, %s)", label, f[3], size, mutation, land[3], pct, land[1], tier), "expected " .. K.show(want[k]) .. ", got " .. K.show(got))
										end
										local old = zone[8][(k + t + li) % 6 + 1]
										local ok2, got2 = pcall(Cash.rate, old[3], size, mutation, land[3], pct, land[1], tier)
										if got2 == got and ok2 then
											same += 1
											T.pass()
										else
											T.fail(string.format("%sold/new equality %s vs %s (%s, %s, rank %d, %d, %d m, %s)", label, f[3], old[3], size, mutation, land[3], pct, land[1], tier), K.show(got) .. " vs " .. K.show(got2))
										end
										n += 1
									end
								end
							end
						end
					end
					task.wait()
					-- refused outside its biome (never priced from another pool)
					for other = 1, 12 do
						if other ~= z then
							local ok, got = pcall(Cash.rate, f[3], "Standard", "Natural", 0, 100, D.zones[other][2], "Common")
							T.ok(not ok or got == nil, label .. f[3] .. " landed at " .. D.zones[other][2] .. " m (another biome) is refused", K.show(got))
						end
					end
				end
				task.wait()
			end
			T.note("P3 " .. label .. n .. " new-species rates vs Python, " .. same .. " old/new equalities")
		end
	end)

	T.case("P4 DepthPools with the switch ON (attribute and Config): 12 biomes x nine species (the six old ones in their old order, then the pack's three), byId for 108, floors, first metres; boundary landings at() / minimum(); check(new id) accepts its biome's first and last metre and refuses every other biome", function()
		for _, mode in ipairs({ "on", "config" }) do
			local load = K.modules(ctx, mode)
			local Pools = load("DepthPools")
			local label = "(" .. mode .. ") "
			-- the pool may be a function of the switch: zones / zonesFor / pool(stage)
			local zones = Pools.zones
			T.eq(#zones, 12, label .. "12 zones")
			for z, zone in ipairs(D.zones) do
				local got = zones[z] or {}
				T.eq(got.start, zone[2], label .. "zone " .. z .. " first metre")
				T.eq(got.floor, zone[7][1], label .. "zone " .. z .. " floor")
				for t, tier in ipairs(TIERS) do
					T.eq(type(got.byTier) == "table" and got.byTier[tier] or nil, zone[7][t], label .. "zone " .. z .. " byTier." .. tier)
				end
				local byId = Pools.byId
				for _, f in ipairs(zone[8]) do
					local e = byId[f[1]] or byId[f[3]]
					T.ok(type(e) == "table" and e.stage == z, label .. "DepthPools.byId[" .. f[1] .. "].stage = " .. z, K.show(e and e.stage))
				end
			end
			for _, row in ipairs(D.minimums) do
				local ok, zone = pcall(Pools.at, row[1])
				T.eq(ok and zone or tostring(zone), row[2], label .. "DepthPools.at(" .. row[1] .. ")")
				local ok2, minimum = pcall(Pools.minimum, row[1])
				T.eq(ok2 and minimum or tostring(minimum), K.expand(row[3]), label .. "DepthPools.minimum(" .. row[1] .. ")")
			end
			for z, zone in ipairs(D.zones) do
				local last = z < 12 and D.zones[z + 1][2] - 1 or 3200000
				for j = 7, 9 do
					local f = zone[8][j]
					for _, meters in ipairs({ zone[2], last }) do
						local ok = pcall(Pools.check, f[1], meters)
						if not ok then
							ok = pcall(Pools.check, f[3], meters)
						end
						T.ok(ok, label .. "DepthPools.check(" .. f[1] .. ", " .. meters .. ") accepts its own biome")
					end
					for other = 1, 12 do
						if other ~= z then
							T.ok(not pcall(Pools.check, f[1], D.zones[other][2]) and not pcall(Pools.check, f[3], D.zones[other][2]), label .. "DepthPools.check(" .. f[1] .. ", " .. D.zones[other][2] .. ") refuses another biome")
						end
					end
				end
			end
		end
	end)

	local function poolOf(Odds, stage, row)
		if row[5] == 1 then
			return Odds.Slam(stage, row[1], false, true)
		end
		return Odds.Bait(stage, row[1], row[2], row[3] == 1, row[4] == 1)
	end
	ctx.poolOf = poolOf

	T.case("P5 LuckyOdds with the switch ON at every luck (2 / 5 x 13 bonuses x Perfect x Feast, and 100x) in all 12 biomes: nine species (old six then the three new) of exactly 1/9, the six rarity tickets 66000 : 24000 : 8000L : 1800L : 199L : L unchanged, base rates, 54 variants at (1/9) x rarity; every species and rarity boundary ticket; Config mode once per biome", function()
		local load = K.modules(ctx, "on")
		local Odds = load("LuckyOdds")
		local cload = K.modules(ctx, "config")
		local COdds = cload("LuckyOdds")
		local n = 0
		for r, row in ipairs(O.luck) do
			local label = string.format("luck %d/%d (base %d +%d%s%s%s)", row[6], row[7], row[1], row[2], row[3] == 1 and " Perfect" or "", row[4] == 1 and " Feast" or "", row[5] == 1 and " 100x" or "")
			for stage = 1, 12 do
				local useOdds = (r == 1) and COdds or Odds
				local tag = (r == 1) and " [Config on]" or ""
				local ok, pool = pcall(poolOf, useOdds, stage, row)
				if not T.ok(ok and type(pool) == "table", label .. " zone " .. stage .. tag .. ": a pool", tostring(pool)) then
					break
				end
				local zone = D.zones[stage]
				T.eq(#pool.outcomes, 9, label .. " zone " .. stage .. tag .. ": nine species")
				local w1 = pool.outcomes[1] and pool.outcomes[1].weight
				local sum = 0
				for i, f in ipairs(zone[8]) do
					local o = pool.outcomes[i] or {}
					T.ok(idIs(o.id, f), label .. " zone " .. stage .. tag .. " species " .. i .. " = " .. f[1], K.show(o.id))
					T.ok(type(o.weight) == "number" and o.weight > 0 and o.weight == w1, label .. " zone " .. stage .. " species " .. i .. ": equal weight", K.show(o.weight))
					T.ok(K.near(o.percent, 100 / 9), label .. " zone " .. stage .. " species " .. i .. ": 11.11.. %", K.show(o.percent))
					sum += (o.weight or 0)
				end
				T.eq(pool.total, sum, label .. " zone " .. stage .. ": species total")
				local rarity = pool.rarity
				if T.ok(type(rarity) == "table" and type(rarity.outcomes) == "table" and #rarity.outcomes == 6, label .. " zone " .. stage .. ": six rarities") then
					local scale = rarity.total / row[9]
					local run = 0
					for t, tier in ipairs(TIERS) do
						local o = rarity.outcomes[t]
						T.eq(o.tier, tier, label .. " zone " .. stage .. " rarity " .. t)
						T.eq(o.weight, row[8][t] * scale, label .. " zone " .. stage .. " " .. tier .. " tickets")
						T.ok(K.near(o.percent, 100 * row[8][t] / row[9]), label .. " zone " .. stage .. " " .. tier .. " percent", K.show(o.percent))
						T.eq(o.basePerSecond, zone[7][t], label .. " zone " .. stage .. " " .. tier .. " basePerSecond")
						if (r + stage) % 3 == 0 or r <= 2 then
							for _, ticket in ipairs({ run * scale + 1, (run + row[8][t]) * scale }) do
								local okp, hit = pcall(Odds.Pick, rarity, ticket)
								T.eq(okp and type(hit) == "table" and hit.tier or ("ERROR " .. tostring(hit)), tier, label .. " rarity ticket " .. ticket)
							end
						end
						run += row[8][t]
					end
					if type(Odds.Variants) == "function" and ((r + stage) % 3 == 0 or r <= 2) then
						local v = Odds.Variants(pool)
						T.eq(#v.outcomes, 54, label .. " zone " .. stage .. ": 54 variants")
						T.eq(v.total, pool.total * rarity.total, label .. " zone " .. stage .. ": variants total")
						local k = 0
						for i, f in ipairs(zone[8]) do
							for t, tier in ipairs(TIERS) do
								k += 1
								local o = v.outcomes[k] or {}
								T.ok(idIs(o.id, f) and o.tier == tier and K.near(o.percent, 100 * row[8][t] / row[9] / 9), label .. " zone " .. stage .. " variant " .. f[2] .. " " .. tier, K.show(o.id) .. " " .. K.show(o.percent))
							end
						end
					end
				end
				local per = pool.total / 9
				for i, f in ipairs(zone[8]) do
					for _, ticket in ipairs({ (i - 1) * per + 1, i * per }) do
						local okp, hit = pcall(Odds.Pick, pool, ticket)
						T.ok(okp and type(hit) == "table" and idIs(hit.id, f), label .. " zone " .. stage .. ": species ticket " .. ticket .. " -> " .. f[2], okp and K.show(hit.id) or tostring(hit))
					end
				end
				T.ok(not pcall(Odds.Pick, pool, 0) and not pcall(Odds.Pick, pool, pool.total + 1), label .. " zone " .. stage .. ": tickets outside are refused")
				n += 1
			end
			task.wait()
		end
		T.note("P5: " .. n .. " pools with the switch on")
	end)

	T.case("P6 Cosmic Pearl pinned (decision 7): LuckyOdds.Pearl() with the switch off AND on = the pre-phase-20 table (six mini_ rewards of the original Cosmic six, names, rarity labels, 40/27/18/10/4/1 of 100); all 100 tickets pick the same buddy", function()
		local oldPearl = nil
		if ctx.old then
			local oldLoad = K.modules(ctx, nil, true)
			oldPearl = oldLoad("LuckyOdds").Pearl()
		end
		for _, mode in ipairs({ "off", "on", "config" }) do
			local load = K.modules(ctx, mode)
			local Odds = load("LuckyOdds")
			local pearl = Odds.Pearl()
			T.eq(#pearl.outcomes, 6, mode .. ": six Mini Buddies")
			T.eq(pearl.total, 100, mode .. ": 100 tickets")
			for i, weight in ipairs(D.pearl) do
				local o = pearl.outcomes[i] or {}
				T.eq(o.weight, weight, mode .. ": buddy " .. i .. " weight")
				T.eq(o.id, "mini_" .. D.pearlIds[i], mode .. ": buddy " .. i .. " id")
				T.eq(o.name, D.zones[12][8][i][2], mode .. ": buddy " .. i .. " name")
			end
			if oldPearl then
				local diffs = {}
				K.deepEqual(oldPearl, pearl, "Pearl()", diffs)
				T.ok(#diffs == 0, mode .. ": Pearl() is exactly the pre-phase-20 table", table.concat(diffs, "; "))
				local same = true
				for ticket = 1, 100 do
					same = same and Odds.Pick(pearl, ticket).id == Odds.Pick(oldPearl, ticket).id
				end
				T.ok(same, mode .. ": all 100 Pearl tickets pick the same buddy")
			end
		end
	end)

	T.case("P7 Catalog display rows (decision 1 / SERVER brief): Catalog.creatures rows 1..72 exactly as before phase 20; a row (Catalog.creatures or Catalog.expansion) for each of the 36 with its catalog id, name, stage, kit id and model name and NO tier column; Config.species knows the 108 ids (persistence validation)", function()
		local load = K.modules(ctx)
		local Catalog, Config = load("Catalog"), load("Config")
		local rows = Catalog.creatures
		local all = table.clone(rows)
		for _, row in ipairs(type(Catalog.expansion) == "table" and Catalog.expansion or {}) do
			table.insert(all, row)
		end
		T.eq(#all, 108, "Catalog.creatures (+ Catalog.expansion) hold 108 rows")
		if ctx.old then
			local oldLoad = K.modules(ctx, nil, true)
			local OldCatalog = oldLoad("Catalog")
			for i, old in ipairs(OldCatalog.creatures) do
				local diffs = {}
				K.deepEqual(old, rows[i], "creatures[" .. i .. "]", diffs)
				T.ok(#diffs == 0, "row " .. i .. " (" .. tostring(old.id) .. ") unchanged", table.concat(diffs, "; "))
			end
		end
		local byId = {}
		for _, row in ipairs(all) do
			T.ok(byId[row.id or ""] == nil, "one display row per id: " .. tostring(row.id))
			byId[row.id or ""] = row
		end
		for n, want in ipairs(D.new) do
			local row = byId[want[1]]
			if T.ok(type(row) == "table", "Catalog row for " .. want[1]) then
				T.eq(row.name, want[3], want[1] .. " name")
				T.eq(row.number, 72 + n, want[1] .. " number")
				T.eq(row.tier, nil, want[1] .. ": no tier column")
				local hasStage, hasKit, hasModel = false, false, false
				for k, v in pairs(row) do
					if v == want[4] and (string.find(string.lower(tostring(k)), "stage") or string.find(string.lower(tostring(k)), "zone")) then
						hasStage = true
					end
					if v == want[2] then
						hasKit = true
					end
					if v == want[1] and k ~= "id" then
						hasModel = true
					end
				end
				T.ok(hasStage, want[1] .. ": a stage / zone field = " .. want[4])
				T.ok(hasKit, want[1] .. ": a kit id field = " .. want[2])
				T.ok(hasModel or row.model ~= nil or row.modelName ~= nil, want[1] .. ": a model name field", K.show(row.model or row.modelName))
				if row.model ~= nil or row.modelName ~= nil then
					T.eq(row.model or row.modelName, want[1], want[1] .. ": the model name is the catalog id (the folder of the 72)")
				end
			end
			local spec = Config.species and Config.species[want[1]]
			T.ok(spec ~= nil, "Config.species[" .. want[1] .. "] exists (validation / preview)", K.show(spec))
		end
	end)
end
