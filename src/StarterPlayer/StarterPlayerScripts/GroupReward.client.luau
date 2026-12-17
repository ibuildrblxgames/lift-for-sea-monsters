--!nonstrict
-- GROUP REWARD (client): 15 seconds after joining, a pop-up offers one free 100x Luck Slam for
-- joining the group. Never shown again once the reward is claimed on this account.
-- The group id and the grant live in ServerScriptService.GroupReward.

local DELAY = 15 -- seconds after the game has loaded
local SLAM_ICON = "rbxassetid://103281115238502" -- the Lucky Shop's Slams icon (lucky dumbbell)
local GIFT_ICON = "rbxassetid://108441295342537" -- the Lucky Shop's gift icon
local CHIME = "rbxassetid://123738514119890" -- the game's "boost" cue

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer

-- nothing happens until the game has loaded and the delay has passed
if not game:IsLoaded() then
	game.Loaded:Wait()
end
task.spawn(function()
	pcall(ContentProvider.PreloadAsync, ContentProvider, { SLAM_ICON, GIFT_ICON })
end)
task.wait(DELAY)
local remote = ReplicatedStorage:WaitForChild("GroupReward", 60)
if not remote then
	return
end

local function ask(action)
	local ok, answer = pcall(remote.InvokeServer, remote, action)
	if ok and type(answer) == "table" then
		return answer
	end
	return { status = "CheckFailed" }
end

-- the profile may still be loading (the server answers NotReady until then)
local info
for _ = 1, 20 do
	info = ask("status")
	if info.status ~= "NotReady" and info.status ~= "Busy" and info.status ~= "CheckFailed" then
		break
	end
	task.wait(3)
end
if not info or info.status ~= "Open" then
	return -- already claimed, or the server never answered
end
local groupId = info.groupId
local member = info.member == true

----------------------------------------------------------------------------------------
-- look
----------------------------------------------------------------------------------------
local function font(weight, fallback)
	local ok, f = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", weight)
	return ok and f or Font.fromEnum(fallback)
end
local HEAVY = font(Enum.FontWeight.Heavy, Enum.Font.FredokaOne)
local BOLD = font(Enum.FontWeight.ExtraBold, Enum.Font.GothamBold)
local WHITE = Color3.new(1, 1, 1)
local NAVY = Color3.fromRGB(8, 22, 58)
local RGB = Color3.fromRGB
local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, RGB(255, 70, 110)),
	ColorSequenceKeypoint.new(0.17, RGB(255, 170, 40)),
	ColorSequenceKeypoint.new(0.34, RGB(255, 240, 70)),
	ColorSequenceKeypoint.new(0.5, RGB(90, 240, 120)),
	ColorSequenceKeypoint.new(0.67, RGB(60, 200, 255)),
	ColorSequenceKeypoint.new(0.84, RGB(170, 100, 255)),
	ColorSequenceKeypoint.new(1, RGB(255, 70, 110)),
})

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

local function corner(obj, r)
	return make("UICorner", { CornerRadius = UDim.new(r, 0) }, obj)
end

local function gradient(obj, a, b, rotation)
	return make("UIGradient", { Rotation = rotation or 90, Color = ColorSequence.new(a, b) }, obj)
end

