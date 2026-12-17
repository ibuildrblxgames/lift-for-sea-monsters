return function(k, slot, speciesId, variant, seconds)
	local A = shared.AQ22
	local PB, TS = A.PB, A.TS
	local piers = A.world.Ocean.Piers
	local out = {}
	local h = PB.forLot(k)
	h.setExhibit(slot, speciesId, variant) h.setDisc(slot, true) h.setMedallion(true)
	task.wait() task.wait()
	local ex = piers["Pier" .. k].Exhibits["Exhibit" .. slot]
	table.insert(out, string.format("dock lot %d slot %d %s -> Arrival %s Name=%s", k, slot, speciesId, tostring(ex:GetAttribute("Arrival") ~= nil), tostring(ex:GetAttribute("Name"))))
	local L = A.L
	local off = Vector3.new(L.lotOffsets[k], 0, 0)
	local traj, minSmall, popSeen, popText, rec0 = {}, math.huge, false, "", nil
	local glassMin = math.huge
	A.run(seconds or 7, function(i)
		local ls = TS._state.lots[k]
		local rec = ls and ls.fish[slot]
		if rec and rec.exhibit == ex then
			rec0 = rec
			local p = rec.p - off
			if i % 10 == 1 then
				table.insert(traj, string.format("t%.1f(%.1f,%.1f,%.1f)%s", i / 30, p.X, p.Y, p.Z, rec.arrive and "A" or ""))
			end
			glassMin = math.min(glassMin, Vector3.new(p.X, 0, p.Z - 30).Magnitude)
			if rec.arrive and i > 15 then
				for _, o in pairs(ls.fish) do
					if o ~= rec and o.len < rec.len then
						minSmall = math.min(minSmall, (o.p - rec.p).Magnitude - o.radius - rec.radius)
					end
				end
			end
		end
		for _, g in ipairs(A.S.Pops:GetChildren()) do
			popSeen = true
			local body = g:FindFirstChild("Body")
			local a, b = body and body:FindFirstChild("CreatureName"), body and body:FindFirstChild("Tag")
			popText = (a and a.Text or "?") .. " / " .. (b and b.Text or "?") .. string.format(" offsetY %.1f", g.StudsOffsetWorldSpace.Y)
		end
	end)
	table.insert(out, "path (lot-local; hatch (0,0.5,41.25), glass centre (0,0.5,30)): " .. table.concat(traj, " "))
	table.insert(out, string.format("len %.1f radius %.1f; closest pass under the glass centre (xz) %.1f; smaller fish min body gap during arrival (after 0.5 s) %.2f", rec0 and rec0.len or -1, rec0 and rec0.radius or -1, glassMin, minSmall))
	table.insert(out, "pop seen " .. tostring(popSeen) .. " : " .. popText .. " ; pops left " .. #A.S.Pops:GetChildren())
	return table.concat(out, "\n")
end
