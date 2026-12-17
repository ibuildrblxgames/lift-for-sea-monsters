--!nonstrict
-- World18 check helpers (WORLD job, phase 18). Lives in ServerStorage.World18Staging; everything it
-- builds stays in instances that are never parented to the DataModel's Workspace.
local CollectionService = game:GetService("CollectionService")

local Check = {}

local function r(n, q)
	q = q or 10000
	return math.floor(n * q + 0.5) / q
end
local function v3s(v)
	return r(v.X) .. "," .. r(v.Y) .. "," .. r(v.Z)
end
local function cfs(cf, off)
	local p = cf.Position - off
	local rx, ry, rz = cf:ToOrientation()
	-- (0.00317: design numbers lie on a 0.005 grid; the rounding edge is kept off it)
	return r(p.X + 0.00317, 100) .. "," .. r(p.Y + 0.00317, 100) .. "," .. r(p.Z + 0.00317, 100) .. "/" .. r(rx, 1000) .. "," .. r(ry, 1000) .. "," .. r(rz, 1000)
end
local function col(c)
	return math.floor(c.R * 255 + 0.5) .. "." .. math.floor(c.G * 255 + 0.5) .. "." .. math.floor(c.B * 255 + 0.5)
end

-- options: off (Vector3 subtracted from every world position), ignoreAttr = { name = true },
-- ignoreText = { [instance name of the parent chain marker] } (function(inst) -> bool)
function Check.records(root, opts)
	opts = opts or {}
	local off = opts.off or Vector3.zero
	local ignoreAttr = opts.ignoreAttr or {}
	local skipText = opts.skipText
	local out = {}
	local function path(inst)
		local names = {}
		local node = inst
		while node and node ~= root do
			table.insert(names, 1, node.Name)
			node = node.Parent
		end
		return table.concat(names, ".")
	end
	local list = root:GetDescendants()
	table.insert(list, 1, root)
	for _, d in ipairs(list) do
		local where = d == root and "<root>" or path(d)
		local f = { where, d.ClassName }
		-- a FishFactory creature is posed with a random seed: only that it is there is compared
		local fish = string.match(where, "^Exhibits%.Exhibit%d+%.Fish(.*)$")
		local exhibit = fish == nil and string.match(where, "^Exhibits%.Exhibit%d+$") ~= nil
		if fish ~= nil and fish ~= "" then
			continue
		elseif fish == "" or exhibit then
			local attrs = {}
			for _, name in ipairs({ "SpeciesId", "Tier", "Size", "SizeName", "Mutation" }) do
				attrs[#attrs + 1] = name .. "=" .. tostring(d:GetAttribute(name))
			end
			f[#f + 1] = table.concat(attrs, ";")
			out[#out + 1] = table.concat(f, " ")
			continue
		end
		if d:IsA("BasePart") then
			f[#f + 1] = cfs(d.CFrame, off)
			f[#f + 1] = v3s(d.Size)
			f[#f + 1] = col(d.Color)
			f[#f + 1] = d.Material.Name
			f[#f + 1] = "t" .. r(d.Transparency)
			f[#f + 1] = "r" .. r(d.Reflectance)
			f[#f + 1] = (d.CanCollide and "C" or "c") .. (d.CanQuery and "Q" or "q") .. (d.CanTouch and "T" or "t") .. (d.CastShadow and "S" or "s") .. (d.Anchored and "A" or "a")
			if d:IsA("SpawnLocation") then
				f[#f + 1] = d.Enabled and "spawn-on" or "spawn-off"
			elseif d:IsA("Part") then
				f[#f + 1] = d.Shape.Name
			elseif d:IsA("MeshPart") then
				f[#f + 1] = d.MeshId .. "|" .. d.TextureID
			end
		elseif d:IsA("Model") then
			f[#f + 1] = "pp=" .. (d.PrimaryPart and d.PrimaryPart.Name or "-")
			local ok, pv = pcall(function()
				return d:GetPivot()
			end)
			if ok and #d:GetDescendants() > 0 then
				f[#f + 1] = "pv=" .. cfs(pv, off)
			end
		elseif d:IsA("Attachment") then
			f[#f + 1] = v3s(d.Position)
		elseif d:IsA("TextLabel") then
			if not (skipText and skipText(d)) then
				f[#f + 1] = "text=" .. d.Text
			end
			f[#f + 1] = "tt" .. r(d.TextTransparency)
		elseif d:IsA("ImageLabel") then
			f[#f + 1] = d.Image .. "|it" .. r(d.ImageTransparency) .. "|" .. col(d.ImageColor3)
		elseif d:IsA("Light") then
			f[#f + 1] = (d.Enabled and "on" or "off") .. "|" .. col(d.Color) .. "|" .. r(d.Brightness)
		elseif d:IsA("ParticleEmitter") then
			f[#f + 1] = (d.Enabled and "on" or "off") .. "|" .. r(d.Rate)
		elseif d:IsA("SurfaceGui") or d:IsA("BillboardGui") then
			f[#f + 1] = d.Enabled and "on" or "off"
		elseif d:IsA("Beam") then
			f[#f + 1] = r(d.Width0) .. "|" .. r(d.Width1)
		end
		local attrs = {}
		for name, value in pairs(d:GetAttributes()) do
			if not ignoreAttr[name] then
				local s
				if typeof(value) == "Vector3" then
					s = v3s((name == "Hold") and (value - off) or value)
				elseif type(value) == "number" then
					s = tostring(r(value))
				else
					s = tostring(value)
				end
				attrs[#attrs + 1] = name .. "=" .. s
			end
		end
		table.sort(attrs)
		if #attrs > 0 then
			f[#f + 1] = "{" .. table.concat(attrs, ";") .. "}"
		end
		local tags = CollectionService:GetTags(d)
		if #tags > 0 then
			table.sort(tags)
			f[#f + 1] = "#" .. table.concat(tags, "#")
		end
		out[#out + 1] = table.concat(f, " ")
	end
	return out
end

function Check.hash(records)
	local h = 0
	for _, s in ipairs(records) do
		for i = 1, #s do
			h = (h * 31 + string.byte(s, i)) % 4294967296
		end
		h = (h * 31 + 10) % 4294967296
	end
	return h
end

-- first `limit` differences between two record lists (same order expected)
function Check.diff(a, b, limit)
	limit = limit or 6
	local out = {}
	local n = math.max(#a, #b)
	local count = 0
	for i = 1, n do
		if a[i] ~= b[i] then
			count = count + 1
			if #out < limit then
				out[#out + 1] = "  [" .. i .. "] A: " .. tostring(a[i]):sub(1, 230) .. "\n        B: " .. tostring(b[i]):sub(1, 230)
			end
		end
	end
	return count, table.concat(out, "\n")
end

function Check.counts(root)
	local inst, parts = 0, 0
	for _, d in ipairs(root:GetDescendants()) do
		inst = inst + 1
		if d:IsA("BasePart") then
			parts = parts + 1
		end
	end
	return inst, parts
end

-- instances / parts of each child of `root`, biggest first
function Check.breakdown(root, top)
	local rows = {}
	for _, c in ipairs(root:GetChildren()) do
		local i, p = Check.counts(c)
		if c:IsA("BasePart") then
			p = p + 1
		end
		rows[#rows + 1] = { name = c.Name, inst = i + 1, parts = p }
	end
	table.sort(rows, function(x, y)
		return x.inst > y.inst
	end)
	local out = {}
	for i = 1, math.min(top or 20, #rows) do
		out[#out + 1] = rows[i].name .. "=" .. rows[i].inst .. "/" .. rows[i].parts
	end
	return table.concat(out, " ")
end

-- world axis-aligned box of a part: min, max
function Check.aabb(part)
	local cf, h = part.CFrame, part.Size * 0.5
	local rv, uv, lv = cf.RightVector, cf.UpVector, cf.LookVector
	local e = Vector3.new(
		math.abs(rv.X) * h.X + math.abs(uv.X) * h.Y + math.abs(lv.X) * h.Z,
		math.abs(rv.Y) * h.X + math.abs(uv.Y) * h.Y + math.abs(lv.Y) * h.Z,
		math.abs(rv.Z) * h.X + math.abs(uv.Z) * h.Y + math.abs(lv.Z) * h.Z
	)
	return cf.Position - e, cf.Position + e
end

return Check
