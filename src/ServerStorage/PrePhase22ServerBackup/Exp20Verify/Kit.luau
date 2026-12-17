--!nonstrict
-- Exp20Verify.Kit (VERIFY job of phase 20, Edit mode only, NOT part of the game).
-- The recorder of the independent checks and the helpers that drive a sandboxed world of ZHarness.
local Kit = {}

local function show(v)
	if type(v) == "string" then
		if #v > 110 then
			return '"' .. string.sub(v, 1, 110) .. '..." (' .. #v .. " chars)"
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
		if #current.lines < 16 then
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
	function T.wanted(name)
		local wanted = only == nil
		if type(only) == "string" then
			wanted = string.find(name, only, 1, true) ~= nil
		elseif type(only) == "table" then
			for _, prefix in ipairs(only) do
				wanted = wanted or string.sub(name, 1, #prefix) == prefix
			end
		end
		return wanted
	end
	function T.case(name, fn)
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
			return tostring(e) .. " @ " .. string.gsub(string.sub(debug.traceback("", 2), 1, 520), "\n", " | ")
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
		local out, pass, failed, bad = {}, 0, 0, 0
		for _, name in ipairs(T.order) do
			local g = T.groups[name]
			pass += g.pass
			failed += g.fail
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
		table.insert(out, 1, string.format("EXP20 VERIFY: %d groups, %d failed groups; %d checks passed, %d failed", #T.order, bad, pass, failed))
		return table.concat(out, "\n"), pass, failed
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

local rowCache = setmetatable({}, { __mode = "k" })
local textCache = {}
-- one generated row "a b c ..." (or "a|b|c") as a list, cached by its text
function Kit.row(text, separator)
	local hit = textCache[text]
	if hit then
		return hit
	end
	local list = string.split(text, separator or " ")
	if separator == nil then
		for i, token in ipairs(list) do
			list[i] = Kit.expand(token)
		end
	end
	textCache[text] = list
	return list
end

-- index of (size, mutation, yield) in a generated row of 144
function Kit.variantIndex(D, size, mutation, pct)
	local si = assert(table.find(D.sizes, size or "Standard"), "size " .. tostring(size))
	local mi = assert(table.find(D.mutations, mutation or "Natural"), "mutation " .. tostring(mutation))
	local yi = assert(table.find(D.yields, pct or 100), "yield " .. tostring(pct))
	return ((si - 1) * 4 + (mi - 1)) * 9 + yi
end

-- catalog id or kit id -> { zone, index (1..9), kit, name, ours, span, new }
local idCache = nil
function Kit.fish(D, id)
	if idCache == nil then
		idCache = {}
		for z, zone in ipairs(D.zones) do
			for i, f in ipairs(zone[8]) do
				local rec = { zone = z, index = i, kit = f[1], name = f[2], ours = f[3], span = f[4], new = f[5] }
				idCache[f[1]] = rec
				idCache[f[3]] = rec
			end
		end
	end
	return idCache[id]
end

-- rarity as an index 1..6 from a name, an index, or nil
function Kit.tierIndex(D, tier)
	if type(tier) == "number" then
		return tier
	end
	return table.find(D.tiers, tier)
end

-- the expected rate (Python) of one copy: id (either kind), rarity (name or index), size, mutation,
-- Cosmic rank, yield, landing (nil = neutral)
function Kit.expectRate(D, id, tier, size, mutation, stage, pct, meters)
	local f = assert(Kit.fish(D, id), "expectRate: unknown id " .. tostring(id))
	local t = assert(Kit.tierIndex(D, tier), "expectRate: unknown rarity " .. tostring(tier))
	local index = Kit.variantIndex(D, size, mutation, pct)
	local text = D.rates[f.zone][t]
	if f.zone == 12 and (stage or 0) > 0 then
		text = D.cosmic[stage][t]
	elseif f.zone == 11 and meters ~= nil then
		text = D.void[(meters - 100000) // 50000 + 1][t]
	end
	return Kit.row(text)[index]
end

-- the luck row (XOdds) of a loadout: base 2 | 5, bonus, perfect, feast, charge
function Kit.luckRow(O, base, bonus, perfect, feast, charge)
	for _, row in ipairs(O.luck) do
		if charge then
			if row[5] == 1 then
				return row
			end
		elseif row[5] == 0 and row[1] == base and row[2] == (bonus or 0) and (row[3] == 1) == (perfect == true) and (row[4] == 1) == (feast == true) then
			return row
		end
	end
	return nil
end

-- the six integer tickets and their total at ANY luck value (2 x base x luck from Rare up), in Luau
function Kit.tickets(D, luck)
	local list, total = {}, 0
	for i, base in ipairs(D.baseWeights) do
		local w = 2 * base * (i >= 3 and luck or 1)
		list[i] = w
		total += w
	end
	return list, total
end

-- "1 in N" by the phase-16 rule (whole with separators from 100 up, at most two decimals below)
function Kit.caption(n)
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

function Kit.near(a, b, tolerance)
	return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (tolerance or 1e-11) * math.max(math.abs(a), math.abs(b), 1e-300)
end

-- The switch of decision 2 inside a SANDBOX folder (never the live one): "on" / "off" set the
-- attribute ExpansionEnabled on the sandbox' Ocean folder (= ReplicatedStorage.Ocean for the cloned
-- modules); "config" turns Config.expansion.enabled to true in the CLONED Config source (no attribute);
-- nil leaves everything as shipped.
function Kit.switch(folder, mode)
	if mode == "on" then
		folder:SetAttribute("ExpansionEnabled", true)
	elseif mode == "off" then
		folder:SetAttribute("ExpansionEnabled", false)
	elseif mode == "config" then
		local config = folder:FindFirstChild("Config")
		local text, n = string.gsub(config.Source, "(expansion%s*=%s*{%s*enabled%s*=%s*)false", "%1true", 1)
		assert(n == 1, "Config has no 'expansion = { enabled = false' to turn on")
		config.Source = text
	end
end

-- shared modules of the candidate that the harness does not clone (MonsterCatalog, CreatureSizing,
-- anything new): cloned into the sandbox with the same path rewrite as the harness
function Kit.complete(folder, shared)
	if shared == nil then
		return
	end
	for _, m in ipairs(shared:GetChildren()) do
		if m:IsA("ModuleScript") and folder:FindFirstChild(m.Name) == nil then
			local clone = m:Clone()
			local text = clone.Source
			text = text:gsub('game:GetService%("ReplicatedStorage"%):WaitForChild%("Ocean"%)', "script.Parent")
			text = text:gsub('ReplicatedStorage:WaitForChild%("Ocean"%)', "script.Parent")
			clone.Source = text
			clone.Parent = folder
		end
	end
end

-- a started world of the harness (closed by the recorder when the case ends).
-- options.expansion = "on" | "off" | "config" | nil (Kit.switch before anything is required)
function Kit.open(ctx, options, harness, server, shared)
	options = options or {}
	local H = harness or ctx.H
	local folder = H.sandbox(server or ctx.server, shared or ctx.shared)
	if harness == nil then
		Kit.complete(folder, shared or ctx.shared)
	end
	Kit.switch(folder, options.expansion)
	local w = H.world(folder, options)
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

-- a world of the server as it was BEFORE phase 20 (Exp20Verify.Old19: clones taken from live at the
-- start of the phase, with the harness of that time)
function Kit.openOld(ctx, options)
	local old = assert(ctx.old, "Exp20Verify.Old19 is missing")
	return Kit.open(ctx, options, ctx.H19, old, old)
end

-- the candidate's modules, fresh, with their dependencies beside them; mode = Kit.switch mode
function Kit.modules(ctx, mode, old)
	local folder
	if old then
		folder = ctx.H19.sandbox(ctx.old, ctx.old)
	else
		folder = ctx.H.sandbox(ctx.server, ctx.shared)
		Kit.complete(folder, ctx.shared)
	end
	Kit.switch(folder, mode)
	local holder = { close = function()
		folder:Destroy()
	end }
	table.insert(ctx.T.worlds, holder)
	return function(name)
		local m = folder:FindFirstChild(name)
		if not m then
			return nil
		end
		return require(m)
	end, folder
end

-- join, the scripted first lift, dock it
function Kit.ready(w, userId)
	local p = w.join(userId or 41)
	w.lift(p, 1, 0.5)
	w.decide(p, "Dock", 1)
	w.seqNo = 1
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

-- The Market RemoteFunction of the sandboxed world (decision 4): state | nil, reason.
-- The harness may expose it as w.invoke(name, player, ...) or as a stand-in with OnServerInvoke.
function Kit.market(w, p, op, id, price)
	w.time = w.time + 0.3
	if type(w.invoke) == "function" then
		return w.invoke("Market", p, op, id, price)
	end
	local stand = nil
	for _, holder in ipairs({ w.events, w.functions, w.remoteFunctions, w.fns }) do
		if type(holder) == "table" and type(holder.Market) == "table" then
			stand = holder.Market
			break
		end
	end
	if stand == nil then
		error("the harness has no stand-in for the Market RemoteFunction (w.invoke / w.events.Market)", 0)
	end
	local fn = stand.OnServerInvoke
	if type(fn) ~= "function" then
		error("Market.OnServerInvoke is not bound", 0)
	end
	return fn(p, op, id, price)
end

-- one whole lift. options: { auto, boosted, hold (seconds; 1.1 = a Perfect), species, tier, size,
-- mutation, ticket (yield ticket) }. Forcing uses the Studio Preview actions.
function Kit.catch(w, p, options)
	options = options or {}
	w.seqNo = (w.seqNo or 1) + 1
	if options.ticket ~= nil then
		w.fire("Preview", p, "yieldTicket", options.ticket)
	end
	if options.species then
		Kit.force(w, p, options)
	end
	local hold = options.hold or 0.5
	if options.auto then
		w.fire("Begin", p, w.seqNo, { auto = true })
	elseif options.boosted then
		w.fire("Begin", p, w.seqNo, { boosted = true })
	else
		w.fire("Begin", p, w.seqNo)
	end
	w.wait(hold)
	w.fire("Release", p, w.seqNo, hold * 1000 + 50, false)
	local r = w.last("Result", p)
	if r == nil or r.seq ~= w.seqNo then
		error("lift " .. w.seqNo .. " gave no Result (Denied: " .. tostring(w.denied(p)) .. ")", 0)
	end
	return r
end

-- the Studio override of the NEXT catch: species (catalog id), and optionally its rarity, size, mutation
Kit.forceShape = nil -- set by Run once the Preview "species" shape of the candidate is known
function Kit.force(w, p, options)
	local extra = { size = options.size or "Standard", mutation = options.mutation or "Natural" }
	if options.tier ~= nil then
		local name = type(options.tier) == "number" and Kit.tierNames[options.tier] or options.tier
		local index = table.find(Kit.tierNames, name)
		extra.tier = name
		extra.tierName = name
		extra.rarity = name
		extra.tierIndex = index
	end
	w.fire("Preview", p, "species", options.species, extra)
end
Kit.tierNames = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }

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

-- every message the world sent, as text: "<remote> <userId> <JSON of the arguments>" (values JSON
-- cannot carry are shown by type); from message index `from` on
local function plain(v, depth)
	depth = depth or 0
	local t = type(v)
	if t == "table" then
		if depth > 12 then
			return "<deep>"
		end
		if rawget(v, "UserId") ~= nil and rawget(v, "attributes") ~= nil then
			return "<player " .. tostring(v.UserId) .. ">"
		end
		local out = {}
		for k, x in pairs(v) do
			out[type(k) == "number" and k or tostring(k)] = plain(x, depth + 1)
		end
		return out
	elseif t == "number" or t == "string" or t == "boolean" or t == "nil" then
		if t == "number" and (v ~= v or v == math.huge or v == -math.huge) then
			return "<" .. tostring(v) .. ">"
		end
		return v
	end
	return "<" .. typeof(v) .. ">"
end
Kit.plain = plain
-- canonical text of a value: sorted keys, %.17g numbers, functions shown as <function> (so two
-- tables of data are equal exactly when their texts are)
local function canon(v, depth)
	depth = depth or 0
	local t = type(v)
	if t == "nil" then
		return "null"
	elseif t == "boolean" then
		return tostring(v)
	elseif t == "number" then
		if v ~= v then
			return "NaN"
		end
		if v == math.floor(v) and math.abs(v) < 1e15 then
			return string.format("%d", v)
		end
		return string.format("%.17g", v)
	elseif t == "string" then
		return string.format("%q", v)
	elseif t == "table" then
		if depth > 14 then
			return "<deep>"
		end
		if rawget(v, "UserId") ~= nil and rawget(v, "attributes") ~= nil then
			return "<player " .. tostring(v.UserId) .. ">"
		end
		local keys = {}
		for k in pairs(v) do
			table.insert(keys, k)
		end
		table.sort(keys, function(a, b)
			local ta, tb = type(a), type(b)
			if ta ~= tb then
				return ta < tb
			end
			if ta == "number" or ta == "string" then
				return a < b
			end
			return tostring(a) < tostring(b)
		end)
		local parts = {}
		for _, k in ipairs(keys) do
			table.insert(parts, (type(k) == "string" and k or "[" .. tostring(k) .. "]") .. "=" .. canon(v[k], depth + 1))
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return "<" .. typeof(v) .. ">"
end
Kit.canon = canon
-- a value as a map "path" -> canonical leaf text
function Kit.flat(v, path, out)
	out = out or {}
	path = path or ""
	if type(v) == "table" then
		for k, x in pairs(v) do
			Kit.flat(x, path .. "." .. tostring(k), out)
		end
	else
		out[path] = canon(v)
	end
	return out
end
function Kit.encode(_H, value)
	return canon(value)
end
function Kit.transcript(H, w, from)
	local out = {}
	for i = (from or 0) + 1, #w.sent do
		local m = w.sent[i]
		local args = {}
		for k = 1, (m.args and m.args.n or 0) do
			args[k] = m.args[k]
		end
		local who = type(m.player) == "table" and m.player.UserId or tostring(m.player)
		table.insert(out, m.name .. " " .. tostring(who) .. " " .. Kit.encode(H, args))
	end
	return out
end

function Kit.copy(H, value)
	return H.JSON.decode(H.JSON.encode(value))
end

return Kit
