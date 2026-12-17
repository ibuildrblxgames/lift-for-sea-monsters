--!nonstrict
-- LIFT THE OCEAN! / HUD (client): the owner's mockup look, built in code. One ScreenGui "OceanHUD"
-- on a 1000-unit-tall design canvas, scaled with one UIScale. The HUD never talks to the server and
-- never decides game state: it renders what it is told and reports presses through HUD.callbacks
-- (all optional, all pcall'd).
--   HUD.init()  HUD.callbacks  HUD.reducedMotion  HUD.isHolding()
--   HUD.setSnapshot(snapshot)  HUD.setMode("Idle"|"Charging"|"Show"|"Decision")  HUD.setPrompt(text|nil)
--   HUD.setLiftEnabled(bool)  HUD.setStudio(bool)  HUD.setAuto(bool)  HUD.setContext("lift"|"none"|nil)
--   Away from the lift station only Shop / Index / Tank and two stat lines show. LIFT, AUTO, the bait
--     chip, the prompt and the luck pearl show "at the bar": setLiftEnabled(true) or setPrompt(text)
--     (off 0.3 s after both end), and through the charge. While AUTO is on: an AUTO ON tile.
--   HUD.setGymOpen(bool)   the pull-up bar's own screen ("OceanGym", bottom centre) is open: the LIFT
--     button, its prompt, the AUTO tile and what else would sit under it hide. Acts on a change only
--     and only while the mode is Idle (a lift in progress keeps its buttons).
--   HUD.meterBegin(t0?)   t0 = the os.clock() the lift started at. The big vertical meter: the marker
--     follows CatchMath.meterAt (0 = bottom, 1 = top, bouncing), green zone = T.meter.perfectFrom .. 1.
--   HUD.meterEnd(heldMs, grade)   "Perfect" | "Good" | "Tap": feedback where the marker stopped. A mode
--     change away from Charging without it hides the meter at once. The HUD never ends a lift.
--   HUD.diveBegin()  HUD.diveSet(depth, luck, zoneName)  HUD.divePerfect(mult)  HUD.diveGate(kind, zoneName)  HUD.diveEnd()
--   HUD.oddsBegin()  HUD.oddsSet(n, isFinal, tier)  HUD.lettersSet(name, fraction, tier?)  HUD.oddsEnd()
--   HUD.revealCard(info)  HUD.hideCard()  HUD.decisionShow(result, snapshot)  HUD.decisionHide()
--     (size, mutation, rate as a digit string, payout, speciesId, baitId, auto, boosted
--     are read from info / result). (phase 17) RARITY IS THE COPY'S: `tier` / `tierName` of the
--     Result (or of a tank row) decide the label and the colour; nothing here reads a rarity, a
--     colour or an income from the species. A bait is permanent: no counters anywhere ("Using
--     Bread Bite"); the chip reads snapshot.bait.equipped. The decision bar: DOCK (key 1) | RELEASE (2) | CARRY (3). With a
--     full tank DOCK reads TANK FULL and opens the aquarium screen: callbacks.openTank("replace").
--   HUD.setCarrying(info | nil)   info = { name, tierName, tier, rate, seconds }: the carrying strip in
--     the LIFT button's place (LIFT / AUTO and the prompt hide): "Carrying <name> · walk it to your
--     aquarium", a countdown when `seconds` is given, Dock now / Release / Tank -> callbacks.decision
--     ("Dock"), callbacks.decision("Release"), callbacks.openTank("replace"). nil hides it.
--   HUD.flash(color, seconds)  HUD.wipe(seconds, direction?)  HUD.worldPop(worldPos, text, color)
--   HUD.toast(text)  HUD.strengthPop(newStrength, delta)
--   HUD.levelUp(info)   { level, name, impact }: a new slam bar look (Notice "LevelUp")
--   HUD.gymLevel(level) does nothing: the pull-up screen shows level, XP and its own LEVEL UP moment
--   HUD.bought(kind, data)   "bar" { name, id } | "cosmic" { name, stage, multiplier? }: the purchase
--     celebration (any other kind: a plain toast)
--   HUD.openPanel("Shop"|"Index"|"Tank"|"Gym", arg?)  HUD.closePanel()  HUD.isPanelOpen()
--     ("Tank" is its own screen, TankPanel: the Tank button and openPanel("Tank", mode) only call
--     callbacks.openTank(mode); it never counts as an open HUD panel)
--   HUD.showJournal(snapshot, luckNormal, luckPerfect)  HUD.hideJournal()   (the Index panel + exact odds)
--   HUD.handleLiftKey (true): E starts a lift in the "lift" context
--   HUD._preview(parent, snapshot, opts)  HUD._step(dt)  HUD._freeze()  HUD._destroy()  HUD._test   look test only
--   callbacks: holdBegan() (a fresh press of E, the LIFT button or R2) holdEnded() decision(choice, slot)
--     (choice "Dock" | "Release" | "Carry"; the HUD never proposes "Swap" itself) openTank(mode: nil | "replace")
--     pin(slot, pinned) setQuick(bool) setReducedMotion(bool) preview(action, value) openJournal()
--     openShop(tab) setAuto(bool) shop(action, index) ("buyCosmic" from the goal card) openBait(tab?)
-- Cash is a canonical digit string (ReplicatedStorage.Ocean.Cash; a number from an older server is
-- accepted: M.norm). Text = Cash.short, live balance = Cash.settle, affordability = BigCash.compare.
-- Phase 8: depth = 2 x Strength, never sold; the pull-up bar is bought by hand at the bar, on its own
-- screen. The HUD only informs: Strength and reach (level and XP live on the pull-up screen); the Gym
-- panel (no button any more, HUD.openPanel("Gym") still opens it): the owned bar, the next bar
-- and its price (gym.next), the slam bar's look (snapshot.slam). An older snapshot (no gym / slam)
-- still renders; snapshot.chain is ignored. No training here: setTrainVisible / setAutoTrain do
-- nothing; trainBegan / trainEnded / setAutoTrain / zone and shop("buyChain" | "buyStation") never fire.
-- Phase 9: luck = snapshot.luck, never depth; no bait ladder; the chip under LIFT opens the Bait Shop.
-- Every public function is non-yielding (except the first HUD.init, which may wait for PlayerGui)
-- and safe to call in any order, repeatedly, and before HUD.init().

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
-- exact big-number cash (digit strings), optional: without the module the HUD falls back to plain numbers
local Cash, BigCash = nil, nil
do
	local m = Ocean:FindFirstChild("Cash") or Ocean:WaitForChild("Cash", 2)
	if m then
		local ok, c = pcall(require, m)
		if ok and type(c) == "table" and type(c.short) == "function" and type(c.settle) == "function" and type(c.fromLegacy) == "function" and type(c.BigCash) == "table" then
			Cash, BigCash = c, c.BigCash
		end
	end
end
local Catalog = nil
do
	local m = Ocean:FindFirstChild("Catalog")
	if m then
		local ok, c = pcall(require, m)
		if ok and type(c) == "table" then
			Catalog = c
		end
	end
end
local Sfx = nil
pcall(function()
	Sfx = require(script.Parent:WaitForChild("Sfx", 5))
end)
-- (phase 20) which species a biome holds now (6, or 9 with the expansion on) and the 36's display data
local SV = nil
pcall(function()
	SV = require(script.Parent:WaitForChild("SpeciesView", 5))
end)

-- the depth meter on the right edge during a dive (Ocean.DepthGauge); optional
local DepthGauge = nil
pcall(function()
	DepthGauge = require(script.Parent:WaitForChild("DepthGauge", 5))
end)
local function gauge(fn, ...)
	if DepthGauge and type(DepthGauge[fn]) == "function" then
		pcall(DepthGauge[fn], ...)
	end
end

local T = Config.tuning
-- the slam meter (Mt): the marker bounces bottom -> top in Mt.sweep ms and back down, again and again;
-- the green zone is the top end of the bar, from Mt.from to 1
local Mt = { w = 110, h = 550, pad = 7, tweens = {} }
do
	local cfg = type(T.meter) == "table" and T.meter or {}
	Mt.sweep = math.max(100, tonumber(cfg.sweepMs) or tonumber(cfg.durationMs) or 1200)
	Mt.from = math.clamp(tonumber(cfg.perfectFrom) or 0.86, 0.3, 0.97)
	Mt.luck = tonumber(cfg.perfectLuck) or 1.5
	Mt.inner = Mt.h - 2 * Mt.pad -- the marker's travel
	Mt.zone = math.floor(Mt.inner * (1 - Mt.from) + 0.5) -- height of the green zone
end

-- marker position 0 (bottom) .. 1 (top) after `ms` of charging: CatchMath.meterAt when the shared
-- module has it, else the same triangle wave computed here
function Mt.at(ms)
	ms = math.max(0, ms)
	local f = CatchMath.meterAt
	if type(f) == "function" then
		local ok, v = pcall(f, ms)
		if ok and type(v) == "number" and v == v then
			return math.clamp(v, 0, 1)
		end
	end
	local phase = (ms / Mt.sweep) % 2
	return phase <= 1 and phase or 2 - phase
end
local LEVELS = (Catalog and Catalog.levels) or Config.levels or {}
local ZONES = (Catalog and Catalog.zones) or T.zones or {}
local TIER_NAMES = T.tierNames or { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local CREATURES, BY_ID, BY_NAME, ZONE_AT = {}, {}, {}, {}
for i, z in ipairs(ZONES) do
	ZONE_AT[z.id] = i
	ZONE_AT[z.name] = i
end
do
	local list = Catalog and Catalog.creatures
	if not list then
		list = {}
		for _, z in ipairs(ZONES) do
			for _, rec in ipairs((Config.creatures or {})[z.id] or {}) do
				list[#list + 1] = rec
			end
		end
	end
	for i, rec in ipairs(list) do
		CREATURES[i] = rec
		BY_ID[rec.id] = rec
		BY_NAME[string.upper(rec.name)] = rec
	end
end

local POP_COUNT = 8
local POP_SECONDS = 0.8
local V0 = Vector2.new(0, 0)
local VC = Vector2.new(0.5, 0.5)
local WHITE = Color3.new(1, 1, 1)
local function H(s)
	return Color3.fromHex(s)
end
local INK = H("0a0815")
local TINT_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }
local TINT = {}
for i, h in ipairs(TINT_HEX) do
	TINT[i] = H(h)
end
local C = {
	gold = H("ffed60"), mint = H("70ff3b"), sky = H("8af7ff"), pink = H("ff8ce6"), cream = H("fffbe0"),
	str = H("ffb431"), cash = H("62ff3f"), toast = H("fff697"), dim = H("aab3d6"), navy = H("202a60"),
}
-- gradient specs: "hex[@pos] hex[@pos] ..." (evenly spread when no positions are given)
local BG = {
	gold = "fff992 ffbf22@.54 ff8506", red = "ff7678 ff172f@.45 d5000c", lime = "b4ff4c 75fc0d@.46 39cf09",
	blue = "62e4ff 1699ff", sea = "61ecff 259bff@.55 1762f4", grey = "c9cede 8d94ab@.5 6b718a",
	close = "ff867a ff434c@.48 f40011", dark = "495679 20233b", head = "ff8e06 ffcf24@.35 ffed86@.8 ffb500",
	rainbow = "ff419a@.02 ff8176@.15 ffe450@.29 9dfa5b@.46 29f4e5@.6 6586fe@.76 e254fc@.91",
}
local FONT, FONT2
do
	local ok, f = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
	FONT = ok and f or Font.fromEnum(Enum.Font.FredokaOne)
	local ok2, f2 = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.ExtraBold)
	FONT2 = ok2 and f2 or Font.fromEnum(Enum.Font.GothamBold)
end
local INNER = nil
pcall(function()
	INNER = Enum.BorderStrokePosition.Inner
end)
local AX = { L = Enum.TextXAlignment.Left, C = Enum.TextXAlignment.Center, R = Enum.TextXAlignment.Right }
local AY = { T = Enum.TextYAlignment.Top, M = Enum.TextYAlignment.Center, B = Enum.TextYAlignment.Bottom }
local BACK, QUAD, ELASTIC, LINEAR = Enum.EasingStyle.Back, Enum.EasingStyle.Quad, Enum.EasingStyle.Elastic, Enum.EasingStyle.Linear
local OUT, IN = Enum.EasingDirection.Out, Enum.EasingDirection.In

local HUD = {}
HUD.callbacks = {}
HUD.reducedMotion = false
HUD.handleLiftKey = true

-- every Instance reference lives in `ui`; `W` = show/hide widgets by name; `K` = sizes of the current layout class
local ui = { built = false, building = false, conns = {}, pops = {}, letterCells = {}, rayList = {}, wipeBubbles = {}, anim = {}, ids = nil }
local W = {}
local K = {}
local IMG, FB, SH = {}, {}, {}
local B = {} -- builders
local Pg = {} -- panel pages: Pg[name] = { build, refresh, w, h, title, icon }

local state = {
	mode = "Idle", liftEnabled = false, barOn = false, gymOpen = false, context = nil, prompt = nil, studio = false, quick = false,
	snapshot = nil, phone = false, touch = false, scale = 1, rootW = 1778, topPad = 70,
	coins = 0, rate = 0, coinsAt = os.clock(), coinShown = 0, coinText = "", coinPopAt = 0,
	strShown = 0, strTarget = 0, strText = "",
	holdInput = nil, holdChanged = nil, holdLook = nil,
	autoLift = false, autoAt = 0,
	meterActive = false, meterStart = 0, meterGen = 0, meterInBand = false,
	topSlot = nil, diveClosed = false, oddsClosed = false, lettersClosed = false,
	luckTarget = 1, luckShown = 1, luckRaw = 1, luckStep = 4, luckText = "", luckTickAt = 0,
	perfectMult = 1, perfectStamped = false, diveDepth = 0, depthText = "", zoneText = "", calloutGen = 0,
	oddsN = 1, oddsFinal = false, oddsTickAt = 0, oddsWaitAt = nil, raysGen = 0, lastTier = 1,
	lettersName = nil, lettersOrder = {}, lettersCount = 0, lettersDone = false,
	card = nil, decisionResult = nil, decisionSnapshot = nil, decisionLocked = false, decisionButtons = {},
	decisionPrimary = nil, decisionRelease = nil, decisionSig = "",
	wipeGen = 0, surfacing = false, flashGen = 0, toastGen = 0, strGen = 0, popGen = 0, levelGen = 0, stepWarned = false,
	panel = nil, gymTab = "pull", journal = nil, idx = { zone = 0, tier = 0, text = "" }, idsAt = 0, idsModule = nil,
	devOpen = false, devZone = nil,
}

-- forward declarations (assigned further down)
local applyMode, layout, buildDecision, refreshTop, refreshAction, applySnapshot, endHold, openPanel, closePanel, refreshPanel
local G = {} -- the goal card, the decision maths and small layout helpers (one table: the local-variable budget)

----------------------------------------------------------------------------------------
-- small utilities
----------------------------------------------------------------------------------------
local clamp = math.clamp

local function num(v, default)
	local n = tonumber(v)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return default
	end
	return n
end

-- 1234567 -> "1,234,567" (floors)
local function commas(n)
	n = num(n, 0)
	local negative = n < 0
	local s = string.format("%.0f", math.floor(math.abs(n)))
	while true do
		local replaced
		s, replaced = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
		if replaced == 0 then
			break
		end
	end
	return negative and ("-" .. s) or s
end

local function trimNum(n, decimals)
	local s = string.format("%." .. decimals .. "f", n)
	if string.find(s, ".", 1, true) then
		s = string.gsub(string.gsub(s, "0+$", ""), "%.$", "")
	end
	return s
end

-- the mockup's `fmt`: $875, $12.3K, $1.25M (extended to B and T)
local UNITS = { { 1e12, "T", 2 }, { 1e9, "B", 2 }, { 1e6, "M", 2 }, { 1e3, "K", 1 } }
local function fmtCash(n)
	n = num(n, 0)
	local sign = ""
	if n < 0 then
		sign = "-"
		n = -n
	end
	if n >= 10000 then
		for _, u in ipairs(UNITS) do
			if n >= u[1] * 0.9995 then
				return sign .. "$" .. string.format("%." .. u[3] .. "f", n / u[1]) .. u[2]
			end
		end
	end
	return sign .. "$" .. commas(n)
end

-- the mockup's `short`: 1200 -> "1.2K", 1600000 -> "1.6M"
local function fmtShort(n)
	n = num(n, 0)
	if n >= 1000 then
		for _, u in ipairs(UNITS) do
			if n >= u[1] then
				return trimNum(n / u[1], 2) .. u[2]
			end
		end
	end
	return commas(n)
end

local function fmtMult(m)
	return trimNum(num(m, 1), 2)
end

----------------------------------------------------------------------------------------
-- cash. With ReplicatedStorage.Ocean.Cash every amount is a canonical digit string ("0",
-- "8000000000000000") and all arithmetic is exact (BigCash). Without the module the same functions
-- work on plain numbers, so the HUD still loads. M.norm is THE normaliser: it accepts a number
-- (older server) or a digit string. Lua numbers made from cash (M.approx, M.secondsTo) are for
-- progress bars and time estimates only.
----------------------------------------------------------------------------------------
local M = { zero = Cash and "0" or 0 }
state.coins, state.rate, state.coinShown, state.milli = M.zero, M.zero, M.zero, 0
-- the pull-up bars of the shared Strength module, [id] = { name, price, strength, xp } (an older
-- module has none: {}). Only this table is read: no function of that module is ever called.
do
	local ok, s = pcall(function()
		return require(Ocean:FindFirstChild("Strength"))
	end)
	M.bars = (ok and type(s) == "table" and type(s.bars) == "table") and s.bars or {}
end

function M.norm(v)
	if Cash then
		if type(v) == "string" then
			return BigCash.valid(v) and v or nil
		elseif type(v) == "number" then
			local ok, s = pcall(Cash.fromLegacy, v)
			return (ok and type(s) == "string") and s or nil
		end
		return nil
	end
	local n = tonumber(v)
	if n == nil or n ~= n or n < 0 or n == math.huge then
		return nil
	end
	return math.floor(n)
end

function M.get(v)
	return M.norm(v) or M.zero
end

function M.cmp(a, b)
	if Cash then
		return BigCash.compare(a, b)
	end
	return (a < b and -1) or (a > b and 1) or 0
end

function M.add(a, b)
	if Cash then
		return BigCash.add(a, b)
	end
	return a + b
end

-- a - b, floored at zero
function M.sub(a, b)
	if Cash then
		return BigCash.compare(a, b) > 0 and BigCash.sub(a, b) or "0"
	end
	return math.max(0, a - b)
end

-- a x n (n = a small whole number)
function M.mul(a, n)
	if Cash then
		return BigCash.mulSmall(a, n)
	end
	return a * n
end

function M.half(a)
	if Cash then
		return (BigCash.divSmall(a, 2))
	end
	return math.floor(a / 2)
end

-- "$8Qa" (display only)
function M.short(a)
	if Cash then
		return Cash.short(a)
	end
	return fmtCash(a)
end

-- DISPLAY ONLY: an approximate Lua number (progress bars)
function M.approx(a)
	if Cash then
		return Cash.approx(a)
	end
	return a
end

-- the balance `ms` milliseconds after a snapshot: wallet, thousandths
function M.settle(wallet, rate, ms, milli)
	if Cash then
		return Cash.settle(wallet, rate, ms, milli)
	end
	local total = wallet + ((milli or 0) + rate * ms) / 1000
	local whole = math.floor(total)
	return whole, math.floor((total - whole) * 1000)
end

-- DISPLAY ONLY: seconds until `price` is affordable at `rate` (0 = now, nil = never)
function M.secondsTo(balance, rate, price)
	if M.cmp(balance, price) >= 0 then
		return 0
	end
	if M.cmp(rate, M.zero) <= 0 then
		return nil
	end
	local ok, s = pcall(function()
		if Cash and type(Cash.secondsTo) == "function" then
			return Cash.secondsTo(balance, rate, price)
		end
		return math.ceil(M.approx(M.sub(price, balance)) / M.approx(rate))
	end)
	return ok and s or nil
end

-- (the helpers below live in M too: this file is close to Luau's limit of 200 locals per function)
-- "$8Qa" from a number or a digit string
function M.money(v)
	return M.short(M.get(v))
end

-- "+$8Qa/s"
function M.perSec(v)
	return "+" .. M.short(M.get(v)) .. "/s"
end

-- inspect view: every digit ("$5,000,000,000,000") and the amount in words ("5 trillion", nil below 1,000)
function M.full(a)
	if Cash and type(Cash.full) == "function" then
		local ok, digits, word = pcall(Cash.full, a)
		if ok and type(digits) == "string" then
			local head = string.match(BigCash.short(a), "^[%d%.]+") or ""
			return digits, (type(word) == "string" and word ~= "") and (head .. " " .. word) or nil
		end
	end
	return "$" .. commas(M.approx(a)), nil
end

-- seconds -> "45s", "2m 10s", "3h 20m", "2d 4h" (nil = never)
function M.time(sec)
	if sec == nil or sec ~= sec then
		return "never"
	end
	if sec <= 0 then
		return "now"
	end
	sec = math.ceil(sec)
	if sec < 60 then
		return sec .. "s"
	elseif sec < 3600 then
		return math.floor(sec / 60) .. "m " .. (sec % 60) .. "s"
	elseif sec < 86400 then
		return math.floor(sec / 3600) .. "h " .. math.floor(sec % 3600 / 60) .. "m"
	elseif sec < 86400 * 100 then
		return math.floor(sec / 86400) .. "d " .. math.floor(sec % 86400 / 3600) .. "h"
	end
	return "99d+"
end

-- probability -> percentage with enough decimals to stay non-zero
local function fmtPercent(p)
	p = num(p, 0)
	if p <= 0 then
		return "0%"
	end
	local pct = p * 100
	local decimals = pct >= 10 and 1 or 2
	while decimals < 9 and pct < (10 ^ -decimals) * 0.95 do
		decimals = decimals + 1
	end
	return string.format("%." .. decimals .. "f%%", pct)
end

local function col(hex, s)
	return '<font color="#' .. hex .. '">' .. s .. "</font>"
end

local function nameSeed(name)
	local h = 7
	for i = 1, #name do
		h = (h * 31 + string.byte(name, i)) % 2147483647
	end
	return h
end

local function play(name, opts)
	if Sfx then
		pcall(Sfx.play, name, opts)
	end
end

local function hasCb(name)
	return type(HUD.callbacks) == "table" and type(HUD.callbacks[name]) == "function"
end

-- call a Controller callback if it exists; never let it break the HUD
local function fire(name, ...)
	if not hasCb(name) then
		return
	end
	local ok, err = pcall(HUD.callbacks[name], ...)
	if not ok then
		warn("[OceanHUD] callback " .. tostring(name) .. " failed: " .. tostring(err))
	end
end

local function zoneNameOf(v)
	if type(v) == "table" then
		v = v.name or v.id
	end
	if v == nil or tostring(v) == "" then
		return nil
	end
	local z = ZONES[ZONE_AT[v] or 0]
	return z and z.name or tostring(v)
end

local function speciesOf(id)
	return BY_ID[id] or (Config.species and Config.species[id])
end

-- (phase 17) a rarity given as a number (1..6) or as its name -> 1..6 | nil (none given)
local TIER_AT = {}
for i, n in ipairs(TIER_NAMES) do
	TIER_AT[n] = i
end
local function tierIndexOf(v)
	if type(v) == "string" and TIER_AT[v] then
		return TIER_AT[v]
	end
	local n = tonumber(v)
	if n == nil or n ~= n then
		return nil
	end
	return clamp(math.floor(n + 0.5), 1, #TIER_NAMES)
end
-- the frame of a species that shows no rarity (a species has none of its own): no tier's colour
local NO_TIER = H("93a4e6")
local NO_TIER_HEX = "b9c6ff"

local function zoneCreatures(zoneId)
	if SV then
		return SV.pool(zoneId, state.snapshot)
	end
	local list = Config.creatures and Config.creatures[zoneId]
	if type(list) == "table" and #list > 0 then
		return list
	end
	list = {}
	for _, rec in ipairs(CREATURES) do
		if rec.zone == zoneId then
			list[#list + 1] = rec
		end
	end
	return list
end

local function tierColor(tier)
	return TINT[clamp(math.floor(num(tier, 1) + 0.5), 1, #TINT)]
end

-- white -> mint -> gold -> hot pink (thresholds 1.5, 2.5, 5)
local function luckColor(l)
	if l <= 1 then
		return WHITE
	elseif l < 1.5 then
		return WHITE:Lerp(C.mint, (l - 1) / 0.5)
	elseif l < 2.5 then
		return C.mint:Lerp(C.gold, l - 1.5)
	elseif l < 5 then
		return C.gold:Lerp(C.pink, (l - 2.5) / 2.5)
	end
	return C.pink
end

-- The luck number is painted with a moving shine: a vivid version of the colour with a white band
-- that sweeps across it (the band is moved every frame in step()).
local function luckPaint(c)
	if not ui.luckShine then
		ui.luckNum.TextColor3 = c
		return
	end
	local h, s = c:ToHSV()
	local vivid = c
	if s >= 0.08 then
		vivid = Color3.fromHSV(h, clamp(s * 1.7, 0.72, 1), 1)
	end
	ui.luckNum.TextColor3 = WHITE
	ui.luckShine.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, vivid),
		ColorSequenceKeypoint.new(0.36, vivid),
		ColorSequenceKeypoint.new(0.5, WHITE),
		ColorSequenceKeypoint.new(0.64, vivid),
		ColorSequenceKeypoint.new(1, vivid),
	})
end

-- Does the luck handed to diveSet already contain the Perfect multiplier?
local function perfectIncluded(depth, raw, mult)
	local snap = type(state.snapshot) == "table" and state.snapshot or {}
	-- phase 9 (snapshot.luck.base): luck no longer grows with depth
	local expected = (type(snap.luck) == "table" and snap.luck.base ~= nil) and 1 or CatchMath.depthLuck(num(depth, 0))
	if expected <= 0 or raw <= 0 or mult <= 0 then
		return false
	end
	local pearl = math.max(1e-6, num(snap.pearl, 1))
	local r = raw / expected
	local function dist(candidate)
		return math.abs(math.log(r / candidate))
	end
	return math.min(dist(mult), dist(pearl * mult)) < math.min(dist(1), dist(pearl))
end

-- the live balance: the snapshot's balance settled forward to now (exact). Not for every frame:
-- step() asks ten times a second, buttons ask when pressed.
local function coinsNow()
	local ms = math.max(0, (os.clock() - state.coinsAt) * 1000)
	local ok, wallet = pcall(M.settle, state.coins, state.rate, ms, state.milli)
	return (ok and M.norm(wallet) ~= nil) and wallet or state.coins
end

-- the stats block (430 wide by design) scaled to the room left of the LIFT button, or of the widest
-- decision row while a decision is open (landscape; in portrait those sit above the block)
function G.fitStats()
	if not ui.built or not ui.statsFit then
		return
	end
	local left = (state.rootW or 1778) / 2 - (state.mode == "Decision" and 472 or 343)
	ui.statsFit.Scale = state.portrait and 1 or clamp((left - 32) / 430, 0.5, 1)
end

-- The pull-up bar's own screen (552 x 236 px at the bottom centre, its own scale, a notice strip above
-- it): state.gymCover = what it would cover here { stats, luck, toast (a higher place | nil) }
function G.gymFit(size, s, luckY)
	local k = clamp(math.min((size.X - 22) / 560, (size.Y - 18) / 382), 0.05, 1.09)
	local half, tall = 280 * k / s, (240 * k + 22) / s -- half its width, its height (design units)
	local left = state.rootW / 2 - half
	local over = tall + 72 * k / s
	state.gymCover = {
		stats = 20 + 440 * ui.statsFit.Scale > left,
		luck = state.rootW - 173 < state.rootW / 2 + half and luckY < tall,
		toast = (state.rootH * 0.33 - 25 < over) and UDim2.new(0.5, 0, 1, -over - 30) or nil,
	}
end

-- keep a stats row (icon, big value, small value) inside `state.statsAvail`: very long values shrink it
function G.fitRow(row, big, small, sc)
	local w = row and row.AbsoluteSize.X or 0
	if w < 1 then
		return
	end
	local unit = w / 440 -- pixels per design unit, the row's own scale included
	local content = 52 + 20 + (big.AbsoluteSize.X + small.AbsoluteSize.X) / unit
	local s = clamp((state.statsAvail or 440) / content, 0.45, 1)
	if math.abs(sc.Scale - s) > 0.01 then
		sc.Scale = s
	end
end

-- the player's paid Cosmic rank (0..3): part of every creature's rate
function M.stage()
	local c = type(state.snapshot) == "table" and state.snapshot.cosmic
	return type(c) == "table" and clamp(math.floor(num(c.stage, 0)), 0, 3) or 0
end

-- one COPY's own income (canonical amount): what the server sent (number or digit string). Only when
-- it sent none: Cash.rate for that copy (its size, mutation, earnings roll, landing and, phase 17, its
-- own rolled rarity `tier`: a name or 1..6) at the player's Cosmic rank. Never a number of the species.
function M.creature(given, id, size, mutation, tier, yieldPct, catchMeters)
	local r = M.norm(given)
	if r ~= nil then
		return r
	end
	if Cash and type(Cash.rate) == "function" and id ~= nil then
		local t = tierIndexOf(tier)
		local ok, s = pcall(Cash.rate, id, size, mutation, M.stage(), yieldPct, catchMeters, t and TIER_NAMES[t] or nil)
		if ok and M.norm(s) ~= nil then
			return s
		end
	end
	return M.zero
end

-- (phase 17) base-rate preview of a species AT ONE RARITY (a Standard, Natural, 100% copy at the
-- player's Cosmic rank): Cash.baseFor(id, tierName), the server's own table. nil while the shared
-- Cash module has no baseFor (a server of before phase 17) or does not know the pair.
function M.base(id, tier)
	local t = tierIndexOf(tier)
	if not (Cash and type(Cash.baseFor) == "function") or id == nil or t == nil then
		return nil
	end
	local ok, base = pcall(Cash.baseFor, id, TIER_NAMES[t])
	base = ok and M.norm(base) or nil
	if base == nil then
		return nil
	end
	local stage = M.stage()
	if stage > 0 and type(Cash.rate) == "function" then
		local okR, s = pcall(Cash.rate, id, "Standard", "Natural", stage, nil, nil, TIER_NAMES[t])
		if okR and M.norm(s) ~= nil then
			return M.norm(s)
		end
	end
	return base
end

-- "$1 - $125/s": what a species earns from Common to Secret (M.base); nil without Cash.baseFor
function M.baseRange(id)
	local lo, hi = M.base(id, 1), M.base(id, #TIER_NAMES)
	if lo == nil or hi == nil then
		return nil
	end
	return M.short(lo) .. " - " .. M.short(hi) .. "/s"
end

----------------------------------------------------------------------------------------
-- tween + instance helpers
----------------------------------------------------------------------------------------
local function tween(obj, seconds, props, style, direction, delaySeconds)
	if obj == nil then
		return nil
	end
	local info = TweenInfo.new(math.max(0.001, seconds or 0.2), style or QUAD, direction or OUT, 0, false, delaySeconds or 0)
	local ok, tw = pcall(function()
		return TweenService:Create(obj, info, props)
	end)
	if ok and tw then
		tw:Play()
		return tw
	end
	return nil
end

-- jump a UIScale to `from` and settle to `to` with overshoot (reduced motion: no pop)
local function pop(scaleObj, from, seconds, style, to)
	if scaleObj == nil then
		return
	end
	to = to or 1
	if HUD.reducedMotion then
		scaleObj.Scale = to
		return
	end
	scaleObj.Scale = from
	tween(scaleObj, seconds or 0.25, { Scale = to }, style or BACK, OUT)
end

local function O(x, y)
	return UDim2.fromOffset(x, y)
end
local function S(x, y)
	return UDim2.fromScale(x, y)
end
local P = UDim2.new

local function new(class, props, parent)
	local o = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			o[k] = v
		end
	end
	o.Parent = parent
	return o
end

-- transparent frame
local function fr(parent, props)
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	if props then
		for k, v in pairs(props) do
			f[k] = v
		end
	end
	f.Parent = parent
	return f
end

local function corner(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius and UDim.new(0, radius) or UDim.new(1, 0)
	c.Parent = parent
	return c
end

-- box outline (drawn inside the box, like a CSS border) or, with onText, a text outline
local function stroke(parent, thick, color, alpha, onText)
	local s = Instance.new("UIStroke")
	s.Thickness = thick
	s.Color = color or INK
	s.Transparency = alpha or 0
	if not onText then
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		if INNER then
			s.BorderStrokePosition = INNER
		end
	end
	s.Parent = parent
	return s
end

local function cseq(spec)
	local parts = string.split(spec, " ")
	local keys = {}
	local last = -1
	for i, p in ipairs(parts) do
		local hex, at = string.match(p, "^(%x+)@?([%d%.]*)$")
		local t = tonumber(at) or ((i - 1) / math.max(1, #parts - 1))
		if i == 1 and t > 0 then
			keys[#keys + 1] = ColorSequenceKeypoint.new(0, H(hex))
			last = 0
		end
		t = clamp(math.max(t, last + 0.001), 0, 1)
		last = t
		keys[#keys + 1] = ColorSequenceKeypoint.new(t, H(hex))
	end
	if last < 1 then
		keys[#keys + 1] = ColorSequenceKeypoint.new(1, keys[#keys].Value)
	end
	return ColorSequence.new(keys)
end

local function grad(parent, rot, spec)
	local g = Instance.new("UIGradient")
	g.Rotation = rot or 90
	g.Color = cseq(spec)
	g.Parent = parent
	return g
end

local function nseq(list)
	local keys = {}
	for i = 1, #list, 2 do
		keys[#keys + 1] = NumberSequenceKeypoint.new(list[i], list[i + 1])
	end
	return NumberSequence.new(keys)
end
local SHINE = nseq({ 0, 1, 0.21, 1, 0.213, 0.87, 0.33, 0.87, 0.333, 1, 1, 1 })

local function hlist(parent, gap, align, valign)
	return new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, gap or 0),
		HorizontalAlignment = align or Enum.HorizontalAlignment.Center, VerticalAlignment = valign or Enum.VerticalAlignment.Center,
	}, parent)
end

local function vlist(parent, gap, align, valign)
	return new("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, gap or 0),
		HorizontalAlignment = align or Enum.HorizontalAlignment.Center, VerticalAlignment = valign or Enum.VerticalAlignment.Top,
	}, parent)
end

-- display text: Montserrat Black, white, thick dark outline (the mockup's .19em text stroke).
-- o = { t, s, c, pos, size, anchor, ax, ay, st (0 = none), sh (drop shadow twin), wrap, rich, auto, fit, z, order, name, font }
local function txt(parent, o)
	local size = o.s or 32
	local props = {
		Name = o.name or "T", BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = o.font or FONT, Text = o.t or "",
		TextSize = size, TextColor3 = o.c or WHITE, ZIndex = o.z or 2, LayoutOrder = o.order or 0,
		Position = o.pos or O(0, 0), Size = o.size or S(1, 1), AnchorPoint = o.anchor or V0,
		TextXAlignment = AX[o.ax or "C"], TextYAlignment = AY[o.ay or "M"], TextWrapped = o.wrap == true, RichText = o.rich == true,
	}
	if o.auto then
		props.AutomaticSize = Enum.AutomaticSize.X
	end
	local thick = o.st or math.max(1.5, size * 0.095)
	local shadow = nil
	if o.sh then
		-- the twin carries the layout; the visible label rides on top of it, shifted up
		props.TextColor3 = INK
		shadow = new("TextLabel", props, parent)
		stroke(shadow, thick, INK, 0, true)
		props.TextColor3 = o.c or WHITE
		props.Position = O(0, -math.max(2, size * 0.074))
		props.Size = S(1, 1)
		props.AnchorPoint = V0
		props.AutomaticSize = nil
		props.Name = "Face"
		parent = shadow
	end
	local l = new("TextLabel", props, parent)
	if o.fit then
		l.TextScaled = true
		new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.min(o.fit, size) }, l)
		if shadow then
			shadow.TextScaled = true
			new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.min(o.fit, size) }, shadow)
		end
	end
	if thick > 0 then
		stroke(l, thick, o.ink or INK, 0, true)
	end
	if shadow then
		SH[l] = shadow
	end
	return l
end

-- set a label's text (and its shadow twin's)
local function setT(l, text)
	if l.Text ~= text then
		l.Text = text
		local s = SH[l]
		if s then
			s.Text = text
		end
	end
end

-- the layout object of a label (its shadow twin when it has one)
local function outer(l)
	return SH[l] or l
end

-- size / mutation tags (the shared visual language): LARGE / GIANT / COLOSSAL, GILDED (gold),
-- PRISMATIC (animated rainbow), CELESTIAL (pale star blue with sparkles). Standard / Natural: nothing.
local Tag = {
	size = { Large = { "LARGE", "c8f4ff" }, Giant = { "GIANT", "ffb431" }, Colossal = { "COLOSSAL", "ff5d6c" } },
	mut = { Gilded = { "GILDED", "ffd24a" }, Prismatic = { "PRISMATIC", "ffffff" }, Celestial = { "CELESTIAL", "b9f3ff" } },
	sig = setmetatable({}, { __mode = "k" }),
	at = { { -0.05, 0.28 }, { 1.05, 0.7 }, { 0.52, -0.04 } },
}

-- (re)fills `holder` (a frame with a horizontal list) with the tags; returns true when it shows any
function Tag.set(holder, size, mutation, s)
	local st, mt = Tag.size[size], Tag.mut[mutation]
	local sig = tostring(st and st[1]) .. "|" .. tostring(mt and mt[1]) .. "|" .. tostring(s)
	if Tag.sig[holder] ~= sig then
		Tag.sig[holder] = sig
		for _, child in ipairs(holder:GetChildren()) do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		if st then
			txt(holder, { name = "Size", t = st[1], s = s, c = Color3.fromHex(st[2]), auto = true, size = UDim2.fromOffset(0, s + 8), order = 1 })
		end
		if mt then
			local l = txt(holder, { name = "Mutation", t = mt[1], s = s, c = Color3.fromHex(mt[2]), auto = true, size = UDim2.fromOffset(0, s + 8), order = 2 })
			if mutation == "Prismatic" then
				local g = Instance.new("UIGradient")
				g.Parent = l
				ui.anim[#ui.anim + 1] = { kind = "prism", o = g }
			elseif mutation == "Celestial" then
				for k = 1, 3 do
					local d = Instance.new("Frame")
					d.Name = "Spark"
					d.BorderSizePixel = 0
					d.BackgroundColor3 = WHITE
					d.AnchorPoint = VC
					d.Position = UDim2.fromScale(Tag.at[k][1], Tag.at[k][2])
					d.Size = UDim2.fromOffset(math.floor(s * 0.32), math.floor(s * 0.32))
					d.Rotation = 45
					d.ZIndex = 5
					d.Parent = l
					ui.anim[#ui.anim + 1] = { kind = "spark", o = d, phase = k * 2.1 }
				end
			end
		end
	end
	local any = st ~= nil or mt ~= nil
	holder.Visible = any
	return any
end

-- images by AssetIds key, with a tidy fallback (coloured shape + text) while the id is missing
local function imageId(key)
	local ids = ui.ids
	if not ids or not key then
		return nil
	end
	if string.find(key, "|", 1, true) then
		-- "first|second": the first key that has an id
		for _, k in ipairs(string.split(key, "|")) do
			if ids[k] then
				return ids[k]
			end
		end
		return nil
	end
	return ids[key]
end

local function applyImg(i)
	local key = IMG[i]
	local id = imageId(key)
	i.Image = id or ""
	local fb = i:FindFirstChild("FB")
	if id == nil and FB[i] and not (SV and SV.portraitKey(i, key)) then
		if not fb then
			local spec = FB[i]
			fb = fr(i, { Name = "FB", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(0.62, 0.62), BackgroundTransparency = 0, BackgroundColor3 = spec[2] or H("3b6cf0") })
			new("UIAspectRatioConstraint", nil, fb)
			corner(fb, 12)
			stroke(fb, 3, INK)
			txt(fb, { t = spec[1], s = 40, fit = 6, pos = S(0.1, 0.1), size = S(0.8, 0.8), st = 2 })
		end
		fb.Visible = true
	elseif fb then
		fb.Visible = false
	end
end

local function img(parent, key, props, fbText, fbColor)
	local i = new("ImageLabel", { Name = "Img", BackgroundTransparency = 1, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Fit, ZIndex = 3 }, nil)
	if props then
		for k, v in pairs(props) do
			i[k] = v
		end
	end
	i.Parent = parent
	IMG[i] = key or false
	if fbText then
		FB[i] = { fbText, fbColor }
	end
	applyImg(i)
	return i
end

local function setImg(i, key)
	if IMG[i] ~= key then
		IMG[i] = key or false
		applyImg(i)
	end
end

local function refreshImages()
	for i in pairs(IMG) do
		if i.Parent == nil then
			IMG[i] = nil
			FB[i] = nil
		else
			applyImg(i)
		end
	end
end

-- ReplicatedStorage.Ocean.AssetIds may not exist yet (uploads finishing): look again lazily
local function loadIds()
	if ui.fixedIds then
		return
	end
	local m = Ocean:FindFirstChild("AssetIds")
	if m == nil or m == state.idsModule then
		return
	end
	local ok, t = pcall(require, m)
	if ok and type(t) == "table" and type(t.images) == "table" then
		state.idsModule = m
		ui.ids = t.images
		refreshImages()
	end
end

-- the mockup's stud texture, tiled (invisible until the image id exists)
local function dots(parent, inset, radius, tile)
	local d = img(parent, "ui/icon/studs", { Name = "Dots", Position = O(inset, inset), Size = P(1, -2 * inset, 1, -2 * inset), ScaleType = Enum.ScaleType.Tile, TileSize = O(tile or 30, tile or 30), ZIndex = 1 })
	corner(d, math.max(2, radius))
	return d
end

-- springy press (0.935) and hover (1.04) on a button's UIScale
local function pressable(btn, sc)
	btn.MouseButton1Down:Connect(function()
		if not HUD.reducedMotion then
			tween(sc, 0.07, { Scale = 0.935 })
		end
	end)
	local function up()
		if sc.Scale ~= 1 then
			if HUD.reducedMotion then
				sc.Scale = 1
			else
				tween(sc, 0.22, { Scale = 1 }, BACK, OUT)
			end
		end
	end
	btn.MouseButton1Up:Connect(up)
	btn.MouseLeave:Connect(up)
	btn.MouseEnter:Connect(function()
		if not HUD.reducedMotion and not state.touch then
			tween(sc, 0.12, { Scale = 1.04 })
		end
	end)
end

local function glossSeq(hiF, hiA, loF, loA)
	hiF = clamp(hiF, 0.01, 0.45)
	loF = clamp(loF, 0.01, 0.45)
	return nseq({ 0, 1 - hiA, hiF, 1 - hiA, hiF, 1, 1 - loF, 1, 1 - loF, 1 - loA, 1, 1 - loA })
end

-- The mockup's ".face": rounded box, thick dark border, gradient fill, inner top highlight, bottom
-- shade, faint inner ring and a hard drop shadow. Sizes are the CSS outer box (border included).
-- o = { x, y, w, h | pos, size, anchor, r, b, bg, rot, ink, hi, hiA, lo, loA, loC, ring, ringA, drop, dropC,
--       btn, press, shine, dots, gloss, z, order, name }  ->  { f = holder, body, sc, grad, line }
local function face(parent, o)
	local r, b, h = o.r or 17, o.b or 5, o.h or 100
	local holder = fr(parent, {
		Name = o.name or "Face", AnchorPoint = o.anchor or VC, ZIndex = o.z or 1, LayoutOrder = o.order or 0,
		Size = o.size or O(o.w or 100, h), Position = o.pos or O((o.x or 0) + (o.w or 100) / 2, (o.y or 0) + h / 2),
	})
	local rec = { f = holder, sc = new("UIScale", nil, holder) }
	local drop = o.drop or 6
	if drop > 0 then
		corner(fr(holder, { Name = "Drop", BackgroundColor3 = H(o.dropC or "130d2c"), BackgroundTransparency = 0.62, Position = O(0, drop), Size = S(1, 1) }), r)
	end
	local body = new(o.btn and "TextButton" or "Frame", { Name = "Body", BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = S(1, 1) }, holder)
	if o.btn then
		body.Text = ""
		body.AutoButtonColor = false
	end
	corner(body, r)
	rec.body = body
	rec.line = stroke(body, b, o.ink and H(o.ink) or INK)
	rec.grad = grad(body, o.rot or 90, o.bg or BG.gold)
	if o.dots then
		dots(body, b, r - b, type(o.dots) == "number" and o.dots or 30)
	end
	if o.gloss ~= false then
		local gl = fr(body, { Name = "Gloss", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = O(b, b), Size = P(1, -2 * b, 1, -2 * b) })
		corner(gl, math.max(2, r - b))
		local inner = math.max(8, h - 2 * b)
		local lo = H(o.loC or "09092a")
		new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, WHITE), ColorSequenceKeypoint.new(0.5, WHITE), ColorSequenceKeypoint.new(0.5, lo), ColorSequenceKeypoint.new(1, lo) }),
			Transparency = glossSeq((o.hi or 5) / inner, o.hiA or 0.42, (o.lo or 8) / inner, o.loA or 0.21),
		}, gl)
		if (o.ring or 3) > 0 then
			stroke(gl, o.ring or 3, WHITE, 1 - (o.ringA or 0.27))
		end
	end
	if o.shine then
		local sh = fr(body, { Name = "Shine", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = O(b, b), Size = P(1, -2 * b, 1, -2 * b) })
		corner(sh, math.max(2, r - b))
		new("UIGradient", { Rotation = 26, Transparency = SHINE }, sh)
	end
	if o.btn and o.press ~= false then
		pressable(body, rec.sc)
	end
	return rec
end

-- widgets: a frame shown/hidden with a springy scale pop
local function widget(name, f)
	local w = { f = f, sc = f:FindFirstChildOfClass("UIScale") or new("UIScale", nil, f), on = false, gen = 0 }
	f.Visible = false
	W[name] = w
	return w
end

local function show(w, on, quiet)
	if w == nil then
		return
	end
	on = on and true or false
	if w.on == on then
		return
	end
	w.on = on
	w.gen = w.gen + 1
	local gen = w.gen
	if on then
		w.f.Visible = true
		if HUD.reducedMotion or quiet then
			w.sc.Scale = 1
		else
			w.sc.Scale = 0.6
			tween(w.sc, 0.3, { Scale = 1 }, BACK, OUT)
		end
	elseif HUD.reducedMotion or quiet then
		w.f.Visible = false
	else
		tween(w.sc, 0.12, { Scale = 0.6 }, QUAD, IN)
		task.delay(0.13, function()
			if w.gen == gen then
				w.f.Visible = false
			end
		end)
	end
end

local function isOn(name)
	local w = W[name]
	return w ~= nil and w.on
end

local refreshDev, toggleAuto, hit

-- sizes that differ between the desktop/tablet layout and the landscape-phone layout
-- (the mockup's `max-height:500px` rules: everything in panels a notch bigger)
local function setSizes()
	local ph = state.phone
	K.stat = ph and 40 or 34
	K.small = ph and 30 or 23
	K.goalW, K.goalH = ph and 430 or 340, ph and 86 or 62 -- the Cosmic rank plate
	K.tag = ph and 30 or 25
	K.motion = ph and 75 or 57
	-- phone panels: the desktop panel with fewer columns, zoomed 1.3x (close 92, tile text 26, price 87...)
	K.zoom = ph and 1.3 or 1
	K.panelW = ph and 1108 or 1150
	K.panelF = ph and 0.92 or 0.94
	K.gymW = ph and 1254 or 1330
	K.title = 56
	K.head = 95
	K.close = 70
	K.note = 21
	K.priceH = 67
	K.tname = 20
	K.tnameH = 47
	K.tsmall = 17
	K.filt = 24
	K.filtH = 58
	K.cols = ph and 4 or 6
	K.gcols = ph and 4 or 5
end

-- invisible button over a holder: press pop on the holder's UIScale, fn on activation
hit = function(holder, fn, z)
	local b = new("TextButton", { Name = "Hit", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = S(1, 1), ZIndex = z or 8 }, holder)
	pressable(b, holder:FindFirstChildOfClass("UIScale") or new("UIScale", nil, holder))
	b.Activated:Connect(fn)
	return b
end

----------------------------------------------------------------------------------------
-- builders: main HUD
----------------------------------------------------------------------------------------
function B.overlays()
	local root = ui.root
	local layer = fr(root, { Name = "Pops", Size = S(1, 1), ZIndex = 5 })
	for i = 1, POP_COUNT do
		local l = txt(layer, { name = "Pop" .. i, s = 34, c = C.gold, anchor = VC, size = O(360, 44) })
		l.Visible = false
		ui.pops[i] = { label = l, line = l:FindFirstChildOfClass("UIStroke"), scale = new("UIScale", nil, l), active = false, start = 0, world = Vector3.new() }
	end
	local sheet = fr(root, { Name = "Wipe", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = S(-0.25, 1.2), Size = S(1.5, 2.4), ZIndex = 90, Visible = false })
	grad(sheet, 90, "c8f8ff 46cdf0@.5 1e7fd6")
	for i = 1, 7 do
		local b = fr(sheet, { BackgroundTransparency = 0.5, BackgroundColor3 = WHITE, Size = O(60, 60) })
		corner(b)
		ui.wipeBubbles[i] = b
	end
	ui.wipe = sheet
	ui.flash = fr(root, { Name = "Flash", BackgroundColor3 = WHITE, Size = S(1, 1), ZIndex = 95, Visible = false })
end

local SIDES = {
	{ "Shop", "shop", BG.rainbow, 25 }, { "Index", "index", "4eeafa 0984fb", 90 },
	{ "Tank", "tank", "aaff7a 02e3b8", 90 },
}
function B.rails()
	local f = fr(ui.root, { Name = "Rails", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1, 1), ZIndex = 10 })
	ui.sides = {}
	for i, sd in ipairs(SIDES) do
		local right = i > 2
		local t = face(f, {
			name = sd[1], w = 133, h = 135, bg = sd[3], rot = sd[4], btn = true, shine = true, dots = true,
			pos = P(right and 1 or 0, right and -84.5 or 84.5, 0.27, 67.5 + ((i - 1) % 2) * 155),
		})
		img(t.body, "ui/icon/" .. sd[2], { Position = P(0.05, 0, 0, -7), Size = S(0.9, 0.85), Rotation = -6 }, string.sub(sd[1], 1, 1), H("23306e"))
		txt(t.body, { t = sd[1], s = 33, pos = P(0, 0, 1, -47), size = P(1, 0, 0, 40), z = 4 })
		t.body.Activated:Connect(function()
			if state.mode == "Idle" or state.mode == "Decision" then
				play("click")
				openPanel(sd[1])
			end
		end)
		ui.sides[i] = t
	end
	widget("rails", f)
end

function B.stats()
	local holder = fr(ui.root, { Name = "Stats", AnchorPoint = Vector2.new(0, 1), Position = P(0, 20, 1, -28), Size = O(440, 190), ZIndex = 10 })
	-- (G.fitStats scales the box to the room left of the big button or the decision buttons)
	local f = fr(holder, { Name = "Box", AnchorPoint = Vector2.new(0, 1), Position = S(0, 1), Size = S(1, 1) })
	ui.statsFit = new("UIScale", nil, f)
	vlist(f, 8, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Bottom)
	-- Strength with the reach, cash with the income
	local function row(order, icon, fbT, fbC, color, smallColor)
		local r = fr(f, { Name = icon, Size = O(440, 50), LayoutOrder = order })
		hlist(r, 10, Enum.HorizontalAlignment.Left)
		img(r, "ui/icon/" .. icon, { Size = O(52, 50), LayoutOrder = 1 }, fbT, fbC)
		local big = txt(r, { name = "Big", t = "0", s = K.stat, c = color, auto = true, size = O(0, 50), order = 2 })
		local small = txt(r, { name = "Small", s = K.small, c = smallColor, auto = true, size = O(0, 50), order = 3 })
		return big, small, new("UIScale", nil, big), r
	end
	ui.strength, ui.depth, ui.strengthScale, ui.strRow = row(1, "muscle", "S", H("ff9a1f"), C.str, C.sky)
	ui.cash, ui.rateText, ui.cashScale, ui.cashRow = row(2, "cash", "$", H("21b24a"), C.cash, C.gold)
	ui.strRowScale = new("UIScale", nil, ui.strRow)
	ui.cashRowScale = new("UIScale", nil, ui.cashRow)
	-- the goal card (only while a next Cosmic rank is offered): a compact plate, or one BUY button
	local gw, gh, g = K.goalW, K.goalH, K.goalH / 62
	local slot = fr(f, { Name = "Goal", Size = O(gw, gh + 4), LayoutOrder = 5, Visible = false })
	ui.goalSlot = slot
	local card = face(slot, { name = "Card", x = 0, y = 0, w = gw, h = gh, r = 14, b = 3, bg = "34449a 171c4a", drop = 3, hiA = 0.2, loA = 0.3, ring = 0 })
	ui.goalCard = card
	ui.goalTitle = txt(card.body, { name = "Title", s = 16 * g, c = C.gold, ax = "L", pos = O(12, 5 * g), size = P(0.6, -12, 0, 20 * g), z = 4, st = 2.5, fit = 7 })
	ui.goalPrice = txt(card.body, { name = "Price", s = 18 * g, c = C.cash, ax = "R", pos = P(0.6, 0, 0, 4 * g), size = P(0.4, -12, 0, 22 * g), z = 4, st = 2.5, fit = 7 })
	local gbar = fr(card.body, { Name = "Bar", BackgroundTransparency = 0, BackgroundColor3 = H("0b1030"), Position = O(10, 28 * g), Size = P(1, -20, 0, 12 * g), ZIndex = 4 })
	corner(gbar, 6)
	stroke(gbar, 2.5, INK)
	ui.goalFill = fr(gbar, { Name = "Fill", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = O(2.5, 2.5), Size = P(0, 0, 1, -5) })
	corner(ui.goalFill, 4)
	grad(ui.goalFill, 90, BG.lime)
	ui.goalNeed = txt(card.body, { name = "Need", s = 13 * g, c = C.str, ax = "L", pos = O(12, 42 * g), size = P(1, -24, 0, 16 * g), z = 4, st = 2, fit = 7 })
	ui.goalTime = txt(card.body, { name = "Time", s = 13 * g, c = C.sky, ax = "R", pos = P(0.6, 0, 0, 42 * g), size = P(0.4, -12, 0, 16 * g), z = 4, st = 2, fit = 7 })
	local buy = face(slot, { name = "Buy", x = 0, y = 0, w = gw, h = gh, r = 14, b = 4, bg = BG.lime, btn = true, shine = true, dots = true, drop = 4 })
	ui.goalBuy = buy
	ui.goalBuyTitle = txt(buy.body, { name = "Title", s = 27 * g, sh = true, pos = O(0, 4 * g), size = P(1, 0, 0, 32 * g), z = 4, fit = 10 })
	ui.goalBuySub = txt(buy.body, { name = "Sub", s = 15 * g, c = C.cream, pos = O(10, 37 * g), size = P(1, -20, 0, 20 * g), z = 4, fit = 7 })
	buy.f.Visible = false
	buy.body.Activated:Connect(function()
		G.buy()
	end)
	widget("stats", holder)
	ui.strFloat = txt(ui.root, { name = "StrFloat", s = 28, c = C.mint, ax = "L", anchor = Vector2.new(0, 1), pos = P(0, 86, 1, -142), size = O(400, 34), z = 11 })
	ui.strFloat.Visible = false
	ui.strFloatLine = ui.strFloat:FindFirstChildOfClass("UIStroke")
	ui.strFloatScale = new("UIScale", nil, ui.strFloat)
end

function B.luck()
	local f = fr(ui.root, { Name = "Luck", AnchorPoint = Vector2.new(1, 1), Position = P(1, -23, 1, -24), Size = O(150, 124), ZIndex = 10 })
	img(f, "ui/icon/luck", { AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 0), Size = O(99, 99) }, "x", H("c04bd8"))
	ui.luckText = txt(f, { t = "1x Luck", s = 29, pos = P(0, 0, 1, -36), size = P(1, 0, 0, 36), z = 4 })
	hit(f, function()
		if state.mode == "Idle" or state.mode == "Decision" then
			play("click")
			openPanel("Shop")
		end
	end)
	ui.luck = f
	widget("luck", f)
