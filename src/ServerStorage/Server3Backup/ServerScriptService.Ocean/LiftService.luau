--!nonstrict
-- LIFT THE OCEAN! / authoritative lift loop (server).
--
-- One attempt at a time per player:  Idle --Begin--> Charging --Release (commit)--> Pending --Decision--> Idle
-- The client only ever sends intent (seq, how long it held, which button it pressed). Coins, Strength,
-- tier, rate, depth and Perfect are all decided here. The reward is rolled exactly once, at commit.
--
-- Timers (abandoned charge, abandoned decision) capture `session.attemptId`; every state change bumps
-- that id, so a stale timer finds a different id and does nothing.
--
-- Shop: the `Shop` remote and two world ProximityPrompts (bait stall, station upgrade post) all end in
-- `shopAction`, which lets Profile decide. Buying is allowed while Idle or Pending, never while
-- Charging. Bait luck is the old "pearl" factor.
--
-- Phase 3 progression (Catalog data through Config.levels / Config.tuning.zones):
--   * Strength = XP. Only pull-ups give it: one accepted rep gives the owned pull-up station's xp.
--     Stations ("rigs" in phase 2) are bought in order with cash: Shop "buyStation" (alias "buyRig").
--   * The slam bar level follows Strength by itself (Catalog.levelForStrength). When it rises the
--     player gets Notice "LevelUp" and the pier is told through PierBuilder.setSlamLevel(level).
--   * A lift fishes the deepest zone its depth reaches, or an earlier unlocked zone picked with the
--     `Zone` remote ("set", index | nil). Commit rolls among that zone's six creatures.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local Remotes = require(Ocean:WaitForChild("Remotes"))
local Profile = require(script.Parent.Profile)

local T = Config.tuning
local L = Config.layout

local LiftService = {}

local RATE_LIMIT = 30 -- remote events accepted per player per second
local CHARGE_GRACE = 2 -- seconds after a full meter before an abandoned charge releases itself
local HELD_TOLERANCE_MS = 250 -- how far the client's hold time may differ from the server's
local POSITION_SLACK = 1.5 -- studs of replication lag allowed on proximity checks
local VERTICAL_REACH = 10 -- studs above/below a marker that still count as "at" it
local MAX_SEQ = 2 ^ 53
local MAX_ONE_IN = 1e12
local MIN_U = 1e-12
local CHOICES = { Dock = true, Swap = true, Release = true }
local SHOP_ACTIONS = { buyBait = true, equipBait = true, buyRig = true, buyStation = true }
local STATION_ACTIONS = { buyRig = true, buyStation = true } -- "buyRig" is the phase 2 name
local PROMPT_KEYS = { "shop", "rig" }
local PROMPT_NAMES = { shop = "BaitPrompt", rig = "RigPrompt" }
local PROMPT_REFRESH = 2 -- seconds between checks that the world prompts still exist and read right
local PROMPT_HOLD = 0.4 -- seconds the prompt key is held
local PROMPT_DISTANCE = 10 -- studs (ProximityPrompt.MaxActivationDistance)
local PROMPT_REACH = 8 -- extra studs the server allows on top of that (lag, camera offset)

local isStudio = RunService:IsStudio()
local rng = Random.new()

local sessions = {} -- [Player] = session
local events = {} -- [name] = RemoteEvent
local PierBuilder = nil
local ownerUserId = nil -- the first player present drives Pier1's visuals
local joinCounter = 0
local nextCatchId = 0
local started = false
local prompts = {} -- [key] = ProximityPrompt this server created ("shop" | "rig")
local lastPier = nil -- the Pier1 model the prompts were last checked against

----------------------------------------------------------------------------------------
-- sending
----------------------------------------------------------------------------------------
local function send(name, player, ...)
	local event = events[name]
	if event and sessions[player] and player.Parent then
		event:FireClient(player, ...)
	end
end

local function sendSnapshot(session)
	local snapshot = Profile.snapshot(session.profile, os.clock(), {
		state = session.state,
		pending = session.pending,
		studio = isStudio,
	})
	send("Snapshot", session.player, snapshot)
end

local function deny(session, reason, data)
	data = data or {}
	data.reason = reason
	send("Notice", session.player, "Denied", data)
end

-- deny and re-sync, for refusals the client may already have started presenting
local function refuse(session, reason)
	deny(session, reason)
	sendSnapshot(session)
end

----------------------------------------------------------------------------------------
-- pier visuals (never allowed to break gameplay)
----------------------------------------------------------------------------------------
local function pierCall(method, ...)
	if not PierBuilder then
		return
	end
	local fn = PierBuilder[method]
	if type(fn) ~= "function" then
		return
	end
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[LiftService] PierBuilder." .. method .. " failed: " .. tostring(err))
	end
