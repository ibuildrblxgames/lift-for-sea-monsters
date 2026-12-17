-- Current economy roster, in the existing biome and rarity order.
-- Lift For Sea Monsters phase 20: the 36 expansion ids follow the 72 (no rarity: every copy rolls its own).
local Directory = {
    ids={"goldfish","clownfish","pufferfish","green_sea_turtle","sailfish","pearl_crab","blue_tang","seahorse","manta_ray","hammerhead_shark","crown_octopus","reef_dragon","kelp_bass","sea_otter","moray_eel","leafy_sea_dragon","giant_pacific_octopus","kelp_stag","lanternfish","hatchetfish","moon_jelly","oarfish","giant_squid","dusk_kite","viperfish","dumbo_octopus","anglerfish","gulper_eel","glass_shark","midnight_sun","tile_fish","coin_lobster","bell_jelly","gargoyle_ray","cathedral_turtle","clocktower_kraken","snailfish","ghost_shark","black_dragonfish","sawtooth_whale","megalodon","the_trench","cinder_shrimp","basalt_crab","lava_eel","chimney_squid","obsidian_orca","caldera_titan","trilobite","ammonite","dunkleosteus","plesiosaur","mosasaurus","fossil_king","marble_seahorse","shield_ray","trident_narwhal","palace_lionfish","golden_sea_dragon","throne_leviathan","ink_minnow","blink_squid","mirror_ray","eclipse_shark","abyssal_hydra","event_horizon","comet_goldfish","orbit_jelly","aurora_manta","meteor_shark","constellation_serpent","the_last_whale","exp1_bubblebun","exp1_mango_snapper","exp1_pinwheel_puff","exp1_rosette_ray","exp1_bellreef_crab","exp1_crowncoral_colossus","exp1_fernfin_fox","exp1_lanternleaf_moth","exp1_rootjaw_grazer","exp1_velveteen_nautilus","exp1_moonribbon_eel","exp1_dreambell_leviathan","exp1_lanternjaw_gecko","exp1_nightglass_cuttle","exp1_cathedral_eel","exp1_coinback_cockle","exp1_mosaic_seahound","exp1_harpfin_guardian","exp1_pip_abyssal","exp1_riftcrest_scorpion","exp1_maw_of_the_trench","exp1_ember_dumpling","exp1_forgefin_ram","exp1_caldera_basilisk","exp1_opal_anomalocaris","exp1_tuskglacier_walrus","exp1_boreal_crownback","exp1_pearlknight_shrimp","exp1_solstice_seahorse","exp1_tidegate_behemoth","exp1_inkblot_imp","exp1_riftglass_medusa","exp1_nullfin_leviathan","exp1_orbit_pea","exp1_prismtail_kitsune","exp1_astral_bloom_titan"},
    foods={"bread_bite","reef_shrimp","kelp_roll","glow_rings","lantern_roe","crown_claw","abyss_tuna","lava_lobster","frost_snail","trident_sushi","voidberry","cosmic_starfruit"},
    fish={
        ["exp1_bubblebun"]={name="Bubblebun",zone=1,family="slug",expansion=true},
        ["exp1_mango_snapper"]={name="Mango Snapper",zone=1,family="fish",expansion=true},
        ["exp1_pinwheel_puff"]={name="Pinwheel Puff",zone=1,family="puffer",expansion=true},
        ["exp1_rosette_ray"]={name="Rosette Ray",zone=2,family="ray",expansion=true},
        ["exp1_bellreef_crab"]={name="Bellreef Crab",zone=2,family="crab",expansion=true},
        ["exp1_crowncoral_colossus"]={name="Crowncoral Colossus",zone=2,family="guardian",expansion=true},
        ["exp1_fernfin_fox"]={name="Fernfin Fox",zone=3,family="fox",expansion=true},
        ["exp1_lanternleaf_moth"]={name="Lanternleaf Moth",zone=3,family="moth",expansion=true},
        ["exp1_rootjaw_grazer"]={name="Rootjaw Grazer",zone=3,family="grazer",expansion=true},
        ["exp1_velveteen_nautilus"]={name="Velveteen Nautilus",zone=4,family="nautilus",expansion=true},
        ["exp1_moonribbon_eel"]={name="Moonribbon Eel",zone=4,family="eel",expansion=true},
        ["exp1_dreambell_leviathan"]={name="Dreambell Leviathan",zone=4,family="jelly",expansion=true},
        ["exp1_lanternjaw_gecko"]={name="Lanternjaw Gecko",zone=5,family="gecko",expansion=true},
        ["exp1_nightglass_cuttle"]={name="Nightglass Cuttle",zone=5,family="cuttle",expansion=true},
        ["exp1_cathedral_eel"]={name="Cathedral Eel",zone=5,family="eel",expansion=true},
        ["exp1_coinback_cockle"]={name="Coinback Cockle",zone=6,family="clam",expansion=true},
        ["exp1_mosaic_seahound"]={name="Mosaic Seahound",zone=6,family="hound",expansion=true},
        ["exp1_harpfin_guardian"]={name="Harpfin Guardian",zone=6,family="ray",expansion=true},
        ["exp1_pip_abyssal"]={name="Pip Abyssal",zone=7,family="star",expansion=true},
        ["exp1_riftcrest_scorpion"]={name="Riftcrest Scorpion",zone=7,family="scorpion",expansion=true},
        ["exp1_maw_of_the_trench"]={name="Maw of the Trench",zone=7,family="whale",expansion=true},
        ["exp1_ember_dumpling"]={name="Ember Dumpling",zone=8,family="snail",expansion=true},
        ["exp1_forgefin_ram"]={name="Forgefin Ram",zone=8,family="ram",expansion=true},
        ["exp1_caldera_basilisk"]={name="Caldera Basilisk",zone=8,family="basilisk",expansion=true},
        ["exp1_opal_anomalocaris"]={name="Opal Anomalocaris",zone=9,family="shrimp",expansion=true},
        ["exp1_tuskglacier_walrus"]={name="Tuskglacier Walrus",zone=9,family="walrus",expansion=true},
        ["exp1_boreal_crownback"]={name="Boreal Crownback",zone=9,family="sturgeon",expansion=true},
        ["exp1_pearlknight_shrimp"]={name="Pearlknight Shrimp",zone=10,family="shrimp",expansion=true},
        ["exp1_solstice_seahorse"]={name="Solstice Seahorse",zone=10,family="seahorse",expansion=true},
        ["exp1_tidegate_behemoth"]={name="Tidegate Behemoth",zone=10,family="turtle",expansion=true},
        ["exp1_inkblot_imp"]={name="Inkblot Imp",zone=11,family="octopus",expansion=true},
        ["exp1_riftglass_medusa"]={name="Riftglass Medusa",zone=11,family="jelly",expansion=true},
        ["exp1_nullfin_leviathan"]={name="Nullfin Leviathan",zone=11,family="ray_eel",expansion=true},
        ["exp1_orbit_pea"]={name="Orbit Pea",zone=12,family="puffer",expansion=true},
        ["exp1_prismtail_kitsune"]={name="Prismtail Kitsune",zone=12,family="fox",expansion=true},
        ["exp1_astral_bloom_titan"]={name="Astral Bloom Titan",zone=12,family="whale",expansion=true},
        ["goldfish"]={name="Sunstar Koi",zone=1,rarity="Common"},
        ["clownfish"]={name="Firefly Clownfox",zone=1,rarity="Uncommon"},
        ["pufferfish"]={name="Thunderpuff",zone=1,rarity="Rare"},
        ["green_sea_turtle"]={name="Lotus Isle Turtle",zone=1,rarity="Epic"},
        ["sailfish"]={name="Dawnbreaker Marlin",zone=1,rarity="Legendary"},
        ["pearl_crab"]={name="Pearlclaw Titan",zone=1,rarity="Secret"},
        ["blue_tang"]={name="Moonbow Tang",zone=2,rarity="Common"},
        ["seahorse"]={name="Rosefin Hippocamp",zone=2,rarity="Uncommon"},
        ["manta_ray"]={name="Daybreak Manta",zone=2,rarity="Rare"},
        ["hammerhead_shark"]={name="Boltjaw Hammerhead",zone=2,rarity="Epic"},
        ["crown_octopus"]={name="Prism Bell Empress",zone=2,rarity="Legendary"},
        ["reef_dragon"]={name="Crownreef Wyrm",zone=2,rarity="Secret"},
        ["kelp_bass"]={name="Jade Whiskercat",zone=3,rarity="Common"},
        ["sea_otter"]={name="Sunseed Otter",zone=3,rarity="Uncommon"},
        ["moray_eel"]={name="Thornspine Eel",zone=3,rarity="Rare"},
        ["leafy_sea_dragon"]={name="Petalbloom Kirin",zone=3,rarity="Epic"},
        ["giant_pacific_octopus"]={name="Cinderbloom Kraken",zone=3,rarity="Legendary"},
        ["kelp_stag"]={name="Wildtide Stag",zone=3,rarity="Secret"},
        ["lanternfish"]={name="Stardrop Sprite",zone=4,rarity="Common"},
        ["hatchetfish"]={name="Glacier Chick",zone=4,rarity="Uncommon"},
        ["moon_jelly"]={name="Moonveil Jelly",zone=4,rarity="Rare"},
        ["oarfish"]={name="Silkfin Kirin",zone=4,rarity="Epic"},
        ["giant_squid"]={name="Starspell Squid",zone=4,rarity="Legendary"},
        ["dusk_kite"]={name="Daybreak Griffin",zone=4,rarity="Secret"},
        ["viperfish"]={name="Voltjaw Whelp",zone=5,rarity="Common"},
        ["dumbo_octopus"]={name="Dreamtide Dumbo",zone=5,rarity="Uncommon"},
        ["anglerfish"]={name="Lantern Lynx",zone=5,rarity="Rare"},
        ["gulper_eel"]={name="Rift Hydra",zone=5,rarity="Epic"},
        ["glass_shark"]={name="Shatterglass Orca",zone=5,rarity="Legendary"},
        ["midnight_sun"]={name="Eclipse Sunwolf",zone=5,rarity="Secret"},
        ["tile_fish"]={name="Opalglass Koi",zone=6,rarity="Common"},
        ["coin_lobster"]={name="Crown Hermit",zone=6,rarity="Uncommon"},
        ["bell_jelly"]={name="Chorus Cherub",zone=6,rarity="Rare"},
        ["gargoyle_ray"]={name="Vault Gargoyle",zone=6,rarity="Epic"},
        ["cathedral_turtle"]={name="Citadel Turtle",zone=6,rarity="Legendary"},
        ["clocktower_kraken"]={name="Clocktide Sovereign",zone=6,rarity="Secret"},
        ["snailfish"]={name="Bubble Sprite",zone=7,rarity="Common"},
        ["ghost_shark"]={name="Veilfin Phantom",zone=7,rarity="Uncommon"},
        ["black_dragonfish"]={name="Nightfire Angler",zone=7,rarity="Rare"},
        ["sawtooth_whale"]={name="Thunder Sawhorn",zone=7,rarity="Epic"},
        ["megalodon"]={name="Gilded Megalodon",zone=7,rarity="Legendary"},
        ["the_trench"]={name="Abyss Ape",zone=7,rarity="Secret"},
        ["cinder_shrimp"]={name="Spark Shrimp",zone=8,rarity="Common"},
        ["basalt_crab"]={name="Volcano Claw",zone=8,rarity="Uncommon"},
        ["lava_eel"]={name="Cindercoil Wyrm",zone=8,rarity="Rare"},
        ["chimney_squid"]={name="Phoenix Squid",zone=8,rarity="Epic"},
        ["obsidian_orca"]={name="Sunforge Orca",zone=8,rarity="Legendary"},
        ["caldera_titan"]={name="Caldera Lion",zone=8,rarity="Secret"},
        ["trilobite"]={name="Aurora Trilobite",zone=9,rarity="Common"},
        ["ammonite"]={name="Spiral Seer",zone=9,rarity="Uncommon"},
        ["dunkleosteus"]={name="Jade Ironjaw",zone=9,rarity="Rare"},
        ["plesiosaur"]={name="Snowbloom Spirit",zone=9,rarity="Epic"},
        ["mosasaurus"]={name="Glacier Mosasaur",zone=9,rarity="Legendary"},
        ["fossil_king"]={name="Frostback Fenrir",zone=9,rarity="Secret"},
        ["marble_seahorse"]={name="Pearlfoam Unicorn",zone=10,rarity="Common"},
        ["shield_ray"]={name="Sunshield Ray",zone=10,rarity="Uncommon"},
        ["trident_narwhal"]={name="Stormfork Narwhal",zone=10,rarity="Rare"},
        ["palace_lionfish"]={name="Solarflare Lionfish",zone=10,rarity="Epic"},
        ["golden_sea_dragon"]={name="Gilded Tide Dragon",zone=10,rarity="Legendary"},
        ["throne_leviathan"]={name="Thronebreaker Orca",zone=10,rarity="Secret"},
        ["ink_minnow"]={name="Duskwing Imp",zone=11,rarity="Common"},
        ["blink_squid"]={name="Moonwatch Kraken",zone=11,rarity="Uncommon"},
        ["mirror_ray"]={name="Glasswing Phantom",zone=11,rarity="Rare"},
        ["eclipse_shark"]={name="Eclipse Hammerhead",zone=11,rarity="Epic"},
        ["abyssal_hydra"]={name="Nighttide Hydra",zone=11,rarity="Legendary"},
        ["event_horizon"]={name="Singularity Wyrm",zone=11,rarity="Secret"},
        ["comet_goldfish"]={name="Starwish Bunnyfin",zone=12,rarity="Common"},
        ["orbit_jelly"]={name="Saturn Jellycat",zone=12,rarity="Uncommon"},
        ["aurora_manta"]={name="Frostwing Direwolf",zone=12,rarity="Rare"},
        ["meteor_shark"]={name="Meteor Megalodon",zone=12,rarity="Epic"},
        ["constellation_serpent"]={name="Starlace Kirin",zone=12,rarity="Legendary"},
        ["the_last_whale"]={name="Prismwake Sovereign",zone=12,rarity="Secret"},
    },
}
-- (phase 20) The expansion's models are ReplicatedStorage.OceanAssets.Creatures["<catalog id>"] (the folder
-- the 72 live in), found through the shared Cash adapter (Cash.catalogId[kitId]); the kit's own lookups
-- (OceanCreatures/<id>, then Art/Zone<n>) have none of them. Returns the template Model or nil.
function Directory.model(id)
    local RS=game:GetService("ReplicatedStorage")
    local catalogId=id
    local ocean=RS:FindFirstChild("Ocean")
    local cash=ocean and ocean:FindFirstChild("Cash")
    if cash and type(id)=="string" then
        local ok,c=pcall(require,cash)
        if ok and type(c)=="table" and type(c.catalogId)=="table" and type(c.catalogId[id])=="string" then catalogId=c.catalogId[id] end
    end
    local assets=RS:FindFirstChild("OceanAssets")
    local folder=assets and assets:FindFirstChild("Creatures")
    local m=folder and type(catalogId)=="string" and folder:FindFirstChild(catalogId)
    return (m and m:IsA("Model")) and m or nil
end
function Directory.isExpansion(id)
    local e=Directory.fish[id]
    return e~=nil and e.expansion==true
end
return Directory
