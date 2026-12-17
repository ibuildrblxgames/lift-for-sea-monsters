--!nonstrict
-- LIFT THE OCEAN! / MiniBuddy (client). The cosmetic Mini Buddy every player has equipped: a small
-- (about 1.6 stud) copy of one of the six Cosmic Ocean creatures floating by the shoulder, with a
-- gentle bob and a little follow lag. Purely visual: anchored, no collisions, no queries, built
-- locally on every client from the string attribute `MiniBuddy` the server sets on the Player.
--
--   MiniBuddy.start()   begin (safe to call twice)
--   MiniBuddy.stop()    remove every buddy and every connection
--
-- A buddy is removed when the attribute clears, when the character goes away (it comes back with
-- the next character) and when the player leaves. One RenderStepped connection moves all of them.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- mini id -> creature number (the model in ReplicatedStorage.OceanAssets.Creatures whose name starts with it)
local CREATURE = {
	mini_comet_goldfish = 67,
	mini_orbit_jelly = 68,
	mini_aurora_manta = 69,
	mini_meteor_shark = 70,
	mini_constellation_serpent = 71,
	mini_the_last_whale = 72,
}
local SIZE = 1.6 -- longest side, studs
local OFFSET = Vector3.new(1.9, 1.5, 0.5) -- from the root part: right, up, a little behind
local FOLLOW = 7 -- higher = tighter follow
local BOB = 0.17 -- studs
local SNAP = 30 -- further than this from its spot: jump there (teleports, respawns)
local FOLDER = "MiniBuddies"
local NOSE = CFrame.Angles(0, math.pi / 2, 0) -- the imported models point their nose along +X

local MiniBuddy = {}

local running = false
local conns = {} -- global connections
local watch = {} -- [player] = { connection, ... }
local buddies = {} -- [player] = { id, model, fancy, offset, pos, look, seed }
local folder = nil
local FishFactory = nil
local factoryLooked = false
local warned = false

local function factory()
	if not factoryLooked then
		factoryLooked = true
		local ocean = ReplicatedStorage:FindFirstChild("Ocean")
		local m = ocean and ocean:FindFirstChild("FishFactory")
		if m then
			local ok, mod = pcall(require, m)
			if ok and type(mod) == "table" and type(mod.build) == "function" and type(mod.pose) == "function" then
				FishFactory = mod
			end
		end
	end
	return FishFactory
end

local function source(number)
	local assets = ReplicatedStorage:FindFirstChild("OceanAssets")
	local creatures = assets and assets:FindFirstChild("Creatures")
	if not creatures then
		return nil
	end
	local prefix = string.format("%02d", number)
	for _, child in ipairs(creatures:GetChildren()) do
		if child:IsA("Model") and string.sub(child.Name, 1, 2) == prefix then
			return child
		end
	end
	return nil
end

local function harmless(model)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Massless = true
		elseif d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
end

-- a small unparented copy of the creature, or nil
local function make(miniId)
	local number = CREATURE[miniId]
	local src = number and source(number)
	if not src then
		return nil
	end
	local ff = factory()
	if ff then
		-- the game's own builder: nose along the root's LookVector, with its light swim animation
		local ok, model = pcall(ff.build, src.Name, { length = SIZE })
		if ok and typeof(model) == "Instance" and model:IsA("Model") and model.PrimaryPart then
			harmless(model)
			model.Name = "Mini_" .. src.Name
			return { model = model, fancy = true }
		end
	end
	local model = src:Clone()
	harmless(model)
	local _, size = model:GetBoundingBox()
	local longest = math.max(size.X, size.Y, size.Z)
	if longest > 0.05 then
		pcall(function()
			model:ScaleTo(SIZE / longest)
		end)
	end
	local box = model:GetBoundingBox()
	model.Name = "Mini_" .. src.Name
	return { model = model, fancy = false, offset = CFrame.new(box.Position):ToObjectSpace(model:GetPivot()) }
end

