--!nonstrict
-- LIFT THE OCEAN! / pure catch maths. No Instances, no randomness of its own:
-- every function is deterministic given its inputs so it can be unit tested with a supplied U.
--
-- ONE luck formula (phase 5): the tier weights, the roll and every percentage live in `LuckyOdds`;
-- rollTier / tierOdds / odds below are thin wrappers around it, so a roll and a displayed chance
-- can never disagree.
--   normalLuck = bait luck x tide x depthLuck(depth)
--   ordinary lift  L = min(luckCap 1000, normalLuck x (1.5 on a Perfect))   = effectiveLuck(...)
--   paid 100x slam L = min(100000, normalLuck x 100), no Perfect            = boostedLuck(...)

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

-- the RAW depth of a Strength (2 m per Strength, not limited by the chain: Profile.reach applies
-- the chain test)
function CatchMath.depthForStrength(strength)
	-- never shallower than minDepth, so the very first lift still reaches the Shallows
	return math.min(maxDepth, math.max(T.minDepth or 10, strength * T.metersPerStrength))
end

-- The landing depth of a Strength with chain index `chainIndex` (1..12): the kit's
-- Cash.Strength.view(strength, chainIndex).depth (one metre short of the first gate the chain does
-- not reach), never shallower than minDepth. chainIndex = nil: not limited (the chain test is off).
function CatchMath.landingDepth(strength, chainIndex)
	local raw = CatchMath.depthForStrength(strength)
	if chainIndex == nil then
		return raw
	end
	local ok, view = pcall(Cash.Strength.view, strength, chainIndex)
	if not ok or type(view) ~= "table" then
		return raw
	end
	return math.min(raw, math.max(T.minDepth or 10, view.depth))
end

-- Depth luck is measured INSIDE the zone being fished: 1.0 at the zone's entry depth, rising in a
-- straight line to 1 + perZone just before the next zone (2.25 by default). In the Shallows this is
-- exactly the old 1 + depth * 0.025. It starts again at 1.0 in every new zone, so the commons of a
-- deep zone stay catchable and going deeper inside a zone is always worth it. The last zone uses
-- its own entry depth as its span.
-- (owner, later) The luck now climbs ALL the way down like the number at the top of the screen:
-- +3.6 for every zone passed and pro rata inside a zone, so the bottom of the last zone is
-- about 44x. The roll below multiplies only the Rare-and-up weights by the luck, so commons
-- stay catchable at any depth.
local PER_ZONE = (T.depthLuck and T.depthLuck.perZone) or 3.6

function CatchMath.depthLuck(depth)
	depth = tonumber(depth) or 0
	if depth ~= depth or depth <= 0 then
		return 1
	end
	local zones = T.zones
	local index = 1
	for i = #zones, 2, -1 do
		if depth >= zones[i].depth then
			index = i
			break
		end
	end
	local entry = zones[index].depth
	local nextZone = zones[index + 1]
	local span = nextZone and (nextZone.depth - entry) or math.max(1, entry)
	return 1 + PER_ZONE * ((index - 1) + math.clamp((depth - entry) / span, 0, 1))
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

-- L = min(cap, pearl * timing * tide * depthLuck)
function CatchMath.effectiveLuck(pearl, timing, tide, depthLuck)
	local l = (pearl or 1) * (timing or 1) * (tide or 1) * (depthLuck or 1)
	if l ~= l or l < 1 then
		l = 1
	end
	return math.min(T.luckCap, l)
end

-- the luck of a lift before timing: bait luck x tide x depth luck (never below 1, not capped)
function CatchMath.normalLuck(baitLuck, depth, tide)
	local l = (tonumber(baitLuck) or 1) * (tonumber(tide) or 1) * CatchMath.depthLuck(depth)
	if l ~= l or l < 1 then
		l = 1
	end
	return l
end

-- the luck of a paid 100x slam: min(100000, normalLuck x 100). A Perfect does not count.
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

-- seconds from release until the name card (the "reveal") for a tier
function CatchMath.revealTime(tier, quick)
	local t = T.timing
	if quick then
		return t.quickTotal
	end
	return t.impact + t.splash + t.cross + t.descend + (t.approach[tier] or t.approach[1]) + t.form + t.ascend + t.pose
end

return CatchMath
