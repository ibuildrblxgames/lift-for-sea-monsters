--!nonstrict
-- Lots18Verify.World: CONTRACT18 points 3 and 4 against the LIVE builders (clones of
-- ServerScriptService.Ocean.PierBuilder / HubBuilder, required beside a sandbox of the server), and
-- the server driving the REAL PierBuilder end to end (group E).
-- The builders write into the Edit Workspace: everything built here is removed again at the end
-- (Workspace = what it was before, normally Terrain + Camera), whatever happens in between.
return function(ctx)
	local T, K = ctx.T, ctx.K
	local OFF = K.OFFSETS
	local CollectionService = game:GetService("CollectionService")

	local GROUPS = { "W1", "W2", "W3", "W4", "W5", "W6", "W7", "W8", "W9", "E1", "E2" }
	local any = false
	for _, name in ipairs(GROUPS) do
		any = any or T.wanted(name .. " ")
	end
	if not any then
		return
	end

	local builders = ctx.builders
	if builders == nil or builders:FindFirstChild("PierBuilder") == nil then
		T.note("W/E SKIPPED: no PierBuilder in the builders folder")
		return
	end
	-- never build over somebody else's preview
	local waited = 0
	while (workspace:FindFirstChild("Ocean") or workspace:FindFirstChild("Hub")) and waited < 20 do
		task.wait(2)
		waited += 2
	end
	if workspace:FindFirstChild("Ocean") or workspace:FindFirstChild("Hub") then
		T.note("W/E SKIPPED: Workspace.Ocean / Workspace.Hub exist in Edit (another job's preview?); the world checks build into the Workspace and were not run")
		return
	end
	local keep = {}
	for _, child in ipairs(workspace:GetChildren()) do
		keep[child] = true
	end

	local env = { folder = nil, PB = nil, HB = nil }
	local function cleanup()
		if env.world then
			pcall(env.world.close)
		end
		for _, child in ipairs(workspace:GetChildren()) do
			if not keep[child] and not child:IsA("Terrain") and not child:IsA("Camera") then
				pcall(function()
					child:Destroy()
				end)
			end
		end
		if env.folder then
			env.folder:Destroy()
		end
	end

	local function piersFolder()
		local ocean = workspace:FindFirstChild("Ocean")
		return ocean and ocean:FindFirstChild("Piers") or nil
	end
	local function pier(k)
		local piers = piersFolder()
		return piers and piers:FindFirstChild("Pier" .. k) or nil
	end

	-- the exact state of one instance as text (isolation: the same instance before / after)
	local function stateOf(inst)
		local parts = { inst.ClassName, inst.Name }
		if inst:IsA("BasePart") then
			parts[#parts + 1] = tostring(inst.CFrame)
			parts[#parts + 1] = tostring(inst.Size)
			parts[#parts + 1] = tostring(inst.Color)
			parts[#parts + 1] = inst.Material.Name
			parts[#parts + 1] = tostring(inst.Transparency)
		elseif inst:IsA("TextLabel") or inst:IsA("TextButton") then
			parts[#parts + 1] = inst.Text
			parts[#parts + 1] = tostring(inst.Visible)
			parts[#parts + 1] = tostring(inst.TextColor3)
		elseif inst:IsA("ImageLabel") then
			parts[#parts + 1] = inst.Image
			parts[#parts + 1] = tostring(inst.Visible)
		elseif inst:IsA("Light") then
			parts[#parts + 1] = tostring(inst.Enabled) .. tostring(inst.Color) .. tostring(inst.Brightness)
		elseif inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("LayerCollector") then
			parts[#parts + 1] = tostring(inst.Enabled)
		elseif inst:IsA("Decal") then
			parts[#parts + 1] = inst.Texture .. tostring(inst.Transparency)
		elseif inst:IsA("SpecialMesh") then
			parts[#parts + 1] = tostring(inst.Scale)
		elseif inst:IsA("Attachment") then
			parts[#parts + 1] = tostring(inst.WorldPosition)
		end
		local attributes = inst:GetAttributes()
		if next(attributes) ~= nil then
			local names = {}
			for name in pairs(attributes) do
				names[#names + 1] = name
			end
			table.sort(names)
			for _, name in ipairs(names) do
				parts[#parts + 1] = name .. "=" .. tostring(attributes[name])
			end
		end
		local tags = inst:GetTags()
		if #tags > 0 then
			table.sort(tags)
			parts[#parts + 1] = "#" .. table.concat(tags, "#")
		end
		return table.concat(parts, "|")
	end

	local function photo(k)
		local model = pier(k)
		local list = {}
		if model then
			list[1] = stateOf(model)
			for i, inst in ipairs(model:GetDescendants()) do
				list[i + 1] = stateOf(inst)
			end
		end
		return list
	end
	local function photos()
		local all = {}
		for k = 1, 4 do
			all[k] = photo(k)
		end
		return all
	end
	local function samePhoto(a, b)
		if #a ~= #b then
			return false, "descendants " .. #a - 1 .. " -> " .. #b - 1
		end
		for i = 1, #a do
			if a[i] ~= b[i] then
				return false, string.sub(a[i], 1, 150) .. "  ->  " .. string.sub(b[i], 1, 150)
			end
		end
		return true
	end

	-- do fn() (an operation meant for lot k, or for no lot at all when k = 0): no instance of any
	-- other pier changes; returns whether lot k changed
	local cache = nil
	local function invalidate()
		cache = nil
	end
	local function isolated(label, k, fn, mustChange)
		local before = cache or photos()
		local ok, err = pcall(fn)
		task.wait()
		local after = photos()
		cache = after
		T.ok(ok, label .. ": runs without an error", tostring(err))
		for j = 1, 4 do
			if j ~= k then
				local same, what = samePhoto(before[j], after[j])
				T.ok(same, label .. ": Pier" .. j .. " is untouched", what)
			end
		end
		local changed = k ~= 0 and not samePhoto(before[k], after[k])
		if mustChange then
			T.ok(changed, label .. ": Pier" .. k .. " changes", "no instance of Pier" .. k .. " changed")
		end
		return changed
	end

	-- lot-relative records of a pier for a numeric comparison with another pier
	-- (phase 22, SERVER job) presentation attributes added on purpose since phase 18: the tank's habitat
	-- scale (phase 20: HabitatScale, ShownLength, FloorHits), the exhibit's name and featured mark and
	-- the record plaque's text (phase 22: Name, Featured, RecordKey / RecordTitle / RecordText /
	-- RecordSpecies / RecordTier)
	local EXEMPT = { Lot = true, OwnerUserId = true, Rev = true, HabitatScale = true, ShownLength = true, FloorHits = true, Name = true, Featured = true, RecordKey = true, RecordTitle = true, RecordText = true, RecordSpecies = true, RecordTier = true }
	local function capture(model, offsetX)
		local records, byPath = {}, {}
		local function visit(inst, path)
			local rec = { path = path, class = inst.ClassName, inst = inst }
			if inst:IsA("BasePart") then
				local cf = inst.CFrame
				rec.num = { cf.X - offsetX, cf.Y, cf.Z, inst.Size.X, inst.Size.Y, inst.Size.Z, cf.LookVector.X, cf.LookVector.Y, cf.LookVector.Z, cf.UpVector.X, cf.UpVector.Y, cf.UpVector.Z, inst.Transparency, inst.Color.R, inst.Color.G, inst.Color.B }
				rec.txt = inst.Material.Name
			elseif inst:IsA("TextLabel") or inst:IsA("TextButton") then
				rec.txt = inst.Text
			elseif inst:IsA("Attachment") then
				local wp = inst.WorldPosition
				rec.num = { wp.X - offsetX, wp.Y, wp.Z }
			elseif inst:IsA("Light") then
				rec.txt = tostring(inst.Enabled)
			end
			local attributes = inst:GetAttributes()
			local names = {}
			for name in pairs(attributes) do
				if not EXEMPT[name] then
					names[#names + 1] = name
				end
			end
			if #names > 0 then
				table.sort(names)
				local parts = {}
				for _, name in ipairs(names) do
					local value = attributes[name]
					if typeof(value) == "number" then
						parts[#parts + 1] = name .. "=" .. string.format("%.3f", value)
					elseif typeof(value) == "Vector3" then
						-- a point of the lot (moved with it) or a size (the same on every lot): compared apart
						rec.vecs = rec.vecs or {}
						rec.vecs[name] = value
						parts[#parts + 1] = name .. "=<Vector3>"
					else
						parts[#parts + 1] = name .. "=" .. tostring(value)
					end
				end
				rec.attrs = table.concat(parts, ";")
			end
			local tags = inst:GetTags()
			if #tags > 0 then
				table.sort(tags)
				rec.tags = table.concat(tags, ",")
			end
			records[#records + 1] = rec
			byPath[path] = byPath[path] or {}
			table.insert(byPath[path], rec)
			for _, child in ipairs(inst:GetChildren()) do
				visit(child, path .. "/" .. child.Name)
			end
		end
		visit(model, "")
		return { records = records, byPath = byPath, offsetX = offsetX }
	end

	local FIELD = { "x", "y", "z", "sizeX", "sizeY", "sizeZ", "lookX", "lookY", "lookZ", "upX", "upY", "upZ", "transparency", "r", "g", "b" }
	-- compare two captures: number of compared instances, list of difference texts
	local function compare(a, b, nameA, nameB, limit)
		local diffs, total, compared = {}, 0, 0
		local function add(text)
			total += 1
			if #diffs < (limit or 10) then
				diffs[#diffs + 1] = text
			end
		end
		for path, listA in pairs(a.byPath) do
			local listB = b.byPath[path]
			if listB == nil then
				add(nameB .. " has no '" .. path .. "' (" .. nameA .. " has " .. #listA .. ")")
			elseif #listA ~= #listB then
				add("'" .. path .. "': " .. #listA .. " in " .. nameA .. ", " .. #listB .. " in " .. nameB)
			else
				for i, ra in ipairs(listA) do
					local rb = listB[i]
					compared += 1
					if ra.class ~= rb.class then
						add("'" .. path .. "' is a " .. ra.class .. " in " .. nameA .. ", a " .. rb.class .. " in " .. nameB)
					elseif string.find(path, "^/Exhibits/[^/]+/") ~= nil then
						-- the inside of a creature model is posed with random jitter by FishFactory: its
						-- instances by path and class, and their place within 2 studs (the exhibit itself in full)
						if ra.num and rb.num then
							for f = 1, 3 do
								if math.abs(ra.num[f] - rb.num[f]) > 2 then
									add(string.format("'%s' %s: %.2f in %s, %.2f in %s (lot-relative; a creature part more than 2 studs off)", path, FIELD[f], ra.num[f], nameA, rb.num[f], nameB))
									break
								end
							end
						end
					else
						if ra.num and rb.num then
							for f = 1, #ra.num do
								if math.abs(ra.num[f] - rb.num[f]) > 0.011 then
									add(string.format("'%s' %s: %.3f in %s, %.3f in %s (lot-relative)", path, FIELD[f] or tostring(f), ra.num[f], nameA, rb.num[f], nameB))
									break
								end
							end
						end
						if ra.txt ~= rb.txt then
							add("'" .. path .. "': " .. tostring(ra.txt) .. " in " .. nameA .. ", " .. tostring(rb.txt) .. " in " .. nameB)
						end
						if ra.attrs ~= rb.attrs then
							add("'" .. path .. "' attributes: " .. tostring(ra.attrs) .. " in " .. nameA .. ", " .. tostring(rb.attrs) .. " in " .. nameB)
						elseif ra.vecs then
							for name, va in pairs(ra.vecs) do
								local d = rb.vecs[name] - va
								local moved = Vector3.new(d.X - (b.offsetX - a.offsetX), d.Y, d.Z)
								if d.Magnitude > 0.02 and moved.Magnitude > 0.02 then
									add("'" .. path .. "' attribute " .. name .. ": " .. tostring(va) .. " in " .. nameA .. ", " .. tostring(rb.vecs[name]) .. " in " .. nameB .. " (neither the same nor moved with the lot)")
								end
							end
						end
						if ra.tags ~= rb.tags then
							add("'" .. path .. "' tags: " .. tostring(ra.tags) .. " in " .. nameA .. ", " .. tostring(rb.tags) .. " in " .. nameB)
						end
					end
				end
			end
		end
		for path, listB in pairs(b.byPath) do
			-- (phase 22, SERVER job) the record plaque (CONTRACT22 decision 3) is NEW on every lot: the builder
			-- from before phase 18 had none (judged only against that old builder)
			local newPlaque = string.find(path, "^/RecordPlaque") ~= nil and string.find(nameA, "old", 1, true) ~= nil
			if a.byPath[path] == nil and not newPlaque then
				add(nameA .. " has no '" .. path .. "' (" .. nameB .. " has " .. #listB .. ")")
			end
		end
		return compared, diffs, total
	end

	local function countParts(model)
		local n = 0
		for _, inst in ipairs(model:GetDescendants()) do
			if inst:IsA("BasePart") then
				n += 1
			end
		end
		return n
	end

	-- the same visible state on a lot through a table of setters (forLot(k), or the module = lot 1)
	local KOI, SECOND = "01-Sunstar-Koi", nil
	local function dress(set, userId)
		set.setExhibit(1, KOI, { size = "Standard", mutation = "Natural", tier = 1, tierName = "Common" })
		set.setExhibit(2, SECOND, { size = "Large", mutation = "Gilded", tier = 3, tierName = "Rare" })
		set.setDisc(1, true)
		set.setDisc(2, true)
		set.setMedallion(true)
		set.setSign("42 reps to Coral Crush")
		set.setDial(7)
		set.setCoralTease(true)
		set.setRigTier(4)
		set.setSlamLevel(3)
		set.setBait(2, 3)
		set.setStallOwner(userId)
		set.setPlotName("Tester's Plot")
	end

	local function texts(root)
		local list = {}
		if root then
			for _, inst in ipairs(root:GetDescendants()) do
				if inst:IsA("TextLabel") and inst.Text ~= "" then
					list[#list + 1] = inst.Text
				end
			end
		end
		return list
	end
	local function exhibitCount(model)
		local exhibits = model and model:FindFirstChild("Exhibits")
		local n, ids = 0, {}
		if exhibits then
			for _, child in ipairs(exhibits:GetChildren()) do
				local id = child:GetAttribute("SpeciesId")
				if id ~= nil then
					n += 1
					ids[#ids + 1] = tostring(id)
				end
			end
		end
		table.sort(ids)
		return n, table.concat(ids, ",")
	end
	local function litPlates(model)
		local n = 0
		for _, inst in ipairs(model:GetDescendants()) do
			if inst:GetAttribute("Lit") == true and inst:GetAttribute("Spare") ~= true then
				n += 1
			end
		end
		return n
	end
	local function level(model, a, b)
		local node = model and model:FindFirstChild(a)
		node = node and node:FindFirstChild(b)
		return node and node:GetAttribute("Level") or nil
	end

	local okAll, errAll = xpcall(function()
		-- what Pier1 was before phase 18 (this checker's clone of the old builder), in a fixed state
		local old = ctx.home:FindFirstChild("Old17")
		local oldCapture, oldParts, oldChildren = nil, nil, nil
		env.folder = ctx.H.sandbox(ctx.server, ctx.shared)
		do
			local config = require(env.folder.Config)
			local zone = config.tuning.zones[1]
			SECOND = config.creatures[zone.id][3].id
		end
		if old and old:FindFirstChild("PierBuilder") and (T.wanted("W8 ") or T.wanted("W1 ")) then
			local OLD = require(old.PierBuilder:Clone())
			OLD.build()
			task.wait()
			dress(OLD, 9001)
			task.wait()
			local model = pier(1)
			oldCapture = capture(model, 0)
			oldParts = countParts(model)
			oldChildren = {}
			for _, child in ipairs(model:GetChildren()) do
				oldChildren[#oldChildren + 1] = child.Name .. ":" .. child.ClassName
			end
			table.sort(oldChildren)
			for _, rec in ipairs(oldCapture.records) do
				rec.inst = nil
			end
			workspace.Ocean:Destroy()
			task.wait()
		end

		-- the live builders beside a sandbox of the server
		if not env.folder:FindFirstChild("Lots") then
			local source = ctx.shared:FindFirstChild("Lots") or game:GetService("ReplicatedStorage").Ocean:FindFirstChild("Lots")
			if source then
				source:Clone().Parent = env.folder
			end
		end
		for _, name in ipairs({ "PierBuilder", "HubBuilder" }) do
			local source = builders:FindFirstChild(name)
			if source then
				source:Clone().Parent = env.folder
			end
		end
		local PB = require(env.folder.PierBuilder)
		env.PB = PB
		local Lots = require(env.folder.Lots)
		local started = os.clock()
		PB.build()
		task.wait()
		local buildSeconds = os.clock() - started

		local function forLot(k)
			return PB.forLot(k)
		end
		local hasApi = type(PB.forLot) == "function" and type(PB.setOwner) == "function"

		T.case("W1 PierBuilder.build(): Workspace.Ocean.Piers holds exactly Pier1..Pier4 (Models) with attributes Lot = k and OwnerUserId = 0 (vacant), every child Pier1 had before phase 18, the pads and the stall tagged, Lots.ofInstance / Lots.pier / Lots.owner agree; forLot(k) has every per-lot setter", function()
			local piers = piersFolder()
			if not T.ok(piers ~= nil, "Workspace.Ocean.Piers exists after build()") then
				return
			end
			local names = {}
			for _, child in ipairs(piers:GetChildren()) do
				names[#names + 1] = child.Name .. ":" .. child.ClassName
			end
			table.sort(names)
			T.eq(table.concat(names, " "), "Pier1:Model Pier2:Model Pier3:Model Pier4:Model", "the children of Workspace.Ocean.Piers")
			T.eq(type(PB.forLot), "function", "PierBuilder.forLot is a function")
			T.eq(type(PB.setOwner), "function", "PierBuilder.setOwner is a function")
			local total = 0
			local counts = {}
			for k = 1, 4 do
				local model = pier(k)
				if T.ok(model ~= nil, "Pier" .. k .. " exists") then
					T.eq(model:GetAttribute("Lot"), k, "Pier" .. k .. " attribute Lot")
					T.eq(model:GetAttribute("OwnerUserId"), 0, "Pier" .. k .. " attribute OwnerUserId right after build() (vacant)")
					T.eq(Lots.pier(k), model, "Lots.pier(" .. k .. ")")
					T.eq(Lots.owner(k), nil, "Lots.owner(" .. k .. ") of a vacant lot")
					T.eq(Lots.ofInstance(model), k, "Lots.ofInstance(Pier" .. k .. ")")
					for _, name in ipairs({ "Deck", "Station", "Training", "Aquarium", "Exhibits", "Shop", "Pads", "PlotSign", "Spawn", "PlotFloor", "FloorFrame", "Fence", "Gate", "CoralTease", "Decor" }) do
						T.ok(model:FindFirstChild(name) ~= nil, "Pier" .. k .. " has the child " .. name)
					end
					if oldChildren then
						local now = {}
						for _, child in ipairs(model:GetChildren()) do
							now[child.Name .. ":" .. child.ClassName] = true
						end
						local missing = {}
						for _, name in ipairs(oldChildren) do
							if not now[name] then
								missing[#missing + 1] = name
							end
						end
						T.ok(#missing == 0, "Pier" .. k .. " has every child the old Pier1 had (" .. #oldChildren .. ")", "missing: " .. table.concat(missing, ", "))
					end
					local spawn = model:FindFirstChild("Spawn")
					T.ok(spawn ~= nil and spawn:IsA("SpawnLocation"), "Pier" .. k .. ".Spawn is a SpawnLocation")
					if spawn and spawn:IsA("BasePart") then
						T.eq(Lots.at(spawn.Position), k, "Lots.at(Pier" .. k .. ".Spawn)")
					end
					local pads = model:FindFirstChild("Pads")
					for _, name in ipairs({ "PadBait", "PadGym", "PadTank" }) do
						local pad = pads and pads:FindFirstChild(name)
						if T.ok(pad ~= nil, "Pier" .. k .. ".Pads." .. name .. " exists") then
							T.ok(CollectionService:HasTag(pad, "OceanPad"), "Pier" .. k .. ".Pads." .. name .. " carries the tag OceanPad")
							T.eq(Lots.ofInstance(pad), k, "Lots.ofInstance(Pier" .. k .. ".Pads." .. name .. ")")
							if pad:IsA("BasePart") then
								T.eq(Lots.at(pad.Position), k, "Lots.at(Pier" .. k .. ".Pads." .. name .. ")")
							end
							for _, attribute in ipairs({ "Kind", "Radius", "Label" }) do
								T.ok(pad:GetAttribute(attribute) ~= nil, "Pier" .. k .. ".Pads." .. name .. " attribute " .. attribute)
							end
						end
					end
					local tagged = { OceanPad = 0, BaitStall = 0 }
					local strays = {}
					for _, inst in ipairs(model:GetDescendants()) do
						for _, tag in ipairs(inst:GetTags()) do
							tagged[tag] = (tagged[tag] or 0) + 1
							if Lots.ofInstance(inst) ~= k then
								strays[#strays + 1] = inst:GetFullName()
							end
						end
					end
					T.eq(tagged.OceanPad, 3, "Pier" .. k .. ": instances tagged OceanPad")
					T.eq(tagged.BaitStall, 1, "Pier" .. k .. ": instances tagged BaitStall")
					T.ok(#strays == 0, "Pier" .. k .. ": every tagged instance maps to lot " .. k .. " with Lots.ofInstance", table.concat(strays, ", ", 1, math.min(#strays, 4)))
					counts[k] = countParts(model)
					total += counts[k]
					if hasApi then
						local set = forLot(k)
						if T.ok(type(set) == "table", "forLot(" .. k .. ") returns a table") then
							for _, name in ipairs(K.SETTERS) do
								T.eq(type(set[name]), "function", "forLot(" .. k .. ")." .. name)
							end
							-- any other per-lot setter of the module
							for name, value in pairs(PB) do
								if type(value) == "function" and string.sub(name, 1, 3) == "set" and name ~= "setOwner" then
									T.eq(type(set[name]), "function", "forLot(" .. k .. ")." .. name .. " (a module-level setter)")
								end
							end
						end
					end
				end
			end
			for _, name in ipairs(K.SETTERS) do
				T.eq(type(PB[name]), "function", "PierBuilder." .. name .. " (module level = lot 1) still exists")
			end
			local ocean = workspace:FindFirstChild("Ocean")
			local all = ocean and countParts(ocean) or 0
			T.note(string.format("W1: parts per pier %s / %s / %s / %s (vacant stand-ins), in the 4 piers %d, in Workspace.Ocean %d; the old Pier1 (dressed) had %s parts; build() took %.1f s", tostring(counts[1]), tostring(counts[2]), tostring(counts[3]), tostring(counts[4]), total, all, tostring(oldParts), buildSeconds))
		end)

		if not hasApi then
			T.note("W2..W9, E SKIPPED: PierBuilder has no forLot / setOwner (the builder is the one from before phase 18)")
			return
		end

		T.case("W2 setOwner(k, userId, displayName) clears lot k (empty tank, no lit disc, bare stall, level-1 bar and rig, sign \"<displayName>'s Plot\", OwnerUserId = userId) and touches no other pier; setOwner(k, nil) makes it a vacant stand-in neighbour (OwnerUserId = 0, fish in the tank, a name on the sign) and touches no other pier; a persona for each of the four lots", function()
			invalidate()
			for k = 1, 4 do
				local model = pier(k)
				local fish = exhibitCount(model)
				local signs = table.concat(texts(model:FindFirstChild("PlotSign")), " | ")
				local emptyPlot = fish == 0 and string.find(signs, "EMPTY PLOT", 1, true) ~= nil
				if emptyPlot then
					T.note("W2: vacant Pier" .. k .. " is the EMPTY PLOT stand-in (no fish, sign \"EMPTY PLOT\"): the third persona HubBuilder had before phase 18 ({ empty = true }, lot 4); the contract's bracket asks for fish and a name on every vacant lot")
				end
				T.ok(fish > 0 or emptyPlot, "vacant Pier" .. k .. " right after build(): a stand-in neighbour (fish in the tank, or the old EMPTY PLOT persona)", "no exhibit; sign: " .. signs)
				T.ok(string.find(signs, "Plot", 1, true) ~= nil or emptyPlot, "vacant Pier" .. k .. ": a name on the plot sign", signs)
			end
			for k = 1, 4 do
				isolated("setOwner(" .. k .. ", " .. (9000 + k) .. ', "Tester")', k, function()
					PB.setOwner(k, 9000 + k, "Tester")
				end, true)
				local model = pier(k)
				T.eq(model:GetAttribute("OwnerUserId"), 9000 + k, "owned Pier" .. k .. " attribute OwnerUserId")
				T.eq(Lots.owner(k), 9000 + k, "Lots.owner(" .. k .. ")")
				T.eq(exhibitCount(model), 0, "owned Pier" .. k .. ": exhibits in the tank")
				T.eq(litPlates(model), 0, "owned Pier" .. k .. ": lit discs")
				T.eq(level(model, "Station", "Bar"), 1, "owned Pier" .. k .. ": Station.Bar Level")
				T.eq(level(model, "Training", "Rig"), 1, "owned Pier" .. k .. ": Training.Rig Level")
				local shop = model:FindFirstChild("Shop")
				T.eq(shop and shop:GetAttribute("Bait"), 0, "owned Pier" .. k .. ": Shop attribute Bait (bare stall)")
				local found = false
				local list = texts(model:FindFirstChild("PlotSign"))
				for _, text in ipairs(list) do
					found = found or text == "Tester's Plot"
				end
				T.ok(found, "owned Pier" .. k .. ": the plot sign reads \"Tester's Plot\"", table.concat(list, " | "))
			end
			-- four owned lots in the same state are the same lot four times
			for k = 1, 4 do
				dress(forLot(k), 9000 + k)
			end
			task.wait()
			invalidate()
			local first = capture(pier(1), OFF[1])
			for k = 2, 4 do
				local compared, diffs, total = compare(first, capture(pier(k), OFF[k]), "Pier1", "Pier" .. k, 8)
				T.ok(total == 0, "Pier" .. k .. " = Pier1 moved by " .. OFF[k] .. " studs along X: same names, classes, counts, sizes, colours, texts, tags, attributes, every position (" .. compared .. " instances)", total .. " differences: " .. table.concat(diffs, " ;; "))
			end
			T.note("W2: owned and dressed alike, a pier has " .. countParts(pier(1)) .. " parts (the old Pier1 in the same state: " .. tostring(oldParts) .. ")")
			-- the old Pier1 against the new one in the same state (a solo player on lot 1 notices nothing)
			if oldCapture and T.wanted("W8 ") then
				ctx.w8 = { compare(oldCapture, first, "the old Pier1", "the new Pier1", 14) }
			end
			-- vacate
			for k = 1, 4 do
				isolated("setOwner(" .. k .. ", nil)", k, function()
					PB.setOwner(k, nil)
				end, true)
				local model = pier(k)
				T.eq(model:GetAttribute("OwnerUserId"), 0, "vacated Pier" .. k .. " attribute OwnerUserId")
				T.eq(Lots.owner(k), nil, "Lots.owner(" .. k .. ") after setOwner(k, nil)")
				local n, ids = exhibitCount(model)
				local signs = table.concat(texts(model:FindFirstChild("PlotSign")), " | ")
				T.ok(n > 0 or string.find(signs, "EMPTY PLOT", 1, true) ~= nil, "vacated Pier" .. k .. ": the stand-in is back (fish in the tank, or the old EMPTY PLOT persona)", "no exhibit; sign: " .. signs)
				T.ok(ids ~= table.concat({ KOI, SECOND }, ","), "vacated Pier" .. k .. ": the stand-in's fish, not the last owner's", ids)
				local list = texts(model:FindFirstChild("PlotSign"))
				local stale = false
				for _, text in ipairs(list) do
					stale = stale or text == "Tester's Plot"
				end
				T.ok(not stale and #list > 0, "vacated Pier" .. k .. ": the sign names the stand-in, not the last owner", table.concat(list, " | "))
				local owners = {}
				for _, inst in ipairs(model:GetDescendants()) do
					local id = inst:GetAttribute("OwnerUserId")
					if type(id) == "number" and id > 0 then
						owners[#owners + 1] = inst.Name .. "=" .. id
					end
				end
				T.ok(#owners == 0, "vacated Pier" .. k .. ": no pad or stall still names the last owner (OwnerUserId attributes)", table.concat(owners, ", "))
			end
		end)

		T.case("W3 forLot(k).<setter> changes lot k only, for every setter and every lot (no instance of another pier changes); the module-level setters mean lot 1", function()
			for k = 1, 4 do
				PB.setOwner(k, 9100 + k, "Solo" .. k)
			end
			task.wait()
			invalidate()
			local ops = {
				{ "setExhibit(1, Koi)", function(s) s.setExhibit(1, KOI, { size = "Standard", mutation = "Natural", tier = 1, tierName = "Common" }) end, true },
				{ "setExhibit(3, " .. tostring(SECOND) .. ", Giant Prismatic Secret)", function(s) s.setExhibit(3, SECOND, { size = "Giant", mutation = "Prismatic", tier = 6, tierName = "Secret" }) end, true },
				{ "setDisc(1, true)", function(s) s.setDisc(1, true) end, true },
				{ "setMedallion(true)", function(s) s.setMedallion(true) end, false },
				{ "setSign(text)", function(s) s.setSign("7 reps to Coral Crush") end, false },
				{ "setDial(55)", function(s) s.setDial(55) end, false },
				{ "setCoralTease(true)", function(s) s.setCoralTease(true) end, true },
				{ "setRigTier(5)", function(s) s.setRigTier(5) end, true },
				{ "setSlamLevel(4)", function(s) s.setSlamLevel(4) end, true },
				{ "setBait(3, 4)", function(s) s.setBait(3, 4) end, true },
				{ "setStallOwner(id)", function(s, k) s.setStallOwner(9100 + k) end, false },
				{ "setPlotName(text)", function(s, k) s.setPlotName("Zed" .. k .. "'s Plot") end, true },
				{ "setExhibit(1, nil)", function(s) s.setExhibit(1, nil) end, true },
			}
			for k = 1, 4 do
				local set = forLot(k)
				for _, op in ipairs(ops) do
					isolated("forLot(" .. k .. ")." .. op[1], k, function()
						op[2](set, k)
					end, op[3])
				end
			end
			-- module level = lot 1 (a fresh owner on a lot that was vacant in between: cleared for sure)
			PB.setOwner(1, nil)
			PB.setOwner(1, 9501, "Solo1")
			task.wait()
			invalidate()
			for _, op in ipairs(ops) do
				isolated("PierBuilder." .. op[1] .. " (module level)", 1, function()
					op[2](PB, 1)
				end, op[3])
			end
			-- an owner change on one lot while the others are dressed
			for k = 1, 4 do
				isolated("setOwner(" .. k .. ", nil) among dressed lots", k, function()
					PB.setOwner(k, nil)
				end, true)
				isolated("setOwner(" .. k .. ", id) among dressed lots", k, function()
					PB.setOwner(k, 9200 + k, "Back" .. k)
				end, true)
			end
		end)

		T.case("W4 no pier reaches into a neighbour's strip: every part of Pier k lies inside X = offset +- 22 (parts 44 studs or wider would overlap their own twin), as vacant stand-ins and owned with fish", function()
			for pass = 1, 2 do
			for k = 1, 4 do
				PB.setOwner(k, nil)
				if pass == 2 then
					PB.setOwner(k, 9300 + k, "Tester")
					dress(forLot(k), 9300 + k)
				end
			end
			task.wait()
			for k = 1, 4 do
				local model = pier(k)
				local out, worst = {}, 0
				for _, inst in ipairs(model:GetDescendants()) do
					if inst:IsA("BasePart") then
						local cf, size = inst.CFrame, inst.Size
						local half = 0.5 * (math.abs(cf.RightVector.X) * size.X + math.abs(cf.UpVector.X) * size.Y + math.abs(cf.LookVector.X) * size.Z)
						local over = math.max(cf.X + half - (OFF[k] + 22), (OFF[k] - 22) - (cf.X - half))
						if over > 0.05 then
							worst = math.max(worst, over)
							if #out < 6 then
								out[#out + 1] = string.format("%s (x %.1f, half width %.1f, %.1f over)", string.gsub(inst:GetFullName(), "^Workspace%.Ocean%.Piers%.", ""), cf.X, half, over)
							end
						end
					end
				end
				T.ok(#out == 0, "Pier" .. k .. (pass == 1 and " (vacant stand-in)" or " (owned, dressed)") .. ": all parts inside its 44-stud strip", table.concat(out, "; "))
			end
			end
		end)

		T.case("W5 build() twice is idempotent: one Workspace.Ocean, four piers, the same instances by path and class as after the first build (owned alike), nothing left over in the Workspace; forLot / setOwner work on the new piers", function()
			local function shape()
				local map, n = {}, 0
				for k = 1, 4 do
					PB.setOwner(k, 9400 + k, "Tester")
				end
				task.wait()
				for k = 1, 4 do
					for _, rec in ipairs(capture(pier(k), OFF[k]).records) do
						local key = k .. rec.path .. ":" .. rec.class
						map[key] = (map[key] or 0) + 1
						n += 1
					end
				end
				return map, n
			end
			local before, nBefore = shape()
			local wsBefore = #workspace:GetChildren()
			local oldPier = pier(2)
			PB.build()
			task.wait()
			local oceans = 0
			for _, child in ipairs(workspace:GetChildren()) do
				if child.Name == "Ocean" then
					oceans += 1
				end
			end
			T.eq(oceans, 1, "Workspace children named Ocean after the second build()")
			T.eq(#workspace:GetChildren(), wsBefore, "Workspace children after the second build()")
			T.eq(#piersFolder():GetChildren(), 4, "piers after the second build()")
			T.ok(oldPier.Parent == nil, "the first build's Pier2 is gone")
			local owners = {}
			for k = 1, 4 do
				local id = pier(k):GetAttribute("OwnerUserId")
				owners[k] = tostring(id)
				T.ok(id == 0 or id == 9400 + k, "Pier" .. k .. " after the rebuild is vacant or still its owner's", tostring(id))
			end
			T.note("W5: OwnerUserId of the four piers right after a second build() while they were owned by 9401..9404: " .. table.concat(owners, ", "))
			local after, nAfter = shape()
			invalidate()
			local diffs = {}
			for key, n in pairs(before) do
				if after[key] ~= n then
					diffs[#diffs + 1] = key .. " " .. n .. " -> " .. tostring(after[key])
				end
			end
			for key, n in pairs(after) do
				if before[key] == nil then
					diffs[#diffs + 1] = key .. " nil -> " .. n
				end
			end
			T.ok(#diffs == 0, "the second build has the same instances (" .. nBefore .. " -> " .. nAfter .. ")", #diffs .. " differences: " .. table.concat(diffs, "; ", 1, math.min(#diffs, 6)))
			isolated("forLot(3).setRigTier(6) after the rebuild", 3, function()
				forLot(3).setRigTier(6)
			end, true)
			T.eq(level(pier(3), "Training", "Rig"), 6, "Pier3 Training.Rig Level after the rebuild")
		end)

		T.case("W8 lot 1 is what it was: the new Pier1 (setOwner(1, id, \"Tester\") and dressed through forLot(1)) against the Pier1 of the builder from before phase 18 in the same state: every old instance by path, class, position, size, rotation, colour, material, text, tags and attributes", function()
			if ctx.w8 == nil then
				T.note("W8 SKIPPED: no comparison was made (W2 did not run or Old17.PierBuilder is missing)")
				return
			end
			local compared, diffs, total = ctx.w8[1], ctx.w8[2], ctx.w8[3]
			T.pass(math.max(compared - total, 0))
			T.ok(total == 0, "the new Pier1 equals the old Pier1 (" .. compared .. " instances compared)", total .. " differences: " .. table.concat(diffs, " ;; "))
		end)

		T.case("W9 HubBuilder (sections Plaza, Lots, Dressing, Beach, Seabed built beside the four piers): Workspace.Hub.Lots holds no stand-in plot; no hub part fills a tank or a plot of the four lots; no hub part duplicates a pier part", function()
			if env.folder:FindFirstChild("HubBuilder") == nil then
				T.note("W9 SKIPPED: no HubBuilder")
				return
			end
			local HB = require(env.folder.HubBuilder)
			env.HB = HB
			local ok, err = pcall(HB.build, { only = { "Plaza", "Lots", "Dressing", "Beach", "Seabed" } })
			task.wait()
			if not T.ok(ok, "HubBuilder.build({ only = .. }) runs", tostring(err)) then
				return
			end
			local hub = workspace:FindFirstChild("Hub")
			if not T.ok(hub ~= nil, "Workspace.Hub exists") then
				return
			end
			local sections = {}
			for _, child in ipairs(hub:GetChildren()) do
				sections[#sections + 1] = child.Name .. "(" .. countParts(child) .. ")"
			end
			T.note("W9: hub sections built: " .. table.concat(sections, " "))
			local lots = hub:FindFirstChild("Lots")
			local standIns = {}
			if lots then
				for _, inst in ipairs(lots:GetDescendants()) do
					if string.match(inst.Name, "^Lot%d") or inst:GetAttribute("Owner") ~= nil then
						standIns[#standIns + 1] = inst:GetFullName()
					end
				end
			end
			T.ok(#standIns == 0, "Workspace.Hub.Lots holds no stand-in plot (no Lot<n> model, no Owner attribute)", table.concat(standIns, ", ", 1, math.min(#standIns, 5)))
			-- boxes of the hub parts
			local config = require(env.folder.Config)
			local L = config.layout
			local hubParts = {}
			for _, inst in ipairs(hub:GetDescendants()) do
				if inst:IsA("BasePart") then
					local cf, size = inst.CFrame, inst.Size
					local hx = 0.5 * (math.abs(cf.RightVector.X) * size.X + math.abs(cf.UpVector.X) * size.Y + math.abs(cf.LookVector.X) * size.Z)
					local hy = 0.5 * (math.abs(cf.RightVector.Y) * size.X + math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z)
					local hz = 0.5 * (math.abs(cf.RightVector.Z) * size.X + math.abs(cf.UpVector.Z) * size.Y + math.abs(cf.LookVector.Z) * size.Z)
					hubParts[#hubParts + 1] = { inst = inst, c = cf.Position, h = Vector3.new(hx, hy, hz) }
				end
			end
			local function hits(center, half)
				local list = {}
				for _, box in ipairs(hubParts) do
					local d = box.c - center
					if math.abs(d.X) < box.h.X + half.X and math.abs(d.Y) < box.h.Y + half.Y and math.abs(d.Z) < box.h.Z + half.Z then
						list[#list + 1] = string.gsub(box.inst:GetFullName(), "^Workspace%.Hub%.", "")
					end
				end
				return list
			end
			for k = 1, 4 do
				local off = Vector3.new(OFF[k], 0, 0)
				-- the water volume of the tank, one stud inside its walls
				local inTank = hits(L.tank.center + off, L.tank.size * 0.5 - Vector3.new(1, 1, 1))
				T.ok(#inTank == 0, "lot " .. k .. ": no hub part inside the tank's water (" .. tostring(L.tank.center + off) .. ")", #inTank .. " parts: " .. table.concat(inTank, ", ", 1, math.min(#inTank, 5)))
				-- the air above the glass plot floor, inside the fence (1 to 5 studs above the floor)
				local onPlot = hits(Vector3.new(L.plot.center.X + OFF[k], (L.deckTopY or 0.5) + 3, L.plot.center.Z), Vector3.new(L.plot.size.X * 0.5 - 2, 2, L.plot.size.Z * 0.5 - 2))
				T.ok(#onPlot == 0, "lot " .. k .. ": no hub part stands on the plot floor", #onPlot .. " parts: " .. table.concat(onPlot, ", ", 1, math.min(#onPlot, 5)))
			end
			-- duplicates: a hub part with the box of a pier part
			local dupes, checked = {}, 0
			local index = {}
			local function key(v)
				return math.floor(v.X / 4) .. ":" .. math.floor(v.Y / 4) .. ":" .. math.floor(v.Z / 4)
			end
			for _, box in ipairs(hubParts) do
				local id = key(box.c)
				index[id] = index[id] or {}
				table.insert(index[id], box)
			end
			for k = 1, 4 do
				for _, inst in ipairs(pier(k):GetDescendants()) do
					if inst:IsA("BasePart") and inst.Size.Magnitude > 3 and inst.Transparency < 1 then
						checked += 1
						for _, box in ipairs(index[key(inst.Position)] or {}) do
							if (box.c - inst.Position).Magnitude < 0.3 and (box.inst.Size - inst.Size).Magnitude < 0.3 then
								if #dupes < 6 then
									dupes[#dupes + 1] = string.gsub(box.inst:GetFullName(), "^Workspace%.", "") .. " = " .. string.gsub(inst:GetFullName(), "^Workspace%.", "")
								end
							end
						end
					end
				end
			end
			T.ok(#dupes == 0, "no hub part has the place and size of a pier part (" .. checked .. " pier parts looked up)", table.concat(dupes, "; "))
			hub:Destroy()
			task.wait()
		end)

		-- E: the sandboxed server draws on the REAL piers
		T.case("E1 the server on the real PierBuilder: nobody there = four vacant stand-in lots; two players join: Pier1 / Pier2 are theirs (OwnerUserId, sign, RespawnLocation = Pier<k>.Spawn, Lots.owner), Pier3 / Pier4 do not change; a dock, a bar and a leave on lot 2 change Pier2 only", function()
			-- a fresh server: nobody owns a lot (the builder keeps its owners over a rebuild, see W5)
			for k = 1, 4 do
				PB.setOwner(k, nil)
			end
			PB.build()
			task.wait()
			local w = K.open(ctx, { folder = env.folder, real = true, keepFolder = true })
			env.world = w
			-- the harness hands the server stand-in pier models (LiftService.start option pierOf):
			-- here they are the real ones
			if type(w.piers) == "table" then
				for k = 1, 4 do
					w.piers[k] = pier(k)
				end
				if type(w.LiftService.watchPiers) == "function" then
					pcall(w.LiftService.watchPiers)
				end
			end
			task.wait()
			for k = 1, 4 do
				local model = pier(k)
				T.eq(model:GetAttribute("OwnerUserId"), 0, "server started, nobody there: Pier" .. k .. " OwnerUserId")
				T.ok(exhibitCount(model) > 0 or string.find(table.concat(texts(model:FindFirstChild("PlotSign")), " | "), "EMPTY PLOT", 1, true) ~= nil, "server started, nobody there: Pier" .. k .. " shows a stand-in neighbour")
			end
			local before = photos()
			local a = K.join(w, 501, "Ann")
			task.wait()
			local mid = photos()
			local b = K.join(w, 502, "Bob")
			task.wait()
			local after = photos()
			T.eq(a.attributes.Lot, 1, "Ann's lot")
			T.eq(b.attributes.Lot, 2, "Bob's lot")
			T.ok(samePhoto(before[2], mid[2]) and samePhoto(before[3], mid[3]) and samePhoto(before[4], mid[4]), "Ann's join changes Pier1 only")
			T.ok(samePhoto(mid[1], after[1]) and samePhoto(mid[3], after[3]) and samePhoto(mid[4], after[4]), "Bob's join changes Pier2 only", select(2, samePhoto(mid[1], after[1])) or select(2, samePhoto(mid[3], after[3])) or select(2, samePhoto(mid[4], after[4])))
			for k, p in ipairs({ a, b }) do
				local model = pier(k)
				T.eq(model:GetAttribute("OwnerUserId"), p.UserId, "Pier" .. k .. " OwnerUserId = " .. p.DisplayName)
				T.eq(Lots.owner(k), p.UserId, "Lots.owner(" .. k .. ")")
				T.eq(rawget(p, "RespawnLocation"), model:FindFirstChild("Spawn"), p.DisplayName .. ".RespawnLocation = Pier" .. k .. ".Spawn")
				local respawn = nil
				for _, e in ipairs(p.log) do
					if e.kind == "respawn" then
						respawn = e
						break
					end
				end
				T.ok(respawn ~= nil and respawn.snapshots == 0, p.DisplayName .. ": RespawnLocation is set before the first Snapshot", respawn and (respawn.snapshots .. " Snapshots before") or "never set")
				local list = texts(model:FindFirstChild("PlotSign"))
				local found = false
				for _, text in ipairs(list) do
					found = found or text == p.DisplayName .. "'s Plot"
				end
				T.ok(found, "Pier" .. k .. " sign reads \"" .. p.DisplayName .. "'s Plot\"", table.concat(list, " | "))
				T.eq(exhibitCount(model), 0, "Pier" .. k .. ": a new player's tank is empty")
			end
			-- Bob docks his first catch and owns bar 3
			local r = K.lift(w, b)
			if T.ok(r ~= nil, "Bob lifts at Pier2's station") then
				local p0 = photos()
				K.decide(w, b, r, "Dock", 1)
				task.wait()
				local p1 = photos()
				T.ok(samePhoto(p0[1], p1[1]) and samePhoto(p0[3], p1[3]) and samePhoto(p0[4], p1[4]), "Bob's dock changes Pier2 only", select(2, samePhoto(p0[1], p1[1])))
				local n, ids = exhibitCount(pier(2))
				T.eq(ids, "01-Sunstar-Koi", "Pier2's tank shows Bob's Koi")
				T.eq(exhibitCount(pier(1)), 0, "Pier1's tank (Ann) stays empty")
				w.fire("Preview", b, "station", 3)
				task.wait()
				local p2 = photos()
				T.ok(samePhoto(p1[1], p2[1]) and samePhoto(p1[3], p2[3]) and samePhoto(p1[4], p2[4]), "Bob's new bar changes Pier2 only", select(2, samePhoto(p1[1], p2[1])))
				T.eq(level(pier(2), "Training", "Rig"), 3, "Pier2 Training.Rig Level")
				T.eq(level(pier(1), "Training", "Rig"), 1, "Pier1 Training.Rig Level")
			end
			local p3 = photos()
			K.leave(w, b)
			task.wait()
			local p4 = photos()
			T.ok(samePhoto(p3[1], p4[1]) and samePhoto(p3[3], p4[3]) and samePhoto(p3[4], p4[4]), "Bob's leave changes Pier2 only", select(2, samePhoto(p3[1], p4[1])))
			T.eq(pier(2):GetAttribute("OwnerUserId"), 0, "Pier2 is vacant after Bob left")
			T.ok(exhibitCount(pier(2)) > 0 or string.find(table.concat(texts(pier(2):FindFirstChild("PlotSign")), " | "), "EMPTY PLOT", 1, true) ~= nil, "Pier2 shows a stand-in neighbour again")
			T.eq(pier(1):GetAttribute("OwnerUserId"), 501, "Pier1 is still Ann's")
			w.close()
			env.world = nil
		end)
	end, function(e)
		return tostring(e) .. " @ " .. string.gsub(string.sub(debug.traceback("", 2), 1, 500), "\n", " | ")
	end)
	cleanup()
	task.wait()
	if not okAll then
		T.note("W/E STOPPED: " .. tostring(errAll))
	end
	local left = {}
	for _, child in ipairs(workspace:GetChildren()) do
		left[#left + 1] = child.Name
	end
	table.sort(left)
	T.note("W/E: Workspace after the world checks: " .. table.concat(left, ", "))
end
