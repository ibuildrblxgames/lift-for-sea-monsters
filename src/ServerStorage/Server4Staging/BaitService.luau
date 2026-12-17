--!nonstrict
-- LIFT THE OCEAN! / BaitService (server). From the owner's Bait-and-Fish kit (Server/BaitService.luau,
-- phase 17: PERMANENT BAIT; before: the Bait-Market kit's packs of five portions).
-- Server-only module. Requiring it registers no events and no purchases. The session lock, the
-- persistence and the remotes are the game's (LiftService binds this with an adapter, and the ONE
-- shop remote `Net.Market` through MarketRoute).
--
-- THE RULES (the kit's):
--   * Each of the 22 cash baits (12, and 10 Beyond Cosmic since phase 28) is bought ONCE and owned for good. Buy = one tap: the exact price is
--     debited, the bait is owned and equipped, in one transaction. A Buy of a bait that is already
--     owned costs "0" and equips it. Equip of an owned bait is free; the current selection again is
--     a no-op. There is no quantity, no portion, no use counter, no depletion, no re-buy.
--   * A slam NEVER consumes, clears or changes the equipped bait (CommitBait writes the catch and
--     `lastSlam`, nothing else of the bag).
--   * Only a manual slam gets the bait bonus (and Royal Feast): CommitBait. AUTO, the 100x slam and
--     the tutorial gift stay on their own routes; the bait stays on the chain there and adds nothing.
--   * Ownership persists whatever the pass, the player's depth or the policy say. Buying and using
--     paid-odds items needs the policy check (paid random items, failing closed).
--
-- Adapter (the kit's host table), all plain functions; a transform never yields:
--   atomic(userId, transform, info) -> saved profile | nil, reason   isolated draft with settled earnings,
--        committed only on success; `info` = { kind = "buy" | "equip" | "feast" | "commit", serial }
--   canShop(draft, id, serial, price) -> true   the single cash tap, validated inside the transaction
--   acceptedAttempt(draft, serial) -> attempt   only for the active, validated manual attempt
--        (manual = true, auto = false, useCharge = false): its confirmed landing (landedMeters,
--        startStrength, stage), base luck, perfect, baitId (the equipped bait), feast, the private
--        rollSeed and specimenUid
--   applyCatch(draft, attempt, fish) -> true    validate the receipt, grant the copy by uid, advance
--        progress, close the attempt: on the draft
--   canEquip(draft) -> true (optional)          no lift in flight
--   feastOverride(player) -> bool | nil (optional, Studio preview only)
--
-- Changed from the kit file (the logic is the kit's):
--   * the profile is the game's: `coins` (digit string), `bestLanded` (highest confirmed whole-metre
--     landing), `bait = { version = 2, owned = { [id] = true }, equipped, feast, lastPurchase,
--     lastSlam, slamSerial }`, `aurora` (base luck 5 instead of 2), `cosmicStage`;
--   * LuckyOdds / CatchMath / BigCash are the game's single copies; pools and the saved copy carry
--     this game's creature ids;
--   * a refusal says why ("Locked", "NotEnoughCoins", "Stale", "NotOwned", "Busy", "Unavailable");
--     "Reconcile" = the write may have landed: ask again with the SAME serial, never with a new one;
--   * Feast applies only while the saved preference is on AND ownership is confirmed; a manual
--     attempt that was begun without Feast (ownership unknown) simply has none;
--   * the pass id comes from RoyalFeast (0 = not on sale); tests hand in their own table;
--   * ShopState also lists the 12 catalog rows (`items`), Quote also carries `auto` / `boosted` (what
--     the two routes without a bait bonus roll in), `zone`, `targetMeters` and `seen` per species.
local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Odds = require(Ocean:WaitForChild("LuckyOdds"))
local Cash = require(Ocean:WaitForChild("BigCash"))
local Catch = require(Ocean:WaitForChild("CatchMath"))
local Specimen = require(Ocean:WaitForChild("Cash")) -- the cash adapter: the kit's Income / DepthPools behind this game's creature ids
local Catalog = require(script.Parent.BaitCatalog)
local Feast = require(script.Parent.RoyalFeast)
local Pools = Specimen.Pools
local Service = {}
Service.__index = Service
local foods = {}

local function integer(n)
	return type(n) == "number" and n >= 0 and n < 2 ^ 53 and n % 1 == 0
end
local function isStage(n)
	return integer(n) and n >= 1 and n <= #Catalog
end
for index, item in ipairs(Catalog) do
	assert(type(item.id) == "string" and item.id ~= Feast.id and not foods[item.id])
	assert(item.stage == index and item.permanent == true and item.uses == nil and integer(item.depth))
	assert(Cash.valid(item.price) and item.price ~= "0")
	-- (phase 28, the kit) half-point bonuses up to +28, each biome's bait stronger and dearer than the last
	assert(integer(item.bonus * 2) and item.bonus >= 1 and item.bonus <= 28)
	assert(item.depth == Pools.depths[index] and item.zone == Pools.zones[index].label)
	assert(index == 1 or (item.bonus > Catalog[index - 1].bonus and Cash.compare(item.price, Catalog[index - 1].price) > 0))
	foods[item.id] = item
end
assert(#Catalog == #Pools.zones and Feast.multiplier == Odds.FEAST)
Service.catalog = Catalog
Service.foods = foods

local function unlocked(profile, item)
	local best = profile.bestLanded
	return type(best) == "number" and best == best and best >= item.depth
end
Service.unlocked = unlocked

-- ONLY for the shipped legacy schema (phases 9 .. 16) that starts `stock = {}` and inserts a key on
-- a purchase (or a Studio preview): a saved zero in THAT schema means the buyer used the last portion.
function Service.SparseHistory(p)
	local verified = {}
	local old = type(p) == "table" and p.bait or nil
	for id, count in pairs((type(old) == "table" and type(old.stock) == "table" and old.stock) or {}) do
		if foods[id] and integer(count) then
			verified[id] = true
		end
	end
	return verified
end

-- Run on a trusted profile draft during load (Profile.migrate, schema 5 -> 6), before any legacy
-- field is deleted. A zero-count entry alone can be a prefilled placeholder: it counts only through
-- `verifiedIds`, an optional { [id] = true } server ledger of past cash purchases (for the game's
-- own sparse schema: Service.SparseHistory). Never accept it from a remote. Positive quantities and
-- the last committed purchase migrate by themselves. The equipped bait (when owned), the Feast
-- preference and the last slam are kept. Idempotent: no debit, no refund, no reroll, ever.
function Service.Migrate(p, verifiedIds)
	assert(type(p) == "table", "Invalid profile")
	local old = p.bait or {}
	assert(type(old) == "table", "Invalid bait inventory")
	assert(old.version == nil or old.version == 1 or old.version == 2, "Unknown bait version")
	assert(old.owned == nil or type(old.owned) == "table", "Invalid bait ownership")
	assert(old.version ~= 2 or old.owned ~= nil, "Missing bait ownership")
	assert(verifiedIds == nil or type(verifiedIds) == "table", "Invalid purchase history")
	local b = table.clone(old)
	b.owned = table.clone(old.owned or {})
	if old.version ~= 2 then
		assert(old.stock == nil or type(old.stock) == "table", "Invalid legacy stock")
		for id, count in pairs(old.stock or {}) do
			if foods[id] and integer(count) and count > 0 then
				b.owned[id] = true
			end
		end
		local prior = old.lastPurchase
		if prior ~= nil then
			assert(type(prior) == "table" and integer(prior.serial) and prior.serial > 0,
				"Reconcile legacy purchase serial before issuing a new one")
			if foods[prior.id] then
				b.owned[prior.id] = true
				b.lastPurchase = { serial = prior.serial, id = prior.id, cost = prior.cost,
					permanent = true, alreadyOwned = false }
			end
		end
	end
	for id, confirmed in pairs(verifiedIds or {}) do
		if foods[id] and confirmed == true then
			b.owned[id] = true
		end
	end
	if not foods[b.equipped] or b.owned[b.equipped] ~= true then
		b.equipped = nil
	end
	b.feast = b.feast == true
	b.stock = nil
	b.purchaseSerial = nil -- (the game's old offer counter: a purchase serial is now the last committed one + 1)
	b.version = 2
	p.bait = b
	return b
end

-- the bag of a draft: version 2, or migrated in place by the game's own sparse rule
local function bag(p)
	if type(p.bait) == "table" and p.bait.version == 2 then
		assert(type(p.bait.owned) == "table", "Missing bait ownership")
		return p.bait
	end
	return Service.Migrate(p, Service.SparseHistory(p))
end
local function snapshot(p)
	-- Do not modify an uncommitted profile just to render an offer.
	return bag(table.clone(p))
end
local function validSelection(b)
	return b.equipped == nil or (foods[b.equipped] ~= nil and b.owned[b.equipped] == true)
end
Service.validSelection = validSelection

-- options (tests): { feast = a RoyalFeast-shaped table, players, policy, marketplace, rng (the seed
-- source: NextInteger), random = function(seed) -> { NextInteger } (default Random.new) }
function Service.new(adapter, options)
	for _, key in ipairs({ "atomic", "canShop", "acceptedAttempt", "applyCatch" }) do
		assert(type(adapter[key]) == "function", "Missing adapter function " .. key)
	end
	options = options or {}
	return setmetatable({
		api = adapter,
		feast = options.feast or Feast,
		players = options.players or game:GetService("Players"),
		policy = options.policy or game:GetService("PolicyService"),
		marketplace = options.marketplace or game:GetService("MarketplaceService"),
		rng = options.rng or Random.new(),
		random = options.random,
		fallback = setmetatable({}, { __mode = "k" }),
	}, Service)
end
local function present(self, player)
	return player and self.players:GetPlayerByUserId(player.UserId) == player
end

-- The Lucky Shop sells cash for Robux: both the cash bait and the pass are paid-odds items.
-- Fails closed on errors, absent players and omitted policy fields. Yields.
function Service:Eligible(player)
	if not present(self, player) then
		return false
	end
	local ok, info = pcall(self.policy.GetPolicyInfoForPlayerAsync, self.policy, player)
	return ok and type(info) == "table" and info.ArePaidRandomItemsRestricted == false and present(self, player)
end

function Service:Configured()
	return integer(self.feast.passId) and self.feast.passId > 0
end

-- Ownership is external: MarketplaceService:UserOwnsGamePassAsync(passId), and only when passId > 0.
-- No saved flag and no client signal can grant it. true | false | nil, "Unconfigured" | "Unavailable"
local function access(self, player)
	local override = self.api.feastOverride
	if override then
		local forced = override(player)
		if type(forced) == "boolean" then
			return forced
		end
	end
	if not self:Configured() then
		return nil, "Unconfigured"
	end
	local ok, active = pcall(self.marketplace.UserOwnsGamePassAsync, self.marketplace, player.UserId, self.feast.passId)
	if not ok or type(active) ~= "boolean" or not present(self, player) then
		return nil, "Unavailable"
	end
	return active
end
function Service:Owns(player)
	return access(self, player)
end
function Service:FeastAccess(player)
	if not self:Eligible(player) then
		return nil, "Unavailable"
	end
	return access(self, player)
end

-- Safe, compact shop state. Supply the current server profile under the player lock. Yields
-- (policy, pass). Ownership persists independently of the pass, the player's location and
-- eligibility. No quantity, use counter, bonus or statistic at the top level; `items` = the 12
-- catalog rows { id, index, name, stage, depth, zone, price, bonus, permanent = true, owned,
-- equipped, unlocked } (a copy: nothing of the profile leaks out).
function Service:ShopState(player, profile)
	if not present(self, player) or type(profile) ~= "table" then
		return nil, "Invalid"
	end
	local allowed = self:Eligible(player)
	local pass, why
	if allowed then
		pass, why = access(self, player)
	end
	if not present(self, player) then
		return nil, "Unavailable"
	end
	local b = snapshot(profile)
	local owned, items = {}, {}
	for index, item in ipairs(Catalog) do
		if b.owned[item.id] == true then
			owned[item.id] = true
		end
		items[index] = {
			id = item.id, index = index, name = item.name, stage = item.stage, depth = item.depth,
			zone = item.zone, price = item.price, bonus = item.bonus, permanent = true, sheet = item.sheet,
			owned = b.owned[item.id] == true, equipped = b.equipped == item.id,
			unlocked = b.owned[item.id] == true or unlocked(profile, item),
		}
	end
	local best = profile.bestLanded
	return {
		owned = owned, equipped = validSelection(b) and b.equipped or nil, eligible = allowed,
		bestLandedMeters = (integer(best) and best) or (type(best) == "number" and best == best and best > 0 and math.floor(best)) or 0,
		feastEnabled = b.feast == true, hasFeast = pass == true,
		feastConfigured = self:Configured() == true,
		canPromptFeast = allowed and pass == false and why == nil and self:Configured() == true,
		items = items,
	}
end

-- Separate Details view for paid modifier disclosures, available before spending. Buy never opens
-- this view and never asks for a confirmation step. Yields (policy, pass).
-- id = a bait id or "royal_feast"; stage = the confirmed target biome 1..12; normalLuck = the base
-- luck (2 | 5); targetMeters = the landing the next lift would record (must lie in `stage`);
-- context (optional, trusted) = { seen = function(creatureId) -> bool, zone = { index, id, name } }.
-- Returns the quote:
--   { id, name, stage, zone, normalLuck, targetMeters, equipped, feastEnabled, unlocked,
--     specimen = Income.disclosure (sizes, mutations, yields: 10,000 tickets each; the eight Void
--       bands, the depth factor and the minimum of the target landing, the Cosmic multiplier),
--     plain, plainPerfect       a bare manual slam (ordinary / Perfect)
--     current, currentPerfect   the player's loadout right now (equipped bait, Feast when it applies)
--     selected, selectedPerfect with the quoted bait (or, for "royal_feast", the current bait with Feast)
--     auto, boosted             what an AUTO lift (base luck) and a paid 100x slam (100) roll in
--     bait:  price, permanent = true, bonus, unlockStage, unlockMeters, owned
--     feast: passId, hasAccess, robux, configured, withoutFeast, withoutFeastPerfect }
-- Every pool is the LuckyOdds pool that a catch is really rolled in: `outcomes` = six equally
-- likely species, `rarity.outcomes` = six weighted rarities, exact integer weights; MarketRoute adds
-- `variants.outcomes` (the 36 pairs). nil, reason: "Invalid" | "Unavailable" (policy) | "Refresh" |
-- "Unconfigured" | "DisableFeast".
function Service:Quote(player, id, profile, stage, normalLuck, targetMeters, context)
	local item, offer = foods[id], id == self.feast.id
	if not (offer or item) or not isStage(stage) or type(profile) ~= "table"
		or (normalLuck ~= Odds.BASE and normalLuck ~= Odds.AURORA) then
		return nil, "Invalid"
	end
	if not self:Eligible(player) then
		return nil, "Unavailable"
	end
	if targetMeters ~= nil then
		local ok, zone = pcall(Pools.at, targetMeters)
		if not ok or stage ~= zone then
			return nil, "Refresh"
		end
	end
	local b = snapshot(profile)
	if not validSelection(b) then
		return nil, "Refresh"
	end
	local enabled = b.feast == true
	local owner, why
	if offer or enabled then
		owner, why = access(self, player)
		if owner == nil and (offer or self:Configured()) then
			return nil, why
		end
		if enabled and owner == false then
			return nil, "DisableFeast"
		end
		enabled = enabled and owner == true -- (a preference without a confirmed pass applies nothing)
	end
	local seen = type(context) == "table" and type(context.seen) == "function" and context.seen or nil
	local current = foods[b.equipped]
	local selected = if offer then current else item
	local function decorate(p)
		if seen then
			for _, row in ipairs(p.outcomes) do
				row.seen = seen(row.id) == true
			end
		end
		p.rarePlus = Odds.RarePlus(p)
		return p
	end
	local function pool(food, usePass, perfect)
		return decorate(Odds.Bait(stage, normalLuck, food and food.bonus or 0, perfect, usePass))
	end
	-- Each pool uses the landing biome's species draw (six or nine) and its own weighted rarity draw.
	local q = {
		specimen = Specimen.disclosure(profile.cosmicStage, stage, targetMeters),
		id = id, name = offer and self.feast.name or item.name,
		stage = stage, normalLuck = normalLuck, equipped = b.equipped,
		zone = type(context) == "table" and context.zone or nil, targetMeters = targetMeters,
		feastEnabled = enabled, unlocked = offer or b.owned[id] == true or unlocked(profile, item),
		plain = pool(nil, false, false), plainPerfect = pool(nil, false, true),
		current = pool(current, enabled, false), currentPerfect = pool(current, enabled, true),
		selected = pool(selected, offer or enabled, false),
		selectedPerfect = pool(selected, offer or enabled, true),
		-- the routes without a bait bonus: an AUTO lift (the base alone) and a paid 100x slam (exactly 100)
		auto = decorate(Odds.Slam(stage, normalLuck, false, false)),
		boosted = decorate(Odds.Slam(stage, normalLuck, false, true)),
	}
	if offer then
		q.passId, q.hasAccess = self.feast.passId, owner == true
		q.robux, q.configured = self.feast.targetRobux, self:Configured() == true
		q.withoutFeast = pool(current, false, false)
		q.withoutFeastPerfect = pool(current, false, true)
	else
		q.price, q.permanent, q.bonus = item.price, true, item.bonus
		q.unlockStage, q.unlockMeters = item.stage, item.depth
		q.owned = b.owned[item.id] == true
	end
	return q
end

-- Called under the host game's per-player serialisation. The transform never yields. Returns the
-- saved bag, or nil and why: the transform's own reason, "Reconcile" (the write may have landed)
-- or "Rejected".
local function save(self, player, kind, serial, transform)
	local declined = nil
	local ok, saved, why = pcall(self.api.atomic, player.UserId, function(p)
		declined = nil
		if not present(self, player) then
			declined = "Unavailable"
			return nil
		end
		local out, reason = transform(p, bag(p))
		if out == nil then
			declined = reason or "Rejected"
		end
		return out
	end, { kind = kind, serial = serial })
	if not ok then
		return nil, "Reconcile"
	end
	if type(saved) ~= "table" or type(saved.bait) ~= "table" then
		if why == "SaveFailed" or why == "Error" then
			return nil, "Reconcile"
		end
		return nil, declined or "Rejected"
	end
	return saved.bait
end

-- A single tap invokes Buy. The server issues a durable serial (the last committed purchase + 1,
-- under the player lock: MarketRoute) and the displayed catalog entry, shop access and timing are
-- validated through canShop in this draft. ONE transaction: the exact price is debited, the bait is
-- owned for good and equipped. The same serial again returns the saved purchase (nothing happens
-- twice); a Buy of an owned bait costs "0" and equips it. Use Equip for later switches.
-- Returns lastPurchase = { serial, id, permanent = true, alreadyOwned, cost } or nil, reason.
function Service:Buy(player, id, serial)
	local item = foods[id]
	if not item or not integer(serial) or serial == 0 then
		return nil, "Invalid"
	end
	if not self:Eligible(player) then
		return nil, "Unavailable"
	end
	local b, reason = save(self, player, "buy", serial, function(p, inventory)
		local last = inventory.lastPurchase
		if type(last) == "table" and integer(last.serial) and serial <= last.serial then
			if serial == last.serial and id == last.id then
				return p
			end
			return nil, "Stale"
		end
		local owned = inventory.owned[id] == true
		if not owned then
			if not unlocked(p, item) then
				return nil, "Locked"
			end
			if not Cash.valid(p.coins) then
				return nil, "Invalid"
			end
			if Cash.compare(p.coins, item.price) < 0 then
				return nil, "NotEnoughCoins"
			end
		end
		if self.api.canShop(p, id, serial, item.price) ~= true then
			return nil, "Stale"
		end
		if not owned then
			p.coins = Cash.sub(p.coins, item.price)
			inventory.owned[id] = true
		end
		inventory.equipped = id
		inventory.lastPurchase = { serial = serial, id = id, permanent = true,
			alreadyOwned = owned, cost = if owned then "0" else item.price }
		return p
	end)
	if not b then
		return nil, reason
	end
	local last = b.lastPurchase
	if type(last) ~= "table" or last.serial ~= serial or last.id ~= id then
		return nil, "Rejected"
	end
	return last
end

-- Free: change the selection to an owned bait (id) or clear it (nil). Clearing always works.
function Service:Equip(player, id)
	local item = foods[id]
	if id ~= nil and not item then
		return false, "Invalid"
	end
	if not present(self, player) or (item and not self:Eligible(player)) then
		return false, "Unavailable"
	end
	local b, reason = save(self, player, "equip", nil, function(p, inventory)
		if self.api.canEquip and self.api.canEquip(p) ~= true then
			return nil, "Busy"
		end
		if item and inventory.owned[id] ~= true then
			return nil, "NotOwned"
		end
		inventory.equipped = id
		return p
	end)
	return b ~= nil, reason
end

-- This is only a user preference: it never proves ownership. Entitlement is tested again on every
-- boosted catch. Turning it off always works.
function Service:SetFeast(player, enabled)
	if type(enabled) ~= "boolean" then
		return false, "Invalid"
	end
	if not present(self, player) then
		return false, "Unavailable"
	end
	if enabled then
		local allowed, why = self:FeastAccess(player)
		if allowed ~= true then
			return false, why or "NotOwned"
		end
	end
	local b, reason = save(self, player, "feast", nil, function(p, inventory)
		if self.api.canEquip and self.api.canEquip(p) ~= true then
			return nil, "Busy"
		end
		inventory.feast = enabled
		return p
	end)
	return b ~= nil, reason
end

-- This entry point accepts a single MANUAL catch with cash bait, Feast or both. Free (bare), AUTO,
-- 100x and pearl actions stay on their original exclusive routes. The catch is resolved by
-- CatchMath.forBaitService from the accepted attempt and its private seed (a retry of the same
-- serial replays the saved result: no second roll, no second reward) and written with `lastSlam`
-- in ONE transaction. NOTHING of the bait is consumed, cleared or changed. Returns the saved copy.
function Service:CommitBait(player, serial)
	if not integer(serial) or serial == 0 then
		return nil, "Invalid"
	end
	if not self:Eligible(player) then
		return nil, "Unavailable"
	end
	-- An unconfigured / unavailable pass must not block ordinary cash bait.
	-- A requested pass effect can only commit when this check returned true.
	local active = access(self, player)
	-- The game's attempt carries its private rollSeed (fixed at Begin). For an attempt without one
	-- hold one seed per player through retries of the same serial.
	local fallback = self.fallback[player]
	if not fallback or fallback.serial ~= serial then
		fallback = { serial = serial, seed = self.rng:NextInteger(1, 2147483646) }
		self.fallback[player] = fallback
	end
	local b, reason = save(self, player, "commit", serial, function(p, inventory)
		local last = inventory.lastSlam
		if type(last) == "table" and integer(last.serial) and serial <= last.serial then
			if serial == last.serial then
				return p
			end
			return nil, "Stale"
		end
		local a = self.api.acceptedAttempt(p, serial)
		local base = p.aurora == true and Odds.AURORA or Odds.BASE
		if not a or a.serial ~= serial or a.manual ~= true or a.auto ~= false
			or a.useCharge ~= false or type(a.perfect) ~= "boolean" or (a.stage ~= nil and not isStage(a.stage))
			or a.normalLuck ~= base or type(a.feast) ~= "boolean"
			or (a.feast and (inventory.feast ~= true or active ~= true))
			or a.baitId ~= inventory.equipped or not validSelection(inventory)
			or (not a.baitId and not a.feast) then
			return nil, a and a.feast and active ~= true and "Unavailable" or "Rejected"
		end
		local item = foods[a.baitId]
		local seed = if a.rollSeed == nil then fallback.seed else a.rollSeed
		-- Reject inconsistent landing data before awarding a catch.
		local ok, result = pcall(Catch.forBaitService, a, item and item.bonus or 0, seed, a.specimenUid, self.random)
		if not ok then
			return nil, "Rejected"
		end
		if a.stage == nil then
			a = table.clone(a)
			a.stage = result.stage
		end
		result.serial = serial -- (the kit's name of the attempt serial; the copy keeps it as catchSerial)
		result.base, result.perfect, result.depth = a.normalLuck, a.perfect, a.depth
		result.luck = result.multiplier
		if self.api.applyCatch(p, a, table.clone(result)) ~= true then
			return nil, "Rejected"
		end
		-- A slam never consumes, clears or changes an equipped bait.
		inventory.lastSlam = result
		if not integer(inventory.slamSerial) or inventory.slamSerial < serial then
			inventory.slamSerial = serial
		end
		return p
	end)
	if not b then
		return nil, reason
	end
	local last = b.lastSlam
	if type(last) ~= "table" or last.serial ~= serial then
		return nil, "Rejected"
	end
	return last
end

return Service
