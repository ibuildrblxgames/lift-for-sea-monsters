--!nonstrict
-- LIFT THE OCEAN! / CubeFactory (shared). The cube of ocean: ONE translucent aqua volume, a lighter
-- rippled top highlight and eight short broken edge accents. No glass walls, no nested shells.
--
-- API (see CONTRACT.md section 3)
--   CubeFactory.build(size) -> Model      unparented, PrimaryPart "Water", attribute "Size"
--   CubeFactory.place(model, cf, scale?)  centre of the cube at cf (CFrame or Vector3).
--                                         scale (optional, beyond the contract): number or Vector3
--                                         squash/stretch in the cube's own axes; omit for rest size.
--   CubeFactory.setAlpha(model, alpha)    0 = invisible .. 1 = fully formed
--   CubeFactory.ripple(model, t)          cheap per-frame wobble of the top highlight + ripple strips
--
-- Children: "Water" (the volume), "TopHighlight" (thin slab on top), three "Ripple" strips riding on
-- the highlight, eight parts all named "Edge" (neon accents at some corners).
-- Every part stores "BaseT" (base transparency), "RestPos" (offset from the cube centre) and
-- "BaseSize" in attributes, so setAlpha / place / ripple also work on a replicated cube whose
-- Lua-side records were never built on this machine (the record cache is rebuilt lazily).

local CubeFactory = {}

local V3 = Vector3.new
local CF = CFrame.new
local sin = math.sin
local cos = math.cos

local WATER_COLOR = Color3.fromRGB(64, 196, 226)
local TOP_COLOR = Color3.fromRGB(198, 247, 255)
local RIPPLE_COLOR = Color3.fromRGB(255, 255, 255)
local EDGE_COLOR = Color3.fromRGB(222, 252, 255)

local WATER_T = 0.55
local TOP_T = 0.45
local RIPPLE_T = 0.35
local EDGE_T = 0.05

-- { corner sign x, y, z, axis the bar runs along (1 = X, 2 = Y, 3 = Z) }
-- eight short bars spread over the twelve edges so the frame reads as broken glints, not a cage
local EDGES = {
	{ -1, 1, -1, 1 },
	{ -1, 1, -1, 2 },
	{ 1, 1, -1, 3 },
	{ 1, 1, 1, 1 },
	{ 1, -1, -1, 2 },
	{ -1, -1, -1, 3 },
	{ -1, 1, 1, 2 },
	{ 1, -1, 1, 1 },
}

local function make(model, name, size, offset, color, transparency, material)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = CF(offset)
	p.Color = color
	p.Material = material
	p.Transparency = transparency
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:SetAttribute("BaseT", transparency)
	p:SetAttribute("RestPos", offset)
	p:SetAttribute("BaseSize", size)
	p.Parent = model
	return p
end

function CubeFactory.build(size)
	local s = tonumber(size) or 3
	if s <= 0 then
		s = 3
	end
	local h = s * 0.5

	local model = Instance.new("Model")
	model.Name = "Cube"

	local water = make(model, "Water", V3(s, s, s), V3(0, 0, 0), WATER_COLOR, WATER_T, Enum.Material.SmoothPlastic)
	model.PrimaryPart = water

	-- thin lighter slab floating just above the top face
	make(model, "TopHighlight", V3(s * 0.94, 0.05, s * 0.94), V3(0, h + 0.045, 0), TOP_COLOR, TOP_T, Enum.Material.SmoothPlastic)

	-- three bright ripple strips that slide about on the highlight
	local rippleX = { 0.08, -0.1, 0.06 }
	local rippleZ = { -0.28, 0.02, 0.3 }
	for i = 1, 3 do
		local strip = make(
			model,
			"Ripple",
			V3(s * 0.34, 0.03, s * 0.06),
			V3(rippleX[i] * s, h + 0.09, rippleZ[i] * s),
			RIPPLE_COLOR,
			RIPPLE_T,
			Enum.Material.SmoothPlastic
		)
		strip:SetAttribute("Index", i)
	end

	-- broken edge accents
	local thick = math.max(0.07, s * 0.028)
	local len = s * 0.3
	for i = 1, #EDGES do
		local e = EDGES[i]
		local x, y, z = e[1] * h, e[2] * h, e[3] * h
		local barSize
		if e[4] == 1 then
			x = x - e[1] * len * 0.5
			barSize = V3(len, thick, thick)
		elseif e[4] == 2 then
			y = y - e[2] * len * 0.5
			barSize = V3(thick, len, thick)
		else
			z = z - e[3] * len * 0.5
			barSize = V3(thick, thick, len)
		end
		make(model, "Edge", barSize, V3(x, y, z), EDGE_COLOR, EDGE_T, Enum.Material.Neon)
	end

	local count = 0
	for _, p in ipairs(model:GetChildren()) do
		if p:IsA("BasePart") then
			count = count + 1
		end
	end
	model:SetAttribute("Size", s)
	model:SetAttribute("PartCount", count)
	return model
end

----------------------------------------------------------------------------------------
-- record cache (weak keys; rebuilt lazily from attributes for replicated cubes)
----------------------------------------------------------------------------------------
local cache = setmetatable({}, { __mode = "k" })

