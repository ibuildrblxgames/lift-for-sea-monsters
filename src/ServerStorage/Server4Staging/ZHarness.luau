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
--
-- Phase 17 (permanent bait, independent fish rarity). What a case can use:
--   * THE BAIT SHOP is the RemoteFunction `Market`: w.market(player, op, id, displayedPrice) ->
--     state | quote | nil, reason   (= w.invoke("Market", player, ...): what a client's InvokeServer
--     returns; ops "read" | "buy", id, price | "equip", id | "setFeast", bool | "details", id).
--     (w.market is also still the MarketplaceService stand-in table: w.market.PromptGamePassPurchaseFinished ..)
--   * THE DRAWS OF A CATCH. An attempt is resolved with the stand-in generator below (the server's
--     seed source hands out the highest seed). Its draws, in the order CatchMath.resolve makes them:
--       species  1..6        the queue w.species = { index, .. }, else w.S (1..6); when neither is
--                            set: the SAME index as the rarity drawn next (cases written before
--                            phase 17, where a zone's creature index was its rarity, keep their fish)
--       rarity   1..total    the queue w.rarities = { tier index 1..6, .. } (the first ticket of that
--                            rarity), else w.R, else the queue w.rarityTickets = { exact ticket, .. },
--                            else from w.U as before: the ticket ceil(U x total), i.e. the first
--                            rarity whose cumulative share reaches U (0.5 = Common)
--       size, mutation       the queue w.variants = { sizeU, mutationU, .. }, else w.V (0.5 =
--                            Standard / Natural): the ticket floor(U x 10000) + 1
--       earnings roll        the queue w.yieldTickets = { ticket, .. }, else w.Y (default 1 = 100 %)
--     w.seeds collects every seed an attempt was resolved with; w.draws counts the draws.
--     Every attempt gets its own seed from the world's seed source (the first one is the highest
--     seed, 2147483646, the next ones count down). Resolving the SAME seed again (a durable save
--     runs its transform more than once; a save is retried) REPLAYS the draws of the first time,
--     as Random.new(seed) would: the queues above are consumed once per attempt.
--   * A folder of an OLDER server (a backup from before phase 17) can still be sandboxed: the
--     modules that phase added (MarketRoute, DepthPools) are optional.
--
-- Phase 20 (Expansion 01): MonsterCatalog is a shared module of the sandbox (optional for older
-- folders); the expansion switch is the attribute ExpansionEnabled on the sandbox folder:
-- H.world(folder, { expansion = true | false }) or shared.__Exp20Switch for every sandbox. With it on a
-- species draw is 1..9 (w.S / w.species take 1..9).
--
-- Phase 18 (four real plots per server). What a case can use:
--   * SEVERAL PLAYERS ON DIFFERENT LOTS. w.join(userId, spot) -> player: the server gives the player
--     a lot while PlayerAdded is handled (player:GetAttribute("Lot"), player.attributes.Lot,
--     player.lot) and the stand-in character is then put at `spot` ("station" | "training" | "far",
--     default "station") OF THE PLAYER'S OWN LOT. w.move(player, spot [, lot]) moves it to a spot of
--     the own lot, or of lot `lot` (to stand on somebody else's plot); w.spot(spot, lot) is that
--     world position; player.root.Position can also be set directly. w.Lots = the sandbox' Lots
--     module (nil for a server folder from before phase 18).
--     A stand-in player has UserId, Name ("P<id>"), DisplayName ("Player <id>"), SetAttribute /
--     GetAttribute, RespawnLocation (a plain field the server sets) and Kick(message): player.kicked
--     = the message, and w.join then lets the player leave (as Roblox does).
--   * THE PIER BUILDER STAND-IN (options.pier = true) follows the phase 18 contract: every call is
--     recorded in w.pierCalls as { method = , lot = k, args = table.pack(...) }:
--       PierBuilder.forLot(k).<setter>(...)   -> { method = "<setter>", lot = k, args = { ... } }
--       PierBuilder.<setter>(...)             -> the same with lot = 1 (the module level means lot 1)
--       PierBuilder.setOwner(k, userId | nil, displayName) -> { method = "setOwner", lot = k, args = { userId, displayName } }
--     w.pierOwners[k] = the userId last given to setOwner for lot k (nil = vacant).
--     w.lotCalls(k [, method] [, from]) -> the recorded calls of lot k (of one method; after index `from`).
--     options.pier = "old": the recorder from before phase 18 (no forLot, no setOwner: every call is
--     the module-level one), for the server's guarded fallback.
--   * PIER MODELS: with options.pier the world has stand-in pier models w.piers[1..4] (each with a
--     child `Spawn` that IsA("SpawnLocation")); the server finds them instead of
--     Workspace.Ocean.Piers (LiftService.start option `pierOf`). w.rebuildPier(k) swaps lot k's model
--     for a new one and runs the server's pier watch once (as after PierBuilder.build() ran again).
--   * options.studioLot = k: the attribute StudioLot on the sandbox' Ocean folder (Studio play-test
--     of another lot).
--   * Every recorded message w.sent[i] = { name, player, args } also notes what was already in place
--     when it was sent: lotAtSend (the player's attribute Lot), respawnAtSend (player.RespawnLocation)
--     and ownerAtSend (w.pierOwners[that lot]).

-- Phase 22 (records, featured animal, activity attributes): CreatureSizing is a shared module of the
-- sandbox (optional; the live one is used when the shared folder has none). The world's stand-in
-- pier models have attributes (pier.attributes: RecordKey ..) and Exhibits.Exhibit1..14 with
-- attributes (`Featured`). The server's activity clock is 50000 + w.time (ActAt, SlamAt, CatchAt) and
-- a record's `at` is 1765000000 + floor(w.time). Player attributes: player.attributes.Act ...

local HttpService = game:GetService("HttpService")

local H = {}

local SERVER = { "Profile", "Store", "LuckyProducts", "LuckyShopServer", "GymSession", "GymServer", "BaitCatalog", "RoyalFeast", "BaitService", "MarketRoute", "LiftService", "Tests" }
local SHARED = { "Config", "CatchMath", "Remotes", "LuckyOdds", "Catalog", "Cash", "BigCash", "Income", "Strength", "DepthPools", "Lots", "MonsterCatalog", "CreatureSizing" }
local OPTIONAL = { MarketRoute = true, DepthPools = true, Lots = true, MonsterCatalog = true, CreatureSizing = true } -- added in phase 17 / 18 / 20 / 22: an older server folder has none

-- the PierBuilder stand-ins (see the header): the phase 18 contract (forLot / setOwner, every call
-- recorded with its lot) and the recorder from before phase 18
local PIER_STUB = table.concat({
	"local P = { calls = {}, owners = {} }",
	"local apis = {}",
	"function P.forLot(k)",
	"\tif not apis[k] then",
	"\t\tapis[k] = setmetatable({}, { __index = function(_, method)",
	"\t\t\treturn function(...)",
	"\t\t\t\ttable.insert(P.calls, { method = method, lot = k, args = table.pack(...) })",
	"\t\t\tend",
	"\t\tend })",
	"\tend",
	"\treturn apis[k]",
	"end",
	"function P.setOwner(k, userId, displayName)",
	"\tP.owners[k] = userId",
	"\ttable.insert(P.calls, { method = \"setOwner\", lot = k, args = table.pack(userId, displayName) })",
	"end",
	"return setmetatable(P, { __index = function(_, method)",
	"\treturn function(...)",
	"\t\ttable.insert(P.calls, { method = method, lot = 1, args = table.pack(...) })",
	"\tend",
	"end })",
	"",
}, "\n")
local PIER_STUB_OLD = "local P = { calls = {}, owners = {} }\nreturn setmetatable(P, { __index = function(_, method)\n\treturn function(...)\n\t\ttable.insert(P.calls, { method = method, args = table.pack(...) })\n\tend\nend })\n"

-- The stand-in generator of ONE attempt (phase 17; see the header): what LiftService, BaitService
-- and LuckyShopServer get instead of Random.new. `w` = the table holding the knobs (a world, or
-- any table a test owns: S / species, R / rarities / rarityTickets / U, V / variants, Y /
-- yieldTickets). CatchMath.resolve hands the pool it rolls in as the second argument.
function H.random(w)
	return function(seed, chances, attempt)
		-- (the tutorial gift draws ONE ticket: its earnings roll)
		local onlyYield = type(attempt) == "table" and attempt.kind == "Tutorial"
		w.seeds = w.seeds or {}
		table.insert(w.seeds, seed)
		-- the same seed again = the same attempt resolved again: the same draws (like Random.new(seed))
		w.tapes = w.tapes or {}
		local tape = seed ~= nil and w.tapes[seed] or nil
		if tape then
			local at = 0
			local replay = {}
			function replay:NextInteger(low, high)
				at += 1
				local value = tape[at]
				if value == nil then
					value = low
				end
				return math.clamp(value, low, high)
			end
			function replay:NextNumber()
				return tonumber(w.U) or 0.5
			end
			return replay
		end
		tape = {}
		if seed ~= nil and w.replay ~= false then
			w.tapes[seed] = tape
		end
		local function take(queue)
			if type(w[queue]) == "table" and #w[queue] > 0 then
				return table.remove(w[queue], 1)
			end
			return nil
		end
		-- the rarity this attempt will draw, decided up front so that the species can follow it
		local rarityTicket, rarityIndex = nil, nil
		if type(chances) == "table" and type(chances.rarity) == "table" then
			local rows, total = chances.rarity.outcomes, chances.rarity.total
			local wanted = take("rarities") or w.R
			if wanted ~= nil then
				local before = 0
				for i = 1, wanted - 1 do
					before += rows[i].weight
				end
				rarityTicket, rarityIndex = before + 1, wanted
			else
				local exact = take("rarityTickets")
				if exact == nil then
					local U = tonumber(w.U) or 0.5
					exact = math.clamp(math.ceil(U * total), 1, total)
				end
				rarityTicket = exact
				local run = 0
				for i, row in ipairs(rows) do
					run += row.weight
					if exact <= run then
						rarityIndex = i
						break
					end
				end
			end
		end
		local small = 0
		local generator = {}
		local function draw(low, high)
			w.draws = (w.draws or 0) + 1
			if type(chances) == "table" and low == 1 and high == chances.total and small == 0 and not generator.speciesDrawn then
				generator.speciesDrawn = true
				return take("species") or w.S or rarityIndex or 1
			end
			if type(chances) == "table" and low == 1 and high == chances.rarity.total and not generator.rarityDrawn then
				generator.rarityDrawn = true
				return rarityTicket
			end
			-- the kit's three specimen tickets 1..10000: size, mutation, earnings roll
			small += 1
			if small <= 2 and not onlyYield then
				local U = take("variants") or w.V or 0.5
				return math.clamp(math.floor(U * high) + 1, low, high)
			end
			return take("yieldTickets") or w.Y or 1
		end
		function generator:NextInteger(low, high)
			local value = draw(low, high)
			table.insert(tape, value)
			return value
		end
		function generator:NextNumber()
			return tonumber(w.U) or 0.5
		end
		return generator
	end
end

-- a folder outside the DataModel with fresh clones of the modules, shared paths rewritten
function H.sandbox(serverFolder, sharedFolder)
	local folder = Instance.new("Folder")
	folder.Name = "Sandbox"
	local function add(name, from, fallback)
		local source = from:FindFirstChild(name) or (fallback and fallback:FindFirstChild(name))
		if not source and OPTIONAL[name] then
			return -- an older server folder (a backup from before phase 17)
		end
		assert(source, "missing module " .. name)
		local clone = source:Clone()
		local text = clone.Source
		text = text:gsub('game:GetService%("ReplicatedStorage"%):WaitForChild%("Ocean"%)', "script.Parent")
		text = text:gsub('ReplicatedStorage:WaitForChild%("Ocean"%)', "script.Parent")
		text = text:gsub('assert%(game:GetService%("RunService"%):IsServer%(%), "LuckyShop requires the server"%)', "")
		if name == "Tests" then
			-- the suite's FAIL lines are also collected in shared.__OceanFails (H.suiteReport reads them)
			text = "local __warn = warn; local warn = function(...) local t = table.pack(...) for i = 1, t.n do t[i] = tostring(t[i]) end if type(shared.__OceanFails) == 'table' then table.insert(shared.__OceanFails, table.concat(t, ' ')) end __warn(...) end; " .. text
		end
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
	-- (phase 20) the expansion switch of this sandbox: the attribute ExpansionEnabled on the sandbox
	-- folder (= the Ocean folder of the cloned modules). shared.__Exp20Switch (true / false) sets it for
	-- every sandbox made while it is set (whole suites in one switch state); H.world's options.expansion
	-- sets it for one world. Unset = Config.expansion.enabled (false).
	if type(shared.__Exp20Switch) == "boolean" then
		folder:SetAttribute("ExpansionEnabled", shared.__Exp20Switch)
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
-- pier (true = a recording stand-in for PierBuilder: every call lands in w.pierCalls, with its lot;
-- "old" = the recorder from before phase 18), studioLot (the StudioLot attribute),
-- feast (a RoyalFeast-shaped table, e.g. with pass id 0 = not on sale: the game's own is configured
-- since phase 18) }
function H.world(folder, options)
	options = options or {}
	if type(options.expansion) == "boolean" then
		folder:SetAttribute("ExpansionEnabled", options.expansion) -- (phase 20) the expansion switch of this world
	end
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
	w.Income = w.Cash.Income
	w.Pools = w.Cash.Pools -- the kit's DepthPools
	w.Lots = folder:FindFirstChild("Lots") and require(folder.Lots) or nil -- (phase 18) nil: a server folder from before
	w.sandboxFolder = folder -- (phase 20) the sandbox' Ocean folder (its attribute ExpansionEnabled is the switch)
	if options.studioLot ~= nil then
		folder:SetAttribute("StudioLot", options.studioLot) -- the sandbox folder is the server's Ocean folder
	end
	local names = require(folder.Remotes).names
	local isStudio = options.isStudio ~= false

	local events = {}
	local function makeEvent(name)
		local event = { Name = name, OnServerEvent = signal() }
		function event:FireClient(player, ...)
			local message = { name = name, player = player, args = table.pack(...) }
			if type(player) == "table" then
				-- (phase 18) what was already in place when this was sent
				message.lotAtSend = type(player.attributes) == "table" and player.attributes.Lot or nil
				message.respawnAtSend = player.RespawnLocation
				message.ownerAtSend = w.pierOwners and message.lotAtSend and w.pierOwners[message.lotAtSend] or nil
			end
			table.insert(w.sent, message)
		end
		events[name] = event
	end
	local remotes = { names = names, studioNames = { "Preview" }, functionNames = { "Market" } }
	function remotes.setup()
		for _, name in ipairs(names) do
			makeEvent(name)
		end
		-- (phase 17) the RemoteFunction `Market`: LiftService assigns OnServerInvoke; w.invoke calls it
		for _, name in ipairs(remotes.functionNames) do
			events[name] = { Name = name, OnServerInvoke = nil }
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
		stub.Source = options.pier == "old" and PIER_STUB_OLD or PIER_STUB
		stub.Parent = folder
	end
	if options.pier then
		local builder = require(folder.PierBuilder)
		w.pierCalls = builder.calls
		w.pierOwners = rawget(builder, "owners") or {}
		-- stand-in pier models (phase 18): what the server finds instead of Workspace.Ocean.Piers
		w.piers = {}
		-- (phase 22) a stand-in with attributes (Get / SetAttribute) and children found by name
		local function fakeInstance(name, children)
			local inst = { Name = name, attributes = {}, children = children or {} }
			function inst:GetAttribute(key)
				return self.attributes[key]
			end
			function inst:SetAttribute(key, value)
				self.attributes[key] = value
			end
			function inst:FindFirstChild(child)
				return self.children[child]
			end
			return inst
		end
		local function fakePier(k)
			local spawn = { Name = "Spawn", lot = k }
			function spawn:IsA(class)
				return class == "SpawnLocation" or class == "BasePart"
			end
			-- (phase 22) Exhibits.Exhibit1 .. Exhibit14: what the server marks `Featured`
			local exhibits = {}
			for i = 1, 14 do
				exhibits["Exhibit" .. i] = fakeInstance("Exhibit" .. i)
			end
			local pier = fakeInstance("Pier" .. k, { Spawn = spawn, Exhibits = fakeInstance("Exhibits", exhibits) })
			pier.lot = k
			pier.Spawn = spawn
			return pier
		end
		for k = 1, (w.Lots and w.Lots.count or 1) do
			w.piers[k] = fakePier(k)
		end
		function w.rebuildPier(k)
			w.piers[k] = fakePier(k)
			w.LiftService.watchPiers()
			return w.piers[k]
		end
		-- the recorded calls of lot k (of one method; after index `from`)
		function w.lotCalls(k, method, from)
			local out = {}
			for i = (from or 0) + 1, #w.pierCalls do
				local call = w.pierCalls[i]
				if (call.lot or 1) == k and (method == nil or call.method == method) then
					table.insert(out, call)
				end
			end
			return out
		end
	end

	w.LiftService.start({
		players = players,
		marketplace = market,
		policy = policy,
		remotes = remotes,
		clock = function()
			return w.time
		end,
		-- (phase 22) the activity attributes' server time and a record's `at` follow the world's clock
		serverTime = function()
			return 50000 + w.time
		end,
		wallClock = function()
			return 1765000000 + math.floor(w.time)
		end,
		rng = {
			NextNumber = function()
				return w.U
			end,
			NextInteger = function(_, low, high)
				if low == 1 and high == 2147483646 then
					-- the private seed of an attempt: every attempt its own (the first: the highest)
					w.seedNo = (w.seedNo or 0) + 1
					return high - (w.seedNo - 1)
				end
				return high
			end,
		},
		-- (phase 17) the generator ONE attempt is resolved with: species, rarity, size, mutation and
		-- the earnings roll, driven by w.S / w.species, w.R / w.rarities / w.rarityTickets / w.U,
		-- w.V / w.variants and w.Y / w.yieldTickets (see the header)
		random = H.random(w),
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
		pierOf = w.piers and function(k)
			return w.piers[k]
		end or nil,
	})

	-- a stand-in player standing at `spot` ("station" | "training" | "far") of the player's own lot
	local L = w.Config.layout
	local spots = {
		station = L.feetMarker + Vector3.new(0, 3, 0),
		training = L.training + Vector3.new(0, 3, 0),
		far = Vector3.new(500, 3, 500),
	}
	-- the world position of a spot on lot k (phase 18; lot 1, and "far", are where they always were)
	function w.spot(spot, k)
		local position = spots[spot or "station"]
		if spot ~= "far" and w.Lots and k then
			position = w.Lots.point(k, position)
		end
		return position
	end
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
		local player = { UserId = userId, Name = "P" .. userId, DisplayName = "Player " .. userId, Parent = players, Character = character, CharacterAdded = signal(), attributes = {} }
		function player:SetAttribute(key, value)
			self.attributes[key] = value
		end
		function player:GetAttribute(key)
			return self.attributes[key]
		end
		function player:Kick(message)
			self.kicked = message or true
		end
		player.root = root
		player.humanoid = humanoid
		table.insert(players.list, player)
		players.PlayerAdded:Fire(player)
		-- (phase 18) the server gave the player a lot while PlayerAdded was handled: stand on THAT lot
		player.lot = player.attributes.Lot
		root.Position = w.spot(spot, player.lot)
		if player.kicked then
			w.leave(player) -- a kicked player is gone
		end
		return player
	end
	function w.move(player, spot, lot)
		player.root.Position = w.spot(spot, lot or player.attributes.Lot)
	end
	function w.leave(player)
		players.PlayerRemoving:Fire(player)
		local i = table.find(players.list, player)
		if i then
			table.remove(players.list, i)
		end
		player.Parent = nil
	end

	-- (phase 17) the client invokes a RemoteFunction (0.05 s of server time later): what
	-- InvokeServer returns. w.market(player, op, id, displayedPrice) is the bait shop.
	function w.invoke(name, player, ...)
		w.time = w.time + 0.05
		local remote = assert(events[name], "no remote " .. name)
		assert(type(remote.OnServerInvoke) == "function", "remote " .. name .. " is not bound")
		return remote.OnServerInvoke(player, ...)
	end
	-- w.market stays the MarketplaceService stand-in (a table) AND can be called as the bait shop
	setmetatable(market, { __call = function(_, player, op, id, displayedPrice)
		return w.invoke("Market", player, op, id, displayedPrice)
	end })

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
	shared.__OceanFails = {}
	local passed, failed = H.suite(serverFolder, sharedFolder)
	local fails = {}
	for _, message in ipairs(shared.__OceanFails) do
		if string.find(message, "FAIL", 1, true) then
			table.insert(fails, string.sub(message, 1, 500))
		end
	end
	shared.__OceanFails = nil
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
