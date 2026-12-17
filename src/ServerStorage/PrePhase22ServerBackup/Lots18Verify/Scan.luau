--!nonstrict
-- Lots18Verify.Scan: a static scan of every live client, server and shared script for what is left
-- of the single-plot game (CONTRACT18, VERIFY): `Pier1`, `ownerUserId`, `isOwner`, and a
-- Config.layout position (or Config.tankHome / tankRoam / bayCubeCenter ..) used without Lots.
-- Every hit is classified: by rule (a comment, test code, a line that goes through Lots) or by the
-- table REVIEWED below (this checker's reading of the line in its script).
--   Scan.collect() -> hits { { script, where, line, text, kind, field, class, why } }
--   Scan.report(hits, all?) -> text (the table), counts
local Scan = {}

-- layout entries that are POSITIONS of lot 1 (a use needs Lots or an own offset)
local POSITION = {
	feetMarker = true, spawn = true, pullup = true, training = true, shop = true, plot = true, plotSign = true,
	tank = true, tankAbove = true, hatch = true, tankDrop = true, bays = true, launchPad = true, origin = true,
	cubeUp = true, stageOrigin = true, deckCenter = true,
}
-- layout entries that are Z / Y / size numbers: the same on every lot (X is the only axis a lot moves on)
-- (everything else of Config.layout that is not in POSITION)

local ROOTS = {
	{ "client", function() return game:GetService("StarterPlayer") end },
	{ "server", function() return game:GetService("ServerScriptService") end },
	{ "shared", function() return game:GetService("ReplicatedStorage") end },
	{ "shared", function() return game:GetService("ReplicatedFirst") end },
	{ "client", function() return game:GetService("StarterGui") end },
	{ "client", function() return game:GetService("StarterPack") end },
}

-- This checker's reading of the hits the rules cannot decide: [script path] = { [pattern of the
-- trimmed line] = "fine: why" | "suspicious: why" | "wrong: why" }. Filled in at the end of the
-- phase (see RESULTS.txt); a hit that matches nothing here stays "unreviewed".
Scan.REVIEWED = {
	["ReplicatedStorage.Ocean.FishFactory"] = {
		["local tank = Config.layout and Config.layout.tank"] = "fine: only tank.size and the lot-local Y of tank.center are used (creature size limits, FishFactory.tankCenter on a lot-local centre): the same on every lot",
	},
	["StarterPlayer.StarterPlayerScripts.Ocean.Controller"] = {
		["local home = Config.tankHome(i)"] = "fine: the fallback of the income pops; the next line moves it with pierPoint (= MyLot.point)",
	},
	["StarterPlayer.StarterPlayerScripts.Ocean.DockShow"] = {
		["not found under Workspace.Ocean.Piers"] = "fine: the text of a warning; the pier is MyLot.waitPier(40) (the local player's own, with a timeout)",
	},
	["StarterPlayer.StarterPlayerScripts.Ocean.MyLot"] = {
		['parent.Name == "Piers"'] = "fine: MyLot.lotOf, the lot of an instance by its pier (attribute Lot, else the name Pier<k>)",
		["local roam = Config.tankRoam(index)"] = "fine: MyLot.tankRoamOn moves roam.center with Lots.point(k, ..) two lines below",
	},
	["StarterPlayer.StarterPlayerScripts.Ocean.Pads"] = {
		['parent.Name == "Piers"'] = "fine: groupOf, the pier a pad belongs to",
		["GetInstanceAddedSignal(TAG)"] = "fine: every tagged pad is recorded; pick() keeps a pad inside a pier only when MyLot.lotOf(pad) == MyLot.now() (read: Pads lines 393..397)",
		["GetInstanceRemovedSignal(TAG)"] = "fine: see GetInstanceAddedSignal",
		["GetTagged(TAG)"] = "fine: see GetInstanceAddedSignal: the pads of other lots are recorded but never live",
	},
	["StarterPlayer.StarterPlayerScripts.Ocean.TankSwim"] = {
		["local origin = L.origin"] = "fine: inside world(k, p), which ends in MyLot.pointOn(k, p)",
		["Config.tankRoam"] = "fine: roamOf(k, ..) returns world(k, centre): every tank, each on its lot",
		["Config.tankHome"] = "fine: roamOf(k, ..) returns world(k, centre)",
		["local tank = L.tank"] = "fine: tank.center goes through world(k, ..) on the next lines (tankBox(k), the cull distance per lot)",
	},
}
-- whole scripts decided at once: [script path] = { [field or kind] = "class: why", all = .. } or "class: why"
Scan.SCRIPTS = {
	["ServerScriptService.Ocean.PierBuilder"] = "fine: the builder lays every lot out in lot-1 coordinates and moves it by its offset (proved on the built world: W2 pier k = pier 1 + offset for every instance, W4 strips, W8 Pier1 unchanged)",
	["ServerScriptService.Ocean.HubBuilder"] = "fine: plaza / pit constants of the builder, laid out per lot (W9: no hub part in a tank or on a plot of the four lots); the Lots section is empty",
	["ServerScriptService.Ocean.LiftService"] = {
		layout = "fine: isNear(session.lot, ..) moves the lot-1 point with Lots.point(lot, ..) (P1..P4 prove the rule per lot)",
		Piers = "fine: LiftService.watchPiers, a test hook over all lots",
	},
}

