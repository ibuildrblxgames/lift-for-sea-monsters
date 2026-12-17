-- First Bite / client presentation. Import the whole FirstBite.rbxmx ModuleScript.
-- Never rolls, grants a fish, consumes bait or changes the player's main camera.
local Run = game:GetService("RunService")
local Players = game:GetService("Players")
local Input = game:GetService("UserInputService")
local Http = game:GetService("HttpService")
local SoundService = game:GetService("SoundService")
local FirstBite = {}
local function child(at,name)
    return assert(at:WaitForChild(name,10),"Missing FirstBite child "..name)
end
local stage = child(script,"Stage")
local Fx = require(child(script,"Fx"))
local reel = child(script,"Reel")
local meta = Http:JSONDecode(child(reel,"Index").Value)
local frames, player, active = {}, Players.LocalPlayer, nil
local ink = Color3.fromHex("071536")
local sea = Color3.fromHex("0276AC")
local glint = Color3.fromHex("84FAFF")
local jewel = Color3.fromHex("29DBFA")
local turquoise = Color3.fromHex("087DA3")
local sampleName = "Gilded Tide Dragon"
local function add(kind,parent,fields)
    local obj=Instance.new(kind)
    for k,v in pairs(fields) do obj[k]=v end
    obj.Parent=parent
    return obj
end

local function cframe(v)
    return CFrame.new(table.unpack(v,1,12))
