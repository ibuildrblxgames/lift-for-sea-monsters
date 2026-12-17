--!nonstrict
-- LIFT THE OCEAN! / ReelUp (client; phase 21 FLOW, reworked in phase 23 REEL). The owner: "after you
-- catch the fish ... a sliding bar at the bottom of your screen with the fish swimming, and you have to
-- slide it all the way to the top. Make it very simple." and (phase 23) "for the slider to reel it in,
-- i want the player to slide it up not just hold down and the bar goes up".
-- Between the catch reveal and the dock breach: a vertical track at the bottom-right (clear of the water
-- in the middle of the shot, where the bubbles rise and the cube will burst out) with the caught
-- creature's portrait in a badge of its rarity colour.
-- THE SLIDE: grab anywhere on the panel (or on the "Slide up" bubble beside it) and slide up: the fish
-- follows the finger / mouse (a little smoothing and a speed cap: it tugs like a reel). Let go before
-- the top and it wiggles and sinks back slowly, but never more than a little below the highest point it
-- reached (never frustrating). Holding the finger still keeps it where it is (holding does NOT reel).
-- Fallbacks: gamepad stick up (either stick) reels while pushed; W / Up / Space / E / A / RT / D-pad up
-- nudge it up on every tap and reel slowly while held (keyboard-only players are fine).
-- After 5 s without any input the reel turns by itself and the fish is ALWAYS up at 8 s (nobody can get
-- stuck). The depth counter runs up to 0 m, bubbles rise, and the finish is a little splash with the Sfx
-- tick / lock / splash cues. Presentation only: it never changes the catch (the server has decided and
-- saved it already), and the Controller skips it for AUTO lifts, the tutorial gift and a reveal that
-- could not play.
--
-- API
--   ReelUp.run(info) -> "reeled" | "auto" | "cancelled" | "error"   YIELDS (at most 8 s + 0.3 s)
--     info = { speciesId, name, tier (1..6), depth (metres), reducedMotion, water = Vector3 | nil (the
--     world point where the bubbles rise), alive = function() -> bool | nil (false ends it at once),
--     onProgress = function(p 0..1) | nil, parent = GuiObject | nil (default PlayerGui) }
--   ReelUp.cancel()           ends a running reel-up now: input unbound, GUI and bubbles gone (idempotent)
--   ReelUp.active() -> bool
--   ReelUp.new(info) -> obj   offscreen tests: obj:layout(Vector2 viewport, phone?, touch?) -> box,
--                             the input handlers obj:grabAt(y) / obj:dragTo(y) / obj:release() (pixels),
--                             obj:keyDown(code) / obj:keyUp(code), obj:setStick(code, y 0..1),
--                             obj:step(dt) -> done, obj.st, obj:celebrate(), obj:destroy()
--   ReelUp.advance(st, dt) -> done   the pure progress rule (input fields on st); ReelUp.newState()
-- Budget: one ScreenGui of ~60 GuiObjects, one Part + one ParticleEmitter in the world (CurrentCamera),
-- one RenderStepped wait loop; fewer bubbles at a low graphics level; reduced motion: no wiggle, no
-- bubbles, no animated hint, no camera push (the Controller), no pops.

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
-- the slide
R.DRAG_GAIN = 1.1 -- the fish moves this much of the track per track-length of finger travel (a bit ahead: easy)
R.FOLLOW = 14 -- per second: how fast the fish closes on the finger (the smoothing)
R.MAX_SPEED = 2.4 -- progress per second at most (the reel's tug: a flick still takes ~0.4 s)
R.OVER = 0.15 -- the finger may ask for this much past the top (so the last bit is not a crawl)
R.SLIP = 0.12 -- progress per second lost while nobody touches it (it sinks back slowly) ...
R.SLIP_MAX = 0.08 -- ... but never more than this below the highest point it reached
R.SNAP = 0.9 -- once it has been this high it pulls itself up the last bit (no fiddly finish) ...
R.SNAP_RATE = 2.2 -- ... at this many progress per second
-- the fallbacks
R.KEY_RATE = 1 / 2.6 -- progress per second while a reel key is held
R.NUDGE = 0.07 -- progress added (smoothly) by every key press
R.NUDGE_POOL = 0.3 -- at most this much queued
R.NUDGE_SPEED = 0.9 -- progress per second the queued nudges are paid out at
R.STICK_RATE = 1 / 1.4 -- progress per second with a stick pushed fully up
R.STICK_DEAD = 0.25
-- never stuck
R.AUTO_FROM = 5 -- seconds: from here on, while nobody touches it, the reel turns by itself ...
R.AUTO_AT = 8 -- ... and the fish is always up at this time (no input needed, never stuck)
R.FINISH_BEAT = 0.3 -- seconds of the splash before the dock takes over
R.ACTION = "OceanReelUp"
R.STICK_ACTION = "OceanReelUpStick"
R.PRIORITY = 3000 -- over the character controls (Space would jump, W would walk, the sticks move / turn)
R.runs = 0

local current = nil -- the running reel-up (one at a time)

----------------------------------------------------------------------------------------
-- the rule (pure)
----------------------------------------------------------------------------------------
-- input fields (set by the handlers): grab (a finger / the mouse holds the fish), target (the progress
-- the finger asks for, nil = stay), keyHeld, stick (0..1 up), pool (queued nudges), touched (any input)
function R.newState()
	return {
		t = 0, p = 0, peak = 0, done = false, how = nil, auto = false, used = 0,
		grab = false, target = nil, keyHeld = false, stick = 0, pool = 0, touched = false,
	}
end

function R.floor(st)
	return math.max(0, st.peak - R.SLIP_MAX)
end

function R.advance(st, dt)
	if st.done then
		return true
	end
	-- the clock is real time (the 8 s promise holds on a hitching client); progress steps are capped
	local real = math.max(0, tonumber(dt) or 0)
	st.t += real
	dt = math.min(real, 0.25)
	local p = st.p
	local active = false
	if st.grab then
		active = true -- a still finger holds the fish where it is (no slip, no reel)
		local goal = tonumber(st.target)
		if goal then
			local step = (goal - p) * math.min(1, dt * R.FOLLOW)
			p += math.clamp(step, -R.MAX_SPEED * dt, R.MAX_SPEED * dt)
		end
	end
	if st.keyHeld then
		active = true
		p += dt * R.KEY_RATE
	end
	local stick = tonumber(st.stick) or 0
	if stick > R.STICK_DEAD then
		active = true
		p += dt * R.STICK_RATE * math.min(1, (stick - R.STICK_DEAD) / (1 - R.STICK_DEAD))
	end
	if (tonumber(st.pool) or 0) > 0 then
		active = true
		local d = math.min(st.pool, dt * R.NUDGE_SPEED)
		st.pool -= d
		p += d
	end
	if active then
		st.used += dt
	else
		-- let go: it sinks back slowly, never below the floor
		local floor = R.floor(st)
		if p > floor then
			p = math.max(floor, p - dt * R.SLIP)
		end
		if st.t >= R.AUTO_FROM then
			-- the reel turns by itself: it reaches the top exactly at AUTO_AT
			local left = math.max(0.016, R.AUTO_AT - st.t)
			p += (1 - p) * math.min(1, dt / left)
			st.auto = true
		end
	end
	if st.peak >= R.SNAP then
		p = math.max(p, st.peak) + dt * R.SNAP_RATE
	end
	if st.t >= R.AUTO_AT then
		p = 1
		st.auto = true
	end
	p = math.clamp(p, 0, 1)
	st.p = p
	if p > st.peak then
		st.peak = p
	end
	if p >= 0.9999 then
		st.p = 1
		st.done = true
		st.how = st.touched and "reeled" or "auto"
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
local Y_LOW = TT + TH - BADGE / 2 + 4 -- the badge centre at the bottom (progress 0) ...
local Y_TOP = TT + 10 -- ... and at the surface (progress 1)
local TRAVEL = Y_LOW - Y_TOP -- design units of badge travel: one finger-length of this = the whole reel
local BW, BH, BGAP = 176, 112, 12 -- the "Slide up" bubble left of the panel
local CHEVRONS = 3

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

-- "keyboard" | "gamepad" | "touch"
local function inputKind()
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "touch"
	end
	if last.Name:find("Gamepad") then
		return "gamepad"
	end
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "touch"
	end
	return "keyboard"
end

local CHIP = {
	keyboard = "or tap W / UP",
	gamepad = "or push a stick up",
}

-- an up chevron (two bars) centred at x, y (parent units)
local function chevron(parent, name, x, y, w, color, z)
	local holder = new("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, w * 0.5),
		ZIndex = z,
	}, parent)
	local bars = {}
	for i, rot in ipairs({ -40, 40 }) do
		local bar = new("Frame", {
			Name = "Bar" .. i,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(i == 1 and 0.29 or 0.71, 0, 0.5, 0),
			Size = UDim2.new(0.62, 0, 0, math.max(4, w * 0.16)),
			Rotation = rot,
			ZIndex = z,
		}, holder)
		round(bar)
		table.insert(bars, bar)
	end
	return holder, bars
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
	self.keys = {}
	self.sticks = {}
	self.grabY, self.grabP = 0, 0
	self.hinting = true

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
	self.surface = new("Frame", { Name = "Surface", BackgroundColor3 = WHITE, BackgroundTransparency = 0.35, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 4), ZIndex = 3 }, track)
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

	-- the hint in the track (until the first input): up chevrons pulsing above the fish
	self.chevrons = {}
	for i = 1, CHEVRONS do
		local y = (Y_LOW - BADGE / 2 - 30 - TT) - (i - 1) * 58 -- track coordinates, upward from the fish
		local holder, bars = chevron(track, "Chevron" .. i, TW / 2, y, 40, WHITE, 5)
		table.insert(self.chevrons, { f = holder, bars = bars, i = i })
	end

	-- the fish badge (outside the track: it pops through the surface at the end)
	local badge = new("Frame", {
		Name = "Badge",
		BackgroundColor3 = self.color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(BADGE, BADGE),
		Position = UDim2.fromOffset(PW / 2, Y_LOW),
		ZIndex = 6,
	}, body)
	round(badge)
	self.badgeStroke = stroke(badge, 4, INK, 0)
	self.badgePop = new("UIScale", { Name = "Pop" }, badge)
	self.portraitKind = portrait(badge, info.speciesId, self.color)
	self.badge = badge
	-- a grip under the badge: "pull me" (two little up chevrons on the badge's top edge)
	self.grip = chevron(body, "Grip", PW / 2, Y_LOW - BADGE / 2 - 10, 26, GOLD, 9)

	-- the ghost finger (until the first input): a touch dot that slides from the fish to the surface
	self.ghost = new("Frame", {
		Name = "Ghost",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.3,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(PW / 2 + 22, Y_LOW),
		Size = UDim2.fromOffset(40, 40),
		ZIndex = 12,
		Visible = not self.reduced,
	}, body)
	round(self.ghost)
	self.ghostStroke = stroke(self.ghost, 3, INK, 0.2)
	self.ghostDot = new("Frame", { Name = "Dot", BackgroundColor3 = GOLD, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.45, 0.45), ZIndex = 13 }, self.ghost)
	round(self.ghostDot)

	-- under the track: the short call to action (always) and the key chip (keyboard / gamepad)
	R.runs += 1
	self.kind = inputKind()
	self.hint = text(body, { name = "Hint", text = "SLIDE UP!", font = FONT, color = WHITE, size = UDim2.fromOffset(PW - 16, 26), pos = UDim2.fromOffset(8, TT + TH + 8), stroke = 2.5 })
	local chip = CHIP[self.kind]
	self.chip = text(body, { name = "Key", text = chip and string.upper(chip) or "", font = FONT2, color = GOLD, size = UDim2.fromOffset(PW - 24, 18), pos = UDim2.fromOffset(12, TT + TH + 38), stroke = 2 })
	self.chip.Visible = chip ~= nil

	-- the "Slide up to reel it in!" bubble left of the panel (until the first input); also a grab area
	local bubble = new("TextButton", {
		Name = "Prompt",
		Text = "",
		AutoButtonColor = false,
		Selectable = false,
		Active = true,
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.12,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromOffset(-BGAP, TT + TH * 0.42),
		Size = UDim2.fromOffset(BW, BH),
		ZIndex = 14,
	}, body)
	round(bubble, UDim.new(0, 22))
	self.bubbleStroke = stroke(bubble, 3, GOLD, 0)
	local tail = new("Frame", { Name = "Tail", BackgroundColor3 = INK, BackgroundTransparency = 0.12, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(18, 18), Rotation = 45, ZIndex = 13 }, bubble)
	self.bubbleTail = tail
	self.bubbleArrow = chevron(bubble, "Arrow", 30, BH / 2, 30, GOLD, 16)
	self.bubbleTitle = text(bubble, { name = "Line1", text = "Slide up", font = FONT, color = WHITE, size = UDim2.fromOffset(BW - 62, 40), pos = UDim2.fromOffset(54, 10), z = 16, stroke = 2.5 })
	self.bubbleLine = text(bubble, { name = "Line2", text = "to reel it in!", font = FONT2, color = CREAM, size = UDim2.fromOffset(BW - 62, 30), pos = UDim2.fromOffset(54, 52), z = 16, stroke = 2 })
	self.bubbleTitle.TextXAlignment = Enum.TextXAlignment.Left
	self.bubbleLine.TextXAlignment = Enum.TextXAlignment.Left
	self.prompt = bubble
	self.promptScale = new("UIScale", { Name = "Pop" }, bubble)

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

	-- one big grab area over the whole panel (with a margin): grab anywhere and slide up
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
	self:draw(0)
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
	-- the bubble must fit left of the panel inside the left margin too
	s = math.min(s, (X - 2 * marginX) / (PW + BGAP + BW))
	self.fitScale = s
	self.fit.Scale = s
	-- bottom-right in every layout: the middle of the shot is the water the catch comes out of
	self.panel.AnchorPoint = Vector2.new(1, 1)
	self.panel.Position = UDim2.new(1, -marginX, 1, -marginY)
	self.portrait = portrait
	-- the boxes on the screen (pixels), for the checks
	local w, h = PW * s, PH * s
	local right = X - marginX
	local bottom = Y - marginY
	local left, top = right - w, bottom - h
	self.box = {
		x = left, y = top, w = w, h = h, scale = s, phone = phone, portrait = portrait,
		hit = { x = left - 22 * s, y = top - 16 * s, w = (PW + 44) * s, h = (PH + 32) * s },
		bubble = { x = left - (BGAP + BW) * s, y = top + (TT + TH * 0.42 - BH / 2) * s, w = BW * s, h = BH * s },
		badge = BADGE * s,
		travel = TRAVEL * s,
		trackX = left + (PW / 2) * s,
		lowY = top + Y_LOW * s,
		topY = top + Y_TOP * s,
	}
	return self.box
