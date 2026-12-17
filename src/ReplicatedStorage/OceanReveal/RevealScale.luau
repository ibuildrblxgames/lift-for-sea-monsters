--!strict
-- OceanReveal.RevealScale (phase 24, RARITY24 job). Presentation only: how much BIGGER a caught creature looks in
-- the catch reveal because of its rarity, saved size class and mutation. Nothing else (tank, dock, Index, saved
-- data, CreatureSizing) reads this. The owner: "make a majority of the fish different sizes ... any of the rare or
-- epic or etc are bigger" / "its fictional anyway, make it unrealistic its okay".
--
-- API
--   RevealScale.factor(info) -> number (finite, >= 1)
--     info = { tier = 1..6 (Common..Secret) and/or tierName = "Common".."Secret",
--              size = "Standard"|"Large"|"Giant"|"Colossal" (nil = Standard),
--              mutation = "Natural"|"Gilded"|"Prismatic"|"Celestial" (nil = Natural),
--              span = visual length in studs (Stage's state.span: species span x size x mild rarity) }
--   The multiplier for Dressing's coverage share: share = min(curve(span) * factor, COVER_MAX 2.6), where
--   curve is Dressing's length-only table (copied below as BASE). Common Standard Natural = exactly 1.
--   Never errors: a non-table / unusable info returns 1; unknown fields fall back to Common / Standard / Natural.
--   RevealScale.cover(info) -> the share it aims for (base x factor), for tests.
--
-- THE CURVE (b = BASE(span), the length-only share; c = b x factor)
--   1. raw multipliers   rarity  Common 1, Uncommon 1.12, Rare 1.25, Epic 1.40, Legendary 1.58, Secret 1.80
--                        size    Standard 1, Large 1.06, Giant 1.14, Colossal 1.24
--                        mutation Natural 1, Gilded 1.05, Prismatic 1.08, Celestial 1.12
--   2. small boost       the rarity excess (r-1) is multiplied by GAIN(b): 1.8 for b <= .44 (span <= 5),
--                        smoothstep back to 1.0 by b = .84 (span 30). Size / mutation are not boosted.
--   3. huge taper        f = r' x size x mutation;  f = 1 + (f-1) x T(b),  T = 1 at b <= .84 (span 30),
--                        smoothstep to .35 at b = 1.6 (span 260): giants are already enormous.
--   4. soft ceiling      C(b) = 1.05 + 1.10 x smoothstep((b-.36)/1.24)  (1.05 for the tiniest, 2.15 for the
--                        biggest); c above .8 C is compressed with tanh toward C, so nothing becomes a wall of
--                        texture and the face shift in Dressing.view still has room. factor = max(c/b, 1).
--   Resulting share (Standard Natural; Colossal in brackets), Common / Rare / Epic / Legendary / Secret:
--     Orbit Pea 2.3     .36 / .54 / .65 / .79 / .94    (.51 / .76 / .91 / 1.02 / 1.06)
--     Sunstar Koi 3     .39 / .58 / .70 / .84 / .99    (.54 / .81 / .96 / 1.05 / 1.07)
--     Daybreak Manta 22 .73 / .98 / 1.12 / 1.27 / 1.38 (1.10 / 1.40 / 1.50 / 1.56 / 1.60)
--     Boltjaw 26        .79 / 1.04 / 1.19 / 1.34 / 1.45 (1.16 / 1.46 / 1.57 / 1.63 / 1.68)
--     Megalodon 76      1.16 / 1.41 / 1.56 / 1.71 / 1.84 (1.52 / 1.75 / 1.86 / 1.96 / 2.04)
--     Astral Titan 90   1.23 / 1.47 / 1.60 / 1.74 / 1.87 (1.56 / 1.78 / 1.89 / 1.98 / 2.06)
--     Prismwake 120     1.35 / 1.55 / 1.66 / 1.79 / 1.91 (1.64 / 1.84 / 1.94 / 2.03 / 2.09)
--   (span = species span x size visual x CreatureSizing rarity factor, as Stage computes it.) Max anywhere: ~2.15.
-- Rollback: delete this module; Dressing falls back to its phase 23 share (curve + small additive bonus).

local RevealScale={}

local ORDER={"Common","Uncommon","Rare","Epic","Legendary","Secret"}
local RARITY={Common=1,Uncommon=1.12,Rare=1.25,Epic=1.40,Legendary=1.58,Secret=1.80}
local SIZE={Standard=1,Large=1.06,Giant=1.14,Colossal=1.24}
local MUTATION={Natural=1,Gilded=1.05,Prismatic=1.08,Celestial=1.12}
-- Dressing's length-only share (keep in step with Dressing's COVER table)
local BASE={{2.3,.36},{5,.44},{12,.56},{20,.70},{30,.84},{50,1.0},{70,1.12},{120,1.35},{260,1.6}}
local SMALL_GAIN,SMALL_FROM,SMALL_TO=1.8,.44,.84
local TAPER_FROM,TAPER_TO,TAPER_K=.84,1.6,.35
local CEIL_LO,CEIL_HI,CEIL_FROM,CEIL_TO=1.05,2.15,.36,1.6
RevealScale.RARITY=table.freeze(table.clone(RARITY))
RevealScale.SIZE=table.freeze(table.clone(SIZE))
RevealScale.MUTATION=table.freeze(table.clone(MUTATION))

local function finite(n:any):boolean
    return type(n)=="number" and n==n and n>-math.huge and n<math.huge
end
local function smooth(x:number):number
    x=math.clamp(x,0,1)
    return x*x*(3-2*x)
end
local function lerp(a:number,b:number,t:number):number
    return a+(b-a)*t
end
-- "epic" / "EPIC" / " Epic " -> "Epic"
local function name(v:any):string?
    if type(v)~="string" then return nil end
    v=string.match(v,"^%s*(.-)%s*$") or ""
    if v=="" then return nil end
    return string.upper(string.sub(v,1,1))..string.lower(string.sub(v,2))
end
function RevealScale.base(span:any):number
    local L=if finite(span) and span>0 then span else 12
    if L<=BASE[1][1] then return BASE[1][2] end
    for i=2,#BASE do
        local a,b=BASE[i-1],BASE[i]
        if L<=b[1] then
            local u=(math.log(L)-math.log(a[1]))/(math.log(b[1])-math.log(a[1]))
            return a[2]+(b[2]-a[2])*u
        end
    end
    return BASE[#BASE][2]
end
local function rarityOf(info:any):number
    local n=name(info.tierName)
    if n and RARITY[n] then return RARITY[n] end
    local t=info.tier
    if type(t)=="string" then
        local s=name(t)
        if s and RARITY[s] then return RARITY[s] end
        t=tonumber(t)
    end
    if finite(t) then return RARITY[ORDER[math.clamp(math.floor(t+.5),1,#ORDER)]] end
    return 1
end
local function compute(info:any):number
    if type(info)~="table" then return 1 end
    local r=rarityOf(info)
    local s=SIZE[name(info.size) or "Standard"] or 1
    local m=MUTATION[name(info.mutation) or "Natural"] or 1
    local b=RevealScale.base(info.span)
    -- 2. small creatures feel rarity the most
    local gain=if b<=SMALL_FROM then SMALL_GAIN else lerp(SMALL_GAIN,1,smooth((b-SMALL_FROM)/(SMALL_TO-SMALL_FROM)))
    r=1+(r-1)*gain
    -- 3. huge creatures taper
    local f=r*s*m
    f=1+(f-1)*lerp(1,TAPER_K,smooth((b-TAPER_FROM)/(TAPER_TO-TAPER_FROM)))
    -- 4. soft ceiling on the final share
    local cap=lerp(CEIL_LO,CEIL_HI,smooth((b-CEIL_FROM)/(CEIL_TO-CEIL_FROM)))
    local c=b*f
    local knee=.8*cap
    if c>knee then c=knee+(cap-knee)*math.tanh((c-knee)/(cap-knee)) end
    return math.max(c/b,1)
end
function RevealScale.factor(info:any):number
    local ok,f=pcall(compute,info)
    if ok and finite(f) and f>0 then return f end
    return 1
end
function RevealScale.cover(info:any):number
    local span=if type(info)=="table" then info.span else nil
    return RevealScale.base(span)*RevealScale.factor(info)
end

return table.freeze(RevealScale)
