--!nonstrict
-- LIFT THE OCEAN! / PierBuilder (server). Builds the FOUR lots under Workspace.Ocean.Piers.Pier1 ..
-- Pier4 from primitive parts: the launch pad slab with the barbell SLAM station, the fenced plot
-- with the pull-up rig (15 tiers), the big aquarium and the bait stall. HubBuilder owns everything
-- else. Every instance name in CONTRACT.md section 3 / CONTRACT2.md exists exactly, in every pier.
--
-- PHASE 18 (four real plots per server). Lot k is lot 1 moved along X by
-- Config.layout.lotOffsets[k] ({ 0, 44, -44, 88 }): no rotation, no mirroring, the same children,
-- names, tags and attributes. ONE code path builds and draws all four: the code below is written in
-- lot 1's coordinates (Config.layout); the lot a call works on is the module's current lot (CUR)
-- and mk() and the few direct placements add its offset (OFF). Nothing here yields, so the current
-- lot cannot change under a running call. What a lot shows is kept on its own instances; who owns
-- it, its sign and whether it shows its stand-in are kept per lot in LOTS[k].
--   Pier model attributes: Lot (k) and OwnerUserId (0 = vacant).
--
-- API
--   PierBuilder.build(parent?)                  idempotent (destroys and rebuilds Workspace.Ocean with
--                                               all four piers). Lots keep their owners over a
--                                               rebuild (an owned lot comes back bare, for the server
--                                               to draw again); a vacant lot shows its stand-in.
--                                               `parent` (optional, offscreen checks only): the Ocean
--                                               folder is replaced there and Workspace is not touched.
--   PierBuilder.forLot(k)                       k = 1..4 -> a table with every per-lot function below
--                                               bound to lot k (same arguments), plus .lot (k),
--                                               .offset (Vector3), .pier() (the pier model or nil),
--                                               .owner() (userId or nil), .setOwner(userId | nil,
--                                               displayName?). Errors for anything that is not a lot.
--   PierBuilder.setOwner(k, userId | nil, displayName?)
--                                               userId: the lot is cleared (empty tank, no lit
--                                               plates, bare stall, level-1 bar and rig, default gym
--                                               sign), its name sign reads "<displayName>'s Plot" and
--                                               the pier, Shop.Counter and the pads carry
--                                               OwnerUserId = userId: ready for the server to draw
--                                               the player's things. (Calling it again for the SAME
--                                               owner only renews the name and the attributes.)
--                                               nil: the lot is VACANT: OwnerUserId = 0 (pier, counter
--                                               and pads) and it shows its STAND-IN neighbour
--                                               (PierBuilder.standIns[k]: fish in the tank, a rig and
--                                               bar level, food on the shelf, a name on the sign),
--                                               drawn through the very setters below.
--                                               Returns true, or false for a k that is not a lot.
--                                               Pier<k>.Spawn (a neutral SpawnLocation) is Enabled on
--                                               lot 1 and on owned lots only: a vacant lot 2..4 never
--                                               catches a spawn; the server sets RespawnLocation.
--   PierBuilder.owner(k) / .pier(k) / .isVacant(k) / .lotCount / .standIns
--   The module-level functions below (PierBuilder.setExhibit ...) mean LOT 1. A server from before
--   phase 18 never calls setOwner: when lot 1 still shows its stand-in, the first module-level
--   call takes the stand-in away (bare lot, name sign by the old rule: the player who has been
--   here longest), so that server keeps working unchanged.
--
-- per-lot functions (module level = lot 1, PierBuilder.forLot(k).<name> = lot k)
--   setExhibit(slotIndex, speciesId | nil, variant?)   fish in the tank at Config.tankHome(slot)
--                                  variant = { size = "Standard" | "Large" | "Giant" | "Colossal",
--                                              mutation = "Natural" | "Gilded" | "Prismatic" | "Celestial" }
--                                  (optional, phase 7): the creature is built bigger and wears the mutation
--                                  (phase 17) variant.tier (1..6) or variant.tierName = the COPY's rolled
--                                  rarity: the exhibit is as big as a copy of that rarity, whatever
--                                  the species (a Common Wildtide Stag is small, a Secret Sunstar Koi
--                                  huge). Without it (an old caller) the species' legacy tier is used.
--   setDisc(slotIndex, lit)         brass name plate on the tank apron
--   setMedallion(lit)
--   setSign(text)
--   setDial(strength)
--   setCoralTease(visible)
--   setRigTier(level)               1..20 (phase 30): the pull-up station becomes the owner's model
--                                               OceanAssets.Pull[pull_NN] (Training.Rig.Look); the
--                                               invisible contract part Training.Rig.Bar stays put.
--                                               Falls back to the procedural frames when the model is missing.
--   setSlamLevel(level)             1..15: the barbell becomes OceanAssets.Slam[slam_NN]
--                                               (Station.Bar.Look, scaled 5 / 4.19); Shaft / PlateL/R /
--                                               SleeveL/R stay as invisible contract parts.
--
-- Attributes the client reads: Station.Bar and Training.Rig carry Level (1..15), Real (the owner's
-- model is in use) and Rev (counts up after every rebuild); Bar also Scale, HeadRadius, RestY.
--   setBait(index, unlocked?)       0..12 (phase 9, the Bait Shop's twelve foods; a food id
--                                               string is understood as well): lights that
--                                               food on the stall's shelves (0 = bare chain: none lit).
--                                               Optional `unlocked` = how many foods the owner has
--                                               unlocked (they unlock in order): the others are dimmed
--   setStallOwner(userId | nil)     attribute OwnerUserId on Shop.Counter, the part that
--                                               carries the CollectionService tag "BaitStall", and on
--                                               the pads; names that player on the name sign when the
--                                               player is in the server (setOwner does all of this).
--   setRecordPlaque(plaque | nil)   (phase 22) the record plaque hanging under the name sign
--                                               (Pier<k>.RecordPlaque): plaque = { key, title, text,
--                                               speciesId?, tier?, tierName?, owner? } (the server's
--                                               favourite record, PAYLOADS section 5); nil hides it.
--                                               setOwner (a new owner or vacant) and a clear hide it.
--   setFeatured(slotIndex | nil, uid?)  (phase 22) Exhibit<slot> carries Featured = true, every other
--                                               exhibit of the lot none (the server also sets it itself)
--   Phase 22 exhibit attributes: Name (the species' name), Uid (variant.uid when given), Featured
--                                               (variant.featured), Arrival (server time, set when ONE
--                                               new copy lands in a slot on its own: a dock / swap /
--                                               replace; never on a whole-lot redraw, the stand-in or a
--                                               clear; TankSwim plays the arrival from it)
--   setPlotName(text | nil)         the small name sign in front of the plot (Pier<k>.PlotSign,
--                                               phase 14; e.g. "rekw's Plot"). nil: the sign goes back
--                                               to the lot's own text (its owner's name, or its
--                                               stand-in's while it is vacant).
--   Phase 14 layout: the pull-up station (Training) and the bait stall (Shop) stand on the plaza
--                                               sand in FRONT of the plot (Config.layout.pullup / .shop),
--                                               with their pads; the plot floor is one clean glass pane.
--   PierBuilder.buildPlotShell(parent, offset, opts)   the same glass plot floor and under-floor
--                                               aquarium (with the hatch) as a loose model, moved by
--                                               `offset` (nobody uses it since phase 18: HubBuilder
--                                               builds no stand-in plots any more)
--
--   Phase 10 (walk-on pads): every pier has three glowing green circles:
--                                               Pier<k>.Pads.PadBait / PadGym / PadTank (CollectionService
--                                               tag "OceanPad"; attributes Kind, Radius, Shown, Label,
--                                               DashRadius, Hold (a WORLD point: on this lot), HoldRadius,
--                                               OwnerUserId: see "walk-on pads" below). The client
--                                               module Pads owns what they do.
--
-- Conventions: outward (open water) is -Z, slab tops Y = 0.5, water surface Y = -1.5.
-- Roblox cylinders have their axis along the part's X axis: AXIS_Y / AXIS_Z turn them upright / along Z.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))

-- Catalog (pure data: the 15 equipment levels and the 72 creatures). Optional: without it the
-- lot keeps the primitive equipment and reads creatures from Config.species.
local Catalog = nil
do
	local module = Ocean:FindFirstChild("Catalog")
	if module then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" then
			Catalog = result
		end
	end
end

local L = Config.layout

local PierBuilder = {}

----------------------------------------------------------------------------------------
-- the four lots (phase 18). Everything below is written in LOT 1's coordinates; CUR is the lot
-- the running call works on and OFF its offset. Nothing in this module yields.
----------------------------------------------------------------------------------------
local ZERO = Vector3.new(0, 0, 0)
local LOT_OFFSETS = (type(L.lotOffsets) == "table" and #L.lotOffsets > 0) and L.lotOffsets or { 0, 44, -44, 88 }
local LOT_COUNT = #LOT_OFFSETS
local LOTS = {}
for k = 1, LOT_COUNT do
	LOTS[k] = {
		k = k,
		offset = Vector3.new(tonumber(LOT_OFFSETS[k]) or 0, 0, 0),
		pier = nil, -- Workspace.Ocean.Piers.Pier<k> (the one build() made last)
		owner = nil, -- userId, nil = vacant
		ownerName = nil, -- the owner's display name
		standIn = false, -- the lot shows its stand-in neighbour
		legacy = false, -- lot 1 only: drawn through the module-level functions by a server that never calls setOwner
		signTold = false, -- setPlotName gave the name sign its text ...
		signLast = nil, -- ... this one
		plaque = nil, -- (phase 22) the record plaque shown (setRecordPlaque), nil = hidden
		burst = nil, -- (phase 22) the setExhibit calls of the running burst (arrivals)
	}
end
local CUR = LOTS[1]
local OFF = ZERO

-- runs fn(...) as lot `lot`; the lot that was current before is current again afterwards, also
-- after an error (which is passed on with its traceback)
local function runIn(lot, fn, ...)
	local keepLot, keepOff = CUR, OFF
	CUR, OFF = lot, lot.offset
	local res = table.pack(xpcall(fn, debug.traceback, ...))
	CUR, OFF = keepLot, keepOff
	if not res[1] then
		error(res[2], 0)
	end
	return table.unpack(res, 2, res.n)
end

-- runs fn(...) with the lot's offset switched off: for things that are built in a frame of their
-- own and moved afterwards (the bait stall, buildPlotShell)
local function unshifted(fn, ...)
	local keepOff = OFF
	OFF = ZERO
	local res = table.pack(xpcall(fn, debug.traceback, ...))
	OFF = keepOff
	if not res[1] then
		error(res[2], 0)
	end
	return table.unpack(res, 2, res.n)
end

local function validLot(k)
	return type(k) == "number" and k == math.floor(k) and k >= 1 and k <= LOT_COUNT
end

-- The STAND-IN neighbours: what a VACANT lot shows (PierBuilder.setOwner(k, nil)), by lot. Lots 2
-- to 4 carry the personas HubBuilder's decorative neighbour lots had before phase 18 (the same
-- names, creatures and rarities; "steel" / "gold" became equipment levels), lot 1 has one of its own.
--   owner            the name on the plot's sign ("<owner>'s Plot")
--   rig, slam        level 1..15 of the pull-up station and of the barbell
--   bait, unlocked   the food lit on the stall's shelf (0 = none) and how many are unlocked
--   fish, tiers      the creatures in the tank (slot 1, 2, ...) and each copy's rarity 1..6
--   empty = true     an empty plot: nothing in the tank, level-1 equipment, sign "EMPTY PLOT"
local STANDINS = {
	{
		owner = "ReefRangerKai", rig = 3, slam = 3, bait = 2, unlocked = 3,
		fish = { "31-Opalglass-Koi", "20-Glacier-Chick", "37-Bubble-Sprite", "21-Moonveil-Jelly", "26-Dreamtide-Dumbo" },
		tiers = { 1, 2, 1, 3, 2 },
	},
	{
		owner = "CaptainFinn", rig = 2, slam = 2, bait = 1, unlocked = 2,
		fish = { "01-Sunstar-Koi", "02-Firefly-Clownfox", "07-Moonbow-Tang", "03-Thunderpuff" },
		tiers = { 1, 2, 1, 3 },
	},
	{
		owner = "CoralQueenMaya", rig = 5, slam = 6, bait = 5, unlocked = 6,
		fish = { "08-Rosefin-Hippocamp", "09-Daybreak-Manta", "04-Lotus-Isle-Turtle", "05-Dawnbreaker-Marlin", "13-Jade-Whiskercat", "14-Sunseed-Otter", "10-Boltjaw-Hammerhead", "19-Stardrop-Sprite" },
		tiers = { 2, 3, 4, 5, 1, 2, 4, 1 },
	},
	{ empty = true },
}

local PI = math.pi
local V3 = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local rgb = Color3.fromRGB

local AXIS_Y = ANG(0, 0, PI / 2) -- cylinder standing upright
local AXIS_Z = ANG(0, PI / 2, 0) -- cylinder lying along Z
local FACE_BACK = ANG(0, -PI / 2, 0) -- cylinder along Z whose Right (+X) face looks toward +Z

local SIDE = { [-1] = "L", [1] = "R" }
local MAT = Enum.Material
local FONT_BIG = Enum.Font.FredokaOne
local FONT_SMALL = Enum.Font.GothamBold

-- layout (Revision A: plot-land). Falls back to the contract numbers until Config carries them.
local REV_A = L.plot ~= nil and L.launchPad ~= nil
local PAD = REV_A and L.launchPad or { center = V3(0, 0, -8), size = V3(36, 1, 14) }
local PLOT = REV_A and L.plot or { center = V3(0, 0, 30), size = V3(34, 1, 32) }
-- The aquarium is UNDER the plot: its water volume fills the plot footprint below the glass
-- floor. Config carries it once L.hatch exists; until then the same numbers are used from here.
local UNDER = L.hatch ~= nil and L.tank ~= nil
local TANK = UNDER and L.tank or { center = V3(0, -7.6, 30), size = V3(32, 13.8, 30) }
local HATCH = UNDER and L.hatch or { center = V3(0, 0.5, 41.25), radius = 2.5 }
-- (phase 23) the glass aquarium try-out: Config.layout.aquariumStyle == "glass" (the attribute
-- ReplicatedStorage.Ocean.AquariumStyle) builds a walk-in glass room on the plot
-- (buildGlassAquarium) instead of the tank under the glass floor; nil / "classic" builds exactly
-- what it always did.
local GLASS = (L.aquariumStyle == "glass" and type(L.glass) == "table") and L.glass or nil
local GLASS_T = 0.6 -- thickness of the glass plot floor
local RIM_W = 1 -- thickness of the tank walls: the outer stud of the ONE glass pane lies over their tops
local LEDGE_T = 0.32 -- phase 14: the sand ledge that caps the wall tops under the glass (0.3 thick + a 0.02 gap)
local FLOOR_COLS = 5 -- (phase 14: the floor is one pane; this old grid is not built any more)
local FLOOR_ROWS = 4
local PULLUP = REV_A and L.pullup
	or { barCenter = V3(-11, 7.704, 10), barLength = 6.9, standPos = V3(-11, 0.5, 10), upgradePost = V3(-15.5, 0.5, 5) }
local SHOP = REV_A and L.shop or { pos = V3(12.5, 0.5, 10.2), counter = V3(12.5, 3.2, 7.4), yaw = -PI / 2 }
-- phase 14 (the owner: no blue and yellow edges round the glass): the plot's fence and gate posts
-- are light wood and cream. GATE_ARCH = true brings the tall gate arch back (posts, beam,
-- bunting; never the big name board: the plot's name is on the small sign Pier1.PlotSign).
local FENCE_LOOK = { post = rgb(232, 196, 142), band = rgb(252, 244, 224), cap = rgb(252, 244, 224) }
local GATE_ARCH = false
local SPAWN = REV_A and L.spawn or V3(0, 3, 9)
local TOP = L.deckTopY or 0.5

-- { column (-1 left .. 1 right), row (-1 gate side, 1 back), layer (1 upper, 2 lower) }
local TANK_CELLS = {
	{ 0, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 }, { 0, 1, 2 }, { -1, -1, 2 }, { 1, -1, 2 },
	{ 0, -1, 2 }, { 1, 1, 2 }, { -1, 1, 2 }, { 0, 1, 1 }, { -1, -1, 1 }, { 1, -1, 1 },
}

local function tankHome(index)
	if UNDER and Config.tankHome then
		return Config.tankHome(index)
	end
	local cell = TANK_CELLS[(index - 1) % #TANK_CELLS + 1]
	local top = TANK.center.Y + TANK.size.Y * 0.5
	return V3(TANK.center.X + cell[1] * TANK.size.X * 0.3, top - ((cell[3] == 1) and 3.3 or 8.9), TANK.center.Z + cell[2] * TANK.size.Z * 0.23)
end

-- edges of the floor grid inside the rim, and the cell the hatch replaces
local function floorGrid()
	local x0 = PLOT.center.X - PLOT.size.X * 0.5 + RIM_W
	local x1 = PLOT.center.X + PLOT.size.X * 0.5 - RIM_W
	local z0 = PLOT.center.Z - PLOT.size.Z * 0.5 + RIM_W
	local z1 = PLOT.center.Z + PLOT.size.Z * 0.5 - RIM_W
	local cw = (x1 - x0) / FLOOR_COLS
	local rd = (z1 - z0) / FLOOR_ROWS
	local mid = math.floor(FLOOR_COLS / 2)
	return {
		x0 = x0, x1 = x1, z0 = z0, z1 = z1, cw = cw, rd = rd,
		hx0 = x0 + mid * cw, hx1 = x0 + (mid + 1) * cw, -- hatch cell
		hz0 = z1 - rd, hz1 = z1,
	}
end

local CREATURES = {}
if Catalog and type(Catalog.creatures) == "table" then
	for _, rec in ipairs(Catalog.creatures) do
		if type(rec) == "table" and rec.id ~= nil then
			CREATURES[rec.id] = rec
		end
	end
end

local function creatureRecord(speciesId)
	return CREATURES[speciesId] or (Config.species and Config.species[speciesId])
end

-- longest side of a creature in the big tank: small for a common, huge for a secret, never
-- taller than its swimming layer (FishFactory.tankLength knows each model's proportions)
-- (phase 17) `tier` = the copy's rolled rarity (nil = the species' legacy tier)
local function exhibitLength(speciesId, sizeName, tier)
	if type(FishFactory.tankLength) == "function" then
		return FishFactory.tankLength(speciesId, sizeName, tier)
	end
	return math.clamp(FishFactory.length(speciesId, sizeName, tier) * 2.2, 3.6, 9)
end

-- a rarity given as a number (1..6) or as its name -> 1..6 | nil
local EXHIBIT_TIER = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5, Secret = 6 }
local function exhibitTier(value)
	if type(value) == "string" and EXHIBIT_TIER[value] then
		return EXHIBIT_TIER[value]
	end
	local n = tonumber(value)
	if n == nil or n ~= n then
		return nil
	end
	return math.clamp(math.floor(n + 0.5), 1, 6)
end

-- palette (tight: navy iron, hazard orange, brass, cream, aqua glow, coral strip, warm wood) -------
local NAVY = rgb(26, 44, 98)
local NAVY_DARK = rgb(15, 26, 62)
local IRON = rgb(58, 66, 86)
local ORANGE = rgb(255, 122, 26)
local ORANGE_DARK = rgb(214, 86, 12)
local BRASS = rgb(214, 170, 76)
local BRASS_LIT = rgb(255, 214, 112)
local CREAM = rgb(252, 244, 224)
local AQUA = rgb(96, 232, 255)
local MINT = rgb(98, 240, 170)
local UP_GREEN = rgb(52, 208, 112)
local STEEL = rgb(200, 206, 216)
local STEEL_DARK = rgb(86, 94, 114)
local GRIP = rgb(40, 44, 58)
local ROPE = rgb(236, 214, 168)
local WOOD = rgb(206, 156, 100)
local WOOD_LIGHT = rgb(232, 196, 142)
local WOOD_DARK = rgb(128, 86, 54)
local CORAL_A = rgb(250, 196, 176)
local CORAL_B = rgb(240, 108, 112)
local SAND = rgb(236, 206, 150)
local LAWN = rgb(104, 182, 88) -- the launch strip is a lawn now (the owner did not like the pink checker)
local ROCK = rgb(108, 122, 146)
local ROCK_DARK = rgb(78, 90, 114)
local WEED = rgb(64, 190, 120)
local WEED_DARK = rgb(34, 140, 96)
local WATER = rgb(40, 160, 230)
local PINK_A = rgb(255, 128, 176)
local PINK_B = rgb(255, 160, 198)
local PINK_C = rgb(238, 98, 150)
local GOLD = rgb(255, 204, 64)
local WHITE = rgb(255, 255, 255)

----------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------
-- cf may be a CFrame or a Vector3. solid = true makes the part collidable; everything else is decor.
local function mk(parent, name, shape, size, cf, color, material, solid)
	local p
	if shape == "Wedge" then
		p = Instance.new("WedgePart")
	else
		p = Instance.new("Part")
		if shape == "Ball" then
			p.Shape = Enum.PartType.Ball
		elseif shape == "Cylinder" then
			p.Shape = Enum.PartType.Cylinder
		end
	end
	if typeof(cf) == "Vector3" then
		cf = CF(cf)
	end
	local isSolid = solid == true
	p.Name = name
	p.Size = size
	p.CFrame = cf + OFF -- (phase 18) lot 1's coordinates, moved to the current lot
	p.Color = color
	p.Material = material or MAT.SmoothPlastic
	p.Anchored = true
	p.CanCollide = isSolid
	p.CanQuery = isSolid
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- axis-aligned block by size and centre
local function box(parent, name, sx, sy, sz, x, y, z, color, material, solid)
	return mk(parent, name, "Block", V3(sx, sy, sz), CF(x, y, z), color, material, solid)
end

-- upright cylinder from y0 to y1
local function pole(parent, name, x, y0, y1, z, d, color, material)
	return mk(parent, name, "Cylinder", V3(y1 - y0, d, d), CF(x, (y0 + y1) * 0.5, z) * AXIS_Y, color, material)
end

-- flat disc (upright cylinder) by centre
local function disc(parent, name, x, y, z, d, h, color, material)
	return mk(parent, name, "Cylinder", V3(h, d, d), CF(x, y, z) * AXIS_Y, color, material)
end

local function ball(parent, name, d, pos, color, material)
	local p = mk(parent, name, "Ball", V3(d, d, d), CF(pos), color, material)
	p.CastShadow = false
	return p
end

local function aim(a, b)
	local dir = b - a
	if math.abs(dir.X) < 0.001 and math.abs(dir.Z) < 0.001 then
		return CFrame.lookAt((a + b) * 0.5, b, V3(1, 0, 0))
	end
	return CFrame.lookAt((a + b) * 0.5, b)
end

-- round bar from a to b
local function tube(parent, name, a, b, thick, color, material)
	return mk(parent, name, "Cylinder", V3((b - a).Magnitude, thick, thick), aim(a, b) * AXIS_Z, color, material)
end

-- square bar from a to b (w across, h up)
local function strut(parent, name, a, b, w, h, color, material)
	return mk(parent, name, "Block", V3(w, h, (b - a).Magnitude), aim(a, b), color, material)
end

local function rope(parent, a, b, sag, thick)
	local mid = (a + b) * 0.5 - V3(0, sag, 0)
	tube(parent, "Rope", a, mid, thick or 0.2, ROPE, MAT.SmoothPlastic).CastShadow = false
	tube(parent, "Rope", mid, b, thick or 0.2, ROPE, MAT.SmoothPlastic).CastShadow = false
end

local function folder(parent, name)
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function newModel(parent, name)
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

local function pointLight(parent, color, brightness, range)
	local light = Instance.new("PointLight")
	light.Name = "Light"
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Shadows = false
	light.Parent = parent
	return light
end

-- invisible anchor for lights / particles
local function ghost(parent, name, pos, size)
	local p = mk(parent, name, "Block", size or V3(0.2, 0.2, 0.2), CF(pos), WHITE)
	p.Transparency = 1
	p.CastShadow = false
	return p
end

local function emitter(parent, props)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Fx"
	for key, value in pairs(props) do
		e[key] = value
	end
	e.Parent = parent
	return e
end

local function surfaceGui(adornee, face, width, height, name)
	local gui = Instance.new("SurfaceGui")
	gui.Name = name or "Gui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(width, height)
	gui.LightInfluence = 0.4
	gui.AlwaysOnTop = false
	gui.Parent = adornee
	return gui
end

local function label(parent, name, text, position, size, color, font)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.Position = position
	l.Size = size
	l.Font = font or FONT_BIG
	l.Text = text
	l.TextColor3 = color
	l.TextScaled = true
	l.TextWrapped = true
	l.Parent = parent
	return l
end

-- one full-face text label on a part
local function faceText(part, face, width, height, text, color, guiName, labelName)
	local gui = surfaceGui(part, face, width, height, guiName)
	return label(gui, labelName or "Text", text, UDim2.new(0.05, 0, 0.08, 0), UDim2.new(0.9, 0, 0.84, 0), color)
end

-- the current lot's pier: the one build() made last, else Workspace.Ocean.Piers.Pier<k>
local function getPier()
	local lot = CUR
	local pier = lot.pier
	if pier and pier.Parent then
		return pier
	end
	local ocean = workspace:FindFirstChild("Ocean")
	local piers = ocean and ocean:FindFirstChild("Piers")
	return piers and piers:FindFirstChild("Pier" .. lot.k)
end

-- find("Aquarium", "Plates", "Plate1") -> instance or nil
local function find(...)
	local node = getPier()
	for i = 1, select("#", ...) do
		if not node then
			return nil
		end
		node = node:FindFirstChild((select(i, ...)))
	end
	return node
end

local function defaultSignText()
	local text = "Pull-ups build Strength"
	pcall(function()
		local levels = Catalog and Catalog.levels
		if type(levels) == "table" and levels[1] and levels[2] then
			local reps = math.max(1, math.ceil(levels[2].at / levels[1].xp))
			text = tostring(reps) .. " reps to Lv. 2"
		end
	end)
	return text
end

-- needle pose for a strength value: 0..50 sweeps 270 degrees clockwise (seen from +Z),
-- from lower-left through the top to lower-right
local function needleCFrame(center, strength)
	local frac = math.clamp((tonumber(strength) or 0) / 50, 0, 1)
	local theta = math.rad(135 - 270 * frac)
	return CF(center + V3(0, 0, 0.2)) * ANG(0, 0, theta) * CF(0, 0.45, 0)
end

----------------------------------------------------------------------------------------
-- small reusable props
----------------------------------------------------------------------------------------
local function lantern(parent, pos, lit)
	box(parent, "LanternCap", 0.66, 0.14, 0.66, pos.X, pos.Y + 0.4, pos.Z, NAVY_DARK)
	box(parent, "LanternBase", 0.66, 0.14, 0.66, pos.X, pos.Y - 0.4, pos.Z, NAVY_DARK)
	local glow = box(parent, "LanternGlow", 0.44, 0.66, 0.44, pos.X, pos.Y, pos.Z, rgb(255, 224, 150), MAT.Neon)
	glow.CastShadow = false
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			box(parent, "LanternBar", 0.08, 0.7, 0.08, pos.X + sx * 0.27, pos.Y, pos.Z + sz * 0.27, BRASS, MAT.Metal).CastShadow = false
		end
	end
	ball(parent, "LanternRing", 0.24, pos + V3(0, 0.56, 0), BRASS, MAT.Metal)
	if lit then
		pointLight(glow, rgb(255, 206, 128), 0.8, 12)
	end
end

local function crate(parent, x, y, z, s, yaw, color)
	local cf = CF(x, y + s * 0.5, z) * ANG(0, yaw, 0)
	mk(parent, "Crate", "Block", V3(s, s, s), cf, color or WOOD, MAT.WoodPlanks, true)
	local e = s * 0.5
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			mk(parent, "CrateEdge", "Block", V3(0.2, s + 0.08, 0.2), cf * CF(sx * e, 0, sz * e), WOOD_DARK, MAT.Wood)
		end
		mk(parent, "CrateRim", "Block", V3(s + 0.08, 0.2, s + 0.08), cf * CF(0, sx * e, 0), WOOD_DARK, MAT.Wood)
	end
end

local function barrel(parent, x, y, z, color)
	pole(parent, "Barrel", x, y, y + 2, z, 1.5, color or WOOD, MAT.WoodPlanks).CanCollide = true
	disc(parent, "BarrelBelly", x, y + 1, z, 1.66, 0.9, color or WOOD, MAT.WoodPlanks)
	disc(parent, "BarrelHoop", x, y + 0.45, z, 1.62, 0.16, IRON, MAT.Metal)
	disc(parent, "BarrelHoop", x, y + 1.55, z, 1.62, 0.16, IRON, MAT.Metal)
	disc(parent, "BarrelLid", x, y + 2.02, z, 1.3, 0.06, WOOD_DARK, MAT.Wood)
end

-- flat coil of rope lying on the ground
local function ropeCoil(parent, x, y, z)
	disc(parent, "RopeCoil", x, y + 0.11, z, 1.5, 0.22, ROPE, MAT.SmoothPlastic)
	disc(parent, "RopeCoil", x, y + 0.3, z, 1.2, 0.2, ROPE, MAT.SmoothPlastic)
	disc(parent, "RopeCoilHole", x, y + 0.36, z, 0.6, 0.1, WOOD_DARK)
end

----------------------------------------------------------------------------------------
-- ground: launch pad slab (lot 1's section of the shared launch strip) + fenced plot + gate
----------------------------------------------------------------------------------------
local PLANK_TONES = { rgb(204, 150, 98), rgb(190, 136, 86), rgb(212, 160, 108), rgb(182, 128, 80) }

-- plot floor (phase 14): ONE clear, solid glass pane over the whole plot footprint. No rim, no
-- beams, no brass strips or bosses: the owner wants a clean window onto the fish. The pane's
-- outer stud lies over the tops of the tank walls; there a ledge of beach sand (FloorFrame.Rim:
-- UNDER the glass, not a frame on it) hides the wall tops, so the glass meets the plaza's stone
-- coping with nothing navy or yellow in between. Children of `pier`: PlotFloor and the folder
-- FloorFrame. Shared with the neighbour lots through PierBuilder.buildPlotShell.
local function buildGlassFloor(pier)
	local qc, qs = PLOT.center, PLOT.size
	local glassY = TOP - GLASS_T * 0.5
	local pane = mk(pier, "PlotFloor", "Block", V3(qs.X, GLASS_T, qs.Z), CF(qc.X, glassY, qc.Z), rgb(201, 236, 250), MAT.SmoothPlastic, true)
	pane.Transparency = 0.84
	pane.Reflectance = 0.14
	pane.CastShadow = false
	if GLASS then
		-- (phase 23) the glass room stands on it: a plain sandstone floor (nothing below to look at)
		pane.Transparency = 0
		pane.Reflectance = 0
		pane.Material = MAT.Sandstone
		pane.Color = rgb(226, 208, 168)
	end

	local frame = folder(pier, "FloorFrame")
	local ledgeT = LEDGE_T - 0.02
	local ledgeY = TOP - GLASS_T - 0.02 - ledgeT * 0.5
	local w = RIM_W + 0.06 -- a hair over the walls' inner faces: no two faces share a plane
	local hx, hz = qs.X * 0.5, qs.Z * 0.5
	for s = -1, 1, 2 do
		box(frame, "Rim", w, ledgeT, qs.Z, qc.X + s * (hx - w * 0.5), ledgeY, qc.Z, SAND, MAT.Sand).CastShadow = false
		box(frame, "Rim", qs.X - w * 2, ledgeT, w, qc.X, ledgeY, qc.Z + s * (hz - w * 0.5), SAND, MAT.Sand).CastShadow = false
	end

	if GLASS then
		return -- (phase 23) no glass sheen on a sandstone floor
	end

	-- The owner: "it almost looks like the player can walk into the water ... make sure it looks a bit
	-- glassy so people know there's a floor, but keep it as clear as possible". So the pane says
	-- "glass" with light only: a polished edge line just inside its border and a few faint diagonal
	-- glints lying on its surface. All white, paper-thin, no collisions, nothing navy or yellow and
	-- nothing across the middle of the view of the fish.
	local function sheen(name, size, cf, transparency)
		local p = mk(frame, name, "Block", size, cf, rgb(255, 255, 255), MAT.SmoothPlastic, false)
		p.Transparency = transparency
		p.CastShadow = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		return p
	end
	local inset, edgeW = 0.2, 0.2
	for s = -1, 1, 2 do
		sheen("Edge", V3(qs.X - inset * 2, 0.03, edgeW), CF(qc.X, TOP + 0.012, qc.Z + s * (hz - inset)), 0.2)
		sheen("Edge", V3(edgeW, 0.03, qs.Z - inset * 2), CF(qc.X + s * (hx - inset), TOP + 0.012, qc.Z), 0.2)
	end
	local turn = CFrame.Angles(0, math.rad(38), 0)
	-- { x, z (from the pane's centre), length, width, transparency }
	local glints = {
		{ -7.5, -7.5, 12, 1.7, 0.72 },
		{ -5.0, -6.2, 9, 0.5, 0.66 },
		{ -9.8, -8.5, 6.5, 0.32, 0.72 },
		{ 8.2, 7.6, 10, 1.2, 0.76 },
		{ 10.2, 8.7, 6.5, 0.38, 0.7 },
		{ -1.5, 9.5, 5, 0.3, 0.78 },
	}
	for _, g in ipairs(glints) do
		sheen("Glint", V3(g[3], 0.02, g[4]), CF(qc.X + g[1], TOP + 0.011, qc.Z + g[2]) * turn, g[5])
	end
end

local function buildGround(pier, decor)
	-- launch pad -------------------------------------------------------------------------
	local pc, ps = PAD.center, PAD.size
	local z0 = pc.Z - ps.Z * 0.5 -- seaward edge
	local z1 = pc.Z + ps.Z * 0.5
	local x0 = pc.X - ps.X * 0.5
	local deck = mk(pier, "Deck", "Block", ps, CF(pc.X, TOP - ps.Y * 0.5, pc.Z), LAWN, MAT.Grass, true)
	pier.PrimaryPart = deck

	local paint = folder(pier, "Paint")
	local function flat(name, sx, sz, x, z, color, lift)
		local p = box(paint, name, sx, 0.04, sz, x, TOP + (lift or 0.02), z, color)
		p.CastShadow = false
		return p
	end
	-- hazard band along the open seaward edge
	local blocks = math.floor(ps.X / 2 + 0.5)
	local bw = ps.X / blocks
	-- (the owner asked for plain grass: no hazard lip, cream line or navy back line)
	local _ = blocks + bw + z1 + x0
	-- coral checker, same two-row rhythm and colours as the rest of the shared strip
	local rows = 2
	local cols = math.max(1, math.floor(ps.X / 6 + 0.5))
	local tw, td = ps.X / cols, ps.Z / rows
	for r = 1, rows do
		for c = 1, cols do
			-- (no checker tiles any more: plain grass)
			local _ = tw + td + r + c
		end
	end

	-- plot floor: clear glass over the aquarium (buildGlassFloor) -------------------------------
	local qc, qs = PLOT.center, PLOT.size
	local px0, px1 = qc.X - qs.X * 0.5, qc.X + qs.X * 0.5
	local pz0, pz1 = qc.Z - qs.Z * 0.5, qc.Z + qs.Z * 0.5
	buildGlassFloor(pier)

	-- low chunky fence -----------------------------------------------------------------------
	local fence = newModel(pier, "Fence")
	local fx0, fx1, fz0, fz1 = px0 + 0.5, px1 - 0.5, pz0 + 0.5, pz1 - 0.5
	local seen = {}
	local function fencePost(x, z)
		local key = math.floor(x * 10 + 0.5) .. ":" .. math.floor(z * 10 + 0.5)
		if seen[key] then
			return
		end
		seen[key] = true
		box(fence, "Post", 0.8, 2.2, 0.8, x, TOP + 1.1, z, FENCE_LOOK.post, MAT.Wood)
		box(fence, "PostBand", 0.9, 0.26, 0.9, x, TOP + 1.82, z, FENCE_LOOK.band)
		ball(fence, "PostCap", 0.72, V3(x, TOP + 2.32, z), FENCE_LOOK.cap)
	end
	local function run(ax, az, bx, bz, spans, skipLast)
		local last = skipLast and spans - 1 or spans
		for i = 0, last do
			local f = i / spans
			fencePost(ax + (bx - ax) * f, az + (bz - az) * f)
		end
		local len = math.abs(bx - ax) + math.abs(bz - az)
		local alongX = math.abs(bx - ax) > math.abs(bz - az)
		local mx, mz = (ax + bx) * 0.5, (az + bz) * 0.5
		for _, y in ipairs({ 0.8, 1.42 }) do
			if alongX then
				box(fence, "Rail", len, 0.38, 0.3, mx, TOP + y, mz, CREAM)
			else
				box(fence, "Rail", 0.3, 0.38, len, mx, TOP + y, mz, CREAM)
			end
		end
		local wall
		if alongX then
			wall = box(fence, "Barrier", len, 2.4, 0.5, mx, TOP + 1.2, mz, CREAM, nil, true)
		else
			wall = box(fence, "Barrier", 0.5, 2.4, len, mx, TOP + 1.2, mz, CREAM, nil, true)
		end
		wall.Transparency = 1
		wall.CastShadow = false
	end
	local gateHalf = 4.6
	run(fx0, fz0, fx0, fz1, 8)
	run(fx1, fz0, fx1, fz1, 8)
	run(fx0, fz1, fx1, fz1, 8)
	run(fx0, fz0, qc.X - gateHalf, fz0, 3, true)
	run(fx1, fz0, qc.X + gateHalf, fz0, 3, true)

	-- gate (phase 14): two low posts with a lantern each. The tall arch and its big "YOUR PLOT"
	-- board are gone: the plot's name is on the small sign in front of the plot (buildPlotSign).
	-- GATE_ARCH = true brings the arch back (posts, beam, bunting), never the board.
	local gate = newModel(pier, "Gate")
	if GATE_ARCH then
		for sx = -1, 1, 2 do
			local gx = qc.X + sx * gateHalf
			box(gate, "GatePost", 1.2, 8.3, 1.2, gx, TOP + 4.15, fz0, FENCE_LOOK.post, MAT.Wood, true)
			box(gate, "GateFoot", 1.7, 0.6, 1.7, gx, TOP + 0.3, fz0, FENCE_LOOK.band)
			box(gate, "LanternArm", 0.16, 0.16, 1.0, gx, TOP + 6.5, fz0 - 0.9, FENCE_LOOK.cap)
			lantern(gate, V3(gx, TOP + 5.75, fz0 - 1.2), true)
		end
		local beamY = TOP + 8.65
		box(gate, "GateBeam", gateHalf * 2 + 2.6, 0.7, 1.0, qc.X, beamY, fz0, FENCE_LOOK.post, MAT.Wood)
		local flagColors = { ORANGE, AQUA, CREAM }
		for i = 1, 9 do
			local fx = qc.X + (i - 5) * 0.86
			local flag = mk(gate, "Bunting", "Block", V3(0.62, 0.62, 0.1), CF(fx, beamY - 0.36, fz0) * ANG(0, 0, PI / 4), flagColors[i % 3 + 1])
			flag.CastShadow = false
		end
	else
		for sx = -1, 1, 2 do
			local gx = qc.X + sx * gateHalf
			box(gate, "GatePost", 1.1, 3.2, 1.1, gx, TOP + 1.6, fz0, FENCE_LOOK.post, MAT.Wood, true)
			box(gate, "GateFoot", 1.5, 0.4, 1.5, gx, TOP + 0.2, fz0, FENCE_LOOK.band)
			box(gate, "GateCollar", 1.3, 0.22, 1.3, gx, TOP + 3.2, fz0, FENCE_LOOK.cap)
			lantern(gate, V3(gx, TOP + 3.85, fz0), true)
		end
	end

	-- (phase 14: no welcome mat inside the gate: nothing navy lies on the glass)

	-- corner dressing (little: the floor is a window)
	local dz = pz0 + 2.3
	crate(decor, px1 - 2.6, TOP, dz, 2, 0.2)
	crate(decor, px1 - 2.7, TOP + 2, dz + 0.1, 1.4, -0.3, WOOD_LIGHT)
	barrel(decor, px0 + 2.2, TOP, GLASS and (pz0 + 2.3) or (pz1 - 2.2), rgb(190, 140, 92)) -- (phase 23: the glass room fills the back)
	-- tall lantern posts framing the tank at the back corners
	for sx = -1, 1, 2 do
		local lx, lz = qc.X + sx * (qs.X * 0.5 - 2.2), pz1 - 2
		if sx == -1 then
			lz = pz1 - 6.6
		end
		if GLASS then
			lz = pz0 + 4.4 -- (phase 23) framing the glass room's front
		end
		pole(decor, "LampPost", lx, TOP, TOP + 7, lz, 0.5, FENCE_LOOK.post, MAT.Wood) -- (phase 14: no navy / orange / brass on the glass)
		disc(decor, "LampFoot", lx, TOP + 0.2, lz, 1.3, 0.4, FENCE_LOOK.band)
		disc(decor, "LampCollar", lx, TOP + 1.2, lz, 0.7, 0.3, FENCE_LOOK.cap)
		box(decor, "LampArm", 1.6, 0.18, 0.18, lx - sx * 0.7, TOP + 6.9, lz, FENCE_LOOK.cap)
		ball(decor, "LampCap", 0.62, V3(lx, TOP + 7.1, lz), FENCE_LOOK.cap)
		lantern(decor, V3(lx - sx * 1.4, TOP + 6.2, lz), true)
	end
end

----------------------------------------------------------------------------------------
-- spawn (on the plaza in front of the gate; the plaza ground itself is HubBuilder's)
----------------------------------------------------------------------------------------
local function buildSpawn(pier)
	local spawnPad = Instance.new("SpawnLocation")
	spawnPad.Name = "Spawn"
	spawnPad.Size = V3(5, 0.2, 5)
	-- identity orientation: the front face / LookVector points to -Z (out to sea)
	spawnPad.CFrame = CF(SPAWN.X, TOP + 0.1, SPAWN.Z) + OFF
	spawnPad.Anchored = true
	spawnPad.CanCollide = false
	spawnPad.CanQuery = false
	spawnPad.CanTouch = false
	spawnPad.CastShadow = false
	spawnPad.Transparency = 1
	spawnPad.Neutral = true
	spawnPad.Duration = 0
	spawnPad.Enabled = true
	spawnPad.TopSurface = Enum.SurfaceType.Smooth
	spawnPad.BottomSurface = Enum.SurfaceType.Smooth
	for _, child in ipairs(spawnPad:GetChildren()) do
		if child:IsA("Decal") then
			child:Destroy()
		end
	end
	spawnPad.Parent = pier
end

----------------------------------------------------------------------------------------
-- the owner's equipment models: ReplicatedStorage.OceanAssets.Pull[pull_NN] / .Slam[slam_NN]
-- (Model > Body_Node / Glow1..3_Node > one MeshPart each). Origin of a pull-up station = floor
-- centre between the posts, of a slam bar = centre of the bar; the bar runs along X and the
-- decorated front looks along -Z (out to sea) at the identity rotation.
----------------------------------------------------------------------------------------
local LEVEL_COUNT = 15
if Catalog and type(Catalog.levels) == "table" and #Catalog.levels > 0 then
	LEVEL_COUNT = #Catalog.levels
end
local PULL_MODEL = (Catalog and type(Catalog.pullModel) == "table") and Catalog.pullModel or {}
local SLAM_MODEL = (Catalog and type(Catalog.slamModel) == "table") and Catalog.slamModel or {}
local PULL_BAR_H = tonumber(PULL_MODEL.barHeight) or 7.204
local PULL_BAR_R = tonumber(PULL_MODEL.barRadius) or 0.18
local SLAM_HEAD_X = tonumber(SLAM_MODEL.headX) or 4.19
local SLAM_BAR_R = tonumber(SLAM_MODEL.barRadius) or 0.2
local SLAM_SCALE = L.padX / SLAM_HEAD_X -- the two heads sit over the spring pads
-- The slam bar is turned half a turn inside Station.Bar: the game's cameras stand BEHIND the
-- avatar (toward +Z), so the faces on the heads look back at the player instead of out to sea.
local SLAM_TURN = ANG(0, PI, 0)
local REST_GAP = 0.35 -- air between a resting head and its spring pad

local function clampLevel(level)
	return math.clamp(math.floor((tonumber(level) or 1) + 0.5), 1, LEVEL_COUNT)
end

-- (phase 30, the Frontier-Gym kit) the PULL-UP station has its own count: one model per purchasable
-- bar (Strength.bars: 20 since the five Beyond Cosmic bars), while the slam bar keeps its 15
-- appearances (clampLevel above). Bars 16..20 are OceanAssets.Pull.pull_16 .. pull_20.
local PULL_COUNT = LEVEL_COUNT
do
	local ok, Strength = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Ocean"):WaitForChild("Strength"))
	end)
	if ok and type(Strength) == "table" and type(Strength.bars) == "table" and #Strength.bars > PULL_COUNT then
		PULL_COUNT = #Strength.bars
	end
end
local function clampPull(level)
	return math.clamp(math.floor((tonumber(level) or 1) + 0.5), 1, PULL_COUNT)
end

-- accent / alt colour of a level (the hues TidefitFX.Glow cycles between)
local function levelColors(level)
	local a, b = AQUA, rgb(40, 135, 252)
	local row = Catalog and Catalog.levels and Catalog.levels[level]
	if row then
		local okA, ca = pcall(Color3.fromHex, tostring(row.accent))
		local okB, cb = pcall(Color3.fromHex, tostring(row.alt))
		if okA and typeof(ca) == "Color3" then
			a = ca
		end
		if okB and typeof(cb) == "Color3" then
			b = cb
		end
	end
	return a, b
end

-- kind = "Pull" | "Slam". nil until that model has been uploaded.
local function equipAsset(kind, level)
	local assets = ReplicatedStorage:FindFirstChild("OceanAssets")
	local dir = assets and assets:FindFirstChild(kind)
	if not dir then
		return nil
	end
	local row = Catalog and Catalog.levels and Catalog.levels[level]
	local key = row and row[(kind == "Pull") and "pullModel" or "slamModel"]
	if type(key) ~= "string" then
		key = string.format("%s_%02d", string.lower(kind), level)
	end
	local model = dir:FindFirstChild(key)
	if model and model:IsA("Model") then
		return model
	end
	return nil
end

-- A clone of an equipment model named "Look", ready for the world: anchored, decorative,
-- scaled about its origin, its origin moved to `cf`.
--   Body         the textured mesh, untouched apart from the flags
--   Band1..3     the owner's Glow meshes: the imported SurfaceAppearance renders grey, so the
--                palette texture goes straight onto the MeshPart and the material is Neon
--   Glow1..3     untextured Neon copies of the bands, invisible at rest (Transparency 1). These
--                are the parts TidefitFX.Glow recolours; the client's EquipView fades them in.
-- Returns the clone and its bounds (min corner, max corner) in the origin's axes.
local function equipClone(source, level, scale, cf)
	local clone = source:Clone()
	clone.Name = "Look"
	local accent, alt = levelColors(level)
	local parts = {} -- the model's own parts (never appended to while it is being walked)
	local texture = ""
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("PackageLink") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			parts[#parts + 1] = d
			if d.Name == "Body" and d:IsA("MeshPart") and d.TextureID ~= "" then
				texture = d.TextureID
			end
		end
	end
	if #parts == 0 then
		clone:Destroy()
		error("equipment model without parts")
	end
	-- (phase 30) a Frontier-Gym bar (attribute KeepLook) is built from plain parts in its own colours and
	-- materials (Neon lanterns, crystals, aurora): only the world flags are set, nothing is repainted
	local keepLook = source:GetAttribute("KeepLook") == true
	for _, part in ipairs(parts) do
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		local band = (not keepLook) and tonumber(string.match(part.Name, "^Glow(%d)$")) or nil
		if keepLook then
			-- keep the part exactly as the kit made it
		elseif band then
			for _, child in ipairs(part:GetChildren()) do
				if child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			local tone = accent:Lerp(alt, math.clamp((band - 1) / 2, 0, 1))
			part.Material = MAT.Neon
			part.CastShadow = false
			if part:IsA("MeshPart") and texture ~= "" then
				part.TextureID = texture
				part.Color = WHITE
				part.Name = "Band" .. band
				local glow = part:Clone()
				glow.Name = "Glow" .. band
				glow.TextureID = ""
				glow.Color = tone
				glow.Transparency = 1
				glow:SetAttribute("Band", band)
				glow.Parent = part.Parent
			else
				-- no palette texture to show: the band itself is the glow
				part.Color = tone
			end
		else
			part.Material = MAT.SmoothPlastic
		end
	end
	if scale ~= 1 then
		clone:ScaleTo(scale)
	end
	local pivot = clone:GetPivot()
	local lo = V3(math.huge, math.huge, math.huge)
	local hi = V3(-math.huge, -math.huge, -math.huge)
	for _, part in ipairs(parts) do
		local rel = pivot:ToObjectSpace(part.CFrame)
		local h = part.Size * 0.5
		local rv, uv, lv = rel.RightVector, rel.UpVector, rel.LookVector
		local e = V3(
			math.abs(rv.X) * h.X + math.abs(uv.X) * h.Y + math.abs(lv.X) * h.Z,
			math.abs(rv.Y) * h.X + math.abs(uv.Y) * h.Y + math.abs(lv.Y) * h.Z,
			math.abs(rv.Z) * h.X + math.abs(uv.Z) * h.Y + math.abs(lv.Z) * h.Z
		)
		lo = lo:Min(rel.Position - e)
		hi = hi:Max(rel.Position + e)
	end
	clone:PivotTo(cf)
	return clone, lo, hi
end

-- primitive dressing of the barbell: the fallback look while a level's model is missing.
-- Every part carries the attribute Decor so applySlamLevel can clear it again.
local function buildBarDecor(bar, y, z)
	local function decor(p)
		p:SetAttribute("Decor", true)
		return p
	end
	local function barCyl(name, x, len, d, color, material)
		return decor(mk(bar, name, "Cylinder", V3(len, d, d), CF(x, y, z), color, material))
	end
	barCyl("GripC", 0, 0.5, 0.37, ORANGE)
	local plateD = L.plateRadius * 2
	local plateT = L.plateThickness
	for sx = -1, 1, 2 do
		local tag = SIDE[sx]
		local px = sx * L.barHalfSleeve
		barCyl("Grip" .. tag, sx * 1.3, 1.5, 0.36, GRIP)
		barCyl("GripRing" .. tag, sx * 2.1, 0.1, 0.44, BRASS, MAT.Metal)
		barCyl("Rope" .. tag, sx * 2.62, 0.62, 0.42, ROPE, MAT.SmoothPlastic)
		barCyl("Collar" .. tag, sx * 3.98, 0.24, 0.62, BRASS, MAT.Metal)
		-- small orange inner plate
		barCyl("Inner" .. tag, sx * 4.34, 0.3, 1.9, ORANGE)
		barCyl("Inner" .. tag .. "Hub", sx * 4.34, 0.36, 0.95, NAVY)
		-- the big navy plate's trim: orange tread band, orange face ring, aqua glow line, navy hub, brass cap
		barCyl("Plate" .. tag .. "Rim", px, 0.34, plateD + 0.07, ORANGE)
		barCyl("Plate" .. tag .. "Ring", px, plateT + 0.06, 1.96, ORANGE)
		barCyl("Plate" .. tag .. "Glow", px, plateT + 0.08, 1.46, AQUA, MAT.Neon).CastShadow = false
		barCyl("Plate" .. tag .. "Hub", px, plateT + 0.1, 1.3, NAVY)
		barCyl("Plate" .. tag .. "Cap", px, plateT + 0.18, 0.56, BRASS, MAT.Metal)
		for i = 0, 5 do
			local a = i * PI / 3 + PI / 6
			local lug = decor(mk(bar, "Plate" .. tag .. "Lug", "Block", V3(0.56, 0.2, 0.5), CF(px, y, z) * ANG(a, 0, 0) * CF(0, L.plateRadius, 0), NAVY_DARK))
			lug.CastShadow = false
		end
		for i = 0, 3 do
			local a = i * PI / 2 + PI / 4
			local off = V3(0, math.sin(a) * 0.46, math.cos(a) * 0.46)
			for f = -1, 1, 2 do
				decor(ball(bar, "Plate" .. tag .. "Bolt", 0.2, V3(px + f * (plateT * 0.5 + 0.05), y, z) + off, BRASS, MAT.Metal))
			end
		end
		barCyl("SleeveCap" .. tag, sx * 6.3, 0.12, 0.82, BRASS, MAT.Metal)
		barCyl("SleeveTip" .. tag, sx * 6.38, 0.1, 0.34, ORANGE)
	end
end

-- two rack posts behind the shaft, each with a hook reaching forward under it. Station parts
-- named "Rack<L|R>..." slide back with the hook on the client; the post and its dressing stay.
-- Rebuilt whenever the bar changes: shaftBottom = underside of the shaft at rest.
local function buildRack(station, shaftBottom, rackX, w)
	for _, child in ipairs(station:GetChildren()) do
		if child:GetAttribute("RackPart") then
			child:Destroy()
		end
	end
	local function mark(p)
		p:SetAttribute("RackPart", true)
		return p
	end
	local barZ = L.barZ
	local rackZ = barZ + 0.75
	local postTop = shaftBottom + 0.05
	for sx = -1, 1, 2 do
		local tag = SIDE[sx]
		local x = sx * rackX
		mark(box(station, "Rack" .. tag, w, postTop - TOP, w, x, (postTop + TOP) * 0.5, rackZ, NAVY))
		mark(box(station, "Rack" .. tag .. "Hook", w, 0.18, 1.2, x, shaftBottom - 0.09, barZ + 0.2, NAVY))
		mark(box(station, "Rack" .. tag .. "Lip", w, 0.32, 0.16, x, shaftBottom + 0.07, barZ - 0.32, ORANGE))
		mark(box(station, "RkFoot" .. tag, w + 0.9, 0.16, 1.6, x, TOP + 0.08, rackZ + 0.2, NAVY_DARK))
		mark(box(station, "RkBand" .. tag, w + 0.08, 0.3, w + 0.08, x, TOP + 1.3, rackZ, ORANGE))
		mark(box(station, "RkCap" .. tag, w + 0.12, 0.1, w + 0.12, x, postTop + 0.05, rackZ, BRASS, MAT.Metal))
		mark(strut(station, "RkBrace" .. tag, V3(x, TOP + 0.1, rackZ + 0.9), V3(x, TOP + 1.7, rackZ + 0.2), 0.22, 0.22, NAVY_DARK))
		for bx = -1, 1, 2 do
			local ox = bx * (w * 0.5 + 0.25)
			mark(ball(station, "RkBolt" .. tag, 0.22, V3(x + ox, TOP + 0.17, rackZ + 0.75), BRASS, MAT.Metal))
			mark(ball(station, "RkBolt" .. tag, 0.22, V3(x + ox, TOP + 0.17, rackZ - 0.35), BRASS, MAT.Metal))
		end
	end
end

-- The barbell's look for a level. Station.Bar keeps its contract parts (Shaft = PrimaryPart,
-- PlateL/R, SleeveL/R with their Chain attachments): with the owner's model they turn
-- invisible, the plates take the radius of the model's heads (the client lands them on the
-- spring pads with it) and the bar rests high enough for the heads to clear the pads.
local function applySlamLevel(station, level)
	local bar = station:FindFirstChild("Bar")
	local shaft = bar and bar:FindFirstChild("Shaft")
	if not shaft then
		return false
	end
	level = clampLevel(level)
	for _, child in ipairs(bar:GetChildren()) do
		if child.Name == "Look" or child:GetAttribute("Decor") then
			child:Destroy()
		end
	end

	local barZ = L.barZ
	local restY = L.barRestY
	local shaftR = 0.15
	local headR = L.plateRadius
	local sleeveX, sleeveLen, sleeveD = 5.9, 0.7, 0.62
	local rackX, rackW = 3.3, 0.5
	local look = nil
	local source = equipAsset("Slam", level)
	if source then
		local ok, clone, lo = pcall(equipClone, source, level, SLAM_SCALE, CF(0, 0, 0))
		if ok and clone then
			look = clone
			headR = math.clamp(-lo.Y, 0.8, 2.5)
			restY = math.max(L.barRestY, L.padTopY + headR + REST_GAP)
			shaftR = SLAM_BAR_R * SLAM_SCALE
			sleeveX, sleeveLen, sleeveD = L.barHalfSleeve, 0.7, 0.6
			rackX, rackW = 2.06, 0.36
		else
			warn("[PierBuilder] slam bar model for level " .. level .. " could not be used: " .. tostring(clone))
		end
	end
	local real = look ~= nil
	local alpha = real and 1 or 0

	shaft.Size = V3(12.4, shaftR * 2, shaftR * 2)
	shaft.CFrame = CF(0, restY, barZ) + OFF
	shaft.Transparency = alpha
	shaft.CastShadow = not real
	for sx = -1, 1, 2 do
		local tag = SIDE[sx]
		local plate = bar:FindFirstChild("Plate" .. tag)
		if plate then
			plate.Size = V3(L.plateThickness, headR * 2, headR * 2)
			plate.CFrame = CF(sx * L.barHalfSleeve, restY, barZ) + OFF
			plate.Transparency = alpha
			plate.CastShadow = not real
		end
		local sleeve = bar:FindFirstChild("Sleeve" .. tag)
		if sleeve then
			sleeve.Size = V3(sleeveLen, sleeveD, sleeveD)
			sleeve.CFrame = CF(sx * sleeveX, restY, barZ) + OFF
			sleeve.Transparency = alpha
			sleeve.CastShadow = not real
		end
	end
	if look then
		look:PivotTo(CF(0, restY, barZ) * SLAM_TURN + OFF)
		look.Parent = bar
	else
		buildBarDecor(bar, restY, barZ)
	end
	buildRack(station, restY - shaftR, rackX, rackW)

	bar:SetAttribute("Level", level)
	bar:SetAttribute("Real", real)
	bar:SetAttribute("Scale", real and SLAM_SCALE or 1)
	bar:SetAttribute("HeadRadius", headR)
	bar:SetAttribute("RestY", restY)
	bar:SetAttribute("Rev", (tonumber(bar:GetAttribute("Rev")) or 0) + 1)
	return real
end

----------------------------------------------------------------------------------------
-- lift station: one heavy sea-forged gym machine (navy iron, hazard orange, brass, aqua glow).
-- Names, PrimaryParts, attachments and rest positions follow CONTRACT.md section 3 exactly:
-- the client caches the rest poses of these parts.
----------------------------------------------------------------------------------------
local function buildStation(pier)
	local station = folder(pier, "Station")
	local barZ = L.barZ
	local restY = L.barRestY
	local edgeZ = PAD.center.Z - PAD.size.Z * 0.5

	-- feet marker: navy plate, orange ring, cream footprints, brass rivets
	local fm = L.feetMarker
	local marker = mk(station, "FeetMarker", "Cylinder", V3(0.1, 3.5, 3.5), CF(fm) * AXIS_Y, NAVY_DARK)
	marker.CastShadow = false
	disc(station, "FeetRing", fm.X, fm.Y + 0.01, fm.Z, 3.1, 0.12, ORANGE).CastShadow = false
	disc(station, "FeetInner", fm.X, fm.Y + 0.02, fm.Z, 2.6, 0.14, NAVY).CastShadow = false
	for sx = -1, 1, 2 do
		box(station, "Footprint" .. SIDE[sx], 0.5, 0.16, 0.95, fm.X + sx * 0.55, fm.Y + 0.03, fm.Z + 0.05, CREAM).CastShadow = false
		disc(station, "FootToe" .. SIDE[sx], fm.X + sx * 0.55, fm.Y + 0.03, fm.Z - 0.52, 0.5, 0.16, CREAM).CastShadow = false
	end
	for i = 0, 7 do
		local a = i * PI / 4 + PI / 8
		ball(station, "FeetRivet", 0.2, V3(fm.X + math.cos(a) * 1.63, fm.Y + 0.05, fm.Z + math.sin(a) * 1.63), BRASS, MAT.Metal)
	end

	-- the barbell: only the contract parts here (Shaft = PrimaryPart, PlateL/R, SleeveL/R with
	-- their Chain attachments). The look (the owner's slam bar, or the primitive dressing) and
	-- the rack are made by applySlamLevel at the end of this function.
	local bar = newModel(station, "Bar")
	local shaft = mk(bar, "Shaft", "Cylinder", V3(12.4, 0.3, 0.3), CF(0, restY, barZ), STEEL_DARK, MAT.Metal)
	bar.PrimaryPart = shaft
	for sx = -1, 1, 2 do
		local tag = SIDE[sx]
		mk(bar, "Plate" .. tag, "Cylinder", V3(L.plateThickness, L.plateRadius * 2, L.plateRadius * 2), CF(sx * L.barHalfSleeve, restY, barZ), NAVY)
		local sleeve = mk(bar, "Sleeve" .. tag, "Cylinder", V3(0.7, 0.62, 0.62), CF(sx * 5.9, restY, barZ), STEEL_DARK, MAT.Metal)
		-- on the drum axis, so the chain start stays put while the drum spins
		local chainAtt = Instance.new("Attachment")
		chainAtt.Name = "Chain"
		chainAtt.Position = V3(0, 0, 0)
		chainAtt.Parent = sleeve
	end

	for sx = -1, 1, 2 do
		local tag = SIDE[sx]
		local x = sx * L.padX

		-- spring pad: an orange saddle on two fat coil springs between four guide pins ------
		local pad = newModel(station, "Pad" .. tag)
		local capH = 0.25
		local baseH = 0.12
		local baseTop = TOP + baseH
		local capY = L.padTopY - capH * 0.5
		local cap = box(pad, "Cap", 1.3, capH, 2.7, x, capY, barZ, ORANGE)
		pad.PrimaryPart = cap
		-- "Spring" is a Model: the client sinks every part in it in proportion to its height
		-- (the top row rides exactly with the Cap), so the coils squash like an accordion.
		local spring = newModel(pad, "Spring")
		for sz = -1, 1, 2 do
			local cz = barZ + sz * 0.8
			for k = 0, 2 do
				disc(spring, "Coil", x, baseTop + 0.07 + k * 0.11, cz, 1.0, 0.07, STEEL, MAT.Metal).CastShadow = false
			end
			disc(spring, "CoilCore", x, baseTop + 0.07, cz, 0.55, 0.14, NAVY_DARK)
			-- cap trim: same centre height as the Cap so it moves with it
			box(spring, "CapEnd", 1.34, capH + 0.02, 0.3, x, capY, barZ + sz * 1.22, NAVY).CastShadow = false
			box(spring, "CapGlow", 0.05, 0.1, 1.9, x + sz * 0.66, capY, barZ, AQUA, MAT.Neon).CastShadow = false
		end
		box(pad, "Base", 3.0, baseH, 4.0, x, TOP + baseH * 0.5, barZ, NAVY)
		for sz = -1, 1, 2 do
			box(pad, "BaseHazard", 3.06, baseH + 0.02, 0.34, x, TOP + baseH * 0.5 + 0.01, barZ + sz * 1.83, ORANGE).CastShadow = false
			for px = -1, 1, 2 do
				pole(pad, "Pin", x + px * 0.98, baseTop, 1.34, barZ + sz * 0.95, 0.34, NAVY_DARK)
				ball(pad, "PinCap", 0.4, V3(x + px * 0.98, 1.36, barZ + sz * 0.95), BRASS, MAT.Metal)
				ball(pad, "BaseBolt", 0.2, V3(x + px * 1.3, baseTop + 0.03, barZ + sz * 1.83), BRASS, MAT.Metal)
			end
		end

		-- piston rod along Z from the pad to the rail (the client stretches it and flashes it)
		local z1 = barZ - 1
		local z2 = L.railZ + 0.6
		mk(station, "Piston" .. tag, "Cylinder", V3(math.abs(z1 - z2), 0.3, 0.3), CF(x, 0.95, (z1 + z2) * 0.5) * AXIS_Z, ORANGE)
		mk(station, "PistonBarrel" .. tag, "Cylinder", V3(0.56, 0.58, 0.58), CF(x, 0.95, z1 - 0.68) * AXIS_Z, NAVY)
		mk(station, "PistonRing" .. tag, "Cylinder", V3(0.14, 0.68, 0.68), CF(x, 0.95, z1 - 1.0) * AXIS_Z, BRASS, MAT.Metal)
		box(station, "PistonMount" .. tag, 0.8, 0.36, 0.5, x, TOP + 0.3, z1 - 0.68, NAVY_DARK)

		-- launch rail: a little gantry overhanging the edge ------------------------------------
		local rail = newModel(station, "Rail" .. tag)
		local railZ = L.railZ
		local weightTop = L.weightRestY + L.weightSize.Y * 0.5
		local ax = 1.25 -- arm offset from the rail centre
		local postZ = railZ - 1.225
		local frame = box(rail, "Frame", 2.9, 0.34, 0.4, x, weightTop + 0.45, postZ, ORANGE)
		rail.PrimaryPart = frame
		for i = -1, 1 do
			box(rail, "FrameStripe", 0.36, 0.36, 0.42, x + i * 0.72, weightTop + 0.45, postZ, NAVY_DARK).CastShadow = false
		end
		local crownY = weightTop + 1.2
		box(rail, "Crown", 2.9, 0.3, 0.4, x, crownY, postZ, NAVY)
		pole(rail, "BeaconStem", x, crownY + 0.15, crownY + 0.4, postZ, 0.2, BRASS, MAT.Metal)
		ball(rail, "Beacon", 0.5, V3(x, crownY + 0.6, postZ), ORANGE, MAT.Neon)
		for s = -1, 1, 2 do
			local tagAB = (s == -1) and "A" or "B"
			local armX = x + s * ax
			box(rail, "Arm" .. tagAB, 0.4, 0.45, 4.3, armX, TOP + 0.225, railZ + 0.35, NAVY)
			box(rail, "ArmGlow" .. tagAB, 0.12, 0.05, 2.8, armX, TOP + 0.47, railZ - 0.1, AQUA, MAT.Neon).CastShadow = false
			box(rail, "Post" .. tagAB, 0.4, crownY + 0.15 - (TOP + 0.45), 0.4, armX, (crownY + 0.15 + TOP + 0.45) * 0.5, postZ, NAVY)
			strut(rail, "Brace" .. tagAB, V3(armX, crownY - 0.1, postZ + 0.1), V3(armX, TOP + 0.5, railZ + 1.25), 0.22, 0.22, NAVY_DARK)
			strut(rail, "Under" .. tagAB, V3(armX, TOP + 0.1, railZ - 1.6), V3(armX, TOP - 0.85, edgeZ + 0.02), 0.26, 0.26, NAVY_DARK)
			ball(rail, "ArmBolt" .. tagAB, 0.24, V3(armX, TOP + 0.47, railZ + 2.25), BRASS, MAT.Metal)
			ball(rail, "ArmBolt" .. tagAB, 0.24, V3(armX, TOP + 0.47, railZ + 1.75), BRASS, MAT.Metal)
			ball(rail, "PostCap" .. tagAB, 0.46, V3(armX, crownY + 0.2, postZ), BRASS, MAT.Metal)
		end
		-- latch: an orange clamp hanging from the frame onto the far top edge of the weight
		box(rail, "Latch", 0.9, 0.28, 0.75, x, weightTop + 0.16, railZ - 0.9, ORANGE_DARK)

		-- weight poised over the water: navy block, brass caps, down-chevrons, glow seam ----------
		local weight = newModel(station, "Weight" .. tag)
		local ws = L.weightSize
		local weightCF = CF(x, L.weightRestY, railZ)
		local core = mk(weight, "Core", "Block", ws, weightCF, NAVY)
		weight.PrimaryPart = core
		local chainTop = Instance.new("Attachment")
		chainTop.Name = "ChainTop"
		chainTop.Position = V3(0, ws.Y * 0.5, 0)
		chainTop.Parent = core
		local hy = ws.Y * 0.5
		mk(weight, "CapTop", "Block", V3(ws.X + 0.1, 0.2, ws.Z + 0.1), weightCF * CF(0, hy - 0.1, 0), BRASS, MAT.Metal)
		mk(weight, "CapBottom", "Block", V3(ws.X + 0.1, 0.26, ws.Z + 0.1), weightCF * CF(0, -hy + 0.13, 0), ORANGE)
		mk(weight, "Seam", "Block", V3(ws.X + 0.06, 0.08, ws.Z + 0.06), weightCF * CF(0, hy - 0.27, 0), AQUA, MAT.Neon).CastShadow = false
		mk(weight, "Lug", "Block", V3(0.56, 0.14, 0.56), weightCF * CF(0, hy + 0.07, 0), STEEL_DARK, MAT.Metal)
		for f = -1, 1, 2 do
			for row = 0, 1 do
				for arm = -1, 1, 2 do
					local chev = mk(weight, "Chevron", "Block", V3(0.66, 0.17, 0.05), weightCF * CF(arm * 0.24, 0.3 - row * 0.52, f * (ws.Z * 0.5 + 0.01)) * ANG(0, 0, arm * 0.62), ORANGE)
					chev.CastShadow = false
				end
			end
		end

		-- deck guide: a pulley block; the chain passes between its two rollers ------------------
		local guide = newModel(station, "Guide" .. tag)
		local gy, gz = L.guideY, L.guideZ
		mk(guide, "RollerA", "Cylinder", V3(0.72, 0.3, 0.3), CF(x, gy, gz + 0.3), BRASS, MAT.Metal)
		mk(guide, "RollerB", "Cylinder", V3(0.72, 0.3, 0.3), CF(x, gy, gz - 0.3), BRASS, MAT.Metal)
		local bracket = box(guide, "Bracket", 1.4, 0.16, 1.2, x, TOP + 0.08, gz + 0.2, NAVY_DARK)
		guide.PrimaryPart = bracket
		for s = -1, 1, 2 do
			local tagAB = (s == -1) and "A" or "B"
			local cx = x + s * 0.46
			box(guide, "Cheek" .. tagAB, 0.16, gy - TOP - 0.1, 1.05, cx, (gy + TOP + 0.1) * 0.5, gz, NAVY)
			mk(guide, "CheekTop" .. tagAB, "Cylinder", V3(0.16, 1.05, 1.05), CF(cx, gy, gz), NAVY)
			mk(guide, "CheekHub" .. tagAB, "Cylinder", V3(0.1, 0.5, 0.5), CF(cx + s * 0.1, gy, gz), ORANGE).CastShadow = false
			for bz = -1, 1, 2 do
				ball(guide, "Axle" .. tagAB, 0.18, V3(cx + s * 0.1, gy, gz + bz * 0.3), BRASS, MAT.Metal)
			end
		end
	end

	-- strength dial: a big brass pressure gauge on a riveted post, facing the player (+Z) -------
	local dial = newModel(station, "Dial")
	local dc = V3(11.4, 3.2, -13.5) -- clear of the widest slam bar heads
	local face = mk(dial, "Face", "Cylinder", V3(0.3, 3.2, 3.2), CF(dc) * FACE_BACK, CREAM)
	dial.PrimaryPart = face
	mk(dial, "Rim", "Cylinder", V3(0.3, 3.6, 3.6), CF(dc + V3(0, 0, -0.06)) * FACE_BACK, BRASS, MAT.Metal)
	mk(dial, "Back", "Cylinder", V3(0.34, 4.0, 4.0), CF(dc + V3(0, 0, -0.14)) * FACE_BACK, NAVY)
	mk(dial, "BackRing", "Cylinder", V3(0.1, 3.4, 3.4), CF(dc + V3(0, 0, -0.33)) * FACE_BACK, BRASS, MAT.Metal)
	mk(dial, "BackPlate", "Cylinder", V3(0.12, 3.0, 3.0), CF(dc + V3(0, 0, -0.36)) * FACE_BACK, NAVY_DARK)
	for i = 0, 7 do
		local a = i * PI / 4 + PI / 8
		ball(dial, "Rivet", 0.2, dc + V3(math.cos(a) * 1.25, math.sin(a) * 1.25, -0.42), BRASS, MAT.Metal)
	end
	for i = 0, 7 do
		local a = i * PI / 4 + PI / 8
		ball(dial, "Rivet", 0.2, dc + V3(math.cos(a) * 1.9, math.sin(a) * 1.9, 0.03), BRASS, MAT.Metal)
	end
	local postZ = dc.Z - 0.55
	box(dial, "Post", 0.6, dc.Y - TOP, 0.6, dc.X, (dc.Y + TOP) * 0.5, postZ, NAVY)
	box(dial, "PostFoot", 1.7, 0.24, 1.5, dc.X, TOP + 0.12, postZ, NAVY_DARK)
	box(dial, "PostBand", 0.68, 0.34, 0.68, dc.X, TOP + 0.75, postZ, ORANGE)
	for sx = -1, 1, 2 do
		strut(dial, "Gusset", V3(dc.X + sx * 0.75, TOP + 0.15, postZ), V3(dc.X + sx * 0.2, TOP + 1.4, postZ), 0.2, 0.2, NAVY_DARK)
		ball(dial, "FootBolt", 0.22, V3(dc.X + sx * 0.65, TOP + 0.26, postZ + 0.55), BRASS, MAT.Metal)
	end
	pole(dial, "LampStem", dc.X, dc.Y + 1.95, dc.Y + 2.2, dc.Z - 0.14, 0.2, BRASS, MAT.Metal)
	ball(dial, "Lamp", 0.5, V3(dc.X, dc.Y + 2.4, dc.Z - 0.14), ORANGE, MAT.Neon)
	for i = 0, 10 do
		local phi = math.rad(225 - 27 * i)
		local dir = V3(math.cos(phi), math.sin(phi), 0)
		local tick = mk(dial, "Tick", "Block", V3(0.1, 0.3, 0.04), CF(dc + dir * 1.32 + V3(0, 0, 0.16)) * ANG(0, 0, phi - PI / 2), (i >= 8) and ORANGE or NAVY)
		tick.CastShadow = false
	end
	local needle = mk(dial, "Needle", "Block", V3(0.14, 1.2, 0.06), needleCFrame(dc, Config.tuning.startStrength), ORANGE)
	needle.PivotOffset = CF(0, -0.45, 0) -- the part's pivot sits on the hub
	needle.CastShadow = false
	local hub = mk(dial, "Hub", "Cylinder", V3(0.12, 0.42, 0.42), CF(dc + V3(0, 0, 0.23)) * FACE_BACK, NAVY)
	hub.CastShadow = false

	local gui = surfaceGui(face, Enum.NormalId.Right, 320, 320)
	label(gui, "Caption", "STRENGTH", UDim2.new(0.24, 0, 0.27, 0), UDim2.new(0.52, 0, 0.11, 0), NAVY, FONT_SMALL)
	label(gui, "Value", tostring(Config.tuning.startStrength), UDim2.new(0.28, 0, 0.6, 0), UDim2.new(0.44, 0, 0.3, 0), NAVY, FONT_BIG)
	-- the owner does not want the strength gauge by the bar (the HUD already shows Strength):
	-- it is not kept. PierBuilder.setDial finds no Dial and does nothing.
	dial:Destroy()

	-- spare plates stacked on a peg (left of the station, mirrors the dial)
	local sx, sz = -11.4, -13.2
	disc(station, "SpareBase", sx, TOP + 0.1, sz, 2.9, 0.2, NAVY_DARK)
	disc(station, "SpareA", sx, TOP + 0.42, sz, 2.5, 0.44, NAVY)
	disc(station, "SpareARim", sx, TOP + 0.42, sz, 2.57, 0.18, ORANGE)
	disc(station, "SpareB", sx, TOP + 0.84, sz, 2.1, 0.4, ORANGE)
	disc(station, "SpareC", sx, TOP + 1.22, sz, 1.6, 0.36, NAVY)
	disc(station, "SpareCRim", sx, TOP + 1.22, sz, 1.66, 0.14, AQUA, MAT.Neon).CastShadow = false
	pole(station, "SparePeg", sx, TOP + 0.2, TOP + 2.0, sz, 0.34, STEEL_DARK, MAT.Metal)
	ball(station, "SparePegCap", 0.46, V3(sx, TOP + 2.05, sz), BRASS, MAT.Metal)

	applySlamLevel(station, 1)
end

----------------------------------------------------------------------------------------
-- pull-up rig: ONE parameterised frame builder + 15 theme tables + a small ornament library.
-- The Bar never moves. Nothing is built inside the hanging avatar's clearance box
-- (X barCenter +-1.6, Y up to 7.3, Z barCenter +-1.5) and the front (-Z) stays open.
----------------------------------------------------------------------------------------
local RIG_THEMES = {
	{ name = "Driftwood", frame = rgb(188, 158, 122), frameMat = MAT.Wood, accent = ROPE, accentMat = MAT.SmoothPlastic, trim = rgb(150, 120, 90), trimMat = MAT.Wood,
		shape = "round", t = 0.6, top = 8.3, feet = "plank", orn = { "lash", "knots", "starfish" } },
	{ name = "Bamboo", frame = rgb(176, 200, 88), accent = rgb(110, 150, 58), trim = ROPE, trimMat = MAT.SmoothPlastic,
		shape = "round", t = 0.52, top = 8.9, feet = "plank", header = "beam", headerRound = true, orn = { "twin", "nodes", "lash", "leaves" } },
	{ name = "Painted Steel", frame = NAVY, accent = ORANGE, trim = STEEL, trimMat = MAT.Metal,
		shape = "square", t = 0.7, top = 9.0, feet = "skid", header = "beam", brace = true, orn = { "boltplates", "gussets", "hazard", "plates" } },
	{ name = "Chrome", frame = rgb(214, 222, 234), frameMat = MAT.Metal, reflect = 0.35, accent = AQUA, accentMat = MAT.Neon, trim = rgb(58, 66, 88),
		shape = "round", t = 0.78, top = 9.0, feet = "disc", header = "arch", rise = 1.1, collars = 2, finial = "ball", brace = true, orn = { "plates", "gussets" } },
	{ name = "Brass", frame = rgb(222, 158, 58), reflect = 0.06, accent = rgb(196, 108, 66), accentMat = MAT.Metal, trim = NAVY,
		shape = "round", t = 0.86, top = 9.3, feet = "disc", header = "beam", collars = 3, finial = "ball", brace = true, orn = { "portholes", "gauge", "pipes" } },
	{ name = "Anchor & Rope", frame = rgb(40, 50, 78), frameMat = MAT.Metal, accent = ROPE, accentMat = MAT.SmoothPlastic, trim = BRASS, trimMat = MAT.Metal,
		shape = "round", t = 0.92, top = 9.5, feet = "block", header = "beam", finial = "ball", brace = true, orn = { "ropewrap", "lash", "anchors", "wheel", "swag" } },
	{ name = "Coral", frame = rgb(255, 132, 170), accent = rgb(255, 178, 104), trim = rgb(186, 124, 238),
		shape = "round", t = 1.0, top = 9.5, feet = "rock", header = "arch", rise = 1.2, cage = true, fx = "bubbles", orn = { "lumps", "branches", "shells" } },
	{ name = "Shipwreck", frame = rgb(112, 78, 54), frameMat = MAT.Wood, accent = rgb(228, 216, 190), accentMat = MAT.SmoothPlastic, trim = rgb(70, 76, 90), trimMat = MAT.Metal, glow = rgb(255, 190, 96),
		shape = "round", t = 1.0, top = 11.4, feet = "block", header = "beam", hy = 9.2, headerRound = true, cage = true, rearTop = 8.4, light = { 0.8, 14 },
		orn = { "lash", "sails", "crowsnest", "wreckplanks", "hanglanterns" } },
	{ name = "Pearl", frame = rgb(248, 242, 252), reflect = 0.22, accent = rgb(255, 186, 214), trim = rgb(156, 222, 238), glow = rgb(255, 236, 250),
		shape = "round", t = 1.0, top = 9.7, feet = "disc", header = "arch", rise = 1.4, collars = 2, finial = "ball", cage = true, light = { 0.9, 16 }, fx = "sparkle",
		orn = { "clam", "pearlstring", "shells" } },
	{ name = "Gold", frame = rgb(246, 178, 30), reflect = 0.06, accent = rgb(226, 44, 72), accentMat = MAT.Neon, trim = rgb(255, 244, 204), glow = rgb(255, 226, 130),
		shape = "square", t = 1.1, top = 10.0, feet = "block", header = "gable", rise = 1.5, collars = 2, finial = "gem", cage = true, light = { 1.1, 18 }, fx = "sparkle",
		orn = { "crown", "gems", "plates", "trophies" } },
	{ name = "Crystal", frame = rgb(150, 230, 255), frameMat = MAT.Glass, reflect = 0.15, accent = rgb(196, 150, 255), accentMat = MAT.Neon, trim = WHITE, glow = rgb(140, 232, 255),
		shape = "square", t = 1.1, top = 10.2, feet = "block", header = "arch", rise = 1.4, strip = true, cage = true, light = { 1.4, 20 }, fx = "sparkle",
		orn = { "crystals" } },
	{ name = "Lava", frame = rgb(40, 34, 40), frameMat = MAT.Slate, accent = rgb(255, 112, 20), accentMat = MAT.Neon, trim = rgb(96, 44, 30), trimMat = MAT.Slate, glow = rgb(255, 150, 40),
		shape = "square", t = 1.2, top = 10.4, feet = "block", header = "truss", strip = true, finial = "flame", cage = true, light = { 1.6, 20 }, fx = "embers",
		orn = { "cracks", "magma", "horns" } },
	{ name = "Storm", frame = rgb(70, 84, 112), frameMat = MAT.Metal, accent = rgb(255, 238, 96), accentMat = MAT.Neon, trim = rgb(196, 208, 226), glow = rgb(130, 196, 255),
		shape = "round", t = 1.2, top = 10.6, feet = "disc", header = "truss", strip = true, collars = 2, finial = "rod", cage = true, light = { 1.8, 22 }, fx = "sparks",
		orn = { "clouds", "bolts" } },
	{ name = "Abyss", frame = rgb(24, 20, 56), accent = rgb(60, 255, 220), accentMat = MAT.Neon, trim = rgb(150, 70, 230), trimMat = MAT.Neon, glow = rgb(60, 255, 220),
		shape = "round", t = 1.25, top = 10.8, feet = "rock", header = "arch", rise = 1.5, cage = true, light = { 1.6, 22 }, fx = "motes",
		orn = { "tentacles", "lure", "eye", "dots" } },
	{ name = "Cosmic", frame = rgb(30, 18, 64), accent = rgb(255, 120, 240), accentMat = MAT.Neon, trim = rgb(255, 236, 150), trimMat = MAT.Neon, glow = rgb(160, 126, 255),
		shape = "square", t = 1.3, top = 11.0, feet = "block", header = "arch", rise = 1.6, strip = true, finial = "gem", cage = true, light = { 2, 24 }, fx = "stars",
		orn = { "planet", "orbits", "stars", "comet", "dots" } },
}

local RIG_FX = {
	bubbles = { Rate = 5, Lifetime = NumberRange.new(1.6, 2.4), Speed = NumberRange.new(1.5, 2.5), Size = NumberSequence.new(0.18, 0.34),
		Transparency = NumberSequence.new(0.15, 1), SpreadAngle = Vector2.new(25, 25), LightEmission = 0.5, EmissionDirection = Enum.NormalId.Top },
	sparkle = { Rate = 7, Lifetime = NumberRange.new(0.8, 1.4), Speed = NumberRange.new(0.3, 1), Transparency = NumberSequence.new(0, 1),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.36), NumberSequenceKeypoint.new(1, 0) }),
		SpreadAngle = Vector2.new(180, 180), LightEmission = 1, RotSpeed = NumberRange.new(-120, 120) },
	embers = { Rate = 12, Lifetime = NumberRange.new(1.2, 2), Speed = NumberRange.new(1.5, 3), Size = NumberSequence.new(0.24, 0),
		Transparency = NumberSequence.new(0, 0.6), SpreadAngle = Vector2.new(40, 40), LightEmission = 1, Acceleration = V3(0, 2, 0), EmissionDirection = Enum.NormalId.Top },
	sparks = { Rate = 9, Lifetime = NumberRange.new(0.25, 0.5), Speed = NumberRange.new(6, 10), Size = NumberSequence.new(0.2, 0),
		Transparency = NumberSequence.new(0, 0.4), SpreadAngle = Vector2.new(180, 180), LightEmission = 1, Drag = 3 },
	motes = { Rate = 7, Lifetime = NumberRange.new(3, 4), Speed = NumberRange.new(0.3, 0.8), Transparency = NumberSequence.new(0.1, 1),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.2, 0.2), NumberSequenceKeypoint.new(1, 0) }),
		SpreadAngle = Vector2.new(180, 180), LightEmission = 1 },
	stars = { Rate = 12, Lifetime = NumberRange.new(2, 3), Speed = NumberRange.new(0.5, 1.2), Transparency = NumberSequence.new(0, 1),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.25, 0.34), NumberSequenceKeypoint.new(1, 0) }),
		SpreadAngle = Vector2.new(180, 180), LightEmission = 1, RotSpeed = NumberRange.new(-180, 180) },
}

