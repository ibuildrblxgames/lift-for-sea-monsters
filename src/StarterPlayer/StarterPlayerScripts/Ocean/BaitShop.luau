--!nonstrict
-- LIFT THE OCEAN! / BaitShop (client), phase 17.
--
-- The old Bait Shop screen (packs of 5 uses, quotes, confirm steps, the bag and odds dialogs) is GONE:
-- nothing in this module can open it any more. The ONE bait shop is the owner's kit LocalScript
-- StarterPlayerScripts.BaitMarket (permanent bait: one tap buys and equips). This module is its host:
--   * it binds the kit's bridge once: MarketBridge.attach(ReplicatedStorage.Ocean.Net.Market, details)
--     and opens / closes the kit's shop through MarketBridge.open(true / false);
--   * it tells the kit about OUTSIDE changes only (MarketBridge.refresh(): a new snapshot whose
--     ownership, selection, Feast switch, unlocks or affordability differ from what the kit last got);
--   * it draws the separately accessible, labelled DETAILS view (the kit's "Details" button):
--     openExistingDetails(fetchQuote) -> the server's quote for any of the 12 baits or "royal_feast",
--     fetched on demand: six equally likely species, the six rarities before / after for ordinary and
--     Perfect shots, all 36 species x rarity outcomes, the size / mutation / earnings rolls and the
--     depth rules. Buying never opens it. Exact weights are kept until the text is written.
--   * the Aurora Pearl (the one-time cash upgrade of the base luck, Shop "buyAurora") was only sold in
--     the old screen: its row lives in the Details view now.
-- It decides nothing: every number comes from the server (the quote, the snapshot).
--
-- API
--   BaitShop.init({ fire = function(remoteName, ...), money = function(digits) -> "$8Qa",
--                   sfx = Sfx | nil, toast = function(text) | nil, reducedMotion = bool })
--   BaitShop.open()            opens the kit's shop (false while the server's Market remote is missing)
--   BaitShop.close()           closes the Details view and the kit's shop
--   BaitShop.isOpen()          the kit's shop or the Details view is on screen
--   BaitShop.setSnapshot(snapshot)   BaitShop.notice(kind, data)   BaitShop.setReducedMotion(bool)
--   BaitShop._preview(parent, opts)  BaitShop._tap(name)  BaitShop._state()  BaitShop._destroy()
--                              Edit-mode test of the Details view only (never used by the game)

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local SV = nil -- (phase 20) the expansion's display data (3D portraits of the 36)
pcall(function()
	SV = require(script.Parent:WaitForChild("SpeciesView", 5))
end)

----------------------------------------------------------------------------------------
-- assets and display tables
----------------------------------------------------------------------------------------
local ASSET = {
	atlas = 122259461313521, -- Bait-Atlas.png, twelve 256 px cells from the upper left
	frontier = 101891606872856, -- (phase 28) Frontier.png: baits 13..22, ten 256 px cells, four across
	feast = 115245959812467, -- 13-royal_feast.png
	cash = 118885341939877, pearl = 72713807934300, scales = 115741918297112, studs = 78054431653619,
}
local SOUND = { open = 138505444069083, click = 89600128628705, close = 81077286184247, buy = 92145154841068, equip = 123738514119890 }
-- the kit's twelve baits (the same list as the kit's shop; shown while no quote has arrived, and
-- used to tell whether a snapshot differs from the kit's last state). The server's quote wins.
local FOODS = {
	{ id = "bread_bite", name = "Bread Bite", depth = 0, price = "40" },
	{ id = "reef_shrimp", name = "Reef Shrimp", depth = 50, price = "1600" },
	{ id = "kelp_roll", name = "Kelp Roll", depth = 200, price = "200000" },
	{ id = "glow_rings", name = "Glow Rings", depth = 500, price = "48000000" },
	{ id = "lantern_roe", name = "Lantern Roe", depth = 1000, price = "38400000000" },
	{ id = "crown_claw", name = "Crown Claw", depth = 2500, price = "19200000000000" },
	{ id = "abyss_tuna", name = "Abyss Tuna", depth = 5000, price = "14400000000000000" },
	{ id = "lava_lobster", name = "Lava Lobster", depth = 10000, price = "168000000000000000000" },
	{ id = "frost_snail", name = "Frost Snail", depth = 25000, price = "672000000000000000000000" },
	{ id = "trident_sushi", name = "Trident Sushi", depth = 50000, price = "14000000000000000000000000000" },
	{ id = "voidberry", name = "Voidberry", depth = 100000, price = "192000000000000000000000000000000" },
	{ id = "cosmic_starfruit", name = "Cosmic Starfruit", depth = 500000, price = "32000000000000000000000000000000000000" },
	-- (phase 28) Beyond Cosmic: the ten Frontier baits (the second sheet)
	{ id = "lantern_mochi", name = "Lantern Mochi", depth = 1000000, price = "640000000000000000000000000000000000000000" },
	{ id = "crystal_pear", name = "Crystal Pear", depth = 2000000, price = "64000000000000000000000000000000000000000000" },
	{ id = "storm_waffle", name = "Storm Waffle", depth = 3000000, price = "6400000000000000000000000000000000000000000000" },
	{ id = "honey_dipper", name = "Honey Dipper", depth = 4000000, price = "640000000000000000000000000000000000000000000000" },
	{ id = "taffy_twist", name = "Taffy Twist", depth = 5000000, price = "64000000000000000000000000000000000000000000000000" },
	{ id = "bamboo_bao", name = "Bamboo Bao", depth = 6000000, price = "6400000000000000000000000000000000000000000000000000" },
	{ id = "cog_cookie", name = "Cog Cookie", depth = 7000000, price = "640000000000000000000000000000000000000000000000000000" },
	{ id = "aurora_pop", name = "Aurora Pop", depth = 8000000, price = "64000000000000000000000000000000000000000000000000000000" },
	{ id = "rose_macaron", name = "Rose Macaron", depth = 9000000, price = "6400000000000000000000000000000000000000000000000000000000" },
	{ id = "heart_nectar", name = "Heart Nectar", depth = 10000000, price = "640000000000000000000000000000000000000000000000000000000000" },
}
local FOOD_AT = {}
for i, f in ipairs(FOODS) do
	FOOD_AT[f.id] = i
end
local FEAST_ID = "royal_feast"
local ZONES = { "Shallows", "Coral Kingdom", "Kelp Forest", "Twilight Zone", "Midnight Zone", "Sunken City", "The Abyss", "Volcanic Trench", "Ancient Ocean", "Atlantis", "The Void", "Cosmic Ocean", "Lanternwake", "Glass Orchard", "Thunderhead Reef", "Honeycomb Hollow", "Moonlit Carnival", "Jade Dragon Pass", "Clockwork Gulf", "Ribbon Aurora", "Blooming Eclipse", "The Worldheart" }
local TIER_NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local TINT_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" }
local WHY_TEXT = {
	Unavailable = "The odds are not available on this account right now.",
	Unconfigured = "Royal Feast is not on sale yet.",
	Refresh = "Your landing zone changed. Tap Refresh.",
	DisableFeast = "Royal Feast is switched on without the pass. Switch it off in the shop, then tap Refresh.",
	Invalid = "The odds of this item could not be worked out.",
}
local DENIED_TEXT = {
	NotEnoughCoins = "Not enough cash yet", Busy = "Finish this lift first", SaveFailed = "Could not save. Nothing was spent.",
	Owned = "You already own that", AlreadyOwned = "You already own that", Unavailable = "That is not available right now", TooSoon = "One moment, then try again",
}
-- the paid random items rule: a rounded list carries this notice
local ROUNDING_NOTE = "Probabilities are rounded; total of displayed individual probabilities may not equal 100%."

