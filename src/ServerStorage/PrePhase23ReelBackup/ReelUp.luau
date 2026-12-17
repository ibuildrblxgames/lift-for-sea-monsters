--!nonstrict
-- LIFT THE OCEAN! / ReelUp (client; phase 21 FLOW, decision 4). The owner: "after you catch the fish, an
-- interactive thing where the fish gets pulled back up top: a sliding bar at the bottom of your screen
-- with the fish swimming, and you have to slide it all the way to the top. Make it very simple."
-- Between the catch reveal and the dock breach: a vertical track at the bottom-right (clear of the
-- water in the middle of the shot, where the bubbles rise and the cube will burst out) with the
-- caught creature's portrait in a badge of its rarity colour.
-- Hold or drag anywhere on the panel (mouse, touch), or hold Space / E / gamepad A / RT, and the fish
-- rises steadily (about 2.4 s of holding); let go and it wiggles gently back down; after 5 s without
-- a hold the reel turns by itself and it is ALWAYS up at 8 s (nobody can get stuck). The depth counter
-- runs up to 0 m, bubbles rise, and the finish is a little splash with the Sfx tick / lock / splash
-- cues. Presentation only: it never changes the catch (the server has decided and saved it already),
-- and the Controller skips it for AUTO lifts, the tutorial gift and a reveal that could not play.
--
-- API
--   ReelUp.run(info) -> "reeled" | "auto" | "cancelled" | "error"   YIELDS (at most 8 s + 0.3 s)
--     info = { speciesId, name, tier (1..6), depth (metres), reducedMotion, water = Vector3 | nil (the
--     world point where the bubbles rise), alive = function() -> bool | nil (false ends it at once),
--     onProgress = function(p 0..1) | nil, parent = GuiObject | nil (default PlayerGui) }
--   ReelUp.cancel()           ends a running reel-up now: input unbound, GUI and bubbles gone (idempotent)
--   ReelUp.active() -> bool
--   ReelUp.new(info) -> obj   offscreen tests: obj:layout(Vector2 viewport, phone?, touch?), obj:step(dt,
--                             held, dragPixels) -> done, obj.st, obj:celebrate(), obj:destroy()
--   ReelUp.advance(st, dt, held, dragFraction) -> done   the pure progress rule; ReelUp.newState()
-- Budget: one ScreenGui of ~40 GuiObjects, one Part + one ParticleEmitter in the world (CurrentCamera),
-- one RenderStepped wait loop; fewer bubbles at a low graphics level; reduced motion: no wiggle, no
-- bubbles, no camera push (the Controller), no pops.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))

local function optional(parent, name)
	local inst = parent and parent:FindFirstChild(name)
	if not inst then
		return nil
	end
	local ok, mod = pcall(require, inst)
	return ok and mod or nil
end
local AssetIds = optional(Ocean, "AssetIds")
local Sfx = optional(script.Parent, "Sfx")
local SV = nil -- SpeciesView (portraits of the 36 expansion models), loaded on first use
local svTried = false

local R = {}
R.RATE = 1 / 2.4 -- progress per second while held (2.4 s from the bottom to the top)
R.SLIP = 0.18 -- progress per second lost while let go (a gentle wiggle back down)
R.DRAG_GAIN = 0.8 -- a drag up the whole track adds this much on top of the hold
R.AUTO_FROM = 5 -- seconds: from here on, while nobody holds, the reel turns by itself ...
R.AUTO_AT = 8 -- ... and the fish is always up at this time (no input needed, never stuck)
R.FINISH_BEAT = 0.3 -- seconds of the splash before the dock takes over
R.HINT_RUNS = 3 -- "Hold to reel it up!" shows on the first few reel-ups of a session
R.ACTION = "OceanReelUp"
R.PRIORITY = 3000 -- over the character controls (Space would jump)
R.runs = 0

local current = nil -- the running reel-up (one at a time)

----------------------------------------------------------------------------------------
-- the rule (pure)
----------------------------------------------------------------------------------------
function R.newState()
	return { t = 0, p = 0, held = 0, done = false, how = nil, auto = false }
end

