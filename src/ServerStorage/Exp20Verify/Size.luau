--!nonstrict
-- Exp20Verify.Size: decision 3 / 4 / 6 and the static rules. CreatureSizing numbers for all
-- 108 x 4 sizes x 6 rarities (XSize, Python), the shared habitat scale, the camera fit of the pack,
-- CreatureMotion on clones of the 36 new models (and the 72 left alone), the reveal Directory rows of
-- the new ids, and scans of the live scripts (size limit, compile, presentation-only sizing).
-- Everything runs on clones outside the Workspace; nothing in the place is changed.
return function(ctx)
	local T, K, D, S = ctx.T, ctx.K, ctx.D, ctx.S
	local TIERS = D.tiers
	local RS = game:GetService("ReplicatedStorage")
	local SIZES = D.sizes

	local function sizingModule()
		local m = (ctx.options.client and ctx.options.client.sizing) or ctx.shared:FindFirstChild("CreatureSizing") or (RS:FindFirstChild("Ocean") and RS.Ocean:FindFirstChild("CreatureSizing"))
		return m
	end

	-- the function that gives the visual length of (id, size, rarity): found by its value
	local function lengthFn(Sz)
		local probe = { { "goldfish", "Giant", "Epic", 3 * 1.3 * 1.19 }, { "the_last_whale", "Colossal", "Secret", 120 * 1.6 * 1.35 } }
		local names = {}
		for k, v in pairs(Sz) do
			if type(v) == "function" then
				table.insert(names, k)
			end
		end
		table.sort(names)
		for _, k in ipairs(names) do
			for _, order in ipairs({ "size,tier", "tier,size" }) do
				local good = true
				for _, pr in ipairs(probe) do
					local ok, got
					if order == "size,tier" then
						ok, got = pcall(Sz[k], pr[1], pr[2], pr[3])
					else
						ok, got = pcall(Sz[k], pr[1], pr[3], pr[2])
					end
					good = good and ok and type(got) == "number" and K.near(got, pr[4], 1e-9)
				end
				if good then
					return k, order
				end
			end
		end
		return nil
	end

	T.case("S1 decision 3: ReplicatedStorage.Ocean.CreatureSizing: natural spans of all 108 = CreatureSizes.json; visual factors 1 / 1.12 / 1.30 / 1.60; the mild rarity factor 1.00 / 1.06 / 1.12 / 1.19 / 1.27 / 1.35; the visual length of every species x size x rarity (2,592) = span x size factor x rarity factor (Python); the pack's span(id, size) unchanged; unknown ids, sizes and rarities are refused (no placeholder)", function()
		local m = sizingModule()
		if not T.ok(m ~= nil and m:IsA("ModuleScript"), "CreatureSizing exists in ReplicatedStorage.Ocean") then
			return
		end
		local ok, Sz = pcall(require, m:Clone())
		if not T.ok(ok and type(Sz) == "table", "CreatureSizing loads", tostring(Sz)) then
			return
		end
		local spans = Sz.spans
		if type(spans) ~= "table" and type(Sz.natural) == "function" then
			spans = {}
			for kit in pairs(S.span) do
				local okN, v = pcall(Sz.natural, kit)
				spans[kit] = okN and v or nil
			end
			T.note("S1: no CreatureSizing.spans table; the spans were read through CreatureSizing.natural(id)")
		end
		local n = 0
		if T.ok(type(spans) == "table", "CreatureSizing.spans (or natural(id))") then
			for kit, span in pairs(S.span) do
				T.eq(spans[kit], span, "spans[" .. kit .. "]")
				n += 1
			end
			local extra = 0
			for kit in pairs(spans) do
				if S.span[kit] == nil then
					extra += 1
				end
			end
			T.eq(extra, 0, "no span for an unknown id")
		end
		T.eq(n, 108, "108 spans")
		if T.ok(type(Sz.visual) == "table", "CreatureSizing.visual") then
			for size, f in pairs(S.visual) do
				T.ok(K.near(Sz.visual[size], f, 1e-12), "visual." .. size .. " = " .. f, K.show(Sz.visual[size]))
			end
		end
		-- the rarity factor table (any field holding Common = 1 .. Secret = 1.35)
		local rarityTable, rarityName = nil, nil
		for k, v in pairs(Sz) do
			if type(v) == "table" and v.Secret ~= nil and v.Common ~= nil and k ~= "visual" then
				rarityTable, rarityName = v, k
			end
		end
		if rarityTable == nil and type(Sz.rarityFactor) == "function" then
			rarityTable, rarityName = {}, "rarityFactor()"
			for tier in pairs(S.rarity) do
				local okR, v = pcall(Sz.rarityFactor, tier)
				rarityTable[tier] = okR and v or nil
				local okI, vi = pcall(Sz.rarityFactor, table.find(TIERS, tier))
				T.ok(okI and K.near(vi, S.rarity[tier], 1e-12), "rarityFactor(" .. table.find(TIERS, tier) .. ") = " .. S.rarity[tier], K.show(vi))
			end
		end
		if T.ok(rarityTable ~= nil, "a rarity factor table / function in CreatureSizing") then
			for tier, f in pairs(S.rarity) do
				T.ok(K.near(rarityTable[tier], f, 1e-12), rarityName .. "." .. tier .. " = " .. f, K.show(rarityTable[tier]))
			end
			T.note("S1: the rarity factor table is CreatureSizing." .. rarityName)
		end
		-- span(id, size) of the pack: natural x visual
		for kit, span in pairs(S.span) do
			for si, size in ipairs(SIZES) do
				local okS, got = pcall(Sz.span, kit, size)
				local want = S.len[kit][(si - 1) * 6 + 1]
				T.ok(okS and K.near(got, want, 1e-12), "span(" .. kit .. ", " .. size .. ") = " .. want, okS and K.show(got) or tostring(got))
			end
		end
		local name, order = lengthFn(Sz)
		if not T.ok(name ~= nil, "a function (id, size, rarity) -> visual length = span x size factor x rarity factor (probed: goldfish Giant Epic = 4.641)") then
			return
		end
		T.note("S1: the visual length is CreatureSizing." .. name .. "(id, " .. order .. ")")
		local f = Sz[name]
		local function call(id, size, tier)
			if order == "size,tier" then
				return pcall(f, id, size, tier)
			end
			return pcall(f, id, tier, size)
		end
		local count, catalogOk = 0, 0
		for kit, list in pairs(S.len) do
			local ours = K.fish(D, kit).ours
			for si, size in ipairs(SIZES) do
				for t, tier in ipairs(TIERS) do
					local want = list[(si - 1) * 6 + t]
					local okL, got = call(kit, size, tier)
					if okL and K.near(got, want, 1e-12) then
						T.pass()
					else
						T.fail(name .. "(" .. kit .. ", " .. size .. ", " .. tier .. ") = " .. want, okL and K.show(got) or tostring(got))
					end
					count += 1
					local okC, gotC = call(ours, size, tier)
					if okC and K.near(gotC, want, 1e-12) then
						catalogOk += 1
					end
				end
			end
		end
		T.eq(count, 2592, "2,592 lengths")
		T.note("S1: the same function with catalog ids: " .. catalogOk .. " of 2592 right (kit ids are the pack's key)")
		for _, bad in ipairs({ { "missing", "Standard", "Common" }, { "goldfish", "Huge", "Common" }, { "goldfish", "Standard", "Mythic" } }) do
			local okB, got = call(bad[1], bad[2], bad[3])
			T.ok(not okB or got == nil, name .. "(" .. table.concat(bad, ", ") .. ") is refused", K.show(got))
		end
		T.ok(not pcall(Sz.span, "missing"), "span('missing') is refused")
		-- rarity never changes the base body: Common = the pack's span x size
		for kit, list in pairs(S.len) do
			T.ok(list[1] == S.span[kit], kit .. ": Common Standard = the natural span")
		end
	end)

	T.case("S2 decision 4, the shared habitat scale (CreatureSizing.habitatScale): one factor for all residents, <= 1, every resident x factor fits the usable space x padding on every axis, at least one resident touches it (the largest possible factor), relative sizes kept; 300 random tanks of 1..6 residents drawn from the 2,592 visual lengths with the real proportions of the models when present", function()
		local m = sizingModule()
		local ok, Sz = pcall(function()
			return require(m:Clone())
		end)
		if not T.ok(ok and type(Sz) == "table" and type(Sz.habitatScale) == "function", "CreatureSizing.habitatScale exists") then
			return
		end
		local rng = Random.new(4)
		local kits = {}
		for kit in pairs(S.span) do
			table.insert(kits, kit)
		end
		table.sort(kits)
		local floorBinds = 0
		for i = 1, 300 do
			local count = rng:NextInteger(1, 6)
			local bounds, lengths = {}, {}
			for j = 1, count do
				local kit = kits[rng:NextInteger(1, #kits)]
				local L = S.len[kit][rng:NextInteger(1, 24)]
				local hFrac, wFrac = 0.3 + 0.5 * rng:NextNumber(), 0.2 + 0.6 * rng:NextNumber()
				bounds[j] = Vector3.new(L * wFrac, L * hFrac, L)
				lengths[j] = L
			end
			local available = Vector3.new(10 + 70 * rng:NextNumber(), 6 + 30 * rng:NextNumber(), 10 + 70 * rng:NextNumber())
			local padding = ({ nil, 0.7, 0.85, 1 })[rng:NextInteger(1, 4)]
			local okH, k = pcall(Sz.habitatScale, bounds, available, padding)
			local pad = padding or 0.7
			if not T.ok(okH and type(k) == "number" and k > 0, "tank " .. i .. ": a scale", tostring(k)) then
				continue
			end
			T.ok(k <= 1 + 1e-12, "tank " .. i .. ": the scale never enlarges (<= 1)", K.show(k))
			local fits, touches = true, false
			for _, b in ipairs(bounds) do
				for _, axis in ipairs({ "X", "Y", "Z" }) do
					local used = b[axis] * k
					local room = available[axis] * pad
					fits = fits and used <= room * (1 + 1e-9)
					touches = touches or math.abs(used - room) <= room * 1e-9
				end
			end
			T.ok(fits, "tank " .. i .. ": every resident fits the usable space x padding on every axis")
			T.ok(touches or math.abs(k - 1) < 1e-12, "tank " .. i .. ": the largest such factor (one resident touches a bound, or 1)")
			for j = 2, count do
				T.ok(K.near((lengths[j] * k) / (lengths[1] * k), lengths[j] / lengths[1], 1e-9), "tank " .. i .. ": ratio of resident " .. j .. " to 1 kept")
			end
			for _, L in ipairs(lengths) do
				if L * k < 1.5 then
					floorBinds += 1
				end
			end
		end
		T.note("S2: in 300 random tanks " .. floorBinds .. " residents would be shorter than the 1.5-stud readability floor at the pure habitat scale (decision 4 floor applied by the tank code, not judged here)")
	end)

	T.case("S3 the pack's camera fit (Sizing.cameraDistance / occupancy) for every species x size x rarity length: the bounding sphere (+12 %) is inside the view cone at 5 aspects (portrait .46 .. 21:9) x 3 FOVs, and the occupancy grows with the span (a giant fills more of the frame than a tiny fish)", function()
		local m = sizingModule()
		local ok, Sz = pcall(function()
			return require(m:Clone())
		end)
		if not T.ok(ok and type(Sz) == "table" and type(Sz.cameraDistance) == "function" and type(Sz.occupancy) == "function", "CreatureSizing.cameraDistance / occupancy exist") then
			return
		end
		local cases = 0
		for kit, list in pairs(S.len) do
			for idx = 1, 24, 5 do
				local span = list[idx]
				local w, h, d = span, span * 0.6, span * 0.4
				local radius = 0.5 * math.sqrt(w * w + h * h + d * d) * 1.12
				for _, aspect in ipairs({ 0.46, 0.75, 1, 16 / 9, 21 / 9 }) do
					for _, fov in ipairs({ 35, 48, 70 }) do
						local okD, dist = pcall(Sz.cameraDistance, w, h, d, fov, aspect, span)
						local angle = math.min(math.rad(fov) * 0.5, math.atan(math.tan(math.rad(fov) * 0.5) * aspect))
						if okD and dist > radius and math.asin(radius / dist) < angle then
							T.pass()
						else
							T.fail("cameraDistance " .. kit .. " span " .. span .. " aspect " .. aspect .. " fov " .. fov, tostring(dist))
						end
						cases += 1
					end
				end
			end
		end
		T.ok(Sz.occupancy(S.len.the_last_whale[24]) > Sz.occupancy(S.len.megalodon[1]) and Sz.occupancy(S.len.megalodon[1]) > Sz.occupancy(S.len.exp1_orbit_pea[1]), "occupancy: Colossal Secret Prismwake > Megalodon > Orbit Pea")
		T.note("S3: " .. cases .. " camera cases")
	end)

	local function motionModule()
		return (ctx.options.client and ctx.options.client.motion) or (RS:FindFirstChild("Ocean") and RS.Ocean:FindFirstChild("CreatureMotion"))
	end

	local function transforms(model)
		local out = {}
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("Motor6D") then
				out[d:GetFullName() .. "#" .. tostring(#out)] = d.Transform
			end
		end
		return out
	end
	local function sameTransforms(a, b)
		for k, v in pairs(a) do
			local w = b[k]
			if w == nil then
				return false
			end
			if (v.Position - w.Position).Magnitude > 1e-5 then
				return false
			end
			local ax, ay, az = v:ToOrientation()
			local bx, by, bz = w:ToOrientation()
			if math.abs(ax - bx) + math.abs(ay - by) + math.abs(az - bz) > 1e-5 then
				return false
			end
		end
		return true
	end
	local function moved(a)
		for _, v in pairs(a) do
			if v.Position.Magnitude > 1e-4 then
				return true
			end
			local x, y, z = v:ToOrientation()
			if math.abs(x) + math.abs(y) + math.abs(z) > 1e-4 then
				return true
			end
		end
		return false
	end

	T.case("S4 decision 6, CreatureMotion: attach(model, mode) -> handle with step / setMode / destroy for every one of the 36 new models (clones outside the Workspace, near the camera): every mode 'idle' 'swim' 'turn' 'approach' 'reveal' 'aquarium' moves Motor6D.Transform, the pose is a function of the elapsed time (step(t) after other steps gives the same pose again); a model without Family, and the 72 old models, are left alone", function()
		local mm = motionModule()
		if not T.ok(mm ~= nil and mm:IsA("ModuleScript"), "ReplicatedStorage.Ocean.CreatureMotion exists") then
			return
		end
		local ok, Motion = pcall(require, mm:Clone())
		if not T.ok(ok and type(Motion) == "table" and type(Motion.attach) == "function", "CreatureMotion loads with attach()", tostring(Motion)) then
			return
		end
		local folder = ctx.creatures
		local holder = Instance.new("Folder")
		holder.Name = "Exp20MotionProbe"
		table.insert(T.worlds, { close = function()
			holder:Destroy()
		end })
		local cam = workspace.CurrentCamera
		local near = cam and (cam.CFrame * CFrame.new(0, 0, -30)) or CFrame.new()
		local MODES = { "idle", "swim", "turn", "approach", "reveal", "aquarium" }
		for _, row in ipairs(D.new) do
			local src = folder and folder:FindFirstChild(row[1])
			if not src then
				T.fail(row[1] .. ": no model to animate")
				continue
			end
			local model = src:Clone()
			model:PivotTo(near)
			local rest = transforms(model)
			local okA, handle = pcall(Motion.attach, model, "idle", { manual = true, seed = 0 })
			if not T.ok(okA and handle ~= nil, row[1] .. ": attach(model, 'idle') gives a handle", tostring(handle)) then
				model:Destroy()
				continue
			end
			local clock = 0
			for _, mode in ipairs(MODES) do
				local okM, err = pcall(function()
					handle:setMode(mode)
					clock += 5
					handle:step(clock) -- past any cross-fade
					handle:step(clock + 1.37)
				end)
				if T.ok(okM, row[1] .. ": setMode('" .. mode .. "') + step", tostring(err)) then
					local a = transforms(model)
					local anyMove = moved(a)
					if not anyMove then
						handle:step(clock + 2.71)
						anyMove = moved(transforms(model))
					end
					T.ok(anyMove, row[1] .. " (" .. row[5] .. "): mode '" .. mode .. "' moves its joints")
				end
			end
			local okT = pcall(function()
				handle:setMode("swim")
				handle:step(100)
				handle:step(104.25)
			end)
			if okT then
				local a = transforms(model)
				handle:step(109.5)
				handle:step(101.5)
				handle:step(104.25)
				local b = transforms(model)
				T.ok(sameTransforms(a, b), row[1] .. ": the pose at t = 104.25 s is the same after steps at 109.5 and 101.5 s (elapsed time, not per-frame increments)")
			end
			local okD = pcall(function()
				handle:destroy()
			end)
			T.ok(okD, row[1] .. ": handle:destroy()")
			-- a copy without Family is left alone
			local bare = src:Clone()
			bare:SetAttribute("Family", nil)
			bare:PivotTo(near)
			local before = transforms(bare)
			local okB, h2 = pcall(Motion.attach, bare, "swim", { manual = true, seed = 0 })
			if okB and h2 ~= nil and type(h2) == "table" and h2.step then
				pcall(function()
					h2:step(3.3)
				end)
			end
			T.ok(okB and sameTransforms(before, transforms(bare)), row[1] .. " without Family: left alone", tostring(h2))
			if okB and type(h2) == "table" and h2.destroy then
				pcall(function()
					h2:destroy()
				end)
			end
			bare:Destroy()
			model:Destroy()
			task.wait()
		end
		-- the 72 keep their own animator: attach leaves them alone
		local sigs = require(ctx.home.Old19Models:Clone())
		local left = 0
		for name in pairs(sigs) do
			local src = folder and folder:FindFirstChild(name)
			if src then
				local model = src:Clone()
				local before = {}
				for _, d in ipairs(model:GetDescendants()) do
					if d:IsA("BasePart") then
						before[d] = d.CFrame
					end
				end
				local before2 = transforms(model)
				local okA, h = pcall(Motion.attach, model, "swim", { manual = true, seed = 0 })
				if okA and type(h) == "table" and h.step then
					pcall(function()
						h:step(2.2)
					end)
				end
				local same = okA and sameTransforms(before2, transforms(model))
				for part, cf in pairs(before) do
					same = same and (part.CFrame.Position - cf.Position).Magnitude < 1e-6
				end
				if same then
					left += 1
					T.pass()
				else
					T.fail(name .. ": an old model was changed by CreatureMotion.attach / step", tostring(h))
				end
				if okA and type(h) == "table" and h.destroy then
					pcall(function()
						h:destroy()
					end)
				end
				model:Destroy()
			end
		end
		T.note("S4: " .. left .. " of 72 old models left alone")
	end)

	T.case("S7 decision 3 / 4 in the shared FishFactory (the tank and display path): visualLength(catalog id, size, rarity) = the Python length for all 2,592; tankPlan(residents) gives ONE scale for the tank, shown lengths = visual x scale (relative sizes kept) except residents lifted to the 1.5-stud floor, every shown body inside the tank's water box; 400 random tanks of 1..8 residents plus the extremes", function()
		local load = K.modules(ctx)
		local okF, FF = pcall(load, "FishFactory")
		if not T.ok(okF and type(FF) == "table" and type(FF.tankPlan) == "function" and type(FF.visualLength) == "function", "FishFactory.tankPlan / visualLength", tostring(FF)) then
			return
		end
		local Config = load("Config")
		for kit, list in pairs(S.len) do
			local ours = K.fish(D, kit).ours
			for si, size in ipairs(SIZES) do
				for t, tier in ipairs(TIERS) do
					local want = list[(si - 1) * 6 + t]
					local ok, got = pcall(FF.visualLength, ours, size, t)
					if ok and K.near(got, want, 1e-12) then
						T.pass()
					else
						T.fail("FishFactory.visualLength(" .. ours .. ", " .. size .. ", " .. t .. ") = " .. want, ok and K.show(got) or tostring(got))
					end
				end
			end
		end
		local tank = Config.layout and Config.layout.tank
		local room = (tank and typeof(tank.size) == "Vector3") and tank.size or nil
		T.ok(room ~= nil, "Config.layout.tank.size")
		room = room or Vector3.new(32, 13.8, 30)
		local ids = {}
		for z, zone in ipairs(D.zones) do
			for _, f in ipairs(zone[8]) do
				table.insert(ids, f[3])
			end
		end
		local rng = Random.new(7)
		local floorHits, residentsTotal, plans = 0, 0, 0
		local function tryPlan(residents, label)
			local ok, plan = pcall(FF.tankPlan, residents)
			if not T.ok(ok and type(plan) == "table" and type(plan.scale) == "number", label .. ": a plan", tostring(plan)) then
				return
			end
			plans += 1
			T.ok(plan.scale > 0 and plan.scale <= 1 + 1e-12, label .. ": scale in (0, 1]", K.show(plan.scale))
			for i, r in ipairs(residents) do
				local e = plan.bySlot[r.slot]
				residentsTotal += 1
				if T.ok(type(e) == "table", label .. ": an entry for slot " .. r.slot) then
					local visual = FF.visualLength(r.id, r.size, r.tier)
					if e.floored then
						floorHits += 1
						T.ok(math.abs(e.length - 1.5) < 1e-9 and visual * plan.scale < 1.5, label .. ": a floored resident is shown 1.5 studs long and only when visual x scale < 1.5", K.show(e.length))
					else
						T.ok(K.near(e.length, visual * plan.scale, 1e-9), label .. ": slot " .. r.slot .. " shown = visual x the one scale", K.show(e.length) .. " vs " .. tostring(visual * plan.scale))
						T.ok(e.length >= 1.5 - 1e-9, label .. ": slot " .. r.slot .. " not shorter than the 1.5-stud floor", K.show(e.length))
					end
					local x = typeof(e.extent) == "Vector3" and e.extent or Vector3.new(math.huge, 0, 0)
					local level = math.min(room.X, room.Z)
					T.ok(x.X <= level + 1e-6 and x.Z <= level + 1e-6 and x.Y <= room.Y + 1e-6, label .. ": slot " .. r.slot .. " body (" .. string.format("%.2f x %.2f x %.2f", x.X, x.Y, x.Z) .. ") inside the tank water " .. tostring(room))
				end
			end
		end
		local SIZE_LIST = SIZES
		for i = 1, 400 do
			local residents = {}
			for slot = 1, rng:NextInteger(1, 8) do
				table.insert(residents, { slot = slot, id = ids[rng:NextInteger(1, #ids)], size = SIZE_LIST[rng:NextInteger(1, 4)], tier = rng:NextInteger(1, 6), mutation = D.mutations[rng:NextInteger(1, 4)] })
			end
			tryPlan(residents, "tank " .. i)
			if i % 50 == 0 then
				task.wait()
			end
		end
		tryPlan({ { slot = 1, id = "72-Prismwake-Sovereign", size = "Colossal", tier = 6, mutation = "Celestial" }, { slot = 2, id = "106-Orbit-Pea", size = "Standard", tier = 1, mutation = "Natural" }, { slot = 3, id = "37-Bubble-Sprite", size = "Standard", tier = 1, mutation = "Natural" } }, "extremes")
		tryPlan({ { slot = 1, id = "106-Orbit-Pea", size = "Standard", tier = 1, mutation = "Natural" } }, "one Orbit Pea")
		T.note("S7 (decision 4, how often the floor binds): " .. floorHits .. " of " .. residentsTotal .. " residents in " .. plans .. " random / extreme tanks were lifted to the 1.5-stud floor")
	end)

	T.case("S8 decision 4 on the REAL PierBuilder (a clone built into the Edit Workspace and removed again): lot 2's tank with giant / tiny / new residents: Exhibits.HabitatScale = FishFactory.tankPlan of the residents, every Exhibit<slot>.ShownLength = its planned length and the built creature is that long (built fresh, Length attribute); after the residents change the scale is re-applied and every creature is rebuilt at its new planned length (no repeated shrinking); every part of every resident lies inside the tank's water (under the glass floor, inside the walls) and inside the lot's strip", function()
		local server = game:GetService("ServerScriptService"):FindFirstChild("Ocean")
		local source = ctx.server:FindFirstChild("PierBuilder") or (server and server:FindFirstChild("PierBuilder"))
		if not T.ok(source ~= nil, "a PierBuilder to build") then
			return
		end
		local waited = 0
		while workspace:FindFirstChild("Ocean") and waited < 20 do
			task.wait(2)
			waited += 2
		end
		if workspace:FindFirstChild("Ocean") then
			T.note("S8 SKIPPED: Workspace.Ocean exists in Edit (another job's preview?)")
			return
		end
		local keep = {}
		for _, child in ipairs(workspace:GetChildren()) do
			keep[child] = true
		end
		local folder = ctx.H.sandbox(ctx.server, ctx.shared)
		local function cleanup()
			for _, child in ipairs(workspace:GetChildren()) do
				if not keep[child] and not child:IsA("Terrain") and not child:IsA("Camera") then
					pcall(function()
						child:Destroy()
					end)
				end
			end
			folder:Destroy()
		end
		table.insert(T.worlds, { close = cleanup })
		if not folder:FindFirstChild("Lots") then
			local l = ctx.shared:FindFirstChild("Lots") or RS.Ocean:FindFirstChild("Lots")
			l:Clone().Parent = folder
		end
		-- every module the builder reads comes from this sandbox (a live module required in the Edit
		-- command context may be a cached older version)
		K.complete(folder, ctx.shared)
		local pb = source:Clone()
		local text, n = string.gsub(pb.Source, 'ReplicatedStorage:WaitForChild%("Ocean"%)', "script.Parent")
		text = string.gsub(text, 'game:GetService%("ReplicatedStorage"%):WaitForChild%("Ocean"%)', "script.Parent")
		pb.Source = text
		pb.Parent = folder
		T.ok(n >= 1, "the builder's Ocean folder pointed at the sandbox", tostring(n))
		local PB = require(folder.PierBuilder)
		local Lots = require(folder.Lots)
		local loadM = K.modules(ctx)
		local FF = loadM("FishFactory")
		local Config = loadM("Config")
		PB.build()
		task.wait()
		local k = 2
		PB.setOwner(k, 777, "Verifier")
		local set = PB.forLot(k)
		local tank = Config.layout.tank
		local center = Lots.point(k, tank.center)
		local lo, hi = center - tank.size / 2, center + tank.size / 2
		local offsetX = Lots.point(k, Vector3.zero).X
		local function pierOf()
			return workspace.Ocean.Piers:FindFirstChild("Pier" .. k)
		end
		local function check(residents, label)
			for i = 1, 8 do
				set.setExhibit(i, nil)
			end
			for _, r in ipairs(residents) do
				set.setExhibit(r.slot, r.id, { size = r.size, mutation = r.mutation, tier = r.tier, tierName = TIERS[r.tier] })
			end
			for _ = 1, 6 do
				task.wait()
			end
			local plan = FF.tankPlan(residents)
			local exhibits = pierOf():FindFirstChild("Exhibits", true)
			if not T.ok(exhibits ~= nil, label .. ": the Exhibits folder") then
				return
			end
			T.ok(K.near(exhibits:GetAttribute("HabitatScale"), plan.scale, 1e-9), label .. ": Exhibits.HabitatScale = tankPlan scale " .. plan.scale, K.show(exhibits:GetAttribute("HabitatScale")))
			for _, r in ipairs(residents) do
				local ex = exhibits:FindFirstChild("Exhibit" .. r.slot)
				local entry = plan.bySlot[r.slot]
				if T.ok(ex ~= nil and entry ~= nil, label .. ": Exhibit" .. r.slot .. " (" .. r.id .. ")") then
					T.ok(K.near(ex:GetAttribute("ShownLength"), entry.length, 1e-6), label .. ": Exhibit" .. r.slot .. ".ShownLength = planned " .. string.format("%.4f", entry.length), K.show(ex:GetAttribute("ShownLength")))
					local fish = ex:FindFirstChild("Fish")
					if T.ok(fish ~= nil, label .. ": Exhibit" .. r.slot .. " has its creature") then
						local built = fish:GetAttribute("Length")
						T.ok(type(built) == "number" and math.abs(built - entry.length) <= 1e-3, label .. ": " .. r.id .. " built at its planned length (fresh)", K.show(built))
						local out = {}
						for _, part in ipairs(fish:GetDescendants()) do
							if part:IsA("BasePart") and part.Transparency < 1 then
								local h = part.Size / 2
								for _, sx in ipairs({ -1, 1 }) do
									for _, sy in ipairs({ -1, 1 }) do
										for _, sz in ipairs({ -1, 1 }) do
											local p = part.CFrame:PointToWorldSpace(Vector3.new(sx * h.X, sy * h.Y, sz * h.Z))
											if p.X < lo.X - 0.05 or p.Y < lo.Y - 0.05 or p.Z < lo.Z - 0.05 or p.X > hi.X + 0.05 or p.Y > hi.Y + 0.05 or p.Z > hi.Z + 0.05 or math.abs(p.X - offsetX) > 22 then
												table.insert(out, part.Name)
											end
										end
									end
								end
							end
						end
						T.ok(#out == 0, label .. ": every part of " .. r.id .. " inside the tank water " .. tostring(lo) .. " .. " .. tostring(hi) .. " and the lot strip", #out .. " corners outside: " .. table.concat(out, ", ", 1, math.min(#out, 6)))
					end
				end
			end
			return plan
		end
		local A = {
			{ slot = 1, id = "72-Prismwake-Sovereign", size = "Colossal", tier = 6, mutation = "Celestial" },
			{ slot = 2, id = "106-Orbit-Pea", size = "Standard", tier = 1, mutation = "Natural" },
			{ slot = 3, id = "01-Sunstar-Koi", size = "Standard", tier = 1, mutation = "Natural" },
			{ slot = 4, id = "41-Gilded-Megalodon", size = "Giant", tier = 4, mutation = "Gilded" },
			{ slot = 5, id = "108-Astral-Bloom-Titan", size = "Large", tier = 5, mutation = "Prismatic" },
			{ slot = 6, id = "93-Maw-Of-The-Trench", size = "Standard", tier = 3, mutation = "Natural" },
		}
		local B = {
			{ slot = 1, id = "106-Orbit-Pea", size = "Standard", tier = 1, mutation = "Natural" },
			{ slot = 2, id = "37-Bubble-Sprite", size = "Large", tier = 2, mutation = "Natural" },
			{ slot = 3, id = "91-Pip-Abyssal", size = "Standard", tier = 6, mutation = "Celestial" },
			{ slot = 4, id = "84-Dreambell-Leviathan", size = "Standard", tier = 4, mutation = "Natural" },
		}
		local C = {}
		for i = 1, 8 do
			local row = D.new[(i * 5) % 36 + 1]
			table.insert(C, { slot = i, id = row[1], size = SIZES[i % 4 + 1], tier = i % 6 + 1, mutation = D.mutations[i % 4 + 1] })
		end
		local pa = check(A, "tank A (giants + tiny)")
		local pb = check(B, "tank B (tiny only)")
		local pc = check(C, "tank C (eight new species)")
		local pa2 = check(A, "tank A again (residents changed back)")
		if pa and pa2 then
			T.ok(K.near(pa.scale, pa2.scale, 1e-12), "the same residents give the same scale again (applied to fresh clones, no repeated shrinking)")
		end
		T.note("S8 floor hits: A " .. tostring(pa and pa.floorHits) .. " of 6, B " .. tostring(pb and pb.floorHits) .. " of 4, C " .. tostring(pc and pc.floorHits) .. " of 8; scales " .. tostring(pa and pa.scale) .. " / " .. tostring(pb and pb.scale) .. " / " .. tostring(pc and pc.scale))
	end)

	T.case("S5 the reveal Directory (ReplicatedStorage.OceanReveal.Directory) lists the 36 new kit ids with their name and biome (zone = stage) and NO rarity (decision 1; the reveal reads stage / tier / cash from the receipt)", function()
		local rev = RS:FindFirstChild("OceanReveal")
		local dir = rev and rev:FindFirstChild("Directory")
		if not T.ok(dir ~= nil, "OceanReveal.Directory exists") then
			return
		end
		local ok, Dir = pcall(require, dir:Clone())
		if not T.ok(ok and type(Dir) == "table", "Directory loads", tostring(Dir)) then
			return
		end
		local fish = Dir.fish or {}
		for _, row in ipairs(D.new) do
			local e = fish[row[2]] or fish[row[1]]
			if T.ok(type(e) == "table", "Directory.fish[" .. row[2] .. "]") then
				T.eq(e.name, row[3], row[2] .. ": name")
				T.ok(e.zone == row[4] or e.stage == row[4], row[2] .. ": zone / stage " .. row[4], K.show(e.zone or e.stage))
				T.eq(e.rarity, nil, row[2] .. ": no rarity")
			end
		end
		-- the 72 old rows are kept
		local old72 = 0
		for z, zone in ipairs(D.zones) do
			for i = 1, 6 do
				local e = fish[zone[8][i][1]]
				if e and e.name == zone[8][i][2] and e.zone == z then
					old72 += 1
				end
			end
		end
		T.eq(old72, 72, "the 72 old Directory rows are kept")
	end)

	T.case("S6 static: every live script compiles and is at most 200,000 characters; no server / money module (ServerScriptService.Ocean except the world builders, Cash, Income, BigCash, LuckyOdds, CatchMath, DepthPools, MonsterCatalog, Config) requires CreatureSizing (presentation only, decision 3); the Edit Workspace is Terrain + Camera and StarterGui is empty", function()
		local roots = { game:GetService("ServerScriptService"), RS, game:GetService("StarterPlayer"), game:GetService("ReplicatedFirst") }
		local count, biggest, bigName = 0, 0, ""
		for _, root in ipairs(roots) do
			for _, s in ipairs(root:GetDescendants()) do
				if s:IsA("LuaSourceContainer") and not s:FindFirstAncestor("OceanAssets") then
					count += 1
					local src = s.Source
					if #src > biggest then
						biggest, bigName = #src, s:GetFullName()
					end
					T.ok(#src <= 200000, s:GetFullName() .. ": at most 200,000 characters", tostring(#src))
					local fn, err = loadstring(src)
					T.ok(fn ~= nil, s:GetFullName() .. " compiles", tostring(err))
				end
			end
			task.wait()
		end
		T.note("S6: " .. count .. " scripts; the largest " .. bigName .. " = " .. biggest .. " characters")
		local money = {}
		for _, s in ipairs(ctx.server:GetDescendants()) do
			-- the world builders draw the tank (presentation): they may size what they show
			-- (phase 22, SERVER job: Profile reads the VISUAL length for the read-only "largest" record, CONTRACT22
			-- decision 1; the staging test tools ZHarness / ZCases / ZPatch are not game code)
			local exempt = s.Name == "Profile" or s.Name == "ZHarness" or s.Name == "ZPatch" or s:FindFirstAncestor("ZCases") ~= nil or s.Name == "ZCases"
			if s:IsA("LuaSourceContainer") and s.Name ~= "PierBuilder" and s.Name ~= "HubBuilder" and not exempt then
				table.insert(money, s)
			end
		end
		for _, name in ipairs({ "Cash", "Income", "BigCash", "LuckyOdds", "CatchMath", "DepthPools", "MonsterCatalog", "Config" }) do
			local m = ctx.shared:FindFirstChild(name)
			if m then
				table.insert(money, m)
			end
		end
		for _, s in ipairs(money) do
			T.ok(string.find(s.Source, "CreatureSizing", 1, true) == nil, s:GetFullName() .. " does not use CreatureSizing")
		end
		local ws = {}
		for _, c in ipairs(workspace:GetChildren()) do
			table.insert(ws, c.Name .. ":" .. c.ClassName)
		end
		table.sort(ws)
		T.eq(table.concat(ws, ","), "Camera:Camera,Terrain:Terrain", "Workspace = Terrain + Camera")
		T.eq(#game:GetService("StarterGui"):GetChildren(), 0, "StarterGui is empty")
		-- information: the size factors written elsewhere than CreatureSizing
		local hits = {}
		for _, root in ipairs({ RS, game:GetService("StarterPlayer") }) do
			for _, s in ipairs(root:GetDescendants()) do
				if s:IsA("LuaSourceContainer") and s.Name ~= "CreatureSizing" and not s:FindFirstAncestor("Art") then
					local src = s.Source
					if string.find(src, "1.27", 1, true) and string.find(src, "1.35", 1, true) and string.find(src, "1.19", 1, true) then
						table.insert(hits, s:GetFullName())
					end
				end
			end
		end
		if #hits > 0 then
			T.note("S6 (information): scripts other than CreatureSizing that contain the rarity factors 1.19 / 1.27 / 1.35: " .. table.concat(hits, ", "))
		end
	end)
end
