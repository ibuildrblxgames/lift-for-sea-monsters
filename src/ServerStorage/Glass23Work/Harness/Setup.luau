-- style: "glass" | "classic"; inWorkspace: build the piers under Workspace.Glass23Preview (spatial checks, shots)
return function(style, tanks, inWorkspace)
	local W = game.ServerStorage.Glass23Work
	local old = W:FindFirstChild("AquaSandbox") if old then old:Destroy() end
	local prev = workspace:FindFirstChild("Glass23Preview") if prev then prev:Destroy() end
	local S = Instance.new("Folder") S.Name = "AquaSandbox"
	local oc = game.ReplicatedStorage.Ocean:Clone() oc.Name = "Ocean"
	oc.Config:Destroy()
	W.Staged.Config:Clone().Parent = oc
	oc:SetAttribute("AquariumStyle", style == "glass" and "glass" or nil)
	oc.Parent = S
	local cl = Instance.new("Folder") cl.Name = "Client" cl.Parent = S
	game.StarterPlayer.StarterPlayerScripts.Ocean.MyLot:Clone().Parent = cl
	for _, n in ipairs({ "TankSwim", "TankLife" }) do W.Staged[n]:Clone().Parent = cl end
	local pb = W.Staged.PierBuilder:Clone() pb.Parent = S
	W.Staged.GlassAquarium:Clone().Parent = pb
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
	local world = Instance.new("Folder") world.Name = inWorkspace and "Glass23Preview" or "World"
	local pops = Instance.new("Folder") pops.Name = "Pops" pops.Parent = S
	S.Parent = W
	world.Parent = inWorkspace and workspace or S
	local PB = require(pb)
	PB.build(world)
	local A = {}
	shared.GL23 = A
	A.S, A.PB, A.world, A.style = S, PB, world, style
	for k = 1, 4 do PB.setOwner(k, 9000 + k, "Tester" .. k) end
	for k, list in pairs(tanks or {}) do
		local h = PB.forLot(k)
		h.setRigTier(3)
		for i, e in ipairs(list) do
			h.setExhibit(i, e[1], { tier = e[2], size = e[3], mutation = e[4], featured = e[5] })
			h.setDisc(i, true)
		end
	end
	task.wait() task.wait()
	local out = {}
	for k = 1, 4 do
		local pier = world.Ocean.Piers["Pier" .. k]
		local ex = pier.Exhibits
		local aq = pier:FindFirstChild("Aquarium")
		local n = 0 for _, d in ipairs(aq:GetDescendants()) do if d:IsA("BasePart") then n += 1 end end
		local np = 0 for _, d in ipairs(pier:GetDescendants()) do if d:IsA("BasePart") and not d:IsDescendantOf(ex) then np += 1 end end
		table.insert(out, string.format("lot %d: style %s, aquarium parts %d, pier parts (no fish) %d, exhibits %d, scale %.3f", k, tostring(aq:GetAttribute("Style") or "classic"), n, np, #ex:GetChildren(), ex:GetAttribute("HabitatScale") or -1))
	end
	return table.concat(out, "\n")
end
