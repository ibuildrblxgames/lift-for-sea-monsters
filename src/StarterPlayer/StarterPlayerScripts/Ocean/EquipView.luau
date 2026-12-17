--!nonstrict
-- LIFT THE OCEAN! / EquipView (client). Keeps the energy bands of the LOCAL PLAYER'S equipment
-- alive: the slam bar (Workspace.Ocean.Piers.Pier<k>.Station.Bar.Look) and the pull-up station
-- (...Pier<k>.Training.Rig.Look) of his own lot (phase 18: MyLot.pier()), both built by PierBuilder
-- from the owner's models. The equipment of the other three lots keeps the look the server gave it.
--
--   EquipView.start()   idempotent. One Heartbeat connection; safe before the pier exists.
--   EquipView.stop()    stops everything and puts the models back to their rest look.
--
-- How it works
--   * PierBuilder leaves three invisible overlays named Glow1..Glow3 (attribute Band) on top of
--     the textured bands of each model. TidefitFX.Glow(model, level) recolours exactly those
--     parts (accent <-> alt of the level, rainbow at level 15) and returns a stop function.
--   * This module starts that controller for the current model, stops it when the model is
--     replaced (a new level), removed, or far from the camera (the dive stage, other lots),
--     and fades the overlays in and out as a wave running band 1 -> 2 -> 3, in step with the
--     colours, so the palette of the bands stays readable between two pulses.
--   * Without TidefitFX the wave still runs in the level colours PierBuilder gave the overlays.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MyLot = require(script.Parent:WaitForChild("MyLot"))

local EquipView = {}

local RANGE_ON = 150 -- studs from the camera: start glowing inside this
local RANGE_OFF = 175 -- and stop beyond this
local SCAN_EVERY = 0.4 -- seconds between looks at the pier
local WAVE_EVERY = 0.05 -- seconds between overlay updates
local BASE = 0.08 -- overlay opacity in the trough of the wave
local PEAK = 0.62 -- and on its crest
local STEPS = 32 -- transparency is quantised so most updates write nothing
-- TidefitFX.Glow's own clock: phase = 2.35 * age - band * 1.04
local RATE = 2.35
local LAG = 1.04

local state = {
	started = false,
	conn = nil,
	scanIn = 0,
	waveIn = 0,
	warnAt = 0,
	slots = { slam = {}, pull = {} },
}

local FX = nil
local fxRetryAt = 0

local function getFX()
	if FX then
		return FX
	end
	local now = os.clock()
	if now < fxRetryAt then
		return nil
	end
	fxRetryAt = now + 5
	local module = ReplicatedStorage:FindFirstChild("TidefitFX")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" and type(result.Glow) == "function" then
			FX = result
		end
	end
	return FX
end

-- the equipment model in a slot ("slam" | "pull") and its level, or nil
local function findSlot(name)
	local pier = MyLot.pier() -- the local player's own pier (never yields; nil while it is missing)
	if not pier then
		return nil
	end
	local holder
	if name == "slam" then
		local station = pier:FindFirstChild("Station")
		holder = station and station:FindFirstChild("Bar")
	else
		local training = pier:FindFirstChild("Training")
		holder = training and training:FindFirstChild("Rig")
	end
	local look = holder and holder:FindFirstChild("Look")
	if not look or not look:IsA("Model") then
		return nil
	end
	local level = tonumber(holder:GetAttribute("Level")) or 1
	return look, math.clamp(math.floor(level + 0.5), 1, 15)
end

local function release(slot)
	local stop = slot.stop
	slot.stop = nil
	if stop then
		pcall(stop)
	end
	local parts = slot.parts
	if parts then
		for _, rec in ipairs(parts) do
			if rec.part.Parent then
				rec.part.Transparency = 1
			end
		end
	end
	slot.model = nil
	slot.level = nil
	slot.parts = nil
	slot.count = nil
end

local function bind(slot, model, level)
	release(slot)
	local parts = {}
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d:GetAttribute("Band") ~= nil then
			local band = tonumber(string.match(d.Name, "^Glow([123])$"))
			if band then
				parts[#parts + 1] = { part = d, band = band, q = -1 }
			end
		end
	end
	slot.model = model
	slot.level = level
	slot.parts = parts
	slot.t0 = os.clock()
	local fx = getFX()
	if fx then
		local ok, stop = pcall(fx.Glow, model, level)
		if ok and type(stop) == "function" then
			slot.stop = stop
		end
	end
end

local function scan()
	local camera = Workspace.CurrentCamera
	local eye = camera and camera.CFrame.Position
	for name, slot in pairs(state.slots) do
		local model, level = findSlot(name)
		local want = model ~= nil
		if want and eye then
			local limit = (slot.model == model) and RANGE_OFF or RANGE_ON
			want = (model:GetPivot().Position - eye).Magnitude <= limit
		end
		if not want then
			if slot.model then
				release(slot)
			end
		else
			-- the part count catches a model whose parts are still replicating in
			local count = #model:GetDescendants()
			if slot.model ~= model or slot.level ~= level or slot.count ~= count then
				bind(slot, model, level)
				slot.count = count
			end
		end
	end
end

local function wave(now)
	for _, slot in pairs(state.slots) do
		local parts = slot.parts
		if parts then
			local age = now - slot.t0
			for i = 1, #parts do
				local rec = parts[i]
				local f = 0.5 + 0.5 * math.sin(RATE * age - rec.band * LAG)
				local q = math.floor((1 - (BASE + (PEAK - BASE) * f * f * f)) * STEPS + 0.5)
				if q ~= rec.q then
					rec.q = q
					rec.part.Transparency = q / STEPS
				end
			end
		end
	end
end

local function step(dt)
	state.scanIn = state.scanIn - dt
	if state.scanIn <= 0 then
		state.scanIn = SCAN_EVERY
		scan()
	end
	state.waveIn = state.waveIn - dt
	if state.waveIn <= 0 then
		state.waveIn = WAVE_EVERY
		wave(os.clock())
	end
end

local function onHeartbeat(dt)
	local ok, err = pcall(step, dt)
	if not ok then
		local now = os.clock()
		if now - state.warnAt > 5 then
			state.warnAt = now
			warn("[EquipView] " .. tostring(err))
		end
	end
end

function EquipView.start()
	if state.started then
		return
	end
	state.started = true
	state.scanIn = 0
	state.waveIn = 0
	state.conn = RunService.Heartbeat:Connect(onHeartbeat)
end

function EquipView.stop()
	if not state.started then
		return
	end
	state.started = false
	if state.conn then
		state.conn:Disconnect()
		state.conn = nil
	end
	for _, slot in pairs(state.slots) do
		release(slot)
	end
end

return EquipView
