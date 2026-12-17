-- This passive, reusable overlay belongs only to the cutscene. No input handlers or marketplace UI.
local M=require(script.Parent.Motion)
local Aura=require(script.Parent.AuraMath)
local E={}
-- Lift For Sea Monsters (phase 21, see KIT_PATCHES): Stage sets E.clear every frame of the reveal to the creature's
-- screen radius (in units of the shorter screen side); the light rays of the result start outside it.
E.clear=0
local U,P=UDim2.fromScale,Vector2.new
local mid=P(.5,.5)
local c=Color3.fromHex
local sin,cos,pi,exp,clamp=math.sin,math.cos,math.pi,math.exp,math.clamp
local smooth=M.ease
local rainbow={"FF62EB","4AF9FF","FFED54","FF9842","A583FF","71FFAD"}
local ink,white=c("070D29"),c("FFFFFF")
local function make(kind,parent,settings)
    local x=Instance.new(kind)
    for k,v in pairs(settings) do x[k]=v end
    x.Parent=parent
    return x
end
local function box(parent,name,x,y,w,h,tint,z,trans)
    return make("Frame",parent,{Name=name,Position=U(x,y),Size=U(w,h),AnchorPoint=mid,
        ZIndex=z,BorderSizePixel=0,BackgroundColor3=c(tint),BackgroundTransparency=trans or 0})
end
local function edge(x,rot,stops)
    local keys={}
    for i,v in ipairs(stops) do keys[i]=NumberSequenceKeypoint.new(v[1],v[2]) end
    return make("UIGradient",x,{Rotation=rot,Transparency=NumberSequence.new(keys)})
end
local function circle(parent,name,z,width,co)
    local x=box(parent,name,.5,.5,0,0,co,z,1)
    make("UICorner",x,{CornerRadius=UDim.new(1,0)})
    local line=make("UIStroke",x,{Color=c(co),Thickness=width,Transparency=0})
    return {x,line}
end
local function word(parent,name,x,y,w,h,high,low,z)
    local label=make("TextLabel",parent,{Name=name,Position=U(x,y),Size=U(w,h),AnchorPoint=mid,
        BackgroundTransparency=1,Font=Enum.Font.GothamBlack,TextScaled=true,
        TextColor3=white,RichText=false,Text="",ZIndex=z})
    local stroke=make("UIStroke",label,{Color=ink,Thickness=3,LineJoinMode=Enum.LineJoinMode.Round})
    local grad=make("UIGradient",label,{Rotation=90,Color=ColorSequence.new(c(high),c(low))})
    return {label,stroke,grad,w,h}
end
local function fontScale(w,s)
    w[1].Visible=s>.005
    if s>.005 then w[1].Size=U(w[4]*s,w[5]*s) end
end
local function pop(d)
    return smooth(0,.104,d)*(1+.124*sin((d-.037)*29)*exp(-7*math.max(0,d-.075)))
