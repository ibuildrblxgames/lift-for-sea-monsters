--!nonstrict
-- Lots18Verify.Kit (VERIFY job of phase 18, Edit mode only, NOT part of the game).
-- The recorder of the independent checks and this checker's OWN stand-ins for a sandboxed world of
-- ZHarness with several players on different lots: fake players (attributes, Kick, RespawnLocation,
-- a log of what the server did to them and when), a recording PierBuilder (every call with its lot
-- and how it was reached: forLot(k) or the module level), per-user game pass ownership and a net
-- "what does lot k show" model built from the recorded calls.
local Kit = {}

-- the contract's numbers (CONTRACT18 point 1), never read from the game
Kit.OFFSETS = { 0, 44, -44, 88 }
Kit.FULL = "This server is full, please rejoin."
Kit.FEAST_PASS = 2121419702
Kit.SETTERS = { "setExhibit", "setDisc", "setMedallion", "setSign", "setDial", "setCoralTease", "setRigTier", "setSlamLevel", "setBait", "setStallOwner", "setPlotName" }

local function show(v)
	if type(v) == "string" then
		if #v > 140 then
			return '"' .. string.sub(v, 1, 140) .. '..." (' .. #v .. " chars)"
		end
		return '"' .. v .. '"'
	end
	return tostring(v)
end
Kit.show = show

