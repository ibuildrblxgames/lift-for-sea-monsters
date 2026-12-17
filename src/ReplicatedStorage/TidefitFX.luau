-- Lift the Ocean!    |    TidefitFX    |    Client ModuleScript
-- Insert in ReplicatedStorage as TidefitFX. Require from a LocalScript.
-- FX.Slam(1, contactCFrame) and FX.Pull(1, stationFloorCFrame) need no uploaded assets.
-- All visuals are local. This module never writes XP, spawns remotes or changes the camera.

local FX = {}
-- Replace 0 with an uploaded numeric asset ID. Only upload the assets you intend to use.
-- To use just two images for all 30 icons, enter the two atlas IDs here.
FX.Assets = {
    PullAtlas = 0,
    SlamAtlas = 0,
    Icons = { -- Optional individual 512 px icons override their atlas cell.
        pull_01 = 0, pull_02 = 0, pull_03 = 0, pull_04 = 0, pull_05 = 0,
        pull_06 = 0, pull_07 = 0, pull_08 = 0, pull_09 = 0, pull_10 = 0,
        pull_11 = 0, pull_12 = 0, pull_13 = 0, pull_14 = 0, pull_15 = 0,
        slam_01 = 0, slam_02 = 0, slam_03 = 0, slam_04 = 0, slam_05 = 0,
        slam_06 = 0, slam_07 = 0, slam_08 = 0, slam_09 = 0, slam_10 = 0,
        slam_11 = 0, slam_12 = 0, slam_13 = 0, slam_14 = 0, slam_15 = 0
    },
    Sheets = { -- Optional 24-frame transparent effects for 2D interfaces.
        pull_01 = 0, pull_02 = 0, pull_03 = 0, pull_04 = 0, pull_05 = 0,
        pull_06 = 0, pull_07 = 0, pull_08 = 0, pull_09 = 0, pull_10 = 0,
        pull_11 = 0, pull_12 = 0, pull_13 = 0, pull_14 = 0, pull_15 = 0,
        slam_01 = 0, slam_02 = 0, slam_03 = 0, slam_04 = 0, slam_05 = 0,
        slam_06 = 0, slam_07 = 0, slam_08 = 0, slam_09 = 0, slam_10 = 0,
        slam_11 = 0, slam_12 = 0, slam_13 = 0, slam_14 = 0, slam_15 = 0
    },
    Sounds = {
        pull_start = 0, pull_peak = 0, level_up = 0, slam_start = 0,
        slam_01 = 0, slam_02 = 0, slam_03 = 0, slam_04 = 0, slam_05 = 0,
        slam_06 = 0, slam_07 = 0, slam_08 = 0, slam_09 = 0, slam_10 = 0,
        slam_11 = 0, slam_12 = 0, slam_13 = 0, slam_14 = 0, slam_15 = 0
    },
}
FX.Levels = {
    {at = 0, xp = 5, pull = "Driftwood Dock", slam = "Breaker Bar", impact = "Ripples", accent = "5BEEFF", alt = "2887FC"},
    {at = 25, xp = 10, pull = "Coral Cove", slam = "Coral Crush", impact = "Coral bloom", accent = "FF789D", alt = "FF336D"},
    {at = 85, xp = 20, pull = "Volt Eel", slam = "Thunder Coil", impact = "Chain lightning", accent = "FFEB26", alt = "2AB5FF"},
    {at = 225, xp = 40, pull = "Jade Serpent", slam = "Serpent Roar", impact = "Jade spiral", accent = "54FF8C", alt = "0DFAC7"},
    {at = 525, xp = 75, pull = "Suncrest", slam = "Solar Flare", impact = "Solar burst", accent = "FFE546", alt = "FF8428"},
    {at = 1200, xp = 140, pull = "Frostfang", slam = "Glacier Splitter", impact = "Ice spikes", accent = "B4F9FF", alt = "0DA6FF"},
    {at = 2600, xp = 260, pull = "Kraken Grip", slam = "Kraken Crash", impact = "Tentacle surge", accent = "E882FF", alt = "881EFF"},
    {at = 6000, xp = 500, pull = "Caldera Gate", slam = "Magma Maul", impact = "Lava crown", accent = "FFAF20", alt = "FF2720"},
    {at = 13000, xp = 950, pull = "Trident Temple", slam = "Poseidon’s Wrath", impact = "Tidal crown", accent = "33FFF7", alt = "60B7FF"},
    {at = 30000, xp = 1800, pull = "Moonveil", slam = "Lunar Eclipse", impact = "Eclipse rings", accent = "CFABFF", alt = "7475FF"},
    {at = 65000, xp = 3400, pull = "Stormwing", slam = "Tempest Breaker", impact = "Thunder vortex", accent = "48E6FF", alt = "9551FF"},
    {at = 150000, xp = 6500, pull = "Abyssal Maw", slam = "Void Devourer", impact = "Black hole", accent = "FF377E", alt = "902AFF"},
    {at = 325000, xp = 12500, pull = "Angel’s Ascent", slam = "Seraph’s Call", impact = "Halo fall", accent = "FFEE85", alt = "8CFFFF"},
    {at = 750000, xp = 24000, pull = "Starforged", slam = "Nova Collapse", impact = "Supernova", accent = "EC64FF", alt = "58ACFF"},
    {at = 1600000, xp = 50000, pull = "Prism Sovereign", slam = "Ocean Ascendant", impact = "Prism tsunami", accent = "4FFFFF", alt = "FF54DD"},
}

