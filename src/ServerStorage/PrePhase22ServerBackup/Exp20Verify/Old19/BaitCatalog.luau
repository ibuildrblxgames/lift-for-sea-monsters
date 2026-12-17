--!nonstrict
-- LIFT THE OCEAN! / BaitCatalog (server). From the owner's Bait-and-Fish kit (Server/BaitCatalog.luau,
-- phase 17; before: the Bait-Market kit). The 12 baits of the Bait Shop, in unlock order. EACH LISTED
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
