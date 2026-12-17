-- First Bite / client-side title and underwater effects.
-- This module owns no clocks or connections. The director passes the absolute
-- shot time, so skipping, seeking and lower frame rates cannot miss cues.
local Fx = {}
Fx.__index = Fx

local uv, xy, hex = UDim2.fromScale, Vector2.new, Color3.fromHex
local center, white, ink = xy(.5,.5), hex("FFFFFF"), hex("08132F")
local gold, mint = hex("FFC13D"), hex("73FFFF")
local sin, cos, clamp = math.sin, math.cos, math.clamp
local maskTime, hintA, hintB, reveal, payout = 5.55, 6.45, 7.12, 8.28, 8.72

local function add(kind,parent,props)
    local obj = Instance.new(kind)
    for k,v in pairs(props) do obj[k] = v end
    obj.Parent = parent
    return obj
end
local function frame(parent,name,z,x,y,w,h,c,alpha)
    return add("Frame",parent,{
        Name=name, ZIndex=z, BackgroundColor3=c or white,
        BackgroundTransparency=1-(alpha or 0), BorderSizePixel=0,
        AnchorPoint=center, Position=uv(x,y), Size=uv(w,h)
    })
end
local function corners(p,r)
    add("UICorner",p,{CornerRadius=UDim.new(r,0)})
end
local function edge(s,p,k,c,mode)
    local a = add("UIStroke",p,{
        Color=c or ink, Thickness=2,
        ApplyStrokeMode=mode or Enum.ApplyStrokeMode.Border,
        LineJoinMode=Enum.LineJoinMode.Round
    })
    table.insert(s.edges,{a,k})
    return a
end
local function smooth(t)
    t = clamp(t,0,1)
    return t*t*(3-2*t)
end
local function pop(dt,less)
    if less then return 1 end
    if dt < .16 then return .53 + .55*smooth(dt/.16) end
    return 1.08 - .08*smooth((dt-.16)/.13)
end
local function caption(s,parent,id,txt,x,y,w,h,top,bottom,thick)
    local holder = frame(parent,id,6,x,y,w,h)
    local scale = add("UIScale",holder,{Scale=1})
    local function label(n,z,offset,color)
        local a = add("TextLabel",holder,{
            Name=n, ZIndex=z, AnchorPoint=center, Position=uv(.5,.5+offset),
            Size=uv(1,1), BackgroundTransparency=1, Text=txt,
            Font=Enum.Font.FredokaOne, TextScaled=true, TextWrapped=false,
            TextColor3=color, TextXAlignment=Enum.TextXAlignment.Center,
            TextYAlignment=Enum.TextYAlignment.Center
        })
        local stroke = edge(s,a,thick,ink,Enum.ApplyStrokeMode.Contextual)
        return a,stroke
    end
    local shadow,strokeB = label("Shadow",1,.044,ink)
    local face,strokeA = label("Front",2,0,white)
    add("UIGradient",face,{Rotation=90,Color=ColorSequence.new(top,bottom)})
    return {box=holder,face=face,shadow=shadow,line=strokeA,back=strokeB,scale=scale}
end
local function fade(text,amount)
    text.face.TextTransparency=amount
    text.shadow.TextTransparency=amount
    text.line.Transparency=amount
    text.back.Transparency=amount
end

-- Count grapheme clusters, preserving accented letters and whole emoji.
-- Spaces create pauses between groups of dashes. Short names keep a secret.
local function graphemes(name)
    if utf8.graphemes then return utf8.graphemes(name) end
    -- A codepoint fallback for stand-alone Luau test runners.
    local i=1
    return function()
        if i>#name then return nil end
        local a=i
        i=utf8.offset(name,2,i) or #name+1
        return a,i-1
    end
end
local function clues(s,name)
    local letters, length = {},0
    local lastWord, afterSpace = 1,true
    for first,last in graphemes(name) do
        local g = string.sub(name,first,last)
        if g:match("^%s+$") then
            afterSpace = true
        else
            if afterSpace and #letters>0 then
                length+=.53
                lastWord=#letters+1
            end
            table.insert(letters,{char=g,offset=length+.5})
            length+=1
            afterSpace=false
        end
        if #letters >= 36 then break end
    end
    s.mask = frame(s.front,"Name puzzle",6,.5,.867,1,.092)
    s.maskScale = add("UIScale",s.mask,{Scale=1})
    s.hints = {}
    local unit = math.min(.039,.50/math.max(length,1))
    for i,data in ipairs(letters) do
        local x = .5 + (data.offset-length/2)*unit
        local bar = frame(s.mask,"Unknown",2,x,.77,.78*unit,.138,white,1)
        corners(bar,.5)
        edge(s,bar,math.min(3.65,unit*115))
        local at = nil
        if #letters>=2 and i==1 then at=hintA end
        if #letters>=3 and i==(lastWord>1 and lastWord or #letters) then at=hintB end
        if at then
            local text = caption(s,s.mask,"Letter",data.char,x,.49,unit*.99,.91,white,white,3.85)
            table.insert(s.hints,{at=at,bar=bar,text=text})
        end
    end
