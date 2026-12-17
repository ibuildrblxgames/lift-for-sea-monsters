--!nonstrict
-- LIFT THE OCEAN! economy test branch: the kit's own checks, run inside Studio (Edit mode).
-- usage: local run = require(thisModule); return run(BigCash, Income, Strength, EconomyMap, Catalog, rowModules)
local EXPECT = {
	["goldfish"] = "1 1 1 1 2 2 2 2 4 4 4 4 10 10 10 10 1 1 1 1 3 3 3 3 6 6 6 6 15 15 15 15 2 2 2 2 5 5 5 5 10 10 10 10 25 25 25 25 5 5 5 5 10 10 10 10 20 20 20 20 50 50 50 50",
	["clownfish"] = "2 2 2 2 4 4 4 4 8 8 8 8 20 20 20 20 3 3 3 3 6 6 6 6 12 12 12 12 30 30 30 30 5 5 5 5 10 10 10 10 20 20 20 20 50 50 50 50 10 10 10 10 20 20 20 20 40 40 40 40 100 100 100 100",
	["pufferfish"] = "5 5 5 5 10 10 10 10 20 20 20 20 50 50 50 50 7 7 7 7 15 15 15 15 30 30 30 30 75 75 75 75 12 12 12 12 25 25 25 25 50 50 50 50 125 125 125 125 25 25 25 25 50 50 50 50 100 100 100 100 250 250 250 250",
	["green_sea_turtle"] = "12 12 12 12 24 24 24 24 48 48 48 48 120 120 120 120 18 18 18 18 36 36 36 36 72 72 72 72 180 180 180 180 30 30 30 30 60 60 60 60 120 120 120 120 300 300 300 300 60 60 60 60 120 120 120 120 240 240 240 240 600 600 600 600",
	["sailfish"] = "25 25 25 25 50 50 50 50 100 100 100 100 250 250 250 250 37 37 37 37 75 75 75 75 150 150 150 150 375 375 375 375 62 62 62 62 125 125 125 125 250 250 250 250 625 625 625 625 125 125 125 125 250 250 250 250 500 500 500 500 1250 1250 1250 1250",
	["pearl_crab"] = "100 100 100 100 200 200 200 200 400 400 400 400 1e3 1e3 1e3 1e3 150 150 150 150 300 300 300 300 600 600 600 600 1500 1500 1500 1500 250 250 250 250 500 500 500 500 1e3 1e3 1e3 1e3 2500 2500 2500 2500 500 500 500 500 1e3 1e3 1e3 1e3 2e3 2e3 2e3 2e3 5e3 5e3 5e3 5e3",
	["blue_tang"] = "40 40 40 40 80 80 80 80 160 160 160 160 400 400 400 400 60 60 60 60 120 120 120 120 240 240 240 240 600 600 600 600 100 100 100 100 200 200 200 200 400 400 400 400 1e3 1e3 1e3 1e3 200 200 200 200 400 400 400 400 800 800 800 800 2e3 2e3 2e3 2e3",
	["seahorse"] = "80 80 80 80 160 160 160 160 320 320 320 320 800 800 800 800 120 120 120 120 240 240 240 240 480 480 480 480 1200 1200 1200 1200 200 200 200 200 400 400 400 400 800 800 800 800 2e3 2e3 2e3 2e3 400 400 400 400 800 800 800 800 1600 1600 1600 1600 4e3 4e3 4e3 4e3",
	["manta_ray"] = "200 200 200 200 400 400 400 400 800 800 800 800 2e3 2e3 2e3 2e3 300 300 300 300 600 600 600 600 1200 1200 1200 1200 3e3 3e3 3e3 3e3 500 500 500 500 1e3 1e3 1e3 1e3 2e3 2e3 2e3 2e3 5e3 5e3 5e3 5e3 1e3 1e3 1e3 1e3 2e3 2e3 2e3 2e3 4e3 4e3 4e3 4e3 1e4 1e4 1e4 1e4",
	["hammerhead_shark"] = "480 480 480 480 960 960 960 960 1920 1920 1920 1920 4800 4800 4800 4800 720 720 720 720 1440 1440 1440 1440 2880 2880 2880 2880 7200 7200 7200 7200 1200 1200 1200 1200 2400 2400 2400 2400 4800 4800 4800 4800 12e3 12e3 12e3 12e3 2400 2400 2400 2400 4800 4800 4800 4800 9600 9600 9600 9600 24e3 24e3 24e3 24e3",
	["crown_octopus"] = "1e3 1e3 1e3 1e3 2e3 2e3 2e3 2e3 4e3 4e3 4e3 4e3 1e4 1e4 1e4 1e4 1500 1500 1500 1500 3e3 3e3 3e3 3e3 6e3 6e3 6e3 6e3 15e3 15e3 15e3 15e3 2500 2500 2500 2500 5e3 5e3 5e3 5e3 1e4 1e4 1e4 1e4 25e3 25e3 25e3 25e3 5e3 5e3 5e3 5e3 1e4 1e4 1e4 1e4 2e4 2e4 2e4 2e4 5e4 5e4 5e4 5e4",
	["reef_dragon"] = "4e3 4e3 4e3 4e3 8e3 8e3 8e3 8e3 16e3 16e3 16e3 16e3 4e4 4e4 4e4 4e4 6e3 6e3 6e3 6e3 12e3 12e3 12e3 12e3 24e3 24e3 24e3 24e3 6e4 6e4 6e4 6e4 1e4 1e4 1e4 1e4 2e4 2e4 2e4 2e4 4e4 4e4 4e4 4e4 1e5 1e5 1e5 1e5 2e4 2e4 2e4 2e4 4e4 4e4 4e4 4e4 8e4 8e4 8e4 8e4 2e5 2e5 2e5 2e5",
	["kelp_bass"] = "2e3 2e3 2e3 2e3 4e3 4e3 4e3 4e3 8e3 8e3 8e3 8e3 2e4 2e4 2e4 2e4 3e3 3e3 3e3 3e3 6e3 6e3 6e3 6e3 12e3 12e3 12e3 12e3 3e4 3e4 3e4 3e4 5e3 5e3 5e3 5e3 1e4 1e4 1e4 1e4 2e4 2e4 2e4 2e4 5e4 5e4 5e4 5e4 1e4 1e4 1e4 1e4 2e4 2e4 2e4 2e4 4e4 4e4 4e4 4e4 1e5 1e5 1e5 1e5",
	["sea_otter"] = "6e3 6e3 6e3 6e3 12e3 12e3 12e3 12e3 24e3 24e3 24e3 24e3 6e4 6e4 6e4 6e4 9e3 9e3 9e3 9e3 18e3 18e3 18e3 18e3 36e3 36e3 36e3 36e3 9e4 9e4 9e4 9e4 15e3 15e3 15e3 15e3 3e4 3e4 3e4 3e4 6e4 6e4 6e4 6e4 15e4 15e4 15e4 15e4 3e4 3e4 3e4 3e4 6e4 6e4 6e4 6e4 12e4 12e4 12e4 12e4 3e5 3e5 3e5 3e5",
	["moray_eel"] = "16e3 16e3 16e3 16e3 32e3 32e3 32e3 32e3 64e3 64e3 64e3 64e3 16e4 16e4 16e4 16e4 24e3 24e3 24e3 24e3 48e3 48e3 48e3 48e3 96e3 96e3 96e3 96e3 24e4 24e4 24e4 24e4 4e4 4e4 4e4 4e4 8e4 8e4 8e4 8e4 16e4 16e4 16e4 16e4 4e5 4e5 4e5 4e5 8e4 8e4 8e4 8e4 16e4 16e4 16e4 16e4 32e4 32e4 32e4 32e4 8e5 8e5 8e5 8e5",
	["leafy_sea_dragon"] = "5e4 5e4 5e4 5e4 1e5 1e5 1e5 1e5 2e5 2e5 2e5 2e5 5e5 5e5 5e5 5e5 75e3 75e3 75e3 75e3 15e4 15e4 15e4 15e4 3e5 3e5 3e5 3e5 75e4 75e4 75e4 75e4 125e3 125e3 125e3 125e3 25e4 25e4 25e4 25e4 5e5 5e5 5e5 5e5 125e4 125e4 125e4 125e4 25e4 25e4 25e4 25e4 5e5 5e5 5e5 5e5 1e6 1e6 1e6 1e6 25e5 25e5 25e5 25e5",
	["giant_pacific_octopus"] = "12e4 12e4 12e4 12e4 24e4 24e4 24e4 24e4 48e4 48e4 48e4 48e4 12e5 12e5 12e5 12e5 18e4 18e4 18e4 18e4 36e4 36e4 36e4 36e4 72e4 72e4 72e4 72e4 18e5 18e5 18e5 18e5 3e5 3e5 3e5 3e5 6e5 6e5 6e5 6e5 12e5 12e5 12e5 12e5 3e6 3e6 3e6 3e6 6e5 6e5 6e5 6e5 12e5 12e5 12e5 12e5 24e5 24e5 24e5 24e5 6e6 6e6 6e6 6e6",
	["kelp_stag"] = "6e5 6e5 6e5 6e5 12e5 12e5 12e5 12e5 24e5 24e5 24e5 24e5 6e6 6e6 6e6 6e6 9e5 9e5 9e5 9e5 18e5 18e5 18e5 18e5 36e5 36e5 36e5 36e5 9e6 9e6 9e6 9e6 15e5 15e5 15e5 15e5 3e6 3e6 3e6 3e6 6e6 6e6 6e6 6e6 15e6 15e6 15e6 15e6 3e6 3e6 3e6 3e6 6e6 6e6 6e6 6e6 12e6 12e6 12e6 12e6 3e7 3e7 3e7 3e7",
	["lanternfish"] = "2e5 2e5 2e5 2e5 4e5 4e5 4e5 4e5 8e5 8e5 8e5 8e5 2e6 2e6 2e6 2e6 3e5 3e5 3e5 3e5 6e5 6e5 6e5 6e5 12e5 12e5 12e5 12e5 3e6 3e6 3e6 3e6 5e5 5e5 5e5 5e5 1e6 1e6 1e6 1e6 2e6 2e6 2e6 2e6 5e6 5e6 5e6 5e6 1e6 1e6 1e6 1e6 2e6 2e6 2e6 2e6 4e6 4e6 4e6 4e6 1e7 1e7 1e7 1e7",
	["hatchetfish"] = "6e5 6e5 6e5 6e5 12e5 12e5 12e5 12e5 24e5 24e5 24e5 24e5 6e6 6e6 6e6 6e6 9e5 9e5 9e5 9e5 18e5 18e5 18e5 18e5 36e5 36e5 36e5 36e5 9e6 9e6 9e6 9e6 15e5 15e5 15e5 15e5 3e6 3e6 3e6 3e6 6e6 6e6 6e6 6e6 15e6 15e6 15e6 15e6 3e6 3e6 3e6 3e6 6e6 6e6 6e6 6e6 12e6 12e6 12e6 12e6 3e7 3e7 3e7 3e7",
	["moon_jelly"] = "16e5 16e5 16e5 16e5 32e5 32e5 32e5 32e5 64e5 64e5 64e5 64e5 16e6 16e6 16e6 16e6 24e5 24e5 24e5 24e5 48e5 48e5 48e5 48e5 96e5 96e5 96e5 96e5 24e6 24e6 24e6 24e6 4e6 4e6 4e6 4e6 8e6 8e6 8e6 8e6 16e6 16e6 16e6 16e6 4e7 4e7 4e7 4e7 8e6 8e6 8e6 8e6 16e6 16e6 16e6 16e6 32e6 32e6 32e6 32e6 8e7 8e7 8e7 8e7",
	["oarfish"] = "5e6 5e6 5e6 5e6 1e7 1e7 1e7 1e7 2e7 2e7 2e7 2e7 5e7 5e7 5e7 5e7 75e5 75e5 75e5 75e5 15e6 15e6 15e6 15e6 3e7 3e7 3e7 3e7 75e6 75e6 75e6 75e6 125e5 125e5 125e5 125e5 25e6 25e6 25e6 25e6 5e7 5e7 5e7 5e7 125e6 125e6 125e6 125e6 25e6 25e6 25e6 25e6 5e7 5e7 5e7 5e7 1e8 1e8 1e8 1e8 25e7 25e7 25e7 25e7",
	["giant_squid"] = "12e6 12e6 12e6 12e6 24e6 24e6 24e6 24e6 48e6 48e6 48e6 48e6 12e7 12e7 12e7 12e7 18e6 18e6 18e6 18e6 36e6 36e6 36e6 36e6 72e6 72e6 72e6 72e6 18e7 18e7 18e7 18e7 3e7 3e7 3e7 3e7 6e7 6e7 6e7 6e7 12e7 12e7 12e7 12e7 3e8 3e8 3e8 3e8 6e7 6e7 6e7 6e7 12e7 12e7 12e7 12e7 24e7 24e7 24e7 24e7 6e8 6e8 6e8 6e8",
	["dusk_kite"] = "6e7 6e7 6e7 6e7 12e7 12e7 12e7 12e7 24e7 24e7 24e7 24e7 6e8 6e8 6e8 6e8 9e7 9e7 9e7 9e7 18e7 18e7 18e7 18e7 36e7 36e7 36e7 36e7 9e8 9e8 9e8 9e8 15e7 15e7 15e7 15e7 3e8 3e8 3e8 3e8 6e8 6e8 6e8 6e8 15e8 15e8 15e8 15e8 3e8 3e8 3e8 3e8 6e8 6e8 6e8 6e8 12e8 12e8 12e8 12e8 3e9 3e9 3e9 3e9",
	["viperfish"] = "4e7 4e7 4e7 4e7 8e7 8e7 8e7 8e7 16e7 16e7 16e7 16e7 4e8 4e8 4e8 4e8 6e7 6e7 6e7 6e7 12e7 12e7 12e7 12e7 24e7 24e7 24e7 24e7 6e8 6e8 6e8 6e8 1e8 1e8 1e8 1e8 2e8 2e8 2e8 2e8 4e8 4e8 4e8 4e8 1e9 1e9 1e9 1e9 2e8 2e8 2e8 2e8 4e8 4e8 4e8 4e8 8e8 8e8 8e8 8e8 2e9 2e9 2e9 2e9",
	["dumbo_octopus"] = "16e7 16e7 16e7 16e7 32e7 32e7 32e7 32e7 64e7 64e7 64e7 64e7 16e8 16e8 16e8 16e8 24e7 24e7 24e7 24e7 48e7 48e7 48e7 48e7 96e7 96e7 96e7 96e7 24e8 24e8 24e8 24e8 4e8 4e8 4e8 4e8 8e8 8e8 8e8 8e8 16e8 16e8 16e8 16e8 4e9 4e9 4e9 4e9 8e8 8e8 8e8 8e8 16e8 16e8 16e8 16e8 32e8 32e8 32e8 32e8 8e9 8e9 8e9 8e9",
	["anglerfish"] = "64e7 64e7 64e7 64e7 128e7 128e7 128e7 128e7 256e7 256e7 256e7 256e7 64e8 64e8 64e8 64e8 96e7 96e7 96e7 96e7 192e7 192e7 192e7 192e7 384e7 384e7 384e7 384e7 96e8 96e8 96e8 96e8 16e8 16e8 16e8 16e8 32e8 32e8 32e8 32e8 64e8 64e8 64e8 64e8 16e9 16e9 16e9 16e9 32e8 32e8 32e8 32e8 64e8 64e8 64e8 64e8 128e8 128e8 128e8 128e8 32e9 32e9 32e9 32e9",
	["gulper_eel"] = "4e9 4e9 4e9 4e9 8e9 8e9 8e9 8e9 16e9 16e9 16e9 16e9 4e10 4e10 4e10 4e10 6e9 6e9 6e9 6e9 12e9 12e9 12e9 12e9 24e9 24e9 24e9 24e9 6e10 6e10 6e10 6e10 1e10 1e10 1e10 1e10 2e10 2e10 2e10 2e10 4e10 4e10 4e10 4e10 1e11 1e11 1e11 1e11 2e10 2e10 2e10 2e10 4e10 4e10 4e10 4e10 8e10 8e10 8e10 8e10 2e11 2e11 2e11 2e11",
	["glass_shark"] = "16e9 16e9 16e9 16e9 32e9 32e9 32e9 32e9 64e9 64e9 64e9 64e9 16e10 16e10 16e10 16e10 24e9 24e9 24e9 24e9 48e9 48e9 48e9 48e9 96e9 96e9 96e9 96e9 24e10 24e10 24e10 24e10 4e10 4e10 4e10 4e10 8e10 8e10 8e10 8e10 16e10 16e10 16e10 16e10 4e11 4e11 4e11 4e11 8e10 8e10 8e10 8e10 16e10 16e10 16e10 16e10 32e10 32e10 32e10 32e10 8e11 8e11 8e11 8e11",
	["midnight_sun"] = "1e11 1e11 1e11 1e11 2e11 2e11 2e11 2e11 4e11 4e11 4e11 4e11 1e12 1e12 1e12 1e12 15e10 15e10 15e10 15e10 3e11 3e11 3e11 3e11 6e11 6e11 6e11 6e11 15e11 15e11 15e11 15e11 25e10 25e10 25e10 25e10 5e11 5e11 5e11 5e11 1e12 1e12 1e12 1e12 25e11 25e11 25e11 25e11 5e11 5e11 5e11 5e11 1e12 1e12 1e12 1e12 2e12 2e12 2e12 2e12 5e12 5e12 5e12 5e12",
	["tile_fish"] = "2e10 2e10 2e10 2e10 4e10 4e10 4e10 4e10 8e10 8e10 8e10 8e10 2e11 2e11 2e11 2e11 3e10 3e10 3e10 3e10 6e10 6e10 6e10 6e10 12e10 12e10 12e10 12e10 3e11 3e11 3e11 3e11 5e10 5e10 5e10 5e10 1e11 1e11 1e11 1e11 2e11 2e11 2e11 2e11 5e11 5e11 5e11 5e11 1e11 1e11 1e11 1e11 2e11 2e11 2e11 2e11 4e11 4e11 4e11 4e11 1e12 1e12 1e12 1e12",
	["coin_lobster"] = "8e10 8e10 8e10 8e10 16e10 16e10 16e10 16e10 32e10 32e10 32e10 32e10 8e11 8e11 8e11 8e11 12e10 12e10 12e10 12e10 24e10 24e10 24e10 24e10 48e10 48e10 48e10 48e10 12e11 12e11 12e11 12e11 2e11 2e11 2e11 2e11 4e11 4e11 4e11 4e11 8e11 8e11 8e11 8e11 2e12 2e12 2e12 2e12 4e11 4e11 4e11 4e11 8e11 8e11 8e11 8e11 16e11 16e11 16e11 16e11 4e12 4e12 4e12 4e12",
	["bell_jelly"] = "32e10 32e10 32e10 32e10 64e10 64e10 64e10 64e10 128e10 128e10 128e10 128e10 32e11 32e11 32e11 32e11 48e10 48e10 48e10 48e10 96e10 96e10 96e10 96e10 192e10 192e10 192e10 192e10 48e11 48e11 48e11 48e11 8e11 8e11 8e11 8e11 16e11 16e11 16e11 16e11 32e11 32e11 32e11 32e11 8e12 8e12 8e12 8e12 16e11 16e11 16e11 16e11 32e11 32e11 32e11 32e11 64e11 64e11 64e11 64e11 16e12 16e12 16e12 16e12",
	["gargoyle_ray"] = "2e12 2e12 2e12 2e12 4e12 4e12 4e12 4e12 8e12 8e12 8e12 8e12 2e13 2e13 2e13 2e13 3e12 3e12 3e12 3e12 6e12 6e12 6e12 6e12 12e12 12e12 12e12 12e12 3e13 3e13 3e13 3e13 5e12 5e12 5e12 5e12 1e13 1e13 1e13 1e13 2e13 2e13 2e13 2e13 5e13 5e13 5e13 5e13 1e13 1e13 1e13 1e13 2e13 2e13 2e13 2e13 4e13 4e13 4e13 4e13 1e14 1e14 1e14 1e14",
	["cathedral_turtle"] = "8e12 8e12 8e12 8e12 16e12 16e12 16e12 16e12 32e12 32e12 32e12 32e12 8e13 8e13 8e13 8e13 12e12 12e12 12e12 12e12 24e12 24e12 24e12 24e12 48e12 48e12 48e12 48e12 12e13 12e13 12e13 12e13 2e13 2e13 2e13 2e13 4e13 4e13 4e13 4e13 8e13 8e13 8e13 8e13 2e14 2e14 2e14 2e14 4e13 4e13 4e13 4e13 8e13 8e13 8e13 8e13 16e13 16e13 16e13 16e13 4e14 4e14 4e14 4e14",
	["clocktower_kraken"] = "5e13 5e13 5e13 5e13 1e14 1e14 1e14 1e14 2e14 2e14 2e14 2e14 5e14 5e14 5e14 5e14 75e12 75e12 75e12 75e12 15e13 15e13 15e13 15e13 3e14 3e14 3e14 3e14 75e13 75e13 75e13 75e13 125e12 125e12 125e12 125e12 25e13 25e13 25e13 25e13 5e14 5e14 5e14 5e14 125e13 125e13 125e13 125e13 25e13 25e13 25e13 25e13 5e14 5e14 5e14 5e14 1e15 1e15 1e15 1e15 25e14 25e14 25e14 25e14",
	["snailfish"] = "2e13 2e13 2e13 2e13 4e13 4e13 4e13 4e13 8e13 8e13 8e13 8e13 2e14 2e14 2e14 2e14 3e13 3e13 3e13 3e13 6e13 6e13 6e13 6e13 12e13 12e13 12e13 12e13 3e14 3e14 3e14 3e14 5e13 5e13 5e13 5e13 1e14 1e14 1e14 1e14 2e14 2e14 2e14 2e14 5e14 5e14 5e14 5e14 1e14 1e14 1e14 1e14 2e14 2e14 2e14 2e14 4e14 4e14 4e14 4e14 1e15 1e15 1e15 1e15",
	["ghost_shark"] = "8e13 8e13 8e13 8e13 16e13 16e13 16e13 16e13 32e13 32e13 32e13 32e13 8e14 8e14 8e14 8e14 12e13 12e13 12e13 12e13 24e13 24e13 24e13 24e13 48e13 48e13 48e13 48e13 12e14 12e14 12e14 12e14 2e14 2e14 2e14 2e14 4e14 4e14 4e14 4e14 8e14 8e14 8e14 8e14 2e15 2e15 2e15 2e15 4e14 4e14 4e14 4e14 8e14 8e14 8e14 8e14 16e14 16e14 16e14 16e14 4e15 4e15 4e15 4e15",
	["black_dragonfish"] = "32e13 32e13 32e13 32e13 64e13 64e13 64e13 64e13 128e13 128e13 128e13 128e13 32e14 32e14 32e14 32e14 48e13 48e13 48e13 48e13 96e13 96e13 96e13 96e13 192e13 192e13 192e13 192e13 48e14 48e14 48e14 48e14 8e14 8e14 8e14 8e14 16e14 16e14 16e14 16e14 32e14 32e14 32e14 32e14 8e15 8e15 8e15 8e15 16e14 16e14 16e14 16e14 32e14 32e14 32e14 32e14 64e14 64e14 64e14 64e14 16e15 16e15 16e15 16e15",
	["sawtooth_whale"] = "2e15 2e15 2e15 2e15 4e15 4e15 4e15 4e15 8e15 8e15 8e15 8e15 2e16 2e16 2e16 2e16 3e15 3e15 3e15 3e15 6e15 6e15 6e15 6e15 12e15 12e15 12e15 12e15 3e16 3e16 3e16 3e16 5e15 5e15 5e15 5e15 1e16 1e16 1e16 1e16 2e16 2e16 2e16 2e16 5e16 5e16 5e16 5e16 1e16 1e16 1e16 1e16 2e16 2e16 2e16 2e16 4e16 4e16 4e16 4e16 1e17 1e17 1e17 1e17",
	["megalodon"] = "8e15 8e15 8e15 8e15 16e15 16e15 16e15 16e15 32e15 32e15 32e15 32e15 8e16 8e16 8e16 8e16 12e15 12e15 12e15 12e15 24e15 24e15 24e15 24e15 48e15 48e15 48e15 48e15 12e16 12e16 12e16 12e16 2e16 2e16 2e16 2e16 4e16 4e16 4e16 4e16 8e16 8e16 8e16 8e16 2e17 2e17 2e17 2e17 4e16 4e16 4e16 4e16 8e16 8e16 8e16 8e16 16e16 16e16 16e16 16e16 4e17 4e17 4e17 4e17",
	["the_trench"] = "5e16 5e16 5e16 5e16 1e17 1e17 1e17 1e17 2e17 2e17 2e17 2e17 5e17 5e17 5e17 5e17 75e15 75e15 75e15 75e15 15e16 15e16 15e16 15e16 3e17 3e17 3e17 3e17 75e16 75e16 75e16 75e16 125e15 125e15 125e15 125e15 25e16 25e16 25e16 25e16 5e17 5e17 5e17 5e17 125e16 125e16 125e16 125e16 25e16 25e16 25e16 25e16 5e17 5e17 5e17 5e17 1e18 1e18 1e18 1e18 25e17 25e17 25e17 25e17",
	["cinder_shrimp"] = "2e16 2e16 2e16 2e16 4e16 4e16 4e16 4e16 8e16 8e16 8e16 8e16 2e17 2e17 2e17 2e17 3e16 3e16 3e16 3e16 6e16 6e16 6e16 6e16 12e16 12e16 12e16 12e16 3e17 3e17 3e17 3e17 5e16 5e16 5e16 5e16 1e17 1e17 1e17 1e17 2e17 2e17 2e17 2e17 5e17 5e17 5e17 5e17 1e17 1e17 1e17 1e17 2e17 2e17 2e17 2e17 4e17 4e17 4e17 4e17 1e18 1e18 1e18 1e18",
	["basalt_crab"] = "1e17 1e17 1e17 1e17 2e17 2e17 2e17 2e17 4e17 4e17 4e17 4e17 1e18 1e18 1e18 1e18 15e16 15e16 15e16 15e16 3e17 3e17 3e17 3e17 6e17 6e17 6e17 6e17 15e17 15e17 15e17 15e17 25e16 25e16 25e16 25e16 5e17 5e17 5e17 5e17 1e18 1e18 1e18 1e18 25e17 25e17 25e17 25e17 5e17 5e17 5e17 5e17 1e18 1e18 1e18 1e18 2e18 2e18 2e18 2e18 5e18 5e18 5e18 5e18",
	["lava_eel"] = "5e17 5e17 5e17 5e17 1e18 1e18 1e18 1e18 2e18 2e18 2e18 2e18 5e18 5e18 5e18 5e18 75e16 75e16 75e16 75e16 15e17 15e17 15e17 15e17 3e18 3e18 3e18 3e18 75e17 75e17 75e17 75e17 125e16 125e16 125e16 125e16 25e17 25e17 25e17 25e17 5e18 5e18 5e18 5e18 125e17 125e17 125e17 125e17 25e17 25e17 25e17 25e17 5e18 5e18 5e18 5e18 1e19 1e19 1e19 1e19 25e18 25e18 25e18 25e18",
	["chimney_squid"] = "4e18 4e18 4e18 4e18 8e18 8e18 8e18 8e18 16e18 16e18 16e18 16e18 4e19 4e19 4e19 4e19 6e18 6e18 6e18 6e18 12e18 12e18 12e18 12e18 24e18 24e18 24e18 24e18 6e19 6e19 6e19 6e19 1e19 1e19 1e19 1e19 2e19 2e19 2e19 2e19 4e19 4e19 4e19 4e19 1e20 1e20 1e20 1e20 2e19 2e19 2e19 2e19 4e19 4e19 4e19 4e19 8e19 8e19 8e19 8e19 2e20 2e20 2e20 2e20",
	["obsidian_orca"] = "5e19 5e19 5e19 5e19 1e20 1e20 1e20 1e20 2e20 2e20 2e20 2e20 5e20 5e20 5e20 5e20 75e18 75e18 75e18 75e18 15e19 15e19 15e19 15e19 3e20 3e20 3e20 3e20 75e19 75e19 75e19 75e19 125e18 125e18 125e18 125e18 25e19 25e19 25e19 25e19 5e20 5e20 5e20 5e20 125e19 125e19 125e19 125e19 25e19 25e19 25e19 25e19 5e20 5e20 5e20 5e20 1e21 1e21 1e21 1e21 25e20 25e20 25e20 25e20",
	["caldera_titan"] = "4e20 4e20 4e20 4e20 8e20 8e20 8e20 8e20 16e20 16e20 16e20 16e20 4e21 4e21 4e21 4e21 6e20 6e20 6e20 6e20 12e20 12e20 12e20 12e20 24e20 24e20 24e20 24e20 6e21 6e21 6e21 6e21 1e21 1e21 1e21 1e21 2e21 2e21 2e21 2e21 4e21 4e21 4e21 4e21 1e22 1e22 1e22 1e22 2e21 2e21 2e21 2e21 4e21 4e21 4e21 4e21 8e21 8e21 8e21 8e21 2e22 2e22 2e22 2e22",
	["trilobite"] = "1e20 1e20 1e20 1e20 2e20 2e20 2e20 2e20 4e20 4e20 4e20 4e20 1e21 1e21 1e21 1e21 15e19 15e19 15e19 15e19 3e20 3e20 3e20 3e20 6e20 6e20 6e20 6e20 15e20 15e20 15e20 15e20 25e19 25e19 25e19 25e19 5e20 5e20 5e20 5e20 1e21 1e21 1e21 1e21 25e20 25e20 25e20 25e20 5e20 5e20 5e20 5e20 1e21 1e21 1e21 1e21 2e21 2e21 2e21 2e21 5e21 5e21 5e21 5e21",
	["ammonite"] = "5e20 5e20 5e20 5e20 1e21 1e21 1e21 1e21 2e21 2e21 2e21 2e21 5e21 5e21 5e21 5e21 75e19 75e19 75e19 75e19 15e20 15e20 15e20 15e20 3e21 3e21 3e21 3e21 75e20 75e20 75e20 75e20 125e19 125e19 125e19 125e19 25e20 25e20 25e20 25e20 5e21 5e21 5e21 5e21 125e20 125e20 125e20 125e20 25e20 25e20 25e20 25e20 5e21 5e21 5e21 5e21 1e22 1e22 1e22 1e22 25e21 25e21 25e21 25e21",
	["dunkleosteus"] = "25e20 25e20 25e20 25e20 5e21 5e21 5e21 5e21 1e22 1e22 1e22 1e22 25e21 25e21 25e21 25e21 375e19 375e19 375e19 375e19 75e20 75e20 75e20 75e20 15e21 15e21 15e21 15e21 375e20 375e20 375e20 375e20 625e19 625e19 625e19 625e19 125e20 125e20 125e20 125e20 25e21 25e21 25e21 25e21 625e20 625e20 625e20 625e20 125e20 125e20 125e20 125e20 25e21 25e21 25e21 25e21 5e22 5e22 5e22 5e22 125e21 125e21 125e21 125e21",
	["plesiosaur"] = "2e22 2e22 2e22 2e22 4e22 4e22 4e22 4e22 8e22 8e22 8e22 8e22 2e23 2e23 2e23 2e23 3e22 3e22 3e22 3e22 6e22 6e22 6e22 6e22 12e22 12e22 12e22 12e22 3e23 3e23 3e23 3e23 5e22 5e22 5e22 5e22 1e23 1e23 1e23 1e23 2e23 2e23 2e23 2e23 5e23 5e23 5e23 5e23 1e23 1e23 1e23 1e23 2e23 2e23 2e23 2e23 4e23 4e23 4e23 4e23 1e24 1e24 1e24 1e24",
	["mosasaurus"] = "25e22 25e22 25e22 25e22 5e23 5e23 5e23 5e23 1e24 1e24 1e24 1e24 25e23 25e23 25e23 25e23 375e21 375e21 375e21 375e21 75e22 75e22 75e22 75e22 15e23 15e23 15e23 15e23 375e22 375e22 375e22 375e22 625e21 625e21 625e21 625e21 125e22 125e22 125e22 125e22 25e23 25e23 25e23 25e23 625e22 625e22 625e22 625e22 125e22 125e22 125e22 125e22 25e23 25e23 25e23 25e23 5e24 5e24 5e24 5e24 125e23 125e23 125e23 125e23",
	["fossil_king"] = "2e24 2e24 2e24 2e24 4e24 4e24 4e24 4e24 8e24 8e24 8e24 8e24 2e25 2e25 2e25 2e25 3e24 3e24 3e24 3e24 6e24 6e24 6e24 6e24 12e24 12e24 12e24 12e24 3e25 3e25 3e25 3e25 5e24 5e24 5e24 5e24 1e25 1e25 1e25 1e25 2e25 2e25 2e25 2e25 5e25 5e25 5e25 5e25 1e25 1e25 1e25 1e25 2e25 2e25 2e25 2e25 4e25 4e25 4e25 4e25 1e26 1e26 1e26 1e26",
	["marble_seahorse"] = "1e24 1e24 1e24 1e24 2e24 2e24 2e24 2e24 4e24 4e24 4e24 4e24 1e25 1e25 1e25 1e25 15e23 15e23 15e23 15e23 3e24 3e24 3e24 3e24 6e24 6e24 6e24 6e24 15e24 15e24 15e24 15e24 25e23 25e23 25e23 25e23 5e24 5e24 5e24 5e24 1e25 1e25 1e25 1e25 25e24 25e24 25e24 25e24 5e24 5e24 5e24 5e24 1e25 1e25 1e25 1e25 2e25 2e25 2e25 2e25 5e25 5e25 5e25 5e25",
	["shield_ray"] = "5e24 5e24 5e24 5e24 1e25 1e25 1e25 1e25 2e25 2e25 2e25 2e25 5e25 5e25 5e25 5e25 75e23 75e23 75e23 75e23 15e24 15e24 15e24 15e24 3e25 3e25 3e25 3e25 75e24 75e24 75e24 75e24 125e23 125e23 125e23 125e23 25e24 25e24 25e24 25e24 5e25 5e25 5e25 5e25 125e24 125e24 125e24 125e24 25e24 25e24 25e24 25e24 5e25 5e25 5e25 5e25 1e26 1e26 1e26 1e26 25e25 25e25 25e25 25e25",
	["trident_narwhal"] = "4e25 4e25 4e25 4e25 8e25 8e25 8e25 8e25 16e25 16e25 16e25 16e25 4e26 4e26 4e26 4e26 6e25 6e25 6e25 6e25 12e25 12e25 12e25 12e25 24e25 24e25 24e25 24e25 6e26 6e26 6e26 6e26 1e26 1e26 1e26 1e26 2e26 2e26 2e26 2e26 4e26 4e26 4e26 4e26 1e27 1e27 1e27 1e27 2e26 2e26 2e26 2e26 4e26 4e26 4e26 4e26 8e26 8e26 8e26 8e26 2e27 2e27 2e27 2e27",
	["palace_lionfish"] = "5e26 5e26 5e26 5e26 1e27 1e27 1e27 1e27 2e27 2e27 2e27 2e27 5e27 5e27 5e27 5e27 75e25 75e25 75e25 75e25 15e26 15e26 15e26 15e26 3e27 3e27 3e27 3e27 75e26 75e26 75e26 75e26 125e25 125e25 125e25 125e25 25e26 25e26 25e26 25e26 5e27 5e27 5e27 5e27 125e26 125e26 125e26 125e26 25e26 25e26 25e26 25e26 5e27 5e27 5e27 5e27 1e28 1e28 1e28 1e28 25e27 25e27 25e27 25e27",
	["golden_sea_dragon"] = "5e27 5e27 5e27 5e27 1e28 1e28 1e28 1e28 2e28 2e28 2e28 2e28 5e28 5e28 5e28 5e28 75e26 75e26 75e26 75e26 15e27 15e27 15e27 15e27 3e28 3e28 3e28 3e28 75e27 75e27 75e27 75e27 125e26 125e26 125e26 125e26 25e27 25e27 25e27 25e27 5e28 5e28 5e28 5e28 125e27 125e27 125e27 125e27 25e27 25e27 25e27 25e27 5e28 5e28 5e28 5e28 1e29 1e29 1e29 1e29 25e28 25e28 25e28 25e28",
	["throne_leviathan"] = "5e28 5e28 5e28 5e28 1e29 1e29 1e29 1e29 2e29 2e29 2e29 2e29 5e29 5e29 5e29 5e29 75e27 75e27 75e27 75e27 15e28 15e28 15e28 15e28 3e29 3e29 3e29 3e29 75e28 75e28 75e28 75e28 125e27 125e27 125e27 125e27 25e28 25e28 25e28 25e28 5e29 5e29 5e29 5e29 125e28 125e28 125e28 125e28 25e28 25e28 25e28 25e28 5e29 5e29 5e29 5e29 1e30 1e30 1e30 1e30 25e29 25e29 25e29 25e29",
	["ink_minnow"] = "1e28 1e28 1e28 1e28 2e28 2e28 2e28 2e28 4e28 4e28 4e28 4e28 1e29 1e29 1e29 1e29 15e27 15e27 15e27 15e27 3e28 3e28 3e28 3e28 6e28 6e28 6e28 6e28 15e28 15e28 15e28 15e28 25e27 25e27 25e27 25e27 5e28 5e28 5e28 5e28 1e29 1e29 1e29 1e29 25e28 25e28 25e28 25e28 5e28 5e28 5e28 5e28 1e29 1e29 1e29 1e29 2e29 2e29 2e29 2e29 5e29 5e29 5e29 5e29",
	["blink_squid"] = "5e28 5e28 5e28 5e28 1e29 1e29 1e29 1e29 2e29 2e29 2e29 2e29 5e29 5e29 5e29 5e29 75e27 75e27 75e27 75e27 15e28 15e28 15e28 15e28 3e29 3e29 3e29 3e29 75e28 75e28 75e28 75e28 125e27 125e27 125e27 125e27 25e28 25e28 25e28 25e28 5e29 5e29 5e29 5e29 125e28 125e28 125e28 125e28 25e28 25e28 25e28 25e28 5e29 5e29 5e29 5e29 1e30 1e30 1e30 1e30 25e29 25e29 25e29 25e29",
	["mirror_ray"] = "4e29 4e29 4e29 4e29 8e29 8e29 8e29 8e29 16e29 16e29 16e29 16e29 4e30 4e30 4e30 4e30 6e29 6e29 6e29 6e29 12e29 12e29 12e29 12e29 24e29 24e29 24e29 24e29 6e30 6e30 6e30 6e30 1e30 1e30 1e30 1e30 2e30 2e30 2e30 2e30 4e30 4e30 4e30 4e30 1e31 1e31 1e31 1e31 2e30 2e30 2e30 2e30 4e30 4e30 4e30 4e30 8e30 8e30 8e30 8e30 2e31 2e31 2e31 2e31",
	["eclipse_shark"] = "5e30 5e30 5e30 5e30 1e31 1e31 1e31 1e31 2e31 2e31 2e31 2e31 5e31 5e31 5e31 5e31 75e29 75e29 75e29 75e29 15e30 15e30 15e30 15e30 3e31 3e31 3e31 3e31 75e30 75e30 75e30 75e30 125e29 125e29 125e29 125e29 25e30 25e30 25e30 25e30 5e31 5e31 5e31 5e31 125e30 125e30 125e30 125e30 25e30 25e30 25e30 25e30 5e31 5e31 5e31 5e31 1e32 1e32 1e32 1e32 25e31 25e31 25e31 25e31",
	["abyssal_hydra"] = "5e31 5e31 5e31 5e31 1e32 1e32 1e32 1e32 2e32 2e32 2e32 2e32 5e32 5e32 5e32 5e32 75e30 75e30 75e30 75e30 15e31 15e31 15e31 15e31 3e32 3e32 3e32 3e32 75e31 75e31 75e31 75e31 125e30 125e30 125e30 125e30 25e31 25e31 25e31 25e31 5e32 5e32 5e32 5e32 125e31 125e31 125e31 125e31 25e31 25e31 25e31 25e31 5e32 5e32 5e32 5e32 1e33 1e33 1e33 1e33 25e32 25e32 25e32 25e32",
	["event_horizon"] = "5e32 5e32 5e32 5e32 1e33 1e33 1e33 1e33 2e33 2e33 2e33 2e33 5e33 5e33 5e33 5e33 75e31 75e31 75e31 75e31 15e32 15e32 15e32 15e32 3e33 3e33 3e33 3e33 75e32 75e32 75e32 75e32 125e31 125e31 125e31 125e31 25e32 25e32 25e32 25e32 5e33 5e33 5e33 5e33 125e32 125e32 125e32 125e32 25e32 25e32 25e32 25e32 5e33 5e33 5e33 5e33 1e34 1e34 1e34 1e34 25e33 25e33 25e33 25e33",
	["comet_goldfish"] = "1e32 1e33 1e34 1e35 2e32 2e33 2e34 2e35 4e32 4e33 4e34 4e35 1e33 1e34 1e35 1e36 15e31 15e32 15e33 15e34 3e32 3e33 3e34 3e35 6e32 6e33 6e34 6e35 15e32 15e33 15e34 15e35 25e31 25e32 25e33 25e34 5e32 5e33 5e34 5e35 1e33 1e34 1e35 1e36 25e32 25e33 25e34 25e35 5e32 5e33 5e34 5e35 1e33 1e34 1e35 1e36 2e33 2e34 2e35 2e36 5e33 5e34 5e35 5e36",
	["orbit_jelly"] = "5e32 5e33 5e34 5e35 1e33 1e34 1e35 1e36 2e33 2e34 2e35 2e36 5e33 5e34 5e35 5e36 75e31 75e32 75e33 75e34 15e32 15e33 15e34 15e35 3e33 3e34 3e35 3e36 75e32 75e33 75e34 75e35 125e31 125e32 125e33 125e34 25e32 25e33 25e34 25e35 5e33 5e34 5e35 5e36 125e32 125e33 125e34 125e35 25e32 25e33 25e34 25e35 5e33 5e34 5e35 5e36 1e34 1e35 1e36 1e37 25e33 25e34 25e35 25e36",
	["aurora_manta"] = "4e33 4e34 4e35 4e36 8e33 8e34 8e35 8e36 16e33 16e34 16e35 16e36 4e34 4e35 4e36 4e37 6e33 6e34 6e35 6e36 12e33 12e34 12e35 12e36 24e33 24e34 24e35 24e36 6e34 6e35 6e36 6e37 1e34 1e35 1e36 1e37 2e34 2e35 2e36 2e37 4e34 4e35 4e36 4e37 1e35 1e36 1e37 1e38 2e34 2e35 2e36 2e37 4e34 4e35 4e36 4e37 8e34 8e35 8e36 8e37 2e35 2e36 2e37 2e38",
	["meteor_shark"] = "5e34 5e35 5e36 5e37 1e35 1e36 1e37 1e38 2e35 2e36 2e37 2e38 5e35 5e36 5e37 5e38 75e33 75e34 75e35 75e36 15e34 15e35 15e36 15e37 3e35 3e36 3e37 3e38 75e34 75e35 75e36 75e37 125e33 125e34 125e35 125e36 25e34 25e35 25e36 25e37 5e35 5e36 5e37 5e38 125e34 125e35 125e36 125e37 25e34 25e35 25e36 25e37 5e35 5e36 5e37 5e38 1e36 1e37 1e38 1e39 25e35 25e36 25e37 25e38",
	["constellation_serpent"] = "5e35 5e36 5e37 5e38 1e36 1e37 1e38 1e39 2e36 2e37 2e38 2e39 5e36 5e37 5e38 5e39 75e34 75e35 75e36 75e37 15e35 15e36 15e37 15e38 3e36 3e37 3e38 3e39 75e35 75e36 75e37 75e38 125e34 125e35 125e36 125e37 25e35 25e36 25e37 25e38 5e36 5e37 5e38 5e39 125e35 125e36 125e37 125e38 25e35 25e36 25e37 25e38 5e36 5e37 5e38 5e39 1e37 1e38 1e39 1e40 25e36 25e37 25e38 25e39",
	["the_last_whale"] = "5e36 5e37 5e38 5e39 1e37 1e38 1e39 1e40 2e37 2e38 2e39 2e40 5e37 5e38 5e39 5e40 75e35 75e36 75e37 75e38 15e36 15e37 15e38 15e39 3e37 3e38 3e39 3e40 75e36 75e37 75e38 75e39 125e35 125e36 125e37 125e38 25e36 25e37 25e38 25e39 5e37 5e38 5e39 5e40 125e36 125e37 125e38 125e39 25e36 25e37 25e38 25e39 5e37 5e38 5e39 5e40 1e38 1e39 1e40 1e41 25e37 25e38 25e39 25e40",
}
local SIZES = { "Standard", "Large", "Giant", "Colossal" }
local MUTS = { "Natural", "Gilded", "Prismatic", "Celestial" }
local function decode(s)
	local m, z = string.match(s, "^(%d+)e(%d+)$")
	if m then
		return m .. string.rep("0", tonumber(z))
	end
	return s
