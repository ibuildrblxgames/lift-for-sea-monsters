--!nonstrict
-- Lots18Verify.Server: CONTRACT18 point 5 through the sandboxed server and its stand-in remotes,
-- with this checker's own players and recording PierBuilder (Kit). Groups:
--   J  join / lot assignment / leave / lowest free lot / fifth joiner / StudioLot / rejoin
--   I  isolation of money, tanks, bait, Strength and pending catches between 2, 3 and 4 players
--   P  position rules per lot
--   R  receipts and passes: credited to the buyer only
return function(ctx)
	local T, K = ctx.T, ctx.K
	local OFF = K.OFFSETS

	local function zone1(w)
		local zone = w.Config.tuning.zones[1]
		return w.Config.creatures[zone.id]
	end

	local function ids(list)
		local out = {}
		for i, p in ipairs(list) do
			out[i] = tostring(p.attributes.Lot)
		end
		return table.concat(out, ",")
	end

	-- one join, checked against point 5. Returns the player.
	local function checkedJoin(w, userId, wantLot, label, displayName)
		local before = K.others(w, nil)
		local sent, calls = #w.sent, #w.calls
		local p, k = K.join(w, userId, displayName)
		label = label .. " (user " .. userId .. ")"
		T.ok(not p.kicked, label .. ": is not kicked", table.concat(p.kicks, " | "))
		T.eq(k, wantLot, label .. ": player attribute Lot")
		local snap, snapAt = K.firstSnapshot(w, p, sent)
		if T.ok(type(snap) == "table", label .. ": gets a Snapshot") then
			T.eq(snap.lot, wantLot, label .. ": snapshot.lot")
		end
		-- the attribute comes before the first Snapshot, and before anything that yields (a yield
		-- lets Roblox spawn the character first) unless the server spawns the character itself
		local entry = nil
		for _, e in ipairs(p.log) do
			if e.kind == "attr" and e.key == "Lot" and e.value ~= nil then
				entry = e
				break
			end
		end
		if T.ok(entry ~= nil, label .. ": the server sets the attribute Lot on the player") then
			T.eq(entry.snapshots, 0, label .. ": Lot is set before the first Snapshot (Snapshots sent before it)")
			if w.reads and (w.reads[userId] or 0) == p.readsAtJoin then
				if not T.readsNoted then
					T.readsNoted = true
					T.note("J2: 'Lot before the profile load' could not be judged: this checker saw no data store call for the joining player (the Store does not go through backend.GetAsync / UpdateAsync as wrapped here)")
				end
			elseif w.reads then
				local loadedAfter = false
				for _, e in ipairs(p.log) do
					if e.kind == "load" and e.lot ~= nil then
						loadedAfter = true
					end
				end
				T.ok(entry.reads == p.readsAtJoin or loadedAfter, label .. ": Lot is set before the character can spawn: before the profile load (the first thing that yields), or the server spawns the character itself afterwards",
					"the attribute was set after " .. tostring(entry.reads - p.readsAtJoin) .. " data store call(s) for this player and the server never called LoadCharacter: on a real server the character spawns while the load yields, at any of the four SpawnLocations")
			end
		end
		-- the world: setOwner(k, userId, displayName) first, everything on lot k
		local owner, firstOther, total = nil, nil, 0
		for i = calls + 1, #w.calls do
			local call = w.calls[i]
			total += 1
			if call.method == "setOwner" then
				if owner == nil then
					owner = { call = call, at = i }
				else
					T.fail(label .. ": setOwner is called once", "a second call: " .. K.callText(call))
				end
			elseif firstOther == nil and call.lot == wantLot then
				firstOther = i
			end
		end
		if T.ok(owner ~= nil, label .. ": PierBuilder.setOwner is called", total .. " world calls, none is setOwner") then
			T.eq(owner.call.lot, wantLot, label .. ": setOwner's lot")
			T.eq(owner.call.args[1], userId, label .. ": setOwner's user id")
			T.eq(owner.call.args[2], p.DisplayName, label .. ": setOwner's display name")
			T.ok(firstOther == nil or owner.at < firstOther, label .. ": setOwner comes before the player's things are drawn", "call " .. tostring(firstOther) .. " on the lot precedes setOwner (call " .. owner.at .. ")")
		end
		local n, bad = K.offLot(w, calls, wantLot)
		T.ok(#bad == 0, label .. ": every world call of the join is on lot " .. tostring(wantLot) .. " (" .. n .. " calls)", table.concat(bad, "; "))
		local after = K.others(w, p)
		for other, text in pairs(before) do
			T.ok(after[other] == text, label .. ": P" .. other.UserId .. " is untouched by the join", K.diff(text, after[other] or "nil"))
		end
		local stray = 0
		for i = sent + 1, #w.sent do
			if w.sent[i].player ~= p then
				stray += 1
			end
		end
		T.eq(stray, 0, label .. ": messages to other players during the join")
		return p
	end

	local function checkedLeave(w, p, label)
		local k = p.attributes.Lot
		local before = K.others(w, p)
		local lots = {}
		for _, other in ipairs(w.people) do
			lots[other] = other.attributes.Lot
		end
		local sent, calls = #w.sent, #w.calls
		K.leave(w, p)
		label = label .. " (user " .. p.UserId .. ", lot " .. tostring(k) .. ")"
		local list = K.callsSince(w, calls)
		local last = list[#list]
		local owners = 0
		for _, call in ipairs(list) do
			if call.method == "setOwner" then
				owners += 1
			end
		end
		T.eq(owners, 1, label .. ": setOwner calls on leave")
		if T.ok(last ~= nil and last.method == "setOwner", label .. ": the last world call of the leave is setOwner", last and K.callText(last) or "no world call at all") then
			T.eq(last.lot, k, label .. ": setOwner's lot")
			T.ok(last.args[1] == nil, label .. ": setOwner(k, nil): no user id", tostring(last.args[1]))
		end
		local n, bad = K.offLot(w, calls, k)
		T.ok(#bad == 0, label .. ": every world call of the leave is on lot " .. tostring(k) .. " (" .. n .. " calls)", table.concat(bad, "; "))
		local after = K.others(w, nil)
		for other, text in pairs(before) do
			T.ok(after[other] == text, label .. ": P" .. other.UserId .. " is untouched by the leave", K.diff(text, after[other] or "nil"))
			T.eq(other.attributes.Lot, lots[other], label .. ": P" .. other.UserId .. " keeps its lot")
		end
		local stray = 0
		for i = sent + 1, #w.sent do
			if w.sent[i].player ~= p then
				stray += 1
			end
		end
		T.eq(stray, 0, label .. ": messages to other players during the leave")
	end

	local function canLift(w, p, label)
		local k = p.attributes.Lot
		K.stand(w, p, k, "station")
		local r, why = K.lift(w, p)
		if T.ok(r ~= nil, label .. ": P" .. p.UserId .. " lifts at the station of its lot " .. tostring(k), tostring(why)) then
			K.decide(w, p, r, "Release")
		end
		return r
	end

	------------------------------------------------------------------------------------------
	T.case("J1 the numbers of the model: Config.layout.lotOffsets = { 0, 44, -44, 88 }, Lots (count, offsets, valid, point, cframe, toLot1, at), RoyalFeast.passId = 2121419702", function()
		local get = K.modules(ctx)
		local Config, Lots, Feast = get("Config"), get("Lots"), get("RoyalFeast")
		local offsets = Config.layout.lotOffsets
		if T.ok(type(offsets) == "table", "Config.layout.lotOffsets is a table") then
			T.eq(#offsets, 4, "four offsets")
			for k = 1, 4 do
				T.eq(offsets[k], OFF[k], "Config.layout.lotOffsets[" .. k .. "]")
			end
		end
		T.eq(Feast and Feast.passId, K.FEAST_PASS, "RoyalFeast.passId (point 7)")
		if T.ok(type(Lots) == "table", "the shared helper Lots loads beside the server's Config") then
			T.eq(Lots.count, 4, "Lots.count")
			for k = 1, 4 do
				T.eq(Lots.offsets[k], OFF[k], "Lots.offsets[" .. k .. "]")
				T.eq(Lots.valid(k), true, "Lots.valid(" .. k .. ")")
				local v = Vector3.new(3, 0.5, -11)
				T.ok(Lots.point(k, v) == Vector3.new(3 + OFF[k], 0.5, -11), "Lots.point(" .. k .. ", v) = v + (offset, 0, 0)", tostring(Lots.point(k, v)))
				T.ok(Lots.toLot1(k, Lots.point(k, v)) == v, "Lots.toLot1 undoes Lots.point on lot " .. k)
				local cf = CFrame.new(1, 2, 3) * CFrame.Angles(0, 1, 0)
				local moved = Lots.cframe(k, cf)
				T.ok(moved.Position == Vector3.new(1 + OFF[k], 2, 3) and (moved.Rotation == cf.Rotation), "Lots.cframe(" .. k .. ", cf) moves and keeps the rotation")
				T.eq(Lots.at(Vector3.new(OFF[k], 0, 0)), k, "Lots.at(centre of lot " .. k .. ")")
				T.eq(Lots.at(Vector3.new(OFF[k] + 21.9, 5, 30)), k, "Lots.at(21.9 studs right of the centre of lot " .. k .. ")")
				T.eq(Lots.at(Vector3.new(OFF[k] - 21.9, 5, -11)), k, "Lots.at(21.9 studs left of the centre of lot " .. k .. ")")
			end
			for _, bad in ipairs({ 0, 5, 1.5, -1 }) do
				T.eq(Lots.valid(bad), false, "Lots.valid(" .. bad .. ")")
			end
			T.eq(Lots.valid("1"), false, 'Lots.valid("1")')
			T.eq(Lots.valid(nil), false, "Lots.valid(nil)")
			T.eq(Lots.at(Vector3.new(200, 0, 0)), nil, "Lots.at(far right of lot 4)")
			T.eq(Lots.at(Vector3.new(-80, 0, 0)), nil, "Lots.at(far left of lot 3)")
			T.ok(Lots.offset(7) == Vector3.zero, "Lots.offset(not a lot) is zero")
		end
	end)

	T.case("J0 the server starts with nobody there: no lot is given to anybody and nothing is drawn on a lot nobody owns (only setOwner(k, nil) may be called)", function()
		local w = K.open(ctx)
		local owners = {}
		for _, call in ipairs(w.calls) do
			if call.method == "setOwner" and call.args[1] ~= nil then
				owners[#owners + 1] = K.callText(call)
			end
		end
		T.ok(#owners == 0, "no setOwner with a user id at start", table.concat(owners, "; "))
		K.checkWorld(w, T, "server start")
		T.note("J0: world calls of an empty server at start: " .. #w.calls)
	end)

	for n = 2, 4 do
		T.case("J2." .. n .. " " .. n .. " players join: lots 1.." .. n .. " in join order; attribute Lot before the first Snapshot and before the profile load; snapshot.lot; setOwner(k, userId, displayName) first, then only lot k is drawn; nobody else is touched", function()
			local w = K.open(ctx, { store = "memory" })
			K.watchStore(w)
			local list = {}
			for i = 1, n do
				list[i] = checkedJoin(w, 500 + i, i, "joiner " .. i .. " of " .. n)
			end
			T.eq(ids(list), table.concat({ "1", "2", "3", "4" }, ",", 1, n), "the lots after all joins")
			for i, p in ipairs(list) do
				local profile = w.LiftService.getProfile(p)
				T.ok(profile ~= nil, "joiner " .. i .. " has a session")
			end
			K.checkWorld(w, T, n .. " players joined")
			-- a Sync later still says the same lot
			for i, p in ipairs(list) do
				T.eq(w.snap(p).lot, i, "a later Snapshot of joiner " .. i .. ": lot")
				T.eq(p.attributes.Lot, i, "the attribute of joiner " .. i .. " later")
			end
		end)
	end

	T.case("J3 leave: setOwner(k, nil) on the leaver's lot and nothing else (no hand-over, no redraw of anybody's lot, nothing drawn on the vacant lot afterwards); the others keep lot, profile and their own station", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 4)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		K.checkWorld(w, T, "four players, one Koi each")
		checkedLeave(w, list[2], "the player of lot 2 leaves")
		K.checkWorld(w, T, "after lot 2 left")
		checkedLeave(w, list[1], "the player of lot 1 (the old 'owner') leaves")
		K.checkWorld(w, T, "after lots 2 and 1 left")
		for _, p in ipairs({ list[3], list[4] }) do
			K.act(w, T, p, "after two left, P" .. p.UserId .. " lifts", function()
				canLift(w, p, "after two left")
			end)
		end
		checkedLeave(w, list[4], "the player of lot 4 leaves")
		checkedLeave(w, list[3], "the last player (lot 3) leaves")
		K.checkWorld(w, T, "everybody left")
	end)

	T.case("J4 the lowest free lot: 4 join; lots 2 and 3 leave; the next joiners get 2 then 3; lot 1 leaves, the next gets 1; lot 4 leaves, the next gets 4", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 4)
		T.eq(ids(list), "1,2,3,4", "the first four")
		checkedLeave(w, list[3], "lot 3 leaves")
		checkedLeave(w, list[2], "lot 2 leaves")
		local a = checkedJoin(w, 511, 2, "the next joiner (lots 2 and 3 free)")
		local b = checkedJoin(w, 512, 3, "the next joiner (lot 3 free)")
		checkedLeave(w, list[1], "lot 1 leaves")
		local c = checkedJoin(w, 513, 1, "the next joiner (lot 1 free)")
		checkedLeave(w, list[4], "lot 4 leaves")
		local d = checkedJoin(w, 514, 4, "the next joiner (lot 4 free)")
		checkedLeave(w, a, "lot 2 leaves again")
		checkedLeave(w, d, "lot 4 leaves again")
		local e = checkedJoin(w, 515, 2, "the next joiner (lots 2 and 4 free)")
		K.checkWorld(w, T, "after the shuffle")
		for _, p in ipairs({ b, c, e }) do
			canLift(w, p, "after the shuffle")
		end
	end)

	T.case("J5 a fifth joiner is kicked with \"" .. K.FULL .. "\": no lot, no Snapshot, no world call, nobody else touched; the four go on playing; after a leave the same user gets the freed lot; the kicked user's save is not left locked", function()
		local w = K.open(ctx, { store = "memory", jobId = "job-A" })
		K.watchStore(w)
		local list = K.crowd(w, 4)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		local before = K.others(w, nil)
		local sent, calls = #w.sent, #w.calls
		local fifth = K.join(w, 505)
		T.eq(#fifth.kicks, 1, "the fifth joiner is kicked (Kick calls)")
		T.eq(fifth.kicks[1], K.FULL, "the kick message")
		T.eq(fifth.attributes.Lot, nil, "the fifth joiner has no attribute Lot")
		T.eq(w.count("Snapshot", fifth), 0, "Snapshots sent to the fifth joiner")
		T.eq(w.LiftService.getProfile(fifth), nil, "the fifth joiner has no session")
		T.eq(#w.calls - calls, 0, "world calls caused by the fifth joiner (join and removal)")
		local after = K.others(w, nil)
		for other, text in pairs(before) do
			T.ok(after[other] == text, "P" .. other.UserId .. " is untouched by the fifth joiner", K.diff(text, after[other] or "nil"))
		end
		local stray = 0
		for i = sent + 1, #w.sent do
			if w.sent[i].player ~= fifth then
				stray += 1
			end
		end
		T.eq(stray, 0, "messages to the four players because of the fifth")
		T.eq(ids(list), "1,2,3,4", "the four keep their lots")
		for _, p in ipairs(list) do
			canLift(w, p, "after the kick")
		end
		K.checkWorld(w, T, "after the kick")
		-- the kicked user's save: another server (job-B, the same data store) can load it at once
		do
			local w2 = K.open(ctx, { store = "memory", backend = w.backend, jobId = "job-B" })
			local again = K.join(w2, 505)
			local snap = K.firstSnapshot(w2, again, 0)
			local control = K.join(w2, 501) -- user 501 is still playing on job-A: its save IS locked
			local controlSnap = K.firstSnapshot(w2, control, 0)
			local sensitive = controlSnap ~= nil and controlSnap.saveMode ~= "datastore"
			if sensitive then
				T.ok(snap ~= nil and snap.saveMode == "datastore", "the kicked user can load its save on another server at once (snapshot.saveMode = datastore)", snap and ("saveMode = " .. tostring(snap.saveMode) .. ": the first server still holds the session lock of a player it kicked") or "no Snapshot")
			else
				T.note("J5: the session-lock check is not conclusive in this harness (a user still playing on job-A loads as " .. tostring(controlSnap and controlSnap.saveMode) .. " on job-B)")
			end
			w2.close()
		end
		checkedLeave(w, list[3], "lot 3 leaves")
		local back = checkedJoin(w, 505, 3, "the kicked user joins again (lot 3 free)")
		canLift(w, back, "the user that was kicked before")
		-- a sixth while full again
		local sixth = K.join(w, 506)
		T.eq(sixth.kicks[1], K.FULL, "full again: the next joiner is kicked with the same message")
	end)

	T.case("J6 StudioLot (attribute on the Ocean folder): 2, 3 or 4 = the lot of the FIRST player in Studio, the next joiners get the lowest free lots; ignored outside Studio; other values are ignored; the lift rule follows", function()
		local real = game:GetService("ReplicatedStorage").Ocean:GetAttribute("StudioLot")
		if real ~= nil then
			T.note("J6: the REAL ReplicatedStorage.Ocean carries StudioLot = " .. tostring(real) .. " right now (the lead's play-test switch)")
		end
		local expect = { [2] = "2,1,3,4", [3] = "3,1,2,4", [4] = "4,1,2,3" }
		for value = 2, 4 do
			local w = K.open(ctx, { studioLot = value, isStudio = true })
			local list = K.crowd(w, 4)
			T.eq(ids(list), expect[value], "Studio, StudioLot = " .. value .. ": the lots of four joiners")
			local first = list[1]
			if first.attributes.Lot == value then
				local snap = w.snap(first)
				T.eq(snap.lot, value, "StudioLot = " .. value .. ": snapshot.lot of the first player")
				local state = K.lotState(w, value)
				T.eq(state.owner, first.UserId, "StudioLot = " .. value .. ": setOwner(" .. value .. ", first player)")
				K.stand(w, first, 1, "station")
				local r, why = K.lift(w, first)
				T.ok(r == nil and why == "TooFar", "StudioLot = " .. value .. ": the first player cannot lift at lot 1's station", r and "a Result" or tostring(why))
				canLift(w, first, "StudioLot = " .. value)
			end
			w.close()
		end
		do
			local w = K.open(ctx, { studioLot = 3, isStudio = false })
			local list = K.crowd(w, 4)
			T.eq(ids(list), "1,2,3,4", "NOT Studio, StudioLot = 3: the lots of four joiners (the attribute is ignored)")
			w.close()
		end
		for _, value in ipairs({ 1, 5, 0, 2.5, -3 }) do
			local w = K.open(ctx, { studioLot = value, isStudio = true })
			local list = K.crowd(w, 2)
			T.eq(ids(list), "1,2", "Studio, StudioLot = " .. tostring(value) .. " (not 2, 3 or 4): the lots of two joiners")
			w.close()
		end
	end)

	T.case("J7 rejoin on another lot (saved profile): B (lot 2) catches, buys a bar and a bait, trains, leaves; D takes lot 2 and sees nothing of B; B comes back on lot 4 with its own tank, bar, bait, Strength and cash, drawn on lot 4 only", function()
		local w = K.open(ctx, { store = "memory" })
		local A = checkedJoin(w, 501, 1, "A")
		local B = checkedJoin(w, 502, 2, "B")
		K.first(w, A)
		K.first(w, B)
		local r = K.lift(w, B, { species = 3, rarity = 2 })
		assert(r, "B's second lift gave no Result")
		K.decide(w, B, r, "Dock", 2)
		K.stand(w, B, 2, "training")
		w.reps(B, 10)
		K.stand(w, B, 2, "station")
		w.fire("Preview", B, "station", 3)
		w.fire("Preview", B, "landed", 60)
		w.fire("Preview", B, "coins", "5000")
		local state = K.market(w, B, "buy", "reef_shrimp", "1600")
		T.ok(type(state) == "table" and state.equipped == "reef_shrimp", "B buys Reef Shrimp", state and tostring(state.equipped) or "nil")
		local C = checkedJoin(w, 503, 3, "C")
		w.wait(1.1)
		local had = w.snap(B)
		K.checkWorld(w, T, "before B leaves")
		checkedLeave(w, B, "B leaves")
		local D = checkedJoin(w, 504, 2, "D (lot 2 is the lowest free lot)")
		K.checkWorld(w, T, "D on B's old lot")
		local calls = #w.calls
		local B2 = checkedJoin(w, 502, 4, "B again (lot 4 is the lowest free lot)")
		local now = w.snap(B2)
		T.eq(now.saveMode, "datastore", "B's profile comes from the store")
		T.eq(now.strength, had.strength, "B's Strength")
		T.ok(had.strength == 4, "B trained 10 fast reps on the first bar = 4 Strength before leaving", tostring(had.strength))
		T.eq(now.station and now.station.level, 3, "B's pull-up bar")
		T.eq(now.bait and now.bait.equipped, "reef_shrimp", "B's equipped bait")
		T.eq(now.slots[1] and now.slots[1].speciesId, had.slots[1] and had.slots[1].speciesId, "B's slot 1")
		T.eq(now.slots[2] and now.slots[2].speciesId, r.speciesId, "B's slot 2")
		T.eq(now.slots[2] and now.slots[2].tierName, r.tierName, "B's slot 2 rarity")
		local gained = (tonumber(now.coins) or -1) - (tonumber(had.coins) or 0)
		T.ok(gained >= 0 and gained <= 5, "B's cash is its own (" .. tostring(had.coins) .. " before, " .. tostring(now.coins) .. " after)", "difference " .. tostring(gained))
		-- drawn on lot 4, with B's fish
		local drew = { koi = false, second = false, rig = false, bait = false }
		for i = calls + 1, #w.calls do
			local call = w.calls[i]
			if call.lot == 4 then
				if call.method == "setExhibit" and call.args[1] == 1 and call.args[2] == "01-Sunstar-Koi" then
					drew.koi = true
				elseif call.method == "setExhibit" and call.args[1] == 2 and call.args[2] == r.speciesId then
					drew.second = type(call.args[3]) == "table" and call.args[3].tierName == r.tierName
				elseif call.method == "setRigTier" and call.args[1] == 3 then
					drew.rig = true
				elseif call.method == "setBait" and call.args[1] == 2 then
					drew.bait = true
				end
			end
		end
		T.ok(drew.koi, "lot 4: forLot(4).setExhibit(1, Sunstar Koi)")
		T.ok(drew.second, "lot 4: forLot(4).setExhibit(2, " .. tostring(r.speciesId) .. ", { tierName = " .. tostring(r.tierName) .. " })")
		T.ok(drew.rig, "lot 4: forLot(4).setRigTier(3)")
		T.ok(drew.bait, "lot 4: forLot(4).setBait(2, ..)")
		K.checkWorld(w, T, "B back on lot 4")
		T.eq(w.snap(D).slots[1], false, "D's tank is empty (nothing of B)")
		T.eq(w.snap(D).coins, "0", "D's cash")
		T.eq(A.attributes.Lot, 1, "A keeps lot 1")
		T.eq(C.attributes.Lot, 3, "C keeps lot 3")
	end)

	------------------------------------------------------------------------------------------
	-- isolation
	------------------------------------------------------------------------------------------
	local BAITS = {
		{ id = "bread_bite", price = "40", depth = 0, index = 1 },
		{ id = "reef_shrimp", price = "1600", depth = 50, index = 2 },
		{ id = "kelp_roll", price = "200000", depth = 200, index = 3 },
		{ id = "glow_rings", price = "48000000", depth = 500, index = 4 },
	}

	local function findToken(state)
		if type(state) ~= "table" then
			return nil
		end
		for _, value in pairs(state) do
			if type(value) == "string" and string.match(value, "^%x+%-%x+%-%x+%-%x+%-%x+$") then
				return value
			elseif type(value) == "table" then
				for _, inner in pairs(value) do
					if type(inner) == "string" and string.match(inner, "^%x+%-%x+%-%x+%-%x+%-%x+$") then
						return inner
					end
				end
			end
		end
		return nil
	end

	for n = 2, 4 do
		T.case("I1." .. n .. " " .. n .. " players, a full round each (first catch, a second catch pending for everybody at once, dock, sell, train, cash, pull-up bar, bait): after EVERY step the other profiles, pending catches and lots are byte-identical, no message reaches another player, every world call is on the actor's lot, and each lot shows its owner's things", function()
			local w = K.open(ctx)
			local list = K.crowd(w, n)
			T.eq(ids(list), table.concat({ "1", "2", "3", "4" }, ",", 1, n), "lots")
			local fish = zone1(w)
			-- the scripted first catch, docked
			for i, p in ipairs(list) do
				local r = K.act(w, T, p, "P" .. i .. " first lift", function()
					return K.lift(w, p)
				end)
				if T.ok(r ~= nil, "P" .. i .. " first lift gives a Result on lot " .. tostring(p.attributes.Lot)) then
					T.eq(r.speciesId, "01-Sunstar-Koi", "P" .. i .. " first catch")
					K.act(w, T, p, "P" .. i .. " docks the first catch", function()
						K.decide(w, p, r, "Dock", 1)
					end, false)
				end
			end
			K.checkWorld(w, T, "after the first catches")
			-- everybody has a pending catch at the same time: species i + 1 as rarity i
			local results = {}
			for i, p in ipairs(list) do
				results[i] = K.act(w, T, p, "P" .. i .. " second lift", function()
					return K.lift(w, p, { species = i + 1, rarity = i })
				end)
				if T.ok(results[i] ~= nil, "P" .. i .. " second lift gives a Result") then
					T.eq(results[i].speciesId, fish[i + 1].id, "P" .. i .. " caught its own species")
					T.eq(results[i].tier, i, "P" .. i .. " caught its own rarity")
				end
			end
			for i, p in ipairs(list) do
				local session = w.LiftService.getSession(p)
				T.ok(session.pending ~= nil and session.pending.speciesId == fish[i + 1].id, "P" .. i .. " still holds its own undecided catch while " .. (n - 1) .. " other(s) hold theirs", session.pending and tostring(session.pending.speciesId) or "nothing pending")
			end
			for i = n, 1, -1 do
				local p = list[i]
				if results[i] then
					K.act(w, T, p, "P" .. i .. " docks the second catch", function()
						K.decide(w, p, results[i], "Dock", 2)
					end, false)
					local snap = w.snap(p)
					T.eq(snap.slots[2] and snap.slots[2].speciesId, fish[i + 1].id, "P" .. i .. " tank slot 2")
					T.eq(snap.slots[2] and snap.slots[2].tier, i, "P" .. i .. " tank slot 2 rarity")
					T.eq(snap.slots[1] and snap.slots[1].speciesId, "01-Sunstar-Koi", "P" .. i .. " tank slot 1")
					T.eq(snap.slots[3], false, "P" .. i .. " tank slot 3 is empty")
				end
			end
			K.checkWorld(w, T, "after the second catches")
			-- sell the Koi
			for i, p in ipairs(list) do
				local uid = w.snap(p).slots[1].uid
				K.act(w, T, p, "P" .. i .. " sells slot 1", function()
					w.fire("Tank", p, "sell", { slot = 1, uid = uid })
				end, false)
				local sold = w.notice(p, "Sold")
				T.ok(sold ~= nil and sold.speciesId == "01-Sunstar-Koi" and sold.coins == "20", "P" .. i .. " gets Sold { Sunstar Koi, $20 }", sold and (tostring(sold.speciesId) .. " " .. tostring(sold.coins)) or "no Sold notice")
			end
			K.checkWorld(w, T, "after selling")
			-- train: 5 x i fast reps on the first bar = 2 x i Strength, 20 x i XP
			for i, p in ipairs(list) do
				K.stand(w, p, p.attributes.Lot, "training")
				K.act(w, T, p, "P" .. i .. " trains " .. (5 * i) .. " reps", function()
					w.reps(p, 5 * i)
				end, nil, true)
				K.stand(w, p, p.attributes.Lot, "station")
				local snap = w.snap(p)
				T.eq(snap.strength, 2 * i, "P" .. i .. " Strength after " .. (5 * i) .. " fast reps")
				T.eq(snap.gym and snap.gym.xp, 20 * i, "P" .. i .. " gym XP")
			end
			-- two train at the same time (one heartbeat for both)
			do
				local a, b = list[1], list[2]
				K.stand(w, a, a.attributes.Lot, "training")
				K.stand(w, b, b.attributes.Lot, "training")
				local sa, sb = w.snap(a).strength, w.snap(b).strength
				w.gym(a, "Start")
				w.gym(b, "Start")
				for _ = 1, 5 do
					w.tick(0.6 + 1 / 64)
				end
				w.gym(a, "Stop")
				w.gym(b, "Stop")
				T.eq(w.snap(a).strength, sa + 2, "P1 and P2 train together: P1 +2 Strength in 5 reps")
				T.eq(w.snap(b).strength, sb + 2, "P1 and P2 train together: P2 +2 Strength in 5 reps")
				for j = 3, n do
					T.eq(w.snap(list[j]).strength, 2 * j, "P" .. j .. " did not train along")
				end
				K.stand(w, a, a.attributes.Lot, "station")
				K.stand(w, b, b.attributes.Lot, "station")
			end
			K.checkWorld(w, T, "after training")
			-- cash and the bait shop: each buys ITS bait
			for i, p in ipairs(list) do
				local bait = BAITS[i]
				K.act(w, T, p, "P" .. i .. " Preview landed / coins", function()
					w.fire("Preview", p, "landed", math.max(bait.depth, 10))
					w.fire("Preview", p, "coins", bait.price)
				end)
				local state, why = K.act(w, T, p, "P" .. i .. " buys " .. bait.id, function()
					return K.market(w, p, "buy", bait.id, bait.price)
				end, false)
				T.ok(type(state) == "table" and state.equipped == bait.id, "P" .. i .. " owns and wears " .. bait.id, state and tostring(state.equipped) or ("nil, " .. tostring(why)))
			end
			for i, p in ipairs(list) do
				local snap = w.snap(p)
				T.eq(snap.bait and snap.bait.equipped, BAITS[i].id, "P" .. i .. " snapshot.bait.equipped")
				local owned = {}
				for id, v in pairs(snap.bait and snap.bait.owned or {}) do
					if v == true then
						table.insert(owned, id)
					end
				end
				table.sort(owned)
				T.eq(table.concat(owned, ","), BAITS[i].id, "P" .. i .. " owns exactly its own bait")
			end
			K.checkWorld(w, T, "after the bait shop")
			-- the pull-up bar: Quote, Buy with the server's token
			for i, p in ipairs(list) do
				K.act(w, T, p, "P" .. i .. " Preview coins 1000", function()
					w.fire("Preview", p, "coins", "1000")
				end)
				K.stand(w, p, p.attributes.Lot, "training")
				local bought = K.act(w, T, p, "P" .. i .. " buys the second pull-up bar", function()
					local quote = w.gym(p, "Quote")
					local token = findToken(quote)
					if token == nil then
						return false
					end
					w.gym(p, "Buy", token)
					return true
				end)
				K.stand(w, p, p.attributes.Lot, "station")
				local snap = w.snap(p)
				T.ok(bought and snap.station.level == 2, "P" .. i .. " owns bar 2 after Quote + Buy", "bar " .. tostring(snap.station.level) .. (bought and "" or ", no token in the Quote answer"))
			end
			K.checkWorld(w, T, "after the bar purchases")
			-- a Studio override of the next catch stays with its player
			do
				local a, b = list[1], list[2]
				K.act(w, T, a, "P1 Preview species", function()
					w.fire("Preview", a, "species", fish[6].id, { tier = "Epic" })
				end)
				local rb = K.act(w, T, b, "P2 lifts after P1's override", function()
					return K.lift(w, b, { species = 1, rarity = 1 })
				end)
				T.ok(rb ~= nil and rb.speciesId == fish[1].id and rb.tier == 1, "P2's catch is its own draw, not P1's override", rb and (tostring(rb.speciesId) .. " tier " .. tostring(rb.tier)) or "no Result")
				local ra = K.act(w, T, a, "P1 lifts with its override", function()
					return K.lift(w, a, { species = 2, rarity = 1 })
				end)
				T.ok(ra ~= nil and ra.speciesId == fish[6].id and ra.tierName == "Epic", "P1's catch is its override", ra and (tostring(ra.speciesId) .. " " .. tostring(ra.tierName)) or "no Result")
				if rb then
					K.decide(w, b, rb, "Release")
				end
				if ra then
					K.act(w, T, a, "P1 docks the override", function()
						K.decide(w, a, ra, "Dock", 3)
					end, false)
				end
			end
			K.checkWorld(w, T, "at the end of the round")
		end)
	end

	T.case("I2 exact wallets of four players with empty tanks: $1,000 / $2,000 / $3,000 / $4,000; P1 buys Bread Bite ($40), P2 the second bar ($250), P3 gets cash pack 1 (+$5,000), P4 does nothing: 960 / 1750 / 8000 / 4000 to the dollar", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 4)
		for i, p in ipairs(list) do
			K.first(w, p)
			K.sellAll(w, p)
			w.fire("Preview", p, "coins", tostring(1000 * i))
		end
		K.act(w, T, list[1], "P1 buys Bread Bite", function()
			K.market(w, list[1], "buy", "bread_bite", "40")
		end)
		K.stand(w, list[2], 2, "training")
		K.act(w, T, list[2], "P2 buys bar 2", function()
			local token = findToken(w.gym(list[2], "Quote"))
			if token then
				w.gym(list[2], "Buy", token)
			end
		end)
		local pack = w.Config.tuning.monetization.packs.pack1
		local decision = K.act(w, T, list[3], "P3's cash pack receipt", function()
			return w.LiftService.processReceipt({ PlayerId = list[3].UserId, ProductId = pack.id, PurchaseId = "v18-I2-1" })
		end)
		T.eq(decision, Enum.ProductPurchaseDecision.PurchaseGranted, "the receipt is granted")
		w.wait(60)
		local want = { "960", "1750", "8000", "4000" }
		for i, p in ipairs(list) do
			local snap = w.snap(p)
			T.eq(snap.coins, want[i], "P" .. i .. " wallet")
			T.eq(tostring(snap.rate), "0", "P" .. i .. " earns nothing (empty tank)")
		end
		-- income is per tank: P4 gets a Koi ($1/s), 100 s later only P4 is richer
		w.fire("Preview", list[4], "species", "01-Sunstar-Koi", { size = "Standard", mutation = "Natural", tier = "Common" })
		w.fire("Preview", list[4], "yieldTicket", 1)
		local r = K.lift(w, list[4])
		if T.ok(r ~= nil, "P4 catches a Koi") then
			K.decide(w, list[4], r, "Dock", 1)
			local s0 = w.snap(list[4])
			local t0 = w.time
			w.wait(100)
			local s1 = w.snap(list[4])
			local gained = (tonumber(s1.coins) * 1000 + s1.milli) - (tonumber(s0.coins) * 1000 + s0.milli)
			T.ok(math.abs(gained - (w.time - t0) * 1000) <= 1, "P4 earns exactly $1/s (" .. string.format("%.2f", w.time - t0) .. " s)", string.format("%.3f dollars", gained / 1000))
			for i = 1, 3 do
				T.eq(w.snap(list[i]).coins, want[i], "P" .. i .. " wallet 100 s later (no income from P4's tank)")
			end
		end
	end)

	T.case("I3 a pending catch survives the others: P2 leaves with an undecided catch (settled into ITS save), P1's undecided catch and profile are untouched; P2 returns on the lowest free lot with its own fish", function()
		local w = K.open(ctx, { store = "memory" })
		local list = K.crowd(w, 3)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		local fish = zone1(w)
		local r1 = K.lift(w, list[1], { species = 4, rarity = 3 })
		local r2 = K.lift(w, list[2], { species = 5, rarity = 2 })
		local r3 = K.lift(w, list[3], { species = 6, rarity = 1 })
		assert(r1 and r2 and r3, "three pending catches")
		checkedLeave(w, list[2], "P2 leaves with a pending catch")
		local s1 = w.LiftService.getSession(list[1])
		T.ok(s1.pending ~= nil and s1.pending.speciesId == fish[4].id, "P1 still holds its own catch", s1.pending and tostring(s1.pending.speciesId) or "nothing")
		K.act(w, T, list[1], "P1 docks", function()
			K.decide(w, list[1], r1, "Dock", 2)
		end, false)
		K.act(w, T, list[3], "P3 docks", function()
			K.decide(w, list[3], r3, "Dock", 2)
		end, false)
		T.eq(w.snap(list[1]).slots[2].speciesId, fish[4].id, "P1 slot 2")
		T.eq(w.snap(list[3]).slots[2].speciesId, fish[6].id, "P3 slot 2")
		local back = checkedJoin(w, 502, 2, "P2 again")
		local snap = w.snap(back)
		local found = {}
		for i, slot in ipairs(snap.slots) do
			if slot then
				table.insert(found, i .. ":" .. slot.speciesId)
			end
		end
		T.eq(table.concat(found, " "), "1:01-Sunstar-Koi 2:" .. fish[5].id, "P2's tank after the rejoin: its Koi and its settled catch")
		K.checkWorld(w, T, "after P2 came back")
	end)

	------------------------------------------------------------------------------------------
	-- position rules
	------------------------------------------------------------------------------------------
	T.case("P1 the lift rule per lot, four players: a Begin is accepted at the feet marker of the player's OWN lot only (16 player x lot pairs; refusals are Denied TooFar and change nothing)", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 4)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		for i, p in ipairs(list) do
			for k = 1, 4 do
				K.stand(w, p, k, "station")
				local own = p.attributes.Lot == k
				local before = K.dump(w.LiftService.getProfile(p).slots)
				local r, why = K.act(w, T, p, "P" .. i .. " (lot " .. tostring(p.attributes.Lot) .. ") lifts at lot " .. k, function()
					return K.lift(w, p)
				end)
				if own then
					if T.ok(r ~= nil, "P" .. i .. " at its own station (lot " .. k .. "): the lift is accepted", tostring(why)) then
						K.decide(w, p, r, "Release")
					end
				else
					T.ok(r == nil and why == "TooFar", "P" .. i .. " (lot " .. tostring(p.attributes.Lot) .. ") at the station of lot " .. k .. ": Denied TooFar", r and "the lift was accepted" or tostring(why))
					T.eq(w.LiftService.getSession(p).state, "Idle", "P" .. i .. " at lot " .. k .. ": the session stays Idle")
					T.eq(K.dump(w.LiftService.getProfile(p).slots), before, "P" .. i .. " at lot " .. k .. ": the tank is unchanged")
				end
			end
			K.stand(w, p, p.attributes.Lot, "station")
		end
	end)

	T.case("P2 the gym rule per lot, four players: training starts at the pull-up station of the player's OWN lot only (16 pairs); a refused Start trains nothing", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 4)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		for i, p in ipairs(list) do
			for k = 1, 4 do
				K.stand(w, p, k, "training")
				local own = p.attributes.Lot == k
				local strength = w.LiftService.getProfile(p).strength
				local xp = w.LiftService.getProfile(p).gym.xp
				local state = K.act(w, T, p, "P" .. i .. " (lot " .. tostring(p.attributes.Lot) .. ") trains at lot " .. k, function()
					local s = w.gym(p, "Start")
					for _ = 1, 5 do
						w.tick(0.6 + 1 / 64)
					end
					w.gym(p, "Stop")
					return s
				end, nil, true)
				local profile = w.LiftService.getProfile(p)
				if own then
					T.ok(type(state) == "table" and state.active == true, "P" .. i .. " at its own pull-up station (lot " .. k .. "): training starts", state and ("active = " .. tostring(state.active) .. ", " .. tostring(state.message)) or "no answer")
					T.eq(profile.strength, strength + 2, "P" .. i .. " at lot " .. k .. ": 5 reps = +2 Strength")
				else
					T.ok(type(state) == "table" and state.active ~= true, "P" .. i .. " (lot " .. tostring(p.attributes.Lot) .. ") at the pull-up station of lot " .. k .. ": training does not start", state and ("active = " .. tostring(state.active)) or "no answer")
					T.eq(profile.strength, strength, "P" .. i .. " at lot " .. k .. ": no Strength")
					T.eq(profile.gym.xp, xp, "P" .. i .. " at lot " .. k .. ": no XP")
				end
			end
			K.stand(w, p, p.attributes.Lot, "station")
		end
	end)

	T.case("P3 the edges of the rule on lots 2, 3 and 4: 8 studs beside the own feet marker is accepted, the midpoint to the neighbour lot (22 studs) and the plaza far away are refused; lot 1's old rule is unchanged (9 + 1.5 studs)", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 4)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		for i, p in ipairs(list) do
			local k = p.attributes.Lot
			local base = K.spot(w, k, "station")
			local function try(dx, dz, want, what)
				p.root.Position = base + Vector3.new(dx, 0, dz)
				local r, why = K.lift(w, p)
				if want then
					if T.ok(r ~= nil, "P" .. i .. " on lot " .. tostring(k) .. " " .. what .. ": accepted", tostring(why)) then
						K.decide(w, p, r, "Release")
					end
				else
					T.ok(r == nil and why == "TooFar", "P" .. i .. " on lot " .. tostring(k) .. " " .. what .. ": Denied TooFar", r and "accepted" or tostring(why))
				end
			end
			try(8, 0, true, "8 studs right of its feet marker")
			try(-8, 0, true, "8 studs left of its feet marker")
			try(0, 10.4, true, "10.4 studs behind its feet marker (radius 9 + 1.5 slack)")
			try(0, 10.6, false, "10.6 studs behind its feet marker")
			try(22, 0, false, "22 studs right (the border to the next lot)")
			try(-22, 0, false, "22 studs left")
			try(44, 0, false, "44 studs right (a neighbour's feet marker or empty sand)")
			try(-44, 0, false, "44 studs left")
		end
	end)

	T.case("P4 two players, two vacant lots: nobody can lift or train at a vacant lot's stations or at the other player's", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 2)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		for i, p in ipairs(list) do
			for k = 1, 4 do
				if k ~= p.attributes.Lot then
					K.stand(w, p, k, "station")
					local r, why = K.lift(w, p)
					T.ok(r == nil and why == "TooFar", "P" .. i .. " at the station of lot " .. k .. (k > 2 and " (vacant)" or " (the other player's)") .. ": Denied TooFar", r and "accepted" or tostring(why))
					K.stand(w, p, k, "training")
					local s = w.gym(p, "Start")
					T.ok(type(s) == "table" and s.active ~= true, "P" .. i .. " at the pull-up station of lot " .. k .. ": no training", s and tostring(s.active) or "no answer")
					w.gym(p, "Stop")
				end
			end
			K.stand(w, p, p.attributes.Lot, "station")
		end
		K.checkWorld(w, T, "two players")
	end)

	T.case("P5 standing on someone else's lot changes nothing there: P2 at lot 1's bait stall buys a bait and sells a fish from the Tank screen: its OWN wallet, tank and lot 2 change, lot 1 and P1 do not", function()
		local w = K.open(ctx)
		local list = K.crowd(w, 2)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		local b = list[2]
		K.stand(w, b, 1, "stall")
		w.fire("Preview", b, "coins", "100")
		local state = K.act(w, T, b, "P2 at lot 1's stall buys Bread Bite", function()
			return K.market(w, b, "buy", "bread_bite", "40")
		end)
		if type(state) == "table" and state.equipped == "bread_bite" then
			T.note("P5: the bait shop has no server-side position rule (as before phase 18): P2 standing at lot 1's stall bought Bread Bite for itself; it was drawn on lot 2 only")
		else
			T.note("P5: P2 standing at lot 1's stall was refused by the bait shop")
		end
		K.stand(w, b, 1, "tank")
		local uid = w.snap(b).slots[1].uid
		K.act(w, T, b, "P2 above lot 1's tank sells its slot 1", function()
			w.fire("Tank", b, "sell", { slot = 1, uid = uid })
		end)
		T.eq(w.snap(list[1]).slots[1] and w.snap(list[1]).slots[1].speciesId, "01-Sunstar-Koi", "P1 still has its Koi")
		K.checkWorld(w, T, "P2 visiting lot 1")
	end)

	------------------------------------------------------------------------------------------
	-- receipts and passes
	------------------------------------------------------------------------------------------
	T.case("R1 receipts are credited to the buyer only (four players): cash packs 1..4, a repeated receipt, 100x slam charges, a Pearl opening, a receipt of somebody who is not here, the Studio receipt preview; prompts go to the asker", function()
		local w = K.open(ctx, { store = "memory" })
		local list = K.crowd(w, 4)
		for i, p in ipairs(list) do
			K.first(w, p)
			K.sellAll(w, p)
			w.fire("Preview", p, "coins", "0")
		end
		local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
		local packs = w.Config.tuning.monetization.packs
		local coins = { pack1 = "5000", pack2 = "20000", pack3 = "100000", pack4 = "1000000" }
		local keys = { "pack1", "pack2", "pack3", "pack4" }
		for i, p in ipairs(list) do
			local key = keys[i]
			T.eq(packs[key].coins, coins[key], key .. " is worth $" .. coins[key])
			local decision = K.act(w, T, p, "the " .. key .. " receipt of P" .. i, function()
				return w.LiftService.processReceipt({ PlayerId = p.UserId, ProductId = packs[key].id, PurchaseId = "v18-R1-" .. key })
			end)
			T.eq(decision, GRANTED, key .. " for P" .. i .. ": PurchaseGranted")
			local granted = w.notice(p, "Granted")
			T.ok(granted ~= nil and granted.kind == "cash" and granted.key == key, "P" .. i .. " gets Granted { cash, " .. key .. " }", granted and (tostring(granted.kind) .. " " .. tostring(granted.key)) or "no notice")
		end
		for i, p in ipairs(list) do
			T.eq(w.snap(p).coins, coins[keys[i]], "P" .. i .. " wallet = its own pack")
		end
		-- the same receipt again: nothing twice
		local again = K.act(w, T, list[2], "P2's pack2 receipt delivered again", function()
			return w.LiftService.processReceipt({ PlayerId = list[2].UserId, ProductId = packs.pack2.id, PurchaseId = "v18-R1-pack2" })
		end)
		T.eq(again, GRANTED, "a repeated receipt is acknowledged")
		T.eq(w.snap(list[2]).coins, "20000", "P2 wallet after the repeated receipt")
		-- somebody who is not here
		local before = K.others(w, nil)
		local absent = w.LiftService.processReceipt({ PlayerId = 999, ProductId = packs.pack4.id, PurchaseId = "v18-R1-absent" })
		T.ok(absent ~= GRANTED, "a receipt of a user who is not in the server stays pending", tostring(absent))
		local after = K.others(w, nil)
		for p, text in pairs(before) do
			T.ok(after[p] == text, "P" .. p.UserId .. " is untouched by a stranger's receipt", K.diff(text, after[p]))
		end
		-- 100x slam charges and a Pearl
		local products = w.Products
		local d3 = K.act(w, T, list[3], "P3's slam_3 receipt", function()
			return w.LiftService.processReceipt({ PlayerId = list[3].UserId, ProductId = products.slam_3.id, PurchaseId = "v18-R1-slam3" })
		end)
		T.eq(d3, GRANTED, "slam_3 for P3: PurchaseGranted")
		local d4 = K.act(w, T, list[4], "P4's pearl_1 receipt", function()
			return w.LiftService.processReceipt({ PlayerId = list[4].UserId, ProductId = products.pearl_1.id, PurchaseId = "v18-R1-pearl1" })
		end)
		T.eq(d4, GRANTED, "pearl_1 for P4: PurchaseGranted")
		local function minis(snap)
			local n = 0
			for _ in pairs(snap.lucky and snap.lucky.minis or {}) do
				n += 1
			end
			return n
		end
		for i, p in ipairs(list) do
			local snap = w.snap(p)
			T.eq(snap.lucky.charges, i == 3 and 3 or 0, "P" .. i .. " 100x charges")
			T.eq(minis(snap) > 0, i == 4, "P" .. i .. " owns a Mini Buddy")
		end
		-- the Studio receipt preview of P1
		K.act(w, T, list[1], "P1 Preview receipt slam_1", function()
			w.fire("Preview", list[1], "receipt", "slam_1")
		end)
		T.eq(w.snap(list[1]).lucky.charges, 1, "P1 100x charges after its own preview receipt")
		T.eq(w.snap(list[3]).lucky.charges, 3, "P3 100x charges stay 3")
		-- a prompt goes to the player who asked
		w.clear()
		K.act(w, T, list[2], "P2 asks for the pack3 prompt", function()
			w.fire("Shop", list[2], "prompt", "pack3")
		end)
		for _, prompt in ipairs(w.prompts) do
			T.ok(prompt.player == list[2], "a purchase prompt opens for the player who asked", "it opened for P" .. tostring(prompt.player and prompt.player.UserId))
		end
		T.note("R1: prompts recorded for P2's request: " .. #w.prompts)
		K.checkWorld(w, T, "after the receipts")
	end)

	T.case("R2 passes belong to their buyer (four players): P2 owns 2x Strength when it joins, P3 buys +3 Tank Slots in the experience, P4 owns Royal Feast, P1 owns nothing; pass state, tank capacity, training gain and the Feast never spread; the lot of the buyer is the only one redrawn", function()
		local w = K.open(ctx)
		local passes = w.Config.tuning.monetization.passes
		T.eq(passes.strong.id, 2120505594, "pass strong id")
		T.eq(passes.space.id, 2121705420, "pass space id")
		w.ownsBy[502] = { [passes.strong.id] = true }
		w.ownsBy[504] = { [K.FEAST_PASS] = true }
		local list = K.crowd(w, 4)
		for _, p in ipairs(list) do
			K.first(w, p)
		end
		K.act(w, T, list[3], "P3's pass prompt finished (space, purchased)", function()
			w.market.PromptGamePassPurchaseFinished:Fire(list[3], passes.space.id, true)
		end)
		local want = {
			{ strong = false, space = false },
			{ strong = true, space = false },
			{ strong = false, space = true },
			{ strong = false, space = false },
		}
		for i, p in ipairs(list) do
			local snap = w.snap(p)
			T.eq(snap.passes.strong, want[i].strong, "P" .. i .. " passes.strong")
			T.eq(snap.passes.space, want[i].space, "P" .. i .. " passes.space")
			T.eq(snap.passes.rich, false, "P" .. i .. " passes.rich")
			T.eq(snap.passes.sweep, false, "P" .. i .. " passes.sweep")
			T.eq(snap.capacity, i == 3 and 11 or 8, "P" .. i .. " tank capacity")
			local state = K.market(w, p, "read")
			T.eq(type(state) == "table" and state.hasFeast, i == 4, "P" .. i .. " Market state.hasFeast")
		end
		-- 2x Strength: P2 gains twice as much as P1 on the same bar (5 fast reps: 2 vs 4)
		for i = 1, 2 do
			local p = list[i]
			K.stand(w, p, p.attributes.Lot, "training")
			K.act(w, T, p, "P" .. i .. " trains 5 reps", function()
				w.reps(p, 5)
			end, nil, true)
			K.stand(w, p, p.attributes.Lot, "station")
			T.eq(w.snap(p).strength, i == 2 and 4 or 2, "P" .. i .. " Strength after 5 fast reps (" .. (i == 2 and "with" or "without") .. " 2x Strength)")
		end
		-- a pass prompt that was cancelled, and a prompt of a pass for somebody else
		K.act(w, T, list[1], "P1's pass prompt finished (rich, NOT purchased)", function()
			w.market.PromptGamePassPurchaseFinished:Fire(list[1], passes.rich.id, false)
		end)
		T.eq(w.snap(list[1]).passes.rich, false, "a cancelled prompt grants nothing")
		K.checkWorld(w, T, "after the passes")
	end)
end
