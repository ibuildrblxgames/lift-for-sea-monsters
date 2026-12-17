-- QA-BC Phase 28: expected values from the owner's kit (Balance/Progression.json, Balance/Frontier.json; catalog ids per IDS.md rule). Data only.
-- Rates/prices are generated from the README formula B = 10^(40 + 2(s-13)); QA/Matrix cross-checks them against the kit strings below.
local ROWS = {
	"13|Lanternwake|lantern_mochi|Lantern Mochi|22.5|FF6643|wickfin_puff:Wickfin Puff:2.2,festival_crab:Festival Crab:4,firecracker_koi:Firecracker Koi:8,lantern_tassel:Lantern Tassel:10,fanwing_ray:Fanwing Ray:18,silkcord_eel:Silkcord Eel:28,shrineback_turtle:Shrineback Turtle:36,vermilion_hammerhead:Vermilion Hammerhead:48,thousand_flame_wyrm:Thousand Flame Wyrm:84",
	"14|Glass Orchard|crystal_pear|Crystal Pear|23|FB89DA|pear_pip:Pear Pip:1.8,sugarshard_shrimp:Sugarshard Shrimp:3.6,crystal_guppy:Crystal Guppy:6,gemdrop_cuttle:Gemdrop Cuttle:13,orchid_manta:Orchid Manta:22,vineglass_eel:Vineglass Eel:32,rosy_prism_nautilus:Rosy Prism Nautilus:38,diamond_sawshark:Diamond Sawshark:58,the_orchard_whale:The Orchard Whale:96",
	"15|Thunderhead Reef|storm_waffle|Storm Waffle|23.5|FFE250|static_puff:Static Puff:2.5,stormcurl_snail:Stormcurl Snail:4,thunderkite_sailfin:Thunderkite Sailfin:9,raincloud_jelly:Raincloud Jelly:14,fulminant_ray:Fulminant Ray:25,arcflash_eel:Arcflash Eel:34,fortress_terrapin:Fortress Terrapin:40,voltsplit_orca:Voltsplit Orca:60,skybreaker_leviathan:Skybreaker Leviathan:105",
	"16|Honeycomb Hollow|honey_dipper|Honey Dipper|24|FFAC18|bumble_dot:Bumble Dot:2,nectarclaw_crab:Nectarclaw Crab:4.5,honeystripe_angel:Honeystripe Angel:7,waxcap_octopus:Waxcap Octopus:12,marigold_manta:Marigold Manta:21,queen_bee_eel:Queen Bee Eel:31,honeycomb_tortoise:Honeycomb Tortoise:42,amber_hornshark:Amber Hornshark:54,royal_apiary_whale:Royal Apiary Whale:92",
	"17|Moonlit Carnival|taffy_twist|Taffy Twist|25|FF67B9|popcorn_pip:Popcorn Pip:1.6,taffy_shrimp:Taffy Shrimp:3.5,carousel_betta:Carousel Betta:9,cotton_candy_jelly:Cotton Candy Jelly:15,confetti_ray:Confetti Ray:23,streamer_eel:Streamer Eel:37,pinwheel_nautilus:Pinwheel Nautilus:39,big_top_thresher:Big Top Thresher:64,midway_moon_dragon:Midway Moon Dragon:100",
	"18|Jade Dragon Pass|bamboo_bao|Bamboo Bao|25.5|FFBD57|bamboo_sprout:Bamboo Sprout:2.8,dewbell_snail:Dewbell Snail:5,lotus_carp:Lotus Carp:10,jade_seal_squid:Jade Seal Squid:16,kitefin_manta:Kitefin Manta:26,mosswhisker_wyrm:Mosswhisker Wyrm:41,pagoda_turtle:Pagoda Turtle:46,guardian_lion_shark:Guardian Lion Shark:62,emperor_of_the_pass:Emperor of the Pass:113",
	"19|Clockwork Gulf|cog_cookie|Cog Cookie|26|FF9946|brass_button:Brass Button:1.9,ratchet_crab:Ratchet Crab:4,pendulum_discus:Pendulum Discus:8,minute_bell_jelly:Minute Bell Jelly:11,compass_ray:Compass Ray:24,winding_spring_eel:Winding Spring Eel:39,gearlock_nautilus:Gearlock Nautilus:45,escapement_sawfish:Escapement Sawfish:67,the_hourkeeper:The Hourkeeper:108",
	"20|Ribbon Aurora|aurora_pop|Aurora Pop|26.5|EF8FFF|snowcone_puff:Snowcone Puff:2.4,polar_ribbon_shrimp:Polar Ribbon Shrimp:4,prism_veiltail:Prism Veiltail:9,icicle_cuttle:Icicle Cuttle:17,sundog_ray:Sundog Ray:28,aurora_oarfish:Aurora Oarfish:44,glacier_arch_turtle:Glacier Arch Turtle:48,borealis_orca:Borealis Orca:68,skyveil_narwhal:Skyveil Narwhal:120",
	"21|Blooming Eclipse|rose_macaron|Rose Macaron|27|FFE081|rosebud_pip:Rosebud Pip:1.7,briar_snail:Briar Snail:4.2,hibiscus_lionfish:Hibiscus Lionfish:8,parasol_jelly:Parasol Jelly:16,velvet_petal_manta:Velvet Petal Manta:27,thornvine_eel:Thornvine Eel:42,nightrose_nautilus:Nightrose Nautilus:51,dark_sun_shark:Dark Sun Shark:72,the_last_daylily:The Last Daylily:126",
	"22|The Worldheart|heart_nectar|Heart Nectar|28|FFD15B|heartseed:Heartseed:1.5,halo_crab:Halo Crab:4.8,goldleaf_seraph:Goldleaf Seraph:11,sunroot_octopus:Sunroot Octopus:19,angelwing_manta:Angelwing Manta:34,lifeline_serpent:Lifeline Serpent:52,worldtree_turtle:Worldtree Turtle:66,crown_of_tides:Crown of Tides:85,the_first_leviathan:The First Leviathan:144",
}
-- the kit's exact Common and price strings (Progression.json) for a cross-check of the generator
local KIT = { common13 = "10000000000000000000000000000000000000000", price13 = "640000000000000000000000000000000000000000", common22 = "10000000000000000000000000000000000000000000000000000000000", price22 = "640000000000000000000000000000000000000000000000000000000000", secret22 = "2500000000000000000000000000000000000000000000000000000000000" }
local MULT = { 1, 3, 8, 24, 64, 250 }
local E = { stages = {}, kit = KIT }
local n = 108
for _, line in ipairs(ROWS) do
	local parts = string.split(line, "|")
	local s = tonumber(parts[1])
	local zeros = 40 + 2 * (s - 13)
	local tiers = {}
	for i, m in ipairs(MULT) do
		tiers[i] = tostring(m) .. string.rep("0", zeros)
	end
	local fish = {}
	for _, f in ipairs(string.split(parts[7], ",")) do
		local a = string.split(f, ":")
		n += 1
		local words = {}
		for w in string.gmatch(a[2], "%S+") do
			table.insert(words, string.upper(string.sub(w, 1, 1)) .. string.sub(w, 2))
		end
		table.insert(fish, { kitId = "exp2_" .. a[1], name = a[2], span = tonumber(a[3]), number = n, catalogId = n .. "-" .. table.concat(words, "-") })
	end
	E.stages[s] = { stage = s, name = parts[2], depth = (s - 12) * 1000000, minStrength = (s - 12) * 500000, common = tiers[1], tiers = tiers,
		baitId = parts[3], baitName = parts[4], bonus = tonumber(parts[5]), color = parts[6], price = "64" .. string.rep("0", zeros), fish = fish }
end
assert(E.stages[13].common == KIT.common13 and E.stages[13].price == KIT.price13 and E.stages[22].common == KIT.common22 and E.stages[22].price == KIT.price22 and E.stages[22].tiers[6] == KIT.secret22, "Expected generator disagrees with the kit strings")
return E
