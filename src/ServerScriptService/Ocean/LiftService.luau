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
-- Shop: the `Shop` remote ends in `shopAction` (trails, Mini Buddies) or `buyUpgrade` (Cosmic ranks,
-- the Aurora Pearl). The Bait Shop is the RemoteFunction `Market` (phase 17).
-- Buying is allowed while Idle or Pending, never while Charging.
--
-- Phase 3 progression (Catalog data through Config.levels / Config.tuning.zones; see phase 8 below
-- for what changed since):
--   * Strength only comes from completed pull-up reps (see the gym, phase 8).
--   * The slam bar tier follows Strength by itself (Catalog.levelForStrength). When it rises the
--     player gets Notice "LevelUp" and the pier is told through PierBuilder.setSlamLevel(level).
--   * A lift fishes the deepest zone its depth reaches, or an earlier unlocked zone picked with the
--     `Zone` remote ("set", index | nil). Commit rolls among that zone's six creatures.

-- Phase 12 (the owner's Ocean-Economy kit): ONE EARNINGS ROLL PER FISH.
--   * Every catch gets one earnings ticket 1..10000 (`yieldPct` 100 .. 400) and its `catchMeters`,
--     the validated landing of that lift (never more than 2 x the Strength it started with, inside
--     the caught creature's biome). Written once, when the catch is committed, and never
--     recalculated. (Phase 17: the size, mutation and earnings tickets are the kit's Income.tickets,
--     drawn inside the one resolve path from the attempt's private seed: see phase 17 below.)
--   * `profile.pendingCatch`, the Result, the tank slot and every Notice carry yieldPct /
--     catchMeters; rate and payout are read from that record (Profile.specimenRate / releaseValue).
--   * The odds payloads carry `specimen` (Profile.specimenInfo = Income.disclosure): the snapshot,
--     the Details quote of the bait shop and a 100x slam offer. Studio preview "yieldTicket" n | nil
--     fixes the earnings ticket of the next catch, once.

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

-- Phase 9 (the owner's Bait-Market kit: Royal Feast, the kit's luck formula; the shop itself was
-- replaced in phase 17, see below):
--   * LUCK: a manual slam rolls at L = (base + bait bonus) x (1.5 on a Perfect) x (2 with Royal
--     Feast); base = 2, or 5 with the Aurora Pearl (Shop "buyAurora", $500 once). Depth adds no
--     luck. An AUTO lift (Begin with { auto = true }) rolls at the base alone; a paid 100x slam is
--     exactly 100 and bypasses and preserves everything.
--   * BAIT: 12 baits (BaitCatalog), unlocked for good by a CONFIRMED landing at their depth
--     (`bestLanded`), bought once and owned for good (phase 17).
--   * ELIGIBILITY: bait and Feast are paid-odds items (cash can be bought with Robux). The policy
--     check (paid random items, failing closed) gates buying AND using them. A player who is not
--     eligible keeps what is owned and equipped and slams as on a bare chain for free.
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

-- Phase 16: "the odds of the exact fish" (Result.oddsN / oddsText / oddsParts) is kept and extended
-- by phase 17 (below); its "AUTO uses my bait" rule was UNDONE by the owner in phase 17.

-- Phase 17 (the owner's Bait-and-Fish kit: PERMANENT BAIT and INDEPENDENT FISH RARITY):
--   * ONE RESOLVE PATH. Every regular catch is resolved once by CatchMath.resolve (a manual slam on
--     a bare chain, an AUTO lift, a paid 100x slam inside LuckyShopServer:CommitSlam) or by
--     CatchMath.forBaitService (a manual slam with bait and / or Royal Feast, inside
--     BaitService:CommitBait) from the server's accepted attempt: the CONFIRMED whole-metre landing
--     (never more than 2 x the Strength the lift started with; a missing or impossible landing
--     resolves nothing: Denied "CatchFailed", never a fallback fish), the base luck and the
--     attempt's PRIVATE seed (drawn at Begin, never sent, kept through retries of that attempt).
--     Two independent draws: the species (1 in 6 of the landing's biome, at every luck), then its
--     rarity (the luck-weighted table); then the kit's size / mutation / earnings tickets.
--   * THE COPY CARRIES ITS RARITY. `profile.pendingCatch` and the tank slot hold the full v2 copy
--     (tier 1..6 / tierName, depthVersion 2, stage, catchMeters, size, mutation, yieldPct,
--     catchSerial, the kit's caption oddsText / variantWeight / variantTotal, flags). The Result,
--     every Notice, the pier exhibit and every money path (rate, payout, Dock / Swap / Replace /
--     Release / Sell, the tank total) read that saved copy: Profile.specimenRate = Cash.recordRate.
--     Nothing reads a rarity or a rate from the species.
--   * PERMANENT BAIT, ONE SHOP PATH. The RemoteFunction `Net.Market` (bound once through the kit's
--     MarketRoute, host functions below) is the only way to buy, equip or switch Royal Feast: one
--     cash tap buys AND equips, an owned bait is equipped for free, nothing is ever consumed. The
--     old Shop actions "baitQuote" / "baitBuy" / "baitEquip" / "feastSet" answer Denied "Gone".
--   * WHO GETS THE BAIT BONUS: only a manual slam (x1.5 on a Perfect, x2 with an eligible Royal
--     Feast). An AUTO lift rolls at the base luck (2 or 5), a 100x slam at exactly 100, the tutorial
--     gift rolls no rarity at all; the equipped bait stays on the chain on every route. The Result
--     says both: `baitId` = the bait whose bonus was applied (nil otherwise), `lureId` = the bait on
--     the chain (the equipped one, on every route).
--   * A baited catch is one in-memory profile step like an ordinary catch (nothing is debited, so
--     nothing needs its own data-store write); a purchase stays one durable transaction.
--   * THE ODDS OF THE EXACT FISH: Result.oddsN / oddsText / oddsParts = species (1 in 6) x its
--     rolled rarity x size x mutation x earnings roll, from the weights the server rolled with
--     (the tutorial gift: the earnings roll alone). The kit's own species-plus-rarity caption is
--     Result.variantOddsText (+ variantWeight, variantTotal), saved on the copy as `oddsText`.
--   * Studio preview: "species" id, { size, mutation, tier } forces the next catch (any route);
--     "stock" { id, n } owns (n > 0) or takes away (0) a permanent bait.

-- Phase 18 (FOUR REAL PLOTS PER SERVER; ReplicatedStorage.Ocean.Lots is the shared geometry):
--   * EVERY PLAYER HOLDS ONE LOT, from the moment the player joins until the player leaves: the
--     lowest free lot 1..Lots.count (Studio only: the attribute `StudioLot` on the Ocean folder, when
--     it names a free lot, is the lot of the first player). There is no "pier owner" any more: every
--     session draws on its own lot (`session.lot`) and on no other.
--   * THE ORDER ON JOIN (`assignLot`, synchronous, before anything yields): player attribute `Lot`
--     = k -> `player.RespawnLocation` = that pier's Spawn -> PierBuilder.setOwner(k, userId,
--     displayName). Then the profile loads, its things are drawn through PierBuilder.forLot(k) and
--     the first Snapshot goes out with `snapshot.lot` = k. A character that nevertheless appeared
--     somewhere else (it existed before the lot was given, or the engine picked another spawn) is
--     moved to its own lot's Spawn once (`settleCharacter`; every later respawn is checked too).
--   * No free lot (more players than lots): the player is kicked ("This server is full, please
--     rejoin.") before a profile is loaded or locked.
--   * LEAVING frees the lot at once: PierBuilder.setOwner(k, nil) (the builder shows its stand-in
--     neighbour there) and the next joiner gets the lowest free lot.
--   * POSITION RULES are the player's own lot's: a lift starts near Lots.point(lot, feet marker),
--     training needs Lots.point(lot, pull-up rig). Standing at another lot's marker is "TooFar" /
--     not at the bar. (The bait shop, the tank and a carried catch have no position rule on the
--     server: they only ever read and change the caller's own profile and own lot.)
--   * Money, saves, receipts, passes, pending catches, timers and Studio previews were per player
--     before and stay so: `sessions[player]` / `byUserId[userId]` are the only way to a profile.
--   * A PierBuilder from before phase 18 (no `forLot`): its module-level functions are lot 1, the
--     other lots are not drawn, `setOwner` is skipped and StudioLot is ignored.

-- Phase 22 (records, the featured animal, visible neighbours; data contract in CONTRACT22 decision 2):
--   * RECORDS (Profile "records"): every committed catch (manual, AUTO, 100x, baited, the tutorial
--     gift) is compared with the player's records in `enterPending` (Profile.noteCatch, the saved
--     copy). Result.newRecords = the keys it set (largest / richest / deepest only when an existing
--     record was BEATEN; firstSecret; "biome" with Result.biomeCompleted), Result.recordsBefore,
--     Result.records; snapshot.records. Read-only observations: nothing about money or odds changes.
--   * FEATURED ANIMAL: profile.featured (uid of a tank copy), snapshot.featured, the tank row's
--     `featured`, the exhibit model's attribute `Featured` = true (set right after setExhibit and on
--     every change, never by rebuilding an exhibit), PierBuilder.forLot(k).setFeatured(slot, uid) when
--     the builder has it. Cleared when the copy leaves the tank (Profile.sell / swap / replace / reset).
--   * The RemoteEvent `Showcase` ("feature", uid | nil) / ("favourite", key | nil): validated, rate
--     limited (a bucket of 4, one more every 0.5 s), answered with a Snapshot and Notice "Featured" /
--     "Favourite" (or "Denied" { reason, action }).
--   * PLOT PLAQUE: the favourite record goes to PierBuilder.forLot(k).setRecordPlaque(plaque | nil)
--     (when the builder has it) and to the pier model's attributes RecordKey / RecordTitle /
--     RecordText / RecordSpecies / RecordTier.
--   * ACTIVITY BROADCAST for the other players (replicated player attributes, set only on change,
--     nothing private): Act ("idle" | "charge" | "lift" | "gym" | "carry") with ActAt (server time),
--     LiftSeq (+1 per release) with SlamAt / SlamDepth, CatchAt (the Result), GymRep (+1 per rep,
--     through the GymServer binding: its replies say whether training is active), GymLevel,
--     SlamLevel. `syncAct` derives Act from the session state on every Snapshot.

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
local Lots = require(Ocean:WaitForChild("Lots")) -- (phase 18) the four lots: offsets, Lots.point, Lots.pier, Lots.at
local BigCash = Cash.BigCash
local Profile = require(script.Parent.Profile)
local Store = require(script.Parent.Store)
local LuckyProducts = require(script.Parent.LuckyProducts)
local LuckyShopServer = require(script.Parent.LuckyShopServer)
local GymServer = require(script.Parent.GymServer) -- the owner's Gym-Fix kit (with GymSession beside it)
local BaitService = require(script.Parent.BaitService) -- the owner's Bait-and-Fish kit: permanent bait (with BaitCatalog and RoyalFeast beside it)
local MarketRoute = require(script.Parent.MarketRoute) -- the kit's dispatcher of THE bait shop remote (`Net.Market`)
local RoyalFeast = require(script.Parent.RoyalFeast) -- the Royal Feast pass: passId 0 until the owner sets it

local T = Config.tuning
local L = Config.layout
local MONEY = T.monetization or {}
local PASSES = MONEY.passes or {} -- [key] = { id, robux, name }
local PACKS = MONEY.packs or {} -- [key] = { id, robux, coins }

local LiftService = {}
local tidebound -- optional server activities, bound once after Ocean initializes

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
	baitQuote = true, -- the old Bait Shop (phase 9): gone (phase 17), the shop is the `Market` remote
	baitBuy = true, -- gone
	baitEquip = true, -- gone
	feastSet = true, -- gone
}
local UPGRADE_ACTIONS = { buyCosmic = true, buyAurora = true } -- one idempotent transaction each
-- routes that do not exist any more: Denied "Gone", nothing read, nothing spent, nothing changed
-- (chain reach is never sold; a pull-up bar is bought only through the gym's Quote -> Buy(token);
-- the old 5-rung bait ladder is gone)
-- (phase 17: the old Bait Shop actions too. THE bait shop is the RemoteFunction `Market`.)
local GONE_ACTIONS = { buyChain = true, buyStation = true, buyRig = true, buyBait = true, equipBait = true, baitQuote = true, baitBuy = true, baitEquip = true, feastSet = true }
local FEAST_KEY = RoyalFeast.key -- "feast": the key of Royal Feast on the pass offer / prompt path
local MAX_SEED = 2147483646 -- a roll seed is a whole number 1 .. 2^31 - 2 (CatchMath.resolve)
local SHALLOWS_END = T.zones[2] and (T.zones[2].depth - 1) or 49 -- the deepest metre of the Shallows (the tutorial gift lands there at most)
local PREVIEW_MAX_CHARGES = 9999
local MAX_SLOT_INDEX = 64 -- loose bound for remote arguments; Profile checks the real capacity
local PRICE_REFRESH = 300 -- seconds a fetched Robux price is kept
local BACKGROUND_STEP = 10 -- seconds between autosave / eligibility passes
local ELIGIBLE_REFRESH = 120 -- seconds between policy re-checks of a player
local PIER_REFRESH = 2 -- seconds between checks that every pier model is still the one its holder's things were drawn on
local FULL_MESSAGE = "This server is full, please rejoin." -- the kick text when no lot is free
local SPAWN_SETTLE = 15 -- seconds a fresh character is waited for before its spawn position is checked

local isStudio = RunService:IsStudio()
local rng = Random.new() -- the server's seed source: one private seed per attempt (NextInteger)
local newRandom = Random.new -- seed -> the generator one attempt is resolved with (tests hand in their own)
local gymRng = Random.new() -- when the next x2 XP bonus is offered at the pull-up bar: its own stream
local clock = os.clock -- the monotonic server clock every handler reads (tests supply their own)
local running = false -- the background loops run while this is true (LiftService.stop ends them)

local sessions = {} -- [Player] = session
local byUserId = {} -- [UserId] = session
local loading = {} -- [Player] = true while the profile is being loaded
local events = {} -- [name] = RemoteEvent
local shop = nil -- the LuckyShopServer object (created in start)
local bait = nil -- the BaitService object (created in start)
local marketDispatch = nil -- the kit's MarketRoute dispatcher (created in start): THE bait shop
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
-- (phase 18) the lots: who holds which, from PlayerAdded until PlayerRemoving (with or without a session)
local lotHolder = {} -- [k] = Player
local lotOf = {} -- [Player] = k
local lotApis = {} -- [k] = PierBuilder.forLot(k): the per-lot setters of the pier builder
local lastPier = {} -- [k] = the pier model lot k's things were last drawn on
local pierOf = Lots.pier -- k -> Workspace.Ocean.Piers.Pier<k> | nil (tests hand in their own)
local joinCounter = 0
local nextCatchId = 0 -- one counter for the whole server: a catchId is unique across players (a Decision is matched against the caller's own pending catch)
local started = false
local gymHost = {} -- the adapter the kit's GymServer is bound with (see "the gym" below)
local GYM_SNAPSHOT_EVERY = 1.5 -- seconds: automatic reps come every 0.6 s; the full Snapshot keeps the old pace
local gymGate = nil -- function(remote) -> the event as GymServer sees it (defined with the gym)
local gymShutdown = nil -- what GymServer.bind returned: unbinds the gym (LiftService.stop)
-- (phase 22)
local serverNow = function() -- the replicated server time the activity attributes carry (tests supply their own)
	return workspace:GetServerTimeNow()
end
local wallClock = os.time -- `at` of a record (UTC seconds; tests supply their own)
local lotFeatured = {} -- [k] = the featured uid last announced to lot k's builder (false = none)
local lotPlaque = {} -- [k] = the plaque text last drawn on lot k ("" = none)
local SHOWCASE_BURST = 4 -- Showcase requests a player may send at once ...
local SHOWCASE_REFILL = 0.5 -- ... and one more every this many seconds
local PLAQUE_ATTRIBUTES = { "RecordKey", "RecordTitle", "RecordText", "RecordSpecies", "RecordTier" }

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

-- (phase 22) a player attribute, written only when it changes (never throws)
local function setAttr(player, key, value)
	pcall(function()
		if player:GetAttribute(key) ~= value then
			player:SetAttribute(key, value)
		end
	end)
end

-- (phase 22) what the player is doing, as the other players see it
local function actOf(session)
	local state = session.state
	if state == "Charging" then
		return session.actReleased and "lift" or "charge"
	elseif state == "Pending" then
		if session.actQuiet then
			return "idle" -- respawned while the catch waits: idle until the next activity
		end
		local pending = session.pending
		return (type(pending) == "table" and pending.carrying) and "carry" or "lift"
	end
	return session.gymActive and "gym" or "idle"
end

-- (phase 22) the activity attributes of a session: Act (+ ActAt when it changes), SlamLevel, GymLevel
local function syncAct(session)
	local player = session.player
	local act = actOf(session)
	if session.act ~= act then
		session.act = act
		setAttr(player, "ActAt", serverNow())
		setAttr(player, "Act", act)
	end
	local profile = session.profile
	local okSlam, slam = pcall(Profile.slamLevel, profile.strength)
	if okSlam and type(slam) == "number" then
		setAttr(player, "SlamLevel", slam)
	end
	local gym = profile.gym
	if type(gym) == "table" and Profile.isInteger(gym.level) then
		setAttr(player, "GymLevel", gym.level)
	end
end

-- INCOME SIGN: every owned plot shows its tank's earnings ("+$12.5K/s", the same figure as the
-- owner's HUD) in green over the aquarium, for everybody to see. Drawn by the server (a
-- BillboardGui on the aquarium's water), redrawn with every Snapshot, hidden on a vacant lot.
local INCOME_SIGN = "IncomeSign"
local function incomeSign(k, create)
	local ok, pier = pcall(pierOf, k)
	if not ok or typeof(pier) ~= "Instance" then
		return nil
	end
	local aq = pier:FindFirstChild("Aquarium")
	local water = aq and aq.PrimaryPart
	if not water then
		return nil
	end
	local gui = water:FindFirstChild(INCOME_SIGN)
	if gui or not create then
		return gui
	end
	gui = Instance.new("BillboardGui")
	gui.Name = INCOME_SIGN
	gui.Adornee = water
	gui.Size = UDim2.new(16, 0, 3.4, 0) -- studs: it shrinks with distance like the world around it
	gui.StudsOffsetWorldSpace = Vector3.new(0, water.Size.Y * 0.5 + 4.2, 0) -- over the lid
	gui.LightInfluence = 0
	gui.MaxDistance = 260
	gui.ResetOnSpawn = false
	local text = Instance.new("TextLabel")
	text.Name = "Rate"
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(92, 255, 84)
	text.Text = ""
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(0, 0, 0)
	stroke.Thickness = 3
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = text
	text.Parent = gui
	gui.Parent = water
	return gui
end
local function hideIncome(k)
	local gui = incomeSign(k, false)
	if gui then
		gui.Enabled = false
	end
end
local function showIncome(session)
	local k = session.lot
	if session.profile == nil then
		return
	end
	local ok, rate = pcall(Profile.totalRate, session.profile)
	if not ok or type(rate) ~= "string" then
		return
	end
	-- the hub leaderboards (ServerScriptService.Leaderboards) read these two attributes
	setAttr(session.player, "LbRate", rate) -- $/s now, a digit string
	local best = tonumber(session.profile.bestLanded)
	if best and best == best then
		setAttr(session.player, "LbDepth", math.floor(math.max(0, best)))
	end
	if not k then
		return
	end
	local okShort, short = pcall(Cash.short, rate)
	local words = "+" .. ((okShort and type(short) == "string") and short or ("$" .. BigCash.short(rate))) .. "/s"
	local gui = incomeSign(k, true)
	local label = gui and gui:FindFirstChild("Rate")
	if label then
		if label.Text ~= words then
			label.Text = words
		end
		gui.Enabled = true
	end
end

local function sendSnapshot(session)
	syncAct(session) -- (phase 22) every state change ends in a Snapshot: the activity follows it
	pcall(showIncome, session) -- the green $/s over this player's aquarium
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
	snapshot.lot = session.lot -- (phase 18) the player's own lot, 1..Lots.count (= the player attribute `Lot`)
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
-- a function the pier builder really has under this name (never one made up by a metatable), or nil
local function builderField(name)
	if type(PierBuilder) ~= "table" then
		return nil
	end
	local ok, value = pcall(rawget, PierBuilder, name)
	if ok and type(value) == "function" then
		return value
	end
	return nil
end

-- the per-lot setters of lot k (PierBuilder.forLot(k), asked once per lot), or nil. A builder from
-- before phase 18 has no forLot: its module-level functions are lot 1 and no other lot is drawn.
local function lotApi(k)
	if not PierBuilder or not Lots.valid(k) then
		return nil
	end
	local forLot = builderField("forLot")
	if not forLot then
		return k == 1 and PierBuilder or nil
	end
	local api = lotApis[k]
	if api == nil then
		local ok, result = pcall(forLot, k)
		if ok and type(result) == "table" then
			api = result
			lotApis[k] = api
		else
			warn("[LiftService] PierBuilder.forLot(" .. tostring(k) .. ") failed: " .. tostring(result))
		end
	end
	return api
end

-- one setter of lot k
local function pierCall(k, method, ...)
	local api = lotApi(k)
	if not api then
		return
	end
	local fn = api[method]
	if type(fn) ~= "function" then
		return
	end
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[LiftService] PierBuilder." .. method .. " (lot " .. tostring(k) .. ") failed: " .. tostring(err))
	end
end

-- PierBuilder.setOwner(k, userId | nil, displayName): the lot is claimed (cleared of the stand-in
-- neighbour, the sign says whose it is) or vacant again. Returns whether the builder has it (a
-- builder from before phase 18 has not: it follows the players by itself).
local function pierOwner(k, userId, displayName)
	local setOwner = builderField("setOwner")
	if not setOwner then
		return false
	end
	local ok, err = pcall(setOwner, k, userId, displayName)
	if not ok then
		warn("[LiftService] PierBuilder.setOwner (lot " .. tostring(k) .. ") failed: " .. tostring(err))
	end
	return true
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

-- (phase 18) every show* function draws on ONE lot: `lot` = the lot of the session the profile belongs to
local function showProgress(lot, profile)
	pierCall(lot, "setDial", profile.strength)
	pierCall(lot, "setSign", signText(profile))
	-- the coral arch out at sea stands once the Coral Kingdom (zone 2) is within reach
	pierCall(lot, "setCoralTease", Profile.unlocked(profile) >= 2)
end

-- the slam bar's look (cosmetic: its tier follows Strength by itself, Strength.slam)
local function showSlamLevel(lot, profile)
	pierCall(lot, "setSlamLevel", Profile.slamLevel(profile.strength))
end

-- the bait stall's shelf (PierBuilder.setBait(index, unlocked)): the food on the chain by its
-- catalogue index (0 = a bare chain) and how many foods are unlocked (the others are dimmed)
local function showBait(lot, profile)
	pierCall(lot, "setBait", Profile.baitIndex(profile), Profile.foodsUnlocked(profile))
end

-- the PURCHASED pull-up bar on the plot and the bait on the shop shelf. Called when a profile is
-- shown (load, a rebuilt pier, reset) and from the Studio preview; a purchase calls
-- setRigTier itself. Strength, XP, the training level and cash never get here.
local function showShop(lot, profile)
	pierCall(lot, "setRigTier", Profile.stationInfo(profile).level)
	showBait(lot, profile) -- the equipped food's catalogue index, 0 = bare
end

local function showSlot(lot, profile, slotIndex)
	local slot = profile.slots[slotIndex]
	local speciesId = nil
	local variant = nil
	if slot then
		speciesId = slot.speciesId
		-- (phase 17) the COPY's rarity goes along: tier 1..6 and its name (never the species')
		variant = { uid = slot.uid, evolution = slot.evolution or 0, size = slot.size or "Standard", mutation = slot.mutation or "Natural", tier = slot.tier, tierName = slot.tierName }
		local featured = Profile.featuredUid(profile)
		variant.featured = (featured ~= nil and slot.uid == featured) or nil -- (phase 22) a hint for the builder
	end
	pierCall(lot, "setExhibit", slotIndex, speciesId, variant) -- the last argument: { size = , mutation = , tier = , tierName = , featured = true | nil } | nil
	pierCall(lot, "setDisc", slotIndex, speciesId ~= nil)
end

-- (phase 22) the exhibit model of a slot on lot k (Workspace.Ocean.Piers.Pier<k>.Exhibits.Exhibit<i>), or nil
local function exhibitOf(k, slotIndex)
	local pier = pierOf(k)
	if pier == nil then
		return nil
	end
	local ok, exhibit = pcall(function()
		local exhibits = pier:FindFirstChild("Exhibits")
		return exhibits and exhibits:FindFirstChild("Exhibit" .. slotIndex) or nil
	end)
	return ok and exhibit or nil
end

-- (phase 22) the featured copy on lot k: the attribute `Featured` = true on its exhibit (nil on every
-- other one), and PierBuilder.forLot(k).setFeatured(slot | nil, uid | nil) when it changed
local function showFeatured(lot, profile, force)
	local featured = Profile.featuredUid(profile)
	local featuredSlot = nil
	for i = 1, #profile.slots do
		local slot = profile.slots[i]
		local want = (slot and featured ~= nil and slot.uid == featured) or nil
		if want then
			featuredSlot = i
		end
		local exhibit = exhibitOf(lot, i)
		if exhibit then
			pcall(function()
				if exhibit:GetAttribute("Featured") ~= want then
					exhibit:SetAttribute("Featured", want)
				end
			end)
		end
	end
	local shown = featured or false
	if force or lotFeatured[lot] ~= shown then
		lotFeatured[lot] = shown
		pierCall(lot, "setFeatured", featuredSlot, featured)
	end
end

-- (phase 22) the favourite record on lot k's plaque: PierBuilder.forLot(k).setRecordPlaque(plaque |
-- nil) and the pier model's attributes. Drawn when it changed (or `force`: the profile is drawn
-- again). Returns the plaque (nil = none).
local function showPlaque(lot, profile, force)
	local holder = lotHolder[lot]
	local owner = nil
	if holder then
		owner = holder.DisplayName
		if type(owner) ~= "string" or owner == "" then
			owner = holder.Name
		end
	end
	local ok, plaque = pcall(Profile.plaque, profile, owner)
	if not ok then
		warn("[LiftService] the record plaque could not be made: " .. tostring(plaque))
		plaque = nil
	end
	local text = plaque and (plaque.key .. "|" .. tostring(plaque.text) .. "|" .. tostring(plaque.owner)) or ""
	if not force and lotPlaque[lot] == text then
		return plaque
	end
	lotPlaque[lot] = text
	pierCall(lot, "setRecordPlaque", plaque)
	local pier = pierOf(lot)
	if pier ~= nil then
		local values = {
			RecordKey = plaque and plaque.key or nil,
			RecordTitle = plaque and plaque.title or nil,
			RecordText = plaque and plaque.text or nil,
			RecordSpecies = plaque and plaque.speciesId or nil,
			RecordTier = plaque and plaque.tier or nil,
		}
		for _, name in ipairs(PLAQUE_ATTRIBUTES) do
			pcall(function()
				if pier:GetAttribute(name) ~= values[name] then
					pier:SetAttribute(name, values[name])
				end
			end)
		end
	end
	return plaque
end

-- make the whole pier of that lot show this profile
local function showProfile(lot, profile)
	for i = 1, #profile.slots do
		showSlot(lot, profile, i)
	end
	pierCall(lot, "setMedallion", profile.firstDockDone)
	showShop(lot, profile)
	showSlamLevel(lot, profile)
	showProgress(lot, profile)
	showFeatured(lot, profile, true) -- (phase 22)
	showPlaque(lot, profile, true)
end

-- (phase 18) the session's own lot, and only that one
local function refreshProgress(session)
	showProgress(session.lot, session.profile)
end

local function refreshSlot(session, slotIndex)
	Profile.checkFeatured(session.profile) -- (phase 22) a featured copy that left the tank is not featured any more
	showSlot(session.lot, session.profile, slotIndex)
	pierCall(session.lot, "setMedallion", session.profile.firstDockDone)
	showFeatured(session.lot, session.profile)
end

local function refreshPier(session)
	showProfile(session.lot, session.profile)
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
	showSlamLevel(session.lot, profile)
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

-- pierPoint is pier-local (Config.layout: lot 1, which sits at Config.layout.origin); `lot` is the
-- lot whose twin of that point counts (phase 18: always the caller's own lot)
local function isNear(lot, root, pierPoint, radius)
	local target = Lots.point(lot, L.origin:PointToWorldSpace(pierPoint))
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

-- (phase 10: no world prompt is built by the server any more; see refreshPrompts below)
-- (phase 18: no "owner session", no Pier1 lookup: see "the lots" below)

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

	refreshPrompts()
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

----------------------------------------------------------------------------------------
-- the lots (phase 18): one per player, held from PlayerAdded until PlayerRemoving
----------------------------------------------------------------------------------------

-- "<DisplayName>" for the plot sign (PierBuilder.setOwner)
local function displayNameOf(player)
	local name = player.DisplayName
	if type(name) ~= "string" or name == "" then
		name = player.Name
	end
	return type(name) == "string" and name or tostring(player.UserId)
end

-- the SpawnLocation of lot k (a child `Spawn` of its pier), or nil while the pier is not there
local function spawnOf(k)
	local pier = pierOf(k)
	local spawn = pier and pier:FindFirstChild("Spawn") or nil
	if spawn and spawn:IsA("SpawnLocation") then
		return spawn
	end
	return nil
end

-- the player respawns on the own lot: player.RespawnLocation = that pier's Spawn (set again when
-- the pier was rebuilt). Returns the spawn, or nil when there is none yet.
local function assignSpawn(player, k)
	local spawn = spawnOf(k)
	if spawn and player.RespawnLocation ~= spawn then
		pcall(function()
			player.RespawnLocation = spawn
		end)
	end
	return spawn
end

-- THE SAFETY NET OF THE SPAWN RULE. RespawnLocation is set before the first character is loaded,
-- so the engine itself spawns the player on the own lot. Should a character nevertheless stand on
-- another lot when it appears (it was loaded before the lot was given: a player who was in the
-- server before the game started; or the engine did not honour the spawn), it is moved onto the
-- own Spawn, once, right after it has been placed. A character that is on its own lot is never
-- touched (lot 1's own spawn included).
local function settleCharacter(player, k)
	local character = player.Character
	if typeof(character) ~= "Instance" then
		return -- no character yet (CharacterAdded comes here again); tests: stand-in characters are tables
	end
	task.spawn(function()
		local deadline = os.clock() + SPAWN_SETTLE
		local root = nil
		while os.clock() < deadline do
			if player.Character ~= character or lotOf[player] ~= k then
				return
			end
			root = character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") and character:IsDescendantOf(workspace) then
				break
			end
			root = nil
			task.wait(0.1)
		end
		if not root then
			return
		end
		task.wait(0.2) -- the engine moves a fresh character to its spawn right after parenting it
		if player.Character ~= character or lotOf[player] ~= k or not root:IsDescendantOf(workspace) then
			return
		end
		if Lots.at(root.Position) == k then
			return -- on the own lot: nothing to do
		end
		local spawn = assignSpawn(player, k)
		local target = nil
		if spawn and typeof(spawn.CFrame) == "CFrame" then
			target = spawn.CFrame + Vector3.new(0, 4, 0) -- on the own lot's Spawn, facing the sea like a fresh spawn
		else
			target = CFrame.new(Lots.point(k, L.origin:PointToWorldSpace(L.spawn))) -- no pier model yet: the lot's spawn point
		end
		pcall(function()
			character:PivotTo(target)
		end)
	end)
end

-- a vacant lot: the builder shows its stand-in neighbour there (setOwner(k, nil)). A builder from
-- before phase 18 has no setOwner: its one plot is emptied as it always was (a new profile).
local function vacate(k)
	if not pierOwner(k, nil) then
		showProfile(k, Profile.new(clock()))
	end
	-- (phase 22) nobody's records or featured animal on a vacant lot (setOwner(k, nil) clears the builder's own plaque)
	lotFeatured[k] = nil
	lotPlaque[k] = nil
	pcall(hideIncome, k) -- nobody's earnings over a vacant lot
	local pier = pierOf(k)
	if pier ~= nil then
		for _, name in ipairs(PLAQUE_ATTRIBUTES) do
			pcall(function()
				if pier:GetAttribute(name) ~= nil then
					pier:SetAttribute(name, nil)
				end
			end)
		end
	end
end

-- the lot of a player who has just joined: the lowest free one (Studio: `StudioLot` for the first
-- player). Synchronous: attribute, spawn and the claim on the pier are all in place when this
-- returns, before the profile is loaded, before the first Snapshot and before a character is
-- loaded. Returns the lot, or nil when every lot is taken.
local function assignLot(player)
	local k = lotOf[player]
	if k then
		return k
	end
	if isStudio and next(lotHolder) == nil and not (PierBuilder and not builderField("forLot")) then
		local ok, wanted = pcall(function()
			return Ocean:GetAttribute("StudioLot")
		end)
		if ok and Lots.valid(wanted) then
			k = wanted -- Studio play-test of another lot, alone
		end
	end
	if not k then
		for i = 1, Lots.count do
			if lotHolder[i] == nil then
				k = i
				break
			end
		end
	end
	if not k then
		return nil
	end
	lotHolder[k] = player
	lotOf[player] = k
	pcall(function()
		player:SetAttribute("Lot", k) -- what every client reads (Lots.of / Lots.mine)
	end)
	assignSpawn(player, k)
	pierOwner(k, player.UserId, displayNameOf(player))
	settleCharacter(player, k)
	return k
end

-- the player left (or never got a session): the lot is vacant again, at once
local function freeLot(player)
	local k = lotOf[player]
	if not k then
		return
	end
	lotOf[player] = nil
	if lotHolder[k] == player then
		lotHolder[k] = nil
		vacate(k)
	end
end

-- everything lot k shows, drawn again (a rebuilt pier): its holder's claim and things, or vacant
local function drawLot(k)
	local holder = lotHolder[k]
	if not holder then
		vacate(k)
		return
	end
	pierOwner(k, holder.UserId, displayNameOf(holder))
	local session = sessions[holder]
	if session then
		showProfile(k, session.profile)
	end
end

-- (phase 10) The bait shop and gym use no world ProximityPrompt: the bait stall and the pull-up bar are
-- opened by the client from walk-on pads (PierBuilder's parts tagged OceanPad). What is left here
-- only notices a rebuilt pier (PierBuilder.build() ran again) and draws that lot's things on it;
-- and it keeps every holder's RespawnLocation on the Spawn of the pier that is there now.
local function watchPier()
	if tidebound then tidebound.watch() end
	for k = 1, Lots.count do
		local pier = pierOf(k)
		if pier and pier ~= lastPier[k] then
			local rebuilt = lastPier[k] ~= nil
			lastPier[k] = pier
			if rebuilt then
				drawLot(k)
			end
		end
		local holder = lotHolder[k]
		if pier and holder then
			assignSpawn(holder, k)
		end
	end
end

-- Called after every change of a lot's holder or of what a stall shows, and every PIER_REFRESH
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
	session.actReleased = nil -- (phase 22)
	session.chargeSeq = nil
	session.boost = nil -- a boosted attempt that is not committed costs nothing
	session.baitRun = nil -- nor does a baited one (and a bait is never used up anyway)
	session.auto = nil
	session.rollSeed = nil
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

	-- the specimen: THE SAVED COPY of this catch (its rarity, size, mutation, earnings roll, landing
	-- and uid were fixed when it was caught), exactly as committed; never rebuilt from the species
	local saved = profile.pendingCatch
	local specimen
	if type(saved) == "table" and saved.uid == pending.uid then
		specimen = saved
	elseif type(session.pendingCopy) == "table" and session.pendingCopy.uid == pending.uid then
		specimen = session.pendingCopy -- (the profile's record was settled elsewhere: the copy kept with the Result)
	else
		specimen = { size = pending.size, mutation = pending.mutation, uid = pending.uid, yieldPct = pending.yieldPct, catchMeters = pending.catchMeters }
	end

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
	data.tier = pending.tier -- (phase 17) the copy's rolled rarity, 1..6 and its name
	data.tierName = pending.tierName

	profile.pendingCatch = nil -- docked or released: nothing left to settle
	session.pending = nil
	session.pendingCopy = nil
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
	if session.fusionHold then
		-- A save may have taken the original carried catch. The confirmed
		-- receipt or a later reconciliation clears the hold.
		session.fusionExpired = true
		return
	end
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
		session.pendingCopy = nil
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
	-- the confirmed landing and the base luck are resolved here, from the draft, before anything
	-- changes; the attempt's private seed and (Studio only) what the preview forces go along.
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
			perfect = false,
			stage = zoneIndex,
			depth = depth,
			normalLuck = Profile.baseLuck(draft), -- 2 or 5 (not what is rolled: a paid slam is exactly 100)
			startStrength = draft.strength, -- the Strength this lift starts with: its landing is validated against 2 x this
			landedMeters = LiftService.landedMeters(draft.strength, depth), -- the confirmed whole-metre landing
			specimenUid = draft.nextUid,
			rollSeed = boost.rollSeed, -- the attempt's private seed (nil: LuckyShopServer holds one per serial)
			forced = type(boost.forced) == "table" and boost.forced or nil, -- Studio preview only
		}
	end

	-- the catch of a boosted slam, on the draft: the copy LuckyShopServer resolved (result.catch) is
	-- validated against the attempt (CatchMath.receipt), counted in the journal and left as the
	-- pending catch (the Dock / Release decision follows as for any lift; if it never comes the
	-- catch is settled by Profile.settlePending). Saved in the same write as the one-charge debit.
	-- Nothing is rolled or recalculated here.
	function adapter.applyCatch(draft, attempt, result)
		local fish = type(result) == "table" and result.catch or nil
		if type(fish) ~= "table" or not Config.species[fish.speciesId] or draft.pendingCatch ~= nil then
			return false
		end
		if type(attempt) ~= "table" or fish.uid ~= draft.nextUid or not pcall(CatchMath.receipt, fish, attempt, Profile.cosmicStage(draft)) then
			return false -- not the copy of this attempt's landing: nothing is committed
		end
		if not Profile.recordCatch(draft, fish.speciesId) then
			return false
		end
		local pending = Profile.pendingFrom(fish, { serial = result.serial, boosted = true, paid = true })
		pending.uid = Profile.newUid(draft)
		draft.pendingCatch = pending
		if Profile.isFinite(attempt.depth) then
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

-- The confirmed landing of a lift: the depth it dives to, never more than 2 x the Strength it
-- started with (Strength.reach), whole metres; nil when either is not a usable number.
function LiftService.landedMeters(startStrength, depth)
	local ok, reach = pcall(Cash.Strength.reach, startStrength)
	if not ok or not Profile.isFinite(depth) or depth < 0 then
		return nil
	end
	return math.floor(math.min(depth, reach))
end

-- Bait Shop adapter (the Bait-and-Fish kit's host table): how BaitService reaches the profile.
-- atomic(userId, transform, durable) -> saved | nil, reason   the profile transaction
-- findSession(userId) -> the player's session { player, state, baitRun, previewFeast } | nil
-- options = { studio = function() -> bool, durableCommit = bool (default false) }
-- (The game builds one below; the tests build their own around a test store and stand-in sessions.)
function LiftService.newBaitAdapter(atomic, findSession, options)
	options = options or {}
	local txUser = nil -- the player whose transaction is running (a transform never yields)
	local api = {}

	-- Durable (Store.atomic for a profile backed by the data store): a purchase (it debits cash).
	-- In memory (one step on an isolated draft): equipping, the Feast switch and a baited catch,
	-- which spend nothing (`durableCommit` = true writes the catch durably too).
	function api.atomic(userId, transform, info)
		local durable = true
		if type(info) == "table" then
			if info.kind == "equip" or info.kind == "feast" then
				durable = false
			elseif info.kind == "commit" then
				durable = options.durableCommit == true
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

	-- The single cash tap, validated inside the transaction: the player's session is there, no lift
	-- is in flight, and the price being debited is the catalog price of that bait right now. (No
	-- quote token, no pending confirmation: the kit's one-tap purchase.)
	function api.canShop(_draft, id, serial, price)
		local session = txUser and findSession(txUser) or nil
		local food = BaitService.foods[id]
		return session ~= nil and session.state ~= "Charging" and food ~= nil and food.price == price
			and Profile.isInteger(serial) and serial >= 1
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

	-- nil unless this exact serial is the player's MANUAL attempt with bait / Feast and it is being
	-- committed right now (Begin pinned the bait and Feast; Release started the commit). An AUTO
	-- lift, a 100x slam and a bare lift have no `baitRun`, so they can never be accepted here.
	-- Carries the confirmed landing, the Strength the lift started with, the base luck, the
	-- attempt's private seed and the uid the copy will get.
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
			manual = true,
			auto = false,
			useCharge = false,
			baitId = run.baitId,
			feast = run.feast == true,
			stage = zoneIndex,
			depth = depth,
			normalLuck = Profile.baseLuck(draft), -- 2, or 5 with the Aurora Pearl
			perfect = run.perfect == true,
			startStrength = draft.strength,
			landedMeters = LiftService.landedMeters(draft.strength, depth),
			specimenUid = draft.nextUid,
			rollSeed = run.rollSeed, -- the attempt's private seed (nil: BaitService holds one per serial)
			forced = type(run.forced) == "table" and run.forced or nil, -- Studio preview only
		}
	end

	-- the catch of a baited slam, on the draft: exactly the copy BaitService resolved for this
	-- attempt, validated against it (CatchMath.receipt), counted in the journal, left as the pending
	-- catch, its landing recorded. Nothing is rolled or recalculated here, and nothing of the bait
	-- is touched.
	function api.applyCatch(draft, attempt, fish)
		if type(fish) ~= "table" or not Config.species[fish.speciesId] or draft.pendingCatch ~= nil then
			return false
		end
		if type(attempt) ~= "table" or fish.uid ~= draft.nextUid or not pcall(CatchMath.receipt, fish, attempt, Profile.cosmicStage(draft)) then
			return false
		end
		if not Profile.recordCatch(draft, fish.speciesId) then
			return false
		end
		local pending = Profile.pendingFrom(fish, { baitSerial = attempt.serial, boosted = false, paid = true }) -- paid: caught with a paid-odds item
		pending.uid = Profile.newUid(draft)
		draft.pendingCatch = pending
		-- Only this new-slam branch can advance the counter. A CommitBait retry
		-- returns the old receipt without re-entering applyCatch.
		if options.recordManual and not attempt.feast then
			options.recordManual(draft, pending, attempt.baitId)
		end
		if Profile.isFinite(attempt.depth) then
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
	recordManual = function(draft, fish, lureId)
		if tidebound then tidebound.record(draft, fish, lureId) end
	end,
	durableCommit = type(T.bait) == "table" and T.bait.durableCommit == true, -- (phase 17: false. A baited catch debits nothing)
})

-- The private seed of ONE attempt: a whole number 1 .. 2^31 - 2 from the server's generator, drawn
-- at Begin, never sent to anybody, kept on the attempt through every retry (CatchMath.resolve is
-- deterministic for a seed: a retry resolves the very same copy).
local function drawSeed()
	local ok, seed = pcall(function()
		return rng:NextInteger(1, MAX_SEED)
	end)
	if not ok or not Profile.isInteger(seed) or seed < 1 or seed > MAX_SEED then
		seed = Random.new():NextInteger(1, MAX_SEED)
	end
	return seed
end

-- (phase 22) the slam was released (every route: manual, AUTO, 100x, baited, a charge released by
-- its timer): SlamAt and SlamDepth (how deep this lift dives, whole metres = Result.depth), then
-- LiftSeq + 1, then Act "lift"
local function markRelease(session)
	local profile = session.profile
	local player = session.player
	local okDepth, _, depth = pcall(Profile.fishing, profile)
	session.actReleased = true
	session.actQuiet = nil
	session.liftSeq = (session.liftSeq or 0) + 1
	setAttr(player, "SlamAt", serverNow())
	setAttr(player, "SlamDepth", (okDepth and Profile.isFinite(depth)) and math.floor(depth) or 0)
	setAttr(player, "LiftSeq", session.liftSeq)
	syncAct(session)
end

-- Studio preview: what the NEXT catch is forced to ("species" id, { size, mutation, tier };
-- "yieldTicket" n), as CatchMath.resolve takes it, or nil. Never anything on a live server (the
-- fields are only ever set by the Preview remote, which does not exist there).
local function previewForced(session)
	if not isStudio then
		return nil
	end
	local variant = type(session.forcedVariant) == "table" and session.forcedVariant or nil
	local speciesId = session.forcedSpecies and Config.species[session.forcedSpecies] and session.forcedSpecies or nil
	local ticket = session.forcedYieldTicket
	if not (Profile.isInteger(ticket) and ticket >= 1 and ticket <= 10000) then
		ticket = nil
	end
	if not speciesId and not variant and not ticket then
		return nil
	end
	return {
		speciesId = speciesId,
		tier = variant and variant.tier or nil,
		size = variant and variant.size or nil,
		mutation = variant and variant.mutation or nil,
		yieldTicket = ticket,
	}
end

-- the forced catch was made: the preview applies once
local function clearForced(session)
	session.forcedSpecies = nil
	session.forcedVariant = nil
	session.forcedYieldTicket = nil
end

-- THE ODDS OF EXACTLY THIS FISH (CatchMath.specimenOdds on the saved copy): species (1 in 6) x its
-- rolled rarity x size x mutation x earnings roll, each from the weights the server rolled with;
-- the tutorial gift: the earnings roll alone. nil for a copy that was not rolled in this lift's
-- pool (a Studio override from another biome). Presentation only: a failure costs the caption only.
local function exactOdds(fish)
	local ok, odds = pcall(CatchMath.specimenOdds, fish)
	if ok and type(odds) == "table" and type(odds.text) == "string" and Profile.isFinite(odds.n) and odds.n >= 1 then
		return odds
	end
	return nil
end

-- The Result of a committed lift (every route). `fish` = the SAVED COPY of this catch (the pending
-- catch as committed: speciesId, uid, tier / tierName = the copy's rolled rarity, size, mutation,
-- yieldPct, catchMeters, stage, the kit's caption, flags). info = { seq, zoneIndex (the fished zone),
-- depth, reachDepth, normalLuck (the luck before timing), luckBase, perfect, heldMs, strengthBefore,
-- isNew, first, wantQuick, boosted, auto, baitId (the bait whose bonus was applied), lureId (the
-- bait on the chain), feast, serial, chargesAfter, attempt (for the public receipt) }.
-- Nothing is rolled, granted or saved here: rarity, rate and payout are read from the saved copy.
local function buildResult(session, fish, info, now)
	local profile = session.profile
	local species = Config.species[fish.speciesId]
	local tier = fish.tier -- the COPY's rolled rarity 1..6 (never the species')
	local zoneIndex = info.zoneIndex
	local zone = T.zones[zoneIndex] or T.zones[1]

	-- the result names the zone the creature really lives in (differs from the fished zone only for
	-- a Studio override or the tutorial gift after the preview tool raised Strength)
	local caughtIndex = LuckyOdds.StageOf(species.zone) or zoneIndex
	local caughtZone = T.zones[caughtIndex] or zone

	-- the exact chance of this RARITY in the table that was rolled (variantWeight / variantTotal is
	-- species x rarity; x the pool's species (6, or 9 with the expansion: CatchMath.poolSize) = the
	-- rarity alone). The tutorial gift rolled none: 1.
	local chance = 1
	if fish.gift ~= true and Profile.isFinite(fish.variantWeight) and Profile.isFinite(fish.variantTotal) and fish.variantTotal > 0 then
		chance = math.min(1, fish.variantWeight * CatchMath.poolSize(fish) / fish.variantTotal)
	end
	local percent = 100 * chance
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

	local size = fish.size or "Standard"
	local mutation = fish.mutation or "Natural"
	local _, rawDepth = Profile.reach(profile)
	local lure = info.lureId and Profile.foodAt(info.lureId) or nil
	local exact = exactOdds(fish)
	local luck = (Profile.isFinite(fish.multiplier) and fish.multiplier) or info.luck or info.normalLuck
	-- the kit's public receipt of this copy for this attempt (validated; nil when it cannot be built)
	local receipt = nil
	if type(info.attempt) == "table" then
		local ok, built = pcall(CatchMath.receipt, fish, info.attempt, Profile.cosmicStage(profile))
		receipt = ok and built or nil
	end

	nextCatchId = nextCatchId + 1
	return {
		seq = info.seq,
		catchId = nextCatchId,
		speciesId = species.id,
		name = species.name,
		nickname = species.nickname,
		number = species.number, -- 1..72 (Index order); 73..108 for the species of Expansion 01 (phase 20); 109..198 Beyond Cosmic (phase 28)
		tier = tier, -- the COPY's rolled rarity, 1..6
		tierName = fish.tierName or T.tierNames[tier], -- "Common" .. "Secret"
		size = size, -- "Standard" | "Large" | "Giant" | "Colossal"
		mutation = mutation, -- "Natural" | "Gilded" | "Prismatic" | "Celestial"
		uid = fish.uid, -- the specimen's uid (it keeps it in the tank)
		yieldPct = fish.yieldPct, -- this copy's saved earnings roll: 100 | 115 | 130 | 150 | 175 | 200 | 250 | 300 | 400
		catchMeters = fish.catchMeters, -- the confirmed landing saved with it, whole metres
		rate = Profile.specimenRate(profile, fish, species.id), -- digit string: this COPY's own $/s (its rarity, roll and landing included)
		payout = Profile.releaseValue(profile, species.id, fish), -- digit string: what Release pays
		rawDepth = rawDepth, -- 2 x Strength, exactly
		zoneId = caughtZone.id,
		zoneName = caughtZone.name,
		zoneIndex = caughtIndex,
		slamLevel = Profile.slamLevel(info.strengthBefore), -- the bar that made this lift
		depth = info.depth, -- how deep this lift dived
		reachDepth = info.reachDepth, -- the deepest this Strength reaches (>= depth)
		depthLuck = 1, -- retired (phase 9): depth adds no luck
		pearl = info.normalLuck, -- the old name of normalLuck
		bait = { id = info.lureId, name = lure and lure.name or "Bare chain", luck = info.normalLuck, index = 0 }, -- (kept for old readers: the bait on the chain)
		baitId = info.baitId, -- the bait whose BONUS was applied: a manual baited slam only; nil on AUTO, a 100x slam, the gift, a bare chain
		lureId = info.lureId, -- the bait ON THE CHAIN for this lift (the equipped bait on every route), nil = none: draw this one
		feast = info.feast == true, -- Royal Feast applied to this slam
		auto = info.auto == true, -- an AUTO lift: the base luck alone; never the bait bonus, Perfect or Feast
		luckBase = info.luckBase, -- 2, or 5 with the Aurora Pearl
		timingLuck = CatchMath.timingLuck(info.perfect == true and info.boosted ~= true and info.auto ~= true),
		normalLuck = info.normalLuck, -- the luck before the timing: (base + bait bonus) x Feast on a manual slam, the base on AUTO (a 100x slam: 100)
		luck = luck, -- the luck this lift's rarity was really rolled with
		multiplier = info.boosted == true and LuckyOdds.BOOST or 1, -- 100 on a paid slam, else 1
		boosted = info.boosted == true, -- a paid 100x slam
		serial = info.serial, -- boosted only: the durable serial of the attempt
		chargesAfter = info.chargesAfter, -- boosted only: charges left after this slam
		perfect = info.perfect,
		heldMs = info.heldMs,
		chance = chance, -- 0..1, exact: this RARITY in the table that was rolled
		percent = percent, -- the same in percentage points
		oneIn = oneIn,
		oddsN = exact and exact.n or nil, -- one in oddsN: the true chance of EXACTLY this fish (a double >= 1, unrounded) | nil
		oddsText = exact and exact.text or nil, -- "1 in N" of oddsN: a whole number with thousands separators from 100 up, at most two decimals below | nil
		oddsParts = exact and exact.parts or nil, -- the chances multiplied, each 0..1: { species = 1 / 6, rarity, size, mutation, yield } (the tutorial gift: { yield }) | nil
		variantOddsText = fish.oddsText, -- the kit's own species-plus-rarity caption, exactly as saved on the copy ("1 in 13.33") | nil (the gift)
		variantWeight = fish.variantWeight, -- ... its exact integer weight (the rolled rarity's tickets)
		variantTotal = fish.variantTotal, -- ... of this many (6 species x the rarity total; poolSize x it when present)
		poolSize = fish.poolSize, -- (phase 20) the number of equally likely species (9) when the copy was rolled among nine with the expansion on; nil = 6
		stage = fish.stage, -- the biome index 1..22 of the copy (= zoneIndex)
		depthVersion = fish.depthVersion, -- 2
		mapVersion = fish.mapVersion, -- (phase 28) 3 on every new catch (nil = a copy from before Beyond Cosmic)
		gift = fish.gift == true or nil, -- the one free tutorial gift (no species or rarity was rolled)
		receipt = receipt, -- the kit's public receipt (CatchMath.receipt): { serial, uid (text), id (kit id), speciesId, name, tier (name), oddsText, variantWeight, variantTotal, stage, biomeName, catchMeters, minPerSecond, cashPerSecond, size, mutation, yieldPct, multiplier } | nil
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
	local seconds = session.carryOverride or tonumber(T.timing.carryTimeout) -- (the Studio preview "carryTimeout" is the caller's own)
	if not Profile.isFinite(seconds) or seconds <= 0 then
		seconds = 180
	end
	pending.carrying = true
	session.actQuiet = nil -- (phase 22) carrying is an activity again (Act "carry")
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
	session.pendingCopy = type(session.profile.pendingCatch) == "table" and Store.copy(session.profile.pendingCatch) or nil -- the saved copy this Result shows
	session.state = "Pending"
	session.actReleased = nil -- (phase 22) Act "lift" now comes from the pending state
	session.chargeSeq = nil
	session.boost = nil
	session.baitRun = nil
	session.auto = nil
	session.rollSeed = nil
	session.attemptId = session.attemptId + 1

	-- (phase 22) the records this catch sets (every route ends here, once per committed catch):
	-- read-only observations of the saved copy. A failure costs the records only, never the catch.
	do
		local profile = session.profile
		local copy = profile.pendingCatch
		if type(copy) == "table" and copy.uid == result.uid then
			local ok, listed, before, completed = pcall(Profile.noteCatch, profile, copy, wallClock())
			if ok then
				result.newRecords = listed
				result.recordsBefore = before
				result.biomeCompleted = completed
				if listed then
					showPlaque(session.lot, profile) -- the favourite record may have changed
				end
			else
				warn("[LiftService] the records of a catch could not be noted: " .. tostring(listed))
			end
		end
		local okView, view = pcall(Profile.recordsView, profile)
		result.records = okView and view or nil
	end

	-- a committed reward always survives a presentation failure: nobody answers -> auto-resolved
	armDecision(session, result, T.timing.decisionTimeout + (result.baitRun and 36 or 0))

	-- a landing that unlocked a bait shows on the stall's shelf (of the player's own lot)
	do
		local unlocked = Profile.foodsUnlocked(session.profile)
		if unlocked ~= session.foodsShown then
			session.foodsShown = unlocked
			showBait(session.lot, session.profile)
		end
	end

	setAttr(player, "CatchAt", serverNow()) -- (phase 22) the catch arrives (other players: the cube breach)
	send("Result", player, result)
	sendSnapshot(session)
end

-- An ordinary lift (a manual slam without a bait bonus, an AUTO lift, the tutorial gift):
-- Charging -> Pending. The ONLY place an ordinary reward is chosen, through the ONE resolve path
-- (CatchMath.resolve; the gift: CatchMath.firstKoi). Called at most once per charge because both
-- callers require state == "Charging" and this function leaves that state before returning. Never
-- spends a slam charge and never touches the bait.
local function commit(session, heldMs, wantQuick, now)
	local profile = session.profile
	local seq = session.chargeSeq

	local strengthBefore = profile.strength
	local reachDepth = Profile.reach(profile) -- the landing depth: 2 x Strength (at least 10 m)
	-- the zone this lift fishes (the deepest reached, or the earlier one the player picked) and how
	-- deep it dives there
	local zoneIndex, depth = Profile.fishing(profile)
	local first = profile.catches == 0
	local forced = previewForced(session) -- Studio preview only
	-- the one free tutorial gift: the very first catch (unless the Studio preview forces a species)
	local gift = first and not (forced and forced.speciesId)

	-- the scripted first catch always celebrates as a Perfect. A plain manual slam: L = base x (1.5
	-- on a Perfect). An AUTO lift (Begin with { auto = true }) has no timing: the base alone, and
	-- (phase 17) never the bait bonus: the equipped bait stays on the chain and adds nothing.
	local auto = session.auto == true
	local perfect = first or (not auto and CatchMath.isPerfect(heldMs))
	local luckBase = Profile.baseLuck(profile) -- 2, or 5 with the Aurora Pearl
	local uid = profile.nextUid -- the uid this copy will get
	local landed = LiftService.landedMeters(strengthBefore, depth) -- the confirmed whole-metre landing
	local seed = session.rollSeed or drawSeed() -- the attempt's private seed (fixed at Begin)

	local attempt, ok, fish
	if gift then
		attempt = {
			kind = "Tutorial", tutorialPending = true, serial = profile.catches + 1,
			startStrength = strengthBefore, landedMeters = landed and math.min(landed, SHALLOWS_END) or nil, specimenUid = uid,
		}
		ok, fish = pcall(function()
			-- ONE draw: the ordinary earnings ticket 1..10000 (no species, rarity, size or mutation is
			-- rolled for the gift), from the attempt's private seed
			local generator = if newRandom == Random.new then Random.new(seed) else newRandom(seed, nil, attempt)
			local tickets = { yieldTicket = generator:NextInteger(1, 10000) }
			if forced and forced.yieldTicket then
				tickets.yieldTicket = forced.yieldTicket
			end
			return CatchMath.firstKoi(uid, tickets, attempt)
		end)
	else
		attempt = {
			kind = auto and "Auto" or "Manual", serial = profile.catches + 1,
			startStrength = strengthBefore, landedMeters = landed, stage = zoneIndex,
			normalLuck = luckBase, perfect = perfect and not auto, specimenUid = uid, rollSeed = seed, forced = forced,
		}
		ok, fish = pcall(CatchMath.resolve, attempt, newRandom)
	end
	if not ok or type(fish) ~= "table" then
		-- no confirmed landing or an attempt the kit cannot vouch for: nothing is resolved, nothing is
		-- saved, and there is NO fallback fish. The charge ends; the player is whole.
		warn("[LiftService] a catch could not be resolved: " .. tostring(fish))
		cancelCharge(session)
		deny(session, "CatchFailed", { seq = seq })
		sendSnapshot(session)
		return
	end
	if forced then
		clearForced(session)
	end

	local isNew = Profile.logCount(profile, fish.speciesId) == 0
	if T.strengthPerLift >= 1 then
		Profile.addStrength(profile, T.strengthPerLift) -- 0 since phase 3: lifts give no Strength
	end
	Profile.recordCatch(profile, fish.speciesId)
	Profile.recordLanding(profile, depth) -- the confirmed landing: the depth record
	Profile.newUid(profile) -- (= uid: the copy keeps it)
	-- a catch a reconcile folded in that nobody has decided on yet is settled first, never overwritten
	if profile.pendingCatch ~= nil then
		Profile.settlePending(profile, now)
	end
	-- THE SAVED COPY, until docked or released: every later money path reads this record
	profile.pendingCatch = Profile.pendingFrom(fish, { boosted = false })
	local invite
	if tidebound and not auto and not gift and not first then
		invite = tidebound.record(profile, profile.pendingCatch, (Profile.baitEquipped(profile)))
	end

	local result = buildResult(session, profile.pendingCatch, {
		seq = seq,
		zoneIndex = zoneIndex,
		depth = depth,
		reachDepth = reachDepth,
		normalLuck = luckBase,
		luck = LuckyOdds.Multiplier(luckBase, perfect and not auto, false), -- (shown for the gift, which rolls no rarity: the base x the Perfect it celebrates as)
		perfect = perfect,
		heldMs = heldMs,
		strengthBefore = strengthBefore,
		isNew = isNew,
		first = first,
		wantQuick = wantQuick,
		boosted = false,
		auto = auto,
		luckBase = luckBase,
		lureId = (Profile.baitEquipped(profile)), -- the bait on the chain (no bonus on this route)
		feast = false,
		attempt = attempt,
	}, now)

	result.baitRun = invite
	if profile.strength ~= strengthBefore then
		refreshProgress(session)
		announceLevel(session, result.slamLevel)
	end
	enterPending(session, result)
end

-- A paid 100x slam: Charging -> Pending through LuckyShopServer:CommitSlam, which resolves the
-- catch at exactly 100 (CatchMath.resolve, kind "Charge": six equally likely species of the
-- confirmed landing, then the rarity) and saves it together with the one-charge debit in ONE atomic
-- write. Hold timing is ignored; (phase 23) a paid slam is ALWAYS graded a Perfect, decided here for
-- this route only (Result.perfect = true; it adds no luck: the roll stays exactly 100, timingLuck 1).
-- The equipped bait stays on the chain and adds nothing. Yields. `now` is not used: the Result is
-- stamped when the save has landed. On any
-- failure the charge is kept and the player is back to Idle with Notice "Denied" ("Unavailable" |
-- "NoCharges" | "SaveFailed").
local function commitBoosted(session, now)
	local player = session.player
	local profile = session.profile
	local boost = session.boost
	boost.committing = true -- from here on Cancel, timers and a second Release are ignored

	local seq = session.chargeSeq
	local strengthBefore = profile.strength
	local reachDepth = Profile.reach(profile) -- the landing depth: 2 x Strength (at least 10 m)
	local zoneIndex, depth = Profile.fishing(profile)
	local first = profile.catches == 0
	local luckBase = Profile.baseLuck(profile)
	local normalLuck = LuckyOdds.BOOST -- a paid slam is exactly 100: it bypasses bait, Feast and Perfect
	local landed = LiftService.landedMeters(strengthBefore, depth)

	-- the attempt's private seed and (Studio) what the preview forces: fixed once for this attempt,
	-- outside the retryable transaction (a retry with the same serial resolves the same copy)
	if boost.rollSeed == nil then
		boost.rollSeed = session.rollSeed or drawSeed()
	end
	if boost.forced == nil then
		boost.forced = previewForced(session) or false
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
		session.rollSeed = nil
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
	if boost.forced then
		clearForced(session)
	end

	local result = buildResult(session, pending, { -- the saved copy of this slam
		seq = seq,
		zoneIndex = last.stage or zoneIndex,
		depth = last.depth or depth,
		reachDepth = reachDepth,
		normalLuck = normalLuck,
		perfect = true, -- (phase 23) a paid slam always counts as a Perfect (the server's rule for this route; no x1.5)
		heldMs = 0,
		strengthBefore = strengthBefore,
		isNew = Profile.logCount(profile, species.id) <= 1,
		first = first,
		wantQuick = false,
		boosted = true,
		auto = false,
		luckBase = luckBase,
		lureId = (Profile.baitEquipped(profile)), -- the bait on the chain (a 100x slam bypasses and preserves it)
		feast = false,
		serial = last.serial,
		chargesAfter = last.chargesAfter,
		attempt = { serial = last.serial, startStrength = strengthBefore, landedMeters = landed },
	}, clock())
	enterPending(session, result)
end


----------------------------------------------------------------------------------------
-- remote handlers (everything from the client is untrusted)
----------------------------------------------------------------------------------------
-- A MANUAL slam with the equipped bait, Royal Feast or both: Charging -> Pending through
-- BaitService:CommitBait, which resolves the catch at (base + bait bonus) x Perfect x Feast
-- (CatchMath.forBaitService) and writes it with `lastSlam` in ONE profile step. NOTHING of the bait
-- is consumed: it is still equipped afterwards, for good. Yields (the live policy / pass checks).
--   * the player is not eligible any more, Feast ownership is not confirmed, or the attempt is
--     refused: the lift runs as a plain bare-chain manual lift (`commit`), with the same seed;
--   * only when baited catches are written durably (Config.tuning.bait.durableCommit): a write that
--     may or may not have landed ("Reconcile", after one retry with the SAME serial) ends in Idle
--     with Notice "Denied" "SaveFailed"; a write that did land is folded in later by
--     Profile.reconcile, once: its catch, never a second roll.
local function commitBaited(session, heldMs, wantQuick, now)
	local player = session.player
	local profile = session.profile
	local run = session.baitRun
	run.committing = true -- from here on Cancel, timers, shop requests and a second Release are ignored
	run.perfect = CatchMath.isPerfect(heldMs)

	local seq = session.chargeSeq
	local strengthBefore = profile.strength
	local reachDepth = Profile.reach(profile)
	local zoneIndex, depth = Profile.fishing(profile)
	local landed = LiftService.landedMeters(strengthBefore, depth)

	-- the attempt's private seed and (Studio) what the preview forces: fixed once for this attempt
	if run.rollSeed == nil then
		run.rollSeed = session.rollSeed or drawSeed()
	end
	if run.forced == nil then
		run.forced = previewForced(session) or false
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

	local species = last and Config.species[last.speciesId or last.id] or nil
	local pending = profile.pendingCatch
	if not species or type(pending) ~= "table" or pending.baitSerial ~= run.serial then
		if reason == "Reconcile" then
			-- nobody knows whether the write landed: nothing more may be rolled for this attempt
			session.baitRun = nil
			session.auto = nil
			session.state = "Idle"
			session.chargeSeq = nil
			session.rollSeed = nil
			session.attemptId = session.attemptId + 1
			deny(session, "SaveFailed", { bait = true, serial = run.serial, seq = seq })
			sendSnapshot(session)
			return
		end
		-- nothing was written: a plain bare-chain manual lift instead (the same attempt, the same seed)
		session.baitRun = nil
		if reason == "Unavailable" then
			task.spawn(refreshEligible, session) -- the cached answers were too kind: ask again
			task.spawn(refreshFeast, session)
		end
		commit(session, heldMs, wantQuick, clock())
		return
	end
	if run.forced then
		clearForced(session)
	end

	local food = pending.baitId and Profile.foodAt(pending.baitId) or nil
	local luckBase = last.base or Profile.baseLuck(profile)
	local result = buildResult(session, pending, { -- the saved copy of this slam
		seq = seq,
		zoneIndex = pending.stage or zoneIndex,
		depth = last.depth or depth,
		reachDepth = reachDepth,
		normalLuck = LuckyOdds.BaitMultiplier(luckBase, food and food.bonus or 0, false, pending.feast == true),
		perfect = run.perfect == true,
		heldMs = heldMs,
		strengthBefore = strengthBefore,
		isNew = Profile.logCount(profile, species.id) <= 1,
		first = false,
		wantQuick = wantQuick,
		boosted = false,
		auto = false,
		luckBase = luckBase,
		baitId = pending.baitId, -- the bait whose bonus was applied
		lureId = pending.baitId or (Profile.baitEquipped(profile)), -- the bait on the chain: still equipped, nothing was used up
		feast = pending.feast == true,
		attempt = { serial = run.serial, startStrength = strengthBefore, landedMeters = landed },
	}, clock())
	if tidebound and not pending.feast then result.baitRun = tidebound.offer(profile) end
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
	-- an AUTO lift: the base luck alone (a false claim can only lose the bait, Feast and Perfect bonus)
	local auto = options ~= nil and options.auto == true and not boosted
	local extra = nil
	if boosted then
		extra = { boosted = true, seq = seq }
	end
	local function refuseBegin(reason)
		deny(session, reason, extra)
		sendSnapshot(session)
	end

	if session.fusionHold then return refuseBegin("Busy") end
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
	if not isNear(session.lot, root, L.feetMarker, L.stationRadius) then -- the feet marker of the player's OWN lot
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
	-- the private seed of this attempt (CatchMath.resolve): drawn now, never sent, kept through retries
	local seed = drawSeed()
	if boost then
		boost.rollSeed = seed
	end

	-- A MANUAL slam gets the bonus of the equipped bait and Royal Feast, when the player may use
	-- paid-odds items (the cached policy answer; BaitService asks again, live, at commit). Pinned
	-- here, so nothing can change under the lift. Never an AUTO lift (phase 17, the kit's rule: the
	-- bait stays on the chain and adds nothing), never a 100x slam, never the tutorial gift.
	local run = nil
	if not boosted and not auto and session.profile.catches > 0 and session.eligible == true then
		local baitId = Profile.baitEquipped(session.profile)
		local feast = Profile.feastOn(session.profile) and session.feastOwned == true
		if baitId or feast then
			run = { serial = Profile.nextSlamSerial(session.profile), seq = seq, baitId = baitId, feast = feast, committing = false, rollSeed = seed }
		end
	end

	session.state = "Charging"
	session.actReleased = nil -- (phase 22) Act "charge" until the release
	session.actQuiet = nil
	session.chargeSeq = seq
	session.beginAt = now
	session.boost = boost
	session.baitRun = run
	session.auto = auto
	session.rollSeed = seed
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
			if session.baitRun and session.baitRun.committing then
				return
			end
			if livingRoot(player) then
				markRelease(session) -- (phase 22) the meter ran out: the slam is released by itself
				if session.baitRun then
					-- (phase 17) the meter ran out on a manual slam with bait: it is still that slam
					-- (never a Perfect: maxMs), and nothing is spent by it
					commitBaited(session, fullMs, false, clock())
					return
				end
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

	markRelease(session) -- (phase 22) LiftSeq + 1, SlamAt, SlamDepth, Act "lift" (every route)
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
		commitBaited(session, held, wantQuick == true, now) -- the bait transaction (nothing is consumed)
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
	if session.fusionHold then deny(session, "Busy") return end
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
		-- (phase 22) every reply of the gym says whether training runs: Act "gym" / back to idle
		local session = sessions[player]
		if session and type(state) == "table" then
			local active = state.active == true
			if session.gymActive ~= active then
				session.gymActive = active
				syncAct(session)
			end
		end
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

-- alive, at the pull-up station of the player's OWN plot (the distance rule the old Train handler
-- used; phase 18: one rig per lot, so several players train at the same time, each at their own),
-- not busy with a slam, an undecided catch or a purchase, and past the tutorial (the first catch docked)
function gymHost.canUse(player, _view)
	local session = sessions[player]
	if not session or session.state ~= "Idle" or session.pending ~= nil or session.buying then
		return false
	end
	if session.profile.firstDockDone ~= true then
		return false
	end
	local root = livingRoot(player)
	return root ~= nil and isNear(session.lot, root, L.training, L.trainRadius)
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
		-- (phase 22) the other players see the rep: GymRep + 1 (GymLevel follows in syncAct)
		session.gymActive = true
		session.gymReps = (session.gymReps or 0) + 1
		setAttr(player, "GymLevel", gym.level)
		setAttr(player, "GymRep", session.gymReps)
		syncAct(session)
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
		session.gymActive = false -- (phase 22) back to idle (or to the lift that stopped the training)
		syncAct(session)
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
		pierCall(session.lot, "setRigTier", gym.barId) -- the player's own plot shows the purchased bar
		showProgress(session.lot, profile)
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
-- Every pool is the LuckyOdds pool a catch is rolled in: { stage, outcomes = six equally likely species
-- { id, kitId, name, weight = 1, percent }, total = 6, multiplier, rarity = { outcomes = six rarities
-- { tier, tierIndex, weight, basePerSecond, percent }, total }, variants = { outcomes = the 36 pairs, total } }.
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
			local luck = Profile.luck(profile, mods)
			local charges = Profile.charges(profile)
			-- the loadout of the next manual slam: the pools of the offer are the pools it is rolled in
			local ok, result = pcall(shop.Offer, shop, player, key, stage, { base = luck.base, bonus = luck.bonus, feast = luck.feast })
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
					offer.luck = luck -- { base, bonus, feast, normal, perfect, auto (= base), boosted = 100 }: the luck behind the three tables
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

-- FREE 100x LUCK SLAMS (rewards such as joining the group). `rewardKey` is a fixed id per reward
-- ("group:<id>"): it is saved beside the purchase history in the Lucky Shop bucket, together with
-- the charge in ONE atomic save, so a reward is granted once per account (other servers, retries
-- and lost acknowledgements included: Profile.reconcile folds such a bucket in like a receipt).
local function hasReward(profile, rewardKey)
	local b = type(profile) == "table" and profile.LuckyShop or nil
	return type(b) == "table" and type(b.receipts) == "table" and b.receipts[rewardKey] ~= nil
end

-- nil = no profile yet (still loading)
function LiftService.rewardClaimed(player, rewardKey)
	local session = sessions[player]
	if not session then
		return nil
	end
	return hasReward(session.profile, rewardKey)
end

-- Grants one charge once. May yield (the save). Returns ok, status:
--   true, "Granted" | false, "Claimed" | "NotReady" (no profile yet) | "Busy" | "SaveFailed"
function LiftService.grantFreeSlam(player, rewardKey)
	local session = sessions[player]
	if not session or type(rewardKey) ~= "string" or #rewardKey == 0 then
		return false, "NotReady"
	end
	if hasReward(session.profile, rewardKey) then
		return false, "Claimed"
	end
	if session.rewarding then
		return false, "Busy"
	end
	local userId = player.UserId
	if not Store.canGrant(userId) then
		return false, "SaveFailed" -- no durable save right now: never hand out a reward that could be lost
	end
	local function apply(profile)
		if type(profile.LuckyShop) ~= "table" then
			profile.LuckyShop = { charges = 0, minis = {}, receipts = {} }
		end
		local b = profile.LuckyShop
		if type(b.receipts) ~= "table" then
			b.receipts = {}
		end
		if b.receipts[rewardKey] ~= nil or not Profile.isInteger(b.charges) or b.charges < 0 then
			return false
		end
		b.charges += 1
		b.receipts[rewardKey] = { key = "freeSlam", productId = 0, results = {}, reward = rewardKey, at = os.time() }
		return true
	end
	session.rewarding = true
	local ok = false
	local info = Store.started and Store.info(userId) or nil
	if info and info.saved == true then
		local saved = Store.atomic(userId, function(draft)
			if not apply(draft) then
				return nil -- nothing is written
			end
			return draft
		end)
		ok = saved ~= nil and hasReward(saved, rewardKey)
	else
		ok = apply(session.profile) -- a session-only profile (Studio): changed in memory
	end
	session.rewarding = nil
	if sessions[player] ~= session then
		return false, "NotReady" -- left meanwhile
	end
	if not ok then
		return false, hasReward(session.profile, rewardKey) and "Claimed" or "SaveFailed"
	end
	notifyGrant(userId, rewardKey, { kind = "slam", key = "freeSlam", count = 1, charges = Profile.charges(session.profile) }, false)
	return true, "Granted"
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
			refreshPrompts()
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
-- THE Bait Shop (phase 17, the owner's Bait-and-Fish kit): the RemoteFunction `Net.Market`, bound
-- once through the kit's MarketRoute. BaitService decides; the host functions below map the kit's
-- callbacks onto this game's session, profile lock and profile.
--   InvokeServer(op, id, displayedPrice) -> state | quote | nil, reason
--     "read" | "buy", id, price | "equip", id | "setFeast", bool | "details", id or "royal_feast"
-- After a committed change the pier's shelf is redrawn and the player gets a Snapshot and a Notice:
--   "Bought" { kind = "bait", id, name, price, permanent = true, equipped = true } (a real purchase)
--   "Equipped" { kind = "bait", id, name } (a free switch) | "Equipped" { kind = "feast", on }
-- Buying never opens anything: no quote, no token, no confirmation.
----------------------------------------------------------------------------------------

-- Run fn behind any atomic write of this player that is in flight (the Store's gate, like every
-- remote) and hand its results back to the invoking thread. fn may yield.
local function whenIdleResults(userId, fn)
	local thread = coroutine.running()
	local finished, waiting, results = false, false, nil
	Store.whenIdle(userId, function()
		results = table.pack(pcall(fn))
		finished = true
		if waiting then
			task.spawn(thread)
		end
	end)
	if not finished then
		waiting = true
		coroutine.yield()
	end
	if not results[1] then
		warn("[LiftService] the bait shop failed: " .. tostring(results[2]))
		return nil, "Unavailable"
	end
	return table.unpack(results, 2, results.n)
end

-- Partial rollback is safe. Stored evolution rates remain active when either
-- attribute on ReplicatedStorage.Ocean is false. Never publish preview grants.
function LiftService.bindTidebound()
	local folder = assert(ReplicatedStorage:FindFirstChild("Tidebound"), "Missing Tidebound")
	local remote = folder:FindFirstChild("Action") or Instance.new("RemoteFunction")
	remote.Name = "Action"
	local runtime = require(script.Parent.TideboundRuntime)
	tidebound = runtime.bind({
		remote = remote, store = Store, Profile = Profile, Cash = Cash, species = Config.species, now = serverNow,
		guid = function() return HttpService:GenerateGUID(false) end,
		session = function(player) return sessions[player] end,
		whenIdle = whenIdleResults,
		enabled = function(key) return Ocean:GetAttribute(key .. "Enabled") ~= false end,
		mount = function() return require(script.Parent.FusionStation).mount() end,
		changed = function(session, fused, positions)
			if fused then
				if session.pending and session.pending.carrying and not session.profile.pendingCatch then
					session.pending, session.pendingCopy, session.state = nil, nil, "Idle"
					session.attemptId += 1
				end
				if positions then
					for _, index in ipairs(positions) do refreshSlot(session, index) end
				else
					refreshPier(session)
				end
				if session.fusionExpired then
					session.fusionExpired = nil
					if session.pending then autoResolve(session) return end
				end
			end
			sendSnapshot(session)
		end,
	})
	remote.Parent = folder
end

local marketHost = {}

-- session, rate limit and timing: nothing but a read while a lift is in flight (the lift keeps its
-- bait and its Feast) or while a purchase of the player is being saved (onMarket lets ONE "buy"
-- through at a time and marks it with session.buying: that purchase itself is available)
function marketHost.available(player, op)
	local session = accept(player)
	if not session then
		return false
	end
	if op == "read" then
		return true
	end
	return session.state ~= "Charging" and (op == "buy" or not session.buying)
end

-- under the player's operation lock (the Store's gate); the session is checked again inside
function marketHost.locked(player, fn)
	local session = sessions[player]
	if not session then
		return nil, "Unavailable"
	end
	return whenIdleResults(player.UserId, function()
		if sessions[player] ~= session then
			return nil, "Unavailable"
		end
		return fn()
	end)
end

-- the trusted live profile, income settled up to now (so `cash` is the exact wallet)
function marketHost.snapshot(player)
	local session = sessions[player]
	if not session then
		return nil
	end
	Profile.accrue(session.profile, clock())
	return session.profile
end

-- the Details quote: the landing the next lift would record, the base luck (2 | 5) and the trusted
-- context (the fished zone, which species are in the player's log). Never the final landing.
function marketHost.oddsContext(player, profile)
	local zoneIndex, depth = Profile.fishing(profile)
	local zone = Profile.zoneAt(zoneIndex)
	local target = LiftService.landedMeters(profile.strength, depth)
	return target, Profile.baseLuck(profile), {
		zone = { index = zone.index, id = zone.id, name = zone.name },
		seen = function(creatureId)
			return Profile.logCount(profile, creatureId) >= 1
		end,
	}
end

-- the Details path is the server's own quote (BaitService:Quote): always there, always current
function marketHost.disclosuresReady(_player)
	return true
end

-- Market(op, id, displayedPrice): THE bait shop remote. Yields (policy, pass, the purchase save).
local function onMarket(player, op, id, displayedPrice)
	if not marketDispatch or type(op) ~= "string" then
		return nil, "Invalid"
	end
	local session = sessions[player]
	if not session then
		return nil, "Unavailable"
	end
	local before = session.profile.bait
	local beforeSerial = type(before) == "table" and type(before.lastPurchase) == "table" and before.lastPurchase.serial or 0
	local buying = op == "buy"
	if buying then
		if session.buying then
			return nil, "Unavailable" -- one purchase at a time
		end
		session.buying = true
	end
	local ok, state, why = pcall(marketDispatch, player, op, id, displayedPrice)
	if buying and sessions[player] == session then
		session.buying = nil
	end
	if not ok then
		warn("[LiftService] the bait shop failed: " .. tostring(state))
		return nil, "Unavailable"
	end
	if sessions[player] ~= session then
		return nil, "Unavailable"
	end
	if op == "read" or op == "details" then
		return state, why
	end
	if state ~= nil then
		-- a committed change: the shelf, a Snapshot, a Notice
		local profile = session.profile
		showBait(session.lot, profile)
		if op == "setFeast" then
			if id == true then
				session.feastOwned = true -- Roblox has just confirmed it (BaitService:FeastAccess)
			end
			sendSnapshot(session)
			send("Notice", player, "Equipped", { kind = "feast", on = id == true })
		else
			local food = Profile.foodAt(id)
			local last = type(profile.bait) == "table" and profile.bait.lastPurchase or nil
			sendSnapshot(session)
			if buying and type(last) == "table" and last.serial ~= beforeSerial and last.id == id and last.alreadyOwned ~= true then
				send("Notice", player, "Bought", { kind = "bait", id = id, name = food and food.name or id, price = last.cost, permanent = true, equipped = true })
			else
				send("Notice", player, "Equipped", { kind = "bait", id = id, name = food and food.name or id })
			end
		end
	else
		if why == "Unavailable" and (op == "buy" or op == "equip" or (op == "setFeast" and id == true)) then
			task.spawn(refreshEligible, session) -- the cached policy answer may be stale
		end
		sendSnapshot(session) -- nothing changed: re-sync the client
	end
	return state, why
end

-- Shop(action, value):
--   "buyTrail" id | "equipTrail" id | nil | "equipMini" miniId | nil
--   "buyCosmic" (no value; an optional whole number = the rank meant) | "buyAurora" (no value)
--   "offer" key -> ShopOffer(key, offer | nil) | "prompt" key -> the Roblox purchase prompt
--     (key "feast" = the Royal Feast pass)
--   "baitQuote" | "baitBuy" | "baitEquip" | "feastSet" (the old Bait Shop: RETIRED in phase 17, THE
--   bait shop is the `Market` RemoteFunction above) | "buyBait" | "equipBait" | "buyChain" |
--   "buyStation" | "buyRig": GONE. A stale client's request is answered with Denied "Gone" and a
--   Snapshot (a "baitQuote" also with BaitOffer(id, nil), so an old client stops waiting); nothing
--   is read from it, nothing is spent and nothing changes.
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
		if action == "baitQuote" and type(index) == "string" and #index <= 40 then
			send("BaitOffer", player, index, nil) -- the retired quote path: no quote, ever
		end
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
	if session.fusionHold then deny(session, "Busy") return end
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

-- (phase 22) Showcase("feature", uid | nil) / Showcase("favourite", key | nil): the featured animal
-- of the tank and the record shown on the plot plaque. Presentation only (never money), allowed in
-- every state. A bucket of SHOWCASE_BURST requests refilled every SHOWCASE_REFILL seconds: the first
-- request over it gets Denied "TooFast" (+ Snapshot), the next ones are ignored until it refills.
-- Success: a Snapshot, then Notice "Featured" { uid, slot, speciesId } | "Favourite" { key, plaque }.
-- Refusal: Notice "Denied" { reason, action = "feature" | "favourite" } and a Snapshot; reasons
-- "BadArguments" | "NotInTank" | "UnknownKey" | "NoRecord" | "TooFast".
local function onShowcase(player, action, value)
	local session, now = accept(player)
	if not session then
		return
	end
	if session.fusionHold then deny(session, "Busy") return end
	local kind = action == "favourite" and "favourite" or "feature"
	local bucket = session.showcase
	if not bucket then
		bucket = { tokens = SHOWCASE_BURST, at = now }
		session.showcase = bucket
	end
	if now > bucket.at then
		bucket.tokens = math.min(SHOWCASE_BURST, bucket.tokens + (now - bucket.at) / SHOWCASE_REFILL)
	end
	bucket.at = math.max(bucket.at, now)
	if bucket.tokens < 1 then
		if not bucket.warned then
			bucket.warned = true
			deny(session, "TooFast", { action = kind })
			sendSnapshot(session)
		end
		return
	end
	bucket.tokens = bucket.tokens - 1
	bucket.warned = nil
	local profile = session.profile
	local function refused(reason)
		deny(session, reason, { action = kind })
		sendSnapshot(session)
	end
	if action == "feature" then
		local ok, reason, slotIndex = Profile.setFeatured(profile, value)
		if not ok then
			refused(reason)
			return
		end
		showFeatured(session.lot, profile)
		sendSnapshot(session)
		local slot = slotIndex and profile.slots[slotIndex] or nil
		send("Notice", player, "Featured", { uid = profile.featured, slot = slotIndex, speciesId = slot and slot.speciesId or nil })
	elseif action == "favourite" then
		local ok, reason = Profile.setFavourite(profile, value)
		if not ok then
			refused(reason)
			return
		end
		local plaque = showPlaque(session.lot, profile)
		sendSnapshot(session)
		send("Notice", player, "Favourite", { key = profile.records.favourite, plaque = plaque })
	else
		refused("BadArguments")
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
	if session.fusionHold then deny(session, "Busy") return end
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
		tier = sold.tier, -- the sold COPY's rarity 1..6
		tierName = sold.tierName,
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
--   "species" id | nil, { size = , mutation = , tier = } | nil   the next catch (any route) is this
--                            creature (and size / mutation / rarity: tier = a name "Common" .. "Secret" or 1..6);
--                            a species that does not live at the landing is stamped at its own biome's entry depth
--   "strength" n | "reset"
--   "station" n            own the pull-up bar n (clamped 1..#Strength.bars = 20; no cash, Strength and level stay)
--   "gymLevel" n           set the shown training level (1 or more; the XP meter restarts at 0)
--   "coins" n              a number (floored, clamped to 2^53 - 1) or a canonical digit string (exact)
--   "cosmic" n             own Cosmic rank 0..3            ("chain" is ignored: there is no chain)
--   "receipt" key           runs THE receipt handler (LiftService.processReceipt) with a made-up
--                            receipt for the product `key` (pearl_1 .. slam_10, pack1 .. pack4) and a
--                            new PurchaseId every call: the real grant path, no Roblox purchase dialog
--   "pass" key, bool        own / do not own a game pass for this session (Roblox is not asked again)
--   "eligible" bool | nil   override the policy answer for this session (nil = ask Roblox again)
--   "charges" n             set the saved 100x slam charges (0..9999)
--   "fill" id | nil, { size = , mutation = , tier = } | nil   every empty tank slot gets that creature (default: the starter)
--   "stock" { id, n }       (phase 17) own (n > 0) or no longer own (n = 0) a permanent bait; also { id, owned = bool }
--   "carryTimeout" n | nil  the caller's carry deadline in seconds (3..3600) from the next Carry on; nil = the configured 180
--   "yieldTicket" n | nil   (phase 12) the earnings ticket 1..10000 of the NEXT catch, once; nil = the server's roll
local function onPreview(player, action, value, extra)
	if not isStudio then
		return
	end
	local session, now = accept(player)
	if not session then
		return
	end
	if session.fusionHold then deny(session, "Busy") return end

	if action == "species" then
		if value == nil then
			session.forcedSpecies = nil
			session.forcedVariant = nil
		elseif type(value) == "string" and Config.species[value] and (not Cash.isExpansion(value) or Config.expansionEnabled()) then
			session.forcedSpecies = value -- consumed by the next ordinary commit
			session.forcedVariant = nil
			if type(extra) == "table" then
				local size = table.find(Cash.sizes, extra.size) and extra.size or nil
				local mutation = table.find(Cash.mutations, extra.mutation) and extra.mutation or nil
				local tier = Cash.tierName(extra.tier) or Cash.tierName(extra.tierName) or Cash.tierName(extra.rarity) -- (phase 17) the copy's rarity
				if size or mutation or tier then
					session.forcedVariant = { size = size, mutation = mutation, tier = tier }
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
		local ok = Profile.setStation(session.profile, value) -- the OWNED pull-up bar, clamped 1..20 (no cash)
		if not ok then
			deny(session, "BadArguments")
			return
		end
		showShop(session.lot, session.profile) -- the bar on the player's plot follows the owned bar
		showProgress(session.lot, session.profile)
		refreshPrompts()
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
		session.previewPass = {}
		session.baitRun = nil
		session.auto = nil
		session.rollSeed = nil
		session.pendingCopy = nil
		session.forcedVariant = nil
		session.previewFeast = nil
		session.gymLevel = Profile.gymInfo(session.profile).level
		session.sold = {} -- (uids start again with the new profile)
		session.attemptId = session.attemptId + 1 -- kills any running timer
		refreshPier(session)
		refreshPrompts()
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
		showBait(session.lot, session.profile)
		sendSnapshot(session)
	elseif action == "stock" then
		-- (phase 17) a bait is permanent: { id, n } owns it (n > 0) or takes it away (n = 0); { id, owned = bool } says it directly. No cash.
		local ok = type(value) == "table" and ((type(value.owned) == "boolean" and Profile.setOwned(session.profile, value.id, value.owned)) or (value.owned == nil and Profile.setStock(session.profile, value.id, value.n)))
		if not ok then
			deny(session, "BadArguments", { action = "stock" })
			return
		end
		showBait(session.lot, session.profile)
		sendSnapshot(session)
	elseif action == "aurora" then
		local ok = Profile.setAurora(session.profile, value)
		if not ok then
			deny(session, "BadArguments", { action = "aurora" })
			return
		end
		sendSnapshot(session)
	elseif action == "carryTimeout" then
		-- the caller's carry deadline for every Carry from now on: seconds (clamped 3..3600), or nil
		-- = the configured Config.tuning.timing.carryTimeout again. For testing the timeout.
		-- (phase 18: kept on the caller's session, so one tester's preview never changes another player's deadline)
		if value ~= nil and not Profile.isFinite(value) then
			deny(session, "BadArguments", { action = "carryTimeout" })
			return
		end
		session.carryOverride = value ~= nil and math.clamp(value, 3, 3600) or nil
		sendSnapshot(session)
	elseif action == "fill" then
		-- every EMPTY tank slot gets one creature: `value` (a species id; default the starter, the
		-- cheapest one) as `extra` = { size, mutation } (default Standard / Natural). No cash.
		local speciesId = nil
		if value == nil then
			local firstZone = T.zones[1]
			local starter = Config.creatures[firstZone.id] and Config.creatures[firstZone.id][1]
			speciesId = starter and starter.id or nil
		elseif type(value) == "string" and Config.species[value] and (not Cash.isExpansion(value) or Config.expansionEnabled()) then
			speciesId = value -- (phase 20) a new species only while the expansion is on
		end
		if not speciesId then
			deny(session, "BadArguments", { action = "fill" })
			return
		end
		local variant = {}
		if type(extra) == "table" then
			variant.size = table.find(Cash.sizes, extra.size) and extra.size or nil
			variant.mutation = table.find(Cash.mutations, extra.mutation) and extra.mutation or nil
			variant.tier = Cash.tierName(extra.tier) or Cash.tierName(extra.tierName) or Cash.tierName(extra.rarity) -- (phase 17) default: the species' legacy tier
		end
		for i = 1, #session.profile.slots do
			if not session.profile.slots[i] then
				-- a made-up v2 copy at the entry depth of the creature's own biome (Profile.previewCopy)
				Profile.dock(session.profile, now, i, speciesId, Profile.previewCopy(speciesId, variant))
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
	if session.state == "Pending" then
		session.actQuiet = true -- (phase 22) a respawn shows idle until the next activity
	end
	sendSnapshot(session)
end

-- (phase 18) a character of a lot holder appeared: it belongs on the holder's own lot (the engine
-- puts it there through RespawnLocation; `settleCharacter` checks it once it has been placed).
-- Connected at PlayerAdded, with or without a session.
local function onLotCharacter(player)
	local k = lotOf[player]
	if k then
		assignSpawn(player, k)
		settleCharacter(player, k)
	end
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
	-- (phase 18) THE LOT FIRST, before anything yields: attribute `Lot`, RespawnLocation and the
	-- claim on the pier are in place before the profile is loaded, before the first Snapshot and
	-- before the engine loads a character. No free lot: the player is kicked, nothing is loaded.
	local lot = assignLot(player)
	if not lot then
		warn("[LiftService] no free lot for player " .. tostring(player.UserId) .. ": kicked")
		pcall(function()
			player:Kick(FULL_MESSAGE)
		end)
		return
	end
	local lotConnection = nil
	pcall(function()
		lotConnection = player.CharacterAdded:Connect(function()
			onLotCharacter(player)
		end)
	end)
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
		return -- (the player keeps the lot while in the server: it is freed on leaving)
	end
	if type(profile) ~= "table" then
		if lotConnection and not stillHere then
			lotConnection:Disconnect()
		end
		return -- the player left while loading (the lot was freed by onPlayerRemoving)
	end
	if not stillHere or sessions[player] then
		if not sessions[player] then
			task.spawn(Store.release, userId)
		end
		if lotConnection and not stillHere then
			lotConnection:Disconnect()
		end
		return
	end
	if lotOf[player] ~= lot then
		-- (cannot happen: the lot is only freed when the player leaves) never run a session without its lot
		task.spawn(Store.release, userId)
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
		lot = lot, -- (phase 18) the player's own lot 1..Lots.count: everything of this session is drawn there and its position rules are that lot's
		carryOverride = nil, -- Studio preview "carryTimeout": this player's carry deadline in seconds (nil = Config.tuning.timing.carryTimeout)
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
		baitRun = nil, -- { serial, seq, baitId, feast, committing, rollSeed, .. }: the charge in progress is a MANUAL slam with bait / Feast
		auto = nil, -- the charge in progress is an AUTO lift
		rollSeed = nil, -- the private seed of the charge in progress (drawn at Begin, never sent)
		pendingCopy = nil, -- the saved copy the pending Result shows
		feastOwned = false, -- Royal Feast ownership as Roblox last answered (false until asked)
		previewFeast = nil, -- Studio preview override of that answer
		promptAt = nil,
		decisionTimer = 0, -- number of the last deadline timer armed for a pending catch (see armDecision)
		sold = {}, -- [uid] = true: specimens sold from the tank this visit (a repeated Tank "sell" pays nothing)
	}
	sessions[player] = session
	byUserId[userId] = session
	if lotConnection then
		table.insert(session.connections, lotConnection)
	end

	-- the player's things on the player's own lot (the lot was claimed when the player joined)
	showProfile(lot, session.profile)
	refreshPrompts()

	table.insert(session.connections, player.CharacterAdded:Connect(function()
		Store.whenIdle(userId, function()
			onCharacterAdded(player)
		end)
	end))

	updateAttributes(session)
	-- (phase 22) the activity broadcast starts at zero (Act / ActAt / SlamLevel / GymLevel: syncAct)
	setAttr(player, "LiftSeq", 0)
	setAttr(player, "GymRep", 0)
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
		freeLot(player) -- (phase 18) a player without a session (still loading, load failed) held a lot too
		return
	end
	local userId = player.UserId
	if session.act ~= "idle" then
		session.act = "idle" -- (phase 22) leaving: idle
		setAttr(player, "ActAt", serverNow())
		setAttr(player, "Act", "idle")
	end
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
		if not session.fusionHold then pcall(Profile.settlePending, session.profile, clock()) end
	end)
	task.spawn(Store.release, userId)

	-- (phase 18) the lot is vacant again at once (PierBuilder.setOwner(k, nil): the stand-in
	-- neighbour); nobody inherits anything: every other player keeps the own lot
	freeLot(player)
	refreshPrompts()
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
-- options = { players, marketplace, policy, remotes, clock, rng (the seed source: NextInteger),
-- random (function(seed) -> { NextInteger }: the generator an attempt is resolved with),
-- feast (a RoyalFeast-shaped table), isStudio, store (Store option overrides), noPier, noLoops,
-- pierOf (function(k) -> the pier model of lot k | nil, instead of Lots.pier) }.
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
	serverNow = options.serverTime or serverNow -- (phase 22) the activity attributes' clock
	wallClock = options.wallClock or wallClock -- (phase 22) `at` of a record
	rng = options.rng or rng
	newRandom = options.random or newRandom -- tests: function(seed) -> { NextInteger = function(_, low, high) -> ticket }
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
	shop.random = options.random -- (phase 17) the generator a paid slam is resolved with (nil = Random.new)
	-- the Bait Shop on top of the same profile: the kit's BaitService with the game's adapter, the
	-- same policy gate, and RoyalFeast for the pass id (tests hand in their own with options.feast)
	bait = BaitService.new(baitAdapter, {
		feast = options.feast or RoyalFeast,
		players = Players,
		policy = policyGate,
		marketplace = MarketplaceService,
		rng = options.rng,
		random = options.random,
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
	if type(options.pierOf) == "function" then
		pierOf = options.pierOf
	end

	if not options.noPier and not options.noLoops then
		local ok, why = pcall(LiftService.bindTidebound)
		if not ok then warn("[LiftService] Tidebound unavailable: " .. tostring(why)) end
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
	connect("Showcase", onShowcase) -- (phase 22) the featured animal and the favourite record

	-- THE bait shop (phase 17): the kit's MarketRoute, bound ONCE to the RemoteFunction `Market`
	-- (created by Remotes.setup) with the host functions above. No other route buys, equips or
	-- switches anything of the Bait Shop.
	local marketRemote = Remotes.get("Market")
	if marketRemote then
		marketDispatch = MarketRoute(bait, marketHost)
		marketRemote.OnServerInvoke = onMarket
	else
		warn("[LiftService] missing remote Market")
	end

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
			if not session.fusionHold then pcall(Profile.settlePending, session.profile, clock()) end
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
	if tidebound then tidebound.destroy() tidebound = nil end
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
	table.clear(lotHolder)
	table.clear(lotOf)
	table.clear(lotApis)
	table.clear(lastPier)
end

-- tests: one pass of the pier watch right now (a rebuilt pier is redrawn, spawns are re-pointed)
function LiftService.watchPiers()
	refreshPrompts()
end

-- tests / debug: the lot a player holds (nil = none), and who holds which: { [k] = userId }
function LiftService.lotOf(player)
	return lotOf[player]
end

function LiftService.lots()
	local out = {}
	for k, holder in pairs(lotHolder) do
		out[k] = holder.UserId
	end
	return out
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
