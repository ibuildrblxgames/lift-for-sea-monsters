--!nonstrict
-- Econ12Verify.Odds: "luck, size and mutation odds unchanged". The candidate's LuckyOdds, CatchMath
-- and Config against the modules of ServerStorage.PreEconomyBackup (the live game before phase 12):
-- tier pools, the Perfect window, the 100x slam, Royal Feast x2, the size / mutation weights, ids.
-- (phase 17, SERVER job) REWRITTEN where the kit changed the catch on purpose:
--   O1  a pool is now SIX EQUALLY LIKELY SPECIES plus its own rarity table. What must not have
--       changed is the RARITY odds: the rarity table of every pool is compared with the tier odds
--       of the pre-economy pool (it was: the whole pool, where a creature was its tier), and the
--       rarity draw gives the same tier for the same U (it was: LuckyOdds.TierFor / Roll, removed).
--   O2  sizes and mutations are drawn by the kit's Income tables (CatchMath.rollSize / rollMutation
--       are removed): every one of the 10,000 tickets gives the variant the old roll gave.
--   O3  BaitCatalog: `uses` is gone and `permanent` is new, on purpose.
--   O4  Royal Feast is switched through the Market remote; an AUTO lift with a bait on the chain
--       rolls at the base alone (phase 16 had: base + the bait's bonus, one portion).
return function(ctx)
	local T, K, X, M = ctx.T, ctx.K, ctx.X, ctx.M
	local H = ctx.H
	local backup = ctx.backup
	if not (backup and backup:FindFirstChild("ReplicatedStorage_Ocean") and backup:FindFirstChild("ServerScriptService_Ocean")) then
		T.case("O0 ServerStorage.PreEconomyBackup is there", function()
			T.fail("PreEconomyBackup (ReplicatedStorage_Ocean / ServerScriptService_Ocean) is missing: the odds comparison cannot run")
		end)
		return
	end
	local oldFolder = H.sandbox(backup.ServerScriptService_Ocean, backup.ReplicatedStorage_Ocean)
	local newFolder = H.sandbox(ctx.server, ctx.shared)
	local function both(name)
		local okA, a = pcall(function()
			return require(oldFolder[name])
		end)
		local okB, b = pcall(function()
			return require(newFolder[name])
		end)
		return okA and a or nil, okB and b or nil, (okA and "" or tostring(a)) .. (okB and "" or tostring(b))
	end
	local OldOdds, NewOdds, e1 = both("LuckyOdds")
	local OldMath, NewMath, e2 = both("CatchMath")
	local OldConfig, NewConfig, e3 = both("Config")

	local function same(a, b, label, limit)
		local diffs = {}
		K.deepEqual(a, b, "", diffs, limit or 8)
		T.ok(#diffs == 0, label, table.concat(diffs, "; "))
		return #diffs == 0
	end

	-- the rarity odds of a phase 17 pool against the tier odds of a pre-economy pool (same zone, same luck)
	local function rarityLike(old, new, label)
		-- (phase 20) six species, or nine (the six in the old order, then the three of Expansion 01) with the expansion on
		local nsp = (NewOdds and type(NewOdds.expansionEnabled) == "function" and NewOdds.expansionEnabled()) and 9 or 6
		local ok = type(new) == "table" and type(new.rarity) == "table" and #new.outcomes == nsp and new.total == nsp and #new.rarity.outcomes == 6 and new.multiplier == old.multiplier
		local why = ok and "" or "shape / multiplier"
		if ok then
			local sum = 0
			for i = 1, 6 do
				local row, was = new.rarity.outcomes[i], old.outcomes[i]
				sum += row.weight
				if math.abs(row.percent - was.percent) > 1e-9 or row.tier ~= OldOdds.tiers[i] or row.weight % 1 ~= 0 then
					ok, why = false, "rarity " .. i .. ": " .. tostring(row.percent) .. " % (was " .. tostring(was.percent) .. " %)"
				end
				-- the six creatures of the zone, in the old order, now equally likely
				if new.outcomes[i].id ~= was.id or new.outcomes[i].weight ~= 1 then
					ok, why = false, "species " .. i
				end
			end
			if sum ~= new.rarity.total then
				ok, why = false, "the rarity tickets do not add up"
			end
		end
		T.ok(ok, label, why)
		return ok
	end

	T.case("O1 (phase 17) LuckyOdds: the RARITY odds of every pool of every zone = the pre-economy tier odds (weights 66000 / 24000 / 8000 / 1800 / 199 / 1, luck on Rare and better); the species draw is six equally likely creatures of the zone; the rarity draw gives the same tier for the same U; constants, the Cosmic Pearl and the Mini Buddies = PreEconomyBackup", function()
		if not T.ok(OldOdds ~= nil and NewOdds ~= nil, "both LuckyOdds load", e1) then
			return
		end
		for i, weight in ipairs(X.tierWeights) do
			T.eq(NewOdds.base[i], weight, "tier weight " .. i .. " (Economy.json)")
			T.eq(OldOdds.base[i], weight, "old tier weight " .. i)
		end
		for _, key in ipairs({ "BOOST", "BOOST_CAP", "CAP", "PERFECT", "BASE", "AURORA", "FEAST", "stages" }) do
			T.eq(NewOdds[key], OldOdds[key], "LuckyOdds." .. key)
		end
		T.eq(NewOdds.BOOST, 100, "the paid slam is 100x")
		T.eq(NewOdds.FEAST, 2, "Royal Feast is x2")
		T.eq(NewOdds.PERFECT, 1.5, "Perfect is x1.5")
		T.eq(NewOdds.BASE, 2, "base luck 2")
		T.eq(NewOdds.AURORA, 5, "Aurora Pearl luck 5")
		same(OldOdds.tiers, NewOdds.tiers, "tier names")
		T.ok(NewOdds.Roll == nil and NewOdds.TierFor == nil, "the old one-draw roll (Roll / TierFor) is gone")
		local lucks = { 1, 2, 3, 4, 4.5, 5, 6, 7.5, 10, 15, 24, 27, 36, 40.5, 48, 54, 81, 100 }
		for stage = 1, 12 do
			for _, luck in ipairs(lucks) do
				rarityLike(OldOdds.Pool(stage, luck), NewOdds.Pool(stage, luck), "Pool(" .. stage .. ", " .. luck .. "): rarity odds as before, six equal species")
			end
			for _, base in ipairs({ 2, 5 }) do
				for bonus = 0, 22 do
					for _, perfect in ipairs({ false, true }) do
						for _, feast in ipairs({ false, true }) do
							local a, b = OldOdds.Bait(stage, base, bonus, perfect, feast), NewOdds.Bait(stage, base, bonus, perfect, feast)
							local want = (base + bonus) * (perfect and 1.5 or 1) * (feast and 2 or 1)
							if b.multiplier == want and a.multiplier == want and b.total == ((type(NewOdds.expansionEnabled) == "function" and NewOdds.expansionEnabled()) and 9 or 6) and b.rarity.total == 180000 + 20000 * want and b.rarity.outcomes[6].weight == 2 * want and b.outcomes[3].id == a.outcomes[3].id and math.abs(b.rarity.outcomes[6].percent - a.outcomes[6].percent) < 1e-9 and math.abs(b.rarity.outcomes[1].percent - a.outcomes[1].percent) < 1e-9 then
								T.pass()
							else
								T.fail(string.format("Bait(%d, %d, %d, %s, %s): luck (base + bonus) x Perfect x Feast = %s", stage, base, bonus, tostring(perfect), tostring(feast), tostring(want)), "old " .. tostring(a.multiplier) .. ", new " .. tostring(b.multiplier))
							end
						end
					end
				end
			end
			for _, normal in ipairs({ 2, 5 }) do
				for _, perfect in ipairs({ false, true }) do
					rarityLike(OldOdds.Slam(stage, normal, perfect, false), NewOdds.Slam(stage, normal, perfect, false), "Slam(" .. stage .. ", " .. normal .. ", " .. tostring(perfect) .. ", false)")
					local boosted = NewOdds.Slam(stage, normal, perfect, true)
					T.ok(boosted.multiplier == 100 and boosted.boosted == true, "a 100x slam in zone " .. stage .. " is exactly 100 whatever the loadout (" .. normal .. ")", tostring(boosted.multiplier))
					rarityLike(OldOdds.Slam(stage, normal, perfect, true), boosted, "Slam(" .. stage .. ", " .. normal .. ", " .. tostring(perfect) .. ", true)")
				end
			end
			task.wait()
		end
		-- the rarity draw: the same tier for the same U (ticket = ceil(U x total) in the rarity table)
		local bad = 0
		for _, luck in ipairs(lucks) do
			local rarity = NewOdds.Pool(7, luck).rarity
			for k = 0, 2000 do
				local U = (k + 0.5) / 2001
				local was = OldOdds.TierFor(U, luck)
				if type(was) ~= "number" then
					was = table.find(OldOdds.tiers, was)
				end
				local row = NewOdds.Pick(rarity, math.clamp(math.ceil(U * rarity.total), 1, rarity.total))
				if row.tierIndex ~= was then
					bad += 1
				end
			end
		end
		T.eq(bad, 0, "the rarity ticket gives the tier the old TierFor gave for the same U at every luck value (" .. (#lucks * 2001) .. " draws)")
		-- the species draw: each of the six tickets is one creature, whatever the luck
		for stage = 1, 12 do
			local seen = {}
			for ticket = 1, 6 do
				local row = NewOdds.Pick(NewOdds.Pool(stage, 100), ticket)
				seen[row.id] = true
				T.eq(row.id, OldOdds.Pool(stage, 2).outcomes[ticket].id, "zone " .. stage .. ": species ticket " .. ticket .. " is the zone's creature " .. ticket)
			end
		end
		same(OldOdds.Pearl(), NewOdds.Pearl(), "the Cosmic Pearl pool (40 / 27 / 18 / 10 / 4 / 1)")
		same(OldOdds.minis, NewOdds.minis, "the Mini Buddies", 6)
		-- Bait.csv: Rare or better at base luck 2, with and without Royal Feast
		for i, row in ipairs(M.rarePlus) do
			local plain = NewOdds.RarePlus(NewOdds.Bait(i, 2, row[1], false, false))
			local feast = NewOdds.RarePlus(NewOdds.Bait(i, 2, row[1], false, true))
			T.eq(string.format("%.2f", plain), row[2], "Bait.csv Rare+ in zone " .. i .. " with +" .. row[1])
			T.eq(string.format("%.2f", feast), row[3], "Bait.csv Rare+ with Feast in zone " .. i)
		end
	end)

	T.case("O2 CatchMath: the Perfect window (every millisecond of the meter), timing luck, (phase 17: the kit's Income tables) size and mutation for all 10000 tickets, reveal times = PreEconomyBackup", function()
		if not T.ok(OldMath ~= nil and NewMath ~= nil and OldConfig ~= nil and NewConfig ~= nil, "both CatchMath / Config load", e2 .. e3) then
			return
		end
		same(OldConfig.tuning.meter, NewConfig.tuning.meter, "Config.tuning.meter (sweep, Perfect zone, maximum hold)")
		local maxMs = OldConfig.tuning.meter.maxMs
		local bad, perfect = 0, 0
		for held = -5, maxMs + 600 do
			local a, b = OldMath.isPerfect(held), NewMath.isPerfect(held)
			if a ~= b or OldMath.meterAt(held) ~= NewMath.meterAt(held) then
				bad += 1
			end
			if b then
				perfect += 1
			end
		end
		T.eq(bad, 0, "isPerfect / meterAt agree on every millisecond from -5 to " .. (maxMs + 600))
		T.ok(perfect > 0, "the Perfect window is " .. perfect .. " ms of the " .. maxMs .. " ms meter, as before")
		for _, held in ipairs({ 0.5, 550.25, 1150.5, 1e9, 0 / 0, "x" }) do
			T.eq(NewMath.isPerfect(held), OldMath.isPerfect(held), "isPerfect(" .. tostring(held) .. ")")
		end
		T.eq(NewMath.timingLuck(true), 1.5, "timing luck of a Perfect: 1.5")
		T.eq(NewMath.timingLuck(false), 1, "timing luck otherwise: 1")
		T.eq(NewMath.boostedLuck(2), 100, "boostedLuck(2) = 100")
		T.eq(NewMath.boostedLuck(48), 100, "boostedLuck(48) = 100")
		T.eq(NewMath.manualLuck(2, 0, false, true), 4, "Royal Feast doubles a bare manual slam: 4")
		T.eq(NewMath.manualLuck(5, 22, true, true), 81, "Aurora + Cosmic Starfruit + Perfect + Feast: 81")
		T.eq(NewMath.baseLuck(false), 2, "base luck 2")
		T.eq(NewMath.baseLuck(true), 5, "base luck 5 with the Aurora Pearl")
		T.eq(NewMath.depthLuck(123456), 1, "depth adds no luck")
		-- sizes and mutations: every ticket
		local sizes, mutations, differ = {}, {}, 0
		T.ok(NewMath.rollSize == nil and NewMath.rollMutation == nil and NewMath.rollTier == nil and NewMath.speciesForTier == nil, "the old rolls of CatchMath are gone (one resolve path)")
		local _, NewIncome = both("Income")
		local function pick(rows, ticket)
			for _, row in ipairs(rows) do
				ticket -= row.weight
				if ticket <= 0 then
					return row.name
				end
			end
			return nil
		end
		for k = 0, 9999 do
			local U = (k + 0.5) / 10000
			-- ticket k + 1 of the kit's 10,000 against the old roll at the middle of that ticket
			local sa, sb = OldMath.rollSize(U), pick(NewIncome.sizes, k + 1)
			local ma, mb = OldMath.rollMutation(U), pick(NewIncome.mutations, k + 1)
			if sa ~= sb or ma ~= mb then
				differ += 1
			end
			sizes[sb] = (sizes[sb] or 0) + 1
			mutations[mb] = (mutations[mb] or 0) + 1
		end
		T.eq(differ, 0, "Income.sizes / Income.mutations give for each of the 10000 tickets the variant the old rollSize / rollMutation gave")
		for _, row in ipairs(X.sizes) do
			T.eq(sizes[row[1]], row[2], "size " .. row[1] .. ": " .. row[2] .. " of 10000 tickets")
		end
		for _, row in ipairs(X.mutations) do
			T.eq(mutations[row[1]], row[2], "mutation " .. row[1] .. ": " .. row[2] .. " of 10000 tickets")
		end
		same(OldConfig.tuning.sizes, NewConfig.tuning.sizes, "Config.tuning.sizes")
		same(OldConfig.tuning.mutations, NewConfig.tuning.mutations, "Config.tuning.mutations")
		same(OldMath.variantOdds(), NewMath.variantOdds(), "CatchMath.variantOdds()")
		same(OldMath.variantTable(), NewMath.variantTable(), "CatchMath.variantTable()")
		for tier = 1, 6 do
			T.eq(NewMath.revealTime(tier, false), OldMath.revealTime(tier, false), "revealTime(" .. tier .. ") (no timing change)")
		end
		T.eq(NewMath.revealTime(1, true), OldMath.revealTime(1, true), "quick revealTime")
		for _, strength in ipairs({ 0, 1, 4, 5, 25, 74999, 250000, 1600000 }) do
			T.eq(NewMath.landingDepth(strength), OldMath.landingDepth(strength), "landingDepth(" .. strength .. ")")
		end
		T.eq(NewMath.landingDepth(250000), 500000, "landingDepth(250000) = 500,000 m")
		for _, luck in ipairs({ 1, 2, 3, 4.5, 81, 100 }) do
			same(OldMath.tierOdds(luck), NewMath.tierOdds(luck), "tierOdds(" .. luck .. ")")
			for stage = 1, 12 do
				-- (phase 17) CatchMath.odds is the pool a catch is rolled in: its rarity odds are the old tier odds
				rarityLike(OldOdds.Pool(stage, luck), NewMath.odds(stage, luck), "odds(" .. stage .. ", " .. luck .. "): rarity odds as before")
			end
		end
	end)

	T.case("O3 Config: luck, timing, zones, creatures, slots, product and pass ids are untouched (only economy numbers may differ); RoyalFeast.passId is the owner's pass (2121419702 since phase 18, 0 before); the remote list only grows", function()
		if not T.ok(OldConfig ~= nil and NewConfig ~= nil, "both Config load", e3) then
			return
		end
		local a, b = OldConfig.tuning, NewConfig.tuning
		for _, key in ipairs({ "tierWeights", "tierNames", "meter", "boost", "luckCap", "luck", "sizes", "mutations", "miniBuddies", "timing", "slots", "releaseSeconds", "metersPerStrength", "minDepth", "nearMissMeters", "strengthPerLift", "startStrength", "startCoins", "monetization" }) do
			same(a[key], b[key], "Config.tuning." .. key .. " is unchanged")
		end
		for i, zone in ipairs(a.zones) do
			local other = b.zones[i] or {}
			T.ok(zone.id == other.id and zone.name == other.name and zone.depth == other.depth and zone.playable == other.playable, "zone " .. i .. " id / name / depth")
			T.eq(zone.depth, X.zoneDepth[i], "zone " .. i .. " depth (kit)")
		end
		T.eq(#b.zones, 12, "12 zones")
		local count = 0
		for id, rec in pairs(OldConfig.species) do
			count += 1
			local other = NewConfig.species[id]
			T.ok(other ~= nil and other.name == rec.name and other.tier == rec.tier and other.number == rec.number and other.zone == rec.zone, "creature " .. id .. ": name, tier, number, zone unchanged")
		end
		T.eq(count, 72, "72 creatures")
		-- the whole tuning table: what differs (information for the report)
		local diffs = {}
		K.deepEqual(a, b, "tuning", diffs, 60)
		T.note("O3 Config.tuning paths that differ from PreEconomyBackup (" .. #diffs .. (#diffs >= 60 and "+" or "") .. "): " .. (#diffs == 0 and "none" or table.concat(diffs, "; ")))
		local oldProducts, newProducts = both("LuckyProducts")
		same(oldProducts, newProducts, "LuckyProducts (product ids and prices) unchanged", 10)
		local oldFeast, newFeast = both("RoyalFeast")
		if T.ok(type(newFeast) == "table", "RoyalFeast loads") then
			T.eq(newFeast.passId, 2121419702, "RoyalFeast.passId is the owner's pass 2121419702 (phase 18; 0 until then)")
			local diffs2 = {}
			for k, v in pairs(oldFeast) do
				if k ~= "passId" and type(v) ~= "function" and type(v) ~= "table" and newFeast[k] ~= v then
					table.insert(diffs2, tostring(k))
				end
			end
			T.ok(#diffs2 == 0, "RoyalFeast's plain fields are unchanged", table.concat(diffs2, ", "))
		end
		local oldRemotes, newRemotes = both("Remotes")
		if T.ok(type(oldRemotes) == "table" and type(newRemotes) == "table", "Remotes load") then
			for _, name in ipairs(oldRemotes.names) do
				T.ok(table.find(newRemotes.names, name) ~= nil, "remote " .. name .. " still exists")
			end
			if #newRemotes.names ~= #oldRemotes.names then
				T.note("O3 the remote list changed length: " .. #oldRemotes.names .. " -> " .. #newRemotes.names)
			end
		end
		local oldFoods, newFoods = both("BaitCatalog")
		if type(oldFoods) == "table" and type(newFoods) == "table" then
			local diffs3 = {}
			K.deepEqual(oldFoods, newFoods, "BaitCatalog", diffs3, 40)
			local other = {}
			for _, d in ipairs(diffs3) do
				-- (phase 17) a bait is permanent: `uses` is gone, `permanent` is new
				if not string.find(string.lower(d), "price") and not string.find(string.lower(d), "cost") and not string.find(d, "uses") and not string.find(d, "permanent") then
					table.insert(other, d)
				end
			end
			T.ok(#other == 0, "BaitCatalog: nothing but prices, `uses` (gone) and `permanent` (new) differs (ids, names, bonuses, depths)", table.concat(other, "; "))
			for i, food in ipairs(newFoods) do
				T.ok(food.permanent == true and food.uses == nil, "bait " .. i .. " is permanent, no pack size")
			end
		end
	end)

	T.case("O4 through the remotes: Royal Feast doubles manual slams only; a Perfect is x1.5; a 100x slam is exactly 100; (phase 17) AUTO is the base alone, with or without a bait on the chain, never Feast or Perfect", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		w.U = 0.5
		local function lift(seq, hold, options)
			w.fire("Begin", p, seq, options)
			w.wait(hold)
			w.fire("Release", p, seq, hold * 1000 + 50, false)
			local r = w.last("Result", p)
			if r == nil or r.seq ~= seq then
				error("no Result for lift " .. seq .. " (Denied " .. tostring(w.denied(p)) .. ")", 0)
			end
			w.decide(p, "Release")
			return r
		end
		local plain = lift(2, 0.5)
		T.eq(plain.luck, 2, "a bare manual slam: luck 2")
		T.eq(plain.perfect, false, "0.5 s is not a Perfect")
		local perfect = lift(3, 1.1)
		T.eq(perfect.perfect, true, "1.1 s is a Perfect (as in the live game)")
		T.eq(perfect.luck, 3, "Perfect: luck 3")
		w.fire("Preview", p, "feastOwned", true)
		local feastOn = w.market(p, "setFeast", true)
		T.ok(feastOn ~= nil and feastOn.feastEnabled == true and feastOn.hasFeast == true, "Royal Feast switched on through the Market remote")
		local feast = lift(4, 0.5)
		T.eq(feast.feast, true, "Royal Feast applies to a manual slam")
		T.eq(feast.luck, 4, "Royal Feast: luck 4 (x2)")
		local both2 = lift(5, 1.1)
		T.eq(both2.luck, 6, "Royal Feast + Perfect: luck 6")
		local auto = lift(6, 0.45, { auto = true })
		T.eq(auto.luck, 2, "AUTO with Royal Feast on: still the base 2")
		T.eq(auto.feast, false, "AUTO: no Feast")
		-- (phase 17) a bait on the chain: AUTO stays at the base, the bait stays where it is
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 3 })
		T.ok(w.market(p, "equip", "bread_bite") ~= nil, "Bread Bite equipped through the Market remote")
		local fed = lift(60, 1.1, { auto = true })
		T.eq(fed.luck, 2, "AUTO with Bread Bite, Royal Feast on, released in the Perfect window: still the base 2")
		T.ok(fed.feast == false and fed.perfect == false and fed.baitId == nil and fed.lureId == "bread_bite" and fed.portionsLeft == nil, "AUTO with a bait: no bonus, no Feast, no Perfect, nothing used; the bait is shown on the chain")
		local hand = lift(61, 1.1)
		T.eq(hand.luck, 9, "the same loadout by hand on a Perfect: (2 + 1) x 1.5 x 2")
		T.ok(hand.baitId == "bread_bite" and w.LiftService.getProfile(p).bait.equipped == "bread_bite", "and the bait is still equipped after it")
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 0 })
		w.fire("Preview", p, "aurora", true)
		w.fire("Preview", p, "charges", 1)
		local slam = lift(70, 0.5, { boosted = true })
		T.eq(slam.luck, 100, "a 100x slam with Aurora and Feast: exactly 100")
		T.eq(slam.feast, false, "100x: no Feast")
		T.ok(math.abs(slam.chance - w.CatchMath.tierOdds(100)[slam.tier]) < 1e-12, "its chance is the luck-100 pool's")
	end)

	oldFolder:Destroy()
	newFolder:Destroy()
end