end

local function isOwner(session)
	return ownerUserId ~= nil and session.player.UserId == ownerUserId
end

-- 75000 -> "75,000"
local function commas(n)
	local digits = string.format("%d", math.floor(n + 0.5))
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return out
end

-- the training sign: pull-ups still needed for the next slam bar
local function signText(profile)
	local level = Profile.levelInfo(profile.strength)
	local reps = Profile.repsToLevel(profile.strength, Profile.trainGain(profile))
	if not level.nextAt or not reps then
		return string.format("MAX LEVEL • %s", tostring(level.name))
	end
	local word = "reps"
	if reps == 1 then
		word = "rep"
	end
	return string.format("%s %s to Lv. %d %s", commas(reps), word, level.index + 1, tostring(level.nextName))
end

local function showProgress(profile)
	pierCall("setDial", profile.strength)
	pierCall("setSign", signText(profile))
	-- the coral arch out at sea stands once the Coral Kingdom (zone 2) is within reach
	pierCall("setCoralTease", Profile.zonesUnlocked(profile.strength) >= 2)
end

-- the slam bar's look (its level follows Strength by itself)
local function showSlamLevel(profile)
	pierCall("setSlamLevel", Profile.slamLevel(profile.strength))
end

-- the pull-up station's look and the bait on the shop shelf
local function showShop(profile)
	pierCall("setRigTier", Profile.stationInfo(profile).level)
	pierCall("setBait", profile.bait)
end

local function showSlot(profile, slotIndex)
	local slot = profile.slots[slotIndex]
	local speciesId = nil
	if slot then
		speciesId = slot.speciesId
	end
	pierCall("setExhibit", slotIndex, speciesId)
	pierCall("setDisc", slotIndex, speciesId ~= nil)
end

-- make the whole pier show this profile
local function showProfile(profile)
	for i = 1, #profile.slots do
		showSlot(profile, i)
	end
	pierCall("setMedallion", profile.firstDockDone)
	showShop(profile)
	showSlamLevel(profile)
	showProgress(profile)
end

local function refreshProgress(session)
	if isOwner(session) then
		showProgress(session.profile)
	end
end

local function refreshSlot(session, slotIndex)
	if isOwner(session) then
		showSlot(session.profile, slotIndex)
		pierCall("setMedallion", session.profile.firstDockDone)
	end
end

local function refreshPier(session)
	if isOwner(session) then
		showProfile(session.profile)
	end
end

-- Call after anything that changed Strength, with the slam level from before the change.
-- Redraws the bar when the level moved and, when it ROSE, tells the player: Notice "LevelUp".
-- Returns the new level when it rose, else nil.
local function announceLevel(session, before)
	local profile = session.profile
	local level = Profile.slamLevel(profile.strength)
	if level == before then
		return nil
	end
	if isOwner(session) then
		showSlamLevel(profile)
	end
	if level < before then
		return nil -- only the Studio preview can lower it: no celebration
	end
	local info = Profile.levelAt(level)
	send("Notice", session.player, "LevelUp", {
		level = level,
		name = info.slam, -- the new slam bar
		impact = info.impact,
		from = before,
		at = info.at,
		strength = profile.strength,
	})
	return level
end

----------------------------------------------------------------------------------------
-- validation helpers
----------------------------------------------------------------------------------------
local function isSeq(x)
	return Profile.isInteger(x) and x >= 0 and x <= MAX_SEQ
end

local function isSlotIndex(x)
	return Profile.isInteger(x) and x >= 1 and x <= T.slots
end

-- HumanoidRootPart of a living character, or nil
local function livingRoot(player)
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

-- pierPoint is pier-local (Config.layout); the first pier sits at Config.layout.origin
local function isNear(root, pierPoint, radius)
	local target = L.origin:PointToWorldSpace(pierPoint)
	local delta = root.Position - target
	if math.abs(delta.Y) > VERTICAL_REACH then
		return false
	end
	return Vector3.new(delta.X, 0, delta.Z).Magnitude <= radius + POSITION_SLACK
end

-- per-player gate for every remote: known player + rate limit. Returns session, now (or nil).
local function accept(player)
	local session = sessions[player]
	if not session then
		return nil
	end
	local now = os.clock()
	if now - session.windowStart >= 1 then
		session.windowStart = now
		session.windowCount = 0
	end
	session.windowCount = session.windowCount + 1
	if session.windowCount > RATE_LIMIT then
		return nil
	end
	return session, now
end

----------------------------------------------------------------------------------------
-- shop: baits and pull-up stations (the Shop remote and the two world prompts end up here)
----------------------------------------------------------------------------------------

local function ownerSession()
	if ownerUserId == nil then
		return nil
	end
	for _, session in pairs(sessions) do
		if session.player.UserId == ownerUserId then
			return session
		end
	end
	return nil
