--!nonstrict
-- SERVER17 working tool (Edit mode only, NOT part of the game): the phase 17 integration cases (the
-- owner's Bait-and-Fish kit: PERMANENT BAIT and INDEPENDENT FISH RARITY), a child of ZCases. ZCases
-- calls the function below with its `cases` table and its helpers, so these run in the same H.run
-- as the others. Every case drives a fresh LiftService through its remotes exactly as a client
-- would: Begin / Release / Decision / Tank / Shop / Preview and THE bait shop, the RemoteFunction
-- `Market` (w.market(player, op, id, displayedPrice)).
-- The handoff's acceptance checks: 1 = case 70, 2 = case 75, 3 = case 72, 4 = case 73.
-- (They replace the retired cases 23 .. 29, 52, 53 and 60 .. 63 of the old Bait Shop / old odds.)
--   w.S / w.species      the species ticket 1..6 of the next catch(es)   } the harness' stand-in
--   w.R / w.rarities     the rarity (a tier index 1..6)                  } generator: see ZHarness
--   w.U                  ... or the rarity as a share of the tickets (0.5 = Common)
--   w.V / w.variants, w.Y / w.yieldTickets   size / mutation and the earnings roll
return function(cases, h)
	local open, ready, zeros, lastSetBait = h.open, h.ready, h.zeros, h.lastSetBait
	local KOI = "01-Sunstar-Koi"
	local CAT, STAG = "13-Jade-Whiskercat", "18-Wildtide-Stag"
	local NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
	local TIERS = { 66000, 24000, 8000, 1800, 199, 1 }
	local SIZES = { Standard = 8500, Large = 1250, Giant = 240, Colossal = 10 }
	local MUTATIONS = { Natural = 9600, Gilded = 300, Prismatic = 90, Celestial = 10 }
	local YIELDS = { [100] = 3000, [115] = 1800, [130] = 1200, [150] = 1200, [175] = 1000, [200] = 800, [250] = 500, [300] = 300, [400] = 200 }
	-- (phase 18) the game's own Royal Feast is ON SALE now (RoyalFeast.passId = 2121419702, the owner's
	-- pass): a case that needs the "not on sale" behaviour gives its world this zero-id stand-in
	local NO_FEAST = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = 0, targetRobux = 599, multiplier = 2 }
	local PRICES = { bread_bite = "40", reef_shrimp = "1600", kelp_roll = "200000", glow_rings = "48000000", cosmic_starfruit = "32" .. string.rep("0", 36) }

	-- Begin, hold, Release; returns the Result (`options`: { auto = true } | { boosted = true } | nil;
	-- hold 0.5 s = an ordinary release, 1.0 s = a Perfect)
	local function slam(w, p, seq, options, hold)
		hold = hold or 0.5
		if options then
			w.fire("Begin", p, seq, options)
		else
			w.fire("Begin", p, seq)
		end
		w.wait(hold)
		w.fire("Release", p, seq, hold * 1000 + 50, false)
		local result = w.last("Result", p)
		return result ~= nil and result.seq == seq and result or nil
	end
	local function count(t)
		local n = 0
		for _ in pairs(t) do
			n += 1
		end
		return n
	end
	-- sell the tutorial Koi so that the tank earns nothing and every wallet figure is exact
	local function empty(w, p)
		local snap = w.snap(p)
		w.fire("Tank", p, "sell", { slot = 1, uid = snap.slots[1].uid })
		w.fire("Preview", p, "coins", 0)
		return w.LiftService.getProfile(p)
	end
	local function close(a, b)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= 1e-12 * math.max(math.abs(a), math.abs(b))
	end

	cases["70 phase 17 / acceptance 1: THE bait shop (Market): buy Kelp Roll once (one tap buys and equips, exact debit), duplicate taps, unaffordable, locked, a wrong price, another purchase, a free switch back, a rejoin; 20 slams with Cosmic Starfruit and it is still equipped with no counter; no quote, no offer, no prompt, no second debit; the old Shop actions are Gone"] = function(t)
		local w = open(t, { store = "memory", pier = true, feast = NO_FEAST })
		local B = w.Cash.BigCash
		local p = ready(w, 41)
		local profile = empty(w, p)
		w.fire("Preview", p, "landed", 250) -- the Kelp Forest has been landed in
		w.fire("Preview", p, "coins", "200040")
		w.clear()

		-- the public state
		local read, why = w.market(p, "read")
		t.check(read ~= nil, "read: " .. tostring(why))
		t.equal(read.cash, "200040", "cash: the exact wallet, a digit string")
		t.equal(read.bestLandedMeters, 250, "bestLandedMeters")
		t.check(type(read.owned) == "table" and next(read.owned) == nil and read.equipped == nil, "nothing owned, nothing equipped")
		t.check(read.eligible == true and read.detailsReady == true, "eligible, the Details path is ready")
		t.check(read.feastEnabled == false and read.hasFeast == false and read.feastConfigured == false and read.canPromptFeast == false and read.passId == nil, "Royal Feast: not on sale (pass id 0)")
		t.equal(#read.items, 22, "the 22 items (phase 28)")
		for i, row in ipairs(read.items) do
			t.check(row.index == i and row.permanent == true and row.owned == false and row.equipped == false and type(row.price) == "string", "item row " .. i)
			t.check(row.stock == nil and row.uses == nil and row.portions == nil, "no counter on row " .. i)
			t.equal(row.unlocked, i <= 3, "unlocked by the 250 m record: " .. row.id)
		end
		t.check(read.stock == nil and read.uses == nil and read.portions == nil and read.profile == nil, "no quantity, no profile")

		-- ONE tap buys and equips Kelp Roll
		local bought = w.market(p, "buy", "kelp_roll", "200000")
		t.check(bought ~= nil and bought.owned.kelp_roll == true and bought.equipped == "kelp_roll" and bought.cash == "40", "one tap: owned, equipped, $200,000 debited")
		t.equal(profile.coins, "40", "the wallet")
		t.check(profile.bait.version == 2 and profile.bait.owned.kelp_roll == true and profile.bait.equipped == "kelp_roll" and profile.bait.stock == nil, "the saved bag: permanent ownership, no stock")
		t.check(profile.bait.lastPurchase.serial == 1 and profile.bait.lastPurchase.cost == "200000" and profile.bait.lastPurchase.permanent == true, "the committed purchase")
		t.equal(w.backend.docs.u_41.data.bait.owned.kelp_roll, true, "written to the store in the same transaction")
		t.equal(w.backend.docs.u_41.data.coins, "40", "... with its debit")
		local note = w.notice(p, "Bought")
		t.check(note ~= nil and note.kind == "bait" and note.id == "kelp_roll" and note.price == "200000" and note.permanent == true and note.uses == nil and note.stock == nil, "Notice Bought: permanent, no uses")
		t.equal(w.count("Notice", p, "Bought"), 1, "one Bought notice")
		t.equal(lastSetBait(w), 3, "the stall's shelf shows the bait on the chain")
		local snap = w.last("Snapshot", p)
		t.check(snap.bait.version == 2 and snap.bait.equipped == "kelp_roll" and snap.bait.owned.kelp_roll == true and snap.bait.feast == false, "snapshot.bait")
		t.check(snap.baitShop.equipped == "kelp_roll" and snap.baitShop.items[3].owned == true and snap.baitShop.items[3].equipped == true and snap.baitShop.portions == nil and snap.baitShop.items[3].stock == nil, "snapshot.baitShop: rows without stock")
		t.check(snap.luck.bonus == 3 and snap.luck.normal == 5 and snap.luck.perfect == 7.5 and snap.luck.auto == 2 and snap.luck.boosted == 100, "snapshot.luck: manual 2 + 3, AUTO the base")

		-- duplicate taps: nothing twice
		for tap = 1, 3 do
			local again = w.market(p, "buy", "kelp_roll", "200000")
			t.check(again ~= nil and again.cash == "40" and again.equipped == "kelp_roll", "duplicate tap " .. tap .. ": the same state")
		end
		t.equal(profile.coins, "40", "no second debit")
		t.check(profile.bait.lastPurchase.cost == "0" and profile.bait.lastPurchase.alreadyOwned == true, "an owned bait is bought for $0")
		t.equal(w.count("Notice", p, "Bought"), 1, "still one Bought notice")
		t.equal(w.backend.docs.u_41.data.coins, "40", "nor in the store")

		-- unaffordable, locked, a stale price, unknown things: no cash or loadout change
		local function refused(reason, ...)
			local before = w.Store.copy(profile.bait)
			local state, got = w.market(p, ...)
			t.check(state == nil and got == reason, "refused " .. reason .. ": got " .. tostring(got))
			t.equal(profile.coins, "40", reason .. ": the wallet")
			t.check(profile.bait.equipped == before.equipped and count(profile.bait.owned) == count(before.owned), reason .. ": the loadout")
		end
		refused("NotEnoughCoins", "buy", "reef_shrimp", "1600")
		refused("Locked", "buy", "glow_rings", "48000000")
		refused("Refresh", "buy", "bread_bite", "39")
		refused("Refresh", "buy", "bread_bite", 40)
		refused("Invalid", "buy", "worm", "40")
		refused("Invalid", "sell", "kelp_roll")
		refused("NotOwned", "equip", "bread_bite")
		refused("Invalid", "equip", false)

		-- another purchase, then a free switch back
		local second = w.market(p, "buy", "bread_bite", "40")
		t.check(second ~= nil and second.cash == "0" and second.owned.bread_bite == true and second.owned.kelp_roll == true and second.equipped == "bread_bite", "Bread Bite: exact change, equipped")
		t.check(profile.bait.lastPurchase.id == "bread_bite" and profile.bait.lastPurchase.cost == "40" and profile.bait.lastPurchase.alreadyOwned == false, "its own committed purchase")
		local purchases = profile.bait.lastPurchase.serial
		local back = w.market(p, "equip", "kelp_roll")
		t.check(back ~= nil and back.equipped == "kelp_roll" and back.cash == "0" and profile.coins == "0", "switching back is free")
		t.equal(w.notice(p, "Equipped").id, "kelp_roll", "Notice Equipped")
		local noop = w.market(p, "equip", "kelp_roll")
		t.check(noop ~= nil and noop.equipped == "kelp_roll", "the current selection again: a no-op")
		t.equal(profile.bait.lastPurchase.serial, purchases, "equipping is no purchase")

		-- nothing but the shop state came back: no quote, no offer, no prompt
		t.equal(w.count("BaitOffer", p), 0, "no BaitOffer")
		t.equal(w.count("ShopOffer", p), 0, "no ShopOffer")
		t.equal(#w.prompts, 0, "no purchase prompt")

		-- the old Shop actions are gone: Denied, never a purchase
		w.fire("Preview", p, "coins", 5000)
		for _, action in ipairs({ { "baitQuote", "reef_shrimp" }, { "baitBuy", { id = "reef_shrimp", key = "x" } }, { "baitEquip", "bread_bite" }, { "baitEquip", false }, { "feastSet", true } }) do
			w.clear()
			w.fire("Shop", p, action[1], action[2])
			local denied = w.notice(p, "Denied")
			t.check(denied ~= nil and denied.reason == "Gone" and denied.action == action[1], "Shop " .. action[1] .. " is Gone")
			t.check(profile.coins == "5000" and profile.bait.equipped == "kelp_roll" and profile.bait.owned.reef_shrimp == nil, "... and changes nothing")
		end
		w.clear()
		w.fire("Shop", p, "baitQuote", "reef_shrimp")
		local offerId, offerQuote = w.last("BaitOffer", p)
		t.check(offerId == "reef_shrimp" and offerQuote == nil, "a stale baitQuote is answered with no quote")

		-- a rejoin shows the saved selection
		w.leave(p)
		t.check(w.backend.docs.u_41.data.bait.equipped == "kelp_roll" and w.backend.docs.u_41.data.bait.owned.bread_bite == true and w.backend.docs.u_41.data.bait.version == 2, "saved")
		p = w.join(41)
		profile = w.LiftService.getProfile(p)
		local rejoined = w.last("Snapshot", p)
		t.check(rejoined.bait.equipped == "kelp_roll" and rejoined.bait.owned.kelp_roll == true and rejoined.bait.owned.bread_bite == true, "the rejoin shows the saved selection")
		local reread = w.market(p, "read")
		t.check(reread.equipped == "kelp_roll" and reread.owned.kelp_roll == true and reread.owned.bread_bite == true and count(reread.owned) == 2, "and so does the shop")

		-- 20 slams with Cosmic Starfruit: still equipped, no counter, nothing debited by a slam
		w.fire("Preview", p, "landed", 500000)
		w.fire("Preview", p, "coins", PRICES.cosmic_starfruit)
		local star = w.market(p, "buy", "cosmic_starfruit", PRICES.cosmic_starfruit)
		t.check(star ~= nil and star.equipped == "cosmic_starfruit" and star.cash == "0", "Cosmic Starfruit: one tap")
		w.clear()
		local released = "0"
		for i = 1, 20 do
			local perfect = i % 4 == 0
			local result = slam(w, p, 100 + i, nil, perfect and 1.0 or 0.5)
			t.check(result ~= nil, "slam " .. i)
			t.check(result.baitId == "cosmic_starfruit" and result.lureId == "cosmic_starfruit", "slam " .. i .. ": the bait's bonus was applied")
			t.equal(result.luck, perfect and 36 or 24, "slam " .. i .. ": (2 + 22) x Perfect")
			t.check(result.portionsLeft == nil and result.bait.id == "cosmic_starfruit", "slam " .. i .. ": no counter")
			t.check(profile.bait.equipped == "cosmic_starfruit" and profile.bait.owned.cosmic_starfruit == true and profile.bait.stock == nil, "slam " .. i .. ": still equipped and owned")
			released = B.add(released, result.payout)
			w.decide(p, "Release")
		end
		local after = w.snap(p)
		t.check(after.bait.equipped == "cosmic_starfruit" and after.bait.owned.cosmic_starfruit == true and count(after.bait.owned) == 3, "after 20 slams: still equipped; three baits owned for good")
		t.check(after.baitShop.portions == nil and after.bait.stock == nil and after.bait.portions == nil, "no counter anywhere")
		t.check(profile.bait.lastPurchase.id == "cosmic_starfruit" and profile.bait.lastPurchase.cost == PRICES.cosmic_starfruit, "the last purchase is still the Starfruit: no slam bought anything")
		t.equal(profile.coins, released, "no slam debited anything: the wallet is exactly the 20 release payouts")
		t.equal(w.count("BaitOffer", p), 0, "no BaitOffer during the slams")
		t.equal(#w.prompts, 0, "no prompt")
		t.equal(lastSetBait(w), 12, "the shelf shows Cosmic Starfruit")
		local final = w.market(p, "read")
		t.check(final.equipped == "cosmic_starfruit" and final.owned.cosmic_starfruit == true, "the shop agrees")
		w.close()
	end

	cases["71 phase 17: who gets the bait bonus: only a manual slam ((base + bonus), x1.5 on a Perfect, x2 with Royal Feast); an AUTO lift rolls at the base and a 100x slam at exactly 100 with the bait still on the chain (lureId) and no bonus (baitId nil); the tutorial gift and a restricted player get none; the copy says what was applied"] = function(t)
		local w = open(t)
		local p = w.join(41)
		w.fire("Preview", p, "stock", { id = "reef_shrimp", n = 1 })
		local profile = w.LiftService.getProfile(p)
		t.check(w.market(p, "equip", "reef_shrimp") ~= nil, "equipped before the first catch")
		local gift = w.lift(p, 1, 1.0)
		t.check(gift.first == true and gift.gift == true and gift.speciesId == KOI and gift.tierName == "Common" and gift.baitId == nil and gift.lureId == "reef_shrimp", "the tutorial gift: no bonus, the bait is on the chain")
		t.check(profile.pendingCatch.route == "Tutorial" and profile.pendingCatch.gift == true and profile.pendingCatch.baitId == nil, "its copy")
		w.decide(p, "Dock", 1)
		w.fire("Preview", p, "charges", 3)
		-- manual: 2 + 2 = 4, Perfect 6
		local manual = slam(w, p, 2)
		t.check(manual.baitId == "reef_shrimp" and manual.lureId == "reef_shrimp" and manual.luck == 4 and manual.normalLuck == 4 and manual.auto == false and manual.perfect == false, "manual: base + bonus")
		t.check(profile.pendingCatch.route == "Bait" and profile.pendingCatch.baitId == "reef_shrimp" and profile.pendingCatch.multiplier == 4 and profile.pendingCatch.paid == true, "the copy: caught with the bait")
		w.decide(p, "Release")
		local perfect = slam(w, p, 3, nil, 1.0)
		t.check(perfect.baitId == "reef_shrimp" and perfect.luck == 6 and perfect.perfect == true and perfect.timingLuck == 1.5, "manual Perfect: x1.5")
		w.decide(p, "Release")
		-- AUTO: the base alone, never a Perfect
		local auto = slam(w, p, 4, { auto = true }, 1.0)
		t.check(auto.auto == true and auto.baitId == nil and auto.lureId == "reef_shrimp" and auto.luck == 2 and auto.normalLuck == 2 and auto.perfect == false and auto.timingLuck == 1, "AUTO: the base, the bait stays on the chain")
		t.check(profile.pendingCatch.route == "Auto" and profile.pendingCatch.baitId == nil and profile.pendingCatch.multiplier == 2 and profile.pendingCatch.paid == nil, "the copy: no bait applied")
		w.decide(p, "Release")
		-- 100x: exactly 100
		local boosted = slam(w, p, 5, { boosted = true })
		t.check(boosted.boosted == true and boosted.baitId == nil and boosted.lureId == "reef_shrimp" and boosted.luck == 100 and boosted.multiplier == 100, "100x: exactly 100, the bait stays on the chain")
		t.check(profile.pendingCatch.route == "Charge" and profile.pendingCatch.multiplier == 100 and profile.pendingCatch.paid == true, "the copy: a paid slam")
		w.decide(p, "Release")
		t.check(profile.bait.equipped == "reef_shrimp" and profile.bait.owned.reef_shrimp == true, "nothing was consumed by any of them")
		-- Royal Feast (Studio preview ownership): manual only
		w.fire("Preview", p, "feastOwned", true)
		local feastOn = w.market(p, "setFeast", true)
		t.check(feastOn ~= nil and feastOn.feastEnabled == true, "Feast switched on")
		t.equal(w.snap(p).luck.normal, 8, "snapshot: (2 + 2) x 2")
		local feast = slam(w, p, 6, nil, 1.0)
		t.check(feast.feast == true and feast.luck == 12 and feast.baitId == "reef_shrimp", "manual Perfect with Feast: (2 + 2) x 1.5 x 2")
		w.decide(p, "Release")
		local autoFeast = slam(w, p, 7, { auto = true })
		t.check(autoFeast.luck == 2 and autoFeast.feast == false and autoFeast.baitId == nil, "AUTO never gets Feast")
		w.decide(p, "Release")
		local slamFeast = slam(w, p, 8, { boosted = true })
		t.check(slamFeast.luck == 100 and slamFeast.feast == false, "a 100x slam is exactly 100 with Feast on too")
		w.decide(p, "Release")
		t.check(w.market(p, "setFeast", false).feastEnabled == false, "Feast off")
		-- the Aurora Pearl: base 5
		w.fire("Preview", p, "aurora", true)
		t.equal(slam(w, p, 9, { auto = true }).luck, 5, "AUTO with the Aurora Pearl: 5")
		w.decide(p, "Release")
		t.equal(slam(w, p, 10).luck, 7, "manual: 5 + 2")
		w.decide(p, "Release")
		-- a restricted player: the bait stays owned and on the chain, the slam is a bare one
		w.policyMode = "block"
		w.fire("Preview", p, "eligible", nil) -- ask the (blocked) policy again
		local restricted = slam(w, p, 11)
		t.check(restricted.baitId == nil and restricted.lureId == "reef_shrimp" and restricted.luck == 5, "restricted: the free bare slam, the bait still shown")
		w.decide(p, "Release")
		local blocked, blockedWhy = w.market(p, "buy", "bread_bite", "40")
		t.check(blocked == nil and blockedWhy == "Unavailable", "restricted: no purchase")
		local state = w.market(p, "read")
		t.check(state ~= nil and state.eligible == false and state.owned.reef_shrimp == true and state.equipped == "reef_shrimp", "restricted: ownership and the selection persist")
		w.close()
	end

	cases["72 phase 17 / acceptance 3: at 200 .. 499 m Jade Whiskercat and Wildtide Stag forced as Common and as Secret pay $5,000/s and $700,000/s (Standard, Natural, 100 %), Legendary $190,000/s; the label, the Result, the notices, the pier exhibit, the tank total and the reloaded value of two same-species copies"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local B = w.Cash.BigCash
		local p = ready(w, 41)
		local profile = empty(w, p)
		local seq = 1
		local function forced(strength, id, tier)
			w.fire("Preview", p, "strength", strength)
			w.fire("Preview", p, "species", id, { tier = tier, size = "Standard", mutation = "Natural" })
			w.fire("Preview", p, "yieldTicket", 1)
			seq += 1
			return slam(w, p, seq)
		end
		local slot = 0
		local want = { Common = "5000", Secret = "700000", Legendary = "190000" }
		for _, row in ipairs({ { 100, STAG, "Common" }, { 249, STAG, "Secret" }, { 100, CAT, "Secret" }, { 249, CAT, "Common" }, { 150, CAT, "Legendary" }, { 200, STAG, "Legendary" } }) do
			local strength, id, tier = row[1], row[2], row[3]
			local result = forced(strength, id, tier)
			local label = tier .. " " .. id .. " at " .. 2 * strength .. " m"
			t.check(result ~= nil and result.speciesId == id and result.catchMeters == 2 * strength and result.zoneIndex == 3 and result.zoneName == "Kelp Forest", label .. ": caught in the Kelp Forest")
			t.check(result.tierName == tier and NAMES[result.tier] == tier and result.size == "Standard" and result.mutation == "Natural" and result.yieldPct == 100, label .. ": the displayed label")
			t.equal(result.rate, want[tier], label .. ": income")
			t.equal(result.payout, B.mulSmall(want[tier], 20), label .. ": payout")
			t.check(result.receipt ~= nil and result.receipt.tier == tier and result.receipt.cashPerSecond == want[tier] and result.receipt.minPerSecond == "5000" and result.receipt.stage == 3 and result.receipt.biomeName == "Kelp Forest", label .. ": the public receipt")
			t.equal(profile.pendingCatch.tierName, tier, label .. ": the saved copy")
			slot += 1
			w.decide(p, "Dock", slot)
			local docked = w.notice(p, "Docked")
			t.check(docked.slot == slot and docked.rate == want[tier] and docked.speciesId == id, label .. ": Notice Docked")
			local exhibit = nil
			for i = #w.pierCalls, 1, -1 do
				if w.pierCalls[i].method == "setExhibit" and w.pierCalls[i].args[1] == slot then
					exhibit = w.pierCalls[i]
					break
				end
			end
			t.check(exhibit ~= nil and exhibit.args[2] == id and exhibit.args[3].tierName == tier and exhibit.args[3].tier == result.tier, label .. ": the pier exhibit gets the copy's rarity")
		end
		local snap = w.snap(p)
		t.check(snap.slots[1].speciesId == snap.slots[2].speciesId and snap.slots[1].name == snap.slots[2].name, "two copies of the Wildtide Stag")
		t.check(snap.slots[1].tierName == "Common" and snap.slots[1].tier == 1 and snap.slots[1].rate == "5000" and snap.slots[1].sell == "100000", "the Common Stag: $5,000/s")
		t.check(snap.slots[2].tierName == "Secret" and snap.slots[2].tier == 6 and snap.slots[2].rate == "700000" and snap.slots[2].sell == "14000000", "the Secret Stag: $700,000/s")
		t.check(snap.slots[3].tierName == "Secret" and snap.slots[3].rate == "700000" and snap.slots[4].tierName == "Common" and snap.slots[4].rate == "5000", "the Whiskercat as Secret and as Common")
		t.check(snap.slots[5].rate == "190000" and snap.slots[6].rate == "190000", "the two Legendaries")
		t.equal(snap.rate, "1790000", "the aquarium total: 5,000 + 700,000 + 700,000 + 5,000 + 190,000 + 190,000")
		t.check(snap.slots[2].variantOddsText ~= nil and snap.slots[2].legacy == nil, "a v2 row carries the kit's caption")
		t.equal(snap.log[STAG], 3, "the index counts the species, whatever the rarity")
		-- income: exactly $1,790,000/s
		local s1 = w.snap(p)
		w.wait(10)
		local s2 = w.snap(p)
		local elapsedMs = math.floor(s2.serverTime * 1000) - math.floor(s1.serverTime * 1000)
		local wantCoins, wantMilli = w.Cash.settle(s1.coins, "1790000", elapsedMs, s1.milli)
		t.check(s2.coins == wantCoins and s2.milli == wantMilli, "the tank earns exactly the total")
		-- reload
		w.leave(p)
		local doc = w.backend.docs.u_41
		t.check(doc.data.slots[1].tierName == "Common" and doc.data.slots[2].tierName == "Secret" and doc.data.slots[2].depthVersion == 2 and doc.data.slots[2].stage == 3 and doc.data.slots[2].rate == nil, "the copies are saved with their rarity, no rate")
		t.check(doc.data.slots[2].oddsText ~= nil and doc.data.slots[2].variantWeight ~= nil and doc.data.slots[2].variantTotal ~= nil and doc.data.slots[2].catchSerial ~= nil, "... and the kit's caption fields")
		p = w.join(41)
		local back = w.last("Snapshot", p)
		t.check(back.slots[1].tierName == "Common" and back.slots[1].rate == "5000" and back.slots[2].tierName == "Secret" and back.slots[2].rate == "700000", "reloaded: the two Stags keep their own rarity and rate")
		t.equal(back.rate, "1790000", "reloaded: the total")
		-- sell / replace pay 20 s of the COPY's rate
		w.fire("Tank", p, "sell", { slot = 2, uid = back.slots[2].uid })
		local sold = w.notice(p, "Sold")
		t.check(sold ~= nil and sold.tierName == "Secret" and sold.tier == 6 and sold.rate == "700000" and sold.coins == "14000000", "Sold: the Secret Stag for $14,000,000")
		w.close()
	end

	cases["73 phase 17 / acceptance 4: the depth boundaries 198 / 200, 498 / 500 and 499,998 / 500,000 m (reach is 2 x Strength); every species of the landing's biome on every species ticket at every luck (manual, Perfect, baited, AUTO, 100x); all eight Void bands; the Cosmic minimum $500Dc/s at entry; no shallow fallback; the Pearl mini buddies unchanged"] = function(t)
		local w = open(t)
		local B = w.Cash.BigCash
		local Pools = w.Pools
		local p = ready(w, 41)
		local N = w.CatchMath.odds(1, 1).total -- (phase 20) six species per biome, nine with the expansion
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "charges", 500)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 1 })
		local seq = 1
		local function catch(options, hold)
			seq += 1
			local result = slam(w, p, seq, options, hold)
			t.check(result ~= nil, "a Result for lift " .. seq)
			w.decide(p, "Release")
			return result
		end
		local routes = {
			{ "manual", nil, 0.5, 2 }, { "Perfect", nil, 1.0, 3 }, { "AUTO", { auto = true }, 0.5, 2 }, { "100x", { boosted = true }, 0.5, 100 },
		}
		for _, row in ipairs({ { 99, 198, 2 }, { 100, 200, 3 }, { 249, 498, 3 }, { 250, 500, 4 }, { 249999, 499998, 11 }, { 250000, 500000, 12 } }) do
			local strength, meters, stage = row[1], row[2], row[3]
			w.fire("Preview", p, "strength", strength)
			local zone = Pools.zones[stage]
			local list = Pools.pool(stage, N ~= 6)
			for _, route in ipairs(routes) do
				for ticket = 1, N do
					w.S, w.R = ticket, (ticket % 6) + 1 -- the rarity has nothing to do with the species
					local result = catch(route[2], route[3])
					local label = route[1] .. " at " .. meters .. " m, species ticket " .. ticket
					t.equal(result.speciesId, w.Cash.catalogId[list[ticket].id], label .. ": the species of that ticket in the landing's biome")
					t.check(result.zoneIndex == stage and result.catchMeters == meters and result.stage == stage, label .. ": its own biome, no fallback")
					t.equal(result.luck, route[4], label .. ": luck")
					t.equal(result.tierName, NAMES[w.R], label .. ": the rarity of the rarity ticket")
					t.equal(result.variantTotal, N * (180000 + 20000 * route[4]), label .. ": six (nine) equally likely species")
					t.equal(result.rate, B.mulSmall(zone.byTier[result.tierName], stage == 11 and 128 or 1), label .. ": the rate of that rarity in that biome")
					t.check(B.compare(result.rate, w.Cash.minimum(meters)) >= 0, label .. ": at least the landing's minimum")
				end
			end
			-- a manual slam with bait: the same six species
			t.check(w.market(p, "equip", "bread_bite") ~= nil, "bait on")
			for ticket = 1, N do
				w.S, w.R = ticket, 1
				local result = catch(nil, 0.5)
				t.check(result.speciesId == w.Cash.catalogId[list[ticket].id] and result.luck == 3 and result.baitId == "bread_bite" and result.variantTotal == N * 240000, "baited at " .. meters .. " m, species ticket " .. ticket)
			end
			profile.bait.equipped = nil
		end
		-- the eight Void bands, a Common and a Secret of the same species
		for band = 0, 7 do
			w.fire("Preview", p, "strength", 50000 + 25000 * band)
			local meters = 100000 + 50000 * band
			w.S, w.R = 5, 1
			local common = catch()
			w.S, w.R = 5, 6
			local secret = catch()
			t.check(common.speciesId == secret.speciesId and common.catchMeters == meters and common.zoneIndex == 11, "Void band " .. band .. ": the same species twice at " .. meters .. " m")
			t.equal(common.rate, B.mulSmall(Pools.zones[11].byTier.Common, 2 ^ band), "Void band " .. band .. ": Common x" .. 2 ^ band)
			t.equal(secret.rate, B.mulSmall(Pools.zones[11].byTier.Secret, 2 ^ band), "Void band " .. band .. ": Secret x" .. 2 ^ band)
			t.equal(common.rate, w.Cash.minimum(meters), "Void band " .. band .. ": a Common pays the band's minimum")
			t.equal(common.receipt.minPerSecond, B.mulSmall(zeros("3", 30), 2 ^ band), "Void band " .. band .. ": the receipt's minimum")
		end
		-- the Cosmic minimum at entry
		w.fire("Preview", p, "strength", 250000)
		w.S, w.R = 1, 1
		local cosmic = catch()
		t.check(cosmic.zoneIndex == 12 and cosmic.catchMeters == 500000 and cosmic.tierName == "Common", "the Cosmic Ocean at 500,000 m")
		t.equal(cosmic.rate, zeros("5", 35), "the Cosmic minimum: $500Dc/s")
		t.equal(B.short(cosmic.rate), "500Dc", "its label")
		t.equal(cosmic.receipt.minPerSecond, zeros("5", 35), "the receipt's minimum")
		w.S, w.R = nil, nil
		-- the Pearl mini buddies: unchanged, separate
		w.fire("Shop", p, "offer", "pearl_1")
		local _, offer = w.last("ShopOffer", p)
		t.check(offer ~= nil and offer.kind == "pearl" and offer.perOpen.total == 100, "the pearl offer")
		for i, weight in ipairs({ 40, 27, 18, 10, 4, 1 }) do
			local row = offer.perOpen.outcomes[i]
			t.check(row.weight == weight and row.percent == weight and row.tier == NAMES[i] and row.creatureId == w.Cash.catalogId[Pools.zones[12].fish[i].id], "pearl row " .. i .. ": " .. weight .. " %")
			t.check(Pools.byId[row.id] == nil and w.Cash.kitId[row.id] == nil, "a mini buddy is no ocean species: " .. row.id)
		end
		local catches = profile.catches
		w.fire("Preview", p, "receipt", "pearl_3")
		t.equal(profile.LuckyShop.minis.mini_the_last_whale, 3, "three openings (the stand-in draws the last ticket): three Secret minis")
		t.equal(profile.catches, catches, "a pearl opening is no catch")
		t.equal(w.snap(p).lucky.minis.mini_the_last_whale, 3, "in the snapshot")
		w.close()
	end

	cases["74 phase 17: Result.oddsN / oddsText / oddsParts are the true odds of exactly this fish: species (1 in 6) x its rolled rarity x size x mutation x earnings roll, from literal weights, for 36 lifts covering every size, mutation, yield and rarity on manual, Perfect, AUTO, baited and 100x lifts; variantOddsText / variantWeight / variantTotal are the kit's caption; the tutorial gift: the earnings roll alone; snapshot.pending carries them"] = function(t)
		local w = open(t)
		local p = w.join(41)
		local N = w.CatchMath.odds(1, 1).total -- (phase 20) six species per biome, nine with the expansion
		-- the tutorial gift at 400 %: only its earnings roll
		w.yieldTickets = { 10000 }
		local gift = w.lift(p, 1, 0.5)
		t.check(gift.first == true and gift.yieldPct == 400 and close(gift.oddsN, 50) and gift.oddsText == "1 in 50", "the gift at 400 %: 1 in 50")
		t.check(gift.oddsParts.yield == 0.02 and gift.oddsParts.species == nil and gift.oddsParts.rarity == nil and gift.oddsParts.size == nil and gift.oddsParts.mutation == nil, "its only part: the earnings roll")
		t.check(gift.variantOddsText == nil and gift.variantWeight == nil and gift.chance == 1 and gift.oneIn == 1, "no kit caption, no rarity roll")
		w.decide(p, "Dock", 1)
		w.fire("Preview", p, "charges", 20)
		w.fire("Preview", p, "stock", { id = "reef_shrimp", n = 1 })
		local sizeU = { Standard = 0.5, Large = 0.9, Giant = 0.98, Colossal = 0.9995 }
		local mutationU = { Natural = 0.5, Gilded = 0.97, Prismatic = 0.995, Celestial = 0.9995 }
		local yieldTicket = { [100] = 1, [115] = 3001, [130] = 4801, [150] = 6001, [175] = 7201, [200] = 8201, [250] = 9001, [300] = 9501, [400] = 9801 }
		local sizes, mutations, pcts = { "Standard", "Large", "Giant", "Colossal" }, { "Natural", "Gilded", "Prismatic", "Celestial" }, { 100, 115, 130, 150, 175, 200, 250, 300, 400 }
		local routes = {
			{ "manual", nil, 0.5, 2, false }, { "Perfect", nil, 1.0, 3, false }, { "AUTO", { auto = true }, 0.5, 2, false },
			{ "baited", nil, 0.5, 4, true }, { "baited Perfect", nil, 1.0, 6, true }, { "100x", { boosted = true }, 0.5, 100, false },
		}
		local seq = 1
		for i = 1, 36 do
			local route = routes[(i - 1) % 6 + 1]
			local size, mutation, pct = sizes[(i - 1) % 4 + 1], mutations[math.floor((i - 1) / 4) % 4 + 1], pcts[(i - 1) % 9 + 1]
			local tier, species = (i - 1) % 6 + 1, (i * 5) % N + 1
			local profile = w.LiftService.getProfile(p)
			if route[5] then
				profile.bait.equipped = "reef_shrimp"
			else
				profile.bait.equipped = nil
			end
			w.S, w.R = species, tier
			w.variants = { sizeU[size], mutationU[mutation] }
			w.yieldTickets = { yieldTicket[pct] }
			seq += 1
			local result = slam(w, p, seq, route[2], route[3])
			local label = string.format("lift %d (%s): %s %s %d %% %s", i, route[1], size, mutation, pct, NAMES[tier])
			t.check(result ~= nil and result.size == size and result.mutation == mutation and result.yieldPct == pct and result.tier == tier and result.tierName == NAMES[tier], label .. ": the catch")
			local L = route[4]
			t.equal(result.luck, L, label .. ": luck")
			local total = 0
			for k, weight in ipairs(TIERS) do
				total += (k >= 3 and weight * L or weight)
			end
			local rarity = (tier >= 3 and TIERS[tier] * L or TIERS[tier]) / total
			local chance = (1 / N) * rarity * (SIZES[size] / 10000) * (MUTATIONS[mutation] / 10000) * (YIELDS[pct] / 10000)
			t.check(close(result.oddsN, 1 / chance), label .. ": oddsN = " .. tostring(result.oddsN) .. ", wanted " .. tostring(1 / chance))
			t.equal(result.oddsText, w.CatchMath.oddsText(result.oddsN), label .. ": oddsText")
			local parts = result.oddsParts
			t.check(close(parts.species, 1 / N) and close(parts.rarity, rarity) and close(parts.size, SIZES[size] / 10000) and close(parts.mutation, MUTATIONS[mutation] / 10000) and close(parts.yield, YIELDS[pct] / 10000), label .. ": the five parts")
			t.check(close(result.chance, rarity) and close(result.percent, 100 * rarity), label .. ": chance / percent stay the rarity's own odds")
			local weight = 2 * TIERS[tier] * (tier >= 3 and L or 1)
			t.check(result.variantWeight == weight and result.variantTotal == N * (180000 + 20000 * L), label .. ": the kit's exact weights")
			t.equal(result.variantOddsText, w.LuckyOdds.Caption(result.variantTotal, result.variantWeight), label .. ": the kit's species-plus-rarity caption")
			t.equal(profile.pendingCatch.oddsText, result.variantOddsText, label .. ": saved on the copy as the kit says")
			local pending = w.last("Snapshot", p).pending
			t.check(pending.oddsText == result.oddsText and pending.oddsN == result.oddsN and pending.variantOddsText == result.variantOddsText, label .. ": snapshot.pending carries them")
			t.equal(result.rate, w.Cash.rate(result.speciesId, size, mutation, 0, pct, result.catchMeters, NAMES[tier]), label .. ": the rate is the copy's")
			w.decide(p, "Release")
		end
		w.close()
	end

	cases["75 phase 17 / acceptance 2: old saves on a live server: a sparse bag (a used-up pack included) and a prefilled-zero bag become permanent ownership on join, once; the copies keep their historical rates; a rejoin changes nothing; a purchase whose store is down changes nothing, one whose answer is lost is folded in exactly once and the retry debits nothing twice"] = function(t)
		local H = t.H
		local JSON = H.JSON
		local backend = nil
		do
			local folder = H.sandbox(t.server, t.shared)
			backend = require(folder.Store).memoryBackend(JSON)
			folder:Destroy()
		end
		local function oldSave(stock, equipped)
			return { version = 5, rev = 3, savedAt = 0, data = {
				schema = 5, strength = 150, coins = "1000000", milli = 500, bestLanded = 300, catches = 4, firstDockDone = true, nextUid = 5,
				gym = { schema = 1, barId = 1, level = 1, xp = 0 }, cosmicStage = 0, paid = { cosmic = {} }, aurora = false,
				passes = { strong = false, rich = false, sweep = false, space = false }, trails = { owned = {} },
				LuckyShop = { charges = 0, minis = {}, receipts = {} }, cashReceipts = {}, serial = 0,
				bait = { stock = stock, equipped = equipped, feast = false, purchaseSerial = 3, slamSerial = 7,
					lastSlam = { serial = 7, stage = 3, id = CAT, tier = "Common", tierIndex = 1, baitId = "kelp_roll", feast = false, unitsAfter = 0, depth = 300, luck = 5, base = 2 } },
				slots = { { uid = 1, speciesId = KOI, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 400, catchMeters = 0 },
					{ uid = 2, speciesId = STAG, name = "x", tier = 6, pinned = true, size = "Large", mutation = "Natural", yieldPct = 100, catchMeters = 300 },
					{ uid = 3, speciesId = CAT, name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Gilded", yieldPct = 250 },
					false, false, false, false, false },
				log = { [KOI] = 2, [STAG] = 1, [CAT] = 1 },
			} }
		end
		backend.docs.u_41 = JSON.decode(JSON.encode(oldSave({ bread_bite = 2, kelp_roll = 0 }, "bread_bite")))
		local prefilled = {}
		for _, id in ipairs({ "bread_bite", "reef_shrimp", "kelp_roll", "glow_rings", "lantern_roe", "crown_claw", "abyss_tuna", "lava_lobster", "frost_snail", "trident_sushi", "voidberry", "cosmic_starfruit" }) do
			prefilled[id] = 0
		end
		backend.docs.u_42 = JSON.decode(JSON.encode(oldSave(prefilled, nil)))
		local w = open(t, { store = "memory", backend = backend, isStudio = false })
		local B = w.Cash.BigCash
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		local snap = w.last("Snapshot", p)
		t.equal(snap.saved, true, "a saved profile")
		t.check(snap.bait.version == 2 and snap.bait.owned.bread_bite == true and snap.bait.owned.kelp_roll == true and count(snap.bait.owned) == 2, "the sparse bag: both baits owned for good, the used-up Kelp Roll too")
		t.check(snap.bait.equipped == "bread_bite" and snap.bait.feast == false, "the selection is kept")
		t.check(profile.bait.stock == nil and profile.bait.purchaseSerial == nil and profile.bait.slamSerial == 7 and profile.bait.lastSlam.serial == 7, "no stock; the last slam and its serial are kept")
		t.check(profile.coins == "1000000" and profile.milli == 500, "no refund, no debit")
		t.check(snap.slots[1].rate == "4" and snap.slots[1].tierName == "Common" and snap.slots[1].legacy == true, "the 400 % Koi keeps $4/s")
		t.check(snap.slots[2].rate == "1050000" and snap.slots[2].tierName == "Secret" and snap.slots[2].tier == 6 and snap.slots[2].pinned == true, "the Large Stag keeps $700,000 x 1.5 and shows its old rarity")
		t.check(snap.slots[3].rate == "25000" and snap.slots[3].tierName == "Common", "the Gilded 250 % Whiskercat keeps $5,000 x 2 x 2.5")
		t.equal(snap.rate, "1075004", "the tank total is what it was")
		t.equal(backend.docs.u_41.version, 5, "joining writes only the lock")
		-- a prefilled-zero bag: by this game's sparse rule every key was a purchase
		local q = w.join(42)
		local qsnap = w.last("Snapshot", q)
		t.check(count(qsnap.bait.owned) == 12 and qsnap.bait.equipped == nil, "the prefilled bag: twelve keys, twelve baits (decision 5)")
		w.leave(q)
		t.check(backend.docs.u_42.version == 6 and backend.docs.u_42.backup.version == 5 and backend.docs.u_42.backup.data.bait.stock.voidberry == 0, "saved as version 6 with the untouched version 5 save beside it")

		-- a purchase while the store is down: nothing changes
		backend.fail = "before"
		local down, downWhy = w.market(p, "buy", "reef_shrimp", "1600")
		t.check(down == nil and downWhy == "Reconcile", "store down: " .. tostring(downWhy))
		t.check(profile.bait.owned.reef_shrimp == nil and profile.bait.equipped == "bread_bite", "nothing owned, nothing equipped")
		backend.fail = nil
		-- a purchase whose answer is lost (the write landed, nobody can read it back)
		local before = w.snap(p).coins
		backend.fail, backend.failRead = "after", true
		local lost, lostWhy = w.market(p, "buy", "reef_shrimp", "1600")
		t.check(lost == nil and lostWhy == "Reconcile", "the answer was lost: " .. tostring(lostWhy))
		t.equal(backend.docs.u_41.data.bait.owned.reef_shrimp, true, "... but the store has the purchase")
		t.equal(profile.bait.owned.reef_shrimp, nil, "the live profile does not know yet")
		backend.fail, backend.failRead = nil, false
		-- the retry: the stored purchase is folded in once and the same serial replays it
		local retry = w.market(p, "buy", "reef_shrimp", "1600")
		t.check(retry ~= nil and retry.owned.reef_shrimp == true and retry.equipped == "reef_shrimp", "the retry succeeds")
		local earned = B.sub(B.add(retry.cash, "1600"), before)
		t.check(B.compare(earned, "0") >= 0 and B.compare(earned, "2200000") < 0, "exactly ONE debit of $1,600 (the rest is two seconds of income at most): earned " .. earned)
		t.equal(profile.bait.lastPurchase.serial, 1, "one committed purchase")
		local third = w.market(p, "buy", "reef_shrimp", "1600")
		t.check(third ~= nil and B.compare(third.cash, retry.cash) >= 0, "another tap costs nothing")
		t.equal(profile.bait.lastPurchase.cost, "0", "an owned bait is bought for $0")
		-- a manual slam with the migrated bait: nothing is consumed
		t.check(w.market(p, "equip", "kelp_roll") ~= nil, "the once used-up Kelp Roll can be equipped again, for free")
		local result = slam(w, p, 1)
		t.check(result ~= nil and result.baitId == "kelp_roll" and result.luck == 5 and result.first == false, "a slam with it: 2 + 3")
		t.check(profile.bait.equipped == "kelp_roll" and profile.bait.owned.kelp_roll == true, "still equipped")
		w.decide(p, "Release")
		-- leave and rejoin: saved as version 6, the old save kept beside it; the same again
		w.leave(p)
		local doc = backend.docs.u_41
		t.check(doc.version == 6 and doc.data.schema == 6 and doc.data.bait.version == 2 and doc.data.bait.stock == nil, "saved as version 6")
		t.check(doc.data.slots[2].tierName == "Secret" and doc.data.slots[2].depthVersion == nil and doc.data.slots[2].yieldPct == 100, "the old copies carry their label, no version")
		t.check(doc.backup.version == 5 and doc.backup.data.bait.stock.kelp_roll == 0 and doc.backup.data.coins == "1000000", "backup: the untouched version 5 save")
		p = w.join(41)
		local again = w.last("Snapshot", p)
		t.check(again.bait.equipped == "kelp_roll" and count(again.bait.owned) == 3 and again.slots[2].rate == "1050000" and again.rate == "1075004", "the rejoin: the same bag, the same rates")
		t.equal(again.coins, doc.data.coins, "and the saved wallet")
		w.close()
	end

	cases["76 phase 17: the Details quote (Market details): six equally likely species, six rarities with before / after percentages for ordinary and Perfect shots (plain, current, selected), the 36 pairs, the size / mutation / earnings tables, the Void bands; Royal Feast; the 100x offer uses the same pools; buying never opens it"] = function(t)
		local w = open(t, { feast = NO_FEAST })
		local p = ready(w, 41)
		w.fire("Preview", p, "strength", 100) -- 200 m: the Kelp Forest
		w.fire("Preview", p, "landed", 200)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 1 })
		t.check(w.market(p, "equip", "bread_bite") ~= nil, "Bread Bite on the chain")
		w.clear()
		local quote, why = w.market(p, "details", "kelp_roll")
		t.check(quote ~= nil, "a quote: " .. tostring(why))
		t.check(quote.id == "kelp_roll" and quote.name == "Kelp Roll" and quote.price == "200000" and quote.permanent == true and quote.bonus == 3 and quote.owned == false and quote.unlocked == true, "the item")
		t.check(quote.stage == 3 and quote.zone.index == 3 and quote.targetMeters == 200 and quote.normalLuck == 2 and quote.equipped == "bread_bite", "the context: the next landing")
		t.check(quote.uses == nil and quote.stock == nil and quote.key == nil, "no uses, no stock, no token")
		local N = w.CatchMath.odds(1, 1).total -- (phase 20) six species per biome, nine with the expansion
		local lucks = { plain = 2, plainPerfect = 3, current = 3, currentPerfect = 4.5, selected = 5, selectedPerfect = 7.5, auto = 2, boosted = 100 }
		for name, L in pairs(lucks) do
			local pool = quote[name]
			t.check(pool ~= nil and pool.multiplier == L and pool.total == N and #pool.outcomes == N, name .. ": six (nine) species at luck " .. L)
			for i, row in ipairs(pool.outcomes) do
				t.check(row.id == w.Cash.catalogId[w.Pools.pool(3, N ~= 6)[i].id] and row.weight == 1 and close(row.percent, 100 / N) and type(row.seen) == "boolean", name .. ": species " .. i)
			end
			t.equal(pool.rarity.total, 180000 + 20000 * L, name .. ": the rarity tickets")
			local sum = 0
			for i, row in ipairs(pool.rarity.outcomes) do
				t.check(row.tier == NAMES[i] and row.weight == 2 * TIERS[i] * (i >= 3 and L or 1) and row.basePerSecond == w.Pools.zones[3].byTier[row.tier], name .. ": rarity " .. row.tier)
				sum += row.percent
			end
			t.check(math.abs(sum - 100) < 1e-9, name .. ": the rarity percentages add up")
			t.check(#pool.variants.outcomes == 6 * N and pool.variants.total == N * pool.rarity.total, name .. ": the 36 pairs")
			local pairSum = 0
			for _, v in ipairs(pool.variants.outcomes) do
				pairSum += v.weight
			end
			t.equal(pairSum, pool.variants.total, name .. ": exact pair weights")
		end
		t.check(quote.selected.rarity.outcomes[6].percent > quote.current.rarity.outcomes[6].percent and quote.current.rarity.outcomes[6].percent > quote.plain.rarity.outcomes[6].percent, "before and after: a Secret is likelier with the better bait")
		local spec = quote.specimen
		t.check(#spec.sizes == 4 and #spec.mutations == 4 and #spec.yields == 9 and spec.totalPerRoll == 10000 and spec.minimumPerSecond == "5000" and spec.targetMeters == 200, "the independent size / mutation / earnings tables and the landing's minimum")
		t.equal(#spec.voidBands, 0, "no Void bands in the Kelp Forest")
		-- in the Void: the eight bands
		w.fire("Preview", p, "strength", 100000)
		local void = w.market(p, "details", "voidberry")
		t.check(void ~= nil and void.stage == 11 and #void.specimen.voidBands == 8 and void.specimen.depthFactor == 4 and void.specimen.voidBands[8].multiplier == 128, "the Void quote: eight bands, x4 at 200,000 m")
		t.check(void.unlocked == false and void.owned == false, "a locked bait can still be inspected")
		-- Royal Feast
		local unconfigured, unWhy = w.market(p, "details", "royal_feast")
		t.check(unconfigured == nil and unWhy == "Unconfigured", "Royal Feast is not on sale: " .. tostring(unWhy))
		w.fire("Preview", p, "feastOwned", true)
		local feast = w.market(p, "details", "royal_feast")
		t.check(feast ~= nil and feast.hasAccess == true and feast.selected.multiplier == 6 and feast.withoutFeast.multiplier == 3 and #feast.withoutFeastPerfect.variants.outcomes == 6 * N, "the Feast quote: (2 + 1) x 2 against 3")
		-- the 100x offer: the same pools
		w.fire("Shop", p, "offer", "slam_1")
		local _, offer = w.last("ShopOffer", p)
		t.check(offer ~= nil and offer.boosted.multiplier == 100 and offer.regular.multiplier == 3 and offer.perfect.multiplier == 4.5, "the 100x offer: the next manual slam's pools and the paid one")
		t.check(#offer.boosted.outcomes == N and offer.boosted.rarity.total == void.boosted.rarity.total and #offer.boosted.variants.outcomes == 6 * N, "the paid offer uses the same updated odds")
		for i = 1, N do
			t.check(close(offer.boosted.outcomes[i].percent, 100 / N), "100x: species " .. i .. " is 1 in 6 (1 in 9)")
		end
		-- buying never opens the Details: a purchase answers with the shop state only
		w.fire("Preview", p, "coins", "1600")
		w.fire("Preview", p, "landed", 50)
		w.clear()
		local bought = w.market(p, "buy", "reef_shrimp", "1600")
		t.check(bought ~= nil and bought.items ~= nil and bought.plain == nil and bought.selected == nil and bought.specimen == nil, "a purchase returns the state, never a quote")
		t.check(w.count("BaitOffer", p) == 0 and w.count("ShopOffer", p) == 0 and #w.prompts == 0, "and sends no quote, offer or prompt")
		-- no Details while a lift is in flight
		w.fire("Begin", p, 2)
		local busy, busyWhy = w.market(p, "details", "kelp_roll")
		t.check(busy == nil and busyWhy == "Unavailable", "no Details while charging")
		t.check(w.market(p, "read") ~= nil, "a read always works")
		w.fire("Cancel", p, 2)
		w.close()
	end
end
