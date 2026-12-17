--!nonstrict
-- SLAM23 working tool (Edit mode only, NOT part of the game): the integration cases of phase 23
-- (the owner: "a paid slam stops at Perfect every time"). A child of ZCases: ZCases calls the
-- function below with its `cases` table and its helpers.
--   130  a paid 100x slam is ALWAYS graded Perfect by the server (whatever the client's hold or
--        claim), and its rarity is still rolled at exactly luck 100 (never x1.5); one charge per
--        slam, nothing else spent
--   131  an ordinary lift's Perfect still comes from the server-timed stop only (in / out of the
--        green zone, a lying client gets the server's reading); AUTO is never a Perfect
--   132  a client claiming Perfect (extra arguments, option fields) changes nothing on any route
return function(cases, h)
	local open, ready = h.open, h.ready

	local function charges(w, p, key)
		w.fire("Preview", p, "receipt", key or "slam_3")
		return w.snap(p).lucky.charges
	end

	-- one paid slam: Begin { boosted }, `hold` seconds of server time, Release claiming `claimMs`
	local function paid(w, p, seq, hold, claimMs, options, ...)
		local opts = options or { boosted = true }
		w.fire("Begin", p, seq, opts)
		w.wait(math.max(0, hold - 0.05))
		w.fire("Release", p, seq, claimMs, false, ...)
		local r = w.last("Result", p)
		return (r and r.seq == seq) and r or nil
	end

	-- Profile.charges through the sandbox's own Profile module
	local function chargesOf(w, profile)
		return w.Profile.charges(profile)
	end

	local function checkPaid(t, w, r, label, chargesAfter)
		t.check(r ~= nil, label .. ": a Result")
		t.equal(r.boosted, true, label .. ": boosted")
		t.equal(r.perfect, true, label .. ": graded Perfect by the server")
		t.equal(r.luck, 100, label .. ": luck exactly 100 (never x1.5)")
		t.equal(r.normalLuck, 100, label .. ": normalLuck 100")
		t.equal(r.multiplier, 100, label .. ": multiplier 100")
		t.equal(r.timingLuck, 1, label .. ": timingLuck 1 (the Perfect adds no luck to a paid slam)")
		t.equal(r.baitId, nil, label .. ": no bait bonus")
		t.equal(r.feast, false, label .. ": no Feast")
		t.equal(r.heldMs, 0, label .. ": the hold is not used")
		t.near(r.chance, w.CatchMath.tierOdds(100)[r.tier], label .. ": the chance of its rarity in the luck-100 table", 1e-12)
		if chargesAfter then
			t.equal(r.chargesAfter, chargesAfter, label .. ": chargesAfter")
		end
	end

	cases["130 phase 23: a paid 100x slam is always a Perfect, decided by the server for that route only; its rarity is rolled at exactly luck 100 (never x1.5); one charge per slam"] = function(t)
		local w = open(t)
		local p = ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		local strength0 = profile.strength
		t.equal(charges(w, p, "slam_3"), 3, "three test charges (the harness receipt)")

		-- the client's old timing (0.5 s, out of the green zone): Perfect anyway, at exactly 100
		w.U = 0.9999999
		local r = paid(w, p, 2, 0.5, 550)
		checkPaid(t, w, r, "0.5 s", 2)
		t.equal(r.tier, 6, "U just under 1 at 100x is still the Secret (the luck-100 table)")
		t.equal(string.format("%.8f", r.percent), "0.00917431", "Secret at exactly 100x: 0.00917431 % (1.5 x 100 would differ)")
		t.equal(profile.pendingCatch.multiplier, 100, "the saved copy was rolled at 100")
		t.equal(w.snap(p).state, "Pending", "Pending")
		w.decide(p, "Release")

		-- in the green zone and at the bottom of the bounce: the same grade, the same luck
		w.U = 0.5
		r = paid(w, p, 3, 1.2, 1200)
		checkPaid(t, w, r, "1.2 s (green zone)", 1)
		local odds, sum, want = w.CatchMath.tierOdds(100), 0, nil
		for tier = 1, 6 do
			sum += odds[tier]
			if want == nil and sum >= 0.5 - 1e-12 then
				want = tier
			end
		end
		t.equal(r.tier, want, "U = 0.5 lands on the rarity of the luck-100 table")
		w.decide(p, "Release")
		r = paid(w, p, 4, 2.4, 2400)
		checkPaid(t, w, r, "2.4 s (the bottom)", 0)
		w.decide(p, "Release")

		-- no charges left: refused, no Result, nothing graded
		w.clear()
		w.fire("Begin", p, 5, { boosted = true })
		t.equal(w.denied(p), "NoCharges", "no charge: refused")
		t.equal(w.last("Result", p), nil, "no Result without a charge")

		-- the paid slams moved nothing else (Strength; cash only through the Release payouts)
		t.equal(profile.strength, strength0, "Strength unchanged by the paid slams")
		t.equal(chargesOf(w, profile), 0, "exactly three charges spent")
		w.close()
	end

	cases["131 phase 23: an ordinary lift's Perfect still comes from the server-timed stop (and x1.5 only there); a lying client gets the server's reading; AUTO is never a Perfect"] = function(t)
		local w = open(t)
		local p = ready(w, 41)
		t.equal(charges(w, p, "slam_3"), 3, "charges in the pocket do not change an ordinary lift")
		local seq = 1
		-- { real hold (s), claimed ms, Perfect? }
		local rows = {
			{ 0.5, 550, false }, -- the old paid-slam timing on an ordinary lift: Good
			{ 1.2, 1200, true }, -- the green zone
			{ 0.9, 900, false }, -- below it
			{ 0.5, 1200, false }, -- a client claiming the green zone while the server saw 0.5 s
			{ 1.1, 1100, true }, -- the green zone on the way up
		}
		for _, row in ipairs(rows) do
			seq += 1
			w.fire("Begin", p, seq)
			w.wait(row[1] - 0.05)
			w.fire("Release", p, seq, row[2], false)
			local r = w.last("Result", p)
			local label = "ordinary hold " .. row[1] .. " s claiming " .. row[2] .. " ms"
			t.equal(r.seq, seq, label .. ": Result")
			t.equal(r.boosted, false, label .. ": not boosted")
			t.equal(r.perfect, row[3], label .. ": Perfect from the server's clock")
			t.equal(r.perfect, w.CatchMath.isPerfect(r.heldMs), label .. ": perfect = isPerfect(server heldMs)")
			t.equal(r.timingLuck, row[3] and 1.5 or 1, label .. ": timingLuck")
			t.near(r.luck, r.normalLuck * (row[3] and 1.5 or 1), label .. ": luck")
			w.decide(p, "Release")
		end
		-- AUTO in the green zone: never a Perfect
		seq += 1
		w.fire("Begin", p, seq, { auto = true })
		w.wait(1.15)
		w.fire("Release", p, seq, 1200, false)
		local a = w.last("Result", p)
		t.check(a.seq == seq and a.auto == true and a.perfect == false and a.timingLuck == 1 and a.boosted == false, "AUTO in the green zone: no Perfect, base luck")
		w.decide(p, "Release")
		t.equal(w.snap(p).lucky.charges, 3, "no ordinary or AUTO lift spent a charge")
		w.close()
	end

	cases["132 phase 23: a client claiming Perfect changes nothing (extra Release arguments, option fields on Begin, on ordinary, AUTO and paid routes)"] = function(t)
		local w = open(t)
		local p = ready(w, 41)
		t.equal(charges(w, p, "slam_1"), 1, "one test charge")
		-- ordinary, out of the zone, claiming Perfect every way a client could
		w.fire("Begin", p, 2, { perfect = true, boosted = false, grade = "Perfect" })
		w.wait(0.45)
		w.fire("Release", p, 2, 550, false, true, { perfect = true })
		local r = w.last("Result", p)
		t.check(r.seq == 2 and r.boosted == false and r.perfect == false and r.timingLuck == 1 and r.luck == r.normalLuck, "ordinary lift claiming Perfect: still Good, no x1.5")
		w.decide(p, "Release")
		-- AUTO claiming Perfect
		w.fire("Begin", p, 3, { auto = true, perfect = true })
		w.wait(1.15)
		w.fire("Release", p, 3, 1200, false, true)
		r = w.last("Result", p)
		t.check(r.seq == 3 and r.auto == true and r.perfect == false and r.timingLuck == 1, "AUTO claiming Perfect: no Perfect")
		w.decide(p, "Release")
		-- a paid slam whose client says it was NOT a Perfect (or claims one): Perfect, exactly 100
		r = paid(w, p, 4, 0.5, 550, { boosted = true, perfect = false }, false, { perfect = false })
		checkPaid(t, w, r, "paid slam with a client claim", 0)
		w.decide(p, "Release")
		-- with no charge, a client asking for a boosted Perfect gets nothing
		w.clear()
		w.fire("Begin", p, 5, { boosted = true, perfect = true })
		t.equal(w.denied(p), "NoCharges", "no charge: refused")
		t.equal(w.last("Result", p), nil, "no Result")
		w.close()
	end
end
