--!nonstrict
-- LIFT THE OCEAN! / authoritative lift loop (server).
--
-- One attempt at a time per player:  Idle --Begin--> Charging --Release (commit)--> Pending --Decision--> Idle
-- The client only ever sends intent (seq, how long it held, which button it pressed). Coins, Strength,
-- tier, rate, depth and Perfect are all decided here. The reward is rolled exactly once, at commit.
--
-- Timers (abandoned charge, abandoned decision) capture `session.attemptId`; every state change bumps
-- that id, so a stale timer finds a different id and does nothing.
--
-- Shop: the `Shop` remote and the bait stall's world ProximityPrompt end in `shopAction` (Cosmic
-- ranks in `buyUpgrade`), which let Profile decide. Buying is allowed while Idle or Pending, never
-- while Charging. Bait luck is the old "pearl" factor.
--
-- Phase 3 progression (Catalog data through Config.levels / Config.tuning.zones; see phase 8 below
-- for what changed since):
--   * Strength only comes from completed pull-up reps (see the gym, phase 8).
--   * The slam bar tier follows Strength by itself (Catalog.levelForStrength). When it rises the
--     player gets Notice "LevelUp" and the pier is told through PierBuilder.setSlamLevel(level).
--   * A lift fishes the deepest zone its depth reaches, or an earlier unlocked zone picked with the
--     `Zone` remote ("set", index | nil). Commit rolls among that zone's six creatures.

-- Phase 5 (Lucky Shop, luck system, saving):
--   * Profiles are durable: Store loads them on join (session lock), autosaves, saves on leave and
--     on shutdown. Every remote handler and timer of a player runs through Store.whenIdle, so
--     nothing touches a profile while one of its atomic writes (a receipt, a paid slam) is in flight.
--   * Luck, one formula (LuckyOdds; CatchMath wraps it): normalLuck = bait luck x tide x
--     CatchMath.depthLuck(depth). An ordinary lift rolls at min(1000, normalLuck x 1.5 on a Perfect).
--     A paid 100x Luck Slam (Begin with { boosted = true }) rolls at min(100000, normalLuck x 100),
--     no Perfect, and is committed by LuckyShopServer:CommitSlam: catch + one-charge debit in ONE
--     atomic save, no ordinary roll. Ordinary and auto lifts never touch a charge.
--   * ONE MarketplaceService.ProcessReceipt for the whole game (LiftService.processReceipt, set by
--     Bootstrap): the six paid-random products go to LuckyShopServer:Receipt, cash packs are granted
--     here, everything else stays NotProcessedYet. Nothing is ever granted from a client message or
--     a prompt result.
--   * Game passes (Config.tuning.monetization.passes) are read with UserOwnsGamePassAsync.
--   * Studio only: the `Preview` remote (species / strength / station / gymLevel / coins / cosmic /
--     reset / receipt / pass / eligible / charges). The remote does not exist on a live server and
--     the handler refuses everything there.
--   * Tests: LiftService.start(options) accepts stand-ins for the services (see `start`); the game
--     itself always starts it without options.

