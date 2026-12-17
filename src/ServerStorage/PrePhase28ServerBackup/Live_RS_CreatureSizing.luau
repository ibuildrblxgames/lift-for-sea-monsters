--!nonstrict
-- LIFT FOR SEA MONSTERS / CreatureSizing (shared: server and client). THE ONE SOURCE of how big a
-- creature is SHOWN (phase 20, decision 3: "Both, milder rarity"). The owner's pack module
-- (Client/CreatureSizing.luau of Ocean-Expansion-and-Size-Fix) with the mild rarity factor added.
-- Pure presentation math. Never use any value here to calculate money, luck, odds or saved traits.
--
--   visual length (studs) = natural species span (1.5 .. 144; Data/CreatureSizes.json + phase 28 Balance/Species.csv)
--                           x the saved size's visual factor (Standard 1, Large 1.12, Giant 1.30, Colossal 1.60)
--                           x a mild rarity factor (Common 1.00, Uncommon 1.06, Rare 1.12, Epic 1.19,
--                             Legendary 1.27, Secret 1.35)
-- The metric is the longest dimension of the unanimated visible model. Proportions are the model's own.
--
-- API (an id is a kit id "goldfish" / "exp1_orbit_pea" or our catalog id "01-Sunstar-Koi" / "106-Orbit-Pea";
-- size is "Standard" | "Large" | "Giant" | "Colossal" | nil (= Standard); tier is 1..6 or a rarity name, nil = Common)
--   Sizing.span(id, size?, tier?) -> studs        the visual length (the pack's span when tier is nil)
--   Sizing.length(id, size?, tier?) -> studs      the same (a readable name for callers)
--   Sizing.natural(id) -> studs                   the Standard Common span
--   Sizing.ratio(id, size, w, h, d, tier?)        scale that makes a w x h x d display that long
--   Sizing.rarityFactor(tier) / Sizing.sizeFactor(size)
--   Sizing.kitId(id) -> kit id | nil, Sizing.has(id) -> boolean
--   Sizing.occupancy(span), Sizing.cameraDistance(w, h, d, fov, aspect, span)   reveal framing (pack)
--   Sizing.habitatScale(bounds, available, padding?)   ONE scale for all residents of one aquarium (pack)
--   Sizing.FLOOR = 1.5                            aquarium readability floor (decision 4)
local Sizing={}
local spans={
    ["goldfish"]=3, -- Sunstar Koi
    ["clownfish"]=3.8, -- Firefly Clownfox
    ["pufferfish"]=4.4, -- Thunderpuff
    ["green_sea_turtle"]=9, -- Lotus Isle Turtle
    ["sailfish"]=13, -- Dawnbreaker Marlin
    ["pearl_crab"]=18, -- Pearlclaw Titan
    ["blue_tang"]=4, -- Moonbow Tang
    ["seahorse"]=6.5, -- Rosefin Hippocamp
    ["manta_ray"]=22, -- Daybreak Manta
    ["hammerhead_shark"]=26, -- Boltjaw Hammerhead
    ["crown_octopus"]=20, -- Prism Bell Empress
    ["reef_dragon"]=38, -- Crownreef Wyrm
    ["kelp_bass"]=5, -- Jade Whiskercat
    ["sea_otter"]=7.5, -- Sunseed Otter
    ["moray_eel"]=19, -- Thornspine Eel
    ["leafy_sea_dragon"]=25, -- Petalbloom Kirin
    ["giant_pacific_octopus"]=42, -- Cinderbloom Kraken
    ["kelp_stag"]=33, -- Wildtide Stag
    ["lanternfish"]=3, -- Stardrop Sprite
    ["hatchetfish"]=4.8, -- Glacier Chick
    ["moon_jelly"]=16, -- Moonveil Jelly
    ["oarfish"]=34, -- Silkfin Kirin
    ["giant_squid"]=48, -- Starspell Squid
    ["dusk_kite"]=30, -- Daybreak Griffin
    ["viperfish"]=6, -- Voltjaw Whelp
    ["dumbo_octopus"]=8.5, -- Dreamtide Dumbo
    ["anglerfish"]=18, -- Lantern Lynx
    ["gulper_eel"]=44, -- Rift Hydra
    ["glass_shark"]=36, -- Shatterglass Orca
    ["midnight_sun"]=50, -- Eclipse Sunwolf
    ["tile_fish"]=4.8, -- Opalglass Koi
    ["coin_lobster"]=9, -- Crown Hermit
    ["bell_jelly"]=12, -- Chorus Cherub
    ["gargoyle_ray"]=26, -- Vault Gargoyle
    ["cathedral_turtle"]=42, -- Citadel Turtle
    ["clocktower_kraken"]=60, -- Clocktide Sovereign
    ["snailfish"]=2.4, -- Bubble Sprite
    ["ghost_shark"]=18, -- Veilfin Phantom
    ["black_dragonfish"]=26, -- Nightfire Angler
    ["sawtooth_whale"]=52, -- Thunder Sawhorn
    ["megalodon"]=76, -- Gilded Megalodon
    ["the_trench"]=68, -- Abyss Ape
    ["cinder_shrimp"]=3.2, -- Spark Shrimp
    ["basalt_crab"]=13, -- Volcano Claw
    ["lava_eel"]=32, -- Cindercoil Wyrm
    ["chimney_squid"]=40, -- Phoenix Squid
    ["obsidian_orca"]=58, -- Sunforge Orca
    ["caldera_titan"]=72, -- Caldera Lion
    ["trilobite"]=4.5, -- Aurora Trilobite
    ["ammonite"]=9, -- Spiral Seer
    ["dunkleosteus"]=28, -- Jade Ironjaw
    ["plesiosaur"]=38, -- Snowbloom Spirit
    ["mosasaurus"]=68, -- Glacier Mosasaur
    ["fossil_king"]=78, -- Frostback Fenrir
    ["marble_seahorse"]=10, -- Pearlfoam Unicorn
    ["shield_ray"]=25, -- Sunshield Ray
    ["trident_narwhal"]=36, -- Stormfork Narwhal
    ["palace_lionfish"]=22, -- Solarflare Lionfish
    ["golden_sea_dragon"]=84, -- Gilded Tide Dragon
    ["throne_leviathan"]=88, -- Thronebreaker Orca
    ["ink_minnow"]=4, -- Duskwing Imp
    ["blink_squid"]=28, -- Moonwatch Kraken
    ["mirror_ray"]=34, -- Glasswing Phantom
    ["eclipse_shark"]=54, -- Eclipse Hammerhead
    ["abyssal_hydra"]=92, -- Nighttide Hydra
    ["event_horizon"]=108, -- Singularity Wyrm
    ["comet_goldfish"]=5, -- Starwish Bunnyfin
    ["orbit_jelly"]=16, -- Saturn Jellycat
    ["aurora_manta"]=44, -- Frostwing Direwolf
    ["meteor_shark"]=82, -- Meteor Megalodon
    ["constellation_serpent"]=68, -- Starlace Kirin
    ["the_last_whale"]=120, -- Prismwake Sovereign
    ["exp1_bubblebun"]=2.4, -- Bubblebun
    ["exp1_mango_snapper"]=4.5, -- Mango Snapper
    ["exp1_pinwheel_puff"]=4, -- Pinwheel Puff
    ["exp1_rosette_ray"]=6.5, -- Rosette Ray
    ["exp1_bellreef_crab"]=5, -- Bellreef Crab
    ["exp1_crowncoral_colossus"]=18, -- Crowncoral Colossus
    ["exp1_fernfin_fox"]=7, -- Fernfin Fox
    ["exp1_lanternleaf_moth"]=8, -- Lanternleaf Moth
    ["exp1_rootjaw_grazer"]=24, -- Rootjaw Grazer
    ["exp1_velveteen_nautilus"]=6, -- Velveteen Nautilus
    ["exp1_moonribbon_eel"]=14, -- Moonribbon Eel
    ["exp1_dreambell_leviathan"]=22, -- Dreambell Leviathan
    ["exp1_lanternjaw_gecko"]=7, -- Lanternjaw Gecko
    ["exp1_nightglass_cuttle"]=12, -- Nightglass Cuttle
    ["exp1_cathedral_eel"]=42, -- Cathedral Eel
    ["exp1_coinback_cockle"]=5, -- Coinback Cockle
    ["exp1_mosaic_seahound"]=14, -- Mosaic Seahound
    ["exp1_harpfin_guardian"]=30, -- Harpfin Guardian
    ["exp1_pip_abyssal"]=3, -- Pip Abyssal
    ["exp1_riftcrest_scorpion"]=17, -- Riftcrest Scorpion
    ["exp1_maw_of_the_trench"]=64, -- Maw of the Trench
    ["exp1_ember_dumpling"]=3.6, -- Ember Dumpling
    ["exp1_forgefin_ram"]=18, -- Forgefin Ram
    ["exp1_caldera_basilisk"]=42, -- Caldera Basilisk
    ["exp1_opal_anomalocaris"]=9, -- Opal Anomalocaris
    ["exp1_tuskglacier_walrus"]=30, -- Tuskglacier Walrus
    ["exp1_boreal_crownback"]=60, -- Boreal Crownback
    ["exp1_pearlknight_shrimp"]=5, -- Pearlknight Shrimp
    ["exp1_solstice_seahorse"]=22, -- Solstice Seahorse
    ["exp1_tidegate_behemoth"]=46, -- Tidegate Behemoth
    ["exp1_inkblot_imp"]=3.6, -- Inkblot Imp
    ["exp1_riftglass_medusa"]=22, -- Riftglass Medusa
    ["exp1_nullfin_leviathan"]=78, -- Nullfin Leviathan
    ["exp1_orbit_pea"]=2.3, -- Orbit Pea
    ["exp1_prismtail_kitsune"]=24, -- Prismtail Kitsune
    ["exp1_astral_bloom_titan"]=90, -- Astral Bloom Titan
    -- (phase 28) Beyond Cosmic: the 90 natural spans of Balance/Species.csv (1.5 .. 144 studs)
    ["exp2_wickfin_puff"]=2.2, -- Wickfin Puff
    ["exp2_festival_crab"]=4, -- Festival Crab
    ["exp2_firecracker_koi"]=8, -- Firecracker Koi
    ["exp2_lantern_tassel"]=10, -- Lantern Tassel
    ["exp2_fanwing_ray"]=18, -- Fanwing Ray
    ["exp2_silkcord_eel"]=28, -- Silkcord Eel
    ["exp2_shrineback_turtle"]=36, -- Shrineback Turtle
    ["exp2_vermilion_hammerhead"]=48, -- Vermilion Hammerhead
    ["exp2_thousand_flame_wyrm"]=84, -- Thousand Flame Wyrm
    ["exp2_pear_pip"]=1.8, -- Pear Pip
    ["exp2_sugarshard_shrimp"]=3.6, -- Sugarshard Shrimp
    ["exp2_crystal_guppy"]=6, -- Crystal Guppy
    ["exp2_gemdrop_cuttle"]=13, -- Gemdrop Cuttle
    ["exp2_orchid_manta"]=22, -- Orchid Manta
    ["exp2_vineglass_eel"]=32, -- Vineglass Eel
    ["exp2_rosy_prism_nautilus"]=38, -- Rosy Prism Nautilus
    ["exp2_diamond_sawshark"]=58, -- Diamond Sawshark
    ["exp2_the_orchard_whale"]=96, -- The Orchard Whale
    ["exp2_static_puff"]=2.5, -- Static Puff
    ["exp2_stormcurl_snail"]=4, -- Stormcurl Snail
    ["exp2_thunderkite_sailfin"]=9, -- Thunderkite Sailfin
    ["exp2_raincloud_jelly"]=14, -- Raincloud Jelly
    ["exp2_fulminant_ray"]=25, -- Fulminant Ray
    ["exp2_arcflash_eel"]=34, -- Arcflash Eel
    ["exp2_fortress_terrapin"]=40, -- Fortress Terrapin
    ["exp2_voltsplit_orca"]=60, -- Voltsplit Orca
    ["exp2_skybreaker_leviathan"]=105, -- Skybreaker Leviathan
    ["exp2_bumble_dot"]=2, -- Bumble Dot
    ["exp2_nectarclaw_crab"]=4.5, -- Nectarclaw Crab
    ["exp2_honeystripe_angel"]=7, -- Honeystripe Angel
    ["exp2_waxcap_octopus"]=12, -- Waxcap Octopus
    ["exp2_marigold_manta"]=21, -- Marigold Manta
    ["exp2_queen_bee_eel"]=31, -- Queen Bee Eel
    ["exp2_honeycomb_tortoise"]=42, -- Honeycomb Tortoise
    ["exp2_amber_hornshark"]=54, -- Amber Hornshark
    ["exp2_royal_apiary_whale"]=92, -- Royal Apiary Whale
    ["exp2_popcorn_pip"]=1.6, -- Popcorn Pip
    ["exp2_taffy_shrimp"]=3.5, -- Taffy Shrimp
    ["exp2_carousel_betta"]=9, -- Carousel Betta
    ["exp2_cotton_candy_jelly"]=15, -- Cotton Candy Jelly
    ["exp2_confetti_ray"]=23, -- Confetti Ray
    ["exp2_streamer_eel"]=37, -- Streamer Eel
    ["exp2_pinwheel_nautilus"]=39, -- Pinwheel Nautilus
    ["exp2_big_top_thresher"]=64, -- Big Top Thresher
    ["exp2_midway_moon_dragon"]=100, -- Midway Moon Dragon
    ["exp2_bamboo_sprout"]=2.8, -- Bamboo Sprout
    ["exp2_dewbell_snail"]=5, -- Dewbell Snail
    ["exp2_lotus_carp"]=10, -- Lotus Carp
    ["exp2_jade_seal_squid"]=16, -- Jade Seal Squid
    ["exp2_kitefin_manta"]=26, -- Kitefin Manta
    ["exp2_mosswhisker_wyrm"]=41, -- Mosswhisker Wyrm
    ["exp2_pagoda_turtle"]=46, -- Pagoda Turtle
    ["exp2_guardian_lion_shark"]=62, -- Guardian Lion Shark
    ["exp2_emperor_of_the_pass"]=113, -- Emperor of the Pass
    ["exp2_brass_button"]=1.9, -- Brass Button
    ["exp2_ratchet_crab"]=4, -- Ratchet Crab
    ["exp2_pendulum_discus"]=8, -- Pendulum Discus
    ["exp2_minute_bell_jelly"]=11, -- Minute Bell Jelly
    ["exp2_compass_ray"]=24, -- Compass Ray
    ["exp2_winding_spring_eel"]=39, -- Winding Spring Eel
    ["exp2_gearlock_nautilus"]=45, -- Gearlock Nautilus
    ["exp2_escapement_sawfish"]=67, -- Escapement Sawfish
    ["exp2_the_hourkeeper"]=108, -- The Hourkeeper
    ["exp2_snowcone_puff"]=2.4, -- Snowcone Puff
    ["exp2_polar_ribbon_shrimp"]=4, -- Polar Ribbon Shrimp
    ["exp2_prism_veiltail"]=9, -- Prism Veiltail
    ["exp2_icicle_cuttle"]=17, -- Icicle Cuttle
    ["exp2_sundog_ray"]=28, -- Sundog Ray
    ["exp2_aurora_oarfish"]=44, -- Aurora Oarfish
    ["exp2_glacier_arch_turtle"]=48, -- Glacier Arch Turtle
    ["exp2_borealis_orca"]=68, -- Borealis Orca
    ["exp2_skyveil_narwhal"]=120, -- Skyveil Narwhal
    ["exp2_rosebud_pip"]=1.7, -- Rosebud Pip
    ["exp2_briar_snail"]=4.2, -- Briar Snail
    ["exp2_hibiscus_lionfish"]=8, -- Hibiscus Lionfish
    ["exp2_parasol_jelly"]=16, -- Parasol Jelly
    ["exp2_velvet_petal_manta"]=27, -- Velvet Petal Manta
    ["exp2_thornvine_eel"]=42, -- Thornvine Eel
    ["exp2_nightrose_nautilus"]=51, -- Nightrose Nautilus
    ["exp2_dark_sun_shark"]=72, -- Dark Sun Shark
    ["exp2_the_last_daylily"]=126, -- The Last Daylily
    ["exp2_heartseed"]=1.5, -- Heartseed
    ["exp2_halo_crab"]=4.8, -- Halo Crab
    ["exp2_goldleaf_seraph"]=11, -- Goldleaf Seraph
    ["exp2_sunroot_octopus"]=19, -- Sunroot Octopus
    ["exp2_angelwing_manta"]=34, -- Angelwing Manta
    ["exp2_lifeline_serpent"]=52, -- Lifeline Serpent
    ["exp2_worldtree_turtle"]=66, -- Worldtree Turtle
    ["exp2_crown_of_tides"]=85, -- Crown of Tides
    ["exp2_the_first_leviathan"]=144, -- The First Leviathan
}
local visual={Standard=1,Large=1.12,Giant=1.3,Colossal=1.6}
local rarity={Common=1,Uncommon=1.06,Rare=1.12,Epic=1.19,Legendary=1.27,Secret=1.35}
local order={"Common","Uncommon","Rare","Epic","Legendary","Secret"}
-- our catalog ids (Cash.kitId) -> kit ids, all 198 (decision 1; phase 28: 109..198). Cash is asked for anything else.
local catalog={
    ["01-Sunstar-Koi"]="goldfish",
    ["02-Firefly-Clownfox"]="clownfish",
    ["03-Thunderpuff"]="pufferfish",
    ["04-Lotus-Isle-Turtle"]="green_sea_turtle",
    ["05-Dawnbreaker-Marlin"]="sailfish",
    ["06-Pearlclaw-Titan"]="pearl_crab",
    ["07-Moonbow-Tang"]="blue_tang",
    ["08-Rosefin-Hippocamp"]="seahorse",
    ["09-Daybreak-Manta"]="manta_ray",
    ["10-Boltjaw-Hammerhead"]="hammerhead_shark",
    ["11-Prism-Bell-Empress"]="crown_octopus",
    ["12-Crownreef-Wyrm"]="reef_dragon",
    ["13-Jade-Whiskercat"]="kelp_bass",
    ["14-Sunseed-Otter"]="sea_otter",
    ["15-Thornspine-Eel"]="moray_eel",
    ["16-Petalbloom-Kirin"]="leafy_sea_dragon",
    ["17-Cinderbloom-Kraken"]="giant_pacific_octopus",
    ["18-Wildtide-Stag"]="kelp_stag",
    ["19-Stardrop-Sprite"]="lanternfish",
    ["20-Glacier-Chick"]="hatchetfish",
    ["21-Moonveil-Jelly"]="moon_jelly",
    ["22-Silkfin-Kirin"]="oarfish",
    ["23-Starspell-Squid"]="giant_squid",
    ["24-Daybreak-Griffin"]="dusk_kite",
    ["25-Voltjaw-Whelp"]="viperfish",
    ["26-Dreamtide-Dumbo"]="dumbo_octopus",
    ["27-Lantern-Lynx"]="anglerfish",
    ["28-Rift-Hydra"]="gulper_eel",
    ["29-Shatterglass-Orca"]="glass_shark",
    ["30-Eclipse-Sunwolf"]="midnight_sun",
    ["31-Opalglass-Koi"]="tile_fish",
    ["32-Crown-Hermit"]="coin_lobster",
    ["33-Chorus-Cherub"]="bell_jelly",
    ["34-Vault-Gargoyle"]="gargoyle_ray",
    ["35-Citadel-Turtle"]="cathedral_turtle",
    ["36-Clocktide-Sovereign"]="clocktower_kraken",
    ["37-Bubble-Sprite"]="snailfish",
    ["38-Veilfin-Phantom"]="ghost_shark",
    ["39-Nightfire-Angler"]="black_dragonfish",
    ["40-Thunder-Sawhorn"]="sawtooth_whale",
    ["41-Gilded-Megalodon"]="megalodon",
    ["42-Abyss-Ape"]="the_trench",
    ["43-Spark-Shrimp"]="cinder_shrimp",
    ["44-Volcano-Claw"]="basalt_crab",
    ["45-Cindercoil-Wyrm"]="lava_eel",
    ["46-Phoenix-Squid"]="chimney_squid",
    ["47-Sunforge-Orca"]="obsidian_orca",
    ["48-Caldera-Lion"]="caldera_titan",
    ["49-Aurora-Trilobite"]="trilobite",
    ["50-Spiral-Seer"]="ammonite",
    ["51-Jade-Ironjaw"]="dunkleosteus",
    ["52-Snowbloom-Spirit"]="plesiosaur",
    ["53-Glacier-Mosasaur"]="mosasaurus",
    ["54-Frostback-Fenrir"]="fossil_king",
    ["55-Pearlfoam-Unicorn"]="marble_seahorse",
    ["56-Sunshield-Ray"]="shield_ray",
    ["57-Stormfork-Narwhal"]="trident_narwhal",
    ["58-Solarflare-Lionfish"]="palace_lionfish",
    ["59-Gilded-Tide-Dragon"]="golden_sea_dragon",
    ["60-Thronebreaker-Orca"]="throne_leviathan",
    ["61-Duskwing-Imp"]="ink_minnow",
    ["62-Moonwatch-Kraken"]="blink_squid",
    ["63-Glasswing-Phantom"]="mirror_ray",
    ["64-Eclipse-Hammerhead"]="eclipse_shark",
    ["65-Nighttide-Hydra"]="abyssal_hydra",
    ["66-Singularity-Wyrm"]="event_horizon",
    ["67-Starwish-Bunnyfin"]="comet_goldfish",
    ["68-Saturn-Jellycat"]="orbit_jelly",
    ["69-Frostwing-Direwolf"]="aurora_manta",
    ["70-Meteor-Megalodon"]="meteor_shark",
    ["71-Starlace-Kirin"]="constellation_serpent",
    ["72-Prismwake-Sovereign"]="the_last_whale",
    ["73-Bubblebun"]="exp1_bubblebun",
    ["74-Mango-Snapper"]="exp1_mango_snapper",
    ["75-Pinwheel-Puff"]="exp1_pinwheel_puff",
    ["76-Rosette-Ray"]="exp1_rosette_ray",
    ["77-Bellreef-Crab"]="exp1_bellreef_crab",
    ["78-Crowncoral-Colossus"]="exp1_crowncoral_colossus",
    ["79-Fernfin-Fox"]="exp1_fernfin_fox",
    ["80-Lanternleaf-Moth"]="exp1_lanternleaf_moth",
    ["81-Rootjaw-Grazer"]="exp1_rootjaw_grazer",
    ["82-Velveteen-Nautilus"]="exp1_velveteen_nautilus",
    ["83-Moonribbon-Eel"]="exp1_moonribbon_eel",
    ["84-Dreambell-Leviathan"]="exp1_dreambell_leviathan",
    ["85-Lanternjaw-Gecko"]="exp1_lanternjaw_gecko",
    ["86-Nightglass-Cuttle"]="exp1_nightglass_cuttle",
    ["87-Cathedral-Eel"]="exp1_cathedral_eel",
    ["88-Coinback-Cockle"]="exp1_coinback_cockle",
    ["89-Mosaic-Seahound"]="exp1_mosaic_seahound",
    ["90-Harpfin-Guardian"]="exp1_harpfin_guardian",
    ["91-Pip-Abyssal"]="exp1_pip_abyssal",
    ["92-Riftcrest-Scorpion"]="exp1_riftcrest_scorpion",
    ["93-Maw-Of-The-Trench"]="exp1_maw_of_the_trench",
    ["94-Ember-Dumpling"]="exp1_ember_dumpling",
    ["95-Forgefin-Ram"]="exp1_forgefin_ram",
    ["96-Caldera-Basilisk"]="exp1_caldera_basilisk",
    ["97-Opal-Anomalocaris"]="exp1_opal_anomalocaris",
    ["98-Tuskglacier-Walrus"]="exp1_tuskglacier_walrus",
    ["99-Boreal-Crownback"]="exp1_boreal_crownback",
    ["100-Pearlknight-Shrimp"]="exp1_pearlknight_shrimp",
    ["101-Solstice-Seahorse"]="exp1_solstice_seahorse",
    ["102-Tidegate-Behemoth"]="exp1_tidegate_behemoth",
    ["103-Inkblot-Imp"]="exp1_inkblot_imp",
    ["104-Riftglass-Medusa"]="exp1_riftglass_medusa",
    ["105-Nullfin-Leviathan"]="exp1_nullfin_leviathan",
    ["106-Orbit-Pea"]="exp1_orbit_pea",
    ["107-Prismtail-Kitsune"]="exp1_prismtail_kitsune",
    ["108-Astral-Bloom-Titan"]="exp1_astral_bloom_titan",
    -- (phase 28) Beyond Cosmic 109..198 (work/bc28/IDS.md)
    ["109-Wickfin-Puff"]="exp2_wickfin_puff",
    ["110-Festival-Crab"]="exp2_festival_crab",
    ["111-Firecracker-Koi"]="exp2_firecracker_koi",
    ["112-Lantern-Tassel"]="exp2_lantern_tassel",
    ["113-Fanwing-Ray"]="exp2_fanwing_ray",
    ["114-Silkcord-Eel"]="exp2_silkcord_eel",
    ["115-Shrineback-Turtle"]="exp2_shrineback_turtle",
    ["116-Vermilion-Hammerhead"]="exp2_vermilion_hammerhead",
    ["117-Thousand-Flame-Wyrm"]="exp2_thousand_flame_wyrm",
    ["118-Pear-Pip"]="exp2_pear_pip",
    ["119-Sugarshard-Shrimp"]="exp2_sugarshard_shrimp",
    ["120-Crystal-Guppy"]="exp2_crystal_guppy",
    ["121-Gemdrop-Cuttle"]="exp2_gemdrop_cuttle",
    ["122-Orchid-Manta"]="exp2_orchid_manta",
    ["123-Vineglass-Eel"]="exp2_vineglass_eel",
    ["124-Rosy-Prism-Nautilus"]="exp2_rosy_prism_nautilus",
    ["125-Diamond-Sawshark"]="exp2_diamond_sawshark",
    ["126-The-Orchard-Whale"]="exp2_the_orchard_whale",
    ["127-Static-Puff"]="exp2_static_puff",
    ["128-Stormcurl-Snail"]="exp2_stormcurl_snail",
    ["129-Thunderkite-Sailfin"]="exp2_thunderkite_sailfin",
    ["130-Raincloud-Jelly"]="exp2_raincloud_jelly",
    ["131-Fulminant-Ray"]="exp2_fulminant_ray",
    ["132-Arcflash-Eel"]="exp2_arcflash_eel",
    ["133-Fortress-Terrapin"]="exp2_fortress_terrapin",
    ["134-Voltsplit-Orca"]="exp2_voltsplit_orca",
    ["135-Skybreaker-Leviathan"]="exp2_skybreaker_leviathan",
    ["136-Bumble-Dot"]="exp2_bumble_dot",
    ["137-Nectarclaw-Crab"]="exp2_nectarclaw_crab",
    ["138-Honeystripe-Angel"]="exp2_honeystripe_angel",
    ["139-Waxcap-Octopus"]="exp2_waxcap_octopus",
    ["140-Marigold-Manta"]="exp2_marigold_manta",
    ["141-Queen-Bee-Eel"]="exp2_queen_bee_eel",
    ["142-Honeycomb-Tortoise"]="exp2_honeycomb_tortoise",
    ["143-Amber-Hornshark"]="exp2_amber_hornshark",
    ["144-Royal-Apiary-Whale"]="exp2_royal_apiary_whale",
    ["145-Popcorn-Pip"]="exp2_popcorn_pip",
    ["146-Taffy-Shrimp"]="exp2_taffy_shrimp",
    ["147-Carousel-Betta"]="exp2_carousel_betta",
    ["148-Cotton-Candy-Jelly"]="exp2_cotton_candy_jelly",
    ["149-Confetti-Ray"]="exp2_confetti_ray",
    ["150-Streamer-Eel"]="exp2_streamer_eel",
    ["151-Pinwheel-Nautilus"]="exp2_pinwheel_nautilus",
    ["152-Big-Top-Thresher"]="exp2_big_top_thresher",
    ["153-Midway-Moon-Dragon"]="exp2_midway_moon_dragon",
    ["154-Bamboo-Sprout"]="exp2_bamboo_sprout",
    ["155-Dewbell-Snail"]="exp2_dewbell_snail",
    ["156-Lotus-Carp"]="exp2_lotus_carp",
    ["157-Jade-Seal-Squid"]="exp2_jade_seal_squid",
    ["158-Kitefin-Manta"]="exp2_kitefin_manta",
    ["159-Mosswhisker-Wyrm"]="exp2_mosswhisker_wyrm",
    ["160-Pagoda-Turtle"]="exp2_pagoda_turtle",
    ["161-Guardian-Lion-Shark"]="exp2_guardian_lion_shark",
    ["162-Emperor-Of-The-Pass"]="exp2_emperor_of_the_pass",
    ["163-Brass-Button"]="exp2_brass_button",
    ["164-Ratchet-Crab"]="exp2_ratchet_crab",
    ["165-Pendulum-Discus"]="exp2_pendulum_discus",
    ["166-Minute-Bell-Jelly"]="exp2_minute_bell_jelly",
    ["167-Compass-Ray"]="exp2_compass_ray",
    ["168-Winding-Spring-Eel"]="exp2_winding_spring_eel",
    ["169-Gearlock-Nautilus"]="exp2_gearlock_nautilus",
    ["170-Escapement-Sawfish"]="exp2_escapement_sawfish",
    ["171-The-Hourkeeper"]="exp2_the_hourkeeper",
    ["172-Snowcone-Puff"]="exp2_snowcone_puff",
    ["173-Polar-Ribbon-Shrimp"]="exp2_polar_ribbon_shrimp",
    ["174-Prism-Veiltail"]="exp2_prism_veiltail",
    ["175-Icicle-Cuttle"]="exp2_icicle_cuttle",
    ["176-Sundog-Ray"]="exp2_sundog_ray",
    ["177-Aurora-Oarfish"]="exp2_aurora_oarfish",
    ["178-Glacier-Arch-Turtle"]="exp2_glacier_arch_turtle",
    ["179-Borealis-Orca"]="exp2_borealis_orca",
    ["180-Skyveil-Narwhal"]="exp2_skyveil_narwhal",
    ["181-Rosebud-Pip"]="exp2_rosebud_pip",
    ["182-Briar-Snail"]="exp2_briar_snail",
    ["183-Hibiscus-Lionfish"]="exp2_hibiscus_lionfish",
    ["184-Parasol-Jelly"]="exp2_parasol_jelly",
    ["185-Velvet-Petal-Manta"]="exp2_velvet_petal_manta",
    ["186-Thornvine-Eel"]="exp2_thornvine_eel",
    ["187-Nightrose-Nautilus"]="exp2_nightrose_nautilus",
    ["188-Dark-Sun-Shark"]="exp2_dark_sun_shark",
    ["189-The-Last-Daylily"]="exp2_the_last_daylily",
    ["190-Heartseed"]="exp2_heartseed",
    ["191-Halo-Crab"]="exp2_halo_crab",
    ["192-Goldleaf-Seraph"]="exp2_goldleaf_seraph",
    ["193-Sunroot-Octopus"]="exp2_sunroot_octopus",
    ["194-Angelwing-Manta"]="exp2_angelwing_manta",
    ["195-Lifeline-Serpent"]="exp2_lifeline_serpent",
    ["196-Worldtree-Turtle"]="exp2_worldtree_turtle",
    ["197-Crown-Of-Tides"]="exp2_crown_of_tides",
    ["198-The-First-Leviathan"]="exp2_the_first_leviathan",
}
Sizing.spans=table.freeze(spans)
Sizing.visual=table.freeze(visual)
Sizing.rarity=table.freeze(rarity)
Sizing.rarityOrder=table.freeze(order)
Sizing.catalog=table.freeze(catalog)
Sizing.FLOOR=1.5
local cash=nil
local function kitOf(id)
    if type(id)~="string" then return nil end
    if spans[id] then return id end
    local kit=catalog[id]
    if kit then return kit end
    if cash==nil then
        cash=false
        local RS=game:GetService("ReplicatedStorage")
        local ocean=RS:FindFirstChild("Ocean")
        local m=ocean and ocean:FindFirstChild("Cash")
        if m then
            local ok,c=pcall(require,m)
            if ok and type(c)=="table" and type(c.kitId)=="table" then cash=c end
        end
    end
    kit=cash and cash.kitId[id]
    if type(kit)=="string" and spans[kit] then return kit end
    return nil
end
local function positive(n)
    assert(type(n)=="number" and n>0 and n<math.huge,"Invalid physical dimension")
    return n
end
function Sizing.kitId(id)
    return kitOf(id)
end
function Sizing.has(id)
    return kitOf(id)~=nil
end
function Sizing.rarityFactor(tier)
    if tier==nil then return 1 end
    if type(tier)=="string" and rarity[tier] then return rarity[tier] end
    local n=tonumber(tier)
    assert(n and n==n,"Unknown rarity")
    return rarity[order[math.clamp(math.floor(n+.5),1,6)]]
end
function Sizing.sizeFactor(size)
    return assert(visual[size or "Standard"],"Unknown specimen size")
end
function Sizing.natural(id)
    return assert(spans[kitOf(id) or ""],"Missing natural species size")
end
function Sizing.span(id,size,tier)
    local s=assert(spans[kitOf(id) or ""],"Missing natural species size")*assert(visual[size or "Standard"],"Unknown specimen size")
    if tier~=nil then s*=Sizing.rarityFactor(tier) end
    return s
end
Sizing.length=Sizing.span
function Sizing.ratio(id,size,width,height,depth,tier)
    return Sizing.span(id,size,tier)/math.max(positive(width),positive(height),positive(depth))
end
-- Bigger creatures occupy more of the short screen axis; small ones are not enlarged to fill it.
function Sizing.occupancy(span)
    return math.clamp(.24+.56*math.log(1+positive(span)/4)/math.log(31),.28,.80)
end
function Sizing.cameraDistance(width,height,depth,fov,aspect,span)
    assert(fov>=20 and fov<=90)
    local v=math.rad(fov)*.5
    local h=math.atan(math.tan(v)*positive(aspect))
    local radius=.5*math.sqrt(positive(width)^2+positive(height)^2+positive(depth)^2)*1.12
    -- Bounding sphere + 12% motion allowance, with vertical/horizontal FOV accounted for.
    return radius/(math.sin(math.min(v,h))*Sizing.occupancy(span))
end
-- Calculate ONE fitting scale for every fish in the same aquarium, keeping their size ratios.
-- Supply already natural-sized, unanimated bounds. Separately reserve swim/turn clearance.
function Sizing.habitatScale(bounds,available,padding)
    padding=padding or .70
    assert(padding>0 and padding<=1 and #bounds>0)
    local k=1
    for _,b in ipairs(bounds) do
        k=math.min(k,positive(available.X)*padding/positive(b.X),positive(available.Y)*padding/positive(b.Y),positive(available.Z)*padding/positive(b.Z))
    end
    return k
end
return table.freeze(Sizing)
