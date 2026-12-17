--!nonstrict
-- OceanMusic (client). Calm background music on the surface: the plaza, the plot, the gym, the shops.
-- One looping track at a low volume. It steps aside for any other long sound in SoundService (the
-- zone theme under water, the catch shot's soundtrack) and follows the game's sound switch
-- (Sfx.enabled, which the catch shot also turns off while it plays its own track).
-- Purely optional polish: a track that does not load just stays silent.
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local TRACK = "rbxassetid://84797507500837" -- "Calm Shore loop" (64 s, seamless)
local VOLUME = 0.22
local FADE_IN, FADE_OUT = 0.25, 1.1 -- volume per second

local Sfx = nil
task.spawn(function()
	local scripts = Players.LocalPlayer:WaitForChild("PlayerScripts", 30)
	local folder = scripts and scripts:WaitForChild("Ocean", 30)
	local module = folder and folder:WaitForChild("Sfx", 30)
	if module then
		local ok, result = pcall(require, module)
		Sfx = ok and result or nil
	end
end)

local old = SoundService:FindFirstChild("OceanPlazaMusic")
if old then
	old:Destroy()
end
local music = Instance.new("Sound")
music.Name = "OceanPlazaMusic"
music.SoundId = TRACK
music.Looped = true
music.Volume = 0
music.Parent = SoundService

-- is something else musical playing? (anything long and audible in SoundService that is not us)
local function busy()
	for _, s in ipairs(SoundService:GetChildren()) do
		if s ~= music and s:IsA("Sound") and s.IsPlaying and s.Volume > 0.03 and s.TimeLength >= 6 then
			return true
		end
	end
	return false
end

if not game:IsLoaded() then
	game.Loaded:Wait()
end
task.wait(2)

local goal = 0
local nextCheck = 0
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	if now >= nextCheck then
		nextCheck = now + 0.2
		local on = not (type(Sfx) == "table" and Sfx.enabled == false)
		goal = (on and not busy()) and VOLUME or 0
	end
	local v = music.Volume
	if v < goal then
		v = math.min(goal, v + FADE_IN * dt)
	elseif v > goal then
		v = math.max(goal, v - FADE_OUT * dt)
	end
	music.Volume = v
	if v > 0 or goal > 0 then
		if not music.IsPlaying then
			music:Resume()
			if not music.IsPlaying then
				music:Play()
			end
		end
	elseif music.IsPlaying then
		music:Pause()
	end
end)