-- Phase 7 (big cash, sizes and mutations, Cosmic ranks, bouncing meter):
--   * Cash is exact: balances, prices, rates, grants and payouts are canonical digit strings
--     (ReplicatedStorage.Ocean.Cash / BigCash). Profile settles income in whole milliseconds of this
--     server's clock at the OLD rate before anything changes the rate or spends.
--   * Every catch gets a size and a mutation: two server rolls, independent of luck and of each
--     other, saved on the pending catch and the slot, carried in the Result.
--   * Shop "buyCosmic": one idempotent transaction (Profile.buyCosmic; through Store.atomic when
--     the profile is backed by the data store). An income upgrade only.
--   * The slam meter bounces: heldMs is accepted up to Config.tuning.meter.maxMs, Perfect is
--     CatchMath.isPerfect(heldMs) on the server's own reading, a charge left alone releases itself
--     at maxMs (never a Perfect).
--
-- Phase 8 (the owner's Gym-Fix brief: manual gym, free depth):
--   * REACH IS NEVER SOLD: landing depth = 2 x Strength (Profile.reach), no chain, no cap. The
--     chain shop is gone at the source: no route, no price, no snapshot field, no preview action,
--     no toggle. A stale Shop "buyChain" (and "buyStation" / "buyRig") answers Denied "Gone".
--   * ONLY A CONFIRMED PURCHASE CHANGES THE PULL-UP BAR, and LEVELS HAVE NO END: training and
--     buying the next bar run through the kit's GymServer, bound once to the `GymAction` event
--     with the adapter `gymHost` on the real session-locked profile (see "the gym" below). A rep
--     is completed on the server's clock every 1.5 s while the player holds; the old `Train`
--     remote grants nothing.
--   * PierBuilder.setRigTier(barId) is called when a profile is shown and on a committed
--     purchase only; the slam bar's look follows Strength (setSlamLevel).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local HttpService = game:GetService("HttpService")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local LuckyOdds = require(Ocean:WaitForChild("LuckyOdds"))
local Remotes = require(Ocean:WaitForChild("Remotes"))
local Cash = require(Ocean:WaitForChild("Cash"))
local BigCash = Cash.BigCash
local Profile = require(script.Parent.Profile)
local Store = require(script.Parent.Store)
local LuckyProducts = require(script.Parent.LuckyProducts)
local LuckyShopServer = require(script.Parent.LuckyShopServer)
local GymServer = require(script.Parent.GymServer) -- the owner's Gym-Fix kit (with GymSession beside it)

local T = Config.tuning
local L = Config.layout
local MONEY = T.monetization or {}
local PASSES = MONEY.passes or {} -- [key] = { id, robux, name }
local PACKS = MONEY.packs or {} -- [key] = { id, robux, coins }

local LiftService = {}

local RATE_LIMIT = 30 -- remote events accepted per player per second
local CHARGE_GRACE = 2 -- seconds after a full meter before an abandoned charge releases itself
local HELD_TOLERANCE_MS = 250 -- how far the client's hold time may differ from the server's
local POSITION_SLACK = 1.5 -- studs of replication lag allowed on proximity checks
local VERTICAL_REACH = 10 -- studs above/below a marker that still count as "at" it
local MAX_SEQ = 2 ^ 53
local MAX_ONE_IN = 1e12
local MIN_U = 1e-12
local CHOICES = { Dock = true, Swap = true, Release = true }
local SHOP_ACTIONS = {
	buyBait = true,
	equipBait = true,
	buyRig = true, -- gone (see GONE_ACTIONS): still recognised so a stale client gets its answer
	buyStation = true, -- gone
	buyTrail = true,
	equipTrail = true,
	equipMini = true,
	offer = true,
	prompt = true,
	buyChain = true, -- gone
	buyCosmic = true,
}
local UPGRADE_ACTIONS = { buyCosmic = true } -- the Cosmic ranks: one idempotent transaction each
-- routes that do not exist any more: Denied "Gone", nothing read, nothing spent, nothing changed
-- (chain reach is never sold; a pull-up bar is bought only through the gym's Quote -> Buy(token))
local GONE_ACTIONS = { buyChain = true, buyStation = true, buyRig = true }
local BAIT_ACTIONS = { buyBait = true, equipBait = true }
local PREVIEW_MAX_CHARGES = 9999
local MAX_SLOT_INDEX = 64 -- loose bound for remote arguments; Profile checks the real capacity
local PRICE_REFRESH = 300 -- seconds a fetched Robux price is kept
local BACKGROUND_STEP = 10 -- seconds between autosave / eligibility passes
local ELIGIBLE_REFRESH = 120 -- seconds between policy re-checks of a player
local PROMPT_KEYS = { "shop" } -- (the upgrade post has no prompt: a bar is bought in the gym's own dialog)
local PROMPT_NAMES = { shop = "BaitPrompt", rig = "RigPrompt" }
local PROMPT_REFRESH = 2 -- seconds between checks that the world prompts still exist and read right
local PROMPT_HOLD = 0.4 -- seconds the prompt key is held
local PROMPT_DISTANCE = 10 -- studs (ProximityPrompt.MaxActivationDistance)
local PROMPT_REACH = 8 -- extra studs the server allows on top of that (lag, camera offset)

local isStudio = RunService:IsStudio()
local rng = Random.new()
local variantRng = Random.new() -- sizes and mutations: their own stream, independent of the catch roll
local clock = os.clock -- the monotonic server clock every handler reads (tests supply their own)
local running = false -- the background loops run while this is true (LiftService.stop ends them)

local sessions = {} -- [Player] = session
local byUserId = {} -- [UserId] = session
local loading = {} -- [Player] = true while the profile is being loaded
local events = {} -- [name] = RemoteEvent
local shop = nil -- the LuckyShopServer object (created in start)
local prices = {} -- ["product:<id>" | "pass:<id>"] = { price = number | false, at = clock() }
local packById = {} -- [developer product id] = pack key
for key, pack in pairs(PACKS) do
	if type(pack.id) == "number" and pack.id > 0 then
		packById[pack.id] = key
	end
end
local arrival = nil -- clock() at which the remote being handled arrived (see gated)
local previewPurchases = 0 -- made-up receipts handed to the receipt handler by the Studio preview
local PierBuilder = nil
local ownerUserId = nil -- the first player present drives Pier1's visuals
local joinCounter = 0
local nextCatchId = 0
local started = false
local prompts = {} -- [key] = ProximityPrompt this server created ("shop" | "rig")
local lastPier = nil -- the Pier1 model the prompts were last checked against
local gymHost = {} -- the adapter the kit's GymServer is bound with (see "the gym" below)
local gymGate = nil -- function(remote) -> the event as GymServer sees it (defined with the gym)
local gymShutdown = nil -- what GymServer.bind returned: unbinds the gym (LiftService.stop)

----------------------------------------------------------------------------------------
-- sending
----------------------------------------------------------------------------------------
local function send(name, player, ...)
	local event = events[name]
	if event and sessions[player] and player.Parent then
		event:FireClient(player, ...)
	end
end

-- last known Robux price of a product or pass (never yields), or nil
local function knownPrice(kind, id)
	local cached = prices[kind .. ":" .. tostring(id)]
	if cached and cached.price then
		return cached.price
	end
	return nil
end

-- snapshot.lucky.products: every Robux item of the game
-- { [key] = { id, configured, price?, kind = "pearl" | "slam" | "pass" | "cash", robux (target), ... } }
local function productTable(profile)
	local out = {}
	for key, spec in pairs(LuckyProducts) do
		out[key] = {
			id = spec.id,
			configured = spec.id > 0,
			price = knownPrice("product", spec.id),
			kind = spec.kind,
			count = spec.count,
			robux = spec.targetRobux,
		}
	end
	for key, pass in pairs(PASSES) do
		out[key] = {
			id = pass.id,
			configured = pass.id > 0,
			price = knownPrice("pass", pass.id),
			kind = "pass",
			name = pass.name,
			robux = pass.robux,
			owned = Profile.hasPass(profile, key),
		}
	end
	for key, pack in pairs(PACKS) do
		out[key] = {
			id = pack.id,
			configured = pack.id > 0,
			price = knownPrice("product", pack.id),
			kind = "cash",
			coins = pack.coins,
			robux = pack.robux,
		}
	end
	return out
end

local function sendSnapshot(session)
	local userId = session.player.UserId
	local info = Store.started and Store.info(userId) or nil
	local snapshot = Profile.snapshot(session.profile, clock(), {
		state = session.state,
		pending = session.pending,
		studio = isStudio,
		-- paid random items: the policy check passed AND this profile can take a paid grant
		eligible = session.eligible == true and Store.started and Store.canGrant(userId) == true,
		products = productTable(session.profile),
		saved = info ~= nil and info.saved == true,
		saveMode = info and info.mode or "session",
	})
	send("Snapshot", session.player, snapshot)
end

-- what every client may know about a player's cosmetics
local function updateAttributes(session)
	local profile = session.profile
	local mini = profile.equippedMini
	local rec = type(mini) == "string" and LuckyOdds.minis[mini] or nil
	pcall(function()
		session.player:SetAttribute("MiniBuddy", rec and rec.id or nil) -- the Mini Buddy id
		session.player:SetAttribute("MiniBuddyCreature", rec and rec.creatureId or nil) -- its creature id (model / icon key)
		session.player:SetAttribute("LiftTrail", type(profile.trails) == "table" and profile.trails.equipped or nil)
	end)
end

local function deny(session, reason, data)
	data = data or {}
	data.reason = reason
	send("Notice", session.player, "Denied", data)
end

-- deny and re-sync, for refusals the client may already have started presenting
local function refuse(session, reason)
	deny(session, reason)
	sendSnapshot(session)
end

----------------------------------------------------------------------------------------
-- pier visuals (never allowed to break gameplay)
----------------------------------------------------------------------------------------
local function pierCall(method, ...)
	if not PierBuilder then
		return
	end
	local fn = PierBuilder[method]
	if type(fn) ~= "function" then
		return
	end
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[LiftService] PierBuilder." .. method .. " failed: " .. tostring(err))
	end
end

local function isOwner(session)
	return ownerUserId ~= nil and session.player.UserId == ownerUserId
end

-- 75000 -> "75,000"
local function commas(n)
	local digits = string.format("%d", math.floor(n + 0.5))
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return out
end

-- the training sign: reps on the owned bar still needed for the next slam bar (cosmetic tiers)
local function signText(profile)
	local level = Profile.levelInfo(profile.strength)
	local reps = Profile.repsToLevel(profile)
	if not level.nextAt or not reps then
		return string.format("%s • keep training", tostring(level.name))
	end
	local word = "reps"
	if reps == 1 then
		word = "rep"
	end
	return string.format("%s %s to %s", commas(reps), word, tostring(level.nextName))
end

local function showProgress(profile)
	pierCall("setDial", profile.strength)
	pierCall("setSign", signText(profile))
	-- the coral arch out at sea stands once the Coral Kingdom (zone 2) is within reach
	pierCall("setCoralTease", Profile.unlocked(profile) >= 2)
end

-- the slam bar's look (cosmetic: its tier follows Strength by itself, Strength.slam)
local function showSlamLevel(profile)
	pierCall("setSlamLevel", Profile.slamLevel(profile.strength))
end

-- the PURCHASED pull-up bar on the plot and the bait on the shop shelf. Called when a profile is
-- shown (load, hand-over of the pier, reset) and from the Studio preview; a purchase calls
-- setRigTier itself. Strength, XP, the training level and cash never get here.
local function showShop(profile)
	pierCall("setRigTier", Profile.stationInfo(profile).level)
	pierCall("setBait", profile.bait)
end

local function showSlot(profile, slotIndex)
	local slot = profile.slots[slotIndex]
	local speciesId = nil
	local variant = nil
	if slot then
		speciesId = slot.speciesId
		variant = { size = slot.size or "Standard", mutation = slot.mutation or "Natural" }
	end
	pierCall("setExhibit", slotIndex, speciesId, variant) -- the last argument: { size = , mutation = } | nil
	pierCall("setDisc", slotIndex, speciesId ~= nil)
end

-- make the whole pier show this profile
local function showProfile(profile)
	for i = 1, #profile.slots do
		showSlot(profile, i)
	end
	pierCall("setMedallion", profile.firstDockDone)
	showShop(profile)
	showSlamLevel(profile)
	showProgress(profile)
end

local function refreshProgress(session)
	if isOwner(session) then
		showProgress(session.profile)
	end
end

local function refreshSlot(session, slotIndex)
	if isOwner(session) then
		showSlot(session.profile, slotIndex)
		pierCall("setMedallion", session.profile.firstDockDone)
	end
end

local function refreshPier(session)
	if isOwner(session) then
		showProfile(session.profile)
	end
end

-- Call after anything that changed Strength, with the slam bar tier from before the change.
-- Redraws the SLAM bar when its tier moved and, when it ROSE, tells the player: Notice "LevelUp".
-- (The pull-up bar is not touched here: only a confirmed purchase changes it.)
-- Returns the new tier when it rose, else nil.
local function announceLevel(session, before)
	local profile = session.profile
	local level = Profile.slamLevel(profile.strength)
	if level == before then
		return nil
	end
	if isOwner(session) then
		showSlamLevel(profile)
	end
	if level < before then
		return nil -- only the Studio preview can lower it: no celebration
	end
	local info = Profile.levelAt(level)
	send("Notice", session.player, "LevelUp", {
		level = level,
		name = info.slam, -- the new slam bar
		impact = info.impact,
		from = before,
		at = info.at,
		strength = profile.strength,
	})
	return level
end

----------------------------------------------------------------------------------------
-- validation helpers
----------------------------------------------------------------------------------------
local function isSeq(x)
	return Profile.isInteger(x) and x >= 0 and x <= MAX_SEQ
end

local function isSlotIndex(x)
	return Profile.isInteger(x) and x >= 1 and x <= MAX_SLOT_INDEX
end

-- HumanoidRootPart of a living character, or nil
local function livingRoot(player)
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

-- pierPoint is pier-local (Config.layout); the first pier sits at Config.layout.origin
local function isNear(root, pierPoint, radius)
	local target = L.origin:PointToWorldSpace(pierPoint)
	local delta = root.Position - target
	if math.abs(delta.Y) > VERTICAL_REACH then
		return false
	end
	return Vector3.new(delta.X, 0, delta.Z).Magnitude <= radius + POSITION_SLACK
end

-- per-player gate for every remote: known player + rate limit. Returns session, now (or nil).
local function accept(player)
	local session = sessions[player]
	local now = arrival or clock() -- when the remote arrived, even if it was held behind a save
	arrival = nil
	if not session then
		return nil
	end
	if now - session.windowStart >= 1 then
		session.windowStart = now
		session.windowCount = 0
	end
	session.windowCount = session.windowCount + 1
	if session.windowCount > RATE_LIMIT then
		return nil
	end
	return session, now
end

----------------------------------------------------------------------------------------
-- shop: baits and pull-up stations (the Shop remote and the two world prompts end up here)
----------------------------------------------------------------------------------------

local function ownerSession()
	if ownerUserId == nil then
		return nil
	end
	for _, session in pairs(sessions) do
		if session.player.UserId == ownerUserId then
			return session
		end
	end
	return nil
end

local function findPier()
	local ocean = workspace:FindFirstChild("Ocean")
	local piers = ocean and ocean:FindFirstChild("Piers")
	return piers and piers:FindFirstChild("Pier1") or nil
end

-- the instance a prompt lives on (built by PierBuilder; may be missing or replaced at any time)
local function promptHost(pier, key)
	if not pier then
		return nil
	end
	local host = nil
	if key == "shop" then
		local shop = pier:FindFirstChild("Shop")
		host = shop and shop:FindFirstChild("PromptAnchor")
	else
		local training = pier:FindFirstChild("Training")
		host = training and training:FindFirstChild("UpgradePost")
	end
	if host and (host:IsA("BasePart") or host:IsA("Attachment")) then
		return host
	end
	return nil
end

-- ObjectText, ActionText of a world prompt for this profile
local function promptTexts(key, profile)
	if key == "shop" then
		local bait = Profile.baitInfo(profile)
		local nextBait = Profile.nextBait(profile)
		if nextBait then
			return string.format("%s: %sx luck (using %s %sx)", nextBait.name, tostring(nextBait.luck), bait.name, tostring(bait.luck)),
				string.format("Buy %s - %s", nextBait.name, Cash.short(nextBait.price))
		end
		local other = Profile.baitAt(Profile.cycleBait(profile))
		if other and other.index ~= bait.index then
			return string.format("Using %s: %sx luck", bait.name, tostring(bait.luck)),
				string.format("Use %s - %sx luck", other.name, tostring(other.luck))
		end
		return string.format("Using %s: %sx luck", bait.name, tostring(bait.luck)), "All bait owned"
	end
	-- (not used: the upgrade post has no prompt, a bar is bought in the gym's own dialog; kept for
	-- a caller with another key)
	local station = Profile.stationInfo(profile)
	return string.format("%s: +%s Strength per rep", station.name, commas(station.gain)), "Hold to train"
end

local refreshPrompts -- defined below (shopAction and the prompts refer to each other)

-- One validated shop request. `index` is the bait index, or the trail / Mini Buddy id (or nil).
-- Always answers with a Snapshot and a Notice ("Bought" | "Equipped" | "Denied"). Returns ok.
-- "Bought" data:   bait    { kind = "bait", index, id, name, price, luck }
--                  trail   { kind = "trail", id, name, price }
--                  (prices are digit strings; Cosmic ranks go through buyUpgrade below, a pull-up
--                  bar through the gym: "Bought" { kind = "bar", name, id, price })
-- "Equipped" data: bait { kind = "bait", index, id, name, luck } | trail { kind = "trail", id | nil, name | nil }
--                  | Mini Buddy { kind = "mini", id | nil, creatureId | nil, name | nil }
local function shopAction(session, now, action, index)
	local profile = session.profile
	local ok, reason, info = false, "BadArguments", nil
	local kind, data = nil, nil

	if session.state == "Charging" then
		reason = "Busy" -- no shopping in the middle of a lift
	elseif action == "buyBait" then
		ok, reason, info = Profile.buyBait(profile, now, index)
		if ok then
			kind = "Bought"
			data = { kind = "bait", index = info.index, id = info.id, name = info.name, price = info.price, luck = info.luck }
		end
	elseif action == "equipBait" then
		ok, reason, info = Profile.equipBait(profile, index)
		if ok then
			kind = "Equipped"
			data = { kind = "bait", index = info.index, id = info.id, name = info.name, luck = info.luck }
		end
	elseif action == "buyTrail" then
		ok, reason, info = Profile.buyTrail(profile, now, index)
		if ok then
			kind = "Bought"
			data = { kind = "trail", id = info.id, name = info.name, price = info.price }
		end
	elseif action == "equipTrail" then
		ok, reason, info = Profile.equipTrail(profile, index)
		if ok then
			kind = "Equipped"
			data = { kind = "trail", id = info and info.id or nil, name = info and info.name or nil }
		end
	elseif action == "equipMini" then
		ok, reason, info = Profile.equipMini(profile, index)
		if ok then
			kind = "Equipped"
			data = {
				kind = "mini",
				id = info and info.id or nil,
				creatureId = info and info.creatureId or nil,
				name = info and info.name or nil,
			}
		end
	end

	if not ok then
		local denied = { action = action }
		if reason == "NotEnoughCoins" then
			local wanted = nil
			if action == "buyTrail" then
				wanted = Profile.trailAt(index)
			else
				wanted = Profile.nextBait(profile)
			end
			if wanted and BigCash.valid(wanted.price) then
				denied.name = wanted.name
				denied.price = wanted.price -- digit strings, exact
				denied.missing = BigCash.compare(wanted.price, profile.coins) > 0 and BigCash.sub(wanted.price, profile.coins) or "0"
			end
		end
		deny(session, reason, denied)
		sendSnapshot(session)
		return false
	end

	if isOwner(session) then
		if BAIT_ACTIONS[action] then
			pierCall("setBait", profile.bait)
		end
		refreshPrompts()
	end
	updateAttributes(session) -- Mini Buddy and trail are visible to everybody
	sendSnapshot(session)
	send("Notice", session.player, kind, data)
	return true
end

-- Shop "buyCosmic": the next Cosmic rank, paid with tank cash. An INCOME upgrade (x10 / x100 /
-- x1000 on Cosmic Ocean creatures): it never sets, caps or multiplies reach.
-- ONE idempotent transaction: the rank to buy is fixed before anything yields (`expect`, or the
-- next one right now), Profile.buyCosmic settles the income at the old rate, verifies (the
-- recorded best landed depth, the previous rank, the price) and then debits and grants together.
-- A profile backed by the data store goes through Store.atomic (isolated draft, the live profile
-- changes only when the save has landed; a write whose answer is lost is folded back in by
-- Profile.reconcile, never bought twice); a session-only profile is changed in memory in the
-- same single step.
-- Always answers with a Snapshot and a Notice:
--   "Bought" { kind = "cosmic", name, stage, multiplier, price }
--   "Denied" { reason, action, price?, missing?, needDepth? }; reasons: "Busy" | "Unavailable"
--     (the test is off) | "MaxTier" | "AlreadyOwned" | "NotNext" | "BadIndex" | "NeedDepth" |
--     "NotEnoughCoins" | "SaveFailed"
-- May yield (the save). Returns ok.
local function buyUpgrade(session, now, action, expect)
	local player = session.player
	local profile = session.profile
	local userId = player.UserId
	local buy = Profile.buyCosmic

	local function refused(reason)
		local denied = { action = action }
		local nextStep = Profile.cosmicInfo(profile).next
		if nextStep then
			denied.price = nextStep.price
			denied.needDepth = nextStep.needDepth
			if reason == "NotEnoughCoins" and BigCash.compare(nextStep.price, profile.coins) > 0 then
				denied.missing = BigCash.sub(nextStep.price, profile.coins)
			end
		end
		deny(session, reason, denied)
		sendSnapshot(session)
		return false
	end

	if session.state == "Charging" or session.buying then
		return refused("Busy") -- no shopping in the middle of a lift, one purchase at a time
	end

	-- the rank this request buys, fixed now (nil when there is no further rank: Profile then
	-- answers "MaxTier")
	local target = expect
	if target == nil then
		local step = (tonumber(profile.cosmicStage) or 0) + 1
		if step > 3 then
			step = nil
		end
		target = step
	end

	local ok, reason, bought = false, "BadArguments", nil
	local info = Store.started and Store.info(userId) or nil
	if info and info.saved == true then
		reason = "SaveFailed" -- unless the transaction itself says otherwise
		session.buying = true
		local saved = Store.atomic(userId, function(draft)
			ok, reason, bought = buy(draft, now, target)
			if not ok then
				return nil -- nothing is written
			end
			return draft
		end)
		session.buying = nil
		if sessions[player] ~= session then
			return false -- the player left meanwhile
		end
		if ok and saved == nil then
			ok, reason = false, "SaveFailed" -- not charged: the live profile only changes with the save
		end
	else
		ok, reason, bought = buy(profile, now, target)
	end

	if not ok then
		return refused(reason)
	end

	sendSnapshot(session)
	send("Notice", player, "Bought", {
		kind = "cosmic",
		name = bought.name,
		stage = bought.stage,
		multiplier = bought.multiplier,
		price = bought.price,
	})
	return true
end

-- a world prompt was triggered. Only the pier's owner shops here; anyone else is ignored.
local function onPromptTriggered(key, player)
	local session, now = accept(player)
	if not session or not isOwner(session) then
		return
	end
	local prompt = prompts[key]
	local host = prompt and prompt.Parent
	local root = livingRoot(player)
	if not host or not root then
		return
	end
	local position = nil
	if host:IsA("Attachment") then
		position = host.WorldPosition
	else
		position = host.Position
	end
	if (root.Position - position).Magnitude > PROMPT_DISTANCE + PROMPT_REACH then
		return
	end

	if key ~= "shop" then
		return -- only the bait stall sells anything
	end
	local nextBait = Profile.nextBait(session.profile)
	if nextBait then
		shopAction(session, now, "buyBait", nextBait.index)
	else
		-- everything is owned: the stall cycles through the baits instead
		shopAction(session, now, "equipBait", Profile.cycleBait(session.profile))
	end
end

-- make sure the prompt for `key` exists on `host` (nil = the prop is not there right now)
local function ensurePrompt(key, host)
	local prompt = prompts[key]
	if prompt and (host == nil or prompt.Parent ~= host) then
		-- the prop was removed or rebuilt: this prompt is gone or orphaned
		prompts[key] = nil
		pcall(function()
			prompt:Destroy()
		end)
		prompt = nil
	end
	if prompt or not host then
		return prompt
	end

	-- a prompt left behind by an earlier run would have no listener: replace it
	for _, child in ipairs(host:GetChildren()) do
		if child:IsA("ProximityPrompt") and child.Name == PROMPT_NAMES[key] then
			child:Destroy()
		end
	end

	prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAMES[key]
	prompt.HoldDuration = PROMPT_HOLD
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.F -- E and gamepad X already mean "train"
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.Triggered:Connect(function(player)
		Store.whenIdle(player.UserId, function()
			onPromptTriggered(key, player)
		end)
	end)
	prompt.Parent = host
	prompts[key] = prompt
	return prompt
end

local function updatePrompts()
	local pier = findPier()
	if pier and pier ~= lastPier then
		if lastPier ~= nil then
			-- PierBuilder.build() ran again: draw the owner's things on the new pier
			local owner = ownerSession()
			if owner then
				showProfile(owner.profile)
			else
				showProfile(Profile.new(clock()))
			end
		end
		lastPier = pier
	end

	local owner = ownerSession()
	local profile = nil
	if owner then
		profile = owner.profile
	else
		profile = Profile.new(clock()) -- nobody owns the pier: show the starting offers
	end
	for _, key in ipairs(PROMPT_KEYS) do
		local prompt = ensurePrompt(key, promptHost(pier, key))
		if prompt then
			local objectText, actionText = promptTexts(key, profile)
			if prompt.ObjectText ~= objectText then
				prompt.ObjectText = objectText
			end
			if prompt.ActionText ~= actionText then
				prompt.ActionText = actionText
			end
		end
	end
end

-- (re)create the world prompts where their props exist and bring their text up to date.
-- Called after every change that shows in them and every PROMPT_REFRESH seconds. Never throws.
refreshPrompts = function()
	local ok, err = pcall(updatePrompts)
	if not ok then
		warn("[LiftService] shop prompts failed: " .. tostring(err))
	end
end

----------------------------------------------------------------------------------------
-- state machine
----------------------------------------------------------------------------------------
local function cancelCharge(session)
	session.state = "Idle"
	session.chargeSeq = nil
	session.boost = nil -- a boosted attempt that is not committed costs nothing
	session.attemptId = session.attemptId + 1
end

-- Pending -> Idle. Applies the choice to the profile exactly once, then visuals, Snapshot, Notice.
-- Returns ok, reason. On failure nothing changed and the catch is still pending.
local function resolve(session, choice, slotIndex, now, auto)
	local pending = session.pending
	if not pending then
		return false, "NoPending"
	end
	local profile = session.profile
	local kind, data

	-- the specimen: its size, mutation and uid were fixed when it was caught (the Result carries them)
	local specimen = { size = pending.size, mutation = pending.mutation, uid = pending.uid }

	if choice == "Dock" then
		local ok, reason = Profile.dock(profile, now, slotIndex, pending.speciesId, specimen)
		if not ok then
			return false, reason
		end
		kind = "Docked"
		data = { slot = slotIndex, speciesId = pending.speciesId, rate = Profile.slotRate(profile, slotIndex) }
	elseif choice == "Swap" then
		local ok, reason, info = Profile.swap(profile, now, slotIndex, pending.speciesId, specimen)
		if not ok then
			return false, reason
		end
		kind = "Swapped"
		data = {
			slot = slotIndex,
			speciesId = pending.speciesId,
			oldSpeciesId = info.oldSpeciesId,
			rate = info.newRate, -- digit strings: the new creature's rate, the replaced one's,
			oldRate = info.oldRate, -- and the change of the tank rate before passes (one of the two is "0")
			gain = info.gain,
			loss = info.loss,
		}
	elseif choice == "Release" then
		local ok, reason, coins = Profile.release(profile, now, pending.speciesId, specimen)
		if not ok then
			return false, reason
		end
		kind = "Released"
		data = { coins = coins, speciesId = pending.speciesId } -- coins: the payout, a digit string
	else
		return false, "BadChoice"
	end

	data.catchId = pending.catchId
	data.auto = auto == true
	data.size = pending.size
	data.mutation = pending.mutation

	profile.pendingCatch = nil -- docked or released: nothing left to settle
	session.pending = nil
	session.state = "Idle"
	session.attemptId = session.attemptId + 1

	if choice ~= "Release" then
		refreshSlot(session, slotIndex)
	end
	sendSnapshot(session)
	send("Notice", session.player, kind, data)
	return true
end

-- nobody answered: dock in the first empty slot if any, else release. Never leaves the player stuck.
local function autoResolve(session)
	local now = clock()
	local ok = false
	local slot = Profile.firstEmptySlot(session.profile)
	if slot then
		ok = resolve(session, "Dock", slot, now, true)
	end
	if not ok then
		ok = resolve(session, "Release", nil, now, true)
	end
	if not ok then
		session.profile.pendingCatch = nil
		session.pending = nil
		session.state = "Idle"
		session.attemptId = session.attemptId + 1
		sendSnapshot(session)
	end
end

----------------------------------------------------------------------------------------
-- Lucky Shop adapter (the kit's Server.md): how LuckyShopServer reaches the profile
----------------------------------------------------------------------------------------
-- atomic(userId, transform)  the store's transaction (Store.atomic in the game)
-- findSession(userId)        -> the player's session { player, state, boost = { serial, committing } } | nil
-- (The game builds one adapter below; the tests build their own around a test store and stand-in sessions.)
function LiftService.newAdapter(atomic, findSession)
	local txUser = nil -- the player whose transaction is running (a transform never yields)
	local adapter = {}

	-- isolated draft, commit only on durable success, nil aborts: that is Store.atomic
	function adapter.atomic(userId, transform)
		return (atomic(userId, function(draft)
			local previous = txUser
			txUser = userId
			local ok, result = pcall(transform, draft)
			txUser = previous
			if not ok then
				error(result, 0)
			end
			return result
		end))
	end

	-- nil unless this exact serial is the player's server-approved boosted attempt and it is being
	-- committed right now (Begin checked station, state, balance, eligibility; Release started the
	-- commit). An ordinary or auto lift has no `boost`, so it can never be accepted here. The zone,
	-- the depth and the lift's normal luck are resolved here, from the draft, before anything changes.
	function adapter.acceptedAttempt(draft, serial)
		local session = txUser and findSession(txUser) or nil
		local boost = session and session.boost or nil
		if not boost or boost.serial ~= serial or boost.committing ~= true or session.state ~= "Charging" then
			return nil
		end
		if not session.player.Parent then
			return nil
		end
		local zoneIndex, depth = Profile.fishing(draft)
		return {
			serial = serial,
			manual = true,
			auto = false,
			useCharge = true,
			stage = zoneIndex,
			depth = depth,
			normalLuck = Profile.normalLuck(draft, depth), -- bait x tide x depth luck; the slam multiplies it by 100
		}
	end

	-- the catch of a boosted slam, on the draft: counted in the journal and left as the pending
	-- catch (the Dock / Release decision follows as for any lift; if it never comes the catch is
	-- settled by Profile.settlePending). Saved in the same write as the one-charge debit.
	function adapter.applyCatch(draft, attempt, result)
		if not Config.species[result.id] or draft.pendingCatch ~= nil then
			return false
		end
		if not Profile.recordCatch(draft, result.id) then
			return false
		end
		-- size and mutation were rolled once for this attempt, outside the transaction (commitBoosted)
		local session = txUser and findSession(txUser) or nil
		local boost = session and session.boost or nil
		draft.pendingCatch = {
			speciesId = result.id,
			serial = result.serial,
			boosted = true,
			size = boost and boost.size or "Standard",
			mutation = boost and boost.mutation or "Natural",
			uid = Profile.newUid(draft),
		}
		if type(attempt) == "table" and Profile.isFinite(attempt.depth) then
			Profile.recordLanding(draft, attempt.depth) -- the confirmed landing of this slam
		end
		if not Profile.isInteger(draft.serial) or draft.serial < result.serial then
			draft.serial = result.serial
		end
		return true
	end

	return adapter
end

local adapter = LiftService.newAdapter(function(userId, transform)
	return Store.atomic(userId, transform)
end, function(userId)
	return byUserId[userId]
end)

----------------------------------------------------------------------------------------
-- committing a lift
----------------------------------------------------------------------------------------

-- The Result of a committed lift (ordinary and boosted). info = { seq, zoneIndex, depth, reachDepth,
-- pool (the LuckyOdds pool that was rolled), normalLuck (bait x tide x depth luck), perfect, heldMs, strengthBefore, isNew,
-- first, wantQuick, boosted, serial, chargesAfter, size, mutation, uid }
local function buildResult(session, species, info, now)
	local profile = session.profile
	local tier = species.tier
	local zoneIndex = info.zoneIndex
	local zone = T.zones[zoneIndex] or T.zones[1]

	-- the result names the zone the creature really lives in (differs from the fished zone only for
	-- a Studio override or a scripted first catch after the preview tool raised Strength)
	local caughtIndex = zoneIndex
	if species.zone ~= zone.id then
		caughtIndex = LuckyOdds.StageOf(species.zone) or zoneIndex
	end
	local caughtZone = T.zones[caughtIndex] or zone

	-- the exact chance of this rarity in the pool that was rolled
	local row = info.pool.outcomes[tier]
	local percent = row and row.percent or 0
	local chance = percent / 100
	local oneIn = CatchMath.oneIn(chance)
	if not Profile.isFinite(oneIn) or oneIn > MAX_ONE_IN then
		oneIn = MAX_ONE_IN
	end

	local quick = info.wantQuick == true and profile.firstDockDone and not info.isNew

	-- the dive's gate is the next zone below the one being fished
	local gate = T.zones[zoneIndex + 1]
	local gateInfo = nil
	local nearMiss = false
	if gate then
		gateInfo = { name = gate.name, depth = gate.depth }
		nearMiss = info.depth >= gate.depth - T.nearMissMeters
	end

	local autoDock = nil
	if info.first then
		autoDock = Profile.firstEmptySlot(profile)
	end

	local size = info.size or "Standard"
	local mutation = info.mutation or "Natural"
	local _, rawDepth = Profile.reach(profile)

	nextCatchId = nextCatchId + 1
	return {
		seq = info.seq,
		catchId = nextCatchId,
		speciesId = species.id,
		name = species.name,
		nickname = species.nickname,
		number = species.number, -- 1..72 (Index order)
		tier = tier,
		tierName = T.tierNames[tier],
		size = size, -- "Standard" | "Large" | "Giant" | "Colossal"
		mutation = mutation, -- "Natural" | "Gilded" | "Prismatic" | "Celestial"
		uid = info.uid, -- the specimen's uid (it keeps it in the tank)
		rate = Profile.rateOf(profile, species.id, size, mutation), -- digit string: this creature's own $/s
		payout = Profile.releaseValue(profile, species.id, { size = size, mutation = mutation }), -- digit string: what Release pays
		rawDepth = rawDepth, -- 2 x Strength, exactly
		zoneId = caughtZone.id,
		zoneName = caughtZone.name,
		zoneIndex = caughtIndex,
		slamLevel = Profile.slamLevel(info.strengthBefore), -- the bar that made this lift
		depth = info.depth, -- how deep this lift dived
		reachDepth = info.reachDepth, -- the deepest this Strength reaches (>= depth)
		depthLuck = CatchMath.depthLuck(info.depth),
		pearl = profile.pearl, -- the equipped bait's luck
		bait = Profile.baitInfo(profile), -- { index, id, name, luck }
		timingLuck = CatchMath.timingLuck(info.perfect == true and info.boosted ~= true),
		normalLuck = info.normalLuck, -- bait x tide x depth luck, before the timing / the 100x
		luck = info.pool.multiplier, -- the luck this lift really rolled with (after its cap)
		multiplier = info.boosted == true and LuckyOdds.BOOST or 1, -- 100 on a paid slam, else 1
		boosted = info.boosted == true, -- a paid 100x slam
		serial = info.serial, -- boosted only: the durable serial of the attempt
		chargesAfter = info.chargesAfter, -- boosted only: charges left after this slam
		perfect = info.perfect,
		heldMs = info.heldMs,
		chance = chance, -- 0..1, exact
		percent = percent, -- the same in percentage points, as LuckyOdds shows it
		oneIn = oneIn,
		strengthBefore = info.strengthBefore,
		strengthAfter = profile.strength,
		isNew = info.isNew,
		first = info.first,
		quick = quick,
		releasedAt = now,
		minDecisionAt = now + CatchMath.revealTime(tier, quick) - T.timing.serverSlack,
		nearMiss = nearMiss,
		gate = gateInfo, -- the next zone below the fished one: { name, depth } | nil
		autoDock = autoDock,
	}
end

-- Charging -> Pending with a committed result: timer, Result, Snapshot
local function enterPending(session, result)
	local player = session.player
	session.pending = result
	session.state = "Pending"
	session.chargeSeq = nil
	session.boost = nil
	session.attemptId = session.attemptId + 1
	local attemptId = session.attemptId

	-- a committed reward always survives a presentation failure
	task.delay(T.timing.decisionTimeout, function()
		Store.whenIdle(player.UserId, function()
			if sessions[player] ~= session or session.attemptId ~= attemptId or session.pending ~= result then
				return
			end
			autoResolve(session)
		end)
	end)

	send("Result", player, result)
	sendSnapshot(session)
end

-- An ordinary lift: Charging -> Pending. The ONLY place an ordinary reward is chosen. Called at
-- most once per charge because both callers require state == "Charging" and this function leaves
-- that state before returning. Never spends a slam charge.
local function commit(session, heldMs, wantQuick, now)
	local profile = session.profile

	local strengthBefore = profile.strength
	local reachDepth = Profile.reach(profile) -- the landing depth: 2 x Strength (at least 10 m)
	-- the zone this lift fishes (the deepest reached, or the earlier one the player picked) and how
	-- deep it dives there
	local zoneIndex, depth = Profile.fishing(profile)
	local first = profile.catches == 0

	-- the scripted first catch always celebrates as a Perfect
	local perfect = first or CatchMath.isPerfect(heldMs)
	local normalLuck = Profile.normalLuck(profile, depth) -- bait x tide x depth luck
	local pool = LuckyOdds.Slam(zoneIndex, normalLuck, perfect, false) -- luck = min(1000, normal x timing)

	-- species: Studio override, else the scripted first catch (the first zone's tier 1 creature,
	-- Catalog creature 1), else ONE uniform U in (0,1) among the fished zone's six creatures
	local firstZone = T.zones[1]
	local starter = Config.creatures[firstZone.id] and Config.creatures[firstZone.id][1]
	local species = nil
	local forced = session.forcedSpecies
	local forcedVariant = session.forcedVariant
	session.forcedSpecies = nil
	session.forcedVariant = nil
	if forced then
		species = Config.species[forced]
	end
	if not species and first then
		species = starter
	end
	if not species then
		local U = rng:NextNumber() -- [0, 1)
		if U <= 0 then
			U = MIN_U
		elseif U >= 1 then
			U = 1 - MIN_U
		end
		species = Config.species[LuckyOdds.Roll(pool, U).id]
	end
	if not species then
		species = starter
	end

	local isNew = Profile.logCount(profile, species.id) == 0
	if T.strengthPerLift >= 1 then
		Profile.addStrength(profile, T.strengthPerLift) -- 0 since phase 3: lifts give no Strength
	end
	Profile.recordCatch(profile, species.id)
	Profile.recordLanding(profile, depth) -- the confirmed landing: the depth record

	-- size and mutation: two server rolls, once per catch, independent of luck and of each other.
	-- The scripted very first catch stays Standard / Natural.
	local size, mutation = "Standard", "Natural"
	if not first then
		size = CatchMath.rollSize(variantRng:NextNumber())
		mutation = CatchMath.rollMutation(variantRng:NextNumber())
		if type(forcedVariant) == "table" then -- Studio preview
			size = forcedVariant.size or size
			mutation = forcedVariant.mutation or mutation
		end
	end
	local uid = Profile.newUid(profile)
	-- saved until docked or released
	profile.pendingCatch = { speciesId = species.id, boosted = false, size = size, mutation = mutation, uid = uid }

	local result = buildResult(session, species, {
		seq = session.chargeSeq,
		zoneIndex = zoneIndex,
		depth = depth,
		reachDepth = reachDepth,
		pool = pool,
		normalLuck = normalLuck,
		perfect = perfect,
		heldMs = heldMs,
		strengthBefore = strengthBefore,
		isNew = isNew,
		first = first,
		wantQuick = wantQuick,
		boosted = false,
		size = size,
		mutation = mutation,
		uid = uid,
	}, now)

	if profile.strength ~= strengthBefore then
		refreshProgress(session)
		announceLevel(session, result.slamLevel)
	end
	enterPending(session, result)
end

-- A paid 100x slam: Charging -> Pending through LuckyShopServer:CommitSlam, which picks the catch
-- at min(100000, normal luck x 100) and saves it together with the one-charge debit in ONE atomic
-- write. No ordinary roll. Hold timing is ignored (no Perfect). Yields. `now` is not used: the
-- Result is stamped when the save has landed. On any failure the charge is kept and the player is
-- back to Idle with Notice "Denied" ("Unavailable" | "NoCharges" | "SaveFailed").
local function commitBoosted(session, now)
	local player = session.player
	local profile = session.profile
	local boost = session.boost
	boost.committing = true -- from here on Cancel, timers and a second Release are ignored

	local seq = session.chargeSeq
	local strengthBefore = profile.strength
	local reachDepth = Profile.reach(profile) -- the landing depth: 2 x Strength (at least 10 m)
	local _, depth = Profile.fishing(profile)
	local first = profile.catches == 0
	local normalLuck = Profile.normalLuck(profile, depth) -- what the slam multiplies by 100

	-- size and mutation: rolled once for this attempt, here, outside the retryable transaction;
	-- adapter.applyCatch saves them with the catch (a retry with the same serial keeps them)
	if boost.size == nil then
		boost.size = CatchMath.rollSize(variantRng:NextNumber())
		boost.mutation = CatchMath.rollMutation(variantRng:NextNumber())
	end

	local last, reason = shop:CommitSlam(player, boost.serial)
	if not last and reason ~= "Unavailable" and reason ~= "InvalidAttempt" and sessions[player] == session and session.boost == boost then
		-- a storage hiccup: ask again with the SAME serial (it returns the saved result if the first
		-- call did land). Never a new paid attempt.
		task.wait(1)
		if sessions[player] == session and session.boost == boost and Profile.charges(profile) >= 1 then
			last, reason = shop:CommitSlam(player, boost.serial)
		end
	end
	if sessions[player] ~= session or session.boost ~= boost then
		return -- the player left meanwhile; a saved catch is settled when the profile is next loaded
	end

	local species = last and Config.species[last.id] or nil
	local pending = profile.pendingCatch
	if not species or type(pending) ~= "table" or pending.serial ~= boost.serial then
		-- nothing was committed (or it was settled elsewhere): the player is whole, back to Idle
		session.boost = nil
		session.state = "Idle"
		session.chargeSeq = nil
		session.attemptId = session.attemptId + 1
		local denyReason = "SaveFailed"
		if reason == "Unavailable" then
			denyReason = "Unavailable"
		elseif Profile.charges(profile) < 1 and not last then
			denyReason = "NoCharges"
		end
		deny(session, denyReason, { boosted = true, serial = boost.serial, seq = seq })
		sendSnapshot(session)
		return
	end

	local result = buildResult(session, species, {
		seq = seq,
		zoneIndex = last.stage,
		depth = last.depth or depth,
		reachDepth = reachDepth,
		-- the pool the saved catch was rolled in: the zone at the boosted luck that was used
		pool = LuckyOdds.Pool(last.stage, last.luck or LuckyOdds.Multiplier(normalLuck, false, true)),
		normalLuck = normalLuck,
		perfect = false,
		heldMs = 0,
		strengthBefore = strengthBefore,
		isNew = Profile.logCount(profile, species.id) <= 1,
		first = first,
		wantQuick = false,
		boosted = true,
		serial = last.serial,
		chargesAfter = last.chargesAfter,
		size = pending.size, -- as saved with the catch
		mutation = pending.mutation,
		uid = pending.uid,
	}, clock())
	enterPending(session, result)
end


----------------------------------------------------------------------------------------
-- remote handlers (everything from the client is untrusted)
----------------------------------------------------------------------------------------
-- Begin(seq) or Begin(seq, { boosted = true }): start charging. The options table is accepted as
-- the argument right after seq or one later. `boosted` asks for a paid 100x slam: it comes only
-- from the explicit "100x SLAM!" control and is checked here (station, state, balance, eligibility)
-- before the attempt gets its durable serial. Nothing is spent until Release commits it.
local function onBegin(player, seq, optionsA, optionsB)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) then
		deny(session, "BadArguments")
		return
	end
	if seq <= session.lastSeq then
		return -- stale or repeated: ignored
	end
	session.lastSeq = seq

	local options = nil
	if type(optionsA) == "table" then
		options = optionsA
	elseif type(optionsB) == "table" then
		options = optionsB
	end
	local boosted = options ~= nil and options.boosted == true
	local extra = nil
	if boosted then
		extra = { boosted = true, seq = seq }
	end
	local function refuseBegin(reason)
		deny(session, reason, extra)
		sendSnapshot(session)
	end

	if session.pending then
		refuseBegin("PendingCatch")
		return
	end
	if session.state ~= "Idle" then
		refuseBegin("Busy")
		return
	end
	local root = livingRoot(player)
	if not root then
		refuseBegin("NotAlive")
		return
	end
	if not isNear(root, L.feetMarker, L.stationRadius) then
		refuseBegin("TooFar")
		return
	end

	local boost = nil
	if boosted then
		if Profile.charges(session.profile) < 1 then
			refuseBegin("NoCharges")
			return
		end
		-- policy (cached; CommitSlam checks it again live) and a profile that can take paid writes
		if session.eligible ~= true or not Store.canGrant(player.UserId) then
			refuseBegin("Unavailable")
			return
		end
		boost = { serial = Profile.nextSerial(session.profile), seq = seq, committing = false }
	end

	session.state = "Charging"
	session.chargeSeq = seq
	session.beginAt = now
	session.boost = boost
	session.attemptId = session.attemptId + 1
	local attemptId = session.attemptId

	-- The meter bounces until it is stopped. A charge left alone releases itself as an ordinary
	-- catch at maxMs (never a Perfect: CatchMath.isPerfect(maxMs) is false). A BOOSTED charge left
	-- alone is cancelled instead: a paid slam is never spent by a timer.
	local fullMs = T.meter.maxMs
	task.delay(fullMs / 1000 + CHARGE_GRACE, function()
		Store.whenIdle(player.UserId, function()
			if sessions[player] ~= session or session.attemptId ~= attemptId or session.state ~= "Charging" then
				return
			end
			if session.boost then
				if not session.boost.committing then
					cancelCharge(session)
					sendSnapshot(session)
				end
				return
			end
			if livingRoot(player) then
				commit(session, fullMs, false, clock())
			else
				cancelCharge(session)
				sendSnapshot(session)
			end
		end)
	end)

	sendSnapshot(session)
end

local function onRelease(player, seq, heldMs, wantQuick)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) or not Profile.isFinite(heldMs) or (wantQuick ~= nil and type(wantQuick) ~= "boolean") then
		deny(session, "BadArguments")
		return
	end
	if session.state ~= "Charging" or seq ~= session.chargeSeq then
		return -- duplicate, late or unknown release: ignored
	end
	if session.boost and session.boost.committing then
		return -- this boosted slam is already being committed
	end
	if not livingRoot(player) then
		cancelCharge(session)
		refuse(session, "NotAlive")
		return
	end

	if session.boost then
		commitBoosted(session, now) -- the paid path: its own roll, saved with the debit
		return
	end

	-- reconcile the client's hold time with the server's own clock (any time up to maxMs: the meter
	-- bounces); Perfect is then decided here, from this reading: CatchMath.isPerfect(held)
	local fullMs = T.meter.maxMs
	local elapsedMs = (now - session.beginAt) * 1000
	local held = math.clamp(heldMs, 0, fullMs)
	if math.abs(held - elapsedMs) > HELD_TOLERANCE_MS then
		held = math.clamp(elapsedMs, 0, fullMs)
	end

	commit(session, held, wantQuick == true, now)
end

local function onCancel(player, seq)
	local session = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) then
		deny(session, "BadArguments")
		return
	end
	if session.state ~= "Charging" or seq ~= session.chargeSeq then
		return
	end
	if session.boost and session.boost.committing then
		return -- too late: the boosted slam is being saved
	end
	cancelCharge(session)
	sendSnapshot(session)
end


local function onDecision(player, catchId, choice, slotIndex)
	local session, now = accept(player)
	if not session then
		return
	end
	if not Profile.isInteger(catchId) or type(choice) ~= "string" or not CHOICES[choice] then
		deny(session, "BadArguments")
		return
	end
	local pending = session.pending
	if session.state ~= "Pending" or not pending or pending.catchId ~= catchId then
		sendSnapshot(session) -- duplicate or late: nothing to pay, just re-sync the client
		return
	end

	if pending.autoDock then
		-- the scripted first catch is always docked, whatever the client asked for
		choice = "Dock"
		slotIndex = pending.autoDock
	elseif choice == "Release" then
		slotIndex = nil
	elseif not isSlotIndex(slotIndex) then
		deny(session, "BadSlot")
		return
	end

	if now < pending.minDecisionAt then
		deny(session, "TooEarly", { catchId = catchId, retryIn = pending.minDecisionAt - now })
		return
	end

	local ok, reason = resolve(session, choice, slotIndex, now, false)
	if not ok then
		refuse(session, reason)
	end
end

-- The old client-timed `Train` remote is RETIRED (phase 8): it is still connected so that an old
-- client does not error, but it grants nothing, changes nothing and answers nothing. A rep is
-- completed only by the gym below, on the server's own clock.
local function onTrain(player, _seq)
	accept(player) -- (counts against the rate limit, nothing else)
end

----------------------------------------------------------------------------------------
-- the gym: the owner's kit (GymSession / GymServer) on the real, session-locked profile
----------------------------------------------------------------------------------------
-- GymServer keeps the live rep timer and the short-lived purchase offer; everything it reads or
-- changes is the player's ONE profile, through `session.gymView` (Profile.gymView: Cash <-> coins,
-- Strength <-> strength, Gym <-> gym). The five callbacks below are what Studio/Integration.md
-- asks for. None of them yields.