end

function B.action()
	local f = fr(ui.root, { Name = "Action", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, -69), Size = O(655, 139), ZIndex = 20 })
	ui.action = f
	local lift = face(f, {
		name = "Lift", x = 42, y = 0, w = 465, h = 139, btn = true, press = false, shine = true, dots = true,
		hi = 6, hiA = 0.6, lo = 11, loA = 0.57, loC = "a74500", ringA = 0.4, drop = 10, dropC = "0e0a29",
	})
	ui.lift = lift
	img(lift.body, "ui/icon/lift", { Position = O(-57, -30), Size = O(184, 181), Rotation = -9, ZIndex = 5 }, "GO", H("2a6df0"))
	local content = fr(lift.body, { Name = "Content", Position = O(110, 0), Size = P(1, -122, 1, -6), ZIndex = 4 })
	hlist(content, 15)
	ui.verb = txt(content, { name = "Verb", t = "LIFT!", s = 70, c = C.cream, sh = true, auto = true, size = O(0, 90), order = 1, st = 6, ink = H("090814") })
	local kbd = fr(content, { Name = "Key", BackgroundTransparency = 0.21, BackgroundColor3 = H("23182b"), Size = O(57, 53), LayoutOrder = 2 })
	corner(kbd, 6)
	txt(kbd, { t = "E", s = 33, c = H("fff9d6"), st = 0 })
	ui.kbd = kbd
	local auto = face(f, { name = "Auto", x = 535, y = 8.5, w = 120, h = 122, r = 24, bg = BG.red, btn = true, shine = true, dots = true })
	ui.auto = auto
	img(auto.body, "ui/icon/auto", { AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 9), Size = S(0.75, 0.58) }, "A", H("b3001a"))
	ui.autoText = txt(auto.body, { t = "AUTO", s = 29, pos = P(0, 0, 1, -45), size = P(1, 0, 0, 36), z = 4 })
	auto.body.Activated:Connect(function()
		toggleAuto()
	end)
	-- loadout chip: the bait on the chain (permanent: no counter), a crown with Royal Feast
	-- (snapshot.bait.equipped; snapshot.baitShop of a server of before phase 17)
	local chip = new("TextButton", {
		Name = "Bait", Text = "", AutoButtonColor = false, BackgroundColor3 = H("191030"), BackgroundTransparency = 0.25, AnchorPoint = Vector2.new(0.5, 0),
		Position = P(0.5, 0, 1, 13), Size = O(0, 44), AutomaticSize = Enum.AutomaticSize.X, Visible = false,
	}, f)
	corner(chip)
	stroke(chip, 3, INK)
	hlist(chip, 7)
	new("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }, chip)
	ui.chipCrown = txt(chip, { name = "Crown", t = "👑", s = 25, st = 0, auto = true, size = O(0, 44), order = 1 })
	ui.chipText = txt(chip, { name = "Food", s = 24, rich = true, auto = true, size = O(0, 44), order = 2 })
	pressable(chip, new("UIScale", nil, chip))
	chip.Activated:Connect(function()
		if state.mode == "Idle" and state.panel == nil then
			play("click")
			fire("openBait", "bag")
		end
	end)
	ui.chip = chip
	widget("action", f)
	-- AUTO keeps running while the big button is away (a show, a decision): this tile switches it off
	local on = fr(ui.root, { Name = "AutoOn", AnchorPoint = VC, Position = P(1, -84.5, 0.27, 222.5), Size = O(133, 135), ZIndex = 10 })
	local tile = face(on, { name = "Tile", x = 0, y = 0, w = 133, h = 135, bg = BG.lime, btn = true, shine = true, dots = true })
	img(tile.body, "ui/icon/auto", { AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 8), Size = S(0.72, 0.52) }, "A", H("b3001a"))
	txt(tile.body, { t = "AUTO ON", s = 24, pos = P(0, 6, 1, -50), size = P(1, -12, 0, 40), z = 4, fit = 8 })
	tile.body.Activated:Connect(function()
		toggleAuto()
	end)
	widget("autoOn", on)

	local p = fr(ui.root, { Name = "Prompt", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, -224), Size = O(1000, 40), ZIndex = 19 })
	ui.promptLabel = txt(p, { s = 30, c = H("fff562") })
	widget("prompt", p)