FX.Timing = {PullPeak = 0.56, PullEnd = 1.37, SlamImpact = 0.99, SlamEnd = 1.72,
             PullPulse = 0.8, SlamPulse = 1.115}

local RunService = game:GetService("RunService")
local DebrisService = game:GetService("Debris")
local function levelIndex(level)
    assert(type(level) == "number" and level % 1 == 0 and level >= 1 and level <= 15, "Expected a level from 1 through 15")
    return level
end
local function key(kind, level)
    assert(kind == "pull" or kind == "slam", "Choose pull or slam")
    return ("%s_%02d"):format(kind, levelIndex(level))
end
local function asset(id)
    if type(id) == "number" and id > 0 and id % 1 == 0 then
        return ("rbxassetid://%.0f"):format(id)
    end
    return nil
end
function FX.LevelForStrength(strength)
    for i = #FX.Levels, 2, -1 do
        if strength >= FX.Levels[i].at then return i end
    end
    return 1
end
local function nativeModule()
    -- Lift the Ocean!  /  native world effects
    -- ModuleScript called from a LocalScript. World origin sits on the floor between the two weights.
    -- Local X follows the bar, local Y points up. Scale 1 fits the supplied mesh dimensions.
    -- local cancel = NativeFX.Slam(7, contactCFrame, 1, false)
    -- NativeFX.Pull(7, stationFootCFrame, 1, true)
    -- Both calls play once. Calling cancel() is optional and safe after automatic removal.
    local NativeFX = {}
    local Run = game:GetService("RunService")
    local Debris = game:GetService("Debris")
    local World = game:GetService("Workspace")
    local V, CF, angles, hex = Vector3.new, CFrame.new, CFrame.Angles, Color3.fromHex
    local pi, sin, cos, clamp = math.pi, math.sin, math.cos, math.clamp
    local TAU, WHITE, GOLD = 2*pi, hex("F6FFFF"), hex("FFDF61")
    local colors = {
        {hex("5BEEFF"), hex("2887FC")}, -- 01  Ripples
        {hex("FF789D"), hex("FF336D")}, -- 02  Coral bloom
        {hex("FFEB26"), hex("2AB5FF")}, -- 03  Chain lightning
        {hex("54FF8C"), hex("0DFAC7")}, -- 04  Jade spiral
        {hex("FFE546"), hex("FF8428")}, -- 05  Solar burst
        {hex("B4F9FF"), hex("0DA6FF")}, -- 06  Ice spikes
        {hex("E882FF"), hex("881EFF")}, -- 07  Tentacle surge
        {hex("FFAF20"), hex("FF2720")}, -- 08  Lava crown
        {hex("33FFF7"), hex("60B7FF")}, -- 09  Tidal crown
        {hex("CFABFF"), hex("7475FF")}, -- 10  Eclipse rings
        {hex("48E6FF"), hex("9551FF")}, -- 11  Thunder vortex
        {hex("FF377E"), hex("902AFF")}, -- 12  Black hole
        {hex("FFEE85"), hex("8CFFFF")}, -- 13  Halo fall
        {hex("EC64FF"), hex("58ACFF")}, -- 14  Supernova
        {hex("4FFFFF"), hex("FF54DD")}, -- 15  Prism tsunami
    }
    local prism = {hex("FF3388"), hex("FF8541"), hex("FFE347"), hex("62FF79"), hex("35FBFF"), hex("7081FF"), hex("FA4DFF")}
    local ball, block = Enum.PartType.Ball, Enum.PartType.Block
    local sequence = {}
    for i=0,48 do sequence[i]=NumberSequence.new(i/48) end
    local function shade(c, i)
        if c.level==15 then return prism[1 + i%7] end
        return colors[c.level][1+i%2]
    end

    -- The anchor holds all attachment transforms in the same local coordinates.
    -- Decorative parts remain anchored, noncolliding and invisible to gameplay raycasts.
    local function solid(c, name, shape, tint, baseAlpha, class)
        local p=Instance.new(class or "Part")
        if not class then p.Shape=shape end
        p.Name=name
        p.Anchored=true
        p.CanCollide=false
        p.CanTouch=false
        p.CanQuery=false
        p.CastShadow=false
        p.Material=Enum.Material.Neon
        p.Color=tint
        p.Transparency=baseAlpha or 0
        p.Parent=c.folder
        if p.Transparency<1 then
            table.insert(c.parts,{p,1-p.Transparency})
        end
        return p
    end
    local function place(c, p, cf, x, y, z)
        p.CFrame=c.origin*cf
        local s=c.s
        p.Size=V(math.max(.012,x*s),math.max(.012,y*s),math.max(.012,z*s))
    end
    local function socket(c)
        local a=Instance.new("Attachment")
        a.Parent=c.anchor
        return a
    end
    local function beam(c,a,b,tint,width,tip,segments)
        local line=Instance.new("Beam")
        line.Attachment0=a
        line.Attachment1=b
        line.Width0=c.s*width
        line.Width1=c.s*(tip or width)
        line.FaceCamera=true
        line.Segments=segments or 6
        line.Color=ColorSequence.new(tint)
        line.LightEmission=.46
        line.LightInfluence=0
        line.Transparency=sequence[0]
        line.Parent=c.anchor
        table.insert(c.beams,line)
        return line
    end
    local function animate(c,fn)
        table.insert(c.motion,fn)
    end

    -- Three tangent-matched cubic arcs make a continuous ring with no texture or mesh ID.
    -- The supplied frame rotates the local XZ ring into orbital and upright variants.
    local tangent=4/3*math.tan(pi/6)
    local arc={}
    for i=1,3 do
        local a=(i-1)*TAU/3
        arc[i]={cos(a),sin(a),angles(0,-a-pi/2,0)}
    end
    local function hoop(c,tint,width)
        local points={socket(c),socket(c),socket(c)}
        local lines={}
        for i=1,3 do
            lines[i]=beam(c,points[i],points[i%3+1],tint,width,width,c.low and 5 or 9)
        end
        return function(frame,radius)
            local r=math.max(.01,radius*c.s)
            for i=1,3 do
                local a=arc[i]
                points[i].CFrame=frame*CF(a[1]*r,0,a[2]*r)*a[3]
                lines[i].CurveSize0=r*tangent
                lines[i].CurveSize1=r*tangent
            end
        end
    end

    local function ripples(c)
        local count=c.low and 1 or (c.level>=9 and 4 or 2)
        for j=0,count-1 do
            local ring=hoop(c,shade(c,j),j==0 and .17 or .092)
            local frame=CF(0,(.12+j*.027)*c.s,0)
            animate(c,function(_,e)
                ring(frame,(4.8+3.6*c.u)*(.48+.89*e)*(1-.123*j))
            end)
        end
    end
    local function sparkles(c,side,pull)
        local count=c.low and 4 or (9+math.floor(6*c.u))
        for i=1,count do
            local rng=c.rng
            local x=side*(pull and 3.48 or 4.19)
            local theta=i*2.4
            local dx,dz=cos(theta)*rng:NextNumber(.9,3.2),sin(theta)*rng:NextNumber(.8,2.8)
            local h=rng:NextNumber(2,6.9)*(.58+.52*c.u)
            local r=rng:NextNumber(.095,.285)
            local spin=rng:NextNumber(-6,6)
            local p=solid(c,"Spray",i%3==0 and ball or block,i%4==0 and WHITE or shade(c,i),.04)
            animate(c,function(t,e)
                local a=pull and (.7+.22*sin(t*5+i)) or e
                local y=pull and (.3+t*(6.9+h*.7)) or (.14+h*sin(t*pi)+.45*t)
                local d=r*(1-.26*t)
                place(c,p,CF((x+dx*a)*c.s,y*c.s,dz*a*c.s)*angles(t*spin,theta,t*3+.35),d,d*(i%3==0 and 1 or 1.8),d)
            end)
        end
    end
    local function pullPulse(c,side)
        for j=0,(c.low and 0 or 2) do
            local ring=hoop(c,j==1 and WHITE or shade(c,j),.084)
            animate(c,function(t,e)
                ring(CF(side*3.48*c.s, math.max(.12,8.99*e-.59*j)*c.s,0),.9+.67*t-.11*j)
            end)
        end
    end

    -- Curved tapered ribbons curl away from each plate. The two end tangents
    -- independently control the crest and the lower bend of each silhouette.
    local function crest(c,side,wave)
        local count=wave and (c.low and 3 or 7) or (c.level==7 and 4 or 2)
        if c.low and not wave then count=2 end
        for j=0,count-1 do
            local a,b=socket(c),socket(c)
            local k=(wave and c.low) and j*2 or j
            local w=wave and .34 or (.55+.29*c.u)
            local line=beam(c,a,b,shade(c,k),w,.055,12)
            local x=side*4.19
            local z=(j-(count-1)*.5)*(wave and .21 or .51)
            local dots={}
            if not wave and not c.low then
                for _=1,3 do
                    table.insert(dots,solid(c,c.level==7 and "Sucker" or "Scale",ball,c.level==7 and hex("FF91EA") or GOLD))
                end
            end
            animate(c,function(t,e)
                local r=(1.66+1.24*c.u)*math.max(.01,e)
                local X,Y,alpha,beta,l0,l1
                if wave then
                    r*=1.65-.115*k
                    X,Y=.14*r,1.13*r
                    alpha,beta=.215,-2.02
                    l0,l1=2.3*r,1.51*r
                else
                    X,Y=r*(1.12+.4*j),r*(1.44+.52*j)
                    alpha,beta=.22+.115*j,-.24+.18*sin(t*5+j)
                    l0,l1=r*(2.37-j*.23),r*(1.68+.4*j)
                end
                local p=CF((x+side*X)*c.s,(.12+Y)*c.s,z*c.s)
                a.CFrame=CF(x*c.s,.12*c.s,z*c.s)*angles(0,0,side==1 and alpha or pi-alpha)
                b.CFrame=p*angles(0,0,side==1 and beta or pi-beta)
                line.CurveSize0=l0*c.s
                line.CurveSize1=l1*c.s
                -- Place the beads on the same cubic curve as the moving ribbon.
                for k,dot in ipairs(dots) do
                    local f=.20+.215*k
                    local u=1-f
                    local A,B,C=3*u*u*f,3*u*f*f,f^3
                    local dx=A*l0*cos(alpha)+B*(X-l1*cos(beta))+C*X
                    local dy=A*l0*sin(alpha)+B*(Y-l1*sin(beta))+C*Y
                    local size=(.36-.06*k)*(.6+.4*e)
                    local bead=CF((x+side*dx)*c.s,(.12+dy)*c.s,(z+size*.37)*c.s)
                    place(c,dot,bead,size,size,size)
                end
            end)
        end
    end
    local function lightning(c,side)
        local count=(c.level==11 and 3 or 2)
        if c.low then count=1 end
        local links=c.low and 4 or 6
        for j=1,count do
            local points={}
            for k=0,links do
                local a=socket(c)
                points[k]=a
                if k>0 then
                    beam(c,points[k-1],a,k%3==0 and WHITE or shade(c,j),.22-.11*k/links,.20-.12*k/links,1)
                end
            end
            animate(c,function(t,e)
                local phase=t*31
                local x=side*4.19
                local high=(3.4+c.u*2.7+j)*math.max(.07,e)*1.43
                for k=0,links do
                    local f=k/links
                    local d=(k==0 or k==links) and 0 or sin(phase+17*k+13*j)*.74
                    local dx=(j-1.46)*1.9*f+d
                    points[k].Position=V(x+side*dx,.13+f*high,(j-1.5)*.48+d*.21)*c.s
                end
            end)
        end
    end
    local function spikes(c,side)
        local stride=(c.level==9 or c.low) and 2 or 1
        local n=stride==2 and 2 or 3
        for j=-n,n,stride do
            local body=solid(c,"Spire",nil,shade(c,j+(stride==2 and j/2 or 0)),.06,"WedgePart")
            local trim
            if c.level~=6 or not c.low then
                trim=solid(c,"Edge",nil,c.level==6 and WHITE or GOLD,.02,"WedgePart")
            end
            local h=(1.66+1.24*c.u)*c.rng:NextNumber(1.13,2.26)
            local x=side*4.19+j*(stride==2 and .94 or .68)
            local z=c.rng:NextNumber(-.27,.27)
            animate(c,function(_,e)
                local y=math.max(.05,h*e)
                local frame=CF(x*c.s,.075*c.s,z*c.s)*angles(0,0,-.17*j)*angles(0,pi*.5,0)
                place(c,body,frame*CF(0,y*.5*c.s,0),.51,y,.67)
                if trim then
                    local ratio=c.level==9 and 1.22 or (c.level==8 and .74 or .89)
                    place(c,trim,frame*CF(-.285*c.s,y*ratio*.5*c.s,.09*c.s)*angles(0,pi,0),.12,y*ratio,.32)
                end
            end)
        end
    end
    local function orbit(c,side)
        local solar=c.level==5
        local center=CF(side*4.19*c.s,2.14*c.s,0)
        if solar or c.level==10 or c.level==12 then
            local core=solid(c,"Core",ball,solar and hex("FFBA13") or hex("1D0643"))
            if not solar then core.Material=Enum.Material.SmoothPlastic end
            animate(c,function(_,e)
                local d=(1.66+1.24*c.u)*e*1.72
                place(c,core,center*CF(0,.23*d*c.s,0),d,d,d)
            end)
        end
        local count=c.low and 1 or ((c.level==14 and 3) or (solar and 1) or 4)
        for j=0,count-1 do
            local ring=hoop(c,j%2==0 and WHITE or shade(c,j),.114)
            animate(c,function(t,e)
                local r=(1.66+1.24*c.u)*e
                local tilt,roll,height=0,0,r*.4
                local radius=r*(.95+j*.32)
                if c.level==13 then
                    height=r*.54+j*.54-1.9*t
                    tilt=.11*side
                elseif c.level==14 then
                    tilt=.52
                    roll=side*(t*2+j*1.04)
                    radius=r*(1.72+j*.2)
                elseif c.level==12 then
                    tilt=.37
                    roll=side*(t*2.3+j*.56)
                else
                    tilt=pi*.5
                end
                ring(center*CF(0,height*c.s,0)*angles(0,0,roll)*angles(tilt,0,0),radius)
            end)
        end
        if c.level==13 then
            for j=0,(c.low and 2 or 6) do
                local feather=solid(c,"Feather",nil,j%2==0 and hex("FFFBBB") or WHITE,.03,"WedgePart")
                animate(c,function(t,e)
                    local r=(1.66+1.24*c.u)*e
                    local cf=center*CF(side*r*(.13+j*.265)*c.s,(r*.7-j*.24-1.85*t)*c.s,0)
                    place(c,feather,cf*angles(0,0,side*.63)*angles(0,pi/2,0),.29,1.52*r,.57)
                end)
            end
        end
    end
    local function sunburst(c,side)
        local count=c.low and 7 or 15
        local center=CF(side*4.19*c.s,2.14*c.s,0)
        for j=1,count do
            local a=socket(c)
            local b=socket(c)
            local line=beam(c,a,b,shade(c,j),.46,.03,1)
            local r=(1.66+1.24*c.u)*c.rng:NextNumber(1.32,2.22)
            animate(c,function(t,e)
                local ang=j*TAU/count+t*.36
                local base=center*CF(0,.85*e*c.s,0)*angles(0,0,ang)
                a.CFrame=base*CF(r*e*.12*c.s,0,0)
                b.CFrame=base*CF(r*e*c.s,0,0)
                line.Width0=math.max(.02,.47*e*c.s)
                line.CurveSize0=.22*e*c.s
                line.CurveSize1=.43*e*c.s
            end)
        end
    end
    local function bloom(c,side)
        local n=c.low and 5 or 8
        for j=1,n do
            local p=solid(c,"Petal",ball,shade(c,j),.18)
            animate(c,function(t,e)
                local radius=1.7*e
                local frame=CF(4.19*side*c.s,(.2+radius*1.36)*c.s,0)*angles(0,0,TAU*j/n+t*.25)
                local width=.74*radius
                place(c,p,frame*CF(0,radius*.85*c.s,0),width,radius*1.62,width*.51)
            end)
        end
        local bud=solid(c,"Bud",ball,hex("FFEFD2"))
        animate(c,function(_,e)
            local r=e*.96
            place(c,bud,CF(4.19*side*c.s,(.2+2.312*e)*c.s,.25*c.s),r,r,r)
        end)
    end

    local function impact(c,side)
        local l=c.level
        if l==1 then
            local n=c.low and 2 or 5
            for j=0,n-1 do
                local ring=hoop(c,j%2==0 and WHITE or shade(c,0),.091)
                local frame=CF(side*4.19*c.s,(.115+.031*j)*c.s,0)
                animate(c,function(_,e) ring(frame,1.66*e*(1+.21*j)) end)
            end
        elseif l==2 then bloom(c,side)
        elseif l==3 then lightning(c,side)
        elseif l==4 or l==7 then
            crest(c,side,false)
            if l==4 and not c.low then
                for j=0,1 do
                    local ring=hoop(c,j==0 and GOLD or shade(c,0),.085)
                    animate(c,function(t,e)
                        local x=side*(4.19+1.26*e)
                        local y=.14+e*(1.13+1.62*j)
                        ring(CF(x*c.s,y*c.s,0)*angles(.45,t*5+j*pi,side*.35),e*(1.84-.48*j))
                    end)
                end
            end
        elseif l==5 then sunburst(c,side) orbit(c,side)
        elseif l==6 or l==8 or l==9 then spikes(c,side)
        elseif l==10 or l==12 or l==13 then orbit(c,side)
        elseif l==11 then lightning(c,side) crest(c,side,true)
        elseif l==14 then sunburst(c,side) orbit(c,side)
        elseif l==15 then sunburst(c,side) crest(c,side,true)
        end
    end

    local function draw(c)
        local t=c.age/c.duration
        local e=1-(1-t)^3
        for _,step in ipairs(c.motion) do step(t,e) end
        local u=clamp((t-.28)/.71,0,1)
        local alpha=u*u*(3-2*u)
        if c.light then c.light.Brightness=2.9*(1-t)^6 end
        local visibility=math.floor(alpha*48+.5)
        if c.lastAlpha~=visibility then
            c.lastAlpha=visibility
            for _,line in ipairs(c.beams) do line.Transparency=sequence[visibility] end
            for _,data in ipairs(c.parts) do data[1].Transparency=1-(1-alpha)*data[2] end
        end
    end

    -- All bursts use one clock. Fall back to lighter effects in crowds and release
    -- the oldest burst when the local budget is full. No server-side polling.
    local active={}
    local connection
    local function release(index)
        local c=table.remove(active,index)
        c.folder:Destroy()
        table.clear(c)
        if #active==0 and connection then
            connection:Disconnect()
            connection=nil
        end
    end
    local function heartbeat(dt)
        for i=#active,1,-1 do
            local c=active[i]
            c.age+=dt
            if c.age>=c.duration or not c.folder.Parent then
                release(i)
            elseif c.age>=c.next then
                c.next=c.age+1/(c.low and 28 or 61)
                draw(c)
            end
        end
    end
    local function play(pull,level,origin,scale,low)
        assert(Run:IsClient(),"Call NativeFX on a client")
        assert(type(level)=="number" and colors[level],"Expected integer equipment level 1–15")
        assert(typeof(origin)=="CFrame","Expected the bar's ground contact CFrame")
        scale=scale or 1
        assert(type(scale)=="number" and scale>0 and scale<math.huge,"Expected a finite positive scale")
        if #active>=6 then release(1) end
        local c={
            origin=origin,s=clamp(scale,.1,10),level=level,u=(level-1)/14,
            low=low or #active>=2,age=0,next=0,duration=pull and .80 or 1.115,
            folder=Instance.new("Folder"),parts={},beams={},motion={},rng=Random.new(142359+level),
        }
        c.folder.Name=string.format("Tidefit_%s_%02d",pull and "Pull" or "Slam",level)
        c.anchor=solid(c,"Contact",block,WHITE,1)
        c.anchor.Size=V(.05,.05,.05)
        c.anchor.CFrame=origin
        if not c.low and not pull then
            local flash=Instance.new("PointLight")
            flash.Color=shade(c,0)
            flash.Shadows=false
            flash.Range=math.min(55,(11+c.u*5)*c.s)
            flash.Parent=c.anchor
            c.light=flash
        end
        if not pull then ripples(c) end
        for side=-1,1,2 do
            if pull then pullPulse(c,side) else impact(c,side) end
            sparkles(c,side,pull)
        end
        draw(c)
        c.folder.Parent=World
        Debris:AddItem(c.folder,c.duration+1)
        table.insert(active,c)
        if not connection then connection=Run.Heartbeat:Connect(heartbeat) end
        return function()
            local i=table.find(active,c)
            if i then release(i) end
        end
    end

    function NativeFX.Slam(level:number, origin:CFrame, scale:number?, lowFX:boolean?)
        return play(false,level,origin,scale,lowFX)
    end
    function NativeFX.Pull(level:number, origin:CFrame, scale:number?, lowFX:boolean?)
        return play(true,level,origin,scale,lowFX)
    end
    return NativeFX
