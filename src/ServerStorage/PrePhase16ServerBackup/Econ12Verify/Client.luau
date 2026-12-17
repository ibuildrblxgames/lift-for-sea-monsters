--!nonstrict
-- Econ12Verify.Client: the client fingerprints (length and hash h = (h * 31 + byte) % 2^32 over
-- .Source) of the LIVE client scripts against work/verify12/client_hashes.txt (embedded in XMore),
-- every script under StarterPlayer that is not in that file, and the builders / protected shared
-- modules against ServerStorage.PreEconomyBackup. Read-only.
return function(ctx)
	local T, M = ctx.T, ctx.M

	local function hash(source)
		local h = 0
		for i = 1, #source do
			h = (h * 31 + string.byte(source, i)) % 4294967296
			if i % 200000 == 0 then
				task.wait()
			end
		end
		return h
	end
	local function resolve(root, path)
		local at = root
		for _, part in ipairs(string.split(path, ".")) do
			at = at and at:FindFirstChild(part)
		end
		return at
	end

	T.case("C1 client fingerprints: every script of client_hashes.txt has its length and hash in the LIVE place; no other script under StarterPlayer", function()
		local starter = game:GetService("StarterPlayer")
		local scripts = starter:FindFirstChild("StarterPlayerScripts")
		local listed = {}
		for _, row in ipairs(M.clientStarter) do
			local inst = scripts and resolve(scripts, row[1])
			if T.ok(inst ~= nil and inst:IsA("LuaSourceContainer"), "StarterPlayer.StarterPlayerScripts." .. row[1] .. " exists") then
				listed[inst] = true
				local source = inst.Source
				T.ok(#source == row[2] and hash(source) == row[3], "StarterPlayerScripts." .. row[1] .. " is unchanged", "length " .. #source .. " hash " .. hash(source) .. " (file: " .. row[2] .. ":" .. row[3] .. ")")
			end
			task.wait()
		end
		local replicated = game:GetService("ReplicatedStorage")
		for _, row in ipairs(M.clientReplicated) do
			local inst = replicated:FindFirstChild(row[1])
			if T.ok(inst ~= nil and inst:IsA("LuaSourceContainer"), "ReplicatedStorage." .. row[1] .. " exists") then
				local source = inst.Source
				T.ok(#source == row[2] and hash(source) == row[3], "ReplicatedStorage." .. row[1] .. " is unchanged", "length " .. #source .. " hash " .. hash(source) .. " (file: " .. row[2] .. ":" .. row[3] .. ")")
			end
			task.wait()
		end
		local extra = {}
		for _, inst in ipairs(starter:GetDescendants()) do
			if inst:IsA("LuaSourceContainer") and not listed[inst] then
				table.insert(extra, inst:GetFullName() .. " (" .. #inst.Source .. ")")
			end
		end
		T.ok(#extra == 0, "no script under StarterPlayer that is not in client_hashes.txt", table.concat(extra, ", "))
	end)

	T.case("C2 protected scripts against PreEconomyBackup: client folder copies, OceanDive, BaitCage, PierBuilder, HubBuilder; Workspace and StarterGui stay empty", function()
		local backup = ctx.backup
		if not T.ok(backup ~= nil, "PreEconomyBackup exists") then
			return
		end
		local pairsToCheck = {}
		local function add(live, saved, label)
			table.insert(pairsToCheck, { live, saved, label })
		end
		local scripts = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
		local savedOcean = backup:FindFirstChild("StarterPlayerScripts_Ocean")
		if savedOcean and scripts and scripts:FindFirstChild("Ocean") then
			for _, child in ipairs(savedOcean:GetChildren()) do
				add(scripts.Ocean:FindFirstChild(child.Name), child, "StarterPlayerScripts.Ocean." .. child.Name)
			end
		end
		add(scripts and scripts:FindFirstChild("OceanGymUI"), backup:FindFirstChild("StarterPlayerScripts_OceanGymUI"), "StarterPlayerScripts.OceanGymUI")
		local replicated = game:GetService("ReplicatedStorage")
		add(replicated:FindFirstChild("OceanDive"), backup:FindFirstChild("ReplicatedStorage_OceanDive"), "ReplicatedStorage.OceanDive")
		add(replicated:FindFirstChild("BaitCage"), backup:FindFirstChild("ReplicatedStorage_BaitCage"), "ReplicatedStorage.BaitCage")
		local liveServer = game:GetService("ServerScriptService"):FindFirstChild("Ocean")
		local savedServer = backup:FindFirstChild("ServerScriptService_Ocean")
		for _, name in ipairs({ "PierBuilder", "HubBuilder", "Bootstrap" }) do
			add(liveServer and liveServer:FindFirstChild(name), savedServer and savedServer:FindFirstChild(name), "ServerScriptService.Ocean." .. name)
		end
		local liveShared = replicated:FindFirstChild("Ocean")
		local savedShared = backup:FindFirstChild("ReplicatedStorage_Ocean")
		for _, name in ipairs({ "CubeFactory", "FishFactory", "AssetIds", "Catalog" }) do
			add(liveShared and liveShared:FindFirstChild(name), savedShared and savedShared:FindFirstChild(name), "ReplicatedStorage.Ocean." .. name)
		end
		for _, row in ipairs(pairsToCheck) do
			local live, saved, label = row[1], row[2], row[3]
			if T.ok(live ~= nil and saved ~= nil, label .. ": both copies exist") then
				T.ok(live.Source == saved.Source, label .. " equals its PreEconomyBackup copy", "live " .. #live.Source .. " chars, backup " .. #saved.Source .. " chars")
			end
			task.wait()
		end
		local stray = {}
		for _, child in ipairs(workspace:GetChildren()) do
			if not child:IsA("Terrain") and not child:IsA("Camera") then
				table.insert(stray, child.Name)
			end
		end
		T.ok(#stray == 0, "the Edit Workspace holds only Terrain and Camera", table.concat(stray, ", "))
		T.eq(#game:GetService("StarterGui"):GetChildren(), 0, "StarterGui is empty")
	end)
end