end
-- Decode once, ahead of the first shot. Matrices are local, rigid, Y up.
function FirstBite.Preload()
    if #frames>0 then return end
    local built={}
    for k=1,meta.chunks do
        local pack=Http:JSONDecode(child(reel,tostring(k)).Value)
        for _,frame in ipairs(pack) do
            frame.camera=cframe(frame.camera)
            for j,v in ipairs(frame.poses) do
                frame.poses[j]={cframe(v),v[13]}
            end
            table.insert(built,frame)
        end
    end
    assert(#built==meta.count,"Incomplete FirstBite animation")
    -- Wait for the editable stage to finish replicating before cloning it.
    local deadline=os.clock()+12
    while #stage:GetDescendants()<meta.instances and os.clock()<deadline do task.wait(.1) end
    assert(#stage:GetDescendants()>=meta.instances,"Incomplete FirstBite stage")
    frames=built
end

local function inventory(model,isFish)
    local parts={}
    for _,p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") then
            p.Anchored=true
            p.CanCollide=false
            p.CanTouch=false
            p.CanQuery=false
            local dark,late=ink,nil
            if isFish then
                if p.Name=="Catchlight" then
                    dark=glint
                elseif p.Color.G>p.Color.R*1.45 and p.Color.B>.4 then
                    dark=ink:Lerp(p.Color,.055)
                    late=p.Material==Enum.Material.Neon and jewel or turquoise
                elseif p.Material==Enum.Material.Neon then
                    dark=ink:Lerp(p.Color,.06)
                    late=ink:Lerp(p.Color,.36)
                end
            end
            table.insert(parts,{p,p.Transparency,p.Color,p.Material,dark,late})
        end
    end
    assert(#parts>0,"Animation group has no parts")
    return {model=model,parts=parts,fish=isFish}
end

local function scene(options,world)
    local copy=stage:Clone()
    copy.Parent=world
    -- Give distant scenery an underwater cast without changing the workspace.
    for _,key in ipairs({"Palace","Reef"}) do
        local layer=copy:FindFirstChild(key)
        if layer then
            for _,p in ipairs(layer:GetDescendants()) do
                if p:IsA("BasePart") then
                    local tint=math.clamp(.23-p.Position.Z*.011,.16,.70)
                    if p.Material==Enum.Material.Neon then tint*=.45 end
                    p.Color=p.Color:Lerp(sea,tint)
                end
            end
        end
    end
    local tracks={}
    local function cloneRig(src)
        local rig=assert(src:Clone(),"Display rig cannot be cloned")
        for _,x in ipairs(rig:GetDescendants()) do
            if x:IsA("LuaSourceContainer") or x:IsA("Sound") or x:IsA("LayerCollector")
                or x:IsA("ProximityPrompt") or x:IsA("ClickDetector") then x:Destroy() end
        end
        rig:PivotTo(CFrame.identity)
        rig.Parent=copy
        return rig
    end
    for j,key in ipairs(meta.groups) do
        local group=assert(copy:FindFirstChild(key),"Missing stage model "..key)
        if j<=6 and options.Model then
            group:Destroy()
            if j==1 then
                -- Prepared custom display rigs have their pivot at the mouth and +X forward.
                tracks[j]=inventory(cloneRig(options.Model),true)
            end
        elseif key=="Bait" and options.BaitModel then
            group:Destroy()
            tracks[j]=inventory(cloneRig(options.BaitModel),false)
        else
            group.WorldPivot=CFrame.identity
            tracks[j]=inventory(group,j<=6)
        end
    end
    return tracks
end

local function fade(track,opacity,light,shine)
    if track.opacity==opacity and track.light==light and track.shine==shine then return end
    for _,v in ipairs(track.parts) do
        local part=v[1]
        if track.opacity~=opacity then part.Transparency=1-(1-v[2])*opacity end
        if track.fish and (track.light~=light or (v[6] and track.shine~=shine)) then
            local base=v[6] and v[5]:Lerp(v[6],shine) or v[5]
            part.Color=base:Lerp(v[3],light)
            if not track.light or (track.light>.7)~=(light>.7) then
                part.Material=light>.7 and v[4] or Enum.Material.SmoothPlastic
            end
        end
    end
    track.light,track.opacity,track.shine=light,opacity,shine
end

local function pose(s,t)
    local index=math.clamp(t*meta.fps,0,#frames-1)
    local lo=math.floor(index)
    local a,b,f=frames[lo+1],frames[math.min(#frames,lo+2)],index-lo
    s.camera.CFrame=a.camera:Lerp(b.camera,f)
    s.camera.FieldOfView=a.fov+(b.fov-a.fov)*f
    local light=a.light+(b.light-a.light)*f
    local k=math.clamp((t-5.12)/.82,0,1)
    local shine=k*k*(3-2*k)
    for j,track in pairs(s.tracks) do
        local p,q=a.poses[j],b.poses[j]
        local opacity=p[2]+(q[2]-p[2])*f
        if opacity>0 then track.model:PivotTo(p[1]:Lerp(q[1],f)) end
        fade(track,opacity,track.fish and light or 1,track.fish and shine or 0)
    end
    s.fx:Update(t,s.camera,CFrame.identity)
    s.skip.Visible=t<8.28
end

local function attempt(fn)
    local ok,err=pcall(fn)
    if not ok then warn("FirstBite cleanup",err) end
end

local function finish(s,reason)
    if s.closed then return end
    s.closed=true
    if s==active then active=nil end
    for _,connection in ipairs(s.connections) do connection:Disconnect() end
    if s.audio then attempt(function() s.audio:Destroy() end) end
    if s.fx then attempt(function() s.fx:Destroy() end) end
    if s.root then attempt(function() s.root:Destroy() end) end
    if s.done then task.defer(s.done,reason) end
end

local function draw(s)
    local ok,err=pcall(pose,s,s.t)
    if not ok then
        warn("FirstBite playback",err)
        finish(s,"error")
    end
end

local function connect(s,signal,fn)
    table.insert(s.connections,signal:Connect(fn))
end

local function trackAudio(s,id,volume)
    if id==nil or id==0 or id=="" then return end
    local digits=tostring(id):match("^rbxassetid://(%d+)$") or tostring(id):match("^(%d+)$")
    assert(digits,"Expected a numeric audio asset ID")
    local sound=add("Sound",SoundService,{Name="FirstBiteMix",SoundId="rbxassetid://"..digits,
        Volume=math.clamp(volume or .72,0,1),Looped=false})
    s.audio=sound
    local function start()
        if s.closed or s.t>=meta.duration then return end
        sound.TimePosition=s.t
        sound:Play()
    end
    if sound.IsLoaded then start() else connect(s,sound.Loaded,start) end
end

local function open(s,o,gui)
    local screen=add("ScreenGui",gui,{Name="FirstBiteStage",DisplayOrder=48,IgnoreGuiInset=true,
        ResetOnSpawn=false,ZIndexBehavior=Enum.ZIndexBehavior.Sibling})
    s.root=screen
    screen.ScreenInsets=Enum.ScreenInsets.None
    local function fit(kind,name,z,tint)
        local layer=add(kind,screen,{Name=name,ZIndex=z,Size=UDim2.fromScale(1,1),
            Position=UDim2.fromScale(.5,.5),AnchorPoint=Vector2.new(.5,.5),
            BorderSizePixel=0,BackgroundColor3=Color3.fromHex(tint),ClipsDescendants=true})
        if z>0 then add("UIAspectRatioConstraint",layer,{AspectRatio=16/9}) end
        return layer
    end
    fit("Frame","Matte",0,"030D20")
    local backdrop=fit("Frame","Backdrop",1,"FFFFFF")
    backdrop.Active=true
    add("UIGradient",backdrop,{Rotation=90,Color=ColorSequence.new({
        ColorSequenceKeypoint.new(0,Color3.fromHex("91FFE1")),
        ColorSequenceKeypoint.new(.31,Color3.fromHex("11C9C9")),
        ColorSequenceKeypoint.new(.74,Color3.fromHex("03658D")),
        ColorSequenceKeypoint.new(1,Color3.fromHex("06204F"))
    })})
    local view=fit("ViewportFrame","Lens",2,"FFFFFF")
    view.BackgroundTransparency=1
    view.Ambient=Color3.fromHex("B6C6E2")
    view.LightColor=Color3.fromHex("FFF0D9")
    view.LightDirection=Vector3.new(-.36,-.67,-.74)
    local camera=add("Camera",view,{Name="FirstBiteCamera"})
    s.camera=camera
    view.CurrentCamera=camera
    local world=add("WorldModel",view,{Name="Atlantis"})
    s.tracks=scene(o,world)
    -- Use a sibling plane for interface elements. Keep 3D and HUD clipping independent.
    local overlay=fit("Frame","Interface",3,"FFFFFF")
    overlay.BackgroundTransparency=1
    o.View,o.World,o.Camera=overlay,world,camera
    s.fx=Fx.new(gui,o)
    local skip=add("TextButton",overlay,{Name="Skip",Text="Skip  ›",AnchorPoint=Vector2.new(1,1),
        Position=UDim2.fromScale(.958,.94),Size=UDim2.fromScale(.115,.067),ZIndex=120,
        AutoButtonColor=true,BackgroundColor3=ink,TextColor3=Color3.fromHex("FFFFFF"),
        TextScaled=true,BackgroundTransparency=.28,Font=Enum.Font.GothamBold,BorderSizePixel=0})
    add("UICorner",skip,{CornerRadius=UDim.new(.5,0)})
    add("UITextSizeConstraint",skip,{MinTextSize=10,MaxTextSize=21})
    add("UISizeConstraint",skip,{MinSize=Vector2.new(70,32),MaxSize=Vector2.new(138,48)})
    s.skip=skip
    connect(s,skip.Activated,function() s:Skip() end)
    connect(s,Input.InputBegan,function(input,handled)
        if handled or Input:GetFocusedTextBox() then return end
        if input.KeyCode==Enum.KeyCode.Space or input.KeyCode==Enum.KeyCode.ButtonA then s:Skip() end
    end)
    connect(s,player.CharacterRemoving,function() finish(s,"cancelled") end)
    connect(s,script.Destroying,function() finish(s,"cancelled") end)
    connect(s,screen.Destroying,function()
        s.root=nil
        finish(s,"cancelled")
    end)
    draw(s)
    if s.closed then return end
    trackAudio(s,o.SoundId,o.Volume)
    connect(s,Run.RenderStepped,function(dt)
        if s.closed then return end
        s.t=math.min(s.t+dt,meta.duration)
        draw(s)
        if s.t>=meta.duration then finish(s,s.skipped and "skipped" or "complete") end
    end)
end

function FirstBite.Play(options)
    assert(Run:IsClient(),"Call FirstBite from a LocalScript")
    local o=table.clone(options or {})
    assert(type(o.Name)=="string" and #o.Name>0,"Supply the confirmed catch name")
    assert(type(o.Rarity)=="string" and type(o.Income)=="string","Supply confirmed rarity and formatted income")
    if o.Model then
        assert(o.Model:IsA("Model") and o.Model.Archivable,"Use an archivable fish Model")
    else
        assert(o.Name==sampleName,"Supply a matching fish Model for this catch")
    end
    if o.BaitModel then
        assert(o.BaitModel:IsA("Model") and o.BaitModel.Archivable,"Use an archivable bait Model")
    end
    o.IsNew=o.IsNew==true
    assert(not o.OnFinished or type(o.OnFinished)=="function","OnFinished must be a function")
    local s={t=0,connections={},done=o.OnFinished}
    function s:Cancel() finish(self,"cancelled") end
    function s:Skip()
        if self.closed or self.t>=8.28 then return end
        self.t,self.skipped=8.28,true
        if self.audio and self.audio.IsLoaded then self.audio.TimePosition=self.t end
        if self.fx and self.skip then draw(self) end
    end
    if active then finish(active,"replaced") end
    active=s
    local ok,err=pcall(function()
        FirstBite.Preload()
        local gui=child(player,"PlayerGui")
        if not s.closed then open(s,o,gui) end
    end)
    if not ok then
        finish(s,"error")
        warn("FirstBite setup",err)
    end
    return s
end

function FirstBite.Demo(options)
    local o=table.clone(options or {})
    o.Name,o.Rarity,o.Income,o.IsNew,o.Model=sampleName,"Legendary","$5Oc/s",true,nil
    return FirstBite.Play(o)
end

return FirstBite