end
local function layoutLetters(name,step)
    local v={}
    for a,b in utf8.graphemes(name) do
        table.insert(v,string.sub(name,a,b))
    end
    local reveal={}
    for k,x in ipairs(v) do
        if x==" " then table.insert(reveal,"  ")
        elseif (k==1 and step>=1) or (k==#v and step>=2) then table.insert(reveal,x)
        else table.insert(reveal,"_") end
    end
    return table.concat(reveal," ")
end
local function flare(parent,z,col)
    local frame=box(parent,"Glimmer",.5,.5,0,0,col,z,1)
    local center=box(frame,"Core",.5,.5,.47,.47,"FFFDE8",z)
    center.Rotation=45
    box(frame,"Vertical",.5,.5,.137,1,col,z)
    box(frame,"Horizontal",.5,.5,1,.137,col,z)
    return frame
end
function E.new(parent)
    local fx={rays={},motes={},sparkles={},rings={},edges={},columns={},stars={}}
    local gui=make("ScreenGui",parent,{Name="OceanRevealOverlay",Enabled=false,DisplayOrder=850,
        ResetOnSpawn=false,IgnoreGuiInset=true,ZIndexBehavior=Enum.ZIndexBehavior.Global})
    fx.gui=gui
    local root=box(gui,"Lens",.5,.5,1,1,"000000",1,1)
    fx.root=root
    fx.gold={}
    for i=1,4 do
        local band=box(root,"GoldenHeartbeat",.5,.5,1,1,"FFD278",9,1)
        edge(band,({0,180,90,270})[i],{{0,.08},{.20,.40},{.60,.87},{1,1}})
        fx.gold[i]=band
    end
    for i=1,9 do
        local shaft=box(root,"Sunshaft",.18+i*.06,.028,.015+.022*(i%3),1.42,"A0FFFC",2,.924)
        shaft.Rotation=-28+i*1.25
        edge(shaft,90,{{0,0},{.46,.05},{1,1}})
        fx.columns[i]=shaft
    end
    for i=1,4 do
        local u,v=({.075,.925,.5,.5})[i],({.5,.5,.085,.915})[i]
        local band=box(root,"Refraction",u,v,i<=2 and .153 or 1,i<=2 and 1 or .173,rainbow[i],3)
        edge(band,({0,180,90,270})[i],{{0,0},{.54,.74},{1,1}})
        fx.edges[i]=band
    end
    local fade=box(root,"Shade",.5,.87,1,.264,"040526",6,.45)
    edge(fade,90,{{0,1},{1,0}})
    fx.fade=fade
    -- Lift For Sea Monsters (phase 22, Cues): the soft shadow a large catch casts across the set
    local shadow=box(root,"CueShadow",.5,.5,.6,1.4,"040526",2,1)
    edge(shadow,0,{{0,1},{.25,.5},{.5,0},{.75,.5},{1,1}})
    shadow.Visible=false
    fx.shadow=shadow
    local rng=Random.new(828)
    for i=1,40 do
        local p
        if i%4==0 then p=circle(root,"Air",4,1.4,"ABFEFF")
        else p={box(root,"Plankton",0,0,0,0,i%7==0 and "FFDF68" or "B8FFFF",4,.55)} end
        p[3],p[4],p[5]=rng:NextNumber(),rng:NextNumber(),rng:NextNumber()
        fx.motes[i]=p
    end
    local starfield=box(root,"Impact",.526,.44,1,1,"FFFFFF",3,1)
    fx.starfield=starfield
    for i=1,24 do
        local beam=box(starfield,"Beam",.5,.5,.34,.041,rainbow[i%6+1],3)
        edge(beam,0,{{0,1},{.39,0},{1,1}})
        fx.rays[i]=beam
    end
    for i=1,58 do
        local col=rainbow[(i*5)%6+1]
        local q=if i%3==0 then flare(root,7,col) else box(root,"Confetti",0,0,0,0,col,7)
        fx.sparkles[i]={q,rng:NextNumber()*pi*2,rng:NextNumber(),rng:NextNumber(),rng:NextNumber()}
    end
    for i=1,2 do fx.rings[i]=circle(root,"Ripple",4,4,i==1 and "AAFFFF" or "FFF697") end
    fx.flash=box(root,"Flash",.5,.5,1,1,"FFFBD4",8,1)
    fx.luck=word(root,"Odds",.5,.107,.50,.089,"FFFFFF","DBFEFF",12)
    for i=1,2 do fx.stars[i]=flare(root,11,"FFE362") end
    fx.hint=word(root,"Clue",.5,.867,.61,.061,"FFFFFF","D5F7FF",12)
    fx.tier=word(root,"Trait",.5,.731,.61,.058,"FEF4FF","F08CFF",12)
    fx.name=word(root,"Fish",.5,.817,.73,.088,"FFFEED","FFDC53",12)
    fx.rate=word(root,"Income",.5,.911,.64,.074,"ECFF99","45FF71",12)
    fx.badge=box(root,"First",.891,.772,.109,.071,"FFBA29",12)
    fx.badge.Rotation=-10
    make("UICorner",fx.badge,{CornerRadius=UDim.new(.18,0)})
    fx.badgeBorder=make("UIStroke",fx.badge,{Color=ink,Thickness=3})
    fx.badgeLabel=word(fx.badge,"New",.5,.5,.88,.78,"FFFFFF","FFFDE4",13)
    fx.badgeLabel[1].Text="NEW!"
    fx.blink=box(root,"Blink",.5,.5,1,1,"010416",20,1)
    fx.words={fx.luck,fx.hint,fx.tier,fx.name,fx.rate,fx.badgeLabel}
    return fx
end
function E.start(fx,o,palette)
    fx.rim=c(palette.rim)
    fx.accent=c(palette.accent)
    fx.fade.BackgroundColor3=c(palette.ink or "040526")
    if fx.shadow then fx.shadow.BackgroundColor3=c(palette.ink or "040526") fx.shadow.Visible=false end
    for _,shaft in ipairs(fx.columns) do shaft.BackgroundColor3=fx.rim end
    for j,p in ipairs(fx.motes) do
        if p[2] then p[2].Color=fx.rim else
            p[1].BackgroundColor3=if j%3==1 then fx.accent else fx.rim
        end
    end
    local name=string.upper(o.Name)
    fx.new=o.IsNew==true
    fx.luck[1].Text=o.OddsText
    fx.tier[1].Text=string.upper(o.Trait or o.Rarity)
    fx.name[1].Text=name
    fx.rate[1].Text=o.Income
    fx.hints={layoutLetters(name,0),layoutLetters(name,1),layoutLetters(name,2)}
    fx.lastHint,fx.lastOdds,fx.sized=nil,nil,nil
    fx.gui.Enabled=true
end
function E.frame(fx,t,f,viewport,reduce,low)
    local w,h=math.max(1,viewport.X),math.max(1,viewport.Y)
    local alpha=Aura.sample(t,reduce)
    local width=clamp(math.min(w,h)*.045,16,38)
    for i,band in ipairs(fx.gold) do
        local horizontal=i>2
        local px,py=if i==1 then width/(2*w) elseif i==2 then 1-width/(2*w) else .5,
            if i==3 then width/(2*h) elseif i==4 then 1-width/(2*h) else .5
        band.Position=U(px,py)
        band.Size=U(if horizontal then 1 else width/w,if horizontal then width/h else 1)
        band.BackgroundTransparency=1-alpha
    end
    local k=math.min(w/1280,h/720)
    local a=h/w
    local ar=t-M.hit
    local small=w/h<1.18
    if fx.sized~=k then
        fx.sized=k
        for _,wordData in ipairs(fx.words) do
            wordData[2].Thickness=clamp(wordData[5]*720*k*.086,1.25,7)
        end
        fx.badgeLabel[2].Thickness=clamp(2.7*k,1,5)
        fx.badgeBorder.Thickness=clamp(3.2*k,1,5)
    end
    local swim=smooth(.31,.72,t)*(1-smooth(5.27,5.39,t))
    local shimmer=if reduce then 0 else f.glow*.54+f.show*.28+f.build*.22
    fx.blink.BackgroundTransparency=1-f.blink
    fx.fade.Visible=ar>=0
    -- (phase 22) Cues (f.cue, from Stage): the shadow sweep, and the bubbles a massive body shoves aside
    local cue=f.cue
    local shadeA=if cue then cue.shadowA else 0
    local sh=fx.shadow
    if sh then
        sh.Visible=shadeA>.004
        if sh.Visible then
            sh.Position=U(cue.shadowX,.5)
            sh.Size=U(cue.shadowW,1.4)
            sh.Rotation=cue.shadowRot
            sh.BackgroundTransparency=1-shadeA
        end
    end
    local shove=if cue then cue.push else 0
    local shoveX=if cue then cue.pushX or .5 else .5
    fx.flash.BackgroundTransparency=if reduce then 1 else 1-.39*f.glow
    for i,p in ipairs(fx.columns) do
        p.Visible=not low or i%2==1
        if not reduce then p.Position=U(.18+i*.06+.014*sin(t*.56+i),.028) end
    end
    for i,p in ipairs(fx.edges) do
        local hue=(i*.25+.11*t)%1
        p.BackgroundColor3=if t<7.25 then (i==1 and fx.accent or fx.rim) else Color3.fromHSV(hue,.79,1)
        p.BackgroundTransparency=1-clamp((i<=2 and .24 or .06)*swim+shimmer,0,.84)
    end
    for i,p in ipairs(fx.motes) do
        local x=p[1]
        x.Visible=not low or i%2==0
        if x.Visible then
            local u,v,z=p[3],p[4],p[5]
            local d=if p[2] then .008+.026*z*z else .002+.005*z*z
            x.Size=U(d*a,d)
            local px=u+.016*sin(2*t+i)
            if shove>0 then
                local d=px-shoveX
                px+=shove*exp(-(d/.22)^2)*(if d>=0 then 1 else -1)
            end
            x.Position=U(px,((v-t*(.032+.071*z))%1)*1.08-.04)
            if p[2] then
                p[2].Transparency=.64+.14*sin(i+t)
                p[2].Thickness=clamp(1.5*k,.8,3)
            end
        end
    end
    local radius=math.min(w,h)
    fx.starfield.Size=UDim2.fromOffset(radius,radius)
    fx.starfield.Visible=t>7.35 and not reduce
    if fx.starfield.Visible then
        for i,x in ipairs(fx.rays) do
            x.Visible=not low or i%2==1
            local theta=i*pi/12+.235*t
            local length=.44+.12*(i%4)
            local push=math.max(0,math.min(E.clear or 0,.6)*1.1-.13*length)
            x.Position=U(.5+(.63*length+push)*cos(theta),.5+(.63*length+push)*sin(theta))
            x.Size=U(length,.025+.037*(i%3))
            x.Rotation=math.deg(theta)
            x.BackgroundTransparency=1-clamp(.20*f.build+.43*f.glow+.181*f.show,0,.71)
        end
    end
    for i,p in ipairs(fx.rings) do
        local u=clamp((ar-(i-1)*.092)/.66,0,1)
        local d=(1-(1-u)^2)*1.95
        p[1].Visible=not reduce and u>0 and u<1
        if p[1].Visible then
            p[1].Position=U(.538,.439)
            p[1].Size=U(d*a,d)
            p[2].Thickness=math.max(1,(7-5*u)*k)
            p[2].Transparency=1-.9*(1-u)^2
        end
    end
    for i,p in ipairs(fx.sparkles) do
        local x,theta,r,z,phase=p[1],p[2],p[3],p[4],p[5]
        local b=ar-phase*.057
        x.Visible=b>=0 and (not low or i%2==0) and (not reduce or i%5==0)
        if x.Visible then
            local spread=(.09+(1-exp(-4.71*b))*(.37+.58*r))*(if reduce then .55 else 1)
            local sz=(1-smooth(.82+phase*.18,1.6,b))*(.012+z*z*.042)
            x.Position=U(.53+math.cos(theta)*spread*a,.436+sin(theta)*spread*.63+.18*b*b-.16*b)
            x.Size=U(sz*a*(i%3==0 and 1 or .31),sz*(i%3==0 and 1 or .6))
            x.Rotation=math.deg(theta+.86*t)
        end
    end
    -- Rate text is supplied by the game. No random denominator or reroll while shaking.
    local lift=if small then .155 else .104
    fx.luck[4]=if small then .76 else .50
    local pos=U(.5+f.oddsX*k/w,lift+f.oddsY*k/h)
    fx.luck[1].Position=pos
    fx.luck[1].Rotation=f.oddsRot
    fontScale(fx.luck,f.oddsScale)
    local bright=ar>=0
    if fx.lastOdds~=bright then
        fx.lastOdds=bright
        fx.luck[3].Color=ColorSequence.new(white,bright and c("FFDF53") or c("DBFEFF"))
    end
    for i,p in ipairs(fx.stars) do
        p.Visible=f.oddsScale>.4 and not small
        if p.Visible then
            local d=math.max(0,.042+.007*sin(5.4*t))*f.oddsScale
            local dx=math.min(.36,fx.luck[1].TextBounds.X*.5/w+.032)
            p.Position=U(.5+(i==1 and -dx or dx),lift)
            p.Size=U(d*a,d)
            p.Rotation=42*t
        end
    end
    local step=if t<7 then 1 elseif t<7.76 then 2 else 3
    if fx.lastHint~=step then
        fx.lastHint=step
        fx.hint[1].Text=fx.hints[step]
    end
    fx.hint[4]=if small then .88 else .61
    local function enter(d) return if reduce then (if d>=0 then 1 else 0) else pop(d) end
    fontScale(fx.hint,if ar<0 then enter(t-5.63) else 0)
    fontScale(fx.tier,enter(ar))
    fontScale(fx.name,enter(ar-.06))
    fontScale(fx.rate,enter(ar-.143))
    local scale=enter(ar-.21)
    fx.badge.Visible=fx.new and scale>.01
    fx.badge.Position=if small then U(.846,.672) else U(.899,.77)
    fx.badge.Size=U((if small then .208 else .113)*scale,(if small then .045 else .073)*scale)
end
return E
