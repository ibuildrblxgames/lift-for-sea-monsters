--!nonstrict
-- LIFT THE OCEAN! / CameraRig (client). One owner for the scripted camera.
-- Saves the player's camera, drives CFrame + Focus + FieldOfView every frame while active,
-- and restores everything on finish (success, cancel, death, respawn, timeout).
--
-- API
--   CameraRig.begin()                       take over (idempotent)
--   CameraRig.finish(blendSeconds?)         give the camera back (idempotent)
--   CameraRig.isActive()
--   CameraRig.set(cf, fov?)                 hard cut
--   CameraRig.tween(cf, fov?, seconds, style?, direction?)   eased move from the current pose
--   CameraRig.follow(fn | nil)              fn(dt) -> cf, fov? evaluated every frame (overrides tween)
--   CameraRig.shake(amplitude, seconds, frequency?)          decaying shake, studs
--   CameraRig.punch(fovDelta, seconds)      quick FOV kick that settles back
--   CameraRig.pause(flag)                   true: another owner writes the camera (the catch reveal); false: the rig again
--   CameraRig.getCFrame() / CameraRig.getFov()
--   CameraRig.reducedMotion (boolean)       shakes/punches are muted, tweens stay

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local CameraRig = {}
CameraRig.reducedMotion = false

local BIND_NAME = "OceanCameraRig"

local active = false
local paused = false -- another owner drives the camera for a while (the catch reveal); the rig keeps its state
local saved = nil
local pose = { cf = CFrame.new(), fov = 70 }
local move = nil -- { from, to, fromFov, toFov, t, dur, style, dir }
local followFn = nil
local shakes = {}
local punches = {}

local function camera()
	return Workspace.CurrentCamera
end

local function step(dt)
	local cam = camera()
	if not cam or not active or paused then
		return
	end

	if followFn then
		local ok, cf, fov = pcall(followFn, dt)
		if ok and cf then
			pose.cf = cf
			if fov then
				pose.fov = fov
			end
		end
	elseif move then
		move.t = math.min(move.dur, move.t + dt)
		local a = 1
		if move.dur > 0 then
			a = TweenService:GetValue(move.t / move.dur, move.style, move.dir)
		end
		pose.cf = move.from:Lerp(move.to, a)
		pose.fov = move.fromFov + (move.toFov - move.fromFov) * a
		if move.t >= move.dur then
			move = nil
		end
	end

	local offset = Vector3.new(0, 0, 0)
	local fovKick = 0
	if not CameraRig.reducedMotion then
		local now = os.clock()
		for i = #shakes, 1, -1 do
			local s = shakes[i]
			local age = now - s.start
			if age >= s.dur then
				table.remove(shakes, i)
			else
				local k = (1 - age / s.dur)
				k = k * k * s.amp
				local f = s.freq
				offset = offset
					+ Vector3.new(
						math.noise(age * f, s.seed, 0) * 2 * k,
						math.noise(age * f, 0, s.seed) * 2 * k,
						math.noise(0, age * f, s.seed) * k
					)
			end
		end
		for i = #punches, 1, -1 do
			local p = punches[i]
			local age = now - p.start
			if age >= p.dur then
				table.remove(punches, i)
			else
				local k = 1 - age / p.dur
				fovKick = fovKick + p.delta * k * k
			end
		end
	else
		table.clear(shakes)
		table.clear(punches)
	end

	local cf = pose.cf * CFrame.new(offset)
	cam.CameraType = Enum.CameraType.Scriptable
	cam.CFrame = cf
	cam.Focus = cf * CFrame.new(0, 0, -12)
	cam.FieldOfView = math.clamp(pose.fov + fovKick, 20, 110)
end

-- CameraRig.pause(true): stop writing the camera without ending the rig (one camera owner at a time:
-- the catch reveal takes it). CameraRig.pause(false): the rig writes its pose again from the next frame.
function CameraRig.pause(flag)
	paused = flag == true
end

function CameraRig.begin()
	if active then
		return
	end
	paused = false
	local cam = camera()
	if not cam then
		return
	end
	saved = {
		cameraType = cam.CameraType,
		subject = cam.CameraSubject,
		fov = cam.FieldOfView,
		cf = cam.CFrame,
		focus = cam.Focus,
	}
	pose.cf = cam.CFrame
	pose.fov = cam.FieldOfView
	move = nil
	followFn = nil
	table.clear(shakes)
	table.clear(punches)
	active = true
	cam.CameraType = Enum.CameraType.Scriptable
	RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 1, step)
end

function CameraRig.finish(_blend)
	paused = false
	if not active then
		return
	end
	active = false
	pcall(function()
		RunService:UnbindFromRenderStep(BIND_NAME)
	end)
	move = nil
	followFn = nil
	table.clear(shakes)
	table.clear(punches)
	local cam = camera()
	if cam and saved then
		cam.FieldOfView = saved.fov
		cam.CameraType = Enum.CameraType.Custom
		local player = game:GetService("Players").LocalPlayer
		local char = player and player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			cam.CameraSubject = hum
		elseif saved.subject then
			cam.CameraSubject = saved.subject
		end
	end
	saved = nil
end

function CameraRig.isActive()
	return active
end

function CameraRig.set(cf, fov)
	move = nil
	pose.cf = cf
	if fov then
		pose.fov = fov
	end
end

function CameraRig.tween(cf, fov, seconds, style, direction)
	move = {
		from = pose.cf,
		to = cf,
		fromFov = pose.fov,
		toFov = fov or pose.fov,
		t = 0,
		dur = math.max(0, seconds or 0),
		style = style or Enum.EasingStyle.Quad,
		dir = direction or Enum.EasingDirection.Out,
	}
	if move.dur == 0 then
		pose.cf = cf
		pose.fov = move.toFov
		move = nil
	end
end

function CameraRig.follow(fn)
	followFn = fn
	if fn then
		move = nil
	end
end

function CameraRig.shake(amplitude, seconds, frequency)
	if CameraRig.reducedMotion then
		return
	end
	table.insert(shakes, {
		amp = amplitude or 0.4,
		dur = seconds or 0.3,
		freq = frequency or 22,
		start = os.clock(),
		seed = math.random() * 100,
	})
end

function CameraRig.punch(fovDelta, seconds)
	if CameraRig.reducedMotion then
		return
	end
	table.insert(punches, { delta = fovDelta or 6, dur = seconds or 0.25, start = os.clock() })
end

function CameraRig.getCFrame()
	return pose.cf
end

function CameraRig.getFov()
	return pose.fov
end

return CameraRig