-- ring of n straight segments in the XY plane of `cf`
local function ring(parent, name, cf, radius, n, thick, color, material)
	local prev = cf * V3(radius, 0, 0)
	for i = 1, n do
		local a = i / n * PI * 2
		local nxt = cf * V3(math.cos(a) * radius, math.sin(a) * radius, 0)
		strut(parent, name, prev, nxt, thick, thick, color, material).CastShadow = false
		prev = nxt
	end
end

-- scallop fan: n ribs spread about cf's Z axis, standing along cf's +Y
local function fan(parent, name, cf, n, spread, len, w, color, material)
	for i = 1, n do
		local a = ((i - 1) / (n - 1) - 0.5) * spread
		mk(parent, name, "Block", V3(w, len, 0.14), cf * ANG(0, 0, a) * CF(0, len * 0.5, 0), color, material).CastShadow = false
	end
end

-- five-armed starfish lying in the XY plane of cf
local function starfish(parent, cf, size, color)
	for i = 0, 4 do
		mk(parent, "Starfish", "Block", V3(size * 0.32, size, 0.14), cf * ANG(0, 0, i * PI * 2 / 5) * CF(0, size * 0.4, 0), color).CastShadow = false
	end
	ball(parent, "Starfish", size * 0.5, cf.Position, color)
