--!nonstrict
-- LIFT THE OCEAN! / OceanGymUI (LocalScript, StarterPlayerScripts). The pull-up bar's screen,
-- phase 10b: like the owner's reference. Bottom centre: a pink STOP button over a wide XP bar
-- ("Level 12" left, "540 / 1,000" right), "+N XP" / "+N Strength" pops by the character on every
-- rep, a "LEVEL UP!" moment, the big round purple x2 button that appears at random places, and a
-- small tag with an UPGRADE button for the next bar (Quote -> Confirm, as before). Nothing else.
--
-- The server owns every gain, every bonus and every dollar: this screen only shows the state the
-- `GymAction` event sends (GymSession:state) and sends the verbs Start, Stop, Bonus(token), Quote,
-- Buy(token), Cancel and Sync.
--
-- For the Controller: the ScreenGui is `PlayerGui.OceanGym`, created hidden.
--   .Enabled = true   -> sends "Start" (training is automatic from then on, if the server allows)
--   .Enabled = false  -> sends "Stop", cancels an open purchase, clears the screen
-- STOP sends "Stop" and turns into START; START sends "Start".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local host = player:WaitForChild("PlayerGui")
local remote = ReplicatedStorage:WaitForChild("GymAction")
if host:FindFirstChild("OceanGym") then
	return
end

----------------------------------------------------------------------------------------
-- optional helpers of the game (sound, the reduced-motion switch): never required to exist
----------------------------------------------------------------------------------------
local Sfx, CameraRig = nil, nil
task.spawn(function()
	local folder = script.Parent and script.Parent:WaitForChild("Ocean", 15)
	if not folder then
		return
	end
	local sfx = folder:FindFirstChild("Sfx")
	if sfx then
		local ok, module = pcall(require, sfx)
		Sfx = ok and module or nil
	end
	local rig = folder:FindFirstChild("CameraRig")
	if rig then
		local ok, module = pcall(require, rig)
		CameraRig = ok and module or nil
	end
end)

local function sound(name, opts)
	if type(Sfx) == "table" and type(Sfx.play) == "function" then
		pcall(Sfx.play, name, opts)
	end
end

local function calm()
	return type(CameraRig) == "table" and CameraRig.reducedMotion == true
end

----------------------------------------------------------------------------------------
-- look
----------------------------------------------------------------------------------------
local INK = Color3.fromRGB(5, 11, 36)
local WHITE = Color3.fromRGB(255, 255, 255)
local NAVY = Color3.fromRGB(11, 20, 54)
local PINK_A, PINK_B = Color3.fromRGB(255, 104, 170), Color3.fromRGB(236, 22, 110)
local GREEN_A, GREEN_B = Color3.fromRGB(190, 255, 92), Color3.fromRGB(30, 176, 40)
local SLATE_A, SLATE_B = Color3.fromRGB(122, 148, 190), Color3.fromRGB(52, 74, 122)
local CYAN_A, CYAN_B = Color3.fromRGB(96, 232, 255), Color3.fromRGB(24, 128, 255)
local PURPLE_A, PURPLE_B = Color3.fromRGB(206, 140, 255), Color3.fromRGB(124, 44, 232)
local PURPLE_INK = Color3.fromRGB(70, 16, 150)
local GOLD = Color3.fromRGB(255, 220, 74)
local GOLD_INK = Color3.fromRGB(110, 54, 0)
local XP_INK = Color3.fromRGB(18, 70, 200)
local MINT = Color3.fromRGB(171, 255, 132)
local TITLE = Enum.Font.FredokaOne
local BODY = Enum.Font.GothamBold

local ROW_W = 600 -- design pixels of the bottom cluster (scaled as a whole)
local BAR_H = 44
local GAP = 8
local STOP_W = 180
local SLOT_W = 200
local CAPTION_H = 22
local MIN_TOUCH = 44 -- real pixels

local function make(class, props, parent)
	local o = Instance.new(class)
	for key, value in pairs(props) do
		o[key] = value
	end
	o.Parent = parent
	return o
end

local function corner(parent, radius)
	return make("UICorner", { CornerRadius = radius or UDim.new(1, 0) }, parent)
end

local function stroke(parent, color, thickness, border)
	return make("UIStroke", {
		Color = color,
		Thickness = thickness,
		ApplyStrokeMode = border and Enum.ApplyStrokeMode.Border or Enum.ApplyStrokeMode.Contextual,
		LineJoinMode = Enum.LineJoinMode.Round,
	}, parent)
end

local function gradient(parent, a, b)
	return make("UIGradient", { Rotation = 90, Color = ColorSequence.new(a, b) }, parent)
end

local function label(parent, props, strokeColor, strokeSize)
	local base = {
		BackgroundTransparency = 1,
		Font = TITLE,
		TextColor3 = WHITE,
		TextSize = 24,
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}
	for key, value in pairs(props) do
		base[key] = value
	end
	local l = make("TextLabel", base, parent)
	if strokeSize ~= 0 then
		stroke(l, strokeColor or INK, strokeSize or 2.5, false)
	end
	return l
end

-- a chunky cartoon button: gradient body, ink outline, a light rim; returns button, gradient, scale
local function button(parent, name, a, b)
	local btn = make("TextButton", {
		Name = name,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Selectable = true,
	}, parent)
	corner(btn, UDim.new(0, 16))
	stroke(btn, INK, 3.5, true)
	local fill = gradient(btn, a, b)
	local rim = make("Frame", {
		Name = "Rim",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 1, -8),
	}, btn)
	corner(rim, UDim.new(0, 12))
	make("UIStroke", { Color = WHITE, Transparency = 0.6, Thickness = 2 }, rim)
	local scale = make("UIScale", {}, btn)
	return btn, fill, scale
end

local function commas(n)
	local digits = string.format("%.0f", math.max(0, math.floor(tonumber(n) or 0)))
	local out = string.reverse(digits):gsub("(%d%d%d)", "%1,")
	return (string.reverse(out):gsub("^,", ""))
end

