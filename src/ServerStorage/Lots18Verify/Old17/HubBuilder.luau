--!nonstrict
-- LIFT THE OCEAN! / HubBuilder (server). Everything around the players' lots:
-- the Terrain ocean (waves, bottomless deep water, island beaches and islets), Lighting and post effects, the shared
-- island plaza with its launch strip, the three stand-in neighbour lots, plaza dressing, beach,
-- far scenery islands, boats, buoys and gulls. Lot 1 itself belongs to PierBuilder.
-- Every neighbour plot has lot 1's glass floor over lot 1's under-floor aquarium: the Lots section
-- asks the sibling module PierBuilder (buildPlotShell) for it. Nothing here runs per frame.
--
-- API
--   HubBuilder.build(opts?)      idempotent. Destroys Workspace.Hub and clears the terrain it filled.
--                                opts.only = { "Plaza", "Lots", ... } rebuilds just those sections
--                                (section names below, plus "Lighting" and "Terrain").
--   HubBuilder.groundHeight(x, z) -> terrain surface height used for the island / sea floor
--
-- Layout (Revision A): one plaza island, ground top Y = 0.45, lot slabs top Y = 0.5. Seaward edge is
-- the straight line Z = -15 (the launch strip, Z -15..-1). Outward to open water is -Z.
-- Ambience tags (read by the client Ambience module), all set with SetAttribute:
--   Ambient = "bob"   Model/Part   BobAmp, BobSpeed, BobTilt, Phase
--   Ambient = "flag"  BasePart     Hinge (Vector3, local), FlagAxis (Vector3, local), Amp, Speed, Phase
--   Ambient = "sway"  Model        Pivot (Vector3, world), Amp, Speed, Phase
--   Ambient = "gull"  Model        Center (Vector3), Radius, Speed, Phase   (parts Body, WingL, WingR)
--   Ambient = "fish"  Model        Home (Vector3), Roam (Vector3), Speed, Phase  (FishFactory model)
--   Ambient = "wheel" Model        Pivot (Vector3), Axis (Vector3), Rate; children Rotor (Model), Cars (Folder of Models)
--   Ambient = "lamp"  BasePart     with a PointLight child named "Glow"
--   Ambient = "foam"  BasePart     Phase, Slide (Vector3, local; white strip / ring at the waterline that pulses)
-- Workspace.Hub itself carries WaterY (number), PlazaMin / PlazaMax (Vector3) so the client knows
-- where the open water is (it rolls its own wave crests and whitecaps there, under
-- Workspace.OceanLocal), plus SeaHalf (number) and Isles ("x,z,r;...": land to keep them off).
-- Sections (children of Workspace.Hub): Sea, Plaza, Lots, Dressing, Beach, Seabed, Scenery, Life.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))

local L = Config.layout

local HubBuilder = {}

local PI = math.pi
local V3 = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local rgb = Color3.fromRGB
local MAT = Enum.Material

local AXIS_Y = ANG(0, 0, PI / 2) -- cylinder standing upright
local AXIS_Z = ANG(0, PI / 2, 0) -- cylinder lying along Z

