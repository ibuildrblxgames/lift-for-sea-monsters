--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanTankBubbles (client). Phase 24: bubbles in the walk-in glass aquarium
-- (and a soft light shimmer in its tunnel), for every lot, from PlayerScripts.Ocean.TankBubbles (see
-- that module). Purely client-side; does nothing while the aquarium style is classic.

local ok, err = pcall(function()
	local scripts = script.Parent:WaitForChild("Ocean", 60)
	if not scripts then
		error("PlayerScripts.Ocean did not arrive")
	end
	local mod = scripts:WaitForChild("TankBubbles", 60)
	if not mod then
		error("PlayerScripts.Ocean.TankBubbles did not arrive")
	end
	require(mod).start()
end)
if not ok then
	warn("[OceanTankBubbles] not started: " .. tostring(err))
end
