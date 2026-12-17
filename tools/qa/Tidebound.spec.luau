-- New profile checks against the live game modules. This is an offline test
-- script, never a ModuleScript in the place.
local shared=game:GetService("ReplicatedStorage").Ocean
local Config=require(shared.Config)
local Cash=require(shared.Cash)
local Big=require(shared.BigCash)
local Profile=require(ocean.Profile)
local Http=game:GetService("HttpService")
local function roundtrip(p)
    return Profile.restore(Http:JSONDecode(Http:JSONEncode(p)),0)
end
local count=0
local function expect(value,expected,what)
    count+=1
    if value~=expected then
        error(what.." expected "..tostring(expected).." got "..tostring(value))
    end
end

local tiers={"Common","Uncommon","Rare","Epic","Legendary","Secret"}
local speciesCount=0
local matrix=0
local tickets={size=9300,mutation=9725,yieldTicket=8472}
local function fresh(id,depth,tier)
    local record=Cash.newCatch(id,100,tickets,depth,tier)
    record.uid,record.speciesId=100,id
    return record
end
-- All 198 catalog species, both legacy and new IDs, all six independent
-- rarities. Check the evolution multiplier against an unfused specimen.
for id in pairs(Config.species) do
    local stage=Cash.stageOf(id)
    local depth=Config.tuning.zones[stage].depth
    speciesCount+=1
    for _,tier in ipairs(tiers) do
        local f=fresh(id,depth,tier)
        local base=assert(Cash.baseRecordRate(f,2))
        expect(Cash.recordRate(f,2),base,"legacy nil rank")
        for rank=0,4 do
            f.evolution=rank
            local expected=Big.mulSmall(base,2^rank)
            expect(Cash.recordRate(f,2),expected,"single rate")
            expect(Cash.total({f,f},2,true),Big.mulSmall(expected,2),"Rich and duplicate UID")
            matrix+=1
        end
    end
end
expect(speciesCount,198,"catalog species")

