--!nonstrict
-- Ocean / DepthGauge (client): the depth meter on the right edge of the screen during a dive.
--   A tall bar of the 22 ocean zones, the surface on top and The Worldheart (10,000,000 m, the
--   deepest named zone; the ocean has no hard floor) at the bottom. Every zone gets the same
--   height (the zones grow ~logarithmically), and depth inside a zone moves linearly.
--   A glowing marker slides down with the live dive depth; the water already passed is lit,
--   the rest stays dark. A gold tick marks the player's best landing (snap.cosmic.bestDepth).
-- API (HUD calls these; every call is safe at any time):
--   DepthGauge.begin(snapshot)   show it at 0 m        DepthGauge.set(meters)   move the marker
--   DepthGauge.finish()          slide it out a moment later
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DepthGauge = {}

local okZ, OceanDive = pcall(require, ReplicatedStorage:WaitForChild("OceanDive", 10))
local ZONES = {}
if okZ and type(OceanDive) == "table" and type(OceanDive.Zones) == "table" then
	for i, z in ipairs(OceanDive.Zones) do
		local function hex(h, fallback)
			local ok, c = pcall(Color3.fromHex, tostring(h or ""))
			return ok and c or fallback
		end
		ZONES[i] = {
			name = tostring(z.name or ("Zone " .. i)),
			meters = tonumber(z.meters) or 0,
			top = hex(z.top, Color3.fromRGB(80, 200, 255)),
			mid = hex(z.mid, Color3.fromRGB(20, 120, 200)),
			bottom = hex(z.bottom, Color3.fromRGB(10, 40, 90)),
			accent = hex(z.accent, Color3.fromRGB(255, 255, 255)),
		}
	end
end
local COUNT = #ZONES
local FLOOR = (ZONES[COUNT] and ZONES[COUNT].meters) or 10000000 -- the bottom of the meter

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local GOLD = Color3.fromRGB(255, 214, 90)
local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy) -- the HUD's font
local INK = Color3.fromHex("0a0815") -- the HUD's outline colour

local UNITS = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
local function short(n)
	n = math.max(0, math.floor(n + 0.5))
	for _, u in ipairs(UNITS) do
		if n >= u[1] then
			local v = math.floor(n / u[1] * 10) / 10
			local s = string.format("%.1f", v):gsub("%.0$", "")
			return s .. u[2]
		end
	end
	return tostring(n)
end

-- 0 at the surface, 1 at the floor (The Worldheart); equal height per zone
local function fraction(meters)
	if COUNT < 2 then
		return math.clamp(meters / FLOOR, 0, 1)
	end
	meters = math.max(0, meters)
	if meters >= FLOOR then
		return 1
	end
	local segments = COUNT - 1 -- zones 1 .. COUNT-1 fill the bar; the last zone is the floor itself
	for i = 1, segments do
		local a, b = ZONES[i].meters, ZONES[i + 1].meters
		if meters < b then
			return ((i - 1) + (meters - a) / math.max(1, b - a)) / segments
		end
	end
	return 1
end

local function zoneAt(meters)
	local idx = 1
	for i, z in ipairs(ZONES) do
		if meters >= z.meters then
			idx = i
		end
	end
	return idx
end

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function stroke(parent, thickness, color, transparency)
	return new("UIStroke", { Thickness = thickness, Color = color or INK, Transparency = transparency or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, parent)
end
local function corner(parent, r)
	return new("UICorner", { CornerRadius = UDim.new(0, r) }, parent)
end
local function label(parent, props)
	local l = new("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = FONT,
		TextColor3 = WHITE,
		TextScaled = true,
		Size = props.Size,
		Position = props.Position,
		AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5),
		Text = props.Text or "",
		TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Center,
		ZIndex = props.ZIndex or 5,
	}, parent)
	new("UITextSizeConstraint", { MaxTextSize = props.Max or 18, MinTextSize = 6 }, l)
	stroke(l, props.Stroke or 2, BLACK)
	return l
end
local function tween(o, t, goal, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), goal)
	tw:Play()
	return tw
