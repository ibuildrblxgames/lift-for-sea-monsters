--!nonstrict
-- LIFT THE OCEAN! / BaitShop (client). The owner's Bait Shop (Bait-Market kit), built natively so it
-- looks like Bait-Shop.png: gold scalloped header with the shrimp, the cash pill and the close X,
-- "5 uses per pack", page dots, Bag and Odds, ONE row of food cards (three per page, two on a portrait
-- phone) with arrows / swipe / Left-Right keys / shoulder buttons, the pinned Royal Feast banner, a
-- luck + Aurora Pearl strip, and the item sheet with the itemized odds of all six creatures.
--
-- This module never decides anything. Every number on screen comes from the server:
--   snapshot.baitShop / snapshot.luck / snapshot.aurora / snapshot.coins, `BaitOffer` quotes, the
--   `ShopOffer` reply for the key "feast", and Notices. It never works out a price, a balance, a chance
--   or an outcome, and it never shows something as owned before the server says so. Requests:
--   Shop "baitQuote" id | "baitBuy" { id, key } | "baitEquip" id / false | "feastSet" bool |
--   "buyAurora" | "offer" "feast" | "prompt" "feast".
--
-- API (CONTRACT9)
--   BaitShop.init({ remotes = Remotes, money = function(digitString) -> "$8Qa", sfx = Sfx | nil,
--                   reducedMotion = bool })     optional extras: cashNow = function() -> digit string
--                   (a balance settled by the caller for the header), fire = function(remoteName, ...)
--   BaitShop.open(tab?)        tab = "shop" | "bag" | "odds"
--   BaitShop.close()   BaitShop.isOpen()
--   BaitShop.setSnapshot(snapshot)
--   BaitShop.notice(kind, data)      "Bought" | "Equipped" | "Denied" (others are ignored)
--   BaitShop.offer(id, quote)        the module listens to `BaitOffer` itself; this entry is the same
--                                    handler, for a caller that forwards the event (harmless twice)
--   BaitShop.setReducedMotion(bool)  BaitShop.setSound(bool)
--   BaitShop._preview(parent, snapshot, opts)  BaitShop._step(dt)  BaitShop._tap(name)
--   BaitShop._state()  BaitShop._destroy()       Edit-mode look test only (never used by the game)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

----------------------------------------------------------------------------------------
-- ASSETS: every id of this shop in one place (assets/manifest_bait.json, manifest_lucky.json)
----------------------------------------------------------------------------------------
local ASSET = {
	atlas = 122259461313521, -- Bait-Atlas.png, 1024 x 1024, twelve 256 px cells from the upper left
	feast = 115245959812467, -- 13-royal_feast.png
	-- shared with the Lucky Shop
	cash = 118885341939877, robux = 78512984048914, pearl = 72713807934300, bag = 118250621741900, mystery = 91941643966310,
	scales = 115741918297112, rays = 80687403021171, bits = 131001279138815, studs = 78054431653619,
}
local SOUND = { open = 138505444069083, click = 89600128628705, close = 81077286184247, buy = 92145154841068, equip = 123738514119890 }
-- cells of the Lucky Shop's fx/bits sheet (512 x 512): { x, y, w, h }
local BITS = { star = { 0, 0, 128, 128 }, bubble = { 128, 0, 128, 128 }, glow = { 256, 0, 128, 128 }, arrow = { 384, 0, 128, 128 } }
-- art of the twelve foods, in atlas order. Names, prices, depths, stock: always from the server
-- (the name here is only shown while no snapshot has arrived).
local FOODS = {
	{ id = "bread_bite", name = "Bread Bite", icon = 71805014861531, bg = "ffe98a ffb23a@.5 ff8420", desc = "Crumbs drift out of the cage. Small fish follow the trail." },
	{ id = "reef_shrimp", name = "Reef Shrimp", icon = 87381760535134, bg = "9be8ff 3fb2ff@.5 1c7bef", desc = "Its pink tail flickers between the coral branches." },
	{ id = "kelp_roll", name = "Kelp Roll", icon = 116664415540052, bg = "c4ff86 5fe064@.5 10ae6c", desc = "Kelp keeps the salmon together on the way down." },
	{ id = "glow_rings", name = "Glow Rings", icon = 110909321148830, bg = "e6c0ff a877f5@.5 7038dc", desc = "These squid rings glow violet as the sunlight fades." },
	{ id = "lantern_roe", name = "Lantern Roe", icon = 80083212715643, bg = "fff08a ffc233@.5 ff9410", desc = "Each egg lights up like a tiny lure in the dark." },
	{ id = "crown_claw", name = "Crown Claw", icon = 72969246234438, bg = "ffa0a4 f0506a@.5 b01e58", desc = "Cracked crab shell lets sweet meat scent the sunken streets." },
	{ id = "abyss_tuna", name = "Abyss Tuna", icon = 103959979541715, bg = "7fd0ff 3b7fea@.5 1640c2", desc = "Oily tuna leaves a scent trail that deep hunters follow." },
	{ id = "lava_lobster", name = "Lava Lobster", icon = 89219100316866, bg = "ffbd68 ff6a2c@.5 e83214", desc = "The hot shell keeps the tail steaming past the vents." },
	{ id = "frost_snail", name = "Frost Snail", icon = 109806675344186, bg = "c2fbff 6fb4ff@.5 3668fb", desc = "An ancient ice shell slowly melts to reveal the soft snail." },
	{ id = "trident_sushi", name = "Trident Sushi", icon = 136557594472933, bg = "fff07c f5c13a@.5 d48c18", desc = "Golden salmon flashes like the spires of Atlantis." },
	{ id = "voidberry", name = "Voidberry", icon = 98966517808040, bg = "ddb0ff a35bef@.5 6a1cae", desc = "A ring of purple juice spins around these berries in the dark." },
	{ id = "cosmic_starfruit", name = "Cosmic Starfruit", icon = 91499809894070, bg = "8fe9ff a9b4ff@.35 d99bff@.68 ff8fdc", desc = "Each point releases a different color of glowing nectar." },
}
local FOOD_AT = {}
for i, f in ipairs(FOODS) do
	FOOD_AT[f.id] = i
end
local FEAST_ID = "royal_feast"

local TIER_NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local TINT_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }
local DENIED_TEXT = {
	Busy = "Finish this lift first",
	Gone = "That is not sold any more",
	TooEarly = "One moment, then try again",
	SaveFailed = "Could not save. Nothing was spent.",
	LoadFailed = "Your save is still loading",
	LockLost = "Your save is busy. Nothing was spent.",
	BadArguments = "That did not go through",
	Poor = "Not enough cash", NoCash = "Not enough cash", Broke = "Not enough cash", Cash = "Not enough cash",
	NotEnough = "Not enough cash", Insufficient = "Not enough cash", TooPoor = "Not enough cash", Short = "Not enough cash", NotEnoughCoins = "Not enough cash",
	NoStock = "You have none of that food left", Empty = "You have none of that food left",
	NotOwned = "You do not own that yet", Owned = "You already own that",
}

----------------------------------------------------------------------------------------
-- colours, fonts, small helpers (the Lucky Shop's visual language)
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
	magenta = "fa98ff c766ff@.47 a243ee@.55 8124de", slate = "8a93b6 5a6288@.5 3a4060", head = "ff9500 ffcf2d@.29 fff38b@.65 ffac0b",
	feast = "ee3b9b a636ed@.24 363cdc@.5 028ae7@.7 02cca7@.88 c0f556", teal = "8dfff0 22d6c0@.5 0b9a9c",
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
local BACK, QUAD, LINEAR = Enum.EasingStyle.Back, Enum.EasingStyle.Quad, Enum.EasingStyle.Linear
local OUT, IN = Enum.EasingDirection.Out, Enum.EasingDirection.In
local clamp, floor, sin, cos, PI = math.clamp, math.floor, math.sin, math.cos, math.pi

local BaitShop = {}
BaitShop.reducedMotion = false
BaitShop.soundOn = true

local opt = { remotes = nil, money = nil, sfx = nil, cashNow = nil, fire = nil }
local ui = { gui = nil, root = nil, conns = {}, sounds = {}, taps = {}, popNames = {}, inPop = false, preview = false, force = nil, shadowOf = setmetatable({}, { __mode = "k" }) }
local st = {
	snap = {}, open = false, cls = "wide", u = 1, vw = 1600, vh = 1010, page = 1, count = 3, first = 1,
	popup = nil, popupArg = nil, perfect = false, confirm = nil, oddsId = nil,
	quotes = {}, -- id -> { state = "wait" | "ok" | "none", data = quote, at = clock, prev = older quote }
	feastOffer = nil, -- { state, data, at }: the ShopOffer reply for "feast" (live Robux price)
	pending = nil, -- { kind, id, value, at, stock }: one request in flight; buttons are off meanwhile
	blockedUntil = 0, -- an `Unavailable` (policy) denial: purchases show as unavailable for a while
	clock = 0, toastGen = 0, sig = "", ctx = "", openedAt = -10, swallowTap = 0, lastBought = nil, inited = false, cashText = "", cashAt = 0,
}
local anim = {} -- animated things { kind, obj, ..., page = carousel page or nil }
local dyn = {} -- board updaters, run when the snapshot signature changes
local cards = {} -- index -> card record
local K = {} -- layout constants of the current class
local U, V, Pop, FX, Net = {}, {}, {}, {}, {}
local drag = nil

local function num(v, default)
	if type(v) == "number" and v == v then
		return v
	end
	return default
end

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

local function fmtMult(m)
	return trimNum(num(m, 0), 2)
end

-- up to eight decimals, trailing zeros dropped (60%, 21.81818182%, 0.00917431%)
local function fmtPct(p)
	p = num(p, nil)
	if p == nil then
		return "-"
	end
	if p > 0 and p < 0.000000005 then
		return "<0.00000001%" -- a positive chance is never shown as zero
	end
	return trimNum(p, 8) .. "%"
end

local function fmtPct2(p)
	p = num(p, nil)
	return p and (string.format("%.2f", p) .. "%") or "-"
end

local function still()
	return BaitShop.reducedMotion == true
end

-- cash text through the caller's formatter (display only). Without one: the shared Cash.short, else
-- the plain digits.
local cashModule, cashLooked = nil, false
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
	if cashModule then
		local ok, text = pcall(cashModule.short, tostring(s))
		if ok and type(text) == "string" then
			return text
		end
	end
	return "$" .. tostring(s)
end

-- creature portraits for the odds rows: the game's shared AssetIds ("creature/<Catalog id>"), optional
local assetIds, assetLooked = nil, false
local function creatureImage(id)
	if not assetLooked then
		assetLooked = true
		pcall(function()
			local ocean = ReplicatedStorage:FindFirstChild("Ocean")
			local m = ocean and ocean:FindFirstChild("AssetIds")
			if m then
				local mod = require(m)
				if type(mod) == "table" and type(mod.images) == "table" then
					assetIds = mod.images
				end
			end
		end)
	end
	local v = assetIds and id and assetIds["creature/" .. tostring(id)]
	return type(v) == "string" and v or ""
end

----------------------------------------------------------------------------------------
-- snapshot readers: every field may be missing; nothing here assumes one
----------------------------------------------------------------------------------------
local function shopData()
	local b = st.snap.baitShop
	return type(b) == "table" and b or nil
end

-- the server's record of a food ({ id, index, name, biome, zone, depth, price, bonus, uses, unlocked,
-- stock }) or nil
local function itemData(id)
	local b = shopData()
	if b and type(b.items) == "table" then
		for _, it in ipairs(b.items) do
			if type(it) == "table" and it.id == id then
				return it
			end
		end
	end
	return nil
end

local function foodName(id)
	local it = itemData(id)
	if it and type(it.name) == "string" then
		return it.name
	end
	local i = FOOD_AT[id]
	return i and FOODS[i].name or tostring(id)
end

local function stockOf(id)
	local it = itemData(id)
	return it and math.max(0, floor(num(it.stock, 0))) or 0
end

local function equippedId()
	local b = shopData()
	local id = b and b.equipped
	return (type(id) == "string" and FOOD_AT[id]) and id or nil
end

local function feastData()
	local b = shopData()
	local f = b and b.feast
	return type(f) == "table" and f or {}
end

-- may paid-odds items be bought and used? false while the server says no (policy), while a policy
-- denial is fresh, or while there is no shop data at all
local function eligible()
	local b = shopData()
	if not b or b.eligible == false then
		return false
	end
	return os.clock() >= st.blockedUntil
end

local function luckData()
	local l = st.snap.luck
	return type(l) == "table" and l or {}
end

local function auroraData()
	local a = st.snap.aurora
	return type(a) == "table" and a or nil
end

local function cashNowText()
	local fn = opt.cashNow
	if type(fn) == "function" then
		local ok, s = pcall(fn)
		if ok and type(s) == "string" and s ~= "" then
			return money(s)
		end
	end
	local c = st.snap.coins
	if type(c) == "string" or type(c) == "number" then
		return money(c)
	end
	return "-"
end

-- "Base 2x" / "Aurora 5x" + " · Feast 2x": the modifiers of the next manual slam, as the server sent them
local function setupText()
	local l = luckData()
	local a = auroraData()
	local base = num(l.base, nil)
	if not base then
		return ""
	end
	local text = ((a and a.owned == true) and "Aurora " or "Base ") .. fmtMult(base) .. "×"
	local eq = equippedId()
	if eq and num(l.bonus, 0) > 0 then
		text = text .. "  •  " .. foodName(eq) .. " +" .. fmtMult(l.bonus)
	end
	if l.feast == true then
		text = text .. "  •  Feast 2×"
	end
	return text
end

-- everything the board depends on, as one string: updaters only run when it changes
local function signature()
	local b = shopData()
	local p = { tostring(b ~= nil), tostring(eligible()), tostring(equippedId()), tostring(b and b.portions), tostring(b and b.bestLanded) }
	local f = feastData()
	p[#p + 1] = tostring(f.on) .. tostring(f.owned) .. tostring(f.configured) .. tostring(f.robux)
	for _, food in ipairs(FOODS) do
		local it = itemData(food.id)
		p[#p + 1] = it and (tostring(it.unlocked) .. tostring(it.stock) .. tostring(it.price) .. tostring(it.name) .. tostring(it.bonus) .. tostring(it.depth)) or "-"
	end
	local l = luckData()
	p[#p + 1] = tostring(l.base) .. "/" .. tostring(l.bonus) .. "/" .. tostring(l.feast) .. "/" .. tostring(l.normal) .. "/" .. tostring(l.perfect)
	local a = auroraData()
	p[#p + 1] = a and (tostring(a.owned) .. tostring(a.price)) or "-"
	p[#p + 1] = tostring(st.pending and st.pending.kind) .. tostring(st.pending and st.pending.id)
	return table.concat(p, "|")
end

-- what a quote depends on (loadout, base luck, catch zone): when it changes, open sheets ask again
local function context()
	local l = luckData()
	local z = st.snap.zone
	local f = feastData()
	return table.concat({ tostring(equippedId()), tostring(f.on), tostring(f.owned), tostring(l.base), tostring(l.normal), tostring(type(z) == "table" and z.index or st.snap.fishDepth) }, "|")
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
-- shadow), wrap, rich, fit (false = fixed size), z, name, font, ink, rot }. Shrinks to its box by default.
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
		-- the twin underneath is the hard drop shadow; the visible label rides on it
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

-- a food picture: its cell of the atlas (small uses) or the single 512 px icon (big uses)
local function foodImg(parent, id, x, y, d, big, props)
	local i = FOOD_AT[id]
	if not i then
		return img(parent, (id == FEAST_ID) and ASSET.feast or "", x, y, d, d, props)
	end
	if big then
		return img(parent, FOODS[i].icon, x, y, d, d, props)
	end
	local pic = img(parent, ASSET.atlas, x, y, d, d, props)
	pic.ImageRectOffset = Vector2.new(((i - 1) % 4) * 256, floor((i - 1) / 4) * 256)
	pic.ImageRectSize = Vector2.new(256, 256)
	return pic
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

-- The mockup's glossy button / plate: rounded box, dark border, gradient, top highlight, bottom shade,
-- faint inner ring, hard drop shadow, stud dots and a diagonal shine.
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

-- price plate / button: [cash | robux icon] + amount, or a plain word.
--   U.setPrice(f, mode, text, prefix)   modes: "cash" "robux" (icon + text)  "word" "off" "equip" "warn"
local function pricePlate(parent, o, size)
	o.bg = o.bg or BG.fresh
	local f = face(parent, o)
	f.baseBg = o.bg
	f.size = size or 39
	local icon = math.min(f.h * 0.78, f.size * 1.3)
	f.iconW = icon
	f.row = fr(f.body, 0, 0, nil, nil, { Name = "Row", Size = P(1, 0, 1, -4), ZIndex = 4 })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, f.size * 0.16), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center }, f.row)
	f.pre = txt(f.row, { name = "Pre", s = f.size, w = 10, h = f.h - 6, fit = false, sh = true })
	local preOuter = outerOf(f.pre)
	preOuter.AutomaticSize = Enum.AutomaticSize.X
	preOuter.Size = O(0, f.h - 6)
	preOuter.LayoutOrder = 1
	preOuter.Visible = false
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

