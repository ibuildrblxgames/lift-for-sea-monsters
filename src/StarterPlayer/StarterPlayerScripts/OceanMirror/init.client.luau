--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanMirror (client). Phase 22, decision 5: VISIBLE NEIGHBOURS.
-- Shows the OTHER players' lifts (bar up while charging, slam + splash, the cube breaching, held,
-- lobbed / let go / carried) and pull-ups on their own lots, from the activity attributes the server
-- sets on every Player (Act, ActAt, LiftSeq, SlamAt, SlamDepth, CatchAt, GymRep, GymLevel). Purely
-- client-side; never touches the local player or his lot. See the Mirror module for how and why.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ok, err = pcall(function()
	local Ocean = ReplicatedStorage:WaitForChild("Ocean", 60)
	local scripts = script.Parent:WaitForChild("Ocean", 60)
	if not Ocean or not scripts then
		error("ReplicatedStorage.Ocean / PlayerScripts.Ocean did not arrive")
	end
	local Body = require(script:WaitForChild("Body"))
	local Mirror = require(script:WaitForChild("Mirror"))
	local Config = require(Ocean:WaitForChild("Config"))
	local Lots = require(Ocean:WaitForChild("Lots"))
	local MyLot = require(scripts:WaitForChild("MyLot"))
	local CatchMath = nil
	local cm = Ocean:FindFirstChild("CatchMath")
	if cm then
		local okCm, mod = pcall(require, cm)
		CatchMath = okCm and mod or nil
	end
	local Sfx = nil
	local sfx = scripts:FindFirstChild("Sfx")
	if sfx then
		local okSfx, mod = pcall(require, sfx)
		Sfx = okSfx and mod or nil
	end
	local mirror = Mirror.new({
		Body = Body,
		Config = Config,
		Lots = Lots,
		MyLot = MyLot,
		CatchMath = CatchMath,
		Sfx = Sfx,
		localPlayer = Players.LocalPlayer,
		loadDive = function()
			local dive, seconds = nil, nil
			local d = ReplicatedStorage:FindFirstChild("OceanDive")
			if d and d:IsA("ModuleScript") then
				dive = require(d)
			end
			local rv = ReplicatedStorage:FindFirstChild("OceanReveal")
			if rv and rv:IsA("ModuleScript") then
				local okR, reveal = pcall(require, rv)
				if okR and type(reveal) == "table" then
					seconds = tonumber(reveal.Duration)
				end
			end
			return dive, seconds
		end,
	})
	mirror:start()
end)
if not ok then
	warn("[OceanMirror] not started: " .. tostring(err))
end
