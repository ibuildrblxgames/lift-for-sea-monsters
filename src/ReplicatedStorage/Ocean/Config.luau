--!nonstrict
-- LIFT THE OCEAN! / shared configuration (single source of truth for tuning, creatures and layout)
-- Everything in here is data. No Instances are created by this module.
-- The 15 equipment levels, the 22 zones (12 + 10 Beyond Cosmic) and the creatures (72 + 36 + 90) come from the owner's design data
-- in `Catalog` (the ModuleScript next to this one); this module only arranges them for the game.

local Catalog = require(script.Parent:WaitForChild("Catalog"))

local Config = {}

-- "Slam" is the shipped launch. "Swing" (B) is reserved for the private motion test.
Config.launchMode = "Slam"

----------------------------------------------------------------------------------------
-- LEVELS: index = slam bar tier 1..15, each
--   { level, at, xp, price, pull, slam, impact, theme, accent, alt, pullModel, slamModel }
-- `at`    Strength at which the SLAM BAR shows this tier (cosmetic, automatic: the same thresholds
--         as Cash.Strength.slamArt). `pull` / `pullModel`: the pull-up bar with the same index.
-- `xp` / `price` OBSOLETE: the pull-up bars are BOUGHT (phase 8) and their prices and gains per
--         rep are Cash.Strength.bars, the one source. Nothing may read these two fields.
----------------------------------------------------------------------------------------
Config.levels = Catalog.levels
Config.levelForStrength = Catalog.levelForStrength -- slam bar level 1..15 for a Strength

