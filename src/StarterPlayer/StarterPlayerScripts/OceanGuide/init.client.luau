--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanGuide (LocalScript, StarterPlayerScripts). Phase 22: a ground guide
-- for NEW players on their own lot. Glowing chevrons on the floor lead from the player's feet to
-- where to go next, with a floating label there and one small hint line:
--   1  no catch yet                      -> the slam bar's feet ring  ("Lift here!")
--   2  a catch, never trained            -> the PULL-UPS pad          ("Train here!")
--   3  the wallet first covers the cheapest bait or the next pull-up bar, nothing bought yet
--                                        -> the bait stall's pad      ("Buy bait!")
--                                        -> the PULL-UPS pad          ("Upgrade!": its screen has UPGRADE)
--   It ends for the session at the first purchase. A returning player whose first snapshot shows
--   progress (a purchase, EXPERIENCED_CATCHES catches, gym level EXPERIENCED_GYM_LEVEL) never sees it.
-- Read-only: listens to the server's Snapshot / Result / Notice and the gym's GymAction (never sends
-- anything but one Sync if no Snapshot has come after a while), reads MyLot / the pier, asks the
-- screens whether they are open. All parts are made on this client under its own Camera (never
-- replicated: no other player sees them); the hint is its own ScreenGui "OceanGuide" (never HUD).
-- Hidden while a lift / show / catch decision / carry runs, while the camera is scripted, and while
-- the gym, Bait Shop, aquarium, Lucky Shop or a HUD panel is open. Reduced motion: static chevrons.
-- Studio only: ReplicatedStorage.Ocean:SetAttribute("GuideTest", 1 | 2 | 3) on the CLIENT forces that
-- step's look (3 = both targets) whatever the progress; 0 / nil = normal.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Logic = require(script:WaitForChild("GuideLogic"))
local World = require(script:WaitForChild("GuideWorld"))
local Runtime = require(script:WaitForChild("GuideRuntime"))

local OceanScripts = script.Parent:WaitForChild("Ocean", 30)
local MyLot = nil
if OceanScripts then
	local ok, mod = pcall(require, OceanScripts:WaitForChild("MyLot", 30))
	MyLot = ok and mod or nil
end
if not MyLot then
	warn("[OceanGuide] MyLot is missing: no guide")
	return
end
local Cash = nil
do
	local ok, mod = pcall(require, Ocean:WaitForChild("Cash", 30))
	Cash = ok and mod or nil
end

local Net = Ocean:WaitForChild("Net", 60)
if not Net then
	return
end
local SnapshotEv = Net:WaitForChild("Snapshot", 30)
local ResultEv = Net:WaitForChild("Result", 30)
local NoticeEv = Net:WaitForChild("Notice", 30)
local SyncEv = Net:WaitForChild("Sync", 30)
if not SnapshotEv then
	return
end

local isStudio = RunService:IsStudio()
local state = Logic.newState()
local snapAt = 0
local conns = {}
local runtime = nil
local finished = false

----------------------------------------------------------------------------------------
-- the screens and shows (all optional, all pcall'd; modules are the Controller's own copies)
----------------------------------------------------------------------------------------
local mods = {}
local function loadMods()
	for _, name in ipairs({ "BaitShop", "TankPanel", "LuckyShop", "HUD", "CameraRig" }) do
		local m = OceanScripts and OceanScripts:FindFirstChild(name)
		if m and m:IsA("ModuleScript") then
			local ok, mod = pcall(require, m)
			if ok and type(mod) == "table" then
				mods[name] = mod
			end
		end
	end
end
local function ask(modName, fnName)
	local mod = mods[modName]
	local fn = mod and mod[fnName]
	if type(fn) == "function" then
		local ok, v = pcall(fn)
		return ok and v == true
	end
	return false
end

local function calm()
	local rig = mods.CameraRig
	if type(rig) == "table" and rig.reducedMotion == true then
		return true
	end
	local hud = mods.HUD
	if type(hud) == "table" and hud.reducedMotion == true then
		return true
	end
	local ok, v = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	return ok and v == true
end

local gui = player:WaitForChild("PlayerGui")
local BUSY_ACTS = { charge = true, lift = true, carry = true }

local function busy()
	local cam = Workspace.CurrentCamera
	if cam and cam.CameraType == Enum.CameraType.Scriptable then
		return true -- a lift / dive / reveal / dock show, the tank camera
	end
	local f = state.facts
	if f and (f.pending or f.busy) then
		return true -- a lift on its way, a catch to decide or being carried
	end
	if BUSY_ACTS[player:GetAttribute("Act")] then
		return true
	end
	local gym = gui:FindFirstChild("OceanGym")
	if gym and gym:IsA("ScreenGui") and gym.Enabled then
		return true
	end
	return ask("BaitShop", "isOpen") or ask("TankPanel", "isOpen") or ask("LuckyShop", "isOpen") or ask("HUD", "isPanelOpen")
end

----------------------------------------------------------------------------------------
-- the world
----------------------------------------------------------------------------------------
local character, root = nil, nil
local function bindCharacter(c)
	character = c
	root = nil
	if c then
		task.spawn(function()
			local r = c:WaitForChild("HumanoidRootPart", 10)
			if character == c then
				root = r
			end
		end)
	end