-- The GymAction event as GymServer sees it: every inbound verb goes through the player's Store
-- queue first (Store.whenIdle, like every other remote of this game), so a verb that arrives
-- while one of the player's paid transactions is in flight runs right after it, in order.
gymGate = function(remote)
	local gate = { OnServerEvent = {} }
	function gate.OnServerEvent:Connect(handler)
		return remote.OnServerEvent:Connect(function(player, verb, key)
			if type(verb) ~= "string" or #verb > 16 or not sessions[player] then
				return
			end
			if type(key) ~= "string" or #key > 90 then
				key = nil
			end
			Store.whenIdle(player.UserId, function()
				handler(player, verb, key)
			end)
		end)
	end
	function gate:FireClient(player, state)
		remote:FireClient(player, state)
	end
	return gate
end

-- the same view of the loaded, session-locked profile every time, or nil: no session, or one of
-- the player's atomic writes is in flight. Then nothing of the gym runs (the server's own rep
-- timer included): GymServer drops what it held, an unfinished rep or a pending offer grants
-- nothing, and the next verb or tick starts afresh on the saved profile.
function gymHost.profile(player)
	local session = sessions[player]
	if not session then
		return nil
	end
	if Store.held(player.UserId) then
		return nil
	end
	return session.gymView
end

-- alive, at the pull-up station of the plot (the distance rule the old Train handler used), not
-- busy with a slam, an undecided catch or a purchase, and past the tutorial (the first catch docked)
function gymHost.canUse(player, _view)
	local session = sessions[player]
	if not session or session.state ~= "Idle" or session.pending ~= nil or session.buying then
		return false
	end
	if session.profile.firstDockDone ~= true then
		return false
	end
	local root = livingRoot(player)
	return root ~= nil and isNear(root, L.training, L.trainRadius)