end

-- the carrying strip (HUD.setCarrying), in the LIFT button's place: what is carried, where to take it,
-- and Dock now / Release / Tank. Buttons are 84 units tall (122 on a phone: 44 px and more).
function B.carry()
	local bh = state.phone and 122 or 84
	local f = fr(ui.root, { Name = "Carry", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, -69), Size = O(680, bh + 108), ZIndex = 20 })
	local box = fr(f, { Name = "Box", AnchorPoint = Vector2.new(0.5, 1), Position = S(0.5, 1), Size = S(1, 1), BackgroundTransparency = 0.1, BackgroundColor3 = H("11111e") })
	ui.carryFit = new("UIScale", nil, box)
	corner(box, 18)
	stroke(box, 4, H("0c0a13"))
	-- (the first line may wrap: a long name on a narrow phone)
	ui.carryName = txt(box, { name = "Name", s = 27, rich = true, wrap = true, pos = O(16, 6), size = P(1, -32, 0, 56), fit = 8 })
	ui.carryInfo = txt(box, { name = "Info", s = 20, c = C.dim, rich = true, pos = O(16, 62), size = P(1, -32, 0, 26), fit = 7 })
	local row = fr(box, { Name = "Row", Position = O(12, 92), Size = P(1, -24, 0, bh) })
	for i, b in ipairs({ { "Dock now", BG.lime, "decision", "Dock" }, { "Release", BG.red, "decision", "Release" }, { "Tank", BG.sea, "openTank", "replace" } }) do
		local t = face(row, { name = b[1], x = (i - 1) * 221, y = 0, w = 214, h = bh, r = 15, b = 4, bg = b[2], btn = true, shine = true, drop = 5 })
		txt(t.body, { t = b[1], s = 30, sh = true, pos = O(10, 0), size = P(1, -20, 1, -4), z = 4, fit = 8 })
		t.body.Activated:Connect(function()
			G.carryTap(b[3], b[4])
		end)
	end
	widget("carry", f)
end

-- a button of the strip: one report, then a short pause (the Controller answers by changing the HUD)
function G.carryTap(name, arg)
	local now = os.clock()
	if state.carrying and now >= (state.carryAt or 0) then
		state.carryAt = now + 0.6
		play("click")
		fire(name, arg)
	end
end

-- the strip's two lines; the countdown is display only (the server owns the deadline)
function G.carry()
	local c = state.carrying
	if not c or not ui.built then
		return
	end
	local tier = clamp(math.floor(num(c.tier, 1) + 0.5), 1, #TINT)
	local left = state.carryEnd and math.max(0, math.ceil(state.carryEnd - os.clock())) or nil
	local text = col(TINT_HEX[tier], tostring(c.tierName or TIER_NAMES[tier] or "")) .. (c.rate ~= nil and ("  •  " .. col("70ff3b", M.perSec(c.rate))) or "")
		.. (left and ("  •  " .. string.format("%d:%02d", math.floor(left / 60), left % 60) .. " left") or "")
	if text ~= state.carryText then
		state.carryText = text
		ui.carryName.Text = "Carrying " .. col(TINT_HEX[tier], tostring(c.name or "your catch")) .. "  ·  walk it to your aquarium"
		ui.carryInfo.Text = text
	end
end

----------------------------------------------------------------------------------------
-- the slam meter: big and vertical, standing right of centre beside the character. The marker
-- climbs from the bottom to the top and bounces back (Mt.at); the green zone is the top end of the
-- bar. Everything that moves is driven from step() through Mt.live; nothing here reads input.
----------------------------------------------------------------------------------------
function Mt.y(p)
	return Mt.pad + Mt.inner * (1 - clamp(p, 0, 1))
end

-- cool -> hot along the climb (0 .. Mt.from): the bar itself says "power is building"
Mt.stops = { { 0, H("2f6bff") }, { 0.22, H("39e6ff") }, { 0.5, H("ffe14a") }, { 0.74, H("ff8a1f") }, { 1, H("ff3d6e") } }
function Mt.heat(p)
	local t = clamp(p / Mt.from, 0, 1)
	local s = Mt.stops
	for i = 2, #s do
		if t <= s[i][1] then
			return s[i - 1][2]:Lerp(s[i][2], (t - s[i - 1][1]) / (s[i][1] - s[i - 1][1]))
		end
	end
	return s[#s][2]
end

-- the same ramp as a gradient spec (rotation 90: 0 = the top of the bar)
function Mt.ramp()
	local z = 1 - Mt.from
	local function at(t)
		return z + (1 - z) * (1 - t)
	end
	return string.format("6dff3b@0 6dff3b@%.3f ff3d6e@%.3f ff8a1f@%.3f ffe14a@%.3f 39e6ff@%.3f 2f6bff@1", z - 0.002, z, at(0.74), at(0.5), at(0.22))
end

function B.meter()
	local MW, MH, PAD, TRAVEL, ZH = Mt.w, Mt.h, Mt.pad, Mt.inner, Mt.zone
	local m = fr(ui.root, { Name = "Meter", AnchorPoint = VC, Position = P(0.5, 300, 0.45, 0), Size = O(MW, MH), ZIndex = 21 })
	local fit = fr(m, { Name = "Fit", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1, 1) })
	ui.meterFit = new("UIScale", nil, fit)
	local box = fr(fit, { Name = "Box", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1, 1) })
	ui.meterBox = box
	ui.meterPunch = new("UIScale", nil, box)

	-- soft glow behind the bar: it heats up with the climb
	ui.meterGlow = {}
	for i, grow in ipairs({ 56, 30 }) do
		local g = fr(box, { Name = "Glow", AnchorPoint = VC, Position = S(0.5, 0.5), Size = P(1, grow, 1, grow), BackgroundTransparency = 0.9, BackgroundColor3 = H("2f6bff"), ZIndex = 0 })
		corner(g, 34 + grow / 2)
		ui.meterGlow[i] = g
	end
	-- halo round the green zone
	local halo = fr(box, { Name = "Halo", AnchorPoint = VC, Position = P(0.5, 0, 0, PAD + ZH / 2), Size = O(MW + 46, ZH + 46), BackgroundTransparency = 0.88, BackgroundColor3 = H("6dff3b"), ZIndex = 0 })
	corner(halo, 48)
	ui.zoneHalo = halo
	ui.zoneHaloScale = new("UIScale", nil, halo)

	local track = fr(box, { Name = "Track", BackgroundTransparency = 0, BackgroundColor3 = H("0b1030"), Size = S(1, 1), ZIndex = 1 })
	corner(track, 34)
	ui.meterLine = stroke(track, PAD, INK)
	local r = 34 - PAD
	-- the whole ramp in full colour the whole time (the owner did not want it greyed out above the
	-- marker); the fill on top of it only adds the marker's glow
	local ghost = fr(track, { Name = "Ghost", BackgroundTransparency = 0.04, BackgroundColor3 = WHITE, Position = O(PAD, PAD), Size = P(1, -2 * PAD, 1, -2 * PAD), ZIndex = 1 })
	corner(ghost, r)
	grad(ghost, 90, Mt.ramp())
	-- the fill: a window that grows from the bottom with the marker; inside it the full-height ramp
	local fill = fr(track, { Name = "Fill", AnchorPoint = Vector2.new(0, 1), Position = P(0, PAD, 1, -PAD), Size = P(1, -2 * PAD, 0, 0), ClipsDescendants = true, ZIndex = 2 })
	local ramp = fr(fill, { Name = "Ramp", AnchorPoint = Vector2.new(0, 1), Position = S(0, 1), Size = P(1, 0, 0, TRAVEL), BackgroundTransparency = 0, BackgroundColor3 = WHITE })
	corner(ramp, r)
	ui.meterFill = fill
	ui.meterRamp = grad(ramp, 90, Mt.ramp())
	-- the green zone: the very end (top) of the bar
	local zclip = fr(track, { Name = "Zone", Position = O(PAD, PAD), Size = P(1, -2 * PAD, 0, ZH), ClipsDescendants = true, ZIndex = 3 })
	local zone = fr(zclip, { Name = "Green", Size = P(1, 0, 0, TRAVEL), BackgroundTransparency = 0, BackgroundColor3 = WHITE })
	corner(zone, r)
	grad(zone, 90, string.format("e4ffa6@0 7dff45@%.3f 22c90c@%.3f 22c90c@1", (ZH * 0.3) / TRAVEL, ZH / TRAVEL))
	local zflash = fr(zclip, { Name = "Flash", Size = P(1, 0, 0, TRAVEL), BackgroundTransparency = 1, BackgroundColor3 = WHITE, ZIndex = 2 })
	corner(zflash, r)
	ui.zoneFlash = zflash
	txt(zclip, { name = "Word", t = "PERFECT", s = 16, c = H("f4ffe6"), st = 3, ink = H("0c4a12"), z = 3 })
	fr(track, { Name = "Edge", BackgroundTransparency = 0.1, BackgroundColor3 = WHITE, Position = O(PAD, PAD + ZH - 2), Size = P(1, -2 * PAD, 0, 4), ZIndex = 4 })
	-- tick marks every 10%
	for i = 1, 9 do
		local y = Mt.y(i / 10)
		if y > PAD + ZH + 6 then
			for side = 0, 1 do
				fr(track, { Name = "Tick", AnchorPoint = Vector2.new(side, 0.5), Position = P(side, side == 0 and PAD or -PAD, 0, y), Size = O(i == 5 and 26 or 15, 3), BackgroundTransparency = 0.45, BackgroundColor3 = WHITE, ZIndex = 4 })
			end
		end
	end
	-- glass highlight
	corner(fr(track, { Name = "Gloss", BackgroundTransparency = 0.8, BackgroundColor3 = WHITE, Position = O(PAD + 9, PAD + 24), Size = O(11, TRAVEL - 48), ZIndex = 4 }))
	-- overlays: the white flash (Perfect) and the dim (Good)
	ui.meterWhite = fr(track, { Name = "White", BackgroundTransparency = 1, BackgroundColor3 = WHITE, Size = S(1, 1), ZIndex = 6 })
	corner(ui.meterWhite, 34)
	ui.meterDim = fr(track, { Name = "Dim", BackgroundTransparency = 1, BackgroundColor3 = H("05060f"), Size = S(1, 1), ZIndex = 6 })
	corner(ui.meterDim, 34)

	-- the marker and its glowing trail
	ui.trail = {}
	for i = 1, 8 do
		local t = fr(box, { Name = "Trail", AnchorPoint = VC, Position = P(0.5, 0, 0, Mt.y(0)), Size = O(MW - 2 * PAD - 4 - i * 7, 17 - i), BackgroundTransparency = 0.25 + i * 0.085, BackgroundColor3 = WHITE, ZIndex = 5 })
		corner(t)
		ui.trail[i] = t
	end
	local mk = fr(box, { Name = "Marker", AnchorPoint = VC, Position = P(0.5, 0, 0, Mt.y(0)), Size = O(MW + 48, 28), ZIndex = 7 })
	ui.marker = mk
	ui.markerScale = new("UIScale", nil, mk)
	ui.markerGlow = fr(mk, { Name = "Glow", AnchorPoint = VC, Position = S(0.5, 0.5), Size = P(1, 26, 1, 26), BackgroundTransparency = 0.72, BackgroundColor3 = WHITE })
	corner(ui.markerGlow)
	for side = 0, 1 do
		local d = fr(mk, { Name = "Tip", AnchorPoint = VC, Position = P(side, side == 0 and -2 or 2, 0.5, 0), Size = O(24, 24), Rotation = 45, BackgroundTransparency = 0, BackgroundColor3 = WHITE, ZIndex = 1 })
		stroke(d, 5, INK)
	end
	local bar = fr(mk, { Name = "Bar", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Size = S(1, 1), ZIndex = 2 })
	corner(bar)
	stroke(bar, 5, INK)
	ui.markerBar = bar

	-- the Perfect burst: an expanding ring and sparks from the green zone
	local ring = fr(box, { Name = "Ring", AnchorPoint = VC, Position = P(0.5, 0, 0, PAD + ZH / 2), Size = O(MW + 10, ZH + 10), Visible = false, ZIndex = 8 })
	corner(ring, 40)
	ui.ringLine = stroke(ring, 9, H("c9ffb0"))
	ui.ring = ring
	ui.ringScale = new("UIScale", nil, ring)
	ui.sparks = {}
	for i = 1, 14 do
		ui.sparks[i] = fr(box, {
			Name = "Spark", AnchorPoint = VC, Position = P(0.5, 0, 0, PAD + ZH / 2), Size = O(18, 18), Rotation = 45, BackgroundTransparency = 0,
			BackgroundColor3 = (i % 3 == 0) and WHITE or ((i % 3 == 1) and C.gold or C.mint), Visible = false, ZIndex = 8,
		})
	end

	-- the stamp ("PERFECT!" / "GOOD") and the prompt under the bar
	ui.stampHome = P(0.5, 0, 0.4, 0)
	ui.meterStamp = txt(fit, { name = "Stamp", t = "PERFECT!", s = 88, c = C.gold, sh = true, anchor = VC, pos = ui.stampHome, size = O(760, 104), z = 9, st = 8 })
	local so = outer(ui.meterStamp)
	so.Rotation = -7
	so.Visible = false
	ui.meterStampScale = new("UIScale", nil, so)
	ui.meterSub = txt(fit, { name = "Sub", s = 36, c = C.mint, anchor = VC, pos = ui.stampHome + O(8, 78), size = O(760, 46), z = 9, st = 5 })
	ui.meterSub.Rotation = -7
	ui.meterSub.Visible = false
	ui.meterCap = txt(fit, { name = "Caption", t = "CLICK in the green!", s = 32, anchor = Vector2.new(0.5, 0), pos = P(0.5, 0, 1, 18), size = O(700, 44), z = 9 })
	ui.meterCapScale = new("UIScale", nil, ui.meterCap)
	widget("meter", m)
end

-- how the player stops the meter, in a word: "CLICK" (mouse), "TAP" (touch), "Press R2" (gamepad)
function Mt.word(short)
	local last = nil
	pcall(function()
		last = UIS:GetLastInputType()
	end)
	if last == Enum.UserInputType.Gamepad1 then
		return short and "R2" or "Press R2"
	elseif state.touch or last == Enum.UserInputType.Touch then
		return "TAP"
	end
	return "CLICK"
end

-- the meter's tweens are tracked so that a new lift can cancel what is left of the last feedback
function Mt.tween(obj, seconds, props, style, direction)
	local tw = tween(obj, seconds, props, style, direction)
	if tw then
		Mt.tweens[#Mt.tweens + 1] = tw
	end
	return tw
end

-- fade a stamp in (label, shadow twin, outlines): the reduced-motion version of the slam
function Mt.fade(l, seconds)
	for _, o in ipairs({ l, SH[l] }) do
		o.TextTransparency = 1
		Mt.tween(o, seconds, { TextTransparency = 0 })
		local line = o:FindFirstChildOfClass("UIStroke")
		if line then
			line.Transparency = 1
			Mt.tween(line, seconds, { Transparency = 0 })
		end
	end
end

-- put the marker at p (0..1); ms = the running clock (draws the trail), nil = frozen
function Mt.set(p, ms)
	p = clamp(p, 0, 1)
	ui.marker.Position = P(0.5, 0, 0, Mt.y(p))
	ui.meterFill.Size = P(1, -2 * Mt.pad, 0, Mt.inner * p)
	for i, t in ipairs(ui.trail) do
		if ms then
			t.Position = P(0.5, 0, 0, Mt.y(Mt.at(ms - i * 20)))
			t.Visible = true
		else
			t.Visible = false
		end
	end
end

-- a clean meter for a new lift
function Mt.reset()
	for _, tw in ipairs(Mt.tweens) do
		tw:Cancel()
	end
	Mt.tweens = {}
	state.meterInBand = false
	state.meterP, state.meterDir, state.meterBounceAt, state.stampShakeUntil = 0, 1, -10, 0
	ui.meterRamp.Color = cseq(Mt.ramp())
	ui.meterLine.Color = INK
	ui.meterWhite.BackgroundTransparency = 1
	ui.meterDim.BackgroundTransparency = 1
	ui.zoneFlash.BackgroundTransparency = 1
	ui.zoneHalo.BackgroundTransparency = 0.88
	ui.zoneHaloScale.Scale = 1
	ui.markerBar.BackgroundColor3 = WHITE
	ui.markerScale.Scale = 1
	ui.meterPunch.Scale = 1
	ui.meterBox.Position = S(0.5, 0.5)
	ui.ring.Visible = false
	for _, s in ipairs(ui.sparks) do
		s.Visible = false
	end
	local so = outer(ui.meterStamp)
	so.Visible = false
	so.Position = ui.stampHome
	so.Rotation = -7
	ui.meterStampScale.Scale = 1
	ui.meterSub.Visible = false
	ui.meterCap.Visible = true
	ui.meterCap.TextColor3 = WHITE
	ui.meterCap.Text = Mt.word() .. " in the green!"
	ui.meterCapScale.Scale = 1
end

-- one frame of the running meter
function Mt.live(now)
	local ms = math.max(0, (now - state.meterStart) * 1000)
	local p = Mt.at(ms)
	Mt.set(p, ms)
	local calm = HUD.reducedMotion
	local inside = p >= Mt.from
	local prox = clamp((p - 0.4) / math.max(0.05, Mt.from - 0.4), 0, 1)
	local pulse = 0.5 + 0.5 * math.sin(now * (7 + 9 * prox))
	-- a change of direction = the marker bounced off an end: a soft squash
	local dir = (p > state.meterP and 1) or (p < state.meterP and -1) or state.meterDir
	if dir ~= state.meterDir and ms > 40 then
		state.meterBounceAt = now
	end
	state.meterDir = dir
	state.meterP = p
	local bounce = calm and 0 or clamp(1 - (now - state.meterBounceAt) / 0.2, 0, 1)
	bounce = bounce * bounce
	-- the green zone breathes, brightens as the marker comes near and flares while it is inside
	ui.zoneFlash.BackgroundTransparency = inside and (0.36 + 0.2 * pulse) or (1 - (0.06 + 0.34 * prox) * (0.45 + 0.55 * pulse))
	ui.zoneHalo.BackgroundTransparency = inside and (0.3 + 0.15 * pulse) or (0.9 - 0.4 * prox * (0.4 + 0.6 * pulse))
	ui.zoneHaloScale.Scale = inside and (1.12 + 0.06 * pulse) or (1 + 0.07 * prox * pulse)
	-- the bar heats up with the climb
	local heat = inside and H("6dff3b") or Mt.heat(p)
	for i, g in ipairs(ui.meterGlow) do
		g.BackgroundColor3 = heat
		g.BackgroundTransparency = (i == 1 and 0.93 or 0.86) - (i == 1 and 0.16 or 0.26) * p
	end
	local ghostColor = WHITE:Lerp(heat, 0.4)
	for _, t in ipairs(ui.trail) do
		t.BackgroundColor3 = ghostColor
	end
	ui.markerBar.BackgroundColor3 = inside and H("d6ffbf") or WHITE
	ui.markerGlow.BackgroundColor3 = heat
	ui.markerGlow.BackgroundTransparency = 0.72 - 0.3 * p
	ui.markerScale.Scale = 1 + 0.1 * p + (inside and 0.08 or 0) + 0.3 * bounce
	ui.meterPunch.Scale = 1 + 0.03 * bounce
	if calm then
		ui.meterBox.Position = S(0.5, 0.5)
	else
		local amp = inside and 2.6 or prox * prox * 1.4
		ui.meterBox.Position = P(0.5, math.sin(now * 71) * amp, 0.5, math.cos(now * 59) * amp)
	end
	if inside ~= state.meterInBand then
		state.meterInBand = inside
		ui.meterCap.TextColor3 = inside and C.mint or WHITE
		if inside then
			play("tick", { pitch = 1.5, volume = 0.8 })
			pop(ui.meterCapScale, 1.18, 0.2)
		end
	end
end

-- top centre: the catch card (the creature's name, rarity, size / mutation tags and income during the
-- reveal). The zone header that used to sit here while idle is gone for good (owner): this space
-- stays empty outside the dive / reveal.
function B.headline()
	local f = fr(ui.root, { Name = "Headline", AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 19), Size = O(1300, 170), ZIndex = 30 })
	hlist(f, 15, nil, Enum.VerticalAlignment.Top)
	local column = fr(f, { Name = "Text", AutomaticSize = Enum.AutomaticSize.X, Size = O(0, 170), LayoutOrder = 2 })
	vlist(column, 3)
	ui.title = txt(column, { name = "Title", s = 51, sh = true, auto = true, size = O(0, 62), order = 1 })
	ui.titleScale = new("UIScale", nil, outer(ui.title))
	ui.tag = txt(column, { name = "Tag", s = K.tag, rich = true, auto = true, size = O(0, K.tag + 6), order = 2 })
	ui.cardTags = fr(column, { Name = "Tags", AutomaticSize = Enum.AutomaticSize.X, Size = O(0, K.tag + 12), LayoutOrder = 3, Visible = false })
	hlist(ui.cardTags, 18)
	ui.info = txt(column, { name = "Info", s = K.tag, rich = true, auto = true, size = O(0, K.tag + 6), order = 4, c = C.gold })
	ui.cardBait = txt(column, { name = "Bait", s = K.tag - 5, c = C.sky, auto = true, size = O(0, K.tag), order = 5 })
	ui.cardBait.Visible = false
	-- the NEW! badge sits right of the name; an equal spacer on the left keeps the name centred
	ui.badgeSpacer = fr(f, { Name = "Spacer", Size = O(112, 60), LayoutOrder = 1, Visible = false })
	ui.badgeSlot = fr(f, { Name = "NewSlot", Size = O(112, 60), LayoutOrder = 3, Visible = false })
	local badge = face(ui.badgeSlot, { name = "New", w = 100, h = 46, r = 12, b = 4, bg = BG.lime, pos = P(0.5, 0, 0, 34), drop = 4, z = 6 })
	badge.f.Rotation = 9
	txt(badge.body, { t = "NEW!", s = 24, z = 4 })
	ui.badge = badge
	widget("headline", f)
end

function B.dive()
	local f = fr(ui.root, { Name = "Dive", AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 19), Size = O(560, 170), ZIndex = 30 })
	-- (owner) no oval behind the multiplier and none behind "zone • depth": bare text with dark
	-- outlines, readable on any scenery. The number has a moving shine, and it pops and shakes while it climbs
	local pill = fr(f, { Name = "Pill", AnchorPoint = VC, Position = P(0.5, 0, 0, 48), Size = O(310, 96) })
	ui.pillScale = new("UIScale", nil, pill)
	ui.luckNum = txt(pill, { name = "Luck", t = "1.00X", s = 64, anchor = VC, pos = P(0.5, 0, 0, 35), size = P(1, 0, 0, 64), z = 4, st = 5, ink = Color3.new(0, 0, 0) })
	ui.luckHome = ui.luckNum.Position
	ui.luckNumScale = new("UIScale", nil, ui.luckNum)
	ui.luckShine = new("UIGradient", { Rotation = 18 }, ui.luckNum)
	luckPaint(WHITE)
	txt(pill, { t = "LUCK", s = 24, c = C.gold, pos = P(0, 0, 1, -29), size = P(1, 0, 0, 28), z = 4, st = 3.5, ink = Color3.new(0, 0, 0) })
	local rib = fr(f, { Name = "Ribbon", AnchorPoint = VC, Position = P(0.5, 0, 0, 132), Size = O(560, 46) })
	ui.ribbonScale = new("UIScale", nil, rib)
	ui.ribbonText = txt(rib, { s = 28, rich = true, st = 3.5, ink = Color3.new(0, 0, 0) })
	ui.stamp = txt(f, { name = "Stamp", s = 34, c = C.mint, anchor = VC, pos = P(0.5, 290, 0, 44), size = O(320, 44) })
	ui.stamp.Rotation = -8
	ui.stamp.Visible = false
	ui.stampScale = new("UIScale", nil, ui.stamp)
	widget("dive", f)
	local c = fr(ui.root, { Name = "Callout", AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 196), Size = O(1000, 80), ZIndex = 30 })
	ui.calloutTitle = txt(c, { s = 34, c = H("ff9f5a"), size = P(1, 0, 0, 40) })
	ui.calloutBody = txt(c, { s = 24, pos = O(0, 42), size = P(1, 0, 0, 30) })
	widget("callout", c)
end

function B.odds()
	local f = fr(ui.root, { Name = "Odds", AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 19), Size = O(1000, 200), ZIndex = 30 })
	local rays = fr(f, { Name = "Rays", AnchorPoint = VC, Position = P(0.5, 0, 0, 46), Size = O(10, 10), Visible = false, ZIndex = 1 })
	ui.raysScale = new("UIScale", nil, rays)
	for i = 1, 10 do
		local r = fr(rays, { AnchorPoint = VC, Position = S(0.5, 0.5), Size = O(560, 13), Rotation = (i - 1) * 18, BackgroundTransparency = 0.15, BackgroundColor3 = WHITE })
		new("UIGradient", { Transparency = nseq({ 0, 1, 0.5, 0, 1, 1 }) }, r)
		ui.rayList[i] = r
	end
	ui.rays = rays
	ui.lucky = txt(f, { name = "Lucky", s = 40, anchor = VC, pos = P(0.5, 0, 0, 26), size = O(900, 52), z = 3 })
	ui.lucky.Visible = false
	ui.luckyLine = ui.lucky:FindFirstChildOfClass("UIStroke")
	ui.luckyScale = new("UIScale", nil, ui.lucky)
	ui.oddsNum = txt(f, { name = "Num", t = "1 in 1", s = 66, anchor = VC, pos = P(0.5, 0, 0, 46), size = O(900, 76), z = 3 })
	ui.oddsNumScale = new("UIScale", nil, ui.oddsNum)
	widget("odds", f)
end

function B.letters()
	local f = fr(ui.root, { Name = "Letters", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, -92), Size = O(1300, 76), ZIndex = 30 })
	hlist(f, 0)
	ui.letters = f
	widget("letters", f)
end

function B.toast()
	local f = fr(ui.root, { Name = "Toast", AnchorPoint = VC, Position = P(0.5, 0, 0.67, 0), Size = O(1500, 50), ZIndex = 80 })
	ui.toastLabel = txt(f, { s = 35, c = C.toast })
	widget("toast", f)
end

local function refreshToggles()
	if not ui.built then
		return
	end
	ui.quickBtn.BackgroundColor3 = state.quick and H("2fae3c") or H("0a1731")
	ui.motionGlyph.Text = HUD.reducedMotion and ">" or "II"
	ui.motionBtn.BackgroundColor3 = HUD.reducedMotion and H("b3541a") or H("0a1731")
end

