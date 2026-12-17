--!nonstrict
-- QA-BC Phase 28 (Beyond Cosmic) test tool. Edit mode only, NOT part of the game, never required by it.
-- (A) module matrices against the LIVE merged modules, cloned into a ZHarness sandbox
-- (H.sandbox(SSS.Ocean, RS.Ocean): fresh requires, nothing created in the place).
--
-- local M = require(game.ServerStorage.Phase28QA.Matrix:Clone())
-- local report = M.run({ only = nil | "A3" })  -> { lines = { "PASS A1 ... (n checks)" | "FAIL ..." }, passed, failed, checks }
local SS = game:GetService("ServerStorage")
local HttpService = game:GetService("HttpService")

local M = {}

local TIERS = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local TIER_MULT = { 1, 3, 8, 24, 64, 250 }
local SIZES = { "Standard", "Large", "Giant", "Colossal" }
local HALF = { 2, 3, 5, 10 }
local MUTS = { "Natural", "Gilded", "Prismatic", "Celestial" }
local MUT = { 1, 2, 4, 10 }
local YIELDS = { 100, 115, 130, 150, 175, 200, 250, 300, 400 }

local function group(name)
	local g = { name = name, checks = 0, fails = 0, msgs = {} }
	function g.ok(cond, label)
		g.checks += 1
		if not cond then
			g.fails += 1
			if #g.msgs < 12 then
				table.insert(g.msgs, tostring(label))
			end
		end
		return cond
	end
	function g.eq(a, b, label)
		return g.ok(a == b, tostring(label) .. ": got " .. tostring(a) .. ", wanted " .. tostring(b))
	end
	function g.try(label, fn, ...)
		local ok, a, b, c = pcall(fn, ...)
		if not ok then
			g.ok(false, label .. " threw: " .. tostring(a))
			return nil
		end
		return a, b, c
	end
	function g.throws(label, fn, ...)
		local ok = pcall(fn, ...)
		return g.ok(not ok, label .. " should be refused (threw nothing)")
	end
	return g
end

local function dec(n, zeros)
	assert(n % 1 == 0 and n >= 0)
	if n == 0 then
		return "0"
	end
	return string.format("%d", n) .. string.rep("0", zeros)
end
local function canon(s)
	s = tostring(s)
	local t = s:gsub("^0+", "")
	return t == "" and "0" or t
end
local function expectedRate(stage, ti, si, mi, pct)
	local e = 40 + 2 * (stage - 13)
	local n = TIER_MULT[ti] * HALF[si] * MUT[mi] * pct * 5
	return canon(dec(n, e - 3))
end
M.expectedRate = expectedRate

function M.load(sandbox)
	local mods = {}
	for _, name in ipairs({ "Strength", "DepthPools", "Income", "LuckyOdds", "Config", "Cash", "Catalog", "CatchMath", "BigCash", "MonsterCatalog", "BaitCatalog", "Profile" }) do
		local m = sandbox:FindFirstChild(name)
		if m then
			local ok, v = pcall(require, m)
			mods[name] = ok and v or nil
			if not ok then
				mods["_err_" .. name] = tostring(v)
			end
		end
	end
	return mods
end

local function stub(knobs)
	return function(seed, chances, a)
		local n = 0
		return {
			NextInteger = function(_, lo, hi)
				n += 1
				if n == 1 then
					return math.clamp(knobs.species or lo, lo, hi)
				elseif n == 2 then
					return math.clamp(knobs.rarity or lo, lo, hi)
				end
				return math.clamp(knobs.other or lo, lo, hi)
			end,
			NextNumber = function()
				return 0.5
			end,
		}
	end
end

