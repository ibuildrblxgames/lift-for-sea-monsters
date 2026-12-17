--!nonstrict
-- LIFT THE OCEAN! / CashAdapter. Glue between the game (Catalog creature ids such as "01-Sunstar-Koi",
-- any number of tank slots) and the owner's cash kit (BigCash, Income, Strength: kept verbatim beside
-- this file). Pure math and formatting only: it never awards or saves anything.
-- Phase 12 (the Ocean-Economy kit): one earnings roll per fish. A committed catch carries `yieldPct`
-- (100 .. 400) and `catchMeters` (its validated landing, nil = unknown); rate / total read them,
-- stampNew is the only place a new catch gets its yield, migrate gives an old record the neutral 100.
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

-- the nine earnings rolls of the kit (Income.yields): 100 .. 400 %
local YIELD = {}
for _, row in ipairs(Income.yields) do
	YIELD[row.pct] = true
end
Adapter.yields = Income.yields

-- is `pct` one of the nine saved earnings rolls?
function Adapter.validYield(pct)
	return YIELD[pct] == true
end

-- is `meters` a landing this creature can have been caught at? nil (unknown: an old save) is valid
-- and neutral; otherwise whole metres inside the creature's own biome (Income.depthMultiplier).
function Adapter.validMeters(id, meters)
	local kit = Adapter.kitId[id]
	if not kit then
		return false
	end
	if meters == nil then
		return true
	end
	return (pcall(Income.depthMultiplier, kit, meters))
end

-- The Void depth factor of ONE committed catch: 1 everywhere, except a Void creature caught at
-- 100,000 m or deeper (x2 per 50,000 m, 128x at 450,000 .. 499,999 m). nil / unknown = 1.
function Adapter.depthFactor(id, catchMeters)
	local kit = Adapter.kitId[id]
	if not kit then
		return 1
	end
	local ok, factor = pcall(Income.depthMultiplier, kit, catchMeters)
	return ok and factor or 1
end

-- The landing a catch is stamped with (phase 12, decision 4): the depth the lift really used, never
-- more than 2 x the Strength it started with, whole metres, validated by Strength.landing, and only
-- when it lies inside the caught creature's own biome. Anything else (a Studio species override from
-- another biome, a depth that makes no sense) is nil = unknown: a neutral depth factor.
function Adapter.catchMeters(id, startStrength, landedMeters)
	local kit = Adapter.kitId[id]
	if not kit or type(landedMeters) ~= "number" or landedMeters ~= landedMeters then
		return nil
	end
	local okReach, reach = pcall(Strength.reach, startStrength)
	if not okReach then
		return nil
	end
	local meters = math.floor(math.min(landedMeters, reach))
	local ok, landing = pcall(Strength.landing, startStrength, meters)
	if not ok or type(landing) ~= "table" then
		return nil
	end
	if not pcall(Income.depthMultiplier, kit, landing.depth) then
		return nil
	end
	return landing.depth
end

-- The ONE place a new catch gets its earnings roll: Income.stampNew with the catch's already rolled
-- size and mutation, its validated landing and one server ticket 1..10000. `uid` is the profile's
-- integer specimen uid (the kit wants a string: tostring). Returns yieldPct, catchMeters. Throws on
-- anything the kit cannot vouch for (an unknown creature, a bad ticket, a landing outside the biome).
function Adapter.stampNew(id, uid, size, mutation, catchMeters, yieldTicket)
	local kit = assert(Adapter.kitId[id], "NotAFish")
	local record = Income.stampNew({
		id = kit,
		uid = tostring(uid),
		size = SIZE[size] and size or "Standard",
		mutation = MUTATION[mutation] and mutation or "Natural",
		catchMeters = catchMeters,
	}, yieldTicket)
	return record.yieldPct, record.catchMeters
end

