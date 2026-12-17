--!nonstrict
-- Fish17Verify.Run (VERIFY job of phase 17, Edit mode only, NOT part of the game).
-- Independent checks of the owner's Bait-and-Fish package (permanent bait, independent fish
-- rarity) against a pair of folders, written from Claude-Handoff.md, Data/Pools.json,
-- Data/Variants.csv, QA/Results.txt and CONTRACT17.md alone. Expected numbers: XData / XOdds
-- (exact arithmetic in Python, /home/claude/lto/work/verify17/gen).
--
--   return require(game.ServerStorage.Fish17Verify.Run:Clone())(serverFolder, sharedFolder)
--   e.g. (game.ServerScriptService.Ocean, game.ReplicatedStorage.Ocean)
--        (game.ServerStorage.Server4Staging, game.ServerStorage.Server4Staging)
-- optional 3rd argument: a text (only the check groups whose name contains it run) or a list of
-- texts (only the groups whose name starts with one of them, e.g. { "P", "S1", "Z" }).
-- optional 4th argument: options { harness = ModuleScript (default: Server4Staging.ZHarness),
-- cases = ModuleScript (default: ZCases beside the harness), backup = Folder (default:
-- ServerStorage.PrePhase17ServerBackup) }
-- Returns the report (text), checks passed, checks failed.
local HOME = game:GetService("ServerStorage"):WaitForChild("Fish17Verify")
local PARTS = { "Pure", "Resolve", "Shop", "Fish", "Routes", "Migrate", "Shape", "Extra", "Suite" }

return function(serverFolder, sharedFolder, only, options)
	options = options or {}
	local staging = game:GetService("ServerStorage"):FindFirstChild("Server4Staging")
	local harness = options.harness or (staging and staging:FindFirstChild("ZHarness"))
	assert(harness, "no ZHarness found")
	local function load(name)
		return require(HOME:WaitForChild(name):Clone())
	end
	local Kit = load("Kit")
	local old = HOME:FindFirstChild("Old16")
	local ctx = {
		server = serverFolder,
		shared = sharedFolder,
		H = require(harness:Clone()),
		H16 = old and require(old.ZHarness16:Clone()) or nil,
		K = Kit,
		T = Kit.recorder(only),
		D = load("XData"),
		O = load("XOdds"),
		old = old,
		backup = options.backup or game:GetService("ServerStorage"):FindFirstChild("PrePhase17ServerBackup"),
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