end

local function findPier()
	local ocean = workspace:FindFirstChild("Ocean")
	local piers = ocean and ocean:FindFirstChild("Piers")
	return piers and piers:FindFirstChild("Pier1") or nil
end

-- the instance a prompt lives on (built by PierBuilder; may be missing or replaced at any time)
local function promptHost(pier, key)
	if not pier then
		return nil
	end
	local host = nil
	if key == "shop" then
		local shop = pier:FindFirstChild("Shop")
		host = shop and shop:FindFirstChild("PromptAnchor")
	else
		local training = pier:FindFirstChild("Training")
		host = training and training:FindFirstChild("UpgradePost")
	end
	if host and (host:IsA("BasePart") or host:IsA("Attachment")) then
		return host
	end
	return nil
end

-- ObjectText, ActionText of a world prompt for this profile
local function promptTexts(key, profile)
	if key == "shop" then
		local bait = Profile.baitInfo(profile)
		local nextBait = Profile.nextBait(profile)
		if nextBait then
			return string.format("%s: %sx luck (using %s %sx)", nextBait.name, tostring(nextBait.luck), bait.name, tostring(bait.luck)),
				string.format("Buy %s - $%s", nextBait.name, commas(nextBait.price))
		end
		local other = Profile.baitAt(Profile.cycleBait(profile))
		if other and other.index ~= bait.index then
			return string.format("Using %s: %sx luck", bait.name, tostring(bait.luck)),
				string.format("Use %s - %sx luck", other.name, tostring(other.luck))
		end
		return string.format("Using %s: %sx luck", bait.name, tostring(bait.luck)), "All bait owned"
	end
	local station = Profile.stationInfo(profile)
	local nextStation = Profile.nextStation(profile)
	if nextStation then
		return string.format("Lv. %d %s: +%s XP per rep (now %s +%s)", nextStation.level, nextStation.name, commas(nextStation.xp), station.name, commas(station.xp)),
			string.format("Buy %s - $%s", nextStation.name, commas(nextStation.price))
	end
	return string.format("Lv. %d %s: +%s XP per rep", station.level, station.name, commas(station.xp)), "Best station owned"
end

local refreshPrompts -- defined below (shopAction and the prompts refer to each other)

-- One validated shop request. `index` is only read for the bait actions. Always answers with a
-- Snapshot and a Notice ("Bought" | "Equipped" | "Denied"). Returns ok.
-- "Bought" data: bait    { kind = "bait", index, id, name, price, luck }
--                station { kind = "station" ("rig" when asked with "buyRig"), index, level, name, price, xp, gain }
local function shopAction(session, now, action, index)
	local profile = session.profile
	local ok, reason, info = false, "BadArguments", nil
	local kind, data = nil, nil

	if session.state == "Charging" then
		reason = "Busy" -- no shopping in the middle of a lift
	elseif action == "buyBait" then
		ok, reason, info = Profile.buyBait(profile, now, index)
		if ok then
			kind = "Bought"
			data = { kind = "bait", index = info.index, id = info.id, name = info.name, price = info.price, luck = info.luck }
		end
	elseif action == "equipBait" then
		ok, reason, info = Profile.equipBait(profile, index)
		if ok then
			kind = "Equipped"
			data = { index = info.index, id = info.id, name = info.name, luck = info.luck }
		end
	elseif STATION_ACTIONS[action] then
		ok, reason, info = Profile.buyStation(profile, now)
		if ok then
			kind = "Bought"
			data = {
				kind = action == "buyRig" and "rig" or "station",
				index = info.level,
				level = info.level,
				name = info.name,
				price = info.price,
				xp = info.xp,
				gain = info.gain,
			}
		end
	end

	if not ok then
		local denied = { action = action }
		if reason == "NotEnoughCoins" then
			local wanted = nil
			if STATION_ACTIONS[action] then
				wanted = Profile.nextStation(profile)
			else
				wanted = Profile.nextBait(profile)
			end
			if wanted then
				denied.name = wanted.name
				denied.price = wanted.price
				denied.missing = math.max(0, wanted.price - profile.coins)
			end
		end
		deny(session, reason, denied)
		sendSnapshot(session)
		return false
	end

	if isOwner(session) then
		if STATION_ACTIONS[action] then
			pierCall("setRigTier", Profile.stationInfo(profile).level)
			showProgress(profile) -- fewer reps to the next level with a better station
		else
			pierCall("setBait", profile.bait)
		end
		refreshPrompts()
	end
	sendSnapshot(session)
	send("Notice", session.player, kind, data)
	return true
end