function U.setPrice(f, mode, text, prefix)
	local key = mode .. "|" .. tostring(text) .. "|" .. tostring(prefix)
	if f.key == key then
		return
	end
	f.key = key
	local priced = mode == "robux" or mode == "cash" or mode == "locked"
	f.row.Visible = priced
	outerOf(f.word).Visible = not priced
	if priced then
		f.icon.Image = rbx(mode == "robux" and ASSET.robux or ASSET.cash)
		f.icon.ImageTransparency = mode == "locked" and 0.35 or 0
		setT(f.text, tostring(text))
		f.text.TextColor3 = mode == "locked" and H("d5daf0") or WHITE
		f.preOuter.Visible = prefix ~= nil
		if prefix then
			setT(f.pre, prefix)
		end
		-- a long amount gets smaller type, so the row stays inside a narrow plate
		local chars = #tostring(text) + (prefix and (#prefix + 1) or 0)
		local size = math.max(8, math.min(f.size, floor((f.w - 24 - f.iconW - f.size * 0.32) / (math.max(1, chars) * 0.6))))
		for _, l in ipairs({ f.text, outerOf(f.text), f.pre, outerOf(f.pre) }) do
			l.TextSize = size
		end
		f.grad.Color = cseq(mode == "locked" and BG.slate or f.baseBg)
	else
		setT(f.word, tostring(text))
		f.word.TextColor3 = mode == "off" and H("d5daf0") or WHITE
		f.grad.Color = cseq(mode == "off" and BG.slate or (mode == "equip" and BG.fresh or (mode == "warn" and BG.hot or (mode == "gold" and BG.gum or BG.blue))))
	end
end

-- a four-leaf clover drawn from circles (the "+N Luck" mark of the cards)
function U.clover(parent, cx, cy, d, z)
	local f = fr(parent, cx, cy, d, d, { Name = "Clover", AnchorPoint = VC, ZIndex = z or 4 })
	local leaf = d * 0.56
	local off = d * 0.21
	for pass = 1, 2 do
		for k = 0, 3 do
			local ax, ay = (k % 2 == 0) and -1 or 1, (k < 2) and -1 or 1
			local size = leaf + (pass == 1 and d * 0.14 or 0)
			local c = box(f, d / 2 + ax * off, d / 2 + ay * off, size, size, pass == 1 and INK or H("5cf04a"), nil, 0, { AnchorPoint = VC, ZIndex = pass })
			corner(c)
			if pass == 2 then
				grad(c, 90, "9dff6a 2fc92c")
			end
		end
	end
	return f
end

-- a padlock drawn from boxes (locked foods)
function U.lock(parent, cx, cy, d, z)
	local f = fr(parent, cx, cy, d, d, { Name = "Lock", AnchorPoint = VC, ZIndex = z or 6 })
	local ring = fr(f, d * 0.24, d * 0.02, d * 0.52, d * 0.62, { Name = "Shackle" })
	corner(ring, d * 0.26)
	stroke(ring, d * 0.13, H("e9f1ff"))
	local ringInk = fr(f, d * 0.24 - 3, d * 0.02 - 3, d * 0.52 + 6, d * 0.62 + 6, { Name = "ShackleInk", ZIndex = 0 })
	corner(ringInk, d * 0.26 + 3)
	stroke(ringInk, d * 0.13 + 6, INK)
	local body = box(f, d * 0.1, d * 0.42, d * 0.8, d * 0.56, WHITE, d * 0.13, 0, { Name = "Body", ZIndex = 2 })
	grad(body, 90, "ffe66a ffb21c@.55 f08a05")
	stroke(body, math.max(3, d * 0.055), INK)
	local hole = box(body, d * 0.4, d * 0.2, d * 0.14, d * 0.14, INK, nil, 0, { AnchorPoint = VC, ZIndex = 3 })
	corner(hole)
	box(body, d * 0.4, d * 0.31, d * 0.06, d * 0.16, INK, 2, 0, { AnchorPoint = VC, ZIndex = 3 })
	return f
end

-- a dark pill with a gold ring and a short text
function U.pill(parent, x, y, w, h, text, size, o)
	o = o or {}
	local f = box(parent, x, y, w, h, o.color and H(o.color) or H("0f1942"), o.r or h / 2, o.alpha or 0.04, { Name = o.name or "Pill", ZIndex = o.z or 6, Rotation = o.rot or 0 })
	if o.bg then
		f.BackgroundColor3 = WHITE
		grad(f, 90, o.bg)
	end
	stroke(f, o.b or 3, o.ring and H(o.ring) or H("ffeb83"))
	local l = txt(f, { t = text, s = size, c = o.c, x = 8, y = 0, w = w - 16, h = h - 2, z = (o.z or 6) + 1, st = o.st })
	return f, l
end

