--!nonstrict
-- Lots18Verify.Solo: "a solo player on lot 1 must not notice any change" (CONTRACT18, hard rules),
-- as a differential test: the SAME scripted visit on the server as it was before phase 18
-- (Lots18Verify.Old17: clones taken from live when the phase started) and on the candidate.
--   S1  lot 1: the same messages to the client (apart from the new snapshot.lot), the same saved
--       document, the same world calls (now through forLot(1), after setOwner(1, ..))
--   S2  lots 2, 3, 4 (StudioLot): the same messages as on lot 1, the same world calls on lot k
-- (phase 22, SERVER job) the fields phase 22 ADDED on purpose (records and the featured animal:
-- snapshot.records / featured, a tank row's featured, Result.newRecords / records / recordsBefore /
-- biomeCompleted, the saved records / recordsVersion / featured) are left out of both sides, and the
-- new world calls setFeatured / setRecordPlaque are counted like the owner calls; everything else
-- must still be what it was before phase 18.
return function(ctx)
	local T, K = ctx.T, ctx.K
	local GUID = "^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$"
	local PHASE22 = { records = true, recordsVersion = true, featured = true, newRecords = true, recordsBefore = true, biomeCompleted = true }

	local function clean(value, depth)
		depth = depth or 0
		if type(value) == "string" then
			if string.match(value, GUID) then
				return "<guid>"
			end
			return value
		elseif type(value) ~= "table" or depth > 12 then
			return value
		end
		local copy = {}
		for key, inner in pairs(value) do
			if not PHASE22[key] then
				copy[key] = clean(inner, depth + 1)
			end
		end
		-- (phase 23, SLAM23 job) a paid slam's Result is now always a Perfect (it was false): compared as before
		if value.boosted == true and value.perfect == true then
			copy.perfect = false
		end
		return copy
	end

	local function findToken(state)
		if type(state) ~= "table" then
			return nil
		end
		for _, value in pairs(state) do
			if type(value) == "string" and string.match(value, GUID) then
				return value
			elseif type(value) == "table" then
				for _, inner in pairs(value) do
					if type(inner) == "string" and string.match(inner, GUID) then
						return inner
					end
				end
			end
		end
		return nil
	end

	-- one scripted visit of user 501. Returns the world (still open) and the player.
	local function visit(options)
		options.store = "memory"
		local w = K.open(ctx, options)
		local p = K.join(w, 501, "Solo")
		local k = p.attributes.Lot or 1
		K.stand(w, p, k, "station")
		local r = K.lift(w, p)
		if r then
			K.decide(w, p, r, "Dock", 1)
		end
		r = K.lift(w, p, { species = 3, rarity = 2 })
		if r then
			K.decide(w, p, r, "Carry")
			w.fire("Decision", p, r.catchId, "Dock", 2)
		end
		r = K.lift(w, p, { species = 5, rarity = 4, hold = 1.1 })
		if r then
			K.decide(w, p, r, "Release")
		end
		w.fire("Pin", p, 2, true)
		local snap = w.snap(p)
		if snap.slots[1] then
			w.fire("Tank", p, "sell", { slot = 1, uid = snap.slots[1].uid })
		end
		K.stand(w, p, k, "training")
		w.reps(p, 12)
		w.fire("Preview", p, "coins", "5000")
		local token = findToken(w.gym(p, "Quote"))
		if token then
			w.gym(p, "Buy", token)
		end
		w.reps(p, 5)
		K.stand(w, p, k, "station")
		w.fire("Preview", p, "landed", 60)
		K.market(w, p, "read")
		K.market(w, p, "buy", "reef_shrimp", "1600")
		K.market(w, p, "buy", "bread_bite", "40")
		K.market(w, p, "equip", "reef_shrimp")
		r = K.lift(w, p, { species = 2, rarity = 1 })
		if r then
			K.decide(w, p, r, "Dock", 1)
		end
		w.fire("Preview", p, "strength", 30)
		w.fire("Zone", p, "set", 1)
		r = K.lift(w, p, { species = 4, rarity = 3 })
		if r then
			K.decide(w, p, r, "Dock", 3)
		end
		w.fire("Zone", p, "set", nil)
		w.LiftService.processReceipt({ PlayerId = 501, ProductId = w.Config.tuning.monetization.packs.pack1.id, PurchaseId = "v18-solo-1" })
		w.LiftService.processReceipt({ PlayerId = 501, ProductId = w.Products.slam_1.id, PurchaseId = "v18-solo-2" })
		r = K.lift(w, p, { boosted = true, species = 6, rarity = 5 })
		if r then
			K.decide(w, p, r, "Dock", 4)
		end
		w.fire("Preview", p, "pass", "space", true)
		w.fire("Shop", p, "offer", "strong")
		w.fire("Sync", p)
		-- far away: refusals
		K.stand(w, p, k, "far")
		K.lift(w, p)
		w.gym(p, "Start")
		K.stand(w, p, k, "station")
		return w, p
	end

	local function messages(w, p)
		local list = {}
		for i, m in ipairs(w.sent) do
			local args = clean(m.args)
			args.n = nil
			if m.name == "Snapshot" and type(args[1]) == "table" then
				args[1].lot = nil
			end
			list[i] = (m.player == p and "" or "TO SOMEBODY ELSE ") .. m.name .. " " .. K.dump(args)
		end
		return list
	end

	local SKIP = { setOwner = true, setStallOwner = true, setPlotName = true, setFeatured = true, setRecordPlaque = true }
	local function calls(w)
		local list, extra = {}, {}
		for _, call in ipairs(w.calls) do
			if SKIP[call.method] then
				extra[call.method] = (extra[call.method] or 0) + 1
			else
				local args = clean(call.args)
				args.n = nil
				list[#list + 1] = call.method .. " " .. K.dump(args)
			end
		end
		return list, extra
	end

	local function sameLists(a, b, nameA, nameB, what)
		local diffs = {}
		for i = 1, math.max(#a, #b) do
			if a[i] ~= b[i] then
				if #diffs < 4 then
					diffs[#diffs + 1] = what .. " " .. i .. ": " .. (a[i] and b[i] and K.diff(a[i], b[i]) or (nameA .. " " .. string.sub(tostring(a[i]), 1, 160) .. " / " .. nameB .. " " .. string.sub(tostring(b[i]), 1, 160)))
				else
					diffs[#diffs + 1] = ""
				end
			end
		end
		return #diffs, table.concat(diffs, " ;; ", 1, math.min(#diffs, 4))
	end

	local reference = nil -- the candidate's lot-1 visit: messages, calls

	T.case("S0 ids and data formats did not move: Config.tuning.monetization (4 passes, 4 cash packs), LuckyProducts (6 products) and RoyalFeast (passId 2121419702) are identical to the clones taken before phase 18; Store.VERSION and Profile.SCHEMA are 6", function()
		local old = ctx.home:FindFirstChild("Old17")
		if old == nil or old:FindFirstChild("LuckyProducts") == nil then
			T.note("S0 SKIPPED: Lots18Verify.Old17 is missing")
			return
		end
		local get = K.modules(ctx)
		local function before(name, folder)
			return require((folder:FindFirstChild(name)):Clone())
		end
		local oldShared = old.Shared:Clone()
		table.insert(T.worlds, { close = function()
			oldShared:Destroy()
		end })
		local oldConfig = require(oldShared.Config)
		local M = get("Config").tuning.monetization
		T.eq(K.dump(M), K.dump(oldConfig.tuning.monetization), "Config.tuning.monetization")
		T.eq(M.passes.strong.id, 2120505594, "pass strong id")
		T.eq(M.passes.rich.id, 2122167406, "pass rich id")
		T.eq(M.passes.sweep.id, 2120325495, "pass sweep id")
		T.eq(M.passes.space.id, 2121705420, "pass space id")
		T.eq(M.packs.pack1.id, 3743927452, "cash pack 1 id")
		T.eq(M.packs.pack2.id, 3743927480, "cash pack 2 id")
		T.eq(M.packs.pack3.id, 3743927505, "cash pack 3 id")
		T.eq(M.packs.pack4.id, 3743927536, "cash pack 4 id")
		T.eq(K.dump(get("LuckyProducts")), K.dump(before("LuckyProducts", old)), "LuckyProducts")
		T.eq(K.dump(get("RoyalFeast")), K.dump(before("RoyalFeast", old)), "RoyalFeast")
		T.eq(get("RoyalFeast").passId, K.FEAST_PASS, "RoyalFeast.passId")
		T.eq(get("Store").VERSION, 6, "Store.VERSION")
		T.eq(get("Profile").SCHEMA, 6, "Profile.SCHEMA")
	end)

	T.case("S1 a solo player on lot 1 notices nothing: one scripted visit (lifts, carry, dock, release, pin, sell, 17 reps, a bar, two baits, a zone change, two receipts, a 100x slam, a pass, an offer, refusals far away) on the server from before phase 18 and on the candidate: the same messages (apart from snapshot.lot), the same saved document, the same world calls on lot 1", function()
		local old = ctx.home:FindFirstChild("Old17")
		if old == nil or old:FindFirstChild("LiftService") == nil then
			T.note("S1 SKIPPED: Lots18Verify.Old17 is missing")
			return
		end
		if shared.__Exp20Switch == true then
			-- (phase 20) with the expansion switched ON the game differs from the one before phase 18 on purpose
			-- (nine species, snapshot.expansion); this byte-for-byte comparison is for the switch OFF (the default).
			-- The ON game is checked by ZCases 100 .. 107 and by Fish17Verify in the ON state.
			T.note("S1 SKIPPED with the expansion switched ON (phase 20): it compares the switch-OFF game with the server from before phase 18")
			return
		end
		local H17 = require(old.ZHarness17:Clone())
		local w0, p0 = visit({ H = H17, server = old, shared = old.Shared })
		local w1, p1 = visit({})
		T.eq(p1.attributes.Lot, 1, "the solo player is on lot 1")
		local m0, m1 = messages(w0, p0), messages(w1, p1)
		reference = { messages = m1, calls = (calls(w1)) }
		T.eq(#m1, #m0, "messages sent to the client (before phase 18: " .. #m0 .. ")")
		local n, text = sameLists(m0, m1, "before", "now", "message")
		T.ok(n == 0, "every message is the same as before phase 18 (" .. #m0 .. " messages; snapshot.lot left out)", n .. " differ: " .. text)
		T.pass(math.max(#m0 - n, 0))
		local c0, c1, extra = calls(w0), calls(w1)
		local _, extra1 = calls(w1)
		local nc, textc = sameLists(c0, c1, "before", "now", "world call")
		T.ok(nc == 0, "the world calls are the same as before phase 18 (" .. #c0 .. " calls; setOwner / setStallOwner / setPlotName left out)", nc .. " differ: " .. textc)
		local off = 0
		for _, call in ipairs(w1.calls) do
			if call.lot ~= 1 then
				off += 1
			end
		end
		T.eq(off, 0, "world calls of the solo visit that are not on lot 1")
		local added = {}
		for name, count in pairs(extra1 or {}) do
			added[#added + 1] = name .. " x" .. count
		end
		table.sort(added)
		T.note("S1: " .. #m0 .. " messages and " .. #c0 .. " world calls compared; new owner calls on the candidate: " .. table.concat(added, ", "))
		-- the save
		K.leave(w0, p0)
		K.leave(w1, p1)
		local d0 = K.dump(clean(w0.backend.docs))
		local d1 = K.dump(clean(w1.backend.docs))
		T.ok(#d0 > 200, "the store holds the saved document (" .. #d0 .. " characters)")
		T.ok(d0 == d1, "the saved document after the visit is the same as before phase 18 (same keys, same values: no new saved field)", K.diff(d0, d1))
		T.eq(w1.Store.VERSION, w0.Store.VERSION, "Store.VERSION")
		T.eq(w1.Profile.SCHEMA, w0.Profile.SCHEMA, "Profile.SCHEMA")
	end)

	for k = 2, 4 do
		T.case("S2." .. k .. " a solo player on lot " .. k .. " (Studio, StudioLot = " .. k .. ") plays the same game as on lot 1: the same messages (apart from snapshot.lot), the same world calls, all on lot " .. k, function()
			if reference == nil then
				local w1, p1 = visit({})
				reference = { messages = messages(w1, p1), calls = (calls(w1)) }
				w1.close()
			end
			local w, p = visit({ studioLot = k, isStudio = true })
			if not T.eq(p.attributes.Lot, k, "the solo player is on lot " .. k) then
				return
			end
			local m = messages(w, p)
			local n, text = sameLists(reference.messages, m, "lot 1", "lot " .. k, "message")
			T.ok(n == 0, "every message is the same as on lot 1 (" .. #m .. " messages)", n .. " differ: " .. text)
			T.pass(math.max(#m - n, 0))
			local c = calls(w)
			local nc, textc = sameLists(reference.calls, c, "lot 1", "lot " .. k, "world call")
			T.ok(nc == 0, "the world calls are the same as on lot 1 (" .. #c .. " calls)", nc .. " differ: " .. textc)
			local off = {}
			for _, call in ipairs(w.calls) do
				if call.lot ~= k and #off < 5 then
					off[#off + 1] = K.callText(call)
				end
			end
			T.ok(#off == 0, "every world call is on lot " .. k, table.concat(off, "; "))
		end)
	end
end
