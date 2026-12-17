-- Example module for Lift the Ocean! Store under ServerScriptService alongside BigCash.
-- Caller resolves owned, active tank specimens and earned Cosmic stage on the server.
-- This file only calculates income and cash amounts. It does not award or save anything.
local Cash = require(script.Parent.BigCash)
local Income = {}
Income.base=table.freeze({
    -- 1  Shallows
    ["goldfish"] = "1", -- Sunstar Koi
    ["clownfish"] = "2", -- Firefly Clownfox
    ["pufferfish"] = "5", -- Thunderpuff
    ["green_sea_turtle"] = "12", -- Lotus Isle Turtle
    ["sailfish"] = "25", -- Dawnbreaker Marlin
    ["pearl_crab"] = "100", -- Pearlclaw Titan
    -- 2  Coral Kingdom
    ["blue_tang"] = "40", -- Moonbow Tang
    ["seahorse"] = "80", -- Rosefin Hippocamp
    ["manta_ray"] = "200", -- Daybreak Manta
    ["hammerhead_shark"] = "480", -- Boltjaw Hammerhead
    ["crown_octopus"] = "1000", -- Prism Bell Empress
    ["reef_dragon"] = "4000", -- Crownreef Wyrm
    -- 3  Kelp Forest
    ["kelp_bass"] = "2000", -- Jade Whiskercat
    ["sea_otter"] = "6000", -- Sunseed Otter
    ["moray_eel"] = "16000", -- Thornspine Eel
    ["leafy_sea_dragon"] = "50000", -- Petalbloom Kirin
    ["giant_pacific_octopus"] = "120000", -- Cinderbloom Kraken
    ["kelp_stag"] = "600000", -- Wildtide Stag
    -- 4  Twilight Zone
    ["lanternfish"] = "200000", -- Stardrop Sprite
    ["hatchetfish"] = "600000", -- Glacier Chick
    ["moon_jelly"] = "1600000", -- Moonveil Jelly
    ["oarfish"] = "5000000", -- Silkfin Kirin
    ["giant_squid"] = "12000000", -- Starspell Squid
    ["dusk_kite"] = "60000000", -- Daybreak Griffin
    -- 5  Midnight Zone
    ["viperfish"] = "40000000", -- Voltjaw Whelp
    ["dumbo_octopus"] = "160000000", -- Dreamtide Dumbo
    ["anglerfish"] = "640000000", -- Lantern Lynx
    ["gulper_eel"] = "4000000000", -- Rift Hydra
    ["glass_shark"] = "16000000000", -- Shatterglass Orca
    ["midnight_sun"] = "100000000000", -- Eclipse Sunwolf
    -- 6  Sunken City
    ["tile_fish"] = "20000000000", -- Opalglass Koi
    ["coin_lobster"] = "80000000000", -- Crown Hermit
    ["bell_jelly"] = "320000000000", -- Chorus Cherub
    ["gargoyle_ray"] = "2000000000000", -- Vault Gargoyle
    ["cathedral_turtle"] = "8000000000000", -- Citadel Turtle
    ["clocktower_kraken"] = "50000000000000", -- Clocktide Sovereign
    -- 7  The Abyss
    ["snailfish"] = "20000000000000", -- Bubble Sprite
    ["ghost_shark"] = "80000000000000", -- Veilfin Phantom
    ["black_dragonfish"] = "320000000000000", -- Nightfire Angler
    ["sawtooth_whale"] = "2000000000000000", -- Thunder Sawhorn
    ["megalodon"] = "8000000000000000", -- Gilded Megalodon
    ["the_trench"] = "50000000000000000", -- Abyss Ape
    -- 8  Volcanic Trench
    ["cinder_shrimp"] = "20000000000000000", -- Spark Shrimp
    ["basalt_crab"] = "100000000000000000", -- Volcano Claw
    ["lava_eel"] = "500000000000000000", -- Cindercoil Wyrm
    ["chimney_squid"] = "4000000000000000000", -- Phoenix Squid
    ["obsidian_orca"] = "50000000000000000000", -- Sunforge Orca
    ["caldera_titan"] = "400000000000000000000", -- Caldera Lion
    -- 9  Ancient Ocean
    ["trilobite"] = "100000000000000000000", -- Aurora Trilobite
    ["ammonite"] = "500000000000000000000", -- Spiral Seer
    ["dunkleosteus"] = "2500000000000000000000", -- Jade Ironjaw
    ["plesiosaur"] = "20000000000000000000000", -- Snowbloom Spirit
    ["mosasaurus"] = "250000000000000000000000", -- Glacier Mosasaur
    ["fossil_king"] = "2000000000000000000000000", -- Frostback Fenrir
    -- 10  Atlantis
    ["marble_seahorse"] = "1000000000000000000000000", -- Pearlfoam Unicorn
    ["shield_ray"] = "5000000000000000000000000", -- Sunshield Ray
    ["trident_narwhal"] = "40000000000000000000000000", -- Stormfork Narwhal
    ["palace_lionfish"] = "500000000000000000000000000", -- Solarflare Lionfish
    ["golden_sea_dragon"] = "5000000000000000000000000000", -- Gilded Tide Dragon
    ["throne_leviathan"] = "50000000000000000000000000000", -- Thronebreaker Orca
    -- 11  The Void
    ["ink_minnow"] = "10000000000000000000000000000", -- Duskwing Imp
    ["blink_squid"] = "50000000000000000000000000000", -- Moonwatch Kraken
    ["mirror_ray"] = "400000000000000000000000000000", -- Glasswing Phantom
    ["eclipse_shark"] = "5000000000000000000000000000000", -- Eclipse Hammerhead
    ["abyssal_hydra"] = "50000000000000000000000000000000", -- Nighttide Hydra
    ["event_horizon"] = "500000000000000000000000000000000", -- Singularity Wyrm
    -- 12  Cosmic Ocean
    ["comet_goldfish"] = "100000000000000000000000000000000", -- Starwish Bunnyfin
    ["orbit_jelly"] = "500000000000000000000000000000000", -- Saturn Jellycat
    ["aurora_manta"] = "4000000000000000000000000000000000", -- Frostwing Direwolf
    ["meteor_shark"] = "50000000000000000000000000000000000", -- Meteor Megalodon
    ["constellation_serpent"] = "500000000000000000000000000000000000", -- Starlace Kirin
    ["the_last_whale"] = "5000000000000000000000000000000000000", -- Prismwake Sovereign
})
Income.bait=table.freeze({
    ["bread_bite"] = "50",
    ["reef_shrimp"] = "2000",
    ["kelp_roll"] = "160000",
    ["glow_rings"] = "16000000",
    ["lantern_roe"] = "6400000000",
    ["crown_claw"] = "3200000000000",
    ["abyss_tuna"] = "3200000000000000",
    ["lava_lobster"] = "5000000000000000000",
    ["frost_snail"] = "25000000000000000000000",
    ["trident_sushi"] = "400000000000000000000000000",
    ["voidberry"] = "4000000000000000000000000000000",
    ["cosmic_starfruit"] = "40000000000000000000000000000000000",
})
-- Price paid in the current biome to unlock the next chain length. The final biome has no next link.
Income.chain=table.freeze({"100", "32000", "5000000", "1200000000", "1000000000000", "1000000000000000", "1500000000000000000", "4000000000000000000000", "36000000000000000000000000", "1200000000000000000000000000000", "15000000000000000000000000000000000"})
Income.reach=table.freeze({0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000})
-- Under this optional design the player pays once at or after each reach threshold.
Income.cosmicReach=table.freeze({650000,1500000,3200000})
Income.cosmicCost=table.freeze({"50000000000000000000000000000000000000","2000000000000000000000000000000000000000","50000000000000000000000000000000000000000"})
local totalBoost = {[0]=1, 10, 100, 1000}
local cosmic = {["comet_goldfish"]=true, ["orbit_jelly"]=true, ["aurora_manta"]=true, ["meteor_shark"]=true, ["constellation_serpent"]=true, ["the_last_whale"]=true}
local halfUnits = {Standard=2, Large=3, Giant=5, Colossal=10}
local mutationRate = {Natural=1, Gilded=2, Prismatic=4, Celestial=10}

