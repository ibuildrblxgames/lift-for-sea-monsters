--!nonstrict
-- Econ12Verify.Phase16: the rules phase 16 changed on purpose, checked independently of the game's
-- own tests, through the sandboxed world's remotes and against LITERAL weights written here.
--   A1  AUTO uses the equipped bait (one portion, base + bonus; never Perfect, never Royal Feast)
--   A2  AUTO with food and a data store: a failed or retried save never double-spends
--   A3  Result.oddsN / oddsText = the product of the rolls that really happened (and the first catch)
--   A4  CatchMath.specimenOdds / oddsText as pure functions: all 864 specimens of five pools
--   A5  pure presentation: against the pre-phase-16 server (ServerStorage.PrePhase16ServerBackup) the
--       same scripted visit gives the same rolls, awards and saved profile; only the caption differs
return function(ctx)
	local T, K = ctx.T, ctx.K
	local H = ctx.H
	local KOI = "01-Sunstar-Koi"

	local TIERS = { 66000, 24000, 8000, 1800, 199, 1 } -- Rare and up are multiplied by the lift's luck
	local SIZE = { Standard = 8500, Large = 1250, Giant = 240, Colossal = 10 }
	local MUTATION = { Natural = 9600, Gilded = 300, Prismatic = 90, Celestial = 10 }
	local YIELD = { [100] = 3000, [115] = 1800, [130] = 1200, [150] = 1200, [175] = 1000, [200] = 800, [250] = 500, [300] = 300, [400] = 200 }
	local SIZES = { "Standard", "Large", "Giant", "Colossal" }
	local MUTATIONS = { "Natural", "Gilded", "Prismatic", "Celestial" }
	local PCTS = { 100, 115, 130, 150, 175, 200, 250, 300, 400 }
	local LAST_TICKET = { 3000, 4800, 6000, 7200, 8200, 9000, 9500, 9800, 10000 } -- the last ticket of each earnings roll
	local SIZE_U = { Standard = 0.849, Large = 0.851, Giant = 0.9751, Colossal = 0.9991 } -- just inside each band
	local MUTATION_U = { Natural = 0.959, Gilded = 0.961, Prismatic = 0.9901, Celestial = 0.9991 }

	local function near(a, b)
		return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= 1e-11 * math.max(math.abs(a), math.abs(b))
	end
	local function share(tier, L)
		local total = 0
		for i, weight in ipairs(TIERS) do
			total += (i >= 3 and weight * L or weight)
		end
		return (tier >= 3 and TIERS[tier] * L or TIERS[tier]) / total
	end
	-- my own "1 in N" (the contract: whole with thousands separators from 100 up, at most two decimals below)
	local function caption(n)
		if n >= 99.995 then
			local digits = string.format("%d", math.floor(n + 0.5))
			local out = ""
			while #digits > 3 do
				out = "," .. string.sub(digits, -3) .. out
				digits = string.sub(digits, 1, -4)
			end
			return "1 in " .. digits .. out
		end
		local cents = math.floor(n * 100 + 0.5)
		local whole, rest = math.floor(cents / 100), cents % 100
		if rest == 0 then
			return "1 in " .. whole
		elseif rest % 10 == 0 then
			return "1 in " .. whole .. "." .. rest / 10
		end
		return "1 in " .. whole .. "." .. string.format("%02d", rest)
	end
	local function lifter(w, p)
		local seq = 0
		return function(options, hold)
			seq += 1
			if options then
				w.fire("Begin", p, seq, options)
			else
				w.fire("Begin", p, seq)
			end
			w.wait(hold or 0.5)
			w.fire("Release", p, seq, (hold or 0.5) * 1000 + 50, false)
			local r = w.last("Result", p)
			if r == nil or r.seq ~= seq then
				error("lift " .. seq .. " gave no Result (Denied: " .. tostring(w.denied(p)) .. ")", 0)
			end
			return r, seq
		end
	end
	-- the Result's figure against the literal weights; scripted = the first catch
	local function figure(r, label, scripted)
		local chance = share(r.tier, r.luck) * YIELD[r.yieldPct] / 10000
		if not scripted then
			chance *= (SIZE[r.size] / 10000) * (MUTATION[r.mutation] / 10000)
		end
		local n = 1 / chance
		T.ok(near(r.oddsN, n), label .. ": oddsN is 1 / (the product of the real chances)", "expected " .. tostring(n) .. ", got " .. tostring(r.oddsN))
		T.ok(type(r.oddsN) == "number" and r.oddsN >= 1, label .. ": oddsN >= 1")
		T.eq(r.oddsText, caption(n), label .. ": oddsText")
		T.ok(r.oddsText ~= "1 in 1", label .. ": never '1 in 1'")
		T.ok(near(r.chance, share(r.tier, r.luck)) and near(r.percent, 100 * share(r.tier, r.luck)), label .. ": chance / percent are still the rarity's own odds")
		T.eq(r.oneIn, math.max(1, math.floor(1 / share(r.tier, r.luck) + 0.5)), label .. ": oneIn is still the rarity's own")
		return n
	end

	T.case("A1 (phase 16) AUTO uses the equipped bait: one portion per committed AUTO lift and luck = base + the food's bonus (+1, +2, +22), never the Perfect x1.5 and never Royal Feast; a bare chain or a restricted player = the base and nothing spent; the 100x slam is exactly 100 and spends no portion; the scripted first catch never uses food; the last portion clears the selection", function()
		local w = K.open(ctx, { pier = true })
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		local lift = lifter(w, p)
		w.U = 0.5
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 2 })
		w.fire("Shop", p, "baitEquip", "bread_bite")
		T.eq(profile.bait.equipped, "bread_bite", "food on the chain before the first catch")
		local first = lift({ auto = true })
		T.ok(first.first == true and first.speciesId == KOI and first.baitId == nil and first.portionsLeft == nil, "the scripted first catch uses no food")
		T.eq(profile.bait.stock.bread_bite, 2, "the first catch spends no portion")
		w.decide(p, "Dock", 1)
		for _, row in ipairs({ { "bread_bite", 1, 0 }, { "reef_shrimp", 2, 50 }, { "cosmic_starfruit", 22, 500000 } }) do
			local id, bonus, depth = row[1], row[2], row[3]
			w.fire("Preview", p, "landed", depth)
			w.fire("Preview", p, "stock", { id = id, n = 3 })
			w.fire("Shop", p, "baitEquip", id)
			local snap = w.snap(p)
			T.eq(snap.luck.auto, 2 + bonus, id .. ": snapshot.luck.auto = base + bonus")
			T.eq(snap.luck.normal, 2 + bonus, id .. ": snapshot.luck.normal")
			T.eq(snap.luck.perfect, (2 + bonus) * 1.5, id .. ": snapshot.luck.perfect")
			w.fire("Shop", p, "baitQuote", id)
			local quoted, quote = w.last("BaitOffer", p)
			if T.ok(quoted == id and type(quote) == "table" and type(quote.pools) == "table" and type(quote.pools.auto) == "table", id .. ": the quote carries pools.auto") then
				T.eq(quote.pools.auto.multiplier, 2 + bonus, id .. ": the quoted AUTO luck")
				T.ok(near(quote.pools.auto.outcomes[1].percent, 100 * share(1, 2 + bonus)), id .. ": the quoted AUTO pool is the pool at base + bonus")
				T.eq(quote.luck.auto, 2 + bonus, id .. ": quote.luck.auto")
			end
			local catches = profile.catches
			local r = lift({ auto = true }, 1.1) -- released where a manual slam would be a Perfect
			T.eq(r.auto, true, id .. ": an AUTO lift")
			T.eq(r.baitId, id, id .. ": the Result names the food")
			T.eq(r.luck, 2 + bonus, id .. ": rolled at base + bonus")
			T.eq(r.normalLuck, 2 + bonus, id .. ": normalLuck")
			T.eq(r.perfect, false, id .. ": never a Perfect")
			T.eq(r.timingLuck, 1, id .. ": no timing luck")
			T.eq(r.feast, false, id .. ": no Feast")
			T.eq(r.portionsLeft, 2, id .. ": portionsLeft")
			T.eq(profile.bait.stock[id], 2, id .. ": exactly one portion spent")
			T.eq(profile.catches, catches + 1, id .. ": one catch")
			T.ok(near(r.percent, 100 * share(r.tier, 2 + bonus)), id .. ": the rarity's chance is the pool's at base + bonus")
			T.ok(type(profile.pendingCatch) == "table" and profile.pendingCatch.uid == r.uid and profile.pendingCatch.paid == true, id .. ": the catch is saved, marked paid-derived")
			w.decide(p, "Release")
			-- the same loadout by hand, on a Perfect: x1.5
			local manual = lift(nil, 1.1)
			T.ok(manual.auto == false and manual.perfect == true and manual.luck == (2 + bonus) * 1.5 and manual.baitId == id and manual.portionsLeft == 1, id .. ": a manual Perfect slam is (base + bonus) x 1.5 and spends the next portion")
			w.decide(p, "Release")
		end
		-- Royal Feast owned and on, Aurora Pearl: manual slams double, AUTO does not
		w.fire("Preview", p, "aurora", true)
		w.fire("Preview", p, "feastOwned", true)
		w.fire("Shop", p, "feastSet", true)
		local snap = w.snap(p)
		T.ok(snap.luck.feast == true and snap.luck.normal == 54 and snap.luck.perfect == 81, "Feast + Aurora + Cosmic Starfruit: manual 54 / 81")
		T.eq(snap.luck.auto, 27, "... and AUTO 5 + 22")
		-- a 100x slam: exactly 100, nothing spent
		w.fire("Preview", p, "charges", 1)
		local slam = lift({ boosted = true })
		T.ok(slam.boosted == true and slam.luck == 100 and slam.multiplier == 100 and slam.baitId == nil and slam.auto == false, "a 100x slam is exactly 100 and uses no food")
		T.eq(profile.bait.stock.cosmic_starfruit, 1, "the 100x slam spends no portion")
		T.eq(profile.bait.equipped, "cosmic_starfruit", "the 100x slam leaves the food on the chain")
		w.decide(p, "Release")
		-- a restricted player
		w.policyMode = "block"
		w.fire("Preview", p, "eligible", nil)
		T.eq(w.snap(p).luck.auto, 5, "restricted: snapshot.luck.auto is the base")
		local closed = lift({ auto = true })
		T.ok(closed.auto == true and closed.baitId == nil and closed.luck == 5 and closed.portionsLeft == nil, "restricted: a base-luck AUTO lift")
		T.eq(profile.bait.stock.cosmic_starfruit, 1, "restricted: nothing spent")
		w.decide(p, "Release")
		w.policyMode = "allow"
		w.fire("Preview", p, "eligible", nil)
		-- the last portion: rolled with the food, then the chain is bare
		local last = lift({ auto = true })
		T.ok(last.auto == true and last.baitId == "cosmic_starfruit" and last.luck == 27 and last.feast == false and last.portionsLeft == 0, "the last portion: 5 + 22, no Feast")
		snap = w.last("Snapshot", p)
		T.ok(snap.baitShop.equipped == nil and snap.baitShop.portions == 0, "the last portion cleared the selection")
		T.eq(snap.luck.auto, 5, "bare again: AUTO is the base")
		w.decide(p, "Release")
		local bare = lift({ auto = true })
		T.ok(bare.auto == true and bare.baitId == nil and bare.luck == 5 and bare.feast == false, "a bare-chain AUTO lift: the base, no Feast")
		T.eq(profile.bait.stock.cosmic_starfruit, 0, "nothing below zero")
		T.ok(profile.bait.stock.bread_bite == 1 and profile.bait.stock.reef_shrimp == 1, "the other foods are untouched")
	end)

	T.case("A2 (phase 16) AUTO with food and a data store: catch + debit are one write; a store that is down spends nothing; a retried save and a repeated Release never spend twice; a lost answer is folded in once", function()
		local w = K.open(ctx, { store = "memory" })
		local p = K.ready(w, 41)
		local profile = w.LiftService.getProfile(p)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
		w.fire("Shop", p, "baitEquip", "bread_bite")
		w.U = 0.5
		local function stored()
			return w.backend.docs.u_41.data
		end
		local function begin(seq, ticket)
			w.fire("Preview", p, "yieldTicket", ticket)
			w.fire("Begin", p, seq, { auto = true })
			w.wait(0.5)
			w.fire("Release", p, seq, 550, false)
		end
		begin(2, 4800)
		local one = w.last("Result", p)
		if not T.ok(one ~= nil and one.seq == 2 and one.auto == true and one.baitId == "bread_bite", "an AUTO lift with food on a saved profile") then
			return
		end
		T.eq(one.portionsLeft, 4, "portionsLeft 4")
		T.eq(one.yieldPct, 115, "ticket 4800 = 115 %")
		T.ok(stored().bait.stock.bread_bite == 4 and stored().pendingCatch.uid == one.uid and stored().pendingCatch.yieldPct == 115, "the store holds the debit and the catch after one write")
		w.decide(p, "Release")
		local catches, results = profile.catches, w.count("Result", p)
		-- the store is down
		w.backend.fail = "before"
		begin(3, 10000)
		task.wait(1.3)
		w.backend.fail = nil
		T.eq(w.denied(p), "SaveFailed", "store down: Denied SaveFailed")
		T.ok(profile.bait.stock.bread_bite == 4 and stored().bait.stock.bread_bite == 4, "store down: no portion spent, live or stored")
		T.ok(profile.catches == catches and profile.pendingCatch == nil and w.count("Result", p) == results, "store down: no catch, no Result")
		-- the write lands, the answer is lost, the retry with the same serial finds it
		w.backend.fail = "after"
		w.backend.failRead = true
		begin(4, 9001)
		w.fire("Release", p, 4, 550, false)
		w.fire("Release", p, 4, 550, false)
		w.backend.fail = nil
		w.backend.failRead = false
		w.Y = 1
		task.wait(1.4)
		w.Y = nil
		local two = w.last("Result", p)
		if T.ok(two ~= nil and two.seq == 4 and two.auto == true and two.baitId == "bread_bite", "the retried AUTO lift gives its Result") then
			T.eq(two.yieldPct, 250, "the roll of the first attempt (ticket 9001 = 250 %), not a second one")
			T.eq(two.portionsLeft, 3, "portionsLeft 3")
		end
		T.eq(w.count("Result", p), results + 1, "one Result for three Release messages")
		T.ok(profile.bait.stock.bread_bite == 3 and stored().bait.stock.bread_bite == 3, "one portion, not two")
		T.eq(profile.catches, catches + 1, "one catch, not two")
		w.decide(p, "Release")
		-- nobody can confirm the write: refused now, folded in exactly once later
		w.backend.fail = "after"
		w.backend.failRead = true
		begin(5, 10000)
		task.wait(1.4)
		w.backend.fail = nil
		w.backend.failRead = false
		T.eq(w.denied(p), "SaveFailed", "unconfirmed: Denied SaveFailed")
		T.ok(stored().bait.stock.bread_bite == 2 and profile.bait.stock.bread_bite == 3, "the store has the debit; the live profile does not know yet")
		w.fire("Preview", p, "coins", 40)
		w.fire("Shop", p, "baitQuote", "bread_bite")
		local _, q = w.last("BaitOffer", p)
		w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q and q.key })
		T.eq(profile.bait.stock.bread_bite, 7, "after the next write: 3 - 1 + 5 = 7 (the lost debit counted once)")
		T.eq(profile.catches, catches + 2, "its catch counted once")
		local copies = 0
		for i = 1, #profile.slots do
			if profile.slots[i] and profile.slots[i].yieldPct == 400 then
				copies += 1
			end
		end
		T.eq(copies, 1, "exactly one copy of the folded catch (400 %) in the tank")
	end)

	T.case("A3 (phase 16) Result.oddsN / oddsText: 1 / (species share in the rolled pool x size x mutation x earnings roll) for 36 real lifts covering every size, mutation, yield and rarity on manual, Perfect, AUTO, baited, AUTO-with-food and 100x lifts; the scripted first catch counts only species share x earnings roll; a creature outside the rolled pool gets no figure", function()
		local w = K.open(ctx)
		local p = w.join(41)
		local profile = w.LiftService.getProfile(p)
		local lift = lifter(w, p)
		-- the scripted first catch, ticket 9800 = 300 %
		w.fire("Preview", p, "yieldTicket", 9800)
		local first = lift()
		T.ok(first.first == true and first.size == "Standard" and first.mutation == "Natural" and first.yieldPct == 300 and first.luck == 3, "the scripted first catch (a Perfect at base 2: luck 3)")
		local n = figure(first, "first catch", true)
		T.ok(near(n, 1 / (0.55 * 0.03)), "first catch: 1 / (0.55 x 0.03)")
		T.eq(first.oddsText, "1 in 60.61", "first catch at 300 %")
		w.decide(p, "Dock", 1)
		w.fire("Preview", p, "stock", { id = "bread_bite", n = 500 })
		w.fire("Preview", p, "charges", 40)
		local kinds = { "manual", "perfect", "auto", "baited", "autoBait", "boosted" }
		local luckOf = { manual = 2, perfect = 3, auto = 2, baited = 3, autoBait = 3, boosted = 100 }
		-- the uniform that rolls rarity k in the pool at luck L (the middle of its band)
		local function tierU(k, L)
			local total, before = 0, 0
			for i, weight in ipairs(TIERS) do
				local x = i >= 3 and weight * L or weight
				total += x
				if i < k then
					before += x
				end
			end
			local own = k >= 3 and TIERS[k] * L or TIERS[k]
			return (before + own / 2) / total
		end
		local seen = { size = {}, mutation = {}, pct = {}, tier = {} }
		for i = 0, 35 do
			local kind = kinds[i % 6 + 1]
			local size, mutation = SIZES[i % 4 + 1], MUTATIONS[math.floor(i / 4) % 4 + 1]
			local pct = PCTS[i % 9 + 1]
			local tier = (i + math.floor(i / 6)) % 6 + 1
			local label = "lift " .. i .. " " .. kind .. " " .. size .. "/" .. mutation .. "/" .. pct
			local food = kind == "baited" or kind == "autoBait"
			w.fire("Shop", p, "baitEquip", food and "bread_bite" or false)
			w.variants = { SIZE_U[size], MUTATION_U[mutation] }
			w.fire("Preview", p, "yieldTicket", LAST_TICKET[i % 9 + 1])
			w.U = tierU(tier, luckOf[kind])
			local options = nil
			if kind == "auto" or kind == "autoBait" then
				options = { auto = true }
			elseif kind == "boosted" then
				options = { boosted = true }
			end
			local r = lift(options, kind == "perfect" and 1.1 or 0.5)
			T.ok(r.size == size and r.mutation == mutation and r.yieldPct == pct and r.tier == tier, label .. ": the specimen the streams rolled", tostring(r.size) .. "/" .. tostring(r.mutation) .. "/" .. tostring(r.yieldPct) .. " tier " .. tostring(r.tier))
			T.eq(r.luck, luckOf[kind], label .. ": the luck of the rolled pool")
			figure(r, label, false)
			local pending = w.last("Snapshot", p).pending
			T.ok(pending ~= nil and pending.oddsText == r.oddsText and pending.oddsN == r.oddsN, label .. ": snapshot.pending carries the figure")
			T.ok(profile.pendingCatch.oddsN == nil and profile.pendingCatch.oddsText == nil, label .. ": the saved record has no caption")
			seen.size[r.size], seen.mutation[r.mutation], seen.pct[r.yieldPct], seen.tier[r.tier] = true, true, true, true
			w.decide(p, "Release")
		end
		local function count(set)
			local c = 0
			for _ in pairs(set) do
				c += 1
			end
			return c
		end
		T.ok(count(seen.size) == 4 and count(seen.mutation) == 4 and count(seen.pct) == 9 and count(seen.tier) == 6, "the sample covered 4 sizes, 4 mutations, 9 yields, 6 rarities")
		-- the figures of the report
		w.fire("Shop", p, "baitEquip", false)
		local function shown(tier, L, size, mutation, ticket, hold)
			w.variants = { SIZE_U[size], MUTATION_U[mutation] }
			w.fire("Preview", p, "yieldTicket", ticket)
			w.U = tierU(tier, L)
			local r = lift(nil, hold)
			w.decide(p, "Release")
			return r.oddsText
		end
		T.eq(shown(1, 3, "Standard", "Natural", 1, 1.1), "1 in 7.43", "Standard Natural 100 % Common on a Perfect bare slam")
		T.eq(shown(1, 2, "Standard", "Natural", 10000), "1 in 102", "a Koi with the 400 % earnings roll")
		T.eq(shown(3, 2, "Giant", "Gilded", 1), "1 in 31,829", "a Giant Gilded Rare")
		T.eq(shown(6, 2, "Standard", "Celestial", 1), "1 in 215,686,275", "a Celestial Secret")
		-- a Studio override that is not in the rolled pool: no figure
		w.fire("Preview", p, "species", "67-Starwish-Bunnyfin")
		local outside = lift()
		T.ok(outside.speciesId == "67-Starwish-Bunnyfin" and outside.oddsN == nil and outside.oddsText == nil, "a creature that was not in the rolled pool gets no figure", tostring(outside.oddsText))
	end)

	T.case("A4 (phase 16) CatchMath.specimenOdds / oddsText as pure functions: every rarity x size x mutation x yield (864) in five pools equals the literal product, the 864 chances add up to 1, the text follows the format; the weights are the ones the rolls use", function()
		local folder = H.sandbox(ctx.server, ctx.shared)
		local ok, err = pcall(function()
			local CatchMath = require(folder.CatchMath)
			local LuckyOdds = require(folder.LuckyOdds)
			local Config = require(folder.Config)
			local Income = require(folder.Income)
			-- the roll tables are the literal ones
			for i, name in ipairs(SIZES) do
				T.ok(Config.tuning.sizes[i].name == name and Config.tuning.sizes[i].weight == SIZE[name], "Config.tuning.sizes[" .. i .. "] = " .. name .. " " .. SIZE[name])
			end
			for i, name in ipairs(MUTATIONS) do
				T.ok(Config.tuning.mutations[i].name == name and Config.tuning.mutations[i].weight == MUTATION[name], "Config.tuning.mutations[" .. i .. "] = " .. name .. " " .. MUTATION[name])
			end
			for i, pct in ipairs(PCTS) do
				T.ok(Income.yields[i].pct == pct and Income.yields[i].weight == YIELD[pct], "Income.yields[" .. i .. "] = " .. pct .. " % " .. YIELD[pct])
				T.eq(Income.rollYield(LAST_TICKET[i]), pct, "the last ticket of " .. pct .. " %")
				T.eq(Income.rollYield(LAST_TICKET[i] - YIELD[pct] + 1), pct, "the first ticket of " .. pct .. " %")
			end
			for name, U in pairs(SIZE_U) do
				T.eq(CatchMath.rollSize(U), name, "rollSize just inside the band of " .. name)
			end
			for name, U in pairs(MUTATION_U) do
				T.eq(CatchMath.rollMutation(U), name, "rollMutation just inside the band of " .. name)
			end
			for _, entry in ipairs({ { 1, 2, 0, false, false, 2 }, { 1, 2, 0, true, false, 3 }, { 4, 2, 4, false, false, 6 }, { 9, 5, 12, true, false, 25.5 }, { 12, 5, 22, true, true, 81 } }) do
				local pool = LuckyOdds.Bait(entry[1], entry[2], entry[3], entry[4], entry[5])
				local L = entry[6]
				local label = "pool zone " .. entry[1] .. " luck " .. L
				T.eq(pool.multiplier, L, label .. ": luck")
				local sum, bad, badText = 0, 0, 0
				for tier = 1, 6 do
					for _, size in ipairs(SIZES) do
						for _, mutation in ipairs(MUTATIONS) do
							for _, pct in ipairs(PCTS) do
								local chance = share(tier, L) * (SIZE[size] / 10000) * (MUTATION[mutation] / 10000) * (YIELD[pct] / 10000)
								local odds = CatchMath.specimenOdds(pool, pool.outcomes[tier].id, size, mutation, pct)
								if type(odds) ~= "table" or not near(odds.n, 1 / chance) or not near(odds.chance, chance) then
									bad += 1
								else
									sum += odds.chance
									if odds.text ~= caption(1 / chance) or odds.text ~= CatchMath.oddsText(odds.n) then
										badText += 1
									end
								end
							end
						end
					end
				end
				T.eq(bad, 0, label .. ": all 864 figures equal the literal product")
				T.eq(badText, 0, label .. ": all 864 texts follow the format")
				T.ok(math.abs(sum - 1) < 1e-9, label .. ": the 864 chances add up to 1", tostring(sum))
			end
			local pool = LuckyOdds.Bait(1, 2, 0, true, false)
			for _, pct in ipairs(PCTS) do
				local odds = CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", pct, true)
				T.ok(type(odds) == "table" and near(odds.n, 1 / (0.55 * YIELD[pct] / 10000)), "scripted first catch at " .. pct .. " %: species share x earnings roll only")
			end
			T.eq(CatchMath.specimenOdds(pool, "67-Starwish-Bunnyfin", "Standard", "Natural", 100), nil, "a creature that is not in the pool: nil")
			T.eq(CatchMath.specimenOdds(pool, KOI, "Standard", "Natural", 123), nil, "a yield that is not on the table: nil")
			for _, row in ipairs({ { 1.5, "1 in 1.5" }, { 1.004, "1 in 1.01" }, { 99.994, "1 in 99.99" }, { 99.996, "1 in 100" }, { 100.5, "1 in 101" }, { 1234567.2, "1 in 1,234,567" }, { 2.75e12, "1 in 2,750,000,000,000" } }) do
				T.eq(CatchMath.oddsText(row[1]), row[2], "oddsText(" .. row[1] .. ")")
			end
			T.eq(CatchMath.oddsText(0.9), nil, "oddsText below 1: nil")
		end)
		folder:Destroy()
		T.ok(ok, "the pure checks ran", tostring(err))
	end)

	T.case("A5 (phase 16) pure presentation: the same scripted visit (first catch, bare, Perfect, baited, bare AUTO, 100x; every size and mutation) on the pre-phase-16 server and on the candidate gives the same Results field by field except oddsText / oddsN / oddsParts, and the same saved profile", function()
		local backup = game:GetService("ServerStorage"):FindFirstChild("PrePhase16ServerBackup")
		local old = backup and backup:FindFirstChild("Server4Staging")
		if old == nil then
			T.note("A5 SKIPPED: ServerStorage.PrePhase16ServerBackup.Server4Staging is not there any more")
			return
		end
		local function visit(server, shared)
			local folder = H.sandbox(server, shared)
			local w = H.world(folder, { store = "memory" })
			local results = {}
			local ok, err = pcall(function()
				local p = w.join(41)
				local lift = lifter(w, p)
				local function keep(r, choice, slot)
					table.insert(results, r)
					w.decide(p, choice, slot)
				end
				w.fire("Preview", p, "yieldTicket", 6001)
				keep(lift(), "Dock", 1)
				w.fire("Preview", p, "strength", 40)
				for i = 0, 15 do
					w.variants = { SIZE_U[SIZES[i % 4 + 1]], MUTATION_U[MUTATIONS[math.floor(i / 4) + 1]] }
					w.fire("Preview", p, "yieldTicket", LAST_TICKET[i % 9 + 1])
					w.U = ({ 0.2, 0.7, 0.9, 0.99, 0.9997, 0.999999 })[i % 6 + 1]
					if i == 8 then
						w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
						w.fire("Shop", p, "baitEquip", "bread_bite")
					elseif i == 12 then
						w.fire("Shop", p, "baitEquip", false)
						w.fire("Preview", p, "charges", 4)
					end
					local options = nil
					if i >= 12 then
						options = { boosted = true }
					elseif i >= 4 and i < 8 then
						options = { auto = true } -- bare-chain AUTO: unchanged by phase 16
					end
					local r = lift(options, i % 2 == 1 and 1.1 or 0.5)
					if i % 3 == 0 and i < 15 then
						keep(r, "Dock", 2 + i / 3)
					else
						keep(r, "Release")
					end
				end
				w.snap(p)
			end)
			local saved = w.backend and w.backend.docs.u_41 and w.backend.docs.u_41.data or nil
			local live = nil
			pcall(function()
				live = w.Store.copy(w.LiftService.getProfile(w.players.list[1]))
			end)
			pcall(w.stop)
			folder:Destroy()
			return results, live, saved, ok, err
		end
		local oldResults, oldLive, oldSaved, okOld, errOld = visit(old, old)
		local newResults, newLive, newSaved, okNew, errNew = visit(ctx.server, ctx.shared)
		T.ok(okOld, "the visit runs on the pre-phase-16 server", tostring(errOld))
		T.ok(okNew, "the visit runs on the candidate", tostring(errNew))
		T.eq(#newResults, #oldResults, "the same number of Results")
		T.eq(#oldResults, 17, "seventeen lifts")
		local CAPTION = { oddsText = true, oddsN = true, oddsParts = true }
		for i = 1, math.min(#oldResults, #newResults) do
			local a, b = oldResults[i], newResults[i]
			local keys = {}
			for key in pairs(a) do
				keys[key] = true
			end
			for key in pairs(b) do
				keys[key] = true
			end
			local diffs = {}
			for key in pairs(keys) do
				if not CAPTION[key] then
					local d = {}
					K.deepEqual(a[key], b[key], key, d, 3)
					for _, line in ipairs(d) do
						table.insert(diffs, line)
					end
				end
			end
			T.ok(#diffs == 0, "Result " .. i .. " (" .. tostring(b.speciesId) .. " " .. tostring(b.size) .. " " .. tostring(b.mutation) .. " " .. tostring(b.yieldPct) .. " %) is the same apart from the caption", table.concat(diffs, "; "))
			T.ok(type(b.oddsN) == "number" and type(b.oddsText) == "string", "Result " .. i .. " carries oddsN and oddsText on the candidate")
		end
		for label, pair in pairs({ ["the live profile"] = { oldLive, newLive }, ["the stored profile"] = { oldSaved, newSaved } }) do
			if T.ok(type(pair[1]) == "table" and type(pair[2]) == "table", label .. " was read on both servers") then
				local d = {}
				K.deepEqual(pair[1], pair[2], "profile", d, 8)
				T.ok(#d == 0, label .. " is identical after the visit (coins, tank, log, bait bag, charges, serials)", table.concat(d, "; "))
			end
		end
	end)
end