local SUFFIX = { "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function short(n)
	n = math.max(0, tonumber(n) or 0)
	if n < 1000000 then
		return commas(n)
	end
	local index = math.min(#SUFFIX, math.floor(math.log10(n) / 3))
	local value = n / 10 ^ (index * 3)
	local text = value >= 100 and string.format("%.0f", value) or (value >= 10 and string.format("%.1f", value) or string.format("%.2f", value))
	return text .. SUFFIX[index]
end

local function outBack(u)
	local c = 1.9
	local v = u - 1
	return 1 + (c + 1) * v * v * v + c * v * v
end

local function outCubic(u)
	local v = 1 - u
	return 1 - v * v * v
end

----------------------------------------------------------------------------------------
-- the screen
----------------------------------------------------------------------------------------
local screen = make("ScreenGui", {
	Name = "OceanGym",
	Enabled = false,
	ResetOnSpawn = false,
	DisplayOrder = 34,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	IgnoreGuiInset = true,
}, nil)
pcall(function()
	screen.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
end)
screen.Parent = host

local root = make("Frame", { Name = "Safe", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, screen)
local popLayer = make("Frame", { Name = "Pops", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 2 }, root)

-- bottom cluster ---------------------------------------------------------------------------
local dock = make("Frame", {
	Name = "Dock",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -10),
	Size = UDim2.fromOffset(ROW_W, 140),
	BackgroundTransparency = 1,
	ZIndex = 3,
}, root)
local dockScale = make("UIScale", {}, dock)

local bar = make("Frame", {
	Name = "XPBar",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, 0),
	Size = UDim2.fromOffset(ROW_W, BAR_H),
	BackgroundColor3 = NAVY,
	BorderSizePixel = 0,
}, dock)
corner(bar, UDim.new(0, 14))
stroke(bar, INK, 3.5, true)
local barScale = make("UIScale", {}, bar)
local fillClip = make("Frame", {
	Name = "FillClip",
	Size = UDim2.fromScale(0, 1),
	BackgroundTransparency = 1,
	ClipsDescendants = true,
}, bar)
local fillBody = make("Frame", {
	Name = "Fill",
	Size = UDim2.fromOffset(ROW_W, BAR_H),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
}, fillClip)
corner(fillBody, UDim.new(0, 14))
local fillGradient = gradient(fillBody, CYAN_A, CYAN_B)
local gloss = make("Frame", {
	Name = "Gloss",
	Position = UDim2.fromOffset(8, 5),
	Size = UDim2.new(1, -16, 0, 9),
	BackgroundColor3 = WHITE,
	BackgroundTransparency = 0.62,
	BorderSizePixel = 0,
}, fillBody)
corner(gloss, UDim.new(1, 0))
local flash = make("Frame", {
	Name = "Flash",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = WHITE,
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 2,
}, bar)
corner(flash, UDim.new(0, 14))
local levelText = label(bar, {
	Name = "Level",
	Position = UDim2.fromOffset(16, 0),
	Size = UDim2.new(0.5, -16, 1, 0),
	TextSize = 26,
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "Level 1",
	ZIndex = 3,
}, INK, 2.5)
local xpText = label(bar, {
	Name = "XP",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 0),
	Size = UDim2.new(0.5, -16, 1, 0),
	TextSize = 24,
	TextXAlignment = Enum.TextXAlignment.Right,
	Text = "0 / 120",
	ZIndex = 3,
}, INK, 2.5)

local stopBtn, stopFill, stopScale = button(dock, "Stop", PINK_A, PINK_B)
stopBtn.AnchorPoint = Vector2.new(0.5, 0)
local stopText = label(stopBtn, { Name = "Text", Size = UDim2.fromScale(1, 1), TextSize = 38, Text = "STOP" }, INK, 3)

local upBtn, upFill, upScale = button(dock, "Upgrade", GREEN_A, GREEN_B)
upBtn.AnchorPoint = Vector2.new(1, 0)
upBtn.Visible = false
local upText = label(upBtn, {
	Name = "Text",
	Position = UDim2.fromOffset(8, 4),
	Size = UDim2.new(1, -16, 0.5, 0),
	TextSize = 22,
	Text = "UPGRADE",
}, INK, 2.5)
local upPrice = label(upBtn, {
	Name = "Price",
	Position = UDim2.new(0, 8, 0.5, -2),
	Size = UDim2.new(1, -16, 0.5, -4),
	TextSize = 24,
	TextColor3 = GOLD,
	Text = "",
}, INK, 2.5)
make("UITextSizeConstraint", { MaxTextSize = 24, MinTextSize = 10 }, upPrice)
upPrice.TextScaled = true
local caption = label(dock, {
	Name = "NextBar",
	AnchorPoint = Vector2.new(1, 1),
	Size = UDim2.fromOffset(ROW_W - STOP_W - 40, CAPTION_H),
	Font = BODY,
	TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Right,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Visible = false,
}, INK, 2)

