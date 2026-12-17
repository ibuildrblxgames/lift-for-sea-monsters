--!nonstrict
-- SERVER5 working tool (Edit mode only, NOT part of the game): the phase 12 FISH integration cases
-- (the owner's Ocean-Economy kit: one earnings roll per fish), a child of ZCases. ZCases calls the
-- function below with its `cases` table and its helpers, so these run in the same H.run as the
-- others. Every case drives a fresh LiftService through its remotes exactly as a client would.
--   w.Y / w.yieldTickets  the harness' stand-in for the earnings ticket (default 1 = 100 %)
--   Preview "yieldTicket" the Studio-only action that fixes the ticket of the next catch
return function(cases, h)
	local open, ready = h.open, h.ready
	-- (phase 17: the cases 52 (bait stock through AUTO / 100x / baited catches) and 53 (the quote
	-- token of the old Bait Shop) are RETIRED with the portions and the quote tokens; their ground
	-- under the new rules is covered by ZCases.Fish17.)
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
		t.check(doc.version == 6 and doc.data.schema == 6, "saved as version 6")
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
		-- (phase 17) a Studio species override from another biome is stamped at the entry depth of
		-- ITS OWN biome (a neutral factor), never at this lift's landing
		w.fire("Preview", p, "species", KOI)
		seq += 1
		local g = w.lift(p, seq, 0.5)
		t.check(g.speciesId == KOI and g.depth == 500000 and g.catchMeters == 0 and g.zoneIndex == 1 and g.rate == "1" and g.yieldPct == 100, "an override from another biome: the Shallows' entry depth")
		t.check(g.oddsText == nil and g.oddsN == nil, "no odds figure for a fish that was not in this lift's pool")
		t.equal(w.LiftService.getProfile(p).pendingCatch.catchMeters, 0, "saved with it")
		w.decide(p, "Release")
		t.equal(w.notice(p, "Released").coins, "20", "released for 20 s of $1/s")
		w.fire("Preview", p, "species", IMP)
		seq += 1
		local i = w.lift(p, seq, 0.5)
		t.check(i.speciesId == IMP and i.catchMeters == 100000 and i.rate == base, "a Void creature forced at 500,000 m: the Void's entry depth, x1")
		w.decide(p, "Release")
		-- the 10 m minimum dive of a weak player is stamped as 2 x Strength
		local weak = catch(3)
		t.check(weak.depth == 10 and weak.catchMeters == 6 and weak.zoneIndex == 1, "Strength 3: a 10 m dive, landed at 6 m")
		w.decide(p, "Release")
		rows("at the end")
		w.close()
	end

end