end
return function(B, I, S, Map, Catalog, rowModules)
	local report = {}
	-- 1. BigCash boundaries (the kit's spec)
	local function fails(f, ...)
		assert(not pcall(f, ...), "expected rejection")
	end
	local max = string.rep("9", 120)
	assert(B.valid("0") and B.valid("1") and B.valid(max))
	assert(not B.valid(nil))
	for _, s in ipairs({ "", "00", "01", "-0", "-1", "+4", "2.", "0.1", "1e20", "9K", " 4", "2 ", "7\n", "1\0000", max .. "0", false, {}, 1 }) do
		assert(not B.valid(s))
		fails(B.add, "1", s)
	end
	for _, n in ipairs({ -1, 3.5, 2 ^ 53, 0 / 0, math.huge, "1" }) do
		fails(B.fromSafeInteger, n)
	end
	for _, n in ipairs({ -1, 3.5, 10000001, 0 / 0, math.huge, "1" }) do
		fails(B.divSmall, "1", n)
		fails(B.mulSmall, "1", n)
	end
	assert(B.fromSafeInteger(-0.0) == "0" and B.fromSafeInteger(2 ^ 53 - 1) == "9007199254740991")
	fails(B.sub, "1", "2")
	fails(B.add, max, "1")
	fails(B.mulSmall, max, 2)
	fails(B.divSmall, max, 0)
	assert(B.add(B.sub(max, "1"), "1") == max and B.sub(max, max) == "0")
	assert(B.mulSmall(max, 0) == "0" and B.mulSmall(max, 1) == max)
	assert(B.sub("1" .. string.rep("0", 119), "1") == string.rep("9", 119))
	assert(B.compare(max, max) == 0 and B.compare("99", "100") == -1 and B.compare("100", "99") == 1)
	assert(B.short("0") == "0" and B.short("999") == "999" and B.short("1000") == "1K")
	assert(B.short("1099") == "1.09K" and B.short("12999") == "12.99K" and B.short("999999") == "999.99K")
	assert(B.short("1250000") == "1.25M" and B.short("1100000") == "1.1M")
	assert(B.short("1" .. string.rep("0", 60)) == "1Nod" and B.short("1" .. string.rep("0", 63)) == "1Vg")
	assert(B.short("1" .. string.rep("0", 66)) == "1e66" and B.short(max) == "999.99e117")
	report.bigCashBoundaries = "ok"
	-- 2. the kit's 1,200 seeded cross-checks against exact big integers
	local rowsRun = 0
	local function row(a, b, m, d, sum, cmp, diff, prod, quot, rem, short)
		assert(B.add(a, b) == sum and B.compare(a, b) == cmp, "add/compare row " .. rowsRun)
		assert((cmp < 0 and B.sub(b, a) or B.sub(a, b)) == diff, "sub row " .. rowsRun)
		assert(B.mulSmall(a, m) == prod, "mul row " .. rowsRun)
		local q, r = B.divSmall(a, d)
		assert(q == quot and r == rem, "div row " .. rowsRun)
		assert(B.short(a) == short, "short row " .. rowsRun)
		rowsRun += 1
	end
	for _, mod in ipairs(rowModules or {}) do
		mod(row)
		task.wait()
	end
	report.bigCashRows = rowsRun
	-- 3. every rate: 72 fish x 4 sizes x 4 mutations x 4 Cosmic stages
	local rates = 0
	for id, packed in pairs(EXPECT) do
		local list = string.split(packed, " ")
		local k = 0
		for _, size in ipairs(SIZES) do
			for _, mut in ipairs(MUTS) do
				for stage = 0, 3 do
					k += 1
					local got = I.rate(id, size, mut, stage)
					assert(got == decode(list[k]), "rate " .. id .. " " .. size .. " " .. mut .. " " .. stage .. ": " .. tostring(got))
					rates += 1
				end
			end
		end
	end
	report.rates = rates
	-- 4. the kit's tank, settlement and rejection checks
	local fish = { id = "the_last_whale", size = "Colossal", mutation = "Celestial" }
	local each = I.rate(fish.id, fish.size, fish.mutation, 3)
	assert(B.short(each) == "250Dd")
	local rate = I.total({ fish, fish, fish }, 3, 3, false)
	assert(B.short(rate) == "750Dd")
	assert(B.short(I.total({ fish, fish, fish, fish, fish, fish }, 6, 3, true)) == "3Td")
	assert(not pcall(I.rate, "mini_the_last_whale", "Standard", "Natural", 0))
	assert(not pcall(I.total, { fish, fish, fish, fish }, 3, 3, false))
	local bal, fraction = I.settle("0", "1", 2500, 0)
	assert(bal == "2" and fraction == 500)
	bal, fraction = I.settle(bal, "3", 1500, fraction)
	assert(bal == "7" and fraction == 0)
	bal, fraction = I.settle(bal, rate, 250, 0)
	assert(bal == "187500000000000000000000000000000000000007" and fraction == 0)
	assert(B.short(I.chain[11]) == "15Dc" and B.short(I.bait.cosmic_starfruit) == "40Dc")
	-- the brief's named spot checks
	assert(I.rate("goldfish", "Standard", "Natural", 0) == "1")
	assert(B.short(I.rate("megalodon", "Standard", "Natural", 0)) == "8Qa")
	assert(B.short(I.rate("the_last_whale", "Standard", "Natural", 0)) == "5Ud")
	assert(B.short(I.rate("the_last_whale", "Standard", "Natural", 2)) == "500Ud")
	assert(B.short(I.rate("the_last_whale", "Colossal", "Celestial", 3)) == "250Dd")
	report.incomeChecks = "ok"
	-- 5. Strength (the kit's spec)
	do
		local xp = { 5, 10, 20, 40, 75, 140, 260, 500, 950, 1800, 3400, 6500, 12500, 24000, 50000 }
		local at = { 0, 25, 85, 225, 525, 1200, 2600, 6000, 13000, 30000, 65000, 150000, 325000, 750000, 1600000 }
		local depth = { 0, 50, 200, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 500000 }
		local gates = { 650000, 1500000, 3200000 }
		assert(#S.levels == 15 and #S.depths == 12 and #S.names == 12 and #S.cosmic == 3)
		for i, threshold in ipairs(at) do
			local r = S.level(threshold)
			assert(r.tier == i and r.at == threshold and r.xp == xp[i])
			if i > 1 then
				assert(S.level(threshold - 1).tier == i - 1)
				for mult = 1, 2 do
					local new, gain = S.rep(threshold - 1, mult)
					assert(gain == xp[i - 1] * mult and new == threshold - 1 + gain)
					assert(S.repsToNext(threshold - 1, mult) == 1)
				end
			end
		end
		assert(S.repsToNext(1600000) == nil and S.repsToNext(0) == 5 and S.rep(0) == 5)
		for i, meters in ipairs(depth) do
			assert(S.depths[i] == meters)
			for cap = 1, 12 do
				local a = S.view(meters / 2, cap)
				assert(a.rawDepth == meters and a.rawBiome == i and a.biome == math.min(i, cap))
				assert(a.depth == (cap < i and depth[cap + 1] - 1 or meters))
			end
			if i > 1 then
				assert(S.view(meters / 2 - 1).biome == i - 1)
			end
		end
		for i, meters in ipairs(gates) do
			assert(S.eligible(meters - 1) == i - 1 and S.eligible(meters) == i)
			for owned = 0, 3 do
				local a, b = S.view(meters / 2, 12, owned), S.view(meters / 2, 11, owned)
				assert(a.depth == meters and a.eligible == i and a.applied == owned)
				assert(b.depth == 499999 and b.eligible == 0 and b.applied == owned)
			end
		end
		assert(S.view(5000000).depth == 10000000 and S.view(5000000).applied == 0)
		local visits = { 500000, 650000, 1500000, 3200000 }
		local expected = { { 151, 162, 196, 232 }, { 78, 84, 101, 119 } }
		for mult = 1, 2 do
			local s, n = 0, 0
			for j, m in ipairs(visits) do
				while 2 * s < m do
					local level = S.level(s).tier
					local left = S.repsToNext(s, mult)
					s = S.rep(s, mult)
					n += 1
					if left == 1 then
						assert(S.level(s).tier == level + 1)
					else
						assert(S.repsToNext(s, mult) == left - 1)
					end
				end
				assert(n == expected[mult][j])
			end
		end
		for _, n in ipairs({ -1, 0.5, math.huge, 0 / 0, "2", false, 2 ^ 52 }) do
			assert(not pcall(S.view, n))
		end
		for _, n in ipairs({ 0, 1.2, 13, false }) do
			assert(not pcall(S.view, 0, n))
		end
		for _, n in ipairs({ -1, 1.5, 4, false }) do
			assert(not pcall(S.view, 0, 1, n))
		end
		assert(not pcall(S.rep, 2 ^ 52 - 1) and not pcall(S.rep, 0, 0) and not pcall(S.rep, 0, 3))
		-- the brief's Strength fixtures
		assert(S.view(24).biome == 1 and S.view(25).biome == 2 and S.view(84).biome == 2 and S.level(84).tier == 2 and S.level(85).tier == 3)
		assert(S.view(99).biome == 2 and S.view(100).biome == 3)
		assert(S.view(249999).biome == 11 and S.view(250000).biome == 12 and S.view(250000, 11).depth == 499999)
		assert(S.view(325000).eligible == 1 and S.view(750000).eligible == 2 and S.view(1600000).eligible == 3)
		local s, n = 0, 0
		while s < 250000 do
			s = S.rep(s)
			n += 1
		end
		assert(n == 151 and s == 255100)
	end
	report.strength = "ok"
	-- 6. this game against the kit: ids, zones, tiers, equipment
	if Map and Catalog then
		local count = 0
		for ours, kit in pairs(Map.toKit) do
			assert(I.base[kit], "no income for " .. kit)
			count += 1
		end
		assert(count == 72 and #Catalog.creatures == 72)
		for _, c in ipairs(Catalog.creatures) do
			assert(Map.toKit[c.id], "Catalog creature without an income id: " .. tostring(c.id))
		end
		assert(Map.toKit["72-Prismwake-Sovereign"] == "the_last_whale" and Map.toKit["mini_the_last_whale"] == nil)
		for i, l in ipairs(Catalog.levels) do
			local k = S.levels[i]
			assert(l.at == k.at and l.xp == k.xp, "equipment row " .. i .. " differs from the kit")
		end
		for i, z in ipairs(Catalog.zones) do
			assert(z.depth == S.depths[i] and z.depth == I.reach[i], "zone depth " .. i .. " differs from the kit")
		end
		report.gameAgainstKit = "ok: 72 ids, 15 equipment rows, 12 zone depths"
	end
	return report
end
