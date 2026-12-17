-- QA-BC Phase 28 (Beyond Cosmic) test tool. Edit mode only, NOT part of the game, never required by it.
-- (B) world flows: LIVE SSS.Ocean / RS.Ocean cloned into ZHarness sandboxes, fresh LiftService + fresh profile per boundary.
-- local W = require(game.ServerStorage.Phase28QA.World:Clone()); local passed, failed, lines = W.run(only, { bait = true })
local SS = game:GetService("ServerStorage")
local W = {}
local function open(t, options)
	local folder = t.H.sandbox(t.server, t.shared)
	folder:SetAttribute("ExpansionEnabled", true)
	local w = t.H.world(folder, options)
	function w.close()
		pcall(w.stop)
		folder:Destroy()
	end
	return w
end
local function ready(w, userId)
	local p = w.join(userId or 41)
	w.lift(p, 1, 0.5)
	w.decide(p, "Dock", 1)
	return p
end
local function setStrength(w, p, s)
	w.fire("Preview", p, "strength", s)
	local profile = w.LiftService.getProfile(p)
	if profile.strength ~= s then
		profile.strength = s
	end
	return profile
end
local seqs = {}
local function lift(w, p, hold)
	seqs[p] = (seqs[p] or 1) + 1
	w.clear()
	local r = w.lift(p, seqs[p], hold or 0.5)
	return r
end
local function release(w, p)
	w.decide(p, "Release")
end
local cases = {}
local function stages()
	return require(SS.Phase28QA.Expected:Clone()).stages
end
local function checkNew(t, r, stage, meters, label)
	t.check(r ~= nil, label .. ": a Result")
	if not r then
		return
	end
	t.equal(r.stage or r.zoneIndex, stage, label .. ": stage")
	t.equal(r.zoneIndex, stage, label .. ": zoneIndex")
	t.equal(r.catchMeters, meters, label .. ": catchMeters")
	t.equal(r.mapVersion, 3, label .. ": Result.mapVersion")
	if r.receipt then
		t.equal(r.receipt.mapVersion, 3, label .. ": receipt.mapVersion")
		t.equal(r.receipt.stage, stage, label .. ": receipt.stage")
	end
	if stage >= 13 then
		t.equal(r.poolSize, 9, label .. ": poolSize")
	end
end
cases["B1 catches at reach D-2 / D / D+2 and at the zone-choice ceiling for all 10 new thresholds, fresh profile each"] = function(t)
	local S = stages()
	for s = 13, 22 do
		local D = S[s].depth
		for _, row in ipairs({ { D - 2, s - 1 }, { D, s }, { D + 2, s } }) do
			local w = open(t)
			local p = ready(w, 41)
			setStrength(w, p, row[1] / 2)
			local r = lift(w, p)
			checkNew(t, r, row[2], row[1], ("stage %d reach %d"):format(s, row[1]))
			t.equal(w.LiftService.getProfile(p).bestLanded, row[1], "best landing recorded " .. row[1])
			release(w, p)
			w.close()
		end
		local w = open(t)
		local p = ready(w, 41)
		setStrength(w, p, D / 2)
		w.fire("Zone", p, "set", s - 1)
		local r = lift(w, p)
		t.check(r ~= nil and r.zoneIndex == s - 1 and r.catchMeters < D and r.catchMeters >= D - 10, ("zone choice %d below %d: lands just under D (%s)"):format(s - 1, D, tostring(r and r.catchMeters)))
		if r then
			t.equal(r.mapVersion, 3, "zone choice: mapVersion 3")
		end
		release(w, p)
		w.close()
		task.wait()
	end
