--!nonstrict
-- LIFT THE OCEAN! / Catalog: pure data generated from the owner's design files
-- (Mythic Tides creature index, Tidefit equipment progression). No Instances, no logic.
-- Model keys match ReplicatedStorage.OceanAssets.{Creatures,Pull,Slam}; image keys match AssetIds.

local Catalog = {}

-- 15 equipment levels. `at` = Strength needed for the slam bar (it upgrades by itself).
-- `xp` = Strength gained per pull-up on that level's station. `price` = cash to buy the station.
Catalog.levels = {
	{ level = 1, at = 0, xp = 5, price = 0, pull = "Driftwood Dock", slam = "Breaker Bar", impact = "Ripples", theme = "Driftwood", accent = "5BEEFF", alt = "2887FC", pullModel = "pull_01", slamModel = "slam_01" },
	{ level = 2, at = 25, xp = 10, price = 100, pull = "Coral Cove", slam = "Coral Crush", impact = "Coral bloom", theme = "Coral", accent = "FF789D", alt = "FF336D", pullModel = "pull_02", slamModel = "slam_02" },
	{ level = 3, at = 85, xp = 20, price = 350, pull = "Volt Eel", slam = "Thunder Coil", impact = "Chain lightning", theme = "Electric", accent = "FFEB26", alt = "2AB5FF", pullModel = "pull_03", slamModel = "slam_03" },
	{ level = 4, at = 225, xp = 40, price = 1200, pull = "Jade Serpent", slam = "Serpent Roar", impact = "Jade spiral", theme = "Jade", accent = "54FF8C", alt = "0DFAC7", pullModel = "pull_04", slamModel = "slam_04" },
	{ level = 5, at = 525, xp = 75, price = 4000, pull = "Suncrest", slam = "Solar Flare", impact = "Solar burst", theme = "Sun", accent = "FFE546", alt = "FF8428", pullModel = "pull_05", slamModel = "slam_05" },
	{ level = 6, at = 1200, xp = 140, price = 14000, pull = "Frostfang", slam = "Glacier Splitter", impact = "Ice spikes", theme = "Glacial", accent = "B4F9FF", alt = "0DA6FF", pullModel = "pull_06", slamModel = "slam_06" },
	{ level = 7, at = 2600, xp = 260, price = 48000, pull = "Kraken Grip", slam = "Kraken Crash", impact = "Tentacle surge", theme = "Kraken", accent = "E882FF", alt = "881EFF", pullModel = "pull_07", slamModel = "slam_07" },
	{ level = 8, at = 6000, xp = 500, price = 160000, pull = "Caldera Gate", slam = "Magma Maul", impact = "Lava crown", theme = "Volcanic", accent = "FFAF20", alt = "FF2720", pullModel = "pull_08", slamModel = "slam_08" },
	{ level = 9, at = 13000, xp = 950, price = 550000, pull = "Trident Temple", slam = "Poseidon's Wrath", impact = "Tidal crown", theme = "Atlantis", accent = "33FFF7", alt = "60B7FF", pullModel = "pull_09", slamModel = "slam_09" },
	{ level = 10, at = 30000, xp = 1800, price = 1900000, pull = "Moonveil", slam = "Lunar Eclipse", impact = "Eclipse rings", theme = "Lunar", accent = "CFABFF", alt = "7475FF", pullModel = "pull_10", slamModel = "slam_10" },
	{ level = 11, at = 65000, xp = 3400, price = 6500000, pull = "Stormwing", slam = "Tempest Breaker", impact = "Thunder vortex", theme = "Tempest", accent = "48E6FF", alt = "9551FF", pullModel = "pull_11", slamModel = "slam_11" },
	{ level = 12, at = 150000, xp = 6500, price = 22000000, pull = "Abyssal Maw", slam = "Void Devourer", impact = "Black hole", theme = "Abyssal", accent = "FF377E", alt = "902AFF", pullModel = "pull_12", slamModel = "slam_12" },
	{ level = 13, at = 325000, xp = 12500, price = 75000000, pull = "Angel's Ascent", slam = "Seraph's Call", impact = "Halo fall", theme = "Heaven", accent = "FFEE85", alt = "8CFFFF", pullModel = "pull_13", slamModel = "slam_13" },
	{ level = 14, at = 750000, xp = 24000, price = 260000000, pull = "Starforged", slam = "Nova Collapse", impact = "Supernova", theme = "Cosmic", accent = "EC64FF", alt = "58ACFF", pullModel = "pull_14", slamModel = "slam_14" },
	{ level = 15, at = 1600000, xp = 50000, price = 900000000, pull = "Prism Sovereign", slam = "Ocean Ascendant", impact = "Prism tsunami", theme = "Prismatic", accent = "4FFFFF", alt = "FF54DD", pullModel = "pull_15", slamModel = "slam_15" },
}