-- a world prompt was triggered. Only the pier's owner shops here; anyone else is ignored.
local function onPromptTriggered(key, player)
	local session, now = accept(player)
	if not session or not isOwner(session) then
		return
	end
	local prompt = prompts[key]
	local host = prompt and prompt.Parent
	local root = livingRoot(player)
	if not host or not root then
		return
	end
	local position = nil
	if host:IsA("Attachment") then
		position = host.WorldPosition
	else
		position = host.Position
	end
	if (root.Position - position).Magnitude > PROMPT_DISTANCE + PROMPT_REACH then
		return
	end

	if key == "rig" then
		shopAction(session, now, "buyStation", nil)
		return
	end
	local nextBait = Profile.nextBait(session.profile)
	if nextBait then
		shopAction(session, now, "buyBait", nextBait.index)
	else
		-- everything is owned: the stall cycles through the baits instead
		shopAction(session, now, "equipBait", Profile.cycleBait(session.profile))
	end
end

-- make sure the prompt for `key` exists on `host` (nil = the prop is not there right now)
local function ensurePrompt(key, host)
	local prompt = prompts[key]
	if prompt and (host == nil or prompt.Parent ~= host) then
		-- the prop was removed or rebuilt: this prompt is gone or orphaned
		prompts[key] = nil
		pcall(function()
			prompt:Destroy()
		end)
		prompt = nil
	end
	if prompt or not host then
		return prompt
	end

	-- a prompt left behind by an earlier run would have no listener: replace it
	for _, child in ipairs(host:GetChildren()) do
		if child:IsA("ProximityPrompt") and child.Name == PROMPT_NAMES[key] then
			child:Destroy()
		end
	end

	prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAMES[key]
	prompt.HoldDuration = PROMPT_HOLD
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.F -- E and gamepad X already mean "train"
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.Triggered:Connect(function(player)
		onPromptTriggered(key, player)
	end)
	prompt.Parent = host
	prompts[key] = prompt
	return prompt
end

local function updatePrompts()
	local pier = findPier()
	if pier and pier ~= lastPier then
		if lastPier ~= nil then
			-- PierBuilder.build() ran again: draw the owner's things on the new pier
			local owner = ownerSession()
			if owner then
				showProfile(owner.profile)
			else
				showProfile(Profile.new(os.clock()))
			end
		end
		lastPier = pier
	end

	local owner = ownerSession()
	local profile = nil
	if owner then
		profile = owner.profile
	else
		profile = Profile.new(os.clock()) -- nobody owns the pier: show the starting offers
	end
	for _, key in ipairs(PROMPT_KEYS) do
		local prompt = ensurePrompt(key, promptHost(pier, key))
		if prompt then
			local objectText, actionText = promptTexts(key, profile)
			if prompt.ObjectText ~= objectText then
				prompt.ObjectText = objectText
			end
			if prompt.ActionText ~= actionText then
				prompt.ActionText = actionText
			end
		end
	end
end

-- (re)create the world prompts where their props exist and bring their text up to date.
-- Called after every change that shows in them and every PROMPT_REFRESH seconds. Never throws.
refreshPrompts = function()
	local ok, err = pcall(updatePrompts)
	if not ok then
		warn("[LiftService] shop prompts failed: " .. tostring(err))
	end
end

----------------------------------------------------------------------------------------
-- state machine
----------------------------------------------------------------------------------------
local function cancelCharge(session)
	session.state = "Idle"
	session.chargeSeq = nil
	session.attemptId = session.attemptId + 1
end

-- Pending -> Idle. Applies the choice to the profile exactly once, then visuals, Snapshot, Notice.
-- Returns ok, reason. On failure nothing changed and the catch is still pending.
local function resolve(session, choice, slotIndex, now, auto)
	local pending = session.pending
	if not pending then
		return false, "NoPending"
	end
	local profile = session.profile
	local kind, data

	if choice == "Dock" then
		local ok, reason = Profile.dock(profile, now, slotIndex, pending.speciesId)
		if not ok then
			return false, reason
		end
		kind = "Docked"
		data = { slot = slotIndex, speciesId = pending.speciesId }
	elseif choice == "Swap" then
		local ok, reason, info = Profile.swap(profile, now, slotIndex, pending.speciesId)
		if not ok then
			return false, reason
		end
		kind = "Swapped"
		data = { slot = slotIndex, speciesId = pending.speciesId, oldSpeciesId = info.oldSpeciesId }
	elseif choice == "Release" then
		local ok, reason, coins = Profile.release(profile, now, pending.speciesId)
		if not ok then
			return false, reason
		end
		kind = "Released"
		data = { coins = coins, speciesId = pending.speciesId }
	else
		return false, "BadChoice"
	end

	data.catchId = pending.catchId
	data.auto = auto == true

	session.pending = nil
	session.state = "Idle"
	session.attemptId = session.attemptId + 1

	if choice ~= "Release" then
		refreshSlot(session, slotIndex)
	end
	sendSnapshot(session)
	send("Notice", session.player, kind, data)
	return true