local pill = make("Frame", {
	Name = "Boost",
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
	Size = UDim2.fromOffset(SLOT_W - 24, 46),
	Visible = false,
}, dock)
corner(pill, UDim.new(0, 14))
stroke(pill, INK, 3, true)
gradient(pill, PURPLE_A, PURPLE_B)
local pillScale = make("UIScale", {}, pill)
local pillText = label(pill, {
	Name = "Text",
	Position = UDim2.fromOffset(0, 2),
	Size = UDim2.new(1, 0, 1, -12),
	TextSize = 24,
	Text = "x2 XP",
}, PURPLE_INK, 2.5)
local pillTrack = make("Frame", {
	Name = "Left",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -6),
	Size = UDim2.new(1, -24, 0, 6),
	BackgroundColor3 = PURPLE_INK,
	BorderSizePixel = 0,
}, pill)
corner(pillTrack)
local pillFill = make("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0 }, pillTrack)
corner(pillFill)

local toast = label(root, {
	Name = "Toast",
	AnchorPoint = Vector2.new(0.5, 1),
	Size = UDim2.fromOffset(460, 30),
	Font = BODY,
	TextSize = 18,
	TextWrapped = true,
	Visible = false,
	ZIndex = 4,
}, INK, 2.5)

-- the x2 button ----------------------------------------------------------------------------
local x2Layer = make("Frame", { Name = "Bonus", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 5 }, root)
local x2 = make("TextButton", {
	Name = "X2",
	Text = "",
	AutoButtonColor = false,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(128, 128),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
	Visible = false,
	Selectable = true,
	ZIndex = 2,
}, x2Layer)
corner(x2)
stroke(x2, WHITE, 5, true)
gradient(x2, PURPLE_A, PURPLE_B)
local x2Scale = make("UIScale", { Scale = 0 }, x2)
local x2Glow = make("Frame", {
	Name = "Glow",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(128, 128),
	BackgroundColor3 = PURPLE_A,
	BackgroundTransparency = 0.6,
	BorderSizePixel = 0,
	Visible = false,
}, x2Layer)
corner(x2Glow)
local x2Ring = make("Frame", { -- the dark outline around the white ring
	Name = "Outline",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(1, 10, 1, 10),
	BackgroundTransparency = 1,
}, x2)
corner(x2Ring)
stroke(x2Ring, PURPLE_INK, 3.5, true)
-- a pointing hand made of rounded parts: dark silhouette first, white parts on top
local hand = make("Frame", {
	Name = "Hand",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.47, 0.5),
	Size = UDim2.fromScale(0.62, 0.62),
	BackgroundTransparency = 1,
	Rotation = -12,
}, x2)
local HAND_PARTS = {
	-- x, y, w, h (fractions of the hand box), rotation
	{ 0.36, 0.02, 0.19, 0.62, 0 }, -- index finger
	{ 0.53, 0.34, 0.17, 0.34, 0 }, -- middle (folded)
	{ 0.68, 0.39, 0.16, 0.30, 0 }, -- ring
	{ 0.82, 0.45, 0.14, 0.26, 0 }, -- little
	{ 0.36, 0.52, 0.60, 0.44, 0 }, -- palm
	{ 0.14, 0.50, 0.19, 0.38, -38 }, -- thumb
}
for pass = 1, 2 do
	for i, part in ipairs(HAND_PARTS) do
		local grow = pass == 1 and 0.055 or 0
		local piece = make("Frame", {
			Name = (pass == 1 and "Edge" or "Part") .. i,
			Position = UDim2.fromScale(part[1] - grow, part[2] - grow),
			Size = UDim2.fromScale(part[3] + 2 * grow, part[4] + 2 * grow),
			Rotation = part[5],
			BackgroundColor3 = pass == 1 and PURPLE_INK or WHITE,
			BorderSizePixel = 0,
			ZIndex = pass,
		}, hand)
		corner(piece, UDim.new(0.5, 0))
	end
end
local x2Badge = label(x2, {
	Name = "Badge",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.84, 0.84),
	Size = UDim2.fromScale(0.7, 0.5),
	TextSize = 50,
	Text = "x2",
	ZIndex = 4,
}, PURPLE_INK, 4)
local fxLayer = make("Frame", { Name = "Fx", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 6 }, root)

-- LEVEL UP! -------------------------------------------------------------------------------
local levelUp = make("Frame", {
	Name = "LevelUp",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Size = UDim2.fromOffset(520, 120),
	BackgroundTransparency = 1,
	Visible = false,
	ZIndex = 7,
}, root)
local levelUpScale = make("UIScale", {}, levelUp)
local levelUpTitle = label(levelUp, {
	Name = "Title",
	Size = UDim2.new(1, 0, 0, 74),
	TextSize = 64,
	Text = "LEVEL UP!",
}, INK, 4.5)
gradient(levelUpTitle, Color3.fromRGB(255, 240, 110), Color3.fromRGB(255, 150, 36))
local levelUpSub = label(levelUp, {
	Name = "Level",
	Position = UDim2.fromOffset(0, 74),
	Size = UDim2.new(1, 0, 0, 40),
	TextSize = 32,
	Text = "",
}, INK, 3)

-- the purchase confirmation ---------------------------------------------------------------
local overlay = make("TextButton", { -- a button so it swallows taps on what is behind it
	Name = "Confirm",
	Text = "",
	AutoButtonColor = false,
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = INK,
	BackgroundTransparency = 0.4,
	BorderSizePixel = 0,
	Visible = false,
	Selectable = false,
	ZIndex = 10,
}, root)
local card = make("Frame", {
	Name = "Card",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(440, 250),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
}, overlay)
corner(card, UDim.new(0, 20))
stroke(card, INK, 4, true)
gradient(card, Color3.fromRGB(26, 86, 150), Color3.fromRGB(12, 24, 66))
local cardScale = make("UIScale", {}, card)
label(card, { Name = "Title", Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 38), TextSize = 30, Text = "Upgrade the bar?" }, INK, 3)
local cardName = label(card, { Name = "Bar", Position = UDim2.fromOffset(12, 54), Size = UDim2.new(1, -24, 0, 40), TextSize = 34, TextColor3 = GOLD, Text = "" }, INK, 3)
make("UITextSizeConstraint", { MaxTextSize = 34, MinTextSize = 14 }, cardName)
cardName.TextScaled = true
local cardPrice = label(card, { Name = "Price", Position = UDim2.fromOffset(12, 98), Size = UDim2.new(1, -24, 0, 30), Font = BODY, TextSize = 22, TextColor3 = MINT, Text = "" }, INK, 2.5)
local cardGain = label(card, { Name = "Gain", Position = UDim2.fromOffset(12, 128), Size = UDim2.new(1, -24, 0, 28), Font = BODY, TextSize = 18, Text = "" }, INK, 2.5)
local noBtn, _, noScale = button(card, "Cancel", PINK_A, PINK_B)
noBtn.Position = UDim2.fromOffset(20, 172)
noBtn.Size = UDim2.fromOffset(190, 60)
label(noBtn, { Name = "Text", Size = UDim2.fromScale(1, 1), TextSize = 28, Text = "CANCEL" }, INK, 3)
local yesBtn, _, yesScale = button(card, "Buy", GREEN_A, GREEN_B)
yesBtn.Position = UDim2.fromOffset(230, 172)
yesBtn.Size = UDim2.fromOffset(190, 60)
label(yesBtn, { Name = "Text", Size = UDim2.fromScale(1, 1), TextSize = 28, Text = "BUY" }, INK, 3)

