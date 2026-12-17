-- OceanReveal. Require this exact ModuleScript from ONE LocalScript. Never awards a catch.
local Run=game:GetService("RunService")
local Players=game:GetService("Players")
local SoundService=game:GetService("SoundService")
local Content=game:GetService("ContentProvider")
local M=require(script:WaitForChild("Motion"))
local Directory=require(script:WaitForChild("Directory"))
local Biome=require(script:WaitForChild("Biome"))
local Stage=require(script:WaitForChild("Stage"))
local Effects=require(script:WaitForChild("Effects"))
local API={Biome=Biome,Landing=require(script:WaitForChild("Landing")),Directory=Directory,Duration=M.duration}
local key="OceanReveal/"..game:GetService("HttpService"):GenerateGUID(false)
local active,ready,loading,fx,audio,prepared
local function sound(id,volume)
    if type(id)~="number" or id<1 or id%1~=0 then return end
    if audio then audio:Destroy() end
    local clip=Instance.new("Sound")
    clip.Name="OceanRise"
    clip.SoundId="rbxassetid://"..tostring(id)
    clip.Volume=math.clamp(volume or .55,0,1)
    clip.Looped=false
    clip.Parent=SoundService
    audio=clip
    task.spawn(function() pcall(function() Content:PreloadAsync({clip}) end) end)
end
function API.Preload(settings)
    assert(Run:IsClient(),"OceanReveal is client only")
    if ready then return end
    if loading then
        local deadline=os.clock()+30
        repeat task.wait() until not loading or os.clock()>deadline
        assert(ready,"OceanReveal is not ready")
        return
    end
    loading=true
    local ok,err=pcall(function()
        local p=assert(Players.LocalPlayer)
        Stage.preload()
        fx=Effects.new(p:WaitForChild("PlayerGui",10))
        if settings then sound(settings.SoundId,settings.Volume) end
    end)
    loading=false
    if not ok then
        if fx then fx.gui:Destroy() fx=nil end
        Stage.unload()
        error(err,0)
    end
    ready=true
end
-- Optional. Prepare AFTER the server confirms this specimen, while the dive is still playing.
-- No world or camera ownership here. The next matching Play consumes this one-slot cache.
function API.Discard(uid)
    if prepared and (not uid or prepared.o.Uid==uid) then
        prepared.cast.world:Destroy()
        prepared=nil
    end
end
function API.Prepare(options)
    if not ready or active or not options.Uid then return false end
    API.Discard()
    local ok,cast=pcall(Stage.cast,options)
    if not ok then warn("[OceanReveal] Preparing fish",cast) return false end
    prepared={cast=cast,o=table.clone(options)}
    return true
end
local function take(o)
    local zone=Biome.resolve(o)
    local p=prepared and prepared.o
    if p and prepared.cast.zone==zone and p.LowFX==o.LowFX and p.Uid==o.Uid and p.Id==o.Id and p.BaitId==o.BaitId and p.Model==o.Model
        and p.Perspective==o.Perspective and p.Size==o.Size and p.Rarity==o.Rarity and p.BaitModel==o.BaitModel and p.FacingYaw==o.FacingYaw and p.BaitYaw==o.BaitYaw then
        local cast=prepared.cast
        prepared=nil
        return cast
    end
    API.Discard()
    return Stage.cast(o)
end
local function safe(fn,...)
    local ok,err=pcall(fn,...)
    if not ok then warn("[OceanReveal]",err) end
end
local function finish(s,reason)
    if s.closed then return end
    s.closed=true
    if s.bound then Run:UnbindFromRenderStep(key) end
    for _,link in ipairs(s.links) do link:Disconnect() end
    if fx then safe(function() fx.gui.Enabled=false end) end
    if audio then safe(function() audio:Stop() end) end
    if s.cast then safe(Stage.clear,s.cast) end
    local camera=s.camera
    if camera and camera==workspace.CurrentCamera and camera.Parent and s.acquired then
        safe(function()
            camera.FieldOfViewMode=s.fmode
            camera.FieldOfView=s.fov
            camera.CFrame=s.cf
            camera.Focus=s.focus
            if s.subject and s.subject.Parent then camera.CameraSubject=s.subject end
            camera.CameraType=s.kind
        end)
    end
    if active==s then active=nil end
    if s.done then safe(s.done,reason) end
