--!nonstrict
-- LIFT THE OCEAN! / DepthPools (shared, pure). The owner's Bait-and-Fish kit (Server/DepthPools.luau,
-- phase 17), kept verbatim below this header. THE one per-biome table of the game: the six species
-- of each of the 12 biomes (kit ids: ReplicatedStorage.Ocean.Cash maps "01-Sunstar-Koi" <-> "goldfish"),
-- the dollars per second of every species x rarity pair (`byTier`: a species has NO rarity of its own
-- any more; every species can be Common .. Secret), each biome's payout floor and the eight Void
-- bands. `legacyTier` (the old index order) is read only for copies saved before phase 17 and for the
-- separate Cosmic Pearl mini buddies. Shared so the client can preview base rates
-- (Cash.baseFor(catalogId, tierName)); nothing here rolls, awards or saves anything.
-- Phase 20 (the owner's Expansion 01 pack, Server/Expansion.patch ported): MonsterCatalog appends THREE
-- species to every biome. The original six keep their entries and historical mappings; the three
-- new ones have no legacy rarity and earn exactly what the six earn (same `byTier`). Because the
-- expansion is behind a switch (Config.expansionEnabled), `zone.fish` stays THE SIX (what every
-- existing reader sees, today's game) and the nine are `zone.all` (`zone.expansion` = the three);
-- `Pools.pool(stage, enabled)` is the list a lift rolls in. `byId` always holds all 108 so a saved
-- copy of a new species loads, validates and earns whatever the switch says.
local Strength = require(script.Parent.Strength)
local Cash = require(script.Parent.BigCash)
local Expansion = require(script.Parent.MonsterCatalog)
local Pools = {}
local tiers = table.freeze({"Common","Uncommon","Rare","Epic","Legendary","Secret"})
-- Species are independent of rarity. Only historical saves and the separate Pearl use index order.
local groups = {
    { -- 1 · Shallows
        {id="goldfish", name="Sunstar Koi"},
        {id="clownfish", name="Firefly Clownfox"},
        {id="pufferfish", name="Thunderpuff"},
        {id="green_sea_turtle", name="Lotus Isle Turtle"},
        {id="sailfish", name="Dawnbreaker Marlin"},
        {id="pearl_crab", name="Pearlclaw Titan"},
    },
    { -- 2 · Coral Kingdom
        {id="blue_tang", name="Moonbow Tang"},
        {id="seahorse", name="Rosefin Hippocamp"},
        {id="manta_ray", name="Daybreak Manta"},
        {id="hammerhead_shark", name="Boltjaw Hammerhead"},
        {id="crown_octopus", name="Prism Bell Empress"},
        {id="reef_dragon", name="Crownreef Wyrm"},
    },
    { -- 3 · Kelp Forest
        {id="kelp_bass", name="Jade Whiskercat"},
        {id="sea_otter", name="Sunseed Otter"},
        {id="moray_eel", name="Thornspine Eel"},
        {id="leafy_sea_dragon", name="Petalbloom Kirin"},
        {id="giant_pacific_octopus", name="Cinderbloom Kraken"},
        {id="kelp_stag", name="Wildtide Stag"},
    },
    { -- 4 · Twilight Zone
        {id="lanternfish", name="Stardrop Sprite"},
        {id="hatchetfish", name="Glacier Chick"},
        {id="moon_jelly", name="Moonveil Jelly"},
        {id="oarfish", name="Silkfin Kirin"},
        {id="giant_squid", name="Starspell Squid"},
        {id="dusk_kite", name="Daybreak Griffin"},
    },
    { -- 5 · Midnight Zone
        {id="viperfish", name="Voltjaw Whelp"},
        {id="dumbo_octopus", name="Dreamtide Dumbo"},
        {id="anglerfish", name="Lantern Lynx"},
        {id="gulper_eel", name="Rift Hydra"},
        {id="glass_shark", name="Shatterglass Orca"},
        {id="midnight_sun", name="Eclipse Sunwolf"},
    },
    { -- 6 · Sunken City
        {id="tile_fish", name="Opalglass Koi"},
        {id="coin_lobster", name="Crown Hermit"},
        {id="bell_jelly", name="Chorus Cherub"},
        {id="gargoyle_ray", name="Vault Gargoyle"},
        {id="cathedral_turtle", name="Citadel Turtle"},
        {id="clocktower_kraken", name="Clocktide Sovereign"},
    },
    { -- 7 · The Abyss
        {id="snailfish", name="Bubble Sprite"},
        {id="ghost_shark", name="Veilfin Phantom"},
        {id="black_dragonfish", name="Nightfire Angler"},
        {id="sawtooth_whale", name="Thunder Sawhorn"},
        {id="megalodon", name="Gilded Megalodon"},
        {id="the_trench", name="Abyss Ape"},
    },
    { -- 8 · Volcanic Trench
        {id="cinder_shrimp", name="Spark Shrimp"},
        {id="basalt_crab", name="Volcano Claw"},
        {id="lava_eel", name="Cindercoil Wyrm"},
        {id="chimney_squid", name="Phoenix Squid"},
        {id="obsidian_orca", name="Sunforge Orca"},
        {id="caldera_titan", name="Caldera Lion"},
    },
    { -- 9 · Ancient Ocean
        {id="trilobite", name="Aurora Trilobite"},
        {id="ammonite", name="Spiral Seer"},
        {id="dunkleosteus", name="Jade Ironjaw"},
        {id="plesiosaur", name="Snowbloom Spirit"},
        {id="mosasaurus", name="Glacier Mosasaur"},
        {id="fossil_king", name="Frostback Fenrir"},
    },
    { -- 10 · Atlantis
        {id="marble_seahorse", name="Pearlfoam Unicorn"},
        {id="shield_ray", name="Sunshield Ray"},
        {id="trident_narwhal", name="Stormfork Narwhal"},
        {id="palace_lionfish", name="Solarflare Lionfish"},
        {id="golden_sea_dragon", name="Gilded Tide Dragon"},
        {id="throne_leviathan", name="Thronebreaker Orca"},
    },
    { -- 11 · The Void
        {id="ink_minnow", name="Duskwing Imp"},
        {id="blink_squid", name="Moonwatch Kraken"},
        {id="mirror_ray", name="Glasswing Phantom"},
        {id="eclipse_shark", name="Eclipse Hammerhead"},
        {id="abyssal_hydra", name="Nighttide Hydra"},
        {id="event_horizon", name="Singularity Wyrm"},
    },
    { -- 12 · Cosmic Ocean
        {id="comet_goldfish", name="Starwish Bunnyfin"},
        {id="orbit_jelly", name="Saturn Jellycat"},
        {id="aurora_manta", name="Frostwing Direwolf"},
        {id="meteor_shark", name="Meteor Megalodon"},
        {id="constellation_serpent", name="Starlace Kirin"},
        {id="the_last_whale", name="Prismwake Sovereign"},
    },
}
local schedules = {
    {Common="1", Uncommon="2", Rare="5", Epic="12", Legendary="32", Secret="125"},
    {Common="40", Uncommon="80", Rare="200", Epic="520", Legendary="1400", Secret="5200"},
    {Common="5000", Uncommon="10000", Rare="25000", Epic="70000", Legendary="190000", Secret="700000"},
    {Common="1000000", Uncommon="2000000", Rare="6000000", Epic="15000000", Legendary="40000000", Secret="150000000"},
    {Common="800000000", Uncommon="1600000000", Rare="4800000000", Epic="12800000000", Legendary="33600000000", Secret="128000000000"},
    {Common="400000000000", Uncommon="800000000000", Rare="2400000000000", Epic="6800000000000", Legendary="18000000000000", Secret="68000000000000"},
    {Common="300000000000000", Uncommon="600000000000000", Rare="1800000000000000", Epic="5400000000000000", Legendary="14400000000000000", Secret="54000000000000000"},
    {Common="3000000000000000000", Uncommon="9000000000000000000", Rare="21000000000000000000", Epic="57000000000000000000", Legendary="150000000000000000000", Secret="570000000000000000000"},
    {Common="12000000000000000000000", Uncommon="36000000000000000000000", Rare="84000000000000000000000", Epic="240000000000000000000000", Legendary="660000000000000000000000", Secret="2400000000000000000000000"},
    {Common="250000000000000000000000000", Uncommon="750000000000000000000000000", Rare="1750000000000000000000000000", Epic="5250000000000000000000000000", Legendary="15000000000000000000000000000", Secret="52500000000000000000000000000"},
    {Common="3000000000000000000000000000000", Uncommon="9000000000000000000000000000000", Rare="24000000000000000000000000000000", Epic="66000000000000000000000000000000", Legendary="186000000000000000000000000000000", Secret="675000000000000000000000000000000"},
    {Common="500000000000000000000000000000000000", Uncommon="1500000000000000000000000000000000000", Rare="4000000000000000000000000000000000000", Epic="12000000000000000000000000000000000000", Legendary="32000000000000000000000000000000000000", Secret="125000000000000000000000000000000000000"},
}
-- Pin the intended minimums independently of the weighted draw. Fail on mismatched config.
local limits = {
    {start=0, label="Shallows", floor="1"},
    {start=50, label="Coral Kingdom", floor="40"},
    {start=200, label="Kelp Forest", floor="5000"},
    {start=500, label="Twilight Zone", floor="1000000"},
    {start=1000, label="Midnight Zone", floor="800000000"},
    {start=2500, label="Sunken City", floor="400000000000"},
    {start=5000, label="The Abyss", floor="300000000000000"},
    {start=10000, label="Volcanic Trench", floor="3000000000000000000"},
    {start=25000, label="Ancient Ocean", floor="12000000000000000000000"},
    {start=50000, label="Atlantis", floor="250000000000000000000000000"},
    {start=100000, label="The Void", floor="3000000000000000000000000000000"},
    {start=500000, label="Cosmic Ocean", floor="500000000000000000000000000000000000"},
}
local byId, historical = {}, {}
assert(#Strength.depths == 12 and #groups == 12 and #limits == 12, "Expected all 12 biomes")
for i, zone in ipairs(limits) do
    assert(Strength.depths[i] == zone.start and Strength.names[i] == zone.label, "Depth configuration drift")
    assert(#groups[i] == #tiers and schedules[i].Common == zone.floor, "Incomplete pool or incorrect minimum")
    if i > 1 then
        assert(zone.start > limits[i-1].start and Cash.compare(zone.floor,limits[i-1].floor) > 0)
    end
    for index, fish in ipairs(groups[i]) do
        assert(not byId[fish.id] and #fish.id > 0, "Species cannot appear in more than one biome")
        local amount=assert(schedules[i][tiers[index]])
        assert(Cash.valid(amount) and Cash.compare(amount,zone.floor)>=0)
        if index>1 then assert(Cash.compare(amount,schedules[i][tiers[index-1]])>0) end
        fish.stage = i
        byId[fish.id], historical[fish.id] = table.freeze(fish), tiers[index]
    end
    -- Preserve the original six historical mappings above. New entries only use schema v2.
    local all, added = table.clone(groups[i]), {}
    for _,entry in ipairs(Expansion.byStage[i]) do
        assert(not byId[entry.id], "Expansion species ID collision")
        local fish=table.freeze({id=entry.id,name=entry.name,stage=i})
        byId[fish.id]=fish
        table.insert(all,fish)
        table.insert(added,fish)
    end
    assert(#all==9 and #added==3, "Expected six original plus three expansion species")
    zone.byTier=table.freeze(schedules[i])
    zone.fish = table.freeze(groups[i])
    zone.expansion = table.freeze(added)
    zone.all = table.freeze(all)
    table.freeze(zone)
end
Pools.zones = table.freeze(limits)
Pools.byId = table.freeze(byId)
Pools.legacyTier = table.freeze(historical)
Pools.tiers = tiers
Pools.expansion = Expansion
-- the species a lift in `stage` rolls in: the original six, or the nine while the expansion is on
function Pools.pool(stage,enabled)
    local zone=assert(limits[stage],"Invalid landing biome")
    return if enabled==true then zone.all else zone.fish
end
function Pools.baseFor(id,tier)
    local entry=assert(byId[id],"Unknown species")
    return assert(limits[entry.stage].byTier[tier],"Missing or invalid saved rarity")
end
Pools.depths = Strength.depths

function Pools.at(meters)
    return Strength.biome(meters)
end

-- Never accept Strength.landing's optional max-distance default on an actual catch.
function Pools.confirm(a)
    assert(type(a)=="table" and type(a.landedMeters)=="number" and type(a.startStrength)=="number",
        "Missing confirmed landing or starting strength")
    local landing = Strength.landing(a.startStrength,a.landedMeters)
    assert(a.stage==nil or a.stage==landing.biome, "Stale biome on server attempt")
    return landing
end

function Pools.multiplier(stage,meters)
    assert(Pools.at(meters)==stage,"Species and confirmed landing disagree")
    if stage==11 then return 2^math.floor((meters-100000)/50000) end
    return 1
end

-- Per-fish minimum, before entitlements. Within The Void keep the eight existing bonuses.
function Pools.minimum(meters)
    local stage=Pools.at(meters)
    local minimum=limits[stage].floor
    if stage==11 then return Cash.mulSmall(minimum,Pools.multiplier(stage,meters)) end
    return minimum
end

function Pools.check(id,meters)
    local fish=assert(byId[id],"Unknown income fish")
    assert(fish.stage==Pools.at(meters),"Fish is outside its exclusive depth pool")
    return fish
end

return table.freeze(Pools)