end
local worldFX = nativeModule()
local playing = {}
local function cancelSheet(label)
    local stop = playing[label]
    if stop then stop() end
end

-- The image label should be square. Returns false if no uploaded image is configured.
function FX.ApplyIcon(label, kind, level)
    local code = key(kind, level)
    cancelSheet(label)
    local id = asset(FX.Assets.Icons[code])
    local atlas = asset(FX.Assets[kind == "pull" and "PullAtlas" or "SlamAtlas"])
    if not id and not atlas then
        label.Image = ""
        return false
    end
    local i = level - 1
    label.ImageRectSize = id and Vector2.new(0, 0) or Vector2.new(256, 256)
    label.ImageRectOffset = id and Vector2.new(0, 0) or Vector2.new(i % 4 * 256, math.floor(i / 4) * 256)
    label.ScaleType = Enum.ScaleType.Fit
    label.Image = id or atlas
    label.Visible = true
    return true
end

-- Use a separate transparent ImageLabel with width:height 256:168 for a UI effect.
-- Returns a stop function, or nil if the sheet is unconfigured. Preload chosen sheets first.
function FX.PlaySheet(label, kind, level)
    local id = asset(FX.Assets.Sheets[key(kind, level)])
    cancelSheet(label)
    if not id then return nil end
    local duration = kind == "pull" and FX.Timing.PullPulse or FX.Timing.SlamPulse
    local elapsed, frame = 0, 0
    local connection
    local function stop()
        if connection then connection:Disconnect() connection = nil end
        if playing[label] == stop then
            playing[label] = nil
            if label.Parent then label.Visible = false end
        end
    end
    playing[label] = stop
    label.BackgroundTransparency = 1
    label.Image = id
    label.ImageRectSize = Vector2.new(256, 168)
    label.ImageRectOffset = Vector2.new(0, 0)
    label.ScaleType = Enum.ScaleType.Fit
    label.Visible = true
    connection = RunService.Heartbeat:Connect(function(dt)
        elapsed += dt
        if elapsed >= duration or not label.Parent then stop() return end
        local nextFrame = math.min(23, math.floor(elapsed * 24 / duration))
        if frame ~= nextFrame then
            frame = nextFrame
            label.ImageRectOffset = Vector2.new(frame % 4 * 256, math.floor(frame / 4) * 168)
        end
    end)
    return stop
