--!nonstrict
-- LIFT THE OCEAN! / BaitService (server). From the owner's Bait-Market kit (Server/BaitService.luau).
-- Server-only module. Requiring it registers no events and no purchases. The session lock, the
-- persistence and the remotes are the game's (LiftService binds this with an adapter).
--
-- Adapter (the kit's Server.md), all plain functions; a transform never yields:
--   atomic(userId, transform, info) -> saved profile | nil, reason   isolated draft with settled earnings,
--        committed only on success; `info` = { kind = "buy" | "equip" | "feast" | "commit", serial }
--   canShop(draft, id, serial, price) -> true   only for the server-issued, confirmed offer being bought
--   acceptedAttempt(draft, serial) -> attempt   only for the active, committable attempt: a manual
--        slam (manual = true, auto = false) or, since phase 16, an AUTO lift with food (manual =
--        false, auto = true, perfect = false, feast = false, baitId = the equipped food)
--   applyCatch(draft, attempt, result) -> true  the catch and its landing, on the draft
--   canEquip(draft) -> true (optional)          no lift in flight
--   feastOverride(player) -> bool | nil (optional, Studio preview only)
--
-- Changed from the kit file (the logic is the kit's):
--   * the profile is the game's: `coins` (digit string), `bestLanded` (highest confirmed whole-metre
--     landing), `bait = { stock, equipped, feast, purchaseSerial, slamSerial, lastPurchase, lastSlam }`,
--     `aurora` (base luck 5 instead of 2);
--   * LuckyOdds / BigCash are the game's single copies; a catch is rolled with one uniform U drawn
--     outside the retryable transaction (Odds.Roll), in the pool Odds.Bait builds: the same pool
--     every quoted percentage is read from;
--   * Quote(id, profile, context) never yields: the caller supplies the eligibility and ownership
--     it just checked (Eligible / Owns), the confirmed target zone and the base luck. A player who
--     is not eligible still gets a quote (eligible = false: nothing can be bought or used);
--   * a refusal says why ("Locked", "NotEnoughCoins", "Stale", "NotOwned", "Busy"); "Reconcile" =
--     the write may have landed: ask again with the SAME serial, never with a new one;
--   * Feast applies only while the saved preference is on AND ownership is confirmed; a manual
--     attempt that was begun without Feast (ownership unknown) simply has none;
--   * the pass id comes from RoyalFeast (0 = not on sale); tests hand in their own table.
--   * (phase 12, the Ocean-Economy kit's BaitService.patch, kit path 4) ONE earnings roll per fish.
--     The game rolls size and mutation once per attempt and draws one yield ticket; the accepted
--     attempt CARRIES them: a.size, a.mutation, a.yieldTicket (1..10000), a.specimenUid (the
--     profile's next integer uid), a.startStrength and a.landedMeters (the depth this lift used).
--     Nothing is rolled a second time here: the picked creature is stamped through Cash.stampNew
--     (Income.stampNew, deterministic for a ticket, so a retried transform gives the same record) with
--     its landing validated by Cash.catchMeters (Strength.landing, inside the creature's biome, else
--     nil). The result / lastSlam carries uid, size, mutation, yieldPct, catchMeters and applyCatch
--     must persist exactly them. An attempt without them is refused ("Rejected"): nothing is spent.
--   * a quote also carries `specimen` (Cash.disclosure = Income.disclosure: the size, mutation and
--     yield tables, the Void bands, the owner's Cosmic multiplier and the depth factor of the
--     landing the next lift would record: context.cosmicStage, context.targetMeters).
--   * (phase 16, the owner's decision "AUTO uses my bait") an AUTO lift with a stocked food on the
--     chain is committed HERE too, exactly like a manual baited slam (same serial, same single
--     transaction with the one-portion debit, same replay of a saved serial, the fifth portion
--     clears the selection), at L = base + food bonus: never the Perfect x1.5 and never Royal
--     Feast (an AUTO attempt that claims either, or has no food, is refused: nothing is spent).
--     The saved result carries `auto = true` (a manual slam's result has no such field: its
--     record is unchanged). A quote also carries what an AUTO lift gets:
--     pools.auto (the food on the chain), pools.selectedAuto (the quoted food), luck.auto,
--     luck.selectedAuto.
local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Odds = require(Ocean:WaitForChild("LuckyOdds"))
local Cash = require(Ocean:WaitForChild("BigCash"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local Specimen = require(Ocean:WaitForChild("Cash")) -- the cash adapter: the kit's Income behind this game's creature ids
local Catalog = require(script.Parent.BaitCatalog)
local Feast = require(script.Parent.RoyalFeast)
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
	assert(item.stage == index and item.uses == 5 and integer(item.depth))
	assert(Cash.valid(item.price) and item.price ~= "0")
	assert(integer(item.bonus) and item.bonus >= 1 and item.bonus <= 22)
	foods[item.id] = item
end
assert(#Catalog == 12 and Feast.multiplier == Odds.FEAST)
Service.catalog = Catalog
Service.foods = foods

local function unlocked(profile, item)
	local best = profile.bestLanded
	return type(best) == "number" and best == best and best >= item.depth
end
local function fresh()
	return { stock = {}, feast = false, purchaseSerial = 0, slamSerial = 0 }
end
local function bag(p)
	if p.bait == nil then
		p.bait = fresh()
	end
	assert(type(p.bait) == "table" and type(p.bait.stock) == "table", "Invalid inventory")
	return p.bait
end
local function validSelection(p, b)
	if b.equipped == nil then
		return true
	end
	local item = foods[b.equipped]
	local count = b.stock[item and item.id or ""]
	return item ~= nil and unlocked(p, item) and integer(count) and count > 0
end
Service.unlocked = unlocked
Service.validSelection = validSelection

-- options (tests): { feast = a RoyalFeast-shaped table, players, policy, marketplace, rng }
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
	}, Service)
end
local function present(self, player)
	return player and self.players:GetPlayerByUserId(player.UserId) == player
end

-- The Lucky Shop sells cash for Robux: both the cash food and the pass are paid-odds items.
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

-- The quote of a food or of "royal_feast" for a trusted profile. Never yields.
-- context = { stage (the confirmed target zone 1..12), zone = { index, id, name }, base (2 | 5),
--   eligible (the policy answer just checked), feastOwned (true | false | nil), seen = function(creatureId) -> bool }
function Service:Quote(id, profile, context)
	local item, offer = foods[id], id == self.feast.id
	if not (offer or item) or type(profile) ~= "table" or type(context) ~= "table" or not isStage(context.stage)
		or (context.base ~= Odds.BASE and context.base ~= Odds.AURORA) then
		return nil, "Invalid"
	end
	local b = profile.bait or fresh()
	if type(b.stock) ~= "table" then
		return nil, "Refresh"
	end
	local eligible = context.eligible == true
	local owned = context.feastOwned == true
	local enabled = eligible and owned and b.feast == true -- Feast as the next manual slam applies it
	local current = nil -- the food the next manual slam uses
	if eligible and b.equipped ~= nil and validSelection(profile, b) then
		current = foods[b.equipped]
	end
	local selected = offer and current or item
	local seen = type(context.seen) == "function" and context.seen or function()
		return false
	end
	local function pool(food, usePass, perfect)
		local p = Odds.Bait(context.stage, context.base, food and food.bonus or 0, perfect, usePass)
		local rows = {}
		for i, row in ipairs(p.outcomes) do
			rows[i] = {
				id = row.id, name = row.name, tier = row.tier, tierIndex = row.tierIndex,
				weight = row.weight, percent = row.percent, seen = seen(row.id) == true,
			}
		end
		return { multiplier = p.multiplier, rarePlus = Odds.RarePlus(p), total = p.total, outcomes = rows }
	end
	local pools = {
		plain = pool(nil, false, false), plainPerfect = pool(nil, false, true),
		current = pool(current, enabled, false), currentPerfect = pool(current, enabled, true),
		selected = pool(selected, offer or enabled, false),
		selectedPerfect = pool(selected, offer or enabled, true),
		-- (phase 16) what an AUTO lift rolls in: the food, never Feast, never Perfect
		auto = pool(current, false, false), selectedAuto = pool(selected, false, false),
	}
	local q = {
		id = id, kind = offer and "feast" or "bait", name = offer and self.feast.name or item.name,
		eligible = eligible, stage = context.stage, zone = context.zone, base = context.base,
		equipped = current and current.id or nil, feastOn = enabled,
		unlocked = offer or unlocked(profile, item), needDepth = offer and 0 or item.depth,
		luck = { current = pools.current.multiplier, selected = pools.selected.multiplier,
			auto = pools.auto.multiplier, selectedAuto = pools.selectedAuto.multiplier },
		pools = pools, variants = CatchMath.variantTable(),
		specimen = Specimen.disclosure(context.cosmicStage, context.stage, context.targetMeters),
	}
	if offer then
		q.robux, q.configured, q.owned = self.feast.targetRobux, self:Configured(), owned
		q.on = b.feast == true
		pools.withoutFeast = pool(current, false, false)
		pools.withoutFeastPerfect = pool(current, false, true)
	else
		q.price, q.uses, q.bonus, q.index = item.price, item.uses, item.bonus, item.index
		q.stock = integer(b.stock[item.id]) and b.stock[item.id] or 0
	end
	return q
end

-- Called under the game's per-player serialisation. The transform never yields. Returns the saved
-- bag, or nil and why: the transform's own reason, "Reconcile" (the write may have landed) or "Rejected".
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

-- One pack with the server's durable serial for the exact offer shown and confirmed: exact debit,
-- +5 portions, equipped when the chain is empty. The same serial again returns the saved purchase.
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
		local count = inventory.stock[id] or 0
		if not unlocked(p, item) then
			return nil, "Locked"
		end
		if not integer(count) or not integer(count + item.uses) or not Cash.valid(p.coins) then
			return nil, "Invalid"
		end
		if Cash.compare(p.coins, item.price) < 0 then
			return nil, "NotEnoughCoins"
		end
		if self.api.canShop(p, id, serial, item.price) ~= true then
			return nil, "Stale"
		end
		p.coins = Cash.sub(p.coins, item.price)
		inventory.stock[id] = count + item.uses
		local loaded = inventory.equipped == nil or not validSelection(p, inventory)
		if loaded then
			inventory.equipped = id -- an empty chain takes the new food; otherwise it goes to the bag
		end
		inventory.lastPurchase = { serial = serial, id = id, units = item.uses, cost = item.price, equipped = loaded, stock = count + item.uses }
		if not integer(inventory.purchaseSerial) or inventory.purchaseSerial < serial then
			inventory.purchaseSerial = serial
		end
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

-- Free: change the selection (id) or clear it (nil). Clearing always works.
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
		if item then
			if not unlocked(p, item) then
				return nil, "Locked"
			end
			local count = inventory.stock[id]
			if not integer(count) or count == 0 then
				return nil, "NotOwned"
			end
		end
		inventory.equipped = id
		return p
	end)
	return b ~= nil, reason
end

-- Only a saved preference: it never proves ownership. Turning it off always works.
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

-- One manual catch with cash food, Feast or both, or (phase 16) one AUTO catch with cash food: the
-- catch and (with food) its one-portion debit in ONE transaction. Bare and 100x lifts never come
-- here. The same serial again returns the saved result (no second roll, debit or reward); the
-- fifth portion clears the selection.
function Service:CommitBait(player, serial)
	if not integer(serial) or serial == 0 then
		return nil, "Invalid"
	end
	if not self:Eligible(player) then
		return nil, "Unavailable"
	end
	-- An unconfigured / unavailable pass must not block ordinary cash food.
	-- A requested pass effect can only commit when this check returned true.
	local active = access(self, player)
	-- never roll inside a retry callback: one uniform U in (0,1) for this attempt, drawn here
	local U = self.rng:NextNumber()
	if type(U) ~= "number" or U ~= U or U <= 0 then
		U = 1e-12
	elseif U >= 1 then
		U = 1 - 1e-12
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
		-- a manual slam, or an AUTO lift with food: no Perfect, no Feast, never without food
		local manual = a ~= nil and a.manual == true and a.auto == false
		local auto = a ~= nil and a.manual == false and a.auto == true
			and a.perfect == false and a.feast == false and a.baitId ~= nil
		if not a or a.serial ~= serial or not (manual or auto)
			or a.useCharge ~= false or type(a.perfect) ~= "boolean" or not isStage(a.stage)
			or a.normalLuck ~= base or type(a.feast) ~= "boolean"
			or (a.feast and (inventory.feast ~= true or active ~= true))
			or a.baitId ~= inventory.equipped or not validSelection(p, inventory)
			or (not a.baitId and not a.feast) then
			return nil, a and a.feast and active ~= true and "Unavailable" or "Rejected"
		end
		local item = foods[a.baitId]
		local pool = Odds.Bait(a.stage, a.normalLuck, item and item.bonus or 0, a.perfect, a.feast)
		local pick = a.forced or Odds.Roll(pool, U) -- (`forced`: the Studio preview's "species" only)
		-- (phase 12) the specimen: the attempt carries its size, mutation and yield ticket (rolled once
		-- by the game, outside this retryable transform); stamped once, with its validated landing
		if not table.find(Specimen.sizes, a.size) or not table.find(Specimen.mutations, a.mutation)
			or not integer(a.specimenUid) or a.specimenUid < 1 then
			return nil, "Rejected"
		end
		local meters = Specimen.catchMeters(pick.id, a.startStrength, a.landedMeters)
		local stamped, yieldPct = pcall(Specimen.stampNew, pick.id, a.specimenUid, a.size, a.mutation, meters, a.yieldTicket)
		if not stamped then
			return nil, "Rejected"
		end
		local result = {
			serial = serial, stage = a.stage, id = pick.id, tier = pick.tier, tierIndex = pick.tierIndex,
			percent = pick.percent, multiplier = pool.multiplier, luck = pool.multiplier, base = a.normalLuck,
			baitId = a.baitId, feast = a.feast, perfect = a.perfect, depth = a.depth, paidDerived = true,
			auto = auto or nil, -- (phase 16) true for an AUTO lift that used its food; a manual slam's record is exactly as before
			uid = a.specimenUid, size = a.size, mutation = a.mutation, yieldPct = yieldPct, catchMeters = meters,
		}
		if item then
			result.unitsAfter = inventory.stock[item.id] - 1
		end
		if self.api.applyCatch(p, a, table.clone(result)) ~= true then
			return nil, "Rejected"
		end
		if item then
			inventory.stock[item.id] = result.unitsAfter
			if result.unitsAfter == 0 then
				inventory.equipped = nil
			end
		end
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
