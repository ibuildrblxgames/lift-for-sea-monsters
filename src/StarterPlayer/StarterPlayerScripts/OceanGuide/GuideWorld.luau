--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanGuide.GuideWorld (client, read-only). Where the guide's targets are
-- on a lot: the live parts of the player's own pier when they exist (Workspace.Ocean.Piers.Pier<k>:
-- Station.FeetMarker, Pads.PadGym, Pads.PadBait), else the same points from Config.layout moved to
-- the lot (MyLot.layoutOf(k): lot-1 positions + the lot's offset). Nothing here writes anything.
--
--   World.targets(pier | nil, layout) -> { bar = Vector3, gym = Vector3, bait = Vector3, upgrade = Vector3 }
--     (floor points; `upgrade` = the PULL-UPS pad: the gym screen it opens has the UPGRADE button)
--   World.STYLE[key] = { label, color, labelHeight }
--   World.HINT[combo] = text   combo = "bar" | "gym" | "bait" | "upgrade" | "bait+upgrade"

local World = {}

World.STYLE = {
	bar = { label = "Lift here!", color = Color3.fromRGB(255, 176, 0), labelHeight = 8.6 },
	gym = { label = "Train here!", color = Color3.fromRGB(0, 156, 255), labelHeight = 9.8 },
	bait = { label = "Buy bait!", color = Color3.fromRGB(255, 70, 160), labelHeight = 8.4 },
	upgrade = { label = "Upgrade!", color = Color3.fromRGB(40, 214, 52), labelHeight = 9.8 },
}

World.HINT = {
	bar = "Follow the arrows to the bar and LIFT!",
	gym = "Now get stronger! Follow the arrows to the PULL-UPS",
	bait = "You can afford bait! Follow the arrows to the Bait Shop",
	upgrade = "Stand on PULL-UPS and tap UPGRADE for a better bar!",
	["bait+upgrade"] = "You can buy bait or upgrade your pull-up bar!",
}

local function partPos(pier, a, b)
	if not pier then
		return nil
	end
	local node = pier:FindFirstChild(a)
	node = node and node:FindFirstChild(b)
	if node and node:IsA("BasePart") then
		return node.Position
	end
	return nil
end

function World.targets(pier, layout)
	layout = layout or {}
	local top = tonumber(layout.deckTopY) or 0.5
	local out = {}

	-- the slam bar: the ring the player stands on (Station.FeetMarker)
	local fm = partPos(pier, "Station", "FeetMarker")
	if not fm and typeof(layout.feetMarker) == "Vector3" then
		fm = layout.feetMarker
	end
	out.bar = fm

	-- the pull-up pad (PierBuilder PADS.layout: standPos moved 4.2 studs toward the sea)
	local gym = partPos(pier, "Pads", "PadGym")
	if not gym then
		local pull = layout.pullup
		local stand = type(pull) == "table" and pull.standPos or nil
		if typeof(stand) == "Vector3" then
			gym = Vector3.new(stand.X, top, stand.Z - 4.2)
		end
	end
	out.gym = gym
	out.upgrade = out.gym

	-- the bait pad in front of the stall's counter (3.02 studs out along the way it faces)
	local bait = partPos(pier, "Pads", "PadBait")
	if not bait then
		local shop = layout.shop
		local counter = type(shop) == "table" and shop.counter or nil
		if typeof(counter) == "Vector3" then
			local yaw = tonumber(shop.yaw) or 0
			bait = counter + Vector3.new(-math.cos(yaw), 0, math.sin(yaw)) * 3.02
			bait = Vector3.new(bait.X, top, bait.Z)
		end
	end
	out.bait = bait
	return out
end

return World
