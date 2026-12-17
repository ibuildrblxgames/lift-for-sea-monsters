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
	-- (phase 20) the owner's Expansion 01 pack: three new species per biome behind the switch
	-- Config.expansionEnabled(). The switch of a sandbox of these folders (shared.__Exp20Switch in the
	-- harness, else Config.expansion.enabled) decides how many species a pool has: six (XData) or nine
	-- (XData's six, then these three, from the pack's Data/MonsterRoster.json in roster order).
	local X20 = {
		[1] = { { "exp1_bubblebun", "Bubblebun", "73-Bubblebun" }, { "exp1_mango_snapper", "Mango Snapper", "74-Mango-Snapper" }, { "exp1_pinwheel_puff", "Pinwheel Puff", "75-Pinwheel-Puff" } },
		[2] = { { "exp1_rosette_ray", "Rosette Ray", "76-Rosette-Ray" }, { "exp1_bellreef_crab", "Bellreef Crab", "77-Bellreef-Crab" }, { "exp1_crowncoral_colossus", "Crowncoral Colossus", "78-Crowncoral-Colossus" } },
		[3] = { { "exp1_fernfin_fox", "Fernfin Fox", "79-Fernfin-Fox" }, { "exp1_lanternleaf_moth", "Lanternleaf Moth", "80-Lanternleaf-Moth" }, { "exp1_rootjaw_grazer", "Rootjaw Grazer", "81-Rootjaw-Grazer" } },
		[4] = { { "exp1_velveteen_nautilus", "Velveteen Nautilus", "82-Velveteen-Nautilus" }, { "exp1_moonribbon_eel", "Moonribbon Eel", "83-Moonribbon-Eel" }, { "exp1_dreambell_leviathan", "Dreambell Leviathan", "84-Dreambell-Leviathan" } },
		[5] = { { "exp1_lanternjaw_gecko", "Lanternjaw Gecko", "85-Lanternjaw-Gecko" }, { "exp1_nightglass_cuttle", "Nightglass Cuttle", "86-Nightglass-Cuttle" }, { "exp1_cathedral_eel", "Cathedral Eel", "87-Cathedral-Eel" } },
		[6] = { { "exp1_coinback_cockle", "Coinback Cockle", "88-Coinback-Cockle" }, { "exp1_mosaic_seahound", "Mosaic Seahound", "89-Mosaic-Seahound" }, { "exp1_harpfin_guardian", "Harpfin Guardian", "90-Harpfin-Guardian" } },
		[7] = { { "exp1_pip_abyssal", "Pip Abyssal", "91-Pip-Abyssal" }, { "exp1_riftcrest_scorpion", "Riftcrest Scorpion", "92-Riftcrest-Scorpion" }, { "exp1_maw_of_the_trench", "Maw of the Trench", "93-Maw-Of-The-Trench" } },
		[8] = { { "exp1_ember_dumpling", "Ember Dumpling", "94-Ember-Dumpling" }, { "exp1_forgefin_ram", "Forgefin Ram", "95-Forgefin-Ram" }, { "exp1_caldera_basilisk", "Caldera Basilisk", "96-Caldera-Basilisk" } },
		[9] = { { "exp1_opal_anomalocaris", "Opal Anomalocaris", "97-Opal-Anomalocaris" }, { "exp1_tuskglacier_walrus", "Tuskglacier Walrus", "98-Tuskglacier-Walrus" }, { "exp1_boreal_crownback", "Boreal Crownback", "99-Boreal-Crownback" } },
		[10] = { { "exp1_pearlknight_shrimp", "Pearlknight Shrimp", "100-Pearlknight-Shrimp" }, { "exp1_solstice_seahorse", "Solstice Seahorse", "101-Solstice-Seahorse" }, { "exp1_tidegate_behemoth", "Tidegate Behemoth", "102-Tidegate-Behemoth" } },
		[11] = { { "exp1_inkblot_imp", "Inkblot Imp", "103-Inkblot-Imp" }, { "exp1_riftglass_medusa", "Riftglass Medusa", "104-Riftglass-Medusa" }, { "exp1_nullfin_leviathan", "Nullfin Leviathan", "105-Nullfin-Leviathan" } },
		[12] = { { "exp1_orbit_pea", "Orbit Pea", "106-Orbit-Pea" }, { "exp1_prismtail_kitsune", "Prismtail Kitsune", "107-Prismtail-Kitsune" }, { "exp1_astral_bloom_titan", "Astral Bloom Titan", "108-Astral-Bloom-Titan" } },
	}
	local on = false
	do
		local okSandbox, folder = pcall(ctx.H.sandbox, serverFolder, sharedFolder)
		if okSandbox and folder then
			local okConfig, Config = pcall(require, folder.Config)
			on = okConfig and type(Config.expansionEnabled) == "function" and Config.expansionEnabled() == true
			folder:Destroy()
		end
	end
	ctx.expansion = on
	ctx.N = on and 9 or 6
	function ctx.species(stage)
		local list = table.clone(ctx.D.zones[stage][8])
		if on then
			for _, row in ipairs(X20[stage]) do
				table.insert(list, row)
			end
		end
		return list
	end
	-- the kit's species-plus-rarity caption (the pack's LuckyOdds.Caption rule: below 100 two decimals
	-- as string.format("%.2f") prints them, trailing zeros dropped; from 100 a whole number with commas)
	function ctx.kitCaption(n)
		local s
		if n < 100 then
			s = string.format("%.2f", n):gsub("0+$", ""):gsub("%.$", "")
		else
			s = string.format("%.0f", math.floor(n + .5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
		end
		return "1 in " .. s
	end
	if on then
		ctx.T.note("phase 20: the expansion is ON in these folders: nine species per biome")
		-- the 36 new species are catalogue species too (their biome's rates; numbers 73..108)
		local plain = Kit.fish
		local extra = {}
		for stage = 1, 12 do
			for k, row in ipairs(X20[stage]) do
				local rec = { zone = stage, index = 6 + k, kit = row[1], name = row[2], ours = row[3], number = 72 + (stage - 1) * 3 + k }
				extra[row[1]], extra[row[3]] = rec, rec
			end
		end
		Kit.fish = function(D, id)
			return plain(D, id) or extra[id]
		end
	end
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