local function register(model)
	local water = model:FindFirstChild("Water")
	if not water or not water:IsA("BasePart") then
		return nil
	end
	local waterCF = water.CFrame
	local recs = {}
	local ripples = {}
	local top = nil
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			local off = p:GetAttribute("RestPos")
			if typeof(off) ~= "Vector3" then
				off = waterCF:PointToObjectSpace(p.Position)
			end
			local size = p:GetAttribute("BaseSize")
			if typeof(size) ~= "Vector3" then
				size = p.Size
			end
			local baseT = p:GetAttribute("BaseT")
			if type(baseT) ~= "number" then
				baseT = p.Transparency
				p:SetAttribute("BaseT", baseT)
			end
			local rec = {
				part = p,
				off = off,
				offCF = CF(off),
				size = size,
				baseT = baseT,
				isWater = p == water,
				index = 0,
			}
			recs[#recs + 1] = rec
			if p.Name == "TopHighlight" then
				top = rec
			elseif p.Name == "Ripple" then
				local index = p:GetAttribute("Index")
				if type(index) ~= "number" then
					index = #ripples + 1
				end
				rec.index = index
				ripples[#ripples + 1] = rec
			end
		end
	end
	local size = model:GetAttribute("Size")
	if type(size) ~= "number" then
		size = water.Size.X
	end
	local expected = model:GetAttribute("PartCount")
	if type(expected) ~= "number" then
		expected = 0
	end
	return {
		water = water,
		recs = recs,
		ripples = ripples,
		top = top,
		size = size,
		expected = expected,
		complete = false,
		tries = 0,
		sx = 1,
		sy = 1,
		sz = 1,
		alpha = nil,
	}
end

local function getData(model)
	if typeof(model) ~= "Instance" then
		return nil
	end
	local data = cache[model]
	if data and data.complete then
		return data
	end
	local fresh = register(model)
	if not fresh then
		return data
	end
	local tries = 1
	if data then
		tries = data.tries + 1
		fresh.sx, fresh.sy, fresh.sz = data.sx, data.sy, data.sz
	end
	fresh.tries = tries
	if #fresh.recs >= fresh.expected or tries > 240 then
		fresh.complete = true
	end
	cache[model] = fresh
	return fresh
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function CubeFactory.place(model, cf, scale)
	local data = getData(model)
	if not data then
		return
	end
	if typeof(cf) == "Vector3" then
		cf = CF(cf)
	end
	if typeof(cf) ~= "CFrame" then
		return
	end
	local sx, sy, sz = 1, 1, 1
	if type(scale) == "number" then
		sx, sy, sz = scale, scale, scale
	elseif typeof(scale) == "Vector3" then
		sx, sy, sz = scale.X, scale.Y, scale.Z
	end
	local scaled = sx ~= 1 or sy ~= 1 or sz ~= 1
	local resized = sx ~= data.sx or sy ~= data.sy or sz ~= data.sz
	data.sx, data.sy, data.sz = sx, sy, sz

	local recs = data.recs
	for i = 1, #recs do
		local rec = recs[i]
		local part = rec.part
		if rec.isWater then
			part.CFrame = cf
		elseif scaled then
			local o = rec.off
			part.CFrame = cf * CF(o.X * sx, o.Y * sy, o.Z * sz)
		else
			part.CFrame = cf * rec.offCF
		end
		if resized then
			local b = rec.size
			part.Size = V3(b.X * sx, b.Y * sy, b.Z * sz)
		end
	end
end

function CubeFactory.setAlpha(model, alpha)
	local data = getData(model)
	if not data then
		return
	end
	alpha = math.clamp(tonumber(alpha) or 0, 0, 1)
	if data.complete and data.alpha == alpha then
		return
	end
	data.alpha = alpha
	local recs = data.recs
	for i = 1, #recs do
		local rec = recs[i]
		rec.part.Transparency = math.clamp(1 - (1 - rec.baseT) * alpha, 0, 1)
	end
end

function CubeFactory.ripple(model, t)
	local data = getData(model)
	if not data then
		return
	end
	t = t or 0
	local cf = data.water.CFrame
	local s = data.size
	local sx, sy, sz = data.sx, data.sy, data.sz

	local top = data.top
	if top then
		local o = top.off
		top.part.CFrame = cf
			* CF(o.X * sx, o.Y * sy + sin(t * 2.3) * 0.003 * s, o.Z * sz)
			* CFrame.Angles(sin(t * 1.7) * 0.007, 0, cos(t * 1.3) * 0.007)
	end

	local ripples = data.ripples
	for i = 1, #ripples do
		local rec = ripples[i]
		local o = rec.off
		local k = rec.index
		rec.part.CFrame = cf
			* CF(
				(o.X + sin(t * 0.9 + k * 2.1) * 0.1 * s) * sx,
				o.Y * sy + sin(t * 2.3 + k) * 0.004 * s,
				(o.Z + sin(t * 0.6 + k * 1.3) * 0.03 * s) * sz
			)
	end
end

return CubeFactory