----------------------------------------------------------------------------------------
-- sound (the Lucky Shop's cues: open, click, close, buy, equip), toast
----------------------------------------------------------------------------------------
function U.sound(name)
	if not BaitShop.soundOn or ui.preview then
		return
	end
	local sfx = opt.sfx
	if type(sfx) == "table" and sfx.enabled == false then
		return -- the game's own sound switch is off
	end
	local id = SOUND[name]
	if not id then
		-- not one of the shop's cues: the game's helper, when it knows the name ("deny")
		if type(sfx) == "table" and type(sfx.play) == "function" then
			pcall(sfx.play, name)
		end
		return
	end
	pcall(function()
		local s = ui.sounds[name]
		if not s or s.Parent == nil then
			s = new("Sound", { Name = "BaitShop_" .. name, SoundId = "rbxassetid://" .. id, Volume = name == "click" and 0.28 or 0.45 }, SoundService)
			ui.sounds[name] = s
		end
		s.TimePosition = 0
		s:Play()
	end)
end

function U.toast(text)
	if not (st.open and ui.toast and ui.toast.Parent) then
		return
	end
	st.toastGen += 1
	local gen = st.toastGen
	ui.toastLabel.Text = text
	ui.toast.Size = O(math.min(st.vw * 0.92, #text * 17 + 70), K.tall and 76 or 66)
	ui.toast.Visible = true
	pop(ui.toastScale, 0.8, 0.22)
	task.delay(2.4, function()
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
			warn("[BaitShop] " .. tostring(err))
		end
	end
	if name then
		ui.taps[name] = run
		if ui.inPop then
			ui.popNames[name] = true -- a dialog's button: forgotten with the dialog
		end
	end
	btn.Activated:Connect(function()
		if os.clock() < st.swallowTap or (drag and drag.moved > 14) then
			return -- that was a swipe, not a tap
		end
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
-- animated decoration: one loop moves everything (30 Hz); reduced motion freezes it
----------------------------------------------------------------------------------------
local function animate(rec)
	anim[#anim + 1] = rec
	return rec
end

-- slow turning light rays behind an icon
function U.rays(parent, cx, cy, size, alpha, page, z)
	local r = img(parent, ASSET.rays, cx, cy, size, size, { Name = "Rays", AnchorPoint = VC, ImageTransparency = 1 - (alpha or 1), ZIndex = z or 1 })
	animate({ kind = "spin", obj = r, period = 28, page = page })
	return r
end

-- gentle float: y in +-amp (fraction of height), rotation between r0 and r1
function U.float(obj, period, amp, r0, r1, lag, page)
	animate({ kind = "float", obj = obj, period = period, amp = amp * obj.Size.Y.Offset, r0 = r0, r1 = r1, lag = lag or 0, base = obj.Position, page = page })
end

-- twinkling four-point stars at fixed spots: list = { { x, y, size }, ... } in the parent's units
function U.twinkles(parent, list, page, z, seed)
	local tints = { WHITE, H("fffaa1"), H("98fbff") }
	for i, s in ipairs(list) do
		local star = bit(parent, "star", s[1], s[2], s[3], s[3], { AnchorPoint = VC, ImageColor3 = tints[(i + (seed or 0)) % 3 + 1], ZIndex = z or 3 })
		animate({ kind = "twink", obj = star, base = s[3], life = 0.9 + ((i + (seed or 0)) * 0.47) % 1.3, when = (i + (seed or 0)) * 0.61, page = page })
	end
end

-- a soft diagonal glint that crosses a plate now and then ("one slow glint")
function U.glint(body, inset, radius, period, when, page)
	local g = box(body, inset, inset, nil, nil, WHITE, radius, 0, { Name = "Glint", Size = P(1, -2 * inset, 1, -2 * inset), ZIndex = 3 })
	local gr = new("UIGradient", { Rotation = 24, Transparency = GLINT, Offset = Vector2.new(-1.2, 0) }, g)
	animate({ kind = "sweep", obj = gr, period = period or 5.2, when = when or 0, page = page })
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
		elseif a.page == nil or a.page == st.page then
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
					o.ImageTransparency = 0.25
					o.Size = O(a.base * 0.8, a.base * 0.8)
					o.Rotation = 0
				else
					local k = 0.5 - 0.5 * cos((t + a.when) / a.life * PI)
					o.ImageTransparency = 1 - (0.2 + 0.8 * k)
					local sz = a.base * (0.5 + 0.6 * k)
					o.Size = O(sz, sz)
					o.Rotation = -12 + 30 * k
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
-- layout classes, in design units `u`
--   wide  (desktop, tablet landscape)    u = min(W / 1600, H / 1010)   three cards
--   short (phone landscape, H <= 560)    u = min(W / 1600, H / 760)    three cards, Bag / Odds in the header
--   tall  (portrait, W / H < 1.19)       u = min(W / 700, H / 1100)    two cards
-- Every touch target is at least 44 px at 390 x 844, 844 x 390 and 1024 x 768.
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
		cls, u = "short", math.min(w / 1600, h / 760)
	else
		cls, u = "wide", math.min(w / 1600, h / 1010)
	end
	return cls, u, w / u, h / u
end

local function setSizes()
	local tall, short = st.cls == "tall", st.cls == "short"
	K.tall, K.short = tall, short
	K.count = tall and 2 or 3
	K.W = tall and 660 or (short and 1480 or 1320)
	K.headH = tall and 112 or (short and 106 or 108)
	K.headOver = tall and 12 or 18
	K.btnH = tall and 84 or (short and 88 or 72) -- the smallest touch target of this class
	K.inset = tall and 20 or 40
	K.subY = tall and 126 or 124
	K.cardY = tall and 224 or (short and 120 or 208)
	K.cardH = tall and 352 or (short and 296 or 372)
	K.gutter = tall and 50 or (short and 56 or 40)
	K.gap = tall and 16 or (short and 26 or 28)
	K.dotsY = tall and (K.cardY + K.cardH + 14) or (short and (K.cardY + K.cardH + 12) or (K.subY + 26))
	K.bannerY = tall and (K.dotsY + 34) or (short and (K.dotsY + 30) or (K.cardY + K.cardH + 20))
	K.bannerH = tall and 264 or (short and 152 or 206)
	K.stripY = K.bannerY + K.bannerH + 12
	K.stripH = tall and 168 or (short and 96 or 80)
	K.H = K.stripY + K.stripH + 16
	K.popW = tall and math.min(668, st.vw - 24) or math.min(1080, st.vw - 60)
	K.popSmall = tall and math.min(640, st.vw - 24) or 760
	K.popMaxH = st.vh * (tall and 0.94 or 0.95)
end

----------------------------------------------------------------------------------------
-- requests. One at a time: while `st.pending` is set every action button is off.
----------------------------------------------------------------------------------------
local shopRemote = nil
function Net.remote(name)
	local r = opt.remotes
	if type(r) ~= "table" then
		return nil
	end
	local ev = nil
	if type(r.find) == "function" then
		local ok, e = pcall(r.find, name)
		if ok then
			ev = e
		end
	end
	if ev == nil and type(r.get) == "function" then
		local ok, e = pcall(r.get, name)
		if ok then
			ev = e
		end
	end
	return (typeof(ev) == "Instance" and ev:IsA("RemoteEvent")) and ev or nil
end

function Net.send(action, value)
	if type(opt.fire) == "function" then
		local ok, err = pcall(opt.fire, "Shop", action, value)
		if not ok then
			warn("[BaitShop] fire failed: " .. tostring(err))
		end
		return ok
	end
	if ui.preview then
		return false
	end
	if not (shopRemote and shopRemote.Parent) then
		shopRemote = Net.remote("Shop")
	end
	if not shopRemote then
		return false
	end
	local ok, err = pcall(function()
		shopRemote:FireServer(action, value)
	end)
	if not ok then
		warn("[BaitShop] Shop " .. tostring(action) .. " failed: " .. tostring(err))
	end
	return ok
end

-- listen to BaitOffer (quotes) and ShopOffer (the "feast" pass offer). Tried again on every open, so
-- a server that creates BaitOffer late is still heard.
function Net.listen()
	if ui.preview then
		return
	end
	if not ui.offerConn then
		local ev = nil
		local r = opt.remotes
		if type(r) == "table" and type(r.find) == "function" then
			local ok, e = pcall(r.find, "BaitOffer")
			ev = ok and e or nil
		end
		if typeof(ev) == "Instance" and ev:IsA("RemoteEvent") then
			ui.offerConn = ev.OnClientEvent:Connect(function(id, quote)
				local ok, err = pcall(BaitShop.offer, id, quote)
				if not ok then
					warn("[BaitShop] offer failed: " .. tostring(err))
				end
			end)
		end
	end
	if not ui.passConn then
		local ev = nil
		local r = opt.remotes
		if type(r) == "table" and type(r.find) == "function" then
			local ok, e = pcall(r.find, "ShopOffer")
			ev = ok and e or nil
		end
		if typeof(ev) == "Instance" and ev:IsA("RemoteEvent") then
			ui.passConn = ev.OnClientEvent:Connect(function(key, offer)
				if key == "feast" then
					pcall(Net.feastOffer, offer)
				end
			end)
		end
	end
end

function Net.feastOffer(offer)
	if type(offer) == "table" then
		st.feastOffer = { state = "ok", data = offer, at = os.clock() }
	else
		st.feastOffer = { state = "none", at = os.clock() }
	end
	if st.open and st.popup == "feast" then
		Pop.reshow()
	end
end

-- ask the server for a quote (the itemized odds, the exact price and the offer key)
function Net.quote(id)
	local old = st.quotes[id]
	local q = { state = "wait", at = os.clock(), prev = old and (old.data or old.prev) or nil }
	st.quotes[id] = q
	Net.listen()
	Net.send("baitQuote", id)
	task.delay(8, function()
		if st.quotes[id] == q and q.state == "wait" then
			q.state = "none"
			q.reason = "timeout"
			if st.open and Pop.uses(id) then
				Pop.reshow()
			end
		end
	end)
	return q
end

-- the quote to draw for an id: the fresh one, or the previous one while a new one is on its way
function Net.quoteData(id)
	local q = st.quotes[id]
	if not q then
		return nil, "none"
	end
	if q.state == "ok" then
		return q.data, "ok"
	end
	return q.prev, q.state
end

-- send an action and wait for the server's word (a Notice or a snapshot that shows it)
function Net.request(kind, action, value, id)
	if st.pending then
		return false
	end
	local p = { kind = kind, id = id, value = value, at = os.clock(), stock = id and stockOf(id) or 0 }
	st.pending = p
	local sent = Net.send(action, value)
	if not sent and not ui.preview then
		st.pending = nil
		U.toast("The shop is not connected yet")
		return false
	end
	V.refresh(true)
	Pop.reshow()
	task.delay(8, function()
		if st.pending == p then
			st.pending = nil
			U.toast("No answer yet. Please try again.")
			V.refresh(true)
			if kind == "buy" and id then
				Net.quote(id) -- the old key may be spent or expired
			end
			Pop.reshow()
		end
	end)
	return true
end

function Net.settle()
	if st.pending then
		st.pending = nil
		V.refresh(true)
	end
end

----------------------------------------------------------------------------------------
-- effects: coin burst, count-up, equip sweep
----------------------------------------------------------------------------------------
-- coins and stars fly up from a point (design units) and fall away: a confirmed purchase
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

-- a number label counts from one server value to the next (display only)
function FX.count(label, from, to, suffix, seconds)
	suffix = suffix or ""
	if still() or from == to or not label or not label.Parent then
		setT(label, tostring(to) .. suffix)
		return
	end
	local t0 = os.clock()
	animate({ kind = "fn", obj = label, fn = function()
		local k = math.min(1, (os.clock() - t0) / (seconds or 0.75))
		local e = 1 - (1 - k) * (1 - k)
		setT(label, tostring(floor(from + (to - from) * e + 0.5)) .. suffix)
		return k >= 1
	end })
end

-- a bright band crosses a plate once (equip), with a small hop of its scale
function FX.sweep(band, gradient, sc)
	if still() or not band or not band.Parent then
		return
	end
	band.Visible = true
	gradient.Offset = Vector2.new(-1.2, 0)
	tween(gradient, 0.55, { Offset = Vector2.new(1.2, 0) }, QUAD, OUT)
	if sc then
		sc.Scale = 1.08
		tween(sc, 0.5, { Scale = 1 }, BACK, OUT)
	end
	task.delay(0.62, function()
		if band.Parent then
			band.Visible = false
		end
	end)
end

function FX.band(body, inset, radius, z)
	local band = box(body, inset, inset, nil, nil, WHITE, radius, 0, { Name = "Sweep", Size = P(1, -2 * inset, 1, -2 * inset), ZIndex = z or 8, Visible = false })
	local g = new("UIGradient", { Rotation = 24, Transparency = nseq({ 0, 1, 0.33, 1, 0.5, 0.2, 0.67, 1, 1, 1 }), Offset = Vector2.new(-1.2, 0) }, band)
	return band, g
end

----------------------------------------------------------------------------------------
-- the board: header, sub row, cards, arrows, dots, Royal Feast banner, luck / Aurora strip
----------------------------------------------------------------------------------------
function V.pages()
	return math.max(1, math.ceil(#FOODS / K.count))
end

function V.cashTick(force)
	local now = os.clock()
	if not force and now - st.cashAt < 0.25 then
		return
	end
	st.cashAt = now
	local text = cashNowText()
	if ui.cashLabel and ui.cashLabel.Parent and (force or text ~= st.cashText) then
		st.cashText = text
		setT(ui.cashLabel, text)
		local p = ui.popup
		if p and p.cashLabel and p.cashLabel.Parent then
			setT(p.cashLabel, p.cashPrefix .. text) -- the "Your cash" line of an open sheet
		end
	end
end

function V.bagButton(parent, x, y, w, h, z)
	local b = textButton(parent, { name = "Bag", x = x, y = y, w = w, h = h, bg = BG.blue, z = z }, "Bag", K.tall and 36 or 34)
	local pad = h * 0.86
	local outer = outerOf(b.label)
	outer.Position = O(pad, 0)
	outer.Size = O(w - pad - 12, h - 4)
	img(b.f, ASSET.bag, -h * 0.16, -h * 0.14, h * 1.08, h * 1.08, { Rotation = -8, ZIndex = 5 })
	U.onTap(b.body, function()
		Pop.show("bag")
	end, "bag")
	ui.bagBtn = b.body
	return b
end

function V.oddsButton(parent, x, y, w, h, z)
	local b = textButton(parent, { name = "Odds", x = x, y = y, w = w, h = h, bg = BG.magenta, z = z }, "Odds", K.tall and 36 or 34)
	U.onTap(b.body, function()
		Pop.show("odds")
	end, "odds")
	return b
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
	-- the shrimp and the title
	local sd = tall and 122 or 150
	local shrimp = foodImg(c, "reef_shrimp", tall and -8 or 2, tall and -16 or -27, sd, true, { Rotation = -8, ZIndex = 6 })
	U.float(shrimp, 3.1, 0.018, -10, -6, 0, nil)
	txt(c, { t = "Bait Shop", s = tall and 50 or 66, c = H("fffef1"), x = tall and 112 or 164, y = 0, w = tall and 226 or 330, h = hh - 6, ax = "L", sh = true, z = 6 })
	-- close
	local xw, xh = tall and 86 or (short and 90 or 80), tall and 84 or (short and 88 or 76)
	local close = textButton(c, { name = "Close", x = hw - 14 - xw, y = (hh - xh) / 2 - 1, w = xw, h = xh, bg = BG.hot, z = 6 }, "X", tall and 42 or 44)
	U.onTap(close.body, function()
		BaitShop.close()
	end, "close", true)
	ui.closeBtn = close.body
	-- the cash pill: the real balance from the server, through the caller's formatter
	local ww, wh = tall and 204 or 256, tall and 62 or 62
	local wx = hw - 14 - xw - 14 - ww
	local wallet = box(c, wx, (hh - wh) / 2 - 2, ww, wh, WHITE, 18, 0.08, { Name = "Wallet", ZIndex = 6 })
	grad(wallet, 90, "432141 1c142b")
	stroke(wallet, 2.5, INK)
	local ic = tall and 66 or 74
	img(wallet, ASSET.cash, -12, (wh - ic) / 2 - 1, ic, ic, { ZIndex = 7 })
	ui.cashLabel = txt(wallet, { name = "Amount", t = "-", s = tall and 32 or 37, c = H("83ff42"), x = ic - 12, y = 0, w = ww - ic - 2, h = wh - 3, sh = true, z = 7 })
	if short then
		local ox = wx - 16 - 134
		V.oddsButton(c, ox, (hh - K.btnH) / 2 - 1, 134, K.btnH, 6)
		V.bagButton(c, ox - 14 - 178, (hh - K.btnH) / 2 - 1, 178, K.btnH, 6)
	end
end

function V.subRow(board)
	local tall = K.tall
	local label
	if K.short then
		label = txt(board, { name = "Uses", t = "", s = 24, c = H("c4f7ff"), x = K.W - K.gutter - 324, y = K.dotsY - 4, w = 320, h = 30, ax = "R", z = 4 })
	else
		local y, h = K.subY, K.btnH
		label = txt(board, { name = "Uses", t = "", s = tall and 27 or 33, x = K.inset + 2, y = y, w = tall and 286 or 400, h = h, ax = "L", sh = true, z = 4 })
		local ow = tall and 138 or 134
		local bw = tall and 172 or 170
		V.oddsButton(board, K.W - K.inset - ow, y, ow, h, 4)
		V.bagButton(board, K.W - K.inset - ow - 14 - bw, y, bw, h, 4)
	end
	dyn[#dyn + 1] = function()
		local it = itemData(FOODS[1].id)
		setT(label, fmtMult(num(it and it.uses, 5)) .. " uses per pack")
	end
end

function V.dots(board)
	local pages = V.pages()
	local f = fr(board, K.W / 2, K.dotsY, pages * 38, 26, { AnchorPoint = Vector2.new(0.5, 0), Name = "Dots", ZIndex = 4 })
	ui.dots = {}
	for j = 1, pages do
		local d = box(f, (j - 1) * 38 + 19, 13, 20, 20, H("7d93b8"), nil, 0, { AnchorPoint = VC, Name = "Dot" .. j })
		corner(d)
		stroke(d, 3, INK)
		ui.dots[j] = d
	end
end

function V.litDots()
	for j, d in ipairs(ui.dots or {}) do
		local on = j == st.page
		d.BackgroundColor3 = on and H("ffd84c") or H("7d93b8")
		d.Size = on and O(27, 27) or O(20, 20)
	end
end

-- one food card: the whole card is the button (it opens the item sheet; nothing is bought by a tap)
function V.card(strip, i, food, x, y, w, h, page)
	local holder = fr(strip, x + w / 2, y + h / 2, w, h, { Name = food.id, AnchorPoint = VC, ZIndex = 2 })
	local sc = new("UIScale", nil, holder)
	box(holder, 0, 6, nil, nil, H("050414"), 22, 0.55, { Name = "Drop" })
	local body = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2 }, holder)
	corner(body, 22)
	grad(body, 73, food.bg)
	stroke(body, 5, INK)
	dots(body, 5, 17, 30, 0.5)
	local ring = fr(body, 5, 5, nil, nil, { Name = "Ring", Size = P(1, -10, 1, -10), ZIndex = 2 })
	corner(ring, 17)
	stroke(ring, 3.5, WHITE, 0.45)
	local d = math.min(w * 0.64, h * 0.53)
	local cx, cy = w / 2, h * 0.415
	bit(body, "glow", cx, cy, d * 1.55, d * 1.55, { AnchorPoint = VC, ImageTransparency = 0.4, ZIndex = 1 })
	U.rays(body, cx, cy, d * 1.8, 0.62, page, 1)
	local pic = foodImg(body, food.id, cx - d / 2, cy - d / 2, d, true, { ZIndex = 3 })
	U.float(pic, 3.4, 0.022, -1.5, 1.5, i * 0.8, page)
	U.twinkles(body, { { w * 0.13, h * 0.29, 28 }, { w * 0.87, h * 0.25, 32 }, { w * 0.83, h * 0.55, 24 }, { w * 0.15, h * 0.53, 22 } }, page, 4, i)
	local title = txt(body, { name = "Title", t = food.name, s = K.tall and 34 or 40, x = 12, y = h * 0.035, w = w - 24, h = h * 0.125, sh = true, z = 6 })
	-- clover + "+N Luck"
	local ly, lh = h * 0.655, h * 0.1
	local row = fr(body, 0, ly, w, lh, { Name = "LuckRow", ZIndex = 4 })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder }, row)
	local cl = fr(row, 0, 0, lh * 0.92, lh * 0.92, { Name = "Mark", LayoutOrder = 1 })
	U.clover(cl, lh * 0.46, lh * 0.46, lh * 0.84, 1)
	local luck = txt(row, { name = "Luck", t = "", s = math.min(36, lh * 0.95), c = H("fff36b"), w = 10, h = lh, fit = false, sh = true })
	local luckOuter = outerOf(luck)
	luckOuter.AutomaticSize = Enum.AutomaticSize.X
	luckOuter.Size = O(0, lh)
	luckOuter.LayoutOrder = 2
	-- the price plate: cash icon + the exact short price
	local pw, ph = w * 0.84, math.max(54, h * 0.17)
	local price = pricePlate(body, { name = "Price", x = (w - pw) / 2, y = h - ph - h * 0.045, w = pw, h = ph, r = 14, b = 4, bg = BG.fresh, dots = 26, drop = 4, z = 4 }, K.tall and 38 or 42)
	U.glint(price.body, 4, 10, 5.2 + (i % 3) * 0.8, i * 1.3, page)
	-- locked: a veil, a padlock and where to land
	local veil = box(body, 5, 5, nil, nil, H("061028"), 17, 0.42, { Name = "Veil", Size = P(1, -10, 1, -10), ZIndex = 5, Visible = false })
	U.lock(veil, w / 2 - 5, h * 0.335, math.min(100, d * 0.58), 2)
	local nw = math.min(w - 36, 300)
	local _, needLabel = U.pill(veil, (w - 10 - nw) / 2, h * 0.5, nw, K.tall and 46 or 48, "", 26, { name = "Need", z = 2 })
	-- owned: stock badge; on the chain: EQUIPPED ribbon
	local by = h * 0.168
	local sw, rw = K.tall and 98 or 112, K.tall and 130 or 150
	local stockPill, stockLabel = U.pill(body, w - 14 - sw, by, sw, 38, "", 23, { name = "Stock", z = 7 })
	local stockSc = new("UIScale", nil, stockPill)
	local ribbon = box(body, 9, by - 3, rw, 42, WHITE, 11, 0, { Name = "Ribbon", Rotation = -6, ZIndex = 7 })
	grad(ribbon, 90, BG.teal)
	stroke(ribbon, 3.5, INK)
	txt(ribbon, { t = "EQUIPPED", s = 23, x = 6, y = 0, w = rw - 12, h = 39, z = 8, sh = true })
	local ribbonSc = new("UIScale", nil, ribbon)
	local band, bandG = FX.band(body, 5, 17, 8)
	pressable(body, sc, 1.035, 0.95)
	body.InputBegan:Connect(function(input)
		U.dragBegin(input)
	end)
	U.onTap(body, function()
		Pop.show("item", food.id)
	end, "card:" .. food.id)

	local rec = { holder = holder, body = body, sc = sc, page = page, id = food.id, band = band, bandG = bandG, stock = nil, eq = nil }
	function rec.update()
		local it = itemData(food.id)
		setT(title, foodName(food.id))
		local bonus = it and num(it.bonus, nil)
		setT(luck, bonus and ("+" .. fmtMult(bonus) .. " Luck") or "Luck")
		local lockedNow = it ~= nil and it.unlocked ~= true
		veil.Visible = lockedNow
		if lockedNow then
			setT(needLabel, "Land at " .. commas(num(it.depth, 0)) .. " m")
		end
		local n = stockOf(food.id)
		stockPill.Visible = n > 0
		if rec.stock ~= nil and n > rec.stock and st.open then
			FX.count(stockLabel, rec.stock, n, " left")
			pop(stockSc, 1.5, 0.4)
		else
			setT(stockLabel, n .. " left")
		end
		rec.stock = n
		local eq = equippedId() == food.id
		ribbon.Visible = eq
		if eq and rec.eq == false and st.open then
			pop(ribbonSc, 0.3, 0.32)
		end
		rec.eq = eq
		if not it then
			U.setPrice(price, "off", "...")
		elseif lockedNow then
			U.setPrice(price, "locked", money(it.price))
		elseif not eligible() then
			U.setPrice(price, "off", "Unavailable")
		else
			U.setPrice(price, "cash", money(it.price))
		end
	end
	return rec
end

function V.row(board)
	local n = K.count
	local w = (K.W - 2 * K.gutter - (n - 1) * K.gap) / n
	local h = K.cardH
	K.cardW, K.pageW = w, K.W
	local clip = fr(board, 0, K.cardY - 16, K.W, h + 34, { Name = "Row", ClipsDescendants = true, ZIndex = 3 })
	local strip = fr(clip, 0, 16, K.W, h, { Name = "Strip" })
	ui.strip = strip
	table.clear(cards)
	for i, food in ipairs(FOODS) do
		local page = floor((i - 1) / n) + 1
		local slot = (i - 1) % n
		cards[i] = V.card(strip, i, food, (page - 1) * K.pageW + K.gutter + slot * (w + K.gap), 0, w, h, page)
	end
end

function V.setPage(p, instant)
	local pages = V.pages()
	p = ((floor(p) - 1) % pages) + 1
	local old = st.page
	st.page = p
	st.first = (p - 1) * K.count + 1
	if not ui.strip or not ui.strip.Parent then
		return
	end
	st.slideGen = (st.slideGen or 0) + 1
	local gen = st.slideGen
	local target = O(-(p - 1) * K.pageW, 16)
	local slide = not (instant or still() or old == p)
	for _, c in ipairs(cards) do
		c.holder.Visible = c.page == p or (slide and c.page == old)
		c.body.Selectable = c.page == p
	end
	if slide then
		tween(ui.strip, 0.3, { Position = target }, QUAD, OUT)
		task.delay(0.33, function()
			if st.slideGen == gen and ui.strip and ui.strip.Parent then
				for _, c in ipairs(cards) do
					c.holder.Visible = c.page == st.page
				end
			end
		end)
	else
		ui.strip.Position = target
	end
	V.litDots()
	stepAnim(0)
end

function V.turn(dir)
	if st.popup or not st.open then
		return
	end
	U.sound("click")
	V.setPage(st.page + dir)
	local c = cards[st.first]
	if c then
		U.select(c.body)
	end
end

function V.arrows(board)
	for _, dir in ipairs({ -1, 1 }) do
		local aw, ah = math.max(K.btnH, 86), math.max(K.btnH + 36, 126)
		local edge = K.tall and 22 or -4
		local cx = dir < 0 and edge or (K.W - edge)
		local holder = fr(board, cx, K.cardY + K.cardH / 2, aw, ah, { Name = dir < 0 and "Prev" or "Next", AnchorPoint = VC, ZIndex = 8 })
		local sc = new("UIScale", nil, holder)
		local size = K.tall and 80 or 98
		local a = bit(holder, "arrow", aw / 2, ah / 2, size, size, { AnchorPoint = VC, Rotation = dir < 0 and 180 or 0, ZIndex = 1 })
		local b = new("TextButton", { Name = "Hit", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = S(1, 1), ZIndex = 2 }, holder)
		pressable(b, sc, 1.14, 0.86)
		U.onTap(b, function()
			V.turn(dir)
		end, dir < 0 and "prev" or "next", true)
		animate({ kind = "fn", obj = a, fn = function(t, frozen)
			a.Position = O(aw / 2 + (frozen and 0 or dir * 4 * sin(t * 2.4)), ah / 2)
			return false
		end })
	end
end

-- the Royal Feast price button: Equip / Unequip once the server says it is owned; otherwise the sheet
function V.feastAction()
	local f = feastData()
	if shopData() and f.owned == true then
		if st.pending then
			return
		end
		local want = not (f.on == true)
		if want and not eligible() then
			U.toast("Royal Feast is not available on this account")
			return
		end
		Net.request("feast", "feastSet", want)
	else
		Pop.show("feast")
	end
end

-- the Robux price to show: the live one from the pass offer, else the server's design price
function V.feastRobux()
	local o = st.feastOffer
	if o and o.state == "ok" and type(o.data) == "table" and num(o.data.price, nil) then
		return floor(o.data.price)
	end
	local r = num(feastData().robux, nil)
	return r and floor(r) or nil
end

function V.banner(board)
	local tall, short = K.tall, K.short
	local x, y, w, h = K.inset, K.bannerY, K.W - 2 * K.inset, K.bannerH
	local holder = fr(board, x + w / 2, y + h / 2, w, h, { Name = "RoyalFeast", AnchorPoint = VC, ZIndex = 3 })
	local sc = new("UIScale", nil, holder)
	box(holder, 0, 6, nil, nil, H("050414"), 24, 0.55, { Name = "Drop" })
	local body = new("TextButton", { Name = "Body", Text = "", AutoButtonColor = false, BackgroundColor3 = WHITE, BorderSizePixel = 0, Size = S(1, 1), ZIndex = 2 }, holder)
	corner(body, 24)
	grad(body, 14, BG.feast)
	stroke(body, 5, INK)
	dots(body, 5, 19, 30, 0.55)
	local rim = fr(body, 5, 5, nil, nil, { Name = "Rim", Size = P(1, -10, 1, -10), ZIndex = 2 })
	corner(rim, 19)
	local rimStroke = stroke(rim, 4.5, WHITE, 0.05)
	local rimGrad = new("UIGradient", { Color = cseq("ffe45c ff8fd0@.25 9be8ff@.5 9dff6a@.75 ffe45c") }, rimStroke)
	animate({ kind = "spin", obj = rimGrad, period = 9 })
	-- the platter
	local d = tall and h * 0.74 or h * 1.14
	local cx = tall and w * 0.215 or w * 0.118
	local cy = tall and h * 0.41 or h * 0.49
	bit(body, "glow", cx, cy, d * 1.4, d * 1.4, { AnchorPoint = VC, ImageTransparency = 0.45, ZIndex = 1 })
	local rayClip = fr(body, 6, 6, nil, nil, { Name = "RayClip", Size = P(1, -12, 1, -12), ClipsDescendants = true, ZIndex = 1 })
	U.rays(rayClip, cx - 6, cy - 6, d * 1.7, 0.6, nil, 1)
	local pic = img(holder, ASSET.feast, cx - d / 2, cy - d / 2, d, d, { Name = "Platter", ZIndex = 4 })
	U.float(pic, 3.8, 0.02, -2, 2, 1.2, nil)
	local stars = fr(holder, 0, 0, w, h, { Name = "Sparkles", ZIndex = 5 })
	U.twinkles(stars, {
		{ cx - d * 0.45, cy - d * 0.3, 36 }, { cx + d * 0.47, cy + d * 0.26, 26 }, { cx + d * 0.36, cy - d * 0.42, 22 },
		{ w * 0.3, h * 0.18, 20 }, { w * 0.7, h * 0.8, 24 }, { w * 0.965, h * 0.16, 30 }, { w * 0.5, h * 0.93, 18 }, { w * 0.74, h * 0.12, 18 },
	}, nil, 1, 3)
	-- the words
	local k = short and (h / 206) or 1
	local perm, price
	if tall then
		local tx, tw = w * 0.42, w * 0.555
		txt(body, { t = 'THE <font color="#ffe94a">BEST</font> BAIT', rich = true, s = 46, x = tx, y = 16, w = tw, h = 52, sh = true, z = 4 })
		txt(body, { t = 'Royal Feast  •  <font color="#9dff5a">2× Luck</font>', rich = true, s = 28, x = tx, y = 70, w = tw, h = 36, sh = true, z = 4 })
		txt(body, { t = "Stacks with any bait on manual slams", s = 21, x = tx, y = 108, w = tw, h = 52, wrap = true, z = 4 })
		local bw, bh = 196, K.btnH
		price = pricePlate(holder, { name = "Price", btn = true, x = tx, y = h - bh - 16, w = bw, h = bh, bg = BG.fresh, dots = 26, z = 6 }, 38)
		perm = txt(body, { name = "Permanent", t = "Permanent", s = 25, c = H("fff36b"), x = tx + bw + 8, y = h - bh - 16, w = tw - bw - 8, h = bh, z = 4 })
	else
		local tx, tw = w * 0.235, w * 0.5
		txt(body, { t = 'THE <font color="#ffe94a">BEST</font> BAIT', rich = true, s = 64 * k, x = tx, y = h * 0.1, w = tw, h = h * 0.36, sh = true, z = 4 })
		txt(body, { t = 'Royal Feast  •  <font color="#9dff5a">2× Luck</font>', rich = true, s = 37 * k, x = tx, y = h * 0.49, w = tw, h = h * 0.22, sh = true, z = 4 })
		txt(body, { t = "Stacks with any bait on manual slams", s = math.max(20, 26 * k), x = tx, y = h * 0.73, w = tw, h = h * 0.17, z = 4 })
		local bw, bh = 272, short and K.btnH or 98
		local bx = w - bw - 34
		local byy = short and (h - bh - 12) or (h * 0.4)
		perm = txt(body, { name = "Permanent", t = "Permanent", s = short and 26 or 31, c = H("fff36b"), x = bx, y = short and 6 or (h * 0.17), w = bw, h = short and 36 or (h * 0.2), z = 4 })
		price = pricePlate(holder, { name = "Price", btn = true, x = bx, y = byy, w = bw, h = bh, bg = BG.fresh, dots = 26, z = 6 }, short and 44 or 52)
	end
	U.glint(price.body, 4, 10, 6.4, 1.1, nil)
	local band, bandG = FX.band(body, 5, 19, 6)
	ui.feastBand, ui.feastBandG, ui.feastSc, ui.feastPrice = band, bandG, sc, price
	pressable(body, sc, 1.012, 0.985)
	U.onTap(body, function()
		Pop.show("feast")
	end, "feast")
	U.onTap(price.body, V.feastAction, "feastButton")
	dyn[#dyn + 1] = function()
		local f = feastData()
		local label = "Permanent"
		if not shopData() then
			U.setPrice(price, "off", "...")
		elseif f.owned == true then
			label = (f.on == true) and "Equipped" or "Owned"
			if st.pending and st.pending.kind == "feast" then
				U.setPrice(price, "off", "...")
			elseif f.on == true then
				U.setPrice(price, "word", "Unequip") -- switching it off always works
			elseif eligible() then
				U.setPrice(price, "equip", "Equip")
			else
				U.setPrice(price, "off", "Unavailable")
			end
		elseif f.configured ~= true then
			U.setPrice(price, "off", "Coming soon")
		elseif not eligible() then
			U.setPrice(price, "off", "Unavailable")
		else
			local robux = V.feastRobux()
			if robux then
				U.setPrice(price, "robux", commas(robux))
			else
				U.setPrice(price, "word", "View")
			end
		end
		setT(perm, label)
	end
end

-- the strip under the banner: the luck of the next manual slam (as the server computed it) and the
-- Aurora Pearl upgrade
function V.strip(board)
	local tall, short = K.tall, K.short
	local x, y, w, h = K.inset, K.stripY, K.W - 2 * K.inset, K.stripH
	local f = box(board, x, y, w, h, H("0a1838"), 18, 0.3, { Name = "Strip", ZIndex = 3 })
	stroke(f, 2.5, H("31558f"))
	local lw = tall and (w - 32) or (w * 0.5 - 24)
	local luckTitle = txt(f, { name = "Luck", t = "", rich = true, s = tall and 28 or 29, c = H("fff36b"), x = 18, y = tall and 8 or (h * 0.1), w = lw, h = tall and 34 or (h * 0.42), ax = "L", z = 4 })
	local luckSub = txt(f, { name = "LuckSub", t = "", s = tall and 21 or 20, c = H("b3eaff"), font = FONT2, st = 0, x = 18, y = tall and 43 or (h * 0.54), w = lw, h = tall and 26 or (h * 0.34), ax = "L", z = 4 })
	local ax0 = tall and 12 or (w * 0.5 + 4)
	local ay0 = tall and 76 or 0
	local aw, ah = tall and (w - 24) or (w * 0.5 - 16), tall and (h - 80) or h
	local bw, bh = tall and 214 or 222, K.btnH
	local ic = math.min(ah * 0.92, 86)
	if not tall then
		box(f, w * 0.5 - 2, h * 0.16, 3, h * 0.68, H("31558f"), 2, 0.2, { Name = "Rule" })
	end
	local pearl = img(f, ASSET.pearl, ax0, ay0 + (ah - ic) / 2, ic, ic, { Name = "Pearl", ZIndex = 4 })
	local tw = aw - ic - bw - 22
	local aTitle = txt(f, { name = "Aurora", t = "Aurora Pearl", s = 27, x = ax0 + ic + 8, y = ay0 + ah * 0.1, w = tw, h = ah * 0.42, ax = "L", z = 4 })
	local aSub = txt(f, { name = "AuroraSub", t = "", s = 20, c = H("b3eaff"), font = FONT2, st = 0, x = ax0 + ic + 8, y = ay0 + ah * 0.54, w = tw, h = ah * 0.34, ax = "L", z = 4 })
	local buy = pricePlate(f, { name = "AuroraBuy", btn = true, x = ax0 + aw - bw, y = ay0 + (ah - bh) / 2, w = bw, h = bh, bg = BG.fresh, dots = 26, z = 5 }, 36)
	local ownedPill = U.pill(f, ax0 + aw - 150, ay0 + (ah - 46) / 2, 150, 46, "Owned", 24, { name = "Owned", bg = "8dfff0 0b9a9c", ring = "08081a", z = 5 })
	U.onTap(buy.body, function()
		if not st.pending then
			Pop.show("aurora")
		end
	end, "aurora")
	dyn[#dyn + 1] = function()
		local l = luckData()
		local normal = num(l.normal, nil)
		if normal then
			local text = "Your luck  " .. fmtMult(normal) .. "×"
			if num(l.perfect, nil) then
				text = text .. '  <font color="#ffffff">•  Perfect ' .. fmtMult(l.perfect) .. "×</font>"
			end
			setT(luckTitle, text)
			local sub = "Base " .. fmtMult(num(l.base, 0))
			local eq = equippedId()
			if eq and num(l.bonus, 0) > 0 then
				sub = sub .. " + " .. foodName(eq) .. " " .. fmtMult(l.bonus)
			elseif not eq then
				sub = sub .. ", bare chain"
			end
			if l.feast == true then
				sub = sub .. ", Feast ×2"
			end
			local b = shopData()
			if eq and b and num(b.portions, nil) then
				sub = sub .. "  •  " .. floor(b.portions) .. " uses left"
			end
			setT(luckSub, sub)
		else
			setT(luckTitle, "Your luck")
			setT(luckSub, "Waiting for the server")
		end
		local a = auroraData()
		local show = a ~= nil
		pearl.Visible, aTitle.Visible, aSub.Visible = show, show, show
		buy.f.Visible = show and a.owned ~= true
		ownedPill.Visible = show and a.owned == true
		if show then
			if a.owned == true then
				setT(aSub, "Base luck 5×, for good")
			else
				setT(aSub, "Base luck 2× → 5×")
				if st.pending and st.pending.kind == "aurora" then
					U.setPrice(buy, "off", "...")
				elseif a.price ~= nil then
					U.setPrice(buy, "cash", money(a.price))
				else
					U.setPrice(buy, "word", "View")
				end
			end
		end
	end
end

function V.body(board)
	local top = K.headH - 26
	local ph = K.H - top
	box(board, 0, top + 9, K.W, ph, Color3.new(0, 0, 0), 26, 0.7, { Name = "Drop" })
	local panel = box(board, 0, top, K.W, ph, WHITE, 26, 0, { Name = "Panel", ZIndex = 2, Active = true })
	grad(panel, 90, "1a3566 0e1d47@.55 0a1230")
	stroke(panel, 6, H("05061b"))
	local ring = fr(panel, 6, 6, nil, nil, { Name = "Ring", Size = P(1, -12, 1, -12) })
	corner(ring, 20)
	stroke(ring, 4, H("4f79b5"))
	local clip = fr(panel, 12, 12, K.W - 24, ph - 24, { Name = "Light", ClipsDescendants = true })
	local size = math.max(K.W, ph) * 1.1
	img(clip, ASSET.rays, K.W / 2 - 12, (K.cardY + K.cardH / 2) - top - 12, size, size, { Name = "Rays", AnchorPoint = VC, ImageTransparency = 0.86, ImageColor3 = H("8fd0ff") })
	panel.InputBegan:Connect(function(input)
		U.dragBegin(input)
	end)
end

function V.build()
	if not ui.gui then
		return
	end
	if ui.root then
		ui.root:Destroy()
	end
	table.clear(anim)
	table.clear(dyn)
	table.clear(cards)
	table.clear(ui.taps)
	ui.popup = nil
	st.popup, st.popupArg, st.sig, st.confirm = nil, nil, "", nil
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
	-- a tap outside the board closes the shop
	local dim = new("TextButton", { Name = "Dim", Text = "", AutoButtonColor = false, BackgroundColor3 = H("031338"), BackgroundTransparency = 0.45, BorderSizePixel = 0, AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(4, 4), ZIndex = 1, Selectable = false, Modal = true }, root)
	U.onTap(dim, function()
		BaitShop.close()
	end, nil, true)
	local board = fr(root, vw / 2, vh / 2, K.W, K.H, { Name = "Board", AnchorPoint = VC, ZIndex = 2 })
	ui.board, ui.boardScale = board, new("UIScale", nil, board)
	V.body(board)
	V.row(board)
	V.arrows(board)
	V.header(board)
	V.subRow(board)
	V.dots(board)
	V.banner(board)
	V.strip(board)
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
	st.page = clamp(floor((st.first - 1) / K.count) + 1, 1, V.pages())
	V.setPage(st.page, true)
	V.refresh(true)
end

function V.refresh(force)
	if not ui.root then
		return
	end
	local sig = signature()
	if not force and sig == st.sig then
		return
	end
	st.sig = sig
	for _, c in ipairs(cards) do
		local ok, err = pcall(c.update)
		if not ok then
			warn("[BaitShop] card refresh failed: " .. tostring(err))
		end
	end
	for _, fn in ipairs(dyn) do
		local ok, err = pcall(fn)
		if not ok then
			warn("[BaitShop] refresh failed: " .. tostring(err))
		end
	end
	V.cashTick(true)
end

----------------------------------------------------------------------------------------
-- swipe: a horizontal drag on the row turns the page and never counts as a tap
----------------------------------------------------------------------------------------
function U.dragBegin(input)
	local t = input.UserInputType
	if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if st.popup or not st.open then
		return
	end
	drag = { input = input, touch = t == Enum.UserInputType.Touch, x0 = input.Position.X, y0 = input.Position.Y, dx = 0, moved = 0 }
end

function U.dragMove(input)
	if not drag then
		return
	end
	local t = input.UserInputType
	if (drag.touch and input ~= drag.input) or (not drag.touch and t ~= Enum.UserInputType.MouseMovement) then
		return
	end
	local dx, dy = input.Position.X - drag.x0, input.Position.Y - drag.y0
	drag.dx = dx
	drag.moved = math.max(drag.moved, math.abs(dx), math.abs(dy))
	if drag.moved > 14 and ui.strip and ui.strip.Parent and not still() and not st.popup then
		-- the row follows the finger a little
		local px = ui.pxScale or 1
		ui.strip.Position = O(-(st.page - 1) * K.pageW + clamp(dx / px, -K.pageW * 0.3, K.pageW * 0.3), 16)
	end
end

function U.dragEnd(input)
	if not drag then
		return
	end
	local t = input.UserInputType
	if (drag.touch and input ~= drag.input) or (not drag.touch and t ~= Enum.UserInputType.MouseButton1) then
		return
	end
	local d = drag
	drag = nil
	if d.moved > 14 then
		st.swallowTap = os.clock() + 0.15
		local threshold = 46
		if math.abs(d.dx) >= threshold and not st.popup and st.open then
			U.sound("click")
			V.setPage(st.page + (d.dx < 0 and 1 or -1))
		elseif ui.strip and ui.strip.Parent then
			tween(ui.strip, 0.18, { Position = O(-(st.page - 1) * K.pageW, 16) })
		end
	end
end

----------------------------------------------------------------------------------------
-- dialogs: gold head with a title and X, a scrolling body, a fixed foot with the buttons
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
end

function Pop.dismiss()
	if not st.popup then
		return
	end
	Pop.clear()
	st.popup, st.popupArg, st.confirm, st.wantConfirm = nil, nil, nil, nil
	if ui.curtain then
		ui.curtain.Visible = false
	end
	U.sound("click")
	local c = cards[st.first]
	U.select(c and c.body or nil)
end

-- does the open dialog draw the quote of this id?
function Pop.uses(id)
	return (st.popup == "item" and st.popupArg == id) or (st.popup == "feast" and id == FEAST_ID) or (st.popup == "odds" and st.oddsId == id)
end

function Pop.draw()
	local kind = st.popup
	if not kind or not Pop.make[kind] then
		return
	end
	local ok, err = pcall(Pop.make[kind], st.popupArg)
	if not ok then
		warn("[BaitShop] dialog " .. tostring(kind) .. " failed: " .. tostring(err))
		Pop.clear()
		st.popup, st.popupArg, st.confirm = nil, nil, nil
		if ui.curtain then
			ui.curtain.Visible = false
		end
	end
end

function Pop.show(kind, arg)
	if not ui.root or not Pop.make[kind] then
		return
	end
	st.popup, st.popupArg, st.confirm, st.wantConfirm, st.popQuiet = kind, arg, nil, nil, false
	-- what this dialog needs from the server
	if kind == "item" then
		Net.quote(arg)
	elseif kind == "feast" then
		Net.quote(FEAST_ID)
		local f = feastData()
		if f.configured == true and f.owned ~= true then
			st.feastOffer = { state = "wait", at = os.clock() }
			Net.send("offer", "feast")
		end
	elseif kind == "odds" then
		st.oddsId = equippedId() or FOODS[1].id
		Net.quote(st.oddsId)
	end
	Pop.draw()
end

-- rebuild the open dialog in place (new data), without its entrance, keeping the scroll position
function Pop.reshow()
	if not (st.open and st.popup and ui.root) then
		return
	end
	local scroll = (ui.popup and ui.popup.body and ui.popup.body.Parent) and ui.popup.body.CanvasPosition or nil
	st.popQuiet = true
	Pop.draw()
	st.popQuiet = false
	if scroll and ui.popup and ui.popup.body then
		ui.popup.body.CanvasPosition = scroll
	end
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
	local hh = tall and 98 or (short and 100 or 86)
	local head = face(f, { name = "Head", x = -14, y = -9, w = pw + 28, h = hh, r = 19, b = 6, bg = BG.head, rot = 22, hi = 6, hiA = 0.47, lo = 9, loA = 0.27, loC = "a93d00", ring = 0, drop = 5, dropA = 0.5, shine = false, z = 4 })
	head.body.Active = true
	local scales = img(head.body, ASSET.scales, 6, 6, nil, nil, { Name = "Scales", Size = P(1, -12, 1, -12), ScaleType = Enum.ScaleType.Tile, TileSize = O(48, 34), ZIndex = 1 })
	corner(scales, 13)
	local xw, xh = tall and 86 or (short and 90 or 78), tall and 84 or (short and 88 or 70)
	txt(head.f, { t = title, s = tall and 44 or 46, c = H("fffef1"), x = 30, y = 0, w = pw - xw - 40, h = hh - 6, ax = "L", sh = true, z = 5 })
	local exit = textButton(head.f, { name = "Exit", x = pw + 28 - 15 - xw, y = (hh - xh) / 2 - 1, w = xw, h = xh, bg = BG.hot, z = 6 }, "X", 38)
	U.onTap(exit.body, Pop.dismiss, "pop:x", true)
	local body = new("ScrollingFrame", {
		Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = O(6, hh - 9), Size = O(pw - 12, 10), CanvasSize = O(0, 0),
		ScrollBarThickness = 8, ScrollBarImageColor3 = H("7394c2"), ScrollingDirection = Enum.ScrollingDirection.Y, Selectable = false, ZIndex = 3,
	}, f)
	local foot = fr(f, 6, 0, pw - 12, 10, { Name = "Foot", ZIndex = 3 })
	local pad = short and 16 or 22
	return { f = f, sc = sc, body = body, foot = foot, pw = pw, x = pad, w = pw - 12 - 2 * pad, y = pad, fy = 10, pad = pad, gap = short and 10 or 13, lastGap = 0, footGap = 0, head = hh - 9, exit = exit.body }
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

-- centred paragraph. o = { lines, gap, rich, sh, st, font, foot, ax }
function Pop.text(p, text, size, color, o)
	o = o or {}
	local lines = o.lines or math.max(1, math.ceil(#plain(text) * size * 0.56 / p.w))
	local h = lines * size * 1.21 + 2
	local y
	if o.foot then
		y = Pop.footAdd(p, h, o.gap)
	else
		y = Pop.add(p, h, o.gap)
	end
	return txt(o.foot and p.foot or p.body, { t = text, s = size, c = color, x = p.x, y = y, w = p.w, h = h, wrap = lines > 1, rich = o.rich, sh = o.sh, st = o.st, font = o.font, ax = o.ax, z = 4 })
end

-- the fixed row of buttons. list = { { t, bg, fn, name, quiet, off, w, price = { mode, text, prefix } } }
function Pop.buttons(p, list)
	local h = (K.tall or K.short) and 88 or 76
	local y = Pop.footAdd(p, h + 4)
	local n = #list
	local total = p.w - (n - 1) * 12
	local x = p.x
	local wsum = 0
	for _, b in ipairs(list) do
		wsum += (b.w or 1)
	end
	if n == 1 then
		total = math.min(p.w, 400)
		x = p.x + (p.w - total) / 2
	end
	local out = {}
	for i, b in ipairs(list) do
		local bw = total * (b.w or 1) / wsum
		local spec = { name = "Btn" .. i, x = x, y = y, w = bw, h = h, bg = b.off and BG.slate or (b.bg or BG.blue), dots = 28, z = 4, btn = true, press = not b.off }
		local f
		if b.price and not b.off then
			f = pricePlate(p.foot, spec, K.tall and 36 or 38)
			U.setPrice(f, b.price[1], b.price[2], b.price[3])
		else
			f = textButton(p.foot, spec, b.t or "", K.tall and 34 or 36, b.off and H("d5daf0") or nil)
		end
		if b.off then
			f.body.Active = false
			f.body.Selectable = false
		else
			U.onTap(f.body, b.fn, b.name, b.quiet)
			p.focus = f.body
		end
		out[i] = f
		x += bw + 12
	end
	return out
end

-- big floating picture with rays and sparkles
function Pop.picture(p, id, h)
	local y = Pop.add(p, h)
	local v = fr(p.body, p.x, y, p.w, h, { Name = "View", ClipsDescendants = true, ZIndex = 3 })
	bit(v, "glow", p.w / 2, h * 0.55, p.w * 1.1, h * 1.6, { AnchorPoint = VC, ImageColor3 = H("69fff7"), ImageTransparency = 0.67, ScaleType = Enum.ScaleType.Stretch, ZIndex = 1 })
	U.rays(v, p.w / 2, h / 2, p.w * 0.9, 0.85, nil, 1)
	local d = h * 0.94
	local pic
	if id == "aurora" then
		pic = img(v, ASSET.pearl, (p.w - d) / 2, h * 0.03, d, d, { ZIndex = 3 })
	else
		pic = foodImg(v, id, (p.w - d) / 2, h * 0.03, d, true, { ZIndex = 3 })
	end
	U.float(pic, 2.8, 0.025, -2, 2, 0, nil)
	U.twinkles(v, { { p.w * 0.2, h * 0.3, 30 }, { p.w * 0.78, h * 0.26, 36 }, { p.w * 0.7, h * 0.74, 26 }, { p.w * 0.27, h * 0.76, 24 }, { p.w * 0.9, h * 0.55, 20 }, { p.w * 0.08, h * 0.55, 18 } }, nil, 4, 1)
	return v, pic
end

-- The disclosure block of a quote: catch zone, modifiers, the Regular / Perfect switch, the
-- Rare-or-better bar, the six itemized creatures (column a vs column b), the rounding note and the
-- size / mutation tables. pools = { a, aPerfect, b, bPerfect }
function Pop.oddsBlock(p, quote, pools, titles)
	local tall = K.tall
	local perfect = st.perfect == true
	local A = perfect and pools.aPerfect or pools.a
	local B = perfect and pools.bPerfect or pools.b
	A = type(A) == "table" and A or {}
	B = type(B) == "table" and B or {}
	-- zone, modifiers, timing
	local ch = K.btnH
	local y = Pop.add(p, tall and (ch + 44) or ch)
	local zone = (type(quote.zone) == "table" and type(quote.zone.name) == "string") and quote.zone.name or "Your zone"
	local zw = tall and (p.w * 0.53) or 310
	local zh = tall and ch or 58
	local pill = box(p.body, p.x, y + (ch - zh) / 2, zw, zh, H("0b1c44"), 14, 0, { Name = "Zone", ZIndex = 4 })
	stroke(pill, 3, H("5fd0ff"))
	txt(pill, { t = zone, s = 27, x = 14, y = 0, w = zw - 28, h = zh - 2, ax = "L", z = 5 })
	local tw = tall and (p.w * 0.44) or 262
	local timing = textButton(p.body, { name = "Timing", x = p.x + p.w - tw, y = y, w = tw, h = ch, bg = perfect and BG.gum or BG.blue, z = 4 }, perfect and "Perfect ×1.5" or "Regular ×1", 30)
	U.onTap(timing.body, function()
		st.perfect = not st.perfect
		Pop.reshow()
	end, "timing")
	local mods = setupText()
	if tall then
		txt(p.body, { t = mods, s = 24, c = H("7fe6ff"), x = p.x, y = y + ch + 6, w = p.w, h = 36, z = 4 })
	else
		txt(p.body, { t = mods, s = 26, c = H("7fe6ff"), x = p.x + zw + 12, y = y, w = p.w - zw - tw - 24, h = ch, z = 4 })
	end
	-- Rare or better
	local rh = tall and 100 or 86
	y = Pop.add(p, rh)
	local bar = box(p.body, p.x, y, p.w, rh, WHITE, 16, 0, { Name = "RarePlus", ZIndex = 4 })
	grad(bar, 0, "4347b4 2e3ea2@.5 133d8c")
	stroke(bar, 3.5, INK)
	txt(bar, { t = "Rare or better", s = 30, x = 18, y = rh * 0.1, w = p.w * 0.42, h = rh * 0.42, ax = "L", z = 5 })
	txt(bar, { t = fmtMult(A.multiplier) .. "×  →  " .. fmtMult(B.multiplier) .. "× Luck", s = 24, c = H("9fe9ff"), x = 18, y = rh * 0.54, w = p.w * 0.42, h = rh * 0.36, ax = "L", z = 5 })
	txt(bar, { t = fmtPct2(A.rarePlus) .. "  →  " .. fmtPct2(B.rarePlus), s = tall and 30 or 44, c = H("8dff5a"), x = p.w * 0.42, y = 0, w = p.w * 0.58 - 18, h = rh - 4, ax = "R", sh = true, z = 5 })
	-- the six creatures
	local rowH, headH = tall and 78 or 46, 42
	local total = headH + 6 * rowH
	y = Pop.add(p, total)
	local f = fr(p.body, p.x, y, p.w, total, { Name = "Odds", ZIndex = 3 })
	local cw = tall and 150 or (p.w * 0.21)
	local c1x, c2x = p.w - 2 * cw - 10, p.w - cw - 10
	local head = box(f, 0, 0, p.w, headH - 3, H("071236"), 8, 0, { Name = "Head" })
	txt(head, { t = "Fish", s = 22, c = H("8befff"), st = 0, x = 12, y = 0, w = 200, h = headH - 3, ax = "L" })
	txt(head, { t = titles[1], s = 22, c = H("8befff"), st = 0, x = c1x, y = 0, w = cw, h = headH - 3, ax = "R" })
	txt(head, { t = titles[2], s = 22, c = H("9dff5a"), st = 0, x = c2x, y = 0, w = cw, h = headH - 3, ax = "R" })
	local oa, ob = type(A.outcomes) == "table" and A.outcomes or {}, type(B.outcomes) == "table" and B.outcomes or {}
	-- one type size per column, so every row reads the same
	local nameLen, pctLen = 1, 1
	for i = 1, 6 do
		local ra, rb = oa[i], ob[i]
		local o = (type(rb) == "table" and rb) or (type(ra) == "table" and ra) or {}
		nameLen = math.max(nameLen, #tostring(o.name or ""))
		pctLen = math.max(pctLen, #fmtPct(type(ra) == "table" and ra.percent or nil), #fmtPct(type(rb) == "table" and rb.percent or nil))
	end
	local nameRoom = tall and (c1x - rowH - 11) or ((c1x - rowH - 9) * 0.68)
	local nameS = clamp(floor(nameRoom / (nameLen * 0.62)), 12, tall and 24 or 26)
	local pctS = clamp(floor((cw - 4) / (pctLen * 0.66)), 11, tall and 21 or 23)
	for i = 1, 6 do
		local ra, rb = oa[i], ob[i]
		ra = type(ra) == "table" and ra or nil
		rb = type(rb) == "table" and rb or nil
		local o = rb or ra or {}
		local tier = clamp(floor(num(o.tierIndex, i)), 1, 6)
		local row = box(f, 0, headH + (i - 1) * rowH, p.w, rowH - 3, (i % 2 == 1) and H("25396a") or H("3d5992"), 8, (i % 2 == 1) and 0.5 or 0.72, { Name = "Row" .. i })
		local ic = rowH - 9
		-- an unexplored Secret keeps its portrait covered; its name and chance are still disclosed
		local hidden = tier == 6 and o.seen == false
		local picId = creatureImage(o.id)
		if hidden then
			img(row, ASSET.mystery, 8, 3, ic, ic, { ZIndex = 4 })
		elseif picId ~= "" then
			img(row, picId, 8, 3, ic, ic, { ZIndex = 4 })
		end
		local nx = 8 + ic + 10
		local name = tostring(o.name or TIER_NAMES[tier])
		local tierName = type(o.tier) == "string" and o.tier or TIER_NAMES[tier]
		if tall then
			txt(row, { t = name, s = nameS, x = nx, y = 5, w = c1x - nx - 2, h = 36, ax = "L", z = 4 })
			txt(row, { t = tierName, s = 19, c = TINT[tier], x = nx, y = 41, w = c1x - nx - 2, h = 28, ax = "L", z = 4 })
		else
			local nameW = (c1x - nx) * 0.68
			txt(row, { t = name, s = nameS, x = nx, y = 0, w = nameW, h = rowH - 3, ax = "L", z = 4 })
			txt(row, { t = tierName, s = 20, c = TINT[tier], x = nx + nameW, y = 0, w = c1x - nx - nameW - 6, h = rowH - 3, ax = "R", z = 4 })
		end
		txt(row, { t = fmtPct(ra and ra.percent), s = pctS, x = c1x, y = 0, w = cw, h = rowH - 3, ax = "R", z = 4 })
		txt(row, { t = fmtPct(rb and rb.percent), s = pctS, c = H("9dff5a"), x = c2x, y = 0, w = cw, h = rowH - 3, ax = "R", z = 4 })
	end
	Pop.text(p, "Luck changes the weights for Rare through Secret. No catch is guaranteed. Shown to 8 decimals: rounded values may not total exactly 100%.", tall and 21 or 19, H("a5d4ff"), { st = 0, font = FONT2 })
	-- sizes and mutations: rolled separately on every catch
	local v = quote.variants
	if type(v) == "table" then
		local cols = {}
		if type(v.sizes) == "table" and #v.sizes > 0 then
			cols[#cols + 1] = { "Size", v.sizes }
		end
		if type(v.mutations) == "table" and #v.mutations > 0 then
			cols[#cols + 1] = { "Mutation", v.mutations }
		end
		local n = #cols
		if n > 0 then
			Pop.text(p, "Every catch also rolls a size and a mutation, on their own:", tall and 22 or 21, WHITE, { gap = 8 })
			local colW = tall and p.w or ((p.w - (n - 1) * 14) / n)
			local rh2 = tall and 40 or 34
			local rows = 0
			for _, col in ipairs(cols) do
				rows = math.max(rows, #col[2])
			end
			local blockH = 44 + rows * rh2
			y = Pop.add(p, tall and (n * blockH + (n - 1) * 10) or blockH)
			for c, col in ipairs(cols) do
				local bx = tall and p.x or (p.x + (c - 1) * (colW + 14))
				local byy = tall and (y + (c - 1) * (blockH + 10)) or y
				local t = box(p.body, bx, byy, colW, blockH, H("0b1c44"), 12, 0.2, { Name = col[1], ZIndex = 3 })
				stroke(t, 2.5, H("31558f"))
				txt(t, { t = col[1], s = 22, c = H("8befff"), st = 0, x = 14, y = 3, w = colW * 0.5, h = 34, ax = "L" })
				txt(t, { t = "Chance", s = 22, c = H("8befff"), st = 0, x = colW * 0.5, y = 3, w = colW * 0.5 - 14, h = 34, ax = "R" })
				for r, e in ipairs(col[2]) do
					if type(e) == "table" then
						txt(t, { t = tostring(e.name or "?"), s = 22, x = 14, y = 38 + (r - 1) * rh2, w = colW * 0.55, h = rh2, ax = "L" })
						txt(t, { t = fmtPct(e.percent), s = 22, c = H("fff36b"), x = colW * 0.55, y = 38 + (r - 1) * rh2, w = colW * 0.45 - 14, h = rh2, ax = "R" })
					end
				end
			end
		end
	end
end

-- the three-line top of a sheet: picture, yellow headline, description, blue status
function Pop.top(p, id, headline, desc, status)
	local tall = K.tall
	local ih = tall and 168 or 124
	local y = Pop.add(p, ih)
	local d = tall and 132 or 120
	local view = fr(p.body, p.x, y, d, ih, { Name = "View", ZIndex = 3 })
	bit(view, "glow", d / 2, ih / 2, d * 1.5, d * 1.5, { AnchorPoint = VC, ImageColor3 = H("69fff7"), ImageTransparency = 0.6, ZIndex = 1 })
	local pic = foodImg(view, id, 0, (ih - d) / 2, d, true, { ZIndex = 3 })
	U.float(pic, 3, 0.02, -2, 2, 0, nil)
	local tx, tw = p.x + d + 16, p.w - d - 16
	txt(p.body, { t = headline, s = tall and 32 or 37, c = H("fff36b"), x = tx, y = y, w = tw, h = ih * 0.3, ax = "L", sh = true, z = 4 })
	txt(p.body, { t = desc, s = tall and 22 or 23, x = tx, y = y + ih * 0.31, w = tw, h = ih * (tall and 0.4 or 0.36), ax = "L", wrap = true, z = 4 })
	txt(p.body, { t = status, s = tall and 21 or 22, c = H("7fe6ff"), x = tx, y = y + ih * (tall and 0.73 or 0.7), w = tw, h = ih * 0.26, ax = "L", wrap = tall, z = 4 })
end

-- step 1 of a purchase: show the confirm step (with a fresh quote when the shown one is old)
function Pop.askBuy(id)
	if st.pending then
		return
	end
	local q = st.quotes[id]
	if not q or q.state ~= "ok" then
		return
	end
	if os.clock() - q.at > 12 and not ui.preview then
		st.wantConfirm = id
		Net.quote(id)
		Pop.reshow()
		return
	end
	st.confirm = id
	st.confirmAt = os.clock()
	Pop.reshow()
end

-- step 2: the explicit confirmation sends the quoted key. A double tap is not a confirmation.
function Pop.confirmBuy(id)
	if st.pending or st.confirm ~= id or os.clock() - (st.confirmAt or 0) < 0.35 then
		return
	end
	local q = st.quotes[id]
	if not q or q.state ~= "ok" or type(q.data) ~= "table" then
		return
	end
	if os.clock() - q.at > 18 and not ui.preview then
		-- the key is about to expire: ask the server again, then ask the player again
		st.confirm, st.wantConfirm = nil, id
		Net.quote(id)
		Pop.reshow()
		U.toast("Checking the latest price...")
		return
	end
	st.confirm = nil
	Net.request("buy", "baitBuy", { id = id, key = q.data.key }, id)
end

function Pop.make.item(id)
	local i = FOOD_AT[id]
	if not i then
		error("unknown food " .. tostring(id))
	end
	local food = FOODS[i]
	local it = itemData(id)
	local quote, qstate = Net.quoteData(id)
	quote = type(quote) == "table" and quote or nil
	local name = (quote and type(quote.name) == "string") and quote.name or foodName(id)
	local tall = K.tall
	local p = Pop.begin(name)
	local bonus = num(quote and quote.bonus, num(it and it.bonus, nil))
	local uses = floor(num(quote and quote.uses, num(it and it.uses, 5)))
	local stock = floor(num(quote and quote.stock, stockOf(id)))
	local eq = equippedId()
	local where
	if eq == nil then
		where = "Loads onto your chain"
	elseif eq == id then
		where = "Adds to the food on your chain"
	else
		where = "Goes to your Bag  •  " .. foodName(eq) .. " stays on"
	end
	Pop.top(p, id, (bonus and ("+" .. fmtMult(bonus) .. " Luck") or "Luck") .. "  •  " .. uses .. " uses", food.desc, stock .. " left  •  " .. where)
	local pools = quote and quote.pools
	if type(pools) == "table" then
		Pop.oddsBlock(p, quote, { a = pools.current, aPerfect = pools.currentPerfect, b = pools.selected, bPerfect = pools.selectedPerfect }, { "Now", "If equipped" })
	elseif qstate == "wait" then
		Pop.text(p, "Checking the odds and the price...", 28, WHITE)
	else
		Pop.text(p, "The odds are not available right now.", 28, WHITE)
		Pop.text(p, "Nothing is sold without them. Try again in a moment.", 21, H("a5d4ff"), { st = 0, font = FONT2 })
	end
	-- the fixed foot: where it unlocks, your cash, Cancel / Buy
	local locked = it ~= nil and it.unlocked ~= true
	if quote and quote.unlocked ~= nil then
		locked = quote.unlocked ~= true
	end
	local depth = num(quote and quote.needDepth, num(it and it.depth, nil))
	local price = quote and quote.price
	local blocked = not eligible() or (quote ~= nil and quote.eligible == false)
	local cancel = { t = "Cancel", bg = BG.hot, fn = Pop.dismiss, name = "cancel", quiet = true, w = 0.55 }
	local buy
	local line = (depth and ("Unlocks at " .. commas(depth) .. " m  •  ") or "") .. ((it and type(it.biome) == "string") and (it.biome .. "  •  ") or "") .. "Your cash " .. cashNowText()
	if st.pending then
		buy = { t = (st.pending.kind == "buy") and "Buying..." or "One moment...", off = true }
	elseif not shopData() then
		buy = { t = "Not ready", off = true }
	elseif blocked then
		buy = { t = "Unavailable", off = true }
		line = "Bait is not available on this account. Your Bag still works."
	elseif locked then
		buy = { t = depth and ("Land at " .. commas(depth) .. " m") or "Locked", off = true }
	elseif qstate == "wait" then
		buy = { t = "Checking...", off = true }
	elseif not quote or price == nil or qstate ~= "ok" then
		buy = { t = "Try again", bg = BG.blue, name = "retry", fn = function()
			Net.quote(id)
			Pop.reshow()
		end }
	elseif st.confirm == id then
		line = "Buy " .. uses .. " uses of " .. name .. " for " .. money(price) .. "?"
		cancel = { t = "Back", bg = BG.blue, name = "back", w = 0.55, fn = function()
			st.confirm = nil
			Pop.reshow()
		end }
		buy = { price = { "cash", money(price), "Confirm" }, bg = BG.gum, name = "confirm", quiet = true, fn = function()
			Pop.confirmBuy(id)
		end }
	else
		buy = { price = { "cash", money(price), "Buy" }, bg = BG.fresh, name = "buy", fn = function()
			Pop.askBuy(id)
		end }
	end
	local lineLabel = Pop.text(p, line, tall and 23 or 22, H("ffe66a"), { foot = true, gap = 8 })
	local cashAt = string.find(line, "Your cash ", 1, true)
	if cashAt then
		p.cashLabel, p.cashPrefix = lineLabel, string.sub(line, 1, cashAt + 9)
	end
	Pop.buttons(p, { cancel, buy })
	Pop.finish(p)
end

function Pop.confirmFeast()
	if st.confirm ~= FEAST_ID or os.clock() - (st.confirmAt or 0) < 0.35 then
		return
	end
	st.confirm = nil
	st.promptAt = os.clock()
	Net.send("prompt", "feast")
	Pop.dismiss()
	U.toast("Confirm in the Roblox window")
end

function Pop.setFeast(on)
	if st.pending then
		return
	end
	if on and not eligible() then
		U.toast("Royal Feast is not available on this account")
		return
	end
	Net.request("feast", "feastSet", on)
end

function Pop.make.feast()
	local f = feastData()
	local quote, qstate = Net.quoteData(FEAST_ID)
	quote = type(quote) == "table" and quote or nil
	local tall = K.tall
	local p = Pop.begin("Royal Feast")
	local owned = shopData() ~= nil and f.owned == true
	local configured = f.configured == true and not (quote and quote.configured == false)
	local blocked = not eligible() or (quote ~= nil and quote.eligible == false)
	local status
	if owned then
		status = (f.on == true) and "You own it  •  switched ON" or "You own it  •  switched OFF"
	elseif configured then
		status = "One-time purchase  •  yours for good"
	else
		status = "Not on sale yet  •  coming soon"
	end
	Pop.top(p, FEAST_ID, "Permanent 2× manual luck", "Doubles manual luck with or without food. Auto and 100× slams skip the boost.", status)
	local pools = quote and quote.pools
	if type(pools) == "table" then
		local a, aP = pools.withoutFeast or pools.current, pools.withoutFeastPerfect or pools.currentPerfect
		Pop.oddsBlock(p, quote, { a = a, aPerfect = aP, b = pools.selected or pools.current, bPerfect = pools.selectedPerfect or pools.currentPerfect }, { "Without", "With Feast" })
	elseif qstate == "wait" then
		Pop.text(p, "Checking the odds...", 28, WHITE)
	else
		Pop.text(p, "The odds are not available right now.", 28, WHITE)
	end
	local robux = V.feastRobux()
	local close = { t = "Close", bg = BG.hot, fn = Pop.dismiss, name = "cancel", quiet = true, w = 0.55 }
	local act
	local line
	if owned then
		line = "Royal Feast is yours. Switch it on or off any time, for free."
		if st.pending then
			act = { t = "One moment...", off = true }
		elseif f.on == true then
			act = { t = "Unequip", bg = BG.blue, name = "feastOff", quiet = true, fn = function()
				Pop.setFeast(false)
			end }
		elseif blocked then
			act = { t = "Unavailable", off = true }
			line = "Royal Feast cannot be used on this account."
		else
			act = { t = "Equip", bg = BG.fresh, name = "feastOn", quiet = true, fn = function()
				Pop.setFeast(true)
			end }
		end
	elseif not configured then
		line = "Royal Feast is not on sale yet."
		act = { t = "Coming soon", off = true }
	elseif blocked then
		line = "Royal Feast is not available on this account."
		act = { t = "Unavailable", off = true }
	elseif qstate == "wait" and not quote then
		line = "One-time purchase in game"
		act = { t = "Checking...", off = true }
	elseif not quote or type(pools) ~= "table" then
		line = "The odds must be shown before a purchase."
		act = { t = "Try again", bg = BG.blue, name = "retry", fn = function()
			Net.quote(FEAST_ID)
			Pop.reshow()
		end }
	elseif os.clock() - (st.promptAt or -10) < 3 then
		line = "Confirm in the Roblox window"
		act = { t = "One moment...", off = true }
	elseif st.confirm == FEAST_ID then
		line = "Buy Royal Feast" .. (robux and (" for " .. commas(robux) .. " Robux") or "") .. "? You confirm the price in the Roblox window."
		close = { t = "Back", bg = BG.blue, name = "back", w = 0.55, fn = function()
			st.confirm = nil
			Pop.reshow()
		end }
		act = { price = robux and { "robux", commas(robux), "Confirm" } or nil, t = "Confirm", bg = BG.gum, name = "confirm", quiet = true, fn = Pop.confirmFeast }
	else
		line = (robux and (commas(robux) .. " Robux  •  ") or "") .. "One-time purchase in game  •  Activate after purchase"
		act = { price = robux and { "robux", commas(robux), "Buy" } or nil, t = "Buy", bg = BG.fresh, name = "buy", fn = function()
			st.confirm = FEAST_ID
			st.confirmAt = os.clock()
			Pop.reshow()
		end }
	end
	Pop.text(p, line, tall and 23 or 22, H("ffe66a"), { foot = true, gap = 8 })
	Pop.buttons(p, { close, act })
	Pop.finish(p)
end

-- one row of the Bag: picture, two lines, one control on the right. Returns row, button x, button w
function Pop.bagRow(p, lit)
	local rowH = K.btnH + 16
	local y = Pop.add(p, rowH, 8)
	local row = box(p.body, p.x, y, p.w, rowH, H("25396a"), 16, lit and 0.3 or 0.5, { Name = "Row", ZIndex = 3 })
	stroke(row, 3, lit and H("5fe9d4") or H("31558f"))
	local bw = K.tall and 176 or 200
	return row, rowH, bw
end

function Pop.bagTexts(row, rowH, bw, pw, title, sub)
	local tx = rowH + 10
	txt(row, { t = title, s = 28, x = tx, y = rowH * 0.1, w = pw - tx - bw - 22, h = rowH * 0.42, ax = "L", z = 4 })
	txt(row, { t = sub, s = 21, c = H("b3eaff"), font = FONT2, st = 0, x = tx, y = rowH * 0.54, w = pw - tx - bw - 22, h = rowH * 0.36, ax = "L", z = 4 })
end

function Pop.make.bag()
	local b = shopData()
	local eq = equippedId()
	local f = feastData()
	local p = Pop.begin("Bag", K.tall and K.popW or 860)
	local busy = st.pending ~= nil
	if eq then
		local left = b and num(b.portions, nil)
		Pop.text(p, "On your chain: " .. foodName(eq) .. (left and ("  •  " .. floor(left) .. " uses left") or ""), 27, H("fff36b"), { sh = true })
	else
		Pop.text(p, "Bare chain  •  you can always slam for free", 27, H("fff36b"), { sh = true })
	end
	local any = false
	for _, food in ipairs(FOODS) do
		local id = food.id
		local n = stockOf(id)
		if n > 0 then
			any = true
			local it = itemData(id)
			local row, rowH, bw = Pop.bagRow(p, eq == id)
			foodImg(row, id, 8, 4, rowH - 8, false, { ZIndex = 4 })
			Pop.bagTexts(row, rowH, bw, p.w, foodName(id), "+" .. fmtMult(num(it and it.bonus, 0)) .. " Luck  •  " .. n .. " left" .. (eq == id and "  •  on your chain" or ""))
			local spec = { name = "Use", x = p.w - bw - 10, y = (rowH - K.btnH) / 2, w = bw, h = K.btnH, z = 5 }
			if busy then
				spec.bg, spec.press = BG.slate, false
				local off = textButton(row, spec, "...", 30, H("d5daf0"))
				off.body.Active = false
			elseif eq == id then
				-- removing is always possible, also while purchases are unavailable
				spec.bg = BG.hot
				local rm = textButton(row, spec, "Remove", 30)
				U.onTap(rm.body, function()
					Net.request("equip", "baitEquip", false, id)
				end, "remove:" .. id, true)
			elseif eligible() then
				spec.bg = BG.fresh
				local use = textButton(row, spec, "Equip", 30)
				U.onTap(use.body, function()
					Net.request("equip", "baitEquip", id, id)
				end, "equip:" .. id, true)
			else
				spec.bg, spec.press = BG.slate, false
				local off = textButton(row, spec, "Unavailable", 26, H("d5daf0"))
				off.body.Active = false
			end
		end
	end
	if not any then
		Pop.text(p, b and "Your Bag is empty. A pack you buy shows up here." or "Waiting for the server...", 24, WHITE)
	end
	-- the Royal Feast switch
	do
		local owned = b ~= nil and f.owned == true
		local row, rowH, bw = Pop.bagRow(p, owned and f.on == true)
		img(row, ASSET.feast, 8, 4, rowH - 8, rowH - 8, { ZIndex = 4 })
		local sub
		if owned then
			sub = (f.on == true) and "Switched ON  •  doubles manual luck" or "Switched OFF  •  tap to use it"
		elseif f.configured == true then
			sub = "Permanent  •  not owned yet"
		else
			sub = "Permanent  •  coming soon"
		end
		Pop.bagTexts(row, rowH, bw, p.w, "Royal Feast  •  2× Luck", sub)
		local spec = { name = "Feast", x = p.w - bw - 10, y = (rowH - K.btnH) / 2, w = bw, h = K.btnH, z = 5 }
		if not owned then
			spec.bg = BG.blue
			local view = textButton(row, spec, "View", 30)
			U.onTap(view.body, function()
				Pop.show("feast")
			end, "bag:feast")
		elseif busy then
			spec.bg, spec.press = BG.slate, false
			local off = textButton(row, spec, "...", 30, H("d5daf0"))
			off.body.Active = false
		elseif f.on == true then
			spec.bg = BG.fresh
			local on = textButton(row, spec, "ON", 34)
			U.onTap(on.body, function()
				Pop.setFeast(false)
			end, "bag:feastOff", true)
		elseif eligible() then
			spec.bg = BG.slate
			local off = textButton(row, spec, "OFF", 34)
			U.onTap(off.body, function()
				Pop.setFeast(true)
			end, "bag:feastOn", true)
		else
			spec.bg, spec.press = BG.slate, false
			local off = textButton(row, spec, "Unavailable", 26, H("d5daf0"))
			off.body.Active = false
		end
	end
	-- the Aurora Pearl
	local a = auroraData()
	if a then
		local row, rowH, bw = Pop.bagRow(p, false)
		img(row, ASSET.pearl, 8, 4, rowH - 8, rowH - 8, { ZIndex = 4 })
		Pop.bagTexts(row, rowH, bw, p.w, "Aurora Pearl", a.owned == true and "Owned  •  base luck 5×, for good" or "Base luck 2× → 5×, for good")
		local spec = { name = "Aurora", x = p.w - bw - 10, y = (rowH - K.btnH) / 2, w = bw, h = K.btnH, z = 5 }
		if a.owned == true then
			U.pill(row, p.w - 160, (rowH - 46) / 2, 150, 46, "Owned", 24, { name = "Owned", bg = "8dfff0 0b9a9c", ring = "08081a", z = 5 })
		elseif busy then
			spec.bg, spec.press = BG.slate, false
			local off = textButton(row, spec, "...", 30, H("d5daf0"))
			off.body.Active = false
		else
			spec.btn = true
			local buy = pricePlate(row, spec, 34)
			if a.price ~= nil then
				U.setPrice(buy, "cash", money(a.price))
			else
				U.setPrice(buy, "word", "View")
			end
			U.onTap(buy.body, function()
				Pop.show("aurora")
			end, "bag:aurora")
		end
	end
	Pop.text(p, "Equipping and removing is free. One portion is used by each manual catch.", K.tall and 21 or 19, H("a5d4ff"), { st = 0, font = FONT2 })
	Pop.buttons(p, { { t = "Done", bg = BG.fresh, fn = Pop.dismiss, name = "done", quiet = true } })
	Pop.finish(p)
end

function Pop.make.odds()
	local id = st.oddsId or FOODS[1].id
	local quote, qstate = Net.quoteData(id)
	quote = type(quote) == "table" and quote or nil
	local p = Pop.begin("Odds")
	local eq = equippedId()
	local setup = eq and foodName(eq) or "Bare chain"
	if luckData().feast == true then
		setup = setup .. " + Royal Feast"
	end
	Pop.text(p, "Your setup: " .. setup, 28, H("fff36b"), { sh = true, gap = 6 })
	Pop.text(p, "Auto lifts use your food too (no Perfect, no Feast). 100× slams use no food and no Feast.", K.tall and 21 or 20, H("a5d4ff"), { st = 0, font = FONT2 })
	local pools = quote and quote.pools
	local list = { { t = "Done", bg = BG.fresh, fn = Pop.dismiss, name = "done", quiet = true } }
	if type(pools) == "table" then
		Pop.oddsBlock(p, quote, { a = pools.plain, aPerfect = pools.plainPerfect, b = pools.current, bPerfect = pools.currentPerfect }, { "Bare chain", "Your setup" })
	elseif qstate == "wait" then
		Pop.text(p, "Checking the odds...", 28, WHITE)
	else
		Pop.text(p, "The odds are not available right now.", 28, WHITE)
		list = { { t = "Close", bg = BG.hot, fn = Pop.dismiss, name = "done", quiet = true }, { t = "Try again", bg = BG.blue, name = "retry", fn = function()
			Net.quote(id)
			Pop.reshow()
		end } }
	end
	Pop.buttons(p, list)
	Pop.finish(p)
end

function Pop.make.aurora()
	local a = auroraData() or {}
	local p = Pop.begin("Aurora Pearl", K.tall and K.popW or 760)
	Pop.picture(p, "aurora", K.short and 150 or 200)
	Pop.text(p, "Base luck 2× → 5×", 40, H("fff36b"), { sh = true, gap = 8 })
	Pop.text(p, "Raises the base luck of every lift, for good. Food and Royal Feast stack on top of it.", 23, WHITE)
	local line = (a.price ~= nil and ("Price " .. money(a.price) .. "  •  ") or "") .. "Your cash " .. cashNowText()
	local cancel = { t = "Cancel", bg = BG.hot, fn = Pop.dismiss, name = "cancel", quiet = true, w = 0.55 }
	local act
	if a.owned == true then
		line = "You own the Aurora Pearl."
		Pop.text(p, line, 23, H("ffe66a"), { foot = true, gap = 8 })
		Pop.buttons(p, { { t = "Done", bg = BG.fresh, fn = Pop.dismiss, name = "done", quiet = true } })
		Pop.finish(p)
		return
	elseif st.pending then
		act = { t = "Buying...", off = true }
	elseif a.price == nil then
		act = { t = "Not ready", off = true }
	elseif st.confirm == "aurora" then
		line = "Buy the Aurora Pearl for " .. money(a.price) .. "?"
		cancel = { t = "Back", bg = BG.blue, name = "back", w = 0.55, fn = function()
			st.confirm = nil
			Pop.reshow()
		end }
		act = { price = { "cash", money(a.price), "Confirm" }, bg = BG.gum, name = "confirm", quiet = true, fn = function()
			if st.confirm ~= "aurora" or os.clock() - (st.confirmAt or 0) < 0.35 then
				return
			end
			st.confirm = nil
			Net.request("aurora", "buyAurora", nil, nil)
		end }
	else
		act = { price = { "cash", money(a.price), "Buy" }, bg = BG.fresh, name = "buy", fn = function()
			st.confirm = "aurora"
			st.confirmAt = os.clock()
			Pop.reshow()
		end }
	end
	Pop.text(p, line, 23, H("ffe66a"), { foot = true, gap = 8 })
	Pop.buttons(p, { cancel, act })
	Pop.finish(p)
end

-- a confirmed purchase: arg = { id, name, uses, stock, equipped } exactly as the server reported it
function Pop.make.bought(arg)
	arg = type(arg) == "table" and arg or {}
	local id = arg.id
	local p = Pop.begin(tostring(arg.name or foodName(id)), K.tall and K.popW or 760)
	Pop.picture(p, id, K.short and 150 or 210)
	local uses = floor(num(arg.uses, 5))
	Pop.text(p, "+" .. uses .. " uses!", 46, H("8dff5a"), { sh = true, gap = 6 })
	local stock = floor(num(arg.stock, stockOf(id)))
	local have = Pop.text(p, "You have " .. stock, 32, H("fff36b"), { sh = true, gap = 8 })
	if not st.popQuiet and stock > uses - 1 then
		local from = math.max(0, stock - uses)
		setT(have, "You have " .. from)
		local t0 = os.clock()
		animate({ kind = "fn", obj = have, fn = function()
			local k = clamp((os.clock() - t0 - 0.25) / 0.8, 0, 1)
			setT(have, "You have " .. floor(from + (stock - from) * (1 - (1 - k) * (1 - k)) + 0.5))
			return k >= 1
		end })
	end
	local eq = equippedId()
	local onChain = (eq == id) or (eq == nil and arg.equipped == true)
	local list = { { t = "Done", bg = onChain and BG.fresh or BG.blue, fn = Pop.dismiss, name = "done", quiet = true } }
	if onChain then
		Pop.text(p, "Loaded on your chain. Go slam!", 24, WHITE)
	else
		Pop.text(p, "Kept in your Bag" .. (eq and ("  •  " .. foodName(eq) .. " stays on your chain") or ""), 24, WHITE)
		if st.pending then
			list[2] = { t = "One moment...", off = true }
		elseif eligible() and stockOf(id) > 0 then
			list[2] = { t = "Equip now", bg = BG.fresh, name = "equipNow", quiet = true, fn = function()
				Net.request("equip", "baitEquip", id, id)
			end }
		end
	end
	Pop.buttons(p, list)
	Pop.finish(p)
end

-- a purchase the server confirmed (a Bought notice, or the snapshot that shows the new stock)
function Pop.celebrate(info)
	local now = os.clock()
	local last = st.lastBought
	if last and last.id == info.id and now - last.at < 4 then
		return
	end
	st.lastBought = { id = info.id, at = now }
	U.sound("buy")
	if st.open and ui.root then
		FX.coins(st.vw / 2, st.vh * 0.6)
		st.popup, st.popupArg, st.confirm, st.wantConfirm, st.popQuiet = "bought", info, nil, nil, false
		Pop.draw()
	end
end

----------------------------------------------------------------------------------------
-- words from the server: quotes, notices, snapshots
----------------------------------------------------------------------------------------
-- BaitOffer (id, quote | nil). The module listens itself; a forwarded call lands here too.
function BaitShop.offer(id, quote)
	if type(id) ~= "string" then
		return
	end
	if type(quote) == "table" then
		st.quotes[id] = { state = "ok", data = quote, at = os.clock() }
	else
		st.quotes[id] = { state = "none", at = os.clock() }
	end
	if st.open and Pop.uses(id) then
		if st.confirm == id then
			st.confirm = nil -- a new quote: what was being confirmed may have changed
		end
		if st.wantConfirm == id then
			st.wantConfirm = nil
			if type(quote) == "table" and st.popup == "item" and not st.pending then
				-- the refreshed quote is here: ask the player again (never buy by itself)
				st.confirm = id
				st.confirmAt = os.clock()
			end
		end
		Pop.reshow()
	end
end

-- the equip effects (sound, sweep, toast), at most once per change
function V.equipFx(kind, id, on)
	local key = kind .. ":" .. tostring(id) .. ":" .. tostring(on)
	local now = os.clock()
	if st.lastEquip and st.lastEquip.key == key and now - st.lastEquip.at < 3 then
		return
	end
	st.lastEquip = { key = key, at = now }
	local bought = st.lastBought
	if kind == "bait" and bought and bought.id == id and now - bought.at < 3 then
		return -- the pack just bought went straight onto the chain: the purchase cue already plays
	end
	U.sound("equip")
	if not (st.open and ui.root) then
		return
	end
	if kind == "feast" then
		FX.sweep(ui.feastBand, ui.feastBandG, ui.feastSc)
		U.toast(on and "Royal Feast is ON  •  2× manual luck" or "Royal Feast switched off")
	elseif id then
		local i = FOOD_AT[id]
		local c = i and cards[i]
		if c then
			if c.page ~= st.page and not st.popup then
				V.setPage(c.page)
			end
			FX.sweep(c.band, c.bandG, c.sc)
		end
		U.toast(foodName(id) .. " is on your chain")
	else
		U.toast("Bare chain. You can still slam for free.")
	end
end

function BaitShop.notice(kind, data)
	data = type(data) == "table" and data or {}
	if kind == "Bought" then
		if data.kind == "bait" and FOOD_AT[data.id] then
			st.pending = nil
			Pop.celebrate({ id = data.id, name = data.name, uses = data.uses, stock = data.stock, equipped = data.equipped == true })
			V.refresh(true)
		elseif data.kind == "aurora" then
			st.pending = nil
			U.sound("buy")
			if st.open and ui.root then
				FX.coins(st.vw / 2, st.vh * 0.6)
				if st.popup == "aurora" then
					Pop.dismiss()
				else
					Pop.reshow()
				end
				U.toast("Aurora Pearl! Base luck is 5× for good")
			end
			V.refresh(true)
		end
	elseif kind == "Equipped" then
		if data.kind == "bait" then
			if st.pending and st.pending.kind == "equip" then
				st.pending = nil
			end
			V.equipFx("bait", (type(data.id) == "string") and data.id or nil, true)
			V.refresh(true)
			if st.popup == "bought" then
				Pop.dismiss()
			else
				Pop.reshow()
			end
		elseif data.kind == "feast" then
			if st.pending and st.pending.kind == "feast" then
				st.pending = nil
			end
			V.equipFx("feast", nil, data.on == true)
			V.refresh(true)
			Pop.reshow()
		end
	elseif kind == "Denied" then
		local action = data.action
		local reason = tostring(data.reason)
		local mine = action == "baitBuy" or action == "baitEquip" or action == "feastSet" or action == "baitQuote" or action == "buyAurora"
			or ((action == "prompt" or action == "offer") and data.key == "feast")
		if not mine and action == nil and st.pending then
			mine = true -- a denial without a name while one of this shop's requests is waiting
		end
		if not mine then
			return
		end
		local pend = st.pending
		st.pending = nil
		if reason == "Stale" then
			-- the quote expired or changed: ask the server again, then ask the player again
			local id = (type(data.id) == "string" and data.id) or (pend and pend.id) or (st.popup == "item" and st.popupArg) or nil
			if id and (FOOD_AT[id] or id == FEAST_ID) then
				if st.popup == "item" and st.popupArg == id then
					st.wantConfirm = id
				end
				Net.quote(id)
			end
			U.toast("The price was checked again. Please confirm once more.")
		elseif reason == "Unavailable" then
			st.blockedUntil = os.clock() + 45
			U.toast("Bait is not available on this account right now")
		elseif reason == "Locked" then
			local need = num(data.needDepth, nil)
			U.toast(need and ("Land at " .. commas(need) .. " m to unlock this food") or "Land deeper to unlock this food")
		else
			U.toast(DENIED_TEXT[reason] or "That did not go through")
		end
		U.sound("deny")
		V.refresh(true)
		Pop.reshow()
	end
end

function BaitShop.setSnapshot(snap)
	if type(snap) ~= "table" then
		return
	end
	local before = st.snap
	local hadShop = type(before.baitShop) == "table"
	local wasOwned = hadShop and type(before.baitShop.feast) == "table" and before.baitShop.feast.owned == true
	local wasEq = hadShop and before.baitShop.equipped or nil
	local wasOn = hadShop and type(before.baitShop.feast) == "table" and before.baitShop.feast.on == true
	st.snap = snap
	st.cashAt = 0
	-- a request the snapshot already answers (a Notice may not be forwarded, or may come later)
	local pend = st.pending
	if pend then
		if pend.kind == "buy" and pend.id and stockOf(pend.id) > pend.stock then
			st.pending = nil
			local n = stockOf(pend.id)
			Pop.celebrate({ id = pend.id, name = foodName(pend.id), uses = n - pend.stock, stock = n, equipped = equippedId() == pend.id })
		elseif pend.kind == "equip" and ((pend.value == false and equippedId() == nil) or (pend.value ~= false and equippedId() == pend.value)) then
			st.pending = nil
			if st.popup == "bought" then
				Pop.dismiss()
			end
		elseif pend.kind == "feast" and (feastData().on == true) == (pend.value == true) then
			st.pending = nil
		elseif pend.kind == "aurora" and auroraData() and auroraData().owned == true then
			st.pending = nil
			if st.popup == "aurora" then
				Pop.dismiss()
			end
		end
	end
	if hadShop and shopData() then
		local eq = equippedId()
		if eq ~= wasEq and (eq ~= nil or (pend and pend.kind == "equip")) then
			V.equipFx("bait", eq, true)
		end
		local f = feastData()
		if (f.on == true) ~= wasOn and f.owned == true and wasOwned then
			V.equipFx("feast", nil, f.on == true)
		end
		if f.owned == true and not wasOwned then
			-- the pass was bought (the server checked it): show the sheet so the player can equip it
			U.sound("buy")
			if st.open and ui.root then
				FX.coins(st.vw / 2, st.vh * 0.6)
				U.toast("Royal Feast is yours!")
				Pop.show("feast")
			end
		end
	end
	local ctx = context()
	local changed = ctx ~= st.ctx
	st.ctx = ctx
	if st.open then
		local sigBefore = st.sig
		V.refresh(false)
		if st.popup then
			if changed and not st.pending and (st.popup == "item" or st.popup == "feast" or st.popup == "odds") then
				-- loadout, base luck or catch zone changed: the shown odds are old, ask again
				local id = (st.popup == "item" and st.popupArg) or (st.popup == "feast" and FEAST_ID) or st.oddsId
				if id then
					Net.quote(id)
				end
				Pop.reshow()
			elseif st.sig ~= sigBefore then
				Pop.reshow()
			end
		end
	end
end

----------------------------------------------------------------------------------------
-- frame update, input
----------------------------------------------------------------------------------------
function U.step(dt)
	if not st.open or not ui.root then
		return
	end
	st.acc = (st.acc or 0) + dt
	if st.acc >= 1 / 30 then
		stepAnim(math.min(st.acc, 0.1))
		st.acc = 0
	end
	V.cashTick(false)
end

function U.onInput(input, processed)
	if not st.open or os.clock() - st.openedAt < 0.2 then
		return
	end
	local code = input.KeyCode
	if code == Enum.KeyCode.Escape or code == Enum.KeyCode.ButtonB or (code == Enum.KeyCode.B and not processed) then
		if st.popup then
			Pop.dismiss()
		else
			BaitShop.close()
		end
	elseif st.popup then
		if code == Enum.KeyCode.DPadDown or code == Enum.KeyCode.DPadUp or code == Enum.KeyCode.DPadLeft or code == Enum.KeyCode.DPadRight then
			pcall(function()
				local cur = GuiService.SelectedObject
				if (cur == nil or not cur:IsDescendantOf(ui.gui)) and ui.popup then
					GuiService.SelectedObject = ui.popup.focus or ui.popup.exit
				end
			end)
		end
	elseif not ui.keysBound and (code == Enum.KeyCode.ButtonL1 or (code == Enum.KeyCode.Left and UIS:GetFocusedTextBox() == nil)) then
		V.turn(-1)
	elseif not ui.keysBound and (code == Enum.KeyCode.ButtonR1 or (code == Enum.KeyCode.Right and UIS:GetFocusedTextBox() == nil)) then
		V.turn(1)
	elseif code == Enum.KeyCode.DPadDown or code == Enum.KeyCode.DPadUp or code == Enum.KeyCode.DPadLeft or code == Enum.KeyCode.DPadRight then
		-- first pad press with nothing selected: start on the first card of the page
		pcall(function()
			local cur = GuiService.SelectedObject
			if cur == nil or not cur:IsDescendantOf(ui.gui) then
				local c = cards[st.first]
				GuiService.SelectedObject = c and c.body or ui.closeBtn
			end
		end)
	end
end

-- Left / Right and the shoulder buttons turn the page while the shop is open. They are taken through
-- ContextActionService (and sunk), because the camera binds the arrow keys there and would hide them
-- from InputBegan. When the binding fails the InputBegan handler above does the same.
function U.bindKeys(on)
	if ui.preview then
		return
	end
	ui.keysBound = false
	pcall(function()
		local CAS = game:GetService("ContextActionService")
		CAS:UnbindAction("BaitShopPage")
		if on then
			CAS:BindActionAtPriority("BaitShopPage", function(_, state, input)
				if not st.open then
					return Enum.ContextActionResult.Pass
				end
				if state == Enum.UserInputState.Begin and not st.popup and UIS:GetFocusedTextBox() == nil then
					local code = input.KeyCode
					V.turn((code == Enum.KeyCode.Left or code == Enum.KeyCode.ButtonL1) and -1 or 1)
				end
				return Enum.ContextActionResult.Sink
			end, false, 3000, Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1)
			ui.keysBound = true
		end
	end)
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
			ui.blur = new("BlurEffect", { Name = "BaitShopBlur", Size = 10 }, cam)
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
			-- rebuild for the new screen, keeping the first visible food, the open dialog and its step
			local popup, arg, confirm = st.popup, st.popupArg, st.confirm
			V.build()
			if popup then
				st.popup, st.popupArg, st.confirm, st.popQuiet = popup, arg, confirm, true
				Pop.draw()
				st.popQuiet = false
			end
		end)
	end
	conns[#conns + 1] = ui.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
	conns[#conns + 1] = UIS.InputBegan:Connect(function(input, processed)
		local ok, err = pcall(U.onInput, input, processed)
		if not ok then
			warn("[BaitShop] input failed: " .. tostring(err))
		end
	end)
	conns[#conns + 1] = UIS.InputChanged:Connect(function(input)
		if drag then
			pcall(U.dragMove, input)
		end
	end)
	conns[#conns + 1] = UIS.InputEnded:Connect(function(input)
		if drag then
			pcall(U.dragEnd, input)
		end
	end)
	conns[#conns + 1] = RunService.RenderStepped:Connect(function(dt)
		local ok, err = pcall(U.step, dt)
		if not ok and not st.stepWarned then
			st.stepWarned = true
			warn("[BaitShop] frame update failed: " .. tostring(err))
		end
	end)
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
function BaitShop.init(o)
	if type(o) == "table" then
		opt.remotes, opt.money, opt.sfx, opt.cashNow, opt.fire = o.remotes, o.money, o.sfx, o.cashNow, o.fire
		if o.reducedMotion ~= nil then
			BaitShop.reducedMotion = o.reducedMotion == true
		end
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
	local old = playerGui:FindFirstChild("OceanBaitShop")
	if old then
		old:Destroy()
	end
	local gui = new("ScreenGui", { Name = "OceanBaitShop", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 36, Enabled = false }, nil)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	pcall(function()
		gui.ClipToDeviceSafeArea = false
	end)
	gui.Parent = playerGui
	ui.gui = gui
	U.connect()
	task.spawn(Net.listen)
	-- build the (hidden) board a little later, so the first visit opens without a hitch
	task.delay(5, function()
		if ui.gui and not ui.root and not ui.preview then
			local ok, err = pcall(V.build)
			if not ok then
				warn("[BaitShop] early build failed: " .. tostring(err))
			end
		end
	end)
end

function BaitShop.isOpen()
	return st.open == true
end

function BaitShop.open(tab)
	if not ui.gui then
		return
	end
	Net.listen()
	local cls, u, vw, vh = metrics()
	if not ui.root or cls ~= st.cls or math.abs(u - st.u) > 1e-4 or math.abs(vw - st.vw) > 0.5 or math.abs(vh - st.vh) > 0.5 then
		V.build()
	end
	local was = st.open
	st.open = true
	U.show(ui.gui, true)
	if not was then
		st.openedAt = os.clock()
		st.ctx = context()
		-- start on the page of the food on the chain, else of the deepest food the player unlocked
		local at = FOOD_AT[equippedId() or ""]
		if not at then
			for i, food in ipairs(FOODS) do
				local it = itemData(food.id)
				if it and it.unlocked == true then
					at = i
				end
			end
		end
		V.setPage(floor(((at or 1) - 1) / K.count) + 1, true)
	end
	V.refresh(true)
	if not was then
		pop(ui.boardScale, 0.72, 0.34)
		U.sound("open")
		U.blur(true)
		U.bindKeys(true)
		local c = cards[st.first]
		U.select(c and c.body or ui.closeBtn)
	end
	if tab == "bag" or tab == "odds" then
		Pop.show(tab)
	elseif tab == "shop" and st.popup then
		Pop.dismiss()
	end
end

function BaitShop.close()
	if not st.open then
		return
	end
	Pop.clear()
	st.popup, st.popupArg, st.confirm, st.wantConfirm = nil, nil, nil, nil
	if ui.curtain then
		ui.curtain.Visible = false
	end
	st.open = false
	drag = nil
	U.show(ui.gui, false)
	U.sound("close")
	U.blur(false)
	U.bindKeys(false)
	U.select(nil)
end

function BaitShop.setReducedMotion(on)
	BaitShop.reducedMotion = on == true
	if ui.root and st.open then
		stepAnim(0)
	end
end

function BaitShop.setSound(on)
	BaitShop.soundOn = on == true
	if not BaitShop.soundOn then
		for _, s in pairs(ui.sounds) do
			pcall(function()
				s:Stop()
			end)
		end
	end
end

----------------------------------------------------------------------------------------
-- Edit-mode look test (never used by the game): builds the same UI under `parent` from a given
-- snapshot. opts = { size = Vector2, tab, page, popup, popupArg, quotes = { id = quote | false | "wait" },
-- feastOffer = offer, perfect = bool, confirm = id, motion = bool, money = fn, fire = fn, images = map }
----------------------------------------------------------------------------------------
function BaitShop._destroy()
	for _, c in ipairs(ui.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	ui.conns = {}
	for _, key in ipairs({ "offerConn", "passConn" }) do
		if ui[key] then
			pcall(function()
				ui[key]:Disconnect()
			end)
			ui[key] = nil
		end
	end
	U.blur(false)
	U.bindKeys(false)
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
	ui.root, ui.popup, ui.curtain, ui.toast, ui.force, ui.strip, ui.fx, ui.popLayer = nil, nil, nil, nil, nil, nil, nil, nil
	ui.preview, ui.inPop = false, false
	table.clear(anim)
	table.clear(dyn)
	table.clear(cards)
	table.clear(ui.taps)
	ui.popNames = {}
	st.open, st.inited, st.popup, st.popupArg, st.quotes, st.snap = false, false, nil, nil, {}, {}
	st.pending, st.confirm, st.wantConfirm, st.feastOffer, st.blockedUntil, st.lastBought, st.lastEquip = nil, nil, nil, nil, 0, nil, nil
	st.perfect, st.first, st.page, st.sig, st.ctx = false, 1, 1, "", ""
	drag = nil
end

function BaitShop._preview(parent, snap, o)
	o = o or {}
	BaitShop._destroy()
	ui.preview = true
	ui.force = { size = o.size }
	opt.fire = (type(o.fire) == "function") and o.fire or nil
	opt.money = o.money
	if type(o.images) == "table" then
		assetIds, assetLooked = o.images, true -- creature portraits handed in (no require in Edit mode)
	end
	BaitShop.reducedMotion = o.motion ~= true
	if parent:IsA("LayerCollector") then
		ui.gui = new("Frame", { Name = "OceanBaitShop", BackgroundTransparency = 1, BorderSizePixel = 0, Size = S(1, 1) }, parent)
	else
		ui.gui = new("ScreenGui", { Name = "OceanBaitShop", IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 86 }, parent)
	end
	U.show(ui.gui, false)
	if type(snap) == "table" then
		BaitShop.setSnapshot(snap)
	end
	st.perfect = o.perfect == true
	BaitShop.open(o.tab)
	if o.page then
		V.setPage(o.page, true)
	end
	if o.popup then
		Pop.show(o.popup, o.popupArg)
	end
	if type(o.feastOffer) == "table" then
		Net.feastOffer(o.feastOffer)
	end
	if type(o.quotes) == "table" then
		for id, q in pairs(o.quotes) do
			if q ~= "wait" then
				BaitShop.offer(id, (type(q) == "table") and q or nil)
			end
		end
	end
	if o.confirm then
		st.confirm = o.confirm
		st.confirmAt = os.clock() - 1
		Pop.reshow()
	end
	BaitShop._step(0)
	return ui.gui
end

function BaitShop._step(dt)
	if ui.root then
		stepAnim(dt or 1 / 30)
		V.cashTick(true)
	end
end

-- run a registered tap by name ("card:<id>", "feast", "feastButton", "bag", "odds", "aurora", "prev",
-- "next", "close", and inside dialogs "buy", "confirm", "back", "cancel", "timing", "retry", "done",
-- "equip:<id>", "remove:<id>", "equipNow", "feastOn", "feastOff", "bag:feast", "bag:feastOn",
-- "bag:feastOff", "bag:aurora", "pop:x")
function BaitShop._tap(name)
	local fn = ui.taps[name]
	if fn then
		fn()
		return true
	end
	return false
end

function BaitShop._state()
	local names = {}
	for name in pairs(ui.taps) do
		names[#names + 1] = name
	end
	table.sort(names)
	return {
		open = st.open, popup = st.popup, popupArg = st.popupArg, page = st.page, first = st.first, pending = st.pending and st.pending.kind or nil,
		confirm = st.confirm, wantConfirm = st.wantConfirm, perfect = st.perfect, cls = st.cls, u = st.u, vw = st.vw, vh = st.vh, W = K.W, H = K.H,
		eligible = eligible(), taps = names, anim = #anim,
	}
end

return BaitShop
