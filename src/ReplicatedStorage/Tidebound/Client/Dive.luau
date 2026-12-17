-- Bait Run. One temporary viewport, no camera changes, no local rewards.
-- Accepted offers carry absolute, synchronized server timestamps.
local Run = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local Actions = game:GetService("ContextActionService")
local Gui = game:GetService("GuiService")

local Dive = {}
local V, C, R = Vector3.new, CFrame.new, CFrame.Angles
local rgb, scale, pixels = Color3.fromHex, UDim2.fromScale, UDim2.fromOffset
local center = Vector2.new(.5, .5)
local navy, white, mint, gold = "071A33", "F1FFFF", "5EECDD", "FFCF4E"
local green, red, foam = "AEF95F", "FF6B65", "B4D7EF"

local function create(kind, name, parent, props)
    local element = Instance.new(kind)
    element.Name = name
    for property, value in pairs(props) do element[property] = value end
    element.Parent = parent
    return element
end

local function frame(name, parent, z, color, alpha)
    return create("Frame", name, parent, {
        Size = scale(1,1), ZIndex = z, BorderSizePixel = 0,
        BackgroundColor3 = rgb(color), BackgroundTransparency = alpha or 0
    })
end

local function round(node, size)
    create("UICorner","Radius",node,{CornerRadius=UDim.new(0,size)})
end

local function stroke(node, color, thickness, alpha)
    return create("UIStroke","Edge",node,{
        Color=rgb(color), Thickness=thickness, Transparency=alpha or 0,
        ApplyStrokeMode=Enum.ApplyStrokeMode.Border
    })
end

local function label(parent, value, color, max, z)
    local t = create("TextLabel","Text",parent,{
        BackgroundTransparency=1, BorderSizePixel=0, Text=value,
        Font=Enum.Font.GothamBold, TextColor3=rgb(color), TextScaled=true,
        ZIndex=z or 15, Size=scale(1,1)
    })
    create("UITextSizeConstraint","Fit",t,{MaxTextSize=max,MinTextSize=6})
    return t
end

local function button(parent, caption, color, textColor)
    local b=create("TextButton",caption,parent,{
        BackgroundColor3=rgb(color),Text="",BorderSizePixel=0,ZIndex=13,
        AutoButtonColor=false,Selectable=false
    })
    round(b,12)
    local t=label(b,caption,textColor,23,14)
    t.Position=scale(.045,.12)
    t.Size=scale(.91,.76)
    return b,t
end

local function circle(parent, name, z, color, weight)
    local ring=frame(name,parent,z,color,1)
    ring.AnchorPoint=center
    round(ring,999)
    return ring,stroke(ring,color,weight)
end

-- All native geometry below uses the same camera-facing XY coordinate plane.
local function solid(parent, name, size, pose, color, shape, lit)
    local part=create(shape=="Wedge" and "WedgePart" or "Part",name,parent,{
        Anchored=true, CanCollide=false, CanTouch=false, CanQuery=false, CastShadow=false,
        Size=size,CFrame=pose,Color=rgb(color),
        Material=lit and Enum.Material.Neon or Enum.Material.SmoothPlastic
    })
    if shape=="Ball" then part.Shape=Enum.PartType.Ball end
    if shape=="Cylinder" then part.Shape=Enum.PartType.Cylinder end
    return part
end

local function model(name, world)
    local group=Instance.new("Model")
    group.Name=name
    group.WorldPivot=CFrame.identity
    group.Parent=world
    return group
end

local function rock(world)
    local m=model("Coral crag",world)
    for i,v in ipairs({{-1,-.24,.26},{.8,-.36,-.34},{-.3,.34,-.22}}) do
        local pose=C(v[1],v[2],0)*R(.22,.4,v[3])
        solid(m,"Basalt",V(1.7,1.8,1.65),pose,({"45456F","5B5D8D","8381AC"})[i])
        solid(m,"Coral",V(1.72,.29,1.76),pose*C(0,.77,0),"FF7361")
        solid(m,"Salt edge",V(1.72,.07,1.76),pose*C(0,.97,0),"FFCA89",nil,true)
    end
    return m
