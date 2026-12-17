--!nonstrict
-- OceanReveal / Glory. Lift For Sea Monsters (phase 23, "REVEAL SIZE"): NOT part of the owner's kit (KIT_PATCHES.md).
-- Colour and excitement at the reveal, growing with the copy's rarity and mutation: a rarity-coloured key and rim
-- light on the creature, a bright outline flash at the reveal that then beats with the golden heartbeat border's
-- rhythm (AuraMath), a soft rarity-coloured fill, a sparkle burst from the body (and a gentle stream for the rare
-- ones), and stronger colour on the reveal cast's own parts. Mutation colours: Gilded gold, Prismatic a cycling
-- rainbow, Celestial a starry cosmic blue with twinkling stars.
-- Presentation only, in the reveal cast only (the parts it recolours are the cast's own copy, made by Stage from
-- the model): the saved model, tank, cube, dock and Index never change. No Lighting writes.
-- Pure: Glory.style(rarity, mutation) -> style, Glory.energy(style), Glory.sample(style, t, reduced) -> frame.
-- Runtime (Stage, every call guarded with pcall): Glory.create(state, o, origin, tier) -> glory | nil,
-- Glory.step(glory, t, f, reduced) after the creature is placed, Glory.clear(glory).
local Glory={}
local hex=Color3.fromHex
local exp,sin,clamp,max,min=math.exp,math.sin,math.clamp,math.max,math.min
local HIT=8.425
local function ease(a,b,x)
    local u=clamp((x-a)/(b-a),0,1)
    return u*u*(3-2*u)
end
Glory.RARITY=table.freeze({
    Common={c="D7E3EF",e=0},Uncommon={c="5BE36B",e=.15},Rare={c="3FA9FF",e=.32},
    Epic={c="B45CFF",e=.52},Legendary={c="FFC23A",e=.76},Secret={c="FF5FD2",e=1},
})
Glory.MUTATION=table.freeze({Gilded={c="FFD24A",e=.2},Prismatic={c="FFFFFF",e=.3},Celestial={c="7F8CFF",e=.4}})
function Glory.mutationOf(o)
    local m=o and (o.Mutation or (type(o.Trait)=="string" and string.match(o.Trait,"(%a+)%s*$")))
    return if m and Glory.MUTATION[m] then m else nil
end
function Glory.style(rarity,mutation)
    local r=Glory.RARITY[rarity] or Glory.RARITY.Common
    local m=mutation and Glory.MUTATION[mutation]
    local s={rarity=rarity,mutation=mutation,color=hex(r.c),e=min(1.3,r.e+(m and m.e or 0))}
    if m and mutation~="Prismatic" then s.color=hex(m.c) end
    s.rainbow=mutation=="Prismatic" or rarity=="Secret"
    s.stars=mutation=="Celestial"
    s.gold=mutation=="Gilded"
    return s
end
function Glory.energy(style) return style.e end
-- the golden border's double beat (AuraMath's phase), without its envelope
local function beat(t)
    local phase=(t-HIT+.14)%.82
    return exp(-((phase-.14)/.075)^2)+.55*exp(-((phase-.32)/.095)^2)
end
-- Everything Glory shows at elapsed time t (pure). on: 0 before the reveal, 1 from the hit.
function Glory.sample(style,t,reduced,out)
    out=out or {}
    local e=style.e
    local on=ease(HIT-.06,HIT+.12,t)
    local flash=if reduced then 0 else exp(-max(0,t-HIT)*3.2)*on
    local pulse=if reduced then 0 else beat(t)
    out.on=on
    out.outline=on*clamp((.04+.62*e)+(.15+.25*e)*flash+(.04+.16*e)*pulse,0,1) -- outline opacity
    out.fill=on*clamp(.18*e+.30*flash*(.2+.8*e)+.05*e*pulse,0,.55)              -- fill opacity
    out.light=on*((.6+2.4*e)*(1+1.4*flash)+.5*e*pulse)                   -- key light brightness
    out.rim=on*(.4+1.8*e)*(1+.8*flash)
    out.hue=if style.rainbow and not reduced then (t*.35)%1 elseif style.rainbow then .85 else nil
    out.flash=flash
    return out