end

-- the income earned so far, settled once at the current rate on the game's own clock (the same
-- settlement every shop uses; a second call for the same instant adds nothing)
function gymHost.settle(player, _view, _now)
	local session = sessions[player]
	if session then
		Profile.accrue(session.profile, clock())
	end
end

-- 2 with the `strong` pass, else 1 (GymServer asks right before every step: the Strength at that
-- moment is remembered, so `changed` knows what the step added)
function gymHost.workout(player, _view)
	local session = sessions[player]
	if not session then
		return 1
	end
	session.gymBefore = session.profile.strength
	return Profile.workout(session.profile) == 2 and 2 or 1
end

-- GymServer reports a committed change. The profile needs no "dirty" mark: the Store saves the
-- live profile itself (autosave, leave, shutdown) and wallet and gym are one document.
--   "Rep"       one completed rep: pier dial / sign, Notice "Trained", "LevelUp" when the SLAM bar
--               tier rose, "GymLevel" when the shown training level rose, then a Snapshot.
--               The pull-up bar on the plot is NOT touched: only a purchase changes it.
--   "Purchase"  the next bar was bought (debit and bar already together on the live profile): a
--               profile backed by the data store is saved at once through Store.atomic (the
--               durable path: one write carries the debit and the new bar; if it fails the live
--               profile still holds both and the next save carries them), Notice "Bought"
--               { kind = "bar", name, id, price }, a Snapshot, and the plot shows the new bar.
function gymHost.changed(player, _view, event)
	local session = sessions[player]
	if not session then
		return
	end
	local profile = session.profile
	local gym = Profile.gymInfo(profile)
	if event == "Rep" then
		local before = session.gymBefore
		if not Profile.isInteger(before) or before > profile.strength then
			before = profile.strength
		end
		local gain = profile.strength - before
		local landing, rawDepth = Profile.reach(profile)
		local slam = Profile.slamLevel(profile.strength)
		local gymLevelBefore = session.gymLevel or gym.level
		session.gymLevel = gym.level
		refreshProgress(session)
		send("Notice", player, "Trained", {
			strength = profile.strength,
			depth = landing, -- the landing depth: 2 x Strength (at least 10 m)
			rawDepth = rawDepth, -- 2 x Strength
			gain = gain, -- Strength this rep gave (the owned bar, x2 with `strong`)
			xp = gym.xp, -- XP inside the training level after the rep
			needed = gym.needed, -- XP the training level needs
			xpGain = gym.xpGain, -- XP a rep gives (the owned bar, x2 with `strong`)
			level = gym.level, -- the shown training level after the rep (no upper end)
			gymLevelUp = gym.level > gymLevelBefore, -- a "GymLevel" Notice follows
			station = gym.barId, -- the PURCHASED bar (a rep never changes it)
			rig = gym.barId, -- old name of `station`
			slamLevel = slam, -- slam bar tier after the rep (cosmetic, by Strength)
			levelUp = slam > Profile.slamLevel(before), -- a "LevelUp" Notice (a new slam bar) follows
		})
		announceLevel(session, Profile.slamLevel(before))
		if gym.level > gymLevelBefore then
			send("Notice", player, "GymLevel", { level = gym.level, from = gymLevelBefore })
		end
		sendSnapshot(session)
	elseif event == "Purchase" then
		local bar = Profile.stationAt(gym.barId)
		local userId = player.UserId
		local info = Store.started and Store.info(userId) or nil
		if info and info.saved == true then
			task.spawn(function()
				local saved = Store.atomic(userId, function(draft)
					return draft -- the live profile as it is: the debit and the new bar in one write
				end)
				if saved == nil and sessions[player] == session then
					warn("[LiftService] the save right after a pull-up bar purchase did not land; the next save carries it")
				end
			end)
		end
		if isOwner(session) then
			pierCall("setRigTier", gym.barId) -- the plot shows the purchased bar
			showProgress(profile)
		end
		sendSnapshot(session)
		send("Notice", player, "Bought", { kind = "bar", name = bar.name, id = gym.barId, price = bar.price })
	end
