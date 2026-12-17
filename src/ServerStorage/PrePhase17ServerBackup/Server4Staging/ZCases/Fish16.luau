--!nonstrict
-- SERVER working tool (Edit mode only, NOT part of the game): the phase 16 integration cases, a child
-- of ZCases like Fish12. ZCases calls the function below with its `cases` table and its helpers, so
-- these run in the same H.run as the others. Every case drives a fresh LiftService through its
-- remotes exactly as a client would.
--   60  AUTO uses the equipped bait (the owner's decision): one portion, base + bonus, never Perfect,
--       never Royal Feast; bare / restricted / no stock = the base; the 100x slam and the first catch
--   61  the same with a data store: one atomic write, a store that is down, a retried save, a lost answer
--   62  Result.oddsN / oddsText / oddsParts = the product of the rolls that really happened
--   63  the scripted first catch: species share x earnings roll
-- Expected odds are worked out from the LITERAL weights below, never from the modules under test.
return function(cases, h)
	local open, ready, baitQuote, lastSetBait = h.open, h.ready, h.baitQuote, h.lastSetBait
	local KOI = "01-Sunstar-Koi"

	local TIERS = { 66000, 24000, 8000, 1800, 199, 1 } -- the last four x the lift's luck
	local SIZE = { Standard = 8500, Large = 1250, Giant = 240, Colossal = 10 }
	local MUTATION = { Natural = 9600, Gilded = 300, Prismatic = 90, Celestial = 10 }
	local YIELD = { [100] = 3000, [115] = 1800, [130] = 1200, [150] = 1200, [175] = 1000, [200] = 800, [250] = 500, [300] = 300, [400] = 200 }
	local SIZES = { "Standard", "Large", "Giant", "Colossal" }
	local MUTATIONS = { "Natural", "Gilded", "Prismatic", "Celestial" }
	local PCTS = { 100, 115, 130, 150, 175, 200, 250, 300, 400 }
	local TICKETS = { 1, 3001, 4801, 6001, 7201, 8201, 9001, 9501, 9801 } -- the first ticket of each earnings roll
	-- a uniform that rolls each size / mutation (the variant stream) and each rarity at luck 2 or 3
	local SIZE_U = { Standard = 0.5, Large = 0.9, Giant = 0.98, Colossal = 0.9995 }
	local MUTATION_U = { Natural = 0.5, Gilded = 0.97, Prismatic = 0.995, Celestial = 0.9995 }
	local TIER_U = { 0.3, 0.7, 0.9, 0.985, 0.9995, 0.999995 }

	local function close(a, b)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= 1e-12 * math.max(math.abs(a), math.abs(b))
	end
	local function share(tier, L)
		local total = 0
		for i, weight in ipairs(TIERS) do
			total = total + (i >= 3 and weight * L or weight)
		end
		return (tier >= 3 and TIERS[tier] * L or TIERS[tier]) / total
	end

	-- Begin, hold, Release; returns the Result (`options`: { auto = true } | { boosted = true } | nil)
	local function slam(w, p, seq, options, hold)
		if options then
			w.fire("Begin", p, seq, options)
		else
			w.fire("Begin", p, seq)
		end
		w.wait(hold or 0.5)
		w.fire("Release", p, seq, (hold or 0.5) * 1000 + 50, false)
		return (w.last("Result", p))
	end

	-- Every check of a Result's exact-specimen odds against the literal weights. `scripted`: the
	-- scripted first catch (species share x earnings roll only). Returns the expected N.
	local function exact(t, r, label, scripted)
		local s = share(r.tier, r.luck)
		local chance = s * YIELD[r.yieldPct] / 10000
		if not scripted then
			chance = chance * (SIZE[r.size] / 10000) * (MUTATION[r.mutation] / 10000)
		end
		local n = 1 / chance
		t.check(type(r.oddsN) == "number" and close(r.oddsN, n), label .. ": oddsN = " .. tostring(r.oddsN) .. ", wanted " .. tostring(n))
		t.check(r.oddsN >= 1, label .. ": oddsN >= 1")
		t.check(type(r.oddsText) == "string" and r.oddsText ~= "1 in 1", label .. ": oddsText is a text and not '1 in 1' (" .. tostring(r.oddsText) .. ")")
		local digits = string.match(r.oddsText, "^1 in ([%d,%.]+)$")
		t.check(digits ~= nil, label .. ": oddsText reads '1 in N' (" .. r.oddsText .. ")")
		local plain = string.gsub(digits, ",", "")
		local number = tonumber(plain)
		if n >= 100 then
			t.check(number == math.floor(r.oddsN + 0.5) and not string.find(digits, ".", 1, true), label .. ": a whole number from 100 up (" .. r.oddsText .. ")")
			local _, commas = string.gsub(digits, ",", "")
			t.check(commas == math.floor((#plain - 1) / 3) and (commas == 0 or string.match(digits, "^%d%d?%d?,%d%d%d") ~= nil), label .. ": thousands separators (" .. r.oddsText .. ")")
		else
			t.check(math.abs(number - r.oddsN) <= 0.005 + 1e-9 and not string.find(digits, ",", 1, true), label .. ": at most two decimals below 100 (" .. r.oddsText .. ")")
			local decimals = string.match(digits, "%.(%d+)$")
			t.check(decimals == nil or (#decimals <= 2 and string.sub(decimals, -1) ~= "0"), label .. ": no more than two decimals, no trailing zero (" .. r.oddsText .. ")")
		end
		local parts = r.oddsParts
		t.check(type(parts) == "table" and close(parts.species, s) and close(parts.yield, YIELD[r.yieldPct] / 10000), label .. ": oddsParts.species / yield")
		if scripted then
			t.check(parts.size == nil and parts.mutation == nil, label .. ": a scripted size / mutation is not a roll")
		else
			t.check(close(parts.size, SIZE[r.size] / 10000) and close(parts.mutation, MUTATION[r.mutation] / 10000), label .. ": oddsParts.size / mutation")
		end
		-- the rarity's own odds are exactly what they were
		t.check(close(r.chance, s) and close(r.percent, 100 * s), label .. ": chance / percent are still the rarity's own")
		t.equal(r.oneIn, math.max(1, math.floor(1 / r.chance + 0.5)), label .. ": oneIn is still the rarity's own")
		return n
	end

	cases["60 phase 16: AUTO uses the equipped bait: one portion per committed AUTO lift and luck = base + bonus, never a Perfect and never Royal Feast (manual slams keep both); the scripted first catch never uses food; a 100x slam is exactly 100 and spends no portion; a restricted player, a refusal at the commit and a bare chain are base-luck AUTO lifts that spend nothing; the last portion clears the selection"] = function(t)
		local w = open(t, { pier = true })
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		w.U = 0.5
		-- the scripted first catch never uses food, AUTO or not
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
		w.fire("Shop", p, "baitEquip", "bread_bite")
		t.check(profile.bait.equipped == "bread_bite" and profile.catches == 0, "Bread Bite on the chain before the first catch")
		local first = slam(w, p, 1, { auto = true })
		t.check(first ~= nil and first.first == true and first.speciesId == KOI and first.baitId == nil and first.portionsLeft == nil, "the scripted first catch uses no food")
		t.check(profile.bait.stock.bread_bite == 5 and profile.bait.lastSlam == nil, "and spends no portion")
		w.decide(p, "Dock", 1)
		-- AUTO with food: base + bonus, one portion
		local snap = w.snap(p)
		t.check(snap.luck.base == 2 and snap.luck.bonus == 1 and snap.luck.normal == 3 and snap.luck.perfect == 4.5 and snap.luck.auto == 3 and snap.luck.boosted == 100, "snapshot.luck: AUTO = 2 + 1")
		local quote = baitQuote(t, w, p, "bread_bite")
		t.check(quote.pools.auto.multiplier == 3 and quote.luck.auto == 3, "the Bait Shop quote says what AUTO gets")
		local results = w.count("Result", p)
		local r = slam(w, p, 2, { auto = true })
		w.fire("Release", p, 2, 550, false) -- the same message again
		t.equal(w.count("Result", p), results + 1, "one Result")
		t.check(r.seq == 2 and r.auto == true and r.baitId == "bread_bite" and r.portionsLeft == 4, "the AUTO lift used the food")
		t.check(r.luck == 3 and r.normalLuck == 3 and r.luckBase == 2 and r.perfect == false and r.timingLuck == 1 and r.feast == false and r.boosted == false and r.multiplier == 1, "luck 2 + 1: no Perfect, no Feast")
		t.check(r.bait.id == "bread_bite" and r.bait.name == "Bread Bite", "Result.bait names the food")
		t.equal(profile.bait.stock.bread_bite, 4, "exactly one portion")
		t.check(profile.pendingCatch.baitSerial == profile.bait.lastSlam.serial and profile.bait.lastSlam.auto == true and profile.pendingCatch.paid == true, "the catch and the debit are one record")
		t.equal(r.speciesId, quote.pools.auto.outcomes[r.tier].id, "the creature of the quoted AUTO row")
		t.equal(r.percent, quote.pools.auto.outcomes[r.tier].percent, "the quoted chance")
		t.equal(r.percent, w.CatchMath.odds(1, 3)[r.tier].percent, "the chance of its rarity at luck 3")
		snap = w.last("Snapshot", p)
		t.check(snap.pending.baitId == "bread_bite" and snap.pending.auto == true and snap.pending.portionsLeft == 4, "snapshot.pending carries the food")
		t.check(snap.baitShop.portions == 4 and snap.luck.auto == 3, "four portions left on the chain")
		w.decide(p, "Release")
		-- Aurora + Royal Feast owned and on: manual slams get Feast and Perfect, AUTO gets neither
		w.fire("Preview", p, "aurora", true)
		w.fire("Preview", p, "feastOwned", true)
		w.fire("Shop", p, "feastSet", true)
		snap = w.snap(p)
		t.check(snap.luck.feast == true and snap.luck.normal == 12 and snap.luck.perfect == 18 and snap.luck.auto == 6, "Feast on: manual 12 / 18, AUTO 5 + 1")
		r = slam(w, p, 3, { auto = true }, 1.1) -- released in the Perfect window
		t.check(r.seq == 3 and r.auto == true and r.luck == 6 and r.normalLuck == 6 and r.luckBase == 5 and r.perfect == false and r.timingLuck == 1 and r.feast == false, "AUTO in the Perfect window with Feast on: still 5 + 1")
		t.check(r.baitId == "bread_bite" and r.portionsLeft == 3 and profile.bait.stock.bread_bite == 3, "one more portion")
		w.decide(p, "Release")
		r = slam(w, p, 4, nil, 1.1)
		t.check(r.seq == 4 and r.auto == false and r.feast == true and r.perfect == true and r.luck == 18 and r.baitId == "bread_bite" and r.portionsLeft == 2, "a manual Perfect slam right after: (5 + 1) x 1.5 x 2")
		w.decide(p, "Release")
		-- a 100x slam: exactly 100, no portion, the food stays
		w.fire("Preview", p, "charges", 1)
		local big = slam(w, p, 5, { boosted = true })
		t.check(big.seq == 5 and big.boosted == true and big.luck == 100 and big.multiplier == 100 and big.baitId == nil and big.portionsLeft == nil and big.auto == false and big.feast == false, "a 100x slam: exactly 100")
		t.check(profile.bait.stock.bread_bite == 2 and profile.bait.equipped == "bread_bite", "no portion, the food stays on the chain")
		w.decide(p, "Release")
		w.fire("Preview", p, "charges", 1)
		big = slam(w, p, 6, { auto = true, boosted = true })
		t.check(big.seq == 6 and big.boosted == true and big.auto == false and big.luck == 100 and big.baitId == nil and profile.bait.stock.bread_bite == 2, "auto + boosted is a 100x slam: no portion")
		w.decide(p, "Release")
		-- a restricted player: AUTO slams as on a bare chain, for free
		w.policyMode = "block"
		w.fire("Preview", p, "eligible", nil)
		snap = w.snap(p)
		t.check(snap.baitShop.eligible == false and snap.luck.auto == 5 and snap.luck.bonus == 0, "restricted: snapshot.luck.auto is the base")
		r = slam(w, p, 7, { auto = true })
		t.check(r.seq == 7 and r.auto == true and r.baitId == nil and r.luck == 5 and r.portionsLeft == nil and profile.bait.stock.bread_bite == 2, "restricted: a base-luck AUTO lift, nothing spent")
		w.decide(p, "Release")
		w.policyMode = "allow"
		w.fire("Preview", p, "eligible", nil)
		t.equal(w.snap(p).luck.auto, 6, "allowed again: 5 + 1")
		-- the policy closes between Begin and Release: the live check at the commit refuses, the
		-- lift runs as a base-luck AUTO lift and spends nothing
		w.fire("Begin", p, 8, { auto = true })
		w.policyMode = "block"
		w.wait(0.5)
		w.fire("Release", p, 8, 550, false)
		r = w.last("Result", p)
		t.check(r.seq == 8 and r.auto == true and r.baitId == nil and r.luck == 5 and r.perfect == false and r.portionsLeft == nil, "refused at the commit: base luck")
		t.equal(profile.bait.stock.bread_bite, 2, "refused at the commit: nothing spent")
		w.decide(p, "Release")
		w.policyMode = "allow"
		w.fire("Preview", p, "eligible", nil)
		-- nothing on the chain: AUTO is the base (Feast is manual-only); the bag is untouched
		w.fire("Shop", p, "baitEquip", false)
		t.equal(w.snap(p).luck.auto, 5, "a bare chain: the base")
		r = slam(w, p, 9, { auto = true })
		t.check(r.seq == 9 and r.auto == true and r.baitId == nil and r.luck == 5 and r.feast == false and r.portionsLeft == nil and profile.bait.stock.bread_bite == 2, "bare-chain AUTO with Feast on: the base, nothing spent")
		w.decide(p, "Release")
		w.fire("Shop", p, "baitEquip", "bread_bite")
		-- a cancelled AUTO charge spends nothing
		w.fire("Begin", p, 10, { auto = true })
		w.fire("Cancel", p, 10)
		t.equal(profile.bait.stock.bread_bite, 2, "a cancelled AUTO lift spends nothing")
		-- the last two portions
		r = slam(w, p, 11, { auto = true })
		t.check(r.seq == 11 and r.baitId == "bread_bite" and r.portionsLeft == 1 and r.luck == 6, "the fourth portion")
		w.decide(p, "Release")
		r = slam(w, p, 12, { auto = true })
		t.check(r.seq == 12 and r.auto == true and r.baitId == "bread_bite" and r.portionsLeft == 0 and r.luck == 6, "the last portion: still rolled with the food")
		snap = w.last("Snapshot", p)
		t.check(snap.baitShop.equipped == nil and snap.baitShop.portions == 0 and snap.luck.auto == 5 and snap.luck.bonus == 0, "the last portion cleared the selection")
		t.equal(lastSetBait(w), 0, "PierBuilder.setBait(0)")
		w.decide(p, "Release")
		r = slam(w, p, 13, { auto = true })
		t.check(r.seq == 13 and r.auto == true and r.baitId == nil and r.luck == 5 and r.portionsLeft == nil, "the next AUTO lift is bare")
		t.equal(profile.bait.stock.bread_bite, 0, "nothing below zero, nothing bought by itself")
		t.equal(profile.catches, 12, "twelve committed lifts, twelve catches")
		w.close()
	end

	cases["61 phase 16: AUTO with food on a profile backed by the data store: the catch and its one-portion debit are ONE atomic write; a store that is down commits and spends nothing; a retried save finds the saved catch (one catch, one portion, one roll; a repeated Release changes nothing); a lost answer is refused and folded in exactly once"] = function(t)
		local w = open(t, { store = "memory" })
		local p = ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
		w.fire("Shop", p, "baitEquip", "bread_bite")
		t.equal(w.snap(p).baitShop.portions, 5, "five portions on the chain")
		w.U = 0.5
		local AUTO = { auto = true }
		-- one atomic write: the catch, BaitService's record and the debit
		w.fire("Preview", p, "yieldTicket", 9800)
		local calls = w.backend.calls
		local fed = slam(w, p, 2, AUTO)
		t.check(fed ~= nil and fed.seq == 2 and fed.auto == true and fed.baitId == "bread_bite" and fed.portionsLeft == 4 and fed.yieldPct == 300 and fed.luck == 3, "an AUTO lift with food: luck 3, 300 %")
		t.check(w.backend.calls > calls, "an atomic write")
		local doc = w.backend.docs.u_41.data
		t.check(doc.bait.stock.bread_bite == 4 and doc.bait.lastSlam.auto == true and doc.bait.lastSlam.uid == fed.uid and doc.bait.lastSlam.yieldPct == 300, "the store has the debit and BaitService's record")
		t.check(doc.pendingCatch.uid == fed.uid and doc.pendingCatch.baitSerial == doc.bait.lastSlam.serial and doc.pendingCatch.paid == true and doc.pendingCatch.yieldPct == 300, "and the catch, in the same document")
		w.decide(p, "Dock", 2)
		-- the store is down: nothing is committed and nothing is spent
		local catches, results = profile.catches, w.count("Result", p)
		w.backend.fail = "before"
		w.fire("Begin", p, 3, AUTO)
		w.wait(0.5)
		w.fire("Release", p, 3, 550, false)
		task.wait(1.3)
		t.equal(w.denied(p), "SaveFailed", "the AUTO lift is refused")
		t.check(profile.bait.stock.bread_bite == 4 and profile.pendingCatch == nil and profile.catches == catches, "no portion, no catch")
		t.equal(w.count("Result", p), results, "no Result")
		t.equal(w.last("Snapshot", p).state, "Idle", "back to Idle")
		w.backend.fail = nil
		-- a retried save (the write landed, its answer did not; the retry with the SAME serial finds it)
		w.fire("Preview", p, "yieldTicket", 9500)
		w.backend.fail = "after"
		w.backend.failRead = true
		w.fire("Begin", p, 4, AUTO)
		w.wait(0.5)
		w.fire("Release", p, 4, 550, false) -- the first CommitBait fails; the handler waits one second
		w.fire("Release", p, 4, 550, false) -- a repeated Release while the commit is in flight
		w.backend.fail = nil
		w.backend.failRead = false
		w.Y = 1 -- (a second earnings roll would be 100 %: there is none)
		w.U = 0.999999 -- (and a second species roll another creature)
		task.wait(1.4)
		local again = w.last("Result", p)
		t.check(again ~= nil and again.seq == 4 and again.auto == true and again.baitId == "bread_bite" and again.yieldPct == 250, "the retried AUTO lift: the saved catch, 250 %")
		t.equal(again.tier, w.CatchMath.rollTier(0.5, 3), "rolled once, with the first uniform")
		t.check(profile.bait.stock.bread_bite == 3 and profile.catches == catches + 1 and again.portionsLeft == 3, "one portion and one catch, not two")
		t.equal(w.count("Result", p), results + 1, "one Result")
		t.equal(w.backend.docs.u_41.data.bait.stock.bread_bite, 3, "the store agrees: three left")
		w.decide(p, "Dock", 3)
		w.Y = nil
		w.U = 0.5
		-- a lost answer nobody could confirm: refused now, folded in once by the next write
		w.fire("Preview", p, "yieldTicket", 10000)
		w.backend.fail = "after"
		w.backend.failRead = true
		w.fire("Begin", p, 5, AUTO)
		w.wait(0.5)
		w.fire("Release", p, 5, 550, false)
		task.wait(1.4)
		t.equal(w.denied(p), "SaveFailed", "unknown: refused, nothing more is rolled")
		w.backend.fail = nil
		w.backend.failRead = false
		local stored = w.backend.docs.u_41.data
		t.check(stored.bait.stock.bread_bite == 2 and stored.pendingCatch.yieldPct == 400 and stored.bait.lastSlam.auto == true, "the store has the debit and the stamped catch")
		t.check(profile.bait.stock.bread_bite == 3 and profile.catches == catches + 1 and profile.pendingCatch == nil, "the live profile does not know yet")
		w.fire("Preview", p, "coins", 40)
		local q = baitQuote(t, w, p, "bread_bite")
		w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
		t.equal(w.notice(p, "Bought").stock, 7, "3 - 1 (the AUTO lift whose answer was lost) + 5")
		t.equal(profile.catches, catches + 2, "its catch is counted, once")
		t.equal(profile.pendingCatch, nil, "and settled")
		local folded = profile.slots[4]
		t.check(folded and folded.yieldPct == 400 and folded.paid == true and folded.speciesId == stored.pendingCatch.speciesId and folded.size == stored.pendingCatch.size, "in the first free slot with the roll that was saved")
		t.check(profile.slots[5] == false and profile.slots[6] == false, "exactly one copy of it")
		-- the next AUTO lift works as usual
		local nextOne = slam(w, p, 6, AUTO)
		t.check(nextOne ~= nil and nextOne.seq == 6 and nextOne.baitId == "bread_bite" and nextOne.portionsLeft == 6 and profile.bait.stock.bread_bite == 6, "the next AUTO lift: one portion of the seven")
		t.equal(profile.catches, catches + 3, "one more catch")
		w.close()
	end

	cases["62 phase 16: Result.oddsN / oddsText / oddsParts are the true odds of exactly this specimen: species share in the rolled pool x size x mutation x earnings roll for 36 lifts covering every size, mutation, yield and rarity on bare, Perfect, AUTO, baited, AUTO-with-food and 100x lifts; snapshot.pending carries them; oneIn / chance / percent stay the rarity's own; a Studio override from another zone gets no figure"] = function(t)
		local w = open(t)
		local p = ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 9999 })
		local kinds = { "bare", "perfect", "auto", "baited", "autoBait" }
		local seen = { size = {}, mutation = {}, pct = {}, tier = {}, kind = {}, combo = {} }
		local seq = 1
		for i = 0, 35 do
			local kind = kinds[i % 5 + 1]
			local size, mutation = SIZES[i % 4 + 1], MUTATIONS[math.floor(i / 4) % 4 + 1]
			local pct, ticket = PCTS[i % 9 + 1], TICKETS[i % 9 + 1]
			local label = "lift " .. i .. " (" .. kind .. ", " .. size .. " " .. mutation .. " " .. pct .. " %)"
			local food = kind == "baited" or kind == "autoBait"
			w.fire("Shop", p, "baitEquip", food and "bread_bite" or false)
			w.variants = { SIZE_U[size], MUTATION_U[mutation] }
			w.fire("Preview", p, "yieldTicket", ticket)
			w.U = TIER_U[i % 6 + 1]
			seq = seq + 1
			local auto = kind == "auto" or kind == "autoBait"
			local r = slam(w, p, seq, auto and { auto = true } or nil, kind == "perfect" and 1.1 or 0.5)
			t.check(r ~= nil and r.seq == seq, label .. ": a Result")
			t.check(r.size == size and r.mutation == mutation and r.yieldPct == pct, label .. ": the specimen that was rolled (" .. tostring(r.size) .. " " .. tostring(r.mutation) .. " " .. tostring(r.yieldPct) .. ")")
			t.equal(r.luck, (kind == "bare" or kind == "auto") and 2 or 3, label .. ": the luck of the pool")
			t.check(r.auto == auto and (r.baitId == "bread_bite") == food and r.perfect == (kind == "perfect"), label .. ": the kind of lift")
			exact(t, r, label)
			local pending = w.last("Snapshot", p).pending
			t.check(pending ~= nil and pending.oddsN == r.oddsN and pending.oddsText == r.oddsText and pending.catchId == r.catchId, label .. ": snapshot.pending carries the same figure")
			-- nothing about the saved record depends on the caption
			local saved = profile.pendingCatch
			t.check(saved.uid == r.uid and saved.size == size and saved.mutation == mutation and saved.yieldPct == pct and saved.oddsN == nil and saved.oddsText == nil, label .. ": the saved record has no caption")
			seen.size[r.size], seen.mutation[r.mutation], seen.pct[r.yieldPct], seen.tier[r.tier], seen.kind[kind] = true, true, true, true, true
			seen.combo[r.size .. "/" .. r.mutation] = true
			w.decide(p, "Release")
		end
		local function count(set)
			local n = 0
			for _ in pairs(set) do
				n = n + 1
			end
			return n
		end
		t.check(count(seen.size) == 4 and count(seen.mutation) == 4 and count(seen.combo) == 16, "every size x mutation was caught")
		t.equal(count(seen.pct), 9, "every earnings roll was caught")
		t.equal(count(seen.tier), 6, "every rarity was caught")
		t.equal(count(seen.kind), 5, "every kind of lift")
		t.equal(w.variants and #w.variants or 0, 0, "the variant stream was used up exactly: one size and one mutation roll per catch")
		-- the 100x slam: the pool at exactly 100
		w.fire("Shop", p, "baitEquip", "bread_bite")
		w.fire("Preview", p, "charges", 6)
		for i = 1, 6 do
			local size, mutation = SIZES[i % 4 + 1], MUTATIONS[(i + 1) % 4 + 1]
			w.variants = { SIZE_U[size], MUTATION_U[mutation] }
			w.fire("Preview", p, "yieldTicket", TICKETS[i + 2])
			w.U = ({ 0.01, 0.07, 0.5, 0.95, 0.9995, 0.99995 })[i]
			seq = seq + 1
			local r = slam(w, p, seq, { boosted = true })
			local label = "100x slam " .. i
			t.check(r ~= nil and r.seq == seq and r.boosted == true and r.luck == 100 and r.size == size and r.mutation == mutation and r.yieldPct == PCTS[i + 2], label .. ": the specimen that was rolled")
			exact(t, r, label)
			seen.tier["x" .. r.tier] = true
			w.decide(p, "Release")
		end
		t.equal(count(seen.tier), 12, "the six rarities again at 100x")
		-- the figures the owner will see
		w.fire("Shop", p, "baitEquip", false)
		local function shown(U, size, mutation, ticket, hold)
			w.variants = { SIZE_U[size], MUTATION_U[mutation] }
			w.fire("Preview", p, "yieldTicket", ticket)
			w.U = U
			seq = seq + 1
			local r = slam(w, p, seq, nil, hold)
			exact(t, r, "shown " .. seq)
			w.decide(p, "Release")
			return r.oddsText
		end
		t.equal(shown(0.3, "Standard", "Natural", 1, 1.1), "1 in 7.43", "a Standard Natural 100 % Common on a Perfect bare slam")
		t.equal(shown(0.3, "Standard", "Natural", 1), "1 in 6.81", "the same without the Perfect")
		t.equal(shown(0.3, "Standard", "Natural", 10000), "1 in 102", "a Koi with the 400 % earnings roll")
		t.equal(shown(0.9, "Giant", "Gilded", 1), "1 in 31,829", "a Giant Gilded Rare")
		t.equal(shown(0.999995, "Standard", "Celestial", 1), "1 in 215,686,275", "a Celestial Secret")
		t.equal(shown(0.999995, "Colossal", "Celestial", 10000), "1 in 2,750,000,000,000", "the rarest specimen of a bare slam")
		-- Studio preview: a forced species / variant / ticket of the fished zone is captioned as if rolled
		local secret = w.Config.creatures[w.Config.tuning.zones[1].id][6].id
		w.fire("Preview", p, "species", secret, { size = "Colossal", mutation = "Prismatic" })
		w.fire("Preview", p, "yieldTicket", 9501)
		w.U = 0.3
		seq = seq + 1
		local forced = slam(w, p, seq)
		t.check(forced.speciesId == secret and forced.size == "Colossal" and forced.mutation == "Prismatic" and forced.yieldPct == 300, "a previewed Colossal Prismatic Secret")
		exact(t, forced, "the previewed Secret")
		w.decide(p, "Release")
		-- ... and a creature that is not in the rolled pool gets no figure at all
		local elsewhere = w.Config.creatures[w.Config.tuning.zones[2].id][3].id
		w.fire("Preview", p, "species", elsewhere)
		seq = seq + 1
		local outside = slam(w, p, seq)
		t.check(outside.speciesId == elsewhere and outside.oddsN == nil and outside.oddsText == nil and outside.oddsParts == nil, "a creature from another zone: no figure")
		t.check(type(outside.oneIn) == "number" and type(outside.chance) == "number" and type(outside.percent) == "number", "the rarity's own odds are still there")
		w.close()
	end

	cases["63 phase 16: the scripted first catch: Standard / Natural are scripted, so oddsN = 1 / (species share x chance of its earnings roll) for each of the nine earnings rolls (1 in 6.06 at 100 %, 1 in 90.91 at 400 %), manual or AUTO, with or without the Aurora Pearl; the same Koi caught again by a real roll counts all four"] = function(t)
		local w = open(t)
		for i, ticket in ipairs(TICKETS) do
			local p = w.join(100 + i)
			local label = "first catch " .. i .. " (" .. PCTS[i] .. " %)"
			local aurora = i == 5 or i == 6
			if aurora then
				w.fire("Preview", p, "aurora", true)
			end
			w.fire("Preview", p, "yieldTicket", ticket)
			w.variants = nil
			w.U = 0.999995 -- the roll is not used: the first catch is scripted
			local r = slam(w, p, 1, i % 2 == 0 and { auto = true } or nil)
			t.check(r ~= nil and r.first == true and r.speciesId == KOI and r.size == "Standard" and r.mutation == "Natural" and r.yieldPct == PCTS[i], label .. ": the scripted Standard Natural Sunstar Koi")
			t.check(r.perfect == true and r.luck == (aurora and 7.5 or 3), label .. ": it celebrates as a Perfect")
			local n = exact(t, r, label, true)
			local speciesShare = aurora and 66000 / 165000 or 0.55
			t.check(close(n, 1 / (speciesShare * YIELD[PCTS[i]] / 10000)), label .. ": 1 / (" .. speciesShare .. " x " .. YIELD[PCTS[i]] / 10000 .. ")")
			if i == 1 then
				t.equal(r.oddsText, "1 in 6.06", "the first catch at 100 %")
			elseif i == 9 then
				t.equal(r.oddsText, "1 in 90.91", "the first catch at 400 %")
			end
			t.equal(w.last("Snapshot", p).pending.oddsText, r.oddsText, label .. ": snapshot.pending")
			w.decide(p, "Dock", 1)
			-- the same Koi again, by a real roll: all four chances
			w.variants = { 0.5, 0.5 }
			w.fire("Preview", p, "yieldTicket", ticket)
			w.U = 0.3
			local again = slam(w, p, 2)
			t.check(again.first == false and again.speciesId == KOI and again.size == "Standard" and again.mutation == "Natural" and again.yieldPct == PCTS[i], label .. ": the same Koi, rolled")
			exact(t, again, label .. " again", false)
			t.check(again.oddsN > r.oddsN, label .. ": a rolled Standard Natural is rarer than the scripted one")
			w.decide(p, "Release")
			w.leave(p)
		end
		w.close()
	end
end