-- 12 ocean zones. `depth` = metres needed to reach it, `rate` = income multiplier.
Catalog.zones = {
	{ id = "Shallows", name = "Shallows", depth = 0, rate = 1, playable = true },
	{ id = "Coral", name = "Coral Kingdom", depth = 50, rate = 3, playable = true },
	{ id = "Kelp", name = "Kelp Forest", depth = 200, rate = 8, playable = true },
	{ id = "Twilight", name = "Twilight Zone", depth = 500, rate = 18, playable = true },
	{ id = "Midnight", name = "Midnight Zone", depth = 1000, rate = 40, playable = true },
	{ id = "Sunken", name = "Sunken City", depth = 2500, rate = 90, playable = true },
	{ id = "Abyss", name = "The Abyss", depth = 5000, rate = 210, playable = true },
	{ id = "Volcanic", name = "Volcanic Trench", depth = 10000, rate = 500, playable = true },
	{ id = "Ancient", name = "Ancient Ocean", depth = 25000, rate = 1200, playable = true },
	{ id = "Atlantis", name = "Atlantis", depth = 50000, rate = 3000, playable = true },
	{ id = "Void", name = "The Void", depth = 100000, rate = 7500, playable = true },
	{ id = "Cosmic", name = "Cosmic Ocean", depth = 500000, rate = 20000, playable = true },
}