end

-- ornament library: name -> function(c). c = { rig, th, bx, by, bz, px, t, top, y0, rearZ, crestY, rnd }
local RIG_ORN = {}

-- rope lashing where the bar meets each post
function RIG_ORN.lash(c)
	for sx = -1, 1, 2 do
		local x = c.bx + sx * c.px
		disc(c.rig, "Lash", x, c.by, c.bz, c.t + 0.24, 0.6, ROPE, MAT.SmoothPlastic)
		mk(c.rig, "Lash", "Cylinder", V3(0.5, 0.52, 0.52), CF(x - sx * (c.t * 0.5 + 0.2), c.by, c.bz), ROPE, MAT.SmoothPlastic)
	end
end

function RIG_ORN.knots(c)
	local th = c.th
	local stubs = { { -1, 3.1, 0.5 }, { -1, 6.0, -0.4 }, { 1, 2.2, -0.5 }, { 1, 5.2, 0.5 } }
	for _, s in ipairs(stubs) do
		local a = V3(c.bx + s[1] * c.px, TOP + s[2], c.bz)
		tube(c.rig, "Stub", a, a + V3(s[1] * 0.85, 0.55, s[3]), c.t * 0.5, th.trim, th.trimMat)
	end
	for sx = -1, 1, 2 do
		-- crooked top: a short leaning cap log
		local a = V3(c.bx + sx * c.px, c.top - 0.15, c.bz)
		tube(c.rig, "TopLog", a, a + V3(sx * 0.3, 0.6, 0.12), c.t * 0.92, th.frame, th.frameMat)
	end
end

function RIG_ORN.starfish(c)
	starfish(c.rig, CF(c.bx + c.px, TOP + 3.3, c.bz - c.t * 0.5 - 0.06) * ANG(0, 0, 0.3), 0.6, rgb(255, 150, 96))
end

function RIG_ORN.twin(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + c.t * 0.98)
		pole(c.rig, "Twin", x, c.y0, c.top - 0.9, c.bz, c.t * 0.9, th.frame, th.frameMat)
		for y = c.y0 + 1.1, c.top - 1.2, 1.5 do
			disc(c.rig, "Node", x, y, c.bz, c.t * 0.9 + 0.1, 0.1, th.accent)
		end
		disc(c.rig, "Lash", c.bx + sx * (c.px + c.t * 0.5), TOP + 2, c.bz, c.t * 2.1, 0.34, ROPE, MAT.SmoothPlastic)
		disc(c.rig, "Lash", c.bx + sx * (c.px + c.t * 0.5), TOP + 5.6, c.bz, c.t * 2.1, 0.34, ROPE, MAT.SmoothPlastic)
	end
end

function RIG_ORN.nodes(c)
	for sx = -1, 1, 2 do
		for y = c.y0 + 1.4, c.top - 0.3, 1.5 do
			disc(c.rig, "Node", c.bx + sx * c.px, y, c.bz, c.t + 0.1, 0.1, c.th.accent)
		end
	end
end

function RIG_ORN.leaves(c)
	local green = rgb(98, 186, 92)
	for sx = -1, 1, 2 do
		local base = CF(c.bx + sx * c.px, c.top, c.bz)
		for i = 0, 4 do
			local cf = base * ANG(0, i * PI * 2 / 5 + 0.3, 0) * ANG(0, 0, -0.75) * CF(0.75, 0, 0)
			mk(c.rig, "Leaf", "Block", V3(1.5, 0.08, 0.46), cf, (i % 2 == 0) and green or rgb(70, 160, 84)).CastShadow = false
		end
	end
end