function B.topRight()
	local f = fr(ui.root, { Name = "TopRight", AnchorPoint = Vector2.new(1, 0), Position = P(1, -16, 0, 70), Size = O(K.motion * 2 + 13, K.motion), ZIndex = 30 })
	hlist(f, 13, Enum.HorizontalAlignment.Right)
	local function round(order, glyph, name)
		local b = new("TextButton", { Name = name, Text = "", AutoButtonColor = false, BackgroundColor3 = H("0a1731"), BackgroundTransparency = 0.21, Size = O(K.motion, K.motion), LayoutOrder = order }, f)
		corner(b)
		stroke(b, 3, H("08182b"))
		local l = txt(b, { t = glyph, s = math.floor(K.motion * 0.42), st = 0 })
		pressable(b, new("UIScale", nil, b))
		return b, l
	end
	ui.quickBtn = round(1, ">>", "Quick")
	ui.quickBtn.Visible = false
	ui.quickBtn.Activated:Connect(function()
		state.quick = not state.quick
		refreshToggles()
		play("click")
		HUD.toast(state.quick and "Quick Lift ON" or "Quick Lift OFF")
		fire("setQuick", state.quick)
	end)
	ui.motionBtn, ui.motionGlyph = round(2, "II", "Motion")
	ui.motionBtn.Activated:Connect(function()
		HUD.reducedMotion = not HUD.reducedMotion
		refreshToggles()
		play("click")
		HUD.toast(HUD.reducedMotion and "Reduced motion ON" or "Reduced motion OFF")
		fire("setReducedMotion", HUD.reducedMotion)
	end)
	widget("topRight", f)
end

