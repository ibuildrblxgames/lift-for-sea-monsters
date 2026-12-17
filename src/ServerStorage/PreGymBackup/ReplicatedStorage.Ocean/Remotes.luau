--!nonstrict
-- LIFT THE OCEAN! / remote registry. The server creates the events once, clients wait for them.
-- Usage: local Remotes = require(ReplicatedStorage.Ocean.Remotes); Remotes.get("Begin")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.names = {
	"Begin", -- C->S (seq) | (seq, { boosted = true }): the second form asks for a paid 100x Luck Slam
	"Release", -- C->S (seq, heldMs)
	"Cancel", -- C->S (seq)
	"Result", -- S->C (result table)
	"Decision", -- C->S (catchId, choice, slotIndex)
	"Train", -- C->S (seq)
	"Pin", -- C->S (slotIndex, pinned)
	"Sync", -- C->S () ask for a fresh snapshot
	"Snapshot", -- S->C (snapshot table)
	"Notice", -- S->C (kind, payload) small one-way presentation hints: "Trained" | "LevelUp" | "Bought" |
	-- "Equipped" | "Zone" | "Docked" | "Swapped" | "Released" | "Denied" | "Granted" | "SaveWarning"
	"Shop", -- C->S (action, value): "buyBait" index | "equipBait" index | "buyStation" / "buyRig" (Denied "Free":
	-- stations follow Strength) | "buyTrail" id | "equipTrail" id or nil | "equipMini" miniId or nil |
	-- "offer" key | "prompt" key | "buyChain" | "buyCosmic" (no value: the next chain link / Cosmic rank)
	"ShopOffer", -- S->C (key, offer | nil): the answer to Shop "offer"
	"Zone", -- C->S ("set", zoneIndex | nil): fish an earlier unlocked zone; nil = the deepest again
}
-- created only in Studio; absent on live servers
-- C->S (action, value, extra): "species" id, { size, mutation } or nil | "strength" n | "coins" number or
-- digit string | "station" level | "chain" n | "cosmic" n | "reset" | "receipt" key | "pass" key, bool |
-- "eligible" bool or nil | "charges" n
Remotes.studioNames = { "Preview" }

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
	if RunService:IsStudio() then
		for _, name in ipairs(Remotes.studioNames) do
			ensure(name)
		end
	end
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
