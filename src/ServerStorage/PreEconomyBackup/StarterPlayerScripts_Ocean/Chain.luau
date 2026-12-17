--!nonstrict
-- LIFT THE OCEAN! / Chain (client). A cheap, physics-free chain drawn along a polyline.
--
-- The first stretch of the path (closest to points[1], about 8 studs with the default 14 links)
-- is laid with pooled chunky links that alternate orientation, so the chain reads as solid metal
-- near the bar and the camera. Everything beyond that is covered by one untextured Beam per
-- path segment. The owner recomputes the path every frame.
--
-- API
--   Chain.new(opts) -> chain      opts = { links = 14, color = Color3?, thickness = 0.28?, name = string? }
--   chain:setPath(points)         array of 2..4 world Vector3
--   chain:setSlack(amount)        sag in studs for a relaxed look (0 = taut)
--   chain:setOffset(studs)        (extra) slides the links along the path so the chain can "run"
--   chain:setVisible(bool)
--   chain:destroy()

local Workspace = game:GetService("Workspace")

local Chain = {}
Chain.__index = Chain

local DOWN = Vector3.new(0, -1, 0)
local UP = Vector3.new(0, 1, 0)
local RIGHT = Vector3.new(1, 0, 0)
local BACK = Vector3.new(0, 0, 1)
local ROLL = CFrame.Angles(0, 0, math.pi / 2)
local MAX_POINTS = 4
local DEFAULT_COLOR = Color3.fromRGB(198, 205, 216)

local function localFolder()
	local f = Workspace:FindFirstChild("OceanLocal")
	if not f then
		f = Instance.new("Folder")
		f.Name = "OceanLocal"
		f.Parent = Workspace
	end
	return f
end

local function shade(color, k)
	return Color3.new(math.clamp(color.R * k, 0, 1), math.clamp(color.G * k, 0, 1), math.clamp(color.B * k, 0, 1))
end

local function plainPart(name)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

function Chain.new(opts)
	opts = opts or {}
	local self = setmetatable({}, Chain)

	local thickness = tonumber(opts.thickness) or 0.28
	local count = math.clamp(math.floor(tonumber(opts.links) or 14), 2, 40)
	count = count - (count % 2) -- an even ring keeps the alternating pattern intact while it slides
	local color = opts.color or DEFAULT_COLOR

	self.thickness = thickness
	self.count = count
	self.spacing = thickness * 2.05
	self.color = color
	self.slack = 0
	self.offset = 0
	self.visible = true
	self.destroyed = false
	self.links = {}
	self.linkOn = {}
	self.beams = {}
	self.segA = {}
	self.segD = {}
	self.segLen = {}
	self.segSag = {}
	self.segCount = 0

	local folder = Instance.new("Folder")
	folder.Name = opts.name or "Chain"
	self.folder = folder

	-- One invisible host at the world origin: an attachment's local CFrame is then its world CFrame.
	local host = plainPart("BeamHost")
	host.Transparency = 1
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.CFrame = CFrame.new(0, 0, 0)
	host.Parent = folder
	self.host = host

	local dark = shade(color, 0.8)
	for i = 1, count do
		local link = plainPart("Link")
		link.Material = Enum.Material.Metal
		link.Color = (i % 2 == 0) and color or dark
		link.Size = Vector3.new(thickness * 0.5, thickness * 1.5, self.spacing * 1.3)
		link.Transparency = 1
		link.Parent = folder
		self.links[i] = link
		self.linkOn[i] = false
	end

	for i = 1, MAX_POINTS - 1 do
		local a0 = Instance.new("Attachment")
		a0.Name = "A" .. i
		a0.Parent = host
		local a1 = Instance.new("Attachment")
		a1.Name = "B" .. i
		a1.Parent = host
		local beam = Instance.new("Beam")
		beam.Name = "Run" .. i
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Width0 = thickness * 0.8
		beam.Width1 = thickness * 0.8
		beam.Color = ColorSequence.new(shade(color, 0.9))
		beam.Transparency = NumberSequence.new(0)
		beam.FaceCamera = true
		beam.Segments = 1
		beam.CurveSize0 = 0
		beam.CurveSize1 = 0
		beam.LightEmission = 0
		beam.LightInfluence = 1
		beam.Enabled = false
		beam.Parent = host
		self.beams[i] = { beam = beam, a0 = a0, a1 = a1, on = false, curve = 0 }
	end

	folder.Parent = localFolder()
	return self
end

