--!nonstrict
-- LIFT THE OCEAN! / DepthPools (shared, pure). The owner's Bait-and-Fish kit (Server/DepthPools.luau,
-- phase 17), kept verbatim below this header. THE one per-biome table of the game: the six species
-- of each of the 12 biomes (kit ids: ReplicatedStorage.Ocean.Cash maps "01-Sunstar-Koi" <-> "goldfish"),
-- the dollars per second of every species x rarity pair (`byTier`: a species has NO rarity of its own
-- any more; every species can be Common .. Secret), each biome's payout floor and the eight Void
-- bands. `legacyTier` (the old index order) is read only for copies saved before phase 17 and for the
-- separate Cosmic Pearl mini buddies. Shared so the client can preview base rates
-- (Cash.baseFor(catalogId, tierName)); nothing here rolls, awards or saves anything.
-- Phase 20 (the owner's Expansion 01 pack, Server/Expansion.patch ported): MonsterCatalog appends THREE
-- species to every biome. The original six keep their entries and historical mappings; the three
-- new ones have no legacy rarity and earn exactly what the six earn (same `byTier`). Because the
-- expansion is behind a switch (Config.expansionEnabled), `zone.fish` stays THE SIX (what every
-- existing reader sees, today's game) and the nine are `zone.all` (`zone.expansion` = the three);
-- `Pools.pool(stage, enabled)` is the list a lift rolls in. `byId` always holds all 108 so a saved
-- copy of a new species loads, validates and earns whatever the switch says.
-- Phase 28 (the owner's Beyond Cosmic kit, Server/DepthPools.luau merged): ten more biomes 13..22
-- (Lanternwake 1,000,000 m .. The Worldheart 10,000,000 m and deeper), nine species each (kit ids
-- exp2_*; catalog ids 109..198 in Catalog.frontier), their exact rates and floors. Cosmic Ocean
-- now ends at 999,999 m for NEW catches; a saved copy keeps the map it was caught on (Income).
local Strength = require(script.Parent.Strength)
local Cash = require(script.Parent.BigCash)
local Expansion = require(script.Parent.MonsterCatalog)
local Pools = {}
local tiers = table.freeze({"Common","Uncommon","Rare","Epic","Legendary","Secret"})
-- Species are independent of rarity. Only historical saves and the separate Pearl use index order.
local groups = {
    { -- 1 · Shallows
        {id="goldfish", name="Sunstar Koi"},
        {id="clownfish", name="Firefly Clownfox"},
        {id="pufferfish", name="Thunderpuff"},
        {id="green_sea_turtle", name="Lotus Isle Turtle"},
        {id="sailfish", name="Dawnbreaker Marlin"},
        {id="pearl_crab", name="Pearlclaw Titan"},
    },
    { -- 2 · Coral Kingdom
        {id="blue_tang", name="Moonbow Tang"},
        {id="seahorse", name="Rosefin Hippocamp"},
        {id="manta_ray", name="Daybreak Manta"},
        {id="hammerhead_shark", name="Boltjaw Hammerhead"},
        {id="crown_octopus", name="Prism Bell Empress"},
        {id="reef_dragon", name="Crownreef Wyrm"},
    },
    { -- 3 · Kelp Forest
        {id="kelp_bass", name="Jade Whiskercat"},
        {id="sea_otter", name="Sunseed Otter"},
        {id="moray_eel", name="Thornspine Eel"},
        {id="leafy_sea_dragon", name="Petalbloom Kirin"},
        {id="giant_pacific_octopus", name="Cinderbloom Kraken"},
        {id="kelp_stag", name="Wildtide Stag"},
    },
    { -- 4 · Twilight Zone
        {id="lanternfish", name="Stardrop Sprite"},
        {id="hatchetfish", name="Glacier Chick"},
        {id="moon_jelly", name="Moonveil Jelly"},
        {id="oarfish", name="Silkfin Kirin"},
        {id="giant_squid", name="Starspell Squid"},
        {id="dusk_kite", name="Daybreak Griffin"},
    },
    { -- 5 · Midnight Zone
        {id="viperfish", name="Voltjaw Whelp"},
        {id="dumbo_octopus", name="Dreamtide Dumbo"},
        {id="anglerfish", name="Lantern Lynx"},
        {id="gulper_eel", name="Rift Hydra"},
        {id="glass_shark", name="Shatterglass Orca"},
        {id="midnight_sun", name="Eclipse Sunwolf"},
    },
    { -- 6 · Sunken City
        {id="tile_fish", name="Opalglass Koi"},
        {id="coin_lobster", name="Crown Hermit"},
        {id="bell_jelly", name="Chorus Cherub"},
        {id="gargoyle_ray", name="Vault Gargoyle"},
        {id="cathedral_turtle", name="Citadel Turtle"},
        {id="clocktower_kraken", name="Clocktide Sovereign"},
    },
    { -- 7 · The Abyss
        {id="snailfish", name="Bubble Sprite"},
        {id="ghost_shark", name="Veilfin Phantom"},
        {id="black_dragonfish", name="Nightfire Angler"},
        {id="sawtooth_whale", name="Thunder Sawhorn"},
        {id="megalodon", name="Gilded Megalodon"},
        {id="the_trench", name="Abyss Ape"},
    },
    { -- 8 · Volcanic Trench
        {id="cinder_shrimp", name="Spark Shrimp"},
        {id="basalt_crab", name="Volcano Claw"},
        {id="lava_eel", name="Cindercoil Wyrm"},
        {id="chimney_squid", name="Phoenix Squid"},
        {id="obsidian_orca", name="Sunforge Orca"},
        {id="caldera_titan", name="Caldera Lion"},
    },
    { -- 9 · Ancient Ocean
        {id="trilobite", name="Aurora Trilobite"},
        {id="ammonite", name="Spiral Seer"},
        {id="dunkleosteus", name="Jade Ironjaw"},
        {id="plesiosaur", name="Snowbloom Spirit"},
        {id="mosasaurus", name="Glacier Mosasaur"},
        {id="fossil_king", name="Frostback Fenrir"},
    },
    { -- 10 · Atlantis
        {id="marble_seahorse", name="Pearlfoam Unicorn"},
        {id="shield_ray", name="Sunshield Ray"},
        {id="trident_narwhal", name="Stormfork Narwhal"},
        {id="palace_lionfish", name="Solarflare Lionfish"},
        {id="golden_sea_dragon", name="Gilded Tide Dragon"},
        {id="throne_leviathan", name="Thronebreaker Orca"},
    },
    { -- 11 · The Void
        {id="ink_minnow", name="Duskwing Imp"},
        {id="blink_squid", name="Moonwatch Kraken"},
        {id="mirror_ray", name="Glasswing Phantom"},
        {id="eclipse_shark", name="Eclipse Hammerhead"},
        {id="abyssal_hydra", name="Nighttide Hydra"},
        {id="event_horizon", name="Singularity Wyrm"},
    },
    { -- 12 · Cosmic Ocean
        {id="comet_goldfish", name="Starwish Bunnyfin"},
        {id="orbit_jelly", name="Saturn Jellycat"},
        {id="aurora_manta", name="Frostwing Direwolf"},
        {id="meteor_shark", name="Meteor Megalodon"},
        {id="constellation_serpent", name="Starlace Kirin"},
        {id="the_last_whale", name="Prismwake Sovereign"},
    },
    { -- 13 · Lanternwake
        {id="exp2_wickfin_puff", name="Wickfin Puff"},
        {id="exp2_festival_crab", name="Festival Crab"},
        {id="exp2_firecracker_koi", name="Firecracker Koi"},
        {id="exp2_lantern_tassel", name="Lantern Tassel"},
        {id="exp2_fanwing_ray", name="Fanwing Ray"},
        {id="exp2_silkcord_eel", name="Silkcord Eel"},
        {id="exp2_shrineback_turtle", name="Shrineback Turtle"},
        {id="exp2_vermilion_hammerhead", name="Vermilion Hammerhead"},
        {id="exp2_thousand_flame_wyrm", name="Thousand Flame Wyrm"},
    },
    { -- 14 · Glass Orchard
        {id="exp2_pear_pip", name="Pear Pip"},
        {id="exp2_sugarshard_shrimp", name="Sugarshard Shrimp"},
        {id="exp2_crystal_guppy", name="Crystal Guppy"},
        {id="exp2_gemdrop_cuttle", name="Gemdrop Cuttle"},
        {id="exp2_orchid_manta", name="Orchid Manta"},
        {id="exp2_vineglass_eel", name="Vineglass Eel"},
        {id="exp2_rosy_prism_nautilus", name="Rosy Prism Nautilus"},
        {id="exp2_diamond_sawshark", name="Diamond Sawshark"},
        {id="exp2_the_orchard_whale", name="The Orchard Whale"},
    },
    { -- 15 · Thunderhead Reef
        {id="exp2_static_puff", name="Static Puff"},
        {id="exp2_stormcurl_snail", name="Stormcurl Snail"},
        {id="exp2_thunderkite_sailfin", name="Thunderkite Sailfin"},
        {id="exp2_raincloud_jelly", name="Raincloud Jelly"},
        {id="exp2_fulminant_ray", name="Fulminant Ray"},
        {id="exp2_arcflash_eel", name="Arcflash Eel"},
        {id="exp2_fortress_terrapin", name="Fortress Terrapin"},
        {id="exp2_voltsplit_orca", name="Voltsplit Orca"},
        {id="exp2_skybreaker_leviathan", name="Skybreaker Leviathan"},
    },
    { -- 16 · Honeycomb Hollow
        {id="exp2_bumble_dot", name="Bumble Dot"},
        {id="exp2_nectarclaw_crab", name="Nectarclaw Crab"},
        {id="exp2_honeystripe_angel", name="Honeystripe Angel"},
        {id="exp2_waxcap_octopus", name="Waxcap Octopus"},
        {id="exp2_marigold_manta", name="Marigold Manta"},
        {id="exp2_queen_bee_eel", name="Queen Bee Eel"},
        {id="exp2_honeycomb_tortoise", name="Honeycomb Tortoise"},
        {id="exp2_amber_hornshark", name="Amber Hornshark"},
        {id="exp2_royal_apiary_whale", name="Royal Apiary Whale"},
    },
    { -- 17 · Moonlit Carnival
        {id="exp2_popcorn_pip", name="Popcorn Pip"},
        {id="exp2_taffy_shrimp", name="Taffy Shrimp"},
        {id="exp2_carousel_betta", name="Carousel Betta"},
        {id="exp2_cotton_candy_jelly", name="Cotton Candy Jelly"},
        {id="exp2_confetti_ray", name="Confetti Ray"},
        {id="exp2_streamer_eel", name="Streamer Eel"},
        {id="exp2_pinwheel_nautilus", name="Pinwheel Nautilus"},
        {id="exp2_big_top_thresher", name="Big Top Thresher"},
        {id="exp2_midway_moon_dragon", name="Midway Moon Dragon"},
    },
    { -- 18 · Jade Dragon Pass
        {id="exp2_bamboo_sprout", name="Bamboo Sprout"},
        {id="exp2_dewbell_snail", name="Dewbell Snail"},
        {id="exp2_lotus_carp", name="Lotus Carp"},
        {id="exp2_jade_seal_squid", name="Jade Seal Squid"},
        {id="exp2_kitefin_manta", name="Kitefin Manta"},
        {id="exp2_mosswhisker_wyrm", name="Mosswhisker Wyrm"},
        {id="exp2_pagoda_turtle", name="Pagoda Turtle"},
        {id="exp2_guardian_lion_shark", name="Guardian Lion Shark"},
        {id="exp2_emperor_of_the_pass", name="Emperor of the Pass"},
    },
    { -- 19 · Clockwork Gulf
        {id="exp2_brass_button", name="Brass Button"},
        {id="exp2_ratchet_crab", name="Ratchet Crab"},
        {id="exp2_pendulum_discus", name="Pendulum Discus"},
        {id="exp2_minute_bell_jelly", name="Minute Bell Jelly"},
        {id="exp2_compass_ray", name="Compass Ray"},
        {id="exp2_winding_spring_eel", name="Winding Spring Eel"},
        {id="exp2_gearlock_nautilus", name="Gearlock Nautilus"},
        {id="exp2_escapement_sawfish", name="Escapement Sawfish"},
        {id="exp2_the_hourkeeper", name="The Hourkeeper"},
    },
    { -- 20 · Ribbon Aurora
        {id="exp2_snowcone_puff", name="Snowcone Puff"},
        {id="exp2_polar_ribbon_shrimp", name="Polar Ribbon Shrimp"},
        {id="exp2_prism_veiltail", name="Prism Veiltail"},
        {id="exp2_icicle_cuttle", name="Icicle Cuttle"},
        {id="exp2_sundog_ray", name="Sundog Ray"},
        {id="exp2_aurora_oarfish", name="Aurora Oarfish"},
        {id="exp2_glacier_arch_turtle", name="Glacier Arch Turtle"},
        {id="exp2_borealis_orca", name="Borealis Orca"},
        {id="exp2_skyveil_narwhal", name="Skyveil Narwhal"},
    },
    { -- 21 · Blooming Eclipse
        {id="exp2_rosebud_pip", name="Rosebud Pip"},
        {id="exp2_briar_snail", name="Briar Snail"},
        {id="exp2_hibiscus_lionfish", name="Hibiscus Lionfish"},
        {id="exp2_parasol_jelly", name="Parasol Jelly"},
        {id="exp2_velvet_petal_manta", name="Velvet Petal Manta"},
        {id="exp2_thornvine_eel", name="Thornvine Eel"},
        {id="exp2_nightrose_nautilus", name="Nightrose Nautilus"},
        {id="exp2_dark_sun_shark", name="Dark Sun Shark"},
        {id="exp2_the_last_daylily", name="The Last Daylily"},
    },
    { -- 22 · The Worldheart
        {id="exp2_heartseed", name="Heartseed"},
        {id="exp2_halo_crab", name="Halo Crab"},
        {id="exp2_goldleaf_seraph", name="Goldleaf Seraph"},
        {id="exp2_sunroot_octopus", name="Sunroot Octopus"},
        {id="exp2_angelwing_manta", name="Angelwing Manta"},
        {id="exp2_lifeline_serpent", name="Lifeline Serpent"},
        {id="exp2_worldtree_turtle", name="Worldtree Turtle"},
        {id="exp2_crown_of_tides", name="Crown of Tides"},
        {id="exp2_the_first_leviathan", name="The First Leviathan"},
    },
}
local schedules = {
    {Common="1", Uncommon="2", Rare="5", Epic="12", Legendary="32", Secret="125"},
    {Common="40", Uncommon="80", Rare="200", Epic="520", Legendary="1400", Secret="5200"},
    {Common="5000", Uncommon="10000", Rare="25000", Epic="70000", Legendary="190000", Secret="700000"},
    {Common="1000000", Uncommon="2000000", Rare="6000000", Epic="15000000", Legendary="40000000", Secret="150000000"},
    {Common="800000000", Uncommon="1600000000", Rare="4800000000", Epic="12800000000", Legendary="33600000000", Secret="128000000000"},
    {Common="400000000000", Uncommon="800000000000", Rare="2400000000000", Epic="6800000000000", Legendary="18000000000000", Secret="68000000000000"},
    {Common="300000000000000", Uncommon="600000000000000", Rare="1800000000000000", Epic="5400000000000000", Legendary="14400000000000000", Secret="54000000000000000"},
    {Common="3000000000000000000", Uncommon="9000000000000000000", Rare="21000000000000000000", Epic="57000000000000000000", Legendary="150000000000000000000", Secret="570000000000000000000"},
    {Common="12000000000000000000000", Uncommon="36000000000000000000000", Rare="84000000000000000000000", Epic="240000000000000000000000", Legendary="660000000000000000000000", Secret="2400000000000000000000000"},
    {Common="250000000000000000000000000", Uncommon="750000000000000000000000000", Rare="1750000000000000000000000000", Epic="5250000000000000000000000000", Legendary="15000000000000000000000000000", Secret="52500000000000000000000000000"},
    {Common="3000000000000000000000000000000", Uncommon="9000000000000000000000000000000", Rare="24000000000000000000000000000000", Epic="66000000000000000000000000000000", Legendary="186000000000000000000000000000000", Secret="675000000000000000000000000000000"},
    {Common="500000000000000000000000000000000000", Uncommon="1500000000000000000000000000000000000", Rare="4000000000000000000000000000000000000", Epic="12000000000000000000000000000000000000", Legendary="32000000000000000000000000000000000000", Secret="125000000000000000000000000000000000000"},
    {Common="10000000000000000000000000000000000000000", Uncommon="30000000000000000000000000000000000000000", Rare="80000000000000000000000000000000000000000", Epic="240000000000000000000000000000000000000000", Legendary="640000000000000000000000000000000000000000", Secret="2500000000000000000000000000000000000000000"},
    {Common="1000000000000000000000000000000000000000000", Uncommon="3000000000000000000000000000000000000000000", Rare="8000000000000000000000000000000000000000000", Epic="24000000000000000000000000000000000000000000", Legendary="64000000000000000000000000000000000000000000", Secret="250000000000000000000000000000000000000000000"},
    {Common="100000000000000000000000000000000000000000000", Uncommon="300000000000000000000000000000000000000000000", Rare="800000000000000000000000000000000000000000000", Epic="2400000000000000000000000000000000000000000000", Legendary="6400000000000000000000000000000000000000000000", Secret="25000000000000000000000000000000000000000000000"},
    {Common="10000000000000000000000000000000000000000000000", Uncommon="30000000000000000000000000000000000000000000000", Rare="80000000000000000000000000000000000000000000000", Epic="240000000000000000000000000000000000000000000000", Legendary="640000000000000000000000000000000000000000000000", Secret="2500000000000000000000000000000000000000000000000"},
    {Common="1000000000000000000000000000000000000000000000000", Uncommon="3000000000000000000000000000000000000000000000000", Rare="8000000000000000000000000000000000000000000000000", Epic="24000000000000000000000000000000000000000000000000", Legendary="64000000000000000000000000000000000000000000000000", Secret="250000000000000000000000000000000000000000000000000"},
    {Common="100000000000000000000000000000000000000000000000000", Uncommon="300000000000000000000000000000000000000000000000000", Rare="800000000000000000000000000000000000000000000000000", Epic="2400000000000000000000000000000000000000000000000000", Legendary="6400000000000000000000000000000000000000000000000000", Secret="25000000000000000000000000000000000000000000000000000"},
    {Common="10000000000000000000000000000000000000000000000000000", Uncommon="30000000000000000000000000000000000000000000000000000", Rare="80000000000000000000000000000000000000000000000000000", Epic="240000000000000000000000000000000000000000000000000000", Legendary="640000000000000000000000000000000000000000000000000000", Secret="2500000000000000000000000000000000000000000000000000000"},
    {Common="1000000000000000000000000000000000000000000000000000000", Uncommon="3000000000000000000000000000000000000000000000000000000", Rare="8000000000000000000000000000000000000000000000000000000", Epic="24000000000000000000000000000000000000000000000000000000", Legendary="64000000000000000000000000000000000000000000000000000000", Secret="250000000000000000000000000000000000000000000000000000000"},
    {Common="100000000000000000000000000000000000000000000000000000000", Uncommon="300000000000000000000000000000000000000000000000000000000", Rare="800000000000000000000000000000000000000000000000000000000", Epic="2400000000000000000000000000000000000000000000000000000000", Legendary="6400000000000000000000000000000000000000000000000000000000", Secret="25000000000000000000000000000000000000000000000000000000000"},
    {Common="10000000000000000000000000000000000000000000000000000000000", Uncommon="30000000000000000000000000000000000000000000000000000000000", Rare="80000000000000000000000000000000000000000000000000000000000", Epic="240000000000000000000000000000000000000000000000000000000000", Legendary="640000000000000000000000000000000000000000000000000000000000", Secret="2500000000000000000000000000000000000000000000000000000000000"},
}
-- Pin the intended minimums independently of the weighted draw. Fail on mismatched config.
local limits = {
    {start=0, label="Shallows", floor="1"},
    {start=50, label="Coral Kingdom", floor="40"},
    {start=200, label="Kelp Forest", floor="5000"},
    {start=500, label="Twilight Zone", floor="1000000"},
    {start=1000, label="Midnight Zone", floor="800000000"},
    {start=2500, label="Sunken City", floor="400000000000"},
    {start=5000, label="The Abyss", floor="300000000000000"},
    {start=10000, label="Volcanic Trench", floor="3000000000000000000"},
    {start=25000, label="Ancient Ocean", floor="12000000000000000000000"},
    {start=50000, label="Atlantis", floor="250000000000000000000000000"},
    {start=100000, label="The Void", floor="3000000000000000000000000000000"},
    {start=500000, label="Cosmic Ocean", floor="500000000000000000000000000000000000"},
    {start=1000000, label="Lanternwake", floor="10000000000000000000000000000000000000000"},
    {start=2000000, label="Glass Orchard", floor="1000000000000000000000000000000000000000000"},
    {start=3000000, label="Thunderhead Reef", floor="100000000000000000000000000000000000000000000"},
    {start=4000000, label="Honeycomb Hollow", floor="10000000000000000000000000000000000000000000000"},
    {start=5000000, label="Moonlit Carnival", floor="1000000000000000000000000000000000000000000000000"},
    {start=6000000, label="Jade Dragon Pass", floor="100000000000000000000000000000000000000000000000000"},
    {start=7000000, label="Clockwork Gulf", floor="10000000000000000000000000000000000000000000000000000"},
    {start=8000000, label="Ribbon Aurora", floor="1000000000000000000000000000000000000000000000000000000"},
    {start=9000000, label="Blooming Eclipse", floor="100000000000000000000000000000000000000000000000000000000"},
    {start=10000000, label="The Worldheart", floor="10000000000000000000000000000000000000000000000000000000000"},
}
local byId, historical = {}, {}
-- (phase 28) 22 biomes: the original twelve (six species each with their historical order, plus the
-- three Expansion 01 species) and the ten Beyond Cosmic biomes (nine species each, schema v2 only:
-- no legacy rarity, not behind the expansion switch, so `fish` = `all` = the nine, `expansion` = {}).
Pools.ORIGINAL = 12 -- the biomes that existed before Beyond Cosmic (legacy tiers, Expansion 01 switch)
assert(#Strength.depths == 22 and #Strength.names == 22 and #groups == 22 and #limits == 22 and #schedules == 22, "Expected all 22 biomes")
for i, zone in ipairs(limits) do
    assert(Strength.depths[i] == zone.start and Strength.names[i] == zone.label, "Depth configuration drift")
    assert(#groups[i] == (if i <= Pools.ORIGINAL then #tiers else 9) and schedules[i].Common == zone.floor, "Incomplete pool or incorrect minimum")
    if i > 1 then
        assert(zone.start > limits[i-1].start and Cash.compare(zone.floor,limits[i-1].floor) > 0)
    end
    for index in ipairs(tiers) do
        local amount=assert(schedules[i][tiers[index]])
        assert(Cash.valid(amount) and Cash.compare(amount,zone.floor)>=0)
        if index>1 then assert(Cash.compare(amount,schedules[i][tiers[index-1]])>0) end
    end
    for index, fish in ipairs(groups[i]) do
        assert(not byId[fish.id] and #fish.id > 0, "Species cannot appear in more than one biome")
        fish.stage = i
        byId[fish.id] = table.freeze(fish)
        if i <= Pools.ORIGINAL then historical[fish.id] = tiers[index] end
    end
    -- Preserve the original six historical mappings above. New entries only use schema v2.
    local all, added = table.clone(groups[i]), {}
    for _,entry in ipairs(Expansion.byStage[i] or {}) do
        assert(not byId[entry.id], "Expansion species ID collision")
        assert(entry.minDepth==zone.start and entry.maxDepthExclusive==Strength.depths[i+1], "Expansion depth drift")
        local fish=table.freeze({id=entry.id,name=entry.name,stage=i})
        byId[fish.id]=fish
        table.insert(all,fish)
        table.insert(added,fish)
    end
    if i <= Pools.ORIGINAL then
        assert(#all==9 and #added==3, "Expected six original plus three expansion species")
    else
        assert(#all==9 and #added==0, "Expected nine Beyond Cosmic species")
    end
    zone.byTier=table.freeze(schedules[i])
    zone.fish = table.freeze(groups[i])
    zone.expansion = table.freeze(added)
    zone.all = table.freeze(all)
    table.freeze(zone)
end
Pools.zones = table.freeze(limits)
Pools.byId = table.freeze(byId)
Pools.legacyTier = table.freeze(historical)
Pools.tiers = tiers
Pools.expansion = Expansion
-- the species a lift in `stage` rolls in: the original six, or the nine while the expansion is on
function Pools.pool(stage,enabled)
    local zone=assert(limits[stage],"Invalid landing biome")
    return if enabled==true then zone.all else zone.fish
end
function Pools.baseFor(id,tier)
    local entry=assert(byId[id],"Unknown species")
    return assert(limits[entry.stage].byTier[tier],"Missing or invalid saved rarity")
end
Pools.depths = Strength.depths

function Pools.at(meters)
    return Strength.biome(meters)
end

-- Never accept Strength.landing's optional max-distance default on an actual catch.
function Pools.confirm(a)
    assert(type(a)=="table" and type(a.landedMeters)=="number" and type(a.startStrength)=="number",
        "Missing confirmed landing or starting strength")
    local landing = Strength.landing(a.startStrength,a.landedMeters)
    assert(a.stage==nil or a.stage==landing.biome, "Stale biome on server attempt")
    return landing
end

function Pools.multiplier(stage,meters)
    assert(Pools.at(meters)==stage,"Species and confirmed landing disagree")
    if stage==11 then return 2^math.floor((meters-100000)/50000) end
    return 1
end

-- Per-fish minimum, before entitlements. Within The Void keep the eight existing bonuses.
function Pools.minimum(meters)
    local stage=Pools.at(meters)
    local minimum=limits[stage].floor
    if stage==11 then return Cash.mulSmall(minimum,Pools.multiplier(stage,meters)) end
    return minimum
end

function Pools.check(id,meters)
    local fish=assert(byId[id],"Unknown income fish")
    assert(fish.stage==Pools.at(meters),"Fish is outside its exclusive depth pool")
    return fish
end

return table.freeze(Pools)
