-- Client-only theatre, Y up. Templates are never moved, tinted or reparented.
local Http=game:GetService("HttpService")
local RS=game:GetService("ReplicatedStorage")
local Motion=require(script.Parent.Motion)
-- Lift For Sea Monsters (phase 20): the ONE sizing module of the game (the pack's CreatureSizing with
-- the mild rarity factor), shared with the dive and the aquarium. Not a copy beside this module.
local Sizing=require(RS:WaitForChild("Ocean"):WaitForChild("CreatureSizing"))
local Art=script.Parent:WaitForChild("Art")
local Directory=require(script.Parent.Directory)
local C,V,R=CFrame.new,Vector3.new,CFrame.Angles
local color=Color3.fromHex
local Biome=require(script.Parent.Biome)
local Habitat=require(script.Parent.Habitat)
local S={}
local chain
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
    local data=if type(encoded)=="table" then encoded else Http:JSONDecode(encoded)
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
function S.preload()
    if chain then return end
    local links=group("Links")
    makePieces(links,pack("Gear").chain,true)
    links:PivotTo(ORIGIN)
    -- Load once, outside the camera callback. Only selected rows are decoded.
    pack("Foods")
    pack("Dragon")
    for i=1,12 do pack("Zone"..i) pack("Habitat"..i) end
    chain=links
end
function S.unload()
    if chain then chain:Destroy() end
    chain=nil
    Habitat.unload()
end
-- Lift For Sea Monsters (phase 20): a new creature model is a Motor6D rig (attribute Family): its
-- joints stay (and its welded mutation shells), its Root stays the one anchored part, so
-- CreatureMotion can drive it. Every other display is made rigid as before.
local function isRig(src)
    return src:IsA("Model") and src:GetAttribute("Family")~=nil and src:FindFirstChildWhichIsA("Motor6D",true)~=nil
end
local function copyOf(src)
    assert(src:IsA("Model") or src:IsA("BasePart"),"Use a display Model or BasePart")
    local clone=assert(src:Clone(),"Display is not Archivable")
    local body=group("Display")
    clone.Parent=body
    local rig=isRig(clone)
    local root=rig and clone:FindFirstChild("Root")
    if rig and not (root and root:IsA("BasePart")) then rig=false end
    local found=false
    for _,v in ipairs(body:GetDescendants()) do
        if v:IsA("BasePart") then
            solid(v)
            if rig and v~=root then v.Anchored=false end
            found=true
        elseif rig and (v:IsA("Motor6D") or v:IsA("Weld") or v:IsA("WeldConstraint")) then
            -- (a rig's joints)
        elseif v:IsA("LuaSourceContainer") or v:IsA("LayerCollector") or v:IsA("Constraint")
            or v:IsA("JointInstance") or v:IsA("Sound") or v:IsA("ClickDetector") or v:IsA("Light")
            or v:IsA("ParticleEmitter") or v:IsA("Beam") or v:IsA("Trail")
            or v:IsA("ProximityPrompt") or v:IsA("Highlight") or v:IsA("Humanoid") then
            v:Destroy()
        end
    end
    if not found then body:Destroy() error("Empty display model",0) end
    return body,rig and clone or nil
end
-- Lift For Sea Monsters (phase 20): the creature's own bounds in world axes (the display's pivot is the
-- identity): parts only, never a mutation's dress (the "Variant" model: shells, aura, orbiting stars),
-- so a Celestial copy is exactly as long as a Natural one.
local function bodyBounds(model)
    local lo,hi=V(math.huge,math.huge,math.huge),V(-math.huge,-math.huge,-math.huge)
    local n=0
    for _,p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") and p.Transparency<1 and not p:FindFirstAncestor("Variant") then
            local cf,h=p.CFrame,p.Size*.5
            local rv,uv,lv=cf.RightVector,cf.UpVector,cf.LookVector
            local e=V(math.abs(rv.X)*h.X+math.abs(uv.X)*h.Y+math.abs(lv.X)*h.Z,
                math.abs(rv.Y)*h.X+math.abs(uv.Y)*h.Y+math.abs(lv.Y)*h.Z,
                math.abs(rv.Z)*h.X+math.abs(uv.Z)*h.Y+math.abs(lv.Z)*h.Z)
            lo=lo:Min(cf.Position-e)
            hi=hi:Max(cf.Position+e)
            n+=1
        end
    end
    if n==0 then return model:GetBoundingBox() end
    return CFrame.new((lo+hi)*.5),hi-lo
