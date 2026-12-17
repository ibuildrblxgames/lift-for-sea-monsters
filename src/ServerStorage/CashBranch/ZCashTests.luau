--!nonstrict
-- LIFT THE OCEAN! / cash branch self-tests. The kit's own checks (BigCash.test.mjs, Income.test.mjs,
-- Strength.test.mjs) ported to run inside Studio: the fixed assertions are the kit's Luau verbatim, the
-- generated rows are regenerated here with the kit's generator and compared with hashes computed
-- outside Studio with exact integers.
local folder = script.Parent
local B = require(folder.BigCash)
local I = require(folder.Income)
local S = require(folder.Strength)
local A = require(folder.CashAdapter)

local function H(s)
	local h = 0
	for i = 1, #s do
		h = (h * 31 + string.byte(s, i)) % 4294967296
	end
	return h
end

local Tests = {}
local cases = {}
local function case(name, fn)
	table.insert(cases, { name = name, fn = fn })
end

case("BigCash: the kit's fixed assertions", function()

    local function fails(f, ...)
        assert(not pcall(f, ...), "expected rejection")
    end
    local max = string.rep("9",120)
    assert(B.valid("0") and B.valid("1") and B.valid(max))
    assert(not B.valid(nil))
    for _,s in ipairs({"", "00", "01", "-0", "-1", "+4", "2.", "0.1", "1e20", "9K", " 4", "2 ", "7\n", "1\0000", max.."0", false, {}, 1}) do
        assert(not B.valid(s))
        fails(B.add,"1",s)
    end
    for _,n in ipairs({-1, 3.5, 2^53, 0/0, math.huge, "1"}) do fails(B.fromSafeInteger,n) end
    for _,n in ipairs({-1, 3.5, 10000001, 0/0, math.huge, "1"}) do
        fails(B.divSmall,"1",n)
        fails(B.mulSmall,"1",n)
    end
    assert(B.fromSafeInteger(-0.0)=="0" and B.fromSafeInteger(2^53-1)=="9007199254740991")
    fails(B.sub,"1","2")
    fails(B.add,max,"1")
    fails(B.mulSmall,max,2)
    fails(B.divSmall,max,0)
    assert(B.add(B.sub(max,"1"),"1")==max and B.sub(max,max)=="0")
    assert(B.mulSmall(max,0)=="0" and B.mulSmall(max,1)==max)
    assert(B.sub("1"..string.rep("0",119),"1")==string.rep("9",119))
    assert(B.compare(max,max)==0 and B.compare("99","100")==-1 and B.compare("100","99")==1)
    assert(B.short("0")=="0" and B.short("999")=="999" and B.short("1000")=="1K")
    assert(B.short("1099")=="1.09K" and B.short("12999")=="12.99K" and B.short("999999")=="999.99K")
    assert(B.short("1250000")=="1.25M" and B.short("1100000")=="1.1M")
    assert(B.short("1"..string.rep("0",60))=="1Nod" and B.short("1"..string.rep("0",63))=="1Vg")
    assert(B.short("1"..string.rep("0",66))=="1e66" and B.short(max)=="999.99e117")
    local function row(a,b,m,d,sum,cmp,diff,prod,quot,rem,short)
        assert(B.add(a,b)==sum and B.compare(a,b)==cmp)
        assert((if cmp < 0 then B.sub(b,a) else B.sub(a,b))==diff)
        assert(B.mulSmall(a,m)==prod)
        local q,r = B.divSmall(a,d)
        assert(q==quot and r==rem)
        assert(B.short(a)==short)
    end
    
end)

case("BigCash: 1,200 generated rows match exact integer results", function()
	local seed = 734564
	local function rand(k)
		seed = (seed * 1664525 + 1013904223) % 4294967296
		return math.floor(seed / 4294967296 * k)
	end
	local function number(n)
		local t = table.create(n)
		for i = 1, n do
			t[i] = tostring(rand(10))
		end
		local s = string.gsub(table.concat(t), "^0+", "")
		return s == "" and "0" or s
	end
	local expected = { 2382290561, 4122948312, 3337176709, 1455766688, 558314084, 3024817534, 3473388920, 1898180196, 2827589320, 1708907511, 661955368, 1706193437 }
	local buf = {}
	for i = 0, 1199 do
		local a = number(rand(114))
		local b = number(rand(120))
		local m = (i % 11 == 0) and 10000000 or rand(10000001)
		local d = (i % 13 == 0) and 10000000 or (1 + rand(10000000))
		local cmp = B.compare(a, b)
		local q, r = B.divSmall(a, d)
		table.insert(buf, table.concat({ B.add(a, b), tostring(cmp), cmp < 0 and B.sub(b, a) or B.sub(a, b), B.mulSmall(a, m), q, tostring(r), B.short(a) }, "|"))
		if i % 100 == 99 then
			local block = (i + 1) / 100
			assert(H(table.concat(buf, ";")) == expected[block], "rows " .. (i - 98) .. ".." .. (i + 1) .. " differ")
			buf = {}
		end
	end
end)

