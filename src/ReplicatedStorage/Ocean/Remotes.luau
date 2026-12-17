--!nonstrict
-- LIFT THE OCEAN! / remote registry. The server creates the events once, clients wait for them.
-- Usage: local Remotes = require(ReplicatedStorage.Ocean.Remotes); Remotes.get("Begin")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.names = {
	"Begin", -- C->S (seq) | (seq, { boosted = true }): a paid 100x Luck Slam | (seq, { auto = true }): an AUTO lift
	"Release", -- C->S (seq, heldMs)
	"Cancel", -- C->S (seq)
	"Result", -- S->C (result table)
	"Decision", -- C->S (catchId, choice, slotIndex): "Dock" slot | "Swap" slot | "Release" | "Carry" (keep it
	-- pending and walk it to the aquarium: Notice "Carrying") | "Replace" slot (sell the creature in
	-- that slot and dock the catch there, one step; an optional 4th argument = that creature's uid)
	"Train", -- C->S (seq): RETIRED (phase 8). Kept so an old client does not error; it grants nothing.
	-- Training is hold-to-train through the `GymAction` event (see Remotes.gym below).
	"Pin", -- C->S (slotIndex, pinned)
	"Sync", -- C->S () ask for a fresh snapshot
	"Snapshot", -- S->C (snapshot table)
	"Notice", -- S->C (kind, payload) small one-way presentation hints: "Trained" | "LevelUp" (a new slam
	-- bar) | "GymLevel" (a higher training level) | "Bought" | "Equipped" | "Zone" | "Docked" | "Swapped" |
	-- "Released" | "Carrying" | "Sold" | "Denied" | "Granted" | "SaveWarning"
	"Shop", -- C->S (action, value): "buyTrail" id | "equipTrail" id or nil | "equipMini" miniId or nil |
	-- "offer" key | "prompt" key (key "feast" = the Royal Feast pass) | "buyCosmic" (no value: the next
	-- Cosmic rank) | "buyAurora" (the Aurora Pearl, once) |
	-- "baitQuote" / "baitBuy" / "baitEquip" / "feastSet" (the old Bait Shop, RETIRED in phase 17: the
	-- ONE bait shop path is the RemoteFunction `Market` below) and "buyBait" / "equipBait" /
	-- "buyStation" / "buyRig" / "buyChain": GONE, always Denied "Gone", never a purchase
	"ShopOffer", -- S->C (key, offer | nil): the answer to Shop "offer"
	"BaitOffer", -- S->C (id, nil): RETIRED (phase 17). Kept so an old client does not error; a stale
	-- Shop "baitQuote" is answered with Denied "Gone" and BaitOffer(id, nil)
	"Zone", -- C->S ("set", zoneIndex | nil): fish an earlier unlocked zone; nil = the deepest again
	"Tank", -- C->S ("sell", { slot = n, uid = uid }): sell the creature in a tank slot (phase 10; Notice
	-- "Sold" then a Snapshot, or Notice "Denied")
	"Showcase", -- C->S (phase 22) ("feature", uid | nil): the tank copy that swims nearest the viewing area |
	-- ("favourite", key | nil): the record on the plot plaque ("largest" | "richest" | "deepest" |
	-- "firstSecret" | "biomes"). Answered with a Snapshot and Notice "Featured" / "Favourite" (or "Denied")
}
-- created only in Studio; absent on live servers
-- C->S (action, value, extra): "species" id, { size, mutation } or nil | "strength" n | "coins" number or
-- digit string | "station" n (own pull-up bar 1..20) | "gymLevel" n (shown training level, xp 0) |
-- "cosmic" n | "reset" | "receipt" key | "pass" key, bool | "eligible" bool or nil | "charges" n
-- | "feastOwned" bool or nil | "landed" metres | "stock" { id, n } | "aurora" bool
-- | "fill" species id or nil, { size, mutation } or nil (every empty tank slot gets that creature)
-- | "carryTimeout" seconds or nil (this server's carry deadline, for testing; nil = the configured one)
-- ("chain" is ignored: there is no chain to own)
-- (phase 17) "species" id, { size, mutation, tier = a rarity name or 1..6 } | "stock" { id, n }: own
-- (n > 0) or no longer own (n = 0) a permanent bait
Remotes.studioNames = { "Preview" }

-- RemoteFunctions (phase 17). `Market`: THE bait shop (the owner's Bait-and-Fish kit), bound once by
-- LiftService through MarketRoute.
--   C->S InvokeServer(op, id, displayedPrice) -> state | quote | nil, reason
--     "read" | "buy", id, the displayed price (digit string) | "equip", id | "setFeast", bool |
--     "details", id or "royal_feast"
Remotes.functionNames = { "Market" }

local FOLDER = "Net"

local function folder()
	local ocean = ReplicatedStorage:WaitForChild("Ocean")
	if RunService:IsServer() then
		local f = ocean:FindFirstChild(FOLDER)
		if not f then
			f = Instance.new("Folder")
			f.Name = FOLDER
			f.Parent = ocean
		end
		return f
	end
	return ocean:WaitForChild(FOLDER)
end

-- The gym's RemoteEvent (the owner's Gym-Fix kit): `GymAction`, directly under ReplicatedStorage,
-- where the kit's UI waits for it. The server creates it (once); a client waits for it.
--   C->S (verb, token): "Sync" | "Start" | "Stop" | "Quote" | "Cancel" | "Buy", token (only Buy
--        carries the server's quote token)
--   S->C (state): { barId, barName, xp, level, needed, strength, reach, strengthGain, xpGain,
--        cashLabel, active, nextName, nextCostLabel, affordable, message, quote, purchased }
Remotes.gymName = "GymAction"
function Remotes.gym()
	local event = ReplicatedStorage:FindFirstChild(Remotes.gymName)
	if RunService:IsServer() then
		if not (event and event:IsA("RemoteEvent")) then
			event = Instance.new("RemoteEvent")
			event.Name = Remotes.gymName
			event.Parent = ReplicatedStorage
		end
		return event
	end
	return ReplicatedStorage:WaitForChild(Remotes.gymName, 10)
end

-- server only, safe to call repeatedly
function Remotes.setup()
	assert(RunService:IsServer(), "Remotes.setup is server only")
	local f = folder()
	local function ensure(name)
		if not f:FindFirstChild(name) then
			local ev = Instance.new("RemoteEvent")
			ev.Name = name
			ev.Parent = f
		end
	end
	for _, name in ipairs(Remotes.names) do
		ensure(name)
	end
	for _, name in ipairs(Remotes.functionNames) do
		if not f:FindFirstChild(name) then
			local fn = Instance.new("RemoteFunction")
			fn.Name = name
			fn.Parent = f
		end
	end
	if RunService:IsStudio() then
		for _, name in ipairs(Remotes.studioNames) do
			ensure(name)
		end
	end
	Remotes.gym() -- the gym's own event, directly under ReplicatedStorage
	f:SetAttribute("Ready", true)
	return f
end

function Remotes.get(name)
	local f = folder()
	if RunService:IsServer() then
		return f:FindFirstChild(name)
	end
	return f:WaitForChild(name, 10)
end

-- returns nil when the event does not exist (e.g. Preview on a live server)
function Remotes.find(name)
	return folder():FindFirstChild(name)
end

return Remotes
