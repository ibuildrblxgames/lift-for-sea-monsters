--!nonstrict
-- Fish17Verify.Shape: what must NOT have changed (pass / product ids, RoyalFeast.passId, against
-- ServerStorage.PrePhase17ServerBackup and the clones taken at the start of the phase), the
-- client-facing data contract of decision 4 (Market state, snapshot, Result, tank rows) and the
-- Details quote of the handoff (six equal species, six rarities, 36 pairs, specimen tables).
return function(ctx)
	local T, K, D, O = ctx.T, ctx.K, ctx.D, ctx.O
	-- (phase 20) the expansion switch of the folders under test (ctx.N = 6 or 9 equally likely species
	-- per biome; ctx.species(stage) = XData's six, then the three of Expansion 01 when it is on)
	local N = ctx.N or 6
	local SP = ctx.species or function(stage)
		return D.zones[stage][8]
	end
	local TIERS = D.tiers
	-- (phase 18, SERVER job) RoyalFeast.passId is 2121419702 now (the owner put the pass on sale; the
	-- lead set it): I1 pins the new id and that it was 0 before; the "pass id 0" behaviour of C1 / C4
	-- is checked in worlds with a zero-id stand-in (options.feast)
	local NO_FEAST = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = 0, targetRobux = 599, multiplier = 2 }

	local function loadFrom(server, shared, harness)
		local folder = (harness or ctx.H).sandbox(server, shared)
		table.insert(T.worlds, { close = function()
			folder:Destroy()
		end })
		return function(name)
			return require(folder[name])
		end
	end

	T.case("I1 passes, developer products and RoyalFeast.passId are unchanged against ServerStorage.PrePhase17ServerBackup (and against the clones taken from live at the start of the phase): Config.tuning.monetization, LuckyProducts, RoyalFeast", function()
		local new = loadFrom(ctx.server, ctx.shared)
		local sources = {}
		local backup = ctx.backup
		if backup and backup:FindFirstChild("Live") and backup.Live:FindFirstChild("ServerScriptService_Ocean") and backup.Live:FindFirstChild("ReplicatedStorage_Ocean") then
			table.insert(sources, { "PrePhase17ServerBackup.Live", loadFrom(backup.Live.ServerScriptService_Ocean, backup.Live.ReplicatedStorage_Ocean, ctx.H16) })
		else
			T.fail("ServerStorage.PrePhase17ServerBackup.Live.{ServerScriptService_Ocean, ReplicatedStorage_Ocean} not found")
		end
		if ctx.old then
			table.insert(sources, { "Fish17Verify.Old16", loadFrom(ctx.old, ctx.old, ctx.H16) })
		end
		local newConfig, newProducts, newFeast = new("Config"), new("LuckyProducts"), new("RoyalFeast")
		T.eq(newFeast.passId, 2121419702, "RoyalFeast.passId is the owner's pass 2121419702 (phase 18)")
		local M = newConfig.tuning.monetization
		T.eq(M.passes.strong.id, 2120505594, "pass strong id")
		T.eq(M.passes.rich.id, 2122167406, "pass rich id")
		T.eq(M.passes.sweep.id, 2120325495, "pass sweep id")
		T.eq(M.passes.space.id, 2121705420, "pass space id")
		T.eq(M.packs.pack1.id, 3743927452, "pack1 id")
		T.eq(M.packs.pack2.id, 3743927480, "pack2 id")
		T.eq(M.packs.pack3.id, 3743927505, "pack3 id")
		T.eq(M.packs.pack4.id, 3743927536, "pack4 id")
		for _, source in ipairs(sources) do
			local label, old = source[1], source[2]
			local diffs = {}
			K.deepEqual(old("Config").tuning.monetization, M, "monetization", diffs)
			T.ok(#diffs == 0, label .. ": Config.tuning.monetization is identical", table.concat(diffs, "; "))
			diffs = {}
			K.deepEqual(old("LuckyProducts"), newProducts, "LuckyProducts", diffs)
			T.ok(#diffs == 0, label .. ": LuckyProducts is identical (ids, counts, kinds)", table.concat(diffs, "; "))
			local oldFeast = old("RoyalFeast")
			T.eq(oldFeast.passId, 0, label .. ": RoyalFeast.passId was 0 before phase 18 (the only id that changed)")
			T.eq(newFeast.targetRobux, oldFeast.targetRobux, label .. ": RoyalFeast.targetRobux")
			T.eq(newFeast.multiplier, oldFeast.multiplier, label .. ": RoyalFeast.multiplier")
			-- luck, timing, zones, slots: untouched
			local oc, nc = old("Config").tuning, newConfig.tuning
			for _, key in ipairs({ "luck", "meter", "boost", "slots", "tierWeights", "tierNames", "sizes", "mutations", "miniBuddies", "luckCap" }) do
				diffs = {}
				K.deepEqual(oc[key], nc[key], key, diffs)
				T.ok(#diffs == 0, label .. ": Config.tuning." .. key .. " is identical", table.concat(diffs, "; "))
			end
			-- every remote of before is still there
			local names = new("Remotes").names
			for _, name in ipairs(old("Remotes").names) do
				T.ok(table.find(names, name) ~= nil, label .. ": remote " .. name .. " still exists")
			end
		end
		-- numeric ids anywhere in the scripts of the candidate: none that the backup does not have
		local function ids(folder, into)
			for _, d in ipairs(folder:GetDescendants()) do
				if d:IsA("LuaSourceContainer") then
					for id in string.gmatch(d.Source, "%f[%d](%d%d%d%d%d%d%d%d%d%d?%d?%d?)%f[%D]") do
						if #id >= 9 and #id <= 12 then
							into[id] = d.Name
						end
					end
				end
			end
		end
		if backup and backup:FindFirstChild("Live") then
			local before, after = {}, {}
			ids(backup.Live, before)
			for _, name in ipairs({ "LiftService", "Profile", "Store", "BaitService", "BaitCatalog", "RoyalFeast", "MarketRoute", "LuckyShopServer", "LuckyProducts" }) do
				local m = ctx.server:FindFirstChild(name)
				if m then
					local holder = Instance.new("Folder")
					local c = m:Clone()
					c.Parent = holder
					ids(holder, after)
					holder:Destroy()
				end
			end
			for _, name in ipairs({ "Income", "LuckyOdds", "CatchMath", "DepthPools", "Cash", "Config", "Remotes" }) do
				local m = ctx.shared:FindFirstChild(name)
				if m then
					local holder = Instance.new("Folder")
					local c = m:Clone()
					c.Parent = holder
					ids(holder, after)
					holder:Destroy()
				end
			end
			local fresh = {}
			for id, where in pairs(after) do
				if not before[id] and string.sub(id, 1, 1) ~= "0" and not string.match(id, "^[1-9]0+$") and not string.match(id, "0000000") and id ~= "2147483646" and id ~= "2147483647" and id ~= "4294967296" and id ~= "4294967295"
					and not (id == "2121419702" and where == "RoyalFeast") then -- (phase 18) the one new id: the owner's Royal Feast pass, set by the lead
					table.insert(fresh, id .. " (" .. where .. ")")
				end
			end
			table.sort(fresh)
			T.ok(#fresh == 0, "no 9..12-digit id literal in the candidate's server / shared scripts that the backup does not contain", table.concat(fresh, ", "))
		end
	end)

	T.case("C1 decision 4, the Market RemoteFunction: 'Market' is one of the Remotes names; read answers the kit's public shop state (cash digit string, bestLandedMeters, owned, equipped, eligible, feastEnabled, hasFeast, feastConfigured, canPromptFeast, detailsReady, 12 items); bad operations answer nil and a reason, never an error", function()
		local w = K.open(ctx, { pier = true, feast = NO_FEAST })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local R = require(w.folder.Remotes)
		T.ok(table.find(R.names, "Market") ~= nil or (type(R.functionNames) == "table" and table.find(R.functionNames, "Market") ~= nil), "the Remotes module knows 'Market' (decision 4: made by the Remotes module like the other remotes)")
		local state, why = K.market(w, p, "read")
		if not T.ok(type(state) == "table", "read answers a state", tostring(why)) then
			return
		end
		T.ok(type(state.cash) == "string" and string.match(state.cash, "^%d+$") ~= nil, "cash is a digit string", K.show(state.cash))
		T.eq(state.cash, w.snap(p).coins, "cash = the wallet")
		T.eq(type(state.bestLandedMeters), "number", "bestLandedMeters")
		T.eq(type(state.owned), "table", "owned")
		T.eq(state.equipped, nil, "equipped nil on a new profile")
		T.eq(state.eligible, true, "eligible")
		T.eq(state.feastEnabled, false, "feastEnabled")
		T.eq(state.hasFeast, false, "hasFeast")
		T.eq(state.feastConfigured, false, "feastConfigured")
		T.eq(state.canPromptFeast, false, "canPromptFeast")
		T.eq(type(state.detailsReady), "boolean", "detailsReady is a boolean")
		T.eq(type(state.items) == "table" and #state.items or -1, 12, "items: 12 rows")
		for _, bad in ipairs({ { nil }, { "sell", "bread_bite" }, { "buy" }, { "buy", 5, "40" }, { "equip" }, { "equip", "nothing" }, { "setFeast", "yes" }, { "details" }, { "details", "nothing" }, { "buy", "bread_bite", 40 } }) do
			local ok, a, b = pcall(K.market, w, p, bad[1], bad[2], bad[3])
			T.ok(ok and a == nil, "Market(" .. tostring(bad[1]) .. ", " .. tostring(bad[2]) .. ", " .. tostring(bad[3]) .. ") answers nil", ok and K.show(a) or tostring(a))
		end
		T.eq(w.snap(p).coins, state.cash, "nothing was debited by the bad requests")
		-- a player who is not in the game gets nothing
		local ghost = { UserId = 99, Name = "ghost" }
		local ok, a = pcall(K.market, w, ghost, "read")
		T.ok(not ok or a == nil, "a player without a session gets no state")
	end)

	T.case("C2 decision 4, the snapshot: bait = { version = 2, equipped, owned, feast }; luck = { base, bonus, normal, perfect, auto, boosted, feast }; baitShop stays a table with the 12 rows (owned, equipped, unlocked, price) and no stock / portions; tank rows carry tier (number) / tierName / rate / sell / size / mutation / yieldPct / catchMeters / uid / speciesId / name / pinned", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		w.fire("Preview", p, "landed", 50)
		w.fire("Preview", p, "coins", "5000")
		K.market(w, p, "buy", "bread_bite", "40")
		K.market(w, p, "buy", "reef_shrimp", "1600")
		local snap = w.snap(p)
		local bait = snap.bait
		if T.ok(type(bait) == "table", "snapshot.bait") then
			T.eq(bait.version, 2, "bait.version")
			T.eq(bait.equipped, "reef_shrimp", "bait.equipped")
			T.ok(type(bait.owned) == "table" and bait.owned.bread_bite == true and bait.owned.reef_shrimp == true, "bait.owned = { id = true }")
			T.eq(bait.feast, false, "bait.feast is a boolean")
			T.eq(bait.stock, nil, "no bait.stock")
		end
		local luck = snap.luck
		if T.ok(type(luck) == "table", "snapshot.luck") then
			T.eq(luck.base, 2, "luck.base")
			T.eq(luck.bonus, 2, "luck.bonus")
			T.eq(luck.normal, 4, "luck.normal")
			T.eq(luck.perfect, 6, "luck.perfect")
			T.eq(luck.auto, 2, "luck.auto = base")
			T.eq(luck.boosted, 100, "luck.boosted")
			T.ok(luck.feast ~= nil, "luck.feast is present", K.show(luck.feast))
		end
		local shop = snap.baitShop
		if T.ok(type(shop) == "table" and type(shop.items) == "table" and #shop.items == 12, "snapshot.baitShop.items: 12 rows") then
			for i, zone in ipairs(D.zones) do
				local item = shop.items[i]
				T.eq(item.id, zone[3], "baitShop row " .. i .. " id")
				T.eq(item.price, zone[5], "baitShop row " .. i .. " price")
				T.eq(item.owned, i <= 2, "baitShop row " .. i .. " owned")
				T.eq(item.equipped, i == 2, "baitShop row " .. i .. " equipped")
				T.eq(item.unlocked, i <= 2, "baitShop row " .. i .. " unlocked (landed 50 m)")
				T.ok(item.stock == nil and item.portions == nil and item.uses == nil, "baitShop row " .. i .. ": no stock / portions / uses", K.show(item.stock) .. " " .. K.show(item.portions) .. " " .. K.show(item.uses))
			end
			T.ok(shop.portions == nil and shop.stock == nil, "baitShop: no portions / stock at the top", K.show(shop.portions))
		end
		local row = snap.slots[1]
		if T.ok(type(row) == "table", "tank row 1 (the gift Koi)") then
			T.eq(row.tier, 1, "row.tier is a number (1)")
			T.eq(row.tierName, "Common", "row.tierName")
			T.eq(row.speciesId, "01-Sunstar-Koi", "row.speciesId")
			T.eq(row.name, "Sunstar Koi", "row.name")
			T.eq(type(row.rate), "string", "row.rate")
			T.eq(row.sell, w.Cash.BigCash.mulSmall(row.rate, 20), "row.sell = 20 s")
			T.eq(row.size, "Standard", "row.size")
			T.eq(row.mutation, "Natural", "row.mutation")
			T.eq(type(row.yieldPct), "number", "row.yieldPct")
			T.eq(row.catchMeters, 0, "row.catchMeters")
			T.eq(type(row.uid), "number", "row.uid")
			T.ok(row.pinned ~= nil, "row.pinned", K.show(row.pinned))
		end
	end)

	T.case("C3 decision 4, the Result: tier (number) / tierName of the copy, speciesId, name, size, mutation, yieldPct, catchMeters, rate, payout, zoneIndex, zoneName, isNew, uid, lureId, baitId, oddsText / oddsN / oddsParts, variantOddsText / variantWeight / variantTotal; portionsLeft is gone", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		w.fire("Preview", p, "coins", "100")
		K.market(w, p, "buy", "bread_bite", "40")
		local r = K.catch(w, p, {})
		for _, field in ipairs({ { "tier", "number" }, { "tierName", "string" }, { "speciesId", "string" }, { "name", "string" }, { "size", "string" }, { "mutation", "string" }, { "yieldPct", "number" }, { "catchMeters", "number" }, { "rate", "string" }, { "payout", "string" }, { "zoneIndex", "number" }, { "zoneName", "string" }, { "isNew", "boolean" }, { "uid", "number" }, { "lureId", "string" }, { "baitId", "string" }, { "oddsText", "string" }, { "oddsN", "number" }, { "oddsParts", "table" }, { "variantOddsText", "string" }, { "variantWeight", "number" }, { "variantTotal", "number" } }) do
			T.eq(type(r[field[1]]), field[2], "Result." .. field[1] .. " is a " .. field[2])
		end
		T.eq(r.portionsLeft, nil, "Result.portionsLeft is gone")
		T.eq(r.lureId, "bread_bite", "Result.lureId")
		T.eq(r.baitId, "bread_bite", "Result.baitId")
		T.eq(r.zoneName, D.zones[r.zoneIndex] and D.zones[r.zoneIndex][1], "Result.zoneName names Result.zoneIndex")
		-- oddsParts: when its entries are numbers their product is the odds
		if type(r.oddsParts) == "table" then
			local product, count = 1, 0
			local function take(v)
				if type(v) == "number" then
					product *= v
					count += 1
				elseif type(v) == "table" then
					local n = v.oneIn or v.n or v.oddsN or (type(v.chance) == "number" and v.chance > 0 and 1 / v.chance) or (type(v.total) == "number" and type(v.weight) == "number" and v.weight > 0 and v.total / v.weight) or nil
					if type(n) == "number" then
						product *= n
						count += 1
					end
				end
			end
			for _, v in ipairs(r.oddsParts) do
				take(v)
			end
			if count == 0 then
				for _, v in pairs(r.oddsParts) do
					take(v)
				end
			end
			if count > 0 then
				T.ok(K.near(product, r.oddsN, 1e-9) or K.near(1 / product, r.oddsN, 1e-9), "the " .. count .. " oddsParts multiply to oddsN", "product " .. tostring(product) .. ", oddsN " .. tostring(r.oddsN))
				T.eq(count, 5, "five real rolls: species, rarity, size, mutation, earnings roll")
			else
				T.note("C3: Result.oddsParts carries no numeric entries this check understands; its consistency with oddsN was not judged")
			end
		end
	end)

	T.case("C4 the Details action (Market 'details'): a quote for every bait and for royal_feast at the player's landing: six equally likely species under outcomes, six weighted rarities under rarity.outcomes, the 36 pairs under variants.outcomes, before / after percentages for ordinary and Perfect shots (plain / current / selected), the specimen tables with the eight Void bands; never a debit, a purchase or a modal", function()
		local w = K.open(ctx, { pier = true, feast = NO_FEAST })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "landed", 300)
		w.fire("Preview", p, "coins", "1000000")
		K.market(w, p, "buy", "bread_bite", "40")
		local state = K.market(w, p, "read")
		T.eq(state and state.detailsReady, true, "detailsReady for an eligible player")
		local wallet = w.snap(p).coins
		local function pool(q, key, label, stage, base, bonus, perfect, feast)
			local got = q[key]
			if not T.ok(type(got) == "table" and type(got.outcomes) == "table" and type(got.rarity) == "table", label .. "." .. key .. " is a pool") then
				return
			end
			local row = K.luckRow(O, base, bonus, perfect, feast, false)
			T.eq(#got.outcomes, N, label .. "." .. key .. ": six species (nine with the expansion)")
			for i, f in ipairs(SP(stage)) do
				local o = got.outcomes[i]
				T.ok((o.id == f[1] or o.id == f[3]) and o.name == f[2] and K.near(o.percent, 100 / N) and o.weight == got.outcomes[1].weight, label .. "." .. key .. " species " .. i .. ": " .. f[2] .. " at 1/6", K.show(o.id) .. " " .. K.show(o.percent))
			end
			T.eq(#got.rarity.outcomes, 6, label .. "." .. key .. ": six rarities")
			for t, tier in ipairs(TIERS) do
				local o = got.rarity.outcomes[t]
				T.ok(o.tier == tier and K.near(o.percent, 100 * row[8][t] / row[9]) and o.weight * row[9] == row[8][t] * got.rarity.total, label .. "." .. key .. " " .. tier .. ": " .. string.format("%.6f", 100 * row[8][t] / row[9]) .. " %", K.show(o.tier) .. " " .. K.show(o.percent) .. " w " .. K.show(o.weight) .. "/" .. K.show(got.rarity.total))
				T.eq(o.basePerSecond, D.zones[stage][7][t], label .. "." .. key .. " " .. tier .. " basePerSecond")
			end
			if T.ok(type(got.variants) == "table" and type(got.variants.outcomes) == "table" and #got.variants.outcomes == 6 * N, label .. "." .. key .. ".variants: 36 (54) pairs") then
				local sum = 0
				for k, o in ipairs(got.variants.outcomes) do
					local t = (k - 1) % 6 + 1
					T.ok(o.tier == TIERS[t] and K.near(o.percent, 100 * row[8][t] / row[9] / N), label .. "." .. key .. " pair " .. k .. " percent", K.show(o.tier) .. " " .. K.show(o.percent))
					sum += o.weight
				end
				T.eq(sum, got.variants.total, label .. "." .. key .. ".variants: weights sum to the total")
			end
			T.ok(K.near(got.multiplier, row[6] / row[7]), label .. "." .. key .. ".multiplier", K.show(got.multiplier))
		end
		for i, zone in ipairs(D.zones) do
			local id = zone[3]
			local q, why = K.market(w, p, "details", id)
			local label = "details " .. id
			if T.ok(type(q) == "table", label .. ": a quote", tostring(why)) then
				T.eq(q.id, id, label .. ".id")
				T.eq(q.name, zone[4], label .. ".name")
				T.eq(q.stage, 3, label .. ".stage = the biome of the player's landing (300 m)")
				T.eq(q.normalLuck, 2, label .. ".normalLuck")
				T.eq(q.price, zone[5], label .. ".price")
				T.eq(q.bonus, zone[6], label .. ".bonus")
				T.eq(q.permanent, true, label .. ".permanent")
				T.eq(q.owned, id == "bread_bite", label .. ".owned")
				T.eq(q.equipped, "bread_bite", label .. ".equipped")
				T.eq(q.unlockMeters, zone[2], label .. ".unlockMeters")
				pool(q, "plain", label, 3, 2, 0, false, false)
				pool(q, "plainPerfect", label, 3, 2, 0, true, false)
				pool(q, "current", label, 3, 2, 1, false, false)
				pool(q, "currentPerfect", label, 3, 2, 1, true, false)
				pool(q, "selected", label, 3, 2, zone[6], false, false)
				pool(q, "selectedPerfect", label, 3, 2, zone[6], true, false)
				local spec = q.specimen
				if T.ok(type(spec) == "table", label .. ".specimen") then
					T.ok(type(spec.sizes) == "table" and #spec.sizes == 4 and type(spec.mutations) == "table" and #spec.mutations == 4 and type(spec.yields) == "table" and #spec.yields == 9 and spec.totalPerRoll == 10000, label .. ".specimen: 4 sizes, 4 mutations, 9 yields of 10,000")
					T.ok(type(spec.voidBands) == "table", label .. ".specimen.voidBands is a table")
				end
			end
		end
		-- the Void bands on a Void landing; Royal Feast details with pass id 0
		w.fire("Preview", p, "strength", 60000)
		local q = K.market(w, p, "details", "voidberry")
		if T.ok(type(q) == "table" and type(q.specimen) == "table", "details at a Void landing") then
			T.eq(q.stage, 11, "stage 11")
			T.eq(type(q.specimen.voidBands) == "table" and #q.specimen.voidBands or -1, 8, "eight Void bands")
			for i = 0, 7 do
				local band = q.specimen.voidBands[i + 1] or {}
				T.ok(band.minMeters == 100000 + 50000 * i and band.maxMeters == 149999 + 50000 * i and band.multiplier == 2 ^ i, "Void band " .. (i + 1))
			end
		end
		local feast, whyFeast = K.market(w, p, "details", "royal_feast")
		T.ok(feast == nil, "royal_feast details with pass id 0: no quote (the offer is disabled)", K.show(feast and feast.id))
		T.eq(w.snap(p).coins ~= nil and w.count("BaitOffer", p), 0, "no BaitOffer was sent")
		T.eq(#w.prompts, 0, "no prompt")
		local after = K.market(w, p, "read")
		T.ok(type(after) == "table" and ctx.ownedList(after.owned) == "bread_bite" and after.equipped == "bread_bite", "Details never buys or equips")
		-- a restricted player has no paid-odds details
		w.policyMode = "block"
		w.fire("Preview", p, "eligible", nil)
		local none = K.market(w, p, "details", "bread_bite")
		T.eq(none, nil, "restricted: no quote")
	end)

	T.case("C5 Royal Feast details in a world whose pass is configured: selected = current bait with the Feast (x2), withoutFeast = without; ordinary and Perfect", function()
		local FEAST = { id = "royal_feast", name = "Royal Feast", passId = 987654321, targetRobux = 599, multiplier = 2 }
		local w = K.open(ctx, { pier = true, feast = FEAST })
		local p = K.ready(w, 41)
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "landed", 300)
		w.fire("Preview", p, "coins", "300000")
		K.market(w, p, "buy", "kelp_roll", "200000")
		local q, why = K.market(w, p, "details", "royal_feast")
		if not T.ok(type(q) == "table", "a Royal Feast quote", tostring(why)) then
			return
		end
		T.eq(q.id, "royal_feast", "id")
		T.eq(q.passId, FEAST.passId, "passId")
		T.eq(q.hasAccess, false, "hasAccess false")
		local function luckOf(key)
			return type(q[key]) == "table" and q[key].multiplier or nil
		end
		T.eq(luckOf("plain"), 2, "plain: 2")
		T.eq(luckOf("plainPerfect"), 3, "plainPerfect: 3")
		T.eq(luckOf("current"), 5, "current: 2 + 3")
		T.eq(luckOf("selected"), 10, "selected: (2 + 3) x 2")
		T.eq(luckOf("selectedPerfect"), 15, "selectedPerfect: (2 + 3) x 1.5 x 2")
		T.eq(luckOf("withoutFeast"), 5, "withoutFeast: 5")
		T.eq(luckOf("withoutFeastPerfect"), 7.5, "withoutFeastPerfect: 7.5")
		local row = K.luckRow(O, 2, 3, true, true, false)
		local got = q.selectedPerfect
		if type(got) == "table" and type(got.rarity) == "table" then
			for t, tier in ipairs(TIERS) do
				local o = got.rarity.outcomes[t]
				T.ok(K.near(o.percent, 100 * row[8][t] / row[9]), "selectedPerfect " .. tier .. " percent", K.show(o.percent))
			end
		end
	end)

	T.case("C6 the separate paid offers use the same odds: the Lucky Shop's 100x offer (regular / perfect / boosted pools) has six equal species and the rarity tickets of luck 2 / 3 / 100; the Pearl offer is the unchanged Mini Buddy table", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		w.fire("Preview", p, "strength", 150)
		local key = nil
		for k, product in pairs(w.Products) do
			if type(product) == "table" and product.kind == "slam" and (key == nil or k < key) then
				key = k
			end
		end
		w.clear()
		w.fire("Shop", p, "offer", key)
		local gotKey, offer = w.last("ShopOffer", p)
		if not T.ok(type(offer) == "table" or type(gotKey) == "table", "a ShopOffer for " .. tostring(key), "Denied " .. tostring(w.denied(p))) then
			return
		end
		if type(gotKey) == "table" and offer == nil then
			offer = gotKey
		end
		for _, case in ipairs({ { "regular", K.luckRow(O, 2, 0, false, false, false) }, { "perfect", K.luckRow(O, 2, 0, true, false, false) }, { "boosted", K.luckRow(O, 2, 0, false, false, true) } }) do
			local got, row = offer[case[1]], case[2]
			if T.ok(type(got) == "table" and type(got.outcomes) == "table", "offer." .. case[1] .. " is a pool") then
				T.eq(#got.outcomes, N, "offer." .. case[1] .. ": six species (nine with the expansion)")
				for i, f in ipairs(SP(3)) do
					local o = got.outcomes[i] or {}
					T.ok((o.id == f[1] or o.id == f[3]) and K.near(o.percent, 100 / N), "offer." .. case[1] .. " species " .. i .. " at 1/6 (equal even at 100x)", K.show(o.id) .. " " .. K.show(o.percent))
				end
				if T.ok(type(got.rarity) == "table" and type(got.rarity.outcomes) == "table" and #got.rarity.outcomes == 6, "offer." .. case[1] .. ".rarity: six rarities") then
					for t, tier in ipairs(TIERS) do
						local o = got.rarity.outcomes[t]
						T.ok(o.tier == tier and K.near(o.percent, 100 * row[8][t] / row[9]), "offer." .. case[1] .. " " .. tier .. " percent", K.show(o.percent))
					end
				end
				T.ok(K.near(got.multiplier, row[6] / row[7]), "offer." .. case[1] .. ".multiplier", K.show(got.multiplier))
			end
		end
		local pearlKey = nil
		for k, product in pairs(w.Products) do
			if type(product) == "table" and product.kind == "pearl" and (pearlKey == nil or k < pearlKey) then
				pearlKey = k
			end
		end
		w.clear()
		w.fire("Shop", p, "offer", pearlKey)
		local k2, pearlOffer = w.last("ShopOffer", p)
		if type(k2) == "table" and pearlOffer == nil then
			pearlOffer = k2
		end
		if T.ok(type(pearlOffer) == "table" and type(pearlOffer.perOpen) == "table", "a Pearl offer with perOpen") then
			for i, weight in ipairs(D.pearl) do
				local o = pearlOffer.perOpen.outcomes[i] or {}
				T.ok(o.weight == weight and o.percent == weight and o.id == "mini_" .. D.zones[12][8][i][1], "Pearl offer row " .. i .. ": " .. weight .. " %", K.show(o.id) .. " " .. K.show(o.weight))
			end
		end
		-- the same Pearl grant as before the phase: identical receipts give identical buddies
		if ctx.old and pearlKey then
			local function open(world, player)
				for i = 1, 3 do
					world.fire("Preview", player, "receipt", pearlKey)
					task.wait()
				end
				local profile = world.LiftService.getProfile(player)
				return K.copy(ctx.H, profile.LuckyShop.minis)
			end
			local wo = K.openOld(ctx, { pier = true })
			local po = K.ready(wo, 41)
			local before, after = open(wo, po), open(w, p)
			local diffs = {}
			K.deepEqual(before, after, "minis", diffs)
			T.ok(#diffs == 0, "three Pearl receipts grant the same Mini Buddies as on the old server", table.concat(diffs, "; "))
		end
	end)
end
