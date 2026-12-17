-- Client-only theatre, Y up. Templates are never moved, tinted or reparented.
local Http=game:GetService("HttpService")
local RS=game:GetService("ReplicatedStorage")
local Motion=require(script.Parent.Motion)
-- Lift For Sea Monsters (phase 20): the ONE sizing module of the game (the pack's CreatureSizing with
-- the mild rarity factor), shared with the dive and the aquarium. Not a copy beside this module.
local Sizing=require(RS:WaitForChild("Ocean"):WaitForChild("CreatureSizing"))
-- (POV pack, merged phase 21) three camera perspectives, the camera-space bounds fit
local Perspectives=require(script.Parent.Perspectives)
local CameraFit=require(script.Parent.CameraFit)
-- Lift For Sea Monsters (phase 21, see KIT_PATCHES): the backdrop around the catch (Dressing), the habitat
-- scaled with the shot at the blink cut, and the reveal overlay told where the creature is on screen
local Dressing=require(script.Parent.Dressing)
local Effects=require(script.Parent.Effects)
-- Lift For Sea Monsters (phase 22, see KIT_PATCHES): size cues before the reveal (Cues). Optional: without the
-- module, or when it fails, the reveal plays exactly as before.
local Cues
do
    local module=script.Parent:FindFirstChild("Cues")
    if module then
        local ok,result=pcall(require,module)
        if ok then Cues=result else warn("[OceanReveal] Cues",result) end
    end
end
-- Lift For Sea Monsters (phase 23, see KIT_PATCHES): rarity / mutation colour at the reveal (Glory). Optional and
-- guarded like Cues: without it the reveal plays exactly as before.
local Glory
do
    local module=script.Parent:FindFirstChild("Glory")
    if module then
        local ok,result=pcall(require,module)
        if ok then Glory=result else warn("[OceanReveal] Glory",result) end
    end
end
-- Lift For Sea Monsters (phase 24): an optional per-biome enclosure (Shell, SHELL24 job) around the whole reveal shot.
-- Without it Dressing's own water box encloses the shot.
local Shell
do
    local module=script.Parent:FindFirstChild("Shell")
    if module then
        local ok,result=pcall(require,module)
        if ok and type(result)=="table" and type(result.build)=="function" then Shell=result
        elseif not ok then warn("[OceanReveal] Shell",result) end
    end
end
local TIERS={Common=1,Uncommon=2,Rare=3,Epic=4,Legendary=5,Secret=6}
local MUTATIONS={Gilded=true,Prismatic=true,Celestial=true}
local Art=script.Parent:WaitForChild("Art")
local Directory=require(script.Parent.Directory)
local C,V,R=CFrame.new,Vector3.new,CFrame.Angles
local color=Color3.fromHex
local Biome=require(script.Parent.Biome)
local Habitat=require(script.Parent.Habitat)
local S={}
local chain
local prepareSet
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
    Dressing.unload()
end
-- Lift For Sea Monsters (phase 20): a new creature model is a Motor6D rig (attribute Family): its
-- joints stay (and its welded mutation shells), its Root stays the one anchored part, so
-- CreatureMotion can drive it. Every other display is made rigid as before.
local function isRig(src)
    return src:IsA("Model") and src:GetAttribute("Family")~=nil and src:FindFirstChildWhichIsA("Motor6D",true)~=nil
end
local function copyOf(src)
    assert(src:IsA("Model") or src:IsA("BasePart"),"Use a display Model or BasePart")
    -- (phase 27) the dive may be hiding the cube's fish (FishFactory.setTransparency 1) or darkening
    -- it (setSilhouette) right when the reveal copies it; a copy taken then stays invisible (only the
    -- Highlight outline showed). Show the source in full colour for the copy, then put it back.
    local FF,tr,sil=nil,0,0
    pcall(function()
        FF=require(RS:WaitForChild("Ocean"):WaitForChild("FishFactory"))
        if type(FF.visualState)=="function" then
            local a,b=FF.visualState(src)
            tr,sil=tonumber(a) or 0,tonumber(b) or 0
        end
    end)
    if FF and tr>0 then pcall(FF.setTransparency,src,0) end
    if FF and sil>0 then pcall(FF.setSilhouette,src,0) end
    local okClone,clone=pcall(function() return src:Clone() end)
    if FF and sil>0 then pcall(FF.setSilhouette,src,sil) end
    if FF and tr>0 then pcall(FF.setTransparency,src,tr) end
    clone=assert(okClone and clone,"Display is not Archivable")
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
-- (phase 21) Far shots widen the lens a little (up to WIDE degrees, blended in with the pullback) so the camera
-- stays closer to a giant: less of the water's haze between them. Same framing (occupancy) as before.
local WIDE=16
local function aspectNow()
    local cam=workspace.CurrentCamera
    local v=cam and cam.ViewportSize or Vector2.new(16,9)
    return math.max(v.X,1)/math.max(v.Y,1)
