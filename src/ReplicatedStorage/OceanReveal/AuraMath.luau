-- Gentle double-beat gold border. Pure elapsed-time math; no sound or flashes.
local A={duration=9.92}
local function ease(a,b,t)
    local x=math.clamp((t-a)/(b-a),0,1)
    return x*x*(3-2*x)
end
function A.sample(t,reduced)
    local envelope=ease(.40,1.20,t)*(1-ease(9.05,9.75,t))
    if reduced then return .025*envelope end
    local phase=(t-8.425+.14)%.82 -- about 73 heartbeat pairs/minute; primary peak at reveal
    local pulse=math.exp(-((phase-.14)/.075)^2)+.55*math.exp(-((phase-.32)/.095)^2)
    local suspense=ease(5.4,8.25,t)
    return math.clamp(envelope*(.022+(.036+.038*suspense)*pulse),0,.105)
end
return table.freeze(A)