end
local function draw(s,t)
    local camera=s.camera
    local size=camera.ViewportSize
    local frame=M.sample(t,math.max(size.X,1)/math.max(size.Y,1),s.reduced,s.cast.perspective)
    Stage.draw(s.cast,camera,t,frame,s.reduced)
    Effects.frame(fx,t,frame,size,s.reduced,s.low)
end
local function advance(s)
    if s.closed then return end
    if workspace.CurrentCamera~=s.camera or not s.camera.Parent or not fx or not fx.gui.Parent then
        finish(s,"cancelled")
        return
    end
    local now=os.clock()
    if not s.clock then
        s.clock=now
        if audio and audio.IsLoaded then
            safe(function() audio.TimePosition=s.seek audio:Play() end)
        end
    end
    local t=s.seek+now-s.clock
    if t>=M.duration then finish(s,s.skipped and "skipped" or "complete") return end
    s.t=t
    draw(s,t)
end
local function step(s)
    local ok,err=pcall(advance,s)
    if not ok then
        warn("[OceanReveal] Playback",err)
        finish(s,"error")
    end
end
local function show(s,o)
    assert(type(o.Id)=="string" and #o.Id>0,"Supply real fish.Id")
    local item=Directory.fish[o.Id]
    o.Name=o.Name or (item and item.name)
    o.Rarity=o.Rarity or (item and item.rarity)
    for _,k in ipairs({"Name","Rarity","Income","OddsText"}) do
        assert(type(o[k])=="string" and o[k]:find("%S"),"Missing "..k)
    end
    if not ready then API.Preload() end
    if s.closed then return end
    s.cast=take(o)
    if s.closed then Stage.clear(s.cast) return end
    Stage.mount(s.cast)
    local cam=assert(workspace.CurrentCamera,"Missing local camera")
    s.camera,s.cf,s.focus=cam,cam.CFrame,cam.Focus
    s.fmode,s.fov,s.kind,s.subject=cam.FieldOfViewMode,cam.FieldOfView,cam.CameraType,cam.CameraSubject
    s.acquired=true
    cam.CameraType=Enum.CameraType.Scriptable
    cam.FieldOfViewMode=Enum.FieldOfViewMode.Vertical
    Effects.start(fx,o,s.cast.habitat.palette)
    table.insert(s.links,Players.LocalPlayer.CharacterRemoving:Connect(function() finish(s,"cancelled") end))
    table.insert(s.links,workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        if workspace.CurrentCamera~=cam then finish(s,"cancelled") end
    end))
    draw(s,0)
    Run:BindToRenderStep(key,Enum.RenderPriority.Camera.Value+1,function() step(s) end)
    s.bound=true
end
function API.Play(options)
    assert(Run:IsClient() and type(options)=="table","Client options required")
    assert(not active,"Reveal in progress. Serialize catches with Landing.")
    local o=table.clone(options)
    local s={links={},done=o.OnFinished,seek=0,t=0,reduced=o.ReduceMotion==true,low=o.LowFX==true}
    function s:Cancel() finish(self,"cancelled") end
    function s:Skip()
        if self.closed or self.t>=M.hit or self.skipped then return end
        self.skipped=true
        self.seek=M.hit
        if self.clock then self.clock=os.clock() end
        if audio and audio.IsPlaying then safe(function() audio.TimePosition=M.hit end) end
    end
    active=s
    local ok,err=pcall(show,s,o)
    if not ok then API.Discard() warn("[OceanReveal] Setup",err) finish(s,"error") end
    return s
end
function API.Unload()
    API.Discard()
    if active then finish(active,"cancelled") end
    if fx then fx.gui:Destroy() fx=nil end
    if audio then audio:Destroy() audio=nil end
    Stage.unload()
    ready=false
end
script.Destroying:Connect(API.Unload)
return API
