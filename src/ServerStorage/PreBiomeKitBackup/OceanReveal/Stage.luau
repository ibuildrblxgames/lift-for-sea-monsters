-- Client-only theatre, Y up. Templates are never moved, tinted or reparented.
local Http=game:GetService("HttpService")
local RS=game:GetService("ReplicatedStorage")
local Motion=require(script.Parent.Motion)
local Art=script.Parent:WaitForChild("Art")
local Directory=require(script.Parent.Directory)
local Biome=require(script.Parent.Biome) -- Lift the Ocean!: the backdrop follows the biome of the catch (options.Biome)
local C,V,R=CFrame.new,Vector3.new,CFrame.Angles
local color=Color3.fromHex
local S={}
local sea,chain,hook,set
-- Change this to a clear area of sky if your place has scenery up here.
local ORIGIN=C(0,4800,0)
local function group(name,parent)
    local m=Instance.new("Model")
    m.Name=name
    m.WorldPivot=CFrame.identity
    m.Parent=parent
    return m
end
local function pack(key)
    return require(Art:WaitForChild(key,12))
end
local function solid(p)
    p.Anchored=true
    p.CanCollide=false
    p.CanQuery=false
    p.CanTouch=false
    p.CastShadow=false
end
local function makePieces(model,encoded,batched)
    local data=Http:JSONDecode(encoded)
    for i,row in ipairs(data) do
        local kind=row[1]
        local p=Instance.new(kind==3 and "WedgePart" or "Part")
        p.Name=row[18] or "Detail"
        solid(p)
        p.Size=V(row[2],row[3],row[4])
        p.CFrame=C(table.unpack(row,5,16))
        local rgb=row[17]
        p.Color=color(string.sub(rgb,1,6))
        p.Material=if #rgb>6 then Enum.Material.Neon else Enum.Material.SmoothPlastic
        if kind==1 then
            if row[2]==row[3] and row[3]==row[4] then
                p.Shape=Enum.PartType.Ball
            else
                local mesh=Instance.new("SpecialMesh")
                mesh.MeshType=Enum.MeshType.Sphere
                mesh.Parent=p
            end
        elseif kind==2 then p.Shape=Enum.PartType.Cylinder end
        p.Parent=model
        if batched and i%90==0 then task.wait() end
    end
end
local function horizon(parent)
    local p=Instance.new("Part")
    solid(p)
    p.Name="Deep ocean"
    p.CFrame=C(0,0,-58)
    p.Size=V(580,480,1)
    p.Color=color("035286")
    p.Parent=parent
    local pane=Instance.new("SurfaceGui")
    pane.Face=Enum.NormalId.Back
    pane.SizingMode=Enum.SurfaceGuiSizingMode.FixedSize
    pane.CanvasSize=Vector2.new(760,768)
    pane.LightInfluence=0
    pane.Parent=p
    local water=Instance.new("Frame")
    water.Size=UDim2.fromScale(1,1)
    water.BackgroundColor3=color("FFFFFF")
    water.BorderSizePixel=0
    water.Parent=pane
    local grad=Instance.new("UIGradient")
    grad.Rotation=90
    local q=ColorSequenceKeypoint.new
    grad.Color=ColorSequence.new({q(0,color("81FFEF")),q(.405,color("4EEDEB")),q(.495,color("0A93BD")),q(.556,color("065189")),q(1,color("03184C"))})
    grad.Parent=water
end
function S.preload()
    if sea then return end
    local background=group("OceanRevealSet")
    horizon(background)
    local reef=group("Reef",background) -- its own Model so a biome stage can stand in for it
    for i=1,Directory.sections do
        makePieces(reef,pack("Reef"..i).data,true)
    end
    background:PivotTo(ORIGIN)
    local links=group("Links")
    makePieces(links,pack("Gear").chain,true)
    links:PivotTo(ORIGIN)
    local lamp=Instance.new("Part")
    solid(lamp)
    lamp.Transparency=1
    lamp.Size=V(.1,.1,.1)
    lamp.CFrame=ORIGIN*C(-2,2.5,4.3)
    local sun=Instance.new("PointLight")
    sun.Color=color("D3FBFF")
    sun.Range=26
    sun.Shadows=false
    sun.Brightness=1.23
    sun.Parent=lamp
    lamp.Parent=background
    -- Load once, outside the camera callback. Only selected rows are decoded.
    pack("Foods")
    pack("Dragon")
    for i=1,12 do pack("Zone"..i) end
    sea,chain,hook=background,links,sun
    set={sea=background,reef=reef,pane=background:FindFirstChild("Deep ocean")}
