--!nonstrict
-- LIFT THE OCEAN! / LuckyShopServer. From the owner's Lucky Shop kit (Server/LuckyShopServer.luau).
-- ModuleScript for ServerScriptService. Requiring it registers no events or purchases.
-- See the kit's Server.md for the durable transaction contract and receipt routing.
--
-- Changed from the kit file:
--   * LuckyOdds is the shared module in ReplicatedStorage.Ocean (roster = this game's creature ids);
--   * Server.new(adapter, products) takes an optional product catalogue (the tests pass their own,
--     the game uses LuckyProducts), kept on the object as `self.products`;
--   * luck is depth-driven (owner decision): `normalLuck` is any number >= 1 (bait x tide x depth
--     luck) and a paid slam MULTIPLIES it by 100 (capped at 100000) instead of replacing it. The
--     accepted attempt therefore carries `normalLuck` (and `depth`), the catch is rolled with one
--     uniform U drawn outside the transaction (Odds.Roll), and the saved result also holds
--     `luck` (the boosted luck used), `tierIndex`, `percent` and `depth`.
--   Everything else (eligibility failing closed, idempotent receipts saved with the grant, one
--   charge per confirmed manual attempt, serial replay) is the kit's logic, untouched.
local Odds = require(game:GetService("ReplicatedStorage"):WaitForChild("Ocean"):WaitForChild("LuckyOdds"))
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

-- stage and normalLuck (bait x tide x depth luck) are server snapshots. Recheck eligibility before prompting.
function Server:Offer(player, key, stage, normalLuck)
	local p = self.products[key]
	if not p or self.index[p.id] ~= key or not self:Eligible(player) then
		return nil
	end
	local offer = { productId = p.id, count = p.count, kind = p.kind }
	if p.kind == "pearl" then
		offer.perOpen = Odds.Pearl()
	else
		offer.stage = stage
		offer.regular = Odds.Slam(stage, normalLuck, false, false)
		offer.perfect = Odds.Slam(stage, normalLuck, true, false)
		offer.boosted = Odds.Slam(stage, normalLuck, false, true)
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
	-- Never roll inside a retry callback: one uniform U in (0,1) for this attempt, drawn here.
	local U = self.rng:NextNumber()
	if type(U) ~= "number" or U ~= U or U <= 0 then
		U = 1e-12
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
		-- the lift's own luck (bait x tide x depth luck, resolved by the game on this draft) x 100
		local normalLuck = attempt.normalLuck
		if type(normalLuck) ~= "number" or normalLuck ~= normalLuck or normalLuck < 1 then
			return nil
		end
		local pool = Odds.Slam(attempt.stage, normalLuck, false, true)
		local pick = Odds.Roll(pool, U)
		local result = {
			serial = serial,
			stage = attempt.stage,
			id = pick.id,
			tier = pick.tier,
			tierIndex = pick.tierIndex,
			multiplier = Odds.BOOST, -- 100: what the charge multiplies the lift's luck by
			luck = pool.multiplier, -- the boosted luck this catch was rolled with
			percent = pick.percent, -- the exact chance of this rarity in that roll
			depth = attempt.depth,
			chargesAfter = b.charges - 1,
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
