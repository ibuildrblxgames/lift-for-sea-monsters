--!nonstrict
-- OceanReveal / Shell. Lift For Sea Monsters (phase 24, SHELL24): NOT part of the owner's kit.
-- A closed underwater "biome shell" around the catch reveal: water all round in the biome's colours (lighter
-- above, a soft seabed horizon, the seabed below), a floor that closes the bottom, biome reliefs lining the inside
-- of the shell (reefs, kelp, cliffs, ruins, ice, vents, crystals, planets...), light shafts, a sun / glow halo,
-- stars or plankton and drifting particles.
-- Pure builder. Shell.build returns an UNPARENTED Model; the caller parents it and calls Shell.release when done.
-- No Lighting / Terrain / global writes, no per-frame work of its own (Shell.step is optional and cheap).
-- Contract: nothing in the shell comes closer than opts.radius to opts.center (every part's box and every beam is
-- tested), so it never blocks the camera or the creature while both stay inside that sphere. The water surface
-- lies between ~1.15 and ~1.25 x radius from the centre; keep radius small (<= ~600) so the far side stays inside
-- the Play client's render distance.
-- The water and the floor are unlit Beams (LightInfluence 0): exact palette colours with smooth gradients, no
-- part shading seams, no part budget. The water is the chord polyhedron of one sphere (shared, overlapped edges),
-- and every edge overlaps its neighbours, so there is never a gap to the skybox.
local Shell={}
Shell.VERSION=1
local C,V,R=CFrame.new,Vector3.new,CFrame.Angles
local hex=Color3.fromHex
local sin,cos,pi,abs,max,min,sqrt,floor,asin,atan2,rad=math.sin,math.cos,math.pi,math.abs,math.max,math.min,math.sqrt,math.floor,math.asin,math.atan2,math.rad
local MAXP=2040
local K=1.15      -- the reliefs' outer radius / radius; the water itself sits just beyond (see Rv)
local FLOOR=1.02  -- floor plane depth below the centre / radius
local RU=1/K      -- radius in shell units (the shell's unit sphere = 1)
local FU=-FLOOR/K -- floor height in shell units
local WHITE=Color3.new(1,1,1)
local BLACK=Color3.new(0,0,0)

Shell.NAMES={"Shallows","Coral Kingdom","Kelp Forest","Twilight Zone","Midnight Zone","Sunken City","The Abyss",
    "Volcanic Trench","Ancient Ocean","Atlantis","The Void","Cosmic Ocean",
    -- (phase 28) Beyond Cosmic
    "Lanternwake","Glass Orchard","Thunderhead Reef","Honeycomb Hollow","Moonlit Carnival",
    "Jade Dragon Pass","Clockwork Gulf","Ribbon Aurora","Blooming Eclipse","The Worldheart"}
-- the habitat palettes (Art/HabitatN) + the dressing's biome colours, copied so building needs no JSON decode
local RAW={
    {top="74FFF0",mid="09B9CD",bottom="015793",fog="08558B",ink="054052",accent="FFFFAC",rim="84FFF3",sand="E9D8A6",glow="FFFFAC",
        coral={"FF6B6B","FF9F43","FFD166","FF7AA8"},plant={"3DDC97","2EC4B6","7BE495"},sun=1},
    {top="89F1FF",mid="3972CC",bottom="50308C",fog="7A55AC",ink="33135C",accent="FFEB8B",rim="FF93DA",sand="C9A0DC",glow="FFEB8B",
        coral={"FF5FA2","FF8FD8","B46BFF","FFB347","FF6F91"},plant={"6EE7B7","FF93DA"},sun=.85},
    {top="97FFAD",mid="0B8964",bottom="022D33",fog="087453",ink="032D27",accent="FFD466",rim="8CFF83",sand="6B8F71",glow="FFD466",
        coral={"FFD466","E07A5F"},plant={"2FBF71","3FA34D","7AC74F","1B998B","8CFF83"},sun=.8},
    {top="C198FF",mid="6540BE",bottom="240C55",fog="553195",ink="270949",accent="61F7FF",rim="F09BFF",sand="3A2370",glow="61F7FF",
        coral={"F09BFF","61F7FF","C198FF"},plant={"9D7BFF","E36BFF"},sun=.35},
    {top="333C8F",mid="11184B",bottom="07071F",fog="14184D",ink="07081B",accent="FFB735",rim="6586FF",sand="141A45",glow="FFB735",
        coral={"6586FF","FFB735","8FD3FF"},plant={"3C4DB8","6586FF"},sun=0},
    {top="44C8B2",mid="11666E",bottom="072D40",fog="136067",ink="002C3B",accent="FFC362",rim="67E7D8",sand="2F6F6C",glow="FFC362",
        coral={"FFC362","67E7D8"},plant={"3E8E7E","67E7D8"},stone={"8FB9A8","6E9E93","A7C4BC","5E8C83"},sun=.6},
    {top="07539D",mid="072365",bottom="020B24",fog="062859",ink="050722",accent="6989FF",rim="35EBFA",sand="0B1838",glow="35EBFA",
        coral={"35EBFA","6989FF","B967FF"},plant={"1E3A8A","35EBFA"},sun=.15},
    {top="371634",mid="9E2631",bottom="510F25",fog="881F22",ink="2E071B",accent="FFDB53",rim="FF7336",sand="3B1A24",glow="FFDB53",
        coral={"FF7336","FFDB53","FF3D2E"},plant={"FF7336"},basalt={"2E1A24","3B2230","4A2A35","24121C"},sun=0},
    {top="9CFFFE",mid="2388B2",bottom="0D326F",fog="2A7DA1",ink="082D47",accent="FFE5A2",rim="91F5FF",sand="CFEFF7",glow="FFE5A2",
        coral={"FFE5A2","E8C27A"},plant={"91F5FF","2A7DA1"},ice={"E8FBFF","B9F1FF","91F5FF","D6F6FF"},sun=.9},
    {top="88FDE1",mid="10ACA8",bottom="074562",fog="098880",ink="05373D",accent="FFDB61",rim="66FFEC",sand="E9E2C0",glow="FFDB61",
        coral={"FFDB61","66FFEC"},plant={"10ACA8","66FFEC"},stone={"E9F7F2","C8EDE6","DDEFE9"},gold={"FFDB61","F2B93B"},sun=1},
    {top="3D076D",mid="751991",bottom="110621",fog="591380",ink="170529",accent="FF4CB5",rim="DD66FF",sand="1C0A33",glow="FF4CB5",
        coral={"FF4CB5","DD66FF","8B5CFF"},plant={"751991","DD66FF"},sun=0},
    {top="8B63FF",mid="403DBB",bottom="A8298E",fog="592DA4",ink="210B54",accent="FFAD61",rim="66F4FF",sand="2A1460",glow="FFE066",
        coral={"FFAD61","66F4FF","FF7AD9","8B63FF","FFE066"},plant={"66F4FF","FF7AD9"},sun=0},
    -- (phase 28) 13..22: the kit's Art/Habitat13..22 palettes + their dominant layer colours
    {top="52DEDA",mid="1B7190",bottom="243468",fog="154E68",ink="102347",accent="FF6643",rim="FFF6AD",sand="2E5A6B",glow="FCAD2F",
        coral={"FF6643","FCAD2F","FF7E81","FFF6AD"},plant={"52DEDA","1B7190"},sun=.45},
    {top="ACFFCD",mid="1499A4",bottom="26306D",fog="397D9A",ink="16365C",accent="FB89DA",rim="78FFF1",sand="9FD9C8",glow="78FFF1",
        coral={"FB89DA","78FFF1","ACFFCD","FFD6F0"},plant={"ACFFCD","1499A4"},ice={"E8FFF6","B8FFF1","FBD0F0","D6FFF0"},sun=.8},
    {top="AB92FF",mid="5044A4",bottom="191D51",fog="56428B",ink="15153C",accent="FFE250",rim="50F8FF",sand="2B2A66",glow="FFE250",
        coral={"FFE250","50F8FF","AB92FF"},plant={"5044A4","50F8FF"},sun=.3},
    {top="FFDE73",mid="D47134",bottom="712348",fog="9F5337",ink="521D37",accent="FFAC18",rim="FFF599",sand="C98A4A",glow="FFF599",
        coral={"FF9E19","FFAC18","FFF599"},plant={"D47134","FFDE73"},gold={"FFAC18","FF9E19"},sun=.7},
    {top="8374E7",mid="342B82",bottom="141E56",fog="453679",ink="141034",accent="FF67B9",rim="52F9F9",sand="2A2466",glow="FF67B9",
        coral={"FF67B9","52F9F9","FFE066","8374E7"},plant={"342B82","52F9F9"},sun=.2},
    {top="B8F581",mid="1B9C78",bottom="0A394B",fog="1F765E",ink="092E33",accent="FFBD57",rim="ACFF67",sand="5F8F6A",glow="FFBD57",
        coral={"FFBD57","ACFF67","FF6B4A"},plant={"1B9C78","ACFF67","B8F581"},stone={"9FC7A8","6E9E83","BFD9B8"},sun=.75},
    {top="65E4D3",mid="167188",bottom="1E274B",fog="26576B",ink="15203C",accent="FF9946",rim="68FFF4",sand="3C5566",glow="FCAD2F",
        coral={"FCAD2F","C6782B","FF9946"},plant={"167188","68FFF4"},gold={"FCAD2F","C6782B"},sun=.5},
    {top="323B90",mid="147CAE",bottom="202F64",fog="265486",ink="112552",accent="EF8FFF",rim="68FFF8",sand="25386E",glow="68FFF8",
        coral={"EF8FFF","68FFF8","8BFFB0"},plant={"147CAE","68FFF8"},ice={"D6F6FF","B9F1FF","E8FBFF"},sun=.1},
    {top="EE6996",mid="732061",bottom="230F3C",fog="66245A",ink="200E33",accent="FFE081",rim="FF8AAB",sand="3A1838",glow="FFE081",
        coral={"FF8AAB","FF9D7E","DC2264","FFE081"},plant={"732061","FF8AAB"},sun=0},
    {top="B5FFEB",mid="199BA4",bottom="0E3860",fog="28797D",ink="123550",accent="FFD15B",rim="FFF3C5",sand="6FB8A8",glow="FCAD2F",
        coral={"FCAD2F","FFF5CE","71FEEA","FFD15B"},plant={"199BA4","71FEEA"},gold={"FFD15B","FCAD2F"},sun=.6},
}
local PALS={}
local function list(t) if not t then return nil end local o={} for i,h in ipairs(t) do o[i]=hex(h) end return o end
local function palOf(z)
    local p=PALS[z]
    if p then return p end
    local r=RAW[z]
    p={sun=r.sun}
    for _,k in ipairs({"top","mid","bottom","fog","ink","accent","rim","sand","glow"}) do p[k]=hex(r[k]) end
    p.coral,p.plant=list(r.coral),list(r.plant)
    p.stone,p.basalt,p.ice,p.gold=list(r.stone),list(r.basalt),list(r.ice),list(r.gold)
    p.rock=p.mid:Lerp(p.ink,.55)
    p.rockDark=p.bottom:Lerp(p.ink,.55)
    p.zen=if p.sun>0 then p.top:Lerp(WHITE,.3*p.sun) else p.top
    p.haze=p.fog:Lerp(p.mid,.5)
    p.seaFar=p.sand:Lerp(p.fog,.72)
    p.seaMid=p.sand:Lerp(p.fog,.5):Lerp(p.bottom,.15)
    p.seaNear=p.sand:Lerp(p.fog,.38):Lerp(p.bottom,.22)
    p.floorC=p.sand:Lerp(p.bottom,.18)
    -- water colour by latitude (degrees)
    p.keys={{-90,p.seaNear},{-48,p.seaNear},{-26,p.seaMid},{-9,p.seaFar},{-2,p.haze},{8,p.mid},
        {30,p.top:Lerp(p.mid,.45)},{60,p.top},{90,p.zen}}
    PALS[z]=p
    return p
end
local function water(p,lat)
    local k=p.keys
    if lat<=k[1][1] then return k[1][2] end
    for i=2,#k do
        if lat<=k[i][1] then
            local a,b=k[i-1],k[i]
            return a[2]:Lerp(b[2],(lat-a[1])/(b[1]-a[1]))
        end
    end
    return k[#k][2]
end

local function zoneOf(zone)
    if type(zone)=="string" then
        for i,n in ipairs(Shell.NAMES) do if n==zone then return i end end
        zone=tonumber(zone)
    end
    zone=tonumber(zone) or 1
    zone=math.clamp(floor(zone),1,#RAW)
    return zone
end
function Shell.palette(zone)
    local p=palOf(zoneOf(zone))
    return {water=p.mid,deep=p.bottom,floor=p.sand,accent=p.accent,rim=p.rim,top=p.top,fog=p.fog,haze=p.haze,glow=p.glow}
end

---------------------------------------------------------------------------------------------------------------
-- Quality tiers. n = columns of the water polyhedron, bands = its latitude rings (between the floor ring and the
-- pole), cap = most parts (BaseParts, incl. emitter carriers), counts = reliefs per placement.
---------------------------------------------------------------------------------------------------------------
local Q={
    high={n=20,bands={-44,-28,-16,-7,0,7,16,30,48,68},cap=340,ridge=20,wall=16,slope=12,floor=8,ground=24,float=8,dots=40,shafts=6,halo=12,bubbles=2},
    medium={n=16,bands={-38,-18,-6,4,18,40,66},cap=195,ridge=14,wall=9,slope=7,floor=4,ground=12,float=5,dots=22,shafts=4,halo=10,bubbles=1},
    low={n=12,bands={-30,-8,6,30,60},cap=88,ridge=8,wall=5,slope=3,floor=2,ground=5,float=2,dots=10,shafts=2,halo=8,bubbles=0},
}
local function tierOf(q)
    if q==3 or q=="high" or q=="High" then return Q.high,"high" end
    if q==1 or q=="low" or q=="Low" then return Q.low,"low" end
    return Q.medium,"medium"
end

---------------------------------------------------------------------------------------------------------------
-- Zone recipes: which reliefs go where. wall = on the curved wall around the horizon (following the shell),
-- slope = standing on the seabed bowl, floor = standing on the floor's edge, ground = flat cover on the floor,
-- float = open water in the shell, dots = stars / plankton (colours), nebula = soft glowing strips on the dome.
---------------------------------------------------------------------------------------------------------------
local RECIPE={
    [1]={wall={"reefwall","pillar","kelp","coraltree","reefwall"},slope={"brain","coraltree","fan","rock","seagrass"},
        floor={"rock","brain","seagrass"},ground={"ripple","ripple","pebble","patch"},float={"school"},dots=nil,halo="sun",shaft="sun",parts="motes",bubbles=true},
    [2]={wall={"coraltree","reefwall","fan","arch","coraltree"},slope={"coraltree","brain","fan","anemone"},
        floor={"brain","fan","coraltree"},ground={"pebble","patch","ripple"},float={"school"},dots=nil,halo="sun",shaft="sun",parts="motes",bubbles=true},
    [3]={wall={"kelp","kelp","kelp","kelp","pillar","kelp"},slope={"kelp","seagrass","kelp","rock"},floor={"rock","seagrass"},
        ground={"patch","pebble","seagrass"},float={"school"},dots=nil,halo="sun",shaft="sun",parts="motes",bubbles=true},
    [4]={wall={"spire","crystal","pillar","anemone"},slope={"anemone","crystal","rock"},floor={"crystal","anemone"},
        ground={"glowdot","pebble","patch"},float={"jelly","jelly","orb"},dots={"accent","rim"},halo="glow",shaft="dim",parts="plankton",bubbles=true},
    [5]={wall={"spire","pillar","crystal"},slope={"crystal","anemone","rock"},floor={"crystal","rock"},
        ground={"glowdot","glowdot","pebble"},float={"orb","jelly"},dots={"accent","rim","rim"},halo=nil,shaft=nil,parts="plankton",bubbles=false},
    [6]={wall={"tower","column","ruinwall","arch"},slope={"column","ruinwall","lantern","ship"},floor={"column","lantern"},
        ground={"tile","tile","pebble"},float={"school"},dots=nil,halo="dim",shaft="sun",parts="dust",bubbles=true},
    [7]={wall={"cliff","cliff","spire"},slope={"spire","crystal","rock"},floor={"crystal","rock"},
        ground={"crack","glowdot","pebble"},float={"orb"},dots={"rim","accent"},halo=nil,shaft="dim",parts="plankton",bubbles=false},
    [8]={wall={"volcano","basalt","spire","basalt"},slope={"vent","basalt","lavarock"},floor={"vent","lavarock"},
        ground={"crack","pebble","crack"},float={},dots=nil,halo="heat",shaft="heat",parts="embers",bubbles=true},
    [9]={wall={"iceberg","iceberg","pillar","icecrystal"},slope={"icecrystal","fossil","iceberg","rock"},floor={"icecrystal","rock"},
        ground={"patch","pebble","patch"},float={"floe","floe"},dots=nil,halo="sun",shaft="sun",parts="snow",bubbles=true,nebula={"rim","plant"}},
    [10]={wall={"tower","temple","dome","goldcolumn"},slope={"goldcolumn","column","statue","lantern"},floor={"goldcolumn","statue"},
        ground={"tile","ripple","tile"},float={"school"},dots=nil,halo="sun",shaft="sun",parts="motes",bubbles=true},
    [11]={wall={"bigshard","spire","shard"},slope={"shard","crystal"},floor={"shard","crystal"},
        ground={"glowdot","crack"},float={"island","shard","orb"},dots={"accent","rim","white"},halo="glow",shaft="dim",parts="sparkle",bubbles=false,nebula={"accent","rim","plant"}},
    [12]={wall={"crystal","bigshard","pillar","crystal"},slope={"crystal","starcluster","crystal"},floor={"crystal","starcluster"},
        ground={"glowdot","glowdot","patch"},float={"planet","planet","island","starcluster"},dots={"white","glow","rim","accent"},halo="nova",shaft="dim",parts="sparkle",bubbles=false,
        nebula={"coral3","rim","top","coral1"}},
    -- (phase 28) Beyond Cosmic, from the existing reliefs only
    [13]={wall={"cliff","pillar","kelp","cliff"},slope={"lantern","coraltree","rock","seagrass"},floor={"lantern","rock"},
        ground={"glowdot","pebble","patch"},float={"orb","orb","school"},dots={"accent","glow"},halo="glow",shaft="dim",parts="motes",bubbles=true},
    [14]={wall={"crystal","coraltree","icecrystal","pillar"},slope={"coraltree","icecrystal","crystal","seagrass"},floor={"icecrystal","coraltree"},
        ground={"patch","pebble","glowdot"},float={"school","orb"},dots=nil,halo="sun",shaft="sun",parts="sparkle",bubbles=true},
    [15]={wall={"cliff","spire","bigshard","cliff"},slope={"brain","spire","rock","fan"},floor={"rock","brain"},
        ground={"crack","glowdot","pebble"},float={"jelly","orb","island"},dots={"accent","rim"},halo="glow",shaft="dim",parts="plankton",bubbles=true,nebula={"rim","accent"}},
    [16]={wall={"cliff","pillar","goldcolumn","cliff"},slope={"rock","anemone","goldcolumn","brain"},floor={"brain","rock"},
        ground={"tile","pebble","patch"},float={"school"},dots=nil,halo="sun",shaft="sun",parts="motes",bubbles=true},
    [17]={wall={"tower","arch","dome","tower"},slope={"lantern","anemone","column","fan"},floor={"lantern","statue"},
        ground={"tile","glowdot","tile"},float={"orb","jelly","planet"},dots={"accent","rim","white"},halo="glow",shaft="dim",parts="sparkle",bubbles=true,nebula={"accent","rim"}},
    [18]={wall={"cliff","temple","pillar","cliff"},slope={"column","statue","seagrass","rock"},floor={"rock","seagrass"},
        ground={"patch","pebble","ripple"},float={"school"},dots=nil,halo="sun",shaft="sun",parts="motes",bubbles=true},
    [19]={wall={"tower","goldcolumn","ruinwall","pillar"},slope={"goldcolumn","ship","column","lantern"},floor={"goldcolumn","column"},
        ground={"tile","crack","pebble"},float={"school","orb"},dots=nil,halo="dim",shaft="sun",parts="dust",bubbles=true},
    [20]={wall={"iceberg","spire","icecrystal","iceberg"},slope={"icecrystal","crystal","rock"},floor={"icecrystal","crystal"},
        ground={"glowdot","patch","pebble"},float={"floe","orb","jelly"},dots={"accent","rim","white"},halo="glow",shaft="dim",parts="snow",bubbles=false,nebula={"accent","rim","coral3","coral1"}},
    [21]={wall={"coraltree","spire","bigshard","coraltree"},slope={"anemone","coraltree","fan","crystal"},floor={"anemone","fan"},
        ground={"glowdot","patch","glowdot"},float={"orb","jelly","planet"},dots={"accent","rim","glow"},halo="nova",shaft="dim",parts="sparkle",bubbles=false,nebula={"coral3","rim","accent"}},
    [22]={wall={"coraltree","crystal","pillar","kelp"},slope={"coraltree","crystal","anemone","seagrass"},floor={"crystal","coraltree"},
        ground={"glowdot","patch","ripple"},float={"orb","school","island"},dots={"glow","rim"},halo="glow",shaft="sun",parts="motes",bubbles=true,nebula={"rim","coral1"}},
}

---------------------------------------------------------------------------------------------------------------
-- Water polyhedron layouts (unit sphere): rings of chord vertices at radius Rv so every face is at least 1 away.
---------------------------------------------------------------------------------------------------------------
local LAYOUT={}
local function layoutOf(tier,key)
    local L=LAYOUT[key]
    if L then return L end
    local n=tier.n
    -- floor ring latitude: its vertices sit on the floor plane
    local lats={}
    local dmax=0
    local tmp={-60}
    for _,b in ipairs(tier.bands) do table.insert(tmp,b) end
    table.insert(tmp,90)
    for i=2,#tmp do dmax=max(dmax,tmp[i]-tmp[i-1]) end
    -- solve Rv and the floor latitude together (two passes are plenty)
    local Rv=1
    local lf=-60
    for _=1,4 do
        lf=math.deg(asin(math.clamp(FU/Rv,-1,1)))
        local d=max(dmax,(tier.bands[1]-lf))
        Rv=1/(cos(pi/n)*cos(rad(d)*.5))*1.004
    end
    lats[1]=lf
    for _,b in ipairs(tier.bands) do table.insert(lats,b) end
    table.insert(lats,90)
    L={n=n,lats=lats,Rv=Rv,lf=lf}
    LAYOUT[key]=L
    return L
end

---------------------------------------------------------------------------------------------------------------
-- Instance pool
---------------------------------------------------------------------------------------------------------------
local handles=setmetatable({},{__mode="k"})
local idle=nil
local function newPart(cls)
    local p=Instance.new(cls)
    p.Anchored=true
    p.CanCollide=false
    p.CanQuery=false
    p.CanTouch=false
    p.CastShadow=false
    p.TopSurface=Enum.SurfaceType.Smooth
    p.BottomSurface=Enum.SurfaceType.Smooth
    p.Name="Shell"
    return p
end
local function newHandle()
    local root=Instance.new("Model")
    root.Name="OceanShell"
    local anchor=newPart("Part")
    anchor.Name="ShellWater"
    anchor.Transparency=1
    anchor.Size=V(1,1,1)
    anchor.Parent=root
    return {root=root,anchor=anchor,parts={Part={},WedgePart={}},beams={},atts={},emit={},shafts={}}
end
local function alive(h)
    if not h then return false end
    return (pcall(function() h.root.Name=h.root.Name h.anchor.Parent=h.root end))
end

---------------------------------------------------------------------------------------------------------------
-- Spec building (unit space: shell sphere radius 1, centre at origin, floor at FU)
---------------------------------------------------------------------------------------------------------------
local NS,NK=NumberSequence.new,NumberSequenceKeypoint.new
local CS,CK=ColorSequence.new,ColorSequenceKeypoint.new
local function latOf(p)
    local m=p.Magnitude
    if m<1e-6 then return 0 end
    return math.deg(asin(math.clamp(p.Y/m,-1,1)))
end
-- nearest distance from the origin to a box (cf, size)
local function boxNear(cf,s)
    local q=cf:PointToObjectSpace(Vector3.zero)
    local h=s*.5
    local c=V(math.clamp(q.X,-h.X,h.X),math.clamp(q.Y,-h.Y,h.Y),math.clamp(q.Z,-h.Z,h.Z))
    return (q-c).Magnitude
end

local function newSpec(zone,tier,seed)
    local S={parts={},beams={},emit={},shafts={},count=0,cap=tier.cap-1,rng=Random.new(seed),P=palOf(zone),zone=zone,tier=tier}
    return S
end

-- colour seen through the water at unit position pos (aerial perspective toward the wall behind it)
local function tint(S,c,pos,neon,extra)
    local d=pos.Magnitude
    local x=math.clamp((d-RU)/(1-RU),0,1)
    local t=.15+.35*x+(extra or 0)
    if pos.Y<FU+.25 then t+=.06 end
    if neon then t*=.3 end
    return c:Lerp(water(S.P,latOf(pos)),t)
end

-- an item = a transaction of parts; returns true when every part is clear of the radius sphere
local LIM=RU*1.006
local function itemAdder(S)
    local T={}
    local ok=true
    local function put(k,cf,s,c,n,tr)
        s=V(max(s.X,.0006),max(s.Y,.0006),max(s.Z,.0006))
        if k=="S" then local m=min(s.X,s.Y,s.Z) s=V(m,m,m) end
        if boxNear(cf,s)<LIM then ok=false return end
        table.insert(T,{k=k,cf=cf,s=s,c=c,n=n or false,t=tr or 0})
    end
    local A={}
    function A.B(cf,s,c,n,tr) put("B",cf,s,c,n,tr) end
    function A.W(cf,s,c,n,tr) put("W",cf,s,c,n,tr) end
    function A.S(cf,d,c,n,tr) put("S",cf,V(d,d,d),c,n,tr) end
    function A.Y(cf,len,d,c,n,tr) put("Y",cf,V(len,d,d),c,n,tr) end -- cylinder, axis = local X
    return A,T,function() return ok end
end
local function commit(S,T,extra)
    if S.count+#T>S.cap then return false end
    for _,pc in ipairs(T) do
        pc.c=tint(S,pc.c,pc.cf.Position,pc.n,extra)
        table.insert(S.parts,pc)
    end
    S.count+=#T
    return true
end
local function pick(rng,t) return t[rng:NextInteger(1,#t)] end
local function jit(rng,a) return (rng:NextNumber()*2-1)*a end

---------------------------------------------------------------------------------------------------------------
-- Relief library. Each item: fn(A, b, h, w, rng, P) builds around base frame b (local Y = up, local -Z = toward
-- the shell's centre for wall pieces), h = height, w = width.
---------------------------------------------------------------------------------------------------------------
local I={}
local function vcyl(A,b,x,y,z,h,d,c,n,tr) A.Y(b*C(x,y+h*.5,z)*R(0,0,pi/2),h,d,c,n,tr) end
local function ridge(A,cf,w,h,t,c,n,tr) -- triangular prism, apex up, base w wide, t thick
    A.W(cf*C(0,h*.5,-w*.25),V(t,h,w*.5),c,n,tr)
    A.W(cf*C(0,h*.5,w*.25)*R(0,pi,0),V(t,h,w*.5),c,n,tr)
end
local function spike(A,cf,w,h,c,n,tr)
    ridge(A,cf,w,h,w*.55,c,n,tr)
    ridge(A,cf*R(0,pi/2,0),w*.7,h*.82,w*.4,c,n,tr)
end
local function shade(c,t) return if t>0 then c:Lerp(WHITE,t) else c:Lerp(BLACK,-t) end
I.pillar=function(A,b,h,w,rng,P)
    local c=P.rock
    A.B(b*C(0,h*.28,0)*R(0,jit(rng,.4),jit(rng,.05)),V(w,h*.56,w*.9),c)
    A.B(b*C(w*.08,h*.66,0)*R(jit(rng,.06),jit(rng,.6),jit(rng,.06)),V(w*.72,h*.36,w*.7),shade(c,.08))
    ridge(A,b*C(w*.08,h*.84,0)*R(0,rng:NextNumber()*3,0),w*.62,h*.18,w*.6,shade(c,.14))
end
I.reefwall=function(A,b,h,w,rng,P)
    A.B(b*C(0,h*.3,0)*R(jit(rng,.1),jit(rng,.3),jit(rng,.1)),V(w,h*.6,w*.55),P.rock)
    A.S(b*C(-w*.25,h*.62,-w*.1),w*.42,pick(rng,P.coral))
    A.S(b*C(w*.22,h*.7,-w*.12),w*.32,pick(rng,P.coral))
    vcyl(A,b*R(0,0,jit(rng,.3)),w*.05,h*.55,-w*.15,h*.4,w*.07,pick(rng,P.plant))
    A.Y(b*C(w*.3,h*.9,-w*.1)*R(0,rng:NextNumber()*3,0),w*.03,w*.38,pick(rng,P.coral))
end
I.rock=function(A,b,h,w,rng,P)
    A.B(b*C(0,h*.35,0)*R(jit(rng,.3),rng:NextNumber()*3,jit(rng,.3)),V(w*.8,h*.75,w*.7),P.rock)
    A.B(b*C(w*.35,h*.2,w*.1)*R(jit(rng,.4),rng:NextNumber()*3,jit(rng,.4)),V(w*.5,h*.45,w*.45),shade(P.rock,.06))
    A.S(b*C(-w*.3,h*.1,-w*.1),w*.45,shade(P.rock,-.05))
end
I.brain=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    A.S(b*C(0,h*.05,0),min(w,h*1.6),c)
    A.S(b*C(w*.45,0,w*.2),min(w,h*1.6)*.55,pick(rng,P.coral))
end
I.coraltree=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    vcyl(A,b,0,0,0,h*.55,w*.13,shade(c,-.15))
    for i=1,3 do
        local a=i*2.1+jit(rng,.4)
        local tip=b*C(cos(a)*w*.3,h*.8,sin(a)*w*.3)
        local mid=b*C(cos(a)*w*.15,h*.62,sin(a)*w*.15)
        A.B(CFrame.lookAt(mid.Position,tip.Position)*R(pi/2,0,0),V(w*.09,h*.42,w*.09),c)
        A.S(tip,w*.2,shade(c,.12))
    end
end
I.fan=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    vcyl(A,b,0,0,0,h*.3,w*.06,shade(c,-.2))
    A.Y(b*C(0,h*.6,0)*R(0,pi/2+jit(rng,.5),0),w*.04,min(h*.8,w),c)
end
I.kelp=function(A,b,h,w,rng,P)
    -- a gently bending stalk in four segments with alternating blades and a float at the top
    local c=pick(rng,P.plant)
    local n=4
    local seg=h/n
    local sw=max(w*.22,h*.018)
    local cf=b
    for i=1,n do
        A.B(cf*C(0,seg*.5,0),V(sw,seg*1.06,sw*.8),shade(c,-.12))
        local side=if i%2==0 then 1 else -1
        A.W(cf*C(side*seg*.16,seg*.6,0)*R(0,0,-side*.5)*R(0,side>0 and pi/2 or -pi/2,0),V(sw*.4,seg*.55,seg*.3),c)
        cf=cf*C(0,seg,0)*R(jit(rng,.1),0,jit(rng,.1))
    end
    A.S(cf,sw*2.2,P.accent:Lerp(c,.4))
end
I.seagrass=function(A,b,h,w,rng,P)
    for i=1,4 do
        local c=pick(rng,P.plant)
        A.B(b*C(jit(rng,w*.4),h*.45,jit(rng,w*.3))*R(jit(rng,.25),rng:NextNumber()*3,jit(rng,.25)),V(w*.08,h*.9*(.6+.4*rng:NextNumber()),w*.03),c)
    end
end
I.anemone=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    vcyl(A,b,0,0,0,h*.35,w*.4,shade(c,-.25))
    for i=1,5 do
        local a=i*1.26
        local p=b*C(cos(a)*w*.12,h*.55,sin(a)*w*.12)*R(cos(a)*.35,0,sin(a)*.35)
        A.B(p,V(w*.05,h*.45,w*.05),c)
        A.S(p*C(0,h*.24,0),w*.1,P.glow,true)
    end
end
I.spire=function(A,b,h,w,rng,P)
    spike(A,b*R(jit(rng,.06),rng:NextNumber()*3,jit(rng,.06)),w,h,P.rock)
end
I.crystal=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    spike(A,b*R(jit(rng,.1),rng:NextNumber()*3,jit(rng,.1)),w*.6,h,c)
    spike(A,b*C(w*.3,0,0)*R(0,0,-.45),w*.35,h*.55,pick(rng,P.coral))
    A.S(b*C(0,h*.08,0),w*.28,P.glow,true)
end
I.bigshard=function(A,b,h,w,rng,P)
    spike(A,b*R(jit(rng,.15),rng:NextNumber()*3,jit(rng,.15)),w,h,P.accent:Lerp(P.rim,rng:NextNumber()))
    A.S(b*C(0,h*.1,0),w*.6,P.rockDark)
end
I.shard=function(A,b,h,w,rng,P)
    ridge(A,b*R(jit(rng,.3),rng:NextNumber()*3,jit(rng,.3)),w*.6,h,w*.2,pick(rng,P.coral))
    A.S(b*C(0,h*.05,0),w*.22,P.glow,true)
end
I.column=function(A,b,h,w,rng,P,_,gold)
    local st=P.stone or {P.rock}
    local c=gold or pick(rng,st)
    local broken=rng:NextNumber()<.4
    local hh=if broken then h*.65 else h*.9
    A.B(b*C(0,h*.03,0),V(w*.5,h*.06,w*.5),shade(c,-.1))
    vcyl(A,b,0,h*.06,0,hh,w*.3,c)
    if broken then
        A.B(b*C(0,h*.06+hh,0)*R(.5,0,.3),V(w*.32,w*.1,w*.32),shade(c,-.05))
    else
        A.B(b*C(0,h*.96,0),V(w*.5,h*.07,w*.5),shade(c,.08))
        if gold then A.S(b*C(0,h*1.04,0),w*.3,P.glow,true) end
    end
end
I.goldcolumn=function(A,b,h,w,rng,P) I.column(A,b,h,w,rng,P,nil,P.gold and pick(rng,P.gold) or P.glow) end
I.tower=function(A,b,h,w,rng,P)
    local st=P.stone or {P.rock}
    local c=pick(rng,st)
    A.B(b*C(0,h*.32,0),V(w*.55,h*.64,w*.5),c)
    A.B(b*C(0,h*.74,0)*R(0,.2,0),V(w*.4,h*.22,w*.38),shade(c,.06))
    ridge(A,b*C(0,h*.85,0)*R(0,.2,0),w*.42,h*.15,w*.42,if P.gold then pick(rng,P.gold) else shade(c,-.2))
    A.B(b*C(0,h*.48,-w*.26),V(w*.12,h*.08,w*.04),P.glow,true)
    A.B(b*C(0,h*.25,-w*.26),V(w*.12,h*.08,w*.04),P.glow,true)
end
I.ruinwall=function(A,b,h,w,rng,P)
    local st=P.stone or {P.rock}
    A.B(b*C(0,h*.25,0),V(w,h*.5,w*.25),pick(rng,st))
    A.B(b*C(-w*.18,h*.66,0)*R(0,0,.06),V(w*.6,h*.32,w*.24),pick(rng,st))
    A.B(b*C(w*.2,h*.86,0)*R(.2,0,.4),V(w*.25,h*.14,w*.22),pick(rng,st))
end
I.arch=function(A,b,h,w,rng,P)
    local st=P.stone or P.coral
    local c=pick(rng,st)
    A.B(b*C(-w*.38,h*.4,0),V(w*.18,h*.8,w*.2),c)
    A.B(b*C(w*.38,h*.4,0),V(w*.18,h*.8,w*.2),c)
    A.B(b*C(0,h*.86,0)*R(0,0,jit(rng,.05)),V(w*1.0,h*.14,w*.24),shade(c,.06))
end
I.temple=function(A,b,h,w,rng,P)
    local st=P.stone or {P.rock}
    local c=pick(rng,st)
    A.B(b*C(0,h*.06,0),V(w,h*.12,w*.55),shade(c,-.08))
    for i=-1,1,2 do for j=-1,1,2 do vcyl(A,b,i*w*.36,h*.12,j*w*.17,h*.5,w*.1,c) end end
    A.B(b*C(0,h*.66,0),V(w,h*.08,w*.55),c)
    ridge(A,b*C(0,h*.7,0)*R(0,pi/2,0),w*.55,h*.22,w,if P.gold then pick(rng,P.gold) else shade(c,.1))
end
I.dome=function(A,b,h,w,rng,P)
    local st=P.stone or {P.rock}
    A.S(b*C(0,0,0),min(w,h*1.4),pick(rng,st))
    vcyl(A,b,0,h*.6,0,h*.3,w*.06,if P.gold then P.gold[1] else P.glow)
    A.S(b*C(0,h*.92,0),w*.12,P.glow,true)
end
I.statue=function(A,b,h,w,rng,P)
    local st=P.stone or {P.rock}
    A.B(b*C(0,h*.1,0),V(w*.6,h*.2,w*.6),pick(rng,st))
    vcyl(A,b,0,h*.2,0,h*.5,w*.28,pick(rng,st))
    A.S(b*C(0,h*.8,0),w*.3,if P.gold then P.gold[1] else P.glow)
    A.B(b*C(w*.2,h*.62,0)*R(0,0,-.6),V(w*.06,h*.5,w*.06),if P.gold then P.gold[2] else P.glow)
end
I.lantern=function(A,b,h,w,rng,P)
    vcyl(A,b,0,0,0,h*.75,w*.08,P.rockDark)
    A.S(b*C(0,h*.82,0),w*.3,P.glow,true,.1)
end
I.ship=function(A,b,h,w,rng,P)
    local c=shade(P.rock,-.15)
    local cf=b*R(jit(rng,.15),rng:NextNumber()*3,.3+jit(rng,.15))
    A.B(cf*C(0,h*.2,0),V(w*.35,h*.32,w*.8),c)
    A.W(cf*C(0,h*.2,-w*.55)*R(0,pi,0)*R(-pi/2,0,0),V(w*.35,w*.3,h*.32),c)
    vcyl(A,cf*R(.25,0,0),0,h*.3,0,h*.75,w*.05,shade(c,.1))
    A.B(cf*C(0,h*.8,w*.08),V(w*.5,w*.04,w*.04),shade(c,.1))
end
I.volcano=function(A,b,h,w,rng,P)
    local c=P.basalt and pick(rng,P.basalt) or P.rockDark
    vcyl(A,b,0,0,0,h*.4,w,c)
    vcyl(A,b,0,h*.4,0,h*.32,w*.68,shade(c,.05))
    vcyl(A,b,0,h*.72,0,h*.24,w*.42,shade(c,.08))
    vcyl(A,b,0,h*.96,0,h*.03,w*.3,P.accent,true)
    A.B(b*C(0,h*.62,-w*.3)*R(-.35,0,.1),V(w*.05,h*.6,w*.04),P.rim,true)
    A.B(b*C(w*.22,h*.55,-w*.22)*R(-.3,0,-.2),V(w*.04,h*.5,w*.04),P.accent,true)
end
I.basalt=function(A,b,h,w,rng,P)
    for i=1,5 do
        local a=i*1.25+jit(rng,.3)
        local r=if i==1 then 0 else w*.25
        local hh=h*(.45+.55*rng:NextNumber())
        vcyl(A,b,cos(a)*r,0,sin(a)*r,hh,w*.28,P.basalt and pick(rng,P.basalt) or P.rockDark)
    end
end
I.vent=function(A,b,h,w,rng,P)
    local c=P.basalt and pick(rng,P.basalt) or P.rockDark
    vcyl(A,b,0,0,0,h*.8,w*.4,c)
    vcyl(A,b,0,h*.8,0,h*.04,w*.3,P.accent,true)
    A.S(b*C(0,h*.9,0),w*.5,P.rim,true,.55)
end
I.lavarock=function(A,b,h,w,rng,P)
    I.rock(A,b,h,w,rng,P)
    A.B(b*C(0,h*.38,-w*.36)*R(0,0,jit(rng,.6)),V(w*.05,h*.6,w*.03),P.rim,true)
end
I.iceberg=function(A,b,h,w,rng,P)
    local ice=P.ice or {P.rim}
    A.B(b*C(0,h*.3,0)*R(jit(rng,.2),rng:NextNumber()*3,jit(rng,.2)),V(w*.8,h*.62,w*.6),pick(rng,ice))
    A.B(b*C(w*.2,h*.62,0)*R(jit(rng,.3),rng:NextNumber()*3,jit(rng,.3)),V(w*.5,h*.4,w*.45),pick(rng,ice))
    ridge(A,b*C(-w*.1,h*.7,0)*R(0,rng:NextNumber()*3,0),w*.45,h*.3,w*.4,pick(rng,ice))
end
I.icecrystal=function(A,b,h,w,rng,P)
    local ice=P.ice or {P.rim}
    spike(A,b*R(jit(rng,.15),rng:NextNumber()*3,jit(rng,.15)),w*.6,h,pick(rng,ice))
    spike(A,b*C(w*.25,0,0)*R(0,0,-.5),w*.3,h*.5,pick(rng,ice))
end
I.fossil=function(A,b,h,w,rng,P)
    local c=P.coral[1]
    A.Y(b*C(0,h*.45,0)*R(0,pi/2+jit(rng,.4),0),w*.12,min(h*.9,w),c)
    A.Y(b*C(0,h*.5,-w*.07)*R(0,pi/2,0),w*.1,min(h*.9,w)*.55,shade(c,-.15))
end
I.cliff=function(A,b,h,w,rng,P,wall)
    -- a trench wall slab with glowing cracks, bending with the shell when on the wall
    local c=P.rockDark
    local cf=b
    local seg=h/2
    for i=1,2 do
        A.B(cf*C(jit(rng,w*.05),seg*.5,0)*R(0,jit(rng,.15),jit(rng,.05)),V(w*(1-.2*i+.2),seg*1.06,w*.3),shade(c,.04*i))
        A.B(cf*C(jit(rng,w*.2),seg*.5,-w*.155)*R(0,0,jit(rng,.5)),V(w*.03,seg*.7,w*.02),P.rim,true)
        cf=(if wall then wall(cf,seg) else cf)*C(0,seg,0)
    end
    A.B(b*C(w*.3,h*.3,-w*.12)*R(jit(rng,.3),jit(rng,.3),jit(rng,.3)),V(w*.3,h*.2,w*.25),shade(c,.1))
end
I.starcluster=function(A,b,h,w,rng,P)
    for i=1,4 do
        A.S(b*C(jit(rng,w*.5),h*(.2+.6*rng:NextNumber()),jit(rng,w*.3)),w*(.08+.08*rng:NextNumber()),pick(rng,{P.glow,P.rim,WHITE}),true)
    end
end
-- floaters (b = centre)
I.jelly=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    A.S(b,w*.5,c,true,.35)
    A.S(b*C(0,-w*.05,0),w*.32,P.glow,true,.1)
    for i=1,3 do
        local a=i*2.1
        A.B(b*C(cos(a)*w*.12,-w*.45,sin(a)*w*.12)*R(jit(rng,.15),0,jit(rng,.15)),V(w*.03,w*.6,w*.03),c,true,.35)
    end
end
I.orb=function(A,b,h,w,rng,P)
    A.S(b,w*.25,P.glow,true)
    A.S(b,w*.6,P.accent,true,.8)
end
I.island=function(A,b,h,w,rng,P)
    spike(A,b*R(pi,0,0),w*.7,w*.7,P.rockDark)
    vcyl(A,b,0,0,0,w*.08,w*.75,pick(rng,P.plant))
    spike(A,b*C(w*.12,w*.06,0),w*.18,w*.35,pick(rng,P.coral),true,.1)
end
I.planet=function(A,b,h,w,rng,P)
    local c=pick(rng,P.coral)
    A.S(b,w,c)
    A.S(b,w*1.12,c:Lerp(WHITE,.3),true,.82) -- atmosphere glow
    if rng:NextNumber()<.7 then
        A.Y(b*R(jit(rng,.5),rng:NextNumber()*3,pi/2+jit(rng,.5)),w*.012,w*1.9,pick(rng,P.coral),true,.62)
    end
end
I.floe=function(A,b,h,w,rng,P)
    local ice=P.ice or {P.rim}
    A.B(b*R(jit(rng,.15),rng:NextNumber()*3,jit(rng,.15)),V(w,w*.12,w*.7),pick(rng,ice))
    ridge(A,b*C(0,-w*.14,0)*R(pi,rng:NextNumber()*3,0),w*.6,w*.25,w*.5,pick(rng,ice))
end
I.school=function(A,b,h,w,rng,P)
    for i=1,5 do
        local p=b*C(jit(rng,w*.6),jit(rng,w*.25),jit(rng,w*.4))
        A.B(p*R(0,rng:NextNumber()*.4,0),V(w*.05,w*.025,w*.12),P.rim:Lerp(P.mid,.3))
    end
end
-- flat ground cover (b on the floor; h is ignored, w = size)
I.ripple=function(A,b,h,w,rng,P)
    for i=-1,1 do
        A.W(b*C(i*w*.22,w*.008,0)*R(0,0,0),V(w,w*.016,w*.07),shade(P.sand,.06))
    end
end
I.pebble=function(A,b,h,w,rng,P)
    for i=1,3 do A.S(b*C(jit(rng,w*.5),0,jit(rng,w*.5)),w*(.12+.12*rng:NextNumber()),shade(P.rock,jit(rng,.1))) end
end
I.patch=function(A,b,h,w,rng,P)
    vcyl(A,b,0,-w*.02,0,w*.025,w,P.sand:Lerp(pick(rng,P.plant),.35))
end
I.tile=function(A,b,h,w,rng,P)
    local st=P.stone or {P.rock}
    A.B(b*C(0,0,0)*R(jit(rng,.05),rng:NextNumber()*3,jit(rng,.05)),V(w,w*.04,w*.6),pick(rng,st))
end
I.glowdot=function(A,b,h,w,rng,P)
    for i=1,2 do A.S(b*C(jit(rng,w*.5),0,jit(rng,w*.5)),w*.12,pick(rng,{P.glow,P.rim,P.accent}),true) end
end
I.crack=function(A,b,h,w,rng,P)
    A.B(b*C(0,0,0)*R(0,rng:NextNumber()*3,0),V(w,w*.02,w*.05),P.rim,true)
    A.B(b*C(w*.3,0,w*.1)*R(0,rng:NextNumber()*3,0),V(w*.5,w*.02,w*.04),P.accent,true)
end

-- natural width / height of each item
local ASPECT={pillar=.32,reefwall=.7,rock=1.1,brain=1.6,coraltree=.9,fan=1,kelp=.25,seagrass=.8,anemone=.8,spire=.2,
    crystal=.4,bigshard=.3,shard=.3,column=.3,goldcolumn=.3,tower=.45,ruinwall=.9,arch=1,temple=1.2,dome=1.3,statue=.5,
    lantern=.3,ship=1.2,volcano=1.3,basalt=.6,vent=.5,lavarock=1.1,iceberg=.9,icecrystal=.45,fossil=1,cliff=.55,starcluster=.8}

---------------------------------------------------------------------------------------------------------------
-- Placements
---------------------------------------------------------------------------------------------------------------
-- unit point at latitude / longitude (degrees / radians) and radius r
local function sph(lat,lon,r)
    local la=rad(lat)
    return V(cos(la)*cos(lon)*r,sin(la)*r,cos(la)*sin(lon)*r)
end
-- frame on the wall at (lat, lon, r): local Y = north along the shell, local Z = outward
local function wallFrame(lat,lon,r)
    local p=sph(lat,lon,r)
    local e=V(-sin(lon),0,cos(lon))
    local n=sph(lat+90,lon,1)
    return CFrame.fromMatrix(p,-e,n)
end
-- step a wall frame `len` further north along the sphere it sits on
local function wallBend(cf,len)
    local r=cf.Position.Magnitude
    local a=len/max(r,.1)
    return cf*C(0,0,-r)*R(-a,0,0)*C(0,0,r)
end
local function tryItem(S,name,b,h,w,mode)
    local fn=I[name]
    if not fn then return false end
    for _=1,3 do
        local A,T,ok=itemAdder(S)
        fn(A,b,h,w,S.rng,S.P,mode=="wall" and wallBend or nil)
        if ok() and #T>0 then return commit(S,T) end
        h*=.78 w*=.78
    end
    return false
end
local GOLD=2.39996323

-- the seabed apron: from the floor's edge up to the horizon (unit radius / height pairs); it is the ground
-- everything stands on, and it stays clear of the radius sphere (nearest ~.946)
local function apronY(S,r)
    local P=S.apronP
    if r<=P[1][1] then return FU end
    for i=2,#P do
        if r<=P[i][1] then
            local a,b=P[i-1],P[i]
            return a[2]+(b[2]-a[2])*(r-a[1])/(b[1]-a[1])
        end
    end
    return P[#P][2]
end
local function standFrame(S,rho,lon,sink)
    local y=apronY(S,rho)-(sink or .01)
    local p=V(cos(lon)*rho,y,sin(lon)*rho)
    return CFrame.lookAt(p,V(0,y,0)),y
end
local function placeWall(S,list,count)
    local rng=S.rng
    local off=rng:NextNumber()*2*pi
    for i=1,count do
        local name=list[(i-1)%#list+1]
        local lon=off+i*GOLD+jit(rng,.15)
        local tall=(name=="kelp" or name=="cliff" or name=="pillar" or name=="spire" or name=="bigshard" or name=="tower")
        local rho=if tall then .905+.04*rng:NextNumber() else .84+.1*rng:NextNumber()
        local b,y0=standFrame(S,rho,lon,.012)
        local top=sqrt(max(.975^2-rho*rho,0))
        local h=if tall then (top-y0)*(.5+.45*rng:NextNumber()) else .08+.1*rng:NextNumber()
        local a=ASPECT[name] or .6
        local w=min(a*h,.2)
        if tall or y0+h>-.05 then w=min(w,max(2*(rho-.885),.02)) end
        tryItem(S,name,b*R(0,jit(rng,.4),0),h,w,"stand")
    end
end
-- the far skyline: two rows of overlapping peaks / mounds / buildings right around the seabed horizon
local RIDGE={[1]="reef",[2]="reef",[3]="rock",[4]="crystal",[5]="rock",[6]="city",[7]="rock",[8]="rock",[9]="ice",
    [10]="city",[11]="crystal",[12]="crystal",
    [13]="rock",[14]="crystal",[15]="rock",[16]="rock",[17]="city",[18]="rock",[19]="city",[20]="ice",[21]="crystal",[22]="reef"}
-- an asymmetric peak in a wall frame: base centred at cf, left / right half-widths, height, thickness
local function peak(A,cf,wl,wr,h,t,c,turn)
    t=max(t,min((wl+wr)*.4,.09))
    local q=cf*R(0,pi/2+(turn or 0),0)
    A.W(q*C(0,h*.5,-wl*.5),V(t,h,wl),c)
    A.W(q*C(0,h*.5,wr*.5)*R(0,pi,0),V(t,h,wr),c)
end
local function placeRidge(S,count)
    if count<=0 then return end
    local rng,P=S.rng,S.P
    local style=RIDGE[S.zone]
    for row=1,2 do
        local n=if row==1 then math.ceil(count*.6) else floor(count*.4)
        local r=if row==1 then .99 else .95
        local la=if row==1 then -9 else -15
        for i=1,n do
            local lon=S.lon0+(i-1+rng:NextNumber()*.5)*2*pi/max(n,1)+row*.7
            local lat=la+jit(rng,2.5)
            local span=2*pi*r*cos(rad(lat))/max(n,1)
            local w=span*(1.15+.35*rng:NextNumber())
            local h=(if row==1 then .05 else .03)+(if row==1 then .1 else .07)*rng:NextNumber()
            local b=standFrame(S,if row==1 then .952 else .9,lon,.012)
            local A,T,ok=itemAdder(S)
            local rock=if style=="ice" and P.ice then pick(rng,P.ice) elseif style=="city" and P.stone then pick(rng,P.stone) else P.rock
            rock=shade(rock,-.1*row+.04)
            if style=="reef" then
                for k=1,3 do
                    A.S(b*C(w*(k-2)*.22+jit(rng,w*.05),h*.3,jit(rng,.01)),min(h*(.7+.5*rng:NextNumber()),.07),pick(rng,P.coral))
                end
                peak(A,b*C(w*.05,0,.01),w*.35,w*.3,h*.9,.05,rock,jit(rng,.6))
            elseif style=="city" then
                A.B(b*C(-w*.24,h*.45,0),V(w*.16,h*.9,.04),rock)
                A.B(b*C(w*.02,h*.3,0),V(w*.24,h*.6,.045),shade(rock,.05))
                A.B(b*C(w*.26,h*.65,0),V(w*.1,h*1.3,.035),shade(rock,-.05))
                peak(A,b*C(w*.26,h*1.3,0),w*.05,w*.05,h*.25,.035,shade(rock,-.05))
                if P.gold then A.B(b*C(w*.02,h*.62,0),V(w*.05,h*.08,.03),P.glow,true) end
            elseif style=="crystal" then
                peak(A,b*C(-w*.12,0,0)*R(0,0,jit(rng,.15)),w*.07,w*.1,h*1.4,.035,rock)
                peak(A,b*C(w*.14,0,0)*R(0,0,jit(rng,.2)),w*.05,w*.06,h*1.9,.03,shade(pick(rng,P.coral),-.2))
            else
                peak(A,b*C(jit(rng,w*.08),0,0),w*(.25+.2*rng:NextNumber()),w*(.25+.2*rng:NextNumber()),h,.045,rock,jit(rng,.7))
                peak(A,b*C(w*.3,0,-.003),w*.16,w*.22,h*.55,.04,shade(rock,.06),jit(rng,.7))
            end
            if ok() then commit(S,T,if row==1 then .3 else .2) end
        end
    end
end
local function placeSlope(S,list,count)
    local rng=S.rng
    local off=rng:NextNumber()*2*pi
    for i=1,count do
        local name=list[(i-1)%#list+1]
        local lon=off+i*GOLD
        local rho=S.floorR+.04+(.82-S.floorR)*rng:NextNumber()
        local a=ASPECT[name] or .6
        local h=.04+.07*rng:NextNumber()
        local w=min(a*h,.14)
        local b=standFrame(S,rho,lon,h*.1)
        tryItem(S,name,b*R(0,jit(rng,.5),0),h,w,"slope")
    end
end
local function placeFloor(S,list,count)
    local rng=S.rng
    local fr=S.floorR
    for i=1,count do
        local name=list[(i-1)%#list+1]
        local lon=rng:NextNumber()*2*pi
        local d=fr*(.72+.22*rng:NextNumber())
        local a=ASPECT[name] or .6
        -- tallest that stays clear of the radius sphere at this distance
        local inner=max(d-.03,0)
        local hmax=-FU-sqrt(max(LIM*LIM-inner*inner,0))
        local h=hmax*(.6+.35*rng:NextNumber())
        if h>.01 then
            local w=min(a*h,.12)
            local p=V(cos(lon)*d,FU,sin(lon)*d)
            tryItem(S,name,CFrame.lookAt(p,V(0,FU,0))*R(0,jit(rng,.6),0),h,w,"floor")
        end
    end
end
local function placeGround(S,list,count)
    local rng=S.rng
    local fr=S.floorR
    for i=1,count do
        local name=list[(i-1)%#list+1]
        local lon=rng:NextNumber()*2*pi
        local d=fr*(.25+.7*sqrt(rng:NextNumber()))
        local w=.03+.05*rng:NextNumber()
        local p=V(cos(lon)*d,FU,sin(lon)*d)
        tryItem(S,name,C(p)*R(0,rng:NextNumber()*6.28,0),w,w,"ground")
    end
end
local function placeFloat(S,list,count)
    local rng=S.rng
    if #list==0 then return end
    for i=1,count do
        local name=list[(i-1)%#list+1]
        local big=name=="planet"
        local w=if big then .05+.05*rng:NextNumber() else .04+.04*rng:NextNumber()
        local r=.985-w*(if big then .55 else .8)
        local lat=if big then 15+rng:NextNumber()*45 else -8+rng:NextNumber()*58
        local p=sph(lat,rng:NextNumber()*2*pi,r)
        tryItem(S,name,CFrame.lookAt(p,Vector3.zero)*R(jit(rng,.3),jit(rng,.3),jit(rng,.3)),w,w,"float")
    end
end
local function colorKey(P,k)
    if k=="white" then return WHITE end
    if k=="coral1" then return P.coral[1] end
    if k=="coral3" then return P.coral[3] or P.coral[1] end
    if k=="plant" then return P.plant[1] end
    return P[k] or P.glow
end
local SOFT="rbxasset://textures/particles/smoke_main.dds" -- built-in soft puff (glows, plankton, shafts, nebulae)
local STAR="rbxasset://textures/particles/sparkles_main.dds" -- built-in four-point sparkle (stars)
-- stars / plankton: soft glowing dots on the water (beams, so they cost no parts)
local function placeDots(S,keys,count)
    if not keys then return end
    local rng=S.rng
    for _=1,count do
        local lat=6+84*sqrt(rng:NextNumber())
        local lon=rng:NextNumber()*2*pi
        local p=sph(lat,lon,.985)
        local e=V(-sin(lon),0,cos(lon))
        local n=p.Unit:Cross(e)
        local star=S.zone==11 or S.zone==12 or S.zone==17 or S.zone==20 or S.zone==21
        local s=(if star then .02 else .012)+.022*rng:NextNumber()^2
        S.beamFn(S,p-e*s*.5,p+e*s*.5,n,s,s,CS(colorKey(S.P,pick(rng,keys))),NS(0),1,false,0,if star then STAR else SOFT)
    end
end

---------------------------------------------------------------------------------------------------------------
-- Beams: water, floor, backing, halo, shafts, nebulae
---------------------------------------------------------------------------------------------------------------
-- nearest distance from the origin to the segment p0-p1 (a beam's centre line; its width runs along the shell)
local function segNear(p0,p1)
    local d=p1-p0
    local l2=d:Dot(d)
    if l2<1e-12 then return p0.Magnitude end
    local t=math.clamp(-p0:Dot(d)/l2,0,1)
    return (p0+d*t).Magnitude
end
local function beam(S,p0,p1,y,w0,w1,col,tr,le,face,z,tex)
    if segNear(p0,p1)<LIM then S.dropped=(S.dropped or 0)+1 return nil end
    table.insert(S.beams,{p0=p0,p1=p1,y=y,w0=w0,w1=w1,c=col,t=tr or NS(0),le=le or 0,face=face==true,z=z or 0,tex=tex or ""})
    return #S.beams
end
local OPAQUE=NS(0)
-- one water layer (n columns, lats rings at radius Rv) plus its floor fan
local function waterLayer(S,n,lats,Rv,lon0,floorY,z)
    local P=S.P
    local step=2*pi/n
    for j=0,n-1 do
        local lon=lon0+(j+.5)*step
        local dir=V(cos(lon),0,sin(lon))
        local east=V(-sin(lon),0,cos(lon))
        local half=sin(pi/n)
        local cc=cos(pi/n)
        local function ring(lat)
            local la=rad(lat)
            return dir*(cos(la)*cc*Rv)+V(0,sin(la)*Rv,0),2*cos(la)*half*Rv
        end
        for i=1,#lats-1 do
            local a,wa=ring(lats[i])
            local b,wb=ring(lats[i+1])
            local d=(b-a)
            local ext=d.Unit*(.006*Rv)
            -- colours at five points along the chord
            local keys={}
            for k=0,4 do
                local t=k/4
                table.insert(keys,CK(t,water(P,latOf(a:Lerp(b,t)))))
            end
            beam(S,a-ext,b+ext,east,wa*1.025+.004,wb*1.025+.004,CS(keys),OPAQUE,0,false,z)
        end
        -- floor fan: centre to the first ring's chord middle
        local e0,we=ring(lats[1])
        local c0=V(0,floorY,0)
        local edge=V(e0.X,floorY,e0.Z)
        local out=(edge-c0).Unit*(.006*Rv)
        -- floor colour by distance from the centre (both layers agree wherever they overlap)
        local len=(edge+out-c0).Magnitude
        local keys={}
        for k=0,4 do
            local x=math.clamp(len*k/4/S.floorR,0,1)
            local c=if x<.55 then P.floorC:Lerp(P.floorC:Lerp(P.seaNear,.45),x/.55) else P.floorC:Lerp(P.seaNear,.45):Lerp(P.seaNear,(x-.55)/.45)
            table.insert(keys,CK(k/4,c))
        end
        beam(S,c0,edge+out,east,0,we*1.025+.004,CS(keys),OPAQUE,0,false,0)
    end
end
local function water3(S)
    local L=S.layout
    -- No ZOffset anywhere: a negative ZOffset pulls a beam toward the camera and, from some off-centre camera
    -- positions, makes the water draw over the creature (flat cover). Layering comes from geometry only: every
    -- relief, glow and shaft sits inside the water radius.
    waterLayer(S,L.n,L.lats,L.Rv,S.lon0,FU,0)
    -- a second, identical-colour layer just behind, turned half a column: a beam is not quite opaque, so one
    -- layer lets a trace of the sky through (and shows its overlaps); two make it solid and keep the surface
    -- closed if a piece of either is ever dropped
    local Rv2=L.Rv*1.03
    local lats2=table.clone(L.lats)
    local fy=FU-.04 -- well below the first floor, so it always sorts behind it
    lats2[1]=math.deg(asin(math.clamp(fy/Rv2,-1,1)))
    waterLayer(S,L.n,lats2,Rv2,S.lon0+pi/L.n,fy,0)
    -- a small cap just under the pole, where all the columns' tips meet
    local y=L.Rv*.975
    beam(S,V(-.035,y,0),V(.035,y,0),Vector3.zAxis,.07,.07,CS(water(S.P,90)),OPAQUE,0,false,0)
end
local function apron(S)
    local P=S.P
    local n=S.layout.n
    local pts=S.apronP
    local half=sin(pi/n)
    for j=0,n-1 do
        local lon=S.lon0+(j+.5)*2*pi/n
        local dir=V(cos(lon),0,sin(lon))
        local east=V(-sin(lon),0,cos(lon))
        for i=1,#pts-1 do
            local a=dir*pts[i][1]+V(0,pts[i][2],0)
            local b=dir*pts[i+1][1]+V(0,pts[i+1][2],0)
            local ext=(b-a).Unit*.008
            local keys={}
            for k=0,3 do
                local t=k/3
                table.insert(keys,CK(t,water(P,latOf(a:Lerp(b,t)))))
            end
            beam(S,a-ext,b+ext,east,2*pts[i][1]*half*1.04+.004,2*pts[i+1][1]*half*1.04+.004,CS(keys),OPAQUE,0,false,0)
        end
    end
end
-- the light overhead: two soft glows (a wide one and a bright core) right under the water's top
local function halo(S,kind)
    if not kind then return end
    local P=S.P
    local col,core,tr0,le,rr
    if kind=="sun" then col,core,tr0,le,rr=P.zen:Lerp(WHITE,.45),P.zen:Lerp(WHITE,.85),.15,.8,.43
    elseif kind=="dim" then col,core,tr0,le,rr=P.top:Lerp(WHITE,.3),P.top:Lerp(WHITE,.6),.4,.6,.4
    elseif kind=="glow" then col,core,tr0,le,rr=P.rim,P.rim:Lerp(WHITE,.5),.5,.8,.38
    elseif kind=="heat" then col,core,tr0,le,rr=P.rim,P.accent,.6,.6,.34
    else col,core,tr0,le,rr=P.rim:Lerp(P.accent,.5),P.accent:Lerp(WHITE,.5),.3,.9,.36 end -- nova
    local a=S.lon0
    for k=1,2 do
        local r=if k==1 then rr else rr*.42
        local y=if k==1 then .89 else .93
        local d=V(cos(a),0,sin(a))
        beam(S,V(0,y,0)-d*r,V(0,y,0)+d*r,V(-sin(a),0,cos(a)),2*r,2*r,CS(if k==1 then col else core),
            NS({NK(0,1),NK(.3,if k==1 then tr0 else tr0*.5),NK(.7,if k==1 then tr0 else tr0*.5),NK(1,1)}),le,false,0,SOFT)
        a+=pi/4
    end
end
local function shafts(S,kind,count)
    if not kind or count<=0 then return end
    local P=S.P
    local rng=S.rng
    for i=1,count do
        local lon=S.lon0+i*2*pi/count+jit(rng,.3)
        -- one chord of at most 44 degrees at r=.97 keeps the whole shaft clear of the radius sphere
        local r=.97
        local la0=54+jit(rng,6)
        local la1=la0-44
        if kind=="heat" then la0=-6+jit(rng,3) la1=la0+44 end
        local p0,p1=sph(la0,lon,r),sph(la1,lon+jit(rng,.1),r)
        local col=if kind=="sun" then P.zen:Lerp(WHITE,.5)
            elseif kind=="heat" then P.rim
            else P.rim:Lerp(P.top,.4)
        local t0=if kind=="sun" then .1 elseif kind=="heat" then .3 else .45
        local w=.06+.05*rng:NextNumber()
        local y=((p0+p1).Unit):Cross((p1-p0).Unit).Unit
        local id=beam(S,p0,p1,y,w*.7,w*1.5,CS(col),NS({NK(0,t0),NK(.6,(t0+1)*.5),NK(1,1)}),1,false,0,SOFT)
        if id then table.insert(S.shafts,{beam=id,w0=w*.7,w1=w*1.5,ph=rng:NextNumber()*6.28,sp=.3+.3*rng:NextNumber()}) end
    end
end
local function nebulae(S,keys,count)
    if not keys then return end
    local P=S.P
    local rng=S.rng
    for i=1,count do
        local lon=S.lon0+rng:NextNumber()*2*pi
        local lat=20+rng:NextNumber()*45
        local span=.45+.2*rng:NextNumber()
        local r=.97
        local p0=sph(lat+jit(rng,10),lon-span*.5,r)
        local p1=sph(lat+jit(rng,10),lon+span*.5,r)
        local mid=(p0+p1).Unit
        local dir=(p1-p0).Unit
        local y=mid:Cross(dir).Unit
        local c=colorKey(P,pick(rng,keys))
        local w=.2+.2*rng:NextNumber()
        beam(S,p0,p1,y,w*.7,w,CS(c,colorKey(P,pick(rng,keys))),NS({NK(0,1),NK(.25,.2),NK(.75,.3),NK(1,1)}),.7,false,0,SOFT)
    end
end

---------------------------------------------------------------------------------------------------------------
-- Particles
---------------------------------------------------------------------------------------------------------------
local function emitters(S,kind,bubbles)
    local P=S.P
    -- ceiling drift layer: a flat box high in the shell (all of it clear of the radius sphere)
    local top=.9+.02
    local half=sqrt(max(.975^2-top^2,0))*.9
    table.insert(S.emit,{cf=C(0,top,0),size=V(half*2,.03,half*2),kind=kind,c=P.rim:Lerp(WHITE,.4)})
    if bubbles then
        local rng=S.rng
        for i=1,bubbles do
            local lon=S.lon0+i*2.3+rng:NextNumber()
            local d=.935
            local y0=-sqrt(max(.975^2-d*d,0))*.9
            table.insert(S.emit,{cf=C(cos(lon)*d,y0,sin(lon)*d),size=V(.02,.01,.02),kind=if S.zone==8 then "smoke" else "bubbles",
                rise=-2*y0,c=P.rim})
        end
    end
end

---------------------------------------------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------------------------------------------
local function plan(zone,tier,tierKey,seed)
    local S=newSpec(zone,tier,seed)
    S.layout=layoutOf(tier,tierKey)
    S.lon0=S.rng:NextNumber()*2*pi
    S.floorR=cos(rad(S.layout.lf))*S.layout.Rv*cos(pi/tier.n)
    S.apronP={{S.floorR*.96,FU},{.76,-.595},{.955,-.205}}
    S.beamFn=beam
    local rc=RECIPE[zone]
    water3(S)
    apron(S)
    halo(S,rc.halo)
    shafts(S,rc.shaft,tier.shafts)
    nebulae(S,rc.nebula,if tier==Q.high then 5 elseif tier==Q.medium then 3 else 2)
    -- reliefs, most important first
    placeDots(S,rc.dots,tier.dots)
    placeRidge(S,tier.ridge)
    placeWall(S,rc.wall,tier.wall)
    placeFloat(S,rc.float,tier.float)
    placeSlope(S,rc.slope,tier.slope)
    placeFloor(S,rc.floor,tier.floor)
    placeGround(S,rc.ground,tier.ground)
    local nb=if rc.bubbles then tier.bubbles else 0
    emitters(S,rc.parts,nb)
    return S
end

local function take(h,cls,i)
    local list=h.parts[cls]
    local p=list[i]
    if not p then p=newPart(cls) list[i]=p end
    return p
end
local function attachment(h,i)
    local a=h.atts[i]
    if not a then a=Instance.new("Attachment") a.Name="W" h.atts[i]=a end
    return a
end
local function beamAt(h,i)
    local b=h.beams[i]
    if not b then
        b=Instance.new("Beam")
        b.Segments=1
        b.LightInfluence=0
        b.Texture=""
        b.Name="Water"
        h.beams[i]=b
    end
    return b
end
-- A FaceCamera=false Beam faces along its attachments' Axis (X) and spreads its width along SecondaryAxis (Y).
-- So X must be the ribbon's normal, never the strip direction: with X along the strip the facing is degenerate
-- and the engine turns the ribbon toward the camera, which from off-centre views leaves sky stripes or lets a
-- strip behind the camera cover the whole frame. X = normal (y x dir), Y = width direction.
local function frame(pos,y,dir)
    y=(y-dir.Unit*y:Dot(dir.Unit))
    if y.Magnitude<1e-4 then y=dir:Cross(Vector3.yAxis) if y.Magnitude<1e-4 then y=dir:Cross(Vector3.xAxis) end end
    y=y.Unit
    local x=y:Cross(dir).Unit
    return CFrame.fromMatrix(pos,x,y)
end
local function setEmitter(pe,e,u,reduced)
    pe.LightEmission=1
    pe.LightInfluence=0
    pe.Rotation=NumberRange.new(0,360)
    pe.RotSpeed=NumberRange.new(-20,20)
    pe.TimeScale=if reduced then .25 else 1
    pe.Drag=0
    pe.LockedToPart=false
    pe.Shape=Enum.ParticleEmitterShape.Box
    pe.ShapeStyle=Enum.ParticleEmitterShapeStyle.Volume
    if e.kind=="bubbles" or e.kind=="smoke" then
        local life=6
        local rise=e.rise*u
        pe.EmissionDirection=Enum.NormalId.Top
        pe.Speed=NumberRange.new(rise/life*.85,rise/life)
        pe.Lifetime=NumberRange.new(life*.9,life)
        pe.SpreadAngle=Vector2.new(3,3)
        pe.Acceleration=Vector3.zero
        pe.Rate=if e.kind=="smoke" then 4 else 6
        if e.kind=="smoke" then
            pe.Color=CS(Color3.fromHex("FFDB53"),Color3.fromHex("5A2A35"))
            pe.Size=NS({NK(0,u*.006),NK(1,u*.03)})
            pe.Transparency=NS({NK(0,.4),NK(.7,.75),NK(1,1)})
            pe.LightEmission=.6
        else
            pe.Color=CS(WHITE,e.c)
            pe.Size=NS({NK(0,u*.004),NK(1,u*.009)})
            pe.Transparency=NS({NK(0,.35),NK(.8,.5),NK(1,1)})
        end
    else
        pe.EmissionDirection=Enum.NormalId.Bottom
        pe.SpreadAngle=Vector2.new(60,60)
        local life=9
        pe.Lifetime=NumberRange.new(life*.7,life)
        local drift=u*.004
        pe.Speed=NumberRange.new(drift*.3,drift)
        pe.Acceleration=Vector3.zero
        local col=e.c
        local size,rate,tr=u*.004,18,.45
        if e.kind=="embers" then col=Color3.fromHex("FF9F43") size,rate=u*.004,14
        elseif e.kind=="snow" then col=Color3.fromHex("F2FCFF") size,rate=u*.005,20
        elseif e.kind=="sparkle" then col=Color3.fromHex("FFF3C4") size,rate,tr=u*.005,14,.3
        elseif e.kind=="plankton" then size,rate=u*.0035,22 end
        pe.Color=CS(col)
        pe.Size=NS({NK(0,0),NK(.2,size),NK(.8,size),NK(1,0)})
        pe.Transparency=NS({NK(0,1),NK(.2,tr),NK(.8,tr),NK(1,1)})
        pe.Rate=rate
    end
end

local function clampSize(s)
    return V(math.clamp(s.X,.05,MAXP),math.clamp(s.Y,.05,MAXP),math.clamp(s.Z,.05,MAXP))
end

--[[ Shell.build(zone, opts) -> Model (unparented)
  zone: 1..22 (Biome.resolve's key) or the biome name
  opts.center: CFrame (only its position and yaw are used) - the creature / scene centre
  opts.radius: studs; nothing of the shell comes closer than this to the centre (typ. 160..800, works 50..2500)
  opts.quality: "high" | "medium" | "low" (or 3 / 2 / 1, the Dressing tiers)
  opts.reduced: true = reduced motion (particles slowed, Shell.step does nothing)
  opts.seed: number (deterministic layout per catch)
]]
function Shell.build(zone,opts)
    opts=opts or {}
    zone=zoneOf(zone)
    local tier,tierKey=tierOf(opts.quality)
    local radius=math.clamp(tonumber(opts.radius) or 300,20,4000)
    local center=opts.center or CFrame.new()
    if typeof(center)=="Vector3" then center=CFrame.new(center) end
    local _,yaw=center:ToEulerAnglesYXZ()
    local origin=CFrame.new(center.Position)*R(0,yaw,0)
    local seed=floor(tonumber(opts.seed) or 1)%2147483646+1
    local S=plan(zone,tier,tierKey,seed)
    local u=radius*K -- studs per shell unit
    local reduced=opts.reduced==true

    local h=idle
    idle=nil
    if not alive(h) then h=newHandle() end
    h.zone,h.radius,h.u,h.reduced,h.origin=zone,radius,u,reduced,origin
    h.anchor.CFrame=origin
    -- parts
    local used={Part=0,WedgePart=0}
    local MAT_N,MAT_S=Enum.Material.Neon,Enum.Material.SmoothPlastic
    local SHAPE={B=Enum.PartType.Block,S=Enum.PartType.Ball,Y=Enum.PartType.Cylinder}
    for _,pc in ipairs(S.parts) do
        local cls=if pc.k=="W" then "WedgePart" else "Part"
        used[cls]+=1
        local p=take(h,cls,used[cls])
        if cls=="Part" then p.Shape=SHAPE[pc.k] end
        p.Size=clampSize(pc.s*u)
        p.CFrame=origin*(pc.cf.Rotation+pc.cf.Position*u)
        p.Color=pc.c
        p.Material=if pc.n then MAT_N else MAT_S
        p.Transparency=pc.t
        p.Parent=h.root
    end
    for cls,l in pairs(h.parts) do
        for i=used[cls]+1,#l do l[i].Parent=nil end
    end
    -- beams
    local na=0
    for i,bs in ipairs(S.beams) do
        local b=beamAt(h,i)
        local dir=bs.p1-bs.p0
        na+=1
        local a0=attachment(h,na)
        a0.CFrame=frame(bs.p0*u,bs.y,dir)
        a0.Parent=h.anchor
        na+=1
        local a1=attachment(h,na)
        a1.CFrame=frame(bs.p1*u,bs.y,dir)
        a1.Parent=h.anchor
        b.Attachment0,b.Attachment1=a0,a1
        b.Width0,b.Width1=bs.w0*u,bs.w1*u
        b.Color=bs.c
        b.Transparency=bs.t
        b.LightEmission=bs.le
        b.FaceCamera=bs.face
        b.ZOffset=0 -- never offset (see water3)
        b.Texture=bs.tex
        b.TextureMode=Enum.TextureMode.Stretch
        b.TextureLength=1
        b.TextureSpeed=0 -- a still sprite (the default scrolls it)
        b.Enabled=true
        b.Parent=h.anchor
    end
    for i=#S.beams+1,#h.beams do h.beams[i].Enabled=false h.beams[i].Parent=nil end
    for i=na+1,#h.atts do h.atts[i].Parent=nil end
    -- emitters
    for i,e in ipairs(S.emit) do
        local x=h.emit[i]
        if not x then
            local p=newPart("Part")
            p.Name="ShellParticles"
            p.Transparency=1
            local pe=Instance.new("ParticleEmitter")
            pe.Parent=p
            x={part=p,pe=pe}
            h.emit[i]=x
        end
        x.part.Size=clampSize(e.size*u)
        x.part.CFrame=origin*(e.cf.Rotation+e.cf.Position*u)
        setEmitter(x.pe,e,u,reduced)
        x.pe.Enabled=true
        x.part.Parent=h.root
    end
    for i=#S.emit+1,#h.emit do h.emit[i].pe.Enabled=false h.emit[i].part.Parent=nil end
    h.shafts={}
    for _,sh in ipairs(S.shafts) do
        table.insert(h.shafts,{beam=h.beams[sh.beam],w0=sh.w0*u,w1=sh.w1*u,ph=sh.ph,sp=sh.sp})
    end
    h.nParts=S.count+1+#S.emit
    h.nBeams=#S.beams
    h.root.WorldPivot=origin
    h.root:SetAttribute("ShellZone",zone)
    h.root:SetAttribute("ShellRadius",radius)
    h.root:SetAttribute("ShellParts",h.nParts)
    h.root:SetAttribute("ShellBeams",h.nBeams)
    h.root:SetAttribute("ShellWaterRadius",S.layout.Rv*u) -- the water surface's vertex radius (studs)
    h.root.Parent=nil
    handles[h.root]=h
    return h.root
end

-- Optional per-frame shimmer of the light shafts (a few number writes). Never needed for correctness.
function Shell.step(model,t)
    local h=handles[model]
    if not h or h.reduced then return end
    for _,s in ipairs(h.shafts) do
        local k=1+.18*sin(t*s.sp+s.ph)
        s.beam.Width0=s.w0*k
        s.beam.Width1=s.w1*(2-k)
    end
end

-- Stats for budgets / debugging
function Shell.stats(model)
    local h=handles[model]
    if not h then return nil end
    return {parts=h.nParts,beams=h.nBeams,zone=h.zone,radius=h.radius,unit=h.u}
end

function Shell.release(model)
    local h=handles[model]
    if not h then
        if typeof(model)=="Instance" then model:Destroy() end
        return
    end
    model.Parent=nil
    for _,e in ipairs(h.emit) do pcall(function() e.pe.Enabled=false e.pe:Clear() end) end
    if idle and idle~=h then pcall(function() idle.root:Destroy() end) end
    idle=h
end
function Shell.unload()
    if idle then pcall(function() idle.root:Destroy() end) idle=nil end
end
return Shell
