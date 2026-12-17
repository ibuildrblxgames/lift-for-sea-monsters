-- Optional pure formatter for the trusted result builder. No random draws or network activity.
-- pool is the EXACT odds table that produced the catch. Pass mutationTable ONLY if the
-- independent mutation draw was applied and you want species + mutation odds.
return function(pool,fish,mutationTable)
    assert(type(pool.total)=="number" and pool.total>0,"Invalid odds total")
    local weight
    for _,row in ipairs(pool.outcomes) do
        if row.id==fish.id then weight=row.weight break end
    end
    assert(weight and weight>0 and weight<=pool.total,"Missing species odds")
    local inverse=pool.total/weight
    if pool.rarity then
        local matching
        for _,r in ipairs(pool.rarity.outcomes) do
            if r.tier==fish.tier then matching=r.weight break end
        end
        assert(matching and matching>0,"Missing rolled rarity")
        inverse*=pool.rarity.total/matching
    end
    if mutationTable then
        local total,trait=0,nil
        for _,row in ipairs(mutationTable) do
            total+=row.weight
            if row.name==fish.mutation then trait=row.weight end
        end
        assert(trait and trait>0,"Unknown mutation")
        inverse*=total/trait
    end
    -- Round small denominators to two places, and large ones to the nearest whole.
    local text
    if inverse<100 then
        text=string.format("%.2f",inverse):gsub("0+$",""):gsub("%.$","")
    else
        local n=string.format("%.0f",math.floor(inverse+.5))
        text=n:reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,","")
    end
    return "1 in "..text
end
