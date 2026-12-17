--!nonstrict
-- OceanReveal / Cues (Lift For Sea Monsters, phase 22). Size cues BEFORE the reveal: the player feels how
-- big the catch is before seeing it. Presentation only: never money, odds, rarity, strength or saves.
--
-- Strength follows ONE number: the catch's visual length in studs (ReplicatedStorage.Ocean.CreatureSizing:
-- natural span x visual size factor x mild rarity factor = Stage's state.span). Never income, never rarity
-- alone: a big Common still feels big, a tiny Secret still nibbles. Bands, blended smoothly on log length:
--   tiny < 5 <= small < 12 <= large < 30 <= massive < 70 <= giant
--   tiny / small : the bait twitches (nibbles) and little bubble puffs rise from it
--   large+       : a soft shadow sweeps across the set (screen shade + the stage lamp dims)
--   massive+     : plants sway away, bubbles are shoved aside, the chain creaks (sound + swing), and the
--                  creature's own silhouette passes behind the bait, disappears, then rises from below
--   giant only   : the reveal's own sounds muffle (EqualizerSoundEffect children) just before it appears
-- Everything runs on the kit's 9.92 s timeline (Motion: blink cut 5.405, bite 8.09..8.40, reveal 8.425) and
-- is over before the cut / the bite, identical for the three POVs (the silhouette path is laid out in the
-- current POV's own camera axes). Reduced motion: no sweeping, swinging or swaying; the silhouette fades
-- in place; sounds stay. LowFX: fewer bubbles, no dressing sway. No Lighting, no SoundService-wide effect.
--
-- Pure (testable without Roblox): Cues.band(L), Cues.weights(L), Cues.plan(L, seed), Cues.sample(plan, t,
-- reduced, out), Cues.bubble(plan, slot, j, t), Cues.basis(frame, aspect), Cues.place(plan, mode, u, basis, body)
-- Runtime (Stage): Cues.create(state, o, origin) -> cue | nil, Cues.step(cue, cam, t, f, reduced) -> sample,
-- Cues.clear(cue). Every runtime entry is guarded by the caller (Stage) with pcall.
local Cues={}
local exp,sin,cos,log,clamp,max,min,abs,sqrt,pi=math.exp,math.sin,math.cos,math.log,math.clamp,math.max,math.min,math.abs,math.sqrt,math.pi
local function ease(a,b,x)
    local u=clamp((x-a)/(b-a),0,1)
    return u*u*(3-2*u)
end
local function bell(x,c,w)
    local d=(x-c)/w
    return exp(-d*d)
end
-- smooth 0 -> 1 between lengths a and b, on log length (equal steps for x2 at any size)
local function grow(L,a,b)
    return ease(log(a),log(b),log(max(L,.01)))
end
local PARALLEL=0 -- share of the camera right's depth component the pass keeps (0 = parallel to the wall)
Cues.EDGES=table.freeze({small=5,large=12,massive=30,giant=70})
-- The kit's timeline (OceanReveal.Motion: duration 9.92, cut 5.405, hit 8.425) and the cue times on it.
Cues.T=table.freeze({
    cut=5.405,hit=8.425,
    nibbles=table.freeze({1.95,3.05,3.42,4.15,4.58,4.93}), -- 2 and 5 only for tiny catches
    life=1.1,                                              -- a bubble puff's rise time
    shadow=2.30,                                           -- centre of the shadow sweep (large+)
    pass=table.freeze({1.05,3.55}),                        -- silhouette passes behind the bait (massive+)
    rise=table.freeze({3.85,5.33}),                        -- silhouette approaches from below (massive+)
    creaks=table.freeze({2.30,4.78}),                      -- chain creak (massive+)
    rumbles=table.freeze({1.15,3.80}),                     -- deep displacement swell (massive+)
    puffs=table.freeze({3.05,4.58}),                       -- bubble bloop sounds (tiny / small)
    muffle=table.freeze({4.50,4.92,5.30,5.62}),            -- in, full, release, out (giant)
})
local T=Cues.T
-- Uploaded to the owner's account (phase 22, synthesized): moderation Approved 2026-12-14. A sound that
-- does not load (missing, moderated, no permission) stays silent: Play only when IsLoaded.
Cues.SOUNDS=table.freeze({creak=108348900040204,rumble=101468293978605,puff=80596036400753})

function Cues.band(L)
    return if L<Cues.EDGES.small then "tiny" elseif L<Cues.EDGES.large then "small"
        elseif L<Cues.EDGES.massive then "large" elseif L<Cues.EDGES.giant then "massive" else "giant"
end
-- Cue weights 0..1 from the visual length only. Each blend is centred on its band edge.
function Cues.weights(L)
    assert(type(L)=="number" and L>0 and L<math.huge,"Invalid visual length")
    return {
        length=L,
        band=Cues.band(L),
        tiny=1-grow(L,4.2,6),       -- the extra nibbles
        twitch=1-grow(L,10,16),     -- little movements around the bait (tiny + small)
        shadow=grow(L,10,14.5),     -- a shadow across the set (large and up)
        massive=grow(L,26,35),      -- plants, bubbles, chain, silhouette
        giant=grow(L,60,80),        -- the muffle
    }
end
local function lcg(seed)
    local s=seed%2147483647
    if s<=0 then s+=2147483646 end
    return function()
        s=(s*16807)%2147483647
        return s/2147483647
    end
end
function Cues.seed(text)
    local h=0
    text=tostring(text or "")
    for i=1,#text do h=(h*31+string.byte(text,i))%2147483647 end
    return h
end
-- Everything a catch's cues need, from its visual length and a seed (the catch uid). Pure.
function Cues.plan(L,seed)
    local w=Cues.weights(L)
    local r=lcg((seed or 0)+7)
    local p={w=w,length=L,dir=if (seed or 0)%2==0 then 1 else -1,nibbles={}}
    -- nibble k: weight, direction (radians in the bait's x/y plane), roll sign
    for k,at in ipairs(T.nibbles) do
        local weight=if k==2 or k==5 then w.twitch*w.tiny else w.twitch
        p.nibbles[k]={at=at,w=weight,a=r()*2*pi,roll=if r()<.5 then -1 else 1,spread=r()}
    end
    -- small catches move the bait a bit more than tiny ones; big ones not at all
    p.amp=(.10+.09*grow(L,3,10))*w.twitch
    p.bubble=(.16+.12*grow(L,2.5,10))
    p.shadowW=clamp(.42+.36*log(max(L,1)/12)/log(2),.34,1.45)  -- share of the screen width
    p.shadowA=w.shadow*(.20+.14*w.massive+.08*w.giant)
    p.shadowD=1.25+.95*w.massive                                -- sweep seconds
    p.lampDip=.42*w.shadow+.18*w.massive
    p.sway=.16+.08*w.giant                                      -- plant lean before the cut (radians)
    p.push=.055*w.massive+.03*w.giant                           -- 2D bubble shove (screen share)
    p.swing=.085*w.massive+.04*w.giant                          -- chain swing on a creak (radians)
    p.sil=w.massive                                             -- silhouette darkness
    p.muffle=w.giant
    return p
end
-- One sample of every cue at time t (seconds of the kit timeline). Pure; fills and returns `out`.
function Cues.sample(p,t,reduced,out)
    out=out or {}
    local w=p.w
    -- nibbles: bait offsets in stage studs and radians
    local bx,by,bz,rz=0,0,0,0
    local motion=if reduced then .35 else 1
    for _,n in ipairs(p.nibbles) do
        local d=t-n.at
        if n.w>0 and d>=0 and d<.6 then
            local k=p.amp*n.w*motion*exp(-d*8.5)*sin(d*36)
            bx+=k*cos(n.a)
            by+=k*sin(n.a)*.7
            bz+=k*.35*sin(n.a*2)
            rz+=k*n.roll*.9
        end
    end
    -- creaks: the chain swings and twists, the bait follows; gone before the bite
    local swing,twist=0,0
    if p.swing>0 and not reduced then
        for i,at in ipairs(T.creaks) do
            local d=t-at
            if d>=0 then
                local k=p.swing*exp(-d*1.55)*(if i==2 then 1.15 else 1)
                swing+=k*sin(d*7.2)
                twist+=k*.8*sin(d*4.1+.6)
            end
        end
        local calm=1-ease(6.9,7.8,t)
        swing*=calm twist*=calm
        bx+=swing*1.1
    end
    out.bx,out.by,out.bz,out.rz,out.rx,out.ry=bx,by,bz,rz,0,twist*.5
    out.swing,out.twist=swing,twist
    -- shadow sweep (screen space) and the stage lamp dip
    local half=p.shadowD*.5
    local sweep=clamp((t-(T.shadow-half))/p.shadowD,0,1)
    local env=if t<T.shadow-half-.25 or t>T.shadow+half+.25 then 0 else ease(-.25,.30,t-(T.shadow-half))*(1-ease(p.shadowD-.30,p.shadowD+.25,t-(T.shadow-half)))
    -- the rising silhouette darkens the set a second time, without a sweep (a wide, centred shade)
    local rising=if p.sil>0 then .55*bell(t,4.85,.42)*p.sil else 0
    local centred=reduced or rising>env
    env=max(env,rising)
    out.shadowA=p.shadowA*env
    local travel=p.shadowW+1
    out.shadowX=if centred then .5 else .5+p.dir*(sweep-.5)*travel
    out.shadowW=if centred then 1.6 else p.shadowW
    out.shadowRot=if centred then 0 else -8*p.dir
    out.lamp=1-p.lampDip*env
    -- plants and dressing: how far they lean away (0..1 of the lean; direction from the runtime): the pass,
    -- the rise, and after the cut while the creature settles at the bait (within the set's own sway range)
    local lean=bell(t,2.35,.75)+1.15*bell(t,4.95,.42)+bell(t,5.85,.5)+.55*bell(t,6.85,.6)
    out.sway=if reduced then 0 else p.w.massive*min(1,lean)*(1-ease(7.3,7.95,t))
    out.push=if reduced then 0 else p.push*(bell(t,2.35,.6)+bell(t,4.95,.35))
    -- silhouette: 0 none, 1 pass, 2 rise; u 0..1 through its window; fade 0..1
    out.mode,out.u,out.fade=0,0,0
    if p.sil>.04 and t<T.cut then
        local a,b=T.pass[1],T.pass[2]
        local c,d=T.rise[1],T.rise[2]
        if t>=a and t<b then
            out.mode,out.u=1,(t-a)/(b-a)
            out.fade=if reduced then ease(0,.3,out.u)*(1-ease(.7,1,out.u)) else ease(.02,.12,out.u)*(1-ease(.86,.97,out.u))
        elseif t>=c and t<d then
            out.mode,out.u=2,(t-c)/(d-c)
            out.fade=if reduced then ease(.35,.7,out.u)*(1-ease(.94,1,out.u)) else ease(0,.12,out.u)*(1-ease(.97,1,out.u))
        end
    end
    -- the muffle (giant): in, hold, release with the blink cut
    local m=T.muffle
    out.muffle=p.muffle*ease(m[1],m[2],t)*(1-ease(m[3],m[4],t))
    return out
end
-- Bubble j (1..3) of puff slot s (1..3) at time t: the latest nibble of that slot still rising.
-- Returns visible, dx, dy, dz (studs from the bait), size.
function Cues.bubble(p,slot,j,t)
    for k=#p.nibbles,1,-1 do
        local n=p.nibbles[k]
        if (k-1)%3+1==slot and n.w>.03 then
            local d=t-n.at-(j-1)*.06
            if d>=0 and d<T.life and t<T.cut-.02 then
                local u=d/T.life
                local a=n.a+j*2.1
                local r=.18+.22*n.spread
                local dx=r*cos(a)+.10*sin(d*9+j)
                local dz=r*sin(a)*.6
                local dy=.15+1.9*u*(1+.2*j)
                local size=p.bubble*n.w*(.65+.25*j)*(1-ease(.75,1,u))*ease(0,.12,u)
                return size>.01,dx,dy,dz,size
            end
        end
    end
    return false,0,0,0,0
end
-- The camera axes of a motion frame (OceanReveal.Motion.sample output), as plain numbers.
local function unit(x,y,z)
    local l=sqrt(x*x+y*y+z*z)
    if l<1e-6 then return 0,0,1 end
    return x/l,y/l,z/l
end
local function cross(ax,ay,az,bx,by,bz)
    return ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx
end
function Cues.basis(f,aspect)
    local bx,by,bz=unit(f.cx-f.tx,f.cy-f.ty,f.cz-f.tz)       -- towards the camera
    local lx,ly,lz=-bx,-by,-bz                                -- look
    local rx,ry,rz=unit(cross(lx,ly,lz,0,1,0))                -- right = look x worldUp
    local ux,uy,uz=cross(rx,ry,rz,lx,ly,lz)                   -- up = right x look
    local dx,dy,dz=f.cx-f.tx,f.cy-f.ty,f.cz-f.tz
    local tv=math.tan(math.rad(f.fov)*.5)
    return {back={bx,by,bz},right={rx,ry,rz},up={ux,uy,uz},focus={f.tx,f.ty,f.tz},
        dist=sqrt(dx*dx+dy*dy+dz*dz),tanV=tv,tanH=tv*aspect}
end
local function comb(o,a,ka,b,kb,c,kc)
    return o[1]+a[1]*ka+b[1]*kb+c[1]*kc,o[2]+a[2]*ka+b[2]*kb+c[2]*kc,o[3]+a[3]*ka+b[3]*kb+c[3]*kc
end
-- Where the creature's mouth (the display's pivot) goes, and its nose (+X) and back (+Y) axes.
-- body = {length, halfY, halfZ, cx} (cx = the bounds centre's x, about -length/2: the body trails the mouth)
-- basis = Cues.basis of the window's reference frame, with .far = the largest camera distance in the window.
-- Returns px,py,pz, xx,xy,xz (nose), yx,yy,yz (back). Pure.
function Cues.place(p,mode,u,basis,body,reduced)
    local L=body.length
    local B,Rt,U,F=basis.back,basis.right,basis.up,basis.focus
    local dir=p.dir
    if mode==1 then
        -- behind the bait, crossing the frame side to side, nose first
        local behind=basis.behind or Cues.passDepth(L,Cues.depthHalf(body),basis)
        local hw=(basis.far+behind)*basis.tanH
        local margin=.22*hw+2
        local s=if reduced then .5 else .12*ease(0,1,u)+.88*u
        local lateral=if reduced then L*.5 else -(hw+margin)+(2*hw+2*margin+L)*s
        local drop=-.10*body.halfY*2+(if reduced then 0 else .05*L*sin(u*pi*2))
        -- the path runs parallel to the set's water wall (constant depth to it, whatever the POV's turn)
        local wx,wy,wz=unit(Rt[1],Rt[2],Rt[3]*PARALLEL)
        local W={wx,wy,wz}
        local px,py,pz=comb(F,B,-behind,W,lateral*dir,U,drop)
        local ux,uy,uz=unit(-wy*wx,1-wy*wy,-wy*wz) -- world up, square to the path
        if body.bank then
            -- wider than tall (rays, winged leviathans): banked, its back to the camera, wings up and down
            local bx,by,bz=cross(wx*dir,wy*dir,wz*dir,ux,uy,uz)
            return px,py,pz,wx*dir,wy*dir,wz*dir,-bx,-by,-bz
        end
        return px,py,pz,wx*dir,wy*dir,wz*dir,ux,uy,uz
    else
        -- rises from below the frame towards the bait, nose up and a little towards the camera
        local behind=basis.behind or Cues.riseDepth(L,Cues.depthHalf(body),basis)
        local hh=(basis.far+behind)*basis.tanV
        local from=-(hh+.15*hh+2)
        local to=basis.riseTo or -.40*(basis.dist+behind)*basis.tanV
        local s=if reduced then 1 else 1-(1-u)^2
        local y=from+(to-from)*s
        local lean=.26
        local nx,ny,nz=U[1]*cos(lean)+B[1]*sin(lean),U[2]*cos(lean)+B[2]*sin(lean),U[3]*cos(lean)+B[3]*sin(lean)
        local px,py,pz=comb(F,B,-behind,U,y,Rt,(if reduced then 0 else .06*L*sin(u*pi))*dir)
        if body.bank then
            -- wider than tall: its back to the camera, wings out to the sides
            local yx,yy,yz=B[1]*cos(lean)-U[1]*sin(lean),B[2]*cos(lean)-U[2]*sin(lean),B[3]*cos(lean)-U[3]*sin(lean)
            return px,py,pz,nx,ny,nz,yx,yy,yz
        end
        return px,py,pz,nx,ny,nz,Rt[1]*dir,Rt[2]*dir,Rt[3]*dir
    end
end
-- How far behind the bait (along the view) each path runs: the body's near side always stays behind it,
-- its far side inside the set's water wall (z -118), and bigger creatures pass farther out.
-- With a basis, the on-screen part of the path (|lateral| <= the frame's half width at that depth) is
-- kept in front of the wall even when the view is turned (the Side Sweep / Deep Rise approaches).
Cues.WALL=110
-- the body's half thickness along the view (a banked body shows its back: its height is the thickness)
function Cues.depthHalf(body)
    return if body.bank then body.halfY else body.halfZ
end
local function wallDepth(halfZ,basis,tanAxis,axis)
    if not basis then return Cues.WALL-halfZ-6 end
    local bz=abs(basis.back[3])
    local az=abs(axis[3])
    tanAxis*=1.3 -- the path's margin beyond the frame edge
    -- behind*bz + (far+behind)*tan*az + halfZ <= WALL
    return (Cues.WALL-halfZ-basis.far*tanAxis*az)/max(bz+tanAxis*az,.2)
end
function Cues.passDepth(L,halfZ,basis)
    local axis=basis and basis.right
    if axis then axis={unit(axis[1],axis[2],axis[3]*PARALLEL)} end
    local wall=wallDepth(halfZ,basis,basis and basis.tanH,axis)
    return max(halfZ+3,min(8+.55*L,wall))
end
function Cues.riseDepth(L,halfZ,basis)
    local wall=wallDepth(halfZ,basis,basis and basis.tanV,basis and basis.up)
    return max(halfZ+2.5,min(4+.12*L,wall))
end
-- Screen box of the body on camera c (from Cues.fit) and whether its on-screen part breaks a rule
-- (beyond the water wall, or not behind the bait). Pure.
local function project(c,p,mode,u,basis,body,reduced)
    local L=body.length
    local px,py,pz,xx,xy,xz,yx,yy,yz=Cues.place(p,mode,u,basis,body,reduced)
    local zx,zy,zz=cross(xx,xy,xz,yx,yy,yz)
    local minx,maxx,miny,maxy=math.huge,-math.huge,math.huge,-math.huge
    local badWall,badBait=false,false
    for a=-4,4 do for _,b in ipairs({-1,0,1}) do for _,cz in ipairs({-1,0,1}) do
        local lx,ly,lz=body.cx+a/4*L*.5,b*body.halfY,cz*body.halfZ
        local qx,qy,qz=px+xx*lx+yx*ly+zx*lz,py+xy*lx+yy*ly+zy*lz,pz+xz*lx+yz*ly+zz*lz
        local dx,dy,dz=qx-c.e[1],qy-c.e[2],qz-c.e[3]
        local depth=dx*c.l[1]+dy*c.l[2]+dz*c.l[3]
        if depth>.5 then
            local sx=(dx*c.r[1]+dy*c.r[2]+dz*c.r[3])/(depth*c.th)
            local sy=(dx*c.up[1]+dy*c.up[2]+dz*c.up[3])/(depth*c.tv)
            minx,maxx,miny,maxy=min(minx,sx),max(maxx,sx),min(miny,sy),max(maxy,sy)
            -- the outline (the body's middle plane) stays in front of the wall; a body thicker than the set
            -- (the largest whales) may reach through it behind its own outline
            if abs(sx)<1.1 and abs(sy)<1.1 then
                if (if body.bank then b==0 else cz==0) and qz<-(Cues.WALL+4) then badWall=true end
                if depth<c.bait+3 then badBait=true end
            end
        end
    end end end
    return badWall or badBait,minx,maxx,miny,maxy,badBait
end
-- Checks a window's path against the real camera of each sampled frame and keeps the first `behind`
-- (the preferred one, then deeper, then shallower) whose on-screen part stays in front of the water wall
-- and behind the bait; for the rise, also sets where the head stops (just under the bait on the real
-- camera). sampleFn(t) -> a Motion frame. Sets basis.behind (and basis.riseTo). Pure.
function Cues.fit(p,mode,basis,body,reduced,aspect,sampleFn,pause)
    pause=pause or function() end
    local window=if mode==1 then Cues.T.pass else Cues.T.rise
    local dh=Cues.depthHalf(body)
    local pref=if mode==1 then Cues.passDepth(body.length,dh,basis) else Cues.riseDepth(body.length,dh,basis)
    local least=if mode==1 then dh+3 else dh+2.5
    local cams={}
    for i=0,24 do
        local t=window[1]+(window[2]-window[1])*i/24
        local f=sampleFn(t)
        local ex,ey,ez=f.cx,f.cy,f.cz
        local lx,ly,lz=unit(f.tx-ex,f.ty-ey,f.tz-ez)
        local rx,ry,rz=unit(cross(lx,ly,lz,0,1,0))
        local ux,uy,uz=cross(rx,ry,rz,lx,ly,lz)
        local tv=math.tan(math.rad(f.fov)*.5)
        local bd=(f.bx-ex)*lx+(f.by-ey)*ly+(f.bz-ez)*lz
        cams[i+1]={t=t,e={ex,ey,ez},l={lx,ly,lz},r={rx,ry,rz},up={ux,uy,uz},tv=tv,th=tv*aspect,bait=bd}
    end
    pause()
    local deepest=max(pref,if mode==1 then Cues.passDepth(1e4,dh,basis) else Cues.riseDepth(1e4,dh,basis))
    local tries={pref}
    for k=1,6 do table.insert(tries,pref+(deepest-pref)*k/6) end
    for k=1,10 do table.insert(tries,pref-(pref-least)*k/10) end
    local out={}
    local best=pref
    -- baitOnly: a creature thicker than the set cannot keep its outline in front of the water wall; then
    -- only "never in front of the bait" counts (the wall hides what reaches through it)
    local function check(baitOnly,stride)
        for i=1,#cams,stride or 1 do
            local c=cams[i]
            local s=Cues.sample(p,c.t,reduced,out)
            if s.mode==mode and s.fade>.04 then
                local bad,_,_,_,_,badBait=project(c,p,mode,s.u,basis,body,reduced)
                if (if baitOnly then badBait else bad) then return false end
            end
        end
        return true
    end
    basis.riseTo=nil
    local found=false
    -- (a coarse pass over every third camera first; the candidate is then confirmed on all of them)
    for _,behind in ipairs(tries) do
        basis.behind=behind
        if check(false,3) and check(false) then best,found=behind,true break end
        pause()
    end
    if not found then
        local deep={}
        for k=0,12 do table.insert(deep,least+k*(12+.1*body.length)) end
        best=deep[#deep]
        for _,behind in ipairs(deep) do
            basis.behind=behind
            if check(true,3) and check(true) then best=behind break end
            pause()
        end
    end
    basis.behind=best
    basis.fitted=found
    if mode==2 and not reduced then
        -- the head stops a little under the bait as the real camera sees it at the end of the rise
        local c=cams[23]
        local s=Cues.sample(p,c.t,reduced,out)
        if s.mode==2 then
            local depth=(c.bait+best)
            for _=1,3 do
                local _,_,_,_,maxy=project(c,p,mode,s.u,basis,body,reduced)
                if maxy==-math.huge then break end
                local to=basis.riseTo or -.40*(basis.dist+best)*basis.tanV
                basis.riseTo=to-(maxy+.12)*depth*c.tv
            end
            pause()
            if not check(not found) then basis.riseTo=nil end
        end
    end
    return best
end
-------------------------------------------------------------------------------------------------------
-- Runtime (client). Only Stage calls these, inside pcall.
-------------------------------------------------------------------------------------------------------
local SoundService,ContentProvider
local warmed=false
local function services()
    if not SoundService then
        SoundService=game:GetService("SoundService")
        ContentProvider=game:GetService("ContentProvider")
    end
end
local function newSound(parent,id,name)
    if type(id)~="number" or id<1 then return nil end
    local s=Instance.new("Sound")
    s.Name=name
    s.SoundId="rbxassetid://"..tostring(id)
    s.Volume=0
    s.Looped=false
    s.Parent=parent
    return s
end
local function warm()
    if warmed then return end
    warmed=true
    services()
    local list={}
    for name,id in pairs(Cues.SOUNDS) do
        local s=newSound(nil,id,name)
        if s then table.insert(list,s) end
    end
    task.spawn(function()
        pcall(function() ContentProvider:PreloadAsync(list) end)
        for _,s in ipairs(list) do s:Destroy() end
    end)
end
local function part(parent,name,size,color,transparency)
    local q=Instance.new("Part")
    q.Name=name
    q.Anchored=true
    q.CanCollide=false
    q.CanQuery=false
    q.CanTouch=false
    q.CastShadow=false
    q.Shape=Enum.PartType.Ball
    q.Size=Vector3.new(size,size,size)
    q.Material=Enum.Material.Neon
    q.Color=color
    q.Transparency=transparency
    q.Parent=parent
    return q
end
local PARK_Y=-330 -- where Stage parks the creature until the blink cut
-- state: Stage's cast state (world, beats, shade, habitat, span, boundsCenter, boundsSize, low, motion)
function Cues.create(state,o,origin)
    local L=state.span
    if type(L)~="number" or L<=0 then return nil end
    local p=Cues.plan(L,Cues.seed(o.Uid or o.Id))
    local cue={plan=p,state=state,origin=origin,low=state.low==true,out={},last=-1,
        folder=Instance.new("Folder"),bubbles={},sounds={},eqs={},plants={},dressCue={k=0,x=0,z=0},bases={},jobs={}}
    cue.folder.Name="Cues"
    cue.folder.Parent=state.world
    local palette=state.habitat and state.habitat.palette or {}
    local hex=function(x,d) local ok,c=pcall(Color3.fromHex,x or d) return if ok then c else Color3.fromHex(d) end
    cue.ink=hex(palette.ink,"070D29")
    cue.water=hex(palette.mid,"0B4F6C")
    local w=p.w
    -- bubble pool (tiny / small): 3 slots x 3 bubbles, 3 x 2 on LowFX
    if w.twitch>.03 then
        local per=if cue.low then 2 else 3
        local rim=hex(palette.rim,"BFFFFF")
        for s=1,3 do for j=1,per do
            local q=part(cue.folder,"Puff",1,rim,.5)
            q.CFrame=origin*CFrame.new(0,PARK_Y,0)
            table.insert(cue.bubbles,{q=q,slot=s,j=j,size=-1,shown=false})
        end end
    end
    -- sounds: non-positional (under a Model in workspace), destroyed with the cast's world
    warm()
    if w.massive>.04 then
        cue.sounds.creak=newSound(cue.folder,Cues.SOUNDS.creak,"CueCreak")
        cue.sounds.rumble=newSound(cue.folder,Cues.SOUNDS.rumble,"CueRumble")
    end
    if w.twitch>.25 then cue.sounds.puff=newSound(cue.folder,Cues.SOUNDS.puff,"CuePuff") end
    cue.volume={creak=(.30+.15*w.giant)*w.massive,rumble=(.32+.18*w.giant)*w.massive,puff=.16*w.twitch}
    if w.giant>.01 then
        for _,s in pairs(cue.sounds) do
            local eq=Instance.new("EqualizerSoundEffect")
            eq.Name="CueMuffle"
            eq.HighGain,eq.MidGain,eq.LowGain=0,0,0
            eq.Parent=s
            table.insert(cue.eqs,eq)
        end
    end
    -- plants: the habitat's swaying bands (algae, ribbons, lanterns), leaned about their own centre
    if w.massive>.04 and state.habitat then
        for _,b in ipairs(state.habitat.bands or {}) do
            if b.mode=="sway" and b.model and b.center then table.insert(cue.plants,b) end
        end
    end
    -- the creature body for the silhouette (bounds in the display's pivot space, mouth at the origin)
    local size=state.boundsSize
    local centre=state.boundsCenter
    if size and centre and state.beats and #state.beats>0 and state.shade then
        cue.body={length=max(size.X,.1),halfY=size.Y*.5,halfZ=size.Z*.5,cx=centre.X,bank=size.Z>size.Y*1.05}
    end
    return cue
end
local function play(cue,name,t,at)
    local s=cue.sounds[name]
    if s and s.IsLoaded and t-at<.25 then
        s.Volume=cue.volume[name] or 0
        s.TimePosition=0
        s:Play()
    end
end
local function frameAt(t,aspect,reduced,perspective)
    local Motion=require(script.Parent.Motion)
    return Motion.sample(t,aspect,reduced,perspective)
end
-- Reference camera axes of a window, fitted to the real camera path (Cues.fit). Computed once per window and
-- screen shape; `async` spreads the fit over frames (one candidate per frame) before the window opens, and a
-- window that opens before it is done finishes it at once.
local function windowBasis(cue,mode,aspect,reduced,async)
    local key=math.floor(aspect*100+.5)+(if reduced then 50000 else 0)
    local done=cue.bases[mode]
    if done and done.key==key then return done end
    local job=cue.jobs[mode]
    if not job or job.key~=key then
        local persp=cue.state.perspective or 1
        local w=if mode==1 then T.pass else T.rise
        local ref=if mode==1 then (w[1]+w[2])*.5 else w[1]+.75*(w[2]-w[1])
        local b=Cues.basis(frameAt(ref,aspect,reduced,persp),aspect)
        local far=b.dist
        for _,x in ipairs({w[1],w[2],(w[1]+w[2])*.5}) do
            local g=frameAt(x,aspect,reduced,persp)
            local dx,dy,dz=g.cx-g.tx,g.cy-g.ty,g.cz-g.tz
            far=max(far,sqrt(dx*dx+dy*dy+dz*dz))
        end
        b.far=far
        b.key=key
        job={key=key,basis=b}
        if cue.body then
            local plan,body=cue.plan,cue.body
            job.co=coroutine.create(function()
                Cues.fit(plan,mode,b,body,reduced,aspect,function(x) return frameAt(x,aspect,reduced,persp) end,coroutine.yield)
            end)
        end
        cue.jobs[mode]=job
    end
    while job.co do
        local ok,err=coroutine.resume(job.co)
        if not ok then job.co=nil cue.jobs[mode]=nil error(err,0) end
        if coroutine.status(job.co)=="dead" then job.co=nil end
        if async then break end
    end
    if job.co then return nil end
    cue.jobs[mode]=nil
    cue.bases[mode]=job.basis
    return job.basis
end
local function park(cue)
    if not cue.parked then
        cue.parked=true
        for _,beat in ipairs(cue.state.beats) do beat:PivotTo(cue.origin*CFrame.new(0,PARK_Y,0)) end
    end
    if cue.tinted then
        cue.tinted=false
        cue.state.shade.FillColor=cue.ink
    end
end
function Cues.step(cue,cam,t,f,reduced)
    local p,state,origin=cue.plan,cue.state,cue.origin
    local s=Cues.sample(p,t,reduced,cue.out)
    -- lay out the silhouette's windows while the screen is blinking (before the pass) or empty (between)
    if cue.body and p.sil>.04 and t<T.cut then
        local view=cam.ViewportSize
        local aspect=math.max(view.X,1)/math.max(view.Y,1)
        if t>=.2 and t<T.pass[1] then windowBasis(cue,1,aspect,reduced,true)
        elseif t>=1.6 and t<T.rise[1] then windowBasis(cue,2,aspect,reduced,true) end
    end
    local jumped=t<cue.last or t-cue.last>.5
    -- sounds: once each, on the frame that crosses its time; a skip / seek stops them all
    if t>=T.hit-.02 or (jumped and cue.last>=0) then
        for _,snd in pairs(cue.sounds) do if snd.IsPlaying then snd:Stop() end end
    else
        local prev=cue.last
        for i,at in ipairs(T.creaks) do if prev<at and t>=at then play(cue,"creak",t,at) end end
        for i,at in ipairs(T.rumbles) do if prev<at and t>=at then play(cue,"rumble",t,at) end end
        for i,at in ipairs(T.puffs) do if prev<at and t>=at then play(cue,"puff",t,at) end end
    end
    cue.last=t
    -- the muffle: only this reveal's own sounds (the kit's OceanRise clip and the cue sounds)
    if p.muffle>.01 then
        local m=s.muffle
        if m>.001 and not cue.kitEq then
            services()
            local rise=SoundService:FindFirstChild("OceanRise")
            if rise and rise:IsA("Sound") then
                for _,old in ipairs(rise:GetChildren()) do
                    if old.Name=="CueMuffle" and old:IsA("SoundEffect") then old:Destroy() end
                end
                local eq=Instance.new("EqualizerSoundEffect")
                eq.Name="CueMuffle"
                eq.HighGain,eq.MidGain,eq.LowGain=0,0,0
                eq.Parent=rise
                cue.kitEq=eq
                table.insert(cue.eqs,eq)
            end
        end
        local q=math.floor(m*40+.5)/40
        if q~=cue.muffled then
            cue.muffled=q
            for _,eq in ipairs(cue.eqs) do
                eq.HighGain=-38*q
                eq.MidGain=-15*q
                eq.LowGain=1.5*q
            end
        end
    end
    -- the silhouette: the catch's own body, flat dark, before the blink cut only
    if cue.body and not f.fish and s.mode>0 and s.fade>.002 then
        local size=cam.ViewportSize
        local aspect=math.max(size.X,1)/math.max(size.Y,1)
        local basis=windowBasis(cue,s.mode,aspect,reduced)
        local px,py,pz,xx,xy,xz,yx,yy,yz=Cues.place(p,s.mode,s.u,basis,cue.body,reduced)
        local cf=origin*CFrame.fromMatrix(Vector3.new(px,py,pz),Vector3.new(xx,xy,xz),Vector3.new(yx,yy,yz))
        for _,beat in ipairs(state.beats) do beat:PivotTo(cf) end
        cue.parked=false
        local shade=state.shade
        local dark=clamp(.45+.55*p.sil,0,1)*s.fade
        shade.FillColor=cue.water:Lerp(cue.ink,dark)
        shade.FillTransparency=0
        shade.OutlineTransparency=1
        cue.tinted=true
        if state.motion and type(state.motion.reveal)=="function" and not reduced then
            pcall(function() state.motion:reveal(t,f) end)
        end
    elseif cue.body then
        park(cue)
    end
    -- bubble puffs around the bait (tiny / small)
    if #cue.bubbles>0 then
        local bait=origin*CFrame.new(f.bx+s.bx,f.by+s.by,f.bz+s.bz)
        for _,b in ipairs(cue.bubbles) do
            local on,dx,dy,dz,d=Cues.bubble(p,b.slot,b.j,t)
            if on then
                if math.abs(d-b.size)>.004 then b.size=d b.q.Size=Vector3.new(d,d,d) end
                b.q.CFrame=bait*CFrame.new(dx,dy,dz)
                b.shown=true
            elseif b.shown then
                b.shown=false
                b.q.CFrame=origin*CFrame.new(0,PARK_Y,0)
            end
        end
    end
    -- plants lean away from the body (massive+): the habitat's swaying bands, blended with their own sway. Before
    -- the cut along the pass (then outward from the bait), after it away from the creature and only within the
    -- band's own sway range (the backdrop judged the set clear over that range).
    local k=s.sway
    if #cue.plants>0 and not reduced and (k>.002 or cue.leaning) then
        cue.leaning=k>.002
        local pre=t<T.cut
        local passX=p.dir
        local pass=cue.bases[1]
        if pre and t<T.rise[1] and pass then passX=if pass.right[1]*p.dir>=0 then 1 else -1 end
        local cx=if pre then 0 else (if state.center then state.center.X else -p.length*.5)
        for _,b in ipairs(cue.plants) do
            local bx=b.center.Position.X-origin.Position.X
            local dirX=if pre and t<T.rise[1] then passX elseif bx>=cx then 1 else -1
            local amp=if pre then max(b.amount,p.sway) else b.amount
            local own=sin(t*b.speed)*b.amount
            b.model:PivotTo(b.center*CFrame.Angles(0,0,own*(1-k)-amp*dirX*k)*b.back)
        end
    end
    -- the backdrop (after the cut): its swaying pieces lean away from the creature, bubble columns bend
    local dress=state.dress
    if dress and not reduced then
        local cx,cz=-p.length*.5,0
        if state.center then cx,cz=state.center.X,state.center.Z end
        local push=cue.dressCue
        push.k,push.x,push.z=if t>=T.cut then k else 0,cx,cz
        dress.cue=push
        local q=if t>=T.cut then math.floor(k*20+.5)/20 else 0
        if q~=cue.bent and type(dress.emit)=="table" then
            cue.bent=q
            for _,e in ipairs(dress.emit) do
                if e.kind=="bubbles" and e.pe and e.part and e.part.Parent then
                    local pos=e.part.Position-origin.Position
                    local dx,dz=pos.X-cx,pos.Z-cz
                    local l=math.max(sqrt(dx*dx+dz*dz),1e-3)
                    local unitSize=e.part.Size.X/.06
                    e.pe.Acceleration=Vector3.new(dx/l,0,dz/l)*(q*unitSize*.09)
                end
            end
        end
    end
    -- for Effects (screen shade, shoved bubbles): carried on the motion frame
    f.cue=s
    s.pushX=if s.mode==1 then .5+p.dir*(s.u-.5) else .5
    return s
end
function Cues.clear(cue)
    if not cue then return end
    if cue.bent and cue.bent~=0 then
        local dress=cue.state.dress
        if dress and type(dress.emit)=="table" then
            for _,e in ipairs(dress.emit) do
                if e.kind=="bubbles" and e.pe then pcall(function() e.pe.Acceleration=Vector3.zero end) end
            end
        end
        cue.bent=0
    end
    if cue.state.dress then cue.state.dress.cue=nil end
    if cue.body and cue.parked==false then pcall(park,cue) end
    for _,snd in pairs(cue.sounds) do pcall(function() snd:Stop() end) end
    if cue.kitEq then pcall(function() cue.kitEq:Destroy() end) cue.kitEq=nil end
    if cue.tinted then pcall(function() cue.state.shade.FillColor=cue.ink end) cue.tinted=false end
    pcall(function() cue.folder:Destroy() end)
    table.clear(cue.eqs)
end
return Cues
