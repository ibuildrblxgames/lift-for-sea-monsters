--!nonstrict
-- Econ12Verify.Kit (VERIFY job of phase 12, Edit mode only, NOT part of the game).
-- The recorder of the independent checks and the helpers that drive a sandboxed world of ZHarness.
local Kit = {}

local function show(v)
	if type(v) == "string" then
		if #v > 90 then
			return '"' .. string.sub(v, 1, 90) .. '..." (' .. #v .. " chars)"
		end
		return '"' .. v .. '"'
	end
	return tostring(v)
end
Kit.show = show

-- T.case(name, fn): one named check group, protected. T.eq / T.ok / T.pass count inside it.
function Kit.recorder(only)
	local T = { groups = {}, order = {}, notes = {}, skipped = 0 }
	local current = nil
	local function fail(label, detail)
		current.fail += 1
		if #current.lines < 14 then
			table.insert(current.lines, label .. (detail and (" :: " .. detail) or ""))
		end
	end
	function T.pass(n)
		current.pass += (n or 1)
	end
	function T.ok(cond, label, detail)
		if cond then
			current.pass += 1
			return true
		end
		fail(label, detail)
		return false
	end
	function T.eq(got, want, label)
		if got == want then
			current.pass += 1
			return true
		end
		fail(label, "expected " .. show(want) .. ", got " .. show(got))
		return false
	end
	function T.fail(label, detail)
		fail(label, detail)
	end
	function T.note(text)
		table.insert(T.notes, text)
	end
	T.worlds = {}
	function T.case(name, fn)
		-- `only`: a text (the name contains it) or a list of texts (the name starts with one of them)
		local wanted = only == nil
		if type(only) == "string" then
			wanted = string.find(name, only, 1, true) ~= nil
		elseif type(only) == "table" then
			for _, prefix in ipairs(only) do
				wanted = wanted or string.sub(name, 1, #prefix) == prefix
			end
		end
		if not wanted then
			T.skipped += 1
			return
		end
		current = { name = name, pass = 0, fail = 0, lines = {} }
		T.groups[name] = current
		table.insert(T.order, name)
		local ok, err = xpcall(fn, function(e)
			return tostring(e) .. " @ " .. string.gsub(string.sub(debug.traceback("", 2), 1, 420), "\n", " | ")
		end)
		if not ok then
			fail("ERROR (the check could not finish)", err)
		end
		for _, w in ipairs(T.worlds) do
			pcall(w.close)
		end
		table.clear(T.worlds)
		task.wait()
	end
	function T.report()
		local out, pass, fail, bad = {}, 0, 0, 0
		for _, name in ipairs(T.order) do
			local g = T.groups[name]
			pass += g.pass
			fail += g.fail
			if g.fail > 0 then
				bad += 1
			end
			table.insert(out, string.format("%s %s  (%d pass, %d fail)", g.fail == 0 and "PASS" or "FAIL", name, g.pass, g.fail))
			for _, line in ipairs(g.lines) do
				table.insert(out, "      - " .. line)
			end
			if g.fail > #g.lines then
				table.insert(out, "      - ... and " .. (g.fail - #g.lines) .. " more")
			end
		end
		for _, note in ipairs(T.notes) do
			table.insert(out, "NOTE " .. note)
		end
		table.insert(out, 1, string.format("ECON12 VERIFY: %d groups, %d failed groups; %d checks passed, %d failed", #T.order, bad, pass, fail))
		return table.concat(out, "\n"), pass, fail
	end
	return T
end

-- "12e3" -> "12000" (text only)
function Kit.expand(token)
	local m, e = string.match(token, "^(%d+)e(%d+)$")
	if m then
		return m .. string.rep("0", tonumber(e))
	end
	return token
end

function Kit.row(text)
	local list = string.split(text, " ")
	for i, token in ipairs(list) do
		list[i] = Kit.expand(token)
	end
	return list
end

-- "1:4 0:5" -> { {1, 4}, {0, 5} }
function Kit.pairsOf(text)
	local out = {}
	for _, token in ipairs(string.split(text, " ")) do
		local a, b = string.match(token, "^(%-?%d+):(%-?%d+)$")
		table.insert(out, { tonumber(a), tonumber(b) })
	end
	return out
end

-- the expected rate of one copy from the Python tables (R = XRates): catalog or kit id
function Kit.expectRate(R, id, size, mutation, stage, pct, meters)
	local fish = nil
	for _, f in ipairs(R.fish) do
		if f[1] == id or f[2] == id then
			fish = f
			break
		end
	end
	assert(fish, "expectRate: unknown id " .. tostring(id))
	local si = assert(table.find(R.sizes, size or "Standard"), "size")
	local mi = assert(table.find(R.mutations, mutation or "Natural"), "mutation")
	local yi = assert(table.find(R.yields, pct or 100), "yield")
	local index = ((si - 1) * 4 + (mi - 1)) * 9 + yi
	local row = fish[5]
	if fish[3] == 12 and (stage or 0) > 0 then
		row = R.cosmic[stage][fish[1]]
	elseif fish[3] == 11 and meters ~= nil then
		row = R.void[(meters - 100000) // 50000][fish[1]]
	end
	return Kit.expand(string.split(row, " ")[index])
end

-- a started world of the harness (closed by the recorder when the case ends)
function Kit.open(ctx, options)
	local folder = ctx.H.sandbox(ctx.server, ctx.shared)
	local w = ctx.H.world(folder, options)
	local closed = false
	function w.close()
		if closed then
			return
		end
		closed = true
		pcall(w.stop)
		folder:Destroy()
	end
	table.insert(ctx.T.worlds, w)
	return w
end

-- join, the scripted first lift, dock it
function Kit.ready(w, userId)
	local p = w.join(userId or 41)
	w.lift(p, 1, 0.5)
	w.decide(p, "Dock", 1)
	return p
end

-- sell every creature in the tank (the wallet then earns nothing)
function Kit.sellAll(w, p)
	local snap = w.snap(p)
	for i, slot in ipairs(snap.slots) do
		if slot then
			w.fire("Tank", p, "sell", { slot = i, uid = slot.uid })
		end
	end
end

-- Notice "Trained" payloads sent to p after message index `mark`
function Kit.trainedSince(w, p, mark)
	local list = {}
	for i = mark + 1, #w.sent do
		local m = w.sent[i]
		if m.name == "Notice" and m.player == p and m.args[1] == "Trained" then
			table.insert(list, m.args[2])
		end
	end
	return list
end

-- total gym XP of a profile, counted with the EXPECTED thresholds (X.needed), not the module's
function Kit.totalXp(X, profile)
	local sum = profile.gym.xp
	for level = 1, profile.gym.level - 1 do
		sum += X.needed[level]
	end
	return sum
end

-- one fast rep on the server's clock (39/64 s: at least 0.6 s, less than two reps). Returns the
-- Trained notices it produced and the change of Strength / total XP.
function Kit.rep(ctx, w, p, profile)
	local mark = #w.sent
	local s0, x0 = profile.strength, Kit.totalXp(ctx.X, profile)
	w.tick(39 / 64)
	local notices = Kit.trainedSince(w, p, mark)
	return notices, profile.strength - s0, Kit.totalXp(ctx.X, profile) - x0
end

-- the wallet in thousandths of a dollar from a snapshot (small wallets only: a Luau number)
function Kit.milli(snap)
	return tonumber(snap.coins) * 1000 + snap.milli
end

function Kit.deepEqual(a, b, path, diffs, limit)
	path = path or ""
	if type(a) ~= type(b) then
		if #diffs < (limit or 40) then
			table.insert(diffs, path .. ": " .. show(a) .. " vs " .. show(b))
		end
		return
	end
	if type(a) ~= "table" then
		if a ~= b and not (a ~= a and b ~= b) then
			if #diffs < (limit or 40) then
				table.insert(diffs, path .. ": " .. show(a) .. " vs " .. show(b))
			end
		end
		return
	end
	local seen = {}
	for k, v in pairs(a) do
		seen[k] = true
		Kit.deepEqual(v, b[k], path .. "." .. tostring(k), diffs, limit)
	end
	for k, v in pairs(b) do
		if not seen[k] then
			Kit.deepEqual(nil, v, path .. "." .. tostring(k), diffs, limit)
		end
	end
end

return Kit
