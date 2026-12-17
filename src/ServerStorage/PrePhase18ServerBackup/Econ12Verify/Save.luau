--!nonstrict
-- Econ12Verify.Save: migration of a schema-4 save (decision 6) and the retry / duplicate cases.
-- The schema-4 save is a REAL one: it is written by the pre-economy server (ServerStorage.
-- PreEconomyBackup) running in the same harness with a memory data store, then loaded by the
-- candidate server.
-- (phase 17, SERVER job) The candidate now stores version 6 (profile.schema 6): M1 .. M3 were
-- UPDATED (schema / version 6; the saved bait stock becomes permanent ownership: every key of the
-- old stock is an owned bait; old copies carry their species' historical rarity as a label and
-- earn exactly what they earned). M6 was REWRITTEN: a bait purchase is ONE durable write (debit +
-- ownership + selection); a baited slam debits nothing, so it needs no write of its own (it was:
-- the pack and the slam are one atomic save each, one portion per slam).
return function(ctx)
	local T, K, R, X, M = ctx.T, ctx.K, ctx.R, ctx.X, ctx.M
	local H = ctx.H
	local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
	local KOI, IMP, SOVEREIGN, CAT = "01-Sunstar-Koi", "61-Duskwing-Imp", "72-Prismwake-Sovereign", "13-Jade-Whiskercat"
	local VALID = { [100] = true, [115] = true, [130] = true, [150] = true, [175] = true, [200] = true, [250] = true, [300] = true, [400] = true }

	local function copy(value)
		return H.JSON.decode(H.JSON.encode(value))
	end
	local function ms(t)
		return math.floor(t * 1000)
	end

	-- plays a session on the OLD server and returns its documents: `crash` (stored by the atomic
	-- 100x slam: a pending catch inside) and `left` (after leaving normally), plus the old world's facts
	local function oldSave()
		local backup = ctx.backup
		assert(backup and backup:FindFirstChild("ServerScriptService_Ocean") and backup:FindFirstChild("ReplicatedStorage_Ocean"), "ServerStorage.PreEconomyBackup is missing")
		local folder = H.sandbox(backup.ServerScriptService_Ocean, backup.ReplicatedStorage_Ocean)
		local w = H.world(folder, { store = "memory" })
		local ok, result = pcall(function()
			local p = w.join(41)
			local profile = w.LiftService.getProfile(p)
			local seq = 1
			local function lift(species, variant)
				seq += 1
				if species then
					w.fire("Preview", p, "species", species, variant)
				end
				local r = w.lift(p, seq, 0.5)
				assert(r and r.seq == seq, "old server: no Result for lift " .. seq)
				return r
			end
			w.lift(p, 1, 0.5)
			w.decide(p, "Dock", 1)
			w.fire("Preview", p, "pass", "space", true)
			w.fire("Preview", p, "strength", 1600000)
			w.fire("Preview", p, "coins", "1" .. string.rep("0", 45))
			lift(SOVEREIGN, { size = "Colossal", mutation = "Celestial" })
			w.decide(p, "Dock", 2)
			w.fire("Shop", p, "buyCosmic")
			w.fire("Shop", p, "buyCosmic")
			lift(IMP, { size = "Giant", mutation = "Gilded" })
			w.decide(p, "Dock", 3)
			lift(CAT, { size = "Large", mutation = "Natural" })
			w.decide(p, "Dock", 11)
			w.fire("Pin", p, 3, true)
			w.fire("Preview", p, "station", 6)
			w.fire("Preview", p, "gymLevel", 40)
			w.fire("Preview", p, "stock", { id = "kelp_roll", n = 7 })
			w.fire("Shop", p, "baitEquip", "kelp_roll")
			w.fire("Preview", p, "aurora", true)
			w.move(p, "training")
			w.reps(p, 5)
			w.move(p, "station")
			w.fire("Preview", p, "coins", "123456789012345678901234567890")
			w.fire("Preview", p, "charges", 3)
			assert(w.Store.save(41) == true, "old server: save failed")
			-- a 100x slam: catch + debit are stored in one write; the copy taken now is what a crash leaves
			seq += 1
			w.fire("Begin", p, seq, { boosted = true })
			w.fire("Release", p, seq, 100, false)
			local slam = w.last("Result", p)
			assert(slam and slam.seq == seq and slam.boosted == true, "old server: no 100x Result")
			local crash = copy(w.backend.docs.u_41)
			assert(type(crash.data.pendingCatch) == "table", "old server: the 100x slam did not store its pending catch")
			local crashAt = w.time
			local facts = { strength = profile.strength, slam = { speciesId = slam.speciesId, size = slam.size, mutation = slam.mutation, uid = slam.uid } }
			w.decide(p, "Dock", 4)
			w.wait(20)
			w.leave(p)
			local left = copy(w.backend.docs.u_41)
			return { crash = crash, left = left, crashAt = crashAt, leftAt = w.time, facts = facts, backend = w.backend }
		end)
		pcall(w.stop)
		folder:Destroy()
		if not ok then
			error("the pre-economy server could not write the test save: " .. tostring(result), 0)
		end
		return result
	end

	-- a candidate world on top of one stored document (the player owns the passes the save says)
	local function load(doc, at, options)
		options = options or {}
		options.store = "memory"
		options.jobId = "job-new"
		local w = K.open(ctx, options)
		local stored = copy(doc)
		stored.lock = nil
		w.backend.docs.u_41 = stored
		local passes = w.Config.tuning.monetization and w.Config.tuning.monetization.passes or {}
		for key, owned in pairs(type(stored.data.passes) == "table" and stored.data.passes or {}) do
			if owned == true and type(passes[key]) == "table" and passes[key].id then
				w.owns[passes[key].id] = true
			end
		end
		w.time = at
		return w, w.backend
	end

	local old = nil
	local function theOldSave()
		if old == nil then
			old = oldSave()
		end
		return old
	end

	local KEEP = { "strength", "bestLanded", "cosmicStage", "aurora", "catches", "firstDockDone", "serial", "equippedMini", "zoneChoice" }
	local function sameAsSaved(profile, data, label)
		T.eq(profile.coins, data.coins, label .. ": the wallet is exactly the saved one")
		T.eq(profile.milli, data.milli, label .. ": the saved thousandths")
		for _, key in ipairs(KEEP) do
			T.eq(profile[key], data[key], label .. ": " .. key)
		end
		for _, key in ipairs({ "paid", "passes", "log", "trails", "cashReceipts" }) do
			local diffs = {}
			K.deepEqual(data[key], profile[key], key, diffs)
			T.ok(#diffs == 0, label .. ": `" .. key .. "` is exactly as saved", table.concat(diffs, "; "))
		end
		T.eq(profile.gym.barId, data.gym.barId, label .. ": the owned bar")
		T.eq(profile.gym.level, data.gym.level, label .. ": the training level")
		T.eq(profile.gym.xp, data.gym.xp, label .. ": the raw in-level XP")
		T.eq(profile.gym.carryS or 0, 0, label .. ": gym.carryS starts at 0")
		T.eq(profile.gym.carryX or 0, 0, label .. ": gym.carryX starts at 0")
		-- (phase 17) the bag: every bait the save knew (a key of the old stock, even at 0; or an owned
		-- bait of a version-6 save) is owned for good; nothing else is; no stock is kept
		local diffs = {}
		local known = type(data.bait.owned) == "table" and data.bait.owned or data.bait.stock or {}
		for id in pairs(known) do
			if profile.bait.owned[id] ~= true then
				table.insert(diffs, id .. " is not owned")
			end
		end
		for id in pairs(profile.bait.owned) do
			if known[id] == nil then
				table.insert(diffs, id .. " is owned out of nowhere")
			end
		end
		T.ok(#diffs == 0, label .. ": every bait of the saved bag is owned for good, nothing else", table.concat(diffs, "; "))
		T.ok(profile.bait.version == 2 and profile.bait.stock == nil, label .. ": the bag is the permanent one (version 2, no stock)")
		T.eq(profile.bait.equipped, data.bait.equipped, label .. ": the equipped food")
		T.eq(profile.LuckyShop.charges, data.LuckyShop.charges, label .. ": 100x charges")
		diffs = {}
		K.deepEqual(data.LuckyShop.receipts, profile.LuckyShop.receipts, "LuckyShop.receipts", diffs)
		T.ok(#diffs == 0, label .. ": the receipt history is as saved", table.concat(diffs, "; "))
	end
	local uidMoved = {}
	local function slotsMigrated(w, profile, data, label, stage, skipUid)
		for i, saved in ipairs(data.slots) do
			local slot = profile.slots[i]
			if slot and skipUid ~= nil and slot.uid == skipUid then
				T.pass()
			elseif saved then
				if T.ok(type(slot) == "table", label .. ": slot " .. i .. " is still there") then
					T.ok(type(slot.uid) == "number" and slot.speciesId == saved.speciesId and slot.size == saved.size and slot.mutation == saved.mutation and slot.pinned == saved.pinned and slot.paid == saved.paid, label .. ": slot " .. i .. " species / size / mutation / pinned / paid as saved, uid a number")
					if slot.uid ~= saved.uid then
						uidMoved[label] = (uidMoved[label] or 0) + 1
					end
					T.eq(slot.yieldPct, 100, label .. ": slot " .. i .. " yieldPct 100 (no roll)")
					T.ok(slot.depthVersion == nil and slot.tierName == (w.Cash.legacyTier(slot.speciesId)), label .. ": slot " .. i .. " is an old copy labelled with its species' historical rarity (never rerolled)", K.show(slot.tierName))
					T.eq(slot.catchMeters, nil, label .. ": slot " .. i .. " catchMeters stays nil (never invented)")
					T.eq(w.Profile.slotRate(profile, i), K.expectRate(R, slot.speciesId, slot.size, slot.mutation, stage, 100, nil), label .. ": slot " .. i .. " earns the NEW base at 100 %, neutral depth (Python)")
				end
			else
				T.ok(not slot, label .. ": slot " .. i .. " is still empty")
			end
		end
		T.eq(#profile.slots, #data.slots, label .. ": the number of slots")
		local uids, unique = {}, true
		for _, slot in ipairs(profile.slots) do
			if slot then
				unique = unique and not uids[slot.uid]
				uids[slot.uid] = true
			end
		end
		T.ok(unique, label .. ": every copy has its own uid")
		if uidMoved[label] and not uidMoved.noted then
			uidMoved.noted = true
			T.note("uids: a load hands out the uids again in slot order (" .. uidMoved[label] .. " saved copies came back under another uid in '" .. label .. "'). PreEconomyBackup's Profile.restore does the same ('uids are handed out again'): a uid identifies a copy within one visit only; yieldPct / catchMeters stay with the record.")
		end
	end

	T.case("M1 a real schema-4 save (left normally) loads as schema 6 (phase 17): yieldPct 100 without a roll, catchMeters nil, wallet / rank / paid history / bar / level / raw XP / bait / passes exactly as saved; no income for the time offline", function()
		local o = theOldSave()
		local data = o.left.data
		T.eq(o.left.version, 4, "the pre-economy server stored version 4")
		T.eq(data.schema, 4, "with profile.schema 4")
		T.eq(data.cosmicStage, 2, "(the test save owns Cosmic rank 2)")
		T.eq(data.gym.barId, 6, "(and bar 6)")
		T.eq(data.gym.level, 40, "(at level 40)")
		T.ok(data.gym.xp > 0, "(with XP inside the level: " .. tostring(data.gym.xp) .. ")")
		local w, backend = load(o.left, o.leftAt + 30 * 86400)
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		local snap = w.last("Snapshot", p)
		if not T.ok(profile ~= nil and snap ~= nil and snap.saved == true, "the save loads on the candidate server (saved = true)", "warnings: " .. table.concat(w.warnings, " | ")) then
			return
		end
		T.eq(profile.schema, 6, "profile.schema 6 after the migration")
		T.ok(profile.bait.owned.kelp_roll == true and profile.bait.equipped == "kelp_roll", "the 7 saved portions of Kelp Roll are a permanent Kelp Roll, still equipped")
		sameAsSaved(profile, data, "after 30 days offline")
		T.eq(snap.coins, data.coins, "snapshot.coins on join: no retroactive income at the new rates")
		slotsMigrated(w, profile, data, "migrated", 2)
		T.eq(profile.pendingCatch, nil, "no pending catch")
		T.eq(snap.gym.needed, X.needed[40], "the level-40 threshold is the new one (Python)")
		T.ok(snap.gym.needed >= 120 + 80 * 39 and data.gym.xp < snap.gym.needed, "which is not below the old one: the raw XP still fits")
		T.eq(snap.station.level, 6, "snapshot: bar 6")
		T.eq(snap.cosmic.stage, 2, "snapshot: Cosmic rank 2")
		T.eq(profile.paid.cosmic.s1, "5" .. string.rep("0", 37), "paid history: rank 1 at the OLD price ($50Ud), untouched")
		T.eq(profile.paid.cosmic.s2, "2" .. string.rep("0", 39), "paid history: rank 2 at the OLD price ($2Dd), untouched")
		T.eq(snap.cosmic.next and snap.cosmic.next.price, X.cosmic[3][2], "the next rank costs the NEW price")
		T.eq(w.count("Notice", p, "Bought"), 0, "no purchase notice on join (no second grant)")
		T.eq(w.count("Notice", p, "Granted"), 0, "no grant on join")
		-- income starts at the load: 10 s of the new tank rate, nothing more
		local B = w.Cash.BigCash
		local a = w.snap(p)
		w.wait(10)
		local b = w.snap(p)
		local elapsed = ms(b.serverTime) - ms(a.serverTime)
		local okSettle, wantCoins, wantMilli = pcall(w.Cash.settle, a.coins, a.rate, elapsed, a.milli)
		T.ok(okSettle and b.coins == wantCoins and b.milli == wantMilli, "10 s online earn 10 s of the tank rate")
		local sum = "0"
		for i, slot in ipairs(profile.slots) do
			if slot then
				sum = B.add(sum, K.expectRate(R, slot.speciesId, slot.size, slot.mutation, 2, 100, nil))
			end
		end
		T.eq(a.rate, sum, "the tank rate is the sum of the migrated copies at the new table (Python)")
		-- stored again as version 6, with the old document kept as a backup
		T.eq(w.Store.save(41), true, "saved")
		local doc = backend.docs.u_41
		T.eq(doc.version, 6, "stored as version 6")
		T.eq(doc.data.schema, 6, "stored profile.schema 6")
		T.ok(doc.data.bait.version == 2 and doc.data.bait.owned.kelp_roll == true and doc.data.bait.stock == nil, "stored bag: permanent ownership, no stock")
		T.eq(doc.data.slots[2].tierName, "Secret", "stored slot: the Sovereign's historical rarity as its label")
		T.eq(doc.data.slots[2].yieldPct, 100, "stored slot yieldPct 100")
		T.eq(doc.data.slots[2].catchMeters, nil, "stored slot without catchMeters")
		T.ok(type(doc.backup) == "table" and doc.backup.version == 4, "the version-4 document is kept as `backup` (rollback)", "backup: " .. K.show(type(doc.backup) == "table" and doc.backup.version or doc.backup))
		-- a second load does not migrate again
		w.leave(p)
		local again = copy(backend.docs.u_41)
		local leftAt = w.time
		w.close()
		local w2 = load(again, leftAt + 5)
		local p2 = w2.join(41)
		local profile2 = w2.LiftService.getProfile(p2)
		if T.ok(profile2 ~= nil, "the migrated save loads again") then
			sameAsSaved(profile2, again.data, "second load")
			for i, slot in ipairs(profile2.slots) do
				if slot then
					T.eq(slot.yieldPct, 100, "second load: slot " .. i .. " yieldPct still 100")
				end
			end
		end
	end)

	T.case("M2 a schema-4 save with a PENDING catch (stored by the old 100x slam): the pending catch gets yieldPct 100 and no landing; it is settled once", function()
		local o = theOldSave()
		local data = o.crash.data
		T.ok(type(data.pendingCatch) == "table" and data.pendingCatch.yieldPct == nil, "the old document holds a pending catch without a yield")
		local w, backend = load(o.crash, o.crashAt + 86400)
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		if not T.ok(profile ~= nil and w.last("Snapshot", p) ~= nil and w.last("Snapshot", p).saved == true, "the save loads", "warnings: " .. table.concat(w.warnings, " | ")) then
			return
		end
		-- the pending catch: still pending with yield 100, or already settled into a free slot with yield 100
		local uid = data.pendingCatch.uid
		local holder, where = nil, nil
		if type(profile.pendingCatch) == "table" then
			holder, where = profile.pendingCatch, "pendingCatch"
		end
		local seen = 0
		for i, slot in ipairs(profile.slots) do
			if slot and slot.uid == uid then
				holder, where = slot, "slot " .. i
				seen += 1
			end
		end
		if type(profile.pendingCatch) == "table" and profile.pendingCatch.uid == uid then
			seen += 1
		end
		T.eq(seen, 1, "the pending specimen (uid " .. tostring(uid) .. ") exists exactly once after the load")
		if T.ok(holder ~= nil, "the pending specimen was kept") then
			T.eq(holder.yieldPct, 100, where .. ": yieldPct 100 (no roll)")
			T.eq(holder.catchMeters, nil, where .. ": catchMeters nil")
			T.eq(holder.size, data.pendingCatch.size, where .. ": size as saved")
			T.eq(holder.mutation, data.pendingCatch.mutation, where .. ": mutation as saved")
			T.eq(holder.speciesId, data.pendingCatch.speciesId, where .. ": species as saved")
		end
		T.eq(profile.coins, data.coins, "the wallet is exactly the saved one (a free slot took the catch: no payout)")
		T.eq(profile.LuckyShop.charges, data.LuckyShop.charges, "the charges are as stored (2): the slam is not paid twice")
		T.eq(profile.catches, data.catches, "the catch is counted once")
		slotsMigrated(w, profile, data, "crash save", 2, uid)
	end)

	T.case("M3 malformed saved specimens fail validation separately and are reported, never silently replaced (decision 6)", function()
		local o = theOldSave()
		local bads = {
			{ name = "a yield that is not on the table (123)", edit = function(d) d.slots[1].yieldPct = 123 end, slot = 1, field = "yieldPct", value = 123 },
			{ name = "a landing outside the species' biome (Koi at 77777 m)", edit = function(d) d.slots[1].catchMeters = 77777 end, slot = 1, field = "catchMeters", value = 77777 },
			{ name = "a fractional landing", edit = function(d) d.slots[3].catchMeters = 150000.5 end, slot = 3, field = "catchMeters", value = 150000.5 },
			{ name = "a yield of the wrong type", edit = function(d) d.slots[2].yieldPct = "400" end, slot = 2, field = "yieldPct", value = "400" },
		}
		for _, bad in ipairs(bads) do
			-- start from a document the candidate server itself wrote (version 6), then damage one record
			local w0, backend0 = load(o.left, o.leftAt + 60)
			local p0 = w0.join(41)
			local good = nil
			if w0.LiftService.getProfile(p0) then
				w0.leave(p0)
				good = copy(backend0.docs.u_41)
			end
			local at0 = w0.time
			w0.close()
			if not T.ok(good ~= nil and good.version == 6, bad.name .. ": a version-6 document to damage") then
				break
			end
			local wantCoins = good.data.coins
			bad.edit(good.data)
			local w, backend = load(good, at0 + 60)
			local p = w.join(41)
			local profile = w.LiftService.getProfile(p)
			local reported = #w.warnings > 0 or w.count("Notice", p, "SaveWarning") > 0
			local slot = profile and profile.slots[bad.slot] or nil
			local silently = profile ~= nil and type(slot) == "table" and slot[bad.field] ~= bad.value and not reported
			T.ok(not silently, bad.name .. ": NOT silently replaced by a valid value", "slot " .. bad.slot .. "." .. bad.field .. " became " .. K.show(slot and slot[bad.field]) .. " with no warning and no notice")
			T.ok(reported, bad.name .. ": reported (a Store warning or Notice SaveWarning)", "warnings: " .. #w.warnings .. ", SaveWarning notices: " .. w.count("Notice", p, "SaveWarning"))
			-- whatever the server does with this session, the stored record must not be overwritten by a repaired one
			if profile then
				pcall(w.Store.save, 41)
				w.leave(p)
			end
			local stored = backend.docs.u_41
			local kept = stored and stored.data and stored.data.slots and stored.data.slots[bad.slot]
			local inBackup = false
			if type(stored) == "table" then
				local text = H.JSON.encode(stored)
				inBackup = string.find(text, H.JSON.encode(bad.value), 1, true) ~= nil
			end
			T.ok((type(kept) == "table" and kept[bad.field] == bad.value) or inBackup, bad.name .. ": the stored document still holds the damaged value (the record itself or a kept copy)", "stored slot " .. bad.slot .. "." .. bad.field .. " = " .. K.show(type(kept) == "table" and kept[bad.field] or kept))
			T.note("M3 " .. bad.name .. ": session " .. (profile and "started" or "refused") .. "; warnings = " .. #w.warnings .. (w.warnings[1] and (" (" .. string.sub(w.warnings[1], 1, 160) .. ")") or "") .. "; live slot " .. bad.slot .. "." .. bad.field .. " = " .. K.show(slot and slot[bad.field]) .. "; saveMode " .. tostring(w.last("Snapshot", p) and w.last("Snapshot", p).saveMode))
			w.close()
			task.wait()
		end
	end)

	T.case("M4 100x slam on a live server with a data store: store down = nothing rolled or spent; one commit = one catch, one charge, one stored yield; a repeated Release does nothing; a write whose answer was lost is folded in once with the SAME yield", function()
		local w = K.open(ctx, { isStudio = false, store = "memory" })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		T.eq(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.slam_3.id, PurchaseId = "v12-1" }), GRANTED, "three 100x charges through the receipt handler")
		T.eq(profile.LuckyShop.charges, 3, "3 charges")
		-- the store is down
		local catches, results = profile.catches, w.count("Result", p)
		w.backend.fail = "before"
		w.fire("Begin", p, 2, { boosted = true })
		w.fire("Release", p, 2, 100, false)
		task.wait(1.3)
		w.backend.fail = nil
		T.eq(w.denied(p), "SaveFailed", "store down: the slam is refused")
		T.eq(profile.LuckyShop.charges, 3, "store down: no charge spent")
		T.eq(profile.catches, catches, "store down: no catch")
		T.eq(profile.pendingCatch, nil, "store down: nothing pending")
		T.eq(w.count("Result", p), results, "store down: no Result")
		-- one good slam (the harness's stand-in for the server's yield stream: the next ticket is 4801 = 130 %)
		w.yieldTickets = { 4801 }
		w.fire("Begin", p, 3, { boosted = true })
		w.fire("Release", p, 3, 100, false)
		local slam = w.last("Result", p)
		if not T.ok(slam ~= nil and slam.seq == 3 and slam.boosted == true, "a 100x slam with the store up", "Denied " .. tostring(w.denied(p))) then
			return
		end
		local doc = w.backend.docs.u_41
		T.eq(doc.data.LuckyShop.charges, 2, "stored: one charge spent")
		T.ok(VALID[slam.yieldPct] == true, "the Result carries a valid yieldPct", K.show(slam.yieldPct))
		if type(w.yieldTickets) == "table" and #w.yieldTickets == 0 then
			T.eq(slam.yieldPct, 130, "the server's own ticket 4801 gives 130 %")
		end
		T.eq(doc.data.pendingCatch and doc.data.pendingCatch.yieldPct, slam.yieldPct, "stored in the same write: pendingCatch.yieldPct")
		T.eq(doc.data.pendingCatch and doc.data.pendingCatch.uid, slam.uid, "stored: pendingCatch.uid")
		T.eq(doc.data.pendingCatch and doc.data.pendingCatch.catchMeters, slam.catchMeters, "stored: pendingCatch.catchMeters")
		T.eq(profile.pendingCatch and profile.pendingCatch.yieldPct, slam.yieldPct, "live: the same yieldPct")
		T.eq(slam.rate, K.expectRate(R, slam.speciesId, slam.size, slam.mutation, 0, slam.yieldPct, slam.catchMeters), "Result.rate = Python rate of the stored record")
		results, catches = w.count("Result", p), profile.catches
		w.fire("Release", p, 3, 100, false)
		w.fire("Begin", p, 3, { boosted = true })
		T.eq(w.count("Result", p), results, "a repeated Release / Begin: no second Result")
		T.eq(profile.LuckyShop.charges, 2, "no second charge")
		T.eq(profile.catches, catches, "no second catch")
		w.decide(p, "Dock", 2)
		T.eq(profile.slots[2] and profile.slots[2].yieldPct, slam.yieldPct, "docked: the slot keeps the yield")
		T.eq(w.snap(p).slots[2].rate, slam.rate, "docked: the slot earns the Result's rate")
		-- the write lands, the answer is lost, the store cannot be read
		w.backend.fail = "after"
		w.backend.failRead = true
		catches = profile.catches
		w.yieldTickets = { 9801 }
		w.fire("Begin", p, 4, { boosted = true })
		w.fire("Release", p, 4, 100, false)
		task.wait(1.3)
		w.backend.fail = nil
		w.backend.failRead = false
		T.eq(w.denied(p), "SaveFailed", "answer lost: refused for now")
		doc = w.backend.docs.u_41
		T.eq(doc.data.LuckyShop.charges, 1, "answer lost: the store has the debit")
		local lost = doc.data.pendingCatch
		if not T.ok(type(lost) == "table" and VALID[lost.yieldPct] == true, "answer lost: the store has the catch with its yield", K.show(lost and lost.yieldPct)) then
			return
		end
		T.eq(profile.LuckyShop.charges, 2, "the live profile does not know yet")
		local fixed = type(w.yieldTickets) == "table" and #w.yieldTickets == 0
		if fixed then
			T.eq(lost.yieldPct, 400, "the lost slam's ticket 9801 gave 400 %, stored")
		end
		-- a retry before any other write: refused or folded in, never a second debit for the lost slam
		w.fire("Begin", p, 5, { boosted = true })
		w.fire("Release", p, 5, 100, false)
		task.wait(1.3)
		local retry = w.last("Result", p)
		local retried = retry ~= nil and retry.seq == 5
		if not retried then
			T.note("M4: after a 100x write whose answer was lost, the next 100x slam is refused (Denied " .. tostring(w.denied(p)) .. ") until another save has reconciled the profile; the pre-economy server (PreEconomyBackup) behaves the same")
			T.eq(profile.LuckyShop.charges, 2, "refused retry: no charge spent on the live profile")
			T.eq(w.backend.docs.u_41.data.LuckyShop.charges, 1, "refused retry: the store still holds exactly one debit for the lost slam")
			T.eq(w.Store.save(41), true, "the next save reconciles")
		end
		-- folded in: once
		T.eq(profile.LuckyShop.charges, retried and 0 or 1, "the lost slam's charge is debited exactly once")
		T.eq(profile.catches, catches + (retried and 2 or 1), "the lost slam's catch is counted exactly once")
		local seen, holder = 0, nil
		for _, slot in ipairs(profile.slots) do
			if slot and slot.speciesId == lost.speciesId and slot.size == lost.size and slot.mutation == lost.mutation and slot.yieldPct == lost.yieldPct and slot ~= profile.slots[2] then
				seen += 1
				holder = slot
			end
		end
		T.eq(seen, 1, "the folded specimen is in the tank exactly once, with the stored species / size / mutation / yield (no second roll)")
		if holder then
			T.eq(holder.catchMeters, lost.catchMeters, "and its stored landing")
			if holder.paid ~= true then
				T.note("M4: a 100x catch that is folded in after a lost acknowledgment sits in the tank WITHOUT its `paid` mark (a 100x catch docked normally has paid = true). The pre-economy server does the same (PreEconomyBackup: same script, same result) - not new in phase 12, but the kit says 'preserve paid-derived status'.")
			end
		end
		if retried then
			w.decide(p, "Release")
		else
			w.fire("Begin", p, 6, { boosted = true })
			w.fire("Release", p, 6, 100, false)
			local third = w.last("Result", p)
			if T.ok(third ~= nil and third.seq == 6, "after the reconcile the next 100x slam goes through", "Denied " .. tostring(w.denied(p))) then
				T.eq(profile.LuckyShop.charges, 0, "3 charges, 3 committed slams: 0 left")
				T.eq(w.backend.docs.u_41.data.LuckyShop.charges, 0, "stored: 0 left")
				T.eq(profile.catches, catches + 2, "one more catch")
				w.decide(p, "Release")
			end
		end
		-- every uid in the tank is unique
		local uids, dup = {}, false
		for _, slot in ipairs(profile.slots) do
			if slot then
				dup = dup or uids[slot.uid] == true
				uids[slot.uid] = true
			end
		end
		T.ok(not dup, "no uid sits in two slots")
	end)

	T.case("M5 earnings and a failing data store: a save that fails, and a save whose answer is lost, never pay an interval twice; leave and rejoin keep the exact wallet", function()
		local w = K.open(ctx, { isStudio = false, store = "memory" })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		local rate = tonumber(w.snap(p).rate)
		T.ok(rate ~= nil and rate >= 1 and rate <= 4, "one Koi earns $1..4/s here", K.show(rate))
		local a = w.snap(p)
		w.wait(10)
		w.backend.fail = "before"
		T.ok(w.Store.save(41) ~= true, "a save with the store down fails")
		w.backend.fail = nil
		w.wait(10)
		w.backend.fail = "after"
		pcall(w.Store.save, 41)
		w.backend.fail = nil
		w.wait(10)
		T.eq(w.Store.save(41), true, "the next save works")
		local b = w.snap(p)
		T.eq(K.milli(b) - K.milli(a), rate * (ms(b.serverTime) - ms(a.serverTime)), "30 s with a failed and a half-failed save earn exactly 30 s of the rate")
		w.wait(7)
		w.leave(p)
		local doc = w.backend.docs.u_41
		local leaveMilli = tonumber(doc.data.coins) * 1000 + doc.data.milli
		T.ok(leaveMilli - K.milli(b) <= rate * 7200 and leaveMilli - K.milli(b) >= rate * 6900, "leaving settles about 7 s more, once", "stored " .. leaveMilli .. " vs " .. K.milli(b))
		local backend, leftAt = w.backend, w.time
		w.close()
		local w2 = K.open(ctx, { isStudio = false, backend = backend, jobId = "job-2" })
		w2.time = leftAt + 3600
		local p2 = w2.join(41)
		local back = w2.last("Snapshot", p2)
		T.eq(back and K.milli(back), leaveMilli, "an hour later on another server: the wallet is exactly the stored one")
		T.eq(back and back.rate, tostring(rate), "and the Koi earns the same rate")
	end)

	T.case("M6 (phase 17) a permanent bait on a live server with a data store: the purchase is ONE atomic save (debit + ownership + selection); a store that is down sells nothing; a baited slam spends nothing, needs no write of its own and its catch is saved with the profile", function()
		local w = K.open(ctx, { isStudio = false, store = "memory" })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		local price = X.bait[1][5]
		K.sellAll(w, p)
		T.ok(w.Profile.setCoins(profile, w.time, price), "exactly the price of Bread Bite in the wallet")
		w.backend.fail = "before"
		local down, why = w.market(p, "buy", "bread_bite", price)
		w.backend.fail = nil
		T.ok(down == nil and why == "Reconcile", "store down: the purchase is refused (Reconcile)", tostring(why))
		T.ok(profile.coins == price and profile.bait.owned.bread_bite == nil and profile.bait.equipped == nil, "store down: nothing debited, nothing owned")
		T.eq(w.count("Notice", p, "Bought"), 0, "store down: no Bought notice")
		local state, why2 = w.market(p, "buy", "bread_bite", price)
		T.ok(state ~= nil and state.owned.bread_bite == true and state.equipped == "bread_bite" and state.cash == "0", "store up: one tap buys and equips", tostring(why2))
		local doc = w.backend.docs.u_41
		T.ok(doc.data.coins == "0" and doc.data.bait.owned.bread_bite == true and doc.data.bait.equipped == "bread_bite" and doc.data.bait.stock == nil, "debit, ownership and selection are stored together", K.show(doc.data.coins))
		T.eq(w.count("Notice", p, "Bought"), 1, "one Bought notice")
		local again = w.market(p, "buy", "bread_bite", price)
		T.ok(again ~= nil and again.cash == "0" and profile.coins == "0", "a second tap debits nothing")
		-- the baited slam: nothing is debited, so it is not a data-store write of its own
		w.backend.fail = "before"
		w.U = 0.5
		w.yieldTickets = { 7201 }
		local r = w.lift(p, 2, 0.5)
		w.backend.fail = nil
		if T.ok(r ~= nil and r.seq == 2 and r.baitId == "bread_bite", "a baited slam lands whatever the store does (it spends nothing)", "Denied " .. tostring(w.denied(p))) then
			T.eq(r.luck, 3, "its luck: 2 + 1")
			if type(w.yieldTickets) == "table" and #w.yieldTickets == 0 then
				T.eq(r.yieldPct, 175, "the server's own ticket 7201 gives 175 %")
			end
			T.ok(VALID[r.yieldPct] == true, "the Result carries a valid yieldPct", K.show(r.yieldPct))
			T.ok(profile.bait.equipped == "bread_bite" and profile.bait.owned.bread_bite == true and profile.bait.stock == nil, "the bait is still owned and equipped")
			T.eq(profile.pendingCatch and profile.pendingCatch.yieldPct, r.yieldPct, "the pending copy carries the Result's yield")
			T.eq(r.rate, K.expectRate(R, r.speciesId, r.size, r.mutation, 0, r.yieldPct, r.catchMeters), "Result.rate = Python rate of the committed record")
			local results = w.count("Result", p)
			w.fire("Release", p, 2, 550, false)
			T.eq(w.count("Result", p), results, "a repeated Release gives no second Result")
			w.decide(p, "Dock", 2)
			T.eq(w.Store.save(41), true, "saved")
			doc = w.backend.docs.u_41
			local slot = doc.data.slots[2]
			T.ok(type(slot) == "table" and slot.yieldPct == r.yieldPct and slot.tierName == r.tierName and slot.catchMeters == r.catchMeters and slot.size == r.size and slot.mutation == r.mutation and slot.paid == true, "the stored copy carries the Result's yield, rarity, landing, size and mutation (paid-derived)")
			T.ok(doc.data.bait.equipped == "bread_bite" and doc.data.bait.owned.bread_bite == true, "stored: the bait is still equipped")
		end
	end)
end
