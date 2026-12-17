--!nonstrict
-- LIFT THE OCEAN! / BaitCatalog (server). From the owner's Bait-and-Fish kit (Server/BaitCatalog.luau,
-- phase 17; before: the Bait-Market kit). The 22 baits of the Bait Shop (12, and 10 since phase 28), in unlock order. EACH LISTED
-- PRICE UNLOCKS ONE PERMANENT BAIT: one cash tap buys and equips it, it is never used up, there is
-- no pack, no portion and no re-buy.
-- Changed from the kit file: the prices come from the game's ONE Income module
-- (ReplicatedStorage.Ocean.Income.bait: exact digit strings) and `zoneId` is this game's zone id;
-- every row is checked against the game's zones at load (stage = zone index, depth = the zone's
-- entry depth). Image ids are the client's business (the atlas cell is x, y, 256 x 256).
local Ocean = game:GetService("ReplicatedStorage"):WaitForChild("Ocean")
local Income = require(Ocean:WaitForChild("Income"))
local Config = require(Ocean:WaitForChild("Config"))
local ZONES = Config.tuning.zones

local catalog = {
	{ id = "bread_bite", name = "Bread Bite", stage = 1, depth = 0, zone = "Shallows", bonus = 1, x = 0, y = 0, color = "FFAF36", description = "Crumbs drift out of the cage. Small fish follow the trail.", trail = "A trail of golden crumbs" },
	{ id = "reef_shrimp", name = "Reef Shrimp", stage = 2, depth = 50, zone = "Coral Kingdom", bonus = 2, x = 256, y = 0, color = "FF6A48", description = "Its pink tail flickers between the coral branches.", trail = "Coral-pink flecks" },
	{ id = "kelp_roll", name = "Kelp Roll", stage = 3, depth = 200, zone = "Kelp Forest", bonus = 3, x = 512, y = 0, color = "80EA44", description = "Kelp keeps the salmon together on the way down.", trail = "Curling green ribbons" },
	{ id = "glow_rings", name = "Glow Rings", stage = 4, depth = 500, zone = "Twilight Zone", bonus = 4, x = 768, y = 0, color = "BA7EFF", description = "These squid rings glow violet as the sunlight fades.", trail = "Violet rings" },
	{ id = "lantern_roe", name = "Lantern Roe", stage = 5, depth = 1000, zone = "Midnight Zone", bonus = 5, x = 0, y = 256, color = "FFBE24", description = "Each egg lights up like a tiny lure in the dark.", trail = "Amber dots that blink in pairs" },
	{ id = "crown_claw", name = "Crown Claw", stage = 6, depth = 2500, zone = "Sunken City", bonus = 6, x = 256, y = 256, color = "FF4C4E", description = "Cracked crab shell lets sweet meat scent the sunken streets.", trail = "A golden pulse from the pearl" },
	{ id = "abyss_tuna", name = "Abyss Tuna", stage = 7, depth = 5000, zone = "The Abyss", bonus = 8, x = 512, y = 256, color = "FF378B", description = "Oily tuna leaves a scent trail that deep hunters follow.", trail = "A winding magenta streak" },
	{ id = "lava_lobster", name = "Lava Lobster", stage = 8, depth = 10000, zone = "Volcanic Trench", bonus = 10, x = 768, y = 256, color = "FF6A17", description = "The hot shell keeps the tail steaming past the vents.", trail = "Orange steam bubbles" },
	{ id = "frost_snail", name = "Frost Snail", stage = 9, depth = 25000, zone = "Ancient Ocean", bonus = 12, x = 0, y = 512, color = "50CCFF", description = "An ancient ice shell slowly melts to reveal the soft snail.", trail = "Tiny ice crystals" },
	{ id = "trident_sushi", name = "Trident Sushi", stage = 10, depth = 50000, zone = "Atlantis", bonus = 15, x = 256, y = 512, color = "FFD331", description = "Golden salmon flashes like the spires of Atlantis.", trail = "Three gold glints" },
	{ id = "voidberry", name = "Voidberry", stage = 11, depth = 100000, zone = "The Void", bonus = 18, x = 512, y = 512, color = "C464FF", description = "A ring of purple juice spins around these berries in the dark.", trail = "A violet orbit" },
	{ id = "cosmic_starfruit", name = "Cosmic Starfruit", stage = 12, depth = 500000, zone = "Cosmic Ocean", bonus = 22, x = 768, y = 512, color = "4DFDEF", description = "Each point releases a different color of glowing nectar.", trail = "Five rainbow sparks" },
	-- (phase 28) Beyond Cosmic: ten more permanent baits, one per new biome, unlocked FOR PURCHASE by the
	-- highest confirmed landing at the biome's start (the kit's Server/BaitCatalog.luau). Half-point
	-- bonuses. Their icons are on the second sheet (`sheet = "frontier"`: Icons/Frontier.png, 256 px
	-- tiles, four across; the client binds its approved image id as frontierAtlas); 1..12 keep the
	-- existing sheet (sheet = nil).
	{ id = "lantern_mochi", name = "Lantern Mochi", stage = 13, depth = 1000000, zone = "Lanternwake", bonus = 22.5, x = 0, y = 0, sheet = "frontier", color = "FF6643", description = "Rice cakes wrapped in a leaf glow through red bean paste.", trail = "Warm flecks of rice" },
	{ id = "crystal_pear", name = "Crystal Pear", stage = 14, depth = 2000000, zone = "Glass Orchard", bonus = 23, x = 256, y = 0, sheet = "frontier", color = "FB89DA", description = "A faceted pear drops bright chips of sugar.", trail = "Pink sugar crystals" },
	{ id = "storm_waffle", name = "Storm Waffle", stage = 15, depth = 3000000, zone = "Thunderhead Reef", bonus = 23.5, x = 512, y = 0, sheet = "frontier", color = "FFE250", description = "Pockets of charged syrup crackle between the ridges.", trail = "Electric yellow sparks" },
	{ id = "honey_dipper", name = "Honey Dipper", stage = 16, depth = 4000000, zone = "Honeycomb Hollow", bonus = 24, x = 768, y = 0, sheet = "frontier", color = "FFAC18", description = "Thick gold nectar winds around a carved wooden spindle.", trail = "Golden droplets" },
	{ id = "taffy_twist", name = "Taffy Twist", stage = 17, depth = 5000000, zone = "Moonlit Carnival", bonus = 25, x = 0, y = 256, sheet = "frontier", color = "FF67B9", description = "A striped sweet tied tight at both ends spins as it sinks.", trail = "Pink and mint spirals" },
	{ id = "bamboo_bao", name = "Bamboo Bao", stage = 18, depth = 6000000, zone = "Jade Dragon Pass", bonus = 25.5, x = 256, y = 256, sheet = "frontier", color = "FFBD57", description = "Bamboo leaves hide a soft bun with a golden filling.", trail = "Jade leaf flakes" },
	{ id = "cog_cookie", name = "Cog Cookie", stage = 19, depth = 7000000, zone = "Clockwork Gulf", bonus = 26, x = 512, y = 256, sheet = "frontier", color = "FF9946", description = "A toothed biscuit spins around a jam center.", trail = "Copper crumbs" },
	{ id = "aurora_pop", name = "Aurora Pop", stage = 20, depth = 8000000, zone = "Ribbon Aurora", bonus = 26.5, x = 768, y = 256, sheet = "frontier", color = "EF8FFF", description = "Layers of frozen melon and berry melt in bright bands.", trail = "Bands of rainbow frost" },
	{ id = "rose_macaron", name = "Rose Macaron", stage = 21, depth = 9000000, zone = "Blooming Eclipse", bonus = 27, x = 0, y = 512, sheet = "frontier", color = "FFE081", description = "Two rose shells sandwich a ribbon of luminous cream.", trail = "Drifting rose petals" },
	{ id = "heart_nectar", name = "Heart Nectar", stage = 22, depth = 10000000, zone = "The Worldheart", bonus = 28, x = 256, y = 512, sheet = "frontier", color = "FFD15B", description = "A heart-shaped drop of nectar sits in a tiny gold flower.", trail = "Paired sparks of gold" },
}
for index, food in ipairs(catalog) do
	local zone = assert(ZONES[index], "BaitCatalog: no zone " .. index)
	assert(food.stage == index and food.depth == zone.depth and food.zone == zone.name, "BaitCatalog: " .. food.id .. " does not match zone " .. index)
	food.index = index
	food.zoneId = zone.id
	food.permanent = true
	food.price = assert(Income.bait[food.id], "BaitCatalog: no price for " .. food.id) -- a canonical digit string
	food.icon = string.format("Icons/%02d-%s.png", index, food.id)
	table.freeze(food)
end
return table.freeze(catalog)