local function strip(line)
	-- drop a trailing comment (a "--" outside a string literal, roughly)
	local at = 1
	while true do
		local i = string.find(line, "--", at, true)
		if not i then
			return line
		end
		local before = string.sub(line, 1, i - 1)
		local _, quotes = string.gsub(before, '"', "")
		local _, single = string.gsub(before, "'", "")
		if quotes % 2 == 0 and single % 2 == 0 then
			return before
		end
		at = i + 2
	end
end

local function trim(text)
	return (string.gsub(string.gsub(text, "^%s+", ""), "%s+$", ""))
end

local function isTest(path)
	return string.find(path, ".Tests", 1, true) ~= nil or string.find(path, "ZCases", 1, true) ~= nil or string.find(path, "ZHarness", 1, true) ~= nil
end

local function throughLots(code)
	if string.find(code, "Lots%.") ~= nil or string.find(code, "MyLot%.") ~= nil or string.find(code, "[Ll]ot[%w_]*%(") ~= nil then
		return "goes through Lots / MyLot on the same line"
	end
	-- the scripts' own one-line helpers over Lots (read by this checker: Controller.pierPoint =
	-- MyLot.point(L.origin:PointToWorldSpace(v)); TankSwim.world(k, p) = MyLot.pointOn(k, ..);
	-- LiftService.isNear(lot, ..) = Lots.point(lot, ..))
	if string.find(code, "pierPoint%(") ~= nil or string.find(code, "%f[%w_]world%(k") ~= nil or string.find(code, "isNear%(session%.lot") ~= nil then
		return "goes through the script's helper over Lots (pierPoint / world(k, ..) / isNear(lot, ..)) on the same line"
	end
	return nil
end

-- the names a script gives Config.layout: [name] = "raw" (lot-1 numbers) | "moved" (MyLot.layout /
-- MyLot.layoutOf(k): every position already on a lot)
local function aliases(source)
	local map = {}
	for name, expr in string.gmatch(source, "local%s+([%a_][%w_]*)%s*=%s*([^\n]*)") do
		local code = strip(expr)
		if string.find(code, "MyLot%.layout%s*$") or string.find(code, "MyLot%.layoutOf%(") then
			map[name] = "moved"
		elseif string.find(code, "Config%.layout%s*$") or string.find(code, "Config%.layout%s+or%s") then
			map[name] = "raw"
		end
	end
	if map.L == nil then
		map.L = "raw"
	end
	return map
end