end

-- nobody answered: dock in the first empty slot if any, else release. Never leaves the player stuck.
local function autoResolve(session)
	local now = os.clock()
	local ok = false
	local slot = Profile.firstEmptySlot(session.profile)
	if slot then
		ok = resolve(session, "Dock", slot, now, true)
	end
	if not ok then
		ok = resolve(session, "Release", nil, now, true)
	end
	if not ok then
		session.pending = nil
		session.state = "Idle"
		session.attemptId = session.attemptId + 1
		sendSnapshot(session)
	end
end

-- Charging -> Pending. The ONLY place a reward is chosen. Called at most once per charge because
-- both callers require state == "Charging" and this function leaves that state before returning.
local function commit(session, heldMs, wantQuick, now)
	local profile = session.profile
	local player = session.player

	local strengthBefore = profile.strength
	local reachDepth = CatchMath.depthForStrength(strengthBefore)
	-- the zone this lift fishes (the deepest reached, or the earlier one the player picked) and how
	-- deep it dives there
	local zoneIndex, depth = Profile.fishing(profile)
	local zone = T.zones[zoneIndex] or T.zones[1]
	local depthLuck = CatchMath.depthLuck(depth)
	local first = profile.catches == 0

	-- the scripted first catch always celebrates as a Perfect
	local perfect = first or CatchMath.isPerfect(heldMs)
	local timingLuck = CatchMath.timingLuck(perfect)
	local luck = CatchMath.effectiveLuck(profile.pearl, timingLuck, 1, depthLuck)

	-- species: Studio override, else the scripted first catch (the first zone's tier 1 creature,
	-- Catalog creature 1), else ONE uniform U in (0,1) among the fished zone's six creatures
	local firstZone = T.zones[1]
	local starter = Config.creatures[firstZone.id] and Config.creatures[firstZone.id][1]
	local species = nil
	local forced = session.forcedSpecies
	session.forcedSpecies = nil
	if forced then
		species = Config.species[forced]
	end
	if not species and first then
		species = starter
	end
	if not species then
		local U = rng:NextNumber() -- [0, 1)
		if U <= 0 then
			U = MIN_U
		elseif U >= 1 then
			U = 1 - MIN_U
		end
		species = CatchMath.speciesForTier(zone.id, CatchMath.rollTier(U, luck))
	end
	if not species then
		species = starter
	end
	local tier = species.tier

	-- the result names the zone the creature really lives in (differs from the fished zone only for
	-- a Studio override or a scripted first catch after the preview tool raised Strength)
	local caughtIndex = zoneIndex
	if species.zone ~= zone.id then
		for i, candidate in ipairs(T.zones) do
			if candidate.id == species.zone then
				caughtIndex = i
				break
			end
		end
	end
	local caughtZone = T.zones[caughtIndex] or zone

	local chance = CatchMath.tierOdds(luck)[tier] or 0 -- luck already holds the bait (profile.pearl)
	local oneIn = CatchMath.oneIn(chance)
	if not Profile.isFinite(oneIn) or oneIn > MAX_ONE_IN then
		oneIn = MAX_ONE_IN
	end

	local isNew = Profile.logCount(profile, species.id) == 0
	local quick = wantQuick == true and profile.firstDockDone and not isNew

	-- the dive's gate is the next zone below the one being fished
	local gate = T.zones[zoneIndex + 1]
	local gateInfo = nil
	local nearMiss = false
	if gate then
		gateInfo = { name = gate.name, depth = gate.depth }
		nearMiss = depth >= gate.depth - T.nearMissMeters
	end

	local autoDock = nil
	if first then
		autoDock = Profile.firstEmptySlot(profile)
	end

	if T.strengthPerLift >= 1 then
		Profile.addStrength(profile, T.strengthPerLift) -- 0 in phase 3: lifts give no Strength
	end
	Profile.recordCatch(profile, species.id)

	nextCatchId = nextCatchId + 1
	local result = {
		seq = session.chargeSeq,
		catchId = nextCatchId,
		speciesId = species.id,
		name = species.name,
		nickname = species.nickname,
		number = species.number, -- 1..72 (Index order)
		tier = tier,
		tierName = T.tierNames[tier],
		rate = species.rate,
		zoneId = caughtZone.id,
		zoneName = caughtZone.name,
		zoneIndex = caughtIndex,
		slamLevel = Profile.slamLevel(strengthBefore), -- the bar that made this lift
		depth = depth, -- how deep this lift dived
		reachDepth = reachDepth, -- the deepest this Strength reaches (>= depth)
		depthLuck = depthLuck,
		pearl = profile.pearl, -- the equipped bait's luck
		bait = Profile.baitInfo(profile), -- { index, id, name, luck }
		timingLuck = timingLuck,
		luck = luck,
		perfect = perfect,
		heldMs = heldMs,
		chance = chance,
		oneIn = oneIn,
		strengthBefore = strengthBefore,
		strengthAfter = profile.strength,
		isNew = isNew,
		first = first,
		quick = quick,
		releasedAt = now,
		minDecisionAt = now + CatchMath.revealTime(tier, quick) - T.timing.serverSlack,
		nearMiss = nearMiss,
		gate = gateInfo, -- the next zone below the fished one: { name, depth } | nil
		autoDock = autoDock,
	}

	session.pending = result
	session.state = "Pending"
	session.chargeSeq = nil
	session.attemptId = session.attemptId + 1
	local attemptId = session.attemptId

	-- a committed reward always survives a presentation failure
	task.delay(T.timing.decisionTimeout, function()
		if sessions[player] ~= session or session.attemptId ~= attemptId or session.pending ~= result then
			return
		end
		autoResolve(session)
	end)

	if profile.strength ~= strengthBefore then
		refreshProgress(session)
		announceLevel(session, result.slamLevel)
	end
	send("Result", player, result)
	sendSnapshot(session)
