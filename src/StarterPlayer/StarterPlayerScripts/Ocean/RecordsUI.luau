--!nonstrict
-- LIFT THE OCEAN! / RecordsUI (client), phase 22 RECORDS-UI job. Kept out of HUD (HUD is at Roblox's
-- 200,000-character limit) and drawn in the HUD's own look (Montserrat Heavy, thick ink outlines,
-- gradient "faces", the 1000-unit-tall canvas scaled with one UIScale).
-- Personal records are the SERVER's read-only observations of saved copies (Profile.records): nothing
-- here decides, rolls or changes anything. This module only shows them:
--   1. the celebration: "NEW SIZE RECORD!" / "NEW INCOME RECORD!" / "DEEPEST CATCH!" / "FIRST SECRET!" /
--      "BIOME COMPLETE!" when, and only when, Result.newRecords names a record this catch set. It never
--      blocks anything (no input, nothing waits for it): the Controller starts it as the breach begins,
--      after the reveal and the reel-up. AUTO lifts get a compact version.
--   2. the Records panel (a small round trophy button beside the HUD's top-right buttons): the five
--      records and the favourite shown on the plot's plaque (Showcase "favourite", key | nil).
--
-- API (every function is non-yielding and safe to call in any order, before init too)
--   RecordsUI.init(opts)   opts = { remotes, sfx, sound(cue, volume), money(v), toast(text),
--                          reducedMotion() -> bool }
--   RecordsUI.setSnapshot(snap)      snap.records (decision 2), snap.log, snap.expansion
--   RecordsUI.notice(kind, data)     Notice "Favourite" (the server's answer to Showcase "favourite")
--   RecordsUI.celebrate(result, o)   o = { auto = bool }: plays when result.newRecords lists a record
--                                    key; returns the seconds it will stay on screen (0 = nothing shown)
--   RecordsUI.setContext(mode, blocked)  the Controller's mode ("Idle" ...) and whether another screen
--                                    is open: the button shows in Idle only; leaving Idle closes the panel
--   RecordsUI.open() .close() .isOpen() .cancel() (the celebration goes at once)
--   RecordsUI._preview(host, o)  ._celebrate(result, o)  ._state()  ._destroy()   look test only
-- Payload (CONTRACT22 decision 2 / work/server22/PAYLOADS.md): records = { largest = { uid, speciesId,
-- tier, size, length }, richest = { uid, speciesId, tier, size, rate }, deepest = { uid, speciesId,
-- meters }, firstSecret = { uid, speciesId, at }, biomes = { [stage] = true }, favourite = key | nil };
-- Result.newRecords = { "largest" | "richest" | "deepest" | "firstSecret" | "biome" ... } | nil,
-- Result.records, Result.biomeCompleted = stage. Every field is guarded: anything missing shows nothing.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local Config = require(Ocean:WaitForChild("Config"))

local function optional(parent, name)
	local m = parent and parent:FindFirstChild(name)
	if not m then
		return nil
	end
	local ok, r = pcall(require, m)
	if ok and type(r) == "table" then
		return r
	end
	return nil
end
local Cash = optional(Ocean, "Cash")
local SV = optional(script.Parent, "SpeciesView")

local RecordsUI = {}

----------------------------------------------------------------------------------------
-- look (the HUD's palette and helpers, trimmed)
----------------------------------------------------------------------------------------
local V0 = Vector2.new(0, 0)
local VC = Vector2.new(0.5, 0.5)
local WHITE = Color3.new(1, 1, 1)
local function H(s)
	return Color3.fromHex(s)
end
local INK = H("0a0815")
local TINT_HEX = { "e0faff", "84ff64", "5df3ff", "ec90ff", "fff04d", "ff79bd" } -- Common .. Secret (HUD)
local TIER_NAMES = (Config.tuning and Config.tuning.tierNames) or { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Secret" }
local C = { gold = H("ffed60"), mint = H("70ff3b"), sky = H("8af7ff"), cream = H("fffbe0"), cash = H("62ff3f"), dim = H("aab3d6"), navy = H("202a60") }
local BG = {
	gold = "fff992 ffbf22@.54 ff8506", lime = "b4ff4c 75fc0d@.46 39cf09", sea = "61ecff 259bff@.55 1762f4",
	grey = "c9cede 8d94ab@.5 6b718a", close = "ff867a ff434c@.48 f40011", head = "ff8e06 ffcf24@.35 ffed86@.8 ffb500",
	pink = "ffb6e6 ff6fc8@.5 d62fa0", rainbow = "ff419a@.02 ff8176@.15 ffe450@.29 9dfa5b@.46 29f4e5@.6 6586fe@.76 e254fc@.91",
	blue = "62e4ff 1699ff", dark = "495679 20233b",
}
local FONT
do
	local ok, f = pcall(Font.new, "rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
	FONT = ok and f or Font.fromEnum(Enum.Font.FredokaOne)
end
local INNER = nil
pcall(function()
	INNER = Enum.BorderStrokePosition.Inner
end)
local AX = { L = Enum.TextXAlignment.Left, C = Enum.TextXAlignment.Center, R = Enum.TextXAlignment.Right }
local BACK, QUAD, LINEAR = Enum.EasingStyle.Back, Enum.EasingStyle.Quad, Enum.EasingStyle.Linear
local OUT, IN = Enum.EasingDirection.Out, Enum.EasingDirection.In
local clamp = math.clamp

-- the five records: key, panel title, celebration headline, colours, the plaque's favourite key
local KINDS = {
	largest = { order = 3, title = "LARGEST CATCH", head = "NEW SIZE RECORD!", short = "SIZE RECORD", bg = BG.gold, accent = "ffe14a", icon = "📏" },
	richest = { order = 4, title = "TOP EARNER", head = "NEW INCOME RECORD!", short = "INCOME RECORD", bg = BG.lime, accent = "86ff5a", icon = "💰" },
	deepest = { order = 5, title = "DEEPEST CATCH", head = "DEEPEST CATCH!", short = "DEPTH RECORD", bg = BG.sea, accent = "8af7ff", icon = "⚓" },
	firstSecret = { order = 1, title = "FIRST SECRET", head = "FIRST SECRET!", short = "FIRST SECRET", bg = BG.pink, accent = "ff9ad8", icon = "✨" },
	biome = { order = 2, title = "BIOMES COMPLETE", head = "BIOME COMPLETE!", short = "BIOME COMPLETE", bg = BG.rainbow, accent = "b6ff8a", icon = "🌊" },
}
local PANEL_KEYS = { "largest", "richest", "deepest", "firstSecret", "biomes" }
local FAV_KEYS = { largest = true, richest = true, deepest = true, firstSecret = true, biomes = true }
-- the panel row of a record key ("biomes" in the panel = "biome" in the celebration)
local function kindOf(key)
	return KINDS[key == "biomes" and "biome" or key]
end

local st = {
	inited = false, preview = false, gui = nil, root = nil, scale = nil, btnLayer = nil, s = 1, rootW = 1778, rootH = 1000,
	phone = false, touch = false, portrait = false, opts = {}, snap = nil, records = nil, favourite = nil,
	open = false, mode = "Idle", blocked = false, pendingFav = nil, pendingAt = 0, lastFire = 0, unseen = false,
	celeb = nil, celebGen = 0, popGen = 0, conns = {}, hudRoot = nil, rows = {}, panel = nil, built = false,
}

local function reduced()
	local f = st.opts.reducedMotion
	if type(f) == "function" then
		local ok, v = pcall(f)
		return ok and v == true
	end
	return f == true
end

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
	return new("UICorner", { CornerRadius = radius and UDim.new(0, radius) or UDim.new(1, 0) }, parent)
end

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
	return new("UIGradient", { Rotation = rot or 90, Color = cseq(spec) }, parent)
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

-- display text (the HUD's txt): o = { t, s, c, pos, size, anchor, ax, st, sh, rich, auto, fit, z, order, name, wrap }
local SH = setmetatable({}, { __mode = "k" })
local function txt(parent, o)
	local size = o.s or 32
	local props = {
		Name = o.name or "T", BackgroundTransparency = 1, BorderSizePixel = 0, FontFace = FONT, Text = o.t or "",
		TextSize = size, TextColor3 = o.c or WHITE, ZIndex = o.z or 2, LayoutOrder = o.order or 0,
		Position = o.pos or O(0, 0), Size = o.size or S(1, 1), AnchorPoint = o.anchor or V0,
		TextXAlignment = AX[o.ax or "C"], TextYAlignment = Enum.TextYAlignment.Center, TextWrapped = o.wrap == true, RichText = o.rich == true,
	}
	if o.auto then
		props.AutomaticSize = Enum.AutomaticSize.X
	end
	local thick = o.st or math.max(1.5, size * 0.095)
	local shadow = nil
	if o.sh then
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
		stroke(l, thick, INK, 0, true)
	end
	if shadow then
		SH[l] = shadow
	end
	return l
end

local function setT(l, text)
	if l and l.Text ~= text then
		l.Text = text
		local s = SH[l]
		if s then
			s.Text = string.gsub(text, "<[^>]*>", "")
		end
	end
end

-- springy press on a button's UIScale (no motion: none)
local function pressable(btn, sc)
	btn.MouseButton1Down:Connect(function()
		if not reduced() then
			tween(sc, 0.07, { Scale = 0.935 })
		end
	end)
	local function up()
		if sc.Scale ~= 1 then
			if reduced() then
				sc.Scale = 1
			else
				tween(sc, 0.22, { Scale = 1 }, BACK, OUT)
			end
		end
	end
	btn.MouseButton1Up:Connect(up)
	btn.MouseLeave:Connect(up)
end

local function glossSeq(hiF, hiA, loF, loA)
	hiF = clamp(hiF, 0.01, 0.45)
	loF = clamp(loF, 0.01, 0.45)
	return nseq({ 0, 1 - hiA, hiF, 1 - hiA, hiF, 1, 1 - loF, 1, 1 - loF, 1 - loA, 1, 1 - loA })
end

-- AssetIds images (creature portraits, the stud texture), looked up lazily
local IDS = nil
local function ids()
	if IDS == nil then
		IDS = false
		local t = optional(Ocean, "AssetIds")
		if t and type(t.images) == "table" then
			IDS = t.images
		end
	end
	return IDS or nil
end

-- the HUD's ".face": rounded box, ink border, gradient, gloss, ring, drop shadow, studs, shine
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
	rec.line = stroke(body, b, INK)
	rec.grad = grad(body, o.rot or 90, o.bg or BG.gold)
	local tex = ids() and ids()["ui/icon/studs"]
	if o.dots and tex then
		local d = new("ImageLabel", { Name = "Dots", BackgroundTransparency = 1, Image = tex, ScaleType = Enum.ScaleType.Tile, TileSize = O(30, 30), Position = O(b, b), Size = P(1, -2 * b, 1, -2 * b), ZIndex = 1 }, body)
		corner(d, math.max(2, r - b))
	end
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
	if o.shine then
		local sh = fr(body, { Name = "Shine", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = O(b, b), Size = P(1, -2 * b, 1, -2 * b) })
		corner(sh, math.max(2, r - b))
		rec.shine = new("UIGradient", { Rotation = 26, Transparency = SHINE }, sh)
	end
	if o.btn then
		pressable(body, rec.sc)
	end
	return rec
end

----------------------------------------------------------------------------------------
-- data (pure helpers; every field guarded)
----------------------------------------------------------------------------------------
local function num(v)
	local n = tonumber(v)
	if n and n == n and n ~= math.huge and n ~= -math.huge then
		return n
	end
	return nil
end

local function commas(n)
	local s = string.format("%.0f", n or 0)
	local out = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	return (string.gsub(out, "^,", ""))
end

local function money(v)
	local f = st.opts.money
	if type(f) == "function" then
		local ok, s = pcall(f, v)
		if ok and type(s) == "string" then
			return s
		end
	end
	if Cash and type(Cash.short) == "function" then
		local ok, s = pcall(Cash.short, v)
		if ok and type(s) == "string" then
			return s
		end
	end
	return "$" .. tostring(v or 0)
end

local function zones()
	local T = Config.tuning or {}
	return T.zones or {}
end

-- the biome of a stage number (1..12) or id
local function zoneOf(stage)
	local list = zones()
	local i = num(stage)
	if i then
		return list[math.floor(i)], math.floor(i)
	end
	for k, z in ipairs(list) do
		if z.id == stage or z.name == stage then
			return z, k
		end
	end
	return nil, nil
end

local function speciesName(id)
	local rec = type(Config.species) == "table" and id and Config.species[id] or nil
	if rec and rec.name then
		return tostring(rec.name)
	end
	return id and tostring(id) or "?"
end

local function tierOf(v)
	local t = num(v)
	if t then
		return clamp(math.floor(t + 0.5), 1, 6)
	end
	for i, name in ipairs(TIER_NAMES) do
		if name == v then
			return i
		end
	end
	return nil
end

local function tinted(text, tier)
	local t = tierOf(tier)
	if not t then
		return text
	end
	return '<font color="#' .. TINT_HEX[t] .. '">' .. text .. "</font>"
end

local function esc(s)
	s = string.gsub(tostring(s or ""), "&", "&amp;")
	s = string.gsub(s, "<", "&lt;")
	return (string.gsub(s, ">", "&gt;"))
end

local function lengthText(v)
	local n = num(v)
	if not n or n <= 0 then
		return nil
	end
	if n >= 100 then
		return commas(n) .. " studs long"
	end
	return string.format("%.1f studs long", n)
end

-- the biome table: { [stage] = true } with number or string keys (a sparse table may arrive either way)
local function biomeSet(t)
	local out, n = {}, 0
	if type(t) ~= "table" then
		return out, 0
	end
	for k, v in pairs(t) do
		if v == true or v == 1 then
			local z, i = zoneOf(k)
			if z and i and not out[i] then
				out[i] = true
				n = n + 1
			end
		end
	end
	return out, n
end

-- one record entry, or nil when it is not a usable table
local function entry(t, key)
	if type(t) ~= "table" then
		return nil
	end
	local e = t[key]
	if type(e) ~= "table" or (e.speciesId == nil and e.uid == nil) then
		return nil
	end
	return e
end

-- the record keys this Result set, ordered (rarest moment first), valid names only, no repeats
function RecordsUI.newKeys(result)
	if type(result) ~= "table" or type(result.newRecords) ~= "table" then
		return {}
	end
	local seen, out = {}, {}
	for _, k in ipairs(result.newRecords) do
		if k == "biomes" then
			k = "biome"
		end
		if type(k) == "string" and KINDS[k] and not seen[k] then
			seen[k] = true
			out[#out + 1] = k
		end
	end
	table.sort(out, function(a, b)
		return KINDS[a].order < KINDS[b].order
	end)
	return out
end

-- headline + detail line of each record of a Result (rich text, safe)
function RecordsUI.lines(result)
	local keys = RecordsUI.newKeys(result)
	local recs = type(result) == "table" and type(result.records) == "table" and result.records or nil
	local before = type(result) == "table" and type(result.recordsBefore) == "table" and result.recordsBefore or nil
	local name = esc(type(result) == "table" and result.name or speciesName(result and result.speciesId))
	local tier = type(result) == "table" and result.tier or nil
	local out = {}
	for _, k in ipairs(keys) do
		local kind = KINDS[k]
		local detail = nil
		if k == "largest" then
			local e = entry(recs, "largest")
			detail = lengthText(e and e.length)
			local was = entry(before, "largest")
			local n = num(was and was.length)
			if detail and n then
				detail = detail .. (n >= 100 and ("  (was " .. commas(n) .. ")") or string.format("  (was %.1f)", n))
			end
		elseif k == "richest" then
			local e = entry(recs, "richest")
			local rate = (e and e.rate) or result.rate
			detail = rate and ('<font color="#86ff5a">+' .. esc(money(rate)) .. "/s</font>") or nil
			local was = entry(before, "richest")
			if detail and was and was.rate then
				detail = detail .. "  (was +" .. esc(money(was.rate)) .. "/s)"
			end
		elseif k == "deepest" then
			local e = entry(recs, "deepest")
			local m = num(e and e.meters) or num(result.catchMeters)
			detail = m and (commas(m) .. " m deep") or nil
			local was = entry(before, "deepest")
			local n = num(was and was.meters)
			if detail and n then
				detail = detail .. "  (was " .. commas(n) .. " m)"
			end
		elseif k == "firstSecret" then
			detail = "your first Secret"
		elseif k == "biome" then
			local z = zoneOf(result.biomeCompleted or result.stage)
			local count = nil
			if z and SV and type(SV.perBiome) == "function" then
				local ok, n = pcall(SV.perBiome, st.snap)
				count = ok and num(n) or nil
			end
			local where = z and esc(z.name) or "a biome"
			detail = where .. (count and ("  •  all " .. tostring(count) .. " caught") or "  •  every animal caught")
		end
		local line = (k == "biome") and (detail or "") or (tinted(name, tier) .. (detail and ("  •  " .. detail) or ""))
		out[#out + 1] = { key = k, head = kind.head, short = kind.short, line = line, bg = kind.bg, accent = kind.accent, icon = kind.icon, title = kind.title }
	end
	return out
end

----------------------------------------------------------------------------------------
-- the screen (one ScreenGui "OceanRecords"; in a look test: a host frame)
----------------------------------------------------------------------------------------
local function sizeOf()
	local host = st.gui
	local size = host and host.AbsoluteSize or Vector2.new(0, 0)
	if size.X < 2 or size.Y < 2 then
		local cam = Workspace.CurrentCamera
		size = cam and cam.ViewportSize or Vector2.new(1600, 900)
		if size.X < 2 or size.Y < 2 then
			size = Vector2.new(1600, 900)
		end
	end
	return size
end

-- the HUD's own layout classes and canvas scale (HUD layout(): phone, portrait, s)
local function measure()
	local size = sizeOf()
	local touch = UIS.TouchEnabled and not UIS.MouseEnabled
	local phone = size.Y <= 500 or (touch and math.min(size.X, size.Y) < 560)
	if st.force then
		if st.force.phone ~= nil then
			phone = st.force.phone
		end
		if st.force.touch ~= nil then
			touch = st.force.touch
		end
	end
	local portrait = size.X / size.Y < 0.8
	local s = portrait and (size.X / 790) or math.min(size.Y / 1000, size.X / 1515)
	st.phone, st.touch, st.portrait, st.s = phone, touch, portrait, s
	st.rootW, st.rootH = size.X / s, size.Y / s
	st.px = size
	return size
end

local refreshPanel, layoutPanel, buildPanel

local function play(name)
	local sfx = st.opts.sfx
	if type(sfx) == "table" and type(sfx.play) == "function" then
		pcall(sfx.play, name)
	end
end

----------------------------------------------------------------------------------------
-- the Records button: a round button like the HUD's top-right ones, just left of them
----------------------------------------------------------------------------------------
local function buildButton()
	local layer = st.btnLayer
	local b = new("TextButton", {
		Name = "RecordsButton", Text = "", AutoButtonColor = false, BackgroundColor3 = H("0a1731"), BackgroundTransparency = 0.21,
		AnchorPoint = V0, Size = O(44, 44), Visible = false, ZIndex = 5,
	}, layer)
	corner(b)
	stroke(b, 3, H("08182b"))
	local ring = fr(b, { Name = "Ring", AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(0.8, 0.8) })
	corner(ring)
	stroke(ring, 2, C.gold, 0.35)
	local glyph = new("TextLabel", {
		Name = "Glyph", BackgroundTransparency = 1, Text = "🏆", FontFace = FONT, TextScaled = true, TextColor3 = WHITE,
		AnchorPoint = VC, Position = S(0.5, 0.52), Size = S(0.56, 0.56), ZIndex = 6,
	}, b)
	local badge = fr(b, { Name = "New", BackgroundTransparency = 0, BackgroundColor3 = H("ff3d55"), AnchorPoint = VC, Position = S(0.86, 0.14), Size = S(0.32, 0.32), ZIndex = 7, Visible = false })
	corner(badge)
	stroke(badge, 2, INK)
	new("TextLabel", { BackgroundTransparency = 1, Text = "!", FontFace = FONT, TextScaled = true, TextColor3 = WHITE, Size = S(1, 1), ZIndex = 8 }, badge)
	local sc = new("UIScale", nil, b)
	pressable(b, sc)
	local function toggle()
		if st.open then
			RecordsUI.close()
		else
			RecordsUI.open()
		end
	end
	b.Activated:Connect(toggle)
	-- a touch target of at least 44 px, growing left and down (away from the HUD's own buttons)
	local hitArea = new("TextButton", { Name = "Hit", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = S(1, 0), Size = O(44, 44), ZIndex = 9 }, b)
	pressable(hitArea, sc)
	hitArea.Activated:Connect(toggle)
	st.hitArea = hitArea
	st.button, st.badge, st.glyph = b, badge, glyph
end

-- the HUD's top-right cluster (Quick / Motion), read only: { left, top, size, visible } in pixels of our layer
local function hudCluster()
	local root = st.hudRoot
	if root == nil or root.Parent == nil then
		root = nil
		if not st.preview then
			local player = Players.LocalPlayer
			local pg = player and player:FindFirstChildOfClass("PlayerGui")
			local hud = pg and pg:FindFirstChild("OceanHUD")
			root = hud and hud:FindFirstChild("Root")
			st.hudRoot = root
		end
	end
	local tr = root and root:FindFirstChild("TopRight")
	if not tr or not tr:IsA("GuiObject") then
		return nil
	end
	local left, top, size = nil, nil, nil
	for _, c in ipairs(tr:GetChildren()) do
		if c:IsA("GuiButton") and c.Visible then
			local x = c.AbsolutePosition.X
			if left == nil or x < left then
				left, top, size = x, c.AbsolutePosition.Y, c.AbsoluteSize.Y
			end
		end
	end
	if left == nil then
		left, top, size = tr.AbsolutePosition.X + tr.AbsoluteSize.X - tr.AbsoluteSize.Y, tr.AbsolutePosition.Y, tr.AbsoluteSize.Y
	end
	local base = st.btnLayer.AbsolutePosition
	return { left = left - base.X, top = top - base.Y, size = size, visible = tr.Visible }
end

local function placeButton()
	local b = st.button
	if not b then
		return
	end
	local c = hudCluster()
	local size, x, y, hudOn
	if c then
		size = math.max(24, c.size)
		x = c.left - math.floor(13 * size / 57 + 0.5) - size -- the cluster's own 13-unit gap
		y = c.top
		hudOn = c.visible
	else
		-- no HUD found: the same place from the HUD's formulas
		local m = st.phone and 75 or 57
		local s = st.s
		local inset = 36
		pcall(function()
			inset = GuiService:GetGuiInset().Y
		end)
		size = m * s
		x = st.px.X - (16 + 2 * m + 13 + 13 + m) * s
		y = math.floor(inset / s + 12) * s
		hudOn = true
	end
	b.Size = O(size, size)
	b.Position = O(x, y)
	if st.hitArea then
		st.hitArea.Size = O(math.max(44, size), math.max(44, size))
	end
	-- (a server without records, i.e. before phase 22, shows no button)
	local want = hudOn and st.mode == "Idle" and not st.blocked and not st.open and type(st.records) == "table"
	b.Visible = want == true
	if st.badge then
		st.badge.Visible = st.unseen
	end
end

----------------------------------------------------------------------------------------
-- the celebration
----------------------------------------------------------------------------------------
local function clearCeleb()
	local c = st.celeb
	st.celeb = nil
	if c and c.f then
		c.f:Destroy()
	end
end

-- builds the celebration for `lines` (RecordsUI.lines) under st.root; returns { f, sc, seconds, ... }
local function buildCeleb(lines, compact)
	local main = lines[1]
	local extra = #lines - 1
	local calm = reduced()
	-- between the catch card (top) and the decision bar; portrait: between the card and the side buttons
	-- (the card sits under the top bar there, so the top inset is added)
	local yFrac = compact and 0.3 or (st.portrait and 0.258 or (st.phone and 0.4 or 0.37))
	local yOff = 0
	if st.portrait then
		pcall(function()
			yOff = GuiService:GetGuiInset().Y / st.s
		end)
	end
	-- phones: bigger detail and chip text (a landscape phone also draws the whole thing 1.25x: it has the room)
	local detailS, chipS = st.phone and 38 or 30, st.phone and 30 or 24
	local chipH = chipS + 26
	local rows = (extra > 2 and st.portrait) and 2 or 1
	local holder = fr(st.root, { Name = "RecordCelebration", AnchorPoint = VC, Position = P(0.5, 0, yFrac, yOff), Size = O(860, compact and 150 or (196 + (extra > 0 and (rows * (chipH + 8) + 6) or 0))), ZIndex = 40 })
	local fit = math.min((st.phone and not st.portrait) and 1.25 or 1, (st.rootW - 30) / 860)
	local sc = new("UIScale", { Scale = fit * (compact and 0.62 or 1) }, holder)
	local rec = { f = holder, sc = sc, fit = fit * (compact and 0.62 or 1), parts = {} }
	-- soft rays behind the ribbon (no motion: none)
	if not calm and not compact then
		local rays = fr(holder, { Name = "Rays", AnchorPoint = VC, Position = P(0.5, 0, 0, 62), Size = O(10, 10), ZIndex = 40 })
		for i = 1, 10 do
			local ray = fr(rays, { BackgroundTransparency = 0.78, BackgroundColor3 = H(main.accent), AnchorPoint = Vector2.new(0.5, 1), Position = S(0.5, 0.5), Size = O(26, 300), Rotation = i * 36, ZIndex = 40 })
			new("UIGradient", { Rotation = 90, Transparency = nseq({ 0, 1, 0.5, 0.2, 1, 0.9 }) }, ray)
		end
		rec.rays = rays
	end
	-- the ribbon: the headline on the record's own colours
	local rib = face(holder, {
		name = "Ribbon", pos = P(0.5, 0, 0, 62), w = 760, h = 118, r = 24, b = 6, bg = main.bg, rot = main.key == "biome" and 20 or 90,
		shine = true, dots = true, drop = 8, dropC = "0e0a29", hiA = 0.5, lo = 10, loA = 0.35, z = 41,
	})
	rib.f.Rotation = compact and 0 or -2.5
	rec.ribbon = rib
	local title = main.head
	txt(rib.body, { name = "Head", t = title, s = 64, c = C.cream, sh = true, st = 6, pos = P(0, 70, 0, 6), size = P(1, -140, 1, -18), z = 44, fit = 24 })
	for side = 0, 1 do
		local star = txt(rib.f, {
			name = "Star", t = main.icon, s = 58, st = 0, anchor = VC, pos = P(side, side == 0 and 34 or -34, 0.5, -4),
			size = O(84, 84), z = 46,
		})
		star.Rotation = side == 0 and -14 or 14
		rec.parts[#rec.parts + 1] = star
	end
	-- the detail line: what, and how much
	if main.line ~= "" then
		local pill = fr(holder, {
			Name = "Detail", BackgroundTransparency = 0.12, BackgroundColor3 = H("191030"), AnchorPoint = Vector2.new(0.5, 0),
			Position = P(0.5, 0, 0, 128), Size = O(0, 52), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 42,
		})
		corner(pill)
		stroke(pill, 3, INK)
		new("UIPadding", { PaddingLeft = UDim.new(0, 22), PaddingRight = UDim.new(0, 22) }, pill)
		local l = txt(pill, { name = "Line", t = main.line, s = detailS, rich = true, auto = true, size = O(0, 52), z = 43 })
		pill.Size = O(0, detailS + 22)
		l.Size = O(0, detailS + 22)
		rec.pill, rec.line, rec.lineS = pill, l, detailS
	end
	-- more records of the same catch: small chips under it
	if extra > 0 and not compact then
		local row = fr(holder, { Name = "More", AnchorPoint = Vector2.new(0.5, 0), Position = P(0.5, 0, 0, 128 + detailS + 34), Size = O(860, rows * (chipH + 8)), ZIndex = 42 })
		local lay = hlist(row, 12, nil, Enum.VerticalAlignment.Top)
		pcall(function()
			lay.Wraps = true -- a third chip on a phone in portrait goes on a second line
		end)
		for i = 2, #lines do
			local ln = lines[i]
			local chip = fr(row, { Name = ln.key, BackgroundTransparency = 0, BackgroundColor3 = WHITE, Size = O(0, chipH), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = i, ZIndex = 42 })
			corner(chip, 14)
			stroke(chip, 4, INK)
			grad(chip, 90, ln.bg)
			new("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }, chip)
			txt(chip, { t = "+ " .. ln.short, s = chipS, auto = true, size = O(0, chipH), z = 43, st = 3 })
			rec.parts[#rec.parts + 1] = chip
		end
	end
	-- seconds on screen: a short beat; a little more per extra record (capped), less for AUTO
	rec.hold = compact and 1.5 or (2.1 + 0.45 * math.min(2, extra))
	rec.inT = (calm or compact) and 0 or 0.32
	rec.outT = calm and 0 or 0.22
	rec.seconds = rec.inT + rec.hold + rec.outT
	return rec
end

local function playCeleb(lines, compact)
	clearCeleb()
	if not st.root or #lines == 0 then
		return 0
	end
	measure()
	st.scale.Scale = st.s
	st.root.Size = S(1 / st.s, 1 / st.s)
	local ok, rec = pcall(buildCeleb, lines, compact)
	if not ok or type(rec) ~= "table" then
		warn("[RecordsUI] celebration failed: " .. tostring(rec))
		clearCeleb()
		return 0
	end
	st.celeb = rec
	st.celebGen = st.celebGen + 1
	local gen = st.celebGen
	local calm = reduced()
	local target = rec.sc.Scale
	if rec.inT > 0 then
		rec.sc.Scale = target * 0.45
		tween(rec.sc, rec.inT, { Scale = target }, BACK, OUT)
		if rec.ribbon.shine then
			rec.ribbon.shine.Offset = Vector2.new(-1, 0)
			tween(rec.ribbon.shine, 0.7, { Offset = Vector2.new(1, 0) }, QUAD, OUT, 0.18)
		end
		for i, p in ipairs(rec.parts) do
			local ps = new("UIScale", { Scale = 0.2 }, p)
			tween(ps, 0.3, { Scale = 1 }, BACK, OUT, 0.12 + 0.07 * i)
		end
	end
	if not compact then
		local snd = st.opts.sound
		if type(snd) == "function" then
			pcall(snd, "level_up", 0.55)
		else
			play("perfect")
		end
	end
	-- a detail line wider than the ribbon: the pill takes the ribbon's width and the text shrinks to fit
	task.delay(0.05, function()
		local l, pill = rec.line, rec.pill
		if st.celeb ~= rec or not l or not pill or l.Parent == nil then
			return
		end
		local k = math.max(0.01, rec.f.AbsoluteSize.X / 860)
		if l.AbsoluteSize.X / k > 776 then
			pill.AutomaticSize = Enum.AutomaticSize.None
			pill.Size = O(820, rec.lineS + 22)
			l.AutomaticSize = Enum.AutomaticSize.None
			l.Size = S(1, 1)
			l.TextScaled = true
			new("UITextSizeConstraint", { MaxTextSize = rec.lineS, MinTextSize = 14 }, l)
		end
	end)
	local rays = rec.rays
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		if st.celebGen ~= gen or st.celeb ~= rec then
			conn:Disconnect()
			return
		end
		local t = os.clock() - t0
		if rays and not calm then
			rays.Rotation = t * 22
		end
		if t >= rec.inT + rec.hold then
			conn:Disconnect()
			if rec.outT > 0 then
				tween(rec.sc, rec.outT, { Scale = target * 0.6 }, BACK, IN)
				tween(rec.f, rec.outT, { Position = rec.f.Position - O(0, 40) }, QUAD, IN)
			end
			task.delay(rec.outT + 0.02, function()
				if st.celebGen == gen and st.celeb == rec then
					clearCeleb()
				end
			end)
		end
	end)
	st.conns[#st.conns + 1] = conn
	return rec.seconds
end

-- starts the celebration for a Result (non-blocking): the seconds it stays on screen, 0 = none
function RecordsUI.celebrate(result, o)
	if type(result) ~= "table" then
		return 0
	end
	local lines = RecordsUI.lines(result)
	if #lines == 0 then
		return 0
	end
	-- the Result carries the updated records: the panel shows them at once
	if type(result.records) == "table" then
		st.records = result.records
		if result.records.favourite ~= nil or st.favourite == nil then
			st.favourite = FAV_KEYS[result.records.favourite] and result.records.favourite or nil
		end
	end
	st.unseen = true
	if refreshPanel then
		pcall(refreshPanel)
	end
	local compact = type(o) == "table" and o.auto == true
	local ok, seconds = pcall(playCeleb, lines, compact)
	if not ok then
		warn("[RecordsUI] celebrate: " .. tostring(seconds))
		clearCeleb()
		return 0
	end
	return seconds
end

function RecordsUI.cancel()
	st.celebGen = st.celebGen + 1
	clearCeleb()
end

----------------------------------------------------------------------------------------
-- the Records panel
----------------------------------------------------------------------------------------
local function portrait(label, speciesId)
	local key = speciesId and ("creature/" .. tostring(speciesId)) or nil
	local t = ids()
	local aid = key and t and t[key] or nil
	label.Image = aid or ""
	local shown = aid ~= nil
	if SV and type(SV.portrait) == "function" then
		local ok, v = pcall(SV.portrait, label, (not aid) and speciesId or nil)
		shown = shown or (ok and v == true)
	end
	local fb = label:FindFirstChild("FB")
	if fb then
		fb.Visible = not shown
	end
end

local function showcaseEvent()
	local r = st.opts.remotes
	if type(r) == "table" and type(r.find) == "function" then
		local ok, ev = pcall(r.find, "Showcase")
		if ok and ev then
			return ev
		end
	end
	local net = Ocean:FindFirstChild("Net")
	return net and net:FindFirstChild("Showcase") or nil
end

local function panelPop(text)
	local l = st.panelPop
	if not l then
		return
	end
	st.popGen = st.popGen + 1
	local gen = st.popGen
	setT(l, text)
	l.Visible = true
	task.delay(2.2, function()
		if st.popGen == gen and st.panelPop then
			st.panelPop.Visible = false
		end
	end)
end

local function chooseFavourite(key)
	if os.clock() - st.lastFire < 0.6 then
		return
	end
	local ev = showcaseEvent()
	if not ev then
		panelPop("The plot display is not ready yet")
		return
	end
	st.lastFire = os.clock()
	local want = key
	if st.favourite == key then
		want = nil -- tapping the shown one takes it off the plot
	end
	st.pendingFav = { key = want, at = os.clock() }
	play("click")
	pcall(function()
		ev:FireServer("favourite", want)
	end)
	refreshPanel()
	task.delay(4, function()
		if st.pendingFav and os.clock() - st.pendingFav.at >= 3.9 then
			st.pendingFav = nil
			refreshPanel()
		end
	end)
end

-- one row: tile + text block + "show on plot" button
local function buildRow(parent, key, order)
	local kind = kindOf(key)
	local row = { key = key }
	local bn = face(parent, {
		name = key, size = P(1, 0, 0, 120), h = 120, anchor = V0, pos = O(0, 0), r = 20, b = 4, bg = "34449a 171c4a", rot = 90,
		hiA = 0.18, lo = 6, loA = 0.35, ring = 3, ringA = 0.2, drop = 4, order = order,
	})
	row.f, row.face = bn.f, bn
	local tile = fr(bn.body, { Name = "Tile", BackgroundTransparency = 0, BackgroundColor3 = WHITE, Position = O(12, 12), Size = O(96, 96), ZIndex = 3 })
	corner(tile, 16)
	stroke(tile, 4, H("0a071b"))
	row.tileGrad = grad(tile, 90, kind.bg)
	local pic = new("ImageLabel", { Name = "Pic", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Position = O(6, 6), Size = P(1, -12, 1, -12), ZIndex = 4 }, tile)
	local fb = txt(pic, { name = "FB", t = kind.icon, s = 46, st = 0, z = 5 })
	fb.Name = "FB"
	row.pic = pic
	local info = fr(bn.body, { Name = "Info", Position = O(124, 8), Size = P(1, -124 - 238, 1, -16), ZIndex = 3 })
	vlist(info, 2, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)
	row.title = txt(info, { name = "Title", t = kind.title, s = 20, c = H(kind.accent), ax = "L", size = P(1, 0, 0, 24), order = 1, z = 4, st = 2.5, fit = 10 })
	row.name = txt(info, { name = "Name", s = 30, ax = "L", rich = true, size = P(1, 0, 0, 36), order = 2, z = 4, fit = 14 })
	row.value = txt(info, { name = "Value", s = 24, c = C.cream, ax = "L", rich = true, size = P(1, 0, 0, 30), order = 3, z = 4, fit = 12 })
	local btn = face(bn.body, { name = "Show", anchor = Vector2.new(1, 0.5), pos = P(1, -14, 0.5, 0), w = 214, h = 70, r = 14, b = 4, bg = BG.blue, btn = true, shine = true, drop = 4, z = 4 })
	row.btn = btn
	row.btnText = txt(btn.body, { name = "Label", s = 22, pos = O(8, 0), size = P(1, -16, 1, -4), z = 6, fit = 10, wrap = true })
	btn.body.Activated:Connect(function()
		if row.has then
			chooseFavourite(key)
		else
			play("click")
			panelPop(row.hint or "Not caught yet")
		end
	end)
	-- the biome strip (biomes row only): twelve little squares
	if key == "biomes" then
		local strip = fr(info, { Name = "Strip", Size = P(1, 0, 0, 22), LayoutOrder = 4, ZIndex = 4 })
		hlist(strip, 5, Enum.HorizontalAlignment.Left)
		row.cells = {}
		for i = 1, #zones() do
			local c = fr(strip, { Name = "B" .. i, BackgroundTransparency = 0, BackgroundColor3 = H("2a2f55"), Size = O(20, 20), LayoutOrder = i, ZIndex = 4 })
			corner(c, 5)
			stroke(c, 2, INK)
			row.cells[i] = c
		end
		row.strip = strip
	end
	return row
end

buildPanel = function()
	if st.built or not st.root then
		return
	end
	st.built = true
	local dim = new("TextButton", {
		Name = "Modal", Text = "", AutoButtonColor = false, BackgroundColor3 = H("060920"), BackgroundTransparency = 0.49, BorderSizePixel = 0,
		AnchorPoint = VC, Position = S(0.5, 0.5), Size = S(1.2, 1.2), ZIndex = 60, Visible = false,
	}, st.root)
	dim.Activated:Connect(function()
		play("click")
		RecordsUI.close()
	end)
	st.modal = dim
	local p = fr(dim, { Name = "Panel", AnchorPoint = VC, Position = P(0.5, 0, 0.5, 10), Size = O(980, 820), ZIndex = 61 })
	st.panel = p
	st.panelScale = new("UIScale", nil, p)
	corner(fr(p, { Name = "Drop", BackgroundTransparency = 0.55, BackgroundColor3 = H("14142d"), Position = O(0, 8), Size = S(1, 1) }), 23)
	local body = fr(p, { Name = "Body", BackgroundTransparency = 0.07, BackgroundColor3 = H("11111e"), Size = S(1, 1), Active = true })
	corner(body, 23)
	stroke(body, 7, H("0c0a13"))
	local ring = fr(body, { Name = "Ring", Position = O(7, 7), Size = P(1, -14, 1, -14) })
	corner(ring, 16)
	stroke(ring, 4, H("474559"))
	local hh = 95
	local head = face(p, { name = "Header", size = P(1, 42, 0, hh), pos = P(0.5, 0, 0, hh / 2 - 10), h = hh, r = 15, b = 6, bg = BG.head, rot = 20, hiA = 0.38, lo = 8, loA = 0.44, loC = "e17c00", ring = 0, drop = 4, dots = true, z = 5 })
	head.body.Active = true
	local sticker = txt(head.body, { name = "Sticker", t = "🏆", s = 70, st = 0, pos = O(14, -14), size = O(100, 100), z = 6 })
	sticker.Rotation = -10
	st.title = txt(head.body, { name = "Title", t = "Records", s = 56, c = H("fffde7"), sh = true, ax = "L", pos = O(125, 2), size = P(1, -230, 1, -6), z = 4, fit = 26 })
	local close = face(head.body, { name = "Close", anchor = Vector2.new(1, 0.5), pos = P(1, -15, 0.5, -1), w = 70, h = 68, r = 13, bg = BG.close, btn = true, drop = 4, shine = true, z = 6 })
	txt(close.body, { t = "X", s = 40, z = 7 })
	local function shut()
		play("click")
		RecordsUI.close()
	end
	close.body.Activated:Connect(shut)
	-- a bigger touch target around the X (phones: at least 44 px)
	local closeHit = new("TextButton", { Name = "Hit", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, AnchorPoint = VC, Position = S(0.5, 0.5), Size = O(96, 96), ZIndex = 8 }, close.f)
	pressable(closeHit, close.sc)
	closeHit.Activated:Connect(shut)
	local content = fr(body, { Name = "Content", Position = O(7, hh - 6), Size = P(1, -14, 1, -(hh - 6) - 9), ClipsDescendants = true })
	local sf = new("ScrollingFrame", {
		Name = "List", BackgroundTransparency = 1, BorderSizePixel = 0, Size = S(1, 1), CanvasSize = O(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 9, ScrollBarImageColor3 = H("9696ae"), VerticalScrollBarInset = Enum.ScrollBarInset.None,
	}, content)
	new("UIPadding", { PaddingTop = UDim.new(0, 14), PaddingRight = UDim.new(0, 20), PaddingBottom = UDim.new(0, 16), PaddingLeft = UDim.new(0, 14) }, sf)
	vlist(sf, 12)
	st.list = sf
	st.hint = txt(sf, { name = "Hint", t = "Tap SHOW ON PLOT to put one record on your plot's plaque", s = 22, c = C.sky, size = P(1, 0, 0, 30), order = 0, fit = 12, st = 2.5 })
	st.rows = {}
	for i, key in ipairs(PANEL_KEYS) do
		st.rows[key] = buildRow(sf, key, i)
	end
	st.note = txt(sf, { name = "Note", t = "Size = how long the animal is (not its income). Records count every catch you keep or let go.", s = 18, c = C.dim, size = P(1, 0, 0, 48), order = 99, wrap = true, st = 2, fit = 11 })
	st.panelPop = txt(p, { name = "Pop", s = 28, c = H("fff97a"), anchor = Vector2.new(0.5, 0), pos = P(0.5, 0, 1, 16), size = O(1300, 40), z = 62 })
	st.panelPop.Visible = false
end

-- sizes the panel for the screen: the HUD's panel rules (phone: zoomed 1.3, fewer columns)
layoutPanel = function()
	if not st.built then
		return
	end
	local z = st.phone and 1.3 or 1
	local w = math.min(980, st.rootW * (st.phone and 0.92 or 0.94) / z - 42)
	local narrow = w < 700
	local btnH = st.phone and 88 or 70 -- phones: at least 44 px to tap
	local rowH = narrow and (122 + btnH) or 120
	local need = 95 + 14 + 30 + 12 + 5 * (rowH + 12) + 48 + 30
	local h = math.min(need, (st.rootH * 0.89 - 30) / z)
	st.panel.Size = O(w, h)
	st.panelScale.Scale = z
	st.narrow = narrow
	-- the hint takes two lines on a narrow panel (no tiny text)
	st.hint.TextWrapped = narrow
	st.hint.Size = P(1, 0, 0, narrow and 60 or 30)
	local hc = st.hint:FindFirstChildOfClass("UITextSizeConstraint")
	if hc then
		hc.MaxTextSize = narrow and 26 or 22
		hc.MinTextSize = narrow and 18 or 12
	end
	for _, row in pairs(st.rows) do
		row.f.Size = P(1, 0, 0, rowH)
		local info = row.face.body:FindFirstChild("Info")
		if narrow then
			-- two lines: the text across the row, the button under it on the right
			info.Position = O(124, 6)
			info.Size = P(1, -136, 0, 104)
			row.btn.f.AnchorPoint = Vector2.new(1, 1)
			row.btn.f.Position = P(1, -12, 1, -10)
			row.btn.f.Size = O(230, btnH)
			row.pic.Parent.Position = O(12, 12)
		else
			info.Position = O(124, 8)
			info.Size = P(1, -124 - 238, 1, -16)
			row.btn.f.AnchorPoint = Vector2.new(1, 0.5)
			row.btn.f.Position = P(1, -14, 0.5, 0)
			row.btn.f.Size = O(214, btnH)
		end
	end
end

-- the snapshot's (or the latest Result's) records, guarded
local function currentRecords()
	local r = st.records
	if type(r) ~= "table" and type(st.snap) == "table" and type(st.snap.records) == "table" then
		r = st.snap.records
	end
	return type(r) == "table" and r or {}
end

refreshPanel = function()
	if not st.built then
		return
	end
	local recs = currentRecords()
	local fav = st.favourite
	local pend = st.pendingFav
	for _, key in ipairs(PANEL_KEYS) do
		local row = st.rows[key]
		local kind = kindOf(key)
		local has, name, value, tier, sid = false, nil, nil, nil, nil
		if key == "biomes" then
			local set, n = biomeSet(recs.biomes)
			has = n > 0
			local total = #zones()
			name = has and (tostring(n) .. " of " .. tostring(total) .. " biomes") or "No biome complete yet"
			local latest = nil
			for i = total, 1, -1 do
				if set[i] then
					latest = zones()[i]
					break
				end
			end
			value = has and ("Latest: " .. esc(latest and latest.name or "?")) or "Catch every animal of one biome"
			for i, c in ipairs(row.cells or {}) do
				c.BackgroundColor3 = set[i] and H("7dff5a") or H("2a2f55")
			end
			row.hint = "Catch every animal of a biome first"
		else
			local e = entry(recs, key)
			has = e ~= nil
			if e then
				sid, tier = e.speciesId, e.tier or e.tierName
				name = tinted(esc(speciesName(e.speciesId)), tier)
				if key == "largest" then
					value = lengthText(e.length) or "?"
				elseif key == "richest" then
					value = e.rate and ('<font color="#86ff5a">+' .. esc(money(e.rate)) .. "/s</font>") or "?"
				elseif key == "deepest" then
					local m = num(e.meters)
					value = m and (commas(m) .. " m deep") or "?"
				elseif key == "firstSecret" then
					local at = num(e.at)
					local ok, d = false, nil
					if at and at > 1e9 then
						ok, d = pcall(os.date, "%d %b %Y", math.floor(at))
					end
					value = (ok and d) and ("Caught " .. tostring(d)) or "Your first Secret"
				end
			else
				name = '<font color="#aab3d6">Not yet</font>'
				value = ({
					largest = "Catch any animal",
					richest = "Catch any animal",
					deepest = "Catch any animal",
					firstSecret = "Catch a Secret rarity animal",
				})[key] or ""
			end
			row.hint = "Not caught yet"
		end
		row.has = has
		setT(row.name, name or "")
		setT(row.value, value or "")
		portrait(row.pic, sid)
		if not sid then
			row.pic.Image = ""
			local fb = row.pic:FindFirstChild("FB")
			if fb then
				fb.Visible = true
			end
		end
		row.tileGrad.Color = cseq(has and kind.bg or BG.grey)
		-- the button: the one on the plot, saving, or show it
		local isFav = fav == key
		local label, bg = "SHOW ON PLOT", BG.blue
		if pend and (pend.key == key or (pend.key == nil and isFav)) then
			label, bg = "SAVING...", BG.grey
		elseif isFav then
			label, bg = "ON YOUR PLOT ✓", BG.gold
		elseif not has then
			label, bg = "LOCKED", BG.grey
		end
		setT(row.btnText, label)
		row.btn.grad.Color = cseq(bg)
		row.btnText.TextColor3 = (not has) and H("d5daf0") or WHITE
	end
	setT(st.hint, fav and ("Your plot shows: " .. tostring(kindOf(fav) and kindOf(fav).title or fav)) or "Tap SHOW ON PLOT to put one record on your plot's plaque")
end

function RecordsUI.open()
	if not st.root then
		return
	end
	if not st.built then
		buildPanel()
	end
	measure()
	st.scale.Scale = st.s
	st.root.Size = S(1 / st.s, 1 / st.s)
	layoutPanel()
	refreshPanel()
	st.open = true
	st.unseen = false
	st.modal.Visible = true
	if not reduced() then
		st.panelScale.Scale = st.panelScale.Scale * 0.9
		tween(st.panelScale, 0.25, { Scale = st.phone and 1.3 or 1 }, BACK, OUT)
	end
	play("click")
	placeButton()
end

function RecordsUI.close()
	st.open = false
	if st.modal then
		st.modal.Visible = false
	end
	placeButton()
end

function RecordsUI.isOpen()
	return st.open == true
end

function RecordsUI.setSnapshot(snap)
	if type(snap) ~= "table" then
		return
	end
	st.snap = snap
	if type(snap.records) == "table" then
		st.records = snap.records
		local f = snap.records.favourite
		st.favourite = FAV_KEYS[f] and f or nil
		if st.pendingFav and st.pendingFav.key == st.favourite then
			st.pendingFav = nil
		end
	end
	if st.open then
		pcall(refreshPanel)
	end
end

local DENIED = {
	NoRecord = "That record does not exist yet",
	TooFast = "One moment, then try again",
	UnknownKey = "Could not change the plot display",
	BadArguments = "Could not change the plot display",
}
function RecordsUI.notice(kind, data)
	data = type(data) == "table" and data or {}
	if kind == "Denied" and data.action == "favourite" then
		st.pendingFav = nil
		if st.open then
			pcall(refreshPanel)
			panelPop(DENIED[data.reason] or "Could not change the plot display")
		end
		return
	end
	if kind ~= "Favourite" then
		return
	end
	local key = data.key
	if key == nil then
		key = data.favourite
	end
	if data.ok == false or data.reason ~= nil then
		st.pendingFav = nil
		if st.open then
			pcall(refreshPanel)
			panelPop("Could not change the plot display")
		end
		return
	end
	if key ~= nil and FAV_KEYS[key] then
		st.favourite = key
	elseif data.key == nil and data.favourite == nil then
		st.favourite = nil
	end
	st.pendingFav = nil
	if st.open then
		pcall(refreshPanel)
		local k = st.favourite and kindOf(st.favourite)
		panelPop(k and ("Your plot now shows: " .. k.title) or "Plot display off")
	end
end

function RecordsUI.setContext(mode, blocked)
	st.mode = type(mode) == "string" and mode or st.mode
	st.blocked = blocked == true
	if st.open and (st.mode ~= "Idle" or st.blocked) then
		RecordsUI.close()
	end
	-- a new lift (the meter) or the pull-up bar: a celebration still on screen goes at once
	if st.celeb and (st.mode == "Charging" or st.mode == "Training") then
		RecordsUI.cancel()
	end
end

----------------------------------------------------------------------------------------
-- set up
----------------------------------------------------------------------------------------
local function buildRoot(host)
	st.root = fr(host, { Name = "Root", Size = S(1, 1), ZIndex = 1 })
	st.scale = new("UIScale", nil, st.root)
	st.btnLayer = fr(host, { Name = "Buttons", Size = S(1, 1), ZIndex = 1 })
	buildButton()
	measure()
	st.scale.Scale = st.s
	st.root.Size = S(1 / st.s, 1 / st.s)
end

local function connectLoop()
	local acc = 0
	st.conns[#st.conns + 1] = RunService.RenderStepped:Connect(function(dt)
		acc = acc + dt
		if acc < 0.1 and not (st.button and st.button.Visible) then
			return
		end
		acc = 0
		pcall(placeButton)
	end)
	st.conns[#st.conns + 1] = st.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		measure()
		if st.scale then
			st.scale.Scale = st.s
			st.root.Size = S(1 / st.s, 1 / st.s)
		end
		if st.open then
			pcall(layoutPanel)
		end
	end)
end

function RecordsUI.init(opts)
	if st.inited then
		return
	end
	st.opts = type(opts) == "table" and opts or {}
	local player = Players.LocalPlayer
	if not player then
		return -- not a client (Edit mode uses _preview)
	end
	st.inited = true
	local pg = player:FindFirstChildOfClass("PlayerGui") or player:WaitForChild("PlayerGui")
	local old = pg:FindFirstChild("OceanRecords")
	if old then
		old:Destroy()
	end
	local gui = new("ScreenGui", { Name = "OceanRecords", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 33 }, nil)
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets -- the HUD's insets: the button lines up with its cluster
	end)
	pcall(function()
		gui.ClipToDeviceSafeArea = false
	end)
	st.gui = gui
	buildRoot(gui)
	gui.Parent = pg
	connectLoop()
end

---- Edit-mode look test (never used by the game) -------------------------------------------
-- host = a Frame sized like the screen (CoreGui preview); o = { phone, touch, hudRoot, motion, opts }
function RecordsUI._preview(host, o)
	o = o or {}
	RecordsUI._destroy()
	st.preview = true
	st.force = { phone = o.phone, touch = o.touch }
	st.opts = type(o.opts) == "table" and o.opts or {}
	if st.opts.reducedMotion == nil then
		st.opts.reducedMotion = o.motion ~= true
	end
	st.gui = host
	st.hudRoot = o.hudRoot
	buildRoot(host)
	placeButton()
	return st.root
end

function RecordsUI._celebrate(result, o)
	return RecordsUI.celebrate(result, o)
end

function RecordsUI._choose(key)
	chooseFavourite(key)
end

function RecordsUI._place()
	placeButton()
end

function RecordsUI._state()
	return st
end

function RecordsUI._destroy()
	for _, c in ipairs(st.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	st.conns = {}
	clearCeleb()
	if st.root then
		st.root:Destroy()
	end
	if st.btnLayer then
		st.btnLayer:Destroy()
	end
	st.root, st.btnLayer, st.button, st.badge, st.modal, st.panel = nil, nil, nil, nil, nil, nil
	st.built, st.open, st.rows = false, false, {}
	st.hudRoot = nil
end

return RecordsUI
