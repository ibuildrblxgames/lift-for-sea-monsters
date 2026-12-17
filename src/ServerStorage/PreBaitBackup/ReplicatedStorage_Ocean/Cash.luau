--!nonstrict
-- LIFT THE OCEAN! / CashAdapter. Glue between the game (Catalog creature ids such as "01-Sunstar-Koi",
-- any number of tank slots) and the owner's cash kit (BigCash, Income, Strength: kept verbatim beside
-- this file). Pure math and formatting only: it never awards or saves anything.
local BigCash = require(script.Parent.BigCash)
local Income = require(script.Parent.Income)
local Strength = require(script.Parent.Strength)

local Adapter = {}
Adapter.BigCash, Adapter.Income, Adapter.Strength = BigCash, Income, Strength

-- Catalog id -> the kit's stable income id. Mini Buddy ids (mini_*) are deliberately absent: a
-- cosmetic buddy earns nothing.
Adapter.kitId = table.freeze({
	["01-Sunstar-Koi"] = "goldfish",
	["02-Firefly-Clownfox"] = "clownfish",
	["03-Thunderpuff"] = "pufferfish",
	["04-Lotus-Isle-Turtle"] = "green_sea_turtle",
	["05-Dawnbreaker-Marlin"] = "sailfish",
	["06-Pearlclaw-Titan"] = "pearl_crab",
	["07-Moonbow-Tang"] = "blue_tang",
	["08-Rosefin-Hippocamp"] = "seahorse",
	["09-Daybreak-Manta"] = "manta_ray",
	["10-Boltjaw-Hammerhead"] = "hammerhead_shark",
	["11-Prism-Bell-Empress"] = "crown_octopus",
	["12-Crownreef-Wyrm"] = "reef_dragon",
	["13-Jade-Whiskercat"] = "kelp_bass",
	["14-Sunseed-Otter"] = "sea_otter",
	["15-Thornspine-Eel"] = "moray_eel",
	["16-Petalbloom-Kirin"] = "leafy_sea_dragon",
	["17-Cinderbloom-Kraken"] = "giant_pacific_octopus",
	["18-Wildtide-Stag"] = "kelp_stag",
	["19-Stardrop-Sprite"] = "lanternfish",
	["20-Glacier-Chick"] = "hatchetfish",
	["21-Moonveil-Jelly"] = "moon_jelly",
	["22-Silkfin-Kirin"] = "oarfish",
	["23-Starspell-Squid"] = "giant_squid",
	["24-Daybreak-Griffin"] = "dusk_kite",
	["25-Voltjaw-Whelp"] = "viperfish",
	["26-Dreamtide-Dumbo"] = "dumbo_octopus",
	["27-Lantern-Lynx"] = "anglerfish",
	["28-Rift-Hydra"] = "gulper_eel",
	["29-Shatterglass-Orca"] = "glass_shark",
	["30-Eclipse-Sunwolf"] = "midnight_sun",
	["31-Opalglass-Koi"] = "tile_fish",
	["32-Crown-Hermit"] = "coin_lobster",
	["33-Chorus-Cherub"] = "bell_jelly",
	["34-Vault-Gargoyle"] = "gargoyle_ray",
	["35-Citadel-Turtle"] = "cathedral_turtle",
	["36-Clocktide-Sovereign"] = "clocktower_kraken",
	["37-Bubble-Sprite"] = "snailfish",
	["38-Veilfin-Phantom"] = "ghost_shark",
	["39-Nightfire-Angler"] = "black_dragonfish",
	["40-Thunder-Sawhorn"] = "sawtooth_whale",
	["41-Gilded-Megalodon"] = "megalodon",
	["42-Abyss-Ape"] = "the_trench",
	["43-Spark-Shrimp"] = "cinder_shrimp",
	["44-Volcano-Claw"] = "basalt_crab",
	["45-Cindercoil-Wyrm"] = "lava_eel",
	["46-Phoenix-Squid"] = "chimney_squid",
	["47-Sunforge-Orca"] = "obsidian_orca",
	["48-Caldera-Lion"] = "caldera_titan",
	["49-Aurora-Trilobite"] = "trilobite",
	["50-Spiral-Seer"] = "ammonite",
	["51-Jade-Ironjaw"] = "dunkleosteus",
	["52-Snowbloom-Spirit"] = "plesiosaur",
	["53-Glacier-Mosasaur"] = "mosasaurus",
	["54-Frostback-Fenrir"] = "fossil_king",
	["55-Pearlfoam-Unicorn"] = "marble_seahorse",
	["56-Sunshield-Ray"] = "shield_ray",
	["57-Stormfork-Narwhal"] = "trident_narwhal",
	["58-Solarflare-Lionfish"] = "palace_lionfish",
	["59-Gilded-Tide-Dragon"] = "golden_sea_dragon",
	["60-Thronebreaker-Orca"] = "throne_leviathan",
	["61-Duskwing-Imp"] = "ink_minnow",
	["62-Moonwatch-Kraken"] = "blink_squid",
	["63-Glasswing-Phantom"] = "mirror_ray",
	["64-Eclipse-Hammerhead"] = "eclipse_shark",
	["65-Nighttide-Hydra"] = "abyssal_hydra",
	["66-Singularity-Wyrm"] = "event_horizon",
	["67-Starwish-Bunnyfin"] = "comet_goldfish",
	["68-Saturn-Jellycat"] = "orbit_jelly",
	["69-Frostwing-Direwolf"] = "aurora_manta",
	["70-Meteor-Megalodon"] = "meteor_shark",
	["71-Starlace-Kirin"] = "constellation_serpent",
	["72-Prismwake-Sovereign"] = "the_last_whale",
})
local catalogId = {}
for ours, kit in pairs(Adapter.kitId) do
	catalogId[kit] = ours
