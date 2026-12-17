--!nonstrict
-- LIFT THE OCEAN! / MarketRoute (server). From the owner's Bait-and-Fish kit (Server/MarketRoute.luau,
-- phase 17). THE ONE BAIT SHOP PATH: LiftService binds the function this module returns, once, to
-- the RemoteFunction ReplicatedStorage.Ocean.Net.Market. It keeps the host's profile / session lock.
--
--   dispatch(player, op, id, displayedPrice) -> state | quote | nil, reason
--     "read"                         the public shop state
--     "buy", id, displayedPrice      ONE cash tap: buys and equips (the displayed price must be the
--                                    authoritative catalog price, else nil, "Refresh"); an owned bait
--                                    is equipped for "0"
--     "equip", id                    free switch to an owned bait
--     "setFeast", bool               the Royal Feast preference (on needs the pass, checked live)
--     "details", id | "royal_feast"  the odds quote of the separate Details view (never opened by Buy)
--   state = BaitService:ShopState + cash (the exact wallet, a digit string), detailsReady and, when
--     the pass can be prompted, passId:
--     { cash, bestLandedMeters, owned = { [id] = true }, equipped = id | nil, eligible, feastEnabled,
--       hasFeast, feastConfigured, canPromptFeast, passId?, detailsReady, items = { 12 rows } }
--   refusals: nil, "Invalid" | "Refresh" | "Unavailable" | "Locked" | "NotEnoughCoins" | "NotOwned" |
--     "Busy" | "Stale" | "Rejected" | "Reconcile" (the save may have landed: read again, never
--     retried here) | "Unconfigured" | "DisableFeast"
--
-- host (plain functions):
--   available(player, op) -> true     session, rate limit, timing (no equipment change during a slam)
--   locked(player, fn) -> ...         run fn under the player's operation lock and return its results
--   snapshot(player) -> profile       the trusted live profile, income settled (read after a commit)
--   oddsContext(player, profile) -> targetMeters, baseLuck, context   for the Details quote
--   disclosuresReady(player) -> bool  the Details path is available and accurate
--
-- Changed from the kit file: the profile fields are the game's (`coins`, `bait`); the Details quote
-- gets a third value from host.oddsContext (the trusted `context` of BaitService:Quote) and the
-- variants of the two extra pools (`auto`, `boosted`).
local Feast = require(script.Parent.RoyalFeast)
local Catalog = require(script.Parent.BaitCatalog)
local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Odds = require(Ocean:WaitForChild("LuckyOdds"))
local Pools = require(Ocean:WaitForChild("Cash")).Pools -- the kit's DepthPools (the biome of a landing)
local price = {}
for _, food in ipairs(Catalog) do
	price[food.id] = food.price
end

return function(service, host)
	for _, fn in ipairs({ "locked", "available", "snapshot", "oddsContext", "disclosuresReady" }) do
		assert(type(host[fn]) == "function", "Missing host." .. fn)
	end
	local feastId = (service.feast and service.feast.id) or Feast.id
	local function snapshot(player)
		local p = assert(host.snapshot(player))
		local state, why = service:ShopState(player, p)
		if not state then
			return nil, why
		end
		state.cash = p.coins
		state.detailsReady = host.disclosuresReady(player) == true
		if state.canPromptFeast then
			state.passId = (service.feast and service.feast.passId) or Feast.passId
		end
		return state
	end
	return function(player, op, id, displayedPrice)
		if op ~= "read" and op ~= "buy" and op ~= "equip" and op ~= "setFeast" and op ~= "details" then
			return nil, "Invalid"
		end
		if op == "buy" or op == "equip" or op == "details" then
			if type(id) ~= "string" or (not price[id] and not (op == "details" and id == feastId)) then
				return nil, "Invalid"
			end
		elseif op == "setFeast" and type(id) ~= "boolean" then
			return nil, "Invalid"
		end
		if op == "buy" and displayedPrice ~= price[id] then
			return nil, "Refresh"
		end
		-- Host checks session, rate limits and whether a slam is underway.
		if host.available(player, op) ~= true then
			return nil, "Unavailable"
		end
		return host.locked(player, function()
			if op == "read" then
				return snapshot(player)
			end
			if not (op == "setFeast" and id == false) and host.disclosuresReady(player) ~= true then
				return nil, "Unavailable"
			end
			local done, why
			if op == "details" then
				local p = assert(host.snapshot(player))
				local target, base, context = host.oddsContext(player, p)
				local okZone, zone = pcall(Pools.at, target)
				if not okZone then
					return nil, "Refresh"
				end
				local q, err = service:Quote(player, id, p, zone, base, target, context)
				if not q then
					return nil, err
				end
				for _, k in ipairs({ "plain", "current", "selected", "plainPerfect", "currentPerfect", "selectedPerfect", "withoutFeast", "withoutFeastPerfect", "auto", "boosted" }) do
					if q[k] then
						q[k].variants = Odds.Variants(q[k])
					end
				end
				return q
			elseif op == "buy" then
				local p = assert(host.snapshot(player))
				local last = type(p.bait) == "table" and p.bait.lastPurchase or nil
				local serial = if type(last) == "table" and type(last.serial) == "number" then last.serial + 1 else 1
				done, why = service:Buy(player, id, serial)
			elseif op == "equip" then
				done, why = service:Equip(player, id)
			else
				done, why = service:SetFeast(player, id)
			end
			if not done then
				return nil, why
			end
			return snapshot(player)
		end)
	end
end