end
function Glory.colorAt(style,s)
    if s.hue then return Color3.fromHSV(s.hue,.75,1) end
    return style.color
end
-- the cast's own copy only: richer colour, by energy (never the Variant dress of a mutation)
local function boost(model,style)
    local e=style.e
    if e<=0 then return 0 end
    local n=0
    for _,p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") and p.Transparency<1 then
            local h,s,v=p.Color:ToHSV()
            local c=Color3.fromHSV(h,min(1,s*(1+.45*e)+.06*e),min(1,v*(1+.15*e)+.03*e))
            if style.gold and not p:FindFirstAncestor("Variant") then c=c:Lerp(hex("FFD24A"),.18) end
            p.Color=c
            n+=1
        end
    end
    return n
end
local function invisible(name,parent)
    local p=Instance.new("Part")
    p.Name=name
    p.Anchored=true
    p.CanCollide=false
    p.CanQuery=false
    p.CanTouch=false
    p.CastShadow=false
    p.Transparency=1
    p.Size=Vector3.new(.2,.2,.2)
    p.Parent=parent
    return p
end
local function sparkleColors(style)
    if style.rainbow then
        local q=ColorSequenceKeypoint.new
        return ColorSequence.new({q(0,hex("FF5F7E")),q(.2,hex("FFC23A")),q(.4,hex("7BFF6B")),q(.6,hex("4AF9FF")),q(.8,hex("8C6BFF")),q(1,hex("FF5FD2"))})
    elseif style.stars then
        return ColorSequence.new(hex("FFFFFF"),hex("9FD8FF"))
    end
    return ColorSequence.new(style.color:Lerp(Color3.new(1,1,1),.35),style.color)
end
-- tier: Dressing.tier() (1 low .. 3 high); LowFX counts as 1
function Glory.create(state,o,origin,tier)
    local style=Glory.style(o.Rarity,Glory.mutationOf(o))
    tier=if o.LowFX then 1 else (tier or 3)
    local g={style=style,state=state,origin=origin,tier=tier,frame={},parts={}}
    g.boosted=if state.rig then boost(state.rig,style) else 0
    local size=state.boundsSize or Vector3.new(4,4,4)
    local span=max(state.span or size.X,1)
    local radius=size.Magnitude*.5
    -- lights (PointLight range is at most 60 studs: a giant gets them near its face and middle)
    local range=clamp(radius*1.2+6,8,60)
    g.key=invisible("GloryKey",state.world)
    local key=Instance.new("PointLight")
    key.Shadows=false key.Range=range key.Brightness=0 key.Color=style.color
    key.Parent=g.key
    g.keyLight=key
    if tier>=2 then
        g.back=invisible("GloryRim",state.world)
        local rim=Instance.new("PointLight")
        rim.Shadows=false rim.Range=range rim.Brightness=0 rim.Color=style.color
        rim.Parent=g.back
        g.rimLight=rim
    end
    -- sparkles from the body: a burst at the reveal, a stream for Epic and up (and every mutation)
    g.burst=invisible("GloryBurst",state.world)
    g.burst.Size=Vector3.new(clamp(size.X*.8,.2,2040),clamp(size.Y*.8,.2,2040),clamp(size.Z*.8,.2,2040))
    local pe=Instance.new("ParticleEmitter")
    local u=clamp(span*.035,.25,14)
    pe.Enabled=false
    pe.Shape=Enum.ParticleEmitterShape.Box
    pe.ShapeStyle=Enum.ParticleEmitterShapeStyle.Volume
    pe.EmissionDirection=Enum.NormalId.Top
    pe.SpreadAngle=Vector2.new(180,180)
    pe.Speed=NumberRange.new(u*1.5,u*5)
    pe.Drag=2.5
    pe.Lifetime=NumberRange.new(.9,1.8)
    pe.LightEmission=1
    pe.LightInfluence=0
    pe.Rotation=NumberRange.new(0,360)
    pe.RotSpeed=NumberRange.new(-90,90)
    pe.Color=sparkleColors(style)
    pe.Size=NumberSequence.new({NumberSequenceKeypoint.new(0,0),NumberSequenceKeypoint.new(.15,u*(.7+.5*style.e)),NumberSequenceKeypoint.new(1,0)})
    pe.Transparency=NumberSequence.new(.1)
    pe.Rate=if style.e>=.5 or style.mutation then (4+10*style.e)*({.4,.7,1})[tier] else 0
    pe.Parent=g.burst
    g.pe=pe
    g.burstCount=math.floor((12+46*style.e)*({.35,.65,1})[tier]+.5)
    if style.stars and tier>=2 then
        local st=Instance.new("ParticleEmitter")
        st.Enabled=false
        st.Shape=Enum.ParticleEmitterShape.Box
        st.ShapeStyle=Enum.ParticleEmitterShapeStyle.Volume
        st.Speed=NumberRange.new(0,u*.3)
        st.Lifetime=NumberRange.new(1.2,2.2)
        st.LightEmission=1
        st.LightInfluence=0
        st.Color=ColorSequence.new(hex("FFFFFF"),hex("B9F3FF"))
        st.Size=NumberSequence.new({NumberSequenceKeypoint.new(0,0),NumberSequenceKeypoint.new(.5,u*.5),NumberSequenceKeypoint.new(1,0)})
        st.Rate=10*({.4,.7,1})[tier]
        st.Parent=g.burst
        g.stars=st
    end
    return g
