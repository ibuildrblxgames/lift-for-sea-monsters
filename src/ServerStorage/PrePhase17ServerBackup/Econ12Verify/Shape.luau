--!nonstrict
-- Econ12Verify.Shape: "every snapshot field and notice the client reads today: add fields, never
-- rename or remove". The same scripted visit is played on the pre-economy server (ServerStorage.
-- PreEconomyBackup) and on the candidate; every key path (and its value type) the old server sent
-- on a remote must still be sent by the candidate. The client scripts are unchanged, so this is
-- what keeps the UI working.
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

	local function visit(server, shared)
		local folder = H.sandbox(server, shared)
		local w = H.world(folder, { pier = true })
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
			w.fire("Shop", p, "baitQuote", "bread_bite")
			local _, q = w.last("BaitOffer", p)
			w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q and q.key })
			lift()
			w.decide(p, "Release")
			lift({ auto = true }) -- (phase 16) an AUTO lift with food on the chain
			w.decide(p, "Release")
			w.fire("Shop", p, "baitEquip", false)
			w.fire("Shop", p, "baitQuote", "feast")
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
		pcall(w.stop)
		folder:Destroy()
		return paths, ok, err
	end

	T.case("K1 payload shape: every field (and its type) the pre-economy server sends on Snapshot / Result / Notice / BaitOffer / ShopOffer / GymAction in a scripted visit is still sent by the candidate", function()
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
		for _, path in ipairs(names) do
			local kinds = new[path]
			if kinds == nil then
				T.fail("missing on the candidate: " .. path)
			else
				local lost = {}
				for kind in pairs(old[path]) do
					if not kinds[kind] then
						table.insert(lost, kind)
					end
				end
				T.ok(#lost == 0, path .. " keeps its type", "was " .. table.concat(lost, " / ") .. ", is not any more")
			end
		end
		-- (phase 16) the fields that phase adds or redefines are sent, with these types
		for _, row in ipairs({
			{ "Result.oddsN", "number" }, { "Result.oddsText", "string" }, { "Result.oddsParts", "table" },
			{ "Result.oddsParts.species", "number" }, { "Result.oddsParts.size", "number" }, { "Result.oddsParts.mutation", "number" }, { "Result.oddsParts.yield", "number" },
			{ "Result.oneIn", "number" }, { "Result.chance", "number" }, { "Result.percent", "number" },
			{ "Result.baitId", "string" }, { "Result.auto", "boolean" }, { "Result.portionsLeft", "number" },
			{ "Snapshot.luck.auto", "number" }, { "Snapshot.pending.oddsN", "number" }, { "Snapshot.pending.oddsText", "string" },
			{ "BaitOffer(bread_bite).pools.auto.multiplier", "number" }, { "BaitOffer(bread_bite).pools.auto.outcomes[].percent", "number" },
			{ "BaitOffer(bread_bite).pools.selectedAuto.multiplier", "number" },
			{ "BaitOffer(bread_bite).luck.auto", "number" }, { "BaitOffer(bread_bite).luck.selectedAuto", "number" },
		}) do
			T.ok(new[row[1]] ~= nil and new[row[1]][row[2]] == true, "phase 16: the candidate sends " .. row[1] .. " as a " .. row[2])
		end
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