-- a border around a frame
local function border(obj, color, thickness)
	return make("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Round }, obj)
end

-- an outline around text that keeps its colour under a text gradient
local function textOutline(label, color, thickness)
	local s = make("UIStroke", { Color = WHITE, Thickness = thickness, LineJoinMode = Enum.LineJoinMode.Round }, label)
	make("UIGradient", { Color = ColorSequence.new(color) }, s)
	return s
end

local function forever(obj, seconds, goal, style, reverse)
	local t = TweenService:Create(obj, TweenInfo.new(seconds, style or Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, reverse == true), goal)
	t:Play()
	return t
end

local loops = {}
local function loop(t)
	table.insert(loops, t)
	return t
end

----------------------------------------------------------------------------------------
-- the pop-up
----------------------------------------------------------------------------------------
local gui = make("ScreenGui", {
	Name = "GroupReward",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 150, -- over the game's panels, under the update banner (200)
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

local shade = make("TextButton", { -- dims the game; a tap outside the card does nothing
	Name = "Shade",
	Text = "",
	AutoButtonColor = false,
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
}, gui)

local card = make("Frame", {
	Name = "Card",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.7, 0.7),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
}, gui)
make("UIAspectRatioConstraint", { AspectRatio = 1.75 }, card)
make("UISizeConstraint", { MaxSize = Vector2.new(720, 412) }, card)
corner(card, 0.09)
make("UIGradient", {
	Rotation = 90,
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, RGB(92, 48, 200)),
		ColorSequenceKeypoint.new(0.55, RGB(34, 52, 170)),
		ColorSequenceKeypoint.new(1, RGB(12, 26, 86)),
	}),
}, card)
-- the spinning rainbow rim
local rim = border(card, WHITE, 6)
local rimColors = make("UIGradient", { Color = RAINBOW }, rim)
loop(forever(rimColors, 3, { Rotation = 360 }))
local pop = make("UIScale", { Scale = 0 }, card)

-- left: the slam icon on a burst of light
local stage = make("Frame", {
	Name = "Prize",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.25, 0.53),
	Size = UDim2.fromScale(0.42, 0.9),
	BackgroundTransparency = 1,
}, card)
make("UIAspectRatioConstraint", { AspectRatio = 1 }, stage)

local rays = make("Frame", {
	Name = "Rays",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(1.08, 1.08), -- stays inside the card while it spins
	BackgroundTransparency = 1,
}, stage)
for i = 0, 7 do
	local ray = make("Frame", {
		Name = "Ray",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.16, 1),
		Rotation = i * 22.5,
		BackgroundColor3 = i % 2 == 0 and RGB(255, 236, 120) or RGB(255, 170, 230),
		BorderSizePixel = 0,
	}, rays)
	make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.22, 0.5),
			NumberSequenceKeypoint.new(0.5, 0.1),
			NumberSequenceKeypoint.new(0.78, 0.5),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, ray)
end
loop(forever(rays, 9, { Rotation = 360 }))

local glow = make("Frame", {
	Name = "Glow",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.78, 0.78),
	BackgroundColor3 = RGB(255, 230, 120),
	BackgroundTransparency = 0.55,
	BorderSizePixel = 0,
}, stage)
corner(glow, 0.5)
local core = make("Frame", {
	Name = "Core",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.56, 0.56),
	BackgroundColor3 = RGB(255, 250, 210),
	BackgroundTransparency = 0.35,
	BorderSizePixel = 0,
}, stage)
corner(core, 0.5)
loop(forever(glow, 0.9, { Size = UDim2.fromScale(0.86, 0.86) }, Enum.EasingStyle.Sine, true))

local icon = make("ImageLabel", {
	Name = "Slam",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.48),
	Size = UDim2.fromScale(0.92, 0.92),
	BackgroundTransparency = 1,
	Image = SLAM_ICON,
	ScaleType = Enum.ScaleType.Fit,
	Rotation = -7,
}, stage)
loop(forever(icon, 1.1, { Rotation = 7, Position = UDim2.fromScale(0.5, 0.44) }, Enum.EasingStyle.Sine, true))

-- the "100x" sticker on the prize
local badge = make("TextLabel", {
	Name = "Badge",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.74, 0.86),
	Size = UDim2.fromScale(0.5, 0.2),
	Rotation = -10,
	BackgroundColor3 = WHITE,
	FontFace = HEAVY,
	Text = "100x",
	TextColor3 = WHITE,
	TextScaled = true,
}, stage)
corner(badge, 0.5)
gradient(badge, RGB(255, 110, 200), RGB(150, 60, 255))
border(badge, NAVY, 3)
make("UIStroke", { Color = NAVY, Thickness = 2.5 }, badge)
make("UIPadding", { PaddingTop = UDim.new(0.14, 0), PaddingBottom = UDim.new(0.14, 0) }, badge)
loop(forever(make("UIScale", { Scale = 1 }, badge), 0.5, { Scale = 1.1 }, Enum.EasingStyle.Sine, true))

