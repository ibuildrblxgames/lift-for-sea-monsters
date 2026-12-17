--!nonstrict
-- SERVER5 working tool (Edit mode only, NOT part of the game): integration cases for ZHarness.
-- Each case starts a fresh LiftService (cloned modules, stand-in services) and drives it through
-- its remotes exactly as a client would.

local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
local PENDING = Enum.ProductPurchaseDecision.NotProcessedYet

-- every field the live (phase 4) snapshot had and the current HUD / Controller read
local LIVE_SNAPSHOT = {
	"serverTime", "strength", "depth", "fishDepth", "coins", "rate", "pearl", "bait",
	"level", "station", "nextStation", "rig", "nextRig", "zone", "zonesUnlocked", "nextZone", "capacity", "slots",
	"log", "firstDockDone", "state", "quickUnlocked", "repsToGate", "gate", "studio",
}
local NEW_SNAPSHOT = { "luck", "lucky", "passes", "autoAllowed", "trails", "xpPerRep", "saved", "saveMode", "aurora", "baitShop" }
local LIVE_RESULT = {
	"seq", "catchId", "speciesId", "name", "number", "tier", "tierName", "rate", "zoneId", "zoneName", "zoneIndex",
	"slamLevel", "depth", "reachDepth", "depthLuck", "pearl", "bait", "timingLuck", "luck", "perfect", "heldMs",
	"chance", "oneIn", "strengthBefore", "strengthAfter", "isNew", "first", "quick", "releasedAt", "minDecisionAt", "nearMiss",
}

-- phase 7 additions
local CASH_SNAPSHOT = { "milli", "rawDepth", "cosmic" }
-- phase 8 additions (`chain` is gone)
local GYM_SNAPSHOT = { "gym", "slam" }
local CASH_RESULT = { "size", "mutation", "rate", "payout", "uid", "rawDepth" }
local SOVEREIGN = "72-Prismwake-Sovereign"

local cases = {}

local function zeros(lead, count)
	return lead .. string.rep("0", count)
end

local function open(t, options)
	local folder = t.H.sandbox(t.server, t.shared)
	local w = t.H.world(folder, options)
	function w.close()
		w.stop()
		folder:Destroy()
	end
	return w
end

-- join, do the scripted first lift and dock it (training and Quick need the first dock)
local function ready(w, userId)
	local p = w.join(userId or 41)
	w.lift(p, 1, 0.5)
	w.decide(p, "Dock", 1)
	return p
end

cases["01 join: the snapshot is a superset of the live one; the session fallback warns once"] = function(t)
	local w = open(t)
	local p = w.join(41)
	local snap = w.last("Snapshot", p)
	t.check(snap ~= nil, "a snapshot on join")
	for _, field in ipairs(LIVE_SNAPSHOT) do
		t.check(snap[field] ~= nil, "snapshot." .. field)
	end
	for _, field in ipairs(NEW_SNAPSHOT) do
		t.check(snap[field] ~= nil, "snapshot." .. field)
	end
	for _, field in ipairs(CASH_SNAPSHOT) do
		t.check(snap[field] ~= nil, "snapshot." .. field)
	end
	for _, field in ipairs(GYM_SNAPSHOT) do
		t.check(snap[field] ~= nil, "snapshot." .. field)
	end
	t.equal(snap.coins, "0", "coins: a digit string")
	t.equal(snap.milli, 0, "milli")
	t.equal(snap.rate, "0", "rate: a digit string")
	t.equal(snap.depth, 10, "depth")
	t.equal(snap.rawDepth, 0, "rawDepth")
	t.equal(snap.chain, nil, "no chain in the snapshot")
	t.equal(snap.cosmic.enabled, true, "cosmic.enabled")
	t.equal(snap.cosmic.stage, 0, "cosmic.stage")
	t.equal(snap.cosmic.multiplier, 1, "cosmic.multiplier")
	t.equal(snap.cosmic.next.stage, 1, "cosmic.next.stage")
	t.equal(snap.station.level, 1, "station.level")
	t.equal(snap.nextStation.price, "250", "the next bar's price: a digit string")
	t.equal(snap.nextStation.level, 2, "nextStation.level")
	t.equal(snap.nextStation.at, nil, "no Strength threshold on a bar")
	t.equal(snap.gym.barId, 1, "gym.barId")
	t.equal(snap.gym.level, 1, "gym.level")
	t.equal(snap.gym.xp, 0, "gym.xp")
	t.equal(snap.gym.needed, 120, "gym.needed")
	t.equal(snap.slam.tier, 1, "slam.tier")
	t.equal(snap.baitShop.items[1].price, "40", "a food price: a digit string (phase 12: the kit's $40)")
	t.equal(snap.lucky.products.pack4.coins, "1000000", "cash pack amounts are digit strings")
	t.equal(snap.studio, true, "studio")
	t.equal(snap.saved, false, "saved")
	t.equal(snap.saveMode, "session", "saveMode")
	t.equal(snap.state, "Idle", "state")
	t.equal(snap.strength, 0, "strength")
	t.equal(snap.capacity, 8, "capacity")
	t.equal(#snap.slots, 8, "slots")
	t.equal(snap.pearl, 2, "pearl = luck.normal")
	t.equal(snap.bait.index, 0, "bait.index (kept for old readers)")
	t.equal(snap.bait.name, "Bare chain", "bait.name")
	t.equal(snap.nextBait, nil, "nextBait is gone")
	t.equal(snap.baitsOwned, nil, "baitsOwned is gone")
	t.equal(snap.aurora.owned, false, "aurora.owned")
	t.equal(snap.aurora.price, "500", "aurora.price")
	t.equal(snap.luck.base, 2, "luck.base")
	t.equal(snap.luck.bonus, 0, "luck.bonus")
	t.equal(snap.luck.feast, false, "luck.feast")
	t.equal(snap.luck.normal, 2, "luck.normal")
	t.equal(snap.luck.perfect, 3, "luck.perfect")
	t.equal(snap.luck.auto, 2, "luck.auto")
	t.equal(snap.luck.boosted, 100, "luck.boosted")
	t.equal(snap.lucky.charges, 0, "lucky.charges")
	t.equal(snap.lucky.eligible, true, "lucky.eligible after the policy answered")
	t.equal(snap.lucky.secretSeen, false, "lucky.secretSeen")
	t.equal(next(snap.lucky.minis), nil, "lucky.minis empty")
	local count, kinds = 0, {}
	for key, product in pairs(snap.lucky.products) do
		count = count + 1
		kinds[product.kind] = (kinds[product.kind] or 0) + 1
		t.check(type(product.id) == "number" and product.id > 0, key .. " id")
		t.equal(product.configured, true, key .. " configured")
	end
	t.equal(count, 14, "6 products + 4 passes + 4 packs")
	t.equal(kinds.pearl, 3, "pearl products")
	t.equal(kinds.slam, 3, "slam products")
	t.equal(kinds.pass, 4, "passes")
	t.equal(kinds.cash, 4, "packs")
	t.equal(snap.passes.sweep, false, "passes.sweep")
	t.equal(snap.autoAllowed, false, "autoAllowed")
	t.equal(snap.trails.equipped, nil, "trails.equipped")
	t.equal(w.count("Notice", p, "SaveWarning"), 1, "one SaveWarning notice")
	t.equal(w.notice(p, "SaveWarning").reason, "NoDataStore", "its reason")
	t.equal(#w.warnings, 1, "the Store warned once")
	local q = w.join(42)
	w.join(43)
	t.equal(#w.warnings, 1, "still one Store warning with three players")
	t.equal(w.count("Notice", q, "SaveWarning"), 1, "each player is told once")
	w.snap(p)
	w.snap(p)
	t.equal(w.count("Notice", p, "SaveWarning"), 1, "never repeated")
	t.equal(p.attributes.MiniBuddy, nil, "no MiniBuddy attribute")
	w.close()
end

cases["02 lifts: scripted first catch, TooEarly, Dock, ordinary rolls use the one formula, Perfect x1.5"] = function(t)
	local w = open(t)
	local p = w.join(41)
	local first = w.lift(p, 1, 0.5)
	t.check(first ~= nil, "a Result")
	for _, field in ipairs(LIVE_RESULT) do
		t.check(first[field] ~= nil, "result." .. field)
	end
	for _, field in ipairs(CASH_RESULT) do
		t.check(first[field] ~= nil, "result." .. field)
	end
	t.equal(first.size, "Standard", "the scripted first catch is Standard")
	t.equal(first.mutation, "Natural", "and Natural")
	t.equal(first.rate, "1", "Sunstar Koi: $1/s, a digit string")
	t.equal(first.payout, "20", "release payout: 20 s of its rate")
	t.equal(first.seq, 1, "seq")
	t.equal(first.first, true, "first")
	t.equal(first.perfect, true, "the first catch celebrates as a Perfect")
	t.equal(first.number, 1, "the scripted first catch is creature 1")
	t.equal(first.boosted, false, "boosted")
	t.equal(first.multiplier, 1, "multiplier")
	t.equal(first.serial, nil, "serial")
	t.equal(first.pearl, 2, "pearl")
	t.equal(first.depthLuck, 1, "depthLuck is retired")
	t.equal(first.normalLuck, 2, "normalLuck")
	t.equal(first.luck, 3, "luck")
	t.equal(first.luckBase, 2, "luckBase")
	t.equal(first.baitId, nil, "no food")
	t.equal(first.feast, false, "no Feast")
	t.equal(first.auto, false, "not an AUTO lift")
	t.equal(first.timingLuck, 1.5, "timingLuck")
	t.equal(first.autoDock, 1, "autoDock")
	t.near(first.chance, w.CatchMath.tierOdds(first.luck)[first.tier], "chance = tierOdds", 1e-12)
	local snap = w.last("Snapshot", p)
	t.equal(snap.state, "Pending", "Pending")
	t.equal(snap.pending.catchId, first.catchId, "snapshot.pending")
	w.fire("Begin", p, 2)
	t.equal(w.denied(p), "PendingCatch", "no lift while a catch is undecided")
	w.fire("Decision", p, first.catchId, "Dock", 1)
	t.equal(w.denied(p), "TooEarly", "TooEarly")
	t.check(w.notice(p, "Denied").retryIn > 0, "retryIn")
	w.decide(p, "Release") -- the scripted first catch is docked whatever was asked
	t.equal(w.notice(p, "Docked").slot, 1, "Docked")
	snap = w.snap(p)
	t.equal(snap.state, "Idle", "Idle")
	t.equal(snap.slots[1].speciesId, first.speciesId, "slot 1")
	t.equal(snap.firstDockDone, true, "firstDockDone")
	t.equal(snap.log[first.speciesId], 1, "journal")
	t.equal(snap.rate, first.rate, "rate")
	-- ordinary lifts: the tier is CatchMath.rollTier(U, luck) with luck = bait x depth luck (x 1.5)
	local seq = 2
	for _, case in ipairs({ { 0.5, 0.5 }, { 0.7, 1.0 }, { 0.93, 0.5 }, { 0.999, 1.0 }, { 0.99999, 1.0 } }) do
		seq = seq + 1
		w.U = case[1]
		local result = w.lift(p, seq, case[2])
		local perfect = case[2] == 1.0
		t.equal(result.seq, seq, "seq " .. seq)
		t.equal(result.perfect, perfect, "perfect at hold " .. case[2])
		t.equal(result.luck, perfect and 3 or 2, "luck")
		t.equal(result.tier, w.CatchMath.rollTier(case[1], result.luck), "tier at U " .. case[1])
		t.equal(result.speciesId, w.CatchMath.odds(1, result.luck)[result.tier].id, "species")
		t.near(result.chance * 100, w.CatchMath.odds(1, result.luck)[result.tier].percent, "chance = displayed percent", 1e-9)
		t.equal(result.boosted, false, "not boosted")
		t.equal(result.first, false, "not first")
		t.equal(result.payout, w.Cash.BigCash.mulSmall(result.rate, 20), "payout = 20 x rate")
		w.decide(p, "Release")
		t.equal(w.notice(p, "Released").coins, result.payout, "Released pays the payout shown, a digit string")
	end
	t.equal(w.LiftService.getProfile(p).LuckyShop.charges, 0, "no charges were ever involved")
	w.close()
end

cases["03 passes: Preview pass, Roblox ownership on join, the purchase-finished event; training and slots"] = function(t)
	local w = open(t)
	local passes = w.Config.tuning.monetization.passes
	local p = ready(w, 41)
	w.move(p, "training")
	w.reps(p, 5) -- five 0.6 s reps = two kit reps (phase 12)
	t.equal(w.notice(p, "Trained").strength, 2, "two kit reps without the pass: 2 Strength")
	t.equal(w.notice(p, "Trained").xp, 20, "20 XP")
	w.wait(2)
	w.clear()
	w.fire("Preview", p, "pass", "strong", true)
	local granted = w.notice(p, "Granted")
	t.equal(granted.kind, "pass", "Granted kind")
	t.equal(granted.key, "strong", "Granted key")
	w.reps(p, 5)
	t.equal(w.notice(p, "Trained").strength, 6, "strong doubles the Strength of the reps: 2 + 4")
	t.equal(w.notice(p, "Trained").xp, 60, "and their XP: 20 + 40")
	local snap = w.snap(p)
	t.equal(snap.passes.strong, true, "passes.strong")
	t.equal(snap.xpPerRep, 2, "xpPerRep")
	t.equal(snap.gym.xpGain, 20, "gym.xpGain")
	t.equal(snap.strength, 6, "strength")
	local rate = snap.rate
	w.fire("Preview", p, "pass", "rich", true)
	t.equal(w.snap(p).rate, w.Cash.BigCash.mulSmall(rate, 2), "rich doubles the tank income")
	w.fire("Preview", p, "pass", "rich", false)
	t.equal(w.snap(p).rate, rate, "and back")
	w.fire("Preview", p, "pass", "sweep", true)
	t.equal(w.snap(p).autoAllowed, true, "sweep allows AUTO")
	w.fire("Preview", p, "pass", "space", true)
	snap = w.snap(p)
	t.equal(snap.capacity, 11, "space: capacity 11")
	t.equal(#snap.slots, 11, "11 slots")
	w.fire("Preview", p, "pass", "nope", true)
	t.equal(w.denied(p), "BadArguments", "unknown pass")
	w.fire("Preview", p, "pass", "rich", "yes")
	t.equal(w.denied(p), "BadArguments", "not a boolean")
	-- a catch can be docked in slot 11
	w.move(p, "station")
	local result = w.lift(p, 2, 0.5)
	w.decide(p, "Dock", 11)
	t.equal(w.notice(p, "Docked").slot, 11, "docked in slot 11")
	t.equal(w.snap(p).slots[11].speciesId, result.speciesId, "slot 11")
	w.lift(p, 3, 0.5)
	w.decide(p, "Dock", 12)
	t.equal(w.denied(p), "BadSlot", "no slot 12")
	w.fire("Decision", p, w.last("Result", p).catchId, "Release")
	-- a pass bought in the experience counts at once (the server event)
	local q = w.join(42)
	t.equal(w.last("Snapshot", q).passes.strong, false, "q has no pass")
	w.market.PromptGamePassPurchaseFinished:Fire(q, passes.strong.id, false)
	t.equal(w.snap(q).passes.strong, false, "a closed prompt grants nothing")
	w.market.PromptGamePassPurchaseFinished:Fire(q, passes.strong.id, true)
	t.equal(w.snap(q).passes.strong, true, "purchase finished")
	t.equal(w.notice(q, "Granted").key, "strong", "Granted notice")
	-- a pass Roblox says the player owns is there right after joining
	w.owns[passes.rich.id] = true
	w.owns[passes.space.id] = true
	local r = w.join(43)
	local joined = w.last("Snapshot", r)
	t.equal(joined.passes.rich, true, "owned pass on join")
	t.equal(joined.capacity, 11, "owned space pass on join")
	t.equal(joined.passes.sweep, false, "not owned")
	w.close()
end

cases["04 shop: bait ladder, stations, trails, Mini Buddy, offers, prompts, policy"] = function(t)
	local w = open(t)
	local money = w.Config.tuning.monetization
	local p = ready(w, 41)
	w.fire("Preview", p, "coins", 1e9)
	-- the old 5-rung ladder is gone: nothing is bought, nothing is equipped
	w.fire("Shop", p, "buyBait", 2)
	t.equal(w.denied(p), "Gone", "buyBait is gone")
	w.fire("Shop", p, "equipBait", 1)
	t.equal(w.denied(p), "Gone", "equipBait is gone")
	t.equal(w.count("Notice", p, "Bought"), 0, "nothing was bought")
	t.equal(w.count("Notice", p, "Equipped"), 0, "nothing was equipped")
	local snap = w.snap(p)
	t.equal(snap.bait.index, 0, "bait.index (kept for old readers)")
	t.equal(snap.baitsOwned, nil, "no baitsOwned")
	t.equal(snap.pearl, 2, "pearl = luck.normal")
	t.equal(snap.luck.boosted, 100, "luck.boosted")
	-- the old station routes are gone: nothing to buy there, nothing charged
	local before = w.snap(p)
	local boughtSoFar = w.count("Notice", p, "Bought")
	w.fire("Shop", p, "buyStation")
	t.equal(w.denied(p), "Gone", "buyStation is Denied Gone")
	t.equal(w.notice(p, "Denied").action, "buyStation", "Denied.action")
	w.fire("Shop", p, "buyRig")
	t.equal(w.denied(p), "Gone", "the old name too")
	t.equal(w.count("Notice", p, "Bought"), boughtSoFar, "nothing was bought")
	local after = w.snap(p)
	t.equal(after.station.level, 1, "still the free bar, whatever the wallet")
	t.equal(after.nextStation.price, "250", "the next bar and its one price are on the snapshot")
	t.check(w.Cash.BigCash.compare(after.coins, before.coins) >= 0, "nothing was charged")
	w.fire("Shop", p, "buyTrail", "sun")
	t.equal(w.notice(p, "Bought").kind, "trail", "trail bought")
	t.equal(p.attributes.LiftTrail, "sun", "LiftTrail attribute")
	snap = w.snap(p)
	t.equal(snap.trails.owned.sun, true, "trails.owned")
	t.equal(snap.trails.equipped, "sun", "trails.equipped")
	w.fire("Shop", p, "equipTrail", nil)
	t.equal(w.notice(p, "Equipped").kind, "trail", "trail off")
	t.equal(p.attributes.LiftTrail, nil, "attribute cleared")
	w.fire("Shop", p, "equipTrail", "stars")
	t.equal(w.denied(p), "NotOwned", "trail not owned")
	w.fire("Shop", p, "buyTrail", 5)
	t.equal(w.denied(p), "BadArguments", "trail id must be text")
	w.fire("Shop", p, "equipMini", "mini_orbit_jelly")
	t.equal(w.denied(p), "NotOwned", "no Mini Buddy yet")
	w.fire("Shop", p, "buyAurora")
	local pearlBought = w.notice(p, "Bought")
	t.equal(pearlBought.kind, "aurora", "the Aurora Pearl is bought with cash")
	t.equal(pearlBought.price, "500", "for $500")
	t.equal(w.snap(p).aurora.owned, true, "aurora.owned")
	t.equal(w.snap(p).luck.base, 5, "base luck 5 for good")
	w.fire("Shop", p, "buyAurora")
	t.equal(w.denied(p), "AlreadyOwned", "only once")
	w.fire("Shop", p, "nonsense")
	t.equal(w.denied(p), "BadArguments", "unknown action")

	-- offers
	w.fire("Shop", p, "offer", "slam_3")
	local key, offer = w.last("ShopOffer", p)
	snap = w.snap(p)
	t.equal(key, "slam_3", "offer key")
	t.equal(offer.kind, "slam", "kind")
	t.equal(offer.count, 3, "count")
	t.equal(offer.productId, w.Products.slam_3.id, "productId")
	t.equal(offer.configured, true, "configured")
	t.equal(offer.price, 7, "live price")
	t.equal(offer.targetRobux, 25, "targetRobux")
	t.equal(offer.stage, 1, "stage")
	t.equal(offer.zone.index, 1, "zone")
	t.equal(offer.charges, 0, "charges")
	t.near(offer.regular.multiplier, snap.luck.normal, "regular table at luck.normal")
	t.near(offer.perfect.multiplier, snap.luck.perfect, "perfect table")
	t.near(offer.boosted.multiplier, snap.luck.boosted, "boosted table")
	t.near(offer.luck.boosted, snap.luck.boosted, "offer.luck")
	t.equal(#offer.boosted.outcomes, 6, "six outcomes")
	t.equal(offer.boosted.outcomes[6].id, w.CatchMath.odds(1, 1)[6].id, "our creature ids")
	t.near(offer.boosted.outcomes[6].percent, w.CatchMath.odds(1, snap.luck.boosted)[6].percent, "same percent as CatchMath.odds", 1e-12)
	t.equal(snap.lucky.products.slam_3.price, 7, "the price is cached into the snapshot")
	w.fire("Shop", p, "offer", "pearl_1")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer.kind, "pearl", "pearl offer")
	t.equal(offer.perOpen.total, 100, "pearl pool")
	t.equal(offer.perOpen.outcomes[1].id, "mini_comet_goldfish", "mini ids")
	t.equal(offer.perOpen.outcomes[6].percent, 1, "Secret 1%")
	w.fire("Shop", p, "offer", "strong")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer.kind, "pass", "pass offer")
	t.equal(offer.productId, money.passes.strong.id, "pass id")
	t.equal(offer.owned, false, "not owned")
	w.fire("Shop", p, "offer", "pack4")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer.kind, "cash", "pack offer")
	t.equal(offer.coins, "1000000", "pack4 coins: a digit string")
	t.equal(offer.productId, money.packs.pack4.id, "pack id")
	w.fire("Shop", p, "offer", "nope")
	key, offer = w.last("ShopOffer", p)
	t.equal(key, "nope", "unknown key is answered")
	t.equal(offer, nil, "with nil")

	-- prompts: only the server opens them
	w.clear()
	w.wait(2)
	w.fire("Shop", p, "prompt", "slam_1")
	t.equal(#w.prompts, 1, "one prompt")
	t.equal(w.prompts[1].kind, "product", "a product prompt")
	t.equal(w.prompts[1].id, w.Products.slam_1.id, "slam_1 id")
	w.wait(2)
	w.fire("Shop", p, "prompt", "sweep")
	t.equal(w.prompts[2].kind, "pass", "a pass prompt")
	t.equal(w.prompts[2].id, money.passes.sweep.id, "sweep id")
	w.wait(2)
	w.fire("Shop", p, "prompt", "pack2")
	t.equal(w.prompts[3].id, money.packs.pack2.id, "pack2 id")
	w.wait(2)
	w.fire("Shop", p, "prompt", "nope")
	t.equal(w.denied(p), "Unavailable", "unknown key cannot be prompted")
	w.fire("Preview", p, "pass", "sweep", true)
	w.wait(2)
	w.fire("Shop", p, "prompt", "sweep")
	t.equal(w.denied(p), "AlreadyOwned", "an owned pass is not prompted")
	t.equal(#w.prompts, 3, "three prompts so far")

	-- a restricted player: paid-random offers and prompts close, the rest stays
	w.policyMode = "block"
	w.fire("Shop", p, "offer", "slam_1")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer, nil, "no paid-random offer")
	t.equal(w.snap(p).lucky.eligible, false, "snapshot.lucky.eligible")
	w.wait(2)
	w.fire("Shop", p, "prompt", "pearl_1")
	t.equal(w.denied(p), "Unavailable", "no paid-random prompt")
	t.equal(#w.prompts, 3, "nothing prompted")
	w.fire("Shop", p, "offer", "pack1")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer.coins, "5000", "cash packs are still offered")
	w.policyMode = "error"
	w.fire("Shop", p, "offer", "pearl_3")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer, nil, "a failing policy service fails closed")
	w.policyMode = "allow"
	w.fire("Shop", p, "offer", "pearl_3")
	key, offer = w.last("ShopOffer", p)
	t.equal(offer.count, 3, "offered again")
	t.equal(w.snap(p).lucky.eligible, true, "eligible again")
	w.close()
end

cases["05 Preview receipts and the boosted slam: three charges -> spend one -> two remain; ordinary lifts never spend"] = function(t)
	local w = open(t)
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.clear()
	w.fire("Preview", p, "receipt", "slam_3")
	local granted = w.notice(p, "Granted")
	t.equal(granted.kind, "slam", "Granted kind")
	t.equal(granted.key, "slam_3", "Granted key")
	t.equal(granted.count, 3, "Granted count")
	t.equal(granted.charges, 3, "Granted charges")
	t.equal(w.snap(p).lucky.charges, 3, "snapshot charges")
	local purchases = 0
	for purchaseId in pairs(profile.LuckyShop.receipts) do
		purchases = purchases + 1
		t.check(string.sub(purchaseId, 1, 7) == "studio-", "a made-up purchase id")
	end
	t.equal(purchases, 1, "the receipt is saved with the grant")

	-- an ordinary lift never spends a charge
	w.U = 0.5
	local ordinary = w.lift(p, 2, 0.5)
	t.equal(ordinary.boosted, false, "ordinary lift")
	w.decide(p, "Release")
	t.equal(w.snap(p).lucky.charges, 3, "still three charges")

	-- the 100x SLAM: Begin with { boosted = true }, Release commits it
	w.U = 0.9999999
	w.fire("Begin", p, 3, { boosted = true })
	t.equal(w.last("Snapshot", p).state, "Charging", "charging")
	t.equal(profile.LuckyShop.charges, 3, "nothing spent at Begin")
	w.wait(0.5)
	w.fire("Release", p, 3, 550, false)
	local slam = w.last("Result", p)
	t.equal(slam.seq, 3, "Result of the slam")
	t.equal(slam.boosted, true, "boosted")
	t.equal(slam.multiplier, 100, "multiplier")
	t.equal(slam.serial, 1, "serial")
	t.equal(slam.chargesAfter, 2, "chargesAfter")
	t.equal(slam.perfect, false, "no Perfect")
	t.equal(slam.timingLuck, 1, "timingLuck")
	t.equal(slam.normalLuck, 100, "normalLuck")
	t.equal(slam.luck, 100, "luck = exactly 100")
	t.equal(slam.baitId, nil, "no food on a paid slam")
	t.equal(slam.tier, 6, "U just under 1 at 100x is the Secret")
	t.equal(slam.number, 6, "zone 1 Secret")
	t.equal(slam.isNew, true, "new discovery")
	t.near(slam.chance, w.CatchMath.tierOdds(100)[6], "chance", 1e-12)
	t.equal(string.format("%.8f", slam.percent), "0.00917431", "Secret at 100x: 0.00917431 %")
	for _, field in ipairs(LIVE_RESULT) do
		t.check(slam[field] ~= nil, "boosted result." .. field)
	end
	local snap = w.last("Snapshot", p)
	t.equal(snap.state, "Pending", "Pending")
	t.equal(snap.lucky.charges, 2, "two remain")
	t.equal(profile.pendingCatch.serial, 1, "the catch is saved with its serial")
	w.decide(p, "Dock", 2)
	t.equal(w.notice(p, "Docked").speciesId, slam.speciesId, "docked")
	t.equal(profile.pendingCatch, nil, "decided")
	t.equal(profile.LuckyShop.last.serial, 1, "last committed serial")

	-- a boosted slam ignores hold timing: a hold in the Perfect band is still not a Perfect
	w.fire("Begin", p, 4, { boosted = true })
	w.wait(1.0)
	w.fire("Release", p, 4, 1050, false)
	local second = w.last("Result", p)
	t.equal(second.seq, 4, "second slam")
	t.equal(second.perfect, false, "no Perfect on a slam")
	t.equal(second.luck, 100, "same luck")
	t.equal(second.serial, 2, "serial 2")
	t.equal(second.chargesAfter, 1, "one left")
	w.decide(p, "Release")

	-- a cancelled boosted charge costs nothing
	w.fire("Begin", p, 5, { boosted = true })
	w.fire("Cancel", p, 5)
	t.equal(w.last("Snapshot", p).state, "Idle", "cancelled")
	t.equal(profile.LuckyShop.charges, 1, "charge kept")

	-- a second Release, a wrong seq: ignored
	w.fire("Begin", p, 6, { boosted = true })
	w.fire("Release", p, 99, 100, false)
	t.equal(profile.LuckyShop.charges, 1, "wrong seq ignored")
	w.fire("Release", p, 6, 100, false)
	w.fire("Release", p, 6, 100, false)
	t.equal(w.last("Result", p).chargesAfter, 0, "last charge")
	t.equal(profile.LuckyShop.charges, 0, "exactly one spent")
	w.decide(p, "Release")

	-- refusals
	w.fire("Begin", p, 7, { boosted = true })
	local denied = w.notice(p, "Denied")
	t.equal(denied.reason, "NoCharges", "NoCharges")
	t.equal(denied.boosted, true, "Denied.boosted")
	t.equal(denied.seq, 7, "Denied.seq")
	t.equal(w.last("Snapshot", p).state, "Idle", "still Idle")
	w.fire("Preview", p, "charges", 2)
	t.equal(w.last("Snapshot", p).lucky.charges, 2, "Preview charges")
	w.move(p, "far")
	w.fire("Begin", p, 8, { boosted = true })
	t.equal(w.denied(p), "TooFar", "TooFar")
	w.move(p, "station")
	w.fire("Preview", p, "eligible", false)
	t.equal(w.last("Snapshot", p).lucky.eligible, false, "Preview eligible false")
	w.fire("Begin", p, 9, { boosted = true })
	t.equal(w.denied(p), "Unavailable", "Unavailable")
	w.fire("Preview", p, "receipt", "slam_1")
	t.equal(w.denied(p), "ReceiptPending", "a restricted player's new receipt stays pending")
	t.equal(profile.LuckyShop.charges, 2, "no grant")
	w.fire("Preview", p, "eligible", nil)
	t.equal(w.last("Snapshot", p).lucky.eligible, true, "the real policy again")
	-- the policy closes between Begin and Release: the live check at the commit refuses, charge kept
	w.fire("Begin", p, 10, { boosted = true })
	w.policyMode = "block"
	w.fire("Release", p, 10, 100, false)
	t.equal(w.denied(p), "Unavailable", "refused at the commit")
	t.equal(w.last("Snapshot", p).state, "Idle", "back to Idle")
	t.equal(profile.LuckyShop.charges, 2, "charge kept")
	t.equal(profile.catches, 5, "no catch (five so far: first, ordinary, three slams)")
	w.policyMode = "allow"
	w.fire("Preview", p, "eligible", nil)
	w.fire("Begin", p, 11, { boosted = true })
	w.fire("Release", p, 11, 100, false)
	local last = w.last("Result", p)
	t.equal(last.seq, 11, "slam again")
	t.equal(last.chargesAfter, 1, "one left")
	t.check(last.serial > second.serial, "serials only rise")
	w.decide(p, "Release")

	-- Cosmic Pearl and cash through the same receipt path
	w.clear()
	w.fire("Preview", p, "receipt", "pearl_10")
	granted = w.notice(p, "Granted")
	t.equal(granted.kind, "pearl", "pearl grant")
	t.equal(granted.count, 10, "count")
	t.equal(#granted.results, 10, "ten results")
	t.equal(granted.results[1], "mini_the_last_whale", "the saved result")
	snap = w.last("Snapshot", p)
	t.equal(snap.lucky.minis.mini_the_last_whale, 10, "minis")
	t.equal(snap.lucky.secretSeen, true, "secretSeen")
	w.fire("Shop", p, "equipMini", "mini_the_last_whale")
	t.equal(w.notice(p, "Equipped").kind, "mini", "Equipped mini")
	t.equal(p.attributes.MiniBuddy, "mini_the_last_whale", "MiniBuddy attribute")
	t.equal(w.Config.species[p.attributes.MiniBuddyCreature].number, 72, "MiniBuddyCreature attribute")
	t.equal(w.snap(p).lucky.equippedMini, "mini_the_last_whale", "equippedMini")
	w.fire("Shop", p, "equipMini", nil)
	t.equal(p.attributes.MiniBuddy, nil, "buddy off")
	local coins = profile.coins
	w.fire("Preview", p, "receipt", "pack3")
	granted = w.notice(p, "Granted")
	t.equal(granted.kind, "cash", "cash grant")
	t.equal(granted.coins, "100000", "coins: a digit string")
	local B = w.Cash.BigCash
	t.check(B.compare(profile.coins, B.add(coins, "100000")) >= 0 and B.compare(profile.coins, B.add(coins, "100100")) < 0, "100,000 cash added")
	w.fire("Preview", p, "receipt", "strong")
	t.equal(w.denied(p), "BadArguments", "a pass is not a receipt product")
	w.fire("Preview", p, "receipt", "nope")
	t.equal(w.denied(p), "BadArguments", "unknown key")
	w.close()
end

cases["06 the one receipt handler: unknown, malformed, absent player, repeats, policy; grants notified once"] = function(t)
	local w = open(t)
	local process = w.LiftService.processReceipt
	local packs = w.Config.tuning.monetization.packs
	local p = w.join(41)
	local profile = w.LiftService.getProfile(p)
	t.equal(process({ PlayerId = 41, ProductId = 999, PurchaseId = "u-1" }), PENDING, "unknown product")
	t.equal(process("text"), PENDING, "malformed")
	t.equal(process({}), PENDING, "empty")
	t.equal(process({ PlayerId = 77, ProductId = w.Products.slam_1.id, PurchaseId = "a-1" }), PENDING, "absent player (slam)")
	t.equal(process({ PlayerId = 77, ProductId = packs.pack1.id, PurchaseId = "a-2" }), PENDING, "absent player (pack)")
	t.equal(process({ PlayerId = 41, ProductId = w.Products.slam_1.id, PurchaseId = "" }), PENDING, "empty purchase id")
	t.equal(process({ PlayerId = 41, ProductId = packs.pack1.id }), PENDING, "no purchase id")
	w.clear()
	local slam = { PlayerId = 41, ProductId = w.Products.slam_10.id, PurchaseId = "dup-1" }
	t.equal(process(slam), GRANTED, "slam x10")
	t.equal(process(slam), GRANTED, "the repeat is acknowledged")
	t.equal(profile.LuckyShop.charges, 10, "granted once")
	t.equal(w.count("Notice", p, "Granted"), 1, "notified once")
	local pack = { PlayerId = 41, ProductId = packs.pack1.id, PurchaseId = "dup-2" }
	t.equal(process(pack), GRANTED, "pack1")
	t.equal(process(pack), GRANTED, "pack1 again")
	t.equal(profile.coins, "5000", "5,000 once")
	t.equal(profile.cashReceipts["dup-2"].coins, "5000", "cash receipt saved, the amount as a digit string")
	t.equal(w.count("Notice", p, "Granted"), 2, "two notices in all")
	local amounts = { pack2 = "20000", pack3 = "100000", pack4 = "1000000" }
	local total = "5000"
	for key, coins in pairs(amounts) do
		t.equal(process({ PlayerId = 41, ProductId = packs[key].id, PurchaseId = "buy-" .. key }), GRANTED, key)
		total = w.Cash.BigCash.add(total, coins)
		t.equal(profile.coins, total, key .. " coins")
		t.equal(w.notice(p, "Granted").coins, coins, key .. " notice")
	end
	-- a restricted player: no new paid-random grant, cash still works, old receipts are acknowledged
	w.policyMode = "block"
	t.equal(process({ PlayerId = 41, ProductId = w.Products.pearl_1.id, PurchaseId = "r-1" }), PENDING, "new pearl under a restriction")
	t.equal(next(profile.LuckyShop.minis), nil, "no mini")
	t.equal(process(slam), GRANTED, "old receipt under a restriction")
	t.equal(process({ PlayerId = 41, ProductId = packs.pack1.id, PurchaseId = "r-2" }), GRANTED, "cash under a restriction")
	w.policyMode = "allow"
	t.equal(process({ PlayerId = 41, ProductId = w.Products.pearl_1.id, PurchaseId = "r-1" }), GRANTED, "delivered again later")
	t.equal(profile.LuckyShop.minis.mini_the_last_whale, 1, "granted then")
	-- a player who is still loading / already gone gets nothing
	w.leave(p)
	t.equal(process({ PlayerId = 41, ProductId = packs.pack1.id, PurchaseId = "late" }), PENDING, "after leaving")
	w.close()
end

cases["07 timers: an ordinary charge left alone commits as an ordinary catch, a boosted one is cancelled; no spend (a manual or an AUTO charge with food left alone is a plain lift: a timer never spends a portion)"] = function(t)
	local w = open(t)
	local p = ready(w, 41) -- the scripted first catch (always a Perfect) is behind this player
	local q = w.join(42)
	w.fire("Preview", p, "charges", 2)
	w.fire("Preview", q, "charges", 2)
	local r = ready(w, 43) -- a third player, with food on the chain
	w.fire("Preview", r, "stock", { id = "bread_bite", n = 5 })
	w.fire("Shop", r, "baitEquip", "bread_bite")
	local s = ready(w, 44) -- (phase 16) a fourth player: an AUTO lift with food that nobody releases
	w.fire("Preview", s, "stock", { id = "bread_bite", n = 5 })
	w.fire("Shop", s, "baitEquip", "bread_bite")
	w.clear()
	w.fire("Begin", p, 2) -- ordinary
	w.fire("Begin", q, 1, { boosted = true })
	w.fire("Begin", r, 2) -- a manual slam with food; then nobody stops the meter
	w.fire("Begin", s, 2, { auto = true }) -- an AUTO lift with food; nobody stops it either
	t.equal(w.last("Snapshot", q).state, "Charging", "q charging")
	t.equal(w.Config.tuning.meter.maxMs, 12000, "maxMs")
	task.wait(3.6) -- the OLD timer (1.2 s meter + 2 s grace) would have fired by now: the meter still bounces
	t.equal(w.last("Result", p), nil, "nothing released itself after one sweep")
	t.equal(w.last("Snapshot", p).state, "Charging", "p is still charging")
	t.equal(w.last("Snapshot", q).state, "Charging", "q is still charging")
	task.wait(10.8) -- the real auto-release timer: maxMs (12 s) + 2 s grace
	local result = w.last("Result", p)
	t.check(result ~= nil, "the ordinary charge released itself at maxMs")
	t.equal(result.boosted, false, "as an ordinary catch")
	t.equal(result.heldMs, 12000, "held for maxMs")
	t.equal(result.first, false, "not a first catch")
	t.equal(result.perfect, false, "a meter nobody stopped is never a Perfect")
	t.equal(result.timingLuck, 1, "no timing luck")
	t.equal(w.LiftService.getProfile(p).LuckyShop.charges, 2, "p: no charge spent")
	t.equal(w.last("Result", q), nil, "the boosted charge did not commit")
	t.equal(w.last("Snapshot", q).state, "Idle", "it was cancelled")
	t.equal(w.LiftService.getProfile(q).LuckyShop.charges, 2, "q: no charge spent")
	t.equal(w.LiftService.getProfile(q).catches, 0, "q: no catch")
	local left = w.last("Result", r)
	t.check(left ~= nil and left.seq == 2 and left.baitId == nil and left.luck == 2 and left.portionsLeft == nil, "the abandoned baited charge released itself as a plain lift")
	t.equal(w.LiftService.getProfile(r).bait.stock.bread_bite, 5, "r: a timer never spends a portion")
	local leftAuto = w.last("Result", s)
	t.check(leftAuto ~= nil and leftAuto.seq == 2 and leftAuto.auto == true and leftAuto.baitId == nil and leftAuto.luck == 2 and leftAuto.perfect == false and leftAuto.portionsLeft == nil, "(phase 16) the abandoned AUTO charge with food released itself as a base-luck AUTO lift")
	t.equal(w.LiftService.getProfile(s).bait.stock.bread_bite, 5, "s: a timer never spends a portion on an AUTO lift either")
	w.close()
end

cases["08 live server with a data store: saved profile, atomic slam, leave settles and saves, rejoin restores"] = function(t)
	local w = open(t, { isStudio = false, store = "memory", forcePreviewRemote = true })
	t.equal(#w.events.Preview.OnServerEvent.handlers, 0, "the Preview remote is not connected on a live server")
	local p = w.join(41)
	local snap = w.last("Snapshot", p)
	t.equal(snap.studio, false, "studio")
	t.equal(snap.saved, true, "saved")
	t.equal(snap.saveMode, "datastore", "saveMode")
	t.equal(w.count("Notice", p, "SaveWarning"), 0, "no SaveWarning")
	t.equal(#w.warnings, 0, "no Store warning")
	local doc = w.backend.docs.u_41
	t.check(doc ~= nil, "a document under u_41")
	t.equal(doc.lock.job, "job-test", "session lock")
	w.fire("Preview", p, "coins", 5)
	w.fire("Preview", p, "charges", 5)
	t.equal(w.LiftService.getProfile(p).LuckyShop.charges, 0, "Preview does nothing on a live server")

	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.slam_3.id, PurchaseId = "live-1" }), GRANTED, "slam x3")
	doc = w.backend.docs.u_41
	t.equal(doc.data.LuckyShop.charges, 3, "stored charges")
	t.equal(doc.data.LuckyShop.receipts["live-1"].key, "slam_3", "stored receipt")
	t.equal(w.notice(p, "Granted").charges, 3, "Granted after the save")

	local first = w.lift(p, 1, 0.5)
	w.decide(p, "Dock", 1)
	w.U = 0.5
	w.fire("Begin", p, 2, { boosted = true })
	w.fire("Release", p, 2, 100, false)
	local slam = w.last("Result", p)
	t.equal(slam.seq, 2, "slam result")
	t.equal(slam.boosted, true, "boosted")
	t.equal(slam.serial, 1, "serial")
	t.equal(slam.chargesAfter, 2, "chargesAfter")
	doc = w.backend.docs.u_41
	t.equal(doc.data.LuckyShop.charges, 2, "debit stored")
	t.equal(doc.data.LuckyShop.last.serial, 1, "result stored")
	t.equal(doc.data.pendingCatch.speciesId, slam.speciesId, "catch stored in the same write")
	t.equal(doc.data.log[slam.speciesId] ~= nil, true, "journal stored")

	-- the player leaves before deciding: the catch is settled, the profile saved, the lock given back
	w.leave(p)
	doc = w.backend.docs.u_41
	t.equal(doc.lock, nil, "lock given back")
	t.equal(doc.data.pendingCatch, nil, "catch settled")
	t.equal(doc.data.slots[1].speciesId, first.speciesId, "slot 1 stored")
	t.equal(doc.data.slots[2].speciesId, slam.speciesId, "the slam's catch was docked in the first empty slot")
	t.equal(w.Store.get(41), nil, "profile released")
	local backend = w.backend
	w.close()

	-- another server: the profile comes back
	local w2 = open(t, { isStudio = false, backend = backend, jobId = "job-2" })
	local p2 = w2.join(41)
	snap = w2.last("Snapshot", p2)
	t.equal(snap.saved, true, "saved on the second server")
	t.equal(snap.lucky.charges, 2, "charges restored")
	t.equal(snap.slots[1].speciesId, first.speciesId, "slot 1 restored")
	t.equal(snap.slots[2].speciesId, slam.speciesId, "slot 2 restored")
	t.equal(snap.firstDockDone, true, "firstDockDone restored")
	t.equal(snap.log[slam.speciesId] ~= nil, true, "journal restored")
	t.equal(backend.docs.u_41.lock.job, "job-2", "lock taken by the second server")
	-- the old receipt is still known: no second grant
	t.equal(w2.LiftService.processReceipt({ PlayerId = 41, ProductId = w2.Products.slam_3.id, PurchaseId = "live-1" }), GRANTED, "old receipt acknowledged")
	t.equal(w2.LiftService.getProfile(p2).LuckyShop.charges, 2, "not granted twice")
	-- the serial goes on from the saved one
	w2.fire("Begin", p2, 1, { boosted = true })
	w2.fire("Release", p2, 1, 100, false)
	local again = w2.last("Result", p2)
	t.equal(again.serial, 2, "serial continues")
	t.equal(again.chargesAfter, 1, "one charge left")
	t.equal(again.first, false, "not a first catch")
	-- shutdown: everybody settled and saved
	t.equal(w2.LiftService.shutdown(2), true, "shutdown")
	doc = backend.docs.u_41
	t.equal(doc.lock, nil, "lock given back at shutdown")
	t.equal(doc.data.pendingCatch, nil, "catch settled at shutdown")
	t.equal(doc.data.LuckyShop.charges, 1, "charges stored")
	t.equal(doc.data.catches, 3, "three catches stored")
	w2.close()
end

cases["09 a remote that arrives while a paid write is in flight waits for it; nothing is lost"] = function(t)
	local w = open(t, { store = "memory" })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.move(p, "training")
	w.clear()
	local held = nil
	w.backend.hook = function()
		held = coroutine.running()
		coroutine.yield()
	end
	local decision = nil
	task.spawn(function()
		decision = w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.slam_3.id, PurchaseId = "hold-1" })
	end)
	t.check(held ~= nil, "the receipt's write is in flight")
	w.backend.hook = nil
	t.equal(decision, nil, "not answered yet")
	t.equal(w.Store.info(41).held, true, "the player's gameplay is held")
	local strength = profile.strength
	t.equal(w.gym(p, "Start"), nil, "the gym verb waits: no answer yet")
	w.fire("Shop", p, "buyTrail", "sun")
	w.tick(2) -- the server's own rep timer runs meanwhile: it does nothing for a held player
	t.equal(profile.strength, strength, "no rep while the write is in flight")
	t.equal(w.gymState(p), nil, "no gym state from the stale profile")
	t.equal(w.notice(p, "Trained"), nil, "no answer yet")
	t.equal(w.count("Snapshot", p), 0, "no snapshot from the stale profile")
	task.spawn(held) -- the data store answers
	t.equal(decision, GRANTED, "granted")
	t.equal(profile.LuckyShop.charges, 3, "charges granted")
	local started = w.gymState(p)
	t.check(started ~= nil and started.active == true, "the held Start ran right after the write")
	t.equal(profile.strength, strength, "nothing on Start")
	local xpBefore = profile.gym.xp
	w.tick(0.6 + 1 / 64)
	t.equal(profile.gym.xp, xpBefore + 4, "the rep completes 0.6 s after the Start was processed")
	t.equal(w.notice(p, "Trained").xpGained, 4, "Trained notice")
	t.equal(w.denied(p), "NotEnoughCoins", "the held shop request was answered too")
	t.equal(w.Store.info(41).held, false, "gate open")
	t.equal(w.backend.docs.u_41.data.LuckyShop.charges, 3, "stored")
	-- the rep is not in the store yet (it came after the write) but the next save has it
	t.equal(w.Store.save(41), true, "autosave")
	t.check(w.backend.docs.u_41.data.gym.xp == xpBefore + 4 and w.backend.docs.u_41.data.gym.carryS == 2, "rep stored: its 4 XP and its 2 fifths of a Strength")
	t.equal(#w.gymWarnings, 0, "the gym never failed")
	w.close()
end

cases["10 a failing data store: receipts stay pending, a boosted slam is refused (SaveFailed) and keeps its charge"] = function(t)
	local w = open(t, { store = "memory" })
	local packs = w.Config.tuning.monetization.packs
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.fire("Preview", p, "charges", 2)
	w.backend.fail = "before"
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.slam_1.id, PurchaseId = "f-1" }), PENDING, "slam receipt pending")
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = packs.pack1.id, PurchaseId = "f-2" }), PENDING, "cash receipt pending")
	t.equal(profile.LuckyShop.charges, 2, "nothing granted")
	t.equal(w.count("Notice", p, "Granted"), 0, "no Granted notice without a durable save")
	local catches = profile.catches
	w.clear()
	w.fire("Begin", p, 2, { boosted = true })
	w.fire("Release", p, 2, 100, false)
	task.wait(1.4) -- the commit asks once more with the SAME serial after a second
	t.equal(w.denied(p), "SaveFailed", "SaveFailed")
	t.equal(w.notice(p, "Denied").boosted, true, "Denied.boosted")
	t.equal(w.last("Result", p), nil, "no Result")
	t.equal(w.last("Snapshot", p).state, "Idle", "back to Idle")
	t.equal(profile.LuckyShop.charges, 2, "charge kept")
	t.equal(profile.catches, catches, "no catch")
	t.equal(profile.pendingCatch, nil, "nothing pending")
	w.backend.fail = nil
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.slam_1.id, PurchaseId = "f-1" }), GRANTED, "delivered again: granted")
	t.equal(profile.LuckyShop.charges, 3, "one more charge")
	w.fire("Begin", p, 3, { boosted = true })
	w.fire("Release", p, 3, 100, false)
	local result = w.last("Result", p)
	t.equal(result.seq, 3, "the next slam works")
	t.equal(result.chargesAfter, 2, "chargesAfter")
	t.equal(w.backend.docs.u_41.data.LuckyShop.charges, 2, "stored")
	w.close()