end
-- Align the nose to +X, preserve authored species size, and put the mouth at the root.
-- The supplied library faces -X. FacingYaw is a correction in degrees, default 180.
local function fit(model,isFish,yaw,id,specimenSize,rarity)
    if yaw~=0 then
        local turn=R(0,math.rad(yaw),0)
        for _,p in ipairs(model:GetDescendants()) do
            if p:IsA("BasePart") then p.CFrame=turn*p.CFrame end
        end
    end
    model.WorldPivot=CFrame.identity
    local center,size
    if isFish then center,size=bodyBounds(model) else center,size=model:GetBoundingBox() end
    local k=if isFish then Sizing.ratio(id,specimenSize,size.X,size.Y,size.Z,rarity) else 2.9/math.max(size.X,size.Y,size.Z)
    local wide=size.X*k
    local tall=size.Y*k
    local offset=V(if isFish then -wide*.5 else 0,if isFish then .05*tall else 0,0)
    -- Explicit local-space fitting also works for imported MeshParts and nested Models with displaced pivots.
    local at=center.Position
    for _,p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") then p.CFrame=p.CFrame-at end
    end
    model.WorldPivot=CFrame.identity
    model:ScaleTo(model:GetScale()*k)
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
    local zone=Biome.resolve(o)
    state.zone=zone
    state.world=group("OceanRevealLocal")
    state.habitat=Habitat.create(state.world,zone,makePieces,group,ORIGIN,o.LowFX)
    local palette=state.habitat.palette
    state.tint=color(palette.rim)
    state.glint=color(palette.accent)
    state.low=o.LowFX==true
    local lamp=Instance.new("Part")
    solid(lamp)
    lamp.Transparency=1
    lamp.Size=V(.1,.1,.1)
    lamp.CFrame=ORIGIN*C(-2,2.5,4.3)
    local sun=Instance.new("PointLight")
    sun.Color=state.tint
    sun.Range=26
    sun.Shadows=false
    sun.Brightness=1.23
    sun.Parent=lamp
    lamp.Parent=state.world
    state.hook=sun
    local id=assert(o.Id,"Missing species id")
    local entry=Directory.fish[id]
    local folder=RS:FindFirstChild("OceanCreatures")
    local source=o.Model or (folder and folder:FindFirstChild(id))
    local puppet=group("Catch",state.world)
    state.rig=puppet
    state.beats={}
    state.span=Sizing.span(id,o.Size,o.Rarity)
    if id=="golden_sea_dragon" and not source then
        local segments=pack("Dragon")
        for j,key in ipairs(keys) do
            local bone=group(key,puppet)
            makePieces(bone,segments[key],false)
            state.beats[j]=bone
        end
        local _,size=puppet:GetBoundingBox()
        local k=Sizing.ratio(id,o.Size,size.X,size.Y,size.Z,o.Rarity)
        puppet:ScaleTo(puppet:GetScale()*k)
        state.geometryScale=k
        local center,bounds=puppet:GetBoundingBox()
        state.boundsCenter,state.boundsSize=center.Position,bounds
        state.width,state.height=bounds.X,bounds.Y
        state.segmented=true
    else
        local body,rig
        if source then
            body,rig=copyOf(source)
        else
            assert(entry,"No matching mesh or preview for "..tostring(id))
            body=group("Fish")
            makePieces(body,pack("Zone"..entry.zone)[id],false)
        end
        state.width,state.height=fit(body,true,o.FacingYaw or (if string.sub(id,1,5)=="exp1_" then -90 else 180),id,o.Size,o.Rarity)
        local center,bounds=bodyBounds(body)
        state.boundsCenter,state.boundsSize=center.Position,bounds
        body.Parent=puppet
        state.beats[1]=body
        if rig then
            -- Lift For Sea Monsters (phase 20): the new creatures move by CreatureMotion (when it is there)
            local module=RS:FindFirstChild("Ocean") and RS.Ocean:FindFirstChild("CreatureMotion")
            if module then
                local ok,handle=pcall(function() return require(module).attach(rig,"approach") end)
                if ok and handle then state.motion=handle state.motionMode="approach"
                else warn("[OceanReveal] CreatureMotion",handle) end
            end
        end
    end
    local shade=Instance.new("Highlight")
    shade.FillColor=color(palette.ink)
    shade.DepthMode=Enum.HighlightDepthMode.Occluded
    shade.OutlineColor=state.tint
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
    assert(chain,"Preload the stage first")
    local state={}
    local ok,reason=pcall(loadCast,state,o)
    if not ok then
        if state.world then state.world:Destroy() end
        error(reason,0)
    end
    return state
