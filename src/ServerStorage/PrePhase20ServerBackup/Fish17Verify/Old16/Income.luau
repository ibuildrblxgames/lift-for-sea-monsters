--!nonstrict
-- LIFT THE OCEAN! / Income (shared, pure). The owner's Ocean-Economy kit (Server/Income.luau, phase 12),
-- kept verbatim below this header. THE one table of the game's money: the 72 base rates, the 12 bait
-- pack prices, the Cosmic rank costs and depths, the size / mutation / yield tables, the Void depth
-- bands. Everything is an exact digit string (BigCash); nothing here awards or saves anything.
--   rate = base x size x mutation x yieldPct / 100 x depth factor x Cosmic boost (Cosmic fish only),
--   rounded once, halves up, whole dollars.
-- The game never calls this module with its own creature ids: ReplicatedStorage.Ocean.Cash (the
-- adapter) maps "01-Sunstar-Koi" to "goldfish" and is the only caller (Cash.rate / total / settle /
-- stampNew / migrate / disclosure / distribution). Income.total keeps the kit's 3 / 6 slot assert: the
-- game's 8 / 11 slot tank is summed by Cash.total with the same Income.rate.
local Cash = require(script.Parent.BigCash)
local Income = {}
Income.base=table.freeze({
    -- Shallows
    ["goldfish"]="1", -- Sunstar Koi
    ["clownfish"]="2", -- Firefly Clownfox
    ["pufferfish"]="5", -- Thunderpuff
    ["green_sea_turtle"]="12", -- Lotus Isle Turtle
    ["sailfish"]="32", -- Dawnbreaker Marlin
    ["pearl_crab"]="125", -- Pearlclaw Titan
    -- Coral Kingdom
    ["blue_tang"]="40", -- Moonbow Tang
    ["seahorse"]="80", -- Rosefin Hippocamp
    ["manta_ray"]="200", -- Daybreak Manta
    ["hammerhead_shark"]="520", -- Boltjaw Hammerhead
    ["crown_octopus"]="1400", -- Prism Bell Empress
    ["reef_dragon"]="5200", -- Crownreef Wyrm
    -- Kelp Forest
    ["kelp_bass"]="5000", -- Jade Whiskercat
    ["sea_otter"]="10000", -- Sunseed Otter
    ["moray_eel"]="25000", -- Thornspine Eel
    ["leafy_sea_dragon"]="70000", -- Petalbloom Kirin
    ["giant_pacific_octopus"]="190000", -- Cinderbloom Kraken
    ["kelp_stag"]="700000", -- Wildtide Stag
    -- Twilight Zone
    ["lanternfish"]="1000000", -- Stardrop Sprite
    ["hatchetfish"]="2000000", -- Glacier Chick
    ["moon_jelly"]="6000000", -- Moonveil Jelly
    ["oarfish"]="15000000", -- Silkfin Kirin
    ["giant_squid"]="40000000", -- Starspell Squid
    ["dusk_kite"]="150000000", -- Daybreak Griffin
    -- Midnight Zone
    ["viperfish"]="800000000", -- Voltjaw Whelp
    ["dumbo_octopus"]="1600000000", -- Dreamtide Dumbo
    ["anglerfish"]="4800000000", -- Lantern Lynx
    ["gulper_eel"]="12800000000", -- Rift Hydra
    ["glass_shark"]="33600000000", -- Shatterglass Orca
    ["midnight_sun"]="128000000000", -- Eclipse Sunwolf
    -- Sunken City
    ["tile_fish"]="400000000000", -- Opalglass Koi
    ["coin_lobster"]="800000000000", -- Crown Hermit
    ["bell_jelly"]="2400000000000", -- Chorus Cherub
    ["gargoyle_ray"]="6800000000000", -- Vault Gargoyle
    ["cathedral_turtle"]="18000000000000", -- Citadel Turtle
    ["clocktower_kraken"]="68000000000000", -- Clocktide Sovereign
    -- The Abyss
    ["snailfish"]="300000000000000", -- Bubble Sprite
    ["ghost_shark"]="600000000000000", -- Veilfin Phantom
    ["black_dragonfish"]="1800000000000000", -- Nightfire Angler
    ["sawtooth_whale"]="5400000000000000", -- Thunder Sawhorn
    ["megalodon"]="14400000000000000", -- Gilded Megalodon
    ["the_trench"]="54000000000000000", -- Abyss Ape
    -- Volcanic Trench
    ["cinder_shrimp"]="3000000000000000000", -- Spark Shrimp
    ["basalt_crab"]="9000000000000000000", -- Volcano Claw
    ["lava_eel"]="21000000000000000000", -- Cindercoil Wyrm
    ["chimney_squid"]="57000000000000000000", -- Phoenix Squid
    ["obsidian_orca"]="150000000000000000000", -- Sunforge Orca
    ["caldera_titan"]="570000000000000000000", -- Caldera Lion
    -- Ancient Ocean
    ["trilobite"]="12000000000000000000000", -- Aurora Trilobite
    ["ammonite"]="36000000000000000000000", -- Spiral Seer
    ["dunkleosteus"]="84000000000000000000000", -- Jade Ironjaw
    ["plesiosaur"]="240000000000000000000000", -- Snowbloom Spirit
    ["mosasaurus"]="660000000000000000000000", -- Glacier Mosasaur
    ["fossil_king"]="2400000000000000000000000", -- Frostback Fenrir
    -- Atlantis
    ["marble_seahorse"]="250000000000000000000000000", -- Pearlfoam Unicorn
    ["shield_ray"]="750000000000000000000000000", -- Sunshield Ray
    ["trident_narwhal"]="1750000000000000000000000000", -- Stormfork Narwhal
    ["palace_lionfish"]="5250000000000000000000000000", -- Solarflare Lionfish
    ["golden_sea_dragon"]="15000000000000000000000000000", -- Gilded Tide Dragon
    ["throne_leviathan"]="52500000000000000000000000000", -- Thronebreaker Orca
    -- The Void
    ["ink_minnow"]="3000000000000000000000000000000", -- Duskwing Imp
    ["blink_squid"]="9000000000000000000000000000000", -- Moonwatch Kraken
    ["mirror_ray"]="24000000000000000000000000000000", -- Glasswing Phantom
    ["eclipse_shark"]="66000000000000000000000000000000", -- Eclipse Hammerhead
    ["abyssal_hydra"]="186000000000000000000000000000000", -- Nighttide Hydra
    ["event_horizon"]="675000000000000000000000000000000", -- Singularity Wyrm
    -- Cosmic Ocean
    ["comet_goldfish"]="500000000000000000000000000000000000", -- Starwish Bunnyfin
    ["orbit_jelly"]="1500000000000000000000000000000000000", -- Saturn Jellycat
    ["aurora_manta"]="4000000000000000000000000000000000000", -- Frostwing Direwolf
    ["meteor_shark"]="12000000000000000000000000000000000000", -- Meteor Megalodon
    ["constellation_serpent"]="32000000000000000000000000000000000000", -- Starlace Kirin
    ["the_last_whale"]="125000000000000000000000000000000000000", -- Prismwake Sovereign
})
Income.bait=table.freeze({
    ["bread_bite"]="40",
    ["reef_shrimp"]="1600",
    ["kelp_roll"]="200000",
    ["glow_rings"]="48000000",
    ["lantern_roe"]="38400000000",
    ["crown_claw"]="19200000000000",
    ["abyss_tuna"]="14400000000000000",
    ["lava_lobster"]="168000000000000000000",
    ["frost_snail"]="672000000000000000000000",
    ["trident_sushi"]="14000000000000000000000000000",
    ["voidberry"]="192000000000000000000000000000000",
    ["cosmic_starfruit"]="32000000000000000000000000000000000000",
})
Income.reach=table.freeze({0,50,200,500,1000,2500,5000,10000,25000,50000,100000,500000})
Income.cosmicReach=table.freeze({650000,1500000,3200000})
Income.cosmicCost=table.freeze({"25000000000000000000000000000000000000000","450000000000000000000000000000000000000000","8750000000000000000000000000000000000000000"})
local totalBoost = {[0]=1,10,100,1000}
local cosmic = {["comet_goldfish"]=true,["orbit_jelly"]=true,["aurora_manta"]=true,["meteor_shark"]=true,["constellation_serpent"]=true,["the_last_whale"]=true}
local biome = {
    ["goldfish"]=1, ["clownfish"]=1, ["pufferfish"]=1, ["green_sea_turtle"]=1, ["sailfish"]=1, ["pearl_crab"]=1,
    ["blue_tang"]=2, ["seahorse"]=2, ["manta_ray"]=2, ["hammerhead_shark"]=2, ["crown_octopus"]=2, ["reef_dragon"]=2,
    ["kelp_bass"]=3, ["sea_otter"]=3, ["moray_eel"]=3, ["leafy_sea_dragon"]=3, ["giant_pacific_octopus"]=3, ["kelp_stag"]=3,
    ["lanternfish"]=4, ["hatchetfish"]=4, ["moon_jelly"]=4, ["oarfish"]=4, ["giant_squid"]=4, ["dusk_kite"]=4,
    ["viperfish"]=5, ["dumbo_octopus"]=5, ["anglerfish"]=5, ["gulper_eel"]=5, ["glass_shark"]=5, ["midnight_sun"]=5,
    ["tile_fish"]=6, ["coin_lobster"]=6, ["bell_jelly"]=6, ["gargoyle_ray"]=6, ["cathedral_turtle"]=6, ["clocktower_kraken"]=6,
    ["snailfish"]=7, ["ghost_shark"]=7, ["black_dragonfish"]=7, ["sawtooth_whale"]=7, ["megalodon"]=7, ["the_trench"]=7,
    ["cinder_shrimp"]=8, ["basalt_crab"]=8, ["lava_eel"]=8, ["chimney_squid"]=8, ["obsidian_orca"]=8, ["caldera_titan"]=8,
    ["trilobite"]=9, ["ammonite"]=9, ["dunkleosteus"]=9, ["plesiosaur"]=9, ["mosasaurus"]=9, ["fossil_king"]=9,
    ["marble_seahorse"]=10, ["shield_ray"]=10, ["trident_narwhal"]=10, ["palace_lionfish"]=10, ["golden_sea_dragon"]=10, ["throne_leviathan"]=10,
    ["ink_minnow"]=11, ["blink_squid"]=11, ["mirror_ray"]=11, ["eclipse_shark"]=11, ["abyssal_hydra"]=11, ["event_horizon"]=11,
    ["comet_goldfish"]=12, ["orbit_jelly"]=12, ["aurora_manta"]=12, ["meteor_shark"]=12, ["constellation_serpent"]=12, ["the_last_whale"]=12,
}
local halfUnits = {["Standard"]=2,["Large"]=3,["Giant"]=5,["Colossal"]=10}
Income.sizes=table.freeze({
    table.freeze({name="Standard",weight=8500,incomeMultiplier=1}),
    table.freeze({name="Large",weight=1250,incomeMultiplier=1.5}),
    table.freeze({name="Giant",weight=240,incomeMultiplier=2.5}),
    table.freeze({name="Colossal",weight=10,incomeMultiplier=5}),
})
local mutationRate = {["Natural"]=1,["Gilded"]=2,["Prismatic"]=4,["Celestial"]=10}
Income.mutations=table.freeze({
    table.freeze({name="Natural",weight=9600,incomeMultiplier=1}),
    table.freeze({name="Gilded",weight=300,incomeMultiplier=2}),
    table.freeze({name="Prismatic",weight=90,incomeMultiplier=4}),
    table.freeze({name="Celestial",weight=10,incomeMultiplier=10}),
})
Income.yields=table.freeze({
    table.freeze({pct=100,weight=3000}),
    table.freeze({pct=115,weight=1800}),
    table.freeze({pct=130,weight=1200}),
    table.freeze({pct=150,weight=1200}),
    table.freeze({pct=175,weight=1000}),
    table.freeze({pct=200,weight=800}),
    table.freeze({pct=250,weight=500}),
    table.freeze({pct=300,weight=300}),
    table.freeze({pct=400,weight=200}),
})