end

local function titles(s,config)
    local name = string.upper(config.Name or "Gilded Tide Dragon")
    local grade = string.upper(config.Rarity or "Legendary")
    local income = tostring(config.Income or "$5Oc/s")
    s.intro = frame(s.front,"Depth",5,.5,.5,1,1)
    s.zone = caption(s,s.intro,"Biome",string.upper(config.Biome or "Atlantis"),.5,.099,.57,.079,white,hex("EAFCFF"),4.8)
    s.depth = caption(s,s.intro,"Meters",config.DepthText or "50,000 m",.5,.161,.41,.052,hex("BCFFFF"),hex("44F2FF"),3.7)
    clues(s,name)
    s.result = frame(s.front,"Catch",7,.5,.5,1,1)
    s.rarity = caption(s,s.result,"Rarity",grade,.5,.746,.48,.055,hex("FFF6BC"),config.RarityColor or hex("FFA010"),3.9)
    s.name = caption(s,s.result,"Species",name,.5,.82,.632,.086,hex("FFFFF7"),hex("FFDF89"),5.7)
    s.cash = caption(s,s.result,"Income",income,.5,.902,.44,.065,hex("CDFF7E"),hex("4EFF69"),4.3)
    s.cash.box.Visible=false
    if config.IsNew==true then
        local tag = frame(s.result,"Discovery",8,.805,.80,.078,.057,white,1)
        tag.Rotation=-11
        corners(tag,.22)
        edge(s,tag,3.9)
        add("UIGradient",tag,{Color=ColorSequence.new(hex("FFDA45"),hex("FF7508")),Rotation=90})
        caption(s,tag,"New","NEW!",.5,.48,.86,.79,white,hex("FFF6D1"),2.9)
        s.badge=tag
        s.badgeScale=add("UIScale",tag,{Scale=1})
    end
end

local function optics(s)
    s.edgesTint = {}
    -- Feather four edges using gradients, with a clear view of the bait.
    local ramp=NumberSequence.new({
        NumberSequenceKeypoint.new(0,0),
        NumberSequenceKeypoint.new(.35,.66),
        NumberSequenceKeypoint.new(1,1)
    })
    for _,d in ipairs({
        {.078,.5,.156,1,0},{.922,.5,.156,1,180},
        {.5,.103,1,.206,90},{.5,.897,1,.206,-90}
    }) do
        local side=frame(s.front,"Golden rim",2,d[1],d[2],d[3],d[4],gold)
        add("UIGradient",side,{Rotation=d[5],Transparency=ramp})
        table.insert(s.edgesTint,side)
    end
    if s.less then return end
    s.flash = frame(s.front,"Glint",3,.5,.5,1,1,hex("FFF6CE"))
    s.bubbles, s.stars = {},{}
    -- Deliberately deterministic placement and speed for the same replay.
    for i=1,(s.low and 7 or 16) do
        local d = .005 + (i*7%11)*.0018
        local b=frame(s.front,"Pearl",1,.5,.5,d*9/16,d,hex("B6FFFF"),.09)
        corners(b,.5)
        edge(s,b,1.12,hex("C5FCFF")).Transparency=.55
        local highlight=frame(b,"Reflection",2,.32,.27,.30,.18,white,.75)
        corners(highlight,.5)
        local x=.048+(i*.137)% .27
        table.insert(s.bubbles,{box=b,x=i%2==0 and x or 1-x,phase=(i*.619)%1,speed=.05+(i%5)*.018})
    end
    s.burst=frame(s.front,"Treasure",4,.5,.5,1,1)
    for i=1,(s.low and 11 or 23) do
        local color=i%3==1 and mint or (i%2==0 and hex("FFDF40") or hex("FFF7BD"))
        local star=frame(s.burst,"Diamond",2,.5,.5,.02,.034)
        local core=frame(star,"Spark",1,.5,.5,.44,.44,color,1)
        core.Rotation=45
        local v=frame(star,"Spire",2,.5,.5,.135,1,color,1)
        local h=frame(star,"Wing",2,.5,.5,.81,.13,color,1)
        corners(v,.5)
        corners(h,.5)
        table.insert(s.stars,{box=star,angle=2.39996*i,delay=(i%6)*.026,
            life=.90+((i*7)%9)*.183,r=.245+(i%5)*.058,d=.018+((i*19)%7)*.007})
    end
    if s.back then
        -- Behind geometry. The translucent viewport keeps these off the face.
        for i=1,(s.low and 4 or 7) do
            local beam=frame(s.back,"Surface light",1,i/(s.low and 5 or 8),.20,i%2==0 and .058 or .121,1.18,hex("C7FEFF"),.105)
            beam.Rotation=(i%4)*3+12
            add("UIGradient",beam,{Rotation=90,Transparency=NumberSequence.new(0,1)})
        end
    end
    -- Short gold rays also cross opaque scenery on the first reveal beat.
    s.rays={}
    local count=s.low and 8 or 16
    for i=1,count do
        local theta=math.pi*2*i/count
        local ray=frame(s.burst,"Ray",1,.5,.5,.1,.011,i%2==1 and gold or hex("FFF8AF"))
        ray.Rotation=math.deg(theta)
        add("UIGradient",ray,{Transparency=NumberSequence.new(0,1)})
        table.insert(s.rays,{box=ray,x=cos(theta),y=sin(theta)})
    end