end
function Glory.step(g,t,f,reduced)
    if not g then return end
    local state=g.state
    local s=Glory.sample(g.style,t,reduced,g.frame)
    local col=Glory.colorAt(g.style,s)
    local head=g.origin*CFrame.new(f.x,f.y,f.z)*CFrame.Angles(f.bank,f.turn,f.nod)
    local c=state.boundsCenter or Vector3.zero
    local b=state.boundsSize or Vector3.new(4,4,4)
    if s.on<=0 then
        if g.lit then
            g.lit=false
            g.keyLight.Brightness=0
            if g.rimLight then g.rimLight.Brightness=0 end
            g.pe.Enabled=false
            if g.stars then g.stars.Enabled=false end
        end
        return s
    end
    -- the cast's Highlight (Stage set its silhouette values just before): rarity outline + fill from the hit
    local shade=state.shade
    if shade then
        shade.OutlineColor=col:Lerp(Color3.new(1,1,1),.25*s.flash)
        shade.OutlineTransparency=1-s.outline
        shade.FillColor=col
        shade.FillTransparency=1-s.fill
    end
    g.key.CFrame=head*CFrame.new(c+Vector3.new(b.X*.25,b.Y*.75,b.Z*.9))
    g.keyLight.Color=col
    g.keyLight.Brightness=s.light
    if g.rimLight then
        g.back.CFrame=head*CFrame.new(c+Vector3.new(-b.X*.2,b.Y*.55,-b.Z*.9))
        g.rimLight.Color=col
        g.rimLight.Brightness=s.rim
    end
    g.burst.CFrame=head*CFrame.new(c)
    if not g.lit then
        g.lit=true
        if not reduced then
            pcall(function() g.pe:Emit(g.burstCount) end)
            g.pe.Enabled=g.pe.Rate>0
        end
        if g.stars then g.stars.Enabled=true end
    end
    return s
end
function Glory.clear(g)
    if not g then return end
    pcall(function() g.pe.Enabled=false g.pe:Clear() end)
    if g.stars then pcall(function() g.stars.Enabled=false end) end
    for _,p in ipairs({g.key,g.back,g.burst}) do if p then pcall(function() p:Destroy() end) end end
end
return Glory
