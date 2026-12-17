--!nonstrict
-- LIFT THE OCEAN! / CashAdapter. Glue between the game (Catalog creature ids such as "01-Sunstar-Koi",
-- any number of tank slots) and the owner's cash kit (BigCash, Income, Strength: kept verbatim beside
-- this file). Pure math and formatting only: it never awards or saves anything.
-- Phase 12 (the Ocean-Economy kit): one earnings roll per fish. A committed catch carries `yieldPct`
-- (100 .. 400) and `catchMeters` (its validated landing, nil = unknown); rate / total read them,
-- stampNew is the only place a new catch gets its yield, migrate gives an old record the neutral 100.
-- Phase 17 (the Bait-and-Fish kit): INDEPENDENT RARITY. A species has no rarity and no rate of its
-- own; a copy carries its own rolled rarity (`tierName` "Common" .. "Secret", `tier` 1..6) and a
-- copy made by this phase is a v2 record (`depthVersion` 2, `stage`, `catchMeters`). Every money
-- path reads the saved copy: Adapter.recordRate (Income.recordRate × evolution). A copy saved before keeps its
-- historical rate: its rarity is the species' old index (Adapter.legacyTier), read only for those
-- records, for previews without a tier and for the Cosmic Pearl mini buddies.
--   Adapter.baseFor(id, tierName)                                   base $/s of a species at a rarity
--   Adapter.rate(id, size, mutation, stage, yieldPct, catchMeters, tierName)   previews (no tier = legacy)
--   Adapter.recordRate(record, stage [, id])                        THE rate of one saved copy
--   Adapter.baseRecordRate(record, stage [, id])                    rate before evolution
local BigCash = require(script.Parent.BigCash)
local Income = require(script.Parent.Income)
local Strength = require(script.Parent.Strength)
local Pools = require(script.Parent.DepthPools)

local Adapter = {}
Adapter.BigCash, Adapter.Income, Adapter.Strength, Adapter.Pools = BigCash, Income, Strength, Pools