end
local function widen(state,aspect)
    if state.wideAspect~=aspect then
        local b=state.boundsSize
        local d0=Sizing.cameraDistance(b.X,b.Y,b.Z,44.75,aspect,state.span)
        state.wideAspect=aspect
        state.geo.wide=WIDE*Motion.ease(200,700,d0)
    end
end
prepareSet=function(state,aspect)
    if state.dress then Dressing.release(state.dress) state.dress=nil end
    if state.preDress then Dressing.release(state.preDress) state.preDress=nil end
    state.setPlan=nil
    widen(state,aspect)
    state.planAspect=aspect
    local ok,result=pcall(Dressing.prepare,{geo=state.geo,aspect=aspect,reduced=state.reduced,perspective=state.perspective,
        Motion=Motion,set=state.habitat,judge=Habitat.judge,uid=state.uid,tier=Dressing.tier(),shell=Shell~=nil})
    if not ok then warn("[OceanReveal] Backdrop",result) return end
    state.setPlan=result
    local built,h=pcall(Dressing.build,result.plan,ORIGIN,state.reduced)
    if built then state.dress=h else warn("[OceanReveal] Backdrop",h) end
    -- (phase 27) the swim-up's own set (before the cut): the biome around the bait, gone at the cut
    if type(Dressing.preparePre)=="function" then
        local okp,pre=pcall(Dressing.preparePre,{geo=state.geo,aspect=aspect,reduced=state.reduced,perspective=state.perspective,
            Motion=Motion,set=state.habitat,uid=state.uid,tier=Dressing.tier()},result.plan)
        if okp and pre then
            local bp,hp=pcall(Dressing.build,pre.plan,ORIGIN,state.reduced)
            if bp then state.preDress=hp else warn("[OceanReveal] Backdrop",hp) end
        elseif not okp then warn("[OceanReveal] Backdrop",pre) end
    end
    -- (phase 24) the Shell encloses the creature and every camera position from the cut to the hold
    if state.shell then pcall(Shell.release,state.shell) state.shell=nil end
    -- Dressing.prepare sized it (every camera position, the creature and the authored set inside, radius <= 550 so
    -- the far water stays inside the Play client's render distance); a bigger shot keeps Dressing's water box
    local spec=result.shell
    if Shell and spec then
        local ok,model=pcall(Shell.build,state.zone,{center=ORIGIN*CFrame.lookAt(spec.center,spec.center+spec.fh),radius=spec.radius,
            quality=({"low","medium","high"})[Dressing.tier()] or "medium",reduced=state.reduced,seed=Dressing.seed(state.uid)})
        if ok and typeof(model)=="Instance" then
            model.Parent=nil
            state.shell=model
        elseif not ok then warn("[OceanReveal] Shell",model) end
    end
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
    -- (phase 28) a Beyond Cosmic fish has no kit geometry here: its template is OceanAssets.Creatures[catalog]
    if not source and string.sub(id,1,5)=="exp2_" then source=Directory.model(id) end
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
            -- (phase 28) fail at once (no 12 s wait for an Art/Zone13..22 that does not ship)
            assert(entry.zone<=12 or Art:FindFirstChild("Zone"..entry.zone),"No model for "..tostring(id))
            body=group("Fish")
            makePieces(body,pack("Zone"..entry.zone)[id],false)
        end
        state.width,state.height=fit(body,true,o.FacingYaw or (if string.sub(id,1,5)=="exp1_" or string.sub(id,1,5)=="exp2_" then -90 else 180),id,o.Size,o.Rarity)
        local center,bounds=bodyBounds(body)
        state.boundsCenter,state.boundsSize=center.Position,bounds
        -- (phase 23) the face, kept on screen when a giant overflows the frame (an eye attachment, else the nose end)
        local eye=body:FindFirstChild("EyeFocus",true) or body:FindFirstChild("RevealEye",true)
        if eye and eye:IsA("Attachment") then state.face=eye.WorldPosition end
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
    -- (phase 21) the set and backdrop for this catch's own camera path (never breaks the shot)
    -- (phase 23) the reveal size grows strongly with the visual length (Dressing.cover), plus a presentation-only
    -- bonus for rare / big / mutated copies; the face stays on screen
    local mutation=type(o.Trait)=="string" and string.match(o.Trait,"(%a+)%s*$") or nil
    state.geo={boundsCenter=state.boundsCenter,boundsSize=state.boundsSize,occupancy=Sizing.occupancy(state.span),fit=CameraFit.distance,
        span=state.span,bonus=Dressing.sizeBonus(o.Rarity,o.Size,mutation),
        -- (phase 24) for OceanReveal.RevealScale (rarity-driven reveal size), read by Dressing.revealCover
        scaleInfo={tier=TIERS[o.Rarity] or 1,tierName=o.Rarity,size=o.Size,mutation=if mutation and MUTATIONS[mutation] then mutation else nil,span=state.span},
        head=state.face or (state.boundsCenter+V(state.boundsSize.X*.4,state.boundsSize.Y*.12,0))}
    state.reduced=o.ReduceMotion==true
    state.uid=o.Uid
    prepareSet(state,aspectNow())
    local shade=Instance.new("Highlight")
    shade.FillColor=color(palette.ink)
    shade.DepthMode=Enum.HighlightDepthMode.Occluded
    shade.OutlineColor=state.tint
    shade.OutlineTransparency=1
    shade.Adornee=puppet
    shade.Parent=puppet
    state.shade=shade
    -- (phase 22) the size cues of this catch (never breaks the cast)
    if Cues then
        local ok,cue=pcall(Cues.create,state,o,ORIGIN)
        if ok then state.cues=cue else warn("[OceanReveal] Cues",cue) end
    end
    -- (phase 23) the reveal's rarity / mutation colour (never breaks the cast)
    if Glory then
        local ok,glory=pcall(Glory.create,state,o,ORIGIN,Dressing.tier())
        if ok then state.glory=glory else warn("[OceanReveal] Glory",glory) end
    end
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
    local state={perspective=Perspectives.choose(o.Uid,o.Perspective)}
    local ok,reason=pcall(loadCast,state,o)
    if not ok then
        if state.world then state.world:Destroy() end
        error(reason,0)
    end
    return state
end
-- (phase 27b) the authored set's flat water wall (Habitat's "Water horizon", z -118) gives way to the swim-up set
-- and its camera-following water while that set shows; it is back from the cut on (and on clear)
local function habitatWall(state,on)
    local sky=state.habitat and state.habitat.sky
    if not sky then return end
    pcall(function()
        sky.LocalTransparencyModifier=if on then 0 else 1
        local g=sky:FindFirstChildOfClass("SurfaceGui")
        if g then g.Enabled=on end
    end)