end
function S.unload()
    pcall(Biome.unload)
    if sea then sea:Destroy() chain:Destroy() end
    sea,chain,hook,set=nil,nil,nil,nil
end
local function copyOf(src)
    assert(src:IsA("Model") or src:IsA("BasePart"),"Use a display Model or BasePart")
    local clone=assert(src:Clone(),"Display is not Archivable")
    local body=group("Display")
    clone.Parent=body
    local found=false
    for _,v in ipairs(body:GetDescendants()) do
        if v:IsA("BasePart") then
            solid(v)
            found=true
        elseif v:IsA("LuaSourceContainer") or v:IsA("LayerCollector") or v:IsA("Constraint")
            or v:IsA("JointInstance") or v:IsA("Sound") or v:IsA("ClickDetector") or v:IsA("Light")
            or v:IsA("ParticleEmitter") or v:IsA("Beam") or v:IsA("Trail")
            or v:IsA("ProximityPrompt") or v:IsA("Highlight") or v:IsA("Humanoid") then
            v:Destroy()
        end
    end
    if not found then body:Destroy() error("Empty display model",0) end
    return body
end
-- Align the nose to +X, fit a fixed camera volume and put the mouth at the root.
-- The supplied library faces -X. FacingYaw is a correction in degrees, default 180.
local function fit(model,isFish,yaw)
    if yaw~=0 then
        local turn=R(0,math.rad(yaw),0)
        for _,p in ipairs(model:GetDescendants()) do
            if p:IsA("BasePart") then p.CFrame=turn*p.CFrame end
        end
    end
    model.WorldPivot=CFrame.identity
    local center,size=model:GetBoundingBox()
    local k=if isFish then math.min(13.5/size.X,6.12/size.Y,6.9/size.Z) else 2.9/math.max(size.X,size.Y,size.Z)
    local wide=size.X*k
    local tall=size.Y*k
    local offset=V(if isFish then -wide*.5 else 0,if isFish then .05*tall else 0,0)
    -- Explicit local-space fitting also works for imported MeshParts and nested Models with displaced pivots.
    local at=center.Position
    for _,p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") then p.CFrame=p.CFrame-at end
    end
    model.WorldPivot=CFrame.identity
    model:ScaleTo(k)
    local mouth=model:FindFirstChild("RevealMouth",true)
    if isFish and mouth and mouth:IsA("Attachment") then offset=-mouth.WorldPosition end
    model:PivotTo(C(offset))
    model.WorldPivot=CFrame.identity
    return wide,tall
end
local keys={"Head","Jaw","Neck","Body","Tail","Fluke"}
local spine={C(-3.65,0,0),C(-6,-.76,0),C(-8.65,0,0),C(-11.25,.94,0)}
local jaw=C(-1.86,0,0)
local pivot=C(.09,.85,0)
local function around(m,joint,rot)
    return m*joint*rot*joint:Inverse()
end
local function loadCast(state,o)
    state.world=group("OceanRevealLocal")
    state.biome=o.Biome -- {index, top, mid, bottom}: the zone of the catch, or nil for the shared reef
    local id=assert(o.Id,"Missing species id")
    local entry=Directory.fish[id]
    local folder=RS:FindFirstChild("OceanCreatures")
    local source=o.Model or (folder and folder:FindFirstChild(id))
    local puppet=group("Catch",state.world)
    state.rig=puppet
    state.beats={}
    if id=="golden_sea_dragon" and not source then
        local segments=pack("Dragon")
        for j,key in ipairs(keys) do
            local bone=group(key,puppet)
            makePieces(bone,segments[key],false)
            state.beats[j]=bone
        end
        state.width,state.height=14,5.6
        state.segmented=true
    else
        local body
        if source then
            body=copyOf(source)
        else
            assert(entry,"No matching mesh or preview for "..tostring(id))
            body=group("Fish")
            makePieces(body,pack("Zone"..entry.zone)[id],false)
        end
        state.width,state.height=fit(body,true,o.FacingYaw or 180)
        body.Parent=puppet
        state.beats[1]=body
    end
    local shade=Instance.new("Highlight")
    shade.FillColor=color("031039")
    shade.DepthMode=Enum.HighlightDepthMode.Occluded
    shade.OutlineColor=color("97FFF5")
    shade.OutlineTransparency=1
    shade.Adornee=puppet
    shade.Parent=puppet
    state.shade=shade
    local bait=o.BaitId or "plain"
    if o.BaitModel then
        state.bait=copyOf(o.BaitModel)
        local _,h=fit(state.bait,false,o.BaitYaw or 0)
        state.hookY=h*.5
    else
        local food=pack("Foods")
        state.bait=group("Lure",state.world)
        makePieces(state.bait,assert(food[bait],"Unknown bait "..tostring(bait)),false)
        local _,size=state.bait:GetBoundingBox()
        state.hookY=if bait=="trident_sushi" then .85 else size.Y*.5
    end
    state.bait.Parent=state.world
    state.bait:PivotTo(ORIGIN)
    for _,segment in ipairs(state.beats) do segment:PivotTo(ORIGIN*C(0,-330,0)) end