end

----------------------------------------------------------------------------------------
-- Robux items: prices, eligibility, offers, prompts, the one receipt handler, game passes
----------------------------------------------------------------------------------------

-- the current Robux price of a developer product ("product") or game pass ("pass"). Yields when
-- the cached value is older than PRICE_REFRESH. nil when Roblox does not answer.
local function fetchPrice(kind, id)
	local key = kind .. ":" .. tostring(id)
	local cached = prices[key]
	if cached and clock() - cached.at < (cached.price and PRICE_REFRESH or 30) then
		return cached.price or nil
	end
	local infoType = kind == "pass" and Enum.InfoType.GamePass or Enum.InfoType.Product
	local ok, info = pcall(MarketplaceService.GetProductInfoAsync, MarketplaceService, id, infoType)
	local price = nil
	if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
		price = info.PriceInRobux
	end
	if price == nil and cached and cached.price then
		price = cached.price -- keep the last good answer
	end
	prices[key] = { price = price or false, at = clock() }
	return price
end

-- Ask the policy service whether this player may be offered paid random items (LuckyShopServer
-- fails closed) and keep the answer for the snapshot. Yields. Returns the answer.
local function refreshEligible(session)
	local player = session.player
	local ok, eligible = pcall(shop.Eligible, shop, player)
	eligible = ok and eligible == true
	session.eligibleAt = clock()
	if sessions[player] ~= session then
		return eligible
	end
	if session.eligible ~= eligible then
		session.eligible = eligible
		sendSnapshot(session)
	end
	return eligible