end
function S.mount(state)
    chain.Parent=state.world
    state.world.Parent=workspace
end
function S.clear(state)
    if state.motion then pcall(function() state.motion:destroy() end) state.motion=nil end
    if chain then chain.Parent=nil end
    Habitat.release(state.habitat)
    state.world:Destroy()
end
function S.draw(state,cam,t,f,reduced)
    Habitat.draw(state.habitat,t,reduced,state.low)
    local hook=state.hook
    if f.fish then
        local head=ORIGIN*C(f.x,f.y,f.z)*R(f.bank,f.turn,f.nod)
        state.center=(C(f.x,f.y,f.z)*R(f.bank,f.turn,f.nod)):PointToWorldSpace(state.boundsCenter)
        local b=state.beats
        b[1]:PivotTo(head)
        if state.segmented then
            b[2]:PivotTo(around(head,C(jaw.Position*state.geometryScale),R(0,0,-f.gape)))
            local segment=head
            for k=1,4 do
                local angle,bend=Motion.joint(t,k)
                segment=around(segment,C(spine[k].Position*state.geometryScale),R(0,angle,bend))
                b[k+2]:PivotTo(segment)
            end
        end
        if state.motion then
            -- (CreatureMotion follows the kit's own timeline: handle:reveal(t, frame))
            local ok,err=pcall(function()
                local h=state.motion
                if type(h.reveal)=="function" then
                    h:reveal(t,f)
                else
                    local mode=if t>=Motion.hit then "reveal" else "approach"
                    if mode~=state.motionMode then state.motionMode=mode h:setMode(mode) end
                    h:step(t)
                end
            end)
            if not ok then state.motion=nil warn("[OceanReveal] CreatureMotion",err) end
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
        hook.Color=if f.show>0 then state.glint else state.tint
    end
    local focus=V(f.tx,f.ty,f.tz)
    local ray=V(f.cx,f.cy,f.cz)-focus
    local distance=ray.Magnitude
    if f.fish then
        -- Keep a near-mouth view first, then reveal actual body scale through the pullback.
        -- No per-fish normalization to the old 13.5 x 6.12 x 6.9 box.
        local reveal=Motion.ease(5.82,8.23,t)
        focus=focus:Lerp(state.center,reveal)
        local b=state.boundsSize
        local viewport=cam.ViewportSize
        local desired=Sizing.cameraDistance(b.X,b.Y,b.Z,f.fov,math.max(viewport.X,1)/math.max(viewport.Y,1),state.span)
        distance=distance+(math.max(distance,desired)-distance)*reveal
    end
    local eye=focus+ray.Unit*distance
    cam.CFrame=ORIGIN*CFrame.lookAt(eye,focus)*R(f.pitch,f.yaw,f.roll)
    cam.Focus=ORIGIN*C(focus)
    cam.FieldOfView=f.fov
end
-- Lift For Sea Monsters: offscreen checks (no world, no camera): the creature fitting of a cast
S._fit=fit
S._bodyBounds=bodyBounds
S._copyOf=copyOf
return S