function RIG_ORN.boltplates(c)
	for sx = -1, 1, 2 do
		local x = c.bx + sx * c.px
		box(c.rig, "BoltPlate", c.t + 0.9, 0.12, c.t + 0.9, x, c.y0 + 0.4, c.bz, c.th.trim, c.th.trimMat)
		for i = 0, 3 do
			local a = i * PI / 2 + PI / 4
			ball(c.rig, "Bolt", 0.24, V3(x + math.cos(a) * (c.t * 0.5 + 0.28), c.y0 + 0.48, c.bz + math.sin(a) * (c.t * 0.5 + 0.28)), BRASS, MAT.Metal)
		end
	end
end

-- corner braces between the posts and the header (kept behind the bar, outside the clear box)
function RIG_ORN.gussets(c)
	local z = c.bz + c.t * 0.5 - 0.12
	local hy = c.headY or (c.top - 0.3)
	for sx = -1, 1, 2 do
		strut(c.rig, "Gusset", V3(c.bx + sx * c.px, math.max(hy - 1.4, 7.45), z), V3(c.bx + sx * (c.px - 1.1), hy, z), 0.2, 0.26, c.th.accent, c.th.accentMat)
	end
end

function RIG_ORN.hazard(c)
	local hy = c.headY or (c.top - 0.3)
	for i = -3, 3 do
		if i % 2 == 0 then
			box(c.rig, "Hazard", 0.7, c.t * 0.78, c.t * 0.9, c.bx + i * 0.8, hy, c.bz, c.th.accent, c.th.accentMat).CastShadow = false
		end
	end
end

-- plate pegs on the outside of each post
function RIG_ORN.plates(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + c.t * 0.5)
		for k, y in ipairs({ TOP + 2.1, TOP + 3.7 }) do
			mk(c.rig, "Peg", "Cylinder", V3(1.3, 0.24, 0.24), CF(x + sx * 0.6, y, c.bz), th.trim, th.trimMat)
			mk(c.rig, "PegPlate", "Cylinder", V3(0.3, 1.7 - k * 0.3, 1.7 - k * 0.3), CF(x + sx * 0.35, y, c.bz), th.accent, th.accentMat)
			mk(c.rig, "PegPlate", "Cylinder", V3(0.26, 1.3 - k * 0.2, 1.3 - k * 0.2), CF(x + sx * 0.68, y, c.bz), th.frame, th.frameMat)
			ball(c.rig, "PegCap", 0.34, V3(x + sx * 1.25, y, c.bz), BRASS, MAT.Metal)
		end
	end
end

function RIG_ORN.portholes(c)
	local z = c.bz - c.t * 0.5
	for sx = -1, 1, 2 do
		local x = c.bx + sx * c.px
		for _, y in ipairs({ TOP + 2.4, TOP + 5.3 }) do
			mk(c.rig, "Porthole", "Cylinder", V3(0.24, c.t + 0.6, c.t + 0.6), CF(x, y, z) * AXIS_Z, c.th.trim)
			mk(c.rig, "PortholeGlass", "Cylinder", V3(0.3, c.t + 0.1, c.t + 0.1), CF(x, y, z) * AXIS_Z, AQUA, MAT.Neon).CastShadow = false
			for i = 0, 5 do
				local a = i * PI / 3
				ball(c.rig, "Bolt", 0.16, V3(x + math.cos(a) * (c.t * 0.5 + 0.2), y + math.sin(a) * (c.t * 0.5 + 0.2), z - 0.12), BRASS, MAT.Metal)
			end
		end
	end
end

function RIG_ORN.gauge(c)
	local p = V3(c.bx, c.crestY + 0.95, c.bz)
	mk(c.rig, "GaugeRim", "Cylinder", V3(0.4, 2.1, 2.1), CF(p) * AXIS_Z, c.th.frame, c.th.frameMat)
	mk(c.rig, "GaugeFace", "Cylinder", V3(0.46, 1.7, 1.7), CF(p) * AXIS_Z, CREAM).CastShadow = false
	mk(c.rig, "GaugeNeedle", "Block", V3(0.12, 0.8, 0.5), CF(p) * ANG(0, 0, -0.7) * CF(0, 0.3, 0), ORANGE).CastShadow = false
	mk(c.rig, "GaugeHub", "Cylinder", V3(0.54, 0.3, 0.3), CF(p) * AXIS_Z, c.th.trim)
	for i = 0, 6 do
		local a = math.rad(210 - 40 * i)
		mk(c.rig, "GaugeTick", "Block", V3(0.08, 0.2, 0.48), CF(p + V3(math.cos(a) * 0.68, math.sin(a) * 0.68, 0)) * ANG(0, 0, a - PI / 2), c.th.trim).CastShadow = false
	end
	box(c.rig, "GaugeNeck", 0.5, 0.3, 0.4, c.bx, c.crestY + 0.1, c.bz, c.th.accent, c.th.accentMat)
end

function RIG_ORN.pipes(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + c.t * 0.5 + 0.2)
		pole(c.rig, "Pipe", x, c.y0, c.top - 1.2, c.bz + 0.3, 0.22, th.accent, th.accentMat)
		tube(c.rig, "Pipe", V3(x, c.top - 1.2, c.bz + 0.3), V3(x - sx * 0.5, c.top - 0.7, c.bz + 0.3), 0.22, th.accent, th.accentMat)
		ball(c.rig, "PipeElbow", 0.3, V3(x, c.top - 1.2, c.bz + 0.3), th.accent, th.accentMat)
		mk(c.rig, "Valve", "Cylinder", V3(0.14, 0.8, 0.8), CF(x + sx * 0.2, TOP + 3.4, c.bz + 0.3), ORANGE)
		mk(c.rig, "ValveHub", "Cylinder", V3(0.24, 0.26, 0.26), CF(x + sx * 0.2, TOP + 3.4, c.bz + 0.3), th.trim)
	end
end

function RIG_ORN.ropewrap(c)
	for sx = -1, 1, 2 do
		for _, y in ipairs({ TOP + 1.6, TOP + 3.9, TOP + 6.1 }) do
			for k = -1, 1 do
				disc(c.rig, "RopeWrap", c.bx + sx * c.px, y + k * 0.2, c.bz, c.t + 0.2, 0.17, ROPE, MAT.SmoothPlastic).CastShadow = false
			end
		end
	end
end

function RIG_ORN.anchors(c)
	local iron = rgb(64, 74, 100)
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + c.t * 0.5 + 1.25)
		local yb, yt = TOP + 1.0, TOP + 4.9
		box(c.rig, "AnchorShank", 0.34, yt - yb, 0.34, x, (yb + yt) * 0.5, c.bz, iron, MAT.Metal)
		box(c.rig, "AnchorStock", 1.7, 0.28, 0.28, x, yt - 0.55, c.bz, iron, MAT.Metal)
		ring(c.rig, "AnchorRing", CF(x, yt + 0.3, c.bz), 0.34, 8, 0.14, BRASS, MAT.Metal)
		for s = -1, 1, 2 do
			local tip = V3(x + s * 1.05, yb + 0.95, c.bz)
			strut(c.rig, "AnchorArm", V3(x, yb + 0.1, c.bz), V3(x + s * 0.62, yb + 0.28, c.bz), 0.34, 0.34, iron, MAT.Metal)
			strut(c.rig, "AnchorArm", V3(x + s * 0.58, yb + 0.24, c.bz), tip, 0.34, 0.34, iron, MAT.Metal)
			mk(c.rig, "AnchorFluke", "Block", V3(0.56, 0.56, 0.3), CF(tip) * ANG(0, 0, PI / 4), iron, MAT.Metal)
		end
		ball(c.rig, "AnchorCrown", 0.5, V3(x, yb + 0.1, c.bz), iron, MAT.Metal)
		rope(c.rig, V3(x, yt + 0.6, c.bz), V3(c.bx + sx * c.px, c.top - 0.6, c.bz), 0.35, 0.16)
	end
end

function RIG_ORN.wheel(c)
	local p = V3(c.bx, c.crestY + 1.45, c.bz)
	ring(c.rig, "WheelRim", CF(p), 1.05, 12, 0.26, WOOD_DARK, MAT.Wood)
	for i = 0, 3 do
		local a = i * PI / 4
		local d = V3(math.cos(a), math.sin(a), 0)
		tube(c.rig, "WheelSpoke", p - d * 1.45, p + d * 1.45, 0.16, WOOD, MAT.Wood)
	end
	mk(c.rig, "WheelHub", "Cylinder", V3(0.4, 0.6, 0.6), CF(p) * AXIS_Z, BRASS, MAT.Metal)
end

function RIG_ORN.swag(c)
	local hy = (c.headY or c.top) - c.t * 0.45
	local z = c.bz - c.t * 0.45
	rope(c.rig, V3(c.bx - c.px, hy, z), V3(c.bx, hy, z), 0.45, 0.16)
	rope(c.rig, V3(c.bx, hy, z), V3(c.bx + c.px, hy, z), 0.45, 0.16)
end

function RIG_ORN.lumps(c)
	local th = c.th
	local light = th.frame:Lerp(WHITE, 0.25)
	for sx = -1, 1, 2 do
		local i = 0
		for y = c.y0 + 0.9, c.top - 0.2, 1.05 do
			i += 1
			local off = (i % 2 == 0) and 0.2 or -0.2
			ball(c.rig, "Lump", c.t + 0.38 - (i % 3) * 0.1, V3(c.bx + sx * c.px + off * 0.6, y, c.bz + off), (i % 2 == 0) and light or th.frame)
		end
	end
end

function RIG_ORN.branches(c)
	local th = c.th
	local colors = { th.accent, th.trim, th.frame }
	local list = { { 0.9, 0.4, 1.7 }, { 1.5, 1.5, 1.4 }, { 0.5, 2.0, 1.3 }, { 1.9, -1.6, 1.2 }, { 1.7, -4.0, 1.5 } }
	for sx = -1, 1, 2 do
		for i, b in ipairs(list) do
			local a = V3(c.bx + sx * (c.px + 0.2), c.top + math.min(b[2], 0), c.bz + (i % 2) * 0.3 - 0.15)
			local tip = a + V3(sx * b[1], math.abs(b[2]) > 1.9 and 1.1 or b[2] * 0.6 + 0.7, 0) * (b[3] / 1.4)
			local col = colors[(i + (sx + 1) / 2) % 3 + 1]
			tube(c.rig, "Branch", a, tip, 0.44, col)
			ball(c.rig, "BranchTip", 0.62, tip, col)
			local twig = tip + V3(sx * 0.35, 0.75, 0.2)
			tube(c.rig, "Twig", a:Lerp(tip, 0.6), twig, 0.3, col)
			ball(c.rig, "TwigTip", 0.44, twig, col)
		end
	end
	-- a few fingers on the arch crown
	for i = -1, 1 do
		local a = V3(c.bx + i * 1.3, c.crestY - 0.2 - math.abs(i) * 0.25, c.bz)
		local tip = a + V3(i * 0.45, 1.25 - math.abs(i) * 0.3, 0)
		tube(c.rig, "Finger", a, tip, 0.4, colors[i + 2])
		ball(c.rig, "FingerTip", 0.58, tip, colors[i + 2])
	end
end

function RIG_ORN.shells(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + 1.5)
		fan(c.rig, "Shell", CF(x, TOP + 0.05, c.bz - 1.1) * ANG(-0.5, 0, 0), 5, 2.0, 0.95, 0.34, th.trim, th.trimMat)
		ball(c.rig, "ShellPearl", 0.4, V3(x, TOP + 0.28, c.bz - 1.25), WHITE)
		starfish(c.rig, CF(x - sx * 0.3, TOP + 0.08, c.bz + 1.0) * ANG(PI / 2, 0, 0.4), 0.6, th.accent)
	end
end

function RIG_ORN.sails(c)
	local th = c.th
	local yardY = c.top - 0.55
	tube(c.rig, "Yard", V3(c.bx - c.px - 1.1, yardY, c.bz), V3(c.bx + c.px + 1.1, yardY, c.bz), 0.4, th.frame, th.frameMat)
	local strips = { { -2.25, 1.7, 1.35 }, { -0.75, 1.3, 1.25 }, { 0.7, 1.75, 1.3 }, { 2.2, 1.1, 1.3 } }
	for i, s in ipairs(strips) do
		local sail = box(c.rig, "Sail", s[3], s[2], 0.1, c.bx + s[1], yardY - 0.2 - s[2] * 0.5, c.bz + 0.12, (i % 2 == 0) and th.accent or rgb(206, 192, 164), MAT.SmoothPlastic)
		sail.CastShadow = false
	end
end

function RIG_ORN.crowsnest(c)
	local th = c.th
	local x = c.bx - c.px
	disc(c.rig, "NestFloor", x, c.top + 0.1, c.bz, 2.1, 0.22, th.frame, th.frameMat)
	ring(c.rig, "NestRail", CF(x, c.top + 0.95, c.bz) * ANG(PI / 2, 0, 0), 1.0, 10, 0.2, th.frame, th.frameMat)
	for i = 0, 4 do
		local a = i * PI * 2 / 5
		pole(c.rig, "NestPost", x + math.cos(a) * 1.0, c.top + 0.2, c.top + 0.95, c.bz + math.sin(a) * 1.0, 0.16, th.frame, th.frameMat)
	end
	pole(c.rig, "FlagPole", x, c.top + 0.2, c.top + 3.0, c.bz, 0.16, th.trim, th.trimMat)
	box(c.rig, "Flag", 1.3, 0.8, 0.08, x + 0.72, c.top + 2.55, c.bz, rgb(26, 26, 34), MAT.SmoothPlastic).CastShadow = false
	ball(c.rig, "FlagSkull", 0.36, V3(x + 0.72, c.top + 2.6, c.bz), CREAM)
	-- the other mast is snapped off with a jagged cap
	local rx = c.bx + c.px
	tube(c.rig, "Splinter", V3(rx, c.top - 0.2, c.bz), V3(rx + 0.25, c.top + 0.7, c.bz + 0.1), 0.4, th.frame, th.frameMat)
	tube(c.rig, "Splinter", V3(rx - 0.2, c.top - 0.2, c.bz), V3(rx - 0.4, c.top + 0.45, c.bz - 0.1), 0.3, th.frame, th.frameMat)
end

function RIG_ORN.wreckplanks(c)
	local tones = { rgb(136, 98, 66), rgb(96, 68, 48), rgb(150, 112, 78) }
	local rows = { { TOP + 1.5, 0.06 }, { TOP + 3.2, -0.09 }, { TOP + 4.9, 0.05 }, { TOP + 6.5, -0.04 } }
	for i, r in ipairs(rows) do
		mk(c.rig, "WreckPlank", "Block", V3(c.px * 2 + 1.4 - (i % 2) * 1.2, 0.7, 0.24), CF(c.bx + (i % 2) * 0.5 - 0.25, r[1], c.rearZ - c.t * 0.5 - 0.1) * ANG(0, 0, r[2]), tones[i % 3 + 1], MAT.WoodPlanks)
	end
end

function RIG_ORN.hanglanterns(c)
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + c.t * 0.5 + 0.9)
		box(c.rig, "LanternArm", 1.3, 0.16, 0.16, x - sx * 0.35, TOP + 6.9, c.bz, c.th.trim, c.th.trimMat)
		lantern(c.rig, V3(x + sx * 0.1, TOP + 6.15, c.bz), sx == 1)
	end
end

function RIG_ORN.clam(c)
	local th = c.th
	local p = V3(c.bx, c.crestY - 0.1, c.bz)
	fan(c.rig, "ClamBack", CF(p + V3(0, 0, 0.3)) * ANG(-0.3, 0, 0), 9, 2.5, 2.3, 0.5, th.frame)
	fan(c.rig, "ClamBackRib", CF(p + V3(0, 0, 0.2)) * ANG(-0.3, 0, 0), 5, 2.2, 2.4, 0.16, th.accent)
	fan(c.rig, "ClamFront", CF(p + V3(0, 0, -0.3)) * ANG(1.0, 0, 0), 9, 2.5, 1.7, 0.42, th.frame)
	local pearl = ball(c.rig, "Pearl", 1.0, p + V3(0, 0.7, -0.25), WHITE, MAT.Neon)
	pointLight(pearl, th.glow, 0.8, 10)
	ball(c.rig, "ClamHinge", 0.7, p, th.accent)
end

function RIG_ORN.pearlstring(c)
	local n = 14
	for i = 1, n - 1 do
		local a = PI * i / n
		local r = c.px - 0.55
		ball(c.rig, "PearlBead", (i % 3 == 0) and 0.42 or 0.3, V3(c.bx - math.cos(a) * r, c.top - 0.55 + math.sin(a) * (c.th.rise - 0.1), c.bz - c.t * 0.3), (i % 3 == 0) and c.th.accent or WHITE)
	end
end

function RIG_ORN.crown(c)
	local th = c.th
	local p = V3(c.bx, c.crestY + 0.45, c.bz)
	disc(c.rig, "CrownBand", p.X, p.Y, p.Z, 2.0, 0.55, th.frame, th.frameMat)
	disc(c.rig, "CrownTrim", p.X, p.Y - 0.22, p.Z, 2.14, 0.16, th.trim)
	ball(c.rig, "CrownCushion", 1.5, p + V3(0, 0.3, 0), rgb(170, 30, 60))
	local gems = { th.accent, AQUA, MINT, th.accent, AQUA, MINT }
	for i = 0, 5 do
		local a = i * PI / 3
		local q = p + V3(math.cos(a) * 0.86, 0, math.sin(a) * 0.86)
		box(c.rig, "CrownSpike", 0.34, 1.0, 0.34, q.X, q.Y + 0.7, q.Z, th.frame, th.frameMat)
		ball(c.rig, "CrownGem", 0.42, q + V3(0, 1.3, 0), gems[i + 1], MAT.Neon)
	end
end

function RIG_ORN.gems(c)
	local cols = { c.th.accent, AQUA, MINT }
	local z = c.bz - c.t * 0.5 - 0.05
	for sx = -1, 1, 2 do
		for i, y in ipairs({ TOP + 1.9, TOP + 3.8, TOP + 5.7 }) do
			mk(c.rig, "Gem", "Block", V3(0.5, 0.5, 0.2), CF(c.bx + sx * c.px, y, z) * ANG(0, 0, PI / 4), cols[i], MAT.Neon).CastShadow = false
			mk(c.rig, "GemSeat", "Block", V3(0.72, 0.72, 0.1), CF(c.bx + sx * c.px, y, z + 0.04) * ANG(0, 0, PI / 4), c.th.trim).CastShadow = false
		end
	end
end

