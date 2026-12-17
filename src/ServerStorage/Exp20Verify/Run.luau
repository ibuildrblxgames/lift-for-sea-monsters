--!nonstrict
-- Exp20Verify.Run (VERIFY job of phase 20, Edit mode only, NOT part of the game).
-- Independent checks of the Ocean-Expansion-and-Size-Fix pack (36 sea monsters, natural sizes) and
-- CONTRACT20 decisions 1..7, written from the pack's Data / docs and the contract alone. Expected
-- numbers: XData / XOdds / XSize (exact arithmetic in Python, /home/claude/lto/work/verify20/gen).
--
--   return require(game.ServerStorage.Exp20Verify.Run:Clone())(serverFolder, sharedFolder)
--   e.g. (game.ServerScriptService.Ocean, game.ReplicatedStorage.Ocean)            the live game
-- optional 3rd argument: a text (only the groups whose name contains it) or a list of prefixes
-- ({ "P", "D1", "Z" }). optional 4th argument: options { harness = ModuleScript (default
-- Server4Staging.ZHarness), cases = ModuleScript (default ZCases beside it), creatures = Folder
-- (default ReplicatedStorage.OceanAssets.Creatures), client = { sizing = ModuleScript, motion =
-- ModuleScript } (default ReplicatedStorage.Ocean.CreatureSizing / CreatureMotion), others = true
-- (also run Fish17Verify and Lots18Verify, groups Z3 / Z4, about 80 s more) }
-- Groups: P pure tables both switch states (Pure); D switch OFF == the game before phase 20 (Diff,
-- against Exp20Verify.Old19); W worlds with the switch ON, saves and reloads (World); M the 36 models
-- (Models); S CreatureSizing / habitat / CreatureMotion (Size); Z suite, ZCases, other checkers (Suite).
-- The live attribute ReplicatedStorage.Ocean.ExpansionEnabled is never set: the switch is flipped
-- only on sandbox folders. Returns the report (text), checks passed, checks failed.
local HOME = game:GetService("ServerStorage"):WaitForChild("Exp20Verify")
local PARTS = { "Pure", "Diff", "World", "Models", "Size", "Suite" }

return function(serverFolder, sharedFolder, only, options)
	options = options or {}
	local staging = game:GetService("ServerStorage"):FindFirstChild("Server4Staging")
	local harness = options.harness or (staging and staging:FindFirstChild("ZHarness"))
	assert(harness, "no ZHarness found")
	local function load(name)
		return require(HOME:WaitForChild(name):Clone())
	end
	local Kit = load("Kit")
	local old = HOME:FindFirstChild("Old19")
	local RS = game:GetService("ReplicatedStorage")
	local liveBefore = RS.Ocean:GetAttribute("ExpansionEnabled")
	local ctx = {
		server = serverFolder,
		shared = sharedFolder,
		H = require(harness:Clone()),
		H19 = old and require(old.ZHarness19:Clone()) or nil,
		K = Kit,
		T = Kit.recorder(only),
		D = load("XData"),
		O = load("XOdds"),
		S = load("XSize"),
		old = old,
		home = HOME,
		options = options,
		creatures = options.creatures or (RS:FindFirstChild("OceanAssets") and RS.OceanAssets:FindFirstChild("Creatures")),
		cases = options.cases or (harness.Parent and harness.Parent:FindFirstChild("ZCases")) or (staging and staging:FindFirstChild("ZCases")),
		only = only,
	}
	local flags = {}
	for _, name in ipairs({ "Phase20Server", "Phase20Size", "Phase20Content", "Phase20ModelsA", "Phase20ModelsB", "Phase20ModelsC" }) do
		flags[#flags + 1] = name .. "=" .. tostring(staging and staging:GetAttribute(name))
	end
	ctx.T.note("run on server = " .. serverFolder:GetFullName() .. ", shared = " .. sharedFolder:GetFullName() .. "; " .. table.concat(flags, " ") .. "; live ExpansionEnabled = " .. tostring(liveBefore))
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
	local liveAfter = RS.Ocean:GetAttribute("ExpansionEnabled")
	if liveAfter ~= liveBefore then
		ctx.T.note("WARNING: the live ExpansionEnabled changed during the run: " .. tostring(liveBefore) .. " -> " .. tostring(liveAfter))
	end
	return ctx.T.report()
end