function M.run(opts)
	opts = opts or {}
	local E = require(SS.Phase28QA.Expected:Clone())
	local baseline = HttpService:JSONDecode(require(SS.Phase28QA.Baseline:Clone()))
	local H = require(SS.Server4Staging.ZHarness:Clone())
	local sb = H.sandbox(game:GetService("ServerScriptService").Ocean, game:GetService("ReplicatedStorage").Ocean)
	sb:SetAttribute("ExpansionEnabled", true)
	local R = M.load(sb)
	local groups = {}
	local function want(id)
		return opts.only == nil or string.find(id, opts.only, 1, true) ~= nil
	end
	local loadErr = {}
	for k, v in pairs(R) do
		if string.sub(k, 1, 5) == "_err_" then
			table.insert(loadErr, k .. "=" .. v)
		end
	end

	local Strength, Pools, Income, Odds, Cash, CatchMath, Config, Bait = R.Strength, R.DepthPools, R.Income, R.LuckyOdds, R.Cash, R.CatchMath, R.Config, R.BaitCatalog
	local ZONES = Config and Config.tuning and Config.tuning.zones

	if want("A0") then
		local g = group("A0 modules load and expose 22 stages")
		g.eq(#loadErr, 0, "module load errors " .. table.concat(loadErr, "; "))
		g.eq(Strength and #Strength.depths, 22, "Strength.depths count")
		g.eq(Strength and Strength.names and #Strength.names, 22, "Strength.names count")
		g.eq(Pools and #Pools.zones, 22, "DepthPools.zones count")
		g.eq(ZONES and #ZONES, 22, "Config.tuning.zones count")
		g.eq(Bait and #Bait, 22, "BaitCatalog rows")
		g.eq(Pools and Pools.ORIGINAL, 12, "DepthPools.ORIGINAL")
		g.eq(Cash and Cash.currentMap, 3, "Cash.currentMap")
		g.eq(Income and Income.currentMap, 3, "Income.currentMap")
		local cat = R.Catalog
		g.eq(cat and cat.frontier and #cat.frontier, 90, "Catalog.frontier rows")
		g.eq(cat and #cat.creatures, 72, "Catalog.creatures unchanged (72)")
		g.eq(cat and #cat.expansion, 36, "Catalog.expansion unchanged (36)")
		local n = 0
		if Cash then
			for _ in pairs(Cash.kitId) do
				n += 1
			end
		end
		g.eq(n, 198, "Cash.kitId entries (198)")
		table.insert(groups, g)
	end

	if want("A1") then
		local g = group("A1 depth thresholds D-1/D/D+1 (Strength.biome, DepthPools.at, confirm, Profile.zoneIndexForDepth, zones, Biome starts)")
		local Profile = R.Profile
		local function stageAt(m)
			return Strength.biome(m)
		end
		for s = 12, 22 do
			local D = (s == 12) and 500000 or (s - 12) * 1000000
			g.eq(Strength.depths[s], D, "Strength.depths[" .. s .. "]")
			g.eq(Pools.zones[s] and Pools.zones[s].start, D, "DepthPools.zones[" .. s .. "].start")
			g.eq(ZONES[s] and ZONES[s].depth, D, "Config zones[" .. s .. "].depth")
			if s >= 13 then
				local e = E.stages[s]
				g.eq(ZONES[s] and ZONES[s].name, e.name, "zone name " .. s)
				g.eq(Strength.names[s], e.name, "Strength.names " .. s)
				g.eq(Pools.zones[s] and Pools.zones[s].label, e.name, "DepthPools label " .. s)
			end
			for _, dm in ipairs({ -1, 0, 1 }) do
				local m = D + dm
				local want = dm < 0 and s - 1 or s
				g.eq(stageAt(m), want, ("Strength.biome(%d)"):format(m))
				g.eq(Pools.at(m), want, ("DepthPools.at(%d)"):format(m))
				local strength = math.ceil(m / 2)
				local landing = g.try("confirm " .. m, Pools.confirm, { startStrength = strength, landedMeters = m })
				g.eq(landing and landing.biome, want, ("DepthPools.confirm(%d).biome"):format(m))
				g.eq(landing and landing.depth, m, ("DepthPools.confirm(%d).depth"):format(m))
				local big = g.try("confirm short " .. m, Pools.confirm, { startStrength = math.max(5000000, math.ceil(m / 2)), landedMeters = m })
				g.eq(big and big.biome, want, ("short landing %d with 5,000,000 Strength"):format(m))
				g.throws("confirm with stale stage at " .. m, Pools.confirm, { startStrength = strength, landedMeters = m, stage = want == 22 and 21 or want + 1 })
				if Profile and Profile.zoneIndexForDepth then
					g.eq(g.try("zoneIndexForDepth", Profile.zoneIndexForDepth, m), want, ("Profile.zoneIndexForDepth(%d)"):format(m))
				end
				if Cash and Cash.confirm then
					local ok, a, b = pcall(Cash.confirm, strength, m)
					g.ok(ok, "Cash.confirm(" .. strength .. ", " .. m .. ") " .. tostring(a))
				end
			end
		end
		for _, row in ipairs({ { 999999, 12 }, { 1000000, 13 }, { 1999999, 13 }, { 2000000, 14 }, { 9999999, 21 }, { 10000000, 22 }, { 10000001, 22 }, { 12345678, 22 }, { 50000000, 22 }, { 499999, 11 }, { 500000, 12 }, { 0, 1 } }) do
			g.eq(Strength.biome(row[1]), row[2], "biome(" .. row[1] .. ")")
			local l = g.try("landing", Strength.landing, math.ceil(row[1] / 2), row[1])
			g.eq(l and l.biome, row[2], "Strength.landing(" .. row[1] .. ")")
		end
		g.eq((Strength.landing(1000000, 1999999)).biome, 13, "1,000,000 Strength landing at 1,999,999 -> Lanternwake")
		g.eq((Strength.landing(1000000, 2000000)).biome, 14, "1,000,000 Strength landing at 2,000,000 -> Glass Orchard")
		g.throws("landing beyond reach (1,000,000 Strength at 2,000,001)", Strength.landing, 1000000, 2000001)
		g.throws("fractional landing", Strength.landing, 1000000, 1500000.5)
		g.throws("missing startStrength", Pools.confirm, { landedMeters = 1000000 })
		g.eq(Strength.reach(500000), 1000000, "reach = 2 m per Strength")
		for s = 13, 22 do
			g.eq(Strength.biome(Strength.reach(E.stages[s].minStrength)), s, "minimum Strength " .. E.stages[s].minStrength .. " reaches stage " .. s)
			g.eq(Strength.biome(Strength.reach(E.stages[s].minStrength - 1)), s - 1, "minimum Strength - 1 stays in stage " .. (s - 1))
		end
		local RS = game:GetService("ReplicatedStorage")
		local biomeMod = RS:FindFirstChild("OceanReveal") and RS.OceanReveal:FindFirstChild("Biome")
		if biomeMod then
			local holder = Instance.new("Folder")
			local revealClone = RS.OceanReveal:Clone()
			revealClone.Parent = holder
			local ok, B = pcall(require, revealClone.Biome)
			if ok and type(B) == "table" and type(B.starts) == "table" then
				g.eq(#B.starts, 22, "OceanReveal.Biome.starts count")
				for s = 13, 22 do
					g.eq(B.starts[s], E.stages[s].depth, "Biome.starts[" .. s .. "]")
				end
				if type(B.at) == "function" or type(B.stageAt) == "function" then
					local f = B.at or B.stageAt
					for s = 13, 22 do
						local D = E.stages[s].depth
						g.eq(select(1, f(D - 1)), s - 1, "Biome.at(" .. (D - 1) .. ")")
						g.eq(select(1, f(D)), s, "Biome.at(" .. D .. ")")
					end
				end
			else
				g.ok(false, "OceanReveal.Biome require / starts: " .. tostring(B))
			end
		end
		table.insert(groups, g)
	end

	if want("A2") then
		local g = group("A2 90 new species x 6 tiers (ids, pools 1 in 9, base rates, catalog, Directory)")
		local seen = {}
		for s = 13, 22 do
			local e = E.stages[s]
			local pool = g.try("Pools.pool " .. s, Pools.pool, s, true) or {}
			local poolOff = g.try("Pools.pool off " .. s, Pools.pool, s, false) or {}
			g.eq(#pool, 9, "pool size stage " .. s .. " (switch on)")
			g.eq(#poolOff, 9, "pool size stage " .. s .. " (switch off: frontier always nine)")
			local ids = {}
			for _, f in ipairs(pool) do
				ids[f.id] = true
			end
			for _, f in ipairs(e.fish) do
				g.ok(ids[f.kitId], "stage " .. s .. " pool lacks " .. f.kitId)
				g.ok(not seen[f.kitId], "duplicate " .. f.kitId)
				seen[f.kitId] = true
				g.eq(Pools.byId[f.kitId] and Pools.byId[f.kitId].stage, s, "byId stage " .. f.kitId)
				g.eq(Cash.kitId[f.catalogId], f.kitId, "Cash.kitId[" .. f.catalogId .. "]")
				g.eq(Cash.catalogId[f.kitId], f.catalogId, "Cash.catalogId[" .. f.kitId .. "]")
				g.eq(Cash.stageOf and Cash.stageOf(f.catalogId), s, "Cash.stageOf " .. f.catalogId)
				local cat = R.Catalog
				local row = cat and cat.find and cat.find(f.catalogId)
				g.ok(row ~= nil, "Catalog.find " .. f.catalogId)
				if row then
					g.eq(row.name, f.name, "Catalog name " .. f.catalogId)
				end
				local sp = Config.species and Config.species[f.catalogId]
				g.ok(sp ~= nil, "Config.species " .. f.catalogId)
				for ti, tn in ipairs(TIERS) do
					g.eq(canon(g.try("baseFor", Pools.baseFor, f.kitId, tn) or "?"), e.tiers[ti], ("baseFor(%s, %s)"):format(f.kitId, tn))
					g.eq(canon(g.try("Income.rate", Income.rate, f.kitId, "Standard", "Natural", 0, 100, e.depth, tn) or "?"), e.tiers[ti], ("Income.rate base %s %s"):format(f.kitId, tn))
					if Cash.rate then
						g.eq(canon(g.try("Cash.rate", Cash.rate, f.catalogId, "Standard", "Natural", 0, 100, e.depth, tn) or "?"), e.tiers[ti], ("Cash.rate base %s %s"):format(f.catalogId, tn))
					end
				end
				local RS = game:GetService("ReplicatedStorage")
				local cr = RS:FindFirstChild("OceanAssets") and RS.OceanAssets:FindFirstChild("Creatures")
				g.ok(cr and cr:FindFirstChild(f.catalogId) ~= nil, "OceanAssets.Creatures." .. f.catalogId)
			end
			g.eq(canon(Pools.minimum(e.depth)), e.common, "DepthPools.minimum(" .. e.depth .. ")")
			g.eq(canon(Pools.minimum(e.depth + 999999)), e.common, "DepthPools.minimum end of stage " .. s)
			local f1 = e.fish[1].kitId
			g.throws("check " .. f1 .. " at D-1", Pools.check, f1, e.depth - 1)
			if s < 22 then
				g.throws("check " .. f1 .. " at next D", Pools.check, f1, e.depth + 1000000)
			end
			g.ok(pcall(Pools.check, f1, e.depth), "check " .. f1 .. " at D")
		end
		local total = 0
		for s = 1, 22 do
			total += #(Pools.pool(s, true))
		end
		g.eq(total, 198, "wild roster across 22 pools (switch on)")
		local RS = game:GetService("ReplicatedStorage")
		local dirMod = RS:FindFirstChild("OceanReveal") and RS.OceanReveal:FindFirstChild("Directory")
		if dirMod then
			local holder2 = Instance.new("Folder")
			local revealClone2 = RS.OceanReveal:Clone()
			revealClone2.Parent = holder2
			local ok, Dir = pcall(require, revealClone2.Directory)
			if ok and type(Dir) == "table" and type(Dir.model) == "function" then
				for s = 13, 22 do
					for _, f in ipairs(E.stages[s].fish) do
						local okm, m = pcall(Dir.model, f.catalogId)
						g.ok(okm and m ~= nil, "Directory.model(" .. f.catalogId .. ")")
					end
				end
			else
				g.ok(false, "Directory module/model(): " .. tostring(Dir))
			end
		end
		table.insert(groups, g)
	end

	if want("A3") then
		local g = group("A3 joint species x rarity probabilities (22 stages x luck routes), exact")
		local lucks = { 2, 3, 5, 7.5, 24.5, 36.75, 27.5, 41.25, 99, 100 }
		for s = 13, 22 do
			local b = E.stages[s].bonus
			for _, base in ipairs({ 2, 5 }) do
				for _, p in ipairs({ false, true }) do
					for _, f in ipairs({ false, true }) do
						table.insert(lucks, (base + b) * (p and 1.5 or 1) * (f and 2 or 1))
					end
				end
			end
		end
		for s = 1, 22 do
			for _, L in ipairs(lucks) do
				local p = g.try("Pool(" .. s .. "," .. L .. ")", Odds.Pool, s, L)
				if p then
					local n = p.total
					g.eq(n, 9, ("stage %d species count"):format(s))
					local rt, sumW = p.rarity.total, 0
					for ti, o in ipairs(p.rarity.outcomes) do
						sumW += o.weight
						local baseT = ({ 66000, 24000, 8000 * L, 1800 * L, 199 * L, L })[ti]
						g.ok(math.abs(o.weight * (90000 + 10000 * L) - baseT * rt) <= 1e-6 * rt, ("stage %d L %s tier %d proportion"):format(s, tostring(L), ti))
						g.ok(o.weight % 1 == 0, "integer tickets")
					end
					g.eq(sumW, rt, "rarity weights sum")
					local joint = 0
					for _, sp in ipairs(p.outcomes) do
						for _, o in ipairs(p.rarity.outcomes) do
							joint += sp.weight * o.weight
						end
					end
					g.eq(joint, n * rt, ("stage %d L %s: 54 joint cells sum to 100%%"):format(s, tostring(L)))
					if Odds.Variants then
						local v = g.try("Variants", Odds.Variants, p)
						if v and v.outcomes then
							g.eq(#v.outcomes, 54, "Variants rows stage " .. s)
							local sv = 0
							for _, row in ipairs(v.outcomes) do
								sv += row.weight
							end
							g.eq(sv, v.total, "Variants weights sum to total stage " .. s)
						end
					end
				end
			end
			if s % 4 == 0 then
				task.wait()
			end
		end
		local p = Odds.Pool(13, 2)
		g.eq(p.rarity.total * p.total, 495000 * p.rarity.outcomes[6].weight, "specified Secret at 2x = 1 in 495,000")
		g.eq(p.rarity.total, 55000 * p.rarity.outcomes[6].weight, "any Secret at 2x = 1 in 55,000")
		table.insert(groups, g)
	end

	if want("A4") then
		local g = group("A4 77,760 trait payout combinations (Income.rate kit id; Cash.rate catalog id sampled)")
		local count = 0
		for s = 13, 22 do
			local e = E.stages[s]
			for fi, f in ipairs(e.fish) do
				for ti, tn in ipairs(TIERS) do
					for si, sz in ipairs(SIZES) do
						for mi, mu in ipairs(MUTS) do
							for _, pct in ipairs(YIELDS) do
								count += 1
								local want = expectedRate(s, ti, si, mi, pct)
								local ok, got = pcall(Income.rate, f.kitId, sz, mu, 0, pct, e.depth, tn)
								g.ok(ok and canon(got) == want, ("Income.rate(%s,%s,%s,%d,%s) = %s, wanted %s"):format(f.kitId, sz, mu, pct, tn, tostring(got), want))
								if pct == 175 and si == 2 then
									local ok2, got2 = pcall(Income.rate, f.kitId, sz, mu, 0, pct, s == 22 and 12345678 or e.depth + 999999, tn)
									g.ok(ok2 and canon(got2) == want, "rate at end of stage " .. f.kitId)
									local ok3, got3 = pcall(Income.rate, f.kitId, sz, mu, 3, pct, e.depth, tn)
									g.ok(ok3 and canon(got3) == want, "Cosmic rank 3 does not change " .. f.kitId)
									if Cash.rate then
										local ok4, got4 = pcall(Cash.rate, f.catalogId, sz, mu, 0, pct, e.depth, tn)
										g.ok(ok4 and canon(got4) == want, "Cash.rate " .. f.catalogId)
									end
								end
							end
						end
					end
				end
				if fi % 3 == 0 then
					task.wait()
				end
			end
		end
		g.eq(count, 77760, "combination count")
		local ex = Income.rate(E.stages[13].fish[1].kitId, "Large", "Prismatic", 0, 175, 1000000, "Rare")
		g.eq(canon(ex), "840" .. string.rep("0", 39), "Rare Large Prismatic 175% Lanternwake = $840Dd/s")
		if Cash.short then
			g.ok(Cash.short(ex) == "840Dd" or Cash.short(ex) == "$840Dd", "Cash.short of the example: " .. tostring(Cash.short(ex)))
		end
		local top = Income.rate(E.stages[22].fish[9].kitId, "Colossal", "Celestial", 0, 400, 10000000, "Secret")
		g.eq(canon(top), expectedRate(22, 6, 4, 4, 400), "Worldheart max specimen")
		if Income.newCatch and Income.recordRate then
			local rec = g.try("newCatch", Income.newCatch, E.stages[15].fish[4].kitId, "77", { size = 8600, mutation = 9700, yieldTicket = 1 }, 3000000, "Epic")
			if rec then
				local got = g.try("recordRate", Income.recordRate, rec, 0)
				g.eq(canon(got or "?"), canon(Income.rate(rec.id, rec.size, rec.mutation, 0, rec.yieldPct, rec.catchMeters, rec.tier)), "Income.recordRate == Income.rate for a stamped copy")
				g.eq(rec.depthVersion, 2, "stamped depthVersion 2")
			end
		end
		table.insert(groups, g)
	end

	if want("A5") then
		local g = group("A5 luck routes (bait stack, Perfect, Feast, Auto, 100x, half points)")
		local BM = Odds.BaitMultiplier
		g.eq(g.try("BM", BM, 2, 22.5, true, false), 36.75, "Perfect Lantern Mochi from 2 = 36.75")
		g.eq(g.try("BM", BM, 5, 28, true, true), 99, "max Heart Nectar stack = 99")
		g.eq(g.try("BM", BM, 2, 22, false, false), 24, "Cosmic Starfruit unchanged (2 + 22)")
		for s = 13, 22 do
			local b = E.stages[s].bonus
			for _, base in ipairs({ 2, 5 }) do
				for _, p in ipairs({ false, true }) do
					for _, f in ipairs({ false, true }) do
						local want = (base + b) * (p and 1.5 or 1) * (f and 2 or 1)
						g.eq(g.try("BM", BM, base, b, p, f), want, ("BaitMultiplier(%d,%s,%s,%s)"):format(base, tostring(b), tostring(p), tostring(f)))
						for _, st in ipairs({ 1, 12, s }) do
							local pool = g.try("Odds.Bait", Odds.Bait, st, base, b, p, f)
							g.eq(pool and pool.multiplier, want, ("Odds.Bait(stage %d) multiplier"):format(st))
						end
					end
				end
			end
		end
		g.throws("bonus 28.25 refused", BM, 2, 28.25, false, false)
		g.throws("bonus 29 refused", BM, 2, 29, false, false)
		g.throws("base 3 refused", BM, 3, 0, false, false)
		for s = 1, 22 do
			g.eq((Odds.Slam(s, 2, true, false)).multiplier, 3, "bare Perfect from 2 = 3 stage " .. s)
			g.eq((Odds.Slam(s, 2, false, false)).multiplier, 2, "Auto / Good from 2 = 2 stage " .. s)
			g.eq((Odds.Slam(s, 5, true, true)).multiplier, 100, "paid slam fixed 100 stage " .. s)
			g.eq((Odds.Slam(s, 2, false, true)).multiplier, 100, "paid slam fixed 100 (no Perfect) stage " .. s)
		end
		local D = 3000000
		local base = { startStrength = 1500000, landedMeters = D, normalLuck = 2, serial = 9, specimenUid = 5, rollSeed = 1234 }
		local function attempt(over)
			local a = table.clone(base)
			for k, v in pairs(over) do
				a[k] = v
			end
			return a
		end
		local fA = g.try("resolve Auto", CatchMath.resolve, attempt({ kind = "Auto", perfect = true }), stub({}))
		g.eq(fA and fA.multiplier, 2, "Auto resolve: multiplier = base (Perfect ignored)")
		local fM = g.try("resolve Manual", CatchMath.resolve, attempt({ kind = "Manual", perfect = true }), stub({}))
		g.eq(fM and fM.multiplier, 3, "Manual Perfect resolve: 3")
		local fC = g.try("resolve Charge", CatchMath.resolve, attempt({ kind = "Charge", perfect = false }), stub({}))
		g.eq(fC and fC.multiplier, 100, "Charge resolve: 100")
		g.throws("bait on the plain route", CatchMath.resolve, attempt({ kind = "Manual", perfect = true, baitId = "storm_waffle" }), stub({}))
		local fB = g.try("forBaitService", CatchMath.forBaitService, attempt({ kind = "Manual", manual = true, auto = false, useCharge = false, perfect = true, baitId = "storm_waffle", feast = false }), 23.5, 1234, 5, stub({}))
		g.eq(fB and fB.multiplier, (2 + 23.5) * 1.5, "bait route Storm Waffle Perfect from 2")
		local fB2 = g.try("forBaitService shallow", CatchMath.forBaitService, attempt({ kind = "Manual", manual = true, auto = false, useCharge = false, perfect = false, baitId = "heart_nectar", feast = false, landedMeters = 600000, startStrength = 300000 }), 28, 1234, 5, stub({}))
		g.eq(fB2 and fB2.stage, 12, "Heart Nectar equipped on a shallow (Cosmic) slam fishes Cosmic")
		g.eq(fB2 and fB2.multiplier, 30, "Heart Nectar on a shallow slam: (2 + 28)")
		table.insert(groups, g)
	end

	if want("A6") then
		local g = group("A6 CatchMath.resolve at D-1/D/D+1 for every threshold: biome, species pool, depthVersion 2, mapVersion 3, receipt")
		for s = 13, 22 do
			local D = E.stages[s].depth
			for _, dm in ipairs({ -1, 0, 1 }) do
				local m = D + dm
				local want = dm < 0 and s - 1 or s
				for sp = 1, 9 do
					for ti = 1, 6 do
						local pool = Odds.Slam(want, 2, false, false)
						local before = 0
						for k = 1, ti - 1 do
							before += pool.rarity.outcomes[k].weight
						end
						local a = { kind = "Manual", startStrength = math.ceil(m / 2), landedMeters = m, normalLuck = 2, perfect = false, serial = sp * 10 + ti, specimenUid = 1000 + sp, rollSeed = 777 }
						local fish = g.try(("resolve %d sp%d t%d"):format(m, sp, ti), CatchMath.resolve, a, stub({ species = sp, rarity = before + 1 }))
						if fish then
							g.eq(fish.stage, want, "fish.stage at " .. m)
							g.eq(fish.catchMeters, m, "catchMeters at " .. m)
							g.eq(fish.tier, ti, "tier index")
							g.eq(fish.depthVersion, 2, "depthVersion")
							g.eq(fish.mapVersion, 3, "mapVersion 3 on a new catch")
							g.eq(fish.poolSize, 9, "poolSize 9")
							local kit = Cash.kitId[fish.speciesId or fish.id]
							g.eq(kit and Pools.byId[kit] and Pools.byId[kit].stage, want, "species belongs to the landing's pool")
							if want >= 13 then
								g.eq(kit, E.stages[want].fish[sp] and E.stages[want].fish[sp].kitId or kit, "species order = kit order")
							end
							local rc = g.try("receipt", CatchMath.receipt, fish, a, 0)
							g.eq(rc and rc.stage, want, "receipt stage")
							g.eq(rc and rc.mapVersion, 3, "receipt mapVersion")
						end
					end
				end
			end
			task.wait()
		end
		for _, row in ipairs({ { 999999, 12 }, { 1000000, 13 }, { 9999999, 21 }, { 10000000, 22 }, { 12345678, 22 }, { 40000000, 22 } }) do
			local a = { kind = "Auto", startStrength = math.ceil(row[1] / 2), landedMeters = row[1], normalLuck = 5, perfect = false, serial = 1, specimenUid = 1, rollSeed = 5 }
			local fish = g.try("resolve " .. row[1], CatchMath.resolve, a, stub({ species = 9, rarity = 1 }))
			g.eq(fish and fish.stage, row[2], "resolve stage at " .. row[1])
		end
		local a = { kind = "Manual", startStrength = 2500000, landedMeters = 5000000, normalLuck = 2, perfect = true, serial = 3, specimenUid = 42, rollSeed = 987654 }
		local f1 = CatchMath.resolve(table.clone(a))
		local f2 = CatchMath.resolve(table.clone(a))
		g.ok(f1.id == f2.id and f1.tier == f2.tier and f1.size == f2.size and f1.mutation == f2.mutation and f1.yieldPct == f2.yieldPct, "same seed -> same copy (Random.new)")
		table.insert(groups, g)
	end

	if want("A7") then
		local g = group("A7 bait catalog rows 13..22 (id, name, price, bonus, unlock depth, sheet, atlas cell) + first 12 unchanged")
		for s = 13, 22 do
			local e, row = E.stages[s], Bait[s]
			g.ok(row ~= nil, "BaitCatalog[" .. s .. "]")
			if row then
				g.eq(row.id, e.baitId, "bait id " .. s)
				g.eq(row.name, e.baitName, "bait name " .. s)
				g.eq(canon(row.price), e.price, "bait price " .. s)
				g.eq(row.bonus, e.bonus, "bait bonus " .. s)
				g.eq(row.depth, e.depth, "bait unlock depth " .. s)
				g.eq(row.stage, s, "bait stage " .. s)
				g.eq(row.sheet, "frontier", "bait sheet " .. s)
				g.eq(row.x, ((s - 13) % 4) * 256, "atlas x " .. s)
				g.eq(row.y, math.floor((s - 13) / 4) * 256, "atlas y " .. s)
				g.eq(row.permanent, true, "permanent " .. s)
				g.eq(canon(Income.bait[row.id] or "?"), e.price, "Income.bait price " .. s)
				g.eq(canon(row.price), canon(dec(64, 40 + 2 * (s - 13))), "price = 64 x Common " .. s)
			end
		end
		for i, b in ipairs(baseline.bait) do
			local row = Bait[i]
			g.ok(row and row.id == b.id and row.name == b.name and row.depth == b.depth and row.bonus == b.bonus and row.price == b.price and row.x == b.x and row.y == b.y and row.sheet == nil, "original bait " .. i .. " unchanged (" .. b.id .. ")")
		end
		table.insert(groups, g)
	end

	if want("A8") then
		local g = group("A8 original 12 biomes, 108 species, rates, odds, Pearl, legacy tiers unchanged vs pre-merge baseline")
		local function h31(s)
			local h = 0
			for i = 1, #s do
				h = (h * 31 + string.byte(s, i)) % 4294967296
			end
			return h
		end
		for s = 1, 12 do
			g.eq(Strength.depths[s], baseline.depths[s], "depth " .. s)
			g.eq(ZONES[s].id, baseline.zones[s].id, "zone id " .. s)
			g.eq(ZONES[s].name, baseline.zones[s].name, "zone name " .. s)
			local on, off = Pools.pool(s, true), Pools.pool(s, false)
			g.eq(#on, #baseline.pools[s], "pool size on " .. s)
			g.eq(#off, #baseline.poolsOff[s], "pool size off " .. s)
			for i, f in ipairs(on) do
				g.eq(f.id, baseline.pools[s][i], "pool on " .. s .. "[" .. i .. "]")
			end
			for i, f in ipairs(off) do
				g.eq(f.id, baseline.poolsOff[s][i], "pool off " .. s .. "[" .. i .. "]")
			end
			for _, L in ipairs({ 2, 3, 5, 7.5, 36, 100 }) do
				local p = Odds.Pool(s, L)
				local b = baseline.odds[s][tostring(L)]
				g.eq(p.total, b.total, "odds total " .. s .. " L" .. L)
				g.eq(p.rarity.total, b.rtotal, "odds rarity total " .. s .. " L" .. L)
				for i = 1, 6 do
					g.eq(p.rarity.outcomes[i].weight, b.w[i], "odds weight " .. s .. " L" .. L .. " t" .. i)
				end
			end
			local zone = Pools.zones[s]
			for _, id in ipairs(baseline.pools[s]) do
				for t, tn in ipairs(TIERS) do
					g.eq(Pools.baseFor(id, tn), baseline.base[id][t], "baseFor " .. id .. " " .. tn)
				end
				local acc = {}
				local depthsToTry = { zone.start }
				if s == 11 then
					depthsToTry = { 100000, 149999, 150000, 250000, 449999, 450000, 499999 }
				end
				local cosmic = { 0 }
				if s == 12 then
					cosmic = { 0, 1, 2, 3 }
				end
				for _, m in ipairs(depthsToTry) do
					for _, cs in ipairs(cosmic) do
						for _, tn in ipairs(TIERS) do
							for _, sz in ipairs(SIZES) do
								for _, mu in ipairs(MUTS) do
									for _, pct in ipairs({ 100, 175, 400 }) do
										local ok, r = pcall(Income.rate, id, sz, mu, cs, pct, m, tn)
										table.insert(acc, ok and r or "ERR")
									end
								end
							end
						end
					end
				end
				local str = table.concat(acc, ",")
				g.eq(#str .. ":" .. h31(str), baseline.rateDigest[id], "rate digest " .. id)
			end
			task.wait()
		end
		local cosmicFish = baseline.pools[12][1]
		g.ok(pcall(Pools.check, cosmicFish, 999999), "Cosmic fish valid at 999,999")
		g.throws("Cosmic fish at 1,000,000 (new map)", Pools.check, cosmicFish, 1000000)
		local pearl = Odds.Pearl().outcomes
		g.eq(#pearl, #baseline.pearl, "Pearl rewards count")
		for i, b in ipairs(baseline.pearl) do
			g.ok(pearl[i] and pearl[i].id == b.id and pearl[i].weight == b.weight and pearl[i].tier == b.tier, "Pearl reward " .. i)
		end
		for k, v in pairs(baseline.legacy) do
			g.eq(Pools.legacyTier[k], v, "legacyTier " .. k)
		end
		table.insert(groups, g)
	end

	if want("A9") then
		local g = group("A9 historical records under their original map (module level)")
		local cosmicKit = baseline.pools[12][1]
		local cosmicCat = Cash.catalogId[cosmicKit] or cosmicKit
		if Cash.validMeters then
			g.ok(Cash.validMeters(cosmicCat, 1500000, 2) == true, "map-2 Cosmic copy at 1,500,000 m is valid under map 2")
			g.ok(Cash.validMeters(cosmicCat, 1500000, nil) == true, "map-nil Cosmic copy at 1,500,000 m is valid (original map)")
			g.ok(Cash.validMeters(cosmicCat, 1500000, 3) ~= true, "a map-3 Cosmic copy at 1,500,000 m is NOT valid")
			local lw = E.stages[13].fish[1].catalogId
			g.ok(Cash.validMeters(lw, 1500000, 3) == true, "a map-3 Lanternwake copy at 1,500,000 m is valid")
		else
			g.ok(false, "Cash.validMeters missing")
		end
		if Income.recordMeters then
			local ok, r = pcall(Income.recordMeters, cosmicKit, 1500000, 2)
			g.ok(ok, "Income.recordMeters(map 2 Cosmic at 1.5M) " .. tostring(r))
		end
		if Income.recordRate then
			local rec = { id = cosmicKit, uid = "3", tier = "Rare", size = "Large", mutation = "Gilded", yieldPct = 150, catchMeters = 1500000, stage = 12, depthVersion = 2, mapVersion = 2 }
			local ok, r = pcall(Income.recordRate, rec, 0)
			local want = Income.rate(cosmicKit, "Large", "Gilded", 0, 150, 999999, "Rare")
			g.ok(ok and canon(r) == canon(want), "map-2 Cosmic copy at 1.5M keeps its Cosmic rate: " .. tostring(r) .. " vs " .. tostring(want))
			local recNil = table.clone(rec)
			recNil.mapVersion = nil
			local ok2, r2 = pcall(Income.recordRate, recNil, 0)
			g.ok(ok2 and canon(r2) == canon(want), "map-nil Cosmic copy at 1.5M keeps its Cosmic rate: " .. tostring(r2))
			local legacy = { id = cosmicKit, uid = "4", size = "Standard", mutation = "Natural" }
			local ok3, m3 = pcall(Income.migrate, table.clone(legacy))
			g.ok(ok3 and m3 and m3.yieldPct == 100, "Income.migrate of a legacy record (yield 100, tier from legacyTier)")
		end
		table.insert(groups, g)
	end

	sb:Destroy()
	local lines, passed, failed, checks = {}, 0, 0, 0
	for _, g in ipairs(groups) do
		checks += g.checks
		if g.fails == 0 then
			passed += 1
			table.insert(lines, ("PASS %s (%d checks)"):format(g.name, g.checks))
		else
			failed += 1
			table.insert(lines, ("FAIL %s (%d of %d checks failed): %s"):format(g.name, g.fails, g.checks, table.concat(g.msgs, " | ")))
		end
	end
	return { lines = lines, passed = passed, failed = failed, checks = checks }
end

return M
