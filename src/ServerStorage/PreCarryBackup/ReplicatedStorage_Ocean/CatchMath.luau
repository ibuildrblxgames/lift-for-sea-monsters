--!nonstrict
-- LIFT THE OCEAN! / pure catch maths. No Instances, no randomness of its own:
-- every function is deterministic given its inputs so it can be unit tested with a supplied U.
--
-- ONE luck formula (phase 5): the tier weights, the roll and every percentage live in `LuckyOdds`;
-- rollTier / tierOdds / odds below are thin wrappers around it, so a roll and a displayed chance
-- can never disagree.
--   manual slam    L = (base + food bonus) x (1.5 on a Perfect) x (2 with Royal Feast)  = manualLuck(...)
--   AUTO lift      L = base (2, or 5 with the Aurora Pearl)                              = baseLuck(...)
--   paid 100x slam L = 100 exactly                                                       = boostedLuck(...)
-- Depth luck is RETIRED (phase 9): depthLuck(depth) is 1 for every depth.

local Config = require(script.Parent.Config)
local LuckyOdds = require(script.Parent:WaitForChild("LuckyOdds"))
local Cash = require(script.Parent:WaitForChild("Cash")) -- exact big-number cash (digit strings)
local T = Config.tuning

local CatchMath = {}

-- cumulative base probabilities C[0..n], C[0] = 0, C[n] = 1
local cumulative = { [0] = 0 }
do
	local total = 0
	for _, w in ipairs(T.tierWeights) do
		total = total + w
	end
	local run = 0
	for i, w in ipairs(T.tierWeights) do
		run = run + w
		cumulative[i] = run / total
	end
	cumulative[#T.tierWeights] = 1
end
CatchMath.cumulative = cumulative
CatchMath.tierCount = #T.tierWeights

-- The deepest a lift can go in this build: one step short of the first zone that is not
-- playable yet (48 m while Coral Kingdom is "next build"). The current there always holds.
local maxDepth = math.huge
for _, zone in ipairs(T.zones) do
	if not zone.playable then
		maxDepth = zone.depth - T.metersPerStrength
		break
	end
end
CatchMath.maxDepth = maxDepth

-- The landing depth of a Strength: the kit's rule, reach = 2 m x Strength (Cash.Strength.reach;
-- the plain product for a value that is not a whole Strength), never shallower than minDepth so
-- the very first lift still reaches the Shallows. Nothing else goes into it: no cash, no purchase,
-- no chain, no cap at the last biome.
function CatchMath.depthForStrength(strength)
	local raw = strength * T.metersPerStrength
	local ok, reach = pcall(Cash.Strength.reach, strength)
	if ok and type(reach) == "number" then
		raw = reach
	end
	return math.min(maxDepth, math.max(T.minDepth or 10, raw))
end

-- the same number under the name the server uses for "how deep this Strength lands"
function CatchMath.landingDepth(strength)
	return CatchMath.depthForStrength(strength)
end

-- Depth luck: RETIRED (phase 9, the owner's decision: the game uses the kit's luck formula). Kept
-- as a function so every old caller keeps working: it is 1 at every depth, so multiplying by it
-- changes nothing.
function CatchMath.depthLuck(_depth)
	return 1
end

-- base luck of a lift: 2, or 5 once the Aurora Pearl is owned
function CatchMath.baseLuck(aurora)
	return aurora == true and LuckyOdds.AURORA or LuckyOdds.BASE
end

-- THE luck of a manual slam: (base + food bonus) x (1.5 on a Perfect) x (2 with Royal Feast on)
function CatchMath.manualLuck(base, bonus, perfect, feast)
	return LuckyOdds.BaitMultiplier(base, bonus or 0, perfect == true, feast == true)
end

-- The bouncing slam meter: where the marker is after `heldMs`, 0 (bottom) .. 1 (top). A triangle
-- wave: up in sweepMs, down in sweepMs, and so on. 0 for anything that is not a time.
function CatchMath.meterAt(heldMs)
	if type(heldMs) ~= "number" or heldMs ~= heldMs or heldMs <= 0 or heldMs == math.huge then
		return 0
	end
	local sweep = T.meter.sweepMs
	local phase = (heldMs % (2 * sweep)) / sweep -- 0..2
	if phase > 1 then
		phase = 2 - phase
	end
	return phase
end

-- Perfect = the marker is in the green zone at the END of the bar (the top 14 %) when it stops.
-- A meter nobody stopped (maxMs or later) is never a Perfect.
function CatchMath.isPerfect(heldMs)
	if type(heldMs) ~= "number" or heldMs ~= heldMs or heldMs < 0 or heldMs >= T.meter.maxMs then
		return false
	end
	return CatchMath.meterAt(heldMs) >= T.meter.perfectFrom
end

function CatchMath.timingLuck(perfect)
	if perfect then
		return T.meter.perfectLuck
	end
	return 1
end

-- L = min(cap, pearl * timing * tide * depthLuck)   (an old helper, kept for its callers; depthLuck is 1)
function CatchMath.effectiveLuck(pearl, timing, tide, depthLuck)
	local l = (pearl or 1) * (timing or 1) * (tide or 1) * (depthLuck or 1)
	if l ~= l or l < 1 then
		l = 1
	end
	return math.min(T.luckCap, l)
