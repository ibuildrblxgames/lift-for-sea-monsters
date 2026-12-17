--!nonstrict
-- SERVER5 working tool (Edit mode only, NOT part of the game): the phase 12 FISH integration cases
-- (the owner's Ocean-Economy kit: one earnings roll per fish), a child of ZCases. ZCases calls the
-- function below with its `cases` table and its helpers, so these run in the same H.run as the
-- others. Every case drives a fresh LiftService through its remotes exactly as a client would.
--   w.Y / w.yieldTickets  the harness' stand-in for the earnings ticket (default 1 = 100 %)
--   Preview "yieldTicket" the Studio-only action that fixes the ticket of the next catch
return function(cases, h)
	local open, ready, baitQuote = h.open, h.ready, h.baitQuote
	local KOI = "01-Sunstar-Koi"

	-- Begin, hold, Release; returns the Result (`options`: { auto = true } | { boosted = true } | nil)
	local function slam(w, p, seq, options)
		if options then
			w.fire("Begin", p, seq, options)
		else
			w.fire("Begin", p, seq)
		end
		w.wait(0.5)
		w.fire("Release", p, seq, 550, false)
		return (w.last("Result", p))
	end

	cases["50 phase 12: two Standard Natural Sunstar Koi with yield tickets 1 and 10,000 earn $1/s and $4/s, $5/s together and $10/s with rich; Result, pending catch, notices and slot rows carry yieldPct / catchMeters; the same after another slot, a settlement, a save and a rejoin; Preview yieldTicket works once and never on a live server"] = function(t)
		local w = open(t, { store = "memory" })
		local Cash = w.Cash
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		-- the scripted first catch gets the ordinary yield roll: ticket 1 = 100 %
		w.fire("Preview", p, "yieldTicket", 1)
		local first = w.lift(p, 1, 0.5)
		t.check(first.first == true and first.speciesId == KOI and first.size == "Standard" and first.mutation == "Natural", "the scripted first catch: a Standard Natural Sunstar Koi")
		t.check(first.yieldPct == 100 and first.catchMeters == 0 and first.rate == "1" and first.payout == "20", "ticket 1: 100 %, $1/s, catchMeters 0")
		t.check(profile.pendingCatch.yieldPct == 100 and profile.pendingCatch.catchMeters == 0 and profile.pendingCatch.uid == first.uid, "the pending record")
		w.decide(p, "Dock", 1)
		local docked = w.notice(p, "Docked")
		t.check(docked.slot == 1 and docked.rate == "1" and docked.yieldPct == 100 and docked.catchMeters == 0, "Docked carries it")
		-- an identical Koi with ticket 10,000 = 400 %
		w.fire("Preview", p, "species", KOI)
		w.fire("Preview", p, "yieldTicket", 10000)
		local second = w.lift(p, 2, 0.5)
		t.check(second.first == false and second.speciesId == KOI and second.size == "Standard" and second.mutation == "Natural", "an identical Koi")
		t.check(second.yieldPct == 400 and second.catchMeters == 0 and second.rate == "4" and second.payout == "80", "ticket 10,000: 400 %, $4/s, Release would pay $80")
		t.check(profile.pendingCatch.yieldPct == 400 and profile.pendingCatch.uid == second.uid, "the pending record")
		t.equal(w.snap(p).pending.rate, "4", "the pending Result in the snapshot")
		w.decide(p, "Dock", 5) -- any slot: the roll belongs to the copy, not to the slot
		docked = w.notice(p, "Docked")
		t.check(docked.slot == 5 and docked.rate == "4" and docked.yieldPct == 400 and docked.catchMeters == 0, "docked in slot 5 as the same copy")
		local snap = w.snap(p)
		t.check(snap.slots[1].rate == "1" and snap.slots[5].rate == "4", "$1/s and $4/s")
		t.equal(snap.rate, "5", "$5/s together")
		t.check(snap.slots[1].sell == "20" and snap.slots[5].sell == "80", "sell = 20 s of that copy's rate")
		t.check(snap.slots[1].yieldPct == 100 and snap.slots[5].yieldPct == 400 and snap.slots[5].catchMeters == 0, "the rows carry yieldPct / catchMeters")
		t.check(snap.slots[1].size == snap.slots[5].size and snap.slots[1].mutation == snap.slots[5].mutation and snap.slots[1].speciesId == snap.slots[5].speciesId, "identical to look at")
		t.check(type(snap.specimen) == "table" and #snap.specimen.yields == 9, "the snapshot carries the earnings-roll disclosure")
		-- the forced ticket was used once: the next catch draws the server's own (the harness: 1)
		w.fire("Preview", p, "species", KOI)
		local third = w.lift(p, 3, 0.5)
		t.check(third.yieldPct == 100 and third.rate == "1", "the next catch draws its own ticket")
		w.decide(p, "Release")
		local released = w.notice(p, "Released")
		t.check(released.coins == "20" and released.yieldPct == 100, "Released: 20 s of $1/s")
		-- a settlement: exactly what a client computes from the snapshot
		local s1 = w.snap(p)
		w.wait(10)
		local s2 = w.snap(p)
		local elapsedMs = math.floor(s2.serverTime * 1000) - math.floor(s1.serverTime * 1000)
		local wantCoins, wantMilli = Cash.settle(s1.coins, "5", elapsedMs, s1.milli)
		t.check(s2.coins == wantCoins and s2.milli == wantMilli, "income at exactly $5/s for " .. elapsedMs .. " ms")
		-- rich: x2 once on the sum, never on a copy
		w.fire("Preview", p, "pass", "rich", true)
		snap = w.snap(p)
		t.equal(snap.rate, "10", "$10/s with rich")
		t.check(snap.slots[1].rate == "1" and snap.slots[5].rate == "4" and snap.slots[5].sell == "80", "the copies' own rates and payouts are untouched")
		local s3 = w.snap(p)
		w.wait(4)
		local s4 = w.snap(p)
		elapsedMs = math.floor(s4.serverTime * 1000) - math.floor(s3.serverTime * 1000)
		wantCoins, wantMilli = Cash.settle(s3.coins, "10", elapsedMs, s3.milli)
		t.check(s4.coins == wantCoins and s4.milli == wantMilli, "income at exactly $10/s")
		-- bad tickets are refused; nil gives the roll back to the server
		for _, bad in ipairs({ 0, 10001, 1.5, -3, "5", true }) do
			w.clear()
			w.fire("Preview", p, "yieldTicket", bad)
			t.equal(w.denied(p), "BadArguments", "yieldTicket " .. tostring(bad))
		end
		w.fire("Preview", p, "yieldTicket", 10000)
		w.fire("Preview", p, "yieldTicket", nil)
		w.fire("Preview", p, "species", KOI)
		local fourth = w.lift(p, 4, 0.5)
		t.equal(fourth.yieldPct, 100, "nil: the server's own roll again")
		w.decide(p, "Release")
		-- a queue of server tickets: every boundary of the yield table through a real lift
		local seq = 4
		for _, row in ipairs({ { 3000, 100, "1" }, { 3001, 115, "1" }, { 6001, 150, "2" }, { 8201, 200, "2" }, { 9001, 250, "3" }, { 9800, 300, "3" }, { 9801, 400, "4" } }) do
			seq += 1
			w.yieldTickets = { row[1] }
			w.fire("Preview", p, "species", KOI)
			local r = w.lift(p, seq, 0.5)
			t.check(r.yieldPct == row[2] and r.rate == row[3] and r.payout == tostring(20 * tonumber(row[3])), "ticket " .. row[1] .. " = " .. row[2] .. " % = $" .. row[3] .. "/s")
			w.decide(p, "Release")
		end
		-- save, leave, rejoin
		local uid5 = w.snap(p).slots[5].uid
		w.leave(p)
		local doc = w.backend.docs.u_41
		t.check(doc.version == 5 and doc.data.schema == 5, "saved as version 5")
		t.check(doc.data.slots[5].yieldPct == 400 and doc.data.slots[5].catchMeters == 0 and doc.data.slots[1].yieldPct == 100 and doc.data.slots[5].rate == nil, "the roll is in the save; no rate is")
		local saved = doc.data.coins
		w.wait(3600) -- an hour away
		local back = w.join(41)
		local again = w.last("Snapshot", back)
		t.check(again.slots[1].rate == "1" and again.slots[5].rate == "4" and again.slots[5].yieldPct == 400 and again.slots[5].catchMeters == 0, "the same two copies after the rejoin")
		t.equal(again.coins, saved, "nothing is paid for the hour away")
		t.equal(again.rate, again.passes.rich and "10" or "5", "the tank rate after the rejoin")
		-- selling the +4 copy pays 20 s of ITS rate
		w.fire("Tank", back, "sell", { slot = 5, uid = again.slots[5].uid })
		local sold = w.notice(back, "Sold")
		t.check(sold ~= nil and sold.coins == "80" and sold.rate == "4" and sold.yieldPct == 400 and sold.catchMeters == 0, "Sold: $80 for the 400 % Koi")
		t.check(uid5 ~= nil and w.snap(back).slots[5] == false and w.snap(back).slots[1].rate == "1", "the slot is free; the other Koi is untouched")
		w.close()

		-- a live server has no Preview remote; a forced remote is refused by the handler itself
		local live = open(t, { isStudio = false })
		t.equal(live.events.Preview, nil, "no Preview remote on a live server")
		live.close()
		local forced = open(t, { isStudio = false, forcePreviewRemote = true })
		local q = forced.join(42)
		forced.fire("Preview", q, "yieldTicket", 10000)
		local plain = forced.lift(q, 1, 0.5)
		t.check(plain.yieldPct == 100 and plain.rate == "1", "a live server ignores the action: the server's own ticket")
		t.equal(forced.LiftService.getProfile(q).pendingCatch.yieldPct, 100, "and so does the record")
		forced.close()
	end

	cases["51 phase 12: catchMeters is the validated landing of that lift (never more than 2 x Strength, inside the caught creature's biome) and only a Void catch has a depth factor: 149,998 m x1, 150,000 m x2, 499,998 m x128, 500,000 m = the Cosmic pool; a stored fish never changes after a deeper or a shallower landing; an earlier zone, a Studio override and the 10 m floor"] = function(t)
		local w = open(t)
		local Cash, B = w.Cash, w.Cash.BigCash
		local p = ready(w, 41)
		local IMP = w.Config.creatures[w.Config.tuning.zones[11].id][1].id
		local base = Cash.rate(IMP)
		t.equal(base, "3" .. string.rep("0", 30), "Duskwing Imp: $3No")
		w.U = 0.5 -- the fished zone's Common
		local seq = 1
		local function catch(strength, ticket)
			w.fire("Preview", p, "strength", strength)
			if ticket then
				w.fire("Preview", p, "yieldTicket", ticket)
			end
			seq += 1
			return w.lift(p, seq, 0.5)
		end
		local a = catch(74999)
		t.check(a.speciesId == IMP and a.depth == 149998 and a.catchMeters == 149998 and a.yieldPct == 100, "a Void Common landed at 149,998 m")
		t.equal(a.rate, base, "149,998 m: the first band, x1")
		w.decide(p, "Dock", 2)
		local b = catch(75000, 10000)
		t.check(b.speciesId == IMP and b.catchMeters == 150000 and b.yieldPct == 400, "landed at 150,000 m with ticket 10,000")
		t.equal(b.rate, B.mulSmall(base, 8), "150,000 m: x2 (and x4 yield)")
		t.equal(b.payout, B.mulSmall(base, 160), "Release would pay 20 s of that")
		w.decide(p, "Dock", 3)
		local c = catch(249999)
		t.check(c.speciesId == IMP and c.catchMeters == 499998 and c.rate == B.mulSmall(base, 128), "499,998 m: the last band, x128")
		w.decide(p, "Dock", 4)
		local d = catch(250000)
		t.check(d.zoneIndex == 12 and d.depth == 500000 and d.catchMeters == 500000, "500,000 m: the Cosmic Ocean")
		t.check(d.rate == Cash.rate(d.speciesId) and d.rate == "5" .. string.rep("0", 35), "its own base ($500Dc), no depth factor")
		w.decide(p, "Dock", 5)
		local function rows(label)
			local snap = w.snap(p)
			t.check(snap.slots[2].rate == base and snap.slots[2].catchMeters == 149998, label .. ": the 149,998 m fish")
			t.check(snap.slots[3].rate == B.mulSmall(base, 8) and snap.slots[3].catchMeters == 150000 and snap.slots[3].yieldPct == 400, label .. ": the 150,000 m fish")
			t.check(snap.slots[4].rate == B.mulSmall(base, 128) and snap.slots[4].catchMeters == 499998, label .. ": the 499,998 m fish")
			t.check(snap.slots[5].rate == "5" .. string.rep("0", 35) and snap.slots[5].catchMeters == 500000, label .. ": the Cosmic fish")
			t.equal(snap.rate, B.add(B.add(B.add(B.add("1", base), B.mulSmall(base, 8)), B.mulSmall(base, 128)), "5" .. string.rep("0", 35)), label .. ": the tank rate")
		end
		rows("after deeper landings")
		-- a shallower later landing changes no stored fish
		local e = catch(60000)
		t.check(e.catchMeters == 120000 and e.rate == base, "back at 120,000 m: x1")
		w.decide(p, "Release")
		rows("after a shallower landing")
		t.equal(w.snap(p).cosmic.bestDepth, 500000, "the depth record is the deepest landing")
		-- an earlier zone picked with the Zone remote is fished near its bottom and stamped inside it
		w.fire("Preview", p, "strength", 250000)
		w.fire("Zone", p, "set", 11)
		t.equal(w.snap(p).specimen.depthFactor, 128, "the disclosure for the next lift: x128")
		seq += 1
		local f = w.lift(p, seq, 0.5)
		t.check(f.zoneIndex == 11 and f.speciesId == IMP and f.catchMeters == math.floor(f.depth) and f.catchMeters >= 450000 and f.catchMeters < 500000, "the Void, picked: landed at " .. tostring(f.catchMeters) .. " m")
		t.equal(f.rate, B.mulSmall(base, 128), "x128")
		w.decide(p, "Release")
		w.fire("Zone", p, "set", nil)
		rows("after fishing an earlier zone")
		-- a Studio species override from another biome saves no landing (a neutral factor)
		w.fire("Preview", p, "species", KOI)
		seq += 1
		local g = w.lift(p, seq, 0.5)
		t.check(g.speciesId == KOI and g.depth == 500000 and g.catchMeters == nil and g.rate == "1" and g.yieldPct == 100, "an override from another biome: catchMeters nil")
		t.equal(w.LiftService.getProfile(p).pendingCatch.catchMeters, nil, "nothing is saved for it")
		w.decide(p, "Release")
		t.equal(w.notice(p, "Released").coins, "20", "released for 20 s of $1/s")
		w.fire("Preview", p, "species", IMP)
		seq += 1
		local i = w.lift(p, seq, 0.5)
		t.check(i.speciesId == IMP and i.catchMeters == nil and i.rate == base, "a Void creature forced at 500,000 m: no landing, x1")
		w.decide(p, "Release")
		-- the 10 m minimum dive of a weak player is stamped as 2 x Strength
		local weak = catch(3)
		t.check(weak.depth == 10 and weak.catchMeters == 6 and weak.zoneIndex == 1, "Strength 3: a 10 m dive, landed at 6 m")
		w.decide(p, "Release")
		rows("at the end")
		w.close()
	end

	cases["52 phase 12: the 100x slam leaves the bait stock untouched, (phase 16) an AUTO lift spends one portion; a bare, an AUTO, a 100x and a baited catch are each stamped once; a failed save spends and commits nothing, a retried save finds the saved catch (one catch, one charge / portion, one roll), a lost answer is folded in once"] = function(t)
		local w = open(t, { store = "memory" })
		local Cash = w.Cash
		local p = ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
		w.fire("Shop", p, "baitEquip", "bread_bite")
		t.equal(w.snap(p).baitShop.portions, 5, "five portions on the chain")
		w.U = 0.5
		local function own(r)
			return Cash.rate(r.speciesId, r.size, r.mutation, 0, r.yieldPct, r.catchMeters)
		end
		-- AUTO (phase 16): it uses the food: one portion, its own ticket, stamped once
		w.fire("Preview", p, "yieldTicket", 4800)
		local auto = slam(w, p, 2, { auto = true })
		t.check(auto.auto == true and auto.baitId == "bread_bite" and auto.portionsLeft == 4 and auto.yieldPct == 115 and auto.catchMeters == 0 and auto.rate == own(auto), "an AUTO lift: 115 %, one portion")
		t.equal(profile.bait.stock.bread_bite, 4, "AUTO spends one portion")
		local autoDoc = w.backend.docs.u_41.data
		t.check(autoDoc.bait.stock.bread_bite == 4 and autoDoc.pendingCatch.uid == auto.uid and autoDoc.pendingCatch.yieldPct == 115 and autoDoc.bait.lastSlam.auto == true, "the AUTO catch and its debit are one write")
		w.decide(p, "Release")
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 }) -- five again for the rest of the case
		-- the 100x slam: no food, one charge, its ticket saved with the catch in ONE write
		w.fire("Preview", p, "charges", 3)
		w.fire("Preview", p, "yieldTicket", 10000)
		local calls = w.backend.calls
		local big = slam(w, p, 3, { boosted = true })
		t.check(big.boosted == true and big.baitId == nil and big.yieldPct == 400 and big.catchMeters == 0 and big.rate == own(big), "a 100x slam: 400 %")
		t.check(profile.bait.stock.bread_bite == 5 and profile.bait.equipped == "bread_bite", "the 100x slam leaves the stock untouched")
		t.equal(profile.LuckyShop.charges, 2, "one charge")
		local doc = w.backend.docs.u_41
		t.check(doc.data.pendingCatch.serial == big.serial and doc.data.pendingCatch.yieldPct == 400 and doc.data.LuckyShop.charges == 2, "catch, roll and charge in the same document")
		t.check(w.backend.calls > calls, "an atomic write")
		w.decide(p, "Dock", 2)
		t.check(w.snap(p).slots[2].yieldPct == 400 and w.snap(p).slots[2].rate == big.rate, "docked as the same record")
		-- a manual baited slam: one portion, the specimen BaitService committed is the one that is saved
		w.fire("Preview", p, "yieldTicket", 9800)
		local fed = slam(w, p, 4)
		t.check(fed.baitId == "bread_bite" and fed.portionsLeft == 4 and fed.yieldPct == 300 and fed.catchMeters == 0 and fed.rate == own(fed), "a baited slam: 300 %")
		doc = w.backend.docs.u_41
		local lastSlam = doc.data.bait.lastSlam
		t.check(lastSlam.yieldPct == 300 and lastSlam.uid == fed.uid and lastSlam.size == fed.size and lastSlam.mutation == fed.mutation and lastSlam.catchMeters == 0, "BaitService's result carries the specimen")
		t.check(doc.data.pendingCatch.yieldPct == 300 and doc.data.pendingCatch.uid == fed.uid and doc.data.bait.stock.bread_bite == 4, "and the same write holds the catch and the debit")
		w.decide(p, "Dock", 3)

		-- the store is down: a 100x slam and a baited slam commit nothing and spend nothing
		local catches, results = profile.catches, w.count("Result", p)
		w.backend.fail = "before"
		w.fire("Preview", p, "yieldTicket", 10000)
		w.fire("Begin", p, 5, { boosted = true })
		w.wait(0.5)
		w.fire("Release", p, 5, 550, false)
		task.wait(1.3)
		t.equal(w.denied(p), "SaveFailed", "the 100x slam is refused")
		t.check(profile.LuckyShop.charges == 2 and profile.pendingCatch == nil and profile.catches == catches, "no charge, no catch")
		w.fire("Begin", p, 6)
		w.wait(0.5)
		w.fire("Release", p, 6, 550, false)
		task.wait(1.3)
		t.equal(w.denied(p), "SaveFailed", "the baited slam is refused")
		t.check(profile.bait.stock.bread_bite == 4 and profile.pendingCatch == nil and profile.catches == catches, "no portion, no catch")
		t.equal(w.count("Result", p), results, "no Result")
		w.backend.fail = nil

		-- a retried save (the write landed, its answer did not; the retry with the SAME serial finds it)
		w.fire("Preview", p, "yieldTicket", 10000)
		w.backend.fail = "after"
		w.backend.failRead = true
		w.fire("Begin", p, 7, { boosted = true })
		w.wait(0.5)
		w.fire("Release", p, 7, 550, false) -- the first CommitSlam fails; the handler waits one second
		w.backend.fail = nil
		w.backend.failRead = false
		w.Y = 6001 -- (a second roll would be 150 %: there is none)
		task.wait(1.4)
		local retried = w.last("Result", p)
		t.check(retried ~= nil and retried.seq == 7 and retried.boosted == true, "the retry returned the saved catch")
		t.check(retried.yieldPct == 400 and retried.rate == own(retried), "with the roll of the first attempt")
		t.check(profile.LuckyShop.charges == 1 and profile.catches == catches + 1, "one charge and one catch, not two")
		t.check(profile.pendingCatch.serial == retried.serial and profile.pendingCatch.yieldPct == 400 and profile.pendingCatch.uid == retried.uid, "one pending record")
		w.decide(p, "Dock", 4)
		w.Y = nil
		-- the same for a baited slam
		w.fire("Preview", p, "yieldTicket", 9500)
		w.backend.fail = "after"
		w.backend.failRead = true
		w.fire("Begin", p, 8)
		w.wait(0.5)
		w.fire("Release", p, 8, 550, false)
		w.backend.fail = nil
		w.backend.failRead = false
		w.Y = 1
		task.wait(1.4)
		local fedAgain = w.last("Result", p)
		t.check(fedAgain ~= nil and fedAgain.seq == 8 and fedAgain.baitId == "bread_bite" and fedAgain.yieldPct == 250, "the retried baited slam: the saved catch, 250 %")
		t.check(profile.bait.stock.bread_bite == 3 and profile.catches == catches + 2 and fedAgain.portionsLeft == 3, "one portion and one catch, not two")
		w.decide(p, "Dock", 5)
		w.Y = nil

		-- a lost answer nobody could confirm: refused now, folded in once by the next write
		w.fire("Preview", p, "yieldTicket", 10000)
		w.backend.fail = "after"
		w.backend.failRead = true
		w.fire("Begin", p, 9)
		w.wait(0.5)
		w.fire("Release", p, 9, 550, false)
		task.wait(1.4)
		t.equal(w.denied(p), "SaveFailed", "unknown: refused, nothing more is rolled")
		w.backend.fail = nil
		w.backend.failRead = false
		local stored = w.backend.docs.u_41.data
		t.check(stored.bait.stock.bread_bite == 2 and stored.pendingCatch.yieldPct == 400, "the store has the debit and the stamped catch")
		t.check(profile.bait.stock.bread_bite == 3 and profile.catches == catches + 2 and profile.pendingCatch == nil, "the live profile does not know yet")
		w.fire("Preview", p, "coins", 40)
		local q = baitQuote(t, w, p, "bread_bite")
		w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
		t.equal(w.notice(p, "Bought").stock, 7, "3 - 1 (the slam whose answer was lost) + 5")
		t.equal(profile.catches, catches + 3, "its catch is counted, once")
		t.equal(profile.pendingCatch, nil, "and settled")
		local folded = profile.slots[6]
		t.check(folded and folded.yieldPct == 400 and folded.paid == true and folded.speciesId == stored.pendingCatch.speciesId and folded.size == stored.pendingCatch.size, "in the first free slot with the roll that was saved")
		t.check(profile.slots[7] == false and profile.slots[8] == false, "exactly one copy of it")
		-- earnings are never doubled: the tank rate is the sum of the copies, each uid once
		local snap = w.snap(p)
		local sum, seen = "0", {}
		for i = 1, #snap.slots do
			local row = snap.slots[i]
			if row then
				t.check(not seen[row.uid], "uid " .. tostring(row.uid) .. " sits in one slot")
				seen[row.uid] = true
				t.equal(row.rate, Cash.rate(row.speciesId, row.size, row.mutation, 0, row.yieldPct, row.catchMeters), "slot " .. i .. " earns its own record's rate")
				sum = Cash.BigCash.add(sum, row.rate)
			end
		end
		t.equal(snap.rate, sum, "the tank rate is the sum of the copies")
		t.check(snap.lucky.charges == 1 and snap.baitShop.portions == 7, "charges and portions")
		w.close()
	end

	cases["53 phase 12 disclosure: the snapshot, a bait quote and a 100x slam offer carry `specimen` (sizes, mutations, yields, Void bands, depth factor, Cosmic multiplier); a quote's token pins the depth factor and the Cosmic multiplier (Stale when they changed, nothing spent) and the exact price"] = function(t)
		local w = open(t)
		local p = ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		local function whole(info, label)
			t.check(type(info) == "table" and info.totalPerRoll == 10000 and info.rounding == "halfUpOnce" and info.cosmicOnlyIn == 12, label .. ": the disclosure")
			for _, key in ipairs({ "sizes", "mutations", "yields" }) do
				local sum = 0
				for _, row in ipairs(info[key]) do
					sum += row.weight
				end
				t.equal(sum, 10000, label .. ": " .. key .. " sum to 10,000")
			end
			t.check(#info.sizes == 4 and #info.mutations == 4 and #info.yields == 9 and info.yields[9].pct == 400 and info.yields[9].weight == 200, label .. ": the three tables")
		end
		local snap = w.snap(p)
		whole(snap.specimen, "snapshot")
		t.check(snap.specimen.depthFactor == 1 and snap.specimen.targetMeters == 0 and snap.specimen.cosmicMultiplier == 1 and #snap.specimen.voidBands == 0, "Shallows: no factor")
		local q = baitQuote(t, w, p, "bread_bite")
		whole(q.specimen, "bait quote")
		t.check(q.specimen.depthFactor == 1 and q.specimen.targetMeters == 0 and q.specimen.cosmicMultiplier == 1, "quote: Shallows")
		t.check(#q.variants.sizes == 4 and q.pools.selected ~= nil and q.price == "40", "the quote's old fields are still there")
		w.fire("Shop", p, "offer", "slam_1")
		local key, offer = w.last("ShopOffer", p)
		t.check(key == "slam_1" and type(offer) == "table" and offer.regular ~= nil and offer.boosted ~= nil and offer.luck ~= nil, "the 100x slam offer")
		whole(offer.specimen, "slam offer")
		w.fire("Shop", p, "offer", "pearl_1")
		local _, pearl = w.last("ShopOffer", p)
		t.check(type(pearl) == "table" and pearl.specimen == nil and pearl.perOpen ~= nil, "a Cosmic Pearl offer is no catch: no specimen table")
		-- the Void: bands and the factor of the landing the next lift would record
		local price = w.Cash.Income.bait.voidberry
		w.fire("Preview", p, "strength", 75000)
		w.fire("Preview", p, "landed", 100000)
		w.fire("Preview", p, "coins", price)
		local v = baitQuote(t, w, p, "voidberry")
		whole(v.specimen, "Void quote")
		t.check(v.specimen.depthFactor == 2 and v.specimen.targetMeters == 150000 and #v.specimen.voidBands == 8, "150,000 m: x2, eight bands")
		t.check(v.specimen.voidBands[1].minMeters == 100000 and v.specimen.voidBands[1].multiplier == 1 and v.specimen.voidBands[8].maxMeters == 499999 and v.specimen.voidBands[8].multiplier == 128, "the first and the last band")
		t.check(type(v.key) == "string" and v.price == price, "a token for the exact price")
		w.fire("Shop", p, "offer", "slam_1")
		_, offer = w.last("ShopOffer", p)
		t.check(offer.specimen.depthFactor == 2 and #offer.specimen.voidBands == 8, "the slam offer says the same")
		t.equal(w.snap(p).specimen.depthFactor, 2, "and so does the snapshot")
		-- the player trains into the next band before confirming: the token is stale, nothing is spent
		w.fire("Preview", p, "strength", 100000)
		w.fire("Shop", p, "baitBuy", { id = "voidberry", key = v.key })
		t.equal(w.denied(p), "Stale", "the depth factor changed: Stale")
		t.check(profile.bait.stock.voidberry == nil and profile.coins == price, "nothing spent")
		local v2 = baitQuote(t, w, p, "voidberry")
		t.check(v2.specimen.depthFactor == 4 and v2.specimen.targetMeters == 200000, "200,000 m: x4")
		-- ... or buys a Cosmic rank: stale again
		w.fire("Preview", p, "cosmic", 1)
		w.fire("Shop", p, "baitBuy", { id = "voidberry", key = v2.key })
		t.equal(w.denied(p), "Stale", "the Cosmic multiplier changed: Stale")
		t.check(profile.bait.stock.voidberry == nil and profile.coins == price, "nothing spent")
		local v3 = baitQuote(t, w, p, "voidberry")
		t.check(v3.specimen.cosmicMultiplier == 10 and v3.specimen.depthFactor == 4, "x10 on Cosmic creatures, x4 depth")
		w.fire("Shop", p, "baitBuy", { id = "voidberry", key = v3.key })
		local bought = w.notice(p, "Bought")
		t.check(bought ~= nil and bought.id == "voidberry" and bought.price == price and bought.stock == 5, "the fresh quote buys the pack at the exact price")
		t.equal(w.snap(p).coins, "0", "exact change")
		w.close()
	end
end