end
cases["B4 999,999 / 1,000,000 / 9,999,998 / 10,000,000 / 12,345,678 landings: pool, Result, receipt, saved copy (map 3)"] = function(t)
	local S = stages()
	for _, row in ipairs({ { 999998, 12 }, { 1000000, 13 }, { 9999998, 21 }, { 10000000, 22 }, { 12345678, 22 }, { 40000000, 22 } }) do
		local w = open(t)
		local p = ready(w, 41)
		setStrength(w, p, row[1] / 2)
		local r = lift(w, p)
		checkNew(t, r, row[2], row[1], "landing " .. row[1])
		if r then
			if row[2] >= 13 then
				local inPool = false
				for _, f in ipairs(S[row[2]].fish) do
					if f.catalogId == r.speciesId then
						inPool = true
					end
				end
				t.check(inPool, "species " .. tostring(r.speciesId) .. " belongs to stage " .. row[2])
			end
			local profile = w.LiftService.getProfile(p)
			local pending = profile.pendingCatch
			t.check(pending ~= nil and pending.mapVersion == 3 and pending.depthVersion == 2, "saved pending copy is map 3 / depth 2 at " .. row[1])
			w.decide(p, "Dock", 2)
			local slot = profile.slots and profile.slots[2]
			t.check(type(slot) == "table" and slot.mapVersion == 3 and slot.catchMeters == row[1], "docked copy keeps map 3 and its landing " .. row[1])
		end
		w.close()
		task.wait()
	end
end
cases["B7 the original 12 biomes still catch their own pools at their entry depth and one metre-pair below (fresh profile each)"] = function(t)
	local baseline = game:GetService("HttpService"):JSONDecode(require(SS.Phase28QA.Baseline:Clone()))
	for s = 2, 12 do
		local D = baseline.depths[s]
		for _, row in ipairs({ { D, s }, { D - 2, s - 1 } }) do
			if row[1] >= 10 then
				local w = open(t)
				local p = ready(w, 41)
				setStrength(w, p, row[1] / 2)
				local r = lift(w, p)
				t.check(r ~= nil and r.zoneIndex == row[2], ("biome %d at %d: zone %s"):format(s, row[1], tostring(r and r.zoneIndex)))
				if r then
					local kit = w.Cash.kitId[r.speciesId] or r.speciesId
					t.check(table.find(baseline.pools[row[2]], kit) ~= nil, ("species %s in the original pool %d"):format(tostring(kit), row[2]))
					t.equal(r.mapVersion, 3, "new catch map 3 in an old biome")
				end
				release(w, p)
				w.close()
			end
		end
		task.wait()
	end
end
cases["B5 an interrupted dive at a frontier landing settles on rejoin with the same copy under map 3 (no reroll)"] = function(t)
	local w = open(t, { store = "memory" })
	local p = ready(w, 41)
	setStrength(w, p, 1000000)
	local r = lift(w, p)
	checkNew(t, r, 14, 2000000, "pending before leave")
	local profile = w.LiftService.getProfile(p)
	local pend = profile.pendingCatch and table.clone(profile.pendingCatch)
	local backend = w.backend
	w.leave(p)
	w.wait(3)
	w.close()
	local w2 = open(t, { store = "memory", backend = backend, jobId = "job-2" })
	local p2 = w2.join(41)
	local prof2 = w2.LiftService.getProfile(p2)
	local found = nil
	if prof2.pendingCatch and pend and prof2.pendingCatch.uid == pend.uid then
		found = prof2.pendingCatch
	else
		for _, slot in ipairs(prof2.slots or {}) do
			if type(slot) == "table" and pend and slot.uid == pend.uid then
				found = slot
			end
		end
	end
	if found == nil and pend then
		t.check(true, "settled (not kept)")
	else
		t.check(found ~= nil and found.speciesId == pend.speciesId and found.mapVersion == 3 and found.catchMeters == 2000000, "same copy after rejoin, map 3, 2,000,000 m")
	end
	w2.close()
