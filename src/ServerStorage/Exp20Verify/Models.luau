--!nonstrict
-- Exp20Verify.Models: static checks of the 36 new creature models against CONTRACT20 decision 5 and
-- the brief dimensions of Art-Build-Briefs.md / MonsterRoster.json (XData.new), and the 72 old models
-- against their signature from before phase 20 (Exp20Verify.Old19Models). Read only.
return function(ctx)
	local T, K, D = ctx.T, ctx.K, ctx.D
	local folder = ctx.creatures

	-- the parts a family must have (decision 5, "part names by role, by family"; the brief's rig notes)
	local REQUIRED = {
		ray = { "WingL", "WingR" },
		moth = { "WingL", "WingR" },
		ray_eel = { "WingL", "WingR", "Tail" },
		eel = { "Seg1", "Seg2", "Seg3", "Seg4", "Seg5", "Tail" },
		fish = { "Seg1", "Tail" },
		crab = { "ClawL", "ClawR" },
		scorpion = { "ClawL", "ClawR" },
		fox = { "EarL", "EarR" },
		hound = { "EarL", "EarR" },
		clam = { "Shell" },
		snail = { "Shell", "StalkL", "StalkR" },
		nautilus = { "Shell" },
		whale = { "FlipperL", "FlipperR" },
		turtle = { "FlipperL", "FlipperR" },
		walrus = { "FlipperL", "FlipperR" },
		guardian = { "FlipperL", "FlipperR" },
		grazer = { "FlipperL", "FlipperR" },
	}
	local PAIRED = { "Fin", "Wing", "WingTip", "Ear", "Claw", "Flipper", "Stalk" }
	local RIBBONS = { exp1_dreambell_leviathan = 6, exp1_riftglass_medusa = 4 }
	local ATTACH = { "Mouth", "BaitFocus", "EyeFocus", "TailTip", "CameraTarget" }

	local function partsOf(model)
		local list = {}
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				table.insert(list, d)
			end
		end
		return list
	end

	-- bounds of the visible parts in Root space
	local function bounds(root, parts)
		local lo = Vector3.new(math.huge, math.huge, math.huge)
		local hi = -lo
		local any = false
		for _, part in ipairs(parts) do
			if part ~= root and part.Transparency < 1 then
				any = true
				local h = part.Size / 2
				for _, sx in ipairs({ -1, 1 }) do
					for _, sy in ipairs({ -1, 1 }) do
						for _, sz in ipairs({ -1, 1 }) do
							local world = part.CFrame:PointToWorldSpace(Vector3.new(sx * h.X, sy * h.Y, sz * h.Z))
							local p = root.CFrame:PointToObjectSpace(world)
							lo = lo:Min(p)
							hi = hi:Max(p)
						end
					end
				end
			end
		end
		if not any then
			return nil
		end
		return lo, hi
	end

	local function local_(root, part)
		return root.CFrame:PointToObjectSpace(part.Position)
	end

	T.case("M1 decision 5: every one of the 36 new species has a Model ReplicatedStorage.OceanAssets.Creatures['<catalog id>'] (73-Bubblebun .. 108-Astral-Bloom-Titan), the 72 old models are still there and unchanged, no other new child", function()
		if not T.ok(folder ~= nil, "ReplicatedStorage.OceanAssets.Creatures exists") then
			return
		end
		local names = {}
		for _, c in ipairs(folder:GetChildren()) do
			names[c.Name] = (names[c.Name] or 0) + 1
		end
		for _, row in ipairs(D.new) do
			local m = folder:FindFirstChild(row[1])
			T.ok(m ~= nil and m:IsA("Model"), row[1] .. " is a Model", m and m.ClassName or "missing")
			T.ok((names[row[1]] or 0) <= 1, row[1] .. ": one child of that name", tostring(names[row[1]]))
		end
		local okOld, sigs = pcall(function()
			return require(ctx.home.Old19Models:Clone())
		end)
		if T.ok(okOld, "Old19Models loads", tostring(sigs)) then
			local n = 0
			for name, sig in pairs(sigs) do
				n += 1
				local m = folder:FindFirstChild(name)
				if T.ok(m ~= nil, "old model " .. name .. " is still there") then
					local d = m:GetDescendants()
					local parts, vol = 0, 0
					for _, x in ipairs(d) do
						if x:IsA("BasePart") then
							parts += 1
							vol += x.Size.X * x.Size.Y * x.Size.Z
						end
					end
					local at = {}
					for k, v in pairs(m:GetAttributes()) do
						table.insert(at, k .. "=" .. tostring(v))
					end
					table.sort(at)
					T.ok(#d == sig[1] and parts == sig[2] and math.abs(vol - sig[3]) < 0.01 and table.concat(at, ";") == sig[5], "old model " .. name .. " unchanged (descendants, parts, volume, attributes)", string.format("%d/%d %d/%d %.3f/%.3f [%s]/[%s]", #d, sig[1], parts, sig[2], vol, sig[3], table.concat(at, ";"), sig[5]))
				end
			end
			T.eq(n, 72, "72 old signatures")
			local extra = {}
			for name in pairs(names) do
				if sigs[name] == nil and K.fish(D, name) == nil then
					table.insert(extra, name)
				end
			end
			T.ok(#extra == 0, "no child of Creatures besides the 108 catalog ids", table.concat(extra, ", "))
		end
	end)

	T.case("M2 decision 5 per model: PrimaryPart Root (invisible, 1x1x1, centred in the bounds); bounds W x H x L (Root space, visible parts) within 5 % of the brief; nose along -Z (Mouth ahead of the Root and of TailTip; jelly / star radial: reported), +Y up; attachments Mouth / BaitFocus / EyeFocus / TailTip / CameraTarget; every part unanchored, CanCollide / CanTouch / CanQuery false, Massless, joined to Root through Motor6Ds; attributes KitId, Family, Blockout = true, Stage, NaturalSpan; <= 60 parts, <= 3 lights, <= 2 emitters", function()
		if folder == nil then
			T.fail("no Creatures folder")
			return
		end
		for _, row in ipairs(D.new) do
			local id, kit, name, stage, family, W, H, L, span = table.unpack(row)
			local m = folder:FindFirstChild(id)
			local label = id
			if not T.ok(m ~= nil and m:IsA("Model"), label .. ": model present") then
				continue
			end
			local root = m.PrimaryPart
			T.ok(root ~= nil and root.Name == "Root", label .. ": PrimaryPart is Root", root and root.Name or "nil")
			root = root or m:FindFirstChild("Root", true)
			if not T.ok(root ~= nil and root:IsA("BasePart"), label .. ": a Root part") then
				continue
			end
			T.eq(root.Transparency, 1, label .. ": Root is invisible")
			T.ok((root.Size - Vector3.new(1, 1, 1)).Magnitude < 1e-3, label .. ": Root is 1 x 1 x 1", tostring(root.Size))
			local parts = partsOf(m)
			local lo, hi = bounds(root, parts)
			if T.ok(lo ~= nil, label .. ": visible parts") then
				local ext = hi - lo
				local c = (hi + lo) / 2
				T.ok(math.abs(ext.X - W) <= 0.05 * W, label .. ": width " .. W, string.format("%.3f", ext.X))
				T.ok(math.abs(ext.Y - H) <= 0.05 * H, label .. ": height " .. H, string.format("%.3f", ext.Y))
				T.ok(math.abs(ext.Z - L) <= 0.05 * L, label .. ": length " .. L, string.format("%.3f", ext.Z))
				T.ok(math.abs(c.X) <= 0.1 * W and math.abs(c.Y) <= 0.1 * H and math.abs(c.Z) <= 0.1 * L, label .. ": Root at the centre of the bounds (10 % of each dimension)", string.format("bounds centre in Root space %.2f, %.2f, %.2f", c.X, c.Y, c.Z))
			end
			-- attachments
			local att = {}
			for _, d in ipairs(m:GetDescendants()) do
				if d:IsA("Attachment") then
					att[d.Name] = att[d.Name] or {}
					table.insert(att[d.Name], d)
				end
			end
			for _, a in ipairs(ATTACH) do
				T.ok(att[a] ~= nil and #att[a] == 1, label .. ": one attachment " .. a, att[a] and tostring(#att[a]) or "missing")
			end
			if att.Mouth and att.TailTip then
				local mouth = root.CFrame:PointToObjectSpace(att.Mouth[1].WorldPosition)
				local tail = root.CFrame:PointToObjectSpace(att.TailTip[1].WorldPosition)
				local text = string.format("Mouth z %.2f, TailTip z %.2f", mouth.Z, tail.Z)
				if family == "jelly" or family == "star" then
					-- radial bodies have no nose: reported, not judged
					T.note("M2 " .. label .. " (" .. family .. ", radial): " .. text)
				else
					T.ok(mouth.Z < 0 and mouth.Z < tail.Z, label .. ": nose along -Z (Mouth ahead of the Root and of the TailTip)", text)
				end
			end
			-- part flags
			local badFlags = {}
			for _, part in ipairs(parts) do
				if part.Anchored or part.CanCollide or part.CanTouch or part.CanQuery or not part.Massless then
					table.insert(badFlags, part.Name)
				end
			end
			T.ok(#badFlags == 0, label .. ": every part unanchored, CanCollide / CanTouch / CanQuery false, Massless", table.concat(badFlags, ", ", 1, math.min(#badFlags, 8)))
			-- joints: Motor6D paths to Root
			local edges = {}
			local otherJoints = 0
			for _, d in ipairs(m:GetDescendants()) do
				if d:IsA("Motor6D") and d.Part0 and d.Part1 then
					edges[d.Part0] = edges[d.Part0] or {}
					edges[d.Part1] = edges[d.Part1] or {}
					table.insert(edges[d.Part0], d.Part1)
					table.insert(edges[d.Part1], d.Part0)
				elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") then
					otherJoints += 1
				end
			end
			local reached, queue = { [root] = true }, { root }
			while #queue > 0 do
				local x = table.remove(queue)
				for _, y in ipairs(edges[x] or {}) do
					if not reached[y] then
						reached[y] = true
						table.insert(queue, y)
					end
				end
			end
			local loose = {}
			for _, part in ipairs(parts) do
				if not reached[part] then
					table.insert(loose, part.Name)
				end
			end
			T.ok(#loose == 0, label .. ": every part has a Motor6D path to Root", #loose .. " not: " .. table.concat(loose, ", ", 1, math.min(#loose, 8)))
			if otherJoints > 0 then
				T.note("M2 " .. label .. ": " .. otherJoints .. " non-Motor6D joints / weld constraints")
			end
			-- attributes
			T.eq(m:GetAttribute("KitId"), kit, label .. ": attribute KitId")
			T.eq(m:GetAttribute("Family"), family, label .. ": attribute Family")
			T.eq(m:GetAttribute("Blockout"), true, label .. ": attribute Blockout = true")
			T.eq(m:GetAttribute("Stage"), stage, label .. ": attribute Stage")
			local ns = m:GetAttribute("NaturalSpan")
			T.ok(type(ns) == "number" and math.abs(ns - span) < 1e-6, label .. ": attribute NaturalSpan = " .. span, K.show(ns))
			-- budgets
			T.ok(#parts <= 60, label .. ": at most 60 parts", tostring(#parts))
			local lights, emitters = 0, 0
			for _, d in ipairs(m:GetDescendants()) do
				if d:IsA("Light") then
					lights += 1
				elseif d:IsA("ParticleEmitter") or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
					emitters += 1
				end
			end
			T.ok(lights <= 3, label .. ": at most 3 lights", tostring(lights))
			T.ok(emitters <= 2, label .. ": at most 2 emitters", tostring(emitters))
			task.wait()
		end
	end)

	T.case("M3 decision 5 part names by role, by family: a core part Body (jelly Bell; a spine or shell family may use Seg1.. / Shell); the family's parts (ray / moth / ray_eel WingL+R, eel Seg1..Seg5+ and Tail, fish Seg1 and Tail, crab / scorpion ClawL+R, fox / hound EarL+R, clam / nautilus / snail Shell, snail StalkL+R, whale / turtle / walrus / guardian / grazer FlipperL+R); jelly Ribbon<i>_<j> chains (6 for Dreambell, 4 for Riftglass); every ..L has its ..R, L at -X and R at +X; Seg1..SegN contiguous, for fish / eel / ray_eel spines from head (-Z) to tail; eel 5..8 segments", function()
		if folder == nil then
			T.fail("no Creatures folder")
			return
		end
		for _, row in ipairs(D.new) do
			local id, kit, _, _, family = table.unpack(row)
			local m = folder:FindFirstChild(id)
			if not m then
				T.fail(id .. ": missing")
				continue
			end
			local root = m.PrimaryPart or m:FindFirstChild("Root", true)
			local byName = {}
			for _, part in ipairs(partsOf(m)) do
				byName[part.Name] = byName[part.Name] or part
			end
			if family == "jelly" then
				T.ok(byName.Bell ~= nil, id .. ": Bell")
			else
				-- the core part by role: Body; a spine family may be its segments, a shell family its Shell
				T.ok(byName.Body ~= nil or byName.Seg1 ~= nil or byName.Shell ~= nil or (family == "octopus" and byName.Head ~= nil), id .. ": a core part Body (or Seg1.. / Shell; an octopus' Head)")
			end
			for _, need in ipairs(REQUIRED[family] or {}) do
				T.ok(byName[need] ~= nil, id .. " (" .. family .. "): " .. need)
			end
			if RIBBONS[kit] then
				local chains = {}
				for n in pairs(byName) do
					local i, j = string.match(n, "^Ribbon(%d+)_(%d+)$")
					if i then
						chains[tonumber(i)] = math.max(chains[tonumber(i)] or 0, tonumber(j))
					end
				end
				local count = 0
				for _ in pairs(chains) do
					count += 1
				end
				T.eq(count, RIBBONS[kit], id .. ": Ribbon<i>_<j> chains")
			end
			-- pairs and sides
			if root then
				for n, part in pairs(byName) do
					local base = string.match(n, "^(.-)L$")
					local isPaired = false
					if base then
						for _, b in ipairs(PAIRED) do
							isPaired = isPaired or base == b
						end
						isPaired = isPaired or string.match(base, "^Leg%d+$") ~= nil
					end
					if isPaired then
						local other = byName[base .. "R"]
						if T.ok(other ~= nil, id .. ": " .. n .. " has " .. base .. "R") then
							local xl, xr = local_(root, part).X, local_(root, other).X
							T.ok(xl < xr and (xl <= 0.02 and xr >= -0.02), id .. ": " .. n .. " at -X, " .. base .. "R at +X", string.format("%.2f / %.2f", xl, xr))
						end
					end
					local baseR = string.match(n, "^(.-)R$")
					if baseR and byName[baseR .. "L"] == nil then
						local pairedR = false
						for _, b in ipairs(PAIRED) do
							pairedR = pairedR or baseR == b
						end
						pairedR = pairedR or string.match(baseR, "^Leg%d+$") ~= nil
						if pairedR then
							T.fail(id .. ": " .. n .. " has no " .. baseR .. "L")
						end
					end
				end
				-- spine
				local n = 0
				while byName["Seg" .. (n + 1)] do
					n += 1
				end
				local stray = {}
				for name in pairs(byName) do
					local k = tonumber(string.match(name, "^Seg(%d+)$") or "")
					if k and k > n then
						table.insert(stray, name)
					end
				end
				T.ok(#stray == 0, id .. ": Seg1..Seg" .. n .. " contiguous", table.concat(stray, ", "))
				if n >= 2 and (family == "fish" or family == "eel" or family == "ray_eel") then
					local ordered = true
					for i = 1, n - 1 do
						ordered = ordered and local_(root, byName["Seg" .. i]).Z < local_(root, byName["Seg" .. (i + 1)]).Z
					end
					T.ok(ordered, id .. ": Seg1..Seg" .. n .. " run from the head (-Z) to the tail (+Z)")
				end
				if family == "eel" then
					T.ok(n >= 5 and n <= 8, id .. ": eel with 5..8 body segments", tostring(n))
				end
			end
		end
	end)

	T.case("M4 decision 5 'each family gets its own silhouette, never recolours of one shape': no two of the 36 models have the same set of part shapes and proportions (sizes / span, rounded to 2 %)", function()
		if folder == nil then
			T.fail("no Creatures folder")
			return
		end
		local sigs = {}
		for _, row in ipairs(D.new) do
			local m = folder:FindFirstChild(row[1])
			if m then
				local list = {}
				for _, part in ipairs(partsOf(m)) do
					if part.Name ~= "Root" then
						local s = { part.Size.X, part.Size.Y, part.Size.Z }
						table.sort(s)
						local shape = part:IsA("Part") and tostring(part.Shape) or part.ClassName
						table.insert(list, string.format("%s:%.2f:%.2f:%.2f", shape, s[1] / row[9], s[2] / row[9], s[3] / row[9]))
					end
				end
				table.sort(list)
				local sig = table.concat(list, "|")
				if sigs[sig] then
					T.fail(row[1] .. " has the same parts and proportions as " .. sigs[sig])
				else
					sigs[sig] = row[1]
					T.pass()
				end
			end
		end
	end)
end