local ORDER = { "goldfish", "clownfish", "pufferfish", "green_sea_turtle", "sailfish", "pearl_crab", "blue_tang", "seahorse", "manta_ray", "hammerhead_shark", "crown_octopus", "reef_dragon", "kelp_bass", "sea_otter", "moray_eel", "leafy_sea_dragon", "giant_pacific_octopus", "kelp_stag", "lanternfish", "hatchetfish", "moon_jelly", "oarfish", "giant_squid", "dusk_kite", "viperfish", "dumbo_octopus", "anglerfish", "gulper_eel", "glass_shark", "midnight_sun", "tile_fish", "coin_lobster", "bell_jelly", "gargoyle_ray", "cathedral_turtle", "clocktower_kraken", "snailfish", "ghost_shark", "black_dragonfish", "sawtooth_whale", "megalodon", "the_trench", "cinder_shrimp", "basalt_crab", "lava_eel", "chimney_squid", "obsidian_orca", "caldera_titan", "trilobite", "ammonite", "dunkleosteus", "plesiosaur", "mosasaurus", "fossil_king", "marble_seahorse", "shield_ray", "trident_narwhal", "palace_lionfish", "golden_sea_dragon", "throne_leviathan", "ink_minnow", "blink_squid", "mirror_ray", "eclipse_shark", "abyssal_hydra", "event_horizon", "comet_goldfish", "orbit_jelly", "aurora_manta", "meteor_shark", "constellation_serpent", "the_last_whale" }
case("Income: all 4608 rates (72 fish x 4 sizes x 4 mutations x 4 Cosmic ranks) are exact", function()
	local parts = {}
	for _, id in ipairs(ORDER) do
		for _, size in ipairs(A.sizes) do
			for _, mutation in ipairs(A.mutations) do
				for stage = 0, 3 do
					table.insert(parts, I.rate(id, size, mutation, stage))
				end
			end
		end
	end
	assert(#parts == 4608, "count")
	assert(H(table.concat(parts, ",")) == 3953997376, "a rate differs from Data/Income.json")
end)

case("Income: the kit's tank, settlement and rejection checks", function()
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
end)

case("Income: the brief's five named checks", function()
	assert(I.rate("goldfish", "Standard", "Natural", 0) == "1") -- Sunstar Koi $1/s
	assert(B.short(I.rate("megalodon", "Standard", "Natural", 0)) == "8Qa") -- Gilded Megalodon, The Abyss
	assert(B.short(I.rate("the_last_whale", "Standard", "Natural", 0)) == "5Ud") -- a Cosmic Secret
	assert(B.short(I.rate("the_last_whale", "Standard", "Natural", 2)) == "500Ud") -- rank 2
	assert(B.short(I.rate("the_last_whale", "Colossal", "Celestial", 3)) == "250Dd") -- the ceiling
end)

case("Strength: the kit's checks (15 tiers, 144 depth and chain pairs, records, overflow, rep counts)", function()

local xp = {5,10,20,40,75,140,260,500,950,1800,3400,6500,12500,24000,50000}
local at = {0,25,85,225,525,1200,2600,6000,13000,30000,65000,150000,325000,750000,1600000}
local depth = {0,50,200,500,1000,2500,5000,10000,25000,50000,100000,500000}
local gates = {650000,1500000,3200000}
assert(#S.levels == 15 and #S.depths == 12 and #S.names == 12 and #S.cosmic == 3)
for i, threshold in ipairs(at) do
    local row = S.level(threshold)
    assert(row.tier == i and row.at == threshold and row.xp == xp[i])
    if i > 1 then
        assert(S.level(threshold-1).tier == i-1)
        for mult = 1,2 do
            local new, gain = S.rep(threshold-1,mult)
            assert(gain == xp[i-1]*mult and new == threshold-1+gain)
            assert(S.repsToNext(threshold-1,mult) == 1)
        end
    end
end
assert(S.repsToNext(1600000) == nil and S.repsToNext(0) == 5 and S.rep(0) == 5)
for i, meters in ipairs(depth) do
    assert(S.depths[i] == meters)
    for cap=1,12 do
        local a = S.view(meters/2, cap)
        assert(a.rawDepth == meters and a.rawBiome == i and a.biome == math.min(i,cap))
        assert(a.depth == (if cap < i then depth[cap+1]-1 else meters))
    end
    if i > 1 then assert(S.view(meters/2-1).biome == i-1) end
end
for i, meters in ipairs(gates) do
    assert(S.eligible(meters-1)==i-1 and S.eligible(meters)==i)
    for owned=0,3 do
        local a,b = S.view(meters/2,12,owned), S.view(meters/2,11,owned)
        assert(a.depth == meters and a.eligible == i and a.applied == owned)
        assert(b.depth == 499999 and b.eligible == 0 and b.applied == owned)
    end
end
assert(S.view(5000000).depth == 10000000 and S.view(5000000).applied == 0)
local visits = {500000,650000,1500000,3200000}
local expected = {{151,162,196,232},{78,84,101,119}}
for mult=1,2 do
    local s,n = 0,0
    for j,m in ipairs(visits) do
        while 2*s < m do
            local level = S.level(s).tier
            local left = S.repsToNext(s,mult)
            s = S.rep(s,mult)
            n += 1
            if left == 1 then assert(S.level(s).tier == level+1)
            else assert(S.repsToNext(s,mult) == left-1) end
        end
        assert(n == expected[mult][j])
    end
end
for _, n in ipairs({-1,0.5,math.huge,0/0,"2",false,2^52}) do assert(not pcall(S.view,n)) end
for _, n in ipairs({0,1.2,13,false}) do assert(not pcall(S.view,0,n)) end
for _, n in ipairs({-1,1.5,4,false}) do assert(not pcall(S.view,0,1,n)) end
assert(not pcall(S.rep,2^52-1) and not pcall(S.rep,0,0) and not pcall(S.rep,0,3))

end)

case("Strength: the brief's boundary values", function()
	for _, pair in ipairs({ { 24, 1 }, { 25, 2 }, { 84, 2 }, { 85, 3 }, { 249999, 12 }, { 250000, 12 }, { 325000, 13 }, { 750000, 14 }, { 1600000, 15 } }) do
		assert(S.level(pair[1]).tier == pair[2], "tier at " .. pair[1])
	end
	assert(S.view(24).biome == 1 and S.view(25).biome == 2) -- 48 m Shallows, 50 m Coral Kingdom
	assert(S.view(99).biome == 2 and S.view(100).biome == 3) -- 198 m Coral, 200 m Kelp
	assert(S.view(249999).biome == 11 and S.view(250000).biome == 12) -- full chain: 250,000 Strength reaches Cosmic
	assert(S.view(250000, 11).depth == 499999 and S.view(250000, 11).biome == 11) -- chain at 11 stops at 499,999 m
	local s, n = 0, 0
	while s < 250000 do
		s = S.rep(s, 1)
		n += 1
	end
	assert(n == 151 and s == 255100, "the 151st regular rep crosses 250,000")
	assert(S.eligible(650000) == 1 and S.eligible(1500000) == 2 and S.eligible(3200000) == 3 and S.eligible(649999) == 0)
end)

case("Adapter: every Catalog creature maps to a kit id, buddies earn nothing, legacy and display rules", function()
	local n = 0
	for ours, kit in pairs(A.kitId) do
		n += 1
		assert(I.base[kit] ~= nil and A.catalogId[kit] == ours)
		assert(A.rate(ours) == I.base[kit]) -- legacy record: Standard / Natural / rank 0
	end
	assert(n == 72)
	assert(A.rate("01-Sunstar-Koi") == "1" and B.short(A.rate("72-Prismwake-Sovereign", "Colossal", "Celestial", 3)) == "250Dd")
	assert(A.rate("mini_the_last_whale") == nil and not A.earns("mini_the_last_whale") and A.earns("41-Gilded-Megalodon"))
	local eight = {}
	for i = 1, 8 do
		eight[i] = { id = "01-Sunstar-Koi" }
	end
	assert(A.total(eight, 0, false) == "8" and A.total(eight, 0, true) == "16") -- 2x once, on the sum
	assert(A.total({ { id = "mini_orbit_jelly" } }, 0, true) == "0")
	local w, f = A.settle("0", "1", 25000001, 0) -- more than one 10,000,000 ms step
	assert(w == "25000" and f == 1)
	local s, milli, ok = A.fromLegacy(1000020000.75)
	assert(ok and s == "1000020000" and milli == 750)
	assert(select(3, A.fromLegacy(2 ^ 53)) == false and select(3, A.fromLegacy(0 / 0)) == false and select(3, A.fromLegacy(-1)) == false)
	assert(A.short("8000000000000000") == "$8Qa")
	local digits, word = A.full("5000000000000000000000000000000000000")
	assert(digits == "$5,000,000,000,000,000,000,000,000,000,000,000,000" and word == "undecillion")
	assert(A.secondsTo("0", "150000000000000000000000000000000000", "50000000000000000000000000000000000000") == 334) -- 5 m 33 s .. 34 s
	assert(A.secondsTo("10", "1", "5") == 0 and A.secondsTo("0", "0", "5") == nil)
end)

function Tests.run()
	local passed, failed, lines = 0, 0, {}
	for _, c in ipairs(cases) do
		local ok, err = pcall(c.fn)
		if ok then
			passed += 1
			table.insert(lines, "PASS  " .. c.name)
		else
			failed += 1
			table.insert(lines, "FAIL  " .. c.name .. ": " .. tostring(err))
		end
		task.wait()
	end
	return passed, failed, lines
end

return Tests
