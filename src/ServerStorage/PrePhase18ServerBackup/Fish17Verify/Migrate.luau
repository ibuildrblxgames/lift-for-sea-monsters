--!nonstrict
-- Fish17Verify.Migrate: acceptance check 2 of Claude-Handoff.md and decision 5. The old saves are
-- REAL ones: written by the server as it was before phase 17 (Fish17Verify.Old16, clones taken from
-- the live place at the start of the phase) in the harness of that time with a memory data store,
-- then loaded by the candidate. Historical rates are what the OLD server showed for each copy.
return function(ctx)
	local T, K, D = ctx.T, ctx.K, ctx.D
	local H = ctx.H
	local TIERS = D.tiers
	local FEAST = { id = "royal_feast", name = "Royal Feast", passId = 987654321, targetRobux = 599, multiplier = 2 }
	local CAT, STAG, IMP, SOVEREIGN, MARLIN, KOI = "13-Jade-Whiskercat", "18-Wildtide-Stag", "61-Duskwing-Imp", "72-Prismwake-Sovereign", "05-Dawnbreaker-Marlin", "01-Sunstar-Koi"

	local function copy(value)
		return H.JSON.decode(H.JSON.encode(value))
	end
	local function bagOf(data)
		if type(data) ~= "table" then
			return nil
		end
		return data.bait or data.Bait
	end

	-- a session on the OLD server: packs bought, one used up, fish of several legacy rarities docked
	local function oldSave()
		local w = K.openOld(ctx, { store = "memory", feast = FEAST })
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		local seq = 1
		local function lift(species, variant, ticket)
			seq += 1
			if ticket then
				w.fire("Preview", p, "yieldTicket", ticket)
			end
			if species then
				w.fire("Preview", p, "species", species, variant)
			end
			local r = w.lift(p, seq, 0.5)
			assert(r and r.seq == seq, "old server: no Result for lift " .. seq .. " (Denied " .. tostring(w.denied(p)) .. ")")
			return r
		end
		local function pack(id)
			w.fire("Shop", p, "baitQuote", id)
			local gotId, q = w.last("BaitOffer", p)
			assert(gotId == id and type(q) == "table", "old server: no quote for " .. id)
			w.fire("Shop", p, "baitBuy", { id = id, key = q.key })
			assert((profile.bait.stock[id] or 0) >= 5, "old server: " .. id .. " not bought (Denied " .. tostring(w.denied(p)) .. ")")
		end
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		-- first (no bait on the chain yet): fish of several legacy rarities, sizes, mutations and earnings rolls
		local plan = {
			{ 150, CAT, { size = "Large", mutation = "Natural" }, 3001, 2 },
			{ 150, STAG, { size = "Standard", mutation = "Gilded" }, 10000, 3 },
			{ 150, "16-Petalbloom-Kirin", { size = "Giant", mutation = "Prismatic" }, 1, 4 },
			{ 75000, IMP, { size = "Standard", mutation = "Natural" }, 7201, 5 },
			{ 249999, "66-Singularity-Wyrm", { size = "Colossal", mutation = "Celestial" }, 9801, 6 },
			{ 250000, SOVEREIGN, { size = "Large", mutation = "Gilded" }, 4801, 7 },
			{ 10, MARLIN, { size = "Standard", mutation = "Natural" }, 1, 8 },
		}
		for _, row in ipairs(plan) do
			w.fire("Preview", p, "strength", row[1])
			lift(row[2], row[3], row[4])
			w.decide(p, "Dock", row[5])
		end
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "landed", 300)
		w.fire("Preview", p, "coins", "1000000")
		-- Kelp Roll: bought and used up (the selection is cleared at 0, the key stays at 0)
		pack("kelp_roll")
		w.fire("Shop", p, "baitEquip", "kelp_roll")
		for _ = 1, 5 do
			local r = lift()
			assert(r.baitId == "kelp_roll", "old server: the slam did not use Kelp Roll")
			w.decide(p, "Release")
		end
		assert(profile.bait.stock.kelp_roll == 0, "old server: Kelp Roll not used up")
		-- Reef Shrimp: bought, two used
		pack("reef_shrimp")
		w.fire("Shop", p, "baitEquip", "reef_shrimp")
		for _ = 1, 2 do
			lift()
			w.decide(p, "Release")
		end
		-- Bread Bite: bought last, one used, equipped; Royal Feast owned and on
		pack("bread_bite")
		w.fire("Shop", p, "baitEquip", "bread_bite")
		w.owns[FEAST.passId] = true
		w.fire("Preview", p, "feastOwned", nil)
		w.fire("Shop", p, "feastSet", true)
		local last = lift()
		w.decide(p, "Release")
		w.fire("Pin", p, 3, true)
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "coins", "123456789")
		local snap = w.snap(p)
		local facts = { slots = {}, rate = snap.rate, bag = copy(profile.bait), lastSlam = { speciesId = last.speciesId, uid = last.uid } }
		for i, slot in ipairs(snap.slots) do
			if slot then
				facts.slots[i] = { speciesId = slot.speciesId, rate = slot.rate, sell = slot.sell, size = slot.size, mutation = slot.mutation, yieldPct = slot.yieldPct, catchMeters = slot.catchMeters, tier = slot.tier, pinned = slot.pinned }
			end
		end
		w.wait(5)
		w.leave(p)
		local doc = copy(w.backend.docs.u_41)
		local result = { doc = doc, leftAt = w.time, facts = facts }
		w.close()
		return result
	end
	local old = nil
	local function theOldSave()
		if old == nil then
			old = oldSave()
		end
		return old
	end

	-- a candidate world on top of one stored document
	local function load(doc, at, options)
		options = options or {}
		options.store = "memory"
		options.jobId = options.jobId or "job-new"
		options.pier = true
		local w = K.open(ctx, options)
		local stored = copy(doc)
		stored.lock = nil
		w.backend.docs.u_41 = stored
		w.time = at
		return w
	end

	T.case("M1 acceptance 2 / decision 5, a real sparse save of the old server (Kelp Roll bought and used up = key at 0, Reef Shrimp 3 left, Bread Bite 4 left and equipped, Royal Feast on, a last slam): loads as schema 6 with every stock key owned, the selection, the Feast preference and the last slam kept, no stock table, the wallet to the dollar; the copies keep their historical rates and get their legacy rarity as label; loading it again changes nothing", function()
		local save = theOldSave()
		local data = save.doc.data
		T.eq(save.doc.version, 5, "the old document is version 5")
		T.eq(data.schema, 5, "the old profile is schema 5")
		T.eq(data.bait.stock.kelp_roll, 0, "old save: Kelp Roll key at 0 (bought and used up)")
		T.eq(data.bait.stock.reef_shrimp, 3, "old save: Reef Shrimp 3 left")
		T.eq(data.bait.stock.bread_bite, 4, "old save: Bread Bite 4 left")
		T.eq(data.bait.equipped, "bread_bite", "old save: Bread Bite equipped")
		T.eq(data.bait.feast, true, "old save: Feast preference on")
		local w = load(save.doc, save.leftAt + 86400, { feast = FEAST })
		w.owns[FEAST.passId] = true
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		if not T.ok(type(profile) == "table", "the old save loads on the new server", table.concat(w.warnings, " | ")) then
			return
		end
		T.eq(profile.schema, 6, "profile.schema 6")
		T.eq(profile.coins, data.coins, "the wallet is exactly the saved one (no refund, no debit, no offline income)")
		T.eq(profile.milli, data.milli, "and the thousandths")
		local bag = bagOf(profile)
		if T.ok(type(bag) == "table", "a bait bag") then
			T.eq(bag.version, 2, "bag.version 2")
			T.eq(ctx.ownedList(bag.owned), "bread_bite,kelp_roll,reef_shrimp", "owned: every key of the sparse stock table, the used-up Kelp Roll included")
			T.eq(bag.equipped, "bread_bite", "the selection is kept")
			T.eq(bag.feast, true, "the Feast preference is kept")
			T.eq(bag.stock, nil, "the stock table is gone")
			local diffs = {}
			K.deepEqual(data.bait.lastSlam, bag.lastSlam, "lastSlam", diffs)
			T.ok(#diffs == 0, "the last slam is kept exactly", table.concat(diffs, "; "))
			local prior = data.bait.lastPurchase
			if type(prior) == "table" then
				T.ok(type(bag.lastPurchase) == "table" and bag.lastPurchase.id == prior.id and bag.lastPurchase.serial == prior.serial, "the last purchase is kept (id, serial)", bag.lastPurchase and (K.show(bag.lastPurchase.id) .. " #" .. K.show(bag.lastPurchase.serial)) or "nil")
			end
		end
		local state = K.market(w, p, "read")
		if T.ok(type(state) == "table", "Market read after the migration") then
			T.eq(ctx.ownedList(state.owned), "bread_bite,kelp_roll,reef_shrimp", "state.owned")
			T.eq(state.equipped, "bread_bite", "state.equipped")
			T.eq(state.feastEnabled, true, "state.feastEnabled")
			T.ok(w.Cash.BigCash.compare(state.cash, data.coins) >= 0, "state.cash is the saved wallet plus what the tank earned since the join", K.show(state.cash))
		end
		-- the copies: never rerolled, the historical rate, the legacy rarity as label
		local snap = w.snap(p)
		local sum = "0"
		for i = 1, 8 do
			local was, now, saved = save.facts.slots[i], snap.slots[i], profile.slots[i]
			if was and T.ok(type(now) == "table" and type(saved) == "table", "slot " .. i .. " is still there") then
				local f = K.fish(D, was.speciesId)
				T.eq(now.speciesId, was.speciesId, "slot " .. i .. " species")
				T.eq(now.size, was.size, "slot " .. i .. " size (never rerolled)")
				T.eq(now.mutation, was.mutation, "slot " .. i .. " mutation (never rerolled)")
				T.eq(now.yieldPct, was.yieldPct, "slot " .. i .. " yieldPct (never rerolled)")
				T.eq(now.catchMeters, was.catchMeters, "slot " .. i .. " catchMeters")
				T.eq(now.pinned, was.pinned, "slot " .. i .. " pinned")
				T.eq(now.rate, was.rate, "slot " .. i .. " (" .. f.name .. ") keeps its historical rate")
				T.eq(now.sell, was.sell, "slot " .. i .. " sell value")
				T.eq(now.tierName, TIERS[f.index], "slot " .. i .. " label = its legacy rarity (" .. TIERS[f.index] .. ")")
				T.eq(now.tier, f.index, "slot " .. i .. " tier (number) = its legacy rarity")
				T.eq(now.rate, K.expectRate(D, was.speciesId, f.index, was.size, was.mutation, 0, was.yieldPct, was.catchMeters), "slot " .. i .. ": = Python rate at the legacy rarity")
				T.ok(saved.tier == TIERS[f.index] or saved.tier == f.index, "slot " .. i .. ": the saved copy got its legacy rarity", K.show(saved.tier))
				T.ok(saved.depthVersion ~= 2, "slot " .. i .. ": an old copy is not relabelled as a v2 catch", K.show(saved.depthVersion))
				sum = w.Cash.BigCash.add(sum, was.rate)
			end
		end
		T.eq(snap.rate, save.facts.rate, "the tank total is the old server's")
		T.eq(snap.rate, sum, "= the sum of the historical rates")
		-- the first slam still uses the kept bait and Feast: (2 + 1) x 2
		w.fire("Preview", p, "feastOwned", nil)
		local r = K.catch(w, p, {})
		T.ok(r.baitId == "bread_bite" and r.luck == 6, "the first slam after the migration: Bread Bite and Feast, luck (2 + 1) x 2", K.show(r.baitId) .. " " .. K.show(r.luck))
		w.decide(p, "Release")
		-- the next purchase after the migration: a new serial after the kept one, one debit
		local prior = data.bait.lastPurchase
		w.fire("Preview", p, "landed", 500)
		local bought, whyBought = K.market(w, p, "buy", "glow_rings", "48000000")
		if T.ok(type(bought) == "table", "a purchase after the migration (the tank's income pays for it)", "nil, " .. tostring(whyBought)) then
			T.eq(bagOf(profile).lastPurchase and bagOf(profile).lastPurchase.cost, "48000000", "one debit of $48,000,000 on record")
			T.eq(bought.equipped, "glow_rings", "bought and equipped")
			T.eq(ctx.ownedList(bought.owned), "bread_bite,glow_rings,kelp_roll,reef_shrimp", "owned: the three migrated baits and the new one")
			local last = bagOf(profile).lastPurchase
			T.ok(type(last) == "table" and last.id == "glow_rings" and (type(prior) ~= "table" or last.serial == prior.serial + 1), "its serial follows the migrated last purchase", last and K.show(last.serial) or "nil")
		end
		K.market(w, p, "equip", "bread_bite")
		-- leave: version 6; join again: nothing changes
		local before = copy(bagOf(profile))
		local slotsBefore = copy(profile.slots)
		w.leave(p)
		local doc = w.backend.docs.u_41
		T.eq(doc.version, 6, "the stored document is version 6")
		T.eq(doc.data.schema, 6, "stored profile.schema 6")
		local stored = bagOf(doc.data)
		local diffs = {}
		K.deepEqual(before, stored, "bag", diffs)
		T.ok(#diffs == 0, "the stored bag is the migrated bag", table.concat(diffs, "; "))
		local backend, leftAt, coins = w.backend, w.time, doc.data.coins
		w.close()
		local w2 = K.open(ctx, { backend = backend, jobId = "job-3", pier = true, feast = FEAST })
		w2.owns[FEAST.passId] = true
		w2.time = leftAt + 86400
		local p2 = w2.join(41)
		local profile2 = w2.LiftService.getProfile(p2)
		diffs = {}
		K.deepEqual(stored, bagOf(profile2), "bag", diffs)
		T.ok(#diffs == 0, "repeating the load changes nothing in the bag", table.concat(diffs, "; "))
		T.eq(profile2.coins, coins, "repeating the load: no debit, no refund")
		local snap2 = w2.last("Snapshot", p2)
		T.eq(ctx.ownedList(snap2.bait.owned), "bread_bite,glow_rings,kelp_roll,reef_shrimp", "second load: snapshot.bait.owned")
		T.eq(snap2.bait.equipped, "bread_bite", "second load: snapshot.bait.equipped")
		for i = 1, 8 do
			local was, now = save.facts.slots[i], snap2.slots[i]
			if was then
				T.ok(type(now) == "table" and now.rate == was.rate and now.speciesId == was.speciesId and now.size == was.size and now.mutation == was.mutation and now.yieldPct == was.yieldPct, "second load: slot " .. i .. " unchanged", now and K.show(now.rate) or "empty")
			end
		end
		T.eq(snap2.rate, save.facts.rate, "second load: the tank total")
	end)

	-- crafted variations of the real old document: only its bait bag is replaced
	local function crafted(bag, label, wantOwned, wantEquipped, wantFeast)
		local save = theOldSave()
		local doc = copy(save.doc)
		local base = doc.data.bait
		doc.data.bait = bag(base)
		local w = load(doc, save.leftAt + 100, {})
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		if not T.ok(type(profile) == "table" and profile.schema == 6, label .. ": loads as schema 6", table.concat(w.warnings, " | ")) then
			w.close()
			return
		end
		local got = bagOf(profile)
		T.eq(got.version, 2, label .. ": version 2")
		T.eq(ctx.ownedList(got.owned), wantOwned, label .. ": owned")
		T.eq(got.equipped, wantEquipped, label .. ": equipped")
		T.eq(got.feast, wantFeast, label .. ": feast")
		T.eq(got.stock, nil, label .. ": no stock")
		T.eq(profile.coins, doc.data.coins, label .. ": the wallet is untouched")
		local first = copy(got)
		w.leave(p)
		local backend, at = w.backend, w.time
		w.close()
		local w2 = K.open(ctx, { backend = backend, jobId = "job-3", pier = true })
		w2.time = at + 100
		local p2 = w2.join(41)
		local profile2 = w2.LiftService.getProfile(p2)
		local diffs = {}
		K.deepEqual(first, type(profile2) == "table" and bagOf(profile2) or nil, "bag", diffs)
		T.ok(#diffs == 0, label .. ": a second load changes nothing", table.concat(diffs, "; "))
		w2.close()
	end

	T.case("M2 acceptance 2, crafted stock tables on the same old document: positive counts own; a key at 0 owns (decision 5: our stock table is sparse); a table prefilled with twelve zeros therefore owns all twelve (reported, see the note); the last committed purchase owns even without a stock key; an equipped bait that is not owned is cleared; the Feast preference is kept; nothing is refunded or debited; a second load changes nothing", function()
		crafted(function(bag)
			bag.stock = { kelp_roll = 3 }
			bag.equipped = "kelp_roll"
			bag.feast = false
			bag.lastPurchase = nil
			return bag
		end, "positive count", "kelp_roll", "kelp_roll", false)
		crafted(function(bag)
			bag.stock = { kelp_roll = 0, bread_bite = 2 }
			bag.equipped = "bread_bite"
			bag.feast = false
			bag.lastPurchase = nil
			return bag
		end, "a used-up key (0) beside a positive one", "bread_bite,kelp_roll", "bread_bite", false)
		crafted(function(bag)
			bag.stock = {}
			bag.equipped = nil
			bag.feast = true
			return bag
		end, "empty stock, only the last committed purchase (Bread Bite)", "bread_bite", nil, true)
		crafted(function(bag)
			bag.stock = { bread_bite = 1 }
			bag.equipped = "glow_rings"
			bag.feast = false
			bag.lastPurchase = nil
			return bag
		end, "equipped bait that was never bought", "bread_bite", nil, false)
		crafted(function(bag)
			bag.stock = {}
			bag.equipped = nil
			bag.feast = false
			bag.lastPurchase = nil
			return bag
		end, "nothing ever bought", "", nil, false)
		local all = {}
		for _, zone in ipairs(D.zones) do
			table.insert(all, zone[3])
		end
		table.sort(all)
		crafted(function(bag)
			bag.stock = {}
			for _, zone in ipairs(D.zones) do
				bag.stock[zone[3]] = 0
			end
			bag.equipped = nil
			bag.feast = false
			bag.lastPurchase = nil
			return bag
		end, "prefilled with twelve zeros", table.concat(all, ","), nil, false)
		T.note("M2: a stock table prefilled with twelve zeros loads as twelve owned baits. This is decision 5 of the contract (every key, even at 0, is an owned bait, because this game's server only ever wrote a key after a purchase or a Studio preview); the handoff's other branch (prefilled schema: no SparseHistory) does not apply to this game's saves.")
	end)

	T.case("M3 the kit's migration functions on drafts (BaitService.Migrate / SparseHistory, when exposed): prefilled zeros WITHOUT a history own nothing, WITH the sparse history own everything; positive counts and the last purchase always own; repeating is the identity", function()
		local w = K.open(ctx, {})
		local Service = w.BaitService
		if type(Service.Migrate) ~= "function" or type(Service.SparseHistory) ~= "function" then
			T.note("M3: BaitService.Migrate / SparseHistory are not exposed under the kit's names; the migration is judged through real loads (M1, M2) only")
			return
		end
		-- the kit's draft holds the bag under `Bait`; this game's profile under `bait`: probe which one
		local KEY = nil
		for _, key in ipairs({ "bait", "Bait" }) do
			local ok, out = pcall(Service.Migrate, { [key] = { stock = { kelp_roll = 1 } } })
			if ok and type(out) == "table" and type(out.owned) == "table" and out.owned.kelp_roll == true then
				KEY = key
				break
			end
		end
		if not T.ok(KEY ~= nil, "Migrate takes a draft whose bag is under `bait` (or the kit's `Bait`): a positive count owns") then
			return
		end
		local function run(bag, history)
			local draft = { [KEY] = copy(bag) }
			local verified = nil
			if history then
				verified = Service.SparseHistory(draft)
			end
			local out = Service.Migrate(draft, verified)
			local again = copy(out)
			local out2 = Service.Migrate(draft, verified)
			return out, out2, again
		end
		local zeros = { stock = {} }
		for _, zone in ipairs(D.zones) do
			zeros.stock[zone[3]] = 0
		end
		local a = run(zeros, false)
		if not T.ok(a ~= nil, "Migrate accepts a draft") then
			return
		end
		T.eq(ctx.ownedList(a.owned), "", "prefilled zeros without a history: nothing owned (the kit's placeholder rule)")
		local b = run(zeros, true)
		local count = 0
		for _ in pairs(b and b.owned or {}) do
			count += 1
		end
		T.eq(count, 12, "prefilled zeros with SparseHistory: all twelve owned")
		local c, c2, cCopy = run({ stock = { kelp_roll = 2, reef_shrimp = 0 }, equipped = "reef_shrimp", feast = true, lastPurchase = { serial = 4, id = "bread_bite", cost = "40" } }, false)
		T.eq(ctx.ownedList(c.owned), "bread_bite,kelp_roll", "positive count + last purchase own; a bare zero does not without a history")
		T.eq(c.equipped, nil, "an equipped bait that is not owned is cleared")
		T.eq(c.feast, true, "Feast preference kept")
		T.eq(c.stock, nil, "stock removed")
		T.ok(type(c.lastPurchase) == "table" and c.lastPurchase.serial == 4 and c.lastPurchase.id == "bread_bite" and c.lastPurchase.permanent == true, "lastPurchase kept as a permanent purchase")
		local diffs = {}
		K.deepEqual(cCopy, c2, "bag", diffs)
		T.ok(#diffs == 0, "repeating Migrate is the identity", table.concat(diffs, "; "))
	end)

	T.case("M4 acceptance 2, one disconnected transaction and a retry, on a live-mode server with a data store: store down = the purchase is refused and nothing is debited or owned; the retry buys once; a write whose answer is lost is folded in exactly once (one debit, owned, equipped) and a repeated tap never debits again; a rejoin shows the same", function()
		local w = K.open(ctx, { isStudio = false, store = "memory" })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		K.sellAll(w, p)
		T.ok(w.Profile.setLanded(profile, 200), "landed 200 m")
		T.ok(w.Profile.setCoins(profile, w.time, "1000000"), "$1,000,000")
		-- the store is down
		w.backend.fail = "before"
		local got, why = K.market(w, p, "buy", "kelp_roll", "200000")
		task.wait(0.2)
		w.backend.fail = nil
		T.eq(got, nil, "store down: the purchase is refused")
		T.ok(why ~= nil, "store down: with a reason", K.show(why))
		local doc = w.backend.docs.u_41
		local stored = doc and bagOf(doc.data)
		T.ok(not (stored and stored.owned and stored.owned.kelp_roll), "store down: nothing owned in the store")
		-- the retry
		got, why = K.market(w, p, "buy", "kelp_roll", "200000")
		if got == nil then
			got, why = K.market(w, p, "buy", "kelp_roll", "200000")
		end
		T.ok(type(got) == "table" and got.cash == "800000" and got.equipped == "kelp_roll", "the retry buys once: $800,000 left, equipped", got and K.show(got.cash) or ("nil, " .. tostring(why)))
		doc = w.backend.docs.u_41
		T.eq(doc.data.coins, "800000", "stored: one debit")
		T.eq(ctx.ownedList(bagOf(doc.data).owned), "kelp_roll", "stored: owned")
		-- the write lands, the answer is lost
		w.backend.fail = "after"
		w.backend.failRead = true
		got, why = K.market(w, p, "buy", "reef_shrimp", "1600")
		task.wait(0.2)
		w.backend.fail = nil
		w.backend.failRead = false
		doc = w.backend.docs.u_41
		T.eq(doc.data.coins, "798400", "answer lost: the store has the debit")
		T.eq(ctx.ownedList(bagOf(doc.data).owned), "kelp_roll,reef_shrimp", "answer lost: the store has the ownership")
		-- taps after it: the lost write is folded in, never a second debit
		for i = 1, 3 do
			got, why = K.market(w, p, "buy", "reef_shrimp", "1600")
		end
		local state = K.market(w, p, "read")
		if T.ok(type(state) == "table", "the shop answers again after the lost answer", tostring(why)) then
			T.eq(state.cash, "798400", "exactly one debit of $1,600 after the retries")
			T.eq(ctx.ownedList(state.owned), "kelp_roll,reef_shrimp", "owned after the retries")
			T.eq(state.equipped, "reef_shrimp", "equipped after the retries")
		end
		T.eq(w.backend.docs.u_41.data.coins, "798400", "stored: still exactly one debit")
		T.eq(profile.coins, "798400", "the live profile agrees with the store")
		-- a baited slam while the store is down: either refused (the old server's rule) or delivered as
		-- an ordinary in-session catch; in both cases exactly once, and the bait stays
		local function settle()
			task.wait(0.3)
			w.fire("Sync", p)
			local okSave = w.Store.save(41)
			return okSave == true, w.backend.docs.u_41
		end
		local seq = 1
		local function slam(label, failure)
			seq += 1
			local results, catches = w.count("Result", p), profile.catches
			local storedBefore = w.backend.docs.u_41.data.catches
			if failure then
				w.backend.fail = failure
				w.backend.failRead = failure == "after"
			end
			w.fire("Begin", p, seq)
			w.wait(0.5)
			w.fire("Release", p, seq, 550, false)
			task.wait(1.3)
			w.backend.fail = nil
			w.backend.failRead = false
			local delivered = w.count("Result", p) - results
			local r = delivered > 0 and w.last("Result", p) or nil
			T.ok(delivered <= 1, label .. ": at most one Result", tostring(delivered))
			-- a repeated Release never gives a second catch
			w.fire("Release", p, seq, 550, false)
			w.fire("Release", p, seq, 550, false)
			task.wait(0.3)
			T.ok(w.count("Result", p) - results <= 1, label .. ": a repeated Release gives no second Result", tostring(w.count("Result", p) - results))
			local saved, stored = settle()
			T.ok(saved, label .. ": the profile can be saved once the store answers again")
			local now = w.count("Result", p) - results
			T.ok(profile.catches - catches <= 1, label .. ": at most one catch in the live profile", tostring(profile.catches - catches))
			T.ok(stored.data.catches - storedBefore <= 1, label .. ": at most one more catch in the store", tostring(stored.data.catches - storedBefore))
			T.eq(stored.data.catches, profile.catches, label .. ": the store and the live profile agree on the number of catches")
			T.eq(bagOf(stored.data).equipped, "reef_shrimp", label .. ": the bait is still equipped in the store (never consumed)")
			T.eq(ctx.ownedList(bagOf(stored.data).owned), "kelp_roll,reef_shrimp", label .. ": and still owned")
			if r ~= nil and r.seq == seq then
				T.eq(r.baitId, "reef_shrimp", label .. ": the delivered Result is the baited slam")
				local pending = stored.data.pendingCatch
				T.ok(type(pending) == "table" and pending.uid == r.uid and pending.yieldPct == r.yieldPct and pending.size == r.size and pending.mutation == r.mutation and (pending.tier == r.tierName or pending.tier == r.tier), label .. ": the stored pending copy is the Result's copy (uid, rarity, size, mutation, yield): never rerolled", pending and (K.show(pending.uid) .. " " .. K.show(pending.tier) .. " " .. K.show(pending.yieldPct)) or "nil")
			end
			-- clear the way for the next slam
			if type(profile.pendingCatch) == "table" then
				local last = w.last("Result", p)
				w.wait(30)
				w.fire("Decision", p, last.catchId, "Release")
			end
			return delivered, r
		end
		local downDelivered = slam("store down", "before")
		if downDelivered == 1 then
			T.note("M4 (observation, not judged a failure): with the data store DOWN a baited manual slam is still delivered. It commits in the session like an ordinary catch (nothing is spent any more) and reaches the store with the next save; the pre-phase-17 server refused such a slam (SaveFailed) because a portion had to be spent in the same write. The handoff's adapter table says 'return the committed full profile or raise on ambiguous failure ... Deliver after commit': the lead may want this decision stated.")
		end
		local upDelivered = slam("store up", nil)
		T.eq(upDelivered, 1, "store up: the baited slam is delivered")
		slam("answer lost", "after")
		-- rejoin
		w.leave(p)
		local backend, at = w.backend, w.time
		local coins = backend.docs.u_41.data.coins
		w.close()
		local w2 = K.open(ctx, { isStudio = false, backend = backend, jobId = "job-2" })
		w2.time = at + 600
		local p2 = w2.join(41)
		local state2 = K.market(w2, p2, "read")
		if T.ok(type(state2) == "table", "the shop after the rejoin") then
			T.eq(state2.cash, coins, "rejoin: the stored wallet")
			T.eq(ctx.ownedList(state2.owned), "kelp_roll,reef_shrimp", "rejoin: owned")
			T.eq(state2.equipped, "reef_shrimp", "rejoin: equipped")
		end
	end)

	T.case("M5 old copies and old callers: a pending catch of the old server (a crash right after a 100x slam) is settled once with its historical rate and legacy rarity; the tank of the old save earns exactly its old total after the migration", function()
		-- the old server: a 100x slam stores the pending catch in the same write; that document is the crash
		local w = K.openOld(ctx, { store = "memory" })
		local p = w.join(41)
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		w.fire("Preview", p, "strength", 150)
		w.fire("Preview", p, "charges", 2)
		assert(w.Store.save(41) == true, "old server: save failed")
		w.fire("Preview", p, "yieldTicket", 9001)
		w.fire("Begin", p, 2, { boosted = true })
		w.fire("Release", p, 2, 100, false)
		local slam = w.last("Result", p)
		assert(slam and slam.seq == 2 and slam.boosted == true, "old server: no 100x Result")
		local crash = copy(w.backend.docs.u_41)
		assert(type(crash.data.pendingCatch) == "table", "old server: no stored pending catch")
		local at = w.time
		local oldRate, oldPayout = slam.rate, slam.payout
		w.close()
		local f = K.fish(D, slam.speciesId)
		local w2 = load(crash, at + 500, {})
		local p2 = w2.join(41)
		local profile = w2.LiftService.getProfile(p2)
		if not T.ok(type(profile) == "table" and profile.schema == 6, "the crash document loads as schema 6", table.concat(w2.warnings, " | ")) then
			return
		end
		-- the pending catch: still pending, or already settled into a free slot (as the old server did on a load)
		local holder, where, index = nil, nil, nil
		if type(profile.pendingCatch) == "table" then
			holder, where = profile.pendingCatch, "pendingCatch"
		end
		local seen = holder and 1 or 0
		for i, slot in ipairs(profile.slots) do
			if slot and (slot.speciesId or slot.id) == slam.speciesId then
				holder, where, index = slot, "slot " .. i, i
				seen += 1
			end
		end
		T.eq(seen, 1, "the pending copy exists exactly once after the load")
		if T.ok(holder ~= nil, "the pending copy was kept") then
			T.eq(holder.speciesId or holder.id, slam.speciesId, where .. ": species")
			T.eq(holder.size, slam.size, where .. ": size")
			T.eq(holder.mutation, slam.mutation, where .. ": mutation")
			T.eq(holder.yieldPct, slam.yieldPct, where .. ": yieldPct (never rerolled)")
			T.ok(holder.tier == TIERS[f.index] or holder.tier == f.index or holder.tierName == TIERS[f.index], where .. ": legacy rarity " .. TIERS[f.index], K.show(holder.tier))
			local okRate, rate = pcall(w2.CatchMath.rate, holder, 0)
			T.eq(okRate and rate or ("ERROR " .. tostring(rate)), oldRate, where .. ": CatchMath.rate(the saved copy) = the rate the old server showed")
			if index then
				local row = w2.snap(p2).slots[index]
				T.ok(type(row) == "table" and row.rate == oldRate and row.tierName == TIERS[f.index], where .. ": the tank row shows the historical rate and the legacy rarity", row and (K.show(row.rate) .. " " .. K.show(row.tierName)) or "empty")
			end
		end
		T.eq(profile.catches, crash.data.catches, "the catch is counted once")
		T.eq(profile.LuckyShop.charges, crash.data.LuckyShop.charges, "the 100x charge is not spent twice")
	end)

	T.case("M6 the 100x slam keeps its charge debit inside the one transaction (live-mode server with a data store): store down = no Result, no charge spent, no catch; store up = one catch, one charge, the v2 copy (its rolled rarity) stored in the same write; the equipped bait is neither used nor lost", function()
		local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
		local w = K.open(ctx, { isStudio = false, store = "memory" })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		K.sellAll(w, p)
		w.Profile.setLanded(profile, 200)
		w.Profile.setCoins(profile, w.time, "200000")
		local got = K.market(w, p, "buy", "kelp_roll", "200000")
		T.ok(type(got) == "table" and got.equipped == "kelp_roll", "Kelp Roll bought")
		local key = nil
		for k, product in pairs(w.Products) do
			if type(product) == "table" and product.kind == "slam" and (key == nil or product.count < w.Products[key].count) then
				key = k
			end
		end
		T.eq(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products[key].id, PurchaseId = "v17-1" }), GRANTED, "100x charges through the receipt handler")
		local charges = profile.LuckyShop.charges
		T.ok(charges >= 1, "charges granted", tostring(charges))
		local catches, results = profile.catches, w.count("Result", p)
		w.backend.fail = "before"
		w.fire("Begin", p, 2, { boosted = true })
		w.fire("Release", p, 2, 100, false)
		task.wait(1.3)
		w.backend.fail = nil
		T.eq(w.count("Result", p), results, "store down: no Result")
		T.eq(profile.LuckyShop.charges, charges, "store down: no charge spent")
		T.eq(profile.catches, catches, "store down: no catch")
		T.eq(profile.pendingCatch, nil, "store down: nothing pending")
		-- (the knobs, not the queues: the store's transaction runs its transform twice, as UpdateAsync
		-- may, and the server resolves the same seed again each time)
		w.R, w.S = 6, 4
		w.fire("Begin", p, 3, { boosted = true })
		w.fire("Release", p, 3, 100, false)
		task.wait(0.3)
		local r = w.last("Result", p)
		if T.ok(r ~= nil and r.seq == 3 and r.boosted == true, "store up: a 100x slam", "Denied " .. tostring(w.denied(p))) then
			local doc = w.backend.docs.u_41
			T.eq(doc.data.LuckyShop.charges, charges - 1, "stored: one charge spent")
			T.eq(profile.LuckyShop.charges, charges - 1, "live: one charge spent")
			local pending = doc.data.pendingCatch
			T.ok(type(pending) == "table" and pending.uid == r.uid and (pending.tier == r.tier or pending.tier == r.tierName) and pending.yieldPct == r.yieldPct and pending.size == r.size and pending.mutation == r.mutation and pending.depthVersion == 2, "stored in the same write: the v2 copy of the Result (uid, rarity, size, mutation, yield)", pending and (K.show(pending.uid) .. " " .. K.show(pending.tier) .. " v" .. K.show(pending.depthVersion)) or "nil")
			T.eq(r.luck, 100, "luck exactly 100")
			T.eq(r.baitId, nil, "no bait bonus")
			T.eq(r.lureId, "kelp_roll", "the bait stays on the chain")
			T.eq(r.tierName, "Secret", "the harness's rarity draw: a Secret")
			T.eq(r.speciesId, D.zones[r.zoneIndex][8][4][3], "the harness's species ticket 4")
			T.eq(r.rate, D.zones[r.zoneIndex][7][6], "which pays the landing's Secret rate")
			results, catches = w.count("Result", p), profile.catches
			w.fire("Release", p, 3, 100, false)
			w.fire("Begin", p, 3, { boosted = true })
			T.eq(w.count("Result", p), results, "a repeated Release / Begin: no second Result")
			T.eq(profile.LuckyShop.charges, charges - 1, "no second charge")
			T.eq(profile.catches, catches, "no second catch")
			T.eq(bagOf(doc.data).equipped, "kelp_roll", "stored: the bait is still equipped")
		end
		w.R, w.S = nil, nil
	end)

	T.case("M7 a damaged v2 copy in a stored document (a rarity that does not exist, a v2 copy without its rarity, a stage that is not the species' biome) is never silently given another rarity or rate: it is reported (a Store warning or a SaveWarning notice) and the stored value is kept", function()
		-- a version-6 document written by the candidate itself: a Secret Whiskercat and a Common Stag
		local w0 = K.open(ctx, { store = "memory", pier = true })
		local p0 = K.ready(w0, 41)
		w0.fire("Preview", p0, "strength", 150)
		K.catch(w0, p0, { species = CAT, tier = "Secret", ticket = 1 })
		w0.decide(p0, "Dock", 2)
		K.catch(w0, p0, { species = STAG, tier = "Common", ticket = 1 })
		w0.decide(p0, "Dock", 3)
		w0.leave(p0)
		local good, at = copy(w0.backend.docs.u_41), w0.time
		w0.close()
		if not T.ok(good.version == 6 and type(good.data.slots[2]) == "table" and good.data.slots[2].depthVersion == 2, "a version-6 document with a v2 copy in slot 2") then
			return
		end
		local was = good.data.slots[2].tier
		local bads = {
			{ name = "a rarity that does not exist", field = "tier", value = "Mythic" },
			{ name = "a rarity index out of range", field = "tier", value = 9 },
			{ name = "a v2 copy without its rarity", field = "tier", value = nil, also = "tierName" },
			{ name = "a stage that is not the species' biome", field = "stage", value = 7 },
		}
		for _, bad in ipairs(bads) do
			local doc = copy(good)
			doc.lock = nil
			doc.data.slots[2][bad.field] = bad.value
			if bad.also then
				doc.data.slots[2][bad.also] = nil
			elseif bad.field == "tier" and doc.data.slots[2].tierName ~= nil then
				doc.data.slots[2].tierName = bad.value
			end
			local w = K.open(ctx, { store = "memory", jobId = "job-bad", pier = true })
			w.backend.docs.u_41 = doc
			w.time = at + 60
			local p = w.join(41)
			local profile = w.LiftService.getProfile(p)
			local snap = w.last("Snapshot", p)
			local reported = #w.warnings > 0 or w.count("Notice", p, "SaveWarning") > 0
			local slot = profile and profile.slots[2] or nil
			local row = snap and snap.slots and snap.slots[2] or nil
			local silently = profile ~= nil and type(slot) == "table" and slot[bad.field] ~= bad.value and not reported
			T.ok(not silently, bad.name .. ": NOT silently replaced by a valid value", "slot 2." .. bad.field .. " became " .. K.show(slot and slot[bad.field]) .. " (rate " .. K.show(row and row.rate) .. ") with no warning and no notice")
			T.ok(reported, bad.name .. ": reported (a Store warning or Notice SaveWarning)", "warnings: " .. #w.warnings .. ", SaveWarning notices: " .. w.count("Notice", p, "SaveWarning") .. "; session " .. (profile and "started" or "refused") .. "; row 2 = " .. K.show(row and row.tierName) .. " at " .. K.show(row and row.rate))
			if type(row) == "table" and bad.field == "tier" then
				T.ok(row.rate ~= "5000" or reported, bad.name .. ": the Secret copy is not quietly paid as a Common", K.show(row.rate))
			end
			if profile then
				pcall(w.Store.save, 41)
				w.leave(p)
			end
			local stored = w.backend.docs.u_41
			local kept = stored and stored.data and stored.data.slots and stored.data.slots[2]
			local inBackup = false
			if type(stored) == "table" and bad.value ~= nil then
				inBackup = string.find(H.JSON.encode(stored), H.JSON.encode(bad.value), 1, true) ~= nil
			end
			T.ok((type(kept) == "table" and kept[bad.field] == bad.value) or inBackup, bad.name .. ": the stored document still holds the damaged record (itself or a kept copy), not a repaired one", "stored slot 2." .. bad.field .. " = " .. K.show(type(kept) == "table" and kept[bad.field] or kept) .. " (was " .. K.show(was) .. ")")
			T.note("M7 " .. bad.name .. ": session " .. (profile and "started" or "refused") .. "; warnings = " .. #w.warnings .. (w.warnings[1] and (" (" .. string.sub(w.warnings[1], 1, 160) .. ")") or "") .. "; live slot 2." .. bad.field .. " = " .. K.show(slot and slot[bad.field]) .. "; row 2 " .. K.show(row and row.tierName) .. " at " .. K.show(row and row.rate))
			w.close()
			task.wait()
		end
	end)
end
