--!strict
-- Equipment comes only from the saved purchase state. The player level has no tier ceiling.
local Strength = {}
local LIMIT = 2^52 - 1 -- preserve exact integer meters under the game's numeric representation
Strength.repSeconds = 0.6 -- phase 10b: automatic training, one server-timed rep every 0.6 s (the animation, the pop and the UI follow it)
-- Phase 12 (the Ocean-Economy kit; the owner chose "Fast reps, kit pacing"): the bars below give
-- their Strength and XP per KIT rep of kitRepSeconds (1.5 s). The server still completes one rep
-- every repSeconds, and each of those fast reps is worth exactly pace.num / pace.den (2/5) of a kit
-- rep, so Strength and XP per second are the kit's: 5 fast reps = 2 kit reps = 3 s. The fifths
-- that are not a whole point yet are carried (saved as gym.carryS / gym.carryX, 0..den-1), never
-- rounded away: Strength.paced.
Strength.kitRepSeconds = 1.5
Strength.pace = table.freeze({num=2, den=5})
assert(math.abs(Strength.repSeconds * Strength.pace.den / Strength.pace.num - Strength.kitRepSeconds) < 1e-9, "The pace must turn the fast rep into the kit rep")
-- phase 10b, the x2 XP bonus: while training the server offers it every minGap .. maxGap seconds
-- (after the previous offer was claimed or ran out); the offer lives offerSeconds; a claim doubles
-- the XP (never the Strength) of the reps completed in the next boostSeconds.
Strength.bonus = table.freeze({minGap=7, maxGap=15, offerSeconds=4, boostSeconds=6, xp=2})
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
    -- Phase 30 (the owner's Frontier-Gym kit, Server/Strength.luau): five Beyond Cosmic bars, bought one
    -- after another like the rest (GymSession offers Strength.bars[barId + 1]). Their target waters are
    -- advertised only: no depth gate. Prices are exact digit strings (BigCash), never Luau numbers.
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
-- Phase 28 (the owner's Beyond Cosmic kit, Server/Strength.luau): ten more biomes after Cosmic Ocean.
-- Each starts at the exact metre shown (the previous one ends one metre earlier); Cosmic Ocean now
-- covers 500,000 .. 999,999 m and The Worldheart continues past 10,000,000 m. Reach is unchanged
-- (2 m per Strength, no cap). Old saved catches keep the map they were caught on (Income).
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
-- Both results are per KIT rep (kitRepSeconds of training), the workout multiplier applied once.
-- xpBonus: nil | 1, or Strength.bonus.xp while the server's x2 XP boost runs. XP only.
function Strength.gain(barId: number, multiplier: number, xpBonus: number?)
    assert(multiplier == 1 or multiplier == 2, "Invalid workout entitlement")
    assert(xpBonus == nil or xpBonus == 1 or xpBonus == Strength.bonus.xp, "Invalid XP bonus")
    local gear = Strength.bar(barId)
    return gear.strength * multiplier, gear.xp * multiplier * (xpBonus or 1)
end

-- One whole KIT rep (the kit's own function: the kit's proofs and tables are in these).
function Strength.complete(s: number, level: number, xp: number, barId: number, multiplier: number, xpBonus: number?)
    local ds, dx = Strength.gain(barId, multiplier, xpBonus)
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

-- Strength and XP one minute of training gives on a bar (60 / kitRepSeconds = 40 kit reps, which
-- is 100 fast reps x 2/5). Exact whole numbers; the x2 XP bonus is not included.
function Strength.perMinute(barId: number, multiplier: number)
    local ds, dx = Strength.gain(barId, multiplier)
    local reps = 60 / Strength.kitRepSeconds
    whole(reps, 60)
    return ds * reps, dx * reps
end

-- ONE FAST REP of the server (every repSeconds), the only function that awards training.
-- carry += kit gain x multiplier x pace.num (XP also x the bonus), award floor(carry / pace.den),
-- keep carry % pace.den. carryS / carryX: the saved fifths, whole numbers 0 .. pace.den - 1 (nil = 0).
-- Returns strength, level, xp, carryS, carryX, and the whole Strength and XP THIS rep gave.
function Strength.paced(s: number, level: number, xp: number, barId: number, multiplier: number, xpBonus: number?, carryS: number?, carryX: number?)
    local num, den = Strength.pace.num, Strength.pace.den
    local heldS = if carryS == nil then 0 else carryS
    local heldX = if carryX == nil then 0 else carryX
    whole(heldS, den - 1)
    whole(heldX, den - 1)
    local ks, kx = Strength.gain(barId, multiplier, xpBonus)
    local fifthsS = heldS + ks * num
    local fifthsX = heldX + kx * num
    local ds, dx = math.floor(fifthsS / den), math.floor(fifthsX / den)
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
    return s + ds, level, progress, fifthsS % den, fifthsX % den, ds, dx
end

return table.freeze(Strength)