end

-- an old helper, kept for its callers: luck before timing x tide (depth luck is 1; never below 1)
function CatchMath.normalLuck(baitLuck, depth, tide)
	local l = (tonumber(baitLuck) or 1) * (tonumber(tide) or 1) * CatchMath.depthLuck(depth)
	if l ~= l or l < 1 then
		l = 1
	end
	return l
end

-- the luck of a paid 100x slam: exactly 100, whatever the rest of the loadout says
function CatchMath.boostedLuck(normalLuck)
	return LuckyOdds.Multiplier(normalLuck, false, true)
end

-- Exactly one uniform U in (0,1). Weights at luck L: Common and Uncommon keep their base weight,
-- Rare and up are multiplied by L; the first tier whose cumulative share reaches U is caught.
-- The last tier is the numerical fallback. (LuckyOdds.TierFor: the one roll of the game.)
function CatchMath.rollTier(U, L)
	return LuckyOdds.TierFor(U, L)
end

-- exact chance (0..1) of each tier at luck L (LuckyOdds.Chances: the same weights as the roll)
function CatchMath.tierOdds(L)
	return LuckyOdds.Chances(L)
end

-- zone index 1..12 of a zone id, or nil
function CatchMath.stageOf(zoneId)
	return LuckyOdds.StageOf(zoneId)
end

-- The six rows { id, name, tier (name), tierIndex, weight, percent } of a zone at a luck value:
-- what a lift with that luck can catch there and how likely. `stage` is a zone index 1..12 or a
-- zone id; `luck` is the lift's final luck (default 1). nil for an unknown zone.
function CatchMath.odds(stage, luck)
	if type(stage) == "string" then
		stage = LuckyOdds.StageOf(stage)
	end
	if type(stage) ~= "number" or stage % 1 ~= 0 or stage < 1 or stage > LuckyOdds.stages then
		return nil
	end
	luck = tonumber(luck) or 1
	if luck ~= luck or luck < 1 then
		luck = 1
	end
	return LuckyOdds.Pool(stage, math.min(luck, LuckyOdds.BOOST_CAP)).outcomes
end

-- "1 in N" for a probability (N >= 1, integer)
function CatchMath.oneIn(p)
	if p <= 0 then
		return math.huge
	end
	return math.max(1, math.floor(1 / p + 0.5))
end

function CatchMath.speciesForTier(zoneId, tier)
	local list = Config.creatures[zoneId]
	return list and list[tier]
end

-- cash for releasing a catch: releaseSeconds (20) x that creature's own rate. `rate` and the
-- result are canonical digit strings (Cash.rate); anything else pays "0".
function CatchMath.releasePayout(rate)
	if not Cash.BigCash.valid(rate) then
		return "0"
	end
	return Cash.BigCash.mulSmall(rate, T.releaseSeconds)
end

-- Sizes and mutations: one uniform U in [0, 1) each, independent of luck and of each other.
-- The whole weights of Config.tuning.sizes / mutations (total 10,000 each) decide.
local function pickNamed(list, U)
	local total = 0
	for _, row in ipairs(list) do
		total = total + row.weight
	end
	if type(U) ~= "number" or U ~= U or U < 0 then
		U = 0
	end
	local ticket = U * total
	local run = 0
	for i, row in ipairs(list) do
		run = run + row.weight
		if ticket < run then
			return row.name, i
		end
	end
	return list[1].name, 1 -- U >= 1 cannot come from Random:NextNumber: the common variant
end

function CatchMath.rollSize(U)
	return pickNamed(T.sizes, U)
end

function CatchMath.rollMutation(U)
	return pickNamed(T.mutations, U)
end

-- exact chance (0..1) of each size / mutation, by name (for the screens and the tests)
function CatchMath.variantOdds()
	local out = { sizes = {}, mutations = {} }
	for key, list in pairs({ sizes = T.sizes, mutations = T.mutations }) do
		local total = 0
		for _, row in ipairs(list) do
			total = total + row.weight
		end
		for _, row in ipairs(list) do
			out[key][row.name] = row.weight / total
		end
	end
	return out
end

-- the same tables in roll order with percentage points, for the odds screens:
-- { sizes = { { name, percent } x 4 }, mutations = { { name, percent } x 4 } }. Read from the very
-- weights rollSize / rollMutation draw from (each roll is independent of luck and of the catch).
function CatchMath.variantTable()
	local out = { sizes = {}, mutations = {} }
	for key, list in pairs({ sizes = T.sizes, mutations = T.mutations }) do
		local total = 0
		for _, row in ipairs(list) do
			total = total + row.weight
		end
		for i, row in ipairs(list) do
			out[key][i] = { name = row.name, percent = 100 * (row.weight / total) }
		end
	end
	return out
end

-- seconds from release until the name card (the "reveal") for a tier
function CatchMath.revealTime(tier, quick)
	local t = T.timing
	if quick then
		return t.quickTotal
	end
	return t.impact + t.splash + t.cross + t.descend + (t.approach[tier] or t.approach[1]) + t.form + t.ascend + t.pose
end

return CatchMath