-- dragFraction = how far up the pointer moved this frame, as a share of the track's height
function R.advance(st, dt, held, dragFraction)
	if st.done then
		return true
	end
	-- the clock is real time (the 8 s promise holds on a hitching client); progress steps are capped
	local real = math.max(0, tonumber(dt) or 0)
	st.t += real
	dt = math.min(real, 0.25)
	if held then
		st.held += dt
		st.p += dt * R.RATE + math.max(0, tonumber(dragFraction) or 0) * R.DRAG_GAIN
	else
		st.p = math.max(0, st.p - dt * R.SLIP)
		if st.t >= R.AUTO_FROM then
			-- the reel turns by itself: it reaches the top exactly at AUTO_AT
			local left = math.max(0.016, R.AUTO_AT - st.t)
			st.p += (1 - st.p) * math.min(1, dt / left) + dt * R.SLIP
			st.auto = true
		end
	end
	if st.t >= R.AUTO_AT then
		st.p = 1
		if st.held <= 0 then
			st.auto = true
		end
	end
	if st.p >= 1 then
		st.p = 1
		st.done = true
		st.how = (st.auto and st.held < 0.05) and "auto" or "reeled"
		return true
	end
	return false
end

----------------------------------------------------------------------------------------
-- look
----------------------------------------------------------------------------------------
local function H(s)
	return Color3.fromHex(s)
end
local INK = H("0a0815")
local CREAM = H("fffbe0")
local GOLD = H("ffed60")
local SKY = H("8af7ff")
local WHITE = Color3.new(1, 1, 1)
local TIER_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" } -- the HUD's rarity tints
local FONT, FONT2
do
	local ok, f = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
	FONT = ok and f or Font.fromEnum(Enum.Font.FredokaOne)
	local ok2, f2 = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.ExtraBold)
	FONT2 = ok2 and f2 or Font.fromEnum(Enum.Font.GothamBold)
end

-- design units (the panel is scaled with one UIScale, like the HUD's 1000-unit canvas)
local PW, PH = 150, 470
local TW, TT, TH = 76, 84, 318 -- track width, top, height
local BADGE = 88
local BUBBLES = 6
local DROPS = 8

local function tierColor(tier)
	tier = math.clamp(math.floor(tonumber(tier) or 1), 1, 6)
	local list = Config.tierColors
	local c = type(list) == "table" and list[tier] or nil
	if typeof(c) == "Color3" then
		return c
	end
	return H(TIER_HEX[tier])
end

local function commas(n)
	local s = string.format("%.0f", math.max(0, tonumber(n) or 0))
	local out = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	return (string.gsub(out, "^,", ""))
end

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

local function round(parent, radius)
	return new("UICorner", { CornerRadius = radius or UDim.new(1, 0) }, parent)
end

local function stroke(parent, thickness, color, transparency)
	return new("UIStroke", { Thickness = thickness, Color = color or INK, Transparency = transparency or 0 }, parent)
end

local function text(parent, props)
	local t = new("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = props.font or FONT,
		Text = props.text or "",
		TextColor3 = props.color or CREAM,
		TextScaled = true,
		Size = props.size,
		Position = props.pos,
		AnchorPoint = props.anchor or Vector2.new(0, 0),
		ZIndex = props.z or 5,
		Name = props.name,
	}, parent)
	stroke(t, props.stroke or 3, INK, 0)
	return t
end

local function quality()
	local q = 6
	pcall(function()
		local s = UserSettings():GetService("UserGameSettings").SavedQualityLevel
		if s ~= Enum.SavedQualitySetting.Automatic then
			q = s.Value
		end
	end)
	return q
end

local function tween(obj, seconds, props, style, direction)
	local ok, tw = pcall(function()
		return TweenService:Create(obj, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), props)
	end)
	if ok and tw then
		tw:Play()
	end
	return tw
end