----------------------------------------------------------------------------------------
-- layout (everything hangs on the safe frame's size: phone, tablet, desktop)
----------------------------------------------------------------------------------------
local L = { w = 0, h = 0, s = 1, k = 1, dockTop = 0, x2Size = 128, rowH = 62 }

local function layout()
	local w, h = root.AbsoluteSize.X, root.AbsoluteSize.Y
	if w < 50 or h < 50 then
		return
	end
	local s = math.clamp(math.min(w / 1280, h / 640), 0.72, 1.6)
	s = math.max(0.35, math.min(s, (w - 16) / ROW_W))
	local rowH = math.max(62, math.ceil(MIN_TOUCH / s)) -- the buttons stay at least 44 real pixels tall
	local stopW = math.max(STOP_W, math.ceil(MIN_TOUCH / s))
	local dockH = BAR_H + GAP + rowH + 4 + CAPTION_H
	local rowY = dockH - BAR_H - GAP - rowH
	dockScale.Scale = s
	dock.Size = UDim2.fromOffset(ROW_W, dockH)
	stopBtn.Size = UDim2.fromOffset(stopW, rowH)
	stopBtn.Position = UDim2.new(0.5, 0, 0, rowY)
	local slotW = math.min(SLOT_W, (ROW_W - stopW) / 2 - 10)
	upBtn.Size = UDim2.fromOffset(slotW, rowH)
	upBtn.Position = UDim2.new(1, 0, 0, rowY)
	caption.Position = UDim2.new(1, -2, 0, rowY - 2)
	pill.Size = UDim2.fromOffset(slotW - 16, 46)
	pill.Position = UDim2.fromOffset(0, rowY + (rowH - 46) / 2)
	local bottom = 10
	local dockTop = h - bottom - dockH * s
	L.w, L.h, L.s, L.rowH = w, h, s, rowH
	L.k = math.clamp(math.min(w / 1280, h / 720), 0.72, 1.6) -- pops and the LEVEL UP! text
	L.dockTop = dockTop
	L.x2Size = math.floor(math.clamp(128 * math.min(w / 1280, h / 720), 110, 140) + 0.5)
	toast.Position = UDim2.fromOffset(w / 2, dockTop - 4)
	toast.Size = UDim2.fromOffset(math.min(460, w - 24), 30)
	cardScale.Scale = math.clamp(math.min((w - 24) / 440, (h - 24) / 250), 0.35, 1.2)
	levelUpScale.Scale = L.k
end

-- where the x2 button may sit: a band around the screen centre, clear of the top bar, of the
-- screen edges and of everything in the bottom cluster (the STOP row, the tag, the XP bar)
local function bonusArea()
	local size = L.x2Size
	local half = size / 2 + 8 -- (its white ring and outline)
	local w, h = L.w, L.h
	local reach = math.min(0.3 * w, 440)
	local x0 = math.max(half + 8, w / 2 - reach)
	local x1 = math.min(w - half - 8, w / 2 + reach)
	local y0 = math.max(60 + half, 0.24 * h)
	local y1 = math.min(0.68 * h, L.dockTop - 12 - half)
	if x1 < x0 then
		x0, x1 = w / 2, w / 2
	end
	if y1 < y0 then
		local middle = math.max(half + 4, math.min((60 + L.dockTop) / 2, L.dockTop - 8 - half))
		y0, y1 = middle, middle
	end
	return x0, x1, y0, y1
end

----------------------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------------------
local rng = Random.new()
local clock = 0 -- seconds this screen has been animating (advanced by the frame loop)
local state = nil -- the last GymAction state
local want = false -- the player wants to train (true on open and after START, false after STOP)
local startSentAt = -10 -- when "Start" was sent (the button shows STOP at once, before the answer)
local stopSentAt = -10 -- when "Stop" was sent (the button shows START at once)
local refreshAt = nil -- when such an optimistic button has to be checked against the server's state
local lastStopReal = -10 -- os.clock() of the last "Stop" this screen sent
local startDueAt = nil -- a "Start" that waits for the avatar to come down from the bar first
local request = nil -- a Quote is on its way
local offer, offerExpires = nil, 0 -- the quote token shown in the dialog
local order = nil -- a Buy is on its way
local resumeAfter = false -- start again when the dialog is done
local boostUntil = 0
local boostSpan = 6
local shownFill, fillQueue = 0, {}
local flashAlpha, barBump = 0, 0
local toastUntil = 0
local anims = {}
local pops, popPool = {}, {}
local lastPopSide = 1
local bonus = { token = nil, phase = "hidden", t = 0, deadline = 0, x = 0, y = 0, seen = {} }
local pressed = {} -- button -> { scale, down }
local levelUpT = nil
local frameConn = nil

local function send(verb, key)
	remote:FireServer(verb, key)
end

local function tell(text)
	if type(text) ~= "string" or text == "" then
		return
	end
	toast.Text = text
	toast.Visible = true
	toastUntil = clock + 2.4
end

local function animate(duration, fn, done)
	table.insert(anims, { t = 0, d = math.max(0.001, duration), fn = fn, done = done })
	fn(0)
end

local function boosted()
	return clock < boostUntil
end

-- the character on screen (in the safe frame's pixels), or a spot above the STOP button
local function anchorPoint()
	local fallbackX, fallbackY = L.w / 2, math.max(70, L.dockTop - 90 * L.k)
	local ok, x, y = pcall(function()
		local camera = Workspace.CurrentCamera
		local character = player.Character
		local part = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
		if not camera or not part then
			return nil
		end
		local v, onScreen = camera:WorldToViewportPoint(part.Position + Vector3.new(0, 1.2, 0))
		if not onScreen or v.Z <= 0 then
			return nil
		end
		local inset = GuiService:GetGuiInset()
		local origin = root.AbsolutePosition
		return v.X - inset.X - origin.X, v.Y - inset.Y - origin.Y
	end)
	if not ok or type(x) ~= "number" or type(y) ~= "number" then
		return fallbackX, fallbackY
	end
	return math.clamp(x, 90, math.max(90, L.w - 90)), math.clamp(y, 70, math.max(70, L.dockTop - 40))
end

local function spawnPop(text, color, ink, size, x, y, big)
	local item = table.remove(popPool)
	if not item then
		if #pops >= 12 then
			item = table.remove(pops, 1) -- (never more than a dozen on screen)
		else
			local l = label(popLayer, { Name = "Pop", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(360, 50) }, INK, 3)
			item = { label = l, stroke = l:FindFirstChildOfClass("UIStroke"), scale = make("UIScale", {}, l) }
		end
	end
	local l = item.label
	l.Text = text
	l.TextColor3 = color
	l.TextSize = math.floor(size + 0.5)
	item.stroke.Color = ink
	item.stroke.Thickness = math.max(2, size * 0.11)
	item.stroke.Transparency = 0
	l.TextTransparency = 0
	l.Rotation = calm() and 0 or rng:NextNumber(-7, 7)
	l.Visible = true
	item.t = 0
	item.d = big and 1.05 or 0.9
	item.x, item.y = x, y
	item.rise = (calm() and 26 or rng:NextNumber(58, 84)) * L.k
	item.drift = calm() and 0 or rng:NextNumber(-16, 16) * L.k
	item.big = big
	table.insert(pops, item)
end

local function repPops(rep)
	local ax, ay = anchorPoint()
	local k = L.k
	local side = lastPopSide
	lastPopSide = -lastPopSide
	local hot = rep.boosted == true
	local xp = tonumber(rep.xp) or 0
	local strength = tonumber(rep.strength) or 0
	if xp > 0 then
		local x = ax + side * rng:NextNumber(44, 92) * k
		local y = ay + rng:NextNumber(-34, 6) * k
		if hot then
			spawnPop("+" .. short(xp) .. " XP  x2", Color3.fromRGB(236, 200, 255), PURPLE_INK, 31 * k, x, y, true)
		else
			spawnPop("+" .. short(xp) .. " XP", Color3.fromRGB(214, 246, 255), XP_INK, 27 * k, x, y, false)
		end
	end
	if strength > 0 then
		local x = ax - side * rng:NextNumber(40, 86) * k
		local y = ay + rng:NextNumber(4, 40) * k
		spawnPop("+" .. short(strength) .. " Strength", GOLD, GOLD_INK, 22 * k, x, y, false)
	end
end

local function burst(x, y, count, colorA, colorB, reach)
	if calm() then
		count = math.min(count, 4)
	end
	for i = 1, count do
		local angle = (i / count) * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local distance = reach * rng:NextNumber(0.7, 1.15)
		local size = rng:NextNumber(9, 17) * L.k
		local dot = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = (i % 2 == 0) and colorA or colorB,
			BorderSizePixel = 0,
			Rotation = rng:NextNumber(0, 90),
		}, fxLayer)
		corner(dot, UDim.new(0.3, 0))
		animate(rng:NextNumber(0.4, 0.6), function(u)
			local e = outCubic(u)
			dot.Position = UDim2.fromOffset(x + math.cos(angle) * distance * e, y + math.sin(angle) * distance * e + 40 * u * u)
			dot.BackgroundTransparency = u < 0.5 and 0 or (u - 0.5) * 2
		end, function()
			dot:Destroy()
		end)
	end
