--!strict
-- Equipment comes only from the saved purchase state. The player level has no tier ceiling.
local Strength = {}
local LIMIT = 2^52 - 1 -- preserve exact integer meters under the game's numeric representation
Strength.repSeconds = 1.5
local bars = {
    table.freeze({id=1, name="Driftwood Dock", price="0", strength=1, xp=10}),
    table.freeze({id=2, name="Coral Cove", price="250", strength=2, xp=14}),
    table.freeze({id=3, name="Volt Eel", price="80000", strength=3, xp=20}),
    table.freeze({id=4, name="Jade Serpent", price="40000000", strength=4, xp=28}),
    table.freeze({id=5, name="Suncrest", price="14000000000", strength=5, xp=40}),
    table.freeze({id=6, name="Frostfang", price="18000000000000", strength=7, xp=58}),
    table.freeze({id=7, name="Kraken Grip", price="12000000000000000", strength=10, xp=85}),
    table.freeze({id=8, name="Caldera Gate", price="12000000000000000000", strength=15, xp=125}),
    table.freeze({id=9, name="Trident Temple", price="150000000000000000000000", strength=23, xp=190}),
    table.freeze({id=10, name="Moonveil", price="720000000000000000000000000", strength=35, xp=290}),
    table.freeze({id=11, name="Stormwing", price="18000000000000000000000000000000", strength=58, xp=450}),
    table.freeze({id=12, name="Abyssal Maw", price="750000000000000000000000000000000000", strength=106, xp=700}),
    table.freeze({id=13, name="Angel’s Ascent", price="5250000000000000000000000000000000000", strength=185, xp=1100}),
    table.freeze({id=14, name="Starforged", price="60000000000000000000000000000000000000", strength=335, xp=1750}),
    table.freeze({id=15, name="Prism Sovereign", price="500000000000000000000000000000000000000000", strength=640, xp=2800}),
    table.freeze({id=16, name="Lantern Orchard", price="2000000000000000000000000000000000000000000", strength=1000, xp=4300}),
    table.freeze({id=17, name="Thunder Hive", price="20000000000000000000000000000000000000000000000", strength=1450, xp=6100}),
    table.freeze({id=18, name="Jade Carousel", price="200000000000000000000000000000000000000000000000000", strength=2050, xp=8500}),
    table.freeze({id=19, name="Aurora Clockwork", price="2000000000000000000000000000000000000000000000000000000", strength=2750, xp=11300}),
    table.freeze({id=20, name="Worldheart Bloom", price="20000000000000000000000000000000000000000000000000000000000", strength=3600, xp=14600}),
}
Strength.bars = table.freeze(bars)

-- These thresholds only affect the slam model.
local slamArt = {
    table.freeze({tier=1, at=0, slam="Breaker Bar"}),
    table.freeze({tier=2, at=25, slam="Coral Crush"}),
    table.freeze({tier=3, at=85, slam="Thunder Coil"}),
    table.freeze({tier=4, at=225, slam="Serpent Roar"}),
    table.freeze({tier=5, at=525, slam="Solar Flare"}),
    table.freeze({tier=6, at=1200, slam="Glacier Splitter"}),
    table.freeze({tier=7, at=2600, slam="Kraken Crash"}),
    table.freeze({tier=8, at=6000, slam="Magma Maul"}),
    table.freeze({tier=9, at=13000, slam="Poseidon’s Wrath"}),
    table.freeze({tier=10, at=30000, slam="Lunar Eclipse"}),
    table.freeze({tier=11, at=65000, slam="Tempest Breaker"}),
    table.freeze({tier=12, at=150000, slam="Void Devourer"}),
    table.freeze({tier=13, at=325000, slam="Seraph’s Call"}),
    table.freeze({tier=14, at=750000, slam="Nova Collapse"}),
    table.freeze({tier=15, at=1600000, slam="Ocean Ascendant"}),
}
Strength.slamArt = table.freeze(slamArt)
Strength.depths = table.freeze({0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000, 1000000, 2000000, 3000000, 4000000, 5000000, 6000000, 7000000, 8000000, 9000000, 10000000})
Strength.names = table.freeze({"Shallows", "Coral Kingdom", "Kelp Forest", "Twilight Zone", "Midnight Zone", "Sunken City", "The Abyss", "Volcanic Trench", "Ancient Ocean", "Atlantis", "The Void", "Cosmic Ocean", "Lanternwake", "Glass Orchard", "Thunderhead Reef", "Honeycomb Hollow", "Moonlit Carnival", "Jade Dragon Pass", "Clockwork Gulf", "Ribbon Aurora", "Blooming Eclipse", "The Worldheart"})
Strength.cosmic = table.freeze({650000, 1500000, 3200000})

