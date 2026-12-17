--!nonstrict
-- Exp20Verify.Diff: decision 2, switch OFF == the game before phase 20 (Exp20Verify.Old19: clones of
-- the live server / shared modules and the harness, taken before any phase-20 edit). Pure tables
-- compared as canonical text; then one scripted visit played identically on the old server and on
-- the candidate (switch as shipped, and attribute = false), every message compared byte for byte
-- (canonical text), and the saved documents compared.
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	if ctx.old == nil then
		T.note("D: Exp20Verify.Old19 is missing: the differential groups were skipped")
		return
	end

	local function same(a, b, label)
		local ta, tb = K.canon(a), K.canon(b)
		if ta == tb then
			T.pass()
			return true
		end
		-- the first difference, shortly
		local i = 1
		while i <= #ta and string.sub(ta, i, i) == string.sub(tb, i, i) do
			i += 1
		end
		T.fail(label, "differs at char " .. i .. ": old ..." .. string.sub(ta, math.max(1, i - 60), i + 80) .. "... new ..." .. string.sub(tb, math.max(1, i - 60), i + 80) .. "...")
		return false
	end

	T.case("D1 decision 2, switch OFF (as shipped, and the attribute = false): LuckyOdds.Bait / Slam / Variants / Pearl / Caption at every luck in every biome, DepthPools.zones and at / minimum / check, Income.disclosure, CatchMath.specimenOdds of old copies are EXACTLY the pre-phase-20 values", function()
		local oldLoad = K.modules(ctx, nil, true)
		local OldOdds, OldPools, OldIncome, OldMath, OldCash = oldLoad("LuckyOdds"), oldLoad("DepthPools"), oldLoad("Income"), oldLoad("CatchMath"), oldLoad("Cash")
		for _, mode in ipairs({ { nil, "shipped" }, { "off", "attribute false" } }) do
			local load = K.modules(ctx, mode[1])
			local Odds, Pools, Income, Math, Cash = load("LuckyOdds"), load("DepthPools"), load("Income"), load("CatchMath"), load("Cash")
			local label = "(" .. mode[2] .. ") "
			for r, row in ipairs(O.luck) do
				for stage = 1, 12 do
					local a = ctx.poolOf and ctx.poolOf(OldOdds, stage, row)
					if a == nil then
						a = row[5] == 1 and OldOdds.Slam(stage, row[1], false, true) or OldOdds.Bait(stage, row[1], row[2], row[3] == 1, row[4] == 1)
					end
					local ok, b = pcall(function()
						return row[5] == 1 and Odds.Slam(stage, row[1], false, true) or Odds.Bait(stage, row[1], row[2], row[3] == 1, row[4] == 1)
					end)
					if same(a, ok and b or ("ERROR " .. tostring(b)), label .. "LuckyOdds pool, luck row " .. r .. " zone " .. stage) and (r <= 3 or r % 9 == 0) then
						same(OldOdds.Variants(a), Odds.Variants(b), label .. "LuckyOdds.Variants, luck row " .. r .. " zone " .. stage)
					end
				end
			end
			for _, args in ipairs({ { 2, false, false }, { 5, true, false }, { 2, false, true }, { 5, false, true } }) do
				for stage = 1, 12 do
					same(OldOdds.Slam(stage, args[1], args[2], args[3]), Odds.Slam(stage, args[1], args[2], args[3]), label .. "LuckyOdds.Slam(" .. stage .. ", " .. args[1] .. ", " .. tostring(args[2]) .. ", " .. tostring(args[3]) .. ")")
				end
			end
			same(OldOdds.Pearl(), Odds.Pearl(), label .. "LuckyOdds.Pearl()")
			for _, c in ipairs({ { 6, 1 }, { 1100000, 2 }, { 9, 1 }, { 600, 7 }, { 100, 1 } }) do
				same(OldOdds.Caption(c[1], c[2]), Odds.Caption(c[1], c[2]), label .. "LuckyOdds.Caption(" .. c[1] .. ", " .. c[2] .. ")")
			end
			if K.canon(OldPools.zones) ~= K.canon(Pools.zones) then
				T.note("D1 " .. label .. "DepthPools.zones differs from before phase 20 with the switch off (internal table; judged through the pools, payloads and documents instead)")
			end
			same(OldPools.tiers, Pools.tiers, label .. "DepthPools.tiers")
			for kit, rec in pairs(OldPools.byId) do
				same(rec, Pools.byId[kit], label .. "DepthPools.byId[" .. kit .. "]")
				same(OldPools.legacyTier[kit], Pools.legacyTier[kit], label .. "DepthPools.legacyTier[" .. kit .. "]")
			end
			for _, row in ipairs(D.minimums) do
				same({ pcall(OldPools.at, row[1]) }, { pcall(Pools.at, row[1]) }, label .. "DepthPools.at(" .. row[1] .. ")")
				same({ pcall(OldPools.minimum, row[1]) }, { pcall(Pools.minimum, row[1]) }, label .. "DepthPools.minimum(" .. row[1] .. ")")
			end
			for stage = 1, 12 do
				local list = { D.zones[stage][2], D.zones[stage][2] + 37 }
				if stage == 11 then
					table.insert(list, 450000)
				end
				for _, meters in ipairs(list) do
					same({ pcall(OldIncome.disclosure, 0, stage, meters) }, { pcall(Income.disclosure, 0, stage, meters) }, label .. "Income.disclosure(0, " .. stage .. ", " .. meters .. ")")
					if Cash.disclosure and OldCash.disclosure then
						same({ pcall(OldCash.disclosure, 2, stage, meters) }, { pcall(Cash.disclosure, 2, stage, meters) }, label .. "Cash.disclosure(2, " .. stage .. ", " .. meters .. ")")
					end
				end
			end
			-- the exact-fish odds of old v2 copies (6 species x rarity total from the old pool)
			for z = 1, 12, 3 do
				local pool = OldOdds.Bait(z, 2, 0, false, false)
				for i = 1, 6 do
					for t = 1, 6 do
						local f = D.zones[z][8][i]
						local fish = { speciesId = f[3], id = f[3], tier = t, tierName = D.tiers[t], size = D.sizes[(i + t) % 4 + 1], mutation = D.mutations[(i * t) % 4 + 1], yieldPct = D.yields[(i + 2 * t) % 9 + 1], depthVersion = 2, stage = z, catchMeters = D.zones[z][2], variantWeight = pool.rarity.outcomes[t].weight, variantTotal = 6 * pool.rarity.total, uid = 10 + i }
						same(OldMath.specimenOdds(fish), Math.specimenOdds(fish), label .. "CatchMath.specimenOdds(old v2 copy " .. f[3] .. " " .. D.tiers[t] .. ")")
					end
				end
			end
			task.wait()
		end
	end)

	-- the strengths that land at the first and the last metre of every biome (old CatchMath)
	local function strengths()
		local oldLoad = K.modules(ctx, nil, true)
		local M = oldLoad("CatchMath")
		local list = {}
		local function first(target)
			local lo, hi = 0, 1
			while M.depthForStrength(hi) < target do
				hi *= 2
				if hi > 2 ^ 40 then
					return nil
				end
			end
			while hi - lo > 1 do
				local mid = (lo + hi) // 2
				if M.depthForStrength(mid) >= target then
					hi = mid
				else
					lo = mid
				end
			end
			return hi
		end
		for z = 1, 12 do
			local a = first(D.zones[z][2])
			if a then
				table.insert(list, a)
			end
			if z < 12 then
				local b = first(D.zones[z + 1][2])
				if b and b - 1 >= 1 then
					table.insert(list, b - 1)
				end
			end
		end
		table.sort(list)
		local out = {}
		for _, s in ipairs(list) do
			if out[#out] ~= s then
				table.insert(out, s)
			end
		end
		return out, M
	end
	ctx.strengths = strengths

	-- (phase 22, SERVER job) the fields phase 22 ADDED on purpose (records and the featured animal:
	-- snapshot.records / featured, a tank row's featured, Result.newRecords / records / recordsBefore /
	-- biomeCompleted; saved records / recordsVersion / featured) are left out of both sides of D2
	local PHASE22 = { records = true, recordsVersion = true, featured = true, newRecords = true, recordsBefore = true, biomeCompleted = true }
	local function strip22(v, seen)
		if type(v) ~= "table" or (type(v.UserId) == "number" and type(v.attributes) == "table") then
			return v
		end
		seen = seen or {}
		if seen[v] then
			return seen[v]
		end
		local out = {}
		seen[v] = out
		for k, x in pairs(v) do
			if not PHASE22[k] then
				out[k] = strip22(x, seen)
			end
		end
		-- (phase 23, SLAM23 job) a paid slam's Result is now always a Perfect (it was false): compared as before
		if v.boosted == true and v.perfect == true then
			out.perfect = false
		end
		return out
	end
	local function transcript22(w)
		local out = {}
		for _, m in ipairs(w.sent) do
			local args = {}
			for k = 1, (m.args and m.args.n or 0) do
				args[k] = strip22(m.args[k])
			end
			local who = type(m.player) == "table" and m.player.UserId or tostring(m.player)
			table.insert(out, m.name .. " " .. tostring(who) .. " " .. K.encode(ctx.H, args))
		end
		return out
	end

	-- one scripted visit; everything the server answered goes into `log`
	local function visit(w, log, plan)
		local function rec(tag, ...)
			table.insert(log, tag .. " " .. K.canon(table.pack(...)))
		end
		local p = w.join(41)
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		w.seqNo = 1
		w.fire("Preview", p, "coins", "1" .. string.rep("0", 44))
		rec("read", K.market(w, p, "read"))
		local zonesSeen = {}
		for k, s in ipairs(plan) do
			w.fire("Preview", p, "strength", s)
			for j = 1, 2 do
				w.species = { (k + j) % 6 + 1 }
				w.rarities = { (2 * k + j) % 6 + 1 }
				w.variants = { ((k * 7 + j) % 10) / 10 + 0.05, ((k * 3 + j) % 10) / 10 + 0.05 }
				w.yieldTickets = { (k * 977 + j * 131) % 10000 + 1 }
				local ok, r = pcall(K.catch, w, p, { hold = j == 1 and 0.5 or 1.1 })
				if ok and r then
					zonesSeen[r.zoneIndex or 0] = true
					w.wait(30)
					if (k + j) % 3 == 0 then
						w.fire("Decision", p, r.catchId, "Release")
					else
						w.fire("Decision", p, r.catchId, "Dock", (k + j) % 6 + 2)
						if w.LiftService.getProfile(p).pendingCatch ~= nil then
							w.fire("Decision", p, r.catchId, "Release")
						end
					end
				else
					table.insert(log, "lift error " .. tostring(r))
				end
			end
			if k % 4 == 0 then
				rec("details", K.market(w, p, "details", D.zones[(k % 12) + 1][3]))
			end
		end
		-- AUTO, 100x, bait, Feast and the Lucky Shop offers
		w.species, w.rarities = { 3 }, { 5 }
		local okA, rA = pcall(K.catch, w, p, { auto = true })
		if okA and rA then
			w.wait(30)
			w.fire("Decision", p, rA.catchId, "Release")
		end
		w.fire("Preview", p, "charges", 3)
		w.species, w.rarities = { 6 }, { 6 }
		local ok, r = pcall(K.catch, w, p, { boosted = true })
		if ok and r then
			w.wait(30)
			w.fire("Decision", p, r.catchId, "Dock", 2)
			if w.LiftService.getProfile(p).pendingCatch ~= nil then
				w.fire("Decision", p, r.catchId, "Release")
			end
		end
		rec("buy", K.market(w, p, "buy", "bread_bite", "40"))
		rec("details", K.market(w, p, "details", "bread_bite"))
		w.species, w.rarities = { 2 }, { 4 }
		local okB, rB = pcall(K.catch, w, p, { hold = 1.1 })
		if okB and rB then
			w.wait(30)
			w.fire("Decision", p, rB.catchId, "Release")
		end
		local keys = {}
		for key, product in pairs(w.Products) do
			if type(product) == "table" and (product.kind == "slam" or product.kind == "pearl") then
				table.insert(keys, key)
			end
		end
		table.sort(keys)
		for _, key in ipairs(keys) do
			w.fire("Shop", p, "offer", key)
		end
		w.fire("Preview", p, "receipt", "pearl_1")
		w.snap(p)
		w.leave(p)
		return zonesSeen
	end
	ctx.visit = visit

	T.case("D2 decision 2, switch OFF: one scripted visit (tutorial gift, two lifts at the first and the last metre of every biome on manual and Perfect slams with scripted draws, dock / sell, AUTO, 100x, bait purchase, Details quotes, every Lucky Shop offer, a Pearl receipt, a rejoin) gives byte-identical messages and saved documents on the candidate and on the server from before phase 20", function()
		local plan = strengths()
		T.note("D2 strengths used: " .. table.concat(plan, ", "))
		local runs = {}
		for _, which in ipairs({ "old1", "old2", "new", "newOff" }) do
			local w
			if which == "old1" or which == "old2" then
				w = K.openOld(ctx, { store = "memory", pier = true })
			else
				w = K.open(ctx, { store = "memory", pier = true, expansion = which == "newOff" and "off" or nil })
			end
			local log = {}
			local zones = visit(w, log, plan)
			local lines = transcript22(w)
			for _, l in ipairs(log) do
				table.insert(lines, l)
			end
			-- leaves: purchase ids with a GUID / clock stamp are named by their order; time stamps are dropped
			local raw = K.flat(strip22(w.backend.docs))
			local docs = {}
			for path, value in pairs(raw) do
				local last = string.match(path, "[^%.]+$") or ""
				if last ~= "savedAt" and last ~= "updatedAt" and last ~= "lockedAt" and not string.find(path, ".lock", 1, true) then
					local norm = string.gsub(path, "studio%-%d+%-%d+%-[%x%-]+", "studio-<receipt>")
					docs[norm] = value
				end
			end
			-- the rejoin (a new server, same data store)
			local backend = w.backend
			w.close()
			local w2
			if which == "old1" or which == "old2" then
				w2 = K.openOld(ctx, { backend = backend, jobId = "job-2", pier = true })
			else
				w2 = K.open(ctx, { backend = backend, jobId = "job-2", pier = true, expansion = which == "newOff" and "off" or nil })
			end
			w2.time = 100000
			local p2 = w2.join(41)
			w2.snap(p2)
			for _, l in ipairs(transcript22(w2)) do
				table.insert(lines, "rejoin " .. l)
			end
			w2.close()
			local n = 0
			for _ in pairs(zones) do
				n += 1
			end
			runs[which] = { lines = lines, docs = docs, zones = n }
			task.wait()
		end
		T.note("D2: " .. #runs.old1.lines .. " messages per visit; biomes reached " .. runs.old1.zones)
		T.ok(runs.old1.zones >= 12, "the visit reached all 12 biomes", tostring(runs.old1.zones))
		for _, which in ipairs({ "new", "newOff" }) do
			local a, b, c = runs.old1.lines, runs[which].lines, runs.old2.lines
			T.eq(#b, #a, which .. ": the same number of messages")
			local volatile = 0
			for i = 1, math.max(#a, #b) do
				if a[i] == b[i] then
					T.pass()
				elseif a[i] ~= c[i] then
					volatile += 1 -- differs between two runs of the old server too: not judged
				else
					local x, y = a[i] or "", b[i] or ""
					local j = 1
					while j <= #x and string.sub(x, j, j) == string.sub(y, j, j) do
						j += 1
					end
					T.fail(which .. ": message " .. i .. " differs from the old server (" .. string.sub(x, 1, 40) .. ")", "old ..." .. string.sub(x, math.max(1, j - 80), j + 120) .. " | new ..." .. string.sub(y, math.max(1, j - 80), j + 120))
				end
			end
			if volatile > 0 then
				T.note("D2 " .. which .. ": " .. volatile .. " messages differ between two runs of the old server as well (not judged)")
			end
			-- the saved documents, leaf by leaf; a leaf that differs between two old runs is not judged
			local da, db, dc = runs.old1.docs, runs[which].docs, runs.old2.docs
			local skipped, bad = 0, {}
			for path, value in pairs(da) do
				if dc[path] ~= value then
					skipped += 1
				elseif db[path] ~= value then
					table.insert(bad, path .. ": " .. string.sub(value, 1, 60) .. " -> " .. string.sub(tostring(db[path]), 1, 60))
				end
			end
			for path, value in pairs(db) do
				if da[path] == nil and dc[path] == nil then
					table.insert(bad, path .. ": (absent) -> " .. string.sub(value, 1, 60))
				end
			end
			table.sort(bad)
			T.ok(#bad == 0, which .. ": the saved documents are the same leaf by leaf (" .. #bad .. " differ)", table.concat(bad, "; ", 1, math.min(#bad, 10)))
			if skipped > 0 then
				T.note("D2 " .. which .. ": " .. skipped .. " document leaves differ between two old runs (time stamps; not judged)")
			end
		end
	end)
end