end

local function mine(world)
    local m=model("Pulse mine",world)
    solid(m,"Shell",V(2.53,2.53,2.53),CFrame.identity,"34264D","Ball")
    for k=0,7 do
        local axis=R(0,0,k*math.pi/4)
        solid(m,"Spike",V(.68,.31,.35),axis*C(1.4,0,0),"7F4464","Cylinder")
        solid(m,"Tip",V(.4,.4,.4),axis*C(1.73,0,0),"FF8667","Ball",true)
    end
    solid(m,"Rim",V(.27,1.62,1.62),C(0,0,1)*R(0,math.pi/2,0),"F45C68","Cylinder")
    solid(m,"Core",V(.88,.88,.53),C(0,0,1.24),"FFF092","Ball",true)
    return m
end

local function shark(world)
    local m=model("Reef hunter",world)
    solid(m,"Back",V(3.52,1.74,1.5),CFrame.identity,"536EAA","Ball")
    solid(m,"Belly",V(3.13,1.09,1.38),C(-.1,-.33,.04),"BDE4E8","Ball")
    solid(m,"Fin",V(.54,1.24,1.29),C(.45,.86,0)*R(0,math.pi/2,.2),"345A94","Wedge")
    solid(m,"Tail",V(1.38,1.34,.55),C(1.66,.09,0)*R(0,0,.78),"426BA0")
    solid(m,"Eye",V(.53,.48,.34),C(-.83,.21,.66),"FF7556","Ball",true)
    solid(m,"Pupil",V(.18,.31,.14),C(-.92,.21,.81),navy,"Ball")
    solid(m,"Mouth",V(1.09,.15,.17),C(-.95,-.16,.53)*R(0,-.21,.14),navy)
    for i=0,2 do
        solid(m,"Tooth",V(.18,.29,.2),C(-1.29+i*.28,-.25+i*.03,.53+i*.08)*R(0,0,math.pi),white,"Wedge")
    end
    return m
end

local function lure(world)
    local m=model("Amber lure",world)
    solid(m,"Pearl",V(1.88,1.88,1.88),CFrame.identity,"FF9E31","Ball")
    solid(m,"Band",V(.29,1.97,1.97),R(0,0,math.pi/2),white,"Cylinder")
    solid(m,"Cap",V(.42,.7,.7),C(0,.88,0)*R(0,0,math.pi/2),gold,"Cylinder")
    solid(m,"Glint",V(.41,.41,.24),C(-.37,.43,.76),"FFFBD1","Ball",true)
    return m
end

local function display(world, provider, id, fallback, traits)
    local good,object=false,nil
    if provider and id then good,object=pcall(provider,id,traits) end
    if good and typeof(object)=="Instance" and object:IsA("BasePart") then
        local wrap=model("Specimen",world)
        object.Parent=wrap
        object=wrap
    end
    if not good or typeof(object)~="Instance" or not object:IsA("Model") or not object:FindFirstChildWhichIsA("BasePart",true) then
        object=fallback(world)
    end
    object.Parent=world
    local bbox,size=object:GetBoundingBox()
    local initialScale=object:GetScale()
    local offset=bbox:ToObjectSpace(object:GetPivot())
    local dimension=math.max(size.X,size.Y,size.Z,.01)
    local lastSize=0
    object:PivotTo(C(0,-180,0))
    return function(pose,span)
        local factor=span/dimension
        if math.abs(lastSize-span)>.02 then
            object:ScaleTo(initialScale*factor)
            lastSize=span
        end
        object:PivotTo(pose*C(offset.Position*factor)*offset.Rotation)
    end
end

