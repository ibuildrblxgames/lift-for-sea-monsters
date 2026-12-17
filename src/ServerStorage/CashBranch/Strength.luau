--!strict
-- Pure progression math. Strength and meters are whole numbers. Cash uses BigCash separately.
local Strength = {}
local LIMIT = 2^52 - 1 -- 2 * strength must remain a safe integer.
local levels = {
    {tier=1, at=0, xp=5, pull="Driftwood Dock", slam="Breaker Bar"},
    {tier=2, at=25, xp=10, pull="Coral Cove", slam="Coral Crush"},
    {tier=3, at=85, xp=20, pull="Volt Eel", slam="Thunder Coil"},
    {tier=4, at=225, xp=40, pull="Jade Serpent", slam="Serpent Roar"},
    {tier=5, at=525, xp=75, pull="Suncrest", slam="Solar Flare"},
    {tier=6, at=1200, xp=140, pull="Frostfang", slam="Glacier Splitter"},
    {tier=7, at=2600, xp=260, pull="Kraken Grip", slam="Kraken Crash"},
    {tier=8, at=6000, xp=500, pull="Caldera Gate", slam="Magma Maul"},
    {tier=9, at=13000, xp=950, pull="Trident Temple", slam="Poseidon’s Wrath"},
    {tier=10, at=30000, xp=1800, pull="Moonveil", slam="Lunar Eclipse"},
    {tier=11, at=65000, xp=3400, pull="Stormwing", slam="Tempest Breaker"},
    {tier=12, at=150000, xp=6500, pull="Abyssal Maw", slam="Void Devourer"},
    {tier=13, at=325000, xp=12500, pull="Angel’s Ascent", slam="Seraph’s Call"},
    {tier=14, at=750000, xp=24000, pull="Starforged", slam="Nova Collapse"},
    {tier=15, at=1600000, xp=50000, pull="Prism Sovereign", slam="Ocean Ascendant"},
}
for _, row in ipairs(levels) do table.freeze(row) end
Strength.levels = table.freeze(levels)
Strength.depths = table.freeze({0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000})
Strength.names = table.freeze({"Shallows", "Coral Kingdom", "Kelp Forest", "Twilight Zone", "Midnight Zone", "Sunken City", "The Abyss", "Volcanic Trench", "Ancient Ocean", "Atlantis", "The Void", "Cosmic Ocean"})
Strength.cosmic = table.freeze({650000, 1500000, 3200000})

local function whole(n: number, ceiling: number)
    assert(type(n) == "number" and n >= 0 and n <= ceiling and n % 1 == 0, "Out of range or fractional value")
end

function Strength.level(s: number)
    whole(s, LIMIT)
    for i = #levels, 2, -1 do
        if s >= levels[i].at then return levels[i] end
    end
    return levels[1]
end

local function workout(multiplier: number?): number
    if multiplier == nil then return 1 end
    assert(multiplier == 1 or multiplier == 2, "Expected a 1x or 2x workout")
    return multiplier
end

-- Call once on a confirmed pull-up. A slam does not award XP.
function Strength.rep(s: number, multiplier: number?): (number, number)
    local gain = Strength.level(s).xp * workout(multiplier)
    whole(s + gain, LIMIT)
    return s + gain, gain
end

function Strength.repsToNext(s: number, multiplier: number?): number?
    local row = Strength.level(s)
    local gain = row.xp * workout(multiplier)
    if row.tier == #levels then return nil end
    return math.ceil((levels[row.tier + 1].at - s) / gain)
end

local function highest(meters: number, thresholds: {number}): number
    for i = #thresholds, 1, -1 do
        if meters >= thresholds[i] then return i end
    end
    return 0
end

-- Supply the best depth actually reached to test eligibility for a purchase.
function Strength.eligible(actualRecordM: number): number
    whole(actualRecordM, 2^53 - 1)
    return highest(actualRecordM, Strength.cosmic)
end

-- Pass the server's highest unlocked biome and purchased stage. Omitting maxChain previews uncapped reach.
function Strength.view(s: number, maxChain: number?, ownedStage: number?)
    whole(s, LIMIT)
    local cap = if maxChain == nil then #Strength.depths else maxChain
    local owned = if ownedStage == nil then 0 else ownedStage
    whole(cap, #Strength.depths)
    assert(cap >= 1, "Chain index starts at one")
    whole(owned, #Strength.cosmic)
    local rawDepth = 2 * s
    local nextGate = Strength.depths[cap + 1]
    local depth = if nextGate then math.min(rawDepth, nextGate - 1) else rawDepth
    return {
        rawDepth = rawDepth, rawBiome = highest(rawDepth, Strength.depths),
        depth = depth, biome = highest(depth, Strength.depths),
        eligible = Strength.eligible(depth), applied = owned,
    }
end

return table.freeze(Strength)
