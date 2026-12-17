-- Presentation-only RNG. Never use this generator for rewards, rarity or cash.
local P={names=table.freeze({"Fish POV","Side Sweep","Deep Rise"})}
function P.new(nextInteger,capacity)
    capacity=capacity or 128
    assert(type(capacity)=="number" and capacity>=1 and capacity%1==0)
    local cache,queue={},{}
    return function(uid,override)
        if override~=nil then
            assert(type(override)=="number" and override%1==0 and override>=1 and override<=3,"Invalid perspective")
            return override -- Explicit local preview only; does not affect rewards.
        end
        if uid~=nil then assert(type(uid)=="string" and #uid>0,"Invalid specimen UID") end
        if uid and cache[uid] then return cache[uid] end
        local pick=nextInteger(1,3)
        assert(pick%1==0 and pick>=1 and pick<=3)
        if uid then
            cache[uid]=pick table.insert(queue,uid)
            if #queue>capacity then cache[table.remove(queue,1)]=nil end
        end
        return pick
    end
end
local rng=Random.new()
P.choose=P.new(function(a,b)return rng:NextInteger(a,b)end)
return table.freeze(P)