----------------------------------------------------------------------------------------
-- TUNING
----------------------------------------------------------------------------------------
Config.tuning = {
	startStrength = 0, -- Strength = XP: it only comes from pull-ups
	startCoins = "0", -- cash is a canonical digit string everywhere (Cash / BigCash)
	startPearl = 1, -- 1x luck (Plain pearl)
	slots = 8, -- aquarium capacity (one big tank; every fish in it earns); 11 with the `space` pass

	metersPerStrength = 2, -- depth = 2 m per Strength ...
	minDepth = 10, -- ... but never less than this, so the very first lift still reaches 10 m
	strengthPerLift = 0, -- slam lifts give no Strength any more

	-- Pull-ups (phase 10b): AUTOMATIC training. After one GymAction "Start" the server completes
	-- one rep every `interval` seconds on ITS clock (the kit's Strength.repSeconds; the client
	-- animation reads `interval`) until Stop / away / a lift. `name` / `gain` describe the free
	-- first bar (kept for older client code): what a rep really gives is the PURCHASED bar's
	-- Strength and XP (Cash.Strength.bars, x2 with `strong`; XP x2 more while the x2 bonus runs:
	-- Strength.bonus).
	training = { name = Catalog.levels[1].pull, gain = 1, interval = 0.6 },

	-- LUCK (phase 9, the owner's Bait-Market kit). ONE formula, in LuckyOdds (CatchMath wraps it):
	--   manual slam   L = (base + food bonus) x (meter.perfectLuck on a Perfect) x (feast with Royal Feast on)
	--   AUTO lift     L = base (phase 17, the Bait-and-Fish kit: the equipped bait stays on the chain
	--                 and adds nothing; never Feast, never Perfect)
	--   paid 100x     L = boost.factor exactly (bypasses and preserves everything)
	-- base = `base`, or `aurora` once the Aurora Pearl is owned. Depth adds no luck any more.
	luck = { base = 2, aurora = 5, feast = 2 },
	-- The Aurora Pearl: a one-time cash upgrade (Shop "buyAurora"), base luck 2 -> 5 for good.
	aurora = { name = "Aurora Pearl", price = "500" },
	-- The Bait Shop (phase 17, the Bait-and-Fish kit; the 12 baits are the server's BaitCatalog,
	-- prices are Income.bait): every bait is PERMANENT, bought once with one cash tap and never used
	-- up. `durableCommit` = a baited catch is written to the data store in its own atomic save
	-- (false: one in-memory step, saved by the next autosave like an ordinary catch; it debits
	-- nothing, so nothing needs more). A purchase is always one durable transaction.
	bait = { permanent = true, durableCommit = false },

	-- OBSOLETE (phase 9): the old 5-rung bait ladder. Nothing on the server reads it; it stays only so
	-- older client code that still indexes it does not error. Shop "buyBait" / "equipBait" are Gone.
	baits = {
		{ id = "Worm", name = "Worm", price = "0", luck = 1 },
		{ id = "Shrimp", name = "Shrimp", price = "40", luck = 2 },
		{ id = "Squid", name = "Squid", price = "500", luck = 5 },
		{ id = "GlowLure", name = "Glow Lure", price = "6000", luck = 12 },
		{ id = "GoldenLure", name = "Golden Lure", price = "75000", luck = 30 },
	},

	-- A paid 100x Luck Slam (Lucky Shop): that one lift's luck is EXACTLY `factor` (phase 9): it
	-- bypasses food, Feast and Perfect and spends no portion. (`cap` is only the upper bound of any luck value.)
	boost = { factor = 100, cap = 100000 },

	-- Lift trails: cosmetic only, bought with cash in any order, one equipped at a time (or none).
	trails = {
		{ id = "bubble", name = "Bubble Pop", price = "60" },
		{ id = "sun", name = "Sunflare", price = "120" },
		{ id = "stars", name = "Starfall", price = "180" },
	},

	-- Mini Buddies (one Cosmic Pearl opening draws one; cosmetic only). `id` is the Lucky Shop kit's
	-- id, `creature` the Catalog number of the creature it shows, `percent` its chance (total 100).
	miniBuddies = {
		{ id = "mini_comet_goldfish", creature = 67, percent = 40 },
		{ id = "mini_orbit_jelly", creature = 68, percent = 27 },
		{ id = "mini_aurora_manta", creature = 69, percent = 18 },
		{ id = "mini_meteor_shark", creature = 70, percent = 10 },
		{ id = "mini_constellation_serpent", creature = 71, percent = 4 },
		{ id = "mini_the_last_whale", creature = 72, percent = 1 },
	},

	-- Robux items other than the six paid-random products (those are in the server's LuckyProducts).
	-- An id of 0 = not configured: shown as unavailable, never prompted.
	-- Passes (game pass ids): strong = 2x Strength per rep, rich = 2x tank income, sweep = allows
	-- AUTO lift, space = +3 tank slots. Packs (developer product ids) grant `coins` cash (a digit string).
	monetization = {
		passes = {
			strong = { id = 2120505594, robux = 99, name = "2x Strength" },
			rich = { id = 2122167406, robux = 149, name = "2x Cash" },
			sweep = { id = 2120325495, robux = 79, name = "Auto Lift" },
			space = { id = 2121705420, robux = 129, name = "+3 Tank Slots" },
		},
		packs = {
			pack1 = { id = 3743927452, robux = 19, coins = "5000" },
			pack2 = { id = 3743927480, robux = 69, coins = "20000" },
			pack3 = { id = 3743927505, robux = 199, coins = "100000" },
			pack4 = { id = 3743927536, robux = 599, coins = "1000000" },
		},
		strengthFactor = 2, -- `strong`
		cashFactor = 2, -- `rich`
		extraSlots = 3, -- `space`
	},

	-- The slam meter BOUNCES (phase 7 decision 8): the marker travels bottom -> top in `sweepMs`, then
	-- back down, and so on (CatchMath.meterAt, a triangle wave 0..1). The green Perfect zone is the END
	-- of the bar: meterAt >= perfectFrom (the top 14 %). Left alone it releases itself at `maxMs`
	-- (never a Perfect). `durationMs` / `perfectStartMs` / `perfectEndMs` are the old names kept for
	-- client code that still reads them: one sweep, and the Perfect window of the FIRST sweep.
	meter = {
		sweepMs = 1200,
		perfectFrom = 0.86,
		maxMs = 12000,
		perfectLuck = 1.5,
		durationMs = 1200, -- = sweepMs
		perfectStartMs = 1032, -- = sweepMs x perfectFrom
		perfectEndMs = 1200, -- = sweepMs (the window goes on to 1368 ms on the way down)
	},

	-- Big cash (phase 7). The Cosmic rank test defaults ON; in Studio the attribute `CosmicRanks`
	-- (a boolean) on ReplicatedStorage.Ocean overrides it: see Config.cosmicTest().
	--   cosmicTest  Cosmic ranks 1..3 (x10 / x100 / x1000 on Cosmic Ocean creatures), bought with cash at
	--               a recorded best landed depth of 650,000 / 1,500,000 / 3,200,000 m. OFF: rank 0 for all.
	-- (Phase 8: the chain test is gone. Reach = 2 x Strength, never sold, never capped.)
	cash = { cosmicTest = true },

	-- Sizes and mutations (phase 7 decision 3): rolled by the server once per catch, independent of
	-- luck and of each other (phase 17: the kit's Income.tickets / Income.newCatch draw them from
	-- Income.sizes / Income.mutations; CatchMath checks at load that the names, weights and incomes
	-- below say the same; each total 10,000). `income` is what the rate multiplies by (shown here for
	-- the screens; the exact maths is the kit's Income module), `scale` the visual scale. `tierScale`
	-- multiplies on top of it by the COPY's rolled rarity (never the species'): the rarer, the bigger.
	sizes = {
		{ name = "Standard", weight = 8500, income = 1, scale = 1 },
		{ name = "Large", weight = 1250, income = 1.5, scale = 1.22 },
		{ name = "Giant", weight = 240, income = 2.5, scale = 1.55 },
		{ name = "Colossal", weight = 10, income = 5, scale = 1.9 },
	},
	mutations = {
		{ name = "Natural", weight = 9600, income = 1 },
		{ name = "Gilded", weight = 300, income = 2 },
		{ name = "Prismatic", weight = 90, income = 4 },
		{ name = "Celestial", weight = 10, income = 10 },
	},
	tierScale = { 1.00, 1.06, 1.14, 1.26, 1.42, 1.65 },

	luckCap = 1000, -- cap of an ordinary lift's luck (a paid slam has its own: boost.cap)

	-- Depth luck: RETIRED (phase 9). CatchMath.depthLuck(depth) returns 1 for every depth; nothing
	-- multiplies luck by depth. (The numbers below are no longer read.)
	depthLuck = { perMeter = 0.025, perZone = 3.6 },

	-- Common, Uncommon, Rare, Epic, Legendary, Secret (total 100000): the RARITY draw of a catch
	-- (the last four x the lift's luck). The species is a separate draw: 1 in 6 (LuckyOdds).
	tierWeights = { 66000, 24000, 8000, 1800, 199, 1 },
	tierNames = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" },

	releaseSeconds = 20, -- Release pays 20 s of that creature's own rate (CatchMath.releasePayout)

	-- Presentation timeline, seconds, measured from release.
	timing = {
		impact = 0.29, -- release -> plates hit the spring pads
		splash = 0.28, -- pads fire -> weights hit the water
		cross = 0.36, -- camera crosses the surface
		descend = 1.75, -- racing downward (luck climbs)
		-- the fish swims up to the cage; length grows with rarity (index = tier)
		-- a cinematic catch: in past the lens, round the open cage, then creeping inside
		approach = { 2.40, 2.80, 4.20, 4.80, 5.40, 6.20 }, -- Common / Uncommon are short so routine slams stay quick
		form = 0.70, -- water folds into the cube
		ascend = 0.48, -- cut back, cube breaches
		pose = 1.00, -- surface pose before the name card
		discoveryHold = 0.70, -- extra hold on a new discovery
		quickTotal = 2.0, -- Quick Lift (after a species is discovered)
		serverSlack = 0.35, -- tolerance the server allows on the minimum cycle
		decisionTimeout = 45, -- server auto-resolves a pending catch after this
		carryTimeout = 180, -- ... or this long after Decision "Carry" (the player walks the catch to the aquarium)
	},

	-- Ocean zones, shallowest first: { id, name, depth (metres needed to reach it), rate, playable }.
	-- All twelve are playable: a lift fishes the deepest zone its depth reaches. (`rate` is the
	-- pre-cash zone factor: OBSOLETE, nothing may multiply by it.)
	zones = Catalog.zones,
	nearMissMeters = 4, -- show the current flexing when within this many metres of the next gate
}

Config.Monetization = Config.tuning.monetization -- { passes, packs, strengthFactor, cashFactor, extraSlots }

----------------------------------------------------------------------------------------
-- The Cosmic rank play-test toggle. Order: Config.cashOverride (unit tests only) -> in Studio the
-- attribute `CosmicRanks` (a boolean) on this module's folder -> Config.tuning.cash.
-- (There is no chain toggle any more: reach is 2 x Strength for everybody, always.)
----------------------------------------------------------------------------------------
Config.cashOverride = { cosmic = nil }
local studioRun = false
pcall(function()
	studioRun = game:GetService("RunService"):IsStudio()
end)
local function cashToggle(key, attribute, field)
	local forced = Config.cashOverride[key]
	if type(forced) == "boolean" then
		return forced
	end
	if studioRun then
		local ok, value = pcall(function()
			return script.Parent:GetAttribute(attribute)
		end)
		if ok and type(value) == "boolean" then
			return value
		end
	end
	local cash = Config.tuning.cash
	return not (type(cash) == "table" and cash[field] == false)
end
function Config.cosmicTest()
	return cashToggle("cosmic", "CosmicRanks", "cosmicTest")
end

Config.tierColors = {
	Color3.fromRGB(200, 214, 229), -- Common
	Color3.fromRGB(94, 232, 129), -- Uncommon
	Color3.fromRGB(79, 172, 255), -- Rare
	Color3.fromRGB(196, 110, 255), -- Epic
	Color3.fromRGB(255, 196, 61), -- Legendary
	Color3.fromRGB(255, 84, 112), -- Secret
}

----------------------------------------------------------------------------------------
-- CREATURES (72: six per zone)
--   Config.creatures[zoneId] = { record x 6 }      Config.species[id] = record
--   record = { id, name, tier, rate, cube, zone (zone id), index (place in its zone's list),
--              number (1..72), nickname, span, glow ("RRGGBB" as in Catalog), glowColor (Color3) }
--   (phase 17) A SPECIES HAS NO RARITY OF ITS OWN: every species can be Common .. Secret, the rarity
--   belongs to the COPY (Result.tier / tierName, a tank row's tier). `tier` here is only the LEGACY
--   tier (the old list order): the label of copies saved before phase 17 and of the Cosmic Pearl
--   mini buddies. Never read it for a catch, a colour, a size or a dollar figure.
--   `rate` is the pre-cash number: OBSOLETE. A copy's income is Cash.recordRate(copy, stage); a
--   preview is Cash.baseFor(id, tierName) / Cash.rate(id, size, mutation, stage, yieldPct, catchMeters, tierName).
--   `id` (e.g. "01-Sunstar-Koi") is also the model key and the icon key ("creature/<id>").
----------------------------------------------------------------------------------------
Config.creatures = {}
Config.species = {}
for _, zone in ipairs(Catalog.zones) do
	Config.creatures[zone.id] = {}
end
for _, src in ipairs(Catalog.creatures) do
	local list = Config.creatures[src.zone]
	if not list then
		list = {}
		Config.creatures[src.zone] = list
	end
	local okColor, glowColor = pcall(Color3.fromHex, tostring(src.glow))
	local rec = {
		id = src.id,
		name = src.name,
		tier = src.tier,
		rate = src.rate,
		cube = src.cube,
		zone = src.zone,
		index = #list + 1,
		number = src.number,
		nickname = src.nickname,
		span = src.span,
		glow = src.glow,
		glowColor = okColor and glowColor or Color3.new(1, 1, 1),
	}
	list[rec.index] = rec
	Config.species[rec.id] = rec
end

----------------------------------------------------------------------------------------
-- EXPANSION 01 (phase 20): 36 new species, three per zone (Catalog.expansion, numbers 73..108).
-- THE SWITCH: Config.expansion.enabled (false = today's six-species game); the attribute
-- ExpansionEnabled (a boolean) on this module's folder (live: ReplicatedStorage.Ocean), when set,
-- overrides it (the lead's play-test switch). Config.expansionEnabled() is the ONE reader, shared by
-- the server and the clients; read it when needed, never cache it.
--   Off: every pool, odds table, caption, Details quote, Index and preview list is the six-species game.
--   On:  nine species per landing biome (the six, then the three), 1 in 9 each; rarity as before.
-- Saved copies of new species (made while on) load, show and earn whatever the switch says, so
-- Config.species holds all 108. A new species record has NO legacy rarity: no tier, rate, cube or
-- span (nil); `index` 7..9 is its place in its zone's nine-species list.
--   Config.expansionCreatures[zoneId] = { record x 3 }      Config.poolOf(zoneId) = the six | the nine
----------------------------------------------------------------------------------------
Config.expansion = { enabled = false }

function Config.expansionEnabled()
	local folder = script.Parent
	local value = folder and folder:GetAttribute("ExpansionEnabled")
	if type(value) == "boolean" then
		return value
	end
	return Config.expansion.enabled == true
end

Config.expansionCreatures = {}
for _, zone in ipairs(Catalog.zones) do
	Config.expansionCreatures[zone.id] = {}
end
for _, src in ipairs(Catalog.expansion or {}) do
	local list = Config.expansionCreatures[src.zone]
	local okColor, glowColor = pcall(Color3.fromHex, tostring(src.glow))
	local rec = {
		id = src.id,
		name = src.name,
		zone = src.zone,
		index = #(Config.creatures[src.zone] or {}) + #list + 1,
		number = src.number,
		nickname = src.nickname,
		glow = src.glow,
		glowColor = okColor and glowColor or Color3.new(1, 1, 1),
		kitId = src.kitId,
		model = src.model,
		family = src.family,
		naturalSpan = src.naturalSpan,
		width = src.width,
		height = src.height,
		length = src.length,
		expansion = true,
	}
	table.insert(list, rec)
	assert(Config.species[rec.id] == nil, "Config: expansion id collides with a species")
	Config.species[rec.id] = rec
end

----------------------------------------------------------------------------------------
-- BEYOND COSMIC (phase 28): ten more zones (Catalog.zones 13..22) and 90 new species, nine per new
-- zone (Catalog.frontier, numbers 109..198). They are the native list of their zone:
-- Config.creatures[newZoneId] = { record x 9 } (index 1..9), Config.expansionCreatures[newZoneId] = {}.
-- Always on (NOT behind the Expansion 01 switch). Like an Expansion 01 record a frontier record has
-- no legacy rarity (no tier, rate, cube or span) and carries `expansion = true`; it also carries
-- `frontier = true` and `stage` (13..22).
----------------------------------------------------------------------------------------
for _, src in ipairs(Catalog.frontier or {}) do
	local list = Config.creatures[src.zone]
	assert(list, "Config: frontier species in an unknown zone: " .. tostring(src.id))
	local okColor, glowColor = pcall(Color3.fromHex, tostring(src.glow))
	local rec = {
		id = src.id,
		name = src.name,
		zone = src.zone,
		index = #list + 1,
		number = src.number,
		nickname = src.nickname,
		glow = src.glow,
		glowColor = okColor and glowColor or Color3.new(1, 1, 1),
		kitId = src.kitId,
		model = src.model,
		family = src.family,
		naturalSpan = src.naturalSpan,
		stage = src.stage,
		expansion = true,
		frontier = true,
	}
	list[rec.index] = rec
	assert(Config.species[rec.id] == nil, "Config: frontier id collides with a species")
	Config.species[rec.id] = rec
end

-- the species a lift in zone `zoneId` rolls in right now: the six, or the six then the three while
-- the expansion is on (a new list each call)
function Config.poolOf(zoneId)
	local list = table.clone(Config.creatures[zoneId] or {})
	if Config.expansionEnabled() then
		for _, rec in ipairs(Config.expansionCreatures[zoneId] or {}) do
			table.insert(list, rec)
		end
	end
	return list
end

----------------------------------------------------------------------------------------
-- LAYOUT (studs, pier-local; the first pier sits at the world origin; outward is -Z)
----------------------------------------------------------------------------------------
local L = {}
Config.layout = L

L.origin = CFrame.new(0, 0, 0)
L.deckCenter = Vector3.new(0, 0, 0)
L.deckSize = Vector3.new(36, 1, 30)
L.deckTopY = 0.5
L.waterY = -1.5
L.spawn = Vector3.new(0, 3, -8)
L.feetMarker = Vector3.new(0, 0.55, -11)
L.stationRadius = 9 -- lift input is allowed within this distance of the feet marker

-- Barbell (shaft runs along X, player stands at Z=-11 facing -Z)
L.barZ = -12.3
L.barHalfSleeve = 5 -- plate centres at X = +-5 (sleeves 10 apart)
L.barRestY = 3.15 -- waist height (rack / ready pose)
L.barOverheadY = 7.1 -- fully pressed overhead
L.barSlamY = 1.75 -- plate centres when they land on the spring pads
L.plateRadius = 1.25
L.plateThickness = 0.9

-- Spring pads under each plate
L.padTopY = 1.25 -- top of the orange pad when relaxed
L.padCompress = 0.45 -- how far it sinks on impact
L.padX = 5

-- Launch rails overhang the pier edge (deck edge is Z = -15)
L.railZ = -16.6
L.weightRestY = 0.6 -- striped weights poised just above the water
L.weightSize = Vector3.new(1.6, 2.0, 1.6)
L.guideY = 1.55 -- deck guide roller height at the pier edge
L.guideZ = -15.2

-- Reveal
L.cubeUp = Vector3.new(0, 6, -24) -- cube centre when lifted clear of the water

-- Training (left). The position is set in the PHASE 2 LAYOUT block below.
L.trainRadius = 7

-- Exhibit stand: three bays behind the player
L.bays = {
	Vector3.new(-6, 0.5, 6),
	Vector3.new(0, 0.5, 6),
	Vector3.new(6, 0.5, 6),
}
L.plinthHeight = 1.5 -- plinth top is deckTopY + plinthHeight = 2.0
L.bayCubeMax = 4

-- client-only underwater stage (never a real hole; the avatar stays on the dock)
L.stageOrigin = Vector3.new(0, -420, -24)

---------------------------------------------------------------------------------------
-- PHASE 2 LAYOUT (fixed numbers shared by the world, server and client; lot-local studs)
---------------------------------------------------------------------------------------
-- REVISION A (plot-land layout, from the owner's reference video):
-- One shared island plaza. Along its seaward (-Z) edge runs the LAUNCH STRIP where every
-- player's barbell station stands facing open ocean (station coordinates are unchanged:
-- feet marker Z = -11, edge Z = -15). Behind it is an open plaza walkway, and behind that
-- a row of fenced PLOTS, one per player, each directly behind its own launch station.
-- A plot holds the player's big aquarium. (Phase 14: the pull-up rig and the bait stall stand on
-- the plaza sand just in FRONT of the plot's front edge, Z = 14, left and right of the gate.)
L.launchPad = { center = Vector3.new(0, 0, -8), size = Vector3.new(36, 1, 14) } -- lot-owned floor under the station (Z -15..-1)
L.plot = { center = Vector3.new(0, 0, 30), size = Vector3.new(34, 1, 32) } -- lot-owned plot floor (X -17..17, Z 14..46), gate on the -Z side
L.spawn = Vector3.new(0, 3, 1) -- on the plaza between the plot gate and the launch strip, facing the sea

-- THE AQUARIUM IS UNDER THE PLOT. The plot floor is clear glass (top at deckTopY); below it one
-- tank fills the plot footprint. `center`/`size` describe the WATER volume the creatures swim in:
-- X -16..16, Z 15..45, bed at Y -14.5, surface at Y -0.7.
L.tank = {
	center = Vector3.new(0, -7.6, 30),
	size = Vector3.new(32, 13.8, 30),
}
-- the old glass box above ground (the neighbour lots still have one: HubBuilder reads this)
L.tankAbove = { center = Vector3.new(0, 4.3, 40), size = Vector3.new(18, 6, 5) }
-- round hatch in the glass floor: a caught cube is delivered above it, the creature drops through
L.hatch = { center = Vector3.new(0, 0.5, 41.25), radius = 2.5 } -- center = middle of the opening at floor level
L.tankDrop = Vector3.new(0, 4.6, 41.25) -- centre of a delivered cube, above the hatch
L.tankSlots = 12 -- territories laid out in the tank (Config.tuning.slots of them are in use)

-- (phase 23) THE GLASS AQUARIUM, a try-out the owner asked for. With the attribute
-- ReplicatedStorage.Ocean.AquariumStyle = "glass" (read once, when this module loads: set it in
-- Edit, then start a server) the aquarium is a walk-in glass room ON the plot instead of the tank
-- under the glass floor (PierBuilder builds it; TankSwim swims it). Without it (nil / "classic")
-- every entry above stays exactly as it is. All numbers are lot 1's (Lots moves them).
L.aquariumStyle = "classic"
do
	local okStyle, style = pcall(function()
		return script.Parent:GetAttribute("AquariumStyle")
	end)
	if okStyle and style == "glass" then
		L.aquariumStyle = "glass"
		-- the water ABOVE the walk-in tunnel: the territories and the tank's habitat scale
		L.tank = { center = Vector3.new(0, 18.7, 32.4), size = Vector3.new(30.8, 13.8, 24.4) }
		-- the feeding hatch is a hole in the glass lid; frontZ / clearY = the room's front face and
		-- its highest point (whatever lobs a cube in clears them)
		L.hatch = { center = Vector3.new(0, 26.2, 26.5), radius = 2.5, frontZ = 19.8, clearY = 26.7 }
		L.tankDrop = Vector3.new(0, 30.3, 26.5)
		L.glass = {
			-- all the water: X -15.4..15.4, Y 0.9..25.6 (the sand bed is 0.5..0.9), Z 20.2..44.6
			water = { center = Vector3.new(0, 13.25, 32.4), size = Vector3.new(30.8, 24.7, 24.4) },
			-- the dry tunnel's outer glass: X -4..4, Y 0.5..10.6, Z 19.8 (its open mouth) .. 41.4
			tunnel = { center = Vector3.new(0, 5.55, 30.6), size = Vector3.new(8, 10.1, 21.6) },
			-- the walkway inside it: X -3.6..3.6, Y 0.5..10.2, Z 19.8..41
			walk = { center = Vector3.new(0, 5.35, 30.4), size = Vector3.new(7.2, 9.7, 21.2) },
			lidY = 26.2, -- top of the glass lid
			padZ = 9, -- the aquarium's walk-on pad (carrying a catch) on the plaza before the gate
		}
	end
end

-- Pull-up station (replaces the bench). The bar runs along X; the avatar hangs under its
-- centre facing -Z (out to sea). Every rig tier keeps the bar exactly here.
-- PHASE 14: the station stands on the plaza sand in front of the plot (front edge Z = 14), left of
-- the gate as seen from the plot. (Before: bar / stand at (-9.5, ., 24), post at (-14, ., 19).)
-- THE ONE SOURCE of the position: PierBuilder (rig, mat, sign, the gym pad and its hold zone),
-- HubBuilder (the neighbours' rigs), LiftService gymHost.canUse and the client (TrainShow,
-- Controller nearBench) all read these three entries.
L.pullup = {
	barCenter = Vector3.new(-11, 7.704, 10), -- the owner's station models have their bar 7.204 above the floor
	barLength = 6.9, -- clear span between the two posts (posts at +-3.48)
	standPos = Vector3.new(-11, 0.5, 10), -- floor point under the bar centre
	upgradePost = Vector3.new(-15.5, 0.5, 5), -- small post where the upgrade prompt lives
}
L.training = Vector3.new(-11, 1, 10) -- training proximity centre (same spot as the rig)

-- Bait stall. PHASE 14: on the plaza sand in front of the plot, right of the gate as seen from
-- the plot, its back to the plot's front fence and its counter facing -Z (the walkway and the sea).
-- (Before: inside the plot, pos (11.5, 0.5, 23), counter (9.6, 3.2, 23) facing -X.)
-- `counter` is the point the stall is stood by; `yaw` turns it about that point (0 = counter
-- facing -X as it was built, -PI/2 = facing -Z). PierBuilder (stall and bait pad) and HubBuilder
-- (the neighbours' stalls) read this entry; nothing else does.
L.shop = {
	pos = Vector3.new(12.5, 0.5, 10.2), -- footprint centre on the sand
	counter = Vector3.new(12.5, 3.2, 7.4), -- middle of the counter's customer edge
	yaw = -math.pi / 2,
}

-- Small name sign of the plot ("<DisplayName>'s Plot"): foot point on the plaza side of the gate,
-- between the gate and the stall, outside the walking line (X -3.75..3.75).
L.plotSign = Vector3.new(6.3, 0.5, 13)

-- Hub: FOUR lots side by side along X, all facing -Z. Lot 1 is the origin.
L.lotSpacing = 44
L.lotOffsets = { 0, 44, -44, 88 }
L.plazaZ = { -1, 14 } -- shared open walkway between the launch strip and the plots
L.boardwalkZ = 15 -- legacy name (start of the plot row)

-- The tank is shared out as 12 territories: 3 columns x 2 rows x 2 depth layers. Slots fill
-- them so that the first six never have a neighbour at their own depth, and the first three
-- swim just under the glass: slot 1 right inside the gate, 2 and 3 in the back corners. (Nothing
-- stands on the glass any more: the pull-up station and the bait stall are in front of the plot.)
-- { column (-1 left .. 1 right), row (-1 = gate side, 1 = back), layer (1 = upper, 2 = lower) }
local TANK_CELLS = {
	{ 0, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 }, { 0, 1, 2 }, { -1, -1, 2 }, { 1, -1, 2 },
	{ 0, -1, 2 }, { 1, 1, 2 }, { -1, 1, 2 }, { 0, 1, 1 }, { -1, -1, 1 }, { 1, -1, 1 },
}
local TANK_LAYER_DEPTH = { 3.3, 8.9 } -- middle of each layer, studs below the water surface
local TANK_ROAM_HALF = Vector3.new(2.1, 0.25, 3.3)

-- Territory of aquarium slot `index` (1..12):
--   center  middle of the territory (lot-local studs)
--   half    how far the MIDDLE of the creature may roam from it on each axis (the body reaches
--           further: the territories are laid out for creatures up to 10 long and 5.4 tall)
--   speed   cruising speed in studs per second for a small creature (large ones swim slower)
function Config.tankRoam(index)
	local tank = L.tank
	local i = (math.max(1, math.floor(tonumber(index) or 1)) - 1) % #TANK_CELLS + 1
	local cell = TANK_CELLS[i]
	local top = tank.center.Y + tank.size.Y * 0.5
	return {
		center = Vector3.new(
			tank.center.X + cell[1] * tank.size.X * 0.3,
			top - TANK_LAYER_DEPTH[cell[3]],
			tank.center.Z + cell[2] * tank.size.Z * 0.23
		),
		half = TANK_ROAM_HALF,
		speed = 1.5 + 0.1 * ((i * 7) % 5),
		layer = cell[3],
	}
end

-- home point of the creature in aquarium slot `index`: the middle of its territory
function Config.tankHome(index)
	return Config.tankRoam(index).center
end

-- where a caught cube is delivered: above the hatch in the glass floor, clear of it for any
-- cube size (the same point for every slot). Kept under its old name for existing callers.
function Config.bayCubeCenter(index, size)
	local hatch = L.hatch.center
	local clear = hatch.Y + (tonumber(size) or 3) * 0.5 + 0.9
	return Vector3.new(hatch.X, math.max(L.tankDrop.Y, clear), hatch.Z)
end

function Config.zoneForDepth(depth)
	local best = Config.tuning.zones[1]
	for _, zone in ipairs(Config.tuning.zones) do
		if depth >= zone.depth then
			best = zone
		end
	end
	return best
end

-- the next gate strictly deeper than `depth` (or nil)
function Config.nextGate(depth)
	for _, zone in ipairs(Config.tuning.zones) do
		if zone.depth > depth then
			return zone
		end
	end
	return nil
end

return Config
