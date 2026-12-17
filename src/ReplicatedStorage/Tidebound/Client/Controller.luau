-- One controller per local player. It never grants fish, cash or odds.
local Players = game:GetService("Players")
local Input = game:GetService("UserInputService")
local Gui = game:GetService("GuiService")
local Tween = game:GetService("TweenService")
local Art = require(script.Parent.Parent.Shared.Art)
local Audio = require(script.Parent.Audio)
local Dive = require(script.Parent.Dive)
local Lab = require(script.Parent.Lab)
local Controller = {}
Controller.__index = Controller

local function request(remote,action,payload)
    -- A disconnected client must not stay behind a modal forever. A timeout does not
    -- mean a server operation failed. Refresh the bag to reconcile a lost Fuse reply.
    local waiting = coroutine.running()
    local resolved=false
    local function complete(value)
        if resolved then return end
        resolved=true
        task.spawn(waiting,value)
    end
    task.defer(function()
        local ok,result=pcall(remote.InvokeServer,remote,action,payload or {})
        if ok and type(result)=="table" and type(result.ok)=="boolean" then
            complete(result)
        else
            complete({ok=false,error="Connection lost. Refresh and try again."})
        end
    end)
    task.delay(6,function()
        complete({ok=false,error="No reply yet. Refresh to check your tank."})
    end)
    return coroutine.yield()
end

local function object(class,parent,props)
    local x=Instance.new(class)
    for k,v in pairs(props) do x[k]=v end
    x.Parent=parent
    return x
end
local function round(parent,pixels)
    object("UICorner",parent,{CornerRadius=UDim.new(0,pixels)})
end
local rgb=Color3.fromHex
local px=UDim2.fromOffset
local function word(parent,s,x,y,w,h,font,color,button)
    local t=object(if button then "TextButton" else "TextLabel",parent,{
        Position=px(x,y),Size=px(w,h),Text=s,TextColor3=rgb(color),TextSize=font,
        BackgroundTransparency=if button then 0 else 1,BorderSizePixel=0,
        Font=if button or font>24 then Enum.Font.GothamBlack else Enum.Font.GothamBold,
        TextWrapped=true,
    })
    if button then t.BackgroundColor3=rgb(button) round(t,13) end
    return t
end

local function invitation(ctx,offer,selectAnswer)
    local shade=object("Frame",ctx.parent,{Name="BaitRunInvite",Size=UDim2.fromScale(1,1),
        Active=true,BackgroundColor3=rgb("020B20"),BorderSizePixel=0,BackgroundTransparency=.27})
    local panel=object("Frame",shade,{Size=px(410,286),AnchorPoint=Vector2.new(.5,.5),
        Position=UDim2.fromScale(.5,.5),BackgroundColor3=rgb("09213B"),BorderSizePixel=0})
    round(panel,24)
    object("UIStroke",panel,{Color=rgb("279DB7"),Thickness=2})
    local scale=object("UIScale",panel,{Scale=1})
    local function resize()
        scale.Scale=math.clamp(math.min((shade.AbsoluteSize.X-24)/410,(shade.AbsoluteSize.Y-18)/286),.1,1.16)
    end
    shade:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    resize()
    word(panel,"BONUS DIVE    /    CATCH SECURED",12,17,386,25,14,"68EBE6")
    word(panel,"Bait Run",12,41,386,49,43,"FFFFFF")
    word(panel,"Dodge 3 of 4 waves, then reel in the green.",20,94,370,45,17,"D5E6F7")
    word(panel,"+"..ctx.cash(offer.bonus).."   BONUS",12,143,386,30,21,"FFD860")
    local no=word(panel,"Skip",22,195,116,57,18,"DBE9FA","1D3C5C")
    local yes=word(panel,"Dive in",149,195,239,57,21,"08273A","BDFB64")
    local rail=object("Frame",panel,{Position=px(23,265),Size=px(364,4),BackgroundColor3=rgb("244663"),BorderSizePixel=0})
    local fill=object("Frame",rail,{Size=UDim2.fromScale(1,1),BackgroundColor3=rgb("53E7DC"),BorderSizePixel=0})
    local duration=math.max(.1,math.min(7,offer.expiresAt-workspace:GetServerTimeNow()))
    Tween:Create(fill,TweenInfo.new(duration,Enum.EasingStyle.Linear),{Size=UDim2.fromScale(0,1)}):Play()
    local closed,key=false,nil
    local previous=Gui.SelectedObject
    if Input:GetLastInputType().Name:find("Gamepad") then Gui.SelectedObject=yes end
    local function close()
        if closed then return false end
        closed=true
        if key then key:Disconnect() end
        if Gui.SelectedObject==yes or Gui.SelectedObject==no then
            Gui.SelectedObject=if previous and previous.Parent then previous else nil
        end
        shade:Destroy()
        return true
    end
    local function choose(enter)
        if close() then ctx.sound("Tap") selectAnswer(enter) end
    end
    yes.Activated:Connect(function() choose(true) end)
    no.Activated:Connect(function() choose(false) end)
    key=Input.InputBegan:Connect(function(i,used)
        if used or Input:GetFocusedTextBox() then return end
        if i.KeyCode==Enum.KeyCode.Return then choose(true)
        elseif i.KeyCode==Enum.KeyCode.Backspace or i.KeyCode==Enum.KeyCode.ButtonB then choose(false) end
    end)
    task.delay(duration,function() choose(false) end)
    return close
