-- OceanReveal / Biome. Added for Lift the Ocean! (not in the original kit): the backdrop of a shot
-- follows the biome of the catch. The hero stage of that zone (ReplicatedStorage.OceanStages.zone_NN,
-- the scenery the dive just showed) stands behind the bait in place of the shared reef, the far
-- water takes the zone's colours, and this client's Lighting is tuned for the shot and put back
-- exactly afterwards. Without a biome (or without its stage) the shared reef plays as before.
-- Client only. Never yields. Stage.mount / Stage.clear are the only callers besides prepare.
local Lighting=game:GetService("Lighting")
local RS=game:GetService("ReplicatedStorage")
local C=CFrame.new
local Biome={}
local cache={}            -- [zone index] = Model | false (no stage for it)
local saved,mounted
local NEON=.85            -- the stages are authored for an unlit viewport: their Neon a little darker in the lit world
local AMBIENT=Color3.fromRGB(120,130,140)
local BLACK=Color3.new(0,0,0)
local WHITE=Color3.new(1,1,1)
-- the lens' lane to the bait, in stage space (x, y, z from the Origin part): nothing may stand in it
local LO,HI=Vector3.new(-11,-10,-2),Vector3.new(7,7,50)
local PANE=C(0,-20,-104)  -- the far water behind the deepest cliff of a stage

local function tone(v)
    if typeof(v)=="Color3" then return v end
    if type(v)=="string" then
        local ok,c=pcall(Color3.fromHex,v)
        if ok then return c end
    end
    return nil
end

-- Clone and dress the stage of one zone (once; cached). Safe to call early, e.g. when the slam starts.
function Biome.prepare(index)
    if type(index)~="number" or index%1~=0 then return nil end
    local have=cache[index]
    if have and not have:FindFirstChild("Origin") then have=nil cache[index]=nil end -- destroyed with a world: rebuild
    if have~=nil then return have or nil end
    cache[index]=false
    local folder=RS:FindFirstChild("OceanStages")
    local src=folder and folder:FindFirstChild(string.format("zone_%02d",index))
    if not (src and src:IsA("Model") and src.Archivable) then return nil end
    local origin=src:FindFirstChild("Origin")
    if not (origin and origin:IsA("BasePart")) then return nil end
    local model=src:Clone()
    model.Name="OceanRevealBiome"
    local anchor=model:FindFirstChild("Origin")
    local inv=anchor.CFrame:Inverse()
    for _,d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored=true
            d.CanCollide=false
            d.CanQuery=false
            d.CanTouch=false
            d.CastShadow=false
            if d.Material==Enum.Material.Neon then
                local h,s,v=d.Color:ToHSV()
                local size=d.Size
                if s<.3 and math.min(size.X,size.Y,size.Z)>=6 then
                    d.Material=Enum.Material.SmoothPlastic -- a big pale light body would white out
                else
                    d.Color=Color3.fromHSV(h,s,v*NEON)
                end
            end
            local rel=inv*d.CFrame
            local half=d.Size*.5
            local r,u,l=rel.RightVector,rel.UpVector,rel.LookVector
            local ex=math.abs(r.X)*half.X+math.abs(u.X)*half.Y+math.abs(l.X)*half.Z
            local ey=math.abs(r.Y)*half.X+math.abs(u.Y)*half.Y+math.abs(l.Y)*half.Z
            local ez=math.abs(r.Z)*half.X+math.abs(u.Z)*half.Y+math.abs(l.Z)*half.Z
            local p=rel.Position
            if p.X+ex>LO.X and p.X-ex<HI.X and p.Y+ey>LO.Y and p.Y-ey<HI.Y and p.Z+ez>LO.Z and p.Z-ez<HI.Z then
                d.Transparency=1
            end
        elseif d:IsA("LuaSourceContainer") or d:IsA("Sound") or d:IsA("Constraint") or d:IsA("JointInstance") then
            d:Destroy()
        end
    end
    anchor.Transparency=1
    model.PrimaryPart=anchor
    cache[index]=model
    return model
end