----------------------------------------------------------------------------------------
-- colours, fonts, small helpers (the visual language of the game's shop popups)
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
local clamp, floor = math.clamp, math.floor

local BaitShop = {}
BaitShop.reducedMotion = false

local opt = { fire = nil, money = nil, sfx = nil, toast = nil }
local ui = { gui = nil, layer = nil, curtain = nil, popup = nil, sounds = {}, taps = {}, conns = {}, preview = false, force = nil, shadowOf = setmetatable({}, { __mode = "k" }) }
local st = {
	snap = {}, inited = false,
	-- the kit's shop
	bridge = nil, bound = false, shade = nil, marketOpen = false, kit = nil, kitSig = nil, kitAt = 0, snapAt = 0, askedFor = nil, inFlight = 0,
	-- the Details view
	open = false, id = nil, fetch = nil, quotes = {}, col = 3, perfect = false, msg = nil, msgGen = 0, ctx = "", layoutGen = 0,
	aurora = nil, -- { at }: a "buyAurora" request waiting for the server's word
	cls = "wide", u = 1, vw = 1600, vh = 1010,
}
local K = {}
local U, D, M = {}, {}, {}

local function num(v, default)
	if type(v) == "number" and v == v then
		return v
	end
	return default
end

local function commas(n)
	local s = string.format("%.0f", math.abs(num(n, 0)))
	local out = string.gsub(string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,"))), "^,", "")
	return out
end

local function trimNum(n, decimals)
	local s = string.format("%." .. decimals .. "f", n)
	if string.find(s, ".", 1, true) then
		s = string.gsub(s, "0+$", "")
		s = string.gsub(s, "%.$", "")
	end
	return s
end

local function fmtMult(m)
	m = num(m, nil)
	return m and (trimNum(m, 2) .. "×") or "-"
end

-- (phase 25) a LUCK readout is a whole number: rounded half up, at least 1 (the luck itself and the
-- odds tables are unchanged; income multipliers keep fmtMult)
local function luckMult(m)
	m = num(m, nil)
	return m and (commas(math.floor(math.max(1, m) + 0.5)) .. "×") or "-"
end

-- A chance as text, straight from the exact weights: weight / total. Rounded only here, to at least
-- four decimal places and at least four places beyond the first non-zero digit (trailing zeros are
-- dropped); a positive chance is never written as zero.
local function pctText(weight, total)
	weight, total = num(weight, nil), num(total, nil)
	if not weight or not total or total <= 0 or weight < 0 then
		return "-"
	end
	if weight == 0 then
		return "0%"
	end
	local p = 100 * weight / total
	local decimals = 4
	if p < 1 then
		decimals = clamp(math.ceil(-math.log10(p)) + 4, 4, 14)
	end
	return trimNum(p, decimals) .. "%"
end

local function still()
	return BaitShop.reducedMotion == true
end

-- cash text through the caller's formatter (display only); without one the shared Cash.short
local cashModule, cashLooked = nil, false
local function cashMod()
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
	local mod = cashMod()
	if mod then
		local ok, text = pcall(mod.short, tostring(s))
		if ok and type(text) == "string" then
			return text
		end
	end
	return "$" .. tostring(s)
end
-- is digit string a < digit string b? nil when it cannot be told
local function cashLess(a, b)
	local mod = cashMod()
	local big = mod and mod.BigCash
	if type(big) == "table" and type(big.compare) == "function" and type(a) == "string" and type(b) == "string" then
		local ok, order = pcall(big.compare, a, b)
		if ok and type(order) == "number" then
			return order < 0
		end
	end
	return nil
end

-- creature portraits (the game's shared AssetIds, "creature/<Catalog id>"); a quote may name a species
-- by its kit id, so both spellings are tried
local assetIds, kitToCatalog, assetLooked = nil, nil, false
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
		pcall(function()
			local mod = cashMod()
			if mod and type(mod.kitId) == "table" then
				kitToCatalog = {}
				for catalogId, kitId in pairs(mod.kitId) do
					kitToCatalog[kitId] = catalogId
				end
			end
		end)
	end
	if not assetIds or type(id) ~= "string" then
		return ""
	end
	local v = assetIds["creature/" .. id]
	if type(v) ~= "string" and kitToCatalog and kitToCatalog[id] then
		v = assetIds["creature/" .. kitToCatalog[id]]
	end
	return type(v) == "string" and v or ""
end

local function offerName(id)
	if id == FEAST_ID then
		return "Royal Feast"
	end
	local i = FOOD_AT[id]
	return i and FOODS[i].name or tostring(id)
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

-- "hex[@pos] hex[@pos] ..." -> ColorSequence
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

local function box(parent, x, y, w, h, color, radius, alpha, props)
	local f = fr(parent, x, y, w, h, props)
	f.BackgroundTransparency = alpha or 0
	f.BackgroundColor3 = color or WHITE
	if radius then
		corner(f, radius)
	end
	return f
end

-- display text. o = { t, s, c, x, y, w, h, ax, ay, st (0 = none), sh (hard drop shadow), wrap, z, name,
-- font }. Shrinks to its box.
local function txt(parent, o)
	local size = o.s or 30
	local props = {
		Name = o.name or "T", BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = o.font or FONT, Text = o.t or "",
		TextSize = size, TextColor3 = o.c or WHITE, ZIndex = o.z or 3,
		Position = O(o.x or 0, o.y or 0), Size = (o.w and O(o.w, o.h or size * 1.2)) or S(1, 1), AnchorPoint = V0,
		TextXAlignment = AX[o.ax or "C"], TextYAlignment = AY[o.ay or "M"], TextWrapped = o.wrap == true,
	}
	local thick = o.st or math.max(1.2, size * 0.094)
	local function make(p, parentTo)
		local l = new("TextLabel", p, parentTo)
		l.TextScaled = true
		new("UITextSizeConstraint", { MaxTextSize = size, MinTextSize = math.min(7, size) }, l)
		if thick > 0 then
			stroke(l, thick, INK, 0, true)
		end
		return l
	end
	if o.sh then
		local face = props.TextColor3
		props.TextColor3 = INK
		props.Name = (o.name or "T") .. "Shadow"
		local shadow = make(props, parent)
		props.TextColor3 = face
		props.Name = "Face"
		props.Position = O(0, -math.max(1.5, size * 0.087))
		props.Size = S(1, 1)
		local l = make(props, shadow)
		ui.shadowOf[l] = shadow
		return l
	end
	return make(props, parent)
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

-- an offer's picture: a bait's cell of the atlas, or the Royal Feast image
local function offerImg(parent, id, x, y, d, props)
	local i = FOOD_AT[id]
	if not i then
		return img(parent, (id == FEAST_ID) and ASSET.feast or "", x, y, d, d, props)
	end
	local k, sheet = i - 1, ASSET.atlas
	if i >= 13 then
		k, sheet = i - 13, ASSET.frontier -- (phase 28) the second sheet
	end
	local pic = img(parent, sheet, x, y, d, d, props)
	pic.ImageRectOffset = Vector2.new((k % 4) * 256, floor(k / 4) * 256)
	pic.ImageRectSize = Vector2.new(256, 256)
	return pic
end

local function tween(obj, seconds, props, style)
	local ok, tw = pcall(function()
		return TweenService:Create(obj, TweenInfo.new(math.max(0.001, seconds or 0.2), style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	end)
	if ok and tw then
		tw:Play()
	end
end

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
		to(1, 0.22, Enum.EasingStyle.Back)
	end)
	btn.MouseLeave:Connect(function()
		to(1, 0.14)
	end)
	btn.MouseEnter:Connect(function()
		if not UIS.TouchEnabled or UIS.MouseEnabled then
			to(1.038, 0.13)
		end
	end)
end

-- the glossy button / plate of the game's shops
-- o = { x, y, w, h, r, b, bg, rot, hi, hiA, lo, loA, loC, ring, drop, dropA, btn, shine, dots, z, name, press }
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
	rec.line = stroke(body, b, INK)
	rec.grad = grad(body, o.rot or 90, o.bg or BG.gum)
	if o.dots then
		local d = img(body, ASSET.studs, b, b, nil, nil, { Name = "Dots", Size = P(1, -2 * b, 1, -2 * b), ScaleType = Enum.ScaleType.Tile, TileSize = O(28, 28), ZIndex = 1 })
		corner(d, math.max(1, r - b))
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
		stroke(gl, o.ring or 3, WHITE, 0.6)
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

local function textButton(parent, o, text, size, color)
	o.btn = true
	local f = face(parent, o)
	f.label = txt(f.body, { t = text, s = size or 34, c = color, x = 8, y = 0, w = f.w - 16, h = f.h - 4, sh = true, z = 4 })
	return f
end

----------------------------------------------------------------------------------------
-- sound, taps, gamepad focus
----------------------------------------------------------------------------------------
function U.sound(name)
	if ui.preview then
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
			s = new("Sound", { Name = "BaitShop_" .. name, SoundId = "rbxassetid://" .. id, Volume = name == "click" and 0.28 or 0.45 }, SoundService)
			ui.sounds[name] = s
		end
		s.TimePosition = 0
		s:Play()
	end)
end

-- a tap: click sound, guarded call. `name` registers the action for the Edit-mode test.
function U.onTap(btn, fn, name, quiet)
	local function run()
		local ok, err = pcall(fn)
		if not ok then
			warn("[BaitShop] " .. tostring(err))
		end
	end
	if name then
		ui.taps[name] = run
	end
	btn.Activated:Connect(function()
		if not quiet then
			U.sound("click")
		end
		run()
	end)
end

function U.select(obj)
	if ui.preview then
		return
	end
	pcall(function()
		local t = UIS:GetLastInputType()
		local pad = t ~= nil and string.find(t.Name, "Gamepad") ~= nil
		if obj and obj.Parent and pad then
			GuiService.SelectedObject = obj
		elseif obj == nil then
			local cur = GuiService.SelectedObject
			if cur and ui.gui and cur:IsDescendantOf(ui.gui) then
				GuiService.SelectedObject = nil
			end
		end
	end)
end

-- a short line in the foot of the Details view (it clears itself)
function U.say(text)
	st.msgGen += 1
	local gen = st.msgGen
	st.msg = text
	task.delay(3.2, function()
		if st.msgGen == gen then
			st.msg = nil
			if st.open then
				D.redraw()
			end
		end
	end)
end

----------------------------------------------------------------------------------------
-- layout classes, in design units `u` (the same three as the game's other shop screens)
--   wide  u = min(W / 1600, H / 1010)   short (H <= 560)  u = min(W / 1600, H / 760)
--   tall  (W / H < 1.19)  u = min(W / 700, H / 1100).  Touch targets stay at least 44 px.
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

local function setSizes()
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
	st.cls, st.u, st.vw, st.vh = cls, u, w / u, h / u
	local tall, short = cls == "tall", cls == "short"
	K.tall, K.short = tall, short
	K.btnH = tall and 84 or (short and 88 or 72)
	K.popW = tall and math.min(668, st.vw - 24) or (short and math.min(1480, st.vw - 60) or math.min(1080, st.vw - 60))
	K.popMaxH = st.vh * (tall and 0.94 or 0.95)
	if ui.layer then
		ui.layer.Size = O(st.vw, st.vh)
		ui.layerScale.Scale = u
	end
end

----------------------------------------------------------------------------------------
-- the popup shell: gold head with the title and X, a scrolling body, a fixed foot
----------------------------------------------------------------------------------------
function D.clear()
	if ui.popup then
		pcall(function()
			ui.popup.f:Destroy()
		end)
		ui.popup = nil
	end
	ui.taps = {}
end

local function begin(title)
	D.clear()
	local pw = K.popW
	local tall, short = K.tall, K.short
	local f = fr(ui.layer, st.vw / 2, st.vh / 2, pw, 100, { Name = "Popup", AnchorPoint = VC })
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
	txt(head.f, { name = "Title", t = title, s = tall and 44 or 46, c = H("fffef1"), x = 30, y = 0, w = pw - xw - 40, h = hh - 6, ax = "L", sh = true, z = 5 })
	local exit = textButton(head.f, { name = "Exit", x = pw + 28 - 15 - xw, y = (hh - xh) / 2 - 1, w = xw, h = xh, bg = BG.hot, z = 6 }, "X", 38)
	U.onTap(exit.body, D.close, "x", true)
	local body = new("ScrollingFrame", {
		Name = "Body", BackgroundTransparency = 1, BorderSizePixel = 0, Position = O(6, hh - 9), Size = O(pw - 12, 10), CanvasSize = O(0, 0),
		ScrollBarThickness = 8, ScrollBarImageColor3 = H("7394c2"), ScrollingDirection = Enum.ScrollingDirection.Y, Selectable = false, ZIndex = 3,
	}, f)
	local foot = fr(f, 6, 0, pw - 12, 10, { Name = "Foot", ZIndex = 3 })
	local pad = short and 16 or 22
	return { f = f, sc = sc, body = body, foot = foot, pw = pw, x = pad, w = pw - 12 - 2 * pad, y = pad, fy = 10, pad = pad, gap = short and 10 or 13, lastGap = 0, footGap = 0, head = hh - 9, exit = exit.body }
end

-- reserve a row of height h in the body (or the foot); returns its y
local function add(p, h, gap)
	local y = p.y
	p.lastGap = gap or p.gap
	p.y = y + h + p.lastGap
	return y
end

local function footAdd(p, h, gap)
	local y = p.fy
	p.footGap = gap or 10
	p.fy = y + h + p.footGap
	return y
end

local function finish(p, quiet)
	local contentH = p.y - p.lastGap + p.pad
	local footH = (p.fy > 10) and (p.fy - p.footGap + p.pad - 4) or 0
	local bodyH = math.max(40, math.min(contentH, K.popMaxH - p.head - footH - 6))
	p.body.Size = O(p.pw - 12, bodyH)
	p.body.CanvasSize = O(0, contentH)
	p.foot.Position = O(6, p.head + bodyH)
	p.foot.Size = O(p.pw - 12, footH)
	p.f.Size = O(p.pw, p.head + bodyH + footH + 6)
	if footH > 0 and contentH > bodyH + 1 then
		box(p.foot, p.x, 0, p.w, 3, H("4f79b5"), 2, 0.35, { Name = "Rule" })
	end
	ui.popup = p
	if not quiet and not still() then
		p.sc.Scale = 0.72
		tween(p.sc, 0.26, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	if not quiet then
		U.select(p.focus or p.exit)
	end
end

-- a paragraph. o = { lines, gap, sh, st, font, foot, ax, name }
local function para(p, text, size, color, o)
	o = o or {}
	local lines = o.lines or math.max(1, math.ceil(#text * size * 0.56 / p.w))
	local h = lines * size * 1.21 + 2
	local y
	if o.foot then
		y = footAdd(p, h, o.gap)
	else
		y = add(p, h, o.gap)
	end
	return txt(o.foot and p.foot or p.body, { name = o.name, t = text, s = size, c = color, x = p.x, y = y, w = p.w, h = h, wrap = lines > 1, sh = o.sh, st = o.st, font = o.font, ax = o.ax, z = 4 })
end

-- a section title with a rule under it
local function section(p, text)
	local y = add(p, 44, 8)
	txt(p.body, { name = "Section", t = text, s = 30, c = H("fff36b"), x = p.x, y = y, w = p.w, h = 38, ax = "L", sh = true, z = 4 })
	box(p.body, p.x, y + 41, p.w, 3, H("4f79b5"), 2, 0.3, { Name = "Rule", ZIndex = 3 })
end

-- the fixed row of buttons. list = { { t, bg, fn, name, quiet, off, w } }
local function buttons(p, list)
	local h = (K.tall or K.short) and 88 or 76
	local y = footAdd(p, h + 4)
	local n = #list
	local total = p.w - (n - 1) * 12
	local x = p.x
	local wsum = 0
	for _, b in ipairs(list) do
		wsum += (b.w or 1)
	end
	for i, b in ipairs(list) do
		local bw = total * (b.w or 1) / wsum
		local f = textButton(p.foot, { name = b.name or ("Btn" .. i), x = x, y = y, w = bw, h = h, bg = b.off and BG.slate or (b.bg or BG.blue), dots = true, z = 4, press = not b.off }, b.t or "", K.tall and 34 or 36, b.off and H("d5daf0") or nil)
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

----------------------------------------------------------------------------------------
-- the Details view: data
----------------------------------------------------------------------------------------
local function equippedId()
	local b = st.snap.bait
	local id = type(b) == "table" and b.equipped or nil
	if type(id) ~= "string" then
		local shop = st.snap.baitShop
		id = type(shop) == "table" and shop.equipped or nil
	end
	return (type(id) == "string" and FOOD_AT[id]) and id or nil
end

-- what a quote depends on: when it changes while the view is open, the open offer is asked again
local function context()
	local s = st.snap
	local b = type(s.bait) == "table" and s.bait or {}
	local l = type(s.luck) == "table" and s.luck or {}
	local a = type(s.aurora) == "table" and s.aurora or {}
	local z = type(s.zone) == "table" and s.zone or {}
	local c = type(s.cosmic) == "table" and s.cosmic or {}
	return table.concat({ tostring(b.equipped), tostring(b.feast), tostring(l.base), tostring(a.owned), tostring(s.fishDepth), tostring(z.index), tostring(c.stage) }, "|")
end

-- what the view shows from the snapshot itself (the Aurora Pearl row)
local function viewSig()
	local a = st.snap.aurora
	return tostring(type(a) == "table" and a.owned) .. "|" .. tostring(type(a) == "table" and a.price) .. "|" .. tostring(st.aurora ~= nil) .. tostring(st.auroraJust)
end

-- ask the server for the quote of an offer (on demand; the answer is kept while the view is open)
function D.fetch(id, force)
	local rec = st.quotes[id]
	if rec and rec.state == "wait" and os.clock() - rec.at < 8 then
		return
	end
	if rec and rec.state == "ok" and not force then
		return
	end
	local mine = { state = "wait", at = os.clock(), prev = rec and (rec.data or rec.prev) or nil }
	st.quotes[id] = mine
	local fetchQuote = st.fetch
	if type(fetchQuote) ~= "function" then
		mine.state, mine.why = "none", "NotBound"
		return
	end
	task.spawn(function()
		local ok, q, why = pcall(fetchQuote, id)
		if st.quotes[id] ~= mine then
			return -- a newer request replaced this one
		end
		if ok and type(q) == "table" then
			mine.state, mine.data = "ok", q
		else
			mine.state, mine.why = "none", (ok and type(why) == "string") and why or "Error"
		end
		mine.prev = nil
		if st.open and st.id == id then
			D.redraw()
		end
	end)
end

local function isPool(pool)
	return type(pool) == "table" and type(pool.outcomes) == "table" and type(pool.rarity) == "table" and type(pool.rarity.outcomes) == "table"
		and num(pool.total, 0) > 0 and num(pool.rarity.total, 0) > 0
end

-- the three setups a quote compares: { title, short title, ordinary pool, Perfect pool }
local function columns(q, id)
	if id == FEAST_ID then
		return {
			{ "No bait", "No bait", q.plain, q.plainPerfect },
			{ "Without Feast", "No Feast", q.withoutFeast, q.withoutFeastPerfect },
			{ "With Royal Feast", "Feast", q.selected, q.selectedPerfect },
		}
	end
	return {
		{ "No bait", "No bait", q.plain, q.plainPerfect },
		{ "Your setup now", "Now", q.current, q.currentPerfect },
		{ "With " .. tostring(q.name or offerName(id)), "With it", q.selected, q.selectedPerfect },
	}
end

-- all 36 species x rarity outcomes of a pool with their exact weights: the server's own list
-- (pool.variants), else the same product of the pool's two exact weight tables
local function variantRows(pool)
	local v = pool.variants
	if type(v) == "table" and type(v.outcomes) == "table" and #v.outcomes > 0 and num(v.total, 0) > 0 then
		return v.outcomes, v.total
	end
	local rows = {}
	for _, f in ipairs(pool.outcomes) do
		for _, r in ipairs(pool.rarity.outcomes) do
			if type(f) == "table" and type(r) == "table" then
				rows[#rows + 1] = { id = f.id, name = f.name, tier = r.tier, weight = num(f.weight, 0) * num(r.weight, 0) }
			end
		end
	end
	return rows, pool.total * pool.rarity.total
end

local function tierIndex(name, fallback)
	for i, n in ipairs(TIER_NAMES) do
		if n == name then
			return i
		end
	end
	return fallback
end

----------------------------------------------------------------------------------------
-- the Details view: sections
----------------------------------------------------------------------------------------
-- the offers (every bait and Royal Feast): tap one to see its odds. (phase 28) 23 offers: wide rows of
-- twelve (the first twelve baits, then the ten Frontier baits and Royal Feast); tall rows of seven.
function M.offers(p)
	local n = #FOODS + 1
	local per = K.tall and 7 or 12
	local gap = 8
	local cw = math.min((p.w - (per - 1) * gap) / per, 110)
	local rows = math.ceil(n / per)
	local y = add(p, rows * cw + (rows - 1) * gap)
	for i = 1, n do
		local id = FOODS[i] and FOODS[i].id or FEAST_ID
		local r, c = floor((i - 1) / per), (i - 1) % per
		local inRow = math.min(per, n - r * per)
		local x0 = p.x + (p.w - (inRow * cw + (inRow - 1) * gap)) / 2
		local on = st.id == id
		local b = new("TextButton", {
			Name = "Offer_" .. id, Text = "", AutoButtonColor = false, BorderSizePixel = 0, BackgroundColor3 = on and H("2c4f9a") or H("0b1c44"),
			Position = O(x0 + c * (cw + gap), y + r * (cw + gap)), Size = O(cw, cw), ZIndex = 4,
		}, p.body)
		corner(b, 14)
		stroke(b, on and 5 or 2.5, on and H("ffe14a") or H("31558f"))
		offerImg(b, id, cw * 0.09, cw * 0.09, cw * 0.82, { ZIndex = 5 })
		U.onTap(b, function()
			D.pick(id)
		end, "offer:" .. id)
	end
end

-- the picture, name and state of the open offer
function M.top(p, id, q, rec)
	local tall = K.tall
	local ih = tall and 156 or 118
	local y = add(p, ih)
	local d = tall and 128 or 112
	offerImg(p.body, id, p.x, y + (ih - d) / 2, d, { ZIndex = 4 })
	local tx, tw = p.x + d + 16, p.w - d - 16
	local name = (q and type(q.name) == "string") and q.name or offerName(id)
	local line, status
	if id == FEAST_ID then
		line = "Game pass  •  ×2 Luck on manual slams"
		if q then
			status = q.hasAccess == true and (q.feastEnabled == true and "You own it. It is switched on." or "You own it. It is switched off.") or "You do not own it."
		end
	else
		local food = FOODS[FOOD_AT[id]]
		local bonus = q and num(q.bonus, nil)
		local price = (q and type(q.price) == "string") and q.price or (food and food.price)
		line = "Permanent bait" .. (bonus and ("  •  +" .. trimNum(bonus, 2) .. " Luck on manual slams") or "") .. (price and ("  •  " .. money(price)) or "")
		if q then
			if q.owned == true then
				status = q.equipped == id and "You own it. It is on your chain." or "You own it."
			elseif q.unlocked == false then
				status = "Unlocks with a landing at " .. commas(num(q.unlockMeters, food and food.depth or 0)) .. " m."
			else
				status = "Not owned yet."
			end
		end
	end
	if not status then
		if rec and rec.state == "wait" then
			status = "Checking the odds…"
		else
			status = WHY_TEXT[rec and rec.why or ""] or "The odds could not be loaded. Tap Refresh."
		end
	end
	txt(p.body, { name = "OfferName", t = name, s = tall and 34 or 38, c = H("fff36b"), x = tx, y = y, w = tw, h = ih * 0.34, ax = "L", sh = true, z = 4 })
	txt(p.body, { name = "OfferLine", t = line, s = tall and 22 or 24, x = tx, y = y + ih * 0.35, w = tw, h = ih * 0.3, ax = "L", wrap = tall, z = 4 })
	txt(p.body, { name = "OfferStatus", t = status, s = tall and 21 or 23, c = H("7fe6ff"), x = tx, y = y + ih * 0.67, w = tw, h = ih * 0.3, ax = "L", wrap = true, z = 4 })
end

-- where the odds apply: the landing water, the base luck, the chain, the Feast switch
function M.contextBox(p, q)
	local tall = K.tall
	local stage = num(q.stage, nil)
	local sp = type(q.specimen) == "table" and q.specimen or {}
	local zoneName = (type(q.zone) == "table" and type(q.zone.name) == "string") and q.zone.name or (stage and ZONES[stage]) or "?"
	local l1 = "Your landing water: " .. tostring(zoneName)
	local target = num(q.targetMeters, nil) or num(sp.targetMeters, nil)
	if target then
		l1 = l1 .. " (about " .. commas(target) .. " m)"
	end
	l1 = l1 .. "  •  Base luck " .. fmtMult(q.normalLuck)
	local l2 = "On your chain: " .. (type(q.equipped) == "string" and offerName(q.equipped) or "no bait") .. "  •  Royal Feast " .. (q.feastEnabled == true and "on" or "off")
	local cur, curP = q.current, q.currentPerfect
	if type(cur) == "table" and num(cur.multiplier, nil) then
		l2 = l2 .. "  •  Luck now " .. fmtMult(cur.multiplier) .. ((type(curP) == "table" and num(curP.multiplier, nil)) and (" (Perfect " .. fmtMult(curP.multiplier) .. ")") or "")
	end
	local lh = tall and 58 or 34
	local h = 2 * lh + 20
	local y = add(p, h)
	local b = box(p.body, p.x, y, p.w, h, H("0b1c44"), 14, 0.15, { Name = "Context", ZIndex = 3 })
	stroke(b, 3, H("5fd0ff"))
	txt(b, { name = "Where", t = l1, s = 24, x = 14, y = 9, w = p.w - 28, h = lh, ax = "L", wrap = tall, z = 4 })
	txt(b, { name = "Setup", t = l2, s = 23, c = H("9fe9ff"), x = 14, y = 11 + lh, w = p.w - 28, h = lh, ax = "L", wrap = tall, z = 4 })
end

-- What the Aurora Pearl does to the odds of a bare manual slam in the quoted water, worked out with
-- the game's shared odds module (the table the server rolls with) and shown only when it agrees with
-- the server's own bare pool of the open quote. nil = say nothing.
local oddsModule, oddsLooked = nil, false
local function auroraEffect(q)
	if type(q) ~= "table" or num(q.stage, nil) == nil or not isPool(q.plain) then
		return nil
	end
	if not oddsLooked then
		oddsLooked = true
		pcall(function()
			local ocean = ReplicatedStorage:FindFirstChild("Ocean")
			local m = ocean and ocean:FindFirstChild("LuckyOdds")
			if m then
				local mod = require(m)
				if type(mod) == "table" and type(mod.Bait) == "function" then
					oddsModule = mod
				end
			end
		end)
	end
	local Odds = oddsModule
	if not Odds then
		return nil
	end
	local base, aurora = num(Odds.BASE, 2), num(Odds.AURORA, 5)
	if q.normalLuck ~= base then
		return nil
	end
	local okA, before = pcall(Odds.Bait, q.stage, base, 0, false, false)
	local okB, after = pcall(Odds.Bait, q.stage, aurora, 0, false, false)
	if not (okA and okB and isPool(before) and isPool(after)) then
		return nil
	end
	local function rarePlus(pool)
		local n = 0
		for i = 3, #pool.rarity.outcomes do
			n += num(pool.rarity.outcomes[i].weight, 0)
		end
		return n
	end
	local mine, theirs = before.rarity, q.plain.rarity
	if mine.total ~= theirs.total or #mine.outcomes ~= #theirs.outcomes or rarePlus(before) ~= rarePlus(q.plain) then
		return nil -- not the server's numbers: say nothing
	end
	local last = #mine.outcomes
	return "Bare manual slam here: Rare or better " .. pctText(rarePlus(before), mine.total) .. " → " .. pctText(rarePlus(after), after.rarity.total)
		.. "  •  Secret " .. pctText(mine.outcomes[last].weight, mine.total) .. " → " .. pctText(after.rarity.outcomes[last].weight, after.rarity.total)
end

-- the Aurora Pearl: the one-time cash upgrade of the base luck (2x -> 5x). Bought here with one tap;
-- the server checks the price and the balance and answers with a Notice and a snapshot.
function M.aurora(p, q)
	local a = st.snap.aurora
	if type(a) ~= "table" or (a.owned == true and not st.auroraJust) then
		return -- owned: the base luck line of the odds says 5x
	end
	local tall = K.tall
	local effect = a.owned ~= true and auroraEffect(q) or nil
	local eh = effect and (tall and 54 or 30) or 0
	local h = (tall and 150 or 88) + eh
	local y = add(p, h)
	local b = box(p.body, p.x, y, p.w, h, H("0a1838"), 16, 0.2, { Name = "Aurora", ZIndex = 3 })
	if effect then
		txt(b, { name = "AuroraEffect", t = effect, s = 20, c = H("d9f3ff"), font = FONT2, st = 0, x = 16, y = h - eh - 6, w = p.w - 32, h = eh, ax = "L", wrap = tall, z = 4 })
	end
	h -= eh
	stroke(b, 2.5, H("31558f"))
	local ic = tall and 76 or 72
	img(b, ASSET.pearl, 12, tall and 4 or (h - ic) / 2, ic, ic, { Name = "Pearl", ZIndex = 4 })
	local bw, bh = tall and (p.w - 28) or 250, tall and 62 or 64
	local tw = tall and (p.w - ic - 36) or (p.w - ic - bw - 50)
	txt(b, { name = "AuroraTitle", t = "Aurora Pearl", s = 27, x = ic + 22, y = tall and 6 or 8, w = tw, h = 36, ax = "L", z = 4 })
	local owned = a.owned == true
	txt(b, { name = "AuroraSub", t = owned and "Owned: base luck 5×, for good" or "Base luck 2× → 5× on every lift, for good", s = 21, c = H("b3eaff"), font = FONT2, st = 0, x = ic + 22, y = tall and 44 or 46, w = tw, h = 30, ax = "L", z = 4 })
	local bx, by = tall and 14 or (p.w - bw - 14), tall and (h - bh - 10) or (h - bh) / 2
	if owned then
		local pill = box(b, bx, by, bw, bh, WHITE, 14, 0, { Name = "AuroraOwned", ZIndex = 4 })
		grad(pill, 90, BG.teal)
		stroke(pill, 3, INK)
		txt(pill, { t = "Owned", s = 28, z = 5 })
		return
	end
	local pending = st.aurora ~= nil
	local label = pending and "Buying…" or ((a.price ~= nil) and ("Buy " .. money(a.price)) or "Not ready")
	local off = pending or a.price == nil
	local btn = textButton(b, { name = "AuroraBuy", x = bx, y = by, w = bw, h = bh, bg = off and BG.slate or BG.fresh, dots = true, z = 4, press = not off }, label, 30, off and H("d5daf0") or nil)
	if off then
		btn.body.Active = false
		btn.body.Selectable = false
	else
		U.onTap(btn.body, D.buyAurora, "aurora")
	end
end

-- one rarity table: six rows, the setups side by side, with each setup's luck
function M.rarity(p, title, cols, perfect, frameName)
	local tall = K.tall
	local pools = {}
	local first = nil
	for i, c in ipairs(cols) do
		local pool = perfect and c[4] or c[3]
		pools[i] = isPool(pool) and pool or false
		first = first or pools[i] or nil
	end
	if not first then
		return
	end
	para(p, title, tall and 25 or 26, WHITE, { ax = "L", gap = 6, lines = 1, name = "TableTitle" })
	local rowH, headH = tall and 62 or 44, tall and 70 or 66
	local total = headH + 6 * rowH
	local y = add(p, total)
	local f = fr(p.body, p.x, y, p.w, total, { Name = frameName or (perfect and "RarityPerfect" or "RarityOrdinary"), ZIndex = 3 })
	local nameW = tall and 150 or 210
	local baseW = tall and 0 or 190
	local nc = #cols
	local cw = (p.w - nameW - baseW - 12) / nc
	local head = box(f, 0, 0, p.w, headH - 3, H("071236"), 8, 0, { Name = "Head" })
	txt(head, { t = "Rarity", s = 22, c = H("8befff"), st = 0, x = 12, y = 0, w = nameW - 12, h = headH - 3, ax = "L" })
	if baseW > 0 then
		txt(head, { t = "Base income", s = 22, c = H("8befff"), st = 0, x = nameW, y = 0, w = baseW - 8, h = headH - 3, ax = "R" })
	end
	for i, c in ipairs(cols) do
		local x = nameW + baseW + (i - 1) * cw
		local color = (i == 3 and nc == 3) and H("9dff5a") or H("8befff")
		txt(head, { name = "Col" .. i, t = tall and c[2] or c[1], s = 21, c = color, st = 0, x = x, y = 3, w = cw - 6, h = (headH - 3) * 0.5, ax = "R" })
		txt(head, { name = "Luck" .. i, t = pools[i] and ("Luck " .. fmtMult(pools[i].multiplier)) or "-", s = 20, c = color, st = 0, x = x, y = (headH - 3) * 0.5, w = cw - 6, h = (headH - 3) * 0.45, ax = "R" })
	end
	for r = 1, 6 do
		local o = first.rarity.outcomes[r]
		o = type(o) == "table" and o or {}
		local tier = tierIndex(o.tier, r)
		local row = box(f, 0, headH + (r - 1) * rowH, p.w, rowH - 3, (r % 2 == 1) and H("25396a") or H("3d5992"), 8, (r % 2 == 1) and 0.5 or 0.72, { Name = "Row" .. r })
		local tierName = type(o.tier) == "string" and o.tier or TIER_NAMES[tier]
		local base = type(o.basePerSecond) == "string" and (money(o.basePerSecond) .. "/s") or nil
		if tall then
			txt(row, { name = "Tier", t = tierName, s = 23, c = TINT[tier], x = 12, y = 3, w = nameW - 14, h = (rowH - 3) * 0.52, ax = "L", z = 4 })
			if base then
				txt(row, { name = "Base", t = base, s = 18, c = H("ffe66a"), st = 0, font = FONT2, x = 12, y = (rowH - 3) * 0.54, w = nameW - 14, h = (rowH - 3) * 0.4, ax = "L", z = 4 })
			end
		else
			txt(row, { name = "Tier", t = tierName, s = 24, c = TINT[tier], x = 12, y = 0, w = nameW - 14, h = rowH - 3, ax = "L", z = 4 })
			txt(row, { name = "Base", t = base or "-", s = 22, c = H("ffe66a"), x = nameW, y = 0, w = baseW - 8, h = rowH - 3, ax = "R", z = 4 })
		end
		for i = 1, nc do
			local pool = pools[i]
			local e = pool and pool.rarity.outcomes[r] or nil
			local text = (pool and type(e) == "table") and pctText(e.weight, pool.rarity.total) or "-"
			txt(row, { name = "P" .. i, t = text, s = 22, c = (i == 3 and nc == 3) and H("9dff5a") or WHITE, x = nameW + baseW + (i - 1) * cw, y = 0, w = cw - 6, h = rowH - 3, ax = "R", z = 4 })
		end
	end
end

-- step 1 of every catch: the species, one of six, all equally likely
function M.species(p, pool)
	local outs = pool.outcomes
	local same = true
	for _, o in ipairs(outs) do
		if type(o) ~= "table" or num(o.weight, -1) ~= num(outs[1].weight, -2) then
			same = false
		end
	end
	local each = pctText(type(outs[1]) == "table" and outs[1].weight or nil, pool.total)
	para(p, same and ("First the species is drawn. Odds for each species listed below: " .. each .. " (1 in " .. trimNum(pool.total / math.max(1, num(outs[1].weight, 1)), 2) .. "), with any bait and any luck.") or "First the species is drawn:", K.tall and 22 or 23, WHITE, { ax = "L", gap = 8, name = "SpeciesNote" })
	local per = K.tall and 2 or 3
	local gap = 10
	local cw = (p.w - (per - 1) * gap) / per
	local ch = K.tall and 62 or 56
	local rows = math.ceil(#outs / per)
	local y = add(p, rows * ch + (rows - 1) * gap)
	for i, o in ipairs(outs) do
		if type(o) == "table" then
			local r, c = floor((i - 1) / per), (i - 1) % per
			local b = box(p.body, p.x + c * (cw + gap), y + r * (ch + gap), cw, ch, H("25396a"), 10, 0.4, { Name = "Species" .. i, ZIndex = 3 })
			local pic = creatureImage(o.id)
			local nx = 12
			if pic ~= "" then
				img(b, pic, 6, 4, ch - 8, ch - 8, { ZIndex = 4 })
				nx = ch + 4
			elseif SV and SV.isNew(o.id) then -- (phase 20) the 36 have no picture: a 3D portrait of the model
				local l = img(b, pic, 6, 4, ch - 8, ch - 8, { ZIndex = 4, Image = "" })
				if SV.portrait(l, o.id) then
					nx = ch + 4
				else
					l:Destroy()
				end
			end
			local pw = K.tall and 98 or 122
			txt(b, { name = "Name", t = tostring(o.name or o.id or "?"), s = 22, x = nx, y = 0, w = cw - nx - pw - 8, h = ch, ax = "L", z = 4 })
			txt(b, { name = "Pct", t = pctText(o.weight, pool.total), s = 21, c = H("fff36b"), x = cw - pw - 8, y = 0, w = pw, h = ch, ax = "R", z = 4 })
		end
	end
end

-- every final outcome: 6 species x 6 rarities = 36, for the setup and the timing picked on the switches
function M.outcomes(p, cols)
	local tall = K.tall
	local ci = clamp(floor(num(st.col, 3)), 1, 3)
	local pool = st.perfect and cols[ci][4] or cols[ci][3]
	-- the switches: which setup, which timing
	local bh = K.btnH
	local gap = 10
	local function seg(list, x, y, w)
		local bw = (w - (#list - 1) * gap) / #list
		for i, s in ipairs(list) do
			local b = textButton(p.body, { name = s.name, x = x + (i - 1) * (bw + gap), y = y, w = bw, h = bh, bg = s.on and BG.gum or BG.blue, z = 4 }, s.t, 26)
			U.onTap(b.body, s.fn, s.name)
		end
	end
	local setups = {}
	for i, c in ipairs(cols) do
		setups[i] = { t = (tall or i == 2) and c[2] or c[1], on = ci == i, name = "setup:" .. i, fn = function()
			st.col = i
			D.redraw()
		end }
	end
	local timing = {
		{ t = "Ordinary", on = not st.perfect, name = "timing:ordinary", fn = function()
			st.perfect = false
			D.redraw()
		end },
		{ t = tall and "Perfect" or "Perfect ×1.5", on = st.perfect == true, name = "timing:perfect", fn = function()
			st.perfect = true
			D.redraw()
		end },
	}
	if tall then
		local y = add(p, 2 * bh + gap)
		seg(setups, p.x, y, p.w)
		seg(timing, p.x, y + bh + gap, p.w)
	else
		local y = add(p, bh)
		seg(setups, p.x, y, p.w * 0.62)
		seg(timing, p.x + p.w * 0.64, y, p.w * 0.36)
	end
	if not isPool(pool) then
		para(p, "This setup has no odds to show.", 24, WHITE, { name = "NoPool" })
		return
	end
	para(p, "Showing: " .. cols[ci][1] .. ", " .. (st.perfect and "Perfect shot" or "ordinary shot") .. "  •  Luck " .. fmtMult(pool.multiplier), tall and 22 or 23, H("9fe9ff"), { ax = "L", gap = 8, lines = tall and 2 or 1, name = "Showing" })
	local rows, total = variantRows(pool)
	-- group by species, in the server's order
	local order, by = {}, {}
	for _, r in ipairs(rows) do
		if type(r) == "table" then
			local key = tostring(r.id or r.name)
			if not by[key] then
				by[key] = { name = tostring(r.name or r.id or "?"), id = r.id, rows = {} }
				order[#order + 1] = by[key]
			end
			table.insert(by[key].rows, r)
		end
	end
	local per = tall and 2 or 3
	local cw = (p.w - (per - 1) * gap) / per
	local rh, hh = 31, 46
	local maxRows = 0
	for _, s in ipairs(order) do
		maxRows = math.max(maxRows, #s.rows)
	end
	local bhh = hh + maxRows * rh + 8
	local lines = math.ceil(#order / per)
	local y = add(p, lines * bhh + (lines - 1) * gap)
	local count = 0
	for i, s in ipairs(order) do
		local r, c = floor((i - 1) / per), (i - 1) % per
		local b = box(p.body, p.x + c * (cw + gap), y + r * (bhh + gap), cw, bhh, H("0b1c44"), 12, 0.2, { Name = "Outcomes" .. i, ZIndex = 3 })
		stroke(b, 2.5, H("31558f"))
		local pic = creatureImage(s.id)
		local nx = 12
		if pic ~= "" then
			img(b, pic, 6, 4, hh - 8, hh - 8, { ZIndex = 4 })
			nx = hh + 2
		end
		txt(b, { name = "Name", t = s.name, s = 23, x = nx, y = 2, w = cw - nx - 10, h = hh - 6, ax = "L", z = 4 })
		for k, e in ipairs(s.rows) do
			local tier = tierIndex(e.tier, k)
			txt(b, { name = "Tier" .. k, t = tostring(e.tier or TIER_NAMES[tier]), s = 20, c = TINT[tier], x = 14, y = hh + (k - 1) * rh, w = cw * 0.5 - 14, h = rh, ax = "L", z = 4 })
			txt(b, { name = "Pct" .. k, t = pctText(e.weight, total), s = 20, x = cw * 0.5, y = hh + (k - 1) * rh, w = cw * 0.5 - 14, h = rh, ax = "R", z = 4 })
			count += 1
		end
	end
	p.outcomeCount = count
end

-- the three rolls every catch also makes on its own: size, mutation, earnings
function M.rolls(p, sp)
	local cols = {}
	local function sumOf(list)
		local n = 0
		for _, e in ipairs(list) do
			n += (type(e) == "table" and num(e.weight, 0) or 0)
		end
		return n
	end
	if type(sp.sizes) == "table" and #sp.sizes > 0 then
		cols[#cols + 1] = { "Size", "Income", sp.sizes, function(e)
			return tostring(e.name or "?"), fmtMult(e.incomeMultiplier)
		end }
	end
	if type(sp.mutations) == "table" and #sp.mutations > 0 then
		cols[#cols + 1] = { "Mutation", "Income", sp.mutations, function(e)
			return tostring(e.name or "?"), fmtMult(e.incomeMultiplier)
		end }
	end
	if type(sp.yields) == "table" and #sp.yields > 0 then
		cols[#cols + 1] = { "Earnings roll", "", sp.yields, function(e)
			return trimNum(num(e.pct, 0), 2) .. "% of base", ""
		end }
	end
	local n = #cols
	if n == 0 then
		return
	end
	section(p, "Then three more rolls, each on its own")
	local tall = K.tall
	local colW = tall and p.w or ((p.w - (n - 1) * 12) / n)
	local rh = tall and 38 or 33
	local maxRows = 0
	for _, c in ipairs(cols) do
		maxRows = math.max(maxRows, #c[3])
	end
	local function blockH(c)
		return 44 + (tall and #c[3] or maxRows) * rh + 6
	end
	local totalH = 0
	if tall then
		for i, c in ipairs(cols) do
			totalH += blockH(c) + (i > 1 and 10 or 0)
		end
	else
		totalH = blockH(cols[1])
	end
	local y = add(p, totalH)
	local yy = y
	for i, c in ipairs(cols) do
		local bx = tall and p.x or (p.x + (i - 1) * (colW + 12))
		local hh = blockH(c)
		local t = box(p.body, bx, tall and yy or y, colW, hh, H("0b1c44"), 12, 0.2, { Name = "Roll" .. i, ZIndex = 3 })
		stroke(t, 2.5, H("31558f"))
		local nameW = c[2] == "" and 0.62 or 0.4
		txt(t, { t = c[1], s = 22, c = H("8befff"), st = 0, x = 14, y = 3, w = colW * nameW, h = 34, ax = "L" })
		if c[2] ~= "" then
			txt(t, { t = c[2], s = 20, c = H("8befff"), st = 0, x = colW * 0.4, y = 3, w = colW * 0.24, h = 34, ax = "R" })
		end
		txt(t, { t = "Chance", s = 20, c = H("8befff"), st = 0, x = colW * 0.64, y = 3, w = colW * 0.36 - 14, h = 34, ax = "R" })
		local total = sumOf(c[3])
		for r, e in ipairs(c[3]) do
			if type(e) == "table" then
				local a, b = c[4](e)
				txt(t, { name = "Name" .. r, t = a, s = 21, x = 14, y = 40 + (r - 1) * rh, w = colW * nameW, h = rh, ax = "L" })
				if b ~= "" then
					txt(t, { name = "Mult" .. r, t = b, s = 21, c = H("ffe66a"), x = colW * 0.4, y = 40 + (r - 1) * rh, w = colW * 0.24, h = rh, ax = "R" })
				end
				txt(t, { name = "Pct" .. r, t = pctText(e.weight, total), s = 21, c = H("fff36b"), x = colW * 0.64, y = 40 + (r - 1) * rh, w = colW * 0.36 - 14, h = rh, ax = "R" })
			end
		end
		yy += hh + 10
	end
	para(p, "Income per second = base income of the rarity × size × mutation × earnings roll × depth, rounded once.", tall and 20 or 19, H("a5d4ff"), { st = 0, font = FONT2, ax = "L", name = "RollNote" })
end

-- the depth rules of the landing: the minimum income, the depth factor, the eight bands of The Void
function M.depth(p, q, sp)
	local lines = {}
	if type(sp.minimumPerSecond) == "string" and num(sp.targetMeters, nil) then
		lines[#lines + 1] = "A catch landed at " .. commas(sp.targetMeters) .. " m earns at least " .. money(sp.minimumPerSecond) .. "/s."
	end
	if num(sp.depthFactor, nil) and sp.depthFactor ~= 1 then
		lines[#lines + 1] = "Depth factor at this landing: " .. fmtMult(sp.depthFactor) .. " income."
	end
	if num(sp.cosmicOnlyIn, nil) and num(q.stage, nil) == sp.cosmicOnlyIn and num(sp.cosmicMultiplier, nil) then
		lines[#lines + 1] = "Your Cosmic rank multiplies the income of Cosmic Ocean catches by " .. fmtMult(sp.cosmicMultiplier) .. "."
	end
	local bands = type(sp.voidBands) == "table" and sp.voidBands or {}
	if #lines == 0 and #bands == 0 then
		return
	end
	section(p, "Depth")
	for i, l in ipairs(lines) do
		para(p, l, K.tall and 22 or 23, WHITE, { ax = "L", gap = 6, name = "DepthLine" .. i })
	end
	if #bands > 0 then
		para(p, "The Void pays more the deeper the landing:", K.tall and 22 or 23, WHITE, { ax = "L", gap = 8, name = "VoidNote" })
		local per = K.tall and 1 or 2
		local gap = 10
		local cw = (p.w - (per - 1) * gap) / per
		local rh = K.tall and 40 or 36
		local rows = math.ceil(#bands / per)
		local y = add(p, rows * rh)
		for i, bnd in ipairs(bands) do
			if type(bnd) == "table" then
				-- down the first column, then the second
				local c, r = floor((i - 1) / rows), (i - 1) % rows
				local row = box(p.body, p.x + c * (cw + gap), y + r * rh, cw, rh - 3, (r % 2 == 0) and H("25396a") or H("3d5992"), 8, (r % 2 == 0) and 0.5 or 0.72, { Name = "Void" .. i, ZIndex = 3 })
				txt(row, { name = "Range", t = commas(bnd.minMeters) .. " to " .. commas(bnd.maxMeters) .. " m", s = 21, x = 12, y = 0, w = cw * 0.7, h = rh - 3, ax = "L", z = 4 })
				txt(row, { name = "Mult", t = fmtMult(bnd.multiplier) .. " income", s = 21, c = H("ffe66a"), x = cw * 0.7, y = 0, w = cw * 0.3 - 12, h = rh - 3, ax = "R", z = 4 })
			end
		end
	end
end

----------------------------------------------------------------------------------------
-- the Details view: build, open, close
----------------------------------------------------------------------------------------
function D.build(quiet)
	setSizes()
	local id = st.id or FOODS[1].id
	local rec = st.quotes[id]
	local q = rec and (rec.data or rec.prev) or nil
	q = type(q) == "table" and q or nil
	local p = begin("Details")
	M.aurora(p, q)
	para(p, "The odds of every catch, before and after each bait. Tap an item:", K.tall and 23 or 24, WHITE, { ax = "L", gap = 8, name = "Intro" })
	M.offers(p)
	M.top(p, id, q, rec)
	if q then
		M.contextBox(p, q)
		local cols = columns(q, id)
		local anyPool = nil
		for _, c in ipairs(cols) do
			anyPool = anyPool or (isPool(c[3]) and c[3]) or (isPool(c[4]) and c[4]) or nil
		end
		if anyPool then
			section(p, "Step 1: the species (1 of " .. #anyPool.outcomes .. ")")
			M.species(p, anyPool)
			section(p, "Step 2: the rarity, before and after")
			M.rarity(p, "Ordinary shot", cols, false)
			M.rarity(p, "Perfect shot (luck ×1.5)", cols, true)
			para(p, "Luck changes only the weights of Rare, Epic, Legendary and Secret. Bait and Royal Feast count on manual slams only: an AUTO lift or a 100× slam keeps the bait on the chain without its bonus.", K.tall and 20 or 19, H("a5d4ff"), { st = 0, font = FONT2, ax = "L", name = "LuckNote" })
			if isPool(q.auto) or isPool(q.boosted) then
				-- the two routes that never get a bait bonus, as the server rolls them
				M.rarity(p, "No bait bonus: AUTO lift and 100× slam", { { "AUTO lift", "AUTO", q.auto }, { "100× slam", "100×", q.boosted } }, false, "RarityRoutes")
			end
			section(p, "Every outcome: species × rarity (" .. (#anyPool.outcomes * #anyPool.rarity.outcomes) .. ")")
			M.outcomes(p, cols)
		end
		local sp = type(q.specimen) == "table" and q.specimen or nil
		if sp then
			M.rolls(p, sp)
			M.depth(p, q, sp)
		end
		para(p, ROUNDING_NOTE .. " No catch is guaranteed.", K.tall and 20 or 19, H("a5d4ff"), { st = 0, font = FONT2, ax = "L", name = "RoundingNote" })
	end
	if st.msg then
		para(p, st.msg, 23, H("ffe66a"), { foot = true, gap = 8, lines = 1, name = "Message" })
	end
	local waiting = rec ~= nil and rec.state == "wait"
	buttons(p, {
		{ t = waiting and "Checking…" or "Refresh", bg = BG.blue, off = waiting, name = "refresh", w = 0.8, fn = function()
			D.fetch(st.id, true)
			D.redraw()
		end },
		{ t = "Done", bg = BG.fresh, name = "done", quiet = true, fn = D.close },
	})
	finish(p, quiet)
end

function D.draw(quiet)
	if not ui.layer then
		return
	end
	local scroll = (quiet and ui.popup and ui.popup.body and ui.popup.body.Parent) and ui.popup.body.CanvasPosition or nil
	local ok, err = pcall(D.build, quiet)
	if not ok then
		warn("[BaitShop] the Details view failed: " .. tostring(err))
		D.close()
		return
	end
	if scroll and ui.popup then
		ui.popup.body.CanvasPosition = scroll
	end
end

-- rebuild in place (new data), without the entrance, keeping the scroll position
function D.redraw()
	if st.open then
		D.draw(true)
	end
end

function D.pick(id)
	if id ~= FEAST_ID and not FOOD_AT[id] then
		return
	end
	st.id = id
	D.fetch(id, false)
	D.redraw()
end

function D.bindKeys(on)
	if ui.preview then
		return
	end
	pcall(function()
		local CAS = game:GetService("ContextActionService")
		CAS:UnbindAction("BaitDetailsKeys")
		if on then
			-- B closes this view only; the page keys are sunk so the shop underneath does not turn
			CAS:BindActionAtPriority("BaitDetailsKeys", function(_, state, input)
				if not st.open then
					return Enum.ContextActionResult.Pass
				end
				if state == Enum.UserInputState.Begin and (input.KeyCode == Enum.KeyCode.B or input.KeyCode == Enum.KeyCode.ButtonB) and UIS:GetFocusedTextBox() == nil then
					D.close()
				end
				return Enum.ContextActionResult.Sink
			end, false, 3000, Enum.KeyCode.B, Enum.KeyCode.ButtonB, Enum.KeyCode.Left, Enum.KeyCode.Right, Enum.KeyCode.ButtonL1, Enum.KeyCode.ButtonR1)
		end
	end)
end

-- openExistingDetails(fetchQuote): the kit's labelled Details action. fetchQuote(id) asks the server.
function D.open(fetchQuote)
	if not ui.gui or type(fetchQuote) ~= "function" then
		return
	end
	st.fetch = fetchQuote
	st.quotes = {}
	st.msg = nil
	st.ctx = context()
	st.view = viewSig()
	if not st.open then
		st.id = equippedId() or st.id or FOODS[1].id
		st.col, st.perfect = 3, false
	end
	st.open = true
	if ui.gui:IsA("LayerCollector") then
		ui.gui.Enabled = true
	else
		ui.gui.Visible = true
	end
	D.fetch(st.id, true)
	D.draw(false)
	D.bindKeys(true)
end

function D.close()
	if not st.open then
		return
	end
	st.open = false
	st.fetch = nil
	st.quotes = {}
	st.auroraJust = nil
	D.clear()
	if ui.gui then
		if ui.gui:IsA("LayerCollector") then
			ui.gui.Enabled = false
		else
			ui.gui.Visible = false
		end
	end
	D.bindKeys(false)
	U.select(nil)
	U.sound("click")
end

function D.buyAurora()
	if st.aurora then
		return
	end
	local a = st.snap.aurora
	if type(a) ~= "table" or a.owned == true then
		return
	end
	local mine = { at = os.clock() }
	st.aurora = mine
	local fire = opt.fire
	if type(fire) == "function" then
		pcall(fire, "Shop", "buyAurora")
	end
	D.redraw()
	task.delay(8, function()
		if st.aurora == mine then
			st.aurora = nil
			U.say("No answer yet. Please try again.")
			D.redraw()
		end
	end)
end

----------------------------------------------------------------------------------------
-- the kit's shop: binding, open state, outside changes
----------------------------------------------------------------------------------------
local Host = {}

-- one line for "what the shop shows": per bait owned / locked / too expensive / buyable, the bait
-- on the chain, the Feast switch, eligibility
local function signature(owned, equipped, feast, cash, best, eligible)
	local parts = {}
	for i, f in ipairs(FOODS) do
		local c = "b"
		if type(owned) == "table" and owned[f.id] == true then
			c = "o"
		elseif type(best) == "number" and best < f.depth then
			c = "l"
		elseif type(cash) == "string" and cashLess(cash, f.price) == true then
			c = "p"
		end
		parts[i] = c
	end
	return table.concat(parts) .. "|" .. tostring(type(equipped) == "string" and equipped or "") .. "|" .. (feast == true and "F" or "f") .. "|" .. (eligible == false and "x" or "e")
end

local function kitSignature(s)
	return signature(s.owned, s.equipped, s.feastEnabled == true, s.cash, s.bestLandedMeters, s.eligible)
end

-- the same line from the newest snapshot (nil: no phase-17 snapshot yet). What the snapshot does not
-- say is taken from the kit's own last state, so it can never look like a change.
local function snapSignature()
	local s, k = st.snap, st.kit
	local b = type(s) == "table" and s.bait or nil
	if type(b) ~= "table" or type(b.owned) ~= "table" or type(k) ~= "table" then
		return nil
	end
	local shop = type(s.baitShop) == "table" and s.baitShop or {}
	local cash = (type(s.coins) == "string" and string.match(s.coins, "^%d+$")) and s.coins or k.cash
	local best = num(shop.bestLanded, nil) or num(s.bestLandedMeters, nil) or k.bestLandedMeters
	local eligible = k.eligible
	if type(shop.eligible) == "boolean" then
		eligible = shop.eligible
	end
	return signature(b.owned, b.equipped, b.feast == true, cash, best, eligible)
end

-- MarketBridge.refresh() only for OUTSIDE changes: the shop is open, no request of the kit is on its
-- way, the newest snapshot is newer than the state the kit got last and differs from it (asked once
-- per difference). The kit's own purchases and switches never cause a refresh.
function Host.reconcile()
	if not st.bound or st.inFlight > 0 or not BaitShop.marketOpen() or st.snapAt < st.kitAt then
		return
	end
	local sig = snapSignature()
	if sig == nil or sig == st.kitSig or sig == st.askedFor then
		return
	end
	st.askedFor = sig
	pcall(st.bridge.refresh)
end

function Host.onKitState(method, state)
	local was = st.kit
	st.kit = state
	st.kitAt = os.clock()
	local ok, sig = pcall(kitSignature, state)
	st.kitSig = ok and sig or nil
	st.askedFor = nil
	if type(was) == "table" and type(state.owned) == "table" and type(was.owned) == "table" then
		-- the shop's cues (the kit itself is silent): a confirmed purchase, a confirmed switch
		local bought = false
		for id in pairs(state.owned) do
			if was.owned[id] ~= true then
				bought = true
			end
		end
		if bought then
			U.sound("buy")
		elseif (method == "equip" or method == "setFeast" or method == "buy") and (state.equipped ~= was.equipped or state.feastEnabled ~= was.feastEnabled) then
			U.sound("equip")
		end
	end
end

-- Remember the state each bridge call hands to the kit (the kit's files are untouched: these are
-- thin wrappers on the shared bridge table, in front of the kit's own functions).
function Host.wrap(bridge)
	for _, name in ipairs({ "read", "buy", "equip", "setFeast" }) do
		local inner = bridge[name]
		if type(inner) == "function" then
			bridge[name] = function(...)
				st.inFlight += 1
				local res = table.pack(pcall(inner, ...))
				st.inFlight = math.max(0, st.inFlight - 1)
				if not res[1] then
					error(res[2], 0)
				end
				if type(res[2]) == "table" then
					pcall(Host.onKitState, name, res[2])
				end
				return table.unpack(res, 2, res.n)
			end
		end
	end
end

function Host.watch(playerGui)
	local gui = playerGui:WaitForChild("BaitMarket", 30)
	local root = gui and gui:WaitForChild("Root", 10)
	local shade = root and root:WaitForChild("Shade", 10)
	if not shade then
		warn("[BaitShop] the kit's shop screen (PlayerGui.BaitMarket) was not found")
		return
	end
	st.shade = shade
	local function changed()
		local open = shade.Visible == true
		if open ~= st.marketOpen then
			st.marketOpen = open
			U.sound(open and "open" or "close")
			if not open then
				D.close() -- the Details view never outlives the shop
			end
		end
	end
	shade:GetPropertyChangedSignal("Visible"):Connect(changed)
	changed()
end

function Host.attach()
	local player = Players.LocalPlayer
	local playerGui = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui")
	local scripts = script.Parent and script.Parent.Parent
	local market = scripts and scripts:WaitForChild("BaitMarket", 30)
	local mod = market and market:WaitForChild("MarketBridge", 10)
	if not (mod and mod:IsA("ModuleScript")) then
		warn("[BaitShop] StarterPlayerScripts.BaitMarket.MarketBridge is missing: the Bait Shop stays closed")
		return
	end
	local ok, bridge = pcall(require, mod)
	if not ok or type(bridge) ~= "table" or type(bridge.attach) ~= "function" or type(bridge.open) ~= "function" or type(bridge.refresh) ~= "function" then
		warn("[BaitShop] MarketBridge could not be loaded: " .. tostring(bridge))
		return
	end
	st.bridge = bridge
	task.spawn(Host.watch, playerGui)
	-- the server's RemoteFunction (phase 17). Until it exists the shop stays closed.
	local ocean = ReplicatedStorage:WaitForChild("Ocean")
	local net = ocean:WaitForChild("Net", 120)
	if not net then
		return
	end
	local function isMarket(inst)
		return inst ~= nil and inst.Name == "Market" and inst:IsA("RemoteFunction")
	end
	local remote = net:FindFirstChild("Market")
	if not isMarket(remote) then
		remote = nil
		local deadline = os.clock() + 600
		while not remote and os.clock() < deadline do
			local c = net:FindFirstChild("Market")
			if isMarket(c) then
				remote = c
			else
				task.wait(1)
			end
		end
	end
	if not remote then
		warn("[BaitShop] ReplicatedStorage.Ocean.Net.Market is missing: the Bait Shop stays closed")
		return
	end
	local okAttach, err = pcall(bridge.attach, remote, BaitShop._details)
	if not okAttach then
		warn("[BaitShop] MarketBridge.attach failed: " .. tostring(err))
		return
	end
	Host.wrap(bridge)
	st.bound = true
end

----------------------------------------------------------------------------------------
-- public API
----------------------------------------------------------------------------------------
local function makeLayer(gui)
	ui.gui = gui
	ui.curtain = new("TextButton", { Name = "Curtain", Text = "", AutoButtonColor = false, BorderSizePixel = 0, BackgroundColor3 = H("030618"), BackgroundTransparency = 0.35, Size = S(1, 1), ZIndex = 1, Selectable = false }, gui)
	ui.layer = fr(gui, 0, 0, 1600, 1010, { Name = "Layer", AnchorPoint = VC, Position = S(0.5, 0.5), ZIndex = 2 })
	ui.layerScale = new("UIScale", nil, ui.layer)
	ui.conns[#ui.conns + 1] = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		st.layoutGen += 1
		local gen = st.layoutGen
		task.delay(0.15, function()
			if gen == st.layoutGen and st.open and ui.layer then
				D.redraw()
			end
		end)
	end)
end

function BaitShop.init(o)
	if type(o) == "table" then
		opt.fire, opt.money, opt.sfx, opt.toast = o.fire, o.money, o.sfx, o.toast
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
	for _, name in ipairs({ "OceanBaitShop", "OceanBaitDetails" }) do
		local old = playerGui:FindFirstChild(name)
		if old then
			old:Destroy() -- (OceanBaitShop: the retired screen of an older client)
		end
	end
	-- above the kit's shop (DisplayOrder 64)
	local gui = new("ScreenGui", { Name = "OceanBaitDetails", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 66, Enabled = false }, nil)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	end)
	gui.Parent = playerGui
	makeLayer(gui)
	task.spawn(function()
		local ok, err = pcall(Host.attach)
		if not ok then
			warn("[BaitShop] binding the shop failed: " .. tostring(err))
		end
	end)
end

-- the kit's shop is on screen (read from the kit's own screen, so its X and B are seen too)
function BaitShop.marketOpen()
	local shade = st.shade
	return shade ~= nil and shade.Parent ~= nil and shade.Visible == true
end

function BaitShop.isOpen()
	return st.open == true or BaitShop.marketOpen()
end

-- every way into the Bait Shop ends here: MarketBridge.open(true)
function BaitShop.open(_tab)
	if not st.bound then
		if type(opt.toast) == "function" then
			pcall(opt.toast, "The Bait Shop is not ready yet")
		end
		return false
	end
	if BaitShop.marketOpen() then
		return true
	end
	local ok = pcall(st.bridge.open, true)
	return ok
end

function BaitShop.close()
	D.close()
	if st.bound and BaitShop.marketOpen() then
		pcall(st.bridge.open, false)
	end
end

-- the kit's labelled Details action (MarketBridge calls it with the quote function)
function BaitShop._details(fetchQuote)
	D.open(fetchQuote)
end

function BaitShop.setSnapshot(snap)
	if type(snap) ~= "table" then
		return
	end
	st.snap = snap
	st.snapAt = os.clock()
	local a = snap.aurora
	if st.aurora and type(a) == "table" and a.owned == true then
		st.aurora = nil
	end
	if st.open then
		local ctx = context()
		local view = viewSig()
		if ctx ~= st.ctx then
			-- the chain, the Feast switch, the base luck or the landing changed: ask again
			st.ctx = ctx
			st.view = view
			local keep = st.quotes[st.id]
			st.quotes = { [st.id] = keep }
			D.fetch(st.id, true)
			D.redraw()
		elseif view ~= st.view then
			st.view = view
			D.redraw()
		end
	end
	if st.bound then
		task.delay(0.3, Host.reconcile) -- (a beat later: an answer of the server to the kit may be on its way)
	end
end

function BaitShop.notice(kind, data)
	data = type(data) == "table" and data or {}
	if kind == "Bought" and data.kind == "aurora" then
		st.aurora = nil
		st.auroraJust = true -- the row stays as "Owned" until the view closes
		U.sound("buy")
		if st.open then
			U.say("Aurora Pearl! Base luck is 5× for good")
			D.redraw()
		end
	elseif kind == "Denied" and st.aurora and (data.action == "buyAurora" or data.action == nil) then
		st.aurora = nil
		U.sound("deny")
		if st.open then
			U.say(DENIED_TEXT[tostring(data.reason)] or "That did not go through")
			D.redraw()
		end
	end
end

function BaitShop.setReducedMotion(on)
	BaitShop.reducedMotion = on == true
end

----------------------------------------------------------------------------------------
-- Edit-mode test of the Details view (never used by the game): the same view under `parent`.
-- o = { size = Vector2, snapshot = table, quotes = { [id] = quote | { fail = "Reason" } }, id = offer,
--       col = 1..3, perfect = bool, money = fn, fire = fn, odds = a copy of the LuckyOdds module }
----------------------------------------------------------------------------------------
function BaitShop._destroy()
	D.clear()
	for _, c in ipairs(ui.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	ui.conns = {}
	if ui.gui then
		pcall(function()
			ui.gui:Destroy()
		end)
	end
	ui.gui, ui.layer, ui.curtain, ui.layerScale = nil, nil, nil, nil
	st.open, st.fetch, st.quotes, st.aurora, st.msg = false, nil, {}, nil, nil
end

function BaitShop._preview(parent, o)
	o = type(o) == "table" and o or {}
	BaitShop._destroy()
	ui.preview = true
	ui.force = { size = o.size }
	opt.money = o.money
	opt.fire = o.fire
	if type(o.odds) == "table" then
		oddsModule, oddsLooked = o.odds, true -- (a test copy of the shared odds module)
	end
	st.snap = type(o.snapshot) == "table" and o.snapshot or {}
	local size = o.size or Vector2.new(1600, 900)
	local holder = new("Frame", { Name = "BaitDetailsPreview", BackgroundTransparency = 1, BorderSizePixel = 0, Size = O(size.X, size.Y), ClipsDescendants = true }, parent)
	makeLayer(holder)
	local quotes = type(o.quotes) == "table" and o.quotes or {}
	st.id = o.id
	st.open = false
	D.open(function(id)
		local v = quotes[id]
		if type(v) == "table" and v.fail then
			return nil, v.fail
		end
		return v
	end)
	if type(o.id) == "string" then
		D.pick(o.id)
	end
	if o.col or o.perfect ~= nil then
		st.col, st.perfect = o.col or 3, o.perfect == true
		D.redraw()
	end
	return holder
end

-- Edit-mode test of the host logic: bind a stand-in bridge and a stand-in "shop is open" frame
function BaitShop._bind(bridge, shade)
	ui.preview = true -- (no sounds in Edit)
	st.bridge, st.shade = bridge, shade
	Host.wrap(bridge)
	st.bound = true
end

function BaitShop._tap(name)
	local fn = ui.taps[name]
	if fn then
		fn()
		return true
	end
	return false
end

function BaitShop._state()
	local rec = st.quotes[st.id or ""]
	local taps = {}
	for name in pairs(ui.taps) do
		taps[#taps + 1] = name
	end
	table.sort(taps)
	return {
		open = st.open, id = st.id, quote = rec and rec.state or nil, why = rec and rec.why or nil, col = st.col, perfect = st.perfect,
		bound = st.bound, marketOpen = BaitShop.marketOpen(), aurora = st.aurora ~= nil, msg = st.msg, cls = st.cls, taps = taps,
		kitSig = st.kitSig, askedFor = st.askedFor, inFlight = st.inFlight,
		outcomes = ui.popup and ui.popup.outcomeCount or nil,
	}
end

return BaitShop