-- the creature's picture: its uploaded portrait (the 72), a static 3D portrait (the 36, SpeciesView),
-- else a fish silhouette in a darker shade of the rarity colour
local function portrait(holder, speciesId, color)
	local img = new("ImageLabel", {
		Name = "Portrait",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		ScaleType = Enum.ScaleType.Fit,
		ZIndex = 7,
	}, holder)
	local id = nil
	if type(speciesId) == "string" and AssetIds and type(AssetIds.image) == "function" then
		local ok, v = pcall(AssetIds.image, "creature/" .. speciesId)
		id = ok and type(v) == "string" and v or nil
	end
	if id then
		img.Image = id
		return "image"
	end
	if not svTried then
		svTried = true
		SV = optional(script.Parent, "SpeciesView")
	end
	if SV and type(SV.portrait) == "function" and type(speciesId) == "string" then
		local ok, shown = pcall(SV.portrait, img, speciesId)
		if ok and shown == true then
			return "model"
		end
	end
	-- the silhouette: a body, a tail and an eye
	local shade = color:Lerp(INK, 0.55)
	local body = new("Frame", {
		Name = "Body",
		BackgroundColor3 = shade,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.44, 0.5),
		Size = UDim2.fromScale(0.62, 0.38),
		ZIndex = 7,
	}, img)
	round(body)
	for i, rot in ipairs({ 35, -35 }) do
		local fin = new("Frame", {
			Name = "Tail" .. i,
			BackgroundColor3 = shade,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.8, 0.5 + (i == 1 and -0.07 or 0.07)),
			Size = UDim2.fromScale(0.26, 0.12),
			Rotation = rot,
			ZIndex = 7,
		}, img)
		round(fin)
	end
	local eye = new("Frame", {
		Name = "Eye",
		BackgroundColor3 = WHITE,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.28, 0.45),
		Size = UDim2.fromScale(0.09, 0.09),
		ZIndex = 8,
	}, img)
	round(eye)
	return "silhouette"
end

local function keyHint()
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return nil
	end
	if last.Name:find("Gamepad") then
		return "HOLD A / RT"
	end
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return nil
	end
	return "HOLD SPACE / CLICK"
end

----------------------------------------------------------------------------------------
-- the panel
----------------------------------------------------------------------------------------
local Obj = {}
Obj.__index = Obj