----------------------------------------------------------------------------------------
-- layout numbers (Config.layout when it carries Revision A, otherwise the contract's numbers)
----------------------------------------------------------------------------------------
local revA = type(L.launchPad) == "table" and type(L.plot) == "table"
local LOT_OFFSETS = (revA and L.lotOffsets) or { 0, 44, -44, 88 }
local PAD_C = (revA and L.launchPad.center) or V3(0, 0, -8)
local PAD_S = (revA and L.launchPad.size) or V3(36, 1, 14)
local PLOT_C = (revA and L.plot.center) or V3(0, 0, 30)
local PLOT_S = (revA and L.plot.size) or V3(34, 1, 32)
local BAR_C = (revA and L.pullup.barCenter) or V3(-11, 7.704, 10) -- phase 14: in front of the plot
local BAR_LEN = (L.pullup and L.pullup.barLength) or 6.9
local SHOP_P = (revA and L.shop.pos) or V3(12.5, 0.5, 10.2) -- phase 14: in front of the plot
local SPAWN = (revA and L.spawn) or V3(0, 3, 9)

local WATER_Y = L.waterY or -1.5
local TOP = L.deckTopY or 0.5 -- lot slabs
local GROUND = TOP - 0.05 -- plaza ground, just under the lot slabs
local BASE_Y = -12 -- bottom of the island's sea wall

local STRIP_Z0 = PAD_C.Z - PAD_S.Z * 0.5 -- -15, the seaward edge
local STRIP_Z1 = PAD_C.Z + PAD_S.Z * 0.5 -- -1
local PLOT_Z0 = PLOT_C.Z - PLOT_S.Z * 0.5 -- 14 (gate side)
local PLOT_Z1 = PLOT_C.Z + PLOT_S.Z * 0.5 -- 46
local PLOT_HX = PLOT_S.X * 0.5 -- 17
local PAD_HX = PAD_S.X * 0.5 -- 18

-- plaza rectangle
local PX0, PX1 = -100, 128
local PZ0, PZ1 = STRIP_Z0, 72
local JETTY_Z = 58
-- launch strip band: the same 6 x 7 coral checker PierBuilder paints on lot 1's pad, continued in
-- whole tiles outward from the pad edges
local TILE = 6
local SX0, SX1 = -PAD_HX - 9 * TILE, PAD_HX + 16 * TILE -- -72 .. 114

local HOLE_PAD1 = { x0 = -PAD_HX, x1 = PAD_HX, z0 = STRIP_Z0, z1 = STRIP_Z1 }
local HOLE_PLOT1 = { x0 = -PLOT_HX, x1 = PLOT_HX, z0 = PLOT_Z0, z1 = PLOT_Z1 }

-- terrain / sea. The sea reads as bottomless: inside +-DEEP_HALF the water column runs down to
-- ABYSS_Y over a dark floor, there is no shelf and no sea bed dressing, and only a narrow turquoise
-- shoal hugs each beach before the sand dives into the dark. Flat "far sea" slabs carry the water on
-- beyond the terrain so the horizon has no edge.
local SEA_HALF = 1200 -- terrain water reaches +-SEA_HALF
local SEA_TILE = 600
local DEEP_HALF = 600 -- the deep column (must be a multiple of SEA_TILE)
local RING_DEPTH = 20 -- water depth outside the deep column (only ever seen at a grazing angle)
local ABYSS_Y = -57.5 -- top of the dark floor (nothing of the hub goes below Y = -60)
local FLOOR_Y = ABYSS_Y - 4 -- "no ground here": the height field never writes this low
local FAR_HALF = SEA_HALF + 2048 -- outer edge of the far-sea skirt
local CLEAR_Y0, CLEAR_Y1 = -64, 16 -- height range of the dry core under the plaza
local FIELD_Y0, FIELD_Y1 = -60, 12
local SHOAL_Y = -4.5 -- the turquoise shallows at the foot of a beach
local BEACH_Y = -0.3
local DARK_Y = -24 -- slopes below this are dark basalt instead of sand
local PIT_Y = -16 -- every plot footprint is a clear pit from here up to its floor slab (under-floor aquariums)
local ISLE_NOISE = 0.1
local ISLE_SHOAL = 9 -- width of the shoal ring round an islet
local ISLE_DROP = 10 -- run of the drop-off beyond the shoal: near vertical, a long slope shows through the water as a pale skirt
-- sandy islets (terrain) that ring the scene. They stay outside the launch cone (X -60..150 ahead of
-- the strip). `grass` = height of a turf hump in the middle. Order matters: Life uses [1] and [2].
local ISLES = {
	{ name = "Lighthouse", x = -170, z = -270, r = 40, top = 2.2, grass = 1.8 },
	{ name = "Hut", x = 236, z = -250, r = 40, top = 2.0, grass = 2.6, reach = 74 }, -- reach: its jetty
	{ name = "Picnic", x = -244, z = -58, r = 27, top = 1.4 },
	{ name = "Hammock", x = 304, z = -66, r = 30, top = 1.6, grass = 2.0 },
	{ name = "SandbarL", x = -196, z = 124, r = 22, top = 1.0 },
	{ name = "SandbarR", x = 254, z = 128, r = 26, top = 1.2 },
}
-- the look of the water, in one place (applied by the Terrain step)
local WATER = {
	color = rgb(10, 134, 138),
	transparency = 0.72,
	reflectance = 0.32,
	waveSize = 0.55,
	waveSpeed = 11,
}

----------------------------------------------------------------------------------------
-- palette
----------------------------------------------------------------------------------------
local PLAZA = rgb(214, 186, 140)
local PLAZA_LINE = rgb(188, 158, 114)
local KERB = rgb(206, 184, 146)
local WALL = rgb(190, 172, 146)
local WALL_DARK = rgb(140, 124, 106)
local STRIP_A = rgb(240, 108, 112)
local STRIP_B = rgb(246, 188, 170)
local CREAM = rgb(252, 244, 224)
local WHITE = rgb(250, 250, 250)
local WOOD = rgb(206, 154, 100)
local WOOD_LIGHT = rgb(226, 180, 124)
local WOOD_DARK = rgb(128, 86, 54)
local TRUNK = rgb(166, 120, 78)
local TRUNK_B = rgb(148, 104, 66)
local NAVY = rgb(24, 42, 96)
local NAVY_DARK = rgb(16, 28, 66)
local ORANGE = rgb(255, 122, 26)
local TEAL = rgb(34, 196, 186)
local PINK = rgb(255, 104, 160)
local YELLOW = rgb(255, 206, 64)
local LIME = rgb(140, 214, 80)
local PURPLE = rgb(150, 104, 232)
local RED = rgb(232, 72, 64)
local SKY = rgb(92, 190, 255)
local STEEL = rgb(200, 206, 216)
local STEEL_DARK = rgb(92, 100, 118)
local BRASS = rgb(212, 168, 74)
local GOLD = rgb(255, 204, 72)
local LEAF = rgb(64, 182, 92)
local LEAF_DARK = rgb(40, 146, 80)
local ROCK = rgb(146, 152, 164)
local ROCK_DARK = rgb(108, 114, 130)
local ROCK_WARM = rgb(170, 158, 148)
local HILL = rgb(98, 190, 104)
local HILL_B = rgb(72, 168, 110)
local SAND = rgb(238, 218, 170)
local SAND_WET = rgb(226, 204, 158)
local AQUA = rgb(96, 214, 236)
local GLOW = rgb(255, 232, 170)
local ABYSS = rgb(8, 34, 78) -- what the water fades to: the far floor (unlit neon, so it never shows a highlight) and the deep slopes
local FAR_SEA = rgb(20, 138, 142) -- the flat sea beyond the terrain water
local ROOT = rgb(46, 70, 98) -- the island's rock root under the sea wall
local TURF = rgb(104, 196, 96)
local CLIFF = rgb(170, 142, 112)
local STRAW = rgb(232, 196, 112)
local STRAW_B = rgb(206, 166, 90)
local DRIFT = rgb(218, 206, 186)
local BUNTING = { STRIP_A, YELLOW, TEAL, WHITE, ORANGE, PINK }

----------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------
local function lerp(a, b, t)
	return a + (b - a) * t
end

local function smooth(a, b, x)
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- cf may be a CFrame or a Vector3. solid = true makes the part collidable; everything else is decor.
local function mk(parent, name, shape, size, cf, color, material, solid)
	local p
	if shape == "Wedge" then
		p = Instance.new("WedgePart")
	else
		p = Instance.new("Part")
		if shape == "Ball" then
			p.Shape = Enum.PartType.Ball
		elseif shape == "Cylinder" then
			p.Shape = Enum.PartType.Cylinder
		end
	end
	if typeof(cf) == "Vector3" then
		cf = CF(cf)
	end
	local isSolid = solid == true
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or MAT.SmoothPlastic
	p.Anchored = true
	p.CanCollide = isSolid
	p.CanQuery = isSolid
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function block(parent, name, size, cf, color, material, solid)
	return mk(parent, name, "Block", size, cf, color, material, solid)
end

local function wedge(parent, name, size, cf, color, material, solid)
	return mk(parent, name, "Wedge", size, cf, color, material, solid)
end

local function ball(parent, name, dia, pos, color, material)
	return mk(parent, name, "Ball", V3(dia, dia, dia), pos, color, material)
end

-- upright cylinder: pos is its centre
local function cylY(parent, name, dia, height, pos, color, material, solid)
	return mk(parent, name, "Cylinder", V3(height, dia, dia), CF(pos) * AXIS_Y, color, material, solid)
end

local function cylX(parent, name, dia, len, pos, color, material)
	return mk(parent, name, "Cylinder", V3(len, dia, dia), CF(pos), color, material)
end

local function cylZ(parent, name, dia, len, pos, color, material)
	return mk(parent, name, "Cylinder", V3(len, dia, dia), CF(pos) * AXIS_Z, color, material)
end

-- a CFrame at the midpoint of a..b looking toward b (safe when a..b is vertical)
local function aimCF(a, b)
	local mid = (a + b) * 0.5
	local dir = b - a
	if dir.Magnitude < 1e-4 then
		return CF(mid)
	end
	if math.abs(dir.Unit.Y) > 0.999 then
		return CFrame.lookAt(mid, b, V3(1, 0, 0))
	end
	return CFrame.lookAt(mid, b)
end

-- thin cylinder from a to b (ropes, poles, chains)
local function segment(parent, name, a, b, thick, color, material)
	local p = mk(parent, name, "Cylinder", V3((b - a).Magnitude, thick, thick), aimCF(a, b) * AXIS_Z, color, material)
	p.CastShadow = false
	return p
end

-- flat board from a to b: `width` across, `thick` up
local function board(parent, name, a, b, width, thick, color, material, solid)
	return block(parent, name, V3(width, thick, (b - a).Magnitude), aimCF(a, b), color, material, solid)
end

local function newModel(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function newFolder(parent, name)
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function noShadow(p)
	p.CastShadow = false
	return p
end

local function textFace(part, face, text, color, strokeColor)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Gui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.35
	gui.Parent = part
	local l = Instance.new("TextLabel")
	l.Name = "Text"
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.Position = UDim2.fromScale(0.04, 0.08)
	l.Size = UDim2.fromScale(0.92, 0.84)
	l.Font = Enum.Font.FredokaOne
	l.Text = text
	l.TextColor3 = color
	l.TextScaled = true
	l.Parent = gui
	if strokeColor then
		local stroke = Instance.new("UIStroke")
		stroke.Color = strokeColor
		stroke.Thickness = 3
		stroke.Parent = l
	end
	return l
end

local function glow(part, color, brightness, range)
	local light = Instance.new("PointLight")
	light.Name = "Glow"
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Shadows = false
	light.Parent = part
	return light
end

-- subtract an axis-aligned hole from a list of rectangles { x0, x1, z0, z1 }
local function subtract(rects, hole)
	local out = {}
	for _, r in ipairs(rects) do
		if hole.x1 <= r.x0 or hole.x0 >= r.x1 or hole.z1 <= r.z0 or hole.z0 >= r.z1 then
			out[#out + 1] = r
		else
			if hole.x0 > r.x0 then
				out[#out + 1] = { x0 = r.x0, x1 = hole.x0, z0 = r.z0, z1 = r.z1 }
			end
			if hole.x1 < r.x1 then
				out[#out + 1] = { x0 = hole.x1, x1 = r.x1, z0 = r.z0, z1 = r.z1 }
			end
			local mx0, mx1 = math.max(r.x0, hole.x0), math.min(r.x1, hole.x1)
			if hole.z0 > r.z0 then
				out[#out + 1] = { x0 = mx0, x1 = mx1, z0 = r.z0, z1 = hole.z0 }
			end
			if hole.z1 < r.z1 then
				out[#out + 1] = { x0 = mx0, x1 = mx1, z0 = hole.z1, z1 = r.z1 }
			end
		end
	end
	return out
end

local function rectPart(parent, name, r, y0, y1, color, material, solid)
	return block(parent, name, V3(r.x1 - r.x0, y1 - y0, r.z1 - r.z0), CF((r.x0 + r.x1) * 0.5, (y0 + y1) * 0.5, (r.z0 + r.z1) * 0.5), color, material, solid)
end

-- every lot-owned slab (lot 1's two and the neighbours' plots): floor decoration stays out of them
local function lotHoles()
	local holes = { HOLE_PAD1 }
	for _, off in ipairs(LOT_OFFSETS) do
		holes[#holes + 1] = { x0 = off - PLOT_HX, x1 = off + PLOT_HX, z0 = PLOT_Z0, z1 = PLOT_Z1 }
	end
	return holes
end

----------------------------------------------------------------------------------------
-- island / sea floor height field
----------------------------------------------------------------------------------------
-- distance outside the plaza rectangle (0 inside)
local function plazaDistance(x, z)
	local dx = math.max(PX0 - x, x - PX1, 0)
	local dz = math.max(PZ0 - z, z - PZ1, 0)
	return math.sqrt(dx * dx + dz * dz)
end

-- surface height of one islet at (x, z) and whether it is turf there; nil when out of its reach
local function isleHeight(isle, x, z)
	local dx, dz = x - isle.x, z - isle.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d > isle.r * (1 + ISLE_NOISE) + ISLE_SHOAL + ISLE_DROP then
		return nil
	end
	local r = isle.r * (1 + ISLE_NOISE * math.noise(x / 34, z / 34, 7.3))
	if d <= r * 0.55 then
		local h = isle.top + 0.7 * math.noise(x / 14, z / 14, 2.1) * (1 - smooth(r * 0.35, r * 0.55, d))
		if isle.grass then
			local k = 1 - smooth(r * 0.08, r * 0.5, d)
			return h + isle.grass * k, k > 0.25
		end
		return h, false
	elseif d <= r then
		return lerp(isle.top, WATER_Y - 0.6, smooth(r * 0.55, r, d)), false
	elseif d <= r + ISLE_SHOAL then
		return lerp(WATER_Y - 0.6, SHOAL_Y, smooth(r, r + ISLE_SHOAL, d)), false
	end
	return lerp(SHOAL_Y, FLOOR_Y, smooth(r + ISLE_SHOAL, r + ISLE_SHOAL + ISLE_DROP, d)), false
end

-- the plaza island's own skirt. The front (seaward) side has no beach and no shelf: the sea wall
-- drops straight into deep water. Beaches wrap the left, right and back sides, taper out toward the
-- front corners, and fall away into the dark a few strides past the shoal.
local function plazaHeight(x, z)
	local d = plazaDistance(x, z)
	local beachiness = smooth(STRIP_Z0 + 2, STRIP_Z0 + 27, z)
	if beachiness <= 0 then
		return FLOOR_Y
	end
	local width = (30 + 12 * math.noise(x / 60, z / 60, 1.7) + 12 * smooth(60, 90, z)) * beachiness
	local top = lerp(FLOOR_Y, BEACH_Y, smooth(0, 0.25, beachiness))
	local shore = math.min(top, WATER_Y - 0.6)
	local shoal = math.min(shore, SHOAL_Y)
	-- run lengths: shore -> shoal, shoal flat, shoal -> the deep
	local r1 = lerp(3, 9, beachiness)
	local r2 = r1 + lerp(0, 3, beachiness)
	local r3 = r2 + lerp(6, 10, beachiness) -- steep: a long underwater slope reads as a visible sea bed
	local h
	if d <= width * 0.5 then
		h = top
		-- soft dunes on the dry sand, away from the plaza edge
		local mask = smooth(3, 9, d) * (1 - smooth(width * 0.3, width * 0.5, d))
		if x < PX0 then
			mask = mask * smooth(4, 11, math.abs(z - JETTY_Z)) -- keep the jetty's run flat
		end
		h = h + mask * math.max(0, math.noise(x / 17, z / 17, 4.4) + 0.15) * 2.6
	elseif d <= width then
		h = lerp(top, shore, smooth(width * 0.5, width, d))
	else
		local e = d - width
		if e <= r1 then
			h = lerp(shore, shoal, smooth(0, r1, e))
		elseif e <= r2 then
			h = shoal
		elseif e <= r3 then
			h = lerp(shoal, FLOOR_Y, smooth(r2, r3, e))
		else
			h = FLOOR_Y
		end
		if h > -20 then
			h = h + 0.3 * math.noise(x / 13, z / 13, 9.1)
		end
	end
	return h
end

-- terrain surface height (FLOOR_Y = open deep water) and whether the top is turf
local function surface(x, z)
	local h = plazaHeight(x, z)
	local turf = false
	for _, isle in ipairs(ISLES) do
		local ih, it = isleHeight(isle, x, z)
		if ih and ih > h then
			h, turf = ih, it
		end
	end
	return h, turf
end

local function groundHeight(x, z)
	local h = surface(x, z)
	return h
end
HubBuilder.groundHeight = groundHeight

----------------------------------------------------------------------------------------
-- terrain: deep water column, sandy beaches and islets as small height fields, a dry island core
----------------------------------------------------------------------------------------
-- true when the place holds voxels already: a rebuild, or terrain that was saved with the place
local function terrainDirty()
	local ok, cells = pcall(function()
		return workspace.Terrain:CountCells()
	end)
	return (not ok) or cells > 0
end

local function clearTerrain()
	-- the normal server start: nothing to wipe, no pause
	if not terrainDirty() then
		return
	end
	-- HubBuilder owns every voxel in the place, so Clear() is right (and far cheaper than filling
	-- Air). The pause matters: writing the new sea straight after the wipe leaves stale patches of
	-- the previous terrain on screen (holes in the water showing the abyss slab). Measured in
	-- Studio: three frames are not enough, the holes stay; after two seconds and more the sea
	-- comes back whole. HubBuilder.build writes the terrain last in this case.
	workspace.Terrain:Clear()
	task.wait(2)
end

-- the boxes that hold any ground at all (plaza beach + one per islet), snapped to the voxel grid
local function fieldBoxes()
	local boxes = { { x0 = PX0 - 112, x1 = PX1 + 112, z0 = PZ0 - 8, z1 = PZ1 + 128 } }
	for _, isle in ipairs(ISLES) do
		local m = isle.r * (1 + ISLE_NOISE) + ISLE_SHOAL + ISLE_DROP + 4
		boxes[#boxes + 1] = { x0 = isle.x - m, x1 = isle.x + m, z0 = isle.z - m, z1 = isle.z + m }
	end
	for _, b in ipairs(boxes) do
		b.x0 = math.floor(b.x0 / 4) * 4
		b.z0 = math.floor(b.z0 / 4) * 4
		b.x1 = math.ceil(b.x1 / 4) * 4
		b.z1 = math.ceil(b.z1 / 4) * 4
	end
	return boxes
end

-- write one box of the height field: sand (turf on the islet humps), dark basalt on the deep slopes
local function writeField(terrain, box)
	local RES = 4
	local region = Region3.new(V3(box.x0, FIELD_Y0, box.z0), V3(box.x1, FIELD_Y1, box.z1))
	local mats, occs = terrain:ReadVoxels(region, RES)
	local size = mats.Size
	for ix = 1, size.X do
		local wx = box.x0 + (ix - 0.5) * RES
		local mx, ox = mats[ix], occs[ix]
		for iz = 1, size.Z do
			local wz = box.z0 + (iz - 0.5) * RES
			local h, turf = surface(wx, wz)
			-- measured: the smooth-terrain surface sits half a voxel above bottom + occupancy * RES
			h = h - RES * 0.5
			if h > FIELD_Y0 then
				for iy = 1, size.Y do
					local y0 = FIELD_Y0 + (iy - 1) * RES
					local occ = (h - y0) / RES
					if occ <= 0.03 then
						break
					end
					local mat = MAT.Sand
					if y0 + RES <= DARK_Y then
						mat = MAT.Basalt
					elseif turf and occ < 1.75 then
						mat = MAT.Grass
					end
					mx[iy][iz] = mat
					ox[iy][iz] = math.min(occ, 1)
				end
			end
		end
	end
	terrain:WriteVoxels(region, RES, mats, occs)
end

local function buildTerrain()
	local terrain = workspace.Terrain

	-- the water's look (see WATER at the top). Measured in Studio: sunlit water renders brighter than
	-- WaterColor, and with nothing pale underneath the colour seen is WaterColor plus the sky.
	terrain.WaterColor = WATER.color
	terrain.WaterTransparency = WATER.transparency
	terrain.WaterWaveSize = WATER.waveSize
	terrain.WaterWaveSpeed = WATER.waveSpeed
	terrain.WaterReflectance = WATER.reflectance
	pcall(function()
		terrain:SetMaterialColor(MAT.Sand, SAND)
		terrain:SetMaterialColor(MAT.Grass, TURF)
		terrain:SetMaterialColor(MAT.Basalt, ABYSS)
	end)

	clearTerrain()

	-- the sea: surface exactly at WATER_Y; a deep column in the middle, a thinner sheet far out
	for ix = 0, 3 do
		for iz = 0, 3 do
			local cx = -SEA_HALF + SEA_TILE * (ix + 0.5)
			local cz = -SEA_HALF + SEA_TILE * (iz + 0.5)
			local deep = math.abs(cx) < DEEP_HALF and math.abs(cz) < DEEP_HALF
			local bottom = deep and ABYSS_Y or (WATER_Y - RING_DEPTH)
			terrain:FillBlock(CF(cx, (WATER_Y + bottom) * 0.5, cz), V3(SEA_TILE, WATER_Y - bottom, SEA_TILE), MAT.Water)
		end
		task.wait()
	end

	-- ground: only where there is any (seven small boxes)
	for _, box in ipairs(fieldBoxes()) do
		writeField(terrain, box)
		task.wait()
	end

	-- the island's core stays dry: no water and no sand under the plaza, so the plot pits are clear
	local dx0, dx1 = PX0 + 4, PX1 - 4
	local dz0, dz1 = PZ0 + 3, PZ1 - 4
	terrain:FillBlock(CF((dx0 + dx1) * 0.5, (CLEAR_Y0 + CLEAR_Y1) * 0.5, (dz0 + dz1) * 0.5), V3(dx1 - dx0, CLEAR_Y1 - CLEAR_Y0, dz1 - dz0), MAT.Air)
end

----------------------------------------------------------------------------------------
-- lighting: bright warm late morning that flatters the water
----------------------------------------------------------------------------------------
local function ensure(parent, className, name)
	local inst = parent:FindFirstChild(name)
	if inst and not inst:IsA(className) then
		inst = nil
	end
	if not inst then
		inst = Instance.new(className)
		inst.Name = name
		inst.Parent = parent
	end
	return inst
end

local function setupLighting()
	Lighting.ClockTime = 9.7
	Lighting.GeographicLatitude = 12
	Lighting.Brightness = 2.5
	Lighting.Ambient = rgb(104, 116, 130)
	Lighting.OutdoorAmbient = rgb(158, 170, 180)
	Lighting.ColorShift_Top = rgb(255, 240, 214)
	Lighting.ColorShift_Bottom = rgb(190, 230, 236)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 0.7
	Lighting.ExposureCompensation = 0
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.3

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmosphere then
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "Atmosphere"
		atmosphere.Parent = Lighting
	end
	atmosphere.Density = 0.24
	atmosphere.Offset = 0.25
	atmosphere.Color = rgb(204, 232, 244)
	atmosphere.Decay = rgb(120, 180, 204)
	atmosphere.Glare = 0.25
	atmosphere.Haze = 1.2

	local grade = ensure(Lighting, "ColorCorrectionEffect", "OceanGrade")
	grade.Brightness = 0
	grade.Contrast = 0.08
	grade.Saturation = 0.15
	grade.TintColor = rgb(255, 250, 240)
	grade.Enabled = true

	local bloom = ensure(Lighting, "BloomEffect", "OceanBloom")
	bloom.Intensity = 0.5
	bloom.Size = 26
	bloom.Threshold = 1.5
	bloom.Enabled = true
	-- one bloom only: a template's default Bloom on top of OceanBloom would blow out the neon accents
	for _, child in ipairs(Lighting:GetChildren()) do
		if child:IsA("BloomEffect") and child ~= bloom then
			child.Enabled = false
		end
	end

	local rays = ensure(Lighting, "SunRaysEffect", "OceanSunRays")
	rays.Intensity = 0.06
	rays.Spread = 0.7
	rays.Enabled = true

	local terrain = workspace.Terrain
	local clouds = terrain:FindFirstChildOfClass("Clouds")
	if not clouds then
		clouds = Instance.new("Clouds")
		clouds.Name = "Clouds"
		clouds.Parent = terrain
	end
	clouds.Cover = 0.54
	clouds.Density = 0.3
	clouds.Color = rgb(255, 255, 255)
	clouds.Enabled = true
end

----------------------------------------------------------------------------------------
-- sections (each returns an unparented Model)
----------------------------------------------------------------------------------------
local SECTIONS = {}
local ORDER = {}
local function section(name, fn)
	SECTIONS[name] = fn
	ORDER[#ORDER + 1] = name
end

----------------------------------------------------------------------------------------
-- prop builders (kept in one table: Luau allows 200 locals per chunk)
----------------------------------------------------------------------------------------
local B = {}

-- a flag on a pole: three cloth strips the client waves around the pole
function B.flag(parent, base, height, color, yaw, color2)
	cylY(parent, "FlagPole", 0.32, height, base + V3(0, height * 0.5, 0), STEEL, MAT.Metal)
	ball(parent, "FlagKnob", 0.7, base + V3(0, height + 0.2, 0), GOLD, MAT.Metal)
	local dir = V3(math.cos(yaw), 0, math.sin(yaw))
	local top = base + V3(0, height - 1.2, 0)
	for i = 1, 3 do
		local dist = 0.2 + (i - 0.5) * 1.25
		local cloth = block(parent, "Flag", V3(0.12, 1.9, 1.25), CFrame.lookAt(top + dir * dist, top + dir * (dist + 1)), (i == 2 and color2) or color)
		cloth.CastShadow = false
		cloth:SetAttribute("Ambient", "flag")
		cloth:SetAttribute("Hinge", V3(0, 0, dist))
		cloth:SetAttribute("FlagAxis", V3(0, 1, 0))
		cloth:SetAttribute("Amp", 0.1 + 0.05 * i)
		cloth:SetAttribute("Speed", 3.4)
		cloth:SetAttribute("Phase", yaw - i * 0.8)
	end
end

-- a sagging string of pennants from a to b
function B.bunting(parent, a, b, sag, count, colorShift)
	local function point(t)
		return a:Lerp(b, t) - V3(0, 4 * sag * t * (1 - t), 0)
	end
	local pieces = 6
	for i = 1, pieces do
		segment(parent, "String", point((i - 1) / pieces), point(i / pieces), 0.12, CREAM, MAT.Fabric)
	end
	local flat = V3(b.X - a.X, 0, b.Z - a.Z).Unit
	for i = 1, count do
		local p = point((i - 0.5) / count) - V3(0, 0.8, 0)
		-- upside-down wedge: full edge on the string, point hanging down
		local pennant = wedge(parent, "Pennant", V3(0.12, 1.5, 1.3), CFrame.lookAt(p, p + flat) * ANG(0, 0, PI), BUNTING[(i + (colorShift or 0)) % #BUNTING + 1])
		pennant.CastShadow = false
		pennant:SetAttribute("Ambient", "flag")
		pennant:SetAttribute("Hinge", V3(0, -0.75, 0))
		pennant:SetAttribute("FlagAxis", V3(0, 0, 1))
		pennant:SetAttribute("Amp", 0.38)
		pennant:SetAttribute("Speed", 4.2)
		pennant:SetAttribute("Phase", i * 0.9 + a.X * 0.1)
	end
end

function B.lamp(parent, pos, height)
	local m = newModel(parent, "Lamp")
	cylY(m, "Foot", 1.6, 0.5, pos + V3(0, 0.25, 0), NAVY)
	cylY(m, "Pole", 0.5, height, pos + V3(0, height * 0.5, 0), NAVY)
	cylY(m, "Collar", 1.0, 0.3, pos + V3(0, height - 0.2, 0), ORANGE)
	local lantern = block(m, "Lantern", V3(1.3, 1.5, 1.3), CF(pos + V3(0, height + 0.75, 0)), rgb(255, 206, 110))
	lantern.CastShadow = false
	lantern:SetAttribute("Ambient", "lamp")
	glow(lantern, GLOW, 0.9, 16)
	block(m, "Cap", V3(1.9, 0.3, 1.9), CF(pos + V3(0, height + 1.65, 0)), NAVY)
	ball(m, "Finial", 0.6, pos + V3(0, height + 2.0, 0), ORANGE)
	return m
end

-- bench facing the direction `yaw` (0 = facing -Z)
function B.bench(parent, pos, yaw, color)
	local cf = CF(pos) * ANG(0, yaw, 0)
	block(parent, "BenchSeat", V3(5.2, 0.35, 1.7), cf * CF(0, 1.5, 0), color or WOOD_LIGHT, MAT.Wood)
	block(parent, "BenchBack", V3(5.2, 1.3, 0.3), cf * CF(0, 2.5, 0.75) * ANG(-0.15, 0, 0), color or WOOD_LIGHT, MAT.Wood)
	block(parent, "BenchLeg", V3(0.4, 1.4, 1.5), cf * CF(-2.1, 0.7, 0), NAVY)
	block(parent, "BenchLeg", V3(0.4, 1.4, 1.5), cf * CF(2.1, 0.7, 0), NAVY)
end

function B.crate(parent, pos, size, yaw, color)
	local cf = CF(pos + V3(0, size * 0.5, 0)) * ANG(0, yaw or 0, 0)
	block(parent, "Crate", V3(size, size, size), cf, color or WOOD, MAT.WoodPlanks)
	noShadow(block(parent, "CrateBand", V3(size + 0.12, size * 0.16, size + 0.12), cf * CF(0, size * 0.3, 0), WOOD_DARK, MAT.Wood))
end

function B.barrel(parent, pos, color)
	cylY(parent, "Barrel", 2.1, 2.6, pos + V3(0, 1.3, 0), color or WOOD_DARK, MAT.Wood)
	noShadow(cylY(parent, "BarrelHoop", 2.22, 0.22, pos + V3(0, 0.7, 0), STEEL_DARK, MAT.Metal))
	noShadow(cylY(parent, "BarrelHoop", 2.22, 0.22, pos + V3(0, 1.95, 0), STEEL_DARK, MAT.Metal))
end

-- chunky coconut palm. Each palm is grown from its own seed (drawn from `rng`), so height, bend,
-- frond count, droop, leaf tones and coconuts all differ and no two look cloned.
-- detail 2 = hero (swaying crown, 3-piece drooping fronds), 3 = planter palm, 1 = islet palm (static,
-- 2-piece fronds), 0 = far silhouette (one piece per frond). Returns the model and a function
-- t (0..1) -> point on the trunk's centre line.
function B.palm(parent, base, height, lean, yaw, rng, detail)
	local m = newModel(parent, "Palm")
	local r = Random.new(rng:NextInteger(1, 1000000))
	local leanDir = V3(math.cos(yaw), 0, math.sin(yaw))
	local side = V3(-leanDir.Z, 0, leanDir.X)
	local bow = (r:NextNumber() - 0.5) * height * 0.2 -- sideways bend, so the trunk curves in two planes
	local s = math.max(1, height / 17) -- big far palms get proportionally thicker parts
	local pieces = (detail == 2 and 6) or (detail == 0 and 2) or (detail == 1 and 3) or 4
	local girth = (0.9 + r:NextNumber() * 0.25) * s
	local function spine(t)
		return base + V3(0, height * t, 0) + leanDir * (lean * t * t) + side * (bow * math.sin(t * PI * 0.9))
	end
	local prev = base - V3(0, 1.5, 0)
	for i = 1, pieces do
		local t = i / pieces
		local nextP = spine(t)
		segment(m, "Trunk", prev, nextP + (nextP - prev).Unit * 0.3, lerp(2.1, 1.15, t) * girth, (i % 2 == 0) and TRUNK or TRUNK_B, MAT.Wood)
		prev = nextP
	end
	local top = prev
	local crown = m
	if detail >= 2 then
		crown = newModel(m, "Crown")
		crown:SetAttribute("Ambient", "sway")
		crown:SetAttribute("Pivot", top)
		crown:SetAttribute("Amp", 0.05)
		crown:SetAttribute("Speed", 0.9 + r:NextNumber() * 0.5)
		crown:SetAttribute("Phase", r:NextNumber() * 6)
	end
	-- three leaf tones per palm, nudged by the seed
	local warm = r:NextNumber()
	local dark = LEAF_DARK:Lerp(rgb(30, 120, 96), warm * 0.5)
	local mid = LEAF:Lerp(rgb(110, 196, 70), warm * 0.6)
	local tip = LIME:Lerp(rgb(196, 228, 92), warm * 0.5)
	local fronds = (detail == 2 and r:NextInteger(7, 9)) or (detail == 0 and 5) or (detail == 1 and 6) or r:NextInteger(6, 7)
	local reach = (height * 0.34 + 3.4) * (0.9 + r:NextNumber() * 0.25)
	local twist = r:NextNumber() * 6
	for k = 1, fronds do
		local a = twist + (k / fronds) * 2 * PI + (r:NextNumber() - 0.5) * 0.5
		local out = V3(math.cos(a), 0, math.sin(a))
		local len = reach * (0.8 + r:NextNumber() * 0.35)
		local lift = (0.9 + r:NextNumber() * 1.1) * s
		local droop = (0.26 + r:NextNumber() * 0.2) * len
		local p1 = top + out * (len * 0.36) + V3(0, lift + 0.6 * s, 0)
		local p2 = top + out * (len * 0.72) + V3(0, lift * 0.5, 0)
		local p3 = top + out * len + V3(0, -droop, 0)
		if detail == 2 then
			board(crown, "Frond", top, p1, 1.9, 0.3, dark)
			board(crown, "Frond", p1, p2, 1.7, 0.28, mid)
			board(crown, "FrondTip", p2, p3, 1.1, 0.24, tip)
		elseif detail == 3 then
			board(crown, "Frond", top, p1 + out * (len * 0.2), 1.7, 0.3, dark)
			board(crown, "FrondTip", p1 + out * (len * 0.2), p3, 1.2, 0.26, (k % 2 == 0) and tip or mid)
		elseif detail == 1 then
			local pm = top + out * (len * 0.52) + V3(0, lift + 0.3 * s, 0)
			noShadow(board(crown, "Frond", top, pm, 2.0 * s, 0.3, dark))
			noShadow(board(crown, "FrondTip", pm, p3, 1.4 * s, 0.26, (k % 2 == 0) and tip or mid))
		else
			noShadow(board(crown, "Frond", top + V3(0, 0.5 * s, 0), top + out * (len * 0.85) + V3(0, -droop * 0.7, 0), 2.4 * s, 0.4, (k % 2 == 0) and dark or mid))
		end
	end
	noShadow(ball(crown, "Heart", 1.9 * s, top, dark))
	local nuts = (detail == 2 and r:NextInteger(3, 5)) or (detail == 1 and r:NextInteger(2, 3)) or (detail == 3 and 2) or 0
	local nutTwist = r:NextNumber() * 6
	for k = 1, nuts do
		local a = nutTwist + k * 2.1
		local green = r:NextNumber() < 0.25
		noShadow(ball(crown, "Coconut", (1.2 + r:NextNumber() * 0.3) * s, top + V3(math.cos(a) * 0.95 * s, -1.0 * s - (k % 2) * 0.45, math.sin(a) * 0.95 * s), green and rgb(150, 176, 84) or rgb(120, 82, 52)))
	end
	return m, spine
end

-- planter box with a bush or a small palm
function B.planter(parent, pos, rng, color, withPalm)
	block(parent, "Planter", V3(4, 1.7, 4), CF(pos + V3(0, 0.85, 0)), color or CREAM)
	noShadow(block(parent, "PlanterRim", V3(4.4, 0.35, 4.4), CF(pos + V3(0, 1.75, 0)), NAVY))
	if withPalm then
		B.palm(parent, pos + V3(0, 1.6, 0), 9, 1.5, rng:NextNumber() * 6, rng, 3)
	else
		ball(parent, "Bush", 3.6, pos + V3(0, 2.9, 0), LEAF)
		ball(parent, "Bush", 2.4, pos + V3(0.9, 3.9, 0.5), LEAF_DARK)
		ball(parent, "Flower", 0.8, pos + V3(-0.9, 4.2, -0.8), PINK)
		ball(parent, "Flower", 0.8, pos + V3(0.4, 4.9, -0.2), YELLOW)
	end
end

-- a chunky rock cluster
function B.rocks(parent, pos, scale, rng, count)
	for i = 1, count or 3 do
		local s = scale * (0.55 + rng:NextNumber() * 0.7)
		local offset = V3((rng:NextNumber() - 0.5) * scale * 1.5, s * 0.2, (rng:NextNumber() - 0.5) * scale * 1.5)
		if i == 1 then
			offset = V3(0, s * 0.25, 0)
		end
		local cf = CF(pos + offset) * ANG((rng:NextNumber() - 0.5) * 0.5, rng:NextNumber() * 6, (rng:NextNumber() - 0.5) * 0.5)
		local tones = { ROCK, ROCK_DARK, ROCK_WARM }
		block(parent, "Rock", V3(s * 1.2, s, s * 1.05), cf, tones[rng:NextInteger(1, 3)], MAT.Slate)
	end
end

-- a stall / hut front. cf = centre of its footprint on the ground, front toward cf.LookVector.
-- o = { w, d, h, body, a, b, sign, signColor, signText, goods }
function B.stall(parent, name, cf, o)
	local m = newModel(parent, name)
	local w, d, h = o.w or 12, o.d or 8, o.h or 8
	local body = o.body or CREAM
	block(m, "Plinth", V3(w + 0.6, 0.4, d + 0.6), cf * CF(0, 0.2, 0), WOOD_DARK, MAT.Wood)
	block(m, "BackWall", V3(w, h, 0.6), cf * CF(0, 0.4 + h * 0.5, d * 0.5 - 0.3), body)
	noShadow(block(m, "BackBand", V3(w + 0.1, 1.2, 0.7), cf * CF(0, 0.4 + h * 0.62, d * 0.5 - 0.3), o.a or RED))
	for sx = -1, 1, 2 do
		block(m, "SideWall", V3(0.6, h * 0.45, d * 0.62), cf * CF(sx * (w * 0.5 - 0.3), 0.4 + h * 0.225, d * 0.19), body)
		block(m, "SidePost", V3(0.6, h, 0.6), cf * CF(sx * (w * 0.5 - 0.3), 0.4 + h * 0.5, d * 0.5 - 0.3), o.a or RED)
		block(m, "Post", V3(0.7, h, 0.7), cf * CF(sx * (w * 0.5 - 0.35), 0.4 + h * 0.5, -d * 0.5 + 0.35), o.a or RED)
	end
	block(m, "Counter", V3(w - 1.4, 2.9, 1.3), cf * CF(0, 0.4 + 1.45, -d * 0.5 + 1.0), o.a or RED)
	block(m, "CounterTop", V3(w - 0.6, 0.3, 2.1), cf * CF(0, 3.45, -d * 0.5 + 1.0), WOOD_LIGHT, MAT.Wood)
	-- striped awning sloping down toward the front
	local stripes = math.max(4, math.floor(w / 2))
	local sw = (w + 1.2) / stripes
	for i = 1, stripes do
		local x = -(w + 1.2) * 0.5 + (i - 0.5) * sw
		block(m, "Awning", V3(sw, 0.3, 5), cf * CF(x, h + 0.1, -d * 0.5 - 0.9) * ANG(-0.32, 0, 0), (i % 2 == 0) and (o.b or WHITE) or (o.a or RED))
	end
	block(m, "Roof", V3(w + 1.2, 0.5, d + 0.4), cf * CF(0, h + 0.75, 0.6), o.roof or WOOD_DARK, MAT.Wood)
	if o.signText then
		local sign = block(m, "Sign", V3(w * 0.82, o.signH or 2.6, 0.5), cf * CF(0, h + 1.0 + (o.signH or 2.6) * 0.5, -d * 0.5 + 0.9), o.sign or NAVY)
		textFace(sign, Enum.NormalId.Front, o.signText, o.signColor or WHITE, NAVY_DARK)
		block(m, "SignTrim", V3(w * 0.82 + 0.5, 0.35, 0.7), cf * CF(0, h + 1.0 + (o.signH or 2.6) + 0.17, -d * 0.5 + 0.9), o.a or RED)
	end
	-- goods on the counter
	local goods = o.goods or { YELLOW, TEAL, PINK }
	for i, color in ipairs(goods) do
		local x = -(w - 3) * 0.5 + (i - 0.5) * (w - 3) / #goods
		if i % 2 == 0 then
			noShadow(cylY(m, "Jar", 1.1, 1.3, (cf * CF(x, 4.25, -d * 0.5 + 1.0)).Position, color, MAT.Glass))
		else
			noShadow(block(m, "Box", V3(1.3, 1.0, 1.2), cf * CF(x, 4.1, -d * 0.5 + 1.0), color))
		end
	end
	return m
end

-- pool-style ladder on the sea wall: wooden rungs you can see + an invisible truss you can climb
function B.ladder(parent, x)
	local z = STRIP_Z0 - 0.55
	for sx = -1, 1, 2 do
		block(parent, "LadderRail", V3(0.35, 7.4, 0.35), CF(x + sx * 1.1, -3.2, z), WOOD_DARK, MAT.Wood)
		-- chrome grab hoop on the strip side
		cylY(parent, "LadderGrab", 0.24, 1.7, V3(x + sx * 1.1, TOP + 0.85, STRIP_Z0 + 0.5), STEEL, MAT.Metal)
		cylZ(parent, "LadderGrab", 0.24, 1.3, V3(x + sx * 1.1, TOP + 1.7, STRIP_Z0 - 0.05), STEEL, MAT.Metal)
	end
	for i = 0, 6 do
		noShadow(block(parent, "LadderRung", V3(2.2, 0.25, 0.4), CF(x, -6.4 + i * 1.05, z), WOOD_LIGHT, MAT.Wood))
	end
	local truss = Instance.new("TrussPart")
	truss.Name = "LadderClimb"
	truss.Size = V3(2, 8, 2)
	truss.CFrame = CF(x, -3, STRIP_Z0 - 1)
	truss.Anchored = true
	truss.Transparency = 1
	truss.CanCollide = true
	truss.CanQuery = false
	truss.CanTouch = false
	truss.CastShadow = false
	truss.Parent = parent
end

----------------------------------------------------------------------------------------
-- Sea: the dark floor far below, the far-sea skirt out to the horizon, foam where land meets water
----------------------------------------------------------------------------------------
-- a soft foam ring lying on the water round a post, a rock or an islet (the client pulses it)
function B.foamRing(parent, x, z, dia, phase)
	local foam = noShadow(cylY(parent, "Foam", dia, 0.12, V3(x, WATER_Y + 0.1, z), WHITE))
	foam.Transparency = 0.45
	foam:SetAttribute("Ambient", "foam")
	foam:SetAttribute("Phase", phase or (x * 0.1 + z * 0.07))
	return foam
end

section("Sea", function()
	local model = newModel(nil, "Sea")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent

	-- the abyss: one dark slab far under the deep column. It is the only "bottom" and it is the same
	-- colour the water fades to and unlit, so it never reads as a floor. Solid, as the fall safety.
	noShadow(block(model, "Abyss", V3(DEEP_HALF * 2, 2, DEEP_HALF * 2), CF(0, ABYSS_Y - 1, 0), ABYSS, MAT.Neon, true))
	-- under the thinner outer sheet: four slabs in a pinwheel, and walls where the two depths meet
	local ringY = WATER_Y - RING_DEPTH
	local span = SEA_HALF - DEEP_HALF
	local long = SEA_HALF + DEEP_HALF
	local mid = (SEA_HALF + DEEP_HALF) * 0.5
	local off = span * 0.5
	for _, s in ipairs({ { -off, -mid, long, span }, { mid, -off, span, long }, { off, mid, long, span }, { -mid, off, span, long } }) do
		noShadow(block(model, "AbyssRing", V3(s[3], 2, s[4]), CF(s[1], ringY - 1, s[2]), ABYSS, MAT.Neon, true))
	end
	local wallH = ringY - (ABYSS_Y - 2)
	for k = 0, 3 do
		local alongX = (k % 2 == 0)
		local sign = (k < 2) and -1 or 1
		local size = alongX and V3(DEEP_HALF * 2 + 4, wallH, 2) or V3(2, wallH, DEEP_HALF * 2 + 4)
		local pos = alongX and V3(0, ringY - wallH * 0.5, sign * (DEEP_HALF + 1)) or V3(sign * (DEEP_HALF + 1), ringY - wallH * 0.5, 0)
		noShadow(block(model, "AbyssWall", size, CF(pos), ABYSS, MAT.Neon, true))
	end

	-- far sea: flat slabs from the edge of the terrain water out to FAR_HALF, so no viewpoint ever
	-- finds the edge of the sheet (the haze swallows the seam)
	local skirt = FAR_HALF - SEA_HALF
	local c = SEA_HALF + skirt * 0.5 - 6
	local farY = WATER_Y - 0.55 -- top a hair under the surface, tucked 6 studs under the terrain water
	local function far(x, z, sx, sz)
		local p = noShadow(block(model, "FarSea", V3(sx, 1, sz), CF(x, farY, z), FAR_SEA, nil, true))
		p.Reflectance = 0.06
	end
	for sign = -1, 1, 2 do
		for half = -1, 1, 2 do
			far(sign * c, half * SEA_HALF * 0.5, skirt, SEA_HALF)
			far(half * SEA_HALF * 0.5, sign * c, SEA_HALF, skirt)
			far(sign * c, half * c, skirt, skirt)
		end
	end

	-- foam line lapping at the sea wall (the client pulses it)
	local x = PX0
	local i = 0
	while x < PX1 do
		local len = math.min(19, PX1 - x)
		local foam = block(model, "Foam", V3(len - 0.6, 0.12, 1.5), CF(x + len * 0.5, WATER_Y + 0.1, STRIP_Z0 - 0.8), WHITE)
		foam.Transparency = 0.3
		foam.CastShadow = false
		foam:SetAttribute("Ambient", "foam")
		foam:SetAttribute("Phase", i * 1.3)
		x = x + len
		i = i + 1
	end

	-- foam along the beach: walk the plaza's left, back and right edges, find where the sand meets the
	-- water along each outward normal, and lay soft white boards from point to point
	local pts = {}
	local function probe(px, pz, nx, nz)
		if groundHeight(px, pz) <= WATER_Y + 0.05 then
			pts[#pts + 1] = false
			return
		end
		local lo, hi = 0, nil
		for step = 1, 34 do
			local d = step * 4
			if groundHeight(px + nx * d, pz + nz * d) <= WATER_Y + 0.05 then
				hi = d
				break
			end
			lo = d
		end
		if not hi then
			pts[#pts + 1] = false
			return
		end
		for _ = 1, 6 do
			local m = (lo + hi) * 0.5
			if groundHeight(px + nx * m, pz + nz * m) <= WATER_Y + 0.05 then
				hi = m
			else
				lo = m
			end
		end
		pts[#pts + 1] = { p = V3(px + nx * hi, WATER_Y + 0.08, pz + nz * hi), n = V3(nx, 0, nz) }
	end
	local STEP = 15
	local nLeft = math.floor((PZ1 - (STRIP_Z0 + 9)) / STEP)
	for k = 0, nLeft do
		probe(PX0, STRIP_Z0 + 9 + k * STEP, -1, 0)
	end
	for k = 1, 3 do
		local a = PI - k * PI / 8
		probe(PX0, PZ1, math.cos(a), math.sin(a))
	end
	local nBack = math.floor((PX1 - PX0) / STEP)
	for k = 0, nBack do
		probe(PX0 + k * (PX1 - PX0) / nBack, PZ1, 0, 1)
	end
	for k = 1, 3 do
		local a = PI / 2 - k * PI / 8
		probe(PX1, PZ1, math.cos(a), math.sin(a))
	end
	for k = nLeft, 0, -1 do
		probe(PX1, STRIP_Z0 + 9 + k * STEP, 1, 0)
	end
	local shore = newModel(model, "ShoreFoam")
	for k = 1, #pts - 1 do
		local a, b = pts[k], pts[k + 1]
		if a and b and (a.p - b.p).Magnitude < 70 then
			local foam = noShadow(board(shore, "Foam", a.p, b.p, 2.6, 0.1, WHITE))
			foam.Transparency = 0.42
			foam:SetAttribute("Ambient", "foam")
			foam:SetAttribute("Phase", k * 0.9)
			foam:SetAttribute("Slide", V3(0.55, 0, 0)) -- local +X is seaward for this winding
		end
	end
	return model
end)

----------------------------------------------------------------------------------------
-- Plaza: island body, ground, launch strip, sea wall, compass at the spawn
----------------------------------------------------------------------------------------
section("Plaza", function()
	local model = newModel(nil, "Plaza")
	local full = { x0 = PX0, x1 = PX1, z0 = PZ0, z1 = PZ1 }

	-- island body / sea wall. Every plot footprint (all four lots) is a clear pit from PIT_Y up to its
	-- floor slab: the under-floor aquariums live there, so the body, the ground layer and the terrain
	-- all stay out of it. Lot 1's launch pad still sits on the body (its underside is at -0.5).
	local pits = {}
	for _, off in ipairs(LOT_OFFSETS) do
		pits[#pits + 1] = { x0 = off - PLOT_HX, x1 = off + PLOT_HX, z0 = PLOT_Z0, z1 = PLOT_Z1 }
	end
	local bodyRects, groundRects = { full }, subtract({ full }, HOLE_PAD1)
	for _, pit in ipairs(pits) do
		bodyRects = subtract(bodyRects, pit)
		groundRects = subtract(groundRects, pit)
	end
	for _, r in ipairs(bodyRects) do
		rectPart(model, "IslandBase", r, PIT_Y, -0.55, WALL, MAT.Brick, true)
	end
	-- the root: dark rock from the pit floors down into the deep (its top is the floor of every pit)
	local rootY = ABYSS_Y - 1.5
	block(model, "IslandRoot", V3(PX1 - PX0, PIT_Y - rootY, PZ1 - PZ0), CF((PX0 + PX1) * 0.5, (PIT_Y + rootY) * 0.5, (PZ0 + PZ1) * 0.5), ROOT, MAT.Slate, true)
	for _, r in ipairs(groundRects) do
		rectPart(model, "Ground", r, -0.55, GROUND, PLAZA, MAT.Limestone, true)
	end
	-- stone coping round each pit mouth, flush with the paving: the plots read as set into a stone rim
	local rims = newModel(model, "PlotRims")
	local RW = 1.5
	for _, pit in ipairs(pits) do
		for _, r in ipairs({
			{ x0 = pit.x0 - RW, x1 = pit.x1 + RW, z0 = pit.z0 - RW, z1 = pit.z0 },
			{ x0 = pit.x0 - RW, x1 = pit.x1 + RW, z0 = pit.z1, z1 = pit.z1 + RW },
			{ x0 = pit.x0 - RW, x1 = pit.x0, z0 = pit.z0, z1 = pit.z1 },
			{ x0 = pit.x1, x1 = pit.x1 + RW, z0 = pit.z0, z1 = pit.z1 },
		}) do
			noShadow(rectPart(rims, "PlotRim", r, GROUND - 0.3, GROUND + 0.04, WALL_DARK, MAT.Slate))
		end
	end

	-- launch strip: chunky coral checker, continuous on both sides of lot 1's pad
	local strip = newModel(model, "LaunchStrip")
	local depth = (STRIP_Z1 - STRIP_Z0) * 0.5
	local function tiles(xFrom, count, dir)
		for i = 0, count - 1 do
			local cx = xFrom + dir * (i + 0.5) * TILE
			local column = math.floor((cx + PAD_HX) / TILE) -- lot 1's own columns are 0..5
			for row = 0, 1 do
				local color = rgb(104, 182, 88) -- lawn, the same green as lot 1's pad (no more pink checker)
				local _ = column
				local cz = STRIP_Z0 + (row + 0.5) * depth
				noShadow(block(strip, "StripTile", V3(TILE, TOP - GROUND, depth), CF(cx, (TOP + GROUND) * 0.5, cz), color, MAT.Grass))
			end
		end
	end
	tiles(-PAD_HX, math.floor((-PAD_HX - SX0) / TILE + 0.5), -1)
	tiles(PAD_HX, math.floor((SX1 - PAD_HX) / TILE + 0.5), 1)
	local hazardNavy = rgb(26, 44, 98)
	for _, r in ipairs(subtract({ { x0 = SX0, x1 = SX1, z0 = STRIP_Z0, z1 = STRIP_Z1 } }, HOLE_PAD1)) do
		local len = r.x1 - r.x0
		local cx = (r.x0 + r.x1) * 0.5
		-- same paint as lot 1's pad: cream line, navy back line, orange / navy hazard lip at the edge
		-- (the owner asked for plain grass: no cream line, navy back line or orange / navy hazard lip)
		local _ = len + cx
	end

	-- sea wall: pool ladders in the gaps between launch pads (never in front of lot 1), nothing else:
	-- the water in front of the strip stays clean
	local wall = newModel(model, "SeaWall")
	for _, lx in ipairs({ -PAD_HX - 4, PAD_HX + 4, LOT_OFFSETS[2] + PAD_HX + 4, SX0 - 6, SX1 + 4 }) do
		B.ladder(wall, lx)
	end

	-- paving joints on the open plaza (never inside a lot slab or on the launch strip)
	local lines = newModel(model, "TileLines")
	local holes = lotHoles()
	local function joint(r)
		local rects = { r }
		for _, hole in ipairs(holes) do
			rects = subtract(rects, hole)
		end
		for _, piece in ipairs(rects) do
			if piece.x1 - piece.x0 > 0.2 or piece.z1 - piece.z0 > 0.2 then
				noShadow(rectPart(lines, "TileLine", piece, GROUND - 0.03, GROUND + 0.015, PLAZA_LINE))
			end
		end
	end
	local gx = PX0 + 12
	while gx < PX1 - 1 do
		joint({ x0 = gx - 0.15, x1 = gx + 0.15, z0 = STRIP_Z1, z1 = PZ1 })
		gx = gx + 12
	end
	local gz = STRIP_Z1 + 12
	while gz < PZ1 - 1 do
		joint({ x0 = PX0, x1 = PX1, z0 = gz - 0.15, z1 = gz + 0.15 })
		gz = gz + 12
	end

	-- low kerb round the other three sides
	block(model, "Kerb", V3(1.2, 0.2, PZ1 - STRIP_Z1), CF(PX0 + 0.6, GROUND + 0.1, (PZ1 + STRIP_Z1) * 0.5), KERB)
	block(model, "Kerb", V3(1.2, 0.2, PZ1 - STRIP_Z1), CF(PX1 - 0.6, GROUND + 0.1, (PZ1 + STRIP_Z1) * 0.5), KERB)
	block(model, "Kerb", V3(PX1 - PX0, 0.2, 1.2), CF((PX0 + PX1) * 0.5, GROUND + 0.1, PZ1 - 0.6), KERB)

	-- spawn compass: a flat inlay, nothing to bump into
	local compass = newModel(model, "Compass")
	local c = V3(SPAWN.X, GROUND, SPAWN.Z - 2)
	noShadow(cylY(compass, "Ring", 13.4, 0.04, c + V3(0, 0.0, 0), NAVY))
	noShadow(cylY(compass, "Disc", 12.2, 0.08, c + V3(0, 0.0, 0), CREAM))
	noShadow(cylY(compass, "Inner", 7.6, 0.12, c + V3(0, 0.0, 0), STRIP_B))
	for k = 0, 3 do
		local long = (k % 2 == 0)
		noShadow(block(compass, "Point", V3(long and 1.5 or 1.1, 0.16, long and 11.6 or 8.2), CF(c) * ANG(0, k * PI / 4, 0), long and ORANGE or NAVY))
	end
	noShadow(cylY(compass, "Hub", 2.4, 0.2, c, BRASS, MAT.Metal))
	-- the owner does not want the big circle in front of the slam bar: it is not kept
	compass:Destroy()
	return model
end)

----------------------------------------------------------------------------------------
-- Lots: stand-in neighbours (real per-player lots come later)
----------------------------------------------------------------------------------------
B.personas = {
	{
		owner = "CaptainFinn", income = "$78/s", accent = TEAL, accent2 = CREAM, fence = WHITE,
		rig = "steel", stage = 2,
		fish = { "01-Sunstar-Koi", "02-Firefly-Clownfox", "07-Moonbow-Tang", "03-Thunderpuff" },
		tiers = { 1, 2, 1, 3 }, -- (phase 17) the rarity of each of this neighbour's copies (a copy has its own rarity; these keep the sizes the scenery always had)
	},
	{
		owner = "CoralQueenMaya", income = "$1.2K/s", accent = PINK, accent2 = GOLD, fence = CREAM, -- (phase 14: was NAVY; no navy edges round the glass)
		rig = "gold", stage = 4,
		fish = { "08-Rosefin-Hippocamp", "09-Daybreak-Manta", "04-Lotus-Isle-Turtle", "05-Dawnbreaker-Marlin", "13-Jade-Whiskercat", "14-Sunseed-Otter", "10-Boltjaw-Hammerhead", "19-Stardrop-Sprite" },
		tiers = { 2, 3, 4, 5, 1, 2, 4, 1 }, -- (phase 17) the rarity of each copy, as above
	},
	{ empty = true },
}

-- a FishFactory fish the client swims round its home point
function B.fish(parent, speciesId, home, roam, rng, length, tier)
	local ok, fish = pcall(FishFactory.build, speciesId, (length or tier) and { length = length, tier = tier } or nil)
	if not ok or typeof(fish) ~= "Instance" then
		return nil
	end
	fish:SetAttribute("Ambient", "fish")
	fish:SetAttribute("Home", home)
	fish:SetAttribute("Roam", roam)
	fish:SetAttribute("Speed", 0.35 + rng:NextNumber() * 0.3)
	fish:SetAttribute("Phase", rng:NextNumber() * 6.28)
	pcall(FishFactory.pose, fish, CFrame.lookAt(home, home + V3(rng:NextNumber() < 0.5 and 1 or -1, 0, 0.2)), 0)
	fish.Parent = parent
	return fish
end

-- The plot floor of a neighbour lot: the same clear glass over the same under-floor aquarium as
-- lot 1. PierBuilder builds both (its own lot 1 code, moved to this lot), so every lot looks the
-- same; the pit under every plot is already clear (Plaza section). There is no above-ground tank
-- any more. HubBuilder.plotShell may be set to a replacement builder with the signature of
-- PierBuilder.buildPlotShell (previews that run a clone of this module).
function B.plotShell(lot, offsetX, persona, empty, rng)
	local build = HubBuilder.plotShell
	if type(build) ~= "function" then
		local module = script.Parent and script.Parent:FindFirstChild("PierBuilder")
		local ok, pier = pcall(function()
			return module and require(module)
		end)
		if ok and type(pier) == "table" and type(pier.buildPlotShell) == "function" then
			build = pier.buildPlotShell
		else
			warn("[Ocean] HubBuilder: PierBuilder.buildPlotShell is not available (" .. tostring(pier) .. ")")
		end
	end
	local shell = nil
	if type(build) == "function" then
		local ok, result = pcall(build, lot, V3(offsetX, 0, 0), { rail = not empty, title = "AQUARIUM", exhibits = persona.fish })
		if ok and typeof(result) == "Instance" then
			shell = result
		else
			warn("[Ocean] HubBuilder: the plot shell at X " .. tostring(offsetX) .. " failed: " .. tostring(result))
		end
	end
	if not (shell and shell:FindFirstChild("PlotFloor")) then
		-- last resort, so nobody ever drops into the pit: a plain glass slab over a plain water box
		local glass = block(lot, "PlotFloor", PLOT_S, CF(offsetX + PLOT_C.X, PLOT_C.Y, PLOT_C.Z), rgb(150, 215, 245), nil, true)
		glass.Transparency = 0.9
		glass.CastShadow = false
		if type(L.tank) == "table" then
			local water = noShadow(block(lot, "Water", L.tank.size, CF(L.tank.center + V3(offsetX, 0, 0)), rgb(20, 120, 215)))
			water.Transparency = 0.86
			noShadow(block(lot, "Sand", V3(L.tank.size.X, 1, L.tank.size.Z), CF(L.tank.center + V3(offsetX, -L.tank.size.Y * 0.5 - 0.5, 0)), SAND, MAT.Sand))
		end
	end
	-- the owner's catch at tank size, in the same territories as lot 1's creatures
	-- (Config.tankRoam); the client Ambience module swims them
	local fishFolder = newFolder(lot, "Fish")
	for i, id in ipairs(persona.fish or {}) do
		local okR, roam = pcall(Config.tankRoam, i)
		if okR and type(roam) == "table" and typeof(roam.center) == "Vector3" then
			-- (phase 17) each decorative copy is as big as ITS rarity (persona.tiers), not its species'
			local tier = type(persona.tiers) == "table" and tonumber(persona.tiers[i]) or nil
			local okL, length = pcall(FishFactory.tankLength, id, nil, tier)
			local half = (typeof(roam.half) == "Vector3") and roam.half or V3(2, 0.25, 3)
			B.fish(fishFolder, id, roam.center + V3(offsetX, 0, 0), half, rng, (okL and type(length) == "number") and length or nil, tier)
		end
	end
	return shell
end

-- barbell slam station silhouette on the launch strip (same coordinates as lot 1's, shifted by ox)
function B.station(parent, ox, accent)
	local m = newModel(parent, "Station")
	local barZ, restY = L.barZ or -12.3, L.barRestY or 3.15
	local half = L.barHalfSleeve or 5
	local railZ = L.railZ or -16.6
	local feet = L.feetMarker or V3(0, 0.55, -11)
	local ws = L.weightSize or V3(1.6, 2, 1.6)
	local wy = L.weightRestY or 0.6
	noShadow(cylY(m, "FeetMarker", 3, 0.1, V3(ox + feet.X, TOP + 0.05, feet.Z), accent))
	noShadow(cylY(m, "FeetInner", 2.4, 0.14, V3(ox + feet.X, TOP + 0.05, feet.Z), NAVY))
	cylX(m, "Shaft", 0.34, 12.4, V3(ox, restY, barZ), STEEL, MAT.Metal)
	for sx = -1, 1, 2 do
		local x = ox + sx * half
		cylX(m, "Plate", 2.5, 0.9, V3(x, restY, barZ), NAVY)
		noShadow(cylX(m, "PlateStripe", 2.56, 0.3, V3(x, restY, barZ), accent))
		noShadow(cylX(m, "PlateHub", 1.0, 1.0, V3(x, restY, barZ), STEEL, MAT.Metal))
		cylX(m, "Sleeve", 0.8, 0.9, V3(ox + sx * (half + 0.9), restY, barZ), STEEL, MAT.Metal)
		block(m, "Rack", V3(0.6, restY - 0.17 - TOP, 0.8), CF(ox + sx * 2.6, (restY - 0.17 + TOP) * 0.5, barZ), NAVY)
		noShadow(block(m, "RackCup", V3(0.9, 0.3, 1.1), CF(ox + sx * 2.6, restY - 0.32, barZ), accent))
		block(m, "PadBase", V3(2.8, 0.45, 2.8), CF(x, TOP + 0.225, barZ), NAVY)
		noShadow(cylY(m, "PadSpring", 1.5, 0.3, V3(x, TOP + 0.6, barZ), STEEL_DARK, MAT.Metal))
		block(m, "PadCap", V3(2.5, 0.3, 2.5), CF(x, (L.padTopY or 1.25) - 0.15, barZ), accent)
		noShadow(cylZ(m, "Piston", 0.4, (barZ - 1) - (railZ + 0.6), V3(x, 0.95, ((barZ - 1) + (railZ + 0.6)) * 0.5), accent))
		block(m, "RailArm", V3(0.4, 0.4, 3.6), CF(x - 1.1, 1.9, railZ + 1.0), NAVY)
		block(m, "RailArm", V3(0.4, 0.4, 3.6), CF(x + 1.1, 1.9, railZ + 1.0), NAVY)
		block(m, "RailPost", V3(2.6, 1.5, 0.4), CF(x, TOP + 0.75, STRIP_Z0 + 0.5), NAVY)
		block(m, "RailCross", V3(2.6, 0.4, 0.4), CF(x, 1.9, railZ - 0.9), accent)
		block(m, "Weight", ws, CF(x, wy, railZ), NAVY)
		noShadow(block(m, "WeightStripe", V3(ws.X + 0.08, 0.45, ws.Z + 0.08), CF(x, wy + 0.2, railZ), accent))
		local sleeve = V3(ox + sx * (half + 0.9), restY, barZ)
		local guide = V3(x, L.guideY or 1.55, L.guideZ or -15.2)
		segment(m, "Chain", sleeve, guide, 0.2, STEEL_DARK, MAT.Metal)
		segment(m, "Chain", guide, V3(x, wy + ws.Y * 0.5, railZ), 0.2, STEEL_DARK, MAT.Metal)
	end
	return m
end

-- pull-up frame around the bar centre `c`
function B.rig(parent, c, style, accent)
	local m = newModel(parent, "PullUpRig")
	local gold = style == "gold"
	local postColor = gold and GOLD or NAVY
	local mat = gold and MAT.Metal or MAT.SmoothPlastic
	local hw = BAR_LEN * 0.5 + 0.35
	local h = c.Y + 1.0 - TOP
	for sx = -1, 1, 2 do
		local x = c.X + sx * hw
		block(m, "Post", V3(0.7, h, 0.7), CF(x, TOP + h * 0.5, c.Z), postColor, mat)
		block(m, "Foot", V3(1.3, 0.4, 3.8), CF(x, TOP + 0.2, c.Z), gold and NAVY or accent)
		segment(m, "Brace", V3(x, TOP + 0.3, c.Z + 1.7), V3(x, TOP + h * 0.5, c.Z), 0.3, postColor, mat)
		noShadow(ball(m, "Knob", 1.1, V3(x, TOP + h + 0.35, c.Z), accent, gold and MAT.Neon or nil))
	end
	cylX(m, "Bar", 0.32, BAR_LEN + 0.7, c, STEEL, MAT.Metal)
	noShadow(block(m, "Mat", V3(BAR_LEN + 1.6, 0.12, 4), CF(c.X, TOP + 0.06, c.Z), gold and PINK or NAVY))
	if gold then
		block(m, "Crown", V3(BAR_LEN + 2.4, 0.7, 0.9), CF(c.X, c.Y + 1.35, c.Z), GOLD, MAT.Metal)
		noShadow(block(m, "CrownGlow", V3(BAR_LEN + 1.2, 0.25, 1.0), CF(c.X, c.Y + 1.35, c.Z), PINK, MAT.Neon))
	end
	return m
end

local function buildNeighbourLot(index, offsetX, seed)
	local rng = Random.new(seed)
	local persona = B.personas[index - 1] or { empty = true }
	local empty = persona.empty == true
	local accent = persona.accent or STEEL_DARK
	local lot = newModel(nil, "Lot" .. index)
	lot:SetAttribute("LotIndex", index)
	lot:SetAttribute("Owner", persona.owner or "")
	local function P(x, y, z)
		return V3(offsetX + x, y, z)
	end

	-- plot floor: glass over the under-floor aquarium, exactly as on lot 1 (an unclaimed plot too)
	B.plotShell(lot, offsetX, persona, empty, rng)
	local x0, x1 = -PLOT_HX + 0.35, PLOT_HX - 0.35
	local z0, z1 = PLOT_Z0 + 0.35, PLOT_Z1 - 0.35

	-- low fence, gate gap on the -Z side
	local fence = newModel(lot, "Fence")
	local fenceColor = persona.fence or WOOD
	local function post(x, z, h)
		block(fence, "Post", V3(0.7, h, 0.7), CF(P(x, TOP + h * 0.5, z)), fenceColor)
		noShadow(block(fence, "PostCap", V3(0.95, 0.3, 0.95), CF(P(x, TOP + h + 0.15, z)), accent))
	end
	local function rails(ax, az, bx, bz)
		noShadow(board(fence, "Rail", P(ax, TOP + 1.1, az), P(bx, TOP + 1.1, bz), 0.3, 0.35, fenceColor))
		noShadow(board(fence, "Rail", P(ax, TOP + 2.0, az), P(bx, TOP + 2.0, bz), 0.3, 0.35, fenceColor))
	end
	for k = 0, 5 do
		local z = z0 + k * (z1 - z0) / 5
		post(x0, z, 2.5)
		post(x1, z, 2.5)
	end
	for k = 1, 5 do
		post(x0 + k * (x1 - x0) / 6, z1, 2.5)
	end
	post(-11, z0, 2.5)
	post(11, z0, 2.5)
	rails(x0, z0, x0, z1)
	rails(x1, z0, x1, z1)
	rails(x0, z1, x1, z1)
	rails(x0, z0, -5, z0)
	rails(5, z0, x1, z0)
	-- gate (phase 14): two low posts. The tall arch and the big name board over it are gone, as on lot 1.
	for sx = -1, 1, 2 do
		block(fence, "GatePost", V3(1.0, 3.2, 1.0), CF(P(sx * 5, TOP + 1.6, z0)), fenceColor)
		noShadow(ball(fence, "GateKnob", 1.2, P(sx * 5, TOP + 3.6, z0), accent))
	end
	-- the plot's small name sign on the plaza side of the gate: the same sign as lot 1's
	-- (PierBuilder's Pier1.PlotSign at Config.layout.plotSign), with this lot's existing name
	local signAt = (typeof(L.plotSign) == "Vector3") and L.plotSign or V3(6.2, TOP, 13)
	local plotSign = newModel(lot, "PlotSign")
	local boardText = empty and "EMPTY PLOT" or (persona.owner .. "'s Plot")
	block(plotSign, "Foot", V3(1.1, 0.24, 1.1), CF(P(signAt.X, TOP + 0.12, signAt.Z)), WOOD_DARK, MAT.Wood)
	block(plotSign, "Post", V3(0.4, 1.7, 0.4), CF(P(signAt.X, TOP + 0.85, signAt.Z)), WOOD_DARK, MAT.Wood)
	block(plotSign, "Frame", V3(4.9, 1.6, 0.2), CF(P(signAt.X, TOP + 2.5, signAt.Z)), WOOD_DARK, MAT.Wood)
	local nameBoard = block(plotSign, "Board", V3(4.6, 1.3, 0.3), CF(P(signAt.X, TOP + 2.5, signAt.Z)), CREAM)
	ball(plotSign, "Cap", 0.4, P(signAt.X, TOP + 3.45, signAt.Z), WOOD_DARK, MAT.Wood)
	textFace(nameBoard, Enum.NormalId.Front, boardText, NAVY, nil)
	textFace(nameBoard, Enum.NormalId.Back, boardText, NAVY, nil).Parent.Name = "GuiBack"

	-- floating owner label
	local anchor = block(lot, "Label", V3(1, 1, 1), CF(P(0, 12.6, z0 + 1)), WHITE)
	anchor.Transparency = 1
	anchor.CastShadow = false
	local bb = Instance.new("BillboardGui")
	bb.Name = "OwnerLabel"
	bb.Size = UDim2.fromScale(20, 5.2)
	bb.MaxDistance = 600
	bb.LightInfluence = 0
	bb.Adornee = anchor
	bb.Parent = anchor
	local function line(name, text, color, y, h)
		local l = Instance.new("TextLabel")
		l.Name = name
		l.BackgroundTransparency = 1
		l.Position = UDim2.fromScale(0, y)
		l.Size = UDim2.fromScale(1, h)
		l.Font = Enum.Font.FredokaOne
		l.Text = text
		l.TextColor3 = color
		l.TextScaled = true
		l.Parent = bb
		local stroke = Instance.new("UIStroke")
		stroke.Color = NAVY_DARK
		stroke.Thickness = 2.5
		stroke.Parent = l
	end
	line("Owner", empty and "Empty Plot" or persona.owner, empty and rgb(214, 222, 234) or WHITE, 0, 0.56)
	line("Income", empty and "Free to claim" or persona.income, empty and YELLOW or rgb(120, 240, 130), 0.56, 0.44)

	-- this lot's stretch of the launch strip: accent lines at the pad edges
	for sx = -1, 1, 2 do
		noShadow(block(lot, "PadLine", V3(0.45, 0.1, PAD_S.Z - 1.6), CF(P(sx * (PAD_HX - 0.25), TOP + 0.05, PAD_C.Z + 0.1)), empty and STEEL_DARK or accent))
	end

	if empty then
		-- for-claim sign in the middle of the bare plot
		local signModel = newModel(lot, "ClaimSign")
		block(signModel, "SignPost", V3(0.7, 6, 0.7), CF(P(0, TOP + 3, 30)), WOOD_DARK, MAT.Wood)
		local claim = block(signModel, "Board", V3(11, 5, 0.5), CF(P(0, TOP + 6.5, 29.6)), CREAM)
		block(signModel, "BoardTrim", V3(11.6, 5.6, 0.3), CF(P(0, TOP + 6.5, 29.95)), ORANGE)
		textFace(claim, Enum.NormalId.Front, "PLOT FOR CLAIM", NAVY, nil)
		B.crate(lot, P(-12, TOP, 41), 2.4, 0.3)
		B.crate(lot, P(-9.4, TOP, 42), 1.8, 1.1)
		block(lot, "Tarp", V3(8, 0.3, 6), CF(P(8, TOP + 0.15, 39)), SKY, MAT.Fabric)
		return lot
	end

	-- (phase 14: no accent trims along the front and back of the glass: nothing frames the pane)

	B.station(lot, offsetX, accent)
	B.rig(lot, P(BAR_C.X, BAR_C.Y, BAR_C.Z), persona.rig, accent)
	-- phase 14: rig and stall stand in FRONT of the plot, as on lot 1 (Config.layout.pullup / .shop);
	-- the stall turns with Config.layout.shop.yaw (-PI/2: its front faces -Z, the walkway)
	B.stall(lot, "Stall", CF(P(SHOP_P.X, TOP, SHOP_P.Z)) * ANG(0, PI / 2 + ((type(L.shop) == "table" and tonumber(L.shop.yaw)) or 0), 0), {
		w = 7, d = 5, h = 6, a = accent, b = WHITE, body = CREAM, signText = "BAIT", signH = 1.7, sign = NAVY,
		goods = { YELLOW, accent, ORANGE },
	})
	B.flag(lot, P(-15.2, TOP, 44.2), 14, accent, 0, persona.accent2)

	-- decoration that shows how far along the owner is
	local decor = newModel(lot, "Decor")
	if (persona.stage or 1) >= 4 then
		-- (no carpet: the floor is a window onto the aquarium)
		for sx = -1, 1, 2 do
			block(decor, "Pedestal", V3(2.2, 2.2, 2.2), CF(P(sx * 5.2, TOP + 1.1, 18.5)), CREAM, MAT.Marble)
			cylY(decor, "TrophyStem", 0.5, 1.0, P(sx * 5.2, TOP + 2.7, 18.5), GOLD, MAT.Metal)
			ball(decor, "TrophyCup", 1.7, P(sx * 5.2, TOP + 3.9, 18.5), GOLD, MAT.Metal)
			B.planter(decor, P(sx * 13.5, TOP, 33), rng, CREAM, true)
		end
		B.flag(decor, P(15.2, TOP, 44.2), 14, GOLD, PI, accent)
		-- (phase 14: no neon strip on the glass: the plot floor is one clean pane on every lot)
	else
		B.crate(decor, P(13.5, TOP, 29), 2.4, 0.2)
		B.crate(decor, P(13.9, TOP + 2.4, 29.2), 1.7, 0.7)
		B.barrel(decor, P(11, TOP, 29.6), nil)
		B.planter(decor, P(-13.5, TOP, 34), rng, CREAM, false)
		-- surfboard leaning on the fence
		block(decor, "Surfboard", V3(1.8, 6.4, 0.35), CF(P(14.9, TOP + 3.0, 37)) * ANG(0, PI / 2, 0) * ANG(0.2, 0, 0), accent)
		noShadow(block(decor, "SurfStripe", V3(0.4, 6.42, 0.37), CF(P(14.9, TOP + 3.0, 37)) * ANG(0, PI / 2, 0) * ANG(0.2, 0, 0), WHITE))
	end
	return lot
end
HubBuilder.buildNeighbourLot = buildNeighbourLot

section("Lots", function()
	local model = newModel(nil, "Lots")
	for index = 2, #LOT_OFFSETS do
		local lot = buildNeighbourLot(index, LOT_OFFSETS[index], 100 + index)
		lot.Parent = model
	end
	return model
end)

----------------------------------------------------------------------------------------
-- Dressing: lamps, bunting, shop fronts, fountain, benches, crates, signposts
----------------------------------------------------------------------------------------
-- lane centre lines between / beside the plots
function B.laneXs()
	local sorted = table.clone(LOT_OFFSETS)
	table.sort(sorted)
	local xs = { sorted[1] - PLOT_HX - 5 }
	for i = 1, #sorted - 1 do
		xs[#xs + 1] = (sorted[i] + sorted[i + 1]) * 0.5
	end
	xs[#xs + 1] = sorted[#sorted] + PLOT_HX + 5
	return xs
end

function B.signpost(parent, pos, yaw, boards)
	local m = newModel(parent, "Signpost")
	cylY(m, "Pole", 0.6, 8.6, pos + V3(0, 4.3, 0), WOOD_DARK, MAT.Wood)
	noShadow(ball(m, "Knob", 1.0, pos + V3(0, 8.8, 0), ORANGE))
	for i, info in ipairs(boards) do
		local cf = CF(pos + V3(0, 8.2 - i * 1.55, 0)) * ANG(0, yaw + (info.turn or 0), 0) * CF(info.side or 1.6, 0, 0)
		local b = block(m, "Board", V3(5.4, 1.25, 0.35), cf, info.color or CREAM)
		textFace(b, Enum.NormalId.Front, info.text, info.textColor or NAVY, nil)
		textFace(b, Enum.NormalId.Back, info.text, info.textColor or NAVY, nil)
	end
	return m
end

function B.fountain(parent, c)
	local f = newModel(parent, "Fountain")
	cylY(f, "Basin", 13, 1.5, c + V3(0, 0.75, 0), CREAM, nil, true)
	cylY(f, "BasinRim", 13.8, 0.4, c + V3(0, 1.5, 0), NAVY)
	local water = noShadow(cylY(f, "Water", 12.2, 0.2, c + V3(0, 1.68, 0), AQUA))
	water.Transparency = 0.2
	cylY(f, "Pedestal", 3, 3.4, c + V3(0, 3.3, 0), CREAM)
	cylY(f, "Bowl", 6.6, 0.7, c + V3(0, 5.2, 0), NAVY)
	local water2 = noShadow(cylY(f, "BowlWater", 5.6, 0.2, c + V3(0, 5.56, 0), AQUA))
	water2.Transparency = 0.2
	cylY(f, "Stem", 1.2, 1.6, c + V3(0, 6.3, 0), GOLD, MAT.Metal)
	-- a leaping golden goldfish on top
	local ok, fish = pcall(FishFactory.build, "01-Sunstar-Koi")
	if ok and typeof(fish) == "Instance" then
		fish.Name = "Statue"
		pcall(FishFactory.pose, fish, CF(c + V3(0, 8.6, 0)) * ANG(0, PI * 0.5, 0) * ANG(0.6, 0, 0), 0, { scale = 2.6 })
		for _, p in ipairs(fish:GetDescendants()) do
			if p:IsA("BasePart") and p.Name ~= "Root" then
				p.Color = GOLD
				p.Material = MAT.Metal
			end
		end
		fish.Parent = f
	end
	local nozzle = block(f, "Nozzle", V3(0.4, 0.4, 0.4), CF(c + V3(0, 5.8, 0)), AQUA)
	nozzle.Transparency = 1
	local spray = Instance.new("ParticleEmitter")
	spray.Name = "Spray"
	spray.Rate = 30
	spray.Lifetime = NumberRange.new(0.7, 1.0)
	spray.Speed = NumberRange.new(8, 11)
	spray.SpreadAngle = Vector2.new(38, 38)
	spray.Acceleration = V3(0, -30, 0)
	spray.Color = ColorSequence.new(rgb(214, 246, 255))
	spray.Size = NumberSequence.new(0.45, 0.15)
	spray.Transparency = NumberSequence.new(0.15, 0.85)
	spray.LightEmission = 0.3
	spray.EmissionDirection = Enum.NormalId.Top
	spray.Parent = nozzle
	return f
end

section("Dressing", function()
	local model = newModel(nil, "Dressing")
	local rng = Random.new(77)
	local xs = B.laneXs()
	local zFront, zBack = PLOT_Z0 - 2, PLOT_Z1 + 2
	local lampH = 9

	local lamps = newModel(model, "Lamps")
	local flags = newModel(model, "Bunting")
	for i, x in ipairs(xs) do
		B.lamp(lamps, V3(x, GROUND, zFront), lampH)
		B.lamp(lamps, V3(x, GROUND, zBack), lampH)
		B.bunting(flags, V3(x, lampH + 0.4, zFront), V3(x, lampH + 0.4, zBack), 1.7, 9, i)
		if i > 1 then
			B.bunting(flags, V3(xs[i - 1], lampH + 0.4, zBack), V3(x, lampH + 0.4, zBack), 2.2, 11, i * 2)
		end
	end

	-- shop fronts for the future shops
	local shops = newModel(model, "Shops")
	B.stall(shops, "SellStall", CF(PX0 + 8, GROUND, 30) * ANG(0, -PI / 2, 0), {
		w = 16, d = 8, h = 8, a = ORANGE, b = WHITE, body = CREAM, signText = "SELL", sign = NAVY, signH = 3.4,
		goods = { YELLOW, TEAL, ORANGE, PINK },
	})
	B.stall(shops, "UpgradeStall", CF(PX1 - 8, GROUND, 30) * ANG(0, PI / 2, 0), {
		w = 16, d = 8, h = 8, a = PURPLE, b = YELLOW, body = CREAM, signText = "UPGRADES", sign = NAVY, signH = 3.0,
		goods = { LIME, YELLOW, PURPLE, SKY },
	})
	local backZ = PZ1 - 8
	B.stall(shops, "IndexStall", CF(0, GROUND, backZ), {
		w = 20, d = 8, h = 9, a = TEAL, b = WHITE, body = CREAM, signText = "INDEX", sign = NAVY, signH = 3.6,
		goods = { ORANGE, TEAL, YELLOW, PINK, SKY },
	})
	local extras = {
		{ x = -64, text = "SNACKS", a = RED, b = WHITE, h = 7.5 },
		{ x = -32, text = "SURF SHOP", a = SKY, b = YELLOW, h = 8 },
		{ x = 32, text = "TROPHIES", a = YELLOW, b = NAVY, h = 7.5 },
		{ x = 62, text = "PETS  SOON", a = PINK, b = WHITE, h = 8.5 },
		{ x = 94, text = "BOATS  SOON", a = LIME, b = WHITE, h = 7.5 },
	}
	for _, e in ipairs(extras) do
		B.stall(shops, "Hut", CF(e.x, GROUND, backZ + 0.5), {
			w = 14, d = 7, h = e.h, a = e.a, b = e.b, body = CREAM, signText = e.text, sign = NAVY, signH = 2.4,
		})
	end

	-- fountain square on the left, benches round it
	local square = V3(PX0 + 22, GROUND, 6.5)
	B.fountain(model, square)
	local props = newModel(model, "Props")
	B.bench(props, square + V3(-10.5, 0, 0), PI / 2, nil)
	B.bench(props, square + V3(0, 0, 10.5), PI, nil)
	-- low planters beside the walkway. (Phase 14: the benches that stood in the grass of the launch
	-- strip, in the gaps between the launch pads, are gone: the owner does not want them there.)
	for _, x in ipairs(xs) do
		B.planter(props, V3(x, GROUND, zBack + 6), rng, CREAM, x > -30 and x < 80)
	end
	B.planter(props, V3(PX0 + 5, GROUND, 14), rng, CREAM, true)
	B.planter(props, V3(PX0 + 5, GROUND, 46), rng, CREAM, false)
	B.planter(props, V3(PX1 - 5, GROUND, 14), rng, CREAM, true)
	B.planter(props, V3(PX1 - 5, GROUND, 46), rng, CREAM, false)
	-- crates, barrels
	B.crate(props, V3(PX0 + 6, GROUND, 40), 2.6, 0.2)
	B.crate(props, V3(PX0 + 6.4, GROUND + 2.6, 40.3), 1.9, 0.8, WOOD_LIGHT)
	B.barrel(props, V3(PX0 + 9.5, GROUND, 41), nil)
	B.crate(props, V3(PX1 - 6, GROUND, 20), 2.6, 0.5)
	B.barrel(props, V3(PX1 - 9, GROUND, 19.5), NAVY)
	B.barrel(props, V3(PX1 - 6.4, GROUND, 17), nil)
	B.crate(props, V3(SX1 + 6, GROUND, -8), 3, 0.3)
	B.crate(props, V3(SX1 + 6.3, GROUND + 3, -7.6), 2, 1.0, WOOD_LIGHT)
	B.barrel(props, V3(SX1 + 9.5, GROUND, -10.5), ORANGE)
	B.crate(props, V3(-16, GROUND, backZ - 3), 2.4, 0.4)
	B.barrel(props, V3(16.5, GROUND, backZ - 2.5), nil)
	-- signposts
	B.signpost(props, V3(PAD_HX + 4, GROUND, 11), 0.25, {
		{ text = "LAUNCH STRIP", color = STRIP_A, textColor = WHITE, turn = 0 },
		{ text = "SELL", color = ORANGE, textColor = WHITE, side = -1.6 },
		{ text = "INDEX", color = TEAL, textColor = WHITE, turn = 0.3 },
	})
	B.signpost(props, V3(SX0 - 8, GROUND, -4), -0.5, {
		{ text = "OPEN OCEAN", color = SKY, textColor = WHITE },
		{ text = "UPGRADES", color = PURPLE, textColor = WHITE, side = -1.6 },
	})
	-- lookout flags at both ends of the strip
	B.flag(props, V3(SX0 - 4, GROUND, STRIP_Z0 + 2.5), 16, ORANGE, PI / 2, WHITE)
	B.flag(props, V3(SX1 + 4, GROUND, STRIP_Z0 + 2.5), 16, ORANGE, PI / 2, WHITE)
	return model
end)

----------------------------------------------------------------------------------------
-- Beach: palms, rocks, umbrellas, jetty, lifeguard tower on the sand skirt
----------------------------------------------------------------------------------------
function B.umbrella(parent, pos, color, color2, rng)
	local tilt = ANG((rng:NextNumber() - 0.5) * 0.3, 0, (rng:NextNumber() - 0.5) * 0.3)
	local cf = CF(pos) * tilt
	noShadow(block(parent, "UmbrellaPole", V3(0.3, 7, 0.3), cf * CF(0, 3.5, 0), WHITE))
	mk(parent, "UmbrellaTop", "Cylinder", V3(0.5, 8.4, 8.4), cf * CF(0, 6.8, 0) * AXIS_Y, color)
	noShadow(mk(parent, "UmbrellaMid", "Cylinder", V3(0.5, 5.2, 5.2), cf * CF(0, 7.2, 0) * AXIS_Y, color2))
	noShadow(mk(parent, "UmbrellaCap", "Cylinder", V3(0.5, 2.2, 2.2), cf * CF(0, 7.6, 0) * AXIS_Y, color))
	noShadow(block(parent, "Towel", V3(3, 0.12, 6), CF(pos + V3(3.4, 0.15, 0.6)) * ANG(0, rng:NextNumber() * 3, 0), color2))
end

section("Beach", function()
	local model = newModel(nil, "Beach")
	local rng = Random.new(31)

	-- palms scattered on the dry sand (left, back and right sides)
	local palms = newModel(model, "Palms")
	local placed = 0
	local tries = 0
	while placed < 10 and tries < 200 do
		tries = tries + 1
		local side = rng:NextInteger(1, 3)
		local d = 6 + rng:NextNumber() * 14
		local x, z
		if side == 1 then
			x, z = PX0 - d, rng:NextNumber() * (PZ1 - 14) + 14
		elseif side == 2 then
			x, z = PX0 + rng:NextNumber() * (PX1 - PX0), PZ1 + d + 2
		else
			x, z = PX1 + d, rng:NextNumber() * (PZ1 - 16) + 16
		end
		local h = groundHeight(x, z)
		if h > -0.8 and not (x < PX0 and math.abs(z - JETTY_Z) < 7) then
			B.palm(palms, V3(x, h, z), 13 + rng:NextNumber() * 8, 2 + rng:NextNumber() * 4, rng:NextNumber() * 6.28, rng, 2)
			placed = placed + 1
		end
	end

	-- rock breakwaters at the two front corners and a few shoreline clusters
	local rocks = newModel(model, "Rocks")
	B.rocks(rocks, V3(PX0 - 5, -1.2, STRIP_Z0 + 7), 7, rng, 5)
	B.rocks(rocks, V3(PX0 - 12, -1.6, STRIP_Z0 + 16), 5, rng, 3)
	B.rocks(rocks, V3(PX1 + 6, -1.2, STRIP_Z0 + 14), 6, rng, 5)
	B.rocks(rocks, V3(PX1 + 13, -1.6, STRIP_Z0 + 23), 5, rng, 3)
	B.rocks(rocks, V3(PX0 - 34, -1.4, 34), 4.5, rng, 3)
	B.rocks(rocks, V3(PX1 + 36, -1.4, 60), 5, rng, 4)
	B.rocks(rocks, V3(30, -1.4, PZ1 + 44), 5, rng, 4)
	B.rocks(rocks, V3(-60, -1.4, PZ1 + 38), 4, rng, 3)
	-- the front-left breakwater stands in deep water now: a rock foot that fades into the blue
	noShadow(block(rocks, "RockRoot", V3(11, 26, 10), CF(PX0 - 5, -15, STRIP_Z0 + 7) * ANG(0, 0.4, 0), ABYSS, MAT.Slate))

	-- umbrellas and towels
	local stuff = newModel(model, "BeachStuff")
	local spots = {
		{ PX1 + 12, 34, RED, WHITE }, { PX1 + 15, 60, YELLOW, SKY }, { 44, PZ1 + 13, TEAL, WHITE },
		{ -34, PZ1 + 15, PINK, YELLOW }, { PX0 - 13, 30, ORANGE, WHITE },
	}
	for _, s in ipairs(spots) do
		B.umbrella(stuff, V3(s[1], groundHeight(s[1], s[2]), s[2]), s[3], s[4], rng)
	end
	-- surfboards stuck in the sand behind the surf shop
	for i = 1, 3 do
		local x = -38 + i * 3.2
		local z = PZ1 + 6
		block(stuff, "Surfboard", V3(1.9, 7, 0.4), CF(x, groundHeight(x, z) + 2.8, z) * ANG(0.12 * (i - 2), 0.3 * i, 0), BUNTING[i + 1])
	end

	-- lifeguard tower on the right beach
	local tower = newModel(model, "LifeguardTower")
	local tx, tz = PX1 + 18, 46
	local ty = groundHeight(tx, tz)
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			segment(tower, "Leg", V3(tx + sx * 3.4, ty - 1, tz + sz * 3.4), V3(tx + sx * 2.6, ty + 6, tz + sz * 2.6), 0.6, WHITE)
		end
	end
	block(tower, "Platform", V3(7.6, 0.5, 7.6), CF(tx, ty + 6.2, tz), WOOD_LIGHT, MAT.Wood, true)
	block(tower, "Hut", V3(5.4, 4.2, 4.6), CF(tx, ty + 8.5, tz + 1.2), RED)
	noShadow(block(tower, "HutBand", V3(5.5, 1.0, 4.7), CF(tx, ty + 8.9, tz + 1.2), WHITE))
	wedge(tower, "Roof", V3(6.4, 1.6, 6.6), CF(tx, ty + 11.4, tz + 0.6), WHITE)
	board(tower, "Ramp", V3(tx, ty + 6.2, tz - 3.8), V3(tx, ty - 0.4, tz - 12), 3, 0.4, WOOD_LIGHT, MAT.Wood, true)
	B.flag(tower, V3(tx + 3.2, ty + 6.4, tz + 3.2), 9, RED, 0, YELLOW)

	-- jetty on the left beach with a place to tie up
	local jetty = newModel(model, "Jetty")
	local jx0, jx1 = PX0 - 56, PX0
	block(jetty, "Deck", V3(jx1 - jx0, 0.6, 5.4), CF((jx0 + jx1) * 0.5, GROUND - 0.3, JETTY_Z), WOOD, MAT.WoodPlanks, true)
	block(jetty, "Head", V3(10, 0.6, 12), CF(jx0 - 5, GROUND - 0.3, JETTY_Z), WOOD_LIGHT, MAT.WoodPlanks, true)
	local px = jx0 - 9
	while px < jx1 - 4 do
		for sz = -1, 1, 2 do
			local off = (px < jx0) and 5.6 or 2.9
			cylY(jetty, "Piling", 1.1, 34, V3(px, -15.9, JETTY_Z + sz * off), WOOD_DARK, MAT.Wood) -- long: the sand falls away steeply under the head
			if groundHeight(px, JETTY_Z + sz * off) < WATER_Y - 0.3 then
				B.foamRing(jetty, px, JETTY_Z + sz * off, 2.7)
			end
		end
		px = px + 9.5
	end
	B.crate(jetty, V3(jx0 - 7, GROUND, JETTY_Z - 4), 2.2, 0.4)
	B.barrel(jetty, V3(jx0 - 7.5, GROUND, JETTY_Z + 4), nil)
	B.lamp(jetty, V3(jx0 - 1, GROUND, JETTY_Z - 4.6), 7)
	return model
end)

----------------------------------------------------------------------------------------
-- Seabed: intentionally empty. The old shelf dressing (rocks, coral, seaweed) is gone: the sea
-- must read as bottomless from every viewpoint. The section stays so rebuilds by name keep working.
----------------------------------------------------------------------------------------
section("Seabed", function()
	return newModel(nil, "Seabed")
end)

----------------------------------------------------------------------------------------
-- Scenery: islets, sea stacks, the lighthouse, far islands, the backdrop island behind the plaza.
-- Nothing above water inside the launch cone (X -60..150, Z < -15) nearer than Z = -600.
----------------------------------------------------------------------------------------
function B.lighthouse(parent, base)
	local m = newModel(parent, "Lighthouse")
	cylY(m, "Foundation", 17, 3, base + V3(0, 1.5, 0), ROCK_WARM, MAT.Slate)
	local y = base.Y + 3
	local dia = 12.5
	for i = 1, 5 do
		cylY(m, "Tower", dia, 9, V3(base.X, y + 4.5, base.Z), (i % 2 == 1) and RED or WHITE)
		y = y + 9
		dia = dia - 1.0
	end
	cylY(m, "Gallery", 12, 0.9, V3(base.X, y + 0.45, base.Z), NAVY)
	local lantern = noShadow(cylY(m, "Lantern", 6, 5, V3(base.X, y + 3.4, base.Z), GLOW, MAT.Neon))
	lantern:SetAttribute("Ambient", "lamp")
	glow(lantern, GLOW, 2, 40)
	cylY(m, "Roof", 8.4, 1, V3(base.X, y + 6.4, base.Z), RED)
	ball(m, "Dome", 6.4, V3(base.X, y + 6.6, base.Z), RED)
	cylY(m, "Spike", 0.5, 3.4, V3(base.X, y + 10.8, base.Z), NAVY)
	block(m, "Door", V3(2.8, 4.6, 0.8), CF(base.X + 4.2, base.Y + 5.3, base.Z + 4.2) * ANG(0, PI / 4, 0), NAVY)
	-- keeper's hut
	local hut = CF(base + V3(13, 0, 6)) * ANG(0, 0.5, 0)
	block(m, "HutBase", V3(10, 4, 9), hut * CF(0, -1.8, 0), ROCK_WARM, MAT.Slate)
	block(m, "Hut", V3(9, 6, 8), hut * CF(0, 3, 0), WHITE)
	wedge(m, "HutRoof", V3(9.8, 3, 4.6), hut * CF(0, 7.5, -2.3), RED)
	wedge(m, "HutRoof", V3(9.8, 3, 4.6), hut * CF(0, 7.5, 2.3) * ANG(0, PI, 0), RED)
	return m
end

-- a stack of chunky boulders rising out of the sea
function B.seaStack(parent, pos, height, girth, rng, grass)
	local tones = { ROCK, ROCK_DARK, ROCK_WARM }
	local n = math.max(3, math.floor(height / 9))
	local h = (height + 7) / n * 1.12
	local y = -7
	local w = girth
	-- a dark foot under the waterline, so the stack never shows a floating underside (the colour of
	-- the deep: grey rock shone through the water as a pale slab)
	noShadow(block(parent, "StackRoot", V3(girth * 1.05, 30, girth), CF(pos.X, -20, pos.Z) * ANG(0, rng:NextNumber() * 6, 0), ABYSS, MAT.Slate))
	for i = 1, n do
		local t = (i - 1) / n
		w = girth * lerp(1, 0.5, t) * (0.9 + rng:NextNumber() * 0.25)
		local cf = CF(pos.X + (rng:NextNumber() - 0.5) * girth * 0.25, y + h * 0.5, pos.Z + (rng:NextNumber() - 0.5) * girth * 0.25)
			* ANG((rng:NextNumber() - 0.5) * 0.14, rng:NextNumber() * 6, (rng:NextNumber() - 0.5) * 0.14)
		noShadow(block(parent, "Stack", V3(w, h, w * (0.8 + rng:NextNumber() * 0.3)), cf, tones[(i + rng:NextInteger(0, 1)) % 3 + 1], MAT.Slate))
		y = y + h * 0.88
	end
	if grass then
		noShadow(block(parent, "StackGrass", V3(w * 0.95, 1.4, w * 0.9), CF(pos.X, y + 0.4, pos.Z) * ANG(0, rng:NextNumber() * 6, 0), HILL))
	end
	-- foam ring at the waterline
	local foam = noShadow(cylY(parent, "Foam", girth * 1.5, 0.12, V3(pos.X, WATER_Y + 0.1, pos.Z), WHITE))
	foam.Transparency = 0.45
	foam:SetAttribute("Ambient", "foam")
	foam:SetAttribute("Phase", pos.X * 0.1)
end

-- a chunky terrace: a cliff block with a turf cap (the far islands and the backdrop are built of these)
function B.mesa(parent, pos, w, h, d, yaw, tone)
	local cf = CF(pos.X, pos.Y + h * 0.5, pos.Z) * ANG(0, yaw, 0)
	local cap = math.max(1.6, h * 0.14)
	noShadow(block(parent, "Cliff", V3(w, h, d), cf, tone or CLIFF, MAT.Slate))
	noShadow(block(parent, "Turf", V3(w + 1.5, cap, d + 1.5), cf * CF(0, h * 0.5 + cap * 0.5 - 0.3, 0), (tone == ROCK_WARM) and HILL_B or HILL))
	return pos.Y + h + cap - 0.3
end

-- distant island made of parts: a sand disc, stepped green terraces, a few palms on top
function B.farIsle(parent, pos, r, palms, rng, topFree)
	noShadow(cylY(parent, "IsleSand", r * 2, 3, V3(pos.X, WATER_Y + 0.2, pos.Z), SAND))
	local yaw = rng:NextNumber() * 3
	local c = V3(pos.X + (rng:NextNumber() - 0.5) * r * 0.3, WATER_Y, pos.Z + (rng:NextNumber() - 0.5) * r * 0.2)
	local h1 = r * (0.16 + rng:NextNumber() * 0.08)
	local y1 = B.mesa(parent, c, r * 1.25, h1, r * 0.95, yaw, CLIFF)
	local c2 = V3(c.X + (rng:NextNumber() - 0.5) * r * 0.5, y1 - 0.6, c.Z + (rng:NextNumber() - 0.5) * r * 0.3)
	local y2 = B.mesa(parent, c2, r * 0.72, r * (0.14 + rng:NextNumber() * 0.1), r * 0.6, yaw + 0.5, ROCK_WARM)
	local c3 = V3(c2.X + (rng:NextNumber() - 0.5) * r * 0.25, y2 - 0.6, c2.Z + (rng:NextNumber() - 0.5) * r * 0.2)
	local y3 = B.mesa(parent, c3, r * 0.36, r * (0.12 + rng:NextNumber() * 0.12), r * 0.32, yaw - 0.4, CLIFF)
	for i = 1, palms do
		local a = rng:NextNumber() * 6.28
		local onTop = (i == 1) and not topFree
		local p = onTop and V3(c3.X, y3 - 0.5, c3.Z) or V3(pos.X + math.cos(a) * r * 0.86, WATER_Y + 1.4, pos.Z + math.sin(a) * r * 0.86)
		B.palm(parent, p, r * (0.3 + rng:NextNumber() * 0.12), r * 0.07, a, rng, 0)
	end
	return y3
end

-- stepped thatch roof (straw-coloured grass material), cf = centre of the eaves
function B.thatch(parent, cf, w, d, h)
	local n = 4
	for i = 1, n do
		local t = (i - 1) / n
		block(parent, "Thatch", V3(w * (1 - t * 0.8), h / n + 0.2, d * (1 - t * 0.8)), cf * CF(0, (i - 0.5) * h / n, 0), (i % 2 == 1) and STRAW or STRAW_B, MAT.Grass)
	end
	noShadow(block(parent, "ThatchKnot", V3(1.6, 1.3, 1.6), cf * CF(0, h + 0.5, 0), WOOD_DARK, MAT.Wood))
end

-- thatched hut on stilts with a little jetty and a moored rowboat. cf = centre of the hut floor
-- (its top), front (door and jetty) toward cf.LookVector.
function B.stiltHut(parent, cf)
	local m = newModel(parent, "StiltHut")
	local w, d, wallH = 13, 11, 6
	local floorY = cf.Position.Y
	local function at(x, y, z)
		return cf * CF(x, y, z)
	end
	for sx = -1, 1, 2 do
		for sz = -1, 1 do
			local p = at(sx * (w * 0.5 + 0.4), 0, sz * (d * 0.5 + 0.4)).Position
			local g = groundHeight(p.X, p.Z)
			local foot = math.max(g, -12) - 1.5
			cylY(m, "Stilt", 1.0, floorY - foot, V3(p.X, (floorY + foot) * 0.5, p.Z), WOOD_DARK, MAT.Wood)
			if g < WATER_Y - 0.2 then
				B.foamRing(m, p.X, p.Z, 2.8)
			end
		end
	end
	block(m, "Platform", V3(w + 3.4, 0.6, d + 3.4), at(0, -0.3, 0), WOOD, MAT.WoodPlanks, true)
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			block(m, "Post", V3(0.8, wallH + 0.4, 0.8), at(sx * (w * 0.5 - 0.4), wallH * 0.5 + 0.2, sz * (d * 0.5 - 0.4)), WOOD_DARK, MAT.Wood)
		end
		-- side walls with an open window band
		block(m, "Wall", V3(0.5, 2.6, d - 1.4), at(sx * (w * 0.5 - 0.4), 1.3, 0), WOOD_LIGHT, MAT.WoodPlanks)
		noShadow(block(m, "Wall", V3(0.5, 1.2, d - 1.4), at(sx * (w * 0.5 - 0.4), wallH - 0.6, 0), WOOD_LIGHT, MAT.WoodPlanks))
		-- front panels either side of the door
		block(m, "Wall", V3((w - 5.4) * 0.5, wallH, 0.5), at(sx * (2.7 + (w - 5.4) * 0.25), wallH * 0.5, -d * 0.5 + 0.4), WOOD_LIGHT, MAT.WoodPlanks)
		-- railing on the deck
		noShadow(block(m, "RailPost", V3(0.45, 2.6, 0.45), at(sx * (w * 0.5 + 1.3), 1.3, -d * 0.5 - 1.3), WOOD_DARK, MAT.Wood))
		noShadow(board(m, "Rail", at(sx * (w * 0.5 + 1.3), 2.4, -d * 0.5 - 1.3).Position, at(sx * (w * 0.5 + 1.3), 2.4, d * 0.5 + 1.3).Position, 0.3, 0.3, WOOD_DARK, MAT.Wood))
		noShadow(board(m, "Rail", at(sx * (w * 0.5 + 1.3), 2.4, -d * 0.5 - 1.3).Position, at(sx * 2.4, 2.4, -d * 0.5 - 1.3).Position, 0.3, 0.3, WOOD_DARK, MAT.Wood))
	end
	block(m, "Wall", V3(w - 1.4, wallH, 0.5), at(0, wallH * 0.5, d * 0.5 - 0.4), WOOD_LIGHT, MAT.WoodPlanks)
	noShadow(block(m, "Lintel", V3(5.4, 1.3, 0.5), at(0, wallH - 0.65, -d * 0.5 + 0.4), WOOD_LIGHT, MAT.WoodPlanks))
	noShadow(block(m, "Curtain", V3(2.3, 4.5, 0.2), at(-1.3, 2.4, -d * 0.5 + 0.4), TEAL))
	noShadow(block(m, "WindowBox", V3(0.8, 0.7, 4), at(w * 0.5 + 0.2, 2.5, 0), RED))
	noShadow(ball(m, "Flower", 0.9, at(w * 0.5 + 0.2, 3.2, -1).Position, YELLOW))
	noShadow(ball(m, "Flower", 0.9, at(w * 0.5 + 0.2, 3.2, 1).Position, PINK))
	B.thatch(m, at(0, wallH + 0.2, 0), w + 5.5, d + 5.5, 6.2)
	local lantern = noShadow(block(m, "Lantern", V3(0.9, 1.1, 0.9), at(2.2, wallH - 1.6, -d * 0.5 - 0.6), rgb(255, 206, 110), MAT.Neon))
	lantern:SetAttribute("Ambient", "lamp")
	glow(lantern, GLOW, 1.1, 18)
	-- a plank ramp from the sand up to the deck on the landward side
	local rampFoot = at(0, 0, d * 0.5 + 9).Position
	board(m, "Ramp", at(0, -0.25, d * 0.5 + 1.6).Position, V3(rampFoot.X, groundHeight(rampFoot.X, rampFoot.Z) - 0.15, rampFoot.Z), 3.6, 0.5, WOOD, MAT.WoodPlanks, true)
	-- steps down to the jetty, the jetty, its pilings and a boat
	local deckY = (WATER_Y + 1.9) - floorY -- jetty top, relative to the floor
	local z0 = -d * 0.5 - 1.7
	board(m, "Steps", at(0, -0.25, z0).Position, at(0, deckY - 0.25, z0 - 6).Position, 4.4, 0.5, WOOD, MAT.WoodPlanks, true)
	local jl = 22
	block(m, "Jetty", V3(4.4, 0.5, jl), at(0, deckY - 0.25, z0 - 6 - jl * 0.5), WOOD, MAT.WoodPlanks, true)
	block(m, "JettyHead", V3(9, 0.5, 7), at(0, deckY - 0.25, z0 - 6 - jl - 3.5), WOOD_LIGHT, MAT.WoodPlanks, true)
	for k = 0, 3 do
		for sx = -1, 1, 2 do
			local off = (k == 3) and 4.2 or 2.3
			local p = at(sx * off, 0, z0 - 8 - k * 7.6).Position
			cylY(m, "Piling", 1.0, 15, V3(p.X, WATER_Y + 3 - 7.5, p.Z), WOOD_DARK, MAT.Wood)
			if sx == 1 or k == 3 then
				B.foamRing(m, p.X, p.Z, 2.6)
			end
		end
	end
	local headPos = at(0, 0, z0 - 6 - jl - 3.5).Position
	B.lamp(m, V3(headPos.X, WATER_Y + 1.9, headPos.Z) + cf.RightVector * 3.4, 6)
	B.crate(m, V3(headPos.X, WATER_Y + 1.9, headPos.Z) - cf.RightVector * 3 + cf.LookVector * 1.5, 1.9, 0.5)
	local boatAt = at(-7.4, 0, z0 - 6 - jl + 2).Position
	local _, yaw = cf:ToOrientation()
	B.rowboat(m, boatAt, yaw, ORANGE)
	noShadow(segment(m, "Mooring", V3(boatAt.X, WATER_Y + 0.9, boatAt.Z) + cf.RightVector * 1.8, at(-2.3, deckY + 0.4, z0 - 6 - jl + 2).Position, 0.16, CREAM))
	return m
end

-- hammock slung between two points (ropes at both ends, striped cloth sagging in between)
function B.hammock(parent, a, b, c1, c2)
	local m = newModel(parent, "Hammock")
	local n = 5
	local sag = (b - a).Magnitude * 0.2
	local function pt(t)
		return a:Lerp(b, t) - V3(0, math.sin(t * PI) * sag, 0)
	end
	local t0, t1 = 0.14, 0.86
	segment(m, "Rope", a, pt(t0), 0.18, CREAM)
	segment(m, "Rope", pt(t1), b, 0.18, CREAM)
	for i = 1, n do
		local ta = t0 + (t1 - t0) * (i - 1) / n
		local tb = t0 + (t1 - t0) * i / n
		local w = 2.2 + 1.5 * math.sin((ta + tb) * 0.5 * PI)
		noShadow(board(m, "Cloth", pt(ta), pt(tb) + (pt(tb) - pt(ta)).Unit * 0.1, w, 0.18, (i % 2 == 1) and c1 or c2))
	end
	noShadow(block(m, "Pillow", V3(1.9, 0.5, 1.2), aimCF(pt(0.24), pt(0.3)) * CF(0, 0.35, 0), WHITE))
	return m
end

-- camp fire: a ring of stones, crossed logs, chunky neon flames and a flickering light
function B.campfire(parent, pos, rng)
	local m = newModel(parent, "Campfire")
	local tones = { ROCK, ROCK_DARK, ROCK_WARM }
	for i = 1, 6 do
		local a = i / 6 * 2 * PI + rng:NextNumber() * 0.3
		noShadow(block(m, "Stone", V3(1.2, 0.8, 1.0), CF(pos + V3(math.cos(a) * 2.1, 0.25, math.sin(a) * 2.1)) * ANG(0, -a + rng:NextNumber(), 0), tones[i % 3 + 1], MAT.Slate))
	end
	for i = 1, 3 do
		local a = i * 2.1
		local dir = V3(math.cos(a), 0, math.sin(a))
		noShadow(segment(m, "Log", pos + dir * 1.5 + V3(0, 0.35, 0), pos - dir * 0.9 + V3(0, 1.0, 0), 0.6, WOOD_DARK, MAT.Wood))
	end
	local flame = noShadow(block(m, "Flame", V3(1.5, 1.4, 1.5), CF(pos + V3(0, 1.3, 0)) * ANG(0, 0.6, 0), rgb(255, 96, 32), MAT.Neon))
	noShadow(block(m, "Flame", V3(1.0, 1.3, 1.0), CF(pos + V3(0.1, 2.3, 0.05)) * ANG(0.1, 1.1, 0.1), rgb(255, 170, 40), MAT.Neon))
	noShadow(block(m, "Flame", V3(0.55, 0.9, 0.55), CF(pos + V3(0.15, 3.2, 0.1)) * ANG(0.2, 0.3, 0.15), YELLOW, MAT.Neon))
	flame:SetAttribute("Ambient", "lamp")
	glow(flame, rgb(255, 170, 80), 2.2, 22)
	-- two log seats
	for sx = -1, 1, 2 do
		noShadow(cylX(m, "LogSeat", 1.3, 4.2, pos + V3(sx * 0.6, 0.55, 4.6 * sx), TRUNK, MAT.Wood))
	end
	return m
end

-- tiki torch: bamboo pole, bowl, flame, flickering light
function B.tiki(parent, pos, height)
	cylY(parent, "TikiPole", 0.4, height, pos + V3(0, height * 0.5 - 0.6, 0), WOOD_LIGHT, MAT.Wood)
	noShadow(block(parent, "TikiBowl", V3(1.0, 0.7, 1.0), CF(pos + V3(0, height - 0.4, 0)), WOOD_DARK, MAT.Wood))
	local flame = noShadow(ball(parent, "TikiFlame", 0.9, pos + V3(0, height + 0.35, 0), ORANGE, MAT.Neon))
	flame:SetAttribute("Ambient", "lamp")
	glow(flame, rgb(255, 180, 90), 1.4, 16)
end

-- sun-bleached driftwood: a trunk lying on the sand with two snapped branches
function B.driftwood(parent, pos, yaw, len)
	local dir = V3(math.cos(yaw), 0, math.sin(yaw))
	local sideDir = V3(-dir.Z, 0, dir.X)
	local a, b = pos - dir * len * 0.5 + V3(0, 0.5, 0), pos + dir * len * 0.5 + V3(0, 0.9, 0)
	noShadow(segment(parent, "Driftwood", a, b, 1.0, DRIFT, MAT.Wood))
	noShadow(segment(parent, "Driftwood", pos + dir * len * 0.15 + V3(0, 0.7, 0), pos + dir * len * 0.4 + sideDir * 1.8 + V3(0, 2.3, 0), 0.5, DRIFT, MAT.Wood))
	noShadow(segment(parent, "Driftwood", pos - dir * len * 0.2 + V3(0, 0.6, 0), pos - dir * len * 0.3 - sideDir * 1.5 + V3(0, 1.6, 0), 0.45, DRIFT, MAT.Wood))
end

-- the far landmark: a giant golden trident standing on a rock, read as a silhouette on the horizon
function B.trident(parent, base, h)
	local m = newModel(parent, "Trident")
	local t = h * 0.07 -- shaft thickness
	local headY = base.Y + h * 0.6
	noShadow(block(m, "Shaft", V3(t, h * 0.62, t), CF(base.X, base.Y + h * 0.31, base.Z), GOLD, MAT.Metal))
	noShadow(block(m, "Collar", V3(t * 2.1, t * 0.9, t * 1.6), CF(base.X, headY - t * 1.2, base.Z), BRASS, MAT.Metal))
	noShadow(block(m, "Cross", V3(h * 0.42, t * 1.1, t * 1.1), CF(base.X, headY, base.Z), GOLD, MAT.Metal))
	noShadow(block(m, "Prong", V3(t, h * 0.4, t), CF(base.X, headY + h * 0.2, base.Z), GOLD, MAT.Metal))
	noShadow(block(m, "Tip", V3(t * 1.9, t * 1.9, t * 0.9), CF(base.X, headY + h * 0.4, base.Z) * ANG(0, 0, PI / 4), GOLD, MAT.Metal))
	for sx = -1, 1, 2 do
		local x = base.X + sx * h * 0.2
		noShadow(block(m, "Prong", V3(t, h * 0.27, t), CF(x, headY + h * 0.13, base.Z), GOLD, MAT.Metal))
		noShadow(block(m, "Tip", V3(t * 1.7, t * 1.7, t * 0.9), CF(x, headY + h * 0.27, base.Z) * ANG(0, 0, PI / 4), GOLD, MAT.Metal))
	end
	local gem = noShadow(ball(m, "Gem", t * 1.7, V3(base.X, headY, base.Z - t * 0.4), AQUA, MAT.Neon))
	gem:SetAttribute("Ambient", "lamp")
	glow(gem, AQUA, 3, 60)
	return m
end

function B.ferris(parent, hubPos, radius)
	local m = newModel(parent, "FerrisWheel")
	m:SetAttribute("Ambient", "wheel")
	m:SetAttribute("Pivot", hubPos)
	m:SetAttribute("Axis", V3(0, 0, 1))
	m:SetAttribute("Rate", 0.1)
	for sz = -1, 1, 2 do
		for sx = -1, 1, 2 do
			segment(m, "Support", V3(hubPos.X + sx * radius * 0.5, 0, hubPos.Z + sz * 6), hubPos + V3(0, 0, sz * 4), 2.6, WHITE)
		end
	end
	noShadow(cylZ(m, "Axle", 4, 10, hubPos, NAVY))
	local rotor = newModel(m, "Rotor")
	local n = 16
	for i = 1, n do
		local a0, a1 = (i - 1) / n * 2 * PI, i / n * 2 * PI
		segment(rotor, "Rim", hubPos + V3(math.cos(a0), math.sin(a0), 0) * radius, hubPos + V3(math.cos(a1), math.sin(a1), 0) * radius, 2.2, (i % 2 == 0) and RED or WHITE)
	end
	for i = 1, 8 do
		local a = (i - 1) / 8 * 2 * PI
		segment(rotor, "Spoke", hubPos, hubPos + V3(math.cos(a), math.sin(a), 0) * radius, 1.1, STEEL)
	end
	noShadow(cylZ(rotor, "Hub", 10, 3.4, hubPos, YELLOW))
	local cars = newFolder(m, "Cars")
	for i = 1, 8 do
		local a = (i - 1) / 8 * 2 * PI
		local hang = hubPos + V3(math.cos(a), math.sin(a), 0) * radius
		local car = newModel(cars, "Car")
		car:SetAttribute("Hang", hang)
		noShadow(block(car, "Cabin", V3(8, 6, 6), CF(hang - V3(0, 5, 0)), BUNTING[i % #BUNTING + 1]))
		noShadow(block(car, "Roof", V3(9.2, 0.9, 7), CF(hang - V3(0, 1.6, 0)), WHITE))
		noShadow(cylZ(car, "Pin", 1.2, 7.4, hang, NAVY))
	end
	return m
end

-- far scenery tables (also encoded on Workspace.Hub for the client, see HubBuilder.build)
-- sea stacks: x, z, height, girth, grass
B.stacks = {
	{ -124, -100, 26, 13, true }, { -146, -124, 15, 9, false }, { 196, -66, 22, 12, true }, { 222, -94, 13, 8, false },
	{ -370, -400, 62, 34, true }, { -424, -446, 38, 22, false }, { 455, -385, 54, 30, true }, { 500, -350, 30, 18, false },
	{ -560, -170, 44, 26, true }, { 640, -150, 40, 26, true },
}
-- far islands: x, z, radius, palms. The ones ahead of the launch strip are beyond Z = -600.
B.farIsles = {
	{ -320, -780, 70, 1 }, { 70, -1010, 90, 1 }, { 430, -840, 80, 2 }, { -760, -520, 80, 1 }, { 800, -460, 90, 2 },
	{ -540, 300, 90, 1 }, { 620, 270, 100, 2 },
}
B.backdrop = { x = 40, z = 480, r = 210 }

section("Scenery", function()
	local model = newModel(nil, "Scenery")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local rng = Random.new(909)
	local function isle(name)
		for _, it in ipairs(ISLES) do
			if it.name == name then
				return it
			end
		end
		return ISLES[1]
	end
	local function ground(x, z)
		return V3(x, groundHeight(x, z), z)
	end
	-- a point on an islet: bearing `a` (radians), `f` = fraction of its radius
	local function on(it, a, f)
		return ground(it.x + math.cos(a) * it.r * f, it.z + math.sin(a) * it.r * f)
	end
	-- bearing from an islet toward the plaza (the side the players look at)
	local function facing(it)
		return math.atan2(20 - it.z, 14 - it.x)
	end
	-- a soft foam ring where the islet meets the water
	local function shoreline(m, it)
		B.foamRing(m, it.x, it.z, it.r * 1.84, it.x * 0.01).Transparency = 0.6
	end
	local function palmAt(m, it, a, f, height, lean)
		return B.palm(m, on(it, a, f), height, lean, a + (rng:NextNumber() - 0.5) * 2, rng, 1)
	end

	-- lighthouse island (left of the launch cone, in frame from every launch pad)
	local li = isle("Lighthouse")
	local lightIsle = newModel(model, "LighthouseIsle")
	local lf = facing(li)
	B.lighthouse(lightIsle, V3(li.x - 3, groundHeight(li.x - 3, li.z - 3) - 0.8, li.z - 3))
	B.rocks(lightIsle, on(li, lf + 2.2, 0.72), 7, rng, 4)
	B.rocks(lightIsle, on(li, lf - 1.9, 0.8), 6, rng, 3)
	B.rocks(lightIsle, on(li, lf + 3.6, 0.9), 5, rng, 3)
	palmAt(lightIsle, li, lf + 0.5, 0.62, 17, 4)
	palmAt(lightIsle, li, lf - 0.35, 0.7, 14, 3)
	palmAt(lightIsle, li, lf - 1.2, 0.6, 19, 5)
	B.driftwood(lightIsle, on(li, lf + 0.05, 0.84), lf + 1.3, 7)
	shoreline(lightIsle, li)

	-- hut island (right of the cone): thatched hut on stilts, jetty, palms, camp fire, torches
	local hi = isle("Hut")
	local hutIsle = newModel(model, "HutIsle")
	local hf = facing(hi)
	local hdir = V3(math.cos(hf), 0, math.sin(hf))
	local hutPos = V3(hi.x, WATER_Y + 5.2, hi.z) + hdir * (hi.r * 0.66)
	B.stiltHut(hutIsle, CFrame.lookAt(hutPos, hutPos + hdir))
	palmAt(hutIsle, hi, hf + 1.15, 0.6, 18, 5)
	palmAt(hutIsle, hi, hf - 1.2, 0.56, 15, 4)
	palmAt(hutIsle, hi, hf + 2.5, 0.5, 20, 4)
	palmAt(hutIsle, hi, hf - 2.4, 0.66, 13, 3)
	B.rocks(hutIsle, on(hi, hf + 1.9, 0.86), 6, rng, 4)
	B.rocks(hutIsle, on(hi, hf - 2.9, 0.9), 5, rng, 3)
	B.campfire(hutIsle, on(hi, hf - 0.75, 0.62), rng)
	B.tiki(hutIsle, on(hi, hf + 0.52, 0.78), 6)
	B.tiki(hutIsle, on(hi, hf - 0.42, 0.8), 6)
	B.driftwood(hutIsle, on(hi, hf + 1.45, 0.82), hf + 2.6, 8)
	shoreline(hutIsle, hi)

	-- picnic island (left of the plaza): umbrellas, towels, a beach ball, torches
	local pc = isle("Picnic")
	local picnic = newModel(model, "PicnicIsle")
	local pf = facing(pc)
	B.umbrella(picnic, on(pc, pf + 0.3, 0.5), RED, WHITE, rng)
	B.umbrella(picnic, on(pc, pf - 0.9, 0.55), TEAL, YELLOW, rng)
	noShadow(ball(picnic, "BeachBall", 2.2, on(pc, pf - 0.2, 0.7) + V3(0, 1.0, 0), PINK))
	palmAt(picnic, pc, pf + 2.0, 0.45, 16, 4)
	palmAt(picnic, pc, pf + 3.3, 0.5, 13, 3)
	palmAt(picnic, pc, pf - 2.2, 0.55, 18, 5)
	B.rocks(picnic, on(pc, pf + 2.7, 0.92), 5, rng, 3)
	B.driftwood(picnic, on(pc, pf + 1.1, 0.8), pf + 0.4, 6)
	B.tiki(picnic, on(pc, pf + 0.95, 0.42), 6)
	B.tiki(picnic, on(pc, pf - 1.55, 0.4), 6)
	shoreline(picnic, pc)

	-- hammock island (right of the plaza): a hammock between two palms, a camp fire, torches
	local hm = isle("Hammock")
	local hammockIsle = newModel(model, "HammockIsle")
	local mf = facing(hm)
	local _, spineA = B.palm(hammockIsle, on(hm, mf + 0.42, 0.42), 16, 2.5, mf + 2.2, rng, 1)
	local _, spineB = B.palm(hammockIsle, on(hm, mf - 0.42, 0.42), 18, 2.5, mf - 2.2, rng, 1)
	B.hammock(hammockIsle, spineA(0.25), spineB(0.23), CREAM, TEAL)
	palmAt(hammockIsle, hm, mf + 2.6, 0.5, 15, 4)
	palmAt(hammockIsle, hm, mf - 2.0, 0.6, 19, 5)
	B.campfire(hammockIsle, on(hm, mf, 0.72), rng)
	B.tiki(hammockIsle, on(hm, mf + 1.2, 0.66), 6)
	B.tiki(hammockIsle, on(hm, mf - 1.15, 0.7), 6)
	B.umbrella(hammockIsle, on(hm, mf + 1.75, 0.5), ORANGE, WHITE, rng)
	B.rocks(hammockIsle, on(hm, mf + 3.1, 0.9), 6, rng, 4)
	shoreline(hammockIsle, hm)

	-- sandbars either side behind the plaza
	local bars = newModel(model, "Sandbars")
	local sl, sr = isle("SandbarL"), isle("SandbarR")
	palmAt(bars, sl, 2.4, 0.3, 15, 4)
	palmAt(bars, sl, 5.4, 0.35, 12, 2)
	B.rocks(bars, on(sl, 0.6, 0.85), 4, rng, 3)
	B.driftwood(bars, on(sl, 4.2, 0.7), 1.0, 6)
	palmAt(bars, sr, 0.5, 0.25, 16, 4)
	palmAt(bars, sr, 3.6, 0.4, 13, 3)
	B.rocks(bars, on(sr, 3.9, 0.85), 5, rng, 3)
	B.umbrella(bars, on(sr, 1.2, 0.45), RED, WHITE, rng)
	shoreline(bars, sl)
	shoreline(bars, sr)

	-- sea stacks to the sides of the cone and far out
	local stacks = newModel(model, "SeaStacks")
	for _, s in ipairs(B.stacks) do
		B.seaStack(stacks, V3(s[1], 0, s[2]), s[3], s[4], rng, s[5])
	end

	-- far islands (hazy silhouettes): stepped green terraces with palms. The one dead ahead carries
	-- the landmark, a giant golden trident.
	local far = newModel(model, "FarIslands")
	for i, s in ipairs(B.farIsles) do
		local landmark = (i == 2)
		local topY = B.farIsle(far, V3(s[1], 0, s[2]), s[3], s[4], rng, landmark)
		if landmark then
			B.trident(far, V3(s[1], topY - 2, s[2]), 150)
		end
	end

	-- backdrop island behind the plaza: green terraces, a row of huts, a ferris wheel, a water tower
	local back = newModel(model, "BackdropIsland")
	local bc = V3(B.backdrop.x, 0, B.backdrop.z)
	noShadow(cylY(back, "Sand", B.backdrop.r * 2, 3, V3(bc.X, WATER_Y + 0.3, bc.Z), SAND))
	local terraces = {
		{ -120, 40, 130, 34, 100, 0.15 }, { -30, 60, 150, 46, 110, -0.1 }, { 70, 50, 140, 38, 110, 0.2 }, { 150, 40, 110, 28, 90, -0.25 },
		{ -40, 84, 90, 76, 70, 0.3 }, { 62, 88, 80, 62, 64, -0.2 }, { 4, 112, 50, 98, 44, 0.1 },
	}
	for i, tr in ipairs(terraces) do
		B.mesa(back, V3(bc.X + tr[1], WATER_Y + 1, bc.Z + tr[2]), tr[3], tr[4], tr[5], tr[6], (i % 2 == 0) and ROCK_WARM or CLIFF)
	end
	local hutColors = { RED, YELLOW, TEAL, PINK, SKY, ORANGE, LIME, PURPLE }
	for i = 1, 8 do
		local hx = bc.X - 150 + i * 30 + (rng:NextNumber() - 0.5) * 8
		local hz = bc.Z - math.sqrt(math.max(0, 200 * 200 - (hx - bc.X) ^ 2)) + 22 + rng:NextNumber() * 10
		local hh = 12 + rng:NextNumber() * 8
		noShadow(block(back, "Hut", V3(16, hh, 12), CF(hx, 1.5 + hh * 0.5, hz), hutColors[i]))
		noShadow(wedge(back, "HutRoof", V3(18, 6, 7), CF(hx, 1.5 + hh + 3, hz - 3.5), WHITE))
		noShadow(wedge(back, "HutRoof", V3(18, 6, 7), CF(hx, 1.5 + hh + 3, hz + 3.5) * ANG(0, PI, 0), WHITE))
	end
	B.ferris(back, V3(bc.X + 84, 52, bc.Z - 150), 40)
	-- water tower
	local wt = V3(bc.X - 96, 0, bc.Z - 142)
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			segment(back, "TowerLeg", wt + V3(sx * 10, 0, sz * 10), wt + V3(sx * 7, 40, sz * 7), 2, WHITE)
		end
	end
	noShadow(cylY(back, "TowerTank", 26, 18, wt + V3(0, 48, 0), SKY))
	noShadow(cylY(back, "TowerBand", 26.6, 4, wt + V3(0, 48, 0), WHITE))
	noShadow(ball(back, "TowerCap", 24, wt + V3(0, 54, 0), RED))
	for i = 1, 6 do
		local px = bc.X - 170 + i * 48 + (rng:NextNumber() - 0.5) * 14
		local pz = bc.Z - math.sqrt(math.max(0, 200 * 200 - (px - bc.X) ^ 2)) + 10
		B.palm(back, V3(px, 1.5, pz), 26 + rng:NextNumber() * 8, 5, i, rng, 0)
	end
	return model
end)

----------------------------------------------------------------------------------------
-- Life: boats, buoys, gulls (animated on the client by Ambience)
----------------------------------------------------------------------------------------
function B.tagBob(model, amp, speed, tilt, phase)
	model:SetAttribute("Ambient", "bob")
	model:SetAttribute("BobAmp", amp)
	model:SetAttribute("BobSpeed", speed)
	model:SetAttribute("BobTilt", tilt)
	model:SetAttribute("Phase", phase)
end

-- hull with a pointed bow toward cf.LookVector; returns the hull part
function B.hull(m, cf, w, h, len, color, s)
	local body = block(m, "Hull", V3(w, h, len), cf * CF(0, h * 0.12, 0), color)
	wedge(m, "BowR", V3(h, w * 0.5, len * 0.45), cf * CF(w * 0.25, h * 0.12, -len * 0.725) * ANG(0, 0, -PI / 2), color)
	wedge(m, "BowL", V3(h, w * 0.5, len * 0.45), cf * CF(-w * 0.25, h * 0.12, -len * 0.725) * ANG(0, 0, PI / 2), color)
	m.PrimaryPart = body
	return body
end

function B.sailboat(parent, pos, yaw, hullColor, sailColor, s)
	local m = newModel(parent, "Sailboat")
	local cf = CF(pos.X, WATER_Y, pos.Z) * ANG(0, yaw, 0)
	B.hull(m, cf, 5 * s, 2.6 * s, 11 * s, hullColor, s)
	noShadow(block(m, "Stripe", V3(5.1 * s, 0.5 * s, 11.1 * s), cf * CF(0, 1.2 * s, 0), WHITE))
	block(m, "Cabin", V3(3.2 * s, 1.8 * s, 3.6 * s), cf * CF(0, 2.5 * s, 2.4 * s), WHITE)
	noShadow(mk(m, "Mast", "Cylinder", V3(14 * s, 0.45 * s, 0.45 * s), cf * CF(0, 8.6 * s, -1 * s) * AXIS_Y, WOOD_DARK))
	wedge(m, "MainSail", V3(0.2, 11 * s, 5.4 * s), cf * CF(0, 8.6 * s, 1.9 * s) * ANG(0, PI, 0), sailColor)
	wedge(m, "Jib", V3(0.2, 8 * s, 4.4 * s), cf * CF(0, 6.8 * s, -3.4 * s), WHITE)
	B.tagBob(m, 0.35, 1.1, 0.05, pos.X * 0.07)
	return m
end

function B.rowboat(parent, pos, yaw, color)
	local m = newModel(parent, "Rowboat")
	local cf = CF(pos.X, WATER_Y, pos.Z) * ANG(0, yaw, 0)
	B.hull(m, cf, 3.6, 1.5, 7, color, 1)
	noShadow(block(m, "Inside", V3(2.8, 0.2, 6.2), cf * CF(0, 0.95, 0), WOOD_DARK, MAT.Wood))
	noShadow(block(m, "Thwart", V3(3.6, 0.25, 0.9), cf * CF(0, 1.0, -1.2), WOOD_LIGHT, MAT.Wood))
	noShadow(block(m, "Thwart", V3(3.6, 0.25, 0.9), cf * CF(0, 1.0, 1.6), WOOD_LIGHT, MAT.Wood))
	B.tagBob(m, 0.22, 1.5, 0.08, pos.Z * 0.1)
	return m
end

function B.buoy(parent, pos, color)
	local m = newModel(parent, "Buoy")
	local base = cylY(m, "Float", 3.4, 1.7, V3(pos.X, WATER_Y + 0.35, pos.Z), color)
	m.PrimaryPart = base
	noShadow(cylY(m, "Band", 2.6, 1.4, V3(pos.X, WATER_Y + 1.9, pos.Z), WHITE))
	noShadow(cylY(m, "Top", 1.7, 1.3, V3(pos.X, WATER_Y + 3.2, pos.Z), color))
	noShadow(cylY(m, "Mast", 0.3, 1.8, V3(pos.X, WATER_Y + 4.7, pos.Z), NAVY))
	noShadow(ball(m, "Light", 0.9, V3(pos.X, WATER_Y + 5.8, pos.Z), GLOW, MAT.Neon))
	B.tagBob(m, 0.3, 1.3, 0.14, pos.X * 0.05 + pos.Z * 0.03)
	return m
end

function B.gull(parent, center, radius, speed, phase)
	local m = newModel(parent, "Gull")
	local at = CF(center + V3(radius, 0, 0))
	local body = noShadow(block(m, "Body", V3(0.8, 0.7, 2.4), at, WHITE))
	m.PrimaryPart = body
	noShadow(ball(m, "Head", 0.9, (at * CF(0, 0.25, -1.3)).Position, WHITE))
	noShadow(block(m, "Beak", V3(0.25, 0.2, 0.6), at * CF(0, 0.2, -1.9), ORANGE))
	noShadow(block(m, "WingL", V3(2.8, 0.14, 1.2), at * CF(-1.7, 0.15, 0), rgb(228, 232, 240)))
	noShadow(block(m, "WingR", V3(2.8, 0.14, 1.2), at * CF(1.7, 0.15, 0), rgb(228, 232, 240)))
	m:SetAttribute("Ambient", "gull")
	m:SetAttribute("Center", center)
	m:SetAttribute("Radius", radius)
	m:SetAttribute("Speed", speed)
	m:SetAttribute("Phase", phase)
	return m
end

section("Life", function()
	local model = newModel(nil, "Life")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local boats = newModel(model, "Boats")
	B.sailboat(boats, V3(-168, 0, -52), 0.7, RED, WHITE, 1.5)
	B.sailboat(boats, V3(206, 0, -112), -2.3, NAVY, YELLOW, 1.5)
	B.sailboat(boats, V3(PX0 - 96, 0, JETTY_Z - 26), 1.9, TEAL, WHITE, 1.2)
	B.sailboat(boats, V3(-330, 0, -520), 1.2, WHITE, ORANGE, 2.4)
	B.sailboat(boats, V3(520, 0, -300), -1.0, WHITE, PINK, 2.4)
	B.sailboat(boats, V3(-170, 0, 250), 2.6, YELLOW, WHITE, 1.6)
	B.rowboat(boats, V3(PX0 - 72, 0, JETTY_Z + 4.6), PI / 2, ORANGE)
	B.rowboat(boats, V3(PX0 - 71, 0, JETTY_Z - 4.8), PI / 2 + 0.2, SKY)
	B.rowboat(boats, V3(PX1 + 52, 0, 36), 0.6, LIME)

	local buoys = newModel(model, "Buoys")
	-- channel markers just outside the launch cone: they frame the open water without filling it
	B.buoy(buoys, V3(-68, 0, -52), RED)
	B.buoy(buoys, V3(-68, 0, -128), RED)
	B.buoy(buoys, V3(158, 0, -52), ORANGE)
	B.buoy(buoys, V3(158, 0, -128), ORANGE)
	B.buoy(buoys, V3(PX0 - 84, 0, JETTY_Z + 20), YELLOW)
	B.buoy(buoys, V3(176, 0, -204), YELLOW)
	B.buoy(buoys, V3(-112, 0, -226), RED)

	local gulls = newModel(model, "Gulls")
	local li = ISLES[1]
	local pi = ISLES[2]
	B.gull(gulls, V3(li.x, 60, li.z), 30, 0.32, 0)
	B.gull(gulls, V3(li.x + 6, 66, li.z - 4), 22, -0.4, 2)
	B.gull(gulls, V3(10, 44, 70), 46, 0.26, 1)
	B.gull(gulls, V3(30, 38, 52), 34, -0.3, 4)
	B.gull(gulls, V3(-40, 50, 84), 28, 0.36, 3)
	B.gull(gulls, V3(pi.x, 36, pi.z), 26, 0.34, 5)
	B.gull(gulls, V3(pi.x - 8, 42, pi.z + 6), 18, -0.44, 1.5)
	B.gull(gulls, V3(PX0 - 60, 26, JETTY_Z), 20, 0.4, 2.5)
	return model
end)

----------------------------------------------------------------------------------------
-- build
----------------------------------------------------------------------------------------
local function getHub()
	local hub = workspace:FindFirstChild("Hub")
	if not hub then
		hub = Instance.new("Folder")
		hub.Name = "Hub"
		hub.Parent = workspace
	end
	return hub
end

local function runSection(hub, name)
	local old = hub:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local ok, result = pcall(SECTIONS[name])
	if not ok then
		warn("[Ocean] HubBuilder section " .. name .. " failed: " .. tostring(result))
		return
	end
	if typeof(result) == "Instance" then
		result.Name = name
		result.Parent = hub
	end
	task.wait()
end

function HubBuilder.build(opts)
	local only = nil
	if type(opts) == "table" and type(opts.only) == "table" then
		only = {}
		for _, name in ipairs(opts.only) do
			only[name] = true
		end
	end

	if not only then
		-- every previous hub goes, a stale copy saved with the place included (the terrain is wiped
		-- in buildTerrain; Workspace.Ocean, lot 1, is PierBuilder.build's to replace)
		for _, child in ipairs(workspace:GetChildren()) do
			if child.Name == "Hub" and not child:IsA("Terrain") then
				child:Destroy()
			end
		end
	end
	local hub = getHub()
	-- read by the client Ambience module (where the open water is)
	hub:SetAttribute("WaterY", WATER_Y)
	hub:SetAttribute("PlazaMin", V3(PX0, 0, PZ0))
	hub:SetAttribute("PlazaMax", V3(PX1, 0, PZ1))
	hub:SetAttribute("SeaHalf", SEA_HALF)
	-- islets, stacks, far islands and the backdrop as "x,z,r;..." so the client keeps its wave
	-- crests and whitecaps off the land
	local spots = {}
	for _, it in ipairs(ISLES) do
		spots[#spots + 1] = string.format("%d,%d,%d", it.x, it.z, it.reach or (it.r + ISLE_SHOAL))
	end
	for _, s in ipairs(B.stacks) do
		spots[#spots + 1] = string.format("%d,%d,%d", s[1], s[2], s[4])
	end
	for _, s in ipairs(B.farIsles) do
		spots[#spots + 1] = string.format("%d,%d,%d", s[1], s[2], s[3])
	end
	spots[#spots + 1] = string.format("%d,%d,%d", B.backdrop.x, B.backdrop.z, B.backdrop.r)
	hub:SetAttribute("Isles", table.concat(spots, ";"))

	if not only or only.Lighting then
		local ok, err = pcall(setupLighting)
		if not ok then
			warn("[Ocean] HubBuilder lighting failed: " .. tostring(err))
		end
	end
	-- Terrain first on a clean place (the server start). Over stale voxels the wipe needs a long
	-- pause (clearTerrain), so there the sections go first: nobody waits for the ground.
	local wantTerrain = (not only) or only.Terrain == true
	local terrainLast = wantTerrain and terrainDirty()
	local function terrainStep()
		local ok, err = pcall(buildTerrain)
		if not ok then
			warn("[Ocean] HubBuilder terrain failed: " .. tostring(err))
		end
	end
	if wantTerrain and not terrainLast then
		terrainStep()
	end
	for _, name in ipairs(ORDER) do
		if not only or only[name] then
			runSection(hub, name)
		end
	end
	if terrainLast then
		terrainStep()
	end
	return hub
end

return HubBuilder
