--!nonstrict
-- LIFT THE OCEAN! / the single server entry point.
-- Order: build the hub world (ocean, plaza island, neighbour lots, scenery; allowed to fail) -> build the
-- pier / lot 1 (visual only, allowed to fail) -> start the Store (saving) -> start the lift service ->
-- register THE ProcessReceipt of the game -> bind the shutdown save -> Studio self-tests.
-- Nothing in here may stop the server: every step is wrapped and only warns.

local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")

local folder = script.Parent
local TAG = "[Ocean] "

-- repeated setup is safe: a second copy of this script (or a re-run) does nothing
if folder:GetAttribute("OceanBootstrapped") then
	warn(TAG .. "Bootstrap already ran, skipping")
	return
end
folder:SetAttribute("OceanBootstrapped", true)

-- require a sibling ModuleScript without ever throwing; returns the module or nil
local function safeRequire(name)
	local ok, result = pcall(function()
		local module = folder:WaitForChild(name, 10)
		if not module then
			error("ModuleScript '" .. name .. "' not found", 0)
		end
		return require(module)
	end)
	if ok then
		return result
	end
	warn(TAG .. "could not load " .. name .. ": " .. tostring(result))
	return nil
end

-- run a step without ever throwing; returns ok
local function step(label, fn)
	local ok, err = pcall(fn)
	if not ok then
		warn(TAG .. label .. " failed: " .. tostring(err))
	end
	return ok
end

-- 1. the world: the shared hub first (Terrain ocean, Lighting, plaza, scenery), then the player's lot
local HubBuilder = safeRequire("HubBuilder")
if type(HubBuilder) == "table" and type(HubBuilder.build) == "function" then
	step("HubBuilder.build", function()
		HubBuilder.build()
	end)
else
	warn(TAG .. "HubBuilder.build is missing, the hub world was not built")
end

local PierBuilder = safeRequire("PierBuilder")
if type(PierBuilder) == "table" and type(PierBuilder.build) == "function" then
	step("PierBuilder.build", function()
		PierBuilder.build()
	end)
else
	warn(TAG .. "PierBuilder.build is missing, the pier was not built")
end

-- 2. saving, then the game loop (idempotent; works without a pier and without a data store)
local Store = safeRequire("Store")
local LiftService = safeRequire("LiftService")
if type(LiftService) == "table" and type(LiftService.start) == "function" then
	-- the Store: DataStore "OceanProfiles_v1", or the in-memory session fallback when the data
	-- store cannot be used (Studio without API access); it warns once and the game stays playable
	if type(Store) == "table" and type(Store.start) == "function" and type(LiftService.storeOptions) == "function" then
		step("Store.start", function()
			Store.start(LiftService.storeOptions())
		end)
	else
		warn(TAG .. "Store is missing, LiftService will start its own")
	end

	step("LiftService.start", function()
		LiftService.start()
	end)

	-- 3. Robux: THE one ProcessReceipt callback of the whole game (Lucky Shop receipts first, then
	-- cash packs, anything unknown stays NotProcessedYet). Nothing else may assign it.
	if type(LiftService.processReceipt) == "function" then
		step("ProcessReceipt", function()
			MarketplaceService.ProcessReceipt = function(receiptInfo)
				return LiftService.processReceipt(receiptInfo)
			end
		end)
	else
		warn(TAG .. "LiftService.processReceipt is missing, purchases cannot be granted")
	end

	-- 4. the final save of everybody when the server closes
	if type(LiftService.shutdown) == "function" then
		step("BindToClose", function()
			game:BindToClose(function()
				LiftService.shutdown(25)
			end)
		end)
	end
else
	warn(TAG .. "LiftService is missing, lifts are disabled")
end

-- 5. Studio only: self-tests (pure functions, plus the shop and the Store on in-memory stand-ins)
if RunService:IsStudio() then
	local runTests = safeRequire("Tests")
	if type(runTests) == "function" then
		step("Tests", function()
			local passed, failed = runTests()
			local summary = TAG .. "self-tests: " .. tostring(passed) .. " passed, " .. tostring(failed) .. " failed"
			if failed == 0 then
				print(summary)
			else
				warn(summary)
			end
		end)
	else
		warn(TAG .. "Tests module did not return a function")
	end
end
