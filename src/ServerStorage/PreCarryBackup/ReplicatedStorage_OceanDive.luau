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

-- Lift the Ocean, phase 7: the catch's tier, size and mutation (see the header).
local tierScale={1,1.06,1.14,1.26,1.42,1.65}
local sizeScale={Standard=1,Large=1.22,Giant=1.55,Colossal=1.9}
local tierHex={"C8D6E5","5EE881","4FACFF","C46EFF","FFC43D","FF5470"}   -- Config.tierColors, if Config is missing
local pushExtra={0,0,.8,1.1,1.5,1.9}          -- studs the lens pushes in further, by tier
local vignetteAmt={0,0,0,.36,.48,.62}         -- how dark the room gets round the cage, by tier
local flashAmp={.55,.55,.62,.72,.88,1}        -- the reveal flash, by tier
local flashDur={.34,.34,.38,.45,.6,.95}
local function catchScale(opts)
    local tier=clamp(math.floor(tonumber(opts.tier) or 1),1,6)
    return tier,tierScale[tier]*(sizeScale[opts.size] or 1)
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

-- Optional numeric Roblox image and audio IDs, in order 01 through 12.
-- Set options.art=true to show uploaded paintings in place of the stage geometry.
Dive.Assets = {
    music = {98867451427852,121110858254734,133110927033663,125905746724470,127702873004726,108216249147747,116861844234116,133725233377366,132568537742755,99750102035195,92947480213104,114281786180284},
    art   = {0,0,0,0,0,0,0,0,0,0,0,0},
    texture = {132447400960039,114761172932804,136615883625167,103998037584932,121221761637252,70930061133055,73155720710923,128312542735084,125045762420236,83512509786361,126362771309134,87456067867887},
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
    if not kit or opts.bait==nil then return nil end
    local ok,row=pcall(kit.resolve,opts.bait)
    if ok and type(row)=="table" then return row,kit end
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
    food.cage=kit.newFlat(s.view,{scale=foodScale})
    food.cage:SetBait(row)
    for j=1,2 do food.lines[j]=piece(s.view,"Bridle",V(.08,.08,1),CFrame.identity,"E6FCFF",nil,.2) end
    food.icon=create("ImageLabel",s.base,{Name="Food",ZIndex=4,BackgroundTransparency=1,AnchorPoint=center,
        ScaleType=Enum.ScaleType.Fit,Visible=false})
    local image,offset,size=kit.icon(row)
    if image then
        food.icon.ImageRectOffset=offset
        food.icon.ImageRectSize=size
        food.icon.Image=image
        food.art=true
    end
    food.name=create("TextLabel",s.base,{Name="FoodName",ZIndex=4,BackgroundTransparency=1,AnchorPoint=center,
        Text=tostring(row.name),Font=Enum.Font.GothamBold,TextScaled=true,TextWrapped=true,TextColor3=white,
        TextStrokeTransparency=.2,Visible=false})
    if not s.reduced then
        for j=1,(s.low and 8 or 14) do
            local d=frame(s.base,"Scent",4,tint,0)
            d.AnchorPoint=center
            d.Visible=false
            round(d,.5,0)
            food.dots[j]={d,-9,0,0,0,0,1,j%5}
        end
    end
    return food
end
-- every frame of the lift. y / near / push: where the weights are (see moveRig).
local function foodStep(s,lift,cam,y,near,push,since,approach)
    local food=lift.food
    local capture=lift.capture
    if capture and capture.fish and (not capture.mystery or since>=approach) then
        dropFood(lift)   -- taken (or the catch is shown at once: nothing is left to take)
        return
    end
    local k=foodScale
    local ring=cam*CF(0,y-2+(s.reduced and 0 or .09*sin(2.3*s.clock)),-28.25+near)
    if capture and capture.mystery then
        -- lowered into the open cage: its window ends on the cage's centre and bobs there
        local goal=cam*CF(0,-1.25+.35*push+sin(s.clock*3.1)*.2+1.22*k,-31.70+near)
        ring=ring:Lerp(goal,smooth(since/.6))
    end
    local pose=ring*rot(0,pi,0)   -- the window (the model's -Z) toward the lens
    food.cage:PivotTo(pose)
    local top=(ring*CF(0,.3*k,0)).Position
    for j=1,2 do
        local pod=j==1 and lift.left or lift.right
        local from=(pod:GetPivot()*CF(0,-.82,0)).Position
        local len=(top-from).Magnitude
        if len>.05 then
            food.lines[j].Size=V(.08,.08,len)
            food.lines[j].CFrame=CFrame.lookAt((from+top)*.5,top)
        end
    end
    -- where the window is on screen (the projection the catch scene's overlay uses)
    local rel=cam:ToObjectSpace(pose*CF(0,-1.22*k,-.22*k)).Position
    local dist=math.max(1,-rel.Z)
    local pps=s.height*s.view.Size.Y.Scale*.5/(dist*math.tan(math.rad(s.camera.FieldOfView*.5)))
    local sx,sy=s.width*.5+rel.X*pps,s.height*.5-rel.Y*pps
    local d=1.25*k*pps
    local loaded=food.art==true and food.icon.IsLoaded
    food.icon.Position=px(sx,sy)
    food.icon.Size=px(d,d)
    food.icon.Visible=food.art==true
    food.name.Position=px(sx,sy)
    food.name.Size=px(d*1.1,d*.6)
    -- the name stands in when there is no image, or when it still has not loaded after a moment
    food.name.Visible=not loaded and (food.art~=true or s.clock-food.born>1.2)
    -- the trail: sparks in the food's colour stream up behind the cage while it descends
    local count=#food.dots
    if count==0 then return end
    local now=s.clock
    if lift.age<lift.seconds and now>=food.due then
        food.due=now+.07
        local dot=food.dots[food.next]
        food.next=food.next%count+1
        local r=food.rand
        dot[2]=now
        dot[3],dot[4]=sx+r:NextNumber(-.45,.45)*k*pps,sy-r:NextNumber(.2,.9)*k*pps
        dot[5],dot[6]=r:NextNumber(-.7,.7)*pps,-r:NextNumber(2.6,5.2)*pps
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
local function createCapture(state,i)
    local box=create("Model",state.view,{Name="WaterCube"})
    -- phase 7: a rarer / bigger catch is a bigger creature; the cage grows a little with it
    -- (never as much: a giant overflows it)
    local tier,grow=catchScale(state.options)
    local cageK=1+.25*clamp((grow-1)/2.1,0,1)
    local liquid=piece(box,"Water",V(6.9,6.9,6.9)*cageK,CFrame.identity,"31F4FF",nil,1)
    local ribs={}
    for axis=1,3 do
        for a=-1,1,2 do for b=-1,1,2 do
            local r=3.45*cageK
            local long=6.96*cageK
            local dim=axis==1 and V(long,.055,.055) or axis==2 and V(.055,long,.055) or V(.055,.055,long)
            local cf=axis==1 and CF(0,r*a,r*b) or axis==2 and CF(r*a,0,r*b) or CF(r*a,r*b,0)
            table.insert(ribs,piece(box,"Crest",dim,cf,"BAFFFF",nil,1))
        end end
    end
    local id=state.options.creatureId
    local assets=Storage:FindFirstChild("OceanAssets")
    local fishFolder=assets and assets:FindFirstChild("Creatures") or Storage:FindFirstChild("MythicCreatures")
    -- the server alone decides the catch, so any confirmed creature id is shown
    local specimen=fishFolder and id and fishFolder:FindFirstChild(id)
    local fish
    local eyes
    if specimen and specimen:IsA("Model") and specimen.Archivable and specimen:FindFirstChildWhichIsA("BasePart",true) then
        fish=specimen:Clone()
        local _,bounds=fish:GetBoundingBox()
        local diameter=math.max(bounds.X,bounds.Y,bounds.Z,.001)
        fish:ScaleTo(fish:GetScale()*5.4*grow/diameter)
        local ctr,span=fish:GetBoundingBox()
        -- where the eyes would be (the models have their nose along +X), in the pivot's own space
        local inPivot=fish:GetPivot():ToObjectSpace(ctr)
        eyes={inPivot*CF(.38*span.X,.08*span.Y,-.13*span.Z),inPivot*CF(.38*span.X,.08*span.Y,.13*span.Z),
            out=.55*math.max(span.Y,span.Z)}
        fish:PivotTo(rot(0,.40,0)*CF(-ctr.Position)*fish:GetPivot())
        for _,d in ipairs(fish:GetDescendants()) do
            if d:IsA("BasePart") then d.Anchored=true d.CanCollide=false d.CanQuery=false d.CanTouch=false
            elseif d:IsA("PackageLink") then d:Destroy() end
        end
        fish.Parent=box
    end
    -- Lift the Ocean: the catch comes in as an unknown shadow and is only shown once it has
    -- taken the bait inside the cage (options.approach > 0).
    local skins,bait
    local mystery=fish~=nil and not state.reduced and (tonumber(state.options.approach) or 0)>0
    if mystery then
        skins={}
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
        if not (state.lift and state.lift.food) then
            -- (phase 9) with options.bait the food cage that rode down is lowered in instead; where
            -- it could not be built the plain lure takes the confirmed food's colour
            local lure="FF5FA2"
            local row=foodRow(state.options)
            if row and type(row.color)=="string" and #row.color==6 then lure=row.color end
            bait=create("Model",box,{Name="Bait"})
            piece(bait,"Lure",V(1.15,1.15,1.15),CF(0,0,0),lure,Enum.PartType.Ball)
            piece(bait,"Shine",V(.4,.4,.4),CF(.26,.3,.38),"FFFFFF",Enum.PartType.Ball)
            piece(bait,"Hoop",V(.14,1.75,1.75),CF(0,0,0)*rot(0,pi/2,0),"FFD23F",Enum.PartType.Cylinder,.35)
            piece(bait,"Line",V(.07,3.4,.07),CF(0,2.25,0),"E6FCFF",nil,.25)
            bait.WorldPivot=CFrame.identity
        end
    end
    -- Epic and up: the silhouette's eyes glint before it bites (two small lights, no species clue)
    local glints
    if mystery and tier>=4 and eyes then
        glints={}
        for j=1,2 do
            glints[j]=piece(box,"Glint",V(.3,.3,.3),CFrame.identity,"E8FFFF",Enum.PartType.Ball,1)
            glints[j].Material=Enum.Material.Neon
        end
    end
    local mutation=state.options.mutation
    if mutation~="Gilded" and mutation~="Prismatic" and mutation~="Celestial" then mutation=nil end
    box.WorldPivot=CFrame.identity
    return {box=box,water=liquid,edges=ribs,fish=fish,rest=fish and fish:GetPivot(),skins=skins,bait=bait,
        tier=tier,grow=grow,cageK=cageK,mutation=mutation,mystery=mystery,glints=glints,eyes=eyes,
        eyeSize=.24*grow^.6+.04*tier}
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
    if s.ghost then s.ghost.Size=s.view.Size s.ghostCam.FieldOfView=s.camera.FieldOfView end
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

local driftColors={"8EFB70","62FF9B","C4FA72","F8A3FF","32FFDC","64E993","2BC4FF","FFAB43","BCFBFA","74FFDD","FD85FB","BDFDFD"}
local function change(s,i,breakthrough)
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
    s.rays.Visible=i<=4 or i==6 or i==9 or i==10 or i==12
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
        for _,m in ipairs(motions[i]) do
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
        b[1].BackgroundColor3=b.algae and hex(driftColors[i]) or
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
        s.footer.Text=nextZone and ("Next   "..nextZone.name.."   "..formatM(nextZone.meters)) or "Final biome   •   12 / 12"
    end
end
-- phase 7: everything the catch scene added goes with the lift (overlay frames, tint, time scale)
local function endCinema(s)
    local c=s.cinema
    s.cinema=nil
    s.tscale=nil
    s.shakeAt,s.blastAt=nil,nil
    s.flashAmp,s.flashDur,s.flashHard=nil,nil,nil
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
    endCinema(s)
    s.lift=nil
end
local function touringRig(s,show)
    if show and s.options.rig~=false then
        if not s.tourRig then
            s.tourRig={left=rig(s.view,-1,s.low),right=rig(s.view,1,s.low)}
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
    local lift={target=depth,index=i,age=0,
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
        lift.left=rig(s.view,-1,s.low)
        lift.right=rig(s.view,1,s.low)
        -- phase 9: the confirmed food on the chain (optional: any error leaves the bare rig)
        local ok,food=pcall(makeFood,s)
        if ok then lift.food=food end
    end
    change(s,lift.brief and i or 1,false)
    labels(s,s.zone,zones[s.zone].meters,0)
end
-- Lift the Ocean: the catch scene. A smooth path through control points in the cage's own space
-- (+Z is toward the lens): in past the lens, round behind the cage, back to its front and inside.
local function crom(p0,p1,p2,p3,t)
    local t2,t3=t*t,t*t*t
    return .5*((2*p1)+(p2-p0)*t+(2*p0-5*p1+4*p2-p3)*t2+(3*p1-p0-3*p2+p3)*t3)
end
local function swimPath(side,tier,grow)
    local pts={
        V(side*7.6,-3.6,17), V(side*6.3,-2.2,8), V(side*5.2,.6,-2), V(side*1.5,2.4,-9),
        V(-side*4.6,1.6,-6), V(-side*5,.2,1.5), V(-side*2.2,-.2,4.2), V(0,0,0),
    }
    if tier and tier>=6 then
        -- a Secret circles the cage once before it comes in
        pts={
            V(side*7.6,-3.6,17), V(side*6.3,-2.2,8), V(side*5.6,.6,-2), V(side*1.5,2.4,-9),
            V(-side*5.2,1.8,-6), V(-side*6.2,.6,1.5), V(-side*1.5,-.6,6.6), V(side*5.8,-.2,2.5),
            V(side*4.2,1.4,-7.5), V(-side*3.6,1.5,-7), V(-side*5,.2,1.5), V(-side*2.2,-.2,4.2), V(0,0,0),
        }
    end
    if grow and grow>1.001 then
        -- a big body swings wider round the cage (never behind the lens); it still ends inside
        local k=1+.55*(grow-1)
        for j=1,#pts-1 do
            local p=pts[j]
            pts[j]=V(p.X*k,p.Y*(1+.3*(grow-1)),math.min(p.Z*k,19))
        end
    end
    return pts
end
-- how far along its path the catch is. A Secret hangs still for a heartbeat on the way.
local function swimU(since,approach,tier)
    if tier>=6 and approach>3 then
        local hold,at=.5,.46*approach
        local run=approach-hold
        if since<at then return since/run elseif since<at+hold then return at/run end
        return (since-hold)/run
    end
    return since/approach
end
-- phase 7: the moment the catch is shown. The flash, the shake and the blast grow with the tier.
local function revealBeat(s,capture)
    local tier=capture.tier
    s.flashAmp,s.flashDur,s.flashHard=flashAmp[tier],flashDur[tier],tier>=5
    if s.reveal then s.reveal.BackgroundColor3=tier>=3 and white:Lerp(tierColor(tier),.22) or white end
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
local function eyeGlints(s,capture,left)
    local list=capture.glints
    if not list then return end
    local g=math.max(bump(left,.95,.24),bump(left,.4,.2))
    local pivot=capture.fish:GetPivot()
    local lens=s.camera.CFrame.Position
    for j,p in ipairs(list) do
        if g<=.02 then
            p.Transparency=1
        else
            local at=(pivot*capture.eyes[j]).Position
            local d=capture.eyeSize*(.55+.45*g)
            p.Size=V(d,d,d)
            p.CFrame=CF(at+(lens-at).Unit*capture.eyes.out)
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
            local x=since-.46*approach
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
local function pathAt(pts,k)
    local n=#pts
    k=clamp(k,0,n-1)
    local j=math.min(n-2,math.floor(k))
    local f=k-j
    local function pt(x) return pts[clamp(x,1,n)] end
    return crom(pt(j),pt(j+1),pt(j+2),pt(j+3),f)
end
local function moveRig(s,cam,progress)
    local lift=s.lift or s.tourRig
    if not lift.left then return end
    local reach=math.min(5.5,s.aspect*3.17)
    local t=s.touring and 0 or s.reduced and 1 or smooth((progress-.59)/.41)
    local x=reach+(3.5-reach)*t
    local y=-2.15+t*4.35
    -- once the weights have stopped, the shot pushes in on the open cage for the catch
    local since=(lift.age or 0)-(lift.seconds or 0)
    local approach=(s.touring or s.reduced) and 0 or clamp(tonumber(s.options.approach) or 0,0,7)
    -- phase 7: a rarer catch gets a slightly longer, deeper push-in; a big one keeps the lens back
    local tier,grow=catchScale(s.options)
    local held=lift.capture
    if held then tier,grow=held.tier,held.grow end
    local push=0
    if not s.touring and approach>0 and since>0 then
        push=smooth(since/(math.min(1.1,approach*.4)*(1+.12*math.max(0,tier-2))))
    end
    local near=(7.5+pushExtra[tier]-2.4*clamp((grow-1.3)/1.8,0,1))*push
    if held then
        local shownFor=held.shownAt and since-held.shownAt
        if shownFor and tier>=5 and held.mystery then near=near+.9*smooth(shownFor/1.4) end   -- the long hold creeps in
        if held.cageK>1 then x=x+3.45*(held.cageK-1)*smooth(since/.5) end   -- a bigger cage: the weights make room
    end
    for sign=-1,1,2 do
        local weight=sign==1 and lift.right or lift.left
        local drift=s.reduced and 0 or .16*(1-t)*sin(2.9*s.clock+sign*.65)
        weight:PivotTo(cam*CF(sign*x+drift,y+drift*.72+.35*push,-28.25+near)*rot(0,0,sign*(1-t)*.112))
    end
    if s.touring or lift.age<lift.seconds then
        if lift.food and not pcall(foodStep,s,lift,cam,y,near,push,since,approach) then dropFood(lift) end
        return
    end
    if not lift.capture then
        lift.capture=createCapture(s,lift.index)
        if not lift.capture.skins then
            -- no mystery (reduced motion, a quick lift): the catch is shown at once
            lift.capture.shownAt=since
            dress(s,lift.capture)
        end
    end
    local capture=lift.capture
    local formTime=math.max(.01,tonumber(s.options.form) or lift.hold*.61)
    local reveal=s.reduced and 1 or smooth((since-approach)/formTime)
    local boxCF=cam*CF(0,-1.25+.35*push,-31.70+near)
    capture.box:PivotTo(boxCF)
    -- the open cage shows faintly while the catch comes in; then it closes and fills
    local open=approach>0 and .36*smooth(since/.45) or 0
    capture.water.Transparency=1-.18*reveal
    for j,p in ipairs(capture.edges) do
        p.Transparency=1-math.max(open,.94*clamp(reveal*2-(j-1)/12,0,1))
    end
    if capture.bait then
        if since>=approach then
            capture.bait:Destroy() capture.bait=nil   -- taken
        else
            capture.bait:PivotTo(boxCF*CF(0,sin(s.clock*3.1)*.2,0)*rot(0,s.clock*1.4,0))
        end
    end
    if capture.skins and since>=approach+.12 then
        -- the bite: the cage snaps shut and the catch is shown for the first time
        for _,k in ipairs(capture.skins) do
            if k.part.Parent then
                if k.texture then k.part.TextureID=k.texture end
                k.part.Color=k.color
                k.part.Material=k.material
            end
        end
        capture.skins=nil
        s.revealAt=s.clock
        capture.shownAt=since
        revealBeat(s,capture)
        dress(s,capture)
    end
    if capture.fish and capture.rest then
        local u=approach>0 and clamp(swimU(since,approach,capture.tier),0,1) or 1
        if since>=approach then u=1 end
        if u<1 then
            capture.path=capture.path or swimPath((lift.index%2==0) and -1 or 1,capture.tier,capture.grow)
            local pts=capture.path
            local span=#pts-1
            -- brisk at first, then slower and slower: the last stretch creeps into the cage
            local k=(1-(1-u)^1.7)*span
            local pos=pathAt(pts,k)
            local dir=pathAt(pts,math.min(span,k+.06))-pos
            local yaw,pitch=.40,0
            if dir.Magnitude>1e-4 then
                yaw=math.atan2(-dir.Z,dir.X)
                pitch=math.atan2(dir.Y,math.sqrt(dir.X*dir.X+dir.Z*dir.Z))*.7
            end
            local settle=smooth((u-.86)/.14)
            local delta=(yaw-.40+pi)%(2*pi)-pi
            local wiggle=sin(s.clock*10)*.15*(1-settle)
            capture.fish:PivotTo(boxCF*CF(pos)*rot(0,delta*(1-settle)+wiggle,pitch*(1-settle))*capture.rest)
            eyeGlints(s,capture,approach-since)
        elseif not capture.settled or push>0 then
            capture.settled=true
            -- a slow breath inside the closed cage
            local bob=s.reduced and 0 or sin(s.clock*2.2)*.12
            capture.fish:PivotTo(boxCF*CF(0,bob,0)*capture.rest)
        end
        if capture.glints and u>=1 then
            for _,g in ipairs(capture.glints) do g:Destroy() end
            capture.glints=nil
        end
        if capture.worn then wear(s,capture,since) end
    end
    cinema(s,capture,since,approach,31.70-near,-1.25+.35*push)
    if lift.food and not pcall(foodStep,s,lift,cam,y,near,push,since,approach) then dropFood(lift) end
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
    if s.zone~=entry then change(s,entry,true) end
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
    local cam=CF(1.16*sin(t*.47),8+dy,62+.48*sin(t*.33))*rot(-math.atan(10/62),0,0)
    s.camera.CFrame=cam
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
        -- phase 7: the flash is brighter and longer for a rarer catch (.55 / .34 s for a plain one);
        -- from Legendary up it snaps to white at once and bleeds away
        local f=(s.clock-s.revealAt)/(s.flashDur or .34)
        local a=clamp(f,0,1)
        local shape=s.flashHard and (1-a)^1.6 or sin(a*pi)
        s.reveal.BackgroundTransparency=f>=1 and 1 or 1-(s.flashAmp or .55)*shape
        if f>=1 then s.revealAt=nil end
    end
    if s.lift then moveRig(s,cam,clamp(s.lift.age/s.lift.seconds,0,1))
    elseif s.tourRig then moveRig(s,cam,0) end
    if s.shakeAt then
        -- the lens shakes, the cage and its catch do not: a jolt on screen that dies away fast
        local e=s.clock-s.shakeAt
        local k=(s.shakeAmp or 0)*math.exp(-e*5)
        if k<.01 or s.reduced then
            s.shakeAt=nil
        else
            s.camera.CFrame=cam*CF(k*sin(e*61),k*cos(e*47),0)*rot(0,0,k*.02*sin(e*53))
        end
    end
    if s.options.onFrame then s.options.onFrame(s.view,s.camera,s.readout,s.zone,s.progress) end
    if not s.reduced or s.resettle then
        s.resettle=false
        for _,m in ipairs(s.movers) do
            local a=t*m.speed
            local v=sin(a)*m.amount
            local transform=m.mode=="bob" and CF(0,v,0) or
                m.mode=="swim" and CF(v,0,0) or rot(0,0,m.mode=="spin" and a or v)
            m.object:PivotTo(m.pivot*transform*m.offset)
        end
        if s.lift and s.lift.age<s.lift.seconds and not s.reduced then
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
        if s.rays.Visible then
            for j,b in ipairs(s.beams) do
                b.Rotation=15+2.8*sin(t*.32+j)
                b.BackgroundTransparency=.93+.024*sin(t*.64+j*2)
            end
        end
    end
    foam(s)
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
    if not s.lift.capture then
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