end
table.insert(conns, player.CharacterAdded:Connect(bindCharacter))
bindCharacter(player.Character)

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
rayParams.IgnoreWater = true
local exclude = {}
local function heightAt(x, z)
	table.clear(exclude)
	if runtime and runtime.folder then
		table.insert(exclude, runtime.folder)
	end
	if character then
		table.insert(exclude, character)
	end
	rayParams.FilterDescendantsInstances = exclude
	local hit = Workspace:Raycast(Vector3.new(x, 4, z), Vector3.new(0, -14, 0), rayParams)
	return hit and hit.Position.Y or nil
end

local function liveWallet()
	local f = state.facts
	if not (f and f.coins) then
		return nil
	end
	if Cash and type(Cash.settle) == "function" then
		local ok, wallet = pcall(Cash.settle, f.coins, f.rate, (os.clock() - snapAt) * 1000, f.milli)
		if ok and type(wallet) == "string" then
			return wallet
		end
	end
	return f.coins
end

----------------------------------------------------------------------------------------
-- the loop
----------------------------------------------------------------------------------------
local FORCED = { [1] = { "bar" }, [2] = { "gym" }, [3] = { "bait", "upgrade" } }
local acc = 1
local heart = nil
local calmNow = false

local function finish()
	if finished then
		return
	end
	finished = true
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	if heart then
		heart:Disconnect()
		heart = nil
	end
	if runtime then
		runtime:destroy()
		runtime = nil
	end
end

local function evaluate()
	local forced = isStudio and FORCED[Ocean:GetAttribute("GuideTest")] or nil
	if state.finished and not isStudio then
		finish() -- (Studio keeps listening so GuideTest can still be tried after the max stats)
		return
	end
	calmNow = calm()
	local keys
	if forced then
		keys = forced
	elseif state.finished then
		keys = {}
	else
		local wallet = liveWallet()
		keys = Logic.targets(state, function(price)
			return wallet ~= nil and Logic.compare(Logic.digits(wallet) or "0", price) >= 0
		end)
	end
	local k = MyLot.now()
	local spots = World.targets(MyLot.pierOf(k), MyLot.layoutOf(k))
	local list = {}
	for _, key in ipairs(keys) do
		local pos = spots[key]
		local style = World.STYLE[key]
		if pos and style then
			table.insert(list, { key = key, pos = pos, label = style.label, color = style.color, labelHeight = style.labelHeight })
		end
	end
	if #list > 0 and not runtime then
		runtime = Runtime.new({ parent = Workspace.CurrentCamera, guiParent = gui, heightAt = heightAt })
	end
	if runtime then
		local combo = table.concat(keys, "+")
		runtime:set(list)
		runtime:setHint(#list > 0 and World.HINT[combo] or nil)
		runtime:setVisible(#list > 0 and root ~= nil and MyLot.known() and not busy())
	end
end

heart = RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc >= 0.25 then
		acc = 0
		evaluate()
		if finished then
			return
		end
	end
	if runtime and runtime.visible then
		-- the camera may have been replaced (respawn): keep the parts under the current one
		local cam = Workspace.CurrentCamera
		if cam and runtime.folder and runtime.folder.Parent ~= cam then
			runtime.folder.Parent = cam
		end
		runtime:update(dt, root and root.Position or nil, calmNow)
	end
end)

----------------------------------------------------------------------------------------
-- what the server says. A RemoteEvent hands the events it queued before anyone listened to the
-- FIRST listener only: so this script listens only once the Controller (and the gym screen) are
-- up, never before them, and never takes a Snapshot / Result away from them.
----------------------------------------------------------------------------------------
local function listen()
	table.insert(conns, SnapshotEv.OnClientEvent:Connect(function(snap)
		if type(snap) ~= "table" then
			return
		end
		Logic.observe(state, snap)
		snapAt = os.clock()
		if not mods.loaded then
			mods.loaded = true
			task.spawn(loadMods)
		end
	end))
	if ResultEv then
		table.insert(conns, ResultEv.OnClientEvent:Connect(function(result)
			if type(result) == "table" then
				Logic.event(state, "result")
			end
		end))
	end
	if NoticeEv then
		table.insert(conns, NoticeEv.OnClientEvent:Connect(function(kind)
			if kind == "Trained" then
				Logic.event(state, "rep")
			elseif kind == "Bought" then
				Logic.event(state, "purchase")
			end
		end))
	end
	local gymEv = ReplicatedStorage:FindFirstChild("GymAction")
	if gymEv and gymEv:IsA("RemoteEvent") then
		table.insert(conns, gymEv.OnClientEvent:Connect(function(s)
			if type(s) ~= "table" then
				return
			end
			if type(s.rep) == "table" then
				Logic.event(state, "rep")
			end
			if s.purchased then
				Logic.event(state, "purchase")
			end
		end))
	end
end

task.spawn(function()
	-- the Controller builds the HUD (PlayerGui.OceanHUD) and connects its remotes right after
	gui:WaitForChild("OceanHUD", 40)
	gui:WaitForChild("OceanGym", 10)
	task.wait(3)
	if finished then
		return
	end
	listen()
	-- the Controller's own first Sync has been answered before we listened: ask once for ours
	task.wait(1)
	if not state.started and not finished and SyncEv then
		SyncEv:FireServer()
	end
end)

script.Destroying:Connect(finish)
