--!nonstrict
-- SERVER22 working tool (Edit mode only, NOT part of the game): the integration cases of phase 22
-- (personal records, the featured animal, the Showcase remote, the plot plaque, the activity
-- attributes other players see). A child of ZCases: ZCases calls the function below with its
-- `cases` table and its helpers.
--   120  records on every route (gift, manual, Perfect, AUTO, 100x, baited): an independent model of
--        the records (CreatureSizing for the length, Result.rate, catchMeters, tier 6, the catch log)
--        against Result.newRecords / records / recordsBefore / biomeCompleted and snapshot.records;
--        duplicates that beat a record, ties that do not, firstSecret once, a biome completed once
--   121  biome completion with the expansion: 6 species (switch off), then the pool grows to 9 (switch
--        on): complete again at the 9th; with the switch on from the start only at the 9th
--   122  old saves: back-filled once from the tank / pending catch / log, never rerolling (traits
--        unchanged), idempotent (a second back-fill, a save and a reload change nothing), uids moved
--        to the new numbering; through the Store: old document -> join -> saved with records -> rejoin
--   123  the featured animal: Showcase feature -> snapshot / tank row / exhibit attribute / builder;
--        cleared by sell, Replace, Swap, Studio reset; kept by a Release of another catch; a pending
--        copy cannot be featured; kept (remapped) across a rejoin
--   124  Showcase validation (every refusal reason), the rate limit (4, one more per 0.5 s, one
--        TooFast then silence), the favourite record on the plaque (builder call + pier attributes),
--        updated when that record is beaten, cleared with nil and when the player leaves
--   125  the activity attributes on every route for 1, 2, 3 and 4 players: Act / ActAt, LiftSeq /
--        SlamAt / SlamDepth, CatchAt, GymRep / GymLevel / SlamLevel; carry, respawn, cancel, refusal,
--        gym start / reps / stop / walk away, leave; written only on change; nothing private; the
--        other players' attributes never move; the charge released by its own timer (real seconds)
--   126  Profile.noteCatch alone: ties, strictly greater, visual length (never the income size
--        factor), yield / income without length, firstSecret once, money and copies untouched
return function(cases, h)
	local open, ready = h.open, h.ready
	local NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
	local SIZE_U = { Standard = 0.5, Large = 0.9, Giant = 0.98, Colossal = 0.9995 }
	local ALLOWED = {
		Lot = true, MiniBuddy = true, MiniBuddyCreature = true, LiftTrail = true, -- phases 5 .. 18
		Act = true, ActAt = true, LiftSeq = true, SlamAt = true, SlamDepth = true, CatchAt = true, GymRep = true, GymLevel = true, SlamLevel = true, -- phase 22
	}
	local T0 = 50000 -- the harness' server time = 50000 + w.time
	local AT0 = 1765000000 -- a record's `at` = AT0 + floor(w.time)

	local function sizing()
		return require(game:GetService("ReplicatedStorage").Ocean.CreatureSizing:Clone())
	end

	-- Begin, hold, Release; the Result of THIS seq (nil when none)
	local function slam(w, p, seq, options, hold)
		hold = hold or 0.5
		if options then
			w.fire("Begin", p, seq, options)
		else
			w.fire("Begin", p, seq)
		end
		w.wait(hold)
		w.fire("Release", p, seq, hold * 1000 + 50, false)
		local result = w.last("Result", p)
		return result ~= nil and result.seq == seq and result or nil
	end

	-- the decision after the reveal time
	local function decide(w, p, result, choice, slot, uid)
		w.wait(30)
		w.fire("Decision", p, result.catchId, choice, slot, uid)
	end

	local function list(t)
		return table.concat(t or {}, ",")
	end

	-- AN INDEPENDENT MODEL of the records, fed with every Result in order
	local function newModel()
		return { log = {}, biomes = {} }
	end
	local function feed(w, Sz, m, r)
		local B = w.Cash.BigCash
		local listed, before = {}, {}
		local length = Sz.span(r.speciesId, r.size, r.tierName)
		if m.largest == nil then
			m.largest = { length = length, uid = r.uid }
		elseif length > m.largest.length + 1e-9 then
			before.largest = m.largest.length
			m.largest = { length = length, uid = r.uid }
			table.insert(listed, "largest")
		end
		if r.rate ~= "0" then
			if m.richest == nil then
				m.richest = { rate = r.rate, uid = r.uid }
			elseif B.compare(r.rate, m.richest.rate) > 0 then
				before.richest = m.richest.rate
				m.richest = { rate = r.rate, uid = r.uid }
				table.insert(listed, "richest")
			end
		end
		if type(r.catchMeters) == "number" then
			if m.deepest == nil then
				m.deepest = { meters = r.catchMeters, uid = r.uid }
			elseif r.catchMeters > m.deepest.meters then
				before.deepest = m.deepest.meters
				m.deepest = { meters = r.catchMeters, uid = r.uid }
				table.insert(listed, "deepest")
			end
		end
		if r.tier == 6 and m.secret == nil then
			m.secret = r.uid
			table.insert(listed, "firstSecret")
		end
		local first = m.log[r.speciesId] == nil
		m.log[r.speciesId] = (m.log[r.speciesId] or 0) + 1
		m.completed = nil
		if first then
			local stage = w.Cash.stageOf(r.speciesId)
			local pool = w.Config.poolOf(w.Config.tuning.zones[stage].id)
			local all = true
			for _, rec in ipairs(pool) do
				if m.log[rec.id] == nil then
					all = false
				end
			end
			if all then
				m.biomes[stage] = true
				m.completed = stage
				table.insert(listed, "biome")
			end
		end
		return listed, before
	end
	local function checkAgainst(t, r, m, listed, before, label, atFrom, atTo)
		t.equal(list(r.newRecords), list(listed), label .. ": newRecords")
		t.check(r.newRecords == nil or #r.newRecords > 0, label .. ": never an empty list")
		local rec = r.records
		t.check(type(rec) == "table" and type(rec.biomes) == "table" and #rec.biomes == 22, label .. ": Result.records with 22 biomes (phase 28)")
		t.near(rec.largest.length, m.largest.length, label .. ": largest length", 1e-9)
		t.equal(rec.largest.uid, m.largest.uid, label .. ": largest uid")
		t.equal(rec.richest.rate, m.richest.rate, label .. ": richest rate")
		t.equal(rec.richest.uid, m.richest.uid, label .. ": richest uid")
		if m.deepest then
			t.equal(rec.deepest.meters, m.deepest.meters, label .. ": deepest meters")
			t.equal(rec.deepest.uid, m.deepest.uid, label .. ": deepest uid")
		end
		t.equal(rec.firstSecret and rec.firstSecret.uid or nil, m.secret, label .. ": firstSecret")
		for stage = 1, 22 do
			t.equal(rec.biomes[stage], m.biomes[stage] == true, label .. ": biome " .. stage)
		end
		t.equal(r.biomeCompleted, m.completed, label .. ": biomeCompleted")
		if next(before) == nil then
			t.check(r.recordsBefore == nil, label .. ": no recordsBefore")
		else
			t.check(type(r.recordsBefore) == "table", label .. ": recordsBefore")
			if before.largest then
				t.near(r.recordsBefore.largest.length, before.largest, label .. ": the beaten length", 1e-9)
			end
			if before.richest then
				t.equal(r.recordsBefore.richest.rate, before.richest, label .. ": the beaten rate")
			end
			if before.deepest then
				t.equal(r.recordsBefore.deepest.meters, before.deepest, label .. ": the beaten depth")
			end
		end
		-- the entries this catch wrote carry its traits and the moment
		for _, key in ipairs(listed) do
			if key ~= "biome" then
				local e = rec[key]
				t.check(e.uid == r.uid and e.speciesId == r.speciesId and e.tier == r.tier and e.tierName == r.tierName and e.size == r.size and e.mutation == r.mutation, label .. ": " .. key .. " is this copy")
				t.check(type(e.at) == "number" and e.at >= AT0 + math.floor(atFrom) and e.at <= AT0 + math.floor(atTo) and e.backfilled == nil, label .. ": " .. key .. ".at")
			end
		end
	end

	cases["120 phase 22: records on every route (the gift, manual, Perfect, AUTO, 100x, baited): Result.newRecords / records / recordsBefore / biomeCompleted and snapshot.records against an independent model; duplicates that beat a record, ties that do not, firstSecret once, the Shallows completed once, the visual length from CreatureSizing"] = function(t)
		local w = open(t, { store = "memory", pier = true, expansion = false }) -- the plan counts six Shallows species (121 covers nine)
		local Sz = sizing()
		local p = w.join(41)
		local m = newModel()
		local function step(r, label, from)
			t.check(r ~= nil, label .. ": a Result")
			local listed, before = feed(w, Sz, m, r)
			checkAgainst(t, r, m, listed, before, label, from, w.time)
			local snap = w.last("Snapshot", p)
			t.check(snap.records ~= nil and snap.records.largest.uid == r.records.largest.uid and snap.records.richest.rate == r.records.richest.rate, label .. ": snapshot.records = Result.records")
			return listed
		end
		local from = w.time
		local gift = w.lift(p, 1, 0.5)
		local listed = step(gift, "the gift", from)
		t.equal(gift.newRecords, nil, "the gift beats nothing: newRecords nil")
		t.check(gift.records.largest ~= nil and gift.records.richest ~= nil and gift.records.deepest ~= nil, "the gift fills largest / richest / deepest silently")
		t.near(gift.records.largest.length, Sz.span(gift.speciesId, gift.size, gift.tierName), "the gift's visual length", 1e-12)
		decide(w, p, gift, "Dock", 1)
		w.fire("Preview", p, "pass", "sweep", true)
		w.fire("Preview", p, "charges", 50)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 1 })
		local profile = w.LiftService.getProfile(p)
		local plan = {
			-- route, options, hold, baited, species ticket, rarity, size, strength (nil = keep)
			{ "manual", nil, 0.5, false, 1, 1, "Standard" }, -- the Koi again: a duplicate, ties
			{ "Perfect", nil, 1.0, false, 1, 1, "Large" }, -- a duplicate that beats the length
			{ "AUTO", { auto = true }, 0.5, false, 1, 1, "Large" }, -- the same copy again: a tie
			{ "100x", { boosted = true }, 0.5, false, 6, 2, "Standard" }, -- a bigger species
			{ "baited", nil, 0.5, true, 2, 6, "Colossal" }, -- the first Secret
			{ "100x", { boosted = true }, 0.5, false, 2, 6, "Colossal" }, -- a second Secret: no firstSecret, ties
			{ "manual", nil, 0.5, false, 3, 1, "Standard", 100 }, -- deeper: Kelp Forest
			{ "AUTO", { auto = true }, 0.5, false, 3, 1, "Standard", 3 }, -- back to the Shallows
			{ "baited", nil, 0.5, true, 4, 3, "Giant" },
			{ "Perfect", nil, 1.0, false, 5, 1, "Standard" }, -- the sixth species of the Shallows: "biome"
			{ "manual", nil, 0.5, false, 5, 1, "Standard" }, -- a duplicate: no biome again
			{ "100x", { boosted = true }, 0.5, false, 6, 5, "Colossal" }, -- a duplicate beating length and income
		}
		local seq = 1
		local seen = {}
		for i, row in ipairs(plan) do
			if row[8] then
				w.fire("Preview", p, "strength", row[8])
			end
			profile.bait.equipped = row[4] and "bread_bite" or nil
			w.S, w.R = row[5], row[6]
			w.variants = { SIZE_U[row[7]], 0.5 }
			seq += 1
			local start = w.time
			local r = slam(w, p, seq, row[2], row[3])
			local label = string.format("lift %d (%s %s %s)", i, row[1], row[7], NAMES[row[6]])
			t.check(r ~= nil and r.size == row[7] and r.tier == row[6], label .. ": the planned catch")
			if row[4] then
				t.equal(r.baitId, "bread_bite", label .. ": baited")
			end
			local got = step(r, label, start)
			for _, key in ipairs(got) do
				seen[key] = (seen[key] or 0) + 1
			end
			decide(w, p, r, "Release")
		end
		t.check(seen.largest and seen.largest >= 2 and seen.richest and seen.deepest and seen.firstSecret == 1 and seen.biome == 1, "the plan set every kind of record: " .. list((function() local k = {} for key, n in pairs(seen) do table.insert(k, key .. "=" .. n) end table.sort(k) return k end)()))
		local snap = w.snap(p)
		t.check(snap.records.biomes[1] == true and snap.records.firstSecret.tier == 6, "the Shallows complete, the first Secret kept")
		w.close()
	end

	cases["121 phase 22: a biome is complete when every species of its CURRENT pool was caught: six with the switch off (\"biome\" at the sixth), the pool grows to nine when it is switched on (complete again at the ninth, biomes stays true meanwhile), and with the switch on from the start only at the ninth"] = function(t)
		local Sz = sizing()
		-- off, then on
		do
			local w = open(t, { expansion = false })
			local p = w.join(41)
			local m = newModel()
			local gift = w.lift(p, 1, 0.5)
			feed(w, Sz, m, gift)
			decide(w, p, gift, "Dock", 1)
			local seq = 1
			local function catch(S, label)
				seq += 1
				w.S, w.R = S, 1
				local r = slam(w, p, seq, nil, 0.5)
				local listed, before = feed(w, Sz, m, r)
				checkAgainst(t, r, m, listed, before, label, w.time - 1, w.time)
				decide(w, p, r, "Release")
				return r
			end
			for S = 2, 5 do
				t.equal(catch(S, "off, species " .. S).biomeCompleted, nil, "off: not complete before the sixth")
			end
			local sixth = catch(6, "off, species 6")
			t.equal(sixth.biomeCompleted, 1, "off: complete at the sixth")
			t.check(table.find(sixth.newRecords, "biome") ~= nil, "off: \"biome\" listed")
			w.sandboxFolder:SetAttribute("ExpansionEnabled", true)
			for S = 7, 8 do
				local r = catch(S, "on, species " .. S)
				t.check(r.biomeCompleted == nil and r.records.biomes[1] == true, "on: species " .. S .. " does not complete the nine, the Shallows stay complete")
			end
			t.equal(catch(9, "on, species 9").biomeCompleted, 1, "on: complete again at the ninth")
			w.sandboxFolder:SetAttribute("ExpansionEnabled", false)
			t.equal(catch(1, "off again, a duplicate").biomeCompleted, nil, "a duplicate completes nothing")
			w.close()
		end
		-- on from the start
		do
			local w = open(t, { expansion = true })
			local p = w.join(42)
			local m = newModel()
			local gift = w.lift(p, 1, 0.5)
			feed(w, Sz, m, gift)
			decide(w, p, gift, "Dock", 1)
			local seq = 1
			for S = 2, 9 do
				seq += 1
				w.S, w.R = S, 1
				local r = slam(w, p, seq, nil, 0.5)
				local listed, before = feed(w, Sz, m, r)
				checkAgainst(t, r, m, listed, before, "on, species " .. S, w.time - 1, w.time)
				t.equal(r.biomeCompleted, (S == 9) and 1 or nil, "on: complete only at the ninth (species " .. S .. ")")
				decide(w, p, r, "Release")
			end
			w.close()
		end
	end

	-- one value as text (keys sorted)
	local function canon(v)
		if type(v) == "table" then
			local keys = {}
			for k in pairs(v) do
				table.insert(keys, k)
			end
			table.sort(keys, function(a, b)
				return tostring(a) < tostring(b)
			end)
			local parts = {}
			for _, k in ipairs(keys) do
				table.insert(parts, tostring(k) .. "=" .. canon(v[k]))
			end
			return "{" .. table.concat(parts, ",") .. "}"
		elseif type(v) == "number" then
			return string.format("%.17g", v)
		end
		return tostring(v)
	end

	-- two records tables are the same (a length may differ by a JSON round trip's last digits)
	local function sameRecords(t, a, b, label)
		for _, key in ipairs({ "largest", "richest", "deepest", "firstSecret" }) do
			local x, y = a[key], b[key]
			if x == nil or y == nil then
				t.check(x == nil and y == nil, label .. ": " .. key .. " on both or neither")
			else
				local xl, yl = x.length, y.length
				local x2, y2 = table.clone(x), table.clone(y)
				x2.length, y2.length = nil, nil
				t.equal(canon(x2), canon(y2), label .. ": " .. key)
				if xl or yl then
					t.near(xl, yl, label .. ": " .. key .. ".length", 1e-9 * math.max(1, yl or 1))
				end
			end
		end
		t.equal(canon(a.biomes), canon(b.biomes), label .. ": biomes")
		t.equal(a.favourite, b.favourite, label .. ": favourite")
	end

	cases["122 phase 22: old saves are back-filled ONCE from what they hold (tank copies with their saved traits, the pending catch, the catch log), never rerolled; a second back-fill, a save and a reload change nothing; uids follow the new numbering; through the Store: an old document -> join -> snapshot.records -> saved with records -> rejoin"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local P, Sz, JSON = w.Profile, sizing(), t.H.JSON
		local TITAN, CAT, FOX, MARLIN, MEGA, SAW = "06-Pearlclaw-Titan", "13-Jade-Whiskercat", "02-Firefly-Clownfox", "05-Dawnbreaker-Marlin", "41-Gilded-Megalodon", "40-Thunder-Sawhorn"
		local old = P.new(0)
		local function put(i, id, extra, serial)
			local copy = P.previewCopy(id, extra)
			copy.catchSerial = serial
			t.check(P.dock(old, 0, i, id, copy), "dock " .. id)
		end
		put(1, TITAN, { size = "Giant", tier = "Rare", yieldPct = 400 })
		put(2, CAT, { tier = "Secret" }, 9)
		put(3, FOX, { tier = "Secret", size = "Large" }, 4) -- the lower serial: the FIRST Secret, in a later slot
		t.check(P.dock(old, 0, 4, MARLIN, { size = "Large", mutation = "Gilded" }), "a legacy copy (no version, no landing)")
		put(5, SAW, { tier = "Common" })
		local pending = P.previewCopy(MEGA, { size = "Colossal", tier = "Legendary" })
		pending.speciesId, pending.uid = MEGA, 77
		old.pendingCatch = pending
		for _, rec in ipairs(w.Config.poolOf(w.Config.tuning.zones[2].id)) do
			old.log[rec.id] = 2 -- the Coral Kingdom complete
		end
		old.log[w.Config.poolOf(w.Config.tuning.zones[1].id)[1].id] = 5 -- the Shallows not
		old.catches = 30
		old.records, old.recordsVersion, old.featured = nil, nil, nil -- a save from before phase 22
		local data = JSON.decode(JSON.encode(old))
		t.check(data.records == nil and data.recordsVersion == nil, "the old save has no records")

		local p1 = P.restore(data, 0)
		t.equal(p1.recordsVersion, 1, "back-filled: recordsVersion 1")
		-- traits as saved, never rerolled
		for i = 1, 5 do
			local a, b = data.slots[i], p1.slots[i]
			t.check(b.speciesId == a.speciesId and b.tierName == a.tierName and b.size == a.size and b.mutation == a.mutation and b.yieldPct == a.yieldPct and b.catchMeters == a.catchMeters, "slot " .. i .. ": the copy as saved")
		end
		local copies = { p1.slots[1], p1.slots[2], p1.slots[3], p1.slots[4], p1.slots[5], p1.pendingCatch }
		local bestLength, bestRate, bestMeters = nil, nil, nil
		for _, c in ipairs(copies) do
			local length = Sz.span(c.speciesId, c.size, c.tierName)
			if not bestLength or length > bestLength.length then
				bestLength = { length = length, uid = c.uid }
			end
			local rate = P.specimenRate(p1, c, c.speciesId)
			if not bestRate or w.Cash.BigCash.compare(rate, bestRate.rate) > 0 then
				bestRate = { rate = rate, uid = c.uid }
			end
			if c.catchMeters and (not bestMeters or c.catchMeters > bestMeters.meters) then
				bestMeters = { meters = c.catchMeters, uid = c.uid }
			end
		end
		local rec = p1.records
		t.check(rec.largest.uid == p1.pendingCatch.uid and rec.largest.speciesId == MEGA, "largest: the pending Colossal Legendary Megalodon")
		t.near(rec.largest.length, bestLength.length, "largest length", 1e-9)
		t.near(rec.largest.length, 76 * 1.6 * 1.27, "largest = 76 x 1.6 (Colossal, visual) x 1.27 (Legendary)", 1e-9)
		t.check(rec.richest.rate == bestRate.rate and rec.richest.uid == bestRate.uid, "richest: the best rate of the saved copies (" .. tostring(bestRate.rate) .. ")")
		t.check(rec.deepest.meters == bestMeters.meters and rec.deepest.uid == bestMeters.uid, "deepest: the deepest saved landing (" .. tostring(bestMeters.meters) .. " m)")
		t.check(rec.firstSecret.uid == p1.slots[3].uid and rec.firstSecret.speciesId == FOX, "firstSecret: the lower catchSerial (slot 3)")
		for _, key in ipairs({ "largest", "richest", "deepest", "firstSecret" }) do
			t.check(rec[key].backfilled == true and rec[key].at == nil, key .. ": backfilled, no moment")
		end
		for stage = 1, 22 do
			t.equal(rec.biomes[stage], stage == 2, "biome " .. stage .. " from the log")
		end
		t.equal(rec.favourite, nil, "no favourite")
		-- idempotent
		local before = canon(p1.records)
		t.equal(P.backfillRecords(p1), false, "a second back-fill does not run")
		t.equal(canon(p1.records), before, "nothing changed")
		local p2 = P.restore(JSON.decode(JSON.encode(p1)), 0)
		sameRecords(t, p2.records, p1.records, "a save and a reload (the same numbering)")
		t.equal(p2.recordsVersion, 1, "still version 1")
		-- the uids follow the copies when the numbering changes: slot 1 emptied, so every uid moves
		local p3data = JSON.decode(JSON.encode(p2))
		p3data.slots[1] = false
		local p3 = P.restore(p3data, 0)
		t.check(p3.records.largest.uid == p3.pendingCatch.uid, "largest: remapped to the pending catch's new uid")
		t.check(p3.records.firstSecret.uid == p3.slots[3].uid, "firstSecret: remapped to slot 3's new uid")
		t.check(p3.records.richest.uid ~= nil or p2.records.richest.uid == p2.slots[1].uid, "richest remapped (or gone with slot 1)")
		if p2.records.richest.uid == p2.slots[1].uid then
			t.equal(p3.records.richest.uid, nil, "the record of a copy that is gone keeps no uid")
			t.equal(p3.records.richest.rate, p2.records.richest.rate, "... but the record itself stays")
		end

		-- through the Store: an old document, a join, a save, a rejoin
		local p = ready(w, 41)
		local live = w.LiftService.getProfile(p)
		for i = 1, 5 do
			live.slots[i] = p1.slots[i] and table.clone(p1.slots[i]) or false
		end
		for id, n in pairs(old.log) do
			live.log[id] = n
		end
		w.leave(p)
		local function theDoc(backend)
			for k, d in pairs(backend.docs) do
				if type(d) == "table" and type(d.data) == "table" then
					return k, d
				end
			end
			return nil
		end
		local key, doc = theDoc(w.backend)
		t.check(type(doc) == "table" and type(doc.data) == "table" and doc.data.recordsVersion == 1, "the saved document carries recordsVersion")
		doc.data.records, doc.data.recordsVersion, doc.data.featured = nil, nil, nil -- make it a document from before phase 22
		local backend = w.backend
		w.close()
		local w2 = open(t, { store = "memory", backend = backend, pier = true })
		local q = w2.join(41)
		local snap = w2.last("Snapshot", q)
		t.check(snap.records.largest ~= nil and snap.records.largest.backfilled == true and snap.records.biomes[2] == true, "joined: snapshot.records back-filled")
		local first = snap.records
		w2.leave(q)
		local _, doc2 = theDoc(backend)
		t.check(doc2.data.recordsVersion == 1 and type(doc2.data.records) == "table" and doc2.data.records.largest ~= nil, "left: saved with the back-filled records")
		w2.close()
		local w3 = open(t, { store = "memory", backend = backend, pier = true })
		local r = w3.join(41)
		sameRecords(t, w3.last("Snapshot", r).records, first, "rejoined: the same records (no second back-fill)")
		w3.close()
		t.check(key ~= nil, "one document")
	end

	local function exhibitFeatured(w, lot, slot)
		return w.piers[lot].children.Exhibits.children["Exhibit" .. slot].attributes.Featured
	end
	local function lastCall(w, lot, method)
		local calls = w.lotCalls(lot, method)
		return calls[#calls]
	end

	cases["123 phase 22: the featured animal: Showcase feature -> snapshot.featured, the tank row, the exhibit attribute Featured, PierBuilder setFeatured; cleared by Tank sell, Decision Replace and Swap of its slot and a Studio reset; kept by the Release of another catch; a pending copy cannot be featured; kept (remapped) across a rejoin"] = function(t)
		local w = open(t, { store = "memory", pier = true })
		local p = ready(w, 41)
		local lot = p.attributes.Lot
		w.fire("Preview", p, "fill", "02-Firefly-Clownfox", { size = "Large" })
		local snap = w.snap(p)
		local function feature(slot)
			local uid = slot and w.snap(p).slots[slot].uid or nil
			w.clear()
			w.fire("Showcase", p, "feature", uid)
			local s = w.last("Snapshot", p)
			local notice = w.notice(p, "Featured")
			t.check(notice ~= nil and notice.uid == uid and notice.slot == slot, "Notice Featured { uid, slot } for slot " .. tostring(slot))
			t.equal(s.featured, uid, "snapshot.featured")
			for i, row in ipairs(s.slots) do
				if row then
					t.equal(row.featured, (i == slot) or nil, "row " .. i .. ".featured")
					t.equal(exhibitFeatured(w, lot, i), (i == slot) or nil, "exhibit " .. i .. " attribute Featured")
				end
			end
			local call = lastCall(w, lot, "setFeatured")
			t.check(call ~= nil and call.args[1] == slot and call.args[2] == uid, "PierBuilder setFeatured(" .. tostring(slot) .. ", uid)")
			return uid
		end
		local function cleared(label)
			local s = w.snap(p)
			t.equal(s.featured, nil, label .. ": snapshot.featured cleared")
			for i, row in ipairs(s.slots) do
				t.check(not row or row.featured == nil, label .. ": no row featured (" .. i .. ")")
				t.equal(exhibitFeatured(w, lot, i), nil, label .. ": no exhibit Featured (" .. i .. ")")
			end
			local call = lastCall(w, lot, "setFeatured")
			t.check(call.args[1] == nil and call.args[2] == nil, label .. ": setFeatured(nil, nil)")
			t.equal(w.LiftService.getProfile(p).featured, nil, label .. ": profile.featured")
		end
		-- sell
		local uid2 = feature(2)
		t.equal(w.notice(p, "Featured").speciesId, snap.slots[2].speciesId, "the notice names the species")
		w.fire("Tank", p, "sell", { slot = 2, uid = uid2 })
		cleared("sold")
		-- Replace
		local uid3 = feature(3)
		local seq = 1
		seq += 1
		local r = slam(w, p, seq)
		decide(w, p, r, "Replace", 3, uid3)
		t.check(w.snap(p).slots[3].uid == r.uid, "the catch replaced slot 3")
		cleared("replaced")
		-- Swap
		feature(4)
		seq += 1
		r = slam(w, p, seq)
		decide(w, p, r, "Swap", 4)
		cleared("swapped")
		-- the Release of ANOTHER catch keeps it; a pending copy cannot be featured
		local uid5 = feature(5)
		seq += 1
		r = slam(w, p, seq)
		w.clear()
		w.fire("Showcase", p, "feature", r.uid)
		local denied = w.notice(p, "Denied")
		t.check(denied and denied.reason == "NotInTank" and denied.action == "feature", "a pending copy: Denied NotInTank")
		t.equal(w.last("Snapshot", p).featured, uid5, "... and the featured one is still featured")
		decide(w, p, r, "Release")
		t.equal(w.snap(p).featured, uid5, "a Release of another catch: still featured")
		t.equal(exhibitFeatured(w, lot, 5), true, "... and its exhibit too")
		-- rejoin: the same copy, its new uid
		w.leave(p)
		local backend = w.backend
		w.close()
		local w2 = open(t, { store = "memory", backend = backend, pier = true })
		local q = w2.join(41)
		local s2 = w2.last("Snapshot", q)
		t.check(s2.featured ~= nil and s2.slots[5].featured == true and s2.featured == s2.slots[5].uid, "rejoined: slot 5 still featured (uid " .. tostring(s2.featured) .. ")")
		t.equal(w2.piers[q.attributes.Lot].children.Exhibits.children.Exhibit5.attributes.Featured, true, "rejoined: its exhibit attribute")
		-- none, then a Studio reset
		w = w2
		p = q
		lot = q.attributes.Lot
		feature(nil)
		cleared("feature nil")
		feature(6)
		w.fire("Preview", p, "reset")
		t.equal(w.snap(p).featured, nil, "a Studio reset clears it")
		t.equal(w.LiftService.getProfile(p).featured, nil, "... in the profile")
		w2.close()
	end

	cases["124 phase 22: Showcase validation (BadArguments, NotInTank, UnknownKey, NoRecord) with a Snapshot after every refusal; the rate limit (4 at once, one more every 0.5 s, ONE TooFast then silence); the favourite record on the plaque (setRecordPlaque on the player's own lot + pier attributes RecordKey / RecordTitle / RecordText / RecordSpecies / RecordTier), redrawn when that record is beaten, cleared with nil and when the player leaves"] = function(t)
		local w = open(t, { pier = true })
		local p = ready(w, 41)
		local q = ready(w, 42)
		local lot, other = p.attributes.Lot, q.attributes.Lot
		local function refusal(args, reason, action)
			w.wait(1) -- the bucket is full again
			w.clear()
			w.fire("Showcase", p, table.unpack(args, 1, args.n or #args))
			local denied = w.notice(p, "Denied")
			t.check(denied ~= nil and denied.reason == reason and denied.action == action, "Showcase(" .. tostring(args[1]) .. ", " .. tostring(args[2]) .. "): Denied " .. reason .. " (" .. tostring(denied and denied.reason) .. ")")
			t.equal(w.count("Snapshot", p), 1, "... then a Snapshot")
			t.equal(w.count("Notice", p, "Featured") + w.count("Notice", p, "Favourite"), 0, "... and nothing else")
		end
		refusal({ "bogus", 1 }, "BadArguments", "feature")
		refusal({ nil, n = 1 }, "BadArguments", "feature")
		refusal({ "feature", "1" }, "BadArguments", "feature")
		refusal({ "feature", 1.5 }, "BadArguments", "feature")
		refusal({ "feature", 0 }, "BadArguments", "feature")
		refusal({ "feature", 9999 }, "NotInTank", "feature")
		refusal({ "feature", w.snap(q).slots[1].uid + 1000 }, "NotInTank", "feature")
		refusal({ "favourite", 5 }, "BadArguments", "favourite")
		refusal({ "favourite", "nope" }, "UnknownKey", "favourite")
		refusal({ "favourite", "firstSecret" }, "NoRecord", "favourite")
		refusal({ "favourite", "biomes" }, "NoRecord", "favourite")
		t.equal(w.LiftService.getProfile(p).featured, nil, "no refusal changed the featured copy")
		t.equal(w.LiftService.getProfile(p).records.favourite, nil, "... or the favourite")

		-- the favourite on the plaque
		w.wait(5)
		w.clear()
		w.fire("Showcase", p, "favourite", "largest")
		local fav = w.notice(p, "Favourite")
		local snap = w.last("Snapshot", p)
		t.check(fav ~= nil and fav.key == "largest" and snap.records.favourite == "largest", "Notice Favourite { key = largest }, snapshot.records.favourite")
		local plaque = fav.plaque
		local largest = snap.records.largest
		local name = w.Config.species[largest.speciesId].name
		t.check(plaque.key == "largest" and plaque.title == "LARGEST CATCH" and plaque.speciesId == largest.speciesId and plaque.tier == largest.tier and plaque.owner == p.DisplayName, "the plaque names the record")
		t.equal(plaque.text, string.format("%s %s · %.1f studs", largest.tierName, name, largest.length), "the plaque text")
		local call = lastCall(w, lot, "setRecordPlaque")
		t.check(call ~= nil and call.args[1].text == plaque.text, "PierBuilder setRecordPlaque on the player's own lot")
		local attrs = w.piers[lot].attributes
		t.check(attrs.RecordKey == "largest" and attrs.RecordTitle == "LARGEST CATCH" and attrs.RecordText == plaque.text and attrs.RecordSpecies == largest.speciesId and attrs.RecordTier == largest.tier, "the pier's attributes")
		t.equal(w.piers[other].attributes.RecordKey, nil, "the other lot shows nothing of it")
		t.equal(#w.lotCalls(other, "setRecordPlaque", 0) > 0 and w.lotCalls(other, "setRecordPlaque")[#w.lotCalls(other, "setRecordPlaque")].args[1] or nil, nil, "the other lot's plaque stays empty")
		-- beaten: redrawn; not beaten: not redrawn
		local calls = #w.lotCalls(lot, "setRecordPlaque")
		w.S, w.R, w.variants = 6, 6, { 0.9995, 0.5 } -- a Colossal Secret Titan: bigger than the gift
		local r = slam(w, p, 2)
		t.check(r.newRecords and table.find(r.newRecords, "largest"), "a bigger catch beats largest")
		t.equal(#w.lotCalls(lot, "setRecordPlaque"), calls + 1, "the plaque is redrawn once")
		t.check(w.piers[lot].attributes.RecordText ~= plaque.text and string.find(w.piers[lot].attributes.RecordText, "Secret", 1, true) ~= nil, "the new text: " .. tostring(w.piers[lot].attributes.RecordText))
		decide(w, p, r, "Dock", 2)
		w.S, w.R, w.variants = 1, 1, { 0.5, 0.5 }
		r = slam(w, p, 3)
		t.check(r.newRecords == nil or not table.find(r.newRecords, "largest"), "a smaller catch beats nothing")
		t.equal(#w.lotCalls(lot, "setRecordPlaque"), calls + 1, "the plaque is not redrawn")
		decide(w, p, r, "Release")
		-- the rate limit
		w.wait(5)
		w.clear()
		local uid = w.snap(p).slots[1].uid
		for _ = 1, 6 do
			w.fire("Showcase", p, "feature", uid)
		end
		t.equal(w.count("Notice", p, "Featured"), 4, "4 at once are answered")
		local tooFast = 0
		for _, m in ipairs(w.sent) do
			if m.name == "Notice" and m.player == p and m.args[1] == "Denied" and m.args[2].reason == "TooFast" then
				tooFast += 1
			end
		end
		t.equal(tooFast, 1, "the 5th: Denied TooFast, the 6th: silence")
		w.wait(0.5)
		w.fire("Showcase", p, "feature", uid)
		t.equal(w.count("Notice", p, "Featured"), 5, "half a second later: answered again")
		-- nil clears the plaque; leaving clears the lot
		w.wait(5)
		w.fire("Showcase", p, "favourite", nil)
		t.check(w.notice(p, "Favourite").key == nil and w.notice(p, "Favourite").plaque == nil, "Favourite nil")
		t.check(attrs.RecordKey == nil and attrs.RecordText == nil and attrs.RecordTitle == nil and attrs.RecordSpecies == nil and attrs.RecordTier == nil, "the pier's attributes are cleared")
		t.equal(lastCall(w, lot, "setRecordPlaque").args[1], nil, "setRecordPlaque(nil)")
		w.wait(1)
		w.fire("Showcase", p, "favourite", "richest")
		t.equal(attrs.RecordKey, "richest", "richest on the plaque")
		t.check(string.find(attrs.RecordText, "/s", 1, true) ~= nil and attrs.RecordTitle == "TOP EARNER", "richest text: " .. tostring(attrs.RecordText))
		w.wait(1)
		w.fire("Showcase", p, "favourite", "deepest")
		t.check(attrs.RecordTitle == "DEEPEST CATCH" and string.sub(attrs.RecordText, -2) == " m", "deepest text: " .. tostring(attrs.RecordText))
		w.leave(p)
		t.equal(w.piers[lot].attributes.RecordKey, nil, "left: the lot shows no record")
		t.equal(w.pierOwners[lot], nil, "left: the lot is vacant")
		w.close()
	end

	-- the attributes of a player as text (for "nothing else moved")
	local function attrText(p)
		return canon(p.attributes)
	end
	-- count the server's attribute writes on a stand-in player from now on
	local function watch(p)
		p.writes = {}
		local original = p.SetAttribute
		p.SetAttribute = function(self, key, value)
			self.writes[key] = (self.writes[key] or 0) + 1
			return original(self, key, value)
		end
	end

	cases["125 phase 22: the activity attributes on every route for 1, 2, 3 and 4 players: Act / ActAt (charge, lift, carry, gym, idle), LiftSeq / SlamAt / SlamDepth on every release (manual, AUTO, 100x, baited), CatchAt with the Result; carry, a respawn, a cancel, a refused Begin, gym start / reps / stop / walking away, leaving; written only on change; only public keys; another player's attributes never move; a charge released by its own timer (real seconds)"] = function(t)
		for n = 1, 4 do
			local w = open(t, { pier = true })
			local players = {}
			for i = 1, n do
				players[i] = w.join(40 + i)
			end
			for i, p in ipairs(players) do
				local a = p.attributes
				local label = n .. " players, P" .. i
				t.check(a.Act == "idle" and a.LiftSeq == 0 and a.GymRep == 0 and type(a.ActAt) == "number", label .. ": joined idle, LiftSeq 0, GymRep 0")
				t.check(type(a.SlamLevel) == "number" and type(a.GymLevel) == "number", label .. ": SlamLevel, GymLevel")
				for key in pairs(a) do
					t.check(ALLOWED[key] == true, label .. ": attribute " .. key .. " is a public one")
				end
			end
			-- everybody charges at once, then releases
			for i, p in ipairs(players) do
				w.fire("Begin", p, 1)
				t.check(p.attributes.Act == "charge" and p.attributes.ActAt == T0 + w.time, n .. " players, P" .. i .. ": Act charge at the Begin")
			end
			w.wait(0.5)
			for i, p in ipairs(players) do
				local others = {}
				for j, o in ipairs(players) do
					if j ~= i then
						others[j] = attrText(o)
					end
				end
				w.fire("Release", p, 1, 550, false)
				local r = w.last("Result", p)
				local a = p.attributes
				t.check(a.LiftSeq == 1 and a.SlamAt == T0 + w.time and a.SlamDepth == math.floor(r.depth), n .. " players, P" .. i .. ": LiftSeq 1, SlamAt, SlamDepth " .. tostring(a.SlamDepth))
				t.check(a.Act == "lift" and a.CatchAt == T0 + w.time, n .. " players, P" .. i .. ": Act lift, CatchAt with the Result")
				for j, text in pairs(others) do
					t.equal(attrText(players[j]), text, n .. " players: P" .. i .. "'s release moved nothing of P" .. j)
				end
			end
			for _, p in ipairs(players) do
				decide(w, p, w.last("Result", p), "Dock", 1)
				t.equal(p.attributes.Act, "idle", "docked: idle")
			end
			-- one player at a time through every route; the others must not move
			for i, p in ipairs(players) do
				local label = n .. " players, P" .. i
				local others = {}
				for j, o in ipairs(players) do
					if j ~= i then
						others[j] = attrText(o)
					end
				end
				local a = p.attributes
				w.fire("Preview", p, "pass", "sweep", true)
				w.fire("Preview", p, "charges", 5)
				w.fire("Preview", p, "stock", { id = "bread_bite", n = 1 })
				w.fire("Preview", p, "strength", 100) -- 200 m
				watch(p)
				-- manual -> carry -> respawn -> carry again -> dock
				local r = slam(w, p, 2)
				t.check(a.LiftSeq == 2 and a.SlamDepth == 200 and r.catchMeters == 200, label .. ": a manual release at 200 m")
				w.wait(30)
				w.fire("Decision", p, r.catchId, "Carry")
				t.check(a.Act == "carry" and a.ActAt == T0 + w.time, label .. ": Act carry")
				p.CharacterAdded:Fire()
				t.equal(a.Act, "idle", label .. ": a respawn while carrying: idle")
				w.fire("Decision", p, r.catchId, "Dock", 2)
				t.equal(a.Act, "idle", label .. ": docked: idle")
				-- AUTO
				local auto = slam(w, p, 3, { auto = true })
				t.check(auto ~= nil and auto.auto == true and a.LiftSeq == 3 and a.Act == "lift", label .. ": AUTO release")
				decide(w, p, auto, "Release")
				-- 100x
				local boosted = slam(w, p, 4, { boosted = true })
				t.check(boosted ~= nil and boosted.boosted == true and a.LiftSeq == 4 and a.Act == "lift" and a.CatchAt == T0 + w.time, label .. ": 100x release, CatchAt")
				decide(w, p, boosted, "Release")
				-- baited
				w.LiftService.getProfile(p).bait.equipped = "bread_bite"
				local baited = slam(w, p, 5)
				t.check(baited ~= nil and baited.baitId == "bread_bite" and a.LiftSeq == 5, label .. ": baited release")
				decide(w, p, baited, "Release")
				w.LiftService.getProfile(p).bait.equipped = nil
				-- cancel
				w.fire("Begin", p, 6)
				t.equal(a.Act, "charge", label .. ": charge")
				w.fire("Cancel", p, 6)
				t.check(a.Act == "idle" and a.LiftSeq == 5, label .. ": cancelled: idle, no release")
				-- a refused Begin (too far away) writes nothing
				w.move(p, "far")
				local writes = p.writes.Act or 0
				w.fire("Begin", p, 7)
				t.check(a.Act == "idle" and (p.writes.Act or 0) == writes, label .. ": a refused Begin: still idle, no write")
				-- the gym: start, reps, stop; start, walk away
				w.move(p, "training")
				local actWrites = p.writes.Act or 0
				w.gym(p, "Start")
				t.check(a.Act == "gym" and a.ActAt == T0 + w.time, label .. ": gym Start: Act gym")
				for rep = 1, 5 do
					w.tick(0.6 + 1 / 64)
					t.equal(a.GymRep, rep, label .. ": GymRep " .. rep)
				end
				t.equal(p.writes.GymRep, 5, label .. ": GymRep written once per rep")
				t.equal((p.writes.Act or 0) - actWrites, 1, label .. ": Act written once while training")
				w.gym(p, "Stop")
				t.equal(a.Act, "idle", label .. ": Stop: idle")
				w.gym(p, "Start")
				t.equal(a.Act, "gym", label .. ": gym again")
				w.move(p, "far")
				w.tick(0.3)
				t.equal(a.Act, "idle", label .. ": walked away: idle")
				-- snapshots alone write nothing
				local before = canon(p.writes)
				for _ = 1, 5 do
					w.snap(p)
				end
				t.equal(canon(p.writes), before, label .. ": five Syncs wrote no attribute")
				for key in pairs(a) do
					t.check(ALLOWED[key] == true, label .. ": attribute " .. key .. " is a public one")
				end
				for j, text in pairs(others) do
					t.equal(attrText(players[j]), text, label .. ": nothing of P" .. j .. " moved")
				end
				w.move(p, "station")
			end
			-- leaving mid-charge: idle
			local last = players[n]
			w.fire("Begin", last, 20)
			t.equal(last.attributes.Act, "charge", n .. " players: the last one charges")
			w.leave(last)
			t.equal(last.attributes.Act, "idle", n .. " players: left: idle")
			if n == 1 then
				-- the charge released by its own timer (maxMs + 2 s of REAL time: task.delay)
				local p = w.join(51)
				w.lift(p, 1, 0.5)
				decide(w, p, w.last("Result", p), "Dock", 1)
				local seq = p.attributes.LiftSeq
				w.fire("Begin", p, 2)
				t.equal(p.attributes.Act, "charge", "timer: charging")
				task.wait(w.Config.tuning.meter.maxMs / 1000 + 2.5)
				t.check(p.attributes.LiftSeq == seq + 1 and p.attributes.Act == "lift" and w.last("Result", p).seq == 2, "timer: released by itself: LiftSeq + 1, Act lift, a Result")
			end
			w.close()
		end
	end

	cases["126 phase 22: Profile.noteCatch alone: the first entry is silent, ties keep the older copy, strictly greater beats (with recordsBefore), the length is the VISUAL one (natural span x visual size factor x mild rarity factor, never the income size factor), the earnings roll raises income but not length, firstSecret once; money, the tank and the copies are untouched"] = function(t)
		local w = open(t)
		local P, Sz = w.Profile, sizing()
		local TITAN = "06-Pearlclaw-Titan"
		local profile = P.new(0)
		profile.coins = "12345"
		local uid = 0
		local function copy(extra)
			local c = P.previewCopy(TITAN, extra)
			uid += 1
			c.uid, c.speciesId = uid, TITAN
			profile.log[TITAN] = (profile.log[TITAN] or 0) + 1
			return c
		end
		local function note(c)
			local coins, rate, slots = profile.coins, P.totalRate(profile), canon(profile.slots)
			local keys, before, stage = P.noteCatch(profile, c, 1000 + uid)
			t.check(profile.coins == coins and P.totalRate(profile) == rate and canon(profile.slots) == slots, "copy " .. uid .. ": money and tank untouched")
			return list(keys), before, stage
		end
		local a = copy({ size = "Large", tier = "Common" })
		t.equal(note(a), "", "the first copy: nothing beaten")
		t.near(profile.records.largest.length, 18 * 1.12, "Large Common Titan: 18 x 1.12", 1e-12)
		t.equal(profile.records.largest.at, 1001, "at")
		t.equal(note(copy({ size = "Large", tier = "Common" })), "", "the same traits again: a tie on everything")
		t.equal(profile.records.largest.uid, 1, "the tie keeps the older copy")
		local keys, before = note(copy({ size = "Giant", tier = "Common" }))
		t.equal(keys, "largest,richest", "Giant: bigger and richer (same landing: no deepest)")
		t.near(before.largest.length, 18 * 1.12, "recordsBefore.largest", 1e-12)
		t.near(profile.records.largest.length, Sz.span(TITAN, "Giant", "Common"), "the length is CreatureSizing's", 1e-12)
		t.near(profile.records.largest.length, 18 * 1.30, "Giant = x 1.30 (visual), not the income factor", 1e-12)
		keys = note(copy({ size = "Standard", tier = "Common", yieldPct = 400 }))
		t.equal(keys, "richest", "a 400 % Standard copy: richer, not longer")
		keys = note(copy({ size = "Standard", tier = "Secret" }))
		t.equal(keys, "largest,richest,firstSecret", "a Standard Secret: 18 x 1.35 = 24.3 studs beats the Giant Common's 23.4, richer, the first Secret")
		t.near(profile.records.largest.length, 18 * 1.35, "the mild rarity factor 1.35", 1e-12)
		keys = note(copy({ size = "Colossal", tier = "Secret" }))
		t.equal(keys, "largest,richest", "a second Secret: bigger and richer, no second firstSecret")
		t.near(profile.records.largest.length, 18 * 1.6 * 1.35, "Colossal = x 1.6 (visual; the income factor is 5)", 1e-12)
		t.equal(profile.records.firstSecret.uid, 5, "the first Secret stays the first")
		local deeper = copy({ size = "Standard", tier = "Common" })
		deeper.catchMeters = (deeper.catchMeters or 0) + 1
		keys = note(deeper)
		t.equal(keys, "deepest", "one metre deeper: deepest only")
		w.close()
	end
end