-- 72 creatures, six per zone. id = model key = icon key ("creature/<id>").
-- (phase 17) RARITY BELONGS TO THE COPY, NOT TO THE SPECIES: every species can be caught as any of the
-- six rarities (the server rolls the species first, 1 in 6 of the landing's zone, then the rarity).
-- `tier`, `rate`, `cube` and `span` below are the species' LEGACY values only: what an old save's
-- copy is labelled with and what an old caller that passes no rarity gets. Nothing on screen may read
-- a copy's rarity, colour, size or income from them: use the copy's own tier (Result.tier, a tank
-- row's tier) with Catalog.tierCube / FishFactory, and Cash.baseFor(id, tierName) for a base rate.
Catalog.creatures = {
	{ number = 1, id = "01-Sunstar-Koi", name = "Sunstar Koi", nickname = "Sunny", zone = "Shallows", tier = 1, rate = 1, cube = 3.0, span = 5, glow = "FFD138" },
	{ number = 2, id = "02-Firefly-Clownfox", name = "Firefly Clownfox", nickname = "Buttons", zone = "Shallows", tier = 2, rate = 2, cube = 3.4, span = 9, glow = "00EFFF" },
	{ number = 3, id = "03-Thunderpuff", name = "Thunderpuff", nickname = "Puffin", zone = "Shallows", tier = 3, rate = 4, cube = 3.8, span = 18, glow = "00EFFF" },
	{ number = 4, id = "04-Lotus-Isle-Turtle", name = "Lotus Isle Turtle", nickname = "Clover", zone = "Shallows", tier = 4, rate = 9, cube = 4.4, span = 33, glow = "21EECB" },
	{ number = 5, id = "05-Dawnbreaker-Marlin", name = "Dawnbreaker Marlin", nickname = "Skipper", zone = "Shallows", tier = 5, rate = 20, cube = 5.0, span = 55, glow = "00EFFF" },
	{ number = 6, id = "06-Pearlclaw-Titan", name = "Pearlclaw Titan", nickname = "Blush", zone = "Shallows", tier = 6, rate = 50, cube = 5.8, span = 84, glow = "FF38A2" },
	{ number = 7, id = "07-Moonbow-Tang", name = "Moonbow Tang", nickname = "Indigo", zone = "Coral", tier = 1, rate = 3, cube = 3.0, span = 5, glow = "F454FF" },
	{ number = 8, id = "08-Rosefin-Hippocamp", name = "Rosefin Hippocamp", nickname = "Twirl", zone = "Coral", tier = 2, rate = 6, cube = 3.4, span = 9, glow = "00EFFF" },
	{ number = 9, id = "09-Daybreak-Manta", name = "Daybreak Manta", nickname = "Glider", zone = "Coral", tier = 3, rate = 12, cube = 3.8, span = 18, glow = "FFD138" },
	{ number = 10, id = "10-Boltjaw-Hammerhead", name = "Boltjaw Hammerhead", nickname = "Bonk", zone = "Coral", tier = 4, rate = 27, cube = 4.4, span = 34, glow = "00EFFF" },
	{ number = 11, id = "11-Prism-Bell-Empress", name = "Prism Bell Empress", nickname = "Queenie", zone = "Coral", tier = 5, rate = 60, cube = 5.0, span = 57, glow = "FF75F3" },
	{ number = 12, id = "12-Crownreef-Wyrm", name = "Crownreef Wyrm", nickname = "Sprig", zone = "Coral", tier = 6, rate = 150, cube = 5.8, span = 87, glow = "09EFD3" },
	{ number = 13, id = "13-Jade-Whiskercat", name = "Jade Whiskercat", nickname = "Moss", zone = "Kelp", tier = 1, rate = 8, cube = 3.0, span = 5, glow = "C6FF26" },
	{ number = 14, id = "14-Sunseed-Otter", name = "Sunseed Otter", nickname = "Pockets", zone = "Kelp", tier = 2, rate = 16, cube = 3.4, span = 9, glow = "FF944B" },
	{ number = 15, id = "15-Thornspine-Eel", name = "Thornspine Eel", nickname = "Pickle", zone = "Kelp", tier = 3, rate = 32, cube = 3.8, span = 19, glow = "00DD7F" },
	{ number = 16, id = "16-Petalbloom-Kirin", name = "Petalbloom Kirin", nickname = "Willow", zone = "Kelp", tier = 4, rate = 72, cube = 4.4, span = 35, glow = "00DD7F" },
	{ number = 17, id = "17-Cinderbloom-Kraken", name = "Cinderbloom Kraken", nickname = "Rusty", zone = "Kelp", tier = 5, rate = 160, cube = 5.0, span = 59, glow = "FF7F19" },
	{ number = 18, id = "18-Wildtide-Stag", name = "Wildtide Stag", nickname = "Fern", zone = "Kelp", tier = 6, rate = 400, cube = 5.8, span = 90, glow = "3BFFAC" },
	{ number = 19, id = "19-Stardrop-Sprite", name = "Stardrop Sprite", nickname = "Wick", zone = "Twilight", tier = 1, rate = 18, cube = 3.0, span = 6, glow = "A248FF" },
	{ number = 20, id = "20-Glacier-Chick", name = "Glacier Chick", nickname = "Chip", zone = "Twilight", tier = 2, rate = 36, cube = 3.4, span = 10, glow = "1068FF" },
	{ number = 21, id = "21-Moonveil-Jelly", name = "Moonveil Jelly", nickname = "Luma", zone = "Twilight", tier = 3, rate = 72, cube = 3.8, span = 21, glow = "FFA4DB" },
	{ number = 22, id = "22-Silkfin-Kirin", name = "Silkfin Kirin", nickname = "Ribbons", zone = "Twilight", tier = 4, rate = 162, cube = 4.4, span = 39, glow = "63FFC3" },
	{ number = 23, id = "23-Starspell-Squid", name = "Starspell Squid", nickname = "Inks", zone = "Twilight", tier = 5, rate = 360, cube = 5.0, span = 66, glow = "07F6FF" },
	{ number = 24, id = "24-Daybreak-Griffin", name = "Daybreak Griffin", nickname = "Sunset", zone = "Twilight", tier = 6, rate = 900, cube = 5.8, span = 101, glow = "FF882A" },
	{ number = 25, id = "25-Voltjaw-Whelp", name = "Voltjaw Whelp", nickname = "Nibble", zone = "Midnight", tier = 1, rate = 40, cube = 3.0, span = 6, glow = "63FFC3" },
	{ number = 26, id = "26-Dreamtide-Dumbo", name = "Dreamtide Dumbo", nickname = "Dumpling", zone = "Midnight", tier = 2, rate = 80, cube = 3.4, span = 11, glow = "07F6FF" },
	{ number = 27, id = "27-Lantern-Lynx", name = "Lantern Lynx", nickname = "Flicker", zone = "Midnight", tier = 3, rate = 160, cube = 3.8, span = 22, glow = "FF329D" },
	{ number = 28, id = "28-Rift-Hydra", name = "Rift Hydra", nickname = "Gulp", zone = "Midnight", tier = 4, rate = 360, cube = 4.4, span = 41, glow = "FF329D" },
	{ number = 29, id = "29-Shatterglass-Orca", name = "Shatterglass Orca", nickname = "Prism", zone = "Midnight", tier = 5, rate = 800, cube = 5.0, span = 68, glow = "FFF9E7" },
	{ number = 30, id = "30-Eclipse-Sunwolf", name = "Eclipse Sunwolf", nickname = "Sol", zone = "Midnight", tier = 6, rate = 2000, cube = 5.8, span = 105, glow = "FFF043" },
	{ number = 31, id = "31-Opalglass-Koi", name = "Opalglass Koi", nickname = "Mosaic", zone = "Sunken", tier = 1, rate = 90, cube = 3.0, span = 6, glow = "63FFC3" },
	{ number = 32, id = "32-Crown-Hermit", name = "Crown Hermit", nickname = "Penny", zone = "Sunken", tier = 2, rate = 180, cube = 3.4, span = 11, glow = "FF329D" },
	{ number = 33, id = "33-Chorus-Cherub", name = "Chorus Cherub", nickname = "Chime", zone = "Sunken", tier = 3, rate = 360, cube = 3.8, span = 23, glow = "07F6FF" },
	{ number = 34, id = "34-Vault-Gargoyle", name = "Vault Gargoyle", nickname = "Slate", zone = "Sunken", tier = 4, rate = 810, cube = 4.4, span = 42, glow = "07F6FF" },
	{ number = 35, id = "35-Citadel-Turtle", name = "Citadel Turtle", nickname = "Steeple", zone = "Sunken", tier = 5, rate = 1800, cube = 5.0, span = 70, glow = "1068FF" },
	{ number = 36, id = "36-Clocktide-Sovereign", name = "Clocktide Sovereign", nickname = "Tock", zone = "Sunken", tier = 6, rate = 4500, cube = 5.8, span = 108, glow = "07F6FF" },
	{ number = 37, id = "37-Bubble-Sprite", name = "Bubble Sprite", nickname = "Dewdrop", zone = "Abyss", tier = 1, rate = 210, cube = 3.0, span = 7, glow = "E388FF" },
	{ number = 38, id = "38-Veilfin-Phantom", name = "Veilfin Phantom", nickname = "Whisper", zone = "Abyss", tier = 2, rate = 420, cube = 3.4, span = 12, glow = "29FFCB" },
	{ number = 39, id = "39-Nightfire-Angler", name = "Nightfire Angler", nickname = "Ember", zone = "Abyss", tier = 3, rate = 840, cube = 3.8, span = 25, glow = "FA1455" },
	{ number = 40, id = "40-Thunder-Sawhorn", name = "Thunder Sawhorn", nickname = "Chisel", zone = "Abyss", tier = 4, rate = 1890, cube = 4.4, span = 46, glow = "FFF285" },
	{ number = 41, id = "41-Gilded-Megalodon", name = "Gilded Megalodon", nickname = "Chomp", zone = "Abyss", tier = 5, rate = 4200, cube = 5.0, span = 78, glow = "00FFF9" },
	{ number = 42, id = "42-Abyss-Ape", name = "Abyss Ape", nickname = "Rumble", zone = "Abyss", tier = 6, rate = 10500, cube = 5.8, span = 119, glow = "10FF93" },
	{ number = 43, id = "43-Spark-Shrimp", name = "Spark Shrimp", nickname = "Pepper", zone = "Volcanic", tier = 1, rate = 500, cube = 3.0, span = 7, glow = "FFF285" },
	{ number = 44, id = "44-Volcano-Claw", name = "Volcano Claw", nickname = "Crumble", zone = "Volcanic", tier = 2, rate = 1000, cube = 3.4, span = 13, glow = "FF4219" },
	{ number = 45, id = "45-Cindercoil-Wyrm", name = "Cindercoil Wyrm", nickname = "Sizzle", zone = "Volcanic", tier = 3, rate = 2000, cube = 3.8, span = 26, glow = "FF8800" },
	{ number = 46, id = "46-Phoenix-Squid", name = "Phoenix Squid", nickname = "Smokey", zone = "Volcanic", tier = 4, rate = 4500, cube = 4.4, span = 48, glow = "FFAC12" },
	{ number = 47, id = "47-Sunforge-Orca", name = "Sunforge Orca", nickname = "Onyx", zone = "Volcanic", tier = 5, rate = 10000, cube = 5.0, span = 80, glow = "FF8800" },
	{ number = 48, id = "48-Caldera-Lion", name = "Caldera Lion", nickname = "Magma", zone = "Volcanic", tier = 6, rate = 25000, cube = 5.8, span = 122, glow = "FF8800" },
	{ number = 49, id = "49-Aurora-Trilobite", name = "Aurora Trilobite", nickname = "Pebble", zone = "Ancient", tier = 1, rate = 1200, cube = 3.0, span = 7, glow = "29FFCB" },
	{ number = 50, id = "50-Spiral-Seer", name = "Spiral Seer", nickname = "Spiral", zone = "Ancient", tier = 2, rate = 2400, cube = 3.4, span = 13, glow = "FF2AA4" },
	{ number = 51, id = "51-Jade-Ironjaw", name = "Jade Ironjaw", nickname = "Crunch", zone = "Ancient", tier = 3, rate = 4800, cube = 3.8, span = 27, glow = "00DDFB" },
	{ number = 52, id = "52-Snowbloom-Spirit", name = "Snowbloom Spirit", nickname = "Stretch", zone = "Ancient", tier = 4, rate = 10800, cube = 4.4, span = 49, glow = "00DDFB" },
	{ number = 53, id = "53-Glacier-Mosasaur", name = "Glacier Mosasaur", nickname = "Fang", zone = "Ancient", tier = 5, rate = 24000, cube = 5.0, span = 82, glow = "00DDFB" },
	{ number = 54, id = "54-Frostback-Fenrir", name = "Frostback Fenrir", nickname = "Rex", zone = "Ancient", tier = 6, rate = 60000, cube = 5.8, span = 126, glow = "00DDFB" },
	{ number = 55, id = "55-Pearlfoam-Unicorn", name = "Pearlfoam Unicorn", nickname = "Marbles", zone = "Atlantis", tier = 1, rate = 3000, cube = 3.0, span = 8, glow = "13FFAD" },
	{ number = 56, id = "56-Sunshield-Ray", name = "Sunshield Ray", nickname = "Buckler", zone = "Atlantis", tier = 2, rate = 6000, cube = 3.4, span = 14, glow = "14FDB7" },
	{ number = 57, id = "57-Stormfork-Narwhal", name = "Stormfork Narwhal", nickname = "Triton", zone = "Atlantis", tier = 3, rate = 12000, cube = 3.8, span = 29, glow = "04F4FF" },
	{ number = 58, id = "58-Solarflare-Lionfish", name = "Solarflare Lionfish", nickname = "Parade", zone = "Atlantis", tier = 4, rate = 27000, cube = 4.4, span = 53, glow = "FF7E16" },
	{ number = 59, id = "59-Gilded-Tide-Dragon", name = "Gilded Tide Dragon", nickname = "Midas", zone = "Atlantis", tier = 5, rate = 60000, cube = 5.0, span = 89, glow = "13FFAD" },
	{ number = 60, id = "60-Thronebreaker-Orca", name = "Thronebreaker Orca", nickname = "Royal", zone = "Atlantis", tier = 6, rate = 150000, cube = 5.8, span = 136, glow = "13FFAD" },
	{ number = 61, id = "61-Duskwing-Imp", name = "Duskwing Imp", nickname = "Smudge", zone = "Void", tier = 1, rate = 7500, cube = 3.0, span = 8, glow = "D936FF" },
	{ number = 62, id = "62-Moonwatch-Kraken", name = "Moonwatch Kraken", nickname = "Wink", zone = "Void", tier = 2, rate = 15000, cube = 3.4, span = 15, glow = "04F4FF" },
	{ number = 63, id = "63-Glasswing-Phantom", name = "Glasswing Phantom", nickname = "Gleam", zone = "Void", tier = 3, rate = 30000, cube = 3.8, span = 30, glow = "53FCFF" },
	{ number = 64, id = "64-Eclipse-Hammerhead", name = "Eclipse Hammerhead", nickname = "Halo", zone = "Void", tier = 4, rate = 67500, cube = 4.4, span = 55, glow = "FF2AC5" },
	{ number = 65, id = "65-Nighttide-Hydra", name = "Nighttide Hydra", nickname = "Trio", zone = "Void", tier = 5, rate = 150000, cube = 5.0, span = 91, glow = "FF2AC5" },
	{ number = 66, id = "66-Singularity-Wyrm", name = "Singularity Wyrm", nickname = "Orbit", zone = "Void", tier = 6, rate = 375000, cube = 5.8, span = 140, glow = "04F4FF" },
	{ number = 67, id = "67-Starwish-Bunnyfin", name = "Starwish Bunnyfin", nickname = "Wish", zone = "Cosmic", tier = 1, rate = 20000, cube = 3.0, span = 8, glow = "FFF786" },
	{ number = 68, id = "68-Saturn-Jellycat", name = "Saturn Jellycat", nickname = "Mooncake", zone = "Cosmic", tier = 2, rate = 40000, cube = 3.4, span = 15, glow = "FFB621" },
	{ number = 69, id = "69-Frostwing-Direwolf", name = "Frostwing Direwolf", nickname = "Aurora", zone = "Cosmic", tier = 3, rate = 80000, cube = 3.8, span = 30, glow = "04F4FF" },
	{ number = 70, id = "70-Meteor-Megalodon", name = "Meteor Megalodon", nickname = "Blaze", zone = "Cosmic", tier = 4, rate = 180000, cube = 4.4, span = 56, glow = "FF7E16" },
	{ number = 71, id = "71-Starlace-Kirin", name = "Starlace Kirin", nickname = "Twinkle", zone = "Cosmic", tier = 5, rate = 400000, cube = 5.0, span = 94, glow = "04F4FF" },
	{ number = 72, id = "72-Prismwake-Sovereign", name = "Prismwake Sovereign", nickname = "Cosmos", zone = "Cosmic", tier = 6, rate = 1000000, cube = 5.8, span = 143, glow = "04F4FF" },
}

-- (phase 17) Display data by the COPY's rarity (index = tier 1 Common .. 6 Secret).
Catalog.tierNames = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
-- edge of the catch cube (studs) of a Standard copy of that rarity. Phase 19: 3.0 x the rarity factor
-- of the one rarity-to-size curve (FishFactory owns the curve; these are the same numbers).
Catalog.tierCube = { 3.0, 3.54, 4.2, 5.04, 6.15, 7.8 }

-- a rarity given as a number (1..6) or as its name -> 1..6, nil when it is neither
function Catalog.tierIndex(tier)
	if type(tier) == "string" then
		for i, name in ipairs(Catalog.tierNames) do
			if name == tier then
				return i
			end
		end
	end
	local n = tonumber(tier)
	if n == nil or n ~= n then
		return nil
	end
	return math.clamp(math.floor(n + 0.5), 1, #Catalog.tierNames)
end

-- Equipment model facts (studs at scale 1, measured from the supplied models).
Catalog.pullModel = { barHeight = 7.204, barRadius = 0.18, postX = 3.48 } -- origin = floor centre, bar along X
Catalog.slamModel = { headX = 4.19, barRadius = 0.2 } -- origin = bar centre, bar along X

function Catalog.levelForStrength(strength)
	for i = #Catalog.levels, 2, -1 do
		if strength >= Catalog.levels[i].at then
			return i
		end
	end
	return 1
end

return Catalog
