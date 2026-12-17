--!nonstrict
-- SERVER5 working tool (Edit mode only, NOT part of the game, never required by it).
-- Runs the server modules of a source folder in a sandbox: every module is CLONED into a folder
-- that is not in the DataModel (so `require` is never cached and nothing is created in the place),
-- the shared-module paths of the clones are pointed at the sandbox, and LiftService is started
-- with stand-ins for Players, MarketplaceService, PolicyService, the remotes, the clock and the
-- data store. Nothing here touches real players, purchases or the real data store.
--
-- local H = require(game.ServerStorage.Server4Staging.ZHarness:Clone())
-- H.sandbox(serverFolder, sharedFolder) -> folder      H.world(folder, options) -> world
-- H.suite(serverFolder, sharedFolder) -> passed, failed   (the game's own Tests module)
-- H.run(cases, serverFolder, sharedFolder, only) -> passed, failed, lines   (integration cases)

local HttpService = game:GetService("HttpService")

local H = {}

local SERVER = { "Profile", "Store", "LuckyProducts", "LuckyShopServer", "GymSession", "GymServer", "BaitCatalog", "RoyalFeast", "BaitService", "LiftService", "Tests" }
local SHARED = { "Config", "CatchMath", "Remotes", "LuckyOdds", "Catalog", "Cash", "BigCash", "Income", "Strength" }

-- a folder outside the DataModel with fresh clones of the modules, shared paths rewritten
function H.sandbox(serverFolder, sharedFolder)
	local folder = Instance.new("Folder")
	folder.Name = "Sandbox"
	local function add(name, from, fallback)
		local source = from:FindFirstChild(name) or (fallback and fallback:FindFirstChild(name))
		assert(source, "missing module " .. name)
		local clone = source:Clone()
		local text = clone.Source
		text = text:gsub('game:GetService%("ReplicatedStorage"%):WaitForChild%("Ocean"%)', "script.Parent")
		text = text:gsub('ReplicatedStorage:WaitForChild%("Ocean"%)', "script.Parent")
		text = text:gsub('assert%(game:GetService%("RunService"%):IsServer%(%), "LuckyShop requires the server"%)', "")
		if name == "GymServer" then
			-- the kit's GymServer reads Players, RunService.Heartbeat, os.clock and warn itself: in the
			-- sandbox they are the stand-ins of ZGymEnv (same line, so line numbers stay the kit's)
			text = "local __env = require(script.Parent.ZGymEnv); local game, os, warn = __env.game, __env.os, __env.warn; " .. text
		end
		clone.Source = text
		clone.Parent = folder
	end
	-- what the sandboxed GymServer sees instead of the real services (H.world fills it in)
	local env = Instance.new("ModuleScript")
	env.Name = "ZGymEnv"
	env.Source = table.concat({
		"local real = game",
		"local E = { services = {}, warnings = {}, clock = os.clock }",
		"E.game = { GetService = function(_, name) return E.services[name] or real:GetService(name) end }",
		"E.os = { clock = function() return E.clock() end, time = os.time }",
		"E.warn = function(...) local parts = table.pack(...) for i = 1, parts.n do parts[i] = tostring(parts[i]) end table.insert(E.warnings, table.concat(parts, ' ')) end",
		"return E",
	}, "\n")
	env.Parent = folder
	for _, name in ipairs(SERVER) do
		add(name, serverFolder)
	end
	for _, name in ipairs(SHARED) do
		add(name, sharedFolder, game:GetService("ReplicatedStorage"):FindFirstChild("Ocean"))
	end
	return folder
end

local function signal()
	local s = { handlers = {} }
	function s:Connect(fn)
		table.insert(self.handlers, fn)
		local connection = {}
		function connection:Disconnect()
			local i = table.find(s.handlers, fn)
			if i then
				table.remove(s.handlers, i)
			end
		end
		return connection
	end
	function s:Fire(...)
		for _, handler in ipairs(table.clone(self.handlers)) do
			task.spawn(handler, ...)
		end
	end
	return s
end

local JSON = {
	encode = function(value)
		return HttpService:JSONEncode(value)
	end,
	decode = function(text)
		return HttpService:JSONDecode(text)
	end,
}

H.JSON = JSON -- the JSON round trip of the real data store (cases build memory backends with it)

-- A started LiftService with stand-ins. options = { isStudio (default true), store = "session" |
-- "memory" (default "session"), backend (reuse a memory backend), forcePreviewRemote, jobId,
-- pier (true = a recording stand-in for PierBuilder: every call lands in w.pierCalls),
-- feast (a RoyalFeast-shaped table, e.g. with a pass id > 0: the game's own has 0) }
function H.world(folder, options)
	options = options or {}
	local w = { sent = {}, prompts = {}, policyMode = "allow", owns = {}, time = 100, U = 0.5, V = 0.5, warnings = {}, price = 7 }

	-- the stand-ins the kit's GymServer captures when it is required (so: before LiftService)
	local players = { list = {}, PlayerAdded = signal(), PlayerRemoving = signal() }
	function players:GetPlayers()
		return table.clone(self.list)
	end
	function players:GetPlayerByUserId(userId)
		for _, player in ipairs(self.list) do
			if player.UserId == userId then
				return player
			end
		end
		return nil
	end
	w.players = players
	local heartbeat = signal()
	local env = require(folder.ZGymEnv)
	env.services.Players = players
	env.services.RunService = { Heartbeat = heartbeat }
	env.clock = function()
		return w.time
	end
	w.gymWarnings = env.warnings -- what GymServer warned about ("Gym request failed ...")

	w.Cash = require(folder.Cash)
	w.folder = folder
	w.Config = require(folder.Config)
	w.CatchMath = require(folder.CatchMath)
	w.LuckyOdds = require(folder.LuckyOdds)
	w.Profile = require(folder.Profile)
	w.Store = require(folder.Store)
	w.Products = require(folder.LuckyProducts)
	w.LiftService = require(folder.LiftService)
	w.BaitService = require(folder.BaitService)
	w.BaitCatalog = require(folder.BaitCatalog)
	local names = require(folder.Remotes).names
	local isStudio = options.isStudio ~= false

	local events = {}
	local function makeEvent(name)
		local event = { Name = name, OnServerEvent = signal() }
		function event:FireClient(player, ...)
			table.insert(w.sent, { name = name, player = player, args = table.pack(...) })
		end
		events[name] = event
	end
	local remotes = { names = names, studioNames = { "Preview" } }
	function remotes.setup()
		for _, name in ipairs(names) do
			makeEvent(name)
		end
		if isStudio or options.forcePreviewRemote then
			makeEvent("Preview")
		end
		makeEvent("GymAction") -- the gym's own event (in the game: directly under ReplicatedStorage)
	end
	function remotes.gym()
		return events.GymAction
	end
	function remotes.get(name)
		return events[name]
	end
	function remotes.find(name)
		return events[name]
	end
	w.events = events

	local market = { PromptGamePassPurchaseFinished = signal() }
	function market:GetProductInfoAsync(_id, _infoType)
		if w.price == nil then
			error("marketplace down", 0)
		end
		return { PriceInRobux = w.price }
	end
	function market:UserOwnsGamePassAsync(_userId, passId)
		return w.owns[passId] == true
	end
	function market:PromptProductPurchase(player, id)
		table.insert(w.prompts, { kind = "product", player = player, id = id })
	end
	function market:PromptGamePassPurchase(player, id)
		table.insert(w.prompts, { kind = "pass", player = player, id = id })
	end
	w.market = market

	local policy = {}
	function policy:GetPolicyInfoForPlayerAsync(_player)
		if w.policyMode == "error" then
			error("policy down", 0)
		end
		if w.policyMode == "empty" then
			return {}
		end
		return { ArePaidRandomItemsRestricted = w.policyMode == "block" }
	end

	local backend = options.backend
	if backend == nil then
		if options.store == "memory" then
			backend = w.Store.memoryBackend(JSON)
		else
			backend = false -- the session-only fallback
		end
	end
	w.backend = backend or nil

	-- a PierBuilder stand-in that only records what LiftService asks of it
	if options.pier and not folder:FindFirstChild("PierBuilder") then
		local stub = Instance.new("ModuleScript")
		stub.Name = "PierBuilder"
		stub.Source = "local P = { calls = {} }\nreturn setmetatable(P, { __index = function(_, method)\n\treturn function(...)\n\t\ttable.insert(P.calls, { method = method, args = table.pack(...) })\n\tend\nend })\n"
		stub.Parent = folder
	end
	if options.pier then
		w.pierCalls = require(folder.PierBuilder).calls
	end

	w.LiftService.start({
		players = players,
		marketplace = market,
		policy = policy,
		remotes = remotes,
		clock = function()
			return w.time
		end,
		rng = {
			NextNumber = function()
				return w.U
			end,
			NextInteger = function(_, _low, high)
				return high
			end,
		},
		-- sizes and mutations draw from their own stream: w.V (0.5 = Standard / Natural), or the
		-- queue w.variants = { sizeU, mutationU, ... } when a case wants a particular roll
		variantRng = {
			NextNumber = function()
				if type(w.variants) == "table" and #w.variants > 0 then
					return table.remove(w.variants, 1)
				end
				return w.V
			end,
		},
		-- (phase 12) the earnings roll of a catch draws ONE ticket 1..10000 from its own stream: the
		-- queue w.yieldTickets = { ticket, ... } when a case wants particular rolls, else w.Y
		-- (default 1 = the neutral 100 %; 10000 = 400 %)
		yieldRng = {
			NextInteger = function()
				if type(w.yieldTickets) == "table" and #w.yieldTickets > 0 then
					return table.remove(w.yieldTickets, 1)
				end
				return w.Y or 1
			end,
		},
		isStudio = isStudio,
		feast = options.feast,
		store = {
			backend = backend,
			isStudio = isStudio,
			jobId = options.jobId or "job-test",
			wait = function() end,
			loadAttempts = 2,
			warn = function(text)
				table.insert(w.warnings, text)
			end,
		},
		noPier = not options.pier,
		noLoops = true,
	})

	-- a stand-in player standing at `spot` ("station" | "training" | "far")
	local L = w.Config.layout
	local spots = {
		station = L.feetMarker + Vector3.new(0, 3, 0),
		training = L.training + Vector3.new(0, 3, 0),
		far = Vector3.new(500, 3, 500),
	}
	function w.join(userId, spot)
		local root = { Position = spots[spot or "station"] }
		function root:IsA(class)
			return class == "BasePart"
		end
		local humanoid = { Health = 100 }
		local character = {}
		function character:FindFirstChildOfClass(class)
			return class == "Humanoid" and humanoid or nil
		end
		function character:FindFirstChild(name)
			return name == "HumanoidRootPart" and root or nil
		end
		local player = { UserId = userId, Name = "P" .. userId, Parent = players, Character = character, CharacterAdded = signal(), attributes = {} }
		function player:SetAttribute(key, value)
			self.attributes[key] = value
		end
		player.root = root
		player.humanoid = humanoid
		table.insert(players.list, player)
		players.PlayerAdded:Fire(player)
		return player
	end
	function w.move(player, spot)
		player.root.Position = spots[spot]
	end
	function w.leave(player)
		players.PlayerRemoving:Fire(player)
		local i = table.find(players.list, player)
		if i then
			table.remove(players.list, i)
		end
		player.Parent = nil
	end

	-- the client fires a remote (0.05 s of server time later)
	function w.fire(name, player, ...)
		w.time = w.time + 0.05
		local event = assert(events[name], "no remote " .. name)
		event.OnServerEvent:Fire(player, ...)
	end
	function w.wait(seconds)
		w.time = w.time + seconds
	end

	-- the gym. w.gymState(player, after): the last state GymServer sent to the player (after
	-- message index `after`), or nil.
	function w.gymState(player, after)
		for i = #w.sent, (after or 0) + 1, -1 do
			local m = w.sent[i]
			if m.name == "GymAction" and m.player == player then
				return m.args[1]
			end
		end
		return nil
	end
	-- the client sends a gym verb (`dt` seconds of server time later, default 0.05); returns the
	-- state the server answered with, or nil when it did not answer
	function w.gym(player, verb, key, dt)
		w.time = w.time + (dt or 0.05)
		local before = #w.sent
		events.GymAction.OnServerEvent:Fire(player, verb, key)
		return w.gymState(player, before)
	end
	-- the server's clock moves on by `seconds` and its heartbeat runs once (the gym's rep timer)
	function w.tick(seconds)
		w.time = w.time + (seconds or 0)
		heartbeat:Fire()
	end
	-- train for `count` complete reps (Start once; one every 0.6 s of server time, a hair more to be safe from
	-- rounding), then Stop
	function w.reps(player, count)
		w.gym(player, "Start")
		for _ = 1, count do
			w.tick(0.6 + 1 / 64)
		end
		w.gym(player, "Stop")
	end

	-- messages sent to a player: the last one of a remote (and Notice kind), or all of them
	function w.last(name, player, kind)
		for i = #w.sent, 1, -1 do
			local m = w.sent[i]
			if m.name == name and m.player == player and (kind == nil or m.args[1] == kind) then
				return m.args[1], m.args[2], i
			end
		end
		return nil
	end
	function w.count(name, player, kind)
		local n = 0
		for _, m in ipairs(w.sent) do
			if m.name == name and m.player == player and (kind == nil or m.args[1] == kind) then
				n = n + 1
			end
		end
		return n
	end
	function w.clear()
		table.clear(w.sent)
		table.clear(w.prompts)
	end
	function w.snap(player)
		w.fire("Sync", player)
		return (w.last("Snapshot", player))
	end
	function w.notice(player, kind)
		local _, data = w.last("Notice", player, kind)
		return data
	end
	function w.denied(player)
		local data = w.notice(player, "Denied")
		return data and data.reason or nil
	end
	-- one whole ordinary lift: Begin, hold, Release; returns the Result
	function w.lift(player, seq, holdSeconds)
		w.fire("Begin", player, seq)
		w.wait(holdSeconds or 0.5)
		w.fire("Release", player, seq, (holdSeconds or 0.5) * 1000 + 50, false)
		return (w.last("Result", player))
	end
	-- answer the pending catch after the reveal time
	function w.decide(player, choice, slot)
		local result = w.last("Result", player)
		w.wait(30)
		w.fire("Decision", player, result.catchId, choice, slot)
	end
	function w.stop()
		w.LiftService.stop()
	end
	return w
end

-- the game's own Tests module in a fresh sandbox: passed, failed
function H.suite(serverFolder, sharedFolder)
	local folder = H.sandbox(serverFolder, sharedFolder)
	local run = require(folder.Tests)
	local passed, failed = run()
	folder:Destroy()
	return passed, failed
end

-- the suite, and the FAIL lines it printed in this run: passed, failed, { text }
function H.suiteReport(serverFolder, sharedFolder)
	local LogService = game:GetService("LogService")
	local passed, failed = H.suite(serverFolder, sharedFolder)
	local history = LogService:GetLogHistory()
	local fails = {}
	for i = #history, 1, -1 do
		if #fails >= failed then
			break
		end
		local message = history[i].message
		if string.find(message, "FAIL", 1, true) then
			table.insert(fails, 1, string.sub(message, 1, 500))
		end
	end
	return passed, failed, fails
end

-- tiny case runner for the integration cases: returns passed, failed, lines
function H.run(cases, serverFolder, sharedFolder, only)
	local passed, failed, lines = 0, 0, {}
	local names = {}
	for name in pairs(cases) do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in ipairs(names) do
		if only == nil or string.find(name, only, 1, true) then
			local checks = 0
			local function check(condition, label)
				checks = checks + 1
				if not condition then
					error("check failed: " .. tostring(label), 0)
				end
			end
			local function equal(a, b, label)
				checks = checks + 1
				if a ~= b then
					error(tostring(label) .. ": got " .. tostring(a) .. ", wanted " .. tostring(b), 0)
				end
			end
			local function near(a, b, label, tolerance)
				checks = checks + 1
				if type(a) ~= "number" or math.abs(a - b) > (tolerance or 1e-6) then
					error(tostring(label) .. ": got " .. tostring(a) .. ", wanted " .. tostring(b), 0)
				end
			end
			local ok, err = pcall(cases[name], { H = H, server = serverFolder, shared = sharedFolder, check = check, equal = equal, near = near })
			if ok then
				passed = passed + 1
				table.insert(lines, "PASS " .. name .. " (" .. checks .. " checks)")
			else
				failed = failed + 1
				table.insert(lines, "FAIL " .. name .. " after " .. checks .. " checks -> " .. tostring(err))
			end
			task.wait()
		end
	end
	return passed, failed, lines
end

return H