end

local function ringBurst(x, y, size, color)
	local ring = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
	}, fxLayer)
	corner(ring)
	local line = stroke(ring, color, 8, true)
	animate(0.38, function(u)
		local e = outCubic(u)
		local d = size * (1 + 1.3 * e)
		ring.Size = UDim2.fromOffset(d, d)
		line.Transparency = u
		line.Thickness = 8 * (1 - u) + 1
	end, function()
		ring:Destroy()
	end)
end

-- the XP bar: a rep slides the fill, a level-up fills it, flashes and starts again
local function setBar(s, old)
	levelText.Text = "Level " .. commas(s.level)
	xpText.Text = short(s.xp) .. " / " .. short(s.needed)
	local target = math.clamp((tonumber(s.xp) or 0) / math.max(1, tonumber(s.needed) or 1), 0, 1)
	table.clear(fillQueue)
	local ups = 0
	if old and type(old.level) == "number" and s.level > old.level and s.rep then
		ups = math.min(3, s.level - old.level)
	end
	for _ = 1, ups do
		table.insert(fillQueue, { to = 1, wrap = true })
	end
	table.insert(fillQueue, { to = target })
	if not old then
		shownFill = target
		table.clear(fillQueue)
	end
end

local function showLevelUp(level)
	local ax, ay = anchorPoint()
	local y = math.clamp(ay - 150 * L.k, 70 * L.k + 40, math.max(70 * L.k + 40, L.dockTop - 80 * L.k))
	levelUp.Position = UDim2.fromOffset(math.clamp(ax, 200 * L.k, math.max(200 * L.k, L.w - 200 * L.k)), y)
	levelUpSub.Text = "Level " .. commas(level)
	levelUp.Visible = true
	levelUpT = 0
	burst(levelUp.Position.X.Offset, y, 12, GOLD, WHITE, 150 * L.k)
end

----------------------------------------------------------------------------------------
-- the x2 bonus
----------------------------------------------------------------------------------------
local function placeBonus()
	local x0, x1, y0, y1 = bonusArea()
	local bestX, bestY, bestFar = (x0 + x1) / 2, (y0 + y1) / 2, -1
	for _ = 1, 8 do
		local x, y = rng:NextNumber(x0, x1), rng:NextNumber(y0, y1)
		local far = math.abs(x - bonus.x) + math.abs(y - bonus.y)
		if far > bestFar then
			bestX, bestY, bestFar = x, y, far
		end
		if far > 0.22 * L.w then
			break -- far enough from where the last one was
		end
	end
	bonus.x, bonus.y = math.floor(bestX + 0.5), math.floor(bestY + 0.5)
	local size = L.x2Size
	x2.Size = UDim2.fromOffset(size, size)
	x2.Position = UDim2.fromOffset(bonus.x, bonus.y)
	x2Glow.Size = UDim2.fromOffset(size, size)
	x2Glow.Position = x2.Position
	x2Badge.TextSize = math.floor(size * 0.4)
end

local function hideBonus(how)
	if bonus.phase == "hidden" then
		return
	end
	if how == "now" then
		bonus.phase = "hidden"
		x2.Visible = false
		x2Glow.Visible = false
		bonus.token = nil
		return
	end
	if bonus.phase ~= "out" then
		bonus.phase = "out"
		bonus.t = 0
		bonus.tapped = how == "tap"
		x2.Active = false
	end
