--!nonstrict
-- LIFT THE OCEAN! / LuckyShop (client). The owner's Lucky Shop, built natively so it looks and moves
-- like Lucky-Shop.html: gold scalloped header, left tab rail, animated Cosmic Pearl with six ascending
-- Mini Buddy portraits (the 1% Secret stays a glowing question mark until it is owned), the green
-- 100x Luck Slams row, passes, cash packs, lift trails, upgrades, checkout and exact odds dialogs,
-- plus the separate "100x SLAM! xN" / "Odds" controls by the lift button.
--
-- This module never decides anything: every number comes from the server snapshot, from ShopOffer
-- replies and from Notices. It never simulates money, a roll or a grant. A purchase is always
--   tap -> fire("Shop", "offer", key) -> checkout dialog -> fire("Shop", "prompt", key) -> Roblox prompt
--   -> (server receipt, durable save) -> Notice "Granted" -> reveal / "Go to dock" choice.
--
-- Cash (CONTRACT7): every balance, rate, price and grant is a canonical digit string ("8000000000000000"),
-- read through one normaliser (cashOpt / cashStr: a number from a server that is not converted yet is
-- accepted too), shown with Cash.short, compared with BigCash.compare, never turned into a Lua number.
-- The header balance is Cash.settle(coins, rate, ms since the snapshot, milli). Phase 8: the pull-up bar is
-- bought by hand AT the pull-up bar. The Upgrades section only shows the next bar and its exact price
-- (snapshot.gym.next); it has no button and never sends "buyStation". Depth is never sold.
--
-- Phase 9: luck comes from snapshot.luck (normal, perfect, boosted = exactly 100; depth adds none), the
-- bait ladder is gone and the Bait Shop is its own screen: the Upgrades card only opens it.
--
-- API (CONTRACT5, amended by CONTRACT6 and CONTRACT9)
--   LuckyShop.init(deps)              deps = { fire = function(remoteName, ...), HUD = module | nil }
--   LuckyShop.open(tab?)              tab = "pearls" | "slams" | "passes" | "cash" | "trails" | "boosts"
--   LuckyShop.close()  LuckyShop.isOpen()
--   LuckyShop.setSnapshot(snap)       every snapshot (every new field optional: a missing one shows as unavailable)
--   LuckyShop.onOffer(key, offer)     remote ShopOffer (offer = nil: not available)
--   LuckyShop.onNotice(kind, data)    remote Notice ("Granted", "Denied", "SaveWarning", others ignored)
--   LuckyShop.setLiftContext(visible) true while the idle lift button is on screen
--   LuckyShop.callbacks = { boostedSlam = function() end, goToDock = function() end,
--                           openBait = function(tab?) end }   (optional; this shop closes itself first)
-- Extras
--   LuckyShop.onResult(result)        call from the Result remote: a result with boosted = true plays the
--                                     green and gold "100x LUCK!" ripple and re-arms the dock button
--   LuckyShop.slamFX()                the ripple by itself
--   LuckyShop.setReducedMotion(bool)  LuckyShop.setSound(bool)
--   LuckyShop.gamepadSlamKey          Enum.KeyCode.ButtonY (nil turns the pad shortcut off)
--   LuckyShop._preview(parent, snap, opts)  LuckyShop._step(dt)  LuckyShop._destroy()   Edit-mode look test

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

----------------------------------------------------------------------------------------
-- ASSETS (uploaded from the owner's Lucky-Shop kit; ids recorded in assets/manifest_lucky.json)
----------------------------------------------------------------------------------------
local IMAGES = {
	["atlas"] = 73317148870962,
	["catches"] = 128499215217360,
	["sky"] = 127834218180279,
	["buddy/comet_goldfish"] = 90330215710089,
	["buddy/orbit_jelly"] = 78632357376096,
	["buddy/aurora_manta"] = 94258266194157,
	["buddy/meteor_shark"] = 91429873705830,
	["buddy/constellation_serpent"] = 71152185185590,
	["buddy/the_last_whale"] = 95440340357644,
	["icon/auto"] = 75526148518470,
	["icon/cash"] = 118885341939877,
	["icon/cash1"] = 114326943784197,
	["icon/cash2"] = 138117612237078,
	["icon/cash3"] = 80632060596739,
	["icon/cash4"] = 84370298840264,
	["icon/cosmic"] = 75007828724966,
	["icon/gift"] = 108441295342537,
	["icon/gym"] = 91760600586749,
	["icon/luck"] = 72713807934300,
	["icon/muscle"] = 75464865883074,
	["icon/mystery"] = 91941643966310,
	["icon/price"] = 78512984048914,
	["icon/shop"] = 118250621741900,
	["icon/slam"] = 103281115238502,
	["icon/starfall"] = 89671388731866,
	["icon/sunflare"] = 129551589038113,
	["icon/tank"] = 112660923171417,
	["icon/trail"] = 90842916962609,
	-- helper sprites rendered from the shapes in Lucky-Shop.html (header scales, light rays, sparkle bits)
	["fx/scales"] = 115741918297112,
	["fx/rays"] = 80687403021171,
	["fx/bits"] = 131001279138815,
}
local SOUNDS = {
	buy = 92145154841068,
	charge = 75156980035551,
	click = 89600128628705,
	close = 81077286184247,
	equip = 123738514119890,
	gift = 118939120812600,
	open = 138505444069083,
	reveal = 77832082928202,
	secret = 94145559180663,
}
-- cells of fx/bits (512 x 512): { x, y, w, h }
local BITS = {
	star = { 0, 0, 128, 128 }, bubble = { 128, 0, 128, 128 }, glow = { 256, 0, 128, 128 }, arrow = { 384, 0, 128, 128 },
	sound_on = { 0, 128, 128, 128 }, sound_off = { 128, 128, 128, 128 }, pause = { 256, 128, 128, 128 }, play = { 384, 128, 128, 128 },
	ring = { 0, 256, 256, 128 },
}

----------------------------------------------------------------------------------------
-- game data (read only)
----------------------------------------------------------------------------------------
local Ocean = ReplicatedStorage:FindFirstChild("Ocean")
local function optionalModule(name)
	local m = Ocean and Ocean:FindFirstChild(name)
	if not m then
		return nil
	end
	local ok, mod = pcall(require, m)
	if ok and type(mod) == "table" then
		return mod
	end
	return nil
end
local Config = optionalModule("Config") or {}
local Catalog = optionalModule("Catalog") or {}
local AssetIds = optionalModule("AssetIds") or {}
local ZONES = Catalog.zones or (Config.tuning and Config.tuning.zones) or { { id = "Shallows", name = "Shallows", depth = 0 } }
local LEVELS = Catalog.levels or Config.levels or {}
-- (phase 20) which species a biome holds now: 6, or 9 with the expansion switch on
local SV = nil
pcall(function()
	SV = require(script.Parent:WaitForChild("SpeciesView", 5))
end)

-- Exact cash (CONTRACT7): every balance, price, rate and grant is a canonical digit string, handled only
-- through the shared Cash adapter and its BigCash. When the module is not there (an older place) both
-- stay nil and the shop keeps its old plain-number behaviour.
local Cash = optionalModule("Cash")
local BigCash = Cash and Cash.BigCash
do
	local ok = type(BigCash) == "table"
	for _, name in ipairs({ "valid", "compare", "sub" }) do
		ok = ok and type(BigCash[name]) == "function"
	end
	for _, name in ipairs({ "short", "full", "settle", "fromLegacy" }) do
		ok = ok and type(Cash[name]) == "function"
	end
	if not ok then
		Cash, BigCash = nil, nil
	end
end

local TIER_NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local TINT_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }
local BASE_WEIGHTS = { 66000, 24000, 8000, 1800, 199, 1 }
local SECRET_MINI = "mini_the_last_whale"

-- Mini Buddies: ids keep the kit's strings; `creature` is the game's Catalog id (model + fallback icon)
local MINIS = {
	{ id = "mini_comet_goldfish", art = "buddy/comet_goldfish", creature = "67-Starwish-Bunnyfin", name = "Starwish Bunnyfin", pct = 40 },
	{ id = "mini_orbit_jelly", art = "buddy/orbit_jelly", creature = "68-Saturn-Jellycat", name = "Saturn Jellycat", pct = 27 },
	{ id = "mini_aurora_manta", art = "buddy/aurora_manta", creature = "69-Frostwing-Direwolf", name = "Frostwing Direwolf", pct = 18 },
	{ id = "mini_meteor_shark", art = "buddy/meteor_shark", creature = "70-Meteor-Megalodon", name = "Meteor Megalodon", pct = 10 },
	{ id = "mini_constellation_serpent", art = "buddy/constellation_serpent", creature = "71-Starlace-Kirin", name = "Starlace Kirin", pct = 4 },
	{ id = SECRET_MINI, art = "buddy/the_last_whale", creature = "72-Prismwake-Sovereign", name = "Prismwake Sovereign", pct = 1 },
}
local MINI_AT = {}
for i, m in ipairs(MINIS) do
	MINI_AT[m.id] = i
end

-- the six paid random products. `robux` is only the fallback label: the live price from the server wins
local PAID = {
	pearl_1 = { kind = "pearl", count = 1, robux = 50 }, pearl_3 = { kind = "pearl", count = 3, robux = 150 }, pearl_10 = { kind = "pearl", count = 10, robux = 500 },
	slam_1 = { kind = "slam", count = 1, robux = 9 }, slam_3 = { kind = "slam", count = 3, robux = 25 }, slam_10 = { kind = "slam", count = 10, robux = 50 },
}
local QUANTITIES = { 1, 3, 10 }
local PASSES = {
	{ key = "strong", name = "2x Strength", desc = "Double every workout", icon = "icon/muscle", robux = 99, bg = "ffcb10 ff7300", tag = "2x", done = "Every pull-up now gives double Strength." },
	{ key = "rich", name = "2x Cash", desc = "Double tank earnings", icon = "icon/cash", robux = 149, bg = "84f629 00bd66", tag = "2x", done = "Your tank now earns twice as much." },
	{ key = "sweep", name = "Auto Lift", desc = "Lift hands-free", icon = "icon/auto", robux = 79, bg = "51e9fd 1375fe", done = "Use AUTO beside LIFT! to start." },
	{ key = "space", name = "Tank Slots", desc = "Keep 3 more creatures", icon = "icon/tank", robux = 129, bg = "fb95fb 9e43fd", tag = "+3", done = "Your tank now holds three more creatures." },
}
local PACKS = {
	{ key = "pack1", amount = 5000, icon = "icon/cash1", robux = 19, bg = "99ff64 00b055" },
	{ key = "pack2", amount = 20000, icon = "icon/cash2", robux = 69, bg = "7dff70 009e68" },
	{ key = "pack3", amount = 100000, icon = "icon/cash3", robux = 199, bg = "52ffbd 03ad64" },
	{ key = "pack4", amount = 1000000, icon = "icon/cash4", robux = 599, bg = "edff4e 00ce60" },
}
local TRAILS = {
	{ id = "bubble", name = "Bubble Pop", icon = "icon/trail", price = 60, bg = "69fff6 009eff", spray = "bubble" },
	{ id = "sun", name = "Sunflare", icon = "icon/sunflare", price = 120, bg = "ffdc42 ff5847", spray = "sun" },
	{ id = "stars", name = "Starfall", icon = "icon/starfall", price = 180, bg = "fd93ff 893fff", spray = "stars" },
}
local SECTIONS = {
	{ id = "pearls", name = "Pearls", icon = "icon/cosmic", bg = "ca70ff 5843ef" },
	{ id = "slams", name = "Slams", icon = "icon/slam", bg = "cbff48 00ba70" },
	{ id = "passes", name = "Passes", icon = "icon/muscle", bg = "ffdb31 ff7526" },
	{ id = "cash", name = "Cash", icon = "icon/cash", bg = "b3f945 03b97b" },
	{ id = "trails", name = "Trails", icon = "icon/trail", bg = "5aefff 2685ff" },
	{ id = "boosts", name = "Boosts", icon = "icon/luck", bg = "ff90e2 c129d3" },
}
local DENIED_TEXT = {
	NoCharges = "No Luck Slams left",
	Unavailable = "100x slams are not available right now",
	Busy = "Finish this lift first",
	TooFar = "Step up to the bar",
	SaveFailed = "Could not save. Your charge was kept.",
}

----------------------------------------------------------------------------------------
-- colours, fonts, small helpers
----------------------------------------------------------------------------------------
local function H(s)
	return Color3.fromHex(s)
end
local WHITE = Color3.new(1, 1, 1)
local INK = H("08081a")
local LEMON = H("fff275")
local TINT = {}
for i, h in ipairs(TINT_HEX) do
	TINT[i] = H(h)
