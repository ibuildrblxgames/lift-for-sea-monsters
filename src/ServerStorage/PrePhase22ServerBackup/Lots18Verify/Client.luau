--!nonstrict
-- Lots18Verify.Client: what can be checked of the client half without Play. The client's one lot
-- helper (StarterPlayerScripts.Ocean.MyLot, written in phase 18) is a plain module: a CLONE of it is
-- required here in Edit (no LocalPlayer) and driven through its own test seam MyLot._force(k).
--   C1  MyLot: every position entry of Config.layout is moved by the CONTRACT's offset on lot k,
--       every size / radius / height and the dive stage stay; tankHome / tankRoam / bayCubeCenter;
--       lotOf / isMine on pier-shaped instances; nothing waits forever
return function(ctx)
	local T, K = ctx.T, ctx.K
	local OFF = K.OFFSETS

	-- the lot-1 POSITIONS of Config.layout as this checker reads the layout (CONTRACT18 CLIENT:
	-- feetMarker, spawn, pullup, training, shop, plot, plotSign, tank ..), independent of MyLot's list
	local MOVED = {
		origin = true, deckCenter = true, spawn = true, feetMarker = true, cubeUp = true, tankDrop = true,
		training = true, plotSign = true,
		["launchPad.center"] = true, ["plot.center"] = true, ["tank.center"] = true, ["tankAbove.center"] = true,
		["hatch.center"] = true, ["pullup.barCenter"] = true, ["pullup.standPos"] = true, ["pullup.upgradePost"] = true,
		["shop.pos"] = true, ["shop.counter"] = true,
	}

	T.case("C1 the client's lot helper MyLot (a clone, in Edit, MyLot._force(k)): on lot k every position of Config.layout is lot 1's moved by { 0, 44, -44, 88 }[k] along X, every size, radius, height, Z line and the dive stage are unchanged; tankHome / tankRoam / bayCubeCenter move with the lot; lotOf / isMine; no wait is endless", function()
		local source = game:GetService("StarterPlayer"):FindFirstChild("MyLot", true)
		if source == nil or not source:IsA("ModuleScript") then
			T.note("C1 SKIPPED: no ModuleScript MyLot under StarterPlayer (the client has no such helper)")
			return
		end
		-- a fresh copy with fresh copies of the shared modules beside it (never the cached live
		-- instances)
		local box = Instance.new("Folder")
		box.Name = "Ocean"
		local shared = game:GetService("ReplicatedStorage").Ocean
		for _, module in ipairs(shared:GetChildren()) do
			if module:IsA("ModuleScript") then
				module:Clone().Parent = box -- (Config needs its sibling modules)
			end
		end
		local clone = source:Clone()
		local text, swaps = string.gsub(clone.Source, 'ReplicatedStorage:WaitForChild%("Ocean"%)', "script.Parent")
		if swaps > 0 then
			clone.Source = text
		else
			T.note("C1: MyLot does not reach the shared modules through ReplicatedStorage:WaitForChild(\"Ocean\"): the clone uses the live (possibly cached) Config / Lots")
		end
		clone.Parent = box
		table.insert(T.worlds, { close = function()
			box:Destroy()
		end })
		local MyLot = require(clone)
		local Config = require(box.Config)
		local L = Config.layout
		T.eq(MyLot.count, 4, "MyLot.count")
		-- without a player and without a forced lot: lot 1, at once
		local t0 = os.clock()
		T.eq(MyLot.now(), 1, "MyLot.now() without a known lot")
		T.eq(MyLot.lot(0.2), 1, "MyLot.lot(0.2) without a known lot")
		T.ok(os.clock() - t0 < 1.5, "MyLot.lot(0.2) returns within its timeout", string.format("%.2f s", os.clock() - t0))
		for k = 1, 4 do
			MyLot._force(k)
			T.eq(MyLot.now(), k, "forced lot " .. k .. ": MyLot.now()")
			T.eq(MyLot.known(), true, "forced lot " .. k .. ": MyLot.known()")
			local view = MyLot.layout
			local off = Vector3.new(OFF[k], 0, 0)
			local checked, wrong = 0, {}
			local function one(path, a, b)
				checked += 1
				local want = a
				if MOVED[path] or string.match(path, "^bays%.%d+$") then
					if typeof(a) == "Vector3" then
						want = a + off
					elseif typeof(a) == "CFrame" then
						want = a + off
					end
				end
				local same = b == want
				if typeof(want) == "Vector3" and typeof(b) == "Vector3" then
					same = (b - want).Magnitude < 1e-4
				elseif typeof(want) == "CFrame" and typeof(b) == "CFrame" then
					same = (b.Position - want.Position).Magnitude < 1e-4 and b.Rotation == want.Rotation
				end
				if not same and #wrong < 6 then
					wrong[#wrong + 1] = path .. ": expected " .. tostring(want) .. ", got " .. tostring(b)
				end
			end
			for key, value in pairs(L) do
				if type(value) == "table" then
					for name, inner in pairs(value) do
						one(key .. "." .. tostring(name), inner, view[key] and view[key][name])
					end
				else
					one(key, value, view[key])
				end
			end
			T.ok(#wrong == 0, "lot " .. k .. ": MyLot.layout = Config.layout with the " .. "positions moved by " .. OFF[k] .. " (" .. checked .. " entries)", table.concat(wrong, "; "))
			T.ok(view.stageOrigin == L.stageOrigin, "lot " .. k .. ": the dive stage (stageOrigin) is the same place on every lot")
			T.ok((MyLot.point(Vector3.new(1, 2, 3)) - Vector3.new(1 + OFF[k], 2, 3)).Magnitude < 1e-4, "lot " .. k .. ": MyLot.point")
			T.ok((MyLot.toLot1(Vector3.new(1 + OFF[k], 2, 3)) - Vector3.new(1, 2, 3)).Magnitude < 1e-4, "lot " .. k .. ": MyLot.toLot1")
			local slots = Config.tuning.slots or 8
			local bad = {}
			for i = 1, math.max(slots, 11) do
				local okH, home = pcall(Config.tankHome, i)
				if okH and typeof(home) == "Vector3" then
					if (MyLot.tankHome(i) - (home + off)).Magnitude > 1e-4 then
						bad[#bad + 1] = "tankHome(" .. i .. ")"
					end
				end
				local okR, roam = pcall(Config.tankRoam, i)
				if okR and type(roam) == "table" and typeof(roam.center) == "Vector3" then
					local mine = MyLot.tankRoam(i)
					if (mine.center - (roam.center + off)).Magnitude > 1e-4 or mine.half ~= roam.half then
						bad[#bad + 1] = "tankRoam(" .. i .. ")"
					end
					for j = 1, 4 do
						if (MyLot.tankRoamOn(j, i).center - (roam.center + Vector3.new(OFF[j], 0, 0))).Magnitude > 1e-4 then
							bad[#bad + 1] = "tankRoamOn(" .. j .. ", " .. i .. ")"
						end
					end
				end
				local okB, bay = pcall(Config.bayCubeCenter, i, 4)
				if okB and typeof(bay) == "Vector3" then
					if (MyLot.bayCubeCenter(i, 4) - (bay + off)).Magnitude > 1e-4 then
						bad[#bad + 1] = "bayCubeCenter(" .. i .. ")"
					end
				end
			end
			T.ok(#bad == 0, "lot " .. k .. ": tankHome / tankRoam / tankRoamOn / bayCubeCenter are lot 1's moved by the offset", table.concat(bad, ", ", 1, math.min(#bad, 8)))
		end
		-- lotOf / isMine on pier-shaped instances (outside the DataModel)
		local piers = Instance.new("Folder")
		piers.Name = "Piers"
		local inside = {}
		for k = 1, 4 do
			local model = Instance.new("Model")
			model.Name = "Pier" .. k
			model:SetAttribute("Lot", k)
			model.Parent = piers
			local pads = Instance.new("Folder")
			pads.Name = "Pads"
			pads.Parent = model
			local pad = Instance.new("Part")
			pad.Name = "PadBait"
			pad.Parent = pads
			inside[k] = pad
		end
		MyLot._force(3)
		for k = 1, 4 do
			T.eq(MyLot.lotOf(inside[k]), k, "MyLot.lotOf(a pad inside Pier" .. k .. ")")
			T.eq(MyLot.isMine(inside[k]), k == 3, "on lot 3: MyLot.isMine(a pad inside Pier" .. k .. ")")
		end
		local stray = Instance.new("Part")
		T.eq(MyLot.lotOf(stray), nil, "MyLot.lotOf(a part outside every pier)")
		T.eq(MyLot.isMine(stray), false, "MyLot.isMine(a part outside every pier)")
		stray:Destroy()
		piers:Destroy()
		-- the pier is not there (Edit): waitPier gives up
		t0 = os.clock()
		local pier = MyLot.waitPier(0.3)
		T.ok(pier == nil and os.clock() - t0 < 1.5, "MyLot.waitPier(0.3) without a pier returns nil in time (nothing waits forever)", string.format("%s after %.2f s", tostring(pier), os.clock() - t0))
		MyLot._force(nil)
		MyLot.adopt(4)
		T.eq(MyLot.now(), 4, "MyLot.adopt(snapshot.lot = 4): the lot of a Snapshot counts when the attribute is late")
	end)
end
