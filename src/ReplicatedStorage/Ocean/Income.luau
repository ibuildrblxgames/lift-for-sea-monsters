--!nonstrict
-- LIFT THE OCEAN! / Income (shared, pure). The owner's Bait-and-Fish kit (Server/Income.luau, phase 17;
-- it replaces the Ocean-Economy kit's Income of phase 12), kept verbatim below this header. Specimen
-- math: the 12 bait prices, the Cosmic rank costs and depths, the size / mutation / yield tables and
-- their tickets, the rate of ONE saved copy. Everything is an exact digit string (BigCash); nothing
-- here awards or saves anything.
--   rate = base(species, the COPY's rarity) x size x mutation x yieldPct / 100 x depth factor
--          x Cosmic boost (Cosmic fish only), rounded once, halves up, whole dollars.
-- A species has no rate of its own any more: `Income.base[id]` is gone, the base is
-- DepthPools.baseFor(id, tier) (= Income.baseFor). A copy saved before phase 17 keeps its
-- historical rate: Income.migrate / recordRate read the species' original index for it.
-- The game never calls this module with its own creature ids: ReplicatedStorage.Ocean.Cash (the
-- adapter) maps "01-Sunstar-Koi" to "goldfish" and is the only caller. Income.total keeps the kit's
-- 3 / 6 slot assert: the game's 8 / 11 slot tank is summed by Cash.total with the same recordRate.
-- Phase 28 (the owner's Beyond Cosmic kit, Server/Income.luau merged verbatim): the ten new bait prices
-- (64 x the biome's base Common $/s), and THE MAP OF A SAVED COPY: new catches are stamped
-- mapVersion 3 (depthVersion 2); an older copy keeps its own map (missing = the original one, where
-- Cosmic Ocean had no lower end, so a Cosmic copy caught at 1,500,000 m stays Cosmic and earns exactly
-- what it earned). Income.recordMeters (added for the game's adapter) is the kit's rateMeters.
local Cash = require(script.Parent.BigCash)
local Income = {}
local Pools = require(script.Parent.DepthPools)
Income.baseFor = Pools.baseFor
Income.minimum = Pools.minimum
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
    ["lantern_mochi"]="640000000000000000000000000000000000000000",
    ["crystal_pear"]="64000000000000000000000000000000000000000000",
    ["storm_waffle"]="6400000000000000000000000000000000000000000000",
    ["honey_dipper"]="640000000000000000000000000000000000000000000000",
    ["taffy_twist"]="64000000000000000000000000000000000000000000000000",
    ["bamboo_bao"]="6400000000000000000000000000000000000000000000000000",
    ["cog_cookie"]="640000000000000000000000000000000000000000000000000000",
    ["aurora_pop"]="64000000000000000000000000000000000000000000000000000000",
    ["rose_macaron"]="6400000000000000000000000000000000000000000000000000000000",
    ["heart_nectar"]="640000000000000000000000000000000000000000000000000000000000",
})
Income.reach=Pools.depths
Income.cosmicReach=table.freeze({650000,1500000,3200000})
Income.cosmicCost=table.freeze({"25000000000000000000000000000000000000000","450000000000000000000000000000000000000000","8750000000000000000000000000000000000000000"})
local totalBoost = {[0]=1,10,100,1000}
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
    assert(Pools.zones[zone],"Unknown biome")
    if meters==nil then return 1 end -- only legacy reads or pre-catch base-rate queries
    return Pools.multiplier(zone,meters)
end

function Income.depthMultiplier(id,catchMeters)
    return factor(assert(Pools.byId[id],"Unknown fish ID").stage,catchMeters)
end

-- Keep saved landing depths intact. Validate archived catches on their own map.
-- Zones 12+ have no depth bands, so their current starts give the same original
-- zone floor and multiplier without using another species' zone at the old depth.
local currentMap=3
local v2Starts=table.freeze({
    [12]=500000, [13]=4000000, [14]=5000000, [15]=6200000, [16]=7600000,
    [17]=9200000, [18]=11000000, [19]=13000000, [20]=15200000,
    [21]=17600000, [22]=20200000,
})
local function rateMeters(record,entry)
    local m=record.catchMeters
    if m==nil then return nil end
    local zone=entry.stage
    if record.mapVersion==2 and zone>=12 then
        local upper=v2Starts[zone+1] or 2^53
        assert(type(m)=="number" and m>=v2Starts[zone] and m<upper and m%1==0,"Invalid map 2 catch")
        return Pools.depths[zone]
    end
    if record.mapVersion==nil and zone==12 then
        -- Before the first expansion, Cosmic was the final zone.
        assert(type(m)=="number" and m>=Pools.depths[12] and m<2^53 and m%1==0,"Invalid legacy Cosmic catch")
        return Pools.depths[12]
    end
    Pools.check(record.id,m)
    return m
end

-- A species has no tier of its own in v2. The original index is read only for old records.
local function validatedTier(record)
    assert(type(record.uid)=="string" and #record.uid>0, "Invalid specimen UID")
    local entry=assert(Pools.byId[record.id],"Unknown species")
    assert(halfUnits[record.size] and mutationRate[record.mutation],"Bad specimen traits")
    local version=record.depthVersion
    assert(record.mapVersion==nil or (version==2 and (record.mapVersion==2 or record.mapVersion==currentMap)),
        "Unsupported map schema")
    assert(version==nil or version==1 or version==2,"Unsupported catch schema")
    if version then
        assert(record.catchMeters~=nil and record.stage==entry.stage and record.tier~=nil,"Incomplete saved catch")
        checkPct(record.yieldPct)
    end
    local m=rateMeters(record,entry)
    if version==2 then
        Pools.baseFor(record.id,record.tier)
        return record.tier,m
    end
    local original=assert(Pools.legacyTier[record.id],"Only original species have legacy tiers")
    if version==1 then assert(record.tier==original,"Invalid legacy rarity") end
    return original,m
end

function Income.stampNew(record,yieldTicket)
    assert(record.depthVersion==nil or record.depthVersion==2,"Use migrate for old catches")
    local species=Pools.check(record.id,record.catchMeters)
    assert(record.stage==nil or record.stage==species.stage,"Wrong stage for new fish")
    Pools.baseFor(record.id,record.tier)
    if record.depthVersion==2 then validatedTier(record) return record end
    if record.yieldPct==nil then record.yieldPct=Income.rollYield(yieldTicket) end
    record.stage,record.depthVersion,record.mapVersion=species.stage,2,currentMap
    validatedTier(record)
    return record
end

function Income.newCatch(id,uid,tickets,catchMeters,tier)
    local size=pick(Income.sizes,tickets.size).name
    local mutation=pick(Income.mutations,tickets.mutation).name
    return Income.stampNew({id=id,uid=uid,tier=tier,size=size,mutation=mutation,catchMeters=catchMeters},tickets.yieldTicket)
end

-- Idempotent. Leave old values, version, depth, traits and ownership where they were.
function Income.migrate(record)
    local tier=validatedTier(record)
    if record.tier==nil then record.tier=tier end
    if record.yieldPct==nil then record.yieldPct=100 end
    checkPct(record.yieldPct)
    return record
end

-- Whole dollars. Resolve size, mutation, quality and cosmic ownership before a single half-up rounding.
function Income.rate(id,size,mutation,stage,yieldPct,catchMeters,tier)
    local base=Pools.baseFor(id,tier)
    local boost=assert(totalBoost[stage],"Cosmic stage must be 0 through 3")
    local pct=if yieldPct==nil then 100 else checkPct(yieldPct)
    local weighted=Cash.mulSmall(base,assert(halfUnits[size])*assert(mutationRate[mutation])*pct)
    weighted=Cash.mulSmall(weighted,Income.depthMultiplier(id,catchMeters))
    if Pools.byId[id].stage==12 then weighted=Cash.mulSmall(weighted,boost) end
    local whole,remainder=Cash.divSmall(weighted,200)
    local amount=if remainder>=100 then Cash.add(whole,"1") else whole
    if catchMeters~=nil then
        local minimum=Pools.minimum(catchMeters)
        if Cash.compare(amount,minimum)<0 then return minimum end
    end
    return amount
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
    return {minimumPerSecond=if targetMeters~=nil then Pools.minimum(targetMeters) else nil,voidBands=bands,depthFactor=depthFactor,targetMeters=targetMeters,cosmicOnlyIn=12,
            sizes=Income.sizes,mutations=Income.mutations,yields=Income.yields,
            totalPerRoll=10000,cosmicMultiplier=boost,rounding="halfUpOnce"}
end

-- Supply the species and any fixed traits. Both nil integrates over all 144 outcomes.
-- Weights and total are integers, percent is display-only. No client RNG or mutable price state.
function Income.distribution(id,stage,fixedSize,fixedMutation,doubleCash,catchMeters,tier)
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
                local amount=Income.rate(id,sz.name,mutation.name,stage,v.pct,catchMeters,tier)
                if doubleCash then amount=Cash.mulSmall(amount,2) end
                local weight=joint*v.weight
                sum+=weight
                table.insert(detailed,{id=id,tier=tier,size=sz.name,mutation=mutation.name,yieldPct=v.pct,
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
-- (game addition) The kit's own map check of one saved copy, for the adapter (ReplicatedStorage.Ocean.Cash):
-- returns the metres its rate is read at (its landing on the current map; the biome start for an
-- archived Cosmic / map-2 copy), nil for an unknown landing; throws when the landing does not fit
-- the copy's own map.
Income.currentMap=currentMap
function Income.recordMeters(id,catchMeters,mapVersion)
    local entry=assert(Pools.byId[id],"Unknown fish ID")
    assert(mapVersion==nil or mapVersion==2 or mapVersion==currentMap,"Unsupported map schema")
    return rateMeters({id=id,catchMeters=catchMeters,mapVersion=mapVersion},entry)
end

function Income.recordRate(fish,cosmicStage)
    local tier,m=validatedTier(fish)
    return Income.rate(fish.id,fish.size,fish.mutation,cosmicStage,fish.yieldPct,m,tier)
end

function Income.total(active,slots,cosmicStage,doubleCash)
    assert((slots==3 or slots==6) and #active<=slots)
    assert(type(doubleCash)=="boolean" and totalBoost[cosmicStage])
    local amount,seen="0",{}
    for _,fish in ipairs(active) do
        if fish.uid~=nil then
            assert(type(fish.uid)=="string" and #fish.uid>0 and not seen[fish.uid],"Invalid or duplicated specimen key")
            seen[fish.uid]=true
        end
        amount=Cash.add(amount,Income.recordRate(fish,cosmicStage))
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