function RIG_ORN.trophies(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local x, z = c.bx + sx * (c.px + 1.9), c.bz + 1.2
		box(c.rig, "TrophyPlinth", 1.3, 1.0, 1.3, x, TOP + 0.5, z, th.trim)
		disc(c.rig, "TrophyFoot", x, TOP + 1.1, z, 0.9, 0.2, th.frame, th.frameMat)
		pole(c.rig, "TrophyStem", x, TOP + 1.2, TOP + 1.8, z, 0.26, th.frame, th.frameMat)
		pole(c.rig, "TrophyCup", x, TOP + 1.8, TOP + 2.7, z, 1.0, th.frame, th.frameMat)
		disc(c.rig, "TrophyLip", x, TOP + 2.7, z, 1.16, 0.12, th.frame, th.frameMat)
		ring(c.rig, "TrophyHandle", CF(x - 0.62, TOP + 2.3, z), 0.26, 6, 0.1, th.frame, th.frameMat)
		ring(c.rig, "TrophyHandle", CF(x + 0.62, TOP + 2.3, z), 0.26, 6, 0.1, th.frame, th.frameMat)
		ball(c.rig, "TrophyGem", 0.3, V3(x, TOP + 0.6, z - 0.66), th.accent, MAT.Neon)
	end
end

-- a cluster of leaning shards
local function shards(c, origin, n, scale, lean)
	local th = c.th
	for i = 1, n do
		local len = (0.9 + c.rnd:NextNumber() * 1.5) * scale
		local w = (0.26 + c.rnd:NextNumber() * 0.3) * scale
		local tz = (c.rnd:NextNumber() - 0.5) * 1.3 + lean
		local tx = (c.rnd:NextNumber() - 0.5) * 0.9
		local cf = CF(origin) * ANG(tx, c.rnd:NextNumber() * 3, tz) * CF(0, len * 0.42, 0)
		local pick = i % 3
		local p = mk(c.rig, "Shard", "Block", V3(w, len, w), cf, (pick == 0) and th.accent or th.frame, (pick == 0) and MAT.Neon or ((pick == 1) and MAT.Glass or MAT.Neon))
		p.CastShadow = false
	end
end

function RIG_ORN.crystals(c)
	for sx = -1, 1, 2 do
		shards(c, V3(c.bx + sx * (c.px + 1.2), TOP + 0.1, c.bz - 0.2), 6, 1.25, -sx * 0.35)
		shards(c, V3(c.bx + sx * (c.px + 0.3), TOP + 0.1, c.rearZ + 0.6), 4, 1.0, -sx * 0.2)
		shards(c, V3(c.bx + sx * c.px, c.top - 0.1, c.bz), 5, 0.95, -sx * 0.5)
		shards(c, V3(c.bx + sx * 1.6, c.crestY - 0.5, c.bz), 3, 0.8, -sx * 0.3)
	end
	shards(c, V3(c.bx, c.crestY - 0.1, c.bz), 5, 1.35, 0)
end

function RIG_ORN.cracks(c)
	local th = c.th
	local z = c.bz - c.t * 0.5 - 0.03
	for sx = -1, 1, 2 do
		local prev = V3(c.bx + sx * c.px, TOP + 0.9, z)
		for i = 1, 7 do
			local nxt = V3(c.bx + sx * c.px + ((i % 2 == 0) and 0.3 or -0.3), TOP + 0.9 + i * 0.9, z)
			strut(c.rig, "Crack", prev, nxt, 0.08, 0.16, th.accent, MAT.Neon).CastShadow = false
			prev = nxt
		end
	end
	local hy = c.crestY - c.t * 0.4
	local prev = V3(c.bx - c.px, hy, z)
	for i = 1, 8 do
		local nxt = V3(c.bx - c.px + i * c.px * 0.25, hy + ((i % 2 == 0) and 0.22 or -0.22), z)
		strut(c.rig, "Crack", prev, nxt, 0.08, 0.16, th.accent, MAT.Neon).CastShadow = false
		prev = nxt
	end
end

function RIG_ORN.magma(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + 1.7)
		disc(c.rig, "MagmaPool", x, TOP + 0.06, c.bz + 0.3, 2.6, 0.1, th.accent, MAT.Neon).CastShadow = false
		disc(c.rig, "MagmaCrust", x, TOP + 0.05, c.bz + 0.3, 3.1, 0.08, th.frame, th.frameMat)
		ball(c.rig, "MagmaRock", 1.2, V3(x + sx * 0.7, TOP + 0.25, c.bz + 1.1), th.frame, th.frameMat)
		ball(c.rig, "MagmaRock", 0.8, V3(x - sx * 0.3, TOP + 0.2, c.bz - 0.8), th.trim, th.trimMat)
		ball(c.rig, "MagmaBlob", 0.5, V3(x, TOP + 0.3, c.bz + 0.2), rgb(255, 190, 60), MAT.Neon)
		-- drips under the top chord
		for i = 1, 3 do
			pole(c.rig, "Drip", c.bx + sx * (1.9 + i * 0.3), c.crestY - c.t * 0.5 - 0.25 - i * 0.14, c.crestY - c.t * 0.4, c.bz, 0.2, th.accent, MAT.Neon).CastShadow = false
		end
	end
end

function RIG_ORN.horns(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local a = V3(c.bx + sx * (c.px + 0.3), c.crestY - 0.3, c.bz)
		local b = a + V3(sx * 1.2, 0.5, 0)
		local d = b + V3(sx * 0.7, 1.1, 0)
		local e = d + V3(-sx * 0.1, 1.1, 0)
		tube(c.rig, "Horn", a, b, 0.9, th.frame, th.frameMat)
		ball(c.rig, "Horn", 0.9, b, th.frame, th.frameMat)
		tube(c.rig, "Horn", b, d, 0.7, th.frame, th.frameMat)
		ball(c.rig, "Horn", 0.7, d, th.frame, th.frameMat)
		tube(c.rig, "HornTip", d, e, 0.42, th.accent, MAT.Neon)
		ball(c.rig, "HornTip", 0.42, e, th.accent, MAT.Neon)
	end
end

function RIG_ORN.clouds(c)
	local greys = { rgb(92, 104, 132), rgb(118, 130, 156), rgb(74, 84, 110) }
	local puffs = { { 0, 0, 3.0 }, { -1.9, -0.3, 2.4 }, { 1.9, -0.2, 2.5 }, { -3.4, -0.5, 1.8 }, { 3.5, -0.5, 1.9 }, { -0.9, 0.9, 2.1 }, { 1.1, 0.8, 2.2 } }
	for i, p in ipairs(puffs) do
		ball(c.rig, "Cloud", p[3], V3(c.bx + p[1], c.crestY + 1.5 + p[2], c.bz + (i % 2) * 0.5 - 0.1), greys[i % 3 + 1])
	end
end

function RIG_ORN.bolts(c)
	local th = c.th
	local function bolt(points, thick)
		for i = 1, #points - 1 do
			strut(c.rig, "Lightning", points[i], points[i + 1], thick, thick, th.accent, MAT.Neon).CastShadow = false
		end
	end
	for sx = -1, 1, 2 do
		local x = c.bx + sx * (c.px + 1.35)
		local y = c.crestY + 0.9
		bolt({ V3(x, y, c.bz), V3(x + sx * 0.5, y - 1.5, c.bz), V3(x - sx * 0.15, y - 2.3, c.bz), V3(x + sx * 0.55, y - 4.2, c.bz), V3(x, y - 5.0, c.bz), V3(x + sx * 0.4, y - 6.6, c.bz) }, 0.22)
		bolt({ V3(x + sx * 0.5, y - 1.5, c.bz), V3(x + sx * 1.2, y - 2.4, c.bz), V3(x + sx * 1.0, y - 3.2, c.bz) }, 0.14)
	end
	bolt({ V3(c.bx + 0.2, c.crestY + 0.6, c.bz - 0.3), V3(c.bx - 0.3, c.crestY + 0.1, c.bz - 0.3), V3(c.bx + 0.25, c.crestY - 0.5, c.bz - 0.3) }, 0.16)
end

function RIG_ORN.tentacles(c)
	local th = c.th
	for sx = -1, 1, 2 do
		-- one rising from the deck beside the post, one curling off the post top
		for k = 0, 1 do
			local base = (k == 0) and V3(c.bx + sx * (c.px + 1.2), TOP + 0.2, c.bz + 0.5) or V3(c.bx + sx * (c.px + 0.2), c.top - 0.2, c.bz)
			local n = (k == 0) and 11 or 8
			for i = 0, n do
				local f = i / n
				local curl = f * f * 2.6
				local off
				if k == 0 then
					off = V3(sx * (0.9 * math.sin(f * 2.4) + 0.5 * math.sin(curl)), f * 5.6 - 0.5 * (1 - math.cos(curl)), 0.5 * math.sin(f * 4))
				else
					off = V3(sx * (1.5 * f + 0.6 * math.sin(curl)), 2.2 * math.sin(f * 2.2), -0.4 * f)
				end
				local d = (c.t * 0.95) * (1 - 0.7 * f)
				ball(c.rig, "Tentacle", d, base + off, (i % 4 == 3) and th.trim or th.frame, (i % 4 == 3) and MAT.Neon or MAT.SmoothPlastic)
				if i % 2 == 1 then
					ball(c.rig, "Sucker", d * 0.32, base + off + V3(0, 0, -d * 0.45), th.accent, MAT.Neon)
				end
			end
		end
	end
end

function RIG_ORN.lure(c)
	local th = c.th
	local a = V3(c.bx, c.crestY, c.bz)
	local b = a + V3(0, 1.3, -0.7)
	local d = b + V3(0, 0.1, -1.0)
	local e = d + V3(0, -0.8, -0.3)
	tube(c.rig, "LureStalk", a, b, 0.24, th.frame)
	tube(c.rig, "LureStalk", b, d, 0.2, th.frame)
	tube(c.rig, "LureStalk", d, e, 0.16, th.frame)
	ball(c.rig, "LureJoint", 0.26, b, th.frame)
	ball(c.rig, "LureJoint", 0.22, d, th.frame)
	local bulb = ball(c.rig, "LureBulb", 0.7, e, th.accent, MAT.Neon)
	pointLight(bulb, th.glow, 1.2, 12)
end

function RIG_ORN.eye(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local p = V3(c.bx + sx * c.px, TOP + 5.0, c.bz - c.t * 0.5)
		ball(c.rig, "Eye", c.t * 0.9, p, rgb(214, 255, 244))
		mk(c.rig, "EyeIris", "Cylinder", V3(0.12, c.t * 0.56, c.t * 0.56), CF(p + V3(0, 0, -c.t * 0.42)) * AXIS_Z, th.accent, MAT.Neon).CastShadow = false
		box(c.rig, "EyePupil", 0.12, c.t * 0.5, 0.08, p.X, p.Y, p.Z - c.t * 0.47, rgb(8, 8, 20)).CastShadow = false
	end
end

function RIG_ORN.dots(c)
	local th = c.th
	for sx = -1, 1, 2 do
		for i = 1, 9 do
			local y = c.y0 + 0.6 + i * 0.95
			if math.abs(y - (TOP + 5.0)) > 0.8 then
				local a = (c.rnd:NextNumber() - 0.5) * 1.6
				ball(c.rig, "Dot", 0.16 + c.rnd:NextNumber() * 0.1, V3(c.bx + sx * c.px + math.sin(a) * c.t * 0.5, y, c.bz - math.cos(a) * c.t * 0.5), (i % 3 == 0) and th.trim or th.accent, MAT.Neon)
			end
		end
	end
end

function RIG_ORN.planet(c)
	local th = c.th
	local p = V3(c.bx, c.crestY + 1.75, c.bz)
	ball(c.rig, "Planet", 2.0, p, rgb(120, 92, 255))
	disc(c.rig, "PlanetBand", p.X, p.Y + 0.25, p.Z, 1.96, 0.3, rgb(170, 130, 255)).CastShadow = false
	disc(c.rig, "PlanetBand", p.X, p.Y - 0.4, p.Z, 1.86, 0.22, rgb(92, 66, 220)).CastShadow = false
	ring(c.rig, "PlanetRing", CF(p) * ANG(1.25, 0, 0.3), 1.75, 18, 0.16, th.trim, MAT.Neon)
	ring(c.rig, "PlanetRing", CF(p) * ANG(1.25, 0, 0.3), 1.45, 16, 0.1, th.accent, MAT.Neon)
	ball(c.rig, "Moon", 0.5, p + V3(1.9, 0.9, -0.4), rgb(232, 226, 255))
end

function RIG_ORN.orbits(c)
	local th = c.th
	for sx = -1, 1, 2 do
		local p = V3(c.bx + sx * c.px, c.top + 1.2, c.bz)
		ring(c.rig, "Orbit", CF(p) * ANG(1.2, sx * 0.4, 0), 0.95, 12, 0.1, th.accent, MAT.Neon)
		ball(c.rig, "OrbitMoon", 0.34, p + V3(sx * 0.93, 0.1, 0.2), th.trim, MAT.Neon)
	end
end

function RIG_ORN.stars(c)
	local th = c.th
	for i = 1, 26 do
		local sx = (i % 2 == 0) and 1 or -1
		local p = V3(c.bx + sx * (c.px + 0.7 + c.rnd:NextNumber() * 2.4), TOP + 0.8 + c.rnd:NextNumber() * (c.crestY + 2.6 - TOP), c.bz + (c.rnd:NextNumber() - 0.5) * 2.2)
		if i % 5 == 0 then
			p = V3(c.bx + (c.rnd:NextNumber() - 0.5) * 6, c.crestY + 0.8 + c.rnd:NextNumber() * 3, c.bz + (c.rnd:NextNumber() - 0.5) * 2)
		end
		local s = 0.16 + c.rnd:NextNumber() * 0.22
		local col = (i % 3 == 0) and th.accent or th.trim
		mk(c.rig, "Star", "Block", V3(s, s, s), CF(p) * ANG(PI / 4, 0, PI / 4), col, MAT.Neon).CastShadow = false
	end
end

function RIG_ORN.comet(c)
	local th = c.th
	local head = V3(c.bx + c.px + 2.2, c.crestY + 1.3, c.bz + 0.2)
	ball(c.rig, "Comet", 0.6, head, WHITE, MAT.Neon)
	tube(c.rig, "CometTail", head, head + V3(1.6, 0.9, 0), 0.3, th.accent, MAT.Neon).CastShadow = false
	tube(c.rig, "CometTail", head + V3(1.4, 0.8, 0), head + V3(2.6, 1.5, 0), 0.16, th.trim, MAT.Neon).CastShadow = false
end

local function buildRigLook(rig, tier)
	local th = RIG_THEMES[tier]
	local B = PULLUP.barCenter
	local half = PULLUP.barLength * 0.5
	local t = th.t
	local bx, by, bz = B.X, B.Y, B.Z
	local px = half + t * 0.2
	local y0 = TOP + 0.06 -- top of the training mat
	local top = th.top
	local frame, fm = th.frame, th.frameMat
	local round = th.shape == "round"
	local c = { rig = rig, th = th, tier = tier, bx = bx, by = by, bz = bz, px = px, t = t, top = top, y0 = y0, rearZ = bz + 2.4, crestY = top, rnd = Random.new(tier * 131 + 7) }

	local function post(name, x, z, y1, d)
		if round then
			return pole(rig, name, x, y0, y1, z, d, frame, fm)
		end
		return box(rig, name, d, y1 - y0, d, x, (y0 + y1) * 0.5, z, frame, fm)
	end
	local function band(name, x, y, z, d, h, color, material)
		if round then
			return disc(rig, name, x, y, z, d, h, color, material)
		end
		return box(rig, name, d, h, d, x, y, z, color, material)
	end

	local rearTop = th.rearTop or top
	for sx = -1, 1, 2 do
		local tag = SIDE[sx]
		local x = bx + sx * px
		post("Post" .. tag, x, bz, top, t)

		local feet = th.feet
		if feet == "plank" then
			box(rig, "Foot", t + 0.5, 0.26, 3.4, x, y0 + 0.13, bz, th.trim, th.trimMat)
		elseif feet == "skid" then
			box(rig, "Foot", t + 0.4, 0.36, 4.4, x, y0 + 0.18, bz + 0.3, frame, fm)
			box(rig, "FootCap", t + 0.52, 0.4, 0.6, x, y0 + 0.2, bz - 1.75, th.accent, th.accentMat)
			box(rig, "FootCap", t + 0.52, 0.4, 0.6, x, y0 + 0.2, bz + 2.35, th.accent, th.accentMat)
		elseif feet == "disc" then
			disc(rig, "Foot", x, y0 + 0.15, bz, t + 1.5, 0.3, th.trim, th.trimMat)
			disc(rig, "FootStep", x, y0 + 0.42, bz, t + 0.8, 0.3, frame, fm)
		elseif feet == "block" then
			box(rig, "FootTrim", t + 1.3, 0.26, t + 2.1, x, y0 + 0.13, bz, th.trim, th.trimMat)
			box(rig, "Foot", t + 1.0, 0.7, t + 1.7, x, y0 + 0.5, bz, frame, fm)
		elseif feet == "rock" then
			ball(rig, "FootRock", 1.9, V3(x + sx * 0.3, y0 + 0.2, bz + 0.2), ROCK)
			ball(rig, "FootRock", 1.3, V3(x - sx * 0.2, y0 + 0.15, bz - 0.9), ROCK_DARK)
			ball(rig, "FootRock", 1.1, V3(x + sx * 0.5, y0 + 0.1, bz + 1.2), ROCK_DARK)
		end

		for i = 1, th.collars or 0 do
			local y = y0 + (by - 0.8 - y0) * i / (th.collars + 0.4)
			band("Collar", x, y, bz, t + 0.3, 0.26, th.accent, th.accentMat)
		end

		local fin = th.finial
		if fin == "ball" then
			ball(rig, "Finial", t + 0.34, V3(x, top + 0.1, bz), th.trim, th.trimMat)
		elseif fin == "gem" then
			band("FinialSeat", x, top + 0.1, bz, t + 0.3, 0.2, th.trim, th.trimMat)
			mk(rig, "Finial", "Block", V3(t * 0.62, t * 0.62, t * 0.62), CF(x, top + 0.2 + t * 0.5, bz) * ANG(PI / 4, 0, PI / 4), th.accent, MAT.Neon)
		elseif fin == "flame" then
			ball(rig, "Finial", t * 0.95, V3(x, top + 0.25, bz), th.accent, MAT.Neon)
			ball(rig, "Finial", t * 0.66, V3(x + 0.08, top + 0.85, bz), rgb(255, 170, 50), MAT.Neon)
			ball(rig, "Finial", t * 0.36, V3(x - 0.04, top + 1.3, bz), rgb(255, 224, 110), MAT.Neon)
		elseif fin == "rod" then
			pole(rig, "FinialRod", x, top, top + 1.5, bz, 0.16, BRASS, MAT.Metal)
			ball(rig, "Finial", 0.5, V3(x, top + 1.6, bz), th.accent, MAT.Neon)
			disc(rig, "FinialSeat", x, top + 0.06, bz, t + 0.3, 0.14, th.trim, th.trimMat)
		end

		if th.strip and th.glow then
			box(rig, "Strip", 0.18, top - y0 - 1.4, 0.08, x, (top + y0) * 0.5 + 0.2, bz - t * 0.5 - 0.01, th.glow, MAT.Neon).CastShadow = false
		end

		-- bar collar: where the bar plugs into the post
		mk(rig, "BarCollar", "Cylinder", V3(0.34, 0.56, 0.56), CF(bx + sx * (half - 0.3), by, bz), th.trim, th.trimMat)
		mk(rig, "BarGrip", "Cylinder", V3(0.8, 0.39, 0.39), CF(bx + sx * 0.9, by, bz), th.grip or GRIP, MAT.SmoothPlastic)

		if th.brace then
			strut(rig, "Brace", V3(x, y0 + 3.3, bz + t * 0.3), V3(x, y0 + 0.2, bz + 2.5), t * 0.5, t * 0.5, frame, fm)
		end
		if th.cage then
			post("Rear" .. tag, x, c.rearZ, rearTop, t * 0.85)
			local ry = math.min(top, rearTop) - 0.5
			box(rig, "SideRail", t * 0.6, t * 0.6, c.rearZ - bz, x, ry, (bz + c.rearZ) * 0.5, frame, fm)
			box(rig, "SideRail", t * 0.5, t * 0.5, c.rearZ - bz, x, y0 + 1.1, (bz + c.rearZ) * 0.5, frame, fm)
		end
	end
	if th.cage then
		box(rig, "RearBar", px * 2, t * 0.55, t * 0.55, bx, rearTop - 0.5, c.rearZ, frame, fm)
		box(rig, "RearBar", px * 2, t * 0.5, t * 0.5, bx, y0 + 1.1, c.rearZ, frame, fm)
	end

	-- header ---------------------------------------------------------------------------------
	local header = th.header
	if header == "beam" then
		local hy = th.hy or (top - 0.3)
		c.headY = hy
		if th.headerRound then
			tube(rig, "Header", V3(bx - px - 1.0, hy, bz), V3(bx + px + 1.0, hy, bz), t * 0.8, frame, fm)
		else
			box(rig, "Header", px * 2 + t + 1.0, t * 0.75, t * 0.86, bx, hy, bz, frame, fm)
		end
		c.crestY = th.hy and (hy + t * 0.4) or math.max(hy + t * 0.4, top)
	elseif header == "arch" then
		local n = 8
		local prev = V3(bx - px, top - 0.1, bz)
		for i = 1, n do
			local a = PI * i / n
			local nxt = V3(bx - math.cos(a) * px, top - 0.1 + math.sin(a) * th.rise, bz)
			if round then
				tube(rig, "Arch", prev, nxt, t * 0.8, frame, fm)
				ball(rig, "ArchJoint", t * 0.8, nxt, frame, fm)
			else
				strut(rig, "Arch", prev, nxt, t * 0.8, t * 0.8, frame, fm)
				mk(rig, "ArchJoint", "Cylinder", V3(t * 0.8, t * 0.8, t * 0.8), CF(nxt) * AXIS_Z, frame, fm)
			end
			prev = nxt
		end
		c.crestY = top - 0.1 + th.rise + t * 0.4
	elseif header == "gable" then
		local peak = V3(bx, top + th.rise, bz)
		c.headY = top - 0.25
		box(rig, "Header", px * 2 + t + 0.8, t * 0.6, t * 0.8, bx, top - 0.25, bz, frame, fm)
		for sx = -1, 1, 2 do
			strut(rig, "Rafter", V3(bx + sx * (px + 0.7), top - 0.1, bz), peak, t * 0.7, t * 0.55, frame, fm)
		end
		box(rig, "KingPost", t * 0.5, th.rise, t * 0.5, bx, top + th.rise * 0.5 - 0.1, bz, th.trim, th.trimMat)
		c.crestY = top + th.rise + 0.2
	elseif header == "truss" then
		local hy, hy2 = top - 0.3, top + 1.0
		c.headY = hy
		local len = px * 2 + t + 1.0
		box(rig, "Header", len, t * 0.6, t * 0.84, bx, hy, bz, frame, fm)
		box(rig, "HeaderTop", len, t * 0.6, t * 0.84, bx, hy2, bz, frame, fm)
		for i = 0, 5 do
			local xa = bx - px + i * px / 3
			local up = (i % 2 == 0)
			strut(rig, "Web", V3(xa, up and hy or hy2, bz), V3(xa + px / 3, up and hy2 or hy, bz), t * 0.3, t * 0.3, th.trim, th.trimMat)
		end
		c.crestY = hy2 + t * 0.3
	end

	-- level badge on the left post
	local badgeZ = bz - t * 0.5 - 0.12
	box(rig, "BadgeBack", 2.1, 1.2, 0.12, bx - px - 0.1, TOP + 4.5, badgeZ + 0.06, NAVY_DARK)
	local badge = box(rig, "Badge", 1.9, 1.0, 0.12, bx - px - 0.1, TOP + 4.5, badgeZ, BRASS, MAT.Metal)
	local gui = surfaceGui(badge, Enum.NormalId.Front, 190, 100)
	label(gui, "Level", "LV " .. tier, UDim2.new(0.05, 0, 0.04, 0), UDim2.new(0.9, 0, 0.54, 0), NAVY_DARK, FONT_BIG)
	local rigs = Config.tuning.rigs
	local rigName = (rigs and rigs[tier] and rigs[tier].name) or th.name
	label(gui, "Name", string.upper(tostring(rigName)), UDim2.new(0.05, 0, 0.58, 0), UDim2.new(0.9, 0, 0.36, 0), NAVY_DARK, FONT_SMALL)

	for _, name in ipairs(th.orn) do
		local fn = RIG_ORN[name]
		if fn then
			local ok, err = pcall(fn, c)
			if not ok then
				warn("[PierBuilder] rig ornament " .. name .. " failed: " .. tostring(err))
			end
		end
	end

	if th.reflect then
		for _, p in ipairs(rig:GetChildren()) do
			if p:IsA("BasePart") and p.Color == frame and p.Material ~= MAT.Neon then
				p.Reflectance = th.reflect
			end
		end
	end
	if th.light and th.glow then
		pointLight(ghost(rig, "Glow", V3(bx, c.crestY + 0.4, bz - 0.8)), th.glow, th.light[1], th.light[2])
	end
	if th.fx and RIG_FX[th.fx] then
		local host = ghost(rig, "FxHost", V3(bx, c.crestY + 0.3, bz), V3(px * 2, 0.6, 1.4))
		local e = emitter(host, RIG_FX[th.fx])
		e.Color = ColorSequence.new(th.glow or WHITE, th.accent)
	end

	local bar = rig:FindFirstChild("Bar")
	if bar then
		bar.Color = th.bar or th.trim
		bar.Material = th.barMat or th.trimMat or MAT.Metal
	end
end

-- The pull-up station's look for a level: the owner's model standing on the plot floor under the
-- bar (scale 1, bar along X, front toward the sea), or the procedural frame while that model is
-- missing. The contract part Rig.Bar never moves; with the real model it is invisible.
local function applyRigLevel(rig, level)
	level = clampPull(level) -- (phase 30) 1..20: one look per purchasable bar
	local bar = rig:FindFirstChild("Bar")
	for _, child in ipairs(rig:GetChildren()) do
		if child ~= bar then
			child:Destroy()
		end
	end
	local B = PULLUP.barCenter
	local real = false
	local source = equipAsset("Pull", level)
	if source then
		local ok, clone = pcall(equipClone, source, level, 1, CF(B.X, B.Y - PULL_BAR_H, B.Z) + OFF)
		if ok and clone then
			clone.Parent = rig
			real = true
		else
			warn("[PierBuilder] pull-up model for level " .. level .. " could not be used: " .. tostring(clone))
		end
	end
	if bar then
		local d = real and (PULL_BAR_R * 2) or 0.32
		bar.Size = V3(PULLUP.barLength, d, d)
		bar.CFrame = CF(B) + OFF
		bar.Transparency = real and 1 or 0
		bar.CastShadow = not real
	end
	if not real then
		buildRigLook(rig, math.clamp(level, 1, #RIG_THEMES))
	end
	rig:SetAttribute("Tier", level)
	rig:SetAttribute("Level", level)
	rig:SetAttribute("Real", real)
	rig:SetAttribute("Rev", (tonumber(rig:GetAttribute("Rev")) or 0) + 1)
	return real
end

local function buildTraining(pier)
	local training = folder(pier, "Training")
	local B = PULLUP.barCenter
	local padTop = TOP + 0.06 -- a thin mat: the station models stand on the plot floor itself

	-- gym platform the whole rig stands on
	-- a small rubber mat under the bar: the glass floor round the station stays clear
	box(training, "Pad", 5.2, 0.06, 3.4, B.X, TOP + 0.03, B.Z, NAVY, nil, true).CastShadow = false
	for sz = -1, 1, 2 do
		box(training, "PadEdge", 5.2, 0.07, 0.22, B.X, TOP + 0.035, B.Z + sz * 1.59, ORANGE).CastShadow = false
	end
	disc(training, "PadSpot", B.X, padTop + 0.03, B.Z, 2.4, 0.05, CREAM).CastShadow = false
	disc(training, "PadSpotInner", B.X, padTop + 0.035, B.Z, 1.9, 0.06, rgb(40, 66, 130)).CastShadow = false

	local rig = newModel(training, "Rig")
	local bar = mk(rig, "Bar", "Cylinder", V3(PULLUP.barLength, 0.32, 0.32), CF(B), STEEL, MAT.Metal)
	rig.PrimaryPart = bar
	applyRigLevel(rig, 1)

	-- upgrade post: chunky post with a cube sign and a mint pixel arrow pointing up
	local U = PULLUP.upgradePost
	box(training, "UpgradePost", 0.7, 3, 0.7, U.X, TOP + 1.5, U.Z, NAVY, nil, true)
	disc(training, "UpgradeFoot", U.X, TOP + 0.15, U.Z, 1.7, 0.3, NAVY_DARK)
	disc(training, "UpgradeBand", U.X, TOP + 0.75, U.Z, 1.0, 0.3, ORANGE)
	local cube = box(training, "UpgradeSign", 1.7, 0.62, 1.7, U.X, TOP + 3.0, U.Z, BRASS, MAT.Metal)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right }) do
		faceText(cube, face, 170, 62, "UPGRADE", NAVY_DARK, "Gui" .. face.Name, "Text")
	end
	box(training, "UpgradeStem", 0.5, 0.8, 0.5, U.X, TOP + 3.7, U.Z, UP_GREEN).CastShadow = false
	for i = 0, 3 do
		local w = 1.7 - i * 0.42
		box(training, "UpgradeArrow", w, 0.3, w, U.X, TOP + 4.25 + i * 0.3, U.Z, UP_GREEN).CastShadow = false
	end

	-- gym sign (phase 14): a compact board on two short posts right behind the station, in front
	-- of the plot's front fence; text face = Front (-Z, toward the walkway). setSign writes Sign.Gui.Text
	local signCF = CF(B.X, TOP + 2.75, B.Z + 3.45)
	local sign = mk(training, "Sign", "Block", V3(5.0, 1.7, 0.3), signCF, CREAM)
	mk(training, "SignFrame", "Block", V3(5.3, 2.0, 0.2), signCF, WOOD_DARK, MAT.Wood)
	for s = -1, 1, 2 do
		mk(training, "SignPost", "Block", V3(0.36, 1.75, 0.36), signCF * CF(s * 2.2, -1.875, 0), WOOD_DARK, MAT.Wood)
	end
	local gui = surfaceGui(sign, Enum.NormalId.Front, 500, 170)
	label(gui, "Title", "PULL-UP GYM", UDim2.new(0.06, 0, 0.07, 0), UDim2.new(0.88, 0, 0.3, 0), ORANGE, FONT_BIG)
	label(gui, "Text", defaultSignText(), UDim2.new(0.05, 0, 0.4, 0), UDim2.new(0.9, 0, 0.52, 0), NAVY, FONT_BIG)
end

----------------------------------------------------------------------------------------
-- the aquarium UNDER the plot: one water volume (exactly Config.layout.tank) below the glass
-- floor, glass side walls, a dressed bed, and a round brass hatch in the floor above it.
-- Nothing in the swimming space is taller than LOW (the lower creatures pass over it): tall
-- kelp and coral stand against the walls and in the corners only.
----------------------------------------------------------------------------------------
local PLATE_OFF = rgb(190, 150, 70)
local PLATE_COUNT = 12
local PLATE_PITCH = 1.9
-- place (0 = far left .. 11 = far right) of each slot's name plate on the rail: slots 1..8
-- take the middle eight, the spare slots 9..12 sit outside them
local PLATE_PLACE = { 2, 3, 4, 5, 6, 7, 8, 9, 1, 10, 0, 11 }

local function plateHome(index)
	local place = PLATE_PLACE[index] or (index - 1)
	-- slot 1 on the left for somebody standing in the plot looking at the rail (toward +Z)
	return PLOT.center.X - (place - (PLATE_COUNT - 1) * 0.5) * PLATE_PITCH
end

-- opts (PierBuilder.buildPlotShell only): shell = true leaves out the Exhibits folder,
-- rail = false the name rail and plaque, title = the plaque text. Returns the Aquarium model.
local function buildAquarium(pier, opts)
	opts = opts or {}
	local aq = newModel(pier, "Aquarium")
	local c, s = TANK.center, TANK.size
	local hx, hz = s.X * 0.5, s.Z * 0.5
	local yb, yt = c.Y - s.Y * 0.5, c.Y + s.Y * 0.5 -- bed / water surface
	local wallTop = TOP - GLASS_T - LEDGE_T -- top of the tank walls: the sand ledge (FloorFrame.Rim) lies on them, under the glass
	local wt = RIM_W
	local depth = yt - yb
	local LOW = 2.0
	local SAND_BED = rgb(204, 170, 112) -- stronger than the beach sand: the water above it pales it
	local SAND_LIGHT = rgb(226, 196, 138)
	local DEEP = rgb(22, 96, 196)

	-- shell: base plate, sand bed, four glass walls, corner posts ------------------------------
	box(aq, "TankBase", s.X + wt * 2, 0.5, s.Z + wt * 2, c.X, yb - 1.25, c.Z, SAND_BED)
	box(aq, "Sand", s.X, 1, s.Z, c.X, yb - 0.5, c.Z, SAND_BED, MAT.Sand).CastShadow = false
	-- The walls are only ever seen from above, through the glass floor (the tank stands in a pit
	-- of the island). They are opaque and painted like deepening water, blue under the rim down
	-- to navy at the bed. (A pale see-through wall let the sunlit pit masonry behind it shine
	-- through: the outer floor panels, which look onto the walls, read milky next to the clear
	-- middle ones.)
	local wallH = wallTop - (yb - 1)
	local wallY = (wallTop + yb - 1) * 0.5
	local WALL_BANDS = 6
	local WALL_RIM, WALL_BED = rgb(22, 100, 188), rgb(6, 34, 104)
	local function wall(sx, sz, x, z)
		local bandH = wallH / WALL_BANDS
		for i = 1, WALL_BANDS do
			local tone = WALL_BED:Lerp(WALL_RIM, (i - 1) / (WALL_BANDS - 1))
			box(aq, "Wall", sx, bandH, sz, x, yb - 1 + (i - 0.5) * bandH, z, tone).CastShadow = false
		end
	end
	-- (phase 14: no navy corner posts, brass sills or glowing strip under the rim: nothing frames the glass)
	for side = -1, 1, 2 do
		wall(wt, s.Z + wt * 2, c.X + side * (hx + wt * 0.5), c.Z)
		wall(s.X, wt, c.X, c.Z + side * (hz + wt * 0.5))
	end

	-- the water: ONE translucent volume, exactly the tank; two faint sheets between the swimming
	-- layers deepen the blue with depth; a lighter skin on the surface --------------------------
	local water = mk(aq, "Water", "Block", s, CF(c), rgb(20, 120, 215), MAT.SmoothPlastic)
	water.Transparency = 0.86
	water.CastShadow = false
	aq.PrimaryPart = water
	for _, d in ipairs({ { 6.1, 0.93 }, { 11.75, 0.9 } }) do
		local sheet = box(aq, "Depth", s.X - 0.2, 0.05, s.Z - 0.2, c.X, yt - d[1], c.Z, DEEP)
		sheet.Transparency = d[2]
		sheet.CastShadow = false
	end
	local skin = box(aq, "Surface", s.X - 0.1, 0.06, s.Z - 0.1, c.X, yt + 0.03, c.Z, rgb(170, 236, 255))
	skin.Transparency = 0.96
	skin.CastShadow = false

	-- bed dressing ----------------------------------------------------------------------------
	local bed = yb
	local function at(dx, dy, dz)
		return V3(c.X + dx, bed + dy, c.Z + dz)
	end
	for _, d in ipairs({ { -9, -8, 11 }, { 6, -6, 13 }, { -4, 5, 10 }, { 10, 8, 9 }, { -11, 9, 8 }, { 1, -1, 7 } }) do
		disc(aq, "Dune", c.X + d[1], bed + 0.12, c.Z + d[2], d[3], 0.3, SAND_BED, MAT.Sand).CastShadow = false
		disc(aq, "Dune", c.X + d[1] + 0.8, bed + 0.34, c.Z + d[2] - 0.5, d[3] * 0.55, 0.22, SAND_LIGHT, MAT.Sand).CastShadow = false
	end
	-- rock piles in the four corners, a few stones in the open
	for _, r in ipairs({
		{ -14, -13, 4.2, 1 }, { -11.8, -13.7, 2.6, 2 }, { -14.4, -10.6, 2.4, 2 },
		{ 14, -13, 3.6, 2 }, { 12.2, -13.8, 2.2, 1 },
		{ 14.2, 12.9, 4.4, 1 }, { 11.8, 13.7, 2.8, 2 }, { 14.5, 10, 2.4, 2 },
		{ -14, 13, 3.8, 2 }, { -11.6, 13.8, 2.4, 1 }, { -14.6, 10.4, 2.2, 1 },
		{ -3, -9, 1.4, 1 }, { 4.5, 4.2, 1.2, 2 }, { -7, 1.5, 1.6, 2 }, { 8, -2.5, 1.3, 1 }, { 0.5, 10.5, 1.5, 2 },
	}) do
		ball(aq, "Rock", r[3], at(r[1], r[3] * 0.28, r[2]), (r[4] == 1) and ROCK or ROCK_DARK, MAT.Slate)
	end

	-- coral clumps (stems with round tips), in stronger colours than the palette's pastels:
	-- the water above them pales everything on the bed
	local function vivid(color)
		local hue, sat = color:ToHSV()
		return Color3.fromHSV(hue, math.max(sat, 0.78), 1)
	end
	local function coral(dx, dz, h, colA, colB)
		colA, colB = vivid(colA), vivid(colB)
		local stems = { { 0, 0, 1 }, { 1.0, 0.6, 0.7 }, { -0.9, 0.7, 0.55 }, { 0.2, -0.9, 0.42 }, { -0.7, -0.5, 0.3 } }
		for i, st in ipairs(stems) do
			local col = (i % 2 == 1) and colA or colB
			local x, z = c.X + dx + st[1], c.Z + dz + st[2]
			local top = bed + math.max(0.5, (h - 0.6) * st[3])
			pole(aq, "Coral", x, bed - 0.2, top, z, 0.75, col).CastShadow = false
			ball(aq, "CoralTip", 1.2, V3(x, top, z), col)
		end
	end
	local VIOLET, PEACH = rgb(186, 124, 238), rgb(255, 170, 96)
	coral(14.3, 13.6, 5.2, PINK_A, PEACH) -- corners: tall
	coral(-14.2, -13.4, 4.6, VIOLET, PINK_B)
	coral(14.4, -13.3, 4.0, PINK_C, PEACH)
	coral(-14.3, 13.5, 4.4, PEACH, PINK_A)
	coral(-9.5, -4.5, LOW, PEACH, PINK_C) -- open bed: low
	coral(9.5, 5.2, LOW, PINK_B, VIOLET)
	coral(3, 8.6, 1.9, PINK_A, PEACH)
	coral(-3.5, -12.3, LOW, VIOLET, PINK_A)
	coral(12.6, 0.6, 2.0, PINK_C, PINK_B)
	coral(-12.4, 5.6, 1.8, PINK_B, PEACH)

	-- kelp against the walls: wavy ribbons that taper upward, alongX = the ribbon faces a Z wall
	local function kelp(dx, dz, h, alongX)
		local segs = math.max(4, math.floor(h / 1.1 + 0.5))
		local seg = h / segs
		local p = at(dx, -0.1, dz)
		for i = 1, segs do
			local tilt = 0.3 * math.sin(i * 1.1 + dx * 0.7 + dz * 0.5)
			local w = 0.75 - 0.4 * i / segs
			local off = alongX and V3(math.sin(tilt) * seg, math.cos(tilt) * seg, 0) or V3(0, math.cos(tilt) * seg, math.sin(tilt) * seg)
			local nxt = p + off
			local blade = mk(aq, "Kelp", "Block", alongX and V3(w, seg + 0.12, 0.16) or V3(0.16, seg + 0.12, w),
				CF((p + nxt) * 0.5) * (alongX and ANG(0, 0, -tilt) or ANG(tilt, 0, 0)), (i % 2 == 0) and rgb(150, 206, 70) or rgb(96, 166, 52))
			blade.CastShadow = false
			p = nxt
		end
	end
	for i, dz in ipairs({ -11, -6.5, -1, 4.5, 9 }) do
		kelp(-15.3, dz, 7 + (i * 37 % 4), false)
		kelp(15.3, dz + 1.6, 6.5 + (i * 53 % 4), false)
	end
	for i, dx in ipairs({ -12, -7.5, 8, 12.5 }) do
		kelp(dx, 14.4, 7.5 + (i * 29 % 3), true)
	end
	for i, dx in ipairs({ -11, -5, 2, 9.5, 13 }) do
		kelp(dx, -14.4, 6 + (i * 41 % 4), true)
	end

	-- treasure chest, lid open, gold glowing
	local chest = CF(at(5.5, 0.85, 1.5)) * ANG(0, -0.4, 0)
	mk(aq, "Chest", "Block", V3(2.9, 1.5, 1.9), chest, WOOD_DARK, MAT.WoodPlanks)
	for sx = -1, 1, 2 do
		mk(aq, "ChestBand", "Block", V3(0.36, 1.58, 1.98), chest * CF(sx * 0.9, 0, 0), BRASS, MAT.Metal)
	end
	mk(aq, "ChestLid", "Block", V3(2.9, 0.5, 1.9), chest * CF(0, 0.75, 0.95) * ANG(1.05, 0, 0) * CF(0, 0.25, -0.95), WOOD_DARK, MAT.WoodPlanks)
	local gold = ball(aq, "ChestGold", 1.7, chest * V3(0, 0.6, 0), GOLD, MAT.Neon)
	pointLight(gold, rgb(255, 214, 110), 1.2, 12)
	ball(aq, "ChestGem", 0.7, chest * V3(0.7, 1.05, -0.2), PINK_A, MAT.Neon)
	ball(aq, "ChestGem", 0.6, chest * V3(-0.6, 1.0, 0.25), AQUA, MAT.Neon)
	for i, o in ipairs({ { -2.2, -0.8 }, { 2.3, 0.5 }, { 0.5, -1.9 }, { -1.2, -2.0 }, { 1.6, -1.5 }, { -2.6, 0.6 } }) do
		local p = chest * V3(o[1], -0.4, o[2])
		disc(aq, "Coin", p.X, bed + 0.5 + i * 0.01, p.Z, 0.8, 0.14, GOLD, MAT.Metal).CastShadow = false
	end

	-- little wreck, bow down in the sand
	local wreck = CF(at(-8.5, 0.9, 8)) * ANG(0, 0.5, 0.14)
	local hullA, hullB = rgb(120, 82, 56), rgb(92, 62, 44)
	mk(aq, "WreckHull", "Block", V3(6.6, 1.5, 2.6), wreck, hullA, MAT.WoodPlanks)
	mk(aq, "WreckBow", "Block", V3(1.85, 1.5, 1.85), wreck * CF(3.3, 0, 0) * ANG(0, PI / 4, 0), hullA, MAT.WoodPlanks)
	mk(aq, "WreckStern", "Block", V3(1.9, 0.7, 2.7), wreck * CF(-2.4, 0.9, 0), hullB, MAT.WoodPlanks)
	mk(aq, "WreckRail", "Block", V3(6.6, 0.22, 2.8), wreck * CF(0, 0.82, 0), hullB, MAT.Wood)
	mk(aq, "WreckHole", "Block", V3(1.5, 0.8, 0.1), wreck * CF(0.7, -0.1, -1.27), rgb(20, 20, 30))
	tube(aq, "WreckMast", wreck * V3(0.6, 0.6, 0), wreck * V3(1.2, 1.3, 0.2), 0.4, hullB, MAT.Wood)

	-- three broken columns
	for i, col in ipairs({ { 9.2, -9.4, 2.1 }, { 11.3, -8.6, 1.3 }, { 8.4, -11.4, 0.8 } }) do
		pole(aq, "Column", c.X + col[1], bed - 0.1, bed + col[3], c.Z + col[2], 1.3, CREAM, MAT.Marble)
		disc(aq, "ColumnBase", c.X + col[1], bed + 0.15, c.Z + col[2], 1.9, 0.3, CREAM, MAT.Marble)
		if i == 1 then
			disc(aq, "ColumnCap", c.X + col[1], bed + col[3] + 0.05, c.Z + col[2], 1.7, 0.24, CREAM, MAT.Marble)
		end
	end
	tube(aq, "ColumnFallen", at(10.6, 0.55, -11.8), at(13.3, 0.5, -10.6), 1.2, CREAM, MAT.Marble)

	-- giant clam with a glowing pearl, shells, starfish
	local clam = CF(at(-4.6, 0.3, -3.6)) * ANG(0, 0.6, 0)
	mk(aq, "Clam", "Cylinder", V3(0.5, 2.6, 2.6), clam * AXIS_Y, PINK_B)
	mk(aq, "ClamLid", "Cylinder", V3(0.4, 2.6, 2.6), clam * CF(0, 0.2, 1.2) * ANG(0.9, 0, 0) * CF(0, 0, -1.2) * CF(0, 0.3, 0) * AXIS_Y, PINK_A)
	local pearl = ball(aq, "Pearl", 1.0, clam * V3(0, 0.7, -0.2), WHITE, MAT.Neon)
	pointLight(pearl, rgb(255, 236, 250), 0.9, 10)
	for i, sh in ipairs({ { 2.2, -6.8 }, { -11.6, -1.2 }, { 7.6, 10.6 }, { -1.8, 3.4 }, { 12.2, -4.4 } }) do
		disc(aq, "Shell", c.X + sh[1], bed + 0.42, c.Z + sh[2], 1.0, 0.24, (i % 2 == 0) and CREAM or PINK_B).CastShadow = false
		ball(aq, "ShellKnob", 0.5, at(sh[1] + 0.2, 0.56, sh[2]), (i % 2 == 0) and PINK_A or CREAM)
	end
	starfish(aq, CF(at(-6.2, 0.46, -8.4)) * ANG(PI / 2, 0, 0.5), 1.1, PEACH)
	starfish(aq, CF(at(2.6, 0.46, 12.6)) * ANG(PI / 2, 0, 1.2), 0.9, PINK_A)
	starfish(aq, CF(at(11.4, 0.46, 3.2)) * ANG(PI / 2, 0, 2.0), 1.0, rgb(255, 120, 110))
	starfish(aq, CF(at(-12.6, 0.46, -6.4)) * ANG(PI / 2, 0, 0.2), 0.8, VIOLET)

	-- glow buds: small lights on stalks
	local budColors = { AQUA, PINK_A, MINT, rgb(255, 226, 130) }
	for i, b in ipairs({ { -2.2, -5.6 }, { 6.8, -8.2 }, { -9.6, 3.8 }, { 1.4, 6.2 }, { 10.8, 10.2 }, { -6.4, 11.6 }, { 4.2, -11.8 }, { -12.2, -9.2 } }) do
		local hgt = 0.9 + (i * 17 % 3) * 0.3
		pole(aq, "BudStalk", c.X + b[1], bed, bed + hgt, c.Z + b[2], 0.16, WEED_DARK).CastShadow = false
		ball(aq, "Bud", 0.5, at(b[1], hgt + 0.15, b[2]), budColors[i % #budColors + 1], MAT.Neon)
	end

	-- life and light: bubble columns, slanting light shafts, soft fill lights -----
	local function bubbles(dx, dz, rate)
		local host = ghost(aq, "Bubbler", at(dx, 0.6, dz))
		local speed = 2.3
		local life = (depth - 0.9) / speed
		emitter(host, {
			Rate = rate,
			Lifetime = NumberRange.new(life * 0.94, life),
			Speed = NumberRange.new(speed * 0.95, speed),
			Size = NumberSequence.new(0.22, 0.5),
			Transparency = NumberSequence.new(0.2, 0.55),
			SpreadAngle = Vector2.new(4, 4),
			EmissionDirection = Enum.NormalId.Top,
			LightEmission = 0.5,
			Color = ColorSequence.new(rgb(236, 252, 255)),
		})
	end
	bubbles(-12.4, -11.4, 4)
	bubbles(12.6, 11.4, 5)
	bubbles(5.5, 1.5, 3)
	bubbles(-8.5, 8, 3)
	bubbles(12.8, -11.8, 4)

	local shaftFade = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(0.7, 0.9), NumberSequenceKeypoint.new(1, 1) })
	for _, sh in ipairs({ { -9, -7, 2.4, 4.4 }, { 3, -9.5, -2, 3.6 }, { 10, 2, 2.2, 4.0 }, { -3, 4.5, -2.6, 4.6 }, { -11.5, 10, 1.8, 3.4 }, { 7.5, 11, -2.2, 3.8 } }) do
		local top = ghost(aq, "ShaftTop", V3(c.X + sh[1], yt - 0.15, c.Z + sh[2]))
		local a0 = Instance.new("Attachment")
		a0.Parent = top
		local a1 = Instance.new("Attachment")
		a1.Position = V3(sh[3], -(depth - 0.4), sh[3] * 0.4)
		a1.Parent = top
		local beam = Instance.new("Beam")
		beam.Name = "Shaft"
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Width0 = sh[4] * 0.45
		beam.Width1 = sh[4]
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Color = ColorSequence.new(rgb(214, 246, 255))
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Transparency = shaftFade
		beam.Parent = top
		local spot = Instance.new("SpotLight")
		spot.Name = "Sun"
		spot.Face = Enum.NormalId.Bottom
		spot.Angle = 58
		spot.Range = depth + 8
		spot.Brightness = 0.4
		spot.Color = rgb(206, 242, 255)
		spot.Shadows = false
		spot.Parent = top
	end
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			pointLight(ghost(aq, "TankLight", V3(c.X + sx * hx * 0.45, c.Y - 0.6, c.Z + sz * hz * 0.45)), rgb(150, 226, 255), 0.25, 22)
		end
	end

	-- the hatch (phase 14): only the POINT is left (Config.layout.hatch: the client pours a
	-- delivered creature in over it). The one glass pane runs through: no navy deck, brass rim,
	-- bolts, throat or glowing ring on the glass. Hatch.Cover is an unseen marker at floor level.
	local hc, hr = HATCH.center, HATCH.radius
	local hatch = newModel(aq, "Hatch")
	local cover = mk(hatch, "Cover", "Block", V3(hr * 2, 0.3, hr * 2), CF(hc.X, TOP - 0.15, hc.Z), WHITE)
	cover.Transparency = 1
	cover.CastShadow = false
	hatch.PrimaryPart = cover
	if opts.rail == false then
		return aq
	end

	-- name rail on the back fence: one brass plate per slot (setDisc lights it, setExhibit names
	-- it), the goldfish medallion on its left, the title plaque above ----------------------------
	local railZ = PLOT.center.Z + PLOT.size.Z * 0.5 - 1.2
	local railY = TOP + 2.0
	local tilt = ANG(0.3, 0, 0) -- local -Z = the face (toward the gate and a little up)
	local railCF = CF(PLOT.center.X, railY, railZ) * tilt
	local railLen = PLATE_COUNT * PLATE_PITCH + 4.6
	mk(aq, "Apron", "Block", V3(railLen, 1.1, 0.24), railCF * CF(0, 0, 0.14), WOOD_DARK, MAT.WoodPlanks) -- (phase 14: wood and cream, no navy / brass band along the glass)
	mk(aq, "ApronTrim", "Block", V3(railLen + 0.1, 0.1, 0.3), railCF * CF(0, 0.6, 0.14), CREAM).CastShadow = false
	for sx = -1, 1, 2 do
		box(aq, "ApronArm", 0.3, 0.3, 0.9, PLOT.center.X + sx * (railLen * 0.5 - 1), railY - 0.2, railZ + 0.45, WOOD_DARK, MAT.Wood)
	end
	local plates = folder(aq, "Plates")
	local slots = math.min(Config.tuning.slots or 8, PLATE_COUNT)
	for i = 1, PLATE_COUNT do
		local plate = mk(plates, "Plate" .. i, "Block", V3(1.7, 0.7, 0.12), CF(plateHome(i), railY, railZ) * tilt * CF(0, 0, -0.05), PLATE_OFF, MAT.Metal)
		plate.CastShadow = false
		plate:SetAttribute("Lit", false)
		local gui = surfaceGui(plate, Enum.NormalId.Front, 170, 70)
		gui.LightInfluence = 0
		label(gui, "Text", tostring(i), UDim2.new(0.04, 0, 0.1, 0), UDim2.new(0.92, 0, 0.8, 0), NAVY_DARK, FONT_BIG)
		local light = pointLight(plate, rgb(255, 204, 120), 0.9, 5)
		light.Enabled = false
		if i > slots then
			-- a spare slot: its plate appears with its first creature (setExhibit)
			plate:SetAttribute("Spare", true)
			plate.Transparency = 1
			gui.Enabled = false
		end
	end

	-- goldfish medallion (left end of the rail) and its bubble badge (right end)
	local med = newModel(aq, "Medallion")
	local mx = PLOT.center.X - (railLen * 0.5 - 1.05)
	local my, mz = railY, railZ - 0.12
	local medFace = mk(med, "Face", "Cylinder", V3(0.22, 1.5, 1.5), CF(mx, my, mz) * AXIS_Z, BRASS, MAT.Metal)
	med.PrimaryPart = medFace
	mk(med, "Ring", "Cylinder", V3(0.2, 1.8, 1.8), CF(mx, my, mz + 0.06) * AXIS_Z, NAVY_DARK)
	mk(med, "FishBody", "Cylinder", V3(0.1, 0.72, 0.72), CF(mx - 0.13, my, mz - 0.12) * AXIS_Z, ORANGE).CastShadow = false
	mk(med, "FishTail", "Block", V3(0.38, 0.38, 0.08), CF(mx + 0.32, my, mz - 0.12) * ANG(0, 0, PI / 4), ORANGE).CastShadow = false
	mk(med, "FishEye", "Cylinder", V3(0.06, 0.13, 0.13), CF(mx - 0.27, my + 0.1, mz - 0.16) * AXIS_Z, NAVY_DARK).CastShadow = false
	local bx2 = PLOT.center.X + (railLen * 0.5 - 1.05)
	mk(aq, "Badge", "Cylinder", V3(0.22, 1.5, 1.5), CF(bx2, my, mz) * AXIS_Z, BRASS, MAT.Metal)
	mk(aq, "BadgeRing", "Cylinder", V3(0.2, 1.8, 1.8), CF(bx2, my, mz + 0.06) * AXIS_Z, NAVY_DARK)
	for _, b in ipairs({ { -0.2, -0.22, 0.44 }, { 0.22, 0.05, 0.34 }, { -0.05, 0.36, 0.24 } }) do
		ball(aq, "BadgeBubble", b[3], V3(bx2 + b[1], my + b[2], mz - 0.08), AQUA, MAT.Neon)
	end

	-- title plaque on two posts above the rail, readable from the plot and from behind
	local plaqueY = TOP + 4.1
	local plaqueZ = railZ + 0.7
	for sx = -1, 1, 2 do
		box(aq, "PlaquePost", 0.3, plaqueY - TOP - 2.2, 0.3, PLOT.center.X + sx * 3.4, (plaqueY + TOP + 2.2) * 0.5, plaqueZ, WOOD_DARK, MAT.Wood)
	end
	box(aq, "PlaqueBack", 8.0, 1.55, 0.3, PLOT.center.X, plaqueY, plaqueZ, WOOD_DARK, MAT.Wood)
	for sz = -1, 1, 2 do
		local plaque = box(aq, (sz == -1) and "Plaque" or "PlaqueRear", 7.6, 1.2, 0.12, PLOT.center.X, plaqueY, plaqueZ + sz * 0.17, BRASS, MAT.Metal)
		faceText(plaque, (sz == -1) and Enum.NormalId.Front or Enum.NormalId.Back, 608, 96, opts.title or "MY AQUARIUM", NAVY_DARK)
		for sx = -1, 1, 2 do
			ball(aq, "PlaqueRivet", 0.24, V3(PLOT.center.X + sx * 3.55, plaqueY, plaqueZ + sz * 0.22), NAVY_DARK)
		end
	end

	if not opts.shell then
		folder(pier, "Exhibits")
	end
	return aq
end


----------------------------------------------------------------------------------------
-- (phase 23) THE GLASS AQUARIUM (Config.layout.aquariumStyle == "glass", the owner's try-out): a
-- walk-in glass room ON the plot instead of the tank under the glass floor, built by the child
-- ModuleScript PierBuilder.GlassAquarium (its own script: the 200,000-character limit) with this
-- module's helpers. Same contract as the classic tank: Aquarium (PrimaryPart Water, attribute
-- Style = "glass"), Aquarium.Plates.Plate<i>, Aquarium.Medallion.Face, Aquarium.Hatch.Cover and the
-- Exhibits folder; see that module's header.
----------------------------------------------------------------------------------------
local function buildGlassAquarium(pier)
	local module = script:FindFirstChild("GlassAquarium")
	if not module then
		error("PierBuilder.GlassAquarium is missing", 0)
	end
	local build = require(module)
	return build(pier, {
		newModel = newModel, GLASS = GLASS, HATCH = HATCH, rgb = rgb, FENCE_LOOK = FENCE_LOOK, MAT = MAT, box = box, mk = mk, pole = pole, ball = ball, V3 = V3, CF = CF, ANG = ANG, PI = PI, AXIS_Y = AXIS_Y, AXIS_Z = AXIS_Z, WHITE = WHITE, TOP = TOP, pointLight = pointLight, AQUA = AQUA, ROCK = ROCK, ROCK_DARK = ROCK_DARK, PINK_A = PINK_A, PINK_B = PINK_B, PINK_C = PINK_C, WOOD_DARK = WOOD_DARK, GOLD = GOLD, CREAM = CREAM, tube = tube, disc = disc, starfish = starfish, WEED_DARK = WEED_DARK, ghost = ghost, emitter = emitter, BRASS = BRASS, PLOT = PLOT, PLATE_COUNT = PLATE_COUNT, PLATE_PITCH = PLATE_PITCH, folder = folder, Config = Config, plateHome = plateHome, PLATE_OFF = PLATE_OFF, surfaceGui = surfaceGui, label = label, NAVY_DARK = NAVY_DARK, FONT_BIG = FONT_BIG, ORANGE = ORANGE, faceText = faceText,
	})
end

----------------------------------------------------------------------------------------
-- bait stall: counter facing -X, striped awning, BAIT SHOP sign, the twelve foods on two shelves
----------------------------------------------------------------------------------------
-- Phase 9 (Bait Shop): the twelve foods in catalog order with their catalog colours. Look data
-- only: nothing here reads Config.tuning.baits (the old five-rung ladder is gone). The icons come
-- from ReplicatedStorage.BaitCage (optional: without it, or without an uploaded image, a card
-- shows the food's name instead).
local STALL = {
	foods = {
		{ id = "bread_bite", name = "Bread Bite", hex = "FFAF36" },
		{ id = "reef_shrimp", name = "Reef Shrimp", hex = "FF6A48" },
		{ id = "kelp_roll", name = "Kelp Roll", hex = "80EA44" },
		{ id = "glow_rings", name = "Glow Rings", hex = "BA7EFF" },
		{ id = "lantern_roe", name = "Lantern Roe", hex = "FFBE24" },
		{ id = "crown_claw", name = "Crown Claw", hex = "FF4C4E" },
		{ id = "abyss_tuna", name = "Abyss Tuna", hex = "FF378B" },
		{ id = "lava_lobster", name = "Lava Lobster", hex = "FF6A17" },
		{ id = "frost_snail", name = "Frost Snail", hex = "50CCFF" },
		{ id = "trident_sushi", name = "Trident Sushi", hex = "FFD331" },
		{ id = "voidberry", name = "Voidberry", hex = "C464FF" },
		{ id = "cosmic_starfruit", name = "Cosmic Starfruit", hex = "4DFDEF" },
	},
	kit = nil, -- ReplicatedStorage.BaitCage (icon ids), when it is usable
	wormPink = rgb(236, 124, 140),
	cardDark = rgb(16, 30, 58),
	iconDim = rgb(110, 124, 150),
	FRAME = 0.72, -- a food's colour frame; FRAME_LIT while it is the equipped one
	FRAME_LIT = 0.79, -- (the foods stand 0.8 apart)
}
do
	local module = ReplicatedStorage:FindFirstChild("BaitCage")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok and type(result) == "table" and type(result.row) == "function" and type(result.icon) == "function" then
			STALL.kit = result
		end
	end
end

-- image, ImageRectOffset, ImageRectSize of a food's icon, or nil (then the card shows the name)
function STALL.icon(id)
	local kit = STALL.kit
	if not kit then
		return nil
	end
	local ok, image, offset, size = pcall(function()
		return kit.icon(kit.row(id))
	end)
	if ok and type(image) == "string" and typeof(offset) == "Vector2" and typeof(size) == "Vector2" then
		return image, offset, size
	end
	return nil
end

local function buildShop(pier)
	local shop = newModel(pier, "Shop")
	-- phase 14: the stall is BUILT in its old frame (counter facing -X, counter point A) and, when
	-- it is finished, stood at Config.layout.shop.counter and turned by Config.layout.shop.yaw
	-- (-PI/2: the counter faces -Z, the walkway). See the end of this function.
	local A = V3(9.6, SHOP.counter.Y, 23)
	-- (phase 18) built without the lot's offset: the finished stall is turned about its own counter
	-- point first and moved to the lot afterwards (the end of this function)
	unshifted(function()
		local zc = A.Z
		local xf = A.X + 0.55 -- counter front face
		local xb = xf + 5.0 -- back wall
		local hw = 2.75 -- half width along Z
		local counterTop = A.Y - 0.15

		box(shop, "Floor", xb - xf + 0.7, 0.14, hw * 2 + 0.4, (xf + xb) * 0.5 + 0.15, TOP + 0.07, zc, WOOD_DARK, MAT.WoodPlanks)

		-- counter: navy body with cream / orange boards on the front, chunky wooden top
		local bodyH = counterTop - 0.25 - TOP
		box(shop, "CounterBody", 1.1, bodyH, hw * 2 - 0.5, xf + 0.55, TOP + bodyH * 0.5, zc, NAVY, nil, true)
		for i = -2, 2 do
			box(shop, "CounterBoard", 0.1, bodyH - 0.5, 0.82, xf - 0.02, TOP + bodyH * 0.5, zc + i * 0.98, (i % 2 == 0) and CREAM or ORANGE).CastShadow = false
		end
		box(shop, "CounterKick", 1.2, 0.3, hw * 2 - 0.4, xf + 0.55, TOP + 0.15, zc, NAVY_DARK)
		local counter = box(shop, "Counter", 1.8, 0.25, hw * 2 + 0.2, xf + 0.45, counterTop - 0.125, zc, WOOD_LIGHT, MAT.Wood, true)
		box(shop, "CounterTrim", 0.12, 0.16, hw * 2 + 0.24, xf - 0.46, counterTop - 0.125, zc, BRASS, MAT.Metal)
		shop.PrimaryPart = counter
		-- phase 9: the client puts the Bait Shop's prompt on the part with this tag
		pcall(function()
			game:GetService("CollectionService"):AddTag(counter, "BaitStall")
		end)

		-- frame: four posts, back wall, low side walls
		local frontTop, backTop = TOP + 6.5, TOP + 7.9
		for sz = -1, 1, 2 do
			local z = zc + sz * (hw - 0.1)
			box(shop, "Post", 0.46, frontTop - TOP, 0.46, xf + 0.25, (frontTop + TOP) * 0.5, z, WOOD, MAT.Wood)
			box(shop, "Post", 0.46, backTop - TOP, 0.46, xb, (backTop + TOP) * 0.5, z, WOOD, MAT.Wood)
			box(shop, "PostFoot", 0.8, 0.5, 0.8, xf + 0.25, TOP + 0.25, z, NAVY_DARK)
			box(shop, "SideWall", xb - xf - 1.1, 2.3, 0.24, (xf + xb) * 0.5 + 0.55, TOP + 1.15, z, NAVY, nil, true)
			box(shop, "SideRail", xb - xf - 0.9, 0.2, 0.4, (xf + xb) * 0.5 + 0.55, TOP + 2.4, z, WOOD_LIGHT, MAT.Wood)
			strut(shop, "RoofBeam", V3(xf - 0.9, frontTop - 0.18, z), V3(xb + 0.4, backTop + 0.12, z), 0.3, 0.3, WOOD_DARK, MAT.Wood)
		end
		box(shop, "BackWall", 0.3, 6.9, hw * 2 - 0.2, xb + 0.1, TOP + 3.45, zc, NAVY, nil, true)
		for i = -2, 2 do
			box(shop, "BackSeam", 0.06, 6.7, 0.06, xb - 0.07, TOP + 3.45, zc + i * 1.05 + 0.52, NAVY_DARK).CastShadow = false
		end

		-- striped awning sloping down toward the customers, with a scalloped valance
		local n = 8
		local total = hw * 2 + 1.3
		local sw = total / n
		local frontX = xf - 1.25
		for i = 1, n do
			local z = zc - total * 0.5 + (i - 0.5) * sw
			local col = (i % 2 == 0) and CREAM or ORANGE
			strut(shop, "Awning", V3(frontX, frontTop, z), V3(xb + 0.6, backTop + 0.3, z), sw, 0.16, col, MAT.SmoothPlastic)
			box(shop, "Valance", 0.12, 0.5, sw, frontX, frontTop - 0.3, z, col, MAT.SmoothPlastic).CastShadow = false
			mk(shop, "Scallop", "Cylinder", V3(0.1, sw, sw), CF(frontX, frontTop - 0.55, z), col, MAT.SmoothPlastic).CastShadow = false
		end

		-- the sign: stands on the awning's front edge, text face = Left (-X, toward the plot)
		local signY = frontTop + 1.35
		local signX = frontX + 0.5
		box(shop, "SignFrame", 0.3, 2.0, 6.3, signX + 0.06, signY, zc, NAVY)
		local sign = box(shop, "Sign", 0.3, 1.6, 5.9, signX - 0.04, signY, zc, CREAM)
		faceText(sign, Enum.NormalId.Left, 590, 160, "BAIT SHOP", NAVY)
		for sz = -1, 1, 2 do
			box(shop, "SignLeg", 0.24, 0.5, 0.24, signX, frontTop + 0.25, zc + sz * 2.4, NAVY)
			ball(shop, "SignCap", 0.5, V3(signX + 0.06, signY + 1.2, zc + sz * 3.0), BRASS, MAT.Metal)
			-- little orange fish on each end of the frame top
			local fz = zc + sz * 1.7
			mk(shop, "SignFish", "Cylinder", V3(0.2, 0.7, 0.7), CF(signX, signY + 1.3, fz), ORANGE)
			mk(shop, "SignFishTail", "Block", V3(0.18, 0.44, 0.44), CF(signX, signY + 1.3, fz + sz * 0.5) * ANG(PI / 4, 0, 0), ORANGE)
			ball(shop, "SignFishEye", 0.16, V3(signX - 0.1, signY + 1.4, fz - sz * 0.14), NAVY_DARK)
		end

		-- display shelves with the twelve foods (PierBuilder.setBait lights the equipped one): foods
		-- 1..6 on the lower shelf, 7..12 on the upper one. Per food: a frame in its catalog colour
		-- (Neon and bigger while equipped), a dark card with its icon (or its name), a name tag.
		local shelfY = { TOP + 2.9, TOP + 3.95 }
		box(shop, "Shelf", 1.0, 0.18, hw * 2 - 0.5, xb - 0.5, shelfY[1] - 0.09, zc, WOOD_LIGHT, MAT.Wood)
		box(shop, "ShelfUpper", 0.8, 0.18, hw * 2 - 0.5, xb - 0.4, shelfY[2] - 0.09, zc, WOOD_LIGHT, MAT.Wood)
		box(shop, "ShelfTop", 0.8, 0.16, hw * 2 - 0.5, xb - 0.4, TOP + 5.6, zc, WOOD_LIGHT, MAT.Wood)
		local baits = folder(shop, "Baits")
		for i, look in ipairs(STALL.foods) do
			local row = (i <= 6) and 1 or 2
			local m = newModel(baits, "Bait" .. i)
			m:SetAttribute("FoodId", look.id)
			local z = zc + (((i - 1) % 6) - 2.5) * 0.8
			local x = xb - ((row == 1) and 0.62 or 0.42)
			local y = shelfY[row] + 0.42
			local color = Color3.fromHex(look.hex)
			local frame = box(m, "Frame", 0.06, STALL.FRAME, STALL.FRAME, x + 0.05, y, z, color)
			frame.CastShadow = false
			m.PrimaryPart = frame
			local lamp = pointLight(frame, color, 1.2, 6)
			lamp.Enabled = false
			local card = box(m, "Card", 0.08, 0.6, 0.6, x, y, z, STALL.cardDark)
			card.CastShadow = false
			local gui = surfaceGui(card, Enum.NormalId.Left, 120, 120)
			gui.LightInfluence = 0.1 -- the icons stay readable in the awning's shade
			local image, offset, size = STALL.icon(look.id)
			if image then
				local icon = Instance.new("ImageLabel")
				icon.Name = "Icon"
				icon.BackgroundTransparency = 1
				icon.BorderSizePixel = 0
				icon.Position = UDim2.new(0.05, 0, 0.05, 0)
				icon.Size = UDim2.new(0.9, 0, 0.9, 0)
				icon.ScaleType = Enum.ScaleType.Fit
				icon.ImageRectOffset = offset
				icon.ImageRectSize = size
				icon.Image = image
				icon.Parent = gui
			else
				label(gui, "Text", look.name, UDim2.new(0.06, 0, 0.12, 0), UDim2.new(0.88, 0, 0.76, 0), color, FONT_SMALL)
			end
			local tag = box(m, "Tag", 0.08, 0.24, 0.74, xb - ((row == 1) and 1.02 or 0.82), shelfY[row] - 0.09, z, CREAM)
			tag.CastShadow = false
			faceText(tag, Enum.NormalId.Left, 148, 48, look.name, NAVY_DARK)
		end
		-- upper shelf: bobbers and a reel
		for i = -1, 1 do
			local z = zc + i * 1.5 - 0.4
			ball(shop, "Bobber", 0.5, V3(xb - 0.45, TOP + 5.93, z), CREAM)
			disc(shop, "BobberBand", xb - 0.45, TOP + 6.0, z, 0.52, 0.18, ORANGE).CastShadow = false
			pole(shop, "BobberStem", xb - 0.45, TOP + 6.1, TOP + 6.4, z, 0.1, NAVY_DARK).CastShadow = false
		end
		mk(shop, "Reel", "Cylinder", V3(0.3, 0.8, 0.8), CF(xb - 0.45, TOP + 6.08, zc + 2.0) * AXIS_Z, STEEL_DARK, MAT.Metal)
		mk(shop, "ReelHub", "Cylinder", V3(0.36, 0.34, 0.34), CF(xb - 0.45, TOP + 6.08, zc + 2.0) * AXIS_Z, BRASS, MAT.Metal)

		-- counter dressing: worm bucket, tackle box, a bell
		local bz = zc + 1.95
		pole(shop, "Bucket", xf + 0.5, counterTop, counterTop + 0.75, bz, 0.85, STEEL, MAT.Metal)
		disc(shop, "BucketRim", xf + 0.5, counterTop + 0.75, bz, 0.95, 0.1, STEEL_DARK, MAT.Metal)
		disc(shop, "BucketDirt", xf + 0.5, counterTop + 0.72, bz, 0.74, 0.1, rgb(92, 62, 44))
		for i = 0, 2 do
			ball(shop, "Worm", 0.24, V3(xf + 0.4 + i * 0.12, counterTop + 0.84, bz - 0.14 + i * 0.14), STALL.wormPink)
		end
		local tz = zc - 1.9
		box(shop, "Tackle", 0.7, 0.46, 1.0, xf + 0.5, counterTop + 0.23, tz, ORANGE)
		box(shop, "TackleLid", 0.74, 0.14, 1.04, xf + 0.5, counterTop + 0.5, tz, ORANGE_DARK)
		box(shop, "TackleLatch", 0.08, 0.2, 0.24, xf + 0.13, counterTop + 0.36, tz, BRASS, MAT.Metal)
		box(shop, "TackleHandle", 0.12, 0.12, 0.5, xf + 0.5, counterTop + 0.63, tz, NAVY_DARK)
		disc(shop, "BellBase", xf + 0.35, counterTop + 0.05, zc - 0.85, 0.5, 0.1, NAVY_DARK)
		ball(shop, "Bell", 0.42, V3(xf + 0.35, counterTop + 0.2, zc - 0.85), BRASS, MAT.Metal)

		-- lantern under the awning corner, rods leaning on the side, life ring and crate
		box(shop, "LanternArm", 0.9, 0.14, 0.14, xf - 0.1, frontTop - 0.6, zc - hw + 0.1, BRASS, MAT.Metal)
		lantern(shop, V3(xf - 0.45, frontTop - 1.25, zc - hw + 0.1), true)
		local sideZ = zc + hw + 0.3
		tube(shop, "Rod", V3(xf + 1.6, TOP, sideZ + 0.5), V3(xb - 0.3, TOP + 7.3, sideZ), 0.14, WOOD_DARK, MAT.Wood)
		tube(shop, "Rod", V3(xf + 2.6, TOP, sideZ + 0.7), V3(xb - 0.1, TOP + 6.4, sideZ + 0.05), 0.12, rgb(40, 44, 58))
		mk(shop, "RodReel", "Cylinder", V3(0.2, 0.5, 0.5), CF(xf + 2.2, TOP + 1.3, sideZ + 0.42) * AXIS_Z, BRASS, MAT.Metal)
		-- life ring on the seaward side wall
		local ringCF = CF((xf + xb) * 0.5 + 0.6, TOP + 1.3, zc - hw - 0.24)
		ring(shop, "LifeRing", ringCF, 0.8, 12, 0.36, ORANGE)
		for i = 0, 3 do
			local a = i * PI / 2 + PI / 4
			mk(shop, "LifeBand", "Block", V3(0.5, 0.42, 0.42), ringCF * ANG(0, 0, a) * CF(0.8, 0, 0), CREAM).CastShadow = false
		end
		crate(shop, xb - 0.9, TOP, zc - hw - 1.3, 1.5, 0.2, WOOD_LIGHT)
	end)
	-- phase 14: stand the finished stall where Config.layout.shop puts it (see the top of this function)
	local move = CF(SHOP.counter.X, 0, SHOP.counter.Z) * ANG(0, tonumber(SHOP.yaw) or 0, 0) * CF(-A.X, 0, -A.Z)
	for _, d in ipairs(shop:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CFrame = move * d.CFrame + OFF
		end
	end
	shop:SetAttribute("Bait", 0)
end

----------------------------------------------------------------------------------------
-- walk-on pads (phase 10): three glowing green circles per lot. Standing on one opens
-- what it lies in front of: the client decides that (StarterPlayerScripts.Ocean.Pads); nothing
-- on the server listens. Pier<k>.Pads holds one flat part per pad (PadBait, PadGym, PadTank) with
-- the CollectionService tag "OceanPad" and the attributes
--   Kind        "bait" | "gym" | "tank"
--   Radius      studs, flat distance from the part's centre
--   Shown       how it starts: the aquarium's pad stays dark until a catch is carried
--   Label       the text of its floating label
--   DashRadius  radius of the inner ring of dashes (the client turns them)
--   Hold / HoldRadius (gym only; Hold is a WORLD point on this lot)  once on the pad, the player still counts as on it while within
--               HoldRadius of Hold: the floor under the bar, where the pull-up show hangs the avatar
--   OwnerUserId the lot's owner (PierBuilder.setOwner / setStallOwner; 0 on a vacant lot)
-- Its look hangs under it: Ring (neon segments), Dash, Halo, Mid, Core, Sparkles (emitters Rise
-- and Burst), Light, Label (BillboardGui). Every visible part stores BaseT, its transparency
-- when the pad is shown.
----------------------------------------------------------------------------------------
local PADS = {
	GREEN = rgb(64, 255, 122),
	PALE = rgb(196, 255, 216),
	DEEP = rgb(10, 110, 58),
	SEG = 32, -- neon segments of the outer ring
	DASH = 10, -- dashes of the inner ring
}

-- where the pads lie (lot-local floor points) and how big they are. Phase 14: the bait pad and
-- the gym pad lie on the plaza sand in front of the plot, with the stall and the pull-up station
-- (both follow Config.layout.shop / .pullup); the aquarium's pad stays on the glass. All are far
-- from the lift station's ring (Station.FeetMarker) and clear of each other.
function PADS.layout()
	local stand = PULLUP.standPos
	local reach = tonumber(L.trainRadius) or 7 -- the server lets the gym be used this far from the bar
	local gymR = 2.1
	local gymAhead = math.clamp(reach - gymR - 0.7, gymR + 1.2, 4.2) -- its far edge stays inside `reach`
	-- the bait pad lies in front of the counter: 3.02 studs out from the counter point (0.55 of
	-- air between the counter's trim and the pad's rim), along the way the counter faces (-X
	-- turned by Config.layout.shop.yaw)
	local shopYaw = tonumber(SHOP.yaw) or 0
	local shopFront = V3(-math.cos(shopYaw), 0, math.sin(shopYaw))
	local hatchOuter = HATCH.radius + 1.3 -- (the old brass rim round the hatch: the pad keeps its place)
	return {
		{ kind = "bait", name = "PadBait", label = "BAIT SHOP", radius = 2.5, shown = true,
			pos = V3(SHOP.counter.X, TOP, SHOP.counter.Z) + shopFront * 3.02 },
		{ kind = "gym", name = "PadGym", label = "PULL-UPS", radius = gymR, shown = true,
			pos = V3(stand.X, TOP, stand.Z - gymAhead), hold = V3(stand.X, TOP, stand.Z), holdRadius = 2.6 },
		{ kind = "tank", name = "PadTank", label = "AQUARIUM", radius = 2.6, shown = false,
			pos = (GLASS and tonumber(GLASS.padZ)) and V3(HATCH.center.X, TOP, GLASS.padZ) or V3(HATCH.center.X, TOP, HATCH.center.Z - hatchOuter - 1.1 - 2.6) }, -- (phase 23: the glass room's hatch is in its lid: the pad lies before the gate)
	}
end

function PADS.build(pier)
	local pads = folder(pier, "Pads")
	local CollectionService = game:GetService("CollectionService")
	for _, def in ipairs(PADS.layout()) do
		local R = def.radius
		local c = def.pos
		local shown = def.shown == true
		-- a visible piece: remembers its transparency, starts dark on a hidden pad
		local function lit(part, t)
			part:SetAttribute("BaseT", t)
			part.Transparency = shown and t or 1
			part.CastShadow = false
			return part
		end

		-- the pad: a flat disc of soft light lying on the floor (above the brass floor strips)
		local pad = lit(mk(pads, def.name, "Cylinder", V3(0.05, R * 2, R * 2), CF(c.X, c.Y + 0.027, c.Z) * AXIS_Y, PADS.GREEN, MAT.Neon), 0.86)
		pad:SetAttribute("Kind", def.kind)
		pad:SetAttribute("Radius", R)
		pad:SetAttribute("Shown", shown)
		pad:SetAttribute("Label", def.label)
		pad:SetAttribute("DashRadius", R * 0.7)
		if def.hold then
			pad:SetAttribute("Hold", def.hold + OFF)
			pad:SetAttribute("HoldRadius", def.holdRadius)
		end

		-- soft inner glow: two smaller, paler discs; a faint halo spills over the rim
		lit(mk(pad, "Halo", "Cylinder", V3(0.044, R * 2 + 1.2, R * 2 + 1.2), CF(c.X, c.Y + 0.024, c.Z) * AXIS_Y, PADS.GREEN, MAT.Neon), 0.94)
		lit(mk(pad, "Mid", "Cylinder", V3(0.05, R * 1.3, R * 1.3), CF(c.X, c.Y + 0.033, c.Z) * AXIS_Y, PADS.GREEN, MAT.Neon), 0.84)
		lit(mk(pad, "Core", "Cylinder", V3(0.05, R * 0.6, R * 0.6), CF(c.X, c.Y + 0.039, c.Z) * AXIS_Y, PADS.PALE, MAT.Neon), 0.8)

		-- the ring: neon segments whose outer edge is the pad's radius
		local ringW, ringH = 0.34, 0.14
		local segLen = 2 * PI * R / PADS.SEG * 1.03
		for i = 0, PADS.SEG - 1 do
			local turn = CF(c.X, 0, c.Z) * ANG(0, i * 2 * PI / PADS.SEG, 0)
			lit(mk(pad, "Ring", "Block", V3(segLen, ringH, ringW), turn * CF(0, c.Y + ringH * 0.5, R - ringW * 0.5), PADS.GREEN, MAT.Neon), 0)
		end
		-- inner ring of dashes
		local dashR = R * 0.7
		local dashLen = 2 * PI * dashR / (PADS.DASH * 2)
		for i = 0, PADS.DASH - 1 do
			local angle = i * 2 * PI / PADS.DASH
			local dash = lit(mk(pad, "Dash", "Block", V3(dashLen, 0.05, 0.1), CF(c.X, 0, c.Z) * ANG(0, angle, 0) * CF(0, c.Y + 0.07, dashR), PADS.PALE, MAT.Neon), 0.25)
			dash:SetAttribute("Angle", angle)
		end

		-- slowly rising sparkles (and a burst the client fires when the player steps in)
		local host = ghost(pad, "Sparkles", V3(c.X, c.Y + 0.15, c.Z), V3(R * 1.24, 0.1, R * 1.24))
		local rise = emitter(host, {
			Rate = 7,
			Lifetime = NumberRange.new(1.7, 2.7),
			Speed = NumberRange.new(0.55, 1.15),
			SpreadAngle = Vector2.new(9, 9),
			EmissionDirection = Enum.NormalId.Top,
			Acceleration = V3(0, 0.2, 0),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-40, 40),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.2, 0.24),
				NumberSequenceKeypoint.new(1, 0.04),
			}),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.15, 0.1),
				NumberSequenceKeypoint.new(0.7, 0.3),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Color = ColorSequence.new(PADS.PALE, PADS.GREEN),
			LightEmission = 0.9,
			LightInfluence = 0,
			Enabled = shown,
		})
		rise.Name = "Rise"
		local burst = emitter(host, {
			Rate = 0,
			Lifetime = NumberRange.new(0.5, 0.95),
			Speed = NumberRange.new(3.2, 6.5),
			SpreadAngle = Vector2.new(38, 38),
			EmissionDirection = Enum.NormalId.Top,
			Acceleration = V3(0, -6, 0),
			Drag = 1.5,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-120, 120),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.34),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(0.6, 0.3),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Color = ColorSequence.new(WHITE, PADS.GREEN),
			LightEmission = 1,
			LightInfluence = 0,
			Enabled = false,
		})
		burst.Name = "Burst"
		local light = pointLight(host, PADS.GREEN, 0.9, R * 3.4)
		light.Enabled = shown

		-- small floating label
		local board = Instance.new("BillboardGui")
		board.Name = "Label"
		board.Adornee = host -- (not the pad: its disc is turned on its side, and the offset follows the adornee)
		board.Size = UDim2.new(5.4, 0, 1.2, 0)
		board.StudsOffsetWorldSpace = V3(0, 2.95, 0)
		board.AlwaysOnTop = false
		board.LightInfluence = 0
		board.MaxDistance = 90
		board.Enabled = shown
		local text = label(board, "Text", def.label, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 0.84, 0), WHITE, FONT_BIG)
		text.TextStrokeColor3 = PADS.DEEP
		text.TextStrokeTransparency = 0.1
		local bar = Instance.new("Frame")
		bar.Name = "Bar"
		bar.AnchorPoint = Vector2.new(0.5, 1)
		bar.Position = UDim2.new(0.5, 0, 1, 0)
		bar.Size = UDim2.new(0.34, 0, 0.09, 0)
		bar.BackgroundColor3 = PADS.GREEN
		bar.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = bar
		bar.Parent = board
		board.Parent = pad

		pcall(function()
			CollectionService:AddTag(pad, "OceanPad")
		end)
	end
	return pads
