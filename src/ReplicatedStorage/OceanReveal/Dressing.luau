--!nonstrict
-- OceanReveal / Dressing. Lift For Sea Monsters (phase 21): NOT part of the owner's kit (see KIT_PATCHES.md).
-- Fills the reveal's water around the catch at every camera distance: a faceted seabed, foreground framing,
-- mid-ground reefs and forests, far silhouettes and a sky panel behind everything, plus life (schools of small
-- fish, swaying algae, light shafts, drifting motes, bubbles). Everything is placed from the catch's own camera
-- path (Stage passes samples of it), so nothing stands between the camera and the creature or touches it.
-- Deterministic per catch uid. Built once per reveal from pooled parts; the per-frame work only moves parts.
-- Stage-local coordinates throughout (the stage's ORIGIN has no rotation). No Lighting, Terrain or global writes.
local D={}
local C,V,R=CFrame.new,Vector3.new,CFrame.Angles
local hex=Color3.fromHex
local sin,cos,pi,abs,max,min,sqrt,floor,huge=math.sin,math.cos,math.pi,math.abs,math.max,math.min,math.sqrt,math.floor,math.huge
local UP=V(0,1,0)
local MAXP=2040 -- a part may be at most 2048 studs on any axis

-- Budgets per quality tier (1 low, 2 medium, 3 high). parts = every part of the dressing incl. sky tiles.
D.CAP={
    {parts=170,emit=1,beams=1,schools=1,animate=false,far=6,mid=12,fg=2,float=3,fish=6},
    {parts=380,emit=3,beams=3,schools=2,animate=true,far=9,mid=24,fg=4,float=6,fish=8},
    {parts=600,emit=4,beams=5,schools=3,animate=true,far=12,mid=36,fg=6,float=8,fish=10},
}
D.ANIMATED={0,170,300} -- most parts moved per frame (schools first, then sway, then bob)

function D.tier()
    local q,touch=8,false
    pcall(function()
        local UIS=game:GetService("UserInputService")
        touch=UIS.TouchEnabled and not UIS.KeyboardEnabled
        local v=UserSettings():GetService("UserGameSettings").SavedQualityLevel
        if v==Enum.SavedQualitySetting.Automatic then q=if touch then 6 else 8 else q=v.Value end
    end)
    return if q>=8 then 3 elseif q>=4 then 2 else 1
end
function D.seed(uid)
    local h=5381
    local s=tostring(uid or "")
    for i=1,#s do h=(h*33+string.byte(s,i))%2147483629 end
    return h+1
end

-- (phase 23 "REVEAL SIZE") How much of the frame the creature's bounds cover at the reveal, from its visual length
-- L only (CreatureSizing span x size x mild rarity = state.span, the number Cues uses): the fraction of the
-- frame's limiting dimension, continuous on log length. Tiny ~.36-.44, small ~.5, large ~.6-.85, massive ~.85-1.1,
-- giant 1.1-1.6 (the head and tail run past the frame edges, like the pre-reveal silhouette). The owner: "make
-- it unrealistic, it's fictional": rare / big / mutated copies add D.sizeBonus on top (capped at COVER_MAX).
local COVER={{2.3,.36},{5,.44},{12,.56},{20,.70},{30,.84},{50,1.0},{70,1.12},{120,1.35},{260,1.6}}
local COVER_MAX=2.6
-- The pre-reveal silhouette's share of the frame WIDTH at mid-pass (Cues, phase 22 measurements, the largest of
-- the three POVs): the reveal never shows the creature narrower than its shadow was.
local SIL_TALL={{26,0},{30,.59},{40,.76},{76,1.0},{260,1.05}}
local SIL_WIDE={{26,0},{30,.29},{40,.36},{76,.54},{120,.68},{192,1.0},{260,1.05}}
local function curve(k,L)
    L=math.max(L,1e-3)
    if L<=k[1][1] then return k[1][2] end
    for i=2,#k do
        if L<=k[i][1] then
            local u=(math.log(L)-math.log(k[i-1][1]))/(math.log(k[i][1])-math.log(k[i-1][1]))
            return k[i-1][2]+(k[i][2]-k[i-1][2])*u
        end
    end
    return k[#k][2]
end
function D.cover(L,bonus) return math.min(curve(COVER,L)+(bonus or 0),COVER_MAX) end
-- Presentation-only extra cover for the exciting copies (the receipt's tier name, saved size and mutation)
local RARITY_BONUS={Common=0,Uncommon=0,Rare=.02,Epic=.04,Legendary=.08,Secret=.16}
local SIZE_BONUS={Standard=0,Large=.02,Giant=.06,Colossal=.12}
local MUTATION_BONUS={Gilded=.05,Prismatic=.07,Celestial=.10}
function D.sizeBonus(rarity,size,mutation)
    return (RARITY_BONUS[rarity] or 0)+(SIZE_BONUS[size] or 0)+(MUTATION_BONUS[mutation] or 0)
end
-- (phase 24) Rarity-driven reveal size lives in OceanReveal.RevealScale (owned by the RARITY24 job), optional:
-- RevealScale.factor({tier, tierName, size, mutation, span}) -> multiplier. When it answers, the share is
-- curve(L) x factor (the module owns rarity, size and mutation); without it (absent, error, not a number) the
-- phase 23 share above (curve(L) + bonus). Capped at COVER_MAX either way.
local RevealScale
function D.revealCover(geo,L)
    if RevealScale==nil then
        RevealScale=false
        local ok,res=pcall(function()
            local m=script.Parent:FindFirstChild("RevealScale")
            return m and require(m) or nil
        end)
        if ok and type(res)=="table" and type(res.factor)=="function" then RevealScale=res end
    end
    if RevealScale and geo.scaleInfo then
        local ok,f=pcall(RevealScale.factor,geo.scaleInfo)
        if ok and type(f)=="number" and f==f and f>0 and f<math.huge then
            return math.min(curve(COVER,L)*f,COVER_MAX)
        end
    end
    return D.cover(L,geo.bonus)
end
function D.silhouette(L,aspect)
    if L<26 then return 0 end
    local tall,wide=curve(SIL_TALL,L),curve(SIL_WIDE,L)
    local k=math.clamp((aspect-.6)/(1.3-.6),0,1)
    return tall+(wide-tall)*k
end
-- The camera distance that makes the bounds' corners (camera axes, +Z toward the camera, relative to the focus)
-- cover `cover` of the limiting frame dimension and at least `width` of the frame width; never inside the box.
function D.coverDistance(points,fov,aspect,cover,width)
    local tv=math.tan(math.rad(fov)*.5)
    local th=tv*aspect
    local zmax,rad=-math.huge,0
    for _,p in ipairs(points) do zmax=max(zmax,p.Z) rad=max(rad,p.Magnitude) end
    local near=zmax+.12*rad+.1
    -- the bounds' screen extent (half-frame units) seen from distance d: width share, limiting share, widest corner
    local function extent(d)
        local x0,x1,y0,y1,far=math.huge,-math.huge,math.huge,-math.huge,0
        for _,p in ipairs(points) do
            local z=max(d-p.Z,1e-3)
            local x,y=p.X/(z*th),p.Y/(z*tv)
            x0,x1,y0,y1=min(x0,x),max(x1,x),min(y0,y),max(y1,y)
            far=max(far,abs(x),abs(y))
        end
        return (x1-x0)*.5,max((x1-x0)*.5,(y1-y0)*.5),far
    end
    -- the distance where an extent (it shrinks with distance) equals a share
    local function solve(which,share)
        local lo,hi=near,near
        repeat hi*=2 until select(which,extent(hi))<=share or hi>1e7
        for _=1,24 do
            local mid=(lo+hi)*.5
            if select(which,extent(mid))>share then lo=mid else hi=mid end
        end
        return hi
    end
    local d=solve(2,cover)
    -- never narrower than the silhouette was (width), never past COVER_MAX on any side of the frame centre
    if width and width>0 then d=min(d,solve(1,width)) end
    return max(d,solve(3,COVER_MAX),near)
end
-- Where the face may sit on screen (half-frame units): clear of the odds line above and the title block below
D.FACE={x=.66,up=.50,down=.38}
---------------------------------------------------------------------------------------------------------------
-- The reveal camera (Stage.draw uses exactly this, so the dressing is planned on the path the camera takes).
-- geo: {boundsCenter, boundsSize, span, bonus, head (display-space face point), wide=extra FOV degrees}
-- Returns eye, focus, fov, creature centre (stage-local) and the camera distance.
---------------------------------------------------------------------------------------------------------------
function D.view(geo,t,f,aspect,ease)
    local focus=V(f.tx,f.ty,f.tz)
    local ray=V(f.cx,f.cy,f.cz)-focus
    local distance=ray.Magnitude
    local fov=f.fov
    local center=nil
    if f.fish then
        local rotation=R(f.bank,f.turn,f.nod)
        local head=C(f.x,f.y,f.z)*rotation
        center=head:PointToWorldSpace(geo.boundsCenter)
        local reveal=ease(5.82,8.23,t)
        fov=fov+(geo.wide or 0)*reveal
        local b=geo.boundsSize
        local back=ray.Unit
        local view=CFrame.lookAt(Vector3.zero,-back)
        local points={}
        for _,x in ipairs({-1,1}) do for _,y in ipairs({-1,1}) do for _,z in ipairs({-1,1}) do
            local point=rotation:VectorToWorldSpace(V(x*b.X,y*b.Y,z*b.Z)*.5)
            table.insert(points,view:VectorToObjectSpace(point))
        end end end
        local L=geo.span or max(b.X,b.Y,b.Z)
        local desired=D.coverDistance(points,fov,aspect,D.revealCover(geo,L),D.silhouette(L,aspect))
        -- a creature that overflows the frame: slide the frame toward its face so the eyes stay on screen
        local target=center
        if geo.head then
            local face=head:PointToWorldSpace(geo.head)-center
            local o=view:VectorToObjectSpace(face)
            local depth=max(desired-o.Z,.1)
            local tv=math.tan(math.rad(fov)*.5)
            local th=tv*aspect
            local sx,sy=o.X/(depth*th),o.Y/(depth*tv)
            local cx,cy=math.clamp(sx,-D.FACE.x,D.FACE.x),math.clamp(sy,-D.FACE.down,D.FACE.up)
            target=center+view:VectorToWorldSpace(V((sx-cx)*depth*th,(sy-cy)*depth*tv,0))
        end
        focus=focus:Lerp(target,reveal)
        distance=distance+(desired-distance)*reveal
    end
    return focus+ray.Unit*distance,focus,fov,center,distance
end
-- The pullback moments the set is checked against (the first three: touching only; then also the view).
D.TIMES={5.6,6.0,6.4,7.2,7.9,8.5,9.0,9.5,9.92}
-- (phase 24) the largest Shell radius used: its far water (up to ~2.2 R from the camera) stays inside the Play
-- client's render distance; a bigger shot keeps the compact water box instead
D.SHELL_MAX=550
function D.samples(geo,aspect,reduced,perspective,Motion)
    local out={}
    for _,t in ipairs(D.TIMES) do
        local f=Motion.sample(t,aspect,reduced,perspective)
        local eye,focus,fov=D.view(geo,t,f,aspect,Motion.ease)
        local head=C(f.x,f.y,f.z)*R(f.bank,f.turn,f.nod)
        table.insert(out,{eye=eye,focus=focus,fov=fov,aspect=aspect,cf=head*C(geo.boundsCenter),size=geo.boundsSize,occl=t>=5.95,t=t})
    end
    return out
end
-- Habitat scale after the cut: the authored set grows with the shot (slower than the camera distance, so a
-- giant still dwarfs it) and stays below the 2048-stud part limit (largest habitat part: 94 studs).
-- (phase 23) The bigger reveal brings the camera closer, so the set also grows with the creature's own length.
function D.habitatScale(finalDistance,plainDistance,length)
    return math.clamp(math.max((finalDistance/math.max(plainDistance,1))^.7,((length or 0)/14)^.8),1,18)
end

---------------------------------------------------------------------------------------------------------------
-- Clear view: the creature's padded box at several moments of the pullback, and the camera at those moments.
---------------------------------------------------------------------------------------------------------------
-- samples: { {eye, focus, fov, cf, size, aspect, occl=bool} } (cf/size = the creature's body box at that moment)
function D.context(samples)
    local ctx={samples=samples,views={}}
    local yLow,yTop=huge,-huge
    for _,s in ipairs(samples) do
        local f=s.focus-s.eye
        s.dist=f.Magnitude
        f=f.Unit
        local r=f:Cross(UP)
        r=if r.Magnitude<1e-4 then V(1,0,0) else r.Unit
        s.f,s.r,s.u=f,r,r:Cross(f)
        s.tanv=math.tan(math.rad(s.fov)*.5)
        s.tanh=s.tanv*(s.aspect or 1)
        local h=s.size*.5
        s.rc=h.Magnitude
        s.pad=h+V(1,1,1)*(.05*s.rc)
        s.near=.02*s.dist
        local x0,x1,y0,y1,zn,zf=huge,-huge,huge,-huge,huge,-huge
        for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
            local p=s.cf*V(sx*h.X,sy*h.Y,sz*h.Z)
            yLow,yTop=min(yLow,p.Y),max(yTop,p.Y)
            local v=p-s.eye
            local z=v:Dot(f)
            zn,zf=min(zn,z),max(zf,z)
            z=max(z,s.near)
            local x,y=v:Dot(r)/z,v:Dot(s.u)/z
            x0,x1,y0,y1=min(x0,x),max(x1,x),min(y0,y),max(y1,y)
        end end end
        -- keep a margin around the creature's silhouette: 5% of the frame plus 8% of its own size
        local m=.05*s.tanv+.08*max(x1-x0,y1-y0)
        s.rect={x0-m,x1+m,y0-m,y1+m}
        s.znear,s.zfar=zn,zf
        if s.occl then table.insert(ctx.views,s) end
    end
    ctx.final=samples[#samples]
    ctx.yLow,ctx.yTop=yLow,yTop
    local eyeLow=huge
    for _,s in ipairs(ctx.views) do eyeLow=min(eyeLow,s.eye.Y) end
    ctx.eyeLow=eyeLow
    return ctx
end
-- Oriented boxes overlap (separating axes)
local function obbHit(ca,ha,cb,hb)
    local A={ca.RightVector,ca.UpVector,ca.LookVector}
    local B={cb.RightVector,cb.UpVector,cb.LookVector}
    local T=cb.Position-ca.Position
    local ea,eb={ha.X,ha.Y,ha.Z},{hb.X,hb.Y,hb.Z}
    local function apart(L)
        if L.Magnitude<1e-6 then return false end
        local ra,rb=0,0
        for i=1,3 do ra+=ea[i]*abs(A[i]:Dot(L)) rb+=eb[i]*abs(B[i]:Dot(L)) end
        return abs(T:Dot(L))>ra+rb
    end
    for i=1,3 do if apart(A[i]) or apart(B[i]) then return false end end
    for i=1,3 do for j=1,3 do if apart(A[i]:Cross(B[j])) then return false end end end
    return true
end
local function occludes(s,cf,h)
    local f,r,u,eye=s.f,s.r,s.u,s.eye
    local c=cf.Position-eye
    local rad=h.Magnitude
    local cz=c:Dot(f)
    if cz-rad>=s.zfar then return false end -- wholly beyond the creature
    if cz+rad<=s.near then return false end -- behind the camera
    local x0,x1,y0,y1,zn=huge,-huge,huge,-huge,huge
    local behind=0
    for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
        local v=cf*V(sx*h.X,sy*h.Y,sz*h.Z)-eye
        local z=v:Dot(f)
        zn=min(zn,z)
        if z<=s.near then behind+=1 else
            local x,y=v:Dot(r)/z,v:Dot(u)/z
            x0,x1,y0,y1=min(x0,x),max(x1,x),min(y0,y),max(y1,y)
        end
    end end end
    if zn>=s.zfar then return false end
    if behind>0 then
        -- straddles the camera: only clear when it stays well off to the side
        local lat=(c-f*cz).Magnitude
        return lat-rad<s.dist*s.tanv*(1.3+s.aspect)
    end
    local q=s.rect
    if x1>q[1] and x0<q[2] and y1>q[3] and y0<q[4] then return true end
    -- nothing huge right in front of the lens either (a wall filling the middle of the frame)
    if zn<.3*s.dist then
        local a,b=.7*s.tanh,.7*s.tanv
        if x1>-a and x0<a and y1>-b and y0<b then return true end
    end
    return false
end
-- 0 clear, 1 touches the creature, 2 stands between the camera and the creature
function D.test(ctx,cf,size)
    local h=size*.5
    local p=cf.Position
    local rad=h.Magnitude
    for _,s in ipairs(ctx.samples) do
        if (p-s.cf.Position).Magnitude<=rad+s.pad.Magnitude and obbHit(s.cf,s.pad,cf,h) then return 1 end
    end
    -- wholly below the creature and below every eye: no sight line to the creature can pass through it
    local top=-huge
    for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
        top=max(top,(cf*V(sx*h.X,sy*h.Y,sz*h.Z)).Y)
    end end end
    if top<ctx.yLow and top<ctx.eyeLow then return 0 end
    for _,s in ipairs(ctx.views) do
        if occludes(s,cf,h) then return 2 end
    end
    return 0
end

---------------------------------------------------------------------------------------------------------------
-- Art: biome palettes and prefabs (faceted blocks, wedges, balls, cylinders: the Living Depths language)
---------------------------------------------------------------------------------------------------------------
local THEMES={
    [1]={name="Shallows",coral={"FF6B6B","FF9F43","FFD166","FF7AA8"},plant={"3DDC97","2EC4B6","7BE495"},sand="E9D8A6",glow="FFFFAC",
        fg={"pillar","coralfan","seagrass"},mid={"coralfan","brain","seagrass","ledge","coralfan","rocks","starfish"},far={"pillar","mesa"},float={},emit="sun",fish={"FFD166","FF9F43","84FFF3"}},
    [2]={name="Coral Kingdom",coral={"FF5FA2","FF8FD8","B46BFF","FFB347","FF6F91"},plant={"6EE7B7","FF93DA"},sand="C9A0DC",glow="FFEB8B",
        fg={"pillar","coraltree","coralfan"},mid={"coraltree","brain","coralfan","clam","coraltree","rocks","seagrass"},far={"pillar","reefarch"},float={},emit="sun",fish={"FFEB8B","89F1FF","FF93DA"}},
    [3]={name="Kelp Forest",coral={"FFD466","E07A5F"},plant={"2FBF71","3FA34D","7AC74F","1B998B","8CFF83"},sand="6B8F71",glow="FFD466",
        fg={"kelp","pillar","kelp"},mid={"kelp","kelp","seagrass","ledge","kelp","rocks"},far={"kelpwall","pillar"},float={},emit="sun",fish={"FFD466","97FFAD","8CFF83"}},
    [4]={name="Twilight Zone",coral={"F09BFF","61F7FF","C198FF"},plant={"9D7BFF","E36BFF"},sand="3A2370",glow="61F7FF",
        fg={"pillar","crystal","anemone"},mid={"anemone","crystal","jellyfloor","rocks","anemone","ledge"},far={"pillar","spire"},float={"jelly","jelly","orb"},emit="plankton",fish={"F09BFF","61F7FF","C198FF"}},
    [5]={name="Midnight Zone",coral={"6586FF","FFB735","8FD3FF"},plant={"3C4DB8","6586FF"},sand="141A45",glow="FFB735",
        fg={"spire","crystal","pillar"},mid={"spire","crystal","anemone","rocks","crystal"},far={"spire","pillar"},float={"orb","orb","jelly"},emit="plankton",fish={"6586FF","8FD3FF","FFB735"}},
    [6]={name="Sunken City",coral={"FFC362","67E7D8"},plant={"3E8E7E","67E7D8"},sand="2F6F6C",glow="FFC362",stone={"8FB9A8","6E9E93","A7C4BC","5E8C83"},
        fg={"column","tower","pillar"},mid={"column","ruin","lantern","arch","ruin","seagrass"},far={"tower","tower","pillar"},float={},emit="dust",fish={"FFC362","67E7D8","44C8B2"}},
    [7]={name="The Abyss",coral={"35EBFA","6989FF","B967FF"},plant={"1E3A8A","35EBFA"},sand="0B1838",glow="35EBFA",
        fg={"spire","pillar","tentacle"},mid={"spire","crack","tentacle","crystal","rocks"},far={"spire","spire","pillar"},float={"orb","jelly"},emit="plankton",fish={"35EBFA","6989FF","07539D"}},
    [8]={name="Volcanic Trench",coral={"FF7336","FFDB53","FF3D2E"},plant={"FF7336"},sand="3B1A24",glow="FFDB53",basalt={"2E1A24","3B2230","4A2A35","24121C"},
        fg={"basalt","spire","pillar"},mid={"basalt","vent","lavarock","basalt","vent"},far={"volcano","spire"},float={},emit="embers",fish={"FFDB53","FF7336","FF9F43"}},
    [9]={name="Ancient Ocean",coral={"FFE5A2","E8C27A"},plant={"91F5FF","2A7DA1"},sand="CFEFF7",glow="FFE5A2",ice={"E8FBFF","B9F1FF","91F5FF","D6F6FF"},
        fg={"iceberg","pillar","icecrystal"},mid={"icecrystal","ammonite","iceberg","fossil","rocks"},far={"iceberg","iceberg","pillar"},float={},emit="snow",fish={"9CFFFE","FFE5A2","91F5FF"}},
    [10]={name="Atlantis",coral={"FFDB61","66FFEC"},plant={"10ACA8","66FFEC"},sand="E9E2C0",glow="FFDB61",stone={"E9F7F2","C8EDE6","DDEFE9"},gold={"FFDB61","F2B93B"},
        fg={"goldcolumn","tower","pillar"},mid={"goldcolumn","temple","statue","seagrass","lantern"},far={"tower","dome","tower"},float={},emit="sun",fish={"FFDB61","88FDE1","66FFEC"}},
    [11]={name="The Void",coral={"FF4CB5","DD66FF","8B5CFF"},plant={"751991","DD66FF"},sand="1C0A33",glow="FF4CB5",
        fg={"shard","spire","pillar"},mid={"shard","crystal","island","shard"},far={"bigshard","spire"},float={"shard","island","ring"},emit="sparkle",fish={"FF4CB5","DD66FF","66F4FF"}},
    [12]={name="Cosmic Ocean",coral={"FFAD61","66F4FF","FF7AD9","8B63FF","FFE066"},plant={"66F4FF","FF7AD9"},sand="2A1460",glow="FFE066",
        fg={"crystal","pillar","island"},mid={"crystal","island","starcluster","crystal"},far={"planetfar","pillar","bigshard"},float={"planet","planet","starcluster","island"},emit="sparkle",fish={"66F4FF","FFAD61","FF7AD9"}},
    -- (phase 28) Beyond Cosmic: the kit's Habitat13..22 colours, existing prefabs only
    [13]={name="Lanternwake",coral={"FF6643","FCAD2F","FF7E81","FFF6AD"},plant={"52DEDA","1B7190"},sand="2E5A6B",glow="FCAD2F",
        fg={"pillar","lantern","seagrass"},mid={"lantern","coralfan","rocks","seagrass","lantern","ledge"},far={"pillar","mesa"},float={"orb","orb"},emit="plankton",fish={"FF6643","FCAD2F","FFF6AD"}},
    [14]={name="Glass Orchard",coral={"FB89DA","78FFF1","ACFFCD","FFD6F0"},plant={"ACFFCD","1499A4"},sand="9FD9C8",glow="78FFF1",ice={"E8FFF6","B8FFF1","FBD0F0","D6FFF0"},
        fg={"coraltree","icecrystal","pillar"},mid={"coraltree","icecrystal","crystal","seagrass","coraltree","rocks"},far={"pillar","reefarch"},float={},emit="sparkle",fish={"FB89DA","78FFF1","ACFFCD"}},
    [15]={name="Thunderhead Reef",coral={"FFE250","50F8FF","AB92FF"},plant={"5044A4","50F8FF"},sand="2B2A66",glow="FFE250",
        fg={"spire","pillar","coralfan"},mid={"brain","coralfan","crack","rocks","spire","ledge"},far={"spire","bigshard"},float={"jelly","orb"},emit="plankton",fish={"FFE250","50F8FF","AB92FF"}},
    [16]={name="Honeycomb Hollow",coral={"FF9E19","FFAC18","FFF599"},plant={"D47134","FFDE73"},sand="C98A4A",glow="FFF599",gold={"FFAC18","FF9E19"},stone={"E8B66A","D49A4C","F2CB85","C58A45"},
        fg={"pillar","goldcolumn","rocks"},mid={"brain","rocks","anemone","goldcolumn","ledge","brain"},far={"mesa","pillar"},float={},emit="dust",fish={"FFAC18","FFF599","FFDE73"}},
    [17]={name="Moonlit Carnival",coral={"FF67B9","52F9F9","FFE066","8374E7"},plant={"342B82","52F9F9"},sand="2A2466",glow="FF67B9",stone={"8E86D8","6F67B8","A9A2E6","5D55A0"},gold={"FFE066","FF67B9"},
        fg={"tower","pillar","lantern"},mid={"lantern","anemone","arch","coralfan","lantern","rocks"},far={"tower","dome","tower"},float={"orb","ring","jelly"},emit="sparkle",fish={"FF67B9","52F9F9","FFE066"}},
    [18]={name="Jade Dragon Pass",coral={"FFBD57","ACFF67","FF6B4A"},plant={"1B9C78","ACFF67","B8F581"},sand="5F8F6A",glow="FFBD57",stone={"9FC7A8","6E9E83","BFD9B8"},gold={"FFBD57","E89B2E"},
        fg={"pillar","column","seagrass"},mid={"seagrass","temple","statue","rocks","ledge","seagrass"},far={"mesa","pillar","tower"},float={},emit="sun",fish={"FFBD57","ACFF67","B8F581"}},
    [19]={name="Clockwork Gulf",coral={"FCAD2F","C6782B","FF9946"},plant={"167188","68FFF4"},sand="3C5566",glow="FCAD2F",gold={"FCAD2F","C6782B"},stone={"8FA9B0","6E8A93","A9C0C6","5E7880"},
        fg={"goldcolumn","tower","pillar"},mid={"goldcolumn","ruin","lantern","arch","rocks"},far={"tower","tower","pillar"},float={"orb"},emit="dust",fish={"FCAD2F","FF9946","68FFF4"}},
    [20]={name="Ribbon Aurora",coral={"EF8FFF","68FFF8","8BFFB0"},plant={"147CAE","68FFF8"},sand="25386E",glow="68FFF8",ice={"D6F6FF","B9F1FF","E8FBFF"},
        fg={"iceberg","pillar","icecrystal"},mid={"icecrystal","crystal","iceberg","rocks","icecrystal"},far={"iceberg","spire"},float={"orb","jelly"},emit="snow",fish={"EF8FFF","68FFF8","8BFFB0"}},
    [21]={name="Blooming Eclipse",coral={"FF8AAB","FF9D7E","DC2264","FFE081"},plant={"732061","FF8AAB"},sand="3A1838",glow="FFE081",
        fg={"coraltree","spire","pillar"},mid={"anemone","coraltree","coralfan","crystal","anemone"},far={"spire","bigshard"},float={"orb","planet","jelly"},emit="sparkle",fish={"FF8AAB","FFE081","EE6996"}},
    [22]={name="The Worldheart",coral={"FCAD2F","FFF5CE","71FEEA","FFD15B"},plant={"199BA4","71FEEA"},sand="6FB8A8",glow="FCAD2F",gold={"FFD15B","FCAD2F"},
        fg={"coraltree","crystal","pillar"},mid={"coraltree","crystal","anemone","seagrass","coralfan","rocks"},far={"pillar","reefarch"},float={"orb"},emit="sparkle",fish={"FFD15B","71FEEA","FFF5CE"}},
}
D.THEMES=THEMES

-- piece: {k="B"|"W"|"S"|"Y", cf=CFrame (prefab space, base at y=0, about 1 tall), s=size, c=Color3, n=neon, h=sway weight}
local function add(list,k,cf,s,c,n,h)
    list[#list+1]={k=k,cf=cf,s=s,c=c,n=n==true,h=h or 0}
end
local function pick(rng,t) return t[rng:NextInteger(1,#t)] end
local function shade(c,k) -- k<0 darker, k>0 lighter
    if k<0 then return c:Lerp(Color3.new(0,0,0),-k) end
    return c:Lerp(Color3.new(1,1,1),k)
end
local P={} -- prefabs: P.name(rng,pal,theme) -> pieces, kind ("sway"|"bob"|nil), footprint radius (prefab units)
local function rockColor(rng,pal) return pal.rock:Lerp(pal.rockDark,rng:NextNumber()) end
function P.pillar(rng,pal)
    local out={}
    local y=0
    local w=.34+.1*rng:NextNumber()
    local n=rng:NextInteger(3,5)
    for i=1,n do
        local hgt=(1/n)*(.8+.5*rng:NextNumber())
        local ww=w*(1-.13*(i-1)/n)*(.85+.3*rng:NextNumber())
        add(out,"B",C(.04*(rng:NextNumber()-.5),y+hgt*.5,.04*(rng:NextNumber()-.5))*R(0,rng:NextNumber()*.6,(rng:NextNumber()-.5)*.08),
            V(ww,hgt,ww*(.75+.4*rng:NextNumber())),rockColor(rng,pal))
        y+=hgt*.92
    end
    add(out,"B",C(0,y+.012,0)*R(0,rng:NextNumber(),(rng:NextNumber()-.5)*.1),V(w*1.5,.035,w*1.2),pal.ledge)
    if rng:NextNumber()<.7 then
        local cc=pick(rng,pal.plants)
        for j=1,3 do
            add(out,"W",C((j-2)*.07,y+.09,.02*j)*R(0,rng:NextNumber()*3,(j-2)*.3),V(.025,.15+.06*j,.06),cc,false,.5)
        end
    end
    return out,nil,w
end
function P.mesa(rng,pal)
    local out={}
    local w=1.1+.4*rng:NextNumber()
    add(out,"B",C(0,.22,0)*R(0,rng:NextNumber(),0),V(w,.44,w*.7),rockColor(rng,pal))
    add(out,"B",C(.1,.5,.05)*R(0,rng:NextNumber(),.04),V(w*.7,.16,w*.55),rockColor(rng,pal))
    add(out,"B",C(.1,.59,.05)*R(0,rng:NextNumber(),.02),V(w*.8,.03,w*.6),pal.ledge)
    return out,nil,w*.6
end
function P.ledge(rng,pal)
    local out={}
    local hgt=.35+.35*rng:NextNumber()
    local w=.45+.2*rng:NextNumber()
    add(out,"B",C(0,hgt*.5,0)*R(0,rng:NextNumber(),0),V(w,hgt,w*.8),rockColor(rng,pal))
    add(out,"B",C(.05,hgt+.02,0)*R(0,rng:NextNumber(),0),V(w*1.35,.05,w*1.05),pal.ledge)
    local cc=pick(rng,pal.coral)
    for j=1,rng:NextInteger(2,4) do
        add(out,"Y",C((rng:NextNumber()-.5)*w,hgt+.1,(rng:NextNumber()-.5)*w*.6)*R(0,0,pi/2+(rng:NextNumber()-.5)*.6),V(.16,.03,.03),cc,false,.6)
    end
    add(out,"S",C(-w*.3,hgt+.05,w*.2),V(.08,.08,.08),pick(rng,pal.plants))
    return out,"sway",w*.6
end
function P.rocks(rng,pal)
    local out={}
    for i=1,rng:NextInteger(2,4) do
        local s=.15+.25*rng:NextNumber()
        add(out,"B",C((rng:NextNumber()-.5)*.6,s*.4,(rng:NextNumber()-.5)*.6)*R(rng:NextNumber()*.5,rng:NextNumber()*3,rng:NextNumber()*.5),V(s,s*.8,s*1.1),rockColor(rng,pal))
    end
    return out,nil,.4
end
function P.seagrass(rng,pal)
    local out={}
    local cc=pick(rng,pal.plants)
    local n=rng:NextInteger(4,7)
    for i=1,n do
        local a=(i/n-.5)*1.1
        local hgt=.35+.35*rng:NextNumber()
        add(out,"W",C(sin(a)*.12,hgt*.5,(rng:NextNumber()-.5)*.1)*R(0,rng:NextNumber()*2,-a*.5),V(.03,hgt,.07),shade(cc,(rng:NextNumber()-.5)*.3),false,1)
    end
    return out,"sway",.2
end
function P.kelp(rng,pal)
    local out={}
    local cc=pick(rng,pal.plants)
    local n=rng:NextInteger(5,7)
    local seg=1/n
    local x=0
    for i=1,n do
        local fr=(i-.5)/n
        x+=(rng:NextNumber()-.5)*.03
        add(out,"B",C(x,(i-.5)*seg,0)*R(0,0,(rng:NextNumber()-.5)*.12),V(.035,seg*1.06,.035),shade(cc,-.2),false,fr)
        local side=if i%2==0 then 1 else -1
        add(out,"W",C(x+side*.06,(i-.4)*seg,0)*R(0,0,side*-.9),V(.02,seg*.9,.07),cc,false,fr)
    end
    add(out,"S",C(x,1.02,0),V(.06,.06,.06),pal.glowC,true,1)
    return out,"sway",.12
end
function P.coralfan(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    local n=rng:NextInteger(5,8)
    add(out,"B",C(0,.04,0),V(.18,.08,.14),rockColor(rng,pal))
    for i=1,n do
        local a=(i/(n+1)-.5)*2.2
        local L=.35+.3*rng:NextNumber()
        add(out,"Y",C(sin(a)*L*.5,.06+cos(a)*L*.5,0)*R(0,0,pi/2-a),V(L,.045,.045),shade(cc,(rng:NextNumber()-.5)*.25),false,.8)
        add(out,"S",C(sin(a)*L,.06+cos(a)*L,0),V(.07,.07,.07),shade(cc,.25),false,1)
    end
    return out,"sway",.3
end
function P.coraltree(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    local function branch(p,dir,L,depth)
        local e=p+dir*L
        local mid=(p+e)*.5
        add(out,"Y",CFrame.lookAt(mid,e,V(0,0,1))*R(0,pi/2,0),V(L,.07*(depth+1)*.6+.03,.07*(depth+1)*.6+.03),shade(cc,-.08*depth),false,min(1,e.Y))
        if depth>0 then
            for j=1,2 do
                local side=if j==1 then -1 else 1
                local nd=(dir+V(side*(.5+.3*rng:NextNumber()),.2,(rng:NextNumber()-.5)*.6)).Unit
                branch(e,nd,L*.72,depth-1)
            end
        else
            add(out,"S",C(e),V(.08,.08,.08),shade(cc,.3),false,1)
        end
    end
    branch(V(0,0,0),V(0,1,0),.38,2)
    return out,"sway",.35
end
function P.brain(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    local s=.35+.2*rng:NextNumber()
    add(out,"S",C(0,s*.3,0),V(s,s,s),cc)
    add(out,"Y",C(0,s*.32,0)*R(0,0,pi/2),V(.03,s*1.04,s*1.04),shade(cc,-.25))
    add(out,"S",C(s*.55,s*.15,.1),V(s*.5,s*.5,s*.5),pick(rng,pal.coral))
    return out,nil,s*.6
end
function P.starfish(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    add(out,"B",C(0,.05,0)*R(0,rng:NextNumber(),0),V(.3,.06,.3),rockColor(rng,pal))
    for i=1,5 do
        local a=i*2*pi/5
        add(out,"W",C(cos(a)*.09,.1,sin(a)*.09)*R(0,-a,0)*R(0,pi/2,pi/2),V(.03,.16,.06),cc)
    end
    return out,nil,.2
end
function P.clam(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    add(out,"B",C(0,.08,0),V(.4,.08,.3),shade(cc,-.2))
    add(out,"W",C(0,.2,-.06)*R(-.5,0,0),V(.4,.08,.3),cc)
    add(out,"S",C(0,.15,.02),V(.12,.12,.12),hex("FFF8E7"),true)
    return out,nil,.25
end
function P.anemone(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    add(out,"Y",C(0,.08,0)*R(0,0,pi/2),V(.16,.22,.22),rockColor(rng,pal))
    for i=1,rng:NextInteger(6,9) do
        local a=rng:NextNumber()*2*pi
        local tilt=.2+.5*rng:NextNumber()
        local L=.25+.15*rng:NextNumber()
        add(out,"Y",C(cos(a)*.05,.16,sin(a)*.05)*R(0,-a,0)*R(0,0,pi/2-tilt)*C(L*.5,0,0),V(L,.03,.03),cc,false,.9)
    end
    add(out,"S",C(0,.2,0),V(.07,.07,.07),pal.glowC,true,.5)
    return out,"sway",.2
end
function P.crystal(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    add(out,"B",C(0,.05,0)*R(0,rng:NextNumber(),0),V(.35,.1,.3),rockColor(rng,pal))
    for i=1,rng:NextInteger(3,6) do
        local a=rng:NextNumber()*2*pi
        local tilt=.1+.45*rng:NextNumber()
        local L=.3+.45*rng:NextNumber()
        local col=if rng:NextNumber()<.5 then cc else pick(rng,pal.coral)
        add(out,"B",C(cos(a)*.06,.08,sin(a)*.06)*R(0,-a,0)*R(0,0,-tilt)*C(0,L*.5,0)*R(0,pi/4,0),V(.08,L,.08),col,i==1)
    end
    return out,nil,.25
end
function P.icecrystal(rng,pal) return P.crystal(rng,pal) end
function P.spire(rng,pal)
    local out={}
    local y=0
    local w=.28
    for i=1,5 do
        local hgt=.22*(1-.1*i)+.04*rng:NextNumber()
        add(out,"B",C((rng:NextNumber()-.5)*.03,y+hgt*.5,0)*R(0,rng:NextNumber()*2,(rng:NextNumber()-.5)*.1),V(w,hgt,w*.9),rockColor(rng,pal))
        y+=hgt*.95
        w*=.74
    end
    add(out,"W",C(0,y+.06,0)*R(0,rng:NextNumber()*3,0),V(w,.14,w),rockColor(rng,pal))
    if rng:NextNumber()<.6 then add(out,"S",C(w*.8,y*.6,0),V(.05,.05,.05),pal.glowC,true) end
    return out,nil,.18
end
function P.crack(rng,pal)
    local out={}
    local w=.6
    add(out,"B",C(0,.15,0)*R(0,rng:NextNumber(),0),V(w,.3,w*.7),rockColor(rng,pal))
    add(out,"B",C(.05,.32,0)*R(0,rng:NextNumber(),.05),V(w*.6,.12,w*.5),rockColor(rng,pal))
    local cc=pick(rng,pal.coral)
    for i=1,3 do add(out,"B",C((i-2)*.12,.2+.04*i,.21)*R(0,0,(i-2)*.6),V(.02,.18,.02),cc,true) end
    return out,nil,.35
end
function P.tentacle(rng,pal)
    local out={}
    local cc=shade(pick(rng,pal.coral),-.35)
    local n=6
    local x=0
    for i=1,n do
        local fr=(i-.5)/n
        x+=.025*sin(i*1.3)
        local w=.09*(1-.11*i)
        add(out,"B",C(x,(i-.5)*.16,0)*R(0,0,.15*sin(i)),V(w,.17,w),cc,false,fr)
        if i%2==0 then add(out,"S",C(x+w*.6,(i-.5)*.16,0),V(.03,.03,.03),pal.glowC,true,fr) end
    end
    return out,"sway",.1
end
function P.column(rng,pal)
    local out={}
    local st=pal.stone
    local hgt=.6+.4*rng:NextNumber()
    local broken=rng:NextNumber()<.4
    add(out,"B",C(0,.04,0),V(.3,.08,.3),pick(rng,st))
    add(out,"Y",C(0,.08+hgt*.5,0)*R(0,0,pi/2)*R(if broken then .12 else 0,0,0),V(hgt,.18,.18),pick(rng,st))
    if not broken then add(out,"B",C(0,.1+hgt,0),V(.3,.07,.3),pick(rng,st)) end
    if rng:NextNumber()<.5 then add(out,"B",C(.25,.06,.1)*R(.3,1,.2),V(.14,.12,.18),pick(rng,st)) end
    return out,nil,.2
end
function P.goldcolumn(rng,pal)
    local out,_,r=P.column(rng,pal)
    add(out,"Y",C(0,.6,0)*R(0,0,pi/2),V(.04,.2,.2),hex(pick(rng,pal.gold or {"FFDB61"})),true)
    return out,nil,r
end
function P.tower(rng,pal)
    local out={}
    local function stone() return if pal.stone then hex(pick(rng,pal.stone)) else rockColor(rng,pal) end
    local w=.3+.1*rng:NextNumber()
    local hgt=.7+.3*rng:NextNumber()
    add(out,"B",C(0,hgt*.5,0)*R(0,rng:NextNumber(),(rng:NextNumber()-.5)*.08),V(w,hgt,w),stone())
    add(out,"W",C(0,hgt+.1,w*.25)*R(0,0,0),V(w*1.05,.2,w*.5),stone())
    add(out,"W",C(0,hgt+.1,-w*.25)*R(0,pi,0),V(w*1.05,.2,w*.5),stone())
    for i=1,2 do add(out,"B",C(w*.51,hgt*(.35+.3*i),0),V(.02,.06,.05),pal.glowC,true) end
    return out,nil,w*.7
end
function P.ruin(rng,pal)
    local out={}
    local st=pal.stone
    for i=1,rng:NextInteger(3,5) do
        local s=.18+.18*rng:NextNumber()
        add(out,"B",C((rng:NextNumber()-.5)*.6,s*.45+(i>3 and s or 0),(rng:NextNumber()-.5)*.4)*R(rng:NextNumber()*.4,rng:NextNumber()*3,rng:NextNumber()*.4),V(s*1.4,s,s),pick(rng,st))
    end
    return out,nil,.4
end
function P.arch(rng,pal)
    local out={}
    local st=pal.stone
    add(out,"B",C(-.3,.3,0),V(.12,.6,.12),pick(rng,st))
    add(out,"B",C(.3,.3,0),V(.12,.6,.12),pick(rng,st))
    add(out,"B",C(0,.64,0)*R(0,0,(rng:NextNumber()-.5)*.15),V(.78,.1,.15),pick(rng,st))
    add(out,"B",C(0,.71,0),V(.06,.04,.04),pal.glowC,true)
    return out,nil,.4
end
function P.lantern(rng,pal)
    local out={}
    add(out,"B",C(0,.25,0),V(.04,.5,.04),pal.rockDark)
    add(out,"B",C(0,.53,0),V(.1,.1,.1),pal.glowC,true)
    add(out,"W",C(0,.62,0),V(.13,.06,.13),pal.rockDark)
    return out,nil,.08
end
function P.temple(rng,pal)
    local out={}
    local st=pal.stone
    add(out,"B",C(0,.04,0),V(.9,.08,.6),hex(pick(rng,st)))
    add(out,"B",C(0,.1,0),V(.75,.06,.5),hex(pick(rng,st)))
    for i=-2,2 do add(out,"Y",C(i*.16,.33,0)*R(0,0,pi/2),V(.42,.07,.07),hex(pick(rng,st))) end
    add(out,"B",C(0,.56,0),V(.8,.06,.48),hex(pick(rng,pal.gold)),true)
    add(out,"W",C(0,.64,.12),V(.8,.12,.24),hex(pick(rng,st)))
    add(out,"W",C(0,.64,-.12)*R(0,pi,0),V(.8,.12,.24),hex(pick(rng,st)))
    return out,nil,.45
end
function P.statue(rng,pal)
    local out={}
    local st=pal.stone
    add(out,"B",C(0,.08,0),V(.25,.16,.25),hex(pick(rng,st)))
    add(out,"B",C(0,.35,0),V(.14,.38,.1),hex(pick(rng,st)))
    add(out,"S",C(0,.6,0),V(.12,.12,.12),hex(pick(rng,st)))
    add(out,"B",C(.1,.5,0)*R(0,0,-.6),V(.04,.25,.04),hex(pick(rng,st)))
    add(out,"B",C(.17,.62,0),V(.015,.4,.015),hex(pick(rng,pal.gold)),true)
    return out,nil,.15
end
function P.dome(rng,pal)
    local out={}
    local st=pal.stone
    add(out,"Y",C(0,.2,0)*R(0,0,pi/2),V(.4,.7,.7),hex(pick(rng,st)))
    add(out,"S",C(0,.42,0),V(.62,.62,.62),hex(pick(rng,st)))
    add(out,"B",C(0,.78,0),V(.05,.15,.05),hex(pick(rng,pal.gold)),true)
    return out,nil,.35
end
function P.basalt(rng,pal)
    local out={}
    local bc=pal.basalt
    for i=1,rng:NextInteger(4,7) do
        local a=rng:NextNumber()*2*pi
        local rr=rng:NextNumber()*.18
        local hgt=.3+.6*rng:NextNumber()
        add(out,"Y",C(cos(a)*rr,hgt*.5,sin(a)*rr)*R(0,0,pi/2),V(hgt,.13,.13),hex(pick(rng,bc)))
        add(out,"Y",C(cos(a)*rr,hgt+.005,sin(a)*rr)*R(0,0,pi/2),V(.012,.12,.12),pick(rng,pal.coral),true)
    end
    return out,nil,.25
end
function P.vent(rng,pal)
    local out={}
    local bc=pal.basalt or {pal.rockDark:ToHex()}
    add(out,"Y",C(0,.15,0)*R(0,0,pi/2),V(.3,.3,.3),hex(pick(rng,bc)))
    add(out,"Y",C(0,.38,0)*R(0,0,pi/2),V(.2,.2,.2),hex(pick(rng,bc)))
    add(out,"Y",C(0,.5,0)*R(0,0,pi/2),V(.04,.16,.16),pal.glowC,true)
    return out,"vent",.18
end
function P.lavarock(rng,pal)
    local out={}
    local bc=pal.basalt
    add(out,"B",C(0,.12,0)*R(rng:NextNumber()*.3,rng:NextNumber()*3,0),V(.5,.24,.4),hex(pick(rng,bc)))
    add(out,"B",C(0,.25,0)*R(0,rng:NextNumber()*3,0),V(.42,.02,.32),pick(rng,pal.coral),true)
    add(out,"B",C(.08,.32,0)*R(.2,rng:NextNumber()*3,.1),V(.3,.14,.26),hex(pick(rng,bc)))
    return out,nil,.3
end
function P.volcano(rng,pal)
    local out={}
    local bc=pal.basalt
    add(out,"W",C(.3,.35,0)*R(0,pi/2,0),V(.6,.7,.6),hex(pick(rng,bc)))
    add(out,"W",C(-.3,.35,0)*R(0,-pi/2,0),V(.6,.7,.6),hex(pick(rng,bc)))
    add(out,"B",C(0,.71,0),V(.12,.03,.4),pick(rng,pal.coral),true)
    return out,nil,.6
end
function P.iceberg(rng,pal)
    local out={}
    local ic=pal.ice
    for i=1,rng:NextInteger(3,5) do
        local s=.25+.3*rng:NextNumber()
        add(out,"B",C((rng:NextNumber()-.5)*.4,s*.5+(i-1)*.12,(rng:NextNumber()-.5)*.3)*R(rng:NextNumber()*.4,rng:NextNumber()*3,rng:NextNumber()*.4),V(s,s*1.3,s*.8),hex(pick(rng,ic)))
    end
    add(out,"W",C(0,.85,0)*R(0,rng:NextNumber()*3,0),V(.25,.35,.25),hex(pick(rng,ic)))
    return out,nil,.35
end
function P.ammonite(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    add(out,"Y",C(0,.32,0)*R(0,rng:NextNumber()*3,0),V(.14,.6,.6),cc)
    add(out,"Y",C(0,.32,0)*R(0,0,0),V(.16,.36,.36),shade(cc,-.2))
    add(out,"Y",C(0,.32,0),V(.18,.14,.14),shade(cc,.3),true)
    return out,nil,.3
end
function P.fossil(rng,pal)
    local out={}
    local cc=hex("EDE3C8")
    add(out,"B",C(0,.04,0),V(.9,.04,.1),cc)
    for i=-3,3 do add(out,"B",C(i*.12,.18,0)*R(0,0,i*.04),V(.03,.32-.03*abs(i),.03),cc) end
    return out,nil,.45
end
function P.shard(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    local L=.5+.4*rng:NextNumber()
    local tilt=R((rng:NextNumber()-.5)*.8,rng:NextNumber()*3,(rng:NextNumber()-.5)*.8)
    add(out,"W",C(0,.5,0)*tilt*C(0,L*.25,0),V(.16,L*.5,.16),shade(pal.rockDark,.1))
    add(out,"W",C(0,.5,0)*tilt*C(0,-L*.25,0)*R(pi,0,0),V(.16,L*.5,.16),shade(pal.rockDark,.05))
    add(out,"B",C(0,.5,0)*tilt*R(0,pi/4,0),V(.025,L*.95,.025),cc,true)
    return out,"bob",.15
end
function P.bigshard(rng,pal) return P.shard(rng,pal) end
function P.island(rng,pal)
    local out={}
    add(out,"B",C(0,.55,0)*R(0,rng:NextNumber()*3,0),V(.5,.12,.4),pal.rock)
    add(out,"W",C(0,.37,.0)*R(pi,0,0),V(.42,.26,.34),pal.rockDark)
    add(out,"W",C(0,.2,0)*R(pi,rng:NextNumber(),0),V(.2,.18,.18),pal.rockDark)
    for i=1,3 do add(out,"B",C((i-2)*.12,.68,(rng:NextNumber()-.5)*.2)*R(0,i,(i-2)*.3),V(.05,.15+.05*i,.05),pick(rng,pal.coral),i==2) end
    return out,"bob",.25
end
function P.ring(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    local n=10
    local tilt=R(rng:NextNumber()*.8,0,rng:NextNumber()*.6)
    for i=1,n do
        local a=i*2*pi/n
        add(out,"B",C(0,.5,0)*tilt*R(0,a,0)*C(.38,0,0),V(.05,.05,.25),cc,true)
    end
    return out,"bob",.38
end
function P.planet(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    local s=.35+.25*rng:NextNumber()
    add(out,"S",C(0,.5,0),V(s,s,s),cc)
    add(out,"S",C(s*.1,.5+s*.12,s*.3),V(s*.35,s*.35,s*.35),shade(cc,.2))
    if rng:NextNumber()<.75 then
        add(out,"Y",C(0,.5,0)*R(.3,0,.25+pi/2)*R(0,0,0),V(.012,s*1.9,s*1.9),shade(pick(rng,pal.coral),.25),true)
    end
    return out,"bob",s
end
function P.planetfar(rng,pal) return P.planet(rng,pal) end
function P.starcluster(rng,pal)
    local out={}
    for i=1,rng:NextInteger(4,6) do
        local s=.04+.05*rng:NextNumber()
        add(out,"S",C((rng:NextNumber()-.5)*.6,.3+.4*rng:NextNumber(),(rng:NextNumber()-.5)*.3),V(s,s,s),pick(rng,pal.coral),true)
    end
    return out,"bob",.3
end
function P.orb(rng,pal)
    local out={}
    add(out,"S",C(0,.5,0),V(.12,.12,.12),pal.glowC,true)
    add(out,"S",C(.1,.42,.05),V(.05,.05,.05),pick(rng,pal.coral),true)
    add(out,"B",C(0,.75,0),V(.01,.4,.01),shade(pal.rockDark,.2))
    return out,"bob",.1
end
function P.jelly(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    add(out,"S",C(0,.62,0),V(.3,.3,.3),cc)
    add(out,"Y",C(0,.55,0)*R(0,0,pi/2),V(.05,.32,.32),shade(cc,.2),true)
    for i=1,4 do
        local a=i*pi/2
        add(out,"B",C(cos(a)*.08,.33,sin(a)*.08),V(.015,.4,.015),shade(cc,.3))
    end
    return out,"bob",.18
end
function P.jellyfloor(rng,pal) return P.anemone(rng,pal) end
function P.reefarch(rng,pal)
    local out={}
    local cc=pick(rng,pal.coral)
    for i=0,6 do
        local a=pi*i/6
        add(out,"B",C(cos(a)*.45,sin(a)*.45,0)*R(0,0,a),V(.14,.2,.18),if i%2==0 then rockColor(rng,pal) else cc)
    end
    return out,nil,.5
end
function P.kelpwall(rng,pal)
    local out={}
    local cc=pick(rng,pal.plants)
    for i=1,5 do
        local x=(i-3)*.2
        local hgt=.6+.4*rng:NextNumber()
        add(out,"B",C(x,hgt*.5,0)*R(0,0,(rng:NextNumber()-.5)*.1),V(.05,hgt,.05),shade(cc,-.25),false,.6)
        add(out,"W",C(x+.05,hgt*.7,0)*R(0,0,-.8),V(.03,.25,.09),cc,false,.8)
    end
    return out,"sway",.5
end
D.PREFABS=P

---------------------------------------------------------------------------------------------------------------
-- Planner (pure: no instances). Returns specs that D.build turns into pooled parts.
---------------------------------------------------------------------------------------------------------------
local function paletteOf(zone,palette)
    local th=THEMES[zone] or THEMES[1]
    local p={}
    for k,v in pairs(palette) do p[k]=hex(v) end
    p.rock=p.mid:Lerp(p.ink,.55)
    p.rockDark=p.bottom:Lerp(p.ink,.55)
    p.ledge=p.rim:Lerp(p.mid,.45)
    p.coral,p.plants={},{}
    for _,c in ipairs(th.coral) do table.insert(p.coral,hex(c)) end
    for _,c in ipairs(th.plant) do table.insert(p.plants,hex(c)) end
    p.glowC=hex(th.glow)
    p.sandC=hex(th.sand)
    p.stone=th.stone and table.clone(th.stone)
    if p.stone then -- column / ruin / arch read Color3s, temple / statue / dome / tower read hex strings
        local list={}
        for _,c in ipairs(th.stone) do table.insert(list,hex(c)) end
        p.stoneC=list
    end
    p.gold=th.gold
    p.basalt=th.basalt
    p.ice=th.ice
    return p,th
end
-- prefabs that read pal.stone as Color3 values
local STONE_COLOR3={column=true,goldcolumn=true,ruin=true,arch=true}

-- info: {zone, palette (hex), uid, tier, ctx (D.context), habitat={ {p,r} } visible habitat bounds after scaling,
--        habBack (deepest visible habitat depth along the view), yGround (habitat floor level), skyDepth (min)}
-- (phase 24 shell) the Shell module's water colours (optional): the backstop box is painted with them
local function shellPalette(zone)
    local ok,res=pcall(function()
        local m=script.Parent:FindFirstChild("Shell")
        local S=m and require(m)
        return S and type(S.palette)=="function" and S.palette(zone) or nil
    end)
    if ok and type(res)=="table" and res.top and res.haze and res.water and res.floor and res.fog then return res end
    return nil
end
function D.plan(info)
    local ctx=info.ctx
    local F=ctx.final
    local tier=math.clamp(info.tier or 3,1,3)
    local cap=D.CAP[tier]
    local rng=Random.new(D.seed(info.uid)+info.zone*7919)
    local pal,theme=paletteOf(info.zone,info.palette)
    local plan={pieces={},groups={},schools={},emitters={},beams={},sky={},stats={tested=0,rejected=0,clusters=0},tier=tier,zone=info.zone,palette=pal}
    local E=F.eye
    local fh=V(F.f.X,0,F.f.Z)
    fh=if fh.Magnitude<1e-3 then V(0,0,-1) else fh.Unit
    local rh=fh:Cross(UP).Unit
    local tv,th=F.tanv,F.tanh
    local Dc=F.dist
    local s=Dc*tv
    local rc=F.rc
    local pitch=math.asin(math.clamp(F.f.Y,-1,1))
    -- the creature's depth range along the horizontal view, over the whole pullback
    local dmin,dmax=huge,-huge
    for _,smp in ipairs(ctx.samples) do
        local h=smp.size*.5
        for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
            local d=(smp.cf*V(sx*h.X,sy*h.Y,sz*h.Z)-E):Dot(fh)
            dmin,dmax=min(dmin,d),max(dmax,d)
        end end end
    end
    -- (phase 24) the water box stays compact around the shot: just far enough behind the creature for a backdrop,
    -- never thousands of studs out (far, thin geometry is the first thing an engine drops)
    local dNeed=dmax+max(.35*Dc,.4*rc,4)
    local dSky=max(dNeed,min(max(dmax+max(.6*Dc,1.2*rc),(info.habBack or 0)+.06*Dc,info.skyDepth or 0,2.1*Dc),max(1.6*dNeed,2.4*Dc,160),700))
    plan.dSky=dSky
    local yF=min(ctx.yLow-.05*rc-.03*s,F.focus.Y-.75*s,info.yGround or huge)
    if info.yFloor then yF=info.yFloor end -- (phase 27) the swim-up set chooses its own ground
    -- (phase 24) inside the Shell: the seabed sits low enough that the shell's apron (it rises from 1.02 R below
    -- the centre to a horizon .24 R below it, 1.1 R out) climbs over its edge: one continuous ground
    local SH=info.shell
    if SH then
        yF=min(yF,SH.center.Y-.40*SH.radius)
        dSky=max(dNeed,(SH.center-E):Dot(fh)+SH.radius)
        plan.dSky=dSky
    end
    plan.yFloor=yF
    local function hh(d) return d*tv end
    local function hw(d) return d*th end
    local function at(d,x,y) return E+fh*d+rh*(x*hw(d))+V(0,(y or yF)-E.Y,0) end
    local bottomSlope=math.tan(pitch-math.atan(tv)) -- y change per stud of depth along the frame's lower edge
    local function frameBottom(d) return E.Y+d*bottomSlope end
    local function frameTop(d) return E.Y+d*math.tan(pitch+math.atan(tv)) end
    local count=0
    local budget=cap.parts
    -- fill-around grid: skip places the (scaled) habitat already dresses
    local cell=max(s*.22,.5)
    local grid={}
    local function key(x,y,z) return x..","..y..","..z end
    local function mark(p,r)
        local a,b=(p-V(r,r,r))/cell,(p+V(r,r,r))/cell
        local n=0
        for x=floor(a.X),floor(b.X) do for y=floor(a.Y),floor(b.Y) do for z=floor(a.Z),floor(b.Z) do
            n+=1 if n>64 then return end
            grid[key(x,y,z)]=true
        end end end
    end
    local function taken(p,r)
        local a,b=(p-V(r,r,r)*.5)/cell,(p+V(r,r,r)*.5)/cell
        local n=0
        for x=floor(a.X),floor(b.X) do for y=floor(a.Y),floor(b.Y) do for z=floor(a.Z),floor(b.Z) do
            n+=1 if n>27 then return false end
            if grid[key(x,y,z)] then return true end
        end end end
        return false
    end
    for _,hb in ipairs(info.habitat or {}) do mark(hb.p,hb.r) end

    -- place a prefab: pieces scaled by k (prefab units -> studs), yawed, based at `base`. Rejects the whole
    -- cluster if any piece touches the creature or stands in the view. Returns the group index or nil.
    local function place(name,base,k,yaw,opts)
        opts=opts or {}
        local fn=P[name]
        if not fn then return nil end
        local pl=pal
        if STONE_COLOR3[name] and pal.stoneC then pl=table.clone(pal) pl.stone=pal.stoneC end
        local pieces,kind,foot=fn(rng,pl)
        if count+#pieces>budget-(opts.reserve or 0) then return nil end
        local pivot=C(base)*R(0,yaw,0)
        local depth=(base-E):Dot(fh)
        if base.Y+k*1.05<frameBottom(depth) then return nil end
        if not opts.force and taken(base+V(0,k*.4,0),k*(foot or .3)) then return nil end
        local moving=kind=="sway" or kind=="bob"
        local group=if moving then {kind=kind,pivot=pivot,k=k,phase=rng:NextNumber()*6.28,speed=.7+.6*rng:NextNumber(),
            amp=if kind=="sway" then .07+.06*rng:NextNumber() else .06*k,first=#plan.pieces+1} else nil
        -- an animated cluster is checked over its whole swing (rest and the four extremes / the two ends)
        local swings={{0,0}}
        if group and kind=="sway" then
            local a=group.amp
            swings={{0,0},{.6*a,a},{-.6*a,a},{.6*a,-a},{-.6*a,-a}}
        elseif group then
            swings={{0,0},{group.amp,.08},{-group.amp,-.08}}
        end
        local out={}
        for _,pc in ipairs(pieces) do
            local rel=C(pc.cf.Position*k)*pc.cf.Rotation
            local size=pc.s*k
            if size.X>MAXP or size.Y>MAXP or size.Z>MAXP then return nil end
            if SH and ((pivot*rel).Position-SH.center).Magnitude+size.Magnitude*.5>1.1*SH.radius then return nil end
            for _,sw in ipairs(swings) do
                local cf=if kind=="sway" then pivot*R(sw[1]*pc.h,0,sw[2]*pc.h)*rel else pivot*C(0,sw[1],0)*R(0,sw[2],0)*rel
                plan.stats.tested+=1
                if D.test(ctx,cf,size)~=0 then plan.stats.rejected+=1 return nil end
            end
            out[#out+1]={k=pc.k,cf=pivot*rel,s=size,c=pc.c,n=pc.n,h=pc.h}
        end
        local gi=nil
        if group then
            group.n=#out
            table.insert(plan.groups,group)
            gi=#plan.groups
        elseif kind=="vent" then
            plan.vents=plan.vents or {}
            table.insert(plan.vents,{p=pivot*V(0,.55*k,0),k=k})
        end
        for _,pc in ipairs(out) do
            pc.g=gi
            if gi then pc.rel=pivot:Inverse()*pc.cf end
            table.insert(plan.pieces,pc)
        end
        count+=#out
        plan.stats.clusters+=1
        mark(base+V(0,k*.4,0),k*max(foot or .3,.3))
        return gi
    end

    -- 1. The water box (phase 24): a back wall at dSky, two side walls, a ceiling and a deep floor around the whole
    --    shot, so every view from the cut to the hold (all three POVs, the face slide, the shake) sees water in the
    --    kit's colours and angular gradient, never the place's sky. The walls lie outside the final view; the
    --    camera's whole path and the creature are inside the box, so no wall can stand between them.
    do
        local d=dSky
        local cy=E.Y+d*math.tan(pitch) -- where the view centre meets the back wall
        local vfov=math.atan(tv)
        local halfH=d*math.tan(abs(pitch)+vfov)*1.35+abs(cy-E.Y)+.1*Dc
        local halfW=hw(d)*1.4+(.3*Dc)
        local lineY=cy+.12*hh(d) -- the kit's horizon line sits a little above the centre
        local top,bottom=lineY+halfH,min(lineY-halfH,yF-.08*s-1)
        -- the wall's colour where the seabed meets it: the far seabed fades into exactly that (no slab horizon)
        local k=if yF>=lineY then math.clamp((yF-lineY)/(.47*d),0,1) else math.clamp((lineY-yF)/(.49*d),0,1)
        plan.edgeColor=if yF>=lineY then pal.mid:Lerp(pal.top,k) else pal.mid:Lerp(pal.bottom,k)
        local band0,band1=lineY-.49*d,lineY+.47*d
        local back0=-(.35*Dc+.3*d+6) -- the box starts well behind the final camera and is closed there too
        -- (phase 24 shell) with the Shell enclosing the shot the box stays as a backstop just OUTSIDE it (1.3 R from
        -- the shell centre on every side), in the shell's own water colours: whatever the shell fails to draw
        -- reads as water, never the place's sky
        if SH then
            local H=1.3*SH.radius
            local cY=SH.center.Y
            d,back0,halfW=H,-H,H
            top,bottom=cY+H,cY-H
            lineY=cY+.05*H
            band0,band1=cY-.16*H,cY+H
            local SP=shellPalette(info.zone)
            if SP then
                -- the shell's own water colour by latitude (seen from its centre), rebuilt from Shell.palette
                local far=SP.floor:Lerp(SP.fog,.72)
                local near=SP.floor:Lerp(SP.fog,.38):Lerp(SP.deep or SP.water,.22)
                local midS=SP.floor:Lerp(SP.fog,.5):Lerp(SP.deep or SP.water,.15)
                plan.boxPal={top=SP.top,mid=SP.haze:Lerp(SP.water,.5),bottom=far}
                plan.boxKeys={cY=cY,H=H,keys={{-90,near},{-48,near},{-26,midS},{-9,far},{-2,SP.haze},{8,SP.water},
                    {30,SP.top:Lerp(SP.water,.45)},{60,SP.top},{90,SP.top}}}
                plan.edgeColor=far
            end
        end
        -- vertical rows: one gradient row (as tall as a part may be), solid rows above / below
        local rowsH={}
        local gTop,gBot=min(top,lineY+MAXP*.5),max(bottom,lineY-MAXP*.5)
        table.insert(rowsH,{y0=gBot,y1=gTop,kind="grad"})
        local y=gTop
        while y<top-1e-3 do table.insert(rowsH,{y0=y,y1=min(top,y+MAXP),kind="top"}) y=min(top,y+MAXP) end
        y=gBot
        while y>bottom+1e-3 do table.insert(rowsH,{y0=max(bottom,y-MAXP),y1=y,kind="bottom"}) y=max(bottom,y-MAXP) end
        local function stops(row)
            return if row.kind=="grad" then math.clamp((row.y1-band1)/(row.y1-row.y0),0,1) else 0,
                if row.kind=="grad" then math.clamp((row.y1-band0)/(row.y1-row.y0),0,1) else 1,
                if row.kind=="grad" then math.clamp((row.y1-lineY)/(row.y1-row.y0),0,1) else .5
        end
        local function panel(p,inward,w,h,kind,a,b,l)
            -- the panel's Back face (where the water colour is drawn) looks back into the box
            table.insert(plan.sky,{cf=CFrame.lookAt(p,p-inward,if abs(inward.Y)>.9 then fh else UP),size=V(min(w,MAXP)+1,min(h,MAXP)+1,1),
                kind=kind,stop0=a or 0,stop1=b or 1,lineAt=l or .5})
            count+=1
        end
        local base=if SH then V(SH.center.X,0,SH.center.Z) else V(E.X,0,E.Z)
        -- back wall
        local cols=math.ceil(2*halfW/MAXP)
        local colW=2*halfW/cols
        for _,row in ipairs(rowsH) do
            local a,b,l=stops(row)
            for i=1,cols do
                local x=-halfW+colW*(i-.5)
                panel(base+fh*d+rh*x+V(0,(row.y0+row.y1)*.5,0),-fh,colW,row.y1-row.y0,row.kind,a,b,l)
            end
        end
        -- front wall behind the camera (closes the box: no direction from inside can reach the place's sky)
        for _,row in ipairs(rowsH) do
            local a,b,l=stops(row)
            for i=1,cols do
                local x=-halfW+colW*(i-.5)
                panel(base+fh*back0+rh*x+V(0,(row.y0+row.y1)*.5,0),fh,colW,row.y1-row.y0,row.kind,a,b,l)
            end
        end
        -- side walls (same rows), from behind the camera to the back wall
        local len=d-back0
        local segs=math.ceil(len/MAXP)
        local segL=len/segs
        for _,side in ipairs({-1,1}) do
            for _,row in ipairs(rowsH) do
                local a,b,l=stops(row)
                for i=1,segs do
                    local z=back0+segL*(i-.5)
                    panel(base+fh*z+rh*(side*halfW)+V(0,(row.y0+row.y1)*.5,0),-rh*side,segL,row.y1-row.y0,row.kind,a,b,l)
                end
            end
        end
        -- ceiling and the deep floor (below the seabed slabs)
        local wc=math.ceil(2*halfW/MAXP)
        local cw=2*halfW/wc
        for _,lid in ipairs({{top,"top",-1},{bottom,"bottom",1}}) do
            for i=1,wc do for k=1,segs do
                local p=base+fh*(back0+segL*(k-.5))+rh*(-halfW+cw*(i-.5))+V(0,lid[1],0)
                panel(p,V(0,lid[3],0),cw,segL,lid[2])
            end end
        end
        plan.box={back0=back0,d=d,halfW=halfW,top=top,bottom=bottom,base=base,fh=fh,rh=rh,lineY=lineY,band0=band0,band1=band1,need=dNeed}
    end

    -- 2. The seabed: rows of faceted slabs from below the frame to the sky panel (inside the Shell: a disc of slabs
    --    around the creature out to 1.05 R, where the shell's own apron rises over its edge).
    if SH then
        local c=SH.center
        local R0=SH.radius
        local thick=max(.03*R0,.2)
        local spin=rng:NextNumber()*pi
        local function slab(p,yaw,w,dz,edge)
            local cf=CFrame.new(V(p.X,yF-thick*.5,p.Z))*R(0,yaw,0)*R((rng:NextNumber()-.5)*.02,0,(rng:NextNumber()-.5)*.02)
            local col=pal.bottom:Lerp(pal.ink,.25+.3*rng:NextNumber())
            if info.zone<=3 or info.zone==9 or info.zone==10 then col=col:Lerp(pal.sandC,.25+.2*rng:NextNumber()) end
            col=col:Lerp(plan.edgeColor or pal.mid,edge)
            plan.stats.tested+=1
            if D.test(ctx,cf,V(w,thick,dz))==0 then
                table.insert(plan.pieces,{k="B",cf=cf,s=V(w,thick,dz),c=col,n=false,h=0,floor=true})
                count+=1
            else plan.stats.rejected+=1 end
        end
        slab(V(c.X,0,c.Z),spin,R0,R0,0)
        local n=if tier==1 then 6 else 8
        for i=1,n do
            local a=spin+i*2*pi/n
            local p=V(c.X+cos(a)*.74*R0,0,c.Z+sin(a)*.74*R0)
            slab(p,-a+pi/2,.72*R0*8/n,.5*R0,.35)
        end
    else do
        local d0=max(.3*Dc,.2*dmin)
        if bottomSlope<0 then d0=max(d0,.8*(E.Y-yF)/-bottomSlope) end
        local rows={}
        local d=d0
        while d<dSky and #rows<8 do
            local d1=min(dSky*1.02,d*1.55+.1*Dc)
            table.insert(rows,{d,d1})
            d=d1
        end
        local slabs=0
        local maxSlabs=({8,14,18})[tier]
        for ri,row in ipairs(rows) do
            local da,db=row[1],row[2]
            local width=2*hw(db)*1.35+.3*Dc
            local depth=db-da
            local cols=math.clamp(math.ceil(width/min(MAXP,max(depth*1.6,1))),1,4)
            for ci=1,cols do
                if slabs>=maxSlabs then break end
                local x=(ci-.5)/cols*2-1
                local w=min(MAXP,width/cols*1.12)
                local dz=min(MAXP,depth*1.12)
                local thick=min(MAXP,max(.04*hh(db),.2))
                local mid=E+fh*((da+db)*.5)+rh*(x*width*.5)
                local p=V(mid.X,yF-thick*.5-rng:NextNumber()*.03*hh(da),mid.Z)
                local cf=CFrame.lookAt(p,p+fh)*R((rng:NextNumber()-.5)*.03,(rng:NextNumber()-.5)*.12,(rng:NextNumber()-.5)*.03)
                local col=pal.bottom:Lerp(pal.ink,.25+.35*rng:NextNumber())
                if info.zone<=3 or info.zone==9 or info.zone==10 then col=col:Lerp(pal.sandC,.25+.2*rng:NextNumber()) end
                -- (phase 24) the far seabed melts into the water colour of the back wall at its edge (no slab horizon)
                col=col:Lerp(plan.edgeColor or pal.mid,math.clamp(((da+db)*.5/dSky)^1.3*.95,0,.95))
                plan.stats.tested+=1
                if D.test(ctx,cf,V(w,thick,dz))==0 then
                    table.insert(plan.pieces,{k="B",cf=cf,s=V(w,thick,dz),c=col,n=false,h=0,floor=true})
                    count+=1 slabs+=1
                else plan.stats.rejected+=1 end
            end
        end
    end
    end
    local reserveLife=({20,70,110})[tier]

    -- 3. Far silhouettes near the sky panel (tinted toward the water colour)
    do
        local list=theme.far
        local placed,tries=0,0
        while placed<cap.far and tries<cap.far*5 do
            tries+=1
            local d=dSky*(.7+.25*rng:NextNumber())
            local x=(rng:NextNumber()*2-1)*1.2
            local base=at(d,x)
            local k=(frameBottom(d)<yF and (min(frameTop(d),E.Y+hh(d)*.4)-yF)*(.55+.6*rng:NextNumber()) or hh(d)*(.5+.6*rng:NextNumber()))
            k=max(k,.1)
            local name=pick(rng,list)
            local before=#plan.pieces
            if place(name,base,k,rng:NextNumber()*6.28,{reserve=reserveLife,force=true}) then
                placed+=1
                for i=before+1,#plan.pieces do
                    local pc=plan.pieces[i]
                    if not pc.n then pc.c=shade(pc.c:Lerp(pal.fog,.55),-.12) end
                end
            end
        end
    end

    -- 4. Foreground framing: tall pieces at the frame's sides, in front of the creature
    do
        local list=theme.fg
        local placed,tries=0,0
        while placed<cap.fg and tries<cap.fg*8 do
            tries+=1
            local d=dmin*(.45+.45*rng:NextNumber())
            if d>.15*Dc then
                local side=if placed%2==0 then -1 else 1
                local x=side*(.62+.5*rng:NextNumber())
                local base=at(d,x)
                local reach=frameBottom(d)+(.35+.6*rng:NextNumber())*2*hh(d)
                local k=max(.1,reach-yF)
                if place(pick(rng,list),base,k,rng:NextNumber()*6.28,{reserve=reserveLife}) then placed+=1 end
            end
        end
    end

    -- 5. Mid-ground reefs / forests, beside and behind the creature
    do
        local list=theme.mid
        local placed,tries=0,0
        while placed<cap.mid and tries<cap.mid*6 do
            tries+=1
            local d=dmin*.6+(dSky*.88-dmin*.6)*rng:NextNumber()^.8
            local x=(rng:NextNumber()*2-1)*1.15
            local base=at(d,x)
            local name=pick(rng,list)
            local k=hh(d)*(.12+.32*rng:NextNumber())
            if name=="kelp" or name=="kelpwall" or name=="spire" or name=="tentacle" or name=="column" or name=="goldcolumn" then
                k=max(k,(frameBottom(d)<yF and 0 or (frameBottom(d)-yF))+hh(d)*(.3+.6*rng:NextNumber()))
            end
            if place(name,base,k,rng:NextNumber()*6.28,{reserve=reserveLife}) then placed+=1 end
        end
    end

    -- 6. Floaters in the open water (jellies, orbs, shards, islands, planets)
    if #theme.float>0 then
        local placed,tries=0,0
        while placed<cap.float and tries<cap.float*6 do
            tries+=1
            local d=max(dmax,Dc*.9)+(dSky*.8-max(dmax,Dc*.9))*rng:NextNumber()
            local x=(rng:NextNumber()*2-1)*1.1
            local y=F.focus.Y+hh(d)*(rng:NextNumber()*1.5-.4)
            local k=hh(d)*(.08+.16*rng:NextNumber())
            if place(pick(rng,theme.float),at(d,x,y-.5*k),k,rng:NextNumber()*6.28,{reserve=reserveLife-20}) then placed+=1 end
        end
    end

    -- 7. Schools of small fish swimming loops behind / beside the creature (3 parts a fish)
    do
        local made,tries=0,0
        while made<cap.schools and tries<cap.schools*8 do
            tries+=1
            local d=max(dmax+.15*Dc,Dc*1.05)+(dSky*.7-max(dmax+.15*Dc,Dc*1.05))*rng:NextNumber()
            if d>=dSky*.9 then d=dSky*.6 end
            local x=(rng:NextNumber()*2-1)*.9
            local center=at(d,x,F.focus.Y+hh(d)*(rng:NextNumber()*1.1-.2))
            local radius=hw(d)*(.12+.2*rng:NextNumber())
            local fishL=hh(d)*(.035+.02*rng:NextNumber())
            local n=cap.fish
            if count+n*3>budget then break end
            local a1=rh*radius
            local a2=fh*(radius*.6)+V(0,radius*.15,0)
            local ok=true
            for i=0,15 do
                local th2=i*pi/8
                local p=center+a1*cos(th2)+a2*sin(th2)
                plan.stats.tested+=1
                if D.test(ctx,C(p),V(fishL*2.4,fishL*1.6,fishL*2.4)+V(1,1,1)*radius*.32)~=0 then ok=false break end
            end
            if ok then
                local col=hex(pick(rng,theme.fish))
                local sc={center=center,a1=a1,a2=a2,speed=(if rng:NextNumber()<.5 then -1 else 1)*(.35+.25*rng:NextNumber()),
                    L=fishL,fish={},first=#plan.pieces+1}
                for i=1,n do
                    local ph=i/n*pi*.9+rng:NextNumber()*.2
                    local off=V((rng:NextNumber()-.5),(rng:NextNumber()-.5)*.6,(rng:NextNumber()-.5))*radius*.25
                    table.insert(sc.fish,{phase=ph,off=off,wig=rng:NextNumber()*6})
                    local c2=shade(col,(rng:NextNumber()-.5)*.25)
                    table.insert(plan.pieces,{k="W",cf=C(center),s=V(fishL*.28,fishL*.42,fishL*.62),c=c2,n=false,h=0,fishPart=1})
                    table.insert(plan.pieces,{k="W",cf=C(center),s=V(fishL*.28,fishL*.42,fishL*.45),c=shade(c2,-.15),n=false,h=0,fishPart=2})
                    table.insert(plan.pieces,{k="W",cf=C(center),s=V(fishL*.06,fishL*.4,fishL*.3),c=shade(c2,.2),n=false,h=0,fishPart=3})
                    count+=3
                end
                table.insert(plan.schools,sc)
                made+=1
            end
        end
    end

    -- 8. Light shafts (Beams: no parts) slanting down behind the creature
    do
        local made,tries=0,0
        while made<cap.beams and tries<cap.beams*6 do
            tries+=1
            local d=max(dmax,Dc)+(dSky*.85-max(dmax,Dc))*rng:NextNumber()
            local x=(rng:NextNumber()*2-1)*1.0
            local top=at(d,x,frameTop(d)+hh(d)*.3)
            local foot=at(d*(1.02+.1*rng:NextNumber()),x+(.15+.2*rng:NextNumber()),yF)
            local w0,w1=hh(d)*(.05+.06*rng:NextNumber()),hh(d)*(.18+.18*rng:NextNumber())
            local mid=(top+foot)*.5
            local L=(top-foot).Magnitude
            local cf=CFrame.lookAt(mid,top,fh)
            plan.stats.tested+=1
            if D.test(ctx,cf,V(w1,w1,L))==0 then
                table.insert(plan.beams,{a=top,b=foot,w0=w0,w1=w1,c=pal.rim:Lerp(pal.top,.4)})
                made+=1
            else plan.stats.rejected+=1 end
        end
    end

    -- 9. Emitters: drifting motes in the water behind the creature, bubbles from vents, one biome effect
    do
        local d0=max(dmax,Dc)+.05*Dc
        local d1=max(d0+.2*Dc,dSky*.8)
        local mid=at((d0+d1)*.5,0,F.focus.Y)
        local vol=V(min(MAXP,2*hw(d1)*1.1),min(MAXP,2*hh(d1)*1.1),min(MAXP,d1-d0))
        local unit=hh((d0+d1)*.5)
        local kind=theme.emit
        table.insert(plan.emitters,{kind="motes",cf=CFrame.lookAt(mid,mid+fh),size=vol,unit=unit,c=pal.rim})
        if cap.emit>=2 then
            local vents=plan.vents or {}
            local spots={}
            for _,v in ipairs(vents) do table.insert(spots,v.p) end
            local tries=0
            while #spots<2 and tries<12 do
                tries+=1
                local d=d0+(d1-d0)*rng:NextNumber()
                table.insert(spots,at(d,(rng:NextNumber()*2-1)*.9,yF))
            end
            local made=0
            for _,p in ipairs(spots) do
                if made>=min(2,cap.emit-(if cap.emit>=3 then 2 else 1)) then break end
                local colH=frameTop((p-E):Dot(fh))-p.Y
                local d=(p-E):Dot(fh)
                if colH>0 then
                    local column=CFrame.lookAt(p+V(0,colH*.5,0),p+V(0,colH,0),fh)
                    plan.stats.tested+=1
                    if D.test(ctx,column,V(hh(d)*.12,hh(d)*.12,colH))==0 then
                        local cf=C(p)
                        table.insert(plan.emitters,{kind=if kind=="embers" then "smoke" else "bubbles",cf=cf,size=V(hh(d)*.06,1,hh(d)*.06),unit=hh(d),rise=colH,c=pal.rim})
                        made+=1
                    else plan.stats.rejected+=1 end
                end
            end
        end
        if cap.emit>=3 then
            table.insert(plan.emitters,{kind=kind,cf=CFrame.lookAt(mid,mid+fh),size=vol,unit=unit,c=pal.glowC})
        end
    end
    plan.count=count
    plan.animated=0
    for _,g in ipairs(plan.groups) do plan.animated+=g.n end
    for _,sc in ipairs(plan.schools) do plan.animated+=#sc.fish*3 end
    return plan
end

---------------------------------------------------------------------------------------------------------------
-- One call from Stage (and the offscreen checks): the camera samples, the habitat scale and judgement, the plan.
-- a: {geo, aspect, reduced, perspective, Motion, set (Habitat set: cf0/size0/layer/bandOf/palette/zone), judge
--     (Habitat.judge), uid, tier}
---------------------------------------------------------------------------------------------------------------
function D.prepare(a)
    local set=a.set
    local samples=D.samples(a.geo,a.aspect,a.reduced,a.perspective,a.Motion)
    local ctx=D.context(samples)
    local F=ctx.final
    local f9=a.Motion.sample(a.Motion.duration,a.aspect,a.reduced,a.perspective)
    local plain=V(f9.cx-f9.tx,f9.cy-f9.ty,f9.cz-f9.tz).Magnitude
    local g=D.habitatScale(F.dist,plain,a.geo.span)
    local codes=a.judge(set,g,function(cf,size) return D.test(ctx,cf,size) end)
    -- what stays of the set: fill-around bounds, its deepest point along the view and its floor level
    local fh=V(F.f.X,0,F.f.Z)
    fh=if fh.Magnitude<1e-3 then V(0,0,-1) else fh.Unit
    -- (phase 24) the optional Shell (OceanReveal.Shell) encloses a sphere around the creature that holds every camera
    -- position and the whole creature; used only while small enough for the Play client's render distance
    local shell=nil
    if a.shell then
        local c0=F.cf.Position
        local reach=0
        for _,smp in ipairs(ctx.samples) do
            reach=max(reach,(smp.eye-c0).Magnitude*1.12+8)
            local h=smp.size*.5
            for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
                reach=max(reach,(smp.cf*V(sx*h.X,sy*h.Y,sz*h.Z)-c0).Magnitude*1.05+6)
            end end end
        end
        -- generous enough to keep the authored set (its main body reaches ~70 studs from the stage origin, x g)
        reach=max(reach,min(D.SHELL_MAX,70*g+(c0*V(1,0,1)).Magnitude*.5))
        if reach<=D.SHELL_MAX then
            shell={center=c0,radius=reach,fh=fh}
            -- the scaled set stays inside the shell's reliefs (1.1 R): anything reaching farther goes at the cut
            for i,c in ipairs(set.cf0) do
                if codes[i]==0 and (c.Position*g-c0).Magnitude+set.size0[i].Magnitude*.5*g>1.1*reach then codes[i]=1 end
            end
        end
    end
    local vis,back,lows={},0,{}
    local hidden={0,0}
    for i,c in ipairs(set.cf0) do
        local code=codes[i]
        if code==0 then
            local p=c.Position*g
            local r=set.size0[i].Magnitude*.5*g
            vis[#vis+1]={p=p,r=r}
            back=max(back,(p-F.eye):Dot(fh)+r)
        else hidden[code]+=1 end
        local l=set.layer[i]
        if l=="Stone" or l=="Sides" or l=="Near" then lows[#lows+1]=(c.Position.Y-set.size0[i].Y*.5) end
    end
    table.sort(lows)
    local ground=if #lows>0 then lows[math.max(1,floor(#lows*.2))]*g else -20*g
    local skyNative=(V(0,0,-118*g)-F.eye):Dot(fh)
    local plan=D.plan({zone=set.zone,palette=set.palette,uid=a.uid,tier=a.tier,ctx=ctx,habitat=vis,habBack=back,
        yGround=ground,skyDepth=min(skyNative,3.2*F.dist),shell=shell})
    plan.stats.habitatTouch,plan.stats.habitatView,plan.stats.habitatParts=hidden[1],hidden[2],#set.cf0
    return {ctx=ctx,g=g,codes=codes,plan=plan,distance=F.dist,plain=plain,shell=shell}
end

-- (phase 27) The swim-up before the blink cut: the shot is the bait on its chain and, for big catches, the size
-- cues' silhouette passing behind it / rising from below. A second set, planned by the same planner on the
-- pre-cut cameras, fills the biome around that shot (ground below, rocks / plants at the frame's edges, light
-- from above) and goes at the cut, when the reveal's own set takes over. What it keeps clear, at every sampled
-- moment: in front of the bait (the middle of the frame), just behind the bait, the chain above it and, for a
-- catch with a silhouette (visual length >= 26), the silhouette's whole lane (a band across the frame behind
-- the bait out to the set's water wall, and the column below the bait it rises through).
D.PRE_TIMES={.6,1.4,2.2,3.0,3.8,4.6,5.3}
function D.preSamples(a)
    local out={}
    local L=(a.geo and a.geo.span) or 0
    local big=L>=26
    for _,t in ipairs(D.PRE_TIMES) do
        local f=a.Motion.sample(t,a.aspect,a.reduced,a.perspective)
        local eye,focus,fov=D.view(a.geo,t,f,a.aspect,a.Motion.ease)
        local look=(focus-eye).Unit
        local right=look:Cross(UP)
        right=if right.Magnitude<1e-4 then V(1,0,0) else right.Unit
        local up=right:Cross(look)
        local tv=math.tan(math.rad(fov)*.5)
        local th=tv*a.aspect
        local bait=V(f.bx,f.by,f.bz)
        local dB=max((bait-eye):Dot(look),3)
        -- the set's water wall (stage z -118) along this view
        local dW=dB+60
        if look.Z<-.2 then dW=math.clamp((-118-eye.Z)/look.Z,dB+20,dB+160) end
        local function add(d0,d1,x0,x1,y0,y1,occl,lane)
            local cx,cy=(x0+x1)*.5*th*d1,(y0+y1)*.5*tv*d1
            local p=eye+look*((d0+d1)*.5)+right*cx+up*cy
            local size=V(max((x1-x0)*th*d1,.5),max((y1-y0)*tv*d1,.5),max(d1-d0,.5))
            table.insert(out,{eye=eye,focus=focus,fov=fov,aspect=a.aspect,cf=CFrame.fromMatrix(p,right,up,-look),size=size,occl=occl,t=t,lane=lane})
        end
        add(dB,math.min(dB+25,dW),-.3,.3,-.35,.35,false)        -- just behind the bait
        add(dB-2,dB+2,-.08,.08,0,1.15,false)                     -- the chain
        if big then
            -- Cues runs the pass ~8 + .55 L and the rise ~4 + .12 L behind the bait (body thickness and its own
            -- refit margin added); the ground and rocks may stand behind those lanes, never in them
            add(dB,math.min(dB+18+.85*L,dW),-1.15,1.15,-.38,.38,false,true)   -- the silhouette's pass lane
            add(dB,math.min(dB+14+.42*L,dW),-.32,.32,-1.15,.2,false)          -- its rise column
        end
        add(dB-1.5,dB+1.5,-.38,.38,-.45,.55,true)               -- the middle of the frame at the bait (sight lines)
    end
    -- the planner composes on its last sample: the middle of the swim-up (t = 3.0), not the push-in before the cut
    for i,s in ipairs(out) do
        if s.occl and s.t==3.0 then table.insert(out,table.remove(out,i)) break end
    end
    return out
end
-- The swim-up set (phase 27b): the camera is deep inside the biome before the cut. The authored set's flat water
-- wall (stage z -118) is hidden while this set shows (Stage), and the biome goes on behind it:
--   BELOW  terraces of seabed stepping down into the distance, with the biome's ground cover on them
--   ABOVE  arches across the top of the frame, rock / crystal masses hanging in, a bright surface glow and rays
--   AROUND reef walls at the sides and a far wall at the back, all graded into the water colour with distance
--   LIFE   a drifting school (tiers 2-3), motes / plankton, a bubble column
-- Everything stays within REACH of every swim-up eye (Play's draw distance) and is checked against the protected
-- lanes (in front of the bait, the chain, the silhouette's pass lane and rise column). Budget: 90% of the tier cap.
-- The camera-following water box (D.follow) is the set's own: always the camera +- SAFE.
function D.preparePre(a,main)
    local set=a.set
    local ctx=D.context(D.preSamples(a))
    local F=ctx.final
    local tier=math.clamp(a.tier or 3,1,3)
    local cap=D.CAP[tier]
    local budget=floor(cap.parts*.9)
    local rng=Random.new(D.seed(tostring(a.uid or "").."/pre")+set.zone*131)
    local pal,theme=paletteOf(set.zone,set.palette)
    local plan={pieces={},groups={},schools={},emitters={},beams={},sky={},stats={tested=0,rejected=0,clusters=0},tier=tier,
        zone=set.zone,palette=pal,pre=true}
    local E=F.eye
    local fh=V(F.f.X,0,F.f.Z)
    fh=if fh.Magnitude<1e-3 then V(0,0,-1) else fh.Unit
    local rh=fh:Cross(UP).Unit
    local tv,th=F.tanv,F.tanh
    local s=max(F.dist*tv,4)
    local pitch=math.asin(math.clamp(F.f.Y,-1,1))
    local tTop,tBot=math.tan(pitch+math.atan(tv)),math.tan(pitch-math.atan(tv))
    local function frameTop(d) return E.Y+d*tTop end
    local function frameBottom(d) return E.Y+d*tBot end
    local REACH=440
    local eyes={}
    for _,smp in ipairs(ctx.samples) do if smp.occl then eyes[#eyes+1]=smp.eye end end
    if #eyes==0 then eyes[1]=E end
    local function reach(p,r)
        for _,e in ipairs(eyes) do if (p-e).Magnitude+r>REACH then return false end end
        return true
    end
    -- the water's colour by height (the following box is graded the same way): far pieces melt into it
    local lineY=E.Y
    local function waterAt(y)
        if y>=lineY then return pal.mid:Lerp(pal.top,math.clamp((y-lineY)/260,0,1)) end
        return pal.mid:Lerp(pal.bottom,math.clamp((lineY-y)/240,0,1))
    end
    local function fade(c,p)
        if type(c)=="string" then c=hex(c) end -- (28b) a prefab may hand a hex colour
        if typeof(c)~="Color3" then return c end
        local k=math.clamp(((p-E).Magnitude-30)/360,0,1)
        return c:Lerp(waterAt(p.Y),k^1.2*.55)
    end
    plan.box={back0=-4000,d=4000,halfW=4000,top=E.Y+4000,bottom=E.Y-4000,base=V(E.X,0,E.Z),fh=fh,rh=rh,
        lineY=lineY,band0=lineY-240,band1=lineY+260,need=0}
    for _=1,6 do table.insert(plan.sky,{cf=CFrame.new(E),size=V(4,4,1),kind="top"}) end
    -- the authored set before the cut (scale 1): ground pieces keep clear of it
    local hab={}
    for i,c in ipairs(set.cf0) do hab[#hab+1]={p=c.Position,r=set.size0[i].Magnitude*.5} end
    local function nearSet(p,r)
        for _,hb in ipairs(hab) do
            if (hb.p-p).Magnitude<hb.r*.75+r then return true end
        end
        return false
    end
    -- giants: the ground stays under the silhouette's pass lane
    local laneLow,big=huge,false
    for _,smp in ipairs(ctx.samples) do
        if smp.lane then
            big=true
            local h=smp.pad or smp.size*.5
            for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do for _,sz in ipairs({-1,1}) do
                laneLow=min(laneLow,(smp.cf*V(sx*h.X,sy*h.Y,sz*h.Z)).Y)
            end end end
        end
    end
    local yG=min(F.focus.Y-2.2*s,frameBottom(70)+.25*s)
    if big then yG=min(yG,laneLow-.3*s) end
    yG=max(yG,F.focus.Y-6*s)
    local count=0
    local function test(cf,size)
        plan.stats.tested+=1
        if D.test(ctx,cf,size)~=0 then plan.stats.rejected+=1 return false end
        return true
    end
    local function put(pc)
        if not pc.n then pc.c=fade(pc.c,pc.cf.Position) end
        table.insert(plan.pieces,pc)
        count+=1
    end
    local function block(cf,size,col,neon,tr,far)
        if count>=budget then return false end
        if size.X>MAXP or size.Y>MAXP or size.Z>MAXP then return false end
        if not reach(cf.Position,if far then 0 else size.Magnitude*.5) then return false end
        if not test(cf,size) then return false end
        put({k="B",cf=cf,s=size,c=col,n=neon==true,h=0,tr=tr})
        return true
    end
    local function place(name,base,k,yaw,hang,free)
        local fn=P[name]
        if not fn then return false end
        local pl=pal -- (28b) column / goldcolumn / ruin / arch read pal.stone as Color3 values, as in the main planner
        if STONE_COLOR3[name] and pal.stoneC then pl=table.clone(pal) pl.stone=pal.stoneC end
        local pieces=fn(rng,pl,theme)
        if count+#pieces>budget then return false end
        local pivot=C(base)*R(0,yaw,0)
        if hang then pivot=pivot*R(0,0,pi) end -- hanging from above: the prefab grows downwards
        if not hang and not free and nearSet(base+V(0,k*.5,0),k*.45) then return false end
        local out={}
        for _,pc in ipairs(pieces) do
            local rel=C(pc.cf.Position*k)*pc.cf.Rotation
            local size=pc.s*k
            if size.X>MAXP or size.Y>MAXP or size.Z>MAXP then return false end
            local cf=pivot*rel
            if not reach(cf.Position,min(size.Magnitude*.25,30)) then return false end
            if not test(cf,size) then return false end
            out[#out+1]={k=pc.k,cf=cf,s=size,c=pc.c,n=pc.n,h=pc.h}
        end
        for _,pc in ipairs(out) do put(pc) end
        plan.stats.clusters+=1
        return true
    end
    local function choose(list) return list[rng:NextInteger(1,#list)] end
    local function depthPoint(d,lat,y)
        local p=E+fh*d+rh*(lat*th*d)
        return V(p.X,y,p.Z)
    end
    local function viewCF(p,jit) return CFrame.lookAt(p,p+fh)*R(0,(rng:NextNumber()-.5)*(jit or .25),0) end
    local function rock() return pal.rock:Lerp(pal.rockDark,rng:NextNumber()) end
    local nS=({.6,1,1.4})[tier]
    local function n(x) return max(1,floor(x*nS+.5)) end
    local dWall=if fh.Z<-.2 then math.clamp((-118-E.Z)/fh.Z,60,260) else 140
    local dFar=min(REACH-60,dWall+250)
    local fars=theme.far or {"pillar"}
    local fgs=theme.fg or {"pillar"}
    local mids=theme.mid or {"rocks"}
    local function groundAt(d,terr)
        local y=yG
        for _,tr in ipairs(terr) do if d>=tr.d0 then y=tr.y end end
        return y
    end

    -- 1. BELOW: terraces stepping down into the distance (gaps between the slabs show the next one)
    local terr={}
    local rows=({3,4,5})[tier]
    local stepH=max(.5*s,6)
    local lowY=yG
    for r=1,rows do
        local d0=dWall*.8+(dFar-dWall*.8)*(r-1)/rows
        local d1=dWall*.8+(dFar-dWall*.8)*r/rows
        local dm=(d0+d1)*.5
        local sd=dm*tv
        local y=max(yG-r*stepH,frameBottom(dm)+.16*sd)
        if y<=F.focus.Y-.3*sd then
            local nSeg=if tier==1 then 2 else 3
            local width=2*th*dm*1.6
            for j=1,nSeg do
                local segW=width/nSeg*(.78+.2*rng:NextNumber())
                local lat=(-1+(2*j-1)/nSeg)*1.6
                local thick=stepH*(1.8+.8*rng:NextNumber())
                local col=pal.bottom:Lerp(pal.ink,.1+.2*rng:NextNumber())
                if pal.sandC then col=col:Lerp(pal.sandC,.4) end
                block(viewCF(depthPoint(dm,lat,y-thick*.5)),V(segW,thick,(d1-d0)*1.08),col,false,nil,true)
            end
            table.insert(terr,{d0=d0,d1=d1,d=dm,y=y})
            lowY=min(lowY,y)
        end
    end
    plan.yFloor=lowY-stepH*2.5
    -- the far wall at the back (first: it is what the gaps and the silhouette's pass read against): a ridge of
    -- faceted rock across the whole view, rising to about the frame's middle, then the biome's own far prefabs
    do
        local nR=if tier==1 then 4 else 6
        local d=dFar*.97
        local sd=d*tv
        local width=2*th*d*1.5
        local yFoot=groundAt(d,terr)-stepH
        for j=1,nR do
            local lat=(-1+(2*j-1)/nR)*1.5
            local topY=F.focus.Y+sd*(-.25+.6*rng:NextNumber())
            local hgt=topY-yFoot
            if hgt>sd*.2 then
                block(viewCF(depthPoint(d+(rng:NextNumber()-.5)*sd*.3,lat,yFoot+hgt*.5),.5)*R((rng:NextNumber()-.5)*.15,0,(rng:NextNumber()-.5)*.2),
                    V(width/nR*1.25,hgt,sd*.5),rock(),false,nil,true)
            end
        end
    end
    do
        local made=0
        for _=1,n(4)*4 do
            if made>=n(4) then break end
            local d=dFar*(.78+.14*rng:NextNumber())
            local sd=d*tv
            if place(choose(fars),depthPoint(d,(rng:NextNumber()*2-1)*1.2,groundAt(d,terr)),sd*(.9+.7*rng:NextNumber()),
                rng:NextNumber()*2*pi,false,true) then made+=1 end
        end
    end

    -- 2. ABOVE: arches over the top of the frame (a lintel across, a leg each side)
    local arches=if tier==1 then {dWall*.75,dFar*.85} else {dWall*.6,dWall*1.25,dFar*.9}
    for _,d in ipairs(arches) do
        local sd=d*tv
        local yTop=frameTop(d)
        local col=rock()
        if block(viewCF(depthPoint(d,0,yTop+sd*.1),.1),V(2*th*d*1.45,sd*.45,sd*.45),col) then
            local yFoot=groundAt(d,terr)
            local hgt=yTop+sd*.3-yFoot
            for side=-1,1,2 do
                block(viewCF(depthPoint(d,side*1.22,(yTop+sd*.3+yFoot)*.5),.2),V(sd*.42,hgt,sd*.42),rock())
            end
        end
    end
    -- rock / crystal masses hanging in from above
    local hangs={"rocks","ledge","pillar","rocks",fgs[1]}
    for i=1,n(6)*3 do
        if plan.stats.hung and plan.stats.hung>=n(6) or count>=budget*.6 then break end
        local d=40+(dFar-40)*rng:NextNumber()
        local sd=d*tv
        local base=depthPoint(d,(rng:NextNumber()*2-1)*1.35,frameTop(d)+sd*(.05+.35*rng:NextNumber()))
        if place(choose(hangs),base,sd*(if big then .4+.4*rng:NextNumber() else .6+.6*rng:NextNumber()),rng:NextNumber()*2*pi,true,true) then
            plan.stats.hung=(plan.stats.hung or 0)+1
        end
    end
    -- the bright surface beyond them, and rays coming down through the gaps
    local yGlow=max(frameTop(dFar*.6)+.25*dFar*.6*tv,E.Y+90)
    local glowC=(pal.glowC or pal.top):Lerp(Color3.new(1,1,1),.35):Lerp(pal.top,.4)
    do
        local p=depthPoint(dFar*.5,0,yGlow)
        if (p-E).Magnitude<REACH-60 then
            block(CFrame.new(p)*R(0,math.atan2(-fh.X,-fh.Z),0),V(min(2*th*dFar*1.7,1400),1,min(dFar*1.2,1400)),glowC,true,.25,true)
        end
    end
    for _=1,n(5)*3 do
        if (plan.stats.rays or 0)>=n(5) or count>=budget then break end
        local d=dWall*.5+(dFar-dWall*.5)*rng:NextNumber()
        local low=F.focus.Y+.55*tv*d
        local len=yGlow-low
        if len>s then
            local w=d*tv*(.12+.12*rng:NextNumber())
            local p=depthPoint(d,(rng:NextNumber()*2-1)*1.1,yGlow-len*.5)
            local cf=CFrame.new(p)*R(0,rng:NextNumber()*pi,0)*R(0,0,.15+.12*rng:NextNumber())
            if block(cf,V(w,len,w*.3),glowC,true,.84) then plan.stats.rays=(plan.stats.rays or 0)+1 end
        end
    end

    -- 3. AROUND: reef walls at the sides, a far wall at the back
    for side=-1,1,2 do
        local made=0
        for _=1,n(3)*4 do
            if made>=n(3) or count>=budget*.7 then break end
            local d=dWall*.5+(dFar-dWall*.5)*rng:NextNumber()
            local sd=d*tv
            if place(choose(if rng:NextNumber()<.6 then fars else fgs),depthPoint(d,side*(1.1+.5*rng:NextNumber()),groundAt(d,terr)),
                sd*(1.3+.9*rng:NextNumber()),rng:NextNumber()*2*pi,false,d>dWall) then made+=1 end
        end
    end
    -- ground cover on the terraces (the biome's own mid-layer: corals, kelp, vents, crystals, ruins ...)
    for _,tr in ipairs(terr) do
        local made=0
        for _=1,n(3)*3 do
            if made>=n(3) or count>=budget*.9 then break end
            local sd=tr.d*tv
            if place(choose(mids),depthPoint(tr.d0+(tr.d1-tr.d0)*rng:NextNumber(),(rng:NextNumber()*2-1)*1.5,tr.y),
                sd*(.35+.35*rng:NextNumber()),rng:NextNumber()*2*pi,false,true) then made+=1 end
        end
    end

    -- 4. the near ground under the authored ledges (the pillars stand in it)
    local cell=max(4*s,24)*(if tier==1 then 1.5 else 1)
    local near0=count
    local nearCap=floor(budget*.12)
    local zFar=-118+cell*.4
    local half=max(th*(E.Z+118)*1.3,3*cell)
    local nz=math.clamp(math.ceil((E.Z+cell-zFar)/cell),1,5)
    local nx=math.clamp(math.ceil(2*half/cell),2,8)
    for iz=0,nz-1 do
        for ix=0,nx-1 do
            if count-near0>=nearCap or count>=budget then break end
            local x=-half+(ix+.5)*(2*half/nx)+(rng:NextNumber()-.5)*cell*.25
            local z=zFar+(iz+.5)*((E.Z+cell-zFar)/nz)+(rng:NextNumber()-.5)*cell*.25
            local thick=max(.15*s,1)
            local cf=CFrame.new(x,yG-thick*.5,z)*R(0,(rng:NextNumber()-.5)*.5,0)
            local col=pal.bottom:Lerp(pal.ink,.2+.25*rng:NextNumber())
            if pal.sandC then col=col:Lerp(pal.sandC,.35) end
            if count<budget and reach(cf.Position,0) and test(cf,V(2*half/nx*1.12,thick,(E.Z+cell-zFar)/nz*1.12)) then
                put({k="B",cf=cf,s=V(2*half/nx*1.12,thick,(E.Z+cell-zFar)/nz*1.12),c=col,n=false,h=0,floor=true})
            end
        end
    end
    -- near reef with what is left
    for _=1,30 do
        if count>=budget then break end
        local d=s*1.5+rng:NextNumber()*(dWall-s*1.5)
        place(choose(mids),depthPoint(d,(rng:NextNumber()*2-1)*1.3,yG),s*(.7+.7*rng:NextNumber()),rng:NextNumber()*2*pi)
    end

    -- 5. LIFE: a drifting school (animated tiers), motes, a bubble column
    if cap.animate and count+cap.fish*3<=budget+cap.fish*3 then
        for _=1,6 do
            local d=dWall*(.5+.6*rng:NextNumber())
            local sd=d*tv
            local center=depthPoint(d,(if rng:NextNumber()<.5 then -1 else 1)*(.55+.3*rng:NextNumber()),F.focus.Y+sd*(.25+.4*rng:NextNumber()))
            local radius=th*d*(.12+.1*rng:NextNumber())
            local fishL=sd*(.05+.02*rng:NextNumber())
            local a1=rh*radius
            local a2=fh*(radius*.6)+V(0,radius*.15,0)
            local ok=true
            for i=0,15 do
                local p=center+a1*math.cos(i*pi/8)+a2*math.sin(i*pi/8)
                plan.stats.tested+=1
                if D.test(ctx,C(p),V(fishL*2.4,fishL*1.6,fishL*2.4)+V(1,1,1)*radius*.32)~=0 then ok=false break end
            end
            if ok then
                local col=hex(choose(theme.fish or {"FFFFFF"}))
                local sc={center=center,a1=a1,a2=a2,speed=(if rng:NextNumber()<.5 then -1 else 1)*(.3+.2*rng:NextNumber()),
                    L=fishL,fish={},first=#plan.pieces+1}
                for i=1,cap.fish do
                    table.insert(sc.fish,{phase=i/cap.fish*pi*.9+rng:NextNumber()*.2,
                        off=V(rng:NextNumber()-.5,(rng:NextNumber()-.5)*.6,rng:NextNumber()-.5)*radius*.25,wig=rng:NextNumber()*6})
                    local c2=shade(col,(rng:NextNumber()-.5)*.25)
                    table.insert(plan.pieces,{k="W",cf=C(center),s=V(fishL*.28,fishL*.42,fishL*.62),c=c2,n=false,h=0,fishPart=1})
                    table.insert(plan.pieces,{k="W",cf=C(center),s=V(fishL*.28,fishL*.42,fishL*.45),c=shade(c2,-.15),n=false,h=0,fishPart=2})
                    table.insert(plan.pieces,{k="W",cf=C(center),s=V(fishL*.06,fishL*.4,fishL*.3),c=shade(c2,.2),n=false,h=0,fishPart=3})
                    count+=3
                end
                table.insert(plan.schools,sc)
                break
            end
        end
    end
    do
        local d0,d1=max(dWall*.4,60),dFar*.7
        local mid=depthPoint((d0+d1)*.5,0,F.focus.Y)
        local unit=(d0+d1)*.5*tv
        table.insert(plan.emitters,{kind="motes",cf=CFrame.lookAt(mid,mid+fh),size=V(min(MAXP,2*th*d1*1.1),min(MAXP,2*tv*d1*1.1),d1-d0),unit=unit,c=pal.rim})
        if cap.emit>=2 and #terr>0 then
            local tr=terr[1]
            local sd=tr.d*tv
            local p=depthPoint(tr.d,(if rng:NextNumber()<.5 then -1 else 1)*(.6+.3*rng:NextNumber()),tr.y+1)
            table.insert(plan.emitters,{kind="bubbles",cf=CFrame.new(p),size=V(sd*.15,1,sd*.15),unit=sd,rise=sd*3,c=pal.rim})
        end
    end
    plan.stats.parts=count
    return {ctx=ctx,plan=plan}
end


---------------------------------------------------------------------------------------------------------------
-- Animation (pure maths: frames for animated pieces at elapsed time t). Returns parallel lists idx, cfs.
---------------------------------------------------------------------------------------------------------------
function D.pose(plan,t,limit,out,push)
    out=out or {idx={},cf={}}
    table.clear(out.idx) table.clear(out.cf)
    local n=0
    -- schools first: they read best as life
    for _,sc in ipairs(plan.schools) do
        for i,f in ipairs(sc.fish) do
            if n+3>limit then return out end
            local a=t*sc.speed+f.phase
            local p=sc.center+sc.a1*cos(a)+sc.a2*sin(a)+f.off
            local vel=(-sc.a1*sin(a)+sc.a2*cos(a))*sc.speed
            if vel.Magnitude<1e-4 then vel=V(1,0,0) end
            local frame=CFrame.lookAt(p,p+vel)
            local L=sc.L
            local wig=sin(t*9+f.wig)*.35
            local base=sc.first+(i-1)*3
            out.idx[n+1]=base out.cf[n+1]=frame*C(0,0,-L*.18)*R(0,0,0)
            out.idx[n+2]=base+1 out.cf[n+2]=frame*C(0,0,L*.28)*R(0,pi,0)
            out.idx[n+3]=base+2 out.cf[n+3]=frame*C(0,0,L*.55)*R(0,wig,0)*R(0,pi,0)
            n+=3
        end
    end
    for _,g in ipairs(plan.groups) do
        if n+g.n>limit then break end
        local w=t*g.speed+g.phase
        local pv
        if g.kind=="sway" then
            local a=g.amp*sin(w)
            local b=g.amp*.6*sin(w*.73+1.1)
            if push and push.k>0 then
                -- (phase 22, Cues) lean away from a massive catch, within the planned sway range
                local dx,dz=g.pivot.X-push.x,g.pivot.Z-push.z
                local l=sqrt(dx*dx+dz*dz)
                if l>1e-3 then
                    local k=math.clamp(push.k,0,1)
                    a=a*(1-k)-k*g.amp*dx/l
                    b=b*(1-k)+k*g.amp*.6*dz/l
                end
            end
            for j=0,g.n-1 do
                local pc=plan.pieces[g.first+j]
                n+=1
                out.idx[n]=g.first+j
                out.cf[n]=g.pivot*R(b*pc.h,0,a*pc.h)*pc.rel
            end
        else
            pv=g.pivot*C(0,g.amp*sin(w),0)*R(0,.08*sin(w*.5),0)
            for j=0,g.n-1 do
                local pc=plan.pieces[g.first+j]
                n+=1
                out.idx[n]=g.first+j
                out.cf[n]=pv*pc.rel
            end
        end
    end
    return out
end

---------------------------------------------------------------------------------------------------------------
-- Instances: one pooled set of parts reused by every reveal (like Habitat's idle set)
---------------------------------------------------------------------------------------------------------------
local idle
local function newPart(cls)
    local p=Instance.new(cls)
    p.Anchored=true
    p.CanCollide=false
    p.CanQuery=false
    p.CanTouch=false
    p.CastShadow=false
    p.TopSurface=Enum.SurfaceType.Smooth
    p.BottomSurface=Enum.SurfaceType.Smooth
    return p
end
local function alive(h)
    if not h then return false end
    return (pcall(function() h.root.Name=h.root.Name h.bin.Parent=h.root end))
end
local function newHandle()
    local root=Instance.new("Model")
    root.Name="Dressing"
    local bin=Instance.new("Folder")
    bin.Name="Pool"
    bin.Parent=root
    return {root=root,bin=bin,parts={Part={},WedgePart={}},sky={},emit={},beams={},rig=nil}
end
local function take(h,cls,i)
    local list=h.parts[cls]
    local p=list[i]
    if not p then p=newPart(cls) list[i]=p end
    return p
end
local SKY_FACE=Enum.NormalId and Enum.NormalId.Back
local function skyTile(h,i)
    local t=h.sky[i]
    if t then return t end
    local p=newPart("Part")
    p.Name="Water horizon"
    p.Material=Enum.Material.Neon
    local panel=Instance.new("SurfaceGui")
    panel.Face=Enum.NormalId.Back
    panel.SizingMode=Enum.SurfaceGuiSizingMode.FixedSize
    panel.CanvasSize=Vector2.new(512,512)
    panel.LightInfluence=0
    panel.Parent=p
    local fill=Instance.new("Frame")
    fill.Size=UDim2.fromScale(1,1)
    fill.BackgroundColor3=Color3.new(1,1,1)
    fill.BorderSizePixel=0
    fill.Parent=panel
    local grad=Instance.new("UIGradient")
    grad.Rotation=90
    grad.Parent=fill
    t={part=p,fill=fill,grad=grad}
    h.sky[i]=t
    return t
end
local function rigPart(h)
    if h.rig then return h.rig end
    local p=newPart("Part")
    p.Name="DressingRig"
    p.Transparency=1
    p.Size=Vector3.new(.2,.2,.2)
    h.rig=p
    return p
end
local function emitterAt(h,i)
    local e=h.emit[i]
    if e then return e end
    local p=newPart("Part")
    p.Name="DressingWater"
    p.Transparency=1
    local pe=Instance.new("ParticleEmitter")
    pe.Enabled=false
    pe.Parent=p
    e={part=p,pe=pe}
    h.emit[i]=e
    return e
end
local function beamAt(h,i)
    local b=h.beams[i]
    if b then return b end
    local rig=rigPart(h)
    local a0,a1=Instance.new("Attachment"),Instance.new("Attachment")
    a0.Parent=rig a1.Parent=rig
    local beam=Instance.new("Beam")
    beam.Attachment0,beam.Attachment1=a0,a1
    beam.FaceCamera=true
    beam.Segments=1
    beam.LightEmission=1
    beam.LightInfluence=0
    beam.Enabled=false
    beam.Parent=rig
    b={a0=a0,a1=a1,beam=beam}
    h.beams[i]=b
    return b
end
local NS=NumberSequence.new
local NK=NumberSequenceKeypoint.new
local function setEmitter(pe,e,reduced)
    local u=e.unit
    pe.LightEmission=1
    pe.LightInfluence=0
    pe.Rotation=NumberRange.new(0,360)
    pe.RotSpeed=NumberRange.new(-20,20)
    pe.TimeScale=if reduced then .25 else 1
    pe.Drag=0
    if e.kind=="bubbles" or e.kind=="smoke" then
        local rise=e.rise or u
        local life=4
        pe.EmissionDirection=Enum.NormalId.Top
        pe.Speed=NumberRange.new(rise/life*.8,rise/life*1.1)
        pe.Lifetime=NumberRange.new(life*.8,life)
        pe.SpreadAngle=Vector2.new(6,6)
        pe.Acceleration=Vector3.zero
        pe.Rate=if e.kind=="smoke" then 5 else 7
        if e.kind=="smoke" then
            pe.Color=ColorSequence.new(Color3.fromHex("FFDB53"),Color3.fromHex("5A2A35"))
            pe.Size=NS({NK(0,u*.02),NK(1,u*.09)})
            pe.Transparency=NS({NK(0,.4),NK(.7,.75),NK(1,1)})
            pe.LightEmission=.6
        else
            pe.Color=ColorSequence.new(Color3.new(1,1,1),e.c)
            pe.Size=NS({NK(0,u*.008),NK(1,u*.018)})
            pe.Transparency=NS({NK(0,.35),NK(.8,.5),NK(1,1)})
        end
        pe.Shape=Enum.ParticleEmitterShape.Box
    else
        pe.Shape=Enum.ParticleEmitterShape.Box
        pe.ShapeStyle=Enum.ParticleEmitterShapeStyle.Volume
        pe.EmissionDirection=Enum.NormalId.Top
        pe.SpreadAngle=Vector2.new(180,180)
        local life=8
        pe.Lifetime=NumberRange.new(life*.7,life)
        local drift=u*.015
        pe.Speed=NumberRange.new(drift*.3,drift)
        pe.Acceleration=Vector3.zero
        local col=e.c
        local size,rate,tr=u*.006,22,.45
        if e.kind=="embers" then col=Color3.fromHex("FF9F43") pe.Acceleration=Vector3.new(0,u*.01,0) size,rate=u*.005,16
        elseif e.kind=="snow" then col=Color3.fromHex("F2FCFF") pe.Acceleration=Vector3.new(0,-u*.006,0) size,rate=u*.007,20
        elseif e.kind=="sparkle" then col=Color3.fromHex("FFF3C4") size,rate,tr=u*.008,14,.3
        elseif e.kind=="plankton" then size,rate=u*.005,24
        elseif e.kind=="dust" or e.kind=="sun" then col=e.c:Lerp(Color3.new(1,1,1),.4) size,rate=u*.005,14 end
        pe.Color=ColorSequence.new(col)
        pe.Size=NS({NK(0,0),NK(.2,size),NK(.8,size),NK(1,0)})
        pe.Transparency=NS({NK(0,1),NK(.2,tr),NK(.8,tr),NK(1,1)})
        pe.Rate=rate
    end
end
-- Build a plan into pooled instances (unparented until D.show). origin = the stage's ORIGIN CFrame.
function D.build(plan,origin,reduced)
    local h=idle
    idle=nil
    if not alive(h) then h=newHandle() end
    h.plan=plan
    h.origin=origin
    h.followKey=nil
    h.reduced=reduced==true
    h.used={Part=0,WedgePart=0}
    h.list={}
    local MAT_N,MAT_S=Enum.Material.Neon,Enum.Material.SmoothPlastic
    for i,pc in ipairs(plan.pieces) do
        local cls=if pc.k=="W" then "WedgePart" else "Part"
        h.used[cls]+=1
        local p=take(h,cls,h.used[cls])
        if cls=="Part" then
            p.Shape=if pc.k=="S" then Enum.PartType.Ball elseif pc.k=="Y" then Enum.PartType.Cylinder else Enum.PartType.Block
        end
        p.Size=pc.s
        p.CFrame=origin*pc.cf
        p.Color=pc.c
        p.Material=if pc.n then MAT_N else MAT_S
        p.Transparency=pc.tr or 0
        p.Name=if pc.floor then "Seabed" elseif pc.fishPart then "Fish" else "Dressing"
        p.Parent=h.root
        h.list[i]=p
    end
    for cls,list in pairs(h.parts) do
        for i=h.used[cls]+1,#list do list[i].Parent=h.bin end
    end
    h.bin.Parent=nil
    -- sky
    for i,sk in ipairs(plan.sky) do
        local t=skyTile(h,i)
        t.part.Size=sk.size
        t.part.CFrame=origin*sk.cf
        t.part.Parent=h.root
        local pal=plan.boxPal or plan.palette
        local q=ColorSequenceKeypoint.new
        local BK=plan.boxKeys
        if BK then
            -- (phase 24 shell) backstop box: the shell's latitude colours, so a gap in the shell reads as its water
            local function latCol(lat)
                local k=BK.keys
                if lat<=k[1][1] then return k[1][2] end
                for j=2,#k do
                    if lat<=k[j][1] then return k[j-1][2]:Lerp(k[j][2],(lat-k[j-1][1])/(k[j][1]-k[j-1][1])) end
                end
                return k[#k][2]
            end
            if sk.kind=="grad" then
                local y1=sk.cf.Position.Y+sk.size.Y*.5
                local hgt=sk.size.Y
                local keys={}
                for j=0,15 do
                    local y=y1-hgt*j/15
                    keys[#keys+1]=q(j/15,latCol(math.deg(math.atan2(y-BK.cY,BK.H))))
                end
                t.grad.Color=ColorSequence.new(keys)
                -- the Neon part shows (before the SurfaceGui draws, and on its rims): keep it a dim water blue
                local c0=latCol(0)
                t.part.Color=Color3.new(c0.R*.6,c0.G*.6,c0.B*.6)
            else
                local c=latCol(if sk.kind=="top" then 60 else -60)
                t.grad.Color=ColorSequence.new(c)
                t.part.Color=Color3.new(c.R*.6,c.G*.6,c.B*.6)
            end
        elseif sk.kind=="grad" then
            local a,b,l=sk.stop0,sk.stop1,sk.lineAt
            a=math.clamp(a,0,l-.002) b=math.clamp(b,l+.002,1)
            local keys={q(0,pal.top)}
            if a>.001 then table.insert(keys,q(a,pal.top)) end
            table.insert(keys,q(l,pal.mid))
            if b<.999 then table.insert(keys,q(b,pal.bottom)) end
            table.insert(keys,q(1,pal.bottom))
            t.grad.Color=ColorSequence.new(keys)
            t.part.Color=pal.mid
        else
            local c=if sk.kind=="top" then pal.top else pal.bottom
            t.grad.Color=ColorSequence.new(c)
            t.part.Color=c
        end
    end
    for i=#plan.sky+1,#h.sky do h.sky[i].part.Parent=nil end
    -- emitters
    for i,e in ipairs(plan.emitters) do
        local x=emitterAt(h,i)
        x.part.Size=Vector3.new(math.clamp(e.size.X,.2,MAXP),math.clamp(e.size.Y,.2,MAXP),math.clamp(e.size.Z,.2,MAXP))
        x.part.CFrame=origin*e.cf
        setEmitter(x.pe,e,reduced)
        x.pe.Enabled=false
        x.part.Parent=h.root
        x.kind=e.kind
    end
    for i=#plan.emitters+1,#h.emit do h.emit[i].pe.Enabled=false h.emit[i].part.Parent=nil end
    -- beams
    local rig=rigPart(h)
    rig.CFrame=origin
    rig.Parent=h.root
    for i,b in ipairs(plan.beams) do
        local x=beamAt(h,i)
        x.a0.WorldPosition=(origin*b.a)
        x.a1.WorldPosition=(origin*b.b)
        x.beam.Width0,x.beam.Width1=b.w0,b.w1
        x.beam.Color=ColorSequence.new(b.c)
        x.beam.Transparency=NS({NK(0,1),NK(.18,.86),NK(.65,.9),NK(1,1)})
        x.beam.Enabled=true
    end
    for i=#plan.beams+1,#h.beams do h.beams[i].beam.Enabled=false end
    h.cfs={}
    h.parts_={}
    h.frame={idx={},cf={}}
    h.limit=if plan.tier and D.CAP[plan.tier].animate and not h.reduced then D.ANIMATED[plan.tier] else 0
    -- settle animated pieces at the reveal pose (t = 9 s) so a frozen set still looks composed
    local f=D.pose(plan,9,math.huge,h.frame)
    for j,i in ipairs(f.idx) do h.list[i].CFrame=origin*f.cf[j] end
    return h
end
-- (phase 27) In Play the engine stops drawing far geometry (the render distance falls with the graphics quality
-- and the frame rate; Studio's lowest level dropped 1431-stud walls ~780 studs out, phones go lower). Every frame
-- after the cut the water box becomes its intersection with a box of half size SAFE around the camera: the six
-- walls are re-placed on that box's faces, so no wall is ever farther than SAFE (plus the creature's own reach)
-- and the place's sky can never show. The walls keep the box's colours by height (re-graded only when moved).
D.SAFE=420
local function boxColour(plan,y,hd)
    local BK=plan.boxKeys
    if BK then
        -- latitude seen from the shell centre (hd = the wall's horizontal distance from it)
        local lat=math.deg(math.atan2(y-BK.cY,if hd then math.max(hd,.25*BK.H) else BK.H))
        local k=BK.keys
        if lat<=k[1][1] then return k[1][2] end
        for j=2,#k do
            if lat<=k[j][1] then return k[j-1][2]:Lerp(k[j][2],(lat-k[j-1][1])/(k[j][1]-k[j-1][1])) end
        end
        return k[#k][2]
    end
    local pal,B=plan.palette,plan.box
    if y>=B.band1 then return pal.top end
    if y<=B.band0 then return pal.bottom end
    if y>=B.lineY then return pal.mid:Lerp(pal.top,(y-B.lineY)/math.max(B.band1-B.lineY,1e-3)) end
    return pal.mid:Lerp(pal.bottom,(B.lineY-y)/math.max(B.lineY-B.band0,1e-3))
end
-- an unlit beam just inside each wall carries the colour (beams draw their exact colour in Play; the Neon panel
-- behind it stays as the fallback)
local function followBeam(h,i)
    h.fbeams=h.fbeams or {}
    local b=h.fbeams[i]
    if b then return b end
    local rig=h.rig
    if not rig then return nil end
    local a0=Instance.new("Attachment")
    a0.Name="WaterWallA"
    a0.Parent=rig
    local a1=Instance.new("Attachment")
    a1.Name="WaterWallB"
    a1.Parent=rig
    local bm=Instance.new("Beam")
    bm.Name="WaterWall"
    bm.Attachment0=a0
    bm.Attachment1=a1
    bm.FaceCamera=false
    bm.LightInfluence=0
    bm.LightEmission=0
    bm.Brightness=1
    bm.Segments=16
    bm.Transparency=NumberSequence.new(0)
    bm.Parent=rig
    b={a0=a0,a1=a1,beam=bm}
    h.fbeams[i]=b
    return b
end
function D.follow(h,camPos)
    if not h or not h.shown then return end
    local plan=h.plan
    local B=plan and plan.box
    if not B or not B.fh or #h.sky<6 then return end
    local lc=h.origin:PointToObjectSpace(camPos)
    local rel=lc-B.base
    local z,x,y=rel:Dot(B.fh),rel:Dot(B.rh),lc.Y
    local S=math.max(D.SAFE,(B.need or 0)*1.15)
    local z0,z1=math.max(B.back0,z-S),math.min(B.d,z+S)
    local x0,x1=math.max(-B.halfW,x-S),math.min(B.halfW,x+S)
    local y0,y1=math.max(B.bottom,math.min(y-S,(plan.yFloor or y-S)-1)),math.min(B.top,y+S)
    if z1-z0<1 or x1-x0<1 or y1-y0<1 then return end
    local q=4 -- studs: below this nothing is re-placed (no per-frame churn while the camera drifts)
    local key=math.floor(z0/q)..","..math.floor(z1/q)..","..math.floor(x0/q)..","..math.floor(x1/q)..","..math.floor(y0/q)..","..math.floor(y1/q)
    if key==h.followKey then return end
    h.followKey=key
    local fh,rh,base=B.fh,B.rh,B.base
    local zm,xm,ym=(z0+z1)*.5,(x0+x1)*.5,(y0+y1)*.5
    local W,L,H=x1-x0,z1-z0,y1-y0
    local o=h.origin
    local function at(zz,xx,yy) return base+fh*zz+rh*xx+V(0,yy,0) end
    local faces={
        {at(z1,xm,ym),-fh,W,H,true,nil,math.abs(z1)},{at(z0,xm,ym),fh,W,H,true,nil,math.abs(z0)},
        {at(zm,x1,ym),-rh,L,H,true,nil,math.abs(x1)},{at(zm,x0,ym),rh,L,H,true,nil,math.abs(x0)},
        {at(zm,xm,y1),V(0,-1,0),W,L,false,y1,0},{at(zm,xm,y0),V(0,1,0),W,L,false,y0,0},
    }
    for i,fc in ipairs(faces) do
        local t=h.sky[i]
        local p,inward=fc[1],fc[2]
        t.part.CFrame=o*CFrame.lookAt(p,p-inward,if math.abs(inward.Y)>.9 then fh else UP)
        t.part.Size=V(math.min(fc[3],MAXP)+2,math.min(fc[4],MAXP)+2,1)
        t.part.Parent=h.root
        local fb=followBeam(h,i)
        if fb then
            -- a FaceCamera=false beam spreads its width along the attachments' SecondaryAxis (tested in Play):
            -- Axis = along the beam (up for walls, fh for lids), SecondaryAxis = across the wall, in its plane
            local along=if fc[5] then UP else fh
            local across=if fc[5] then (if math.abs(inward:Dot(fh))>.5 then rh else fh) else rh
            local half=fc[4]*.5+1
            local c0=o*(p+inward*1.5)
            local wa,wc=o:VectorToWorldSpace(along),o:VectorToWorldSpace(across)
            fb.a0.WorldCFrame=CFrame.fromMatrix(c0-wa*half,wa,wc)
            fb.a1.WorldCFrame=CFrame.fromMatrix(c0+wa*half,wa,wc)
            fb.beam.Width0=math.min(fc[3],MAXP)+3
            fb.beam.Width1=fb.beam.Width0
            if fc[5] then
                local keys={}
                for j=0,15 do keys[#keys+1]=ColorSequenceKeypoint.new(j/15,boxColour(plan,y0+H*j/15,fc[7])) end
                fb.beam.Color=ColorSequence.new(keys)
            else
                fb.beam.Color=ColorSequence.new(boxColour(plan,fc[6],fc[7]))
            end
            fb.beam.Enabled=true
        end
        if fc[5] then
            local keys={}
            for j=0,15 do keys[#keys+1]=ColorSequenceKeypoint.new(j/15,boxColour(plan,y1-H*j/15,fc[7])) end
            t.grad.Color=ColorSequence.new(keys)
            local c0=boxColour(plan,ym,fc[7])
            t.part.Color=Color3.new(c0.R*.6,c0.G*.6,c0.B*.6)
        else
            local c=boxColour(plan,fc[6],fc[7])
            t.grad.Color=ColorSequence.new(c)
            t.part.Color=Color3.new(c.R*.6,c.G*.6,c.B*.6)
        end
    end
    for i=7,#h.sky do h.sky[i].part.Parent=nil end
end
-- (phase 24) the water box gives way when the Shell module encloses the shot instead
function D.hideBox(h)
    if not h then return end
    for _,t in ipairs(h.sky) do t.part.Parent=nil end
end
function D.show(h,parent)
    if not h or h.shown then return end
    h.shown=true
    h.root.Parent=parent
    for _,e in ipairs(h.emit) do
        if e.part.Parent then
            e.pe.Enabled=true
            pcall(function() e.pe:Emit(if e.kind=="bubbles" or e.kind=="smoke" then 10 else 40) end)
        end
    end
end
function D.draw(h,t)
    if not h or not h.shown or h.limit<=0 then return end
    local f=D.pose(h.plan,t,h.limit,h.frame,h.cue)
    local n=#f.idx
    if n==0 then return end
    local parts,cfs=h.parts_,h.cfs
    table.clear(parts) table.clear(cfs)
    local o=h.origin
    for j=1,n do
        parts[j]=h.list[f.idx[j]]
        cfs[j]=o*f.cf[j]
    end
    workspace:BulkMoveTo(parts,cfs,Enum.BulkMoveMode.FireCFrameChanged)
end
function D.release(h)
    if not h then return end
    h.shown=false
    for _,e in ipairs(h.emit) do pcall(function() e.pe.Enabled=false e.pe:Clear() end) end
    pcall(function() h.root.Parent=nil end)
    if not alive(h) then return end
    if idle and idle~=h then pcall(function() idle.root:Destroy() end) end
    idle=h
end
function D.unload()
    if idle then pcall(function() idle.root:Destroy() end) idle=nil end
end
return D