-- a canonical text of any plain value (tables by sorted key), for "nothing changed" comparisons
local function dump(value, depth)
	depth = depth or 0
	local kind = type(value)
	if kind ~= "table" then
		if kind == "string" then
			return '"' .. value .. '"'
		end
		return tostring(value)
	end
	if depth > 12 then
		return "{...}"
	end
	local keys = {}
	for key in pairs(value) do
		table.insert(keys, key)
	end
	table.sort(keys, function(a, b)
		if type(a) == type(b) and (type(a) == "number" or type(a) == "string") then
			return a < b
		end
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, key in ipairs(keys) do
		table.insert(parts, tostring(key) .. "=" .. dump(value[key], depth + 1))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end
Kit.dump = dump

-- where two dumps differ (short, for a failure line)
function Kit.diff(a, b)
	if a == b then
		return ""
	end
	local n = math.min(#a, #b)
	local at = n + 1
	for i = 1, n do
		if string.byte(a, i) ~= string.byte(b, i) then
			at = i
			break
		end
	end
	local from = math.max(1, at - 60)
	return "before ..." .. string.sub(a, from, at + 60) .. "... after ..." .. string.sub(b, from, at + 60) .. "..."
end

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
		if not T.wanted(name) then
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
		table.insert(out, 1, string.format("LOTS18 VERIFY: %d groups, %d failed groups; %d checks passed, %d failed", #T.order, bad, pass, failed))
		return table.concat(out, "\n"), pass, failed
	end
	return T
end

local function signal()
	local s = { handlers = {} }
	function s:Connect(fn)
		table.insert(self.handlers, fn)
		local connection = { Connected = true }
		function connection:Disconnect()
			self.Connected = false
			local i = table.find(s.handlers, fn)
			if i then
				table.remove(s.handlers, i)
			end
		end
		return connection
	end
	function s:Once(fn)
		local connection
		connection = self:Connect(function(...)
			connection:Disconnect()
			fn(...)
		end)
		return connection
	end
	function s:Fire(...)
		for _, handler in ipairs(table.clone(self.handlers)) do
			task.spawn(handler, ...)
		end
	end
	return s
end
Kit.signal = signal

-- The recording PierBuilder of this checker (the contract's API, point 4): forLot(k) hands out a
-- table whose every function records { lot = k, via = "forLot", method, args }; the module-level
-- setters record { lot = 1, via = "module" } (they mean lot 1); setOwner records { lot = k,
-- method = "setOwner", args = { userId | nil, displayName } }.
Kit.STUB = [[
local P = { calls = {}, handles = {}, owners = {} }
local function log(lot, via, method, ...)
	table.insert(P.calls, { lot = lot, via = via, method = method, args = table.pack(...) })
end
function P.forLot(k)
	local key = k == nil and "nil" or k
	local handle = P.handles[key]
	if handle == nil then
		handle = setmetatable({}, { __index = function(_, method)
			return function(...)
				log(k, "forLot", method, ...)
			end
		end })
		P.handles[key] = handle
	end
	return handle
end
function P.setOwner(k, userId, displayName)
	log(k, "module", "setOwner", userId, displayName)
	if k ~= nil then
		P.owners[k] = userId or 0
	end
end
function P.build()
	log(0, "module", "build")
end
-- questions the server may ask (not world calls: not recorded)
P.lotCount = 4
P.standIns = {}
P.lotFunctions = { "setExhibit", "setDisc", "setMedallion", "setSign", "setDial", "setCoralTease", "setRigTier", "setSlamLevel", "setBait", "setStallOwner", "setPlotName" }
function P.owner(k)
	local id = k ~= nil and P.owners[k] or nil
	return (type(id) == "number" and id > 0) and id or nil
end
function P.isVacant(k)
	return P.owner(k) == nil
end
function P.pier(_k)
	return nil
end
return setmetatable(P, { __index = function(_, method)
	return function(...)
		log(1, "module", method, ...)
	end
end })
]]

-- A started world of the harness with this checker's recording PierBuilder (or, options.builder =
-- a ModuleScript already parented in `options.folder`, the real one).
-- options: { isStudio, store, backend, jobId, feast, studioLot (the attribute StudioLot on the
-- sandbox's Ocean folder), folder (a sandbox made earlier), real (true: the folder's PierBuilder is
-- the real builder: nothing is recorded) }
function Kit.open(ctx, options)
	options = options or {}
	local H = options.H or ctx.H
	local folder = options.folder or H.sandbox(options.server or ctx.server, options.shared or ctx.shared)
	if not folder:FindFirstChild("Lots") then
		local source = (options.shared or ctx.shared):FindFirstChild("Lots") or game:GetService("ReplicatedStorage").Ocean:FindFirstChild("Lots")
		if source then
			source:Clone().Parent = folder
		end
	end
	local rec = nil
	if not options.real then
		for _, child in ipairs(folder:GetChildren()) do
			if child.Name == "PierBuilder" then
				child:Destroy()
			end
		end
		local stub = Instance.new("ModuleScript")
		stub.Name = "PierBuilder"
		stub.Source = Kit.STUB
		stub.Parent = folder
		rec = require(stub)
	end
	if options.studioLot ~= nil then
		folder:SetAttribute("StudioLot", options.studioLot)
	end
	local worldOptions = {
		pier = true,
		isStudio = options.isStudio,
		store = options.store,
		backend = options.backend,
		jobId = options.jobId,
		feast = options.feast,
		studioLot = options.studioLot,
		lots = true,
	}
	local w = H.world(folder, worldOptions)
	w.rec = rec
	w.calls = rec and rec.calls or {}
	w.folder18 = folder
	-- game passes per user (the harness answers for everybody alike): ownsBy[userId][passId] = bool
	w.ownsBy = {}
	local market = w.market
	rawset(market, "UserOwnsGamePassAsync", function(_, userId, passId)
		local mine = w.ownsBy[userId]
		if mine and mine[passId] ~= nil then
			return mine[passId] == true
		end
		return w.owns[passId] == true
	end)
	local okLots, lots = pcall(function()
		return require(folder:FindFirstChild("Lots"))
	end)
	w.Lots = okLots and lots or nil
	w.people = {}
	local closed = false
	w.everyone = {}
	function w.close()
		if closed then
			return
		end
		closed = true
		-- fields of a Player this checker's stand-in does not have and the server read
		ctx.T.unknownSeen = ctx.T.unknownSeen or {}
		for _, p in ipairs(w.everyone) do
			for key in pairs(p.unknown) do
				if not ctx.T.unknownSeen[key] then
					ctx.T.unknownSeen[key] = true
					ctx.T.note("the server read Player." .. tostring(key) .. ", which this checker's stand-in player does not have (it got nil)")
				end
			end
		end
		pcall(w.stop)
		if not options.keepFolder then
			folder:Destroy()
		end
	end
	table.insert(ctx.T.worlds, w)
	return w
end

-- a point of lot k: a lot-1 layout position moved by the CONTRACT's offset, 3 studs above the floor
function Kit.spot(w, k, name)
	local L = w.Config.layout
	local base = name
	if type(name) == "string" then
		if name == "station" then
			base = L.feetMarker
		elseif name == "training" then
			base = L.training
		elseif name == "spawn" then
			base = L.spawn
		elseif name == "stall" then
			base = L.shop.pos
		elseif name == "tank" then
			base = L.tankDrop
		elseif name == "far" then
			return Vector3.new(500, 3, 500)
		else
			error("unknown spot " .. tostring(name))
		end
	end
	local world = L.origin:PointToWorldSpace(base)
	return Vector3.new(world.X + (Kit.OFFSETS[k] or 0), world.Y + 3, world.Z)
end

function Kit.stand(w, p, k, name)
	p.root.Position = Kit.spot(w, k, name or "station")
end

-- a stand-in player of this checker. It logs what the server does to it:
--   p.log = { { kind = "attr", key, value, snapshots = Snapshots sent to it so far, reads = data
--   store reads for it so far } | { kind = "respawn", value, lot } | { kind = "load", lot } }
--   p.kicks = { message, .. }      p.unknown = { [key] = times a missing field was read }
function Kit.player(w, userId, displayName)
	local root = { Position = Vector3.new(500, 3, 500), Name = "HumanoidRootPart" }
	function root:IsA(class)
		return class == "BasePart" or class == "Part"
	end
	local humanoid = { Health = 100, MaxHealth = 100 }
	local character = { Name = "P" .. userId, PrimaryPart = root }
	function character:FindFirstChildOfClass(class)
		return class == "Humanoid" and humanoid or nil
	end
	function character:FindFirstChild(name)
		if name == "HumanoidRootPart" then
			return root
		elseif name == "Humanoid" then
			return humanoid
		end
		return nil
	end
	character.WaitForChild = character.FindFirstChild
	function character:GetPivot()
		return CFrame.new(root.Position)
	end
	local p = {
		UserId = userId,
		Name = "P" .. userId,
		DisplayName = displayName or ("Disp" .. userId),
		Parent = w.players,
		Character = character,
		CharacterAdded = signal(),
		CharacterRemoving = signal(),
		attributes = {},
		log = {},
		kicks = {},
		unknown = {},
		root = root,
		humanoid = humanoid,
		seq = 0,
		kicked = false,
	}
	function character:PivotTo(cf)
		root.Position = cf.Position
		table.insert(p.log, { kind = "pivot", value = cf.Position })
	end
	local function storeReads()
		return w.reads and (w.reads[userId] or 0) or 0
	end
	function p:SetAttribute(key, value)
		self.attributes[key] = value
		table.insert(self.log, { kind = "attr", key = key, value = value, snapshots = w.count("Snapshot", self), reads = storeReads(), loaded = w.LiftService.getProfile(self) ~= nil })
	end
	function p:GetAttribute(key)
		return self.attributes[key]
	end
	function p:GetAttributes()
		return table.clone(self.attributes)
	end
	local attributeSignals = {}
	function p:GetAttributeChangedSignal(key)
		attributeSignals[key] = attributeSignals[key] or signal()
		return attributeSignals[key]
	end
	function p:Kick(message)
		table.insert(self.kicks, message == nil and "" or tostring(message))
		self.kicked = true
	end
	function p:IsA(class)
		return class == "Player" or class == "Instance"
	end
	function p:IsDescendantOf(_ancestor)
		return rawget(self, "Parent") ~= nil
	end
	function p:LoadCharacter()
		table.insert(self.log, { kind = "load", lot = self.attributes.Lot, respawn = rawget(self, "RespawnLocation") })
		self.CharacterAdded:Fire(self.Character)
	end
	p.LoadCharacterAsync = p.LoadCharacter
	local optional = { RespawnLocation = true, Team = true, ReplicationFocus = true }
	setmetatable(p, {
		__index = function(self, key)
			if not optional[key] and type(key) == "string" then
				self.unknown[key] = (self.unknown[key] or 0) + 1
			end
			return nil
		end,
		__newindex = function(self, key, value)
			rawset(self, key, value)
			if key == "RespawnLocation" then
				table.insert(self.log, { kind = "respawn", value = value, lot = self.attributes.Lot, snapshots = w.count("Snapshot", self), reads = storeReads() })
			end
		end,
	})
	return p
end

-- count the data store reads per user id (a memory backend only): w.reads[userId]
function Kit.watchStore(w)
	local backend = w.backend
	if type(backend) ~= "table" or type(backend.GetAsync) ~= "function" or w.reads then
		w.reads = w.reads or {}
		return
	end
	w.reads = {}
	local function userOf(key)
		local id = string.match(tostring(key), "(%d+)%D*$")
		return id and tonumber(id) or nil
	end
	local get, update = backend.GetAsync, backend.UpdateAsync
	backend.GetAsync = function(self, key, ...)
		local id = userOf(key)
		if id then
			w.reads[id] = (w.reads[id] or 0) + 1
		end
		return get(self, key, ...)
	end
	backend.UpdateAsync = function(self, key, ...)
		local id = userOf(key)
		if id then
			w.reads[id] = (w.reads[id] or 0) + 1
		end
		return update(self, key, ...)
	end
end

function Kit.leave(w, p)
	w.players.PlayerRemoving:Fire(p)
	local i = table.find(w.players.list, p)
	if i then
		table.remove(w.players.list, i)
	end
	rawset(p, "Parent", nil)
	local j = table.find(w.people, p)
	if j then
		table.remove(w.people, j)
	end
end

-- a player joins (Players.PlayerAdded). A kicked player is removed again as Roblox does.
-- Returns the player and its lot (the attribute "Lot" the server set), standing at its own station.
function Kit.join(w, userId, displayName)
	local p = Kit.player(w, userId, displayName)
	table.insert(w.players.list, p)
	if w.everyone then
		table.insert(w.everyone, p)
	end
	p.callsAtJoin = #w.calls
	p.sentAtJoin = #w.sent
	p.readsAtJoin = w.reads and (w.reads[userId] or 0) or 0
	w.players.PlayerAdded:Fire(p)
	if p.kicked then
		Kit.leave(w, p)
		return p, nil
	end
	table.insert(w.people, p)
	local k = p.attributes.Lot
	if type(k) == "number" and Kit.OFFSETS[k] then
		Kit.stand(w, p, k, "station")
	else
		Kit.stand(w, p, 1, "station")
	end
	return p, k
end

-- n players join one after the other (user ids 501, 502, ..): list of players
function Kit.crowd(w, n, firstId)
	local list = {}
	for i = 1, n do
		list[i] = Kit.join(w, (firstId or 500) + i)
	end
	return list
end

function Kit.lotOf(p)
	return p.attributes.Lot
end

-- the first Snapshot sent to a player (table) and the index of that message, or nil
function Kit.firstSnapshot(w, p, after)
	for i = (after or 0) + 1, #w.sent do
		local m = w.sent[i]
		if m.name == "Snapshot" and m.player == p then
			return m.args[1], i
		end
	end
	return nil
end

-- recorded world calls after index `from`: list
function Kit.callsSince(w, from)
	local list = {}
	for i = (from or 0) + 1, #w.calls do
		table.insert(list, w.calls[i])
	end
	return list
end

function Kit.callText(call)
	local parts = {}
	for i = 1, math.min(call.args.n or #call.args, 3) do
		local v = call.args[i]
		parts[i] = type(v) == "table" and dump(v) or tostring(v)
	end
	return string.format("lot %s %s.%s(%s)", tostring(call.lot), call.via, call.method, table.concat(parts, ", "))
end

-- every call after `from` is on lot k (reached through forLot(k), setOwner(k, ..), or, for lot 1
-- only, the module-level functions): count of calls, list of offending call texts
function Kit.offLot(w, from, k)
	local bad, n = {}, 0
	for i = (from or 0) + 1, #w.calls do
		local call = w.calls[i]
		n += 1
		if call.lot ~= k then
			if #bad < 6 then
				table.insert(bad, Kit.callText(call))
			end
		end
	end
	return n, bad
end

-- what lot k shows according to the recorded calls (the contract's meaning of setOwner: a user id
-- clears the lot to the empty level-1 state, nil makes it a vacant stand-in)
function Kit.lotState(w, k)
	local state = { owner = nil, vacant = true, exhibits = {}, variants = {}, discs = {}, afterVacant = 0 }
	for _, call in ipairs(w.calls) do
		if call.lot == k then
			local a = call.args
			if call.method == "setOwner" then
				if a[1] == nil then
					state = { owner = 0, vacant = true, exhibits = {}, variants = {}, discs = {}, afterVacant = 0 }
				else
					state = { owner = a[1], name = a[2], vacant = false, exhibits = {}, variants = {}, discs = {}, rig = 1, slam = 1, bait = 0, afterVacant = 0 }
				end
			else
				if state.vacant then
					state.afterVacant += 1
					state.afterVacantCall = state.afterVacantCall or Kit.callText(call)
				end
				if call.method == "setExhibit" then
					state.exhibits[a[1]] = a[2]
					state.variants[a[1]] = a[3]
				elseif call.method == "setDisc" then
					state.discs[a[1]] = a[2] == true
				elseif call.method == "setRigTier" then
					state.rig = a[1]
				elseif call.method == "setSlamLevel" then
					state.slam = a[1]
				elseif call.method == "setBait" then
					state.bait = a[1]
				elseif call.method == "setMedallion" then
					state.medallion = a[1] == true
				elseif call.method == "setDial" then
					state.dial = a[1]
				elseif call.method == "setSign" then
					state.sign = a[1]
				elseif call.method == "setStallOwner" then
					state.stallOwner = a[1]
				elseif call.method == "setPlotName" then
					state.plotName = a[1]
				end
			end
		end
	end
	return state
end

-- THE world invariant: every owned lot shows exactly its owner's things (per the recorded calls
-- against the owner's own Snapshot), a lot nobody owns shows nobody's.
function Kit.checkWorld(w, T, label)
	local owners = {}
	for _, p in ipairs(w.people) do
		local k = p.attributes.Lot
		if k ~= nil then
			if owners[k] ~= nil then
				T.fail(label .. ": lot " .. tostring(k) .. " has two players", "P" .. owners[k].UserId .. " and P" .. p.UserId)
			end
			owners[k] = p
		end
	end
	for k = 1, #Kit.OFFSETS do
		local state = Kit.lotState(w, k)
		local p = owners[k]
		local tag = label .. ": lot " .. k
		if p then
			local snap = w.snap(p)
			T.eq(state.owner, p.UserId, tag .. " setOwner names its player")
			local wrong = {}
			for i = 1, math.max(#snap.slots, 12) do
				local slot = snap.slots[i]
				local want = slot and slot.speciesId or nil
				if state.exhibits[i] ~= want then
					table.insert(wrong, "slot " .. i .. " shows " .. tostring(state.exhibits[i]) .. ", the tank holds " .. tostring(want))
				elseif slot and type(state.variants[i]) == "table" and state.variants[i].tierName ~= nil and state.variants[i].tierName ~= slot.tierName then
					table.insert(wrong, "slot " .. i .. " shows rarity " .. tostring(state.variants[i].tierName) .. ", the copy is " .. tostring(slot.tierName))
				end
				if (state.discs[i] == true) ~= (slot ~= nil and slot ~= false) then
					table.insert(wrong, "disc " .. i .. " lit = " .. tostring(state.discs[i]) .. ", slot occupied = " .. tostring(slot ~= nil and slot ~= false))
				end
			end
			T.ok(#wrong == 0, tag .. " shows the tank of P" .. p.UserId, table.concat(wrong, "; "))
			T.eq(state.rig, snap.station and snap.station.level, tag .. " pull-up rig tier = the owner's purchased bar")
			T.eq(state.slam, snap.slam and snap.slam.tier, tag .. " slam bar tier = the owner's")
			local baitIndex = 0
			for i, row in ipairs(snap.baitShop and snap.baitShop.items or {}) do
				if row.equipped == true then
					baitIndex = row.index or i
				end
			end
			T.eq(state.bait, baitIndex, tag .. " stall shelf = the catalogue index of the owner's equipped bait")
			if state.dial ~= nil or snap.strength ~= 0 then
				T.eq(state.dial, snap.strength, tag .. " dial = the owner's Strength")
			end
			if state.medallion ~= nil or snap.firstDockDone == true then
				T.eq(state.medallion, snap.firstDockDone == true, tag .. " medallion = the owner's first dock")
			end
		else
			T.ok(state.owner == nil or state.owner == 0, tag .. " is vacant (the last setOwner had no user id)", "setOwner(" .. tostring(state.owner) .. ") is still in force")
			T.ok(state.afterVacant == 0, tag .. " has no owner: the server draws nothing on it (the stand-in neighbour of setOwner(k, nil) / build() stays)", tostring(state.afterVacant) .. " calls, first: " .. tostring(state.afterVacantCall))
		end
	end
end

-- the raw saved state of every player but `actor` (the live profile and the session's lift state).
-- loose = true leaves the wallet out of the text (the gym's heartbeat settles everybody's income)
-- and returns it apart: wallets[p] = thousandths of a dollar.
function Kit.others(w, actor, loose)
	local map, wallets, settled = {}, {}, {}
	for _, p in ipairs(w.people) do
		if p ~= actor then
			local session = w.LiftService.getSession(p)
			local profile = w.LiftService.getProfile(p)
			local shown = profile
			if loose and type(profile) == "table" then
				shown = table.clone(profile)
				shown.coins, shown.milli, shown.lastAccrue = nil, nil, nil
				wallets[p] = (tonumber(profile.coins) or 0) * 1000 + (tonumber(profile.milli) or 0)
				settled[p] = tonumber(profile.lastAccrue) or 0
			end
			map[p] = dump({
				profile = shown,
				state = session and session.state,
				pending = session and session.pending,
				forced = session and session.forcedSpecies,
				lot = p.attributes.Lot,
			})
		end
	end
	return map, wallets, settled
end

-- actor does fn(): nobody else's profile, pending catch or lot changes, nobody else gets a
-- message, and every world call lands on the actor's lot. Returns what fn returned.
-- loose = true: fn lets the server's heartbeat run (training). The heartbeat settles the income of
-- everybody and may send everybody its gym state: then the others' wallets may only grow by their
-- own income of that time, and GymAction messages to them are not counted.
function Kit.act(w, T, actor, label, fn, allowNoCalls, loose)
	local rates = {}
	if loose then
		for _, p in ipairs(w.people) do
			if p ~= actor then
				rates[p] = tonumber(w.snap(p).rate) or 0
			end
		end
	end
	local before, walletsBefore, settledBefore = Kit.others(w, actor, loose)
	local sent, calls = #w.sent, #w.calls
	local results = table.pack(fn())
	local k = actor.attributes.Lot
	local after, walletsAfter, settledAfter = Kit.others(w, actor, loose)
	for p, text in pairs(before) do
		local now = after[p]
		if now ~= nil then
			T.ok(now == text, label .. ": P" .. p.UserId .. " (lot " .. tostring(p.attributes.Lot) .. ") is untouched", Kit.diff(text, now))
			if loose then
				-- (a Snapshot shows the income without settling it: the heartbeat's settlement pays the
				-- time since the profile's own last settlement, at its own rate)
				local gained = walletsAfter[p] - walletsBefore[p]
				local seconds = settledAfter[p] - settledBefore[p]
				local want = rates[p] * seconds * 1000
				T.ok(math.abs(gained - want) <= math.max(2, want * 1e-6), label .. ": the wallet of P" .. p.UserId .. " only grows by its own income", string.format("%+.3f dollars for %.2f s at $%s/s (expected %+.3f)", gained / 1000, seconds, tostring(rates[p]), want / 1000))
			end
		end
	end
	local stray = {}
	for i = sent + 1, #w.sent do
		local m = w.sent[i]
		if m.player ~= actor and m.player ~= nil and not (loose and m.name == "GymAction") then
			table.insert(stray, m.name .. (m.name == "Notice" and (":" .. tostring(m.args[1])) or "") .. " to P" .. tostring(m.player.UserId))
		end
	end
	T.ok(#stray == 0, label .. ": no message goes to another player", table.concat(stray, ", ", 1, math.min(#stray, 6)))
	local n, bad = Kit.offLot(w, calls, k)
	T.ok(#bad == 0, label .. ": every world call is on the actor's lot " .. tostring(k) .. " (" .. n .. " calls)", table.concat(bad, "; "))
	if allowNoCalls == false then
		T.ok(n > 0, label .. ": the actor's lot " .. tostring(k) .. " is redrawn (at least one world call)", "no PierBuilder call at all")
	end
	return table.unpack(results, 1, results.n)
end

-- one whole lift of player p at its current position. options: { auto, boosted, hold, species
-- (index 1..6 in the zone: the world's draw queue), rarity (1..6) }. Returns the Result or nil, reason.
function Kit.lift(w, p, options)
	options = options or {}
	p.seq += 1
	if options.species then
		w.species = { options.species }
	end
	if options.rarity then
		w.rarities = { options.rarity }
	end
	local hold = options.hold or 0.5
	local sent = #w.sent
	if options.auto then
		w.fire("Begin", p, p.seq, { auto = true })
	elseif options.boosted then
		w.fire("Begin", p, p.seq, { boosted = true })
	else
		w.fire("Begin", p, p.seq)
	end
	w.wait(hold)
	w.fire("Release", p, p.seq, hold * 1000 + 50, false)
	w.species, w.rarities = nil, nil
	for i = #w.sent, sent + 1, -1 do
		local m = w.sent[i]
		if m.player == p and m.name == "Result" and type(m.args[1]) == "table" and m.args[1].seq == p.seq then
			return m.args[1]
		end
	end
	local reason = nil
	for i = sent + 1, #w.sent do
		local m = w.sent[i]
		if m.player == p and m.name == "Notice" and m.args[1] == "Denied" then
			reason = type(m.args[2]) == "table" and m.args[2].reason or "?"
			break
		end
	end
	return nil, reason or "no Result and no Denied notice"
end

-- answer the player's pending catch (after the reveal time)
function Kit.decide(w, p, result, choice, slot)
	w.wait(30)
	w.fire("Decision", p, result.catchId, choice, slot)
end

-- the scripted first catch, docked in slot 1 (the tutorial ends: the gym opens)
function Kit.first(w, p)
	local r, why = Kit.lift(w, p)
	if r == nil then
		error("the first lift of P" .. p.UserId .. " on lot " .. tostring(p.attributes.Lot) .. " gave no Result: " .. tostring(why), 0)
	end
	Kit.decide(w, p, r, "Dock", 1)
	return r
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

function Kit.market(w, p, op, id, price)
	w.time = w.time + 0.3
	return w.invoke("Market", p, op, id, price)
end

-- a fresh module of the candidate with its dependencies beside it
function Kit.modules(ctx)
	local folder = ctx.H.sandbox(ctx.server, ctx.shared)
	if not folder:FindFirstChild("Lots") then
		local source = ctx.shared:FindFirstChild("Lots") or game:GetService("ReplicatedStorage").Ocean:FindFirstChild("Lots")
		if source then
			source:Clone().Parent = folder
		end
	end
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

return Kit
