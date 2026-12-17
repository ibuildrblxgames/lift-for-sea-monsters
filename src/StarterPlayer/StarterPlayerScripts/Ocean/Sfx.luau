--!nonstrict
-- LIFT THE OCEAN! / Sfx (client). Tiny sound helper. Almost every cue is a sound shipped with the
-- Roblox client (rbxasset://sounds/...); the gym's `pop` and `boost` are two of the owner's uploaded
-- Lucky Shop kit sounds (ids in /assets/manifest_lucky.json). Every cue is optional polish: the
-- game reads with the sound off. A missing file just stays silent.
--
-- API: Sfx.play(name, opts?)   opts = { volume?, pitch?, pitchJitter?, at? (Vector3) }
--      Sfx.preload({ name, ... })  loads those cues ahead of their first use (non-blocking)

local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local ContentProvider = game:GetService("ContentProvider")

local Sfx = {}
Sfx.enabled = true

local BASE = "rbxasset://sounds/"

-- name -> { file, volume, pitch }
local LIBRARY = {
	tick = { "clickfast.wav", 0.35, 1.0 }, -- meter ticks, counters
	click = { "button.wav", 0.5, 1.0 }, -- UI buttons
	perfect = { "electronicpingshort.wav", 0.7, 1.35 }, -- perfect chime
	charge = { "swoosh.wav", 0.35, 0.7 }, -- bar going up
	slam = { "collide.wav", 0.9, 0.55 }, -- plates hit the pads
	spring = { "snap.mp3", 0.7, 0.8 }, -- pads fire / rails trip
	clack = { "snap.mp3", 0.55, 1.25 }, -- training rep, reel click
	splash = { "impact_water.mp3", 0.8, 1.0 }, -- waterline only
	bubble = { "action_swim.mp3", 0.35, 1.3 }, -- underwater whoosh
	whoosh = { "swoosh.wav", 0.5, 1.0 },
	thud = { "bass.wav", 0.6, 0.6 }, -- depth stop / chain taut
	lock = { "electronicpingshort.wav", 0.5, 0.8 }, -- corner marks join
	letter = { "clickfast.wav", 0.4, 1.6 }, -- name letters filling in
	reveal = { "victory.wav", 0.55, 1.0 }, -- catch revealed
	coin = { "electronicpingshort.wav", 0.4, 1.8 }, -- +coin tick
	deny = { "button.wav", 0.4, 0.6 },
	breach = { "impact_water.mp3", 1.0, 0.7 }, -- cube bursts out
	-- the pull-up bar (phase 10b)
	pop = { "rbxassetid://89600128628705", 0.5, 1.12 }, -- one per rep: lucky/sound/click (0.15 s water-drop tick), soft
	rep = { "rbxassetid://85476792798233", 0.55, 1.0 }, -- pull-up rep / grab: a soft, warm marimba-like note (the owner found the old snap too harsh)
	bonus = { "electronicpingshort.wav", 0.4, 1.5 }, -- the x2 button appears
	boost = { "rbxassetid://123738514119890", 0.6, 1.0 }, -- x2 tapped: lucky/sound/equip (sweep, then a chime)
}

-- a library entry's sound id: a file of the Roblox client, or a full content id
local function idOf(entry)
	if string.find(entry[1], "://", 1, true) then
		return entry[1]
	end
	return BASE .. entry[1]
end

local function parentFor(at)
	if at then
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = Vector3.new(0.2, 0.2, 0.2)
		p.CFrame = CFrame.new(at)
		p.Name = "OceanSfx"
		p.Parent = Workspace.CurrentCamera or Workspace
		return p, true
	end
	return SoundService, false
end

function Sfx.play(name, opts)
	if not Sfx.enabled then
		return
	end
	local entry = LIBRARY[name]
	if not entry then
		return
	end
	opts = opts or {}
	local ok = pcall(function()
		local parent, temp = parentFor(opts.at)
		local s = Instance.new("Sound")
		s.Name = "Ocean_" .. name
		s.SoundId = idOf(entry)
		s.Volume = (opts.volume or 1) * entry[2]
		local jitter = opts.pitchJitter or 0.06
		s.PlaybackSpeed = (opts.pitch or 1) * entry[3] * (1 + (math.random() * 2 - 1) * jitter)
		s.RollOffMaxDistance = 120
		s.Parent = parent
		s:Play()
		task.delay(4, function()
			if temp then
				parent:Destroy()
			else
				s:Destroy()
			end
		end)
	end)
	return ok
end

-- Load cues before their first use so the first one is not late. Never blocks the caller.
function Sfx.preload(names)
	if type(names) ~= "table" then
		return
	end
	task.spawn(function()
		local list = {}
		for _, name in ipairs(names) do
			local entry = LIBRARY[name]
			if entry then
				local s = Instance.new("Sound")
				s.SoundId = idOf(entry)
				table.insert(list, s)
			end
		end
		pcall(function()
			ContentProvider:PreloadAsync(list)
		end)
		for _, s in ipairs(list) do
			s:Destroy()
		end
	end)
end

return Sfx