function Income.rate(id, size, mutation, stage)
    local base = assert(Income.base[id],"Expected the ID of an income-earning fish")
    local boost = assert(totalBoost[stage],"Cosmic stage must be 0 through 3")
    local n = assert(halfUnits[size]) * assert(mutationRate[mutation])
    if cosmic[id] then n *= boost end
    local whole = Cash.divSmall(Cash.mulSmall(base, n), 2)
    return whole
end

-- Caller supplies a validated dense list of distinct owned specimen records.
-- Copies of the same species may occupy different slots.
function Income.total(active, slots, cosmicStage, doubleCash)
    assert((slots==3 or slots==6) and #active<=slots)
    assert(type(doubleCash)=="boolean" and totalBoost[cosmicStage])
    local amount = "0"
    for _,fish in ipairs(active) do
        amount = Cash.add(amount, Income.rate(fish.id,fish.size,fish.mutation,cosmicStage))
    end
    return doubleCash and Cash.mulSmall(amount,2) or amount
end

-- Resolve online income before changing rates or buying an upgrade.
-- Compute elapsedMs from differences of monotonic server timestamps rounded down to ms.
-- fraction is a saved remainder in thousandths of a dollar. Use 0 for new accounts.
-- Split unusually long sessions into intervals of at most 10,000,000 ms.
function Income.settle(wallet, rate, elapsedMs, fraction)
    assert(type(fraction)=="number" and fraction%1==0 and fraction>=0 and fraction<1000)
    local milli = Cash.add(Cash.mulSmall(rate,elapsedMs),Cash.fromSafeInteger(fraction))
    local earned,carry = Cash.divSmall(milli,1000)
    return Cash.add(wallet,earned),carry
end

return table.freeze(Income)