-- Exercise the game's native 8- and 11-slot sparse tanks, including remapped
-- session UIDs, snapshot display, accrued coins and provenance after reload.
local previous=Config.cashOverride.cosmic
Config.cashOverride.cosmic=true
local loaded=0
for stage,zone in ipairs(Config.tuning.zones) do
    local id=Config.creatures[zone.id][1].id
    for rank=1,4 do
        local p=Profile.new(0)
        p.cosmicStage=3
        local large=rank%2==0
        if large then assert(Profile.setPass(p,0,"space",true)) end
        assert(Profile.setPass(p,0,"rich",true))
        local slotIndex=if large then 11 else 8
        expect(#p.slots,slotIndex,"tank capacity")
        local fish=fresh(id,zone.depth,"Secret")
        fish.paidDerived=true
        fish.evolution=rank
        local expected=Big.mulSmall(assert(Cash.baseRecordRate(fish,3)),2^rank)
        assert(Profile.dock(p,0,slotIndex,id,fish))
        assert(Profile.pin(p,0,slotIndex,true))
        assert(Profile.setFeatured(p,p.slots[slotIndex].uid))
        expect(Profile.slotRate(p,slotIndex),expected,"docked rate")
        local total=Big.mulSmall(expected,2)
        expect(Profile.totalRate(p),total,"tank total")
        local oldWallet=p.coins
        Profile.accrue(p,1)
        expect(p.coins,Big.add(oldWallet,total),"one second of income")
        local restored=roundtrip(p)
        local copy=restored.slots[slotIndex]
        expect(copy.evolution,rank,"persisted evolution")
        expect(copy.speciesId,id,"species")
        expect(copy.catchMeters,zone.depth,"landing")
        expect(copy.pinned,true,"pin")
        expect(copy.paid,true,"paid restrictions")
        expect(copy.paidDerived,true,"paid provenance")
        expect(copy.uid~=fish.uid,true,"fresh session UIDs")
        expect(restored.featured,copy.uid,"remapped featured UID")
        expect(Profile.totalRate(restored),total,"restored Rich total")
        local snapshot=Profile.snapshot(restored,0)
        expect(snapshot.rate,total,"public tank total")
        expect(snapshot.slots[slotIndex].rate,expected,"public slot rate")
        expect(snapshot.slots[slotIndex].evolution,rank,"public rank")
        expect(snapshot.slots[slotIndex].sell,Big.mulSmall(expected,20),"sell value")
        loaded+=1
    end
end
Config.cashOverride.cosmic=previous
local old=Profile.new(0)
local koi=Config.creatures[Config.tuning.zones[1].id][1].id
assert(Profile.dock(old,0,2,koi))
local historic=Profile.totalRate(old)
old.manualSequence=nil
local normal=roundtrip(old)
expect(Profile.totalRate(normal),historic,"old rate preserved")
expect(normal.manualSequence,0,"old catch counter")
expect(Profile.snapshot(normal,0).slots[2].evolution,0,"old display")
local p=Profile.new(0)
p.manualSequence=10
p.tidebound={
    version=1,lastSerial=10,counter=2,
    offers={{uid="run-10",bonus="123456789012345678901234567890",expiresAt=1710001000,id=koi,stage=1}},
    quote={token="stale-session",uids={"1","2","3"}},
    fusions={{token="prior-transaction",response={ok=true,removed={"2","3"},fish={uid="1",evolution=2}}}},
}
local again=roundtrip(p)
expect(again.tidebound.quote,nil,"discard old-session quote")
expect(again.tidebound.counter,2,"counter survives")
expect(again.manualSequence,10,"ordinal survives")
expect(again.tidebound.offers[1].bonus,p.tidebound.offers[1].bonus,"pending bonus survives")
expect(again.tidebound.fusions[1].token,"prior-transaction","replay receipt survives")
expect(Profile.snapshot(again,0).tidebound,nil,"private state stays private")
-- A durable same-session update can reach storage even if its reply is lost.
-- Recover its exact deltas without replacing a newer wallet or duplicating a reward.
do
    local live=Profile.new(0)
    live.coins="200"
    live.manualSequence=5
    live.tidebound={version=1,counter=0,lastSerial=5,
        offers={{uid="run-5",bonus="177",expiresAt=1710001000,id=koi,stage=1}},
        quote={token="tx-fusion"}}
    for _,index in ipairs({2,4,8}) do
        local copy=fresh(koi,Config.tuning.zones[1].depth,"Rare")
        copy.uid=100+index
        copy.paid=index==8
        assert(Profile.dock(live,0,index,koi,copy))
    end
    local saved=Http:JSONDecode(Http:JSONEncode(live))
    saved.coins="377"
    saved.tidebound.offers={}
    saved.tidebound.quote=nil
    saved.tidebound.bites={{token="run-5",response={ok=true,won=true,reward="177",passed=4,timed=true}}}
    saved.tidebound.fusions={{token="tx-fusion",response={ok=true,
        fish={uid="104",evolution=1,id=koi},removed={"102","108"}}}}
    saved.slots[2],saved.slots[8]=false,false
    saved.slots[4].paid,saved.slots[4].paidDerived=true,true
    saved.slots[4].evolution=1
    live.coins="217"
    for attempt=1,2 do
        Profile.reconcile(live,saved)
        expect(live.coins,"394","recover once without losing newer gameplay")
        expect(#live.tidebound.offers,0,"recovered bite closes offer")
        expect(live.tidebound.quote,nil,"recovered fusion clears quote")
        expect(live.slots[2],false,"first input consumed")
        expect(live.slots[8],false,"second input consumed")
        expect(live.slots[4].uid,104,"retained survivor UID")
        expect(live.slots[4].evolution,1,"evolve exactly once")
        expect(live.slots[4].paidDerived,true,"paid restriction recovered")
        expect(Profile.totalRate(live),Profile.totalRate(saved),"recovered rate")
    end
    local nextSession=roundtrip(live)
    expect(nextSession.slots[4].evolution,1,"rank after reconciliation and reload")
    expect(nextSession.coins,"394","coins after reconciliation and reload")
end
print(string.format("[Tidebound] %d checks, %d rate cases, %d tank round trips across %d biomes",count,matrix,loaded,#Config.tuning.zones))
