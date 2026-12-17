-- Client-only mapping. The server chose the fish, depth and payout before this shot.
local Directory = require(script.Parent.Directory)
local Biome = {}
Biome.names = table.freeze({
    "Shallows", "Coral Kingdom", "Kelp Forest", "Twilight Zone",
    "Midnight Zone", "Sunken City", "The Abyss", "Volcanic Trench",
    "Ancient Ocean", "Atlantis", "The Void", "Cosmic Ocean",
})
Biome.starts = table.freeze({0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000})

local function alias(a,b,label)
    if a == nil then return b end
    assert(b == nil or a == b, "Conflicting "..label.." in catch")
    return a
end

local function text(s,key)
    assert(type(s) == "string" and s:find("%S"), "Invalid "..key.." in catch")
    return s
end

local function meters(o)
    local caught = alias(o.CatchMeters,o.catchMeters,"catch meters")
    local landed = alias(o.LandedMeters,o.landedMeters,"landing meters")
    return alias(caught,landed,"landing depth")
end

local function stage(o)
    return alias(alias(o.Stage,o.stage,"stage"),alias(o.BiomeId,o.biomeId,"biome ID"),"stage and biome ID")
end

function Biome.at(m)
    assert(type(m)=="number" and m>=0 and m<2^53 and m%1==0, "Expected confirmed, whole landing meters")
    for i=#Biome.starts,1,-1 do
        if m>=Biome.starts[i] then return i end
    end
    error("No biome at this depth")
end

-- Support old, species-only calls for the shipped exclusive roster. Never infer
-- the water from bait, luck, cash, another catch, or an in-progress HUD tween.
function Biome.resolve(o)
    assert(type(o)=="table", "Missing catch options")
    local m,z = meters(o),stage(o)
    if z~=nil then
        assert(type(z)=="number" and z%1==0 and z>=1 and z<=#Biome.names, "Invalid catch biome")
    end
    if m~=nil then z=alias(Biome.at(m),z,"landing depth and stage") end
    local id=alias(o.Id,o.id,"species ID")
    if id~=nil then
        local entry=Directory.fish[text(id,"species ID")]
        if entry then z=alias(z,entry.zone,"species and biome") end
    end
    assert(z and Biome.names[z], "Supply a confirmed landing or stage for this fish")
    alias(Biome.names[z],alias(o.BiomeName,o.biomeName,"biome name"),"stage and biome name")
    return z
end

-- Bridge the public Depth Catch Fix receipt into the existing display options.
-- Income is formatted by the game. Variant odds for new records already come from the server.
function Biome.fromReceipt(receipt,presentation)
    assert(type(receipt)=="table", "Missing server catch receipt")
    assert(presentation==nil or type(presentation)=="table", "Invalid catch presentation")
    local o=table.clone(presentation or {})
    local z=Biome.resolve(receipt)
    local id=text(receipt.id,"receipt species ID")
    local uid=text(receipt.uid,"receipt specimen UID")
    local name=text(receipt.name,"receipt name")
    local rarity=text(receipt.tier,"receipt tier")
    local m=meters(receipt)
    assert(m~=nil and stage(receipt)~=nil, "Receipt needs both stage and landing meters")
    o.Id=alias(id,alias(o.Id,o.id,"species ID"),"species ID")
    o.Uid=alias(uid,alias(o.Uid,o.uid,"specimen UID"),"specimen UID")
    o.Name=alias(name,o.Name,"display name")
    -- A static species template can no longer decide the rarity or odds of this copy.
    o.Rarity=rarity
    o.Size=receipt.size -- trusted saved specimen size; cosmetic multiplier only
    if receipt.oddsText then o.OddsText=receipt.oddsText end
    -- Effects prefers Trait to Rarity. Keep the rolled tier visible on mutated copies too.
    o.Trait=if receipt.mutation and receipt.mutation~="Natural" then rarity.." · "..receipt.mutation else nil
    o.CatchMeters=alias(m,meters(o),"landing depth")
    o.Stage=alias(z,stage(o),"stage")
    Biome.resolve(o)
    return o
end

return table.freeze(Biome)