local function scenery(arena,stage,reduced)
    local water=frame("Water",arena,2,white)
    -- Match each supplied habitat without requiring its full scenery module.
    local palettes={
        {"74FFF0","09B9CD","015793"},
        {"89F1FF","3972CC","50308C"},
        {"97FFAD","0B8964","022D33"},
        {"C198FF","6540BE","240C55"},
        {"333C8F","11184B","07071F"},
        {"44C8B2","11666E","072D40"},
        {"07539D","072365","020B24"},
        {"371634","9E2631","510F25"},
        {"9CFFFE","2388B2","0D326F"},
        {"88FDE1","10ACA8","074562"},
        {"3D076D","751991","110621"},
        {"8B63FF","403DBB","A8298E"},
        {"52DEDA","1B7190","243468"},
        {"ACFFCD","1499A4","26306D"},
        {"AB92FF","5044A4","191D51"},
        {"FFDE73","D47134","712348"},
        {"8374E7","342B82","141E56"},
        {"B8F581","1B9C78","0A394B"},
        {"65E4D3","167188","1E274B"},
        {"323B90","147CAE","202F64"},
        {"EE6996","732061","230F3C"},
        {"B5FFEB","199BA4","0E3860"},
    }
    local p=palettes[stage] or palettes[1]
    create("UIGradient","Depth",water,{
        Rotation=90,Color=ColorSequence.new({
            ColorSequenceKeypoint.new(0,rgb(p[1])),
            ColorSequenceKeypoint.new(.53,rgb(p[2])),
            ColorSequenceKeypoint.new(1,rgb(p[3]))
        })
    })
    for i=1,4 do
        local beam=frame("Shaft",water,2,white,.936)
        beam.AnchorPoint=center
        beam.Position=scale(.22*i-.11,.16)
        beam.Size=scale(i%2==0 and .075 or .036,1.74)
        beam.Rotation=18
    end
    local dots={}
    for i=1,(reduced and 8 or 26) do
        local side=i%4+2
        local bubble=frame("Plankton",water,3,"9DE6F6",.39+i%4*.1)
        bubble.Size=pixels(side,side)
        bubble.Position=scale((i*.618)%1,(i*.347)%1)
        round(bubble,12)
        dots[i]=bubble
    end
    for i=1,2 do
        local guide=frame("Lane divider",arena,4,white,.78)
        guide.Size=UDim2.new(0,1,1,0)
        guide.Position=scale(i/3,0)
    end
    return function(time)
        if reduced then return end
        for i,bubble in ipairs(dots) do
            bubble.Position=scale((i*.618)%1+.012*math.sin(time+i),(i*.347-time*(.088+i%4*.025))%1)
        end
    end
end

local function buildStage(arena,ctx,offer)
    local ambient=scenery(arena,offer.stage or 1,ctx.reduced)
    local view=create("ViewportFrame","Bait and hazards",arena,{
        BackgroundTransparency=1,Size=scale(1,1),ZIndex=6,Ambient=rgb("BFDBEB"),
        LightColor=rgb("FFEBC7"),LightDirection=V(-.55,-.8,-.7)
    })
    local world=create("WorldModel","Dive",view,{})
    local camera=create("Camera","Lure camera",view,{
        FieldOfView=math.deg(2*math.atan(10/34)),CFrame=C(0,0,34)
    })
    view.CurrentCamera=camera
    local moveBait=display(world,ctx.bait,offer.baitId or "plain",lure)
    local moveFish=display(world,ctx.fish,offer.id,shark,offer)
    local cord=solid(world,"Tether",V(.103,4,.103),CFrame.identity,"D5F8FD")
    local links={}
    for i=1,6 do
        links[i]=solid(world,"Link",V(.27,.46,.25),CFrame.identity,"37546C","Ball")
    end
    local builders={Rock=rock,Mine=mine,Shark=shark}
    local hazards={}
    for _,wave in ipairs(offer.waves) do
        local kind=wave.hazard
        if not hazards[kind] then
            local builder=builders[kind] or rock
            hazards[kind]={display(world,nil,nil,builder),display(world,nil,nil,builder)}
        end
    end
    local hidden=C(0,-180,0)
    local active
    return function(time,dt,phase,wave,progress,lane,collision)
        local size=arena.AbsoluteSize
        local width=20*size.X/math.max(1,size.Y)
        local unit=math.min(width/3,7.8)
        local moving=not ctx.reduced
        ambient(time)
        local close=phase~="run"
        local lift=phase=="lift" and progress or 0
        local escape=phase=="escape" and progress or 0
        local xpos=(close and -.135 or (lane-2)/3)*width
        local ypos=close and .56+lift*3.4+escape*2 or 3.2
        if moving then ypos+=math.sin(time*4.3)*.1 end
        local kick=moving and collision*math.sin(dt*38) or 0
        local length=11-ypos
        cord.Size=V(.1,length,.1)
        cord.CFrame=C(xpos,ypos+length*.5,-.21)
        for i,item in ipairs(links) do
            item.CFrame=C(xpos,ypos+length*i/7,-.21)
        end
        moveBait(C(xpos+kick,ypos,0)*R(.11,moving and time*1.6 or .5,0),unit*.47)
        if close then
            local x=xpos+math.min(width*.32,6.4)+math.max(dt,0)*width*.37
            local angle=moving and .14*math.sin(time*6) or 0
            x-=lift*.035*width+escape*width
            local turn=angle*.45-lift*.32+escape*.16
            moveFish(C(x,ypos-.23+angle-lift*.4-escape*3,-.8)*R(.12,.24,turn),math.min(width*.49,10))
        end
        local selected=wave and hazards[wave.hazard] or nil
        if active and selected~=active then
            for _,move in ipairs(active) do move(hidden,unit*.6) end
        end
        active=selected
        if not active then return end
        local idx=0
        for n=1,3 do
            if n~=wave.lane then
                idx+=1
                local yy=-8+(3.2+8)*progress
                local wobble=moving and .15*math.sin(time*5+idx) or 0
                local yaw=wave.hazard=="Shark" and -.22 or .16
                local rotation=wave.hazard=="Mine" and moving and time*.53 or wobble
                active[idx](C((n-2)*width/3,yy,-.65)*R(.05,yaw,rotation),unit*.65)
            end
        end
    end