local function saveLighting()
    if saved then return end
    local s={FogColor=Lighting.FogColor,FogStart=Lighting.FogStart,FogEnd=Lighting.FogEnd,
        Ambient=Lighting.Ambient,OutdoorAmbient=Lighting.OutdoorAmbient}
    local atm=Lighting:FindFirstChildOfClass("Atmosphere")
    if atm then
        s.atm={atm,atm.Density,atm.Offset,atm.Color,atm.Decay,atm.Glare,atm.Haze}
    end
    local bloom=Lighting:FindFirstChild("OceanBloom")
    if bloom and bloom:IsA("BloomEffect") then s.bloom={bloom,bloom.Intensity,bloom.Threshold} end
    saved=s
end
local function restoreLighting()
    local s=saved
    if not s then return end
    saved=nil
    pcall(function()
        Lighting.FogColor=s.FogColor
        Lighting.FogStart=s.FogStart
        Lighting.FogEnd=s.FogEnd
        Lighting.Ambient=s.Ambient
        Lighting.OutdoorAmbient=s.OutdoorAmbient
    end)
    if s.atm then
        pcall(function()
            local a=s.atm
            a[1].Density,a[1].Offset,a[1].Color,a[1].Decay,a[1].Glare,a[1].Haze=a[2],a[3],a[4],a[5],a[6],a[7]
        end)
    end
    if s.bloom then
        pcall(function() s.bloom[1].Intensity,s.bloom[1].Threshold=s.bloom[2],s.bloom[3] end)
    end
end
local function applyLighting(mid,bottom)
    saveLighting()
    local fog=mid:Lerp(bottom,.25)
    local amb=AMBIENT:Lerp(mid,.18)
    Lighting.FogColor=fog
    Lighting.FogStart=24
    Lighting.FogEnd=300
    Lighting.Ambient=amb
    Lighting.OutdoorAmbient=amb
    local a=saved.atm
    if a and a[1].Parent then
        a[1].Density=0
        a[1].Offset=0
        a[1].Color=fog
        a[1].Decay=fog
        a[1].Glare=0
        a[1].Haze=0
    end
    local b=saved.bloom
    if b and b[1].Parent then
        b[1].Intensity=b[2]*.55
        b[1].Threshold=b[3]+.5
    end
end

-- set = {sea = the kit's set Model, reef = its reef pieces (a child Model), pane = the far-water Part}
function Biome.mount(state,set,origin)
    Biome.clear()
    local b=state and state.biome
    if type(b)~="table" then return end
    local top,mid,bottom=tone(b.top),tone(b.mid),tone(b.bottom)
    local model=Biome.prepare(tonumber(b.index))
    local m={set=set}
    if model then
        set.reef.Parent=nil
        model:PivotTo(origin)
        model.Parent=state.world
        m.model=model
    end
    if top and mid and bottom then
        local pane=set.pane
        local grad=pane and pane:FindFirstChildWhichIsA("UIGradient",true)
        if grad then
            m.grad,m.keys,m.paneCF,m.paneColor=grad,grad.Color,pane.CFrame,pane.Color
            local q=ColorSequenceKeypoint.new
            grad.Color=ColorSequence.new({q(0,top:Lerp(WHITE,.12)),q(.34,top),q(.52,mid),q(.74,mid:Lerp(bottom,.6)),q(1,bottom:Lerp(BLACK,.25))})
            pane.Color=bottom
            if model then pane.CFrame=origin*PANE end
        end
        if model then applyLighting(mid,bottom) end
    end
    mounted=m
end

-- Idempotent. Runs BEFORE the shot's world is destroyed, so the cached stage survives it.
function Biome.clear()
    local m=mounted
    mounted=nil
    if m then
        if m.model then pcall(function() m.model.Parent=nil end) end
        pcall(function()
            if m.set.reef.Parent~=m.set.sea then m.set.reef.Parent=m.set.sea end
            if m.grad then
                m.grad.Color=m.keys
                m.set.pane.CFrame=m.paneCF
                m.set.pane.Color=m.paneColor
            end
        end)
    end
    restoreLighting()
end

function Biome.unload()
    Biome.clear()
    for index,model in pairs(cache) do
        if model then pcall(function() model:Destroy() end) end
        cache[index]=nil
    end
end
return Biome
