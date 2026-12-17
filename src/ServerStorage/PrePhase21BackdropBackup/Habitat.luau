-- One local underwater set per catch. All geometry comes from the same 12 Living Depths stages.
-- No writes to global Lighting, Atmosphere, Terrain or the player's aquarium.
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

function Habitat.create(parent,zone,makePieces,group,origin,low)
    low=low==true
    if idle then
        local last=idle
        idle=nil
        if last.zone==zone and last.low==low then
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
                    amount=layer.amount,center=origin*pivot,back=pivot:Inverse()})
            end
        end
    end
    root:PivotTo(origin)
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
function Habitat.release(set)
    if idle then idle.root:Destroy() end
    set.root.Parent=nil
    idle=set
end
function Habitat.unload()
    if idle then idle.root:Destroy() idle=nil end
end
return Habitat
