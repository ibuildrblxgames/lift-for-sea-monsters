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
-- Shop: the `Shop` remote ends in `shopAction` (trails, Mini Buddies), `buyUpgrade` (Cosmic ranks,
-- the Aurora Pearl) or the Bait Shop handlers (phase 9), which let Profile / BaitService decide.
-- Buying is allowed while Idle or Pending, never while Charging.
--
-- Phase 3 progression (Catalog data through Config.levels / Config.tuning.zones; see phase 8 below
-- for what changed since):
--   * Strength only comes from completed pull-up reps (see the gym, phase 8).
--   * The slam bar tier follows Strength by itself (Catalog.levelForStrength). When it rises the
--     player gets Notice "LevelUp" and the pier is told through PierBuilder.setSlamLevel(level).
--   * A lift fishes the deepest zone its depth reaches, or an earlier unlocked zone picked with the
--     `Zone` remote ("set", index | nil). Commit rolls among that zone's six creatures.

-- Phase 12 (the owner's Ocean-Economy kit, kit path 4): ONE EARNINGS ROLL PER FISH.
--   * Where a catch's size and mutation are rolled (commit, commitBoosted, commitBaited) ONE more
--     server ticket 1..10000 is drawn (drawYieldTicket: its own stream `yieldRng`) and the catch is
--     stamped once through Cash.stampNew (= Income.stampNew, the only place a new catch gets a
--     `yieldPct`) together with `catchMeters`, the validated landing of this lift
--     (Cash.catchMeters: min(dive depth, 2 x the Strength the lift started with), Strength.landing,
--     inside the caught creature's biome, else nil). A 100x slam is stamped inside its transaction
--     (adapter.applyCatch, from the ticket saved on the attempt), a baited slam by BaitService from
--     the attempt (acceptedAttempt carries size, mutation, ticket, uid, landing; applyCatch persists
--     exactly the result): a retry never rolls again. The scripted first catch is
--     CatchMath.firstKoi (Standard / Natural, catchMeters 0, the ordinary yield roll).
--   * `profile.pendingCatch`, the Result, the tank slot and every Notice carry yieldPct /
--     catchMeters; rate and payout are read from that record (Profile.rateOf / releaseValue).
--   * The odds payloads carry `specimen` (Profile.specimenInfo = Income.disclosure): the snapshot,
--     a bait quote (and its token pins the depth factor and the Cosmic multiplier) and a 100x slam
--     offer. Studio preview "yieldTicket" n | nil fixes the ticket of the next catch, once.

-- Phase 5 (Lucky Shop, luck system, saving):
--   * Profiles are durable: Store loads them on join (session lock), autosaves, saves on leave and
--     on shutdown. Every remote handler and timer of a player runs through Store.whenIdle, so
--     nothing touches a profile while one of its atomic writes (a receipt, a paid slam) is in flight.
--   * Luck, one formula (LuckyOdds; CatchMath wraps it): see phase 9 below. A paid 100x Luck Slam
--     (Begin with { boosted = true }) rolls at exactly 100 and is committed by
--     LuckyShopServer:CommitSlam: catch + one-charge debit in ONE atomic save, no ordinary roll.
--     Ordinary and auto lifts never touch a charge.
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
--     is completed on the server's clock; the old `Train` remote grants nothing.
--     (Phase 10b: training is AUTOMATIC. One GymAction "Start", then a rep every 0.6 s until Stop /
--     away / a lift / a pending catch; the verb "Bonus" claims the server's x2 XP offer with its
--     single-use token. The per-rep Snapshot is sent at most every GYM_SNAPSHOT_EVERY seconds,
--     at once on a level-up, a new slam bar or a new zone, and when training ends.)
--   * PierBuilder.setRigTier(barId) is called when a profile is shown and on a committed
--     purchase only; the slam bar's look follows Strength (setSlamLevel).

-- Phase 9 (the owner's Bait-Market kit: the Bait Shop, Royal Feast, the kit's luck formula):
--   * LUCK: a manual slam rolls at L = (base + food bonus) x (1.5 on a Perfect) x (2 with Royal
--     Feast); base = 2, or 5 with the Aurora Pearl (Shop "buyAurora", $500 once). Depth adds no
--     luck. An AUTO lift (Begin with { auto = true }) rolls at base + food bonus (phase 16, see
--     below): never Feast, never Perfect. A paid 100x slam is exactly 100 and bypasses and
--     preserves everything.
--     The roll and every percentage come from one pool: LuckyOdds.Bait / LuckyOdds.Slam.
--   * FOOD: 12 foods (BaitCatalog), 5 portions a pack, unlocked for good by a CONFIRMED landing at
--     their depth (`bestLanded`). Shop "baitQuote" id -> BaitOffer(id, quote) with a short-lived
--     token that pins the item, its exact price, the loadout and the odds context; "baitBuy"
--     { id, key } buys with that token (BaitService:Buy: exact debit and +5 portions in one
--     transaction; an empty chain takes the food); "baitEquip" id | false; "feastSet" bool.
--   * ONE PORTION PER COMMITTED BAITED CATCH (a manual slam, or since phase 16 an AUTO lift), in
--     the same transaction as the catch (BaitService:CommitBait through `commitBaited`): never on
--     a cancel, a timer or a 100x slam, never twice for a repeated message; the fifth clears the
--     selection.
--   * ELIGIBILITY: food and Feast are paid-odds items (cash can be bought with Robux). The policy
--     check (paid random items, failing closed) gates buying AND using them. A player who is not
--     eligible keeps the stock, can always remove the food, and slams as on a bare chain for free.
--   * ROYAL FEAST: ownership only from MarketplaceService:UserOwnsGamePassAsync(RoyalFeast.passId),
--     only when that id is > 0 (it is 0: the owner fills it in). The switch is a saved preference
--     that proves nothing. Offer / prompt reuse the pass path with the key "feast" (configured =
--     false while the id is 0). No client message and no prompt result grants anything.
--   * Studio preview: "feastOwned" bool | nil, "landed" metres, "stock" { id, n }, "aurora" bool.

-- Phase 10 (carrying the catch, selling from the tank; all additive, old clients keep working):
--   * Decision(catchId, "Carry"): the catch STAYS pending (no lift, no training meanwhile) and its
--     deadline moves to Config.tuning.timing.carryTimeout (180 s) from that moment. Every deadline
--     timer carries the number it was armed with (`armDecision`): only the last one armed for the
--     catch may resolve it, so the first 45 s timer does nothing once the catch is carried. The
--     pending Result gains `carrying`, `carryUntil` (server clock) and `carryLeft` (seconds left,
--     refreshed with every Snapshot). Notice "Carrying" { catchId, seconds }. Dock / Swap / Replace
--     / Release then work as usual; the deadline resolves as always (a free slot, else released);
--     leaving settles it like any pending catch. A second Carry changes nothing.
--   * Decision(catchId, "Replace", slot [, uid]): Profile.replace sells the creature in that slot
--     (the Release payout; a pinned one is refused) and docks the catch there in ONE step. Notice
--     "Swapped" with `sold`. "Swap" is unchanged (the replaced creature is gone, no cash).
--   * Tank("sell", { slot, uid }): Profile.sell, while Idle or Pending, never while Charging. Notice
--     "Sold", then a Snapshot. snapshot.slots[i] carries `uid` and `sell`.
--   * The server builds no world ProximityPrompt (the dead prompt code of phase 9 is gone): the
--     stall and the pull-up bar are opened by the client from walk-on pads.
--   * Studio preview: "fill" species id | nil, { size, mutation } | nil; "carryTimeout" seconds | nil.

-- Phase 16 (the owner's decisions "AUTO uses my bait" and "the odds of the exact fish"):
--   * AUTO USES THE EQUIPPED BAIT. An AUTO lift (Begin with { auto = true }) with a stocked food on
--     the chain is pinned at Begin exactly like a manual baited slam (`session.baitRun`, with
--     `auto = true` and never Feast) and committed by the same BaitService:CommitBait: one
--     portion in the same transaction as the catch, the same durable serial, the same retry and
--     reconcile rules, the fifth portion clears the selection. It rolls at L = base + food bonus:
--     AUTO has no timing, so never the Perfect x1.5, and Royal Feast stays manual-only. The Result
--     carries `baitId` / `portionsLeft` with `auto = true`. With nothing equipped, no stock, or a
--     player who may not use paid-odds items, an AUTO lift is the plain base-luck lift it always
--     was (`commit`). The 100x slam (exactly 100, no portion) and the scripted first catch (never
--     food) are unchanged. `snapshot.luck.auto` = base + bonus (Profile.luck).
--   * THE ODDS OF THE EXACT SPECIMEN. Result.oddsN / oddsText / oddsParts (CatchMath.specimenOdds):
--     species share in the pool that was rolled x chance of its size x chance of its mutation x
--     chance of its earnings roll, from the very weights the server rolls with. A roll that did
--     not happen is left out (the scripted first catch: species share x earnings roll); a creature
--     that is not in the rolled pool (a Studio override from another zone) gets no figure.
--     `oneIn` / `chance` / `percent` are still the rarity's own odds. Presentation only.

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
local BaitService = require(script.Parent.BaitService) -- the owner's Bait-Market kit (with BaitCatalog and RoyalFeast beside it)
local RoyalFeast = require(script.Parent.RoyalFeast) -- the Royal Feast pass: passId 0 until the owner sets it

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
local CHOICES = { Dock = true, Swap = true, Release = true, Carry = true, Replace = true }
local SHOP_ACTIONS = {
	buyBait = true, -- gone (see GONE_ACTIONS): still recognised so a stale client gets its answer
	equipBait = true, -- gone
	buyRig = true, -- gone
	buyStation = true, -- gone
	buyTrail = true,
	equipTrail = true,
	equipMini = true,
	offer = true,
	prompt = true,
	buyChain = true, -- gone
	buyCosmic = true,
	buyAurora = true, -- the Aurora Pearl
	baitQuote = true, -- the Bait Shop (phase 9)
	baitBuy = true,
	baitEquip = true,
	feastSet = true,
}
local UPGRADE_ACTIONS = { buyCosmic = true, buyAurora = true } -- one idempotent transaction each
-- routes that do not exist any more: Denied "Gone", nothing read, nothing spent, nothing changed
-- (chain reach is never sold; a pull-up bar is bought only through the gym's Quote -> Buy(token);
-- the old 5-rung bait ladder is gone: food is bought in packs through "baitQuote" / "baitBuy")
local GONE_ACTIONS = { buyChain = true, buyStation = true, buyRig = true, buyBait = true, equipBait = true }
local FEAST_KEY = RoyalFeast.key -- "feast": the key of Royal Feast on the pass offer / prompt path
local QUOTE_SECONDS = (type(T.bait) == "table" and tonumber(T.bait.quoteSeconds)) or 20 -- life of a Bait Shop quote token
local PREVIEW_MAX_CHARGES = 9999
local MAX_SLOT_INDEX = 64 -- loose bound for remote arguments; Profile checks the real capacity
local PRICE_REFRESH = 300 -- seconds a fetched Robux price is kept
local BACKGROUND_STEP = 10 -- seconds between autosave / eligibility passes
local ELIGIBLE_REFRESH = 120 -- seconds between policy re-checks of a player
local PIER_REFRESH = 2 -- seconds between checks that the pier model is still the one the owner's things were drawn on

local isStudio = RunService:IsStudio()
local rng = Random.new()
local variantRng = Random.new() -- sizes and mutations: their own stream, independent of the catch roll
local yieldRng = Random.new() -- (phase 12) the earnings roll of a catch: one ticket 1..10000, its own stream
local gymRng = Random.new() -- when the next x2 XP bonus is offered at the pull-up bar: its own stream
local clock = os.clock -- the monotonic server clock every handler reads (tests supply their own)
local running = false -- the background loops run while this is true (LiftService.stop ends them)

local sessions = {} -- [Player] = session
local byUserId = {} -- [UserId] = session
local loading = {} -- [Player] = true while the profile is being loaded
local events = {} -- [name] = RemoteEvent
local shop = nil -- the LuckyShopServer object (created in start)
local bait = nil -- the BaitService object (created in start)
local refreshEligible, refreshFeast -- defined with the Robux items below (the lift code refers to them)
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
local lastPier = nil -- the Pier1 model the owner's things were last drawn on
local carryOverride = nil -- Studio preview "carryTimeout": this server's carry deadline in seconds (nil = Config.tuning.timing.carryTimeout)
local gymHost = {} -- the adapter the kit's GymServer is bound with (see "the gym" below)
local GYM_SNAPSHOT_EVERY = 1.5 -- seconds: automatic reps come every 0.6 s; the full Snapshot keeps the old pace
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
	local pending = session.pending
	if pending and pending.carrying then
		pending.carryLeft = math.max(0, pending.carryUntil - clock()) -- seconds left of the carry deadline
	end
	local snapshot = Profile.snapshot(session.profile, clock(), {
		state = session.state,
		pending = session.pending,
		studio = isStudio,
		-- paid random items: the policy check passed AND this profile can take a paid grant
		eligible = session.eligible == true and Store.started and Store.canGrant(userId) == true,
		products = productTable(session.profile),
		-- the Bait Shop: the policy answer alone gates food and Feast (cash food needs no paid grant)
		baitEligible = session.eligible == true,
		feastOwned = session.feastOwned == true,
		feastConfigured = bait ~= nil and bait:Configured() == true,
		feastRobux = bait ~= nil and bait.feast.targetRobux or nil,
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

-- the bait stall's shelf (PierBuilder.setBait(index, unlocked)): the food on the chain by its
-- catalogue index (0 = a bare chain) and how many foods are unlocked (the others are dimmed)
local function showBait(profile)
	pierCall("setBait", Profile.baitIndex(profile), Profile.foodsUnlocked(profile))
end

-- the PURCHASED pull-up bar on the plot and the bait on the shop shelf. Called when a profile is
-- shown (load, hand-over of the pier, reset) and from the Studio preview; a purchase calls
-- setRigTier itself. Strength, XP, the training level and cash never get here.
local function showShop(profile)
	pierCall("setRigTier", Profile.stationInfo(profile).level)
	showBait(profile) -- the equipped food's catalogue index, 0 = bare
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
-- shop (the Shop remote ends up here; the server builds no world prompt)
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

-- (phase 10: no world prompt is built by the server any more; see refreshPrompts below)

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
				wanted = nil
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
	local aurora = action == "buyAurora" -- the Aurora Pearl: the same single transaction, its own rule
	local buy = aurora and Profile.buyAurora or Profile.buyCosmic

	local function refused(reason)
		local denied = { action = action }
		local nextStep = Profile.cosmicInfo(profile).next
		if aurora then
			nextStep = nil
			local price = Profile.auroraInfo(profile).price
			denied.price = price
			if reason == "NotEnoughCoins" and BigCash.compare(price, profile.coins) > 0 then
				denied.missing = BigCash.sub(price, profile.coins)
			end
		end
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
	if aurora then
		target = nil
	elseif target == nil then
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
	if aurora then
		send("Notice", player, "Bought", { kind = "aurora", name = bought.name, price = bought.price, base = bought.base })
		return true
	end
	send("Notice", player, "Bought", {
		kind = "cosmic",
		name = bought.name,
		stage = bought.stage,
		multiplier = bought.multiplier,
		price = bought.price,
	})
	return true
end

-- (phase 10) The server builds NO world ProximityPrompt: the bait stall and the pull-up bar are
-- opened by the client from walk-on pads (PierBuilder's parts tagged OceanPad). What is left here
-- only notices a rebuilt pier (PierBuilder.build() ran again) and draws the owner's things on it.
local function watchPier()
	local pier = findPier()
	if pier and pier ~= lastPier then
		if lastPier ~= nil then
			local owner = ownerSession()
			if owner then
				showProfile(owner.profile)
			else
				showProfile(Profile.new(clock()))
			end
		end
		lastPier = pier
	end
end

-- Called after every change of the pier's owner or of what the stall shows, and every PIER_REFRESH
-- seconds. Never throws. (The name is from the time this also kept two world prompts alive.)
refreshPrompts = function()
	local ok, err = pcall(watchPier)
	if not ok then
		warn("[LiftService] the pier watch failed: " .. tostring(err))
	end
end

----------------------------------------------------------------------------------------
-- state machine
----------------------------------------------------------------------------------------
local function cancelCharge(session)
	session.state = "Idle"
	session.chargeSeq = nil
	session.boost = nil -- a boosted attempt that is not committed costs nothing
	session.baitRun = nil -- nor does a baited one: a cancel never spends a portion
	session.auto = nil
	session.attemptId = session.attemptId + 1
end

-- Pending -> Idle. Applies the choice to the profile exactly once, then visuals, Snapshot, Notice.
-- Returns ok, reason. On failure nothing changed and the catch is still pending.
local function resolve(session, choice, slotIndex, now, auto, expectUid)
	local pending = session.pending
	if not pending then
		return false, "NoPending"
	end
	local profile = session.profile
	local kind, data

	-- the specimen: its size, mutation and uid were fixed when it was caught (the Result carries them)
	local saved = profile.pendingCatch
	local specimen = { size = pending.size, mutation = pending.mutation, uid = pending.uid, paid = type(saved) == "table" and saved.paid == true }
	-- (phase 12) its earnings roll and its landing: the COMMITTED record's, exactly as saved
	local committed = (type(saved) == "table" and saved.uid == pending.uid) and saved or pending
	specimen.yieldPct, specimen.catchMeters = committed.yieldPct, committed.catchMeters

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
	elseif choice == "Replace" then
		-- sell the creature in that slot (the Release payout) and dock the catch there, in one step
		local ok, reason, info = Profile.replace(profile, now, slotIndex, pending.speciesId, specimen, expectUid)
		if not ok then
			return false, reason
		end
		kind = "Swapped"
		data = {
			slot = slotIndex,
			speciesId = pending.speciesId,
			oldSpeciesId = info.oldSpeciesId,
			rate = info.newRate, -- as "Swap": the new creature's rate, the sold one's, the change of the tank rate
			oldRate = info.oldRate,
			gain = info.gain,
			loss = info.loss,
			sold = info.sold, -- the payout for the creature that was in the slot, a digit string
			replaced = true,
			oldName = info.oldName,
			oldUid = info.oldUid,
			oldTier = info.oldTier,
			oldSize = info.oldSize,
			oldMutation = info.oldMutation,
		}
		if type(session.sold) == "table" then
			session.sold[info.oldUid] = true
		end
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
	data.yieldPct = specimen.yieldPct -- (phase 12) the copy's saved earnings roll and landing
	data.catchMeters = specimen.catchMeters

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
			normalLuck = Profile.baseLuck(draft), -- (not what is rolled: a paid slam is exactly 100)
			startStrength = draft.strength, -- (phase 12) the Strength this lift starts with: its landing is validated against 2 x this
		}
	end

	-- the catch of a boosted slam, on the draft: counted in the journal and left as the pending
	-- catch (the Dock / Release decision follows as for any lift; if it never comes the catch is
	-- settled by Profile.settlePending). Saved in the same write as the one-charge debit.
	function adapter.applyCatch(draft, attempt, result)
		if not Config.species[result.id] or draft.pendingCatch ~= nil then
			return false
		end
		-- size, mutation and the yield ticket were rolled once for this attempt, outside the
		-- transaction (commitBoosted): a retry of this transform stamps the very same record
		local session = txUser and findSession(txUser) or nil
		local boost = session and session.boost or nil
		local size = boost and boost.size or "Standard"
		local mutation = boost and boost.mutation or "Natural"
		local uid = draft.nextUid
		local landed = type(attempt) == "table" and attempt.depth or nil
		local startStrength = type(attempt) == "table" and attempt.startStrength or draft.strength
		-- (phase 12) the one earnings roll of this catch and its validated landing
		local catchMeters = Cash.catchMeters(result.id, startStrength, landed)
		local stamped, yieldPct = pcall(Cash.stampNew, result.id, uid, size, mutation, catchMeters, boost and boost.yieldTicket or nil)
		if not stamped then
			return false -- no ticket on the attempt (or a record the kit cannot vouch for): nothing is committed
		end
		if not Profile.recordCatch(draft, result.id) then
			return false
		end
		draft.pendingCatch = {
			speciesId = result.id,
			serial = result.serial,
			boosted = true,
			paid = true,
			size = size,
			mutation = mutation,
			uid = Profile.newUid(draft),
			yieldPct = yieldPct,
			catchMeters = catchMeters,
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

-- Bait Shop adapter (the Bait-Market kit's Server.md): how BaitService reaches the profile.
-- atomic(userId, transform, durable) -> saved | nil, reason   the profile transaction
-- findSession(userId) -> the player's session { player, state, baitRun, baitBuy, previewFeast } | nil
-- options = { studio = function() -> bool, durableCommit = bool }
-- (The game builds one below; the tests build their own around a test store and stand-in sessions.)
function LiftService.newBaitAdapter(atomic, findSession, options)
	options = options or {}
	local txUser = nil -- the player whose transaction is running (a transform never yields)
	local api = {}

	-- Durable (Store.atomic for a profile backed by the data store): a purchase, and a catch that
	-- spends a portion. In memory (one step on an isolated draft): equipping, the Feast switch and a
	-- Feast-only catch, which spend nothing.
	function api.atomic(userId, transform, info)
		local durable = true
		if type(info) == "table" then
			if info.kind == "equip" or info.kind == "feast" then
				durable = false
			elseif info.kind == "commit" then
				local session = findSession(userId)
				local run = session and session.baitRun or nil
				durable = run ~= nil and run.baitId ~= nil and options.durableCommit ~= false
			end
		end
		return atomic(userId, function(draft)
			local previous = txUser
			txUser = userId
			local ok, result = pcall(transform, draft)
			txUser = previous
			if not ok then
				error(result, 0)
			end
			return result
		end, durable)
	end

	-- true only for the server-issued offer that is being bought right now: the same item, serial
	-- and exact price the handler pinned after checking the token, the loadout and the odds context
	function api.canShop(_draft, id, serial, price)
		local session = txUser and findSession(txUser) or nil
		local buying = session and session.baitBuy or nil
		return buying ~= nil and session.state ~= "Charging" and buying.id == id and buying.serial == serial and buying.price == price
	end

	-- equipment and the Feast switch never change while a lift is in flight
	function api.canEquip(_draft)
		local session = txUser and findSession(txUser) or nil
		return session ~= nil and session.state ~= "Charging"
	end

	-- Studio preview "feastOwned": overrides the ownership answer for the session. Never on a live server.
	function api.feastOverride(player)
		local session = findSession(player.UserId)
		if session and options.studio and options.studio() == true and type(session.previewFeast) == "boolean" then
			return session.previewFeast
		end
		return nil
	end

	-- nil unless this exact serial is the player's attempt with food / Feast and it is being
	-- committed right now (Begin pinned the food and Feast; Release started the commit): a manual
	-- slam, or (phase 16) an AUTO lift with food (`run.auto`: manual = false, auto = true, never
	-- Perfect, never Feast). A 100x slam and a bare lift have no `baitRun`, so they can never be
	-- accepted here.
	function api.acceptedAttempt(draft, serial)
		local session = txUser and findSession(txUser) or nil
		local run = session and session.baitRun or nil
		if not run or run.serial ~= serial or run.committing ~= true or session.state ~= "Charging" then
			return nil
		end
		if not session.player.Parent then
			return nil
		end
		local zoneIndex, depth = Profile.fishing(draft)
		return {
			serial = serial,
			manual = run.auto ~= true,
			auto = run.auto == true,
			useCharge = false,
			baitId = run.baitId,
			feast = run.auto ~= true and run.feast == true,
			stage = zoneIndex,
			depth = depth,
			normalLuck = Profile.baseLuck(draft), -- 2, or 5 with the Aurora Pearl
			perfect = run.auto ~= true and run.perfect == true,
			forced = run.forced, -- Studio preview "species" only
			-- (phase 12) the specimen of this attempt, rolled once in commitBaited: BaitService stamps
			-- the picked creature with exactly these and rolls nothing itself
			size = run.size,
			mutation = run.mutation,
			yieldTicket = run.yieldTicket,
			specimenUid = draft.nextUid,
			startStrength = draft.strength,
			landedMeters = depth,
		}
	end

	-- the catch of a baited slam, on the draft: counted in the journal, left as the pending catch,
	-- its landing recorded. Saved in the same write as the one-portion debit (BaitService does that).
	function api.applyCatch(draft, attempt, result)
		if not Config.species[result.id] or draft.pendingCatch ~= nil then
			return false
		end
		-- (phase 12) exactly the record BaitService committed for this attempt: its uid, size, mutation,
		-- earnings roll and landing. Nothing is rolled or recalculated here.
		if result.uid ~= draft.nextUid or not table.find(Cash.sizes, result.size) or not table.find(Cash.mutations, result.mutation)
			or not Cash.validYield(result.yieldPct) or not Cash.validMeters(result.id, result.catchMeters) then
			return false
		end
		if not Profile.recordCatch(draft, result.id) then
			return false
		end
		draft.pendingCatch = {
			speciesId = result.id,
			baitSerial = result.serial,
			boosted = false,
			paid = true, -- caught with a paid-odds item
			size = result.size,
			mutation = result.mutation,
			uid = Profile.newUid(draft),
			yieldPct = result.yieldPct,
			catchMeters = result.catchMeters,
		}
		if type(attempt) == "table" and Profile.isFinite(attempt.depth) then
			Profile.recordLanding(draft, attempt.depth) -- the confirmed landing of this slam
		end
		return true
	end

	return api
end

-- The Bait Shop's profile transaction. Durable and backed by the data store: Store.atomic
-- (isolated draft, the live profile changes only when the save has landed, a lost answer is folded
-- back in by Profile.reconcile). Otherwise ONE in-memory step: the income is settled, the
-- transform runs on an isolated copy and the result replaces the live profile in place, or
-- nothing changes at all.
local function baitTransaction(userId, transform, durable)
	local info = Store.started and Store.info(userId) or nil
	if durable and info and info.saved == true then
		return Store.atomic(userId, transform)
	end
	local session = byUserId[userId]
	if not session then
		return nil, "NoProfile"
	end
	local profile = session.profile
	Profile.accrue(profile, clock())
	local draft = transform(Store.copy(profile))
	if draft == nil then
		return nil, "Declined"
	end
	for key in pairs(profile) do
		profile[key] = nil
	end
	for key, value in pairs(draft) do
		profile[key] = value
	end
	return Store.copy(profile)
end

local baitAdapter = LiftService.newBaitAdapter(baitTransaction, function(userId)
	return byUserId[userId]
end, {
	studio = function()
		return isStudio
	end,
	durableCommit = not (type(T.bait) == "table" and T.bait.durableCommit == false),
})

-- (phase 12) The earnings roll of a catch: ONE server ticket 1..10000 per attempt, drawn where the
-- catch's size and mutation are rolled (commit / commitBoosted / commitBaited): never inside a
-- retryable transaction and never from anything the client sent. Studio preview "yieldTicket"
-- fixes the ticket of the next catch, once (the field is never set on a live server).
local function drawYieldTicket(session)
	local forced = session.forcedYieldTicket
	session.forcedYieldTicket = nil
	if isStudio and Profile.isInteger(forced) and forced >= 1 and forced <= 10000 then
		return forced
	end
	local ticket = yieldRng:NextInteger(1, 10000)
	if not Profile.isFinite(ticket) then
		ticket = 1
	end
	return math.clamp(math.floor(ticket), 1, 10000)
end

-- The Result of a committed lift (ordinary and boosted). info = { (phase 12: + yieldPct, catchMeters) seq, zoneIndex, depth, reachDepth,
-- pool (the LuckyOdds pool that was rolled), normalLuck (bait x tide x depth luck), perfect, heldMs, strengthBefore, isNew,
-- first, wantQuick, boosted, serial, chargesAfter, size, mutation, uid }
-- (phase 12: + yieldPct, catchMeters; phase 16: + auto, baitId, portionsLeft, scripted = the scripted first catch,
-- whose Standard size and Natural mutation were not rolled)
-- (phase 16, the catch reveal) THE ODDS OF EXACTLY THIS SPECIMEN: CatchMath.specimenOdds, the product
-- of the independent rolls that really happened for this catch (species share in the pool that was
-- rolled x size x mutation x earnings roll; the scripted first catch: species share x earnings roll),
-- each from the weights the server rolls with. nil when the creature is not in that pool (a Studio
-- override from another zone): the client then shows the rarity's own figure. A Studio preview that
-- fixes the species, the variant or the yield ticket is captioned as if it had been rolled.
-- Presentation only: nothing is rolled, granted or saved here, and a failure costs the caption only.
local function exactOdds(info, speciesId, size, mutation)
	local ok, odds = pcall(CatchMath.specimenOdds, info.pool, speciesId, size, mutation, info.yieldPct, info.scripted == true)
	if ok and type(odds) == "table" and type(odds.text) == "string" and Profile.isFinite(odds.n) and odds.n >= 1 then
		return odds
	end
	return nil
end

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
	local food = info.baitId and Profile.foodAt(info.baitId) or nil
	local exact = exactOdds(info, species.id, size, mutation)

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
		yieldPct = info.yieldPct, -- (phase 12) this copy's saved earnings roll: 100 | 115 | 130 | 150 | 175 | 200 | 250 | 300 | 400
		catchMeters = info.catchMeters, -- (phase 12) the validated landing saved with it, whole metres | nil = unknown
		rate = Profile.rateOf(profile, species.id, size, mutation, info.yieldPct, info.catchMeters), -- digit string: this COPY's own $/s (its roll and landing included)
		payout = Profile.releaseValue(profile, species.id, { size = size, mutation = mutation, yieldPct = info.yieldPct, catchMeters = info.catchMeters }), -- digit string: what Release pays
		rawDepth = rawDepth, -- 2 x Strength, exactly
		zoneId = caughtZone.id,
		zoneName = caughtZone.name,
		zoneIndex = caughtIndex,
		slamLevel = Profile.slamLevel(info.strengthBefore), -- the bar that made this lift
		depth = info.depth, -- how deep this lift dived
		reachDepth = info.reachDepth, -- the deepest this Strength reaches (>= depth)
		depthLuck = 1, -- retired (phase 9): depth adds no luck
		pearl = info.normalLuck, -- the old name of normalLuck
		bait = { id = info.baitId, name = food and food.name or "Bare chain", luck = info.normalLuck, index = 0 }, -- (kept for old readers)
		baitId = info.baitId, -- the food this lift used (a manual slam or, phase 16, an AUTO lift); nil on a bare chain and a 100x slam
		feast = info.feast == true, -- Royal Feast applied to this slam
		portionsLeft = info.portionsLeft, -- portions of that food left after this slam (nil when no food was used)
		auto = info.auto == true, -- an AUTO lift: base luck + the food's bonus when `baitId` is set; never Perfect, never Feast
		luckBase = info.luckBase, -- 2, or 5 with the Aurora Pearl
		timingLuck = CatchMath.timingLuck(info.perfect == true and info.boosted ~= true and info.auto ~= true),
		normalLuck = info.normalLuck, -- the luck before the timing: (base + food bonus) x Feast (a 100x slam: 100)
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
		oddsN = exact and exact.n or nil, -- (phase 16) one in oddsN: the true chance of EXACTLY this specimen (a double >= 1, unrounded) | nil
		oddsText = exact and exact.text or nil, -- "1 in N" of oddsN: a whole number with thousands separators from 100 up, at most two decimals below | nil
		oddsParts = exact and exact.parts or nil, -- the chances multiplied, each 0..1: { species, size, mutation, yield } (the scripted first catch: { species, yield }) | nil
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

-- The deadline of the pending catch `result`: `seconds` from now it is auto-resolved (a free slot,
-- else released) unless it was decided before. Arming again (Decision "Carry") REPLACES the
-- deadline: every timer carries the number it was armed with and only the last one armed may
-- resolve the catch, so an older, shorter timer finds another number and does nothing.
local function armDecision(session, result, seconds)
	local player = session.player
	local attemptId = session.attemptId
	local timerId = (session.decisionTimer or 0) + 1
	session.decisionTimer = timerId
	task.delay(seconds, function()
		Store.whenIdle(player.UserId, function()
			if sessions[player] ~= session or session.attemptId ~= attemptId or session.pending ~= result or session.decisionTimer ~= timerId then
				return
			end
			autoResolve(session)
		end)
	end)
end

-- Decision "Carry": the player holds the catch and walks it to the aquarium. It stays pending
-- (state "Pending": no lift, no training), nothing is docked or paid, and its deadline moves to
-- carryTimeout seconds from this moment. Snapshot, then Notice "Carrying" { catchId, seconds }.
local function carry(session)
	local pending = session.pending
	local seconds = carryOverride or tonumber(T.timing.carryTimeout)
	if not Profile.isFinite(seconds) or seconds <= 0 then
		seconds = 180
	end
	pending.carrying = true
	pending.carryUntil = clock() + seconds -- on the server clock (snapshot.serverTime is the same clock); the timer below starts now too
	pending.carryLeft = seconds -- seconds left; refreshed by every Snapshot
	armDecision(session, pending, seconds)
	sendSnapshot(session)
	send("Notice", session.player, "Carrying", { catchId = pending.catchId, seconds = seconds })
end

-- Charging -> Pending with a committed result: timer, Result, Snapshot
local function enterPending(session, result)
	local player = session.player
	session.pending = result
	session.state = "Pending"
	session.chargeSeq = nil
	session.boost = nil
	session.baitRun = nil
	session.auto = nil
	session.attemptId = session.attemptId + 1
	
	-- a committed reward always survives a presentation failure: nobody answers -> auto-resolved
	armDecision(session, result, T.timing.decisionTimeout)

	-- a landing that unlocked a food shows on the stall's shelf
	if isOwner(session) then
		local unlocked = Profile.foodsUnlocked(session.profile)
		if unlocked ~= session.foodsShown then
			session.foodsShown = unlocked
			showBait(session.profile)
		end
	end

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
	-- A plain lift: L = base x (1.5 on a Perfect). No food, no Feast, no portion. An AUTO lift
	-- (Begin with { auto = true }) gets no Perfect either: the base alone. (An AUTO lift with a
	-- stocked food on the chain does not come here: `commitBaited`.)
	local auto = session.auto == true
	local perfect = first or (not auto and CatchMath.isPerfect(heldMs))
	local luckBase = Profile.baseLuck(profile) -- 2, or 5 with the Aurora Pearl
	local normalLuck = luckBase
	local pool = LuckyOdds.Bait(zoneIndex, luckBase, 0, perfect, false)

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
	-- (phase 12) the earnings roll: one server ticket for this attempt, stamped ONCE, with the
	-- validated landing of this lift (nil for a Studio species override from another biome). The
	-- scripted first catch is the kit's firstKoi: catchMeters 0 and the ordinary yield roll.
	local ticket = session.carryTicket or drawYieldTicket(session)
	session.carryTicket = nil
	local yieldPct, catchMeters
	if first and starter and species == starter and size == "Standard" and mutation == "Natural" then
		local koi = CatchMath.firstKoi(uid, { yieldTicket = ticket })
		yieldPct, catchMeters = koi.yieldPct, koi.catchMeters
	else
		catchMeters = Cash.catchMeters(species.id, strengthBefore, depth)
		yieldPct = Cash.stampNew(species.id, uid, size, mutation, catchMeters, ticket)
	end
	-- a catch a reconcile folded in that nobody has decided on yet is settled first, never overwritten
	if profile.pendingCatch ~= nil then
		Profile.settlePending(profile, now)
	end
	-- saved until docked or released
	profile.pendingCatch = { speciesId = species.id, boosted = false, size = size, mutation = mutation, uid = uid, yieldPct = yieldPct, catchMeters = catchMeters }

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
		scripted = first, -- the first catch's Standard / Natural were not rolled (the odds caption leaves them out)
		wantQuick = wantQuick,
		boosted = false,
		auto = auto,
		luckBase = luckBase,
		feast = false,
		size = size,
		mutation = mutation,
		uid = uid,
		yieldPct = yieldPct,
		catchMeters = catchMeters,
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
	local luckBase = Profile.baseLuck(profile)
	local normalLuck = LuckyOdds.BOOST -- a paid slam is exactly 100: it bypasses food, Feast and Perfect

	-- size and mutation: rolled once for this attempt, here, outside the retryable transaction;
	-- adapter.applyCatch saves them with the catch (a retry with the same serial keeps them)
	if boost.size == nil then
		boost.size = CatchMath.rollSize(variantRng:NextNumber())
		boost.mutation = CatchMath.rollMutation(variantRng:NextNumber())
		boost.yieldTicket = drawYieldTicket(session) -- (phase 12) the one earnings ticket of this attempt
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
		auto = false,
		luckBase = luckBase,
		feast = false,
		serial = last.serial,
		chargesAfter = last.chargesAfter,
		size = pending.size, -- as saved with the catch
		mutation = pending.mutation,
		uid = pending.uid,
		yieldPct = pending.yieldPct,
		catchMeters = pending.catchMeters,
	}, clock())
	enterPending(session, result)
end


----------------------------------------------------------------------------------------
-- remote handlers (everything from the client is untrusted)
----------------------------------------------------------------------------------------
-- A manual slam with food, Royal Feast or both, or (phase 16) an AUTO lift with food (`run.auto`:
-- base + food bonus, never Perfect, never Feast): Charging -> Pending through
-- BaitService:CommitBait, which rolls the catch at (base + food bonus) x Perfect x Feast and saves
-- it together with the one-portion debit in ONE transaction (Store.atomic for a profile backed by
-- the data store). Yields. Nothing is spent unless the catch is committed:
--   * the player is not eligible any more, Feast ownership is not confirmed, or the attempt is
--     refused: the lift runs as a plain bare-chain manual lift (`commit`) and spends nothing;
--   * the write may or may not have landed ("Reconcile", after one retry with the SAME serial):
--     back to Idle with Notice "Denied" "SaveFailed". A write that did land is folded in later by
--     Profile.reconcile, once: its catch and its portion, never a second roll.
local function commitBaited(session, heldMs, wantQuick, now)
	local player = session.player
	local profile = session.profile
	local run = session.baitRun
	run.committing = true -- from here on Cancel, timers, shop requests and a second Release are ignored
	run.perfect = run.auto ~= true and CatchMath.isPerfect(heldMs) -- an AUTO lift has no timing: never a Perfect

	local seq = session.chargeSeq
	local strengthBefore = profile.strength
	local reachDepth = Profile.reach(profile)
	local _, depth = Profile.fishing(profile)

	-- size and mutation: rolled once for this attempt, here, outside the retryable transaction
	-- (a retry with the same serial keeps them). Studio preview: a forced species / variant.
	if run.size == nil then
		run.size = CatchMath.rollSize(variantRng:NextNumber())
		run.mutation = CatchMath.rollMutation(variantRng:NextNumber())
		run.yieldTicket = drawYieldTicket(session) -- (phase 12) the one earnings ticket of this attempt
		local species = isStudio and session.forcedSpecies and Config.species[session.forcedSpecies] or nil
		if species then
			run.forced = { id = species.id, tier = T.tierNames[species.tier], tierIndex = species.tier, percent = 0 }
			if type(session.forcedVariant) == "table" then
				run.size = session.forcedVariant.size or run.size
				run.mutation = session.forcedVariant.mutation or run.mutation
			end
		end
	end

	local last, reason = bait:CommitBait(player, run.serial)
	if not last and reason == "Reconcile" and sessions[player] == session and session.baitRun == run then
		-- a storage hiccup: ask again with the SAME serial (it returns the saved result if the first
		-- call did land). Never a new attempt, never a second roll.
		task.wait(1)
		if sessions[player] == session and session.baitRun == run then
			last, reason = bait:CommitBait(player, run.serial)
		end
	end
	if sessions[player] ~= session or session.baitRun ~= run then
		return -- the player left meanwhile; a saved catch is settled when the profile is next loaded
	end

	local species = last and Config.species[last.id] or nil
	local pending = profile.pendingCatch
	if not species or type(pending) ~= "table" or pending.baitSerial ~= run.serial then
		if reason == "Reconcile" then
			-- nobody knows whether the write landed: nothing more may be rolled for this attempt
			session.baitRun = nil
			session.auto = nil
			session.state = "Idle"
			session.chargeSeq = nil
			session.attemptId = session.attemptId + 1
			deny(session, "SaveFailed", { bait = true, serial = run.serial, seq = seq })
			sendSnapshot(session)
			return
		end
		-- nothing was written and nothing was spent: a plain bare-chain lift instead (manual, or a
		-- base-luck AUTO lift when this was one: `session.auto` is still set)
		session.baitRun = nil
		if reason == "Unavailable" then
			task.spawn(refreshEligible, session) -- the cached answers were too kind: ask again
			task.spawn(refreshFeast, session)
		end
		session.carryTicket = run.yieldTicket -- (phase 12) still the same attempt: its one ticket goes along
		commit(session, heldMs, wantQuick, clock())
		return
	end
	if run.forced then
		session.forcedSpecies = nil
		session.forcedVariant = nil
	end

	local food = last.baitId and Profile.foodAt(last.baitId) or nil
	local result = buildResult(session, species, {
		seq = seq,
		zoneIndex = last.stage,
		depth = last.depth or depth,
		reachDepth = reachDepth,
		pool = LuckyOdds.Pool(last.stage, last.luck), -- the pool the saved catch was rolled in
		normalLuck = LuckyOdds.BaitMultiplier(last.base, food and food.bonus or 0, false, last.feast == true),
		perfect = last.perfect == true,
		heldMs = heldMs,
		strengthBefore = strengthBefore,
		isNew = Profile.logCount(profile, species.id) <= 1,
		first = false,
		wantQuick = wantQuick,
		boosted = false,
		auto = run.auto == true, -- (phase 16) an AUTO lift that used its food
		luckBase = last.base,
		baitId = last.baitId,
		feast = last.feast == true,
		portionsLeft = last.unitsAfter,
		size = pending.size, -- as saved with the catch
		mutation = pending.mutation,
		uid = pending.uid,
		yieldPct = pending.yieldPct,
		catchMeters = pending.catchMeters,
	}, clock())
	if last.unitsAfter == 0 and isOwner(session) then
		showBait(profile) -- the fifth portion cleared the selection
	end
	enterPending(session, result)
end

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
	-- an AUTO lift: base luck + the food on the chain (a false claim can only lose the Feast and Perfect bonus)
	local auto = options ~= nil and options.auto == true and not boosted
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

	-- A manual slam uses the food on the chain and Royal Feast, when the player may use paid-odds
	-- items (the cached policy answer; BaitService asks again, live, at commit). Pinned here, so
	-- nothing can change under the lift. Never a 100x slam or the scripted first catch.
	-- (phase 16) An AUTO lift uses the food on the chain too (a food that is unlocked and has stock:
	-- Profile.baitEquipped): the same pinned run and serial, one portion at commit. It never gets
	-- Royal Feast (manual-only) and never a Perfect; without a usable food it has no run and stays
	-- the plain base-luck lift.
	local run = nil
	if not boosted and session.profile.catches > 0 and session.eligible == true then
		local baitId = Profile.baitEquipped(session.profile)
		local feast = not auto and Profile.feastOn(session.profile) and session.feastOwned == true
		if baitId or feast then
			run = { serial = Profile.nextSlamSerial(session.profile), seq = seq, baitId = baitId, feast = feast, auto = auto, committing = false }
		end
	end

	session.state = "Charging"
	session.chargeSeq = seq
	session.beginAt = now
	session.boost = boost
	session.baitRun = run
	session.auto = auto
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
			if session.baitRun then
				if session.baitRun.committing then
					return
				end
				session.baitRun = nil -- a portion is never spent by a timer: the abandoned charge is a plain lift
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
	if session.baitRun and session.baitRun.committing then
		return -- this baited slam is already being committed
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

	if session.baitRun then
		commitBaited(session, held, wantQuick == true, now) -- its own roll, saved with the portion
		return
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
	if session.baitRun and session.baitRun.committing then
		return -- too late: the baited slam is being saved
	end
	cancelCharge(session)
	sendSnapshot(session)
end


local function onDecision(player, catchId, choice, slotIndex, expectUid)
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

	if choice == "Carry" then
		-- (phase 10) keep it pending and walk it to the aquarium; no slot. The reveal still has to
		-- have played, like for every other choice. A second Carry changes nothing.
		if now < pending.minDecisionAt then
			deny(session, "TooEarly", { catchId = catchId, retryIn = pending.minDecisionAt - now })
			return
		end
		if pending.carrying then
			sendSnapshot(session)
		else
			carry(session)
		end
		return
	end
	if choice == "Replace" and expectUid ~= nil and not (Profile.isInteger(expectUid) and expectUid >= 1) then
		deny(session, "BadArguments")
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

	local ok, reason = resolve(session, choice, slotIndex, now, false, choice == "Replace" and expectUid or nil)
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

-- when the next x2 XP bonus is offered (GymSession turns it into minGap .. maxGap seconds)
function gymHost.random()
	return gymRng:NextNumber()
end

-- GymServer reports a committed change. The profile needs no "dirty" mark: the Store saves the
-- live profile itself (autosave, leave, shutdown) and wallet and gym are one document.
--   "Rep"       one completed rep: pier dial / sign, Notice "Trained", "LevelUp" when the SLAM bar
--               tier rose, "GymLevel" when the shown training level rose, then a Snapshot.
--               (Phase 12, "Fast reps, kit pacing": a rep of the server (0.6 s) is worth 2/5 of
--               the bar's kit rep, the fifths are carried in profile.gym.carryS / carryX. The
--               notice's `gain` and `xpGained` are the WHOLE amounts that rep really gave
--               (`gain` is 0 on the reps that only carry); `xpGain` stays the bar's kit value.)
--               The pull-up bar on the plot is NOT touched: only a purchase changes it.
--   "Purchase"  the next bar was bought (debit and bar already together on the live profile): a
--               profile backed by the data store is saved at once through Store.atomic (the
--               durable path: one write carries the debit and the new bar; if it fails the live
--               profile still holds both and the next save carries them), Notice "Bought"
--               { kind = "bar", name, id, price }, a Snapshot, and the plot shows the new bar.
function gymHost.changed(player, _view, event, state)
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
		local done = type(state) == "table" and type(state.rep) == "table" and state.rep or nil -- what THIS rep gave
		refreshProgress(session)
		send("Notice", player, "Trained", {
			strength = profile.strength,
			depth = landing, -- the landing depth: 2 x Strength (at least 10 m)
			rawDepth = rawDepth, -- 2 x Strength
			gain = gain, -- whole Strength THIS rep gave (2/5 of the owned bar's kit rep, the fifths carried: often 0 on the first bars)
			xp = gym.xp, -- XP inside the training level after the rep
			needed = gym.needed, -- XP the training level needs
			xpGain = gym.xpGain, -- XP per KIT rep = 1.5 s of training (the owned bar, x2 with `strong`)
			xpGained = done and done.xp or 0, -- whole XP THIS rep gave (2/5 of xpGain, doubled while the x2 bonus runs; the fifths carried)
			boosted = done ~= nil and done.boosted == true, -- the x2 XP bonus applied to this rep
			boostLeft = type(state) == "table" and tonumber(state.boostLeft) or 0, -- seconds of x2 XP left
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
		-- the full Snapshot: at the old pace while the reps run (the Notice above and the gym's own
		-- state carry every rep), at once when something a screen depends on changed
		local zones = Profile.unlocked(profile)
		local now = clock()
		if gym.level > gymLevelBefore or slam > Profile.slamLevel(before) or zones ~= session.gymZones
			or session.gymSnapAt == nil or now - session.gymSnapAt >= GYM_SNAPSHOT_EVERY - 1e-6 or now < session.gymSnapAt then
			session.gymSnapAt = now
			session.gymSnapOwed = false
			session.gymZones = zones
			sendSnapshot(session)
		else
			session.gymSnapOwed = true
		end
	elseif event == "End" then
		-- training stopped (Stop, away, a lift, a pending catch): the Snapshot the last reps skipped
		if session.gymSnapOwed then
			session.gymSnapOwed = false
			session.gymSnapAt = clock()
			sendSnapshot(session)
		end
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
function refreshEligible(session) -- (declared at the top: the lift code calls it too)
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

-- Royal Feast ownership as the server knows it, kept for the snapshot and for Begin. Asks
-- BaitService:Owns: MarketplaceService:UserOwnsGamePassAsync(passId) and only when passId > 0 (in
-- Studio the preview's "feastOwned" answers instead). Yields when Roblox is asked. Returns it.
function refreshFeast(session)
	local player = session.player
	local ok, owned = pcall(bait.Owns, bait, player)
	owned = ok and owned == true
	session.feastAt = clock()
	if sessions[player] ~= session then
		return owned
	end
	if session.feastOwned ~= owned then
		session.feastOwned = owned
		sendSnapshot(session)
	end
	return owned
end

-- Shop "offer", "feast": the Royal Feast pass on the existing pass offer path. While its pass id
-- is 0 the offer says configured = false ("not on sale yet") and it can never be prompted. Yields.
local function feastOffer(session)
	local configured = bait:Configured() == true
	local passId = configured and bait.feast.passId or 0
	local owned = refreshFeast(session)
	return {
		key = FEAST_KEY,
		kind = "pass",
		productId = passId,
		count = 1,
		configured = configured,
		name = bait.feast.name,
		targetRobux = bait.feast.targetRobux,
		owned = owned == true,
		price = configured and fetchPrice("pass", passId) or nil,
	}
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
	if key == FEAST_KEY then
		offer = feastOffer(session) -- Royal Feast: configured = false while its pass id is 0
	elseif spec then
		if spec.id > 0 and canGrant then
			local stage = Profile.fishing(profile) -- the server's zone, never the client's
			local mods = { baitEligible = session.eligible == true, feastOwned = session.feastOwned == true }
			local normalLuck = Profile.normalLuck(profile, mods) -- (base + food bonus) x Feast of the next manual slam
			local luck = Profile.luck(profile, mods)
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
					offer.luck = luck -- { base, bonus, feast, normal, perfect, auto (base + bonus: an AUTO lift uses the food), boosted = 100 }: the luck behind the three tables
					offer.specimen = Profile.specimenInfo(profile) -- (phase 12) the earnings-roll disclosure: sizes, mutations, yields, Void bands, depth factor, Cosmic multiplier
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
	if key == FEAST_KEY then
		-- Royal Feast: never prompted while its pass id is 0; the policy is asked live; ownership
		-- comes from Roblox afterwards (refreshFeast), never from this prompt or its result
		if not bait:Configured() then
			unavailable()
			return
		end
		if not refreshEligible(session) then
			if sessions[player] == session then
				unavailable()
			end
			return
		end
		if sessions[player] ~= session then
			return
		end
		if refreshFeast(session) then
			if sessions[player] == session then
				unavailable("AlreadyOwned")
			end
			return
		end
		if sessions[player] ~= session then
			return
		end
		pcall(MarketplaceService.PromptGamePassPurchase, MarketplaceService, player, bait.feast.passId)
	elseif spec then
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
	if bait and bait:Configured() and passId == bait.feast.passId then
		-- Royal Feast: the event grants nothing. It is only the reason to ask Roblox again
		-- (UserOwnsGamePassAsync), now and twice more a little later.
		task.spawn(function()
			for _, pause in ipairs({ 0, 3, 10 }) do
				if pause > 0 then
					task.wait(pause)
				end
				if sessions[player] ~= session or refreshFeast(session) then
					break
				end
			end
		end)
	end
	for key, pass in pairs(PASSES) do
		if pass.id == passId and passId > 0 then
			applyPass(session, key, true, true)
		end
	end
end

----------------------------------------------------------------------------------------
-- the Bait Shop (phase 9): quotes, packs, the bag, the Royal Feast switch. BaitService decides;
-- these handlers check the request, keep the quote tokens and answer.
----------------------------------------------------------------------------------------

-- the trusted context of a quote: the confirmed target zone, the base luck, what the server knows
-- about the player's paid-odds rights, and which creatures are in the player's log
local function quoteContext(session)
	local profile = session.profile
	local stage = Profile.fishing(profile) -- the server's zone, never the client's
	local zone = Profile.zoneAt(stage)
	return {
		stage = stage,
		zone = { index = zone.index, id = zone.id, name = zone.name },
		base = Profile.baseLuck(profile),
		cosmicStage = Profile.cosmicStage(profile), -- (phase 12) for the quote's `specimen` disclosure
		targetMeters = select(2, Profile.catchDepth(profile)), -- the landing the next lift would record | nil
		eligible = session.eligible == true,
		feastOwned = session.feastOwned == true,
		seen = function(creatureId)
			return Profile.logCount(profile, creatureId) >= 1
		end,
	}
end

-- what a quote token pins: the item, its exact price, the loadout and the odds context
local function quotePrint(quote)
	return table.concat({
		tostring(quote.id), tostring(quote.price), tostring(quote.stage), tostring(quote.base),
		tostring(quote.equipped), tostring(quote.feastOn), tostring(quote.eligible), tostring(quote.unlocked),
		-- (phase 12) the depth factor and the Cosmic multiplier the quote disclosed are pinned too
		tostring(type(quote.specimen) == "table" and quote.specimen.depthFactor or nil),
		tostring(type(quote.specimen) == "table" and quote.specimen.cosmicMultiplier or nil),
	}, "|")
end

-- Shop "baitQuote", id (a food id or "royal_feast") -> BaitOffer(id, quote | nil). Yields (policy,
-- Feast ownership). nil = unknown id, or refused: a quote is never given while a lift is in
-- flight (Notice "Denied" "Busy"). quote = { id, kind = "bait" | "feast", name, unlocked, needDepth,
-- price (digit string), robux / configured / owned / on (feast), stock, uses, bonus, index, key
-- (the offer token: only on a food that can be bought right now; valid QUOTE_SECONDS), validFor,
-- eligible, zone = { index, id, name }, stage, base, equipped, feastOn, luck = { current, selected },
-- pools = { current, currentPerfect, selected, selectedPerfect, plain, plainPerfect, withoutFeast,
-- withoutFeastPerfect (feast only), auto, selectedAuto (phase 16: what an AUTO lift rolls in with
-- the food on the chain / with the quoted food: the food's bonus, never Feast, never Perfect; luck
-- carries the same as luck.auto / luck.selectedAuto) }, variants = { sizes, mutations } }; a pool = { multiplier,
-- rarePlus, total, outcomes = { { id, name, tier, tierIndex, weight, percent, seen } x 6 } }.
local function sendBaitQuote(session, id)
	local player = session.player
	if type(id) ~= "string" or #id > 40 then
		refuse(session, "BadArguments")
		return
	end
	if id ~= bait.feast.id and not bait.foods[id] then
		send("BaitOffer", player, id, nil)
		return
	end
	local function busy()
		deny(session, "Busy", { action = "baitQuote", id = id })
		send("BaitOffer", player, id, nil)
	end
	if session.state == "Charging" then
		busy()
		return
	end
	local busyKey = "bait:" .. id
	if session.offerBusy[busyKey] then
		return -- the answer to the first request is on its way
	end
	session.offerBusy[busyKey] = true
	-- the live checks first (they yield): the policy, and Feast ownership when it matters
	refreshEligible(session)
	if sessions[player] == session and (id == bait.feast.id or Profile.feastOn(session.profile)) then
		refreshFeast(session)
	end
	session.offerBusy[busyKey] = nil
	if sessions[player] ~= session then
		return
	end
	if session.state == "Charging" then
		busy() -- a lift began meanwhile
		return
	end
	local quote = bait:Quote(id, session.profile, quoteContext(session))
	if quote then
		quote.validFor = QUOTE_SECONDS
		if quote.kind == "bait" and quote.eligible and quote.unlocked then
			local key = HttpService:GenerateGUID(false)
			session.baitOffers[id] = { key = key, id = id, price = quote.price, at = clock(), print = quotePrint(quote) }
			quote.key = key
		else
			session.baitOffers[id] = nil
		end
	end
	send("BaitOffer", player, id, quote)
end

-- Shop "baitBuy", { id = , key = }: one pack with the token of the quote the player confirmed.
-- The token must be the live one for that food, not older than QUOTE_SECONDS, and still pin what
-- is true now (item, exact price, loadout, odds context); then BaitService:Buy debits the exact
-- price and adds the five portions in ONE transaction (an empty chain takes the food).
-- Always answers with a Snapshot and a Notice:
--   "Bought" { kind = "bait", id, name, uses, stock, equipped (this purchase loaded the chain), price }
--   "Denied" { reason, action = "baitBuy", id, .. }: "Busy" | "Locked" (needDepth) | "Stale" (the quote
--     expired or changed: ask again) | "Unavailable" (policy) | "NotEnoughCoins" (name, price,
--     missing) | "SaveFailed" | "BadArguments"
-- A repeated message with a token that already bought its pack changes nothing (a Snapshot only).
-- May yield (policy, the save). Returns ok.
local function buyBaitPack(session, value)
	local player = session.player
	local profile = session.profile
	local id = type(value) == "table" and value.id or nil
	local key = type(value) == "table" and value.key or nil
	local function refused(reason, extra)
		local denied = extra or {}
		denied.action = "baitBuy"
		denied.id = id
		deny(session, reason, denied)
		sendSnapshot(session)
		return false
	end
	if type(id) ~= "string" or type(key) ~= "string" or #id > 40 or #key > 80 or not bait.foods[id] then
		id = type(id) == "string" and #id <= 40 and id or nil
		return refused("BadArguments")
	end
	local food = bait.foods[id]
	if session.baitUsed[key] then
		sendSnapshot(session) -- this token already bought its pack: nothing more to do
		return false
	end
	if session.state == "Charging" or session.buying then
		return refused("Busy") -- no shopping in the middle of a lift, one purchase at a time
	end
	if not Profile.baitUnlocked(profile, id) then
		return refused("Locked", { needDepth = food.depth })
	end
	local offer = session.baitOffers[id]
	if not offer or offer.key ~= key or clock() - offer.at > QUOTE_SECONDS then
		return refused("Stale")
	end

	session.buying = true
	local eligible = refreshEligible(session) -- live policy check right before the purchase (yields)
	if sessions[player] ~= session then
		return false
	end
	local function done()
		session.buying = nil
		session.baitBuy = nil
	end
	if not eligible then
		done()
		return refused("Unavailable")
	end
	if session.state == "Charging" then
		done()
		return refused("Busy")
	end
	-- is this still the offer that was shown?
	local fresh = bait:Quote(id, profile, quoteContext(session))
	if session.baitOffers[id] ~= offer or not fresh or quotePrint(fresh) ~= offer.print then
		session.baitOffers[id] = nil
		done()
		return refused("Stale")
	end

	offer.serial = offer.serial or Profile.nextPurchaseSerial(profile) -- one durable serial per confirmed offer
	session.baitBuy = { id = id, serial = offer.serial, price = offer.price }
	local last, reason = bait:Buy(player, id, offer.serial)
	if not last and reason == "Reconcile" and sessions[player] == session then
		-- a storage hiccup: ask again with the SAME serial (the saved purchase comes back if the
		-- first call did land). Never a second purchase.
		task.wait(1)
		if sessions[player] == session then
			last, reason = bait:Buy(player, id, offer.serial)
		end
	end
	done()
	if sessions[player] ~= session then
		return false
	end
	if not last then
		if reason == "NotEnoughCoins" then
			return refused(reason, {
				name = food.name,
				price = food.price, -- digit strings, exact
				missing = BigCash.compare(food.price, profile.coins) > 0 and BigCash.sub(food.price, profile.coins) or "0",
			})
		elseif reason == "Locked" then
			return refused("Locked", { needDepth = food.depth })
		elseif reason == "Reconcile" then
			return refused("SaveFailed")
		elseif reason == "Unavailable" then
			return refused("Unavailable")
		end
		session.baitOffers[id] = nil
		return refused("Stale")
	end

	session.baitOffers[id] = nil -- the offer is consumed
	session.baitUsed[key] = true
	if isOwner(session) then
		showBait(profile)
	end
	sendSnapshot(session)
	send("Notice", player, "Bought", {
		kind = "bait",
		id = id,
		name = food.name,
		uses = last.units,
		stock = Profile.baitStock(profile, id),
		equipped = last.equipped == true,
		price = last.cost,
	})
	return true
end

-- Shop "baitEquip", id | false: put a food from the bag on the chain, or remove it (false / nil).
-- Free. Removing always works; using a food needs the policy. Answers with a Snapshot and Notice
-- "Equipped" { kind = "bait", id | false, name } or "Denied" ("Busy" | "Locked" | "NotOwned" |
-- "Unavailable" | "BadArguments"). May yield (policy). Returns ok.
local function equipBaitFood(session, value)
	local player = session.player
	local id = value
	if id == false then
		id = nil
	end
	local function refused(reason, extra)
		local denied = extra or {}
		denied.action = "baitEquip"
		denied.id = type(id) == "string" and #id <= 40 and id or nil
		deny(session, reason, denied)
		sendSnapshot(session)
		return false
	end
	local food = type(id) == "string" and bait.foods[id] or nil
	if id ~= nil and not food then
		return refused("BadArguments")
	end
	if session.state == "Charging" then
		return refused("Busy") -- the lift in flight keeps its food
	end
	if food then
		if not Profile.baitUnlocked(session.profile, id) then
			return refused("Locked", { needDepth = food.depth })
		end
		if Profile.baitStock(session.profile, id) < 1 then
			return refused("NotOwned")
		end
	end
	local ok, reason = bait:Equip(player, id)
	if sessions[player] ~= session then
		return false
	end
	if not ok then
		if food and reason == "Unavailable" then
			task.spawn(refreshEligible, session)
		end
		return refused((reason == "Invalid" or reason == "Rejected") and "BadArguments" or reason or "Unavailable")
	end
	if isOwner(session) then
		showBait(session.profile)
	end
	sendSnapshot(session)
	send("Notice", player, "Equipped", { kind = "bait", id = id or false, name = food and food.name or "Bare chain" })
	return true
end

-- Shop "feastSet", bool: the Royal Feast switch, a saved preference. Turning it on needs the
-- policy and the pass as Roblox reports it right now; turning it off always works. Answers with a
-- Snapshot and Notice "Equipped" { kind = "feast", on } or "Denied" ("Busy" | "Unavailable" (policy,
-- not on sale, Roblox did not answer) | "NotOwned" | "BadArguments"). May yield. Returns ok.
local function setFeastSwitch(session, value)
	local player = session.player
	local function refused(reason)
		deny(session, reason, { action = "feastSet" })
		sendSnapshot(session)
		return false
	end
	if type(value) ~= "boolean" then
		return refused("BadArguments")
	end
	if session.state == "Charging" then
		return refused("Busy")
	end
	local ok, reason = bait:SetFeast(player, value)
	if sessions[player] ~= session then
		return false
	end
	if not ok then
		if value then
			task.spawn(refreshEligible, session)
			task.spawn(refreshFeast, session)
		end
		if reason == "NotOwned" or reason == "Busy" then
			return refused(reason)
		end
		return refused("Unavailable")
	end
	if value then
		session.feastOwned = true -- Roblox has just confirmed it (BaitService:FeastAccess)
	end
	sendSnapshot(session)
	send("Notice", player, "Equipped", { kind = "feast", on = value })
	return true
end

-- Shop(action, value):
--   "buyTrail" id | "equipTrail" id | nil | "equipMini" miniId | nil
--   "buyCosmic" (no value; an optional whole number = the rank meant) | "buyAurora" (no value)
--   "offer" key -> ShopOffer(key, offer | nil) | "prompt" key -> the Roblox purchase prompt
--     (key "feast" = the Royal Feast pass)
--   "baitQuote" id -> BaitOffer(id, quote | nil) | "baitBuy" { id = , key = } | "baitEquip" id | false
--   | "feastSet" bool                                                    (the Bait Shop, above)
--   "buyBait" | "equipBait" | "buyChain" | "buyStation" | "buyRig": GONE. A stale client's request
--   is answered with Denied "Gone" and a Snapshot; nothing is read from it, nothing is spent and
--   nothing changes.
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
	if action == "baitQuote" then
		sendBaitQuote(session, index)
		return
	end
	if action == "baitBuy" then
		buyBaitPack(session, index)
		return
	end
	if action == "baitEquip" then
		equipBaitFood(session, index)
		return
	end
	if action == "feastSet" then
		setFeastSwitch(session, index)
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
	if action == "buyTrail" then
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

-- Tank("sell", { slot = n, uid = uid }) (phase 10, the Tank screen): sell the creature in a slot
-- for its release value (Profile.sell: 20 s of its own rate; the income is settled first).
-- Allowed while Idle or with a catch waiting for its decision (carried or not); never while a lift
-- is in flight (state "Charging", which lasts until the Result is pending) or a purchase is being
-- saved. The slot must hold exactly that uid. One profile step; then the pier's slot is redrawn,
-- Notice "Sold" { slot, uid, speciesId, name, tier, size, mutation, rate, coins } and a Snapshot.
-- Refusals: Notice "Denied" { reason, action = "sell", slot, uid } and a Snapshot; reasons
-- "BadArguments" | "Busy" | "BadSlot" | "SlotEmpty" | "SlotChanged" | "SlotPinned" | "WalletFull".
-- A repeat of a sale that is done (the same uid again) pays nothing and only gets a Snapshot.
local function onTank(player, action, value)
	local session, now = accept(player)
	if not session then
		return
	end
	if action ~= "sell" or type(value) ~= "table" then
		deny(session, "BadArguments", { action = action == "sell" and "sell" or "tank" })
		sendSnapshot(session)
		return
	end
	local slotIndex, uid = value.slot, value.uid
	if not isSlotIndex(slotIndex) or not Profile.isInteger(uid) or uid < 1 then
		deny(session, "BadArguments", { action = "sell" })
		sendSnapshot(session)
		return
	end
	if type(session.sold) ~= "table" then
		session.sold = {}
	end
	if session.sold[uid] then
		sendSnapshot(session) -- this specimen is sold already: nothing to pay, just re-sync the client
		return
	end
	local function refused(reason)
		deny(session, reason, { action = "sell", slot = slotIndex, uid = uid })
		sendSnapshot(session)
	end
	if session.state == "Charging" or session.buying then
		refused("Busy") -- never in the middle of a lift (or of a purchase that is being saved)
		return
	end
	local ok, reason, sold = Profile.sell(session.profile, now, slotIndex, uid)
	if not ok then
		refused(reason)
		return
	end
	session.sold[uid] = true
	refreshSlot(session, slotIndex)
	send("Notice", player, "Sold", {
		slot = sold.slot,
		uid = sold.uid,
		speciesId = sold.speciesId,
		name = sold.name,
		tier = sold.tier,
		size = sold.size,
		mutation = sold.mutation,
		yieldPct = sold.yieldPct, -- (phase 12) the sold copy's saved earnings roll and landing
		catchMeters = sold.catchMeters,
		rate = sold.rate, -- digit string: what it earned per second until now
		coins = sold.coins, -- digit string: the payout
	})
	sendSnapshot(session)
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
--   "fill" id | nil, { size = , mutation = } | nil   every empty tank slot gets that creature (default: the starter)
--   "carryTimeout" n | nil  this server's carry deadline in seconds (3..3600) from the next Carry on; nil = the configured 180
--   "yieldTicket" n | nil   (phase 12) the earnings ticket 1..10000 of the NEXT catch, once; nil = the server's roll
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
		if (session.boost and session.boost.committing) or (session.baitRun and session.baitRun.committing) or session.buying then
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
		session.forcedYieldTicket = nil
		session.carryTicket = nil
		session.previewPass = {}
		session.baitRun = nil
		session.auto = nil
		session.baitOffers = {}
		session.previewFeast = nil
		session.gymLevel = Profile.gymInfo(session.profile).level
		session.sold = {} -- (uids start again with the new profile)
		session.attemptId = session.attemptId + 1 -- kills any running timer
		refreshPier(session)
		if isOwner(session) then
			refreshPrompts()
		end
		updateAttributes(session)
		sendSnapshot(session)
		task.spawn(refreshPasses, session) -- the passes Roblox knows about come back
		task.spawn(refreshFeast, session)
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
	elseif action == "feastOwned" then
		if value ~= nil and type(value) ~= "boolean" then
			deny(session, "BadArguments", { action = "feastOwned" })
			return
		end
		session.previewFeast = value -- read by the bait adapter; nil = Roblox's answer again
		refreshFeast(session)
		if sessions[player] == session then
			sendSnapshot(session)
		end
	elseif action == "landed" then
		local ok = Profile.setLanded(session.profile, value) -- the best confirmed landing, whole metres
		if not ok then
			deny(session, "BadArguments", { action = "landed" })
			return
		end
		if isOwner(session) then
			showBait(session.profile)
		end
		sendSnapshot(session)
	elseif action == "stock" then
		local ok = type(value) == "table" and Profile.setStock(session.profile, value.id, value.n) -- clamped 0..9999, no cash
		if not ok then
			deny(session, "BadArguments", { action = "stock" })
			return
		end
		if isOwner(session) then
			showBait(session.profile)
		end
		sendSnapshot(session)
	elseif action == "aurora" then
		local ok = Profile.setAurora(session.profile, value)
		if not ok then
			deny(session, "BadArguments", { action = "aurora" })
			return
		end
		sendSnapshot(session)
	elseif action == "carryTimeout" then
		-- this server's carry deadline for every Carry from now on: seconds (clamped 3..3600), or nil
		-- = the configured Config.tuning.timing.carryTimeout again. For testing the timeout.
		if value ~= nil and not Profile.isFinite(value) then
			deny(session, "BadArguments", { action = "carryTimeout" })
			return
		end
		carryOverride = value ~= nil and math.clamp(value, 3, 3600) or nil
		sendSnapshot(session)
	elseif action == "fill" then
		-- every EMPTY tank slot gets one creature: `value` (a species id; default the starter, the
		-- cheapest one) as `extra` = { size, mutation } (default Standard / Natural). No cash.
		local speciesId = nil
		if value == nil then
			local firstZone = T.zones[1]
			local starter = Config.creatures[firstZone.id] and Config.creatures[firstZone.id][1]
			speciesId = starter and starter.id or nil
		elseif type(value) == "string" and Config.species[value] then
			speciesId = value
		end
		if not speciesId then
			deny(session, "BadArguments", { action = "fill" })
			return
		end
		local variant = {}
		if type(extra) == "table" then
			variant.size = table.find(Cash.sizes, extra.size) and extra.size or nil
			variant.mutation = table.find(Cash.mutations, extra.mutation) and extra.mutation or nil
		end
		for i = 1, #session.profile.slots do
			if not session.profile.slots[i] then
				Profile.dock(session.profile, now, i, speciesId, { size = variant.size, mutation = variant.mutation })
			end
		end
		refreshPier(session)
		sendSnapshot(session)
	elseif action == "yieldTicket" then
		-- (phase 12) the earnings ticket 1..10000 of this player's NEXT catch, once (1 = 100 %,
		-- 10000 = 400 %); nil = the server's own roll again. Studio only, like every action here.
		if value ~= nil and not (Profile.isInteger(value) and value >= 1 and value <= 10000) then
			deny(session, "BadArguments", { action = "yieldTicket" })
			return
		end
		session.forcedYieldTicket = value
		sendSnapshot(session)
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
	if session.state == "Charging" and not (session.boost and session.boost.committing) and not (session.baitRun and session.baitRun.committing) then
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
		baitRun = nil, -- { serial, seq, baitId, feast, auto, committing, .. }: the charge in progress is a manual slam with food / Feast, or an AUTO lift with food
		auto = nil, -- the charge in progress is an AUTO lift
		feastOwned = false, -- Royal Feast ownership as Roblox last answered (false until asked)
		previewFeast = nil, -- Studio preview override of that answer
		baitOffers = {}, -- [foodId] = { key, id, price, at, print, serial }: the live quote tokens
		baitUsed = {}, -- [key] = true: this token bought its pack
		baitBuy = nil, -- { id, serial, price }: the purchase being committed right now
		promptAt = nil,
		decisionTimer = 0, -- number of the last deadline timer armed for a pending catch (see armDecision)
		sold = {}, -- [uid] = true: specimens sold from the tank this visit (a repeated Tank "sell" pays nothing)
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
	task.spawn(refreshFeast, session)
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
			if bait and bait:Configured() then
				task.spawn(refreshFeast, session)
			end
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
				-- its catch (a 100x or a baited slam) with nobody waiting for a decision: docked or released now
				Store.whenIdle(userId, function()
					if byUserId[userId] == session and session.state == "Idle" and session.pending == nil and session.profile.pendingCatch ~= nil then
						Profile.settlePending(session.profile, clock())
						refreshPier(session)
						sendSnapshot(session)
					end
				end)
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
-- options = { players, marketplace, policy, remotes, clock, rng, variantRng (sizes and mutations), feast (a RoyalFeast-shaped table),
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
	yieldRng = options.yieldRng or yieldRng -- (phase 12) tests: { NextInteger = function(_, 1, 10000) -> ticket }
	gymRng = options.gymRng or options.rng or gymRng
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
	-- the Bait Shop on top of the same profile: the kit's BaitService with the game's adapter, the
	-- same policy gate, and RoyalFeast for the pass id (tests hand in their own with options.feast)
	bait = BaitService.new(baitAdapter, {
		feast = options.feast or RoyalFeast,
		players = Players,
		policy = policyGate,
		marketplace = MarketplaceService,
		rng = options.rng,
	})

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
	connect("Tank", onTank) -- (phase 10) selling from the Tank screen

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
	-- (a new station level, a re-run of build()): keep looking for a new pier model and draw on it
	task.spawn(function()
		while running do
			refreshPrompts()
			task.wait(PIER_REFRESH)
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