-- position + tangent at distance d (studs) from points[1]
local function pointAt(self, d)
	local n = self.segCount
	local seg = 1
	local start = 0
	while seg < n and d > start + self.segLen[seg] do
		start = start + self.segLen[seg]
		seg = seg + 1
	end
	local u = math.clamp((d - start) / self.segLen[seg], 0, 1)
	local sag = self.segSag[seg]
	local dvec = self.segD[seg]
	local pos = self.segA[seg] + dvec * u
	if sag > 0 then
		pos = pos + DOWN * (sag * 4 * u * (1 - u))
		return pos, dvec + DOWN * (sag * 4 * (1 - 2 * u))
	end
	return pos, dvec
end

local function showLink(self, i, on)
	if self.linkOn[i] ~= on then
		self.linkOn[i] = on
		self.links[i].Transparency = on and 0 or 1
	end
end

local function hideAll(self)
	for i = 1, self.count do
		showLink(self, i, false)
	end
	for _, rec in ipairs(self.beams) do
		if rec.on then
			rec.on = false
			rec.beam.Enabled = false
		end
	end
end

function Chain:setPath(points)
	if self.destroyed or type(points) ~= "table" then
		return
	end
	local n = math.min(#points, MAX_POINTS)
	if n < 2 then
		return
	end

	local segA, segD, segLen, segSag = self.segA, self.segD, self.segLen, self.segSag
	local segs = 0
	local total = 0
	for i = 1, n - 1 do
		local a = points[i]
		local d = points[i + 1] - a
		local len = d.Magnitude
		if len > 0.001 then
			segs = segs + 1
			segA[segs] = a
			segD[segs] = d
			segLen[segs] = len
			segSag[segs] = self.slack * math.min(1, len / 6)
			total = total + len
		end
	end
	self.segCount = segs
	if segs == 0 or not self.visible then
		hideAll(self)
		return
	end

	-- pooled links on the first stretch
	local spacing = self.spacing
	local ring = self.count * spacing
	local run = math.min(total, ring)
	local phase = self.offset % ring
	for i = 1, self.count do
		local d = ((i - 1) * spacing + phase) % ring + spacing * 0.5
		if d <= run then
			local pos, tangent = pointAt(self, d)
			local dir = tangent.Unit
			local upRef = (math.abs(dir.Y) > 0.9) and RIGHT or UP
			local cf = CFrame.lookAt(pos, pos + dir, upRef)
			if i % 2 == 0 then
				cf = cf * ROLL
			end
			self.links[i].CFrame = cf
			showLink(self, i, true)
		else
			showLink(self, i, false)
		end
	end

	-- beams cover whatever the links do not reach
	local beamStart = math.max(0, run - spacing * 0.5)
	local start = 0
	for k = 1, MAX_POINTS - 1 do
		local rec = self.beams[k]
		local on = false
		if k <= segs then
			local len = segLen[k]
			local finish = start + len
			if finish > run + 0.01 then
				local u0 = 0
				if beamStart > start then
					u0 = math.clamp((beamStart - start) / len, 0, 1)
				end
				if u0 < 0.999 then
					local sag = segSag[k]
					local a = segA[k] + segD[k] * u0
					if sag > 0 then
						a = a + DOWN * (sag * 4 * u0 * (1 - u0))
					end
					local b = segA[k] + segD[k]
					-- attachment X axis points down: CurveSize then bends the beam into the same sag
					rec.a0.CFrame = CFrame.fromMatrix(a, DOWN, RIGHT, BACK)
					rec.a1.CFrame = CFrame.fromMatrix(b, DOWN, RIGHT, BACK)
					local curve = sag * (1 - u0) * (1 - u0) * 4 / 3
					if math.abs(curve - rec.curve) > 0.002 then
						rec.curve = curve
						rec.beam.CurveSize0 = curve
						rec.beam.CurveSize1 = -curve
						rec.beam.Segments = (curve > 0.01) and 8 or 1
					end
					on = true
				end
			end
			start = finish
		end
		if rec.on ~= on then
			rec.on = on
			rec.beam.Enabled = on
		end
	end
end

function Chain:setSlack(amount)
	self.slack = math.max(0, tonumber(amount) or 0)
end

function Chain:setOffset(studs)
	self.offset = tonumber(studs) or 0
end

function Chain:setVisible(visible)
	visible = visible and true or false
	if self.visible == visible then
		return
	end
	self.visible = visible
	if not visible and not self.destroyed then
		hideAll(self)
	end
end

function Chain:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	if self.folder then
		self.folder:Destroy()
	end
end

return Chain
