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

-- 22 ocean zones (12, and 10 Beyond Cosmic since phase 28). `depth` = metres needed to reach it, `rate` = income multiplier (legacy).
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
	-- (phase 28) Beyond Cosmic: ten more zones (the owner's kit, Balance/Frontier.json). `rate` is the
	-- legacy column (unused by the economy). `frontier` = a Beyond Cosmic zone (stage 13..22).
	{ id = "Lanternwake", name = "Lanternwake", depth = 1000000, rate = 20000, playable = true, frontier = true },
	{ id = "Orchard", name = "Glass Orchard", depth = 2000000, rate = 20000, playable = true, frontier = true },
	{ id = "Thunderhead", name = "Thunderhead Reef", depth = 3000000, rate = 20000, playable = true, frontier = true },
	{ id = "Honeycomb", name = "Honeycomb Hollow", depth = 4000000, rate = 20000, playable = true, frontier = true },
	{ id = "Carnival", name = "Moonlit Carnival", depth = 5000000, rate = 20000, playable = true, frontier = true },
	{ id = "JadePass", name = "Jade Dragon Pass", depth = 6000000, rate = 20000, playable = true, frontier = true },
	{ id = "Clockwork", name = "Clockwork Gulf", depth = 7000000, rate = 20000, playable = true, frontier = true },
	{ id = "Aurora", name = "Ribbon Aurora", depth = 8000000, rate = 20000, playable = true, frontier = true },
	{ id = "Eclipse", name = "Blooming Eclipse", depth = 9000000, rate = 20000, playable = true, frontier = true },
	{ id = "Worldheart", name = "The Worldheart", depth = 10000000, rate = 20000, playable = true, frontier = true },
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

-- (phase 20) Expansion 01: 36 NEW species, three per zone, numbers 73..108, in the pack's roster order.
-- Kept OUT of Catalog.creatures on purpose (that list stays the 72, so nothing that loops over it
-- changes while the expansion switch, Config.expansionEnabled(), is off). A new species has NO legacy
-- rarity: there is no tier / rate / cube / span column. `model` = the model name under
-- ReplicatedStorage.OceanAssets.Creatures (= id), `kitId` = the pack's id (ReplicatedStorage.Ocean.Cash maps
-- both ways), `family` = the build brief's family word, `naturalSpan` = the pack's natural span in studs
-- (Data/CreatureSizes.json), width / height / length = the brief's Standard dimensions, `glow` / `palette`
-- = the brief's colours ("RRGGBB"). Catalog.find(id) looks up any of the 108.
Catalog.expansion = {
	{ number = 73, id = "73-Bubblebun", kitId = "exp1_bubblebun", name = "Bubblebun", nickname = "Bubblebun", zone = "Shallows", stage = 1, model = "73-Bubblebun", family = "slug", naturalSpan = 2.4, width = 1.5, height = 2.2, length = 2.4, glow = "8DD5ED", palette = { "FFF1D6", "A4E8D3", "8DD5ED", "E3A8ED" }, expansion = true },
	{ number = 74, id = "74-Mango-Snapper", kitId = "exp1_mango_snapper", name = "Mango Snapper", nickname = "Mango", zone = "Shallows", stage = 1, model = "74-Mango-Snapper", family = "fish", naturalSpan = 4.5, width = 2.4, height = 2.6, length = 4.5, glow = "FF982B", palette = { "FF982B", "FFCE52", "9DD943", "58D1D9" }, expansion = true },
	{ number = 75, id = "75-Pinwheel-Puff", kitId = "exp1_pinwheel_puff", name = "Pinwheel Puff", nickname = "Pinwheel", zone = "Shallows", stage = 1, model = "75-Pinwheel-Puff", family = "puffer", naturalSpan = 4, width = 4, height = 3.6, length = 3.8, glow = "FBD35A", palette = { "80D5EE", "D971D5", "FBD35A", "A6EFDF" }, expansion = true },
	{ number = 76, id = "76-Rosette-Ray", kitId = "exp1_rosette_ray", name = "Rosette Ray", nickname = "Rosette", zone = "Coral", stage = 2, model = "76-Rosette-Ray", family = "ray", naturalSpan = 6.5, width = 6.5, height = 1.6, length = 5, glow = "EF8CBD", palette = { "EF8CBD", "F9C2DA", "9BE7CB", "EDBF55" }, expansion = true },
	{ number = 77, id = "77-Bellreef-Crab", kitId = "exp1_bellreef_crab", name = "Bellreef Crab", nickname = "Bellreef", zone = "Coral", stage = 2, model = "77-Bellreef-Crab", family = "crab", naturalSpan = 5, width = 5, height = 4.3, length = 4.7, glow = "F6D16A", palette = { "49BCBE", "B39CEB", "F6D16A", "F6EFE3" }, expansion = true },
	{ number = 78, id = "78-Crowncoral-Colossus", kitId = "exp1_crowncoral_colossus", name = "Crowncoral Colossus", nickname = "Crowncoral", zone = "Coral", stage = 2, model = "78-Crowncoral-Colossus", family = "guardian", naturalSpan = 18, width = 11, height = 9, length = 18, glow = "57C7CD", palette = { "57C7CD", "FFF0DA", "F69BBD", "EEC757" }, expansion = true },
	{ number = 79, id = "79-Fernfin-Fox", kitId = "exp1_fernfin_fox", name = "Fernfin Fox", nickname = "Fernfin", zone = "Kelp", stage = 3, model = "79-Fernfin-Fox", family = "fox", naturalSpan = 7, width = 4, height = 6.5, length = 7, glow = "168F66", palette = { "168F66", "82DFDA", "E8F4DD", "E8C858" }, expansion = true },
	{ number = 80, id = "80-Lanternleaf-Moth", kitId = "exp1_lanternleaf_moth", name = "Lanternleaf Moth", nickname = "Lanternleaf", zone = "Kelp", stage = 3, model = "80-Lanternleaf-Moth", family = "moth", naturalSpan = 8, width = 8, height = 3.8, length = 5.2, glow = "F5CB58", palette = { "A5DE68", "D8F4BB", "F5CB58", "7ADDC9" }, expansion = true },
	{ number = 81, id = "81-Rootjaw-Grazer", kitId = "exp1_rootjaw_grazer", name = "Rootjaw Grazer", nickname = "Rootjaw", zone = "Kelp", stage = 3, model = "81-Rootjaw-Grazer", family = "grazer", naturalSpan = 24, width = 13, height = 12, length = 24, glow = "C4DC65", palette = { "4FABA1", "77A93B", "C4DC65", "F7E8C8" }, expansion = true },
	{ number = 82, id = "82-Velveteen-Nautilus", kitId = "exp1_velveteen_nautilus", name = "Velveteen Nautilus", nickname = "Velveteen", zone = "Twilight", stage = 4, model = "82-Velveteen-Nautilus", family = "nautilus", naturalSpan = 6, width = 4, height = 6, length = 6, glow = "EAB85B", palette = { "393C87", "9560D3", "EAB85B", "CAB9EE" }, expansion = true },
	{ number = 83, id = "83-Moonribbon-Eel", kitId = "exp1_moonribbon_eel", name = "Moonribbon Eel", nickname = "Moonribbon", zone = "Twilight", stage = 4, model = "83-Moonribbon-Eel", family = "eel", naturalSpan = 14, width = 2.8, height = 4, length = 14, glow = "EED568", palette = { "7365CA", "C6ADF1", "EED568", "DE8ACD" }, expansion = true },
	{ number = 84, id = "84-Dreambell-Leviathan", kitId = "exp1_dreambell_leviathan", name = "Dreambell Leviathan", nickname = "Dreambell", zone = "Twilight", stage = 4, model = "84-Dreambell-Leviathan", family = "jelly", naturalSpan = 22, width = 22, height = 18, length = 16, glow = "83E5ED", palette = { "B795EC", "83E5ED", "D6C5F4", "EACE84" }, expansion = true },
	{ number = 85, id = "85-Lanternjaw-Gecko", kitId = "exp1_lanternjaw_gecko", name = "Lanternjaw Gecko", nickname = "Lanternjaw", zone = "Midnight", stage = 5, model = "85-Lanternjaw-Gecko", family = "gecko", naturalSpan = 7, width = 5, height = 3.6, length = 7, glow = "29D8F3", palette = { "1E3972", "29D8F3", "6A89D7", "FFC767" }, expansion = true },
	{ number = 86, id = "86-Nightglass-Cuttle", kitId = "exp1_nightglass_cuttle", name = "Nightglass Cuttle", nickname = "Nightglass", zone = "Midnight", stage = 5, model = "86-Nightglass-Cuttle", family = "cuttle", naturalSpan = 12, width = 7, height = 5, length = 12, glow = "34DDE8", palette = { "161A37", "34DDE8", "B773DF", "F5BF55" }, expansion = true },
	{ number = 87, id = "87-Cathedral-Eel", kitId = "exp1_cathedral_eel", name = "Cathedral Eel", nickname = "Cathedral", zone = "Midnight", stage = 5, model = "87-Cathedral-Eel", family = "eel", naturalSpan = 42, width = 8, height = 17, length = 42, glow = "207BBD", palette = { "152F68", "207BBD", "EBC561", "6AE9F7" }, expansion = true },
	{ number = 88, id = "88-Coinback-Cockle", kitId = "exp1_coinback_cockle", name = "Coinback Cockle", nickname = "Coinback", zone = "Sunken", stage = 6, model = "88-Coinback-Cockle", family = "clam", naturalSpan = 5, width = 5, height = 4.4, length = 4.5, glow = "F0CC67", palette = { "F0CC67", "5BC9C3", "FCF1D8", "8EADF0" }, expansion = true },
	{ number = 89, id = "89-Mosaic-Seahound", kitId = "exp1_mosaic_seahound", name = "Mosaic Seahound", nickname = "Mosaic", zone = "Sunken", stage = 6, model = "89-Mosaic-Seahound", family = "hound", naturalSpan = 14, width = 6, height = 6.5, length = 14, glow = "E9BD57", palette = { "E8F2E4", "57D1C6", "E9BD57", "DF7EBD" }, expansion = true },
	{ number = 90, id = "90-Harpfin-Guardian", kitId = "exp1_harpfin_guardian", name = "Harpfin Guardian", nickname = "Harpfin", zone = "Sunken", stage = 6, model = "90-Harpfin-Guardian", family = "ray", naturalSpan = 30, width = 30, height = 9, length = 22, glow = "E7BE59", palette = { "F1F0DC", "E7BE59", "55CCBF", "61B7DC" }, expansion = true },
	{ number = 91, id = "91-Pip-Abyssal", kitId = "exp1_pip_abyssal", name = "Pip Abyssal", nickname = "Pip", zone = "Abyss", stage = 7, model = "91-Pip-Abyssal", family = "star", naturalSpan = 3, width = 3, height = 1.5, length = 2.8, glow = "39E0EE", palette = { "173B72", "39E0EE", "9986DE", "C3B6F4" }, expansion = true },
	{ number = 92, id = "92-Riftcrest-Scorpion", kitId = "exp1_riftcrest_scorpion", name = "Riftcrest Scorpion", nickname = "Riftcrest", zone = "Abyss", stage = 7, model = "92-Riftcrest-Scorpion", family = "scorpion", naturalSpan = 17, width = 10, height = 12, length = 17, glow = "43DDF2", palette = { "5351B7", "F2E9DC", "43DDF2", "8E63DC" }, expansion = true },
	{ number = 93, id = "93-Maw-Of-The-Trench", kitId = "exp1_maw_of_the_trench", name = "Maw of the Trench", nickname = "Maw", zone = "Abyss", stage = 7, model = "93-Maw-Of-The-Trench", family = "whale", naturalSpan = 64, width = 32, height = 28, length = 64, glow = "50DFF7", palette = { "15265E", "2B64A3", "50DFF7", "F1C454" }, expansion = true },
	{ number = 94, id = "94-Ember-Dumpling", kitId = "exp1_ember_dumpling", name = "Ember Dumpling", nickname = "Ember", zone = "Volcanic", stage = 8, model = "94-Ember-Dumpling", family = "snail", naturalSpan = 3.6, width = 3.4, height = 3.6, length = 3.5, glow = "FE8C32", palette = { "343044", "FE8C32", "F4C35C", "705978" }, expansion = true },
	{ number = 95, id = "95-Forgefin-Ram", kitId = "exp1_forgefin_ram", name = "Forgefin Ram", nickname = "Forgefin", zone = "Volcanic", stage = 8, model = "95-Forgefin-Ram", family = "ram", naturalSpan = 18, width = 11, height = 10, length = 18, glow = "FFAA37", palette = { "342C42", "B97941", "FFAA37", "795063" }, expansion = true },
	{ number = 96, id = "96-Caldera-Basilisk", kitId = "exp1_caldera_basilisk", name = "Caldera Basilisk", nickname = "Caldera", zone = "Volcanic", stage = 8, model = "96-Caldera-Basilisk", family = "basilisk", naturalSpan = 42, width = 18, height = 16, length = 42, glow = "FCB53D", palette = { "282B43", "FCB53D", "E46636", "785C76" }, expansion = true },
	{ number = 97, id = "97-Opal-Anomalocaris", kitId = "exp1_opal_anomalocaris", name = "Opal Anomalocaris", nickname = "Opal", zone = "Ancient", stage = 9, model = "97-Opal-Anomalocaris", family = "shrimp", naturalSpan = 9, width = 6, height = 4, length = 9, glow = "E0AE8D", palette = { "BBE5F0", "C8B6E8", "E0AE8D", "77C4D9" }, expansion = true },
	{ number = 98, id = "98-Tuskglacier-Walrus", kitId = "exp1_tuskglacier_walrus", name = "Tuskglacier Walrus", nickname = "Tuskglacier", zone = "Ancient", stage = 9, model = "98-Tuskglacier-Walrus", family = "walrus", naturalSpan = 30, width = 20, height = 18, length = 30, glow = "9FD7EE", palette = { "EAF7F5", "9FD7EE", "B6B0E9", "7CDEC9" }, expansion = true },
	{ number = 99, id = "99-Boreal-Crownback", kitId = "exp1_boreal_crownback", name = "Boreal Crownback", nickname = "Boreal", zone = "Ancient", stage = 9, model = "99-Boreal-Crownback", family = "sturgeon", naturalSpan = 60, width = 21, height = 20, length = 60, glow = "9ECADF", palette = { "CCEAF4", "9ECADF", "A4E3D0", "C5AFEA" }, expansion = true },
	{ number = 100, id = "100-Pearlknight-Shrimp", kitId = "exp1_pearlknight_shrimp", name = "Pearlknight Shrimp", nickname = "Pearlknight", zone = "Atlantis", stage = 10, model = "100-Pearlknight-Shrimp", family = "shrimp", naturalSpan = 5, width = 2.4, height = 3, length = 5, glow = "E9BD57", palette = { "F3F2E7", "52D5C9", "E9BD57", "477CD8" }, expansion = true },
	{ number = 101, id = "101-Solstice-Seahorse", kitId = "exp1_solstice_seahorse", name = "Solstice Seahorse", nickname = "Solstice", zone = "Atlantis", stage = 10, model = "101-Solstice-Seahorse", family = "seahorse", naturalSpan = 22, width = 9, height = 22, length = 12, glow = "EAC565", palette = { "EAC565", "56B8B5", "F8EACC", "48A693" }, expansion = true },
	{ number = 102, id = "102-Tidegate-Behemoth", kitId = "exp1_tidegate_behemoth", name = "Tidegate Behemoth", nickname = "Tidegate", zone = "Atlantis", stage = 10, model = "102-Tidegate-Behemoth", family = "turtle", naturalSpan = 46, width = 35, height = 25, length = 46, glow = "407CBC", palette = { "E8F0E9", "407CBC", "ECCF75", "66D7E4" }, expansion = true },
	{ number = 103, id = "103-Inkblot-Imp", kitId = "exp1_inkblot_imp", name = "Inkblot Imp", nickname = "Inkblot", zone = "Void", stage = 11, model = "103-Inkblot-Imp", family = "octopus", naturalSpan = 3.6, width = 3.6, height = 3.4, length = 3.2, glow = "D9B84C", palette = { "3F216B", "7D43BF", "D9B84C", "A67AF2" }, expansion = true },
	{ number = 104, id = "104-Riftglass-Medusa", kitId = "exp1_riftglass_medusa", name = "Riftglass Medusa", nickname = "Riftglass", zone = "Void", stage = 11, model = "104-Riftglass-Medusa", family = "jelly", naturalSpan = 22, width = 18, height = 22, length = 16, glow = "A43FD0", palette = { "34336A", "A43FD0", "6BD6E4", "9E8BE8" }, expansion = true },
	{ number = 105, id = "105-Nullfin-Leviathan", kitId = "exp1_nullfin_leviathan", name = "Nullfin Leviathan", nickname = "Nullfin", zone = "Void", stage = 11, model = "105-Nullfin-Leviathan", family = "ray_eel", naturalSpan = 78, width = 48, height = 18, length = 78, glow = "BAA7F1", palette = { "181A34", "5D478D", "BAA7F1", "81E8EE" }, expansion = true },
	{ number = 106, id = "106-Orbit-Pea", kitId = "exp1_orbit_pea", name = "Orbit Pea", nickname = "Orbit", zone = "Cosmic", stage = 12, model = "106-Orbit-Pea", family = "puffer", naturalSpan = 2.3, width = 2.3, height = 1.8, length = 1.8, glow = "EAC554", palette = { "7ED8BA", "EAC554", "67BCEA", "F3F1D7" }, expansion = true },
	{ number = 107, id = "107-Prismtail-Kitsune", kitId = "exp1_prismtail_kitsune", name = "Prismtail Kitsune", nickname = "Prismtail", zone = "Cosmic", stage = 12, model = "107-Prismtail-Kitsune", family = "fox", naturalSpan = 24, width = 12, height = 12, length = 24, glow = "56D7EF", palette = { "787BCC", "F1EEFA", "56D7EF", "D976DD" }, expansion = true },
	{ number = 108, id = "108-Astral-Bloom-Titan", kitId = "exp1_astral_bloom_titan", name = "Astral Bloom Titan", nickname = "Astral", zone = "Cosmic", stage = 12, model = "108-Astral-Bloom-Titan", family = "whale", naturalSpan = 90, width = 58, height = 44, length = 90, glow = "3A6BBA", palette = { "EDE6F3", "3A6BBA", "8BDCE7", "E8C87C" }, expansion = true },
}
Catalog.expansionById = {}
for _, row in ipairs(Catalog.expansion) do
	Catalog.expansionById[row.id] = row