end

-- Shop "offer", key -> ShopOffer(key, offer | nil). Yields (policy, price).
-- Paid-random products: what LuckyShopServer:Offer returns ({ productId, count, kind, perOpen } or
-- { productId, count, kind, stage, regular, perfect, boosted }) plus key, configured, price,
-- targetRobux and, for slams, zone = { index, id, name, depth }, charges and luck (Profile.luck).
-- Every pool is { outcomes = { { id, name, tier, tierIndex, weight, percent } x 6 }, total, multiplier }.
-- Passes: { key, kind = "pass", productId, count = 1, configured, name, price, targetRobux, owned }.
-- Cash packs: { key, kind = "cash", productId, count = 1, configured, coins, price, targetRobux }.
-- nil = unavailable (not configured, not eligible, or this profile cannot take a paid grant).
local function sendOffer(session, key)
	local player = session.player
	if type(key) ~= "string" or #key > 40 then
		refuse(session, "BadArguments")
		return
	end
	if session.offerBusy[key] then
		return -- the answer to the first request is on its way
	end
	session.offerBusy[key] = true

	local profile = session.profile
	local canGrant = Store.canGrant(player.UserId)
	local offer = nil
	local spec = LuckyProducts[key]
	local pass = PASSES[key]
	local pack = PACKS[key]
	if spec then
		if spec.id > 0 and canGrant then
			local stage = Profile.fishing(profile) -- the server's zone, never the client's
			local normalLuck = Profile.normalLuck(profile) -- bait x tide x depth luck of the next lift
			local luck = Profile.luck(profile)
			local charges = Profile.charges(profile)
			local ok, result = pcall(shop.Offer, shop, player, key, stage, normalLuck)
			local eligible = ok and type(result) == "table"
			if eligible then
				offer = result
				offer.key = key
				offer.configured = true
				offer.targetRobux = spec.targetRobux
				offer.price = fetchPrice("product", spec.id)
				if spec.kind == "slam" then
					offer.zone = Profile.zoneAt(stage)
					offer.charges = charges
					offer.luck = luck -- { bait, depth, normal, perfect, boosted }: the luck behind the three tables
				end
			end
			if sessions[player] == session and session.eligible ~= eligible then
				session.eligible = eligible
				session.eligibleAt = clock()
				sendSnapshot(session)
			end
		end
	elseif pass then
		if type(pass.id) == "number" and pass.id > 0 then
			offer = {
				key = key,
				kind = "pass",
				productId = pass.id,
				count = 1,
				configured = true,
				name = pass.name,
				targetRobux = pass.robux,
				owned = Profile.hasPass(profile, key),
				price = fetchPrice("pass", pass.id),
			}
		end
	elseif pack then
		if type(pack.id) == "number" and pack.id > 0 and canGrant then
			offer = {
				key = key,
				kind = "cash",
				productId = pack.id,
				count = 1,
				configured = true,
				coins = pack.coins,
				targetRobux = pack.robux,
				price = fetchPrice("product", pack.id),
			}
		end
	end

	session.offerBusy[key] = nil
	if sessions[player] ~= session then
		return
	end
	send("ShopOffer", player, key, offer)
end

-- Shop "prompt", key: the ONLY way a purchase prompt opens. Checks configuration, that the profile
-- can take the grant, and (paid-random products) the policy again, then asks Roblox to show its
-- own prompt. Nothing is granted here: grants come from processReceipt / the pass-finished event.
local function promptPurchase(session, key)
	local player = session.player
	if type(key) ~= "string" or #key > 40 then
		refuse(session, "BadArguments")
		return
	end
	local nowClock = clock()
	if session.promptAt and nowClock - session.promptAt < 1 then
		return -- one prompt a second is plenty
	end
	session.promptAt = nowClock

	local function unavailable(reason)
		deny(session, reason or "Unavailable", { action = "prompt", key = key })
		sendSnapshot(session)
	end

	local spec = LuckyProducts[key]
	local pass = PASSES[key]
	local pack = PACKS[key]
	if spec then
		if spec.id <= 0 or not Store.canGrant(player.UserId) then
			unavailable()
			return
		end
		if not refreshEligible(session) then -- live policy check right before the prompt
			if sessions[player] == session then
				unavailable()
			end
			return
		end
		if sessions[player] ~= session then
			return
		end
		pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, spec.id)
	elseif pass then
		if type(pass.id) ~= "number" or pass.id <= 0 then
			unavailable()
			return
		end
		if Profile.hasPass(session.profile, key) then
			unavailable("AlreadyOwned")
			return
		end
		pcall(MarketplaceService.PromptGamePassPurchase, MarketplaceService, player, pass.id)
	elseif pack then
		if type(pack.id) ~= "number" or pack.id <= 0 or not Store.canGrant(player.UserId) then
			unavailable()
			return
		end
		pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, pack.id)
	else
		unavailable()
	end
end

-- Tell the player about a grant, once per purchase and only after it is saved. `known` = the
-- profile already had this purchase before this delivery (a repeated receipt): no second notice.
local function notifyGrant(userId, purchaseId, data, known)
	local session = byUserId[userId]
	if not session then
		return
	end
	if known or session.notified[purchaseId] then
		session.notified[purchaseId] = true
		sendSnapshot(session) -- a repeated receipt: just make sure the client is up to date
		return
	end
	session.notified[purchaseId] = true
	updateAttributes(session)
	sendSnapshot(session)
	send("Notice", session.player, "Granted", data)
end

-- a cash pack receipt: coins + the purchase id in one atomic save, idempotent
local function cashReceipt(receiptInfo, key)
	local pending = Enum.ProductPurchaseDecision.NotProcessedYet
	local pack = PACKS[key]
	local userId, purchaseId = receiptInfo.PlayerId, receiptInfo.PurchaseId
	if not Profile.isInteger(userId) or userId <= 0 or type(purchaseId) ~= "string" or #purchaseId == 0 then
		return pending
	end
	if not pack or not BigCash.valid(pack.coins) or pack.coins == "0" then
		return pending -- a pack's grant is a digit string
	end
	if Players:GetPlayerByUserId(userId) == nil or byUserId[userId] == nil then
		return pending -- not here (or still loading): Roblox asks again
	end
	local before = byUserId[userId].profile.cashReceipts
	local known = type(before) == "table" and before[purchaseId] ~= nil
	local saved = Store.atomic(userId, function(draft)
		local ok = Profile.grantCash(draft, purchaseId, key, pack.id, pack.coins)
		if not ok then
			return nil
		end
		return draft
	end)
	local record = saved and type(saved.cashReceipts) == "table" and saved.cashReceipts[purchaseId] or nil
	if type(record) ~= "table" or record.productId ~= pack.id then
		return pending
	end
	notifyGrant(userId, purchaseId, { kind = "cash", key = key, count = 1, coins = record.coins }, known)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- THE ProcessReceipt of this game. Player and purchase come from Roblox only.
--   1. the six paid-random products -> LuckyShopServer:Receipt (policy, roll, atomic save)
--   2. cash packs -> cashReceipt
--   3. anything else -> NotProcessedYet (never acknowledged blindly)
local function processReceipt(receiptInfo)
	local pending = Enum.ProductPurchaseDecision.NotProcessedYet
	if type(receiptInfo) ~= "table" or not shop then
		return pending -- malformed, or the game has not started yet: Roblox delivers it again
	end
	-- was this purchase already in the profile before this delivery? (then: no second notice)
	local known = false
	local holder = byUserId[receiptInfo.PlayerId]
	if holder and type(receiptInfo.PurchaseId) == "string" then
		local bucket = holder.profile.LuckyShop
		known = type(bucket) == "table" and type(bucket.receipts) == "table" and bucket.receipts[receiptInfo.PurchaseId] ~= nil
	end
	local ok, decision, record = pcall(shop.Receipt, shop, receiptInfo)
	if not ok then
		warn("[LiftService] Lucky Shop receipt handler failed: " .. tostring(decision))
		return pending
	end
	if decision ~= nil then
		if decision == Enum.ProductPurchaseDecision.PurchaseGranted and type(record) == "table" then
			local spec = LuckyProducts[record.key]
			local session = byUserId[receiptInfo.PlayerId]
			notifyGrant(receiptInfo.PlayerId, receiptInfo.PurchaseId, {
				kind = spec and spec.kind or "slam",
				key = record.key,
				count = spec and spec.count or 1,
				charges = session and Profile.charges(session.profile) or nil,
				results = record.results, -- the saved Mini Buddy ids of a pearl opening ({} for slams)
			}, known)
		else
			warn("[LiftService] a Lucky Shop receipt stays pending (product " .. tostring(receiptInfo.ProductId) .. "); Roblox will deliver it again")
		end
		return decision
	end

	local packKey = packById[receiptInfo.ProductId]
	if packKey then
		local okCash, cashDecision = pcall(cashReceipt, receiptInfo, packKey)
		if not okCash then
			warn("[LiftService] cash pack receipt handler failed: " .. tostring(cashDecision))
			return pending
		end
		if cashDecision ~= Enum.ProductPurchaseDecision.PurchaseGranted then
			warn("[LiftService] a cash pack receipt stays pending (product " .. tostring(receiptInfo.ProductId) .. "); Roblox will deliver it again")
		end
		return cashDecision
	end

	warn("[LiftService] receipt for an unknown product " .. tostring(receiptInfo.ProductId) .. " left pending")
	return pending
end

-- record a pass on the profile (through the gameplay gate) and tell the client
local function applyPass(session, key, owned, granted)
	local player = session.player
	Store.whenIdle(player.UserId, function()
		if sessions[player] ~= session then
			return
		end
		local before = Profile.hasPass(session.profile, key)
		Profile.setPass(session.profile, clock(), key, owned)
		if before ~= owned then
			refreshPier(session) -- more tank slots, fewer reps on the sign
			if isOwner(session) then
				refreshPrompts()
			end
		end
		if before ~= owned or granted then
			sendSnapshot(session)
		end
		if granted then
			send("Notice", player, "Granted", { kind = "pass", key = key, count = 1 })
		end
	end)
end

-- ask Roblox which configured passes the player owns. Yields. A pass toggled with the Studio
-- preview tool is left alone for the session.
local function refreshPasses(session)
	local player = session.player
	for key, pass in pairs(PASSES) do
		if type(pass.id) == "number" and pass.id > 0 and not session.previewPass[key] then
			local ok, owned = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.id)
			if sessions[player] ~= session then
				return
			end
			if ok and type(owned) == "boolean" then
				applyPass(session, key, owned, false)
			end
		end
	end
end

-- Roblox says a pass prompt closed (server event). A purchase turns the pass on at once.
local function onPassPromptFinished(player, passId, wasPurchased)
	local session = sessions[player]
	if not session or wasPurchased ~= true then
		return
	end
	for key, pass in pairs(PASSES) do
		if pass.id == passId and passId > 0 then
			applyPass(session, key, true, true)
		end
	end