local function remove(player)
	local b = buddies[player]
	if b then
		buddies[player] = nil
		if b.model then
			b.model:Destroy()
		end
	end
end

local function rootOf(player)
	local character = player.Character
	if not character or not character.Parent then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- make the buddy match the player's attribute and character
local function refresh(player)
	if not running or player.Parent ~= Players then
		remove(player)
		return
	end
	local id = player:GetAttribute("MiniBuddy")
	if type(id) ~= "string" or CREATURE[id] == nil or player.Character == nil then
		remove(player)
		return
	end
	local b = buddies[player]
	if b and b.id == id then
		return
	end
	remove(player)
	local made = make(id)
	if not made then
		return
	end
	made.id = id
	made.seed = math.random() * 6.28
	buddies[player] = made -- parented and placed by the next frame
end

local function step(dt)
	local t = os.clock()
	local k = 1 - math.exp(-math.min(dt, 0.1) * FOLLOW)
	for player, b in pairs(buddies) do
		local root = rootOf(player)
		local model = b.model
		if not root then
			if model.Parent then
				model.Parent = nil
			end
			b.pos = nil
		else
			local rootCF = root.CFrame
			local target = rootCF:PointToWorldSpace(OFFSET)
			local look = rootCF.LookVector
			look = Vector3.new(look.X, 0, look.Z)
			if look.Magnitude < 0.05 then
				look = b.look or Vector3.new(0, 0, -1)
			end
			look = look.Unit
			if b.pos == nil or (b.pos - target).Magnitude > SNAP then
				b.pos, b.look = target, look
			else
				b.pos = b.pos:Lerp(target, k)
				local mixed = b.look:Lerp(look, k)
				b.look = (mixed.Magnitude > 0.05) and mixed.Unit or look
			end
			local at = b.pos + Vector3.new(0, math.sin(t * 2.1 + b.seed) * BOB, 0)
			local cf = CFrame.lookAt(at, at + b.look)
			if b.fancy then
				local ok = pcall(FishFactory.pose, model, cf, t)
				if not ok then
					b.fancy = false
					b.offset = CFrame.new()
				end
			else
				model:PivotTo(cf * NOSE * b.offset)
			end
			if model.Parent ~= folder then
				model.Parent = folder
			end
		end
	end
end

local function unwatch(player)
	local list = watch[player]
	if list then
		watch[player] = nil
		for _, c in ipairs(list) do
			c:Disconnect()
		end
	end
	remove(player)
end

local function track(player)
	if watch[player] then
		return
	end
	watch[player] = {
		player:GetAttributeChangedSignal("MiniBuddy"):Connect(function()
			refresh(player)
		end),
		player.CharacterAdded:Connect(function()
			remove(player) -- a fresh buddy for the fresh character
			refresh(player)
		end),
		player.CharacterRemoving:Connect(function()
			remove(player)
		end),
	}
	refresh(player)
end

function MiniBuddy.start()
	if running then
		return
	end
	running = true
	local old = Workspace:FindFirstChild(FOLDER)
	if old then
		old:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER
	folder.Parent = Workspace
	conns[#conns + 1] = Players.PlayerAdded:Connect(track)
	conns[#conns + 1] = Players.PlayerRemoving:Connect(unwatch)
	conns[#conns + 1] = RunService.RenderStepped:Connect(function(dt)
		local ok, err = pcall(step, dt)
		if not ok and not warned then
			warned = true
			warn("[MiniBuddy] " .. tostring(err))
		end
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		track(player)
	end
end

function MiniBuddy.stop()
	running = false
	for _, c in ipairs(conns) do
		c:Disconnect()
	end
	table.clear(conns)
	local tracked = {}
	for player in pairs(watch) do
		tracked[#tracked + 1] = player
	end
	for _, player in ipairs(tracked) do
		unwatch(player)
	end
	local left = {}
	for player in pairs(buddies) do
		left[#left + 1] = player
	end
	for _, player in ipairs(left) do
		remove(player)
	end
	if folder then
		folder:Destroy()
		folder = nil
	end
end

return MiniBuddy
