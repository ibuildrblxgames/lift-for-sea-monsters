--!nonstrict
-- LIFT THE OCEAN! / SpeciesView (client), phase 20 CONTENT job.
-- The client's ONE reader of "which species does a biome hold right now" (6, or 9 with the expansion
-- switch on) and the display data of the 36 expansion species, kept out of HUD (HUD is near Roblox's
-- 200,000-character script limit). Every list comes from the data the server sends / shares:
--   switch    : snapshot.expansion = { enabled = true, perBiome = 9 } (present only while on); before the
--               first snapshot: Config.expansionEnabled() (the shared reader of the switch)
--   the six  : Config.creatures[zoneId] (unchanged); the three: Config.expansionCreatures[zoneId], else
--               Catalog.expansion rows of that zone
--   rows     : Catalog.expansion (the 36, roster order), Catalog.expansionById / Catalog.find
-- Switch OFF: every list here is exactly today's six; the 36 appear only for a player who owns one.
--
-- API
--   SV.enabled(snap)            -> bool   SV.perBiome(snap) -> 6 | 9
--   SV.pool(zoneId, snap)       -> { rec x 6 | 9 } (a new table; records are shared, read-only)
--   SV.names(zoneId, snap)      -> { name x 6 | 9 }
--   SV.rows()                   -> the 36 Catalog.expansion rows ({} before the server installs them)
--   SV.isNew(id)                -> true for an expansion catalog id
--   SV.owned(id, snap)          -> the player has caught / holds one (log, tank slots, pending catch)
--   SV.show(rec, snap)          -> an Index tile is shown: an old species always; a new one when the
--                                  switch is on or the player owns one
--   SV.order(rec, i)            -> Index LayoutOrder: the 72 keep their order, each biome's three follow its six
--   SV.indexList(list)          -> list (the 72) followed by the 36 rows
--   SV.portrait(label, id)      -> for an expansion id without a picture: a static ViewportFrame of the
--                                  model inside the ImageLabel (mirrors its colour / transparency); returns
--                                  true when one is shown. Any other id: removes it, returns false.
--   SV.portraitKey(label, key)  -> the same for an AssetIds key "creature/<id>"
-- (phase 28) Beyond Cosmic: the 90 species of stages 13..22 (catalog ids 109..198) are NOT behind the
-- switch: always in their biome's pool (nine each), always shown in the Index, ordered after the 108.
--   SV.frontierRows()           -> Catalog.frontier rows; before the server installs them, rows made from
--                                  the OceanAssets.Creatures templates (attribute Baked)
--   SV.isFrontier(id)           -> true for a Beyond Cosmic catalog or kit id
--   SV.isNew(id) is also true for them (no uploaded picture: the 3D portrait is used)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SV = {}

local cache = {}
local function shared(name)
	local v = cache[name]
	if v ~= nil then
		return v or nil
	end
	local out = false
	pcall(function()
		local ocean = ReplicatedStorage:FindFirstChild("Ocean")
		local m = ocean and ocean:FindFirstChild(name)
		if m and m:IsA("ModuleScript") then
			local r = require(m)
			if type(r) == "table" then
				out = r
			end
		end
	end)
	if out then
		cache[name] = out
	end
	return out or nil
end

function SV.enabled(snap)
	if type(snap) == "table" then
		local e = snap.expansion
		return type(e) == "table" and e.enabled == true
	end
	local Config = shared("Config")
	if Config and type(Config.expansionEnabled) == "function" then
		local ok, on = pcall(Config.expansionEnabled)
		return ok and on == true
	end
	return false
end

function SV.perBiome(snap)
	if not SV.enabled(snap) then
		return 6
	end
	local e = type(snap) == "table" and snap.expansion or nil
	local n = type(e) == "table" and tonumber(e.perBiome) or nil
	return (n and n >= 6) and math.floor(n) or 9
end

function SV.rows()
	local Catalog = shared("Catalog")
	local rows = Catalog and Catalog.expansion
	return type(rows) == "table" and rows or {}
end
-- (phase 28) the 90 Beyond Cosmic rows (Catalog.frontier), else rows read from the templates
local frontierFallback = nil
function SV.frontierRows()
	local Catalog = shared("Catalog")
	local rows = Catalog and Catalog.frontier
	if type(rows) == "table" and #rows > 0 then
		return rows
	end
	if frontierFallback == nil then
		local list = {}
		pcall(function()
			local assets = ReplicatedStorage:FindFirstChild("OceanAssets")
			local folder = assets and assets:FindFirstChild("Creatures")
			for _, m in ipairs(folder and folder:GetChildren() or {}) do
				if m:IsA("Model") and m:GetAttribute("Baked") == true then
					local n = tonumber(string.match(m.Name, "^(%d+)"))
					list[#list + 1] = {
						id = m.Name, number = n, name = m:GetAttribute("DisplayName") or m.Name, kitId = m:GetAttribute("KitId"),
						zone = m:GetAttribute("Zone"), stage = m:GetAttribute("Stage"), naturalSpan = m:GetAttribute("NaturalSpan"),
						model = m.Name, frontier = true,
					}
				end
			end
		end)
		table.sort(list, function(a, b)
			return (a.number or 0) < (b.number or 0)
		end)
		if #list == 0 then
			return list -- (not cached: the templates may still be streaming in)
		end
		frontierFallback = list
	end
	return frontierFallback
