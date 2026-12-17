-- Child ModuleScript of BaitMarket. Attach to the host once before opening.
-- Call Bridge.attach(existingRemoteFunction,openExistingDetails). Methods below use dot calls.
local Market=game:GetService("MarketplaceService")
local player=game:GetService("Players").LocalPlayer
local open,change=Instance.new("BindableEvent"),Instance.new("BindableEvent")
local Bridge={show=open.Event,changed=change.Event}
local remote,details,last
local prices={
    bread_bite="40",
    reef_shrimp="1600",
    kelp_roll="200000",
    glow_rings="48000000",
    lantern_roe="38400000000",
    crown_claw="19200000000000",
    abyss_tuna="14400000000000000",
    lava_lobster="168000000000000000000",
    frost_snail="672000000000000000000000",
    trident_sushi="14000000000000000000000000000",
    voidberry="192000000000000000000000000000000",
    cosmic_starfruit="32000000000000000000000000000000000000",
    lantern_mochi="640000000000000000000000000000000000000000",
    crystal_pear="64000000000000000000000000000000000000000000",
    storm_waffle="6400000000000000000000000000000000000000000000",
    honey_dipper="640000000000000000000000000000000000000000000000",
    taffy_twist="64000000000000000000000000000000000000000000000000",
    bamboo_bao="6400000000000000000000000000000000000000000000000000",
    cog_cookie="640000000000000000000000000000000000000000000000000000",
    aurora_pop="64000000000000000000000000000000000000000000000000000000",
    rose_macaron="6400000000000000000000000000000000000000000000000000000000",
    heart_nectar="640000000000000000000000000000000000000000000000000000000000",
}
function Bridge.attach(r,showDetails)
    assert(not remote and r:IsA("RemoteFunction") and type(showDetails)=="function")
    remote,details=r,showDetails
end
function Bridge.open(value) open:Fire(value==true) end
function Bridge.refresh() change:Fire() end

local function quote(id)
    return remote:InvokeServer("details",id)
end
function Bridge.details()
    if details then details(quote) end
end
local function state(op,arg,price)
    if not remote then return nil,"NotBound" end
    local s,why=remote:InvokeServer(op,arg,price)
    if not s then return nil,why end
    if s.canPromptFeast and s.passId then
        local ok,info=pcall(Market.GetProductInfoAsync,Market,s.passId,Enum.InfoType.GamePass)
        if ok and type(info)=="table" and info.IsForSale and type(info.PriceInRobux)=="number" then
            s.feastPrice=info.PriceInRobux
        end
    end
    last=s
    return s
end
function Bridge.read() return state("read") end
function Bridge.buy(id) return state("buy",id,prices[id]) end
function Bridge.equip(id) return state("equip",id) end
function Bridge.setFeast(enabled) return state("setFeast",enabled) end
function Bridge.promptFeast()
    local displayed=last
    local current=Bridge.read()
    if not current or not displayed or not current.eligible or not current.detailsReady
        or not current.canPromptFeast or not current.feastPrice or current.passId~=displayed.passId
        or current.feastPrice~=displayed.feastPrice or current.equipped~=displayed.equipped then
        return current,"Refresh"
    end
    local finished=Instance.new("BindableEvent")
    local closed,didBuy=false,false
    local function done(value)
        if closed then return end
        closed,didBuy=true,value==true
        finished:Fire()
    end
    local conn=Market.PromptGamePassPurchaseFinished:Connect(function(who,passId,success)
        if who==player and passId==current.passId then done(success) end
    end)
    local ok=pcall(Market.PromptGamePassPurchase,Market,player,current.passId)
    if ok and not closed then
        task.delay(120,function() done(false) end)
        finished.Event:Wait()
    end
    closed=true
    conn:Disconnect()
    finished:Destroy()
    -- This event can only request a server check. It cannot grant the pass.
    if ok and didBuy then return Bridge.setFeast(true) end
    return Bridge.read()
end
return Bridge
