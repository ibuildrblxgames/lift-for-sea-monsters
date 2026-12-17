--!nonstrict
-- Econ12Verify.Run (VERIFY job of phase 12, Edit mode only, NOT part of the game).
-- Independent checks of the Ocean-Economy math kit against a pair of folders.
--
--   return require(game.ServerStorage.Econ12Verify.Run:Clone())(serverFolder, sharedFolder)
--   e.g. (game.ServerStorage.Server4Staging, game.ServerStorage.Server4Staging)
--        (game.ServerScriptService.Ocean, game.ReplicatedStorage.Ocean)
-- optional 3rd argument: a text (only the check groups whose name contains it run) or a list of texts
-- (only the groups whose name starts with one of them, e.g. { "R1", "G", "Z" }).
-- optional 4th argument: options { harness = ModuleScript (default: Server4Staging.ZHarness, else the
-- copy kept here), cases = ModuleScript (default: ZCases beside the harness), backup = Folder
-- (default: ServerStorage.PreEconomyBackup) }
-- Returns the report (text), checks passed, checks failed.
local HOME = game:GetService("ServerStorage"):WaitForChild("Econ12Verify")
-- (phase 16: the SERVER job owns this checker now. Groups F5, O4 and K1 were updated to the rules
-- that phase changed on purpose (AUTO uses the equipped bait; the Result carries the odds of the
-- exact specimen) and the part `Phase16` adds the groups A1 .. A5.)
-- (phase 17, SERVER job: permanent bait, independent fish rarity.) Updated to the rules that phase
-- changes on purpose; each part's header says what and why:
--   Pure   P1, R1 .. R4, P4 REWRITTEN (the Python rates are asked at each species' historical
--          rarity: old copies keep their rate), P6 REWRITTEN (the v2 record)
--   Fish   F2, F4 updated; F5, F7 (bait part), F8 (bait part), F10 (bait part), F11 REWRITTEN
--   Save   M1 .. M3 updated (version 6, permanent ownership, rarity labels), M6 REWRITTEN
--   Odds   O1, O2 REWRITTEN (rarity odds unchanged; six equal species), O3, O4 updated
--   Shape  K1 REWRITTEN (the Market remote; retired fields listed)
--   Phase16  A1 .. A5 RETIRED (a note says what replaces them)
-- The client groups C1 / C2 are fingerprints of other jobs' scripts and are expected to differ.
local PARTS = { "Pure", "Gym", "Fish", "Save", "Odds", "Shape", "Phase16", "Client", "Suite" }

return function(serverFolder, sharedFolder, only, options)
	options = options or {}
	local staging = game:GetService("ServerStorage"):FindFirstChild("Server4Staging")
	local harness = options.harness or (staging and staging:FindFirstChild("ZHarness")) or HOME:FindFirstChild("ZHarnessCopy")
	assert(harness, "no ZHarness found")
	local function load(name)
		return require(HOME:WaitForChild(name):Clone())
	end
	local Kit = load("Kit")
	local ctx = {
		server = serverFolder,
		shared = sharedFolder,
		H = require(harness:Clone()),
		K = Kit,
		T = Kit.recorder(only),
		R = load("XRates"),
		X = load("XTables"),
		M = load("XMore"),
		backup = options.backup or game:GetService("ServerStorage"):FindFirstChild("PreEconomyBackup"),
		cases = options.cases or (harness.Parent and harness.Parent:FindFirstChild("ZCases")) or (staging and staging:FindFirstChild("ZCases")),
		only = only,
	}
	for _, name in ipairs(PARTS) do
		local part = HOME:FindFirstChild(name)
		if part then
			local ok, err = pcall(function()
				require(part:Clone())(ctx)
			end)
			if not ok then
				ctx.T.note("CHECK MODULE " .. name .. " STOPPED: " .. tostring(err))
			end
			task.wait()
		end
	end
	return ctx.T.report()
end
