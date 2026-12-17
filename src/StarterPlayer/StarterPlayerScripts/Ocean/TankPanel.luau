--!nonstrict
-- LIFT THE OCEAN! / TankPanel (client). "My Aquarium": the tank screen, in the Bait Shop's visual
-- family (gold scalloped header, candy cards, glossy plates, gold-headed confirm dialogs).
-- Every tank slot is a card: the creature's picture (ReplicatedStorage.Ocean.AssetIds, "creature/<id>"),
-- name, tier colour, size / mutation badges, income per second, a pin toggle and a SELL plate with the
-- server's payout. Free slots are empty cards, the extra slots of the "+3 Tank Slots" pass are locked
-- cards. While a catch waits for a decision (snapshot.pending) a strip at the top shows it and every
-- card offers DOCK HERE (empty) or REPLACE (occupied).
--
-- This module never decides anything. Every number on screen comes from the server snapshot
-- (slots[i].rate / sell / uid / pinned, snapshot.rate, snapshot.coins, snapshot.pending). The only
-- arithmetic is the display line "income becomes" (the tank total minus / plus creature rates, exact
-- digit strings; hidden when the total cannot be explained by the slot rates). Requests:
--   Tank ("sell", { slot = n, uid = uid })       through opts.fire("Tank", ...) when given, else the
--                                                `Tank` RemoteEvent found through opts.remotes
--   opts.decide("Dock" | "Replace", slot)        the caller sends the Decision
--   opts.pin(slot, bool)                         the caller sends the Pin
--   (phase 22) the FEATURE toggle (a star, top-left of a card): Showcase ("feature", uid | nil)
--   through ReplicatedStorage.Ocean.Net.Showcase (found through opts.remotes, else the folder, else
--   opts.fire("Showcase", ...)); the featured animal swims closest to the glass. The look follows
--   snapshot.slots[i].featured / snapshot.featured; Notice "Featured" confirms, Denied
--   (action "feature") says why not.
-- Buttons wait for the server: Notice "Sold" / "Docked" / "Swapped" / "Denied", or the next snapshot
-- that shows the change; after 8 s without an answer a small message says so and the buttons return.
--
-- API (CONTRACT10, section E)
--   TankPanel.init({ remotes, fire, money, sfx, reducedMotion, pin, decide })
--       optional extras: cashNow = function() -> digit string (a balance settled by the caller for the
--       header), stayOpen = true (do not close by itself after a confirmed Dock / Replace)
--   TankPanel.open(mode?)        mode = nil | "replace"
--   TankPanel.close()   TankPanel.isOpen()
--   TankPanel.setSnapshot(snapshot)
--   TankPanel.notice(kind, data) "Sold" | "Docked" | "Swapped" | "Released" | "Denied" (others ignored)
--   TankPanel.setReducedMotion(bool)   TankPanel.setSound(bool)
--   TankPanel._preview(parent, snapshot, opts)  TankPanel._step(dt)  TankPanel._tap(name)
--   TankPanel._state()  TankPanel._destroy()      Edit-mode look test only (never used by the game)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

----------------------------------------------------------------------------------------
-- ASSETS: shared with the Bait Shop / Lucky Shop (assets/manifest_lucky.json)
----------------------------------------------------------------------------------------
local ASSET = { cash = 118885341939877, scales = 115741918297112, rays = 80687403021171, bits = 131001279138815, studs = 78054431653619 }
local SOUND = { open = 138505444069083, click = 89600128628705, close = 81077286184247, buy = 92145154841068, equip = 123738514119890 }
-- cells of the fx/bits sheet (512 x 512): { x, y, w, h }
local BITS = { star = { 0, 0, 128, 128 }, bubble = { 128, 0, 128, 128 }, glow = { 256, 0, 128, 128 }, arrow = { 384, 0, 128, 128 } }

