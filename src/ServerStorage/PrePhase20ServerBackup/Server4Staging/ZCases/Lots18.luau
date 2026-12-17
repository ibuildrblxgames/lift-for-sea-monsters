--!nonstrict
-- SERVER18 working tool (Edit mode only, NOT part of the game): the phase 18 integration cases
-- (FOUR REAL PLOTS PER SERVER), a child of ZCases. ZCases calls the function below with its `cases`
-- table and its helpers, so these run in the same H.run as the others. Every case drives a fresh
-- LiftService through its stand-in remotes exactly as clients would, with several players.
--   w.join(userId [, spot])        the server gives the lot; the stand-in stands on ITS OWN lot
--   w.move(player, spot [, lot])   a spot of the own lot, or of another lot
--   w.pierCalls[i] = { method, lot, args }   the recording PierBuilder stand-in (forLot / setOwner)
--   w.pierOwners[k], w.piers[k].Spawn, w.rebuildPier(k), w.lotCalls(k, method, from)   see ZHarness
return function(cases, h)
	local open, ready = h.open, h.ready
	local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
	local FULL = "This server is full, please rejoin."
	local FEAST_PASS = 2121419702 -- RoyalFeast.passId (the owner's pass, on sale since phase 18)

	-- everything of a profile that another player's action must never change, as one text
	local function mark(profile)
		local parts = { "cash=" .. tostring(profile.coins), "strength=" .. tostring(profile.strength), "catches=" .. tostring(profile.catches) }
		local gym = profile.gym or {}
		table.insert(parts, "gym=" .. table.concat({ tostring(gym.barId), tostring(gym.level), tostring(gym.xp), tostring(gym.carryS or 0), tostring(gym.carryX or 0) }, "/"))
		for i = 1, #profile.slots do
			local slot = profile.slots[i]
			table.insert(parts, i .. ":" .. (slot and (tostring(slot.speciesId) .. "#" .. tostring(slot.uid)) or "-"))
		end
		local bait = type(profile.bait) == "table" and profile.bait or {}
		local owned = {}
		for id in pairs(type(bait.owned) == "table" and bait.owned or {}) do
			table.insert(owned, id)
		end
		table.sort(owned)
		table.insert(parts, "bait=" .. tostring(bait.equipped) .. "[" .. table.concat(owned, ",") .. "]")
		local pending = profile.pendingCatch
		table.insert(parts, "pending=" .. (pending and (tostring(pending.speciesId) .. "#" .. tostring(pending.uid)) or "-"))
		local lucky = type(profile.LuckyShop) == "table" and profile.LuckyShop or {}
		table.insert(parts, "charges=" .. tostring(lucky.charges))
		local passes = {}
		for key, value in pairs(type(profile.passes) == "table" and profile.passes or {}) do
			if value then
				table.insert(passes, key)
			end
		end
		table.sort(passes)
		table.insert(parts, "passes=" .. table.concat(passes, ","))
		return table.concat(parts, " ")
	end

	-- every world call recorded after index `from` landed on lot k; returns how many there were
	local function onlyLot(t, w, from, k, label)
		local n = 0
		for i = from + 1, #w.pierCalls do
			local call = w.pierCalls[i]
			if call.lot ~= k then
				error(label .. ": a world call landed on lot " .. tostring(call.lot) .. " (" .. tostring(call.method) .. "), wanted lot " .. tostring(k), 0)
			end
			n += 1
		end
		t.check(true, label)
		return n
	end

	-- every Notice / Result / ShopOffer sent after index `from` went to `player`
	local function onlyTo(t, w, from, player, label)
		for i = from + 1, #w.sent do
			local m = w.sent[i]
			if (m.name == "Notice" or m.name == "Result" or m.name == "ShopOffer") and m.player ~= player then
				error(label .. ": a " .. m.name .. " (" .. tostring(m.args[1]) .. ") went to player " .. tostring(m.player.UserId), 0)
			end
		end
		t.check(true, label)
	end

	-- the first message of a remote sent to a player (name, kind), with what the harness noted when it was sent
	local function firstSent(w, name, player)
		for _, m in ipairs(w.sent) do
			if m.name == name and m.player == player then
				return m
			end
		end
		return nil
	end

	local function stateOf(w, player)
		local session = w.LiftService.getSession(player)
		return session and session.state or nil
	end

	-- sell the tutorial Koi: an empty tank earns nothing, so a wallet only moves by its owner's own actions
	local function emptyTank(w, player)
		local snap = w.snap(player)
		w.fire("Tank", player, "sell", { slot = 1, uid = snap.slots[1].uid })
		return w.LiftService.getProfile(player)
	end

	local function sameLots(t, w, wanted, label)
		local got = w.LiftService.lots()
		for k = 1, 4 do
			t.equal(got[k], wanted[k], label .. ": the holder of lot " .. k)
		end
	end

	----------------------------------------------------------------------------------------
	cases["90 phase 18 / lots: two, three and four players join and get lots 1, 2, 3, 4 (the lowest free one): the attribute Lot, RespawnLocation and setOwner are in place before the first Snapshot; snapshot.lot; the profile is drawn on the own lot only"] = function(t)
		local w = open(t, { pier = true })
		local Lots = w.Lots
		t.equal(Lots.count, 4, "four lots")
		t.check(Lots.offsets[1] == 0 and Lots.offsets[2] == 44 and Lots.offsets[3] == -44 and Lots.offsets[4] == 88, "the offsets 0, 44, -44, 88")
		local players = {}
		for n, id in ipairs({ 41, 42, 43, 44 }) do
			local from = #w.pierCalls
			local p = w.join(id)
			players[n] = p
			t.equal(p:GetAttribute("Lot"), n, "player " .. id .. ": attribute Lot")
			t.equal(w.LiftService.lotOf(p), n, "player " .. id .. ": the server's own record")
			t.equal(p.kicked, nil, "not kicked")
			t.equal(p.RespawnLocation, w.piers[n].Spawn, "RespawnLocation = the Spawn of Pier" .. n)
			-- the first Snapshot: the lot was already given, the spawn set and the pier claimed
			local first = firstSent(w, "Snapshot", p)
			t.check(first ~= nil, "a first Snapshot")
			t.equal(first.args[1].lot, n, "snapshot.lot in the FIRST snapshot")
			t.equal(first.lotAtSend, n, "the attribute Lot was set before the first Snapshot")
			t.equal(first.respawnAtSend, w.piers[n].Spawn, "RespawnLocation was set before the first Snapshot")
			t.equal(first.ownerAtSend, id, "PierBuilder.setOwner had been called before the first Snapshot")
			t.equal(w.snap(p).lot, n, "snapshot.lot in a later snapshot")
			-- the world calls of this join: setOwner(n, userId, displayName) first, then the profile, all on lot n
			local claim = w.pierCalls[from + 1]
			t.check(claim ~= nil and claim.method == "setOwner" and claim.lot == n, "the first world call of the join is setOwner on lot " .. n)
			t.check(claim.args[1] == id and claim.args[2] == "Player " .. id, "setOwner(" .. n .. ", userId, displayName)")
			t.equal(#w.lotCalls(n, "setOwner", from), 1, "setOwner once")
			t.equal(w.pierOwners[n], id, "the pier's owner")
			local count = onlyLot(t, w, from, n, "join of player " .. id .. ": every world call on lot " .. n)
			t.check(count > 10, "the profile was drawn (" .. count .. " calls)")
			for _, method in ipairs({ "setExhibit", "setDisc", "setMedallion", "setRigTier", "setBait", "setSlamLevel", "setDial", "setSign", "setCoralTease" }) do
				t.check(#w.lotCalls(n, method, from) >= 1, "join of player " .. id .. ": " .. method .. " on lot " .. n)
			end
			-- the earlier players keep their lots
			for m = 1, n do
				t.equal(players[m]:GetAttribute("Lot"), m, "player " .. m .. " keeps lot " .. m)
				t.equal(w.snap(players[m]).lot, m, "and its snapshot says so")
				t.equal(players[m].RespawnLocation, w.piers[m].Spawn, "and its spawn")
			end
			-- with two, three and four players in the server
			local wanted = {}
			for m = 1, n do
				wanted[m] = 40 + m
			end
			sameLots(t, w, wanted, n .. " players")
		end
		-- the join order decides, not the user id: a fresh server, the higher id first
		w.close()
		local w2 = open(t, { pier = true })
		local late = w2.join(99)
		local early = w2.join(7)
		t.check(late:GetAttribute("Lot") == 1 and early:GetAttribute("Lot") == 2, "lots follow the join order")
		w2.close()
	end

	----------------------------------------------------------------------------------------
	cases["91 phase 18 / lots: with two, three and four players each lifts, releases, trains, buys bait, keeps a pending catch and docks it: wallets, tanks, Strength, bait and pending catches never mix, every world call lands on the caller's own lot and every notice goes to the caller"] = function(t)
		for count = 2, 4 do
			local w = open(t, { pier = true })
			local B = w.Cash.BigCash
			local ps, profiles = {}, {}
			for n = 1, count do
				ps[n] = ready(w, 40 + n)
				t.equal(ps[n]:GetAttribute("Lot"), n, count .. " players: lot of player " .. n)
			end
			for n = 1, count do
				profiles[n] = emptyTank(w, ps[n])
				w.fire("Preview", ps[n], "landed", 250) -- the first three baits are unlocked
				w.fire("Preview", ps[n], "coins", tostring(5000 * n))
				t.equal(profiles[n].coins, tostring(5000 * n), "the wallet of player " .. n)
			end
			local function others(actor)
				local marks = {}
				for n = 1, count do
					if n ~= actor then
						marks[n] = mark(profiles[n])
					end
				end
				return marks
			end
			local function untouched(actor, marks, label)
				for n, text in pairs(marks) do
					t.equal(mark(profiles[n]), text, count .. " players, " .. label .. " by player " .. actor .. ": player " .. n .. " is untouched")
				end
			end
			local results = {}
			for actor = 1, count do
				local p, profile = ps[actor], profiles[actor]
				local label = count .. " players, player " .. actor

				-- a lift, released for cash: the payout is the actor's
				local marks, from, sentFrom = others(actor), #w.pierCalls, #w.sent
				local wallet = profile.coins
				w.species = { actor + 1 }
				local released = w.lift(p, 2, 0.5)
				t.check(released ~= nil and released.seq == 2, label .. ": a Result")
				w.decide(p, "Release")
				local note = w.notice(p, "Released")
				t.check(note ~= nil and note.coins == released.payout, label .. ": Released pays the payout")
				t.equal(profile.coins, B.add(wallet, released.payout), label .. ": the payout is in the actor's wallet")
				untouched(actor, marks, "a released lift")
				onlyLot(t, w, from, actor, label .. ": the lift's world calls are on the own lot")
				onlyTo(t, w, sentFrom, p, label .. ": the lift's messages go to the actor")

				-- training on the own rig: five reps = two kit reps = +2 Strength
				marks, from, sentFrom = others(actor), #w.pierCalls, #w.sent
				w.move(p, "training")
				w.reps(p, 5)
				w.move(p, "station")
				t.equal(profile.strength, 2, label .. ": +2 Strength")
				untouched(actor, marks, "training")
				local drawn = onlyLot(t, w, from, actor, label .. ": the training's world calls are on the own lot")
				t.check(drawn >= 5 and #w.lotCalls(actor, "setDial", from) >= 5, label .. ": the dial of the own lot followed the reps")
				onlyTo(t, w, sentFrom, p, label .. ": the training's messages go to the actor")
				t.equal(w.count("Notice", p, "Trained"), 5, label .. ": five Trained notices, the actor's")

				-- a bait from the shop: one tap, the actor's cash, the actor's stall
				marks, from, sentFrom = others(actor), #w.pierCalls, #w.sent
				local baitId, price = "bread_bite", "40"
				if actor % 2 == 0 then
					baitId, price = "reef_shrimp", "1600"
				end
				wallet = profile.coins
				local state, why = w.market(p, "buy", baitId, price)
				t.check(state ~= nil and state.equipped == baitId and state.owned[baitId] == true, label .. ": bought " .. baitId .. " (" .. tostring(why) .. ")")
				t.equal(profile.coins, B.sub(wallet, price), label .. ": the price left the actor's wallet")
				t.equal(profile.bait.equipped, baitId, label .. ": equipped")
				untouched(actor, marks, "a bait purchase")
				onlyLot(t, w, from, actor, label .. ": the purchase's world calls are on the own lot")
				t.check(#w.lotCalls(actor, "setBait", from) >= 1, label .. ": the shelf of the own stall was redrawn")
				onlyTo(t, w, sentFrom, p, label .. ": the purchase's messages go to the actor")

				-- a catch left pending (the decision comes later)
				marks, from, sentFrom = others(actor), #w.pierCalls, #w.sent
				w.species = { actor + 1 }
				local result = w.lift(p, 3, 0.5)
				results[actor] = result
				t.check(result ~= nil and result.seq == 3, label .. ": the pending Result")
				t.check(type(profile.pendingCatch) == "table" and profile.pendingCatch.speciesId == result.speciesId and profile.pendingCatch.uid == result.uid, label .. ": the pending catch is on the actor's profile")
				t.equal(stateOf(w, p), "Pending", label .. ": Pending")
				untouched(actor, marks, "a pending catch")
				onlyLot(t, w, from, actor, label .. ": the catch's world calls are on the own lot")
				onlyTo(t, w, sentFrom, p, label .. ": the catch's messages go to the actor")
			end

			-- everybody holds a pending catch of their own: different creatures, different catch ids
			for a = 1, count do
				for b = a + 1, count do
					t.check(results[a].catchId ~= results[b].catchId, count .. " players: catch ids differ")
					t.check(results[a].speciesId ~= results[b].speciesId, count .. " players: the forced creatures differ")
				end
			end
			-- nobody can decide somebody else's catch
			w.wait(30)
			local stolen = others(0)
			w.fire("Decision", ps[1], results[2].catchId, "Dock", 1)
			w.fire("Decision", ps[2], results[1].catchId, "Release")
			for n = 1, count do
				t.equal(mark(profiles[n]), stolen[n], count .. " players: a Decision with another player's catch id changes nothing (player " .. n .. ")")
				t.equal(stateOf(w, ps[n]), "Pending", "still Pending")
			end
			-- each docks the own catch into the own tank
			for actor = 1, count do
				local p, profile = ps[actor], profiles[actor]
				local label = count .. " players, player " .. actor
				local tanks, from, sentFrom = {}, #w.pierCalls, #w.sent
				for n = 1, count do
					if n ~= actor then
						tanks[n] = mark(profiles[n])
					end
				end
				w.fire("Decision", p, results[actor].catchId, "Dock", 1)
				local docked = w.notice(p, "Docked")
				t.check(docked ~= nil and docked.slot == 1 and docked.speciesId == results[actor].speciesId, label .. ": Docked")
				t.check(profile.slots[1] and profile.slots[1].speciesId == results[actor].speciesId and profile.slots[1].uid == results[actor].uid, label .. ": the own catch is in the own tank")
				t.equal(profile.pendingCatch, nil, label .. ": nothing pending any more")
				for n, text in pairs(tanks) do
					t.equal(mark(profiles[n]), text, label .. " docks: player " .. n .. " is untouched")
				end
				onlyLot(t, w, from, actor, label .. ": the dock's world calls are on the own lot")
				local exhibit = w.lotCalls(actor, "setExhibit", from)
				t.check(#exhibit == 1 and exhibit[1].args[1] == 1 and exhibit[1].args[2] == results[actor].speciesId, label .. ": setExhibit(1, the catch) on the own lot")
				onlyTo(t, w, sentFrom, p, label .. ": the dock's messages go to the actor")
			end
			-- the end state: everybody has exactly the own things, and no lot ever showed another player's creature
			for n = 1, count do
				local profile = profiles[n]
				t.equal(profile.strength, 2, count .. " players: Strength of player " .. n)
				t.equal(profile.bait.equipped, n % 2 == 0 and "reef_shrimp" or "bread_bite", count .. " players: the bait of player " .. n)
				t.equal(profile.slots[1].speciesId, results[n].speciesId, count .. " players: the tank of player " .. n)
				t.equal(profile.slots[2], false, "and nothing else in it")
				t.equal(w.count("Notice", ps[n], "Released"), 1, "one Released notice each")
				t.equal(w.count("Notice", ps[n], "Bought"), 1, "one Bought notice each")
				t.equal(w.count("Notice", ps[n], "Docked"), 2, "two Docked notices each (the tutorial Koi and the catch)")
				local snap = w.snap(ps[n])
				t.check(snap.lot == n and snap.strength == 2 and snap.bait.equipped == profile.bait.equipped and snap.slots[1].speciesId == results[n].speciesId, count .. " players: the snapshot of player " .. n .. " is its own")
			end
			for _, call in ipairs(w.pierCalls) do
				if call.method == "setExhibit" and call.args[2] ~= nil then
					for n = 1, count do
						if call.args[2] == results[n].speciesId then
							t.check(call.lot == n, count .. " players: the creature of player " .. n .. " was only ever shown on lot " .. n)
						end
					end
				end
			end
			for k = count + 1, 4 do
				t.equal(#w.lotCalls(k), 0, count .. " players: nothing was ever drawn on the vacant lot " .. k)
			end
			w.close()
		end
	end

	----------------------------------------------------------------------------------------
	cases["92 phase 18 / lots: the position rules are the player's own lot's: a lift is TooFar at another lot's feet marker and accepted at the own; training only at the own rig; two players train at the same time on their own rigs; a vacant lot's marker does nothing"] = function(t)
		local w = open(t, { pier = true })
		local Lots = w.Lots
		local ps, profiles = {}, {}
		for n = 1, 4 do
			ps[n] = ready(w, 40 + n)
			profiles[n] = w.LiftService.getProfile(ps[n])
		end
		-- the geometry: lot k's spots are lot 1's moved by the lot's offset along X
		for k = 1, 4 do
			local delta = w.spot("station", k) - w.spot("station", 1)
			t.check(delta.X == Lots.offsets[k] and delta.Y == 0 and delta.Z == 0, "lot " .. k .. ": the station is lot 1's moved by " .. Lots.offsets[k])
			t.check((w.spot("training", k) - w.spot("training", 1)).X == Lots.offsets[k], "lot " .. k .. ": the rig too")
			t.equal(ps[k].root.Position, w.spot("station", k), "player " .. k .. " stands at the own station")
		end
		-- a lift: every player at every lot's feet marker
		local seq = 1
		for k = 1, 4 do
			for j = 1, 4 do
				seq += 1
				w.move(ps[k], "station", j)
				w.clear()
				w.fire("Begin", ps[k], seq)
				if j == k then
					t.equal(stateOf(w, ps[k]), "Charging", "player on lot " .. k .. " at the own feet marker: the lift starts")
					t.equal(w.denied(ps[k]), nil, "no refusal")
					w.fire("Cancel", ps[k], seq)
					t.equal(stateOf(w, ps[k]), "Idle", "cancelled")
				else
					t.equal(stateOf(w, ps[k]), "Idle", "player on lot " .. k .. " at lot " .. j .. "'s feet marker: no lift")
					t.equal(w.denied(ps[k]), "TooFar", "... refused TooFar")
				end
			end
			w.move(ps[k], "station")
		end
		-- the contract's own words: a player on lot 2 is refused at lot 1's positions and accepted at lot 2's
		local b = ps[2]
		w.move(b, "station", 1)
		w.clear()
		w.fire("Begin", b, 100)
		t.check(w.denied(b) == "TooFar" and w.last("Result", b) == nil, "lot 2's player at lot 1's station: TooFar, no Result")
		w.move(b, "station", 2)
		local result = w.lift(b, 101, 0.5)
		t.check(result ~= nil and result.seq == 101, "at lot 2's station: the lift is committed")
		w.decide(b, "Release")
		-- a boosted slam obeys the same rule
		w.fire("Preview", b, "charges", 2)
		w.move(b, "station", 3)
		w.clear()
		w.fire("Begin", b, 102, { boosted = true })
		t.check(w.denied(b) == "TooFar" and profiles[2].LuckyShop.charges == 2, "a 100x slam at another lot: TooFar, no charge spent")
		w.move(b, "station")

		-- training: only at the own rig
		for k = 1, 4 do
			for j = 1, 4 do
				w.move(ps[k], "training", j)
				local before = profiles[k].strength * 5 + (profiles[k].gym.carryS or 0)
				local state = w.gym(ps[k], "Start")
				w.tick(0.6 + 1 / 64)
				local after = profiles[k].strength * 5 + (profiles[k].gym.carryS or 0)
				if j == k then
					t.check(state ~= nil and state.active == true, "player on lot " .. k .. " at the own rig: training starts")
					t.equal(after, before + 2, "... and the rep counts")
				else
					t.check(state ~= nil and state.active == false and state.message == "Stand at your pull-up bar.", "player on lot " .. k .. " at lot " .. j .. "'s rig: no training")
					t.equal(after, before, "... and no rep")
				end
				w.gym(ps[k], "Stop")
			end
			w.move(ps[k], "station")
		end

		-- two (here: all four) train at the same time, each on the own rig
		local before = {}
		for k = 1, 4 do
			before[k] = profiles[k].strength * 5 + (profiles[k].gym.carryS or 0)
			w.move(ps[k], "training")
			t.equal(w.gym(ps[k], "Start").active, true, "player " .. k .. " trains")
		end
		for _ = 1, 5 do
			w.tick(0.6 + 1 / 64)
		end
		for k = 1, 4 do
			t.equal(profiles[k].strength * 5 + (profiles[k].gym.carryS or 0), before[k] + 10, "five reps for player " .. k .. " while the others train too")
		end
		-- one of them walks over to a neighbour's rig: that training ends, the neighbour's goes on
		w.move(ps[1], "training", 2)
		w.tick(0.6 + 1 / 64)
		t.equal(profiles[1].strength * 5 + (profiles[1].gym.carryS or 0), before[1] + 10, "player 1 at lot 2's rig: the training ended, no rep")
		t.equal(profiles[2].strength * 5 + (profiles[2].gym.carryS or 0), before[2] + 12, "player 2 goes on")
		t.equal(w.gymState(ps[1]).active, false, "player 1 was told")
		for k = 1, 4 do
			w.gym(ps[k], "Stop")
		end
		t.equal(#w.gymWarnings, 0, "the gym never failed")
		w.close()

		-- a vacant lot: its markers work for nobody
		local w2 = open(t, { pier = true })
		local a = ready(w2, 41)
		for _, j in ipairs({ 2, 3, 4 }) do
			w2.move(a, "station", j)
			w2.clear()
			w2.fire("Begin", a, 10 + j)
			t.equal(w2.denied(a), "TooFar", "the feet marker of the vacant lot " .. j .. " does nothing")
			w2.move(a, "training", j)
			t.equal(w2.gym(a, "Start").active, false, "nor its rig")
		end
		t.equal(#w2.lotCalls(2) + #w2.lotCalls(3) + #w2.lotCalls(4), 0, "nothing was drawn on a vacant lot")
		w2.close()
	end

	----------------------------------------------------------------------------------------
	cases["93 phase 18 / lots: leaving frees the lot at once (setOwner(k, nil)); the next joiner gets the lowest free lot; a player who rejoins gets the own things back, drawn on the NEW lot; a player who leaves while loading or with a pending catch frees the lot too"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local a, b, c = ready(w, 41), ready(w, 42), ready(w, 43)
		local pb = w.LiftService.getProfile(b)
		-- B's things: Strength, a bait, a second creature, cash
		w.fire("Preview", b, "landed", 250)
		w.fire("Preview", b, "coins", "2000")
		w.move(b, "training")
		w.reps(b, 5)
		w.move(b, "station")
		t.check(w.market(b, "buy", "reef_shrimp", "1600") ~= nil, "B bought Reef Shrimp")
		w.species = { 4 }
		local second = w.lift(b, 2, 0.5)
		w.decide(b, "Dock", 2)
		local koi = pb.slots[1].speciesId
		t.check(pb.slots[2].speciesId == second.speciesId and second.speciesId ~= koi, "B's second creature")
		local strength, cash = pb.strength, pb.coins

		-- B leaves: lot 2 is vacant at once, lots 1 and 3 are untouched
		local from = #w.pierCalls
		w.leave(b)
		local freed = w.lotCalls(2, nil, from)
		t.check(#freed == 1 and freed[1].method == "setOwner" and freed[1].args[1] == nil, "leaving: exactly setOwner(2, nil) on lot 2")
		onlyLot(t, w, from, 2, "leaving: no other lot is touched")
		t.equal(w.pierOwners[2], nil, "lot 2 is vacant")
		sameLots(t, w, { 41, nil, 43 }, "after B left")
		t.equal(w.LiftService.lotOf(b), nil, "B holds nothing")
		t.check(a:GetAttribute("Lot") == 1 and c:GetAttribute("Lot") == 3 and w.snap(a).lot == 1 and w.snap(c).lot == 3, "A and C keep their lots")
		t.check(a.RespawnLocation == w.piers[1].Spawn and c.RespawnLocation == w.piers[3].Spawn, "and their spawns")
		t.equal(w.backend.docs.u_42.lock, nil, "B's profile was saved and released")

		-- the next joiner gets the lowest free lot: 2 (not 4)
		from = #w.pierCalls
		local d = ready(w, 44)
		t.equal(d:GetAttribute("Lot"), 2, "the next joiner gets lot 2")
		t.equal(w.pierOwners[2], 44, "lot 2 is D's")
		onlyLot(t, w, from, 2, "D's join and first catch: lot 2 only")
		sameLots(t, w, { 41, 44, 43 }, "after D joined")

		-- A leaves; B comes back: the lowest free lot is now 1, and B's things are drawn there
		w.leave(a)
		sameLots(t, w, { nil, 44, 43 }, "after A left")
		from = #w.pierCalls
		local sentFrom = #w.sent
		local b2 = w.join(42)
		t.equal(b2:GetAttribute("Lot"), 1, "B is back on lot 1 (the lowest free one), not on the old lot 2")
		t.equal(b2.RespawnLocation, w.piers[1].Spawn, "with lot 1's spawn")
		local back = w.last("Snapshot", b2)
		t.equal(back.lot, 1, "snapshot.lot")
		t.equal(back.strength, strength, "Strength restored")
		t.check(w.Cash.BigCash.compare(back.coins, cash) >= 0, "the wallet restored (" .. tostring(back.coins) .. ")")
		t.check(back.bait.equipped == "reef_shrimp" and back.bait.owned.reef_shrimp == true, "the bait restored")
		t.check(back.slots[1].speciesId == koi and back.slots[2].speciesId == second.speciesId and back.slots[2].uid == second.uid, "the tank restored")
		local claim = w.pierCalls[from + 1]
		t.check(claim.method == "setOwner" and claim.lot == 1 and claim.args[1] == 42, "setOwner(1, B) first")
		onlyLot(t, w, from, 1, "B's return: every world call on lot 1")
		local shown = {}
		for _, call in ipairs(w.lotCalls(1, "setExhibit", from)) do
			shown[call.args[1]] = call.args[2]
		end
		t.check(shown[1] == koi and shown[2] == second.speciesId and shown[3] == nil, "B's creatures are drawn on lot 1")
		local shelf = w.lotCalls(1, "setBait", from)
		t.check(#shelf >= 1 and shelf[#shelf].args[1] == 2, "B's bait (catalogue index 2) is on lot 1's shelf")
		onlyTo(t, w, sentFrom, b2, "B's return: messages to B")
		-- lot 2 still shows D, lot 3 still C: nothing of B there
		t.check(w.pierOwners[2] == 44 and w.pierOwners[3] == 43, "D and C keep their plots")
		sameLots(t, w, { 42, 44, 43 }, "after B came back")

		-- a player with a pending catch leaves: only that player's catch is settled, the lot is freed
		local pd = w.LiftService.getProfile(d)
		local pc = w.LiftService.getProfile(c)
		w.species = { 5 }
		local pendingC = w.lift(c, 2, 0.5)
		w.species = { 6 }
		local pendingD = w.lift(d, 2, 0.5)
		t.check(pc.pendingCatch ~= nil and pd.pendingCatch ~= nil, "C and D both hold a pending catch")
		w.leave(d)
		t.equal(w.backend.docs.u_44.data.pendingCatch, nil, "D's catch was settled on the way out")
		t.equal(w.backend.docs.u_44.data.slots[2].speciesId, pendingD.speciesId, "into D's own tank")
		t.check(pc.pendingCatch ~= nil and pc.pendingCatch.speciesId == pendingC.speciesId and stateOf(w, c) == "Pending", "C's catch is still pending, untouched")
		t.equal(pc.slots[2], false, "and C's tank did not get D's creature")
		sameLots(t, w, { 42, nil, 43 }, "after D left")
		t.equal(w.pierOwners[2], nil, "lot 2 is vacant again")
		w.decide(c, "Dock", 2)
		t.equal(pc.slots[2].speciesId, pendingC.speciesId, "C docks the own catch")

		-- a player who joins and leaves at once holds no lot afterwards
		local e = w.join(45)
		t.equal(e:GetAttribute("Lot"), 2, "E got lot 2")
		w.leave(e)
		sameLots(t, w, { 42, nil, 43 }, "after E left")
		t.equal(w.pierOwners[2], nil, "vacant")
		w.close()
	end

	----------------------------------------------------------------------------------------
	cases["94 phase 18 / lots: a fifth joiner is kicked with \"This server is full, please rejoin.\": no lot, no profile, no session, no Snapshot, no world call; nobody else is disturbed; when somebody leaves the next joiner gets that lot"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local ps = {}
		for n = 1, 4 do
			ps[n] = ready(w, 40 + n)
		end
		local marks = {}
		for n = 1, 4 do
			marks[n] = mark(w.LiftService.getProfile(ps[n]))
		end
		local from, sentFrom = #w.pierCalls, #w.sent
		local fifth = w.join(45)
		t.equal(fifth.kicked, FULL, "the fifth joiner is kicked with the message")
		t.equal(fifth:GetAttribute("Lot"), nil, "no lot")
		t.equal(fifth.RespawnLocation, nil, "no spawn")
		t.equal(w.LiftService.getProfile(fifth), nil, "no session")
		t.equal(w.LiftService.lotOf(fifth), nil, "no lot on the server either")
		t.equal(w.backend.docs.u_45, nil, "no profile was loaded, created or locked")
		t.equal(w.Store.get(45), nil, "nothing in the Store")
		t.equal(#w.pierCalls, from, "no world call")
		for i = sentFrom + 1, #w.sent do
			t.check(w.sent[i].player ~= fifth, "nothing was sent to the fifth joiner")
		end
		sameLots(t, w, { 41, 42, 43, 44 }, "after the kick")
		for n = 1, 4 do
			t.equal(mark(w.LiftService.getProfile(ps[n])), marks[n], "player " .. n .. " is untouched")
			t.equal(ps[n]:GetAttribute("Lot"), n, "and keeps lot " .. n)
			t.equal(w.pierOwners[n], 40 + n, "and the pier")
		end
		-- the kicked player's remotes do nothing
		w.fire("Begin", fifth, 1)
		w.fire("Sync", fifth)
		t.equal(w.count("Snapshot", fifth), 0, "no Snapshot for a player without a session")
		t.equal(w.market(fifth, "read"), nil, "no bait shop")
		-- a sixth one too
		t.equal(w.join(46).kicked, FULL, "and the sixth")
		sameLots(t, w, { 41, 42, 43, 44 }, "after two kicks")
		-- somebody leaves: the next joiner gets in, on that lot
		w.leave(ps[3])
		local late = w.join(47)
		t.equal(late.kicked, nil, "the next joiner is not kicked")
		t.equal(late:GetAttribute("Lot"), 3, "and gets the freed lot 3")
		t.equal(w.last("Snapshot", late).lot, 3, "snapshot.lot")
		sameLots(t, w, { 41, 42, 47, 44 }, "after the late joiner")
		w.close()
	end

	----------------------------------------------------------------------------------------
	cases["95 phase 18 / lots: StudioLot (the attribute on the Ocean folder) is the lot of the first player in Studio; it is ignored on a live server, when it is not a lot and with a pier builder from before phase 18"] = function(t)
		-- Studio: StudioLot = 3
		local w = open(t, { pier = true, studioLot = 3 })
		local first = w.join(41)
		t.equal(first:GetAttribute("Lot"), 3, "Studio: the first player gets StudioLot")
		t.equal(w.last("Snapshot", first).lot, 3, "snapshot.lot")
		t.equal(first.RespawnLocation, w.piers[3].Spawn, "the spawn of Pier3")
		t.equal(w.pierOwners[3], 41, "setOwner(3, ...)")
		t.equal(first.root.Position, w.spot("station", 3), "(the stand-in stands on lot 3)")
		local result = w.lift(first, 1, 0.5)
		t.check(result ~= nil, "a lift at lot 3's station")
		w.decide(first, "Dock", 1)
		onlyLot(t, w, 0, 3, "everything was drawn on lot 3")
		w.move(first, "station", 1)
		w.clear()
		w.fire("Begin", first, 2)
		t.equal(w.denied(first), "TooFar", "lot 1's station is not this player's")
		-- the others get the lowest free lots as always
		t.equal(w.join(42):GetAttribute("Lot"), 1, "the second player: lot 1")
		t.equal(w.join(43):GetAttribute("Lot"), 2, "the third: lot 2")
		t.equal(w.join(44):GetAttribute("Lot"), 4, "the fourth: lot 4")
		t.equal(w.join(45).kicked, FULL, "a fifth is kicked")
		w.close()
		-- Studio: every lot
		for k = 1, 4 do
			local wk = open(t, { pier = true, studioLot = k })
			t.equal(wk.join(41):GetAttribute("Lot"), k, "StudioLot = " .. k)
			wk.close()
		end
		-- a live server ignores it
		local live = open(t, { pier = true, studioLot = 3, isStudio = false })
		t.equal(live.join(41):GetAttribute("Lot"), 1, "a live server ignores StudioLot")
		t.equal(live.join(42):GetAttribute("Lot"), 2, "and goes on with lot 2")
		live.close()
		-- not a lot: ignored
		for _, bad in ipairs({ 0, 5, 2.5, -1, "3", true }) do
			local wb = open(t, { pier = true, studioLot = bad })
			t.equal(wb.join(41):GetAttribute("Lot"), 1, "StudioLot = " .. tostring(bad) .. " is ignored")
			wb.close()
		end
		-- a pier builder from before phase 18 has one plot: StudioLot is ignored
		local old = open(t, { pier = "old", studioLot = 3 })
		t.equal(old.join(41):GetAttribute("Lot"), 1, "the one-plot builder: lot 1")
		old.close()
		-- without any pier builder (the lots are only numbers then) it is honoured
		local bare = open(t, { studioLot = 2 })
		local p = bare.join(41)
		t.equal(p:GetAttribute("Lot"), 2, "no builder: StudioLot is the lot")
		t.equal(p.RespawnLocation, nil, "no pier, no spawn")
		t.check(bare.lift(p, 1, 0.5) ~= nil, "the position rule is lot 2's")
		bare.close()
	end

	----------------------------------------------------------------------------------------
	cases["96 phase 18 / lots: Robux stays per player with three players in the server: a slam receipt, a cash pack, a pass and Royal Feast (pass id 2121419702) are credited to the buyer only, saved in the buyer's document only; a 100x slam spends the buyer's charge"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local packs = w.Config.tuning.monetization.packs
		local passes = w.Config.tuning.monetization.passes
		local a, b, c = ready(w, 41), ready(w, 42), ready(w, 43)
		local pa, pb, pc = w.LiftService.getProfile(a), w.LiftService.getProfile(b), w.LiftService.getProfile(c)
		for _, p in ipairs({ a, b, c }) do
			emptyTank(w, p)
		end
		local process = w.LiftService.processReceipt
		-- a paid-random product for B
		local ma, mc = mark(pa), mark(pc)
		w.clear()
		t.equal(process({ PlayerId = 42, ProductId = w.Products.slam_3.id, PurchaseId = "lot-1" }), GRANTED, "slam x3 for B")
		t.check(pb.LuckyShop.charges == 3 and pa.LuckyShop.charges == 0 and pc.LuckyShop.charges == 0, "the charges are B's")
		t.check(mark(pa) == ma and mark(pc) == mc, "A and C are untouched")
		t.check(w.count("Notice", b, "Granted") == 1 and w.count("Notice", a, "Granted") == 0 and w.count("Notice", c, "Granted") == 0, "only B is told")
		t.check(w.backend.docs.u_42.data.LuckyShop.receipts["lot-1"] ~= nil, "saved in B's document")
		for _, id in ipairs({ 41, 43 }) do
			local doc = w.backend.docs["u_" .. id]
			local lucky = doc and type(doc.data) == "table" and doc.data.LuckyShop or nil -- (a new profile's document holds only its lock until the first save)
			t.check(type(lucky) ~= "table" or type(lucky.receipts) ~= "table" or lucky.receipts["lot-1"] == nil, "and not in the document of player " .. id)
		end
		-- a cash pack for C
		local mb
		ma, mb = mark(pa), mark(pb)
		local before = pc.coins
		t.equal(process({ PlayerId = 43, ProductId = packs.pack1.id, PurchaseId = "lot-2" }), GRANTED, "pack1 for C")
		t.equal(pc.coins, w.Cash.BigCash.add(before, "5000"), "the cash is C's")
		t.check(mark(pa) == ma and mark(pb) == mb, "A and B are untouched")
		t.check(pc.cashReceipts["lot-2"] ~= nil and (pa.cashReceipts or {})["lot-2"] == nil and (pb.cashReceipts or {})["lot-2"] == nil, "the receipt is C's")
		t.equal(w.backend.docs.u_43.data.cashReceipts["lot-2"].coins, "5000", "saved in C's document")
		-- the same purchase id again, and for somebody who is not here
		t.equal(process({ PlayerId = 43, ProductId = packs.pack1.id, PurchaseId = "lot-2" }), GRANTED, "the repeat is acknowledged")
		t.equal(pc.coins, w.Cash.BigCash.add(before, "5000"), "and not granted twice")
		-- a pass bought by A (the server's purchase-finished event)
		local from = #w.pierCalls
		w.market.PromptGamePassPurchaseFinished:Fire(a, passes.strong.id, true)
		t.check(w.snap(a).passes.strong == true and w.snap(b).passes.strong ~= true and w.snap(c).passes.strong ~= true, "the pass is A's")
		onlyLot(t, w, from, 1, "the pass redraws A's lot only")
		-- Royal Feast: Roblox is asked about THE pass id, per user
		local asked = {}
		function w.market:UserOwnsGamePassAsync(userId, passId)
			table.insert(asked, passId)
			return userId == 42 and passId == FEAST_PASS
		end
		for _, p in ipairs({ a, b, c }) do
			w.fire("Preview", p, "feastOwned", nil) -- asks Roblox again
		end
		t.check(w.LiftService.getSession(b).feastOwned == true and w.LiftService.getSession(a).feastOwned == false and w.LiftService.getSession(c).feastOwned == false, "Royal Feast is B's")
		t.check(table.find(asked, FEAST_PASS) ~= nil, "Roblox was asked about pass " .. FEAST_PASS)
		local shopB, shopA = w.market(b, "read"), w.market(a, "read")
		t.check(shopB.hasFeast == true and shopB.feastConfigured == true, "B's shop: owned")
		t.check(shopA.hasFeast == false and shopA.feastConfigured == true and shopA.canPromptFeast == true and shopA.passId == FEAST_PASS, "A's shop: on sale, pass id " .. FEAST_PASS)
		-- a 100x slam: B's charge
		ma, mc = mark(pa), mark(pc)
		from = #w.pierCalls
		w.fire("Begin", b, 2, { boosted = true })
		w.fire("Release", b, 2, 100, false)
		local slam = w.last("Result", b)
		t.check(slam ~= nil and slam.boosted == true and slam.chargesAfter == 2, "B's 100x slam")
		t.check(pb.LuckyShop.charges == 2 and mark(pa) == ma and mark(pc) == mc, "one of B's charges; A and C untouched")
		onlyLot(t, w, from, 2, "its world calls are on lot 2")
		-- A has no charge: A cannot slam with B's
		w.clear()
		w.fire("Begin", a, 2, { boosted = true })
		t.equal(w.denied(a), "NoCharges", "A has no charges")
		t.equal(pb.LuckyShop.charges, 2, "B's are untouched")
		w.close()
	end

	----------------------------------------------------------------------------------------
	cases["97 phase 18 / lots: a rebuilt pier is redrawn for its holder only and the spawn follows; Studio previews are the caller's (reset, carryTimeout, forced species); a shutdown with three sessions settles and saves everybody"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local a, b, c = ready(w, 41), ready(w, 42), ready(w, 43)
		local pa, pb, pc = w.LiftService.getProfile(a), w.LiftService.getProfile(b), w.LiftService.getProfile(c)
		w.LiftService.watchPiers()
		-- PierBuilder.build() ran again for lot 2: its holder's claim and things come back, on lot 2 only
		local from = #w.pierCalls
		local oldSpawn = w.piers[2].Spawn
		local pier = w.rebuildPier(2)
		t.check(pier.Spawn ~= oldSpawn and b.RespawnLocation == pier.Spawn, "B's RespawnLocation follows the new Spawn")
		t.check(a.RespawnLocation == w.piers[1].Spawn and c.RespawnLocation == w.piers[3].Spawn, "A's and C's did not move")
		local redraw = w.lotCalls(2, nil, from)
		t.check(#redraw > 10 and redraw[1].method == "setOwner" and redraw[1].args[1] == 42, "lot 2: setOwner(2, B) and B's profile again")
		onlyLot(t, w, from, 2, "the rebuild of lot 2 draws on lot 2 only")
		-- a rebuilt vacant lot shows the stand-in again
		from = #w.pierCalls
		w.rebuildPier(4)
		local vacant = w.lotCalls(4, nil, from)
		t.check(#vacant == 1 and vacant[1].method == "setOwner" and vacant[1].args[1] == nil and #w.pierCalls == from + 1, "a rebuilt vacant lot: setOwner(4, nil), nothing else")
		-- nothing changed: the watch draws nothing
		from = #w.pierCalls
		w.LiftService.watchPiers()
		t.equal(#w.pierCalls, from, "the pier watch draws nothing when no pier changed")

		-- Studio preview "carryTimeout" is the caller's own
		w.fire("Preview", a, "carryTimeout", 5)
		w.species = { 2 }
		local ra = w.lift(a, 2, 0.5)
		w.species = { 3 }
		local rb = w.lift(b, 2, 0.5)
		w.wait(30)
		w.fire("Decision", b, rb.catchId, "Carry")
		w.fire("Decision", a, ra.catchId, "Carry")
		t.equal(w.notice(a, "Carrying").seconds, 5, "A's carry deadline: A's preview")
		t.equal(w.notice(b, "Carrying").seconds, w.Config.tuning.timing.carryTimeout, "B's carry deadline: the configured one")
		w.fire("Decision", a, ra.catchId, "Dock", 2)
		w.fire("Decision", b, rb.catchId, "Dock", 2)
		t.check(pa.slots[2].speciesId == ra.speciesId and pb.slots[2].speciesId == rb.speciesId, "each carried catch is in its own tank")
		-- "species" forces the CALLER's next catch
		local forced = w.Config.creatures[w.Config.tuning.zones[1].id][6].id
		w.fire("Preview", a, "species", forced)
		w.species = { 1 }
		local nb = w.lift(b, 3, 0.5)
		w.decide(b, "Release")
		t.check(nb.speciesId ~= forced, "B's catch is not what A's preview forced")
		local na = w.lift(a, 3, 0.5)
		w.decide(a, "Release")
		t.equal(na.speciesId, forced, "A's is")
		-- "reset" resets the caller, and redraws the caller's lot
		local mb, mc = mark(pb), mark(pc)
		from = #w.pierCalls
		w.fire("Preview", a, "reset")
		t.check(pa.catches == 0 and pa.slots[1] == false and pa.slots[2] == false, "A was reset")
		t.check(mark(pb) == mb and mark(pc) == mc, "B and C were not")
		t.equal(a:GetAttribute("Lot"), 1, "A keeps the lot")
		t.check(onlyLot(t, w, from, 1, "the reset redraws lot 1 only") > 10, "... the whole plot")

		-- shutdown with three sessions: two hold a pending catch
		w.species = { 4 }
		local lb = w.lift(b, 4, 0.5)
		w.species = { 5 }
		local lc = w.lift(c, 2, 0.5)
		t.check(pb.pendingCatch ~= nil and pc.pendingCatch ~= nil, "B and C hold a pending catch")
		t.equal(w.LiftService.shutdown(2), true, "shutdown")
		for _, id in ipairs({ 41, 42, 43 }) do
			local doc = w.backend.docs["u_" .. id]
			t.check(doc ~= nil and doc.lock == nil, "the lock of player " .. id .. " was given back")
			t.equal(doc.data.pendingCatch, nil, "nothing pending in the document of player " .. id)
		end
		t.equal(w.backend.docs.u_42.data.slots[3].speciesId, lb.speciesId, "B's catch was settled into B's tank")
		t.equal(w.backend.docs.u_43.data.slots[2].speciesId, lc.speciesId, "C's into C's")
		t.equal(w.backend.docs.u_41.data.catches, 0, "A's reset profile was saved as it is")
		w.close()
	end

	----------------------------------------------------------------------------------------
	cases["98 phase 18 / lots: with a pier builder from before phase 18 (no forLot, no setOwner) the server still runs: lot 1 is drawn through the module-level functions, no other lot is drawn, setOwner is skipped, and the plot is emptied the old way when lot 1's player leaves"] = function(t)
		local w = open(t, { pier = "old" })
		local a = ready(w, 41)
		t.equal(a:GetAttribute("Lot"), 1, "lot 1")
		t.equal(w.last("Snapshot", a).lot, 1, "snapshot.lot")
		local methods = {}
		for _, call in ipairs(w.pierCalls) do
			methods[call.method] = (methods[call.method] or 0) + 1
			t.equal(call.lot, nil, "the old recorder has no lot: a module-level call")
		end
		t.check(methods.setOwner == nil and methods.forLot == nil, "setOwner and forLot were never asked of the old builder")
		t.check((methods.setExhibit or 0) >= 8 and (methods.setRigTier or 0) >= 1 and (methods.setBait or 0) >= 1 and (methods.setSign or 0) >= 1, "lot 1 was drawn through the module-level functions")
		-- a second player gets lot 2: nothing of it is drawn (the old builder has one plot), the game goes on
		local from = #w.pierCalls
		local b = ready(w, 42)
		t.equal(b:GetAttribute("Lot"), 2, "the second player holds lot 2")
		w.move(b, "training")
		w.reps(b, 5)
		t.equal(w.LiftService.getProfile(b).strength, 2, "and plays (training at lot 2's rig)")
		t.equal(#w.pierCalls, from, "no world call for lot 2 on the one-plot builder")
		-- A's lift still draws on the one plot
		w.species = { 2 }
		local result = w.lift(a, 2, 0.5)
		w.decide(a, "Dock", 2)
		local last = w.pierCalls[#w.pierCalls]
		t.check(#w.pierCalls > from and result ~= nil, "A's dock was drawn")
		local seen = false
		for i = from + 1, #w.pierCalls do
			if w.pierCalls[i].method == "setExhibit" and w.pierCalls[i].args[1] == 2 and w.pierCalls[i].args[2] == result.speciesId then
				seen = true
			end
		end
		t.check(seen and last ~= nil, "setExhibit(2, A's catch) on the old builder")
		-- A leaves: the plot is emptied as before phase 18 (a new profile is shown), B is not drawn in A's place
		from = #w.pierCalls
		w.leave(a)
		local cleared = 0
		for i = from + 1, #w.pierCalls do
			local call = w.pierCalls[i]
			t.check(call.method ~= "setOwner", "no setOwner")
			if call.method == "setExhibit" then
				t.equal(call.args[2], nil, "every exhibit is cleared")
				cleared += 1
			end
		end
		t.check(cleared >= 8, "the plot was emptied (" .. cleared .. " exhibits)")
		w.close()
	end
end