end
local BG = {
	gum = "fffdb1@.01 ffe143@.38 ffb608@.62 ff8b00", fresh = "ccff62 79fa0b@.45 52e106@.5 30c414",
	blue = "71fcff 29bcfe@.48 2294ff@.52 1156e9", hot = "ff9292 ff4357@.45 ee1333@.6 da0010",
	magenta = "fa98ff c766ff@.47 a243ee@.55 8124de", slate = "6a7296 3a4060", head = "ff9500 ffcf2d@.29 fff38b@.65 ffac0b",
	slam = "d1ff61 7ce413@.5 02ae57", sky = "51d2ff 2464e6", rainbow = "fa56af ffe575@.36 60ffc9@.68 ac6bff",
	spectrum = "11ffdd c384ff@.25 ff63b0@.5 ffdf56@.75 4affea",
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
local V0, VC = Vector2.new(0, 0), Vector2.new(0.5, 0.5)
local AX = { L = Enum.TextXAlignment.Left, C = Enum.TextXAlignment.Center, R = Enum.TextXAlignment.Right }
local AY = { T = Enum.TextYAlignment.Top, M = Enum.TextYAlignment.Center, B = Enum.TextYAlignment.Bottom }
local BACK, QUAD, LINEAR, SINE = Enum.EasingStyle.Back, Enum.EasingStyle.Quad, Enum.EasingStyle.Linear, Enum.EasingStyle.Sine
local OUT, IN = Enum.EasingDirection.Out, Enum.EasingDirection.In
local clamp, floor, sin, cos, PI = math.clamp, math.floor, math.sin, math.cos, math.pi

local LuckyShop = {}
LuckyShop.callbacks = {
	boostedSlam = function() end,
	goToDock = function() end,
}
LuckyShop.reducedMotion = false
LuckyShop.soundOn = true
LuckyShop.gamepadSlamKey = Enum.KeyCode.ButtonY

local deps = { fire = nil, HUD = nil }
local ui = { gui = nil, root = nil, dockGui = nil, conns = {}, preview = false, force = nil, sounds = {}, shadowOf = setmetatable({}, { __mode = "k" }) }
local st = {
	snap = {}, open = false, tab = "pearls", cls = "wide", u = 1, vw = 1408, vh = 952,
	coins = 0, rate = 0, milli = 0, coinsAt = os.clock(), cashText = "", cashAt = 0, -- coins / rate: digit strings with Cash
	popup = nil, popupArg = nil, popupGen = 0, sig = "",
	offers = {}, -- key -> { state = "wait" | "ok" | "none", data = offer, at = clock }
	prompted = nil, minisAtPrompt = nil, secretAtPrompt = nil, secretRevealed = false,
	queued = nil, -- a Granted notice that arrived while the shop was closed
	liftContext = false, slamPending = false, slamPendingAt = 0, dockShown = false,
	oddsZone = nil, clock = 0, jumpTarget = nil, toastGen = 0, chargeGen = 0, fxGen = 0, inited = false,
	viewIndex = 1, viewBack = "odds", viewYaw = 0, viewDrag = nil,
}
local anim = {} -- animated things: { kind, obj, ...params, grp = section frame or nil }
local dyn = {} -- updaters run when the snapshot signature changes
local popDyn = {}
local secs = {} -- section id -> { y, h, frame }
local navBtns = {}

-- forward declarations
local build, showPopup, closePopup, refreshAll, jump, toast, playSound, refreshDock, layoutDock, buildDock

local function num(v, default)
	if type(v) == "number" and v == v then
		return v
	end
	return default
end

-- THE cash normaliser. With the Cash module a value from the server becomes a canonical digit string:
-- a digit string is kept, a number (a server that is not converted yet) goes through Cash.fromLegacy
-- (exact; its thousandths come back as the second result), anything else is nil. Without the module:
-- the old plain number.
local function cashOpt(v)
	if not Cash then
		return num(v, nil), 0
	end
	if type(v) == "number" then
		local ok, s, milli, good = pcall(Cash.fromLegacy, v)
		if ok and good == true and BigCash.valid(s) then
			return s, num(milli, 0)
		end
		return nil, 0
	end
	if BigCash.valid(v) then
		return v, 0
	end
	return nil, 0
end
-- the same, never nil: "0" (0 without the module) for anything that is not cash
local function cashStr(v)
	local s, milli = cashOpt(v)
	if s == nil then
		return Cash and "0" or 0, 0
	end
	return s, milli
end
st.coins, st.rate = (cashStr(nil)), (cashStr(nil))

local function commas(n)
	local s = tostring(floor(math.abs(num(n, 0)) + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return out
end

local function trimNum(n, decimals)
	local s = string.format("%." .. decimals .. "f", n)
	if s:find(".", 1, true) then
		s = s:gsub("0+$", ""):gsub("%.$", "")
	end
	return s
end

-- cash text. With the Cash module: Cash.short of the exact string ("$1B", "$15Dc"; truncated, never
-- rounded up). Without it: exact below 100,000, then K / M / B / T like the old HUD
local UNITS = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
local function fmtCash(n)
	if Cash then
		local ok, text = pcall(Cash.short, (cashStr(n)))
		return (ok and type(text) == "string") and text or "$0"
	end
	n = math.max(0, floor(num(n, 0)))
	if n < 100000 then
		return "$" .. commas(n)
	end
	for _, unit in ipairs(UNITS) do
		if n >= unit[1] then
			local v = n / unit[1]
			return "$" .. trimNum(floor(v * (v >= 100 and 10 or 100)) / (v >= 100 and 10 or 100), v >= 100 and 1 or 2) .. unit[2]
		end
	end
	return "$" .. commas(n)
end

local function fmtMult(m)
	return trimNum(num(m, 1), 2)
end

-- up to eight decimals, trailing zeros dropped (60%, 21.81818182%, 0.00917431%)
local function fmtPct(p)
	p = num(p, 0)
	if p > 0 and p < 0.000000005 then
		return "<0.00000001%" -- a positive chance is never shown as zero
	end
	return trimNum(p, 8) .. "%"
end

local function plural(n, word)
	return commas(n) .. " " .. word .. (n == 1 and "" or "s")
end

-- the balance right now: the snapshot's coins settled forward at the snapshot's rate with Cash.settle
-- (exact; display only, the server keeps the real one). `ahead` = seconds of income added on top.
local function coinsNow(ahead)
	local elapsed = math.max(0, os.clock() - st.coinsAt) + (ahead or 0)
	if Cash then
		local ok, wallet = pcall(Cash.settle, st.coins, st.rate, elapsed * 1000, st.milli)
		return (ok and BigCash.valid(wallet)) and wallet or st.coins
	end
	return st.coins + st.rate * elapsed
end

local function still()
	return LuckyShop.reducedMotion == true
end

local function send(...)
	local fire = deps.fire
	if type(fire) == "function" then
		local ok, err = pcall(fire, ...)
		if not ok then
			warn("[LuckyShop] fire failed: " .. tostring(err))
		end
		return ok
	end
	return false
end

local function callback(name, ...)
	local fn = LuckyShop.callbacks and LuckyShop.callbacks[name]
	if type(fn) == "function" then
		local ok, result = pcall(fn, ...)
		if not ok then
			warn("[LuckyShop] callback " .. name .. " failed: " .. tostring(result))
			return nil
		end
		return result
	end
	return nil
end

----------------------------------------------------------------------------------------
-- snapshot readers: every field may be missing (older server); nothing here assumes one
----------------------------------------------------------------------------------------
local function lucky()
	local l = st.snap.lucky
	return type(l) == "table" and l or {}
end

local function charges()
	return math.max(0, floor(num(lucky().charges, 0)))
end

local function eligible()
	return lucky().eligible == true
end

local function miniCount(i)
	local minis = lucky().minis
	local m = MINIS[i]
	return (type(minis) == "table" and m) and math.max(0, floor(num(minis[m.id], 0))) or 0
end

local function ownedKinds()
	local n = 0
	for i = 1, #MINIS do
		if miniCount(i) > 0 then
			n += 1
		end
	end
	return n
end

-- the Secret stays hidden until its first saved win (server flag, saved count, or a Granted notice)
local function locked(i)
	if i ~= #MINIS then
		return false
	end
	if st.secretHold then
		return true -- a pearl purchase is in flight: keep the surprise until its reveal
	end
	return not (lucky().secretSeen == true or miniCount(i) > 0 or st.secretRevealed)
end

local function equippedMini()
	local id = lucky().equippedMini
	return type(id) == "string" and MINI_AT[id] or nil
end

-- { id, configured, price? } for any product / pass / pack key, or nil when the server does not list it
local function productInfo(key)
	for _, holder in ipairs({ lucky().products, st.snap.products, st.snap.monetization }) do
		if type(holder) == "table" and type(holder[key]) == "table" then
			return holder[key]
		end
	end
	return nil
end

-- how much cash a pack gives, canonical (a digit string with Cash): the offer's `coins`, else the
-- snapshot's (lucky.products[key].coins), else this module's own amount
local function packCoins(rec)
	local offer = st.offers[rec.key]
	if offer and offer.state == "ok" and type(offer.data) == "table" then
		local coins = cashOpt(offer.data.coins)
		if coins then
			return coins
		end
	end
	local info = productInfo(rec.key)
	local coins = info and cashOpt(info.coins)
	return coins or (cashStr(rec.amount))
end

local function livePrice(key, fallback)
	local offer = st.offers[key]
	if offer and offer.state == "ok" and type(offer.data) == "table" and num(offer.data.price, nil) then
		return floor(offer.data.price)
	end
	local info = productInfo(key)
	if info and num(info.price, nil) then
		return floor(info.price)
	end
	-- the server's own target price while the live one is still being fetched
	if offer and offer.state == "ok" and type(offer.data) == "table" and num(offer.data.targetRobux, nil) then
		return floor(offer.data.targetRobux)
	end
	if info and num(info.robux, nil) then
		return floor(info.robux)
	end
	return fallback
end

-- can this key be bought right now? returns ok, reason ("policy" | "setup")
local function available(key)
	local info = productInfo(key)
	if PAID[key] and not eligible() then
		return false, (lucky().eligible == false) and "policy" or "setup"
	end
	if not info or info.configured ~= true then
		return false, "setup"
	end
	local offer = st.offers[key]
	if offer and offer.state == "none" and os.clock() - num(offer.at, 0) < 20 then
		return false, PAID[key] and "policy" or "setup"
	end
	return true, nil
end

local function passOwned(key)
	local p = st.snap.passes
	return type(p) == "table" and p[key] == true
end

local function trailState()
	local t = st.snap.trails
	if type(t) ~= "table" then
		return nil, nil
	end
	return type(t.owned) == "table" and t.owned or {}, t.equipped
end

-- the luck of the next lift, straight from the snapshot: normal, perfect, boosted (a paid slam is
-- exactly 100x; a server from before phase 9 sends its own figure). nil when it sends no `luck`.
local function luckInfo()
	local l = st.snap.luck
	if type(l) ~= "table" or not num(l.normal, nil) or l.normal <= 0 then
		return nil
	end
	local normal = l.normal
	local perfect = num(l.perfect, nil) or normal * 1.5
	local boosted = num(l.boosted, nil) or 100
	return normal, perfect, boosted
end

-- (phase 17) THE NEW POOLS: a catch first draws its species (the six of the zone, each exactly
-- 1 in 6, at any luck), then, separately, its rarity (weights 66000 / 24000 / 8000 L / 1800 L /
-- 199 L / L). The shared DepthPools module (or Cash.baseFor) is there once the server runs them;
-- before that a zone's six creatures still ARE its six rarities and the rows carry their names.
local newPoolsFlag = nil
local function newPools()
	if newPoolsFlag == nil then
		newPoolsFlag = false
		pcall(function()
			local ocean = ReplicatedStorage:FindFirstChild("Ocean")
			if ocean and ocean:FindFirstChild("DepthPools") then
				newPoolsFlag = true
			elseif Cash and type(Cash.baseFor) == "function" then
				newPoolsFlag = true
			end
		end)
	end
	return newPoolsFlag
end

-- zone index -> its six creature names in Catalog order (the species of that zone)
local rosterCache = nil
local function zoneSpecies(stage)
	if SV and ZONES[stage] and SV.enabled(st.snap) then
		return SV.names(ZONES[stage].id, st.snap) -- the nine of the waters (phase 20 expansion on)
	end
	if rosterCache == nil then
		rosterCache = {}
		pcall(function()
			local at = {}
			for i, z in ipairs(ZONES) do
				at[z.id] = i
				rosterCache[i] = {}
			end
			for _, c in ipairs(Catalog.creatures or {}) do
				local s = at[c.zone]
				if s and type(c.name) == "string" then
					table.insert(rosterCache[s], c.name)
				end
			end
		end)
	end
	return rosterCache[stage] or {}
end

-- the six row labels of an odds table computed here: the rarities (new pools); before phase 17 the
-- zone's six creatures, which then were its six rarities in this order
local function roster(stage)
	if newPools() then
		return TIER_NAMES
	end
	return zoneSpecies(stage)
end

local function zoneIndex()
	local z = st.snap.zone
	local idx = type(z) == "table" and num(z.index, nil) or nil
	if not idx then
		idx = 1
		local depth = num(st.snap.fishDepth, num(st.snap.depth, 0))
		for i, zn in ipairs(ZONES) do
			if depth >= num(zn.depth, 0) then
				idx = i
			end
		end
	end
	return clamp(floor(idx), 1, math.max(1, #ZONES))
end

-- six rows { name, percent } for a zone at a luck value. The same code as the roll when the shared
-- modules are there at run time (LuckyOdds.Pool, else CatchMath.tierOdds), every call guarded;
-- otherwise the contract's weight formula.
local oddsModule, mathModule, oddsLooked = nil, nil, -10
local poolRows
local function catchPool(stage, luck, paid)
	if os.clock() - oddsLooked > 2 then
		oddsLooked = os.clock()
		oddsModule = oddsModule or optionalModule("LuckyOdds")
		mathModule = mathModule or optionalModule("CatchMath")
	end
	luck = math.max(1, num(luck, 1))
	local rows = nil
	if paid and oddsModule and type(oddsModule.Slam) == "function" then
		-- (phase 29) the paid 100x slam's own pool (the one it is rolled in)
		local ok, pool = pcall(oddsModule.Slam, stage, num(oddsModule.BASE, 2), false, true)
		if ok then
			rows = poolRows(pool, true)
		end
	end
	if not rows and paid then
		return nil
	end
	if not rows and oddsModule and type(oddsModule.Pool) == "function" then
		local ok, pool = pcall(oddsModule.Pool, stage, luck)
		if ok then
			rows = poolRows(pool, true)
		end
	end
	if not rows and mathModule and type(mathModule.tierOdds) == "function" then
		local ok, odds = pcall(mathModule.tierOdds, luck)
		if ok and type(odds) == "table" and #odds == 6 then
			local names = roster(stage)
			rows = {}
			for i = 1, 6 do
				rows[i] = { name = names[i] or TIER_NAMES[i], percent = 100 * num(odds[i], 0) }
			end
		end
	end
	if not rows then
		local names = roster(stage)
		local total, w = 0, {}
		for i = 1, 6 do
			w[i] = BASE_WEIGHTS[i] * (i >= 3 and luck or 1)
			total += w[i]
		end
		rows = {}
		for i = 1, 6 do
			rows[i] = { name = names[i] or TIER_NAMES[i], percent = 100 * w[i] / total }
		end
	end
	return rows
end

-- rows of an offer pool, or nil.
-- (phase 17) the new pools: pool.outcomes = the six SPECIES (each weight 1 of total 6) and
-- pool.rarity.outcomes = the six RARITIES { tier, weight, percent }: the rows are the rarities and
-- rows.species = { { name, percent } x 6 } says how the species is drawn.
-- A pool of before phase 17: pool.outcomes = { { name, percent } x 6 }, one creature per rarity.
-- `catch` = a catch pool (a slam's); the Cosmic Pearl pool (six buddies by name) is read as it is.
poolRows = function(pool, catch)
	if type(pool) ~= "table" then
		return nil
	end
	local rar = (catch and type(pool.rarity) == "table") and pool.rarity.outcomes or nil
	if type(rar) == "table" and #rar == 6 then
		local total = num(pool.rarity.total, nil)
		local rows = { rarity = true }
		for i, r in ipairs(rar) do
			if type(r) ~= "table" then
				return nil
			end
			local pct = num(r.percent, nil)
			if pct == nil and total and total > 0 and num(r.weight, nil) then
				pct = 100 * r.weight / total
			end
			if pct == nil then
				return nil
			end
			rows[i] = { name = (type(r.tier) == "string" and r.tier ~= "") and r.tier or TIER_NAMES[i], percent = pct }
		end
		if type(pool.outcomes) == "table" and #pool.outcomes > 0 then
			local species, sum = {}, 0
			for i, f in ipairs(pool.outcomes) do
				local w = type(f) == "table" and (num(f.weight, nil) or 1) or 1
				species[i] = { name = tostring(type(f) == "table" and f.name or "?"), weight = w }
				sum += w
			end
			for _, f in ipairs(species) do
				f.percent = 100 * f.weight / sum -- from the weights the server rolls with
			end
			rows.species = species
		end
		return rows
	end
	if type(pool.outcomes) ~= "table" or #pool.outcomes ~= 6 then
		return nil
	end
	local rows = {}
	local byRarity = catch == true and newPools()
	for i, r in ipairs(pool.outcomes) do
		if type(r) ~= "table" or not num(r.percent, nil) then
			return nil
		end
		if byRarity then
			-- the new pools, six rows without a `rarity` table: they are rarity odds only when every
			-- row says which rarity it is (six species rows are not: then nil, and the odds are computed)
			local t = (type(r.tier) == "string" and r.tier ~= "") and r.tier or TIER_NAMES[num(r.tierIndex, 0)]
			if not t then
				return nil
			end
			rows[i] = { name = t, percent = r.percent }
		else
			rows[i] = { name = tostring(r.name or TIER_NAMES[i]), percent = r.percent }
		end
	end
	rows.rarity = byRarity or nil
	return rows
end

-- how the species of a catch is drawn, for the odds sheets: from the pool's own species rows when it
-- has them, else (new pools, rows computed here) the zone's six creatures at 1 in 6 each. nil = a
-- server of before phase 17 (the table's rows are the creatures themselves).
local function speciesLine(cols, stage, zoneName)
	local species = nil
	for _, rows in ipairs(cols) do
		if type(rows) == "table" and rows.species then
			species = rows.species
			break
		end
	end
	if not species then
		local rarityRows = type(cols[1]) == "table" and cols[1].rarity == true
		if not (rarityRows or newPools()) then
			return nil
		end
		local names = zoneSpecies(stage)
		if #names == 0 then
			return nil
		end
		species = {}
		for i, name in ipairs(names) do
			species[i] = { name = name, percent = 100 / #names }
		end
	end
	local equal, names = true, {}
	for i, f in ipairs(species) do
		names[i] = f.name
		if math.abs(f.percent - species[1].percent) > 1e-9 then
			equal = false
		end
	end
	if equal then
		return "Which creature: each of the " .. #species .. " in " .. zoneName .. " is equally likely, 1 in " .. #species .. " (" .. fmtPct(species[1].percent) .. "), whatever your luck. Its rarity is rolled separately: the table above.", table.concat(names, " • ")
	end
	local parts = {}
	for i, f in ipairs(species) do
		parts[i] = f.name .. " " .. fmtPct(f.percent)
	end
	return "Which creature is rolled first; its rarity is rolled separately: the table above.", table.concat(parts, " • ")
end

-- everything the visible shop depends on, as one string: updaters only run when it changes
local function signature()
	local l = lucky()
	local p = { tostring(charges()), tostring(l.eligible), tostring(l.equippedMini), tostring(l.secretSeen), tostring(st.secretRevealed) }
	for i = 1, #MINIS do
		p[#p + 1] = tostring(miniCount(i))
	end
	local function prod(key, fallback)
		local ok = available(key)
		p[#p + 1] = (ok and "1" or "0") .. tostring(livePrice(key, fallback))
	end
	for _, key in ipairs({ "pearl_1", "pearl_3", "pearl_10", "slam_1", "slam_3", "slam_10" }) do
		prod(key, PAID[key].robux)
	end
	for _, rec in ipairs(PASSES) do
		prod(rec.key, rec.robux)
		p[#p + 1] = tostring(passOwned(rec.key))
	end
	for _, rec in ipairs(PACKS) do
		prod(rec.key, rec.robux)
		p[#p + 1] = tostring(packCoins(rec))
	end
	local owned, equipped = trailState()
	p[#p + 1] = tostring(equipped)
	for _, rec in ipairs(TRAILS) do
		p[#p + 1] = tostring(owned and owned[rec.id])
	end
	local g, nx = st.snap.gym, st.snap.nextStation
	nx = (type(g) == "table" and type(g.next) == "table") and g.next or nx
	p[#p + 1] = tostring(type(nx) == "table" and (tostring(nx.id or nx.level) .. ":" .. tostring(nx.price)) or (st.snap.station ~= nil and "max" or "none"))
	local bs, bt = st.snap.baitShop, st.snap.bait
	p[#p + 1] = tostring(type(bt) == "table" and bt.equipped) .. ":" .. tostring(type(bs) == "table" and bs.equipped)
	local normal, perfect, boosted = luckInfo()
	p[#p + 1] = tostring(normal) .. "/" .. tostring(perfect) .. "/" .. tostring(boosted) .. "z" .. zoneIndex() .. tostring(st.snap.saved) .. tostring(st.snap.saveMode) .. tostring(SV and SV.perBiome(st.snap))
	return table.concat(p, "|")
end

----------------------------------------------------------------------------------------
-- instance helpers (the HUD's visual language: Montserrat Black, dark outlines, glossy faces)
----------------------------------------------------------------------------------------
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

-- transparent frame; x, y, w, h in design units
local function fr(parent, x, y, w, h, props)
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	f.Position = O(x or 0, y or 0)
	f.Size = (w and O(w, h)) or S(1, 1)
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

-- box outline drawn inside the box (a CSS border) or, with onText, a text outline
local function stroke(parent, thick, color, alpha, onText)
	local s = Instance.new("UIStroke")
	s.Thickness = thick
	s.Color = color or INK
	s.Transparency = alpha or 0
	s.LineJoinMode = Enum.LineJoinMode.Round
	if not onText then
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		if INNER then
			s.BorderStrokePosition = INNER
		end
	end
	s.Parent = parent
	return s
end

-- "hex[@pos] hex[@pos] ..." -> ColorSequence (evenly spread without positions)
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
local SHINE = nseq({ 0, 1, 0.07, 1, 0.075, 0.87, 0.23, 0.87, 0.235, 1, 0.62, 1, 0.625, 0.87, 0.68, 0.87, 0.685, 1, 1, 1 })

-- filled rounded box
local function box(parent, x, y, w, h, color, radius, alpha, props)
	local f = fr(parent, x, y, w, h, props)
	f.BackgroundTransparency = alpha or 0
	f.BackgroundColor3 = color or WHITE
	if radius then
		corner(f, radius)
	end
	return f
end

-- rich text without its colour tags (the drop-shadow twin of a two-colour title stays dark)
local function plain(text)
	return (string.gsub(string.gsub(tostring(text or ""), "<font[^>]*>", ""), "</font>", ""))
end

-- display text. o = { t, s, c, x, y, w, h | pos, size, anchor, ax, ay, st (0 = none), sh (hard drop shadow),
--   wrap, rich, fit (false = fixed size), z, name, font, ink, rot }. Text shrinks to its box by default.
local function txt(parent, o)
	local size = o.s or 30
	local props = {
		Name = o.name or "T", BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = o.font or FONT, Text = o.t or "",
		TextSize = size, TextColor3 = o.c or WHITE, ZIndex = o.z or 3, Rotation = o.rot or 0,
		Position = o.pos or O(o.x or 0, o.y or 0), Size = o.size or (o.w and O(o.w, o.h or size * 1.2)) or S(1, 1), AnchorPoint = o.anchor or V0,
		TextXAlignment = AX[o.ax or "C"], TextYAlignment = AY[o.ay or "M"], TextWrapped = o.wrap == true, RichText = o.rich == true,
	}
	local thick = o.st or math.max(1.2, size * 0.094)
	local function make(p, parentTo)
		local l = new("TextLabel", p, parentTo)
		if o.fit ~= false then
			l.TextScaled = true
			new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.min(type(o.fit) == "number" and o.fit or 8, size) }, l)
		end
		if thick > 0 then
			stroke(l, thick, o.ink or INK, 0, true)
		end
		return l
	end
	if o.sh then
		-- the twin underneath is the CSS text-shadow (0 .087em ink); the visible label rides on it
		local face = props.TextColor3
		props.TextColor3 = o.ink or INK
		props.Name = (o.name or "T") .. "Shadow"
		local shadow = make(props, parent)
		if o.rich then
			shadow.Text = plain(o.t)
		end
		props.TextColor3 = face
		props.Name = "Face"
		props.Position = O(0, -math.max(1.5, size * 0.087))
		props.Size = S(1, 1)
		props.AnchorPoint = V0
		props.Rotation = 0
		local l = make(props, shadow)
		ui.shadowOf[l] = shadow
		return l
	end
	return make(props, parent)
end

local function setT(l, text)
	if l and l.Text ~= text then
		l.Text = text
		local s = ui.shadowOf[l]
		if s then
			s.Text = s.RichText and plain(text) or text
		end
	end
end

-- image id for a key: this module's uploads, "@key" = ReplicatedStorage.Ocean.AssetIds.images[key]
local function imageId(key)
	if not key then
		return ""
	end
	if string.sub(key, 1, 1) == "@" then
		local images = AssetIds.images
		return (type(images) == "table" and images[string.sub(key, 2)]) or ""
	end
	local id = IMAGES[key]
	return id and ("rbxassetid://" .. id) or ""
end

local function img(parent, key, x, y, w, h, props)
	local i = new("ImageLabel", {
		Name = "Img", BackgroundTransparency = 1, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Fit, ZIndex = 2,
		Position = O(x or 0, y or 0), Size = (w and O(w, h)) or S(1, 1), Image = imageId(key),
	}, nil)
	if props then
		for k, v in pairs(props) do
			i[k] = v
		end
	end
	i.Parent = parent
	return i
end

-- one cell of the fx/bits sheet
local function bit(parent, name, x, y, w, h, props)
	local r = BITS[name]
	local i = img(parent, "fx/bits", x, y, w, h, props)
	i.Name = name
	i.ImageRectOffset = Vector2.new(r[1], r[2])
	i.ImageRectSize = Vector2.new(r[3], r[4])
	return i
end

local function setBit(i, name)
	local r = BITS[name]
	i.ImageRectOffset = Vector2.new(r[1], r[2])
	i.ImageRectSize = Vector2.new(r[3], r[4])
end

-- the stud texture of the mockup, tiled (the game's own "ui/icon/studs"; invisible when missing)
local function dots(parent, inset, radius, tile, alpha)
	local d = img(parent, "@ui/icon/studs", inset, inset, nil, nil, { Name = "Dots", Size = P(1, -2 * inset, 1, -2 * inset), ScaleType = Enum.ScaleType.Tile, TileSize = O(tile or 28, tile or 28), ZIndex = 1, ImageTransparency = alpha or 0 })
	if radius and radius > 0 then
		corner(d, radius)
	end
	return d
end

local function tween(obj, seconds, props, style, direction, delaySeconds)
	if obj == nil then
		return nil
	end
	local ok, tw = pcall(function()
		return TweenService:Create(obj, TweenInfo.new(math.max(0.001, seconds or 0.2), style or QUAD, direction or OUT, 0, false, delaySeconds or 0), props)
	end)
	if ok and tw then
		tw:Play()
		return tw
	end
	return nil
end

-- springy entrance on a UIScale (reduced motion: just there)
local function pop(scaleObj, from, seconds, to, delaySeconds)
	if scaleObj == nil then
		return
	end
	to = to or 1
	if still() then
		scaleObj.Scale = to
		return
	end
	scaleObj.Scale = from
	tween(scaleObj, seconds or 0.3, { Scale = to }, BACK, OUT, delaySeconds)
end

-- hover 1.038, press 0.952 on a UIScale, like the mockup's buttons
local function pressable(btn, sc)
	local function to(v, t, style)
		if still() then
			sc.Scale = 1
		else
			tween(sc, t, { Scale = v }, style)
		end
	end
	btn.MouseButton1Down:Connect(function()
		to(0.952, 0.07)
	end)
	btn.MouseButton1Up:Connect(function()
		to(1, 0.2, BACK)
	end)
	btn.MouseLeave:Connect(function()
		to(1, 0.14)
	end)
	btn.MouseEnter:Connect(function()
		if not UIS.TouchEnabled or UIS.MouseEnabled then
			to(1.038, 0.13)
		end
	end)
	btn.SelectionGained:Connect(function()
		to(1.038, 0.13)
	end)
	btn.SelectionLost:Connect(function()
		to(1, 0.14)
	end)
end

-- The mockup's ".push" button / ".face": rounded box, dark border, gradient, top highlight, bottom
-- shade, faint inner ring, hard drop shadow, stud dots and a diagonal shine. Sizes are the CSS outer box.
-- o = { x, y, w, h, r, b, bg, rot, ink, hi, hiA, lo, loA, loC, ring, ringA, drop, dropA, btn, shine, dots,
--       z, name, press }  ->  { f = holder, body, sc, grad, line }
local function face(parent, o)
	local r, b, w, h = o.r or 15, o.b or 4.5, o.w or 100, o.h or 65
	local holder = fr(parent, (o.x or 0) + w / 2, (o.y or 0) + h / 2, w, h, { Name = o.name or "Face", AnchorPoint = VC, ZIndex = o.z or 2 })
	local rec = { f = holder, sc = new("UIScale", nil, holder), w = w, h = h }
	local drop = o.drop or 4
	if drop > 0 then
		box(holder, 0, drop, nil, nil, H("0b071c"), r, o.dropA or 0.6, { Name = "Drop" })
	end
	local body = new(o.btn and "TextButton" or "Frame", { Name = "Body", BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2 }, holder)
	if o.btn then
		body.Text = ""
		body.AutoButtonColor = false
	end
	corner(body, r)
	rec.body = body
	rec.line = stroke(body, b, o.ink and H(o.ink) or INK)
	rec.grad = grad(body, o.rot or 90, o.bg or BG.gum)
	if o.dots then
		dots(body, b, r - b, type(o.dots) == "number" and o.dots or 28)
	end
	local inner = math.max(8, h - 2 * b)
	local gl = box(body, b, b, nil, nil, WHITE, math.max(2, r - b), 0, { Name = "Gloss", Size = P(1, -2 * b, 1, -2 * b), ZIndex = 2 })
	local lo = H(o.loC or "0b0325")
	local hiF, loF = clamp((o.hi or 4) / inner, 0.01, 0.45), clamp((o.lo or 7) / inner, 0.01, 0.45)
	local hiA, loA = o.hiA or 0.7, o.loA or 0.2
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, WHITE), ColorSequenceKeypoint.new(0.5, WHITE), ColorSequenceKeypoint.new(0.5, lo), ColorSequenceKeypoint.new(1, lo) }),
		Transparency = nseq({ 0, 1 - hiA, hiF, 1 - hiA, hiF + 0.001, 1, 1 - loF - 0.001, 1, 1 - loF, 1 - loA, 1, 1 - loA }),
	}, gl)
	if (o.ring or 3) > 0 then
		stroke(gl, o.ring or 3, WHITE, 1 - (o.ringA or 0.4))
	end
	if o.shine ~= false then
		local sh = box(body, b, b, nil, nil, WHITE, math.max(2, r - b), 0, { Name = "Shine", Size = P(1, -2 * b, 1, -2 * b), ZIndex = 2 })
		new("UIGradient", { Rotation = 26, Transparency = SHINE }, sh)
	end
	if o.btn and o.press ~= false then
		pressable(body, rec.sc)
	end
	return rec
end

-- text button on a face. Returns the face record with .label
local function textButton(parent, o, text, size, color)
	o.btn = true
	local f = face(parent, o)
	f.label = txt(f.body, { t = text, s = size or 34, c = color, x = 8, y = 0, w = f.w - 16, h = f.h - 4, sh = true, z = 4 })
	return f
end

-- price button: [robux | cash icon] + number, or a plain word. setPrice(f, mode, text)
--   modes: "robux" "cash" (icon + text, green / gold)  "word" (blue)  "equip" (green)  "off" (slate)
local function priceButton(parent, o, size)
	o.btn = true
	o.bg = o.bg or BG.fresh
	local f = face(parent, o)
	f.baseBg = o.bg
	f.size = size or 39
	local icon = math.min(f.h * 0.74, f.size * 1.22)
	f.iconW = icon
	f.row = fr(f.body, 0, 0, nil, nil, { Name = "Row", Size = P(1, 0, 1, -4), ZIndex = 4 })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, f.size * 0.16), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, f.row)
	f.pre = txt(f.row, { name = "Pre", s = f.size, w = 10, h = f.h - 6, fit = false, sh = true })
	local preOuter = ui.shadowOf[f.pre]
	preOuter.AutomaticSize = Enum.AutomaticSize.X
	preOuter.Size = O(0, f.h - 6)
	preOuter.LayoutOrder = 1
	preOuter.Visible = false
	f.preOuter = preOuter
	f.icon = img(f.row, "icon/price", 0, 0, icon, icon, { LayoutOrder = 2, ZIndex = 4 })
	f.text = txt(f.row, { name = "Num", s = f.size, w = 10, h = f.h - 6, fit = false, sh = true })
	local outer = ui.shadowOf[f.text]
	outer.AutomaticSize = Enum.AutomaticSize.X
	outer.Size = O(0, f.h - 6)
	outer.LayoutOrder = 3
	f.word = txt(f.body, { name = "Word", s = math.min(f.size, 30), x = 8, y = 0, w = f.w - 16, h = f.h - 4, sh = true, z = 4 })
	ui.shadowOf[f.word].Visible = false
	return f
end

local function setPrice(f, mode, text, prefix)
	local key = mode .. "|" .. tostring(text) .. "|" .. tostring(prefix)
	if f.key == key then
		return
	end
	f.key = key
	local priced = mode == "robux" or mode == "cash"
	f.row.Visible = priced
	ui.shadowOf[f.word].Visible = not priced
	if priced then
		f.icon.Image = imageId(mode == "robux" and "icon/price" or "icon/cash")
		setT(f.text, tostring(text))
		f.preOuter.Visible = prefix ~= nil
		if prefix then
			setT(f.pre, prefix)
		end
		-- a long amount ("$999.99Qad") gets smaller type, so the row stays inside a narrow button
		local chars = #tostring(text) + (prefix and (#prefix + 1) or 0)
		local size = math.max(8, math.min(f.size, floor((f.w - 24 - f.iconW - f.size * 0.32) / (math.max(1, chars) * 0.56))))
		for _, l in ipairs({ f.text, ui.shadowOf[f.text], f.pre, ui.shadowOf[f.pre] }) do
			l.TextSize = size
		end
		f.grad.Color = cseq(f.baseBg)
	else
		setT(f.word, tostring(text))
		f.word.TextColor3 = mode == "off" and H("d5daf0") or WHITE
		f.grad.Color = cseq(mode == "off" and BG.slate or (mode == "equip" and BG.fresh or (mode == "buy" and f.baseBg or BG.blue)))
	end
end

----------------------------------------------------------------------------------------
-- sound (the kit's nine cues), toast
----------------------------------------------------------------------------------------
playSound = function(name)
	if not LuckyShop.soundOn or ui.preview then
		return
	end
	local id = SOUNDS[name]
	if not id then
		return
	end
	pcall(function()
		local s = ui.sounds[name]
		if not s or s.Parent == nil then
			s = new("Sound", { Name = "LuckyShop_" .. name, SoundId = "rbxassetid://" .. id, Volume = name == "click" and 0.28 or 0.45 }, SoundService)
			ui.sounds[name] = s
		end
		s.TimePosition = 0
		s:Play()
	end)
end

local function stopSound(name)
	local s = ui.sounds[name]
	if s and s.Parent then
		pcall(function()
			s:Stop()
		end)
	end
end

----------------------------------------------------------------------------------------
-- animated decoration. One loop moves everything (30 Hz); reduced motion freezes it.
----------------------------------------------------------------------------------------
local function animate(rec)
	anim[#anim + 1] = rec
	return rec
end

-- slow turning light rays behind an icon (the mockup's .spinLight)
local function rays(parent, cx, cy, size, alpha, grp, z)
	local r = img(parent, "fx/rays", cx, cy, size, size, { Name = "Rays", AnchorPoint = VC, ImageTransparency = 1 - (alpha or 1), ZIndex = z or 1 })
	animate({ kind = "spin", obj = r, period = 28, grp = grp })
	return r
end

-- gentle float: y in +-amp (fraction of height), rotation between r0 and r1, like pearlBob / swim / bobSlam
local function float(obj, period, amp, r0, r1, lag, grp)
	animate({ kind = "float", obj = obj, period = period, amp = amp * obj.Size.Y.Offset, r0 = r0, r1 = r1, lag = lag or 0, base = obj.Position, grp = grp })
end

-- twinkling four-point stars and rising bubbles over an area w x h (the mockup's bits())
local function sparkle(parent, w, h, stars, bubbles, grp, z)
	local layer = fr(parent, 0, 0, w, h, { Name = "Shine", ZIndex = z or 3 })
	local tints = { WHITE, H("98fbff"), H("fffaa1") }
	for i = 0, stars + bubbles - 1 do
		local bubble = i >= stars
		local size = 9 + (i * 8) % 19
		local x, y = ((i * 41.37) % 99) / 100 * w, h - ((i * 17.4) % 97) / 100 * h
		local life = (bubble and 4.5 or 0.7) + (i * 0.85) % 1.9
		if bubble then
			local b = bit(layer, "bubble", x, h, size, size, { AnchorPoint = VC, ImageTransparency = 1 })
			animate({ kind = "rise", obj = b, x = x, h = h, life = life, when = i * 0.365, grp = grp })
		else
			local s = bit(layer, "star", x, y, size * 1.25, size * 1.25, { AnchorPoint = VC, ImageColor3 = tints[i % 3 + 1] })
			animate({ kind = "twink", obj = s, base = size * 1.25, life = life, when = i * 0.365, grp = grp })
		end
	end
	return layer
end

local function stepAnim(dt)
	st.clock += dt
	local t = st.clock
	local frozen = still()
	local list = ui.list
	local top, bottom = -1e9, 1e9
	if list and list.Parent and st.u > 0 then
		local scale = (list.CanvasSize.Y.Offset > 0 and list.AbsoluteCanvasSize.Y > 0) and (list.CanvasSize.Y.Offset / list.AbsoluteCanvasSize.Y) or 1
		top = list.CanvasPosition.Y * scale - 60
		bottom = top + list.AbsoluteWindowSize.Y * scale + 120
	end
	for i = #anim, 1, -1 do
		local a = anim[i]
		local o = a.obj
		if o.Parent == nil then
			table.remove(anim, i)
		else
			local grp = a.grp
			local sec = grp and secs[grp]
			if sec == nil or (sec.y + sec.h > top and sec.y < bottom) then
				local kind = a.kind
				if kind == "spin" then
					if not frozen then
						o.Rotation = (t / a.period * 360) % 360
					end
				elseif kind == "float" then
					local k = frozen and 0 or sin((t + a.lag) / a.period * 2 * PI)
					local b = a.base
					o.Position = UDim2.new(b.X.Scale, b.X.Offset, b.Y.Scale, b.Y.Offset + a.amp * k)
					o.Rotation = a.r0 + (a.r1 - a.r0) * (0.5 + 0.5 * k)
				elseif kind == "twink" then
					if frozen then
						o.ImageTransparency = 0.45
						o.Size = O(a.base * 0.65, a.base * 0.65)
						o.Rotation = 0
					else
						local k = 0.5 - 0.5 * cos((t + a.when) / a.life * PI)
						o.ImageTransparency = 1 - (0.12 + 0.88 * k)
						local sz = a.base * (0.41 + 0.71 * k)
						o.Size = O(sz, sz)
						o.Rotation = -15 + 40 * k
					end
				elseif kind == "rise" then
					if frozen then
						o.ImageTransparency = 1
					else
						local k = ((t + a.when) / a.life) % 1
						local alpha = (k < 0.1) and (k * 8) or ((k < 0.65) and (0.8 - (k - 0.1) * 0.51) or (0.52 * (1 - (k - 0.65) / 0.35)))
						o.ImageTransparency = 1 - alpha
						o.Position = O(a.x + 30 * k, a.h * 1.1 - a.h * 1.27 * k)
					end
				elseif kind == "hue" then
					if not frozen then
						o.Rotation = (t / a.period * 360) % 360
					end
				elseif kind == "sweep" then
					-- a diagonal glint crossing a button every 4.2 s
					local k = frozen and -1 or (((t + (a.when or 0)) / a.period) % 1)
					local p = (k < 0.41) and -1.2 or (-1.2 + 2.4 * math.min(1, (k - 0.41) / 0.31))
					o.Offset = Vector2.new(p, 0)
				elseif kind == "spray" then
					if frozen then
						o.ImageTransparency = 1
					else
						local k = ((t + a.when) / 2.55) % 1
						local e = 1 - (1 - k) * (1 - k)
						o.ImageTransparency = 1 - ((k < 0.31) and (k / 0.31) or (1 - (k - 0.31) / 0.69))
						local sz = a.size * (0.05 + 1.08 * e)
						o.Size = O(sz, sz)
						o.Position = O(a.x + a.dx * e, a.y - 110 * e)
						o.Rotation = 45 * e
					end
				elseif kind == "fn" then
					a.fn(t, frozen, dt)
				end
			end
		end
	end
end

----------------------------------------------------------------------------------------
-- layout classes: the mockup's three CSS layouts, in its own design unit `u`
--   wide  (desktop, tablet landscape)   u = min(W / 1408.5, H / 952.4)   room 1200 wide, tab rail on the left
--   short (phone landscape, H <= 560)   u = min(W / 1428.6, H / 757.6)
--   tall  (portrait, W / H <= 1.1)      u = min(W / 769.2, H / 781.25)   room 715 wide, tabs in a row
----------------------------------------------------------------------------------------
local function screenSize()
	if ui.force and ui.force.size then
		return ui.force.size
	end
	local size = ui.gui and ui.gui.AbsoluteSize or Vector2.new(0, 0)
	if size.X < 2 or size.Y < 2 then
		local cam = Workspace.CurrentCamera
		size = cam and cam.ViewportSize or Vector2.new(1600, 900)
		if size.X < 2 or size.Y < 2 then
			size = Vector2.new(1600, 900)
		end
	end
	return size
end

local function metrics()
	local size = screenSize()
	local w, h = size.X, size.Y
	local cls, u
	if w / h <= 1.1 then
		cls, u = "tall", math.min(w / 769.2, h / 781.25)
	elseif h <= 560 then
		cls, u = "short", math.min(w / 1428.6, h / 757.6)
	else
		cls, u = "wide", math.min(w / 1408.5, h / 952.4)
	end
	return cls, u, w / u, h / u
end

local K = {}
local function setSizes()
	local tall, short = st.cls == "tall", st.cls == "short"
	K.tall = tall
	K.short = short
	K.roomW = tall and 715 or 1200
	K.roomH = tall and math.min(0.91 * st.vh, 1480) or (short and 0.94 * st.vh or math.min(0.91 * st.vh, 1000))
	K.offX = tall and 0 or 37
	K.headH = tall and 95 or (short and 91 or 103)
	K.headOver = tall and 10 or 16
	K.padX = tall and 10 or 17
	K.contentW = K.roomW - 14 - (tall and 5 or 9) - 2 * K.padX - (tall and 4 or 12)
	K.navTop = short and 3 or 19
	K.navH = tall and 92 or (short and 89 or 103)
	K.navGap = tall and 4 or (short and 4 or 8)
	K.navFont = tall and 22 or (short and 21 or 24)
	K.popW = tall and math.min(735, 0.91 * st.vw) or 735
	K.popWide = tall and math.min(960, 0.91 * st.vw) or (short and math.min(0.92 * st.vw, 1280) or 960)
	K.popMaxH = (tall and 0.89 or 0.9) * st.vh
end

----------------------------------------------------------------------------------------
-- toast (the mockup's #shopToast); falls back to the HUD's toast when the shop is closed
----------------------------------------------------------------------------------------
toast = function(text)
	if not (st.open and ui.toast and ui.toast.Parent) then
		local hud = deps.HUD
		if type(hud) == "table" and type(hud.toast) == "function" then
			pcall(hud.toast, text)
		end
		return
	end
	st.toastGen += 1
	local gen = st.toastGen
	ui.toastLabel.Text = text
	ui.toast.Size = O(math.min(st.vw * 0.91, #text * 17 + 70), 66)
	ui.toast.Visible = true
	pop(ui.toastScale, 0.8, 0.22)
	task.delay(2.05, function()
		if st.toastGen == gen and ui.toast and ui.toast.Parent then
			ui.toast.Visible = false
		end
	end)
end

-- which section is under the reading line: light its tab
local function follow()
	local list = ui.list
	if not list or not list.Parent then
		return
	end
	local full = list.CanvasSize.Y.Offset
	local abs = list.AbsoluteCanvasSize.Y
	local scale = (full > 0 and abs > 0) and (full / abs) or 1
	local top = list.CanvasPosition.Y * scale
	local windowH = list.AbsoluteWindowSize.Y * scale
	local line = top + windowH * 0.21
	local current = SECTIONS[1].id
	for _, s in ipairs(SECTIONS) do
		local sec = secs[s.id]
		if sec and sec.y - 12 <= line then
			current = s.id
		end
	end
	if full - top - windowH < 3 and full > windowH then
		current = (st.jumpTarget == "trails") and "trails" or "boosts"
	end
	if current ~= st.tab or not ui.navLit then
		st.tab = current
		ui.navLit = true
		for id, nb in pairs(navBtns) do
			nb.set(id == current)
		end
	end
end

jump = function(id, instant)
	local list = ui.list
	local sec = secs[id]
	if not list or not list.Parent or not sec then
		return
	end
	st.jumpTarget = id
	local full = list.CanvasSize.Y.Offset
	local k = ui.pxScale or st.u
	local abs = list.AbsoluteCanvasSize.Y
	if abs > 0 and full > 0 then
		k = abs / full
	else
		abs = full * k -- not laid out yet (just built)
	end
	local windowH = list.AbsoluteWindowSize.Y
	if windowH <= 0 then
		windowH = list.Size.Y.Offset * k
	end
	local target = (id == "pearls") and 0 or clamp((sec.y - 10) * k, 0, math.max(0, abs - windowH))
	if instant or still() then
		list.CanvasPosition = Vector2.new(0, target)
	else
		tween(list, 0.28, { CanvasPosition = Vector2.new(0, target) })
	end
	task.defer(follow)
end

----------------------------------------------------------------------------------------
-- shared pieces
----------------------------------------------------------------------------------------
local W, B, Pop, Dock, FX = {}, {}, {}, {}, {}

function W.show(gui, on)
	if gui == nil then
		return
	end
	if gui:IsA("LayerCollector") then
		gui.Enabled = on
	else
		gui.Visible = on
	end
end

function W.onTap(btn, fn, quiet)
	btn.Activated:Connect(function()
		if not quiet then
			playSound("click")
		end
		local ok, err = pcall(fn)
		if not ok then
			warn("[LuckyShop] " .. tostring(err))
		end
	end)
end

-- soft round light (the mockup's radial gradients), centred on cx, cy
function W.glow(parent, cx, cy, w, h, hex, alpha, z)
	return bit(parent, "glow", cx, cy, w, h, { AnchorPoint = VC, ImageColor3 = H(hex), ImageTransparency = 1 - alpha, ZIndex = z or 1, ScaleType = Enum.ScaleType.Stretch })
end

-- fade a txt() label (face, shadow twin and both outlines)
function W.fadeText(label, alpha)
	local t = 1 - clamp(alpha, 0, 1)
	for _, l in ipairs({ label, ui.shadowOf[label] }) do
		l.TextTransparency = t
		local s = l:FindFirstChildOfClass("UIStroke")
		if s then
			s.Transparency = t
		end
	end
end

function W.pad()
	local ok, t = pcall(function()
		return UIS:GetLastInputType()
	end)
	return ok and t ~= nil and string.find(t.Name, "Gamepad") ~= nil
end

-- gamepad focus (only while a gamepad is the active input, so mouse and touch never see the box)
function W.select(obj)
	if ui.preview then
		return
	end
	pcall(function()
		if obj and obj.Parent and W.pad() then
			GuiService.SelectedObject = obj
		elseif obj == nil then
			local cur = GuiService.SelectedObject
			if cur and ui.gui and cur:IsDescendantOf(ui.gui) then
				GuiService.SelectedObject = nil
			end
		end
	end)
end

-- a Robux item was tapped: ask the server for the offer, then show the checkout
function W.buy(key)
	local ok, reason = available(key)
	if not ok then
		showPopup("unavailable", reason)
		return
	end
	local stamp = { state = "wait", at = os.clock() }
	st.offers[key] = stamp
	send("Shop", "offer", key)
	showPopup("checkout", key)
	task.delay(8, function()
		if st.offers[key] == stamp and stamp.state == "wait" then
			st.offers[key] = { state = "none", at = os.clock(), reason = "timeout" }
			if st.popup == "checkout" and st.popupArg == key then
				W.reshow()
			end
			refreshAll(true)
		end
	end)
end

-- a tank-cash item was tapped (the server checks the balance again). Affordability is an exact
-- BigCash comparison of digit strings; the request also goes out when the price is within 1.5 s of
-- income, because the server's own balance may already be there.
function W.cashBuy(price, action, arg)
	if Cash then
		price = (cashStr(price))
		local have = coinsNow()
		if BigCash.compare(price, have) > 0 and BigCash.compare(price, coinsNow(1.5)) > 0 then
			showPopup("broke", BigCash.sub(price, have))
			return
		end
	else
		local short = num(price, 0) - coinsNow()
		if short > st.rate * 1.5 + 1 then
			showPopup("broke", math.ceil(short))
			return
		end
	end
	playSound("buy")
	send("Shop", action, arg)
end

-- the mockup's ".offerFrame": dark outline, rounded, clipped content, light inner border on top.
-- o = { name, r, ink, ring, ringA, bg, rot }  ->  holder, body
function W.offerFrame(parent, x, y, w, h, o)
	o = o or {}
	local r = o.r or 24
	local holder = fr(parent, x, y, w, h, { Name = o.name or "Offer", ZIndex = o.z or 2 })
	box(holder, 0, 4, nil, nil, Color3.new(0, 0, 0), r, 0.6, { Name = "Drop" })
	local back = box(holder, 0, 0, nil, nil, o.color and H(o.color) or WHITE, r, 0, { Name = "Back", ZIndex = 2 })
	if o.bg then
		grad(back, o.rot or 90, o.bg)
	end
	-- content is clipped a little inside the outline (a rounded box cannot clip its corners): the
	-- seam hides under the inner border
	local inset = math.ceil(r * 0.3)
	local clip = fr(back, inset, inset, w - 2 * inset, h - 2 * inset, { Name = "Clip", ClipsDescendants = true })
	local body = fr(clip, -inset, -inset, w, h, { Name = "Body" })
	local edge = fr(holder, 0, 0, nil, nil, { Name = "Edge", ZIndex = 6 })
	corner(edge, r)
	stroke(edge, 5, o.ink and H(o.ink) or INK)
	local ring = fr(holder, 5, 5, nil, nil, { Name = "Ring", Size = P(1, -10, 1, -10), ZIndex = 6 })
	corner(ring, r - 5)
	stroke(ring, 4, o.ring and H(o.ring) or WHITE, 1 - (o.ringA or 0.58))
	return holder, body
end

-- section title between two fading lines; returns its height
function W.divider(parent, y, w, text)
	local h = 58
	local f = fr(parent, 0, y, w, h, { Name = "Divider" })
	local pillW = #text * 18.5 + 140
	local line = (w - pillW) / 2 - 21
	for side = 0, 1 do
		local l = box(f, side == 0 and 0 or (w - line), h / 2 - 3, line, 3, H("a7b9e0"), nil, 0, { Name = "Line" })
		new("UIGradient", { Rotation = side == 0 and 0 or 180, Transparency = nseq({ 0, 1, 1, 0 }) }, l)
	end
	local pill = box(f, (w - pillW) / 2, 0, pillW, h - 4, WHITE, 29, 0, { Name = "Pill" })
	grad(pill, 90, "424d75 202942")
	stroke(pill, 3.5, H("09071a"))
	txt(pill, { t = text, s = 33, x = 10, y = 3, w = pillW - 20, h = 42, sh = true })
	return h
end

-- the small dark "ODDS" button
function W.oddsButton(parent, x, y, w, h, bgHex, ringHex, size)
	local holder = fr(parent, x + w / 2, y + h / 2, w, h, { Name = "Odds", AnchorPoint = VC, ZIndex = 4 })
	local sc = new("UIScale", nil, holder)
	local b = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = H(bgHex), BackgroundTransparency = 0.2, BorderSizePixel = 0, Size = S(1, 1) }, holder)
	corner(b, 15)
	stroke(b, 4, INK)
	local ring = fr(b, 4, 4, nil, nil, { Name = "Ring", Size = P(1, -8, 1, -8) })
	corner(ring, 11)
	stroke(ring, 2, H(ringHex))
	txt(b, { t = "ODDS", s = size or 23, x = 6, y = 0, w = w - 12, h = h - 3, sh = true, z = 3 })
	pressable(b, sc)
	return b
end

-- yellow corner badge on an icon ("2x", "+3")
function W.flag(parent, iw, text)
	local fw, fh = math.max(2, #text) * 19 + 34, 49
	local f = box(parent, iw * 1.02 - fw, iw * 0.94 - fh, fw, fh, WHITE, 17, 0, { Name = "Flag", Rotation = -10, ZIndex = 4 })
	grad(f, 90, "fff887 ffac03")
	stroke(f, 4, INK)
	local l = txt(f, { t = text, s = 29, x = 4, y = 0, w = fw - 8, h = fh - 3, sh = true, z = 5 })
	return f, l
end

-- header balance pill: icon + amount, as wide as its text
function W.wallet(parent, iconKey, color, size, order)
	local tall = K.tall
	local h = tall and 53 or 56
	local b = new("TextButton", { Name = "Wallet", Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BackgroundTransparency = tall and 0 or 0.14, BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.X, Size = O(0, h), LayoutOrder = order or 1, ZIndex = 6 }, parent)
	corner(b, 17)
	grad(b, 90, tall and "091937 091937" or "432141 1c142b")
	new("UIPadding", { PaddingLeft = UDim.new(0, tall and 44 or 54), PaddingRight = UDim.new(0, 16) }, b)
	local label = txt(b, { name = "Amount", s = size, c = color, w = 10, h = h - 3, fit = false, sh = true, z = 7 })
	local outer = ui.shadowOf[label]
	outer.AutomaticSize = Enum.AutomaticSize.X
	outer.Size = O(0, h - 3)
	local ic = tall and 58 or 72
	img(outer, iconKey, -(tall and 44 or 54) - 18, (h - 3 - ic) / 2, ic, ic, { ZIndex = 7 })
	return { btn = b, label = label }
end

----------------------------------------------------------------------------------------
-- the room: header, tab rail, settings, body
----------------------------------------------------------------------------------------
function B.header(room)
	local tall = K.tall
	local over = K.headOver
	local hw, hh = K.roomW + 2 * over, K.headH
	local head = face(room, { name = "Head", x = -over, y = 0, w = hw, h = hh, r = 19, b = 6, bg = BG.head, rot = 22, hi = 6, hiA = 0.47, lo = 9, loA = 0.27, loC = "a93d00", ring = 0, drop = 5, dropA = 0.5, shine = false, z = 7 })
	head.body.Active = true
	local scales = img(head.body, "fx/scales", 6, 6, nil, nil, { Name = "Scales", Size = P(1, -12, 1, -12), ScaleType = Enum.ScaleType.Tile, TileSize = O(48, 34), ZIndex = 1 })
	corner(scales, 13)
	local c = fr(head.f, 0, 0, hw, hh, { Name = "Content", ZIndex = 5 })
	img(c, "icon/shop", 14 + (tall and -15 or -8), tall and -23 or -31, tall and 112 or 143, tall and 106 or 136, { Rotation = -10, ZIndex = 6 })
	txt(c, { t = "Shop", s = tall and 52 or 65, c = H("fffef1"), x = 14 + (tall and 97 or 139), y = 0, w = tall and 150 or 190, h = hh - 6, ax = "L", sh = true, z = 6 })
	-- close
	local xw, xh = tall and 64 or 78, tall and 66 or 74
	local close = textButton(c, { name = "Close", x = hw - 14 - xw, y = (hh - xh) / 2 - 1, w = xw, h = xh, bg = BG.hot, z = 6 }, "X", tall and 39 or 44)
	W.onTap(close.body, function()
		LuckyShop.close()
	end, true)
	ui.closeBtn = close.body
	-- gift (preview only: coming soon)
	local gw, gh = tall and 160 or 182, tall and 66 or 74
	local gx = hw - 14 - xw - 12 - gw
	local pad = tall and 59 or 70
	local gift = textButton(c, { name = "Gift", x = gx, y = (hh - gh) / 2 - 1, w = gw, h = gh, bg = BG.blue, z = 6 }, "GIFT!", tall and 32 or 36)
	local giftOuter = ui.shadowOf[gift.label]
	giftOuter.Position = O(pad, 0)
	giftOuter.Size = O(gw - pad - 10, gh - 4)
	img(gift.f, "icon/gift", tall and -25 or -30, tall and -14 or -16, tall and 85 or 102, tall and 83 or 95, { Rotation = -10, ZIndex = 5 })
	local soon = box(gift.f, gw - 56, -11, 66, 26, WHITE, 9, 0, { Name = "Soon", Rotation = 7, ZIndex = 6 })
	grad(soon, 90, "ffd02e ff3979")
	stroke(soon, 2, INK)
	txt(soon, { t = "SOON", s = 16, x = 2, y = 0, w = 62, h = 24, z = 7 })
	W.onTap(gift.body, function()
		showPopup("gift")
	end)
	-- balances: saved slam charges and tank cash
	local bal
	if tall then
		bal = fr(room, K.roomW * 0.04, 99, K.roomW * 0.92, 53, { Name = "Balances", ZIndex = 6 })
	else
		bal = fr(c, 0, (hh - 56) / 2 - 2, gx - 40, 56, { Name = "Balances", ZIndex = 6 })
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 29), SortOrder = Enum.SortOrder.LayoutOrder }, bal)
	end
	local slam = W.wallet(bal, "icon/slam", H("c5ff77"), tall and 33 or 30, 1)
	local cash = W.wallet(bal, "icon/cash", H("83ff42"), 33, 2)
	if tall then
		slam.btn.Position = O(18, 0)
		cash.btn.AnchorPoint = Vector2.new(1, 0)
		cash.btn.Position = P(1, 0, 0, 0)
	end
	ui.cashLabel = cash.label
	W.onTap(slam.btn, function()
		if charges() > 0 and eligible() then
			showPopup("slamOdds")
		else
			jump("slams")
		end
	end)
	W.onTap(cash.btn, function()
		jump("cash")
	end)
	dyn[#dyn + 1] = function()
		setT(slam.label, plural(charges(), "slam"))
		slam.btn.Visible = lucky().eligible ~= false or charges() > 0
	end
end

function B.nav(room)
	local tall, n = K.tall, #SECTIONS
	for i, s in ipairs(SECTIONS) do
		local w, h, x, y = 113, K.navH, -113, K.headH + K.navTop + (i - 1) * (K.navH + K.navGap)
		if tall then
			w = (K.roomW - 38 - (n - 1) * K.navGap) / n
			x = 19 + (i - 1) * (w + K.navGap)
			y = K.headH + 70
		end
		local ext = tall and 0 or 24 -- the square right side hides under the body
		local r = tall and 14 or 20
		local f = face(room, { name = "Nav_" .. s.id, x = x, y = y, w = w + ext, h = h, r = r, b = tall and 4 or 5, bg = s.bg, rot = 60, dots = 24, hi = 4, hiA = 0.47, lo = 7, loA = 0.31, loC = "111437", ring = 3, ringA = 0.33, drop = 4, btn = true, press = false, shine = false, z = tall and 5 or 3 })
		local iw, ih = tall and 66 or 86, tall and 60 or (K.navH - 27)
		img(f.body, s.icon, (w - iw) / 2, tall and -1 or 0, iw, ih, { ZIndex = 4 })
		txt(f.body, { t = s.name, s = K.navFont, x = 2, y = h - K.navFont - 15, w = w - 4, h = K.navFont + 8, sh = true, z = 5 })
		local sel = fr(f.body, 5, 5, nil, nil, { Name = "Sel", Size = P(1, -10, 1, -10), ZIndex = 5, Visible = false })
		corner(sel, r - 5)
		stroke(sel, 5, H("fff07b"))
		local tip = nil
		if not tall then
			tip = bit(room, "arrow", -2, y + h * 0.32, 20, 34, { ImageColor3 = H("ffeb60"), ScaleType = Enum.ScaleType.Stretch, ZIndex = 9, Visible = false })
		end
		navBtns[s.id] = {
			btn = f.body,
			set = function(on)
				sel.Visible = on
				if tip then
					tip.Visible = on
					f.f.Position = O(x + (w + ext) / 2 - (on and 3 or 0), y + h / 2)
					if still() then
						f.sc.Scale = on and 1.06 or 1
					else
						tween(f.sc, 0.14, { Scale = on and 1.06 or 1 })
					end
				end
			end,
		}
		W.onTap(f.body, function()
			jump(s.id)
		end)
	end
end

-- sound and motion toggles
function W.syncToggles()
	if ui.soundIcon and ui.soundIcon.Parent then
		setBit(ui.soundIcon, LuckyShop.soundOn and "sound_on" or "sound_off")
		ui.soundGrad.Color = cseq(LuckyShop.soundOn and "254b7d 0d1840" or "635479 271952")
	end
	if ui.motionIcon and ui.motionIcon.Parent then
		setBit(ui.motionIcon, still() and "play" or "pause")
		ui.motionGrad.Color = cseq(still() and "635479 271952" or "254b7d 0d1840")
	end
end

function B.settings(room)
	local tall = K.tall
	local function round(i, name)
		local x = tall and (279 + (i - 1) * 64) or (K.roomW + 12)
		local y = tall and 20 or (118 + (i - 1) * 66)
		local holder = fr(room, x + 27.5, y + 27.5, 55, 55, { Name = name, AnchorPoint = VC, ZIndex = 8 })
		local sc = new("UIScale", nil, holder)
		box(holder, 0, 4, nil, nil, Color3.new(0, 0, 0), 28, 0.6, { Name = "Drop" })
		local b = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2 }, holder)
		corner(b)
		stroke(b, 4, INK)
		local g = grad(b, 90, "254b7d 0d1840")
		local icon = bit(b, "sound_on", 11, 11, 33, 33, { ZIndex = 3 })
		pressable(b, sc)
		return b, icon, g
	end
	local sound, soundIcon, soundGrad = round(1, "Sound")
	local motion, motionIcon, motionGrad = round(2, "Motion")
	ui.soundIcon, ui.soundGrad, ui.motionIcon, ui.motionGrad = soundIcon, soundGrad, motionIcon, motionGrad
	W.onTap(sound, function()
		LuckyShop.setSound(not LuckyShop.soundOn)
		playSound("click")
	end, true)
	W.onTap(motion, function()
		LuckyShop.setReducedMotion(not LuckyShop.reducedMotion)
	end)
end

function B.body(room)
	local top = K.headH - 22
	box(room, 0, top + 8, K.roomW, K.roomH - top, H("0c0524"), 26, 0.55, { Name = "BodyDrop", ZIndex = 1 })
	local body = box(room, 0, top, K.roomW, K.roomH - top, WHITE, 26, 0, { Name = "Body", ZIndex = 4, Active = true })
	grad(body, 85, "081025 111934@.3 071123@.8")
	stroke(body, 7, H("080815"))
	local ring = fr(body, 7, 7, nil, nil, { Name = "Ring", Size = P(1, -14, 1, -14) })
	corner(ring, 19)
	stroke(ring, 4, H("52607e"))
	local ly = K.tall and (K.headH + 70 + K.navH + 6) or (K.headH + 3)
	ui.list = new("ScrollingFrame", {
		Name = "List", BackgroundTransparency = 1, BorderSizePixel = 0, Position = O(9, ly), Size = O(K.roomW - 9 - (K.tall and 10 or 14), K.roomH - ly - 12),
		CanvasSize = O(0, 0), ScrollBarThickness = K.tall and 8 or 12, ScrollBarImageColor3 = H("57d6ff"), ScrollingDirection = Enum.ScrollingDirection.Y,
		VerticalScrollBarInset = Enum.ScrollBarInset.None, Selectable = false, ZIndex = 5,
	}, room)
	ui.list:GetPropertyChangedSignal("CanvasPosition"):Connect(follow)
end

----------------------------------------------------------------------------------------
-- sections of the list
----------------------------------------------------------------------------------------
-- Robux price on a tile: the live price (or the server's target price) when the item can be bought,
-- "Owned" when ownedFn says so, a clear "Unavailable" otherwise
function W.paid(btn, key, ownedFn)
	dyn[#dyn + 1] = function()
		if ownedFn and ownedFn() then
			setPrice(btn, "word", "Owned")
		elseif available(key) then
			local price = livePrice(key, nil)
			if price then
				setPrice(btn, "robux", commas(price))
			else
				setPrice(btn, "buy", "Buy")
			end
		else
			setPrice(btn, "off", "Unavailable")
		end
	end
end

-- one Mini Buddy portrait of the pearl banner (the Secret is a glowing question mark until owned)
function W.petBox(parent, i, x, yBottom, bw, bh)
	local m = MINIS[i]
	local secret = i == #MINIS
	local holder = fr(parent, x + bw / 2, yBottom - bh / 2, bw, bh, { Name = "Pet" .. i, AnchorPoint = VC, ZIndex = 4 })
	local sc = new("UIScale", nil, holder)
	if secret then
		W.glow(holder, bw / 2, bh / 2, bw * 1.55, bh * 1.5, "fba3ff", 0.6, 1)
	end
	box(holder, 0, 5, nil, nil, H("13002c"), 12, 0.5, { Name = "Drop" })
	local b = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = H("171745"), BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2 }, holder)
	corner(b, 12)
	local line = stroke(b, 4.2, secret and WHITE or H("070617"))
	if secret then
		local g = new("UIGradient", { Color = cseq(BG.spectrum) }, line)
		animate({ kind = "hue", obj = g, period = 4, grp = "pearls" })
	end
	local inner = fr(b, 4, 4, nil, nil, { Name = "Inner", Size = P(1, -8, 1, -8), ClipsDescendants = true, ZIndex = 2 })
	local glow = W.glow(inner, (bw - 8) / 2, (bh - 8) * 0.68, bw * 1.7, bh * 1.25, TINT_HEX[i], 0.5, 1)
	local ring = fr(b, 4, 4, nil, nil, { Name = "Ring", Size = P(1, -8, 1, -8), ZIndex = 3 })
	corner(ring, 8)
	local ringLine = stroke(ring, 3, TINT[i])
	local pic = img(b, m.art, -0.02 * bw, -0.05 * bh, 1.04 * bw, 0.87 * bh, { ZIndex = 4 })
	float(pic, 2.6, 0.025, -1, 2, i * 0.453, "pearls")
	txt(b, { t = TIER_NAMES[i], s = (i == 2) and 16.4 or ((i == 1) and 17 or 19), c = TINT[i], x = 3, y = bh - 29, w = bw - 6, h = 24, ink = H("05031a"), z = 5 })
	txt(holder, { t = m.pct .. "%", s = K.tall and 30 or 32, c = H("ffef63"), x = -12, y = -47, w = bw + 24, h = 38, sh = true, ink = H("080518"), z = 4 })
	pressable(b, sc)
	W.onTap(b, function()
		showPopup("mini", { i = i, source = "odds" })
	end)
	if secret then
		dyn[#dyn + 1] = function()
			local hide = locked(i)
			pic.Image = imageId(hide and "icon/mystery" or m.art)
			b.BackgroundColor3 = H(hide and "2d1363" or "38114f")
			glow.ImageColor3 = H(hide and "b04cf5" or "fff565")
			glow.ImageTransparency = hide and 0.1 or 0.6
			ringLine.Color = H("341254")
		end
	end
	return holder
end

function B.pearls(parent, y, w)
	local tall = K.tall
	local h = tall and 555 or 402
	local _, body = W.offerFrame(parent, 0, y, w, h, { name = "Pearls", ink = "020720", ring = "a3fbff", ringA = 1, color = "1d2a8f" })
	local sky = img(body, "sky", 0, 0, nil, nil, { Name = "Sky", ScaleType = Enum.ScaleType.Crop, ZIndex = 1 })
	corner(sky, 24)
	local veil = box(body, 0, 0, nil, nil, WHITE, 24, 0, { Name = "Veil", ZIndex = 1 })
	new("UIGradient", { Rotation = 12, Color = cseq("4c83fd 0374f5@.22 200579@.54 520aa2@.88"), Transparency = nseq({ 0, 0.97, 0.22, 0.85, 0.54, 0.67, 0.88, 0.64, 1, 0.64 }) }, veil)
	local sideW, sideH = tall and 243 or 0.28 * (w - 10), tall and 224 or (h - 10)
	local cx, cy = tall and 122 or (5 + sideW / 2), tall and 117 or (5 + sideH * 0.43)
	W.glow(body, cx, cy, tall and 520 or 0.9 * w, tall and 470 or 2.02 * h, "57fffa", 0.62, 1)
	rays(body, cx, cy, tall and 640 or sideW * 2.35, 1, "pearls", 1)
	sparkle(body, w, h, 26, 18, "pearls", 5)
	local pw, ph = tall and 225 or 0.97 * sideW, tall and 213 or 0.81 * sideH
	local px, py = tall and 14 or (5 + 0.035 * sideW), tall and 7 or (5 + 0.03 * sideH)
	W.glow(body, px + pw / 2, py + ph / 2, pw * 1.25, ph * 1.25, "9ffcff", 0.55, 2)
	local pearl = img(body, "icon/cosmic", px, py, pw, ph, { Name = "Pearl", ZIndex = 3 })
	float(pearl, 3, 0.02, -4, 2, 0, "pearls")
	-- collection button
	local cw, ch = 212, tall and 64 or 57
	local collect = face(body, { name = "Collect", x = tall and 245 or (5 + (sideW - cw) / 2), y = tall and 137 or (h - 26 - ch), w = cw, h = ch, r = ch / 2, bg = BG.magenta, ring = 3, ringA = 0.8, btn = true, shine = false, z = 4 })
	local owned = txt(collect.body, { t = "Buddies", rich = true, s = 24, x = 12, y = 0, w = cw - 24, h = ch - 5, sh = true, z = 4 })
	W.onTap(collect.body, function()
		showPopup("collection")
	end)
	dyn[#dyn + 1] = function()
		setT(owned, 'Buddies <font color="#fff275">' .. ownedKinds() .. " / " .. #MINIS .. "</font>")
	end
	-- title, odds
	local gx = tall and 17 or (5 + sideW + 2)
	local gw = tall and (w - 34) or (w - 10 - sideW - 22)
	local rowBottom, labelY, btnY, gap, odds
	if tall then
		txt(body, { t = "COSMIC", s = 58, c = H("9dffff"), x = 262, y = 16, w = 250, h = 62, sh = true, ink = H("060626"), z = 4 })
		txt(body, { t = "PEARL", s = 58, x = 262, y = 76, w = 250, h = 62, sh = true, ink = H("060626"), z = 4 })
		odds = W.oddsButton(body, w - 25 - 118, 138, 118, 61, "130e44", "a19efd", 23)
		rowBottom, labelY, btnY, gap = 394, 422, 461, 6
	else
		txt(body, { t = '<font color="#9dffff">COSMIC</font> PEARL', rich = true, s = 58, x = gx + 4, y = 17, w = 445, h = 64, ax = "L", sh = true, ink = H("060626"), z = 4 })
		odds = W.oddsButton(body, gx + 4 + 445 + 22, 23, 116, 45, "130e44", "a19efd", 23)
		rowBottom, labelY, btnY, gap = 253, 269, 302, 11
	end
	W.onTap(odds, function()
		showPopup("pearlOdds")
	end)
	-- six ascending portraits
	local boxGap = tall and 6 or 8
	local flexTotal = 0
	for i = 1, #MINIS do
		flexTotal += tall and 1 or (1 + (i - 1) * 0.087)
	end
	local unit = (gw - (#MINIS - 1) * boxGap) / flexTotal
	local bx = gx
	for i = 1, #MINIS do
		local bw = unit * (tall and 1 or (1 + (i - 1) * 0.087))
		W.petBox(body, i, bx, rowBottom, bw, tall and 120 or (106 + (i - 1) * 9))
		bx += bw + boxGap
	end
	-- open x1 / x3 / x10
	local colW = (gw - 2 * gap) / 3
	for q, count in ipairs(QUANTITIES) do
		local key = "pearl_" .. count
		local x = gx + (q - 1) * (colW + gap)
		txt(body, { t = "Open x" .. count, s = tall and 28 or 27, x = x, y = labelY, w = colW, h = 32, sh = true, z = 4 })
		local btn = priceButton(body, { name = key, x = x, y = btnY, w = colW, h = 75, r = 15, b = 5, bg = BG.gum, dots = 28, z = 4 }, tall and 37 or 45)
		W.onTap(btn.body, function()
			W.buy(key)
		end)
		W.paid(btn, key)
		if q == 1 then
			ui.firstBtn = btn.body
		end
	end
	return h
end

function B.slams(parent, y, w)
	local tall = K.tall
	local h = tall and 306 or 277
	local _, body = W.offerFrame(parent, 0, y, w, h, { name = "Slams", bg = "0e98e6@.03 067f9c@.5 173a96@.86 2448b8", rot = 20, ring = "9fffd2", ringA = 1 })
	dots(body, 5, 19, 30)
	W.glow(body, 0.17 * w, 0.5 * h, w * 0.66, h * 2, "1be97c", 0.9, 1)
	W.glow(body, 0.17 * w, 0.5 * h, w * 0.3, h, "eaff5c", 0.85, 1)
	sparkle(body, w, h, 18, 13, "slams", 5)
	local sideW, sideH = tall and 0.24 * w or 0.28 * (w - 10), tall and 0.51 * h or (h - 10)
	local sx, sy = tall and (0.01 * w + 5) or 5, tall and (0.01 * h + 5) or 5
	rays(body, sx + sideW / 2, sy + sideH / 2, sideW * 2.1, 1, "slams", 1)
	local art = img(body, "icon/slam", sx + 0.03 * sideW, sy + 2, 0.94 * sideW, (tall and 1 or 0.83) * sideH, { Name = "Art", ZIndex = 3 })
	float(art, 2.7, 0.02, -9, -3, 0, "slams")
	local gx = tall and 18 or (5 + sideW + 2)
	local gw = tall and (w - 36) or (w - 10 - sideW - 22)
	local labelY, btnY, btnH, gap, odds
	local title = '<font color="#ebff44">100×</font> LUCK SLAMS'
	if tall then
		local tx = 0.24 * w + 14
		txt(body, { t = title, rich = true, s = 35, x = tx, y = 16, w = w - tx - 18 - 104 - 10, h = 52, ax = "L", sh = true, ink = H("060626"), z = 4 })
		odds = W.oddsButton(body, w - 18 - 104, 16, 104, 52, "04164e", "74ebff", 21)
		txt(body, { t = "Choose when to use each boost!", s = 21, c = H("a2ffff"), x = tx, y = 76, w = w - tx - 18, h = 26, ax = "L", z = 4 })
		labelY, btnY, btnH, gap = 150, 188, 77, 6
	else
		txt(body, { t = title, rich = true, s = 56, x = gx + 2, y = 18, w = 470, h = 66, ax = "L", sh = true, ink = H("060626"), z = 4 })
		odds = W.oddsButton(body, gx + 2 + 470 + 23, 28, 110, 45, "04164e", "74ebff", 23)
		txt(body, { t = "Choose when to use each boost!", s = 25, c = H("a2ffff"), x = gx + 2, y = 95, w = 520, h = 30, ax = "L", z = 4 })
		local ready = txt(body, { t = "", s = 24, c = H("fffdb1"), x = 5 + 0.01 * w, y = h - 12 - 34, w = 0.26 * w, h = 30, z = 4 })
		dyn[#dyn + 1] = function()
			setT(ready, charges() > 0 and (commas(charges()) .. " ready") or "One boost per slam")
		end
		labelY, btnY, btnH, gap = 146, 179, 72, 11
	end
	W.onTap(odds, function()
		showPopup("slamOdds")
	end)
	local colW = (gw - 2 * gap) / 3
	for q, count in ipairs(QUANTITIES) do
		local key = "slam_" .. count
		local x = gx + (q - 1) * (colW + gap)
		txt(body, { t = count .. " Slam" .. (count > 1 and "s" or ""), s = 27, x = x, y = labelY, w = colW, h = 32, sh = true, z = 4 })
		local btn = priceButton(body, { name = key, x = x, y = btnY, w = colW, h = btnH, bg = BG.fresh, dots = 28, z = 4 }, tall and 38 or 42)
		W.onTap(btn.body, function()
			W.buy(key)
		end)
		W.paid(btn, key)
	end
	return h
end

-- progress bar the size of a price button (for something that is not bought here): dark track, green
-- fill, text on top. set(fraction 0..1, text)
function W.meter(parent, x, y, w, h)
	local th = h - 8
	local track = box(parent, x, y + 2, w, th, H("0b1233"), 15, 0.12, { Name = "Progress", ZIndex = 4 })
	stroke(track, 4.5, INK)
	local iw, ih = w - 12, th - 12
	local clip = fr(track, 6, 6, 0, ih, { Name = "Clip", ClipsDescendants = true })
	local fill = box(clip, 0, 0, iw, ih, WHITE, 10, 0, { Name = "Fill" })
	grad(fill, 90, BG.fresh)
	local label = txt(track, { name = "Text", t = "", s = math.min(30, th * 0.5), x = 12, y = 0, w = w - 24, h = th - 3, sh = true, z = 4 })
	return {
		f = track,
		set = function(fraction, text)
			fraction = clamp(num(fraction, 0), 0, 1)
			clip.Size = O(iw * ((fraction > 0) and math.max(fraction, 0.04) or 0), ih)
			setT(label, text)
		end,
	}
end

-- product card: icon on the left (with rays and an optional badge), title, line and price on the right
-- o = { name, bg, icon, flag, title (rich), desc, grp, lag, meter (true: a progress bar, no price button) }
function W.product(parent, x, y, w, h, o)
	local holder, body = W.offerFrame(parent, x, y, w, h, { name = o.name, bg = o.bg, rot = 40 })
	dots(body, 5, 19, 29)
	W.glow(body, 0.24 * w, 0.53 * h, w * 0.95, h * 1.5, "ffffff", 0.55, 1)
	sparkle(body, w, h, 6, 0, o.grp, 5)
	local tall = K.tall
	local iw = math.min(0.36 * (w - 36), h - 30)
	local ix, iy = 13, (h - iw) / 2 - 1
	local iconBox = fr(body, ix, iy, iw, iw, { Name = "Icon", ZIndex = 3 })
	rays(iconBox, iw / 2, iw / 2, iw * 2.85, 0.74, o.grp, 1)
	local pic = img(iconBox, o.icon, 0.04 * iw, 0.04 * iw, 0.92 * iw, 0.92 * iw, { ZIndex = 2 })
	float(pic, 3.66, 0.025, -1, 2, (o.lag or 0) * 0.418, o.grp)
	local flag, flagLabel
	if o.flag then
		flag, flagLabel = W.flag(iconBox, iw, o.flag)
	end
	local tx = ix + iw + 5
	local tw = w - 23 - tx
	local titleS, descS, btnH = tall and 43 or 37, tall and 25 or 21, tall and 75 or 66
	local titleH, descH = titleS * 1.12, descS * 1.2
	local blockH = titleH + 9 + descH + 11 + btnH
	local ty = (h - blockH) / 2 - 2
	local title = txt(body, { name = "Title", t = o.title, rich = true, s = titleS, c = H("fffdf3"), x = tx, y = ty, w = tw, h = titleH, sh = true, z = 4 })
	local desc = txt(body, { name = "Desc", t = o.desc or "", s = descS, x = tx, y = ty + titleH + 9, w = tw, h = descH, z = 4 })
	local price, meter = nil, nil
	if o.meter then
		meter = W.meter(body, tx + tw * 0.025, ty + blockH - btnH, tw * 0.95, btnH)
	else
		price = priceButton(body, { name = "Price", x = tx + tw * 0.025, y = ty + blockH - btnH, w = tw * 0.95, h = btnH, bg = BG.fresh, dots = 28, z = 4 }, 39)
	end
	return { holder = holder, body = body, title = title, desc = desc, price = price, meter = meter, pic = pic, flag = flag, flagLabel = flagLabel }
end

function B.passes(parent, y, w)
	local cols = K.tall and 1 or 2
	local gap = 13
	local cw = (w - (cols - 1) * gap) / cols
	local ch = K.tall and 255 or 215
	for i, rec in ipairs(PASSES) do
		local x = ((i - 1) % cols) * (cw + gap)
		local cy = y + math.floor((i - 1) / cols) * (ch + gap)
		local title = rec.name
		if string.sub(title, 1, 2) == "2x" then
			title = '<font color="#ffef65">2x</font>' .. string.sub(title, 3)
		end
		local card = W.product(parent, x, cy, cw, ch, { name = rec.key, bg = rec.bg, icon = rec.icon, flag = rec.tag, title = title, desc = rec.desc, grp = "passes", lag = i - 1 })
		W.onTap(card.price.body, function()
			if passOwned(rec.key) then
				toast(rec.name .. " is already yours")
			else
				W.buy(rec.key)
			end
		end)
		W.paid(card.price, rec.key, function()
			return passOwned(rec.key)
		end)
	end
	local rowsN = math.ceil(#PASSES / cols)
	return rowsN * ch + (rowsN - 1) * gap
end

-- "+$1M": a cash grant in short form (without the Cash module: the old exact "+$1,000,000")
function W.grantText(coins)
	return Cash and ("+" .. fmtCash(coins)) or ("+$" .. commas(coins))
end

-- "$1,000,000": every digit of a cash amount, or nil when the short form already shows them all
function W.exactText(coins)
	if not Cash then
		return nil
	end
	local ok, digits = pcall(Cash.full, (cashStr(coins)))
	if ok and type(digits) == "string" and digits ~= fmtCash(coins) then
		return digits
	end
	return nil
end

function B.cash(parent, y, w)
	local tall = K.tall
	local cols = tall and 2 or 4
	local gap = 13
	local cw = (w - (cols - 1) * gap) / cols
	local ch = tall and 345 or 300
	local btnH = tall and 75 or 66
	for i, rec in ipairs(PACKS) do
		local x = ((i - 1) % cols) * (cw + gap)
		local cy = y + math.floor((i - 1) / cols) * (ch + gap)
		local _, body = W.offerFrame(parent, x, cy, cw, ch, { name = rec.key, bg = rec.bg, rot = 40 })
		dots(body, 5, 19, 29)
		W.glow(body, 0.5 * cw, 0.38 * ch, cw * 1.25, ch * 0.9, "ffffff", 0.5, 1)
		sparkle(body, cw, ch, 6, 0, "cash", 5)
		local iw = math.min(0.6 * (cw - 30), ch - 17 - 21 - btnH - 10 - 47)
		local iconBox = fr(body, (cw - iw) / 2, 17, iw, iw, { Name = "Icon", ZIndex = 3 })
		rays(iconBox, iw / 2, iw / 2, iw * 2.85, 0.74, "cash", 1)
		local pic = img(iconBox, rec.icon, 0.04 * iw, 0.04 * iw, 0.92 * iw, 0.92 * iw, { ZIndex = 2 })
		float(pic, 3.66, 0.025, -1, 2, (i + 3) * 0.418, "cash")
		local pill = box(body, 18, 17 + iw - 4, cw - 36, 49, H("003b42"), 25, 0.6, { Name = "Amount", ZIndex = 3 })
		local amount = txt(pill, { t = "", s = 34, c = H("fffef3"), x = 8, y = 0, w = cw - 52, h = 45, sh = true, z = 4 })
		local price = priceButton(body, { name = "Price", x = 15 + (cw - 30) * 0.025, y = ch - 21 - btnH, w = (cw - 30) * 0.95, h = btnH, bg = BG.fresh, dots = 28, z = 4 }, 39)
		W.onTap(price.body, function()
			W.buy(rec.key)
		end)
		W.paid(price, rec.key)
		dyn[#dyn + 1] = function()
			setT(amount, W.grantText(packCoins(rec)))
		end
	end
	local rowsN = math.ceil(#PACKS / cols)
	return rowsN * ch + (rowsN - 1) * gap
end

-- a trail's cash price, canonical: the shared Config's (Config.tuning.trails[i].price, a digit string or
-- a number: what the server charges), else this module's own
function W.trailPrice(rec)
	local list = type(Config.tuning) == "table" and Config.tuning.trails or nil
	if type(list) == "table" then
		for _, t in ipairs(list) do
			if type(t) == "table" and t.id == rec.id then
				local price = cashOpt(t.price)
				if price then
					return price
				end
			end
		end
	end
	return (cashStr(rec.price))
end

function B.trails(parent, y, w)
	local tall = K.tall
	local gap = tall and 3 or 13
	local cw = (w - 2 * gap) / 3
	local ch = tall and 330 or 295
	local btnH = tall and 75 or 66
	local ts = tall and 26 or 33
	for i, rec in ipairs(TRAILS) do
		local _, body = W.offerFrame(parent, (i - 1) * (cw + gap), y, cw, ch, { name = rec.id, bg = rec.bg, rot = 40 })
		dots(body, 5, 19, 29)
		W.glow(body, 0.5 * cw, 0.5 * ch, cw * 1.25, ch * 0.9, "ffffff", 0.45, 1)
		sparkle(body, cw, ch, 6, 0, "trails", 5)
		txt(body, { t = rec.name, s = ts, c = H("fffdf3"), x = 8, y = 14, w = cw - 16, h = ts * 1.15, sh = true, z = 5 })
		local top = 17 + ts * 1.15
		local room = ch - top - btnH - 21
		local iw = math.min((tall and 0.78 or 0.46) * (cw - 30), room - 8)
		local iconBox = fr(body, (cw - iw) / 2, top + (room - iw) / 2, iw, iw, { Name = "Icon", ZIndex = 3 })
		rays(iconBox, iw / 2, iw / 2, iw * 2.85, 0.74, "trails", 1)
		local pic = img(iconBox, rec.icon, 0.04 * iw, 0.04 * iw, 0.92 * iw, 0.92 * iw, { ZIndex = 2 })
		float(pic, 3.66, 0.025, -1, 2, (i + 1) * 0.418, "trails")
		for j = 0, 10 do
			local sz = (j * 7 % 16) + 9
			local sp = bit(iconBox, rec.spray == "bubble" and "bubble" or "star", 0, 0, sz, sz, { AnchorPoint = VC, ImageTransparency = 1, ZIndex = 3 })
			if rec.spray ~= "bubble" then
				sp.ImageColor3 = H(rec.spray == "sun" and "fff253" or "e3feff")
			end
			animate({ kind = "spray", obj = sp, x = (0.08 + j * 0.08) * iw, y = 0.75 * iw, dx = (j - 5) * 0.67 * sz, size = sz, when = 0.415 * j, grp = "trails" })
		end
		local price = priceButton(body, { name = "Price", x = 15, y = ch - 21 - btnH, w = cw - 30, h = btnH, bg = BG.fresh, dots = 28, z = 4 }, tall and 28 or 39)
		W.onTap(price.body, function()
			local owned, equipped = trailState()
			if owned == nil then
				showPopup("unavailable", "setup")
			elseif owned[rec.id] then
				playSound("equip")
				if equipped == rec.id then
					send("Shop", "equipTrail", nil)
				else
					send("Shop", "equipTrail", rec.id)
				end
			else
				W.cashBuy(W.trailPrice(rec), "buyTrail", rec.id)
			end
		end, true)
		dyn[#dyn + 1] = function()
			local owned, equipped = trailState()
			if owned == nil then
				setPrice(price, "off", "Unavailable")
			elseif equipped == rec.id then
				setPrice(price, "word", "Equipped")
			elseif owned[rec.id] then
				setPrice(price, "equip", "Equip")
			else
				setPrice(price, "cash", fmtCash(W.trailPrice(rec)))
			end
		end
	end
	return ch
end

-- Upgrades: the Bait Shop entry (its own screen, opened through callbacks.openBait; nothing is bought here)
-- and the next pull-up bar (phase 8: its name and exact cash price, bought only AT the pull-up bar)
function B.boosts(parent, y, w)
	local cols = K.tall and 1 or 2
	local gap = 13
	local cw = (w - (cols - 1) * gap) / cols
	local ch = K.tall and 255 or 215
	local bait = W.product(parent, 0, y, cw, ch, { name = "Bait", bg = "ff92e0 ffe66b@.36 6fffd0@.7 b18cff", icon = "icon/luck", flag = "2x", title = "Bait Shop", desc = "", grp = "boosts", lag = 0 })
	W.onTap(bait.price.body, function()
		local cb = LuckyShop.callbacks
		if type(cb) == "table" and type(cb.openBait) == "function" then
			LuckyShop.close()
			callback("openBait")
		else
			toast("Find the Bait Shop at your pier's bait stall")
		end
	end)
	-- what is on the chain and the luck of the next manual lift. (phase 17) a bait is permanent: the
	-- equipped one is snapshot.bait.equipped (snapshot.baitShop.equipped of an older server), its name
	-- comes from snapshot.baitShop.items; no counter.
	dyn[#dyn + 1] = function()
		local bs = type(st.snap.baitShop) == "table" and st.snap.baitShop or nil
		local bt = type(st.snap.bait) == "table" and st.snap.bait or nil
		local known = bs ~= nil or (bt ~= nil and (bt.version ~= nil or type(bt.owned) == "table"))
		local id = nil
		if bt and (bt.version ~= nil or type(bt.owned) == "table") then
			id = bt.equipped
		elseif bs then
			id = bs.equipped
		end
		local food = nil
		if type(id) == "string" and id ~= "" then
			food = (bt and type(bt.name) == "string" and bt.name) or string.gsub(string.gsub(id, "_", " "), "%f[%a]%a", string.upper)
			for _, it in ipairs(bs and type(bs.items) == "table" and bs.items or {}) do
				if type(it) == "table" and it.id == id then
					food = it.name or food
				end
			end
		end
		local normal = luckInfo()
		setT(bait.desc, food and (tostring(food) .. " on your chain") or (known and "Bare chain • buy a bait once, keep it" or "Bait for your chain"))
		bait.flag.Visible = normal ~= nil
		setT(bait.flagLabel, fmtMult(normal) .. "x")
		setPrice(bait.price, "equip", "Open")
	end
	local sx, sy = (cols == 2) and (cw + gap) or 0, (cols == 2) and y or (y + ch + gap)
	local station = W.product(parent, sx, sy, cw, ch, { name = "Station", bg = "fff26b ffb21f@.6 ff8a00", icon = "icon/gym", flag = "+1", title = "Pull-up bar", desc = "", grp = "boosts", lag = 1, meter = true })
	-- Information only (no button, nothing is sent): the next bar = snapshot.gym.next { id, name, price,
	-- strength, xp }, else a priced nextStation. An older server (no gym, no price) shows the bar in use.
	local function showStation()
		local snap = st.snap
		local g = type(snap.gym) == "table" and snap.gym or nil
		local cur = type(snap.station) == "table" and snap.station or nil
		local nx = g and g.next or snap.nextStation
		local price = type(nx) == "table" and (cashOpt(nx.price)) or nil
		local id = (price and num(nx.id or nx.level, nil)) or num(g and g.barId, nil) or num(cur and cur.level, nil)
		local art = id and imageId(string.format("@equip/pull_%02d", id)) or ""
		station.pic.Image = (art ~= "") and art or imageId("icon/gym")
		station.flag.Visible = false
		if price then
			local gain = num(nx.strength, nil)
			setT(station.title, "Next bar: " .. tostring(nx.name or "Pull-up bar"))
			station.flag.Visible = gain ~= nil
			setT(station.flagLabel, "+" .. commas(gain or 0))
			setT(station.desc, "Buy it at your pull-up bar")
			-- display only: how far the balance is towards the price
			local fraction = 0
			if Cash and type(Cash.approx) == "function" then
				local ok, have, need = pcall(function()
					return Cash.approx(coinsNow()), Cash.approx(price)
				end)
				fraction = (ok and num(have, nil) and num(need, nil)) and have / math.max(1, need) or 0
			elseif not Cash then
				fraction = coinsNow() / math.max(1, price)
			end
			station.meter.set(fraction, fmtCash(price))
		elseif g or cur then
			setT(station.title, tostring((g and g.barName) or (cur and cur.name) or "Pull-up bar"))
			setT(station.desc, g and "You own the best pull-up bar" or "Upgrade at your pull-up bar")
			station.meter.set(g and 1 or 0, g and "Owned" or "Your bar")
		else
			setT(station.title, "Pull-up bar")
			setT(station.desc, "Upgrade at your pull-up bar")
			station.meter.set(0, "Unavailable")
		end
	end
	dyn[#dyn + 1] = showStation
	ui.stationFn = showStation -- also run on every snapshot: the balance moves without a signature change
	return (cols == 2) and ch or (2 * ch + gap)
end

function B.sections()
	local w = K.contentW
	local padY = K.tall and 14 or 15
	local content = fr(ui.list, K.padX, padY, w, 10, { Name = "Content" })
	local y = 0
	local h = B.pearls(content, y, w)
	secs.pearls = { y = y + padY, h = h }
	y += h + 14
	h = B.slams(content, y, w)
	secs.slams = { y = y + padY, h = h }
	y += h
	for _, s in ipairs({ { "passes", "Passes", B.passes }, { "cash", "Cash", B.cash }, { "trails", "Lift Trails", B.trails }, { "boosts", "Upgrades", B.boosts } }) do
		y += K.tall and 22 or 18
		local y0 = y
		y += W.divider(content, y, w, s[2]) + 13
		y += s[3](content, y, w)
		secs[s[1]] = { y = y0 + padY, h = y - y0 }
	end
	y += 22
	local footer = txt(content, { name = "Footer", t = "", s = K.tall and 24 or 20, c = H("a9dfef"), x = 0, y = y, w = w, h = 30 })
	dyn[#dyn + 1] = function()
		local text = "Every purchase is confirmed in the Roblox window"
		if st.snap.saved == true then
			text = "Progress and purchases save automatically"
		elseif st.snap.saveMode == "session" then
			text = "Test session • progress is not saved"
		end
		setT(footer, text)
	end
	y += 35
	content.Size = O(w, y)
	ui.list.CanvasSize = O(0, y + padY + 20)
end

----------------------------------------------------------------------------------------
-- build, refresh
----------------------------------------------------------------------------------------
build = function()
	if not ui.gui then
		return
	end
	if ui.root then
		ui.root:Destroy()
	end
	table.clear(anim)
	table.clear(dyn)
	table.clear(popDyn)
	table.clear(secs)
	table.clear(navBtns)
	ui.popup, ui.navLit, ui.firstBtn, ui.stationFn = nil, false, nil, nil
	st.popup, st.popupArg, st.sig, st.cashText, st.cashAt = nil, nil, "", "", 0
	local cls, u, vw, vh = metrics()
	st.cls, st.u, st.vw, st.vh = cls, u, vw, vh
	setSizes()
	local k = 1
	if ui.force and ui.force.size then
		-- look test: a forced screen size is shrunk to fit the real viewport
		local real = ui.gui.AbsoluteSize
		if real.X < 2 or real.Y < 2 then
			local cam = Workspace.CurrentCamera
			real = cam and cam.ViewportSize or real
		end
		if real.X > 2 and real.Y > 2 then
			k = math.min(1, real.X / ui.force.size.X, real.Y / ui.force.size.Y)
		end
	end
	ui.pxScale = u * k
	local root = fr(ui.gui, 0, 0, vw, vh, { Name = "Root", AnchorPoint = VC, Position = S(0.5, 0.5) })
	new("UIScale", { Scale = ui.pxScale }, root)
	ui.root = root
	-- a tap outside the room closes the shop
	local dim = new("TextButton", { Name = "Dim", Text = "", AutoButtonColor = false, BackgroundColor3 = H("031338"), BackgroundTransparency = 0.6, BorderSizePixel = 0, AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(4, 4), ZIndex = 1, Selectable = false, Modal = true }, root)
	W.onTap(dim, function()
		LuckyShop.close()
	end, true)
	local room = fr(root, vw / 2 + K.offX, vh / 2, K.roomW, K.roomH, { Name = "Room", AnchorPoint = VC, ZIndex = 2 })
	ui.room, ui.roomScale = room, new("UIScale", nil, room)
	B.body(room)
	B.header(room)
	B.nav(room)
	B.settings(room)
	B.sections()
	-- toast
	local toastF = box(root, vw / 2, vh * (K.tall and 0.94 or 0.9), 300, 66, H("071536"), 22, 0.07, { Name = "Toast", AnchorPoint = Vector2.new(0.5, 1), Visible = false, ZIndex = 30 })
	stroke(toastF, 3, INK)
	ui.toast, ui.toastScale = toastF, new("UIScale", nil, toastF)
	ui.toastLabel = txt(toastF, { t = "", s = K.tall and 29 or 30, c = H("fff37d"), pos = O(12, 0), size = P(1, -24, 1, -4) })
	-- dialogs: curtain, dialog layer, effects above
	local curtain = new("TextButton", { Name = "Curtain", Text = "", AutoButtonColor = false, BackgroundColor3 = H("03061b"), BackgroundTransparency = 0.28, BorderSizePixel = 0, AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(4, 4), ZIndex = 20, Visible = false, Selectable = false }, root)
	W.onTap(curtain, function()
		Pop.dismiss()
	end, true)
	ui.curtain = curtain
	ui.popLayer = fr(root, 0, 0, vw, vh, { Name = "Dialogs", ZIndex = 21 })
	ui.fx = fr(root, 0, 0, vw, vh, { Name = "FX", ZIndex = 25 })
	W.syncToggles()
	refreshAll(true)
	follow()
end

refreshAll = function(force)
	if not ui.root then
		return
	end
	local sig = signature()
	if not force and sig == st.sig then
		return
	end
	local changed = sig ~= st.sig
	st.sig = sig
	for _, fn in ipairs(dyn) do
		local ok, err = pcall(fn)
		if not ok then
			warn("[LuckyShop] refresh failed: " .. tostring(err))
		end
	end
	if changed and ui.popup and (st.popup == "collection" or st.popup == "mini" or st.popup == "pearlOdds" or st.popup == "slamOdds") then
		W.reshow()
	end
end

showPopup = function(kind, arg)
	if not ui.root or not Pop[kind] then
		return
	end
	st.popup, st.popupArg = kind, arg
	local ok, err = pcall(Pop[kind], arg)
	if not ok then
		warn("[LuckyShop] dialog " .. tostring(kind) .. " failed: " .. tostring(err))
		closePopup()
	end
end

-- rebuild the open dialog in place (new data), without its entrance
function W.reshow()
	if st.popup and Pop[st.popup] then
		st.popQuiet = true
		showPopup(st.popup, st.popupArg)
		st.popQuiet = false
	end
end

closePopup = function(keepCurtain)
	if ui.popup and ui.popup.f then
		ui.popup.f:Destroy()
	end
	ui.popup = nil
	st.viewDrag = nil
	if not keepCurtain then
		st.popup, st.popupArg = nil, nil
		st.slamOddsKey = nil
		if ui.curtain then
			ui.curtain.Visible = false
		end
		W.select(ui.firstBtn)
	end
end

----------------------------------------------------------------------------------------
-- dock controls: the separate "100x SLAM! xN" and "Odds" buttons above the lift button, and the
-- green and gold ripple of a boosted catch. Their own layer, just above the HUD, in the mockup's
-- dock unit (rem).
----------------------------------------------------------------------------------------
function Dock.metrics()
	local size = ui.force and ui.force.size
	if not size then
		size = ui.dockGui.AbsoluteSize
		if size.X < 2 or size.Y < 2 then
			local cam = Workspace.CurrentCamera
			size = cam and cam.ViewportSize or Vector2.new(1600, 900)
		end
	end
	local w, h = math.max(2, size.X), math.max(2, size.Y)
	local aspect = w / h
	local rem
	if aspect <= 0.8 then
		rem = w * 0.00135
	elseif aspect <= 1.3 then
		rem = math.min(w * 0.00088, h * 0.001)
	else
		rem = math.min(h * 0.001, w * 0.00066)
	end
	return rem, w / rem, h / rem, aspect
end

function Dock.use()
	if st.slamPending or not st.dockShown or charges() < 1 or not eligible() then
		return
	end
	-- one request per tap; the button is gone until the server answers (Result, Denied) or 12 s pass
	st.slamPending = true
	st.slamPendingAt = os.clock()
	playSound("click")
	Dock.refresh()
	callback("boostedSlam")
end

function Dock.build()
	if not ui.dockGui then
		return
	end
	if ui.dock then
		ui.dock:Destroy()
	end
	ui.dockFx = {}
	local rem, w, h, aspect = Dock.metrics()
	local k = (ui.pxScale and st.u > 0 and ui.force) and (ui.pxScale / st.u) or 1
	local root = fr(ui.dockGui, 0, 0, w, h, { Name = "Dock", AnchorPoint = VC, Position = S(0.5, 0.5) })
	new("UIScale", { Scale = rem * k }, root)
	ui.dock, ui.dockW, ui.dockH = root, w, h
	local count = commas(charges())
	local pillW = 38 + #count * 18
	local useW, oddsW, gap, bh = 102 + 200 + 8 + pillW + 18, 107, 10, 90
	local total = useW + gap + oddsW
	local row = fr(root, w / 2 + 14, h * (1 - ((aspect <= 1.1) and 0.23 or 0.24)) - bh / 2, total, bh, { Name = "Controls", AnchorPoint = VC, Visible = false, ZIndex = 2 })
	ui.dockRow, ui.dockRowScale, ui.dockDigits = row, new("UIScale", nil, row), #count
	local use = face(row, { name = "Use", x = 0, y = 0, w = useW, h = bh, r = 17, b = 5, bg = BG.slam, dots = 30, hi = 5, hiA = 0.42, lo = 8, loA = 0.21, loC = "09092a", ring = 3, ringA = 0.27, drop = 6, dropA = 0.64, btn = true, z = 2 })
	ui.dockIcon = img(use.f, "icon/slam", -29, (bh - 129) / 2, 129, 129, { Name = "Icon", Rotation = -7, ZIndex = 5 })
	txt(use.body, { t = "100× SLAM!", s = 35, c = H("ffffde"), x = 100, y = 0, w = 200, h = bh - 6, sh = true, z = 4 })
	local pill = box(use.body, 308, (bh - 6 - 44) / 2, pillW, 44, H("13253d"), 12, 0.27, { Name = "Qty", ZIndex = 4 })
	ui.dockQty = txt(pill, { t = "×" .. count, s = 28, c = H("fafa64"), x = 4, y = 0, w = pillW - 8, h = 42, z = 5 })
	local odds = textButton(row, { name = "Odds", x = useW + gap, y = 0, w = oddsW, h = bh, r = 17, b = 5, bg = BG.sky, dots = 30, drop = 6, dropA = 0.64, z = 2 }, "Odds", 26)
	ui.dockUse = use.body
	W.onTap(use.body, Dock.use, true)
	W.onTap(odds.body, function()
		LuckyShop.open("slams")
		showPopup("slamOdds")
	end)
end

-- shown only at the idle lift button, with a saved charge, for a player who may use paid luck
function Dock.refresh()
	if not ui.dock then
		st.dockShown = false
		return
	end
	local n = charges()
	local show = st.liftContext == true and n > 0 and eligible() and not st.open and not st.slamPending
	if show and #commas(n) ~= ui.dockDigits then
		Dock.build()
		st.dockShown = false
	end
	setT(ui.dockQty, "×" .. commas(n))
	if show and not st.dockShown then
		pop(ui.dockRowScale, 0.8, 0.22)
	end
	ui.dockRow.Visible = show
	st.dockShown = show
end

function Dock.step()
	if not ui.dock then
		return
	end
	if st.dockShown and ui.dockIcon and not still() then
		ui.dockIcon.Rotation = -7 + 3 * sin(os.clock() * 2.3)
	end
	local fx = ui.dockFx
	if fx then
		for i = #fx, 1, -1 do
			local ok, alive = pcall(fx[i])
			if not ok or not alive then
				table.remove(fx, i)
			end
		end
	end
end

-- a boosted catch landed: "100x LUCK!", four green rings, thirty stars (about 1.5 s)
function FX.slam()
	playSound("equip")
	if still() or not ui.dock or not ui.dock.Parent then
		return
	end
	local w, h = ui.dockW, ui.dockH
	local vmin = math.min(w, h) / 100
	local layer = fr(ui.dock, 0, 0, w, h, { Name = "Impact", ZIndex = 5 })
	local ty = h * 0.22 + 6 * vmin
	local title = txt(layer, { t = "100× LUCK!", s = 10 * vmin, c = H("fbff60"), pos = O(w / 2, ty), anchor = VC, size = O(math.min(w * 0.94, 72 * vmin), 13 * vmin), sh = true, z = 4 })
	local outer = ui.shadowOf[title]
	local tsc = new("UIScale", nil, outer)
	local rings, stars = {}, {}
	for i = 0, 3 do
		local r = bit(layer, "ring", w / 2, h * 0.6, w * 0.6, w * 0.13, { AnchorPoint = VC, ScaleType = Enum.ScaleType.Stretch, ImageColor3 = H((i % 2 == 0) and "b8ff3c" or "ffe14a"), ImageTransparency = 1, ZIndex = 1 })
		rings[#rings + 1] = { o = r, wait = i * 0.095 }
	end
	for i = 0, 29 do
		local s = bit(layer, "star", w / 2, h * 0.53, 4 * vmin, 5 * vmin, { AnchorPoint = VC, ImageColor3 = H((i % 2 == 0) and "7dff5a" or "ffe94a"), ImageTransparency = 1, ZIndex = 2 })
		local ang = math.rad(i * 12)
		stars[#stars + 1] = { o = s, dx = sin(ang), dy = -cos(ang), dist = (27 + (i * 9) % 23) * vmin, wait = (i % 6) * 0.023 }
	end
	local t0 = os.clock()
	local function frame(t)
		local k = clamp(t / 1.17, 0, 1)
		local alpha, scale, rot, dy = 1, 1, -4, 0
		if k < 0.25 then
			local e = k / 0.25
			alpha, scale, rot, dy = e, 0.4 + 0.6 * e, -8 + 4 * e, 0.2 * (1 - e)
		elseif k >= 0.65 then
			local e = (k - 0.65) / 0.35
			alpha, scale, rot, dy = 1 - e, 1 + 0.12 * e, -4 + 4 * e, -0.2 * e
		end
		W.fadeText(title, alpha)
		tsc.Scale = scale
		outer.Rotation = rot
		outer.Position = O(w / 2, ty + dy * 13 * vmin)
		for _, r in ipairs(rings) do
			local e = clamp((t - r.wait) / 1.08, 0, 1)
			local sc = 0.13 + 1.67 * (1 - (1 - e) * (1 - e))
			r.o.Size = O(w * 0.6 * sc, w * 0.13 * sc)
			r.o.ImageTransparency = (t < r.wait) and 1 or e
		end
		for _, s in ipairs(stars) do
			local e = clamp((t - s.wait) / 1.2, 0, 1)
			local q = 1 - (1 - e) * (1 - e)
			local sc = 0.3 + 0.87 * q
			s.o.Position = O(w / 2 + s.dx * s.dist * q, h * 0.53 + s.dy * s.dist * q)
			s.o.Size = O(4 * vmin * sc, 5 * vmin * sc)
			s.o.ImageTransparency = (t < s.wait) and 1 or (1 - ((e < 0.4) and (e / 0.4) or (1 - (e - 0.4) / 0.6)))
		end
	end
	frame(0)
	if ui.preview and ui.force and ui.force.fxAt then
		frame(ui.force.fxAt) -- look test: hold one moment of the ripple
		return
	end
	ui.dockFx[#ui.dockFx + 1] = function()
		local t = os.clock() - t0
		if t >= 1.47 or not layer.Parent then
			layer:Destroy()
			return false
		end
		frame(t)
		return true
	end
end

----------------------------------------------------------------------------------------
-- dialogs
----------------------------------------------------------------------------------------
-- shell: gold head with a title and X, dark body. Rows are added top-down with W.popAdd.
-- (phase 18) The buttons of a dialog (W.popButtons: Cancel / Buy, Done ...) are a FIXED FOOTER under
-- the scrolling body (Popup.Footer.Btn1 / Btn2), so they are always on screen, whatever the height
-- of the window: only the rows above them scroll. A dialog that fits looks exactly as before.
function W.popBegin(title, wide)
	closePopup(true)
	local pw = wide and K.popWide or K.popW
	local f = fr(ui.popLayer, st.vw / 2, st.vh / 2, pw, 100, { Name = "Popup", AnchorPoint = VC })
	local sc = new("UIScale", nil, f)
	box(f, 0, 9, nil, nil, Color3.new(0, 0, 0), 26, 0.7, { Name = "Drop" })
	local panel = box(f, 0, 0, nil, nil, WHITE, 26, 0, { Name = "Panel", ZIndex = 2, Active = true })
	grad(panel, 90, "12234f 0b1230")
	stroke(panel, 6, H("05061b"))
	local ring = fr(panel, 6, 6, nil, nil, { Name = "Ring", Size = P(1, -12, 1, -12) })
	corner(ring, 20)
	stroke(ring, 4, H("607499"))
	local hh = 85
	local head = face(f, { name = "Head", x = -14, y = -9, w = pw + 28, h = hh, r = 19, b = 6, bg = BG.head, rot = 22, hi = 6, hiA = 0.47, lo = 9, loA = 0.27, loC = "a93d00", ring = 0, drop = 5, dropA = 0.5, shine = false, z = 4 })
	head.body.Active = true
	local scales = img(head.body, "fx/scales", 6, 6, nil, nil, { Name = "Scales", Size = P(1, -12, 1, -12), ScaleType = Enum.ScaleType.Tile, TileSize = O(48, 34), ZIndex = 1 })
	corner(scales, 13)
	txt(head.f, { t = title, s = 43, c = H("fffef1"), x = 30, y = 0, w = pw - 96, h = hh - 6, ax = "L", sh = true, z = 5 })
	local exit = textButton(head.f, { name = "Exit", x = pw + 28 - 15 - 64, y = (hh - 61) / 2 - 1, w = 64, h = 61, bg = BG.hot, z = 6 }, "X", 35)
	W.onTap(exit.body, function()
		Pop.dismiss()
	end, true)
	local body = new("ScrollingFrame", {
		Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = O(6, hh - 9), Size = O(pw - 12, 10), CanvasSize = O(0, 0),
		ScrollBarThickness = 8, ScrollBarImageColor3 = H("7394c2"), ScrollingDirection = Enum.ScrollingDirection.Y, Selectable = false, ZIndex = 3,
	}, f)
	local pad = K.short and 18 or 25
	return { f = f, sc = sc, body = body, pw = pw, x = pad, w = pw - 12 - 2 * pad, y = pad, pad = pad, gap = K.short and 13 or 17, lastGap = 0, head = hh - 9, exit = exit.body }
end

-- reserve a row of height h; returns its y
function W.popAdd(p, h, gap)
	local y = p.y
	p.lastGap = gap or p.gap
	p.y = y + h + p.lastGap
	return y
end

function W.popEnd(p)
	local contentH = p.y - p.lastGap + p.pad
	local foot = p.foot
	local footH = 0
	if foot then
		-- the rows end where the buttons began; the footer carries the buttons and the bottom padding
		contentH = foot.y
		footH = foot.h + p.pad
	end
	local room = K.popMaxH - p.head - 6 - footH
	local bodyH = math.max(0, math.min(contentH, room))
	if foot and contentH > room then
		-- the rows scroll: a hairline and a little air part them from the buttons
		local air = 12
		bodyH = math.max(0, room - air)
		footH = footH + air
		for _, child in ipairs(foot.f:GetChildren()) do
			if child:IsA("GuiObject") then
				child.Position = child.Position + UDim2.fromOffset(0, air)
			end
		end
		box(foot.f, p.pad, 1, p.pw - 12 - 2 * p.pad, 2, H("607499"), 1, 0.45, { Name = "Rule", ZIndex = 4 })
	end
	p.body.Size = O(p.pw - 12, bodyH)
	p.body.CanvasSize = O(0, contentH)
	if foot then
		foot.f.Position = O(6, p.head + bodyH)
		foot.f.Size = O(p.pw - 12, footH)
	end
	p.f.Size = O(p.pw, p.head + bodyH + footH + 6)
	ui.curtain.Visible = true
	ui.popup = p
	if not st.popQuiet then
		pop(p.sc, 0.72, 0.26)
	end
	pcall(function()
		p.f.SelectionGroup = true
		p.f.SelectionBehaviorUp = Enum.SelectionBehavior.Stop
		p.f.SelectionBehaviorDown = Enum.SelectionBehavior.Stop
		p.f.SelectionBehaviorLeft = Enum.SelectionBehavior.Stop
		p.f.SelectionBehaviorRight = Enum.SelectionBehavior.Stop
	end)
	W.select(p.focus or p.exit)
	stepAnim(0)
end

-- centred paragraph. o = { lines, gap, rich, sh, st, font }
function W.popText(p, text, size, color, o)
	o = o or {}
	local lines = o.lines or math.max(1, math.ceil(#plain(text) * size * 0.54 / p.w))
	local h = lines * size * 1.21 + 2
	local y = W.popAdd(p, h, o.gap)
	return txt(p.body, { t = text, s = size, c = color, x = p.x, y = y, w = p.w, h = h, wrap = lines > 1, rich = o.rich, sh = o.sh, st = o.st, font = o.font, z = 4 })
end

-- one or two buttons. list = { { t, bg, fn, quiet, price = { mode, text, prefix } } }
-- (phase 18) They are the dialog's fixed footer (see W.popBegin): call it last, once per dialog.
function W.popButtons(p, list)
	local h = p.btnH or (K.tall and 85 or 65)
	local top = p.y -- where the buttons stood inside the body before: the rows end here
	local foot = p.foot
	if not foot then
		foot = { f = fr(p.f, 6, p.head + top, p.pw - 12, h + 4 + p.pad, { Name = "Footer", ZIndex = 3 }), y = top, h = h + 4 }
		p.foot = foot
	end
	local y = 0
	local n = #list
	local bw = (p.w - (n - 1) * 12) / n
	local x0 = p.x
	if n == 1 then
		bw = math.min(p.w, math.max(220, #(list[1].t or "") * 21 + 70))
		x0 = p.x + (p.w - bw) / 2
	end
	local out = {}
	for i, b in ipairs(list) do
		local spec = { name = "Btn" .. i, x = x0 + (i - 1) * (bw + 12), y = y, w = bw, h = h, bg = b.bg or BG.blue, dots = 28, z = 4 }
		local f
		if b.price then
			f = priceButton(foot.f, spec, 34)
			setPrice(f, b.price[1], b.price[2], b.price[3])
		else
			f = textButton(foot.f, spec, b.t, 34)
		end
		W.onTap(f.body, b.fn, b.quiet)
		out[i] = f
	end
	p.focus = out[n].body
	return out
end

-- big floating icon with rays (the mockup's .itemView)
function W.popPicture(p, key)
	local h = K.short and 145 or 208
	local y = W.popAdd(p, h)
	local v = fr(p.body, p.x, y, p.w, h, { Name = "View", ClipsDescendants = true, ZIndex = 3 })
	W.glow(v, p.w / 2, h * 0.6, p.w * 1.3, h * 1.5, "69fff7", 0.33, 1)
	rays(v, p.w / 2, h / 2, p.w * 0.95, 0.9, nil, 1)
	local pic = img(v, key, p.w * 0.05, h * 0.025, p.w * 0.9, h * 0.95, { ZIndex = 3 })
	float(pic, 2.8, 0.025, -1, 2, 0, nil)
	sparkle(v, p.w, h, 14, 5, nil, 4)
	return v, pic
end

-- exact odds: one line per creature, three luck settings. cols = { rows, rows, rows }
function W.oddsTable(p, cols, titles, firstTitle)
	local tall = K.tall
	local rowH, headH, gap = tall and 78 or 41, tall and 46 or 43, tall and 5 or 3
	local total = headH + 6 * (rowH + gap)
	local y = W.popAdd(p, total)
	local f = fr(p.body, p.x, y, p.w, total, { Name = "Odds", ZIndex = 3 })
	local colW = tall and (p.w / 3) or (0.21 * p.w)
	local function colX(c)
		return tall and ((c - 1) * p.w / 3) or (p.w * (0.37 + (c - 1) * 0.21))
	end
	local head = box(f, 0, 0, p.w, headH, H("040f34"), tall and 12 or 8, 0, { Name = "Head" })
	if not tall then
		txt(head, { t = firstTitle or "Catch", s = 22, c = H("8befff"), st = 0, x = 12, y = 0, w = 0.3 * p.w, h = headH, ax = "L" })
	end
	for c = 1, 3 do
		txt(head, { t = titles[c], s = tall and 23.6 or 22, c = (c == 3) and H("c5ff72") or H("8befff"), st = 0, x = colX(c) + 4, y = 0, w = colW - (tall and 8 or 16), h = headH, ax = tall and "C" or "R" })
	end
	for i = 1, 6 do
		local row = box(f, 0, headH + gap + (i - 1) * (rowH + gap), p.w, rowH, (i % 2 == 1) and H("25396a") or H("3d5992"), 8, (i % 2 == 1) and 0.47 or 0.68, { Name = "Row" .. i })
		local first = cols[1] and cols[1][i]
		txt(row, { t = first and first.name or TIER_NAMES[i], s = tall and 26 or 22, c = TINT[i], st = 0, x = tall and 15 or 12, y = tall and 6 or 0, w = (tall and p.w or 0.37 * p.w) - 20, h = tall and 34 or rowH, ax = "L" })
		for c = 1, 3 do
			local r = cols[c] and cols[c][i]
			txt(row, { t = r and W.pct(r.percent) or "-", s = tall and 23.6 or 19, font = FONT2, st = 0, c = (c == 3) and H("c5ff72") or WHITE, x = colX(c) + 4, y = tall and 42 or 0, w = colW - (tall and 8 or 16), h = tall and 30 or rowH, ax = tall and "C" or "R" })
		end
	end
end

-- the 100x explanation and the exact odds of the player's zone: the offer's own rows when given,
-- otherwise computed from the snapshot's luck with the shared odds code. Returns false without odds.
-- (phase 26) slam odds shown rounded: two decimals, two significant figures under 0.1% (14.67%, 0.0092%);
-- a positive chance never shows as 0%
function W.pct(v)
	v = num(v, 0)
	if v <= 0 then
		return "0%"
	end
	if v >= 0.1 then
		return trimNum(v, 2) .. "%"
	end
	return trimNum(v, math.max(2, 1 - math.floor(math.log10(v)))) .. "%"
end

function W.slamBody(p, offer, buying)
	local stage = zoneIndex()
	local zoneName = tostring((ZONES[stage] or {}).name or "Your zone")
	local cols, luck = nil, nil
	if type(offer) == "table" then
		local a, b, c = poolRows(offer.regular, true), poolRows(offer.perfect, true), poolRows(offer.boosted, true)
		if a and b and c then
			cols = { a, b, c }
			luck = { num(offer.regular.multiplier, nil), num(offer.perfect.multiplier, nil), num(offer.boosted.multiplier, nil) }
			if type(offer.zone) == "table" and offer.zone.name then
				zoneName = tostring(offer.zone.name)
			end
		end
	end
	if not cols then
		local normal, perfect, boosted = luckInfo()
		if normal then
			local c3 = catchPool(stage, boosted, true)
			cols = c3 and { catchPool(stage, normal), catchPool(stage, perfect), c3 } or nil
			luck = { normal, perfect, boosted }
		end
	end
	local y = W.popAdd(p, 66, 10)
	img(p.body, "icon/slam", p.x + 14, y, 77, 66, { ZIndex = 4 })
	txt(p.body, { t = "One charge makes one manual slam exactly 100× luck.", s = 28, c = H("e4ff72"), x = p.x + 104, y = y, w = p.w - 118, h = 66, wrap = true, ax = "L", z = 4 })
	W.popText(p, "It replaces your bait's bonus, Royal Feast and Perfect luck for that slam. Your bait stays on the chain. Cosmic Pearls stay the same.", 22, H("b3eaff"))
	if not cols then
		W.popText(p, "The odds are not available right now.", 26, WHITE)
		return false
	end
	local zy = W.popAdd(p, 50)
	-- (phase 17) rows by rarity when the pools are the new ones (cols[1].rarity) or computed here for them
	local byRarity = (type(cols[1]) == "table" and cols[1].rarity == true) or newPools()
	txt(p.body, { t = byRarity and "Rarity odds" or "Catch odds", s = 24, x = p.x, y = zy, w = p.w * 0.3, h = 50, ax = "L", z = 4 })
	local pillW = math.min(p.w * 0.66, #zoneName * 15 + 150)
	local pill = box(p.body, p.x + p.w - pillW, zy, pillW, 50, H("56d4ff"), 12, 0, { Name = "Zone", ZIndex = 4 })
	stroke(pill, 3, H("041132"))
	txt(pill, { t = zoneName .. " • Current", s = 24, c = H("071b3d"), st = 0, x = 10, y = 0, w = pillW - 20, h = 48, z = 5 })
	W.oddsTable(p, cols, { "Normal", "Perfect", "100× Slam" }, byRarity and "Rarity" or nil)
	-- (phase 17) how the species is drawn: six equally likely creatures, then the rarity above
	local okLine, how, who = pcall(speciesLine, cols, stage, zoneName)
	if okLine and how then
		how = (how:gsub("(%d+%.%d+)%%", function(n)
			return W.pct(tonumber(n))
		end))
		W.popText(p, how, K.tall and 22 or 19, WHITE, { st = 0, font = FONT2, gap = 6 })
		W.popText(p, who, K.tall and 21 or 18, H("8befff"), { st = 0, font = FONT2, gap = 8 })
	end
	-- the 100x column in two figures (91.74311927% and 0.00917431% at exactly 100), from the same rows
	local c = cols[3]
	W.popText(p, "100× Slam: Rare or better " .. W.pct(c[3].percent + c[4].percent + c[5].percent + c[6].percent) .. " • Secret " .. W.pct(c[6].percent), K.tall and 22 or 19, H("c5ff72"), { st = 0, font = FONT2, gap = 6 })
	if luck[1] and luck[2] and luck[3] then
		W.popText(p, "Your luck here: " .. fmtMult(luck[1]) .. "x • Perfect " .. fmtMult(luck[2]) .. "x • 100× Slam " .. fmtMult(luck[3]) .. "x", K.tall and 22 or 19, H("c5ff72"), { st = 0, font = FONT2, gap = 6 })
	end
	W.popText(p, "Percentages are rounded and may not total 100%." .. (buying and "" or " Auto and regular lifts never spend a charge."), K.tall and 23 or 18, H("a5d4ff"), { st = 0, font = FONT2 })
	return true
end

function Pop.dismiss()
	if st.popup == "charge" then
		Pop.finishCharge() -- skip the build-up, never the reveal
		return
	end
	closePopup()
end

function Pop.toDock()
	closePopup()
	LuckyShop.close()
	callback("goToDock")
end

function Pop.unavailable(reason)
	local p = W.popBegin("Not available")
	if reason == "policy" then
		W.popText(p, "Not available for your account", 34, H("fff17a"), { sh = true })
		W.popText(p, "Cosmic Pearls and Luck Slams are paid random items. They are turned off for your account or region.", 26, WHITE)
		W.popText(p, "Buddies and charges you already own are kept.", 22, H("b3eaff"))
	elseif reason == "timeout" then
		W.popText(p, "No answer from the shop", 34, H("fff17a"), { sh = true })
		W.popText(p, "Please try again in a moment. Nothing was bought.", 26, WHITE)
	else
		W.popText(p, "Not on sale right now", 34, H("fff17a"), { sh = true })
		W.popText(p, "This item can't be bought at the moment. Check back soon!", 26, WHITE)
	end
	W.popButtons(p, { { t = "Back to shop", bg = BG.magenta, fn = closePopup } })
	W.popEnd(p)
end

-- checkout: what you get, the odds where it is random, the live Robux price, a clear cancel.
-- Confirm only asks the server to open the Roblox purchase prompt.
function Pop.checkout(key)
	local offer = st.offers[key]
	local state = offer and offer.state or "none"
	local data = (offer and type(offer.data) == "table") and offer.data or {}
	local paid = PAID[key]
	local kind = (paid and paid.kind) or data.kind
	local count = math.max(1, floor(num(data.count, paid and paid.count or 1)))
	local passRec, packRec
	for _, r in ipairs(PASSES) do
		if r.key == key then
			passRec = r
		end
	end
	for _, r in ipairs(PACKS) do
		if r.key == key then
			packRec = r
		end
	end
	local title = "Checkout"
	if kind == "pearl" then
		title = "Cosmic Pearl ×" .. count
	elseif kind == "slam" then
		title = count .. " × Lucky Slam" .. (count > 1 and "s" or "")
	elseif passRec then
		title = "Game pass"
	elseif packRec then
		title = "Cash pack"
	end
	local cancel = { t = "Cancel", bg = BG.hot, fn = closePopup }
	if state == "wait" then
		local p = W.popBegin(title)
		W.popText(p, "Checking the price...", 30, WHITE)
		W.popText(p, "Nothing is bought until you confirm in the Roblox window.", 22, H("b3eaff"))
		W.popButtons(p, { cancel })
		W.popEnd(p)
		return
	end
	if state ~= "ok" then
		st.popup, st.popupArg = "unavailable", (offer and offer.reason) or (paid and "policy" or "setup")
		Pop.unavailable(st.popupArg)
		return
	end
	local price = num(data.price, nil)
	local function buy(verb)
		return {
			t = verb, bg = BG.fresh, quiet = true, price = price and { "robux", commas(price), verb } or { "buy", verb },
			fn = function()
				st.prompted = { key = key, at = os.clock() }
				st.minisAtPrompt = {}
				for i = 1, #MINIS do
					st.minisAtPrompt[i] = miniCount(i)
				end
				if kind == "pearl" and locked(#MINIS) then
					st.secretHold = os.clock()
				end
				playSound("click")
				send("Shop", "prompt", key)
				closePopup()
			end,
		}
	end
	local note = price and "You confirm the price in the Roblox window." or "The price is shown in the Roblox window before you pay."
	local p
	if kind == "pearl" then
		local rows = poolRows(data.perOpen)
		p = W.popBegin(title)
		W.popText(p, "One Mini Buddy per pearl", 26, WHITE, { gap = 12 })
		local rowH = K.tall and 67 or 59
		for i, m in ipairs(MINIS) do
			local y = W.popAdd(p, rowH, (i < #MINIS) and 4 or nil)
			local row = box(p.body, p.x, y, p.w, rowH, H("286ec7"), 14, 0.72, { Name = "Row" .. i, ZIndex = 3 })
			img(row, locked(i) and "icon/mystery" or m.art, 13, 1, p.w * 0.11, rowH - 2, { ZIndex = 4 })
			txt(row, { t = rows and rows[i].name or m.name, s = 25, x = 21 + p.w * 0.11, y = 0, w = p.w * 0.6, h = rowH, ax = "L", z = 4 })
			txt(row, { t = fmtPct(rows and rows[i].percent or m.pct), s = 25, c = TINT[i], x = p.w - 13 - p.w * 0.22, y = 0, w = p.w * 0.22, h = rowH, ax = "R", z = 4 })
		end
		W.popText(p, "Each opening has the same odds. Duplicates stack. Slam luck has no effect.", 22, H("b3eaff"), { gap = 8 })
		W.popText(p, note, 22, H("feec96"))
		W.popButtons(p, { cancel, buy("Open") })
	elseif kind == "slam" then
		-- (phase 26) a compact card; its Odds button opens the full odds (before any purchase) in the
		-- same dialog, with Back to the card. Buying is the same buy() either way.
		if not st.popQuiet then
			st.slamOddsKey = nil -- a fresh checkout opens on the card
		end
		-- buttons at least ~46 px tall on a phone
		local bh = math.max(K.tall and 85 or 65, math.ceil(46 / math.max(ui.pxScale or 1, 0.01)))
		if st.slamOddsKey == key then
			p = W.popBegin(title, true)
			p.btnH = bh
			W.slamBody(p, data, true)
			W.popText(p, note, K.tall and 23 or 19, H("feec96"), { st = 0, font = FONT2 })
			W.popButtons(p, { { t = "Back", bg = BG.blue, fn = function()
				st.slamOddsKey = nil
				W.reshow()
			end }, buy("Buy") })
		else
			p = W.popBegin(title)
			p.btnH = bh
			W.popPicture(p, "icon/slam")
			W.popText(p, (count > 1) and ("Your next " .. count .. " slams get 100× luck!") or "Your next slam gets 100× luck!", K.tall and 30 or 32, H("e4ff72"), { sh = true, gap = 14 })
			local oh, ow = bh, 250
			local oy = W.popAdd(p, oh)
			local odds = textButton(p.body, { name = "OddsBtn", x = p.x + (p.w - ow) / 2, y = oy, w = ow, h = oh, bg = BG.sky, dots = 28, z = 4 }, "View odds", 28)
			W.onTap(odds.body, function()
				st.slamOddsKey = key
				W.reshow()
			end)
			W.popButtons(p, { cancel, buy("Buy") })
		end
	elseif passRec then
		p = W.popBegin(title)
		W.popPicture(p, passRec.icon)
		W.popText(p, tostring(data.name or passRec.name), 40, H("fff17a"), { sh = true, gap = 8 })
		W.popText(p, passRec.desc, 26, WHITE)
		if data.owned == true or passOwned(key) then
			W.popText(p, "You already own this pass.", 22, H("b3eaff"))
			W.popButtons(p, { { t = "Done", bg = BG.fresh, fn = closePopup } })
		else
			W.popText(p, "Yours forever. " .. note, 22, H("b3eaff"))
			W.popButtons(p, { cancel, buy("Buy") })
		end
	else
		local coins = cashOpt(data.coins) or (packRec and packCoins(packRec)) or nil
		local exact = coins and W.exactText(coins)
		p = W.popBegin(title)
		W.popPicture(p, packRec and packRec.icon or "icon/cash")
		W.popText(p, coins and W.grantText(coins) or "Cash pack", 40, H("fff17a"), { sh = true, gap = 8 })
		if exact then
			-- the exact amount granted, every digit
			W.popText(p, "Exactly " .. exact, 24, H("c5ff72"), { gap = 8 })
		end
		W.popText(p, "Tank cash, added to your balance right away.", 26, WHITE)
		W.popText(p, note, 22, H("b3eaff"))
		W.popButtons(p, { cancel, buy("Buy") })
	end
	W.popEnd(p)
end

function Pop.slamOdds()
	local p = W.popBegin("100× Slam odds", true)
	W.slamBody(p, nil, false)
	local list = { { t = "Back", bg = BG.blue, fn = closePopup } }
	if charges() > 0 and eligible() then
		list[2] = { t = "Go to dock", bg = BG.fresh, fn = Pop.toDock }
	end
	W.popButtons(p, list)
	W.popEnd(p)
end

function Pop.boostReady(n)
	n = num(n, nil) or charges()
	local p = W.popBegin("Luck Slams ready!")
	W.popPicture(p, "icon/slam")
	W.popText(p, plural(n, "charge") .. " ready", 40, H("fff17a"), { sh = true, gap = 8 })
	W.popText(p, "Tap 100× SLAM! at the dock to use one.", 26, WHITE)
	W.popText(p, "Regular lifts and Auto save your charges.", 22, H("b3eaff"))
	W.popButtons(p, { { t = "Stay here", bg = BG.blue, fn = closePopup }, { t = "Go to dock", bg = BG.fresh, fn = Pop.toDock } })
	W.popEnd(p)
end

-- after a pass or cash pack grant. arg = { kind = "pass" | "cash", key, coins }
function Pop.paid(arg)
	local p
	if arg.kind == "pass" then
		local rec
		for _, r in ipairs(PASSES) do
			if r.key == arg.key then
				rec = r
			end
		end
		p = W.popBegin("Pass active!")
		W.popPicture(p, rec and rec.icon or "icon/shop")
		W.popText(p, rec and rec.name or "Game pass", 40, H("fff17a"), { sh = true, gap = 8 })
		W.popText(p, rec and rec.done or "Thank you!", 26, WHITE)
	else
		local rec
		for _, r in ipairs(PACKS) do
			if r.key == arg.key then
				rec = r
			end
		end
		p = W.popBegin("Cash added!")
		W.popPicture(p, rec and rec.icon or "icon/cash")
		W.popText(p, arg.coins and W.grantText(arg.coins) or "Cash pack", 40, H("fff17a"), { sh = true, gap = 8 })
		W.popText(p, "Balance " .. fmtCash(coinsNow()), 26, WHITE)
	end
	W.popButtons(p, { { t = "Done", bg = BG.fresh, fn = closePopup } })
	W.popEnd(p)
end

function Pop.broke(short)
	local p = W.popBegin("More cash needed")
	W.popPicture(p, "icon/cash")
	W.popText(p, "Earn " .. fmtCash(short) .. " more from your tank.", 26, WHITE)
	W.popButtons(p, { { t = "Go lift!", bg = BG.fresh, fn = function()
		closePopup()
		LuckyShop.close()
	end } })
	W.popEnd(p)
end

-- gifting is not built yet: a preview that says so and sells nothing
function Pop.gift()
	local p = W.popBegin("Gift a friend")
	W.popPicture(p, "icon/gift")
	W.popText(p, "Coming soon", 40, H("fff17a"), { sh = true, gap = 8 })
	W.popText(p, "Soon you can gift passes and cash packs to friends.", 26, WHITE)
	W.popText(p, "Cosmic Pearls and Luck Slams can't be gifted.", 22, H("b3eaff"))
	W.popButtons(p, { { t = "Back to shop", bg = BG.magenta, fn = closePopup } })
	W.popEnd(p)
end

function Pop.mystery()
	local p = W.popBegin("Mystery Buddy")
	W.popPicture(p, "icon/mystery")
	W.popText(p, "Secret • 1%", 40, H("fff17a"), { sh = true, gap = 8 })
	W.popText(p, "Open a Cosmic Pearl for a chance to reveal this buddy.", 26, WHITE, { lines = 2 })
	W.popText(p, "Its picture unlocks when you collect it.", 22, H("b3eaff"))
	W.popButtons(p, { { t = "All odds", bg = BG.blue, fn = function()
		showPopup("pearlOdds")
	end }, { t = "Back to shop", bg = BG.magenta, fn = closePopup } })
	W.popEnd(p)
end

-- grid of Mini Buddy cards. mode = "collection" | "odds" | "results"; fresh[k] marks a NEW! card
function W.matrix(p, list, mode, fresh)
	local ten = #list > 6
	local cols = ten and (K.tall and 3 or 5) or 3
	local gap = ten and 10 or 12
	local imgH = ten and (K.tall and 109 or 95) or (K.short and 88 or 119)
	local nameS = ten and (K.tall and 20 or 15) or 19
	local labS = ten and (K.tall and 19 or 17) or 24
	local nameH = nameS * 2.3
	local cellW = (p.w - (cols - 1) * gap) / cols
	local cellH = 10 + imgH + 3 + nameH + 3 + labS * 1.25 + 13
	local rowsN = math.ceil(#list / cols)
	local y0 = W.popAdd(p, rowsN * cellH + (rowsN - 1) * gap)
	for k, i in ipairs(list) do
		local m = MINIS[i]
		local cx = p.x + ((k - 1) % cols) * (cellW + gap)
		local cy = y0 + math.floor((k - 1) / cols) * (cellH + gap)
		local holder = fr(p.body, cx + cellW / 2, cy + cellH / 2, cellW, cellH, { Name = "Cell" .. k, AnchorPoint = VC, ZIndex = 3 })
		local sc = new("UIScale", nil, holder)
		box(holder, 0, 4, nil, nil, H("030516"), 17, 0, { Name = "Drop" })
		local b = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = H("181c47"), BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2, ClipsDescendants = true }, holder)
		corner(b, 17)
		stroke(b, 4, TINT[i])
		W.glow(b, cellW / 2, cellH * 0.3, cellW * 1.9, cellH * 1.5, TINT_HEX[i], 0.62, 1)
		local hidden = locked(i)
		local seen = miniCount(i) > 0
		local pic = img(b, hidden and "icon/mystery" or m.art, 4, 10, cellW - 8, imgH, { ZIndex = 3 })
		if mode == "collection" and not seen and not hidden then
			pic.ImageTransparency = 0.4
			pic.ImageColor3 = Color3.fromRGB(120, 125, 150)
		end
		txt(b, { t = (hidden and mode ~= "odds") and "Mystery Buddy" or m.name, s = nameS, x = 6, y = 10 + imgH + 3, w = cellW - 12, h = nameH, wrap = true, z = 4 })
		local label, color = "", H("fff47a")
		if mode == "odds" then
			label = m.pct .. "%"
		elseif mode == "results" then
			label, color = TIER_NAMES[i], TINT[i]
		elseif equippedMini() == i then
			label = "Equipped"
		else
			label = seen and ("Owned x" .. commas(miniCount(i))) or "Undiscovered"
		end
		txt(b, { t = label, s = labS, c = color, x = 6, y = 10 + imgH + 3 + nameH + 3, w = cellW - 12, h = labS * 1.25, z = 4 })
		if fresh and fresh[k] then
			local tag = box(b, 5, 8, 62, 27, WHITE, 9, 0, { Name = "New", Rotation = -6, ZIndex = 5 })
			grad(tag, 90, "ffd02e ff3979")
			stroke(tag, 2, INK)
			txt(tag, { t = "NEW!", s = 17, x = 2, y = 0, w = 58, h = 25, z = 6 })
		end
		pressable(b, sc)
		W.onTap(b, function()
			showPopup("mini", { i = i, source = mode })
		end)
		if mode == "results" and not st.popQuiet then
			pop(sc, 0.1, 0.38, 1, (k - 1) * 0.063)
		end
	end
end

function Pop.collection()
	local p = W.popBegin("Mini Buddies")
	W.matrix(p, { 1, 2, 3, 4, 5, 6 }, "collection")
	W.popText(p, "Tap a buddy to inspect it. Equip one to join you at the dock. Mini Buddies give no tank income or depth unlocks.", 22, H("b3eaff"))
	W.popButtons(p, { { t = "View odds", bg = BG.blue, fn = function()
		showPopup("pearlOdds")
	end } })
	W.popEnd(p)
end

function Pop.pearlOdds()
	local p = W.popBegin("Cosmic Pearl odds")
	W.matrix(p, { 1, 2, 3, 4, 5, 6 }, "odds")
	W.popText(p, "Each pearl gives one cosmetic buddy. Every opening has the same odds. Duplicates count toward your collection. Lift luck has no effect.", 22, H("b3eaff"))
	W.popButtons(p, { { t = "My buddies", bg = BG.blue, fn = function()
		showPopup("collection")
	end } })
	W.popEnd(p)
end

-- the turning 3D buddy (a clone of the creature model in a ViewportFrame); its portrait when the
-- model is not there
function W.buddyView(parent, i, w, h)
	local m = MINIS[i]
	local model = nil
	pcall(function()
		local folder = ReplicatedStorage:FindFirstChild("OceanAssets")
		folder = folder and folder:FindFirstChild("Creatures")
		local src = folder and folder:FindFirstChild(m.creature)
		if src and src:IsA("Model") then
			model = src:Clone()
		end
	end)
	if not model then
		local pic = img(parent, m.art, w * 0.2, h * 0.05, w * 0.6, h * 0.9, { ZIndex = 3 })
		float(pic, 2.8, 0.025, -1, 2, 0, nil)
		return
	end
	local vp = new("ViewportFrame", {
		Name = "View", BackgroundTransparency = 1, Position = O(w * 0.03, h * 0.05), Size = O(w * 0.94, h * 0.9), ZIndex = 3,
		Ambient = Color3.fromRGB(205, 205, 220), LightColor = Color3.fromRGB(255, 255, 255), LightDirection = Vector3.new(-0.4, -0.8, -0.5),
	}, parent)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		elseif d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	model.Parent = vp
	local cam = new("Camera", { FieldOfView = 30 }, vp)
	vp.CurrentCamera = cam
	local cf, size = model:GetBoundingBox()
	local centre = cf.Position
	local dist = (size.Magnitude / 2) / math.sin(math.rad(15)) * 0.56
	st.viewYaw = 0.6
	local function aim(_, frozen, dt)
		if not frozen and not st.viewDrag then
			st.viewYaw += (dt or 0) * 0.5
		end
		local yaw = st.viewYaw
		local dir = Vector3.new(sin(yaw) * cos(0.2), sin(0.2), cos(yaw) * cos(0.2))
		cam.CFrame = CFrame.lookAt(centre + dir * dist, centre)
	end
	aim(0, true, 0)
	animate({ kind = "fn", obj = vp, fn = aim })
	-- drag to spin
	local hit = new("TextButton", { Name = "Spin", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = S(1, 1), ZIndex = 4, Selectable = false }, vp)
	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			st.viewDrag = { x = input.Position.X, yaw = st.viewYaw }
		end
	end)
	hit.InputChanged:Connect(function(input)
		local drag = st.viewDrag
		if drag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			st.viewYaw = drag.yaw - (input.Position.X - drag.x) * 0.012
			aim(0, true, 0)
		end
	end)
	hit.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			st.viewDrag = nil
		end
	end)
	hit.MouseLeave:Connect(function()
		st.viewDrag = nil
	end)
end

-- inspect one buddy. arg = { i, source = "odds" | "collection" | "results" | "won", isNew }
function Pop.mini(arg)
	local i = arg.i
	if locked(i) then
		st.popup, st.popupArg = "mystery", nil
		Pop.mystery()
		return
	end
	local m = MINIS[i]
	local won = arg.source == "won"
	local count = miniCount(i)
	local title = "Mini Buddy"
	if won then
		title = (i == #MINIS and arg.isNew) and "Secret found!" or (arg.isNew and "New Mini Buddy!" or "Another buddy!")
	end
	local p = W.popBegin(title)
	local h = K.short and 243 or 295
	local y = W.popAdd(p, h)
	local _, body = W.offerFrame(p.body, p.x, y, p.w, h, { name = "Window", z = 3, color = "2a1a7a", ringA = 0.9 })
	local sky = img(body, "sky", 0, 0, nil, nil, { Name = "Sky", ScaleType = Enum.ScaleType.Crop, ZIndex = 1 })
	corner(sky, 24)
	W.glow(body, p.w / 2, h * 0.55, p.w * 1.1, h * 1.5, "8bf5ff", 0.7, 1)
	rays(body, p.w / 2, h / 2, p.w * 1.1, 0.8, nil, 1)
	W.buddyView(body, i, p.w, h)
	sparkle(body, p.w, h, 20, 10, nil, 5)
	if not won then
		for side = 0, 1 do
			local arrow = textButton(body, { name = side == 0 and "Prev" or "Next", x = side == 0 and (p.w * 0.02 + 5) or (p.w * 0.98 - 65), y = h / 2 - 33, w = 60, h = 65, bg = BG.gum, z = 6 }, side == 0 and "<" or ">", 41)
			W.onTap(arrow.body, function()
				showPopup("mini", { i = (i - 1 + (side == 0 and #MINIS - 1 or 1)) % #MINIS + 1, source = arg.source })
			end)
		end
	end
	W.popText(p, m.name, 40, H("fff17a"), { sh = true, gap = 8 })
	W.popText(p, '<font color="#' .. TINT_HEX[i] .. '">' .. TIER_NAMES[i] .. "</font> • " .. m.pct .. "% • " .. (count > 0 and ("Owned x" .. commas(count)) or "Undiscovered"), 26, WHITE, { rich = true })
	W.popText(p, won and "Your mini companion can join you at the dock." or "Drag to spin • Cosmetic companion", 22, H("b3eaff"))
	local back = { t = "Done", bg = BG.blue, fn = closePopup }
	if arg.source == "odds" then
		back = { t = "All odds", bg = BG.blue, fn = function()
			showPopup("pearlOdds")
		end }
	elseif arg.source == "collection" then
		back = { t = "All buddies", bg = BG.blue, fn = function()
			showPopup("collection")
		end }
	elseif arg.source == "results" and st.lastResults then
		back = { t = "All rewards", bg = BG.blue, fn = function()
			st.popQuiet = true
			showPopup("results", st.lastResults)
			st.popQuiet = false
		end }
	end
	local list = { back }
	if count > 0 then
		local on = equippedMini() == i
		list[2] = { t = on and "Unequip" or "Equip", bg = BG.fresh, quiet = true, fn = function()
			playSound("equip")
			if on then
				send("Shop", "equipMini", nil)
			else
				send("Shop", "equipMini", m.id)
			end
			closePopup()
		end }
	end
	W.popButtons(p, list)
	W.popEnd(p)
end

-- the buddies a pearl grant gave. arg = { list = { index }, fresh = { bool }, firstSecret }
function Pop.results(arg)
	st.lastResults = arg
	local p = W.popBegin(#arg.list .. " Mini Buddies!", #arg.list > 6)
	W.matrix(p, arg.list, "results", arg.fresh)
	W.popText(p, "Pick a buddy to inspect or equip it.", 22, H("b3eaff"))
	W.popButtons(p, { { t = "Done", bg = BG.fresh, fn = closePopup } })
	W.popEnd(p)
end

-- the pearl build-up before a reveal (only ever started by a Granted notice)
function Pop.charge(arg)
	closePopup(true)
	ui.curtain.Visible = true
	local size = math.min(540, st.vw * 0.8, st.vh * 0.65)
	local f = fr(ui.popLayer, st.vw / 2, st.vh / 2, size, size, { Name = "Popup", AnchorPoint = VC })
	local spin = img(f, "fx/rays", size / 2, size / 2, size * 2.2, size * 2.2, { Name = "Rays", AnchorPoint = VC, ZIndex = 1 })
	animate({ kind = "spin", obj = spin, period = 2.8 })
	W.glow(f, size / 2, size / 2, size * 1.5, size * 1.5, "86fff9", 0.7, 2)
	local pearl = img(f, "icon/cosmic", size / 2, size / 2, size, size, { Name = "Pearl", AnchorPoint = VC, ZIndex = 3 })
	ui.popup = { f = f, kind = "charge" }
	st.chargeArg = arg
	st.chargeGen += 1
	local gen = st.chargeGen
	playSound("charge")
	local dur = still() and 0.09 or 0.83
	local t0 = os.clock()
	local keys = { { 0, 0.05, 30 }, { 0.31, 0.91, -9 }, { 0.48, 0.8, 9 }, { 0.68, 1, -6 }, { 0.79, 0.95, 6 }, { 0.94, 1.27, 0 }, { 1, 1.37, 0 } }
	animate({ kind = "fn", obj = pearl, fn = function()
		local k = clamp((os.clock() - t0) / dur, 0, 1)
		local a, b = keys[#keys - 1], keys[#keys]
		for n = 1, #keys - 1 do
			if k <= keys[n + 1][1] then
				a, b = keys[n], keys[n + 1]
				break
			end
		end
		local t = (k - a[1]) / (b[1] - a[1])
		local s = size * (a[2] + (b[2] - a[2]) * t)
		pearl.Size = O(s, s)
		pearl.Rotation = a[3] + (b[3] - a[3]) * t
		pearl.ImageTransparency = (k > 0.94) and (k - 0.94) / 0.06 or 0
	end })
	task.delay(dur, function()
		if st.chargeGen == gen and st.popup == "charge" then
			Pop.finishCharge()
		end
	end)
end

function Pop.finishCharge()
	local arg = st.chargeArg
	st.chargeGen += 1
	st.chargeArg = nil
	stopSound("charge")
	st.secretHold = nil
	if not arg then
		closePopup()
		return
	end
	local best, secret = 1, false
	for _, i in ipairs(arg.list) do
		best = math.max(best, i)
		secret = secret or i == #MINIS
	end
	if secret then
		st.secretRevealed = true -- from now on the real portrait, everywhere
	end
	refreshAll(true)
	if #arg.list == 1 then
		showPopup("mini", { i = arg.list[1], source = "won", isNew = arg.fresh[1] == true })
	else
		showPopup("results", arg)
	end
	playSound(secret and "secret" or "reveal")
	FX.burst(TINT_HEX[best])
	if arg.firstSecret then
		FX.secret()
	end
end

----------------------------------------------------------------------------------------
-- effects inside the shop
----------------------------------------------------------------------------------------
-- confetti of stars and bubbles from the middle of the screen
function FX.burst(hex)
	if still() or not ui.fx or not ui.fx.Parent then
		return
	end
	local vw, vh = st.vw, st.vh
	local layer = fr(ui.fx, 0, 0, vw, vh, { Name = "Burst" })
	local cx, cy = vw / 2, vh * 0.49
	local su = math.min(vw / 960, vh / 630)
	local tints = { H(hex or "7ffff7"), WHITE, WHITE, H("fff168"), H("ff78d8"), H("75fff4") }
	local parts = {}
	for k = 0, 43 do
		local ang = k * 0.613 - 3
		local r = (0.45 + math.random() * 0.6) * su
		local size = (6 + math.random() * 11) * su * 2.4
		local bubble = k % 6 == 2
		local b = bit(layer, bubble and "bubble" or "star", cx, cy, size, size, { AnchorPoint = VC, ZIndex = 2 })
		if not bubble then
			b.ImageColor3 = tints[k % 6 + 1]
		end
		parts[#parts + 1] = { b = b, vx = cos(ang) * r * 670, vy = sin(ang) * r * 540, size = size, rot = math.random() * 360 }
	end
	local t0 = os.clock()
	animate({ kind = "fn", obj = layer, fn = function()
		local k = (os.clock() - t0) / 1.06
		if k >= 1 then
			layer:Destroy()
			return
		end
		local a = 1 - (1 - k) ^ 2.4
		local alpha = math.min(1, (1 - k) * 1.8)
		for _, pt in ipairs(parts) do
			local s = pt.size * (1 - k * 0.65)
			pt.b.Position = O(cx + pt.vx * a, cy + pt.vy * a + 290 * su * k * k)
			pt.b.Size = O(s, s)
			pt.b.ImageTransparency = 1 - alpha
			pt.b.Rotation = pt.rot + k * 230
		end
	end })
end

-- the bright first-Secret reveal: a white flash, gold rays and a pink glow behind the dialog, two more bursts
function FX.secret()
	if still() or not ui.fx or not ui.fx.Parent then
		return
	end
	local vw, vh = st.vw, st.vh
	local flash = box(ui.fx, -vw, -vh, vw * 3, vh * 3, WHITE, nil, 0.05, { Name = "Flash" })
	tween(flash, 0.7, { BackgroundTransparency = 1 })
	local size = math.max(vw, vh) * 1.3
	local r = img(ui.popLayer, "fx/rays", vw / 2, vh / 2, size, size, { Name = "SecretRays", AnchorPoint = VC, ZIndex = 0, ImageColor3 = H("fff07a") })
	animate({ kind = "spin", obj = r, period = 6 })
	local g = W.glow(ui.popLayer, vw / 2, vh / 2, size * 0.8, size * 0.8, "ff79bd", 0.75, 0)
	tween(r, 2.2, { ImageTransparency = 1 }, QUAD, IN, 0.8)
	tween(g, 2.2, { ImageTransparency = 1 }, QUAD, IN, 0.8)
	task.delay(0.22, FX.burst, "ff79bd")
	task.delay(0.5, FX.burst, "fff04d")
	task.delay(3.2, function()
		flash:Destroy()
		r:Destroy()
		g:Destroy()
	end)
end

----------------------------------------------------------------------------------------
-- notices from the server
----------------------------------------------------------------------------------------
function LuckyShop.onNotice(kind, data)
	data = type(data) == "table" and data or {}
	if kind == "Granted" then
		local what = data.kind
		st.prompted = nil
		if what == "pearl" then
			local list, used = {}, {}
			if type(data.results) == "table" then
				for _, id in ipairs(data.results) do
					local i = MINI_AT[id]
					if i then
						list[#list + 1] = i
						used[i] = (used[i] or 0) + 1
					end
				end
			end
			if #list == 0 then
				st.secretHold, st.minisAtPrompt = nil, nil
				playSound("buy")
				toast("Cosmic Pearl opened!")
				refreshAll(true)
				return
			end
			-- NEW! marks: what was owned before this grant (the counts at the prompt, else the saved
			-- counts minus this grant)
			local fresh, seen, firstSecret = {}, {}, false
			for k, i in ipairs(list) do
				local before = st.minisAtPrompt and st.minisAtPrompt[i] or math.max(0, miniCount(i) - used[i])
				fresh[k] = before == 0 and not seen[i]
				seen[i] = true
				firstSecret = firstSecret or (i == #MINIS and fresh[k])
			end
			st.minisAtPrompt = nil
			local arg = { list = list, fresh = fresh, firstSecret = firstSecret }
			if st.open then
				showPopup("charge", arg)
			else
				-- the reveal waits for the next visit (the Secret stays hidden until then)
				if firstSecret then
					st.secretHold = os.clock() + 1e7
				end
				st.queued = function()
					showPopup("charge", arg)
				end
				toast(#list == 1 and "A Mini Buddy is waiting in the Shop!" or (#list .. " Mini Buddies are waiting in the Shop!"))
			end
		elseif what == "slam" then
			playSound("buy")
			if st.open then
				showPopup("boostReady", num(data.charges, nil))
				FX.burst("acff20")
			else
				toast("Luck Slams ready!")
			end
		elseif what == "cash" or what == "pass" then
			playSound("buy")
			if st.open then
				showPopup("paid", { kind = what, key = data.key, coins = (cashOpt(data.coins)) })
				FX.burst("ffff57")
			elseif what == "cash" then
				toast(cashOpt(data.coins) and ("+" .. fmtCash(data.coins) .. " added!") or "Cash added!")
			else
				toast("Pass active!")
			end
		end
		refreshAll(true)
		Dock.refresh()
	elseif kind == "Denied" then
		local reason = tostring(data.reason)
		local slam = data.boosted == true or (st.slamPending and DENIED_TEXT[reason] ~= nil)
		if slam then
			st.slamPending = false
			Dock.refresh()
			toast(DENIED_TEXT[reason] or "That slam could not start")
		elseif data.action == "prompt" then
			if type(data.key) == "string" then
				st.offers[data.key] = { state = "none", at = os.clock() }
			end
			st.secretHold, st.prompted = nil, nil
			refreshAll(true)
			toast("That item is not available right now")
		elseif st.open and (data.action == "buyTrail" or data.action == "equipTrail" or data.action == "equipMini") then
			toast("That did not go through")
		end
	elseif kind == "SaveWarning" then
		toast("Saving is delayed. Your items are safe.")
	end
end

----------------------------------------------------------------------------------------
-- frame update, input
----------------------------------------------------------------------------------------
-- the header balance: exact, settled from the last snapshot, written at most four times a second
function W.cashTick(force)
	local now = os.clock()
	if not force and now - st.cashAt < 0.25 then
		return
	end
	st.cashAt = now
	local text = fmtCash(coinsNow())
	if ui.cashLabel and (force or text ~= st.cashText) then
		st.cashText = text
		setT(ui.cashLabel, text)
	end
end

function W.step(dt)
	if st.slamPending and os.clock() - st.slamPendingAt > 12 then
		st.slamPending = false
		Dock.refresh()
	end
	if st.secretHold and os.clock() - st.secretHold > 90 then
		st.secretHold = nil
		refreshAll(true)
	end
	Dock.step(dt)
	if not st.open or not ui.root then
		return
	end
	st.acc = (st.acc or 0) + dt
	if st.acc >= 1 / 30 then
		stepAnim(math.min(st.acc, 0.1))
		st.acc = 0
	end
	W.cashTick(false)
end

function W.tabStep(dir)
	local at = 1
	for i, s in ipairs(SECTIONS) do
		if s.id == st.tab then
			at = i
		end
	end
	local target = SECTIONS[clamp(at + dir, 1, #SECTIONS)]
	playSound("click")
	jump(target.id)
	W.select(navBtns[target.id] and navBtns[target.id].btn)
end

function W.onInput(input, processed)
	local code = input.KeyCode
	if st.open then
		if code == Enum.KeyCode.Escape or code == Enum.KeyCode.ButtonB or (code == Enum.KeyCode.B and not processed) then
			if ui.popup or st.popup then
				Pop.dismiss()
			else
				LuckyShop.close()
			end
		elseif code == Enum.KeyCode.ButtonL1 and not st.popup then
			W.tabStep(-1)
		elseif code == Enum.KeyCode.ButtonR1 and not st.popup then
			W.tabStep(1)
		elseif code == Enum.KeyCode.DPadDown or code == Enum.KeyCode.DPadUp or code == Enum.KeyCode.DPadLeft or code == Enum.KeyCode.DPadRight then
			-- first pad press with nothing selected: start on the dialog or the first buy button
			pcall(function()
				local cur = GuiService.SelectedObject
				if cur == nil or not cur:IsDescendantOf(ui.gui) then
					GuiService.SelectedObject = (ui.popup and ui.popup.focus) or ui.firstBtn
				end
			end)
		end
	elseif LuckyShop.gamepadSlamKey and code == LuckyShop.gamepadSlamKey and st.dockShown then
		Dock.use()
	end
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function W.blur(on)
	if ui.preview then
		return
	end
	pcall(function()
		if ui.blur then
			ui.blur:Destroy()
			ui.blur = nil
		end
		local cam = Workspace.CurrentCamera
		if on and cam then
			ui.blur = new("BlurEffect", { Name = "LuckyShopBlur", Size = 10 }, cam)
		end
	end)
end

function W.connect()
	local conns = ui.conns
	local function relayout()
		st.layoutGen = (st.layoutGen or 0) + 1
		local gen = st.layoutGen
		task.delay(0.15, function()
			if gen ~= st.layoutGen or not ui.gui then
				return
			end
			Dock.build()
			Dock.refresh()
			if st.open then
				local tab, popup, arg = st.tab, st.popup, st.popupArg
				build()
				jump(tab, true)
				if popup and popup ~= "charge" then
					showPopup(popup, arg)
				end
			end
		end)
	end
	conns[#conns + 1] = ui.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
	conns[#conns + 1] = UIS.InputBegan:Connect(function(input, processed)
		local ok, err = pcall(W.onInput, input, processed)
		if not ok then
			warn("[LuckyShop] input failed: " .. tostring(err))
		end
	end)
	conns[#conns + 1] = RunService.RenderStepped:Connect(function(dt)
		local ok, err = pcall(W.step, dt)
		if not ok and not st.stepWarned then
			st.stepWarned = true
			warn("[LuckyShop] frame update failed: " .. tostring(err))
		end
	end)
end

function LuckyShop.init(d)
	if type(d) == "table" then
		deps.fire = d.fire
		deps.HUD = d.HUD
	end
	if st.inited then
		return
	end
	local player = Players.LocalPlayer
	if not player then
		return -- not a client (Edit mode uses _preview)
	end
	st.inited = true
	local playerGui = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui")
	for _, name in ipairs({ "LuckyShop", "LuckyShopDock" }) do
		local old = playerGui:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local function screen(name, order)
		local gui = new("ScreenGui", { Name = name, ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = order }, nil)
		pcall(function()
			gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
		end)
		pcall(function()
			gui.ClipToDeviceSafeArea = false
		end)
		return gui
	end
	ui.dockGui = screen("LuckyShopDock", 12) -- just above the HUD (10)
	ui.gui = screen("LuckyShop", 30)
	ui.gui.Enabled = false
	ui.dockGui.Parent = playerGui
	ui.gui.Parent = playerGui
	Dock.build()
	Dock.refresh()
	W.connect()
	-- build the (hidden) room a little later, so the first visit opens without a hitch
	task.delay(4, function()
		if ui.gui and not ui.root and not ui.preview then
			local ok, err = pcall(build)
			if not ok then
				warn("[LuckyShop] early build failed: " .. tostring(err))
			end
		end
	end)
end

function LuckyShop.isOpen()
	return st.open == true
end

function LuckyShop.open(tab)
	if not ui.gui then
		return
	end
	local valid = false
	for _, s in ipairs(SECTIONS) do
		valid = valid or s.id == tab
	end
	tab = valid and tab or "pearls"
	local cls, u, vw, vh = metrics()
	if not ui.root or cls ~= st.cls or math.abs(u - st.u) > 1e-4 or math.abs(vw - st.vw) > 0.5 or math.abs(vh - st.vh) > 0.5 then
		build()
	end
	local was = st.open
	st.open = true
	W.show(ui.gui, true)
	refreshAll(true)
	jump(tab, true)
	Dock.refresh()
	if not was then
		pop(ui.roomScale, 0.72, 0.33)
		playSound("open")
		W.blur(true)
		W.select(ui.firstBtn)
		if st.queued then
			local q = st.queued
			st.queued = nil
			task.defer(q)
		end
	end
end

function LuckyShop.close()
	if not st.open then
		return
	end
	st.chargeGen += 1
	if st.popup == "charge" and st.chargeArg then
		-- closed during the build-up: the reveal is not lost, it plays on the next visit
		local arg = st.chargeArg
		st.queued = function()
			showPopup("charge", arg)
		end
		if arg.firstSecret then
			st.secretHold = os.clock() + 1e7
		end
	end
	st.chargeArg = nil
	closePopup()
	st.open = false
	if not st.queued then
		st.secretHold = nil
	end
	W.show(ui.gui, false)
	stopSound("charge")
	playSound("close")
	W.blur(false)
	W.select(nil)
	Dock.refresh()
end

-- toasts for things the server confirmed since the last snapshot (only while the shop is open)
function W.diff(before, after)
	local bt, at = before.trails, after.trails
	if type(bt) == "table" and type(at) == "table" and type(bt.owned) == "table" and type(at.owned) == "table" then
		for _, rec in ipairs(TRAILS) do
			if at.owned[rec.id] and not bt.owned[rec.id] then
				toast(rec.name .. " unlocked!")
			elseif at.equipped == rec.id and bt.equipped ~= rec.id then
				toast(rec.name .. " equipped!")
			end
		end
	end
	local bl, al = before.lucky, after.lucky
	if type(bl) == "table" and type(al) == "table" and bl.equippedMini ~= al.equippedMini then
		local i = type(al.equippedMini) == "string" and MINI_AT[al.equippedMini] or nil
		toast(i and (MINIS[i].name .. " equipped!") or "Buddy resting")
	end
end

function LuckyShop.setSnapshot(snap)
	if type(snap) ~= "table" then
		return
	end
	local before = st.snap
	st.snap = snap
	-- coins / rate: a digit string (CONTRACT7) or a number (a server not converted yet); milli 0..999
	local coins, milli = cashStr(snap.coins)
	st.coins = coins
	st.rate = (cashStr(snap.rate))
	st.milli = clamp(floor(num(snap.milli, milli)), 0, 999)
	st.coinsAt = os.clock()
	st.cashAt = 0 -- the header balance follows on the next frame
	if st.open then
		pcall(W.diff, before, snap)
		refreshAll(false)
		if ui.stationFn then
			pcall(ui.stationFn)
		end
	end
	Dock.refresh()
end

function LuckyShop.onOffer(key, offer)
	if type(key) ~= "string" then
		return
	end
	if type(offer) == "table" and offer.configured ~= false then
		st.offers[key] = { state = "ok", data = offer, at = os.clock() }
	else
		st.offers[key] = { state = "none", at = os.clock() }
	end
	if st.open then
		refreshAll(true)
		if st.popup == "checkout" and st.popupArg == key then
			W.reshow()
		end
	end
end

function LuckyShop.onResult(result)
	if type(result) == "table" and result.boosted == true then
		st.slamPending = false
		FX.slam()
		Dock.refresh()
	end
end

function LuckyShop.slamFX()
	FX.slam()
end

function LuckyShop.setLiftContext(visible)
	st.liftContext = visible == true
	Dock.refresh()
end

function LuckyShop.setReducedMotion(on)
	LuckyShop.reducedMotion = on == true
	W.syncToggles()
	if ui.root and st.open then
		stepAnim(0)
	end
end

function LuckyShop.setSound(on)
	LuckyShop.soundOn = on == true
	if not LuckyShop.soundOn then
		for name in pairs(ui.sounds) do
			stopSound(name)
		end
	end
	W.syncToggles()
end

----------------------------------------------------------------------------------------
-- Edit-mode look test (never used by the game): builds the same UI under `parent` from a given
-- snapshot. opts = { size = Vector2, tab, popup, popupArg, offers = { key = offer | false }, dock = bool,
-- shop = false (dock only), motion = bool }
----------------------------------------------------------------------------------------
function LuckyShop._destroy()
	for _, c in ipairs(ui.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	ui.conns = {}
	W.blur(false)
	for _, key in ipairs({ "gui", "dockGui" }) do
		if ui[key] then
			ui[key]:Destroy()
		end
		ui[key] = nil
	end
	for name, s in pairs(ui.sounds) do
		pcall(function()
			s:Destroy()
		end)
		ui.sounds[name] = nil
	end
	ui.root, ui.dock, ui.popup, ui.list, ui.curtain, ui.toast, ui.force = nil, nil, nil, nil, nil, nil, nil
	ui.preview = false
	table.clear(anim)
	table.clear(dyn)
	table.clear(secs)
	table.clear(navBtns)
	st.open, st.inited, st.popup, st.popupArg, st.offers, st.snap = false, false, nil, nil, {}, {}
	st.liftContext, st.slamPending, st.dockShown, st.secretHold, st.secretRevealed, st.queued = false, false, false, nil, false, nil
end

function LuckyShop._preview(parent, snap, opts)
	opts = opts or {}
	LuckyShop._destroy()
	ui.preview = true
	ui.force = { size = opts.size, fxAt = opts.fxAt }
	if type(opts.fire) == "function" then
		deps.fire = opts.fire
	end
	LuckyShop.reducedMotion = opts.motion ~= true
	local function layer(name, z)
		if parent:IsA("LayerCollector") then
			return new("Frame", { Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, Size = S(1, 1), ZIndex = z }, parent)
		end
		return new("ScreenGui", { Name = name, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 50 + z }, parent)
	end
	ui.dockGui = layer("LuckyShopDock", 1)
	ui.gui = layer("LuckyShop", 2)
	W.show(ui.gui, false)
	if type(snap) == "table" then
		LuckyShop.setSnapshot(snap)
	end
	if type(opts.offers) == "table" then
		for key, offer in pairs(opts.offers) do
			st.offers[key] = (type(offer) == "table") and { state = "ok", data = offer, at = os.clock() } or { state = (offer == "wait") and "wait" or "none", at = os.clock() }
		end
	end
	st.liftContext = opts.dock == true
	Dock.build()
	if opts.shop ~= false then
		LuckyShop.open(opts.tab)
		if opts.popup then
			showPopup(opts.popup, opts.popupArg)
		end
	end
	Dock.refresh()
	LuckyShop._step(0)
	return ui.gui
end

function LuckyShop._step(dt)
	Dock.step(dt or 1 / 30)
	if ui.root then
		stepAnim(dt or 1 / 30)
		W.cashTick(true)
	end
end

return LuckyShop