local function pick(rows,ticket)
    assert(type(ticket)=="number" and ticket%1==0 and ticket>=1 and ticket<=10000, "Bad 1..10000 ticket")
    for _,row in ipairs(rows) do
        ticket -= row.weight
        if ticket <= 0 then return row end
    end
    error("Unnormalized table")
end
local valid={}
for _,row in ipairs(Income.yields) do valid[row.pct]=true end
local function checkPct(n)
    assert(valid[n],"Unrecognized specimen yield")
    return n
end

-- Call once on the server before entering a retryable save transform. Never accept client tickets.
function Income.tickets(rng)
    local size=rng:NextInteger(1,10000)
    local mutation=rng:NextInteger(1,10000)
    local yieldTicket=rng:NextInteger(1,10000)
    return {size=size, mutation=mutation, yieldTicket=yieldTicket}
end

function Income.rollYield(ticket)
    return pick(Income.yields,ticket).pct
end

-- The depth contract is the historic confirmed catch, never a personal record or current reach.
local function factor(zone,meters)
    assert(Income.reach[zone],"Unknown biome")
    if meters==nil then return 1 end -- compatible with old saves that never recorded a depth
    assert(type(meters)=="number" and meters%1==0 and meters>=Income.reach[zone] and meters<2^53
        and (not Income.reach[zone+1] or meters<Income.reach[zone+1]),"Invalid landing for species")
    return if zone==11 then 2^math.floor((meters-100000)/50000) else 1
