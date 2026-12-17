--!nonstrict
-- Lots18Verify.Run (VERIFY job of phase 18, Edit mode only, NOT part of the game).
-- Independent checks of "four real plots per server" (CONTRACT18.md) against a pair of folders.
--
--   return require(game.ServerStorage.Lots18Verify.Run:Clone())(serverFolder, sharedFolder)
--   e.g. (game.ServerScriptService.Ocean, game.ReplicatedStorage.Ocean)                 the live game
--        (game.ServerStorage.Server4Staging, game.ServerStorage.Server4Staging)        staging
-- optional 3rd argument: a text (only the check groups whose name contains it run) or a list of
-- texts (only the groups whose name starts with one of them, e.g. { "J", "P1", "W" }).
-- optional 4th argument: options { harness = ModuleScript (default: Server4Staging.ZHarness),
-- cases = ModuleScript (default: ZCases beside the harness), builders = Folder holding PierBuilder /
-- HubBuilder for the world checks (default: ServerScriptService.Ocean; false = no world checks),
-- fish17 = true (also run Fish17Verify, about 40 s more), scanAll = true (list every scan hit) }
-- Groups: J join / lots, I isolation, P position rules, R receipts and passes (Server); S a solo
-- visit against the server from before phase 18 (Solo, needs Lots18Verify.Old17); C the client's
-- lot helper MyLot in Edit (Client); W the live
-- builders, E the server on the real builder (World; they build into the Edit Workspace and remove
-- it again); T the static scan (Scan); Z1 suite, Z2 ZCases, Z3 Fish17Verify (Suite).
-- Returns the report (text), checks passed, checks failed.
local HOME = game:GetService("ServerStorage"):WaitForChild("Lots18Verify")
local PARTS = { "Server", "Solo", "Client", "World", "Scan", "Suite" }

return function(serverFolder, sharedFolder, only, options)
	options = options or {}
	local staging = game:GetService("ServerStorage"):FindFirstChild("Server4Staging")
	local harness = options.harness or (staging and staging:FindFirstChild("ZHarness"))
	assert(harness, "no ZHarness found")
	local function load(name)
		return require(HOME:WaitForChild(name):Clone())
	end
	local Kit = load("Kit")
	local builders = options.builders
	if builders == nil then
		builders = game:GetService("ServerScriptService"):FindFirstChild("Ocean")
	end
	local ctx = {
		server = serverFolder,
		shared = sharedFolder,
		H = require(harness:Clone()),
		K = Kit,
		T = Kit.recorder(only),
		home = HOME,
		builders = builders or nil,
		cases = options.cases or (harness.Parent and harness.Parent:FindFirstChild("ZCases")) or (staging and staging:FindFirstChild("ZCases")),
		only = only,
		options = options,
	}
	local flags = {}
	for _, name in ipairs({ "Phase18World", "Phase18Server", "Phase18Client" }) do
		flags[#flags + 1] = name .. " = " .. tostring(staging and staging:GetAttribute(name))
	end
	ctx.T.note("run against server = " .. serverFolder:GetFullName() .. ", shared = " .. sharedFolder:GetFullName() .. "; " .. table.concat(flags, ", ") .. "; the real ReplicatedStorage.Ocean StudioLot = " .. tostring(game:GetService("ReplicatedStorage").Ocean:GetAttribute("StudioLot")))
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