end

function Controller.new(options)
    local self=setmetatable({dead=false,session=nil,stations={}}, Controller)
    self.gui=object("ScreenGui",options.parent or Players.LocalPlayer:WaitForChild("PlayerGui"),{
        Name="Tidebound",DisplayOrder=options.displayOrder or 96,ResetOnSpawn=false,
        ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets,ZIndexBehavior=Enum.ZIndexBehavior.Sibling,
    })
    local play,stop=Audio.new(options.audioIds)
    self.releaseAudio=stop
    local remote=assert(options.remote,"Missing Action RemoteFunction")
    local reduced=options.reduced==true
    self.ctx={parent=self.gui,fish=options.fish,bait=options.bait,
        cash=options.cash,sound=play,reduced=reduced,
        rpc=function(name,body) return request(remote,name,body) end,
        aura=function(model,rank) return Art.aura(model,rank,self.ctx.reduced) end}
    self.canOpen=options.canOpen
    self.onModal=options.onModal
    return self
end

function Controller:busy()
    return self.dead or self.session~=nil
end

function Controller:_begin(done)
    local s={}
    self.session=s
    if self.onModal then pcall(self.onModal,true) end
    s.finish=function(result)
        if self.session~=s then return end
        self.session=nil
        self.activeUid=nil
        self.gui:ClearAllChildren() -- graceful fallback if a preview failed before returning its disposer
        if self.onModal then pcall(self.onModal,false) end
        if done then task.defer(done,result) end
    end
    return s
end

function Controller:offer(offer,done)
    if self:busy() or not offer or offer.expiresAt<=workspace:GetServerTimeNow() then
        if done then task.defer(done,{ok=false,skipped=true}) end
        return false
    end
    local s=self:_begin(done)
    self.activeUid=offer.uid
    local function choose(enter)
        if self.session~=s then return end
        if not enter then
            task.spawn(self.ctx.rpc,"Skip",{uid=offer.uid})
            s.finish({ok=true,skipped=true})
            return
        end
        local reply=self.ctx.rpc("Start",{uid=offer.uid})
        if self.session~=s then return end
        if not reply.ok then s.finish(reply) return end
        local ok,release=pcall(Dive.play,self.ctx,reply,s.finish)
        if ok then s.release=release else
            warn("Bait Run:",release)
            task.spawn(self.ctx.rpc,"Skip",{uid=offer.uid})
            s.finish({ok=false,skipped=true})
        end
    end
    s.release=invitation(self.ctx,offer,choose)
    return true
end

function Controller:resume(done)
    if self:busy() then return false end
    local v=self.ctx.rpc("Pending",{})
    if v.ok and v.offer and not self:busy() and self.canOpen() then return self:offer(v.offer,done) end
    return false
end

function Controller:openLab(done)
    if self:busy() or not self.canOpen(true) then return false end
    local s=self:_begin(done)
    local ok,release=pcall(Lab.open,self.ctx,s.finish)
    if ok then s.release=release else warn("Fusion Lab:",release) s.finish() end
    return ok
end

function Controller:setReducedMotion(on)
    if self.ctx.reduced == on then return end
    self.ctx.reduced = on
    for station,detach in pairs(table.clone(self.stations)) do
        detach()
        if station:IsDescendantOf(workspace) then self:attach(station) end
    end
end

-- Call when an atomic station streams in. Removal tears down only its local effects.
function Controller:attach(model)
    if self.dead or self.stations[model] then return end
    local prompt=assert(model:FindFirstChild("TideboundOpen",true),"Missing TideboundOpen")
    local stop=Art.animateLab(model,self.ctx.reduced)
    local quiet=self.ctx.sound("LabLoop",prompt.Parent)
    local link=prompt.Triggered:Connect(function(who)
        if not who or who==Players.LocalPlayer then self:openLab() end
    end)
    local ancestry
    local function detach()
        if not self.stations[model] then return end
        self.stations[model]=nil
        link:Disconnect()
        ancestry:Disconnect()
        if stop then stop() end
        if type(quiet)=="function" then quiet() end
    end
    self.stations[model]=detach
    ancestry=model.AncestryChanged:Connect(function()
        if not model:IsDescendantOf(workspace) then detach() end
    end)
    return detach
end

function Controller:cancel()
    local s=self.session
    if s then
        if s.release then pcall(s.release) end
        s.finish({ok=false,cancelled=true})
    end
end

function Controller:destroy()
    if self.dead then return end
    self.dead=true
    self:cancel()
    for _,release in pairs(table.clone(self.stations)) do release() end
    self.releaseAudio()
    self.gui:Destroy()
end
return table.freeze(Controller)