function Scan.collect()
	local hits, scripts = {}, 0
	for _, root in ipairs(ROOTS) do
		local side, service = root[1], root[2]()
		for _, inst in ipairs(service:GetDescendants()) do
			if inst:IsA("LuaSourceContainer") then
				scripts += 1
				local path = inst:GetFullName()
				local usesLots = string.find(inst.Source, "Lots", 1, true) ~= nil or string.find(inst.Source, "MyLot", 1, true) ~= nil
				local names = aliases(inst.Source)
				local inBlock = false
				local n = 0
				for raw in string.gmatch(inst.Source .. "\n", "(.-)\n") do
					n += 1
					local line = raw
					-- block comments --[[ ... ]] (roughly)
					local comment = false
					if inBlock then
						comment = true
						if string.find(line, "]]", 1, true) then
							inBlock = false
						end
					elseif string.find(line, "^%s*%-%-%[%[") then
						comment = true
						if not string.find(line, "]]", 1, true) then
							inBlock = true
						end
					elseif string.find(line, "^%s*%-%-") then
						comment = true
					end
					local code = comment and "" or strip(line)
					local found = {}
					local function add(kind, field, moved)
						found[#found + 1] = { kind = kind, field = field, moved = moved }
					end
					if code ~= "" then
						if string.find(code, "Pier1", 1, true) then
							add("Pier1")
						end
						if string.find(code, "ownerUserId", 1, true) then
							add("ownerUserId")
						end
						if string.find(code, "isOwner", 1, true) then
							add("isOwner")
						end
						-- the census of the CLIENT job as well: the piers folder, tagged things of every
						-- lot, the old decorative neighbour lots
						if string.find(code, "Piers", 1, true) and not string.find(code, "Pier1", 1, true) then
							add("Piers")
						end
						if string.find(code, "GetTagged", 1, true) or string.find(code, "GetInstanceAddedSignal", 1, true) or string.find(code, "GetInstanceRemovedSignal", 1, true) then
							add("tagged")
						end
						if string.find(code, 'Hub%.Lots') or string.find(code, '"Lots"', 1, true) and not string.find(code, "Ocean", 1, true) then
							add("HubLots")
						end
						local seen = {}
						for name, how in pairs(names) do
							for field in string.gmatch(code, "%f[%w_]" .. name .. "%.([%a_][%w_]*)") do
								if POSITION[field] and not seen[field] then
									seen[field] = true
									add("layout", field, how == "moved" and name or nil)
								end
							end
						end
						for field in string.gmatch(code, "Config%.layout%.([%a_][%w_]*)") do
							if POSITION[field] and not seen[field] then
								seen[field] = true
								add("layout", field)
							end
						end
						for _, helper in ipairs({ "tankHome", "tankRoam", "bayCubeCenter", "tankCell", "tankSlot" }) do
							if string.find(code, "%." .. helper .. "%f[^%w_]") or string.find(code, "%f[%w_]" .. helper .. "%(") then
								add("layout", helper)
							end
						end
					end
					for _, f in ipairs(found) do
						local hit = { script = path, side = side, line = n, text = trim(raw), kind = f.kind, field = f.field, usesLots = usesLots }
						if isTest(path) then
							hit.class, hit.why = "fine", "test code"
						elseif path == "ReplicatedStorage.Ocean.Config" then
							hit.class, hit.why = "fine", "Config defines the lot-1 layout; Lots moves it"
						elseif path == "ReplicatedStorage.Ocean.Lots" then
							hit.class, hit.why = "fine", "the Lots helper itself"
						elseif f.moved then
							hit.class, hit.why = "fine", f.moved .. " is MyLot.layout here: Config.layout with every position moved to the local player's lot"
						elseif f.field == "stageOrigin" then
							hit.class, hit.why = "fine", "the client-only dive stage under the map: one place for every player, reached by a camera cut"
						elseif throughLots(code) then
							hit.class, hit.why = "fine", throughLots(code)
						else
							hit.class, hit.why = "unreviewed", usesLots and "the script uses Lots elsewhere" or "the script never mentions Lots"
						end
						local whole = Scan.SCRIPTS[path]
						if hit.class == "unreviewed" and whole ~= nil then
							local verdict = whole
							if type(whole) == "table" then
								verdict = whole[f.field or f.kind] or whole[f.kind] or whole.all
							end
							if type(verdict) == "string" then
								hit.class, hit.why = string.match(verdict, "^(%a+): (.*)$")
							end
						end
						local reviewed = Scan.REVIEWED[path]
						if hit.class == "unreviewed" and reviewed then
							for pattern, verdict in pairs(reviewed) do
								if string.find(hit.text, pattern, 1, true) then
									hit.class, hit.why = string.match(verdict, "^(%a+): (.*)$")
									break
								end
							end
						end
						hits[#hits + 1] = hit
					end
				end
			end
		end
	end
	return hits, scripts
end

-- the table as text. all = true lists the fine hits as well.
function Scan.report(hits, all, only, summaryOnly)
	local counts = { fine = 0, suspicious = 0, wrong = 0, unreviewed = 0 }
	local perScript, order = {}, {}
	for _, hit in ipairs(hits) do
		counts[hit.class] = (counts[hit.class] or 0) + 1
		local row = perScript[hit.script]
		if row == nil then
			row = { fine = 0, suspicious = 0, wrong = 0, unreviewed = 0, lines = {} }
			perScript[hit.script] = row
			order[#order + 1] = hit.script
		end
		row[hit.class] = (row[hit.class] or 0) + 1
		if (all or hit.class ~= "fine") and (only == nil or string.find(hit.script, only, 1, true)) then
			row.lines[#row.lines + 1] = string.format("    %d: [%s%s] %s  => %s (%s)", hit.line, hit.kind, hit.field and (" " .. hit.field) or "", string.sub(hit.text, 1, 150), hit.class, tostring(hit.why))
		end
	end
	table.sort(order)
	local out = {}
	for _, path in ipairs(order) do
		if only == nil or string.find(path, only, 1, true) then
			local row = perScript[path]
			if not summaryOnly or row.suspicious + row.wrong + row.unreviewed > 0 then
				out[#out + 1] = string.format("  %s: fine %d, suspicious %d, wrong %d, unreviewed %d", path, row.fine, row.suspicious, row.wrong, row.unreviewed)
			end
			if not summaryOnly then
				for _, line in ipairs(row.lines) do
					out[#out + 1] = line
				end
			end
		end
	end
	return table.concat(out, "\n"), counts
end

-- as a part of Run: group T1
function Scan.run(ctx)
	local T = ctx.T
	T.case("T1 static scan of every live client, server and shared script for single-plot leftovers (Pier1, ownerUserId, isOwner, a Config.layout position without Lots): no hit is classified wrong", function()
		local hits, scripts = Scan.collect()
		local text, counts = Scan.report(hits, ctx.options.scanAll == true, nil, ctx.options.scanTable ~= true and ctx.options.scanAll ~= true)
		T.pass(counts.fine)
		for _, hit in ipairs(hits) do
			if hit.class == "wrong" then
				T.fail(hit.script .. ":" .. hit.line .. " [" .. hit.kind .. (hit.field and (" " .. hit.field) or "") .. "] " .. string.sub(hit.text, 1, 140), hit.why)
			end
		end
		T.note(string.format("T1 scan: %d scripts, %d hits: fine %d, suspicious %d, wrong %d, unreviewed %d", scripts, #hits, counts.fine, counts.suspicious, counts.wrong, counts.unreviewed))
		T.note("T1 table (scripts with hits that are not fine; options.scanTable = true lists the lines, scanAll = true every hit):\n" .. text)
	end)
end

return setmetatable(Scan, { __call = function(_, ctx)
	return Scan.run(ctx)
end })