end

-- Shop(action, value):
--   "buyBait" index | "equipBait" index (the bait ladder)
--   "buyTrail" id | "equipTrail" id | nil | "equipMini" miniId | nil
--   "buyCosmic" (no value; an optional whole number = the rank meant)
--   "offer" key -> ShopOffer(key, offer | nil) | "prompt" key -> the Roblox purchase prompt
--   "buyChain" | "buyStation" | "buyRig": GONE. A stale client's request is answered with Denied
--   "Gone" and a Snapshot; nothing is read from it, nothing is spent and nothing changes.
local function onShop(player, action, index)
	local session, now = accept(player)
	if not session then
		return
	end
	if type(action) ~= "string" or not SHOP_ACTIONS[action] then
		refuse(session, "BadArguments")
		return
	end
	if GONE_ACTIONS[action] then
		deny(session, "Gone", { action = action })
		sendSnapshot(session)
		return
	end
	if action == "offer" then
		sendOffer(session, index)
		return
	end
	if action == "prompt" then
		promptPurchase(session, index)
		return
	end
	if UPGRADE_ACTIONS[action] then
		if index ~= nil and not Profile.isInteger(index) then
			deny(session, "BadArguments", { action = action })
			sendSnapshot(session)
			return
		end
		buyUpgrade(session, now, action, index)
		return
	end
	if action == "buyBait" or action == "equipBait" then
		if not Profile.isInteger(index) or index < 1 or index > Profile.baitCount() then
			deny(session, "BadIndex", { action = action })
			sendSnapshot(session)
			return
		end
	elseif action == "buyTrail" then
		if type(index) ~= "string" then
			deny(session, "BadArguments", { action = action })
			sendSnapshot(session)
			return
		end
	elseif index ~= nil and type(index) ~= "string" then -- equipTrail / equipMini: an id or nil
		deny(session, "BadArguments", { action = action })
		sendSnapshot(session)
		return
	end
	shopAction(session, now, action, index)
end


-- Zone("set", index | nil): fish an earlier unlocked zone, nil = the deepest one again.
-- Answers with a Snapshot and Notice "Zone" { index, id, name, depth, fishDepth, choice } or "Denied".
local function onZone(player, action, index)
	local session = accept(player)
	if not session then
		return
	end
	if action ~= "set" or (index ~= nil and not Profile.isInteger(index)) then
		refuse(session, "BadArguments")
		return
	end
	if session.state == "Charging" then
		deny(session, "Busy", { action = "zone" }) -- the lift in progress keeps its zone
		sendSnapshot(session)
		return
	end
	local profile = session.profile
	local ok, reason = Profile.setZone(profile, index)
	if not ok then
		deny(session, reason, { action = "zone", index = index })
		sendSnapshot(session)
		return
	end
	local zoneIndex, fishDepth = Profile.fishing(profile)
	local zone = Profile.zoneAt(zoneIndex)
	sendSnapshot(session)
	send("Notice", player, "Zone", {
		index = zone.index,
		id = zone.id,
		name = zone.name,
		depth = zone.depth,
		fishDepth = fishDepth,
		choice = profile.zoneChoice, -- nil = following the deepest zone
	})
end

local function onPin(player, slotIndex, pinned)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSlotIndex(slotIndex) or type(pinned) ~= "boolean" then
		deny(session, "BadArguments")
		return
	end
	local ok, reason = Profile.pin(session.profile, now, slotIndex, pinned)
	if not ok then
		deny(session, reason)
	end
	sendSnapshot(session)
end

local function onSync(player)
	local session = accept(player)
	if not session then
		return
	end
	sendSnapshot(session)
	if session.pending then
		send("Result", player, session.pending)
	end
end

-- Studio only. The remote does not exist on live servers; the handler checks again anyway and
-- refuses everything there.
-- Preview(action, value, extra):
--   "species" id | nil, { size = , mutation = } | nil   the next lift catches this creature (and variant)
--   "strength" n | "reset"
--   "station" n            own the pull-up bar n (clamped 1..15; no cash, Strength and level stay)
--   "gymLevel" n           set the shown training level (1 or more; the XP meter restarts at 0)
--   "coins" n              a number (floored, clamped to 2^53 - 1) or a canonical digit string (exact)
--   "cosmic" n             own Cosmic rank 0..3            ("chain" is ignored: there is no chain)
--   "receipt" key           runs THE receipt handler (LiftService.processReceipt) with a made-up
--                            receipt for the product `key` (pearl_1 .. slam_10, pack1 .. pack4) and a
--                            new PurchaseId every call: the real grant path, no Roblox purchase dialog
--   "pass" key, bool        own / do not own a game pass for this session (Roblox is not asked again)
--   "eligible" bool | nil   override the policy answer for this session (nil = ask Roblox again)
--   "charges" n             set the saved 100x slam charges (0..9999)
local function onPreview(player, action, value, extra)
	if not isStudio then
		return
	end
	local session, now = accept(player)
	if not session then
		return
	end

	if action == "species" then
		if value == nil then
			session.forcedSpecies = nil
			session.forcedVariant = nil
		elseif type(value) == "string" and Config.species[value] then
			session.forcedSpecies = value -- consumed by the next ordinary commit
			session.forcedVariant = nil
			if type(extra) == "table" then
				local size = table.find(Cash.sizes, extra.size) and extra.size or nil
				local mutation = table.find(Cash.mutations, extra.mutation) and extra.mutation or nil
				if size or mutation then
					session.forcedVariant = { size = size, mutation = mutation }
				end
			end
		else
			deny(session, "BadArguments")
		end
	elseif action == "strength" then
		local levelBefore = Profile.slamLevel(session.profile.strength)
		local ok = Profile.setStrength(session.profile, value) -- clamped 0..Profile.MAX_STRENGTH
		if not ok then
			deny(session, "BadArguments")
			return
		end
		refreshProgress(session)
		announceLevel(session, levelBefore) -- a higher level plays the level-up moment
		sendSnapshot(session)
	elseif action == "station" then
		local ok = Profile.setStation(session.profile, value) -- the OWNED pull-up bar, clamped 1..15 (no cash)
		if not ok then
			deny(session, "BadArguments")
			return
		end
		if isOwner(session) then
			showShop(session.profile) -- the bar on the plot follows the owned bar
			showProgress(session.profile)
			refreshPrompts()
		end
		sendSnapshot(session)
	elseif action == "gymLevel" then
		local ok = Profile.setGymLevel(session.profile, value) -- the shown training level, xp 0
		if not ok then
			deny(session, "BadArguments", { action = "gymLevel" })
			return
		end
		session.gymLevel = Profile.gymInfo(session.profile).level -- a preview: no celebration
		sendSnapshot(session)
	elseif action == "coins" then
		local ok = Profile.setCoins(session.profile, now, value) -- a number or a digit string
		if not ok then
			deny(session, "BadArguments")
			return
		end
		sendSnapshot(session)
	elseif action == "chain" then
		return -- ignored: there is no chain to own (reach = 2 x Strength)
	elseif action == "cosmic" then
		local ok = Profile.setCosmic(session.profile, now, value) -- clamped 0..3; settles at the old rate first
		if not ok then
			deny(session, "BadArguments", { action = "cosmic" })
			return
		end
		sendSnapshot(session)
	elseif action == "reset" then
		if session.boost and session.boost.committing then
			deny(session, "Busy", { action = "reset" })
			return
		end
		-- back to a new profile in place (the Store owns the table); purchase history is kept
		Profile.reset(session.profile, now)
		session.state = "Idle"
		session.pending = nil
		session.chargeSeq = nil
		session.boost = nil
		session.forcedSpecies = nil
		session.previewPass = {}
		session.gymLevel = Profile.gymInfo(session.profile).level
		session.attemptId = session.attemptId + 1 -- kills any running timer
		refreshPier(session)
		if isOwner(session) then
			refreshPrompts()
		end
		updateAttributes(session)
		sendSnapshot(session)
		task.spawn(refreshPasses, session) -- the passes Roblox knows about come back
	elseif action == "receipt" then
		local productId = nil
		if type(value) == "string" then
			if LuckyProducts[value] then
				productId = LuckyProducts[value].id
			elseif PACKS[value] then
				productId = PACKS[value].id
			end
		end
		if type(productId) ~= "number" or productId <= 0 then
			deny(session, "BadArguments", { action = "receipt", key = value })
			return
		end
		previewPurchases = previewPurchases + 1
		local receiptInfo = {
			PlayerId = player.UserId,
			ProductId = productId,
			PurchaseId = string.format("studio-%d-%d-%s", os.time(), previewPurchases, HttpService:GenerateGUID(false)),
			CurrencySpent = 0,
			CurrencyType = Enum.CurrencyType.Robux,
			PlaceIdWherePurchased = game.PlaceId,
		}
		-- the real handler: policy, roll, atomic save, Notice "Granted" after the save. Yields.
		local decision = LiftService.processReceipt(receiptInfo)
		if decision ~= Enum.ProductPurchaseDecision.PurchaseGranted and sessions[player] == session then
			deny(session, "ReceiptPending", { action = "receipt", key = value })
			sendSnapshot(session)
		end
	elseif action == "pass" then
		if type(value) ~= "string" or not PASSES[value] or type(extra) ~= "boolean" then
			deny(session, "BadArguments", { action = "pass", key = value })
			return
		end
		session.previewPass[value] = true -- Roblox is not asked about this pass again this session
		applyPass(session, value, extra, extra) -- Notice "Granted" when it is turned on
		sendSnapshot(session)
	elseif action == "eligible" then
		if value ~= nil and type(value) ~= "boolean" then
			deny(session, "BadArguments", { action = "eligible" })
			return
		end
		session.previewEligible = value -- read by policyGate; nil = the real policy again
		refreshEligible(session) -- yields when Roblox is asked
		if sessions[player] == session then
			sendSnapshot(session)
		end
	elseif action == "charges" then
		local ok = Profile.setCharges(session.profile, value) -- clamped 0..9999
		if not ok then
			deny(session, "BadArguments", { action = "charges" })
			return
		end
		sendSnapshot(session)
	else
		deny(session, "BadArguments")
	end
end

----------------------------------------------------------------------------------------
-- players: a session starts when the Store has loaded (or created) the profile
----------------------------------------------------------------------------------------
local function onCharacterAdded(player)
	local session = sessions[player]
	if not session then
		return
	end
	if session.state == "Charging" and not (session.boost and session.boost.committing) then
		cancelCharge(session) -- a respawn abandons the charge; a pending catch is kept
	end
	sendSnapshot(session)
end

-- tell the player that saving is in trouble (once per reason and session)
local function saveWarning(session, reason)
	reason = reason or "NoDataStore"
	if session.warned[reason] then
		return
	end
	session.warned[reason] = true
	send("Notice", session.player, "SaveWarning", { reason = reason })
end