end

-- Relative positions for gameplay, minimum touch targets on a landscape phone.
local function layout(ctx,offer)
    local root=frame("BaitRun",ctx.parent,1,"041128",.16)
    root.Active=true
    local panel=frame("Submersible",root,1,navy)
    panel.AnchorPoint=center
    panel.Position=scale(.5,.5)
    round(panel,19)
    stroke(panel,"3386A9",2)
    local title=label(panel,"BAIT RUN",mint,26)
    title.Font=Enum.Font.GothamBlack
    title.TextXAlignment=Enum.TextXAlignment.Left
    local prize=label(panel,"+"..ctx.cash(offer.bonus),gold,23)
    local skip,skipText=button(panel,"Skip","25435C",white)
    skipText.Fit.MaxTextSize=17
    local prompt=label(panel,"Dodge 3 of 4, then time the bite",white,19)
    prompt.TextXAlignment=Enum.TextXAlignment.Left
    local pips={}
    for i=1,#offer.waves do
        local pip=frame("Wave "..i,panel,12,"274968")
        round(pip,7)
        pips[i]=pip
    end
    local arena=frame("Water column",panel,2,navy)
    arena.ClipsDescendants=true
    local draw=buildStage(arena,ctx,offer)
    local guide=frame("Clear path",arena,5,green,.79)
    guide.Size=scale(1/3,1)
    local plaque=frame("Direction",guide,8,navy,.04)
    plaque.Size=scale(.76,.125)
    plaque.Position=scale(.12,.68)
    round(plaque,9)
    stroke(plaque,green,2)
    local safe=label(plaque,"OPEN",green,18,9)
    local ring,edge=circle(arena,"Target",8,white,3)
    local pulse,glow=circle(arena,"Sonar",9,mint,3)
    local toast=label(arena,"",white,24,10)
    -- Hazards rise from the bottom. Keep the cue clear of them and the lane signs.
    toast.AnchorPoint=Vector2.new(.5,0)
    toast.Size=scale(.54,.115)
    toast.Position=scale(.5,.025)
    toast.BackgroundColor3=rgb(navy)
    toast.BackgroundTransparency=.09
    round(toast,12)
    create("UISizeConstraint","CueBounds",toast,{MaxSize=Vector2.new(266,40)})
    create("UIPadding","CuePadding",toast,{PaddingLeft=UDim.new(.04,0),PaddingRight=UDim.new(.04,0),
        PaddingTop=UDim.new(.08,0),PaddingBottom=UDim.new(.08,0)})
    toast.Font=Enum.Font.GothamBlack
    local timer=frame("Timer",arena,10,navy,.15)
    timer.Size=UDim2.new(1,0,0,6)
    timer.Position=UDim2.new(0,0,1,-6)
    local fill=frame("Progress",timer,11,gold)
    local keys=frame("Controls",panel,12,navy,1)
    local lanes,edges,texts={},{},{}
    for i=1,3 do
        local b,t=button(keys,tostring(i),"25577C",white)
        b.Size=UDim2.new(1/3,-8,1,0)
        b.Position=UDim2.new((i-1)/3,4,0,0)
        lanes[i]=b
        edges[i]=stroke(b,"387293",2)
        texts[i]=t
    end
    local hook,hookText=button(keys,"Watch the ring","26567E",white)
    hook.Size=UDim2.new(1,-8,1,0)
    hook.Position=pixels(4,0)
    hook.Visible=false
    local function resize()
        local bounds=root.AbsoluteSize
        local w,h=math.min(834,bounds.X-14),math.min(660,bounds.Y-14)
        if w<100 or h<100 then return end
        local head=math.clamp(math.floor(h*.10),40,59)
        local info=math.clamp(math.floor(h*.073),24,40)
        local foot=math.clamp(math.floor(h*.12),44,66)
        panel.Size=pixels(w,h)
        local skipW=math.clamp(.17*w,65,98)
        skip.Size=pixels(skipW,head-6)
        skip.Position=pixels(w-skipW-10,5)
        title.Position=pixels(14,4)
        title.Size=pixels(.37*w-13,head-5)
        prize.Position=pixels(.37*w+5,6)
        prize.Size=pixels(.63*w-skipW-26,head-10)
        prompt.Position=pixels(14,head+2)
        prompt.Size=pixels(w*.73-14,info-5)
        for i,pip in ipairs(pips) do
            pip.Position=pixels(w*(.745+.06*(i-1)),head+info*.35)
            pip.Size=pixels(.05*w,math.max(7,info*.31))
        end
        arena.Position=pixels(8,head+info+3)
        arena.Size=pixels(w-16,math.max(h-head-info-foot-23,40))
        keys.Position=pixels(8,h-foot-10)
        keys.Size=pixels(w-16,foot)
    end
    resize()
    root:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    return {
        root=root,skip=skip,skipText=skipText,prompt=prompt,prize=prize,
        lanes=lanes,texts=texts,edges=edges,hook=hook,hookText=hookText,
        pips=pips,arena=arena,draw=draw,guide=guide,safe=safe,toast=toast,
        ring=ring,edge=edge,pulse=pulse,glow=glow,fill=fill,timer=timer,
    }
