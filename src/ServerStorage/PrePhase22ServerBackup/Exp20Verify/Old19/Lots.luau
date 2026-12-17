--!nonstrict
-- Lots (shared). Phase 18: four real plots per server, one per player.
-- Lot k is lot 1 moved along X by Config.layout.lotOffsets[k] ({ 0, 44, -44, 88 }): same shape, same
-- instance names, under Workspace.Ocean.Piers["Pier" .. k]. Everything in Config.layout (and
-- Config.tankHome / tankRoam / bayCubeCenter ...) describes LOT 1; use Lots.point / Lots.cframe to
-- move a lot-1 position to lot k.
--   Player attribute "Lot" (number 1..count)  set by the server when the player joins, before the
--                                             first Snapshot; cleared never (the player keeps the lot
--                                             for the whole session).
--   Pier model attributes: Lot (number), OwnerUserId (number, 0 = vacant).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent:WaitForChild("Config"))
local L = Config.layout or {}

local Lots = {}
Lots.offsets = table.clone(L.lotOffsets or { 0, 44, -44, 88 })
Lots.count = #Lots.offsets
Lots.spacing = L.lotSpacing or 44

local function valid(k)
	return type(k) == "number" and k == math.floor(k) and k >= 1 and k <= Lots.count
end
Lots.valid = valid

-- the X shift of lot k as a Vector3 (zero for lot 1 and for anything that is not a lot)
function Lots.offset(k)
	return Vector3.new(valid(k) and Lots.offsets[k] or 0, 0, 0)
end

-- a lot-1 world position (Vector3) moved to lot k
function Lots.point(k, position)
	return position + Lots.offset(k)
end

-- a lot-1 world CFrame moved to lot k (rotation kept)
function Lots.cframe(k, cf)
	return cf + Lots.offset(k)
end

-- the inverse of Lots.point: a world position on lot k expressed as its lot-1 twin
function Lots.toLot1(k, position)
	return position - Lots.offset(k)
end

-- the lot a player owns (nil until the server has assigned one)
function Lots.of(player)
	local k = player and player:GetAttribute("Lot")
	return valid(k) and k or nil
end

-- Workspace.Ocean.Piers.Pier<k> (nil while it does not exist)
function Lots.pier(k)
	if not valid(k) then
		return nil
	end
	local ocean = Workspace:FindFirstChild("Ocean")
	local piers = ocean and ocean:FindFirstChild("Piers")
	return piers and piers:FindFirstChild("Pier" .. k) or nil
end

-- the userId that owns lot k, or nil when it is vacant
function Lots.owner(k)
	local pier = Lots.pier(k)
	local id = pier and pier:GetAttribute("OwnerUserId")
	return (type(id) == "number" and id ~= 0) and id or nil -- Studio test players have negative userIds
end

-- the lot whose strip (lotSpacing wide, centred on its offset) contains this world position, or nil
function Lots.at(position)
	local best, bestD = nil, math.huge
	for k, off in ipairs(Lots.offsets) do
		local d = math.abs(position.X - off)
		if d < bestD then
			best, bestD = k, d
		end
	end
	return (best and bestD <= Lots.spacing * 0.5) and best or nil
end

-- the lot a pier model, or anything inside one, belongs to
function Lots.ofInstance(instance)
	local node = instance
	while node and node ~= Workspace do
		local k = node:GetAttribute("Lot")
		if valid(k) and node.Parent and node.Parent.Name == "Piers" then
			return k
		end
		node = node.Parent
	end
	return nil
end

if RunService:IsClient() then
	-- the local player's lot; yields until the server has assigned it (timeout seconds, default 30;
	-- returns 1 after the timeout so a client never hangs)
	function Lots.mine(timeout)
		local player = Players.LocalPlayer
		local deadline = os.clock() + (timeout or 30)
		local k = Lots.of(player)
		while not k and os.clock() < deadline do
			task.wait(0.05)
			k = Lots.of(player)
		end
		return k or 1
	end

	-- the local player's pier model; yields until it exists (same timeout rule; may return nil)
	function Lots.myPier(timeout)
		local k = Lots.mine(timeout)
		local deadline = os.clock() + (timeout or 30)
		local pier = Lots.pier(k)
		while not pier and os.clock() < deadline do
			task.wait(0.05)
			pier = Lots.pier(k)
		end
		return pier, k
	end

	-- a lot-1 position / CFrame moved to the local player's lot
	function Lots.myPoint(position)
		return Lots.point(Lots.mine(), position)
	end
	function Lots.myCFrame(cf)
		return Lots.cframe(Lots.mine(), cf)
	end
end

return Lots
