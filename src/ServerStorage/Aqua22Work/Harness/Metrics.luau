return function(seconds)
	local A = shared.AQ22
	local TS = A.TS
	local L = A.L
	local M, school = {}, {}
	local function view(k) return Vector3.new(L.lotOffsets[k], L.deckTopY, L.tank.center.Z) end
	A.run(seconds, function(i)
		for k = 1, 4 do
			local ls = TS._state.lots[k]
			if ls then
				for slot, rec in pairs(ls.fish) do
					local key = k .. ":" .. slot
					local m = M[key] or { lo = rec.p, hi = rec.p, d = 0, g = 0, n = 0, err = 0, name = rec.name, path = 0, last = rec.p, k = k }
					M[key] = m
					m.kind, m.featured = rec.kind, rec.featured
					m.lo = m.lo:Min(rec.p) m.hi = m.hi:Max(rec.p)
					local d = (rec.p - view(k)).Magnitude
					m.d += d m.g += d - rec.reachY m.n += 1
					m.path += (rec.p - m.last).Magnitude m.last = rec.p
					m.err = math.max(m.err, (rec.fish.PrimaryPart.Position - rec.p).Magnitude)
				end
				for si, s in ipairs(ls.schools or {}) do
					local c = Vector3.zero
					for _, r in ipairs(s.members) do c += r.p end
					c /= #s.members
					local far = 0
					for _, r in ipairs(s.members) do far = math.max(far, (r.p - c).Magnitude) end
					local key = k .. ":" .. si
					school[key] = school[key] or { max = 0, sum = 0, n = 0, size = #s.members, spacing = s.spacing }
					local q = school[key]
					q.max = math.max(q.max, far) q.sum += far q.n += 1
				end
			end
		end
	end)
	local keys = {} for k in pairs(M) do table.insert(keys, k) end table.sort(keys)
	local out = {}
	local best = {}
	for _, key in ipairs(keys) do local m = M[key]
		local d, g = m.d / m.n, m.g / m.n
		table.insert(out, string.format("%s %-20s %-8s%s range x %.1f y %.1f z %.1f  view %.1f gap %.1f  speed %.2f  rootErr %.2f", key, m.name, m.kind, m.featured and "F" or " ", m.hi.X - m.lo.X, m.hi.Y - m.lo.Y, m.hi.Z - m.lo.Z, d, g, m.path / seconds, m.err))
		local b = best[m.k] or { d = math.huge, g = math.huge }
		best[m.k] = b
		if m.featured then b.fd, b.fg = d, g else b.d = math.min(b.d, d) b.g = math.min(b.g, g) end
	end
	for k, b in pairs(best) do if b.fd then table.insert(out, string.format("lot %d featured view %.2f (others best %.2f)  gap %.2f (others best %.2f)  %s", k, b.fd, b.d, b.fg, b.g, (b.fd < b.d and b.fg < b.g) and "CLOSEST" or "NOT closest")) end end
	for key, q in pairs(school) do table.insert(out, string.format("school %s size %d spacing %.2f maxToCentroid %.2f mean %.2f", key, q.size, q.spacing, q.max, q.sum / q.n)) end
	return table.concat(out, "\n")
end