-- sparkles around the prize (little diamonds that twinkle)
local sparkleSpots = { { 0.12, 0.18 }, { 0.9, 0.12 }, { 0.05, 0.7 }, { 0.95, 0.55 }, { 0.3, 0.95 }, { 0.55, 0.04 } }
for i, spot in ipairs(sparkleSpots) do
	local s = make("Frame", {
		Name = "Sparkle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(spot[1], spot[2]),
		Size = UDim2.fromScale(i % 2 == 0 and 0.06 or 0.045, i % 2 == 0 and 0.06 or 0.045),
		Rotation = 45,
		BackgroundColor3 = i % 3 == 0 and RGB(255, 180, 240) or RGB(255, 248, 190),
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
	}, stage)
	task.delay(i * 0.17, function()
		if s.Parent then
			loop(forever(s, 0.6, { BackgroundTransparency = 0, Rotation = 135 }, Enum.EasingStyle.Sine, true))
		end
	end)
end

-- the gift box sticker in the corner
local gift = make("ImageLabel", {
	Name = "Gift",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.05, 0.08),
	Size = UDim2.fromScale(0.15, 0.15),
	BackgroundTransparency = 1,
	Image = GIFT_ICON,
	ScaleType = Enum.ScaleType.Fit,
	Rotation = -14,
}, card)
make("UIAspectRatioConstraint", { AspectRatio = 1 }, gift)
loop(forever(gift, 0.7, { Rotation = -4 }, Enum.EasingStyle.Sine, true))

-- right: the words
local function text(name, props)
	local t = make("TextLabel", {
		Name = name,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		TextColor3 = WHITE,
		TextScaled = true,
		FontFace = BOLD,
	}, card)
	for k, v in pairs(props) do
		t[k] = v
	end
	return t
end

local COLUMN = 0.7

-- "FREE GIFT" on a rainbow ribbon
local ribbon = make("Frame", {
	Name = "Ribbon",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(COLUMN, 0.15),
	Size = UDim2.fromScale(0.34, 0.13),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
}, card)
corner(ribbon, 0.5)
local ribbonColors = make("UIGradient", { Color = RAINBOW }, ribbon)
loop(forever(ribbonColors, 2.4, { Offset = Vector2.new(1, 0) }))
border(ribbon, NAVY, 3)
local kicker = make("TextLabel", {
	Name = "Kicker",
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	FontFace = HEAVY,
	Text = "FREE GIFT",
	TextColor3 = WHITE,
	TextScaled = true,
}, ribbon)
make("UIPadding", { PaddingTop = UDim.new(0.15, 0), PaddingBottom = UDim.new(0.15, 0) }, kicker)
make("UIStroke", { Color = NAVY, Thickness = 2.5 }, kicker)

local headline = text("Headline", {
	Position = UDim2.fromScale(COLUMN, 0.395),
	Size = UDim2.fromScale(0.56, 0.3),
	FontFace = HEAVY,
	Text = "1 FREE 100x\nLUCK SLAM",
})
gradient(headline, RGB(255, 250, 160), RGB(255, 150, 20))
textOutline(headline, NAVY, 5)
local beat = make("UIScale", { Scale = 1 }, headline)

local sub = text("Sub", {
	Position = UDim2.fromScale(COLUMN, 0.625),
	Size = UDim2.fromScale(0.54, 0.12),
	TextWrapped = true,
	TextColor3 = RGB(209, 249, 255),
	Text = member and "Thanks for being in the group!\nEpic or better guaranteed." or "Join our group to claim it!\nEpic or better guaranteed.",
})
textOutline(sub, NAVY, 2)

