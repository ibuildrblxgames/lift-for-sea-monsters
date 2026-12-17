--!nonstrict
-- World18 test rig (WORLD job, phase 18): fresh, detached copies of the builders that require a
-- CLONE of ReplicatedStorage.Ocean and build into folders that are never parented to Workspace.
local Rig = {}

local FAKE = 'local ReplicatedStorage = { WaitForChild = function(_, n) return script.Parent.Parent.RS:FindFirstChild(n) or game:GetService("ReplicatedStorage"):WaitForChild(n) end, FindFirstChild = function(_, n) return script.Parent.Parent.RS:FindFirstChild(n) or game:GetService("ReplicatedStorage"):FindFirstChild(n) end }'

local function sub(src, old, new, want)
	local i, n = 1, 0
	local out = {}
	while true do
		local a, b = string.find(src, old, i, true)
		if not a then
			break
		end
		out[#out + 1] = string.sub(src, i, a - 1)
		out[#out + 1] = new
		i = b + 1
		n = n + 1
	end
	out[#out + 1] = string.sub(src, i)
	assert(n == want, "Rig: expected " .. want .. " of [" .. old .. "], found " .. n)
	return table.concat(out)
end

-- opts.pier / opts.hub: ModuleScripts to copy (sources). opts.old = true: the pre-phase-18 PierBuilder
-- (it gets two more substitutions so that it builds into, and finds its pier in, the holder).
function Rig.world(opts)
	local tmp = Instance.new("Folder")
	tmp.Name = "World18Tmp"
	local rs = Instance.new("Folder")
	rs.Name = "RS"
	rs.Parent = tmp
	game:GetService("ReplicatedStorage").Ocean:Clone().Parent = rs
	local sso = Instance.new("Folder")
	sso.Name = "Ocean"
	sso.Parent = tmp
	local holder = Instance.new("Folder")
	holder.Name = "Holder"
	local w = { tmp = tmp, rs = rs, holder = holder }
	if opts.pier then
		local m = Instance.new("ModuleScript")
		m.Name = "PierBuilder"
		local src = sub(opts.pier.Source, 'local ReplicatedStorage = game:GetService("ReplicatedStorage")', FAKE, 1)
		if opts.old then
			src = sub(src, "ocean.Parent = workspace", "ocean.Parent = PierBuilder.__parent or workspace", 1)
			src = sub(src, 'local ocean = workspace:FindFirstChild("Ocean")\n\tlocal piers = ocean and ocean:FindFirstChild("Piers")', 'local ocean = (PierBuilder.__parent or workspace):FindFirstChild("Ocean")\n\tlocal piers = ocean and ocean:FindFirstChild("Piers")', 1)
		end
		m.Source = src
		m.Parent = sso
		w.Pier = require(m)
		if opts.old then
			w.Pier.__parent = holder
		end
	end
	if opts.hub then
		local m = Instance.new("ModuleScript")
		m.Name = "HubBuilder"
		local src = sub(opts.hub.Source, 'local ReplicatedStorage = game:GetService("ReplicatedStorage")', FAKE, 1)
		src = sub(src, "\nreturn HubBuilder", "\nHubBuilder.__sections = SECTIONS\nHubBuilder.__order = ORDER\nreturn HubBuilder", 1)
		m.Source = src
		m.Parent = sso
		w.Hub = require(m)
	end
	w.Lots = require(rs.Ocean.Lots)
	w.Config = require(rs.Ocean.Config)
	return w
end

-- every section of a rig HubBuilder, built into a detached folder "Hub" (no terrain, no lighting)
function Rig.hub(w)
	local hub = Instance.new("Folder")
	hub.Name = "Hub"
	for _, name in ipairs(w.Hub.__order) do
		local ok, result = pcall(w.Hub.__sections[name])
		if not ok then
			error("section " .. name .. ": " .. tostring(result))
		end
		if typeof(result) == "Instance" then
			result.Name = name
			result.Parent = hub
		end
		task.wait()
	end
	hub.Parent = w.holder
	return hub
end

function Rig.done(w)
	w.holder:Destroy()
	w.tmp:Destroy()
end

return Rig
