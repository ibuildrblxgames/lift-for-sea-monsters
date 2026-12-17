-- One local underwater set per catch. All geometry comes from the same 12 Living Depths stages.
-- No writes to global Lighting, Atmosphere, Terrain or the player's aquarium.
-- Lift For Sea Monsters (phase 21, see KIT_PATCHES.md): at the reveal's blink cut Stage scales this set up with
-- the shot (Habitat.fit: a giant stays bigger than the set, the set still fills the frame) and only the pieces
-- that would touch the creature (hidden at the cut) or block the view (faded during the pullback with
-- LocalTransparencyModifier, the POV pack's fade) go; Habitat.reset puts everything back before any reuse.
local Http=game:GetService("HttpService")
local Art=script.Parent:WaitForChild("Art")
local Biome=require(script.Parent.Biome)
local Habitat={}
local C,V,R=CFrame.new,Vector3.new,CFrame.Angles
local color=Color3.fromHex
local idle

local function water(parent,palette)
    local p=Instance.new("Part")
    p.Name="Water horizon"
    p.Anchored=true
    p.CanCollide=false
    p.CanTouch=false
    p.CanQuery=false
    p.CastShadow=false
    p.CFrame=C(0,0,-118)
    p.Size=V(2040,1160,1)
    p.Color=color(palette.mid)
    p.Material=Enum.Material.Neon
    p.Parent=parent
    local panel=Instance.new("SurfaceGui")
    panel.Face=Enum.NormalId.Back
    panel.SizingMode=Enum.SurfaceGuiSizingMode.FixedSize
    panel.CanvasSize=Vector2.new(960,1024)
    panel.LightInfluence=0
    panel.Parent=p
    local fill=Instance.new("Frame")
    fill.Size=UDim2.fromScale(1,1)
    fill.BackgroundColor3=color("FFFFFF")
    fill.BorderSizePixel=0
    fill.Parent=panel
    local grad=Instance.new("UIGradient")
    grad.Rotation=90
    local q=ColorSequenceKeypoint.new
    grad.Color=ColorSequence.new({q(0,color(palette.top)),q(.445,color(palette.top)),
        q(.50,color(palette.mid)),q(.557,color(palette.bottom)),q(1,color(palette.bottom))})
    grad.Parent=fill
    return p
end

-- (phase 21) every set part's rest pose relative to the origin, its section and its animated band
local function record(result,origin)
    result.parts,result.cf0,result.size0,result.layer,result.bandOf={},{},{},{},{}
    local bandIndex={}
    for i,b in ipairs(result.bands) do bandIndex[b.model]=i end
    for _,section in ipairs(result.root:GetChildren()) do
        if section:IsA("Model") then
            local band=bandIndex[section]
            for _,p in ipairs(section:GetDescendants()) do
                if p:IsA("BasePart") then
                    local n=#result.parts+1
                    result.parts[n]=p
                    result.cf0[n]=origin:ToObjectSpace(p.CFrame)
                    result.size0[n]=p.Size
                    result.layer[n]=section.Name
                    result.bandOf[n]=band
                end
            end
        end
    end
end

function Habitat.create(parent,zone,makePieces,group,origin,low)
    low=low==true
    if idle then
        local last=idle
        idle=nil
        if last.zone==zone and last.low==low then
            Habitat.reset(last)
            last.root.Parent=parent
            return last
        end
        last.root:Destroy()
    end
    local key="Habitat"..tostring(zone)
    local data=Http:JSONDecode(require(Art:WaitForChild(key,12)).data)
    assert(data.id==zone and data.name==Biome.names[zone],"Mismatched habitat asset")
    local root=group("Water_"..zone,parent)
    local result={root=root,zone=zone,low=low,bands={},palette=data.palette,origin=origin}
    result.sky=water(root,data.palette)
    for _,layer in ipairs(data.layers) do
        if not (low and layer.key=="Sides") then
            local section=group(layer.key,root)
            makePieces(section,layer.rows,false)
            if layer.mode~="still" then
                local pivot=C(table.unpack(layer.pivot))
                table.insert(result.bands,{model=section,mode=layer.mode,speed=layer.speed,
                    amount=layer.amount,center=origin*pivot,back=pivot:Inverse(),pivot=pivot,amount0=layer.amount})
            end
        end
    end
    root:PivotTo(origin)
    record(result,origin)
    return result
end

function Habitat.draw(set,t,reduced,low)
    if reduced and set.frozen then return end
    set.frozen=reduced
    for _,b in ipairs(set.bands) do
        local dt=if reduced then 0 else t*b.speed
        local h=math.sin(dt)*b.amount
        local offset
        if b.mode=="spin" then offset=R(0,0,dt)
        elseif b.mode=="sway" then offset=R(0,0,h)
        elseif b.mode=="swim" then offset=C(h,0,0)
        else offset=C(0,h,0) end
        b.model:PivotTo(b.center*offset*b.back)
    end
end

-- (phase 21) Which pieces of the set, scaled by g about the origin, touch the creature (1) or block the
-- view (2); test(cf, size) works in origin space. An animated band is checked over its whole movement
-- (both ends of a bob / swim / sway, eight steps of a spin) and goes as one piece.
local SPIN={}
for i=0,7 do SPIN[i+1]=i*math.pi/4 end
function Habitat.judge(set,g,test)
    local codes,bandCode={},{}
    local moves={}
    for bi,b in ipairs(set.bands) do
        local pv=b.pivot.Rotation+b.pivot.Position*g
        local list={}
        if b.mode=="spin" then
            for _,a in ipairs(SPIN) do table.insert(list,pv*R(0,0,a)*pv:Inverse()) end
        else
            local amount=if b.mode=="swim" or b.mode=="bob" then b.amount0*g else b.amount0
            for _,h in ipairs({0,amount,-amount}) do
                local offset=if b.mode=="sway" then R(0,0,h) elseif b.mode=="swim" then C(h,0,0) else C(0,h,0)
                table.insert(list,pv*offset*pv:Inverse())
            end
        end
        moves[bi]=list
    end
    for i=1,#set.cf0 do
        local c=set.cf0[i]
        local cf=c.Rotation+c.Position*g
        local size=set.size0[i]*g
        local b=set.bandOf[i]
        local code=0
        if b and moves[b] then
            if not bandCode[b] then
                for _,m in ipairs(moves[b]) do
                    code=math.max(code,test(m*cf,size))
                    if code==1 then break end
                end
            end
        else
            code=test(cf,size)
        end
        codes[i]=code
        if b and code>0 then bandCode[b]=math.max(bandCode[b] or 0,code) end
    end
    for i=1,#codes do
        local b=set.bandOf[i]
        if b and bandCode[b] then codes[i]=bandCode[b] end
    end
    return codes
end
-- (phase 21) At the blink cut: scale the set by g, hide what touches the creature. The kit's water horizon
-- makes way for the Dressing's sky panel (sized for the shot).
function Habitat.fit(set,g,codes)
    for _,b in ipairs(set.bands) do b.model:PivotTo(set.origin) end
    for i,p in ipairs(set.parts) do
        local c=set.cf0[i]
        p.Size=set.size0[i]*g
        p.CFrame=set.origin*(c.Rotation+c.Position*g)
        p.LocalTransparencyModifier=if codes and codes[i]==1 then 1 else 0
    end
    for _,b in ipairs(set.bands) do
        local pv=b.pivot.Rotation+b.pivot.Position*g
        b.center=set.origin*pv
        b.back=pv:Inverse()
        b.amount=if b.mode=="swim" or b.mode=="bob" then b.amount0*g else b.amount0
        b.model.WorldPivot=set.origin
    end
    set.g,set.codes,set.fade,set.frozen=g,codes,nil,nil
    if set.sky then set.sky.Parent=nil end
end
-- The POV pack's sightline fade (0..1 over the pullback), only for the pieces judged in the way. Without a
-- judgement (the dressing could not be planned) the pack's own rule: the Stone, Sides and Near sections.
function Habitat.fade(set,a)
    a=math.floor(a*32+.5)/32
    if a==set.fade then return end
    set.fade=a
    local codes=set.codes
    for i,p in ipairs(set.parts) do
        if codes then
            if codes[i]==2 then p.LocalTransparencyModifier=a end
        else
            local l=set.layer[i]
            if l=="Stone" or l=="Sides" or l=="Near" then p.LocalTransparencyModifier=a end
        end
    end
end
function Habitat.reset(set)
    if not (set.g or set.fade) then return end
    for _,b in ipairs(set.bands) do b.model:PivotTo(set.origin) end
    for i,p in ipairs(set.parts) do
        p.Size=set.size0[i]
        p.CFrame=set.origin*set.cf0[i]
        p.LocalTransparencyModifier=0
    end
    for _,b in ipairs(set.bands) do
        b.center=set.origin*b.pivot
        b.back=b.pivot:Inverse()
        b.amount=b.amount0
        b.model.WorldPivot=set.origin
    end
    if set.sky then set.sky.Parent=set.root end
    set.g,set.codes,set.fade,set.frozen=nil,nil,nil,nil
end
function Habitat.release(set)
    if idle then idle.root:Destroy() end
    pcall(Habitat.reset,set)
    set.root.Parent=nil
    idle=set
end
function Habitat.unload()
    if idle then idle.root:Destroy() idle=nil end
end
return Habitat