end

----------------------------------------------------------------------------------------
-- coral arch tease far out at sea (hidden until setCoralTease(true))
----------------------------------------------------------------------------------------
local function buildCoralTease(pier)
	local tease = newModel(pier, "CoralTease")
	local z = -70
	local function piece(name, shape, size, cf, color)
		local p = mk(tease, name, shape, size, cf, color)
		p.Transparency = 1
		p.CastShadow = false
		return p
	end
	local left = piece("PillarL", "Block", V3(4.5, 10, 4), CF(-8.5, 2.5, z), PINK_A)
	tease.PrimaryPart = left
	piece("PillarR", "Block", V3(4.5, 10, 4), CF(8.5, 2.5, z), PINK_A)
	piece("ShoulderL", "Block", V3(4.5, 3.4, 3.6), CF(-6.4, 8.6, z) * ANG(0, 0, -0.5), PINK_B)
	piece("ShoulderR", "Block", V3(4.5, 3.4, 3.6), CF(6.4, 8.6, z) * ANG(0, 0, 0.5), PINK_B)
	piece("Top", "Block", V3(9, 3, 3.4), CF(0, 10.7, z), PINK_A)
	piece("NubA", "Ball", V3(3, 3, 3), CF(-9.6, 8.4, z), PINK_C)
	piece("NubB", "Ball", V3(2.4, 2.4, 2.4), CF(10, 8, z), PINK_C)
	piece("NubC", "Ball", V3(2.2, 2.2, 2.2), CF(2.6, 12.6, z), PINK_B)
	piece("Branch", "Block", V3(1.4, 3.6, 1.4), CF(-3.4, 13, z) * ANG(0, 0, 0.35), PINK_C)
	tease:SetAttribute("Visible", false)