local button = make("TextButton", {
	Name = "Action",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(COLUMN, 0.83),
	Size = UDim2.fromScale(0.42, 0.18),
	BackgroundColor3 = WHITE,
	AutoButtonColor = false,
	FontFace = HEAVY,
	Text = member and "CLAIM" or "JOIN GROUP",
	TextColor3 = WHITE,
	TextScaled = true,
}, card)
corner(button, 0.3)
gradient(button, RGB(160, 255, 120), RGB(17, 196, 122))
make("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }, button)
border(button, NAVY, 3)
make("UIStroke", { Color = NAVY, Thickness = 2.5 }, button)
local press = make("UIScale", { Scale = 1 }, button)

local close = make("TextButton", {
	Name = "Close",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.965, 0.06),
	Size = UDim2.fromScale(0.1, 0.17),
	BackgroundColor3 = WHITE,
	AutoButtonColor = false,
	FontFace = HEAVY,
	Text = "X",
	TextColor3 = WHITE,
	TextScaled = true,
}, card)
make("UIAspectRatioConstraint", { AspectRatio = 1 }, close)
corner(close, 0.5)
gradient(close, RGB(255, 130, 120), RGB(234, 35, 56))
make("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0) }, close)
border(close, NAVY, 3)
make("UIStroke", { Color = NAVY, Thickness = 2 }, close)

-- in
TweenService:Create(shade, TweenInfo.new(0.25), { BackgroundTransparency = 0.45 }):Play()
TweenService:Create(pop, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
pcall(function()
	make("Sound", { Name = "Chime", SoundId = CHIME, Volume = 0.55 }, gui):Play()
end)
loop(forever(beat, 0.7, { Scale = 1.05 }, Enum.EasingStyle.Sine, true))
local buttonPulse = loop(forever(press, 0.55, { Scale = 1.06 }, Enum.EasingStyle.Sine, true))

local closing = false
local function dismiss()
	if closing then
		return
	end
	closing = true
	TweenService:Create(pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 }):Play()
	TweenService:Create(shade, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
	task.wait(0.35)
	for _, t in ipairs(loops) do
		t:Cancel()
	end
	gui:Destroy()
end

local function say(message, color)
	sub.Text = message
	sub.TextColor3 = color or RGB(209, 249, 255)
end

local ORANGE = RGB(255, 200, 130)

local function claim()
	local answer = ask("claim")
	local s = answer.status
	if s == "Granted" then
		headline.Text = "SLAM\nCLAIMED!"
		say("Your free 100x Luck Slam is ready!", RGB(255, 245, 158))
		button.Text = "AWESOME!"
		TweenService:Create(glow, TweenInfo.new(0.4, Enum.EasingStyle.Back), { BackgroundTransparency = 0.25 }):Play()
		pcall(function()
			make("Sound", { Name = "Claimed", SoundId = CHIME, Volume = 0.7, PlaybackSpeed = 1.25 }, gui):Play()
		end)
		return "done"
	elseif s == "Claimed" then
		say("You already claimed this reward.")
		button.Text = "OK"
		return "done"
	elseif s == "NotMember" then
		say("You're not in the group yet.\nJoin, then tap again!", ORANGE)
	elseif s == "SaveFailed" then
		say("Saving is having trouble.\nTry again in a moment.", ORANGE)
	else
		say("Couldn't check right now.\nTry again in a moment.", ORANGE)
	end
	return "retry"
end

local busy, finished = false, false
button.Activated:Connect(function()
	if finished then
		dismiss()
		return
	end
	if busy then
		return
	end
	busy = true

	if not member then
		button.Text = "..."
		local ok, result = pcall(function()
			return game:GetService("GroupService"):PromptJoinAsync(groupId)
		end)
		if ok and (result == Enum.GroupMembershipStatus.Joined or result == Enum.GroupMembershipStatus.AlreadyMember) then
			member = true
		elseif ok and result == Enum.GroupMembershipStatus.JoinRequestPending then
			say("Your join request is pending.\nCome back once you're accepted!", ORANGE)
			button.Text = "JOIN GROUP"
			busy = false
			return
		elseif not ok then
			-- the prompt is unavailable here: the player can join from the game's page and tap again
			say("Join Bold Pixel Studios from the\ngame's page, then tap CLAIM!", ORANGE)
			button.Text = "CLAIM"
			member = true -- the next tap asks the server, which checks for real
			busy = false
			return
		else
			button.Text = "JOIN GROUP" -- closed the prompt without joining
			busy = false
			return
		end
	end

	button.Text = "..."
	if claim() == "done" then
		finished = true
		buttonPulse:Cancel()
	elseif button.Text == "..." then
		button.Text = "CLAIM"
	end
	busy = false
end)

close.Activated:Connect(dismiss)