end

function Income.depthMultiplier(id,catchMeters)
    return factor(assert(biome[id],"Unknown fish ID"),catchMeters)
end

local function validate(record)
    assert(type(record.uid)=="string" and #record.uid>0, "Require the game's unique specimen key")
    Income.depthMultiplier(record.id,record.catchMeters)
    assert(Income.base[record.id] and halfUnits[record.size] and mutationRate[record.mutation], "Bad specimen")
end

-- New, already generated size and mutation. Duplicate calls preserve the saved yield.
function Income.stampNew(record, yieldTicket)
    validate(record)
    if record.yieldPct==nil then record.yieldPct=Income.rollYield(yieldTicket) end
    checkPct(record.yieldPct)
    return record
end

-- Construct a new specimen on an uncommitted draft only. This function does not grant inventory.
function Income.newCatch(id,uid,tickets,catchMeters)
    local size=pick(Income.sizes,tickets.size).name
    local mutation=pick(Income.mutations,tickets.mutation).name
    return Income.stampNew({id=id,uid=uid,size=size,mutation=mutation,catchMeters=catchMeters},tickets.yieldTicket)
end

-- Call only when migrating existing saves. Old copies receive the neutral rate without a roll.
function Income.migrate(record)
    validate(record)
    if record.yieldPct==nil then record.yieldPct=100 end
    checkPct(record.yieldPct)
    return record
end

-- Whole dollars. Resolve size, mutation, quality and cosmic ownership before a single half-up rounding.
function Income.rate(id,size,mutation,stage,yieldPct,catchMeters)
    local base=assert(Income.base[id],"Unknown fish ID")
    local boost=assert(totalBoost[stage],"Cosmic stage must be 0 through 3")
    local pct=if yieldPct==nil then 100 else checkPct(yieldPct)
    local weighted=Cash.mulSmall(base,assert(halfUnits[size])*assert(mutationRate[mutation])*pct)
    weighted=Cash.mulSmall(weighted,Income.depthMultiplier(id,catchMeters))
    if cosmic[id] then weighted=Cash.mulSmall(weighted,boost) end
    local whole,remainder=Cash.divSmall(weighted,200)
    return if remainder>=100 then Cash.add(whole,"1") else whole
end

-- Optional itemized table for the existing odds data path. All weights sum to exactly 10,000 per axis.
function Income.disclosure(stage,zone,targetMeters)
    local boost=assert(totalBoost[stage],"Invalid Cosmic stage")
    local bands={}
    if zone==11 or zone==nil then
        for i=0,7 do
            table.insert(bands,{minMeters=100000+50000*i,maxMeters=149999+50000*i,multiplier=2^i})
        end
    end
    local depthFactor=nil
    if targetMeters~=nil then depthFactor=factor(zone,targetMeters) end
    return {voidBands=bands,depthFactor=depthFactor,targetMeters=targetMeters,cosmicOnlyIn=12,
            sizes=Income.sizes,mutations=Income.mutations,yields=Income.yields,
            totalPerRoll=10000,cosmicMultiplier=boost,rounding="halfUpOnce"}
end

-- Supply the species and any fixed traits. Both nil integrates over all 144 outcomes.
-- Weights and total are integers, percent is display-only. No client RNG or mutable price state.
function Income.distribution(id,stage,fixedSize,fixedMutation,doubleCash,catchMeters)
    assert(fixedSize==nil or halfUnits[fixedSize],"Invalid size")
    assert(fixedMutation==nil or mutationRate[fixedMutation],"Invalid mutation")
    assert(doubleCash==nil or type(doubleCash)=="boolean","Invalid cash flag")
    local detailed,merged,byRate={},{},{}
    local total=(if fixedSize then 1 else 10000)*(if fixedMutation then 1 else 10000)*10000
    local sum=0
    for _,sz in ipairs(Income.sizes) do
        if fixedSize and fixedSize~=sz.name then continue end
        for _,mutation in ipairs(Income.mutations) do
            if fixedMutation and fixedMutation~=mutation.name then continue end
            local joint=(if fixedSize then 1 else sz.weight)*(if fixedMutation then 1 else mutation.weight)
            for _,v in ipairs(Income.yields) do
                local amount=Income.rate(id,sz.name,mutation.name,stage,v.pct,catchMeters)
                if doubleCash then amount=Cash.mulSmall(amount,2) end
                local weight=joint*v.weight
                sum+=weight
                table.insert(detailed,{id=id,size=sz.name,mutation=mutation.name,yieldPct=v.pct,
                    amount=amount,weight=weight,percent=100*weight/total})
                if not byRate[amount] then
                    byRate[amount]={amount=amount,weight=0}
                    table.insert(merged,byRate[amount])
                end
                byRate[amount].weight+=weight
            end
        end
    end
    assert(sum==total)
    for _,row in ipairs(merged) do row.percent=100*row.weight/total end
    table.sort(merged,function(a,b) return Cash.compare(a.amount,b.amount)<0 end)
    return {details=detailed,amounts=merged,total=total}
end

-- Input is the server's dense list of active owned copies. Distinct copies of one species can earn.
function Income.total(active,slots,cosmicStage,doubleCash)
    assert((slots==3 or slots==6) and #active<=slots)
    assert(type(doubleCash)=="boolean" and totalBoost[cosmicStage])
    local amount,seen="0",{}
    for _,fish in ipairs(active) do
        if fish.uid~=nil then
            assert(type(fish.uid)=="string" and #fish.uid>0 and not seen[fish.uid],"Invalid or duplicated specimen key")
            seen[fish.uid]=true
        end
        amount=Cash.add(amount,Income.rate(fish.id,fish.size,fish.mutation,cosmicStage,fish.yieldPct,fish.catchMeters))
    end
    return if doubleCash then Cash.mulSmall(amount,2) else amount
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
