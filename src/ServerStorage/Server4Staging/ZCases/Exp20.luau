--!nonstrict
-- SERVER20 working tool (Edit mode only, NOT part of the game): the integration cases of phase 20, the
-- owner's Expansion 01 pack (36 new species, three per biome, behind the switch
-- Config.expansionEnabled(): Config.expansion.enabled, overridden by the attribute ExpansionEnabled on
-- the Ocean folder; in the harness: H.world(folder, { expansion = true | false })).
-- A child of ZCases: ZCases calls the function below with its `cases` table and its helpers.
--   100  switch OFF = the phase 19 server, byte for byte: every message of a long scripted session
--        (joins, the gift, manual / Perfect / AUTO / 100x / baited lifts in every biome, the Market,
--        the Details quotes, the Lucky Shop offers, Pearl, selling, a rejoin) and every saved document
--   101  switch ON through the remotes: nine species at 1 in 9, the Result / snapshot / tank rows /
--        Details quote / 100x offer of a new species; Studio preview forcing follows the switch
--   102  the pack's QA/Expansion.luau: 36 designs, 108 species, 49,248 same-biome rate comparisons,
--        the exact examples (Orbit Pea, Inkblot Imp, Bubblebun), the Cosmic boosts, the Void bands
--   103  the pack's QA/Matrix.luau with the switch ON: 32,832 exact endpoint catches (8 routes x 19
--        depth bands x all 648 species and rarity pairs x the first and last ticket x both band ends)
--   104  1 in 9 at every luck (1 .. 100x, every biome, every route), 1 in 6 with the switch off; Pearl pinned
--   105  old saves: the same load, rates and saved document with the switch off and on
--   106  a new-species copy saved and reloaded; off -> on -> off with new copies in the tank
--   107  the data of the 36: Catalog.expansion, Config, Cash, MonsterCatalog, DepthPools agree
return function(cases, h)
	local open = h.open
	local NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
	local WEIGHTS = { 66000, 24000, 8000, 1800, 199, 1 }

	-- one text for any value: keys sorted, numbers exact, instances / functions by kind
	local function canon(v, seen)
		local kind = type(v)
		if kind == "string" then
			return string.format("%q", v)
		elseif kind == "number" then
			if v ~= v then
				return "nan"
			end
			return string.format("%.17g", v)
		elseif kind == "boolean" or kind == "nil" then
			return tostring(v)
		elseif kind == "table" then
			seen = seen or {}
			if seen[v] then
				return "<cycle>"
			end
			seen[v] = true
			if type(v.UserId) == "number" and type(v.attributes) == "table" then
				seen[v] = nil
				return "<player " .. v.UserId .. ">"
			end
			local keys = {}
			for k in pairs(v) do
				table.insert(keys, k)
			end
			table.sort(keys, function(a, b)
				if type(a) == type(b) and (type(a) == "number" or type(a) == "string") then
					return a < b
				end
				return type(a) < type(b)
			end)
			local parts = {}
			for _, k in ipairs(keys) do
				table.insert(parts, canon(k, seen) .. "=" .. canon(v[k], seen))
			end
			seen[v] = nil
			return "{" .. table.concat(parts, ",") .. "}"
		elseif typeof(v) == "Instance" then
			return "<" .. v.ClassName .. " " .. v.Name .. ">"
		end
		return "<" .. typeof(v) .. ">"
	end

	-- (phase 22) the fields phase 22 ADDED (records, the featured animal: snapshot.records / featured,
	-- a tank row's featured, Result.newRecords / records / recordsBefore / biomeCompleted, the saved
	-- records / recordsVersion / featured) are taken out of BOTH sides before comparing: everything
	-- else must still be the phase 19 server byte for byte
	local PHASE22 = { records = true, recordsVersion = true, featured = true, newRecords = true, recordsBefore = true, biomeCompleted = true }
	local function strip22(v, seen)
		if type(v) ~= "table" or (type(v.UserId) == "number" and type(v.attributes) == "table") then
			return v
		end
		seen = seen or {}
		if seen[v] then
			return seen[v]
		end
		local out = {}
		seen[v] = out
		for k, x in pairs(v) do
			if not PHASE22[k] then
				out[k] = strip22(x, seen)
			end
		end
		-- (phase 28) Beyond Cosmic ADDED: the map version of a copy / Result / receipt (mapVersion, a
		-- receipt's visualBaitId and depthVersion), a bait row's sheet, the ten bait rows 13..22 of every
		-- bait list, and the next zone / gate below the Cosmic Ocean (Lanternwake): taken out here
		out.mapVersion = nil
		out.sheet = nil
		if v.cashPerSecond ~= nil and v.minPerSecond ~= nil then
			out.visualBaitId = nil
			out.depthVersion = nil
		end
		if type(v[1]) == "table" and v[1].id == "bread_bite" and #v > 12 then
			for i = 13, #v do
				out[i] = nil
			end
		end
		if type(v.nextZone) == "table" and v.nextZone.index == 13 then
			out.nextZone = nil
		end
		if type(v.gate) == "table" and v.gate.depth == 1000000 then
			out.gate = nil
		end
		-- (phase 23) a paid slam's Result is now always a Perfect (it was false): compared as before
		if v.boosted == true and v.perfect == true then
			out.perfect = false
		end
		-- (phase 25) the "1 in N" text of oddsN is shown whole now (it had up to two decimals below
		-- 100): compared through the number it is made from (oddsN itself is compared as it is)
		if type(v.oddsText) == "string" and type(v.oddsN) == "number" then
			out.oddsText = "1 in N of oddsN"
		end
		return out
	end

	-- the phase 19 server and shared modules (ServerStorage.PrePhase20ServerBackup, taken before the
	-- first edit of phase 20): Server4Staging as it was, with the live Catalog / BigCash of that time
	local function baseline()
		local backup = game:GetService("ServerStorage"):FindFirstChild("PrePhase20ServerBackup")
		assert(backup, "ServerStorage.PrePhase20ServerBackup is missing")
		local folder = Instance.new("Folder")
		folder.Name = "Base19"
		for _, child in ipairs(backup.Server4Staging:GetChildren()) do
			child:Clone().Parent = folder
		end
		for _, name in ipairs({ "Catalog", "BigCash" }) do
			backup.Live.ReplicatedStorage_Ocean[name]:Clone().Parent = folder
		end
		return folder
	end

	-- a long scripted session; returns every message / answer as one text per step, and the saved docs
	local function session(t, server, shared, switch)
		local H = t.H
		local log = {}
		local folder = H.sandbox(server, shared)
		if switch == nil then
			folder:SetAttribute("ExpansionEnabled", nil) -- the default: Config.expansion.enabled (even under shared.__Exp20Switch)
		end
		local w = H.world(folder, { store = "memory", expansion = switch })
		local function note(label, value)
			table.insert(log, label .. " " .. canon(strip22(value)))
		end
		local function flush()
			for _, m in ipairs(w.sent) do
				note("sent " .. m.name .. " " .. canon(m.player), m.args)
			end
			table.clear(w.sent)
		end
		local p = w.join(41)
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		flush()
		w.fire("Preview", p, "coins", "999999999999999999999999999999999999999999")
		w.fire("Preview", p, "charges", 10)
		w.fire("Preview", p, "pass", "sweep", true)
		local seq = 1
		local function lift(options, hold, S, R, U, V)
			seq += 1
			w.S, w.R, w.U, w.V = S, R, U or 0.5, V or 0.5
			if options then
				w.fire("Begin", p, seq, options)
			else
				w.fire("Begin", p, seq)
			end
			w.wait(hold or 0.5)
			w.fire("Release", p, seq, (hold or 0.5) * 1000 + 50, false)
			local result = w.last("Result", p)
			if result then
				w.wait(30)
				w.fire("Decision", p, result.catchId, (seq % 3 == 0) and "Release" or "Dock", nil)
			end
			flush()
		end
		note("market read", { w.market(p, "read") })
		note("market buy", { w.market(p, "buy", "bread_bite", "40") })
		note("market buy", { w.market(p, "buy", "reef_shrimp", "1600") })
		flush()
		for i, strength in ipairs({ 10, 30, 120, 300, 700, 1600, 3000, 8000, 20000, 40000, 80000, 120000, 250000 }) do
			w.fire("Preview", p, "strength", strength)
			flush()
			note("details", { w.market(p, "details", "kelp_roll") })
			note("details feast", { w.market(p, "details", "royal_feast") })
			w.fire("Shop", p, "offer", "slam_1")
			w.fire("Shop", p, "offer", "pearl_1")
			flush()
			lift(nil, 0.5, (i % 6) + 1, (i % 6) + 1)
			lift(nil, 1.0, ((i + 2) % 6) + 1, ((i + 3) % 6) + 1, nil, 0.99)
			lift({ auto = true }, 0.5, nil, nil, 0.3)
			lift({ boosted = true }, 0.5, ((i + 4) % 6) + 1, nil, 0.9999)
			note("market equip", { w.market(p, "equip", (i % 2 == 0) and "bread_bite" or "reef_shrimp") })
			lift(nil, 0.5, nil, nil, 0.97)
		end
		local snap = w.snap(p)
		for i, slot in ipairs(snap.slots) do
			if slot and i > 3 then
				w.fire("Tank", p, "sell", { slot = i, uid = slot.uid })
				break
			end
		end
		flush()
		w.leave(p)
		flush()
		local docs = {}
		for key, doc in pairs(w.backend.docs) do
			local copy = H.JSON.decode(H.JSON.encode(doc))
			copy.savedAt = nil
			docs[key] = copy
		end
		note("docs", docs)
		local backend = w.backend
		w.stop()
		folder:Destroy()
		-- the rejoin on a fresh server with the same store
		local folder2 = H.sandbox(server, shared)
		if switch == nil then
			folder2:SetAttribute("ExpansionEnabled", nil)
		end
		local w2 = H.world(folder2, { store = "memory", backend = backend, expansion = switch })
		local p2 = w2.join(41)
		w = w2
		flush()
		note("rejoin market read", { w2.market(p2, "read") })
		w2.stop()
		folder2:Destroy()
		return log
	end

	cases["100 phase 20: switch OFF (default and explicit) = the phase 19 server byte for byte: every message and answer of a scripted session (the gift, manual / Perfect / AUTO / 100x / baited lifts in all 12 biomes, Market read / buy / equip / details, the Lucky Shop slam and Pearl offers, selling, leaving, a rejoin) and every saved document"] = function(t)
		local base = baseline()
		local old = session(t, base, base, nil)
		base:Destroy()
		t.check(#old > 100, "the baseline session produced " .. #old .. " steps")
		for _, switch in ipairs({ "default", false }) do
			local new = session(t, t.server, t.shared, if switch == "default" then nil else switch)
			t.equal(#new, #old, "steps (" .. tostring(switch) .. ")")
			for i = 1, #old do
				if new[i] ~= old[i] then
					local a, b = old[i], new[i] or "<none>"
					local at = 1
					while at <= #a and string.sub(a, at, at) == string.sub(b, at, at) do
						at += 1
					end
					error(string.format("switch %s, step %d differs at char %d:\n old ...%s\n new ...%s", tostring(switch), i, at, string.sub(a, math.max(1, at - 150), at + 150), string.sub(b, math.max(1, at - 150), at + 150)), 0)
				end
				t.check(true, "step " .. i)
			end
		end
	end

	cases["101 phase 20: switch ON through the remotes: nine species at 1 in 9 in the landing's biome; a new species' Result (its id, number, the copy's rarity, poolSize 9, the exact-fish odds with 1 / 9, the kit's caption over 9 x the rarity tickets), its tank row, snapshot.expansion; the Details quote and the 100x offer list nine species and 54 pairs; Pearl six; Studio preview forcing of a new species follows the switch"] = function(t)
		local w = open(t, { expansion = true })
		local Cash = w.Cash
		local p = w.join(41)
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		local snap = w.snap(p)
		t.equal(type(snap.expansion), "table", "snapshot.expansion while on")
		t.check(snap.expansion.enabled == true and snap.expansion.perBiome == 9, "snapshot.expansion = { enabled, perBiome = 9 }")
		w.fire("Preview", p, "strength", 100) -- 200 m: the Kelp Forest
		local pool = w.Pools.pool(3, true)
		t.equal(#pool, 9, "nine species in the Kelp Forest")
		local seq = 1
		for ticket = 1, 9 do
			for _, R in ipairs({ 1, 6 }) do
				seq += 1
				w.S, w.R = ticket, R
				local result = w.lift(p, seq, 0.5)
				local id = Cash.catalogId[pool[ticket].id]
				local label = "ticket " .. ticket .. " " .. NAMES[R]
				t.equal(result.speciesId, id, label .. ": the species of that ticket")
				t.equal(result.tierName, NAMES[R], label .. ": the copy's rarity")
				t.equal(result.poolSize, 9, label .. ": poolSize")
				t.equal(result.variantTotal, 9 * 220000, label .. ": 9 x the rarity tickets")
				t.equal(result.variantOddsText, w.LuckyOdds.Caption(9 * 220000, 2 * WEIGHTS[R] * (R >= 3 and 2 or 1)), label .. ": the kit's caption")
				t.check(math.abs(result.oddsParts.species - 1 / 9) < 1e-15, label .. ": the species part is 1 / 9")
				t.check(math.abs(result.chance - (2 * WEIGHTS[R] * (R >= 3 and 2 or 1)) / 220000) < 1e-12, label .. ": chance = the rarity alone")
				t.equal(result.rate, w.Pools.zones[3].byTier[NAMES[R]], label .. ": the biome's rate at that rarity")
				t.equal(result.number, w.Config.species[id].number, label .. ": number")
				if ticket > 6 then
					t.check(result.number >= 79 and result.number <= 81 and Cash.isExpansion(id), label .. ": a new species (79 .. 81)")
				end
				if ticket > 6 and R == 1 then
					w.decide(p, "Dock", ticket - 5) -- the three new species into slots 2 .. 4
				else
					w.decide(p, "Release")
				end
			end
		end
		snap = w.snap(p)
		local newRows = 0
		for _, slot in ipairs(snap.slots) do
			if slot and Cash.isExpansion(slot.speciesId) then
				newRows += 1
				t.check(slot.poolSize == 9 and slot.variantTotal == 9 * 220000 and slot.rate == w.Pools.zones[3].byTier[slot.tierName], "tank row of " .. slot.speciesId)
			end
		end
		t.equal(newRows, 3, "the three new species in the tank")
		local quote = assert(w.market(p, "details", "kelp_roll"))
		for _, name in ipairs({ "plain", "plainPerfect", "current", "currentPerfect", "selected", "selectedPerfect", "auto", "boosted" }) do
			local q = quote[name]
			t.check(q.total == 9 and #q.outcomes == 9 and #q.variants.outcomes == 54 and q.variants.total == 9 * q.rarity.total, name .. ": nine species, 54 pairs")
			for i, row in ipairs(q.outcomes) do
				t.check(row.id == Cash.catalogId[pool[i].id] and row.weight == 1 and math.abs(row.percent - 100 / 9) < 1e-12, name .. ": species " .. i .. " 1 in 9")
			end
		end
		w.clear()
		w.fire("Shop", p, "offer", "slam_1")
		local _, offer = w.last("ShopOffer", p)
		t.check(offer and #offer.boosted.outcomes == 9 and offer.boosted.multiplier == 100 and #offer.boosted.variants.outcomes == 54, "the 100x offer: nine species at exactly 100")
		w.fire("Shop", p, "offer", "pearl_1")
		_, offer = w.last("ShopOffer", p)
		t.check(offer and #offer.perOpen.outcomes == 6 and offer.perOpen.outcomes[1].id == "mini_comet_goldfish" and offer.perOpen.outcomes[6].weight == 1, "the Pearl: its six original Mini Buddies")
		-- a paid 100x slam lands a new species too (any luck: 1 in 9)
		w.fire("Preview", p, "charges", 2)
		seq += 1
		w.S, w.R = 9, 6
		w.fire("Begin", p, seq, { boosted = true })
		w.wait(0.5)
		w.fire("Release", p, seq, 550, false)
		local boosted = w.last("Result", p)
		t.check(boosted and boosted.boosted == true and boosted.speciesId == "81-Rootjaw-Grazer" and boosted.tierName == "Secret" and boosted.poolSize == 9 and boosted.variantTotal == 9 * 2180000, "100x: a Secret Rootjaw Grazer, 9 x the rarity tickets")
		w.decide(p, "Release")
		-- Studio preview: a new species may be forced while the switch is on
		w.fire("Preview", p, "species", "106-Orbit-Pea", { tier = "Secret" })
		w.fire("Preview", p, "strength", 250000)
		seq += 1
		local forced = w.lift(p, seq, 0.5)
		t.check(forced and forced.speciesId == "106-Orbit-Pea" and forced.tierName == "Secret" and forced.rate == w.Pools.zones[12].byTier.Secret, "a forced Secret Orbit Pea pays $125Ud/s")
		w.decide(p, "Release")
		w.close()
		-- ... and is refused while it is off
		local off = open(t, { expansion = false })
		local q = off.join(42)
		off.fire("Preview", q, "species", "106-Orbit-Pea")
		t.equal(off.denied(q), "BadArguments", "forcing a new species while off is refused")
		off.fire("Preview", q, "fill", "106-Orbit-Pea")
		t.equal(off.denied(q), "BadArguments", "filling the tank with a new species while off is refused")
		local s2 = off.snap(q)
		t.equal(s2.expansion, nil, "no snapshot.expansion while off")
		off.close()
	end

	cases["102 phase 20: the pack's QA/Expansion.luau on the game's modules: 36 new designs, three per biome, 108 unique species, no legacy rarity, 49,248 new-specimen rates equal to their same-biome counterparts and never below the floor, the exact examples (Orbit Pea $500Dc / $2Ud / $2.1875Dd, Inkblot Imp at 450,000 m, Bubblebun $1 / $4 / $2), the Cosmic boosts, the original six Pearl outcomes; with the switch off and on"] = function(t)
		for _, switch in ipairs({ false, true }) do
			local w = open(t, { expansion = switch })
			local DepthPools, Income, BigCash, MonsterCatalog, LuckyOdds = w.Pools, w.Income, w.Cash.BigCash, w.Pools.expansion, w.LuckyOdds
			local count, newCount, rates = 0, 0, 0
			for stage, zone in ipairs(DepthPools.zones) do
				if stage > 12 then
					break -- (phase 28) Expansion 01 covers the original twelve biomes (Beyond Cosmic: ZCases.BC28)
				end
				t.check(#zone.all == 9 and #zone.fish == 6 and #MonsterCatalog.byStage[stage] == 3, "biome " .. stage .. ": six, three, nine")
				local old = zone.fish[1].id
				for _ in ipairs(zone.all) do
					count += 1
				end
				for _, entry in ipairs(MonsterCatalog.byStage[stage]) do
					newCount += 1
					t.check(DepthPools.byId[entry.id].stage == stage and DepthPools.legacyTier[entry.id] == nil, entry.id .. ": its biome, no legacy rarity")
					t.check(entry.rarity == nil and entry.tier == nil, entry.id .. ": no species rarity")
					for other = 1, 12 do
						if other ~= stage then
							t.check(not pcall(DepthPools.check, entry.id, DepthPools.zones[other].start), entry.id .. " is not in biome " .. other)
						end
					end
					for band = 0, (stage == 11 and 7 or 0) do
						local meters = zone.start + band * 50000
						for _, tier in ipairs(DepthPools.tiers) do
							for _, size in ipairs(Income.sizes) do
								for _, mutation in ipairs(Income.mutations) do
									for _, yield in ipairs(Income.yields) do
										local rate = Income.rate(entry.id, size.name, mutation.name, 0, yield.pct, meters, tier)
										if rate ~= Income.rate(old, size.name, mutation.name, 0, yield.pct, meters, tier) or BigCash.compare(rate, DepthPools.minimum(meters)) < 0 then
											error(entry.id .. " " .. tier .. " " .. size.name .. " " .. mutation.name .. " " .. yield.pct .. " at " .. meters .. ": " .. tostring(rate), 0)
										end
										rates += 1
									end
								end
							end
						end
					end
				end
			end
			t.check(count == 108 and newCount == 36, "108 species, 36 new")
			t.equal(rates, 49248, "49,248 rate comparisons (switch " .. tostring(switch) .. ")")
			t.equal(#LuckyOdds.Pearl().outcomes, 6, "the Pearl: six")
			local pea = "exp1_orbit_pea"
			t.equal(Income.rate(pea, "Standard", "Natural", 0, 100, 500000, "Common"), "500000000000000000000000000000000000", "Orbit Pea $500Dc")
			t.equal(Income.rate(pea, "Standard", "Natural", 0, 400, 500000, "Common"), "2000000000000000000000000000000000000", "Orbit Pea 400 % $2Ud")
			t.equal(Income.rate(pea, "Giant", "Prismatic", 0, 175, 500000, "Secret"), "2187500000000000000000000000000000000000", "Secret Giant Prismatic 175 % Orbit Pea $2.1875Dd")
			for cosmic = 0, 3 do
				local bonus = ({ [0] = 1, 10, 100, 1000 })[cosmic]
				t.equal(Income.rate(pea, "Standard", "Natural", cosmic, 100, 500000, "Common"), BigCash.mulSmall(DepthPools.zones[12].floor, bonus), "Cosmic rank " .. cosmic)
				t.equal(Income.rate("exp1_inkblot_imp", "Standard", "Natural", cosmic, 100, 450000, "Common"), BigCash.mulSmall(DepthPools.zones[11].floor, 128), "Inkblot Imp at 450,000 m, rank " .. cosmic)
			end
			t.equal(Income.rate("exp1_bubblebun", "Standard", "Natural", 0, 100, 0, "Common"), "1", "Bubblebun $1")
			t.equal(Income.rate("exp1_bubblebun", "Standard", "Natural", 0, 400, 0, "Common"), "4", "Bubblebun 400 % $4")
			t.equal(Income.rate("exp1_bubblebun", "Large", "Natural", 0, 100, 0, "Common"), "2", "Large Bubblebun $2")
			-- the game's adapter: catalog ids, a rarity is required for a new species
			t.equal(w.Cash.rate("106-Orbit-Pea", "Giant", "Prismatic", 0, 175, 500000, "Secret"), "2187500000000000000000000000000000000000", "Cash.rate with our id")
			t.equal(w.Cash.rate("106-Orbit-Pea"), nil, "Cash.rate of a new species without a rarity: nil (no legacy rarity)")
			t.equal(w.Cash.legacyTier("106-Orbit-Pea"), nil, "no legacy tier")
			t.equal(w.Cash.baseFor("93-Maw-Of-The-Trench", "Secret"), w.Cash.baseFor("42-Abyss-Ape", "Secret"), "the Maw earns what the Ape earns")
			w.close()
		end
	end

	cases["103 phase 20: the pack's QA/Matrix.luau with the switch ON: 32,832 exact endpoint catches, 8 routes x 19 depth bands x all 648 species and rarity pairs x the first and the last ticket of every rarity x both band ends; two independent draws (species 1..9, rarity), exact weights, rate, minimum and the caption over 9 x the rarity tickets; poolSize 9 on every copy"] = function(t)
		local w = open(t, { expansion = true })
		local LuckyOdds, CatchMath, BigCash, Cash = w.LuckyOdds, w.CatchMath, w.Cash.BigCash, w.Cash
		local Pools = w.Pools
		local speciesTicket, rarityTicket, expectedTotal, calls
		local function random()
			calls = 0
			return { NextInteger = function(_, lo, hi)
				calls += 1
				assert(lo == 1, "every draw starts at 1")
				if calls == 1 then
					assert(hi == 9, "the species draw is 1..9")
					return speciesTicket
				end
				assert(calls == 2 and hi == expectedTotal, "the rarity draw")
				return rarityTicket
			end }
		end
		local routes = {
			{ "Manual", 2, false, false, 0, 2 }, { "Manual", 5, true, false, 0, 7.5 },
			{ "Auto", 5, true, false, 0, 5 }, { "Charge", 2, false, false, 0, 100 },
			{ "Bait", 2, false, false, 3, 5 }, { "Bait", 2, false, true, 0, 4 },
			{ "Bait", 2, false, true, 22, 48 }, { "Bait", 5, true, true, 22, 81 },
		}
		local n, groups = 0, 0
		for stage, zone in ipairs(Pools.zones) do
			if stage > 12 then
				break -- (phase 28) the original twelve pools (Cosmic now ends at 999,999 m)
			end
			local first = zone.start
			local cap = (Pools.zones[stage + 1] or { start = 3200001 }).start - 1
			for band = 0, (stage == 11 and 7 or 0) do
				local lo, hi = first + 50000 * band, if stage == 11 then first + 50000 * band + 49999 else cap
				groups += 1
				for _, route in ipairs(routes) do
					local mode, luck, perfect, feast, bonus, target = table.unpack(route)
					local food = mode == "Bait"
					local pool = if food then LuckyOdds.Bait(stage, luck, bonus, perfect, feast) else LuckyOdds.Slam(stage, luck, mode == "Manual" and perfect, mode == "Charge")
					expectedTotal = 180000 + 20000 * target
					t.check(pool.total == 9 and #pool.outcomes == 9 and pool.multiplier == target and pool.rarity.total == expectedTotal, mode .. ": nine species at luck " .. target)
					for ix, entry in ipairs(zone.all) do
						local id = Cash.catalogId[entry.id]
						speciesTicket = ix
						local before = 0
						for j, tier in ipairs(NAMES) do
							local wgt = 2 * WEIGHTS[j] * (if j < 3 then 1 else target)
							for _, ticket in ipairs({ before + 1, before + wgt }) do
								rarityTicket = ticket
								for _, m in ipairs({ lo, hi }) do
									local a = { kind = mode, startStrength = 1600000, landedMeters = m, specimenUid = ix, serial = 1,
										normalLuck = luck, perfect = perfect, feast = feast, manual = food, auto = false, useCharge = false,
										baitId = if bonus == 3 then "kelp_roll" elseif bonus == 22 then "cosmic_starfruit" else nil,
										rollSeed = 9812, specimenTickets = { size = 1, mutation = 1, yieldTicket = 1 } }
									local f = if food then CatchMath.forBaitService(a, bonus, a.rollSeed, a.specimenUid, random) else CatchMath.resolve(a, random)
									local r = CatchMath.receipt(f, a, 0)
									if not (calls == 2 and f.speciesId == id and f.tierName == tier and f.depthVersion == 2 and f.poolSize == 9
										and r.tier == tier and r.id == entry.id and r.stage == stage and r.variantWeight == wgt and r.variantTotal == 9 * expectedTotal
										and r.cashPerSecond == BigCash.mulSmall(zone.byTier[tier], 2 ^ band) and r.minPerSecond == BigCash.mulSmall(zone.floor, 2 ^ band)
										and r.oddsText == LuckyOdds.Caption(9 * expectedTotal, wgt)) then
										error(string.format("%s stage %d species %d %s ticket %d at %d m: %s %s %s", mode, stage, ix, tier, ticket, m, tostring(f.speciesId), tostring(r.cashPerSecond), tostring(r.oddsText)), 0)
									end
									n += 1
								end
							end
							before += wgt
						end
					end
				end
				task.wait()
			end
		end
		t.equal(groups, 19, "19 depth bands")
		t.equal(n, 32832, "32,832 exact endpoint catches")
		w.close()
	end

	cases["104 phase 20: 1 in 9 at every luck with the switch ON (lucks 1 .. 1000 and the paid 100x, every biome, every route: Pool / Slam / Bait / CatchMath.odds / Variants), 1 in 6 with it OFF; the rarity tables do not depend on the switch; the Cosmic Pearl is the same six with either"] = function(t)
		local seen = {}
		for _, switch in ipairs({ false, true }) do
			local w = open(t, { expansion = switch })
			local LuckyOdds, CatchMath = w.LuckyOdds, w.CatchMath
			local N = if switch then 9 else 6
			local checked = 0
			for stage = 1, 12 do
				local pools = {}
				for _, L in ipairs({ 1, 1.5, 2, 3, 4, 4.5, 5, 6, 7.5, 10, 24, 36, 48, 72, 81, 100, 1000 }) do
					table.insert(pools, { "Pool " .. L, LuckyOdds.Pool(stage, L) })
					table.insert(pools, { "odds " .. L, CatchMath.odds(stage, L) })
				end
				for _, base in ipairs({ 2, 5 }) do
					for _, perfect in ipairs({ false, true }) do
						table.insert(pools, { "Slam " .. base .. tostring(perfect), LuckyOdds.Slam(stage, base, perfect, false) })
						table.insert(pools, { "100x " .. base .. tostring(perfect), LuckyOdds.Slam(stage, base, perfect, true) })
						for _, bonus in ipairs({ 0, 1, 3, 22 }) do
							for _, feast in ipairs({ false, true }) do
								table.insert(pools, { "Bait", LuckyOdds.Bait(stage, base, bonus, perfect, feast) })
							end
						end
					end
				end
				for _, entry in ipairs(pools) do
					local label, pool = entry[1], entry[2]
					local ok = pool.total == N and #pool.outcomes == N
					for i, row in ipairs(pool.outcomes) do
						ok = ok and row.weight == 1 and math.abs(row.percent - 100 / N) < 1e-12 and row.id == w.Cash.catalogId[w.Pools.pool(stage, switch)[i].id]
					end
					local variants = LuckyOdds.Variants(pool)
					ok = ok and #variants.outcomes == 6 * N and variants.total == N * pool.rarity.total
					if not ok then
						error("switch " .. tostring(switch) .. " stage " .. stage .. " " .. label .. ": not " .. N .. " equal species", 0)
					end
					local key = stage .. label .. pool.multiplier
					local rarity = {}
					for _, r in ipairs(pool.rarity.outcomes) do
						table.insert(rarity, r.tier .. r.weight .. r.basePerSecond)
					end
					local text = table.concat(rarity, "|") .. pool.rarity.total
					if seen[key] then
						t.equal(text, seen[key], "the rarity table does not depend on the switch: " .. key)
					else
						seen[key] = text
					end
					checked += 1
				end
			end
			t.equal(checked, 12 * (34 + 40), "pools checked (switch " .. tostring(switch) .. ")")
			local pearl = LuckyOdds.Pearl()
			local ids = {}
			for i, row in ipairs(pearl.outcomes) do
				table.insert(ids, row.id .. "=" .. row.weight .. ":" .. row.tier .. ":" .. row.creatureId)
			end
			local text = table.concat(ids, ",")
			t.equal(text, "mini_comet_goldfish=40:Common:67-Starwish-Bunnyfin,mini_orbit_jelly=27:Uncommon:68-Saturn-Jellycat,mini_aurora_manta=18:Rare:69-Frostwing-Direwolf,mini_meteor_shark=10:Epic:70-Meteor-Megalodon,mini_constellation_serpent=4:Legendary:71-Starlace-Kirin,mini_the_last_whale=1:Secret:72-Prismwake-Sovereign", "the Pearl (switch " .. tostring(switch) .. ")")
			t.equal(pearl.total, 100, "Pearl total")
			w.close()
		end
	end

	-- an old (pre phase 17) save with old and v2 copies, as case 75 of Fish17 builds them
	local function oldDoc()
		return { version = 6, rev = 3, savedAt = 0, data = {
			schema = 6, strength = 150, coins = "1000000", milli = 500, bestLanded = 300, catches = 4, firstDockDone = true, nextUid = 6,
			gym = { schema = 1, barId = 1, level = 1, xp = 0 }, cosmicStage = 0, paid = { cosmic = {} }, aurora = false,
			passes = { strong = false, rich = false, sweep = false, space = false }, trails = { owned = {} },
			LuckyShop = { charges = 0, minis = {}, receipts = {} }, cashReceipts = {}, serial = 0,
			bait = { version = 2, owned = { bread_bite = true }, equipped = "bread_bite", feast = false },
			slots = {
				{ uid = 1, speciesId = "01-Sunstar-Koi", name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Natural", yieldPct = 400, catchMeters = 0 },
				{ uid = 2, speciesId = "18-Wildtide-Stag", name = "x", tier = 6, pinned = true, size = "Large", mutation = "Natural", yieldPct = 100, catchMeters = 300 },
				{ uid = 3, speciesId = "13-Jade-Whiskercat", name = "x", tier = 1, pinned = false, size = "Standard", mutation = "Gilded", yieldPct = 250 },
				{ uid = 4, speciesId = "13-Jade-Whiskercat", name = "x", tier = 6, tierName = "Secret", depthVersion = 2, stage = 3, catchMeters = 250, pinned = false, size = "Giant", mutation = "Natural", yieldPct = 150,
					catchSerial = 3, oddsText = "1 in 330,000", variantWeight = 4, variantTotal = 1320000, multiplier = 2, route = "Manual" },
				false, false, false, false },
			log = { ["01-Sunstar-Koi"] = 2, ["18-Wildtide-Stag"] = 1, ["13-Jade-Whiskercat"] = 2 },
		} }
	end

	cases["105 phase 20: old saves are untouched by the switch: the same document loads to the same tank rows, rates, odds labels and snapshot with the expansion off and on (no reroll, no new field), and is saved back identically"] = function(t)
		local H = t.H
		local results = {}
		for _, switch in ipairs({ false, true }) do
			local folder = H.sandbox(t.server, t.shared)
			local backend = require(folder.Store).memoryBackend(H.JSON)
			folder:Destroy()
			backend.docs.u_41 = H.JSON.decode(H.JSON.encode(oldDoc()))
			local w = open(t, { store = "memory", backend = backend, isStudio = false, expansion = switch })
			local p = w.join(41)
			local snap = w.snap(p)
			t.check(snap.slots[1].rate == "4" and snap.slots[2].rate == "1050000" and snap.slots[3].rate == "25000" and snap.slots[2].tierName == "Secret" and snap.slots[1].legacy == true, "the old copies keep their historical rates")
			t.check(snap.slots[4].rate == "2625000" and snap.slots[4].tierName == "Secret" and snap.slots[4].legacy == nil and snap.slots[4].poolSize == nil, "the v2 copy keeps its own rarity and rate; no poolSize")
			w.leave(p)
			local doc = H.JSON.decode(H.JSON.encode(backend.docs.u_41))
			doc.savedAt = nil
			snap.serverTime = nil
			snap.expansion = nil
			results[switch] = { rows = canon(snap.slots), doc = canon(doc.data.slots) .. canon(doc.data.log) .. canon(doc.data.coins), rate = snap.rate }
			w.close()
		end
		t.equal(results[true].rows, results[false].rows, "the same tank rows with the switch on and off")
		t.equal(results[true].doc, results[false].doc, "the same saved slots, log and wallet")
		t.equal(results[true].rate, results[false].rate, "the same tank income")
	end

	cases["106 phase 20: a new-species copy is saved and reloaded (switch on -> a rejoin with it off -> on again): the slot, its rarity, poolSize, rate and sale value survive; off -> on -> off on one server with new copies in the tank: the pool follows the switch, the copies keep earning, snapshot.expansion comes and goes"] = function(t)
		local H = t.H
		local folder = H.sandbox(t.server, t.shared)
		local backend = require(folder.Store).memoryBackend(H.JSON)
		folder:Destroy()
		-- 1. on: catch a Secret Fernfin Fox (ticket 7) and a Common Rootjaw Grazer (ticket 9) in the Kelp Forest
		local w = open(t, { store = "memory", backend = backend, expansion = true })
		local p = w.join(41)
		w.lift(p, 1, 0.5)
		w.decide(p, "Dock", 1)
		w.fire("Preview", p, "strength", 100)
		w.S, w.R = 7, 6
		local fox = w.lift(p, 2, 0.5)
		t.check(fox.speciesId == "79-Fernfin-Fox" and fox.tierName == "Secret" and fox.rate == "700000" and fox.poolSize == 9, "a Secret Fernfin Fox: $700,000/s")
		w.decide(p, "Dock", 2)
		w.S, w.R = 9, 1
		local grazer = w.lift(p, 3, 0.5)
		t.check(grazer.speciesId == "81-Rootjaw-Grazer" and grazer.tierName == "Common" and grazer.rate == "5000", "a Common Rootjaw Grazer: $5,000/s")
		w.decide(p, "Dock", 3)
		local before = w.snap(p)
		w.leave(p)
		local saved = backend.docs.u_41.data.slots
		t.check(saved[2].speciesId == "79-Fernfin-Fox" and saved[2].tierName == "Secret" and saved[2].depthVersion == 2 and saved[2].poolSize == 9 and saved[2].variantTotal == 9 * 220000, "saved: the fox with its rarity, poolSize and weights")
		t.check(saved[3].speciesId == "81-Rootjaw-Grazer" and saved[3].tierName == "Common", "saved: the grazer")
		w.close()
		-- 2. a rejoin with the switch OFF: the copies load, show and earn as before
		local w2 = open(t, { store = "memory", backend = backend, expansion = false })
		local p2 = w2.join(41)
		local snap = w2.snap(p2)
		t.equal(snap.expansion, nil, "off: no snapshot.expansion")
		for i = 1, 3 do
			t.equal(canon(snap.slots[i]), canon(before.slots[i]), "slot " .. i .. " reloads exactly")
		end
		t.equal(snap.rate, before.rate, "the same tank income: " .. tostring(snap.rate))
		t.equal(snap.slots[2].sell, "14000000", "the fox sells for 20 x $700,000")
		t.equal(snap.log["79-Fernfin-Fox"], 1, "the journal keeps the new species")
		-- off: the next lifts roll among the six
		local q = assert(w2.market(p2, "details", "kelp_roll"))
		t.check(q.selected.total == 6 and #q.selected.variants.outcomes == 36, "off: the Details quote lists six species")
		w2.S, w2.R = 6, 1
		local six = w2.lift(p2, 2, 0.5)
		t.check(six.speciesId == "18-Wildtide-Stag" and six.poolSize == nil and six.variantTotal == 6 * 220000, "off: the sixth ticket is the Stag, no poolSize")
		w2.decide(p2, "Dock", 4)
		-- 3. on again on the same server (the lead's attribute on the Ocean folder): nine species
		local folderOfWorld = w2.sandboxFolder
		t.check(folderOfWorld ~= nil, "the world knows its sandbox folder")
		folderOfWorld:SetAttribute("ExpansionEnabled", true)
		snap = w2.snap(p2)
		t.check(type(snap.expansion) == "table" and snap.expansion.perBiome == 9, "on: snapshot.expansion")
		w2.S, w2.R = 8, 3
		local moth = w2.lift(p2, 3, 0.5)
		t.check(moth.speciesId == "80-Lanternleaf-Moth" and moth.tierName == "Rare" and moth.poolSize == 9 and moth.rate == "25000", "on: a Rare Lanternleaf Moth")
		w2.decide(p2, "Dock", 5)
		-- 4. off again: the new copies stay, show and earn; the pool is six again
		folderOfWorld:SetAttribute("ExpansionEnabled", false)
		snap = w2.snap(p2)
		t.equal(snap.expansion, nil, "off again: no snapshot.expansion")
		t.check(snap.slots[2].speciesId == "79-Fernfin-Fox" and snap.slots[2].rate == "700000" and snap.slots[5].speciesId == "80-Lanternleaf-Moth" and snap.slots[5].rate == "25000" and snap.slots[5].poolSize == 9, "the new copies keep earning with the switch off")
		local expected = "0"
		for _, slot in ipairs(snap.slots) do
			if slot then
				expected = w2.Cash.BigCash.add(expected, slot.rate)
			end
		end
		t.equal(snap.rate, expected, "the tank income is the sum of its copies, new ones included")
		q = assert(w2.market(p2, "details", "kelp_roll"))
		t.check(q.selected.total == 6, "off again: six species")
		w2.S, w2.R = 1, 1
		local koi = w2.lift(p2, 4, 0.5)
		t.check(koi.poolSize == nil and koi.variantTotal == 6 * 220000, "off again: rolled among six")
		w2.decide(p2, "Release")
		-- sell the moth: 20 x its rate
		w2.clear()
		w2.fire("Tank", p2, "sell", { slot = 5, uid = snap.slots[5].uid })
		local sold = w2.notice(p2, "Sold")
		t.check(sold ~= nil and sold.coins == "500000", "the Rare moth sells for $500,000 with the switch off")
		w2.leave(p2)
		t.check(backend.docs.u_41.data.slots[2].speciesId == "79-Fernfin-Fox" and backend.docs.u_41.data.slots[5] == false, "saved again: the fox stays, the sold moth is gone")
		w2.close()
	end

	cases["107 phase 20: the data of the 36 agree everywhere: Catalog.expansion (numbers 73..108 in roster order, catalog id = number + name words, model = id, no tier / rate / cube / span), Config.species / expansionCreatures / poolOf, Cash.kitId / catalogId / isExpansion, MonsterCatalog and DepthPools (stage, name); Catalog.creatures stays the 72 and Config.creatures the six per zone"] = function(t)
		local w = open(t, { expansion = false })
		local Catalog = require(w.sandboxFolder.Catalog)
		local Config, Cash, Pools = w.Config, w.Cash, w.Pools
		t.equal(#Catalog.creatures, 72, "Catalog.creatures stays the 72")
		t.equal(#Catalog.expansion, 36, "Catalog.expansion: 36 rows")
		local zoneIds = {}
		for i, zone in ipairs(Catalog.zones) do
			zoneIds[i] = zone.id
		end
		for i, row in ipairs(Catalog.expansion) do
			local entry = Pools.expansion.rows[i]
			local words = {}
			for word in string.gmatch(entry.name, "%S+") do
				table.insert(words, string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2))
			end
			local id = (72 + i) .. "-" .. table.concat(words, "-")
			t.check(row.number == 72 + i and row.id == id and row.kitId == entry.id and row.name == entry.name and row.stage == entry.stage and row.zone == zoneIds[entry.stage], "row " .. i .. ": " .. id)
			t.check(row.model == row.id and row.family == entry.family and row.width == entry.dimensionsStuds.width and row.height == entry.dimensionsStuds.height and row.length == entry.dimensionsStuds.length, "row " .. i .. ": model, family, dimensions")
			t.check(row.tier == nil and row.rate == nil and row.cube == nil and row.span == nil and type(row.naturalSpan) == "number" and row.naturalSpan > 0, "row " .. i .. ": no legacy columns; a natural span")
			t.check(Catalog.find(row.id) == row and Catalog.expansionById[row.id] == row, "row " .. i .. ": Catalog.find")
			t.check(Cash.kitId[row.id] == entry.id and Cash.catalogId[entry.id] == row.id and Cash.isExpansion(row.id) and Cash.stageOf(row.id) == entry.stage, "row " .. i .. ": Cash maps it")
			local rec = Config.species[row.id]
			t.check(rec ~= nil and rec.expansion == true and rec.tier == nil and rec.name == row.name and rec.number == row.number and rec.zone == row.zone, "row " .. i .. ": Config.species")
			t.check(Pools.byId[entry.id].stage == entry.stage and Pools.byId[entry.id].name == entry.name and Pools.legacyTier[entry.id] == nil, "row " .. i .. ": DepthPools")
		end
		for _, row in ipairs(Catalog.creatures) do
			t.check(Catalog.find(row.id) == row and not Cash.isExpansion(row.id), "an original: " .. row.id)
		end
		for stage, zone in ipairs(Catalog.zones) do
			if stage > 12 then
				break -- (phase 28) a Beyond Cosmic zone: its nine are its native list (ZCases.BC28)
			end
			t.equal(#Config.creatures[zone.id], 6, zone.id .. ": Config.creatures stays six")
			t.equal(#Config.expansionCreatures[zone.id], 3, zone.id .. ": three new")
			t.equal(#Config.poolOf(zone.id), 6, zone.id .. ": poolOf with the switch off")
			for k, rec in ipairs(Config.expansionCreatures[zone.id]) do
				t.check(rec.index == 6 + k and Cash.kitId[rec.id] == Pools.zones[stage].all[6 + k].id, zone.id .. ": new species " .. k .. " in pool order")
			end
		end
		w.sandboxFolder:SetAttribute("ExpansionEnabled", true)
		for _, zone in ipairs(Catalog.zones) do
			t.equal(#Config.poolOf(zone.id), 9, zone.id .. ": poolOf with the switch on")
			if zone.frontier then
				t.equal(#Config.expansionCreatures[zone.id], 0, zone.id .. ": (phase 28) no Expansion 01 species")
			end
		end
		w.close()
	end
end