end

-- pixels of finger travel for the whole reel (the badge's own travel on the screen)
function Obj:travelPx()
	local abs = self.track.AbsoluteSize.Y
	if abs >= 2 then
		return math.max(20, abs * TRAVEL / TH)
	end
	return math.max(20, TRAVEL * (self.fitScale or 1))
end

----------------------------------------------------------------------------------------
-- input handlers (the live run wires the real events to these; the tests call them directly)
----------------------------------------------------------------------------------------
function Obj:firstInput()
	self.st.touched = true
	if not self.hinting then
		return
	end
	self.hinting = false
	for _, c in ipairs(self.chevrons) do
		c.f.Visible = false
	end
	self.ghost.Visible = false
	if self.reduced then
		self.prompt.Visible = false
	else
		tween(self.promptScale, 0.18, { Scale = 0.6 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(0.18, function()
			pcall(function()
				self.prompt.Visible = false
			end)
		end)
	end
end

-- a finger / the mouse grabs the fish at screen height y (pixels): from here the fish follows it
function Obj:grabAt(y)
	if self.st.done then
		return
	end
	self:firstInput()
	self.st.grab = true
	self.grabY = tonumber(y) or 0
	self.grabP = self.st.p
	self.st.target = self.st.p
end

-- the finger is now at screen height y (pixels): up = toward the surface
function Obj:dragTo(y)
	local st = self.st
	if not st.grab or st.done then
		return
	end
	y = tonumber(y) or self.grabY
	local want = self.grabP + (self.grabY - y) / self:travelPx() * R.DRAG_GAIN
	local floor = R.floor(st)
	if want < floor then
		-- dragged below the floor: re-anchor there, so the next move up answers at once
		self.grabY, self.grabP = y, floor
		want = floor
	end
	st.target = math.min(want, 1 + R.OVER)
end

function Obj:release()
	self.st.grab = false
	self.st.target = nil
end

function Obj:keyDown(code)
	if self.st.done then
		return
	end
	self:firstInput()
	self.keys[code or "key"] = true
	self.st.keyHeld = true
	self.st.pool = math.min(R.NUDGE_POOL, (self.st.pool or 0) + R.NUDGE)
end

function Obj:keyUp(code)
	self.keys[code or "key"] = nil
	self.st.keyHeld = next(self.keys) ~= nil
end

-- a stick's up amount (0..1; down / sideways count as 0)
function Obj:setStick(code, y)
	y = math.clamp(tonumber(y) or 0, 0, 1)
	self.sticks[code or "stick"] = y > 0 and y or nil
	local m = 0
	for _, v in pairs(self.sticks) do
		m = math.max(m, v)
	end
	if m > R.STICK_DEAD then
		self:firstInput()
	end
	self.st.stick = m
end

function Obj:releaseAll()
	self:release()
	table.clear(self.keys)
	table.clear(self.sticks)
	self.st.keyHeld = false
	self.st.stick = 0
end

function Obj:interacting()
	local st = self.st
	return st.grab or st.keyHeld or (st.stick or 0) > R.STICK_DEAD or (st.pool or 0) > 0
end

----------------------------------------------------------------------------------------
-- drawing
----------------------------------------------------------------------------------------
local function smooth(x)
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

function Obj:draw(dt)
	local st = self.st
	local held = self:interacting() and not st.done
	self.clock += dt
	local t = self.clock
	self.shown += (st.p - self.shown) * math.min(1, dt * 22)
	if st.done then
		self.shown = 1
	end
	local p = self.shown
	local y = Y_LOW + (Y_TOP - Y_LOW) * p
	local wig, sway, tug = 0, 0, 0
	if not self.reduced and not st.done then
		if held then
			-- on the line: a quick wiggle and now and then a little tug back down
			wig = math.sin(t * 15) * 9
			sway = math.sin(t * 9) * 3
			tug = math.max(0, math.sin(t * 5.5)) ^ 10 * 7
		else
			wig = math.sin(t * 4.5) * 7
			sway = math.sin(t * 2.2) * 5
		end
	end
	self.badge.Position = UDim2.fromOffset(PW / 2 + sway, y + tug)
	self.badge.Rotation = wig
	self.grip.Position = UDim2.fromOffset(PW / 2 + sway, y + tug - BADGE / 2 - 10)
	self.grip.Visible = not st.done and p < 0.97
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
	-- the hint (until the first input): chevrons pulse upward, the ghost finger slides fish -> surface
	if self.hinting then
		for _, c in ipairs(self.chevrons) do
			local a
			if self.reduced then
				a = 0.35
			else
				local phase = (t * 1.4 - (c.i - 1) * 0.22) % 1
				a = 0.15 + 0.85 * phase
			end
			for _, bar in ipairs(c.bars) do
				bar.BackgroundTransparency = a
			end
		end
		if not self.reduced then
			local cycle = (t % 1.6) / 1.6
			local k = math.clamp(cycle / 0.75, 0, 1)
			local gy = Y_LOW + (Y_TOP - Y_LOW) * smooth(k)
			self.ghost.Position = UDim2.fromOffset(PW / 2 + 26, gy)
			local fade = cycle < 0.08 and (1 - cycle / 0.08) or (cycle > 0.7 and math.min(1, (cycle - 0.7) / 0.15) or 0)
			self.ghost.BackgroundTransparency = 0.3 + 0.7 * fade
			self.ghostStroke.Transparency = 0.2 + 0.8 * fade
			self.ghostDot.BackgroundTransparency = fade
			self.promptScale.Scale = 1 + 0.04 * math.sin(t * 5)
		end
	end
	-- pressed look
	local look = held and "held" or "free"
	if look ~= self.heldLook then
		self.heldLook = look
		self.trackStroke.Color = held and GOLD or WHITE
		self.trackStroke.Transparency = held and 0 or 0.35
		self.badgeStroke.Color = held and GOLD or INK
		if not self.reduced then
			tween(self.press, 0.12, { Scale = held and 0.97 or 1 })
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

function Obj:step(dt)
	local done = R.advance(self.st, dt)
	if done then
		self:releaseAll()
	end
	self:draw(math.clamp(tonumber(dt) or 0, 0, 0.1))
	return done
end

-- the little splash at the surface (finish)
function Obj:celebrate()
	self.title.Text = "GOT IT!"
	self.title.TextColor3 = GOLD
	self.depthLabel.Text = "0 m"
	self.hint.Visible = false
	self.chip.Visible = false
	self.prompt.Visible = false
	self.grip.Visible = false
	self.ghost.Visible = false
	for _, c in ipairs(self.chevrons) do
		c.f.Visible = false
	end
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

local function unbind(self)
	if self.bound then
		self.bound = false
		pcall(function()
			ContextActionService:UnbindAction(R.ACTION)
		end)
		pcall(function()
			ContextActionService:UnbindAction(R.STICK_ACTION)
		end)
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
	self:releaseAll()
	unbind(self)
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
	self:releaseAll()
	unbind(self)
	self.hit.Active = false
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
local REEL_KEYS = {
	Enum.KeyCode.W, Enum.KeyCode.Up, Enum.KeyCode.Space, Enum.KeyCode.E,
	Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonR2, Enum.KeyCode.DPadUp,
}
local STICKS = { Enum.KeyCode.Thumbstick1, Enum.KeyCode.Thumbstick2 }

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

-- wire the real input to the handlers (everything is released in obj:destroy() / obj:leave())
function Obj:wire()
	local obj = self
	local pointer, pointerMouse = nil, false
	obj.pointer = function()
		return pointer
	end
	local function drop()
		pointer = nil
		obj:release()
	end
	local okBind = pcall(function()
		ContextActionService:BindActionAtPriority(R.ACTION, function(_, state, input)
			if state == Enum.UserInputState.Begin then
				obj:keyDown(input.KeyCode)
			elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				obj:keyUp(input.KeyCode)
			end
			return Enum.ContextActionResult.Sink
		end, false, R.PRIORITY, table.unpack(REEL_KEYS))
		ContextActionService:BindActionAtPriority(R.STICK_ACTION, function(_, state, input)
			if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				obj:setStick(input.KeyCode, 0)
			else
				-- the stick's Y is +1 when pushed up
				obj:setStick(input.KeyCode, input.Position.Y)
			end
			return Enum.ContextActionResult.Sink
		end, false, R.PRIORITY, table.unpack(STICKS))
	end)
	obj.bound = true -- unbind is safe either way
	if not okBind then
		warn("[ReelUp] keys / sticks not bound (slide still works)")
	end
	local function begin(input)
		local kind = input.UserInputType
		if pointer then
			return -- one finger at a time
		end
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pointer = input
			pointerMouse = kind == Enum.UserInputType.MouseButton1
			obj:grabAt(input.Position.Y)
		end
	end
	table.insert(obj.conns, obj.hit.InputBegan:Connect(begin))
	table.insert(obj.conns, obj.prompt.InputBegan:Connect(begin))
	table.insert(obj.conns, UserInputService.InputChanged:Connect(function(input)
		if not pointer then
			return
		end
		if input == pointer or (pointerMouse and input.UserInputType == Enum.UserInputType.MouseMovement) then
			obj:dragTo(input.Position.Y)
		end
	end))
	table.insert(obj.conns, UserInputService.InputEnded:Connect(function(input)
		if pointer and (input == pointer or (pointerMouse and input.UserInputType == Enum.UserInputType.MouseButton1)) then
			drop()
		end
	end))
	table.insert(obj.conns, UserInputService.WindowFocusReleased:Connect(function()
		pointer = nil
		obj:releaseAll()
	end))
	table.insert(obj.conns, obj.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		pcall(function()
			obj:layout()
		end)
	end))
	-- a finger the system took away (a call, a gesture) ends the grab too
	obj.pollPointer = function()
		if pointer then
			local s = pointer.UserInputState
			if s == Enum.UserInputState.End or s == Enum.UserInputState.Cancel then
				drop()
			end
		end
	end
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
	local okWire, wireErr = pcall(obj.wire, obj)
	if not okWire then
		warn("[ReelUp] input: " .. tostring(wireErr)) -- (the idle auto-complete still brings it up)
	end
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
			if obj.pollPointer then
				obj.pollPointer()
			end
			local done = obj:step(dt)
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
	obj:releaseAll()
	unbind(obj)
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
			obj:draw(1 / 60)
		end)
	end
	if current == obj then
		current = nil
	end
	obj:leave()
	return how
end

return R