end

local frontierIds = nil
function SV.isFrontier(id)
	if type(id) ~= "string" then
		return false
	end
	if string.sub(id, 1, 5) == "exp2_" then
		return true
	end
	id = SV.catalogId(id)
	if frontierIds == nil or next(frontierIds) == nil then
		frontierIds = {}
		for _, r in ipairs(SV.frontierRows()) do
			if type(r) == "table" and r.id then
				frontierIds[r.id] = true
			end
		end
	end
	return frontierIds[id] == true
end

-- a kit id ("exp1_bubblebun") -> its catalog id ("73-Bubblebun"); a catalog id is returned as it is
function SV.catalogId(id)
	if type(id) ~= "string" then
		return id
	end
	local Cash = shared("Cash")
	local map = Cash and Cash.catalogId
	local c = type(map) == "table" and map[id] or nil
	return type(c) == "string" and c or id
end

local newIds = nil
function SV.isNew(id)
	if type(id) ~= "string" then
		return false
	end
	id = SV.catalogId(id)
	if SV.isFrontier(id) then
		return true -- (phase 28) a Beyond Cosmic species: no uploaded picture either
	end
	if newIds == nil or next(newIds) == nil then
		newIds = {}
		for _, r in ipairs(SV.rows()) do
			if type(r) == "table" and r.id then
				newIds[r.id] = true
			end
		end
	end
	if newIds[id] then
		return true
	end
	local Cash = shared("Cash")
	if Cash and type(Cash.isExpansion) == "function" then
		local ok, yes = pcall(Cash.isExpansion, id)
		return ok and yes == true
	end
	return false
end

