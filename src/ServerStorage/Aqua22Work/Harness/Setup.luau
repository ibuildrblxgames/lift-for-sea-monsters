return function(tanks)
	local W = game.ServerStorage.Aqua22Work
	local old = W:FindFirstChild("AquaSandbox")
	if old then
		old:Destroy()
	end
	local S = Instance.new("Folder")
	S.Name = "AquaSandbox"
	local oc = game.ReplicatedStorage.Ocean:Clone()
	oc.Name = "Ocean"
	oc.Parent = S
	local cl = Instance.new("Folder")
	cl.Name = "Client"
	cl.Parent = S
	game.StarterPlayer.StarterPlayerScripts.Ocean.MyLot:Clone().Parent = cl
	for _, n in ipairs({ "TankSwim", "TankLife", "TankPanel" }) do
		W.Staged[n]:Clone().Parent = cl
	end
	W.Staged.PierBuilder:Clone().Parent = S
	local REP = 'script:FindFirstAncestor("AquaSandbox").Ocean'
	for _, m in ipairs(S:GetDescendants()) do
		if m:IsA("ModuleScript") then
			local s = m.Source
			s = string.gsub(s, 'game:GetService%("ReplicatedStorage"%):WaitForChild%("Ocean"%)', REP)
			s = string.gsub(s, 'ReplicatedStorage:WaitForChild%("Ocean"%)', REP)
			s = string.gsub(s, 'RS:FindFirstChild%("Ocean"%)', REP)
			m.Source = s
		end
	end
	local world = Instance.new("Folder")
	world.Name = "World"
	world.Parent = S
	local pop = Instance.new("Folder")
	pop.Name = "Pops"
	pop.Parent = S
	S.Parent = W
	local PB = require(S.PierBuilder)
	PB.build(world)
	local A = {}
	shared.AQ22 = A
	A.S, A.PB, A.world = S, PB, world
	for k = 1, 4 do
		PB.setOwner(k, 9000 + k, "Tester" .. k)
	end
	for k, list in pairs(tanks) do
		local h = PB.forLot(k)
		h.setRigTier(3) -- a whole-lot redraw (no arrival)
		for i, e in ipairs(list) do
			h.setExhibit(i, e[1], { tier = e[2], size = e[3], mutation = e[4], featured = e[5] })
			h.setDisc(i, true)
		end
	end
	task.wait()
	task.wait()
	local out = {}
	for k = 1, 4 do
		local ex = world.Ocean.Piers["Pier" .. k].Exhibits
		local arr, feat = 0, 0
		for _, e in ipairs(ex:GetChildren()) do
			if e:GetAttribute("Arrival") then
				arr += 1
			end
			if e:GetAttribute("Featured") then
				feat += 1
			end
		end
		table.insert(out, string.format("lot %d: %d exhibits, scale %.3f, floorHits %s, arrivals %d, featured %d", k, #ex:GetChildren(), ex:GetAttribute("HabitatScale") or -1, tostring(ex:GetAttribute("FloorHits")), arr, feat))
	end
	return table.concat(out, "\n")
end