-- Catalog id -> the kit's stable income id. Mini Buddy ids (mini_*) are deliberately absent: a
-- cosmetic buddy earns nothing.
Adapter.kitId = table.freeze({
	["01-Sunstar-Koi"] = "goldfish",
	["02-Firefly-Clownfox"] = "clownfish",
	["03-Thunderpuff"] = "pufferfish",
	["04-Lotus-Isle-Turtle"] = "green_sea_turtle",
	["05-Dawnbreaker-Marlin"] = "sailfish",
	["06-Pearlclaw-Titan"] = "pearl_crab",
	["07-Moonbow-Tang"] = "blue_tang",
	["08-Rosefin-Hippocamp"] = "seahorse",
	["09-Daybreak-Manta"] = "manta_ray",
	["10-Boltjaw-Hammerhead"] = "hammerhead_shark",
	["11-Prism-Bell-Empress"] = "crown_octopus",
	["12-Crownreef-Wyrm"] = "reef_dragon",
	["13-Jade-Whiskercat"] = "kelp_bass",
	["14-Sunseed-Otter"] = "sea_otter",
	["15-Thornspine-Eel"] = "moray_eel",
	["16-Petalbloom-Kirin"] = "leafy_sea_dragon",
	["17-Cinderbloom-Kraken"] = "giant_pacific_octopus",
	["18-Wildtide-Stag"] = "kelp_stag",
	["19-Stardrop-Sprite"] = "lanternfish",
	["20-Glacier-Chick"] = "hatchetfish",
	["21-Moonveil-Jelly"] = "moon_jelly",
	["22-Silkfin-Kirin"] = "oarfish",
	["23-Starspell-Squid"] = "giant_squid",
	["24-Daybreak-Griffin"] = "dusk_kite",
	["25-Voltjaw-Whelp"] = "viperfish",
	["26-Dreamtide-Dumbo"] = "dumbo_octopus",
	["27-Lantern-Lynx"] = "anglerfish",
	["28-Rift-Hydra"] = "gulper_eel",
	["29-Shatterglass-Orca"] = "glass_shark",
	["30-Eclipse-Sunwolf"] = "midnight_sun",
	["31-Opalglass-Koi"] = "tile_fish",
	["32-Crown-Hermit"] = "coin_lobster",
	["33-Chorus-Cherub"] = "bell_jelly",
	["34-Vault-Gargoyle"] = "gargoyle_ray",
	["35-Citadel-Turtle"] = "cathedral_turtle",
	["36-Clocktide-Sovereign"] = "clocktower_kraken",
	["37-Bubble-Sprite"] = "snailfish",
	["38-Veilfin-Phantom"] = "ghost_shark",
	["39-Nightfire-Angler"] = "black_dragonfish",
	["40-Thunder-Sawhorn"] = "sawtooth_whale",
	["41-Gilded-Megalodon"] = "megalodon",
	["42-Abyss-Ape"] = "the_trench",
	["43-Spark-Shrimp"] = "cinder_shrimp",
	["44-Volcano-Claw"] = "basalt_crab",
	["45-Cindercoil-Wyrm"] = "lava_eel",
	["46-Phoenix-Squid"] = "chimney_squid",
	["47-Sunforge-Orca"] = "obsidian_orca",
	["48-Caldera-Lion"] = "caldera_titan",
	["49-Aurora-Trilobite"] = "trilobite",
	["50-Spiral-Seer"] = "ammonite",
	["51-Jade-Ironjaw"] = "dunkleosteus",
	["52-Snowbloom-Spirit"] = "plesiosaur",
	["53-Glacier-Mosasaur"] = "mosasaurus",
	["54-Frostback-Fenrir"] = "fossil_king",
	["55-Pearlfoam-Unicorn"] = "marble_seahorse",
	["56-Sunshield-Ray"] = "shield_ray",
	["57-Stormfork-Narwhal"] = "trident_narwhal",
	["58-Solarflare-Lionfish"] = "palace_lionfish",
	["59-Gilded-Tide-Dragon"] = "golden_sea_dragon",
	["60-Thronebreaker-Orca"] = "throne_leviathan",
	["61-Duskwing-Imp"] = "ink_minnow",
	["62-Moonwatch-Kraken"] = "blink_squid",
	["63-Glasswing-Phantom"] = "mirror_ray",
	["64-Eclipse-Hammerhead"] = "eclipse_shark",
	["65-Nighttide-Hydra"] = "abyssal_hydra",
	["66-Singularity-Wyrm"] = "event_horizon",
	["67-Starwish-Bunnyfin"] = "comet_goldfish",
	["68-Saturn-Jellycat"] = "orbit_jelly",
	["69-Frostwing-Direwolf"] = "aurora_manta",
	["70-Meteor-Megalodon"] = "meteor_shark",
	["71-Starlace-Kirin"] = "constellation_serpent",
	["72-Prismwake-Sovereign"] = "the_last_whale",
	-- phase 20 (Expansion 01): the 36 new species, catalog ids 73..108 in roster order. They have NO
	-- legacy rarity (Pools.legacyTier has only the 72) and earn exactly what the 72 earn.
	["73-Bubblebun"] = "exp1_bubblebun",
	["74-Mango-Snapper"] = "exp1_mango_snapper",
	["75-Pinwheel-Puff"] = "exp1_pinwheel_puff",
	["76-Rosette-Ray"] = "exp1_rosette_ray",
	["77-Bellreef-Crab"] = "exp1_bellreef_crab",
	["78-Crowncoral-Colossus"] = "exp1_crowncoral_colossus",
	["79-Fernfin-Fox"] = "exp1_fernfin_fox",
	["80-Lanternleaf-Moth"] = "exp1_lanternleaf_moth",
	["81-Rootjaw-Grazer"] = "exp1_rootjaw_grazer",
	["82-Velveteen-Nautilus"] = "exp1_velveteen_nautilus",
	["83-Moonribbon-Eel"] = "exp1_moonribbon_eel",
	["84-Dreambell-Leviathan"] = "exp1_dreambell_leviathan",
	["85-Lanternjaw-Gecko"] = "exp1_lanternjaw_gecko",
	["86-Nightglass-Cuttle"] = "exp1_nightglass_cuttle",
	["87-Cathedral-Eel"] = "exp1_cathedral_eel",
	["88-Coinback-Cockle"] = "exp1_coinback_cockle",
	["89-Mosaic-Seahound"] = "exp1_mosaic_seahound",
	["90-Harpfin-Guardian"] = "exp1_harpfin_guardian",
	["91-Pip-Abyssal"] = "exp1_pip_abyssal",
	["92-Riftcrest-Scorpion"] = "exp1_riftcrest_scorpion",
	["93-Maw-Of-The-Trench"] = "exp1_maw_of_the_trench",
	["94-Ember-Dumpling"] = "exp1_ember_dumpling",
	["95-Forgefin-Ram"] = "exp1_forgefin_ram",
	["96-Caldera-Basilisk"] = "exp1_caldera_basilisk",
	["97-Opal-Anomalocaris"] = "exp1_opal_anomalocaris",
	["98-Tuskglacier-Walrus"] = "exp1_tuskglacier_walrus",
	["99-Boreal-Crownback"] = "exp1_boreal_crownback",
	["100-Pearlknight-Shrimp"] = "exp1_pearlknight_shrimp",
	["101-Solstice-Seahorse"] = "exp1_solstice_seahorse",
	["102-Tidegate-Behemoth"] = "exp1_tidegate_behemoth",
	["103-Inkblot-Imp"] = "exp1_inkblot_imp",
	["104-Riftglass-Medusa"] = "exp1_riftglass_medusa",
	["105-Nullfin-Leviathan"] = "exp1_nullfin_leviathan",
	["106-Orbit-Pea"] = "exp1_orbit_pea",
	["107-Prismtail-Kitsune"] = "exp1_prismtail_kitsune",
	["108-Astral-Bloom-Titan"] = "exp1_astral_bloom_titan",
	-- phase 28 (Beyond Cosmic): the 90 species of the ten new biomes, catalog ids 109..198 in the kit's
	-- order (Balance/Frontier.json). No legacy rarity; they earn by their own biome's rates.
	["109-Wickfin-Puff"] = "exp2_wickfin_puff",
	["110-Festival-Crab"] = "exp2_festival_crab",
	["111-Firecracker-Koi"] = "exp2_firecracker_koi",
	["112-Lantern-Tassel"] = "exp2_lantern_tassel",
	["113-Fanwing-Ray"] = "exp2_fanwing_ray",
	["114-Silkcord-Eel"] = "exp2_silkcord_eel",
	["115-Shrineback-Turtle"] = "exp2_shrineback_turtle",
	["116-Vermilion-Hammerhead"] = "exp2_vermilion_hammerhead",
	["117-Thousand-Flame-Wyrm"] = "exp2_thousand_flame_wyrm",
	["118-Pear-Pip"] = "exp2_pear_pip",
	["119-Sugarshard-Shrimp"] = "exp2_sugarshard_shrimp",
	["120-Crystal-Guppy"] = "exp2_crystal_guppy",
	["121-Gemdrop-Cuttle"] = "exp2_gemdrop_cuttle",
	["122-Orchid-Manta"] = "exp2_orchid_manta",
	["123-Vineglass-Eel"] = "exp2_vineglass_eel",
	["124-Rosy-Prism-Nautilus"] = "exp2_rosy_prism_nautilus",
	["125-Diamond-Sawshark"] = "exp2_diamond_sawshark",
	["126-The-Orchard-Whale"] = "exp2_the_orchard_whale",
	["127-Static-Puff"] = "exp2_static_puff",
	["128-Stormcurl-Snail"] = "exp2_stormcurl_snail",
	["129-Thunderkite-Sailfin"] = "exp2_thunderkite_sailfin",
	["130-Raincloud-Jelly"] = "exp2_raincloud_jelly",
	["131-Fulminant-Ray"] = "exp2_fulminant_ray",
	["132-Arcflash-Eel"] = "exp2_arcflash_eel",
	["133-Fortress-Terrapin"] = "exp2_fortress_terrapin",
	["134-Voltsplit-Orca"] = "exp2_voltsplit_orca",
	["135-Skybreaker-Leviathan"] = "exp2_skybreaker_leviathan",
	["136-Bumble-Dot"] = "exp2_bumble_dot",
	["137-Nectarclaw-Crab"] = "exp2_nectarclaw_crab",
	["138-Honeystripe-Angel"] = "exp2_honeystripe_angel",
	["139-Waxcap-Octopus"] = "exp2_waxcap_octopus",
	["140-Marigold-Manta"] = "exp2_marigold_manta",
	["141-Queen-Bee-Eel"] = "exp2_queen_bee_eel",
	["142-Honeycomb-Tortoise"] = "exp2_honeycomb_tortoise",
	["143-Amber-Hornshark"] = "exp2_amber_hornshark",
	["144-Royal-Apiary-Whale"] = "exp2_royal_apiary_whale",
	["145-Popcorn-Pip"] = "exp2_popcorn_pip",
	["146-Taffy-Shrimp"] = "exp2_taffy_shrimp",
	["147-Carousel-Betta"] = "exp2_carousel_betta",
	["148-Cotton-Candy-Jelly"] = "exp2_cotton_candy_jelly",
	["149-Confetti-Ray"] = "exp2_confetti_ray",
	["150-Streamer-Eel"] = "exp2_streamer_eel",
	["151-Pinwheel-Nautilus"] = "exp2_pinwheel_nautilus",
	["152-Big-Top-Thresher"] = "exp2_big_top_thresher",
	["153-Midway-Moon-Dragon"] = "exp2_midway_moon_dragon",
	["154-Bamboo-Sprout"] = "exp2_bamboo_sprout",
	["155-Dewbell-Snail"] = "exp2_dewbell_snail",
	["156-Lotus-Carp"] = "exp2_lotus_carp",
	["157-Jade-Seal-Squid"] = "exp2_jade_seal_squid",
	["158-Kitefin-Manta"] = "exp2_kitefin_manta",
	["159-Mosswhisker-Wyrm"] = "exp2_mosswhisker_wyrm",
	["160-Pagoda-Turtle"] = "exp2_pagoda_turtle",
	["161-Guardian-Lion-Shark"] = "exp2_guardian_lion_shark",
	["162-Emperor-Of-The-Pass"] = "exp2_emperor_of_the_pass",
	["163-Brass-Button"] = "exp2_brass_button",
	["164-Ratchet-Crab"] = "exp2_ratchet_crab",
	["165-Pendulum-Discus"] = "exp2_pendulum_discus",
	["166-Minute-Bell-Jelly"] = "exp2_minute_bell_jelly",
	["167-Compass-Ray"] = "exp2_compass_ray",
	["168-Winding-Spring-Eel"] = "exp2_winding_spring_eel",
	["169-Gearlock-Nautilus"] = "exp2_gearlock_nautilus",
	["170-Escapement-Sawfish"] = "exp2_escapement_sawfish",
	["171-The-Hourkeeper"] = "exp2_the_hourkeeper",
	["172-Snowcone-Puff"] = "exp2_snowcone_puff",
	["173-Polar-Ribbon-Shrimp"] = "exp2_polar_ribbon_shrimp",
	["174-Prism-Veiltail"] = "exp2_prism_veiltail",
	["175-Icicle-Cuttle"] = "exp2_icicle_cuttle",
	["176-Sundog-Ray"] = "exp2_sundog_ray",
	["177-Aurora-Oarfish"] = "exp2_aurora_oarfish",
	["178-Glacier-Arch-Turtle"] = "exp2_glacier_arch_turtle",
	["179-Borealis-Orca"] = "exp2_borealis_orca",
	["180-Skyveil-Narwhal"] = "exp2_skyveil_narwhal",
	["181-Rosebud-Pip"] = "exp2_rosebud_pip",
	["182-Briar-Snail"] = "exp2_briar_snail",
	["183-Hibiscus-Lionfish"] = "exp2_hibiscus_lionfish",
	["184-Parasol-Jelly"] = "exp2_parasol_jelly",
	["185-Velvet-Petal-Manta"] = "exp2_velvet_petal_manta",
	["186-Thornvine-Eel"] = "exp2_thornvine_eel",
	["187-Nightrose-Nautilus"] = "exp2_nightrose_nautilus",
	["188-Dark-Sun-Shark"] = "exp2_dark_sun_shark",
	["189-The-Last-Daylily"] = "exp2_the_last_daylily",
	["190-Heartseed"] = "exp2_heartseed",
	["191-Halo-Crab"] = "exp2_halo_crab",
	["192-Goldleaf-Seraph"] = "exp2_goldleaf_seraph",
	["193-Sunroot-Octopus"] = "exp2_sunroot_octopus",
	["194-Angelwing-Manta"] = "exp2_angelwing_manta",
	["195-Lifeline-Serpent"] = "exp2_lifeline_serpent",
	["196-Worldtree-Turtle"] = "exp2_worldtree_turtle",
	["197-Crown-Of-Tides"] = "exp2_crown_of_tides",
	["198-The-First-Leviathan"] = "exp2_the_first_leviathan",
})
local catalogId = {}
for ours, kit in pairs(Adapter.kitId) do
	catalogId[kit] = ours
