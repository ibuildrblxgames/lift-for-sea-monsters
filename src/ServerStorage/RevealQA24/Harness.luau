-- REVEALQA24: offscreen render-and-check harness for ReplicatedStorage.OceanReveal (Edit datamodel only).
-- Drives a fresh CLONE of the real kit (ServerStorage.RevealQA24.Kit, re-cloned every run so every require is
-- fresh) exactly the way StarterPlayerScripts.Ocean.Controller does: FishFactory.build -> Biome.fromReceipt(receipt,
-- presentation) -> Stage.cast -> Stage.mount -> Stage.draw(state, cam, t, Motion.sample(t, aspect, reduced, pov)).
-- The ONLY change in the clone: Stage's ORIGIN moves from (0,4800,0) to H.STAGE (same height, so the same sky,
-- atmosphere and clouds) so that other agents' renders at the kit's own ORIGIN never mix into these shots.
-- The stage is parented under Workspace.RevealQA24Stage; H.finishRun() destroys it and restores camera + Lighting.
--
-- HOW TO RUN (Edit mode; image side: /home/claude/lto/work/revealqa24/tools/qa.py):
--   1. H = require(ServerStorage.RevealQA24.Harness:Clone()); _G.RevealQA24H = H; H.beginRun("rN")
--   2. for i = 1..5: H.skyRef(i), then screen_capture (camera_position = stage, look_at from the line it prints);
--      qa.py add rN skyrefI <capture path>
--   3. per render: H.go(case, pov, "L"|"P") / H.at(T) print "EYE [..] AT [..]": screen_capture with those as
--      camera_position / look_at_position; qa.py add rN <shot name> <capture path>
--      (shot name = <case key>_<L|P>_p<pov>_t<060|086|096>, printed as "shot")
--   4. geometry for everything else: H.prepare(ci,pov,ak); H.stepTo(6.0,true); H.stepTo(8.6,true); H.stepTo(9.6,true)
--   5. H.dump(page, per) (or ranges) -> persisted tool results; qa.py ingest rN <files...>; H.finishRun()
--   6. qa.py analyze rN  -> shots/rN/*.png + *_check.png, sheets/rN_{L,P}.png, runs/rN/report.md, REPORT.md
local H = {}
local RS = game:GetService("ReplicatedStorage")
local SS = game:GetService("ServerStorage")
local Lighting = game:GetService("Lighting")
local Http = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local V = Vector3.new

H.STAGE = Vector3.new(24000, 4800, -24000)
H.FOLDER = "RevealQA24Stage"
H.SKIP = nil -- a time (s): the player taps Skip there; the shot jumps to Motion.hit (as API Skip does); names get "_skipNN"
H.FPS = 30 -- draw rate of the stepped timeline
H.REDUCED = false -- set true to play the reduced-motion version (CameraRig.reducedMotion); names get a "_rm" suffix
H.ASPECTS = { L = { w = 1452, h = 804 }, P = { w = 390, h = 844 } }
H.TIER = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Secret = 6 }
H.CASES = {
	{ key = "prismwake_SecColCel", sp = "72-Prismwake-Sovereign", tier = "Secret", size = "Colossal", mutation = "Celestial" },
	{ key = "astral_SecCol", sp = "108-Astral-Bloom-Titan", tier = "Secret", size = "Colossal" },
	{ key = "megalodon_ComStd", sp = "41-Gilded-Megalodon", tier = "Common", size = "Standard" },
	{ key = "megalodon_LegGiant", sp = "41-Gilded-Megalodon", tier = "Legendary", size = "Giant" },
	{ key = "manta_Epic", sp = "09-Daybreak-Manta", tier = "Epic", size = "Standard" },
	{ key = "boltjaw_RareLarge", sp = "10-Boltjaw-Hammerhead", tier = "Rare", size = "Large" },
	{ key = "koi_Common", sp = "01-Sunstar-Koi", tier = "Common", size = "Standard" },
	{ key = "koi_Epic", sp = "01-Sunstar-Koi", tier = "Epic", size = "Standard" },
	{ key = "orbitpea_Common", sp = "106-Orbit-Pea", tier = "Common", size = "Standard" },
	{ key = "orbitpea_Secret", sp = "106-Orbit-Pea", tier = "Secret", size = "Standard" },
	{ key = "kirin_Epic", sp = "71-Starlace-Kirin", tier = "Epic", size = "Standard" },
}

local function hash(s)
	local x = 0
	for i = 1, #s do
		x = (x * 31 + string.byte(s, i)) % 4294967296
	end
	return x
end
H.hash = hash

-- source fingerprints of everything that decides the reveal's picture (Art packs excluded: data only)
function H.fingerprint()
	local out = {}
	for _, s in ipairs(RS.OceanReveal:GetDescendants()) do
		if s:IsA("LuaSourceContainer") and not s:IsDescendantOf(RS.OceanReveal.Art) then
			out[s.Name] = #s.Source .. "/" .. hash(s.Source)
		end
	end
	out.OceanReveal = #RS.OceanReveal.Source .. "/" .. hash(RS.OceanReveal.Source)
	for _, n in ipairs({ "CreatureSizing", "FishFactory", "CreatureMotion" }) do
		local m = RS.Ocean:FindFirstChild(n)
		if m then out["Ocean." .. n] = #m.Source .. "/" .. hash(m.Source) end
	end
	local c = game.StarterPlayer.StarterPlayerScripts.Ocean.Controller
	out.Controller = #c.Source .. "/" .. hash(c.Source)
	local S4 = SS:FindFirstChild("Server4Staging")
	local att = {}
	if S4 then
		for k, v in pairs(S4:GetAttributes()) do
			if string.find(k, "^Phase24") then att[k] = tostring(v) end
		end
	end
	return out, att
end

local function X()
	return assert(_G.RevealQA24, "H.beginRun first")
end

-- HubBuilder.setupLighting (ServerScriptService.Ocean.HubBuilder): the look the reveal plays in (the Controller
-- exits the dive's underwater Lighting before OceanReveal.Play). Applied for the run, restored after.
local LIGHT = {
	ClockTime = 9.7, GeographicLatitude = 12, Brightness = 2.5,
	Ambient = Color3.fromRGB(104, 116, 130), OutdoorAmbient = Color3.fromRGB(158, 170, 180),
	ColorShift_Top = Color3.fromRGB(255, 240, 214), ColorShift_Bottom = Color3.fromRGB(190, 230, 236),
	EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 0.7, ExposureCompensation = 0, GlobalShadows = true, ShadowSoftness = 0.3,
}
local ATMOS = { Density = 0.24, Offset = 0.25, Color = Color3.fromRGB(204, 232, 244), Decay = Color3.fromRGB(120, 180, 204), Glare = 0.25, Haze = 1.2 }
local function snapshotLighting()
	local snap = { L = {}, kids = {} }
	for k in pairs(LIGHT) do snap.L[k] = Lighting[k] end
	snap.FogEnd, snap.FogStart, snap.FogColor = Lighting.FogEnd, Lighting.FogStart, Lighting.FogColor
	for _, c in ipairs(Lighting:GetChildren()) do
		local p = {}
		for _, k in ipairs({ "Enabled", "Density", "Offset", "Color", "Decay", "Glare", "Haze", "Intensity", "Size", "Threshold", "Brightness", "Contrast", "Saturation", "TintColor", "Spread" }) do
			local ok, v = pcall(function() return c[k] end)
			if ok then p[k] = v end
		end
		snap.kids[c] = p
	end
	local cl = workspace.Terrain:FindFirstChildOfClass("Clouds")
	snap.clouds = cl and { inst = cl, Cover = cl.Cover, Density = cl.Density, Color = cl.Color, Enabled = cl.Enabled } or nil
	return snap
end
local function applyPlayLighting()
	local diffs = {}
	for k, v in pairs(LIGHT) do
		if Lighting[k] ~= v then table.insert(diffs, k) end
		Lighting[k] = v
	end
	local a = Lighting:FindFirstChildOfClass("Atmosphere")
	if a then for k, v in pairs(ATMOS) do if a[k] ~= v then table.insert(diffs, "Atmosphere." .. k) end a[k] = v end end
	local function eff(cls, name, props)
		local e = Lighting:FindFirstChild(name)
		if e and e:IsA(cls) then
			for k, v in pairs(props) do if e[k] ~= v then table.insert(diffs, name .. "." .. k) end e[k] = v end
		else
			table.insert(diffs, "missing " .. name)
		end
	end
	eff("ColorCorrectionEffect", "OceanGrade", { Brightness = 0, Contrast = 0.08, Saturation = 0.15, TintColor = Color3.fromRGB(255, 250, 240), Enabled = true })
	eff("BloomEffect", "OceanBloom", { Intensity = 0.5, Size = 26, Threshold = 1.5, Enabled = true })
	eff("SunRaysEffect", "OceanSunRays", { Intensity = 0.06, Spread = 0.7, Enabled = true })
	for _, c in ipairs(Lighting:GetChildren()) do
		if c:IsA("BloomEffect") and c.Name ~= "OceanBloom" and c.Enabled then c.Enabled = false table.insert(diffs, c.Name .. ".Enabled") end
	end
	local cl = workspace.Terrain:FindFirstChildOfClass("Clouds")
	if cl then
		for k, v in pairs({ Cover = 0.54, Density = 0.3, Color = Color3.fromRGB(255, 255, 255), Enabled = true }) do
			local same = if typeof(v) == "number" then math.abs(cl[k] - v) < 1e-3 else cl[k] == v
			if not same then table.insert(diffs, "Clouds." .. k) end
			cl[k] = v
		end
	else
		table.insert(diffs, "no Terrain.Clouds (Play creates one)")
	end
	return diffs
end
local function restoreLighting(snap)
	for k, v in pairs(snap.L) do Lighting[k] = v end
	Lighting.FogEnd, Lighting.FogStart, Lighting.FogColor = snap.FogEnd, snap.FogStart, snap.FogColor
	for c, p in pairs(snap.kids) do
		if c.Parent then for k, v in pairs(p) do pcall(function() c[k] = v end) end end
	end
	if snap.clouds and snap.clouds.inst.Parent then
		for k, v in pairs(snap.clouds) do if k ~= "inst" then snap.clouds.inst[k] = v end end
	end
end

function H.cleanup()
	for _, c in ipairs(workspace:GetChildren()) do
		if c.Name == H.FOLDER then c:Destroy() end
	end
	local root = SS:FindFirstChild("RevealQA24")
	local kit = root and root:FindFirstChild("Kit")
	if kit then kit:Destroy() end
end

function H.beginRun(runName)
	local old = _G.RevealQA24
	if old then pcall(H.finishRun) end
	H.cleanup()
	local root = SS.RevealQA24
	local kit = RS.OceanReveal:Clone()
	kit.Name = "Kit"
	-- park ORIGIN far from the kit's own (other agents render there)
	local st = kit.Stage
	local src = st.Source
	local pat = "local ORIGIN=C%(0,4800,0%)"
	local a, b = string.find(src, pat)
	assert(a, "Stage ORIGIN line not found (kit changed): update H.beginRun's pattern")
	assert(not string.find(src, pat, b + 1), "Stage ORIGIN line found twice")
	st.Source = string.sub(src, 1, a - 1) .. string.format("local ORIGIN=C(%d,%d,%d)", H.STAGE.X, H.STAGE.Y, H.STAGE.Z) .. string.sub(src, b + 1)
	kit.Parent = root
	local cam = workspace.CurrentCamera
	local ctx = {
		run = runName, kit = kit, results = {}, order = {}, warns = {},
		camSnap = { CFrame = cam.CFrame, Focus = cam.Focus, FieldOfView = cam.FieldOfView, FieldOfViewMode = cam.FieldOfViewMode, CameraType = cam.CameraType },
		light = snapshotLighting(),
	}
	_G.RevealQA24 = ctx
	ctx.lightDiffs = applyPlayLighting()
	ctx.S = require(kit.Stage)
	ctx.M = require(kit.Motion)
	ctx.Biome = require(kit.Biome)
	ctx.Directory = require(kit.Directory)
	ctx.FF = require(RS.Ocean.FishFactory)
	ctx.Cash = require(RS.Ocean.Cash)
	local t0 = os.clock()
	ctx.S.preload()
	ctx.preloadMs = (os.clock() - t0) * 1000
	local f = Instance.new("Folder")
	f.Name = H.FOLDER
	f:SetAttribute("Job", "REVEALQA24")
	f.Parent = workspace
	ctx.folder = f
	ctx.logConn = LogService.MessageOut:Connect(function(msg, kind)
		if string.find(msg, "OceanReveal", 1, true) or string.find(msg, "RevealQA24", 1, true) then
			local cur = ctx.cur
			local w = (cur and cur.name or "-") .. ": " .. string.sub(msg, 1, 300)
			if #ctx.warns < 400 then table.insert(ctx.warns, w) end
			if cur then table.insert(cur.warns, string.sub(msg, 1, 300)) end
		end
	end)
	ctx.fp, ctx.att = H.fingerprint()
	local mods = {}
	for _, c in ipairs(kit:GetChildren()) do if c:IsA("ModuleScript") then table.insert(mods, c.Name) end end
	table.sort(mods)
	return Http:JSONEncode({ run = runName, lightDiffs = ctx.lightDiffs, preloadMs = math.floor(ctx.preloadMs), modules = mods, att = ctx.att, viewport = { cam.ViewportSize.X, cam.ViewportSize.Y } })
end

local function foreign()
	local list = {}
	for _, c in ipairs(workspace:GetChildren()) do
		if c ~= workspace.Terrain and c ~= workspace.CurrentCamera and c.Name ~= H.FOLDER then table.insert(list, c.Name) end
	end
	return list
end

-- an empty-sky reference shot at the stage (same lighting) for the pixel sky classifier
function H.skyRef(i)
	local ctx = X()
	H.finishCase()
	local dirs = { { 0, 0 }, { 0, 18 }, { 90, 40 }, { 180, -8 }, { 270, 8 } }
	local d = dirs[i]
	local cam = workspace.CurrentCamera
	local look = CFrame.Angles(0, math.rad(d[1]), 0) * CFrame.Angles(math.rad(d[2]), 0, 0)
	cam.CFrame = CFrame.new(H.STAGE) * look
	cam.Focus = cam.CFrame * CFrame.new(0, 0, -100)
	cam.FieldOfView = 70
	ctx.expectCF = cam.CFrame
	local name = "skyref" .. i
	ctx.results[name] = { skyref = true, camCF = { cam.CFrame:GetComponents() }, fov = 70, vp = { cam.ViewportSize.X, cam.ViewportSize.Y } }
	table.insert(ctx.order, name)
	local p, a = cam.CFrame.Position, cam.CFrame.Position + cam.CFrame.LookVector * 100
	return Http:JSONEncode({ ref = i, foreign = foreign() }) .. string.format(" EYE [%.3f,%.3f,%.3f] AT [%.3f,%.3f,%.3f]", p.X, p.Y, p.Z, a.X, a.Y, a.Z)
end

function H.finishCase()
	local ctx = X()
	local cur = ctx.cur
	if not cur then return end
	ctx.cur = nil
	if cur.state then pcall(ctx.S.clear, cur.state) end
	if cur.model then pcall(function() cur.model:Destroy() end) end
end

local function stopSounds(root)
	for _, s in ipairs(root:GetDescendants()) do
		if s:IsA("Sound") then
			s.Volume = 0
			if s.IsPlaying then s:Stop() end
		end
	end
end

function H.prepare(ci, pov, ak)
	local ctx = X()
	H.finishCase()
	local c = assert(H.CASES[ci], "no case")
	local A = assert(H.ASPECTS[ak], "aspect L or P")
	local aspect = A.w / A.h
	local kitId = assert(ctx.Cash.kitId[c.sp], "no kit id")
	local entry = assert(ctx.Directory.fish[kitId], "no directory entry")
	local zone = entry.zone
	local name = string.format("%s%s%s_%s_p%d", c.key, H.REDUCED and "_rm" or "", H.SKIP and string.format("_skip%02d", math.floor(H.SKIP * 10 + 0.5)) or "", ak, pov)
	local cur = { name = name, ci = ci, pov = pov, ak = ak, aspect = aspect, t = -1, warns = {}, metrics = {}, reduced = H.REDUCED == true, skip = H.SKIP, fps = H.FPS or 30 }
	cur.cam = { ViewportSize = Vector2.new(A.w, A.h), CFrame = CFrame.identity, Focus = CFrame.identity, FieldOfView = 70 }
	ctx.cur = cur
	local t0 = os.clock()
	local model
	local okm, em = pcall(function()
		model = ctx.FF.build(c.sp, { size = c.size, mutation = c.mutation, tier = H.TIER[c.tier] })
	end)
	if not okm then error("FishFactory.build " .. tostring(em)) end
	cur.model = model
	local receipt = {
		uid = "qa24-" .. c.key, id = kitId, name = entry.name, tier = c.tier, oddsText = "1 in 40,000",
		mutation = c.mutation, stage = zone, biomeName = ctx.Biome.names[zone], catchMeters = ctx.Biome.starts[zone] + 7,
		size = c.size,
	}
	local o = ctx.Biome.fromReceipt(receipt, {
		SlamId = "qa24", Income = "$1/s", OddsText = "1 in 40,000", IsNew = true, BaitId = "plain", Model = model,
		FacingYaw = -90, LowFX = false, ReduceMotion = H.REDUCED == true, Perspective = pov,
	})
	cur.o = o
	local state = ctx.S.cast(o)
	cur.state = state
	ctx.S.mount(state)
	state.world.Parent = ctx.folder
	if not state.planAspect or math.abs(aspect / state.planAspect - 1) > 0.001 then
		ctx.S._prepareSet(state, aspect)
	end
	model:Destroy()
	cur.model = nil
	stopSounds(state.world)
	cur.prepMs = (os.clock() - t0) * 1000
	local pal = state.habitat and state.habitat.palette or {}
	cur.info = {
		case = c.key, species = c.sp, kitId = kitId, tier = c.tier, size = c.size, mutation = c.mutation, zone = zone,
		pov = pov, perspective = state.perspective, aspect = ak, span = state.span, reduced = cur.reduced,
		bounds = { state.boundsSize.X, state.boundsSize.Y, state.boundsSize.Z },
		palette = { top = pal.top, mid = pal.mid, bottom = pal.bottom, rim = pal.rim, accent = pal.accent, ink = pal.ink },
		plan = state.setPlan ~= nil, g = state.setPlan and state.setPlan.g or nil,
		dressParts = state.dress and state.dress.list and #state.dress.list or 0,
		kids = {},
	}
	for _, k in ipairs(state.world:GetChildren()) do table.insert(cur.info.kids, k.Name) end
	return Http:JSONEncode({ name = name, prepMs = math.floor(cur.prepMs), span = state.span, g = cur.info.g, zone = zone, persp = state.perspective })
end

local function effT(p)
	local t = p.Transparency
	return t + (1 - t) * p.LocalTransparencyModifier
end

local function groupOf(part, state)
	local a = part
	while a and a.Parent and a.Parent ~= state.world do a = a.Parent end
	return a and a.Name or "?"
end

-- a finer label for what a ray hit: backdrop pieces by part name, habitat pieces by layer
local function labelOf(part, state)
	local top = groupOf(part, state)
	if top == "Dressing" then return "Dressing." .. part.Name end
	if string.sub(top, 1, 6) == "Water_" then
		local a = part
		while a.Parent and a.Parent.Parent and a.Parent.Parent ~= state.world do a = a.Parent end
		return "Habitat." .. (if a.Parent and a.Parent.Parent == state.world then a.Name else part.Name)
	end
	return top
end
local CODES = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

local function hexRow(bits)
	local s = {}
	for i = 1, #bits, 4 do
		local v = 0
		for k = 0, 3 do v = v * 2 + (bits[i + k] or 0) end
		s[#s + 1] = string.format("%x", v)
	end
	return table.concat(s)
end

-- the checks that need geometry: sky rays, what the frame shows, creature coverage, face, blockers
function H.measure()
	local ctx = X()
	local cur = ctx.cur
	local state = cur.state
	local cam = cur.cam
	local cf = cam.CFrame
	local tv = math.tan(math.rad(cam.FieldOfView) / 2)
	local th = tv * cur.aspect
	for _, p in ipairs(ctx.folder:GetDescendants()) do
		if p:IsA("BasePart") then p.CanQuery = effT(p) < 0.6 end
	end
	local all = RaycastParams.new()
	all.FilterType = Enum.RaycastFilterType.Include
	all.FilterDescendantsInstances = { ctx.folder }
	local rig = RaycastParams.new()
	rig.FilterType = Enum.RaycastFilterType.Include
	rig.FilterDescendantsInstances = { state.rig }
	local GW, GH = 64, 36
	if cur.aspect < 1 then GW, GH = 26, 56 end
	local skyRows, fishRows, grpRows, legend, codeOf = {}, {}, {}, {}, {}
	-- (phase 24) the Shell's water and floor are unlit Beams (rays pass through them): a ray that misses every part
	-- but leaves through the shell's water sphere / floor plane sees the shell, not the skybox. Beam gaps are for the
	-- pixel check to find.
	local shell = state.shell
	local shellInfo
	if shell and shell.Parent and shell:IsDescendantOf(ctx.folder) then
		local c = shell:GetPivot().Position
		local Rw = shell:GetAttribute("ShellWaterRadius") or 0
		local rad = shell:GetAttribute("ShellRadius") or 0
		shellInfo = { center = c, Rw = Rw, radius = rad, floorY = c.Y - 1.02 * rad, camDist = (cf.Position - c).Magnitude }
		local far = 0
		for _, p in ipairs(state.rig:GetDescendants()) do
			if p:IsA("BasePart") then far = math.max(far, (p.Position - c).Magnitude + p.Size.Magnitude * 0.5) end
		end
		shellInfo.creatureFar = far
	end
	local function shellHit(o, d)
		if not shellInfo then return nil end
		local oc = o - shellInfo.center
		local b = oc:Dot(d)
		local cc = oc:Dot(oc) - shellInfo.Rw * shellInfo.Rw
		local disc = b * b - cc
		local tw = if disc >= 0 then -b + math.sqrt(disc) else nil
		if tw and tw < 0 then tw = nil end
		local tf = if d.Y < -1e-6 then (shellInfo.floorY - o.Y) / d.Y else nil
		if tf and tf < 0 then tf = nil end
		if tf and (not tw or tf < tw) then return "Shell.floor" end
		if tw then return "Shell.water" end
		return nil
	end
	local nShellBeam = 0
	local nSky, nTop, nTopSky, nFish, nEdge, nEdgeSky = 0, 0, 0, 0, 0, 0
	local hits = {}
	local far = {}
	for j = 0, GH - 1 do
		local sb, fb, gb = {}, {}, {}
		for i = 0, GW - 1 do
			local x, y = (2 * (i + 0.5) / GW - 1), (1 - 2 * (j + 0.5) / GH)
			local d = cf:VectorToWorldSpace(V(x * th, y * tv, -1)).Unit
			local r = workspace:Raycast(cf.Position, d * 60000, all)
			far[#far + 1] = r and r.Distance or math.huge
			local beam = r == nil and shellHit(cf.Position, d) or nil
			if beam then nShellBeam += 1 end
			local sky = r == nil and beam == nil
			local fish = r ~= nil and r.Instance:IsDescendantOf(state.rig)
			sb[#sb + 1] = sky and 1 or 0
			fb[#fb + 1] = fish and 1 or 0
			if sky then nSky += 1 end
			if fish then nFish += 1 end
			if r and not fish then local g = groupOf(r.Instance, state) hits[g] = (hits[g] or 0) + 1 end
			local lab = if beam then beam elseif r == nil then "~sky" elseif fish then "Catch" else labelOf(r.Instance, state)
			local ch = codeOf[lab]
			if not ch then
				local n = #legend + 1
				ch = string.sub(CODES, math.min(n, #CODES), math.min(n, #CODES))
				codeOf[lab] = ch
				legend[ch] = lab
				legend[#legend + 1] = lab
			end
			gb[#gb + 1] = ch
			if j < GH * 0.3 then nTop += 1 if sky then nTopSky += 1 end end
			if i == 0 or i == GW - 1 or j == 0 then nEdge += 1 if sky then nEdgeSky += 1 end end
		end
		skyRows[#skyRows + 1] = hexRow(sb)
		fishRows[#fishRows + 1] = hexRow(fb)
		grpRows[#grpRows + 1] = table.concat(gb)
	end
	-- (e) ghosts: half-faded parts (0.05 < transparency < 0.95) drawn in front of whatever the ray sees
	local semi = {}
	for _, p in ipairs(ctx.folder:GetDescendants()) do
		if p:IsA("BasePart") then
			local e = effT(p)
			p.CanQuery = e > 0.05 and e < 0.95
		end
	end
	local nGhost, ghostBy, k = 0, {}, 0
	for j = 0, GH - 1 do
		for i = 0, GW - 1 do
			k += 1
			local x, y = (2 * (i + 0.5) / GW - 1), (1 - 2 * (j + 0.5) / GH)
			local d = cf:VectorToWorldSpace(V(x * th, y * tv, -1)).Unit
			local r = workspace:Raycast(cf.Position, d * 60000, all)
			if r and r.Distance < far[k] then
				nGhost += 1
				local g = groupOf(r.Instance, state)
				ghostBy[g] = (ghostBy[g] or 0) + 1
			end
		end
	end
	for _, p in ipairs(ctx.folder:GetDescendants()) do
		if p:IsA("BasePart") then p.CanQuery = effT(p) < 0.6 end
	end
	-- creature screen box from its live parts
	local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(state.rig:GetDescendants()) do
		if p:IsA("BasePart") and effT(p) < 0.6 then
			local h = p.Size * 0.5
			for _, a in ipairs({ -1, 1 }) do for _, b in ipairs({ -1, 1 }) do for _, c in ipairs({ -1, 1 }) do
				local q = cf:PointToObjectSpace(p.CFrame * V(a * h.X, b * h.Y, c * h.Z))
				if q.Z < -0.05 then
					local sx, sy = q.X / (-q.Z) / th, q.Y / (-q.Z) / tv
					x0, x1, y0, y1 = math.min(x0, sx), math.max(x1, sx), math.min(y0, sy), math.max(y1, sy)
				end
			end end end
		end
	end
	-- face: the live eye attachment if the model has one, else the kit's face point
	local facePos
	local eye = state.rig:FindFirstChild("EyeFocus", true) or state.rig:FindFirstChild("RevealEye", true)
	if eye and eye:IsA("Attachment") then
		facePos = eye.WorldPosition
	elseif state.geo and state.geo.head and state.beats and state.beats[1] then
		facePos = state.beats[1]:GetPivot() * state.geo.head
	end
	local face = { src = eye and eye.Name or "geo.head" }
	if facePos then
		local q = cf:PointToObjectSpace(facePos)
		face.front = q.Z < 0
		face.x, face.y = q.X / math.max(1e-3, -q.Z) / th, q.Y / math.max(1e-3, -q.Z) / tv
		face.on = face.front and math.abs(face.x) <= 0.95 and math.abs(face.y) <= 0.95
		local d = facePos - cf.Position
		local r = workspace:Raycast(cf.Position, d, all)
		if r and not r.Instance:IsDescendantOf(state.rig) and r.Distance < d.Magnitude - 0.05 then
			face.blockedBy = groupOf(r.Instance, state) .. "/" .. r.Instance.Name
		end
		-- the creature's own fins / mutation dress in front of its face: the first creature hit along the face ray
		-- lands more than 6% of its span short of the face point
		-- (only for a real eye attachment: the kit's fallback face point lies inside the body)
		local rr = eye and workspace:Raycast(cf.Position, d, rig)
		if rr and (rr.Position - facePos).Magnitude > 0.06 * (state.span or 10) then
			face.selfHidden = rr.Instance.Name
		end
	end
	-- (FLATFILL) every Highlight in the stage: a near-opaque fill on the creature hides its real colours
	local hls, fillMax = {}, 0
	for _, h in ipairs(ctx.folder:GetDescendants()) do
		if h:IsA("Highlight") then
			local ad = h.Adornee or h.Parent
			local onRig = ad ~= nil and (ad == state.rig or ad:IsDescendantOf(state.rig) or state.rig:IsDescendantOf(ad))
			local fc = h.FillColor
			table.insert(hls, { name = h:GetFullName():sub(-60), onRig = onRig, enabled = h.Enabled,
				fill = 1 - h.FillTransparency, fillColor = string.format("%02X%02X%02X", fc.R * 255, fc.G * 255, fc.B * 255),
				outline = 1 - h.OutlineTransparency, depth = h.DepthMode.Name })
			if onRig and h.Enabled then fillMax = math.max(fillMax, 1 - h.FillTransparency) end
		end
	end
	-- (FLATFILL) a fine creature mask over its on-screen box (FW x FH rays), for the pixel colour test
	local fine, fineBox = {}, nil
	do
		local fx0, fx1, fy0, fy1 = math.max(-1, x0), math.min(1, x1), math.max(-1, y0), math.min(1, y1)
		if fx0 < fx1 and fy0 < fy1 then
			fineBox = { fx0, fx1, fy0, fy1 }
			local FW, FH = 72, 72
			for j = 0, FH - 1 do
				local bits = {}
				for i = 0, FW - 1 do
					local x = fx0 + (fx1 - fx0) * (i + 0.5) / FW
					local y = fy1 - (fy1 - fy0) * (j + 0.5) / FH
					local d = cf:VectorToWorldSpace(V(x * th, y * tv, -1)).Unit
					local r = workspace:Raycast(cf.Position, d * 60000, all)
					bits[#bits + 1] = (r ~= nil and r.Instance:IsDescendantOf(state.rig)) and 1 or 0
				end
				fine[#fine + 1] = hexRow(bits)
			end
		end
	end
	-- ~200 visible creature points: rays through the creature's on-screen box; blocked = something else first
	local rng = Random.new(24)
	local bx0, bx1, by0, by1 = math.max(-1, x0), math.min(1, x1), math.max(-1, y0), math.min(1, y1)
	local vis, blocked, byGroup, tries = 0, 0, {}, 0
	if bx0 < bx1 and by0 < by1 then
		while vis < 200 and tries < 1600 do
			tries += 1
			local x, y = bx0 + (bx1 - bx0) * rng:NextNumber(), by0 + (by1 - by0) * rng:NextNumber()
			local d = cf:VectorToWorldSpace(V(x * th, y * tv, -1)).Unit
			local rf = workspace:Raycast(cf.Position, d * 60000, rig)
			if rf then
				vis += 1
				local ra = workspace:Raycast(cf.Position, d * 60000, all)
				if ra and not ra.Instance:IsDescendantOf(state.rig) and ra.Distance < rf.Distance - 0.05 then
					blocked += 1
					local g = groupOf(ra.Instance, state) .. "/" .. ra.Instance.Name
					byGroup[g] = (byGroup[g] or 0) + 1
				end
			end
		end
	end
	return {
		t = cur.t,
		sky = nSky / (GW * GH), skyTop = nTopSky / math.max(1, nTop), skyEdge = nEdgeSky / math.max(1, nEdge),
		fish = nFish / (GW * GH), hits = hits, ghost = nGhost / (GW * GH), ghostBy = ghostBy,
		shellBeam = nShellBeam / (GW * GH),
		highlights = hls, fillMax = fillMax, fineMask = fine, fineBox = fineBox,
		shell = shellInfo and { radius = shellInfo.radius, Rw = shellInfo.Rw, camDist = shellInfo.camDist, creatureFar = shellInfo.creatureFar,
			camInside = shellInfo.camDist < shellInfo.Rw, creatureInside = shellInfo.creatureFar < shellInfo.radius } or nil,
		box = { x0, x1, y0, y1 }, boxCover = math.max(0, bx1 - bx0) * math.max(0, by1 - by0) / 4,
		face = face, occl = { vis = vis, blocked = blocked, by = byGroup },
		grid = { GW, GH }, skyMask = skyRows, fishMask = fishRows, grpMask = grpRows,
		grpLegend = (function() local t = {} for ch, lab in pairs(legend) do if type(ch) == "string" then t[ch] = lab end end return t end)(),
		cam = { cf.Position.X, cf.Position.Y, cf.Position.Z, cam.FieldOfView },
		camCF = { cf:GetComponents() },
	}
end

-- put the Studio camera exactly where Stage.draw put the stand-in camera; for a target aspect other than the
-- viewport's, widen the vertical FOV just enough to contain the target frustum and report the centred crop
local function applyCamera(cur)
	local cam = workspace.CurrentCamera
	local vp = cam.ViewportSize
	local Ar, At = vp.X / vp.Y, cur.aspect
	local fv = cur.cam.FieldOfView
	local tv = math.tan(math.rad(fv) / 2)
	local k = math.max(1, At / Ar)
	local tvr = tv * k
	cam.FieldOfView = math.deg(2 * math.atan(tvr))
	local cf = cur.cam.CFrame
	cam.CFrame = cf
	-- Studio's edit camera re-aims at Focus: put Focus on the real view axis (the kit's shake offsets the view from its focus)
	cam.Focus = cf * CFrame.new(0, 0, -math.max(1, (cur.cam.Focus.Position - cf.Position).Magnitude))
	-- it also drops roll: report the roll this shot had (degrees)
	local flat = CFrame.lookAt(cf.Position, cf.Position + cf.LookVector)
	local roll = math.deg(math.atan2(flat.RightVector:Dot(cf.UpVector), flat.UpVector:Dot(cf.UpVector)))
	return { wfrac = (At * tv) / (Ar * tvr), hfrac = tv / tvr, vp = { vp.X, vp.Y }, fov = fv, fovReal = cam.FieldOfView, roll = roll }
end

-- step the real timeline at 30 fps from where the case is up to T, then measure + aim the Studio camera
function H.stepTo(T, noCam)
	local ctx = X()
	local cur = assert(ctx.cur, "prepare first")
	local state = cur.state
	local t0 = os.clock()
	local worst = 0
	local errs = 0
	local function frame(t)
		local f = ctx.M.sample(t, cur.aspect, cur.reduced, state.perspective)
		local a = os.clock()
		local ok, e = pcall(ctx.S.draw, state, cur.cam, t, f, cur.reduced)
		worst = math.max(worst, os.clock() - a)
		if not ok then errs += 1 table.insert(cur.warns, "draw error " .. tostring(e)) end
		cur.t = t
	end
	local k = cur.k or 0
	local fps = cur.fps
	while k / fps < T - 1e-6 do
		local t = k / fps
		if cur.skip and not cur.skipped and t >= cur.skip and t < ctx.M.hit then
			-- API Skip: seek = Motion.hit; the next frame is drawn at the hit
			cur.skipped = true
			frame(t)
			k = math.ceil(ctx.M.hit * fps)
			frame(ctx.M.hit)
		else
			frame(t)
			k += 1
		end
	end
	cur.k = k
	frame(T)
	stopSounds(state.world)
	local m = H.measure()
	m.drawMsWorst = worst * 1000
	m.stepMs = (os.clock() - t0) * 1000
	m.errs = errs
	m.foreign = foreign()
	local shot = string.format("%s_t%03d", cur.name, math.floor(T * 10 + 0.5))
	m.shot = shot
	m.info = cur.info
	m.warns = table.clone(cur.warns)
	if not noCam then
		m.crop = applyCamera(cur)
		ctx.expectFov = workspace.CurrentCamera.FieldOfView
		ctx.expectCF = workspace.CurrentCamera.CFrame
	end
	ctx.results[shot] = m
	table.insert(ctx.order, shot)
	return Http:JSONEncode({
		shot = shot, sky = math.floor(m.sky * 1000) / 10, skyTop = math.floor(m.skyTop * 1000) / 10, fish = math.floor(m.fish * 1000) / 10,
		face = m.face.on, blk = m.occl.blocked .. "/" .. m.occl.vis, errs = errs, w = #cur.warns, fx = #m.foreign,
	})
end

-- did anyone move the Studio camera between aiming and the capture?
function H.camOk()
	local ctx = X()
	local c = workspace.CurrentCamera.CFrame
	return ctx.expectCF ~= nil and (c.Position - ctx.expectCF.Position).Magnitude < 0.01 and c.LookVector:Dot(ctx.expectCF.LookVector) > 0.99999
end

-- capture driver: H.go(case, pov, aspect) prepares and steps to the first render time; H.at(T) steps on. Both return a
-- line ending in EYE [..] AT [..]: pass those to screen_capture as camera_position / look_at_position (the capture tool
-- re-aims the camera itself; it drops roll, which the image side puts back from camCF). Portrait renders only 9.6 s
-- (6.0 / 8.6 are measured without a capture).
local function eyeLine(ctx)
	local c = ctx.expectCF
	local p, a = c.Position, c.Position + c.LookVector * 100
	return string.format(" EYE [%.3f,%.3f,%.3f] AT [%.3f,%.3f,%.3f]", p.X, p.Y, p.Z, a.X, a.Y, a.Z)
end
function H.go(ci, pov, ak)
	local ctx = X()
	local was = H.fovWas()
	local a = was .. " " .. H.prepare(ci, pov, ak)
	local r
	if ak == "P" then
		H.stepTo(6.0, true)
		H.stepTo(8.6, true)
		r = H.stepTo(9.6)
	else
		r = H.stepTo(6.0)
	end
	return a .. " " .. r .. eyeLine(ctx)
end
function H.at(T)
	local ctx = X()
	return H.fovWas() .. " " .. H.stepTo(T) .. eyeLine(ctx)
end
-- the Studio camera's FOV is shared with anyone else using Studio: after a capture, check it was still ours
function H.fovWas()
	local ctx = X()
	local f = workspace.CurrentCamera.FieldOfView
	local want = ctx.expectFov
	ctx.lastFovOk = want == nil or math.abs(f - want) < 0.05
	return string.format("fovWas=%.2f/%s%s", f, want and string.format("%.2f", want) or "-", ctx.lastFovOk and "" or " FOV-CHANGED:RECAPTURE")
end

-- one case: geometry-only checks at several times without captures (cheap)
function H.sweep(ci, pov, ak, times)
	H.prepare(ci, pov, ak)
	local out = {}
	for _, T in ipairs(times) do table.insert(out, H.stepTo(T, true)) end
	H.finishCase()
	return table.concat(out, "\n")
end

-- results as JSON pages (each padded so the tool result is persisted to a file instead of printed)
function H.dump(page, per)
	local ctx = X()
	per = per or 40
	local list = {}
	for i = (page - 1) * per + 1, math.min(#ctx.order, page * per) do
		local k = ctx.order[i]
		list[k] = ctx.results[k]
	end
	local body = Http:JSONEncode({ run = ctx.run, page = page, pages = math.ceil(#ctx.order / per), fp = ctx.fp, att = ctx.att, lightDiffs = ctx.lightDiffs, results = list, warns = ctx.warns })
	return "QA24BEGIN" .. body .. "QA24END" .. string.rep(" ", math.max(0, 97000 - #body))
end

-- greedy pages under ~97.5 KB of JSON each: H.ranges() -> "1-22 23-39 ..."; H.dumpRange(a, b) -> one page
function H.dumpRange(a, b)
	local ctx = X()
	local list = {}
	for i = a, math.min(b, #ctx.order) do
		local k = ctx.order[i]
		list[k] = ctx.results[k]
	end
	local body = Http:JSONEncode({ run = ctx.run, page = a, fp = ctx.fp, att = ctx.att, lightDiffs = ctx.lightDiffs, results = list, warns = ctx.warns })
	return "QA24BEGIN" .. body .. "QA24END" .. string.rep(" ", math.max(0, 97000 - #body)), #body
end
function H.ranges()
	local ctx = X()
	local seen, ord = {}, {}
	for _, k in ipairs(ctx.order) do
		if not seen[k] then seen[k] = true ord[#ord + 1] = k end
	end
	ctx.order = ord
	local out, a = {}, 1
	while a <= #ord do
		local b = a
		while b + 1 <= #ord do
			local _, n = H.dumpRange(a, b + 1)
			if n > 97500 then break end
			b += 1
		end
		out[#out + 1] = a .. "-" .. b
		a = b + 1
	end
	return table.concat(out, " ")
end

function H.finishRun()
	local ctx = _G.RevealQA24
	if not ctx then H.cleanup() return "no run" end
	pcall(H.finishCase)
	if ctx.logConn then ctx.logConn:Disconnect() end
	pcall(function() ctx.S.unload() end)
	local cam = workspace.CurrentCamera
	local s = ctx.camSnap
	pcall(function()
		cam.CameraType = s.CameraType
		cam.FieldOfViewMode = s.FieldOfViewMode
		cam.FieldOfView = s.FieldOfView
		cam.CFrame = s.CFrame
		cam.Focus = s.Focus
	end)
	restoreLighting(ctx.light)
	H.cleanup()
	_G.RevealQA24 = nil
	local kids = {}
	for _, c in ipairs(workspace:GetChildren()) do table.insert(kids, c.Name) end
	return "workspace: " .. table.concat(kids, ", ")
end

return H