end

local function shimmer(s,t)
    local strength = .315*smooth((t-1.35)/2.7)*(1-smooth((t-5.5)/1.2))
        + .24*smooth((t-7.69)/.59)*(1-smooth((t-reveal)/1.6))
    for _,side in ipairs(s.edgesTint) do side.BackgroundTransparency=1-strength*(s.less and .48 or 1) end
    if s.less then return end
    for _,b in ipairs(s.bubbles) do
        local y=1.04-1.08*((b.phase+b.speed*t)%1)
        b.box.Position=uv(b.x+.014*sin(2*t+33*b.phase),y)
    end
    local dt=t-reveal
    s.flash.BackgroundTransparency=1-.31*smooth((dt+.064)/.064)*(1-smooth(dt/.31))
    s.burst.Visible=dt>=0 and dt<2.72
    if not s.burst.Visible then return end
    for _,r in ipairs(s.rays) do
        local progress=1-(1-clamp(dt/.51,0,1))^2
        local rad=.09+.325*progress
        r.box.Position=uv(.5+rad*r.x*9/16,.432+rad*r.y)
        r.box.Size=uv(.034+.092*progress,.009+.014*progress)
        r.box.BackgroundTransparency=1-.59*(1-smooth(dt/.6))
    end
    for _,p in ipairs(s.stars) do
        local v=clamp((dt-p.delay)/p.life,0,1)
        local radius=p.r*(1-(1-v)^4)+.015
        local a=p.angle+v*.14
        local size=p.d*smooth(v/.09)*(1-smooth((v-.62)/.38))*(.75+.24*sin(14*v+3*a))
        p.box.Visible=size>.002
        p.box.Size=uv(size*9/16,size)
        p.box.Rotation=16*sin(a*4+v*6)
        p.box.Position=uv(.5+.85*radius*cos(a),.43+.79*radius*sin(a)+v*v*.059)
    end
end

function Fx.new(_playerGui,config)
    local s=setmetatable({edges={},less=config.ReducedMotion,low=config.LowFX},Fx)
    local view=assert(config.View,"First Bite effects need an interface layer")
    local backdrop=view.Parent:FindFirstChild("Backdrop")
    s.front=frame(view,"FirstBiteHUD",5,.5,.5,1,1)
    s.front.ClipsDescendants=true
    if backdrop then
        s.back=frame(backdrop,"FirstBiteLight",1,.5,.5,1,1)
        s.back.ClipsDescendants=true
    end
    optics(s)
    titles(s,config)
    s:Update(0)
    return s
end

function Fx:Update(t)
    if self.closed then return end
    local s = self
    local size = s.front.AbsoluteSize
    if size.Y~=s.h and size.Y>0 then
        s.h=size.Y
        for _,row in ipairs(s.edges) do
            row[1].Thickness=math.max(.75,row[2]*size.Y/900)
        end
    end
    shimmer(s,t)
    s.intro.Visible=t<1.4
    if s.intro.Visible then
        local alpha=smooth((t-1)/.4)
        fade(s.zone,alpha)
        fade(s.depth,alpha)
    end
    s.mask.Visible=t>=maskTime and t<reveal
    if s.mask.Visible then
        s.maskScale.Scale=pop(t-maskTime,s.less)
        for _,h in ipairs(s.hints) do
            h.bar.Visible=t<h.at
            h.text.box.Visible=t>=h.at
            h.text.scale.Scale=pop(t-h.at,s.less)
        end
    end
    s.result.Visible=t>=reveal
    if s.result.Visible then
        s.rarity.scale.Scale=pop(t-reveal,s.less)
        s.name.scale.Scale=pop(t-reveal,s.less)
        s.cash.box.Visible=t>=payout
        s.cash.scale.Scale=pop(t-payout,s.less)
        if s.badge then
            s.badge.Visible=t>=reveal+.19
            s.badgeScale.Scale=pop(t-reveal-.19,s.less)
            local w=s.name.face.TextBounds.X
            local dx=w>0 and size.X>0 and math.min(.318,w*.5/size.X) or .273
            s.badge.Position=uv(.5+dx+.059,.8)
        end
    end
end

function Fx:Destroy()
    if self.closed then return end
    self.closed=true
    self.front:Destroy()
    if self.back then self.back:Destroy() end
end

return Fx