local function onPlayerAdded(player)
	if sessions[player] or loading[player] then
		return
	end
	loading[player] = true
	local userId = player.UserId
	-- load (or create) the profile and take its session lock. Yields; never throws for a missing
	-- or broken data store: the Store then hands out a session-only profile.
	local ok, profile, mode, reason = pcall(Store.load, userId, function()
		return loading[player] == true and player.Parent ~= nil
	end)
	local stillHere = loading[player] == true and player.Parent ~= nil
	loading[player] = nil
	if not ok then
		warn("[LiftService] a profile could not be loaded: " .. tostring(profile))
		return
	end
	if type(profile) ~= "table" then
		return -- the player left while loading
	end
	if not stillHere or sessions[player] then
		if not sessions[player] then
			task.spawn(Store.release, userId)
		end
		return
	end

	local now = clock()
	-- a catch that was committed but never docked or released (the player left, the server
	-- stopped): it goes into the first empty slot, else it is released for coins
	Profile.settlePending(profile, now)

	joinCounter = joinCounter + 1
	local session = {
		player = player,
		profile = profile, -- THE live profile; the Store owns the table (never replace it)
		state = "Idle",
		pending = nil, -- the single committed, unresolved result
		attemptId = 0, -- bumped on every state change; timers compare against it
		lastSeq = -1, -- highest Begin seq seen
		chargeSeq = nil, -- seq of the charge in progress
		beginAt = 0,
		boost = nil, -- { serial, seq, committing }: the charge in progress is a paid 100x slam
		gymView = Profile.gymView(profile), -- the kit's view of THIS profile (Cash / Strength / Gym): one per session
		gymLevel = Profile.gymInfo(profile).level, -- the training level last shown (Notice "GymLevel" when it rises)
		gymBefore = nil, -- Strength just before the gym step in progress (see gymHost.workout)
		forcedSpecies = nil, -- Studio preview
		windowStart = 0,
		windowCount = 0,
		joinIndex = joinCounter,
		connections = {},
		eligible = false, -- last policy answer (paid random items allowed); false until asked
		eligibleAt = now,
		previewEligible = nil, -- Studio preview override of the policy answer
		previewPass = {}, -- [key] = true: set by the Studio preview, Roblox is not asked again
		offerBusy = {}, -- [key] = true while an offer answer is being prepared
		notified = {}, -- [purchaseId] = true: the Granted notice was sent
		warned = {}, -- [reason] = true: the SaveWarning notice was sent
		promptAt = nil,
	}
	sessions[player] = session
	byUserId[userId] = session

	if ownerUserId == nil then
		ownerUserId = userId
		showProfile(session.profile)
		refreshPrompts()
	end

	table.insert(session.connections, player.CharacterAdded:Connect(function()
		Store.whenIdle(userId, function()
			onCharacterAdded(player)
		end)
	end))

	updateAttributes(session)
	sendSnapshot(session)
	if mode ~= "datastore" then
		saveWarning(session, reason) -- this visit is not saved (Studio without API access, load failed)
	end

	-- Roblox is asked in the background; each answer sends a fresh Snapshot when it changes something
	task.spawn(refreshEligible, session)
	task.spawn(refreshPasses, session)
end

local function onPlayerRemoving(player)
	loading[player] = nil -- a load in flight notices and gives its lock back
	local session = sessions[player]
	if not session then
		return
	end
	local userId = player.UserId
	sessions[player] = nil
	if byUserId[userId] == session then
		byUserId[userId] = nil
	end
	session.attemptId = session.attemptId + 1
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end

	-- an undecided catch is settled now (behind any write in flight), then the final save and the
	-- session lock are given back
	Store.whenIdle(userId, function()
		pcall(Profile.settlePending, session.profile, clock())
	end)
	task.spawn(Store.release, userId)

	if ownerUserId == userId then
		-- hand the pier to whoever has been here longest, or clear it
		local heir = nil
		for _, other in pairs(sessions) do
			if heir == nil or other.joinIndex < heir.joinIndex then
				heir = other
			end
		end
		if heir then
			ownerUserId = heir.player.UserId
			showProfile(heir.profile)
		else
			ownerUserId = nil
			showProfile(Profile.new(clock()))
		end
		refreshPrompts()
	end
end

----------------------------------------------------------------------------------------
-- public
----------------------------------------------------------------------------------------

-- What LuckyShopServer asks instead of PolicyService directly: the real policy, except for a
-- Studio session whose answer the preview tool has overridden. Errors pass through (fail closed).
local policyGate = {}
function policyGate:GetPolicyInfoForPlayerAsync(player)
	local session = sessions[player]
	if isStudio and session and session.previewEligible ~= nil then
		return { ArePaidRandomItemsRestricted = session.previewEligible ~= true }
	end
	return PolicyService:GetPolicyInfoForPlayerAsync(player)
end

-- Every remote of a player goes through the Store's gate: while one of that player's atomic
-- writes (a receipt, a paid slam) is in flight the call waits, in arrival order, and runs right
-- after it, so no gameplay change can fall between the transaction's draft and its copy-back.
-- The handler still sees the time the remote arrived (see `accept`).
local function gated(handler)
	return function(player, ...)
		local at = clock()
		local count = select("#", ...)
		local args = { ... }
		Store.whenIdle(player.UserId, function()
			arrival = at
			handler(player, table.unpack(args, 1, count))
		end)
	end
end

local function connect(name, handler)
	local event = events[name]
	if event then
		event.OnServerEvent:Connect(gated(handler))
	else
		warn("[LiftService] missing remote " .. name)
	end
end

-- autosave (also the session-lock heartbeat) and the periodic policy re-check
local function backgroundPass()
	if Store.started then
		Store.autosave()
	end
	local now = clock()
	for _, session in pairs(sessions) do
		if now - (session.eligibleAt or 0) >= ELIGIBLE_REFRESH then
			session.eligibleAt = now
			task.spawn(refreshEligible, session)
		end
	end
end

-- The options LiftService starts the Store with (Bootstrap calls Store.start with them; `start`
-- does it itself when nobody has). `overrides` replaces single entries (tests: their own backend).
function LiftService.storeOptions(overrides)
	local jobId = game.JobId
	if type(jobId) ~= "string" or jobId == "" then
		jobId = "studio-" .. HttpService:GenerateGUID(false) -- Studio has no JobId
	end
	local options = {
		jobId = jobId,
		isStudio = isStudio,
		create = function()
			return Profile.new(clock())
		end,
		restore = function(data)
			return Profile.restore(data, clock())
		end,
		-- saves made before phase 7 (Store version 1: numeric coins) are converted once, on load
		migrations = Profile.migrations,
		reconcile = Profile.reconcile,
		prepare = function(data)
			Profile.accrue(data, clock()) -- settle the income earned so far before every write
		end,
		measure = function(doc)
			return #HttpService:JSONEncode(doc)
		end,
		onWarning = function(userId, reason)
			local session = byUserId[userId]
			if session then
				saveWarning(session, reason)
				sendSnapshot(session)
			end
		end,
		onReconciled = function(userId)
			-- a paid write that landed without its answer was folded back in: show it
			local session = byUserId[userId]
			if session then
				updateAttributes(session)
				sendSnapshot(session)
			end
		end,
	}
	local backend = nil
	if not (type(overrides) == "table" and overrides.backend ~= nil) then
		backend = Store.dataStoreBackend() -- nil when DataStoreService cannot be used at all
	end
	options.backend = backend
	if type(overrides) == "table" then
		for key, value in pairs(overrides) do
			if key == "backend" and value == false then
				options.backend = nil -- tests: force the session-only fallback
			else
				options[key] = value
			end
		end
	end
	return options
end

-- The game calls start() without arguments. Tests pass stand-ins:
-- options = { players, marketplace, policy, remotes, clock, rng, variantRng (sizes and mutations),
-- isStudio, store (Store option overrides), noPier, noLoops }.
function LiftService.start(options)
	if started then
		return
	end
	started = true
	running = true
	if type(options) ~= "table" then
		options = {}
	end
	Players = options.players or Players
	MarketplaceService = options.marketplace or MarketplaceService
	PolicyService = options.policy or PolicyService
	Remotes = options.remotes or Remotes
	clock = options.clock or clock
	rng = options.rng or rng
	variantRng = options.variantRng or variantRng
	if options.isStudio ~= nil then
		isStudio = options.isStudio == true
	end

	-- persistence first (Bootstrap normally started it already), then the Lucky Shop on top of it
	if not Store.started then
		Store.start(LiftService.storeOptions(options.store))
	end
	shop = LuckyShopServer.new(adapter, LuckyProducts)
	shop.players = Players
	shop.policy = policyGate
	if options.rng then
		shop.rng = options.rng
	end

	Remotes.setup()
	for _, name in ipairs(Remotes.names) do
		events[name] = Remotes.get(name)
	end

	if not options.noPier then
		local ok, module = pcall(function()
			return require(script.Parent.PierBuilder)
		end)
		if ok and type(module) == "table" then
			PierBuilder = module
		else
			warn("[LiftService] PierBuilder unavailable, running without pier visuals: " .. tostring(module))
		end
	end

	connect("Begin", onBegin)
	connect("Release", onRelease)
	connect("Cancel", onCancel)
	connect("Decision", onDecision)
	connect("Train", onTrain) -- retired: it grants nothing (see onTrain)
	connect("Pin", onPin)
	connect("Sync", onSync)
	connect("Shop", onShop)
	connect("Zone", onZone)

	-- The gym (the owner's Gym-Fix kit): GymServer is bound ONCE to the `GymAction` event (created
	-- by Remotes.setup directly under ReplicatedStorage) with the adapter `gymHost`, through the
	-- gate that queues every inbound verb behind the player's Store queue. It is the only thing
	-- that completes a rep or sells a pull-up bar.
	local gymRemote = type(Remotes.gym) == "function" and Remotes.gym() or nil
	if gymRemote then
		local ok, result = pcall(GymServer.bind, gymGate(gymRemote), gymHost)
		if ok then
			gymShutdown = result
		else
			warn("[LiftService] the gym could not be bound: " .. tostring(result))
		end
	else
		warn("[LiftService] missing remote GymAction")
	end

	if isStudio then
		local preview = Remotes.find("Preview")
		if preview then
			preview.OnServerEvent:Connect(gated(onPreview))
		end
	end

	-- Studio: the Cosmic rank play-test toggle is the attribute `CosmicRanks` on the Ocean folder
	-- (Config.cosmicTest reads it). When it is flipped, everybody gets a fresh Snapshot at once.
	-- (Income earned since the last settlement is then counted at the new rate: a test switch, not
	-- a purchase.)
	if isStudio then
		pcall(function()
			Ocean:GetAttributeChangedSignal("CosmicRanks"):Connect(function()
				for _, session in pairs(sessions) do
					refreshPier(session)
					sendSnapshot(session)
				end
			end)
		end)
	end

	-- a pass bought in the experience counts at once (the server event, never a client message)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPassPromptFinished)

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(onPlayerAdded, player)
	end

	if options.noLoops then
		return
	end

	-- the shop stall and the upgrade post are built by PierBuilder and can be rebuilt at any time
	-- (a new station level, a re-run of build()): keep looking for them and keep the prompts alive
	task.spawn(function()
		while running do
			refreshPrompts()
			task.wait(PROMPT_REFRESH)
		end
	end)

	-- autosave / lock heartbeat / policy re-check
	task.spawn(function()
		while running do
			task.wait(BACKGROUND_STEP)
			if not running then
				break
			end
			local ok, err = pcall(backgroundPass)
			if not ok then
				warn("[LiftService] background pass failed: " .. tostring(err))
			end
		end
	end)
end

-- THE receipt handler of the game. Bootstrap assigns it to MarketplaceService.ProcessReceipt
-- (the only assignment in the whole game). Returns an Enum.ProductPurchaseDecision. Yields.
function LiftService.processReceipt(receiptInfo)
	local ok, decision = pcall(processReceipt, receiptInfo)
	if not ok then
		warn("[LiftService] the receipt handler failed: " .. tostring(decision))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if decision ~= Enum.ProductPurchaseDecision.PurchaseGranted then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return decision
end

-- Server shutdown (Bootstrap binds it with game:BindToClose): every undecided catch is settled,
-- every profile gets its final save and its session lock back. Yields up to `timeout` seconds.
function LiftService.shutdown(timeout)
	running = false
	for _, session in pairs(sessions) do
		Store.whenIdle(session.player.UserId, function()
			pcall(Profile.settlePending, session.profile, clock())
		end)
	end
	if Store.started then
		return Store.closeAll(timeout or 25)
	end
	return true
end

-- tests: one autosave / policy pass right now
function LiftService.backgroundPass()
	backgroundPass()
end

-- tests: end the background loops and forget every session (nothing is saved)
function LiftService.stop()
	running = false
	if gymShutdown then
		pcall(gymShutdown) -- the kit's GymServer lets go of the event, the heartbeat and its sessions
		gymShutdown = nil
	end
	for player, session in pairs(sessions) do
		session.attemptId = session.attemptId + 1
		sessions[player] = nil
	end
	for userId in pairs(byUserId) do
		byUserId[userId] = nil
	end
end

-- tests / debug
function LiftService.getProfile(player)
	local session = sessions[player]
	if session then
		return session.profile
	end
	return nil
end

function LiftService.getSession(player)
	return sessions[player]
end

return LiftService