-- An EXISTING earning record (a save of before phase 12, or one being loaded): Income.migrate. A
-- missing yieldPct becomes 100 without any roll; a missing landing stays nil. Returns
-- true, yieldPct, catchMeters or false, reason: a malformed record is reported, never replaced.
function Adapter.migrate(id, uid, size, mutation, yieldPct, catchMeters)
	local kit = Adapter.kitId[id]
	if not kit then
		return false, "NotAFish"
	end
	local ok, record = pcall(Income.migrate, {
		id = kit,
		uid = tostring(uid),
		size = SIZE[size] and size or "Standard",
		mutation = MUTATION[mutation] and mutation or "Natural",
		yieldPct = yieldPct,
		catchMeters = catchMeters,
	})
	if not ok then
		return false, tostring(record)
	end
	return true, record.yieldPct, record.catchMeters
end

-- Exact dollars per second of ONE creature, as a canonical digit string. Legacy records without a
-- variant are Standard / Natural. `stage` = the owner's paid Cosmic rank (0..3). `yieldPct` = the
-- saved earnings roll of that copy (nil = 100), `catchMeters` = its saved landing (nil = unknown,
-- neutral). A yield or a landing the kit does not know is NOT replaced: nil, "BadSpecimen".
function Adapter.rate(id, size, mutation, stage, yieldPct, catchMeters)
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	size = SIZE[size] and size or "Standard"
	mutation = MUTATION[mutation] and mutation or "Natural"
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	if yieldPct ~= nil and not YIELD[yieldPct] then
		return nil, "BadSpecimen"
	end
	if catchMeters ~= nil and not pcall(Income.depthMultiplier, kit, catchMeters) then
		return nil, "BadSpecimen"
	end
	return Income.rate(kit, size, mutation, stage, yieldPct, catchMeters)
end

-- Tank total: the sum of the active creatures, then the account 2x cash boost ONCE on the sum.
-- `active` = list of { id = catalogId, size = ?, mutation = ?, yieldPct = ?, catchMeters = ?, uid = ? }
-- (any slot count: 8, or 11 with the `space` pass; the game decides how many slots a player is
-- entitled to). Unknown ids earn nothing; a specimen (uid) is never counted twice.
function Adapter.total(active, stage, doubleCash)
	local amount = "0"
	local seen = {}
	for _, fish in ipairs(active) do
		local uid = fish.uid
		if uid == nil or not seen[uid] then
			if uid ~= nil then
				seen[uid] = true
			end
			local one = Adapter.rate(fish.id, fish.size, fish.mutation, stage, fish.yieldPct, fish.catchMeters)
			if one then
				amount = BigCash.add(amount, one)
			end
		end
	end
	if doubleCash == true then
		amount = BigCash.mulSmall(amount, 2)
	end
	return amount
end

-- The specimen disclosure of the existing odds payloads (Income.disclosure): the three independent
-- roll tables (sizes, mutations, yields; each totalPerRoll = 10,000), the eight Void bands, the
-- owner's Cosmic multiplier and, when `targetMeters` is a landing inside biome `zone`, its depth
-- factor. `stage` = Cosmic rank 0..3, `zone` = biome index 1..12 | nil.
function Adapter.disclosure(stage, zone, targetMeters)
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	if type(zone) ~= "number" or not Income.reach[zone] then
		zone, targetMeters = nil, nil
	end
	if targetMeters ~= nil then
		local ok, info = pcall(Income.disclosure, stage, zone, targetMeters)
		if ok then
			return info
		end
	end
	return Income.disclosure(stage, zone, nil)
end

-- The payout distribution of one creature (Income.distribution): { details, amounts, total }, every
-- amount a digit string, integer weights. `size` / `mutation` nil = integrate over that roll.
function Adapter.distribution(id, stage, size, mutation, doubleCash, catchMeters)
	local kit = Adapter.kitId[id]
	if not kit then
		return nil, "NotAFish"
	end
	stage = (stage == 1 or stage == 2 or stage == 3) and stage or 0
	return Income.distribution(kit, stage, size, mutation, doubleCash == true, catchMeters)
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