-- the three new records of a zone (Config first, Catalog rows otherwise)
local function extras(zoneId)
	local Config = shared("Config")
	local list = Config and type(Config.expansionCreatures) == "table" and Config.expansionCreatures[zoneId]
	if type(list) == "table" and #list > 0 then
		return list
	end
	list = {}
	for _, r in ipairs(SV.rows()) do
		if type(r) == "table" and r.zone == zoneId then
			list[#list + 1] = r
		end
	end
	return list
end

function SV.pool(zoneId, snap)
	local Config = shared("Config")
	local out = {}
	local six = Config and type(Config.creatures) == "table" and Config.creatures[zoneId]
	if type(six) == "table" and #six > 0 then
		for i, r in ipairs(six) do
			out[i] = r
		end
	else
		local Catalog = shared("Catalog")
		for _, r in ipairs(Catalog and Catalog.creatures or {}) do
			if type(r) == "table" and r.zone == zoneId then
				out[#out + 1] = r
			end
		end
	end
	if SV.enabled(snap) then
		for _, r in ipairs(extras(zoneId)) do
			out[#out + 1] = r
		end
	end
	-- (phase 28) a Beyond Cosmic biome's nine (always; the first twelve biomes have none), unless
	-- Config.creatures[zoneId] already listed them (SERVER-BC puts the nine there too)
	local have = {}
	for _, r in ipairs(out) do
		if type(r) == "table" and r.id ~= nil then
			have[r.id] = true
		end
	end
	for _, r in ipairs(SV.frontierRows()) do
		if type(r) == "table" and r.zone == zoneId and not have[r.id] then
			out[#out + 1] = r
		end
	end
	return out
end

function SV.names(zoneId, snap)
	local names = {}
	for i, r in ipairs(SV.pool(zoneId, snap)) do
		names[i] = tostring(r.name)
	end
	return names
end

function SV.owned(id, snap)
	if type(snap) ~= "table" or id == nil then
		return false
	end
	local log = snap.log
	if type(log) == "table" and (tonumber(log[id]) or 0) > 0 then
		return true
	end
	if type(snap.slots) == "table" then
		for _, s in pairs(snap.slots) do
			if type(s) == "table" and s.speciesId == id then
				return true
			end
		end
	end
	local p = snap.pending
	return type(p) == "table" and p.speciesId == id
end

function SV.show(rec, snap)
	if type(rec) ~= "table" then
		return false
	end
	if rec.frontier == true or SV.isFrontier(rec.id) then
		return true -- (phase 28) Beyond Cosmic is not optional content
	end
	if not (rec.expansion == true or SV.isNew(rec.id)) then
		return true
	end
	return SV.enabled(snap) or SV.owned(rec.id, snap)
end

-- 1..72 keep 1..72 (relative order unchanged); a biome's three follow its six
function SV.order(rec, i)
	local n = type(rec) == "table" and tonumber(rec.number) or nil
	if n and n > 108 then
		-- (phase 28) 109..198: stage 13..22, nine each, in roster order
		return (math.floor((n - 109) / 9) + 13) * 1000 + ((n - 109) % 9) * 100 + 1
	end
	if n and n > 72 then
		local stage = math.floor((n - 73) / 3) + 1
		return stage * 1000 + 600 + ((n - 73) % 3) + 1
	end
	n = n or i
	local stage = math.floor((n - 1) / 6) + 1
	return stage * 1000 + ((n - 1) % 6) * 100 + 1
end

function SV.indexList(list)
	local out = table.clone(list or {})
	for _, r in ipairs(SV.rows()) do
		out[#out + 1] = r
	end
	for _, r in ipairs(SV.frontierRows()) do -- (phase 28) + the 90
		out[#out + 1] = r
	end
	return out
end

----------------------------------------------------------------------------------------
-- portraits of the expansion models (no uploaded picture exists for the 36)
----------------------------------------------------------------------------------------
local function template(id)
	local assets = ReplicatedStorage:FindFirstChild("OceanAssets")
	local folder = assets and assets:FindFirstChild("Creatures")
	local m = folder and folder:FindFirstChild(id)
	if m and m:IsA("Model") and m:GetAttribute("Family") ~= nil then
		return m
	end
	return nil
end

local mirrored = setmetatable({}, { __mode = "k" })

local function sync(label, vf)
	vf.ImageColor3 = label.ImageColor3
	vf.ImageTransparency = label.ImageTransparency
	vf.Visible = label.ImageTransparency < 1
end

local function build(label, id, src)
	local vf = Instance.new("ViewportFrame")
	vf.Name = "Portrait3D"
	vf.BackgroundTransparency = 1
	vf.BorderSizePixel = 0
	vf.Size = UDim2.fromScale(1, 1)
	vf.ZIndex = label.ZIndex
	vf.Ambient = Color3.fromRGB(170, 176, 196)
	vf.LightColor = Color3.fromRGB(255, 250, 240)
	vf.LightDirection = Vector3.new(-0.35, -1, -0.5)
	vf:SetAttribute("For", id)
	local m = src:Clone()
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		elseif d:IsA("LuaSourceContainer") or d:IsA("Light") or d:IsA("ParticleEmitter") or d:IsA("Sound") or d:IsA("Beam") or d:IsA("Trail") then
			d:Destroy()
		end
	end
	m:PivotTo(CFrame.identity)
	local box, size = m:GetBoundingBox()
	local center = box.Position
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	-- three-quarter profile, nose (-Z) to the left of the picture
	local dir = Vector3.new(-1, 0.32, -0.5).Unit
	local radius = math.max(size.Magnitude * 0.5, 0.1)
	local dist = radius / math.sin(math.rad(cam.FieldOfView * 0.5)) * 0.92
	cam.CFrame = CFrame.lookAt(center + dir * dist, center)
	cam.Parent = vf
	vf.CurrentCamera = cam
	m.Parent = vf
	sync(label, vf)
	vf.Parent = label
	if not mirrored[label] then
		mirrored[label] = true
		local function again()
			local v = label:FindFirstChild("Portrait3D")
			if v then
				sync(label, v)
			end
		end
		label:GetPropertyChangedSignal("ImageColor3"):Connect(again)
		label:GetPropertyChangedSignal("ImageTransparency"):Connect(again)
	end
	return vf
end

function SV.portrait(label, id)
	if typeof(label) ~= "Instance" or not label:IsA("ImageLabel") then
		return false
	end
	local vf = label:FindFirstChild("Portrait3D")
	id = SV.catalogId(id)
	local empty = label.Image == "" or not string.find(label.Image, "%d")
	local src = (empty and type(id) == "string") and template(id) or nil
	if not src then
		if vf then
			vf:Destroy()
		end
		return false
	end
	if vf and vf:GetAttribute("For") == id then
		sync(label, vf)
		return true
	end
	if vf then
		vf:Destroy()
	end
	local ok = pcall(build, label, id, src)
	return ok
end

function SV.portraitKey(label, key)
	local id = type(key) == "string" and string.match(key, "^creature/([^|]+)$") or nil
	return SV.portrait(label, id)
end

return SV