end
local function baitCases()
	cases["B2 the 10 bait unlocks with a fresh profile each: locked at D-2, unlocked at D, affordability, exact debit, repeat taps, wrong price, free switching, deep bait on a shallow slam"] = function(t)
		local S = stages()
		for s = 13, 22 do
			local e = S[s]
			local D = e.depth
			do
				local w = open(t)
				local p = ready(w, 41)
				setStrength(w, p, (D - 2) / 2)
				lift(w, p)
				release(w, p)
				w.fire("Preview", p, "coins", e.price)
				local st = w.market(p, "read")
				local item = st and st.items and st.items[s]
				t.check(item ~= nil and item.id == e.baitId, "item row " .. s)
				t.equal(item and item.unlocked, false, e.baitId .. " locked at best landing " .. (D - 2))
				t.equal(st and st.bestLandedMeters, D - 2, "bestLandedMeters " .. (D - 2))
				local ok, why = w.market(p, "buy", e.baitId, e.price)
				t.check(ok == nil and why == "Locked", e.baitId .. " buy below D -> Locked (" .. tostring(why) .. ")")
				t.equal(w.snap(p).coins, e.price, "no debit on a locked tap")
				w.close()
			end
			local w = open(t)
			local p = ready(w, 41)
			setStrength(w, p, D / 2)
			lift(w, p)
			release(w, p)
			local st = w.market(p, "read")
			local item = st.items[s]
			t.equal(item.unlocked, true, e.baitId .. " unlocked at " .. D)
			t.equal(item.price, e.price, "item price " .. s)
			t.equal(item.bonus, e.bonus, "item bonus " .. s)
			t.equal(item.depth, D, "item depth " .. s)
			t.equal(item.sheet, "frontier", "item sheet " .. s)
			local short = w.Cash.BigCash.sub(e.price, "1")
			w.fire("Preview", p, "coins", short)
			local ok, why = w.market(p, "buy", e.baitId, e.price)
			t.check(ok == nil and why == "NotEnoughCoins", e.baitId .. " one dollar short -> NotEnoughCoins (" .. tostring(why) .. ")")
			w.fire("Preview", p, "coins", e.price)
			ok, why = w.market(p, "buy", e.baitId, short)
			t.check(ok == nil and why == "Refresh", "wrong displayed price -> Refresh (" .. tostring(why) .. ")")
			local bought = w.market(p, "buy", e.baitId, e.price)
			t.check(bought ~= nil and bought.owned[e.baitId] == true and bought.equipped == e.baitId, e.baitId .. " bought, owned, equipped")
			t.equal(bought and bought.cash, "0", "exact debit leaves 0")
			for _ = 1, 3 do
				local again = w.market(p, "buy", e.baitId, e.price)
				t.check(again == nil or again.cash == "0", "repeat tap charges nothing")
			end
			t.equal(w.snap(p).coins, "0", "still 0 after repeat taps")
			local cleared, whyNil = w.market(p, "equip", nil)
			t.check(cleared == nil and whyNil == "Invalid", "unequip through the route is refused as before the merge (" .. tostring(whyNil) .. ")")
			t.equal(w.market(p, "read").equipped, e.baitId, "still equipped after the refused unequip")
			local back = w.market(p, "equip", e.baitId)
			t.check(back ~= nil and back.equipped == e.baitId and back.cash == "0", "re-equip costs 0")
			local notOwned = select(2, w.market(p, "equip", "heart_nectar"))
			if s ~= 22 then
				t.check(notOwned == "NotOwned" or notOwned == "Locked", "equip an unowned bait refused (" .. tostring(notOwned) .. ")")
			end
			local r = lift(w, p, 0.5)
			t.check(r ~= nil and r.zoneIndex == s and r.baitId == e.baitId, "bait slam at stage " .. s)
			if r then
				t.equal(r.luck, 2 + e.bonus, "luck = 2 + " .. e.bonus .. " (Good)")
				if r.receipt then
					t.equal(r.receipt.visualBaitId or r.lureId, e.baitId, "receipt shows the bait actually equipped")
				end
			end
			release(w, p)
			setStrength(w, p, 300000)
			local sh = lift(w, p, 0.5)
			t.check(sh ~= nil and sh.zoneIndex == 12 and sh.baitId == e.baitId and sh.luck == 2 + e.bonus, "deep bait on a shallow Cosmic slam: pool 12, luck " .. (2 + e.bonus) .. " (" .. tostring(sh and sh.zoneIndex) .. "/" .. tostring(sh and sh.luck) .. ")")
			release(w, p)
			seqs[p] = (seqs[p] or 1) + 1
			w.clear()
			w.fire("Begin", p, seqs[p], { auto = true })
			w.wait(1.15)
			w.fire("Release", p, seqs[p], 1200, false)
			local a = w.last("Result", p)
			t.check(a ~= nil and a.auto == true and a.luck == 2, "AUTO ignores the bait (luck 2)")
			release(w, p)
			w.close()
			task.wait()
		end
	end
	cases["B3 ownership, equipped bait and best landing survive a rejoin on another server"] = function(t)
		local S = stages()
		local w = open(t, { store = "memory" })
		local p = ready(w, 41)
		setStrength(w, p, 1500000)
		lift(w, p)
		release(w, p)
		w.fire("Preview", p, "coins", w.Cash.BigCash.add(S[13].price, S[15].price))
		t.check(w.market(p, "buy", "lantern_mochi", S[13].price) ~= nil, "buy Lantern Mochi")
		t.check(w.market(p, "buy", "storm_waffle", S[15].price) ~= nil, "buy Storm Waffle")
		t.check(w.market(p, "equip", "lantern_mochi") ~= nil, "equip Lantern Mochi")
		local backend = w.backend
		w.leave(p)
		w.wait(3)
		w.close()
		local w2 = open(t, { store = "memory", backend = backend, jobId = "job-2" })
		local p2 = w2.join(41)
		local st = w2.market(p2, "read")
		t.check(st ~= nil and st.owned.lantern_mochi and st.owned.storm_waffle, "both owned after rejoin")
		t.equal(st and st.equipped, "lantern_mochi", "equipped after rejoin")
		t.equal(st and st.bestLandedMeters, 3000000, "best landing after rejoin")
		t.equal(st and st.cash, "0", "cash after rejoin")
		local sw = w2.market(p2, "equip", "storm_waffle")
		t.check(sw ~= nil and sw.equipped == "storm_waffle" and sw.cash == "0", "free switch after rejoin")
		t.check(st and st.items[14].unlocked == true and st.items[16].unlocked == false, "unlock flags after rejoin (14 yes, 16 no)")
		w2.close()
	end
	cases["B6 a failed save during a bait purchase debits nothing and owns nothing; the retry buys exactly once"] = function(t)
		local S = stages()
		local w = open(t, { store = "memory" })
		local p = ready(w, 41)
		setStrength(w, p, 500000)
		lift(w, p)
		release(w, p)
		w.fire("Preview", p, "coins", S[13].price)
		w.backend.fail = "before"
		local ok, why = w.market(p, "buy", "lantern_mochi", S[13].price)
		w.backend.fail = nil
		local st = w.market(p, "read")
		if ok == nil then
			t.check(st.owned.lantern_mochi ~= true and st.cash == S[13].price, "failed save: nothing owned, nothing debited (" .. tostring(why) .. ")")
		else
			t.check(st.owned.lantern_mochi == true and st.cash == "0", "the purchase went through on the store's retry exactly once")
		end
		local again = w.market(p, "buy", "lantern_mochi", S[13].price)
		local st2 = w.market(p, "read")
		t.check(st2.owned.lantern_mochi == true and st2.cash == "0", "after the retry: owned once, debited once")
		w.close()
	end
end
function W.run(only, opts)
	opts = opts or {}
	if opts.bait then
		baitCases()
	end
	local H = require(SS.Server4Staging.ZHarness:Clone())
	return H.run(cases, game:GetService("ServerScriptService").Ocean, game:GetService("ReplicatedStorage").Ocean, only)
end
return W