-- Studio dev strip, collapsed behind a small "DEV" chip
function B.dev()
	local f = fr(ui.root, { Name = "Dev", Position = O(18, 70), Size = O(420, 200), ZIndex = 100 })
	local chip = new("TextButton", { Name = "Toggle", Text = "DEV", FontFace = FONT2, TextSize = 16, TextColor3 = WHITE, AutoButtonColor = false, BackgroundColor3 = H("0a1731"), BackgroundTransparency = 0.25, Size = O(58, 28) }, f)
	corner(chip, 8)
	local panel = fr(f, { Name = "Panel", Position = O(0, 34), Size = O(420, 112), BackgroundTransparency = 0.3, BackgroundColor3 = H("0a0f24"), Visible = state.devOpen })
	corner(panel, 10)
	new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingTop = UDim.new(0, 6) }, panel)
	new("UIGridLayout", { CellSize = O(98, 30), CellPadding = O(4, 4), SortOrder = Enum.SortOrder.LayoutOrder }, panel)
	chip.Activated:Connect(function()
		state.devOpen = not state.devOpen
		panel.Visible = state.devOpen
		play("click")
	end)
	local function devButton(text, order, color, fn)
		local b = new("TextButton", { Name = text, Text = text, FontFace = FONT2, TextSize = 14, TextColor3 = color or WHITE, BackgroundColor3 = H("24306b"), BorderSizePixel = 0, LayoutOrder = order }, panel)
		corner(b, 6)
		b.Activated:Connect(function()
			play("click")
			fn()
		end)
		return b
	end
	ui.devSpecies = {}
	for i = 1, 9 do -- (phase 20) 7..9 = the expansion's three, shown only while it is on
		ui.devSpecies[i] = devButton("-", i > 6 and i + 6 or i, C.sky, function() -- (phase 17: a species has no rarity colour)
			local rec = state.devList and state.devList[i]
			if rec then
				-- (phase 17) the forced catch's rarity rides as the Preview remote's third argument
				-- ({ tier = name }); "roll" sends none and the server rolls it
				local tierName = TIER_NAMES[state.devTier or 0]
				HUD.toast("Next catch: " .. (tierName and (tierName .. " ") or "") .. tostring(rec.name))
				fire("preview", "species", rec.id, tierName and { tier = tierName } or nil)
			end
		end)
	end
	local rb
	rb = devButton("Rarity", 12, TINT[state.devTier or 0], function()
		state.devTier = ((state.devTier or 0) + 1) % (#TIER_NAMES + 1)
		rb.Text = "Rarity: " .. (TIER_NAMES[state.devTier] or "roll")
		rb.TextColor3 = TINT[state.devTier] or WHITE
	end)
	rb.Text = "Rarity: " .. (TIER_NAMES[state.devTier or 0] or "roll")
	devButton("+STR", 7, C.mint, function()
		-- to the next slam bar look (after the last one: +1000)
		local _, _, nextAt = G.slam()
		fire("preview", "strength", nextAt or num((state.snapshot or {}).strength, 0) + 1000)
	end)
	devButton("Reset", 8, H("ffb446"), function()
		fire("preview", "reset")
	end)
	devButton("Auto tap", 9, nil, function()
		fire("preview", "autoTap", true)
	end)
	devButton("Auto perfect", 10, nil, function()
		fire("preview", "autoPerfect", true)
	end)
	devButton("+$10K", 11, C.cash, function()
		-- the big-cash server takes a digit string; an older server only knows numbers
		local want = M.add(coinsNow(), M.get(10000))
		fire("preview", "coins", type((state.snapshot or {}).coins) == "number" and tonumber(want) or want)
	end)
	state.devZone = nil
	widget("dev", f)
end

refreshDev = function()
	if not ui.built then
		return
	end
	local snap = state.snapshot or {}
	local zoneId = (type(snap.zone) == "table" and snap.zone.id) or (ZONES[1] and ZONES[1].id) or "Shallows"
	local list = zoneCreatures(zoneId)
	if zoneId .. #list == state.devZone then
		return
	end
	state.devZone = zoneId .. #list
	state.devList = list
	ui.devSpecies[1].Parent.Size = O(420, #list > 6 and 146 or 112)
	for i, b in ipairs(ui.devSpecies) do
		local rec = state.devList[i]
		if rec then
			local words = string.split(tostring(rec.name), " ")
			b.Text = words[#words]
			b.Visible = true
		else
			b.Visible = false
		end
	end
end

----------------------------------------------------------------------------------------
-- snapshot readers (new phase 3 fields with fallbacks to the older ones)
----------------------------------------------------------------------------------------
local build, sizePanel

-- "lift" or "none": the old "train" context and an open gym screen (while Idle) show no big button
local function context()
	local c = state.context or "lift"
	return (c == "train" or (state.gymOpen and state.mode == "Idle")) and "none" or c
end

-- "At the bar": a lift is enabled or the station's prompt is set (polled). Off only after 0.3 s without.
function G.bar()
	if state.liftEnabled or state.prompt ~= nil then
		state.barGen = (state.barGen or 0) + 1
		if not state.barOn then
			state.barOn = true
			applyMode()
		end
	elseif state.barOn and not state.barWait then
		state.barWait = true
		local gen = state.barGen
		task.delay(0.3, function()
			state.barWait = false
			if state.barGen == gen and state.barOn and not (state.liftEnabled or state.prompt ~= nil) then
				state.barOn = false
				applyMode()
			end
		end)
	end
end

-- do LIFT, AUTO, the bait chip, the prompt and the luck pearl show?
function G.atBar()
	local mode = state.mode
	return (mode == "Charging" or (mode == "Idle" and state.barOn)) and context() ~= "none" and not state.carrying
end

-- snapshot.gym: the shown level and its XP, the BOUGHT pull-up bar, the next bar and its cash price
-- (an older snapshot: what it has, no XP figures, no price).
-- -> { level, xp, needed, id, name, str, exp, last, next = { id, name, price, str, exp } }
function G.gym()
	local snap = state.snapshot or {}
	local has = type(snap.gym) == "table"
	local g = has and snap.gym or {}
	local st = type(snap.station) == "table" and snap.station or {}
	local lv = type(snap.level) == "table" and snap.level or {}
	local id = math.max(1, math.floor(num(g.barId, num(st.level or st.tier, num(lv.index, 1)))))
	local out = {
		level = math.max(1, math.floor(num(g.level, num(lv.index, 1)))), xp = num(g.xp, nil), needed = num(g.needed, nil),
		id = id, name = tostring(g.barName or st.name or (M.bars[id] or {}).name or (LEVELS[id] or {}).pull or "Pull-up bar"),
		str = math.max(1, num(g.strengthGain, num(st.gain, num(snap.xpPerRep, 1)))), exp = num(g.xpGain, nil),
		last = has and type(g.next) ~= "table",
	}
	local nx = has and g.next or snap.nextStation
	if type(nx) == "table" then
		local nid = math.floor(num(nx.id, num(nx.level or nx.tier, id + 1)))
		out.next = {
			id = nid, name = tostring(nx.name or (LEVELS[nid] or {}).pull or "Next bar"), price = M.norm(nx.price),
			str = has and num(nx.strength, nil) or nil, exp = has and num(nx.xp, nil) or nil,
		}
	end
	return out
end

-- the slam bar: a look that follows Strength (snapshot.slam, else the old level table).
-- -> tier, name, Strength of the next look (nil after the last one)
function G.slam()
	local snap = state.snapshot or {}
	local sl = (type(snap.slam) == "table" and snap.slam) or (type(snap.level) == "table" and snap.level) or {}
	local tier = math.max(1, math.floor(num(sl.tier or sl.index, 1)))
	return tier, tostring(sl.name or (LEVELS[tier] or {}).slam or "Slam bar"), num(sl.nextAt, nil)
end

-- a food's name (snapshot.baitShop.items), else its id in words
function G.food(id)
	local bs = (state.snapshot or {}).baitShop
	for _, it in ipairs(type(bs) == "table" and type(bs.items) == "table" and bs.items or {}) do
		if type(it) == "table" and it.id == id then
			return tostring(it.name or id)
		end
	end
	return (string.gsub(string.gsub(tostring(id), "_", " "), "%f[%a]%a", string.upper))
end

-- the catch card's bait line: "Using Bread Bite". Result.baitId is the bait whose bonus this lift
-- really got (phase 17: a manual baited slam only; an AUTO lift and a 100x slam keep the bait on the
-- chain, Result.lureId, without its bonus and get no line). A bait is permanent: no counter.
function G.used(r)
	if type(r.baitId) ~= "string" or r.baitId == "" or r.boosted == true then
		return nil
	end
	return "Using " .. G.food(r.baitId)
end

-- the loadout the chip shows -> known (the server sent a bait state), equipped id | nil, feast on.
-- (phase 17) snapshot.bait = { version = 2, equipped = id | nil, owned = { [id] = true }, feast = bool };
-- a server of before phase 17 sends snapshot.baitShop = { equipped, portions, feast = { on, owned } }.
function G.bait()
	local snap = state.snapshot or {}
	local b = type(snap.bait) == "table" and snap.bait or nil
	local bs = type(snap.baitShop) == "table" and snap.baitShop or nil
	local fe = (bs and type(bs.feast) == "table") and bs.feast or nil
	if b and (b.version ~= nil or type(b.owned) == "table") then
		local feast = b.feast == true
		if fe then
			feast = feast and fe.owned ~= false -- the pass must be owned for the crown, when the server says
		end
		return true, (type(b.equipped) == "string" and b.equipped ~= "") and b.equipped or nil, feast
	end
	if bs then
		return true, (type(bs.equipped) == "string" and bs.equipped ~= "") and bs.equipped or nil, fe ~= nil and fe.on == true and fe.owned == true
	end
	return false, nil, false
end

-- fished zone index, number of unlocked zones (0 = the server does not say), zone record
local function zoneState()
	local snap = state.snapshot or {}
	local z = type(snap.zone) == "table" and snap.zone or {}
	local idx = num(z.index, nil) or ZONE_AT[z.id or ""] or ZONE_AT[z.name or ""]
	if idx == nil then
		idx = 1
		local depth = num(snap.depth, 0)
		for i, zn in ipairs(ZONES) do
			if depth >= zn.depth then
				idx = i
			end
		end
	end
	return idx, num(snap.zonesUnlocked, 0), ZONES[idx] or z
end

local function slotList()
	local snap = state.snapshot or {}
	return type(snap.slots) == "table" and snap.slots or {}, num(snap.capacity, T.slots or 8)
end

-- goal card: the static part, on every snapshot
function G.refreshGoal()
	if not ui.built then
		return
	end
	local goal = G.goal(state.snapshot)
	state.goal = goal
	local on = goal ~= nil
	if ui.goalSlot.Visible ~= on or state.goalOn ~= on then
		ui.goalSlot.Visible = on
		state.goalOn = on
		layout() -- portrait: the button row sits above the stats block, which just changed height
	end
	if not goal then
		return
	end
	setT(ui.goalTitle, goal.title)
	setT(ui.goalPrice, M.short(goal.price))
	setT(ui.goalBuyTitle, goal.buy)
	setT(ui.goalBuySub, goal.name .. "  •  " .. M.short(goal.price))
	G.tickGoal(coinsNow())
end

-- goal card: the live part (ten times a second, with the live balance). Affordability is an exact
-- comparison; the bar and the time are display-only estimates.
function G.tickGoal(balance)
	local goal = state.goal
	if not goal or not ui.built then
		return
	end
	local afford = M.cmp(balance, goal.price) >= 0
	local canBuy = goal.canBuy or (goal.ready and afford)
	ui.goalBuy.f.Visible = canBuy
	ui.goalCard.f.Visible = not canBuy
	if canBuy then
		return
	end
	local pr = afford and 1 or clamp(M.approx(balance) / math.max(1, M.approx(goal.price)), 0, 1)
	ui.goalFill.Size = P(pr, -5 * pr, 1, -5)
	if goal.need then
		setT(ui.goalTime, "") -- (the line says what is missing)
	elseif afford then
		setT(ui.goalTime, "cash ready")
	else
		local sec = M.secondsTo(balance, state.rate, goal.price)
		setT(ui.goalTime, sec and ("in " .. M.time(sec)) or "no income yet")
	end
	setT(ui.goalNeed, goal.need or (afford and "" or (M.short(balance) .. " of " .. M.short(goal.price))))
	ui.goalNeed.TextColor3 = goal.need and C.str or C.dim
end

-- the BUY button of the goal card: one request, the server decides
function G.buy()
	local goal = state.goal
	local now = os.clock()
	if not goal or now < (state.goalBuyAt or 0) then
		return
	end
	if state.mode ~= "Idle" or state.panel ~= nil then
		play("deny")
		if state.mode == "Decision" then
			HUD.toast("Choose what to do with your catch first")
		end
		return
	end
	state.goalBuyAt = now + 1.2
	play("click")
	fire("shop", goal.action)
end

----------------------------------------------------------------------------------------
-- big button look, AUTO, headline
----------------------------------------------------------------------------------------
refreshAction = function(force)
	if not ui.built then
		return
	end
	local held = state.holdInput ~= nil
	local look = (state.mode == "Charging" and "pressed") or (state.liftEnabled and "on" or "off")
	local autoOn = state.autoLift
	local sig = look .. (look == "pressed" and Mt.word(true) or "") .. (autoOn and "A" or "a") .. (held and "H" or "h")
	if sig == state.holdLook and not force then
		return
	end
	state.holdLook = sig
	local verb = ui.verb
	-- while the meter runs the button says how to stop it (a click / tap anywhere, the button included)
	setT(verb, look == "pressed" and (Mt.word(true) .. "!") or "LIFT!")
	ui.lift.grad.Color = cseq(look == "off" and BG.grey or BG.gold)
	verb.TextColor3 = look == "off" and H("e6e9f5") or C.cream
	local target = (held or look == "pressed") and 0.935 or (look == "off" and 0.97 or 1)
	if HUD.reducedMotion then
		ui.lift.sc.Scale = target
	else
		tween(ui.lift.sc, 0.2, { Scale = target }, target >= 1 and BACK or QUAD, OUT)
	end
	ui.autoText.Text = autoOn and "ON" or "AUTO"
	ui.auto.grad.Color = cseq(autoOn and BG.lime or BG.red)
	-- the E chip only says how to START a lift; it is never shown as the way to stop the meter
	ui.kbd.Visible = UIS.KeyboardEnabled and not state.touch and look ~= "pressed"
end

toggleAuto = function()
	-- (OFF works in every mode: the AUTO ON tile)
	if not state.autoLift and state.mode ~= "Idle" and state.mode ~= "Charging" then
		return
	end
	play("click")
	state.autoLift = not state.autoLift
	state.autoAt = os.clock() + 0.25
	fire("setAuto", state.autoLift)
	refreshAction(true)
	applyMode()
end

-- top-centre catch card: name, "Rarity • Zone", the size / mutation tags, the creature's own income
-- (there is no zone header any more: without a card the widget is hidden)
local function fillHeadline()
	local card = state.card
	if not card then
		return
	end
	local title = card.name
	local info = "+" .. M.short(card.rate) .. "/s"
	if card.oddsText then
		info = info .. col("ffffff", "  •  " .. card.oddsText)
	elseif card.oneIn then
		info = info .. col("ffffff", "  •  1 in " .. commas(card.oneIn))
	end
	if card.perfect then
		info = info .. col("70ff3b", "  •  Perfect!")
	end
	local size = (#title > 24 and 38) or (#title > 18 and 45) or 51
	if (state.rootW or 1778) < 1000 then
		size = math.floor(size * 0.84) -- portrait: leave room for the NEW! badge
	end
	ui.title.TextSize = size
	outer(ui.title).TextSize = size
	setT(ui.title, title)
	setT(ui.tag, col(TINT_HEX[card.tier] or "ffffff", card.tierName) .. "  •  " .. card.zone)
	Tag.set(ui.cardTags, card.size, card.mutation, K.tag + 4)
	setT(ui.info, info)
	setT(ui.cardBait, card.bait or "")
	ui.cardBait.Visible = card.bait ~= nil
	ui.badgeSlot.Visible = card.isNew
	ui.badgeSpacer.Visible = card.isNew
end

refreshTop = function()
	if not ui.built then
		return
	end
	local mode = state.mode
	local free = (mode == "Idle" or mode == "Charging") and not isOn("decision") and state.card == nil
	show(W.prompt, free and G.atBar() and ui.promptLabel.Text ~= "" and not isOn("meter"))
	show(W.carry, state.carrying ~= nil and (mode == "Idle" or mode == "Decision") and not state.decisionOpen)
	local busy = isOn("dive") or isOn("odds")
	local want = not busy and state.card ~= nil
	if want then
		fillHeadline()
	end
	show(W.headline, want)
end

----------------------------------------------------------------------------------------
-- hold input: the big button captures its initiating input; release anywhere ends the hold
----------------------------------------------------------------------------------------
local function isPress(input)
	local t = input.UserInputType
	return t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1
end

local function isReleased(input)
	local s = input.UserInputState
	return s == Enum.UserInputState.End or s == Enum.UserInputState.Cancel
end

-- is `input` the end of the press we captured?
local function sameInput(held, input)
	if held == nil or input == nil then
		return false
	end
	if held == input then
		return true
	end
	local t = held.UserInputType
	if t ~= input.UserInputType then
		return false
	end
	return t == Enum.UserInputType.MouseButton1 or (t == Enum.UserInputType.Keyboard and held.KeyCode == input.KeyCode)
end

endHold = function(deferred)
	if state.holdInput == nil then
		return
	end
	state.holdInput = nil
	if state.holdChanged then
		state.holdChanged:Disconnect()
		state.holdChanged = nil
	end
	refreshAction(true)
	if deferred then
		task.defer(fire, "holdEnded")
	else
		fire("holdEnded")
	end
end

local function beginHold(input, viaKey)
	if not viaKey and not isPress(input) then
		return
	end
	if state.holdInput ~= nil then
		return -- a hold is active: ignore other fingers
	end
	if state.mode ~= "Idle" or state.panel ~= nil or not ui.built or state.carrying then
		return
	end
	if UIS:GetFocusedTextBox() ~= nil then
		return
	end
	if context() ~= "lift" then
		return
	end
	if not state.liftEnabled then
		if not isOn("action") then
			return -- away from the bar: E does nothing here
		end
		play("deny")
		if not HUD.reducedMotion then
			ui.lift.sc.Scale = 0.9
			tween(ui.lift.sc, 0.3, { Scale = 0.97 }, ELASTIC, OUT)
		end
		return
	end
	if state.autoLift then
		state.autoLift = false
		fire("setAuto", false)
	end
	state.holdInput = input
	state.holdChanged = input.Changed:Connect(function()
		if state.holdInput == input and isReleased(input) then
			endHold(false)
		end
	end)
	fire("holdBegan")
	-- pressed look if the Controller started charging, otherwise the squash bounces back on release
	refreshAction(true)
end

local function onInputEnded(input)
	if sameInput(state.holdInput, input) then
		endHold(false)
	end
end

local function onKeyBegan(input, processed)
	if input.KeyCode == Enum.KeyCode.ButtonR2 then
		-- the trigger starts a lift like the LIFT button does (stopping the meter is the Controller's job)
		if not processed and ui.built and state.panel == nil and state.mode == "Idle" and state.liftEnabled and context() == "lift" then
			beginHold(input, true)
		end
		return
	end
	if processed or input.UserInputType ~= Enum.UserInputType.Keyboard or UIS:GetFocusedTextBox() ~= nil then
		return
	end
	if not ui.built or state.panel ~= nil then
		return
	end
	local key = input.KeyCode
	if isOn("decision") and not state.decisionLocked then
		if key == Enum.KeyCode.One and state.decisionPrimary then
			state.decisionPrimary()
		elseif key == Enum.KeyCode.Two and state.decisionRelease then
			state.decisionRelease()
		elseif key == Enum.KeyCode.Three and state.decisionCarry then
			state.decisionCarry()
		end
	elseif key == Enum.KeyCode.E and HUD.handleLiftKey then
		beginHold(input, true) -- E only ever starts a lift (beginHold checks the context)
	end
end

-- (AUTO lift is the Controller's: callbacks.setAuto. The HUD only reflects the tile; it never
-- releases a lift, because letting go no longer ends one.)

----------------------------------------------------------------------------------------
-- mode / layout / snapshot
----------------------------------------------------------------------------------------
applyMode = function()
	if not ui.built then
		return
	end
	local mode = state.mode
	local idle, charging, showing = mode == "Idle", mode == "Charging", mode == "Show"
	-- the pull-up bar's screen is open (Idle only): what it would cover steps aside (G.gymFit)
	local cover = (state.gymOpen and idle and state.gymCover) or {}
	show(W.stats, not showing and not cover.stats)
	show(W.rails, not showing)
	local bar = G.atBar()
	show(W.luck, bar and not cover.luck)
	show(W.topRight, not showing)
	show(W.dev, state.studio and not showing)
	show(W.action, bar)
	show(W.autoOn, state.autoLift) -- (the whole AUTO run: no blinking between lifts)
	W.toast.f.Position = cover.toast or P(0.5, 0, 0.67, 0)
	if showing or charging then
		closePanel()
	end
	if not (idle or charging) then
		endHold(true)
	end
	G.fitStats()
	refreshAction()
	refreshTop()
end

layout = function()
	if not ui.built then
		return
	end
	local size = ui.gui.AbsoluteSize
	if size.X < 2 or size.Y < 2 then
		local cam = Workspace.CurrentCamera
		size = cam and cam.ViewportSize or Vector2.new(1600, 900)
		if size.X < 2 or size.Y < 2 then
			size = Vector2.new(1600, 900)
		end
	end
	local touch = UIS.TouchEnabled and not UIS.MouseEnabled
	local phone = size.Y <= 500 or (touch and math.min(size.X, size.Y) < 560)
	if ui.force then
		if ui.force.phone ~= nil then
			phone = ui.force.phone
		end
		if ui.force.touch ~= nil then
			touch = ui.force.touch
		end
	end
	if phone ~= state.phone or touch ~= state.touch then
		-- another layout class: rebuild once with the other sizes, state is re-applied
		state.phone = phone
		state.touch = touch
		build()
		return
	end
	local portrait = size.X / size.Y < 0.8
	local s = portrait and (size.X / 790) or math.min(size.Y / 1000, size.X / 1515)
	state.scale = s
	state.rootW = size.X / s
	state.rootH = size.Y / s
	-- room for a stats row: the block's own width (landscape) or the whole screen width (portrait)
	state.portrait = portrait
	state.statsAvail = portrait and (state.rootW - 44) or 430
	G.fitStats()
	-- horizontal device inset (notch), assumed symmetric; used by worldPop
	local cam = Workspace.CurrentCamera
	state.originX = cam and math.max(0, (cam.ViewportSize.X - size.X) / 2) or 0
	ui.scale.Scale = s
	ui.root.Size = S(1 / s, 1 / s)
	local insetY = 36
	pcall(function()
		insetY = GuiService:GetGuiInset().Y
	end)
	local top = math.floor(insetY / s + 12)
	state.topPad = top
	W.topRight.f.Position = P(1, -16, 0, top)
	-- portrait: the catch card sits under the round buttons of the top-right corner
	W.headline.f.Position = P(0.5, 0, 0, portrait and (top + K.motion + 8) or 19)
	W.dev.f.Position = O(18, top)
	-- touch: the luck pearl sits above the jump button (bottom-right corner)
	local luckY = 24
	if touch then
		luckY = ((math.min(size.X, size.Y) <= 500) and 100 or 222) / s
	end
	W.luck.f.Position = P(1, -23, 1, -math.floor(luckY))
	G.gymFit(size, s, luckY)
	-- portrait: rails lower, the button row above the stats
	-- portrait: the button row sits above the stats and the luck pearl
	local up = portrait and math.max(145 + (state.goalOn and (K.goalH + 12) or 0), touch and (luckY + 65) or 0) or 0
	ui.bought.Size = O(math.min(1400, state.rootW - 30), 300)
	W.action.f.Position = P(0.5, 0, 1, -69 - up)
	W.prompt.f.Position = P(0.5, 0, 1, -224 - up)
	W.carry.f.Position = P(0.5, 0, 1, -69 - up)
	ui.carryFit.Scale = clamp((state.rootW - 24) / 680, 0.45, portrait and 0.84 or 1) -- portrait: about as wide as LIFT + AUTO
	-- the slam meter stands right of centre, beside the character and clear of the right-hand buttons
	local mfit = portrait and clamp(state.rootH * 0.36 / Mt.h, 0.6, 1) or 1
	local mdx = math.floor(math.min(300, state.rootW / 2 - 215 - Mt.w * mfit / 2))
	ui.meterFit.Scale = mfit
	W.meter.f.Position = P(0.5, mdx, portrait and 0.42 or 0.45, 0)
	ui.stampHome = P(0.5, portrait and -math.floor(mdx * 0.75 / mfit) or 0, 0.4, 0)
	if not outer(ui.meterStamp).Visible then
		outer(ui.meterStamp).Position = ui.stampHome
	end
	ui.meterSub.Position = ui.stampHome + O(8, 78)
	W.letters.f.Position = P(0.5, 0, 1, -92 - up)
	if ui.decision then
		ui.decision.Position = P(0.5, 0, 1, -62 - up)
		ui.decisionFit.Scale = clamp((state.rootW - 24) / 940, 0.45, 1) -- 940 = the three buttons
		G.stackDecision()
	end
	-- portrait: the side buttons stay above the button row
	local railY = portrait and clamp((state.rootH - up - 558) / state.rootH, 0.1, 0.43) or 0.27
	for i, t in ipairs(ui.sides) do
		local right = i > 2
		t.f.Position = P(right and 1 or 0, right and -84.5 or 84.5, railY, 67.5 + ((i - 1) % 2) * 155)
	end
	W.autoOn.f.Position = P(1, -84.5 - (state.gaugeShift or 0), railY, 222.5) -- (moved left while the depth meter is up)
	if state.panel then
		sizePanel()
	end
	if state.gymOpen then
		applyMode()
	end
end

local function decisionSignature(result, snap)
	local goal = G.goal(snap)
	local parts = {
		tostring(result.catchId), tostring(result.rate), tostring(type(snap) == "table" and snap.rate),
		goal and (goal.kind .. tostring(goal.price) .. tostring(goal.need)) or "-",
	}
	local slots = type(snap) == "table" and type(snap.slots) == "table" and snap.slots or {}
	for i = 1, num(type(snap) == "table" and snap.capacity, T.slots or 8) do
		local s = slots[i]
		if type(s) == "table" then
			parts[#parts + 1] = tostring(s.uid or s.speciesId) .. ":" .. tostring(s.rate) .. ":" .. tostring(s.pinned == true)
		else
			parts[#parts + 1] = "-"
		end
	end
	return table.concat(parts, "|")
end

applySnapshot = function()
	local snap = state.snapshot
	if not ui.built or type(snap) ~= "table" then
		return
	end
	local s = num(snap.strength, 0)
	state.strTarget = s
	setT(ui.depth, commas(num(snap.depth, s * 2)) .. " m")
	setT(ui.rateText, M.perSec(state.rate))
	setT(ui.luckText, fmtMult(HUD._luck().normal) .. "x Luck")
	local baitKnown, baitId, feastOn = G.bait()
	ui.chip.Visible = baitKnown
	if baitKnown then
		-- a bait is permanent: its name, never a count
		setT(ui.chipText, baitId and G.food(baitId) or col("c9d1ee", "Bare chain"))
		ui.chipCrown.Visible = feastOn
	end
	ui.quickBtn.Visible = snap.quickUnlocked == true
	G.refreshGoal()
	refreshDev()
	refreshAction()
	refreshTop()
	if state.panel then
		refreshPanel()
	end
	-- keep an open decision in step with the slots (e.g. after an unpin)
	if isOn("decision") and not state.decisionLocked and type(state.decisionResult) == "table" then
		state.decisionSnapshot = snap
		if decisionSignature(state.decisionResult, snap) ~= state.decisionSig then
			buildDecision()
		end
	end
end

----------------------------------------------------------------------------------------
-- panels (modal): yellow header bar with sticker, title, cash and the red X
----------------------------------------------------------------------------------------
local function blur(on)
	if ui.preview then
		return
	end
	pcall(function()
		local b = ui.blur
		if on and (b == nil or b.Parent == nil) then
			b = new("BlurEffect", { Name = "OceanHUDBlur", Size = 0 }, Lighting)
			ui.blur = b
		end
		if b then
			tween(b, 0.2, { Size = on and 12 or 0 })
		end
	end)
end

local function panelPop(text)
	if not ui.built then
		return
	end
	state.popGen = state.popGen + 1
	local gen = state.popGen
	ui.panelPop.Text = text
	ui.panelPop.Visible = true
	pop(ui.panelPopScale, 1.2, 0.2)
	task.delay(2.2, function()
		if state.popGen == gen and ui.built then
			ui.panelPop.Visible = false
		end
	end)
end

local function closeDropdown()
	if ui.ddPop then
		ui.ddPop:Destroy()
		ui.ddPop = nil
	end
end

-- a <select>: white rounded button that opens a list of options under itself
local function dropdown(parent, pos, size, getOptions, onPick)
	local b = new("TextButton", { Name = "Select", Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BorderSizePixel = 0, Position = pos, Size = size }, parent)
	corner(b, 12)
	stroke(b, 3, INK)
	local l = txt(b, { s = K.filt, c = H("10152b"), st = 0, font = FONT2, ax = "L", pos = O(14, 0), size = P(1, -52, 1, 0), fit = 10 })
	txt(b, { t = "v", s = math.floor(K.filt * 0.8), c = H("10152b"), st = 0, font = FONT2, pos = P(1, -40, 0, 0), size = P(0, 28, 1, 0) })
	b.Activated:Connect(function()
		play("click")
		if ui.ddPop then
			closeDropdown()
			return
		end
		local options = getOptions()
		local s = state.scale
		local at = (b.AbsolutePosition - ui.root.AbsolutePosition) / s
		local rowH = (K.filtH - 12) * K.zoom
		local catcher = new("TextButton", { Name = "Options", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = S(1, 1), ZIndex = 65 }, ui.root)
		ui.ddPop = catcher
		catcher.Activated:Connect(closeDropdown)
		local h = math.min(#options * rowH + 12, state.rootH - at.Y - b.AbsoluteSize.Y / s - 30)
		local list = new("ScrollingFrame", {
			BackgroundColor3 = WHITE, BorderSizePixel = 0, Position = O(at.X, at.Y + b.AbsoluteSize.Y / s + 4), Size = O(b.AbsoluteSize.X / s, h),
			CanvasSize = O(0, #options * rowH + 12), ScrollBarThickness = 8, ScrollBarImageColor3 = H("9696ae"), ZIndex = 2,
		}, catcher)
		corner(list, 12)
		stroke(list, 3, INK)
		new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 12) }, list)
		vlist(list, 0)
		for i, opt in ipairs(options) do
			local ob = new("TextButton", {
				Text = "  " .. opt.text, FontFace = FONT2, TextSize = K.filt * K.zoom, TextColor3 = H("10152b"), TextXAlignment = Enum.TextXAlignment.Left,
				BackgroundColor3 = opt.on and H("ffe9a8") or WHITE, BorderSizePixel = 0, Size = P(1, 0, 0, rowH), LayoutOrder = i,
			}, list)
			corner(ob, 8)
			ob.Activated:Connect(function()
				play("click")
				closeDropdown()
				onPick(opt.value)
			end)
		end
	end)
	return l
end

-- rarity tile fill: tint glow in the upper middle fading to dark navy
local function tileSeq(c, dark)
	return ColorSequence.new({ ColorSequenceKeypoint.new(0, dark:Lerp(c, 0.34)), ColorSequenceKeypoint.new(0.42, dark:Lerp(c, 0.62)), ColorSequenceKeypoint.new(1, dark) })
end

-- inspect view (Index). o = { id, name, tier, zone, size, mutation, rate (canonical), note } or nil = close.
-- (phase 17) o.tier = a rarity that really belongs to what is shown (the best one caught, when the
-- snapshot says it) or nil: a species has no rarity of its own, so none is shown and the frame is
-- neutral. o.rateText / o.fullText replace the single rate (the Common .. Secret base rates).
function G.inspect(o)
	local ins, e = ui.inspect, ui.ins
	if not ui.built or not ins then
		return
	end
	if o == nil then
		ins.Visible = false
		return
	end
	local tier = tierIndexOf(o.tier)
	local tint = tier and tierColor(tier) or NO_TIER
	e.fill.Color = tileSeq(tint, C.navy)
	e.ring.Color = tint
	setImg(e.pic, "creature/" .. tostring(o.id))
	setT(e.name, tostring(o.name or "?"))
	setT(e.kind, (tier and (col(TINT_HEX[tier], (o.tierLabel or "") .. (TIER_NAMES[tier] or "")) .. "  •  ") or "") .. tostring(o.zone or ""))
	Tag.set(e.tags, o.size, o.mutation, 27)
	local rate = M.get(o.rate)
	local digits, words = nil, nil
	if o.rateText then
		setT(e.rate, tostring(o.rateText))
		setT(e.full, tostring(o.fullText or ""))
	else
		setT(e.rate, "+" .. M.short(rate) .. "/s")
		digits, words = M.full(rate)
		setT(e.full, digits .. " per second")
	end
	setT(e.words, words and (words .. " dollars every second") or "")
	e.words.Visible = words ~= nil
	setT(e.note, tostring(o.note or ""))
	ins.Visible = true
end

-- the mockup's ".banner": white inner ring, soft bottom shade, stud texture
local function banner(parent, o)
	return face(parent, {
		name = o.name or "Banner", pos = o.pos or O(0, 0), size = o.size or S(1, 1), anchor = V0, h = o.h, r = 23, b = 4, bg = o.bg, rot = o.rot,
		hiA = 0, lo = 6, loA = 0.4, loC = "070316", ring = 4, ringA = 0.73, drop = 4, dots = 31, order = o.order,
	})
end

-- the mockup's ".price" button. setPrice modes: buy (cash + price) / equip / on / owned / locked / info
local function priceButton(parent, o)
	local f = face(parent, {
		name = "Price", pos = o.pos, size = o.size, h = o.h, r = 13, b = 4, bg = BG.lime, btn = true,
		hi = 4, hiA = 0.53, lo = 6, loA = 0.3, ringA = 0.5, drop = 4, order = o.order, z = 5,
	})
	local row = fr(f.body, { Name = "Row", Size = S(1, 1), ZIndex = 4 })
	hlist(row, 7)
	f.icon = img(row, "ui/icon/cash", { Size = O(math.floor(o.h * 0.8), math.floor(o.h * 0.68)), LayoutOrder = 1 }, "$", H("21b24a"))
	f.text = txt(row, { s = o.s or 38, auto = true, size = O(0, o.h), order = 2 })
	return f
end

local PRICE_BG = { buy = BG.lime, equip = BG.lime, on = BG.gold, owned = BG.blue, locked = "6a7296 3a4060", info = "6a7296 3a4060" }
local function setPrice(f, mode, text)
	if f.mode == mode and f.text.Text == text then
		return
	end
	f.mode = mode
	f.icon.Visible = mode == "buy" or mode == "locked"
	f.text.Text = text
	f.text.TextColor3 = (mode == "locked" or mode == "info") and H("d5daf0") or WHITE
	f.grad.Color = cseq(PRICE_BG[mode] or BG.blue)
end

local function section(parent, text, order)
	local f = fr(parent, { Name = "Section", Size = P(1, 0, 0, 58), LayoutOrder = order })
	local line = fr(f, { BackgroundTransparency = 0, BackgroundColor3 = H("cccccc"), AnchorPoint = Vector2.new(0, 0.5), Position = S(0, 0.5), Size = P(1, 0, 0, 3) })
	new("UIGradient", { Transparency = nseq({ 0, 1, 0.5, 0.4, 1, 1 }) }, line)
	local pill = fr(f, { AnchorPoint = VC, Position = S(0.5, 0.5), Size = O(#text * 19 + 130, 52), BackgroundTransparency = 0, BackgroundColor3 = WHITE })
	corner(pill)
	stroke(pill, 3, H("0e0c18"))
	grad(pill, 90, BG.dark)
	txt(pill, { t = text, s = 29 })
end

local function scroller(parent, name, props)
	local sf = new("ScrollingFrame", {
		Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = S(1, 1), CanvasSize = O(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 9, ScrollBarImageColor3 = H("9696ae"), VerticalScrollBarInset = Enum.ScrollBarInset.None,
	}, nil)
	if props then
		for k, v in pairs(props) do
			sf[k] = v
		end
	end
	sf.Parent = parent
	return sf
end

local function padding(parent, top, right, bottom, left)
	return new("UIPadding", { PaddingTop = UDim.new(0, top), PaddingRight = UDim.new(0, right), PaddingBottom = UDim.new(0, bottom), PaddingLeft = UDim.new(0, left) }, parent)
end

function B.panel()
	local dim = new("TextButton", {
		Name = "Modal", Text = "", AutoButtonColor = false, BackgroundColor3 = H("060920"), BackgroundTransparency = 0.49, BorderSizePixel = 0,
		AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1.2, 1.2), ZIndex = 60, Visible = false,
	}, ui.root)
	dim.Activated:Connect(function()
		play("click")
		closePanel()
	end)
	ui.modal = dim
	local p = fr(dim, { Name = "Panel", AnchorPoint = VC, Position = P(0.5, 0, 0.5, 10), Size = O(K.panelW, 800) })
	ui.panel = p
	ui.panelScale = new("UIScale", nil, p)
	corner(fr(p, { Name = "Drop", BackgroundTransparency = 0.55, BackgroundColor3 = H("14142d"), Position = O(0, 8), Size = S(1, 1) }), 23)
	local body = fr(p, { Name = "Body", BackgroundTransparency = 0.07, BackgroundColor3 = H("11111e"), Size = S(1, 1), Active = true })
	corner(body, 23)
	stroke(body, 7, H("0c0a13"))
	local ring = fr(body, { Name = "Ring", Position = O(7, 7), Size = P(1, -14, 1, -14) })
	corner(ring, 16)
	stroke(ring, 4, H("474559"))

	local hh = K.head
	local k = hh / 95
	local head = face(p, {
		name = "Header", size = P(1, 42, 0, hh), pos = P(0.5, 0, 0, hh / 2 - 10), h = hh, r = 15, b = 6, bg = BG.head, rot = 20,
		hiA = 0.38, lo = 8, loA = 0.44, loC = "e17c00", ring = 0, drop = 4, dots = 34, z = 5,
	})
	head.body.Active = true
	ui.sticker = img(head.body, nil, { Name = "Sticker", Position = O(11, -17), Size = O(105 * k, 112 * k), Rotation = -10, ZIndex = 6 }, "?", H("23306e"))
	ui.panelTitle = txt(head.body, { name = "Title", s = K.title, c = H("fffde7"), sh = true, ax = "L", pos = O(125 * k, 2), size = P(0.5, 0, 1, -6), z = 4 })
	local right = fr(head.body, { Name = "Right", AnchorPoint = Vector2.new(1, 0.5), Position = P(1, -15, 0.5, -1), Size = P(0.6, 0, 1, -12), ZIndex = 4 })
	hlist(right, 16, Enum.HorizontalAlignment.Right)
	local sw = face(right, { name = "Switch", w = 214 * k, h = 61 * k, r = 14, bg = BG.sea, btn = true, order = 1, drop = 4 })
	ui.switchText = txt(sw.body, { s = math.floor(27 * k), z = 4 })
	sw.body.Activated:Connect(function()
		play("click")
		state.gymTab = state.gymTab == "pull" and "slam" or "pull"
		refreshPanel()
	end)
	ui.switch = sw
	local amt = fr(right, { Name = "Wallet", AutomaticSize = Enum.AutomaticSize.X, Size = O(0, 56 * k), BackgroundTransparency = 0.29, BackgroundColor3 = H("191030"), LayoutOrder = 2 })
	corner(amt, 13)
	hlist(amt, 4)
	padding(amt, 0, 13, 0, 4)
	img(amt, "ui/icon/cash", { Size = O(62 * k, 56 * k), Rotation = -8, LayoutOrder = 1 }, "$", H("21b24a"))
	ui.wallet = txt(amt, { t = "$0", s = math.floor(33 * k), c = H("86ff5a"), auto = true, size = O(0, 56 * k), order = 2 })
	local close = face(right, { name = "Close", w = K.close, h = K.close - 2, r = 13, bg = BG.close, btn = true, order = 3, drop = 4, shine = true })
	txt(close.body, { t = "X", s = math.floor(K.close * 0.58), z = 4 })
	close.body.Activated:Connect(function()
		play("click")
		closePanel()
	end)
	ui.content = fr(body, { Name = "Content", Position = O(7, hh - 6), Size = P(1, -14, 1, -(hh - 6) - 9), ClipsDescendants = true })
	-- inspect view for one creature (Index / Tank): its short rate, then every digit and the amount in words
	local ins = new("TextButton", {
		Name = "Inspect", Text = "", AutoButtonColor = false, BackgroundColor3 = H("0b0d1f"), BackgroundTransparency = 0, BorderSizePixel = 0,
		Position = O(11, hh - 2), Size = P(1, -22, 1, -(hh - 2) - 13), ZIndex = 8, Visible = false,
	}, body)
	corner(ins, 14)
	ins.Activated:Connect(function()
		play("click")
		G.inspect(nil)
	end)
	local e = {}
	ui.inspect, ui.ins = ins, e
	local tile = fr(ins, { Name = "Tile", BackgroundTransparency = 0, BackgroundColor3 = WHITE, AnchorPoint = Vector2.new(0, 0.5), Position = P(0, 34, 0.5, -12), Size = O(290, 290) })
	corner(tile, 22)
	stroke(tile, 4, H("0a071b"))
	e.fill = new("UIGradient", { Rotation = 90 }, tile)
	local iring = fr(tile, { Position = O(4, 4), Size = P(1, -8, 1, -8) })
	corner(iring, 18)
	e.ring = stroke(iring, 4, WHITE)
	e.pic = img(tile, nil, { Position = O(14, 14), Size = P(1, -28, 1, -28) }, "?", H("1b2a8a"))
	local lines = fr(ins, { Name = "Text", AnchorPoint = Vector2.new(0, 0.5), Position = P(0, 358, 0.5, -12), Size = P(1, -392, 0, 330) })
	vlist(lines, 5, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)
	e.name = txt(lines, { name = "Name", s = 46, sh = true, ax = "L", size = P(1, 0, 0, 56), order = 1, fit = 18 })
	e.kind = txt(lines, { name = "Kind", s = 24, ax = "L", rich = true, size = P(1, 0, 0, 30), order = 2, fit = 12 })
	e.tags = fr(lines, { Name = "Tags", Size = P(1, 0, 0, 38), LayoutOrder = 3, Visible = false })
	hlist(e.tags, 18, Enum.HorizontalAlignment.Left)
	e.rate = txt(lines, { name = "Rate", s = 66, c = C.cash, sh = true, ax = "L", size = P(1, 0, 0, 80), order = 4, fit = 24 })
	e.full = txt(lines, { name = "Full", s = 25, c = C.cream, ax = "L", size = P(1, 0, 0, 32), order = 5, fit = 8 })
	e.words = txt(lines, { name = "Words", s = 23, c = C.sky, ax = "L", size = P(1, 0, 0, 30), order = 6, fit = 10 })
	e.note = txt(lines, { name = "Note", s = 20, c = C.gold, ax = "L", rich = true, size = P(1, 0, 0, 28), order = 7, fit = 10 })
	txt(ins, { t = "Tap anywhere to go back", s = 18, c = C.dim, anchor = Vector2.new(0.5, 1), pos = P(0.5, 0, 1, -8), size = O(500, 26), z = 3 })
	ui.panelPop = txt(p, { name = "Pop", s = 29, c = H("fff97a"), anchor = Vector2.new(0.5, 0), pos = P(0.5, 0, 1, 16), size = O(1300, 40) })
	ui.panelPop.Visible = false
	ui.panelPopScale = new("UIScale", nil, ui.panelPop)
end

sizePanel = function()
	local pg = Pg[state.panel]
	if not pg or not ui.built then
		return
	end
	local z = K.zoom
	local w = math.min(state.panel == "Gym" and K.gymW or K.panelW, state.rootW * K.panelF / z - 42)
	local h = math.min(pg.h(), (state.rootH * 0.89 - 30) / z)
	ui.panel.Size = O(w, h)
	ui.panelScale.Scale = z
end

---- Shop ------------------------------------------------------------------------------
Pg.Shop = { title = "Shop", icon = "shop", h = function()
	return 800
end }

function Pg.Shop.build(parent)
	local sf = scroller(parent, "Shop")
	padding(sf, 16, 22, 16, 12)
	vlist(sf, 15)
	local e = {}
	Pg.Shop.e = e
	local offer = fr(sf, { Name = "Offer", Size = P(1, 0, 0, 228), LayoutOrder = 1 })
	local function product(x, w, bg, rot, key, titleS, boostS)
		local bn = banner(offer, { pos = P(x, x > 0 and 8 or 0, 0, 0), size = P(w, -8, 1, 0), h = 228, bg = bg, rot = rot })
		local pic = img(bn.body, key, { AnchorPoint = VC, Position = S(0.2, 0.5), Size = S(0.36, 0.86), Rotation = -9 }, "x", H("7a3bd8"))
		local info = fr(bn.body, { Name = "Info", Position = S(0.4, 0), Size = P(0.6, -16, 1, 0), ZIndex = 4 })
		vlist(info, 4, nil, Enum.VerticalAlignment.Center)
		return {
			pic = pic,
			title = txt(info, { s = titleS, c = H("fff9db"), size = P(1, 0, 0, titleS + 6), order = 1, fit = 14 }),
			boost = txt(info, { s = boostS, c = H("fff68a"), size = P(1, 0, 0, boostS + 4), order = 2, fit = 14 }),
			note = txt(info, { s = K.note, size = P(1, 0, 0, K.note + 6), order = 3 }),
			price = priceButton(info, { size = P(0.9, 0, 0, K.priceH), h = K.priceH, order = 4 }),
		}
	end
	e.bait = product(0, 0.61, BG.rainbow, 25, "ui/icon/luck", 39, 49)
	e.bar = product(0.61, 0.39, "ffa422 ffc716@.55 ff821c", 35, "ui/icon/gym", 35, 40)
	e.bait.price.body.Activated:Connect(function()
		play("click")
		closePanel()
		fire("openBait")
	end)
	e.bar.price.body.Activated:Connect(function()
		-- bars are bought at the pull-up bar itself: this button only opens the Gym panel
		play("click")
		openPanel("Gym", "pull")
	end)

	-- zone showcase: the next waters to reach (or the deepest when everything is unlocked)
	local portal = banner(sf, { name = "Portal", size = P(1, 0, 0, 300), h = 300, bg = "3d2bd0 045fe0@.5 0a2a9a", rot = 35, order = 2 })
	e.art = img(portal.body, nil, { Name = "Art", Position = O(8, 8), Size = P(1, -16, 1, -16), ScaleType = Enum.ScaleType.Crop, ZIndex = 1 })
	corner(e.art, 15)
	e.lord = img(portal.body, nil, { AnchorPoint = VC, Position = S(0.14, 0.5), Size = S(0.3, 1.02) }, "?", H("1b2a8a"))
	local right = fr(portal.body, { Name = "Set", Position = P(0.28, 0, 0, 16), Size = P(0.72, -26, 1, -32), ZIndex = 4 })
	e.zoneTitle = txt(right, { s = 45, c = H("8dfaff"), ax = "L", size = P(0.7, 0, 0, 52), fit = 18 })
	e.zoneNote = txt(right, { s = 22, c = C.gold, ax = "R", pos = S(0.7, 0), size = P(0.3, 0, 0, 52) })
	local mini = fr(right, { Name = "Mini", Position = O(0, 64), Size = P(1, 0, 0, 124) })
	e.miniGrid = new("UIGridLayout", { CellSize = P(1 / 6, -7, 1, 0), CellPadding = O(8, 0), SortOrder = Enum.SortOrder.LayoutOrder }, mini)
	e.mini, e.miniCell = {}, {}
	for k = 1, 9 do
		local s = fr(mini, { BackgroundTransparency = 0, BackgroundColor3 = WHITE, LayoutOrder = k, Visible = k <= 6 })
		e.miniCell[k] = s
		corner(s, 13)
		stroke(s, 4, H("100b26"))
		-- (phase 17) the six creatures of the zone, each as likely as the next and each of any
		-- rarity: no rarity colour or label on a species (the name of a discovered one instead)
		new("UIGradient", { Rotation = 90, Color = tileSeq(NO_TIER, H("101136")) }, s)
		local r = fr(s, { Position = O(4, 4), Size = P(1, -8, 1, -8) })
		corner(r, 9)
		stroke(r, 3, NO_TIER)
		e.mini[k] = img(s, nil, { Position = O(8, 5), Size = P(1, -16, 1, -30) }, "?", H("1b2a8a"))
		e.miniName = e.miniName or {}
		e.miniName[k] = txt(s, { t = "", s = 16, c = H(NO_TIER_HEX), pos = P(0, 6, 1, -27), size = P(1, -12, 0, 20), z = 4, fit = 9 })
	end
	local open = fr(right, { Name = "Open", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, 0), Size = P(1, 0, 0, 58) })
	hlist(open, 15)
	e.zoneLine = txt(open, { s = 27, auto = true, size = O(0, 56), order = 1 })
	local go = face(open, { name = "ViewIndex", w = 236, h = 55, r = 12, b = 4, btn = true, order = 2, drop = 4 })
	txt(go.body, { t = "View Index", s = 27, z = 4 })
	go.body.Activated:Connect(function()
		play("click")
		openPanel("Index", e.zoneIdx)
	end)

	section(sf, "Lift Trails", 5)
	local trails = fr(sf, { Name = "Trails", Size = P(1, 0, 0, 124), LayoutOrder = 6 })
	new("UIGridLayout", { CellSize = P(1 / 3, -10, 1, 0), CellPadding = O(14, 0), SortOrder = Enum.SortOrder.LayoutOrder }, trails)
	for i, tr in ipairs({ { "Bubble Pop", "trail", "32effc 0466d5" }, { "Sunflare", "sunflare", "ff9430 ff282d" }, { "Starfall", "starfall", "c449ff 7b24ff" } }) do
		local bn = banner(fr(trails, { LayoutOrder = i }), { h = 124, bg = tr[3], rot = 45 })
		img(bn.body, "ui/icon/" .. tr[2], { AnchorPoint = VC, Position = S(0.2, 0.5), Size = S(0.36, 0.84) }, "*", H("3b6cf0"))
		txt(bn.body, { t = tr[1], s = 25, pos = P(0.4, 0, 0, 12), size = P(0.6, -14, 0, 34), z = 4, fit = 12 })
		local soon = priceButton(bn.body, { pos = P(0.7, -7, 1, -41), size = P(0.6, -30, 0, 50), h = 50, s = 24 })
		setPrice(soon, "owned", "SOON")
		soon.body.Activated:Connect(function()
			play("tick")
			panelPop(tr[1] .. " trail: coming soon!")
		end)
	end
	txt(sf, { t = "Lift Trails: coming soon.  Try upgrades with the cash your tank earns.", s = 25, c = C.sky, size = P(1, 0, 0, 44), order = 7, fit = 12 })
	return sf
end

function Pg.Shop.refresh()
	local e = Pg.Shop.e
	local snap = state.snapshot or {}
	setT(e.bait.title, "BAIT SHOP")
	setT(e.bait.boost, fmtMult(HUD._luck().normal) .. "x LUCK")
	setT(e.bait.note, "Buy once, keep forever")
	setPrice(e.bait.price, "owned", "OPEN")
	-- the pull-up bar: information only, it is bought at the pull-up bar (never here)
	local gy = G.gym()
	setT(e.bar.title, string.upper(gy.name))
	setT(e.bar.boost, "+" .. commas(gy.str) .. " STRENGTH")
	setT(e.bar.note, (gy.next and gy.next.price) and ("Next: " .. gy.next.name .. "  " .. M.short(gy.next.price)) or "Upgrade at your pull-up bar")
	setImg(e.bar.pic, string.format("equip/pull_%02d|ui/icon/gym", gy.id))
	setPrice(e.bar.price, "owned", "OPEN GYM")
	local depth = num(snap.depth, 0)
	local reach = 1
	for i, z in ipairs(ZONES) do
		if depth >= z.depth then
			reach = i
		end
	end
	local ti = math.min(#ZONES, reach + 1)
	local zone = ZONES[ti] or {}
	e.zoneIdx = ti
	setT(e.zoneTitle, string.upper(tostring(zone.name or "")))
	setT(e.zoneNote, commas(num(zone.depth, 0)) .. " m")
	setT(e.zoneLine, ti > reach and ("Train to " .. commas(math.ceil(num(zone.depth, 0) / 2)) .. " Strength!") or "Meet the giants!")
	local list = zoneCreatures(zone.id)
	local seen = type(snap.log) == "table" and snap.log or {}
	local nm = clamp(#list, 6, 9) -- (phase 20) the zone's species now: 6, or 9 with the expansion on
	e.miniGrid.CellSize = P(1 / nm, -7, 1, 0)
	for k = 1, 9 do
		e.miniCell[k].Visible = k <= nm
		setImg(e.mini[k], list[k] and ("creature/" .. list[k].id) or nil)
		if e.miniName and e.miniName[k] then
			local words = list[k] and string.split(tostring(list[k].name), " ") or {}
			setT(e.miniName[k], (list[k] and num(seen[list[k].id], 0) > 0) and tostring(words[#words] or "") or "???")
		end
	end
	setImg(e.lord, list[6] and ("creature/" .. list[6].id) or nil)
	setImg(e.art, string.format("art/%02d", ti))
end

---- Index -----------------------------------------------------------------------------
Pg.Index = { title = "Index", icon = "index", h = function()
	return 800
end }

-- (phase 17) The best rarity the player has caught of a species (1..6) or nil. A species has no
-- rarity of its own any more: the Index shows one ONLY when the snapshot carries it, as
-- snapshot.best = { [speciesId] = tier 1..6 or its name } (the server is not asked for it; without
-- that table no rarity is shown on any species row and the rarity filter is hidden).
function G.bestMap()
	local snap = state.snapshot or {}
	local m = snap.best
	return type(m) == "table" and m or nil
end
function G.bestTier(id)
	local m = G.bestMap()
	return m and tierIndexOf(m[id]) or nil
end

-- a species' own income line: the Common .. Secret base rates (Cash.baseFor); a server of before
-- phase 17 has no such table: then the species' one legacy rate, as before
function G.speciesRate(id)
	local range = M.baseRange(id)
	if range then
		return range
	end
	if Cash and type(Cash.baseFor) == "function" then
		return ""
	end
	return M.perSec(M.creature(nil, id))
end

function G.indexInfo(t)
	local rec = t.rec
	local zone = zoneNameOf(rec.zone) or ""
	if t.known then
		local count = num(((state.snapshot or {}).log or {})[rec.id], 0)
		local stage = M.stage()
		local best = G.bestTier(rec.id)
		local note = "Caught " .. commas(count) .. "  •  " .. col("ffffff", "any rarity is possible; bigger and mutated ones earn more")
		if stage > 0 and ZONE_AT[rec.zone] == (ZONE_AT.Cosmic or 12) then
			note = note .. col("b9f3ff", "  •  Cosmic rank x" .. commas(10 ^ stage))
		end
		local o = {
			id = rec.id, name = (rec.nickname and not rec.expansion and (rec.nickname .. " the ") or "") .. rec.name, tier = best, tierLabel = "Best catch: ", zone = zone, note = note,
		}
		local range = M.baseRange(rec.id)
		if range then
			-- the base rate of every rarity (standard size, no mutation), from the server's own table
			local parts = {}
			for i, tierName in ipairs(TIER_NAMES) do
				local b = M.base(rec.id, i)
				parts[#parts + 1] = tierName .. " " .. (b and M.short(b) or "?")
			end
			o.rateText = range
			o.fullText = table.concat(parts, "  •  ") .. "  per second"
		elseif Cash and type(Cash.baseFor) == "function" then
			o.rateText, o.fullText = "", "" -- no base table for this id: no number rather than a species' one
		else
			-- a server of before phase 17 (species = rarity): the species' one rate and tier, as it was
			o.rate = M.creature(nil, rec.id)
			o.tier, o.tierLabel = rec.tier, ""
		end
		G.inspect(o)
	else
		panelPop("???  •  lives in the " .. zone .. "  •  not lifted yet")
	end
end

function Pg.Index.build(parent)
	local f = fr(parent, { Name = "Index", Size = S(1, 1) })
	local e = { tiles = {}, ready = false }
	Pg.Index.e = e
	local fh = K.filtH
	local bar = fr(f, { Name = "Filter", Position = O(13, 14), Size = P(1, -26, 0, fh) })
	local sb = fr(bar, { Name = "Search", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Size = P(0.3, -6, 1, 0) })
	corner(sb, 12)
	stroke(sb, 3, INK)
	local box = new("TextBox", {
		Name = "Box", BackgroundTransparency = 1, Position = O(14, 0), Size = P(1, -28, 1, 0), FontFace = FONT2, TextSize = K.filt, TextColor3 = H("10152b"),
		PlaceholderText = "Find a creature", PlaceholderColor3 = H("7a7f92"), Text = state.idx.text, TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false,
	}, sb)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		state.idx.text = string.lower(box.Text)
		Pg.Index.refresh()
	end)
	e.count = txt(bar, { name = "Count", s = K.filt, c = C.gold, pos = S(0.3, 0), size = P(0.1, 0, 1, 0) })
	e.zoneDd = dropdown(bar, P(0.4, 6, 0, 0), P(0.3, -12, 1, 0), function()
		local list = { { text = "All waters", value = 0, on = state.idx.zone == 0 } }
		for i, z in ipairs(ZONES) do
			list[#list + 1] = { text = z.name, value = i, on = state.idx.zone == i }
		end
		return list
	end, function(v)
		state.idx.zone = v
		Pg.Index.refresh()
	end)
	e.tierDd = dropdown(bar, P(0.7, 6, 0, 0), P(0.3, -6, 1, 0), function()
		local list = { { text = "All rarities", value = 0, on = state.idx.tier == 0 } }
		for i, name in ipairs(TIER_NAMES) do
			list[#list + 1] = { text = name, value = i, on = state.idx.tier == i }
		end
		return list
	end, function(v)
		state.idx.tier = v
		Pg.Index.refresh()
	end)
	e.odds = txt(f, { name = "Odds", s = 21, rich = true, pos = O(13, fh + 22), size = P(1, -26, 0, 30), fit = 9 })
	local cols = K.cols
	local tileH = 135 + K.tnameH + 2 * K.tsmall + 23
	local sf = scroller(f, "Tiles")
	padding(sf, 3, 16, 12, 6)
	new("UIGridLayout", {
		CellSize = P(1 / cols, -12 * (cols - 1) / cols - 1, 0, tileH), CellPadding = O(12, 12), SortOrder = Enum.SortOrder.LayoutOrder, FillDirectionMaxCells = cols,
	}, sf)
	e.sf = sf
	e.none = txt(f, { t = "No creatures here. Try a different filter.", s = 27, pos = P(0, 0, 0.5, 0), size = P(1, 0, 0, 40) })
	e.none.Visible = false
	-- 72 tiles, created once (a few per frame) and updated in place afterwards
	task.spawn(function()
		for i, rec in ipairs(SV and SV.indexList(CREATURES) or CREATURES) do -- (phase 20) + the 36, shown by SV.show
			if sf.Parent == nil then
				return
			end
			-- (phase 17) a species has no rarity: the frame is neutral until the snapshot says which
			-- rarity the player's best copy had (Pg.Index.refresh paints it)
			local b = new("TextButton", { Name = rec.id, Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BorderSizePixel = 0, LayoutOrder = SV and SV.order(rec, i) or i, Visible = false }, sf)
			corner(b, 18)
			stroke(b, 3, H("0a071b"))
			local fill = new("UIGradient", { Rotation = 90, Color = tileSeq(NO_TIER, C.navy) }, b)
			local ring = fr(b, { Position = O(3, 3), Size = P(1, -6, 1, -6) })
			corner(ring, 15)
			local ringLine = stroke(ring, 3, NO_TIER)
			local t = {
				b = b, rec = rec, tier = nil, shownTier = false, known = nil, fill = fill, ringLine = ringLine,
				pic = img(b, "creature/" .. rec.id, { Position = O(8, 6), Size = P(1, -16, 0, 129) }, "?", H("1b2a8a")),
				name = txt(b, { t = "???", s = K.tname, wrap = true, pos = O(6, 135), size = P(1, -12, 0, K.tnameH), z = 4 }),
				-- the creature's own income (standard size, no mutation, the player's Cosmic rank)
				rate = txt(b, { s = K.tsmall + 2, c = C.cash, pos = P(0, 6, 1, -(2 * K.tsmall + 21)), size = P(1, -12, 0, K.tsmall + 8), z = 4, fit = 8 }),
			}
			-- under the income: the best rarity caught (when the snapshot says it), else the creature's waters
			t.kind = txt(b, { t = zoneNameOf(rec.zone) or "", s = K.tsmall, c = H(NO_TIER_HEX), pos = P(0, 0, 1, -(K.tsmall + 11)), size = P(1, 0, 0, K.tsmall + 6), z = 4 })
			b.Activated:Connect(function()
				play("tick")
				G.indexInfo(t)
			end)
			e.tiles[i] = t
			if i % 12 == 0 then
				Pg.Index.refresh()
				task.wait()
			end
		end
		e.ready = true
		if sf.Parent ~= nil then
			Pg.Index.refresh()
		end
	end)
	return f
end

function Pg.Index.refresh()
	local e = Pg.Index.e
	if not e or e.sf.Parent == nil then
		return
	end
	local snap = state.snapshot or {}
	local log = type(snap.log) == "table" and snap.log or {}
	local f = state.idx
	local shown, known = 0, 0
	local stage = M.stage()
	-- (phase 17) rarity per species = the best one caught, only when the snapshot carries it; the
	-- rarity filter exists only then (a species has no rarity to filter by otherwise)
	local bestKnown = G.bestMap() ~= nil
	local legacy = not bestKnown and not (Cash and type(Cash.baseFor) == "function") -- a server of before phase 17: species = rarity, as it was
	local filterOn = bestKnown or legacy
	if e.tierDd.Parent.Visible ~= filterOn then
		e.tierDd.Parent.Visible = filterOn
	end
	local wantTier = filterOn and f.tier or 0
	for _, t in ipairs(e.tiles) do
		local rec = t.rec
		local got = num(log[rec.id], 0) > 0
		local tier = nil
		if bestKnown then
			tier = got and G.bestTier(rec.id) or nil
		elseif legacy then
			tier = tierIndexOf(rec.tier)
		end
		t.tier = tier
		if t.shownTier ~= tier then
			t.shownTier = tier
			local tint = tier and TINT[tier] or NO_TIER
			t.fill.Color = tileSeq(tint, C.navy)
			t.ringLine.Color = tint
			t.kind.Text = tier and TIER_NAMES[tier] or (zoneNameOf(rec.zone) or "")
			t.kind.TextColor3 = tier and TINT[tier] or H(NO_TIER_HEX)
		end
		local vis = (f.zone == 0 or f.zone == ZONE_AT[rec.zone]) and (wantTier == 0 or wantTier == tier) and (not SV or SV.show(rec, snap))
		if vis and f.text ~= "" then
			local hay = (got and (rec.name .. " " .. tostring(rec.nickname or "")) or "???") .. " " .. (zoneNameOf(rec.zone) or "") .. " " .. (tier and TIER_NAMES[tier] or "") .. " " .. tostring(rec.number or "")
			vis = string.find(string.lower(hay), f.text, 1, true) ~= nil
		end
		if t.b.Visible ~= vis then
			t.b.Visible = vis
		end
		if vis then
			shown = shown + 1
			if got then
				known = known + 1
			end
		end
		if t.known ~= got or t.stage ~= stage then
			-- undiscovered: dark silhouette and "???" inside the same rarity frame
			t.known = got
			t.stage = stage
			t.name.Text = got and rec.name or "???"
			t.rate.Text = got and G.speciesRate(rec.id) or "" -- Common .. Secret base rates (Cash.baseFor)
			t.pic.ImageColor3 = got and WHITE or Color3.new(0, 0, 0)
			t.pic.ImageTransparency = got and 0 or 0.3
		end
	end
	setT(e.count, known .. " / " .. shown)
	e.none.Visible = e.ready and shown == 0
	setT(e.zoneDd, f.zone == 0 and "All waters" or (ZONES[f.zone] and ZONES[f.zone].name or "All waters"))
	setT(e.tierDd, wantTier == 0 and "All rarities" or (TIER_NAMES[wantTier] or "All rarities"))
	-- opened as the journal: exact odds per rarity, normal -> Perfect
	local j = HUD._luck(state.journal)
	local top = K.filtH + 26
	if j then
		local a, b = CatchMath.tierOdds(j.normal), CatchMath.tierOdds(j.perfect)
		-- the species is drawn first (1 in 6 of the waters, 1 in 9 with the phase 20 expansion on), then the rarity:
		local parts = { (legacy and "Odds now" or ("Any creature: 1 in " .. (SV and SV.perBiome(state.snapshot) or 6) .. "  •  Rarity now")) .. col("ffed60", " (Perfect)") .. ":" }
		for i = 1, math.min(#TINT_HEX, #a) do
			parts[#parts + 1] = col(TINT_HEX[i], fmtPercent(a[i])) .. col("ffed60", " (" .. fmtPercent(b[i]) .. ")")
		end
		setT(e.odds, table.concat(parts, "  "))
		top = top + 36
	end
	e.odds.Visible = j ~= nil
	e.sf.Position = O(6, top)
	e.sf.Size = P(1, -10, 1, -top - 4)
end

---- (the Tank panel lives in its own module, TankPanel: see openPanel) ----------------------

---- Gym: information and direction. The pull-up bar is bought AT the pull-up bar (cash, confirmed
---- there); the slam bar is a look that follows Strength. Nothing here buys or sends anything. ----
Pg.Gym = { title = "Pull-up bars", icon = "gym", h = function()
	return 870
end }

-- (phase 30, the Frontier-Gym kit) the five Beyond Cosmic pull-up bars have no slam look (the 15 slam
-- appearances stay as they are): their tile colours and model keys. Names, prices and gains come from
-- M.bars (the shared Strength module).
local FRONTIER_LOOK = {
	[16] = { pull = "Lantern Orchard", pullModel = "pull_16", accent = "FFAE52", alt = "C1443E" },
	[17] = { pull = "Thunder Hive", pullModel = "pull_17", accent = "FFBA3A", alt = "5855BC" },
	[18] = { pull = "Jade Carousel", pullModel = "pull_18", accent = "66D997", alt = "0E997A" },
	[19] = { pull = "Aurora Clockwork", pullModel = "pull_19", accent = "5BF2DB", alt = "A68BFF" },
	[20] = { pull = "Worldheart Bloom", pullModel = "pull_20", accent = "FF858E", alt = "A84151" },
}
local function gymLook(i)
	return LEVELS[i] or FRONTIER_LOOK[i] or {}
end

local function gymAction(i)
	local lv = gymLook(i)
	local gy, bar = G.gym(), M.bars[i]
	local pull = state.gymTab == "pull"
	local cur = pull and gy.id or (G.slam())
	play("tick")
	if i < cur then
		panelPop("You have outgrown this one")
	elseif not pull then
		panelPop(tostring(lv.slam) .. (i == cur and ("  •  " .. tostring(lv.impact)) or (": this look arrives by itself at " .. commas(num(lv.at, 0)) .. " Strength")))
	elseif i == cur then
		panelPop(gy.name .. " is your bar: +" .. commas(gy.str) .. " Strength per rep")
	else
		panelPop((bar and (tostring(bar.name) .. "  " .. M.money(bar.price) .. "  •  ") or "") .. (i == cur + 1 and "Buy it at your pull-up bar" or "Buy the bars before it first"))
	end
end

function Pg.Gym.build(parent)
	local f = fr(parent, { Name = "Gym", Size = S(1, 1) })
	local e = { tiles = {} }
	Pg.Gym.e = e
	-- left: the bar you own, what a rep gives, the next bar and its price. Right: the slam bar's look
	local card = banner(f, { name = "Bar", pos = O(13, 12), size = P(0.62, -19, 0, 172), h = 172, bg = "3a4ba0 1a2156", rot = 90 })
	e.pullPic = img(card.body, nil, { Position = O(14, 12), Size = O(140, 144) }, "P", H("2887fc"))
	local slam = banner(f, { name = "Slam", pos = P(0.62, 6, 0, 12), size = P(0.38, -19, 0, 172), h = 172, bg = "b0563c 4f1a33", rot = 90 })
	e.slamPic = img(slam.body, nil, { Position = O(12, 10), Size = P(1, -24, 0, 84), ScaleType = Enum.ScaleType.Crop }, "S", H("ff8e06"))
	e.slamName = txt(slam.body, { name = "Name", s = 26, pos = O(10, 96), size = P(1, -20, 0, 32), z = 4, fit = 12 })
	e.slamNext = txt(slam.body, { name = "Next", s = 19, c = C.gold, pos = O(10, 130), size = P(1, -20, 0, 26), z = 4, fit = 9 })
	txt(slam.body, { t = "SLAM BAR", s = 15, c = C.gold, ax = "L", pos = O(14, 8), size = O(160, 18), z = 5, st = 2.5 })
	e.card, e.slam = card, slam
	local info = fr(card.body, { Name = "Info", Position = O(166, 12), Size = P(1, -182, 1, -24), ZIndex = 4 })
	e.pair = txt(info, { name = "Name", s = 31, ax = "L", size = P(1, 0, 0, 38), fit = 14 })
	e.gain = txt(info, { name = "Gain", s = 22, ax = "L", c = H("b6ff59"), pos = O(0, 40), size = P(1, 0, 0, 30), fit = 11 })
	local pbar = fr(info, { Name = "Bar", BackgroundTransparency = 0, BackgroundColor3 = H("0b1030"), Position = O(0, 78), Size = P(1, 0, 0, 26) })
	corner(pbar, 13)
	stroke(pbar, 4, INK)
	e.fill = fr(pbar, { Name = "Fill", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = O(4, 4), Size = P(0, 0, 1, -8) })
	corner(e.fill, 9)
	grad(e.fill, 90, BG.lime)
	e.barText = txt(pbar, { s = 16, z = 4, st = 2.5 })
	e.next = txt(info, { name = "Next", s = 21, ax = "L", c = C.sky, rich = true, pos = O(0, 106), size = P(1, 0, 0, 42), fit = 10 })
	local sf = scroller(f, "Tiles")
	padding(sf, 6, 20, 14, 12)
	e.sf = sf
	e.grid = new("UIGridLayout", { CellPadding = O(14, 14), SortOrder = Enum.SortOrder.LayoutOrder }, sf)
	-- (phase 30) one tile per pull-up bar (20) or slam look (15), whichever list is longer; refresh shows
	-- the tiles of the open tab
	for i = 1, math.max(#LEVELS, #M.bars) do
		local lv = gymLook(i)
		local accent, alt = H(lv.accent or "5beeff"), H(lv.alt or "2887fc")
		local b = fr(sf, { Name = "Lv" .. i, BackgroundTransparency = 0, BackgroundColor3 = WHITE, LayoutOrder = i })
		corner(b, 17)
		new("UIGradient", { Rotation = 90, Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, accent), ColorSequenceKeypoint.new(0.62, alt), ColorSequenceKeypoint.new(1, alt:Lerp(H("1a1545"), 0.55)) }) }, b)
		local ring = fr(b, { Position = O(4, 4), Size = P(1, -8, 1, -8) })
		corner(ring, 13)
		txt(b, { t = "#" .. i, s = 22, c = H("fffb9e"), ax = "L", pos = O(11, 8), size = O(120, 26), z = 5 })
		local at = txt(b, { s = 18, c = H("fff4a3"), ax = "R", pos = P(1, -131, 0, 9), size = O(120, 24), z = 5 })
		local pill = fr(b, { BackgroundTransparency = 0.37, BackgroundColor3 = H("0b122d"), Position = O(10, 155), Size = P(1, -20, 0, 30), ZIndex = 4 })
		corner(pill, 10)
		local price = priceButton(b, { pos = P(0.5, 0, 1, -27), size = P(1, -20, 0, 40), h = 40, s = 22 })
		price.body.Activated:Connect(function()
			gymAction(i)
		end)
		e.tiles[i] = {
			frame = b, lv = lv, at = at, line = stroke(b, 4, INK), ring = stroke(ring, 3, WHITE, 0.27), price = price,
			pic = img(b, nil, { Position = O(10, 20), Size = P(1, -20, 0, 106) }, tostring(i), alt),
			name = txt(b, { s = 22, pos = O(6, 126), size = P(1, -12, 0, 28), z = 4, fit = 11 }),
			detail = txt(pill, { s = 19, c = H("b6ff59"), fit = 10, z = 5 }),
		}
	end
	return f
end

function Pg.Gym.refresh()
	local e = Pg.Gym.e
	local pull = state.gymTab == "pull"
	-- a narrow (portrait) panel: the cards stack, three tiles a row, a short title, no wallet
	local narrow = ui.panel.Size.X.Offset < 760
	if e.narrow ~= narrow then
		e.narrow = narrow
		local cols, top = narrow and 3 or K.gcols, narrow and 376 or 192
		e.card.f.Size = P(narrow and 1 or 0.62, narrow and -26 or -19, 0, 172)
		e.slam.f.Position = narrow and O(13, 192) or P(0.62, 6, 0, 12)
		e.slam.f.Size = P(narrow and 1 or 0.38, narrow and -26 or -19, 0, 172)
		e.sf.Position = O(0, top)
		e.sf.Size = P(1, 0, 1, -top)
		e.grid.CellSize = P(1 / cols, -14 * (cols - 1) / cols - 1, 0, 234)
		e.grid.FillDirectionMaxCells = cols
	end
	ui.wallet.Parent.Visible = not narrow
	setT(ui.panelTitle, narrow and "Gym" or (pull and "Pull-up bars" or "Slam bars"))
	ui.switchText.Text = pull and "Slam bars" or "Pull-up bars"
	local gy = G.gym()
	local tier, slamName, nextAt = G.slam()
	local nx = gy.next
	setImg(e.pullPic, "equip/" .. tostring(gymLook(gy.id).pullModel or string.format("pull_%02d", gy.id)))
	setT(e.pair, gy.name)
	setT(e.gain, "+" .. commas(gy.str) .. " Strength" .. (gy.exp and ("  /  +" .. commas(gy.exp) .. " XP") or "") .. " per rep")
	if nx and nx.price then
		setT(e.next, "Next: " .. col("ffed60", nx.name .. "  " .. M.short(nx.price)) .. "  •  Upgrade at your pull-up bar")
	else
		setT(e.next, gy.last and "You own the best bar. Training never stops!" or "Upgrade at your pull-up bar")
	end
	G.gymTick(coinsNow())
	setImg(e.slamPic, "equip/" .. tostring((LEVELS[tier] or {}).slamModel or string.format("slam_%02d", tier)))
	setT(e.slamName, slamName)
	setT(e.slamNext, nextAt and ("Next look at " .. commas(nextAt) .. " Strength") or "The mightiest look is yours")
	local cur = pull and gy.id or tier
	for i, t in ipairs(e.tiles) do
		local lv = t.lv
		local bar = M.bars[i]
		-- (phase 30) the pull-up tab lists every bar (20), the slam tab its 15 looks
		t.frame.Visible = (pull and (bar ~= nil or LEVELS[i] ~= nil and #M.bars == 0)) or ((not pull) and LEVELS[i] ~= nil)
		t.line.Color = i == cur and H("fff563") or INK
		t.ring.Transparency = i == cur and 0 or 0.27
		t.ring.Thickness = i == cur and 4 or 3
		setImg(t.pic, "equip/" .. tostring(pull and (lv.pullModel or string.format("pull_%02d", i)) or (lv.slamModel or string.format("slam_%02d", i))))
		t.pic.ScaleType = pull and Enum.ScaleType.Fit or Enum.ScaleType.Crop -- slam art is a wide bar: fill the width
		setT(t.name, tostring(pull and (bar and bar.name or lv.pull) or lv.slam))
		setT(t.at, (pull or i == 1) and "" or (fmtShort(num(lv.at, 0)) .. " STR"))
		setT(t.detail, pull and (bar and ("+" .. commas(bar.strength) .. " STR  +" .. commas(bar.xp) .. " XP") or "Pull-up bar") or tostring(lv.impact))
		t.detail.TextColor3 = pull and H("b6ff59") or C.sky
		if i == cur then
			setPrice(t.price, "on", pull and "YOUR BAR" or "EQUIPPED")
		elseif i < cur then
			setPrice(t.price, "owned", pull and "OWNED" or "UNLOCKED")
		elseif pull then
			setPrice(t.price, "locked", bar and M.money(bar.price) or "AT YOUR BAR")
		else
			setPrice(t.price, "info", fmtShort(num(lv.at, 0)) .. " STR")
		end
	end
end

-- Gym panel: the live balance towards the next bar's price. Display only: nothing is bought here.
function G.gymTick(balance)
	local e = Pg.Gym.e
	local gy = G.gym()
	local price = gy.next and gy.next.price
	if not e then
		return
	end
	local pr = gy.last and 1 or 0
	if price then
		pr = M.cmp(balance, price) >= 0 and 1 or clamp(M.approx(balance) / math.max(1, M.approx(price)), 0, 1)
	end
	e.fill.Size = P(pr, -8 * pr, 1, -8)
	setT(e.barText, price and (M.short(balance) .. " / " .. M.short(price)) or (gy.last and "Best bar owned" or ""))
end

---- open / close ----------------------------------------------------------------------
openPanel = function(name, arg)
	if name == "Tank" then
		-- the aquarium is its own screen (TankPanel, opened by the Controller): arg = nil | "replace"
		if ui.built and state.mode ~= "Show" and state.mode ~= "Charging" then
			endHold(false)
			closePanel()
			if hasCb("openTank") then
				fire("openTank", arg)
			else
				HUD.toast("The aquarium screen is not ready yet")
			end
		end
		return
	end
	local pg = Pg[name]
	if not ui.built or pg == nil or state.mode == "Show" or state.mode == "Charging" then
		return
	end
	endHold(false)
	closeDropdown()
	G.inspect(nil)
	if name == "Shop" and hasCb("openShop") then
		-- the Lucky Shop is its own screen (the Controller owns it); it replaces the old shop panel
		closePanel()
		fire("openShop", arg)
		return
	end
	loadIds()
	if name == "Index" and type(arg) == "number" then
		state.idx.zone = clamp(math.floor(arg), 0, #ZONES)
	elseif name == "Gym" and (arg == "pull" or arg == "slam") then
		state.gymTab = arg
	end
	if name ~= "Index" then
		state.journal = nil
	end
	state.panel = name
	for n, other in pairs(Pg) do
		if other.frame and other.frame.Parent == nil then
			other.frame = nil
		end
		if other.frame then
			other.frame.Visible = n == name
		end
	end
	if not pg.frame then
		pg.frame = pg.build(ui.content)
	end
	setT(ui.panelTitle, pg.title)
	setImg(ui.sticker, "ui/icon/" .. pg.icon)
	ui.switch.f.Visible = name == "Gym"
	ui.wallet.Parent.Visible = true
	ui.panelPop.Visible = false
	sizePanel()
	refreshPanel()
	if not ui.modal.Visible then
		ui.modal.Visible = true
		pop(ui.panelScale, 0.85 * K.zoom, 0.25, nil, K.zoom)
		blur(true)
	end
end

closePanel = function()
	if state.panel == nil then
		return
	end
	state.panel = nil
	state.journal = nil
	state.autoAt = os.clock() + 1
	if ui.built then
		ui.modal.Visible = false
		closeDropdown()
		G.inspect(nil)
		blur(false)
	end
end

refreshPanel = function()
	local pg = Pg[state.panel]
	if pg and pg.frame and ui.built then
		setT(ui.wallet, M.short(coinsNow()))
		pg.refresh()
	end
end

----------------------------------------------------------------------------------------
-- decision (Dock or Tank full / Release / Carry), bottom-centre in place of the big button
----------------------------------------------------------------------------------------
-- The next thing to buy with tank cash: the next Cosmic rank (an income upgrade; depth is never
-- sold), else nil. Read from snapshot.cosmic (hidden when it is missing or `enabled` is false).
-- -> { kind, action, title, name, price (canonical), need (missing requirement in words | nil),
--      ready (requirements met), canBuy (the server's word), buy }
function G.goal(snap)
	snap = type(snap) == "table" and snap or {}
	local co = type(snap.cosmic) == "table" and snap.cosmic or nil
	-- only once the player has landed in the Cosmic Ocean: a new player should not see it
	local nx = (co and co.enabled ~= false and type(co.next) == "table" and num(co.bestDepth, 0) >= 500000) and co.next or nil
	local price = nx and M.norm(nx.price)
	if nx and price then
		local stage = clamp(math.floor(num(nx.stage, num(co.stage, 0) + 1)), 1, 3)
		local roman = ({ "I", "II", "III" })[stage]
		local need = nil
		if nx.depthOk == false then
			need = "Land a slam at " .. commas(num(nx.needDepth, 0)) .. " m"
		end
		return {
			kind = "cosmic", action = "buyCosmic", title = "COSMIC RANK " .. roman, buy = "BUY RANK " .. roman,
			name = "x" .. commas(num(nx.multiplier, 10 ^ stage)) .. " Cosmic income",
			price = price, need = need, ready = nx.depthOk ~= false, canBuy = nx.canBuy == true,
		}
	end
	return nil
end

function B.decision()
	local f = fr(ui.root, { Name = "Decision", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, -62), Size = O(1100, 128), ZIndex = 20 })
	ui.decision = f
	-- the buttons sit in a box that layout() scales down on narrow (portrait) screens
	local box = fr(f, { Name = "Box", AnchorPoint = Vector2.new(0.5, 1), Position = S(0.5, 1), Size = P(1, 0, 0, 128) })
	ui.decisionBox = box
	ui.decisionFit = new("UIScale", nil, box)
	-- what the choice does: the replaced creature, the net change, the tank total and the time to the
	-- next purchase. Not scaled: on a narrow screen the card gets narrower and its lines shrink to fit.
	local info = fr(f, { Name = "Info", BackgroundTransparency = 0.1, BackgroundColor3 = H("11111e"), AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 0), Size = O(1040, 100), Visible = false })
	corner(info, 18)
	stroke(info, 4, H("0c0a13"))
	ui.decisionInfo = info
	ui.decisionInfoLines = {}
	for i = 1, 3 do
		ui.decisionInfoLines[i] = txt(info, { name = "L" .. i, s = 23, rich = true, pos = O(18, 9 + (i - 1) * 31), size = P(1, -36, 0, 30), fit = 10 })
	end
	ui.decisionRow = fr(box, { Name = "Row", AnchorPoint = Vector2.new(0.5, 1), Position = P(0.5, 0, 1, 0), Size = P(1, 0, 0, 128) })
	widget("decision", f)
end

local function clearDecision()
	for _, child in ipairs(ui.decisionRow:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	state.decisionButtons = {}
	state.decisionPrimary = nil
	state.decisionRelease = nil
	state.decisionCarry = nil
end

-- report exactly one decision, then lock the panel until decisionHide / the next decisionShow
local function choose(choice, slotIndex, chosen)
	if state.decisionLocked then
		return
	end
	state.decisionLocked = true
	for _, rec in ipairs(state.decisionButtons) do
		if rec ~= chosen and rec.button.Parent ~= nil then
			rec.grad.Color = cseq(BG.grey)
		end
	end
	if chosen then
		pop(chosen.scale, 1.12, 0.25)
	end
	play("click")
	fire("decision", choice, slotIndex)
	if choice == "Carry" then
		-- a Controller that does not know Carry leaves the bar up: give the buttons back
		local res = state.decisionResult
		task.delay(2.5, function()
			if ui.built and state.decisionLocked and state.decisionOpen and state.decisionResult == res then
				state.decisionLocked = false
				buildDecision()
			end
		end)
	end
end

local function decisionButton(x, w, bg, titleText, subText, key)
	local t = face(ui.decisionRow, { name = titleText, x = x, y = 0, w = w, h = 120, bg = bg, btn = true, shine = true, dots = true, drop = 8 })
	local rec = {
		button = t.body, scale = t.sc, grad = t.grad, bg = bg, titleText = titleText,
		title = txt(t.body, { t = titleText, s = 46, sh = true, pos = O(key and 52 or 12, 14), size = P(1, key and -104 or -24, 0, 54), z = 4, fit = 8 }),
		sub = txt(t.body, { t = subText, s = 22, c = C.cream, pos = O(16, 70), size = P(1, -32, 0, 30), z = 4, fit = 7 }),
	}
	if key then
		local chip = fr(t.body, { BackgroundTransparency = 0.21, BackgroundColor3 = H("23182b"), Position = O(14, 14), Size = O(34, 34), ZIndex = 5 })
		corner(chip, 6)
		txt(chip, { t = key, s = 22, c = H("fff9d6"), st = 0 })
	end
	table.insert(state.decisionButtons, rec)
	return rec
end

buildDecision = function()
	local result = state.decisionResult
	if not ui.built or type(result) ~= "table" then
		return
	end
	local snap = state.decisionSnapshot or state.snapshot or {}
	local slots = type(snap.slots) == "table" and snap.slots or {}
	clearDecision()
	state.decisionSig = decisionSignature(result, snap)
	-- every amount below is canonical cash (exact); only the time estimates are plain numbers
	local rate = M.creature(result.rate, result.speciesId, result.size, result.mutation, result.tierName or result.tier, result.yieldPct, result.catchMeters)
	local payout = M.norm(result.payout) or M.mul(rate, math.max(0, math.floor(num(T.releaseSeconds, 20))))
	local keys = UIS.KeyboardEnabled and not state.touch
	local firstEmpty = nil
	local sum = M.zero
	for i = 1, num(snap.capacity, T.slots or 8) do
		local s = slots[i]
		if type(s) == "table" then
			sum = M.add(sum, M.creature(s.rate, s.speciesId, s.size, s.mutation, s.tierName or s.tier, s.yieldPct, s.catchMeters))
		elseif firstEmpty == nil then
			firstEmpty = i
		end
	end
	local infoLines = {}
	-- DOCK (a free slot) or TANK FULL (the aquarium screen: pick the fish to replace), RELEASE, CARRY
	local mainW, relW, carW = 360, 290, 250
	local x = (1100 - (mainW + 20 + relW + 20 + carW)) / 2
	local rec, go
	if firstEmpty then
		-- the tank total before and after (the 2x cash pass doubles the sum once)
		local before = M.get(snap.rate)
		local boost = (type(snap.passes) == "table" and snap.passes.rich == true) and 2 or 1
		if M.cmp(sum, M.zero) > 0 then
			boost = (M.cmp(before, M.mul(sum, 2)) == 0) and 2 or ((M.cmp(before, sum) == 0) and 1 or boost)
		end
		local after = M.add(before, M.mul(rate, boost))
		infoLines[1] = "Dock it:  tank  " .. M.perSec(before) .. "  →  " .. col("70ff3b", M.perSec(after))
		-- time to the next purchase (the next Cosmic rank), before -> after docking
		local goal = G.goal(snap)
		if goal then
			local have = coinsNow()
			local text = "Next: " .. col("ffed60", "Cosmic rank " .. string.sub(goal.title, 13) .. "  " .. M.short(goal.price)) .. "   "
			local t0, t1 = M.secondsTo(have, before, goal.price), M.secondsTo(have, after, goal.price)
			if t0 == 0 then
				text = text .. col("70ff3b", "cash ready")
			else
				text = text .. M.time(t0) .. "  →  " .. col((t1 ~= nil and (t0 == nil or t1 < t0)) and "70ff3b" or "ffffff", M.time(t1))
			end
			infoLines[2] = text
		end
		rec = decisionButton(x, mainW, BG.lime, "DOCK", "Tank slot " .. firstEmpty .. "  •  " .. M.perSec(rate), keys and "1")
		go = function()
			choose("Dock", firstEmpty, rec)
		end
	else
		infoLines[1] = "Your tank is full  •  pick the fish to replace"
		rec = decisionButton(x, mainW, BG.gold, "TANK FULL", "choose a fish to replace", keys and "1")
		go = function()
			if not state.decisionLocked then
				play("click")
				pop(rec.scale, 1.08, 0.22)
				openPanel("Tank", "replace")
			end
		end
	end
	rec.button.Activated:Connect(go)
	state.decisionPrimary = go
	local rel = decisionButton(x + mainW + 20, relW, BG.red, "RELEASE", "+" .. M.short(payout), keys and "2")
	local function release()
		choose("Release", nil, rel)
	end
	rel.button.Activated:Connect(release)
	state.decisionRelease = release
	local car = decisionButton(x + mainW + relW + 40, carW, BG.blue, "CARRY", "walk it home", keys and "3")
	local function carry()
		choose("Carry", nil, car)
	end
	car.button.Activated:Connect(carry)
	state.decisionCarry = carry
	for i, l in ipairs(ui.decisionInfoLines) do
		l.Text = infoLines[i] or ""
		l.Visible = infoLines[i] ~= nil
	end
	state.decisionStack = { lines = #infoLines }
	G.stackDecision()
end

-- stack the decision: the info card on top, the (scaled) row of buttons under it
function G.stackDecision()
	local st = state.decisionStack
	if not st or not ui.built then
		return
	end
	local infoH = st.lines > 0 and (18 + st.lines * 31) or 0
	ui.decisionInfo.Visible = infoH > 0
	ui.decisionInfo.Size = O(math.min(940, (state.rootW or 1100) - 30), infoH) -- 940 = the button row
	ui.decision.Size = O(1100, (infoH > 0 and infoH + 10 or 0) + 128 * ui.decisionFit.Scale)
end

----------------------------------------------------------------------------------------
-- letters, starburst, level-up
----------------------------------------------------------------------------------------
local function buildLetterCells(name)
	for _, cell in ipairs(ui.letterCells) do
		cell.holder:Destroy()
	end
	ui.letterCells = {}
	state.lettersName = name
	state.lettersCount = 0
	state.lettersDone = false
	local upper = string.upper(name)
	local len = #upper
	local cellW = clamp(math.floor(1150 / math.max(1, len)), 22, 42)
	local size = clamp(math.floor(cellW * 1.2), 26, 56)
	local hidden = {}
	for i = 1, len do
		local ch = string.sub(upper, i, i)
		local isGap = ch == " "
		local holder = fr(ui.letters, { Size = O(isGap and math.floor(cellW * 0.6) or cellW, 76), LayoutOrder = i })
		local cell = { holder = holder, ch = ch }
		if not isGap then
			local l = txt(holder, { t = ch, s = size, anchor = VC, pos = S(0.5, 0.5), size = O(cellW + 20, 76) })
			cell.label = l
			cell.scale = new("UIScale", nil, l)
			if string.match(ch, "%w") ~= nil then
				l.Text = "_"
				l.TextColor3 = C.dim
				hidden[#hidden + 1] = i
			end
		end
		ui.letterCells[i] = cell
	end
	-- stable pseudo-random reveal order: same name -> same order
	local rng = Random.new(nameSeed(upper))
	for i = #hidden, 2, -1 do
		local j = rng:NextInteger(1, i)
		hidden[i], hidden[j] = hidden[j], hidden[i]
	end
	state.lettersOrder = hidden
end

local function starburst(color)
	state.raysGen = state.raysGen + 1
	local gen = state.raysGen
	local rays = ui.rays
	for _, r in ipairs(ui.rayList) do
		r.BackgroundColor3 = color
		r.BackgroundTransparency = 0.15
	end
	rays.Rotation = 0
	rays.Visible = true
	ui.raysScale.Scale = 0.15
	tween(ui.raysScale, 0.45, { Scale = 1 }, BACK, OUT)
	tween(rays, 2.4, { Rotation = 60 }, LINEAR)
	task.delay(1.2, function()
		if state.raysGen ~= gen then
			return
		end
		for _, r in ipairs(ui.rayList) do
			tween(r, 0.7, { BackgroundTransparency = 1 })
		end
		task.delay(0.75, function()
			if state.raysGen == gen then
				rays.Visible = false
			end
		end)
	end)
end

function B.levelUp()
	local f = fr(ui.root, { Name = "LevelUp", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1.2, 1.2), BackgroundTransparency = 0.5, BackgroundColor3 = H("060920"), ZIndex = 70, Visible = false })
	local rays = fr(f, { Name = "Rays", AnchorPoint = VC, Position = S(0.5, 0.47), Size = O(10, 10) })
	for i = 1, 9 do
		local r = fr(rays, { AnchorPoint = VC, Position = S(0.5, 0.5), Size = O(1700, 84), Rotation = (i - 1) * 20, BackgroundTransparency = 0.8, BackgroundColor3 = H("fff27d") })
		new("UIGradient", { Transparency = nseq({ 0, 1, 0.5, 0, 1, 1 }) }, r)
	end
	ui.levelRays = rays
	local box = fr(f, { Name = "Box", AnchorPoint = VC, Position = S(0.5, 0.5), Size = O(1300, 760) })
	ui.levelScale = new("UIScale", nil, box)
	ui.levelTitle = txt(box, { name = "Title", t = "NEW SLAM BAR!", s = 96, c = C.gold, sh = true, size = P(1, 0, 0, 110) })
	ui.levelIcon = img(box, nil, { AnchorPoint = VC, Position = P(0.5, 0, 0, 330), Size = O(860, 360), ScaleType = Enum.ScaleType.Crop }, "UP", H("ff8e06"))
	ui.levelName = txt(box, { name = "Name", s = 60, sh = true, pos = O(0, 548), size = P(1, 0, 0, 70) })
	ui.levelSub = txt(box, { name = "Impact", s = 34, rich = true, c = C.sky, pos = O(0, 628), size = P(1, 0, 0, 44) })
	ui.levelUp = f
end

-- the centre celebration (G.cheer): a bought pull-up bar or Cosmic rank, a new Strength level
function B.bought()
	local f = fr(ui.root, { Name = "Bought", AnchorPoint = VC, Position = S(0.5, 0.4), Size = O(1400, 300), ZIndex = 72, Visible = false })
	local rays = fr(f, { Name = "Rays", AnchorPoint = VC, Position = S(0.5, 0.45), Size = O(10, 10) })
	ui.boughtRayList = {}
	for i = 1, 9 do
		local r = fr(rays, { AnchorPoint = VC, Position = S(0.5, 0.5), Size = O(1300, 64), Rotation = (i - 1) * 20, BackgroundTransparency = 0.7, BackgroundColor3 = H("fff27d") })
		new("UIGradient", { Transparency = nseq({ 0, 1, 0.5, 0, 1, 1 }) }, r)
		ui.boughtRayList[i] = r
	end
	ui.boughtRays = rays
	local box = fr(f, { Name = "Box", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1, 1) })
	ui.boughtScale = new("UIScale", nil, box)
	ui.boughtTitle = txt(box, { name = "Title", s = 84, c = C.gold, sh = true, size = P(1, 0, 0, 100), st = 8, fit = 28 })
	ui.boughtName = txt(box, { name = "Name", s = 58, sh = true, pos = O(0, 110), size = P(1, 0, 0, 68), fit = 20 })
	ui.boughtSub = txt(box, { name = "Sub", s = 30, c = C.sky, pos = O(0, 190), size = P(1, 0, 0, 40), fit = 12 })
	ui.bought = f
end

----------------------------------------------------------------------------------------
-- per-frame update (never yields)
----------------------------------------------------------------------------------------
local function step(dt)
	local now = os.clock()

	if state.meterActive then
		Mt.live(now)
	elseif (state.stampShakeUntil or 0) > 0 then
		-- the PERFECT! stamp shakes for a moment after it lands
		local so = outer(ui.meterStamp)
		if now >= state.stampShakeUntil then
			state.stampShakeUntil = 0
			so.Position = ui.stampHome
			so.Rotation = -7
		elseif now >= (state.stampShakeFrom or 0) then
			local k = (state.stampShakeUntil - now) / 0.34
			so.Position = ui.stampHome + O(math.sin(now * 90) * 10 * k, math.cos(now * 77) * 8 * k)
			so.Rotation = -7 + math.sin(now * 83) * 3 * k
		end
	end

	-- luck pill: the number rolls, the pill pulses at each +0.25x
	if isOn("dive") then
		-- the number is alive: a shine sweeps across it, it shakes while it climbs and sways when it rests
		if ui.luckShine then
			ui.luckShine.Offset = Vector2.new(((now * 0.85) % 1) * 2.6 - 1.3, 0)
			if HUD.reducedMotion then
				ui.luckNum.Rotation = 0
				ui.luckNum.Position = ui.luckHome
			elseif math.abs(state.luckTarget - state.luckShown) > 0.02 then
				local amp = clamp(1.3 + state.luckShown * 0.05, 1.3, 3.4)
				ui.luckNum.Rotation = math.sin(now * 46) * amp
				ui.luckNum.Position = ui.luckHome + UDim2.fromOffset(math.sin(now * 61) * amp, math.cos(now * 53) * amp * 0.8)
			else
				ui.luckNum.Rotation = math.sin(now * 3.2) * 1.8
				ui.luckNum.Position = ui.luckHome
				if now - (state.luckIdlePop or 0) > 0.85 then
					state.luckIdlePop = now
					pop(ui.luckNumScale, 1.12, 0.32)
				end
			end
		end
		local target, shown = state.luckTarget, state.luckShown
		if shown ~= target then
			shown = shown + (target - shown) * clamp(dt * 16, 0, 1)
			if math.abs(target - shown) < 0.004 then
				shown = target
			end
			state.luckShown = shown
			local text = string.format("%.2fX", shown)
			if text ~= state.luckText then
				state.luckText = text
				ui.luckNum.Text = text
				luckPaint(state.zoneAccent or luckColor(shown))
			end
			-- every whole number the luck passes, the number pops out and back
			local wholeLuck = math.floor(shown)
			if wholeLuck > (state.luckWhole or 1) and not HUD.reducedMotion then
				ui.luckNumScale.Scale = 1.34
				tween(ui.luckNumScale, 0.2, { Scale = 1 }, BACK, OUT)
			end
			state.luckWhole = wholeLuck
			local stepIndex = math.floor(shown / 0.25 + 0.0001)
			if stepIndex > state.luckStep then
				state.luckStep = stepIndex
				local base = 1 + clamp((shown - 1) * 0.03, 0, 0.12)
				if HUD.reducedMotion then
					ui.pillScale.Scale = 1
				else
					ui.pillScale.Scale = base + 0.07
					tween(ui.pillScale, 0.18, { Scale = base })
				end
				if now - state.luckTickAt > 0.045 then
					state.luckTickAt = now
					play("tick", { pitch = 1 + clamp((shown - 1) * 0.3, 0, 1.5), volume = 0.8 })
				end
			elseif stepIndex < state.luckStep then
				state.luckStep = stepIndex
			end
		end
	end

	-- cash, at most 10 times a second: the exact live balance (Cash.settle on the last snapshot). After
	-- a jump the readout rolls up to it over a few ticks; ordinary income is simply followed.
	if now - (state.cashTickAt or 0) >= 0.1 then
		state.cashTickAt = now
		local target = coinsNow()
		local shown = state.coinShown
		if M.cmp(shown, target) < 0 and (state.rollLeft or 0) > 0 and not HUD.reducedMotion then
			state.rollLeft = state.rollLeft - 1
			local part = M.half(M.sub(target, shown))
			shown = (state.rollLeft == 0 or M.cmp(part, M.zero) <= 0) and target or M.add(shown, part)
		else
			state.rollLeft = 0
			shown = target
		end
		state.coinShown = shown
		local cashText = M.short(shown)
		if cashText ~= state.coinText then
			state.coinText = cashText
			ui.cash.Text = cashText
			if state.panel then
				ui.wallet.Text = cashText
			end
		end
		G.tickGoal(target)
		G.carry()
		if state.panel == "Gym" then
			G.gymTick(target)
		end
		G.fitRow(ui.cashRow, ui.cash, ui.rateText, ui.cashRowScale)
		G.fitRow(ui.strRow, ui.strength, ui.depth, ui.strRowScale)
	end

	-- strength roll-up and the level bar
	if state.strShown ~= state.strTarget then
		local d = state.strTarget - state.strShown
		if math.abs(d) < 1 or HUD.reducedMotion then
			state.strShown = state.strTarget
		else
			state.strShown = state.strShown + d * math.min(1, dt * 10)
		end
	end
	local strText = commas(math.floor(state.strShown + 0.5))
	if strText ~= state.strText then
		state.strText = strText
		ui.strength.Text = strText
	end

	-- world pops
	local cam = Workspace.CurrentCamera
	for _, p in ipairs(ui.pops) do
		if p.active then
			local t = (now - p.start) / POP_SECONDS
			if t >= 1 or cam == nil then
				p.active = false
				p.label.Visible = false
			else
				local v = cam:WorldToViewportPoint(p.world)
				if v.Z > 0 then
					local s = state.scale
					p.label.Position = O((v.X - (state.originX or 0)) / s, v.Y / s - 44 * (1 - (1 - t) * (1 - t)))
					local a = t > 0.45 and (t - 0.45) / 0.55 or 0
					p.label.TextTransparency = a
					p.line.Transparency = a
					p.label.Visible = true
				else
					p.label.Visible = false
				end
			end
		end
	end

	if not HUD.reducedMotion then
		if isOn("prompt") then
			ui.promptLabel.Position = O(0, math.sin(now * 3.2) * 3)
		end
		if ui.levelUp.Visible then
			ui.levelRays.Rotation = (now * 36) % 360
		end
		if ui.bought.Visible then
			ui.boughtRays.Rotation = (now * 30) % 360
		end
	end

	-- tags: the PRISMATIC rainbow drifts, the CELESTIAL sparkles twinkle
	if #ui.anim > 0 then
		local h0 = HUD.reducedMotion and 0 or (now * 0.3) % 1
		for i = #ui.anim, 1, -1 do
			local a = ui.anim[i]
			if a.o.Parent == nil then
				table.remove(ui.anim, i)
			elseif a.kind == "prism" then
				a.o.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(h0, 0.62, 1)),
					ColorSequenceKeypoint.new(0.33, Color3.fromHSV((h0 + 0.22) % 1, 0.62, 1)),
					ColorSequenceKeypoint.new(0.66, Color3.fromHSV((h0 + 0.44) % 1, 0.62, 1)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV((h0 + 0.66) % 1, 0.62, 1)),
				})
			else
				a.o.BackgroundTransparency = HUD.reducedMotion and 0.15 or (0.5 - 0.5 * math.sin(now * 5 + a.phase))
			end
		end
	end

	if now - state.idsAt > 3 then
		state.idsAt = now
		loadIds()
	end
end

----------------------------------------------------------------------------------------
-- build (and rebuild when the layout class changes)
----------------------------------------------------------------------------------------
local function classify()
	local size = ui.gui and ui.gui.AbsoluteSize or Vector2.new(0, 0)
	if size.X < 2 or size.Y < 2 then
		local cam = Workspace.CurrentCamera
		size = cam and cam.ViewportSize or Vector2.new(1600, 900)
	end
	local touch = UIS.TouchEnabled and not UIS.MouseEnabled
	local phone = size.Y <= 500 or (touch and math.min(size.X, size.Y) < 560)
	if ui.force then
		if ui.force.phone ~= nil then
			phone = ui.force.phone
		end
		if ui.force.touch ~= nil then
			touch = ui.force.touch
		end
	end
	return phone, touch
end

build = function()
	ui.built = false
	if ui.root then
		ui.root:Destroy()
	end
	for _, t in ipairs({ W, IMG, FB, SH }) do
		for k in pairs(t) do
			t[k] = nil
		end
	end
	ui.pops, ui.letterCells, ui.rayList, ui.wipeBubbles, ui.ddPop = {}, {}, {}, {}, nil
	ui.anim = {}
	for _, pg in pairs(Pg) do
		pg.frame = nil
		pg.e = nil
	end
	state.holdLook, state.lettersName, state.devZone = nil, nil, nil
	state.coinText, state.strText, state.luckText, state.depthText, state.zoneText = "", "", "", "", ""
	state.topSlot = nil
	setSizes()
	ui.root = fr(ui.gui, { Name = "Root", Size = S(1, 1) })
	ui.scale = new("UIScale", nil, ui.root)
	for _, name in ipairs({ "overlays", "rails", "stats", "luck", "action", "meter", "headline", "dive", "odds", "letters", "decision", "carry", "toast", "topRight", "dev", "panel", "levelUp", "bought" }) do
		B[name]()
	end
	ui.built = true
	ui.lift.body.InputBegan:Connect(function(input)
		beginHold(input, false)
	end)
	if state.prompt ~= nil then
		ui.promptLabel.Text = state.prompt
	end
	layout()
	refreshToggles()
	applySnapshot()
	state.carryText = nil
	G.carry()
	applyMode()
	if state.mode == "Decision" and state.decisionOpen and type(state.decisionResult) == "table" then
		buildDecision()
		show(W.decision, true, true)
	end
	local panel = state.panel
	if panel then
		state.panel = nil
		openPanel(panel)
	end
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
local function connectGlobal()
	local conns = ui.conns
	conns[#conns + 1] = UIS.InputEnded:Connect(onInputEnded)
	conns[#conns + 1] = UIS.TouchEnded:Connect(onInputEnded)
	conns[#conns + 1] = UIS.InputBegan:Connect(onKeyBegan)
	conns[#conns + 1] = UIS.WindowFocusReleased:Connect(function()
		endHold(false)
	end)
	local camConn = nil
	local function hookCamera()
		if camConn then
			camConn:Disconnect()
			camConn = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
		end
		layout()
	end
	conns[#conns + 1] = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hookCamera)
	conns[#conns + 1] = ui.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	hookCamera()
	conns[#conns + 1] = RunService.RenderStepped:Connect(function(dt)
		if not ui.built then
			return
		end
		local ok, err = pcall(step, dt)
		if not ok and not state.stepWarned then
			state.stepWarned = true
			warn("[OceanHUD] frame update failed: " .. tostring(err))
		end
	end)
end

function HUD.init()
	if ui.built or ui.building then
		return
	end
	ui.building = true
	local player = Players.LocalPlayer
	local playerGui = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui")
	local old = playerGui:FindFirstChild("OceanHUD")
	if old then
		old:Destroy()
	end
	local gui = new("ScreenGui", { Name = "OceanHUD", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 10 }, nil)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	pcall(function()
		gui.ClipToDeviceSafeArea = false
	end)
	ui.gui = gui
	gui.Parent = playerGui
	loadIds()
	state.phone, state.touch = classify()
	build()
	ui.building = false
	connectGlobal()
end

function HUD.isHolding()
	return state.holdInput ~= nil
end

function HUD.setSnapshot(snapshot)
	if type(snapshot) ~= "table" then
		return
	end
	local before = coinsNow()
	state.snapshot = snapshot
	-- coins / rate arrive as digit strings (or numbers from an older server): normalised once, here
	state.coins = M.get(snapshot.coins)
	state.milli = clamp(math.floor(num(snapshot.milli, 0)), 0, 999)
	state.rate = M.get(snapshot.rate)
	state.coinsAt = os.clock()
	state.cashTickAt = 0
	if not ui.built then
		return
	end
	-- a jump (a release, a cash pack): pop the readout and roll up to the new balance
	if M.cmp(state.coins, M.add(before, M.add(M.mul(state.rate, 2), M.get(5)))) > 0 then
		state.rollLeft = 6
		if isOn("stats") then
			pop(ui.cashScale, 1.3, 0.3)
		end
	end
	applySnapshot()
end

function HUD.setMode(mode)
	if mode ~= "Idle" and mode ~= "Charging" and mode ~= "Show" and mode ~= "Decision" then
		return
	end
	local previous = state.mode
	state.mode = mode
	if mode ~= previous then
		state.diveClosed = false
		state.oddsClosed = false
		state.lettersClosed = false
		state.oddsWaitAt = nil
	end
	if not ui.built then
		return
	end
	if mode == "Idle" or mode == "Charging" then
		-- a clean top slot: no stale dive widgets
		state.surfacing = false
		state.card = nil
		state.topSlot = nil
		show(W.dive, false)
		show(W.callout, false)
		show(W.odds, false)
		show(W.letters, false)
		ui.stamp.Visible = false
		ui.lucky.Visible = false
		ui.rays.Visible = false
	end
	if mode == "Charging" then
		HUD.decisionHide()
		if previous ~= "Charging" and not state.meterActive then
			HUD.meterBegin() -- Charging always shows the meter
		end
	elseif previous == "Charging" and state.meterActive then
		-- the charge ended without meterEnd (cancelled): put the meter away at once
		state.meterActive = false
		state.meterGen = state.meterGen + 1
		show(W.meter, false, true)
	end
	applyMode()
end

function HUD.setPrompt(text)
	if text ~= nil then
		text = tostring(text)
		if text == "" then
			text = nil
		end
	end
	local changed = text ~= state.prompt
	state.prompt = text
	G.bar()
	if not ui.built then
		return
	end
	if text ~= nil then
		ui.promptLabel.Text = text
	end
	refreshTop()
	refreshAction()
	if changed and text ~= nil and isOn("prompt") then
		pop(W.prompt.sc, 1.12, 0.22)
	end
end

function HUD.setLiftEnabled(enabled)
	state.liftEnabled = enabled and true or false
	G.bar()
	refreshAction()
end

local function contextChanged()
	if not ui.built then
		return
	end
	if state.holdInput ~= nil and context() ~= "lift" then
		endHold(true)
	end
	applyMode()
end

-- training is the pull-up bar's own screen: kept so that older callers never error, no effect
function HUD.setTrainVisible() end
function HUD.setAutoTrain() end

-- see the header: acts on a change only; context() and applyMode() apply it while the mode is Idle
function HUD.setGymOpen(open)
	open = open and true or false
	if state.gymOpen ~= open then
		state.gymOpen = open
		contextChanged()
	end
end

function HUD.setContext(ctx)
	if ctx ~= "lift" and ctx ~= "train" and ctx ~= "none" then
		ctx = nil
	end
	state.context = ctx
	contextChanged()
end

function HUD.setAuto(on)
	state.autoLift = on and true or false
	state.autoAt = os.clock() + 0.25
	applyMode() -- (the AUTO tile, or the AUTO ON tile while LIFT is away)
end

function HUD.setStudio(enabled)
	state.studio = enabled and true or false
	if ui.built then
		show(W.dev, state.studio and state.mode ~= "Show")
	end
end

function HUD.openPanel(name, arg)
	openPanel(name, arg)
end

-- info = { name, tierName, tier, rate, seconds } shows the carrying strip, nil (or junk) hides it
function HUD.setCarrying(info)
	if type(info) ~= "table" then
		info = nil
	end
	state.carrying = info
	if info then
		-- carried away: "at the bar" starts again from what the Controller says next
		state.prompt, state.barOn = nil, false
	end
	local sec = info and num(info.seconds, nil)
	state.carryEnd = sec and (os.clock() + math.max(0, sec)) or nil
	state.carryText = nil
	if ui.built then
		G.carry()
		applyMode()
	end
end

function HUD.closePanel()
	closePanel()
end

function HUD.isPanelOpen()
	return state.panel ~= nil
end

---- meter ---------------------------------------------------------------------------------
-- t0 (optional) = the os.clock() value the lift started at, so the marker is in step with the
-- Controller's own clock. The marker runs until meterEnd or a mode change away from Charging.
function HUD.meterBegin(t0)
	if not ui.built then
		return
	end
	local now = os.clock()
	local start = num(t0, now)
	if start > now or now - start > 3 then
		start = now
	end
	state.meterGen = state.meterGen + 1
	state.meterActive = true
	state.meterStart = start
	Mt.reset()
	Mt.set(Mt.at((now - start) * 1000), (now - start) * 1000)
	show(W.meter, true)
	refreshTop()
	refreshAction(true)
end

-- grade = "Perfect" | "Good" | "Tap" (decided by the Controller; worked out here only when missing).
-- Plays the feedback where the marker stopped and puts the meter away about 0.6 s later.
function HUD.meterEnd(heldMs, grade)
	if not ui.built then
		return
	end
	local now = os.clock()
	local wasActive = state.meterActive
	local held = math.max(0, num(heldMs, wasActive and (now - state.meterStart) * 1000 or 0))
	state.meterActive = false
	state.meterGen = state.meterGen + 1
	local gen = state.meterGen
	if grade ~= "Perfect" and grade ~= "Good" and grade ~= "Tap" then
		local ok, perfect = pcall(CatchMath.isPerfect, held)
		grade = (ok and perfect == true and "Perfect") or (held < 150 and "Tap") or "Good"
	end
	if grade == "Tap" and held < 60 then
		-- a cancelled charge: nothing to show, put the meter away at once
		show(W.meter, false, true)
		refreshTop()
		return
	end
	if not wasActive then
		Mt.reset() -- meterEnd without meterBegin: show a clean meter for the feedback
	end
	local p = Mt.at(held)
	if grade == "Perfect" and p < Mt.from then
		p = Mt.from + (1 - Mt.from) * 0.2 -- the two clocks round differently: the stamp and the marker must agree
	end
	-- the marker freezes where it stopped
	Mt.set(p, nil)
	state.meterInBand = false
	state.stampShakeUntil = 0
	ui.meterBox.Position = S(0.5, 0.5)
	ui.meterPunch.Scale = 1
	ui.meterCap.Visible = false
	show(W.meter, true)
	local calm = HUD.reducedMotion
	local stamp = ui.meterStamp
	local so = outer(stamp)
	local function stampLook(text, size, color)
		setT(stamp, text)
		stamp.TextSize = size
		so.TextSize = size
		stamp.TextColor3 = color
		for _, o in ipairs({ stamp, so }) do
			o.TextTransparency = 0
			local line = o:FindFirstChildOfClass("UIStroke")
			if line then
				line.Transparency = 0
			end
		end
		so.Position = ui.stampHome
		so.Rotation = -7
		so.Visible = true
	end
	if grade == "Perfect" then
		-- the payoff: the bar is lit gold for a beat, the green zone bursts, the stamp slams in
		ui.meterFill.Size = P(1, -2 * Mt.pad, 0, Mt.inner)
		ui.meterRamp.Color = cseq("fffcc4 ffe04a@.35 ffab0f@.8 ff8a06")
		ui.zoneFlash.BackgroundTransparency = 0.45
		ui.zoneHalo.BackgroundTransparency = 0.3
		ui.zoneHaloScale.Scale = 1.15
		for i, g in ipairs(ui.meterGlow) do
			g.BackgroundColor3 = C.gold
			g.BackgroundTransparency = i == 1 and 0.74 or 0.5
		end
		ui.markerBar.BackgroundColor3 = H("d6ffbf")
		ui.markerGlow.BackgroundColor3 = C.mint
		ui.markerGlow.BackgroundTransparency = 0.35
		stampLook("PERFECT!", 88, C.gold)
		ui.meterSub.Text = fmtMult(Mt.luck) .. "x LUCK"
		ui.meterSub.Visible = true
		play("perfect")
		if calm then
			-- reduced motion: no punch, no flash, no shake; the stamp fades in
			ui.markerScale.Scale = 1.18
			ui.meterStampScale.Scale = 1
			Mt.fade(stamp, 0.18)
			Mt.fade(ui.meterSub, 0.18)
		else
			ui.markerScale.Scale = 1.9 -- the marker locks with a punch
			Mt.tween(ui.markerScale, 0.28, { Scale = 1.18 }, BACK, OUT)
			ui.meterPunch.Scale = 1.14
			Mt.tween(ui.meterPunch, 0.3, { Scale = 1 }, BACK, OUT)
			ui.meterWhite.BackgroundTransparency = 0 -- a white flash of the bar
			Mt.tween(ui.meterWhite, 0.32, { BackgroundTransparency = 1 })
			ui.ring.Visible = true -- the green zone bursts: an expanding ring and sparks
			ui.ringScale.Scale = 1
			ui.ringLine.Transparency = 0
			Mt.tween(ui.ringScale, 0.5, { Scale = 3.4 })
			Mt.tween(ui.ringLine, 0.5, { Transparency = 1 }, QUAD, IN)
			local cy = Mt.pad + Mt.zone / 2
			for i, s in ipairs(ui.sparks) do
				local a = (i / #ui.sparks) * math.pi * 2 + 0.3
				local dist = 170 + (i % 4) * 46
				s.Position = P(0.5, 0, 0, cy)
				s.Size = O(18, 18)
				s.BackgroundTransparency = 0
				s.Visible = true
				Mt.tween(s, 0.55, { Position = P(0.5, math.cos(a) * dist, 0, cy + math.sin(a) * dist * 0.8), Size = O(5, 5), BackgroundTransparency = 1 })
			end
			ui.meterStampScale.Scale = 2.8 -- the stamp slams in, then shakes (step)
			Mt.tween(ui.meterStampScale, 0.18, { Scale = 1 }, QUAD, IN)
			state.stampShakeFrom = now + 0.18
			state.stampShakeUntil = now + 0.52
		end
	else
		-- a miss ("Good" or "Tap"): a smaller, neutral word and a quick dim
		ui.markerBar.BackgroundColor3 = WHITE
		ui.markerScale.Scale = 1
		ui.zoneFlash.BackgroundTransparency = 1
		ui.zoneHalo.BackgroundTransparency = 0.92
		ui.zoneHaloScale.Scale = 1
		stampLook("GOOD", 54, H("dfe6ff"))
		ui.meterSub.Visible = false
		play("click")
		Mt.tween(ui.meterDim, 0.14, { BackgroundTransparency = 0.5 })
		if calm then
			ui.meterStampScale.Scale = 1
			Mt.fade(stamp, 0.15)
		else
			pop(ui.meterStampScale, 1.35, 0.22)
		end
	end
	task.delay(ui.preview and 40 or (grade == "Perfect" and 0.75 or 0.6), function()
		if state.meterGen == gen and ui.built then
			show(W.meter, false)
			refreshTop()
		end
	end)
end

---- dive: luck pill -----------------------------------------------------------------------
local function setRibbon(name, pulse)
	local changed = name ~= nil and name ~= state.zoneText
	if changed then
		state.zoneText = name
	end
	ui.ribbonText.Text = state.zoneText .. "  •  " .. col("8af7ff", state.depthText)
	if changed and pulse then
		pop(ui.ribbonScale, 1.25, 0.3)
	end
end

local function hideDiveExtras()
	ui.stamp.Visible = false
	state.calloutGen = state.calloutGen + 1
	show(W.callout, false)
end

local function claimDive()
	if state.topSlot == nil and not state.diveClosed then
		state.topSlot = "dive"
		show(W.dive, true)
		refreshTop()
	end
end

-- the AUTO ON tile sits on the right edge, where the depth meter goes: make room while it is up
local function gaugeRoom(on)
	if not (W.autoOn and W.autoOn.f and ui.scale) then
		return
	end
	local shift = on and (138 / math.max(0.3, ui.scale.Scale)) or 0 -- the meter is 124 px wide, +margin
	if (state.gaugeShift or 0) == shift then
		return
	end
	state.gaugeShift = shift
	local p = W.autoOn.f.Position
	tween(W.autoOn.f, 0.3, { Position = P(1, -84.5 - shift, p.Y.Scale, p.Y.Offset) }, BACK, OUT, on and 0 or 1.4)
end

function HUD.diveBegin()
	if not ui.built then
		return
	end
	gaugeRoom(true)
	state.topSlot = "dive"
	state.diveClosed = false
	state.oddsClosed = false
	state.lettersClosed = false
	state.oddsWaitAt = nil
	state.surfacing = false
	state.luckTarget, state.luckShown, state.luckRaw, state.luckStep = 1, 1, 1, 4
	state.luckText = "1.00X"
	state.luckWhole = 1
	state.perfectMult = 1
	state.perfectStamped = false
	state.diveDepth = 0
	state.depthText = "0 m"
	ui.luckNum.Text = "1.00X"
	luckPaint(WHITE)
	ui.luckNum.Rotation = 0
	ui.luckNum.Position = ui.luckHome
	ui.luckNumScale.Scale = 1
	ui.pillScale.Scale = 1
	hideDiveExtras()
	state.zoneText = ""
	setRibbon(zoneNameOf(type(state.snapshot) == "table" and state.snapshot.zone or nil) or (ZONES[1] and ZONES[1].name) or "Shallows", false)
	show(W.odds, false)
	if isOn("dive") then
		pop(ui.pillScale, 1.15, 0.25)
	else
		show(W.dive, true)
	end
	refreshTop()
	gauge("begin", state.snapshot)
end

-- exact == true: `luck` is the very number to show (the Controller folded Perfect in itself)
function HUD.diveSet(depth, luck, zoneName, accent, exact)
	if not ui.built then
		return
	end
	state.luckExact = exact == true
	claimDive() -- diveSet before diveBegin: just show the pill
	local d = math.max(0, num(depth, state.diveDepth))
	state.diveDepth = d
	gauge("set", d)
	local raw = math.max(0, num(luck, state.luckRaw))
	state.luckRaw = raw
	-- optional zone colour for the luck number (it changes as the dive passes each zone)
	state.zoneAccent = typeof(accent) == "Color3" and accent or nil
	local mult = 1
	if not state.luckExact and state.perfectMult ~= 1 and not perfectIncluded(d, raw, state.perfectMult) then
		mult = state.perfectMult
	end
	state.luckTarget = raw * mult
	local depthText = commas(d + 0.5) .. " m"
	local zone = zoneNameOf(zoneName)
	if depthText ~= state.depthText or (zone ~= nil and zone ~= state.zoneText) then
		state.depthText = depthText
		setRibbon(zone, true)
	end
end

function HUD.divePerfect(multiplier)
	if not ui.built then
		return
	end
	local mult = num(multiplier, T.meter.perfectLuck)
	if mult <= 0 then
		mult = 1
	end
	claimDive()
	-- bump the number (unless the Controller already folds the multiplier into diveSet)
	state.perfectMult = mult
	state.luckTarget = (state.luckExact or perfectIncluded(state.diveDepth, state.luckRaw, mult)) and state.luckRaw or state.luckRaw * mult
	if state.perfectStamped then
		return
	end
	state.perfectStamped = true
	ui.stamp.Text = "PERFECT x" .. fmtMult(mult)
	ui.stamp.Visible = true
	if HUD.reducedMotion then
		ui.stampScale.Scale = 1
	else
		ui.stampScale.Scale = 2.2
		tween(ui.stampScale, 0.38, { Scale = 1 }, Enum.EasingStyle.Bounce, OUT)
		ui.pillScale.Scale = 1.2
		tween(ui.pillScale, 0.3, { Scale = 1 }, BACK, OUT, 0.12)
	end
	play("perfect", { pitch = 1.2, volume = 0.7 })
end

function HUD.diveGate(kind, zoneName)
	if not ui.built then
		return
	end
	local name = zoneNameOf(zoneName)
	if kind == "nearMiss" then
		if name == nil then
			local gate = Config.nextGate and Config.nextGate(state.diveDepth)
			name = gate and gate.name or "the next zone"
		end
		state.calloutGen = state.calloutGen + 1
		local gen = state.calloutGen
		ui.calloutTitle.Text = "SO CLOSE!"
		ui.calloutBody.Text = "A little more Strength reaches " .. name
		claimDive()
		if isOn("callout") then
			pop(W.callout.sc, 1.12, 0.2)
		else
			show(W.callout, true)
		end
		play("deny", { pitch = 1.3 })
		task.delay(2.4, function()
			if state.calloutGen == gen then
				show(W.callout, false)
			end
		end)
	elseif kind == "break" then
		if name ~= nil then
			state.zoneText = ""
			setRibbon(name, false)
		end
		pop(ui.ribbonScale, 1.6, 0.4, ELASTIC)
		HUD.flash(C.sky, 0.25)
		play("perfect", { pitch = 0.9, volume = 0.6 })
	elseif kind == "ripple" then
		pop(ui.ribbonScale, 1.12, 0.2)
	end
end

function HUD.diveEnd()
	if not ui.built then
		return
	end
	if state.topSlot == "dive" then
		state.topSlot = nil
	end
	state.diveClosed = true
	hideDiveExtras()
	show(W.dive, false)
	refreshTop()
	gauge("finish")
	gaugeRoom(false)
end

---- odds counter + letter-by-letter name ------------------------------------------------
function HUD.oddsBegin()
	if not ui.built then
		return
	end
	state.surfacing = true
	state.oddsWaitAt = nil
	if state.topSlot == "odds" and isOn("odds") and not state.oddsFinal then
		return -- already counting: keep the current number
	end
	state.topSlot = "odds"
	state.diveClosed = true
	state.oddsClosed = false
	state.lettersClosed = false
	state.oddsN = 1
	state.oddsFinal = false
	state.raysGen = state.raysGen + 1
	gauge("finish")
	gaugeRoom(false)
	ui.oddsNum.Text = "1 in 1"
	ui.oddsNum.TextColor3 = WHITE
	ui.oddsNum.Position = P(0.5, 0, 0, 46)
	ui.rays.Position = P(0.5, 0, 0, 46)
	ui.rays.Visible = false
	ui.lucky.Visible = false
	hideDiveExtras()
	show(W.dive, false)
	if isOn("odds") then
		pop(ui.oddsNumScale, 1.2, 0.2)
	else
		show(W.odds, true)
	end
	refreshTop()
end

function HUD.oddsSet(n, isFinal, tier)
	if not ui.built or state.oddsClosed then
		return
	end
	if state.topSlot ~= "odds" or not isOn("odds") then
		if state.topSlot == "dive" and not isFinal then
			-- the luck pill still owns the top slot: give the Controller a moment to call oddsBegin
			local t0 = os.clock()
			state.oddsWaitAt = state.oddsWaitAt or t0
			if t0 - state.oddsWaitAt < 0.4 then
				return
			end
		end
		HUD.oddsBegin()
	end
	local value = math.max(1, math.floor(num(n, state.oddsN) + 0.5))
	-- (phase 17) the final number is the odds of exactly this copy (Result.oddsN through DiveShow):
	-- (phase 25) always whole, never "1 in 1" above 1 (the server's own rule, CatchMath.oddsText)
	local finalText = "1 in " .. commas((value < 2 and num(n, 1) > 1) and 2 or value)
	local t = num(tier, nil)
	if t ~= nil then
		t = clamp(math.floor(t + 0.5), 1, #TINT)
		state.lastTier = t
	else
		t = state.lastTier or 1
	end
	local now = os.clock()
	if value ~= state.oddsN then
		state.oddsN = value
		ui.oddsNum.Text = "1 in " .. commas(value)
		if not isFinal then
			pop(ui.oddsNumScale, 1.14, 0.14)
			if now - state.oddsTickAt > 0.04 then
				state.oddsTickAt = now
				play("tick", { pitch = 1 + math.min(1, math.log10(value) / 3) })
			end
		end
	end
	if isFinal and not state.oddsFinal then
		state.oddsFinal = true
		local color = tierColor(t)
		ui.oddsNum.Text = finalText
		ui.oddsNum.TextColor3 = color
		play("reveal")
		local lucky = t >= 3
		if lucky then
			ui.lucky.Text = t >= 5 and "SUPER LUCKY!" or "LUCKY!"
			ui.lucky.TextSize = t >= 5 and 46 or 40
			ui.lucky.TextColor3 = color
			ui.lucky.TextTransparency = 0
			ui.luckyLine.Transparency = 0
			ui.lucky.Visible = true
		end
		local numberPos = P(0.5, 0, 0, lucky and 96 or 46)
		ui.rays.Position = numberPos
		if HUD.reducedMotion then
			ui.oddsNum.Position = numberPos
			ui.oddsNumScale.Scale = 1
			ui.luckyScale.Scale = 1
		else
			tween(ui.oddsNum, 0.22, { Position = numberPos }, BACK, OUT)
			pop(ui.oddsNumScale, 1.7, 0.5, ELASTIC)
			starburst(color)
			if lucky then
				pop(ui.luckyScale, t >= 5 and 3 or 2.2, 0.5, ELASTIC)
			end
		end
	end
end

function HUD.lettersSet(name, fraction, tier)
	if not ui.built or name == nil or state.lettersClosed then
		return
	end
	if tierIndexOf(tier) then
		state.lastTier = tierIndexOf(tier) -- (phase 17) the COPY's rarity, when the caller passes it
	end
	name = tostring(name)
	if name == "" then
		return
	end
	local f = clamp(num(fraction, 0), 0, 1)
	if name ~= state.lettersName then
		buildLetterCells(name)
	end
	show(W.letters, true)
	local order = state.lettersOrder
	local total = #order
	local want = f >= 1 and total or math.floor(f * total + 0.0001)
	local have = state.lettersCount
	if want < have then
		-- the fraction went backwards (a new run with the same name): blank the letters again
		for k = 1, total do
			local cell = ui.letterCells[order[k]]
			if cell and cell.label then
				cell.label.Text = "_"
				cell.label.TextColor3 = C.dim
			end
		end
		have = 0
		state.lettersCount = 0
		state.lettersDone = false
	end
	if want > have then
		local sounds = 0
		for k = have + 1, want do
			local cell = ui.letterCells[order[k]]
			if cell and cell.label then
				cell.label.Text = cell.ch
				cell.label.TextColor3 = WHITE
				pop(cell.scale, 1.7, 0.22)
				if sounds < 2 then
					sounds = sounds + 1
					play("letter", { pitch = 1 + 0.5 * (k / math.max(1, total)) })
				end
			end
		end
		state.lettersCount = want
	end
	if want >= total and not state.lettersDone then
		-- complete: the whole name pops in the rarity colour
		state.lettersDone = true
		-- (phase 17) the rarity of THIS copy (lettersSet's tier, else the one oddsSet was given):
		-- never the species'
		local color = tierColor(state.lastTier)
		for _, cell in ipairs(ui.letterCells) do
			if cell.label then
				cell.label.TextColor3 = color
			end
		end
		pop(W.letters.sc, 1.3, 0.45, ELASTIC)
	end
end

function HUD.oddsEnd()
	if not ui.built then
		return
	end
	if state.topSlot == "odds" then
		state.topSlot = nil
	end
	state.diveClosed = true
	state.oddsClosed = true
	state.lettersClosed = true
	state.oddsWaitAt = nil
	state.raysGen = state.raysGen + 1
	ui.rays.Visible = false
	ui.lucky.Visible = false
	show(W.odds, false)
	show(W.letters, false)
	refreshTop()
end

---- reveal (top-centre name + "Rarity • Zone") and decision ---------------------------------
function HUD.revealCard(info)
	if not ui.built then
		return
	end
	if type(info) ~= "table" then
		info = {}
	end
	local tier = tierIndexOf(info.tier) or tierIndexOf(info.tierName) or state.lastTier or 1 -- the copy's rolled rarity
	state.lastTier = tier
	local name = tostring(info.name or "?")
	local rec = (info.speciesId and speciesOf(info.speciesId)) or BY_NAME[string.upper(name)]
	local _, _, zone = zoneState()
	local oneIn = num(info.oneIn, nil)
	state.card = {
		name = name, tier = tier, tierName = TIER_NAMES[tier] or tostring(info.tierName or ""),
		zone = zoneNameOf(info.zoneName or info.zone or (rec and rec.zone)) or tostring(zone.name or ""),
		rate = M.creature(info.rate, info.speciesId or (rec and rec.id), info.size, info.mutation, tier, info.yieldPct, info.catchMeters),
		oneIn = (oneIn ~= nil and oneIn >= 1) and math.floor(oneIn + 0.5) or nil,
		oddsText = (type(info.oddsText) == "string" and info.oddsText ~= "") and info.oddsText or nil, -- (phase 16) the server's odds of this exact fish: the same line the catch reveal shows
		size = info.size, mutation = info.mutation,
		perfect = info.perfect == true, isNew = info.isNew == true, bait = G.used(info),
	}
	-- the name replaces the letters, the luck pill and the odds counter
	state.lettersClosed = true
	state.topSlot = nil
	show(W.letters, false)
	show(W.dive, false)
	show(W.odds, false)
	refreshTop()
	pop(ui.titleScale, 1.4, 0.5, ELASTIC)
	if info.isNew == true then
		pop(ui.badge.sc, 2.2, 0.45)
	end
end

function HUD.hideCard()
	state.card = nil
	refreshTop()
end

function HUD.decisionShow(result, snapshot)
	if not ui.built or type(result) ~= "table" then
		return
	end
	state.decisionResult = result
	state.decisionSnapshot = type(snapshot) == "table" and snapshot or state.snapshot
	state.decisionLocked = false
	state.decisionOpen = true
	if state.card then
		state.card.bait = G.used(result) or state.card.bait
	end
	state.lettersClosed = true
	show(W.letters, false)
	buildDecision()
	show(W.decision, true)
	refreshTop()
end

function HUD.decisionHide()
	state.decisionOpen = false
	if not ui.built then
		return
	end
	show(W.decision, false)
	refreshTop()
end

---- screen effects ------------------------------------------------------------------------
function HUD.flash(color, seconds)
	if not ui.built then
		return
	end
	local duration = clamp(num(seconds, 0.15), 0.03, 3)
	state.flashGen = state.flashGen + 1
	local gen = state.flashGen
	local f = ui.flash
	f.BackgroundColor3 = typeof(color) == "Color3" and color or WHITE
	f.BackgroundTransparency = HUD.reducedMotion and 0.7 or 0.2
	f.Visible = true
	tween(f, duration, { BackgroundTransparency = 1 })
	task.delay(duration + 0.03, function()
		if state.flashGen == gen then
			f.Visible = false
		end
	end)
end

-- direction (optional): "up" = sheet sweeps bottom -> top, "down" = top -> bottom. Without it:
-- "up" on the way down into the water, "down" once the odds counter has begun (the cut back).
function HUD.wipe(seconds, direction)
	if not ui.built then
		return
	end
	local duration = clamp(num(seconds, 0.4), 0.1, 4)
	local half = duration / 2
	state.wipeGen = state.wipeGen + 1
	local gen = state.wipeGen
	local up = direction == "up" or (direction ~= "down" and not state.surfacing)
	local sheet = ui.wipe
	local cover = S(-0.25, -0.7) -- the sheet spans -0.7 .. 1.7: the whole screen is covered
	if HUD.reducedMotion then
		for _, b in ipairs(ui.wipeBubbles) do
			b.Visible = false
		end
		sheet.Position = cover
		sheet.BackgroundTransparency = 1
		sheet.Visible = true
		tween(sheet, half, { BackgroundTransparency = 0 }, Enum.EasingStyle.Sine, OUT)
		task.delay(half, function()
			if state.wipeGen == gen then
				tween(sheet, half, { BackgroundTransparency = 1 }, Enum.EasingStyle.Sine, IN)
			end
		end)
	else
		local startY, endY = 1.2, -2.6
		if not up then
			startY, endY = -2.6, 1.2
		end
		for _, b in ipairs(ui.wipeBubbles) do
			local size = math.random(40, 150)
			b.Size = O(size, size)
			b.Position = S(0.18 + math.random() * 0.64, 0.04 + math.random() * 0.92)
			b.Visible = true
		end
		sheet.BackgroundTransparency = 0
		sheet.Position = S(-0.25, startY)
		sheet.Visible = true
		tween(sheet, half, { Position = cover })
		task.delay(half, function()
			if state.wipeGen == gen then
				tween(sheet, half, { Position = S(-0.25, endY) }, QUAD, IN)
			end
		end)
	end
	task.delay(duration + 0.05, function()
		if state.wipeGen == gen then
			sheet.Visible = false
		end
	end)
end

function HUD.worldPop(worldPos, text, color)
	if not ui.built or typeof(worldPos) ~= "Vector3" then
		return
	end
	local slot, oldest = nil, nil
	for _, p in ipairs(ui.pops) do
		if not p.active then
			slot = p
			break
		end
		if oldest == nil or p.start < oldest.start then
			oldest = p
		end
	end
	slot = slot or oldest
	if slot == nil then
		return
	end
	slot.active = true
	slot.start = os.clock()
	slot.world = worldPos
	slot.label.Text = tostring(text or "+1")
	slot.label.TextColor3 = typeof(color) == "Color3" and color or WHITE
	slot.label.TextTransparency = 0
	slot.line.Transparency = 0
	slot.label.Visible = false -- placed and shown by the next frame update
	pop(slot.scale, 1.6, 0.25)
end

function HUD.toast(text)
	if not ui.built or text == nil then
		return
	end
	state.toastGen = state.toastGen + 1
	local gen = state.toastGen
	ui.toastLabel.Text = tostring(text)
	if isOn("toast") then
		pop(W.toast.sc, 1.12, 0.18)
	else
		show(W.toast, true)
	end
	task.delay(ui.preview and 40 or 2.4, function()
		if state.toastGen == gen then
			show(W.toast, false)
		end
	end)
end

function HUD.strengthPop(newStrength, delta)
	if not ui.built then
		return
	end
	local value = num(newStrength, nil)
	if value ~= nil then
		state.strTarget = value
	end
	local d = num(delta, 1)
	if d == 0 then
		return
	end
	pop(ui.strengthScale, 1.5, 0.4, ELASTIC)
	ui.strength.TextColor3 = C.mint
	tween(ui.strength, 0.6, { TextColor3 = C.str }, QUAD, IN)
	if not isOn("stats") then
		return
	end
	state.strGen = state.strGen + 1
	local gen = state.strGen
	local fl = ui.strFloat
	local home = P(0, 86, 1, -142 - (state.goalOn and (K.goalH + 12) or 0)) -- just above the Strength row
	fl.Text = (d < 0 and "" or "+") .. commas(d) .. " Strength"
	fl.Position = home
	fl.TextTransparency = 0
	ui.strFloatLine.Transparency = 0
	fl.Visible = true
	pop(ui.strFloatScale, 1.5, 0.25)
	if not HUD.reducedMotion then
		tween(fl, 0.9, { Position = home + O(0, -40) })
	end
	tween(fl, 0.35, { TextTransparency = 1 }, QUAD, IN, 0.65)
	tween(ui.strFloatLine, 0.35, { Transparency = 1 }, QUAD, IN, 0.65)
	task.delay(1.1, function()
		if state.strGen == gen then
			fl.Visible = false
		end
	end)
end

-- a new slam bar look (Notice "LevelUp"): rays + the bar + its name + impact (sound is the Controller's)
function HUD.levelUp(info)
	if not ui.built then
		return
	end
	if type(info) ~= "table" then
		info = {}
	end
	local level = clamp(math.floor(num(info.level, (G.slam()))), 1, math.max(1, #LEVELS))
	local lv = LEVELS[level] or {}
	state.levelGen = state.levelGen + 1
	local gen = state.levelGen
	setImg(ui.levelIcon, "equip/" .. tostring(lv.slamModel or string.format("slam_%02d", level)))
	setT(ui.levelName, tostring(info.name or lv.slam or ("Slam bar " .. level)))
	setT(ui.levelSub, col("ffed60", "Slam bar " .. level) .. "  •  " .. tostring(info.impact or lv.impact or ""))
	local f = ui.levelUp
	f.Visible = true
	if HUD.reducedMotion then
		f.BackgroundTransparency = 0.5
		ui.levelScale.Scale = 1
	else
		f.BackgroundTransparency = 1
		tween(f, 0.2, { BackgroundTransparency = 0.5 })
		ui.levelScale.Scale = 0.3
		tween(ui.levelScale, 0.5, { Scale = 1 }, ELASTIC, OUT)
		HUD.flash(H(lv.accent or "ffed60"), 0.25)
	end
	task.delay(ui.preview and 40 or 2.2, function()
		if state.levelGen ~= gen or not ui.built then
			return
		end
		if HUD.reducedMotion then
			f.Visible = false
			return
		end
		tween(ui.levelScale, 0.16, { Scale = 0.5 }, QUAD, IN)
		tween(f, 0.16, { BackgroundTransparency = 1 })
		task.delay(0.17, function()
			if state.levelGen == gen then
				f.Visible = false
			end
		end)
	end)
end

-- Celebrate a purchase (the Controller calls this for Notice "Bought"; no sound here). kind = "bar"
-- (data = { name, id }: a pull-up bar, bought and confirmed at the bar) or "cosmic" (data = { name,
-- stage, multiplier? }). Any other kind is a plain toast.
function HUD.bought(kind, data)
	if not ui.built then
		return
	end
	data = type(data) == "table" and data or {}
	if kind == "cosmic" then
		local stage = clamp(math.floor(num(data.stage, math.max(1, M.stage()))), 1, 3)
		local mult = commas(num(data.multiplier, 10 ^ stage))
		G.cheer("COSMIC RANK " .. ({ "I", "II", "III" })[stage] .. "!", "x" .. mult .. " Cosmic income", "Every Cosmic Ocean creature you own and catch now earns x" .. mult, H("b9f3ff"), 2.4)
	elseif kind == "bar" then
		local bar = M.bars[math.floor(num(data.id, 0))] or {}
		G.cheer("NEW PULL-UP BAR!", tostring(data.name or bar.name or "Pull-up bar"), "More Strength and XP on every rep", C.gold, 2.4)
	else
		HUD.toast("Bought " .. tostring(data.name or "") .. "!")
		return
	end
	pop(ui.cashScale, 1.3, 0.3)
end

-- (level and XP live on the pull-up screen: kept for the Controller)
function HUD.gymLevel() end

-- the centre moment: title, name, one line, rays in `color`, gone after `seconds` (reduced motion: no
-- scaling, no flash)
function G.cheer(title, name, sub, color, seconds)
	state.boughtGen = (state.boughtGen or 0) + 1
	local gen = state.boughtGen
	setT(ui.boughtTitle, title)
	ui.boughtTitle.TextColor3 = color
	setT(ui.boughtName, name)
	setT(ui.boughtSub, sub)
	for _, r in ipairs(ui.boughtRayList) do
		r.BackgroundColor3 = color
	end
	local f = ui.bought
	f.Visible = true
	if HUD.reducedMotion then
		ui.boughtScale.Scale = 1
	else
		ui.boughtScale.Scale = 0.3
		tween(ui.boughtScale, 0.5, { Scale = 1 }, ELASTIC, OUT)
		if seconds > 2 then
			HUD.flash(color, 0.25)
		end
	end
	task.delay(ui.preview and 40 or seconds, function()
		if state.boughtGen ~= gen or not ui.built then
			return
		end
		if HUD.reducedMotion then
			f.Visible = false
			return
		end
		tween(ui.boughtScale, 0.16, { Scale = 0.5 }, QUAD, IN)
		task.delay(0.17, function()
			if state.boughtGen == gen then
				f.Visible = false
			end
		end)
	end)
end

---- journal = the Index panel with the exact odds row --------------------------------------
-- the luck of the next manual lift: snapshot.luck (old and new server), else `fb`, else the pearl
function HUD._luck(fb)
	local snap = state.snapshot or {}
	local l = type(snap.luck) == "table" and snap.luck or {}
	fb = fb or {}
	local normal = math.max(1, num(l.normal, num(fb.normal, num(snap.pearl, 1))))
	return { normal = normal, perfect = math.max(1, num(l.perfect, num(fb.perfect, normal * Mt.luck))) }
end

function HUD.showJournal(snapshot, luckNormal, luckPerfect)
	if not ui.built then
		return
	end
	state.journal = { normal = num(luckNormal, nil), perfect = num(luckPerfect, nil) }
	if state.panel == "Index" then
		refreshPanel()
	else
		openPanel("Index")
	end
end

function HUD.hideJournal()
	if state.panel == "Index" then
		closePanel()
	end
end

---- Edit-mode look test (never used by the game) -------------------------------------------
-- opts = { phone, touch, ids (table key -> asset id, instead of AssetIds), motion }
function HUD._preview(parent, snapshot, opts)
	opts = opts or {}
	HUD._destroy()
	ui.preview = true
	ui.force = { phone = opts.phone == true, touch = opts.touch == true }
	HUD.reducedMotion = opts.motion ~= true
	if opts.ids then
		ui.ids = opts.ids
		ui.fixedIds = true
	else
		loadIds()
	end
	-- opts.host: an existing gui (e.g. a SurfaceGui) to build into instead of a new ScreenGui
	ui.gui = opts.host or new("ScreenGui", { Name = "OceanHUD_Preview", IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 50 }, parent)
	state.phone, state.touch = classify()
	if type(snapshot) == "table" then
		state.snapshot = snapshot
		state.coins = M.get(snapshot.coins)
		state.milli = clamp(math.floor(num(snapshot.milli, 0)), 0, 999)
		state.rate = M.get(snapshot.rate)
		state.coinsAt = os.clock()
		state.cashTickAt = 0
	end
	build()
	step(1)
	return ui.gui
end

function HUD._step(dt)
	if ui.built then
		step(dt or 1 / 60)
	end
end

-- look test only: the internal helper tables (inspect view, cash maths, meter)
HUD._test = { G = G, M = M, Mt = Mt, S = state, auto = toggleAuto }

-- look test: hold the meter's feedback tweens where they are (to capture the burst mid-flight)
function HUD._freeze()
	for _, tw in ipairs(Mt.tweens) do
		tw:Pause()
	end
end

function HUD._destroy()
	for _, c in ipairs(ui.conns) do
		c:Disconnect()
	end
	ui.conns = {}
	ui.built = false
	ui.building = false
	if ui.gui then
		ui.gui:Destroy()
	end
	ui.gui = nil
	ui.root = nil
	if ui.blur then
		ui.blur:Destroy()
		ui.blur = nil
	end
end

return HUD
