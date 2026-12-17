--!nonstrict
-- LIFT THE OCEAN! / pure catch maths. No Instances, no randomness of its own:
-- every function is deterministic given its inputs so it can be unit tested with a supplied U.

local Config = require(script.Parent.Config)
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

function CatchMath.depthForStrength(strength)
	-- never shallower than minDepth, so the very first lift still reaches the Shallows
	return math.min(maxDepth, math.max(T.minDepth or 10, strength * T.metersPerStrength))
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

function CatchMath.isPerfect(heldMs)
	return heldMs >= T.meter.perfectStartMs and heldMs <= T.meter.perfectEndMs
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

-- Exactly one uniform U in (0,1). Select the first tier whose cumulative base
-- probability is at least U^(1/L). The last tier is the numerical fallback.
-- weights at luck L: Common and Uncommon keep their base weight, Rare and up are multiplied by L
local function weighted(L)
	L = tonumber(L) or 1
	if L ~= L or L < 1 then
		L = 1
	end
	local list, total = {}, 0
	for i, w in ipairs(T.tierWeights) do
		local v = (i >= 3) and w * L or w
		list[i] = v
		total = total + v
	end
	return list, total
end

function CatchMath.rollTier(U, L)
	local list, total = weighted(L)
	local run = 0
	for i = 1, CatchMath.tierCount do
		run = run + list[i]
		if run / total >= U then
			return i
		end
	end
	return CatchMath.tierCount
end

-- exact chance of each tier at luck L: C[i]^L - C[i-1]^L
function CatchMath.tierOdds(L)
	local list, total = weighted(L)
	local odds = {}
	for i = 1, CatchMath.tierCount do
		odds[i] = list[i] / total
	end
	return odds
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

-- coins for releasing a catch
function CatchMath.releasePayout(rate)
	return rate * T.releaseSeconds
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