end

-- For positional audio use a BasePart or Attachment at the bar.
-- For the local unlock cue pass SoundService. Missing IDs keep playback silent.
function FX.Sound(cue, parent, volume)
    local id = asset(FX.Assets.Sounds[cue])
    if not id or not parent then return nil end
    local s = Instance.new("Sound")
    s.Name = "Tidefit_" .. cue
    s.SoundId = id
    s.Volume = math.clamp(volume or 0.75, 0, 2)
    s.RollOffMaxDistance = 70
    s.Parent = parent
    s.Ended:Once(function() s:Destroy() end)
    DebrisService:AddItem(s, 12)
    s:Play()
    return s
end

-- Play at the animation marker, once for the entire bar, not once per plate.
-- A sound parent is optional. scale 1 = original model scale. Set lowFX true for a lighter version.
function FX.Slam(level, origin, scale, lowFX, soundParent)
    local stop = worldFX.Slam(levelIndex(level), origin, scale, lowFX)
    if soundParent then FX.Sound(key("slam", level), soundParent) end
    return stop
end
function FX.Pull(level, origin, scale, lowFX, soundParent)
    local stop = worldFX.Pull(levelIndex(level), origin, scale, lowFX)
    if soundParent then FX.Sound("pull_peak", soundParent) end
    return stop
