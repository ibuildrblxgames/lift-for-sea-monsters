--!nonstrict
-- LIFT FOR SEA MONSTERS / CreatureSizing (shared: server and client). THE ONE SOURCE of how big a
-- creature is SHOWN (phase 20, decision 3: "Both, milder rarity"). The owner's pack module
-- (Client/CreatureSizing.luau of Ocean-Expansion-and-Size-Fix) with the mild rarity factor added.
-- Pure presentation math. Never use any value here to calculate money, luck, odds or saved traits.
--
--   visual length (studs) = natural species span (2.3 .. 120, Data/CreatureSizes.json)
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
}
local visual={Standard=1,Large=1.12,Giant=1.3,Colossal=1.6}
local rarity={Common=1,Uncommon=1.06,Rare=1.12,Epic=1.19,Legendary=1.27,Secret=1.35}
local order={"Common","Uncommon","Rare","Epic","Legendary","Secret"}
-- our catalog ids (Cash.kitId) -> kit ids, all 108 (decision 1). Cash is asked for anything else.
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