function R.new(info)
	info = type(info) == "table" and info or {}
	local self = setmetatable({}, Obj)
	self.info = info
	self.st = R.newState()
	self.reduced = info.reducedMotion == true
	self.depth = math.max(0, tonumber(info.depth) or 0)
	self.color = tierColor(info.tier)
	self.q = quality()
	self.nBubbles = self.reduced and 0 or (self.q <= 3 and 2 or BUBBLES)
	self.shown = 0
	self.clock = 0
	self.tickAt = -1
	self.depthText = nil
	self.heldLook = nil
	self.conns = {}

	local gui = new("ScreenGui", {
		Name = "OceanReelUp",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 12, -- over the HUD (10) and the depth view (5)
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, nil)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	self.gui = gui

	local panel = new("Frame", { Name = "Panel", BackgroundTransparency = 1, Size = UDim2.fromOffset(PW, PH), AnchorPoint = Vector2.new(1, 1) }, gui)
	self.panel = panel
	self.fit = new("UIScale", { Name = "Fit" }, panel)
	local body = new("Frame", { Name = "Body", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, panel)
	self.press = new("UIScale", { Name = "Press" }, body)
	self.body = body

	local card = new("Frame", {
		Name = "Card",
		BackgroundColor3 = WHITE,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
	}, body)
	round(card, UDim.new(0, 26))
	stroke(card, 4, INK, 0)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, H("2a5bd6")),
			ColorSequenceKeypoint.new(0.5, H("173a99")),
			ColorSequenceKeypoint.new(1, H("0b1638")),
		}),
	}, card)

	self.title = text(body, { name = "Title", text = "REEL IT UP!", size = UDim2.fromOffset(PW - 16, 36), pos = UDim2.fromOffset(8, 8) })
	self.depthLabel = text(body, { name = "Depth", text = commas(self.depth) .. " m", font = FONT2, color = SKY, size = UDim2.fromOffset(PW - 24, 28), pos = UDim2.fromOffset(12, 47), stroke = 2.5 })

	-- the track: open water from the dark deep (bottom) to the bright surface (top)
	local track = new("Frame", {
		Name = "Track",
		BackgroundColor3 = WHITE,
		Position = UDim2.fromOffset((PW - TW) / 2, TT),
		Size = UDim2.fromOffset(TW, TH),
		ClipsDescendants = true,
		ZIndex = 2,
	}, body)
	round(track, UDim.new(0, TW / 2))
	self.trackStroke = stroke(track, 3, WHITE, 0.35)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, H("b9fbff")),
			ColorSequenceKeypoint.new(0.12, H("61ecff")),
			ColorSequenceKeypoint.new(0.55, H("1762f4")),
			ColorSequenceKeypoint.new(1, H("08153f")),
		}),
	}, track)
	self.track = track
	local surface = new("Frame", { Name = "Surface", BackgroundColor3 = WHITE, BackgroundTransparency = 0.35, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 4), ZIndex = 3 }, track)
	self.surface = surface
	self.fill = new("Frame", { Name = "Fill", BackgroundColor3 = self.color, BackgroundTransparency = 0.55, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 0), ZIndex = 3 }, track)
	self.line = new("Frame", { Name = "Line", BackgroundColor3 = WHITE, BackgroundTransparency = 0.15, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 0), Size = UDim2.fromOffset(3, 0), ZIndex = 4 }, track)
	self.bubbles = {}
	for i = 1, self.nBubbles do
		local d = 7 + (i % 3) * 4
		local b = new("Frame", { Name = "Bubble" .. i, BackgroundTransparency = 1, Size = UDim2.fromOffset(d, d), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 4 }, track)
		round(b)
		stroke(b, 1.5, WHITE, 0.25)
		table.insert(self.bubbles, { f = b, y = TH * (i / self.nBubbles), x = 0.2 + 0.6 * ((i * 37) % 10) / 10, v = 60 + 25 * (i % 3) })
	end

	-- the fish badge (outside the track: it pops through the surface at the end)
	local badge = new("Frame", {
		Name = "Badge",
		BackgroundColor3 = self.color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(BADGE, BADGE),
		Position = UDim2.fromOffset(PW / 2, TT + TH - BADGE / 2),
		ZIndex = 6,
	}, body)
	round(badge)
	stroke(badge, 4, INK, 0)
	self.badgePop = new("UIScale", { Name = "Pop" }, badge)
	self.portraitKind = portrait(badge, info.speciesId, self.color)
	self.badge = badge

	-- the hint (first few runs) and the key chip
	R.runs += 1
	self.hint = text(body, { name = "Hint", text = "Hold to reel it up!", font = FONT2, color = WHITE, size = UDim2.fromOffset(PW - 12, 22), pos = UDim2.fromOffset(6, TT + TH + 8), stroke = 2 })
	self.hint.Visible = R.runs <= R.HINT_RUNS
	local chip = keyHint()
	self.chip = text(body, { name = "Key", text = chip or "", font = FONT2, color = GOLD, size = UDim2.fromOffset(PW - 30, 18), pos = UDim2.fromOffset(15, TT + TH + 34), stroke = 2 })
	self.chip.Visible = chip ~= nil
	if not self.hint.Visible and chip == nil then
		self.hint.Text = "Hold to reel!"
		self.hint.Visible = true
	end

	-- the splash (finish)
	self.ring = new("Frame", { Name = "Ring", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(PW / 2, TT + 18), Size = UDim2.fromOffset(30, 30), Visible = false, ZIndex = 8 }, body)
	round(self.ring)
	self.ringStroke = stroke(self.ring, 4, WHITE, 0)
	self.drops = {}
	for i = 1, (self.reduced and 0 or DROPS) do
		local d = new("Frame", { Name = "Drop" .. i, BackgroundColor3 = i % 2 == 0 and SKY or WHITE, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10), Visible = false, ZIndex = 8 }, body)
		round(d)
		table.insert(self.drops, d)
	end

	-- one big button over the whole panel (with a margin): hold or drag anywhere on it
	self.hit = new("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Selectable = false,
		Active = true,
		Position = UDim2.fromOffset(-22, -16),
		Size = UDim2.fromOffset(PW + 44, PH + 32),
		ZIndex = 20,
	}, panel)

	gui.Parent = info.parent or (Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui"))
	self:layout()
	self:draw(0, false)
	if not self.reduced then
		self.fit.Scale = self.fit.Scale * 0.6
		tween(self.fit, 0.25, { Scale = self.fitScale }, Enum.EasingStyle.Back)
	end
	return self
end

-- size and place the panel for a viewport (pixels). phone / touch: optional overrides (tests)
function Obj:layout(size, phone, touch)
	if typeof(size) ~= "Vector2" then
		local abs = self.gui.AbsoluteSize
		if abs.X >= 2 and abs.Y >= 2 then
			size = abs
		else
			local cam = Workspace.CurrentCamera
			size = cam and cam.ViewportSize or Vector2.new(1452, 804)
		end
	end
	local X, Y = math.max(size.X, 2), math.max(size.Y, 2)
	if touch == nil then
		touch = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	end
	if phone == nil then
		phone = Y <= 500 or (touch and math.min(X, Y) < 560)
	end
	local portrait = X / Y < 0.8
	local s = portrait and (X / 790) or math.min(Y / 1000, X / 1515) -- the HUD's canvas scale
	if phone then
		s *= 1.45 -- a bigger thumb target on a phone
	end
	-- clear of the screen edges (the reveal's golden border bands are 16..38 px) and never taller than
	-- 72% of the screen
	local marginX = math.floor(math.max(44, X * 0.045))
	local marginY = math.floor(math.max(44, Y * (portrait and 0.05 or 0.06)))
	s = math.min(s, Y * 0.72 / PH, (Y - marginY - 44) / PH)
	self.fitScale = s
	self.fit.Scale = s
	-- bottom-right in every layout: the middle of the shot is the water the catch comes out of
	self.panel.AnchorPoint = Vector2.new(1, 1)
	self.panel.Position = UDim2.new(1, -marginX, 1, -marginY)
	self.portrait = portrait
	-- the panel's box on the screen (pixels), for the checks
	local w, h = PW * s, PH * s
	local right = X - marginX
	local bottom = Y - marginY
	self.box = { x = right - w, y = bottom - h, w = w, h = h, hitW = (PW + 44) * s, hitH = (PH + 32) * s, scale = s, phone = phone, portrait = portrait }
	return self.box
end

local function smooth(x)
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function Obj:draw(dt, held)
	local st = self.st
	self.clock += dt
	local t = self.clock
	self.shown += (st.p - self.shown) * math.min(1, dt * 14)
	if st.done then
		self.shown = 1
	end
	local p = self.shown
	local y = (TT + TH - BADGE / 2 + 4) + ((TT + 10) - (TT + TH - BADGE / 2 + 4)) * p
	local wig, sway = 0, 0
	if not self.reduced and not st.done then
		if held then
			wig = math.sin(t * 15) * 11
			sway = math.sin(t * 9) * 3
		else
			wig = math.sin(t * 4.5) * 7
			sway = math.sin(t * 2.2) * 5
		end
	end
	self.badge.Position = UDim2.fromOffset(PW / 2 + sway, y)
	self.badge.Rotation = wig
	local inTrack = y - TT -- badge centre in track coordinates
	self.fill.Size = UDim2.new(1, 0, 0, math.max(0, TH - inTrack))
	self.line.Size = UDim2.fromOffset(3, math.max(0, inTrack - BADGE / 2 + 6))
	-- the depth runs up to 0 m
	local m = st.done and 0 or math.floor(self.depth * (1 - p) + 0.5)
	local txt = commas(m) .. " m"
	if txt ~= self.depthText then
		self.depthText = txt
		self.depthLabel.Text = txt
		if Sfx and held and t - self.tickAt > 0.085 and not st.done then
			self.tickAt = t
			pcall(Sfx.play, "tick", { pitch = 0.9 + 0.8 * p, volume = 0.45 })
		end
	end
	-- pressed look
	local look = held and "held" or "free"
	if look ~= self.heldLook then
		self.heldLook = look
		self.trackStroke.Color = held and GOLD or WHITE
		self.trackStroke.Transparency = held and 0 or 0.35
		if not self.reduced then
			tween(self.press, 0.12, { Scale = held and 0.96 or 1 })
		end
	end
	-- bubbles rise from the fish (faster while reeling)
	for _, b in ipairs(self.bubbles) do
		b.y -= dt * b.v * (held and 2.6 or 1)
		if b.y < 0 then
			b.y = math.clamp(inTrack + BADGE * 0.3, 20, TH)
			b.x = 0.2 + 0.6 * math.random()
		end
		b.f.Position = UDim2.new(b.x, math.sin(t * 3 + b.v) * 4, 0, b.y)
	end
	if self.world then
		self.world.Rate = (held and 26 or 7) * (self.q <= 3 and 0.4 or 1)
	end
end

function Obj:step(dt, held, dragPixels)
	local trackPx = self.track.AbsoluteSize.Y
	if trackPx < 2 then
		trackPx = TH * (self.fitScale or 1)
	end
	local done = R.advance(self.st, dt, held, (tonumber(dragPixels) or 0) / trackPx)
	self:draw(math.clamp(dt, 0, 0.1), held and not done)
	return done
end

-- the little splash at the surface (finish)
function Obj:celebrate()
	self.title.Text = "GOT IT!"
	self.title.TextColor3 = GOLD
	self.depthLabel.Text = "0 m"
	self.hint.Visible = false
	self.chip.Visible = false
	if Sfx then
		pcall(Sfx.play, "lock", { volume = 0.8, pitch = 1.15 })
		pcall(Sfx.play, "splash", { volume = 0.7, pitch = 1.2 })
	end
	if self.world then
		self.world.Rate = 0
		pcall(function()
			self.world:Emit(self.q <= 3 and 8 or 18)
		end)
	end
	if self.reduced then
		return
	end
	self.badgePop.Scale = 1.35
	tween(self.badgePop, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
	self.ring.Visible = true
	self.ring.Size = UDim2.fromOffset(30, 30)
	self.ringStroke.Transparency = 0
	tween(self.ring, 0.4, { Size = UDim2.fromOffset(170, 170) })
	tween(self.ringStroke, 0.4, { Transparency = 1 })
	for i, d in ipairs(self.drops) do
		local a = math.rad(-90 + (i - (DROPS + 1) / 2) * 22)
		d.Visible = true
		d.Position = UDim2.fromOffset(PW / 2, TT + 18)
		d.BackgroundTransparency = 0
		tween(d, 0.45, { Position = UDim2.fromOffset(PW / 2 + math.cos(a) * 80, TT + 18 + math.sin(a) * 70), BackgroundTransparency = 1 })
	end
end

function Obj:destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	for _, c in ipairs(self.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(self.conns)
	if self.bound then
		self.bound = false
		pcall(function()
			ContextActionService:UnbindAction(R.ACTION)
		end)
	end
	if self.worldPart then
		local part = self.worldPart
		self.worldPart, self.world = nil, nil
		pcall(function()
			part:Destroy()
		end)
	end
	pcall(function()
		self.gui:Destroy()
	end)
end

-- slide away (the dock takes over), then go
function Obj:leave()
	if self.reduced or self.destroyed then
		self:destroy()
		return
	end
	for _, c in ipairs(self.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(self.conns)
	tween(self.fit, 0.25, { Scale = (self.fitScale or 1) * 0.55 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(self.panel, 0.25, { Position = self.panel.Position + UDim2.fromOffset(0, 60) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local part = self.worldPart
	self.worldPart, self.world = nil, nil
	task.delay(0.27, function()
		pcall(function()
			self.gui:Destroy()
		end)
	end)
	if part then
		task.delay(1.2, function() -- the splash bubbles finish rising
			pcall(function()
				part:Destroy()
			end)
		end)
	end
	self.destroyed = true
end

----------------------------------------------------------------------------------------
-- the live run
----------------------------------------------------------------------------------------
local REEL_KEYS = { Enum.KeyCode.Space, Enum.KeyCode.E, Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonR2 }

function R.active()
	return current ~= nil
end

function R.cancel()
	local obj = current
	current = nil
	if obj then
		obj.cancelled = true
		obj:destroy()
	end
end

local function worldBubbles(obj, at)
	if typeof(at) ~= "Vector3" or obj.reduced then
		return
	end
	local part = Instance.new("Part")
	part.Name = "OceanReelBubbles"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(3, 0.2, 3)
	part.CFrame = CFrame.new(at)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Bubbles"
	e.Color = ColorSequence.new(WHITE, SKY)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0.55) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.5, 1.0)
	e.Speed = NumberRange.new(3, 7)
	e.SpreadAngle = Vector2.new(30, 30)
	e.Acceleration = Vector3.new(0, 5, 0)
	e.Drag = 1.5
	e.LightEmission = 0.3
	e.EmissionDirection = Enum.NormalId.Top
	e.Rate = 0
	e.Parent = part
	part.Parent = Workspace.CurrentCamera or Workspace
	obj.worldPart, obj.world = part, e
end

function R.run(info)
	R.cancel()
	info = type(info) == "table" and info or {}
	local okNew, obj = pcall(R.new, info)
	if not okNew then
		warn("[ReelUp] could not start: " .. tostring(obj))
		return "error"
	end
	current = obj
	pcall(worldBubbles, obj, info.water)

	-- input: everything is released in obj:destroy() / obj:leave() (and by R.cancel)
	local keys = {}
	local pointer, pointerMouse, lastY, drag = nil, false, 0, 0
	local function clearInput()
		table.clear(keys)
		pointer = nil
	end
	local okBind = pcall(function()
		ContextActionService:BindActionAtPriority(R.ACTION, function(_, state, input)
			if state == Enum.UserInputState.Begin then
				keys[input.KeyCode] = true
			elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				keys[input.KeyCode] = nil
			end
			return Enum.ContextActionResult.Sink
		end, false, R.PRIORITY, table.unpack(REEL_KEYS))
	end)
	obj.bound = okBind
	table.insert(obj.conns, obj.hit.InputBegan:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pointer = input
			pointerMouse = kind == Enum.UserInputType.MouseButton1
			lastY = input.Position.Y
		end
	end))
	table.insert(obj.conns, UserInputService.InputChanged:Connect(function(input)
		if not pointer then
			return
		end
		if input == pointer or (pointerMouse and input.UserInputType == Enum.UserInputType.MouseMovement) then
			local y = input.Position.Y
			if lastY - y > 0 then
				drag += lastY - y
			end
			lastY = y
		end
	end))
	table.insert(obj.conns, UserInputService.InputEnded:Connect(function(input)
		if pointer and (input == pointer or (pointerMouse and input.UserInputType == Enum.UserInputType.MouseButton1)) then
			pointer = nil
		end
	end))
	table.insert(obj.conns, UserInputService.WindowFocusReleased:Connect(clearInput))
	table.insert(obj.conns, obj.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		pcall(function()
			obj:layout()
		end)
	end))
	if Sfx then
		pcall(Sfx.play, "bubble", { volume = 0.6 })
	end

	local how = nil
	local ok, err = pcall(function()
		local last = os.clock()
		local hardStop = last + R.AUTO_AT + 1.5
		while true do
			RunService.RenderStepped:Wait()
			if obj.cancelled or current ~= obj then
				how = "cancelled"
				return
			end
			if type(info.alive) == "function" and not info.alive() then
				how = "cancelled"
				return
			end
			local now = os.clock()
			local dt = now - last
			last = now
			local held = pointer ~= nil or next(keys) ~= nil
			local d = drag
			drag = 0
			local done = obj:step(dt, held, pointer and d or 0)
			if type(info.onProgress) == "function" then
				pcall(info.onProgress, smooth(obj.shown))
			end
			if done then
				how = obj.st.how or "reeled"
				return
			end
			if now >= hardStop then
				how = "auto"
				return
			end
		end
	end)
	-- the input is let go the moment the fish is up (never trapped after it ends)
	clearInput()
	if obj.bound then
		obj.bound = false
		pcall(function()
			ContextActionService:UnbindAction(R.ACTION)
		end)
	end
	if not ok then
		warn("[ReelUp] " .. tostring(err))
		how = "error"
	end
	if how == "cancelled" or how == "error" then
		obj:destroy()
		if current == obj then
			current = nil
		end
		return how
	end
	if type(info.onProgress) == "function" then
		pcall(info.onProgress, 1)
	end
	pcall(function()
		obj:celebrate()
	end)
	local t0 = os.clock()
	while os.clock() - t0 < R.FINISH_BEAT do
		RunService.RenderStepped:Wait()
		if obj.cancelled or current ~= obj or (type(info.alive) == "function" and not info.alive()) then
			obj:destroy()
			if current == obj then
				current = nil
			end
			return "cancelled"
		end
		pcall(function()
			obj:draw(1 / 60, false)
		end)
	end
	if current == obj then
		current = nil
	end
	obj:leave()
	return how
end

return R