-- A specimen's evolution is independent of its rolled rarity and mutation.
local EVOLUTION = {
	{ "Shiny", "75ffe1" }, { "Radiant", "ffc94a" },
	{ "Ascended", "cf8aff" }, { "Divine", "ff8d9a" },
}
local TIER_NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local TINT_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }
-- candy card fills by tier (top, middle, bottom)
local TIER_BG = {
	"d9f4ff 8fc6ea@.5 4f7fc0", "c9ff8e 5fdc5c@.5 149a62", "a8f6ff 3fc4f2@.5 1b6fd8",
	"f0baff b06cf2@.5 6a2fcc", "fff39a ffc435@.5 f08412", "ffc0e2 ff6fb4@.5 c82a86",
}
local EMPTY_BG = "35579a 22407d@.5 172b5c"
local LOCKED_BG = "3c4263 272c49@.5 191c33"
-- size / mutation badges (the HUD's words and colours)
local SIZE_TAG = { Large = { "LARGE", "c8f4ff" }, Giant = { "GIANT", "ffb431" }, Colossal = { "COLOSSAL", "ff5d6c" } }
local MUT_TAG = { Gilded = { "GILDED", "ffd24a" }, Prismatic = { "PRISMATIC", "ffffff" }, Celestial = { "CELESTIAL", "b9f3ff" } }
local RAINBOW = "ff6aa8 ffb35c@.22 fff06a@.42 8dfb7a@.6 5fd8ff@.78 c58bff"
local DENIED_TEXT = {
	SlotPinned = "That creature is pinned. Unpin it first.", Pinned = "That creature is pinned. Unpin it first.",
	Busy = "Finish this lift first", NoPending = "That catch is already settled", BadChoice = "That did not go through",
	BadArguments = "That did not go through", BadSlot = "That slot is not available", BadIndex = "That slot is not available",
	SlotEmpty = "That slot is empty", Empty = "That slot is empty", EmptySlot = "That slot is empty",
	SlotTaken = "That slot is taken", SlotOccupied = "That slot is taken", Occupied = "That slot is taken", SlotFull = "That slot is taken",
	WrongCreature = "Your tank changed. Look again.", WrongUid = "Your tank changed. Look again.", UidMismatch = "Your tank changed. Look again.",
	Stale = "Your tank changed. Look again.", Changed = "Your tank changed. Look again.", NotFound = "Your tank changed. Look again.",
	TooEarly = "One moment, then try again", SaveFailed = "Could not save. Nothing changed.", LoadFailed = "Your save is still loading",
	LockLost = "Your save is busy. Nothing changed.", Unavailable = "Not available right now", Gone = "Not available any more",
	DuplicateSpecimen = "That creature is already in your tank", UnknownSpecies = "That did not go through",
}
local TIMEOUT = 8 -- seconds a request waits for the server

----------------------------------------------------------------------------------------
-- colours, fonts, small helpers (the Bait Shop's visual language)
----------------------------------------------------------------------------------------
local function H(s)
	return Color3.fromHex(s)
end
local WHITE = Color3.new(1, 1, 1)
local INK = H("08081a")
local TINT = {}
for i, h in ipairs(TINT_HEX) do
	TINT[i] = H(h)
end
local BG = {
	gum = "fffdb1@.01 ffe143@.38 ffb608@.62 ff8b00", fresh = "ccff62 79fa0b@.45 52e106@.5 30c414",
	blue = "71fcff 29bcfe@.48 2294ff@.52 1156e9", hot = "ff9292 ff4357@.45 ee1333@.6 da0010",
	slate = "8a93b6 5a6288@.5 3a4060", head = "ff9500 ffcf2d@.29 fff38b@.65 ffac0b",
	teal = "8dfff0 22d6c0@.5 0b9a9c", deep = "3f8cf0 2456c4@.5 162f86",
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
local BACK, QUAD = Enum.EasingStyle.Back, Enum.EasingStyle.Quad
local OUT = Enum.EasingDirection.Out
local clamp, floor, sin, cos, PI = math.clamp, math.floor, math.sin, math.cos, math.pi

local TankPanel = {}
TankPanel.reducedMotion = false
TankPanel.soundOn = true

local opt = { remotes = nil, fire = nil, money = nil, sfx = nil, pin = nil, decide = nil, cashNow = nil, stayOpen = false }
local ui = { gui = nil, root = nil, conns = {}, sounds = {}, taps = {}, popNames = {}, inPop = false, preview = false, force = nil, shadowOf = setmetatable({}, { __mode = "k" }) }
local st = {
	snap = {}, has = false, open = false, mode = nil, cls = "wide", u = 1, vw = 1600, vh = 1010,
	req = nil, -- { kind = "sell" | "dock" | "replace", slot, uid, catchId, at, name, sell, tier }: one request in flight
	confirm = nil, -- { kind = "sell" | "replace", slot, uid, catchId, msg }: the open confirm dialog
	pinWait = {}, -- slot -> os.clock() of a pin request that the snapshot has not answered yet
	featWait = nil, -- (phase 22) { slot, uid, at }: a feature request the server has not answered yet
	clock = 0, toastGen = 0, closeGen = 0, structure = "", openedAt = -10, inited = false, cashText = "", cashAt = 0,
	roll = nil, coinsBefore = nil, snapAt = 0, lastFx = 0,
}
local anim = {} -- animated things { kind, obj, ... }
local dyn = {} -- board updaters, run on every refresh
local cards = {} -- slot index -> card record
local K = {} -- layout constants of the current class
local U, V, Pop, FX, Net, D = {}, {}, {}, {}, {}, {}

local function num(v, default)
	if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then
		return v
	end
	return default
end

local function still()
	return TankPanel.reducedMotion == true
end

----------------------------------------------------------------------------------------
-- cash: canonical digit strings, exact (display only; the server owns every amount)
----------------------------------------------------------------------------------------
-- a digit string from a digit string or a whole number of an older server, else nil
local function digits(v)
	if type(v) == "string" then
		if #v > 0 and #v <= 400 and not string.find(v, "%D") then
			return (string.gsub(v, "^0+(%d)", "%1"))
		end
		return nil
	elseif type(v) == "number" and v == v and v >= 0 and v < 1e300 then
		return string.format("%.0f", floor(v))
	end
	return nil
end

function D.cmp(a, b)
	if #a ~= #b then
		return #a < #b and -1 or 1
	end
	if a == b then
		return 0
	end
	return a < b and -1 or 1
end

function D.add(a, b)
	local out, carry = {}, 0
	local i, j = #a, #b
	while i >= 1 or j >= 1 or carry > 0 do
		local x = (i >= 1 and string.byte(a, i) - 48 or 0) + (j >= 1 and string.byte(b, j) - 48 or 0) + carry
		carry = x >= 10 and 1 or 0
		out[#out + 1] = string.char(48 + x % 10)
		i -= 1
		j -= 1
	end
	return digits(string.reverse(table.concat(out))) or "0"
end

-- a - b for a >= b
function D.sub(a, b)
	local out, borrow = {}, 0
	local j = #b
	for i = #a, 1, -1 do
		local x = string.byte(a, i) - 48 - borrow - (j >= 1 and string.byte(b, j) - 48 or 0)
		borrow = x < 0 and 1 or 0
		out[#out + 1] = string.char(48 + (x + 10) % 10)
		j -= 1
	end
	return digits(string.reverse(table.concat(out))) or "0"
end

-- cash text through the caller's formatter. Without one: the shared Cash.short, else the plain digits.
local cashModule, cashLooked = nil, false
local function cashLib()
	if not cashLooked then
		cashLooked = true
		pcall(function()
			local ocean = ReplicatedStorage:FindFirstChild("Ocean")
			local m = ocean and ocean:FindFirstChild("Cash")
			if m then
				local mod = require(m)
				if type(mod) == "table" and type(mod.short) == "function" then
					cashModule = mod
				end
			end
		end)
	end
	return cashModule
end

local function money(s)
	if s == nil then
		return "-"
	end
	local fn = opt.money
	if type(fn) == "function" then
		local ok, text = pcall(fn, s)
		if ok and type(text) == "string" and text ~= "" then
			return text
		end
	end
	local lib = cashLib()
	if lib then
		local ok, text = pcall(lib.short, tostring(s))
		if ok and type(text) == "string" then
			return text
		end
	end
	return "$" .. tostring(s)
end

local function perSec(s)
	return s and ("+" .. money(s) .. "/s") or "-"
end

-- shared tables of the game, looked up lazily and optional: AssetIds (pictures), Catalog (the name of
-- a row that carries none; its legacy tier ONLY for a snapshot row of before phase 17 that carries no
-- rarity at all), Config (how many slots the pass adds)
local shared = { ids = nil, idsLooked = false, byId = nil, catLooked = false, extra = nil, passName = nil, cfgLooked = false }
local function oceanModule(name)
	local out = nil
	pcall(function()
		local ocean = ReplicatedStorage:FindFirstChild("Ocean")
		local m = ocean and ocean:FindFirstChild(name)
		if m then
			local mod = require(m)
			if type(mod) == "table" then
				out = mod
			end
		end
	end)
	return out
end

local function imageOf(key)
	if not shared.idsLooked then
		shared.idsLooked = true
		local mod = oceanModule("AssetIds")
		if mod and type(mod.images) == "table" then
			shared.ids = mod.images
		end
	end
	local v = shared.ids and key and shared.ids[key]
	return type(v) == "string" and v or ""
end

-- (phase 20) a 3D portrait for the expansion's 36 (no uploaded picture exists for them)
local SV = nil
pcall(function()
	SV = require(script.Parent:WaitForChild("SpeciesView", 5))
end)
local function portrait(pic, id)
	return SV ~= nil and SV.portrait(pic, id) == true
end

local function species(id)
	if not shared.catLooked then
		shared.catLooked = true
		local mod = oceanModule("Catalog")
		if mod and type(mod.creatures) == "table" then
			shared.byId = {}
			for _, rec in ipairs(mod.creatures) do
				if type(rec) == "table" and rec.id ~= nil then
					shared.byId[rec.id] = rec
				end
			end
			for _, rec in ipairs(type(mod.expansion) == "table" and mod.expansion or {}) do -- (phase 20) the 36
				if type(rec) == "table" and rec.id ~= nil then
					shared.byId[rec.id] = rec
				end
			end
		end
	end
	return shared.byId and id ~= nil and shared.byId[id] or nil
end

local function passInfo()
	if not shared.cfgLooked then
		shared.cfgLooked = true
		local mod = oceanModule("Config")
		local m = mod and type(mod.tuning) == "table" and mod.tuning.monetization
		if type(m) == "table" then
			shared.extra = num(m.extraSlots, nil)
			local sp = type(m.passes) == "table" and m.passes.space
			shared.passName = type(sp) == "table" and type(sp.name) == "string" and sp.name or nil
		end
	end
	return clamp(floor(shared.extra or 3), 0, 12), shared.passName or "+3 Tank Slots"
end

----------------------------------------------------------------------------------------
-- snapshot readers
----------------------------------------------------------------------------------------
-- the slot rows and the capacity
local function slotData()
	local snap = st.snap
	local slots = type(snap.slots) == "table" and snap.slots or {}
	local cap = num(snap.capacity, nil)
	if cap == nil then
		cap = 0
		for k in pairs(slots) do
			if type(k) == "number" and k > cap then
				cap = k
			end
		end
		if cap < 1 then
			cap = 8
		end
	end
	return slots, clamp(floor(cap), 1, 48)
end

local function words(id)
	local s = string.gsub(string.gsub(tostring(id or "?"), "^%d+%-", ""), "[-_]", " ")
	return s
end

-- (phase 17) The rarity of a card is the COPY's: the row's own `tier` (1..6), else its `tierName`.
-- Only a row without either (a server of before phase 17) is labelled with the species' legacy tier.
local TIER_AT = {}
for i, n in ipairs(TIER_NAMES) do
	TIER_AT[n] = i
end
local function tierOf(v, name, rec)
	local t = num(v, nil)
	if t == nil and type(name) == "string" then
		t = TIER_AT[name]
	end
	if t == nil then
		t = rec and num(rec.tier, 1) or 1
	end
	return clamp(floor(t + 0.5), 1, #TIER_NAMES)
end

-- one occupied slot, normalised; nil = empty (or no such slot)
local function rowInfo(i)
	local slots = slotData()
	local s = slots[i]
	if type(s) ~= "table" then
		return nil
	end
	local rec = species(s.speciesId)
	local tier = tierOf(s.tier, s.tierName, rec)
	local evolution = EVOLUTION[s.evolution] and s.evolution or 0
	return {
		evolution = evolution,
		slot = i, uid = s.uid, speciesId = s.speciesId, name = tostring(s.name or (rec and rec.name) or words(s.speciesId)),
		tier = tier, tierName = TIER_NAMES[tier], size = SIZE_TAG[s.size] and s.size or nil, mutation = MUT_TAG[s.mutation] and s.mutation or nil,
		rate = digits(s.rate), sell = digits(s.sell), pinned = s.pinned == true,
		-- (phase 22) the featured animal: the row says so, or the snapshot's featured uid
		featured = s.featured == true or (s.uid ~= nil and st.snap.featured ~= nil and st.snap.featured == s.uid),
	}
end

-- the catch that waits for a decision; nil = none
local function pendingInfo()
	local p = st.snap.pending
	if type(p) ~= "table" or p.catchId == nil then
		return nil
	end
	local rec = species(p.speciesId)
	local tier = tierOf(p.tier, p.tierName, rec)
	local left = num(p.carryLeft, nil)
	if left == nil and num(p.carryUntil, nil) and num(st.snap.serverTime, nil) then
		left = p.carryUntil - st.snap.serverTime
	end
	if left ~= nil and (left < 0 or left > 86400) then
		left = nil
	end
	return {
		catchId = p.catchId, speciesId = p.speciesId, name = tostring(p.name or (rec and rec.name) or words(p.speciesId)),
		tier = tier, tierName = TIER_NAMES[tier], size = SIZE_TAG[p.size] and p.size or nil, mutation = MUT_TAG[p.mutation] and p.mutation or nil,
		rate = digits(p.rate), carrying = p.carrying == true, left = left,
	}
end

-- occupied slots, first free slot (nil = full), is every occupied slot pinned
local function tankState()
	local slots, cap = slotData()
	local filled, free, unpinned = 0, nil, 0
	for i = 1, cap do
		local s = slots[i]
		if type(s) == "table" then
			filled += 1
			if s.pinned ~= true then
				unpinned += 1
			end
		elseif free == nil then
			free = i
		end
	end
	return filled, free, filled > 0 and unpinned == 0, cap
end

-- locked extra slots: the pass is not owned (only when the snapshot says so)
local function lockedCount()
	local p = st.snap.passes
	if type(p) ~= "table" or p.space == true then
		return 0
	end
	return (passInfo())
end

-- DISPLAY ONLY: the tank total after taking `removeRate` out and putting `addRate` in (digit strings
-- or nil). The total is the sum of the slot rates, doubled by the 2x cash pass: when the snapshot's
-- total is neither, nothing is claimed (nil).  -> after, before
local function incomeAfter(removeRate, addRate)
	local total = digits(st.snap.rate)
	if not total then
		return nil
	end
	local slots, cap = slotData()
	local sum = "0"
	for i = 1, cap do
		local s = slots[i]
		if type(s) == "table" then
			local r = digits(s.rate)
			if not r then
				return nil
			end
			sum = D.add(sum, r)
		end
	end
	local double
	if D.cmp(total, sum) == 0 then
		double = false
	elseif D.cmp(total, D.add(sum, sum)) == 0 then
		double = true
	else
		return nil
	end
	local out = total
	if removeRate then
		local x = double and D.add(removeRate, removeRate) or removeRate
		if D.cmp(out, x) < 0 then
			return nil
		end
		out = D.sub(out, x)
	end
	if addRate then
		out = D.add(out, double and D.add(addRate, addRate) or addRate)
	end
	return out, total
end

-- the balance for the header: the caller's settled balance, else the snapshot's settled forward with
-- the shared Cash.settle (display only), else the snapshot's
local function cashNow()
	local fn = opt.cashNow
	if type(fn) == "function" then
		local ok, s = pcall(fn)
		if ok and digits(s) then
			return digits(s)
		end
	end
	local coins = digits(st.snap.coins)
	if not coins then
		return nil
	end
	local rate = digits(st.snap.rate)
	local lib = cashLib()
	if rate and lib and type(lib.settle) == "function" and not ui.preview then
		local ms = math.max(0, (os.clock() - st.snapAt) * 1000)
		local ok, wallet = pcall(lib.settle, coins, rate, ms, clamp(floor(num(st.snap.milli, 0)), 0, 999))
		if ok and digits(wallet) then
			return digits(wallet)
		end
	end
	return coins
end

local function col(hex, s)
	return '<font color="#' .. hex .. '">' .. s .. "</font>"
end

-- "Epic  •  GIANT  •  GILDED  •  +$9/s" (rich)
local function kindLine(info, withRate)
	local parts = { col(TINT_HEX[info.tier], info.tierName) }
	local rank = EVOLUTION[info.evolution]
	if rank then
		parts[#parts + 1] = col(rank[2], rank[1] .. " ×" .. (2 ^ info.evolution))
	end
	local sz, mt = SIZE_TAG[info.size or ""], MUT_TAG[info.mutation or ""]
	if sz then
		parts[#parts + 1] = col(sz[2], sz[1])
	end
	if mt then
		parts[#parts + 1] = col(mt[2], mt[1])
	end
	if withRate and info.rate then
		parts[#parts + 1] = col("83ff42", perSec(info.rate))
	end
	return table.concat(parts, "  •  ")
end

----------------------------------------------------------------------------------------
-- instance helpers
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

-- box outline drawn inside the box, or with onText a text outline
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
local GLINT = nseq({ 0, 1, 0.38, 1, 0.5, 0.45, 0.62, 1, 1, 1 })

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

local function plain(text)
	return (string.gsub(string.gsub(tostring(text or ""), "<font[^>]*>", ""), "</font>", ""))
end

-- display text. o = { t, s, c, x, y, w, h | pos, size, anchor, ax, ay, st (0 = none), sh (hard drop
-- shadow), wrap, rich, fit (false = fixed size), z, name, font, ink }. Shrinks to its box by default.
local function txt(parent, o)
	local size = o.s or 30
	local props = {
		Name = o.name or "T", BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = o.font or FONT, Text = o.t or "",
		TextSize = size, TextColor3 = o.c or WHITE, ZIndex = o.z or 3,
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
		-- the twin underneath is the hard drop shadow; the visible label rides on it
		local faceColor = props.TextColor3
		props.TextColor3 = o.ink or INK
		props.Name = (o.name or "T") .. "Shadow"
		local shadow = make(props, parent)
		if o.rich then
			shadow.Text = plain(o.t)
			shadow.RichText = false
		end
		props.TextColor3 = faceColor
		props.Name = "Face"
		props.Position = O(0, -math.max(1.5, size * 0.087))
		props.Size = S(1, 1)
		props.AnchorPoint = V0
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
			s.Text = l.RichText and plain(text) or text
		end
	end
end

-- the outer instance of a txt() label (its shadow twin when it has one)
local function outerOf(l)
	return ui.shadowOf[l] or l
end

local function rbx(id)
	if type(id) == "string" then
		return id
	end
	return id and ("rbxassetid://" .. id) or ""
end

local function img(parent, id, x, y, w, h, props)
	local i = new("ImageLabel", {
		Name = "Img", BackgroundTransparency = 1, BorderSizePixel = 0, ScaleType = Enum.ScaleType.Fit, ZIndex = 2,
		Position = O(x or 0, y or 0), Size = (w and O(w, h)) or S(1, 1), Image = rbx(id),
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
	local i = img(parent, ASSET.bits, x, y, w, h, props)
	i.Name = name
	i.ImageRectOffset = Vector2.new(r[1], r[2])
	i.ImageRectSize = Vector2.new(r[3], r[4])
	return i
end

-- the stud texture of the mockup, tiled
local function dots(parent, inset, radius, tile, alpha)
	local d = img(parent, ASSET.studs, inset, inset, nil, nil, { Name = "Dots", Size = P(1, -2 * inset, 1, -2 * inset), ScaleType = Enum.ScaleType.Tile, TileSize = O(tile or 28, tile or 28), ZIndex = 1, ImageTransparency = alpha or 0 })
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

-- hover 1.038, press 0.952 on a UIScale, with a springy release
local function pressable(btn, sc, hover, down)
	local function to(v, t, style)
		if still() then
			sc.Scale = 1
		else
			tween(sc, t, { Scale = v }, style)
		end
	end
	btn.MouseButton1Down:Connect(function()
		to(down or 0.952, 0.07)
	end)
	btn.MouseButton1Up:Connect(function()
		to(1, 0.22, BACK)
	end)
	btn.MouseLeave:Connect(function()
		to(1, 0.14)
	end)
	btn.MouseEnter:Connect(function()
		if not UIS.TouchEnabled or UIS.MouseEnabled then
			to(hover or 1.038, 0.13)
		end
	end)
	btn.SelectionGained:Connect(function()
		to(hover or 1.038, 0.13)
	end)
	btn.SelectionLost:Connect(function()
		to(1, 0.14)
	end)
end

-- The glossy button / plate: rounded box, dark border, gradient, top highlight, bottom shade, faint
-- inner ring, hard drop shadow, stud dots and a diagonal shine.
-- o = { x, y, w, h, r, b, bg, rot, ink, hi, hiA, lo, loA, loC, ring, ringA, drop, dropA, btn, shine, dots,
--       z, name, press }  ->  { f = holder, body, sc, grad, line, w, h }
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

-- action plate: a word ("REPLACE"), or [prefix] + cash icon + amount ("SELL $240").
--   U.setPlate(f, bg, word)   U.setPlate(f, bg, nil, amountText, prefix)
local function plate(parent, o, size)
	o.bg = o.bg or BG.gum
	o.btn = true
	local f = face(parent, o)
	f.size = size or 34
	local icon = math.min(f.h * 0.74, f.size * 1.3)
	f.iconW = icon
	f.row = fr(f.body, 0, 0, nil, nil, { Name = "Row", Size = P(1, 0, 1, -4), ZIndex = 4 })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, f.size * 0.16), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, f.row)
	f.pre = txt(f.row, { name = "Pre", s = f.size, w = 10, h = f.h - 6, fit = false, sh = true })
	local preOuter = outerOf(f.pre)
	preOuter.AutomaticSize = Enum.AutomaticSize.X
	preOuter.Size = O(0, f.h - 6)
	preOuter.LayoutOrder = 1
	f.preOuter = preOuter
	f.icon = img(f.row, ASSET.cash, 0, 0, icon, icon, { LayoutOrder = 2, ZIndex = 4 })
	f.text = txt(f.row, { name = "Num", s = f.size, w = 10, h = f.h - 6, fit = false, sh = true })
	local outer = outerOf(f.text)
	outer.AutomaticSize = Enum.AutomaticSize.X
	outer.Size = O(0, f.h - 6)
	outer.LayoutOrder = 3
	f.word = txt(f.body, { name = "Word", s = math.min(f.size, 32), x = 8, y = 0, w = f.w - 16, h = f.h - 4, sh = true, z = 4 })
	outerOf(f.word).Visible = false
	return f
end

function U.setPlate(f, bg, word, amount, prefix)
	local key = tostring(bg) .. "|" .. tostring(word) .. "|" .. tostring(amount) .. "|" .. tostring(prefix)
	if f.key == key then
		return
	end
	f.key = key
	local priced = amount ~= nil
	f.row.Visible = priced
	outerOf(f.word).Visible = not priced
	f.grad.Color = cseq(bg)
	if priced then
		setT(f.text, tostring(amount))
		f.preOuter.Visible = prefix ~= nil
		if prefix then
			setT(f.pre, prefix)
		end
		-- a long amount gets smaller type, so the row stays inside a narrow plate
		local chars = #tostring(amount) + (prefix and (#prefix + 1) or 0)
		local size = math.max(8, math.min(f.size, floor((f.w - 24 - f.iconW - f.size * 0.32) / (math.max(1, chars) * 0.62))))
		for _, l in ipairs({ f.text, outerOf(f.text), f.pre, outerOf(f.pre) }) do
			l.TextSize = size
		end
	else
		setT(f.word, tostring(word))
		f.word.TextColor3 = bg == BG.slate and H("d5daf0") or WHITE
	end
end

-- a padlock drawn from boxes (locked slots, pinned creatures)
function U.lock(parent, cx, cy, d, z)
	local f = fr(parent, cx, cy, d, d, { Name = "Lock", AnchorPoint = VC, ZIndex = z or 6 })
	local ringInk = fr(f, d * 0.24 - 3, d * 0.02 - 3, d * 0.52 + 6, d * 0.62 + 6, { Name = "ShackleInk", ZIndex = 0 })
	corner(ringInk, d * 0.26 + 3)
	stroke(ringInk, d * 0.13 + 6, INK)
	local ring = fr(f, d * 0.24, d * 0.02, d * 0.52, d * 0.62, { Name = "Shackle" })
	corner(ring, d * 0.26)
	stroke(ring, d * 0.13, H("e9f1ff"))
	local body = box(f, d * 0.1, d * 0.42, d * 0.8, d * 0.56, WHITE, d * 0.13, 0, { Name = "Body", ZIndex = 2 })
	grad(body, 90, "ffe66a ffb21c@.55 f08a05")
	stroke(body, math.max(3, d * 0.055), INK)
	local hole = box(body, d * 0.4, d * 0.2, d * 0.14, d * 0.14, INK, nil, 0, { AnchorPoint = VC, ZIndex = 3 })
	corner(hole)
	box(body, d * 0.4, d * 0.31, d * 0.06, d * 0.16, INK, 2, 0, { AnchorPoint = VC, ZIndex = 3 })
	return f
end

-- a dark pill with a ring and a short text
function U.pill(parent, x, y, w, h, text, size, o)
	o = o or {}
	local f = box(parent, x, y, w, h, o.color and H(o.color) or H("0f1942"), o.r or h / 2, o.alpha or 0.04, { Name = o.name or "Pill", ZIndex = o.z or 6 })
	local g = nil
	if o.bg then
		f.BackgroundColor3 = WHITE
		g = grad(f, 90, o.bg)
	end
	local line = stroke(f, o.b or 3, o.ring and H(o.ring) or H("ffeb83"))
	local l = txt(f, { t = text, s = size, c = o.c, x = 8, y = 0, w = w - 16, h = h - 2, z = (o.z or 6) + 1, st = o.st, rich = o.rich })
	return f, l, line, g
end

----------------------------------------------------------------------------------------
-- sound (the shops' cues: open, click, close, buy, equip; anything else through the game's Sfx), toast
----------------------------------------------------------------------------------------
function U.sound(name)
	if not TankPanel.soundOn or ui.preview then
		return
	end
	local sfx = opt.sfx
	if type(sfx) == "table" and sfx.enabled == false then
		return -- the game's own sound switch is off
	end
	local id = SOUND[name]
	if not id then
		if type(sfx) == "table" and type(sfx.play) == "function" then
			pcall(sfx.play, name)
		end
		return
	end
	pcall(function()
		local s = ui.sounds[name]
		if not s or s.Parent == nil then
			s = new("Sound", { Name = "TankPanel_" .. name, SoundId = "rbxassetid://" .. id, Volume = name == "click" and 0.28 or 0.45 }, SoundService)
			ui.sounds[name] = s
		end
		s.TimePosition = 0
		s:Play()
	end)
end

function U.toast(text)
	st.lastToast = text
	if not (st.open and ui.toast and ui.toast.Parent) then
		return
	end
	st.toastGen += 1
	local gen = st.toastGen
	ui.toastLabel.Text = text
	ui.toast.Size = O(math.min(st.vw * 0.94, #text * 17 + 70), K.tall and 76 or 66)
	ui.toast.Visible = true
	pop(ui.toastScale, 0.8, 0.22)
	task.delay(ui.preview and 600 or 2.6, function()
		if st.toastGen == gen and ui.toast and ui.toast.Parent then
			ui.toast.Visible = false
		end
	end)
end

-- a tap: click sound, guarded call. `name` registers the action for the Edit-mode look test.
function U.onTap(btn, fn, name, quiet)
	local function run()
		local ok, err = pcall(fn)
		if not ok then
			warn("[TankPanel] " .. tostring(err))
		end
	end
	if name then
		ui.taps[name] = run
		if ui.inPop then
			ui.popNames[name] = true -- a dialog's button: forgotten with the dialog
		end
	end
	btn.Activated:Connect(function()
		if not quiet then
			U.sound("click")
		end
		run()
	end)
end

function U.pad()
	local ok, t = pcall(function()
		return UIS:GetLastInputType()
	end)
	return ok and t ~= nil and string.find(t.Name, "Gamepad") ~= nil
end

-- gamepad focus (only while a gamepad is the active input, so mouse and touch never see the box)
function U.select(obj)
	if ui.preview then
		return
	end
	pcall(function()
		if obj and obj.Parent and U.pad() then
			GuiService.SelectedObject = obj
		elseif obj == nil then
			local cur = GuiService.SelectedObject
			if cur and ui.gui and cur:IsDescendantOf(ui.gui) then
				GuiService.SelectedObject = nil
			end
		end
	end)
end

----------------------------------------------------------------------------------------
-- animated decoration: one loop moves everything (30 Hz); reduced motion freezes it. Nothing in the
-- scrolling grid is ever rotated (a rotated element escapes the clipping of its ScrollingFrame).
----------------------------------------------------------------------------------------
local function animate(rec)
	anim[#anim + 1] = rec
	return rec
end

-- gentle bob: y in +-amp (fraction of the height)
function U.float(obj, period, amp, lag)
	animate({ kind = "float", obj = obj, period = period, amp = amp * obj.Size.Y.Offset, lag = lag or 0, base = obj.Position })
end

-- twinkling four-point stars at fixed spots: list = { { x, y, size }, ... } in the parent's units
function U.twinkles(parent, list, z, seed)
	local tints = { WHITE, H("fffaa1"), H("98fbff") }
	local out = {}
	for i, s in ipairs(list) do
		local star = bit(parent, "star", s[1], s[2], s[3], s[3], { AnchorPoint = VC, ImageColor3 = tints[(i + (seed or 0)) % 3 + 1], ZIndex = z or 3 })
		animate({ kind = "twink", obj = star, base = s[3], life = 0.9 + ((i + (seed or 0)) * 0.47) % 1.3, when = (i + (seed or 0)) * 0.61 })
		out[i] = star
	end
	return out
end

-- a soft diagonal glint that crosses a plate now and then
function U.glint(body, inset, radius, period, when)
	local g = box(body, inset, inset, nil, nil, WHITE, radius, 0, { Name = "Glint", Size = P(1, -2 * inset, 1, -2 * inset), ZIndex = 3 })
	local gr = new("UIGradient", { Rotation = 24, Transparency = GLINT, Offset = Vector2.new(-1.2, 0) }, g)
	animate({ kind = "sweep", obj = gr, period = period or 5.2, when = when or 0 })
	return g
end

local function stepAnim(dt)
	st.clock += dt
	local t = st.clock
	local frozen = still()
	for i = #anim, 1, -1 do
		local a = anim[i]
		local o = a.obj
		if o.Parent == nil then
			table.remove(anim, i)
		else
			local kind = a.kind
			if kind == "float" then
				local k = frozen and 0 or sin((t + a.lag) / a.period * 2 * PI)
				local b = a.base
				o.Position = UDim2.new(b.X.Scale, b.X.Offset, b.Y.Scale, b.Y.Offset + a.amp * k)
			elseif kind == "twink" then
				if frozen then
					o.ImageTransparency = 0.25
					o.Size = O(a.base * 0.8, a.base * 0.8)
				else
					local k = 0.5 - 0.5 * cos((t + a.when) / a.life * PI)
					o.ImageTransparency = 1 - (0.2 + 0.8 * k)
					local sz = a.base * (0.5 + 0.6 * k)
					o.Size = O(sz, sz)
				end
			elseif kind == "sweep" then
				local k = frozen and -1 or (((t + (a.when or 0)) / a.period) % 1)
				local p = (k < 0.6) and -1.2 or (-1.2 + 2.4 * math.min(1, (k - 0.6) / 0.3))
				o.Offset = Vector2.new(p, 0)
			elseif kind == "fn" then
				if a.fn(t, frozen, dt) == true then
					table.remove(anim, i) -- finished
				end
			end
		end
	end
end

----------------------------------------------------------------------------------------
-- layout classes, in design units `u` (the Bait Shop's)
--   wide  (desktop, tablet landscape)    u = min(W / 1600, H / 1010)   four cards a row
--   short (phone landscape, H <= 560)    u = H / 760; the board takes the width there is (two to four
--                                        cards a row), the income sits in the header when it fits
--   tall  (portrait, W / H < 1.19)       u = min(W / 700, H / 1100)    two cards a row
-- The grid scrolls. K.btnH is the smallest touch target: 72 / 88 / 82 units and never less than 44 px
-- on the real screen (a small screen gets taller buttons, headers and cards).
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
	if w / h < 1.19 then
		cls, u = "tall", math.min(w / 700, h / 1100)
	elseif h <= 560 then
		cls, u = "short", h / 760
	else
		cls, u = "wide", math.min(w / 1600, h / 1010)
	end
	return cls, u, w / u, h / u
end

local function setSizes()
	local tall, short = st.cls == "tall", st.cls == "short"
	K.tall, K.short = tall, short
	K.W = tall and 660 or (short and math.min(1480, st.vw - 80) or 1320)
	K.btnH = math.max(tall and 82 or (short and 88 or 72), math.ceil(44.5 / st.u)) -- the smallest touch target
	K.headH = math.max(tall and 112 or (short and 106 or 108), K.btnH + 12)
	K.headOver = tall and 12 or 18
	K.inset = tall and 20 or 40
	K.gap = tall and 16 or 20
	K.gridW = K.W - 2 * K.inset
	K.cols = clamp(floor((K.gridW - 14 + K.gap) / (290 + K.gap)), 2, 4) -- a card is at least 290 units wide
	K.pic = tall and 128 or (short and 112 or 140)
	K.f = math.max(1, 0.56 / st.u) -- small print grows on a small screen (about 10 px at least)
	K.bf = tall and math.max(K.f, 1.15) or K.f -- the badges: a little larger on a portrait phone
	K.cardH = K.pic + 76 + 26 * K.f + 28 * K.bf + K.btnH
	K.headIncome = short and K.W >= 1280 -- the income pill fits in the header
	K.subY = K.headH + 6
	K.subH = K.headIncome and 0 or 58
	local _, cap = slotData()
	local total = cap + lockedCount()
	K.cards, K.cap = total, cap
	K.rows = math.max(1, math.ceil(total / K.cols))
	K.stripY = K.subY + K.subH + (short and 4 or 8)
	K.stripFull = (tall and 190 or (short and 108 or 124)) * K.f -- the strip of a waiting catch (hidden without one)
	K.cardW = (K.gridW - 14 - (K.cols - 1) * K.gap) / K.cols
	K.noteH = 46 * K.f
	K.canvasH = K.rows * K.cardH + (K.rows - 1) * K.gap + 12 + K.noteH
	K.maxH = st.vh * (short and 0.97 or 0.95)
	-- (K.stripH, K.gridY, K.gridH and K.H follow the waiting catch: V.place)
	K.stripH, K.gridY = 0, K.stripY
	K.gridH = math.max(K.btnH + 60, math.min(K.canvasH, K.maxH - K.gridY - 22))
	K.H = K.gridY + K.gridH + 22
	K.popW = tall and math.min(640, st.vw - 24) or 780
	K.popMaxH = st.vh * (tall and 0.94 or 0.95)
end

----------------------------------------------------------------------------------------
-- requests. One at a time: while `st.req` is set every action button waits.
----------------------------------------------------------------------------------------
function Net.remote(name)
	local r = opt.remotes
	if type(r) ~= "table" then
		return nil
	end
	local ev = nil
	pcall(function()
		ev = rawget(r, name) -- a plain table of events
	end)
	if ev == nil and type(r.find) == "function" then
		local ok, e = pcall(r.find, name)
		if ok then
			ev = e
		end
	end
	return (typeof(ev) == "Instance" and ev:IsA("RemoteEvent")) and ev or nil
end

-- Tank (action, payload) -> was it sent
function Net.tank(action, payload)
	if type(opt.fire) == "function" then
		local ok, err = pcall(opt.fire, "Tank", action, payload)
		if not ok then
			warn("[TankPanel] fire failed: " .. tostring(err))
		end
		return ok
	end
	if ui.preview then
		return false
	end
	local ev = Net.remote("Tank")
	if not ev then
		return false
	end
	local ok, err = pcall(function()
		ev:FireServer(action, payload)
	end)
	if not ok then
		warn("[TankPanel] Tank " .. tostring(action) .. " failed: " .. tostring(err))
	end
	return ok
end

-- the request state changed: buttons and an open dialog follow
function Net.changed()
	V.refresh(true)
	Pop.reshow()
end

function Net.begin(req)
	req.at = os.clock()
	st.req = req
	if st.confirm then
		st.confirm.msg = nil
	end
	Net.changed()
end

-- a message under the dialog (or a toast): the request did not go through
function Net.fail(text)
	st.req = nil
	if st.confirm then
		st.confirm.msg = text
	end
	if st.open then
		U.sound("deny")
		U.toast(text)
	end
	Net.changed()
end

function Net.sell(slot)
	local info = rowInfo(slot)
	if st.req or not info then
		return
	end
	if info.pinned or info.uid == nil or not info.sell then
		Net.fail(info.pinned and DENIED_TEXT.SlotPinned or "Selling is not available right now")
		return
	end
	if not Net.tank("sell", { slot = slot, uid = info.uid }) then
		Net.fail("Selling is not available right now")
		return
	end
	Net.begin({ kind = "sell", slot = slot, uid = info.uid, name = info.name, sell = info.sell, tier = info.tier })
end

-- Dock / Replace go through the caller (it owns the Decision and the dock show)
function Net.decide(choice, slot)
	local pend = pendingInfo()
	if st.req or not pend then
		return
	end
	local info = rowInfo(slot)
	if choice == "Replace" and (not info or info.pinned) then
		Net.fail(info and DENIED_TEXT.SlotPinned or DENIED_TEXT.SlotEmpty)
		return
	end
	if choice == "Dock" and info then
		Net.fail(DENIED_TEXT.SlotTaken)
		return
	end
	if type(opt.decide) ~= "function" then
		Net.fail("Not available right now")
		return
	end
	-- the request is on record before the caller runs: it may answer (or close this screen) at once
	Net.begin({ kind = choice == "Dock" and "dock" or "replace", slot = slot, uid = info and info.uid or nil, catchId = pend.catchId, name = pend.name, old = info and info.name or nil, sell = info and info.sell or nil, tier = pend.tier })
	local ok, err = pcall(opt.decide, choice, slot)
	if not ok then
		warn("[TankPanel] decide failed: " .. tostring(err))
		if st.req and st.req.catchId == pend.catchId then
			Net.fail("That did not go through")
		end
	end
end

-- close by itself a moment after a confirmed Dock / Replace (the dock show plays behind)
function Net.autoClose()
	if opt.stayOpen == true or not st.open or ui.preview then
		return
	end
	local gen = st.closeGen
	task.delay(1.15, function()
		if st.open and st.closeGen == gen and st.req == nil and st.confirm == nil then
			TankPanel.close()
		end
	end)
end

-- the server answered (a Notice, or a snapshot that shows the change)
function Net.done(notice)
	local r = st.req
	st.req = nil
	if not r then
		return
	end
	if st.confirm and st.confirm.slot == r.slot then
		Pop.clear()
		st.confirm = nil
	end
	st.flash = { slot = r.slot, at = os.clock() }
	V.refresh(true)
	if st.open and ui.root then
		if not notice then
			-- no Notice was forwarded: a quiet confirmation
			U.sound(r.kind == "sell" and "buy" or "equip")
			U.toast(r.kind == "sell" and ("Sold " .. r.name) or (r.kind == "dock" and ("Docked " .. r.name) or ("Replaced with " .. r.name)))
		end
		if r.kind ~= "sell" then
			Net.autoClose()
		end
	end
end

----------------------------------------------------------------------------------------
-- effects: coin burst, payout count-up
----------------------------------------------------------------------------------------
-- coins and stars fly up from a point (design units) and fall away
function FX.coins(cx, cy)
	if still() or not ui.fx or not ui.fx.Parent then
		return
	end
	local layer = fr(ui.fx, 0, 0, st.vw, st.vh, { Name = "Burst" })
	local su = math.min(st.vw / 960, st.vh / 630)
	local parts = {}
	for k = 0, 33 do
		local ang = -PI / 2 + (math.random() - 0.5) * 2.5
		local r = (0.5 + math.random() * 0.7) * su
		local coin = k % 3 ~= 2
		local size = (coin and (30 + math.random() * 26) or (16 + math.random() * 18)) * su
		local b
		if coin then
			b = img(layer, ASSET.cash, cx, cy, size, size, { AnchorPoint = VC, ZIndex = 2 })
		else
			b = bit(layer, "star", cx, cy, size, size, { AnchorPoint = VC, ZIndex = 2, ImageColor3 = H(k % 2 == 0 and "fff168" or "9dff6a") })
		end
		parts[#parts + 1] = { b = b, vx = cos(ang) * r * 560, vy = sin(ang) * r * 660, rot = math.random() * 360, spin = (math.random() - 0.5) * 520 }
	end
	local t0 = os.clock()
	animate({ kind = "fn", obj = layer, fn = function()
		local k = (os.clock() - t0) / 1.15
		if k >= 1 then
			layer:Destroy()
			return true
		end
		local alpha = math.min(1, (1 - k) * 2.2)
		for _, pt in ipairs(parts) do
			pt.b.Position = O(cx + pt.vx * k, cy + pt.vy * k + 960 * su * k * k)
			pt.b.ImageTransparency = 1 - alpha
			pt.b.Rotation = pt.rot + pt.spin * k
		end
		return false
	end })
end

-- "+$240" counts up from zero at a point, rises and goes (display only: the amount is the server's)
function FX.payout(cx, cy, coins)
	if not coins or not ui.fx or not ui.fx.Parent then
		return
	end
	local holder = fr(ui.fx, cx, cy - 30, 460, 90, { Name = "Payout", AnchorPoint = VC, ZIndex = 4 })
	local sc = new("UIScale", nil, holder)
	local l = txt(holder, { t = "+" .. money(coins), s = 64, c = H("83ff42"), sh = true, z = 4 })
	if still() then
		task.delay(ui.preview and 600 or 1.7, function()
			holder:Destroy()
		end)
		return
	end
	local target = tonumber(coins) or 0
	local t0 = os.clock()
	setT(l, "+" .. money("0"))
	pop(sc, 0.4, 0.3)
	animate({ kind = "fn", obj = holder, fn = function()
		local t = os.clock() - t0
		if t >= 1.75 then
			holder:Destroy()
			return true
		end
		local k = math.min(1, t / 0.75)
		local e = 1 - (1 - k) * (1 - k)
		setT(l, "+" .. money(k >= 1 and coins or string.format("%.0f", floor(target * e))))
		holder.Position = O(cx, cy - 30 - 80 * math.min(1, t / 1.75))
		if t > 1.4 then
			sc.Scale = math.max(0.01, 1 - (t - 1.4) / 0.35)
		end
		return false
	end })
end

-- the centre of a card in design units (inside the screen), for the effects
function V.centreOf(slot)
	local c = cards[slot]
	local k = ui.pxScale or 0
	if c and c.holder.Parent and ui.root and k > 0 then
		local a, s, r = c.holder.AbsolutePosition, c.holder.AbsoluteSize, ui.root.AbsolutePosition
		if s.X > 0 then
			return clamp((a.X + s.X / 2 - r.X) / k, 60, st.vw - 60), clamp((a.Y + s.Y / 2 - r.Y) / k, 140, st.vh - 100)
		end
	end
	return st.vw / 2, st.vh * 0.55
end

-- a confirmed sale: sound, coins, the payout counting up, the wallet rolls on the next snapshot
function FX.sold(slot, coins)
	st.lastFx = os.clock()
	if not (st.open and ui.root) then
		return
	end
	local cx, cy = V.centreOf(slot)
	U.sound("buy")
	U.sound("coin")
	FX.coins(cx, cy)
	FX.payout(cx, cy, coins)
end

----------------------------------------------------------------------------------------
-- the board: header, income row, the waiting catch, the scrolling grid of cards
----------------------------------------------------------------------------------------
function V.cashTick(force)
	local now = os.clock()
	local roll = st.roll
	if not force and not roll and now - st.cashAt < 0.25 then
		return
	end
	st.cashAt = now
	local cash = cashNow()
	local text = cash and money(cash) or "-"
	if roll and cash then
		-- a sale just landed: the readout rolls up to the new balance (the last frame is the exact one)
		local k = (now - roll.t0) / 0.8
		local target = tonumber(cash) or 0
		if k >= 1 or still() or target <= roll.from then
			st.roll = nil
		else
			local e = 1 - (1 - k) * (1 - k)
			text = money(string.format("%.0f", floor(roll.from + (target - roll.from) * e)))
		end
	end
	if ui.cashLabel and ui.cashLabel.Parent and (force or text ~= st.cashText) then
		st.cashText = text
		setT(ui.cashLabel, text)
	end
end

function V.header(board)
	local tall, short = K.tall, K.short
	local over = K.headOver
	local hw, hh = K.W + 2 * over, K.headH
	local head = face(board, { name = "Head", x = -over, y = 0, w = hw, h = hh, r = 19, b = 6, bg = BG.head, rot = 22, hi = 6, hiA = 0.47, lo = 9, loA = 0.27, loC = "a93d00", ring = 0, drop = 5, dropA = 0.5, shine = false, z = 7 })
	head.body.Active = true
	local scales = img(head.body, ASSET.scales, 6, 6, nil, nil, { Name = "Scales", Size = P(1, -12, 1, -12), ScaleType = Enum.ScaleType.Tile, TileSize = O(48, 34), ZIndex = 1 })
	corner(scales, 13)
	local c = fr(head.f, 0, 0, hw, hh, { Name = "Content", ZIndex = 5 })
	-- the tank sticker and the title
	local sd = tall and 112 or 136
	local sticker = img(c, imageOf("ui/icon/tank"), tall and -2 or 8, (hh - sd) / 2 - 8, sd, sd, { Name = "Sticker", Rotation = -7, ZIndex = 6 })
	U.float(sticker, 3.1, 0.018, 0)
	local tx = tall and 108 or 152
	-- close
	local xw, xh = math.max(tall and 86 or (short and 90 or 80), K.btnH), math.max(tall and 84 or (short and 88 or 76), K.btnH)
	local close = textButton(c, { name = "Close", x = hw - 14 - xw, y = (hh - xh) / 2 - 1, w = xw, h = xh, bg = BG.hot, z = 6 }, "X", tall and 42 or 44)
	U.onTap(close.body, function()
		TankPanel.close()
	end, "close", true)
	ui.closeBtn = close.body
	-- the cash pill: the balance of the snapshot, through the caller's formatter
	local ww, wh = tall and 196 or 256, 62
	local wx = hw - 14 - xw - 14 - ww
	local wallet = box(c, wx + ww / 2, hh / 2 - 2, ww, wh, WHITE, 18, 0.08, { Name = "Wallet", AnchorPoint = VC, ZIndex = 6 })
	grad(wallet, 90, "432141 1c142b")
	stroke(wallet, 2.5, INK)
	ui.walletScale = new("UIScale", nil, wallet)
	local ic = tall and 66 or 74
	img(wallet, ASSET.cash, -12, (wh - ic) / 2 - 1, ic, ic, { ZIndex = 7 })
	ui.cashLabel = txt(wallet, { name = "Amount", t = "-", s = tall and 32 or 37, c = H("83ff42"), x = ic - 12, y = 0, w = ww - ic - 2, h = wh - 3, sh = true, z = 7 })
	local right = wx - 14
	if K.headIncome then
		-- phone landscape: the income and the slot count sit in the header (no row under it)
		local pw = 380
		local _, l = U.pill(c, right - pw, (hh - 58) / 2 - 2, pw, 58, "", 28, { name = "Income", z = 6, rich = true, ring = "ffd75e" })
		ui.incomeLabel, ui.countLabel = l, nil
		right = right - pw - 14
	end
	txt(c, { name = "Title", t = "My Aquarium", s = tall and 46 or 62, c = H("fffef1"), x = tx, y = 0, w = right - tx, h = hh - 6, ax = "L", sh = true, z = 6 })
end

-- under the header: "Tank income +$50/s" and "5 / 8 slots"
function V.sub(board)
	if K.headIncome then
		return
	end
	local w = K.gridW
	local pw = K.tall and 214 or 222
	ui.incomeLabel = txt(board, { name = "Income", t = "", s = K.tall and 30 or 34, x = K.inset, y = K.subY + 4, w = w - pw - 14, h = K.subH - 8, ax = "L", rich = true, z = 4 })
	local _, l = U.pill(board, K.inset + w - pw, K.subY + 7, pw, K.subH - 14, "", 24, { name = "Count", z = 4, ring = "6fa2e6", b = 2.5 })
	ui.countLabel = l
end

-- what the headline says while a catch waits
function V.headline()
	local filled, free, allPinned = tankState()
	if free then
		return filled == 0 and "Pick a slot for your catch" or "Dock it in a free slot, or replace a fish"
	elseif allPinned then
		return "Tank full: unpin a fish to replace it"
	end
	return "Tank full: choose a fish to replace"
end

-- the catch that waits for a decision: picture, name, tier / size / mutation, income, the headline
function V.strip(board)
	local tall, short = K.tall, K.short
	local w, h = K.gridW, K.stripFull
	local f = face(board, { name = "Catch", x = K.inset, y = K.stripY, w = w, h = h, r = 20, b = 5, bg = BG.deep, hi = 5, hiA = 0.35, lo = 8, loA = 0.3, ring = 3, ringA = 0.35, drop = 5, shine = false, dots = 28, z = 4 })
	f.body.Active = true
	local c = fr(f.f, 0, 0, w, h, { Name = "Content", ZIndex = 5 })
	local q = K.f
	local d = tall and 92 * q or (h - 18)
	local px, py = 14, tall and 10 * q or 9
	local glow = bit(c, "glow", px + d / 2, py + d / 2, d * 1.5, d * 1.5, { AnchorPoint = VC, ImageTransparency = 0.35, ZIndex = 1 })
	local pic = img(c, "", px, py, d, d, { Name = "Pic", ZIndex = 3 })
	U.float(pic, 2.8, 0.03, 0)
	local tx = px + d + 14
	local tw = tall and (w - tx - 12) or math.min(560, w * 0.44)
	local tag = txt(c, { name = "Tag", t = "YOUR CATCH", s = (tall and 20 or 21) * q, c = H("ffe86a"), x = tx, y = (tall and 8 or (short and 7 or 10)) * q, w = tw, h = 24 * q, ax = "L", z = 5 })
	local name = txt(c, { name = "Name", t = "", s = (tall and 36 or (short and 36 or 40)) * q, x = tx, y = (tall and 31 or (short and 29 or 34)) * q, w = tw, h = (tall and 42 or 46) * q, ax = "L", sh = true, z = 5 })
	local kind = txt(c, { name = "Kind", t = "", s = (tall and 22 or 24) * q, x = tx, y = (tall and 75 or (short and 76 or 84)) * q, w = tw, h = 28 * q, ax = "L", rich = true, z = 5 })
	local hx = tall and 14 or (tx + tw + 16)
	local hy, hh2 = tall and 110 * q or 8, tall and (h - 120 * q) or (h - 20)
	local aw = tall and 0 or 64
	local head = txt(c, { name = "Headline", t = "", s = (tall and 30 or 34) * q, c = H("fff36b"), x = hx, y = hy, w = w - hx - 14 - aw, h = hh2, wrap = true, sh = true, z = 5 })
	ui.headScale = new("UIScale", nil, outerOf(head))
	if not tall then
		-- a bobbing arrow points at the cards
		local a = bit(c, "arrow", w - 14 - aw / 2, h / 2, 56, 56, { AnchorPoint = VC, Rotation = 90, ZIndex = 5 })
		animate({ kind = "fn", obj = a, fn = function(t, frozen)
			a.Position = O(w - 14 - aw / 2, h / 2 + (frozen and 0 or 5 * sin(t * 2.6)))
			return false
		end })
	end
	local ringLine = stroke(fr(f.body, 5, 5, nil, nil, { Name = "Tier", Size = P(1, -10, 1, -10), ZIndex = 3 }), 3, WHITE, 0.2)
	corner(ringLine.Parent, 15)
	ui.strip = f
	f.f.Visible = false
	dyn[#dyn + 1] = function()
		local p = pendingInfo()
		if not p then
			return
		end
		local tint = TINT[p.tier]
		pic.Image = imageOf("creature/" .. tostring(p.speciesId))
		portrait(pic, p.speciesId)
		glow.ImageColor3 = tint
		ringLine.Color = tint
		setT(name, p.name)
		name.TextColor3 = WHITE:Lerp(tint, 0.75)
		-- (portrait: the income sits on the first line, so the second one stays large)
		setT(kind, kindLine(p, not tall))
		setT(tag, (p.carrying and "YOUR CATCH  •  CARRYING" or "YOUR CATCH") .. ((tall and p.rate) and ("  •  " .. perSec(p.rate)) or ""))
		setT(head, V.headline())
	end
end

-- a locked extra slot (the "+3 Tank Slots" pass): information only, nothing is sold here
function V.lockedCard(parent, n, x, y, w, h)
	local holder = fr(parent, x + w / 2, y + h / 2, w, h, { Name = "Locked" .. n, AnchorPoint = VC, ZIndex = 2 })
	local sc = new("UIScale", nil, holder)
	box(holder, 0, 6, nil, nil, H("050414"), 22, 0.55, { Name = "Drop" })
	local body = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2 }, holder)
	corner(body, 22)
	grad(body, 73, LOCKED_BG)
	stroke(body, 5, INK)
	dots(body, 5, 17, 30, 0.8)
	local ring = fr(body, 5, 5, nil, nil, { Name = "Ring", Size = P(1, -10, 1, -10), ZIndex = 2 })
	corner(ring, 17)
	stroke(ring, 3.5, H("7c86b8"), 0.5)
	local d = K.pic
	U.lock(body, w / 2, 20 + d / 2, d * 0.62, 4)
	txt(body, { name = "Name", t = "LOCKED", s = 30, c = H("d5daf0"), x = 10, y = 14 + d + 4, w = w - 20, h = 34, sh = true, z = 5 })
	local _, passName = passInfo()
	txt(body, { name = "Kind", t = "Extra slot", s = 22 * K.f, c = H("aab3d6"), x = 10, y = 14 + d + 38, w = w - 20, h = 26 * K.f, z = 5 })
	local lh = math.min(K.btnH, 50 * K.f)
	U.pill(body, 14, h - 12 - K.btnH + (K.btnH - lh) / 2, w - 28, lh, passName .. " pass", 23 * K.f, { name = "Pass", z = 5, ring = "8a93b6", c = H("ffe86a") })
	pressable(body, sc, 1.02, 0.97)
	U.onTap(body, function()
		U.sound("deny")
		U.toast("Extra slots come with the " .. passName .. " pass")
	end, "locked:" .. n, true)
	return { holder = holder, sc = sc, update = function() end }
end

-- one tank slot
function V.card(parent, i, x, y, w, h)
	local holder = fr(parent, x + w / 2, y + h / 2, w, h, { Name = "Slot" .. i, AnchorPoint = VC, ZIndex = 2 })
	local sc = new("UIScale", nil, holder)
	box(holder, 0, 6, nil, nil, H("050414"), 22, 0.55, { Name = "Drop" })
	local body = box(holder, 0, 0, nil, nil, WHITE, 22, 0, { Name = "Body", ZIndex = 2 })
	local fill = grad(body, 73, EMPTY_BG)
	stroke(body, 5, INK)
	local studs = dots(body, 5, 17, 30, 0.55)
	local ring = fr(body, 5, 5, nil, nil, { Name = "Ring", Size = P(1, -10, 1, -10), ZIndex = 2 })
	corner(ring, 17)
	local ringLine = stroke(ring, 3.5, WHITE, 0.45)
	local d = K.pic
	-- the picture sits in the middle, or left of the pin toggle on a narrow card
	local cx, cy = math.max(8 + d / 2, math.min(w / 2, w - K.btnH - 2 - d / 2)), 14 + d / 2
	-- the light behind the creature stays inside the card
	local art = fr(body, 5, 5, w - 10, d + 22, { Name = "Art", ClipsDescendants = true, ZIndex = 1 })
	local glow = bit(art, "glow", cx - 5, cy - 5, d * 1.5, d * 1.5, { AnchorPoint = VC, ImageTransparency = 0.4 })
	local rays = img(art, ASSET.rays, cx - 5, cy - 5, d * 1.7, d * 1.7, { Name = "Rays", AnchorPoint = VC, ImageTransparency = 0.45 })
	local pic = img(body, "", cx - d / 2, cy - d / 2, d, d, { Name = "Pic", ZIndex = 3 })
	U.float(pic, 3.4, 0.02, i * 0.8)
	local what = txt(body, { name = "What", t = "?", s = d * 0.5, x = cx - d / 2, y = cy - d / 2, w = d, h = d, sh = true, z = 3 })
	local twinks = U.twinkles(body, { { w * 0.13, 14 + d * 0.42, 26 }, { w * 0.8, 14 + d * 0.9, 24 }, { w * 0.22, 14 + d * 0.96, 20 } }, 4, i)
	local f = K.f
	-- (phase 22) the feature toggle (top-left, the pin's twin); the slot number below it when there is room
	local pw = K.btnH
	local noY = 12 + pw + 6
	local noFits = noY + 32 * f <= 14 + d
	local noPill = U.pill(body, 12, noFits and noY or 12, 56 * f, 32 * f, "#" .. i, 20 * f, { name = "No", z = 6, b = 2.5, ring = "9cc4ff" })
	-- Match the slot badge's baseline below the pin. Narrow / short layouts
	-- put the rank in the existing scaled text row so no controls overlap.
	local rankWidth = math.min(165 * f, w - 56 * f - 38)
	local rankPill, rankLabel, rankRing = U.pill(body, w - 12 - rankWidth, noY, rankWidth, 32 * f, "", 19 * f,
		{ name = "Evolution", z = 6, b = 2.5 })
	rankPill.Visible = false
	local star = face(body, { name = "Feature", x = 12, y = 12, w = pw, h = pw, r = 16, b = 4, bg = BG.slate, btn = true, drop = 3, shine = false, z = 6 })
	txt(star.body, { name = "Icon", t = "⭐", s = floor(pw * 0.4), x = 0, y = pw * 0.07, w = pw, h = pw * 0.52, st = 0, fit = false, z = 4 })
	local starWord = txt(star.body, { name = "Word", t = "FEATURE", s = floor(pw * 0.17), x = 2, y = pw * 0.58, w = pw - 4, h = pw * 0.3, z = 4 })
	U.onTap(star.body, function()
		V.featureTap(i)
	end, "feature:" .. i, true)
	-- an empty slot: a ring with a plus
	local plus = fr(body, cx, cy + 4, d * 0.6, d * 0.6, { Name = "Plus", AnchorPoint = VC, ZIndex = 3 })
	corner(plus)
	stroke(plus, 5, H("8fb6ff"), 0.4)
	txt(plus, { t = "+", s = d * 0.46, c = H("b9d4ff"), st = 0, z = 4, font = FONT2 })
	local name = txt(body, { name = "Name", t = "", s = 30, x = 10, y = 14 + d + 4, w = w - 20, h = 34, sh = true, z = 5 })
	local kind = txt(body, { name = "Kind", t = "", s = 22 * f, x = 10, y = 14 + d + 38, w = w - 20, h = 26 * f, rich = true, z = 5 })
	-- size / mutation badges
	local bf = K.bf
	local bh, bw = 28 * bf, (w - 28) / 2
	local badges = fr(body, 10, 14 + d + 41 + 26 * f, w - 20, bh, { Name = "Badges", ZIndex = 5 })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, badges)
	local sizePill, sizeLabel, sizeLine = U.pill(badges, 0, 0, math.min(122 * bf, bw), bh, "", 18 * bf, { name = "Size", z = 5, b = 2.5 })
	sizePill.LayoutOrder = 1
	local mutPill, mutLabel, mutLine = U.pill(badges, 0, 0, math.min(134 * bf, bw), bh, "", 18 * bf, { name = "Mutation", z = 5, b = 2.5 })
	mutPill.LayoutOrder = 2
	local prism = new("UIGradient", { Color = cseq(RAINBOW), Enabled = false }, mutLabel)
	-- the pin toggle
	local pin = face(body, { name = "Pin", x = w - 12 - pw, y = 12, w = pw, h = pw, r = 16, b = 4, bg = BG.slate, btn = true, drop = 3, shine = false, z = 6 })
	txt(pin.body, { name = "Icon", t = "📌", s = floor(pw * 0.4), x = 0, y = pw * 0.07, w = pw, h = pw * 0.52, st = 0, fit = false, z = 4 })
	local pinWord = txt(pin.body, { name = "Word", t = "PIN", s = floor(pw * 0.21), x = 2, y = pw * 0.58, w = pw - 4, h = pw * 0.3, z = 4 })
	U.onTap(pin.body, function()
		V.pinTap(i)
	end, "pin:" .. i, true)
	-- the action plate: SELL $240 | REPLACE | DOCK HERE | why not
	local act = plate(body, { name = "Action", x = 10, y = h - 12 - K.btnH, w = w - 20, h = K.btnH, r = 14, b = 4, bg = BG.gum, dots = 26, drop = 4, z = 6 }, K.tall and 32 or 34)
	U.glint(act.body, 4, 10, 5.2 + (i % 3) * 0.8, i * 1.3)
	U.onTap(act.body, function()
		V.act(i)
	end, "card:" .. i, true)
	local hint = txt(body, { name = "Hint", t = "", s = 21 * f, c = H("a9c3f0"), x = 14, y = h - 12 - K.btnH, w = w - 28, h = K.btnH, wrap = true, z = 5 })
	local flash = box(body, 5, 5, nil, nil, WHITE, 17, 1, { Name = "Flash", Size = P(1, -10, 1, -10), ZIndex = 8 })

	local rec = { holder = holder, sc = sc, action = act.body, pin = pin.body, pinSc = pin.sc, star = star.body, starSc = star.sc, sig = nil, key = nil }
	function rec.bounce()
		if still() or not st.open then
			return
		end
		pop(sc, 0.8, 0.42)
		flash.BackgroundTransparency = 0.2
		tween(flash, 0.55, { BackgroundTransparency = 1 })
	end
	function rec.update(force)
		local info = rowInfo(i)
		local pend = pendingInfo()
		local r = st.req
		local mine = r ~= nil and r.slot == i
		local waitPin = st.pinWait[i] ~= nil
		local waitFeat = st.featWait ~= nil and st.featWait.slot == i
		local sig = (info and table.concat({ tostring(info.uid), tostring(info.speciesId), info.name, tostring(info.rate), tostring(info.sell), tostring(info.pinned), tostring(info.size), tostring(info.mutation), tostring(info.tier), tostring(info.featured), tostring(info.evolution) }, "/") or "-")
			.. "|" .. (pend and "P" or "p") .. (r and ("R" .. (mine and r.kind or "")) or "r") .. (waitPin and "W" or "w") .. (waitFeat and "F" or "f") .. (st.has and "S" or "s") .. tostring(st.gone)
		if sig == rec.sig and not force then
			return
		end
		rec.sig = sig
		local key = info and (tostring(info.uid) .. "/" .. tostring(info.speciesId) .. "/" .. info.evolution) or "-"
		local changed = rec.key ~= nil and rec.key ~= key
		rec.key = key
		local filled = info ~= nil
		art.Visible, pic.Visible, plus.Visible = filled, filled, not filled
		for _, s in ipairs(twinks) do
			s.Visible = filled
		end
		badges.Visible = filled
		pin.f.Visible = filled
		star.f.Visible = filled
		noPill.Visible = noFits or not filled
		local rank = info and EVOLUTION[info.evolution]
		rankPill.Visible = noFits and rank ~= nil
		studs.ImageTransparency = filled and 0.55 or 0.8
		if info then
			local tint = TINT[info.tier]
			fill.Color = cseq(TIER_BG[info.tier])
			ringLine.Color = rank and H(rank[2]) or WHITE
			ringLine.Transparency = rank and 0.07 or 0.45
			local id = imageOf("creature/" .. tostring(info.speciesId))
			pic.Image = id
			outerOf(what).Visible = id == "" and not portrait(pic, info.speciesId)
			glow.ImageColor3 = WHITE:Lerp(tint, 0.4)
			setT(name, info.name)
			name.TextColor3 = WHITE
			local line = col(WHITE:Lerp(tint, 0.45):ToHex(), info.tierName)
			if rank then
				local rankText = rank[1] .. " ×" .. (2 ^ info.evolution)
				if noFits then
					setT(rankLabel, rankText)
					rankLabel.TextColor3 = H(rank[2])
					rankRing.Color = H(rank[2])
				else
					line ..= "  •  " .. col(rank[2], rankText)
				end
			end
			setT(kind, line .. "  •  " .. col("eaffb0", perSec(info.rate)))
			local sz, mt = SIZE_TAG[info.size or ""], MUT_TAG[info.mutation or ""]
			sizePill.Visible, mutPill.Visible = sz ~= nil, mt ~= nil
			if sz then
				setT(sizeLabel, sz[1])
				sizeLabel.TextColor3 = H(sz[2])
				sizeLine.Color = H(sz[2])
			end
			if mt then
				setT(mutLabel, mt[1])
				mutLabel.TextColor3 = H(mt[2])
				mutLine.Color = H(mt[2])
				prism.Enabled = info.mutation == "Prismatic"
			end
			setT(pinWord, waitPin and "..." or (info.pinned and "PINNED" or "PIN"))
			pin.grad.Color = cseq(info.pinned and BG.gum or BG.slate)
			setT(starWord, waitFeat and "..." or (info.featured and "FEATURED" or "FEATURE"))
			star.grad.Color = cseq(info.featured and BG.gum or BG.slate)
			act.f.Visible = true
			outerOf(hint).Visible = false
			if st.gone ~= nil and st.gone == info.uid then
				U.setPlate(act, BG.slate, "SOLD!") -- the server said so; the next snapshot empties the slot
			elseif mine then
				U.setPlate(act, BG.slate, r.kind == "sell" and "SELLING..." or "REPLACING...")
			elseif info.pinned then
				U.setPlate(act, BG.slate, pend and "UNPIN TO REPLACE" or "UNPIN TO SELL")
			elseif pend then
				U.setPlate(act, r and BG.slate or BG.blue, "REPLACE")
			elseif not info.sell or info.uid == nil then
				U.setPlate(act, BG.slate, "CAN'T SELL YET")
			else
				U.setPlate(act, r and BG.slate or BG.gum, nil, money(info.sell), "SELL")
			end
		else
			fill.Color = cseq(EMPTY_BG)
			ringLine.Color = H("6fa2e6")
			ringLine.Transparency = 0.35
			outerOf(what).Visible = false
			portrait(pic, nil)
			setT(name, st.has and "Free slot" or "...")
			name.TextColor3 = H("cfe0ff")
			setT(kind, "")
			act.f.Visible = pend ~= nil
			outerOf(hint).Visible = pend == nil
			setT(hint, st.has and "Dock a catch here" or "")
			if pend then
				U.setPlate(act, (r and not mine) and BG.slate or (mine and BG.slate or BG.fresh), mine and "DOCKING..." or "DOCK HERE")
			end
		end
		local fl = st.flash
		if (changed or (fl and fl.slot == i and os.clock() - fl.at < 4)) and st.open then
			if fl and fl.slot == i then
				st.flash = nil
			end
			rec.bounce()
		end
	end
	return rec
end

-- the pin toggle: one request through the caller; the look changes when the snapshot says so
function V.pinTap(i)
	local info = rowInfo(i)
	local c = cards[i]
	if not info or not c then
		return
	end
	if st.pinWait[i] then
		return
	end
	if type(opt.pin) ~= "function" then
		U.sound("deny")
		U.toast("Pinning is not available right now")
		return
	end
	U.sound("equip")
	pop(c.pinSc, 1.25, 0.3)
	st.pinWait[i] = os.clock()
	local ok, err = pcall(opt.pin, i, not info.pinned)
	if not ok then
		warn("[TankPanel] pin failed: " .. tostring(err))
		st.pinWait[i] = nil
	end
	c.update(true)
end

-- (phase 22) the feature toggle: Showcase ("feature", uid) or ("feature", nil) for the featured one
function Net.showcase(action, value)
	local ev = Net.remote("Showcase")
	if not ev and not ui.preview then
		pcall(function()
			local net = ReplicatedStorage:FindFirstChild("Ocean") and ReplicatedStorage.Ocean:FindFirstChild("Net")
			local found = net and net:FindFirstChild("Showcase")
			if found and found:IsA("RemoteEvent") then
				ev = found
			end
		end)
	end
	if ev then
		local ok, err = pcall(function()
			ev:FireServer(action, value)
		end)
		if not ok then
			warn("[TankPanel] Showcase failed: " .. tostring(err))
		end
		return ok
	end
	if type(opt.fire) == "function" then
		local ok = pcall(opt.fire, "Showcase", action, value)
		return ok
	end
	return false
end

function V.featureTap(i)
	local info = rowInfo(i)
	local c = cards[i]
	if not info or not c then
		return
	end
	if st.featWait then
		return
	end
	if info.uid == nil then
		U.sound("deny")
		U.toast("Featuring is not available right now")
		return
	end
	local want = not info.featured
	if not Net.showcase("feature", want and info.uid or nil) then
		U.sound("deny")
		U.toast("Featuring is not available right now")
		return
	end
	U.sound("equip")
	pop(c.starSc, 1.25, 0.3)
	st.featWait = { slot = i, uid = info.uid, want = want, at = os.clock() }
	c.update(true)
end

-- the action plate of a card
function V.act(i)
	local info = rowInfo(i)
	local pend = pendingInfo()
	local c = cards[i]
	if st.req or (info and st.gone ~= nil and st.gone == info.uid) then
		U.toast("Waiting for the server...")
		return
	end
	if not info then
		if pend then
			U.sound("click")
			Net.decide("Dock", i)
		end
		return
	end
	if info.pinned then
		U.sound("deny")
		U.toast(pend and "Pinned creatures are never replaced. Unpin it first." or "Pinned creatures can't be sold. Unpin it first.")
		if c then
			pop(c.pinSc, 1.3, 0.35)
		end
		return
	end
	if pend then
		U.sound("click")
		Pop.show("replace", i)
		return
	end
	if not info.sell or info.uid == nil then
		U.sound("deny")
		U.toast("Selling is not available right now")
		return
	end
	U.sound("click")
	Pop.show("sell", i)
end

-- what the board is made of: a change rebuilds it (screen, capacity, locked slots, a waiting catch)
function V.structure()
	local cls, u, vw, vh = metrics()
	local _, cap = slotData()
	return table.concat({ cls, string.format("%.4f", u), floor(vw + 0.5), floor(vh + 0.5), cap, lockedCount() }, "|")
end

-- the strip of a waiting catch comes and goes without a rebuild: the grid moves down / up and the
-- board grows / shrinks around its centre
function V.place()
	local pend = pendingInfo() ~= nil
	K.stripH = pend and K.stripFull or 0
	K.gridY = K.stripY + (pend and (K.stripH + 12) or 0)
	K.gridH = math.max(K.btnH + 60, math.min(K.canvasH, K.maxH - K.gridY - 22))
	K.H = K.gridY + K.gridH + 22
	if not (ui.board and ui.panel and ui.grid) then
		return
	end
	local ph = K.H - (K.headH - 26)
	ui.board.Size = O(K.W, K.H)
	ui.panelDrop.Size = O(K.W, ph)
	ui.panel.Size = O(K.W, ph)
	ui.light.Size = O(K.W - 24, ph - 24)
	ui.grid.Position = O(K.inset, K.gridY)
	ui.grid.Size = O(K.gridW, K.gridH)
	if ui.strip then
		ui.strip.f.Visible = pend
	end
end

function V.body(board)
	local top = K.headH - 26
	local ph = K.H - top
	ui.panelDrop = box(board, 0, top + 9, K.W, ph, Color3.new(0, 0, 0), 26, 0.7, { Name = "Drop" })
	local panel = box(board, 0, top, K.W, ph, WHITE, 26, 0, { Name = "Panel", ZIndex = 2, Active = true })
	ui.panel = panel
	grad(panel, 90, "1a3566 0e1d47@.55 0a1230")
	stroke(panel, 6, H("05061b"))
	local ring = fr(panel, 6, 6, nil, nil, { Name = "Ring", Size = P(1, -12, 1, -12) })
	corner(ring, 20)
	stroke(ring, 4, H("4f79b5"))
	local clip = fr(panel, 12, 12, K.W - 24, ph - 24, { Name = "Light", ClipsDescendants = true })
	ui.light = clip
	local size = math.max(K.W, K.maxH) * 1.1
	img(clip, ASSET.rays, K.W / 2 - 12, 330, size, size, { Name = "Rays", AnchorPoint = VC, ImageTransparency = 0.88, ImageColor3 = H("8fd0ff") })
end

-- A hint only. The server checks all three actual copies when the lab opens.
local function matchingSet()
	local sets = {}
	for i = 1, K.cap do
		local info = rowInfo(i)
		if info and info.uid and info.speciesId and not info.pinned and not info.featured and info.evolution < 4 then
			local key = tostring(info.speciesId) .. "|" .. info.tier .. "|" .. info.evolution
			sets[key] = (sets[key] or 0) + 1
			if sets[key] == 3 then return true end
		end
	end
	return false
end

function V.grid(board)
	local sf = new("ScrollingFrame", {
		Name = "Grid", BackgroundTransparency = 1, BorderSizePixel = 0, Position = O(K.inset, K.gridY), Size = O(K.gridW, K.gridH), CanvasSize = O(0, K.canvasH),
		ScrollBarThickness = 10, ScrollBarImageColor3 = H("7fa6dc"), ScrollingDirection = Enum.ScrollingDirection.Y, Selectable = false, ZIndex = 3,
		VerticalScrollBarInset = Enum.ScrollBarInset.None,
	}, board)
	ui.grid = sf
	local w, h = K.cardW, K.cardH
	for n = 1, K.cards do
		local colIndex, rowIndex = (n - 1) % K.cols, floor((n - 1) / K.cols)
		local x, y = colIndex * (w + K.gap), 6 + rowIndex * (h + K.gap)
		if n <= K.cap then
			cards[n] = V.card(sf, n, x, y, w, h)
		else
			cards[n] = V.lockedCard(sf, n - K.cap, x, y, w, h)
		end
	end
	local tip = "📌 Pinned creatures are never sold or replaced.  ⭐ Your featured creature swims closest to the glass."
	local note = txt(sf, { name = "Note", t = tip, s = 22 * K.f, c = H("9fb6e4"), x = 0, y = K.canvasH - K.noteH + 2, w = K.gridW - 14, h = K.noteH - 10, st = 0, font = FONT2, z = 3 })
	dyn[#dyn + 1] = function()
		local ocean = Workspace:FindFirstChild("Ocean")
		local lab = ocean and ocean:FindFirstChild("FusionLab")
		local console = lab and lab:FindFirstChild("Console")
		local prompt = console and console:FindFirstChild("TideboundOpen")
		local ready = prompt and prompt.Enabled and not st.snap.pending and matchingSet()
		setT(note, ready and "3 matching fish! Visit the Fusion Lab between Snacks and Surf Shop." or tip)
		note.TextColor3 = H(ready and "75ffe1" or "9fb6e4")
	end
end

function V.build()
	if not ui.gui then
		return
	end
	local scroll = (ui.grid and ui.grid.Parent) and ui.grid.CanvasPosition or nil
	if ui.root then
		ui.root:Destroy()
	end
	table.clear(anim)
	table.clear(dyn)
	table.clear(cards)
	table.clear(ui.taps)
	ui.popup, ui.popNames, ui.grid, ui.strip, ui.headScale, ui.board, ui.panel = nil, {}, nil, nil, nil, nil, nil
	local cls, u, vw, vh = metrics()
	st.cls, st.u, st.vw, st.vh = cls, u, vw, vh
	setSizes()
	st.structure = V.structure()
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
	-- a tap outside the board closes the screen
	local dim = new("TextButton", { Name = "Dim", Text = "", AutoButtonColor = false, BackgroundColor3 = H("031338"), BackgroundTransparency = 0.45, BorderSizePixel = 0, AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(4, 4), ZIndex = 1, Selectable = false, Modal = true }, root)
	U.onTap(dim, function()
		TankPanel.close()
	end, nil, true)
	local board = fr(root, vw / 2, vh / 2, K.W, K.H, { Name = "Board", AnchorPoint = VC, ZIndex = 2 })
	ui.board, ui.boardScale = board, new("UIScale", nil, board)
	V.body(board)
	V.sub(board)
	V.strip(board)
	V.grid(board)
	V.header(board)
	dyn[#dyn + 1] = function()
		local filled, _, _, cap = tankState()
		local income
		if not st.has then
			income = "Loading your aquarium..."
		elseif filled == 0 then
			income = K.headIncome and "No income yet" or "Lift a creature to start earning cash!"
		else
			income = (K.headIncome and "" or "Tank income  ") .. col("83ff42", perSec(digits(st.snap.rate)))
		end
		local count = filled .. " / " .. cap .. " slots"
		if ui.countLabel then
			setT(ui.incomeLabel, income)
			setT(ui.countLabel, st.has and count or "-")
		else
			setT(ui.incomeLabel, st.has and (income .. "   " .. col("c4d8ff", filled .. " / " .. cap)) or "...")
		end
	end
	-- toast
	local toastF = box(root, vw / 2, vh * 0.93, 300, 66, H("071536"), 22, 0.05, { Name = "Toast", AnchorPoint = Vector2.new(0.5, 1), Visible = false, ZIndex = 30 })
	stroke(toastF, 3, INK)
	ui.toast, ui.toastScale = toastF, new("UIScale", nil, toastF)
	ui.toastLabel = txt(toastF, { t = "", s = K.tall and 30 or 29, c = H("fff37d"), pos = O(12, 0), size = P(1, -24, 1, -4) })
	-- dialogs: curtain, dialog layer, effects above
	local curtain = new("TextButton", { Name = "Curtain", Text = "", AutoButtonColor = false, BackgroundColor3 = H("03061b"), BackgroundTransparency = 0.3, BorderSizePixel = 0, AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(4, 4), ZIndex = 20, Visible = false, Selectable = false }, root)
	U.onTap(curtain, function()
		Pop.dismiss()
	end, nil, true)
	ui.curtain = curtain
	ui.popLayer = fr(root, 0, 0, vw, vh, { Name = "Dialogs", ZIndex = 21 })
	ui.fx = fr(root, 0, 0, vw, vh, { Name = "FX", ZIndex = 25 })
	if scroll then
		ui.grid.CanvasPosition = Vector2.new(0, math.min(scroll.Y, math.max(0, K.canvasH - K.gridH)))
	end
	V.refresh(true)
	if st.confirm then
		st.popQuiet = true
		Pop.draw()
		st.popQuiet = false
	end
end

function V.refresh(force)
	if not ui.root then
		return
	end
	if V.structure() ~= st.structure then
		V.build() -- (it ends with a forced refresh)
		return
	end
	V.place()
	for _, c in pairs(cards) do
		local ok, err = pcall(c.update, force)
		if not ok then
			warn("[TankPanel] card refresh failed: " .. tostring(err))
		end
	end
	for _, fn in ipairs(dyn) do
		local ok, err = pcall(fn)
		if not ok then
			warn("[TankPanel] refresh failed: " .. tostring(err))
		end
	end
	V.cashTick(true)
end

----------------------------------------------------------------------------------------
-- confirm dialogs: gold head with a title and X, the facts, a fixed foot with the buttons
--   st.confirm = { kind = "sell" | "replace", slot, uid, catchId, msg }
----------------------------------------------------------------------------------------
Pop.make = {}

-- remove the dialog instance only
function Pop.clear()
	if ui.popup then
		pcall(function()
			ui.popup.f:Destroy()
		end)
		ui.popup = nil
	end
	for name in pairs(ui.popNames or {}) do
		ui.taps[name] = nil
	end
	ui.popNames = {}
	if ui.curtain then
		ui.curtain.Visible = false
	end
end

function Pop.dismiss()
	if not st.confirm then
		return
	end
	local slot = st.confirm.slot
	Pop.clear()
	st.confirm = nil
	U.sound("click")
	local c = cards[slot]
	U.select(c and c.action or nil)
end

-- is the open dialog still about what the snapshot shows? (else: why not)
function Pop.valid(c)
	local info = rowInfo(c.slot)
	if not info or info.uid ~= c.uid or info.evolution ~= (c.evolution or 0) then
		return false, "Your tank changed. Look again."
	end
	if info.pinned then
		return false, DENIED_TEXT.SlotPinned
	end
	if c.kind == "sell" then
		if not info.sell then
			return false, "Selling is not available right now"
		end
	else
		local p = pendingInfo()
		if not p or p.catchId ~= c.catchId then
			return false, "That catch is already settled"
		end
	end
	return true
end

function Pop.draw()
	local c = st.confirm
	if not c or not ui.root or not Pop.make[c.kind] then
		return
	end
	local valid, why = Pop.valid(c)
	local ok, err = true, nil
	if valid then
		ok, err = pcall(Pop.make[c.kind], c)
	end
	if not valid or not ok then
		if not ok then
			warn("[TankPanel] dialog " .. tostring(c.kind) .. " failed: " .. tostring(err))
		end
		ui.inPop = false
		Pop.clear()
		st.confirm = nil
		if why and st.open then
			U.toast(why)
		end
	end
end

function Pop.show(kind, slot)
	local info = rowInfo(slot)
	local pend = pendingInfo()
	if not ui.root or not Pop.make[kind] or not info then
		return
	end
	st.confirm = { kind = kind, slot = slot, uid = info.uid, evolution = info.evolution, catchId = pend and pend.catchId or nil, msg = nil }
	st.popQuiet = false
	Pop.draw()
end

-- rebuild the open dialog in place (new data), without its entrance
function Pop.reshow()
	if not (st.open and st.confirm and ui.root) then
		return
	end
	st.popQuiet = true
	Pop.draw()
	st.popQuiet = false
end

function Pop.begin(title, pw)
	Pop.clear()
	ui.inPop = true
	pw = pw or K.popW
	local tall, short = K.tall, K.short
	local f = fr(ui.popLayer, st.vw / 2, st.vh / 2, pw, 100, { Name = "Popup", AnchorPoint = VC })
	local sc = new("UIScale", nil, f)
	box(f, 0, 9, nil, nil, Color3.new(0, 0, 0), 26, 0.7, { Name = "Drop" })
	local panel = box(f, 0, 0, nil, nil, WHITE, 26, 0, { Name = "Panel", ZIndex = 2, Active = true })
	grad(panel, 90, "17305f 0d1a40@.5 0b1230")
	stroke(panel, 6, H("05061b"))
	local ring = fr(panel, 6, 6, nil, nil, { Name = "Ring", Size = P(1, -12, 1, -12) })
	corner(ring, 20)
	stroke(ring, 4, H("4f79b5"))
	local hh = math.max(tall and 98 or (short and 100 or 86), K.btnH + 12)
	local head = face(f, { name = "Head", x = -14, y = -9, w = pw + 28, h = hh, r = 19, b = 6, bg = BG.head, rot = 22, hi = 6, hiA = 0.47, lo = 9, loA = 0.27, loC = "a93d00", ring = 0, drop = 5, dropA = 0.5, shine = false, z = 4 })
	head.body.Active = true
	local scales = img(head.body, ASSET.scales, 6, 6, nil, nil, { Name = "Scales", Size = P(1, -12, 1, -12), ScaleType = Enum.ScaleType.Tile, TileSize = O(48, 34), ZIndex = 1 })
	corner(scales, 13)
	local xw, xh = math.max(tall and 86 or (short and 90 or 78), K.btnH), math.max(tall and 84 or (short and 88 or 70), K.btnH)
	txt(head.f, { t = title, s = tall and 42 or 46, c = H("fffef1"), x = 30, y = 0, w = pw - xw - 40, h = hh - 6, ax = "L", sh = true, z = 5 })
	local exit = textButton(head.f, { name = "Exit", x = pw + 28 - 15 - xw, y = (hh - xh) / 2 - 1, w = xw, h = xh, bg = BG.hot, z = 6 }, "X", 38)
	U.onTap(exit.body, Pop.dismiss, "pop:x", true)
	local body = new("ScrollingFrame", {
		Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = O(6, hh - 9), Size = O(pw - 12, 10), CanvasSize = O(0, 0),
		ScrollBarThickness = 8, ScrollBarImageColor3 = H("7394c2"), ScrollingDirection = Enum.ScrollingDirection.Y, Selectable = false, ZIndex = 3,
	}, f)
	local foot = fr(f, 6, 0, pw - 12, 10, { Name = "Foot", ZIndex = 3 })
	local pad = short and 14 or 22
	return { f = f, sc = sc, body = body, foot = foot, pw = pw, x = pad, w = pw - 12 - 2 * pad, y = pad, fy = 10, pad = pad, gap = short and 8 or 13, lastGap = 0, footGap = 0, head = hh - 9, exit = exit.body }
end

-- reserve a row of height h in the body (or the foot); returns its y
function Pop.add(p, h, gap)
	local y = p.y
	p.lastGap = gap or p.gap
	p.y = y + h + p.lastGap
	return y
end

function Pop.footAdd(p, h, gap)
	local y = p.fy
	p.footGap = gap or 10
	p.fy = y + h + p.footGap
	return y
end

function Pop.finish(p)
	ui.inPop = false
	local contentH = p.y - p.lastGap + p.pad
	local footH = (p.fy > 10) and (p.fy - p.footGap + p.pad - 4) or 0
	local bodyH = math.max(40, math.min(contentH, K.popMaxH - p.head - footH - 6))
	p.body.Size = O(p.pw - 12, bodyH)
	p.body.CanvasSize = O(0, contentH)
	p.foot.Position = O(6, p.head + bodyH)
	p.foot.Size = O(p.pw - 12, footH)
	p.f.Size = O(p.pw, p.head + bodyH + footH + 6)
	if footH > 0 and contentH > bodyH + 1 then
		-- the body scrolls: a rule above the fixed buttons
		box(p.foot, p.x, 0, p.w, 3, H("4f79b5"), 2, 0.35, { Name = "Rule" })
	end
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
	U.select(p.focus or p.exit)
	stepAnim(0)
end

-- centred paragraph. o = { lines, gap, rich, sh, st, font, foot }
function Pop.text(p, text, size, color, o)
	o = o or {}
	if size < 30 then
		size = size * K.f -- small print grows on a small screen
	end
	local lines = o.lines or math.max(1, math.ceil(#plain(text) * size * 0.56 / p.w))
	local h = lines * size * 1.21 + 2
	local y
	if o.foot then
		y = Pop.footAdd(p, h, o.gap)
	else
		y = Pop.add(p, h, o.gap)
	end
	return txt(o.foot and p.foot or p.body, { t = text, s = size, c = color, x = p.x, y = y, w = p.w, h = h, wrap = lines > 1, rich = o.rich, sh = o.sh, st = o.st, font = o.font, z = 4 })
end

-- the fixed row of buttons. list = { { t, bg, fn, name, quiet, off, w, amount, prefix } }
function Pop.buttons(p, list)
	local h = math.max((K.tall or K.short) and 88 or 76, K.btnH)
	local y = Pop.footAdd(p, h + 4)
	local n = #list
	local total = p.w - (n - 1) * 12
	local x = p.x
	local wsum = 0
	for _, b in ipairs(list) do
		wsum += (b.w or 1)
	end
	if n == 1 then
		total = math.min(p.w, 420)
		x = p.x + (p.w - total) / 2
	end
	for i, b in ipairs(list) do
		local bw = total * (b.w or 1) / wsum
		local spec = { name = "Btn" .. i, x = x, y = y, w = bw, h = h, bg = b.off and BG.slate or (b.bg or BG.blue), dots = 28, z = 4, btn = true, press = not b.off }
		local f
		if b.amount and not b.off then
			f = plate(p.foot, spec, K.tall and 34 or 38)
			U.setPlate(f, b.bg or BG.gum, nil, b.amount, b.prefix)
		else
			f = textButton(p.foot, spec, b.t or "", K.tall and 32 or 36, b.off and H("d5daf0") or nil)
		end
		if b.off then
			f.body.Active = false
			f.body.Selectable = false
		else
			U.onTap(f.body, b.fn, b.name, b.quiet)
			p.focus = f.body
		end
		x += bw + 12
	end
end

-- the creature (sell), or the old one, an arrow and the new one (replace). Nothing here rotates:
-- the body is a ScrollingFrame.
function Pop.pictures(p, list, h)
	local y = Pop.add(p, h)
	local v = fr(p.body, p.x, y, p.w, h, { Name = "View", ClipsDescendants = true, ZIndex = 3 })
	local d = h * 0.92
	local n = #list
	local span = n == 1 and 0 or math.min(p.w * 0.3, d * 1.05)
	for k, info in ipairs(list) do
		local cx = p.w / 2 + (n == 1 and 0 or (k == 1 and -span or span))
		bit(v, "glow", cx, h * 0.52, d * 1.7, d * 1.7, { AnchorPoint = VC, ImageColor3 = WHITE:Lerp(TINT[info.tier], 0.7), ImageTransparency = 0.45, ZIndex = 1 })
		local id = imageOf("creature/" .. tostring(info.speciesId))
		local pic = img(v, id, cx - d / 2, (h - d) / 2, d, d, { ZIndex = 3 })
		U.float(pic, 2.8, 0.022, k * 0.9)
		if id == "" and not portrait(pic, info.speciesId) then
			txt(v, { t = "?", s = d * 0.5, x = cx - d / 2, y = (h - d) / 2, w = d, h = d, sh = true, z = 3 })
		end
	end
	if n == 2 then
		local a = bit(v, "arrow", p.w / 2, h / 2, d * 0.42, d * 0.42, { AnchorPoint = VC, ZIndex = 4 })
		animate({ kind = "fn", obj = a, fn = function(t, frozen)
			a.Position = O(p.w / 2 + (frozen and 0 or 5 * sin(t * 2.6)), h / 2)
			return false
		end })
	end
	U.twinkles(v, { { p.w * 0.12, h * 0.3, 28 }, { p.w * 0.88, h * 0.28, 32 }, { p.w * 0.8, h * 0.78, 24 }, { p.w * 0.2, h * 0.8, 22 } }, 4, 1)
	return v
end

-- the message of a failed try and the waiting line, above the buttons
function Pop.status(p, c, waiting)
	if waiting then
		Pop.text(p, "Waiting for the server...", 24, H("c4f7ff"), { foot = true })
	elseif c.msg then
		Pop.text(p, c.msg, 24, H("ffd27a"), { foot = true })
	end
end

-- "Sell Lotus Isle Turtle for $240?" with what the tank income becomes
function Pop.make.sell(c)
	local info = rowInfo(c.slot)
	local r = st.req
	local waiting = r ~= nil and r.kind == "sell" and r.slot == c.slot
	local p = Pop.begin("Sell this creature?")
	Pop.pictures(p, { info }, K.short and 120 or (K.tall and 180 or 160))
	Pop.text(p, "Sell " .. col(WHITE:Lerp(TINT[info.tier], 0.8):ToHex(), info.name) .. " for " .. col("83ff42", money(info.sell)) .. "?", K.tall and 36 or 38, nil, { rich = true, sh = true })
	Pop.text(p, kindLine(info, true), 24, nil, { rich = true })
	local after, before = nil, nil
	if info.rate then
		after, before = incomeAfter(info.rate, nil)
	end
	if after then
		Pop.text(p, "Tank income  " .. perSec(before) .. "  →  " .. col("ffb08a", perSec(after)), 26, H("dfe9ff"), { rich = true })
	elseif info.rate then
		Pop.text(p, "Your tank stops earning its " .. col("ffb08a", money(info.rate) .. "/s"), 26, H("dfe9ff"), { rich = true })
	end
	Pop.text(p, "It leaves your aquarium for good.", 21, H("aab8dc"), { st = 0, font = FONT2 })
	Pop.status(p, c, waiting)
	if waiting then
		Pop.buttons(p, { { t = "SELLING...", off = true } })
	else
		Pop.buttons(p, {
			{ t = "KEEP IT", bg = BG.blue, fn = Pop.dismiss, name = "cancel", quiet = true },
			{ bg = st.req and BG.slate or BG.gum, fn = function()
				if st.req then
					U.toast("Waiting for the server...")
					return
				end
				U.sound("click")
				Net.sell(c.slot)
			end, name = "confirm", quiet = true, amount = money(info.sell), prefix = "SELL", w = 1.3 },
		})
	end
	Pop.finish(p)
end

-- "Replace A with B?": what is sold, for how much, and the income change
function Pop.make.replace(c)
	local info, pend = rowInfo(c.slot), pendingInfo()
	local r = st.req
	local waiting = r ~= nil and r.kind == "replace" and r.slot == c.slot
	local p = Pop.begin("Replace this creature?")
	Pop.pictures(p, { info, pend }, K.short and 112 or (K.tall and 170 or 150))
	local rank = EVOLUTION[info.evolution]
	local original = (rank and (rank[1] .. " ") or "") .. info.name
	Pop.text(p, "Replace " .. col(WHITE:Lerp(TINT[info.tier], 0.8):ToHex(), original) .. " with " .. col(WHITE:Lerp(TINT[pend.tier], 0.8):ToHex(), pend.name) .. "?", K.tall and 34 or 36, nil, { rich = true, sh = true })
	if info.sell then
		Pop.text(p, info.name .. " is sold for " .. col("83ff42", money(info.sell)), 26, H("dfe9ff"), { rich = true })
	else
		Pop.text(p, info.name .. " leaves your aquarium", 26, H("dfe9ff"))
	end
	local after, before = nil, nil
	if info.rate and pend.rate then
		after, before = incomeAfter(info.rate, pend.rate)
	end
	if after then
		local up = D.cmp(after, before) >= 0
		local diff = up and ("+" .. money(D.sub(after, before))) or ("-" .. money(D.sub(before, after)))
		Pop.text(p, "Tank income  " .. perSec(before) .. "  →  " .. col(up and "83ff42" or "ffb08a", perSec(after)) .. "   (" .. diff .. "/s)", 26, H("dfe9ff"), { rich = true })
	elseif info.rate and pend.rate then
		Pop.text(p, "Its " .. money(info.rate) .. "/s becomes " .. col("83ff42", money(pend.rate) .. "/s"), 26, H("dfe9ff"), { rich = true })
	end
	Pop.text(p, "The old one leaves your aquarium for good.", 21, H("aab8dc"), { st = 0, font = FONT2 })
	Pop.status(p, c, waiting)
	if waiting then
		Pop.buttons(p, { { t = "REPLACING...", off = true } })
	else
		Pop.buttons(p, {
			{ t = "BACK", bg = BG.blue, fn = Pop.dismiss, name = "cancel", quiet = true },
			{ t = "REPLACE", bg = st.req and BG.slate or BG.fresh, fn = function()
				if st.req then
					U.toast("Waiting for the server...")
					return
				end
				U.sound("click")
				Net.decide("Replace", c.slot)
			end, name = "confirm", quiet = true, w = 1.3 },
		})
	end
	Pop.finish(p)
end

----------------------------------------------------------------------------------------
-- server messages
----------------------------------------------------------------------------------------
-- a Denied that belongs to another screen (the shops), by its action name
local function foreignAction(a)
	if type(a) ~= "string" then
		return false
	end
	local s = string.lower(a)
	return string.find(s, "^bait") ~= nil or string.find(s, "^feast") ~= nil or string.find(s, "^buy") ~= nil or string.find(s, "^equip") ~= nil
		or s == "offer" or s == "prompt" or s == "zone" or s == "set"
end

function TankPanel.notice(kind, data)
	if type(kind) ~= "string" then
		return
	end
	data = type(data) == "table" and data or {}
	local r = st.req
	if kind == "Sold" then
		local slot = num(data.slot, r and r.kind == "sell" and r.slot or nil)
		local coins = digits(data.coins) or (r and r.kind == "sell" and r.sell or nil)
		if slot then
			FX.sold(slot, coins)
		end
		if r and r.kind == "sell" and (data.slot == nil or data.slot == r.slot) then
			st.gone = r.uid
			Net.done(true)
		else
			V.refresh(true)
		end
	elseif kind == "Docked" then
		if r and r.kind == "dock" and (data.catchId == nil or data.catchId == r.catchId) then
			if st.open then
				U.sound("equip")
			end
			Net.done(true)
		end
	elseif kind == "Swapped" then
		if r and r.kind == "replace" and (data.catchId == nil or data.catchId == r.catchId) then
			local sold = digits(data.sold)
			if sold then
				FX.sold(r.slot, sold)
			elseif st.open then
				U.sound("equip")
			end
			Net.done(true)
		end
	elseif kind == "Released" then
		-- the catch went another way (the decision bar, a timeout): nothing of ours is waiting any more
		if r and r.kind ~= "sell" and (data.catchId == nil or data.catchId == r.catchId) then
			st.req = nil
			Pop.clear()
			st.confirm = nil
			V.refresh(true)
		end
	elseif kind == "Featured" then
		-- (phase 22) the server took the feature request (the snapshot carries the look)
		local w = st.featWait
		st.featWait = nil
		if st.open then
			local slot = num(data.slot, nil)
			local info = slot and rowInfo(slot)
			if data.uid ~= nil and info then
				U.toast(info.name .. " now swims closest to the glass")
			elseif data.uid == nil and w then
				U.toast("No featured creature")
			end
		end
		V.refresh(true)
	elseif kind == "Denied" and (data.action == "feature" or data.action == "favourite") then
		-- (phase 22) a Showcase request was refused (the favourite record is the Records panel's)
		if data.action == "feature" then
			st.featWait = nil
			if st.open then
				local reason = tostring(data.reason)
				U.sound("deny")
				U.toast(reason == "TooFast" and "One moment, then try again" or (reason == "NotInTank" and "That creature is not in your tank any more" or "That did not go through"))
			end
			V.refresh(true)
		end
	elseif kind == "Denied" then
		if foreignAction(data.action) then
			return
		end
		local reason = tostring(data.reason)
		local text = DENIED_TEXT[reason] or ("That did not go through (" .. reason .. ")")
		if r then
			Net.fail(text)
		elseif st.open and (reason == "SlotPinned" or next(st.pinWait) ~= nil) then
			-- a pin toggle (or a late answer) was refused
			table.clear(st.pinWait)
			U.sound("deny")
			U.toast(text)
			V.refresh(true)
		end
	end
end

function TankPanel.setSnapshot(snap)
	if type(snap) ~= "table" then
		return
	end
	local before = digits(st.snap.coins)
	st.snap = snap
	st.has = true
	st.snapAt = os.clock()
	st.cashAt = 0
	st.gone = nil
	table.clear(st.pinWait)
	-- (phase 22) a feature request the snapshot already answers
	local fw = st.featWait
	if fw then
		local now = snap.featured
		if (fw.want and now == fw.uid) or (not fw.want and now ~= fw.uid) then
			st.featWait = nil
		end
	end
	-- a request the snapshot already answers (a Notice may not be forwarded, or may come later)
	local r = st.req
	if r then
		if r.kind == "sell" then
			local s = slotData()[r.slot]
			if type(s) ~= "table" or s.uid ~= r.uid then
				Net.done(false)
			end
		else
			local p = snap.pending
			if type(p) ~= "table" or p.catchId ~= r.catchId then
				Net.done(false)
			end
		end
	end
	if not st.open or not ui.root then
		return
	end
	-- a sale just landed: the wallet rolls up to the new balance
	local now = digits(snap.coins)
	if before and now and D.cmp(now, before) > 0 and os.clock() - st.lastFx < 3 and not still() then
		st.roll = { from = tonumber(before) or 0, t0 = os.clock() }
		pop(ui.walletScale, 1.2, 0.32)
	end
	V.refresh(false)
	Pop.reshow()
end

----------------------------------------------------------------------------------------
-- frame update, input
----------------------------------------------------------------------------------------
function U.step(dt)
	if st.req and os.clock() - st.req.at > TIMEOUT then
		Net.fail("No answer from the server. Try again.")
	end
	if not st.open or not ui.root then
		return
	end
	st.acc = (st.acc or 0) + dt
	if st.acc >= 1 / 30 then
		stepAnim(math.min(st.acc, 0.1))
		st.acc = 0
	end
	-- a pin request nobody answered: the toggle comes back
	local now = os.clock()
	if st.featWait and now - st.featWait.at > TIMEOUT then
		-- (phase 22) a feature request nobody answered
		local slot = st.featWait.slot
		st.featWait = nil
		U.toast("No answer from the server. Try again.")
		local c = cards[slot]
		if c then
			pcall(c.update, true)
		end
	end
	for slot, at in pairs(st.pinWait) do
		if now - at > 2.5 then
			st.pinWait[slot] = nil
			local c = cards[slot]
			if c then
				pcall(c.update, true)
			end
		end
	end
	V.cashTick(false)
end

function U.onInput(input, processed)
	if not st.open or os.clock() - st.openedAt < 0.2 then
		return
	end
	local code = input.KeyCode
	if code == Enum.KeyCode.Escape or code == Enum.KeyCode.ButtonB or (code == Enum.KeyCode.B and not processed and UIS:GetFocusedTextBox() == nil) then
		if st.confirm then
			Pop.dismiss()
		else
			TankPanel.close()
		end
	elseif code == Enum.KeyCode.DPadDown or code == Enum.KeyCode.DPadUp or code == Enum.KeyCode.DPadLeft or code == Enum.KeyCode.DPadRight then
		-- first pad press with nothing selected: start on the dialog's button, else the first card
		pcall(function()
			local cur = GuiService.SelectedObject
			if cur == nil or not cur:IsDescendantOf(ui.gui) then
				if ui.popup then
					GuiService.SelectedObject = ui.popup.focus or ui.popup.exit
				else
					local c = cards[1]
					GuiService.SelectedObject = (c and c.action and c.action.Parent and c.action.Parent.Visible) and c.action or ui.closeBtn
				end
			end
		end)
	end
end

function U.show(gui, on)
	if gui == nil then
		return
	end
	if gui:IsA("LayerCollector") then
		gui.Enabled = on
	else
		gui.Visible = on
	end
end

function U.blur(on)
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
			ui.blur = new("BlurEffect", { Name = "TankPanelBlur", Size = 10 }, cam)
		end
	end)
end

function U.connect()
	local conns = ui.conns
	local function relayout()
		st.layoutGen = (st.layoutGen or 0) + 1
		local gen = st.layoutGen
		task.delay(0.15, function()
			if gen ~= st.layoutGen or not ui.gui or not st.open then
				return
			end
			V.refresh(false) -- another screen size is another structure: the board is rebuilt
		end)
	end
	conns[#conns + 1] = ui.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
	conns[#conns + 1] = UIS.InputBegan:Connect(function(input, processed)
		local ok, err = pcall(U.onInput, input, processed)
		if not ok then
			warn("[TankPanel] input failed: " .. tostring(err))
		end
	end)
	conns[#conns + 1] = RunService.RenderStepped:Connect(function(dt)
		local ok, err = pcall(U.step, dt)
		if not ok and not st.stepWarned then
			st.stepWarned = true
			warn("[TankPanel] frame update failed: " .. tostring(err))
		end
	end)
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
local function setOptions(o)
	if type(o) ~= "table" then
		return
	end
	opt.remotes, opt.fire, opt.money, opt.sfx, opt.pin, opt.decide, opt.cashNow = o.remotes, o.fire, o.money, o.sfx, o.pin, o.decide, o.cashNow
	opt.stayOpen = o.stayOpen == true
	if o.reducedMotion ~= nil then
		TankPanel.reducedMotion = o.reducedMotion == true
	end
end

function TankPanel.init(o)
	setOptions(o)
	if st.inited then
		return
	end
	local player = Players.LocalPlayer
	if not player then
		return -- not a client (Edit mode uses _preview)
	end
	st.inited = true
	local playerGui = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui", 15)
	if not playerGui then
		st.inited = false -- no PlayerGui (Studio's Edit mode): a later init tries again
		return
	end
	local old = playerGui:FindFirstChild("OceanTank")
	if old then
		old:Destroy()
	end
	local gui = new("ScreenGui", { Name = "OceanTank", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 35, Enabled = false }, nil)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	pcall(function()
		gui.ClipToDeviceSafeArea = false
	end)
	gui.Parent = playerGui
	ui.gui = gui
	U.connect()
end

function TankPanel.isOpen()
	return st.open == true
end

function TankPanel.open(mode)
	if not ui.gui then
		return
	end
	st.mode = (mode == "replace") and "replace" or nil
	if not ui.root or V.structure() ~= st.structure then
		V.build()
	end
	local was = st.open
	st.open = true
	st.closeGen += 1
	U.show(ui.gui, true)
	V.refresh(true)
	if not was then
		st.openedAt = os.clock()
		if ui.grid then
			ui.grid.CanvasPosition = Vector2.new(0, 0)
		end
		pop(ui.boardScale, 0.72, 0.34)
		-- the cards arrive one after the other
		if not still() then
			for n, c in pairs(cards) do
				c.sc.Scale = 0.84
				tween(c.sc, 0.32, { Scale = 1 }, BACK, OUT, 0.05 + math.min(n, 12) * 0.028)
			end
		end
		U.sound("open")
		U.blur(true)
		local c = cards[1]
		U.select((c and c.action and c.action.Parent and c.action.Parent.Visible) and c.action or ui.closeBtn)
	end
	if st.mode == "replace" then
		if ui.grid then
			ui.grid.CanvasPosition = Vector2.new(0, 0)
		end
		if pendingInfo() and ui.headScale then
			pop(ui.headScale, 1.25, 0.4, 1, was and 0 or 0.2)
		elseif st.has then
			U.toast("No catch is waiting right now")
		end
	end
end

function TankPanel.close()
	if not st.open then
		return
	end
	Pop.clear()
	st.confirm = nil
	st.open = false
	st.closeGen += 1
	st.roll = nil
	U.show(ui.gui, false)
	U.sound("close")
	U.blur(false)
	U.select(nil)
end

function TankPanel.setReducedMotion(on)
	TankPanel.reducedMotion = on == true
	if ui.root and st.open then
		stepAnim(0)
	end
end

function TankPanel.setSound(on)
	TankPanel.soundOn = on == true
	if not TankPanel.soundOn then
		for _, s in pairs(ui.sounds) do
			pcall(function()
				s:Stop()
			end)
		end
	end
end

----------------------------------------------------------------------------------------
-- Edit-mode look test (never used by the game): builds the same UI under `parent` from a given
-- snapshot. opts = { size = Vector2, mode, motion = bool, money = fn, fire = fn, pin = fn, decide = fn,
-- images = map key -> id (instead of AssetIds), confirm = { kind, slot } }
----------------------------------------------------------------------------------------
function TankPanel._destroy()
	for _, c in ipairs(ui.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	ui.conns = {}
	U.blur(false)
	if ui.gui then
		ui.gui:Destroy()
	end
	ui.gui = nil
	for name, s in pairs(ui.sounds) do
		pcall(function()
			s:Destroy()
		end)
		ui.sounds[name] = nil
	end
	ui.root, ui.popup, ui.curtain, ui.toast, ui.force, ui.strip, ui.fx, ui.popLayer, ui.grid, ui.headScale = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
	ui.board, ui.panel, ui.panelDrop, ui.light = nil, nil, nil, nil
	ui.preview, ui.inPop = false, false
	table.clear(anim)
	table.clear(dyn)
	table.clear(cards)
	table.clear(ui.taps)
	ui.popNames = {}
	st.open, st.inited, st.snap, st.has, st.req, st.confirm, st.mode, st.structure = false, false, {}, false, nil, nil, nil, ""
	st.pinWait, st.roll, st.flash, st.lastToast, st.lastFx, st.gone = {}, nil, nil, nil, 0, nil
	st.featWait = nil
end

function TankPanel._preview(parent, snap, o)
	o = o or {}
	TankPanel._destroy()
	ui.preview = true
	ui.force = { size = o.size }
	opt.fire = (type(o.fire) == "function") and o.fire or nil
	opt.money, opt.pin, opt.decide, opt.remotes, opt.cashNow, opt.stayOpen = o.money, o.pin, o.decide, nil, nil, false
	if type(o.images) == "table" then
		shared.ids, shared.idsLooked = o.images, true
	end
	TankPanel.reducedMotion = o.motion ~= true
	if parent:IsA("LayerCollector") then
		ui.gui = new("Frame", { Name = "OceanTank", BackgroundTransparency = 1, BorderSizePixel = 0, Size = S(1, 1) }, parent)
	else
		ui.gui = new("ScreenGui", { Name = "OceanTank", IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 85 }, parent)
	end
	U.show(ui.gui, false)
	if type(snap) == "table" then
		TankPanel.setSnapshot(snap)
	end
	TankPanel.open(o.mode)
	if type(o.confirm) == "table" then
		Pop.show(o.confirm.kind, o.confirm.slot)
	end
	TankPanel._step(0)
	return ui.gui
end

function TankPanel._step(dt)
	if st.req and os.clock() - st.req.at > TIMEOUT then
		Net.fail("No answer from the server. Try again.")
	end
	if ui.root then
		stepAnim(dt or 1 / 30)
		V.cashTick(true)
	end
end

-- run a registered tap by name: "close", "card:<slot>" (the action plate), "pin:<slot>",
-- "locked:<n>", and inside a dialog "confirm", "cancel", "pop:x"
function TankPanel._tap(name)
	local fn = ui.taps[name]
	if fn then
		fn()
		return true
	end
	return false
end

function TankPanel._state()
	local names = {}
	for name in pairs(ui.taps) do
		names[#names + 1] = name
	end
	table.sort(names)
	local filled, free, allPinned, cap = tankState()
	return {
		open = st.open, mode = st.mode, has = st.has, cls = st.cls, u = st.u, vw = st.vw, vh = st.vh, W = K.W, H = K.H, px = ui.pxScale,
		cols = K.cols, rows = K.rows, cards = K.cards, cap = cap, locked = lockedCount(), filled = filled, free = free, allPinned = allPinned,
		pending = pendingInfo() ~= nil, headline = pendingInfo() and V.headline() or nil,
		req = st.req and (st.req.kind .. ":" .. tostring(st.req.slot)) or nil, reqAge = st.req and (os.clock() - st.req.at) or nil,
		confirm = st.confirm and (st.confirm.kind .. ":" .. tostring(st.confirm.slot)) or nil, confirmMsg = st.confirm and st.confirm.msg or nil,
		toast = st.lastToast, taps = names, anim = #anim, btnH = K.btnH, gridH = K.gridH, canvasH = K.canvasH, stripH = K.stripH,
	}
end

-- look test: make the request in flight look `seconds` old (to reach the time-out without waiting)
function TankPanel._age(seconds)
	if st.req then
		st.req.at = os.clock() - (tonumber(seconds) or 0)
	end
end

return TankPanel