end
function S.mount(state)
    chain.Parent=state.world
    state.world.Parent=workspace
    -- (phase 21) a prepared cast planned for another screen shape (rotated phone, resized window) re-plans
    local aspect=aspectNow()
    if state.geo and (not state.planAspect or math.abs(aspect/state.planAspect-1)>.03) then prepareSet(state,aspect) end
    if state.preDress then
        local shown,err=pcall(Dressing.show,state.preDress,state.world)
        if not shown then warn("[OceanReveal] Backdrop",err) else habitatWall(state,false) end
    end
    Effects.clear=0
end
function S.clear(state)
    if state.cues then pcall(Cues.clear,state.cues) state.cues=nil end
    if state.glory then pcall(Glory.clear,state.glory) state.glory=nil end
    if state.shell then pcall(Shell.release,state.shell) state.shell=nil end
    if state.motion then pcall(function() state.motion:destroy() end) state.motion=nil end
    if chain then chain.Parent=nil end
    if state.preDress then pcall(Dressing.release,state.preDress) state.preDress=nil end
    if state.dress then pcall(Dressing.release,state.dress) state.dress=nil end
    habitatWall(state,true)
    Effects.clear=0
    Habitat.release(state.habitat)
    state.world:Destroy()
end
function S.draw(state,cam,t,f,reduced)
    -- (phase 21) At the blink cut (or the first frame after a skip) the set grows with the shot and the backdrop
    -- appears; during the pullback only the pieces in the way fade (the POV pack's sightline fade, targeted).
    if not state.swapped and t>=5.36 then
        state.swapped=true
        if state.preDress then pcall(Dressing.release,state.preDress) state.preDress=nil end
        habitatWall(state,true)
        local plan=state.setPlan
        if plan and state.dress then
            local ok,err=pcall(Habitat.fit,state.habitat,plan.g,plan.codes)
            if not ok then warn("[OceanReveal] Backdrop",err) end
            if state.dress then
                local shown,err2=pcall(Dressing.show,state.dress,state.world)
                if not shown then warn("[OceanReveal] Backdrop",err2) end
            end
            if state.shell then
                -- the water box stays: Dressing put it 1.3 R out, behind the shell, as a backstop in its colours
                pcall(function() state.shell.Parent=state.world end)
            end
        end
    end
    if t>=5.36 then pcall(Habitat.fade,state.habitat,Motion.ease(5.40,6.80,t)) end
    Habitat.draw(state.habitat,t,reduced,state.low)
    if state.dress and state.swapped and not reduced then
        local ok,err=pcall(Dressing.draw,state.dress,t)
        if not ok then warn("[OceanReveal] Backdrop",err) state.dress.limit=0 end
    elseif state.preDress and not reduced then
        local ok,err=pcall(Dressing.draw,state.preDress,t)
        if not ok then warn("[OceanReveal] Backdrop",err) state.preDress.limit=0 end
    end
    -- (phase 22) size cues: nibbles, shadow, silhouette, plants, chain creak, muffle (Cues.step returns the sample)
    local cue
    if state.cues then
        local ok,res=pcall(Cues.step,state.cues,cam,t,f,reduced)
        if ok then cue=res else warn("[OceanReveal] Cues",res) pcall(Cues.clear,state.cues) state.cues=nil end
    end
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
        if state.glory then
            local ok,err=pcall(Glory.step,state.glory,t,f,reduced)
            if not ok then warn("[OceanReveal] Glory",err) pcall(Glory.clear,state.glory) state.glory=nil end
        end
    end
    local food=if cue then C(f.bx+cue.bx,f.by+cue.by,f.bz+cue.bz)*R(-.04+cue.rx,f.spin+cue.ry,f.tilt+cue.rz) else C(f.bx,f.by,f.bz)*R(-.04,f.spin,f.tilt)
    if f.food then
        state.bait:PivotTo(ORIGIN*food)
    elseif not state.gone then
        state.gone=true
        state.bait:PivotTo(ORIGIN*C(0,-310,0))
    end
    if f.chain then
        local top=food*C(.09,state.hookY,0)
        chain:PivotTo(ORIGIN*C(0,f.chainUp,0)*C(top.Position)*R(0,if cue then cue.twist else 0,-.074*f.bx+(if cue then .35*cue.swing else 0))*pivot:Inverse())
    elseif not state.locked then
        state.locked=true
        chain:PivotTo(ORIGIN*C(0,170,0))
    end
    if not reduced then
        hook.Brightness=(1.23+2.74*f.glow+.42*f.show)*(if cue then cue.lamp else 1)
        hook.Color=if f.show>0 then state.glint else state.tint
    elseif cue then
        hook.Brightness=1.23*cue.lamp
    end
    -- (POV pack + phase 21) the camera-space bounds fit for all three perspectives, shared with the backdrop
    -- planner (Dressing.view) so the set is planned on exactly this path
    local viewport=cam.ViewportSize
    local aspect=math.max(viewport.X,1)/math.max(viewport.Y,1)
    if state.geo then widen(state,aspect) end
    local eye,focus,fov,_,distance=Dressing.view(state.geo or {boundsCenter=V(),boundsSize=V(1,1,1),occupancy=.5,fit=CameraFit.distance},t,f,aspect,Motion.ease)
    if f.fish then
        -- where the creature sits on screen, so the overlay's light rays start outside it
        Effects.clear=(state.boundsSize.Magnitude*.5)/(distance*math.tan(math.rad(fov)*.5))*.5*viewport.Y/math.max(1,math.min(viewport.X,viewport.Y))
    end
    cam.CFrame=ORIGIN*CFrame.lookAt(eye,focus)*R(f.pitch,f.yaw,f.roll)
    cam.Focus=ORIGIN*C(focus)
    cam.FieldOfView=fov
    -- (phase 27) Play drops far geometry: the water box walls follow the camera (never past Dressing.SAFE)
    local backdrop=if state.swapped then state.dress else state.preDress
    if backdrop then
        local ok,err=pcall(Dressing.follow,backdrop,cam.CFrame.Position)
        if not ok and not state.followWarned then state.followWarned=true warn("[OceanReveal] Backdrop",err) end
    end
end
-- Lift For Sea Monsters: offscreen checks (no world, no camera): the creature fitting of a cast
S._fit=fit
S._bodyBounds=bodyBounds
S._copyOf=copyOf
S._prepareSet=function(state,aspect) prepareSet(state,aspect) end
return S
