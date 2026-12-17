--!nonstrict
-- World18 suite (WORLD job, phase 18): the world contract checked offscreen. Nothing here touches
-- Workspace, Lighting or Terrain: the builders run as detached copies (Rig) into detached folders.
--   Suite.run({ pier = <new PierBuilder>, hub = <new HubBuilder>, oldPier = , oldHub = }) -> text
local Suite = {}

function Suite.run(src)
	local st = script.Parent
	local Rig = require(st.Rig:Clone())
	local Check = require(st.Check:Clone())
	local out, pass, fail = {}, 0, 0
	local skip = src.skip or {}
	local clock0 = os.clock()
	local function log(s)
		out[#out + 1] = s
	end
	local function ok(cond, name, detail)
		if cond then
			pass = pass + 1
		else
			fail = fail + 1
			log("FAIL " .. name .. (detail and (": " .. tostring(detail)) or ""))
		end
		return cond
	end
	local OWNER_ATTRS = { Lot = true }
	local function rec(pier, off, ignore, skipText)
		return Check.records(pier, { off = off, ignoreAttr = ignore or {}, skipText = skipText })
	end

	----------------------------------------------------------------------------------
	-- T1 structure
	----------------------------------------------------------------------------------
	local w = Rig.world({ pier = src.pier })
	local Pier, Lots = w.Pier, w.Lots
	local ocean = Pier.build(w.holder)
	local piers = ocean:FindFirstChild("Piers")
	ok(ocean.Parent == w.holder and piers ~= nil, "T1 build returns Ocean with Piers")
	ok(#piers:GetChildren() == 4, "T1 four piers", #piers:GetChildren())
	local P = {}
	local names1 = nil
	for k = 1, 4 do
		local p = piers:FindFirstChild("Pier" .. k)
		P[k] = p
		if ok(p ~= nil and p:IsA("Model"), "T1 Pier" .. k .. " exists") then
			ok(p:GetAttribute("Lot") == k, "T1 Lot attribute " .. k, p:GetAttribute("Lot"))
			ok(p:GetAttribute("OwnerUserId") == 0, "T1 vacant OwnerUserId " .. k, p:GetAttribute("OwnerUserId"))
			ok(p.PrimaryPart ~= nil and p.PrimaryPart.Name == "Deck", "T1 PrimaryPart Deck " .. k)
			local names = {}
			for _, c in ipairs(p:GetChildren()) do
				names[#names + 1] = c.Name .. ":" .. c.ClassName
			end
			local joined = table.concat(names, ",")
			names1 = names1 or joined
			ok(joined == names1, "T1 child names of pier " .. k, joined)
			for _, want in ipairs({ "Deck", "Station", "Training", "Aquarium", "Exhibits", "Shop", "Pads", "PlotSign", "Spawn", "PlotFloor", "FloorFrame", "Fence", "Gate", "CoralTease", "Decor" }) do
				ok(p:FindFirstChild(want) ~= nil, "T1 pier " .. k .. " has " .. want)
			end
			ok(p.Spawn:IsA("SpawnLocation"), "T1 Spawn class " .. k)
			local counter = p.Shop:FindFirstChild("Counter")
			ok(counter and game:GetService("CollectionService"):HasTag(counter, "BaitStall"), "T1 BaitStall tag " .. k)
			ok(Lots.ofInstance(counter) == k, "T1 Lots.ofInstance(counter) " .. k, Lots.ofInstance(counter))
			for _, padName in ipairs({ "PadBait", "PadGym", "PadTank" }) do
				local pad = p.Pads:FindFirstChild(padName)
				ok(pad and game:GetService("CollectionService"):HasTag(pad, "OceanPad"), "T1 OceanPad tag " .. padName .. k)
				ok(pad and Lots.ofInstance(pad) == k, "T1 Lots.ofInstance(pad) " .. padName .. k)
				ok(pad and Lots.at(pad.Position) == k, "T1 Lots.at(pad) " .. padName .. k)
			end
			ok(Lots.at(p.Spawn.Position) == k and Lots.at(p.Station.Bar.Shaft.Position) == k, "T1 Lots.at spawn / bar " .. k)
			for _, a in ipairs({ "Level", "Real", "Rev", "Scale", "HeadRadius", "RestY" }) do
				ok(p.Station.Bar:GetAttribute(a) ~= nil, "T1 Bar attribute " .. a .. " " .. k)
			end
			for _, a in ipairs({ "Level", "Real", "Rev", "Tier" }) do
				ok(p.Training.Rig:GetAttribute(a) ~= nil, "T1 Rig attribute " .. a .. " " .. k)
			end
			ok(Pier.pier(k) == p and Pier.forLot(k).pier() == p, "T1 pier(k) " .. k)
			ok(Pier.owner(k) == nil and Pier.isVacant(k) == true, "T1 owner(k) nil " .. k)
		end
	end
	local inst, parts = {}, {}
	for k = 1, 4 do
		inst[k], parts[k] = Check.counts(P[k])
	end
	log(string.format("vacant (stand-in) piers: instances %d %d %d %d, parts %d %d %d %d", inst[1], inst[2], inst[3], inst[4], parts[1], parts[2], parts[3], parts[4]))

	----------------------------------------------------------------------------------
	-- T5a stand-in content
	----------------------------------------------------------------------------------
	local vacantRec = {}
	for k = 1, 4 do
		local p, persona = P[k], Pier.standIns[k]
		local off = Lots.offset(k)
		vacantRec[k] = rec(p, off, { Rev = true })
		local fish = (not persona.empty) and persona.fish or {}
		ok(#p.Exhibits:GetChildren() == #fish, "T5 stand-in exhibits " .. k, #p.Exhibits:GetChildren())
		for i, id in ipairs(fish) do
			local ex = p.Exhibits:FindFirstChild("Exhibit" .. i)
			ok(ex and ex:GetAttribute("SpeciesId") == id and ex:GetAttribute("Tier") == persona.tiers[i], "T5 stand-in exhibit " .. k .. "/" .. i)
			local plate = p.Aquarium.Plates:FindFirstChild("Plate" .. i)
			ok(plate and plate:GetAttribute("Lit") == true, "T5 stand-in plate lit " .. k .. "/" .. i)
			if ex and ex:FindFirstChild("Fish") then
				local at = ex.Fish:GetPivot().Position
				local home = w.Config.tankHome(i) + off
				local tank = w.Config.layout.tank
				ok(math.abs(at.X - home.X) < 6 and math.abs(at.Z - home.Z) < 6 and math.abs(at.X - (tank.center.X + off.X)) <= tank.size.X * 0.5, "T5 stand-in fish in its own tank " .. k .. "/" .. i, tostring(at))
			end
		end
		ok(p.Training.Rig:GetAttribute("Level") == (persona.empty and 1 or persona.rig), "T5 stand-in rig level " .. k)
		ok(p.Station.Bar:GetAttribute("Level") == (persona.empty and 1 or persona.slam), "T5 stand-in bar level " .. k)
		ok(p.Shop:GetAttribute("Bait") == (persona.empty and 0 or persona.bait), "T5 stand-in bait " .. k)
		ok(p.PlotSign.Board.Gui.Text.Text == (persona.empty and "EMPTY PLOT" or (persona.owner .. "'s Plot")), "T5 stand-in sign " .. k, p.PlotSign.Board.Gui.Text.Text)
		ok(p.PlotSign.Board.GuiBack.Text.Text == p.PlotSign.Board.Gui.Text.Text, "T5 sign back " .. k)
		ok(p.Shop.Counter:GetAttribute("OwnerUserId") == 0 and p.Pads.PadGym:GetAttribute("OwnerUserId") == 0, "T5 vacant counter / pad OwnerUserId 0 " .. k)
		ok(p.Spawn.Enabled == (k == 1), "T5 vacant spawn pad enabled on lot 1 only " .. k)
	end
	task.wait()

	----------------------------------------------------------------------------------
	-- T2 owned (cleared) lots: pier k = pier 1 + offset
	----------------------------------------------------------------------------------
	for k = 1, 4 do
		ok(Pier.setOwner(k, 9000, "Tester") == true, "T2 setOwner returns true " .. k)
		ok(P[k]:GetAttribute("OwnerUserId") == 9000 and Pier.owner(k) == 9000 and Pier.isVacant(k) == false, "T2 owner stamped " .. k)
		ok(P[k].Shop.Counter:GetAttribute("OwnerUserId") == 9000 and P[k].Pads.PadTank:GetAttribute("OwnerUserId") == 9000, "T2 counter / pads stamped " .. k)
		ok(#P[k].Exhibits:GetChildren() == 0, "T2 tank empty " .. k)
		ok(P[k].Spawn.Enabled == true and P[k].Spawn.Neutral == true, "T2 owned spawn pad enabled " .. k)
		ok(P[k].Training.Rig:GetAttribute("Level") == 1 and P[k].Station.Bar:GetAttribute("Level") == 1 and P[k].Shop:GetAttribute("Bait") == 0, "T2 level-1 bar and rig, bare stall " .. k)
		ok(P[k].PlotSign.Board.Gui.Text.Text == "Tester's Plot", "T2 sign " .. k, P[k].PlotSign.Board.Gui.Text.Text)
		for i = 1, 12 do
			local plate = P[k].Aquarium.Plates:FindFirstChild("Plate" .. i)
			ok(plate and plate:GetAttribute("Lit") == false, "T2 plate dark " .. k .. "/" .. i)
		end
	end
	local ownedRec = {}
	for k = 1, 4 do
		ownedRec[k] = rec(P[k], Lots.offset(k), { Lot = true, Rev = true })
		inst[k], parts[k] = Check.counts(P[k])
	end
	log(string.format("owned (bare) piers: instances %d %d %d %d, parts %d %d %d %d; records per pier %d", inst[1], inst[2], inst[3], inst[4], parts[1], parts[2], parts[3], parts[4], #ownedRec[1]))
	log("pier 1 by child (instances/parts): " .. Check.breakdown(P[1], 20))
	for k = 2, 4 do
		local n, text = Check.diff(ownedRec[1], ownedRec[k])
		ok(n == 0 and #ownedRec[1] == #ownedRec[k], "T2 pier " .. k .. " = pier 1 + offset (every instance)", n .. " differences\n" .. text)
		-- exact offsets, part by part
		local a, b = P[1]:GetDescendants(), P[k]:GetDescendants()
		local worst, count = 0, 0
		if #a == #b then
			for i = 1, #a do
				if a[i]:IsA("BasePart") then
					count = count + 1
					local d = (b[i].Position - a[i].Position - Lots.offset(k)).Magnitude
					if d > worst then
						worst = d
					end
				end
			end
		end
		ok(#a == #b and worst < 1e-4, "T2 exact offset of every part, pier " .. k, "worst " .. worst)
		log(string.format("pier %d: %d parts compared with pier 1, largest position error %.6f", k, count, worst))
	end
	task.wait()

	----------------------------------------------------------------------------------
	-- T3 lot 1 against the PierBuilder from before phase 18
	----------------------------------------------------------------------------------
	if src.oldPier and not skip.T3 then
		local wo = Rig.world({ pier = src.oldPier, old = true })
		local oldOcean = wo.Pier.build()
		local oldPier = oldOcean.Piers.Pier1
		local oi, op = Check.counts(oldPier)
		log(string.format("old Pier1: instances %d, parts %d", oi, op))
		local function signText(d)
			local n = d.Parent and d.Parent.Parent
			return n ~= nil and n.Name == "Board" and n.Parent ~= nil and n.Parent.Name == "PlotSign"
		end
		local a = rec(oldPier, Vector3.zero, { Lot = true, Rev = true, OwnerUserId = true }, signText)
		local b = rec(P[1], Vector3.zero, { Lot = true, Rev = true, OwnerUserId = true }, signText)
		local n, text = Check.diff(a, b)
		ok(n == 0 and #a == #b, "T3 owned lot 1 = the old Pier1 (all but Lot / OwnerUserId / Rev / the name on the sign)", n .. " differences\n" .. text)

		-- the old server: module-level calls only, never setOwner
		local wl = Rig.world({ pier = src.pier })
		local lo = wl.Pier.build(wl.holder)
		local calls = {
			{ "setExhibit", 1, "01-Sunstar-Koi", { size = "Large", mutation = "Gilded", tier = 2, tierName = "Uncommon" } },
			{ "setDisc", 1, true },
			{ "setExhibit", 3, "18-Wildtide-Stag", { tier = 1 } },
			{ "setDisc", 3, true },
			{ "setExhibit", 10, "09-Daybreak-Manta" },
			{ "setDisc", 10, true },
			{ "setMedallion", true },
			{ "setRigTier", 4 },
			{ "setBait", 3, 5 },
			{ "setSlamLevel", 6 },
			{ "setDial", 120 },
			{ "setSign", "12 reps to Serpent Roar" },
			{ "setCoralTease", true },
		}
		for _, c in ipairs(calls) do
			wo.Pier[c[1]](table.unpack(c, 2))
			wl.Pier[c[1]](table.unpack(c, 2))
		end
		local lp = lo.Piers.Pier1
		ok(lp:GetAttribute("OwnerUserId") == 0 and lp.Shop.Counter:GetAttribute("OwnerUserId") == nil and lp.Pads.PadBait:GetAttribute("OwnerUserId") == nil, "T3 legacy lot 1: no owner attributes on counter / pads")
		ok(wl.Pier.isVacant(1) == false, "T3 legacy lot 1 is not vacant")
		ok(lp.Spawn.Enabled == true and lo.Piers.Pier2.Spawn.Enabled == false and lo.Piers.Pier3.Spawn.Enabled == false and lo.Piers.Pier4.Spawn.Enabled == false, "T3 legacy: only lot 1's spawn pad is enabled")
		a = rec(oldPier, Vector3.zero, { Lot = true, Rev = true })
		b = rec(lp, Vector3.zero, { Lot = true, Rev = true })
		a[1], b[1] = "", "" -- the pier model itself: Lot / OwnerUserId are new
		n, text = Check.diff(a, b)
		ok(n == 0 and #a == #b, "T3 old-server calls on the new PierBuilder = the same calls on the old one (lot 1, every instance)", n .. " differences\n" .. text)
		ok(lp.PlotSign.Board.Gui.Text.Text == "YOUR PLOT", "T3 legacy sign (nobody in Edit)", lp.PlotSign.Board.Gui.Text.Text)
		for k = 2, 4 do
			ok(lo.Piers["Pier" .. k]:GetAttribute("OwnerUserId") == 0 and wl.Pier.isVacant(k), "T3 legacy: lot " .. k .. " still vacant")
		end
		-- setOwner(1, nil) brings the stand-in back
		wl.Pier.setOwner(1, nil)
		local c = rec(lp, Vector3.zero, { Rev = true })
		n, text = Check.diff(vacantRec[1], c)
		ok(n == 0, "T3 legacy lot 1 vacated = the stand-in of a fresh build", n .. " differences\n" .. text)
		Rig.done(wl)
		Rig.done(wo)
	end
	task.wait()

	----------------------------------------------------------------------------------
	-- T4 isolation: every call changes its own lot only
	----------------------------------------------------------------------------------
	local function hashes()
		local h = {}
		for k = 1, 4 do
			h[k] = Check.hash(rec(P[k], Vector3.zero))
		end
		return h
	end
	local before = hashes()
	local ops = 0
	local function step(name, k, changes, fn)
		fn()
		local after = hashes()
		ops = ops + 1
		for j = 1, 4 do
			if j ~= k then
				ok(after[j] == before[j], "T4 " .. name .. " on lot " .. k .. " left lot " .. j .. " alone")
			end
		end
		if changes ~= nil then
			ok((after[k] ~= before[k]) == changes, "T4 " .. name .. " on lot " .. k .. (changes and " changed it" or " changed nothing"))
		end
		before = after
	end
	for _, k in ipairs(skip.T4 and {} or (src.t4lots or { 1, 2, 3, 4 })) do
		local h = Pier.forLot(k)
		ok(h.lot == k and h.offset == Lots.offset(k), "T4 forLot(k).lot / .offset " .. k)
		step("setExhibit", k, true, function() h.setExhibit(2, "03-Thunderpuff", { tier = 3 }) end)
		local ex = P[k].Exhibits:FindFirstChild("Exhibit2")
		ok(ex and Lots.at(ex.Fish:GetPivot().Position) == k, "T4 exhibit stands in lot " .. k)
		step("setDisc", k, true, function() h.setDisc(2, true) end)
		step("setMedallion", k, true, function() h.setMedallion(true) end)
		step("setSign", k, true, function() h.setSign("sign " .. k) end)
		step("setDial", k, false, function() h.setDial(40) end)
		step("setCoralTease", k, true, function() h.setCoralTease(true) end)
		step("setRigTier", k, true, function() h.setRigTier(4) end)
		ok(Lots.at(P[k].Training.Rig.Bar.Position) == k and Lots.at(P[k].Training.Rig.Look:GetPivot().Position) == k, "T4 rig stands in lot " .. k)
		step("setSlamLevel", k, true, function() h.setSlamLevel(7) end)
		ok(Lots.at(P[k].Station.Bar.Shaft.Position) == k and Lots.at(P[k].Station.Bar.Look:GetPivot().Position) == k, "T4 bar stands in lot " .. k)
		step("setBait", k, true, function() h.setBait(3, 5) end)
		step("setStallOwner", k, true, function() h.setStallOwner(123) end)
		step("setPlotName", k, true, function() h.setPlotName("Name " .. k) end)
		ok(P[k].PlotSign.Board.Gui.Text.Text == "Name " .. k, "T4 setPlotName text " .. k)
		step("setPlotName(nil)", k, true, function() h.setPlotName(nil) end)
		ok(P[k].PlotSign.Board.Gui.Text.Text == "Tester's Plot", "T4 setPlotName(nil) = the owner's name " .. k, P[k].PlotSign.Board.Gui.Text.Text)
		step("setExhibit(nil)", k, true, function() h.setExhibit(2, nil) end)
		step("setOwner(same)", k, true, function() Pier.setOwner(k, 9000, "Tester Two") end)
		ok(P[k].Training.Rig:GetAttribute("Level") == 4 and P[k].PlotSign.Board.Gui.Text.Text == "Tester Two's Plot", "T4 setOwner(same owner) keeps the lot, renews the name " .. k)
		step("setOwner(nil)", k, true, function() ok(Pier.setOwner(k, nil) == true, "T4 setOwner(nil) true") end)
		ok(P[k]:GetAttribute("OwnerUserId") == 0 and Pier.owner(k) == nil and Pier.isVacant(k), "T4 vacated " .. k)
		local n, text = Check.diff(vacantRec[k], rec(P[k], Lots.offset(k), { Rev = true }))
		ok(n == 0, "T4 vacated lot " .. k .. " = its stand-in of a fresh build", n .. " differences\n" .. text)
		step("setOwner(other)", k, true, function() h.setOwner(-(70 + k), nil) end)
		ok(P[k]:GetAttribute("OwnerUserId") == -(70 + k) and #P[k].Exhibits:GetChildren() == 0 and P[k].PlotSign.Board.Gui.Text.Text == "Player's Plot", "T4 a (Studio, negative) owner " .. k, P[k].PlotSign.Board.Gui.Text.Text)
		step("setOwner(another)", k, true, function() h.setRigTier(9) Pier.setOwner(k, 500 + k, "Fresh") end)
		ok(P[k].Training.Rig:GetAttribute("Level") == 1 and P[k].PlotSign.Board.Gui.Text.Text == "Fresh's Plot", "T4 a new owner gets a cleared lot " .. k)
		task.wait()
	end
	if not skip.T4 and not src.t4lots then
	-- module level = lot 1 (owned by 501 now)
	step("module setExhibit", 1, true, function() Pier.setExhibit(4, "07-Moonbow-Tang") end)
	step("module setDisc", 1, true, function() Pier.setDisc(4, true) end)
	step("module setRigTier", 1, true, function() Pier.setRigTier(11) end)
	step("module setSlamLevel", 1, true, function() Pier.setSlamLevel(12) end)
	step("module setBait", 1, true, function() Pier.setBait("kelp_roll", 4) end)
	step("module setSign", 1, true, function() Pier.setSign("module") end)
	step("module setMedallion", 1, true, function() Pier.setMedallion(true) end)
	step("module setCoralTease", 1, true, function() Pier.setCoralTease(true) end)
	step("module setPlotName", 1, true, function() Pier.setPlotName("Mod") end)
	step("module setStallOwner", 1, true, function() Pier.setStallOwner(42) end)
	ok(P[1]:GetAttribute("OwnerUserId") == 501, "T4 module-level calls on an owned lot 1 keep its owner")
	end
	log("T4 isolation steps: " .. ops)

	----------------------------------------------------------------------------------
	-- T7 arguments
	----------------------------------------------------------------------------------
	ok(Pier.setOwner(0, 5) == false and Pier.setOwner(5, 5) == false and Pier.setOwner("x", 5) == false and Pier.setOwner(1.5, 5) == false, "T7 setOwner refuses what is not a lot")
	ok(not pcall(Pier.forLot, 0) and not pcall(Pier.forLot, 5) and not pcall(Pier.forLot, nil), "T7 forLot errors for what is not a lot")
	ok(Pier.lotCount == 4, "T7 lotCount")
	for _, name in ipairs({ "setExhibit", "setDisc", "setMedallion", "setSign", "setDial", "setCoralTease", "setRigTier", "setSlamLevel", "setBait", "setStallOwner", "setPlotName" }) do
		ok(type(Pier[name]) == "function" and type(Pier.forLot(3)[name]) == "function", "T7 " .. name .. " at module level and in forLot")
	end
	ok(type(Pier.buildPlotShell) == "function", "T7 buildPlotShell kept")
	local shell = Pier.buildPlotShell(w.holder, Vector3.new(200, 0, 0), { title = "X", exhibits = { "01-Sunstar-Koi" } })
	ok(shell and shell:FindFirstChild("PlotFloor") and math.abs(shell.PlotFloor.Position.X - 200) < 1e-3, "T7 buildPlotShell still builds at its offset")
	if shell then
		shell:Destroy()
	end

	----------------------------------------------------------------------------------
	-- T6 build() twice
	----------------------------------------------------------------------------------
	if not skip.T6 then
	Pier.setOwner(1, nil)
	Pier.setOwner(3, nil)
	Pier.setOwner(4, nil)
	Pier.setOwner(2, 55, "Bo")
	Pier.forLot(2).setExhibit(1, "01-Sunstar-Koi")
	local o2 = Pier.build(w.holder)
	ok(ocean.Parent == nil and o2.Parent == w.holder and #w.holder:GetChildren() == 1, "T6 build replaces the Ocean folder")
	local R1 = {}
	for k = 1, 4 do
		P[k] = o2.Piers["Pier" .. k]
		R1[k] = rec(P[k], Vector3.zero)
	end
	ok(P[2]:GetAttribute("OwnerUserId") == 55 and #P[2].Exhibits:GetChildren() == 0 and P[2].PlotSign.Board.Gui.Text.Text == "Bo's Plot" and P[2].Shop.Counter:GetAttribute("OwnerUserId") == 55, "T6 an owned lot comes back bare and owned")
	for _, k in ipairs({ 1, 3, 4 }) do
		local n, text = Check.diff(vacantRec[k], rec(P[k], Lots.offset(k), { Rev = true }))
		ok(n == 0, "T6 rebuilt vacant lot " .. k .. " = its stand-in", n .. " differences\n" .. text)
	end
	local o3 = Pier.build(w.holder)
	ok(#w.holder:GetChildren() == 1 and #o3.Piers:GetChildren() == 4, "T6 third build: one Ocean, four piers")
	for k = 1, 4 do
		P[k] = o3.Piers["Pier" .. k]
		local n, text = Check.diff(R1[k], rec(P[k], Vector3.zero))
		ok(n == 0, "T6 build twice: pier " .. k .. " identical (every instance, Rev included)", n .. " differences\n" .. text)
		ok(Pier.pier(k) == P[k], "T6 pier(k) follows the rebuild " .. k)
	end
	end
	task.wait()

	----------------------------------------------------------------------------------
	-- T8 / T9 the hub: no stand-in plots, nothing overlapping the four piers; counts
	----------------------------------------------------------------------------------
	if src.hub and not skip.T8 then
		for k = 1, 4 do
			Pier.setOwner(k, 9000, "Tester") -- bare piers for the overlap check
		end
		local wh = Rig.world({ hub = src.hub })
		local hub = Rig.hub(wh)
		local lots = hub:FindFirstChild("Lots")
		ok(lots ~= nil and #lots:GetDescendants() == 0, "T8 Hub.Lots is empty", lots and #lots:GetDescendants())
		local bad = 0
		for _, d in ipairs(hub:GetDescendants()) do
			if d.Name == "PlotShell" or d.Name == "PullUpRig" or d.Name == "OwnerLabel" or d.Name == "ClaimSign" or string.match(d.Name, "^Lot%d$") then
				bad = bad + 1
			end
		end
		ok(bad == 0, "T8 no stand-in plot pieces in the hub", bad)
		local hi, hp = Check.counts(hub)
		log(string.format("new Hub: instances %d, parts %d  [%s]", hi, hp, Check.breakdown(hub, 10)))
		local ti, tp = 0, 0
		for k = 1, 4 do
			local a, b = Check.counts(P[k])
			ti, tp = ti + a + 1, tp + b
		end
		log(string.format("new world (Hub + 4 bare piers): instances %d, parts %d", hi + ti + 3, hp + tp))
		-- overlaps: hub parts against every pier part
		local hubParts = {}
		for _, d in ipairs(hub:GetDescendants()) do
			if d:IsA("BasePart") then
				local lo, hiV = Check.aabb(d)
				if hiV.Z > -22 and lo.Z < 52 and hiV.Y > -18 and lo.Y < 16 and hiV.X > -70 and lo.X < 112 then
					hubParts[#hubParts + 1] = { d, lo, hiV }
				end
			end
		end
		log("hub parts near the lots: " .. #hubParts)
		local EPS = 0.03
		for k = 1, 4 do
			local hits, n = {}, 0
			local list = P[k]:GetDescendants()
			for i, d in ipairs(list) do
				if d:IsA("BasePart") then
					local lo, hiV = Check.aabb(d)
					for _, hpart in ipairs(hubParts) do
						local l2, h2 = hpart[2], hpart[3]
						if math.min(hiV.X, h2.X) - math.max(lo.X, l2.X) > EPS and math.min(hiV.Y, h2.Y) - math.max(lo.Y, l2.Y) > EPS and math.min(hiV.Z, h2.Z) - math.max(lo.Z, l2.Z) > EPS then
							n = n + 1
							local sub = d.Parent == P[k] and d.Name or d:GetFullName():match("Pier%d%.([^%.]+)")
							local key = hpart[1].Parent.Name .. "." .. hpart[1].Name .. " x " .. tostring(sub) .. "." .. d.Name
							hits[key] = (hits[key] or 0) + 1
						end
					end
				end
				if i % 400 == 0 then
					task.wait()
				end
			end
			local keys = {}
			for key, c in pairs(hits) do
				keys[#keys + 1] = key .. " (" .. c .. ")"
			end
			table.sort(keys)
			log("overlaps hub x pier " .. k .. ": " .. n .. (n > 0 and ("\n    " .. table.concat(keys, "\n    ")) or ""))
			Suite.overlaps = Suite.overlaps or {}
			Suite.overlaps[k] = n
		end
		Rig.done(wh)
		task.wait()
	end
	if src.oldHub and src.oldPier and not skip.T9 then
		local wo = Rig.world({ pier = src.oldPier, hub = src.oldHub, old = true })
		local oo = wo.Pier.build()
		local hub = Rig.hub(wo)
		local hi, hp = Check.counts(hub)
		local oi, op = Check.counts(oo)
		local lots = hub:FindFirstChild("Lots")
		local li, lp = Check.counts(lots)
		log(string.format("old Hub: instances %d, parts %d  [%s]", hi, hp, Check.breakdown(hub, 10)))
		log(string.format("old Hub.Lots (three stand-in plots): instances %d, parts %d  [%s]", li, lp, Check.breakdown(lots, 5)))
		log(string.format("old world (Hub + Ocean with Pier1): instances %d, parts %d", hi + oi + 2, hp + op))
		Rig.done(wo)
	end

	Rig.done(w)
	table.insert(out, 1, string.format("World18 suite: %d passed, %d failed (%.1f s)", pass, fail, os.clock() - clock0))
	return table.concat(out, "\n")
end

return Suite
