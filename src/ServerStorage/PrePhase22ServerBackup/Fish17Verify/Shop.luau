--!nonstrict
-- Fish17Verify.Shop: acceptance check 1 of Claude-Handoff.md (permanent bait: one cash tap buys and
-- equips) end to end through the sandboxed world's Market RemoteFunction (decision 4), and the
-- retired old shop path. Prices and bonuses are the Python table (Pools.json), never the module's.
return function(ctx)
	local T, K, D = ctx.T, ctx.K, ctx.D
	-- (phase 18, SERVER job) the game's own Royal Feast is on sale now (pass id 2121419702): the
	-- "pass id 0" behaviour is checked in a world with a zero-id stand-in (options.feast)
	local NO_FEAST = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = 0, targetRobux = 599, multiplier = 2 }
	local BAIT = {}
	for i, zone in ipairs(D.zones) do
		BAIT[zone[3]] = { index = i, id = zone[3], name = zone[4], price = zone[5], bonus = zone[6], depth = zone[2] }
	end
	ctx.BAIT = BAIT

	local function ownedList(owned)
		local list = {}
		for id, v in pairs(type(owned) == "table" and owned or {}) do
			if v == true then
				table.insert(list, id)
			else
				table.insert(list, id .. "=" .. tostring(v))
			end
		end
		table.sort(list)
		return table.concat(list, ",")
	end
	ctx.ownedList = ownedList

	-- read the public shop state and compare it with what we expect
	local function expectState(w, p, label, cash, equipped, owned)
		local state, why = K.market(w, p, "read")
		if not T.ok(type(state) == "table", label .. ": Market read answers with the state", "nil, " .. tostring(why)) then
			return nil
		end
		if cash ~= nil then
			T.eq(state.cash, cash, label .. ": state.cash")
		end
		if equipped ~= "?" then
			T.eq(state.equipped, equipped, label .. ": state.equipped")
		end
		T.eq(ownedList(state.owned), owned, label .. ": state.owned")
		local snap = w.snap(p)
		if T.ok(type(snap.bait) == "table", label .. ": snapshot.bait is a table") then
			T.eq(snap.bait.version, 2, label .. ": snapshot.bait.version")
			if equipped ~= "?" then
				T.eq(snap.bait.equipped, equipped, label .. ": snapshot.bait.equipped")
			end
			T.eq(ownedList(snap.bait.owned), owned, label .. ": snapshot.bait.owned")
		end
		if cash ~= nil then
			T.eq(snap.coins, cash, label .. ": the wallet (snapshot.coins)")
		end
		return state, snap
	end
	ctx.expectState = expectState

	T.case("S1 acceptance 1: buy Kelp Roll once (one tap buys AND equips, $200,000 once); duplicate taps; an unaffordable purchase; a locked item; a stale displayed price; another purchase; a free switch back; the current selection is a no-op; a bait that is not owned cannot be equipped; no modal, no quote, no prompt, no second debit", function()
		local w = K.open(ctx, { pier = true, feast = NO_FEAST })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "landed", 200)
		w.fire("Preview", p, "coins", "1000000")
		w.clear()
		local state = expectState(w, p, "before", "1000000", nil, "")
		if state then
			T.eq(state.bestLandedMeters, 200, "state.bestLandedMeters")
			T.eq(type(state.eligible), "boolean", "state.eligible is a boolean")
			T.eq(state.feastConfigured, false, "state.feastConfigured is false (pass id 0)")
			T.eq(state.canPromptFeast, false, "state.canPromptFeast is false")
			T.eq(state.passId, nil, "no pass id is sent while the offer is disabled")
		end
		-- one tap
		local bought, why = K.market(w, p, "buy", "kelp_roll", "200000")
		if T.ok(type(bought) == "table", "buy kelp_roll at its displayed price answers with the new state", "nil, " .. tostring(why)) then
			T.eq(bought.cash, "800000", "the answer's cash: $200,000 debited")
			T.eq(bought.equipped, "kelp_roll", "the answer: equipped at once")
			T.eq(bought.owned and bought.owned.kelp_roll, true, "the answer: owned")
		end
		expectState(w, p, "after one tap", "800000", "kelp_roll", "kelp_roll")
		-- duplicate taps
		for i = 1, 4 do
			K.market(w, p, "buy", "kelp_roll", "200000")
		end
		expectState(w, p, "after four more taps", "800000", "kelp_roll", "kelp_roll")
		-- the current selection is a no-op
		K.market(w, p, "equip", "kelp_roll")
		expectState(w, p, "equip the current bait", "800000", "kelp_roll", "kelp_roll")
		-- unaffordable: Glow Rings ($48,000,000) unlocked at 500 m
		w.fire("Preview", p, "landed", 500)
		local no, reason = K.market(w, p, "buy", "glow_rings", "48000000")
		T.ok(no == nil and reason ~= nil, "an unaffordable purchase is rejected with a reason", K.show(reason))
		expectState(w, p, "after the unaffordable tap", "800000", "kelp_roll", "kelp_roll")
		-- locked: Lantern Roe needs 1,000 m, the wallet could pay
		w.fire("Preview", p, "coins", "50000000000")
		no, reason = K.market(w, p, "buy", "lantern_roe", "38400000000")
		T.ok(no == nil and reason ~= nil, "a locked item is rejected with a reason", K.show(reason))
		expectState(w, p, "after the locked tap", "50000000000", "kelp_roll", "kelp_roll")
		no = K.market(w, p, "equip", "lantern_roe")
		T.eq(no, nil, "a bait that is not owned cannot be equipped")
		expectState(w, p, "after equipping a bait that is not owned", "50000000000", "kelp_roll", "kelp_roll")
		-- a stale displayed price, an unknown id, an unknown operation
		w.fire("Preview", p, "coins", "800000")
		no, reason = K.market(w, p, "buy", "reef_shrimp", "1599")
		T.ok(no == nil, "a displayed price that is not the catalog price is rejected", K.show(reason))
		no = K.market(w, p, "buy", "reef_shrimp")
		T.eq(no, nil, "a buy without the displayed price is rejected")
		no = K.market(w, p, "buy", "golden_worm", "1")
		T.eq(no, nil, "an unknown bait is rejected")
		no = K.market(w, p, "gift", "reef_shrimp", "1600")
		T.eq(no, nil, "an unknown operation is rejected")
		no = K.market(w, p, "buy", "royal_feast", "0")
		T.eq(no, nil, "Royal Feast cannot be bought with cash")
		expectState(w, p, "after the invalid taps", "800000", "kelp_roll", "kelp_roll")
		-- another purchase
		bought, why = K.market(w, p, "buy", "reef_shrimp", "1600")
		T.ok(type(bought) == "table" and bought.equipped == "reef_shrimp" and bought.cash == "798400", "another purchase: Reef Shrimp bought and equipped for $1,600", bought and (K.show(bought.equipped) .. " " .. K.show(bought.cash)) or ("nil, " .. tostring(why)))
		expectState(w, p, "after Reef Shrimp", "798400", "reef_shrimp", "kelp_roll,reef_shrimp")
		-- a free switch back
		local switched = K.market(w, p, "equip", "kelp_roll")
		T.ok(type(switched) == "table" and switched.equipped == "kelp_roll" and switched.cash == "798400", "the switch back to Kelp Roll is free", switched and (K.show(switched.equipped) .. " " .. K.show(switched.cash)) or "nil")
		expectState(w, p, "after the switch back", "798400", "kelp_roll", "kelp_roll,reef_shrimp")
		-- a stale Buy on an owned item costs nothing and only equips
		K.market(w, p, "buy", "reef_shrimp", "1600")
		local after = expectState(w, p, "a Buy tap on an owned bait", "798400", "?", "kelp_roll,reef_shrimp")
		T.ok(after ~= nil and after.equipped == "reef_shrimp", "a Buy tap on an owned bait costs nothing and equips it (the kit: 'a stale Buy on an owned item costs zero')", after and K.show(after.equipped) or "nil")
		-- nothing else happened: no quote, no purchase prompt, no modal payload
		T.eq(w.count("BaitOffer", p), 0, "no BaitOffer (the old quote / odds panel) was ever sent")
		T.eq(#w.prompts, 0, "no purchase prompt")
		local profile = w.LiftService.getProfile(p)
		T.eq(profile.coins, "798400", "the saved wallet: two debits in all ($200,000 + $1,600)")
	end)

	T.case("S2 acceptance 1: all 12 baits, each for its exact price at its unlock metre (one metre short = locked, one dollar short = unaffordable): buys, equips, leaves $0; state.items = the 12 catalog rows, Permanent, no quantities", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local B = w.Cash.BigCash
		local owned = {}
		local state = K.market(w, p, "read")
		local items = type(state) == "table" and state.items or nil
		if T.ok(type(items) == "table" and #items == 12, "state.items has the 12 baits", items and tostring(#items) or "missing") then
			for i, zone in ipairs(D.zones) do
				local item = items[i]
				T.eq(item.id, zone[3], "item " .. i .. " id")
				T.eq(item.name, zone[4], "item " .. i .. " name")
				T.eq(item.price, zone[5], "item " .. i .. " price")
				T.eq(item.bonus, zone[6], "item " .. i .. " bonus")
				T.eq(item.depth, zone[2], "item " .. i .. " unlock metre")
				T.ok(item.permanent == true, "item " .. i .. " says permanent", K.show(item.permanent))
				T.ok(item.uses == nil and item.stock == nil and item.portions == nil and item.count == nil and item.left == nil, "item " .. i .. ": no uses / stock / portions", K.show(item.uses) .. " " .. K.show(item.stock) .. " " .. K.show(item.portions))
			end
		end
		for i, zone in ipairs(D.zones) do
			local id, price, depth = zone[3], zone[5], zone[2]
			-- one metre short
			if depth > 0 then
				w.fire("Preview", p, "landed", depth - 1)
				w.fire("Preview", p, "coins", price)
				T.eq(K.market(w, p, "buy", id, price), nil, id .. ": locked one metre short of " .. depth .. " m")
				T.eq(w.snap(p).coins, price, id .. ": locked = no debit")
			end
			w.fire("Preview", p, "landed", depth)
			-- one dollar short
			w.fire("Preview", p, "coins", B.sub(price, "1"))
			T.eq(K.market(w, p, "buy", id, price), nil, id .. ": one dollar short is rejected")
			T.eq(w.snap(p).coins, B.sub(price, "1"), id .. ": unaffordable = no debit")
			-- exact
			w.fire("Preview", p, "coins", price)
			local got, why = K.market(w, p, "buy", id, price)
			table.insert(owned, id)
			table.sort(owned)
			if T.ok(type(got) == "table", id .. ": bought for its exact price", "nil, " .. tostring(why)) then
				T.eq(got.cash, "0", id .. ": the exact price leaves $0")
				T.eq(got.equipped, id, id .. ": equipped by the same tap")
				T.eq(ctx.ownedList(got.owned), table.concat(owned, ","), id .. ": owned so far")
			end
			local snap = w.snap(p)
			T.eq(snap.luck and snap.luck.bonus, zone[6], id .. ": snapshot.luck.bonus")
			T.eq(snap.luck and snap.luck.normal, 2 + zone[6], id .. ": snapshot.luck.normal = 2 + bonus")
			T.eq(snap.luck and snap.luck.perfect, (2 + zone[6]) * 1.5, id .. ": snapshot.luck.perfect")
			T.eq(snap.luck and snap.luck.auto, 2, id .. ": snapshot.luck.auto = the base (decision 2)")
			T.eq(snap.luck and snap.luck.boosted, 100, id .. ": snapshot.luck.boosted = 100")
		end
		-- every owned bait is a free switch
		for i = 12, 1, -1 do
			local id = D.zones[i][3]
			local got = K.market(w, p, "equip", id)
			T.ok(type(got) == "table" and got.equipped == id and got.cash == "0", "free switch to " .. id)
		end
	end)

	T.case("S3 acceptance 1: 20 slams with Cosmic Starfruit (manual, Perfect, AUTO and 100x mixed in): still owned and equipped, no counter anywhere, no cash debit, nothing consumed; the Result names the lure", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		local profile = w.LiftService.getProfile(p)
		local price = BAIT.cosmic_starfruit.price
		w.fire("Preview", p, "strength", 250000)
		w.fire("Preview", p, "landed", 500000)
		w.fire("Preview", p, "coins", price)
		local got, why = K.market(w, p, "buy", "cosmic_starfruit", price)
		T.ok(type(got) == "table" and got.equipped == "cosmic_starfruit" and got.cash == "0", "Cosmic Starfruit bought and equipped", got and K.show(got.cash) or ("nil, " .. tostring(why)))
		w.fire("Preview", p, "charges", 3)
		local B = w.Cash.BigCash
		local wallet = w.snap(p).coins
		local manual = 0
		for i = 1, 20 do
			local options = {}
			if i == 7 or i == 14 then
				options.auto = true
			elseif i == 10 then
				options.boosted = true
			elseif i % 3 == 0 then
				options.hold = 1.1
			end
			w.U = (i * 37 % 100) / 100 + 0.005
			local r = K.catch(w, p, options)
			local label = "slam " .. i
			T.eq(r.lureId, "cosmic_starfruit", label .. ": Result.lureId = the bait on the chain")
			if options.auto then
				T.eq(r.baitId, nil, label .. " (AUTO): no bait bonus")
				T.eq(r.luck, 2, label .. " (AUTO): base luck 2")
			elseif options.boosted then
				T.eq(r.baitId, nil, label .. " (100x): no bait bonus")
				T.eq(r.luck, 100, label .. " (100x): exactly 100")
			else
				manual += 1
				T.eq(r.baitId, "cosmic_starfruit", label .. ": Result.baitId")
				T.eq(r.luck, (2 + 22) * (options.hold and 1.5 or 1), label .. ": luck = (2 + 22)" .. (options.hold and " x 1.5" or ""))
			end
			T.eq(r.portionsLeft, nil, label .. ": no portionsLeft")
			T.eq(r.zoneIndex, 12, label .. ": a Cosmic Ocean catch")
			w.decide(p, "Release")
			local snap = w.snap(p)
			T.eq(snap.bait and snap.bait.equipped, "cosmic_starfruit", label .. ": still equipped")
			T.eq(snap.bait and snap.bait.owned and snap.bait.owned.cosmic_starfruit, true, label .. ": still owned")
			T.ok(B.compare(snap.coins, wallet) >= 0, label .. ": the wallet never goes down", K.show(snap.coins))
			wallet = snap.coins
			local bag = profile.bait or profile.Bait
			T.ok(type(bag) == "table" and bag.stock == nil, label .. ": the saved bag has no stock table")
		end
		T.eq(manual, 17, "17 manual slams, 2 AUTO, 1 100x")
		local state = K.market(w, p, "read")
		T.ok(type(state) == "table" and state.equipped == "cosmic_starfruit" and state.owned.cosmic_starfruit == true, "after 20 slams the shop still says Equipped")
		-- no counter in any payload the client reads
		local snap = w.snap(p)
		local function counters(value, path, found, depth)
			if type(value) ~= "table" or depth > 4 then
				return
			end
			for k, v in pairs(value) do
				if k == "stock" or k == "portions" or k == "portionsLeft" or k == "uses" or k == "unitsAfter" or k == "left" then
					table.insert(found, path .. "." .. tostring(k))
				end
				counters(v, path .. "." .. tostring(k), found, depth + 1)
			end
		end
		local found = {}
		counters(snap.bait, "snapshot.bait", found, 0)
		counters(snap.baitShop, "snapshot.baitShop", found, 0)
		counters(state, "Market state", found, 0)
		T.ok(#found == 0, "no stock / portions / uses field in snapshot.bait, snapshot.baitShop or the Market state", table.concat(found, ", "))
		T.eq(w.count("BaitOffer", p), 0, "no BaitOffer during 20 slams")
	end)

	T.case("S4 acceptance 1: rejoin. Ownership, the selection and the wallet are saved with the purchase and shown again by a new server; the stored bag is version 2 with owned / equipped / feast / lastPurchase and no stock", function()
		local w = K.open(ctx, { store = "memory", pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "landed", 200)
		w.fire("Preview", p, "coins", "1000000")
		K.market(w, p, "buy", "kelp_roll", "200000")
		K.market(w, p, "buy", "reef_shrimp", "1600")
		K.market(w, p, "buy", "bread_bite", "40")
		K.market(w, p, "equip", "kelp_roll")
		ctx.expectState(w, p, "before leaving", "798360", "kelp_roll", "bread_bite,kelp_roll,reef_shrimp")
		w.leave(p)
		local doc = w.backend.docs.u_41
		if T.ok(type(doc) == "table" and type(doc.data) == "table", "a stored document") then
			T.eq(doc.data.coins, "798360", "stored wallet")
			local bag = doc.data.bait or doc.data.Bait
			if T.ok(type(bag) == "table", "stored bait bag") then
				T.eq(bag.version, 2, "stored bag.version")
				T.eq(bag.equipped, "kelp_roll", "stored bag.equipped")
				T.eq(ctx.ownedList(bag.owned), "bread_bite,kelp_roll,reef_shrimp", "stored bag.owned")
				T.eq(bag.stock, nil, "stored bag has no stock")
				T.eq(bag.feast, false, "stored bag.feast")
				T.ok(type(bag.lastPurchase) == "table" and bag.lastPurchase.id == "bread_bite" and bag.lastPurchase.permanent == true and bag.lastPurchase.cost == "40", "stored bag.lastPurchase = the last committed purchase (id, permanent, cost)", bag.lastPurchase and (K.show(bag.lastPurchase.id) .. " " .. K.show(bag.lastPurchase.cost)) or "nil")
			end
			T.eq(doc.data.schema, 6, "profile.schema 6 (decision 5)")
			T.eq(doc.version, 6, "stored document version 6 (decision 5)")
		end
		local backend, leftAt = w.backend, w.time
		w.close()
		local w2 = K.open(ctx, { backend = backend, jobId = "job-2", pier = true })
		w2.time = leftAt + 3600
		local p2 = w2.join(41)
		ctx.expectState(w2, p2, "after the rejoin", "798360", "kelp_roll", "bread_bite,kelp_roll,reef_shrimp")
		local r = K.catch(w2, p2, {})
		T.eq(r.baitId, "kelp_roll", "the first slam after the rejoin uses the saved bait")
		T.eq(r.luck, 5, "luck 2 + 3")
		w2.decide(p2, "Release")
		local got = K.market(w2, p2, "equip", "reef_shrimp")
		T.ok(type(got) == "table" and got.equipped == "reef_shrimp" and got.cash ~= nil, "a free switch after the rejoin")
	end)

	T.case("S5 the old shop path is retired (decision 4): Shop baitQuote / baitBuy / baitEquip / feastSet answer with a Denied notice and never buy, equip or quote; no BaitOffer", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "landed", 200)
		w.fire("Preview", p, "coins", "1000000")
		K.market(w, p, "buy", "bread_bite", "40")
		w.clear()
		local cases = {
			{ "baitQuote", "kelp_roll" },
			{ "baitBuy", { id = "kelp_roll", key = "x" } },
			{ "baitBuy", "kelp_roll" },
			{ "baitEquip", "kelp_roll" },
			{ "baitEquip", nil },
			{ "feastSet", true },
		}
		for _, case in ipairs(cases) do
			local before = w.count("Notice", p, "Denied")
			w.fire("Shop", p, case[1], case[2])
			T.eq(w.count("Notice", p, "Denied"), before + 1, "Shop " .. case[1] .. " is answered with a Denied notice")
		end
		local quotes, empties = 0, 0
		for _, m in ipairs(w.sent) do
			if m.name == "BaitOffer" and m.player == p then
				if m.args[2] ~= nil then
					quotes += 1
				else
					empties += 1
				end
			end
		end
		T.eq(quotes, 0, "no BaitOffer carrying a quote")
		if empties > 0 then
			T.note("S5 (observation): the retired Shop baitQuote is answered with " .. empties .. " BaitOffer(id, nil) (no quote) besides the Denied notice, so an old client stops waiting; nothing is quoted or bought")
		end
		T.eq(w.count("Notice", p, "Bought"), 0, "no Bought notice")
		T.eq(w.count("Notice", p, "Equipped"), 0, "no Equipped notice")
		ctx.expectState(w, p, "after the retired actions", "999960", "bread_bite", "bread_bite")
	end)

	T.case("S6 a restricted player (paid random items restricted): the shop state says not eligible, cash bait cannot be bought or equipped (the kit's eligibility check), nothing is debited; a manual slam is the ordinary unboosted route", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		K.sellAll(w, p)
		w.fire("Preview", p, "landed", 200)
		w.fire("Preview", p, "coins", "1000000")
		K.market(w, p, "buy", "kelp_roll", "200000")
		w.policyMode = "block"
		w.fire("Preview", p, "eligible", nil)
		local state = K.market(w, p, "read")
		T.ok(state == nil or state.eligible == false, "restricted: the state says eligible = false (or no state)", state and K.show(state.eligible) or "nil")
		T.eq(K.market(w, p, "buy", "reef_shrimp", "1600"), nil, "restricted: a purchase is rejected")
		local snap = w.snap(p)
		T.eq(snap.coins, "800000", "restricted: no debit")
		local r = K.catch(w, p, {})
		T.eq(r.baitId, nil, "restricted: the manual slam gets no bait bonus")
		T.eq(r.luck, 2, "restricted: base luck")
		w.decide(p, "Release")
		w.policyMode = "allow"
		w.fire("Preview", p, "eligible", nil)
		r = K.catch(w, p, {})
		T.eq(r.baitId, "kelp_roll", "allowed again: the bait is still owned and equipped and counts")
		T.eq(r.luck, 5, "allowed again: luck 2 + 3")
	end)
end