end
Adapter.catalogId = table.freeze(catalogId)

Adapter.sizes = table.freeze({ "Standard", "Large", "Giant", "Colossal" })
Adapter.mutations = table.freeze({ "Natural", "Gilded", "Prismatic", "Celestial" })
local SIZE, MUTATION = {}, {}
for _, n in ipairs(Adapter.sizes) do SIZE[n] = true end
for _, n in ipairs(Adapter.mutations) do MUTATION[n] = true end

-- is this record a creature that can earn?
function Adapter.earns(id)
	return type(id) == "string" and Adapter.kitId[id] ~= nil
end

-- Exact dollars per second of ONE creature, as a canonical digit string. Legacy records without a
-- variant are Standard / Natural. `stage` = the owner's paid Cosmic rank (0..3).
function Adapter.rate(id, size, mutation, stage)
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	size = SIZE[size] and size or "Standard"
	mutation = MUTATION[mutation] and mutation or "Natural"
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	return Income.rate(kit, size, mutation, stage)
end

-- Tank total: the sum of the active creatures, then the account 2x cash boost ONCE on the sum.
-- `active` = list of { id = catalogId, size = ?, mutation = ? } (any slot count: the game decides
-- how many slots a player is entitled to). Unknown ids earn nothing.
function Adapter.total(active, stage, doubleCash)
	local amount = "0"
	for _, fish in ipairs(active) do
		local one = Adapter.rate(fish.id, fish.size, fish.mutation, stage)
		if one then
			amount = BigCash.add(amount, one)
		end
	end
	if doubleCash == true then
		amount = BigCash.mulSmall(amount, 2)
	end
	return amount
end

-- Income.settle in safe steps (the kit asks for intervals of at most 10,000,000 ms).
function Adapter.settle(wallet, rate, elapsedMs, fraction)
	elapsedMs = math.max(0, math.floor(elapsedMs))
	fraction = fraction or 0
	while elapsedMs > 0 do
		local step = math.min(elapsedMs, 10000000)
		wallet, fraction = Income.settle(wallet, rate, step, fraction)
		elapsedMs -= step
	end
	return wallet, fraction
end

-- One-time migration of an old numeric balance. Returns string, thousandths, ok. A balance that is
-- not a finite number below 2^53 is NOT converted (ok = false): keep it for review.
function Adapter.fromLegacy(n)
	if type(n) ~= "number" or n ~= n or n < 0 or n >= 2 ^ 53 then
		return nil, 0, false
	end
	local whole = math.floor(n)
	local milli = math.floor((n - whole) * 1000) -- rounding rule: thousandths, rounded down
	return BigCash.fromSafeInteger(whole), milli, true
end

-- "$1.25Qa": HUD text. Never store or compare this.
function Adapter.short(s)
	return "$" .. BigCash.short(s)
end

local WORDS = {
	"", "thousand", "million", "billion", "trillion", "quadrillion", "quintillion", "sextillion",
	"septillion", "octillion", "nonillion", "decillion", "undecillion", "duodecillion", "tredecillion",
	"quattuordecillion", "quindecillion", "sexdecillion", "septendecillion", "octodecillion",
	"novemdecillion", "vigintillion",
}
-- the inspect screen: every digit with separators, and the suffix spelled out
function Adapter.full(s)
	assert(BigCash.valid(s), "Expected a canonical cash string")
	local out, n = {}, #s
	local head = n % 3
	if head > 0 then
		table.insert(out, string.sub(s, 1, head))
	end
	for i = head + 1, n, 3 do
		table.insert(out, string.sub(s, i, i + 2))
	end
	local group = math.floor((n - 1) / 3)
	return "$" .. table.concat(out, ","), WORDS[group + 1] or ("10^" .. tostring(3 * group))
end

-- DISPLAY ONLY: an approximate number (15 significant digits) for progress bars and "time to the
-- next purchase". Never feed this back into a balance, a price or a comparison.
function Adapter.approx(s)
	assert(BigCash.valid(s), "Expected a canonical cash string")
	local head = string.sub(s, 1, 15)
	return tonumber(head) * 10 ^ (#s - #head)
end

-- seconds until `price` is affordable at `rate` (nil when it never is); display only
function Adapter.secondsTo(balance, rate, price)
	if BigCash.compare(balance, price) >= 0 then
		return 0
	end
	if rate == "0" then
		return nil
	end
	return math.ceil(Adapter.approx(BigCash.sub(price, balance)) / Adapter.approx(rate))
end

return table.freeze(Adapter)
