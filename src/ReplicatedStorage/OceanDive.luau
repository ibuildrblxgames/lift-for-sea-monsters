-- LOCAL CHANGES for Lift the Ocean (everything else is the Living Depths kit's Studio/OceanDive.luau):
--   * Dive.Assets carries this experience's uploaded wall textures, zone music and gate cue.
--   * Zone creature ids are this game's Catalog ids; catch models come from
--     ReplicatedStorage.OceanAssets.Creatures and any confirmed id is shown.
--   * options.approach / options.form: the catch swims up before the cube closes.
--   * options.keepOpen: the shot stays until the caller cancels it. Dive.SetCatch binds a late result.
--   * Phase 7 (sizes, mutations, the rarity ladder of the catch scene), all optional:
--       options.tier      1 Common .. 6 Secret (default 1)
--       options.size      "Standard" | "Large" | "Giant" | "Colossal" (default Standard)
--       options.mutation  "Natural" | "Gilded" | "Prismatic" | "Celestial" (default Natural)
--       Dive.SetCatch(creatureId, approach, form, info)   info = { tier, size, mutation }
--     The creature is scaled by tier scale x size scale from its first frame (the silhouette of a
--     big one is big; it overflows the cage rather than shrinking). Tier colour and mutation only
--     show from the moment it takes the bait. Common / Uncommon keep the plain scene; Rare adds
--     the tier's colour (rim light, shafts) and a longer push-in; Epic dims the room, glints the
--     silhouette's eyes and throws a shock ring; Legendary adds letterbox bars, a slow-motion
--     beat, a burst of rays, a colour flash and camera shake; a Secret darkens the zone, stops
--     all motion for a heartbeat, circles the cage once and bursts over the whole screen.
--     Gilded showers gold flecks, Prismatic throws a rainbow ring, Celestial drops a star column.
--     The total time is unchanged: everything happens inside `approach` + `form`.
--     options.reducedMotion: fades only (no flash, shake, slow motion or bursts).
--   * Studio preview only: options.mount (a GuiBase2d to draw into, e.g. a SurfaceGui) and
--     options.manual (no render binding; drive the shot with Dive.Step(dt)).
--   * Phase 9 (Bait Shop): options.bait = { id, name, color (hex), x, y, imageId | nil, atlasId | nil }
--     | nil (ReplicatedStorage.BaitCage.row(foodId) builds it). The confirmed food rides down in the
--     kit's cage on a bridle between the two weights (icon toward the lens, sparks in its colour
--     while descending; nothing moves with options.reducedMotion), is lowered into the open cage
--     at the landing and is what the creature takes (instead of the plain pink lure). nil (an auto
--     lift, a 100x slam, a bare chain): no food cage, the shot is exactly as before. Optional in
--     every way: without the BaitCage module or on any error the bare rig plays on.
--   * Phase 10 (THE BITE): the catch scene is the owner's First Bite choreography for every catch,
--     with the creature's own model and the food that is on the chain. ONE timeline over
--     options.approach seconds (the bite lands exactly on it), then options.form:
--       the food settles in the open cage -> a silhouette comes out of the dark (Rare and up: a
--       shadow first passes behind the food and is gone; a Secret passes twice) -> it stops in
--       front of the food, creeps up and noses it (the basket swings) -> backs off (Epic and up
--       feint first) -> coils -> STRIKES: the food goes into its mouth, the cage and the weights
--       jolt, bubbles burst, the screen flashes in the tier's colour -> it carries on through the
--       bait into the cage, turns its face to the lens and is shown while the cage snaps shut.
--     The mouth follows a smooth path (Hermite curves, re-parametrised by arc length) on a C1 time
--     curve; the heading is the path's own tangent (backing off never flips it), it banks into its
--     turns, its tail beat follows its speed. Nothing is created, removed or re-posed in view: the
--     silhouette fades out of the murk, the food is eaten at the mouth, the empty basket is whipped
--     up and away with the chain. Everything is driven by time, never by frames.
--       options.approach < 1.5: a short version (out of the dark, a beat in front of the food, strike).
--       options.approach = 0 (quick lifts): the creature fades in inside the closing cage.
--       options.reducedMotion: the calm version: a silhouette already at the food, the food fades,
--       the creature is shown with a soft dip (no flash, shake, burst or jolt) and glides to the middle.
--     A result that arrives after the chain has landed (options.keepOpen, no creatureId yet, no
--     options.onLanded): the cage waits open with the food in it and the encounter starts when
--     Dive.SetCatch brings the creature. options.onLanded / keepOpen (First Bite) are untouched.
--     The food cage on the way down is alive (ReplicatedStorage.BaitCage, LIVING MOTION).
--     LENS-LOCKED RIG. Everything that moves with the lens (both weights with their chains, the
--     bridle, the food cage and its picture, the plain lure, the catch cage, the creature, its eye
--     glints) lives in a second, transparent viewport "Rig" stacked on "Scene", with a camera of
--     its own that copies the scene's lens (CFrame, field of view, shake) and the scene's light at
--     the end of every frame. Nothing is ever streamed into it, so the scenery that streams into
--     "Scene" can never make the rig a frame late. The rig is kept in LENS-LOCAL space: its camera
--     is the scene's lens with the vertical journey taken out (CF(0, -lens height, 0) * lens: it
--     keeps the pan, pitch, weave, roll, shake and field of view and stays near y 0) and every rig
--     object, and everything projected from it onto the overlay, is placed from that camera. So
--     nothing in "Rig" ever travels: its only motion is sway, swing and the catch itself, and a
--     transform that reaches the viewport a frame late cannot be seen (only a camera update is
--     immediate, and the scene's camera is what flies). While the lens travels fast the scenery's
--     own small motions are held (no PivotTo) and pick up from where they stopped as it slows.
--     options.onFrame still gets the scene view and
--     its camera. The food's picture is a Decal on a thin part in the basket's window (it cannot
--     leave its basket); Dive.Food2D = true goes back to the picture drawn over the scene. A food
--     without an image id keeps its name drawn over the scene.
--   * Phase 16 (THE BAIT ITSELF, no cage). What rides down between the weights is no longer the
--     basket with the food's picture but the bait itself: the 3D model the catch animation shows
--     (ReplicatedStorage.Ocean.BaitModel builds it from the owner's kit, OceanReveal.Art.Foods),
--     hooked on the bridle by its top. options.bait = nil (a lift without food) carries the kit's
--     plain pearl lure. The model is built ONCE per lift into "Rig" (BaitCage.newFlat with
--     options.lure) and from then on only moved, exactly the way the basket was: the same solver
--     (LIVING MOTION), the same bridle, sparks, lowering, bite and whip-away; nothing is created
--     or destroyed per frame. Its size is Dive.BaitScale (1.04: this rig's links are 0.60 wide,
--     the kit's 0.576, so the bait is as big next to the chain as in the catch animation). Nothing
--     is drawn over the scene for it (no picture, no name). Without BaitModel or the kit the
--     basket of phases 9 / 10 is used as before (and a lift without food has a bare chain).
--     The catch cube is not drawn while it is hollow for good: a landing without an encounter
--     (options.approach = 0) and without a catch (no options.creatureId, none awaited), which is
--     how the game lands every lift since the catch reveal plays the encounter in its own scene.
--     Before, its edges and water closed round the bait that hangs there (a cage around the
--     bait, with nothing in it). Dive.EmptyCube = true draws it again.
--   * Phase 10 (THE JOURNEY DOWN). A lift is no longer a slideshow of zones:
--       ONE WORLD. The stages of the zones a lift passes hang under one another (Dive.Travel.gap
--       studs apart) and the lens really travels down through them: the zone below is already in
--       view, rising from the bottom of the frame, while the zone above scrolls up and out past the
--       lens. Water colour, light and the shafts blend with the lens' own position between two
--       stages. Nothing is cross-faded or swapped in view (no second viewport during a lift).
--       Stages are streamed: each top-level group of a stage is cloned a little before it can come
--       into view (Dive.Travel.lookAhead studs below the lens, Dive.Travel.budget parts per frame)
--       and destroyed once it has left above, so crossing a boundary costs no hitch and at most
--       three stages are partly alive. options.seconds, the zone / meter read-out and
--       options.onProgress are exactly as before (the label changes as the lens crosses the seam).
--       THE LENS RIDES DOWN WITH THE CAGE: its speed along the way is one eased curve (it never
--       stops between zones and brakes into the destination); a smooth handheld shake, a sway and
--       a roll that grow with that speed and calm before the landing; the weights run a little
--       ahead of the lens and come back (a spring); bubbles, plankton and speed streaks stream up
--       with parallax at the lens' speed; a short field-of-view kick and a shake burst as a zone
--       boundary is crossed; a small settling dip at the landing.
--     Not used (the lift plays as before, one stage per zone, cross-dissolved): options.reducedMotion,
--     lifts shorter than 0.6 s, options.art, options.travel == false, a missing stage model.
--     Tuning, live: Dive.Travel = { gap, lookAhead, budget, shake, sway, roll, kick, lag, streaks }.
-- Lift the Ocean!  /  OceanDive   |   Client ModuleScript
-- Example: local Dive = require(game.ReplicatedStorage.OceanDive)
-- local cancel = Dive.Play(50, {firstVisit=true, creatureId="blue_tang"})
-- Pass a confirmed depth, never live strength. This module only plays visuals.
-- Living Depths. See Studio.md for optional HUD sync, zoom and lightweight mode.
local Dive = {}
local Run = game:GetService("RunService")
local Storage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local V, CF, rot = Vector3.new, CFrame.new, CFrame.Angles
local hex, white = Color3.fromHex, Color3.new(1,1,1)
local u2, px, uv = UDim2.new, UDim2.fromOffset, UDim2.fromScale
local center = Vector2.new(.5,.5)
local clamp, sin, cos = math.clamp, math.sin, math.cos
local pi = math.pi

-- Lift the Ocean, phase 7: the catch's tier, size and mutation (see the header). Phase 19: the game's
-- ONE rarity-to-size curve (FishFactory.curve: rarity x1 / 1.18 / 1.40 / 1.68 / 2.05 / 2.60, size
-- x1 / 1.12 / 1.26 / 1.42), squeezed linearly into this scene's tested range (Common Standard x1 ..
-- Secret Colossal x3.135, the largest of before: the cage and the lens are tuned for it).
local tierScale={1,1.18,1.40,1.68,2.05,2.60}
local sizeScale={Standard=1,Large=1.12,Giant=1.26,Colossal=1.42}
local CURVE_SQUEEZE=(3.135-1)/(2.60*1.42-1)
local tierHex={"C8D6E5","5EE881","4FACFF","C46EFF","FFC43D","FF5470"}   -- Config.tierColors, if Config is missing
local pushExtra={0,0,.8,1.1,1.5,1.9}          -- studs the lens pushes in further, by tier
local vignetteAmt={0,0,0,.36,.48,.62}         -- how dark the room gets round the cage, by tier
local flashAmp={.72,.72,.78,.84,.92,1}        -- the flash of the bite, by tier
local flashDur={.34,.34,.38,.45,.6,.95}
-- Phase 20 (decision 3): the creature that comes for the food is its NATURAL visual length
-- (ReplicatedStorage.Ocean.CreatureSizing: species span x size x mild rarity; 1.5 .. 311 studs),
-- against the cage (6.9) and the food, which stay as they are. This scene's lens hangs 24..32 studs
-- in front of the cage and its paths turn behind it, so a body is shown at its natural length up to
-- DIVE_KNEE and above that compressed (strictly growing, the order kept) into the scene's tested
-- largest, DIVE_TOP (= phase 19's Secret Colossal): a 76-stud Megalodon is 12.1, the 259-stud Secret
-- Colossal Prismwake 16.9; frontier giants above 259.2 (up to the 311-stud First Leviathan) are held at 16.93. (This view only plays when the catch reveal cannot.) The cage, the lens and
-- the paths keep following `grow` = that length / 5.4, never under 1.
local DIVE_KNEE,DIVE_TOP,DIVE_MAX=6,5.4*3.135,120*1.6*1.35
local DIVE_G=math.log(DIVE_TOP/DIVE_KNEE)/math.log(DIVE_MAX/DIVE_KNEE)
local function sizingModule()
    if Dive._sizing==nil then
        Dive._sizing=false
        local ocean=Storage:FindFirstChild("Ocean")
        local m=ocean and ocean:FindFirstChild("CreatureSizing")
        if m then
            local ok,s=pcall(require,m)
            if ok and type(s)=="table" then Dive._sizing=s end
        end
    end
    return Dive._sizing
end
function Dive.CatchLength(id,size,tier)
    local S=sizingModule()
    local t=clamp(math.floor(tonumber(tier) or 1),1,6)
    local ok,v=false,nil
    if S then ok,v=pcall(S.span,id,sizeScale[size] and size or nil,t) end
    if not ok or type(v)~="number" or v<=0 then
        return 5.4*(1+(tierScale[t]*(sizeScale[size] or 1)-1)*CURVE_SQUEEZE),nil
    end
    if v<=DIVE_KNEE then return v,v end
    return math.min(DIVE_TOP, DIVE_KNEE*(v/DIVE_KNEE)^DIVE_G),v
end
local function catchScale(opts)
    local tier=clamp(math.floor(tonumber(opts.tier) or 1),1,6)
    local len=Dive.CatchLength(opts.creatureId,opts.size,tier)
    return tier,clamp(len/5.4,1,3.135),len
end
local function tierColor(tier)
    if Dive._tierColors==nil then
        Dive._tierColors=false
        local ocean=Storage:FindFirstChild("Ocean")
        local cfg=ocean and ocean:FindFirstChild("Config")
        if cfg then
            local ok,c=pcall(require,cfg)
            if ok and type(c)=="table" and type(c.tierColors)=="table" then Dive._tierColors=c.tierColors end
        end
    end
    local t=Dive._tierColors
    if t and typeof(t[tier])=="Color3" then return t[tier] end
    return hex(tierHex[tier] or tierHex[1])
end
-- the game's FishFactory dresses the creature in its mutation (parts only: they show in a viewport)
local function factory()
    if Dive._factory==nil then
        Dive._factory=false
        local ocean=Storage:FindFirstChild("Ocean")
        local m=ocean and ocean:FindFirstChild("FishFactory")
        if m then
            local ok,f=pcall(require,m)
            if ok and type(f)=="table" then Dive._factory=f end
        end
    end
    return Dive._factory
end
local function bump(x,c,w)
    local d=math.abs(x-c)
    return d>=w and 0 or .5+.5*cos(pi*d/w)
end
-- Phase 10. A damped spring (zeta < 1) advanced by dt, solved exactly: the same motion at any
-- frame rate. x, v, goal: numbers or Vector3s.
local function springStep(x,v,goal,omega,zeta,dt)
    if dt<=0 then return x,v end
    local d=x-goal
    local zw=zeta*omega
    local wd=omega*math.sqrt(1-zeta*zeta)
    local e=math.exp(-zw*dt)
    local c,sn=cos(wd*dt),sin(wd*dt)
    local b=(v+d*zw)/wd
    return goal+(d*c+b*sn)*e,((b*wd-d*zw)*c-(d*wd+b*zw)*sn)*e
end
-- keys { time, distance, speed }: a C1 time curve (cubic Hermite between the keys)
local function trackAt(keys,t)
    local n=#keys
    if t<=keys[1][1] then return keys[1][2],0 end
    if t>=keys[n][1] then return keys[n][2],0 end
    local lo,hi=1,n
    while hi-lo>1 do
        local mid=(lo+hi)//2
        if keys[mid][1]<=t then lo=mid else hi=mid end
    end
    local a,b=keys[lo],keys[hi]
    local h=b[1]-a[1]
    local u=(t-a[1])/h
    local u2,u3=u*u,u*u*u
    return (2*u3-3*u2+1)*a[2]+(u3-2*u2+u)*h*a[3]+(-2*u3+3*u2)*b[2]+(u3-u2)*h*b[3],
        ((6*u2-6*u)*a[2]+(3*u2-4*u+1)*h*a[3]+(-6*u2+6*u)*b[2]+(3*u2-2*u)*h*b[3])/h
end
-- nodes { p = Vector3, t = unit tangent | nil }: a smooth curve through them (Hermite, tangents
-- along the neighbours unless given), sampled so it can be walked by distance.
local function buildPath(nodes)
    local n=#nodes
    for i=1,n do
        local nd=nodes[i]
        if not nd.t then
            local d=nodes[math.min(n,i+1)].p-nodes[math.max(1,i-1)].p
            nd.t=d.Magnitude>1e-4 and d.Unit or Vector3.xAxis
        end
    end
    local pos,tan,len,marks={nodes[1].p},{nodes[1].t},{0},{0}
    local total,last=0,nodes[1].p
    for i=1,n-1 do
        local p0,p1=nodes[i].p,nodes[i+1].p
        local chord=(p1-p0).Magnitude
        local m0,m1=nodes[i].t*chord,nodes[i+1].t*chord
        local steps=clamp(math.ceil(chord*3),6,48)
        for j=1,steps do
            local u=j/steps
            local u2,u3=u*u,u*u*u
            local p=p0*(2*u3-3*u2+1)+m0*(u3-2*u2+u)+p1*(-2*u3+3*u2)+m1*(u3-u2)
            local d=p0*(6*u2-6*u)+m0*(3*u2-4*u+1)+p1*(-6*u2+6*u)+m1*(3*u2-2*u)
            total+=(p-last).Magnitude
            last=p
            local k=#pos+1
            pos[k],len[k]=p,total
            tan[k]=d.Magnitude>1e-5 and d.Unit or tan[k-1]
        end
        marks[i+1]=total
    end
    return {pos=pos,tan=tan,len=len,total=total,marks=marks}
end
-- the point and the heading `along` studs down the path
local function pathPoint(path,along)
    local len=path.len
    local n=#len
    if along<=0 then return path.pos[1]+path.tan[1]*along,path.tan[1] end
    if along>=path.total then return path.pos[n]+path.tan[n]*(along-path.total),path.tan[n] end
    local lo,hi=1,n
    while hi-lo>1 do
        local mid=(lo+hi)//2
        if len[mid]<=along then lo=mid else hi=mid end
    end
    local span=len[hi]-len[lo]
    local f=span>1e-6 and (along-len[lo])/span or 0
    local t=path.tan[lo]:Lerp(path.tan[hi],f)
    return path.pos[lo]:Lerp(path.pos[hi],f),t.Magnitude>1e-4 and t.Unit or path.tan[lo]
end

-- Optional numeric Roblox image and audio IDs, in order 01 through 12.
-- Set options.art=true to show uploaded paintings in place of the stage geometry.
Dive.Assets = {
    music = {98867451427852,121110858254734,133110927033663,125905746724470,127702873004726,108216249147747,116861844234116,133725233377366,132568537742755,99750102035195,92947480213104,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284,114281786180284}, -- (phase 28) 13..22 reuse the Cosmic Ocean track until their own are uploaded
    art   = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0},
    texture = {132447400960039,114761172932804,136615883625167,103998037584932,121221761637252,70930061133055,73155720710923,128312542735084,125045762420236,83512509786361,126362771309134,87456067867887,0,0,0,0,0,0,0,0,0,0}, -- (phase 28) 13..22: no reef tile
    gate = 92293117508236,
}
Dive.Zones = {
    {name="Shallows", meters=0, accent="25DCCB", top="52F9FF", mid="08BDD9", bottom="006CBB", ids={"01-Sunstar-Koi", "02-Firefly-Clownfox", "03-Thunderpuff", "04-Lotus-Isle-Turtle", "05-Dawnbreaker-Marlin", "06-Pearlclaw-Titan"}},
    {name="Coral Kingdom", meters=50, accent="FF8279", top="26DDFF", mid="397AE3", bottom="284DBB", ids={"07-Moonbow-Tang", "08-Rosefin-Hippocamp", "09-Daybreak-Manta", "10-Boltjaw-Hammerhead", "11-Prism-Bell-Empress", "12-Crownreef-Wyrm"}},
    {name="Kelp Forest", meters=200, accent="57C887", top="77EFB4", mid="0D9886", bottom="044446", ids={"13-Jade-Whiskercat", "14-Sunseed-Otter", "15-Thornspine-Eel", "16-Petalbloom-Kirin", "17-Cinderbloom-Kraken", "18-Wildtide-Stag"}},
    {name="Twilight Zone", meters=500, accent="706CEC", top="7C65DC", mid="4947B9", bottom="190F58", ids={"19-Stardrop-Sprite", "20-Glacier-Chick", "21-Moonveil-Jelly", "22-Silkfin-Kirin", "23-Starspell-Squid", "24-Daybreak-Griffin"}},
    {name="Midnight Zone", meters=1000, accent="F6D866", top="242C90", mid="132263", bottom="19155F", ids={"25-Voltjaw-Whelp", "26-Dreamtide-Dumbo", "27-Lantern-Lynx", "28-Rift-Hydra", "29-Shatterglass-Orca", "30-Eclipse-Sunwolf"}},
    {name="Sunken City", meters=2500, accent="D69853", top="096580", mid="0C5262", bottom="133851", ids={"31-Opalglass-Koi", "32-Crown-Hermit", "33-Chorus-Cherub", "34-Vault-Gargoyle", "35-Citadel-Turtle", "36-Clocktide-Sovereign"}},
    {name="The Abyss", meters=5000, accent="3187D3", top="0752A3", mid="102670", bottom="030E31", ids={"37-Bubble-Sprite", "38-Veilfin-Phantom", "39-Nightfire-Angler", "40-Thunder-Sawhorn", "41-Gilded-Megalodon", "42-Abyss-Ape"}},
    {name="Volcanic Trench", meters=10000, accent="FF642B", top="1C1031", mid="612033", bottom="9F2142", ids={"43-Spark-Shrimp", "44-Volcano-Claw", "45-Cindercoil-Wyrm", "46-Phoenix-Squid", "47-Sunforge-Orca", "48-Caldera-Lion"}},
    {name="Ancient Ocean", meters=25000, accent="B6B686", top="69EEFA", mid="1479B0", bottom="0E2C68", ids={"49-Aurora-Trilobite", "50-Spiral-Seer", "51-Jade-Ironjaw", "52-Snowbloom-Spirit", "53-Glacier-Mosasaur", "54-Frostback-Fenrir"}},
    {name="Atlantis", meters=50000, accent="FBD275", top="7DFBD3", mid="0DADA8", bottom="033A64", ids={"55-Pearlfoam-Unicorn", "56-Sunshield-Ray", "57-Stormfork-Narwhal", "58-Solarflare-Lionfish", "59-Gilded-Tide-Dragon", "60-Thronebreaker-Orca"}},
    {name="The Void", meters=100000, accent="BB8DFF", top="24045C", mid="511A88", bottom="150729", ids={"61-Duskwing-Imp", "62-Moonwatch-Kraken", "63-Glasswing-Phantom", "64-Eclipse-Hammerhead", "65-Nighttide-Hydra", "66-Singularity-Wyrm"}},
    {name="Cosmic Ocean", meters=500000, accent="72E3FF", top="6650EE", mid="2937A6", bottom="B72F9C", ids={"67-Starwish-Bunnyfin", "68-Saturn-Jellycat", "69-Frostwing-Direwolf", "70-Meteor-Megalodon", "71-Starlace-Kirin", "72-Prismwake-Sovereign"}},
    -- (phase 28) Beyond Cosmic: stages ReplicatedStorage.OceanStages.zone_13..22 (built from the kit's Art/Habitat13..22)
    {name="Lanternwake", meters=1000000, accent="FF6643", top="52DEDA", mid="1B7190", bottom="243468", ids={"109-Wickfin-Puff", "110-Festival-Crab", "111-Firecracker-Koi", "112-Lantern-Tassel", "113-Fanwing-Ray", "114-Silkcord-Eel", "115-Shrineback-Turtle", "116-Vermilion-Hammerhead", "117-Thousand-Flame-Wyrm"}},
    {name="Glass Orchard", meters=2000000, accent="FB89DA", top="ACFFCD", mid="1499A4", bottom="26306D", ids={"118-Pear-Pip", "119-Sugarshard-Shrimp", "120-Crystal-Guppy", "121-Gemdrop-Cuttle", "122-Orchid-Manta", "123-Vineglass-Eel", "124-Rosy-Prism-Nautilus", "125-Diamond-Sawshark", "126-The-Orchard-Whale"}},
    {name="Thunderhead Reef", meters=3000000, accent="FFE250", top="AB92FF", mid="5044A4", bottom="191D51", ids={"127-Static-Puff", "128-Stormcurl-Snail", "129-Thunderkite-Sailfin", "130-Raincloud-Jelly", "131-Fulminant-Ray", "132-Arcflash-Eel", "133-Fortress-Terrapin", "134-Voltsplit-Orca", "135-Skybreaker-Leviathan"}},
    {name="Honeycomb Hollow", meters=4000000, accent="FFAC18", top="FFDE73", mid="D47134", bottom="712348", ids={"136-Bumble-Dot", "137-Nectarclaw-Crab", "138-Honeystripe-Angel", "139-Waxcap-Octopus", "140-Marigold-Manta", "141-Queen-Bee-Eel", "142-Honeycomb-Tortoise", "143-Amber-Hornshark", "144-Royal-Apiary-Whale"}},
    {name="Moonlit Carnival", meters=5000000, accent="FF67B9", top="8374E7", mid="342B82", bottom="141E56", ids={"145-Popcorn-Pip", "146-Taffy-Shrimp", "147-Carousel-Betta", "148-Cotton-Candy-Jelly", "149-Confetti-Ray", "150-Streamer-Eel", "151-Pinwheel-Nautilus", "152-Big-Top-Thresher", "153-Midway-Moon-Dragon"}},
    {name="Jade Dragon Pass", meters=6000000, accent="FFBD57", top="B8F581", mid="1B9C78", bottom="0A394B", ids={"154-Bamboo-Sprout", "155-Dewbell-Snail", "156-Lotus-Carp", "157-Jade-Seal-Squid", "158-Kitefin-Manta", "159-Mosswhisker-Wyrm", "160-Pagoda-Turtle", "161-Guardian-Lion-Shark", "162-Emperor-Of-The-Pass"}},
    {name="Clockwork Gulf", meters=7000000, accent="FF9946", top="65E4D3", mid="167188", bottom="1E274B", ids={"163-Brass-Button", "164-Ratchet-Crab", "165-Pendulum-Discus", "166-Minute-Bell-Jelly", "167-Compass-Ray", "168-Winding-Spring-Eel", "169-Gearlock-Nautilus", "170-Escapement-Sawfish", "171-The-Hourkeeper"}},
    {name="Ribbon Aurora", meters=8000000, accent="EF8FFF", top="323B90", mid="147CAE", bottom="202F64", ids={"172-Snowcone-Puff", "173-Polar-Ribbon-Shrimp", "174-Prism-Veiltail", "175-Icicle-Cuttle", "176-Sundog-Ray", "177-Aurora-Oarfish", "178-Glacier-Arch-Turtle", "179-Borealis-Orca", "180-Skyveil-Narwhal"}},
    {name="Blooming Eclipse", meters=9000000, accent="FFE081", top="EE6996", mid="732061", bottom="230F3C", ids={"181-Rosebud-Pip", "182-Briar-Snail", "183-Hibiscus-Lionfish", "184-Parasol-Jelly", "185-Velvet-Petal-Manta", "186-Thornvine-Eel", "187-Nightrose-Nautilus", "188-Dark-Sun-Shark", "189-The-Last-Daylily"}},
    {name="The Worldheart", meters=10000000, accent="FFD15B", top="B5FFEB", mid="199BA4", bottom="0E3860", ids={"190-Heartseed", "191-Halo-Crab", "192-Goldleaf-Seraph", "193-Sunroot-Octopus", "194-Angelwing-Manta", "195-Lifeline-Serpent", "196-Worldtree-Turtle", "197-Crown-Of-Tides", "198-The-First-Leviathan"}},
}
local zones = Dive.Zones
-- Group name, motion, pivot, angular speed, amplitude. Generated from the editable models.
local motions = {
    {
        {"Buoy", "bob", -15.7, 5.7, -7, 0.96, 0.36},
        {"Ribbonfish", "sway", 13, 3, -11, 0.73, 0.16},
        {"DetailVine0", "sway", 0, -5, 9, 0.93, 0.018},
        {"DetailVine1", "sway", 0, -5, 9, 1.13, 0.018},
        {"Turtle0", "bob", 16, 14, -16, 0.74, 1.45},
        {"Turtle1", "bob", 24.5, 12, -17, 0.93, 1.64},
        {"Turtle2", "bob", 26.5, 17, -21, 1.12, 1.83},
        {"DetailSeaGrapes", "sway", -3, 1, -34.5, 0.67, 0.064},
        {"GardenL1", "sway", -26.42089, 17.39997, 11.30615, 0.87, 0.108},
        {"GardenL2", "sway", -26.06655, 7.90018, 14.41722, 0.945, 0.108},
        {"DetailEffervescenceL2", "bob", -26.06655, 7.90018, 14.41722, 1, 1.05},
        {"GardenL3", "sway", -25.71192, -2.10082, 11.31603, 1.02, 0.108},
        {"GardenL4", "sway", -28.75321, -12.56188, 16.65121, 1.095, 0.108},
        {"DetailEffervescenceL4", "bob", -28.75321, -12.56188, 16.65121, 1.2, 1.05},
        {"GardenL5", "sway", -28.49706, -25.40432, 15.39654, 1.17, 0.108},
        {"DetailWave1L", "sway", -25.43145, 10, 24.41482, 1.32, 0.11},
        {"DetailWave2L", "sway", -24.79468, -3, 22.16825, 1.47, 0.11},
        {"DetailWave3L", "sway", -24.54783, -16, 21.85822, 1.62, 0.11},
        {"GardenR1", "sway", 29.0543, 22.90493, 10.02229, 1.04, 0.108},
        {"GardenR2", "sway", 26.82919, 12.99519, 16.47263, 1.115, 0.108},
        {"DetailEffervescenceR2", "bob", 26.82919, 12.99519, 16.47263, 1, 1.05},
        {"GardenR3", "sway", 28.0371, 3.21203, 10.80989, 1.19, 0.108},
        {"GardenR4", "sway", 26.76851, -7.58982, 12.97196, 1.265, 0.108},
        {"DetailEffervescenceR4", "bob", 26.76851, -7.58982, 12.97196, 1.2, 1.05},
        {"GardenR5", "sway", 26.814, -20.2847, 9.7106, 1.34, 0.108},
        {"DetailWave1R", "sway", 25.91919, 16, 26.21617, 1.52, 0.11},
        {"DetailWave2R", "sway", 25.01439, 3, 26.2716, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.68027, -10, 24.22557, 1.82, 0.11},
        {"Shoal0", "swim", -6, 12.8104, -23, 0.28, 14},
        {"Shoal1", "swim", 14, -15.32517, -17, 0.39, -18},
        {"Shoal2", "swim", -14, -22.44727, -34, 0.33, 22},
    },
    {
        {"Shoal", "sway", 0, 15, -11, 0.8, 0.044},
        {"DetailVine0", "sway", 0, -5, 9, 0.93, 0.018},
        {"DetailVine1", "sway", 0, -5, 9, 1.13, 0.018},
        {"Pearls0", "sway", 0, 10, -11, 0.76, 0.062},
        {"Pearls1", "sway", 0, 10, -11, 0.99, 0.062},
        {"Hippocampus0", "bob", 16, 5, 3, 0.91, 1.04},
        {"Hippocampus1", "bob", -16, -0.3, 2, 1.12, 1.34},
        {"Hippocampus2", "bob", 11, -15, -14, 1.33, 1.64},
        {"GardenL1", "sway", -27.26729, 18.28754, 15.52913, 0.87, 0.108},
        {"GardenL2", "sway", -28.46888, 9.12748, 12.11424, 0.945, 0.108},
        {"DetailEffervescenceL2", "bob", -28.46888, 9.12748, 12.11424, 1, 1.05},
        {"GardenL3", "sway", -28.93545, -2.55116, 13.19213, 1.02, 0.108},
        {"GardenL4", "sway", -28.54534, -13.41768, 12.64338, 1.095, 0.108},
        {"DetailEffervescenceL4", "bob", -28.54534, -13.41768, 12.64338, 1.2, 1.05},
        {"GardenL5", "sway", -27.56024, -23.27927, 9.66443, 1.17, 0.108},
        {"DetailWave1L", "sway", -26.88151, 10, 24.88039, 1.32, 0.11},
        {"DetailWave2L", "sway", -25.54983, -3, 22.28264, 1.47, 0.11},
        {"DetailWave3L", "sway", -25.08996, -16, 22.05468, 1.62, 0.11},
        {"GardenR1", "sway", 28.42706, 23.04063, 9.70475, 1.04, 0.108},
        {"GardenR2", "sway", 28.98883, 13.83309, 14.12273, 1.115, 0.108},
        {"DetailEffervescenceR2", "bob", 28.98883, 13.83309, 14.12273, 1, 1.05},
        {"GardenR3", "sway", 26.83627, 2.91728, 9.87858, 1.19, 0.108},
        {"GardenR4", "sway", 26.16163, -7.51651, 12.67299, 1.265, 0.108},
        {"DetailEffervescenceR4", "bob", 26.16163, -7.51651, 12.67299, 1.2, 1.05},
        {"GardenR5", "sway", 27.58697, -19.58422, 12.16919, 1.34, 0.108},
        {"DetailWave1R", "sway", 26.93329, 16, 22.93119, 1.52, 0.11},
        {"DetailWave2R", "sway", 26.41424, 3, 24.57568, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.52012, -10, 23.17649, 1.82, 0.11},
        {"Shoal0", "swim", 6, 13.07166, -23, 0.28, -14},
        {"Shoal1", "swim", -14, -13.08978, -17, 0.39, 18},
        {"Shoal2", "swim", 14, -22.27924, -34, 0.33, -22},
    },
    {
        {"KelpW0", "sway", -14, -18, -8, 0.42, 0.052},
        {"KelpW1", "sway", -18, -18, -4, 0.54, 0.052},
        {"KelpW2", "sway", -22, -18, -18, 0.66, 0.052},
        {"KelpW3", "sway", -26, -10, 5, 0.78, 0.052},
        {"KelpW4", "sway", -30, -10, -26, 0.9, 0.052},
        {"KelpE0", "sway", 14, -18, -8, 0.42, 0.052},
        {"KelpE1", "sway", 18, -18, -4, 0.54, 0.052},
        {"KelpE2", "sway", 22, -18, -18, 0.66, 0.052},
        {"KelpE3", "sway", 26, -10, 5, 0.78, 0.052},
        {"KelpE4", "sway", 30, -10, -26, 0.9, 0.052},
        {"Wheel", "sway", -14, 2.5, -4, 0.66, 0.18},
        {"DetailVine0", "sway", 0, -5, 9, 0.93, 0.018},
        {"DetailVine1", "sway", 0, -5, 9, 1.13, 0.018},
        {"BrassAnchor", "sway", 18.31, 20, 1.1, 0.56, 0.063},
        {"KelpSpiral0L", "sway", -12.4, -33, -13, 0.41, 0.043},
        {"KelpSpiral1L", "sway", -19.4, -33, -16, 0.55, 0.043},
        {"KelpSpiral2L", "sway", -26.4, -33, -19, 0.69, 0.043},
        {"KelpSpiral0R", "sway", 12.4, -33, -13, 0.65, 0.043},
        {"KelpSpiral1R", "sway", 19.4, -33, -16, 0.79, 0.043},
        {"KelpSpiral2R", "sway", 26.4, -33, -19, 0.93, 0.043},
        {"GardenL1", "sway", -26.08906, 17.36351, 12.79536, 0.87, 0.108},
        {"GardenL2", "sway", -27.57964, 6.6694, 15.32724, 0.945, 0.108},
        {"DetailEffervescenceL2", "bob", -27.57964, 6.6694, 15.32724, 1, 1.05},
        {"GardenL3", "sway", -26.73658, -2.77648, 9.52433, 1.02, 0.108},
        {"GardenL4", "sway", -26.75291, -13.15244, 9.13289, 1.095, 0.108},
        {"DetailEffervescenceL4", "bob", -26.75291, -13.15244, 9.13289, 1.2, 1.05},
        {"GardenL5", "sway", -26.37585, -24.92745, 11.59863, 1.17, 0.108},
        {"DetailWave1L", "sway", -24.96342, 10, 22.27527, 1.32, 0.11},
        {"DetailWave2L", "sway", -26.58181, -3, 22.38866, 1.47, 0.11},
        {"DetailWave3L", "sway", -25.07748, -16, 26.0759, 1.62, 0.11},
        {"GardenR1", "sway", 28.31999, 23.47049, 9.50116, 1.04, 0.108},
        {"GardenR2", "sway", 28.29308, 13.29898, 14.79372, 1.115, 0.108},
        {"DetailEffervescenceR2", "bob", 28.29308, 13.29898, 14.79372, 1, 1.05},
        {"GardenR3", "sway", 27.35914, 2.45054, 16.74002, 1.19, 0.108},
        {"GardenR4", "sway", 25.83478, -9.86987, 14.9116, 1.265, 0.108},
        {"DetailEffervescenceR4", "bob", 25.83478, -9.86987, 14.9116, 1.2, 1.05},
        {"GardenR5", "sway", 28.97142, -18.69671, 15.51509, 1.34, 0.108},
        {"DetailWave1R", "sway", 27.0986, 16, 23.35619, 1.52, 0.11},
        {"DetailWave2R", "sway", 27.2097, 3, 23.49463, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.01061, -10, 25.6237, 1.82, 0.11},
        {"Shoal0", "swim", -6, 15.31336, -23, 0.28, 14},
        {"Shoal1", "swim", 14, -12.45835, -17, 0.39, -18},
        {"Shoal2", "swim", -14, -25.48436, -34, 0.33, 22},
    },
    {
        {"Jelly1", "bob", -15.8, 7, -2, 0.59, 0.87},
        {"Jelly2", "bob", 15, 2, -11, 0.73, 0.87},
        {"Jelly3", "bob", 29, 15, -12, 0.87, 0.72},
        {"Jelly4", "bob", -5, 18, -14, 1.01, 0.72},
        {"Jelly5", "bob", 7, 12, -14, 1.15, 0.72},
        {"Jelly6", "bob", 18, 20, -22, 1.29, 0.72},
        {"DetailVine0", "sway", 0, -5, 9, 0.93, 0.018},
        {"DetailVine1", "sway", 0, -5, 9, 1.13, 0.018},
        {"MoonBells0L", "sway", -24, -28, -11, 0.25, 0.025},
        {"MoonBells1L", "sway", -24, -28, -11, 0.7, 0.025},
        {"MoonBells0R", "sway", 24, -28, -11, 0.47, 0.025},
        {"MoonBells1R", "sway", 24, -28, -11, 0.92, 0.025},
        {"SuspendedMoon", "bob", 2, -4, -36, 0.62, 1.32},
        {"MoonOrbits", "spin", 2, -4, -36, 0.22, 1},
        {"GardenL1", "sway", -27.35965, 18.53063, 14.85907, 0.87, 0.084},
        {"GardenL2", "sway", -27.68921, 7.75327, 15.0755, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -27.68921, 7.75327, 15.0755, 1, 1.05},
        {"GardenL3", "sway", -28.6956, -2.77361, 14.32301, 1.02, 0.084},
        {"GardenL4", "sway", -27.77053, -13.14772, 14.25659, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -27.77053, -13.14772, 14.25659, 1.2, 1.05},
        {"GardenL5", "sway", -26.27173, -23.51362, 15.42227, 1.17, 0.084},
        {"DetailWave1L", "sway", -25.67055, 10, 22.74885, 1.32, 0.11},
        {"DetailWave2L", "sway", -27.14166, -3, 24.94985, 1.47, 0.11},
        {"DetailWave3L", "sway", -26.48204, -16, 24.13495, 1.62, 0.11},
        {"GardenR1", "sway", 27.94013, 25.17019, 9.9239, 1.04, 0.084},
        {"GardenR2", "sway", 27.19706, 13.38527, 11.44067, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 27.19706, 13.38527, 11.44067, 1, 1.05},
        {"GardenR3", "sway", 28.3557, 2.82471, 9.88238, 1.19, 0.084},
        {"GardenR4", "sway", 28.24631, -9.78718, 14.13544, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 28.24631, -9.78718, 14.13544, 1.2, 1.05},
        {"GardenR5", "sway", 27.36033, -19.68412, 13.05828, 1.34, 0.084},
        {"DetailWave1R", "sway", 26.39356, 16, 22.83608, 1.52, 0.11},
        {"DetailWave2R", "sway", 26.45977, 3, 25.1237, 1.67, 0.11},
        {"DetailWave3R", "sway", 25.31196, -10, 24.21048, 1.82, 0.11},
        {"Shoal0", "swim", 6, 11.14378, -23, 0.28, -14},
        {"Shoal1", "swim", -14, -15.04063, -17, 0.39, 18},
        {"Shoal2", "swim", 14, -23.10038, -34, 0.33, -22},
    },
    {
        {"Landmark", "sway", -26, 13, -10, 0.76, 0.032},
        {"Canopy", "sway", 25, 20, 3, 1.03, 0.06},
        {"DetailLanterns00", "sway", -14.5, -13.7, 9.66, 0.52, 0.08},
        {"DetailLanterns01", "sway", -19.9, -10.7, 11.46, 0.71, 0.08},
        {"DetailLanterns02", "sway", -25.3, -7.7, 13.26, 0.9, 0.08},
        {"DetailLanterns20", "sway", 14.5, -13.7, 9.66, 0.74, 0.08},
        {"DetailLanterns21", "sway", 19.9, -10.7, 11.46, 0.93, 0.08},
        {"DetailLanterns22", "sway", 25.3, -7.7, 13.26, 1.12, 0.08},
        {"Watcher", "bob", 0, 4, -47, 0.47, 0.5},
        {"DetailSchool", "bob", 0, -2, -13, 1.47, 0.67},
        {"Fireflies", "spin", -4, 4.85, -11.3, 0.44, 1},
        {"ColdOrbit", "spin", -4, 4.85, -12, -0.28, 1},
        {"GardenL1", "sway", -26.28351, 19.58418, 13.51952, 0.87, 0.084},
        {"GardenL2", "sway", -26.66031, 6.91618, 15.7789, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -26.66031, 6.91618, 15.7789, 1, 1.05},
        {"GardenL3", "sway", -27.01744, -1.96775, 10.38439, 1.02, 0.084},
        {"GardenL4", "sway", -26.02613, -14.73854, 16.70418, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -26.02613, -14.73854, 16.70418, 1.2, 1.05},
        {"GardenL5", "sway", -27.17952, -24.95568, 12.39061, 1.17, 0.084},
        {"DetailWave1L", "sway", -26.22053, 10, 23.06, 1.32, 0.11},
        {"DetailWave2L", "sway", -26.07349, -3, 24.31072, 1.47, 0.11},
        {"DetailWave3L", "sway", -26.14964, -16, 24.94194, 1.62, 0.11},
        {"GardenR1", "sway", 29.05283, 24.13956, 12.05436, 1.04, 0.084},
        {"GardenR2", "sway", 27.63548, 13.02089, 9.18391, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 27.63548, 13.02089, 9.18391, 1, 1.05},
        {"GardenR3", "sway", 27.55226, 0.85209, 15.79051, 1.19, 0.084},
        {"GardenR4", "sway", 25.93882, -9.63334, 10.10816, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 25.93882, -9.63334, 10.10816, 1.2, 1.05},
        {"GardenR5", "sway", 27.19059, -18.20386, 9.11374, 1.34, 0.084},
        {"DetailWave1R", "sway", 26.37553, 16, 22.81171, 1.52, 0.11},
        {"DetailWave2R", "sway", 24.58201, 3, 23.49, 1.67, 0.11},
        {"DetailWave3R", "sway", 25.20059, -10, 24.29604, 1.82, 0.11},
        {"Shoal0", "swim", -6, 10.72788, -23, 0.28, 14},
        {"Shoal1", "swim", 14, -17.71997, -17, 0.39, -18},
        {"Shoal2", "swim", -14, -21.47083, -34, 0.33, 22},
    },
    {
        {"ClockHands", "spin", 9.11381, -2.59724, -7.99, -0.07, 1},
        {"Clapper", "sway", 7.51992, 7.40658, -12, 2.9, 0.64},
        {"LanternFestival0", "sway", -30, 16, -4, 0.73, 0.043},
        {"FloodWheel0", "spin", -15.11, -16.6, 10.1, -0.31, 1},
        {"DetailRopeKelp0", "sway", -17, -10, 13, 0.9, 0.056},
        {"LanternFestival2", "sway", 30, 16, -4, 1.03, 0.043},
        {"FloodWheel2", "spin", 15.11, -20.1, 10.1, 0.31, 1},
        {"DetailRopeKelp2", "sway", 17, -10, 13, 1.3, 0.056},
        {"GardenL1", "sway", -28.13643, 18.69061, 9.9037, 0.87, 0.084},
        {"GardenL2", "sway", -28.01916, 9.11967, 13.90293, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -28.01916, 9.11967, 13.90293, 1, 1.05},
        {"GardenL3", "sway", -28.63933, -4.02077, 12.59872, 1.02, 0.084},
        {"GardenL4", "sway", -27.55891, -12.84554, 14.03444, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -27.55891, -12.84554, 14.03444, 1.2, 1.05},
        {"GardenL5", "sway", -26.77082, -23.27681, 14.79877, 1.17, 0.084},
        {"DetailWave1L", "sway", -25.39575, 10, 23.4709, 1.32, 0.11},
        {"DetailWave2L", "sway", -25.99765, -3, 23.02408, 1.47, 0.11},
        {"DetailWave3L", "sway", -27.12314, -16, 22.57985, 1.62, 0.11},
        {"GardenR1", "sway", 27.26851, 23.52178, 13.72872, 1.04, 0.084},
        {"GardenR2", "sway", 27.67434, 13.57909, 9.84441, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 27.67434, 13.57909, 9.84441, 1, 1.05},
        {"GardenR3", "sway", 28.4597, 1.95416, 11.57607, 1.19, 0.084},
        {"GardenR4", "sway", 26.99192, -7.81651, 12.6734, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 26.99192, -7.81651, 12.6734, 1.2, 1.05},
        {"GardenR5", "sway", 25.76055, -20.12157, 16.91018, 1.34, 0.084},
        {"DetailWave1R", "sway", 25.53255, 16, 25.72391, 1.52, 0.11},
        {"DetailWave2R", "sway", 25.52163, 3, 23.67975, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.40081, -10, 23.39776, 1.82, 0.11},
        {"Shoal0", "swim", 6, 14.25382, -23, 0.28, -14},
        {"Shoal1", "swim", -14, -13.80253, -17, 0.39, 18},
        {"Shoal2", "swim", 14, -25.32643, -34, 0.33, -22},
    },
    {
        {"Shark", "bob", 0, 0, -16, 0.79, 0.67},
        {"Gyre0", "spin", 6, -3, -45, 0.087, 1},
        {"Gyre1", "spin", 6, -3, -51, -0.151, 1},
        {"SerpentArm0", "sway", -10.72, -32, -14.3, 0.52, 0.052},
        {"SerpentArm1", "sway", 10.87, -32, -14.4, 0.64, 0.052},
        {"SerpentArm2", "sway", 18.76, -34, -23, 0.76, 0.052},
        {"DetailCombs0", "sway", -19.3, -5, 13, 0.63, 0.043},
        {"DetailCombs2", "sway", 19.3, -5, 13, 0.89, 0.043},
        {"DetailMurmur", "bob", 0, 7, 1, 1.4, 1.4},
        {"GardenL1", "sway", -28.394, 19.02412, 10.08006, 0.87, 0.084},
        {"GardenL2", "sway", -28.30331, 7.34741, 10.04248, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -28.30331, 7.34741, 10.04248, 1, 1.05},
        {"GardenL3", "sway", -26.7488, -3.06117, 12.87888, 1.02, 0.084},
        {"GardenL4", "sway", -26.23548, -12.82908, 10.34341, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -26.23548, -12.82908, 10.34341, 1.2, 1.05},
        {"GardenL5", "sway", -25.8321, -25.25671, 14.61554, 1.17, 0.084},
        {"DetailWave1L", "sway", -26.64451, 10, 25.77245, 1.32, 0.11},
        {"DetailWave2L", "sway", -25.55427, -3, 25.45012, 1.47, 0.11},
        {"DetailWave3L", "sway", -27.07643, -16, 26.02062, 1.62, 0.11},
        {"GardenR1", "sway", 25.84329, 22.70587, 16.60884, 1.04, 0.084},
        {"GardenR2", "sway", 28.80223, 12.28143, 14.18868, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 28.80223, 12.28143, 14.18868, 1, 1.05},
        {"GardenR3", "sway", 28.99033, 3.49505, 16.70372, 1.19, 0.084},
        {"GardenR4", "sway", 27.21274, -9.07539, 13.34059, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 27.21274, -9.07539, 13.34059, 1.2, 1.05},
        {"GardenR5", "sway", 25.78178, -19.56121, 12.13348, 1.34, 0.084},
        {"DetailWave1R", "sway", 24.91845, 16, 25.90623, 1.52, 0.11},
        {"DetailWave2R", "sway", 24.8719, 3, 24.08054, 1.67, 0.11},
        {"DetailWave3R", "sway", 24.74728, -10, 23.72846, 1.82, 0.11},
        {"Shoal0", "swim", -6, 12.45899, -23, 0.28, 14},
        {"Shoal1", "swim", 14, -12.31029, -17, 0.39, -18},
        {"Shoal2", "swim", -14, -24.6491, -34, 0.33, 22},
    },
    {
        {"Fountains", "bob", -10, 0, -12, 3.4, 0.29},
        {"Embers", "bob", -10, 0, -12, 1.91, 0.91},
        {"Smoke", "bob", 0, 0, 0, 1.28, 1.22},
        {"FurnaceHalo", "spin", 13, 5, -44, 0.21, 1},
        {"HeatPlume00", "bob", -13.85, -13.45, 3.66, 0.85, 0.64},
        {"HeatPlume01", "bob", -20.35, -4.6795, 6.45, 1.22, 0.83},
        {"HeatPlume02", "bob", -26.85, 4.091, 9.24, 1.59, 1.02},
        {"HeatPlume20", "bob", 13.85, -11.425, 3.66, 1.07, 0.64},
        {"HeatPlume21", "bob", 20.35, 2.3675, 6.45, 1.44, 0.83},
        {"HeatPlume22", "bob", 26.85, 0.6728, 9.24, 1.81, 1.02},
        {"DetailHotDrops", "bob", 0, 23, -9, 2.37, 0.37},
        {"DetailCascade", "bob", -10.45, -11, -21.34, 2.03, 1.03},
        {"GardenL1", "sway", -26.6645, 19.80842, 12.70602, 0.87, 0.084},
        {"GardenL2", "sway", -26.56806, 6.72978, 11.9498, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -26.56806, 6.72978, 11.9498, 1, 1.05},
        {"GardenL3", "sway", -26.75901, -2.458, 15.85135, 1.02, 0.084},
        {"GardenL4", "sway", -27.67252, -13.93134, 12.26185, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -27.67252, -13.93134, 12.26185, 1.2, 1.05},
        {"GardenL5", "sway", -27.38981, -24.53123, 15.8769, 1.17, 0.084},
        {"DetailWave1L", "sway", -26.66719, 10, 22.14372, 1.32, 0.11},
        {"DetailWave2L", "sway", -26.48933, -3, 22.62759, 1.47, 0.11},
        {"DetailWave3L", "sway", -25.14841, -16, 22.08958, 1.62, 0.11},
        {"GardenR1", "sway", 27.09177, 24.67316, 13.61795, 1.04, 0.084},
        {"GardenR2", "sway", 26.46823, 13.87644, 15.92132, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 26.46823, 13.87644, 15.92132, 1, 1.05},
        {"GardenR3", "sway", 27.97387, 2.5252, 11.09946, 1.19, 0.084},
        {"GardenR4", "sway", 27.78216, -8.04029, 13.88524, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 27.78216, -8.04029, 13.88524, 1.2, 1.05},
        {"GardenR5", "sway", 26.40071, -19.33211, 15.68867, 1.34, 0.084},
        {"DetailWave1R", "sway", 26.49428, 16, 25.7614, 1.52, 0.11},
        {"DetailWave2R", "sway", 25.40787, 3, 22.28648, 1.67, 0.11},
        {"DetailWave3R", "sway", 24.80347, -10, 22.30488, 1.82, 0.11},
        {"Shoal0", "swim", 6, 12.20984, -23, 0.28, -14},
        {"Shoal1", "swim", -14, -15.35716, -17, 0.39, 18},
        {"Shoal2", "swim", 14, -24.94087, -34, 0.33, -22},
    },
    {
        {"IceDust", "bob", 0, 0, 0, 0.71, 0.89},
        {"Nessie", "swim", 3, -10, -17, 0.37, 7.45},
        {"Hatchling", "swim", -14, 19, -35, 0.43, 9},
        {"DetailFrostKelp-4", "sway", -16.25, -11.56, 10, 0.9, 0.15},
        {"DetailFrostKelp-3", "sway", -24.16, -12.56, 12, 1.13, 0.15},
        {"DetailFrostKelp4", "sway", 16.25, -11.56, 10, 1.06, 0.15},
        {"DetailFrostKelp5", "sway", 24.16, -10.56, 12, 1.29, 0.15},
        {"DetailFrost", "bob", 0, 0, 0, 0.73, 1.76},
        {"GardenL1", "sway", -28.48884, 18.69596, 12.66349, 0.87, 0.084},
        {"GardenL2", "sway", -28.05706, 6.64078, 15.47455, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -28.05706, 6.64078, 15.47455, 1, 1.05},
        {"GardenL3", "sway", -26.48968, -2.92083, 12.31172, 1.02, 0.084},
        {"GardenL4", "sway", -26.13903, -14.307, 11.0074, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -26.13903, -14.307, 11.0074, 1.2, 1.05},
        {"GardenL5", "sway", -27.02731, -25.62633, 16.98945, 1.17, 0.084},
        {"DetailWave1L", "sway", -26.21681, 10, 24.43792, 1.32, 0.11},
        {"DetailWave2L", "sway", -26.43862, -3, 23.33945, 1.47, 0.11},
        {"DetailWave3L", "sway", -26.6848, -16, 22.03043, 1.62, 0.11},
        {"GardenR1", "sway", 25.75329, 24.9986, 11.40853, 1.04, 0.084},
        {"GardenR2", "sway", 25.78767, 14.29238, 9.12218, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 25.78767, 14.29238, 9.12218, 1, 1.05},
        {"GardenR3", "sway", 26.27933, 2.54248, 14.92249, 1.19, 0.084},
        {"GardenR4", "sway", 28.36824, -8.46142, 10.11567, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 28.36824, -8.46142, 10.11567, 1.2, 1.05},
        {"GardenR5", "sway", 28.15826, -19.42273, 13.53961, 1.34, 0.084},
        {"DetailWave1R", "sway", 24.51465, 16, 24.90943, 1.52, 0.11},
        {"DetailWave2R", "sway", 26.81801, 3, 23.70803, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.22135, -10, 22.80988, 1.82, 0.11},
        {"Shoal0", "swim", -6, 13.04893, -23, 0.28, 14},
        {"Shoal1", "swim", 14, -12.38171, -17, 0.39, -18},
        {"Shoal2", "swim", -14, -23.04805, -34, 0.33, 22},
    },
    {
        {"Arch", "spin", 0, -3, -13, 0.145, 1},
        {"Crown", "bob", 0, 8, -8, 1.46, 0.58},
        {"DetailFestoon-1", "sway", -16.2, -10.4, 11.27, 1.17, 0.1},
        {"Ray-2", "swim", -7, -11, -16, 0.29, -10},
        {"Ray-1", "swim", -15, -15, -19, 0.363, -8},
        {"DetailFestoon1", "sway", 16.2, -10.4, 11.27, 1.55, 0.1},
        {"Ray2", "swim", 7, -5, -16, 0.29, 10},
        {"Ray3", "swim", 15, -9, -19, 0.363, 8},
        {"KingsGuard", "bob", 0, 0, 0, 0.87, 0.53},
        {"GardenL1", "sway", -28.93776, 19.81397, 16.54448, 0.87, 0.084},
        {"GardenL2", "sway", -26.48601, 6.86724, 12.34855, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -26.48601, 6.86724, 12.34855, 1, 1.05},
        {"GardenL3", "sway", -26.02344, -2.11641, 16.25823, 1.02, 0.084},
        {"GardenL4", "sway", -26.95498, -14.04662, 11.59191, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -26.95498, -14.04662, 11.59191, 1.2, 1.05},
        {"GardenL5", "sway", -26.04406, -25.23231, 9.15364, 1.17, 0.084},
        {"DetailWave1L", "sway", -24.76253, 10, 23.76842, 1.32, 0.11},
        {"DetailWave2L", "sway", -24.91738, -3, 22.25324, 1.47, 0.11},
        {"DetailWave3L", "sway", -25.95321, -16, 26.05017, 1.62, 0.11},
        {"GardenR1", "sway", 28.69834, 23.66351, 16.73457, 1.04, 0.084},
        {"GardenR2", "sway", 26.35021, 12.11745, 10.19902, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 26.35021, 12.11745, 10.19902, 1, 1.05},
        {"GardenR3", "sway", 27.9601, 2.49528, 13.38078, 1.19, 0.084},
        {"GardenR4", "sway", 25.90987, -8.9871, 11.46675, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 25.90987, -8.9871, 11.46675, 1.2, 1.05},
        {"GardenR5", "sway", 26.76093, -20.5342, 13.45611, 1.34, 0.084},
        {"DetailWave1R", "sway", 25.86416, 16, 26.20731, 1.52, 0.11},
        {"DetailWave2R", "sway", 26.15317, 3, 25.99057, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.54485, -10, 22.17817, 1.82, 0.11},
        {"Shoal0", "swim", 6, 14.77221, -23, 0.28, -14},
        {"Shoal1", "swim", -14, -15.12185, -17, 0.39, 18},
        {"Shoal2", "swim", 14, -21.7119, -34, 0.33, -22},
    },
    {
        {"Corona", "sway", -4, 2.2, -19, 0.48, 0.092},
        {"PhotonRing", "spin", -4, 2.2, -19, 0.28, 1},
        {"Island-1False0", "bob", -35.83391, -13.43906, -21, 0.6446595, 0.9788801},
        {"Island-1False1", "bob", -25.67828, -11.60503, -5.8, 0.4753249, 1.266721},
        {"Island-1False2", "bob", -25.79283, -9.5114, 7, 0.5886475, 0.7131895},
        {"Island-1True0", "bob", -35.17609, 14.35859, -21, 0.4771489, 1.145408},
        {"Island-1True1", "bob", -25.86261, 13.81297, -5.8, 0.4904467, 0.7278855},
        {"Island-1True2", "bob", -23.20428, 10.62249, 7, 0.5229823, 0.6447982},
        {"Island1False0", "bob", 37.05938, -15.90255, -21, 0.7515304, 1.138512},
        {"Island1False1", "bob", 28.24396, -13.58361, -5.8, 0.7134925, 1.194084},
        {"Island1False2", "bob", 23.62276, -11.98797, 7, 0.5994727, 1.307195},
        {"Island1True0", "bob", 36.43557, 12.77809, -21, 0.4894014, 0.6312611},
        {"Island1True1", "bob", 23.58033, 10.04087, -5.8, 0.8956089, 0.6967083},
        {"Island1True2", "bob", 24.221, 12.89872, 7, 0.788453, 1.068317},
        {"Spiral", "spin", -4, 2.2, -32, 0.082, 1},
        {"OuterRubble", "spin", -4, 2.2, -32, 0.182, 1},
        {"HollowRays0", "swim", 5, -8.3, -16, 0.36, 9.66},
        {"HollowRays1", "swim", 16, -13, -18, 0.421, 9.66},
        {"HollowRays2", "swim", -16, 14, -17, 0.482, 9.66},
        {"Downrift-1", "bob", -19, -25, -6, 0.39, 1.62},
        {"Downrift1", "bob", 19, -19, -6, 0.67, 1.62},
        {"GardenL1", "sway", -26.7307, 18.33549, 10.84513, 0.87, 0.084},
        {"GardenL2", "sway", -28.42452, 8.89546, 10.49345, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -28.42452, 8.89546, 10.49345, 1, 1.05},
        {"GardenL3", "sway", -26.35563, -2.36584, 10.90919, 1.02, 0.084},
        {"GardenL4", "sway", -26.68451, -13.88661, 16.16949, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -26.68451, -13.88661, 16.16949, 1.2, 1.05},
        {"GardenL5", "sway", -27.12615, -23.53036, 16.27804, 1.17, 0.084},
        {"DetailWave1L", "sway", -24.87955, 10, 22.91021, 1.32, 0.11},
        {"DetailWave2L", "sway", -26.92353, -3, 23.43572, 1.47, 0.11},
        {"DetailWave3L", "sway", -26.06311, -16, 24.62576, 1.62, 0.11},
        {"GardenR1", "sway", 27.26608, 22.77895, 12.58649, 1.04, 0.084},
        {"GardenR2", "sway", 28.40026, 13.84689, 16.59935, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 28.40026, 13.84689, 16.59935, 1, 1.05},
        {"GardenR3", "sway", 27.74582, 3.41701, 12.46147, 1.19, 0.084},
        {"GardenR4", "sway", 26.04776, -9.89835, 14.28811, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 26.04776, -9.89835, 14.28811, 1.2, 1.05},
        {"GardenR5", "sway", 26.00993, -20.69945, 9.76812, 1.34, 0.084},
        {"DetailWave1R", "sway", 26.93585, 16, 25.16242, 1.52, 0.11},
        {"DetailWave2R", "sway", 27.20606, 3, 22.98921, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.32624, -10, 22.78048, 1.82, 0.11},
        {"Shoal0", "swim", -6, 15.8375, -23, 0.28, 14},
        {"Shoal1", "swim", 14, -14.75192, -17, 0.39, -18},
        {"Shoal2", "swim", -14, -21.53727, -34, 0.33, 22},
    },
    {
        {"SolarRays", "spin", 6.3, 5, -19.9, 0.163, 1},
        {"Iris", "sway", 6.3, 5, -19.9, 0.64, 0.157},
        {"Stars", "bob", 0, 0, 0, 0.88, 0.65},
        {"DreamWhale0", "swim", -1, -11.75, -16, 0.28, 8.31},
        {"DreamWhale1", "swim", 16, -17.4, -21, 0.34, 8.31},
        {"TinyWorld0", "bob", -29, 17.5, -15, 0.54, 0.98},
        {"TinyWorld1", "bob", 32, 20, -21, 0.611, 0.98},
        {"TinyWorld2", "bob", -16, -30, -17, 0.682, 0.98},
        {"TinyWorld3", "bob", 17, -32, -18, 0.753, 0.98},
        {"WishingFalls-1", "bob", -21, -21.4, -4, 0.54, 0.86},
        {"WishingFalls1", "bob", 21, -17.8, -4, 0.78, 0.86},
        {"DetailStarAnemones", "bob", 0, 0, 0, 1.15, 0.18},
        {"GardenL1", "sway", -28.04765, 19.63394, 13.33812, 0.87, 0.084},
        {"GardenL2", "sway", -26.96663, 6.98648, 10.64813, 0.945, 0.084},
        {"DetailEffervescenceL2", "bob", -26.96663, 6.98648, 10.64813, 1, 1.05},
        {"GardenL3", "sway", -26.92744, -1.68106, 12.79641, 1.02, 0.084},
        {"GardenL4", "sway", -28.29031, -12.88974, 12.17811, 1.095, 0.084},
        {"DetailEffervescenceL4", "bob", -28.29031, -12.88974, 12.17811, 1.2, 1.05},
        {"GardenL5", "sway", -27.17411, -23.50853, 11.30843, 1.17, 0.084},
        {"DetailWave1L", "sway", -26.07674, 10, 25.28614, 1.32, 0.11},
        {"DetailWave2L", "sway", -26.57418, -3, 24.06724, 1.47, 0.11},
        {"DetailWave3L", "sway", -25.08857, -16, 24.90553, 1.62, 0.11},
        {"GardenR1", "sway", 27.22175, 25.06183, 9.93098, 1.04, 0.084},
        {"GardenR2", "sway", 26.04307, 12.75422, 13.62918, 1.115, 0.084},
        {"DetailEffervescenceR2", "bob", 26.04307, 12.75422, 13.62918, 1, 1.05},
        {"GardenR3", "sway", 28.89, 2.94968, 11.65287, 1.19, 0.084},
        {"GardenR4", "sway", 25.88722, -7.50596, 10.0943, 1.265, 0.084},
        {"DetailEffervescenceR4", "bob", 25.88722, -7.50596, 10.0943, 1.2, 1.05},
        {"GardenR5", "sway", 27.84737, -18.61497, 11.07747, 1.34, 0.084},
        {"DetailWave1R", "sway", 26.44415, 16, 22.54101, 1.52, 0.11},
        {"DetailWave2R", "sway", 26.51126, 3, 22.52225, 1.67, 0.11},
        {"DetailWave3R", "sway", 26.17551, -10, 23.77403, 1.82, 0.11},
        {"Shoal0", "swim", 6, 11.55954, -23, 0.28, -14},
        {"Shoal1", "swim", -14, -13.1889, -17, 0.39, 18},
        {"Shoal2", "swim", 14, -21.4648, -34, 0.33, -22},
    },
    -- (phase 28) from the kit habitats' layer pivots (same map as the stages)
    { -- 13 Lanternwake
        {"LanternSilk", "sway", 2.963, 23.211, 0.740, 0.7, 0.0270},
        {"Beacon-1", "bob", 2.963, 0.988, 31.605, 0.53, 0.6420},
        {"Beacon1", "bob", 2.963, 0.988, 31.605, 0.8300000000000001, 0.6420},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
        {"DriftingCherry", "swim", 2.963, 0.988, 31.605, 0.61, 4.2100},
    },
    { -- 14 Glass Orchard
        {"BottledLight", "bob", 2.963, 0.988, 31.605, 0.68, 0.8519},
        {"Fruit-1", "sway", -21.729, 12.099, -12.841, 0.41, -0.0900},
        {"Fruit1", "sway", 27.655, 12.099, -12.841, 0.41, 0.0900},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 15 Thunderhead Reef
        {"Citadel0", "bob", 2.963, 0.988, 31.605, 0.83, 0.6420},
        {"Citadel1", "bob", 2.963, 0.988, 31.605, 0.76, 0.7284},
        {"Citadel2", "bob", 2.963, 0.988, 31.605, 0.69, 0.8148},
        {"Citadel3", "bob", 2.963, 0.988, 31.605, 0.6199999999999999, 0.9013},
        {"Arc", "bob", 2.963, 0.988, 31.605, 0.78, 0.5309},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 16 Honeycomb Hollow
        {"Crowncomb", "sway", 2.963, 26.915, -21.483, 0.53, 0.0500},
        {"Bumble0", "swim", 2.963, 0.988, 31.605, 0.34, 5.0619},
        {"Bumble1", "swim", 2.963, 0.988, 31.605, 0.38, -5.0619},
        {"Bumble2", "swim", 2.963, 0.988, 31.605, 0.42000000000000004, 5.0619},
        {"Bumble3", "swim", 2.963, 0.988, 31.605, 0.46, -5.0619},
        {"Bumble4", "swim", 2.963, 0.988, 31.605, 0.5, 5.0619},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 17 Moonlit Carnival
        {"Starwheel", "spin", 14.074, 2.223, -19.014, 0.145, 1.0000},
        {"Pennants", "sway", 2.963, 21.976, 11.851, 0.68, 0.0300},
        {"Balloons-1", "bob", 2.963, 0.988, 31.605, 0.44999999999999996, 1.0494},
        {"Balloons1", "bob", 2.963, 0.988, 31.605, 0.79, 1.0494},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 18 Jade Dragon Pass
        {"CoilingSpine", "sway", 14.074, 7.161, -40.002, 0.59, 0.0460},
        {"Lily-1", "bob", 2.963, 0.988, 31.605, 0.5900000000000001, 0.9136},
        {"Lily1", "bob", 2.963, 0.988, 31.605, 0.75, 0.9136},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 19 Clockwork Gulf
        {"MinuteHand", "spin", -5.679, 7.161, -23.952, -0.16, 1.0000},
        {"Gear0", "spin", 23.951, 5.926, -20.248, 0.20793650793650795, 1.0000},
        {"Gear1", "spin", 14.074, -13.827, -16.544, -0.4152139461172742, 1.0000},
        {"Gear2", "spin", -27.902, -8.889, -17.779, 0.2817204301075269, 1.0000},
        {"Gear3", "spin", -34.075, 7.161, -16.544, -0.5610278372591007, 1.0000},
        {"Gear4", "spin", 37.532, -11.358, -6.668, 0.39046199701937406, 1.0000},
        {"Pendulum", "sway", -5.679, 7.161, -23.952, 0.98, 0.3100},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 20 Ribbon Aurora
        {"Curtain0", "sway", 2.963, 13.334, -57.286, 0.54, 0.0530},
        {"Curtain1", "sway", 2.963, 13.334, -57.286, 0.8300000000000001, 0.0530},
        {"Snow", "bob", 2.963, 0.988, 31.605, 0.63, 1.4815},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 21 Blooming Eclipse
        {"Corona", "spin", 4.198, 7.161, -31.360, 0.075, 1.0000},
        {"PetalTide0", "swim", 2.963, 0.988, 31.605, 0.38, 3.2307},
        {"PetalTide1", "swim", 2.963, 0.988, 31.605, 0.51, 7.3200},
        {"PetalTide2", "swim", 2.963, 0.988, 31.605, 0.64, 6.3993},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
    { -- 22 The Worldheart
        {"Sundial", "spin", 2.963, 8.396, -31.360, 0.085, 1.0000},
        {"Pulse", "bob", 2.963, 0.988, 31.605, 1.55, 0.6790},
        {"Life-1", "bob", 2.963, 0.988, 31.605, 0.6, 0.8642},
        {"Life1", "bob", 2.963, 0.988, 31.605, 0.82, 0.8642},
        {"Drifters", "bob", 2.963, 0.988, 31.605, 0.71, 0.8395},
    },
}
local function valid(x)
    return type(x) == "number" and x >= 0 and x < math.huge
end
local function asset(id)
    if valid(id) and id > 0 then return ("rbxassetid://%.0f"):format(id) end
end
function Dive.ZoneAt(depth)
    assert(valid(depth),"Expected non-negative finite depth in meters")
    for i=#zones,2,-1 do if depth >= zones[i].meters then return i end end
    return 1
end
local function cameraY(s)
    return s.options.wide and 50 or 44
end
local function formatM(n)
    local digits = ("%.0f"):format(math.floor(n))
    local grouped = digits:reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,","")
    return grouped.." m"
end
local function smooth(t)
    t = clamp(t,0,1)
    return t*t*(3-2*t)
end
local function create(class,parent,properties)
    local obj = Instance.new(class)
    for k,v in pairs(properties) do obj[k] = v end
    obj.Parent = parent
    return obj
end
local function frame(parent,name,z,color,opacity)
    return create("Frame",parent,{Name=name,ZIndex=z,Size=uv(1,1),BorderSizePixel=0,
        BackgroundColor3=color or white,BackgroundTransparency=1-(opacity or 0)})
end
local function round(obj,scale,pixels)
    create("UICorner",obj,{CornerRadius=UDim.new(scale,pixels)})
end
local function outline(obj,width,color)
    return create("UIStroke",obj,{Color=hex(color or "051026"),Thickness=width,
        LineJoinMode=Enum.LineJoinMode.Round,ApplyStrokeMode=Enum.ApplyStrokeMode.Border})
end
local function label(parent,name,caption,z,stroke)
    local f = create("TextLabel",parent,{Name=name,ZIndex=z,BackgroundTransparency=1,Text=caption,
        Font=Enum.Font.GothamBlack,TextScaled=true,TextColor3=white,Size=uv(1,1),AnchorPoint=center,
        Position=uv(.5,.5),TextXAlignment=Enum.TextXAlignment.Center})
    create("UIStroke",f,{Thickness=stroke or 2.9,Color=hex("06132E"),LineJoinMode=Enum.LineJoinMode.Round})
    return f
end
local function button(parent,name,title,a,b)
    local f=create("TextButton",parent,{Name=name,Text="",ZIndex=20,AutoButtonColor=true,
        Active=true,BorderSizePixel=0,BackgroundColor3=white,Selectable=true})
    local edge=frame(f,"Highlight",21,white,.40)
    edge.Position=uv(.035,.075)
    edge.Size=uv(.93,.075)
    round(edge,.5,0)
    round(f,0,9)
    outline(f,3)
    create("UIGradient",f,{Color=ColorSequence.new(hex(a),hex(b)),Rotation=90})
    local cap=label(f,"Caption",title,22,2.15)
    cap.Size=uv(.9,.61)
    return f,cap
end
local function piece(parent,name,size,cf,tint,shape,alpha)
    return create("Part",parent,{Name=name,Size=size,CFrame=cf,Color=hex(tint),
        Shape=shape or Enum.PartType.Block,Anchored=true,CanCollide=false,CanQuery=false,
        CanTouch=false,CastShadow=false,Material=Enum.Material.SmoothPlastic,Transparency=alpha or 0})
end

-- Only a few links are needed at this camera distance. The leading pod follows the shot,
-- independent of the artist's stage transforms. All of this lives in the ViewportFrame.
local function rig(scene,side,light)
    local model=create("Model",scene,{Name=side==1 and "RightWeight" or "LeftWeight"})
    local yrot=rot(0,0,pi/2)
    for j=1,(light and 15 or 22) do
        local h=light and 1.57 or 1.03
        local cf=CF(0,1.15+(j-1)*h,0)*rot(0,j%2==0 and 1.22 or -.2,0)
        for s=-1,1,2 do
            piece(model,"Link",V(.134,h+.22,.15),cf*CF(s*.245,0,0),s==side and "89D6F2" or "173653")
            piece(model,"Link",V(.60,.17,.15),cf*CF(0,s*(h+.11)*.5,0),"36678A")
        end
    end
    local function disc(y,d,h,c)
        piece(model,"Collar",V(h,d,d),CF(0,y,0)*yrot,c,Enum.PartType.Cylinder)
    end
    disc(.86,.7,.38,"FBBB39")
    disc(.51,1.19,.39,"FFF1A3")
    disc(0,1.55,.92,"193860")
    disc(.27,1.61,.18,"FFB333")
    disc(-.30,1.61,.18,"FFB333")
    disc(-.56,1.26,.30,"59F8FF")
    disc(-.77,.84,.21,"155271")
    piece(model,"Signal",V(.46,.46,.2),CF(0,0,.785)*rot(0,0,pi/4),"9FFFFF")
    model.WorldPivot=CFrame.identity
    return model
end
-- Lift the Ocean, phase 9 (Bait Shop): the equipped food rides down in the kit's cage
-- (ReplicatedStorage.BaitCage). The basket is plain parts in the ViewportFrame; its icon, the
-- name that stands in for a missing image and the trail are drawn over the scene, because a
-- ViewportFrame shows neither billboards nor particles.
local foodScale=1.5
Dive.BaitScale=1.04   -- phase 16: the scale of the bait itself (1 = its size in the catch animation)
local scentPale=hex("FFF8C0")
local function baitKit()
    if Dive._baitKit==nil then
        Dive._baitKit=false
        local m=Storage:FindFirstChild("BaitCage")
        if m and m:IsA("ModuleScript") then
            local ok,kit=pcall(require,m)
            if ok and type(kit)=="table" and type(kit.resolve)=="function" and type(kit.newFlat)=="function"
                and type(kit.icon)=="function" and type(kit.tint)=="function" then
                Dive._baitKit=kit
            end
        end
    end
    return Dive._baitKit or nil
end
local function foodRow(opts)
    local kit=baitKit()
    if not kit then return nil end
    if opts.bait~=nil then
        local ok,row=pcall(kit.resolve,opts.bait)
        if ok and type(row)=="table" then return row,kit end
    end
    -- phase 16: a lift without food carries the plain pearl, wherever the bait itself can be drawn
    if type(kit.lureReady)=="function" then
        local ok,ready=pcall(kit.lureReady)
        if ok and ready==true and type(kit.Plain)=="table" then return kit.Plain,kit end
    end
    return nil
end
local function dropFood(lift)
    local food=lift.food
    lift.food=nil
    if not food then return end
    pcall(function()
        if food.cage then food.cage:Destroy() end
        for _,p in ipairs(food.lines) do p:Destroy() end
        if food.icon then food.icon:Destroy() end
        if food.name then food.name:Destroy() end
        for _,d in ipairs(food.dots) do d[1]:Destroy() end
    end)
end
local function makeFood(s)
    local row,kit=foodRow(s.options)
    if not row then return nil end
    local tint=kit.tint(row)
    local food={row=row,tint=tint,lines={},dots={},next=1,due=0,rand=Random.new(907),born=s.clock,
        cosmic=row.id=="cosmic_starfruit" and {tint,hex("70FF70"),hex("FFE122"),hex("FF6592"),hex("B25AFF")} or nil}
    local rigView=s.rigView or s.view
    -- phase 16: the bait itself (options.lure), built here once and only moved from now on
    food.cage=kit.newFlat(rigView,{scale=foodScale,lure=true,lureScale=tonumber(Dive.BaitScale) or 1.04,
        reduceMotion=s.reduced,picture=Dive.Food2D~=true})
    food.cage:SetBait(row)
    food.lured=food.cage.lured==true
    -- the bait itself: nothing is drawn over the scene. (The basket: its picture is a Decal in the
    -- window wherever it can be; else it is drawn over the scene.)
    food.decal=food.lured or food.cage.pictured==true
    for j=1,2 do food.lines[j]=piece(rigView,"Bridle",V(.08,.08,1),CFrame.identity,"E6FCFF",nil,.2) end
    food.icon=create("ImageLabel",s.base,{Name="Food",ZIndex=5,BackgroundTransparency=1,AnchorPoint=center,
        ScaleType=Enum.ScaleType.Fit,Visible=false})
    local image,offset,size=kit.icon(row)
    if image and not food.decal then
        food.icon.ImageRectOffset=offset
        food.icon.ImageRectSize=size
        food.icon.Image=image
        food.art=true
    end
    food.name=create("TextLabel",s.base,{Name="FoodName",ZIndex=5,BackgroundTransparency=1,AnchorPoint=center,
        Text=tostring(row.name),Font=Enum.Font.GothamBold,TextScaled=true,TextWrapped=true,TextColor3=white,
        TextStrokeTransparency=.2,Visible=false})
    if not s.reduced then
        for j=1,(s.low and 8 or 14) do
            local d=frame(s.base,"Scent",5,tint,0)
            d.AnchorPoint=center
            d.Visible=false
            round(d,.5,0)
            food.dots[j]={d,-9,0,0,0,0,1,j%5}
        end
    end
    return food
end
-- a point of the scene on the overlay: pixels, and how many pixels a stud is there
local function project(s,cam,world)
    local rel=cam:PointToObjectSpace(world)
    local dist=math.max(1,-rel.Z)
    local pps=s.height*s.view.Size.Y.Scale*.5/(dist*math.tan(math.rad(s.camera.FieldOfView*.5)))
    return s.width*.5+rel.X*pps,s.height*.5-rel.Y*pps,pps
end
-- phase 10: the food is taken (eaten at the mouth); the empty basket goes up and away with the chain
local function takeFood(lift,whip)
    local food=lift.food
    if food and not food.takenAt then
        food.takenAt=lift.age
        food.whip=whip
    end
end
-- every frame of the lift. y / near / push: where the weights are (see moveRig). The basket hangs
-- from a ring on the bridle and lives (BaitCage, LIVING MOTION): it trails the weights, swings,
-- rocks in the stream of the descent and settles with an overshoot when the chain stops.
local function foodStep(s,lift,cam,y,near,push,since,boxCF,progress)
    local food=lift.food
    local capture=lift.capture
    local cage=food.cage
    local k=foodScale
    local dt=s.dt or 0
    local now=lift.age
    local calm=s.reduced
    -- the stream of the descent: full on the way down, gone when the chain stops
    local stream=(calm or s.touring or now>=lift.seconds) and 0 or 1-smooth((progress-.6)/.4)
    local wob=calm and 0 or .09+.15*stream
    local jolt=lift.jolt
    local hook=cam*CF(wob*(sin(1.31*s.clock+.4)+.5*sin(2.47*s.clock))+(jolt and jolt.X or 0)+(lift.rigX or 0),
        y-2+.6*wob*sin(1.83*s.clock+1.1)+(jolt and jolt.Y or 0),-28.25+near)
    if capture and capture.stage then
        -- lowered into the open cage: its window ends on the cage's centre
        food.lowerAt=food.lowerAt or since
        hook=hook:Lerp(boxCF*CF(0,cage.hang or 1.22*k,0),smooth((since-food.lowerAt)/.6))
    end
    local gone,eat=0,0
    if food.takenAt then
        local e=now-food.takenAt
        if e>=.44 then
            dropFood(lift)
            lift.foodAt=nil
            return
        end
        eat=smooth(e/(calm and .25 or .08))
        gone=smooth((e-.03)/(calm and .38 or .3))
        if not calm then hook=hook*CF(0,95*e*e*(food.whip or 1),0) end   -- whipped up, out of the frame
    end
    local pose=hook*rot(0,pi,0)   -- the window (the model's -Z) toward the lens
    cage.eat,cage.eatTo=eat,lift.mouthWorld   -- (the picture in the window goes into the mouth)
    if cage.Swing then
        -- (the basket lives in the rig's own space: the lens and its push-in are not a current)
        cage:SetFlow(stream>0 and V(0,16*stream,0) or nil)
        pose=cage:Swing(pose,dt,cam*CF(0,.35*push,near))
    else
        cage:PivotTo(pose)
    end
    if gone>0 and cage.Fade then cage:Fade(gone) end
    local top=cage.ringTop or (pose*CF(0,.3*k,0)).Position
    local lineAlpha=.2+.8*smooth(gone*2.5)
    for j=1,2 do
        local pod=j==1 and lift.left or lift.right
        local from=(pod:GetPivot()*CF(0,-.82,0)).Position
        local len=(top-from).Magnitude
        if len>.05 then
            food.lines[j].Size=V(.08,.08,len)
            food.lines[j].CFrame=CFrame.lookAt((from+top)*.5,top)
        end
        food.lines[j].Transparency=lineAlpha
    end
    -- where the food is on screen (the icon is drawn over the scene: it drifts and turns in its window)
    local win=cage.window or (pose*CF(0,-1.22*k,-.22*k)).Position
    if not food.takenAt then   -- (once it is taken the mouth keeps the point it bit at)
        lift.foodAt=(capture and capture.stage and boxCF) and boxCF:PointToObjectSpace(win) or nil
    end
    local sx,sy,pps=project(s,cam,win)
    local d=1.25*k*pps*(1-eat)
    if eat>0 and lift.mouthPx then
        sx,sy=sx+(lift.mouthPx.X-sx)*eat,sy+(lift.mouthPx.Y-sy)*eat
    end
    local loaded=food.art==true and food.icon.IsLoaded
    local turn=math.deg(cage.turn or 0)
    food.icon.Position=px(sx,sy)
    food.icon.Size=px(d,d)
    food.icon.Rotation=turn
    food.icon.Visible=food.art==true and eat<1 and not food.decal
    food.name.Position=px(sx,sy)
    food.name.Size=px(d*1.1,d*.6)
    food.name.Rotation=turn
    -- the name stands in when there is no image, or when it still has not loaded after a moment
    food.name.Visible=not food.decal and not loaded and (food.art~=true or s.clock-food.born>1.2) and eat<1
    -- the trail: sparks in the food's colour stream away behind the basket's real motion
    local count=#food.dots
    if count==0 then return end
    local pull=cage.pull or stream
    if pull>.12 and not food.takenAt and now>=food.due then
        food.due=now+.05+.06*(1-pull)
        local dot=food.dots[food.next]
        food.next=food.next%count+1
        local r=food.rand
        local flow=cage.stream or V(0,16*stream,0)
        dot[2]=now
        dot[3],dot[4]=sx+r:NextNumber(-.45,.45)*k*pps,sy-r:NextNumber(.2,.9)*k*pps
        dot[5],dot[6]=(flow.X*.24+r:NextNumber(-.7,.7))*pps,-(flow.Y*.24+r:NextNumber(.2,1.4))*pps
        dot[7]=r:NextNumber(.45,.8)
    end
    for _,dot in ipairs(food.dots) do
        local e=now-dot[2]
        local u=e/dot[7]
        local f=dot[1]
        if u>=0 and u<1 then
            local size=(u<.35 and .09+.15*u/.35 or .24*(1-(u-.35)/.65))*1.9*k*pps
            f.Position=px(dot[3]+dot[5]*e,dot[4]+dot[6]*e)
            f.Size=px(size,size)
            if food.cosmic then
                -- Cosmic Starfruit: every spark runs through the five colours
                local p=(u*4+dot[8])%5
                local i=math.floor(p)
                f.BackgroundColor3=food.cosmic[i+1]:Lerp(food.cosmic[(i+1)%5+1],p-i)
            else
                f.BackgroundColor3=food.tint:Lerp(scentPale,u)
            end
            f.BackgroundTransparency=.1+.9*u
            f.Visible=true
        elseif f.Visible then
            f.Visible=false
        end
    end
end
-- Phase 10. The creature's own frame: at its middle, +X along its nose, +Y up.
local function noseFrame(pos,f)
    local z=f:Cross(Vector3.yAxis)
    z=z.Magnitude>1e-3 and z.Unit or Vector3.zAxis
    return CFrame.fromMatrix(pos,f,z:Cross(f),z)
end
-- how much of the creature is seen (0 = nothing, 1 = solid); only writes when it changes
local function setAlpha(capture,alpha)
    local q=math.floor(clamp(alpha,0,1)*32+.5)
    if q==capture.alphaQ then return end
    capture.alphaQ=q
    local a=q/32
    for _,row in ipairs(capture.parts) do
        local p=row[1]
        if p.Parent then p.Transparency=1-(1-row[2])*a end
    end
end
local function restoreSkins(capture)
    local skins=capture.skins
    capture.skins=nil
    if not skins then return end
    for _,k in ipairs(skins) do
        if k.part.Parent then
            if k.texture then k.part.TextureID=k.texture end
            k.part.Color=k.color
            k.part.Material=k.material
        end
    end
end
-- the confirmed creature joins the capture (at the landing, or later through Dive.SetCatch)
local function bindFish(state,capture)
    local opts=state.options
    local tier,grow,length=catchScale(opts)
    capture.tier,capture.grow=tier,grow
    -- phase 7: a rarer / bigger catch is a bigger creature; the cage grows a little with it
    -- (never as much: a giant overflows it)
    capture.cageK=1+.25*clamp((grow-1)/2.1,0,1)
    local mutation=opts.mutation
    if mutation~="Gilded" and mutation~="Prismatic" and mutation~="Celestial" then mutation=nil end
    capture.mutation=mutation
    local id=opts.creatureId
    local assets=Storage:FindFirstChild("OceanAssets")
    local fishFolder=assets and assets:FindFirstChild("Creatures") or Storage:FindFirstChild("MythicCreatures")
    -- the server alone decides the catch, so any confirmed creature id is shown
    local specimen=fishFolder and id and fishFolder:FindFirstChild(id)
    if not (specimen and specimen:IsA("Model") and specimen.Archivable and specimen:FindFirstChildWhichIsA("BasePart",true)) then
        return
    end
    local fish=specimen:Clone()
    -- (phase 20) a new model faces -Z of its Root: its pivot is turned so that +X is its nose too
    local newRoot=fish:FindFirstChild("Root")
    if newRoot and newRoot:IsA("BasePart") then
        fish.PrimaryPart=newRoot
        newRoot.PivotOffset=rot(0,pi/2,0)
        newRoot.Transparency=1
    end
    -- The imported models have their nose along +X of the model's PIVOT (and some pivots are
    -- turned in the world), so the creature is measured and posed in its pivot's axes.
    local function measure()
        local pivot=fish:GetPivot()
        local lo,hi=V(math.huge,math.huge,math.huge),V(-math.huge,-math.huge,-math.huge)
        for _,d in ipairs(fish:GetDescendants()) do
            if d:IsA("BasePart") then
                local rel=pivot:ToObjectSpace(d.CFrame)
                local h=d.Size*.5
                local rv,uv2,lv=rel.RightVector,rel.UpVector,rel.LookVector
                local e=V(math.abs(rv.X)*h.X+math.abs(uv2.X)*h.Y+math.abs(lv.X)*h.Z,
                    math.abs(rv.Y)*h.X+math.abs(uv2.Y)*h.Y+math.abs(lv.Y)*h.Z,
                    math.abs(rv.Z)*h.X+math.abs(uv2.Z)*h.Y+math.abs(lv.Z)*h.Z)
                lo=lo:Min(rel.Position-e)
                hi=hi:Max(rel.Position+e)
            end
        end
        return pivot,(lo+hi)*.5,hi-lo
    end
    local _,_,bounds=measure()
    local diameter=math.max(bounds.X,bounds.Y,bounds.Z,.001)
    fish:ScaleTo(fish:GetScale()*length/diameter)
    local pivot,middle,span=measure()
    local parts={}
    for _,d in ipairs(fish:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored=true d.CanCollide=false d.CanQuery=false d.CanTouch=false
            table.insert(parts,{d,d.Transparency})
        elseif d:IsA("PackageLink") then d:Destroy() end
    end
    capture.fish=fish
    capture.parts=parts
    -- (phase 20) a new model swims by CreatureMotion (mode "approach") when it is there
    if newRoot and fish:GetAttribute("Family")~=nil then
        local ocean=Storage:FindFirstChild("Ocean")
        local m=ocean and ocean:FindFirstChild("CreatureMotion")
        if m then
            local ok,handle=pcall(function() return require(m).attach(fish,"approach") end)
            if ok and handle then
                capture.motion=handle
                fish.Destroying:Connect(function() pcall(function() handle:destroy() end) end)
            end
        end
    end
    capture.rest0=CF(-middle)                 -- the nose frame -> the model's pivot
    capture.len=math.max(span.X,1)
    capture.mouth=V(.48*span.X,-.04*span.Y,0)   -- in the nose frame
    capture.mouthInv=CF(-capture.mouth)
    -- where the eyes would be, in the nose frame
    capture.eyes={CF(.38*span.X,.08*span.Y,-.13*span.Z),CF(.38*span.X,.08*span.Y,.13*span.Z),
        out=.55*math.max(span.Y,span.Z)}
    capture.eyeSize=.24*grow^.6+.04*tier
    capture.restDir=V(capture.dir*cos(.42),0,sin(.42))   -- at rest: its face turned to the lens
    -- Lift the Ocean: the catch comes in as an unknown shadow and is only shown once it has
    -- taken the bait inside the cage (options.approach > 0).
    capture.mystery=capture.approach>0
    if capture.mystery then
        local skins={}
        for _,d in ipairs(fish:GetDescendants()) do
            if d:IsA("MeshPart") then
                table.insert(skins,{part=d,texture=d.TextureID,color=d.Color,material=d.Material})
                d.TextureID=""
                d.Color=hex("0A0F2A")
                d.Material=Enum.Material.SmoothPlastic
            elseif d:IsA("BasePart") then
                table.insert(skins,{part=d,color=d.Color,material=d.Material})
                d.Color=hex("0A0F2A")
                d.Material=Enum.Material.SmoothPlastic
            end
        end
        capture.skins=skins
        local lift=state.lift
        if not (lift and lift.food) then
            -- a bare chain (or a food cage that could not be built): a plain lure on a line is
            -- lowered into the cage from above the frame; it takes the confirmed food's colour
            local lure="FF5FA2"
            local row=foodRow(opts)
            if row and type(row.color)=="string" and #row.color==6 then lure=row.color end
            local bait=create("Model",capture.box,{Name="Bait"})
            local ball={piece(bait,"Lure",V(1.15,1.15,1.15),CF(0,0,0),lure,Enum.PartType.Ball),
                piece(bait,"Shine",V(.4,.4,.4),CF(.26,.3,.38),"FFFFFF",Enum.PartType.Ball)}
            local rest={piece(bait,"Hoop",V(.14,1.75,1.75),CF(0,0,0)*rot(0,pi/2,0),"FFD23F",Enum.PartType.Cylinder,.35),
                piece(bait,"Line",V(.07,40,.07),CF(0,20.9,0),"E6FCFF",nil,.25)}
            bait.WorldPivot=CFrame.identity
            bait:PivotTo(CF(0,30,30))   -- (above the frame until its first step places it)
            capture.bait=bait
            capture.lure={pos=V(0,state.reduced and 0 or 22,0),vel=V(0,0,0),ball=ball,rest=rest,age=0}
        end
    end
    setAlpha(capture,0)   -- nothing is seen until it comes out of the dark (or fades in, on a quick lift)
    fish:PivotTo(CF(0,0,30))   -- (unseen: alpha 0; its first step places it)
    fish.Parent=capture.box
    -- Epic and up: the silhouette's eyes glint before it bites (two small lights, no species clue)
    if capture.mystery and tier>=4 and not state.reduced then
        local glints={}
        for j=1,2 do
            glints[j]=piece(capture.box,"Glint",V(.3,.3,.3),CF(0,0,30),"E8FFFF",Enum.PartType.Ball,1)
            glints[j].Material=Enum.Material.Neon
        end
        capture.glints=glints
    end
end
local function createCapture(state,i,approach)
    local box=create("Model",state.rigView or state.view,{Name="WaterCube"})
    local tier,grow=catchScale(state.options)
    local liquid=piece(box,"Water",V(6.9,6.9,6.9),CF(0,0,30),"31F4FF",nil,1)
    local ribs={}
    for axis=1,3 do
        for a=-1,1,2 do for b=-1,1,2 do
            table.insert(ribs,{piece(box,"Crest",V(.055,.055,.055),CF(0,0,30),"BAFFFF",nil,1),axis,a,b})
        end end
    end
    box.WorldPivot=CFrame.identity
    local opts=state.options
    local capture={box=box,water=liquid,edges=ribs,tier=tier,grow=grow,cageK=1+.25*clamp((grow-1)/2.1,0,1),
        kNow=1,kVel=0,approach=approach,dir=(i%2==0) and -1 or 1}
    if opts.creatureId~=nil then
        bindFish(state,capture)
    elseif approach>0 and state.mode=="play" and opts.keepOpen and not opts.onLanded then
        capture.waiting=true   -- the result is late: the cage waits open until Dive.SetCatch brings the catch
    end
    -- the encounter happens in the cage: the food is lowered into it
    capture.stage=approach>0 and (capture.fish~=nil or capture.waiting==true)
    return capture
end

local function makeUI(s)
    local opts=s.options
    local gui
    if typeof(opts.mount)=="Instance" then
        -- Studio preview: draw into the given surface instead of the player's screen
        gui=create("Frame",opts.mount,{Name="OceanDive",Size=uv(1,1),BackgroundTransparency=1,BorderSizePixel=0})
    else
        local pg=Players.LocalPlayer:WaitForChild("PlayerGui")
        gui=create("ScreenGui",pg,{Name="OceanDive",IgnoreGuiInset=true,ResetOnSpawn=false,
            ZIndexBehavior=Enum.ZIndexBehavior.Global,DisplayOrder=opts.displayOrder or 52})
        -- fill the whole display, notch strips included: a ViewportFrame is not stretched into the
        -- unsafe area the way a plain background is, so safe insets left gradient bars at the sides
        pcall(function() gui.ScreenInsets=Enum.ScreenInsets.None end)
    end
    s.gui=gui
    local base=frame(gui,"Dive",1,white,1)
    base.ClipsDescendants=true
    base.Active=true
    s.base=base
    s.gradient=create("UIGradient",base,{Rotation=90})
    s.plate=create("ImageLabel",base,{Name="Painting",Visible=false,BackgroundTransparency=1,
        ScaleType=Enum.ScaleType.Crop,Size=uv(1,1),ZIndex=2})
    local rays=frame(base,"Light shafts",3)
    s.beams={}
    for j=1,(s.low and 4 or 8) do
        local shaft=frame(rays,"Sunbeam",3,white, j%2==0 and .057 or .095)
        s.beams[j]=shaft
        shaft.Position=uv(-.27+j*(s.low and .33 or .167),.29)
        shaft.AnchorPoint=center
        shaft.Size=uv(j%2==0 and .11 or .045,1.04)
        shaft.Rotation=16
        create("UIGradient",shaft,{Rotation=90,Transparency=NumberSequence.new(.05,1)})
    end
    s.rays=rays
    s.view=create("ViewportFrame",base,{Name="Scene",BackgroundTransparency=1,AnchorPoint=center,
        Position=uv(.5,.5),Size=uv(1,1),ZIndex=4,Ambient=hex("CBCFDB"),LightColor=hex("FFFDE8"),
        LightDirection=V(-.46,-.85,-.62)})
    s.camera=create("Camera",s.view,{Name="Descent",FieldOfView=cameraY(s),CFrame=CF(0,8,62)*rot(-math.atan(10/62),0,0)})
    s.view.CurrentCamera=s.camera
    -- Lift the Ocean: the layer being left lingers in its own viewport, on top, and dissolves
    -- into the next one while it keeps sliding up past the lens (no hard cut between depths).
    s.ghost=create("ViewportFrame",base,{Name="Outgoing",BackgroundTransparency=1,AnchorPoint=center,
        Position=uv(.5,.5),Size=uv(1,1),ZIndex=5,Ambient=hex("CBCFDB"),LightColor=hex("FFFDE8"),
        LightDirection=V(-.46,-.85,-.62),Visible=false})
    s.ghostCam=create("Camera",s.ghost,{Name="Descent",FieldOfView=cameraY(s),CFrame=s.camera.CFrame})
    s.ghost.CurrentCamera=s.ghostCam
    -- (phase 10) the lens-locked rig has a viewport of its own on top of the scene (see the header):
    -- scenery streams into the scene only, so nothing here can be drawn a frame behind the lens
    s.rigView=create("ViewportFrame",base,{Name="Rig",BackgroundTransparency=1,AnchorPoint=center,
        Position=uv(.5,.5),Size=uv(1,1),ZIndex=5,Ambient=hex("CBCFDB"),LightColor=hex("FFFDE8"),
        LightDirection=V(-.46,-.85,-.62)})
    s.rigCam=create("Camera",s.rigView,{Name="Descent",FieldOfView=cameraY(s),CFrame=s.camera.CFrame})
    s.rigView.CurrentCamera=s.rigCam
    s.reveal=frame(base,"Reveal",40,white,0)
    s.outer={}
    for j=1,2 do
        local f=frame(base,"Water fade",5,white,1)
        f.AnchorPoint=Vector2.new(.5,j-1)
        create("UIGradient",f,{Rotation=j==1 and 90 or -90,Transparency=NumberSequence.new(0,1)})
        s.outer[j]=f
    end
    -- Overlay particles work in a ViewportFrame without Workspace emitters or lights.
    -- Three distant plankton lanes and four bubble streams use different rise rates.
    s.motes={}
    local r=Random.new(739)
    local plumes={.105,.295,.717,.899}
    for j=1,(s.low and 43 or 124) do
        local plume = j%3==0 or j%10==1
        local algae = not plume and j%7==0
        local close = j%4==0
        local x = plume and (plumes[(j%4)+1]+r:NextNumber(-.033,.033)) or r:NextNumber()
        local fade = r:NextNumber(.32,.66)
        local speed = r:NextNumber(.026,.067)*(plume and 1.78 or 1)*(close and 1.42 or 1)
        local d = plume and r:NextInteger(5,close and 16 or 10) or r:NextInteger(2,close and 5 or 3)
        local b=frame(base,plume and "Air" or algae and "Algae" or "Plankton",6,white,fade)
        b.AnchorPoint=center
        if plume then
            b.BackgroundTransparency=.91
            local stroke=outline(b,close and 1.25 or 1,"CAFAFF")
            stroke.Transparency=close and .38 or .63
            local spot=frame(b,"Glint",7,white,.82)
            spot.Position=uv(.17,.12)
            spot.Size=uv(.31,.24)
            round(spot,.5,0)
            if close and not s.low then
                local crescent=frame(b,"Refraction",7,hex("67EEFF"),.72)
                crescent.Position=uv(.48,.78)
                crescent.Size=uv(.30,.13)
                crescent.Rotation=-25
                round(crescent,.5,0)
            end
        elseif algae then
            d=r:NextInteger(5,12)
            b.Rotation=r:NextInteger(-88,88)
        end
        b.Size=px(d,algae and d*.38 or d)
        round(b,.5,0)
        s.motes[j]={b,x,r:NextNumber(),speed,plume=plume,algae=algae,diameter=d,close=close}
    end
    s.foam=frame(base,"Foam",8)
    s.edge=frame(s.foam,"Foam crest",8,white,.8)
    s.edge.Visible=false   -- lead: the hard white line across the screen read as a wipe; the bubbles alone mark a boundary
    s.edge.AnchorPoint=center
    s.foamDots={}
    for j=1,(s.low and 18 or 43) do
        local b=frame(s.foam,"Bubble",9,white,.62)
        b.AnchorPoint=center
        round(b,.5,0)
        s.foamDots[j]={b,r:NextNumber(),r:NextNumber(.3,1.55),r:NextNumber(-1,1)}
    end
    s.title=label(base,"Zone","",14,3.1)
    s.title.TextColor3=white
    s.depth=label(base,"Meters","",15,2.4)
    s.depth.TextColor3=hex("FFF59E")
    s.rule=frame(base,"Route",14,hex("0B2648"),.92)
    round(s.rule,.5,0)
    outline(s.rule,1.8)
    s.fill=frame(s.rule,"Reached",15,hex("72F7FF"),1)
    round(s.fill,.5,0)
    s.footer=label(base,"UpNext","",15,1.95)
    s.footer.TextColor3=hex("D1F9FF")
    s.footer.TextWrapped=true
    s.panel=frame(base,"Controls",18)
    s.panel.AnchorPoint=Vector2.new(.5,1)
    local function add(name,caption,c1,c2)
        local obj,text=button(s.panel,name,caption,c1,c2)
        s.buttons[name]=obj
        s.captions[name]=text
    end
    if s.mode=="play" then
        add("Close","Skip","FFDE61","FF8D10")
        s.pads={{"Close",1}}
    else
        add("Prev","<","75EEFF","048EF5")
        add("Next",">","75EEFF","048EF5")
        add("Tour","Tour","FFF579","FF930C")
        add("Lift","Dive","92F985","11C882")
        add("Motion","Motion","C9ACFF","7D56EF")
        add("Close","X","FF8278","EA2338")
        s.pads={{"Prev",.12},{"Next",.12},{"Tour",.20},{"Lift",.19},{"Motion",.25},{"Close",.12}}
    end
    if opts.hud==false then
        s.title.Visible=false
        s.depth.Visible=false
        s.rule.Visible=false
        s.footer.Visible=false
    end
    if s.mode=="play" and opts.hideControls==true then s.panel.Visible=false end
    local gateId=asset(Dive.Assets.gate)
    if gateId and not opts.silent then
        s.gate=create("Sound",gui,{Name="FoamBreak",SoundId=gateId,Volume=.32})
    end
end
local function layout(s)
    local wh=s.base.AbsoluteSize
    local w,h=math.max(wh.X,275),math.max(wh.Y,210)
    local ratio=w/h
    local viewFrac=clamp(ratio/1.075,.25,1)
    s.view.Size=uv(1,viewFrac)
    s.aspect=ratio/viewFrac
    s.camera.FieldOfView=math.deg(2*math.atan(math.tan(math.rad(cameraY(s)*.5))*clamp(1.59/s.aspect,1,1.44)))
    s.baseFov=s.camera.FieldOfView   -- (phase 10) the journey kicks it open and always comes back to this
    if s.ghost then s.ghost.Size=s.view.Size s.ghostCam.FieldOfView=s.camera.FieldOfView end
    if s.rigView then s.rigView.Size=s.view.Size s.rigCam.FieldOfView=s.camera.FieldOfView end
    local scale=clamp(math.min(w/990,h/690),.66,1.82)
    for _,m in ipairs(s.motes) do
        local d=m.diameter*scale
        m[1].Size=px(d,m.algae and d*.38 or d)
    end
    local y=(1-viewFrac)*.5
    for j,f in ipairs(s.outer) do
        f.Position=uv(.5,j==1 and y or 1-y)
        f.Size=uv(1,viewFrac*.087)
        f.Visible=viewFrac<1
        if s.zone then
            local row=zones[s.zone]
            f.BackgroundColor3=hex(j==1 and row.top or row.bottom):Lerp(hex(row.mid),clamp(y*2,0,1))
        end
    end
    local compact=h<420
    local pad=math.min(64,math.max(38,h*.064))
    local pw=s.mode=="play" and math.min(154,w*.4) or math.min(552,w-14)
    local gap=w<435 and 6 or 9
    local pos=0
    local available=pw-gap*(#s.pads-1)
    for _,row in ipairs(s.pads) do
        local width=available*row[2]
        local button=s.buttons[row[1]]
        button.Position=px(pos,0)
        button.Size=px(width,pad)
        pos+=width+gap
    end
    s.panel.Size=px(pw,pad)
    s.panel.Position=u2(.5,0,1,-math.max(12,h*.047))
    local top=math.min(h*.18,math.max(51,h*.073))
    local headline=math.min(compact and 30 or 54,h*.082,w*.104)
    s.title.Size=px(w*.76,headline)
    s.title.Position=px(w*.5,top)
    s.depth.Size=px(math.min(515,w*.75),headline*.75)
    s.depth.Position=px(w*.5,top+headline*.92)
    s.rule.AnchorPoint=center
    s.rule.Position=px(w*.5,top+headline*1.54)
    s.rule.Size=px(math.min(w*.55,276),math.clamp(h*.0105,5,10))
    local line=math.min(.043*h,23)
    s.footer.Position=px(w*.5,h-math.max(12,h*.047)-pad-line-4)
    s.footer.Size=px(w*.92,2*line)
    s.width,s.height=w,h
end

local function updateMusic(s,i)
    if s.options.silent then return end
    if s.oldMusic then s.oldMusic:Destroy() end
    s.oldMusic=s.music
    s.music=nil
    if s.oldMusic then s.lastVolume=s.oldMusic.Volume end
    local id=asset(Dive.Assets.music[i])
    if id then
        s.music=create("Sound",s.gui,{Name="ZoneMusic",SoundId=id,Volume=0,Looped=true})
        s.music:Play()
    end
end
local function cloneStage(src,low)
    if not low then return src:Clone() end
    -- Do not clone the optional details just to delete them on low-power clients.
    local model=create("Model",nil,{Name=src.Name})
    for _,child in ipairs(src:GetChildren()) do
        if child.Archivable and child.Name:sub(1,6)~="Detail" then
            child:Clone().Parent=model
        end
    end
    return model
end

local function addTiles(model,i)
    local url=asset(Dive.Assets.texture[i])
    if not url then return end
    -- Tanks face the camera along local +Z, with the camera tipped down.
    -- Skip narrow trim, moving lights and hidden bottoms.
    for _,layer in ipairs({"Strata","DetailStrata"}) do
        local g=model:FindFirstChild(layer)
        if g then
            for _,p in ipairs(g:GetChildren()) do
                if p:IsA("Part") and p.Shape==Enum.PartType.Block
                    and p.Material~=Enum.Material.Neon and p.Size.X>1.3 then
                    for _,face in ipairs({Enum.NormalId.Back,Enum.NormalId.Top}) do
                        if (face==Enum.NormalId.Back and p.Size.Y>1) or (face==Enum.NormalId.Top and p.Size.Z>1) then
                            create("Texture",p,{Name="ReefTile",Texture=url,Face=face,
                                Transparency=.68,StudsPerTileU=12,StudsPerTileV=12})
                        end
                    end
                end
            end
        end
    end
end

-- THE JOURNEY DOWN (phase 10). Everything the lead may tune, read live:
Dive.Travel={
    gap=100,        -- studs from one zone's stage to the stage of the next zone below it (60..160)
    lookAhead=70,   -- studs below the lens that are built before they can be seen
    budget=260,     -- parts cloned per frame while a stage streams in (160 with lowFX)
    shake=1,        -- handheld shake (0 = none; 1 = about half a stud and one degree at full speed)
    sway=1,         -- the slow side-to-side weave of the lens
    roll=1,         -- how much it rolls with the shake and the weave
    kick=4,         -- degrees of field of view kicked open as a zone boundary is crossed
    lag=1,          -- how far the weights run ahead of the lens at speed (x 1.5 studs)
    streaks=1,      -- brightness of the speed streaks
}
local function hasRays(i)
    return i<=4 or i==6 or i==9 or i==10 or i>=12
end
local function stageSource(i)
    local root=Storage:FindFirstChild("OceanStages")
    local src=root and root:FindFirstChild(("zone_%02d"):format(i))
    if src and src:IsA("Model") and src.Archivable then return src end
    return nil
end
-- a stage measured once: its top-level groups, with how high / low / far each one reaches in the
-- stage's own space (the lens stands 62 studs in front of the origin), first-seen first
local stageInfos={}
local function stageInfo(i)
    local src=stageSource(i)
    local info=stageInfos[i]
    if info and info.src==src then return info end
    stageInfos[i]=nil
    if not src then return nil end
    local anchor=src:FindFirstChild("Origin")
    local inv=(anchor and anchor:IsA("BasePart")) and anchor.CFrame:Inverse() or CFrame.identity
    local groups={}
    local moves={}
    for _,m in ipairs(motions[i] or {}) do moves[m[1]]=m end
    for _,child in ipairs(src:GetChildren()) do
        if child.Archivable and (child:IsA("Model") or child:IsA("BasePart")) then
            local top,bottom,far,n=-math.huge,math.huge,0,0
            local turning=moves[child.Name]
            if turning and not (turning[2]=="spin" or (turning[2]=="sway" and math.abs(turning[7])>.2)) then turning=nil end
            local reach=0
            local function take(d)
                local rel=inv*d.CFrame
                local h=d.Size*.5
                local rv,uv2,lv=rel.RightVector,rel.UpVector,rel.LookVector
                local ey=math.abs(rv.Y)*h.X+math.abs(uv2.Y)*h.Y+math.abs(lv.Y)*h.Z
                local ez=math.abs(rv.Z)*h.X+math.abs(uv2.Z)*h.Y+math.abs(lv.Z)*h.Z
                top=math.max(top,rel.Y+ey)
                bottom=math.min(bottom,rel.Y-ey)
                far=math.max(far,62-(rel.Z-ez))
                n+=1
                if turning then
                    -- a group that turns about its pivot sweeps a circle: measure the circle
                    reach=math.max(reach,(Vector2.new(rel.X-turning[3],rel.Y-turning[4])).Magnitude+h.Magnitude)
                end
            end
            if child:IsA("BasePart") then take(child) end
            for _,d in ipairs(child:GetDescendants()) do
                if d:IsA("BasePart") then take(d) end
            end
            if turning and n>0 then
                top=math.max(top,turning[4]+reach)
                bottom=math.min(bottom,turning[4]-reach)
            end
            if n>0 then
                groups[#groups+1]={src=child,name=child.Name,n=n,top=top+2,bottom=bottom-2,far=far,
                    detail=child.Name:sub(1,6)=="Detail",enter=top+.62*far}
            end
        end
    end
    table.sort(groups,function(a,b) return a.enter>b.enter end)
    info={src=src,inv=inv,groups=groups,moves=moves}
    stageInfos[i]=info
    return info
end
local function tileGroup(group,i)
    local url=asset(Dive.Assets.texture[i])
    if not url then return end
    for _,p in ipairs(group:GetChildren()) do
        if p:IsA("Part") and p.Shape==Enum.PartType.Block
            and p.Material~=Enum.Material.Neon and p.Size.X>1.3 then
            for _,face in ipairs({Enum.NormalId.Back,Enum.NormalId.Top}) do
                if (face==Enum.NormalId.Back and p.Size.Y>1) or (face==Enum.NormalId.Top and p.Size.Z>1) then
                    create("Texture",p,{Name="ReefTile",Texture=url,Face=face,
                        Transparency=.68,StudsPerTileU=12,StudsPerTileV=12})
                end
            end
        end
    end
end
-- the plan of a lift's journey: which zone each band shows, and how far the lens has travelled
-- (studs below its start) against time. It crosses the seam between two stages exactly when the
-- read-out changes zone, never stops on the way and brakes into the destination.
local function beginTravel(s,lift)
    if lift.brief or s.options.art==true or s.options.travel==false then return nil end
    local T=Dive.Travel
    local count,i=lift.count,lift.index
    local bands={}
    for b=1,count do
        local zone=(b==count or count==1) and i or 1+math.floor((b-1)*(i-1)/(count-1))
        if not stageSource(zone) then return nil end
        bands[b]=zone
    end
    local D=clamp(tonumber(T.gap) or 100,60,160)
    local keys={}
    if count==1 then
        keys[1]={0,0,0}
        keys[2]={lift.seconds,14,0}
    else
        local ts,ys={0},{0}
        for b=2,count do
            ts[b]=(b-1)*lift.band
            ys[b]=(b-1.5)*D+14
        end
        ts[count+1]=lift.seconds
        ys[count+1]=(count-1)*D+14
        -- An even descent (a steady cruise, braking over the last 30% of the time) would cross the
        -- seams at its own moments; the read-out names the zones at fixed ones. Each seam is crossed
        -- as near the even moment as it may be without leaving the read-out by more than a blink
        -- (the destination may be named up to 0.6 s before its seam: it is already rising into view).
        local total,slow=ys[count+1],.3
        local vmax=1/(1-slow/2)
        for b=2,count do
            local f=ys[b]/total
            local even=f<=vmax*(1-slow) and lift.seconds*f/vmax
                or lift.seconds*(1-math.sqrt(math.max(0,(1-f)*2*slow/vmax)))
            local tol=math.min(.45,.35*lift.band)
            local late=b==count and math.max(tol,math.min(.6,.175*(lift.seconds-ts[b]))) or tol
            ts[b]=math.max(ts[b-1]+.05,clamp(even,ts[b]-tol,ts[b]+late))
        end
        ts[count]=math.min(ts[count],lift.seconds-.2)
        -- shape-preserving slopes (Fritsch-Carlson): monotone and C1 through every seam
        local n=#ts
        local d={}
        for k=1,n-1 do d[k]=(ys[k+1]-ys[k])/(ts[k+1]-ts[k]) end
        keys[1]={ts[1],ys[1],d[1]}
        for k=2,n-1 do
            local h0,h1=ts[k]-ts[k-1],ts[k+1]-ts[k]
            local w1,w2=2*h1+h0,h1+2*h0
            keys[k]={ts[k],ys[k],(w1+w2)/(w1/d[k-1]+w2/d[k])}
        end
        keys[n]={ts[n],ys[n],0}
    end
    return {gap=D,bands=bands,keys=keys,stages={},nextBand=1,camY=22,speed=0,u=1-14/D,rays=hasRays(bands[1]) and 1 or 0,
        feel={sp=0,lead=0,leadV=0,dip=0,dipV=0,drift=0,amt=0,rush=0,rigX=0}}
end
local function buildGroup(s,st,g)
    local obj=g.src:Clone()
    if obj:IsA("Model") then
        obj:PivotTo(st.at*obj:GetPivot())
    else
        obj.CFrame=st.at*obj.CFrame
    end
    if not s.low and s.options.textures~=false and (g.name=="Strata" or g.name=="DetailStrata") then
        tileGroup(obj,st.zone)
    end
    obj.Parent=st.model
    st.built[#st.built+1]={obj=obj,g=g}
    local m=st.info.moves[g.name]
    if m and obj:IsA("Model") then
        local pivot=st.off*CF(m[3],m[4],m[5])
        table.insert(s.movers,{object=obj,mode=m[2],pivot=pivot,offset=pivot:Inverse()*obj:GetPivot(),
            speed=m[6],amount=m[7],y=pivot.Position.Y,phase=0})
    end
end
-- water colour, light and shafts: a blend of the two stages the lens is between, by where it is
local function travelLook(s,tr)
    local n=#tr.bands
    local lo=clamp(math.floor(tr.u),1,n)
    local w=lo<n and smooth((tr.u-lo-.2)/.6) or 0
    local key=lo*100+math.floor(w*64+.5)
    if key==tr.lookKey then return end
    tr.lookKey=key
    local ia,ib=tr.bands[lo],tr.bands[math.min(n,lo+1)]
    local za,zb=zones[ia],zones[ib]
    local top,mid,bottom=hex(za.top):Lerp(hex(zb.top),w),hex(za.mid):Lerp(hex(zb.mid),w),hex(za.bottom):Lerp(hex(zb.bottom),w)
    s.gradFrom,s.gradTo=nil,nil
    s.gradNow={top,mid,bottom}
    s.gradient.Color=ColorSequence.new({
        ColorSequenceKeypoint.new(0,top),
        ColorSequenceKeypoint.new(.52,mid),
        ColorSequenceKeypoint.new(1,bottom)
    })
    for j,f in ipairs(s.outer) do
        local a=j==1 and f.Position.Y.Scale or 1-f.Position.Y.Scale
        f.BackgroundColor3=(j==1 and top or bottom):Lerp(mid,clamp(a*2,0,1))
    end
    local ambient,light=hex("CED6E2"):Lerp(mid,.23),white:Lerp(top,.13)
    if not s.cinema then
        s.view.Ambient=ambient
        s.view.LightColor=light
    end
    s.baseAmbient,s.baseLight=ambient,light   -- the catch scene tints these and puts them back
    tr.rays=(hasRays(ia) and 1 or 0)*(1-w)+(hasRays(ib) and 1 or 0)*w
end
-- every frame of a travelling lift: where the lens is, and the stages streamed in below it and
-- taken away above it
local function travelStep(s,lift)
    local tr=lift.travel
    local T=Dive.Travel
    local done,speed=trackAt(tr.keys,math.min(lift.age,lift.seconds))
    if lift.age<=0 then speed=tr.keys[1][3] end
    local camY=22-done
    local D=tr.gap
    tr.camY,tr.speed=camY,speed
    tr.u=1+(done-14)/D   -- which stage the lens is on (a whole number: centred on it)
    local seam=math.floor(tr.u+.5)
    if tr.seam and seam>tr.seam then tr.kickAt=s.real end   -- through a boundary: the lens feels it
    tr.seam=seam
    travelLook(s,tr)
    -- what the lens can see: a point `far` studs away shows from kLow x far below it to kUp x far above
    local half=math.rad(((s.baseFov or s.camera.FieldOfView)+8)*.5)
    local pitch=math.atan(10/62)
    local kLow,kUp=math.tan(pitch+half),math.tan(math.max(.05,half-pitch))
    local margin=8+speed*.05
    local ahead=math.max(tonumber(T.lookAhead) or 70,speed*.5)
    local budget=s.low and 160 or (tonumber(T.budget) or 260)
    if s.low then ahead=ahead*.7 end
    -- open the stages whose top can come into view
    while tr.nextBand<=#tr.bands do
        local b=tr.nextBand
        local y=-(b-1)*D
        if y+60+kLow*150<camY-ahead then break end
        tr.nextBand=b+1
        local info=stageInfo(tr.bands[b])
        if info then
            local off=CF((b%2)*.23,y,-(b%2)*.31)   -- (a hair aside: two stages never share a face)
            tr.stages[#tr.stages+1]={band=b,zone=tr.bands[b],y=y,info=info,next=1,built={},off=off,at=off*info.inv,
                model=create("Model",s.view,{Name=info.src.Name})}
        end
    end
    -- build: first-seen first; what could already be seen is built whatever the budget says
    local built=0
    for _,st in ipairs(tr.stages) do
        local groups=st.info.groups
        while st.next<=#groups do
            local g=groups[st.next]
            local enter=st.y+g.top+kLow*g.far   -- the lens height at which the group can first be seen
            if enter<camY-ahead then break end
            if budget<=0 and enter<camY-margin then break end
            st.next+=1
            if not (g.detail and s.low) then
                budget-=g.n
                built+=g.n
                buildGroup(s,st,g)
            end
        end
    end
    tr.built=built
    -- take away what has left above the lens (only ever out of view)
    local st=tr.stages[1]
    if st and st.y>camY then
        for j=#st.built,1,-1 do
            local rec=st.built[j]
            if camY<st.y+rec.g.bottom-kUp*rec.g.far-margin then
                rec.obj:Destroy()
                table.remove(st.built,j)
                tr.dirty=true
            end
        end
        if #st.built==0 and st.next>#st.info.groups then
            st.model:Destroy()
            table.remove(tr.stages,1)
        end
    end
    if tr.dirty then
        tr.dirty=false
        local keep={}
        for _,m in ipairs(s.movers) do
            if m.object.Parent then keep[#keep+1]=m end
        end
        s.movers=keep
    end
end
-- how the lens feels the journey: shake, weave, roll, the kick at a boundary, the dip at the landing
local function travelFeel(s,lift,tr,cam,t,dt)
    local T=Dive.Travel
    local f=tr.feel
    local progress=clamp(lift.age/lift.seconds,0,1)
    f.sp+=(clamp(tr.speed/90,0,1)-f.sp)*(1-math.exp(-dt*6))
    local calm=s.reduced and 0 or 1-smooth((progress-.86)/.14)   -- everything settles before the chain stops
    local e=tr.kickAt and s.real-tr.kickAt or 9
    local kick=e<1.4 and math.exp(-e*5.5)*(1-math.exp(-e*40)) or 0
    local amt=(clamp(.4+.7*f.sp,0,1)*calm+.7*kick)*(tonumber(T.shake) or 1)
    local sway=(tonumber(T.sway) or 1)*(.3+.7*f.sp)*calm
    f.amt,f.rush=amt,f.sp*calm
    if progress>=1 and not f.landed then
        f.landed=true
        f.dipV=-4.5   -- the chain stops: the lens dips and comes back
    end
    if f.landed then f.dip,f.dipV=springStep(f.dip,f.dipV,0,8,.5,dt) end
    if s.baseFov then
        local want=s.baseFov+(tonumber(T.kick) or 4)*kick+2.2*f.rush
        if math.abs(want-s.camera.FieldOfView)>.005 then s.camera.FieldOfView=want end
    end
    -- smooth noise: a few slow sines that never line up
    local n1=sin(t*7.3)+.6*sin(t*12.7+1.3)+.35*sin(t*19.1+.7)
    local n2=sin(t*6.1+2.1)+.6*sin(t*11.3+.2)+.35*sin(t*17.9+1.9)
    local n3=sin(t*5.3+.9)+.5*sin(t*9.7+2.4)
    local weave=1.1*sin(t*.83+.5)*sway
    local roll=tonumber(T.roll) or 1
    -- the rig hangs in front of the lens: it lags the weave and the shake a little
    f.rigX=-.45*weave-.16*(sin((t-.13)*7.3)+.6*sin((t-.13)*12.7+1.3))*amt
    return cam*CF(.3*n1*amt+weave,.24*n2*amt+f.dip,0)
        *rot(math.rad(.2*n2*amt),math.rad(.18*n1*amt),
            math.rad((.6*n3*amt+1.3*sin(t*.83+2)*sway)*roll+1.1*kick*sin(e*17)*roll))
end
-- speed streaks: thin pale lines rushing up past the lens, faster and longer with its speed
local function streakStep(s,tr,dt)
    local f=tr.feel
    local rush=f.rush*(tonumber(Dive.Travel.streaks) or 1)
    local list=s.streaks
    if not list then
        if rush<.06 then return end
        list={}
        s.streaks=list
        local r=Random.new(311)
        for j=1,(s.low and 6 or 14) do
            local b=frame(s.base,"Streak",6,white,0)
            b.AnchorPoint=center
            b.Visible=false
            create("UIGradient",b,{Rotation=90,Transparency=NumberSequence.new({
                NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.5,0),NumberSequenceKeypoint.new(1,1)})})
            local side=j%2==0 and 1 or -1
            list[j]={b,.5+side*r:NextNumber(.14,.49),r:NextNumber(),r:NextNumber(.55,1.5),r:NextNumber(.6,1.3)}
        end
    end
    f.drift+=dt*rush*2.3
    local shown=rush>=.06
    for _,row in ipairs(list) do
        local b=row[1]
        if shown then
            local frac=(row[3]+f.drift*row[4])%1
            b.Position=uv(row[2],1.15-1.3*frac)
            b.Size=px(row[4]>1 and 3 or 2,s.height*(.05+.2*rush)*row[5])
            b.BackgroundTransparency=1-math.min(.5,.3*rush*row[4])
        end
        if b.Visible~=shown then b.Visible=shown end
    end
end
local driftColors={"8EFB70","62FF9B","C4FA72","F8A3FF","32FFDC","64E993","2BC4FF","FFAB43","BCFBFA","74FFDD","FD85FB","BDFDFD",
    "FFF6AD","78FFF1","50F8FF","FFF599","52F9F9","ACFF67","68FFF4","68FFF8","FF8AAB","FFF3C5"} -- (phase 28) 13..22: the habitats' rim
local function change(s,i,breakthrough,travelling)
    local z=zones[i]
    local root=Storage:FindFirstChild("OceanStages")
    local key=("zone_%02d"):format(i)
    local src=root and root:FindFirstChild(key)
    local art=asset(Dive.Assets.art[i])
    local validModel=src and src:IsA("Model") and src.Archivable
    s.zone=i
    s.zoneAt=s.clock
    s.resettle=true
    s.title.Text=z.name
    s.fill.BackgroundColor3=hex(z.accent)
    if travelling then
        -- (phase 10) the journey streams the stages and blends the water by itself (travelStep)
        s.missing=false
        for j,b in ipairs(s.motes) do
            b[1].BackgroundColor3=b.algae and hex(driftColors[i] or z.accent) or
                (j%4==0 and hex(z.accent) or white)
        end
        if breakthrough and not s.reduced then
            s.burst=s.clock
            if s.gate and (not s.lift or s.options.firstVisit) then
                s.gate.TimePosition=0
                s.gate:Play()
            end
        end
        if not s.lift or s.lift.index==i or s.mode=="play" and not s.music then updateMusic(s,i) end
        return
    end
    s.rays.Visible=hasRays(i)
    local blending=s.ghost~=nil and s.lift~=nil and s.model~=nil and not s.reduced and not s.low and s.options.blend~=false
    local toColors={hex(z.top),hex(z.mid),hex(z.bottom)}
    if blending and s.gradNow then
        s.gradFrom,s.gradTo,s.gradAt=s.gradNow,toColors,s.clock
    else
        s.gradFrom,s.gradTo=nil,nil
        s.gradNow=toColors
        s.gradient.Color=ColorSequence.new({
            ColorSequenceKeypoint.new(0,toColors[1]),
            ColorSequenceKeypoint.new(.52,toColors[2]),
            ColorSequenceKeypoint.new(1,toColors[3])
        })
    end
    local oldAmbient,oldLight=s.view.Ambient,s.view.LightColor
    for j,f in ipairs(s.outer) do
        local a=j==1 and f.Position.Y.Scale or 1-f.Position.Y.Scale
        f.BackgroundColor3=hex(j==1 and z.top or z.bottom):Lerp(hex(z.mid),clamp(a*2,0,1))
    end
    s.view.Ambient=hex("CED6E2"):Lerp(hex(z.mid),.23)
    s.view.LightColor=white:Lerp(hex(z.top),.13)
    s.baseAmbient,s.baseLight=s.view.Ambient,s.view.LightColor   -- the catch scene tints these and puts them back
    s.movers={}
    if s.ghostModel then s.ghostModel:Destroy() s.ghostModel=nil end
    if s.model then
        if blending then
            s.ghostModel=s.model
            s.ghostModel.Parent=s.ghost
            s.ghost.Ambient,s.ghost.LightColor=oldAmbient,oldLight
            s.ghost.ImageTransparency=0
            s.ghost.Visible=true
            s.ghostAt=s.clock
            s.ghostFrom=s.camera.CFrame
            s.ghostTime=clamp((s.lift.band or .6)*.62,.25,.6)
        else
            s.model:Destroy()
            if s.ghost then s.ghost.Visible=false end
        end
        s.model=nil
    end
    s.plate.Visible=art~=nil and (s.options.art==true or not validModel)
    if s.plate.Visible then
        s.plate.Image=art
    elseif validModel then
        local model=cloneStage(src,s.low)
        if not s.low and s.options.textures~=false then addTiles(model,i) end
        s.model=model
        local anchor=model:FindFirstChild("Origin")
        if anchor and anchor:IsA("BasePart") then
            model.PrimaryPart=anchor
            model:PivotTo(CFrame.identity)
        end
        model.Parent=s.view
        for _,m in ipairs(motions[i] or {}) do
            local target=model:FindFirstChild(m[1])
            if target and target:IsA("Model") then
                local pivot=CF(m[3],m[4],m[5])
                table.insert(s.movers,{object=target,mode=m[2],pivot=pivot,
                    offset=pivot:Inverse()*target:GetPivot(),speed=m[6],amount=m[7]})
            end
        end
    end
    s.missing=not s.model and not s.plate.Visible
    for j,b in ipairs(s.motes) do
        b[1].BackgroundColor3=b.algae and hex(driftColors[i] or z.accent) or
            (j%4==0 and hex(z.accent) or white)
    end
    if breakthrough and not s.reduced then
        s.burst=s.clock
        if s.gate and (not s.lift or s.options.firstVisit) then
            s.gate.TimePosition=0
            s.gate:Play()
        end
    end
    if not s.lift or s.lift.index==i or s.mode=="play" and not s.music then updateMusic(s,i) end
end
local function foam(s)
    -- A near miss stretches the bubble sheet without changing catch or biome.
    local lift=s.lift
    if lift and not s.reduced then
        local nextZone=zones[lift.index+1]
        local near=nextZone and nextZone.meters-lift.target<=2
        local crossing=not lift.brief and lift.index>1 and s.options.firstVisit
        local q=lift.age/lift.seconds
        local hold=near and q>.84
        if hold or (crossing and q>.50 and q<lift.lastGate) then
            local f=hold and smooth((q-.84)/.16) or smooth((q-.50)/.16)
            local y=.79-f*(hold and .082 or .20)
            s.foam.Visible=true
            s.edge.Position=uv(.5,y)
            s.edge.Size=px(s.width,math.max(1,s.height*.007))
            s.edge.BackgroundTransparency=1-f*.40
            for _,v in ipairs(s.foamDots) do
                local x=v[2]
                local dist=math.abs(x-.5)
                v[1].Position=uv(x,y+.04*f*cos(dist*pi*2)+v[4]*.009)
                local d=math.max(1,s.height*.023*v[3]*f)
                v[1].Size=px(d,d)
                v[1].BackgroundTransparency=.28+.5*math.abs(sin(s.clock*4+v[4]*4))
            end
            return
        end
    end
    local age=s.clock-s.burst
    local bold=not s.lift or s.options.firstVisit
    local t=age/(bold and .53 or .29)
    local shown=not s.reduced and t>=0 and t<1
    s.foam.Visible=shown
    if not shown then return end
    local y=.54-.3*t
    local reach=.5*s.width*(bold and 1 or .73)*(1-(1-t)^3)
    local band=math.max(2,s.height*.022*(1-t))
    s.edge.Position=uv(.5,y)
    s.edge.Size=px(2*reach,band)
    s.edge.BackgroundTransparency=.27+.73*t
    for _,v in ipairs(s.foamDots) do
        local x=(v[2]*2-1)
        v[1].Position=u2(.5,x*reach,y,.068*s.height*(v[4]*t-sin(t*pi)*x*x))
        local d=math.max(1,band*2.55*v[3])
        v[1].Size=px(d,d)
        v[1].BackgroundTransparency=.12+.88*t
    end
end
local function labels(s,i,meters,progress)
    local readout=math.floor(meters)
    local changed=s.readout~=readout or s.progress~=progress
    s.readout=readout
    s.progress=progress
    if not s.callbackError and s.options.onProgress and changed then
        local ok,problem=pcall(s.options.onProgress,readout,i,zones[i].name,progress)
        if not ok then s.callbackError=true warn("OceanDive progress callback: "..tostring(problem)) end
    end
    s.depth.Text=formatM(readout)
    s.fill.Size=uv(clamp(progress,0,1),1)
    local nextZone=zones[i+1]
    if s.missing then
        s.footer.Text=("Missing  OceanStages / zone_%02d"):format(i)
    elseif s.lift then
        if s.lift.age<s.lift.seconds then
            s.footer.Text="Target  "..formatM(s.lift.target)
        else
            s.footer.Text=nextZone and (nextZone.meters-meters<=2) and
                ("Next  "..nextZone.name.."   +"..formatM(nextZone.meters-meters)) or "Depth reached!"
        end
    else
        s.footer.Text=nextZone and ("Next   "..nextZone.name.."   "..formatM(nextZone.meters)) or ("Final biome   •   %d / %d"):format(i,#zones)
    end
end
-- phase 7: everything the catch scene added goes with the lift (overlay frames, tint, time scale)
local function endCinema(s)
    local c=s.cinema
    s.cinema=nil
    s.tscale=nil
    s.shakeAt,s.blastAt=nil,nil
    s.flashAmp,s.flashDur,s.flashHard,s.flashRise=nil,nil,nil,nil
    if s.reveal then s.reveal.BackgroundColor3=white end
    if not c then return end
    for _,f in ipairs(c.all) do f:Destroy() end
    if s.baseLight and s.view then
        s.view.LightColor=s.baseLight
        s.view.Ambient=s.baseAmbient
    end
end
local function clearLift(s)
    local lift=s.lift
    if not lift then return end
    dropFood(lift)
    if lift.left then lift.left:Destroy() lift.right:Destroy() end
    if lift.capture then lift.capture.box:Destroy() end
    if lift.travel then
        -- the journey's stages go; the preview builds its own single stage again
        for _,st in ipairs(lift.travel.stages) do st.model:Destroy() end
        s.movers={}
        s.zone=nil
        if s.baseFov then s.camera.FieldOfView=s.baseFov end
        if s.streaks then
            for _,row in ipairs(s.streaks) do row[1].Visible=false end
        end
    end
    if lift.puffs then
        for _,d in ipairs(lift.puffs) do d[1]:Destroy() end
        lift.puffs=nil
    end
    endCinema(s)
    s.lift=nil
end
local function touringRig(s,show)
    if show and s.options.rig~=false then
        if not s.tourRig then
            s.tourRig={left=rig(s.rigView or s.view,-1,s.low),right=rig(s.rigView or s.view,1,s.low)}
        end
    elseif s.tourRig then
        s.tourRig.left:Destroy()
        s.tourRig.right:Destroy()
        s.tourRig=nil
    end
end
local function preview(s,index,tour)
    clearLift(s)
    s.touring=tour
    touringRig(s,tour)
    s.phase=tour and 0 or .5
    s.tourAt=s.clock
    s.captions.Tour.Text=tour and "Pause" or "Tour"
    s.captions.Motion.Text=s.reduced and "Still" or "Motion"
    s.captions.Lift.Text="Dive"
    if s.zone~=index then change(s,index,s.zone~=nil) end
    labels(s,index,zones[index].meters,(index-1)/(#zones-1))
end
local function beginLift(s,depth)
    local i=Dive.ZoneAt(depth)
    local opts=s.options
    local lift={target=depth,index=i,age=0,rand=Random.new(4242),
        seconds=math.clamp(opts.seconds or 1.75,.12,15),
        hold=math.clamp(opts.hold or .70,0,8)}
    lift.brief=s.reduced or lift.seconds<.6
    -- A short shot shows only a few discrete landmarks. Between them a foam cut
    -- skips the omitted bands. The counter never reads one zone over another.
    local budget=clamp(math.floor(lift.seconds/(s.low and .82 or .55)),2,s.low and 6 or 12)
    lift.count=lift.brief and 1 or math.min(i,budget)
    lift.lastGate=.66
    lift.band=lift.count>1 and lift.seconds*lift.lastGate/(lift.count-1) or lift.seconds
    s.phase=lift.brief and .5 or 0
    s.lift=lift
    touringRig(s,false)
    s.touring=false
    if s.captions.Lift then
        s.captions.Tour.Text="Tour"
        s.captions.Lift.Text="Stop"
    end
    if opts.rig~=false then
        lift.left=rig(s.rigView or s.view,-1,s.low)
        lift.right=rig(s.rigView or s.view,1,s.low)
        -- phase 9: the confirmed food on the chain (optional: any error leaves the bare rig)
        local ok,food=pcall(makeFood,s)
        if ok then lift.food=food end
    end
    -- phase 10: the journey down (one world, a travelling lens) wherever it can be played
    local ok,travel=pcall(beginTravel,s,lift)
    if ok and travel then
        lift.travel=travel
        if s.ghostModel then s.ghostModel:Destroy() s.ghostModel=nil end
        if s.ghost then s.ghost.Visible=false end
        if s.model then s.model:Destroy() s.model=nil end
        s.plate.Visible=false
        s.movers={}
        s.rays.Visible=true
        change(s,travel.bands[1],false,true)
        travelStep(s,lift)
    else
        change(s,lift.brief and i or 1,false)
    end
    labels(s,s.zone,zones[s.zone].meters,0)
end
-- THE BITE (phase 10). The plan of one catch: the path of the creature's MOUTH in the cage's own
-- space (+X right, +Y up, +Z toward the lens; the food hangs at the origin) and its time curve.
--   A      the bite lands exactly A seconds into the scene
--   touch  how far from the food's middle the nose meets the bait (the basket is wider than a lure)
--   calm   reduced motion: it waits at the food, then glides to the middle of the cage
local function planCatch(capture,A,touch,calm)
    local tier,g,BL=capture.tier,capture.grow,capture.len
    local dir=capture.dir                     -- +1: it strikes toward +X (it comes in from the left)
    -- a big body swings wider round the cage (never behind the lens)
    local kx,ky=1+.55*(g-1),1+.3*(g-1)
    local fr=capture.restDir
    local R=noseFrame(V(0,0,0),fr)*capture.mouth   -- where the mouth is when the creature rests in the cage
    -- the line of the strike runs straight through the food to that point: after the bite the
    -- creature only has to brake, never to turn (it comes from a little behind the food, its face
    -- already toward the lens)
    local a=R.Magnitude>.05 and R.Unit or fr
    local D0=1.9+.5*BL                        -- where it stops and looks at the food
    local N=-a*D0
    local M=-a*(D0+2.2*kx)
    local nodes={}
    local function P(x,y,z) nodes[#nodes+1]={p=V(-dir*x*kx,y*ky,math.min(z*ky,8.5))} end
    local plan={A=A,a=a,calm=calm,events={},keys={},wagPivot=.32*BL}
    local keys=plan.keys
    local function key(t,along,v) keys[#keys+1]={t,along,v} end
    if calm then
        nodes[1]={p=M,t=a}
        nodes[2]={p=N,t=a}
        nodes[3]={p=V(0,0,0),t=a}
        nodes[4]={p=R,t=fr}
        local path=buildPath(nodes)
        plan.path=path
        plan.sN,plan.sF,plan.sR=path.marks[2],path.marks[3],path.marks[4]
        local wait=plan.sF-(touch+.25)
        key(0,wait,0)
        key(math.max(A,.01),wait,0)
        key(math.max(A,.01)+.62,plan.sR,0)
        plan.tC0,plan.tH,plan.tS,plan.coil=0,0,A,0
        plan.tEnd=A+.62
        plan.events[1]={A,"bite"}
        return plan
    end
    -- how much of the encounter fits: the short version, the plain one, a shadow pass first, two passes
    local rich=A<1.5 and 0 or 1
    if A>=3.4 and tier>=3 then rich=2 end
    local twice=tier>=6 and A>=5.6   -- a Secret passes twice, and hangs still before it moves in
    local hides={}                   -- { node, node }: stretches deep in the murk that are never seen
    if twice then
        -- a shadow crosses far behind the food and is gone; it comes back the other way, closer,
        -- right behind the cage, and is gone again; then it comes for the food
        P(13.5,3.6,-20) P(6.5,2.6,-13.5) P(-1,2,-11.5) P(-8.5,2.2,-14) P(-13.5,2.8,-20)
        local h0=#nodes
        P(-16.5,3,-22.6) P(-15,3.1,-24.4) P(-13,2.8,-21)
        hides[1]={h0,#nodes}
        P(-7,1.6,-11.5) P(0,.9,-7.8) P(7.5,1.2,-10) P(12.6,2.2,-17) P(14.5,2.8,-21)
        h0=#nodes
        P(17,3,-23.4) P(15.6,3.2,-25) P(13.4,2.9,-21.4)
        hides[2]={h0,#nodes}
        P(12.2,1.7,-12.5) P(10.6,.8,-7.4)
    elseif rich==2 then
        -- a shadow crosses behind the food and is gone into the murk; it turns there, unseen,
        -- and comes back from the other side
        P(-13.5,3.4,-19.6) P(-6,2,-12.2) P(1,1.3,-9.6) P(8,1.7,-13) P(13,2.6,-19.6)
        local h0=#nodes
        P(16,3,-22.4) P(14.6,3.2,-24.4) P(12.6,2.9,-21)
        hides[1]={h0,#nodes}
        P(12.2,1.7,-12.5) P(10.6,.8,-7.4)
    elseif rich==1 then
        P(14,2.8,-19.8) P(12.2,1.7,-12.5) P(10.6,.8,-7.4)
    else
        P(12.4,2.3,-16.5) P(10.4,.9,-8.4)
    end
    local iM=#nodes+1
    nodes[iM]={p=M,t=a}
    nodes[iM+1]={p=N,t=a}
    nodes[iM+2]={p=V(0,0,0),t=a}
    nodes[iM+3]={p=R,t=fr}
    nodes[iM+4]={p=R+fr*(.1*BL+.25),t=fr}     -- it runs on a little, then eases back
    local path=buildPath(nodes)
    plan.path=path
    local mk=path.marks
    local sN,sF,sR,sO=mk[iM+1],mk[iM+2],mk[iM+3],mk[iM+4]
    plan.sN,plan.sF,plan.sR=sN,sF,sR
    -- the beats, in seconds; whatever is left is the way in
    local strike=math.min(.2+.02*tier,.3*A)
    local left=A-strike
    local creep,nudge,hold,back,feint,coil,still=0,0,0,0,0,0,0
    if rich==0 then
        back=.36*left
    elseif twice then
        creep,nudge,hold,back,feint,coil,still=.5,.4,.1,.45,.45,.2,.5
    else
        creep=clamp(.22*left,.34,.65)
        back=clamp(.19*left,.36,.55)
        hold=.1
        if left>=2.4 then nudge=.42 end
        if tier>=4 and left>=4.2 then feint=.48 end
        coil=tier>=5 and .3 or tier>=3 and .16 or 0
    end
    local cruise=A-strike-creep-nudge-hold-back-feint-coil-still
    local dT=touch+.1                          -- the nose at the bait
    local dB=clamp(1.3+.42*BL,2.2,D0+1.4)      -- backed off, coiled
    local dS=dB                                -- where the strike starts from
    local tS=A-strike
    if rich==0 then
        local sC=sF-(dB+1.1)
        key(0,0,1.4*sC/cruise)
        key(cruise,sC,1.6*1.1/back)
        key(tS,sF-dB,0)
        plan.tC0,plan.tH=cruise,cruise
    else
        local vN=1.4*(D0-dT)/creep             -- the speed it arrives in front of the food with
        if #hides>0 then
            -- each pass at a steady pace, each unseen turn in no time, then in to the food
            local tHid=math.max(.1,.06*cruise)
            local open=cruise-#hides*tHid
            local from,total,spans=0,0,{}
            for j=1,#hides+1 do
                local to=j<=#hides and mk[hides[j][1]] or sN
                local w=(to-from)*(j>#hides and 1.3 or 1)   -- (the last stretch, where it brakes, gets more time)
                spans[j]={from,to,w}
                total+=w
                from=j<=#hides and mk[hides[j][2]] or to
            end
            local t=0
            for j,sp in ipairs(spans) do
                local dur=open*sp[3]/total
                local pace=(sp[2]-sp[1])/dur
                if j==1 then key(0,0,pace) else keys[#keys][3]=(j==#spans and 1.5 or 1.15)*pace end
                t+=dur
                if j<#spans then
                    key(t,sp[2],1.25*pace)
                    t+=tHid
                    key(t,spans[j+1][1],0)
                elseif still>0 then
                    key(t,sN-.35,.9)
                else
                    key(t,sN,vN)
                end
            end
        elseif still>0 then
            key(0,0,1.25*sN/cruise)
            key(cruise,sN-.35,.9)
        else
            key(0,0,1.5*sN/cruise)
            key(cruise,sN,vN)
        end
        if still>0 then
            -- a Secret hangs in front of the food for a heartbeat before it moves again
            vN=math.min(vN,2.2)
            key(cruise+still,sN,vN)
            plan.tStill=cruise
        end
        local t=cruise+still
        plan.tC0=t
        t+=creep
        key(t,sF-dT,0)
        plan.events[#plan.events+1]={t-.05,"touch",1}
        if nudge>0 then
            -- it noses the bait: back a little, a push that sets the basket swinging, back again
            key(t+.38*nudge,sF-(dT+.6),0)
            key(t+.7*nudge,sF-(dT-.3),0)
            plan.events[#plan.events+1]={t+.62*nudge,"nudge",1}
            t+=nudge
            key(t,sF-(dT+.12),0)
        end
        t+=hold
        key(t,sF-(dT+.16),0)
        plan.tH=t
        t+=back
        key(t,sF-dB,0)
        if feint>0 then
            -- a false strike that stops short
            key(t+.3*feint,sF-math.max(dT+.55,.42*dB),0)
            plan.events[#plan.events+1]={t+.28*feint,"feint",1}
            t+=feint
            dS=dB+.3
            key(t,sF-dS,0)
        end
        if coil>0 then
            dS=dS+.25
            key(tS,sF-dS,0)
        end
    end
    plan.tS=tS
    plan.coil=(rich==0 and .07 or .1+.02*tier)
    -- the strike: slow off the mark, fastest at the bait; then it carries on into the cage
    local vS=2.5*dS/strike
    key(A,sF,vS)
    local tf=clamp(2.3*(sO-sF)/vS,.1,.3)
    key(A+tf,sO,0)
    key(A+tf+.36,sR,0)
    plan.tEnd=A+tf+.36
    plan.events[#plan.events+1]={A,"bite"}
    return plan
end
-- the plain lure of a bare chain: lowered in on its line, it settles with a little overshoot;
-- its ball is eaten at the mouth and the hoop and the line are whipped up with the chain
local function lureStep(s,lift,capture,boxCF,dt)
    local lure=capture.lure
    lure.pos,lure.vel=springStep(lure.pos,lure.vel,V(0,s.reduced and 0 or .12*sin(s.clock*1.7),0),8.5,.78,dt)
    local pos=lure.pos
    if capture.lureTaken then
        local e=lift.age-capture.lureTaken
        if e>=.44 then
            capture.bait:Destroy()
            capture.bait,capture.lure=nil,nil
            return
        end
        local eat=smooth(e/(s.reduced and .25 or .08))
        if lure.ball then
            if eat>=1 then
                for _,p in ipairs(lure.ball) do p:Destroy() end
                lure.ball=nil
            else
                lure.ball[1].Size=V(1.15,1.15,1.15)*(1-eat)
                lure.ball[2].Size=V(.4,.4,.4)*(1-eat)
            end
        end
        local fade=smooth((e-.03)/(s.reduced and .38 or .3))
        lure.rest[1].Transparency=.35+.65*fade
        lure.rest[2].Transparency=.25+.75*fade
        if not s.reduced then pos=pos+V(0,95*e*e,0) end
    else
        lift.foodAt=pos
        if s.reduced and lure.age<.5 then
            -- (calm) no drop: the lure fades in where it hangs
            lure.age+=dt
            local a=smooth(lure.age/.4)
            lure.ball[1].Transparency=1-a
            lure.ball[2].Transparency=1-a
            lure.rest[1].Transparency=1-.65*a
            lure.rest[2].Transparency=1-.75*a
        end
    end
    capture.bait:PivotTo(boxCF*CF(pos)*rot(0,s.reduced and 0 or s.clock*1.4,0))
end
-- bubbles on the overlay (a ViewportFrame draws no particles): a puff where the nose pushes the
-- bait, a burst at the bite. Pooled per lift; they brake in the water and rise.
local function puff(s,lift,cam,world,count,power,dir)
    if s.reduced then return end
    local list=lift.puffs
    if not list then
        list={next=1}
        lift.puffs=list
        for j=1,(s.low and 10 or 20) do
            local b=frame(s.base,"Burst",9,white,.14)
            b.AnchorPoint=center
            b.Visible=false
            round(b,.5,0)
            local edge=outline(b,1.2,"D8FBFF")
            list[j]={b,-9,0,0,0,0,1,1,edge}
        end
    end
    local sx,sy,pps=project(s,cam,world)
    local r=lift.rand
    for _=1,math.min(count,#list) do
        local d=list[list.next]
        list.next=list.next%#list+1
        local ang=r:NextNumber(0,2*pi)
        local sp=r:NextNumber(.3,1)*power*pps
        d[2]=lift.age
        d[3],d[4]=sx,sy
        d[5],d[6]=cos(ang)*sp+dir.X*power*pps*.7,sin(ang)*sp*.8-dir.Y*power*pps*.7
        d[7]=r:NextNumber(.5,.95)
        d[8]=r:NextNumber(.16,.44)*pps*(.75+.05*power)
    end
end
local function puffStep(s,lift)
    local list=lift.puffs
    if not list then return end
    local rise=.16*s.height
    for _,d in ipairs(list) do
        local e=lift.age-d[2]
        local u=e/d[7]
        local f=d[1]
        if u>=0 and u<1 then
            local k=(1-math.exp(-4.5*e))/4.5
            local size=d[8]*(.55+.7*u)
            f.Position=px(d[3]+d[5]*k,d[4]+d[6]*k-rise*e*(.35+e))
            f.Size=px(size,size)
            f.BackgroundTransparency=.82+.18*u
            d[9].Transparency=.15+.85*u*u
            f.Visible=true
        elseif f.Visible then
            f.Visible=false
        end
    end
end
-- phase 7: the moment the catch is shown. The flash, the shake and the blast grow with the tier.
local function revealBeat(s,capture)
    local tier=capture.tier
    s.flashAmp,s.flashDur,s.flashHard,s.flashRise=flashAmp[tier],flashDur[tier],tier>=5,.045
    -- phase 10: the bite flashes in the tier's colour (a pale wash of it for the plain tiers)
    if s.reveal then s.reveal.BackgroundColor3=white:Lerp(tierColor(tier),tier>=3 and .42 or .3) end
    s.revealAt=s.real
    if tier>=5 then
        s.shakeAt,s.shakeAmp=s.clock,tier>=6 and .55 or .32
        s.blastAt,s.blastAmp=s.clock,tier>=6 and .2 or .09
    elseif capture.grow>=1.5 then
        s.shakeAt,s.shakeAmp=s.clock,.16   -- a giant lands heavy whatever its tier
    end
end
-- the mutation is put on when the creature is shown (never on the silhouette)
local function dress(s,capture)
    local F=factory()
    if capture.fish and capture.mutation and F and type(F.applyVariant)=="function" then
        local ok,worn=pcall(F.applyVariant,capture.fish,capture.mutation,{viewport=true})
        capture.worn=ok and worn==true
    end
end
local function wear(s,capture,since)
    local F=factory()
    if F and type(F.stepVariant)=="function" then
        pcall(F.stepVariant,capture.fish,s.clock,smooth((since-(capture.shownAt or since))/.45))
    end
end
-- two glints where the eyes are, pulled toward the lens so the body never hides them
local function eyeGlints(s,capture,left,boxCF)
    local list=capture.glints
    if not list then return end
    local g=math.max(bump(left,.95,.24),bump(left,.4,.2))
    local pivot=boxCF*capture.noseCF
    local lens=(s.camR or s.camera.CFrame).Position   -- (the rig's own lens)
    for j,p in ipairs(list) do
        -- (they ride on the eyes even while unseen: when they light up they are already there)
        local at=(pivot*capture.eyes[j]).Position
        p.CFrame=CF(at+(lens-at).Unit*capture.eyes.out)
        if g<=.02 then
            p.Transparency=1
        else
            local d=capture.eyeSize*(.55+.45*g)
            p.Size=V(d,d,d)
            p.Transparency=1-g
        end
    end
end
-- the overlay of the catch scene, made once per catch (nothing for a plain Common / Uncommon)
local function buildCinema(s,capture)
    local tier,mutation=capture.tier,capture.mutation
    local base=s.base
    local col=tierColor(tier)
    local c={all={},vignette={},rays={},rings={},bits={},stars={},prism=0,color=col,lite=not capture.mystery}
    local function keep(f) table.insert(c.all,f) return f end
    c.rim=tier>=3 and col or mutation=="Gilded" and hex("FFD24A") or mutation=="Celestial" and hex("B9F3FF") or nil
    if not c.lite then
        if tier>=4 then
            -- four soft dark edges: the room dims round the cage
            for j=1,4 do
                local f=keep(frame(base,"Vignette",5,hex("020614"),0))
                create("UIGradient",f,{Rotation=(j-1)*90,Transparency=NumberSequence.new({
                    NumberSequenceKeypoint.new(0,0),NumberSequenceKeypoint.new(.42,1),NumberSequenceKeypoint.new(1,1)})})
                c.vignette[j]=f
            end
        end
        if tier>=6 then c.dark=keep(frame(base,"Darken",5,hex("01030D"),0)) end
        if tier>=5 then
            c.bars={}
            for j=1,2 do
                local f=keep(frame(base,"Letterbox",30,Color3.new(0,0,0),1))
                f.AnchorPoint=Vector2.new(0,j-1)
                f.Position=uv(0,j-1)
                f.Size=uv(1,0)
                c.bars[j]=f
            end
            c.tint=keep(frame(base,"TierFlash",7,col,0))
        end
    end
    -- rays: a burst from Legendary up, soft shafts of the tier's colour from Rare up
    local n=c.lite and (tier>=3 and 5 or 0) or tier>=6 and 22 or tier>=5 and 14 or tier>=3 and 5 or 0
    for j=1,n do
        local f=keep(frame(base,"Ray",8,(n>5 and j%2==0) and white or col:Lerp(white,n>5 and 0 or .3),0))
        f.AnchorPoint=center
        create("UIGradient",f,{Rotation=-90,Transparency=NumberSequence.new({
            NumberSequenceKeypoint.new(0,.1),NumberSequenceKeypoint.new(.55,.6),NumberSequenceKeypoint.new(1,1)})})
        c.rays[j]=f
    end
    -- rings: the Prismatic rainbow first, then the tier's shock rings
    if not c.lite then
        c.prism=mutation=="Prismatic" and 6 or 0
        local shock=tier>=6 and 3 or tier>=4 and 2 or 0
        for j=1,c.prism+shock do
            local f=keep(frame(base,"Ring",9,white,0))
            f.AnchorPoint=center
            round(f,.5,0)
            local tone=j<=c.prism and Color3.fromHSV((j-1)/6,.75,1) or ((j-c.prism)%2==1 and col or white)
            c.rings[j]={f,create("UIStroke",f,{Thickness=3,Color=tone,Transparency=1})}
        end
    end
    if mutation=="Gilded" and not s.reduced then
        local r=Random.new(41)
        for j=1,34 do
            local f=keep(frame(base,"Fleck",10,j%3==0 and hex("FFF4BE") or hex("FFD24A"),0))
            f.AnchorPoint=center
            c.bits[j]={f,r:NextNumber(-1,1),r:NextNumber(),r:NextNumber(-260,260)}
        end
    elseif mutation=="Celestial" then
        local f=keep(frame(base,"StarColumn",7,hex("B9F3FF"),0))
        f.AnchorPoint=Vector2.new(.5,1)
        create("UIGradient",f,{Transparency=NumberSequence.new({
            NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.5,.2),NumberSequenceKeypoint.new(1,1)})})
        c.column=f
        local r=Random.new(77)
        for j=1,14 do
            local d=keep(frame(base,"Star",10,white,0))
            d.AnchorPoint=center
            d.Rotation=45
            c.stars[j]={d,r:NextNumber(-1,1),r:NextNumber(),r:NextNumber(.6,1.4)}
        end
    end
    return c
end
-- the catch scene, every frame. dist / yC: where the cage is in front of the lens (studs).
local function cinema(s,capture,since,approach,dist,yC)
    local tier,mutation=capture.tier,capture.mutation
    s.tscale=nil
    if not capture.fish or (tier<3 and not mutation) then return end
    local c=s.cinema
    if not c then
        c=buildCinema(s,capture)
        s.cinema=c
    end
    local lite=c.lite or s.reduced
    local w,h=s.width,s.height
    local vf=s.view.Size.Y.Scale
    local half=math.tan(math.rad(s.camera.FieldOfView*.5))
    local cx,cy=.5,.5-(yC/dist)/(2*half)*vf
    local cage=6.9*capture.cageK*h*vf*.5/(dist*half)   -- the cage's width on screen, pixels
    local col=c.color
    local shown=capture.shownAt and since-capture.shownAt or nil
    s.blastX,s.blastY=cx,cy

    -- before the bite: the room goes quiet (no colour yet: nothing gives the catch away)
    local dim=smooth(since/1.2)
    local relax=shown and 1-.45*smooth(shown/.8) or 1
    local beat=0
    if not lite and not shown then
        local ts=1
        if tier>=6 and approach>3 then
            -- a heartbeat of silence: every drifting thing stops, then a thump
            local x=since-(capture.stillAt or .46*approach)   -- (phase 10) when the creature itself hangs still
            if x>=0 and x<.5 then ts=1-smooth(x/.08)*(1-smooth((x-.42)/.08)) end
            beat=bump(x,.5,.2)
        end
        if tier>=5 then
            -- slow motion as it closes on the bait
            local x=since-(approach-.6)
            if x>=0 then ts=math.min(ts,1-.72*smooth(x/.15)) end
        end
        s.tscale=ts
    end
    for _,f in ipairs(c.vignette) do
        f.BackgroundTransparency=1-clamp((vignetteAmt[tier]*dim+.14*beat)*relax,0,1)
    end
    if c.dark then c.dark.BackgroundTransparency=1-.4*dim*(shown and 1-smooth(shown/.25) or 1) end
    if c.bars then
        local a=smooth(since/.5)
        for _,f in ipairs(c.bars) do f.Size=uv(1,.085*a) end
    end
    if not shown then return end

    -- from the bite on: the tier's colour (and the mutation's)
    if c.rim and s.baseLight then
        local rim=smooth(shown/.3)*(1-.45*smooth((shown-1)/1.2))
        s.view.LightColor=s.baseLight:Lerp(c.rim,.6*rim)
        s.view.Ambient=s.baseAmbient:Lerp(c.rim,.25*rim)
    end
    if c.tint then c.tint.BackgroundTransparency=lite and 1 or 1-.42*(1-smooth(shown/.8)) end
    local rays=c.rays
    local n=#rays
    local burst=(not lite and tier>=5) and (tier>=6 and 1.2 or .95) or 0
    local diag=math.sqrt(w*w+h*h)
    for j=1,n do
        local f=rays[j]
        local ang,len,wid,alpha=0,0,0,0
        local inner=cage*.34   -- the rays start outside the catch: it is never covered
        if shown<burst then
            inner=cage*.62
            -- the burst: out from the cage, over the whole screen for a Secret
            local k=shown/burst
            ang=(j/n)*360+18*shown+(j%2)*7
            len=diag*(tier>=6 and .78 or .46)*(.6+.4*((j*7)%5)/4)*(1-(1-math.min(1,k/.3))^3)
            wid=h*(tier>=6 and .034 or .02)*(1-.6*k)
            alpha=.8*(1-smooth((k-.2)/.7))
        elseif j<=5 then
            -- then soft shafts of the tier's colour stay on the cage
            ang=(j-3)*13+2.5*sin(s.clock*.5+j)
            len=h*.95
            wid=h*(j%2==0 and .09 or .045)
            alpha=(.3+.06*sin(s.clock*.9+j*2))*smooth((shown-burst)/.45)
        end
        if alpha<=.004 or len<1 then
            f.BackgroundTransparency=1
        else
            local a=math.rad(ang)
            f.Rotation=ang
            f.Size=px(wid,len)
            f.Position=u2(cx,sin(a)*(inner+len*.5),cy,-cos(a)*(inner+len*.5))
            f.BackgroundTransparency=1-alpha
        end
    end
    for j,r in ipairs(c.rings) do
        local f,stroke=r[1],r[2]
        local prism=j<=c.prism
        local t=prism and (shown-.05*j)/.9 or (shown-.09*(j-c.prism-1))/.75
        if t<=0 or t>=1 then
            stroke.Transparency=1
        else
            local e=1-(1-t)^3
            local d=prism and cage*(.6+2.6*e+.12*j) or cage*(.7+(2.2+.9*(j-c.prism))*e*(tier>=6 and 1.5 or 1))
            f.Position=uv(cx,cy)
            f.Size=px(d,d)
            stroke.Thickness=math.max(1,h*.012*(1-.7*t))
            stroke.Transparency=t*t
        end
    end
    for j,b in ipairs(c.bits) do
        -- gold flecks: tossed up out of the cage, then they rain down
        local f=b[1]
        local t=shown-.02*(j%9)
        if t<=0 or t>=1.7 then
            f.BackgroundTransparency=1
        else
            local d=h*(.009+.007*b[3])
            f.Position=u2(cx,b[2]*.34*h*t*(1-.25*t),cy,-cage*.2-(.42+.3*b[3])*h*t+.62*h*t*t)
            f.Size=px(d,d)
            f.Rotation=b[4]*t
            f.BackgroundTransparency=t>1.2 and (t-1.2)/.5 or 0
        end
    end
    if c.column then
        -- a column of starlight over the cage, stars rising in it
        local a=smooth(shown/.3)*(1-.6*smooth((shown-1)/.9))
        c.column.Position=u2(cx,0,cy,-cage*.3)   -- it stands on the cage: the catch stays clear
        c.column.Size=px(cage*.95,math.max(4,cy*h-cage*.3+4))
        c.column.BackgroundTransparency=1-.5*a
        for j,st in ipairs(c.stars) do
            local frac=(st[3]+shown*.32*st[4])%1
            local d=h*.008*st[4]*(1+.5*sin(s.clock*6+j))
            st[1].Position=u2(cx,st[2]*cage*.4,cy*(1-frac),-cage*.3)
            st[1].Size=px(d,d)
            st[1].BackgroundTransparency=1-a*math.min(1,frac*6,(1-frac)*4)
        end
    end
end
-- a beat of the plan: the nose at the bait, a nudge, a feint, the bite
local function catchEvent(s,lift,capture,ev,boxCF,cam)
    local plan=capture.plan
    local kind=ev[2]
    local a=plan.a
    if kind=="bite" then
        capture.lureTaken=capture.lureTaken or lift.age
        if plan.calm then
            takeFood(lift,0)
            return
        end
        -- the food goes into the mouth; the cage and the weights jolt; bubbles; the flash
        takeFood(lift,1)
        local tier=capture.tier
        lift.joltV=(lift.joltV or V(0,0,0))+a*math.min(11,(4.5+1.1*tier)*(.8+.2*capture.grow))+V(0,-3,0)
        puff(s,lift,cam,boxCF*(capture.mouthAt or V(0,0,0)),20,5+.6*tier,a)
        revealBeat(s,capture)
        return
    end
    local shove=kind=="nudge" and 2.6 or kind=="feint" and .9 or 1.1
    local food=lift.food
    if food and food.cage.Kick then food.cage:Kick(V(a.X,0,a.Z)*shove) end
    if capture.lure then capture.lure.vel+=V(a.X,.2,a.Z)*(shove*1.6) end
    if kind~="touch" then
        puff(s,lift,cam,boxCF*(capture.mouthAt or V(0,0,0)),kind=="nudge" and 3 or 4,1.5,a)
    end
    if kind=="nudge" then lift.joltV=(lift.joltV or V(0,0,0))+a*.7 end
end
-- the creature, every frame of the catch scene. c: seconds since the scene began; A: the bite.
local function creatureStep(s,lift,capture,boxCF,cam,c,A,dt)
    local fish=capture.fish
    local calm=s.reduced
    if not capture.mystery then
        -- a quick lift: it fades in where it will rest, inside the closing cage
        local bob=calm and 0 or .12*sin(s.clock*2.2)*smooth((c-.3)/.8)
        local nose=noseFrame(V(0,bob,0),capture.restDir)
        fish:PivotTo(boxCF*nose*capture.rest0)
        capture.noseCF=nose
        setAlpha(capture,smooth(c/.2))
        return
    end
    local plan=capture.plan
    if not plan then
        plan=planCatch(capture,A,lift.food and 1.18 or .75,calm)
        capture.plan=plan
        capture.evi=1
        capture.stillAt=plan.tStill
        capture.swim={roll=0,rollV=0,phase=0,amp=0}
    end
    local st=capture.swim
    local along,vel=trackAt(plan.keys,c)
    local m,f=pathPoint(plan.path,along)
    -- the food sways on its line: the mouth goes for where it really is
    local foodAt=lift.foodAt
    if foodAt and foodAt.Magnitude>1.5 then foodAt=foodAt.Unit*1.5 end   -- (a sway, never a chase)
    if foodAt and along>plan.sN then
        local w=smooth((along-plan.sN)/(plan.sF-plan.sN))
        if c>plan.A then w=w*(1-smooth((c-plan.A)/.3)) end
        m=m+foodAt*w
    end
    if not calm then
        -- it lifts its nose as it coils; little curious looks while it noses the food
        local pitch
        if c<plan.tS then
            pitch=plan.coil*smooth((c-plan.tH)/math.max(.05,plan.tS-plan.tH))
        else
            pitch=plan.coil*(1-smooth((c-plan.tS)/math.max(.02,.55*(plan.A-plan.tS))))
        end
        local look=0
        local ws=smooth((c-plan.tC0)/.3)*(1-smooth((c-(plan.tH-.1))/.3))
        if ws>0 then look=.075*ws*sin((c-plan.tC0)*7.4) end
        if pitch~=0 or look~=0 then
            local cy,sy=cos(look),sin(look)
            local fx,fz=f.X*cy+f.Z*sy,-f.X*sy+f.Z*cy
            local flat=math.sqrt(fx*fx+fz*fz)
            if flat>1e-3 then
                local ang=math.atan2(f.Y,flat)+pitch
                f=V(fx/flat*cos(ang),sin(ang),fz/flat*cos(ang))
            end
        end
        if dt>0 then
            -- it banks into its turns (only while it travels); the tail beats with its speed.
            -- Both are integrated, so neither can jump.
            local turn=0
            local p=st.head
            if p then turn=clamp((p.X*f.Z-p.Z*f.X)/dt,-6,6)*clamp(math.abs(vel)/7,0,1) end
            st.roll,st.rollV=springStep(st.roll,st.rollV,clamp(turn*.14,-.42,.42),9,.8,dt)
            local sp=math.min(math.abs(vel),16)
            st.phase+=dt*(5+.7*sp)
            st.amp+=((.025+.004*sp)-st.amp)*(1-math.exp(-dt*8))
        end
        st.head=f
    end
    -- at rest in the closed cage: a slow breath
    local bob=(calm or c<plan.tEnd) and 0 or .12*sin(s.clock*2.2)*smooth((c-plan.tEnd)/.8)
    local head=noseFrame(m+V(0,bob,0),f)
    local nose
    if calm then
        nose=head*capture.mouthInv
    else
        -- the tail swings about a point behind the head, and least when the mouth is at the bait
        local steady=1-.7*smooth(1-math.abs(plan.sF-along)/1.6)
        local wp=plan.wagPivot
        nose=head*rot(st.roll,0,0)*CF(-wp,0,0)*rot(0,st.amp*sin(st.phase)*steady,0)*CF(wp,0,0)*capture.mouthInv
    end
    fish:PivotTo(boxCF*nose*capture.rest0)
    if capture.motion then pcall(function() capture.motion:step(c) end) end
    capture.noseCF=nose
    capture.mouthAt=m
    lift.mouthWorld=boxCF*m
    local mx,my=project(s,cam,lift.mouthWorld)
    lift.mouthPx=Vector2.new(mx,my)
    -- the catch is shown under the peak of the flash (calm: under a soft dip), never before the bite
    if capture.skins and c>=plan.A+(calm and .14 or .045) then
        restoreSkins(capture)
        capture.shownAt=c
        dress(s,capture)
    end
    local alpha=1
    if capture.skins then
        -- a silhouette out of the dark: the murk behind the cage hides it
        alpha=calm and smooth(c/.5) or smooth(c/.25)*smooth((nose.Position.Z+19.5)/8)
    end
    if calm then alpha=alpha*(1-.6*bump(c,plan.A+.14,.2)) end
    setAlpha(capture,alpha)
    local ev=plan.events
    while capture.evi<=#ev and c>=ev[capture.evi][1] do
        local e=ev[capture.evi]
        capture.evi+=1
        catchEvent(s,lift,capture,e,boxCF,cam)
    end
    if capture.glints then
        if c>=plan.A then
            for _,g in ipairs(capture.glints) do g:Destroy() end
            capture.glints=nil
        else
            eyeGlints(s,capture,plan.A-c,boxCF)
        end
    end
end
local function moveRig(s,cam,progress)
    local lift=s.lift or s.tourRig
    if not lift.left then return end
    local dt=s.dt or 0
    local reach=math.min(5.5,s.aspect*3.17)
    local t=s.touring and 0 or s.reduced and 1 or smooth((progress-.59)/.41)
    local x=reach+(3.5-reach)*t
    local y=-2.15+t*4.35
    local rigX=0
    local feel=lift.travel and lift.travel.feel
    if feel then
        -- (phase 10) swimming down: the weights lead the lens at speed and come back as it brakes
        feel.lead,feel.leadV=springStep(feel.lead,feel.leadV,-1.5*feel.rush*(tonumber(Dive.Travel.lag) or 1),5.5,.55,dt)
        y=y+feel.lead*(1-smooth((progress-.8)/.2))   -- (back in their place when the chain stops)
        rigX=feel.rigX
    end
    lift.rigX=rigX
    -- once the weights have stopped, the shot pushes in on the open cage for the catch
    local since=(lift.age or 0)-(lift.seconds or 0)
    local approach=s.touring and 0 or clamp(tonumber(s.options.approach) or 0,0,7)
    local landed=not s.touring and lift.age~=nil and lift.age>=lift.seconds
    -- the capture: the cage, and the catch once it is known. c: the clock of the catch scene.
    local capture,c=nil,nil
    if landed then
        capture=lift.capture
        if not capture then
            capture=createCapture(s,lift.index,approach)
            lift.capture=capture
        elseif capture.waiting and s.options.creatureId~=nil then
            -- the result landed after the chain: the encounter starts now
            capture.waiting=false
            capture.approach=approach
            bindFish(s,capture)
        end
        if not capture.at and not capture.waiting then
            capture.at=since
            if capture.fish and not capture.mystery then
                -- no mystery (a quick lift): the catch is shown at once and nothing is left to take
                capture.shownAt=0
                dress(s,capture)
                takeFood(lift,.6)
            end
        end
        if capture.at then c=since-capture.at end
    end
    local A=capture and capture.approach or approach
    -- phase 7: a rarer catch gets a slightly longer, deeper push-in; a big one keeps the lens back
    local tier,grow=catchScale(s.options)
    if capture then tier,grow=capture.tier,capture.grow end
    local push=0
    if not s.touring and not s.reduced and approach>0 and since>0 then
        lift.pushTime=lift.pushTime or math.min(1.1,approach*.4)*(1+.12*math.max(0,tier-2))
        push=smooth(since/lift.pushTime)
    end
    local extra=pushExtra[tier]-2.4*clamp((grow-1.3)/1.8,0,1)
    lift.extra=lift.extra and lift.extra+(extra-lift.extra)*(1-math.exp(-dt*5)) or extra
    local near=(7.5+lift.extra)*push
    local K,jolt=1,nil
    if capture then
        if c and capture.shownAt and tier>=5 and capture.mystery and not s.reduced then
            near=near+.9*smooth((c-capture.shownAt)/1.4)   -- the long hold creeps in
        end
        -- the cage stands a little wide while the catch comes in and snaps shut on the bite
        -- (a bigger cage for a bigger catch: the weights make room, they sit on its corners)
        local bitten=c~=nil and c>=A
        local lively=capture.stage and not s.reduced
        local goal=capture.cageK*((lively and not bitten) and 1.14 or 1)
        if lively and bitten then
            capture.kNow,capture.kVel=springStep(capture.kNow,capture.kVel,goal,24,.45,dt)
        else
            capture.kNow,capture.kVel=springStep(capture.kNow,capture.kVel,goal,7.5,.85,dt)
        end
        K=capture.kNow
        if lift.joltV then
            lift.jolt,lift.joltV=springStep(lift.jolt or V(0,0,0),lift.joltV,V(0,0,0),21,.3,dt)
            jolt=lift.jolt
        end
    end
    local grown=3.45*(K-1)
    local jx,jy,jz=0,0,0
    if jolt then jx,jy,jz=jolt.X,jolt.Y,jolt.Z end
    for sign=-1,1,2 do
        local weight=sign==1 and lift.right or lift.left
        local drift=s.reduced and 0 or .16*(1-t)*sin(2.9*s.clock+sign*.65)
        weight:PivotTo(cam*CF(sign*(x+grown)+drift+jx+rigX,y+drift*.72+.35*push+grown+jy,-28.25+near+grown+jz)
            *rot(0,0,sign*(1-t)*.112+jx*.05))
    end
    if not landed then
        if lift.food and not pcall(foodStep,s,lift,cam,y,near,push,since,nil,progress) then dropFood(lift) end
        return
    end
    local formTime=math.max(.01,tonumber(s.options.form) or lift.hold*.61)
    local cc=c or -1
    local reveal=smooth((cc-A)/formTime)
    local boxCF=cam*CF(0,-1.25+.35*push,-31.70+near)
    local boxJ=jolt and boxCF*CF(jolt) or boxCF
    -- the open cage shows faintly while the catch comes in; then it snaps shut and fills
    local open=approach>0 and .36*smooth(since/.45) or 0
    local shut=s.reduced and reveal or clamp((cc-A)/(.42*formTime),0,1)
    if capture.fish==nil and not capture.waiting and A<=0 and Dive.EmptyCube~=true then
        -- (phase 16) nothing is or will be in this cube (no catch bound, none awaited, no encounter:
        -- the catch reveal plays elsewhere): it is not drawn, so nothing frames the bait that hangs there
        reveal,shut,open=0,0,0
    end
    local thick=.055+(s.reduced and 0 or .1*bump(cc-A,.34*formTime,.3*formTime))
    capture.water.Transparency=1-.18*reveal
    capture.water.CFrame=boxJ
    local resize=K~=capture.kDrawn or thick~=capture.thick
    if resize then
        capture.kDrawn,capture.thick=K,thick
        capture.water.Size=V(6.9,6.9,6.9)*K
    end
    local r,long=3.45*K,6.96*K
    for j,rib in ipairs(capture.edges) do
        local p,axis,a,b=rib[1],rib[2],rib[3],rib[4]
        p.Transparency=1-math.max(open,.94*clamp(shut*2.3-(j-1)/12*1.3,0,1))
        if resize then
            p.Size=axis==1 and V(long,thick,thick) or axis==2 and V(thick,long,thick) or V(thick,thick,long)
        end
        p.CFrame=boxJ*(axis==1 and CF(0,r*a,r*b) or axis==2 and CF(r*a,0,r*b) or CF(r*a,r*b,0))
    end
    if capture.bait then lureStep(s,lift,capture,boxCF,dt) end
    if capture.fish and c then
        if not capture.broken then
            local ok,problem=pcall(creatureStep,s,lift,capture,boxCF,cam,c,A,dt)
            if not ok then
                -- a presentation error never costs the catch: it is shown at rest in the cage
                capture.broken=true
                Dive._lastError=problem
                warn("OceanDive catch scene: "..tostring(problem))
                pcall(function()
                    restoreSkins(capture)
                    capture.shownAt=capture.shownAt or c
                    capture.alphaQ=nil
                    setAlpha(capture,1)
                    capture.lureTaken=capture.lureTaken or lift.age
                    takeFood(lift,.6)
                    if capture.glints then
                        for _,g in ipairs(capture.glints) do g:Destroy() end
                        capture.glints=nil
                    end
                end)
            end
        end
        if capture.broken then
            capture.noseCF=noseFrame(V(0,0,0),capture.restDir)
            capture.fish:PivotTo(boxCF*capture.noseCF*capture.rest0)
        end
        if capture.worn then wear(s,capture,c) end
    elseif c and c>=A and capture.stage then
        takeFood(lift,.6)   -- nothing came for it: the food goes back up before the cage closes
        capture.lureTaken=capture.lureTaken or lift.age
    end
    if c then cinema(s,capture,c,A,31.70-near,-1.25+.35*push) end
    if lift.food and not pcall(foodStep,s,lift,cam,y,near,push,since,boxCF,progress) then dropFood(lift) end
    puffStep(s,lift)
end
local function liftStep(s,dt)
    local lift=s.lift
    lift.age+=dt
    local t=clamp(lift.age/lift.seconds,0,1)
    local i,q=lift.index,smooth(t)
    local entry=i
    local meters
    if lift.count>1 and t<lift.lastGate then
        local point=t/lift.lastGate*(lift.count-1)
        local slot=math.floor(point)
        local phase=point-slot
        entry=1+math.floor(slot*(i-1)/(lift.count-1))
        local low=zones[entry].meters
        local high=zones[entry+1].meters-1
        meters=low+(high-low)*smooth(phase)
        s.phase=phase
    else
        local gate=lift.count>1 and lift.lastGate or 0
        local localT=clamp((t-gate)/(1-gate),0,1)
        local low=zones[i].meters
        meters=low+(lift.target-low)*smooth(localT)
        s.phase=lift.brief and .5 or .5*smooth(localT)
    end
    if s.zone~=entry then
        change(s,entry,true,lift.travel~=nil)
    end
    if lift.travel then travelStep(s,lift) end
    labels(s,s.zone,meters,q)
    if lift.age>=lift.seconds+lift.hold then
        -- options.keepOpen: the game's own controller ends the shot (cancel) when its timeline is done
        -- First Bite kit: options.onLanded fires ONCE at the natural arrival (never from close, which also
        -- runs for respawns, replacement and cancellation). With keepOpen the view stays up behind
        -- whatever the controller shows next, so there is no empty frame between the two.
        if s.mode=="play" and s.options.keepOpen then
            if not lift.landed then
                lift.landed=true
                local after=s.options.onLanded
                if after then task.defer(after) end
            end
            return false
        end
        if s.mode=="play" then
            local after=s.options.onLanded
            s.close()
            if after then task.defer(after) end
        else
            preview(s,i,false)
        end
        return true
    end
    return false
end
local function animate(s,dt)
    -- s.tscale: the catch scene slows / stops everything that drifts (never the lift's own timeline)
    s.clock+=dt*(s.tscale or 1)
    s.real=(s.real or 0)+dt   -- (phase 10) true seconds: the flash and every spring run on them
    s.dt=dt
    if s.lift then
        if liftStep(s,dt) then return end
    elseif s.touring then
        local i=s.zone
        local duration=math.clamp(s.options.zoneSeconds or 5.5,1.6,30)
        local t=clamp((s.clock-s.tourAt)/duration,0,1)
        s.phase=i==#zones and .5*smooth(t) or t
        if t>=1 then
            if i==#zones then preview(s,i,false) else preview(s,i+1,true) end
        elseif i<#zones then
            local meters=zones[i].meters+(zones[i+1].meters-zones[i].meters)*smooth(t)
            labels(s,i,math.min(zones[i+1].meters-1,meters),((i-1)+t)/(#zones-1))
        end
    end
    local age=s.clock-s.zoneAt
    local blend=clamp(age/.42,0,1)*pi*.5
    if s.music then s.music.Volume=sin(blend)*.45 end
    if s.oldMusic then
        s.oldMusic.Volume=s.lastVolume*cos(blend)
        if age>=.42 then s.oldMusic:Destroy() s.oldMusic=nil end
    end
    local t=s.reduced and 0 or s.clock
    local p=s.reduced and .5 or (s.phase or .5)
    -- Halfway into a band we look from (0,8,62) toward (0,-2,0).
    -- Translate the lens and target together instead of zooming at a fixed wall.
    local dy=p<.5 and 14*(1-2*p) or -13*(2*p-1)
    if not s.lift and not s.touring and not s.reduced then
        dy=dy+1.20*cos(t*.51)
    end
    local travel=s.lift and s.lift.travel
    local lensY=travel and travel.camY or 8+dy
    local cam=CF(1.16*sin(t*.47),lensY,62+.48*sin(t*.33))*rot(-math.atan(10/62),0,0)
    if travel then cam=travelFeel(s,s.lift,travel,cam,t,dt) end
    s.camera.CFrame=cam
    -- LENS-LOCAL: the rig's lens is this lens with its height taken out. The whole rig is placed
    -- from camR, so in its viewport it never travels, whatever the scene's lens does (see the header).
    local down=CF(0,-lensY,0)
    local camR=down*cam
    s.camR,s.rigDown=camR,down
    if s.ghostModel then
        local f=clamp((s.clock-s.ghostAt)/(s.ghostTime or .5),0,1)
        s.ghostCam.CFrame=s.ghostFrom*CF(0,-24*f,0)
        s.ghost.ImageTransparency=smooth(f)
        if f>=1 then
            s.ghostModel:Destroy() s.ghostModel=nil
            s.ghost.Visible=false
        end
    end
    if s.gradFrom then
        local f=smooth((s.clock-s.gradAt)/(s.ghostTime or .5))
        local a,b=s.gradFrom,s.gradTo
        local now={a[1]:Lerp(b[1],f),a[2]:Lerp(b[2],f),a[3]:Lerp(b[3],f)}
        s.gradNow=now
        s.gradient.Color=ColorSequence.new({
            ColorSequenceKeypoint.new(0,now[1]),
            ColorSequenceKeypoint.new(.52,now[2]),
            ColorSequenceKeypoint.new(1,now[3])
        })
        if f>=1 then s.gradFrom,s.gradTo=nil,nil end
    end
    if s.reveal and s.revealAt then
        -- phase 7: the flash is brighter and longer for a rarer catch. Phase 10: it rises in a
        -- blink (the catch is shown under its peak) and bleeds away; from Legendary up it bleeds slower
        local e=s.real-s.revealAt
        local rise=s.flashRise or 0
        local level=0
        if e<rise then
            level=smooth(e/rise)
        else
            local f=(e-rise)/(s.flashDur or .34)
            if f>=1 then s.revealAt=nil else level=s.flashHard and (1-f)^1.6 or (1-f)^2 end
        end
        s.reveal.BackgroundTransparency=1-(s.flashAmp or .55)*level
    end
    if s.lift then moveRig(s,camR,clamp(s.lift.age/s.lift.seconds,0,1))
    elseif s.tourRig then moveRig(s,camR,0) end
    if s.shakeAt then
        -- the lens shakes, the cage and its catch do not: a jolt on screen that dies away fast
        local e=s.clock-s.shakeAt
        local k=(s.shakeAmp or 0)*math.exp(-e*5)
        if k<.01 or s.reduced then
            s.shakeAt=nil
        else
            -- (phase 10: both axes start from rest, so the jolt never begins with a jump of the picture)
            s.camera.CFrame=cam*CF(k*sin(e*61),k*sin(e*47),0)*rot(0,0,k*.02*sin(e*53))
        end
    end
    if s.options.onFrame then s.options.onFrame(s.view,s.camera,s.readout,s.zone,s.progress) end
    if not s.reduced or s.resettle then
        s.resettle=false
        -- A travelling lift only moves what is near the lens, and nothing at all while the lens is
        -- fast (the scenery's own motions are a blur then, and every PivotTo is churn in the
        -- viewport): each mover keeps its own phase, so it picks up from where it stopped.
        local stageY=travel and travel.camY
        local pace=dt*(s.tscale or 1)*(travel and 1-smooth((travel.speed-25)/35) or 1)
        for _,m in ipairs(s.movers) do
            if not (stageY and m.y and math.abs(m.y-stageY)>70) then
                local a=nil
                if not m.phase then
                    a=t*m.speed
                elseif s.reduced then
                    a=0
                elseif pace>0 then
                    m.phase+=pace*m.speed
                    a=m.phase
                end
                if a then
                    local v=sin(a)*m.amount
                    local transform=m.mode=="bob" and CF(0,v,0) or
                        m.mode=="swim" and CF(v,0,0) or rot(0,0,m.mode=="spin" and a or v)
                    m.object:PivotTo(m.pivot*transform*m.offset)
                end
            end
        end
        if travel then
            -- bubbles and plankton stream up at the lens' own speed (the near ones faster: parallax)
            s.liftDrift+=dt*(.1+.95*travel.feel.rush)*(s.lift.age<s.lift.seconds and 1 or 0)
            streakStep(s,travel,dt)
        elseif s.lift and s.lift.age<s.lift.seconds and not s.reduced then
            s.liftDrift+=dt*.46
        elseif s.touring and not s.reduced then
            s.liftDrift+=dt*.09
        end
        -- phase 7: a rare reveal blows the drifting bubbles and plankton outward from the cage
        local blast=nil
        if s.blastAt then
            local e=s.clock-s.blastAt
            blast=(s.blastAmp or 0)*(1-math.exp(-e*16))*math.exp(-e*1.5)
            if e>3 then s.blastAt=nil end
        end
        local bx,by=s.blastX or .5,s.blastY or .5
        for j,r in ipairs(s.motes) do
            local b=r[1]
            local frac=(r[3]+r[4]*t+s.liftDrift*(r.close and 1 or .54))%1
            local swing=sin(t*.78+j+frac*4.4)*(r.plume and .012 or .027)
            local plumeShift=r.plume and .013*sin(t*.46+r[2]*31+frac*9) or 0
            local mx,my=r[2]+swing+plumeShift,1.04-1.08*frac
            if blast then
                local dx,dy=mx-bx,my-by
                local d=math.sqrt(dx*dx+dy*dy)+.001
                local shove=blast/(.25+d*2.2)
                mx,my=mx+dx/d*shove,my+dy/d*shove
            end
            b.Position=uv(mx,my)
            if r.algae then b.Rotation=77*sin(t*.69+j) end
        end
        if travel then
            -- the shafts of light come and go with the zones the lens is between
            local lit=travel.rays or 0
            if s.rays.Visible~=(lit>.01) then s.rays.Visible=lit>.01 end
            if lit>.01 then
                for j,b in ipairs(s.beams) do
                    b.Rotation=15+2.8*sin(t*.32+j)
                    b.BackgroundTransparency=1-(.07-.024*sin(t*.64+j*2))*lit
                end
            end
        elseif s.rays.Visible then
            for j,b in ipairs(s.beams) do
                b.Rotation=15+2.8*sin(t*.32+j)
                b.BackgroundTransparency=.93+.024*sin(t*.64+j*2)
            end
        end
    end
    foam(s)
    -- LAST: the rig's own lens is the scene's lens of this very frame (and its light)
    local rv=s.rigView
    if rv then
        local rc=s.rigCam
        rc.CFrame=s.rigDown and s.rigDown*s.camera.CFrame or s.camera.CFrame
        if rc.FieldOfView~=s.camera.FieldOfView then rc.FieldOfView=s.camera.FieldOfView end
        if rv.Ambient~=s.view.Ambient then rv.Ambient=s.view.Ambient end
        if rv.LightColor~=s.view.LightColor then rv.LightColor=s.view.LightColor end
    end
end

local active
function Dive.Stop()
    if active then active.close() end
end
local function mount(mode,index,depth,opts)
    assert(Run:IsClient(),"Require OceanDive from a LocalScript")
    Dive.Stop()
    local s={mode=mode,options=opts or {},clock=0,burst=-99,liftDrift=0,resettle=true,
        buttons={},captions={},connections={},movers={}}
    s.low=s.options.lowFX==true
    s.reduced=s.options.reducedMotion==true
    active=s
    local function bind(signal,handler)
        table.insert(s.connections,signal:Connect(handler))
    end
    local function close(external)
        if s.closed then return end
        s.closed=true
        if active==s then active=nil end
        for _,c in ipairs(s.connections) do c:Disconnect() end
        if s.gui and not external then s.gui:Destroy() end
        table.clear(s.connections)
    end
    s.close=close
    local function begin()
        makeUI(s)
        layout(s)
        bind(s.base:GetPropertyChangedSignal("AbsoluteSize"),function()
            if not s.closed then layout(s) end
        end)
        bind(s.gui.Destroying,function() close(true) end)
        if Players.LocalPlayer then bind(Players.LocalPlayer.CharacterRemoving,function() close() end) end
        bind(s.buttons.Close.Activated,function() close() end)
        if mode=="play" then
            beginLift(s,depth)
        else
            preview(s,index,mode=="tour")
            bind(s.buttons.Prev.Activated,function() preview(s,(s.zone-2)%#zones+1,false) end)
            bind(s.buttons.Next.Activated,function() preview(s,s.zone%#zones+1,false) end)
            bind(s.buttons.Tour.Activated,function()
                preview(s,s.touring and s.zone or 1,not s.touring)
            end)
            bind(s.buttons.Lift.Activated,function()
                if s.lift then preview(s,s.lift.index,false)
                else beginLift(s,math.max(10,zones[s.zone].meters)) end
            end)
            bind(s.buttons.Motion.Activated,function()
                s.reduced=not s.reduced
                s.resettle=true
                s.captions.Motion.Text=s.reduced and "Still" or "Motion"
            end)
        end
        animate(s,0)
        if s.options.manual then return end   -- Studio preview: the caller steps the shot (Dive.Step)
        local elapsed=0
        bind(Run.RenderStepped,function(dt)
            if s.closed then return end
            elapsed+=dt
            if elapsed<(s.low and 1/24 or 1/60) then return end
            local ok,problem=pcall(animate,s,elapsed)
            elapsed=0
            if not ok then
                close()
                warn("OceanDive stopped safely: "..tostring(problem))
            end
        end)
    end
    local ok,problem=pcall(begin)
    if not ok then close() error(problem,2) end
    return function() close() end
end
-- Lift the Ocean: the server result can land after the shot began. Bind the catch and its
-- timings to the running shot (ignored once the capture exists or when nothing is playing).
-- info (phase 7, optional) = { tier, size, mutation } of that catch.
function Dive.SetCatch(creatureId,approach,form,info)
    local s=active
    if not s or s.closed or not s.lift then return false end
    local capture=s.lift.capture
    if not capture or (capture.waiting and not capture.fish) then
        -- (phase 10) a cage that is waiting open for a late result still takes the catch
        if creatureId~=nil then s.options.creatureId=creatureId end
        if type(info)=="table" then
            if info.tier~=nil then s.options.tier=info.tier end
            if info.size~=nil then s.options.size=info.size end
            if info.mutation~=nil then s.options.mutation=info.mutation end
        end
    end
    if approach~=nil then s.options.approach=approach end
    if form~=nil then s.options.form=form end
    return true
end
-- Studio preview only (options.manual): advance the running shot by dt seconds.
function Dive.Step(dt)
    local s=active
    if s and not s.closed then animate(s,dt) end
    return s~=nil and not s.closed
end
function Dive.Play(depthM,options)
    local i=Dive.ZoneAt(depthM)
    return mount("play",i,math.floor(depthM),options)
end
function Dive.Preview(index,options)
    assert(zones[index],"Expected biome index from 1 to 12")
    return mount("preview",index,nil,options)
end
function Dive.Tour(options)
    return mount("tour",1,nil,options)
end
return Dive