end

----------------------------------------------------------------------------------------
-- remote handlers (everything from the client is untrusted)
----------------------------------------------------------------------------------------
local function onBegin(player, seq)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) then
		deny(session, "BadArguments")
		return
	end
	if seq <= session.lastSeq then
		return -- stale or repeated: ignored
	end
	session.lastSeq = seq

	if session.pending then
		refuse(session, "PendingCatch")
		return
	end
	if session.state ~= "Idle" then
		refuse(session, "Busy")
		return
	end
	local root = livingRoot(player)
	if not root then
		refuse(session, "NotAlive")
		return
	end
	if not isNear(root, L.feetMarker, L.stationRadius) then
		refuse(session, "TooFar")
		return
	end

	session.state = "Charging"
	session.chargeSeq = seq
	session.beginAt = now
	session.attemptId = session.attemptId + 1
	local attemptId = session.attemptId

	-- a charge left alone releases itself as an ordinary catch at a full meter
	local fullMs = T.meter.durationMs
	task.delay(fullMs / 1000 + CHARGE_GRACE, function()
		if sessions[player] ~= session or session.attemptId ~= attemptId or session.state ~= "Charging" then
			return
		end
		if livingRoot(player) then
			commit(session, fullMs, false, os.clock())
		else
			cancelCharge(session)
			sendSnapshot(session)
		end
	end)

	sendSnapshot(session)
end

local function onRelease(player, seq, heldMs, wantQuick)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) or not Profile.isFinite(heldMs) or (wantQuick ~= nil and type(wantQuick) ~= "boolean") then
		deny(session, "BadArguments")
		return
	end
	if session.state ~= "Charging" or seq ~= session.chargeSeq then
		return -- duplicate, late or unknown release: ignored
	end
	if not livingRoot(player) then
		cancelCharge(session)
		refuse(session, "NotAlive")
		return
	end

	-- reconcile the client's hold time with the server's own clock
	local fullMs = T.meter.durationMs
	local elapsedMs = (now - session.beginAt) * 1000
	local held = math.clamp(heldMs, 0, fullMs)
	if math.abs(held - elapsedMs) > HELD_TOLERANCE_MS then
		held = math.clamp(elapsedMs, 0, fullMs)
	end

	commit(session, held, wantQuick == true, now)
end

local function onCancel(player, seq)
	local session = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) then
		deny(session, "BadArguments")
		return
	end
	if session.state ~= "Charging" or seq ~= session.chargeSeq then
		return
	end
	cancelCharge(session)
	sendSnapshot(session)
end

local function onDecision(player, catchId, choice, slotIndex)
	local session, now = accept(player)
	if not session then
		return
	end
	if not Profile.isInteger(catchId) or type(choice) ~= "string" or not CHOICES[choice] then
		deny(session, "BadArguments")
		return
	end
	local pending = session.pending
	if session.state ~= "Pending" or not pending or pending.catchId ~= catchId then
		sendSnapshot(session) -- duplicate or late: nothing to pay, just re-sync the client
		return
	end

	if pending.autoDock then
		-- the scripted first catch is always docked, whatever the client asked for
		choice = "Dock"
		slotIndex = pending.autoDock
	elseif choice == "Release" then
		slotIndex = nil
	elseif not isSlotIndex(slotIndex) then
		deny(session, "BadSlot")
		return
	end

	if now < pending.minDecisionAt then
		deny(session, "TooEarly", { catchId = catchId, retryIn = pending.minDecisionAt - now })
		return
	end

	local ok, reason = resolve(session, choice, slotIndex, now, false)
	if not ok then
		refuse(session, reason)
	end
