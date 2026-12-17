--!nonstrict
-- Econ12Verify.Gym: kit section 5 (training) end to end through the sandboxed world's remotes
-- (GymAction Start / Stop / Quote / Cancel / Buy / Bonus, Preview, Tank), in fast reps (decision 2).
-- Expected numbers: XTables / XMore (the Python model), never the module under test.
return function(ctx)
	local T, K, X, M = ctx.T, ctx.K, ctx.X, ctx.M

	local function state5(profile)
		local g = profile.gym
		return table.concat({ profile.strength, g.level, g.xp, g.carryS or 0, g.carryX or 0 }, " / ")
	end
	local function want5(w)
		return table.concat(w, " / ")
	end
	-- `count` fast reps while training runs; checks every rep against `gains` (from rep index `from`)
	local function train(w, p, profile, count, gains, from, label, flags)
		for i = 1, count do
			local notices, ds, dx = K.rep(ctx, w, p, profile)
			local n = (from or 0) + i
			if #notices ~= 1 then
				T.fail(label .. ": rep " .. n .. " = exactly one Trained notice per 0.6 s", "got " .. #notices)
			elseif gains and gains[n] then
				local notice = notices[1]
				T.ok(ds == gains[n][1] and dx == gains[n][2], label .. ": rep " .. n .. " gives +" .. gains[n][1] .. " Strength, +" .. gains[n][2] .. " XP", "+" .. ds .. " / +" .. dx)
				T.eq(notice.gain, gains[n][1], label .. ": rep " .. n .. " Trained.gain = the actual whole Strength of that rep")
				if notice.xpGained ~= nil then
					T.eq(notice.xpGained, gains[n][2], label .. ": rep " .. n .. " Trained.xpGained = the actual whole XP of that rep")
				end
				if flags then
					T.eq(notice.boosted == true, string.sub(flags, n, n) == "1", label .. ": rep " .. n .. " boosted flag")
				end
			else
				T.pass()
			end
		end
	end

	T.case("G1 $0 on Driftwood Dock: 50 fast reps (30 s) = level 2, 80/200 XP, 20 Strength, 40 m; 50 m after the 63rd; level 7 after exactly 480; the bar never changes", function()
		local w = K.open(ctx, { pier = true })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		K.sellAll(w, p)
		w.fire("Preview", p, "coins", 0)
		T.eq(w.snap(p).coins, "0", "the wallet is $0")
		T.eq(w.snap(p).rate, "0", "and earns nothing")
		w.move(p, "training")
		w.time = 1024
		local st = w.gym(p, "Start", nil, 0)
		if not T.ok(st ~= nil and st.active == true, "Start: training runs") then
			return
		end
		-- the state fields of decision 2
		T.eq(st.repSeconds, 0.6, "state.repSeconds")
		T.eq(st.strengthGain, 1, "state.strengthGain: the bar's kit value (per 1.5 s)")
		T.eq(st.xpGain, 10, "state.xpGain: the bar's kit value")
		T.eq(st.nextStrengthGain, 2, "state.nextStrengthGain")
		T.eq(st.nextXpGain, 14, "state.nextXpGain")
		T.eq(st.strengthPerMinute, 40, "state.strengthPerMinute (1 per 1.5 s)")
		T.eq(st.xpPerMinute, 400, "state.xpPerMinute")
		T.eq(st.nextStrengthPerMinute, 80, "state.nextStrengthPerMinute")
		T.eq(st.nextXpPerMinute, 560, "state.nextXpPerMinute")
		T.ok(type(st.pace) == "table" and st.pace.num == 2 and st.pace.den == 5, "state.pace = { num = 2, den = 5 }")
		T.eq(st.nextCostLabel, "$250", "the next bar costs $250")
		-- the pace: nothing before 0.6 s, one rep at 0.6 s
		w.tick(19 / 32)
		T.eq(K.totalXp(X, profile), 0, "0.59375 s after Start: no rep yet")
		local mark = #w.sent
		w.tick(1 / 64)
		local first = K.trainedSince(w, p, mark)
		T.eq(#first, 1, "0.609375 s after Start: the first rep")
		T.eq(state5(profile), want5(X.dock[1]), "after rep 1: Strength / level / XP / carryS / carryX")
		T.eq(first[1] and first[1].gain, 0, "rep 1: Trained.gain 0 (the actual whole Strength of that rep)")
		local gains = K.pairsOf(X.paced[1][1][0].gains)
		local t0 = w.time
		for n = 2, 481 do
			local notices, ds, dx = K.rep(ctx, w, p, profile)
			if #notices ~= 1 then
				T.fail("rep " .. n .. ": exactly one Trained notice", "got " .. #notices)
			else
				T.pass()
			end
			if n <= 25 then
				T.ok(ds == gains[n][1] and dx == gains[n][2], "rep " .. n .. ": +" .. gains[n][1] .. " Strength, +" .. gains[n][2] .. " XP", "+" .. ds .. " / +" .. dx)
				T.eq(notices[1] and notices[1].gain, gains[n][1], "rep " .. n .. ": Trained.gain")
			end
			if X.dock[n] then
				T.eq(state5(profile), want5(X.dock[n]), "after " .. n .. " fast reps: Strength / level / XP / carryS / carryX")
			end
			if n == 50 then
				T.ok(math.abs((w.time - t0) - 49 * 39 / 64) < 1e-6, "reps 2..50 took 49 x 0.609375 s of server time (one rep per tick, no backlog)")
				local snap = w.snap(p)
				T.eq(snap.strength, 20, "50 fast reps: 20 Strength")
				T.eq(snap.gym.level, 2, "level 2")
				T.eq(snap.gym.xp, 80, "80 XP")
				T.eq(snap.gym.needed, 200, "of 200")
				T.eq(snap.rawDepth, 40, "40 m reach")
				T.eq(snap.depth, 40, "40 m landing")
				T.eq(snap.station.level, 1, "still Driftwood Dock")
				T.eq(snap.gym.barName, "Driftwood Dock", "gym.barName")
				T.eq(snap.zonesUnlocked, 1, "the Coral Kingdom is not reached at 40 m")
				local live = w.gymState(p)
				T.ok(live ~= nil and live.level == 2 and live.xp == 80 and live.needed == 200 and live.strength == 20 and live.reach == 40, "the gym state says the same")
			elseif n == 62 then
				T.eq(w.snap(p).rawDepth, 48, "62 fast reps: 48 m, not yet 50")
				T.eq(w.last("Snapshot", p).zonesUnlocked, 1, "one zone")
			elseif n == 63 then
				local snap = w.snap(p)
				T.eq(snap.rawDepth, 50, "63 fast reps: 50 m")
				T.eq(snap.depth, 50, "the landing is 50 m")
				T.eq(snap.zonesUnlocked, 2, "the Coral Kingdom is reachable, with no purchase")
			elseif n == 479 then
				T.eq(profile.gym.level, 6, "479 fast reps: still level 6")
			elseif n == 480 then
				T.eq(profile.gym.level, 7, "480 fast reps: level 7")
				T.eq(profile.gym.xp, 0, "with 0 XP over")
			end
		end
		local snap = w.snap(p)
		T.eq(snap.station.level, 1, "after 481 reps the bar is still bar 1")
		T.eq(profile.gym.barId, 1, "saved bar 1")
		T.eq(w.count("Notice", p, "Bought"), 0, "nothing was ever bought")
		T.eq(snap.coins, "0", "the wallet is still $0")
		T.eq(#w.gymWarnings, 0, "the gym never failed")
	end)

	T.case("G2 $249 cannot buy, $250 can; Cancel spends nothing; one Confirm spends $250 once and adds zero Strength / depth / level; a duplicate Confirm does nothing; then every 5 fast reps give 4 Strength and 28 XP", function()
		local w = K.open(ctx, { pier = true })
		local B = w.Cash.BigCash
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		K.sellAll(w, p)
		w.fire("Preview", p, "coins", 0)
		w.move(p, "training")
		w.gym(p, "Start")
		train(w, p, profile, 50, nil, 0, "bar 1")
		w.gym(p, "Stop")
		T.eq(state5(profile), want5(X.dock[50]), "50 fast reps on bar 1")
		w.fire("Preview", p, "coins", 249)
		local q = w.gym(p, "Quote")
		T.ok(q ~= nil and q.affordable == false, "$249: not affordable")
		T.eq(q and q.quote, nil, "$249: no price token")
		T.eq(q and q.nextName, "Coral Cove", "the offer is Coral Cove")
		T.eq(q and q.nextCostLabel, "$250", "for $250")
		local bad = w.gym(p, "Buy", "made-up-token")
		T.ok(bad == nil or bad.purchased == false, "$249: Buy buys nothing")
		T.eq(profile.gym.barId, 1, "$249: still bar 1")
		T.eq(profile.coins, "249", "$249: nothing spent")
		local snap = w.snap(p)
		T.eq(snap.gym.next and snap.gym.next.price, "250", "snapshot.gym.next.price")
		T.eq(snap.nextStation and snap.nextStation.price, "250", "snapshot.nextStation.price")
		w.fire("Preview", p, "coins", 250)
		q = w.gym(p, "Quote")
		T.ok(q ~= nil and q.affordable == true and type(q.quote) == "string" and #q.quote > 0, "$250: affordable, with a token")
		w.gym(p, "Cancel")
		local cancelled = w.gym(p, "Buy", q and q.quote or "x")
		T.ok(cancelled == nil or cancelled.purchased == false, "a cancelled quote buys nothing")
		T.eq(profile.coins, "250", "Cancel spent nothing")
		T.eq(profile.gym.barId, 1, "Cancel: still bar 1")
		q = w.gym(p, "Quote")
		local before = { state = state5(profile), depth = w.snap(p).depth, raw = w.snap(p).rawDepth, zones = w.snap(p).zonesUnlocked }
		q = w.gym(p, "Quote")
		local bought = w.gym(p, "Buy", q and q.quote or "x")
		T.ok(bought ~= nil and bought.purchased == true, "one Confirm: purchased")
		T.eq(profile.gym.barId, 2, "bar 2")
		T.eq(profile.coins, "0", "$250 spent, exactly")
		T.eq(state5(profile), before.state, "zero Strength, level, XP and carry from the purchase")
		snap = w.snap(p)
		T.eq(snap.depth, before.depth, "zero depth from the purchase")
		T.eq(snap.rawDepth, before.raw, "zero reach from the purchase")
		T.eq(snap.zonesUnlocked, before.zones, "no zone from the purchase")
		T.eq(snap.station.level, 2, "snapshot.station.level 2")
		T.eq(snap.station.name, "Coral Cove", "Coral Cove")
		local notice = w.notice(p, "Bought")
		T.ok(notice ~= nil and notice.kind == "bar" and notice.id == 2 and notice.price == "250", "Notice Bought { kind = bar, id = 2, price = 250 }")
		local again = w.gym(p, "Buy", q and q.quote or "x")
		T.ok(again == nil or again.purchased == false, "a duplicate Confirm buys nothing")
		T.eq(profile.gym.barId, 2, "duplicate: no second bar")
		T.eq(profile.coins, "0", "duplicate: no second debit")
		T.eq(w.count("Notice", p, "Bought"), 1, "one Bought notice")
		w.fire("Preview", p, "coins", 250)
		local q3 = w.gym(p, "Quote")
		T.ok(q3 ~= nil and q3.affordable == false and q3.quote == nil, "$250 does not buy bar 3 ($80K)")
		T.eq(q3 and q3.nextCostLabel, "$80K", "the next offer: Volt Eel for $80K")
		w.fire("Preview", p, "coins", 0)
		-- the following reps: Coral Cove
		local st = w.gym(p, "Start")
		T.eq(st and st.strengthGain, 2, "state.strengthGain on Coral Cove")
		T.eq(st and st.xpGain, 14, "state.xpGain on Coral Cove")
		T.eq(st and st.strengthPerMinute, 80, "state.strengthPerMinute on Coral Cove")
		T.eq(st and st.xpPerMinute, 560, "state.xpPerMinute on Coral Cove")
		local gains = K.pairsOf(X.afterBar2.gains)
		local s0, x0 = profile.strength, K.totalXp(X, profile)
		train(w, p, profile, 5, gains, 0, "Coral Cove")
		T.eq(profile.strength - s0, 4, "5 fast reps on Coral Cove: +4 Strength")
		T.eq(K.totalXp(X, profile) - x0, 28, "5 fast reps on Coral Cove: +28 XP")
		train(w, p, profile, 5, gains, 5, "Coral Cove")
		T.eq(profile.strength - s0, 8, "10 fast reps: +8 Strength")
		T.eq(K.totalXp(X, profile) - x0, 56, "10 fast reps: +56 XP")
		T.eq(state5(profile), want5(X.afterBar2.state), "the state after 50 + 10 fast reps")
		T.eq(B.compare(profile.coins, "0"), 0, "the wallet stayed $0")
		T.eq(#w.gymWarnings, 0, "the gym never failed")
	end)

	T.case("G3 two players at once: their own reps, wallets, quotes and bars", function()
		local w = K.open(ctx, { pier = true })
		local a, b = K.ready(w, 41), K.ready(w, 42)
		local pa, pb = w.LiftService.getProfile(a), w.LiftService.getProfile(b)
		K.sellAll(w, a)
		K.sellAll(w, b)
		w.fire("Preview", a, "coins", 250)
		w.fire("Preview", b, "coins", 250)
		w.move(a, "training")
		w.move(b, "training")
		local qa = w.gym(a, "Quote")
		T.ok(qa ~= nil and type(qa.quote) == "string", "player A has a quote")
		local stolen = w.gym(b, "Buy", qa and qa.quote or "x")
		T.ok(stolen == nil or stolen.purchased == false, "player B cannot buy with A's token")
		T.eq(pb.gym.barId, 1, "B: still bar 1")
		T.eq(pb.coins, "250", "B: nothing spent")
		local bought = w.gym(a, "Buy", qa and qa.quote or "x")
		T.ok(bought ~= nil and bought.purchased == true, "A buys Coral Cove")
		T.eq(pa.gym.barId, 2, "A: bar 2")
		T.eq(pa.coins, "0", "A: $250 spent")
		T.eq(pb.gym.barId, 1, "B: untouched bar")
		T.eq(pb.coins, "250", "B: untouched wallet")
		-- both train: A on Coral Cove, B on Driftwood Dock
		w.gym(a, "Start", nil, 0)
		w.gym(b, "Start", nil, 0)
		for _ = 1, 5 do
			w.tick(39 / 64)
		end
		T.eq(state5(pa), "4 / 1 / 28 / 0 / 0", "A after 5 fast reps on Coral Cove")
		T.eq(state5(pb), want5(X.dock[5]), "B after 5 fast reps on Driftwood Dock")
		w.gym(a, "Stop")
		for _ = 1, 5 do
			w.tick(39 / 64)
		end
		T.eq(state5(pa), "4 / 1 / 28 / 0 / 0", "A stopped: nothing more")
		T.eq(pb.strength, 4, "B after 10 fast reps: 4 Strength")
		T.eq(K.totalXp(X, pb), 40, "B: 40 XP")
		T.eq(w.count("Notice", b, "Bought"), 0, "B bought nothing")
		T.eq(#w.gymWarnings, 0, "the gym never failed")
	end)

	T.case("G4 the strong pass doubles once; the x2 bonus doubles XP only (Strength never); exact carry through the boost", function()
		for _, sc in ipairs(M.bonus) do
			local w = K.open(ctx, { pier = true })
			local p = K.ready(w, 41)
			local profile = w.LiftService.getProfile(p)
			local label = "bar " .. sc.bar .. " x" .. sc.mult
			if sc.mult == 2 then
				w.fire("Preview", p, "pass", "strong", true)
			end
			w.fire("Preview", p, "station", sc.bar)
			w.move(p, "training")
			w.U = 0 -- the gym's random source in the sandbox: the bonus is offered 7 s after Start
			w.time = 2048
			local st = w.gym(p, "Start", nil, 0)
			T.eq(st and st.strengthGain, X.bars[sc.bar][4] * sc.mult, label .. ": state.strengthGain = kit value x workout multiplier")
			T.eq(st and st.xpGain, X.bars[sc.bar][5] * sc.mult, label .. ": state.xpGain = kit value x workout multiplier")
			T.eq(st and st.strengthPerMinute, X.bars[sc.bar][4] * sc.mult * 40, label .. ": state.strengthPerMinute")
			T.eq(st and st.xpPerMinute, X.bars[sc.bar][5] * sc.mult * 40, label .. ": state.xpPerMinute")
			local gains = K.pairsOf(sc.gains)
			train(w, p, profile, 11, gains, 0, label, M.bonusFlags)
			local mark = #w.sent
			w.tick(0.3) -- 7.003 s after Start: the offer, no rep
			local offered = w.gymState(p, mark)
			if T.ok(offered ~= nil and type(offered.bonus) == "table" and type(offered.bonus.token) == "string", label .. ": the bonus is offered 7 s after Start") then
				local s0, x0 = profile.strength, K.totalXp(X, profile)
				local claimed = w.gym(p, "Bonus", offered.bonus.token, 0.01)
				T.ok(claimed ~= nil and claimed.xpBoost == 2, label .. ": claimed")
				T.ok(profile.strength == s0 and K.totalXp(X, profile) == x0, label .. ": the claim grants nothing by itself")
				-- rep 12 comes 0.3 s later, then one every 39/64 s: reps 12..21 are inside the 6 s
				local m2 = #w.sent
				local s1, x1 = profile.strength, K.totalXp(X, profile)
				w.tick(0.3)
				local n12 = K.trainedSince(w, p, m2)
				T.eq(#n12, 1, label .. ": rep 12")
				T.ok(profile.strength - s1 == gains[12][1] and K.totalXp(X, profile) - x1 == gains[12][2], label .. ": rep 12 (boosted) gives +" .. gains[12][1] .. " Strength, +" .. gains[12][2] .. " XP", "+" .. (profile.strength - s1) .. " / +" .. (K.totalXp(X, profile) - x1))
				T.eq(n12[1] and n12[1].boosted, true, label .. ": rep 12 is boosted")
				train(w, p, profile, 13, gains, 12, label, M.bonusFlags)
				T.eq(state5(profile), want5(sc.state), label .. ": state after 11 plain + 10 boosted + 4 plain fast reps")
			end
			T.eq(#w.gymWarnings, 0, label .. ": the gym never failed")
			w.close()
			task.wait()
		end
	end)

	T.case("G5 the carry survives Stop / Start, a bar purchase, a save and a rejoin (saved gym.carryS / carryX, 0..4)", function()
		local w = K.open(ctx, { store = "memory", pier = true })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		K.sellAll(w, p)
		w.fire("Preview", p, "coins", 250)
		w.move(p, "training")
		local trip = M.carryTrip
		local function one(step, label)
			w.gym(p, "Start")
			local notices, ds, dx = K.rep(ctx, w, p, profile)
			w.gym(p, "Stop")
			T.eq(#notices, 1, label .. ": one rep")
			T.ok(ds == step.dS and dx == step.dX, label .. ": +" .. step.dS .. " Strength, +" .. step.dX .. " XP", "+" .. ds .. " / +" .. dx)
			T.eq(state5(profile), want5(step.state), label .. ": Strength / level / XP / carryS / carryX")
		end
		one(trip[1], "rep 1 (bar 1)")
		T.eq(profile.gym.carryS, 2, "the saved carry of Strength after one rep on bar 1: 2 fifths")
		one(trip[2], "rep 2 after Stop / Start (bar 1)")
		local q = w.gym(p, "Quote")
		local bought = w.gym(p, "Buy", q and q.quote or "x")
		T.ok(bought ~= nil and bought.purchased == true, "Coral Cove bought")
		T.eq(state5(profile), want5(trip[2].state), "the purchase leaves the carry alone")
		one(trip[3], "rep 3 after the purchase (bar 2)")
		T.eq(w.Store.save(41), true, "saved")
		local doc = w.backend.docs.u_41
		T.eq(doc and doc.data.gym.carryS, trip[3].state[4], "stored gym.carryS")
		T.eq(doc and doc.data.gym.carryX, trip[3].state[5], "stored gym.carryX")
		one(trip[4], "rep 4 after a save (bar 2)")
		w.leave(p)
		doc = w.backend.docs.u_41
		T.eq(doc and doc.data.gym.carryS, trip[4].state[4], "stored gym.carryS on leaving")
		T.eq(doc and doc.data.gym.carryX, trip[4].state[5], "stored gym.carryX on leaving")
		local backend = w.backend
		w.close()
		local w2 = K.open(ctx, { backend = backend, jobId = "job-2", pier = true })
		local p2 = w2.join(41)
		local profile2 = w2.LiftService.getProfile(p2)
		T.eq(state5(profile2), want5(trip[4].state), "after the rejoin: Strength / level / XP / carryS / carryX")
		w2.move(p2, "training")
		w2.gym(p2, "Start")
		local notices, ds, dx = K.rep(ctx, w2, p2, profile2)
		T.eq(#notices, 1, "rep 5 after the rejoin")
		T.ok(ds == trip[5].dS and dx == trip[5].dX, "rep 5 after the rejoin: +" .. trip[5].dS .. " Strength, +" .. trip[5].dX .. " XP", "+" .. ds .. " / +" .. dx)
		T.eq(state5(profile2), want5(trip[5].state), "rep 5: state")
	end)

	T.case("G6 every bar through the remotes: 25 fast reps on each of the 15 bars = Python; the level keeps rising past the last bar; a level never changes the bar; bar prices", function()
		for bar = 1, 15 do
			local w = K.open(ctx, { pier = true })
			local p = K.ready(w, 41)
			local profile = w.LiftService.getProfile(p)
			w.fire("Preview", p, "station", bar)
			local snap = w.last("Snapshot", p)
			T.eq(snap.station.level, bar, "bar " .. bar .. ": owned")
			T.eq(snap.station.name, X.bars[bar][2], "bar " .. bar .. ": name")
			if bar < 15 then
				T.eq(snap.gym.next and snap.gym.next.price, X.bars[bar + 1][3], "bar " .. bar .. ": the next bar's price (snapshot.gym.next.price)")
				T.eq(snap.nextStation and snap.nextStation.price, X.bars[bar + 1][3], "bar " .. bar .. ": snapshot.nextStation.price")
			else
				T.eq(snap.gym.next, nil, "no bar after the 15th")
			end
			T.eq(snap.strength, 0, "bar " .. bar .. ": owning it gives no Strength")
			w.move(p, "training")
			local st = w.gym(p, "Start")
			T.eq(st and st.strengthGain, X.bars[bar][4], "bar " .. bar .. ": state.strengthGain")
			T.eq(st and st.xpGain, X.bars[bar][5], "bar " .. bar .. ": state.xpGain")
			local want = X.paced[bar][1][0]
			train(w, p, profile, 25, K.pairsOf(want.gains), 0, "bar " .. bar)
			T.eq(state5(profile), want5(want.s25), "bar " .. bar .. ": state after 25 fast reps")
			T.eq(profile.gym.barId, bar, "bar " .. bar .. ": training never changes the bar")
			if bar == 15 then
				T.ok(profile.gym.level > 15, "on the last bar the level is past 15 after 25 reps (level " .. profile.gym.level .. ")")
				w.gym(p, "Stop")
				w.fire("Preview", p, "gymLevel", 300)
				local high = w.last("Snapshot", p)
				T.eq(high.gym.level, 300, "level 300")
				T.eq(high.gym.needed, X.needed[300], "needed at level 300 = Python")
				T.eq(high.station.level, 15, "the bar is unchanged by a level")
			elseif bar == 1 then
				w.gym(p, "Stop")
				w.fire("Preview", p, "gymLevel", 50)
				local high = w.last("Snapshot", p)
				T.eq(high.gym.level, 50, "level 50 on the starter bar")
				T.eq(high.station.level, 1, "the bar is never derived from the level")
				T.eq(high.gym.needed, X.needed[50], "needed at level 50 = Python")
			end
			T.eq(#w.gymWarnings, 0, "bar " .. bar .. ": the gym never failed")
			w.close()
			task.wait()
		end
	end)
end