end
Adapter.catalogId = table.freeze(catalogId)

-- every catalog id is a species of the kit's pools and the other way round (198 each: the 72, the
-- 36 of phase 20 and the 90 of phase 28)
do
	local count = 0
	for ours, kit in pairs(Adapter.kitId) do
		assert(Pools.byId[kit], "Cash: no pool species for " .. ours)
		count += 1
	end
	local pooled = 0
	for _ in pairs(Pools.byId) do
		pooled += 1
	end
	assert(count == 198 and pooled == 198, "Cash: the id map and the depth pools disagree")
end

-- (phase 20) true for the 36 species of Expansion 01 (catalog ids "73-Bubblebun" .. "108-Astral-Bloom-Titan")
local EXPANSION = {}
for _, entry in ipairs(Pools.expansion.rows) do
	EXPANSION[assert(catalogId[entry.id], "Cash: no catalog id for " .. entry.id)] = true
end
function Adapter.isExpansion(id)
	return type(id) == "string" and EXPANSION[id] == true
end

-- (phase 28) true for the 90 species of the ten Beyond Cosmic biomes (catalog ids 109..198, stages
-- 13..22). They are NOT behind the Expansion 01 switch.
Adapter.ORIGINAL_STAGES = Pools.ORIGINAL -- 12
function Adapter.isFrontier(id)
	local kit = type(id) == "string" and Adapter.kitId[id] or nil
	local entry = kit and Pools.byId[kit] or nil
	return entry ~= nil and entry.stage > Pools.ORIGINAL