end

local function onTrain(player, seq)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSeq(seq) then
		deny(session, "BadArguments")
		return
	end
	if seq <= session.lastTrainSeq then
		return
	end
	session.lastTrainSeq = seq

	if session.state ~= "Idle" then
		deny(session, "Busy")
		return
	end
	local root = livingRoot(player)
	if not root then
		deny(session, "NotAlive")
		return
	end
	if not isNear(root, L.training, L.trainRadius) then
		deny(session, "TooFar")
		return
	end
	local profile = session.profile
	local levelBefore = Profile.slamLevel(profile.strength)
	local ok, reason, gain, leveled = Profile.train(profile, now)
	if not ok then
		deny(session, reason)
		return
	end

	local station = Profile.stationInfo(profile).level
	refreshProgress(session)
	send("Notice", player, "Trained", {
		strength = profile.strength,
		depth = CatchMath.depthForStrength(profile.strength),
		gain = gain, -- Strength (XP) this rep gave: the owned station's xp
		station = station, -- owned station level
		rig = station, -- old name of `station`
		level = Profile.slamLevel(profile.strength), -- slam bar level after the rep
		levelUp = leveled ~= nil, -- a "LevelUp" Notice follows
	})
	announceLevel(session, levelBefore)
	sendSnapshot(session)
end

-- Shop(action, index): "buyBait" index | "equipBait" index | "buyStation" (old name: "buyRig")
local function onShop(player, action, index)
	local session, now = accept(player)
	if not session then
		return
	end
	if type(action) ~= "string" or not SHOP_ACTIONS[action] then
		refuse(session, "BadArguments")
		return
	end
	if STATION_ACTIONS[action] then
		index = nil -- always the next station, whatever else was sent
	elseif not Profile.isInteger(index) or index < 1 or index > Profile.baitCount() then
		deny(session, "BadIndex", { action = action })
		sendSnapshot(session)
		return
	end
	shopAction(session, now, action, index)
end

-- Zone("set", index | nil): fish an earlier unlocked zone, nil = the deepest one again.
-- Answers with a Snapshot and Notice "Zone" { index, id, name, depth, fishDepth, choice } or "Denied".
local function onZone(player, action, index)
	local session = accept(player)
	if not session then
		return
	end
	if action ~= "set" or (index ~= nil and not Profile.isInteger(index)) then
		refuse(session, "BadArguments")
		return
	end
	if session.state == "Charging" then
		deny(session, "Busy", { action = "zone" }) -- the lift in progress keeps its zone
		sendSnapshot(session)
		return
	end
	local profile = session.profile
	local ok, reason = Profile.setZone(profile, index)
	if not ok then
		deny(session, reason, { action = "zone", index = index })
		sendSnapshot(session)
		return
	end
	local zoneIndex, fishDepth = Profile.fishing(profile)
	local zone = Profile.zoneAt(zoneIndex)
	sendSnapshot(session)
	send("Notice", player, "Zone", {
		index = zone.index,
		id = zone.id,
		name = zone.name,
		depth = zone.depth,
		fishDepth = fishDepth,
		choice = profile.zoneChoice, -- nil = following the deepest zone
	})
end

local function onPin(player, slotIndex, pinned)
	local session, now = accept(player)
	if not session then
		return
	end
	if not isSlotIndex(slotIndex) or type(pinned) ~= "boolean" then
		deny(session, "BadArguments")
		return
	end
	local ok, reason = Profile.pin(session.profile, now, slotIndex, pinned)
	if not ok then
		deny(session, reason)
	end
	sendSnapshot(session)
end

local function onSync(player)
	local session = accept(player)
	if not session then
		return
	end
	sendSnapshot(session)
	if session.pending then
		send("Result", player, session.pending)
	end
end