end

----------------------------------------------------------------------------------------
-- the plot's name sign (phase 14): ONE small board on a post on the plaza side of the gate
-- (Config.layout.plotSign), instead of the big "YOUR PLOT" board over the gate. Pier<k>.PlotSign:
-- Board (SurfaceGuis Gui / GuiBack, each with the TextLabel "Text"), Frame, Post, Foot, Cap.
-- Whose plot it is (phase 18): PierBuilder.setOwner(k, userId, displayName) says so; a vacant lot
-- carries its stand-in neighbour's name. setPlotName(text) overrides either until setOwner is
-- called again. (A server from before phase 18 never says: see PLOT_SIGN.refresh.)
----------------------------------------------------------------------------------------
-- (phase 26) THE AQUARIUM'S OWNER SIGN: the plaque on the aquarium's front (Aquarium.Plaque, and the
-- classic tank's Aquarium.PlaqueRear) shows the lot owner's avatar headshot and "<DisplayName>'s
-- Aquarium"; a lot without an owner shows a plain "Aquarium" with no picture. Redrawn with the name
-- sign (PLOT_SIGN.write: build, claim, owner change, leave, clear). Studio test players (id <= 0)
-- get no picture. Only the Roblox display name is shown (Roblox filters it); never other text.
local AQ_SIGN = {}

-- the current lot's owner: userId for a picture (nil: none) and the plaque's text
function AQ_SIGN.content()
	local lot = CUR
	if not lot.owner then
		return nil, "Aquarium"
	end
	local name = lot.ownerName
	if type(name) ~= "string" or name == "" then
		local player = game:GetService("Players"):GetPlayerByUserId(lot.owner)
		name = player and ((player.DisplayName ~= "" and player.DisplayName) or player.Name) or "Player"
	end
	local id = tonumber(lot.owner)
	return (id and id > 0 and id == math.floor(id)) and id or nil, name .. "'s Aquarium"
end

function AQ_SIGN.draw(part, face, id, text)
	for _, old in ipairs(part:GetChildren()) do
		if old:IsA("SurfaceGui") then
			old:Destroy()
		end
	end
	local gui = surfaceGui(part, face, 608, 96, "OwnerSign")
	local x0 = 18
	if id then
		local pic = Instance.new("ImageLabel")
		pic.Name = "Headshot"
		pic.Size = UDim2.fromOffset(80, 80)
		pic.Position = UDim2.fromOffset(16, 8)
		pic.BackgroundColor3 = CREAM
		pic.BorderSizePixel = 0
		pic.ScaleType = Enum.ScaleType.Crop
		pic.Image = "rbxthumb://type=AvatarHeadShot&id=" .. string.format("%d", id) .. "&w=150&h=150"
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = pic
		local stroke = Instance.new("UIStroke")
		stroke.Color = AQUA
		stroke.Thickness = 3
		stroke.Parent = pic
		pic.Parent = gui
		x0 = 110
	end
	local avail = 608 - x0 - 16
	local l = label(gui, "Text", text, UDim2.fromOffset(x0, 8), UDim2.fromOffset(avail, 80), NAVY_DARK)
	-- a fixed size that fits (TextScaled on a server-built SurfaceGui came out tiny): the biggest of
	-- 60 .. 22 px that fits the width; a still longer name is cut with "..."
	l.TextScaled = false
	l.TextWrapped = false
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.TextXAlignment = id and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
	local size = 60
	pcall(function()
		local TextService = game:GetService("TextService")
		while size > 22 and TextService:GetTextSize(text, size, l.Font, Vector2.new(10000, 1000)).X > avail do
			size = size - 2
		end
	end)
	l.TextSize = size
	return gui
end

function AQ_SIGN.refresh()
	local aq = find("Aquarium")
	if not aq then
		return
	end
	local id, text = AQ_SIGN.content()
	for _, pf in ipairs({ { "Plaque", Enum.NormalId.Front }, { "PlaqueRear", Enum.NormalId.Back } }) do
		local part = aq:FindFirstChild(pf[1])
		if part and part:IsA("BasePart") then
			AQ_SIGN.draw(part, pf[2], id, text)
		end
	end
end

local PLOT_SIGN = {
	default = "YOUR PLOT",
	empty = "EMPTY PLOT", -- a vacant lot whose stand-in is an empty plot
	width = 4.6, -- studs: the board (4.9 with its frame; the whole sign is 3.65 tall)
	height = 1.3,
	-- (phase 18) what a lot's sign says is kept per lot (LOTS[k].signTold / .signLast); the rest
	-- is the old rule of a legacy lot 1 (PLOT_SIGN.refresh)
	order = {}, -- [userId] = arrival number
	count = 0,
	watching = false,
}

local function buildPlotSign(pier)
	local at = (typeof(L.plotSign) == "Vector3") and L.plotSign or V3(6.2, TOP, 13)
	local m = newModel(pier, "PlotSign")
	local w, h = PLOT_SIGN.width, PLOT_SIGN.height
	local boardY = TOP + 2.5
	local postTop = boardY - h * 0.5 - 0.15
	box(m, "Foot", 1.1, 0.24, 1.1, at.X, TOP + 0.12, at.Z, WOOD_DARK, MAT.Wood)
	box(m, "Post", 0.4, postTop - TOP, 0.4, at.X, (postTop + TOP) * 0.5, at.Z, WOOD_DARK, MAT.Wood, true)
	box(m, "Frame", w + 0.3, h + 0.3, 0.2, at.X, boardY, at.Z, WOOD_DARK, MAT.Wood)
	local board = box(m, "Board", w, h, 0.3, at.X, boardY, at.Z, CREAM)
	m.PrimaryPart = board
	ball(m, "Cap", 0.4, V3(at.X, boardY + h * 0.5 + 0.3, at.Z), WOOD_DARK, MAT.Wood)
	-- Front = -Z (the walkway and the sea), Back = +Z (the plot)
	faceText(board, Enum.NormalId.Front, 460, 130, PLOT_SIGN.default, NAVY, "Gui", "Text")
	faceText(board, Enum.NormalId.Back, 460, 130, PLOT_SIGN.default, NAVY, "GuiBack", "Text")
end

function PLOT_SIGN.write(text)
	pcall(AQ_SIGN.refresh) -- (phase 26) the aquarium's owner sign follows the name sign
	local board = find("PlotSign", "Board")
	if not board then
		return
	end
	for _, guiName in ipairs({ "Gui", "GuiBack" }) do
		local gui = board:FindFirstChild(guiName)
		local textLabel = gui and gui:FindFirstChild("Text")
		if textLabel then
			textLabel.Text = tostring(text)
		end
	end
end

function PLOT_SIGN.ownerText(player)
	local name = player.DisplayName
	if type(name) ~= "string" or name == "" then
		name = player.Name
	end
	return name .. "'s Plot"
end

-- the text of a vacant lot's sign: its stand-in neighbour's name
function PLOT_SIGN.standInText(lot)
	local persona = STANDINS[lot.k]
	if persona and not persona.empty and type(persona.owner) == "string" and persona.owner ~= "" then
		return persona.owner .. "'s Plot"
	end
	return PLOT_SIGN.empty
end

-- writes the current lot's sign: the text setPlotName gave, else the owner's name, else (vacant)
-- the stand-in's name. Lot 1 under a server from before phase 18 (lot.legacy) keeps the old rule:
-- the player who has been here longest (`leaving` is on the way out).
function PLOT_SIGN.refresh(leaving)
	local lot = CUR
	if lot.signTold then
		if lot.signLast then
			PLOT_SIGN.write(lot.signLast)
		end
		return
	end
	if lot.owner then
		local name = lot.ownerName
		if type(name) ~= "string" or name == "" then
			local player = game:GetService("Players"):GetPlayerByUserId(lot.owner)
			if player then
				PLOT_SIGN.write(PLOT_SIGN.ownerText(player))
				return
			end
			name = "Player"
		end
		PLOT_SIGN.write(name .. "'s Plot")
		return
	end
	if not lot.legacy then
		PLOT_SIGN.write(lot.standIn and PLOT_SIGN.standInText(lot) or PLOT_SIGN.default)
		return
	end
	local first = nil
	for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
		if player ~= leaving then
			local at = PLOT_SIGN.order[player.UserId]
			if not at then
				PLOT_SIGN.count = PLOT_SIGN.count + 1
				at = PLOT_SIGN.count
				PLOT_SIGN.order[player.UserId] = at
			end
			if first == nil or at < PLOT_SIGN.order[first.UserId] then
				first = player
			end
		end
	end
	PLOT_SIGN.write(first and PLOT_SIGN.ownerText(first) or PLOT_SIGN.default)
end

-- called by build(): (once, in a running game only) starts following who comes and goes, for the
-- old rule of a legacy lot 1 (see PLOT_SIGN.refresh). A lot with an owner or a stand-in never
-- changes its sign here.
function PLOT_SIGN.watch()
	local running = false
	pcall(function()
		running = game:GetService("RunService"):IsRunning()
	end)
	if running and not PLOT_SIGN.watching then
		PLOT_SIGN.watching = true
		local Players = game:GetService("Players")
		local function legacyRefresh(leaving)
			local lot = LOTS[1]
			if lot.legacy and not lot.owner then
				pcall(runIn, lot, PLOT_SIGN.refresh, leaving)
			end
		end
		Players.PlayerAdded:Connect(function()
			legacyRefresh(nil)
		end)
		Players.PlayerRemoving:Connect(function(player)
			PLOT_SIGN.order[player.UserId] = nil
			legacyRefresh(player)
		end)
	end
end

local buildRecordPlaque -- (phase 22) the record plaque, defined with its API further down

-- builds the current lot's pier under `piers` (bare: no owner, no stand-in yet)
local function buildLot(piers)
	local lot = CUR
	-- every stage is isolated: one broken decoration must never leave the player without a floor
	local function stage(label, fn, ...)
		local ok, err = xpcall(fn, debug.traceback, ...)
		OFF = lot.offset
		if not ok then
			warn("[PierBuilder] lot " .. lot.k .. ": " .. label .. " failed: " .. tostring(err))
		end
	end

	local pier = newModel(piers, "Pier" .. lot.k)
	lot.pier = pier
	pier:SetAttribute("Lot", lot.k)
	pier:SetAttribute("OwnerUserId", 0)
	-- with StreamingEnabled the whole lot must always be present on every client: the client
	-- modules cache rest poses of these parts once. Guarded: optional nicety.
	pcall(function()
		pier.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	end)
	local decor = Instance.new("Folder")
	decor.Name = "Decor"

	stage("buildGround", buildGround, pier, decor)
	stage("buildSpawn", buildSpawn, pier)
	stage("buildStation", buildStation, pier)
	stage("buildTraining", buildTraining, pier)
	stage("buildAquarium", GLASS and buildGlassAquarium or buildAquarium, pier) -- (phase 23: the style)
	if GLASS then
		pier:SetAttribute("AquariumStyle", "glass")
	end
	stage("buildShop", buildShop, pier)
	stage("buildPads", PADS.build, pier)
	stage("buildPlotSign", buildPlotSign, pier)
	stage("buildRecordPlaque", buildRecordPlaque, pier) -- (phase 22)
	stage("buildCoralTease", buildCoralTease, pier)
	decor.Parent = pier
	if not pier:FindFirstChild("Exhibits") then
		folder(pier, "Exhibits")
	end
	return pier
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
local API = {} -- the per-lot functions: each works on the current lot (CUR)
local LOT_STATE = {} -- settle / clear / stand-in (defined after the setters they use)

function PierBuilder.build(parent)
	local offscreen = typeof(parent) == "Instance"
	local root = offscreen and parent or workspace
	local old = root:FindFirstChild("Ocean")
	while old do
		old:Destroy()
		old = root:FindFirstChild("Ocean")
	end
	if not offscreen then
		-- drop the template baseplate and its default spawn pad if they are still around
		local baseplate = workspace:FindFirstChild("Baseplate")
		if baseplate then
			baseplate:Destroy()
		end
		local defaultSpawn = workspace:FindFirstChild("SpawnLocation")
		if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
			defaultSpawn:Destroy()
		end
	end

	local ocean = Instance.new("Folder")
	ocean.Name = "Ocean"
	local piers = folder(ocean, "Piers")
	for k = 1, LOT_COUNT do
		local lot = LOTS[k]
		local ok, err = pcall(runIn, lot, buildLot, piers)
		if not ok then
			warn("[PierBuilder] lot " .. k .. " failed: " .. tostring(err))
		end
		-- what the lot shows: its owner's bare lot, or its stand-in neighbour
		ok, err = pcall(runIn, lot, LOT_STATE.settle)
		if not ok then
			warn("[PierBuilder] lot " .. k .. " could not be dressed: " .. tostring(err))
		end
	end

	ocean.Parent = root
	PLOT_SIGN.watch() -- (a legacy lot 1 only: see PLOT_SIGN.refresh)
	return ocean
end

local function setPlate(plate, lit)
	local on = lit == true
	plate:SetAttribute("Lit", on)
	plate.Material = on and MAT.Neon or MAT.Metal
	plate.Color = on and BRASS_LIT or PLATE_OFF
	local light = plate:FindFirstChild("Light")
	if light then
		light.Enabled = on
	end
end

-- (phase 20, decision 4) THE TANK'S HABITAT SCALE. Every resident of a lot's tank is built at its
-- visual length (CreatureSizing) times ONE scale for the whole tank (FishFactory.tankPlan over the
-- residents the Exhibits folder holds: species, size, rarity), so their sizes keep their ratios;
-- none is shorter than CreatureSizing.FLOOR. A creature is always built fresh at its planned length
-- (never a scaled display scaled again). When the residents change, the others whose planned length
-- changed are rebuilt fresh once, deferred (a burst of setExhibit calls makes one pass). Each body
-- rests where it is inside the water (FishFactory.tankRest); TankSwim keeps it there as it swims.
-- Attributes: Exhibits.HabitatScale / FloorHits, Exhibit<slot>.ShownLength / HabitatScale.
local function residentsOf(exhibits, skip)
	local list = {}
	for _, ex in ipairs(exhibits:GetChildren()) do
		local slot = tonumber(string.match(ex.Name, "^Exhibit(%d+)$"))
		local id = ex:GetAttribute("SpeciesId")
		if slot and slot ~= skip and id ~= nil then
			list[#list + 1] = { slot = slot, id = id, size = ex:GetAttribute("SizeName"), tier = ex:GetAttribute("Tier"), mutation = ex:GetAttribute("Mutation") }
		end
	end
	return list
end

local function tankPlanOf(list)
	if type(FishFactory.tankPlan) ~= "function" then
		return nil
	end
	local ok, plan = pcall(FishFactory.tankPlan, list)
	if ok and type(plan) == "table" then
		return plan
	end
	warn("[PierBuilder] tank plan failed: " .. tostring(plan))
	return nil
end

-- where a resident rests (lot-local): its territory's middle, moved so its whole body is in the water
local function restHome(slotIndex, fish)
	local home = tankHome(slotIndex)
	if UNDER and type(FishFactory.tankRest) == "function" and type(FishFactory.extentOf) == "function" then
		local okE, extent = pcall(FishFactory.extentOf, fish)
		if type(FishFactory.tankReach) == "function" then
			-- body and mutation dress together
			local okR, _, half = pcall(FishFactory.tankReach, fish)
			if okR and typeof(half) == "Vector3" then
				okE, extent = true, half * 2
			end
		end
		if okE and typeof(extent) == "Vector3" then
			local okR, moved = pcall(FishFactory.tankRest, home, extent)
			if okR and typeof(moved) == "Vector3" then
				home = moved
			end
		end
	elseif fish:GetAttribute("SizeName") and UNDER and type(FishFactory.tankCenter) == "function" and type(FishFactory.extentOf) == "function" then
		local extent = FishFactory.extentOf(fish)
		home = FishFactory.tankCenter(home, extent.Y, extent.Z)
	end
	return home
end

local function buildResident(exhibit, slotIndex, speciesId, length, sizeName, mutation, tier)
	local fish = FishFactory.build(speciesId, {
		length = length,
		size = sizeName,
		mutation = mutation,
		tier = tier,
	})
	fish.Name = "Fish"
	local dressScale = 1
	if type(FishFactory.tankReach) == "function" then
		local okR, k = pcall(FishFactory.tankReach, fish)
		if okR and type(k) == "number" then
			dressScale = k
		end
	end
	FishFactory.pose(fish, CF(restHome(slotIndex, fish)) + OFF, 0, { dressScale = dressScale }) -- identity orientation: nose toward -Z (phase 18: in this lot's tank)
	fish.Parent = exhibit
	return fish
end

-- (runs as the lot of `exhibits`) every resident at its planned length; stale ones are rebuilt fresh
local function relayout(exhibits)
	local plan = tankPlanOf(residentsOf(exhibits))
	if not plan then
		return
	end
	exhibits:SetAttribute("HabitatScale", plan.scale)
	exhibits:SetAttribute("FloorHits", plan.floorHits)
	for _, ex in ipairs(exhibits:GetChildren()) do
		local slot = tonumber(string.match(ex.Name, "^Exhibit(%d+)$"))
		local entry = slot and plan.bySlot[slot]
		local fish = ex:FindFirstChild("Fish")
		if entry and fish then
			ex:SetAttribute("ShownLength", entry.length)
			ex:SetAttribute("HabitatScale", plan.scale)
			local built = fish:GetAttribute("Length")
			if type(built) ~= "number" or math.abs(built - entry.length) > 1e-3 then
				local speciesId = ex:GetAttribute("SpeciesId")
				fish:Destroy()
				local ok, err = pcall(buildResident, ex, slot, speciesId, entry.length, ex:GetAttribute("SizeName"), ex:GetAttribute("Mutation"), ex:GetAttribute("Tier"))
				if not ok then
					warn("[PierBuilder] could not rebuild " .. tostring(speciesId) .. " at its tank size: " .. tostring(err))
				end
			end
		end
	end
end

local relayoutDue = setmetatable({}, { __mode = "k" })
local function scheduleRelayout(exhibits)
	if not exhibits or relayoutDue[exhibits] then
		return
	end
	relayoutDue[exhibits] = true
	local lot = CUR
	task.defer(function()
		relayoutDue[exhibits] = nil
		if exhibits.Parent then
			local ok, err = pcall(runIn, lot, relayout, exhibits)
			if not ok then
				warn("[PierBuilder] tank relayout failed: " .. tostring(err))
			end
		end
	end)
end

-- (phase 22) ARRIVALS. The server redraws ONE slot when a copy lands there (a dock, a swap, a
-- replace: setExhibit + setDisc + setMedallion) and the WHOLE lot when it draws a profile (join, a
-- rebuilt pier, Studio previews: that burst also sets the rig, setRigTier), so do a clear and the
-- stand-in. The calls of one burst (one synchronous run of the caller) are gathered per lot and
-- looked at when it ends (task.defer): exactly one new copy and no setRigTier -> that exhibit gets
-- the attribute Arrival = server time (TankSwim plays its arrival for everybody near the plot).
local function serverTime()
	local ok, value = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	return ok and value or os.time()
end

local function burstOf(lot)
	local b = lot.burst
	if not b then
		b = { arrived = {}, redraw = false }
		lot.burst = b
		task.defer(function()
			if lot.burst == b then
				lot.burst = nil
			end
			if not b.redraw and #b.arrived == 1 then
				local exhibit = b.arrived[1]
				if exhibit.Parent then
					exhibit:SetAttribute("Arrival", serverTime())
				end
			end
		end)
	end
	return b
end

-- a whole-lot redraw is running: no arrivals in this burst
local function noteRedraw()
	local ok = pcall(function()
		burstOf(CUR).redraw = true
	end)
	return ok
end

function API.setExhibit(slotIndex, speciesId, variant)
	local exhibits = find("Exhibits")
	slotIndex = tonumber(slotIndex)
	if not exhibits or not slotIndex or slotIndex < 1 or slotIndex > math.max(Config.tuning.slots or 8, PLATE_COUNT) or slotIndex % 1 ~= 0 then
		return
	end
	local name = "Exhibit" .. slotIndex

	-- fully remove whatever was in this slot (and any stray duplicate)
	local old = exhibits:FindFirstChild(name)
	-- (phase 22) the copy that was here: the same copy drawn again is no arrival, and keeps its feature
	local oldUid = old and old:GetAttribute("Uid")
	local oldFeatured = old and old:GetAttribute("Featured") == true
	while old do
		old:Destroy()
		old = exhibits:FindFirstChild(name)
	end
	-- (phase 20) the residents changed: the others follow the tank's new habitat scale (deferred)
	scheduleRelayout(exhibits)
	local plate = find("Aquarium", "Plates", "Plate" .. slotIndex)
	local plateText = plate and plate:FindFirstChild("Gui") and plate.Gui:FindFirstChild("Text")
	if plate and speciesId ~= nil and plate:GetAttribute("Spare") then
		-- a slot beyond the starting capacity: its name plate appears with its first creature
		plate:SetAttribute("Spare", nil)
		plate.Transparency = 0
		plate.Gui.Enabled = true
	end
	if speciesId == nil then
		if plateText then
			plateText.Text = tostring(slotIndex)
		end
		return
	end
	local record = creatureRecord(speciesId)
	if not record then
		warn("[PierBuilder] setExhibit: unknown species " .. tostring(speciesId))
		return
	end

	-- (phase 17) the rarity of THIS copy (variant.tier / variant.tierName, from its saved record);
	-- the species' legacy tier only for a caller that passes none
	local tier = nil
	if type(variant) == "table" then
		tier = exhibitTier(variant.tier) or exhibitTier(variant.tierName)
	end
	tier = tier or exhibitTier(record.tier) or 1

	local exhibit = Instance.new("Model")
	exhibit.Name = name
	exhibit:SetAttribute("SpeciesId", speciesId)
	local okCube, cubeEdge = pcall(FishFactory.cubeSize, speciesId, nil, tier)
	exhibit:SetAttribute("Size", (okCube and type(cubeEdge) == "number") and cubeEdge or record.cube)
	exhibit:SetAttribute("Tier", tier)

	-- phase 7: the specimen's size and mutation (legacy records have neither: Standard / Natural)
	local sizeName, mutation = nil, nil
	if type(variant) == "table" then
		if type(variant.size) == "string" and variant.size ~= "Standard" then
			sizeName = variant.size
		end
		if type(variant.mutation) == "string" and variant.mutation ~= "Natural" then
			mutation = variant.mutation
		end
	end
	exhibit:SetAttribute("SizeName", sizeName)
	exhibit:SetAttribute("Mutation", mutation)
	-- Evolution belongs to the individual specimen. Replicate just its public rank.
	local rank = type(variant) == "table" and variant.evolution
	if type(rank) == "number" and rank >= 1 and rank <= 4 and rank % 1 == 0 then
		exhibit:SetAttribute("Evolution", rank)
	end
	-- (phase 22) its name (the arrival's name pop), its uid and whether it is the featured animal
	exhibit:SetAttribute("Name", tostring(record.name or speciesId))
	local uid = type(variant) == "table" and variant.uid or nil
	if uid ~= nil and (type(uid) == "number" or type(uid) == "string") then
		exhibit:SetAttribute("Uid", uid)
	else
		uid = nil
	end
	local featured = nil
	if type(variant) == "table" and variant.featured ~= nil then
		featured = variant.featured == true
	elseif uid ~= nil and oldUid == uid then
		featured = oldFeatured
	end
	exhibit:SetAttribute("Featured", featured or nil)

	-- (phase 20) its length under the tank's ONE habitat scale (with this resident in it)
	local list = residentsOf(exhibits, slotIndex)
	list[#list + 1] = { slot = slotIndex, id = speciesId, size = sizeName, tier = tier, mutation = mutation }
	local plan = tankPlanOf(list)
	local entry = plan and plan.bySlot[slotIndex]
	local length = entry and entry.length or exhibitLength(speciesId, sizeName, tier)
	exhibit:SetAttribute("ShownLength", length)
	exhibit:SetAttribute("HabitatScale", plan and plan.scale or nil)
	if plan then
		exhibits:SetAttribute("HabitatScale", plan.scale)
		exhibits:SetAttribute("FloorHits", plan.floorHits)
	end
	buildResident(exhibit, slotIndex, speciesId, length, sizeName, mutation, tier)

	exhibit.Parent = exhibits
	if uid == nil or uid ~= oldUid then
		pcall(function()
			table.insert(burstOf(CUR).arrived, exhibit)
		end)
	end
	if plateText then
		plateText.Text = string.upper(tostring(record.name or speciesId))
	end
end

-- The glass plot floor and the under-floor aquarium of lot 1, built by the very same code, as a
-- loose model (until phase 18 HubBuilder's stand-in neighbour lots; nobody calls it now, the
-- four piers are all real). `offset` (Vector3) moves it from lot 1's place. Returns the Model "PlotShell" (PlotFloor, PlotFloorL,
-- PlotFloorR, FloorFrame, Aquarium), parented to `parent` last. Nothing above reaches into it.
--   opts.rail = false        no name rail and plaque (an unclaimed plot)
--   opts.title               plaque text (default "MY AQUARIUM")
--   opts.exhibits            { speciesId, ... }: names the first plates of the rail
function PierBuilder.buildPlotShell(parent, offset, opts)
	opts = type(opts) == "table" and opts or {}
	local shell = Instance.new("Model")
	shell.Name = "PlotShell"
	local ok, err = pcall(unshifted, function()
		buildGlassFloor(shell)
		local aq = buildAquarium(shell, { shell = true, rail = opts.rail, title = opts.title })
		local plates = aq:FindFirstChild("Plates")
		if plates and type(opts.exhibits) == "table" then
			for i, speciesId in ipairs(opts.exhibits) do
				local plate = plates:FindFirstChild("Plate" .. i)
				local record = creatureRecord(speciesId)
				if plate and record then
					plate:SetAttribute("Spare", nil)
					plate.Transparency = 0
					setPlate(plate, true)
					local light = plate:FindFirstChild("Light")
					if light then
						light.Enabled = false -- scenery: the lit plate is enough
					end
					local gui = plate:FindFirstChild("Gui")
					local text = gui and gui:FindFirstChild("Text")
					if gui and text then
						gui.Enabled = true
						text.Text = string.upper(tostring(record.name or speciesId))
					end
				end
			end
		end
	end)
	if not ok then
		warn("[PierBuilder] buildPlotShell failed: " .. tostring(err))
	end
	if typeof(offset) == "Vector3" and offset.Magnitude > 0 then
		for _, d in ipairs(shell:GetDescendants()) do
			if d:IsA("BasePart") then
				d.CFrame = d.CFrame + offset
			end
		end
	end
	shell.Parent = parent
	return shell
end

function API.setDisc(slotIndex, lit)
	local plate = find("Aquarium", "Plates", "Plate" .. tostring(slotIndex))
	if plate then
		setPlate(plate, lit)
	end
end

function API.setMedallion(lit)
	local face = find("Aquarium", "Medallion", "Face")
	if not face then
		return
	end
	if lit == true then
		face.Material = MAT.Neon
		face.Color = BRASS_LIT
	else
		face.Material = MAT.Metal
		face.Color = BRASS
	end
end

function API.setSign(text)
	local textLabel = find("Training", "Sign", "Gui", "Text")
	if textLabel then
		textLabel.Text = tostring(text)
	end
end

function API.setDial(strength)
	local dial = find("Station", "Dial")
	if not dial then
		return
	end
	local value = tonumber(strength) or 0
	local face = dial:FindFirstChild("Face")
	local needle = dial:FindFirstChild("Needle")
	if face and needle then
		needle.CFrame = needleCFrame(face.Position, value)
	end
	local valueLabel = face and face:FindFirstChild("Gui") and face.Gui:FindFirstChild("Value")
	if valueLabel then
		valueLabel.Text = tostring(math.floor(value + 0.5))
	end
end

function API.setCoralTease(visible)
	local tease = find("CoralTease")
	if not tease then
		return
	end
	local on = visible == true
	if tease:GetAttribute("Visible") == on then
		return
	end
	tease:SetAttribute("Visible", on)
	for _, p in ipairs(tease:GetDescendants()) do
		if p:IsA("BasePart") then
			p.Transparency = on and 0 or 1
			p.CastShadow = on
		end
	end
end

-- level 1..20 (phase 30: the purchased bar, Strength.bars): the pull-up station (Training.Rig) becomes
-- that bar's model; the invisible contract part Rig.Bar never moves. Calling it again with the same
-- level is free, unless the level's model has been uploaded since (then the procedural stand-in is replaced).
function API.setRigTier(tier)
	noteRedraw() -- (phase 22) a whole-lot redraw: no arrival in this burst
	local rig = find("Training", "Rig")
	if not rig then
		return
	end
	local level = clampPull(tier)
	local have = equipAsset("Pull", level) ~= nil
	if rig:GetAttribute("Tier") == level and rig:GetAttribute("Real") == have then
		return
	end
	applyRigLevel(rig, level)
end

-- level 1..15: the barbell (Station.Bar) becomes that level's slam bar. Same rules as above.
function API.setSlamLevel(level)
	local station = find("Station")
	local bar = station and station:FindFirstChild("Bar")
	if not bar then
		return
	end
	level = clampLevel(level)
	local have = equipAsset("Slam", level) ~= nil
	if bar:GetAttribute("Level") == level and bar:GetAttribute("Real") == have then
		return
	end
	applySlamLevel(station, level)
end

-- Phase 9: index 0..12 into the Bait Shop's twelve foods (catalog order): lights that food on the
-- stall's shelves; 0 (a bare chain) or anything else lights none. Optional `unlocked`: how many
-- foods the owner has unlocked (they unlock in order); the others are dimmed. Left out, the last
-- value stays (all bright until the first one is given).
function API.setBait(index, unlocked)
	local shop = find("Shop")
	local baits = shop and shop:FindFirstChild("Baits")
	if not baits then
		return
	end
	local count = #STALL.foods
	if type(index) == "string" and not tonumber(index) then
		-- a food id is understood as well ("kelp_roll" = 3)
		for i, look in ipairs(STALL.foods) do
			if look.id == index then
				index = i
				break
			end
		end
	end
	index = math.floor((tonumber(index) or 0) + 0.5)
	if index ~= index or index < 0 or index > count then
		index = 0
	end
	shop:SetAttribute("Bait", index)
	local open = tonumber(unlocked)
	if open then
		open = math.clamp(math.floor(open + 0.5), 0, count)
		shop:SetAttribute("Unlocked", open)
	else
		open = tonumber(shop:GetAttribute("Unlocked")) or count
	end
	for i, look in ipairs(STALL.foods) do
		local m = baits:FindFirstChild("Bait" .. i)
		if m then
			local on = i == index
			local dim = (i > open) and not on
			local color = Color3.fromHex(look.hex)
			local frame = m:FindFirstChild("Frame")
			if frame then
				local side = on and STALL.FRAME_LIT or STALL.FRAME
				frame.Material = on and MAT.Neon or MAT.SmoothPlastic
				frame.Color = dim and color:Lerp(NAVY_DARK, 0.72) or color
				frame.Size = V3(0.06, side, side)
				local lamp = frame:FindFirstChild("Light")
				if lamp then
					lamp.Enabled = on
				end
			end
			local card = m:FindFirstChild("Card")
			local gui = card and card:FindFirstChild("Gui")
			local icon = gui and gui:FindFirstChild("Icon")
			if icon then
				icon.ImageTransparency = dim and 0.45 or 0
				icon.ImageColor3 = dim and STALL.iconDim or WHITE
			end
			local text = gui and gui:FindFirstChild("Text")
			if text then
				text.TextTransparency = dim and 0.5 or 0
			end
		end
	end
end

-- Phase 9: the stall's counter (CollectionService tag "BaitStall") names the lot's owner for the
-- client's Bait Shop prompt. nil clears it. (Phase 18: PierBuilder.setOwner does this, and stamps
-- the pier itself; a vacant lot's counter and pads carry 0.)
function API.setStallOwner(userId)
	local id = tonumber(userId)
	local pads = find("Pads")
	if pads then
		for _, pad in ipairs(pads:GetChildren()) do
			pad:SetAttribute("OwnerUserId", id)
		end
	end
	local counter = find("Shop", "Counter")
	if counter then
		counter:SetAttribute("OwnerUserId", id)
	end
	-- phase 14: the small name sign in front of the plot names the owner as well
	local player = id and game:GetService("Players"):GetPlayerByUserId(id)
	if player then
		API.setPlotName(PLOT_SIGN.ownerText(player))
	else
		API.setPlotName(nil)
	end
end

-- Phase 14: the text of the small name sign in front of the plot (Pier<k>.PlotSign.Board, both
-- faces), e.g. "rekw's Plot". nil hands the sign back to the lot's own text: its owner's name, its
-- stand-in's while it is vacant (PLOT_SIGN.refresh).
function API.setPlotName(text)
	local lot = CUR
	if text == nil then
		lot.signTold = false
		lot.signLast = nil
		PLOT_SIGN.refresh()
		return
	end
	lot.signTold = true
	lot.signLast = tostring(text)
	PLOT_SIGN.write(lot.signLast)
end

----------------------------------------------------------------------------------------
-- (phase 22) the featured animal and the record plaque
----------------------------------------------------------------------------------------
-- Exhibit<slot> carries Featured = true, the lot's other exhibits none (slot nil: none)
function API.setFeatured(slotIndex, uid)
	local exhibits = find("Exhibits")
	if not exhibits then
		return
	end
	slotIndex = tonumber(slotIndex)
	for _, ex in ipairs(exhibits:GetChildren()) do
		local slot = tonumber(string.match(ex.Name, "^Exhibit(%d+)$"))
		local on = slot ~= nil and slot == slotIndex
		if on and uid ~= nil and ex:GetAttribute("Uid") ~= nil and ex:GetAttribute("Uid") ~= uid then
			on = false -- another copy is in that slot now
		end
		ex:SetAttribute("Featured", on or nil)
	end
end

-- The plaque hangs on two short chains under the name sign (Pier<k>.PlotSign), in front of its post:
-- readable from the walkway by everybody passing the plot. Pier<k>.RecordPlaque: Board (SurfaceGui
-- "Gui" with the TextLabels Title and Text), Frame, ChainL / ChainR and Gem (the record copy's rarity
-- colour). Hidden (every part transparent, the gui off) while the lot shows no record.
local PLAQUE = { width = 4.3, height = 1.1, gap = 0.16, inFront = 0.36 }
local PLAQUE_TIER = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }

function buildRecordPlaque(pier)
	local at = (typeof(L.plotSign) == "Vector3") and L.plotSign or V3(6.2, TOP, 13)
	local m = newModel(pier, "RecordPlaque")
	local w, h = PLAQUE.width, PLAQUE.height
	local signBottom = TOP + 2.5 - PLOT_SIGN.height * 0.5 - 0.15 -- the bottom of the name sign's frame
	local y = signBottom - PLAQUE.gap - h * 0.5
	local z = at.Z - PLAQUE.inFront
	local frame = box(m, "Frame", w + 0.2, h + 0.2, 0.12, at.X, y, z + 0.04, WOOD_DARK, MAT.Wood)
	local board = box(m, "Board", w, h, 0.1, at.X, y, z - 0.04, CREAM)
	m.PrimaryPart = board
	for sx = -1, 1, 2 do
		local x = at.X + sx * (w * 0.5 - 0.35)
		local c = pole(m, sx < 0 and "ChainL" or "ChainR", x, y + h * 0.5 - 0.02, signBottom + 0.06, z + 0.04, 0.09, BRASS, MAT.Metal)
		c.CastShadow = false
	end
	local gem = ball(m, "Gem", 0.32, V3(at.X - w * 0.5 + 0.32, y, z - 0.12), BRASS, MAT.Neon)
	gem.CastShadow = false
	for _, p in ipairs(m:GetChildren()) do
		if p:IsA("BasePart") then
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p:SetAttribute("Alpha", p.Transparency)
			p.Transparency = 1
		end
	end
	frame.CastShadow = false
	board.CastShadow = false
	local gui = surfaceGui(board, Enum.NormalId.Front, 520, 140, "Gui")
	gui.LightInfluence = 0.2
	gui.Enabled = false
	label(gui, "Title", "", UDim2.new(0.1, 0, 0.06, 0), UDim2.new(0.84, 0, 0.36, 0), rgb(176, 112, 24), FONT_BIG)
	label(gui, "Text", "", UDim2.new(0.1, 0, 0.44, 0), UDim2.new(0.84, 0, 0.48, 0), NAVY_DARK, FONT_SMALL)
	m:SetAttribute("Shown", false)
	return m
end

-- writes the current lot's plaque (nil = hidden)
local function drawPlaque(plaque)
	local m = find("RecordPlaque")
	if not m then
		return
	end
	local shown = type(plaque) == "table" and (type(plaque.title) == "string" or type(plaque.text) == "string")
	for _, p in ipairs(m:GetChildren()) do
		if p:IsA("BasePart") then
			local t = p:GetAttribute("Alpha")
			p.Transparency = shown and (type(t) == "number" and t or 0) or 1
		end
	end
	local board = m:FindFirstChild("Board")
	local gui = board and board:FindFirstChild("Gui")
	if gui then
		gui.Enabled = shown
		local title, text = gui:FindFirstChild("Title"), gui:FindFirstChild("Text")
		if title then
			title.Text = shown and string.upper(tostring(plaque.title or "")) or ""
		end
		if text then
			text.Text = shown and tostring(plaque.text or "") or ""
		end
	end
	local tier = shown and tonumber(plaque.tier) or nil
	local gem = m:FindFirstChild("Gem")
	if gem then
		gem.Color = tier and Color3.fromHex(PLAQUE_TIER[math.clamp(math.floor(tier), 1, 6)]) or BRASS
	end
	m:SetAttribute("Shown", shown)
	m:SetAttribute("Key", shown and type(plaque.key) == "string" and plaque.key or nil)
end

-- (phase 22) the owner's favourite record on his plot (PAYLOADS section 5); nil hides the plaque
function API.setRecordPlaque(plaque)
	if type(plaque) ~= "table" then
		plaque = nil
	end
	CUR.plaque = plaque and table.clone(plaque) or nil
	drawPlaque(CUR.plaque)
end

----------------------------------------------------------------------------------------
-- phase 18: who a lot belongs to, and what a vacant lot shows
----------------------------------------------------------------------------------------
-- OwnerUserId on the current lot's pier (0 = vacant), and on its stall counter and pads
-- (`id` nil there: no attribute, as before phase 18); the lot's spawn pad is switched with it
function LOT_STATE.stamp(id)
	local pier = getPier()
	if pier then
		pier:SetAttribute("Lot", CUR.k)
		pier:SetAttribute("OwnerUserId", id or 0)
	end
	local pads = find("Pads")
	if pads then
		for _, pad in ipairs(pads:GetChildren()) do
			pad:SetAttribute("OwnerUserId", id)
		end
	end
	local counter = find("Shop", "Counter")
	if counter then
		counter:SetAttribute("OwnerUserId", id)
	end
	-- The four spawn pads are neutral. A player whose RespawnLocation the server has not set
	-- spawns on any ENABLED one, so only lot 1's pad (where everybody spawned before phase 18) and
	-- the pads of owned lots are enabled: the server sets player.RespawnLocation = Pier<k>.Spawn.
	local spawnPad = find("Spawn")
	if spawnPad and spawnPad:IsA("SpawnLocation") then
		spawnPad.Enabled = CUR.k == 1 or (id ~= nil and id ~= 0)
	end
end

-- the current lot as build() leaves it: empty tank, dark plates, bare stall, level-1 bar and rig
function LOT_STATE.clear()
	local exhibits = find("Exhibits")
	if exhibits then
		exhibits:ClearAllChildren()
	end
	local plates = find("Aquarium", "Plates")
	if plates then
		local slots = math.min(Config.tuning.slots or 8, PLATE_COUNT)
		for i = 1, PLATE_COUNT do
			local plate = plates:FindFirstChild("Plate" .. i)
			if plate then
				setPlate(plate, false)
				local gui = plate:FindFirstChild("Gui")
				local text = gui and gui:FindFirstChild("Text")
				if text then
					text.Text = tostring(i)
				end
				-- a spare slot's plate hides again until its first creature (setExhibit)
				local spare = i > slots
				plate:SetAttribute("Spare", spare or nil)
				plate.Transparency = spare and 1 or 0
				if gui then
					gui.Enabled = not spare
				end
			end
		end
	end
	API.setMedallion(false)
	API.setCoralTease(false)
	API.setRecordPlaque(nil) -- (phase 22)
	local shop = find("Shop")
	if shop then
		shop:SetAttribute("Unlocked", nil)
	end
	API.setBait(0)
	API.setRigTier(1)
	API.setSlamLevel(1)
	API.setSign(defaultSignText())
	API.setDial(Config.tuning.startStrength)
end

-- the stand-in neighbour of the current (vacant) lot, drawn through the per-lot setters
function LOT_STATE.standIn()
	local lot = CUR
	local persona = STANDINS[lot.k]
	lot.standIn = true
	if type(persona) == "table" and not persona.empty then
		API.setRigTier(persona.rig or 1)
		API.setSlamLevel(persona.slam or 1)
		API.setBait(persona.bait or 0, persona.unlocked)
		local shown = 0
		for i, speciesId in ipairs(persona.fish or {}) do
			local tier = type(persona.tiers) == "table" and tonumber(persona.tiers[i]) or nil
			local ok, err = pcall(API.setExhibit, i, speciesId, tier and { tier = tier } or nil)
			if ok then
				API.setDisc(i, true)
				shown = shown + 1
			else
				warn("[PierBuilder] lot " .. lot.k .. ": stand-in creature " .. tostring(speciesId) .. " failed: " .. tostring(err))
			end
		end
		API.setMedallion(shown > 0)
		local levels = Catalog and Catalog.levels
		local row = type(levels) == "table" and levels[clampLevel(persona.slam or 1)] or nil
		if row and type(row.slam) == "string" then
			API.setSign(row.slam .. " \u{2022} keep training")
		end
	end
	PLOT_SIGN.refresh()
end

-- after build(): an owned lot stays bare (the server draws its owner's things again), a vacant
-- lot shows its stand-in, a legacy lot 1 is bare under the old sign rule
function LOT_STATE.settle()
	local lot = CUR
	lot.standIn = false
	if lot.owner then
		LOT_STATE.stamp(lot.owner)
		PLOT_SIGN.refresh()
		drawPlaque(lot.plaque) -- (phase 22) the server draws it again too
	elseif lot.legacy then
		LOT_STATE.stamp(nil)
		PLOT_SIGN.refresh()
	else
		LOT_STATE.stamp(0)
		LOT_STATE.standIn()
	end
end

function LOT_STATE.own(id, displayName)
	local lot = CUR
	local same = lot.owner == id and not lot.standIn and not lot.legacy
	lot.owner = id
	lot.ownerName = (type(displayName) == "string" and displayName ~= "") and displayName or nil
	lot.legacy = false
	lot.signTold, lot.signLast = false, nil
	if not same then
		lot.standIn = false
		LOT_STATE.clear()
	end
	LOT_STATE.stamp(id)
	PLOT_SIGN.refresh()
end

function LOT_STATE.vacate()
	local lot = CUR
	lot.owner, lot.ownerName = nil, nil
	lot.legacy = false
	lot.signTold, lot.signLast = false, nil
	lot.standIn = false
	LOT_STATE.clear()
	LOT_STATE.stamp(0)
	LOT_STATE.standIn()
end

-- lot 1 drawn by a server from before phase 18 (it calls the module-level functions and never
-- setOwner): the stand-in goes, the lot is as bare as build() always left it and its name sign
-- follows the old rule
function LOT_STATE.legacy()
	local lot = CUR
	lot.standIn = false
	lot.legacy = true
	lot.signTold, lot.signLast = false, nil
	LOT_STATE.clear()
	LOT_STATE.stamp(nil)
	PLOT_SIGN.refresh()
end

-- PierBuilder.setOwner(k, userId | nil, displayName?) -> true | false (k is not a lot)
function PierBuilder.setOwner(k, userId, displayName)
	k = tonumber(k)
	if not validLot(k) then
		warn("[PierBuilder] setOwner: no lot " .. tostring(k))
		return false
	end
	local id = tonumber(userId)
	if id ~= nil and id ~= 0 and id == id then
		runIn(LOTS[k], LOT_STATE.own, id, displayName)
	else
		runIn(LOTS[k], LOT_STATE.vacate)
	end
	return true
end

function PierBuilder.owner(k)
	local lot = LOTS[tonumber(k) or 0]
	return lot and lot.owner or nil
end

function PierBuilder.pier(k)
	local lot = LOTS[tonumber(k) or 0]
	return lot and runIn(lot, getPier) or nil
end

function PierBuilder.isVacant(k)
	local lot = LOTS[tonumber(k) or 0]
	return lot ~= nil and lot.owner == nil and not lot.legacy
end

PierBuilder.lotCount = LOT_COUNT
PierBuilder.standIns = STANDINS

-- the per-lot functions, in the order of the header
local LOT_FUNCTIONS = {
	"setExhibit", "setDisc", "setMedallion", "setSign", "setDial", "setCoralTease",
	"setRigTier", "setSlamLevel", "setBait", "setStallOwner", "setPlotName",
	"setFeatured", "setRecordPlaque", -- (phase 22)
}
PierBuilder.lotFunctions = table.clone(LOT_FUNCTIONS)

local HANDLES = {}
for k = 1, LOT_COUNT do
	local lot = LOTS[k]
	local handle = { lot = k, offset = lot.offset }
	for _, name in ipairs(LOT_FUNCTIONS) do
		local fn = API[name]
		handle[name] = function(...)
			return runIn(lot, fn, ...)
		end
	end
	function handle.pier()
		return runIn(lot, getPier)
	end
	function handle.owner()
		return lot.owner
	end
	function handle.setOwner(userId, displayName)
		return PierBuilder.setOwner(k, userId, displayName)
	end
	HANDLES[k] = handle
end

-- PierBuilder.forLot(k): every per-lot function bound to lot k
function PierBuilder.forLot(k)
	local handle = HANDLES[tonumber(k) or 0]
	if not handle then
		error("PierBuilder.forLot: no lot " .. tostring(k), 2)
	end
	return handle
end

-- the module-level functions mean lot 1 (see the header for the stand-in rule)
for _, name in ipairs(LOT_FUNCTIONS) do
	local fn = API[name]
	PierBuilder[name] = function(...)
		local lot = LOTS[1]
		if lot.standIn and not lot.owner then
			runIn(lot, LOT_STATE.legacy)
		end
		return runIn(lot, fn, ...)
	end
end

return PierBuilder