end

local ui = nil
local state = { meters = 0, zone = 1, visible = false, gen = 0, best = 0 }

local function build()
	if ui and ui.gui and ui.gui.Parent then
		return ui
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	ui = {}
	local gui = new("ScreenGui", {
		Name = "DepthGauge",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 11, -- above the dive (5) and OceanHUD (10); hidden before ReelUp (12)
		Enabled = false,
	}, playerGui)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	ui.gui = gui

	-- the whole gauge: right edge, vertically centred, ~60% of the screen height
	local root = new("Frame", {
		Name = "Gauge",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.53, 0),
		Size = UDim2.new(0, 124, 0.62, 0),
	}, gui)
	new("UISizeConstraint", { MaxSize = Vector2.new(124, 600), MinSize = Vector2.new(96, 220) }, root)
	ui.root = root

	-- header and footer
	ui.title = label(root, { Text = "DEPTH", Size = UDim2.new(1, 0, 0, 20), Position = UDim2.new(1, -33, 0, -4), AnchorPoint = Vector2.new(0.5, 1), Max = 19 })
	ui.surface = label(root, { Text = "0 m", Size = UDim2.new(0, 44, 0, 13), Position = UDim2.new(1, -33, 0, 10), Max = 12, Stroke = 1.5 })
	ui.surface.TextColor3 = Color3.fromRGB(180, 245, 255)

	-- the track (zones), in the right part of the gauge; the marker tag sits to its left
	local trackW = 30
	local track = new("Frame", {
		Name = "Track",
		BackgroundColor3 = Color3.fromRGB(6, 16, 36),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -18, 0, 20),
		Size = UDim2.new(0, trackW, 1, -64),
	}, root)
	corner(track, 15)
	stroke(track, 3, BLACK)
	ui.track = track
	local segHolder = new("Frame", { Name = "Zones", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ClipsDescendants = true }, track)
	corner(segHolder, 15)
	ui.segs = {}
	local segments = math.max(1, COUNT - 1)
	for i = 1, segments do
		local z = ZONES[i]
		local seg = new("Frame", {
			Name = "Zone" .. i,
			BorderSizePixel = 0,
			BackgroundColor3 = WHITE,
			Position = UDim2.new(0, 0, (i - 1) / segments, 0),
			Size = UDim2.new(1, 0, 1 / segments, 1),
			ZIndex = 2,
		}, segHolder)
		new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, z and z.top or WHITE),
				ColorSequenceKeypoint.new(0.5, z and z.mid or WHITE),
				ColorSequenceKeypoint.new(1, z and z.bottom or WHITE),
			}),
		}, seg)
		-- the dark veil over water not reached yet
		local veil = new("Frame", {
			Name = "Veil",
			BorderSizePixel = 0,
			BackgroundColor3 = Color3.fromRGB(4, 8, 22),
			BackgroundTransparency = 0.35,
			Size = UDim2.new(1, 0, 1, 0),
			ZIndex = 3,
		}, seg)
		if i > 1 then -- the thin line between zones
			new("Frame", {
				Name = "Gate",
				BorderSizePixel = 0,
				BackgroundColor3 = BLACK,
				BackgroundTransparency = 0.45,
				Size = UDim2.new(1, 0, 0, 1),
				ZIndex = 4,
			}, seg)
		end
		ui.segs[i] = { frame = seg, veil = veil }
	end
	local shine = new("Frame", {
		Name = "Shine",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 4, 0, 8),
		Size = UDim2.new(0, 4, 1, -16),
		ZIndex = 6,
	}, track)
	corner(shine, 2)

	-- the lit water: a bright edge glow down to the current depth
	ui.lit = new("Frame", {
		Name = "Lit",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		ZIndex = 5,
	}, track)
	corner(ui.lit, 15)
	ui.litStroke = stroke(ui.lit, 2.5, Color3.fromRGB(120, 245, 255), 0.1)

	-- the best-landing tick (gold)
	ui.best = new("Frame", {
		Name = "Best",
		BackgroundColor3 = GOLD,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(0, -2, 0, 0),
		Size = UDim2.new(0, 12, 0, 5),
		ZIndex = 7,
		Visible = false,
	}, track)
	stroke(ui.best, 1.5, BLACK)
	ui.bestText = label(ui.best, { Text = "BEST", Size = UDim2.new(0, 32, 0, 12), Position = UDim2.new(0, -3, 0.5, 0), AnchorPoint = Vector2.new(1, 0.5), Max = 11, Stroke = 1.5 })
	ui.bestText.TextColor3 = GOLD

	-- the floor: The Worldheart, at the very bottom
	local last = ZONES[COUNT]
	local floor = new("Frame", {
		Name = "Floor",
		BackgroundColor3 = WHITE,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 1, 2),
		Size = UDim2.new(0, 40, 0, 40),
		ZIndex = 8,
	}, track)
	corner(floor, 20)
	stroke(floor, 3, last and last.accent or GOLD)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(last and last.top or WHITE, last and last.bottom or BLACK),
	}, floor)
	ui.floorIcon = label(floor, { Text = "\u{2665}", Size = UDim2.new(0.8, 0, 0.8, 0), Position = UDim2.new(0.5, 0, 0.5, 1), Max = 20, ZIndex = 9 })
	ui.floorIcon.TextColor3 = last and last.accent or GOLD
	ui.floor = floor
	ui.floorScale = new("UIScale", { Scale = 1 }, floor)
	ui.floorName = label(root, {
		Text = string.upper(last and last.name or "The Deep"),
		Size = UDim2.new(1, 0, 0, 14),
		Position = UDim2.new(1, -2, 1, -16),
		AnchorPoint = Vector2.new(1, 0.5),
		TextXAlignment = Enum.TextXAlignment.Right,
		Max = 13,
	})
	ui.floorName.TextColor3 = last and last.accent or GOLD
	ui.floorMeters = label(root, { Text = short(FLOOR) .. " m", Size = UDim2.new(0, 66, 0, 13), Position = UDim2.new(1, -33, 1, -2), Max = 12, Stroke = 1.5 })

	-- the marker: a ring on the track and a depth tag on its left
	local marker = new("Frame", {
		Name = "Marker",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 6, 0, 0),
		Size = UDim2.new(0, 124, 0, 34),
		ZIndex = 10,
	}, track)
	ui.marker = marker
	ui.markerScale = new("UIScale", { Scale = 1 }, marker)
	local ring = new("Frame", {
		Name = "Ring",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.15,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -1, 0.5, 0),
		Size = UDim2.new(0, trackW + 10, 0, 8),
		ZIndex = 11,
	}, marker)
	corner(ring, 4)
	stroke(ring, 2, BLACK)
	local tag = new("Frame", {
		Name = "Tag",
		BackgroundColor3 = Color3.fromRGB(10, 22, 48),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -(trackW + 14), 0.5, 0),
		Size = UDim2.new(0, 74, 0, 30),
		ZIndex = 11,
	}, marker)
	corner(tag, 9)
	ui.tagStroke = stroke(tag, 2.5, Color3.fromRGB(120, 245, 255))
	local tip = new("Frame", {
		Name = "Tip",
		BackgroundColor3 = Color3.fromRGB(10, 22, 48),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, 1, 0.5, 0),
		Size = UDim2.new(0, 9, 0, 9),
		Rotation = 45,
		ZIndex = 10,
	}, tag)
	ui.tipStroke = stroke(tip, 2.5, Color3.fromRGB(120, 245, 255))
	ui.depthText = label(tag, { Text = "0 m", Size = UDim2.new(1, -8, 1, -6), Position = UDim2.new(0.5, 0, 0.5, 0), Max = 18, ZIndex = 12 })
	ui.zoneText = label(marker, {
		Text = "",
		Size = UDim2.new(0, 110, 0, 12),
		Position = UDim2.new(1, -(trackW + 14) - 37, 1, 6),
		Max = 11,
		Stroke = 1.5,
		ZIndex = 12,
	})
	return ui