local function whole(n: number, ceiling: number)
    assert(type(n) == "number" and n >= 0 and n <= ceiling and n % 1 == 0, "Out of range or fractional value")
end

local function highest(meters: number, thresholds: {number}): number
    for i = #thresholds, 1, -1 do
        if meters >= thresholds[i] then return i end
    end
    return 0
end

-- Only for optional Cosmic aquarium income boosts after a confirmed landing.
function Strength.eligible(actualRecordM: number): number
    whole(actualRecordM, 2^53 - 1)
    return highest(actualRecordM, Strength.cosmic)
end

-- Called only to select the slam cosmetic. No reference to the gym level or cash.
function Strength.slam(s: number)
    whole(s, LIMIT)
    for i = #slamArt, 2, -1 do
        if s >= slamArt[i].at then return slamArt[i] end
    end
    return slamArt[1]
end

function Strength.reach(s: number): number
    whole(s, LIMIT)
    return s * 2
end

function Strength.biome(meters: number): number
    whole(meters, 2^53 - 1)
    return highest(meters, Strength.depths)
end

-- Use server-measured landing depth where a short slam is possible.
-- No client-supplied distance, cash, ownership, or prior depth may determine reach.
function Strength.landing(s: number, meters: number?)
    local max = Strength.reach(s)
    local landed = if meters == nil then max else meters
    whole(landed, max)
    return { depth=landed, biome=Strength.biome(landed) }
end

-- Compatibility with older view(strength, chainIndex, ownedCosmicStage) calls.
-- The old middle argument is ignored even for profiles with obsolete purchases.
function Strength.view(s: number, _obsolete: number?, ownedStage: number?)
    local stage = ownedStage or 0
    whole(stage, #Strength.cosmic)
    local depth = Strength.reach(s)
    local biome = Strength.biome(depth)
    return {rawDepth=depth, rawBiome=biome, depth=depth, biome=biome,
        eligible=Strength.eligible(depth), applied=stage}
end

function Strength.needed(level: number): number
    whole(level, 2^53 - 1)
    assert(level >= 1, "Level starts at 1")
    local beyond = math.max(0, level - 7)
    local target = 120 + 80 * (level - 1) + 4 * beyond * beyond
    whole(target, 2^53 - 1) -- arithmetic safety, no equipment ceiling
    return target
end

function Strength.bar(id: number)
    whole(id, #bars)
    assert(id >= 1, "Missing purchased bar")
    return bars[id]
end

-- Pure math for a server-approved rep. No equipment lookup by level or Strength.
function Strength.gain(barId: number, multiplier: number)
    assert(multiplier == 1 or multiplier == 2, "Invalid workout entitlement")
    local gear = Strength.bar(barId)
    return gear.strength * multiplier, gear.xp * multiplier
end

function Strength.complete(s: number, level: number, xp: number, barId: number, multiplier: number)
    local ds, dx = Strength.gain(barId, multiplier)
    local needed = Strength.needed(level)
    whole(s + ds, LIMIT)
    whole(s, LIMIT)
    whole(xp, needed - 1)
    local progress = xp + dx
    while progress >= needed do
        progress -= needed
        level += 1
        needed = Strength.needed(level)
    end
    return s + ds, level, progress
end

return table.freeze(Strength)
