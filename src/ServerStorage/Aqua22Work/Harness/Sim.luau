return function()
	local A = shared.AQ22
	local S = A.S
	local piers = A.world.Ocean.Piers
	if not A.TS then
		A.TS = require(S.Client.TankSwim)
		A.T = os.clock()
		A.TS._test({
			pierOf = function(k)
				return piers:FindFirstChild("Pier" .. k)
			end,
			now = function()
				return A.T
			end,
			serverNow = function()
				return workspace:GetServerTimeNow()
			end,
			eye = A.eye or Vector3.new(0, 12, 20),
			owner = function(k)
				return A.owner and A.owner[k] or nil
			end,
			popParent = S.Pops,
		})
	end
	local TS = A.TS
	local Config = require(S.Ocean.Config)
	local L = Config.layout
	local function box(k)
		local ox = L.lotOffsets[k]
		local c = L.tank.center + Vector3.new(ox, 0, 0)
		local h = L.tank.size * 0.5
		return c - h, c + h
	end
	local function poke(model, k)
		local lo, hi = box(k)
		local worst = 0
		for _, p in ipairs(model:GetDescendants()) do
			if p:IsA("BasePart") and p.Transparency < 0.98 then
				local cf, s = p.CFrame, p.Size * 0.5
				for _, sx in ipairs({ -1, 1 }) do
					for _, sy in ipairs({ -1, 1 }) do
						for _, sz in ipairs({ -1, 1 }) do
							local w = cf:PointToWorldSpace(Vector3.new(sx * s.X, sy * s.Y, sz * s.Z))
							worst = math.max(worst, lo.X - w.X, w.X - hi.X, lo.Y - w.Y, w.Y - hi.Y, lo.Z - w.Z, w.Z - hi.Z)
						end
					end
				end
			end
		end
		return worst
	end
	A.poke, A.box, A.L = poke, box, L
	function A.run(seconds, onFrame)
		local dt = 1 / 30
		local n = math.floor(seconds / dt + 0.5)
		A.stats = A.stats or {}
		for i = 1, n do
			A.T = A.T + dt
			TS._step(dt)
			TS._stepPops()
			if onFrame then
				onFrame(i)
			end
			if i % 3 == 0 then
				for k = 1, 4 do
					local ls = TS._state.lots[k]
					if ls then
						for slot, rec in pairs(ls.fish) do
							local key = k .. ":" .. slot
							local st = A.stats[key] or { max = 0, n = 0 }
							A.stats[key] = st
							st.name, st.len, st.kind = rec.name, rec.len, rec.kind
							local p = poke(rec.fish, k)
							if p > st.max then
								st.max = p
								st.at = rec.kind .. (rec.arrive and "+arr" or "") .. string.format(" p=(%.1f,%.1f,%.1f)", rec.p.X, rec.p.Y, rec.p.Z)
							end
							st.n += 1
						end
					end
				end
			end
			if i % 20 == 0 then
				task.wait()
			end
		end
	end
	function A.kinds()
		local out = {}
		for k = 1, 4 do
			local ls = TS._state.lots[k]
			local kinds = {}
			if ls then
				for slot, rec in pairs(ls.fish) do
					table.insert(kinds, slot .. "=" .. tostring(rec.kind) .. (rec.curious and "*" or "") .. (rec.featured and "F" or "") .. string.format("(%.1f)", rec.len))
				end
			end
			table.sort(kinds)
			table.insert(out, "lot " .. k .. " " .. table.concat(kinds, " ") .. (ls and ls.weave and (" weave " .. #ls.weave.pts) or "") .. (ls and ls.schools and (" schools " .. #ls.schools) or ""))
		end
		return table.concat(out, "\n")
	end
	function A.report()
		local keys = {}
		for key in pairs(A.stats) do
			table.insert(keys, key)
		end
		table.sort(keys)
		local out, worst = {}, 0
		for _, key in ipairs(keys) do
			local st = A.stats[key]
			worst = math.max(worst, st.max)
			table.insert(out, string.format("%s %s %s len %.1f max %.3f n %d %s", key, st.name, st.kind, st.len, st.max, st.n, st.max > 0 and (st.at or "") or ""))
		end
		return "worst " .. string.format("%.3f", worst) .. "\n" .. table.concat(out, "\n")
	end
	return A
end
