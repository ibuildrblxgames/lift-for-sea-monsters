--!nonstrict
-- LIFT THE OCEAN! / LuckyShopServer. From the owner's Lucky Shop kit (Server/LuckyShopServer.luau).
-- ModuleScript for ServerScriptService. Requiring it registers no events or purchases.
-- See the kit's Server.md for the durable transaction contract and receipt routing.
--
-- Changed from the kit file:
--   * LuckyOdds is the shared module in ReplicatedStorage.Ocean (roster = this game's creature ids);
--   * Server.new(adapter, products) takes an optional product catalogue (the tests pass their own,
--     the game uses LuckyProducts), kept on the object as `self.products`;
--   * (phase 9, the Bait-Market kit) a paid slam is EXACTLY 100: Odds.Slam(stage, normalLuck, false,
--     true) ignores `normalLuck` (any number >= 1; the game hands in the base luck), food, Feast and
--     Perfect. The catch is rolled with one uniform U drawn outside the transaction (Odds.Roll), and
--     the saved result also holds `luck` (100), `tierIndex`, `percent` and `depth`.
--   * (phase 17, the Bait-and-Fish kit) the catch of a paid slam is resolved by the ONE resolve
--     path, CatchMath.resolve(attempt) with kind "Charge" (six equally likely species of the
--     confirmed landing, then the rarity at L = 100, then the kit's size / mutation / earnings
--     tickets), from the attempt's private seed, inside the transaction that debits the charge: a
--     retry replays the same copy. The saved result holds that copy under `catch`. The Cosmic
--     Pearl (mini buddies) is separate and unchanged. An offer's three pools are the pools the
--     next manual slam (ordinary / Perfect: with the equipped bait and Feast) and a paid slam are
--     really rolled in, each with its 36 species x rarity `variants`.
--   Everything else (eligibility failing closed, idempotent receipts saved with the grant, one
--   charge per confirmed manual attempt, serial replay) is the kit's logic, untouched.
local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Odds = require(Ocean:WaitForChild("LuckyOdds"))
local Catch = require(Ocean:WaitForChild("CatchMath"))
local Products = require(script.Parent.LuckyProducts)
local grants = Enum.ProductPurchaseDecision
local Server = {}
Server.__index = Server

local function integer(n)
	return type(n) == "number" and n >= 0 and n < 2 ^ 53 and n % 1 == 0
end

local function buckets(profile)
	if profile.LuckyShop == nil then
		profile.LuckyShop = { charges = 0, minis = {}, receipts = {} }
	end
	local b = profile.LuckyShop
	assert(integer(b.charges) and type(b.minis) == "table" and type(b.receipts) == "table", "Invalid shop data")
	return b
end

function Server.new(adapter, products)
	assert(game:GetService("RunService"):IsServer(), "LuckyShop requires the server")
	for _, name in ipairs({ "atomic", "acceptedAttempt", "applyCatch" }) do
		assert(type(adapter[name]) == "function", "Missing profile adapter method " .. name)
	end
	products = products or Products
	local index = {}
	for key, spec in pairs(products) do
		assert(integer(spec.id), "Bad developer product ID for " .. key)
		if spec.id > 0 then
			assert(not index[spec.id], "Duplicate developer product ID")
			index[spec.id] = key
		end
	end
	return setmetatable({
		adapter = adapter,
		products = products,
		index = index,
		rng = Random.new(),
		random = nil, -- function(seed) -> generator: what a paid slam is resolved with (nil = Random.new; tests)
		fallback = setmetatable({}, { __mode = "k" }), -- [player] = { serial, seed }: an attempt that carries no seed of its own
		players = game:GetService("Players"),
		policy = game:GetService("PolicyService"),
	}, Server)
end

-- Fail closed on network errors, absent players and omitted policy fields.
function Server:Eligible(player)
	if not player or self.players:GetPlayerByUserId(player.UserId) ~= player then
		return false
	end
	local ok, info = pcall(self.policy.GetPolicyInfoForPlayerAsync, self.policy, player)
	return ok
		and type(info) == "table"
		and info.ArePaidRandomItemsRestricted == false
		and self.players:GetPlayerByUserId(player.UserId) == player
end

-- stage and `loadout` are server snapshots: loadout = { base = 2 | 5, bonus = the equipped bait's
-- bonus when it applies (0..22), feast = Royal Feast applies } (a number = the base alone).
-- Recheck eligibility before prompting.
function Server:Offer(player, key, stage, loadout)
	local p = self.products[key]
	if not p or self.index[p.id] ~= key or not self:Eligible(player) then
		return nil
	end
	local offer = { productId = p.id, count = p.count, kind = p.kind }
	if p.kind == "pearl" then
		offer.perOpen = Odds.Pearl()
	else
		if type(loadout) ~= "table" then
			loadout = { base = loadout }
		end
		local base, bonus, feast = loadout.base, loadout.bonus or 0, loadout.feast == true
		offer.stage = stage
		offer.regular = Odds.Bait(stage, base, bonus, false, feast)
		offer.perfect = Odds.Bait(stage, base, bonus, true, feast)
		offer.boosted = Odds.Slam(stage, base, false, true)
		for _, name in ipairs({ "regular", "perfect", "boosted" }) do
			offer[name].variants = Odds.Variants(offer[name])
		end
	end
	return offer
end

-- Use the one existing ProcessReceipt callback. nil means "let the other handlers try".
-- For handled receipts only return the FIRST result to Roblox. The second is saved data.
function Server:Receipt(receipt)
	local key = self.index[receipt.ProductId]
	if not key then
		return nil
	end
	local spec = self.products[key]
	local uid, purchase = receipt.PlayerId, receipt.PurchaseId
	if not integer(uid) or uid == 0 or type(purchase) ~= "string" or #purchase == 0 then
		return grants.NotProcessedYet
	end
	local player = self.players:GetPlayerByUserId(uid)
	if not player then
		return grants.NotProcessedYet
	end
	local allowed = self:Eligible(player)
	-- Roll once for this processing attempt, outside the retryable transaction.
	local results = {}
	if allowed and spec.kind == "pearl" then
		local pool = Odds.Pearl()
		for i = 1, spec.count do
			results[i] = Odds.Pick(pool, self.rng:NextInteger(1, pool.total)).id
		end
	end
	local ok, saved = pcall(self.adapter.atomic, uid, function(profile)
		local b = buckets(profile)
		if b.receipts[purchase] then
			return profile
		end
		if not allowed or self.players:GetPlayerByUserId(uid) ~= player then
			return nil
		end
		if spec.kind == "slam" then
			assert(integer(b.charges + spec.count))
			b.charges += spec.count
		else
			for _, id in ipairs(results) do
				local count = b.minis[id] or 0
				assert(integer(count) and integer(count + 1))
				b.minis[id] = count + 1
			end
		end
		b.receipts[purchase] = { key = key, productId = spec.id, results = results }
		return profile
	end)
	if not ok or not saved or not saved.LuckyShop then
		return grants.NotProcessedYet
	end
	local record = saved.LuckyShop.receipts[purchase]
	if not record or record.productId ~= spec.id or record.key ~= key then
		return grants.NotProcessedYet
	end
	return grants.PurchaseGranted, record
end

-- Only call when the server commits a specific manual attempt. No RemoteEvent binding here.
-- serial is a durable, increasing server sequence. The latest retry returns its saved result.
function Server:CommitSlam(player, serial)
	if not integer(serial) or serial == 0 then
		return nil, "InvalidAttempt"
	end
	if not self:Eligible(player) then
		return nil, "Unavailable"
	end
	local uid = player.UserId
	-- The game's attempt carries its private rollSeed (fixed when it was approved). For an attempt
	-- without one hold one seed per player through retries of the same serial. Never roll inside
	-- the retryable transform.
	local fallback = self.fallback[player]
	if not fallback or fallback.serial ~= serial then
		fallback = { serial = serial, seed = self.rng:NextInteger(1, 2147483646) }
		self.fallback[player] = fallback
	end
	local ok, saved = pcall(self.adapter.atomic, uid, function(profile)
		local b = buckets(profile)
		if b.last then
			if serial == b.last.serial then
				return profile
			end
			if serial < b.last.serial then
				return nil
			end
		end
		if b.charges == 0 or self.players:GetPlayerByUserId(uid) ~= player then
			return nil
		end
		-- The game checks station, state, timing, active sequence and selected biome here.
		local attempt = self.adapter.acceptedAttempt(profile, serial)
		if
			not attempt
			or attempt.serial ~= serial
			or attempt.manual ~= true
			or attempt.auto ~= false
			or attempt.useCharge ~= true
		then
			return nil
		end
		-- (phase 17) THE resolve path, kind "Charge": exactly 100, whatever the loadout. The attempt
		-- carries its confirmed landing and its private seed (fixed when the attempt was approved), so
		-- a retried transform resolves the very same copy. A missing, stale or impossible landing
		-- throws: nothing is committed and the charge is kept.
		local charge = table.clone(attempt)
		charge.kind, charge.perfect = "Charge", false
		if charge.rollSeed == nil then
			charge.rollSeed = fallback.seed
		end
		if charge.specimenUid == nil then
			charge.specimenUid = profile.nextUid
		end
		local resolved, fish = pcall(Catch.resolve, charge, self.random)
		if not resolved then
			return nil
		end
		local chance = fish.variantWeight * Catch.poolSize(fish) / fish.variantTotal -- this rarity in the rolled table ((phase 20) x 6, or x 9 species with the expansion on)
		local result = {
			serial = serial,
			stage = fish.stage,
			id = fish.speciesId,
			tier = fish.tierName, -- the COPY's rolled rarity
			tierIndex = fish.tier,
			multiplier = Odds.BOOST, -- 100: the luck of a paid slam
			luck = fish.multiplier, -- the boosted luck this catch was rolled with
			percent = 100 * chance, -- the exact chance of this rarity in that roll
			depth = attempt.depth,
			chargesAfter = b.charges - 1,
			catch = fish, -- the full saved copy (rarity, landing, traits, the kit's caption)
		}
		-- Existing catch/attempt state and charge spend must be committed together.
		if self.adapter.applyCatch(profile, attempt, table.clone(result)) ~= true then
			return nil
		end
		b.charges -= 1
		b.last = result
		return profile
	end)
	if not ok then
		return nil, "StorageOrAdapterError"
	end
	local last = saved and saved.LuckyShop and saved.LuckyShop.last
	if not last or last.serial ~= serial then
		return nil, "Unconfirmed"
	end
	return last
end

return Server
