return function()
	local A = shared.GL23
	local S = A.S
	local piers = A.world.Ocean.Piers
	A.TS = require(S.Client.TankSwim)
	A.T = os.clock()
	A.TS._test({
		pierOf = function(k) return piers:FindFirstChild("Pier" .. k) end,
		now = function() return A.T end,
		serverNow = function() return workspace:GetServerTimeNow() end,
		eye = A.eye or Vector3.new(0, 12, 20),
		owner = function(k) return A.owner and A.owner[k] or nil end,
		popParent = S.Pops,
	})
	local TS = A.TS
	local L = require(S.Ocean.Config).layout
	A.L = L
	local function lotBox(k, b)
		local c = b.center + Vector3.new(L.lotOffsets[k], 0, 0)
		return c - b.size * 0.5, c + b.size * 0.5
	end
	-- how far a model pokes out of the water (and, in the glass room, into the tunnel's glass box)
	local function poke(model, k)
		local wb = L.glass and L.glass.water or L.tank
		local lo, hi = lotBox(k, wb)
		local olo, ohi
		if L.glass then olo, ohi = lotBox(k, L.glass.tunnel) end
		local out, into = 0, 0
		for _, p in ipairs(model:GetDescendants()) do
			if p:IsA("BasePart") and p.Transparency < 0.98 then
				local cf, s = p.CFrame, p.Size * 0.5
				for _, sx in ipairs({ -1, 1 }) do for _, sy in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
					local w = cf:PointToWorldSpace(Vector3.new(sx * s.X, sy * s.Y, sz * s.Z))
					out = math.max(out, lo.X - w.X, w.X - hi.X, lo.Y - w.Y, w.Y - hi.Y, lo.Z - w.Z, w.Z - hi.Z)
					if olo then
						local d = math.min(w.X - olo.X, ohi.X - w.X, w.Y - olo.Y, ohi.Y - w.Y, w.Z - olo.Z, ohi.Z - w.Z)
						if d > into then into = d end
					end
				end end end
			end
		end
		return out, into
	end
	A.poke = poke
	function A.run(seconds, onFrame)
		local dt = 1 / 30
		local n = math.floor(seconds / dt + 0.5)
		A.stats = A.stats or {}
		for i = 1, n do
			A.T = A.T + dt
			TS._step(dt)
			TS._stepPops()
			if onFrame then onFrame(i) end
			if i % 3 == 0 then
				for k = 1, 4 do
					local ls = TS._state.lots[k]
					if ls then
						for slot, rec in pairs(ls.fish) do
							local key = k .. ":" .. slot
							local st = A.stats[key] or { out = 0, into = 0, n = 0 }
							A.stats[key] = st
							st.name, st.len, st.kind = rec.name, rec.len, rec.kind
							local o, d = poke(rec.fish, k)
							if o > st.out then st.out = o st.atO = rec.kind .. (rec.arrive and "+arr" or "") .. string.format(" (%.1f,%.1f,%.1f)", rec.p.X, rec.p.Y, rec.p.Z) end
							if d > st.into then st.into = d st.atI = rec.kind .. (rec.arrive and "+arr" or "") .. string.format(" (%.1f,%.1f,%.1f) side %s", rec.p.X, rec.p.Y, rec.p.Z, tostring(rec.obsSide)) end
							st.n += 1
						end
					end
				end
			end
			if i % 20 == 0 then task.wait() end
		end
	end
	function A.report(all)
		local keys = {} for key in pairs(A.stats) do table.insert(keys, key) end table.sort(keys)
		local out, wo, wi = {}, 0, 0
		for _, key in ipairs(keys) do
			local st = A.stats[key]
			wo = math.max(wo, st.out) wi = math.max(wi, st.into)
			if all or st.out > 0 or st.into > 0 then
				table.insert(out, string.format("%s %s %s len %.1f outside %.3f %s into-tunnel %.3f %s n %d", key, st.name, st.kind, st.len, st.out, st.out > 0 and st.atO or "", st.into, st.into > 0 and st.atI or "", st.n))
			end
		end
		return string.format("worst outside the water %.3f, worst into the tunnel %.3f", wo, wi) .. "\n" .. table.concat(out, "\n")
	end
	function A.kinds()
		local out = {}
		for k = 1, 4 do
			local ls = TS._state.lots[k]
			local kinds = {}
			if ls then for slot, rec in pairs(ls.fish) do table.insert(kinds, slot .. "=" .. tostring(rec.kind) .. (rec.curious and "*" or "") .. (rec.featured and "F" or "") .. string.format("(%.1f)", rec.len)) end end
			table.sort(kinds)
			table.insert(out, "lot " .. k .. " " .. table.concat(kinds, " ") .. (ls and ls.weave and (" weave " .. #ls.weave.pts) or "") .. (ls and ls.schools and (" schools " .. #ls.schools) or ""))
		end
		return table.concat(out, "\n")
	end
	return A
end