end

-- Animate named energy bands while the equipment is visible. Returns a cleanup function.
-- Keep Body unchanged. Restore the old material and color when unequipping.
local glows = {}
function FX.Glow(model, level)
    local row = FX.Levels[levelIndex(level)]
    if glows[model] then glows[model]() end
    local bands = {}
    for _,part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") then
            local band = tonumber(part.Name:match("^Glow([123])$") or "")
            if band then
                table.insert(bands, {part = part, band = band, color = part.Color, material = part.Material})
                part.Material = Enum.Material.Neon
            end
        end
    end
    if #bands == 0 then return function() end end
    local a, b = Color3.fromHex(row.accent), Color3.fromHex(row.alt)
    local age, tickTime = 0, 0.05
    local connection
    local function stop()
        if glows[model] ~= stop then return end
        glows[model] = nil
        if connection then connection:Disconnect() connection = nil end
        for _,entry in ipairs(bands) do
            if entry.part.Parent then
                entry.part.Color = entry.color
                entry.part.Material = entry.material
            end
        end
    end
    glows[model] = stop
    connection = RunService.Heartbeat:Connect(function(dt)
        if not model.Parent then stop() return end
        age += dt
        tickTime += dt
        if tickTime < 0.05 then return end
        tickTime = 0
        for _,entry in ipairs(bands) do
            if entry.part.Parent then
                local phase = 2.35 * age - entry.band * 1.04
                local f = 0.5 + 0.5 * math.sin(phase)
                local tone = level == 15 and Color3.fromHSV((phase / (2 * math.pi)) % 1, 0.77, 1) or a:Lerp(b, f)
                entry.part.Color = tone:Lerp(Color3.new(1,1,1), 0.42 * f^6)
            end
        end
    end)
    return stop
end
return FX