end

local function setButton(button,text,color,ink,caption)
    button.BackgroundColor3=rgb(color)
    text.TextColor3=rgb(ink)
    text.Text=caption
end

local function showResult(ui,ctx,result)
    local won=result.ok and result.won
    local panel=frame("Result",ui.arena,11,navy,.16)
    panel.Position=scale(0,.6)
    panel.Size=scale(1,.4)
    local headline=label(panel,"",won and green or gold,34)
    headline.Font=Enum.Font.GothamBlack
    headline.Position=scale(.04,.08)
    headline.Size=scale(.92,.45)
    local sub=label(panel,"",white,20)
    sub.Position=scale(.03,.54)
    sub.Size=scale(.94,.36)
    ui.pulse.Visible=false
    ui.ring.Visible=false
    ui.toast.Visible=false
    ui.timer.Visible=false
    if result.ok then
        ui.prompt.Text=string.format("%d of 4 dodged",result.passed)
        -- The server's count is authoritative. Never show a conflicting prediction.
        for i,pip in ipairs(ui.pips) do
            pip.BackgroundColor3=rgb(i<=result.passed and green or "274968")
        end
        if won then
            headline.Text="BONUS  +"..ctx.cash(result.reward)
            sub.Text=result.passed==4 and "Perfect run!" or "Bite landed!"
        else
            headline.Text=result.timed and "DODGE AT LEAST 3" or "MISSED THE BITE"
            sub.Text="Your original catch is safe."
        end
    else
        ui.prompt.Text="Run ended"
        headline.Text="CATCH KEPT"
        sub.Text=result.error or "Could not verify the bonus."
    end
    ui.prize.Visible=false
    ui.skip.Visible=false
    setButton(ui.hook,ui.hookText,mint,navy,"Back to fishing")
    ctx.sound(won and "Win" or "Miss")
