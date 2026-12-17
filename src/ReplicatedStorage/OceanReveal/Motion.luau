-- OceanReveal / Motion. Seconds from the first covered frame. No frame counter, timers or camera feedback.
local M = {duration=9.92, cut=5.405, hit=8.425}
local sin, cos, exp, max, min = math.sin, math.cos, math.exp, math.max, math.min
local function e(a,b,t)
    local u = math.clamp((t-a)/(b-a),0,1)
    return u*u*(3-2*u)
end
local function bell(t,center,width)
    local d=(t-center)/width
    return exp(-d*d)
end
M.ease = e
function M.sample(t,aspect,reduced,perspective)
    perspective=perspective or 1
    assert(perspective==1 or perspective==2 or perspective==3,"Invalid perspective")
    t=math.clamp(t,0,M.duration)
    local a = reduced and 0 or 1
    local out = {}
    local age = t-M.hit
    local kick = e(-.08,0,age)*exp(-max(0,age)*5.3)
    local build = e(7.30,8.39,t)*(1-e(8.40,8.53,t))
    local force = a*(.26*build+kick)
    local show = e(8.36,8.51,t)
    local pull = e(5.80,8.23,t)
    local bite = e(8.09,8.404,t)
    local pose = e(8.43,9.23,t)
    local wind = bell(t,8.00,.29)
    local chase = e(.40,5.40,t)
    local lens = 1
    local fov
    local aspectFix=math.max(1,1.58/math.max(.38,aspect))
    -- This holds the bait in the middle even at the fastest part of the swim.
    local bx=.16*sin(2.46*t)+.16*bell(t,6.58,.16)
    local by=.088*sin(3.09*t+.6)
    local bz=.09*cos(2.4*t)
    if t<.31 then
        out.cx,out.cy,out.cz=2.2,2.5,11.8-3*t
        out.tx,out.ty,out.tz=0,0,0
        out.roll=0
        fov=48
    elseif t<M.cut then
        local u=math.clamp((t-.31)/5.095,0,1)
        local remain=1-u
        local phase=4.9*t+.42*u*u
        local stride=(.16+.71*remain)*a
        out.cx=-5.0*remain+.11+stride*sin(phase)+1.84*sin(6.283185*u)*remain
        out.cy=-5.9*remain+.16+1.32*sin(3.14159*u)+stride*.38*sin(phase*2-.6)
        out.cz=4.72+40.1*remain+.47*sin(6.283185*u)*remain*a
        out.tx=bx+.34*remain*sin(phase-.98)*a
        out.ty=by+.25*remain*cos(phase*.95)*a
        out.tz=bz
        out.roll=(.038+.026*remain)*sin(phase-.3)*a
        fov=60-12*e(3.69,5.37,t)
        lens=1+(aspectFix-1)*.63
    else
        -- After the eye blink, travel sideways and back. Do not zoom out by changing FOV alone.
        local lock=e(5.42,6.28,t)
        local drift=.14*sin(3*t)*a
        out.cx=.75+1.84*pull-.64*pose+drift
        out.cy=.65+1.42*pull-.084*pose+.09*sin(4*t)*a
        out.cz=6.81+.32*lock+8.19*pull-.73*pose-1.17*bell(t,8.44,.17)*a
        out.tx=-1.15-.35*lock-5.54*pull+4.75*pose
        out.ty=.29+.12*lock-.32*pull+.996*pose
        out.tz=0
        out.roll=.015*a*sin(2.9*t)
        fov=45+1.8*pull-2.05*pose+2.45*kick*a
        lens=1+(aspectFix-1)*(.56+.44*pull)
    end
    -- Variations change camera position only. Bait, bite, body animation and reveal timing stay identical.
    if perspective~=1 then
        local gentleness=if reduced then .35 else 1
        if t>=.31 and t<M.cut then
            local u=math.clamp((t-.31)/5.095,0,1)
            local arc=sin(math.pi*u)
            if perspective==2 then
                -- Sweep in from the fish's flank; converge at the original blink cut.
                out.cx-=9.5*arc*(1-.40*u)*gentleness
                out.cy+=2.3*arc*gentleness
            else
                -- Rise from the darker water beneath the bait.
                out.cy-=8.2*arc*(1-.30*u)*gentleness
                out.cx+=3.6*sin(2*math.pi*u)*(1-u)*gentleness
            end
        elseif t>=M.cut then
            local swing=e(5.43,8.23,t)
            local angle=(if perspective==2 then -.55 else .28)*swing
            local dx,dz=out.cx-out.tx,out.cz-out.tz
            out.cx=out.tx+dx*cos(angle)+dz*sin(angle)
            out.cz=out.tz-dx*sin(angle)+dz*cos(angle)
            if perspective==2 then
                out.cy+=1.3*swing
            else
                out.cy+=(-5.0*sin(math.pi*swing)+2.6*swing)*gentleness
            end
        end
    end
    -- Frame tall screens by pulling the eye back along the viewing ray rather than using a fisheye FOV.
    out.cx=out.tx+(out.cx-out.tx)*lens
    out.cy=out.ty+(out.cy-out.ty)*lens
    out.cz=out.tz+(out.cz-out.tz)*lens
    out.fov=fov
    out.roll+=.027*force*sin(59*age+.91)
    out.pitch=.016*force*sin(76*age+1.25)
    out.yaw=.019*force*sin(57*age+.36)
    -- The bite ends at the bait. Move slightly towards the camera when showing the result.
    out.x=-2.48-.26*cos(3*t)+.74*bell(t,6.63,.27)-.94*wind+3.00*bite+1.04*pose
    out.y=.085+.16*sin(3*t)-.37*wind+.31*bell(t,8.53,.19)+.60*pose
    out.z=.09*cos(2*t)+1.51*pose
    out.turn=-.097+.051*sin(3.5*t)-.34*pose
    out.nod=.045*sin(3.2*t)+.085*wind+.044*bell(t,8.51,.19)-.04*pose
    out.bank=.076*sin(3.7*t)
    out.gape=.053+.042*sin(4*t)+.122*bell(t,6.49,.18)+.71*bell(t,8.301,.108)+.08*bell(t,9.28,.28)
    out.bx=bx-.59*e(8.295,8.438,t)
    out.by=by-.088*e(8.295,8.438,t)
    out.bz=bz
    out.tilt=.066*sin(3*t)+.16*bell(t,6.58,.17)
    out.spin=-.15+.17*sin(t*2)
    out.chainUp=17*e(8.381,8.76,t)
    out.food=t<8.412
    out.chain=t<8.76
    out.fish=t>=M.cut
    out.light=.33+.20*e(5.45,7.91,t)+.47*show
    out.blink=max(e(.10,.222,t)*(1-e(.373,.67,t)),e(5.296,5.378,t)*(1-e(5.436,5.665,t)))
    out.blink=max(out.blink,e(9.777,9.918,t))
    out.hit=kick
    out.glow=e(8.30,8.43,t)*(1-e(8.43,8.94,t))
    out.build=build
    out.oddsScale=e(6.705,6.947,t)*(1+a*(.092*bell(t,6.96,.091)+.061*build+.267*kick+.026*build*sin(46*t)))
    out.oddsX=force*(9*sin(64*age)+4*sin(39*age))
    out.oddsY=force*(7*sin(75*age+.34)+3*sin(46*age))
    out.oddsRot=force*6.2*sin(44*age+.91)
    out.show=show
    out.chase=chase
    out.pose=pose
    -- Lift For Sea Monsters (phase 20, see KIT_PATCHES): cues for ReplicatedStorage.Ocean.CreatureMotion's
    -- handle:reveal(t, frame): the swim towards the bait (0 at the cut .. 1 at the hit) and the bite itself.
    out.approach=e(M.cut,M.hit,t)
    out.bite=bite
    return out
end
function M.joint(t,k)
    local phase=4.52*t-1.17*(k-1)+.62*sin(1.71*t)
    local tail=.17*sin(phase+.78)+.09*bell(t,8.16+.066*k,.22)
    local lift=.105*sin(phase)+.059*sin(1.42*phase)+.15*bell(t,8.21+.037*k,.23)
    return tail,lift
end
return table.freeze(M)
