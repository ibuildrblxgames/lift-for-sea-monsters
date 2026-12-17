--!nonstrict
-- LIFT THE OCEAN! / self-tests, part six (phase 10b, the owner's "pull-up bar like the reference"):
-- automatic training at 0.6 s a rep and the x2 XP bonus, on the real GymSession with a fake clock
-- (the scheduler's frames are plain numbers here), the real Strength maths and the real Profile.
-- A child of the Tests module, like Phase7 .. Phase10: Tests.run() calls the function below with its
-- `test` and helpers, so these tests count in the same "[OceanTests] N passed, M failed".
-- (The same rules through the remotes, GymServer and LiftService's adapter: the integration cases
-- of the working tools, ServerStorage.Server4Staging.ZCases, 19 and 36 / 37.)
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, Profile = ctx.Config, ctx.Profile
	local KOI, profileWith = ctx.KOI, ctx.profileWith
	local Strength, BARS, GymSession = ctx.Strength, ctx.BARS, ctx.GymSession
	local T = Config.tuning

	local REP = Strength.repSeconds
	local BONUS = Strength.bonus

	-- a session on the profile's real gym view. `rolls`: nil (no bonus at all), one number, or a
	-- list (the last one repeats): what the session's random source answers, in order.
	-- Tokens are "K1", "K2", ... (quotes and bonus offers share the server's one token maker).
	local function sessionOn(profile, rolls)
		local serial, asked = 0, 0
		local random = nil
		if rolls ~= nil then
			random = function()
				asked = asked + 1
				if type(rolls) == "table" then
					return rolls[asked] or rolls[#rolls]
				end
				return rolls
			end
		end
		local gym = GymSession.new(Profile.gymView(profile), function()
			serial = serial + 1
			return "K" .. serial
		end, random)
		return gym
	end

	-- The server's scheduler: frames at from + k / hz (k = 1, 2, ...) up to `to`, every frame one
	-- 'Tick' and NOTHING from the client. Returns every state it produced: { t, state, event }.
	local function frames(gym, from, to, hz, mult, canUse)
		local out = {}
		local k = 1
		while from + k / hz <= to + 1e-9 do
			local t = from + k / hz
			local state, event = gym:step(t, "Tick", nil, canUse ~= false, mult or 1)
			if state then
				table.insert(out, { t = t, state = state, event = event })
			end
			k = k + 1
		end
		return out
	end

	local function count(list, event)
		local n = 0
		for _, row in ipairs(list) do
			if row.event == event then
				n = n + 1
			end
		end
		return n
	end

	local function first(list, event)
		for _, row in ipairs(list) do
			if row.event == event then
				return row
			end
		end
		return nil
	end

	-- every XP point a gym has ever earned: the levels below plus the XP inside the level
	local function totalXp(gym)
		local sum = gym.xp
		for level = 1, gym.level - 1 do
			sum = sum + Strength.needed(level)
		end
		return sum
	end

	test("phase 10b tuning: a rep takes 0.6 s; the bonus is offered every 7 to 15 s, lives 4 s and doubles XP (only XP) for 6 s", function()
		expectEqual(Strength.repSeconds, 0.6, "Strength.repSeconds")
		expectEqual(T.training.interval, Strength.repSeconds, "Config's interval (the client animation reads it)")
		expect(type(BONUS) == "table" and table.isfrozen(BONUS), "Strength.bonus is a frozen table")
		expectEqual(BONUS.minGap, 7, "minGap")
		expectEqual(BONUS.maxGap, 15, "maxGap")
		expectEqual(BONUS.offerSeconds, 4, "offerSeconds")
		expectEqual(BONUS.boostSeconds, 6, "boostSeconds")
		expectEqual(BONUS.xp, 2, "x2")
		expect(BONUS.minGap > BONUS.boostSeconds, "the next offer can never come while a boost still runs")
		for i, bar in ipairs(BARS) do
			for m = 1, 2 do
				local ds, dx = Strength.gain(i, m)
				local ds1, dx1 = Strength.gain(i, m, 1)
				local ds2, dx2 = Strength.gain(i, m, 2)
				expect(ds == bar.strength * m and dx == bar.xp * m, "plain gain, bar " .. i .. " x" .. m)
				expect(ds1 == ds and dx1 == dx, "bonus 1 changes nothing, bar " .. i .. " x" .. m)
				expect(ds2 == ds, "the bonus never touches Strength, bar " .. i .. " x" .. m)
				expectEqual(dx2, 2 * dx, "the bonus doubles XP exactly, bar " .. i .. " x" .. m)
				local st, lvl, xp = Strength.complete(1000, 50, 7, i, m)
				local st2, lvl2, xp2 = Strength.complete(1000, 50, 7, i, m, 2)
				expect(st2 == st and st == 1000 + ds, "complete: Strength the same with the bonus, bar " .. i .. " x" .. m)
				expect(lvl == 50 and xp == 7 + dx and lvl2 == 50 and xp2 == 7 + 2 * dx, "complete: XP doubled, bar " .. i .. " x" .. m)
				-- carried over a level at any height
				local top = Strength.needed(987654) - 1
				local st3, lvl3, xp3 = Strength.complete(5, 987654, top, i, m, 2)
				expect(st3 == 5 + ds and lvl3 == 987655 and xp3 == 2 * dx - 1, "complete: boosted carry, bar " .. i .. " x" .. m)
			end
		end
		expect(not pcall(Strength.gain, 1, 1, 3), "no x3 XP bonus")
		expect(not pcall(Strength.gain, 1, 1, 0), "no x0 XP bonus")
		expect(not pcall(Strength.gain, 1, 1, 1.5), "no fractional XP bonus")
		expect(not pcall(Strength.gain, 1, 3, 2), "the workout entitlement is still 1 or 2")
		expect(not pcall(Strength.complete, 0, 1, 0, 1, 1, 4), "complete refuses a x4 bonus")
	end)

	test("automatic training: one Start, then a rep every 0.6 s of the server's clock with nothing from the client; 60 s = exactly 100 reps; no backlog after a long frame", function()
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile)
		local started = gym:step(100, "Start", nil, true, 1)
		expect(started.active == true and started.auto == true, "training, automatic")
		expectEqual(started.repSeconds, 0.6, "the state carries the rep time")
		expectEqual(started.reps, 0, "no rep yet")
		expectEqual(started.rep, nil, "no rep in the Start answer")
		expectEqual(profile.strength, 0, "nothing on Start")
		expectEqual(gym:step(100.5, "Tick", nil, true, 1), nil, "0.5 s: too early")
		expectEqual(gym:step(100.599, "Tick", nil, true, 1), nil, "0.599 s: too early")
		local one, event = gym:step(100.6, "Tick", nil, true, 1)
		expectEqual(event, "Rep", "the first rep completes at 0.6 s")
		expect(one.rep.strength == 1 and one.rep.xp == 10 and one.rep.boosted == false and one.rep.multiplier == 1 and one.rep.levels == 0, "state.rep says what the rep gave")
		expect(one.strength == 1 and one.xp == 10 and one.reps == 1 and one.active == true, "and the state is after the rep")
		expectEqual(gym:step(100.6, "Tick", nil, true, 1), nil, "the same instant: nothing more")
		expectEqual(gym:step(101.19, "Tick", nil, true, 1), nil, "0.59 s after the first: not yet")
		local two, event2 = gym:step(101.2, "Tick", nil, true, 1)
		expect(event2 == "Rep" and two.strength == 2 and two.reps == 2, "the second rep 0.6 s after the first")
		-- 60 Hz for a minute, counted from a fresh Start
		gym:step(150, "Stop", nil, true, 1)
		gym:step(200, "Start", nil, true, 1)
		local before = profile.strength
		local run = frames(gym, 200, 260, 60, 1)
		expectEqual(count(run, "Rep"), 100, "60 s at 60 frames a second: exactly 100 reps")
		expectEqual(#run, 100, "and no other message (no bonus without a random source)")
		expectEqual(profile.strength, before + 100, "100 Strength on the free bar")
		for i, row in ipairs(run) do
			expect(math.abs(row.t - (200 + REP * i)) < 1 / 60 + 1e-6, "rep " .. i .. " completes within one frame of " .. REP * i .. " s (no drift)")
			expectEqual(row.state.reps, i, "the rep counter " .. i)
		end
		-- 30 Hz: the same count
		gym:step(300, "Stop", nil, true, 1)
		gym:step(400, "Start", nil, true, 1)
		expectEqual(count(frames(gym, 400, 460, 30, 1), "Rep"), 100, "60 s at 30 frames a second: exactly 100 reps")
		-- a slow server (7 frames a second) never gives MORE than the clock allows
		gym:step(500, "Stop", nil, true, 1)
		gym:step(600, "Start", nil, true, 1)
		local slow = count(frames(gym, 600, 660, 7, 1), "Rep")
		expect(slow <= 100 and slow >= 80, "7 frames a second: at most 100 reps (" .. slow .. ")")
		-- a frame that takes 30 s completes ONE rep, and the next is 0.6 s later, not sooner
		local at = profile.strength
		local late, lateEvent = gym:step(700, "Tick", nil, true, 1)
		expect(lateEvent == "Rep" and late.strength == at + 1, "one rep after a 30 s frame")
		expectEqual(gym:step(700.05, "Tick", nil, true, 1), nil, "no catch-up rep")
		expectEqual(gym:step(700.59, "Tick", nil, true, 1), nil, "still none at 0.59 s")
		expectEqual(select(2, gym:step(700.6, "Tick", nil, true, 1)), "Rep", "the next rep 0.6 s after the late one")
		-- a hundred more Start inputs neither restart the rep nor speed it up
		gym:step(800, "Stop", nil, true, 1)
		gym:step(900, "Start", nil, true, 1)
		local mark = profile.strength
		for i = 1, 100 do
			gym:step(900 + i * 0.005, "Start", nil, true, 1)
		end
		expectEqual(gym:step(900.59, "Tick", nil, true, 1), nil, "not sooner")
		expectEqual(select(2, gym:step(900.6, "Tick", nil, true, 1)), "Rep", "0.6 s after the FIRST Start")
		expectEqual(profile.strength, mark + 1, "one rep")
	end)

	test("Stop ends it (event End, once); walking away or a lift starting (canUse false) ends it without a rep; it never resumes by itself", function()
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile, 0)
		gym:step(0, "Start", nil, true, 1)
		frames(gym, 0, 3, 60, 1)
		expectEqual(profile.strength, 5, "five reps in 3 s")
		local stopped, event = gym:step(3.3, "Stop", nil, true, 1)
		expect(stopped.active == false and event == "End", "Stop: not active, event End")
		expectEqual(stopped.bonus, nil, "no bonus on a stopped session")
		expectEqual(#frames(gym, 3.3, 30, 60, 1), 0, "after Stop: no rep, no offer, no message")
		expectEqual(profile.strength, 5, "nothing more")
		local again, event2 = gym:step(31, "Stop", nil, true, 1)
		expect(again.active == false and event2 == nil, "a second Stop reports no End")
		-- START again: a full rep time from the new Start
		gym:step(40, "Start", nil, true, 1)
		expectEqual(gym:step(40.59, "Tick", nil, true, 1), nil, "the rep that was cut is not finished early")
		expectEqual(select(2, gym:step(40.6, "Tick", nil, true, 1)), "Rep", "0.6 s after the new Start")
		expectEqual(profile.strength, 6, "six")
		-- walking away mid-rep (the adapter's canUse: distance, a lift in flight, a pending catch, death)
		local away, event3 = gym:step(41.1, "Tick", nil, false, 1)
		expect(away ~= nil and away.active == false and event3 == "End", "canUse false: training ends (event End)")
		expectEqual(away.message, "Stand at your pull-up bar.", "with the kit's message")
		expectEqual(away.rep, nil, "and no rep")
		expectEqual(profile.strength, 6, "the cut rep grants nothing")
		expectEqual(#frames(gym, 41.1, 60, 60, 1), 0, "back in range: it does not resume by itself")
		expectEqual(profile.strength, 6, "still six")
		-- a verb from away: refused the same way
		local refused = gym:step(61, "Start", nil, false, 1)
		expect(refused.active == false and refused.message == "Stand at your pull-up bar.", "Start away from the bar is refused")
		expectEqual(#frames(gym, 61, 70, 60, 1), 0, "and starts nothing")
		-- leaving: GymServer clears the session
		gym:step(80, "Start", nil, true, 1)
		gym:step(80.5, "Tick", nil, true, 1)
		gym:clear()
		expectEqual(#frames(gym, 80.5, 90, 60, 1), 0, "cleared mid-rep: nothing")
		expect(profile.strength == 6 and profile.gym.xp == 60, "six reps of Strength and XP in all")
	end)

	test("the bonus is OFFERED by the server only while training: 7 s after Start at the earliest, 15 s at the latest, never without a random source, never brought closer by more Starts", function()
		-- random 0: 7 s
		local a = profileWith({ KOI })
		local ga = sessionOn(a, 0)
		ga:step(0, "Start", nil, true, 1)
		local early = frames(ga, 0, 6.99, 60, 1)
		expectEqual(count(early, "Offer"), 0, "no offer before 7 s")
		for _, row in ipairs(early) do
			expectEqual(row.state.bonus, nil, "no bonus field before the offer")
		end
		local offered = frames(ga, 6.99, 7.05, 1000, 1)
		local row = first(offered, "Offer")
		expect(row ~= nil and math.abs(row.t - 7) < 0.002, "offered at 7 s")
		expect(type(row.state.bonus) == "table" and type(row.state.bonus.token) == "string" and #row.state.bonus.token > 0, "state.bonus carries the server's token")
		expect(math.abs(row.state.bonus.seconds - 4) < 1e-6, "valid 4 s")
		expectEqual(row.state.bonus.multiplier, 2, "x2")
		expect(row.state.boostLeft == 0 and row.state.xpBoost == 1, "an offer is not a boost")
		expectEqual(row.state.rep, nil, "an offer is not a rep")
		expect(row.state.active == true, "still training")
		-- every later state repeats the SAME offer with the time it has left
		local token = row.state.bonus.token
		local next = frames(ga, 7.05, 8.5, 60, 1)
		expect(#next >= 2, "reps go on")
		for _, r in ipairs(next) do
			expect(r.event == "Rep" and r.state.bonus ~= nil and r.state.bonus.token == token, "the same token on the rep states")
			expect(math.abs(r.state.bonus.seconds - (row.t + 4 - r.t)) < 1e-6, "with the seconds left")
		end
		-- random 1: 15 s; random 0.5: 11 s
		local b = profileWith({ KOI })
		local gb = sessionOn(b, 1)
		gb:step(0, "Start", nil, true, 1)
		local longRun = frames(gb, 0, 16, 60, 1)
		local rowB = first(longRun, "Offer") or (function()
			for _, r in ipairs(longRun) do
				if r.state.bonus then
					return r
				end
			end
		end)()
		expect(rowB ~= nil and math.abs(rowB.t - 15) < 1 / 60 + 1e-6, "random 1: offered at 15 s")
		local c = profileWith({ KOI })
		local gc = sessionOn(c, 0.5)
		gc:step(0, "Start", nil, true, 1)
		-- more Starts while training: the offer does not come sooner
		for i = 1, 50 do
			gc:step(i * 0.1, "Start", nil, true, 1)
		end
		local mid = frames(gc, 5, 12, 60, 1)
		local firstWith = nil
		for _, r in ipairs(mid) do
			if r.state.bonus then
				firstWith = r
				break
			end
		end
		expect(firstWith ~= nil and math.abs(firstWith.t - 11) < 1 / 60 + 1e-6, "random 0.5: offered at 11 s after the FIRST Start")
		-- an offer that falls on a rep's frame travels with that rep (12 s = 20 reps of 0.6 s)
		local d = profileWith({ KOI })
		local gd = sessionOn(d, 0.625)
		gd:step(0, "Start", nil, true, 1)
		local both = frames(gd, 0, 12.005, 60, 1)
		local last = both[#both]
		expect(last.event == "Rep" and last.state.bonus ~= nil and math.abs(last.t - 12) < 1e-6, "rep and offer in one state")
		expectEqual(count(both, "Offer"), 0, "(no separate message then)")
		-- no random source: a minute of training, never an offer
		local e = profileWith({ KOI })
		local ge = sessionOn(e)
		ge:step(0, "Start", nil, true, 1)
		for _, r in ipairs(frames(ge, 0, 60, 60, 1)) do
			expect(r.event == "Rep" and r.state.bonus == nil, "no bonus without a random source")
		end
		-- not training: no offer, whatever the clock says
		local f = profileWith({ KOI })
		local gf = sessionOn(f, 0)
		gf:step(0, "Sync", nil, true, 1)
		expectEqual(#frames(gf, 0, 60, 30, 1), 0, "idle at the bar: nothing")
		-- a random source that misbehaves cannot move the window
		local g = profileWith({ KOI })
		local gg = sessionOn(g, { -5, 99 })
		gg:step(0, "Start", nil, true, 1)
		expect(first(frames(gg, 0, 7.02, 60, 1), "Offer") ~= nil, "random -5 counts as 0: 7 s")
	end)

	test("a claimed bonus: the reps completed in the next 6 s give exactly double XP and the same Strength; the token is single-use; the next offer waits 7 to 15 s more", function()
		local profile = profileWith({ KOI })
		local twin = profileWith({ KOI }) -- the same minute without ever claiming
		local gym = sessionOn(profile, { 0, 0.5, 1 })
		local plain = sessionOn(twin)
		gym:step(0, "Start", nil, true, 1)
		plain:step(0, "Start", nil, true, 1)
		local head = frames(gym, 0, 7.5, 60, 1)
		frames(plain, 0, 7.5, 60, 1)
		local token = head[#head].state.bonus.token
		expectEqual(profile.strength, 12, "12 reps before the claim")
		local xpBefore = totalXp(profile.gym)
		local claimed, event = gym:step(7.5, "Bonus", token, true, 1)
		expectEqual(event, "Bonus", "claimed")
		expect(math.abs(claimed.boostLeft - 6) < 1e-9 and claimed.xpBoost == 2 and claimed.boostSeconds == 6, "boostLeft 6 s, x2")
		expectEqual(claimed.bonus, nil, "the offer is gone")
		expectEqual(claimed.rep, nil, "a claim is not a rep")
		expect(profile.strength == 12 and totalXp(profile.gym) == xpBefore, "the claim itself grants nothing")
		expectEqual(claimed.xpGain, 10, "xpGain stays the bar's own XP per rep")
		-- the same token again, at once and later
		local twice, event2 = gym:step(7.6, "Bonus", token, true, 1)
		expect(event2 == nil and math.abs(twice.boostLeft - 5.9) < 1e-9, "a second claim neither restarts nor extends the boost")
		-- the boost window: 7.5 .. 13.5; reps complete at 7.8, 8.4 ... 13.2 (ten of them)
		local run = frames(gym, 7.6, 20, 60, 1)
		frames(plain, 7.5, 20, 60, 1)
		local boostedReps, plainReps = 0, 0
		for _, row in ipairs(run) do
			if row.event == "Rep" then
				local inside = row.t < 13.5
				expectEqual(row.state.rep.boosted, inside, "boosted exactly while the 6 s run (rep at " .. row.t .. ")")
				expectEqual(row.state.rep.strength, 1, "Strength per rep is unchanged (rep at " .. row.t .. ")")
				expectEqual(row.state.rep.xp, inside and 20 or 10, "XP per rep (rep at " .. row.t .. ")")
				expectEqual(row.state.rep.multiplier, inside and 2 or 1, "multiplier (rep at " .. row.t .. ")")
				if inside then
					boostedReps = boostedReps + 1
					expect(row.state.boostLeft > 0 and math.abs(row.state.boostLeft - (13.5 - row.t)) < 1e-6 and row.state.xpBoost == 2, "boostLeft counts down")
				else
					plainReps = plainReps + 1
					expect(row.state.boostLeft == 0 and row.state.xpBoost == 1, "the boost is over")
				end
			end
		end
		expectEqual(boostedReps, 10, "ten reps were doubled")
		expect(plainReps >= 10, "and the later ones were not")
		expectEqual(profile.strength, twin.strength, "Strength: exactly what the same time gives without the bonus")
		expectEqual(profile.strength, 33, "33 reps in 20 s")
		expectEqual(totalXp(profile.gym) - totalXp(twin.gym), 10 * 10, "XP: exactly ten more reps' worth")
		expectEqual(totalXp(profile.gym), 33 * 10 + 100, "430 XP in all")
		-- the used token stays dead after the boost
		local dead, event3 = gym:step(20.1, "Bonus", token, true, 1)
		expect(event3 == nil and dead.boostLeft == 0, "the used token is worthless")
		-- the next offer: 11 s (random 0.5) after the CLAIM, so never inside the boost
		local offer2 = nil
		for _, row in ipairs(run) do
			if row.state.bonus and not offer2 then
				offer2 = row
			end
		end
		expect(offer2 ~= nil and math.abs(offer2.t - 18.5) < 1 / 60 + 1e-6, "the next offer comes 11 s after the claim")
		expect(offer2.state.bonus.token ~= token, "with a NEW token")
		expect(offer2.t >= 13.5, "after the boost")
	end)

	test("an offer nobody takes runs out after 4 s (event Expired) and cannot be claimed late; the next one comes 7 to 15 s after that", function()
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile, { 0, 0, 1 })
		gym:step(0, "Start", nil, true, 1)
		local head = frames(gym, 0, 7.1, 60, 1)
		local token = head[#head].state.bonus.token
		local run = frames(gym, 7.1, 11.2, 60, 1)
		local gone = first(run, "Expired")
		local lastWith = nil
		for _, row in ipairs(run) do
			if row.state.bonus then
				lastWith = row
			end
		end
		expect(lastWith ~= nil and lastWith.t < 11 and lastWith.state.bonus.seconds > 0, "offered until just before 11 s")
		local after = nil
		for _, row in ipairs(run) do
			if row.t >= 11 - 1e-9 and not after then
				after = row
			end
		end
		expect(after ~= nil and after.state.bonus == nil, "from 11 s on the state has no bonus")
		expect(gone ~= nil or after.event == "Rep", "the client is told (Expired, or the rep of that frame)")
		local late, event = gym:step(11.3, "Bonus", token, true, 1)
		expect(event == nil and late.boostLeft == 0 and late.xpBoost == 1, "a late claim does nothing")
		local reps = frames(gym, 11.3, 17.9, 60, 1)
		for _, row in ipairs(reps) do
			expect(row.event ~= "Rep" or (row.state.rep.boosted == false and row.state.rep.xp == 10), "no rep is doubled")
			expectEqual(row.state.bonus, nil, "no new offer for 7 s")
		end
		local second = frames(gym, 17.9, 18.2, 60, 1)
		local again = nil
		for _, row in ipairs(second) do
			if row.state.bonus then
				again = row
				break
			end
		end
		expect(again ~= nil and math.abs(again.t - 18) < 2 / 60, "the next offer 7 s after the first ran out")
		expect(again.state.bonus.token ~= token, "a new token")
		-- the very edge: valid at 3.999 s, dead at exactly 4 s
		local edge = profileWith({ KOI })
		local ge = sessionOn(edge, 0)
		ge:step(0, "Start", nil, true, 1)
		ge:step(7, "Tick", nil, true, 1)
		local st = ge:step(7, "Sync", nil, true, 1)
		local k = st.bonus.token
		local onTime, e1 = ge:step(10.999, "Bonus", k, true, 1)
		expect(e1 == "Bonus" and onTime.boostLeft > 0, "claimed at 3.999 s")
		local edge2 = profileWith({ KOI })
		local g2 = sessionOn(edge2, 0)
		g2:step(0, "Start", nil, true, 1)
		g2:step(7, "Tick", nil, true, 1)
		local k2 = g2:step(7, "Sync", nil, true, 1).bonus.token
		local tooLate, e2 = g2:step(11, "Bonus", k2, true, 1)
		expect(e2 == nil and tooLate.boostLeft == 0, "dead at exactly 4 s, even before the scheduler retired it")
		expectEqual(tooLate.bonus, nil, "and the state no longer shows it")
	end)

	test("a wrong token, no token, someone else's token, a quote token, a claim after Stop or away from the bar: nothing; the real offer stays valid until used", function()
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile, 0)
		gym:step(0, "Start", nil, true, 1)
		gym:step(7, "Tick", nil, true, 1)
		local mine = gym:step(7, "Sync", nil, true, 1).bonus.token
		local foreign = "token-of-somebody-else"
		for i, bad in ipairs({ "", "x", mine .. "x", foreign, 12345, true, {} }) do
			local state, event = gym:step(7.1 + i * 0.01, "Bonus", bad, true, 1)
			expect(event == nil and state.boostLeft == 0 and state.xpBoost == 1, "wrong token " .. i .. ": nothing")
			expect(state.bonus ~= nil and state.bonus.token == mine, "and the real offer is still there " .. i)
		end
		local none, eventNone = gym:step(7.3, "Bonus", nil, true, 1)
		expect(eventNone == nil and none.boostLeft == 0, "no token: nothing")
		-- a client claim with no offer at all (never offered, random or not)
		local fresh = profileWith({ KOI })
		local gf = sessionOn(fresh, 0)
		gf:step(0, "Start", nil, true, 1)
		local invented, eventInvented = gf:step(1, "Bonus", "K1", true, 1)
		expect(eventInvented == nil and invented.boostLeft == 0 and invented.bonus == nil, "a claim before any offer: nothing")
		local bare = profileWith({ KOI })
		local gb = sessionOn(bare)
		gb:step(0, "Start", nil, true, 1)
		local never, eventNever = gb:step(8, "Bonus", "K1", true, 1)
		expect(eventNever == nil and never.boostLeft == 0, "no random source: a claim can never work")
		-- the real token still works after all that
		local ok, eventOk = gym:step(7.5, "Bonus", mine, true, 1)
		expect(eventOk == "Bonus" and ok.boostLeft > 0, "the right token, once")
		-- an offer dies with Stop
		local p2 = profileWith({ KOI })
		local g2 = sessionOn(p2, 0)
		g2:step(0, "Start", nil, true, 1)
		g2:step(7, "Tick", nil, true, 1)
		local k2 = g2:step(7, "Sync", nil, true, 1).bonus.token
		g2:step(7.2, "Stop", nil, true, 1)
		local stopped, eventStopped = g2:step(7.3, "Bonus", k2, true, 1)
		expect(eventStopped == nil and stopped.boostLeft == 0 and stopped.active == false, "after Stop the offer is dead")
		g2:step(7.4, "Start", nil, true, 1)
		local restarted, eventRestarted = g2:step(7.5, "Bonus", k2, true, 1)
		expect(eventRestarted == nil and restarted.boostLeft == 0, "and a new Start does not revive it")
		-- away from the bar (or a lift in flight): the claim is refused and training ends
		local p3 = profileWith({ KOI })
		local g3 = sessionOn(p3, 0)
		g3:step(0, "Start", nil, true, 1)
		g3:step(7, "Tick", nil, true, 1)
		local k3 = g3:step(7, "Sync", nil, true, 1).bonus.token
		local away, eventAway = g3:step(7.2, "Bonus", k3, false, 1)
		expect(eventAway == "End" and away.boostLeft == 0 and away.active == false, "away: no boost, training over")
		local back, eventBack = g3:step(7.3, "Bonus", k3, true, 1)
		expect(eventBack == nil and back.boostLeft == 0, "and the token died with it")
		-- a purchase quote token is not a bonus token and the other way round
		local rich = profileWith({ KOI })
		expect(Profile.setCoins(rich, 0, "1000"), "$1,000")
		local gr = sessionOn(rich, 0)
		gr:step(0, "Start", nil, true, 1)
		gr:step(7, "Tick", nil, true, 1)
		local bonusToken = gr:step(7, "Sync", nil, true, 1).bonus.token
		gr:step(7.1, "Stop", nil, true, 1)
		local quote = gr:step(7.2, "Quote", nil, true, 1)
		expect(type(quote.quote) == "string" and quote.quote ~= bonusToken, "a quote has its own token")
		expectEqual(gr:step(7.3, "Buy", bonusToken, true, 1).purchased, false, "a bonus token buys nothing")
		expect(rich.coins == "1000" and rich.gym.barId == 1, "nothing spent")
		quote = gr:step(7.4, "Quote", nil, true, 1)
		gr:step(7.5, "Cancel", nil, true, 1)
		gr:step(7.6, "Start", nil, true, 1)
		local cross, eventCross = gr:step(7.7, "Bonus", quote.quote, true, 1)
		expect(eventCross == nil and cross.boostLeft == 0, "a quote token boosts nothing")
	end)

	test("with the `strong` pass the boost multiplies: Strength x2 (the pass alone), XP x4, on every bar; the shown per-rep gains stay the pass's", function()
		for i, bar in ipairs(BARS) do
			local profile = profileWith({ KOI })
			expect(Profile.setStation(profile, i), "own bar " .. i)
			expect(Profile.setPass(profile, 0, "strong", true), "own strong")
			local mult = Profile.workout(profile)
			expectEqual(mult, 2, "a 2x workout")
			local gym = sessionOn(profile, 0)
			gym:step(0, "Start", nil, true, mult)
			local head = frames(gym, 0, 6.9, 60, mult)
			local before = head[#head].state
			expect(before.rep.strength == 2 * bar.strength and before.rep.xp == 2 * bar.xp and before.rep.multiplier == 1, "the pass alone: x2 / x2 on bar " .. i)
			local s0, x0 = profile.strength, totalXp(profile.gym)
			local token = gym:step(7, "Tick", nil, true, mult).bonus.token
			local claimed = gym:step(7.05, "Bonus", token, true, mult)
			expect(claimed.strengthGain == 2 * bar.strength and claimed.xpGain == 2 * bar.xp and claimed.xpBoost == 2, "shown gains: the pass's; xpBoost says x2 on bar " .. i)
			local run = frames(gym, 7.05, 13, 60, mult)
			local n = 0
			for _, row in ipairs(run) do
				if row.event == "Rep" then
					n = n + 1
					expect(row.state.rep.boosted and row.state.rep.strength == 2 * bar.strength and row.state.rep.xp == 4 * bar.xp, "pass and boost: Strength x2, XP x4 on bar " .. i)
				end
			end
			expectEqual(n, 10, "ten boosted reps on bar " .. i)
			expectEqual(profile.strength - s0, n * 2 * bar.strength, "Strength: the pass only, bar " .. i)
			expectEqual(totalXp(profile.gym) - x0, n * 4 * bar.xp, "XP: pass x boost, bar " .. i)
		end
		-- a rep that started without the pass is not doubled by it, with or without the boost
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile, 0)
		gym:step(0, "Start", nil, true, 1)
		frames(gym, 0, 7, 60, 1)
		local token = gym:step(7, "Sync", nil, true, 1).bonus.token
		gym:step(7.1, "Bonus", token, true, 1)
		local s0, x0 = profile.strength, totalXp(profile.gym)
		local rep = gym:step(7.2, "Tick", nil, true, 2) -- the pass arrives mid-rep
		expect(rep.rep.strength == 1 and rep.rep.xp == 20, "started at x1: Strength x1, XP x2 from the boost alone")
		local rep2 = gym:step(7.8, "Tick", nil, true, 2)
		expect(rep2.rep.strength == 2 and rep2.rep.xp == 40, "the next rep has the pass: Strength x2, XP x4")
		expect(profile.strength == s0 + 3 and totalXp(profile.gym) == x0 + 60, "exact totals")
	end)

	test("level-ups across the boost: XP carries over every level exactly (levels have no end), rep.levels counts them, Strength is untouched by it", function()
		-- the free bar from level 1: 120 XP for level 2. Twelve plain reps = 120 XP; with a boost
		-- the level comes sooner and the remainder is carried.
		local profile = profileWith({ KOI })
		local gym = sessionOn(profile, 0)
		gym:step(0, "Start", nil, true, 1)
		frames(gym, 0, 7, 60, 1) -- 11 reps: 110 XP
		expect(profile.gym.level == 1 and profile.gym.xp == 110, "110 / 120 before the claim")
		local token = gym:step(7, "Sync", nil, true, 1).bonus.token
		gym:step(7.1, "Bonus", token, true, 1)
		local up, event = gym:step(7.2, "Tick", nil, true, 1)
		expect(event == "Rep" and up.rep.xp == 20 and up.rep.levels == 1, "the boosted rep crosses the level")
		expect(up.level == 2 and up.xp == 10 and up.needed == 200, "level 2 with 10 XP carried (110 + 20 - 120)")
		expectEqual(profile.strength, 12, "12 reps: 12 Strength")
		-- high levels, the top bar, the pass and the boost together: 96 XP a rep, checked rep by rep
		local big = profileWith({ KOI })
		expect(Profile.setStation(big, 15), "the top bar")
		expect(Profile.setPass(big, 0, "strong", true), "strong")
		expect(Profile.setGymLevel(big, 4), "level 4 (360 XP a level)")
		local g2 = sessionOn(big, { 0, 0 })
		g2:step(0, "Start", nil, true, 2)
		local level, xp, strength = 4, 0, big.strength
		local ups, boosted = 0, 0
		local token2 = nil
		local t = 0
		local function follow(rows)
			for _, row in ipairs(rows) do
				if row.event == "Rep" then
					local gain = row.state.rep.xp
					expectEqual(gain, row.state.rep.boosted and 96 or 48, "XP of the rep at " .. row.t)
					xp = xp + gain
					local crossed = 0
					while xp >= Strength.needed(level) do
						xp = xp - Strength.needed(level)
						level = level + 1
						crossed = crossed + 1
					end
					strength = strength + 15000
					ups = ups + crossed
					if row.state.rep.boosted then
						boosted = boosted + 1
					end
					expectEqual(row.state.rep.levels, crossed, "rep.levels at " .. row.t)
					expect(row.state.level == level and row.state.xp == xp and row.state.needed == Strength.needed(level), "level and XP after the rep at " .. row.t)
					expectEqual(row.state.strength, strength, "Strength after the rep at " .. row.t)
				end
				if row.state.bonus then
					token2 = row.state.bonus.token
				end
			end
		end
		follow(frames(g2, 0, 7.02, 60, 2))
		g2:step(7.03, "Bonus", token2, true, 2)
		follow(frames(g2, 7.03, 20.03, 60, 2))
		expectEqual(boosted, 10, "ten boosted reps")
		expect(ups >= 4, "several level-ups, some inside the boost (" .. ups .. ")")
		expect(big.gym.level == level and big.gym.xp == xp and big.strength == strength, "the saved profile is exactly the sum")
		expectEqual(big.gym.barId, 15, "and the bar is what was bought")
	end)

	test("the purchase flow is untouched by all this: no Quote or Buy while training, Stop -> Quote -> Buy(token) buys once, a boost survives the purchase and never touches the wallet", function()
		local profile = profileWith({ KOI })
		expect(Profile.setCoins(profile, 0, "100"), "exactly $100")
		local gym = sessionOn(profile, 0)
		gym:step(0, "Start", nil, true, 1)
		frames(gym, 0, 7, 60, 1)
		local coins = profile.coins
		local token = gym:step(7, "Sync", nil, true, 1).bonus.token
		gym:step(7.1, "Bonus", token, true, 1)
		expectEqual(profile.coins, coins, "a claim costs nothing")
		local refused = gym:step(7.15, "Quote", nil, true, 1)
		expect(refused.quote == nil and refused.active == true, "no quote while training")
		expectEqual(refused.message, "Press STOP to change bars.", "with the reason")
		expectEqual(gym:step(7.16, "Buy", token, true, 1).purchased, false, "no buying while training, least of all with a bonus token")
		expect(profile.gym.barId == 1 and profile.coins == coins, "nothing bought, nothing spent")
		local stopped = gym:step(7.3, "Stop", nil, true, 1)
		expect(stopped.active == false and stopped.boostLeft > 5.7, "stopped; the boost keeps running on the clock")
		local quote = gym:step(7.4, "Quote", nil, true, 1)
		expect(type(quote.quote) == "string" and quote.nextName == "Coral Cove" and quote.nextCostLabel == "$100", "the quote for Coral Cove")
		expect(quote.nextStrengthGain == 2 and quote.nextXpGain == 11, "the state says what the next bar gives a rep")
		local bought, event = gym:step(7.5, "Buy", quote.quote, true, 1)
		expect(event == "Purchase" and bought.purchased and bought.barId == 2, "bought with the quote's token")
		expectEqual(profile.coins, "0", "$100 deducted, once")
		expectEqual(gym:step(7.6, "Buy", quote.quote, true, 1).purchased, false, "the token is used up")
		expect(bought.nextName == "Volt Eel" and bought.nextStrengthGain == 3 and bought.nextXpGain == 12, "the next bar in line")
		-- training on: the new bar's gains, still doubled XP while the old boost lasts (until 13.1)
		gym:step(7.7, "Start", nil, true, 1)
		local rep = gym:step(8.3, "Tick", nil, true, 1)
		expect(rep.rep.strength == 2 and rep.rep.xp == 22 and rep.rep.boosted, "Coral Cove: +2 Strength, +11 XP doubled")
		local run = frames(gym, 8.3, 14, 60, 1)
		local lastRep = nil
		for _, row in ipairs(run) do
			if row.event == "Rep" then
				lastRep = row
			end
		end
		expect(lastRep.state.rep.boosted == false and lastRep.state.rep.xp == 11 and lastRep.state.rep.strength == 2, "after the boost: +2 / +11")
		expectEqual(profile.coins, "0", "training never touches the wallet")
		-- the top bar: nothing to buy, the tag fields are nil
		local top = profileWith({ KOI })
		expect(Profile.setStation(top, 15), "the top bar")
		local gt = sessionOn(top, 0)
		local state = gt:step(0, "Sync", nil, true, 1)
		expect(state.nextName == nil and state.nextStrengthGain == nil and state.nextXpGain == nil, "no next bar after the last")
	end)
end