end

local function showBonus(token, seconds)
	table.clear(bonus.seen)
	bonus.seen[token] = true
	bonus.token = token
	bonus.deadline = clock + math.max(0.4, (tonumber(seconds) or 4) - 0.2) -- a tap needs time to reach the server
	bonus.phase = "in"
	bonus.t = 0
	placeBonus()
	x2Scale.Scale = 0
	x2.BackgroundTransparency = 0
	x2.Active = true
	x2.Visible = true
	x2Glow.Visible = not calm()
	sound("bonus")
end

local function claimBonus()
	if bonus.phase ~= "in" and bonus.phase ~= "idle" then
		return
	end
	local token = bonus.token
	if type(token) ~= "string" or not screen.Enabled then
		return
	end
	send("Bonus", token) -- the server decides; the purple pops come with its answer
	sound("boost")
	ringBurst(bonus.x, bonus.y, L.x2Size, PURPLE_A)
	burst(bonus.x, bonus.y, 14, PURPLE_A, WHITE, L.x2Size * 1.1)
	hideBonus("tap")
end

----------------------------------------------------------------------------------------
-- buttons and the purchase flow
----------------------------------------------------------------------------------------
local function closeDialog(cancelled)
	if offer and cancelled then
		send("Cancel")
	end
	request = nil
	offer = nil
	overlay.Visible = false
	if GuiService.SelectedObject == yesBtn or GuiService.SelectedObject == noBtn then
		GuiService.SelectedObject = upBtn
	end
end

-- "Stop" and "Start" as this screen sends them. After a Stop the avatar needs a moment to drop
-- from the bar before it can hop up again (TrainShow): a Start that follows closely waits for it.
local RESTART_GAP = 0.9

local function sendStop()
	lastStopReal = os.clock()
	startDueAt = nil
	send("Stop")
end

local function startNow()
	startDueAt = nil
	startSentAt = clock
	stopSentAt = -10
	refreshAt = clock + 1.25
	send("Start") -- the answer is the state; training is automatic from here if the server allows
end

local function sendStart()
	want = true
	stopSentAt = -10
	local wait = RESTART_GAP - (os.clock() - lastStopReal)
	if wait > 0 then
		startDueAt = clock + wait
	else
		startNow()
	end
end

local function resume()
	if resumeAfter and screen.Enabled then
		sendStart()
	end
	resumeAfter = false
end

-- what the big button stands for right now: training runs (STOP) or not (START)
local function shownActive()
	if request or offer or order then
		return false -- paused for the purchase
	end
	if clock - stopSentAt < 1.2 then
		return false -- "Stop" is on its way
	end
	if startDueAt then
		return true -- "Start" is about to be sent
	end
	if want and clock - startSentAt < 1.2 then
		return true -- "Start" is on its way
	end
	return state ~= nil and state.active == true
end

local function refreshButtons()
	local s = state
	local active = shownActive()
	stopText.Text = active and "STOP" or "START"
	stopFill.Color = active and ColorSequence.new(PINK_A, PINK_B) or ColorSequence.new(GREEN_A, GREEN_B)
	if s and s.nextName then
		upBtn.Visible = true
		caption.Visible = true
		upPrice.Text = tostring(s.nextCostLabel or "")
		local gain = s.nextStrengthGain and ("+" .. short(s.nextStrengthGain) .. " Strength / rep") or "a stronger bar"
		caption.Text = tostring(s.nextName) .. "  \u{00B7}  " .. gain
		upFill.Color = s.affordable and ColorSequence.new(GREEN_A, GREEN_B) or ColorSequence.new(SLATE_A, SLATE_B)
		upPrice.TextColor3 = s.affordable and GOLD or Color3.fromRGB(214, 224, 244)
	else
		upBtn.Visible = false
		caption.Visible = false
	end
end

local function showQuote(s)
	offer = s.quote
	offerExpires = clock + 14
	cardName.Text = tostring(s.nextName)
	cardPrice.Text = "Spend " .. tostring(s.nextCostLabel) .. " cash"
	local now = "+" .. short(s.strengthGain) .. " Strength / rep now"
	if s.nextStrengthGain then
		cardGain.Text = "+" .. short(s.nextStrengthGain) .. " Strength  \u{00B7}  +" .. short(s.nextXpGain or 0) .. " XP / rep   (" .. now .. ")"
	else
		cardGain.Text = "Keep your Strength and XP"
	end
	overlay.Visible = true
	if GuiService.SelectedObject then
		GuiService.SelectedObject = noBtn
	end
end

local function onStop()
	if overlay.Visible or request or order then
		return
	end
	if shownActive() then
		want = false
		startSentAt = -10
		stopSentAt = clock
		sendStop()
		refreshAt = clock + 1.25
	else
		sendStart()
	end
	sound("click")
	refreshButtons()
end

local function onUpgrade()
	local s = state
	if not s or not s.nextName or request or order or overlay.Visible then
		return
	end
	if not s.affordable then
		tell("You need " .. tostring(s.nextCostLabel) .. " for " .. tostring(s.nextName))
		sound("deny")
		return
	end
	sound("click")
	-- no purchase while a rep is being timed: stop first, ask for the price, start again afterwards
	resumeAfter = want or s.active == true
	if s.active or clock - startSentAt < 1.2 or startDueAt then
		sendStop()
	end
	startSentAt = -10
	local id = {}
	request = id
	send("Quote")
	refreshButtons()
	task.delay(5, function()
		if request == id then
			request = nil
			tell("Try the upgrade again.")
			send("Sync")
			resume()
			refreshButtons()
		end
	end)
end

local function onConfirm()
	if not overlay.Visible or not offer or order then
		return
	end
	local selected = offer
	closeDialog(false)
	if clock >= offerExpires then
		tell("That price expired. Tap UPGRADE again.")
		resume()
		refreshButtons()
		return
	end
	order = selected
	send("Buy", selected)
	refreshButtons()
	task.delay(5, function()
		if order == selected then
			order = nil
			send("Sync")
			resume()
			refreshButtons()
		end
	end)
end

local function onCancel()
	if overlay.Visible then
		closeDialog(true)
		resume()
		refreshButtons()
	end
end