end

-- (phase 28) Beyond Cosmic: 90 NEW species, nine per new zone (stages 13..22), numbers 109..198, in the
-- kit's order (Balance/Frontier.json: inside a zone, smallest natural span first). Kept OUT of
-- Catalog.creatures and Catalog.expansion (those stay the 72 and the 36). No legacy rarity (no tier /
-- rate / cube / span column), like Expansion 01 (`expansion = true`), but NOT behind the Expansion 01
-- switch: `frontier = true`. `model` = the model name under ReplicatedStorage.OceanAssets.Creatures
-- (= id), `kitId` = the kit's species id (ReplicatedStorage.Ocean.Cash maps both ways), `family` = the
-- kit's body form, `naturalSpan` = the kit's natural span in studs (Balance/Species.csv), `glow` = the
-- zone's accent colour ("RRGGBB"). The shared id list: /home/claude/lto/work/bc28/IDS.md.
Catalog.frontier = {
	{ number = 109, id = "109-Wickfin-Puff", kitId = "exp2_wickfin_puff", name = "Wickfin Puff", nickname = "Wickfin", zone = "Lanternwake", stage = 13, model = "109-Wickfin-Puff", family = "minnow", naturalSpan = 2.2, glow = "FF6643", expansion = true, frontier = true },
	{ number = 110, id = "110-Festival-Crab", kitId = "exp2_festival_crab", name = "Festival Crab", nickname = "Festival", zone = "Lanternwake", stage = 13, model = "110-Festival-Crab", family = "shell", naturalSpan = 4, glow = "FF6643", expansion = true, frontier = true },
	{ number = 111, id = "111-Firecracker-Koi", kitId = "exp2_firecracker_koi", name = "Firecracker Koi", nickname = "Firecracker", zone = "Lanternwake", stage = 13, model = "111-Firecracker-Koi", family = "sailfish", naturalSpan = 8, glow = "FF6643", expansion = true, frontier = true },
	{ number = 112, id = "112-Lantern-Tassel", kitId = "exp2_lantern_tassel", name = "Lantern Tassel", nickname = "Lantern", zone = "Lanternwake", stage = 13, model = "112-Lantern-Tassel", family = "bell", naturalSpan = 10, glow = "FF6643", expansion = true, frontier = true },
	{ number = 113, id = "113-Fanwing-Ray", kitId = "exp2_fanwing_ray", name = "Fanwing Ray", nickname = "Fanwing", zone = "Lanternwake", stage = 13, model = "113-Fanwing-Ray", family = "ray", naturalSpan = 18, glow = "FF6643", expansion = true, frontier = true },
	{ number = 114, id = "114-Silkcord-Eel", kitId = "exp2_silkcord_eel", name = "Silkcord Eel", nickname = "Silkcord", zone = "Lanternwake", stage = 13, model = "114-Silkcord-Eel", family = "eel", naturalSpan = 28, glow = "FF6643", expansion = true, frontier = true },
	{ number = 115, id = "115-Shrineback-Turtle", kitId = "exp2_shrineback_turtle", name = "Shrineback Turtle", nickname = "Shrineback", zone = "Lanternwake", stage = 13, model = "115-Shrineback-Turtle", family = "turtle", naturalSpan = 36, glow = "FF6643", expansion = true, frontier = true },
	{ number = 116, id = "116-Vermilion-Hammerhead", kitId = "exp2_vermilion_hammerhead", name = "Vermilion Hammerhead", nickname = "Vermilion", zone = "Lanternwake", stage = 13, model = "116-Vermilion-Hammerhead", family = "shark", naturalSpan = 48, glow = "FF6643", expansion = true, frontier = true },
	{ number = 117, id = "117-Thousand-Flame-Wyrm", kitId = "exp2_thousand_flame_wyrm", name = "Thousand Flame Wyrm", nickname = "Thousand", zone = "Lanternwake", stage = 13, model = "117-Thousand-Flame-Wyrm", family = "titan", naturalSpan = 84, glow = "FF6643", expansion = true, frontier = true },
	{ number = 118, id = "118-Pear-Pip", kitId = "exp2_pear_pip", name = "Pear Pip", nickname = "Pear", zone = "Orchard", stage = 14, model = "118-Pear-Pip", family = "minnow", naturalSpan = 1.8, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 119, id = "119-Sugarshard-Shrimp", kitId = "exp2_sugarshard_shrimp", name = "Sugarshard Shrimp", nickname = "Sugarshard", zone = "Orchard", stage = 14, model = "119-Sugarshard-Shrimp", family = "shell", naturalSpan = 3.6, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 120, id = "120-Crystal-Guppy", kitId = "exp2_crystal_guppy", name = "Crystal Guppy", nickname = "Crystal", zone = "Orchard", stage = 14, model = "120-Crystal-Guppy", family = "sailfish", naturalSpan = 6, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 121, id = "121-Gemdrop-Cuttle", kitId = "exp2_gemdrop_cuttle", name = "Gemdrop Cuttle", nickname = "Gemdrop", zone = "Orchard", stage = 14, model = "121-Gemdrop-Cuttle", family = "bell", naturalSpan = 13, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 122, id = "122-Orchid-Manta", kitId = "exp2_orchid_manta", name = "Orchid Manta", nickname = "Orchid", zone = "Orchard", stage = 14, model = "122-Orchid-Manta", family = "ray", naturalSpan = 22, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 123, id = "123-Vineglass-Eel", kitId = "exp2_vineglass_eel", name = "Vineglass Eel", nickname = "Vineglass", zone = "Orchard", stage = 14, model = "123-Vineglass-Eel", family = "eel", naturalSpan = 32, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 124, id = "124-Rosy-Prism-Nautilus", kitId = "exp2_rosy_prism_nautilus", name = "Rosy Prism Nautilus", nickname = "Rosy", zone = "Orchard", stage = 14, model = "124-Rosy-Prism-Nautilus", family = "nautilus", naturalSpan = 38, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 125, id = "125-Diamond-Sawshark", kitId = "exp2_diamond_sawshark", name = "Diamond Sawshark", nickname = "Diamond", zone = "Orchard", stage = 14, model = "125-Diamond-Sawshark", family = "shark", naturalSpan = 58, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 126, id = "126-The-Orchard-Whale", kitId = "exp2_the_orchard_whale", name = "The Orchard Whale", nickname = "Orchard", zone = "Orchard", stage = 14, model = "126-The-Orchard-Whale", family = "titan", naturalSpan = 96, glow = "FB89DA", expansion = true, frontier = true },
	{ number = 127, id = "127-Static-Puff", kitId = "exp2_static_puff", name = "Static Puff", nickname = "Static", zone = "Thunderhead", stage = 15, model = "127-Static-Puff", family = "minnow", naturalSpan = 2.5, glow = "FFE250", expansion = true, frontier = true },
	{ number = 128, id = "128-Stormcurl-Snail", kitId = "exp2_stormcurl_snail", name = "Stormcurl Snail", nickname = "Stormcurl", zone = "Thunderhead", stage = 15, model = "128-Stormcurl-Snail", family = "shell", naturalSpan = 4, glow = "FFE250", expansion = true, frontier = true },
	{ number = 129, id = "129-Thunderkite-Sailfin", kitId = "exp2_thunderkite_sailfin", name = "Thunderkite Sailfin", nickname = "Thunderkite", zone = "Thunderhead", stage = 15, model = "129-Thunderkite-Sailfin", family = "sailfish", naturalSpan = 9, glow = "FFE250", expansion = true, frontier = true },
	{ number = 130, id = "130-Raincloud-Jelly", kitId = "exp2_raincloud_jelly", name = "Raincloud Jelly", nickname = "Raincloud", zone = "Thunderhead", stage = 15, model = "130-Raincloud-Jelly", family = "bell", naturalSpan = 14, glow = "FFE250", expansion = true, frontier = true },
	{ number = 131, id = "131-Fulminant-Ray", kitId = "exp2_fulminant_ray", name = "Fulminant Ray", nickname = "Fulminant", zone = "Thunderhead", stage = 15, model = "131-Fulminant-Ray", family = "ray", naturalSpan = 25, glow = "FFE250", expansion = true, frontier = true },
	{ number = 132, id = "132-Arcflash-Eel", kitId = "exp2_arcflash_eel", name = "Arcflash Eel", nickname = "Arcflash", zone = "Thunderhead", stage = 15, model = "132-Arcflash-Eel", family = "eel", naturalSpan = 34, glow = "FFE250", expansion = true, frontier = true },
	{ number = 133, id = "133-Fortress-Terrapin", kitId = "exp2_fortress_terrapin", name = "Fortress Terrapin", nickname = "Fortress", zone = "Thunderhead", stage = 15, model = "133-Fortress-Terrapin", family = "turtle", naturalSpan = 40, glow = "FFE250", expansion = true, frontier = true },
	{ number = 134, id = "134-Voltsplit-Orca", kitId = "exp2_voltsplit_orca", name = "Voltsplit Orca", nickname = "Voltsplit", zone = "Thunderhead", stage = 15, model = "134-Voltsplit-Orca", family = "shark", naturalSpan = 60, glow = "FFE250", expansion = true, frontier = true },
	{ number = 135, id = "135-Skybreaker-Leviathan", kitId = "exp2_skybreaker_leviathan", name = "Skybreaker Leviathan", nickname = "Skybreaker", zone = "Thunderhead", stage = 15, model = "135-Skybreaker-Leviathan", family = "titan", naturalSpan = 105, glow = "FFE250", expansion = true, frontier = true },
	{ number = 136, id = "136-Bumble-Dot", kitId = "exp2_bumble_dot", name = "Bumble Dot", nickname = "Bumble", zone = "Honeycomb", stage = 16, model = "136-Bumble-Dot", family = "minnow", naturalSpan = 2, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 137, id = "137-Nectarclaw-Crab", kitId = "exp2_nectarclaw_crab", name = "Nectarclaw Crab", nickname = "Nectarclaw", zone = "Honeycomb", stage = 16, model = "137-Nectarclaw-Crab", family = "shell", naturalSpan = 4.5, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 138, id = "138-Honeystripe-Angel", kitId = "exp2_honeystripe_angel", name = "Honeystripe Angel", nickname = "Honeystripe", zone = "Honeycomb", stage = 16, model = "138-Honeystripe-Angel", family = "sailfish", naturalSpan = 7, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 139, id = "139-Waxcap-Octopus", kitId = "exp2_waxcap_octopus", name = "Waxcap Octopus", nickname = "Waxcap", zone = "Honeycomb", stage = 16, model = "139-Waxcap-Octopus", family = "bell", naturalSpan = 12, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 140, id = "140-Marigold-Manta", kitId = "exp2_marigold_manta", name = "Marigold Manta", nickname = "Marigold", zone = "Honeycomb", stage = 16, model = "140-Marigold-Manta", family = "ray", naturalSpan = 21, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 141, id = "141-Queen-Bee-Eel", kitId = "exp2_queen_bee_eel", name = "Queen Bee Eel", nickname = "Queen", zone = "Honeycomb", stage = 16, model = "141-Queen-Bee-Eel", family = "eel", naturalSpan = 31, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 142, id = "142-Honeycomb-Tortoise", kitId = "exp2_honeycomb_tortoise", name = "Honeycomb Tortoise", nickname = "Honeycomb", zone = "Honeycomb", stage = 16, model = "142-Honeycomb-Tortoise", family = "turtle", naturalSpan = 42, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 143, id = "143-Amber-Hornshark", kitId = "exp2_amber_hornshark", name = "Amber Hornshark", nickname = "Amber", zone = "Honeycomb", stage = 16, model = "143-Amber-Hornshark", family = "shark", naturalSpan = 54, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 144, id = "144-Royal-Apiary-Whale", kitId = "exp2_royal_apiary_whale", name = "Royal Apiary Whale", nickname = "Royal", zone = "Honeycomb", stage = 16, model = "144-Royal-Apiary-Whale", family = "titan", naturalSpan = 92, glow = "FFAC18", expansion = true, frontier = true },
	{ number = 145, id = "145-Popcorn-Pip", kitId = "exp2_popcorn_pip", name = "Popcorn Pip", nickname = "Popcorn", zone = "Carnival", stage = 17, model = "145-Popcorn-Pip", family = "minnow", naturalSpan = 1.6, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 146, id = "146-Taffy-Shrimp", kitId = "exp2_taffy_shrimp", name = "Taffy Shrimp", nickname = "Taffy", zone = "Carnival", stage = 17, model = "146-Taffy-Shrimp", family = "shell", naturalSpan = 3.5, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 147, id = "147-Carousel-Betta", kitId = "exp2_carousel_betta", name = "Carousel Betta", nickname = "Carousel", zone = "Carnival", stage = 17, model = "147-Carousel-Betta", family = "sailfish", naturalSpan = 9, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 148, id = "148-Cotton-Candy-Jelly", kitId = "exp2_cotton_candy_jelly", name = "Cotton Candy Jelly", nickname = "Cotton", zone = "Carnival", stage = 17, model = "148-Cotton-Candy-Jelly", family = "bell", naturalSpan = 15, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 149, id = "149-Confetti-Ray", kitId = "exp2_confetti_ray", name = "Confetti Ray", nickname = "Confetti", zone = "Carnival", stage = 17, model = "149-Confetti-Ray", family = "ray", naturalSpan = 23, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 150, id = "150-Streamer-Eel", kitId = "exp2_streamer_eel", name = "Streamer Eel", nickname = "Streamer", zone = "Carnival", stage = 17, model = "150-Streamer-Eel", family = "eel", naturalSpan = 37, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 151, id = "151-Pinwheel-Nautilus", kitId = "exp2_pinwheel_nautilus", name = "Pinwheel Nautilus", nickname = "Pinwheel", zone = "Carnival", stage = 17, model = "151-Pinwheel-Nautilus", family = "nautilus", naturalSpan = 39, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 152, id = "152-Big-Top-Thresher", kitId = "exp2_big_top_thresher", name = "Big Top Thresher", nickname = "Big", zone = "Carnival", stage = 17, model = "152-Big-Top-Thresher", family = "shark", naturalSpan = 64, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 153, id = "153-Midway-Moon-Dragon", kitId = "exp2_midway_moon_dragon", name = "Midway Moon Dragon", nickname = "Midway", zone = "Carnival", stage = 17, model = "153-Midway-Moon-Dragon", family = "titan", naturalSpan = 100, glow = "FF67B9", expansion = true, frontier = true },
	{ number = 154, id = "154-Bamboo-Sprout", kitId = "exp2_bamboo_sprout", name = "Bamboo Sprout", nickname = "Bamboo", zone = "JadePass", stage = 18, model = "154-Bamboo-Sprout", family = "minnow", naturalSpan = 2.8, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 155, id = "155-Dewbell-Snail", kitId = "exp2_dewbell_snail", name = "Dewbell Snail", nickname = "Dewbell", zone = "JadePass", stage = 18, model = "155-Dewbell-Snail", family = "shell", naturalSpan = 5, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 156, id = "156-Lotus-Carp", kitId = "exp2_lotus_carp", name = "Lotus Carp", nickname = "Lotus", zone = "JadePass", stage = 18, model = "156-Lotus-Carp", family = "sailfish", naturalSpan = 10, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 157, id = "157-Jade-Seal-Squid", kitId = "exp2_jade_seal_squid", name = "Jade Seal Squid", nickname = "Jade", zone = "JadePass", stage = 18, model = "157-Jade-Seal-Squid", family = "bell", naturalSpan = 16, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 158, id = "158-Kitefin-Manta", kitId = "exp2_kitefin_manta", name = "Kitefin Manta", nickname = "Kitefin", zone = "JadePass", stage = 18, model = "158-Kitefin-Manta", family = "ray", naturalSpan = 26, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 159, id = "159-Mosswhisker-Wyrm", kitId = "exp2_mosswhisker_wyrm", name = "Mosswhisker Wyrm", nickname = "Mosswhisker", zone = "JadePass", stage = 18, model = "159-Mosswhisker-Wyrm", family = "eel", naturalSpan = 41, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 160, id = "160-Pagoda-Turtle", kitId = "exp2_pagoda_turtle", name = "Pagoda Turtle", nickname = "Pagoda", zone = "JadePass", stage = 18, model = "160-Pagoda-Turtle", family = "turtle", naturalSpan = 46, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 161, id = "161-Guardian-Lion-Shark", kitId = "exp2_guardian_lion_shark", name = "Guardian Lion Shark", nickname = "Guardian", zone = "JadePass", stage = 18, model = "161-Guardian-Lion-Shark", family = "shark", naturalSpan = 62, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 162, id = "162-Emperor-Of-The-Pass", kitId = "exp2_emperor_of_the_pass", name = "Emperor of the Pass", nickname = "Emperor", zone = "JadePass", stage = 18, model = "162-Emperor-Of-The-Pass", family = "titan", naturalSpan = 113, glow = "FFBD57", expansion = true, frontier = true },
	{ number = 163, id = "163-Brass-Button", kitId = "exp2_brass_button", name = "Brass Button", nickname = "Brass", zone = "Clockwork", stage = 19, model = "163-Brass-Button", family = "minnow", naturalSpan = 1.9, glow = "FF9946", expansion = true, frontier = true },
	{ number = 164, id = "164-Ratchet-Crab", kitId = "exp2_ratchet_crab", name = "Ratchet Crab", nickname = "Ratchet", zone = "Clockwork", stage = 19, model = "164-Ratchet-Crab", family = "shell", naturalSpan = 4, glow = "FF9946", expansion = true, frontier = true },
	{ number = 165, id = "165-Pendulum-Discus", kitId = "exp2_pendulum_discus", name = "Pendulum Discus", nickname = "Pendulum", zone = "Clockwork", stage = 19, model = "165-Pendulum-Discus", family = "sailfish", naturalSpan = 8, glow = "FF9946", expansion = true, frontier = true },
	{ number = 166, id = "166-Minute-Bell-Jelly", kitId = "exp2_minute_bell_jelly", name = "Minute Bell Jelly", nickname = "Minute", zone = "Clockwork", stage = 19, model = "166-Minute-Bell-Jelly", family = "bell", naturalSpan = 11, glow = "FF9946", expansion = true, frontier = true },
	{ number = 167, id = "167-Compass-Ray", kitId = "exp2_compass_ray", name = "Compass Ray", nickname = "Compass", zone = "Clockwork", stage = 19, model = "167-Compass-Ray", family = "ray", naturalSpan = 24, glow = "FF9946", expansion = true, frontier = true },
	{ number = 168, id = "168-Winding-Spring-Eel", kitId = "exp2_winding_spring_eel", name = "Winding Spring Eel", nickname = "Winding", zone = "Clockwork", stage = 19, model = "168-Winding-Spring-Eel", family = "eel", naturalSpan = 39, glow = "FF9946", expansion = true, frontier = true },
	{ number = 169, id = "169-Gearlock-Nautilus", kitId = "exp2_gearlock_nautilus", name = "Gearlock Nautilus", nickname = "Gearlock", zone = "Clockwork", stage = 19, model = "169-Gearlock-Nautilus", family = "nautilus", naturalSpan = 45, glow = "FF9946", expansion = true, frontier = true },
	{ number = 170, id = "170-Escapement-Sawfish", kitId = "exp2_escapement_sawfish", name = "Escapement Sawfish", nickname = "Escapement", zone = "Clockwork", stage = 19, model = "170-Escapement-Sawfish", family = "shark", naturalSpan = 67, glow = "FF9946", expansion = true, frontier = true },
	{ number = 171, id = "171-The-Hourkeeper", kitId = "exp2_the_hourkeeper", name = "The Hourkeeper", nickname = "Hourkeeper", zone = "Clockwork", stage = 19, model = "171-The-Hourkeeper", family = "titan", naturalSpan = 108, glow = "FF9946", expansion = true, frontier = true },
	{ number = 172, id = "172-Snowcone-Puff", kitId = "exp2_snowcone_puff", name = "Snowcone Puff", nickname = "Snowcone", zone = "Aurora", stage = 20, model = "172-Snowcone-Puff", family = "minnow", naturalSpan = 2.4, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 173, id = "173-Polar-Ribbon-Shrimp", kitId = "exp2_polar_ribbon_shrimp", name = "Polar Ribbon Shrimp", nickname = "Polar", zone = "Aurora", stage = 20, model = "173-Polar-Ribbon-Shrimp", family = "shell", naturalSpan = 4, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 174, id = "174-Prism-Veiltail", kitId = "exp2_prism_veiltail", name = "Prism Veiltail", nickname = "Prism", zone = "Aurora", stage = 20, model = "174-Prism-Veiltail", family = "sailfish", naturalSpan = 9, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 175, id = "175-Icicle-Cuttle", kitId = "exp2_icicle_cuttle", name = "Icicle Cuttle", nickname = "Icicle", zone = "Aurora", stage = 20, model = "175-Icicle-Cuttle", family = "bell", naturalSpan = 17, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 176, id = "176-Sundog-Ray", kitId = "exp2_sundog_ray", name = "Sundog Ray", nickname = "Sundog", zone = "Aurora", stage = 20, model = "176-Sundog-Ray", family = "ray", naturalSpan = 28, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 177, id = "177-Aurora-Oarfish", kitId = "exp2_aurora_oarfish", name = "Aurora Oarfish", nickname = "Aurora", zone = "Aurora", stage = 20, model = "177-Aurora-Oarfish", family = "eel", naturalSpan = 44, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 178, id = "178-Glacier-Arch-Turtle", kitId = "exp2_glacier_arch_turtle", name = "Glacier Arch Turtle", nickname = "Glacier", zone = "Aurora", stage = 20, model = "178-Glacier-Arch-Turtle", family = "turtle", naturalSpan = 48, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 179, id = "179-Borealis-Orca", kitId = "exp2_borealis_orca", name = "Borealis Orca", nickname = "Borealis", zone = "Aurora", stage = 20, model = "179-Borealis-Orca", family = "shark", naturalSpan = 68, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 180, id = "180-Skyveil-Narwhal", kitId = "exp2_skyveil_narwhal", name = "Skyveil Narwhal", nickname = "Skyveil", zone = "Aurora", stage = 20, model = "180-Skyveil-Narwhal", family = "titan", naturalSpan = 120, glow = "EF8FFF", expansion = true, frontier = true },
	{ number = 181, id = "181-Rosebud-Pip", kitId = "exp2_rosebud_pip", name = "Rosebud Pip", nickname = "Rosebud", zone = "Eclipse", stage = 21, model = "181-Rosebud-Pip", family = "minnow", naturalSpan = 1.7, glow = "FFE081", expansion = true, frontier = true },
	{ number = 182, id = "182-Briar-Snail", kitId = "exp2_briar_snail", name = "Briar Snail", nickname = "Briar", zone = "Eclipse", stage = 21, model = "182-Briar-Snail", family = "shell", naturalSpan = 4.2, glow = "FFE081", expansion = true, frontier = true },
	{ number = 183, id = "183-Hibiscus-Lionfish", kitId = "exp2_hibiscus_lionfish", name = "Hibiscus Lionfish", nickname = "Hibiscus", zone = "Eclipse", stage = 21, model = "183-Hibiscus-Lionfish", family = "sailfish", naturalSpan = 8, glow = "FFE081", expansion = true, frontier = true },
	{ number = 184, id = "184-Parasol-Jelly", kitId = "exp2_parasol_jelly", name = "Parasol Jelly", nickname = "Parasol", zone = "Eclipse", stage = 21, model = "184-Parasol-Jelly", family = "bell", naturalSpan = 16, glow = "FFE081", expansion = true, frontier = true },
	{ number = 185, id = "185-Velvet-Petal-Manta", kitId = "exp2_velvet_petal_manta", name = "Velvet Petal Manta", nickname = "Velvet", zone = "Eclipse", stage = 21, model = "185-Velvet-Petal-Manta", family = "ray", naturalSpan = 27, glow = "FFE081", expansion = true, frontier = true },
	{ number = 186, id = "186-Thornvine-Eel", kitId = "exp2_thornvine_eel", name = "Thornvine Eel", nickname = "Thornvine", zone = "Eclipse", stage = 21, model = "186-Thornvine-Eel", family = "eel", naturalSpan = 42, glow = "FFE081", expansion = true, frontier = true },
	{ number = 187, id = "187-Nightrose-Nautilus", kitId = "exp2_nightrose_nautilus", name = "Nightrose Nautilus", nickname = "Nightrose", zone = "Eclipse", stage = 21, model = "187-Nightrose-Nautilus", family = "nautilus", naturalSpan = 51, glow = "FFE081", expansion = true, frontier = true },
	{ number = 188, id = "188-Dark-Sun-Shark", kitId = "exp2_dark_sun_shark", name = "Dark Sun Shark", nickname = "Dark", zone = "Eclipse", stage = 21, model = "188-Dark-Sun-Shark", family = "shark", naturalSpan = 72, glow = "FFE081", expansion = true, frontier = true },
	{ number = 189, id = "189-The-Last-Daylily", kitId = "exp2_the_last_daylily", name = "The Last Daylily", nickname = "Daylily", zone = "Eclipse", stage = 21, model = "189-The-Last-Daylily", family = "titan", naturalSpan = 126, glow = "FFE081", expansion = true, frontier = true },
	{ number = 190, id = "190-Heartseed", kitId = "exp2_heartseed", name = "Heartseed", nickname = "Heartseed", zone = "Worldheart", stage = 22, model = "190-Heartseed", family = "minnow", naturalSpan = 1.5, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 191, id = "191-Halo-Crab", kitId = "exp2_halo_crab", name = "Halo Crab", nickname = "Halo", zone = "Worldheart", stage = 22, model = "191-Halo-Crab", family = "shell", naturalSpan = 4.8, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 192, id = "192-Goldleaf-Seraph", kitId = "exp2_goldleaf_seraph", name = "Goldleaf Seraph", nickname = "Goldleaf", zone = "Worldheart", stage = 22, model = "192-Goldleaf-Seraph", family = "sailfish", naturalSpan = 11, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 193, id = "193-Sunroot-Octopus", kitId = "exp2_sunroot_octopus", name = "Sunroot Octopus", nickname = "Sunroot", zone = "Worldheart", stage = 22, model = "193-Sunroot-Octopus", family = "bell", naturalSpan = 19, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 194, id = "194-Angelwing-Manta", kitId = "exp2_angelwing_manta", name = "Angelwing Manta", nickname = "Angelwing", zone = "Worldheart", stage = 22, model = "194-Angelwing-Manta", family = "ray", naturalSpan = 34, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 195, id = "195-Lifeline-Serpent", kitId = "exp2_lifeline_serpent", name = "Lifeline Serpent", nickname = "Lifeline", zone = "Worldheart", stage = 22, model = "195-Lifeline-Serpent", family = "eel", naturalSpan = 52, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 196, id = "196-Worldtree-Turtle", kitId = "exp2_worldtree_turtle", name = "Worldtree Turtle", nickname = "Worldtree", zone = "Worldheart", stage = 22, model = "196-Worldtree-Turtle", family = "turtle", naturalSpan = 66, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 197, id = "197-Crown-Of-Tides", kitId = "exp2_crown_of_tides", name = "Crown of Tides", nickname = "Crown", zone = "Worldheart", stage = 22, model = "197-Crown-Of-Tides", family = "shark", naturalSpan = 85, glow = "FFD15B", expansion = true, frontier = true },
	{ number = 198, id = "198-The-First-Leviathan", kitId = "exp2_the_first_leviathan", name = "The First Leviathan", nickname = "Leviathan", zone = "Worldheart", stage = 22, model = "198-The-First-Leviathan", family = "titan", naturalSpan = 144, glow = "FFD15B", expansion = true, frontier = true },
}
Catalog.frontierById = {}
for _, row in ipairs(Catalog.frontier) do
	Catalog.frontierById[row.id] = row
end
local creatureById = {}
for _, row in ipairs(Catalog.creatures) do
	creatureById[row.id] = row
end
-- the display row of any of the 198 catalog ids (a Catalog.creatures, Catalog.expansion or
-- Catalog.frontier row), or nil
function Catalog.find(id)
	return creatureById[id] or Catalog.expansionById[id] or Catalog.frontierById[id]
end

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