end

cases["11 live server without a data store: playable, told once, no paid grant of any kind"] = function(t)
	local w = open(t, { isStudio = false })
	local packs = w.Config.tuning.monetization.packs
	local p = w.join(41)
	local snap = w.last("Snapshot", p)
	t.equal(snap.saved, false, "saved")
	t.equal(snap.saveMode, "session", "saveMode")
	t.equal(snap.studio, false, "studio")
	t.equal(snap.lucky.eligible, false, "no paid-random offers for an unsaved profile")
	t.equal(w.notice(p, "SaveWarning").reason, "NoDataStore", "SaveWarning")
	t.equal(#w.warnings, 1, "one Store warning")
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.slam_1.id, PurchaseId = "n-1" }), PENDING, "slam receipt pending")
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = w.Products.pearl_1.id, PurchaseId = "n-2" }), PENDING, "pearl receipt pending")
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = packs.pack4.id, PurchaseId = "n-3" }), PENDING, "cash receipt pending")
	local profile = w.LiftService.getProfile(p)
	t.equal(profile.coins, "0", "no coins")
	t.equal(profile.LuckyShop.charges, 0, "no charges")
	w.fire("Shop", p, "offer", "slam_1")
	local _, offer = w.last("ShopOffer", p)
	t.equal(offer, nil, "no slam offer")
	w.fire("Shop", p, "offer", "pack1")
	_, offer = w.last("ShopOffer", p)
	t.equal(offer, nil, "no cash offer")
	w.fire("Shop", p, "prompt", "pack1")
	t.equal(w.denied(p), "Unavailable", "no prompt")
	t.equal(#w.prompts, 0, "nothing prompted")
	profile.LuckyShop.charges = 2 -- even with charges in memory a slam is refused
	w.fire("Begin", p, 1, { boosted = true })
	t.equal(w.denied(p), "Unavailable", "no boosted slam")
	profile.LuckyShop.charges = 0
	-- the game itself is fully playable
	local result = w.lift(p, 2, 0.5)
	t.equal(result.first, true, "first lift")
	w.decide(p, "Dock", 1)
	t.equal(w.snap(p).slots[1].speciesId, result.speciesId, "docked")
	w.move(p, "training")
	w.reps(p, 1)
	t.check(w.notice(p, "Trained") ~= nil, "training works")
	t.equal(w.snap(p).gym.xp, 4, "one rep on the free bar: 4 XP")
	t.equal(w.LiftService.shutdown(1), true, "shutdown is quiet")
	w.close()
end

cases["12 regression: cancel, busy, far, respawn, zone choice, pin, forced species, reset"] = function(t)
	local w = open(t)
	local p = w.join(41)
	w.fire("Begin", p, 1)
	t.equal(w.last("Snapshot", p).state, "Charging", "Charging")
	w.fire("Begin", p, 2)
	t.equal(w.denied(p), "Busy", "Busy")
	w.fire("Shop", p, "baitEquip", false)
	t.equal(w.denied(p), "Busy", "no shopping while charging")
	w.fire("Cancel", p, 1)
	t.equal(w.last("Snapshot", p).state, "Idle", "cancelled")
	w.fire("Begin", p, 3)
	t.equal(w.last("Snapshot", p).state, "Charging", "charging again")
	w.clear()
	w.fire("Begin", p, 3)
	t.equal(w.count("Notice", p), 0, "a repeated seq is ignored")
	t.equal(w.count("Snapshot", p), 0, "silently")
	p.CharacterAdded:Fire()
	t.equal(w.last("Snapshot", p).state, "Idle", "a respawn abandons the charge")
	w.move(p, "far")
	w.fire("Begin", p, 4)
	t.equal(w.denied(p), "TooFar", "TooFar")
	w.move(p, "station")
	p.humanoid.Health = 0
	w.fire("Begin", p, 5)
	t.equal(w.denied(p), "NotAlive", "NotAlive")
	p.humanoid.Health = 100
	w.fire("Begin", p, "x")
	t.equal(w.denied(p), "BadArguments", "bad seq")
	w.lift(p, 6, 0.5)
	w.decide(p, "Dock", 1)
	w.fire("Pin", p, 1, true)
	t.equal(w.last("Snapshot", p).slots[1].pinned, true, "pinned")
	w.fire("Preview", p, "strength", 100)
	local snap = w.last("Snapshot", p)
	t.equal(snap.strength, 100, "Preview strength")
	t.equal(snap.zonesUnlocked, 3, "Strength alone unlocks the zones")
	t.equal(snap.depth, 200, "depth: 2 x Strength")
	t.equal(snap.rawDepth, 200, "rawDepth: 2 x Strength")
	t.equal(snap.station.level, 1, "the pull-up bar did not follow the Strength")
	t.equal(snap.level.index, 3, "the slam bar did")
	local sentSoFar = #w.sent
	w.fire("Preview", p, "chain", 3)
	t.equal(#w.sent, sentSoFar, "Preview chain is ignored: no answer at all")
	t.equal(w.LiftService.getProfile(p).chainIndex, nil, "and nothing is written")
	t.equal(snap.luck.depth, nil, "no depth luck any more")
	w.fire("Zone", p, "set", 1)
	t.equal(w.notice(p, "Zone").index, 1, "Zone notice")
	local picked = w.last("Snapshot", p)
	t.equal(picked.zoneChoice, 1, "zoneChoice")
	t.equal(picked.luck.normal, snap.luck.normal, "the same luck in the shallower zone: depth adds none")
	w.fire("Zone", p, "set", 99)
	t.equal(w.denied(p), "BadIndex", "bad zone")
	w.fire("Zone", p, "set", nil)
	local forced = w.Config.creatures[w.Config.tuning.zones[1].id][5].id
	w.fire("Preview", p, "species", forced)
	t.equal(w.lift(p, 7, 0.5).speciesId, forced, "forced species")
	w.decide(p, "Swap", 1)
	t.equal(w.denied(p), "SlotPinned", "a pinned slot is not swapped")
	w.fire("Decision", p, w.last("Result", p).catchId, "Dock", 2)
	t.equal(w.notice(p, "Docked").slot, 2, "docked in slot 2")
	w.fire("Preview", p, "receipt", "slam_1")
	w.fire("Preview", p, "station", 15)
	t.equal(w.last("Snapshot", p).station.level, 15, "Preview station: the owned bar")
	t.equal(w.last("Snapshot", p).strength, 100, "Preview station leaves Strength alone")
	w.fire("Preview", p, "gymLevel", 16)
	t.equal(w.last("Snapshot", p).gym.level, 16, "Preview gymLevel")
	t.equal(w.last("Snapshot", p).gym.xp, 0, "with an empty XP meter")
	t.equal(w.last("Snapshot", p).station.level, 15, "the level leaves the bar alone")
	t.equal(w.count("Notice", p, "GymLevel"), 0, "a preview level is not celebrated")
	w.fire("Preview", p, "reset")
	local fresh = w.last("Snapshot", p)
	t.equal(fresh.strength, 0, "reset strength")
	t.equal(fresh.slots[1], false, "reset tank")
	t.equal(fresh.station.level, 1, "reset station")
	t.equal(fresh.lucky.charges, 0, "reset charges")
	local profile = w.LiftService.getProfile(p)
	t.check(next(profile.LuckyShop.receipts) ~= nil, "the purchase history survives a reset")
	t.equal(w.lift(p, 8, 0.5).first, true, "the first catch is scripted again")
	w.fire("Preview", p, "nonsense")
	t.equal(w.denied(p), "BadArguments", "unknown preview action")
	w.close()
end

cases["13 no chain shop: a stale buyChain / buyStation / buyRig is Denied Gone and changes nothing, in memory and with a data store; reach is 2 x Strength; no toggle"] = function(t)
	local w = open(t)
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.fire("Preview", p, "coins", "1000000")
	w.fire("Preview", p, "strength", 25)
	local before = w.snap(p)
	t.equal(before.chain, nil, "no chain in the snapshot")
	t.equal(before.depth, 50, "50 m by Strength alone")
	t.equal(before.zonesUnlocked, 2, "the Coral Kingdom is open: nothing to buy")
	for _, action in ipairs({ "buyChain", "buyStation", "buyRig" }) do
		for _, value in ipairs({ false, 2, 12, "x" }) do
			w.clear()
			if value == false then
				w.fire("Shop", p, action)
			else
				w.fire("Shop", p, action, value)
			end
			local denied = w.notice(p, "Denied")
			t.equal(denied.reason, "Gone", action .. " is Denied Gone")
			t.equal(denied.action, action, "Denied.action")
			t.equal(denied.price, nil, "no price is advertised")
			t.equal(denied.name, nil, "no name is advertised")
			t.equal(denied.needStrength, nil, "no requirement is advertised")
			t.equal(w.count("Notice", p, "Bought"), 0, "nothing was bought")
			local snap = w.last("Snapshot", p)
			t.check(snap ~= nil, "a Snapshot re-syncs the stale client")
			t.equal(snap.depth, 50, "depth unchanged")
			t.equal(snap.station.level, 1, "bar unchanged")
			t.check(w.Cash.BigCash.compare(snap.coins, "1000000") >= 0, "nothing was charged")
		end
	end
	t.equal(profile.chainIndex, nil, "no chain index was written")
	t.equal(profile.paid.chain, nil, "no chain payment was recorded")
	t.equal(profile.gym.barId, 1, "no bar was bought")
	-- while charging the answer is the same and the charge goes on
	w.fire("Begin", p, 2)
	w.fire("Shop", p, "buyChain")
	t.equal(w.denied(p), "Gone", "Gone while charging")
	t.equal(w.last("Snapshot", p).state, "Charging", "the charge goes on")
	w.fire("Cancel", p, 2)
	-- a lift dives the whole reach
	local result = w.lift(p, 3, 0.5)
	t.equal(result.depth, 50, "the lift dives 50 m")
	t.equal(result.reachDepth, 50, "reachDepth")
	t.equal(result.rawDepth, 50, "rawDepth")
	t.equal(result.zoneIndex, 2, "into the Coral Kingdom")
	t.equal(profile.bestLanded, 50, "the best landing is that depth")
	w.decide(p, "Release")
	-- however strong: no cap, and the old Studio attribute is not read any more
	w.fire("Preview", p, "strength", 5000)
	t.equal(w.last("Snapshot", p).depth, 10000, "5,000 Strength: 10,000 m")
	w.folder:SetAttribute("CashChain", true)
	t.equal(w.snap(p).depth, 10000, "the old CashChain attribute changes nothing")
	w.folder:SetAttribute("CashChain", false)
	t.equal(w.snap(p).depth, 10000, "either way")
	w.folder:SetAttribute("CashChain", nil)
	w.fire("Preview", p, "strength", 300000)
	local deep = w.last("Snapshot", p)
	t.equal(deep.depth, 600000, "300,000 Strength: 600,000 m, past the last threshold")
	t.equal(deep.zone.name, "Cosmic Ocean", "in the last biome")
	result = w.lift(p, 4, 0.5)
	t.equal(result.depth, 600000, "the lift dives 600,000 m")
	t.equal(result.zoneIndex, 12, "zone 12")
	t.equal(profile.bestLanded, 600000, "the best landing")
	w.close()

	-- a live server with a data store: the stale request writes nothing
	local s = open(t, { isStudio = false, store = "memory" })
	local q = ready(s, 41)
	local live = s.LiftService.getProfile(q)
	live.coins = "5000"
	live.strength = 25
	t.equal(s.Store.save(41), true, "saved")
	local rev = s.backend.docs.u_41.rev
	local calls = s.backend.calls
	s.fire("Shop", q, "buyChain")
	t.equal(s.denied(q), "Gone", "Gone on a live server")
	s.fire("Shop", q, "buyChain", 2)
	t.equal(s.denied(q), "Gone", "with an index too")
	t.equal(s.backend.calls, calls, "the data store was not touched")
	t.equal(s.backend.docs.u_41.rev, rev, "no write")
	t.equal(live.chainIndex, nil, "no chain")
	t.check(s.Cash.BigCash.compare(live.coins, "5000") >= 0, "nothing was charged")
	t.equal(s.snap(q).depth, 50, "the depth is the Strength's")
	s.close()
end

cases["14 Cosmic ranks: Shop buyCosmic needs the landed depth, the previous rank and the price; the toggle"] = function(t)
	local w = open(t)
	local B = w.Cash.BigCash
	local p = ready(w, 41)
	-- (no chain to own: Strength alone reaches Cosmic Ocean)
	w.fire("Preview", p, "strength", 1600000)
	w.fire("Preview", p, "coins", zeros("1", 45))
	w.fire("Shop", p, "buyCosmic")
	local denied = w.notice(p, "Denied")
	t.equal(denied.reason, "NeedDepth", "strong enough, but nothing landed that deep yet")
	t.equal(denied.needDepth, 650000, "Denied.needDepth")
	t.equal(denied.price, zeros("25", 39), "Denied.price ($25Dd: the kit's rank 1 cost)")
	-- land there: a Colossal Celestial Sovereign (Studio preview)
	w.fire("Preview", p, "species", SOVEREIGN, { size = "Colossal", mutation = "Celestial" })
	local result = w.lift(p, 2, 0.5)
	t.equal(result.speciesId, SOVEREIGN, "the Sovereign")
	t.equal(result.size, "Colossal", "Colossal")
	t.equal(result.mutation, "Celestial", "Celestial")
	t.equal(result.depth, 3200000, "landed at 3,200,000 m (never capped at 500,000)")
	t.equal(result.rate, zeros("625", 37), "$6.25Dd before any rank ($125Ud x 5 x 10)")
	w.decide(p, "Dock", 2)
	local snap = w.snap(p)
	t.equal(snap.cosmic.bestDepth, 3200000, "the landing is recorded")
	t.equal(snap.cosmic.next.depthOk, true, "depthOk")
	t.equal(snap.cosmic.next.canBuy, true, "canBuy")
	t.equal(snap.slots[2].rate, zeros("625", 37), "slot rate")
	-- (phase 12) the kit's costs: $25Dd / $450Dd / $8.75Td
	local stages = { { 10, zeros("25", 39), zeros("625", 38) }, { 100, zeros("45", 40), zeros("625", 39) }, { 1000, zeros("875", 40), zeros("625", 40) } }
	for stage, row in ipairs(stages) do
		local before = w.snap(p).coins
		w.clear()
		w.fire("Shop", p, "buyCosmic")
		local bought = w.notice(p, "Bought")
		t.equal(bought.kind, "cosmic", "Bought kind " .. stage)
		t.equal(bought.stage, stage, "Bought stage " .. stage)
		t.equal(bought.multiplier, row[1], "Bought multiplier " .. stage)
		t.equal(bought.price, row[2], "Bought price " .. stage)
		snap = w.last("Snapshot", p)
		t.equal(snap.cosmic.stage, stage, "cosmic.stage " .. stage)
		t.equal(snap.cosmic.multiplier, row[1], "cosmic.multiplier " .. stage)
		t.equal(snap.slots[2].rate, row[3], "the kept Sovereign's rate at rank " .. stage)
		t.equal(snap.slots[1].rate, "1", "the Koi is untouched at rank " .. stage)
		t.equal(snap.rate, B.add(row[3], "1"), "tank rate at rank " .. stage)
		t.check(B.compare(snap.coins, before) < 0, "paid at rank " .. stage)
	end
	t.equal(w.last("Snapshot", p).cosmic.next, nil, "no rank after 3")
	w.fire("Shop", p, "buyCosmic")
	t.equal(w.denied(p), "MaxTier", "MaxTier")
	w.fire("Shop", p, "buyCosmic", 2)
	t.equal(w.denied(p), "AlreadyOwned", "a repeat")
	-- the toggle: off = rank 0 for everyone, the saved rank is kept
	w.folder:SetAttribute("CosmicRanks", false)
	snap = w.snap(p)
	t.equal(snap.cosmic.enabled, false, "cosmic.enabled off")
	t.equal(snap.cosmic.stage, 0, "rank 0")
	t.equal(snap.slots[2].rate, zeros("625", 37), "the plain rate")
	w.fire("Shop", p, "buyCosmic")
	t.equal(w.denied(p), "Unavailable", "buyCosmic with the test off")
	w.folder:SetAttribute("CosmicRanks", nil)
	snap = w.snap(p)
	t.equal(snap.cosmic.stage, 3, "on again: rank 3")
	t.equal(snap.slots[2].rate, zeros("625", 40), "$6.25Td again")
	-- releasing a later catch pays 20 s of its own rate at the rank owned
	w.fire("Preview", p, "species", SOVEREIGN)
	result = w.lift(p, 3, 0.5)
	t.equal(result.rate, zeros("125", 39), "a later Standard Sovereign: $125Dd at rank 3")
	t.equal(result.payout, zeros("25", 41), "payout $2.5Td")
	local coins = w.LiftService.getProfile(p).coins
	w.decide(p, "Release")
	t.equal(w.notice(p, "Released").coins, zeros("25", 41), "Released.coins")
	t.check(B.compare(w.LiftService.getProfile(p).coins, B.add(coins, zeros("25", 41))) >= 0, "paid in full on top of the income")
	w.close()
end

cases["15 variants: rolled once per catch from their own stream; Result, pending, slot, notices and setExhibit carry them"] = function(t)
	local w = open(t, { pier = true })
	local Cash = w.Cash
	local p = w.join(41)
	w.variants = { 0.9999, 0.9999 } -- would be Colossal / Celestial
	local first = w.lift(p, 1, 0.5)
	t.equal(first.size, "Standard", "the scripted first catch stays Standard")
	t.equal(first.mutation, "Natural", "and Natural")
	t.equal(#w.variants, 2, "no variant roll was made for it")
	w.variants = nil
	w.decide(p, "Dock", 1)
	local exhibit = nil
	for _, call in ipairs(w.pierCalls) do
		if call.method == "setExhibit" and call.args[1] == 1 and call.args[2] == first.speciesId then
			exhibit = call
		end
	end
	t.check(exhibit ~= nil, "PierBuilder.setExhibit was called for slot 1")
	t.equal(exhibit.args.n, 3, "with one extra last argument")
	t.equal(exhibit.args[3].size, "Standard", "its size")
	t.equal(exhibit.args[3].mutation, "Natural", "its mutation")
	-- the catch roll says Common (U = 0.5); the variant stream says Giant / Gilded: independent
	w.U = 0.5
	w.variants = { 0.99, 0.97 }
	local result = w.lift(p, 2, 0.5)
	t.equal(result.tier, 1, "a Common")
	t.equal(result.size, "Giant", "Giant")
	t.equal(result.mutation, "Gilded", "Gilded")
	t.equal(result.rate, Cash.rate(result.speciesId, "Giant", "Gilded"), "its own rate")
	t.equal(result.rate, "5", "1 x 2.5 x 2")
	t.equal(result.payout, "100", "payout")
	local snap = w.last("Snapshot", p)
	t.equal(snap.pending.size, "Giant", "snapshot.pending.size")
	t.equal(snap.pending.mutation, "Gilded", "snapshot.pending.mutation")
	t.equal(snap.pending.rate, "5", "snapshot.pending.rate")
	local saved = w.LiftService.getProfile(p).pendingCatch
	t.equal(saved.size, "Giant", "saved on the pending catch")
	t.equal(saved.mutation, "Gilded", "with its mutation")
	t.equal(saved.uid, result.uid, "and its uid")
	w.decide(p, "Dock", 2)
	local docked = w.notice(p, "Docked")
	t.equal(docked.size, "Giant", "Docked.size")
	t.equal(docked.mutation, "Gilded", "Docked.mutation")
	t.equal(docked.rate, "5", "Docked.rate")
	snap = w.snap(p)
	t.equal(snap.slots[2].size, "Giant", "slot size")
	t.equal(snap.slots[2].mutation, "Gilded", "slot mutation")
	t.equal(snap.slots[2].rate, "5", "slot rate")
	t.equal(snap.slots[2].uid, result.uid, "the specimen kept its uid")
	t.equal(snap.rate, "6", "tank rate 1 + 5")
	local last = w.pierCalls[#w.pierCalls]
	for i = #w.pierCalls, 1, -1 do
		if w.pierCalls[i].method == "setExhibit" then
			last = w.pierCalls[i]
			break
		end
	end
	t.equal(last.args[1], 2, "setExhibit slot 2")
	t.equal(last.args[3].size, "Giant", "setExhibit size")
	t.equal(last.args[3].mutation, "Gilded", "setExhibit mutation")
	-- a duplicate of the species docks beside it and earns; swapping reports both rates
	w.variants = { 0.5, 0.5 }
	local twin = w.lift(p, 3, 0.5)
	t.equal(twin.speciesId, result.speciesId, "the same species again")
	t.equal(twin.size, "Standard", "Standard this time")
	t.check(twin.uid ~= result.uid, "another specimen")
	w.decide(p, "Dock", 3)
	t.equal(w.snap(p).rate, "7", "both earn: 1 + 5 + 1")
	w.fire("Pin", p, 2, true)
	w.variants = { 0.9999, 0.9999 }
	local rare = w.lift(p, 4, 0.5)
	t.equal(rare.size, "Colossal", "Colossal")
	t.equal(rare.mutation, "Celestial", "Celestial")
	t.equal(rare.rate, "50", "1 x 5 x 10")
	w.decide(p, "Swap", 2)
	t.equal(w.denied(p), "SlotPinned", "a pinned slot is never swapped")
	w.fire("Decision", p, rare.catchId, "Swap", 3)
	local swapped = w.notice(p, "Swapped")
	t.equal(swapped.slot, 3, "Swapped.slot")
	t.equal(swapped.rate, "50", "Swapped.rate")
	t.equal(swapped.oldRate, "1", "Swapped.oldRate")
	t.equal(swapped.gain, "49", "Swapped.gain")
	t.equal(swapped.loss, "0", "Swapped.loss")
	t.equal(w.snap(p).rate, "56", "1 + 5 + 50")
	-- a boosted slam's catch gets its variants too, saved with the debit
	w.fire("Preview", p, "charges", 1)
	w.variants = { 0.9, 0.985 }
	w.fire("Begin", p, 5, { boosted = true })
	w.fire("Release", p, 5, 100, false)
	local slam = w.last("Result", p)
	t.equal(slam.boosted, true, "boosted")
	t.equal(slam.size, "Large", "the slam's catch is Large")
	t.equal(slam.mutation, "Gilded", "and Gilded")
	t.equal(w.LiftService.getProfile(p).pendingCatch.size, "Large", "saved with the catch")
	t.equal(slam.rate, Cash.rate(slam.speciesId, "Large", "Gilded"), "its rate")
	w.decide(p, "Release")
	t.equal(w.notice(p, "Released").coins, slam.payout, "its payout")
	w.close()
end

cases["16 the bouncing meter through the remotes: any hold up to maxMs, Perfect near every peak, the server's own reading"] = function(t)
	local w = open(t)
	local p = ready(w, 41)
	local seq = 1
	-- { real hold in seconds, heldMs the client claims, Perfect?, heldMs the server uses }
	local rows = {
		{ 1.2, 1200, true, 1200 }, -- the top of the first sweep
		{ 1.1, 1100, true, 1100 }, -- inside the green zone on the way up
		{ 1.3, 1300, true, 1300 }, -- and on the way back down
		{ 0.9, 900, false, 900 }, -- below the zone
		{ 2.4, 2400, false, 2400 }, -- the bottom after one bounce
		{ 3.6, 3600, true, 3600 }, -- the second peak (the old meter stopped at 1.2 s)
		{ 10.8, 10800, true, 10800 }, -- the fifth peak
		{ 11.9, 11900, false, 11900 }, -- almost maxMs, near the bottom
		{ 0.5, 1200, false, 500 }, -- a client that lies by more than the tolerance gets the server's reading
		{ 0.6, 99999, false, 600 }, -- so does one that claims more than maxMs
		{ 1.0, 1200, true, 1200 }, -- within the tolerance the client's reading is taken, as before
	}
	for _, row in ipairs(rows) do
		seq = seq + 1
		w.fire("Begin", p, seq)
		w.wait(row[1] - 0.05)
		w.fire("Release", p, seq, row[2], false)
		local result = w.last("Result", p)
		local label = " (hold " .. row[1] .. " s, claimed " .. row[2] .. " ms)"
		t.equal(result.seq, seq, "result" .. label)
		t.near(result.heldMs, row[4], "heldMs" .. label, 0.001)
		t.equal(result.perfect, row[3], "perfect" .. label)
		t.equal(result.perfect, w.CatchMath.isPerfect(result.heldMs), "perfect = CatchMath.isPerfect(heldMs)" .. label)
		t.equal(result.timingLuck, row[3] and 1.5 or 1, "timingLuck" .. label)
		t.near(result.luck, result.normalLuck * (row[3] and 1.5 or 1), "luck" .. label)
		w.decide(p, "Release")
	end
	local M = w.Config.tuning.meter
	t.equal(M.durationMs, 1200, "the old field the Controller reads is still there")
	t.equal(M.sweepMs, 1200, "sweepMs")
	t.equal(M.perfectFrom, 0.86, "perfectFrom")
	t.equal(M.maxMs, 12000, "maxMs")
	w.fire("Begin", p, seq + 1)
	w.fire("Release", p, seq + 1, 0 / 0, false)
	t.equal(w.denied(p), "BadArguments", "a NaN hold is refused")
	w.close()
end

cases["17 legacy save on a live server: migrated on join (the bought station becomes the bar), saved as version 3, unsafe balance kept for review"] = function(t)
	local folder = t.H.sandbox(t.server, t.shared)
	local Store = require(folder.Store)
	local backend = Store.memoryBackend(t.H.JSON)
	local function old(fields)
		local data = {
			strength = 0, coins = 0, carry = 0, pearl = 1, baits = { true }, bait = 1, stationLevel = 1,
			passes = { strong = false, rich = false, sweep = false, space = false }, trails = { owned = {} },
			LuckyShop = { charges = 0, minis = {}, receipts = {} }, cashReceipts = {}, serial = 0,
			slots = { false, false, false, false, false, false, false, false }, log = {}, catches = 0,
			firstDockDone = false, lastAccrue = 0, nextUid = 1,
		}
		for key, value in pairs(fields) do
			data[key] = value
		end
		return t.H.JSON.decode(t.H.JSON.encode({ version = 1, rev = 3, savedAt = 0, data = data }))
	end
	backend.docs.u_41 = old({
		strength = 300, coins = 987654, carry = 0.4567, stationLevel = 6, catches = 9, firstDockDone = true, nextUid = 3,
		slots = { { uid = 1, speciesId = "01-Sunstar-Koi", name = "Sunstar Koi", rate = 1, tier = 1, pinned = false }, { uid = 2, speciesId = "06-Pearlclaw-Titan", name = "Pearlclaw Titan", rate = 50, tier = 6, pinned = true }, false, false, false, false, false, false },
		log = { ["01-Sunstar-Koi"] = 5, ["06-Pearlclaw-Titan"] = 1 },
		cashReceipts = { old1 = { key = "pack1", productId = 3743927452, coins = 5000 } },
	})
	backend.docs.u_42 = old({ strength = 30, coins = 2 ^ 70, catches = 1, firstDockDone = true })
	local w = t.H.world(folder, { isStudio = false, backend = backend })
	local p = w.join(41)
	local snap = w.last("Snapshot", p)
	t.equal(snap.saved, true, "saved")
	t.equal(snap.coins, "987654", "coins: converted exactly")
	t.equal(snap.milli, 456, "the fraction, in thousandths, rounded down")
	t.equal(snap.strength, 300, "Strength")
	t.equal(snap.chain, nil, "no chain: 600 m of reach by Strength alone")
	t.equal(snap.depth, 600, "the same depth as before")
	t.equal(snap.zonesUnlocked, 4, "the same zones as before")
	t.equal(snap.cosmic.stage, 0, "no Cosmic rank")
	t.equal(snap.cosmic.bestDepth, 0, "best landed: what the catch log proves (Shallows catches: 0 m), never the Strength")
	t.equal(snap.station.level, 6, "the station bought with cash before phase 7 (6) is the purchased bar, not the Strength's tier (4)")
	t.equal(snap.gym.barName, "Frostfang", "Frostfang")
	t.equal(snap.gym.level, 1, "a new training level")
	t.equal(snap.gym.xp, 0, "a new XP meter")
	t.equal(snap.slam.tier, 4, "the slam bar follows Strength (300 -> tier 4)")
	t.equal(snap.slots[1].size, "Standard", "variants default")
	t.equal(snap.slots[2].mutation, "Natural", "variants default (2)")
	t.equal(snap.slots[2].pinned, true, "pin kept")
	t.equal(snap.slots[2].rate, "125", "the Titan earns the kit's $125")
	t.equal(snap.rate, "126", "tank rate")
	t.equal(snap.slots[2].yieldPct, 100, "(phase 12) an old creature: the neutral earnings roll, no random one")
	t.equal(snap.slots[2].catchMeters, nil, "and no landing invented")
	t.equal(snap.log["01-Sunstar-Koi"], 5, "journal kept")
	local profile = w.LiftService.getProfile(p)
	t.equal(profile.stationLevel, 6, "the bought station stays on file")
	t.equal(profile.cashReceipts.old1.coins, "5000", "history amount as a digit string")
	t.equal(backend.docs.u_41.version, 1, "the store still holds the old save until the first write")
	-- the old receipt is still known: no second grant
	t.equal(w.LiftService.processReceipt({ PlayerId = 41, ProductId = 3743927452, PurchaseId = "old1" }), GRANTED, "old receipt acknowledged")
	t.check(w.Cash.BigCash.compare(profile.coins, "990000") < 0, "not granted twice: " .. tostring(profile.coins))
	w.leave(p)
	local doc = backend.docs.u_41
	t.equal(doc.version, 5, "saved as the current version")
	t.equal(doc.data.schema, 5, "the current schema")
	t.equal(type(doc.data.coins), "string", "coins stored as a digit string")
	t.equal(doc.data.carry, nil, "no carry")
	t.equal(doc.data.chainIndex, nil, "no chain is stored")
	t.equal(doc.data.gym.barId, 6, "the gym is stored: bar 6")
	t.equal(doc.backup.version, 1, "with the untouched version 1 save beside it")
	t.equal(doc.backup.data.stationLevel, 6, "as it was")
	t.equal(doc.data.slots[1].rate, nil, "no frozen rate stored")
	-- the unsafe balance
	local q = w.join(42)
	local unsafe = w.last("Snapshot", q)
	t.equal(unsafe.coins, "0", "unsafe: the wallet starts at 0")
	t.equal(unsafe.gym.barId, 1, "unsafe: the free bar (its saved station level was 1)")
	t.equal(unsafe.depth, 60, "unsafe: the reach of its Strength")
	t.equal(w.LiftService.getProfile(q).legacyCoins.coins, 2 ^ 70, "unsafe: the old value is kept for review")
	w.leave(q)
	t.equal(backend.docs.u_42.data.legacyCoins.coins, 2 ^ 70, "and stored")
	t.equal(backend.docs.u_42.data.coins, "0", "with the new wallet")
	w.stop()
	folder:Destroy()

	-- rejoin on another server: nothing is converted or granted a second time
	local w2 = open(t, { isStudio = false, backend = backend, jobId = "job-2" })
	local p2 = w2.join(41)
	local again = w2.last("Snapshot", p2)
	t.check(w2.Cash.BigCash.compare(again.coins, "987654") >= 0 and w2.Cash.BigCash.compare(again.coins, "990000") < 0, "coins after the rejoin: " .. tostring(again.coins))
	t.equal(again.chain, nil, "no chain after the rejoin")
	t.equal(again.gym.barId, 6, "the purchased bar after the rejoin")
	t.equal(again.depth, 600, "the same depth after the rejoin")
	t.equal(again.slots[2].pinned, true, "tank after the rejoin")
	w2.close()
end

cases["18 big cash: earn, save, leave and rejoin through the memory store; exact to the last digit"] = function(t)
	local w = open(t, { store = "memory" })
	local Cash = w.Cash
	local B = Cash.BigCash
	local p = ready(w, 41)
	w.fire("Preview", p, "station", 3) -- own Volt Eel (preview)
	w.fire("Preview", p, "strength", 1700000)
	w.fire("Preview", p, "cosmic", 3)
	w.fire("Preview", p, "pass", "space", true)
	w.fire("Preview", p, "pass", "rich", true)
	w.fire("Preview", p, "species", SOVEREIGN, { size = "Colossal", mutation = "Celestial" })
	local result = w.lift(p, 2, 0.5)
	t.equal(result.rate, zeros("625", 40), "$6.25Td")
	w.decide(p, "Dock", 11)
	w.fire("Preview", p, "coins", "123456789012345678901234567890123456789012")
	local snap = w.last("Snapshot", p)
	t.equal(snap.coins, "123456789012345678901234567890123456789012", "a 42-digit balance, exact")
	t.equal(snap.capacity, 11, "11 slots")
	local rate = B.mulSmall(B.add(zeros("625", 40), "1"), 2)
	t.equal(snap.rate, rate, "tank rate: (6.25Td + 1) x 2")
	-- ten seconds later the server's balance is exactly what the client computes from the snapshot
	w.wait(10)
	local later = w.snap(p)
	local elapsedMs = math.floor(later.serverTime * 1000) - math.floor(snap.serverTime * 1000)
	local wantCoins, wantMilli = Cash.settle(snap.coins, snap.rate, elapsedMs, snap.milli)
	t.equal(later.coins, wantCoins, "exact income after " .. elapsedMs .. " ms")
	t.equal(later.milli, wantMilli, "exact remainder")
	t.equal(#later.coins, 45, "45 digits now")
	-- leave: settled and saved as a digit string
	w.leave(p)
	local doc = w.backend.docs.u_41
	t.equal(type(doc.data.coins), "string", "stored as a digit string")
	t.check(B.compare(doc.data.coins, later.coins) >= 0, "nothing lost on the way out")
	t.equal(doc.data.chainIndex, nil, "no chain is stored")
	t.equal(doc.data.gym.barId, 3, "the bar is stored")
	t.equal(doc.data.cosmicStage, 3, "rank stored")
	t.equal(doc.data.bestLanded, 3400000, "depth record stored")
	t.equal(doc.data.slots[11].size, "Colossal", "size stored")
	t.equal(doc.data.slots[11].mutation, "Celestial", "mutation stored")
	t.equal(doc.data.slots[11].rate, nil, "no rate stored")
	local stored = doc.data.coins
	local backend = w.backend
	w.close()
	-- rejoin (the passes come back from Roblox): no offline income, the same rate
	local w2 = open(t, { store = "memory", backend = backend, jobId = "job-2" })
	local passes = w2.Config.tuning.monetization.passes
	w2.owns[passes.space.id] = true
	w2.owns[passes.rich.id] = true
	local p2 = w2.join(41)
	local back = w2.snap(p2)
	t.equal(back.rate, rate, "the same income after the rejoin")
	t.equal(back.slots[11].size, "Colossal", "size after the rejoin")
	t.equal(back.slots[11].rate, zeros("625", 40), "its rate, recalculated")
	t.equal(back.chain, nil, "no chain")
	t.equal(back.gym.barId, 3, "the purchased bar")
	t.equal(back.depth, 3400000, "the reach: 2 x Strength, far below 500,000 m")
	t.equal(back.cosmic.stage, 3, "rank")
	t.equal(back.cosmic.bestDepth, 3400000, "depth record")
	t.equal(back.depth, 3400000, "reach")
	local gained = B.sub(back.coins, stored)
	t.check(B.compare(gained, B.mulSmall(rate, 1)) < 0, "less than a second of income since the rejoin (no offline income): " .. gained)
	w2.close()
end

-- how often the pier was told to show pull-up bar `tier` (nil: any)
local function rigCalls(w, tier)
	local n = 0
	for _, call in ipairs(w.pierCalls) do
		if call.method == "setRigTier" and (tier == nil or call.args[1] == tier) then
			n = n + 1
		end
	end
	return n
end

-- everything a rep could change, as one text: Strength / level / XP / the carried fifths
local function gymMark(profile)
	local gym = profile.gym
	return table.concat({ profile.strength, gym.level, gym.xp, gym.carryS or 0, gym.carryX or 0 }, "/")
end

-- Strength in fifths: the whole points and the fifths still carried (a rep on the free bar adds 2)
local function gymFifths(profile)
	return profile.strength * 5 + (profile.gym.carryS or 0)
end

cases["19 gym: automatic training on the server's clock (GymAction Start, then a rep every 0.6 s worth 2/5 of the bar's kit rep); 50 reps = level 2, 80 / 200 XP, 20 Strength, 40 m; the 63rd rep = 50 m; stops on Stop, distance, death, a pending catch; the old Train remote grants nothing"] = function(t)
	local w = open(t, { pier = true })
	local p = w.join(41)
	local profile = w.LiftService.getProfile(p)
	-- the tutorial gate: before the first catch is docked the gym is closed
	w.move(p, "training")
	local closed = w.gym(p, "Start")
	t.check(closed ~= nil and closed.active == false, "before the first dock: no training")
	w.tick(2)
	t.equal(profile.strength, 0, "and no rep")
	w.move(p, "station")
	w.lift(p, 1, 0.5)
	w.decide(p, "Dock", 1)
	w.move(p, "training")
	w.clear()
	t.equal(rigCalls(w), rigCalls(w, 1), "so far the plot only ever showed bar 1")
	local shown = rigCalls(w)
	-- nothing on Start; two more Start inputs neither restart nor double the rep
	w.time = 1000
	local state = w.gym(p, "Start", nil, 0)
	t.equal(state.active, true, "training")
	t.equal(state.strength, 0, "nothing on Start")
	t.equal(w.count("Notice", p, "Trained"), 0, "no rep yet")
	w.gym(p, "Start", nil, 0.2)
	w.gym(p, "Start", nil, 0.2)
	w.tick(0.1)
	t.equal(gymMark(profile), "0/1/0/0/0", "0.5 s: not yet")
	w.tick(0.1)
	t.equal(gymMark(profile), "0/1/4/2/0", "one rep, exactly 0.6 s after the FIRST Start: 4 XP and 2 fifths of a Strength")
	local first = w.notice(p, "Trained")
	t.check(first.gain == 0 and first.xpGained == 4 and first.xpGain == 10 and first.strength == 0, "Trained: the whole amounts of that rep (no whole Strength yet), xpGain = the bar's kit value")
	local firstState = w.gymState(p)
	t.check(firstState.rep.strength == 0 and firstState.rep.xp == 4 and firstState.strengthGain == 1 and firstState.xpGain == 10, "the gym state says the same")
	t.check(firstState.pace.num == 2 and firstState.pace.den == 5 and firstState.strengthPerMinute == 40 and firstState.xpPerMinute == 400, "pace 2/5; 40 Strength and 400 XP a minute")
	t.check(firstState.nextStrengthPerMinute == 80 and firstState.nextXpPerMinute == 560, "the next bar: 80 and 560 a minute")
	w.tick(0)
	t.equal(gymMark(profile), "0/1/4/2/0", "the same instant gives no second rep")
	w.tick(0.5)
	t.equal(gymMark(profile), "0/1/4/2/0", "0.5 s later: not yet")
	w.tick(0.1)
	t.equal(gymMark(profile), "0/1/8/4/0", "the second rep 0.6 s after the first, with nothing from the client")
	w.tick(0.6)
	t.equal(gymMark(profile), "1/1/12/1/0", "the third: 6 fifths = the first whole Strength")
	t.equal(w.notice(p, "Trained").gain, 1, "Trained.gain 1 on that rep")
	for _ = 4, 50 do
		w.tick(0.6)
	end
	local snap = w.snap(p)
	t.equal(snap.strength, 20, "50 reps (30 s = 20 kit reps): 20 Strength")
	t.equal(snap.depth, 40, "40 m")
	t.equal(snap.gym.level, 2, "level 2")
	t.equal(snap.gym.xp, 80, "80 XP")
	t.equal(snap.gym.needed, 200, "of 200")
	t.equal(snap.gym.barName, "Driftwood Dock", "on Driftwood Dock")
	t.equal(snap.station.level, 1, "station.level")
	t.check(snap.gym.carryS == 0 and snap.gym.carryX == 0 and snap.gym.pace.num == 2 and snap.gym.pace.den == 5, "nothing carried after 50; the snapshot has the pace")
	t.check(snap.gym.strengthPerMinute == 40 and snap.gym.xpPerMinute == 400 and snap.gym.strengthGain == 1 and snap.gym.xpGain == 10, "snapshot.gym: per kit rep and per minute")
	t.equal(w.count("Notice", p, "Trained"), 50, "one Trained notice per rep")
	local trained = w.notice(p, "Trained")
	t.equal(trained.strength, 20, "Trained.strength")
	t.equal(trained.gain, 1, "Trained.gain")
	t.equal(trained.xp, 80, "Trained.xp")
	t.equal(trained.level, 2, "Trained.level")
	t.equal(trained.depth, 40, "Trained.depth")
	t.equal(trained.station, 1, "Trained.station: the purchased bar")
	t.equal(w.count("Notice", p, "GymLevel"), 1, "one GymLevel notice")
	t.equal(w.notice(p, "GymLevel").level, 2, "GymLevel.level")
	t.equal(w.count("Notice", p, "LevelUp"), 0, "no new slam bar yet")
	local live = w.gymState(p)
	t.check(live.level == 2 and live.xp == 80 and live.needed == 200 and live.strength == 20 and live.reach == 40, "the kit's state agrees")
	t.check(live.active == true and live.barName == "Driftwood Dock", "still training, on Driftwood Dock")
	-- thirteen more: 50 m after the 63rd, the Coral Kingdom, and the SLAM bar's tier 2 (LevelUp); the pull-up bar stays
	for _ = 51, 62 do
		w.tick(0.6)
	end
	snap = w.snap(p)
	t.check(snap.strength == 24 and snap.depth == 48 and snap.zonesUnlocked == 1, "62 reps: 24 Strength, 48 m, the Shallows")
	w.tick(0.6)
	snap = w.snap(p)
	t.equal(snap.depth, 50, "the 63rd rep: 50 m")
	t.equal(snap.zonesUnlocked, 2, "the Coral Kingdom, with no purchase")
	t.equal(snap.zone.index, 2, "the next lift fishes zone 2")
	t.equal(w.count("Notice", p, "LevelUp"), 1, "the new slam bar is announced")
	t.equal(w.notice(p, "LevelUp").level, 2, "slam tier 2")
	t.equal(snap.level.index, 2, "snapshot.level: slam tier 2")
	t.equal(snap.slam.tier, 2, "snapshot.slam: tier 2")
	t.equal(snap.station.level, 1, "the pull-up bar is still bar 1")
	t.equal(profile.gym.barId, 1, "saved bar 1")
	t.equal(w.count("Notice", p, "Bought"), 0, "nothing was bought")
	t.equal(rigCalls(w), shown, "training never told the plot to change the pull-up bar")
	-- STOP ends it
	w.gym(p, "Stop")
	local mark = gymMark(profile)
	t.equal(mark, "25/2/132/1/0", "63 reps: 25 Strength and 1 fifth, level 2 with 132 XP")
	w.tick(5)
	t.equal(gymMark(profile), mark, "stopped: no rep")
	-- walking away mid-rep
	w.gym(p, "Start")
	w.tick(0.4)
	w.move(p, "far")
	w.tick(0.4)
	t.equal(gymMark(profile), mark, "walked away mid-rep: nothing")
	t.equal(w.gymState(p).active, false, "training ended")
	w.move(p, "training")
	w.tick(3)
	t.equal(gymMark(profile), mark, "coming back neither finishes it nor starts again by itself")
	-- dying mid-rep
	w.gym(p, "Start")
	w.tick(0.4)
	p.humanoid.Health = 0
	w.tick(0.4)
	t.equal(gymMark(profile), mark, "died mid-rep: nothing")
	p.humanoid.Health = 100
	w.tick(3)
	t.equal(gymMark(profile), mark, "and nothing afterwards")
	-- an undecided catch: the gym is closed until it is decided
	w.move(p, "station")
	w.lift(p, 2, 0.5)
	w.move(p, "training")
	local busy = w.gym(p, "Start")
	t.equal(busy.active, false, "a pending catch: no training")
	w.tick(2)
	t.equal(gymMark(profile), mark, "and no rep")
	w.decide(p, "Release")
	w.reps(p, 1)
	t.equal(gymMark(profile), "25/2/136/3/0", "decided: training works again, and the carry went on from 1 fifth (Stop / Start kept it)")
	mark = gymMark(profile)
	-- the old client-timed remote grants nothing and says nothing
	w.clear()
	for seq = 1, 5 do
		w.fire("Train", p, seq)
		w.wait(2)
	end
	t.equal(gymMark(profile), mark, "Train grants nothing")
	t.equal(w.count("Notice", p), 0, "and answers nothing")
	t.equal(#w.gymWarnings, 0, "the gym never failed")
	w.close()
end

cases["20 gym: at $250 nothing upgrades by itself; Quote / Cancel / Buy(token) deducts $250 once and equips Coral Cove, adding no Strength, depth or level; Bought { kind = bar }; setRigTier(2) once; saved at once; then 5 reps = +4 Strength, +28 XP; leave and rejoin keep it, the rep carry included"] = function(t)
	local w = open(t, { isStudio = false, store = "memory", pier = true })
	local B = w.Cash.BigCash
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	profile.coins = "250" -- exactly $250 (a live server has no Preview)
	w.move(p, "training")
	-- wait, train, let the wallet grow: nothing upgrades itself
	w.wait(30)
	w.reps(p, 3)
	local snap = w.snap(p)
	t.check(B.compare(snap.coins, "250") > 0, "the wallet grew: " .. tostring(snap.coins))
	t.equal(snap.station.level, 1, "still the free bar")
	t.equal(snap.gym.next.price, "250", "Coral Cove is there to buy")
	t.equal(gymMark(profile), "1/1/12/1/0", "3 reps: 6 fifths of a Strength (1 and 1 carried), 12 XP")
	t.equal(profile.gym.barId, 1, "saved bar 1")
	t.equal(w.count("Notice", p, "Bought"), 0, "nothing was bought")
	t.equal(rigCalls(w), rigCalls(w, 1), "the plot shows bar 1")
	-- Quote, then Cancel
	local quote = w.gym(p, "Quote")
	t.check(type(quote.quote) == "string" and #quote.quote > 0, "a quote token")
	t.equal(quote.nextName, "Coral Cove", "the offer's name")
	t.equal(quote.nextCostLabel, "$250", "the offer's price")
	t.equal(profile.gym.barId, 1, "a quote buys nothing")
	w.gym(p, "Cancel")
	local cancelled = w.gym(p, "Buy", quote.quote)
	t.equal(cancelled.purchased, false, "a cancelled quote buys nothing")
	t.equal(profile.gym.barId, 1, "still bar 1")
	t.check(B.compare(profile.coins, "250") > 0, "nothing was spent")
	-- Quote, then Buy with the token
	quote = w.gym(p, "Quote")
	local before = { strength = profile.strength, level = profile.gym.level, xp = profile.gym.xp, mark = gymMark(profile) }
	local calls = w.backend.calls
	local expected = B.sub((w.Profile.walletAt(profile, w.time + 0.05)), "250")
	local bought = w.gym(p, "Buy", quote.quote)
	t.equal(bought.purchased, true, "purchased")
	t.equal(bought.barId, 2, "bar 2")
	t.equal(bought.barName, "Coral Cove", "Coral Cove")
	t.equal(profile.coins, expected, "$250 deducted, once")
	t.equal(profile.gym.barId, 2, "saved bar 2")
	t.check(profile.strength == before.strength and profile.gym.level == before.level and profile.gym.xp == before.xp, "Strength, level and XP unchanged by the purchase")
	t.equal(gymMark(profile), before.mark, "and so is the rep carry")
	t.check(bought.strength == before.strength and bought.reach == 2 * before.strength and bought.level == before.level, "the Buy answer: zero Strength, depth and level added")
	local notice = w.notice(p, "Bought")
	t.check(notice.kind == "bar" and notice.name == "Coral Cove" and notice.id == 2 and notice.price == "250", "Bought { kind = bar, name, id, price }")
	t.equal(w.count("Notice", p, "Bought"), 1, "one Bought notice")
	snap = w.last("Snapshot", p)
	t.equal(snap.station.level, 2, "snapshot station")
	t.equal(snap.station.name, "Coral Cove", "snapshot station name")
	t.equal(snap.gym.next.id, 3, "the next offer is Volt Eel")
	t.equal(snap.rawDepth, 2 * before.strength, "reach unchanged by the purchase: 2 x Strength")
	t.equal(snap.depth, 10, "landing depth unchanged by the purchase (1 Strength: the 10 m floor)")
	t.equal(rigCalls(w, 2), 1, "the plot was told to show bar 2, once")
	-- saved at once: the debit and the bar are in the same stored document
	t.check(w.backend.calls > calls, "the data store was written right away")
	local doc = w.backend.docs.u_41
	t.equal(doc.data.gym.barId, 2, "stored bar")
	t.equal(doc.data.coins, expected, "stored wallet, debited")
	-- the same token again, and an old one
	local replay = w.gym(p, "Buy", quote.quote)
	t.equal(replay.purchased, false, "a replayed token buys nothing")
	t.equal(profile.gym.barId, 2, "no second bar")
	t.check(B.compare(profile.coins, expected) >= 0, "no second charge")
	t.equal(w.count("Notice", p, "Bought"), 1, "still one Bought notice")
	t.equal(rigCalls(w, 3), 0, "the plot never showed bar 3")
	t.equal(gymMark(profile), before.mark, "the duplicate Confirm changed nothing in the gym")
	-- only later reps use Coral Cove (+2 Strength, +14 XP per kit rep): every 5 reps give +4 and +28
	for round = 1, 3 do
		local s0, x0 = profile.strength, profile.gym.xp
		w.reps(p, 5)
		t.equal(profile.strength, s0 + 4, "+4 Strength in 5 reps on Coral Cove, round " .. round)
		t.equal(profile.gym.xp, x0 + 28, "+28 XP in 5 reps on Coral Cove, round " .. round)
	end
	t.equal(w.notice(p, "Trained").xpGain, 14, "Trained.xpGain: the bar's kit value")
	t.equal(gymMark(profile), "13/1/96/1/0", "1 + 12 Strength, 12 + 84 XP, the fifth from before the purchase still carried")
	local strength, level, xp = profile.strength, profile.gym.level, profile.gym.xp
	-- leave, rejoin on another server
	w.leave(p)
	t.equal(w.backend.docs.u_41.data.strength, strength, "the last rep was saved on the way out")
	t.check(w.backend.docs.u_41.data.gym.carryS == 1 and w.backend.docs.u_41.data.gym.carryX == 0, "with the rep carry: gym.carryS 1, gym.carryX 0")
	local backend = w.backend
	w.close()
	local w2 = open(t, { isStudio = false, backend = backend, jobId = "job-2", pier = true })
	local p2 = w2.join(41)
	local back = w2.last("Snapshot", p2)
	t.equal(back.station.level, 2, "Coral Cove after the rejoin")
	t.equal(back.gym.barId, 2, "gym.barId after the rejoin")
	t.check(back.gym.level == level and back.gym.xp == xp and back.strength == strength, "level, XP and Strength after the rejoin")
	t.check(back.gym.carryS == 1 and back.gym.carryX == 0, "and the carry")
	-- the carried fifth counts on the new server: 2 reps on Coral Cove = 1 + 8 fifths = +1 Strength, 4 carried
	w2.move(p2, "training")
	w2.reps(p2, 2)
	t.equal(gymMark(w2.LiftService.getProfile(p2)), "14/1/107/4/1", "after the rejoin: 9 fifths = +1 Strength and 4 carried; 56 fifths of XP = +11 and 1 carried")
	t.equal(rigCalls(w2, 2), 1, "the plot shows the saved bar at load")
	t.equal(rigCalls(w2), 1, "and only that one")
	t.equal(#w2.gymWarnings, 0, "the gym never failed")
	w2.close()
end

cases["21 gym: two players at once: their own reps, wallets, quotes and bars; only the pier owner's purchase redraws the plot; leaving mid-rep grants nothing"] = function(t)
	local w = open(t, { pier = true })
	local B = w.Cash.BigCash
	local a = ready(w, 41) -- the first player: the pier shows this profile
	local b = ready(w, 42)
	local pa, pb = w.LiftService.getProfile(a), w.LiftService.getProfile(b)
	w.fire("Preview", a, "coins", "250")
	w.fire("Preview", b, "coins", "400")
	w.move(a, "training")
	w.move(b, "training")
	w.clear()
	local shown = rigCalls(w)
	-- both train
	w.gym(a, "Start")
	w.gym(b, "Start")
	w.tick(0.6 + 1 / 16)
	t.check(gymMark(pa) == "0/1/4/2/0" and gymMark(pb) == "0/1/4/2/0", "one rep each")
	w.gym(b, "Stop")
	w.tick(0.6 + 1 / 16)
	t.check(gymMark(pa) == "0/1/8/4/0" and gymMark(pb) == "0/1/4/2/0", "A goes on alone")
	w.gym(a, "Stop")
	t.equal(w.count("Notice", a, "Trained"), 2, "A's notices are A's")
	t.equal(w.count("Notice", b, "Trained"), 1, "B's are B's")
	-- quotes are per player
	local qa = w.gym(a, "Quote")
	t.check(type(qa.quote) == "string", "A's quote")
	local stolen = w.gym(b, "Buy", qa.quote)
	t.equal(stolen.purchased, false, "B cannot buy with A's token")
	t.equal(pb.gym.barId, 1, "B's bar is untouched")
	t.check(B.compare(pb.coins, "400") >= 0, "B's wallet is untouched")
	local qb = w.gym(b, "Quote")
	t.check(type(qb.quote) == "string" and qb.quote ~= qa.quote, "B's own token")
	-- B (not the pier's owner) buys: B's bar, B's wallet; A and the plot are untouched
	local walletA = pa.coins
	local bought = w.gym(b, "Buy", qb.quote)
	t.equal(bought.purchased, true, "B bought")
	t.equal(pb.gym.barId, 2, "B owns bar 2")
	t.check(B.compare(pb.coins, "150") >= 0 and B.compare(pb.coins, "250") < 0, "B paid $250: " .. tostring(pb.coins))
	t.check(gymMark(pa) == "0/1/8/4/0" and gymMark(pb) == "0/1/4/2/0", "no Strength, XP or carry moved, for either")
	t.equal(pa.gym.barId, 1, "A's bar did not change")
	t.equal(pa.coins, walletA, "A's wallet did not change")
	t.equal(w.count("Notice", a, "Bought"), 0, "A heard nothing")
	t.equal(w.count("Notice", b, "Bought"), 1, "B was told")
	t.equal(rigCalls(w), shown, "the plot (A's) was not redrawn by B's purchase")
	-- A buys with A's still valid token: A's bar, and now the plot follows
	local walletB = pb.coins
	local mine = w.gym(a, "Buy", qa.quote)
	t.equal(mine.purchased, true, "A bought")
	t.equal(pa.gym.barId, 2, "A owns bar 2")
	t.equal(pb.coins, walletB, "B's wallet did not change")
	t.equal(pb.gym.barId, 2, "B's bar did not change")
	t.equal(rigCalls(w, 2), 1, "the plot shows A's new bar, once")
	t.equal(w.snap(a).station.level, 2, "A's snapshot")
	t.equal(w.snap(b).station.level, 2, "B's snapshot")
	-- a third player leaves mid-rep: nothing is granted
	local c = ready(w, 43)
	local pc = w.LiftService.getProfile(c)
	w.move(c, "training")
	w.gym(c, "Start")
	w.tick(0.4)
	w.leave(c)
	w.tick(1)
	w.tick(1)
	t.equal(gymMark(pc), "0/1/0/0/0", "left mid-rep: no Strength, no XP, no carry")
	t.check(gymMark(pa) == "0/1/8/4/0" and gymMark(pb) == "0/1/4/2/0", "the others are untouched")
	t.equal(#w.gymWarnings, 0, "the gym never failed")
	w.close()
end

cases["22 gym: a purchase whose save fails is not lost and not doubled: debit and bar stay together on the live profile and the next save carries both"] = function(t)
	local w = open(t, { isStudio = false, store = "memory", pier = true })
	local B = w.Cash.BigCash
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	profile.coins = "250"
	w.move(p, "training")
	t.equal(w.Store.save(41), true, "saved before")
	local quote = w.gym(p, "Quote")
	w.backend.fail = "before"
	local expected = B.sub((w.Profile.walletAt(profile, w.time + 0.05)), "250")
	local bought = w.gym(p, "Buy", quote.quote)
	w.backend.fail = nil
	t.equal(bought.purchased, true, "the purchase is committed on the live profile")
	t.equal(profile.gym.barId, 2, "bar 2")
	t.equal(profile.coins, expected, "debited once")
	t.equal(w.backend.docs.u_41.data.gym.barId, 1, "the store still has the old state: both fields, together")
	t.check(B.compare(w.backend.docs.u_41.data.coins, "250") >= 0, "with the undebited wallet")
	t.equal(w.Store.save(41), true, "the next save")
	t.equal(w.backend.docs.u_41.data.gym.barId, 2, "carries the bar")
	t.check(B.compare(w.backend.docs.u_41.data.coins, expected) >= 0 and B.compare(w.backend.docs.u_41.data.coins, "250") < 0, "and the debit: " .. tostring(w.backend.docs.u_41.data.coins))
	t.equal(w.count("Notice", p, "Bought"), 1, "one Bought notice")
	t.equal(w.gym(p, "Buy", quote.quote).purchased, false, "the token is used up")
	t.equal(profile.gym.barId, 2, "no second bar")
	w.close()
end

----------------------------------------------------------------------------------------
-- phase 9: the Bait Shop, Royal Feast, the kit's luck formula (through the remotes)
----------------------------------------------------------------------------------------
local function fmt8(x)
	return string.format("%.8f", x)
end

-- Shop "baitQuote" -> the quote the server answered with on BaitOffer (nil when it refused)
local function baitQuote(t, w, p, id)
	w.fire("Shop", p, "baitQuote", id)
	local gotId, quote = w.last("BaitOffer", p)
	t.equal(gotId, id, "BaitOffer answers for " .. tostring(id))
	return quote
end

-- the last PierBuilder.setBait(index) the server asked for
local function lastSetBait(w)
	for i = #w.pierCalls, 1, -1 do
		if w.pierCalls[i].method == "setBait" then
			return w.pierCalls[i].args[1]
		end
	end
	return nil
end

cases["23 Bait Shop: snapshot.baitShop; quote -> BaitOffer with pools and a token; buy with the token (one dollar short, exact price leaves 0, +5 portions, an empty chain takes the food); a used, a made-up, an expired and an outdated token; Locked one metre short; nothing while a lift is in flight; the old ladder is Gone"] = function(t)
	local w = open(t, { pier = true })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	local snap = w.snap(p)
	for _, field in ipairs({ "baitShop", "aurora", "luck", "bait", "pearl" }) do
		t.check(snap[field] ~= nil, "snapshot." .. field)
	end
	t.equal(snap.baitShop.eligible, true, "baitShop.eligible")
	t.equal(snap.baitShop.bestLanded, 10, "the first catch landed at 10 m")
	t.equal(#snap.baitShop.items, 12, "12 foods")
	local first = snap.baitShop.items[1]
	t.check(first.id == "bread_bite" and first.index == 1 and first.name == "Bread Bite" and first.biome == "Shallows" and first.zone == 1, "item 1")
	t.check(first.depth == 0 and first.price == "40" and first.bonus == 1 and first.uses == 5 and first.unlocked == true and first.stock == 0, "item 1 numbers")
	t.equal(snap.baitShop.items[2].unlocked, false, "Reef Shrimp is locked at 10 m")
	t.equal(snap.baitShop.items[12].price, "32000000000000000000000000000000000000", "Cosmic Starfruit: $32Ud as a digit string")
	t.check(snap.baitShop.equipped == nil and snap.baitShop.portions == 0, "a bare chain")
	local feast = snap.baitShop.feast
	t.check(feast.on == false and feast.owned == false and feast.configured == false and feast.robux == 599, "Royal Feast: not on sale yet")
	t.check(snap.bait.id == nil and snap.bait.name == "Bare chain" and snap.bait.luck == 2 and snap.bait.index == 0, "snapshot.bait")
	t.check(snap.aurora.owned == false and snap.aurora.price == "500", "snapshot.aurora")
	t.equal(lastSetBait(w), 0, "the shelf shows a bare chain")

	-- the quote
	w.fire("Preview", p, "coins", 39)
	local q = baitQuote(t, w, p, "bread_bite")
	t.check(q ~= nil, "a quote")
	t.check(q.id == "bread_bite" and q.kind == "bait" and q.name == "Bread Bite" and q.unlocked == true and q.needDepth == 0, "quote identity")
	t.check(q.price == "40" and q.stock == 0 and q.uses == 5 and q.bonus == 1 and q.eligible == true, "quote numbers")
	t.check(type(q.key) == "string" and #q.key > 8, "an offer token")
	t.check(q.zone.index == 1 and q.zone.id == "Shallows" and q.zone.name == "Shallows", "the confirmed target zone")
	t.check(q.luck.current == 2 and q.luck.selected == 3, "luck now and with the food")
	t.check(q.pools.current.multiplier == 2 and q.pools.currentPerfect.multiplier == 3, "current pools")
	t.check(q.pools.selected.multiplier == 3 and q.pools.selectedPerfect.multiplier == 4.5, "selected pools")
	t.check(q.pools.plain.multiplier == 2 and q.pools.plainPerfect.multiplier == 3, "plain pools")
	t.equal(q.pools.withoutFeast, nil, "withoutFeast is for the Feast quote only")
	t.equal(fmt8(q.pools.current.rarePlus), "18.18181818", "bare Rare+ at base 2")
	t.equal(fmt8(q.pools.selected.rarePlus), "25.00000000", "Bread Bite Rare+")
	t.equal(#q.pools.selected.outcomes, 6, "six named creatures")
	local row = q.pools.selected.outcomes[1]
	t.check(row.id == "01-Sunstar-Koi" and row.name == "Sunstar Koi" and row.tier == "Common" and row.tierIndex == 1 and row.weight == 66000, "row 1")
	t.equal(fmt8(row.percent), "55.00000000", "Common at 3x")
	t.equal(row.seen, true, "the Koi is in the player's log")
	t.equal(q.pools.selected.outcomes[6].seen, false, "the Secret is not")
	t.equal(q.pools.selected.outcomes[6].name, "Pearlclaw Titan", "the disclosure still names the prize")
	t.check(#q.variants.sizes == 4 and q.variants.sizes[1].name == "Standard" and q.variants.sizes[1].percent == 85, "sizes with their chances")
	t.check(#q.variants.mutations == 4 and q.variants.mutations[4].name == "Celestial" and math.abs(q.variants.mutations[4].percent - 0.1) < 1e-12, "mutations with their chances")

	-- one dollar short
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
	t.equal(w.denied(p), "NotEnoughCoins", "one dollar short")
	local short = w.notice(p, "Denied")
	t.check(short.action == "baitBuy" and short.id == "bread_bite" and short.price == "40" and short.missing == "1" and short.name == "Bread Bite", "the refusal says what is missing")
	t.check(w.snap(p).coins == "39" and profile.bait.stock.bread_bite == nil, "nothing changed")
	-- the exact price, with the same token
	w.fire("Preview", p, "coins", 40)
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
	local bought = w.notice(p, "Bought")
	t.check(bought and bought.kind == "bait" and bought.id == "bread_bite" and bought.name == "Bread Bite", "Bought")
	t.check(bought.uses == 5 and bought.stock == 5 and bought.equipped == true and bought.price == "40", "Bought numbers")
	snap = w.snap(p)
	t.equal(snap.coins, "0", "the exact price leaves 0")
	t.check(snap.baitShop.equipped == "bread_bite" and snap.baitShop.portions == 5 and snap.baitShop.items[1].stock == 5, "five portions on the chain")
	t.check(snap.bait.id == "bread_bite" and snap.bait.name == "Bread Bite" and snap.bait.luck == 3 and snap.pearl == 3, "snapshot.bait follows")
	t.check(snap.luck.base == 2 and snap.luck.bonus == 1 and snap.luck.normal == 3 and snap.luck.perfect == 4.5 and snap.luck.auto == 3 and snap.luck.boosted == 100, "snapshot.luck (phase 16: auto = base + bonus)")
	t.equal(lastSetBait(w), 1, "PierBuilder.setBait(1)")
	t.check(profile.bait.lastPurchase.serial == 1 and profile.bait.lastPurchase.cost == "40", "the purchase is on record")

	-- the same message again: the token is used up, nothing happens
	w.fire("Preview", p, "coins", 500)
	local boughtCount, deniedCount = w.count("Notice", p, "Bought"), w.count("Notice", p, "Denied")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
	t.equal(w.count("Notice", p, "Bought"), boughtCount, "no second purchase")
	t.equal(w.count("Notice", p, "Denied"), deniedCount, "and no refusal either: only a Snapshot")
	t.check(profile.bait.stock.bread_bite == 5 and w.snap(p).coins == "500", "nothing spent")
	-- a made-up token
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = "made-up" })
	t.equal(w.denied(p), "Stale", "a made-up token is stale")
	w.fire("Shop", p, "baitBuy", "bread_bite")
	t.equal(w.denied(p), "BadArguments", "the value is { id, key }")
	-- a fresh quote: the second pack goes to the bag
	local q2 = baitQuote(t, w, p, "bread_bite")
	t.check(q2.key ~= q.key and q2.stock == 5 and q2.luck.current == 3 and q2.luck.selected == 3, "a fresh quote")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q2.key })
	bought = w.notice(p, "Bought")
	t.check(bought.stock == 10 and bought.equipped == false, "ten portions; the chain was not empty")
	t.equal(profile.coins, "460", "debited once ($500 - $40)")
	-- an expired token
	local q3 = baitQuote(t, w, p, "bread_bite")
	w.wait(21)
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q3.key })
	t.equal(w.denied(p), "Stale", "a token lives about 20 s")
	-- the loadout changed after the quote
	local q4 = baitQuote(t, w, p, "bread_bite")
	w.fire("Shop", p, "baitEquip", false)
	local removed = w.notice(p, "Equipped")
	t.check(removed.kind == "bait" and removed.id == false and removed.name == "Bare chain", "Equipped: removed")
	t.equal(lastSetBait(w), 0, "PierBuilder.setBait(0)")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q4.key })
	t.equal(w.denied(p), "Stale", "the quote no longer shows what is true")
	t.equal(profile.bait.stock.bread_bite, 10, "nothing bought")
	w.fire("Shop", p, "baitEquip", "bread_bite")
	local equipped = w.notice(p, "Equipped")
	t.check(equipped.kind == "bait" and equipped.id == "bread_bite" and equipped.name == "Bread Bite", "Equipped: Bread Bite")
	t.equal(w.snap(p).baitShop.equipped, "bread_bite", "on the chain again")
	w.fire("Shop", p, "baitEquip", "reef_shrimp")
	t.equal(w.denied(p), "Locked", "a locked food cannot be equipped")
	w.fire("Shop", p, "baitEquip", "no_such_food")
	t.equal(w.denied(p), "BadArguments", "unknown food")

	-- the depth gate: one metre short
	w.fire("Preview", p, "landed", 49)
	w.fire("Preview", p, "coins", 2000)
	local locked = baitQuote(t, w, p, "reef_shrimp")
	t.check(locked.unlocked == false and locked.needDepth == 50 and locked.key == nil and locked.price == "1600", "locked at 49 m: no token")
	w.fire("Shop", p, "baitBuy", { id = "reef_shrimp", key = "none" })
	t.equal(w.denied(p), "Locked", "Locked")
	t.equal(w.notice(p, "Denied").needDepth, 50, "needDepth")
	w.fire("Preview", p, "landed", 50)
	local open2 = baitQuote(t, w, p, "reef_shrimp")
	t.check(open2.unlocked == true and type(open2.key) == "string", "unlocked at 50 m")
	t.check(open2.luck.current == 3 and open2.luck.selected == 4, "Reef Shrimp would give 2 + 2")
	w.fire("Shop", p, "baitBuy", { id = "reef_shrimp", key = open2.key })
	bought = w.notice(p, "Bought")
	t.check(bought.id == "reef_shrimp" and bought.equipped == false and bought.stock == 5, "Reef Shrimp goes to the bag")
	t.equal(w.snap(p).baitShop.equipped, "bread_bite", "Bread Bite stays on the chain")

	-- nothing while a lift is in flight
	local q5 = baitQuote(t, w, p, "bread_bite")
	w.fire("Begin", p, 10)
	t.equal(w.last("Snapshot", p).state, "Charging", "charging")
	t.equal(baitQuote(t, w, p, "bread_bite"), nil, "no quote while a lift is in flight")
	t.equal(w.denied(p), "Busy", "Busy")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q5.key })
	t.equal(w.notice(p, "Denied").action, "baitBuy", "no purchase while charging")
	w.fire("Shop", p, "baitEquip", false)
	t.equal(w.notice(p, "Denied").action, "baitEquip", "no equipment change while charging")
	w.fire("Shop", p, "feastSet", false)
	t.equal(w.notice(p, "Denied").action, "feastSet", "no Feast switch while charging")
	w.fire("Cancel", p, 10)
	t.check(profile.bait.stock.bread_bite == 10 and profile.bait.equipped == "bread_bite", "a cancelled lift spends no portion")
	t.equal(baitQuote(t, w, p, "no_such_food"), nil, "unknown id: nil")
	-- the old ladder
	for _, action in ipairs({ "buyBait", "equipBait" }) do
		w.fire("Shop", p, action, 2)
		t.equal(w.denied(p), "Gone", action .. " is gone")
	end
	w.close()
end

cases["24 baited lifts: one committed manual slam = one portion, in the same step as the catch; five commits use five portions and clear the selection; Cancel and a 100x slam spend nothing; (phase 16) an AUTO lift spends one portion and rolls at base + bonus, never a Perfect; a repeated Release does not spend twice; the roll is the quoted pool"] = function(t)
	local w = open(t, { pier = true })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
	t.equal(profile.bait.equipped, nil, "Preview stock equips nothing")
	w.fire("Shop", p, "baitEquip", "bread_bite")
	t.equal(w.snap(p).baitShop.portions, 5, "five portions")
	-- Cancel
	w.fire("Begin", p, 2)
	w.fire("Cancel", p, 2)
	t.equal(profile.bait.stock.bread_bite, 5, "Cancel spends nothing")
	-- AUTO (phase 16, the owner's decision): it uses the food on the chain, one portion, base + bonus
	w.U = 0.5
	local autoQuote = baitQuote(t, w, p, "bread_bite")
	t.check(autoQuote.pools.auto.multiplier == 3 and autoQuote.luck.auto == 3 and autoQuote.pools.selectedAuto.multiplier == 3, "the quote says what an AUTO lift gets: 2 + 1")
	t.equal(w.snap(p).luck.auto, 3, "snapshot.luck.auto = base + bonus")
	w.fire("Begin", p, 3, { auto = true })
	w.wait(0.45)
	local autoResults = w.count("Result", p)
	w.fire("Release", p, 3, 500, false)
	w.fire("Release", p, 3, 500, false) -- the same message again
	local auto = w.last("Result", p)
	t.equal(w.count("Result", p), autoResults + 1, "one Result for the AUTO lift")
	t.check(auto.seq == 3 and auto.auto == true and auto.luck == 3 and auto.normalLuck == 3 and auto.luckBase == 2, "an AUTO lift rolls at base + bonus")
	t.check(auto.baitId == "bread_bite" and auto.feast == false and auto.portionsLeft == 4 and auto.bait.name == "Bread Bite", "the AUTO lift used the food")
	t.check(auto.perfect == false and auto.timingLuck == 1 and auto.boosted == false, "AUTO flags")
	t.equal(profile.bait.stock.bread_bite, 4, "AUTO spends exactly one portion")
	t.check(profile.pendingCatch.baitSerial == profile.bait.lastSlam.serial and profile.bait.lastSlam.auto == true and profile.pendingCatch.paid == true, "the catch and the debit are one record")
	t.equal(auto.speciesId, autoQuote.pools.auto.outcomes[auto.tier].id, "rolled in the quoted AUTO pool")
	t.equal(auto.percent, autoQuote.pools.auto.outcomes[auto.tier].percent, "the quoted chance")
	w.decide(p, "Release")
	-- AUTO released in the Perfect window: still no Perfect bonus (and one more portion)
	w.fire("Begin", p, 4, { auto = true })
	w.wait(1.1)
	w.fire("Release", p, 4, 1150, false)
	auto = w.last("Result", p)
	t.check(auto.seq == 4 and auto.perfect == false and auto.luck == 3 and auto.timingLuck == 1, "no Perfect bonus on an AUTO lift")
	t.check(auto.baitId == "bread_bite" and auto.portionsLeft == 3 and profile.bait.stock.bread_bite == 3, "the second AUTO lift: one more portion")
	w.decide(p, "Release")
	-- an AUTO charge that is cancelled spends nothing
	w.fire("Begin", p, 5, { auto = true })
	w.fire("Cancel", p, 5)
	t.equal(profile.bait.stock.bread_bite, 3, "a cancelled AUTO lift spends nothing")
	w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 }) -- five again for the rest of the case
	t.check(profile.bait.stock.bread_bite == 5 and profile.bait.equipped == "bread_bite", "five portions again, still on the chain")
	-- a 100x slam: exactly 100, everything preserved
	w.fire("Preview", p, "charges", 1)
	w.fire("Begin", p, 6, { boosted = true })
	w.wait(0.5)
	w.fire("Release", p, 6, 550, false)
	local slam = w.last("Result", p)
	t.check(slam.seq == 6 and slam.boosted == true and slam.luck == 100 and slam.multiplier == 100, "exactly 100")
	t.check(slam.baitId == nil and slam.feast == false and slam.portionsLeft == nil and slam.auto == false, "no food on a 100x slam")
	t.check(profile.bait.stock.bread_bite == 5 and profile.bait.equipped == "bread_bite", "the food is preserved")
	w.decide(p, "Release")

	-- five manual slams
	local seq = 6
	for n = 1, 5 do
		seq = seq + 1
		local perfect = n == 2
		local q = baitQuote(t, w, p, "bread_bite")
		w.U = 0.5
		w.fire("Begin", p, seq)
		w.wait(perfect and 1.1 or 0.5)
		local catches = profile.catches
		local results = w.count("Result", p)
		w.fire("Release", p, seq, perfect and 1150 or 550, false)
		w.fire("Release", p, seq, perfect and 1150 or 550, false) -- the same message again
		local r = w.last("Result", p)
		t.equal(w.count("Result", p), results + 1, "one Result for slam " .. n)
		t.check(r.seq == seq and r.baitId == "bread_bite" and r.bait.name == "Bread Bite" and r.bait.id == "bread_bite", "slam " .. n .. " used the food")
		t.check(r.luck == (perfect and 4.5 or 3) and r.normalLuck == 3 and r.luckBase == 2 and r.perfect == perfect, "slam " .. n .. " luck")
		t.check(r.feast == false and r.auto == false and r.boosted == false, "slam " .. n .. " flags")
		t.equal(r.portionsLeft, 5 - n, "portionsLeft after slam " .. n)
		t.equal(profile.bait.stock.bread_bite, 5 - n, "one portion for slam " .. n)
		t.equal(profile.catches, catches + 1, "one catch for slam " .. n)
		t.equal(profile.pendingCatch.baitSerial, profile.bait.lastSlam.serial, "the catch and the debit are one record")
		t.equal(profile.pendingCatch.paid, true, "marked paid-derived")
		local pool = perfect and q.pools.currentPerfect or q.pools.current
		t.equal(pool.multiplier, r.luck, "the quoted pool is the rolled pool")
		t.equal(r.tier, w.CatchMath.rollTier(0.5, r.luck), "tier")
		t.equal(r.speciesId, pool.outcomes[r.tier].id, "the creature of the quoted row")
		t.equal(r.percent, pool.outcomes[r.tier].percent, "the quoted chance")
		t.equal(w.last("Snapshot", p).pending.portionsLeft, 5 - n, "snapshot.pending carries it")
		w.decide(p, "Release")
	end
	local snap = w.snap(p)
	t.check(snap.baitShop.equipped == nil and snap.baitShop.portions == 0 and snap.baitShop.items[1].stock == 0, "the fifth portion cleared the selection")
	t.check(snap.bait.name == "Bare chain" and snap.luck.bonus == 0 and snap.luck.normal == 2, "bare again")
	t.equal(lastSetBait(w), 0, "PierBuilder.setBait(0)")
	-- a bare chain can always slam, for free
	w.U = 0.5
	local bare = w.lift(p, seq + 1, 0.5)
	t.check(bare.seq == seq + 1 and bare.baitId == nil and bare.luck == 2 and bare.portionsLeft == nil, "the sixth slam is bare")
	t.equal(profile.bait.stock.bread_bite, 0, "nothing below zero, nothing bought by itself")
	w.close()
end

cases["25 eligibility: a restricted player keeps the stock, can remove the food and slams as on a bare chain for free; buying, equipping and Feast answer Unavailable; a failing or empty policy closes too; a live refusal at commit spends nothing"] = function(t)
	local w = open(t)
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
	w.fire("Shop", p, "baitEquip", "bread_bite")
	w.fire("Preview", p, "coins", 1000)
	local seq = 1
	for _, mode in ipairs({ "block", "error", "empty" }) do
		w.policyMode = "allow"
		w.fire("Preview", p, "eligible", nil)
		local q = baitQuote(t, w, p, "bread_bite")
		t.check(q.eligible == true and type(q.key) == "string", "eligible: a token (" .. mode .. ")")
		w.policyMode = mode
		-- the token was honest when it was made; the purchase asks the policy again
		w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
		t.equal(w.denied(p), "Unavailable", "no purchase under " .. mode)
		local snap = w.snap(p)
		t.equal(snap.baitShop.eligible, false, "baitShop.eligible under " .. mode)
		t.check(snap.baitShop.equipped == "bread_bite" and snap.baitShop.portions == 5 and snap.baitShop.items[1].stock == 5, "the stock is kept under " .. mode)
		t.check(snap.luck.bonus == 0 and snap.luck.normal == 2 and snap.bait.luck == 2, "the food adds nothing under " .. mode)
		local closed = baitQuote(t, w, p, "bread_bite")
		t.check(closed.eligible == false and closed.key == nil and closed.stock == 5 and closed.pools.current.multiplier == 2, "the quote says so and carries no token under " .. mode)
		-- the free slam
		seq = seq + 1
		w.U = 0.5
		local r = w.lift(p, seq, 1.0)
		t.check(r.seq == seq and r.baitId == nil and r.luck == 3 and r.feast == false and r.portionsLeft == nil, "a plain bare-chain manual lift (Perfect x1.5) under " .. mode)
		t.equal(profile.bait.stock.bread_bite, 5, "nothing spent under " .. mode)
		w.decide(p, "Release")
		w.fire("Shop", p, "feastSet", true)
		t.equal(w.denied(p), "Unavailable", "no Feast under " .. mode)
		-- removing always works, putting it back does not
		w.fire("Shop", p, "baitEquip", false)
		t.equal(w.notice(p, "Equipped").id, false, "the food can be removed under " .. mode)
		w.fire("Shop", p, "baitEquip", "bread_bite")
		t.equal(w.denied(p), "Unavailable", "... but not used under " .. mode)
		t.equal(profile.bait.stock.bread_bite, 5, "the stock is still there under " .. mode)
		w.policyMode = "allow"
		w.fire("Preview", p, "eligible", nil)
		w.fire("Shop", p, "baitEquip", "bread_bite")
		t.equal(w.snap(p).luck.bonus, 1, "allowed again after " .. mode)
	end
	t.equal(profile.coins ~= nil and profile.bait.lastPurchase, nil, "nothing was ever bought")
	-- the cached answer says yes, the live check at commit says no: a plain lift, nothing spent
	w.policyMode = "block"
	seq = seq + 1
	local r = w.lift(p, seq, 0.5)
	t.check(r.seq == seq and r.baitId == nil and r.luck == 2 and r.portionsLeft == nil, "refused at commit: a plain bare-chain lift")
	t.equal(profile.bait.stock.bread_bite, 5, "nothing spent")
	t.equal(w.snap(p).baitShop.eligible, false, "and the server knows now")
	w.decide(p, "Release")
	-- the Studio preview override
	w.fire("Preview", p, "eligible", true)
	seq = seq + 1
	r = w.lift(p, seq, 0.5)
	t.check(r.baitId == "bread_bite" and r.luck == 3 and r.portionsLeft == 4, "eligible again: the food is used")
	w.close()
end

cases["26 Royal Feast: pass id 0 = not on sale (offer configured false, never prompted, cannot be switched on, Roblox is never asked); no client message and no saved switch grants it; Studio Preview feastOwned; with a pass id (tests only) ownership comes from Roblox alone; Feast doubles manual slams only"] = function(t)
	local w = open(t)
	local asked = 0
	local owns = w.market.UserOwnsGamePassAsync
	function w.market:UserOwnsGamePassAsync(userId, passId)
		if passId == 0 then
			asked = asked + 1
		end
		return owns(self, userId, passId)
	end
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	t.equal(require(w.folder.RoyalFeast).passId, 0, "the game's Royal Feast pass id is 0")
	w.fire("Shop", p, "offer", "feast")
	local key, offer = w.last("ShopOffer", p)
	t.check(key == "feast" and offer ~= nil and offer.kind == "pass" and offer.key == "feast", "the pass offer path answers")
	t.check(offer.configured == false and offer.owned == false and offer.targetRobux == 599 and offer.productId == 0 and offer.price == nil, "not on sale yet")
	t.equal(w.snap(p).lucky.products.feast, nil, "lucky.products is unchanged")
	w.fire("Shop", p, "prompt", "feast")
	t.equal(w.denied(p), "Unavailable", "never prompted with id 0")
	t.equal(#w.prompts, 0, "no prompt")
	w.fire("Shop", p, "feastSet", true)
	t.equal(w.denied(p), "Unavailable", "cannot be switched on")
	local q = baitQuote(t, w, p, "royal_feast")
	t.check(q.kind == "feast" and q.name == "Royal Feast" and q.configured == false and q.owned == false and q.robux == 599 and q.price == nil and q.key == nil, "the Feast quote")
	t.check(q.pools.current.multiplier == 2 and q.pools.selected.multiplier == 4 and q.pools.selectedPerfect.multiplier == 6, "what Feast would do on a bare chain")
	t.check(q.pools.withoutFeast.multiplier == 2 and q.pools.withoutFeastPerfect.multiplier == 3, "and without it")
	t.equal(fmt8(q.pools.selected.rarePlus), "30.76923077", "bare + Feast Rare+")
	-- nothing a client can send grants it
	w.fire("Preview", p, "pass", "feast", true)
	t.equal(w.denied(p), "BadArguments", "not one of the session passes")
	w.market.PromptGamePassPurchaseFinished:Fire(p, 0, true)
	w.fire("Shop", p, "feastSet", true)
	t.equal(w.denied(p), "Unavailable", "still not")
	t.equal(w.snap(p).baitShop.feast.owned, false, "not owned")
	-- a saved switch proves nothing
	profile.bait.feast = true
	local snap = w.snap(p)
	t.check(snap.baitShop.feast.on == true and snap.baitShop.feast.owned == false and snap.luck.feast == false and snap.luck.normal == 2, "the switch alone changes no luck")
	w.U = 0.5
	local r = w.lift(p, 2, 0.5)
	t.check(r.feast == false and r.luck == 2, "the slam has no Feast")
	w.decide(p, "Release")
	profile.bait.feast = false
	t.equal(asked, 0, "Roblox was never asked about pass id 0")

	-- Studio preview: ownership for the session
	w.fire("Preview", p, "feastOwned", true)
	snap = w.last("Snapshot", p)
	t.check(snap.baitShop.feast.owned == true and snap.baitShop.feast.on == false and snap.luck.feast == false, "owned (preview), switched off")
	w.fire("Shop", p, "feastSet", true)
	local on = w.notice(p, "Equipped")
	t.check(on.kind == "feast" and on.on == true, "Equipped feast on")
	snap = w.snap(p)
	t.check(snap.luck.feast == true and snap.luck.normal == 4 and snap.luck.perfect == 6 and snap.luck.auto == 2 and snap.luck.boosted == 100 and snap.pearl == 4, "Feast doubles the manual luck")
	r = w.lift(p, 3, 0.5)
	t.check(r.feast == true and r.luck == 4 and r.baitId == nil and r.portionsLeft == nil and r.normalLuck == 4, "Feast on a bare chain: 4x, no portion")
	w.decide(p, "Release")
	r = w.lift(p, 4, 1.0)
	t.check(r.feast == true and r.luck == 6 and r.perfect == true, "with a Perfect: 6x")
	w.decide(p, "Release")
	w.fire("Begin", p, 5, { auto = true })
	w.wait(0.45)
	w.fire("Release", p, 5, 500, false)
	r = w.last("Result", p)
	t.check(r.seq == 5 and r.auto == true and r.feast == false and r.luck == 2, "an AUTO lift ignores Feast")
	w.decide(p, "Release")
	w.fire("Preview", p, "stock", { id = "bread_bite", n = 5 })
	w.fire("Shop", p, "baitEquip", "bread_bite")
	r = w.lift(p, 6, 0.5)
	t.check(r.feast == true and r.baitId == "bread_bite" and r.luck == 6 and r.portionsLeft == 4, "stacked: (2 + 1) x 2, one portion")
	w.decide(p, "Release")
	w.fire("Shop", p, "feastSet", false)
	t.equal(w.notice(p, "Equipped").on, false, "Equipped feast off")
	r = w.lift(p, 7, 0.5)
	t.check(r.feast == false and r.luck == 3 and r.portionsLeft == 3, "switched off: the food alone")
	w.decide(p, "Release")
	w.fire("Preview", p, "feastOwned", false)
	w.fire("Shop", p, "feastSet", true)
	t.equal(w.denied(p), "NotOwned", "not owned: the switch stays off")
	w.close()

	-- a pass id (this test's own stand-in table; the game's stays 0): Roblox alone decides
	local w2 = open(t, { feast = { id = "royal_feast", key = "feast", name = "Royal Feast", passId = 777, targetRobux = 599, multiplier = 2 } })
	local p2 = ready(w2, 42)
	w2.fire("Shop", p2, "offer", "feast")
	local _, offer2 = w2.last("ShopOffer", p2)
	t.check(offer2.configured == true and offer2.productId == 777 and offer2.owned == false and offer2.price == 7, "on sale: the live price")
	t.equal(w2.snap(p2).baitShop.feast.configured, true, "baitShop.feast.configured")
	w2.fire("Shop", p2, "feastSet", true)
	t.equal(w2.denied(p2), "NotOwned", "not owned")
	w2.wait(2)
	w2.fire("Shop", p2, "prompt", "feast")
	t.check(#w2.prompts == 1 and w2.prompts[1].kind == "pass" and w2.prompts[1].id == 777, "the Roblox prompt")
	-- a "purchased" signal alone grants nothing: Roblox is asked
	w2.market.PromptGamePassPurchaseFinished:Fire(p2, 777, true)
	t.equal(w2.snap(p2).baitShop.feast.owned, false, "the event grants nothing")
	w2.fire("Shop", p2, "feastSet", true)
	t.equal(w2.denied(p2), "NotOwned", "still not owned")
	w2.owns[777] = true
	w2.market.PromptGamePassPurchaseFinished:Fire(p2, 777, true)
	t.equal(w2.snap(p2).baitShop.feast.owned, true, "owned once Roblox says so")
	w2.fire("Shop", p2, "feastSet", true)
	t.equal(w2.snap(p2).luck.normal, 4, "Feast on")
	w2.wait(2)
	w2.fire("Shop", p2, "prompt", "feast")
	t.equal(w2.denied(p2), "AlreadyOwned", "no second copy")
	w2.U = 0.5
	local r2 = w2.lift(p2, 2, 0.5)
	t.check(r2.feast == true and r2.luck == 4, "Feast applies")
	w2.decide(p2, "Release")
	-- ownership is asked again at every use
	w2.owns[777] = false
	r2 = w2.lift(p2, 3, 0.5)
	t.check(r2.feast == false and r2.luck == 2, "Roblox says no at commit: a plain lift")
	t.equal(w2.snap(p2).baitShop.feast.owned, false, "and the server knows now")
	w2.close()
end

cases["27 Bait Shop on a live server with a data store: no Preview; a pack and a baited catch are each ONE atomic save; a failing store spends nothing (SaveFailed); a write whose answer was lost is folded in once; leave and rejoin keep stock, selection and switch; two players, two wallets"] = function(t)
	local w = open(t, { isStudio = false, store = "memory" })
	local p = ready(w, 41)
	local other = ready(w, 42)
	t.equal(w.events.Preview, nil, "no Preview remote on a live server")
	local mine, theirs = w.LiftService.getProfile(p), w.LiftService.getProfile(other)
	t.check(w.Profile.setCoins(mine, w.time, "50") and w.Profile.setCoins(theirs, w.time, "39"), "two wallets")
	local q = baitQuote(t, w, p, "bread_bite")
	local q2 = baitQuote(t, w, other, "bread_bite")
	t.check(q.key ~= q2.key, "their own tokens")
	w.fire("Shop", other, "baitBuy", { id = "bread_bite", key = q.key })
	t.equal(w.denied(other), "Stale", "another player's token buys nothing")
	w.fire("Shop", other, "baitBuy", { id = "bread_bite", key = q2.key })
	t.equal(w.denied(other), "NotEnoughCoins", "$39 is one dollar short")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
	t.equal(w.notice(p, "Bought").stock, 5, "$50 buys the pack")
	local doc, docOther = w.backend.docs.u_41, w.backend.docs.u_42
	t.check(doc.data.coins == "10" and doc.data.bait.stock.bread_bite == 5 and doc.data.bait.equipped == "bread_bite", "debit and portions are stored together, at once")
	t.equal(doc.data.bait.lastPurchase.serial, 1, "with the purchase serial")
	t.equal(doc.version, 5, "document version 5")
	t.check(theirs.coins == "39" and theirs.bait.lastPurchase == nil and (docOther.data == nil or docOther.data.bait == nil or docOther.data.bait.lastPurchase == nil), "the other wallet is untouched")
	t.equal(w.count("Notice", other, "Bought"), 0, "the other player bought nothing")

	-- a baited catch: ONE atomic save carries the catch and the one-portion debit
	w.U = 0.5
	local r = w.lift(p, 2, 0.5)
	t.check(r.baitId == "bread_bite" and r.portionsLeft == 4 and r.luck == 3, "the baited slam")
	doc = w.backend.docs.u_41
	t.check(doc.data.bait.stock.bread_bite == 4 and doc.data.bait.lastSlam.serial == 1, "the debit is stored")
	t.check(doc.data.pendingCatch.speciesId == r.speciesId and doc.data.pendingCatch.baitSerial == 1, "with its catch, in the same document")
	t.equal(doc.data.catches, mine.catches, "and the journal")
	w.decide(p, "Release")
	-- a bare lift of the other player writes nothing
	local calls = w.backend.calls
	local plain = w.lift(other, 2, 0.5)
	t.check(plain.baitId == nil and plain.luck == 2, "the other player slams bare")
	t.equal(w.backend.calls, calls, "an ordinary lift is not an atomic write")
	w.decide(other, "Release")

	-- the store is down: nothing is rolled, nothing is spent
	w.backend.fail = "before"
	local q3 = baitQuote(t, w, p, "bread_bite")
	t.check(w.Profile.setCoins(mine, w.time, "50"), "exactly $50")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q3.key })
	task.wait(1.3)
	t.equal(w.denied(p), "SaveFailed", "the purchase is refused")
	t.check(mine.coins == "50" and mine.bait.stock.bread_bite == 4, "nothing debited, nothing added")
	local results = w.count("Result", p)
	w.fire("Begin", p, 3)
	w.wait(0.5)
	w.fire("Release", p, 3, 550, false)
	task.wait(1.3)
	t.equal(w.denied(p), "SaveFailed", "the baited slam is refused")
	t.equal(w.notice(p, "Denied").bait, true, "marked as the baited slam")
	t.equal(w.count("Result", p), results, "no Result")
	t.check(mine.bait.stock.bread_bite == 4 and mine.pendingCatch == nil, "no portion spent, no catch")
	t.equal(w.snap(p).state, "Idle", "back to Idle")

	-- the write lands but its answer is lost and the store cannot be read: nobody knows
	w.backend.fail = "after"
	w.backend.failRead = true
	local catches = mine.catches
	w.U = 0.5
	w.fire("Begin", p, 4)
	w.wait(0.5)
	w.fire("Release", p, 4, 550, false)
	task.wait(1.3)
	t.equal(w.denied(p), "SaveFailed", "unknown: refused, nothing more is rolled")
	t.equal(w.backend.docs.u_41.data.bait.stock.bread_bite, 3, "the store has the debit")
	t.check(mine.bait.stock.bread_bite == 4 and mine.catches == catches, "the live profile does not know yet")
	w.backend.fail = nil
	w.backend.failRead = false
	-- the next write of that player folds it in: once
	w.fire("Shop", p, "baitEquip", false) -- (in memory: no write)
	t.equal(mine.bait.stock.bread_bite, 4, "not yet")
	w.fire("Shop", p, "baitEquip", "bread_bite")
	local q4 = baitQuote(t, w, p, "bread_bite")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q4.key })
	t.equal(w.notice(p, "Bought").stock, 8, "4 - 1 (the slam whose answer was lost) + 5")
	t.equal(mine.catches, catches + 1, "its catch is counted, once")
	t.equal(mine.pendingCatch, nil, "and was put in the tank or released: nobody is waiting for it")
	t.equal(mine.bait.lastSlam.serial, w.backend.docs.u_41.data.bait.lastSlam.serial, "the serial is known now")
	local stock = mine.bait.stock.bread_bite
	local r4 = w.lift(p, 5, 0.5)
	t.check(r4.baitId == "bread_bite" and r4.portionsLeft == stock - 1, "the next slam spends one portion, not two")
	w.decide(p, "Release")

	-- leave and rejoin: stock, selection and the switch come back
	mine.bait.feast = true -- (a preference only)
	w.leave(p)
	local back = w.join(41)
	local snap = w.last("Snapshot", back)
	t.check(snap.baitShop.equipped == "bread_bite" and snap.baitShop.portions == stock - 1, "stock and selection restored")
	t.check(snap.baitShop.feast.on == true and snap.baitShop.feast.owned == false and snap.luck.feast == false, "the switch is restored and still proves nothing")
	t.equal(snap.baitShop.bestLanded, 10, "the best landing is restored")
	t.equal(w.snap(other).baitShop.portions, 0, "the other player has none")
	w.close()
end

cases["28 the 12 foods through the remotes: every food is Locked one metre short, refused one dollar short and bought with its exact price leaving 0; exactly $32Ud buys five Cosmic Starfruit portions; Aurora + Cosmic Starfruit + Perfect + Feast rolls at 81x; a 100x slam is 100 and keeps it all"] = function(t)
	local w = open(t, { pier = true })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	local BigCash = w.Cash.BigCash
	-- (phase 12) the Ocean-Economy kit's pack prices: $40 .. $32Ud
	local prices = { "40", "1600", "200000", "48000000", "38400000000", "19200000000000", "14400000000000000", "168000000000000000000",
		"672000000000000000000000", "14000000000000000000000000000", "192000000000000000000000000000000", "32000000000000000000000000000000000000" }
	local depths = { 0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000 }
	for i, item in ipairs(w.BaitCatalog) do
		t.equal(item.price, prices[i], "exact price of " .. item.id)
		t.equal(item.depth, depths[i], "depth of " .. item.id)
		if item.depth > 0 then
			w.fire("Preview", p, "landed", item.depth - 1)
			w.fire("Preview", p, "coins", item.price)
			local locked = baitQuote(t, w, p, item.id)
			t.check(locked.unlocked == false and locked.key == nil and locked.needDepth == item.depth, item.id .. " is locked one metre short")
			w.fire("Shop", p, "baitBuy", { id = item.id, key = "none" })
			t.equal(w.denied(p), "Locked", item.id .. ": Locked")
			t.equal(w.snap(p).baitShop.items[i].unlocked, false, item.id .. ": snapshot locked")
		end
		w.fire("Preview", p, "landed", item.depth)
		w.fire("Preview", p, "coins", BigCash.sub(item.price, "1"))
		local q = baitQuote(t, w, p, item.id)
		t.check(q.unlocked == true and q.price == item.price and type(q.key) == "string", item.id .. " is unlocked at its depth")
		w.fire("Shop", p, "baitBuy", { id = item.id, key = q.key })
		t.equal(w.denied(p), "NotEnoughCoins", item.id .. " one dollar short")
		t.equal(w.notice(p, "Denied").missing, "1", item.id .. ": one dollar missing")
		w.fire("Preview", p, "coins", item.price)
		w.fire("Shop", p, "baitBuy", { id = item.id, key = q.key })
		local bought = w.notice(p, "Bought")
		t.check(bought.id == item.id and bought.price == item.price and bought.uses == 5 and bought.stock == 5, item.id .. " bought")
		local snap = w.snap(p)
		t.equal(snap.coins, "0", item.id .. ": the exact price leaves 0")
		t.check(snap.baitShop.items[i].stock == 5 and snap.baitShop.items[i].unlocked == true, item.id .. ": five portions")
	end
	t.equal(w.snap(p).baitShop.equipped, "bread_bite", "the first pack went on the empty chain, the others to the bag")
	-- the kit: exactly $32Ud buys five Cosmic Starfruit portions and leaves zero
	w.fire("Preview", p, "stock", { id = "cosmic_starfruit", n = 0 })
	w.fire("Preview", p, "coins", "32000000000000000000000000000000000000")
	local star = baitQuote(t, w, p, "cosmic_starfruit")
	w.fire("Shop", p, "baitBuy", { id = "cosmic_starfruit", key = star.key })
	t.check(w.snap(p).coins == "0" and profile.bait.stock.cosmic_starfruit == 5, "exactly $32Ud: five portions, zero left")
	w.fire("Shop", p, "baitEquip", "cosmic_starfruit")
	t.equal(lastSetBait(w), 12, "PierBuilder.setBait(12)")
	local snap = w.snap(p)
	t.check(snap.luck.base == 2 and snap.luck.bonus == 22 and snap.luck.normal == 24, "Cosmic Starfruit: 24x")
	local q = baitQuote(t, w, p, "cosmic_starfruit")
	t.equal(fmt8(q.pools.current.rarePlus), "72.72727273", "Cosmic Starfruit Rare+")
	-- Aurora Pearl + Feast
	w.fire("Preview", p, "aurora", true)
	w.fire("Preview", p, "feastOwned", true)
	w.fire("Shop", p, "feastSet", true)
	snap = w.snap(p)
	t.check(snap.aurora.owned == true and snap.luck.base == 5 and snap.luck.normal == 54 and snap.luck.perfect == 81 and snap.luck.auto == 27, "the top loadout (phase 16: auto = 5 + 22)")
	q = baitQuote(t, w, p, "cosmic_starfruit")
	t.equal(q.pools.currentPerfect.multiplier, 81, "81x")
	t.equal(fmt8(q.pools.currentPerfect.rarePlus), "90.00000000", "90 % Rare+")
	t.equal(fmt8(q.pools.currentPerfect.outcomes[6].percent), "0.00900000", "0.009 % Secret")
	local feastQuote = baitQuote(t, w, p, "royal_feast")
	t.check(feastQuote.pools.withoutFeastPerfect.multiplier == 40.5 and feastQuote.pools.selectedPerfect.multiplier == 81, "Feast: 40.5x -> 81x")
	t.equal(fmt8(feastQuote.pools.withoutFeastPerfect.rarePlus), "81.81818182", "without Feast")
	w.U = 0.9999999
	local r = w.lift(p, 2, 1.0)
	t.check(r.luck == 81 and r.perfect == true and r.feast == true and r.baitId == "cosmic_starfruit" and r.luckBase == 5 and r.portionsLeft == 4, "the 81x slam")
	t.check(r.tier == 6 and fmt8(r.percent) == "0.00900000", "its Secret chance is the quoted one")
	w.decide(p, "Release")
	-- a paid 100x slam: exactly 100, bypasses and preserves everything
	w.fire("Preview", p, "charges", 1)
	w.fire("Begin", p, 3, { boosted = true })
	w.wait(1.0)
	w.fire("Release", p, 3, 1050, false)
	local slam = w.last("Result", p)
	t.check(slam.seq == 3 and slam.luck == 100 and slam.perfect == false and slam.feast == false and slam.baitId == nil, "exactly 100")
	t.equal(fmt8(slam.percent), "0.00917431", "0.00917431 % Secret")
	t.equal(fmt8(w.LuckyOdds.RarePlus(w.LuckyOdds.Slam(1, 54, false, true))), "91.74311927", "91.74311927 % Rare+")
	t.check(profile.bait.stock.cosmic_starfruit == 4 and profile.bait.equipped == "cosmic_starfruit" and profile.bait.feast == true, "everything preserved")
	w.close()
end

cases["29 Bait Shop on a live server without a data store: the session profile buys and uses cash food in memory (one step each); Royal Feast stays off"] = function(t)
	local w = open(t, { isStudio = false })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	local snap = w.snap(p)
	t.equal(snap.saved, false, "not saved")
	t.equal(snap.lucky.eligible, false, "no Robux grants into an unsaved profile")
	t.equal(snap.baitShop.eligible, true, "the policy alone decides about cash food")
	t.check(w.Profile.setCoins(profile, w.time, "40"), "$40")
	local q = baitQuote(t, w, p, "bread_bite")
	w.fire("Shop", p, "baitBuy", { id = "bread_bite", key = q.key })
	t.equal(w.notice(p, "Bought").stock, 5, "bought in memory")
	t.equal(profile.coins, "0", "the exact price leaves 0")
	w.U = 0.5
	local r = w.lift(p, 2, 0.5)
	t.check(r.baitId == "bread_bite" and r.luck == 3 and r.portionsLeft == 4, "used in memory")
	w.decide(p, "Release")
	w.fire("Shop", p, "feastSet", true)
	t.equal(w.denied(p), "Unavailable", "no Feast")
	w.close()
end


-- phase 10 (SERVER10): carrying the catch, selling from the tank, Replace.
-- The decision / carry deadlines are REAL timers (task.delay): these cases shorten the two timeouts
-- in their own sandboxed Config and wait real time for them (the stand-in clock w.time only moves
-- when a case moves it).
local function pierCall(w, from, method, first)
	for i = #w.pierCalls, from + 1, -1 do
		local call = w.pierCalls[i]
		if call.method == method and call.args[1] == first then
			return call
		end
	end
	return nil
end

cases["30 Carry: the catch stays pending and its deadline moves to carryTimeout from that moment; the old decision timer does nothing; the carry deadline docks it into a free slot; TooEarly, a wrong catchId and a second Carry change nothing"] = function(t)
	local w = open(t)
	local timing = w.Config.tuning.timing
	t.equal(timing.carryTimeout, 180, "Config.tuning.timing.carryTimeout")
	t.equal(timing.decisionTimeout, 45, "decisionTimeout is still 45 s")
	local p = ready(w)
	timing.decisionTimeout = 0.5 -- real seconds from here on
	timing.carryTimeout = 1.8
	w.U = 0.5
	local result = w.lift(p, 2, 0.5)
	local session = w.LiftService.getSession(p)
	local snap = w.last("Snapshot", p)
	t.equal(snap.state, "Pending", "Pending")
	t.equal(snap.pending.carrying, nil, "not carried yet")
	t.equal(snap.pending.carryLeft, nil, "no carryLeft yet")
	-- before the reveal has played: refused like every other choice
	w.fire("Decision", p, result.catchId, "Carry")
	t.equal(w.denied(p), "TooEarly", "TooEarly")
	t.equal(result.carrying, nil, "not carried")
	w.wait(30)
	-- a wrong / old catchId: a re-sync, nothing else
	w.clear()
	w.fire("Decision", p, result.catchId + 7, "Carry")
	w.fire("Decision", p, result.catchId - 1, "Carry")
	t.equal(w.count("Notice", p), 0, "a wrong catchId gets no notice")
	t.equal(w.count("Snapshot", p), 2, "just a Snapshot each")
	t.equal(w.last("Snapshot", p).pending.carrying, nil, "still not carried")
	local timerBefore = session.decisionTimer
	-- Carry
	w.clear()
	w.fire("Decision", p, result.catchId, "Carry")
	local carrying = w.notice(p, "Carrying")
	t.check(carrying ~= nil, "Notice Carrying")
	t.equal(carrying.catchId, result.catchId, "Carrying.catchId")
	t.equal(carrying.seconds, 1.8, "Carrying.seconds = carryTimeout")
	t.equal(w.count("Notice", p), 1, "one notice")
	snap = w.last("Snapshot", p)
	t.equal(snap.state, "Pending", "the catch stays pending")
	t.equal(snap.pending.catchId, result.catchId, "snapshot.pending is the catch")
	t.equal(snap.pending.carrying, true, "snapshot.pending.carrying")
	t.near(snap.pending.carryLeft, 1.8, "snapshot.pending.carryLeft", 1e-6)
	t.near(snap.pending.carryUntil, snap.serverTime + 1.8, "snapshot.pending.carryUntil is on the server clock", 1e-6)
	for _, field in ipairs(LIVE_RESULT) do
		t.check(snap.pending[field] ~= nil, "pending keeps " .. field)
	end
	for _, field in ipairs(CASH_RESULT) do
		t.check(snap.pending[field] ~= nil, "pending keeps " .. field)
	end
	t.equal(session.decisionTimer, timerBefore + 1, "a new deadline timer was armed")
	t.check(w.LiftService.getProfile(p).pendingCatch ~= nil, "the catch is still saved as pending")
	local carryUntil = snap.pending.carryUntil
	-- no lift, no training while it is carried
	w.fire("Begin", p, 3)
	t.equal(w.denied(p), "PendingCatch", "no lift while carrying")
	t.equal(w.last("Snapshot", p).state, "Pending", "still Pending")
	-- carryLeft counts down on the server clock
	w.wait(0.5)
	snap = w.snap(p)
	t.near(snap.pending.carryLeft, carryUntil - snap.serverTime, "carryLeft = carryUntil - serverTime", 1e-6)
	t.check(snap.pending.carryLeft < 1.3, "it went down")
	t.equal(w.last("Result", p).carrying, true, "Sync resends the Result with the carry state")
	-- a second Carry: nothing moves
	w.clear()
	w.fire("Decision", p, result.catchId, "Carry")
	t.equal(w.count("Notice", p), 0, "no second notice")
	t.equal(w.count("Snapshot", p), 1, "a Snapshot")
	t.equal(w.last("Snapshot", p).pending.carryUntil, carryUntil, "the deadline did not move")
	t.equal(session.decisionTimer, timerBefore + 1, "no further timer")
	-- the OLD 0.5 s timer fires and finds another timer number
	task.wait(0.9)
	t.equal(session.pending, result, "the old decision timer did not resolve the carried catch")
	t.equal(w.count("Notice", p, "Docked"), 0, "nothing was docked")
	t.equal(w.count("Notice", p, "Released"), 0, "nothing was released")
	t.equal(w.snap(p).state, "Pending", "still Pending")
	-- the carry deadline (1.8 s after Carry) resolves it: a free slot -> docked
	task.wait(1.3)
	local docked = w.notice(p, "Docked")
	t.check(docked ~= nil, "the carry deadline docked it")
	t.equal(docked.auto, true, "auto")
	t.equal(docked.catchId, result.catchId, "catchId")
	t.equal(docked.slot, 2, "the first free slot")
	snap = w.snap(p)
	t.equal(snap.state, "Idle", "Idle")
	t.equal(snap.pending, nil, "nothing pending")
	t.equal(snap.slots[2].uid, result.uid, "it sits in slot 2")
	t.equal(w.LiftService.getProfile(p).pendingCatch, nil, "nothing saved as pending")
	-- a late Carry for the resolved catch: a re-sync only
	w.clear()
	w.fire("Decision", p, result.catchId, "Carry")
	t.equal(w.count("Notice", p), 0, "an old catchId gets no notice")
	t.equal(w.last("Snapshot", p).state, "Idle", "Idle")
	-- and the next lift works, with an ordinary 0.5 s deadline again
	local nextResult = w.lift(p, 4, 0.5)
	t.check(nextResult ~= nil and nextResult.catchId ~= result.catchId, "a new lift")
	t.equal(nextResult.carrying, nil, "a new catch is not carried")
	task.wait(0.9)
	t.equal(w.notice(p, "Docked").catchId, nextResult.catchId, "left alone it is auto-docked after decisionTimeout")
	w.close()
end

cases["31 Carry: with a full tank the carry deadline releases the catch for its payout; a carried catch can be docked, released or swapped as usual and its timers are then dead; the first catch can be carried and is still docked; leaving with a carried catch settles it"] = function(t)
	local w = open(t)
	local BigCash = w.Cash.BigCash
	local timing = w.Config.tuning.timing
	local p = w.join(41)
	-- the scripted first catch: Carry is accepted, any decision then docks it
	local first = w.lift(p, 1, 0.5)
	w.wait(30)
	w.fire("Decision", p, first.catchId, "Carry")
	t.equal(w.notice(p, "Carrying").catchId, first.catchId, "the first catch can be carried")
	t.equal(w.last("Snapshot", p).pending.carrying, true, "carrying")
	w.fire("Decision", p, first.catchId, "Release")
	t.equal(w.notice(p, "Docked").slot, 1, "the first catch is docked whatever was asked")
	t.equal(w.count("Notice", p, "Released"), 0, "never released")
	local profile = w.LiftService.getProfile(p)
	local session = w.LiftService.getSession(p)
	-- carried, then released by the player
	w.U = 0.5
	local a = w.lift(p, 2, 0.5)
	w.wait(30)
	w.fire("Decision", p, a.catchId, "Carry")
	w.fire("Decision", p, a.catchId, "Release")
	t.equal(w.notice(p, "Released").coins, a.payout, "a carried catch can be released for its payout")
	t.equal(w.last("Snapshot", p).state, "Idle", "Idle")
	-- carried, then docked by the player
	local b = w.lift(p, 3, 0.5)
	w.wait(30)
	w.fire("Decision", p, b.catchId, "Carry")
	w.fire("Decision", p, b.catchId, "Dock", 2)
	t.equal(w.notice(p, "Docked").catchId, b.catchId, "a carried catch can be docked")
	-- carried, then swapped by the player (the old choice still pays nothing)
	local c = w.lift(p, 4, 0.5)
	w.wait(30)
	w.fire("Decision", p, c.catchId, "Carry")
	local before = w.Profile.walletAt(profile, w.time + 0.05)
	w.fire("Decision", p, c.catchId, "Swap", 2)
	t.equal(w.notice(p, "Swapped").catchId, c.catchId, "a carried catch can be swapped in")
	t.equal(w.notice(p, "Swapped").sold, nil, "Swap sells nothing")
	t.equal(profile.coins, before, "and pays nothing")
	-- a full tank: the carry deadline releases the catch
	w.fire("Preview", p, "fill")
	local snap = w.snap(p)
	for i = 1, snap.capacity do
		t.check(snap.slots[i] ~= false, "slot " .. i .. " is occupied")
	end
	timing.decisionTimeout = 0.4
	timing.carryTimeout = 1.2
	local d = w.lift(p, 5, 0.5)
	w.wait(30)
	w.fire("Decision", p, d.catchId, "Carry")
	t.equal(w.notice(p, "Carrying").seconds, 1.2, "Carrying")
	local coins, milli = w.Profile.walletAt(profile, w.time)
	local released = w.count("Notice", p, "Released")
	task.wait(0.8)
	t.equal(session.pending, d, "the old timer left the carried catch alone")
	t.equal(w.count("Notice", p, "Released"), released, "nothing released yet")
	task.wait(0.8)
	t.equal(w.count("Notice", p, "Released"), released + 1, "the carry deadline released it")
	local notice = w.notice(p, "Released")
	t.equal(notice.auto, true, "auto")
	t.equal(notice.catchId, d.catchId, "catchId")
	t.equal(notice.coins, d.payout, "for its payout")
	t.equal(profile.coins, BigCash.add(coins, d.payout), "paid exactly once")
	t.equal(profile.milli, milli, "to the thousandth")
	snap = w.snap(p)
	t.equal(snap.state, "Idle", "Idle")
	t.equal(snap.pending, nil, "nothing pending")
	-- a decided catch: its (longer) carry timer is dead and never touches the next catch
	timing.decisionTimeout = 45
	timing.carryTimeout = 0.5
	local e = w.lift(p, 6, 0.5)
	w.wait(30)
	w.fire("Decision", p, e.catchId, "Carry")
	w.fire("Decision", p, e.catchId, "Release")
	local f = w.lift(p, 7, 0.5)
	task.wait(0.9)
	t.equal(session.pending, f, "the dead carry timer of the last catch did not resolve this one")
	w.wait(30)
	w.fire("Decision", p, f.catchId, "Release")
	t.equal(w.notice(p, "Released").catchId, f.catchId, "released by the player")
	-- leaving with a carried catch: settled like any pending catch (a free slot, else released)
	timing.carryTimeout = 0.6
	local q = ready(w, 42)
	local other = w.LiftService.getProfile(q)
	local g = w.lift(q, 2, 0.5)
	w.wait(30)
	w.fire("Decision", q, g.catchId, "Carry")
	t.check(other.pendingCatch ~= nil, "saved as pending while carried")
	t.equal(other.pendingCatch.carrying, nil, "the carry state is not saved")
	w.leave(q)
	t.equal(other.pendingCatch, nil, "settled on leaving")
	t.equal(other.slots[2] and other.slots[2].uid, g.uid, "docked into the free slot")
	local snapshot = t.H.JSON.encode(other.slots)
	task.wait(0.9) -- its carry timer finds no session
	t.equal(t.H.JSON.encode(other.slots), snapshot, "the timer of a player who left does nothing")
	-- rejoining: nothing is pending, nothing is carried
	local again = w.join(42)
	snap = w.snap(again)
	t.equal(snap.state, "Idle", "a rejoin starts Idle")
	t.equal(snap.pending, nil, "with nothing pending")
	w.close()
end

cases["32 Tank sell: pays exactly what Release pays for that creature and frees the slot; Notice Sold then one Snapshot; the pier slot is redrawn; a wrong uid, an empty slot, a pinned slot, bad arguments and a lift in flight are refused; a repeated message never pays twice"] = function(t)
	local w = open(t, { pier = true })
	local BigCash = w.Cash.BigCash
	t.check(w.events.Tank ~= nil, "the Tank remote exists")
	local p = ready(w)
	w.U = 0.5
	w.variants = { 0.99, 0.97 } -- Giant / Gilded
	local big = w.lift(p, 2, 0.5)
	w.variants = nil
	t.equal(big.rate, "5", "a Giant Gilded Koi earns $5/s")
	t.equal(big.payout, "100", "and releases for $100")
	w.decide(p, "Dock", 2)
	local profile = w.LiftService.getProfile(p)
	local snap = w.snap(p)
	-- the snapshot rows
	t.equal(snap.tank, nil, "the rows are snapshot.slots")
	t.equal(snap.slots[3], false, "an empty slot is false")
	for i = 1, 2 do
		for _, field in ipairs({ "uid", "speciesId", "name", "rate", "tier", "pinned", "size", "mutation", "sell" }) do
			t.check(snap.slots[i][field] ~= nil, "slots[" .. i .. "]." .. field)
		end
	end
	t.equal(snap.slots[1].sell, "20", "the Koi sells for $20")
	t.equal(snap.slots[2].sell, "100", "the Giant Gilded one for $100")
	t.equal(snap.slots[2].uid, big.uid, "uid")
	-- refusals: nothing is paid, nothing moves
	local function refusedWith(reason, ...)
		w.clear()
		local coins = w.Profile.walletAt(profile, w.time + 0.05)
		w.fire("Tank", p, ...)
		t.equal(w.denied(p), reason, "Denied " .. reason)
		t.equal(w.count("Notice", p), 1, reason .. ": one notice")
		t.equal(w.count("Notice", p, "Sold"), 0, reason .. ": nothing sold")
		t.equal(w.count("Snapshot", p), 1, reason .. ": and a Snapshot")
		t.equal((w.Profile.walletAt(profile, w.time)), coins, reason .. ": nothing paid")
		t.equal(profile.slots[1] and profile.slots[1].uid, snap.slots[1].uid, reason .. ": slot 1 as it was")
		t.equal(profile.slots[2] and profile.slots[2].uid, big.uid, reason .. ": slot 2 as it was")
		return w.notice(p, "Denied")
	end
	local denied = refusedWith("SlotChanged", "sell", { slot = 2, uid = big.uid + 50 })
	t.equal(denied.action, "sell", "Denied.action")
	t.equal(denied.slot, 2, "Denied.slot")
	t.equal(denied.uid, big.uid + 50, "Denied.uid")
	refusedWith("SlotChanged", "sell", { slot = 1, uid = big.uid })
	refusedWith("SlotEmpty", "sell", { slot = 3, uid = big.uid })
	refusedWith("BadSlot", "sell", { slot = 20, uid = big.uid })
	refusedWith("BadArguments", "sell", { slot = 99, uid = big.uid })
	refusedWith("BadArguments", "sell", { slot = 2 })
	refusedWith("BadArguments", "sell", { slot = 2.5, uid = big.uid })
	refusedWith("BadArguments", "sell", { slot = 2, uid = tostring(big.uid) })
	refusedWith("BadArguments", "sell", { uid = big.uid })
	refusedWith("BadArguments", "sell", 2)
	refusedWith("BadArguments", "sell")
	refusedWith("BadArguments", "burn", { slot = 2, uid = big.uid })
	w.fire("Pin", p, 2, true)
	denied = refusedWith("SlotPinned", "sell", { slot = 2, uid = big.uid })
	t.equal(denied.slot, 2, "Denied.slot")
	w.fire("Pin", p, 2, false)
	-- a lift in flight: never
	w.fire("Begin", p, 3)
	t.equal(w.last("Snapshot", p).state, "Charging", "Charging")
	refusedWith("Busy", "sell", { slot = 2, uid = big.uid })
	w.fire("Cancel", p, 3)
	t.equal(w.last("Snapshot", p).state, "Idle", "Idle again")
	-- the sale, against what Profile.release pays on a copy of the profile at the same moment
	local twin = w.Store.copy(profile)
	local okRelease, _, payout = w.Profile.release(twin, w.time + 0.05, big.speciesId, { size = big.size, mutation = big.mutation })
	t.check(okRelease, "Profile.release on the copy")
	t.equal(payout, "100", "Release pays $100 for it")
	local mark = #w.pierCalls
	w.clear()
	w.fire("Tank", p, "sell", { slot = 2, uid = big.uid })
	local sold, _, soldAt = w.last("Notice", p, "Sold")
	t.check(sold ~= nil, "Notice Sold")
	sold = w.notice(p, "Sold")
	t.equal(sold.slot, 2, "Sold.slot")
	t.equal(sold.speciesId, big.speciesId, "Sold.speciesId")
	t.equal(sold.name, big.name, "Sold.name")
	t.equal(sold.size, "Giant", "Sold.size")
	t.equal(sold.mutation, "Gilded", "Sold.mutation")
	t.equal(sold.coins, "100", "Sold.coins, a digit string")
	t.equal(sold.uid, big.uid, "Sold.uid")
	t.equal(sold.tier, big.tier, "Sold.tier")
	t.equal(sold.rate, "5", "Sold.rate")
	t.equal(w.count("Notice", p), 1, "one notice")
	t.equal(w.count("Snapshot", p), 1, "one Snapshot")
	local _, _, snapAt = w.last("Snapshot", p)
	t.check(soldAt < snapAt, "the notice first, then the Snapshot")
	t.equal(profile.coins, twin.coins, "the wallet is exactly what Release would have made it")
	t.equal(profile.milli, twin.milli, "to the thousandth")
	t.equal(profile.slots[2], false, "the slot is free")
	snap = w.last("Snapshot", p)
	t.equal(snap.slots[2], false, "snapshot: the slot is free")
	t.equal(snap.rate, "1", "only the Koi earns")
	t.equal(snap.state, "Idle", "Idle")
	local exhibit = pierCall(w, mark, "setExhibit", 2)
	t.check(exhibit ~= nil and exhibit.args[2] == nil, "the pier's exhibit 2 was cleared")
	local disc = pierCall(w, mark, "setDisc", 2)
	t.check(disc ~= nil and disc.args[2] == false, "and its disc switched off")
	-- the same message again: nothing at all is paid
	local coins = profile.coins
	w.clear()
	w.fire("Tank", p, "sell", { slot = 2, uid = big.uid })
	w.fire("Tank", p, "sell", { slot = 2, uid = big.uid })
	t.equal(w.count("Notice", p), 0, "a repeat gets no notice")
	t.equal(w.count("Snapshot", p), 2, "only a Snapshot")
	t.equal(profile.coins, coins, "and no cash")
	-- ... not even when another creature has moved into the slot meanwhile
	local newcomer = w.lift(p, 4, 0.5)
	w.decide(p, "Dock", 2)
	coins = (w.Profile.walletAt(profile, w.time + 0.05))
	w.clear()
	w.fire("Tank", p, "sell", { slot = 2, uid = big.uid })
	t.equal(w.count("Notice", p, "Sold"), 0, "the late repeat sells nothing")
	t.equal(profile.slots[2].uid, newcomer.uid, "the newcomer stays")
	t.equal((w.Profile.walletAt(profile, w.time)), coins, "no cash")
	-- selling everything leaves an empty tank that still works
	w.fire("Tank", p, "sell", { slot = 2, uid = newcomer.uid })
	w.fire("Tank", p, "sell", { slot = 1, uid = snap.slots[1].uid })
	snap = w.snap(p)
	t.equal(snap.slots[1], false, "slot 1 sold")
	t.equal(snap.slots[2], false, "slot 2 sold")
	t.equal(snap.rate, "0", "an empty tank earns nothing")
	t.equal(snap.firstDockDone, true, "the tutorial stays done")
	local after = w.lift(p, 5, 0.5)
	w.decide(p, "Dock", 1)
	t.equal(w.snap(p).slots[1].uid, after.uid, "and can be filled again")
	-- another player's tank is their own
	local q = ready(w, 42)
	local qSnap = w.snap(q)
	w.clear()
	w.fire("Tank", p, "sell", { slot = 1, uid = qSnap.slots[1].uid + 1000 })
	t.equal(w.count("Notice", q), 0, "nobody else hears about it")
	t.equal(w.LiftService.getProfile(q).slots[1].uid, qSnap.slots[1].uid, "nobody else's creature is touched")
	w.close()
end

cases["33 Tank sell while a catch is pending (and carried): the sale goes through, the catch stays pending as it was and then docks into the freed slot"] = function(t)
	local w = open(t)
	local p = ready(w)
	local profile = w.LiftService.getProfile(p)
	w.fire("Preview", p, "fill")
	local snap = w.snap(p)
	t.equal(snap.capacity, #snap.slots, "capacity")
	for i = 1, snap.capacity do
		t.check(snap.slots[i] ~= false, "Preview fill: slot " .. i .. " is occupied")
		t.equal(snap.slots[i].sell, "20", "a Koi each")
	end
	t.equal(snap.rate, tostring(snap.capacity), "$1/s each")
	w.fire("Preview", p, "fill")
	t.equal(w.snap(p).slots[3].uid, snap.slots[3].uid, "a second fill changes nothing in a full tank")
	w.U = 0.5
	local result = w.lift(p, 2, 0.5)
	w.wait(30)
	w.fire("Decision", p, result.catchId, "Dock", 3)
	t.equal(w.denied(p), "SlotOccupied", "the tank is full")
	-- pending, not carried: sell slot 3
	w.clear()
	w.fire("Tank", p, "sell", { slot = 3, uid = snap.slots[3].uid })
	t.equal(w.notice(p, "Sold").coins, "20", "sold while the catch is pending")
	local now = w.last("Snapshot", p)
	t.equal(now.state, "Pending", "still Pending")
	t.equal(now.pending.catchId, result.catchId, "the same catch")
	t.equal(now.pending.carrying, nil, "not carried")
	t.equal(now.slots[3], false, "slot 3 is free")
	t.check(profile.pendingCatch ~= nil and profile.pendingCatch.uid == result.uid, "the saved pending catch is untouched")
	-- carried: sell slot 5 too
	w.fire("Decision", p, result.catchId, "Carry")
	w.fire("Tank", p, "sell", { slot = 5, uid = snap.slots[5].uid })
	t.equal(w.notice(p, "Sold").slot, 5, "sold while the catch is carried")
	now = w.last("Snapshot", p)
	t.equal(now.state, "Pending", "still Pending")
	t.equal(now.pending.carrying, true, "still carried")
	t.equal(now.slots[5], false, "slot 5 is free")
	-- no lift meanwhile
	w.fire("Begin", p, 3)
	t.equal(w.denied(p), "PendingCatch", "no lift while a catch is pending")
	-- dock into the freed slot
	w.fire("Decision", p, result.catchId, "Dock", 3)
	local docked = w.notice(p, "Docked")
	t.equal(docked.catchId, result.catchId, "docked")
	t.equal(docked.slot, 3, "into the freed slot")
	now = w.snap(p)
	t.equal(now.state, "Idle", "Idle")
	t.equal(now.pending, nil, "nothing pending")
	t.equal(now.slots[3].uid, result.uid, "the catch sits in slot 3")
	t.equal(now.slots[5], false, "slot 5 stays free")
	t.equal(now.rate, tostring(snap.capacity - 1), "seven Koi earn")
	-- Studio preview "carryTimeout": this server's carry deadline, for testing
	w.fire("Preview", p, "carryTimeout", 7)
	local short = w.lift(p, 4, 0.5)
	w.wait(30)
	w.fire("Decision", p, short.catchId, "Carry")
	t.equal(w.notice(p, "Carrying").seconds, 7, "Preview carryTimeout 7: Carrying.seconds")
	t.near(w.last("Snapshot", p).pending.carryLeft, 7, "and carryLeft", 1e-6)
	w.fire("Decision", p, short.catchId, "Release")
	w.fire("Preview", p, "carryTimeout", "soon")
	t.equal(w.denied(p), "BadArguments", "Preview carryTimeout refuses anything but a number or nil")
	w.fire("Preview", p, "carryTimeout")
	local long = w.lift(p, 5, 0.5)
	w.wait(30)
	w.fire("Decision", p, long.catchId, "Carry")
	t.equal(w.notice(p, "Carrying").seconds, 180, "Preview carryTimeout nil: the configured 180 s again")
	w.fire("Decision", p, long.catchId, "Release")
	t.equal(w.last("Snapshot", p).state, "Idle", "Idle")
	w.close()
end

cases["34 Replace: sells the creature in the slot for its Release payout and docks the catch there in ONE step (Notice Swapped with sold); a pinned slot, an empty slot, a changed slot and a missing slot are refused and the catch stays pending; a repeat never pays twice; Swap still pays nothing"] = function(t)
	local w = open(t, { pier = true })
	local BigCash = w.Cash.BigCash
	local p = ready(w)
	local profile = w.LiftService.getProfile(p)
	local session = w.LiftService.getSession(p)
	w.U = 0.5
	w.variants = { 0.99, 0.97 } -- Giant / Gilded: $5/s, sells for $100
	local big = w.lift(p, 2, 0.5)
	w.decide(p, "Dock", 2)
	w.variants = { 0.9999, 0.9999 } -- Colossal / Celestial: $50/s
	local rare = w.lift(p, 3, 0.5)
	w.variants = nil
	t.equal(rare.rate, "50", "the catch earns $50/s")
	w.wait(30)
	local function refusedWith(reason, ...)
		local coins = w.Profile.walletAt(profile, w.time + 0.05)
		w.clear()
		w.fire("Decision", p, rare.catchId, "Replace", ...)
		t.equal(w.denied(p), reason, "Denied " .. reason)
		t.equal(w.count("Notice", p, "Swapped"), 0, reason .. ": nothing swapped")
		t.equal(session.pending, rare, reason .. ": the catch stays pending")
		t.equal((w.Profile.walletAt(profile, w.time)), coins, reason .. ": nothing paid")
		t.equal(profile.slots[2].uid, big.uid, reason .. ": slot 2 as it was")
		t.equal(profile.slots[3], false, reason .. ": slot 3 as it was")
	end
	refusedWith("SlotEmpty", 3) -- an empty slot is refused (it is NOT treated as Dock)
	t.equal(w.last("Snapshot", p).state, "Pending", "a Snapshot says Pending")
	refusedWith("BadSlot")
	refusedWith("BadSlot", 0)
	refusedWith("BadSlot", 40)
	refusedWith("SlotChanged", 2, big.uid + 9)
	refusedWith("BadArguments", 2, "x")
	w.fire("Pin", p, 2, true)
	refusedWith("SlotPinned", 2)
	refusedWith("SlotPinned", 2, big.uid)
	w.fire("Pin", p, 2, false)
	-- the replace, against sell-then-dock on a copy of the profile at the same moment
	local twin = w.Store.copy(profile)
	t.check(w.Profile.sell(twin, w.time + 0.05, 2, big.uid), "copy: sell")
	local mark = #w.pierCalls
	w.clear()
	w.fire("Decision", p, rare.catchId, "Replace", 2, big.uid)
	local swapped = w.notice(p, "Swapped")
	t.check(swapped ~= nil, "Notice Swapped")
	t.equal(swapped.slot, 2, "Swapped.slot")
	t.equal(swapped.speciesId, rare.speciesId, "Swapped.speciesId")
	t.equal(swapped.oldSpeciesId, big.speciesId, "Swapped.oldSpeciesId")
	t.equal(swapped.rate, "50", "Swapped.rate")
	t.equal(swapped.oldRate, "5", "Swapped.oldRate")
	t.equal(swapped.gain, "45", "Swapped.gain")
	t.equal(swapped.loss, "0", "Swapped.loss")
	t.equal(swapped.catchId, rare.catchId, "Swapped.catchId")
	t.equal(swapped.auto, false, "Swapped.auto")
	t.equal(swapped.size, "Colossal", "Swapped.size")
	t.equal(swapped.mutation, "Celestial", "Swapped.mutation")
	t.equal(swapped.sold, "100", "Swapped.sold: the payout, a digit string")
	t.equal(swapped.replaced, true, "Swapped.replaced")
	t.equal(swapped.oldName, big.name, "Swapped.oldName")
	t.equal(swapped.oldUid, big.uid, "Swapped.oldUid")
	t.equal(swapped.oldSize, "Giant", "Swapped.oldSize")
	t.equal(swapped.oldMutation, "Gilded", "Swapped.oldMutation")
	t.equal(w.count("Notice", p), 1, "one notice")
	t.equal(w.count("Snapshot", p), 1, "one Snapshot")
	t.equal(profile.coins, twin.coins, "the wallet is exactly what selling it made it")
	t.equal(profile.milli, twin.milli, "to the thousandth")
	t.equal(profile.pendingCatch, nil, "nothing left pending")
	local snap = w.last("Snapshot", p)
	t.equal(snap.state, "Idle", "Idle")
	t.equal(snap.pending, nil, "nothing pending")
	t.equal(snap.slots[2].uid, rare.uid, "the catch sits in slot 2")
	t.equal(snap.slots[2].sell, "1000", "and would sell for $1,000")
	t.equal(snap.rate, "51", "1 + 50")
	local exhibit = pierCall(w, mark, "setExhibit", 2)
	t.check(exhibit ~= nil and exhibit.args[2] == rare.speciesId and exhibit.args[3].size == "Colossal", "the pier shows the new creature in slot 2")
	-- the same message again, and a late Tank sell for the creature that was sold: nothing
	local coins = profile.coins
	w.clear()
	w.fire("Decision", p, rare.catchId, "Replace", 2, big.uid)
	w.fire("Decision", p, rare.catchId, "Replace", 2)
	w.fire("Tank", p, "sell", { slot = 2, uid = big.uid })
	t.equal(w.count("Notice", p), 0, "repeats get no notice")
	t.equal(profile.coins, coins, "and no cash")
	t.equal(profile.slots[2].uid, rare.uid, "the new creature stays")
	-- a carried catch can be replaced in too
	local carried = w.lift(p, 4, 0.5)
	w.wait(30)
	w.fire("Decision", p, carried.catchId, "Carry")
	local before = w.Profile.walletAt(profile, w.time + 0.05)
	w.fire("Decision", p, carried.catchId, "Replace", 1)
	swapped = w.notice(p, "Swapped")
	t.equal(swapped.catchId, carried.catchId, "the carried catch was replaced in")
	t.equal(swapped.sold, "20", "the Koi's payout")
	t.equal(swapped.gain, "0", "an equal creature: no gain")
	t.equal(profile.coins, BigCash.add(before, "20"), "paid once")
	-- Swap is unchanged: the replaced creature is gone and pays nothing
	local plain = w.lift(p, 5, 0.5)
	w.wait(30)
	before = w.Profile.walletAt(profile, w.time + 0.05)
	w.fire("Decision", p, plain.catchId, "Swap", 2)
	swapped = w.notice(p, "Swapped")
	t.equal(swapped.catchId, plain.catchId, "Swap")
	t.equal(swapped.sold, nil, "no sold field")
	t.equal(swapped.replaced, nil, "no replaced field")
	t.equal(swapped.oldRate, "50", "oldRate")
	t.equal(swapped.loss, "49", "loss")
	t.equal(profile.coins, before, "Swap pays nothing")
	w.close()
end

cases["35 selling with very large digit-string cash: a Colossal Celestial Prismwake Sovereign at Cosmic rank 3 sells for exactly 20 x its rate, added to a 60-digit wallet to the last digit; Replace too; at the 120-digit ceiling the sale is refused"] = function(t)
	local w = open(t)
	local BigCash = w.Cash.BigCash
	local p = ready(w)
	local profile = w.LiftService.getProfile(p)
	local HUGE = "8" .. string.rep("9", 59)
	w.fire("Preview", p, "coins", HUGE)
	w.fire("Preview", p, "cosmic", 3)
	w.fire("Preview", p, "fill", SOVEREIGN, { size = "Colossal", mutation = "Celestial" })
	w.fire("Preview", p, "fill", "no-such-creature")
	t.equal(w.denied(p), "BadArguments", "Preview fill refuses an unknown creature")
	local snap = w.snap(p)
	t.equal(snap.cosmic.stage, 3, "Cosmic rank 3")
	local row = snap.slots[2]
	t.equal(row.speciesId, SOVEREIGN, "Preview fill put the Sovereign in slot 2")
	t.equal(row.size, "Colossal", "Colossal")
	t.equal(row.mutation, "Celestial", "Celestial")
	local rate = w.Cash.rate(SOVEREIGN, "Colossal", "Celestial", 3)
	t.equal(row.rate, rate, "its rate at rank 3")
	t.equal(row.sell, BigCash.mulSmall(rate, 20), "sell = 20 x rate")
	t.check(#row.sell > 16, "far beyond double precision: " .. row.sell)
	t.check(BigCash.valid(snap.coins) and #snap.coins >= 60, "a 60-digit wallet")
	local coins, milli = w.Profile.walletAt(profile, w.time + 0.05)
	w.fire("Tank", p, "sell", { slot = 2, uid = row.uid })
	local sold = w.notice(p, "Sold")
	t.equal(sold.coins, row.sell, "Sold.coins is the exact payout")
	t.equal(profile.coins, BigCash.add(coins, row.sell), "added to the wallet to the last digit")
	t.equal(profile.milli, milli, "and to the thousandth")
	t.check(BigCash.valid(profile.coins), "a canonical digit string")
	-- Replace
	w.U = 0.5
	local result = w.lift(p, 2, 0.5)
	w.wait(30)
	local row3 = w.snap(p).slots[3]
	coins, milli = w.Profile.walletAt(profile, w.time + 0.05)
	w.fire("Decision", p, result.catchId, "Replace", 3, row3.uid)
	local swapped = w.notice(p, "Swapped")
	t.equal(swapped.sold, row3.sell, "Swapped.sold is the exact payout")
	t.equal(swapped.oldRate, rate, "oldRate")
	t.equal(swapped.loss, BigCash.sub(rate, swapped.rate), "the loss is exact")
	t.equal(profile.coins, BigCash.add(coins, row3.sell), "added to the last digit")
	t.equal(profile.milli, milli, "and to the thousandth")
	-- the ceiling of BigCash (120 digits): refused, the creature is kept
	profile.coins = string.rep("9", 120) -- (the Preview tool stops below the ceiling: set directly)
	local row4 = w.snap(p).slots[4]
	w.fire("Tank", p, "sell", { slot = 4, uid = row4.uid })
	t.equal(w.denied(p), "WalletFull", "the wallet cannot take the payout")
	t.equal(profile.slots[4].uid, row4.uid, "the creature is kept")
	t.equal(profile.coins, string.rep("9", 120), "the wallet is as it was")
	w.close()
end

-- every XP point a profile's gym has earned: the levels below plus the XP inside the level
local function gymXp(w, profile)
	local Strength = w.Cash.Strength
	local sum = profile.gym.xp
	for level = 1, profile.gym.level - 1 do
		sum = sum + Strength.needed(level)
	end
	return sum
end

cases["36 gym bonus (GymAction Bonus): offered by the server while training, claimed with its token = double XP (never Strength) for 6 s; invented, wrong, repeated, late and foreign tokens do nothing; Trained carries xpGained / boosted; the strong pass multiplies"] = function(t)
	local w = open(t, { pier = true })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.move(p, "training")
	w.U = 0 -- the gym's random source in the sandbox: the next bonus 7 s after Start (0.5 = 11 s, 1 = 15 s)
	w.clear()
	w.time = 2000
	local state = w.gym(p, "Start", nil, 0)
	t.check(state.active == true and state.auto == true and state.repSeconds == 0.6, "automatic, 0.6 s a rep")
	t.check(state.bonus == nil and state.boostLeft == 0 and state.xpBoost == 1, "no bonus at Start")
	-- a claim invented by the client before any offer
	local invented = w.gym(p, "Bonus", "00000000-0000-0000-0000-000000000000", 0.01)
	t.check(invented.boostLeft == 0 and invented.bonus == nil, "an invented token does nothing")
	-- eleven reps by the server alone
	w.tick(0.59)
	for _ = 2, 11 do
		w.tick(0.6)
	end
	t.equal(gymMark(profile), "4/1/44/2/0", "11 reps in 6.6 s: 22 fifths of a Strength, 44 XP")
	t.equal(w.count("Notice", p, "Trained"), 11, "a Trained notice per rep")
	local plain = w.notice(p, "Trained")
	t.check(plain.gain == 0 and plain.xpGain == 10 and plain.xpGained == 4 and plain.boosted == false and plain.boostLeft == 0, "Trained: the 11th rep gave no whole Strength and 4 XP (xpGain: the bar's 10 per kit rep), not boosted")
	t.equal(w.gymState(p).bonus, nil, "no offer before 7 s")
	local mark = #w.sent
	w.tick(0.45)
	local offered = w.gymState(p, mark)
	t.check(offered ~= nil and type(offered.bonus) == "table", "the server offers the bonus 7 s after Start")
	local token = offered.bonus.token
	t.check(type(token) == "string" and #token >= 16, "with its own token")
	t.near(offered.bonus.seconds, 4, "valid 4 s")
	t.equal(offered.rep, nil, "the offer is its own message")
	t.equal(gymMark(profile), "4/1/44/2/0", "an offer grants nothing")
	t.equal(w.count("Notice", p, "Trained"), 11, "and is not a rep")
	-- wrong tokens: nothing, and the offer stays
	for i, bad in ipairs({ "nope", token .. "x", string.rep("a", 90), string.rep("a", 91), 7, false }) do
		local before = #w.sent
		w.gym(p, "Bonus", bad, 0.01)
		local answer = w.gymState(p, before)
		t.check(answer == nil or (answer.boostLeft == 0 and answer.bonus ~= nil and answer.bonus.token == token), "wrong token " .. i .. ": nothing")
	end
	local s0, x0 = profile.strength, gymXp(w, profile)
	local claimed = w.gym(p, "Bonus", token, 0.01)
	t.check(claimed.boostLeft > 5.99 and claimed.xpBoost == 2 and claimed.bonus == nil, "claimed: 6 s of double XP, the offer is gone")
	t.equal(w.count("Notice", p, "Trained"), 11, "the claim is not a rep")
	t.check(profile.strength == s0 and gymXp(w, profile) == x0, "and grants nothing by itself")
	local again = w.gym(p, "Bonus", token, 0.01)
	t.check(again.boostLeft < claimed.boostLeft and again.boostLeft > 5.9, "the same token again: no restart, no extension")
	-- ten reps complete inside the 6 s: each 2 fifths of a Strength (never doubled) and 8 XP (4 doubled)
	local held = profile.gym.carryS
	for i = 1, 10 do
		w.tick(i == 1 and 0.08 or 0.6)
		local want = math.floor((held + 2) / 5)
		held = (held + 2) % 5
		local trained = w.notice(p, "Trained")
		t.check(trained.gain == want and trained.xpGained == 8 and trained.boosted == true and trained.xpGain == 10, "boosted rep " .. i .. ": 2 fifths of a Strength, +8 XP")
		t.check(trained.boostLeft > 0, "boostLeft on the notice " .. i)
		local live = w.gymState(p)
		t.check(live.rep ~= nil and live.rep.xp == 8 and live.rep.strength == want and live.rep.boosted == true and live.xpBoost == 2, "the gym state says the same " .. i)
	end
	t.equal(w.count("Notice", p, "Trained"), 21, "ten more reps")
	t.equal(profile.strength, s0 + 4, "Strength: ten reps' worth (four kit reps), not doubled")
	t.equal(profile.gym.carryS, 2, "and the same 2 fifths carried as before them")
	t.equal(gymXp(w, profile) - x0, 80, "XP: exactly doubled (ten reps give 40)")
	t.equal(w.count("Notice", p, "GymLevel"), 1, "the level-up inside the boost was announced, once")
	w.tick(0.6)
	local after = w.notice(p, "Trained")
	t.check(after.xpGained == 4 and after.boosted == false and after.boostLeft == 0 and after.gain == 0, "after 6 s: plain again")
	t.check(w.gymState(p).boostLeft == 0 and w.gymState(p).xpBoost == 1, "the state too")
	t.equal(gymMark(profile), "8/2/8/4/0", "22 reps: 44 fifths of Strength; 128 XP in all: level 2 with 8")
	-- the next offer: 7 s after the claim; nobody takes it; 4 s later it is gone
	w.U = 1
	w.tick(0.6)
	mark = #w.sent
	w.tick(0.4)
	local second = w.gymState(p, mark)
	t.check(second ~= nil and second.bonus ~= nil and second.bonus.token ~= token, "the next offer comes 7 s after the claim, with a new token")
	local token2 = second.bonus.token
	t.equal(w.gym(p, "Bonus", token, 0.01).boostLeft, 0, "the used token does not take the new offer")
	for _ = 1, 7 do
		w.tick(0.6)
	end
	t.equal(w.gymState(p).bonus, nil, "the offer ran out after 4 s")
	local late = w.gym(p, "Bonus", token2, 0.01)
	t.check(late.boostLeft == 0 and late.bonus == nil, "a late claim does nothing")
	local sBefore, xBefore = gymFifths(profile), gymXp(w, profile)
	w.tick(0.6)
	t.check(w.notice(p, "Trained").boosted == false and gymXp(w, profile) - xBefore == 4 and gymFifths(profile) == sBefore + 2, "the next rep is plain")
	-- the strong pass: Strength x2 (the pass), XP x2 x2
	w.fire("Preview", p, "pass", "strong", true)
	w.U = 0
	w.gym(p, "Stop")
	local restart = w.gym(p, "Start")
	t.check(restart.active == true and restart.strengthGain == 2 and restart.xpGain == 20, "strong: +2 / +20 shown")
	for _ = 1, 11 do
		w.tick(0.6)
	end
	mark = #w.sent
	w.tick(0.45)
	local third = w.gymState(p, mark)
	t.check(third ~= nil and third.bonus ~= nil, "offered again 7 s after the new Start")
	w.gym(p, "Bonus", third.bonus.token, 0.01)
	sBefore, xBefore = gymFifths(profile), gymXp(w, profile)
	local wholeBefore = profile.strength
	w.tick(0.2)
	local strong = w.notice(p, "Trained")
	t.check(strong.gain == profile.strength - wholeBefore and strong.xpGained == 16 and strong.boosted == true and strong.xpGain == 20, "strong and the bonus: 2/5 of +2 Strength, 2/5 of +40 XP")
	t.check(gymFifths(profile) == sBefore + 4 and gymXp(w, profile) - xBefore == 16, "on the profile too: 4 fifths of a Strength, 16 XP")
	w.gym(p, "Stop")
	-- two players: every offer is its owner's
	local q = ready(w, 42)
	local other = w.LiftService.getProfile(q)
	w.move(q, "training")
	w.U = 0
	w.gym(p, "Start")
	w.gym(q, "Start")
	for _ = 1, 11 do
		w.tick(0.6)
	end
	mark = #w.sent
	w.tick(0.5)
	local mine, theirs = w.gymState(p, mark), w.gymState(q, mark)
	t.check(mine ~= nil and mine.bonus ~= nil and theirs ~= nil and theirs.bonus ~= nil, "both are offered a bonus")
	t.check(mine.bonus.token ~= theirs.bonus.token, "each with a token of their own")
	local stolen = w.gym(q, "Bonus", mine.bonus.token, 0.01)
	t.check(stolen.boostLeft == 0 and stolen.bonus ~= nil and stolen.bonus.token == theirs.bonus.token, "B cannot claim with A's token")
	local own = w.gym(p, "Bonus", mine.bonus.token, 0.01)
	t.check(own.boostLeft > 5.9, "A's token still works for A")
	local xa, xb, sa, sb = gymXp(w, profile), gymXp(w, other), gymFifths(profile), gymFifths(other)
	w.tick(0.2)
	t.check(gymXp(w, profile) - xa == 16 and gymFifths(profile) - sa == 4, "A's rep is boosted (and strong)")
	t.check(gymXp(w, other) - xb == 4 and gymFifths(other) - sb == 2, "B's rep is plain")
	t.equal(#w.gymWarnings, 0, "the gym never failed")
	w.close()
end

cases["37 gym automatic: Start once and the server does the rest; the Snapshot keeps its old pace (at most one per 1.5 s, at once on a level-up, and when training ends); a lift starting, an undecided or carried catch and leaving end it; nothing resumes by itself"] = function(t)
	local w = open(t, { pier = true })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.move(p, "training")
	w.U = 1 -- no bonus in the way for 15 s
	w.clear()
	w.time = 3000
	w.gym(p, "Start", nil, 0)
	local fromClient = #w.sent
	for _ = 1, 10 do
		w.tick(0.6)
	end
	t.equal(gymMark(profile), "4/1/40/0/0", "ten reps in 6 s without a single message from the client: 4 Strength, 40 XP")
	t.equal(w.count("Notice", p, "Trained"), 10, "ten Trained notices")
	t.check(#w.sent > fromClient, "the server reported them")
	t.equal(w.count("Snapshot", p), 4, "four Snapshots for ten reps (reps 1, 4, 7, 10: one per 1.5 s at most)")
	w.tick(0.6)
	t.equal(w.count("Snapshot", p), 4, "rep 11: none")
	for _ = 12, 29 do
		w.tick(0.6)
	end
	t.equal(w.count("Snapshot", p), 10, "reps 13, 16 ... 28: one per 1.5 s at most; rep 29: none")
	t.equal(w.count("Notice", p, "GymLevel"), 0, "116 XP: no level yet")
	w.tick(0.6)
	t.equal(w.notice(p, "GymLevel").level, 2, "rep 30 (= 12 kit reps): level 2")
	t.equal(w.notice(p, "Trained").gymLevelUp, true, "Trained says so")
	t.equal(w.count("Snapshot", p), 11, "a level-up sends the Snapshot at once")
	t.equal((w.last("Snapshot", p)).gym.level, 2, "with the new level")
	w.tick(0.6)
	t.equal(w.count("Snapshot", p), 11, "rep 31: none")
	local stopped = w.gym(p, "Stop")
	t.equal(stopped.active, false, "STOP")
	t.equal(w.count("Snapshot", p), 12, "training ended: the Snapshot the last rep skipped")
	t.equal((w.last("Snapshot", p)).gym.xp, 4, "and it is current (31 reps: 124 XP)")
	w.gym(p, "Stop")
	t.equal(w.count("Snapshot", p), 12, "a second Stop sends none")
	local mark = gymMark(profile)
	t.equal(mark, "12/2/4/2/0", "31 reps: 62 fifths of a Strength")
	w.tick(5)
	t.equal(gymMark(profile), mark, "stopped: nothing more, and it does not resume by itself")
	-- a lift starts while training: training ends at the next server frame, the cut rep grants nothing
	w.U = 0.5
	w.gym(p, "Start")
	w.tick(0.6)
	t.equal(gymMark(profile), "12/2/8/4/0", "training again after START (the carry went on)")
	w.move(p, "station")
	w.fire("Begin", p, 2)
	local began = w.time
	t.check(w.snap(p).state ~= "Idle", "the lift began")
	w.move(p, "training") -- (only the lift is in the way now, not the distance)
	local sentMark = #w.sent
	w.tick(0.3)
	local ended = w.gymState(p, sentMark)
	t.check(ended ~= nil and ended.active == false and ended.rep == nil, "a lift in flight ends training")
	t.equal(gymMark(profile), "12/2/8/4/0", "the cut rep grants nothing")
	t.equal(w.gym(p, "Start").active, false, "no Start during a lift")
	-- the catch lands: undecided, then carried: the gym stays closed
	w.move(p, "station")
	w.wait(0.1)
	w.fire("Release", p, 2, math.floor((w.time + 0.05 - began) * 1000 + 0.5), false)
	local result = w.last("Result", p)
	t.check(result ~= nil and result.seq == 2, "the lift landed")
	w.move(p, "training")
	t.equal(w.gym(p, "Start").active, false, "an undecided catch: no training")
	w.wait(30)
	w.fire("Decision", p, result.catchId, "Carry")
	t.check(w.notice(p, "Carrying") ~= nil, "carrying the catch")
	t.equal(w.gym(p, "Start").active, false, "carrying: no training")
	w.tick(2)
	t.equal(gymMark(profile), "12/2/8/4/0", "and no rep")
	w.fire("Decision", p, result.catchId, "Release")
	local resumed = w.gym(p, "Start")
	t.equal(resumed.active, true, "decided: Start works again")
	w.tick(0.6)
	t.equal(gymMark(profile), "13/2/12/1/0", "and the reps run")
	-- the rate limit of the kit stays: a flood of verbs is dropped, training goes on at its pace
	for _ = 1, 40 do
		w.gym(p, "Start", nil, 0.001)
	end
	w.tick(0.6)
	t.equal(gymMark(profile), "13/2/16/3/0", "a flood of Start inputs gives no extra rep")
	-- leaving mid-training
	local left = gymMark(profile)
	w.leave(p)
	w.tick(0.6)
	w.tick(0.6)
	t.equal(gymMark(profile), left, "left: nothing more")
	t.equal(#w.gymWarnings, 0, "the gym never failed")
	w.close()
end

cases["50 gym (phase 12, the Ocean-Economy kit) through the remotes: $249 cannot buy; level 7 after exactly 480 reps on the free bar; on the last bar nothing is for sale and the level keeps rising; a schema-4 save joins a live server with its bar, level and in-level XP exactly, trains on from there and is saved as the current version"] = function(t)
	local w = open(t, { pier = true })
	local p = ready(w, 41)
	local profile = w.LiftService.getProfile(p)
	w.move(p, "training")
	w.U = 1 -- the x2 offer comes 15 s after a Start at the earliest; nobody takes it here
	-- $249: no quote, no purchase
	w.fire("Preview", p, "coins", "249")
	local poor = w.gym(p, "Quote")
	t.check(poor ~= nil and poor.quote == nil and poor.affordable == false and poor.nextCostLabel == "$250", "$249: Coral Cove ($250) gets no quote")
	t.equal(poor.message, "You need $250.", "with the reason")
	local none = w.gym(p, "Buy", "no-such-token")
	t.check(none.purchased == false and profile.gym.barId == 1, "$249: a Confirm buys nothing")
	t.equal(w.count("Notice", p, "Bought"), 0, "nothing was bought")
	w.fire("Preview", p, "coins", "0")
	-- 480 reps on the free bar: level 7 exactly
	w.clear()
	w.gym(p, "Start", nil, 0)
	for _ = 1, 479 do
		w.tick(0.6)
	end
	t.equal(gymMark(profile), "191/6/516/3/0", "479 reps: 191 Strength and 3 fifths, level 6 with 516 / 520")
	w.tick(0.6)
	t.equal(gymMark(profile), "192/7/0/0/0", "480 reps (192 kit reps): level 7 exactly, 192 Strength")
	t.equal(w.notice(p, "GymLevel").level, 7, "GymLevel 7")
	t.equal(w.count("Notice", p, "Trained"), 480, "480 Trained notices")
	local live = w.gymState(p)
	t.check(live.level == 7 and live.xp == 0 and live.needed == 600 and live.barId == 1 and live.reach == 384, "the gym state: level 7, 0 / 600, Driftwood Dock, 384 m")
	w.gym(p, "Stop")
	t.equal(profile.gym.barId, 1, "the bar is unchanged")
	t.equal(w.count("Notice", p, "Bought"), 0, "and nothing was bought")
	-- the last bar (Preview): nothing is for sale, the level keeps rising
	w.fire("Preview", p, "station", 15)
	w.fire("Preview", p, "coins", "9" .. string.rep("0", 50))
	local top = w.gym(p, "Quote")
	t.check(top.barId == 15 and top.quote == nil and top.nextName == nil and top.affordable == false, "Prism Sovereign: no next bar, whatever the wallet")
	w.gym(p, "Start")
	for _ = 1, 10 do
		w.tick(0.6)
	end
	t.equal(gymMark(profile), "2752/17/460/0/0", "10 reps on the last bar: +2,560 Strength, +11,200 XP: level 17, past the 15 bars")
	t.check(w.gymState(p).level == 17 and w.gymState(p).needed == 1800, "and the meter goes on: 460 / 1,800")
	w.gym(p, "Stop")
	t.equal(#w.gymWarnings, 0, "the gym never failed")
	w.close()
	-- a schema-4 save (phase 11: no carry in the gym) joins a live server
	local folder = t.H.sandbox(t.server, t.shared)
	local Store = require(folder.Store)
	local Profile = require(folder.Profile)
	local JSON = t.H.JSON
	local backend = Store.memoryBackend(JSON)
	local data = Profile.new(0)
	data.schema = 4
	data.strength = 4321
	data.coins = "987654321"
	data.firstDockDone = true
	data.gym = { schema = 1, barId = 6, level = 21, xp = 1719 } -- 1,719 of the old 1,720
	backend.docs.u_77 = JSON.decode(JSON.encode({ version = 4, rev = 7, savedAt = 0, data = data }))
	local w2 = t.H.world(folder, { isStudio = false, backend = backend, pier = true })
	local q = w2.join(77)
	local snap = w2.last("Snapshot", q)
	t.equal(snap.saved, true, "loaded from the data store")
	t.check(snap.gym.barId == 6 and snap.gym.barName == "Frostfang" and snap.gym.level == 21 and snap.gym.xp == 1719, "bar, level and raw XP exactly as saved")
	t.check(snap.gym.needed == 2504 and snap.gym.carryS == 0 and snap.gym.carryX == 0, "against the new threshold (2,504, never below the old 1,720); the carry starts at 0")
	t.check(snap.strength == 4321 and snap.coins == "987654321", "Strength and wallet to the digit: no refund, no grant")
	t.check(snap.gym.strengthGain == 7 and snap.gym.xpGain == 58 and snap.gym.next.price == "12000000000000000", "Frostfang's kit gains; Kraken Grip costs $12Qa")
	w2.move(q, "training")
	w2.reps(q, 5)
	local profile2 = w2.LiftService.getProfile(q)
	t.equal(gymMark(profile2), "4335/21/1835/0/0", "5 reps = 2 kit reps on Frostfang: +14 Strength, +116 XP, the same level")
	w2.leave(q)
	local doc = backend.docs.u_77
	t.check(doc.version == Store.VERSION and doc.data.schema == Profile.SCHEMA, "saved as the current version")
	t.check(doc.data.gym.barId == 6 and doc.data.gym.level == 21 and doc.data.gym.xp == 1835 and doc.data.gym.carryS == 0 and doc.data.gym.carryX == 0, "with the gym as trained")
	t.equal(doc.data.coins, "987654321", "and the wallet untouched")
	t.equal(#w2.gymWarnings, 0, "the gym never failed")
	w2.stop()
	folder:Destroy()
end

-- phase 12, the fish half (one earnings roll per fish: yield tickets, catchMeters and the Void
-- bands, AUTO / 100x / baited catches with failing and retried saves, the specimen disclosure):
-- the cases 50 and up live in the child module `Fish12` (one script holds at most 200,000
-- characters). It adds them to `cases` with the helpers of this file.
local fish12 = script:FindFirstChild("Fish12")
if fish12 then
	require(fish12)(cases, { open = open, ready = ready, baitQuote = baitQuote, zeros = zeros })
else
	cases["50 phase 12 (fish): the child module ZCases.Fish12 is present"] = function()
		error("the child module ZCases.Fish12 is missing", 0)
	end
end

-- phase 16 (AUTO uses the equipped bait; the odds of the exact specimen on the Result): the cases
-- 60 and up live in the child module `Fish16`, added to `cases` the same way.
local fish16 = script:FindFirstChild("Fish16")
if fish16 then
	require(fish16)(cases, { open = open, ready = ready, baitQuote = baitQuote, zeros = zeros, lastSetBait = lastSetBait })
else
	cases["60 phase 16: the child module ZCases.Fish16 is present"] = function()
		error("the child module ZCases.Fish16 is missing", 0)
	end
end

return cases
