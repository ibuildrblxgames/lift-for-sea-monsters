--!nonstrict
-- Econ12Verify.Shape: "every snapshot field and notice the client reads today: add fields, never
-- rename or remove". The same scripted visit is played on the pre-economy server (ServerStorage.
-- PreEconomyBackup) and on the candidate; every key path (and its value type) the old server sent
-- on a remote must still be sent by the candidate. The client scripts are unchanged, so this is
-- what keeps the UI working.
-- (phase 17, SERVER job) REWRITTEN for the kit's permanent bait and independent rarity. The old
-- Bait Shop path (Shop "baitQuote" / "baitBuy" / "baitEquip", the BaitOffer remote, portions) is
-- RETIRED ON PURPOSE, so on the candidate the visit uses THE bait shop (the Market RemoteFunction:
-- its answers are recorded as Market(read) / Market(buy) / Market(details)) and the paths in
-- RETIRED below may be missing: they are listed in a note, every other missing path fails.
return function(ctx)
	local T, K = ctx.T, ctx.K
	local H = ctx.H
	local backup = ctx.backup

	local function walk(value, path, into, depth)
		local kind = type(value)
		if kind == "userdata" or kind == "vector" then
			kind = typeof(value)
		end
		into[path] = into[path] or {}
		into[path][kind] = true
		if kind ~= "table" or depth > 6 then
			return
		end
		local n = #value
		for k, v in pairs(value) do
			if type(k) == "number" and k >= 1 and k <= n and k % 1 == 0 then
				walk(v, path .. "[]", into, depth + 1)
			elseif type(k) == "string" then
				-- creature ids, food ids and receipt ids are data, not field names
				local key = k
				if string.match(k, "^%d%d%-") or path == "Snapshot.log" or string.find(path, "stock$") or string.find(path, "receipts$") then
					key = "*"
				end
				walk(v, path .. "." .. key, into, depth + 1)
			end
		end
	end

	-- old paths phase 17 removes on purpose (Lua patterns on the path)
	local RETIRED = {
		"^BaitOffer%(", -- the retired quote remote (the Details quote is Market "details")
		"portions", "%.stock", "%.uses$", "unitsAfter", -- a bait is permanent: no pack, no stock, no portion counter
		"^Notice%.Bought%.left$", "^Notice%.Bought%.added$",
		-- a pool of the 100x offer is the kit's pool now: six equally likely species (`outcomes`, no
		-- rarity of their own) and its own rarity table (`rarity.outcomes`, `rarity.total`); the old
		-- one-draw pool had a tier on every creature row and a `weights` array
		"^ShopOffer%(slam_%d+%)%.%a+%.outcomes%[%]%.tier", "^ShopOffer%(slam_%d+%)%.%a+%.weights",
	}
	-- an old value type phase 17 retires on purpose: Notice "Equipped" { id = false } was the bare
	-- chain chosen in the old shop; the kit's Market only equips an owned bait (id = a bait id)
	local RETYPED = { ["Notice.Equipped.id"] = "boolean" }
	local function retired(path)
		for _, pattern in ipairs(RETIRED) do
			if string.find(path, pattern) then
				return true
			end
		end
		return false
	end

	local function visit(server, shared)
		local folder = H.sandbox(server, shared)
		local w = H.world(folder, { pier = true })
		local returned = {}
		local ok, err = pcall(function()
			local p = w.join(41)
			local seq = 0
			local function lift(options)
				seq += 1
				w.fire("Begin", p, seq, options)
				w.wait(0.5)
				w.fire("Release", p, seq, 550, false)
				local r = w.last("Result", p)
				assert(r and r.seq == seq, "no Result for lift " .. seq)
				return r
			end
			w.U = 0.5
			lift()
			w.decide(p, "Dock", 1)
			w.fire("Preview", p, "strength", 120)
			lift()
			w.decide(p, "Release")
			lift()
			w.decide(p, "Dock", 2)
			local r = lift()
			w.wait(30)
			w.fire("Decision", p, r.catchId, "Carry")
			w.fire("Decision", p, r.catchId, "Replace", 2)
			lift()
			w.decide(p, "Swap", 1)
			lift({ auto = true })
			w.decide(p, "Dock", 3)
			w.fire("Preview", p, "charges", 2)
			lift({ boosted = true })
			w.decide(p, "Dock", 4)
			w.fire("Preview", p, "coins", 100000)
			local market = w.events.Market and type(w.events.Market.OnServerInvoke) == "function"
			if market then
				-- (phase 17) THE bait shop: the state, one tap that buys and equips, the Details quote
				returned["Market(read)"] = w.market(p, "read")
				returned["Market(details)"] = w.market(p, "details", "bread_bite")
				returned["Market(buy)"] = w.market(p, "buy", "bread_bite", "40")
				w.fire("Preview", p, "stock", { id = "reef_shrimp", n = 1 })
				returned["Market(equip)"] = w.market(p, "equip", "reef_shrimp") -- a free switch (Notice "Equipped")
				w.market(p, "equip", "bread_bite")
			else
				w.fire("Shop", p, "baitQuote", "bread_bite")
				local _, q = w.last("BaitOffer", p)
				w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q and q.key })
			end
			lift()
			w.decide(p, "Release")
			lift({ auto = true }) -- an AUTO lift with a bait on the chain
			w.decide(p, "Release")
			if market then
				w.fire("Preview", p, "stock", { id = "bread_bite", n = 0 })
			else
				w.fire("Shop", p, "baitEquip", false)
				w.fire("Shop", p, "baitQuote", "feast")
			end
			w.fire("Shop", p, "offer", "slam_1")
			w.fire("Shop", p, "offer", "pearl_1")
			w.fire("Shop", p, "offer", "rich")
			w.fire("Shop", p, "buyAurora")
			w.fire("Shop", p, "buyCosmic")
			w.fire("Shop", p, "buyStation")
			w.fire("Pin", p, 3, true)
			w.fire("Zone", p, "set", 1)
			w.fire("Zone", p, "set", nil)
			local snap = w.snap(p)
			w.fire("Tank", p, "sell", { slot = 4, uid = snap.slots[4] and snap.slots[4].uid })
			w.fire("Tank", p, "sell", { slot = 3, uid = snap.slots[3] and snap.slots[3].uid })
			w.fire("Preview", p, "pass", "rich", true)
			w.fire("Preview", p, "receipt", "pack1")
			w.fire("Begin", p, "x")
			w.move(p, "training")
			w.gym(p, "Start")
			for _ = 1, 30 do
				w.tick(39 / 64)
			end
			w.gym(p, "Stop")
			w.gym(p, "Quote")
			w.gym(p, "Cancel")
			local quote = w.gym(p, "Quote")
			w.gym(p, "Buy", quote and quote.quote or "x")
			w.gym(p, "Start")
			for _ = 1, 5 do
				w.tick(39 / 64)
			end
			w.gym(p, "Stop")
			w.snap(p)
		end)
		local paths = {}
		for _, m in ipairs(w.sent) do
			local name = m.name
			local first = m.args[1]
			if name == "Notice" then
				walk(m.args[2], "Notice." .. tostring(first), paths, 0)
			elseif name == "BaitOffer" or name == "ShopOffer" then
				walk(m.args[2], name .. "(" .. tostring(first) .. ")", paths, 0)
			else
				walk(first, name, paths, 0)
			end
		end
		for name, value in pairs(returned) do
			walk(value, name, paths, 0)
		end
		pcall(w.stop)
		folder:Destroy()
		return paths, ok, err
	end

	T.case("K1 payload shape: every field (and its type) the pre-economy server sends on Snapshot / Result / Notice / ShopOffer / GymAction in a scripted visit is still sent by the candidate, except what phase 17 retires on purpose (the BaitOffer remote, stock / portions / uses); the phase 17 contract fields are sent", function()
		if not T.ok(backup ~= nil and backup:FindFirstChild("ServerScriptService_Ocean") ~= nil, "PreEconomyBackup exists") then
			return
		end
		local old, okOld, errOld = visit(backup.ServerScriptService_Ocean, backup.ReplicatedStorage_Ocean)
		local new, okNew, errNew = visit(ctx.server, ctx.shared)
		T.ok(okOld, "the scripted visit runs on the pre-economy server", tostring(errOld))
		T.ok(okNew, "the scripted visit runs on the candidate", tostring(errNew))
		local names = {}
		for path in pairs(old) do
			table.insert(names, path)
		end
		table.sort(names)
		local gone = {}
		for _, path in ipairs(names) do
			local kinds = new[path]
			if kinds == nil and retired(path) then
				table.insert(gone, path)
			elseif kinds == nil then
				T.fail("missing on the candidate: " .. path)
			else
				local lost = {}
				for kind in pairs(old[path]) do
					if not kinds[kind] and RETYPED[path] ~= kind then
						table.insert(lost, kind)
					end
				end
				T.ok(#lost == 0, path .. " keeps its type", "was " .. table.concat(lost, " / ") .. ", is not any more")
			end
		end
		T.note("K1 old fields retired on purpose by phase 17 (" .. #gone .. "): " .. string.sub(table.concat(gone, ", "), 1, 2500))
		-- the fields of the phase 16 / phase 17 contract are sent, with these types
		for _, row in ipairs({
			{ "Result.oddsN", "number" }, { "Result.oddsText", "string" }, { "Result.oddsParts", "table" },
			{ "Result.oddsParts.species", "number" }, { "Result.oddsParts.rarity", "number" }, { "Result.oddsParts.size", "number" }, { "Result.oddsParts.mutation", "number" }, { "Result.oddsParts.yield", "number" },
			{ "Result.oneIn", "number" }, { "Result.chance", "number" }, { "Result.percent", "number" },
			{ "Result.tier", "number" }, { "Result.tierName", "string" }, { "Result.stage", "number" }, { "Result.depthVersion", "number" },
			{ "Result.variantOddsText", "string" }, { "Result.variantWeight", "number" }, { "Result.variantTotal", "number" },
			{ "Result.baitId", "string" }, { "Result.lureId", "string" }, { "Result.auto", "boolean" }, { "Result.gift", "boolean" },
			{ "Result.receipt.cashPerSecond", "string" }, { "Result.receipt.minPerSecond", "string" }, { "Result.receipt.tier", "string" }, { "Result.receipt.oddsText", "string" },
			{ "Snapshot.luck.auto", "number" }, { "Snapshot.luck.boosted", "number" }, { "Snapshot.luck.bonus", "number" }, { "Snapshot.luck.feast", "boolean" },
			{ "Snapshot.pending.oddsN", "number" }, { "Snapshot.pending.oddsText", "string" }, { "Snapshot.pending.tierName", "string" },
			{ "Snapshot.bait.version", "number" }, { "Snapshot.bait.equipped", "string" }, { "Snapshot.bait.owned.bread_bite", "boolean" }, { "Snapshot.bait.feast", "boolean" },
			{ "Snapshot.baitShop.items[].owned", "boolean" }, { "Snapshot.baitShop.items[].equipped", "boolean" }, { "Snapshot.baitShop.items[].unlocked", "boolean" }, { "Snapshot.baitShop.items[].price", "string" },
			{ "Snapshot.slots[].tier", "number" }, { "Snapshot.slots[].tierName", "string" }, { "Snapshot.slots[].rate", "string" },
			{ "Notice.Bought.permanent", "boolean" }, { "Notice.Bought.equipped", "boolean" }, { "Notice.Bought.price", "string" },
			{ "Market(read).cash", "string" }, { "Market(read).bestLandedMeters", "number" }, { "Market(read).owned", "table" }, { "Market(read).eligible", "boolean" },
			{ "Market(read).feastEnabled", "boolean" }, { "Market(read).hasFeast", "boolean" }, { "Market(read).feastConfigured", "boolean" }, { "Market(read).canPromptFeast", "boolean" }, { "Market(read).detailsReady", "boolean" },
			{ "Market(read).items[].id", "string" }, { "Market(read).items[].price", "string" }, { "Market(read).items[].owned", "boolean" }, { "Market(read).items[].equipped", "boolean" }, { "Market(read).items[].unlocked", "boolean" }, { "Market(read).items[].bonus", "number" },
			{ "Market(buy).cash", "string" }, { "Market(buy).equipped", "string" }, { "Market(buy).owned.bread_bite", "boolean" },
			{ "Market(details).price", "string" }, { "Market(details).permanent", "boolean" }, { "Market(details).bonus", "number" }, { "Market(details).owned", "boolean" },
			{ "Market(details).selected.multiplier", "number" }, { "Market(details).selected.outcomes[].percent", "number" }, { "Market(details).selected.rarity.outcomes[].percent", "number" }, { "Market(details).selected.rarity.outcomes[].basePerSecond", "string" },
			{ "Market(details).selectedPerfect.variants.outcomes[].weight", "number" }, { "Market(details).plain.rarity.total", "number" }, { "Market(details).current.rarity.total", "number" },
			{ "Market(details).auto.multiplier", "number" }, { "Market(details).boosted.multiplier", "number" },
			{ "Market(details).specimen.yields[].pct", "number" }, { "Market(details).specimen.minimumPerSecond", "string" },
		}) do
			T.ok(new[row[1]] ~= nil and new[row[1]][row[2]] == true, "phase 17: the candidate sends " .. row[1] .. " as a " .. row[2])
		end
		-- ... and what must NOT be sent any more
		local leftovers = {}
		for path in pairs(new) do
			if string.find(path, "^BaitOffer%(") or string.find(path, "portions") or string.find(path, "%.stock") or string.find(path, "%.uses$") then
				table.insert(leftovers, path)
			end
		end
		table.sort(leftovers)
		T.ok(#leftovers == 0, "phase 17: no BaitOffer, no stock, no portions, no uses anywhere in what the candidate sends", table.concat(leftovers, ", "))
		local added = {}
		for path in pairs(new) do
			if old[path] == nil then
				table.insert(added, path)
			end
		end
		table.sort(added)
		T.note("K1 fields the candidate ADDS (" .. #added .. "): " .. string.sub(table.concat(added, ", "), 1, 2500))
	end)
end