end
-- (phase 28) the map version every NEW catch is stamped with (Income: 3); older copies keep theirs
Adapter.currentMap = Income.currentMap

-- The six rarities in order, and name -> index. A COPY has a rarity; a species does not.
Adapter.tierNames = Pools.tiers -- { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local TIER_INDEX = {}
for i, name in ipairs(Pools.tiers) do
	TIER_INDEX[name] = i
end
Adapter.tierIndex = table.freeze(TIER_INDEX)

-- tier name of anything a caller may hand in: a name, an index 1..6, else nil
function Adapter.tierName(tier)
	if type(tier) == "string" and TIER_INDEX[tier] then
		return tier
	end
	if type(tier) == "number" and Pools.tiers[tier] then
		return Pools.tiers[tier]
	end
	return nil
end

-- The rarity a species had BEFORE phase 17 (its index in its biome's list): name, index. Only for
-- copies saved before, previews without a tier and the Pearl mini buddies. nil for anything else.
function Adapter.legacyTier(id)
	local kit = Adapter.kitId[id]
	local name = kit and Pools.legacyTier[kit] or nil
	if not name then
		return nil
	end
	return name, TIER_INDEX[name]
end

-- biome index 1..12 a species lives in (its exclusive depth pool), or nil
function Adapter.stageOf(id)
	local kit = Adapter.kitId[id]
	local entry = kit and Pools.byId[kit] or nil
	return entry and entry.stage or nil
end

-- Base dollars per second of a species AT A RARITY, a digit string (DepthPools.baseFor): what a
-- Standard, Natural, 100 % copy earns outside the Void bands. Without a tier: the species' legacy
-- tier (old callers keep working). nil for an unknown species or rarity.
function Adapter.baseFor(id, tier)
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	local name = tier == nil and Pools.legacyTier[kit] or Adapter.tierName(tier)
	if not name then
		return nil, "BadTier"
	end
	return Pools.baseFor(kit, name)
end

-- the per-fish minimum of a landing (DepthPools.minimum: the biome's floor, x the Void band), or nil
function Adapter.minimum(meters)
	local ok, amount = pcall(Pools.minimum, meters)
	return ok and amount or nil
end

-- The confirmed landing of an attempt (DepthPools.confirm = Strength.landing): { depth, biome } for
-- whole metres from 0 to 2 x the Strength the lift started with, else nil. `stage` (optional) must
-- be that landing's biome. Never a default: a missing landing is nil.
function Adapter.confirm(startStrength, landedMeters, stage)
	local ok, landing = pcall(Pools.confirm, { startStrength = startStrength, landedMeters = landedMeters, stage = stage })
	if ok and type(landing) == "table" then
		return landing
	end
	return nil
end

Adapter.sizes = table.freeze({ "Standard", "Large", "Giant", "Colossal" })
Adapter.mutations = table.freeze({ "Natural", "Gilded", "Prismatic", "Celestial" })
local SIZE, MUTATION = {}, {}
for _, n in ipairs(Adapter.sizes) do SIZE[n] = true end
for _, n in ipairs(Adapter.mutations) do MUTATION[n] = true end

-- is this record a creature that can earn?
function Adapter.earns(id)
	return type(id) == "string" and Adapter.kitId[id] ~= nil
end

-- the nine earnings rolls of the kit (Income.yields): 100 .. 400 %
local YIELD = {}
for _, row in ipairs(Income.yields) do
	YIELD[row.pct] = true
end
Adapter.yields = Income.yields

-- is `pct` one of the nine saved earnings rolls?
function Adapter.validYield(pct)
	return YIELD[pct] == true
end

-- is `meters` a landing this creature can have been caught at? nil (unknown: an old save) is valid
-- and neutral; otherwise whole metres inside the creature's own biome (Income.depthMultiplier) ON THE
-- MAP THE COPY WAS CAUGHT ON (phase 28): `mapVersion` nil (every copy saved before Beyond Cosmic: a
-- Cosmic copy may lie anywhere from 500,000 m down), 2, or 3 (the current map, Income.recordMeters).
function Adapter.validMeters(id, meters, mapVersion)
	local kit = Adapter.kitId[id]
	if not kit then
		return false
	end
	if meters == nil then
		return true
	end
	local ok, at = pcall(Income.recordMeters, kit, meters, mapVersion)
	return ok and (pcall(Income.depthMultiplier, kit, at))
end

-- The Void depth factor of ONE committed catch: 1 everywhere, except a Void creature caught at
-- 100,000 m or deeper (x2 per 50,000 m, 128x at 450,000 .. 499,999 m). nil / unknown = 1.
-- (phase 28) read on the copy's own map (`mapVersion`, see validMeters).
function Adapter.depthFactor(id, catchMeters, mapVersion)
	local kit = Adapter.kitId[id]
	if not kit then
		return 1
	end
	local okAt, at = pcall(Income.recordMeters, kit, catchMeters, mapVersion)
	if not okAt then
		return 1
	end
	local ok, factor = pcall(Income.depthMultiplier, kit, at)
	return ok and factor or 1
end

-- The landing a catch is stamped with (phase 12, decision 4): the depth the lift really used, never
-- more than 2 x the Strength it started with, whole metres, validated by Strength.landing, and only
-- when it lies inside the caught creature's own biome. Anything else (a Studio species override from
-- another biome, a depth that makes no sense) is nil = unknown: a neutral depth factor.
function Adapter.catchMeters(id, startStrength, landedMeters)
	local kit = Adapter.kitId[id]
	if not kit or type(landedMeters) ~= "number" or landedMeters ~= landedMeters then
		return nil
	end
	local okReach, reach = pcall(Strength.reach, startStrength)
	if not okReach then
		return nil
	end
	local meters = math.floor(math.min(landedMeters, reach))
	local ok, landing = pcall(Strength.landing, startStrength, meters)
	if not ok or type(landing) ~= "table" then
		return nil
	end
	if not pcall(Income.depthMultiplier, kit, landing.depth) then
		return nil
	end
	return landing.depth
end

-- The kit's record of one of this game's copies (Income wants the kit id, a string uid and the
-- rarity under `tier`). A v2 copy (made by phase 17: `depthVersion` 2) carries its own rarity, its
-- stage and its landing; anything else is an OLD record: no version, so Income reads the species'
-- original index and the copy keeps its historical rate whatever label it shows.
local function kitRecord(kit, record, uid)
	local out = {
		id = kit,
		uid = tostring(uid or record.uid or "copy"),
		size = SIZE[record.size] and record.size or "Standard",
		mutation = MUTATION[record.mutation] and record.mutation or "Natural",
		yieldPct = record.yieldPct,
		catchMeters = record.catchMeters,
	}
	if record.depthVersion == 2 then
		out.depthVersion = 2
		out.tier = record.tierName
		out.stage = record.stage
		out.mapVersion = record.mapVersion -- (phase 28) the map it was caught on: 3, 2, or nil = the original
	end
	return out
end

-- The copy fields of a kit record, in this game's words.
local function ourFields(record)
	return {
		size = record.size,
		mutation = record.mutation,
		yieldPct = record.yieldPct,
		catchMeters = record.catchMeters,
		stage = record.stage,
		depthVersion = record.depthVersion,
		mapVersion = record.mapVersion, -- (phase 28) 3 on a new catch
		tierName = record.tier,
		tier = TIER_INDEX[record.tier],
	}
end

-- A NEW catch from server tickets (Income.newCatch: the kit's size, mutation and earnings rolls,
-- each one ticket 1..10000) at a confirmed landing with its rolled rarity. Returns the v2 copy
-- fields { size, mutation, yieldPct, catchMeters, stage, depthVersion = 2, tierName, tier }. Throws
-- on anything the kit cannot vouch for (an unknown species or rarity, a landing outside the
-- species' own biome, a bad ticket).
function Adapter.newCatch(id, uid, tickets, catchMeters, tier)
	local kit = assert(Adapter.kitId[id], "NotAFish")
	local name = assert(Adapter.tierName(tier), "Missing or invalid rolled rarity")
	return ourFields(Income.newCatch(kit, tostring(uid), tickets, catchMeters, name))
end

-- A new catch whose size and mutation are already fixed (the tutorial gift: Standard / Natural):
-- Income.stampNew with the one earnings ticket. Returns the same v2 copy fields as newCatch.
function Adapter.stampNew(id, uid, size, mutation, catchMeters, yieldTicket, tier)
	local kit = assert(Adapter.kitId[id], "NotAFish")
	local name = assert(Adapter.tierName(tier), "Missing or invalid rolled rarity")
	local record = Income.stampNew({
		id = kit,
		uid = tostring(uid),
		tier = name,
		size = SIZE[size] and size or "Standard",
		mutation = MUTATION[mutation] and mutation or "Natural",
		catchMeters = catchMeters,
	}, yieldTicket)
	return ourFields(record)
end

-- the kit's ticket draw for one catch: { size, mutation, yieldTicket }, each 1..10000 (Income.tickets)
function Adapter.tickets(rng)
	return Income.tickets(rng)
end

-- An EXISTING record (a save, a pending catch): Income.migrate. `record` = this game's copy
-- { size, mutation, yieldPct, catchMeters, depthVersion, tierName, stage }. Nothing is rolled: a
-- missing yieldPct becomes 100, a missing landing stays nil, an old record (no version) gets the
-- species' legacy rarity as its label and keeps its historical rate; a v2 record keeps its own.
-- Returns true, { yieldPct, catchMeters, tierName, tier, depthVersion, stage } or false, reason:
-- a malformed record is reported, never replaced.
function Adapter.migrate(id, uid, record)
	local kit = Adapter.kitId[id]
	if not kit then
		return false, "NotAFish"
	end
	if type(record) ~= "table" then
		return false, "BadSpecimen"
	end
	-- A missing rank is the original fish. Reject invalid stored ranks instead of
	-- resetting a legitimately upgraded fish or granting an unbounded multiplier.
	local rank = record.evolution
	if rank ~= nil and (type(rank) ~= "number" or rank % 1 ~= 0 or rank < 0 or rank > 4) then
		return false, "Unsupported evolution"
	end
	if record.paidDerived ~= nil and type(record.paidDerived) ~= "boolean" then
		return false, "Invalid paid provenance"
	end
	if record.depthVersion ~= nil and record.depthVersion ~= 2 then
		return false, "Unsupported catch schema"
	end
	if record.mapVersion ~= nil and (record.depthVersion ~= 2 or (record.mapVersion ~= 2 and record.mapVersion ~= Income.currentMap)) then
		return false, "Unsupported map schema"
	end
	local ok, migrated = pcall(Income.migrate, kitRecord(kit, record, uid))
	if not ok then
		return false, tostring(migrated)
	end
	return true, {
		yieldPct = migrated.yieldPct,
		catchMeters = migrated.catchMeters,
		tierName = migrated.tier,
		tier = TIER_INDEX[migrated.tier],
		depthVersion = migrated.depthVersion,
		mapVersion = migrated.mapVersion, -- (phase 28) kept exactly as saved (nil = the original map)
		stage = migrated.stage,
	}
end

-- THE rate of ONE saved copy for an owner of Cosmic rank `stage` (0..3), a digit string
-- (Income.recordRate): its species, its own rarity (a v2 copy) or the species' old index (an old
-- copy: its historical rate), size, mutation, earnings roll and landing, all as saved. `id` =
-- the species when the record does not carry one. nil, reason for anything that does not earn or
-- that the kit cannot vouch for (never repaired, never replaced).
function Adapter.baseRecordRate(record, stage, id)
	if type(record) ~= "table" then
		return nil, "BadSpecimen"
	end
	id = id or record.speciesId or record.id
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	local ok, amount = pcall(Income.recordRate, kitRecord(kit, record), stage)
	if not ok then
		return nil, "BadSpecimen"
	end
	return amount
end

-- Multiply the single rounded, floor-checked specimen payout exactly once.
-- Rates for old saves and catch rolls keep their historical values, and the
-- owner's Rich pass still applies to the aquarium sum in Adapter.total.
local evolutionFactor = table.freeze({ [0] = 1, 2, 4, 8, 16 })
function Adapter.recordRate(record, stage, id)
	local amount, reason = Adapter.baseRecordRate(record, stage, id)
	if not amount then
		return nil, reason
	end
	local rank = record.evolution
	if rank == nil or rank == 0 then
		return amount
	end
	local factor = evolutionFactor[rank]
	if not factor then
		return nil, "BadSpecimen"
	end
	return BigCash.mulSmall(amount, factor)
end

-- Exact dollars per second of a species AT A RARITY with the given traits, as a canonical digit
-- string: for previews and for callers that hold the fields rather than a record (a saved copy:
-- Adapter.recordRate). `stage` = the owner's paid Cosmic rank (0..3). `yieldPct` = the earnings roll
-- (nil = 100), `catchMeters` = the landing (nil = unknown, neutral), `tier` = the rarity (a name or
-- 1..6); WITHOUT a tier the species' legacy tier is used (old callers keep working). A yield, a
-- landing or a rarity the kit does not know is NOT replaced: nil, "BadSpecimen".
function Adapter.rate(id, size, mutation, stage, yieldPct, catchMeters, tier)
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	local tierName = Pools.legacyTier[kit]
	if tier ~= nil then
		tierName = Adapter.tierName(tier)
		if not tierName then
			return nil, "BadSpecimen"
		end
	end
	if not tierName then
		return nil, "BadSpecimen" -- (phase 20) a new species has no legacy rarity: a rarity must be given
	end
	size = SIZE[size] and size or "Standard"
	mutation = MUTATION[mutation] and mutation or "Natural"
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	if yieldPct ~= nil and not YIELD[yieldPct] then
		return nil, "BadSpecimen"
	end
	if catchMeters ~= nil and not pcall(Income.depthMultiplier, kit, catchMeters) then
		return nil, "BadSpecimen"
	end
	return Income.rate(kit, size, mutation, stage, yieldPct, catchMeters, tierName)
end

-- Tank total: the sum of the active creatures, then the account 2x cash boost ONCE on the sum.
-- `active` = list of saved copies { id | speciesId = catalogId, size, mutation, yieldPct, catchMeters,
-- uid, and for a v2 copy depthVersion, tierName, stage } (any slot count: 8, or 11 with the `space`
-- pass; the game decides how many slots a player is entitled to). Every copy earns by its OWN
-- record (Adapter.recordRate): two copies of one species can earn differently. Unknown ids earn
-- nothing; a specimen (uid) is never counted twice.
function Adapter.total(active, stage, doubleCash)
	local amount = "0"
	local seen = {}
	for _, fish in ipairs(active) do
		local uid = fish.uid
		if uid == nil or not seen[uid] then
			if uid ~= nil then
				seen[uid] = true
			end
			local one = Adapter.recordRate(fish, stage)
			if one then
				amount = BigCash.add(amount, one)
			end
		end
	end
	if doubleCash == true then
		amount = BigCash.mulSmall(amount, 2)
	end
	return amount
end

-- The specimen disclosure of the existing odds payloads (Income.disclosure): the three independent
-- roll tables (sizes, mutations, yields; each totalPerRoll = 10,000), the eight Void bands, the
-- owner's Cosmic multiplier and, when `targetMeters` is a landing inside biome `zone`, its depth
-- factor. `stage` = Cosmic rank 0..3, `zone` = biome index 1..12 | nil.
function Adapter.disclosure(stage, zone, targetMeters)
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	if type(zone) ~= "number" or not Income.reach[zone] then
		zone, targetMeters = nil, nil
	end
	if targetMeters ~= nil then
		local ok, info = pcall(Income.disclosure, stage, zone, targetMeters)
		if ok then
			return info
		end
	end
	return Income.disclosure(stage, zone, nil)
end

-- The payout distribution of one creature (Income.distribution): { details, amounts, total }, every
-- amount a digit string, integer weights. `size` / `mutation` nil = integrate over that roll.
-- `tier` = the rarity (a name or 1..6; nil = the species' legacy tier).
function Adapter.distribution(id, stage, size, mutation, doubleCash, catchMeters, tier)
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	local tierName = tier == nil and Pools.legacyTier[kit] or Adapter.tierName(tier)
	if not tierName then
		return nil, "BadSpecimen"
	end
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	return Income.distribution(kit, stage, size, mutation, doubleCash == true, catchMeters, tierName)
end

-- Income.settle in safe steps (the kit asks for intervals of at most 10,000,000 ms).
function Adapter.settle(wallet, rate, elapsedMs, fraction)
	elapsedMs = math.max(0, math.floor(elapsedMs))
	fraction = fraction or 0
	while elapsedMs > 0 do
		local step = math.min(elapsedMs, 10000000)
		wallet, fraction = Income.settle(wallet, rate, step, fraction)
		elapsedMs -= step
	end
	return wallet, fraction
end

-- One-time migration of an old numeric balance. Returns string, thousandths, ok. A balance that is
-- not a finite number below 2^53 is NOT converted (ok = false): keep it for review.
function Adapter.fromLegacy(n)
	if type(n) ~= "number" or n ~= n or n < 0 or n >= 2 ^ 53 then
		return nil, 0, false
	end
	local whole = math.floor(n)
	local milli = math.floor((n - whole) * 1000) -- rounding rule: thousandths, rounded down
	return BigCash.fromSafeInteger(whole), milli, true
end

-- "$1.25Qa": HUD text. Never store or compare this.
function Adapter.short(s)
	return "$" .. BigCash.short(s)
end

local WORDS = {
	"", "thousand", "million", "billion", "trillion", "quadrillion", "quintillion", "sextillion",
	"septillion", "octillion", "nonillion", "decillion", "undecillion", "duodecillion", "tredecillion",
	"quattuordecillion", "quindecillion", "sexdecillion", "septendecillion", "octodecillion",
	"novemdecillion", "vigintillion",
}
-- the inspect screen: every digit with separators, and the suffix spelled out
function Adapter.full(s)
	assert(BigCash.valid(s), "Expected a canonical cash string")
	local out, n = {}, #s
	local head = n % 3
	if head > 0 then
		table.insert(out, string.sub(s, 1, head))
	end
	for i = head + 1, n, 3 do
		table.insert(out, string.sub(s, i, i + 2))
	end
	local group = math.floor((n - 1) / 3)
	return "$" .. table.concat(out, ","), WORDS[group + 1] or ("10^" .. tostring(3 * group))
end

-- DISPLAY ONLY: an approximate number (15 significant digits) for progress bars and "time to the
-- next purchase". Never feed this back into a balance, a price or a comparison.
function Adapter.approx(s)
	assert(BigCash.valid(s), "Expected a canonical cash string")
	local head = string.sub(s, 1, 15)
	return tonumber(head) * 10 ^ (#s - #head)
end

-- seconds until `price` is affordable at `rate` (nil when it never is); display only
function Adapter.secondsTo(balance, rate, price)
	if BigCash.compare(balance, price) >= 0 then
		return 0
	end
	if rate == "0" then
		return nil
	end
	return math.ceil(Adapter.approx(BigCash.sub(price, balance)) / Adapter.approx(rate))
end

return table.freeze(Adapter)