local function press(btn, scale, fn)
	pressed[btn] = { scale = scale, down = false, shown = 1 }
	btn.MouseButton1Down:Connect(function()
		pressed[btn].down = true
	end)
	btn.MouseButton1Up:Connect(function()
		pressed[btn].down = false
	end)
	btn.MouseLeave:Connect(function()
		pressed[btn].down = false
	end)
	btn.Activated:Connect(function()
		pressed[btn].down = false
		pressed[btn].shown = 0.9
		fn()
	end)
end
press(stopBtn, stopScale, onStop)
press(upBtn, upScale, onUpgrade)
press(noBtn, noScale, onCancel)
press(yesBtn, yesScale, onConfirm)
x2.Activated:Connect(claimBonus)

----------------------------------------------------------------------------------------
-- the server's state
----------------------------------------------------------------------------------------
local function apply(s)
	if type(s) ~= "table" or type(s.level) ~= "number" or type(s.xp) ~= "number" or type(s.needed) ~= "number" then
		return
	end
	local old = state
	state = s
	if s.active ~= true then
		stopSentAt = -10 -- (a Stop was answered)
	end
	setBar(s, old)
	-- the boost
	local left = tonumber(s.boostLeft) or 0
	if left > 0 then
		boostUntil = clock + left
		boostSpan = math.max(left, tonumber(s.boostSeconds) or 6)
	else
		boostUntil = 0
	end
	-- a completed rep
	local rep = s.rep
	if type(rep) == "table" and screen.Enabled then
		repPops(rep)
		sound("pop", { pitch = rep.boosted and 1.18 or 1, pitchJitter = 0.09 })
		barBump = 1
		flashAlpha = rep.boosted and 0.5 or 0.38
		if old and s.level > old.level then
			showLevelUp(s.level)
		end
	end
	-- the x2 offer
	local b = s.bonus
	if type(b) == "table" and type(b.token) == "string" and s.active == true then
		if not bonus.seen[b.token] and screen.Enabled then
			showBonus(b.token, b.seconds)
		end
	elseif bonus.phase == "in" or bonus.phase == "idle" then
		hideBonus("expire") -- claimed elsewhere, run out, or training stopped
	end
	-- "Start" was refused (away from the bar, a catch to decide ...): show START at once
	if not s.active and want and not (request or offer or order) and clock - startSentAt < 1.2 and type(s.message) == "string" and s.message ~= "" then
		startSentAt = -10
	end
	-- the purchase flow
	if s.purchased or (old and old.barName ~= s.barName) then
		order = nil
		closeDialog(false)
		tell(tostring(s.barName) .. " equipped!")
		sound("reveal", { volume = 0.6 })
		resume()
	elseif type(s.message) == "string" and s.message ~= "" then
		local busy = request ~= nil or order ~= nil
		if not s.quote then
			request = nil
			order = nil
		end
		tell(s.message)
		if busy then
			resume()
		end
	end
	if offer and old and (s.nextName ~= old.nextName or s.nextCostLabel ~= old.nextCostLabel or not s.affordable or s.active) then
		closeDialog(true)
		resume()
	end
	if request and s.quote and s.nextName and s.affordable and not s.active then
		request = nil
		showQuote(s)
	end
	refreshButtons()
end

