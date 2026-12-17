--!nonstrict
-- LIFT THE OCEAN! / Pads (client). The walk-on pads: the glowing green circles the server builds
-- on the pier (ServerScriptService.Ocean.PierBuilder: flat parts with the CollectionService tag
-- "OceanPad" and the attributes Kind, Radius, Shown, DashRadius, Hold, HoldRadius, OwnerUserId).
-- This module owns their LOCAL look (the ring breathes, brightens while you stand in it and
-- bursts when you step in) and tells its caller when the local character steps onto or off a
-- pad. It never opens a screen itself.
--
-- API
--   Pads.start({ onEnter = function(kind, part), onLeave = function(kind, part),
--                sfx = Sfx | nil, reducedMotion = bool | nil })
--                                 Idempotent; a later call replaces the callbacks. onEnter fires
--                                 once when the local character steps onto a shown pad, onLeave
--                                 once when it steps off (or dies, respawns, or the pad is hidden
--                                 or removed). Callbacks run in their own thread (pcall).
--   Pads.inside(kind) -> bool     the local character stands on the pad of that kind right now
--   Pads.setShown(kind, bool)     show / hide the pads of a kind. Default: "bait" and "gym" shown,
--                                 "tank" hidden (any other kind: the pad's own Shown attribute).
--                                 A hidden pad cannot be entered; hiding the pad the player
--                                 stands on fires onLeave; showing a pad the player already
--                                 stands on fires onEnter.
--   Pads.isShown(kind) -> bool
--   Pads.pulse(kind)              a ring burst on that pad now (whether you stand on it or not)
--   Pads.part(kind) -> BasePart | nil      the pad of that kind on the local player's pier (his own lot)
--   Pads.position(kind) -> Vector3 | nil   its centre on the floor
--   Pads.setReducedMotion(bool)   calm look: no turning dashes, no burst ring, no label bob
--   Pads.stop()                   disconnects everything; the pads go back to the server's look
--
-- Rules
--   * Kind is "bait" | "gym" | "tank" today; any other string works the same way.
--   * Inside = the flat (XZ) distance from the character's root to the pad's centre is at most
--     Radius; it ends beyond Radius + 0.6 (so the edge never flickers). A pad with Hold /
--     HoldRadius (the gym's: the floor under the pull-up bar) also keeps the player inside while
--     the root is within HoldRadius of Hold, but that zone alone never lets him in.
--   * Several piers (phase 18: four plots, one per player): only the pads of the LOCAL PLAYER'S
--     OWN pier are live (MyLot: the pier whose lot is the player's attribute "Lot"). Pads of the
--     other piers keep the look the server gave them and never fire, wherever the player stands;
--     while his own pier is missing no pad is live. (Pads that are not inside a pier at all, a
--     test world, follow the old rule: the group whose pads carry the local player's UserId in
--     OwnerUserId, else the group nearest to the character.)
--   * Pads may appear, be rebuilt or disappear at any time (the world is built at server start
--     and PierBuilder.build() can run again); the character may die and respawn.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MyLot = require(script.Parent:WaitForChild("MyLot"))

local Pads = {}

local TAG = "OceanPad"
local HYSTERESIS = 0.6 -- studs past the radius before "inside" ends
local HEIGHT = 9 -- the root must be within this many studs of the pad's height
local PICK_EVERY = 0.5 -- seconds between checks of which pier is the player's
local SWITCH_MARGIN = 4 -- another pier must be this much nearer before the pads switch to it
local BURST_SEG = 20 -- segments of the expanding burst ring
local BURST_TIME = 0.6
local BURST_GROW = 2.4

local GREEN = Color3.fromRGB(64, 255, 122)
local PALE = Color3.fromRGB(196, 255, 216)
local LIT = Color3.fromRGB(140, 255, 176) -- the ring while the player stands in it
local WHITE = Color3.new(1, 1, 1)
local BASE_T = { Pad = 0.86, Halo = 0.94, Mid = 0.84, Core = 0.8, Ring = 0, Dash = 0.25 }
local DEFAULT_SHOWN = { bait = true, gym = true, tank = false }

local player = Players.LocalPlayer

local S = {
	started = false,
	cb = {},
	sfx = nil,
	calm = false,
	world = nil, -- pads count only under this instance (Workspace)
	recs = {}, -- [part] = record
	want = {}, -- [kind] = bool set by Pads.setShown
	active = {}, -- [kind] = record: that kind's pad on the player's pier
	group = nil, -- the pier the live pads belong to
	inside = {}, -- [kind] = record the local character stands on
	conns = {},
	nextPick = 0,
	dirty = true, -- the set of pads changed: pick again
	t = 0,
	fx = nil,
	bursts = {},
	pool = {},
	testCharacter = nil,
	warnAt = 0,
}

----------------------------------------------------------------------------------------
-- small helpers
----------------------------------------------------------------------------------------
local function clamp01(x)
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

local function lerp(a, b, t)
	return a + (b - a) * t
end

local function flat(a, b)
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function fire(name, kind, part)
	local fn = S.cb[name]
	if type(fn) ~= "function" then
		return
	end
	task.spawn(function()
		local ok, err = pcall(fn, kind, part)
		if not ok then
			warn("[Pads] " .. name .. " failed: " .. tostring(err))
		end
	end)
end

local function sound(name, opts)
	local sfx = S.sfx
	if type(sfx) == "table" and type(sfx.play) == "function" then
		pcall(sfx.play, name, opts)
	end
end

-- the local character's root while it is alive (nil otherwise)
local function livingRoot()
	local char = S.testCharacter or (player and player.Character)
	if not char or not char.Parent then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function wantShown(rec)
	local want = S.want[rec.kind]
	if want == nil then
		want = DEFAULT_SHOWN[rec.kind]
	end
	if want == nil then
		want = rec.part:GetAttribute("Shown") ~= false
	end
	return want == true
end

-- the pier (or other container) a pad belongs to
local function groupOf(part)
	local node = part.Parent
	while node and node ~= S.world and node ~= game do
		local parent = node.Parent
		if parent and parent.Name == "Piers" then
			return node
		end
		node = parent
	end
	return part.Parent or part
end

----------------------------------------------------------------------------------------
-- records
----------------------------------------------------------------------------------------
local function baseT(part, name)
	local t = part:GetAttribute("BaseT")
	if type(t) ~= "number" then
		t = BASE_T[name] or 0
	end
	return math.clamp(t, 0, 1)
end

-- (re)reads a pad's attributes and the pieces that hang under it
local function scan(rec)
	local part = rec.part
	rec.kind = tostring(part:GetAttribute("Kind") or "")
	local radius = tonumber(part:GetAttribute("Radius"))
	if not radius or radius ~= radius or radius <= 0 then
		radius = math.max(part.Size.Y, part.Size.Z) * 0.5
	end
	rec.radius = math.clamp(radius, 0.5, 40)
	rec.center = part.Position
	rec.padT = baseT(part, "Pad")
	local hold = part:GetAttribute("Hold")
	local holdRadius = tonumber(part:GetAttribute("HoldRadius"))
	if typeof(hold) == "Vector3" and holdRadius and holdRadius > 0 then
		rec.hold = hold
		rec.holdRadius = holdRadius
	else
		rec.hold = nil
		rec.holdRadius = nil
	end
	rec.dashRadius = tonumber(part:GetAttribute("DashRadius")) or rec.radius * 0.7

	rec.ring = {}
	rec.dash = {}
	rec.discs = {}
	rec.rise = nil
	rec.burst = nil
	rec.light = nil
	rec.board = nil
	rec.text = nil
	rec.bar = nil
	for _, child in ipairs(part:GetChildren()) do
		local name = child.Name
		if child:IsA("BasePart") then
			if name == "Ring" then
				table.insert(rec.ring, { part = child, size = child.Size, cf = child.CFrame, t = baseT(child, name) })
			elseif name == "Dash" then
				local angle = tonumber(child:GetAttribute("Angle"))
				if not angle then
					local rel = child.Position - rec.center
					angle = math.atan2(rel.X, rel.Z)
				end
				table.insert(rec.dash, { part = child, angle = angle, cf = child.CFrame, y = child.Position.Y, t = baseT(child, name) })
			elseif name == "Halo" or name == "Mid" or name == "Core" then
				table.insert(rec.discs, { part = child, name = name, t = baseT(child, name) })
			elseif name == "Sparkles" then
				for _, e in ipairs(child:GetChildren()) do
					if e:IsA("ParticleEmitter") then
						if e.Name == "Burst" then
							rec.burst = e
						else
							rec.rise = e
							rec.riseRate = rec.riseRate or e.Rate
						end
					elseif e:IsA("PointLight") then
						rec.light = e
						rec.lightBase = rec.lightBase or e.Brightness
					end
				end
			end
		elseif child:IsA("BillboardGui") then
			rec.board = child
			rec.boardOffset = rec.boardOffset or child.StudsOffsetWorldSpace
			local text = child:FindFirstChild("Text")
			rec.text = (text and text:IsA("TextLabel")) and text or nil
			if rec.text then
				rec.textStroke = rec.textStroke or rec.text.TextStrokeTransparency
			end
			local bar = child:FindFirstChild("Bar")
			rec.bar = (bar and bar:IsA("GuiObject")) and bar or nil
		elseif child:IsA("PointLight") then
			rec.light = child
			rec.lightBase = rec.lightBase or child.Brightness
		end
	end
	if rec.riseRate == nil or rec.riseRate <= 0 then
		rec.riseRate = 7
	end
	if rec.lightBase == nil or rec.lightBase <= 0 then
		rec.lightBase = 0.9
	end
	rec.q = {} -- last written (rounded) values
	rec.rescan = false
end

-- the look the server built: what a pad of another pier shows, and what Pads.stop() leaves
local function restore(rec)
	local part = rec.part
	if not part.Parent then
		return
	end
	local shown = part:GetAttribute("Shown") ~= false
	pcall(function()
		part.Transparency = shown and rec.padT or 1
		for _, d in ipairs(rec.discs) do
			d.part.Transparency = shown and d.t or 1
		end
		for _, r in ipairs(rec.ring) do
			r.part.Transparency = shown and r.t or 1
			r.part.Color = GREEN
			r.part.Size = r.size
			r.part.CFrame = r.cf
		end
		for _, d in ipairs(rec.dash) do
			d.part.Transparency = shown and d.t or 1
			d.part.CFrame = d.cf
		end
		if rec.rise then
			rec.rise.Enabled = shown
			rec.rise.Rate = rec.riseRate
		end
		if rec.light then
			rec.light.Enabled = shown
			rec.light.Brightness = rec.lightBase
		end
		if rec.board then
			rec.board.Enabled = shown
			if rec.boardOffset then
				rec.board.StudsOffsetWorldSpace = rec.boardOffset
			end
		end
		if rec.text then
			rec.text.TextTransparency = 0
			rec.text.TextStrokeTransparency = rec.textStroke or 0.1
		end
		if rec.bar then
			rec.bar.BackgroundTransparency = 0
		end
	end)
	rec.q = {}
	rec.alpha = nil
end

local function leave(kind, why)
	local rec = S.inside[kind]
	if not rec then
		return
	end
	S.inside[kind] = nil
	rec.why = why
	fire("onLeave", kind, rec.part)
end

local function addPad(part)
	if S.recs[part] or not part:IsA("BasePart") then
		return
	end
	local rec = {
		part = part,
		seed = math.random() * 6.28,
		spin = 0,
		lit = 0,
		near = 0,
		flash = 0,
		pop = 0,
		alpha = nil,
		q = {},
		conns = {},
	}
	local ok, err = pcall(scan, rec)
	if not ok then
		warn("[Pads] could not read a pad: " .. tostring(err))
		return
	end
	-- its pieces may still be arriving, or the server may change it: read it again then
	local function mark()
		rec.rescan = true
		S.dirty = true
	end
	table.insert(rec.conns, part.ChildAdded:Connect(mark))
	table.insert(rec.conns, part.ChildRemoved:Connect(mark))
	table.insert(rec.conns, part.AttributeChanged:Connect(mark))
	table.insert(rec.conns, part:GetPropertyChangedSignal("CFrame"):Connect(mark))
	table.insert(rec.conns, part.AncestryChanged:Connect(function()
		S.dirty = true
	end))
	S.recs[part] = rec
	S.dirty = true
end

local function removePad(part)
	local rec = S.recs[part]
	if not rec then
		return
	end
	S.recs[part] = nil
	for _, c in ipairs(rec.conns) do
		c:Disconnect()
	end
	rec.conns = {}
	for kind, r in pairs(S.active) do
		if r == rec then
			S.active[kind] = nil
		end
	end
	for kind, r in pairs(S.inside) do
		if r == rec then
			leave(kind, "removed")
		end
	end
	S.dirty = true
end

----------------------------------------------------------------------------------------
-- which pier's pads are live
----------------------------------------------------------------------------------------
local function pick(root)
	S.dirty = false
	local groups = {} -- [group] = { recs = {}, mine = bool, dist = number }
	local world = S.world
	local myLot = MyLot.now()
	for part, rec in pairs(S.recs) do
		-- (phase 18) a pad inside a pier counts only when that pier is the local player's own lot
		local padLot = MyLot.lotOf(part)
		if part.Parent and world and part:IsDescendantOf(world) and rec.kind ~= "" and (padLot == nil or padLot == myLot) then
			local g = groupOf(part)
			local info = groups[g]
			if not info then
				info = { recs = {}, mine = false, dist = math.huge }
				groups[g] = info
			end
			table.insert(info.recs, rec)
			local owner = tonumber(part:GetAttribute("OwnerUserId"))
			if padLot ~= nil or (owner and player and owner == player.UserId) then
				info.mine = true
			end
			if root then
				info.dist = math.min(info.dist, flat(root.Position, rec.center))
			end
		end
	end

	local best, bestInfo = nil, nil
	for g, info in pairs(groups) do
		local better
		if not bestInfo then
			better = true
		elseif info.mine ~= bestInfo.mine then
			better = info.mine
		else
			better = info.dist < bestInfo.dist
		end
		if better then
			best, bestInfo = g, info
		end
	end
	-- stay with the current pier unless another one is clearly nearer (or is the player's own)
	local cur = S.group and groups[S.group]
	if cur and best ~= S.group and bestInfo and cur.mine == bestInfo.mine and (not root or cur.dist - bestInfo.dist < SWITCH_MARGIN) then
		best, bestInfo = S.group, cur
	end

	local now = {}
	if bestInfo then
		for _, rec in ipairs(bestInfo.recs) do
			local other = now[rec.kind]
			-- two pads of one kind on a pier: the nearer one is live
			if not other or (root and flat(root.Position, rec.center) < flat(root.Position, other.center)) then
				now[rec.kind] = rec
			end
		end
	end
	for kind, rec in pairs(S.active) do
		if now[kind] ~= rec then
			if S.inside[kind] == rec then
				leave(kind, "pier")
			end
			if S.recs[rec.part] then
				restore(rec)
			end
		end
	end
	S.active = now
	S.group = best
end

----------------------------------------------------------------------------------------
-- the burst ring
----------------------------------------------------------------------------------------
local function fxFolder()
	local f = S.fx
	if f and f.Parent then
		return f
	end
	local world = S.world or Workspace
	local parent = world
	if world == Workspace then
		parent = Workspace:FindFirstChild("OceanLocal")
		if not parent then
			parent = Instance.new("Folder")
			parent.Name = "OceanLocal"
			parent.Parent = Workspace
		end
	end
	f = Instance.new("Folder")
	f.Name = "PadsFx"
	f.Parent = parent
	S.fx = f
	return f
end

local function burstPart()
	local p = table.remove(S.pool)
	if p and p.Parent then
		return p
	end
	p = Instance.new("Part")
	p.Name = "BurstRing"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Material = Enum.Material.Neon
	p.Color = PALE
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.08, 0.2)
	p.Parent = fxFolder()
	return p
end

local function startBurst(rec, loud)
	rec.flash = 1
	rec.pop = 1
	if S.calm then
		return
	end
	if rec.burst then
		pcall(function()
			rec.burst:Emit(loud and 18 or 10)
		end)
	end
	local parts = {}
	for i = 1, BURST_SEG do
		parts[i] = burstPart()
	end
	table.insert(S.bursts, { rec = rec, t = 0, parts = parts, center = rec.center, radius = rec.radius })
end

local function stepBursts(dt)
	local list = S.bursts
	for i = #list, 1, -1 do
		local b = list[i]
		b.t = b.t + dt
		local k = b.t / BURST_TIME
		if k >= 1 or not b.rec.part.Parent then
			for _, p in ipairs(b.parts) do
				if #S.pool < BURST_SEG * 2 then
					p.Transparency = 1
					table.insert(S.pool, p)
				else
					p:Destroy()
				end
			end
			table.remove(list, i)
		else
			local e = 1 - (1 - k) * (1 - k) * (1 - k)
			local r = b.radius + BURST_GROW * e
			local w = lerp(0.3, 0.05, k)
			local len = 2 * math.pi * r / BURST_SEG * 1.03
			local tr = lerp(0.1, 1, k * k)
			local y = b.center.Y + 0.1
			local base = CFrame.new(b.center.X, 0, b.center.Z)
			for n, p in ipairs(b.parts) do
				p.Size = Vector3.new(len, 0.08, w)
				p.CFrame = base * CFrame.Angles(0, n * 2 * math.pi / BURST_SEG, 0) * CFrame.new(0, y, r)
				p.Transparency = tr
			end
		end
	end
end

----------------------------------------------------------------------------------------
-- the look of one live pad
----------------------------------------------------------------------------------------
local function setT(rec, key, part, value)
	local q = math.floor(value * 200 + 0.5)
	if rec.q[key] ~= q then
		rec.q[key] = q
		part.Transparency = q / 200
	end
end

local function look(rec, dt, root, isInside)
	local part = rec.part
	local shown = wantShown(rec)
	local target = shown and 1 or 0
	if rec.alpha == nil then
		rec.alpha = target -- first frame: no fade
	else
		rec.alpha = rec.alpha + (target - rec.alpha) * math.min(1, dt * 8)
		if math.abs(target - rec.alpha) < 0.01 then
			rec.alpha = target
		end
	end
	local alpha = rec.alpha

	local near = 0
	if root and shown then
		near = clamp01(1 - (flat(root.Position, rec.center) - rec.radius) / (rec.radius * 2.5))
	end
	rec.near = rec.near + (near - rec.near) * math.min(1, dt * 6)
	rec.lit = rec.lit + ((isInside and 1 or 0) - rec.lit) * math.min(1, dt * 7)
	rec.flash = math.max(0, rec.flash - dt * 2.4)
	rec.pop = math.max(0, rec.pop - dt * 4.5)
	local breath = 0.5 + 0.5 * math.sin(S.t * 2.1 + rec.seed)
	local lit, flash = rec.lit, rec.flash
	local glow = clamp01(0.14 * breath + 0.2 * rec.near + 0.7 * lit + 0.8 * flash)

	-- discs: the soft inner glow breathes and fills up while the player stands in it
	setT(rec, "pad", part, 1 - (1 - math.max(0, rec.padT - 0.3 * glow)) * alpha)
	for i, d in ipairs(rec.discs) do
		local deeper = (d.name == "Halo") and 0.05 or 0.26
		setT(rec, "d" .. i, d.part, 1 - (1 - math.max(0, d.t - deeper * glow)) * alpha)
	end

	-- ring: colour and a short pop in height
	local ringT = math.floor((1 - alpha) * 200 + 0.5)
	local mix = clamp01(0.1 * breath + 0.22 * rec.near + 0.5 * lit + flash)
	local ringC = math.floor(mix * 40 + 0.5)
	local popQ = math.floor(rec.pop * 30 + 0.5)
	if rec.q.ringT ~= ringT or rec.q.ringC ~= ringC or rec.q.pop ~= popQ then
		local color = GREEN:Lerp(LIT, ringC / 40):Lerp(WHITE, 0.3 * flash)
		local writeT = rec.q.ringT ~= ringT
		local writeC = rec.q.ringC ~= ringC
		local writeS = rec.q.pop ~= popQ
		rec.q.ringT, rec.q.ringC, rec.q.pop = ringT, ringC, popQ
		local grow = 1 + 1.3 * (popQ / 30) * (popQ / 30)
		for _, r in ipairs(rec.ring) do
			if writeT then
				r.part.Transparency = math.min(1, r.t + (1 - r.t) * (ringT / 200))
			end
			if writeC then
				r.part.Color = color
			end
			if writeS then
				local h = r.size.Y * grow
				r.part.Size = Vector3.new(r.size.X, h, r.size.Z)
				r.part.CFrame = r.cf + Vector3.new(0, (h - r.size.Y) * 0.5, 0)
			end
		end
	end

	-- dashes: turn slowly, faster while the player is near or inside
	if not S.calm then
		rec.spin = (rec.spin + dt * (0.3 + 0.35 * rec.near + 0.9 * lit)) % (2 * math.pi)
	end
	local dashT = math.floor((1 - alpha) * 200 + 0.5)
	local writeDashT = rec.q.dashT ~= dashT
	rec.q.dashT = dashT
	local moveDash = alpha > 0.01 and not S.calm
	if writeDashT or moveDash then
		local base = CFrame.new(rec.center.X, 0, rec.center.Z)
		for _, d in ipairs(rec.dash) do
			if writeDashT then
				d.part.Transparency = math.min(1, d.t + (1 - d.t) * (dashT / 200))
			end
			if moveDash then
				d.part.CFrame = base * CFrame.Angles(0, d.angle + rec.spin, 0) * CFrame.new(0, d.y, rec.dashRadius)
			end
		end
	end

	-- light, sparkles, label
	if rec.light then
		local on = alpha > 0.02
		if rec.q.lightOn ~= on then
			rec.q.lightOn = on
			rec.light.Enabled = on
		end
		if on then
			local b = math.floor(rec.lightBase * alpha * (0.75 + 0.25 * breath + 0.3 * rec.near + 0.9 * lit + 1.6 * flash) * 50 + 0.5)
			if rec.q.lightB ~= b then
				rec.q.lightB = b
				rec.light.Brightness = b / 50
			end
		end
	end
	if rec.rise then
		local on = alpha > 0.5
		if rec.q.riseOn ~= on then
			rec.q.riseOn = on
			rec.rise.Enabled = on
		end
		local rate = math.floor(rec.riseRate * (1 + 0.5 * rec.near + 1.6 * lit) + 0.5)
		if rec.q.rate ~= rate then
			rec.q.rate = rate
			rec.rise.Rate = rate
		end
	end
	if rec.board then
		local on = alpha > 0.05
		if rec.q.boardOn ~= on then
			rec.q.boardOn = on
			rec.board.Enabled = on
		end
		if on then
			-- the label steps back while the player stands on the pad
			local tt = math.floor((1 - alpha * (1 - 0.8 * lit)) * 50 + 0.5)
			if rec.q.textT ~= tt then
				rec.q.textT = tt
				local v = tt / 50
				if rec.text then
					rec.text.TextTransparency = v
					rec.text.TextStrokeTransparency = math.min(1, (rec.textStroke or 0.1) + v)
				end
				if rec.bar then
					rec.bar.BackgroundTransparency = v
				end
			end
			if rec.boardOffset and not S.calm then
				rec.board.StudsOffsetWorldSpace = rec.boardOffset + Vector3.new(0, 0.12 * math.sin(S.t * 1.6 + rec.seed), 0)
			end
		end
	end
end

----------------------------------------------------------------------------------------
-- the step
----------------------------------------------------------------------------------------
local function step(dt)
	dt = math.clamp(tonumber(dt) or 0, 0, 0.1)
	S.t = S.t + dt
	local root = livingRoot()

	for _, rec in pairs(S.recs) do
		if rec.rescan then
			-- put the ring back at rest first: scan reads its sizes and places as the base
			pcall(function()
				for _, r in ipairs(rec.ring) do
					if r.part.Parent then
						r.part.Size = r.size
						r.part.CFrame = r.cf
					end
				end
			end)
			pcall(scan, rec)
		end
	end
	if S.dirty or S.t >= S.nextPick then
		S.nextPick = S.t + PICK_EVERY
		pick(root)
	end

	-- enter / leave
	for kind, rec in pairs(S.active) do
		local isInside = S.inside[kind] == rec
		local can = root ~= nil and wantShown(rec) and math.abs(root.Position.Y - rec.center.Y) <= HEIGHT
		if not isInside then
			if can and flat(root.Position, rec.center) <= rec.radius then
				S.inside[kind] = rec
				startBurst(rec, true)
				sound("lock", { volume = 0.55, pitch = 1.3 })
				fire("onEnter", kind, rec.part)
			end
		else
			local stay = false
			if can then
				stay = flat(root.Position, rec.center) <= rec.radius + HYSTERESIS
				if not stay and rec.hold then
					stay = flat(root.Position, rec.hold) <= rec.holdRadius
				end
			end
			if not stay then
				leave(kind, root and "walked" or "gone")
			end
		end
	end
	for kind, rec in pairs(S.inside) do
		if S.active[kind] ~= rec then
			leave(kind, "pier")
		end
	end

	-- look
	for kind, rec in pairs(S.active) do
		if rec.part.Parent then
			local ok, err = pcall(look, rec, dt, root, S.inside[kind] == rec)
			if not ok and S.t - S.warnAt > 2 then
				S.warnAt = S.t
				warn("[Pads] look: " .. tostring(err))
			end
		end
	end
	if #S.bursts > 0 then
		pcall(stepBursts, dt)
	end
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function Pads.start(options)
	if type(options) == "table" then
		S.cb = {
			onEnter = (type(options.onEnter) == "function") and options.onEnter or nil,
			onLeave = (type(options.onLeave) == "function") and options.onLeave or nil,
		}
		if type(options.sfx) == "table" then
			S.sfx = options.sfx
		end
		if options.reducedMotion ~= nil then
			S.calm = options.reducedMotion == true
		end
		if typeof(options.world) == "Instance" then
			S.world = options.world -- tests: pads count under this instance instead of Workspace
		end
	end
	if S.started then
		return true
	end
	S.started = true
	S.world = S.world or Workspace
	S.dirty = true
	table.insert(S.conns, CollectionService:GetInstanceAddedSignal(TAG):Connect(function(inst)
		pcall(addPad, inst)
	end))
	table.insert(S.conns, CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(inst)
		pcall(removePad, inst)
	end))
	for _, inst in ipairs(CollectionService:GetTagged(TAG)) do
		pcall(addPad, inst)
	end
	if not S.manual then
		table.insert(S.conns, RunService.Heartbeat:Connect(function(dt)
			local ok, err = pcall(step, dt)
			if not ok and os.clock() - (S.errAt or 0) > 2 then
				S.errAt = os.clock()
				warn("[Pads] step: " .. tostring(err))
			end
		end))
	end
	return true
end

function Pads.stop()
	if not S.started then
		return
	end
	S.started = false
	for _, c in ipairs(S.conns) do
		c:Disconnect()
	end
	S.conns = {}
	for kind in pairs(S.inside) do
		leave(kind, "stopped")
	end
	for part, rec in pairs(S.recs) do
		for _, c in ipairs(rec.conns) do
			c:Disconnect()
		end
		rec.conns = {}
		if part.Parent then
			restore(rec)
		end
	end
	S.recs = {}
	S.active = {}
	S.group = nil
	S.bursts = {}
	S.pool = {}
	if S.fx then
		S.fx:Destroy()
		S.fx = nil
	end
end

function Pads.inside(kind)
	return S.inside[kind] ~= nil
end

function Pads.setShown(kind, shown)
	if type(kind) ~= "string" then
		return
	end
	S.want[kind] = shown == true
end

function Pads.isShown(kind)
	local rec = S.active[kind]
	if rec then
		return wantShown(rec)
	end
	local want = S.want[kind]
	if want == nil then
		want = DEFAULT_SHOWN[kind]
	end
	return want == true
end

function Pads.pulse(kind)
	local rec = S.active[kind]
	if not rec or not rec.part.Parent or not wantShown(rec) then
		return false
	end
	startBurst(rec, false)
	return true
end

function Pads.part(kind)
	local rec = S.active[kind]
	if rec and rec.part.Parent then
		return rec.part
	end
	return nil
end

function Pads.position(kind)
	local rec = S.active[kind]
	if rec and rec.part.Parent then
		return Vector3.new(rec.center.X, rec.center.Y - rec.part.Size.X * 0.5, rec.center.Z)
	end
	return nil
end

function Pads.setReducedMotion(on)
	S.calm = on == true
end

-- Test seams (Studio Edit has no LocalPlayer and no running game loop). Not used by the game.
--   Pads._test({ character = Model | nil, manual = bool })   manual: no Heartbeat, call Pads._step
--   Pads._step(dt)
function Pads._test(options)
	options = options or {}
	S.testCharacter = options.character
	if options.manual ~= nil then
		S.manual = options.manual == true
	end
end

function Pads._step(dt)
	step(dt)
end

return Pads
