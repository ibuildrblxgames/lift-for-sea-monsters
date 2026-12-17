--!nonstrict
-- UPDATE ANNOUNCEMENT (client): draws the big banner the server asks for.
-- The words, the update id and the duration live in ServerScriptService.UpdateAnnouncement.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local event = ReplicatedStorage:WaitForChild("UpdateAnnouncementEvent", 60)
if not event then
	return
end

-- the HUD's typeface (Montserrat), with the same fallbacks
local function font(weight, fallback)
	local ok, f = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", weight)
	return ok and f or Font.fromEnum(fallback)
end
local HEAVY = font(Enum.FontWeight.Heavy, Enum.Font.FredokaOne)
local BOLD = font(Enum.FontWeight.ExtraBold, Enum.Font.GothamBold)
local WHITE = Color3.new(1, 1, 1)
local NAVY = Color3.fromRGB(8, 22, 58)
local CHIME = "rbxassetid://123738514119890" -- the game's own "boost" cue (sweep, then a chime)

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end

-- a text outline that keeps its own colour (a gradient on the label would tint it otherwise)
local function outline(label, color, thickness)
	local stroke = make("UIStroke", { Color = WHITE, Thickness = thickness, LineJoinMode = Enum.LineJoinMode.Round }, label)
	make("UIGradient", { Color = ColorSequence.new(color) }, stroke)
	return stroke
end

local showing = false

local function show(info)
	if showing or type(info) ~= "table" or type(info.headline) ~= "string" then
		return
	end
	showing = true
	local seconds = math.clamp(tonumber(info.seconds) or 6, 2, 20)
	local camera = workspace.CurrentCamera
	local vh = camera and camera.ViewportSize.Y or 720

	local gui = make("ScreenGui", {
		Name = "UpdateAnnouncement",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 200, -- over every panel of the game
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))

	-- a dark band across the screen that fades out towards both sides; it takes no input
	local band = make("Frame", {
		Name = "Band",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromScale(1, 0.38),
		BackgroundColor3 = Color3.fromRGB(5, 18, 46),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, gui)
	make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.22, 0),
			NumberSequenceKeypoint.new(0.78, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, band)

	local content = make("Frame", {
		Name = "Content",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.84, 0.82),
		BackgroundTransparency = 1,
	}, band)
	local pop = make("UIScale", { Scale = 0 }, content)

	local kicker = make("TextLabel", {
		Name = "Kicker",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(1, 0.28),
		FontFace = BOLD,
		Text = tostring(info.kicker or ""),
		TextColor3 = WHITE,
		TextScaled = true,
	}, content)
	outline(kicker, NAVY, math.clamp(vh * 0.006, 2, 5))

	local headline = make("TextLabel", {
		Name = "Headline",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.66),
		Size = UDim2.fromScale(1, 0.68),
		FontFace = HEAVY,
		Text = info.headline,
		TextColor3 = WHITE,
		TextScaled = true,
	}, content)
	make("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.fromRGB(255, 248, 150), Color3.fromRGB(255, 160, 24)),
	}, headline)
	outline(headline, NAVY, math.clamp(vh * 0.012, 3, 9))
	local beat = make("UIScale", { Scale = 1 }, headline)

	-- in: the band fades up and the words pop
	TweenService:Create(band, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.3 }):Play()
	TweenService:Create(pop, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	pcall(function()
		make("Sound", { Name = "Chime", SoundId = CHIME, Volume = 0.6 }, gui):Play()
	end)
	task.wait(0.55)
	event:FireServer("seen")

	-- hold: the big line breathes
	local pulse = TweenService:Create(beat, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.06 })
	pulse:Play()
	task.wait(seconds)
	pulse:Cancel()

	-- out
	TweenService:Create(pop, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.In), { Scale = 0 }):Play()
	TweenService:Create(band, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
	task.wait(0.4)
	gui:Destroy()
	showing = false
end

event.OnClientEvent:Connect(function(info)
	task.spawn(show, info)
end)

-- ask once the game has loaded and the player has had a moment to arrive
if not game:IsLoaded() then
	game.Loaded:Wait()
end
task.wait(3)
event:FireServer("ready")