end
function S.cast(o)
    assert(sea,"Preload the stage first")
    local state={}
    local ok,reason=pcall(loadCast,state,o)
    if not ok then
        if state.world then state.world:Destroy() end
        error(reason,0)
    end
    return state
end
function S.mount(state)
    hook.Brightness=1.23
    hook.Color=color("D3FBFF")
    sea.Parent=state.world
    chain.Parent=state.world
    local ok,err=pcall(Biome.mount,state,set,ORIGIN)
    if not ok then warn("[OceanReveal] Biome backdrop",err) pcall(Biome.clear) end
    state.world.Parent=workspace
end
function S.clear(state)
    pcall(Biome.clear) -- first: the cached biome stage leaves the world before the world is destroyed
    if sea then sea.Parent=nil chain.Parent=nil end
    state.world:Destroy()
end
function S.draw(state,cam,t,f,reduced)
    if f.fish then
        local head=ORIGIN*C(f.x,f.y,f.z)*R(f.bank,f.turn,f.nod)
        local b=state.beats
        b[1]:PivotTo(head)
        if state.segmented then
            b[2]:PivotTo(around(head,jaw,R(0,0,-f.gape)))
            local segment=head
            for k=1,4 do
                local angle,bend=Motion.joint(t,k)
                segment=around(segment,spine[k],R(0,angle,bend))
                b[k+2]:PivotTo(segment)
            end
        end
        state.shade.FillTransparency=.13+.87*f.light
        state.shade.OutlineTransparency=1-(if reduced then 0 else .83*f.glow)
    end
    local food=C(f.bx,f.by,f.bz)*R(-.04,f.spin,f.tilt)
    if f.food then
        state.bait:PivotTo(ORIGIN*food)
    elseif not state.gone then
        state.gone=true
        state.bait:PivotTo(ORIGIN*C(0,-310,0))
    end
    if f.chain then
        local top=food*C(.09,state.hookY,0)
        chain:PivotTo(ORIGIN*C(0,f.chainUp,0)*C(top.Position)*R(0,0,-.074*f.bx)*pivot:Inverse())
    elseif not state.locked then
        state.locked=true
        chain:PivotTo(ORIGIN*C(0,170,0))
    end
    if not reduced then
        hook.Brightness=1.23+2.74*f.glow+.42*f.show
        hook.Color=if f.show>0 then color("FFE29B") else color("D3FBFF")
    end
    local correction=(14-state.width)*.43*Motion.ease(5.81,8.23,t)
    -- Move tall catches and wide fins inside the gap between the odds and income.
    local title=Motion.ease(8.23,8.86,t)
    local yFix=0
    local padding=0
    if not state.segmented then
        padding=math.clamp(state.height/6.12,0,1)*title*.29
        yFix=-1.44*title
        correction-=(.86+math.max(0,10-state.width)*.064)*title
    end
    local focus=V(f.tx+correction,f.ty+yFix,f.tz)
    local eye=V(f.cx+correction,f.cy+yFix,f.cz)
    eye=eye+(eye-focus)*padding
    cam.CFrame=ORIGIN*CFrame.lookAt(eye,focus)*R(f.pitch,f.yaw,f.roll)
    cam.Focus=ORIGIN*C(focus)
    cam.FieldOfView=f.fov
end
return S