-- Studio only. The remote does not exist on live servers; the handler checks again anyway.
local function onPreview(player, action, value)
	if not RunService:IsStudio() then
		return
	end
	local session, now = accept(player)
	if not session then
		return
	end

	if action == "species" then
		if value == nil then
			session.forcedSpecies = nil
		elseif type(value) == "string" and Config.species[value] then
			session.forcedSpecies = value -- consumed by the next commit
		else
			deny(session, "BadArguments")
		end
	elseif action == "strength" then
		local levelBefore = Profile.slamLevel(session.profile.strength)
		local ok = Profile.setStrength(session.profile, value) -- clamped 0..Profile.MAX_STRENGTH
		if not ok then
			deny(session, "BadArguments")
			return
		end
		refreshProgress(session)
		announceLevel(session, levelBefore) -- a higher level plays the level-up moment
		sendSnapshot(session)
	elseif action == "station" then
		local ok = Profile.setStation(session.profile, value) -- clamped 1..15, no coins involved
		if not ok then
			deny(session, "BadArguments")
			return
		end
		if isOwner(session) then
			showShop(session.profile)
			showProgress(session.profile)
			refreshPrompts()
		end
		sendSnapshot(session)
	elseif action == "coins" then
		local ok = Profile.setCoins(session.profile, now, value) -- clamped 0..Profile.MAX_COINS
		if not ok then
			deny(session, "BadArguments")
			return
		end
		sendSnapshot(session)
	elseif action == "reset" then
		session.profile = Profile.new(now) -- also back to the first bait, station and slam level
		session.state = "Idle"
		session.pending = nil
		session.chargeSeq = nil
		session.forcedSpecies = nil
		session.attemptId = session.attemptId + 1 -- kills any running timer
		refreshPier(session)
		if isOwner(session) then
			refreshPrompts()
		end
		sendSnapshot(session)
	else
		deny(session, "BadArguments")
	end
end

----------------------------------------------------------------------------------------
-- players
----------------------------------------------------------------------------------------
local function onCharacterAdded(player)
	local session = sessions[player]
	if not session then
		return
	end
	if session.state == "Charging" then
		cancelCharge(session) -- a respawn abandons the charge; a pending catch is kept
	end
	sendSnapshot(session)
end

local function onPlayerAdded(player)
	if sessions[player] then
		return
	end
	joinCounter = joinCounter + 1
	local session = {
		player = player,
		profile = Profile.new(os.clock()),
		state = "Idle",
		pending = nil, -- the single committed, unresolved result
		attemptId = 0, -- bumped on every state change; timers compare against it
		lastSeq = -1, -- highest Begin seq seen
		chargeSeq = nil, -- seq of the charge in progress
		beginAt = 0,
		lastTrainSeq = -1,
		forcedSpecies = nil, -- Studio preview
		windowStart = 0,
		windowCount = 0,
		joinIndex = joinCounter,
		connections = {},
	}
	sessions[player] = session

	if ownerUserId == nil then
		ownerUserId = player.UserId
		showProfile(session.profile)
		refreshPrompts()
	end

	table.insert(session.connections, player.CharacterAdded:Connect(function()
		onCharacterAdded(player)
	end))

	sendSnapshot(session)
end

local function onPlayerRemoving(player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	session.attemptId = session.attemptId + 1
	for _, connection in ipairs(session.connections) do
		connection:Disconnect()
	end

	if ownerUserId == player.UserId then
		-- hand the pier to whoever has been here longest, or clear it
		local heir = nil
		for _, other in pairs(sessions) do
			if heir == nil or other.joinIndex < heir.joinIndex then
				heir = other
			end
		end
		if heir then
			ownerUserId = heir.player.UserId
			showProfile(heir.profile)
		else
			ownerUserId = nil
			showProfile(Profile.new(os.clock()))
		end
		refreshPrompts()
	end
end

----------------------------------------------------------------------------------------
-- public
----------------------------------------------------------------------------------------
local function connect(name, handler)
	local event = events[name]
	if event then
		event.OnServerEvent:Connect(handler)
	else
		warn("[LiftService] missing remote " .. name)
	end
end

function LiftService.start()
	if started then
		return
	end
	started = true

	Remotes.setup()
	for _, name in ipairs(Remotes.names) do
		events[name] = Remotes.get(name)
	end

	local ok, module = pcall(function()
		return require(script.Parent.PierBuilder)
	end)
	if ok and type(module) == "table" then
		PierBuilder = module
	else
		warn("[LiftService] PierBuilder unavailable, running without pier visuals: " .. tostring(module))
	end

	connect("Begin", onBegin)
	connect("Release", onRelease)
	connect("Cancel", onCancel)
	connect("Decision", onDecision)
	connect("Train", onTrain)
	connect("Pin", onPin)
	connect("Sync", onSync)
	connect("Shop", onShop)
	connect("Zone", onZone)

	if isStudio then
		local preview = Remotes.find("Preview")
		if preview then
			preview.OnServerEvent:Connect(onPreview)
		end
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end

	-- the shop stall and the upgrade post are built by PierBuilder and can be rebuilt at any time
	-- (a new station level, a re-run of build()): keep looking for them and keep the prompts alive
	task.spawn(function()
		while true do
			refreshPrompts()
			task.wait(PROMPT_REFRESH)
		end
	end)
end

-- tests / debug
function LiftService.getProfile(player)
	local session = sessions[player]
	if session then
		return session.profile
	end
	return nil
end

return LiftService