end

local function paint(meters)
	local f = fraction(meters)
	local segments = math.max(1, COUNT - 1)
	ui.marker.Position = UDim2.new(1, 6, f, 0)
	ui.lit.Size = UDim2.new(1, 0, f, 0)
	ui.lit.Visible = f > 0.002
	-- lift the veil off every zone already reached (the zone being passed: partly)
	local reach = f * segments
	for i, s in ipairs(ui.segs) do
		local into = math.clamp(reach - (i - 1), 0, 1)
		s.veil.Position = UDim2.new(0, 0, into, 0)
		s.veil.Size = UDim2.new(1, 0, 1 - into, 0)
	end
	ui.depthText.Text = short(meters) .. " m"
	local zi = zoneAt(meters)
	local z = ZONES[zi]
	if z then
		ui.zoneText.Text = string.upper(z.name)
		ui.zoneText.TextColor3 = z.accent
		ui.tagStroke.Color = z.accent
		ui.tipStroke.Color = z.accent
		ui.litStroke.Color = z.accent
	end
	if zi ~= state.zone then
		state.zone = zi
		if zi > 1 then
			ui.markerScale.Scale = 1.35
			tween(ui.markerScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
		end
		if zi >= COUNT then
			ui.floorScale.Scale = 1.5
			tween(ui.floorScale, 0.6, { Scale = 1 }, Enum.EasingStyle.Elastic)
		end
	end
end

function DepthGauge.begin(snapshot)
	local ok = pcall(build)
	if not ok or not ui then
		return
	end
	state.gen += 1
	state.meters, state.zone = 0, 1
	-- the best landing so far: the gold tick
	local best = 0
	if type(snapshot) == "table" then
		best = (type(snapshot.cosmic) == "table" and tonumber(snapshot.cosmic.bestDepth))
			or (type(snapshot.baitShop) == "table" and tonumber(snapshot.baitShop.bestLanded))
			or 0
	end
	state.best = best or 0
	ui.best.Visible = state.best > 0
	ui.best.Position = UDim2.new(0, -2, fraction(state.best), 0)
	pcall(paint, 0)
	-- armed, not shown: the meter only appears while the depth is actually moving (mid-dive)
	state.armed = true
end

-- slide in / out
local HIDE_AFTER = 0.9 -- seconds without a new depth: the descent is over
local function slideOut(gen)
	if not state.visible then
		return
	end
	state.visible = false
	local tw = tween(ui.root, 0.3, { Position = UDim2.new(1, 140, 0.53, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tw.Completed:Connect(function()
		if gen == state.gen and ui and not state.visible then
			ui.gui.Enabled = false
		end
	end)
end
local function slideIn()
	if state.visible then
		return
	end
	state.visible = true
	state.gen += 1
	local gen = state.gen
	ui.gui.Enabled = true
	ui.root.Position = UDim2.new(1, 140, 0.53, 0)
	tween(ui.root, 0.35, { Position = UDim2.new(1, -10, 0.53, 0) }, Enum.EasingStyle.Back)
	-- the watchdog: hide again as soon as the depth stops changing
	task.spawn(function()
		while gen == state.gen and state.visible do
			task.wait(0.2)
			if gen == state.gen and state.visible and os.clock() - (state.lastMove or 0) > HIDE_AFTER then
				slideOut(gen)
			end
		end
	end)
end

function DepthGauge.set(meters)
	if not ui or not state.armed then
		return
	end
	meters = tonumber(meters)
	if not meters or meters ~= meters then
		return
	end
	meters = math.max(0, meters)
	if meters == state.meters then
		return -- not moving
	end
	state.meters = meters
	state.lastMove = os.clock()
	if meters > 0 then
		slideIn()
	end
	pcall(paint, meters)
	if state.best > 0 and meters > state.best then
		ui.best.Position = UDim2.new(0, -2, fraction(meters), 0) -- a new record: BEST follows the marker
	end
end

function DepthGauge.finish()
	state.armed = false
	if ui then
		slideOut(state.gen)
	end
end

DepthGauge._fraction = fraction
return DepthGauge
