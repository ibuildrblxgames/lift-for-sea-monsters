return function()
	local glassLob = shared.AQ24.glassLob
	local Config = require(game.ServerStorage.Glass23Work.AquaSandbox.Ocean.Config)
	local L = Config.layout
	local obs = {}
	for k = 1, 4 do
		local aq = workspace.Glass23Preview.Ocean.Piers["Pier" .. k].Aquarium
		for _, p in ipairs(aq:GetDescendants()) do
			if p:IsA("BasePart") and p.Transparency < 0.99 and not (p.Name:match("^Water") or p.Name == "Surface" or p.Name:match("^Depth")) then p.CanQuery = true table.insert(obs, p) end
		end
	end
	local op = OverlapParams.new() op.FilterType = Enum.RaycastFilterType.Include op.FilterDescendantsInstances = obs
	local probe = Instance.new("Part") probe.Name = "AquaQA24Probe" probe.Anchored = true probe.CanCollide = false probe.Transparency = 1 probe.Parent = workspace
	local function clamp01(x) return math.clamp(x, 0, 1) end
	local function smooth(t) t = clamp01(t) return t * t * (3 - 2 * t) end
	local function easeOutCubic(t) t = clamp01(t) local u = 1 - t return 1 - u * u * u end
	local function easeOutBack(t) t = clamp01(t) local c1 = 1.70158 local c3 = c1 + 1 local u = t - 1 return 1 + c3 * u * u * u + c1 * u * u end
	local function hit(cf, e)
		probe.Size = Vector3.new(e, e, e) probe.CFrame = cf
		return workspace:GetPartsInPart(probe, op)
	end
	local function hatchOf(k)
		local off = Vector3.new(L.lotOffsets[k], 0, 0)
		return { center = L.hatch.center + off, radius = L.hatch.radius, frontZ = L.hatch.frontZ, clearY = L.hatch.clearY }, off
	end
	local W = 0.25
	local S = {}
	function S.dock(k, from, size, turn, carry, modelScale)
		local hatch, off = hatchOf(k)
		local target = Config.bayCubeCenter(1, size) + off
		target = Vector3.new(target.X, math.max(target.Y, hatch.center.Y + size * 0.5 + 0.5), target.Z)
		local side = (target.X > L.tank.center.X + off.X) and 1 or -1
		target = target + Vector3.new(side * size * 0.55, 0, 0)
		local pull = from + (carry and Vector3.new(0, -0.4, 0) or Vector3.new(0, -0.6, 0.9))
		local span = Vector3.new(target.X - pull.X, 0, target.Z - pull.Z).Magnitude
		local FL = math.clamp(0.55 + span * 0.015, carry and 0.65 or 0.8, 1.7)
		local H = math.clamp(span * 0.225, carry and 2.2 or 5, 16)
		local glassOver, growT0 = nil, 0
		target = Vector3.new(target.X, math.max(target.Y, hatch.center.Y + 1.3 + size * 0.75), target.Z)
		local scale0 = (carry and modelScale) and math.clamp(math.clamp(2.0 + 0.13 * (size - 3), 2.0, 2.9) / size, 0.05, 1) or 1
		local function ease(u) return 1.15 * u + 0.4 * u * u - 0.55 * u * u * u end
		local Hn, over, len, exitEu = glassLob(hatch, L.glass, pull, target, H, function(u) local e = ease(u) return 4 * e * (1 - e) end, ease,
			function(u) return CFrame.Angles(0, turn * 2 * math.pi * smooth(u), 0) * CFrame.Angles(math.sin(math.pi * u) * 0.35, 0, math.sin(2 * math.pi * u) * 0.12) end,
			function() return size end, size * scale0, L.lotOffsets)
		if Hn then H = Hn else
			glassOver = over
			FL = math.clamp(len * 0.03, FL, 2.2)
			if exitEu and exitEu > 0 then local uo = 0 while uo < 1 and ease(uo) < exitEu do uo += 0.01 end growT0 = W + FL * uo end
		end
		local function edgeAt(t) return size * (scale0 + (1 - scale0) * (1 - math.exp(-6 * math.max(0, t - growT0)))) end
		local hits, where = 0, nil
		for i = 1, 160 do
			local u = i / 160
			local eu = ease(u)
			local pos = pull:Lerp(target, eu) + Vector3.new(0, 4 * H * eu * (1 - eu), 0)
			if glassOver then pos = glassOver(u) end
			local cf = CFrame.new(pos) * CFrame.Angles(0, turn * 2 * math.pi * smooth(u), 0) * CFrame.Angles(math.sin(math.pi * u) * 0.35, 0, math.sin(2 * math.pi * u) * 0.12)
			local h = hit(cf, edgeAt(W + u * FL))
			if #h > 0 then hits += 1 if not where then where = string.format("fly u%.2f %s", u, h[1].Name) end end
		end
		for i = 0, 110 do
			local tau = i / 60
			local kk = clamp01(tau / 0.32)
			local y = target.Y + size * 0.22 * easeOutCubic(kk) - 0.6 * math.exp(-8 * tau) * math.sin(17 * tau)
			local roll = side * (1.95 * easeOutBack(kk) + 0.05 * math.sin(tau * 9) * math.exp(-3 * tau))
			local h = hit(CFrame.new(target.X, y, target.Z) * CFrame.Angles(0, 0, roll), edgeAt(W + FL + tau))
			if #h > 0 then hits += 1 if not where then where = string.format("pour tau%.2f %s", tau, h[1].Name) end end
		end
		return hits, where, glassOver and "over" or string.format("H%.1f", H)
	end
	function S.mirror(k, kind, p0)
		local hatch = hatchOf(k)
		local p1 = hatch.center + Vector3.new(0, 1.5, 0)
		local lift = kind == "lift"
		local EDGE = lift and 3.2 or 2.2
		local rot = lift and function(v) return CFrame.Angles(v * 2.2, 0, v * 0.6) end or function(v) return CFrame.Angles(v * 2, 0, 0) end
		local edge = lift and function(v) return EDGE * (1 - 0.55 * smooth((v * 1.5 - 1.2) / 0.3)) end or function(v) return EDGE * (1 - 0.5 * smooth((v * 1.2 - 0.9) / 0.3)) end
		local b, o = glassLob(hatch, L.glass, p0, p1, lift and 14 or 8, function(v) return math.sin(math.pi * v) end, function(v) return v end, rot, edge, nil, L.lotOffsets)
		local hits, where = 0, nil
		for i = 1, 160 do
			local u = i / 160
			local pos = o and o(u) or (p0:Lerp(p1, u) + Vector3.new(0, (b or 0) * math.sin(math.pi * u), 0))
			local h = hit(CFrame.new(pos) * rot(u), edge(u))
			if #h > 0 then hits += 1 if not where then where = string.format("u%.2f %s", u, h[1].Name) end end
		end
		return hits, where, o and "over" or string.format("bump%.1f", b)
	end
	S.L = L
	function S.done() probe:Destroy() end
	return S
end