----------------------------------------------------------------------------------------
-- the frame loop (only while the screen is open)
----------------------------------------------------------------------------------------
local function step(dt)
	dt = math.clamp(tonumber(dt) or (1 / 60), 0, 0.1)
	clock = clock + dt
	if L.w < 50 then
		layout()
	end
	local quiet = calm()
	-- timelines
	for i = #anims, 1, -1 do
		local a = anims[i]
		a.t = a.t + dt
		local u = math.min(1, a.t / a.d)
		a.fn(u)
		if u >= 1 then
			table.remove(anims, i)
			if a.done then
				a.done()
			end
		end
	end
	-- button presses
	for _, p in pairs(pressed) do
		local target = p.down and 0.93 or 1
		p.shown = p.shown + (target - p.shown) * math.min(1, dt * 22)
		p.scale.Scale = p.shown
	end
	-- the XP bar
	local seg = fillQueue[1]
	if seg then
		local speed = math.max(2.2, math.abs(seg.to - shownFill) * 9)
		local d = seg.to - shownFill
		local move = speed * dt
		if math.abs(d) <= move then
			shownFill = seg.to
			table.remove(fillQueue, 1)
			if seg.wrap then
				shownFill = 0
				flashAlpha = 0.75
			end
		else
			shownFill = shownFill + (d > 0 and move or -move)
		end
	end
	fillClip.Size = UDim2.fromScale(math.clamp(shownFill, 0, 1), 1)
	local hot = boosted()
	fillGradient.Color = hot and ColorSequence.new(PURPLE_A, PURPLE_B) or ColorSequence.new(CYAN_A, CYAN_B)
	if flashAlpha > 0 then
		flashAlpha = math.max(0, flashAlpha - dt * 2.6)
	end
	flash.BackgroundTransparency = 1 - flashAlpha
	if barBump > 0 then
		barBump = math.max(0, barBump - dt * 6)
	end
	barScale.Scale = 1 + (quiet and 0 or 0.02 * math.sin(barBump * math.pi))
	-- the boost pill
	if hot then
		local left = boostUntil - clock
		pill.Visible = true
		pillText.Text = string.format("x2 XP  %.1fs", left)
		pillFill.Size = UDim2.fromScale(math.clamp(left / boostSpan, 0, 1), 1)
		pillScale.Scale = quiet and 1 or (1 + 0.03 * math.sin(clock * 9))
	elseif pill.Visible then
		pill.Visible = false
	end
	-- pops
	for i = #pops, 1, -1 do
		local item = pops[i]
		item.t = item.t + dt
		local u = item.t / item.d
		if u >= 1 then
			item.label.Visible = false
			table.remove(pops, i)
			table.insert(popPool, item)
		else
			local grow = math.min(1, item.t / 0.16)
			local size = (quiet and 1 or (0.5 + 0.5 * outBack(grow))) * (item.big and (1 + 0.06 * math.sin(clock * 16)) or 1)
			item.scale.Scale = size
			local e = outCubic(u)
			item.label.Position = UDim2.fromOffset(item.x + item.drift * e, item.y - item.rise * e)
			local fade = u < 0.65 and 0 or (u - 0.65) / 0.35
			item.label.TextTransparency = fade
			item.stroke.Transparency = fade
		end
	end
	-- LEVEL UP!
	if levelUpT then
		levelUpT = levelUpT + dt
		local t = levelUpT
		local scale, fade, lift = 1, 0, 0
		if t < 0.26 then
			scale = quiet and 1 or (0.3 + 0.7 * outBack(t / 0.26))
		elseif t > 1.15 then
			local u = math.min(1, (t - 1.15) / 0.35)
			fade = u
			lift = 30 * u
		else
			scale = 1 + (quiet and 0 or 0.03 * math.sin((t - 0.26) * 12))
		end
		levelUpScale.Scale = L.k * scale
		for _, child in ipairs({ levelUpTitle, levelUpSub }) do
			child.TextTransparency = fade
			local line = child:FindFirstChildOfClass("UIStroke")
			if line then
				line.Transparency = fade
			end
		end
		levelUpTitle.Position = UDim2.fromOffset(0, -lift)
		levelUpSub.Position = UDim2.fromOffset(0, 74 - lift)
		if t >= 1.5 then
			levelUpT = nil
			levelUp.Visible = false
		end
	end
	-- the x2 button
	if bonus.phase ~= "hidden" then
		bonus.t = bonus.t + dt
		if bonus.phase == "in" then
			local u = math.min(1, bonus.t / 0.3)
			x2Scale.Scale = quiet and u or outBack(u)
			if u >= 1 then
				bonus.phase = "idle"
				bonus.t = 0
			end
		elseif bonus.phase == "idle" then
			local left = bonus.deadline - clock
			local rate = left < 1.2 and 15 or 8
			x2Scale.Scale = quiet and 1 or (1 + 0.05 * math.sin(bonus.t * rate))
			hand.Rotation = quiet and -12 or (-12 + 6 * math.sin(bonus.t * rate * 0.5))
			if left <= 0 then
				hideBonus("expire")
			end
		elseif bonus.phase == "out" then
			local u = math.min(1, bonus.t / (bonus.tapped and 0.16 or 0.22))
			if bonus.tapped then
				x2Scale.Scale = 1 + 0.35 * u
				x2.BackgroundTransparency = u
			else
				x2Scale.Scale = 1 - outCubic(u)
			end
			if u >= 1 then
				hideBonus("now")
			end
		end
		if bonus.phase ~= "hidden" then
			local wave = (clock * 1.6) % 1
			x2Glow.Visible = not quiet and (bonus.phase == "idle" or bonus.phase == "in")
			local d = L.x2Size * (1 + 0.45 * wave)
			x2Glow.Size = UDim2.fromOffset(d, d)
			x2Glow.BackgroundTransparency = 0.55 + 0.45 * wave
		end
	end
	-- the toast and the dialog's clock
	if toast.Visible and clock >= toastUntil then
		toast.Visible = false
	end
	if offer and clock >= offerExpires then
		closeDialog(true)
		tell("That price expired. Tap UPGRADE again.")
		resume()
		refreshButtons()
	end
	if startDueAt and clock >= startDueAt then
		startDueAt = nil
		if want and screen.Enabled and not (request or offer or order) then
			startNow()
			refreshButtons()
		end
	end
	if refreshAt and clock >= refreshAt then
		refreshAt = nil
		refreshButtons() -- an optimistic STOP / START ends here if the server never answered
	end
end

local function clearScreen()
	for i = #pops, 1, -1 do
		local item = table.remove(pops, i)
		item.label.Visible = false
		table.insert(popPool, item)
	end
	for i = #anims, 1, -1 do
		local a = table.remove(anims, i)
		pcall(a.fn, 1)
		if a.done then
			pcall(a.done)
		end
	end
	hideBonus("now")
	table.clear(bonus.seen)
	levelUpT = nil
	levelUp.Visible = false
	toast.Visible = false
	pill.Visible = false
	flashAlpha, barBump = 0, 0
	boostUntil = 0
end

local warmed = false
local function open()
	layout()
	if not warmed and type(Sfx) == "table" and type(Sfx.preload) == "function" then
		warmed = true
		pcall(Sfx.preload, { "pop", "bonus", "boost", "rep" })
	end
	resumeAfter = false
	if not frameConn then
		frameConn = RunService.RenderStepped:Connect(step)
	end
	sendStart()
	refreshButtons()
end

local function close()
	if frameConn then
		frameConn:Disconnect()
		frameConn = nil
	end
	local pending = offer ~= nil or request ~= nil or order ~= nil
	closeDialog(false)
	order = nil
	if pending then
		send("Cancel") -- an open price or one on its way is dropped
	end
	want = false
	resumeAfter = false
	startSentAt = -10
	stopSentAt = -10
	refreshAt = nil
	sendStop() -- always: the server stops the reps even if our last Start is still on its way
	clearScreen()
	refreshButtons()
end

root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	layout()
	if bonus.phase ~= "hidden" then
		-- the screen turned or was resized: keep the button inside its area
		local x0, x1, y0, y1 = bonusArea()
		bonus.x, bonus.y = math.clamp(bonus.x, x0, x1), math.clamp(bonus.y, y0, y1)
		x2.Position = UDim2.fromOffset(bonus.x, bonus.y)
		x2.Size = UDim2.fromOffset(L.x2Size, L.x2Size)
	end
end)
screen:GetPropertyChangedSignal("Enabled"):Connect(function()
	if screen.Enabled then
		open()
	else
		close()
	end
end)
screen.Destroying:Connect(function()
	if frameConn then
		frameConn:Disconnect()
		frameConn = nil
	end
	pcall(send, "Stop")
end)
remote.OnClientEvent:Connect(apply)

-- (Edit preview only: the working tool that runs this script under CoreGui sets _G.OceanGymPreview
-- to reach the button handlers; in the game it is nil and nothing happens here.)
local seam = _G.OceanGymPreview
if type(seam) == "table" then
	seam.stop, seam.upgrade, seam.confirm, seam.cancel, seam.bonus = onStop, onUpgrade, onConfirm, onCancel, claimBonus
end

layout()
refreshButtons()
send("Sync")