end

local function press(button,callback)
    button.InputBegan:Connect(function(input)
        local kind=input.UserInputType
        if kind==Enum.UserInputType.Touch or kind==Enum.UserInputType.MouseButton1 then
            callback()
        end
    end)
end

local function controls()
    local last=Input:GetLastInputType()
    if last.Name:find("Gamepad") then return "pad" end
    if last==Enum.UserInputType.Touch or (Input.TouchEnabled and not Input.KeyboardEnabled) then
        return "touch"
    end
    return "keys"
end

function Dive.play(ctx,offer,done)
    local ui=layout(ctx,offer)
    local oldSelection=Gui.SelectedObject
    Gui.SelectedObject=nil
    local action="TideboundBaitRun"
    local waves=offer.waves
    local lastImpact=waves[#waves].at
    local lane=offer.lane or 2
    local shown=lane
    local nextWave=1
    local ripple,crash=-10,-10
    local started=workspace:GetServerTimeNow()
    local closed,pending,outcome=false,false,nil
    local resolvedAt
    local announced,arm=false,false
    local render,destroying
    local function rpc(name,payload)
        local good,value=pcall(ctx.rpc,name,payload)
        if good and type(value)=="table" then return value end
        return {ok=false,error="Connection lost. Your catch is safe."}
    end
    local function finish(result)
        if closed then return end
        closed=true
        if render then render:Disconnect() end
        if destroying then destroying:Disconnect() end
        Actions:UnbindAction(action)
        if ui.root.Parent then ui.root:Destroy() end
        if oldSelection and oldSelection:IsDescendantOf(game) and not Gui.SelectedObject then
            pcall(function() Gui.SelectedObject=oldSelection end)
        end
        done(result)
    end
    local function cancel()
        if closed then return end
        if outcome then finish(outcome) return end
        if not pending then
            task.spawn(rpc,"Skip",{uid=offer.uid})
        end
        finish({ok=false,skipped=not pending,cancelled=true})
    end
    destroying=ui.root.Destroying:Connect(function()
        -- Do not recursively destroy an instance that is being destroyed.
        if closed then return end
        task.defer(cancel)
    end)
    local function resolve(result)
        if closed or outcome then return end
        outcome=result
        resolvedAt=workspace:GetServerTimeNow()
        showResult(ui,ctx,result)
        task.delay(2.4,finish,result)
    end
    local function bite(manual)
        if closed or pending or workspace:GetServerTimeNow()<lastImpact then return end
        if manual and not ui.hook.Visible then return end
        pending=true
        ui.hook.Visible=true
        for _,b in ipairs(ui.lanes) do b.Visible=false end
        if manual then ctx.sound("Bite") end
        ui.skip.Visible=false
        ui.prompt.Text="Checking your run"
        ui.toast.Text=""
        setButton(ui.hook,ui.hookText,"25435C",foam,"Reeling in...")
        task.delay(6,resolve,{ok=false,error="Could not verify the bonus. Your catch is safe."})
        task.spawn(function()
            resolve(rpc("Bite",{uid=offer.uid}))
        end)
    end
    local function reel()
        if outcome then finish(outcome) else bite(true) end
    end
    local function move(index)
        if closed or pending or index==lane or index<1 or index>3 then return end
        if workspace:GetServerTimeNow()>=lastImpact then return end
        lane=index
        ctx.sound("Move")
        -- Sending on press avoids costing a mobile player the release interval.
        task.spawn(function()
            local ack=rpc("Move",{uid=offer.uid,lane=index})
            if not closed and not pending and not ack.ok and lane==index then
                ui.toast.Text="Move unconfirmed"
                ui.toast.TextColor3=rgb(gold)
                ripple=workspace:GetServerTimeNow()
            end
        end)
    end
    press(ui.skip,function()
        if pending then return end
        ctx.sound("Tap")
        cancel()
    end)
    press(ui.hook,reel)
    for i,b in ipairs(ui.lanes) do
        press(b,function() move(i) end)
        local region=create("TextButton","Lane "..i,ui.arena,{
            Size=scale(1/3,1),Position=scale((i-1)/3,0),ZIndex=12,Text="",
            BorderSizePixel=0,BackgroundTransparency=1,AutoButtonColor=false,Selectable=false
        })
        press(region,function()
            if pending then return end
            if ui.hook.Visible then reel() else move(i) end
        end)
    end
    local K=Enum.KeyCode
    local mapping={
        [K.One]=1,[K.Two]=2,[K.Three]=3,
        [K.A]=-1,[K.Left]=-1,[K.DPadLeft]=-1,
        [K.D]=4,[K.Right]=4,[K.DPadRight]=4,
        [K.ButtonA]="bite",[K.Space]="bite",
        [K.ButtonB]="leave",[K.Backspace]="leave"
    }
    local bound={}
    for code in pairs(mapping) do table.insert(bound,code) end
    Actions:BindActionAtPriority(action,function(_,state,input)
        if closed or Input:GetFocusedTextBox() then return Enum.ContextActionResult.Pass end
        if state==Enum.UserInputState.Begin then
            local key=mapping[input.KeyCode]
            if key=="leave" then
                if not pending or outcome then cancel() end
            elseif key=="bite" then
                reel()
            elseif key==-1 then move(lane-1)
            elseif key==4 then move(lane+1)
            elseif key then move(key) end
        end
        return Enum.ContextActionResult.Sink
    end,false,Enum.ContextActionPriority.High.Value+10,table.unpack(bound))

    local names={"Left","Middle","Right"}
    local function steer(now,elapsed,delta,dimensions,mode)
        local wave=waves[nextWave]
        local running=now>=offer.startAt
        local previous=if nextWave==1 then offer.startAt else waves[nextWave-1].at
        local progress=math.clamp((now-previous)/(wave.at-previous),0,1)
        if running then
            if not announced then announced=true ctx.sound("Rush") end
            ui.prompt.Text=mode=="pad" and "D-pad to the open lane"
                or mode=="touch" and "Tap the open lane"
                or "Open lane  •  A/D or 1–3"
        end
        for i,button in ipairs(ui.lanes) do
            local selected=i==lane
            local open=wave.lane==i
            local color=if open then green elseif selected then mint else "244B6A"
            local name=mode=="keys" and i.."   "..names[i] or names[i]
            setButton(button,ui.texts[i],color,(open or selected) and navy or white,name)
            ui.edges[i].Color=rgb(selected and white or open and green or "366C8C")
            ui.edges[i].Thickness=selected and 3 or 1
        end
        ui.guide.Position=scale((wave.lane-1)/3,0)
        ui.safe.Text=lane==wave.lane and "HOLD" or "OPEN"
        ui.fill.Size=scale(progress,1)
        ui.fill.BackgroundColor3=rgb(progress>.8 and gold or mint)
        local weight=ctx.reduced and 1 or 1-math.exp(-delta*29)
        shown+=(lane-shown)*weight
        local hit=math.clamp(1-(now-crash)/.28,0,1)
        ui.draw(elapsed,offer.biteAt-now,"run",wave,progress,shown,.46*hit)
        local diameter=math.min(dimensions.X*.24,dimensions.Y*.275)
        ui.ring.Size=pixels(diameter,diameter)
        ui.ring.Position=scale((shown-.5)/3,.34)
        ui.edge.Color=rgb(hit>0 and red or lane==wave.lane and green or white)
        local age=now-ripple
        ui.pulse.Visible=not ctx.reduced and age<.34
        if ui.pulse.Visible then
            local size=diameter*(1+age*2.3)
            ui.pulse.Size=pixels(size,size)
            ui.glow.Transparency=math.clamp(age/.34,0,1)
        end
        if not running then
            ui.toast.Text=mode=="pad" and "D-pad to move"
                or mode=="touch" and "Tap a lane to move"
                or "A/D  or  1   2   3"
            ui.toast.TextColor3=rgb(white)
        elseif age>.57 then
            ui.toast.Text=string.format("Wave %d  /  4",nextWave)
            ui.toast.TextColor3=rgb(foam)
        end
    end

    local function timing(now,elapsed,dimensions,mode)
        local remaining=offer.biteAt-now
        local window=offer.window
        local ready=math.abs(remaining)<=window
        local late=remaining < -window
        local accent=ready and green or late and red or gold
        ui.guide.Visible=false
        ui.hook.Visible=true
        for _,b in ipairs(ui.lanes) do b.Visible=false end
        ui.draw(elapsed,remaining,"bite",nil,1,lane,0)
        local target=math.min(dimensions.X*.244,dimensions.Y*.32)
        -- Gold approaches the target, turns lime on entry and exits through the center.
        local radius=target*math.clamp(1+remaining*.75,.58,2.18)
        ui.ring.Position=scale(.365,.472)
        ui.ring.Size=pixels(target,target)
        ui.edge.Color=rgb(ready and green or white)
        ui.edge.Transparency=.12
        ui.pulse.Visible=true
        ui.pulse.Position=ui.ring.Position
        ui.pulse.Size=pixels(radius,radius)
        ui.glow.Color=rgb(accent)
        ui.glow.Thickness=ready and 6 or 3
        ui.glow.Transparency=0
        ui.fill.Size=scale(math.clamp(1-remaining/(offer.biteAt-lastImpact),0,1),1)
        ui.fill.BackgroundColor3=rgb(accent)
        ui.prompt.Text="Reel when the ring turns green"
        ui.toast.TextColor3=rgb(accent)
        ui.toast.Text=ready and "NOW!" or late and "TOO LATE" or "WAIT..."
        local key=mode=="keys" and "   [Space]" or mode=="pad" and "   [A]" or ""
        setButton(ui.hook,ui.hookText,ready and green or "274968",ready and navy or white,
            (ready and "REEL!" or "Reel")..key)
        if ready and not arm then arm=true ctx.sound("Clear") end
        -- Let the server's 120 ms late-arrival allowance expire on an untouched run.
        if remaining < -window-.20 then bite(false) end
    end

    local function step(delta)
        if closed then return end
        local now=workspace:GetServerTimeNow()
        local elapsed=now-started
        local dimensions=ui.arena.AbsoluteSize
        if pending then
            if resolvedAt and dimensions.X>4 and dimensions.Y>4 then
                local fraction=math.clamp((now-resolvedAt)/.68,0,1)
                local path=outcome.won and "lift" or "escape"
                local ease=ctx.reduced and 1 or fraction^2*(3-2*fraction)
                ui.draw(elapsed,0,path,nil,ease,lane,0)
            end
            return
        end
        if dimensions.X<4 or dimensions.Y<4 then
            if now>offer.biteAt+offer.window+.2 then bite(false) end
            return
        end
        local mode=controls()
        ui.skipText.Text=mode=="pad" and "Skip [B]" or "Skip"
        -- Local contacts are visual predictions. Only Bite can settle a bonus.
        while nextWave<=#waves and now>=waves[nextWave].at do
            local clear=lane==waves[nextWave].lane
            local color=clear and green or red
            ripple=waves[nextWave].at
            ui.pulse.Position=scale((lane-.5)/3,.34)
            ui.glow.Color=rgb(color)
            ui.pips[nextWave].BackgroundColor3=rgb(color)
            ui.toast.Text=clear and "CLEAR!" or "HIT!"
            ui.toast.TextColor3=rgb(color)
            if not clear then crash=ripple end
            if now-ripple<.28 then ctx.sound(clear and "Clear" or "Hit") end
            nextWave+=1
        end
        if nextWave<=#waves then
            steer(now,elapsed,delta,dimensions,mode)
        else
            timing(now,elapsed,dimensions,mode)
        end
    end
    step(1)
    render=Run.RenderStepped:Connect(step)
    return cancel
end

return Dive
