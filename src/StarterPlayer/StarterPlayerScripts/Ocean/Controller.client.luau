--!nonstrict
-- LIFT THE OCEAN! / Controller (client entry). Owns input, the local attempt state and the
-- timeline; wires the presentation modules (DockShow, DiveShow) to the HUD through hooks and
-- talks to the server through Remotes. The server is authoritative for every reward.
--
-- Local modes: Idle -> Charging -> Show -> Decision -> (Show: resolving) -> Idle

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local Ocean = ReplicatedStorage:WaitForChild("Ocean")

local Config = require(Ocean:WaitForChild("Config"))
local CatchMath = require(Ocean:WaitForChild("CatchMath"))
local Remotes = require(Ocean:WaitForChild("Remotes"))
local FishFactory = require(Ocean:WaitForChild("FishFactory"))
local CubeFactory = require(Ocean:WaitForChild("CubeFactory"))

local CameraRig = require(script.Parent:WaitForChild("CameraRig"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local DockShow = require(script.Parent:WaitForChild("DockShow"))
local DiveShow = require(script.Parent:WaitForChild("DiveShow"))
local TrainShow = require(script.Parent:WaitForChild("TrainShow"))
local Ambience = require(script.Parent:WaitForChild("Ambience"))
-- (phase 18) four plots per server: the local player's own lot (Workspace.Ocean.Piers.Pier<k>,
-- player attribute "Lot", snapshot.lot). Every position of his own game goes through it.
local MyLot = require(script.Parent:WaitForChild("MyLot"))

-- optional modules: the game must keep working when one is missing or fails to load
local function optional(parent, name, timeout)
	local inst = parent:WaitForChild(name, timeout or 3)
	if not inst then
		return nil
	end
	local ok, mod = pcall(require, inst)
	if ok then
		return mod
	end
	warn("[Ocean] optional module failed: " .. name .. ": " .. tostring(mod))
	return nil
end
local EquipView = optional(script.Parent, "EquipView")
-- exact big-number cash (digit strings): formatting only on this side
local Cash = optional(Ocean, "Cash")
local cashReady = type(Cash) == "table" and type(Cash.short) == "function" and type(Cash.BigCash) == "table"
-- a number (older server) or a digit string -> a canonical digit string, or nil
local function cashString(v)
	if not cashReady then
		return nil
	end
	if type(v) == "string" and Cash.BigCash.valid(v) then
		return v
	elseif type(v) == "number" then
		local s = Cash.fromLegacy(v)
		return s
	end
	return nil
end
-- "$8Qa" for the screen
local function money(v)
	local s = cashString(v)
	if s then
		return Cash.short(s)
	end
	return "$" .. tostring(v or 0)
end
-- is cash a < cash b? (never compares digit strings as text)
local function cashLess(a, b)
	local x, y = cashString(a), cashString(b)
	if x and y then
		return Cash.BigCash.compare(x, y) < 0
	end
	return (tonumber(a) or 0) < (tonumber(b) or 0)
end
-- the owner's Lucky Shop (Robux shop screen) and the mini buddies that follow players around
local LuckyShop = optional(script.Parent, "LuckyShop")
local MiniBuddy = optional(script.Parent, "MiniBuddy")
local shopReady = type(LuckyShop) == "table" and type(LuckyShop.init) == "function" and type(LuckyShop.open) == "function"
-- the Bait Shop (phase 17: the owner's permanent-bait shop, the LocalScript StarterPlayerScripts
-- .BaitMarket; the BaitShop module is its host: it binds the kit's MarketBridge to the server's
-- Market remote, opens / closes the shop through MarketBridge.open and draws the Details view) and
-- the food cage drawn on the chain. Both are presentation: the server decides what is owned and
-- equipped, and what a lift gets from it.
local BaitShop = optional(script.Parent, "BaitShop")
local baitReady = type(BaitShop) == "table" and type(BaitShop.init) == "function" and type(BaitShop.open) == "function"
local BaitCage = optional(ReplicatedStorage, "BaitCage")
-- walk-on pads (glowing circles that open the bait shop / the gym and take a carried catch), the
-- carried water cube, and the tank screen (sell / replace). All optional: the lift works without them.
local Pads = optional(script.Parent, "Pads")
local padsReady = type(Pads) == "table" and type(Pads.start) == "function"
local CarryView = optional(script.Parent, "CarryView")
local carryReady = type(CarryView) == "table" and type(CarryView.start) == "function" and type(CarryView.cube) == "function"
local TankPanel = optional(script.Parent, "TankPanel")
local tankReady = type(TankPanel) == "table" and type(TankPanel.init) == "function" and type(TankPanel.open) == "function"
local FX = optional(ReplicatedStorage, "TidefitFX")
local AssetIds = optional(Ocean, "AssetIds")
local SoundService = game:GetService("SoundService")

-- the owner's effect sounds: hand TidefitFX the uploaded ids
if type(FX) == "table" and type(AssetIds) == "table" and type(FX.Assets) == "table" and type(FX.Assets.Sounds) == "table" then
	local ids = {}
	for cue in pairs(FX.Assets.Sounds) do
		local id = AssetIds.sounds and AssetIds.sounds["audio/" .. cue]
		local n = id and tonumber(string.match(id, "%d+"))
		if n then
			ids[cue] = n
		end
	end
	for cue, n in pairs(ids) do
		FX.Assets.Sounds[cue] = n
	end
end

-- LIVING DEPTHS: the owner's underwater view (ReplicatedStorage.OceanDive + OceanStages) draws
-- the dive in its own viewport, above the world and below the HUD. DiveShow keeps the timeline,
-- the hooks and the cube; its own 3D depth stages are switched off while the kit view is used.
local OceanDive = optional(ReplicatedStorage, "OceanDive")
local kitReady = type(OceanDive) == "table" and type(OceanDive.Play) == "function" and type(OceanDive.ZoneAt) == "function"
if kitReady then
	DiveShow.useKitStages = false
end
local diveCancel = nil
local visitedZones = {}

-- OCEAN REVEAL (phase 13; phase 15: the owner's Biome-Reveal kit): the catch reveal
-- (ReplicatedStorage.OceanReveal: Motion, Stage, Effects, Landing, Directory, OddsCaption, Biome,
-- Habitat, Art). The shot plays in the biome of the server-confirmed landing: the kit's own twelve
-- native sets (Habitat1..12), chosen by Reveal.Biome.fromReceipt from the Result's stage and catch
-- metres, never from the HUD meter, Strength, a record depth, the rarity or the bait. It replaces the old cage
-- scene, the First Bite shot and the HUD's odds / letters reveal for EVERY confirmed slam catch:
-- common fish, repeats, baited and plain slams, AUTO lifts and 100x slams. It is a presentation
-- only: the catch is decided, rolled and saved by the server before it plays, and nothing in here
-- rolls, grants, charges or retries anything. One Landing coordinator serializes the shots: a lift
-- begins it, the server's Result confirms it, the natural end of the descent lands it. If the shot
-- cannot play (kit missing, setup error, no result in time) the ordinary result card shows instead.
local OceanReveal = optional(ReplicatedStorage, "OceanReveal", 5)
local revealReady = type(OceanReveal) == "table" and type(OceanReveal.Play) == "function" and type(OceanReveal.Preload) == "function" and type(OceanReveal.Landing) == "table"
local REVEAL_SOUND = 129978117833632 -- the kit's OceanRise.wav, uploaded to the owner's account
local REVEAL_FACING = -90 -- FishFactory models point their nose along -Z (the kit's own art: 180)
-- Phase 20 (decision 3): the shot shows the creature at its NATURAL size (ReplicatedStorage.Ocean.
-- CreatureSizing: species span x the saved size's visual factor x a mild rarity factor) and frames the
-- camera on its real bounds; the receipt forwards the copy's saved `size` and the kit reads the rarity
-- from `tier`. The phase 16 / 19 `Scale` option below is no longer passed (revealScaleOf is kept only
-- for reference).
-- Phase 16 (the owner: "the rare and cool fish bigger"): how much of the shot's fish volume a catch
-- fills, by rarity (Common .. Secret) and by its rolled size. Phase 19: the game's ONE rarity-to-size
-- curve (FishFactory.curve: rarity x1 .. x2.6, size x1 .. x1.42) mapped linearly onto 0.45 (Common
-- Standard) .. 1.0 (Secret Colossal) of the stage: FishFactory.revealScale. (The fallback below is
-- the same formula, for a FishFactory without it.)
local REVEAL_RARITY = { 1.00, 1.18, 1.40, 1.68, 2.05, 2.60 }
local REVEAL_SIZE = { Standard = 1, Large = 1.12, Giant = 1.26, Colossal = 1.42 }
local function revealScaleOf(tier, size)
	if type(FishFactory.revealScale) == "function" then
		local ok, v = pcall(FishFactory.revealScale, tier, size)
		if ok and type(v) == "number" and v == v then
			return v
		end
	end
	local t = math.clamp(math.floor((tonumber(tier) or 1) + 0.5), 1, 6)
	local p = REVEAL_RARITY[t] * (REVEAL_SIZE[size] or 1)
	local top = REVEAL_RARITY[6] * REVEAL_SIZE.Colossal
	return 0.45 + 0.55 * (p - 1) / (top - 1)
end
-- the odds line counts up to its real value while the kit shakes it (seconds on the shot's clock)
local REVEAL_COUNT_FROM, REVEAL_COUNT_TIME = 6.75, 1.55
local revealBridge = nil -- OceanReveal.Landing: one per client, made below
local revealRuns = {} -- [slam id] = the run table of that lift (see runShow)
local revealLive = nil -- the run whose shot may be playing (aborted by cancelAll)
local revealSession = tostring(math.floor(os.clock() * 1000) % 100000)
-- (phase 21, decision 4) the REEL-UP minigame between the shot and the dock breach (StarterPlayerScripts.
-- Ocean.ReelUp). Presentation only; skipped for AUTO lifts, the tutorial gift and a shot that did not play.
local ReelUp = optional(script.Parent, "ReelUp", 2)
local reelReady = type(ReelUp) == "table" and type(ReelUp.run) == "function" and type(ReelUp.cancel) == "function"
-- (phase 22) PERSONAL RECORDS (StarterPlayerScripts.Ocean.RecordsUI): the NEW RECORD celebration when
-- Result.newRecords says so (it never holds the flow) and the Records button / panel. Presentation only.
local RecordsUI = optional(script.Parent, "RecordsUI", 2)
local recordsReady = type(RecordsUI) == "table" and type(RecordsUI.init) == "function" and type(RecordsUI.celebrate) == "function"
if revealReady then
	task.spawn(function()
		local ok, err = pcall(OceanReveal.Preload, { SoundId = REVEAL_SOUND, Volume = 0.55 })
		if not ok then
			revealReady = false
			warn("[Ocean] the catch reveal could not preload; catches show the plain result: " .. tostring(err))
		end
	end)
end

local function commas(n)
	local s = string.format("%.0f", tonumber(n) or 0)
	local out = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	return (string.gsub(out, "^,", ""))
end

local function stopUnderwater()
	local cancel = diveCancel
	diveCancel = nil
	if cancel then
		pcall(cancel)
	end
end

local function fxSound(cue, volume)
	if type(FX) == "table" and type(FX.Sound) == "function" then
		pcall(FX.Sound, cue, SoundService, volume)
	end
end

local T = Config.tuning
local L = Config.layout
-- The slam meter BOUNCES: the marker climbs to the top (the green zone is the end of the bar),
-- comes back down, and so on, until a click stops it. An older Config without the new fields
-- behaves like the old one-way meter.
local METER_MS = T.meter.sweepMs or T.meter.durationMs or 1200
local METER_MAX_MS = T.meter.maxMs or T.meter.durationMs or METER_MS
local STOP_GUARD = 0.18 -- seconds after the start during which a click cannot stop the meter
local function meterAt(ms)
	if type(CatchMath.meterAt) == "function" then
		return CatchMath.meterAt(ms)
	end
	return math.clamp(ms / METER_MS, 0, 1)
end

local WHITE = Color3.fromRGB(255, 255, 255)
local AQUA = Color3.fromRGB(190, 245, 255)
local GOLD = Color3.fromRGB(255, 214, 92)

----------------------------------------------------------------------------------------
-- state
----------------------------------------------------------------------------------------
local S = {
	mode = "Idle",
	seq = 0,
	trainSeq = 0,
	snapshot = nil,
	results = {}, -- seq -> result
	holdSource = nil,
	holdInput = nil,
	chargeStart = 0,
	runId = 0,
	cube = nil,
	activeResult = nil,
	wantQuick = false,
	training = false,
	auto = false, -- AUTO lift is on
	trainSource = nil,
	lastTrainSent = 0,
	firstAttemptDone = false,
	studio = false,
	recovering = false,
	lastSyncAt = 0,
	lastDecision = nil,
}

local remote = {}
for _, name in ipairs(Remotes.names) do
	remote[name] = Remotes.get(name)
end

local function fire(name, ...)
	local ev = remote[name]
	if ev then
		ev:FireServer(...)
	end
end

local IS_STUDIO = RunService:IsStudio()
local bootClock = os.clock()

-- Studio-only trace of the lift timeline (shows up in the Output window and the Studio log)
local function trace(...)
	if IS_STUDIO then
		print(string.format("[Ocean %.2f]", os.clock() - bootClock), ...)
	end
end

local function safe(label, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn("[Ocean] " .. label .. ": " .. tostring(err))
	end
	return ok
end

-- Lucky Shop calls: every one is optional and can never break the lift
local function shopCall(name, ...)
	if shopReady and type(LuckyShop[name]) == "function" then
		return safe("shop." .. name, LuckyShop[name], ...)
	end
	return false
end
local function baitCall(name, ...)
	if baitReady and type(BaitShop[name]) == "function" then
		return safe("bait." .. name, BaitShop[name], ...)
	end
	return false
end
local function baitOpen()
	if baitReady and type(BaitShop.isOpen) == "function" then
		local ok, open = pcall(BaitShop.isOpen)
		return ok and open == true
	end
	return false
end
local function tankCall(name, ...)
	if tankReady and type(TankPanel[name]) == "function" then
		return safe("tank." .. name, TankPanel[name], ...)
	end
	return false
end
local function tankOpen()
	if tankReady and type(TankPanel.isOpen) == "function" then
		local ok, open = pcall(TankPanel.isOpen)
		return ok and open == true
	end
	return false
end
local function recordsCall(name, ...)
	if recordsReady and type(RecordsUI[name]) == "function" then
		return safe("records." .. name, RecordsUI[name], ...)
	end
	return false
end
local function recordsOpen()
	if recordsReady and type(RecordsUI.isOpen) == "function" then
		local ok, open = pcall(RecordsUI.isOpen)
		return ok and open == true
	end
	return false
end
local function padCall(name, ...)
	if padsReady and type(Pads[name]) == "function" then
		local ok, value = pcall(Pads[name], ...)
		if ok then
			return value
		end
		warn("[Ocean] pads." .. name .. ": " .. tostring(value))
	end
	return nil
end
-- a HUD function that may not exist on an older HUD
local function hudCall(name, ...)
	if type(HUD[name]) == "function" then
		return safe("hud." .. name, HUD[name], ...)
	end
	return false
end
-- the bait on the chain right now (nil = bare chain): the equipped bait of the snapshot
-- (snapshot.bait.equipped). A bait is permanent: it stays on the chain on every route (a manual
-- slam, an AUTO lift, a 100x slam); what it adds to the luck is the server's business.
local function equippedFood(snap)
	local bait = snap and snap.bait
	local id = type(bait) == "table" and bait.equipped or nil
	if type(id) ~= "string" then
		local shop = snap and snap.baitShop -- (the snapshot's shop row carries the same id)
		id = type(shop) == "table" and shop.equipped or nil
	end
	return type(id) == "string" and id or nil
end
-- the bait drawn for a lift: the server's word once its Result is in (Result.lureId: the bait on the
-- chain for this lift on every route, nil = a bare chain), the equipped bait before
local function liftFood(result, snap)
	if type(result) == "table" then
		local id = result.lureId
		if type(id) ~= "string" then
			id = result.baitId -- (a bait whose bonus was applied was on the chain)
		end
		return type(id) == "string" and id or nil
	end
	return equippedFood(snap)
end
-- the cage's picture row for a food id (nil when there is none)
local function foodRow(id)
	if type(id) ~= "string" or type(BaitCage) ~= "table" or type(BaitCage.row) ~= "function" then
		return nil
	end
	local ok, row = pcall(BaitCage.row, id)
	return ok and type(row) == "table" and row or nil
end
local shopSeenOpenAt = 0
local function shopOpen()
	if S.tideModal or baitOpen() or tankOpen() then
		shopSeenOpenAt = os.clock() -- the B that closes the Bait Shop must not open the Lucky Shop
		return true
	end
	if shopReady and type(LuckyShop.isOpen) == "function" then
		local ok, open = pcall(LuckyShop.isOpen)
		if ok and open == true then
			shopSeenOpenAt = os.clock()
			return true
		end
	end
	return false
end

----------------------------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------------------------
local function character()
	return player.Character
end

local function rootPart()
	local char = character()
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function isAlive()
	local char = character()
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0 and rootPart() ~= nil
end

local function flatDistance(a, b)
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- a lot-1 point of Config.layout -> the world, on the local player's own lot (phase 18)
local function pierPoint(v)
	return MyLot.point(L.origin:PointToWorldSpace(v))
end

local function nearStation()
	local root = rootPart()
	return root ~= nil and flatDistance(root.Position, pierPoint(L.feetMarker)) <= L.stationRadius
end

local function nearBench()
	local root = rootPart()
	return root ~= nil and flatDistance(root.Position, pierPoint(L.training)) <= L.trainRadius
end

local function typing()
	return UserInputService:GetFocusedTextBox() ~= nil
end

local function requestSync()
	local now = os.clock()
	if now - S.lastSyncAt > 0.5 then
		S.lastSyncAt = now
		fire("Sync")
	end
end

local DENY_TEXT = {
	TooFar = "Step up to the bar",
	NotAlive = nil,
	Busy = nil,
	PendingCatch = "Choose what to do with your catch first",
	SlotFull = "That tank slot is taken",
	SlotPinned = "That creature is pinned",
	TooSoon = nil,
	NotEnoughCoins = "Not enough cash yet",
	MaxTier = "You already own the best one",
	NotNext = "Buy the earlier ones first",
	ZoneLocked = "Get stronger to reach that zone",
	NoCharges = "No 100x Luck Slams left",
	Free = nil,
	Gone = nil,
	NeedStrength = nil,
	NeedCatch = nil,
	NeedDepth = "Land a deeper slam first",
	Locked = "Land a deeper slam to unlock that food",
	SlotEmpty = "That tank slot is empty",
	SlotChanged = "That fish is not there any more",
	WalletFull = "Your wallet cannot hold more cash",
	Unavailable = "That is not available right now",
	SaveFailed = "Could not save, so nothing was spent. Try again",
	NotConfigured = "That is not on sale yet",
	NeedPass = "That needs the Auto Lift pass",
	Owned = "You already own that",
}

local function sendDecision(catchId, choice, slotIndex)
	S.lastDecision = { catchId = catchId, choice = choice, slotIndex = slotIndex, tries = 0 }
	fire("Decision", catchId, choice, slotIndex)
end

local function hideShowWidgets()
	safe("hud.diveEnd", HUD.diveEnd)
	safe("hud.oddsEnd", HUD.oddsEnd)
	safe("hud.hideCard", HUD.hideCard)
	safe("hud.decisionHide", HUD.decisionHide)
end

local function setIdle()
	S.mode = "Idle"
	S.holdSource = nil
	S.holdInput = nil
	S.activeResult = nil
	S.recovering = false
	safe("hud.setMode", HUD.setMode, "Idle")
end

-- CARRY: the player walks the catch to the aquarium himself. Presentation only: the catch stays
-- pending on the server until a decision (or the server's carry deadline) settles it.
local function carryCleanup(how)
	S.carry = nil
	if carryReady and type(CarryView.active) == "function" then
		local ok, on = pcall(CarryView.active)
		if ok and on then
			safe("carry.stop", CarryView.stop, how)
		end
	end
	padCall("setShown", "tank", false)
	hudCall("setCarrying", nil)
end

-- THE "1 IN N" POP (phase 19; the owner: "i want that number to shake rapidly and almost pop at the
-- screen but not too big! i want the numbers to be bigger"). Presentation only: the TEXT is always
-- the count-up's value and, at the end, the server's own odds line (never another number). The kit's
-- overlay draws its TextLabel "Odds" every frame it plays (Effects.frame, bound at RenderPriority
-- Camera+1: position, rotation, box size). oddsFrame runs right after it (RenderPriority Last) and
-- only ADDS to what the kit wrote in that frame:
--   * size: about 1.5x today's line, the digits never taller than 9% of the screen height (the line
--     at most 12.5%: GothamBlack digits are ~0.72 of the line) and never wider than 80% of the
--     screen (long numbers shrink to fit). It grows UPWARD: the lower edge of the text stays where
--     the kit's own line ends, so it never comes down over the creature (top kept on the screen).
--     (TextScaled stops at 100 px: while the shot runs the label gets TextScaled off with the size
--     the kit's box would give, and the UIScale "CountPulse" does the rest.)
--   * while it counts: a few pixels of random jitter every frame (30+ Hz) and up to about 3 degrees
--     of rotation, growing as the number climbs; the luck ticks and their little pump stay (the
--     line sits 8% under its final size meanwhile, so a pump never passes the cap).
--   * when it lands on the server's text: a pop toward the viewer (x1.30 for a Common .. x1.40 for a
--     Secret, back to rest within 0.35 s, never wider than 96% of the screen) with a bright stroke
--     flash; then it stands still and readable.
--   * reduced motion: no jitter, no rotation, no pump; a gentle x1.08 swell and a fade-in at the end.
--   oddsRestore puts back everything the label had (TextScaled, TextSize, position, rotation,
--   transparency, stroke; the UIScale at 1) when the shot ends, is skipped or is cancelled.
local ODDS_KIT_H = 0.089 -- the kit's odds box is 8.9% of the screen high (Effects: word(root, "Odds", .5, .107, .50, .089, ...))
local ODDS_LINE_MAX = 0.125 -- line height cap, share of the screen height (the digits ~9%)
local ODDS_GROW = 1.5 -- x today's line at rest
local ODDS_WIDTH_MAX = 0.80 -- share of the screen width, at rest
local ODDS_PEAK_WIDTH = 0.96 -- ... and at the top of the pop
local ODDS_TOP_GAP = 0.012 -- the text never comes closer to the top of the screen (share of the height)
local ODDS_POP_TIME = 0.35 -- seconds from the landing back to rest
local ODDS_FLASH_TIME = 0.3
local ODDS_FLASH = Color3.fromRGB(255, 246, 176)
local ODDS_STEP = "OceanOddsPop"
local oddsRng = Random.new()
local oddsWidths, oddsWidthCount = {}, 0

-- width of `text` at font size 100 (px), cached
local function oddsWidth100(text, font)
	local key = tostring(font) .. "|" .. tostring(text)
	local w = oddsWidths[key]
	if w then
		return w
	end
	local ok, v = pcall(function()
		return game:GetService("TextService"):GetTextSize(tostring(text), 100, font, Vector2.new(100000, 100000))
	end)
	w = (ok and typeof(v) == "Vector2" and v.X > 1) and v.X or math.max(1, #tostring(text)) * 62
	if oddsWidthCount > 600 then
		oddsWidths, oddsWidthCount = {}, 0
	end
	oddsWidths[key] = w
	oddsWidthCount += 1
	return w
end

-- the font size TextScaled gives `text` (width w100 at size 100) in a boxW x boxH box (px)
local function oddsFit(w100, boxW, boxH)
	return math.max(1, math.min(100, math.floor(boxH), math.floor(boxW * 100 / w100)))
end

-- our line height at rest for this text on a W x H screen, and today's (the kit's box at rest)
local function oddsLine(w100, W, H, restW, restH)
	local today = math.min(100, restH, restW * 100 / w100)
	return math.min(today * ODDS_GROW, H * ODDS_LINE_MAX, W * ODDS_WIDTH_MAX * 100 / w100), today
end

-- c = the count's state (revealCount); t = the shot's clock; W x H = the viewport (px)
local function oddsFrame(c, t, W, H)
	local label = c.label
	-- what the kit wrote this frame (anything that is not what we wrote last is the kit's)
	local pos, rot = label.Position, label.Rotation
	if c.wrotePos == nil or pos ~= c.wrotePos then
		c.kitPos = pos
	end
	if c.wroteRot == nil or rot ~= c.wroteRot then
		c.kitRot = rot
	end
	local stroke = c.stroke
	if stroke and (c.wroteThick == nil or stroke.Thickness ~= c.wroteThick) then
		c.baseThick = stroke.Thickness
	end
	local size = label.Size
	local boxW = size.X.Scale * W + size.X.Offset
	local boxH = size.Y.Scale * H + size.Y.Offset
	if not label.Visible or boxW < 1 or boxH < 1 or W < 1 or H < 1 then
		return
	end
	local kitS = boxH / (ODDS_KIT_H * H) -- the kit's own scale of the line (0 .. ~1.3)
	local w100 = oddsWidth100(label.Text, label.Font)
	local line = oddsLine(w100, W, H, boxW / kitS, ODDS_KIT_H * H)
	local fit = oddsFit(w100, boxW, boxH)
	local env, dx, dy, turn, flash, fade = 1, 0, 0, 0, 0, 0
	if c.landT then
		local tau = math.max(0, t - c.landT)
		if c.reduced then
			if tau < ODDS_POP_TIME then
				env = 1 + 0.08 * math.sin(math.pi * tau / ODDS_POP_TIME)
			end
			fade = math.clamp(1 - tau / ODDS_FLASH_TIME, 0, 1)
		else
			-- the pop: never wider than 96% of the screen at its top
			local amp = math.min(c.amp, math.max(1, W * ODDS_PEAK_WIDTH * 100 / w100 / line))
			if tau < 0.07 then
				env = 1 + (amp - 1) * math.sin(0.5 * math.pi * tau / 0.07)
			elseif tau < ODDS_POP_TIME then
				local u = (tau - 0.07) / (ODDS_POP_TIME - 0.07)
				env = 1 + (amp - 1) * (1 - u) ^ 2 * math.cos(1.5 * math.pi * u)
			end
			flash = math.clamp(1 - tau / ODDS_FLASH_TIME, 0, 1) ^ 2
		end
	else
		-- while it counts the line sits 8% under its final size, so a tick's pump (x1.09) stays
		-- inside the size cap; the landing's pop then grows it to the full size
		env = (c.pump or 1) * 0.92
		local f = c.f or 0
		if not c.reduced and f > 0 then
			-- the shake: new random offsets every frame, stronger as the number climbs
			local k = math.clamp(math.min(W / 1280, H / 720), 0.6, 2)
			local s = f ^ 1.5
			local a = k * (1 + 5 * s)
			dx = (oddsRng:NextNumber() * 2 - 1) * a
			dy = (oddsRng:NextNumber() * 2 - 1) * a
			turn = (oddsRng:NextNumber() * 2 - 1) * (0.6 + 2.4 * s)
		end
	end
	local shown = math.min(kitS, 1) * line * env -- the line height on the screen (px)
	label.TextScaled = false
	label.TextSize = fit
	c.pulse.Scale = shown / fit
	-- grow upward: the lower edge of the text stays where the kit's own line ends; the top stays on screen
	local cy = c.kitPos.Y.Scale * H + c.kitPos.Y.Offset
	local lift = math.max((fit - shown) * 0.5 + dy, H * ODDS_TOP_GAP + shown * 0.5 - cy)
	-- (offsets go into the Scale part: UDim offsets are whole pixels, the Lens is the whole screen)
	local newPos = UDim2.new(c.kitPos.X.Scale + dx / W, c.kitPos.X.Offset, c.kitPos.Y.Scale + lift / H, c.kitPos.Y.Offset)
	label.Position = newPos
	c.wrotePos = label.Position
	label.Rotation = c.kitRot + turn
	c.wroteRot = label.Rotation
	label.TextTransparency = c.saved.textT + (1 - c.saved.textT) * 0.5 * fade
	if stroke then
		stroke.Color = c.saved.strokeColor:Lerp(ODDS_FLASH, flash)
		stroke.Thickness = (c.baseThick or c.saved.strokeThick) * (1 + 1.1 * flash)
		c.wroteThick = stroke.Thickness
		stroke.Transparency = c.saved.strokeT + (1 - c.saved.strokeT) * 0.5 * fade
	end
	c.lastLine, c.lastWidth = shown, shown * w100 / 100
end

-- the label exactly as it was before the count (only its text stays the server's odds line)
local function oddsRestore(c)
	if type(c) ~= "table" then
		return
	end
	if c.bound then
		c.bound = false
		pcall(function()
			game:GetService("RunService"):UnbindFromRenderStep(ODDS_STEP)
		end)
	end
	local label, saved = c.label, c.saved
	pcall(function()
		c.pulse.Scale = 1
	end)
	if not (label and saved) then
		return
	end
	pcall(function()
		label.TextScaled = saved.scaled
		label.TextSize = saved.size
		label.TextTransparency = saved.textT
		if c.kitPos and label.Position == c.wrotePos then
			label.Position = c.kitPos
		end
		if c.kitRot and label.Rotation == c.wroteRot then
			label.Rotation = c.kitRot
		end
		local stroke = c.stroke
		if stroke then
			stroke.Color = saved.strokeColor
			stroke.Transparency = saved.strokeT
			if c.wroteThick == nil or stroke.Thickness == c.wroteThick then
				stroke.Thickness = c.baseThick or saved.strokeThick
			end
		end
	end)
end

-- the count's state for `label` (UIScale `pulse` already on it); `tier` 1..6, `reduced` = no motion
local function oddsBegin(label, pulse, tier, reduced)
	local stroke = label:FindFirstChildOfClass("UIStroke")
	local c = {
		label = label,
		pulse = pulse,
		stroke = stroke,
		reduced = reduced == true,
		amp = 1.3 + 0.1 * math.clamp(((tonumber(tier) or 1) - 1) / 5, 0, 1),
		pump = 1,
		f = 0,
		saved = {
			-- (TextScaled is the kit's own setting: a label left without it is put back with it)
			scaled = true,
			size = label.TextSize,
			textT = label.TextTransparency,
			strokeColor = stroke and stroke.Color or Color3.new(0, 0, 0),
			strokeThick = stroke and stroke.Thickness or 0,
			strokeT = stroke and stroke.Transparency or 0,
		},
	}
	return c
end

-- THE CATCH REVEAL: helpers. A run = { id, seq, done, reason, played, handle, model, landed, sfxWas }.
local function revealEnd(run, reason)
	if type(run) ~= "table" or run.done then
		return
	end
	run.done = true
	run.reason = reason
	revealRuns[run.id] = nil
	if revealLive == run then
		revealLive = nil
	end
	safe("camera.pause", CameraRig.pause, false) -- the rig owns the camera again
	local count = run.count
	if type(count) == "table" then
		run.count = false
		oddsRestore(count) -- (phase 19) the label exactly as the kit had it: UIScale 1, no offset, no turn
	end
	if run.sfxWas ~= nil then
		Sfx.enabled = run.sfxWas
		run.sfxWas = nil
	end
	local model = run.model
	run.model = nil
	if model then
		pcall(function()
			model:Destroy()
		end)
	end
	trace("reveal", run.id, reason)
end

-- the `play` of the Landing coordinator: called once per lift, when it is confirmed AND landed
local function revealPlay(opts)
	local run = revealRuns[opts.SlamId]
	safe("camera.pause", CameraRig.pause, true) -- exactly one camera writer during the shot
	-- the dive stage goes FIRST (hidden behind the depth view): its underwater Lighting is put back
	-- before the shot saves the Lighting it finds, so the shot restores the map's own look afterwards
	safe("dive.exit", DiveShow.exit)
	local handle = OceanReveal.Play(opts) -- draws its first frame at once
	-- the shot owns the screen now: the depth view and the dive meter go
	stopUnderwater()
	safe("hud.diveEnd", HUD.diveEnd)
	if run and not run.done then
		run.handle = handle
		run.played = true
		run.sfxWas = Sfx.enabled
		Sfx.enabled = false -- the shot has its own soundtrack
	end
	return handle
end

if revealReady then
	local okBridge, bridge = pcall(OceanReveal.Landing.new, revealPlay, function(id, options, reason)
		-- "timeout" (no result 2 s after landing) or "error": the ordinary result card follows
		pcall(OceanReveal.Discard, options and options.Uid)
		revealEnd(revealRuns[id], reason)
	end, 2)
	if okBridge then
		revealBridge = bridge
	else
		revealReady = false
		warn("[Ocean] the catch reveal has no coordinator; catches show the plain result: " .. tostring(bridge))
	end
end

-- everything the shot shows comes from the server's confirmed Result (never a guess)
local function revealOptions(run, r)
	local kitId = type(Cash) == "table" and type(Cash.kitId) == "table" and Cash.kitId[r.speciesId] or nil
	if type(kitId) ~= "string" or type(r.name) ~= "string" then
		return nil
	end
	local model = nil
	pcall(function()
		model = FishFactory.build(r.speciesId, { size = r.size, mutation = r.mutation, tier = r.tier })
	end)
	if model and model:GetAttribute("Missing") == true then
		-- (phase 20) a new species whose model is not there yet: no stand-in creature in the shot
		-- (FishFactory has warned); the kit then finds no art for it and the plain result card shows
		model:Destroy()
		model = nil
	end
	run.model = model
	local odds = r.oddsText -- the server's odds of exactly this fish, from the weights it rolled with
	if type(odds) ~= "string" or odds == "" then
		odds = "1 in " .. commas(math.max(1, tonumber(r.oneIn) or 1))
	end
	-- the number the odds line counts up to: the server's own figure, else the one in its text
	local oddsN = tonumber(r.oddsN)
	if not oddsN then
		local digits = string.match(odds, "in%s+([%d,%.]+)")
		oddsN = digits and tonumber((string.gsub(digits, ",", ""))) or nil
	end
	run.oddsText, run.oddsN = odds, oddsN
	run.tier = tonumber(r.tier) or 1 -- (the odds pop: a rarer catch pops a little more)
	local uid = "catch-" .. revealSession .. "-" .. tostring(r.catchId) .. "-" .. tostring(r.uid)
	-- The kit's receipt: the server's own facts of this catch. `tier` is the rarity this COPY rolled
	-- (never looked up from the species), `oddsText` the odds line, `stage` the biome the creature was
	-- caught in and `catchMeters` the validated landing saved with it; the kit checks that depth,
	-- stage, biome name and species agree and refuses the shot when they do not. From the receipt the
	-- kit writes the title (the rarity; the rarity and the mutation on a mutated copy) and the "1 in" caption.
	local receipt = {
		uid = uid,
		id = kitId,
		name = r.name,
		tier = r.tierName,
		oddsText = (type(r.oddsText) == "string" and r.oddsText ~= "") and r.oddsText or nil,
		mutation = type(r.mutation) == "string" and r.mutation or nil,
		stage = r.zoneIndex,
		biomeName = r.zoneName,
		catchMeters = r.catchMeters,
		size = (type(r.size) == "string" and r.size ~= "") and r.size or nil, -- (phase 20) the saved specimen size: visual only
	}
	local okOptions, options = pcall(OceanReveal.Biome.fromReceipt, receipt, {
		SlamId = run.id,
		Income = money(r.rate) .. "/s",
		OddsText = odds, -- (only when the Result carries no odds text: the receipt's line wins)
		IsNew = r.isNew == true,
		BaitId = liftFood(r) or "plain", -- the bait on the chain for this lift (every route)
		Model = model,
		FacingYaw = REVEAL_FACING,
		LowFX = false,
		ReduceMotion = CameraRig.reducedMotion == true,
		Perspective = (function() local p = RunService:IsStudio() and tonumber(game:GetService("ReplicatedStorage").Ocean:GetAttribute("StudioPOV")) if p == 1 or p == 2 or p == 3 then return p end return nil end)(), -- (phase 21) Studio-only POV override; players always get the uniform 1..3 per catch uid
		OnFinished = function(reason)
			pcall(OceanReveal.Discard, uid)
			revealEnd(run, reason)
		end,
	})
	if not okOptions or type(options) ~= "table" then
		-- conflicting or incomplete receipt data: no cinematic (never a guessed biome); the confirmed
		-- result shows once through the ordinary card. Nothing about the award changes.
		warn(string.format("[Ocean] catch reveal skipped for %s: species %s, stage %s, landing %s m: %s", tostring(run.id), tostring(r.speciesId), tostring(r.zoneIndex), tostring(r.catchMeters), tostring(options)))
		return nil
	end
	return options
end

-- confirm the lift's Result with the coordinator (once); builds the detached cast while still diving
local function revealConfirm(run, r)
	if run.done or run.confirmed ~= nil or type(r) ~= "table" then
		return run.confirmed == true
	end
	run.confirmed = false
	local opts = revealOptions(run, r)
	if not opts then
		return false
	end
	local ok, accepted = pcall(function()
		return revealBridge:Confirmed(run.id, opts)
	end)
	if ok and accepted then
		run.confirmed = true
		if not run.landed then
			pcall(OceanReveal.Prepare, opts)
		end
		return true
	end
	return false
end

-- THE ODDS COUNT UP. The kit shows the odds line from 6.7 s and shakes it until the bite; we make
-- its number climb from 1 to the catch's REAL odds in that time (never a random figure: the end
-- value is the server's text), with the dive's luck ticks rising in pitch and a small pump per
-- tick. Called every frame of the shot with the shot's own clock; `run.count` holds the state.
local function revealCount(run, t)
	local c = run.count
	if c == false or type(t) ~= "number" then
		return
	end
	if c == nil then
		run.count = false
		local n = run.oddsN
		if type(n) ~= "number" or n ~= n or n <= 1 or type(run.oddsText) ~= "string" then
			return
		end
		local gui = Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local overlay = gui and gui:FindFirstChild("OceanRevealOverlay")
		local label = overlay and overlay:FindFirstChild("Odds", true)
		if not (label and label:IsA("TextLabel")) then
			return
		end
		local pulse = label:FindFirstChild("CountPulse")
		if not (pulse and pulse:IsA("UIScale")) then
			pulse = Instance.new("UIScale")
			pulse.Name = "CountPulse"
			pulse.Parent = label
		end
		pulse.Scale = 1
		c = oddsBegin(label, pulse, run.tier, CameraRig.reducedMotion == true)
		c.n, c.final, c.decimals, c.shown, c.tickAt = n, run.oddsText, false, nil, 0 -- (phase 25) the count is whole numbers only
		run.count = c
		label.Text = c.decimals and "1 in 1.00" or "1 in 1"
		-- (phase 19) the shake / pop, drawn right after the kit's own frame (see oddsFrame)
		pcall(function()
			RunService:UnbindFromRenderStep(ODDS_STEP)
		end)
		local okBind = pcall(function()
			RunService:BindToRenderStep(ODDS_STEP, Enum.RenderPriority.Last.Value, function()
				local handle = run.handle
				if run.count ~= c or run.done or not handle or type(handle.t) ~= "number" then
					return
				end
				if c.lastT == handle.t then
					return -- the kit drew nothing this frame
				end
				c.lastT = handle.t
				local camera = Workspace.CurrentCamera
				if camera then
					local ok, err = pcall(oddsFrame, c, handle.t, camera.ViewportSize.X, camera.ViewportSize.Y)
					if not ok and not c.warned then
						c.warned = true
						warn("[Ocean] odds pop: " .. tostring(err))
					end
				end
			end)
		end)
		c.bound = okBind
	end
	if c.done then
		return
	end
	local f = (t - REVEAL_COUNT_FROM) / REVEAL_COUNT_TIME
	if f >= 1 then
		c.done = true
		c.label.Text = c.final
		c.pump, c.f, c.landT = 1, 1, t -- the pop starts (oddsFrame)
		local was = Sfx.enabled
		Sfx.enabled = true
		Sfx.play("lock", { volume = 0.9, pitch = 1.25 })
		Sfx.enabled = was
		return
	end
	f = math.max(0, f)
	c.f = f
	local value = math.exp(math.log(c.n) * f ^ 1.35)
	local text
	if c.decimals then
		text = "1 in " .. string.format("%.2f", value)
	else
		text = "1 in " .. commas(math.floor(value + 0.5))
	end
	if text ~= c.shown then
		c.shown = text
		c.label.Text = text
		local now = os.clock()
		if f > 0 and now - c.tickAt > 0.045 then
			c.tickAt = now
			c.pump = c.reduced and 1 or 1.09
			local was = Sfx.enabled
			Sfx.enabled = true -- (the shot mutes the game's cues: this one belongs to the shot)
			Sfx.play("tick", { pitch = 1 + 1.5 * f, volume = 0.8 })
			Sfx.enabled = was
		end
	end
	c.pump = c.pump + (1 - c.pump) * 0.3
end

-- death, reset, a new lift, an error: the shot ends now and the camera goes back to the rig
local function revealAbort()
	local run = revealLive
	revealLive = nil
	if run and not run.done then
		if revealBridge then
			pcall(function()
				revealBridge:Cancel(run.id)
			end)
		end
		revealEnd(run, "cancelled")
	end
	if revealReady then
		pcall(OceanReveal.Discard)
	end
	safe("camera.pause", CameraRig.pause, false)
end

-- hard stop of everything presentational. A committed reward survives: the server keeps
-- the pending catch and we reconcile it from the next snapshot.
local function cancelAll(reason)
	if S.tide then safe("tide.cancel", S.tide.cancel, S.tide) end
	local wasCharging = S.mode == "Charging"
	trace("cancelAll", reason, "mode", S.mode)
	S.runId = S.runId + 1
	if wasCharging then
		fire("Cancel", S.seq)
		safe("hud.meterEnd", HUD.meterEnd, 0, "Tap")
	end
	S.training = false
	revealAbort()
	if reelReady then
		safe("reel.cancel", ReelUp.cancel) -- (phase 21) the reel-up's input and panel go at once
	end
	recordsCall("cancel")
	stopUnderwater()
	safe("train.cancel", TrainShow.cancel)
	safe("dock.cancel", DockShow.cancel)
	safe("dive.cancel", DiveShow.cancel)
	if S.cube then
		local cube = S.cube
		S.cube = nil
		safe("cube.destroy", function()
			cube:destroy()
		end)
	end
	safe("camera.finish", CameraRig.finish)
	carryCleanup()
	hideShowWidgets()
	setIdle()
	if reason ~= "quiet" then
		requestSync()
	end
end

----------------------------------------------------------------------------------------
-- the lift
----------------------------------------------------------------------------------------
local function waitExhibit(slotIndex, speciesId, seconds)
	local deadline = os.clock() + seconds
	while os.clock() < deadline do
		local snap = S.snapshot
		local slot = snap and snap.slots and snap.slots[slotIndex]
		if slot and slot.speciesId == speciesId then
			local pier = MyLot.pier() -- the local player's own pier
			local ex = pier and pier:FindFirstChild("Exhibits")
			if ex and ex:FindFirstChild("Exhibit" .. slotIndex) then
				return true
			end
		end
		task.wait(0.05)
	end
	return false
end

local function finishShow(myRun)
	if S.runId ~= myRun then
		return
	end
	trace("show finished")
	hideShowWidgets()
	safe("dock.finish", DockShow.finish)
	safe("camera.finish", CameraRig.finish)
	S.cube = nil
	setIdle()
end

local function resolveDecision(myRun, choice, slotIndex)
	local result = S.activeResult
	local cube = S.cube
	if not result then
		return
	end
	trace("decision", choice, slotIndex)
	S.mode = "Show"
	safe("hud.decisionHide", HUD.decisionHide)
	safe("hud.hideCard", HUD.hideCard)
	safe("hud.oddsEnd", HUD.oddsEnd)
	safe("hud.setMode", HUD.setMode, "Show")

	if choice == "Release" then
		sendDecision(result.catchId, "Release", 0)
		if cube then
			S.cube = nil
			DockShow.releaseCatch(cube)
		end
	else
		if cube then
			DockShow.dockTo(cube, slotIndex, { speciesId = result.speciesId, tier = result.tier, first = result.first })
		end
		if S.runId ~= myRun then
			return
		end
		sendDecision(result.catchId, choice, slotIndex)
		waitExhibit(slotIndex, result.speciesId, 2.5)
		if cube then
			S.cube = nil
			safe("cube.destroy", function()
				cube:destroy()
			end)
		end
		if S.runId ~= myRun then
			return
		end
		Sfx.play("coin")
		safe("hud.worldPop", HUD.worldPop, MyLot.bayCubeCenter(slotIndex, 4) + Vector3.new(0, 2.6, 0), "+" .. money(result.rate) .. "/s", GOLD)
		task.wait(result.first and 1.1 or 0.45)
	end
	if S.runId ~= myRun then
		return
	end
	finishShow(myRun)
end

local function firstEmptySlot()
	local snap = S.snapshot
	local slots = snap and snap.slots
	if type(slots) ~= "table" then
		return nil
	end
	local cap = tonumber(snap.capacity) or #slots
	for i = 1, cap do
		if not slots[i] then
			return i
		end
	end
	return nil
end

-- This hint only advertises a plausible combination. Eligibility and the quote
-- are still checked on the server at the station, including any new locks.
local function carryMatch(result)
	if not S.tide or not S.snapshot or not S.snapshot.slots or firstEmptySlot() then return false end
	local count = 0
	for _, fish in ipairs(S.snapshot.slots) do
		if fish and fish.speciesId == result.speciesId and fish.tier == result.tier
			and (fish.evolution or 0) == 0 and not fish.pinned and not fish.featured then
			count += 1
		end
	end
	return count >= 2
end

local function carryStrip(result, seconds)
	return {
		name = result.name,
		tierName = result.tierName,
		tier = result.tier,
		rate = result.rate,
		seconds = seconds,
	}
end

-- CARRY pressed at the reveal (resume: a carried catch found pending with no show running)
local function beginCarry(resume)
	local result = S.activeResult
	if not result or not carryReady then
		return false
	end
	if not resume and S.mode ~= "Decision" then
		return false
	end
	trace("carry begin", result.name, resume and "(resumed)" or "")
	local cube = nil
	if not resume then
		sendDecision(result.catchId, "Carry")
		if type(DockShow.handOver) == "function" then
			local okHand, handed = pcall(DockShow.handOver)
			cube = okHand and handed or nil
		end
		if not cube then
			-- no hand-over: put the reveal's cube away and let CarryView build its own
			local old = S.cube
			if old then
				safe("cube.destroy", function()
					old:destroy()
				end)
			end
			safe("dock.finish", DockShow.finish)
		end
	end
	S.cube = nil
	hideShowWidgets()
	safe("camera.finish", CameraRig.finish)
	local okStart, started = pcall(CarryView.start, {
		speciesId = result.speciesId,
		tier = result.tier,
		size = result.size,
		mutation = result.mutation,
		cube = cube,
		reducedMotion = CameraRig.reducedMotion == true,
	})
	if not okStart or started == false then
		-- nothing to hold: fall back to the ordinary decision bar (the catch is still pending)
		warn("[Ocean] carry could not start: " .. tostring(started))
		S.mode = "Decision"
		S.recovering = true
		safe("hud.setMode", HUD.setMode, "Decision")
		safe("hud.decisionShow", HUD.decisionShow, result, S.snapshot)
		return false
	end
	S.runId = S.runId + 1 -- the reveal's run is over
	S.mode = "Carry"
	S.recovering = false
	S.carry = { result = result, busy = false }
	safe("hud.setMode", HUD.setMode, "Idle")
	safe("hud.setLiftEnabled", HUD.setLiftEnabled, false)
	local left = resume and tonumber(result.carryLeft) or tonumber(T.timing.carryTimeout) or 180
	hudCall("setCarrying", carryStrip(result, left))
	padCall("setShown", "tank", true)
	if not resume then
		safe("hud.toast", HUD.toast, carryMatch(result)
			and "Walk to the Fusion Lab on the plaza to merge this catch!" or "Walk it to your aquarium!")
		Sfx.play("click")
	end
	return true
end

-- pour the carried catch into a tank slot. choice "Dock" | "Replace"; nil = the server already
-- docked it there (the carry deadline), so only the pour is left to show.
local function carryDock(slotIndex, choice)
	if S.tideModal and choice then return end
	local carry = S.carry
	local result = carry and carry.result
	slotIndex = tonumber(slotIndex)
	if S.mode ~= "Carry" or not result or carry.busy or not slotIndex then
		return
	end
	carry.busy = true
	trace("carry dock", choice or "(server)", slotIndex)
	S.mode = "Show"
	local myRun = S.runId
	tankCall("close")
	hudCall("setCarrying", nil)
	padCall("setShown", "tank", false)
	safe("hud.setMode", HUD.setMode, "Show")
	task.spawn(function()
		local ok, err = xpcall(function()
			local okCube, cube = pcall(CarryView.cube)
			cube = okCube and cube or nil
			S.carry = nil
			if cube then
				S.cube = cube
				DockShow.dockTo(cube, slotIndex, { speciesId = result.speciesId, tier = result.tier, first = result.first, size = result.size, carry = true })
			end
			if S.runId ~= myRun then
				return
			end
			if choice then
				sendDecision(result.catchId, choice, slotIndex)
			end
			waitExhibit(slotIndex, result.speciesId, 2.5)
			if cube then
				S.cube = nil
				safe("cube.destroy", function()
					cube:destroy()
				end)
			end
			if S.runId ~= myRun then
				return
			end
			Sfx.play("coin")
			safe("hud.worldPop", HUD.worldPop, MyLot.bayCubeCenter(slotIndex, 4) + Vector3.new(0, 2.6, 0), "+" .. money(result.rate) .. "/s", GOLD)
			task.wait(0.45)
			finishShow(myRun)
		end, debug.traceback)
		if not ok then
			warn("[Ocean] carry dock failed, restoring: " .. tostring(err))
			if S.runId == myRun then
				cancelAll("error")
			end
		end
	end)
end

-- let the carried catch go. sent = the server already released it.
local function carryRelease(sent)
	if S.tideModal and not sent then return end
	local carry = S.carry
	local result = carry and carry.result
	if S.mode ~= "Carry" or not result or carry.busy then
		return
	end
	trace("carry release", sent and "(server)" or "")
	if not sent then
		sendDecision(result.catchId, "Release", 0)
	end
	tankCall("close")
	carryCleanup("release")
	hideShowWidgets()
	setIdle()
end

-- the carrier stepped onto the aquarium pad (or pressed Dock now)
local function carryArrive()
	if S.tideModal then return end
	local carry = S.carry
	if S.mode ~= "Carry" or not carry or carry.busy then
		return
	end
	local slot = firstEmptySlot()
	if slot then
		carryDock(slot, "Dock")
	elseif tankReady then
		tankCall("open", "replace")
	else
		safe("hud.toast", HUD.toast, "Your tank is full: release it, or sell a fish first")
	end
end

-- (phase 21) THE REEL-UP. Its camera is DockShow's reveal shot (the breach opens on exactly this frame,
-- so there is no cut when the cube bursts out); with motion on it eases in from a little higher and
-- further back as the fish rises. The rig owns the camera again here (the shot has ended).
local function reelShot()
	local Lw = MyLot.layout -- Config.layout on the local player's lot (the formula of DockShow's revealCam)
	local f, up = Lw.feetMarker, Lw.cubeUp
	local camZ = f.Z + 13
	local barZ = f.Z - 0.15
	local frac = (camZ - barZ) / math.max(1, camZ - up.Z)
	local camX = f.X + 3.0 / math.max(0.2, 1 - frac)
	local pos = Vector3.new(camX, Lw.deckTopY + 1.5, camZ)
	local look = Vector3.new(f.X + (camX - f.X) * 0.2, up.Y - 1.0, (f.Z + up.Z) * 0.5 - 0.5)
	return CFrame.lookAt(pos, look), 70
end

local function reelUp(alive, result)
	local reduced = CameraRig.reducedMotion == true
	local okShot, shot, fov = pcall(reelShot)
	local from = nil
	if okShot then
		from = reduced and shot or shot * CFrame.new(0, 1.4, 4)
		safe("camera.set", CameraRig.set, from, fov)
	end
	local water = nil
	pcall(function()
		local Lw = MyLot.layout
		water = Vector3.new(Lw.cubeUp.X, Lw.waterY + 0.1, Lw.cubeUp.Z)
	end)
	local okRun, how = pcall(ReelUp.run, {
		speciesId = result.speciesId,
		name = result.name,
		tier = result.tier,
		depth = tonumber(result.catchMeters) or tonumber(result.depth) or 0,
		reducedMotion = reduced,
		water = water,
		alive = alive,
		onProgress = (okShot and not reduced) and function(p)
			CameraRig.set(from:Lerp(shot, p), fov)
		end or nil,
	})
	if okShot and alive() then
		safe("camera.set", CameraRig.set, shot, fov)
	end
	if not okRun then
		warn("[Ocean] reel-up failed: " .. tostring(how))
		safe("reel.cancel", ReelUp.cancel)
		return "error"
	end
	return how
end

local function runShow(myRun, seq, heldMs, perfectGuess, chargeAlpha)
	local function alive()
		return S.runId == myRun
	end
	local snap = S.snapshot
	local strength = (snap and snap.strength) or T.startStrength
	local pearl = (snap and snap.pearl) or 1
	local boostedRun = S.boostedSeq == seq
	local autoRun = S.autoSeq == seq
	-- the luck this lift is rolled with, before a Perfect: the chain's own (base + food, Royal Feast),
	-- the plain base for an AUTO lift, exactly 100 for a 100x Luck Slam. Depth adds no luck.
	local luckInfo = snap and type(snap.luck) == "table" and snap.luck or nil
	local liftLuck = pearl
	if boostedRun then
		liftLuck = tonumber(luckInfo and luckInfo.boosted) or 100
	elseif autoRun then
		liftLuck = tonumber(luckInfo and luckInfo.auto) or pearl
	end
	-- the bait on the chain for this lift: the equipped one, on every route (a manual slam, an AUTO
	-- lift, a 100x slam). Only a manual slam gets its bonus (the server's rule); it is never used up.
	local food = foodRow(equippedFood(snap))
	-- the server says how deep this lift fishes (a shallower zone may be picked)
	local depth = (snap and tonumber(snap.fishDepth)) or CatchMath.depthForStrength(strength)
	local depthLuck = CatchMath.depthLuck(depth)

	local function getResult()
		return S.results[seq]
	end

	-- a tap still shows the whole lift: finish raising the bar before the slam
	if chargeAlpha < 0.85 then
		local dur = S.firstAttemptDone and 0.16 or 0.34
		local t0 = os.clock()
		while alive() do
			local a = math.min(1, (os.clock() - t0) / dur)
			DockShow.setCharge(chargeAlpha + (1 - chargeAlpha) * a)
			if a >= 1 then
				break
			end
			RunService.RenderStepped:Wait()
		end
		if not alive() then
			return
		end
	end
	S.firstAttemptDone = true

	trace("slam begin", "strength", strength, "depth", depth, "heldMs", heldMs)
	fxSound("slam_start", 0.6)
	DockShow.slam({ strength = strength, perfect = perfectGuess, quick = false, bait = food })
	trace("slam done", "result arrived:", getResult() ~= nil)
	if not alive() then
		return
	end

	local early = getResult()
	local quick = early ~= nil and early.quick == true
	local stamped = false
	local shownOddsBegin = false
	local formAt = nil

	-- the kit view: ONE callback moves the depth, the zone name and the luck together, so the
	-- number on screen always belongs to the scenery on screen
	local kitOn = false
	-- a deeper dive takes longer, so every zone on the way down gets its moment on screen
	local descendSeconds = T.timing.descend
	if kitReady then
		local okZone, zoneIndex = pcall(OceanDive.ZoneAt, math.max(0, depth))
		if okZone and type(zoneIndex) == "number" then
			descendSeconds = math.clamp(1.2 + 0.75 * zoneIndex, T.timing.descend, 10.5)
		end
	end
	-- The catch reveal for this lift (see the top of the file): begun here, confirmed by the server's
	-- Result, landed at the natural end of the descent. nil = this lift shows the plain result.
	local reveal = nil
	if revealReady and revealBridge then
		revealAbort() -- (a previous shot cannot still be playing: lifts are serialized by S.mode)
		local id = "lift-" .. revealSession .. "-" .. tostring(seq)
		local okBegin, began = pcall(function()
			return revealBridge:Begin(id)
		end)
		if okBegin and began then
			reveal = { id = id, seq = seq, done = false }
			revealRuns[id] = reveal
			revealLive = reveal
		end
	end
	local lastZoneShown = nil
	local function drawDepth(meters, _index, name, fraction)
		if _index ~= lastZoneShown then
			lastZoneShown = _index
			trace("depth zone", _index, name, meters)
		end
		local r = getResult()
		if r and reveal and reveal.confirmed == nil then
			revealConfirm(reveal, r)
		end
		local f = math.clamp(tonumber(fraction) or 0, 0, 1)
		if r and r.perfect and not boostedRun and not stamped and f >= 0.4 then -- (phase 23) a paid slam's Perfect adds no x1.5: no luck stamp
			stamped = true
			safe("hud.divePerfect", HUD.divePerfect, T.meter.perfectLuck)
		end
		-- the luck number climbs with the dive and lands on the luck this lift is rolled with (the
		-- server's own number once the result is in; the Perfect stamp bumps it), in the colour of the
		-- zone being passed. The climb is the show: the roll uses the number it lands on.
		local accent = nil
		local row = type(OceanDive.Zones) == "table" and OceanDive.Zones[_index] or nil
		if row and type(row.accent) == "string" then
			local okColor, color = pcall(Color3.fromHex, row.accent)
			if okColor then
				accent = color:Lerp(WHITE, 0.3)
			end
		end
		local goal = liftLuck
		local rolled = r and tonumber(r.luck)
		if rolled then
			goal = (r.perfect and not boostedRun) and rolled / T.meter.perfectLuck or rolled
		end
		if stamped then
			goal = goal * T.meter.perfectLuck
		end
		goal = math.max(1, goal)
		HUD.diveSet(meters, 1 + (goal - 1) * f, name, accent, true)
	end
	local function startUnderwater(lead)
		if not kitReady or not ReplicatedStorage:FindFirstChild("OceanStages") then
			return false
		end
		stopUnderwater()
		local r = getResult()
		local shotDepth = math.max(0, (r and tonumber(r.depth)) or depth)
		local okZone, zoneIndex = pcall(OceanDive.ZoneAt, shotDepth)
		local first = okZone and visitedZones[zoneIndex] ~= true
		if okZone then
			visitedZones[zoneIndex] = true
		end
		local approach = T.timing.approach[(r and r.tier) or 1] or T.timing.approach[1]
		-- the bait in the cage: what the server says is on the chain for this lift, once it has said so
		local shotFood = food
		if r then
			shotFood = foodRow(liftFood(r))
		end
		local options = {
			bait = shotFood,
			creatureId = r and r.speciesId or nil,
			-- rarer, bigger and mutated creatures get a bigger entrance
			tier = r and r.tier or nil,
			size = r and r.size or nil,
			mutation = r and r.mutation or nil,
			firstVisit = first,
			seconds = (quick and 0.5 or descendSeconds) + (lead or 0),
			hold = math.min(8, approach + T.timing.form + 0.4),
			approach = quick and 0 or approach,
			form = T.timing.form,
			keepOpen = true,
			reducedMotion = CameraRig.reducedMotion == true,
			silent = Sfx.enabled == false,
			hud = false,
			hideControls = true,
			displayOrder = 5, -- under the HUD (OceanHUD is 10), over the world
			onProgress = drawDepth,
		}
		if reveal then
			-- the reveal replaces the cage scene: no creature in the depth view (nothing may preview
			-- the answer), the normal travel time, no hold, and the natural landing lands THIS lift
			options.creatureId, options.tier, options.size, options.mutation = nil, nil, nil, nil
			options.hold, options.approach = 0, 0
			options.onLanded = function()
				reveal.landed = true
			end
		end
		local ok, cancel = pcall(OceanDive.Play, shotDepth, options)
		if ok and type(cancel) == "function" then
			diveCancel = cancel
			return true
		end
		warn("[Ocean] the depth view could not start; using the built-in dive: " .. tostring(cancel))
		return false
	end

	safe("hud.diveBegin", HUD.diveBegin)
	-- GOING UNDER: the bubble sheet rises over the splash first, and only once the screen is covered
	-- does the camera cut below the surface. The underwater view starts under the sheet as well, so
	-- when the sheet lifts the chain is already sinking through the water (no pop, no empty frame).
	local plungeWipe = quick and 0.5 or 0.7
	local wipeOwned = true
	local kitTried = false
	safe("hud.wipe", HUD.wipe, plungeWipe)
	do
		local t0 = os.clock()
		local cover = plungeWipe * (CameraRig.reducedMotion == true and 0.5 or 0.36)
		while alive() and os.clock() - t0 < cover do
			RunService.RenderStepped:Wait()
		end
	end
	if not alive() then
		return
	end
	local cube = DiveShow.run({
		depth = depth,
		descendSeconds = descendSeconds,
		depthLuck = depthLuck,
		bait = (early and foodRow(liftFood(early))) or (not early and food) or nil,
		perfect = (early and early.perfect) or perfectGuess,
		quick = quick,
		size = early and early.size or nil,
		mutation = early and early.mutation or nil,
		getResult = getResult,
		resultTimeout = 6,
		reveal = reveal ~= nil, -- the cube is handed over at the landing: the shot plays the encounter
		hooks = {
			onWipe = function(seconds)
				if wipeOwned then
					wipeOwned = false -- the plunge wipe above already covers this cut
					return
				end
				safe("hud.wipe", HUD.wipe, seconds)
			end,
			onDepth = function(depthNow, luckNow, zoneName)
				if kitOn then
					return -- the kit view's own callback drives the meter
				end
				local r = getResult()
				local mult = liftLuck
				if r and r.perfect and not boostedRun then
					if not stamped and depthNow >= depth * 0.4 then
						stamped = true
						safe("hud.divePerfect", HUD.divePerfect, T.meter.perfectLuck)
					end
					if stamped then
						mult = mult * T.meter.perfectLuck
					end
				end
				local frac = depth > 0 and math.clamp(depthNow / depth, 0, 1) or 1
				HUD.diveSet(depthNow, 1 + (math.max(1, mult) - 1) * frac, zoneName, nil, true)
			end,
			onGate = function(kind, zone)
				safe("hud.diveGate", HUD.diveGate, kind, zone and zone.name or "")
			end,
			onPhase = function(name)
				trace("dive phase", name)
				if name == "cross" and not kitTried then
					-- under the sheet: the view gets the cross time as extra descent, so both land together
					kitTried = true
					kitOn = startUnderwater(quick and 0.2 or T.timing.cross)
					trace("depth view", kitOn)
				end
				if name == "descend" and not kitTried then
					kitTried = true
					kitOn = startUnderwater()
					trace("depth view", kitOn)
				end
				if name == "form" and not formAt then
					formAt = os.clock()
				end
				if name == "approach" and not shownOddsBegin then
					shownOddsBegin = true
					local r = getResult()
					if r and kitOn then
						-- a result that landed during the descent: bind the catch to the running shot
						pcall(OceanDive.SetCatch, r.speciesId, T.timing.approach[r.tier or 1] or T.timing.approach[1], T.timing.form, { tier = r.tier, size = r.size, mutation = r.mutation })
					end
					if r then
						if r.perfect and not boostedRun and not stamped then
							stamped = true
							safe("hud.divePerfect", HUD.divePerfect, T.meter.perfectLuck)
						end
						safe("hud.diveSet", HUD.diveSet, r.depth, r.luck, Config.zoneForDepth(r.depth).name, nil, true)
					end
					task.delay(0.25, function()
						if alive() then
							safe("hud.diveEnd", HUD.diveEnd)
							safe("hud.oddsBegin", HUD.oddsBegin)
						end
					end)
				end
			end,
			onOdds = function(n, isFinal)
				local r = getResult()
				safe("hud.oddsSet", HUD.oddsSet, n, isFinal, r and r.tier or 1)
			end,
			onLetters = function(fraction)
				local r = getResult()
				if r then
					if kitOn and fraction < 1 then
						-- anonymous catch: only dashes until the creature takes the bait in the cage,
						-- then the name spells itself out during the reveal
						if formAt then
							fraction = math.clamp((os.clock() - formAt) / math.max(0.2, T.timing.form * 0.8), 0, 1)
						else
							fraction = 0
						end
					end
					HUD.lettersSet(r.name, fraction, r.tier)
				end
			end,
			onLock = function()
				safe("hud.flash", HUD.flash, AQUA, 0.22)
			end,
		},
	})
	if not alive() then
		stopUnderwater()
		return
	end
	local result = getResult()
	trace("dive done", "cube:", cube ~= nil, "result:", result ~= nil)
	if not cube or not result then
		warn("[Ocean] the dive did not complete; reconciling with the server")
		cancelAll("timeout")
		return
	end
	S.cube = cube
	S.activeResult = result
	-- Only the committed Result may invite a run. Keep this show and its original
	-- cube alive until the bonus closes. No second Begin, roll or reveal.
	local function bonusEncounter()
		if S.tide and result.baitRun and not autoRun and not boostedRun and not result.gift then
			local ok = safe("tide.encounter", S.tide.encounter, S.tide, result, alive)
			if not ok then safe("tide.cancel", S.tide.cancel, S.tide) end
		end
		return alive()
	end
	local revealShown = false
	if reveal and not reveal.done then
		-- THE CATCH REVEAL. The cube is ready and waits under the dock; the shot plays the encounter.
		-- the luck number lands on what this lift really rolled with, then the shot takes the screen
		if result.perfect and not boostedRun and not stamped then
			stamped = true
			safe("hud.divePerfect", HUD.divePerfect, T.meter.perfectLuck)
		end
		safe("hud.diveSet", HUD.diveSet, result.depth, result.luck, Config.zoneForDepth(result.depth).name, nil, true)
		-- the depth view lands with the stage; wait for its natural arrival (never long)
		local t0 = os.clock()
		while alive() and kitOn and not reveal.landed and os.clock() - t0 < 1.5 do
			RunService.RenderStepped:Wait()
		end
		if not alive() then
			stopUnderwater()
			return
		end
		reveal.landed = true
		if not bonusEncounter() then return end
		if revealConfirm(reveal, result) then
			pcall(function()
				revealBridge:Landed(reveal.id) -- confirmed + landed: the coordinator starts the shot
			end)
		else
			pcall(function()
				revealBridge:Cancel(reveal.id)
			end)
			revealEnd(reveal, "error")
		end
		-- the shot runs to its end; just before it ends the bubble sheet rises to cover the cut home
		local wiped = false
		local t1 = os.clock()
		local limit = (tonumber(OceanReveal.Duration) or 9.92) + 4
		while alive() and not reveal.done and os.clock() - t1 < limit do
			local handle = reveal.handle
			if handle then
				revealCount(reveal, handle.t)
			end
			if handle and not wiped and type(handle.t) == "number" and handle.t >= (tonumber(OceanReveal.Duration) or 9.92) - 0.15 then
				wiped = true
				safe("hud.wipe", HUD.wipe, 0.34)
			end
			RunService.RenderStepped:Wait()
		end
		if not alive() then
			return
		end
		if not reveal.done then
			pcall(function()
				revealBridge:Cancel(reveal.id)
			end)
			revealEnd(reveal, "timeout")
		end
		revealShown = reveal.played == true and (reveal.reason == "complete" or reveal.reason == "skipped")
		if not wiped then
			safe("hud.wipe", HUD.wipe, 0.3)
		end
	else
		if not bonusEncounter() then return end
		-- the wipe below covers the cut from the depth view back to the dock
		task.delay(0.14, stopUnderwater)
		safe("hud.wipe", HUD.wipe, 0.3)
	end
	if reveal and not revealShown then
		task.delay(0.14, stopUnderwater) -- (the shot did not play: the depth view goes under the wipe)
	end

	safe("hud.diveEnd", HUD.diveEnd)
	if not revealShown then
		-- keep the fish alive under the wipe until the dock takes the cube over
		local t0 = os.clock()
		while alive() and os.clock() - t0 < 0.12 do
			local dt = RunService.RenderStepped:Wait()
			pcall(function()
				cube:step(dt)
			end)
		end
	end
	if not alive() then
		return
	end
	task.spawn(function()
		-- the stage can go once the camera has cut back to the dock
		task.wait(0.2)
		safe("dive.exit", DiveShow.exit)
	end)
	-- (phase 21) THE REEL-UP: the player pulls the catch up to the surface (hold / drag; it always
	-- finishes by itself within 8 s), then it bursts out at the dock. Never for an AUTO lift (a 100x slam
	-- only when AUTO), the tutorial gift / first catch, or when the shot did not play.
	if revealShown and reelReady and not autoRun and not S.auto and result.auto ~= true and result.gift ~= true and result.first ~= true and not result.autoDock then
		local how = reelUp(alive, result)
		trace("reel-up", how)
		if not alive() then
			return
		end
	end
	-- (phase 22) a record this catch set (Result.newRecords; nothing otherwise): the celebration starts
	-- as the catch bursts out and runs beside the breach and the decision bar (it waits for nothing;
	-- an AUTO lift gets the compact one)
	if recordsReady and type(result.newRecords) == "table" then
		local okRec, secs = pcall(RecordsUI.celebrate, result, { auto = autoRun or S.auto or result.auto == true })
		trace("record celebration", okRec, secs)
	end
	DockShow.breach(cube, {
		speciesId = result.speciesId,
		tier = result.tier,
		perfect = result.perfect,
		first = result.first,
		quick = result.quick or revealShown, -- after the shot the cube simply comes home: no second fanfare
		size = result.size,
		mutation = result.mutation,
	})
	if not alive() then
		return
	end

	-- the reveal
	trace("reveal", result.name, result.tierName, result.size or "", result.mutation or "", "1 in", result.oneIn, "luck", result.luck, "perfect", result.perfect, "+" .. money(result.rate) .. "/s")
	safe("hud.oddsEnd", HUD.oddsEnd)
	safe("hud.setMode", HUD.setMode, "Decision")
	safe("hud.revealCard", HUD.revealCard, {
		name = result.name,
		tierName = result.tierName,
		tier = result.tier,
		rate = result.rate,
		isNew = result.isNew,
		perfect = result.perfect,
		oneIn = result.oneIn,
		oddsText = result.oddsText, -- the odds of this exact fish (the card shows the same line as the reveal)
		speciesId = result.speciesId,
		zoneName = result.zoneName,
		size = result.size,
		mutation = result.mutation,
		baitId = result.baitId, -- the bait whose bonus this catch got (a manual baited slam), else nil
		lureId = result.lureId, -- the bait on the chain for this lift (every route), nil = a bare chain
		auto = result.auto,
		boosted = result.boosted,
	})
	if (tonumber(result.strengthAfter) or 0) > (tonumber(result.strengthBefore) or 0) then
		safe("hud.strengthPop", HUD.strengthPop, result.strengthAfter, result.strengthAfter - result.strengthBefore)
	end
	if result.isNew and not result.quick and not revealShown then
		task.wait(T.timing.discoveryHold)
		if not alive() then
			return
		end
	end

	if result.autoDock then
		task.wait(0.55)
		if not alive() then
			return
		end
		resolveDecision(myRun, "Dock", result.autoDock)
		return
	end

	S.mode = "Decision"
	safe("hud.decisionShow", HUD.decisionShow, result, S.snapshot)
	if not S.auto and carryMatch(result) then
		safe("hud.toast", HUD.toast, "Tank full? Choose Carry to fuse this catch at the Fusion Lab!")
	end

	-- AUTO lift decides by itself: dock into a free slot, else swap out the weakest unpinned
	-- creature when the new one earns more, else release
	if S.auto then
		task.delay(1.1, function()
			if not S.auto or S.runId ~= myRun or S.mode ~= "Decision" or S.activeResult ~= result then
				return
			end
			local slots = (S.snapshot and S.snapshot.slots) or {}
			local free, weakest, weakestRate = nil, nil, nil
			for i = 1, #slots do
				local slot = slots[i]
				if not slot then
					free = free or i
				elseif not slot.pinned and (weakestRate == nil or cashLess(slot.rate, weakestRate)) then
					weakest, weakestRate = i, slot.rate
				end
			end
			local decide = HUD.callbacks and HUD.callbacks.decision
			if type(decide) ~= "function" then
				return
			end
			if free then
				decide("Dock", free)
			elseif weakest and cashLess(weakestRate, result.rate) then
				decide("Swap", weakest)
			else
				decide("Release", nil)
			end
		end)
	end
end

local function startShow(seq, heldMs, perfectGuess, chargeAlpha)
	S.runId = S.runId + 1
	local myRun = S.runId
	task.spawn(function()
		local ok, err = xpcall(function()
			runShow(myRun, seq, heldMs, perfectGuess, chargeAlpha)
		end, debug.traceback)
		if not ok then
			warn("[Ocean] presentation failed, restoring: " .. tostring(err))
			if S.runId == myRun then
				cancelAll("error")
			end
		end
	end)
end

----------------------------------------------------------------------------------------
-- hold / release
----------------------------------------------------------------------------------------
local function canBegin()
	if S.mode ~= "Idle" or typing() or not isAlive() or shopOpen() or recordsOpen() then
		return false
	end
	local snap = S.snapshot
	if not snap or snap.pending or snap.state ~= "Idle" then
		return false
	end
	return nearStation()
end

local function beginHold(source, input, boosted, auto)
	if not canBegin() then
		return false
	end
	S.seq = S.seq + 1
	S.mode = "Charging"
	S.holdSource = source
	S.holdInput = input
	S.chargeStart = os.clock()
	-- a 100x Luck Slam is asked for ONLY by its own button; the server checks the balance and spends
	-- exactly one charge when the catch is saved
	S.boostedSeq = boosted and S.seq or nil
	-- an AUTO lift says so: it rolls with the plain base luck (the bait stays on the chain, without
	-- its bonus; no Royal Feast)
	S.autoSeq = (auto and not boosted) and S.seq or nil
	if boosted then
		fire("Begin", S.seq, { boosted = true })
	elseif auto then
		fire("Begin", S.seq, { auto = true })
	else
		fire("Begin", S.seq)
	end
	trace("hold begin", source, "seq", S.seq, boosted and "100x" or "")
	CameraRig.begin()
	local ok = safe("dock.beginCharge", DockShow.beginCharge)
	if not ok then
		cancelAll("error")
		return false
	end
	safe("hud.setMode", HUD.setMode, "Charging")
	safe("hud.meterBegin", HUD.meterBegin, S.chargeStart)
	Sfx.play("charge")
	return true
end

local function release()
	if S.mode ~= "Charging" then
		return
	end
	local heldMs = math.clamp(math.floor((os.clock() - S.chargeStart) * 1000 + 0.5), 0, METER_MAX_MS)
	local perfectGuess = CatchMath.isPerfect(heldMs)
	if S.boostedSeq == S.seq then
		-- (phase 23) a paid 100x slam always stops at the top of the green zone and is a Perfect (the
		-- server grades it so: Result.perfect); it adds no luck, the roll stays exactly 100
		heldMs = METER_MS
		perfectGuess = true
	end
	local grade = "Good"
	if perfectGuess then
		grade = "Perfect"
	elseif heldMs < 180 then
		grade = "Tap"
	end
	local seq = S.seq
	fire("Release", seq, heldMs, S.wantQuick)
	S.mode = "Show"
	S.holdSource = nil
	S.holdInput = nil
	safe("hud.meterEnd", HUD.meterEnd, heldMs, grade)
	if S.boostedSeq == seq then
		-- (phase 23) the PERFECT stamp of a paid slam names its real luck (100x), not an ordinary Perfect's x1.5
		pcall(function()
			local l = S.snapshot and type(S.snapshot.luck) == "table" and tonumber(S.snapshot.luck.boosted) or 100
			local gui = player:FindFirstChildOfClass("PlayerGui"):FindFirstChild("OceanHUD")
			local sub = gui.Root.Meter.Fit:FindFirstChild("Sub")
			if sub and sub:IsA("TextLabel") then
				sub.Text = string.format("%dx LUCK", math.floor(l + 0.5))
			end
		end)
	end
	safe("hud.setMode", HUD.setMode, "Show")
	startShow(seq, heldMs, perfectGuess, meterAt(heldMs))
end

local function endHold(source)
	if S.mode == "Charging" and S.holdSource == source then
		release()
	end
end

-- A click (M1), a tap or the trigger stops the meter: that is the release. E / the LIFT button only
-- start it. AUTO lifts and 100x slams stop themselves.
local function stopMeter()
	if S.mode ~= "Charging" or S.holdSource == "auto" or S.holdSource == "boosted" then
		return false
	end
	if os.clock() - S.chargeStart < STOP_GUARD then
		return false
	end
	release()
	return true
end

-- charge updater: the bar on the rig follows the marker; nobody clicking ends the lift at the limit
RunService.RenderStepped:Connect(function()
	if S.mode ~= "Charging" then
		return
	end
	local ms = (os.clock() - S.chargeStart) * 1000
	if ms >= METER_MAX_MS then
		DockShow.setCharge(meterAt(METER_MAX_MS))
		release()
		return
	end
	DockShow.setCharge(meterAt(ms))
end)

----------------------------------------------------------------------------------------
-- training
----------------------------------------------------------------------------------------
local function canTrain()
	local snap = S.snapshot
	return not S.tideModal and S.mode == "Idle"
		and snap ~= nil
		and snap.firstDockDone == true
		and snap.state == "Idle"
		and not snap.pending
		and isAlive()
		and nearBench()
		and not typing()
end

-- AFK pull-ups. Train (button / E / gamepad X) near the rig hops the avatar onto the bar and it
-- keeps doing reps by itself. Train again, any movement key, or jumping lets go.
local function trainGain()
	local snap = S.snapshot
	return (snap and snap.rig and snap.rig.gain) or T.training.gain
end

local function leaveTraining()
	S.training = false
	safe("hud.setAutoTrain", HUD.setAutoTrain, false)
	S.trainSource = nil
	if S.mode == "Training" then
		safe("camera.finish", CameraRig.finish)
		setIdle()
	end
end

local function stopTrain()
	if not S.training then
		return
	end
	S.training = false
	safe("hud.setAutoTrain", HUD.setAutoTrain, false)
	safe("train.finish", TrainShow.finish)
	-- TrainShow hands the avatar back through hooks.onDone; this is only the safety net
	task.delay(2.5, function()
		if S.mode == "Training" and not S.training then
			safe("train.cancel", TrainShow.cancel)
			leaveTraining()
		end
	end)
end

-- MANUAL GYM (the owner's Gym-Fix kit). The server times every rep (one per 1.5 s while the hold
-- lasts) and owns every gain; the kit's own panel (ScreenGui OceanGym, shown only at your pull-up
-- bar) holds the Hold-to-train button and the Upgrade / Confirm dialog and talks to the server
-- through the GymAction remote. This file only plays the pull-up animation while the server says
-- training is active.
local function startTrain()
	if S.training or S.mode ~= "Idle" or not isAlive() then
		return false
	end
	CameraRig.begin()
	local started = false
	safe("train.begin", function()
		started = TrainShow.begin() == true
	end)
	if not started then
		CameraRig.finish()
		return false
	end
	S.training = true
	S.mode = "Training"
	fxSound("pull_start", 0.6)
	trace("training begin", "gain", trainGain())
	safe("train.rep", TrainShow.rep, trainGain()) -- the rep the server is timing now
	return true
end

local playerGui = player:WaitForChild("PlayerGui")
local gymOpenNow = nil
local function gymShow(open)
	open = open == true
	local gui = playerGui:FindFirstChild("OceanGym")
	if gui and gui.Enabled ~= open then
		gui.Enabled = open -- closing it also stops a hold and dismisses its dialog (the kit does that)
	end
	if gymOpenNow ~= open then
		gymOpenNow = open
		if type(HUD.setGymOpen) == "function" then
			safe("hud.setGymOpen", HUD.setGymOpen, open)
		end
	end
end
task.spawn(function()
	local gymRemote = ReplicatedStorage:WaitForChild("GymAction", 20)
	if not gymRemote then
		return -- an older server without the manual gym
	end
	local wasActive = false
	gymRemote.OnClientEvent:Connect(function(state)
		if type(state) ~= "table" then
			return
		end
		local active = state.active == true
		S.gymActive = active
		if active and not wasActive then
			startTrain()
		elseif not active and wasActive then
			stopTrain()
		end
		wasActive = active
	end)
end)

----------------------------------------------------------------------------------------
-- HUD wiring
----------------------------------------------------------------------------------------
HUD.init()

HUD.callbacks = HUD.callbacks or {}
HUD.callbacks.holdBegan = function()
	beginHold("button", nil)
end
HUD.callbacks.holdEnded = function()
	-- letting go of E or the LIFT button no longer releases: a click in the green does
end
HUD.callbacks.trainBegan = function()
	-- training starts from the gym panel's Hold button (or holding E while it is open)
end
HUD.callbacks.trainEnded = function() end
HUD.callbacks.decision = function(choice, slotIndex)
	if S.tideModal then return end
	if S.mode == "Carry" then
		-- the carrying strip and the tank screen
		if choice == "Dock" then
			if tonumber(slotIndex) then
				carryDock(slotIndex, "Dock")
			else
				carryArrive()
			end
		elseif choice == "Replace" or choice == "Swap" then
			carryDock(slotIndex, "Replace")
		elseif choice == "Release" then
			carryRelease(false)
		end
		return
	end
	if S.mode ~= "Decision" or not S.activeResult then
		return
	end
	if choice == "Carry" then
		beginCarry(false)
		return
	end
	if choice ~= "Dock" and choice ~= "Swap" and choice ~= "Release" and choice ~= "Replace" then
		return
	end
	tankCall("close")
	local myRun = S.runId
	S.mode = "Show"
	task.spawn(function()
		local ok, err = xpcall(function()
			resolveDecision(myRun, choice, slotIndex)
		end, debug.traceback)
		if not ok then
			warn("[Ocean] decision presentation failed, restoring: " .. tostring(err))
			if S.runId == myRun then
				cancelAll("error")
			end
		end
	end)
end
HUD.callbacks.pin = function(slotIndex, pinned)
	fire("Pin", slotIndex, pinned)
end
HUD.callbacks.setQuick = function(on)
	S.wantQuick = on == true
end
HUD.callbacks.setReducedMotion = function(on)
	baitCall("setReducedMotion", on == true)
	padCall("setReducedMotion", on == true)
	if carryReady and type(CarryView.setReducedMotion) == "function" then
		safe("carry.setReducedMotion", CarryView.setReducedMotion, on == true)
	end
	CameraRig.reducedMotion = on == true
	if S.tide then safe("tide.motion", S.tide.ui.setReducedMotion, S.tide.ui, on == true) end
	shopCall("setReducedMotion", on == true)
end
HUD.callbacks.preview = function(action, value, extra)
	if not S.studio then
		return
	end
	if action == "autoTap" or action == "autoPerfect" then
		if beginHold("auto", nil) then
			local hold = action == "autoPerfect" and (T.meter.perfectFrom and METER_MS / 1000 or 1.0) or 0.06
			task.delay(hold, function()
				endHold("auto")
			end)
		end
		return
	end
	local ev = Remotes.find("Preview")
	if ev then
		ev:FireServer(action, value, extra)
	end
end
HUD.callbacks.shop = function(action, index)
	fire("Shop", action, index)
end

-- LUCKY SHOP: the Shop button opens the owner's shop screen. Everything in it is decided by the
-- server (offers, prices, grants); this file only routes messages and starts a 100x Luck Slam.
local function boostedSlam()
	local snap = S.snapshot
	local lucky = snap and snap.lucky
	if type(lucky) ~= "table" or (tonumber(lucky.charges) or 0) < 1 or lucky.eligible == false then
		return
	end
	if S.auto and HUD.callbacks.setAuto then
		HUD.callbacks.setAuto(false)
	end
	shopCall("close")
	if beginHold("boosted", nil, true) then
		task.delay(METER_MS / 1000, function() -- (phase 23) it stops at the top of the sweep: the green zone
			endHold("boosted")
		end)
	end
end
if shopReady then
	safe("shop.init", LuckyShop.init, { fire = fire, HUD = HUD })
	LuckyShop.callbacks = type(LuckyShop.callbacks) == "table" and LuckyShop.callbacks or {}
	LuckyShop.callbacks.boostedSlam = boostedSlam
	LuckyShop.callbacks.goToDock = function()
		shopCall("close")
		if not nearStation() then
			local char = character()
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum and S.mode == "Idle" then
				hum:MoveTo(pierPoint(L.feetMarker))
			end
			safe("hud.toast", HUD.toast, "Walk to the bar, then press 100x SLAM!")
		end
	end
	HUD.callbacks.openShop = function(tab)
		if S.tideModal then return end
		if S.mode == "Idle" or S.mode == "Training" then
			shopCall("open", type(tab) == "string" and tab or nil)
		end
	end
end
-- BAIT SHOP (phase 17). There is ONE bait shop: the owner's permanent-bait shop (the LocalScript
-- StarterPlayerScripts.BaitMarket). Every way in (the walk-on bait circle, the chip under the LIFT
-- button, the HUD's shop page, the Lucky Shop's card) ends here: BaitShop.open() is
-- MarketBridge.open(true), BaitShop.close() is MarketBridge.open(false). The old Bait Shop screen
-- does not exist any more. One tap buys and equips in there; the labelled Details button is the
-- only way into the odds view. While the server's Market remote is missing the shop stays closed.
local function openBait(_tab)
	if S.tideModal or not baitReady or S.mode ~= "Idle" then
		return
	end
	if HUD.isPanelOpen and HUD.isPanelOpen() and HUD.closePanel then
		safe("hud.closePanel", HUD.closePanel)
	end
	shopCall("close")
	baitCall("open")
end
if baitReady then
	safe("bait.init", BaitShop.init, {
		fire = fire,
		money = money,
		sfx = Sfx,
		reducedMotion = CameraRig.reducedMotion == true,
		toast = function(text)
			safe("hud.toast", HUD.toast, text)
		end,
	})
	HUD.callbacks.openBait = openBait
	if shopReady then
		LuckyShop.callbacks.openBait = openBait
	end
end
-- THE TANK SCREEN: sell a fish, or choose where a new catch goes. The server decides everything.
if tankReady then
	safe("tank.init", TankPanel.init, {
		remotes = Remotes,
		fire = fire,
		money = money,
		sfx = Sfx,
		reducedMotion = CameraRig.reducedMotion == true,
		pin = function(slotIndex, pinned)
			fire("Pin", slotIndex, pinned)
		end,
		decide = function(choice, slotIndex)
			HUD.callbacks.decision(choice, slotIndex)
		end,
	})
	HUD.callbacks.openTank = function(mode)
		if S.tideModal then return end
		if S.mode == "Idle" or S.mode == "Decision" or S.mode == "Carry" then
			shopCall("close")
			baitCall("close")
			tankCall("open", type(mode) == "string" and mode or nil)
		end
	end
end
-- (phase 22) PERSONAL RECORDS: the Records button and panel, the NEW RECORD celebration
if recordsReady then
	safe("records.init", RecordsUI.init, {
		remotes = Remotes,
		sfx = Sfx,
		money = money,
		sound = fxSound,
		toast = function(text)
			safe("hud.toast", HUD.toast, text)
		end,
		reducedMotion = function()
			return CameraRig.reducedMotion == true
		end,
	})
end
-- WALK-ON PADS: standing in a glowing circle opens what it belongs to (no key press)
local padInside = {}
local function atGym()
	if padsReady then
		return padInside.gym == true
	end
	return nearBench()
end
if padsReady then
	safe("pads.start", Pads.start, {
		sfx = Sfx,
		reducedMotion = CameraRig.reducedMotion == true,
		onEnter = function(kind)
			padInside[kind] = true
			if kind == "bait" then
				openBait()
			elseif kind == "tank" then
				carryArrive()
			end
		end,
		onLeave = function(kind)
			padInside[kind] = nil
			if kind == "bait" then
				baitCall("close")
			elseif kind == "tank" and S.mode == "Carry" then
				tankCall("close")
			end
		end,
	})
end
HUD.callbacks.zone = function(index)
	fire("Zone", "set", index)
end
HUD.callbacks.setAutoTrain = function(_on)
	-- no AFK pull-ups any more: a rep needs the hold (the server stops on release)
	safe("hud.setAutoTrain", HUD.setAutoTrain, false)
end

-- AUTO lift: hands-free ordinary lifts for as long as the tile is on and the player stays at
-- the station. A manual hold (the HUD reports it through setAuto(false)) turns it off.
local autoLoop = false
HUD.callbacks.setAuto = function(on)
	if S.tideModal and on == true then return end
	if on == true then
		-- AUTO lift belongs to the Auto Lift pass (the server says who owns it)
		local passes = S.snapshot and S.snapshot.passes
		if type(passes) == "table" and passes.sweep ~= true then
			S.auto = false
			safe("hud.setAuto", HUD.setAuto, false)
			if shopReady then
				shopCall("open", "passes")
			end
			safe("hud.toast", HUD.toast, "AUTO lift needs the Auto Lift pass")
			return
		end
	end
	S.auto = on == true
	safe("hud.setAuto", HUD.setAuto, S.auto)
	if not S.auto or autoLoop then
		return
	end
	autoLoop = true
	task.spawn(function()
		while S.auto do
			if S.mode == "Idle" and not S.training and canBegin() and not (HUD.isPanelOpen and HUD.isPanelOpen()) and not shopOpen() then
				if beginHold("auto", nil, false, true) then
					task.wait(0.45)
					endHold("auto")
				end
			end
			task.wait(0.25)
		end
		autoLoop = false
	end)
end
HUD.callbacks.openJournal = function()
	local snap = S.snapshot
	if not snap then
		return
	end
	local luck = type(snap.luck) == "table" and snap.luck or {}
	local normal = tonumber(luck.normal) or tonumber(snap.pearl) or 1
	local perfect = tonumber(luck.perfect) or normal * T.meter.perfectLuck
	safe("hud.showJournal", HUD.showJournal, snap, normal, perfect)
end

DockShow.hooks = DockShow.hooks or {}
DockShow.hooks.onImpact = function()
	safe("hud.flash", HUD.flash, WHITE, 0.09)
	-- every slam level has its own impact effect and sound (the owner's TidefitFX)
	if type(FX) == "table" and type(FX.Slam) == "function" and DockShow.contactCFrame then
		safe("fx.slam", function()
			local level = math.clamp(math.floor(tonumber(DockShow.slamLevel and DockShow.slamLevel()) or 1), 1, 15)
			local scale = tonumber(DockShow.barScale and DockShow.barScale()) or 1
			FX.Slam(level, DockShow.contactCFrame(), scale, CameraRig.reducedMotion == true, SoundService)
		end)
	end
end
DockShow.hooks.onWipe = function(seconds)
	safe("hud.wipe", HUD.wipe, seconds)
end
DockShow.hooks.onBreach = function()
	safe("hud.flash", HUD.flash, AQUA, 0.16)
end

task.spawn(function()
	safe("dock.init", DockShow.init)
end)

safe("train.init", TrainShow.init)
TrainShow.hooks = TrainShow.hooks or {}
local repTops = 0
TrainShow.hooks.onRepTop = function()
	-- automatic reps come fast (one every 0.6 s): the big pull effect plays on every other one
	repTops = repTops + 1
	if repTops % 2 == 0 then
		return
	end
	if type(FX) == "table" and type(FX.Pull) == "function" and TrainShow.floorCFrame then
		safe("fx.pull", function()
			-- (phase 30) TidefitFX has 15 effect levels: the Beyond Cosmic bars 16..20 play the top one
			local level = math.clamp(math.floor(tonumber(TrainShow.stationLevel and TrainShow.stationLevel()) or 1), 1, 15)
			FX.Pull(level, TrainShow.floorCFrame(), 1, CameraRig.reducedMotion == true, SoundService)
		end)
	end
end
TrainShow.hooks.onDone = function()
	trace("training done")
	leaveTraining()
end

task.spawn(function()
	safe("ambience.start", Ambience.start)
end)

-- equipment glow, and warm the equipment textures so a level-up never shows grey meshes
if type(EquipView) == "table" and type(EquipView.start) == "function" then
	task.spawn(function()
		safe("equipview.start", EquipView.start)
	end)
end
task.spawn(function()
	local assets = ReplicatedStorage:WaitForChild("OceanAssets", 10)
	if not assets then
		return
	end
	local list = {}
	for _, name in ipairs({ "Slam", "Pull" }) do
		local folder = assets:FindFirstChild(name)
		if folder then
			table.insert(list, folder)
		end
	end
	if #list > 0 then
		pcall(function()
			game:GetService("ContentProvider"):PreloadAsync(list)
		end)
	end
end)

----------------------------------------------------------------------------------------
-- other inputs: left mouse in lift mode, gamepad RT, secondary action for training
----------------------------------------------------------------------------------------
local MOVE_KEYS = {
	[Enum.KeyCode.W] = true,
	[Enum.KeyCode.A] = true,
	[Enum.KeyCode.S] = true,
	[Enum.KeyCode.D] = true,
	[Enum.KeyCode.Up] = true,
	[Enum.KeyCode.Down] = true,
	[Enum.KeyCode.Left] = true,
	[Enum.KeyCode.Right] = true,
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.ButtonA] = true,
}

UserInputService.InputBegan:Connect(function(input, processed)
	if S.tideModal or typing() then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		-- the click that stops the meter (anywhere on the screen, a HUD button included)
		stopMeter()
	elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
		if S.mode == "Charging" then
			stopMeter()
		else
			beginHold("pad", input)
		end
	elseif input.KeyCode == Enum.KeyCode.B then
		-- B opens the Lucky Shop (the shop closes itself on B or Escape)
		if not processed and shopReady and not shopOpen() and os.clock() - shopSeenOpenAt > 0.35 and (S.mode == "Idle" or S.mode == "Training") then
			-- a beat later, so the shop's own B handler (which closes it) has already run for this press
			task.delay(0.05, function()
				if not shopOpen() and (S.mode == "Idle" or S.mode == "Training") then
					shopCall("open")
				end
			end)
		end
	end
end)


UserInputService.WindowFocusReleased:Connect(function()
	if S.mode == "Charging" then
		cancelAll("focus")
	end
end)

----------------------------------------------------------------------------------------
-- server messages
----------------------------------------------------------------------------------------
-- A pending catch with no presentation running (lost packet, respawn, error): show the
-- decision without the cutscene so the reward is never lost.
local function reconcilePending()
	local snap = S.snapshot
	if not snap or not snap.pending or S.mode ~= "Idle" then
		return
	end
	local result = snap.pending
	S.results[result.seq] = result
	S.activeResult = result
	S.cube = nil
	S.recovering = true
	if result.autoDock then
		sendDecision(result.catchId, "Dock", result.autoDock)
		S.activeResult = nil
		S.recovering = false
		return
	end
	if result.carrying == true and carryReady and beginCarry(true) then
		return -- still being carried (a respawn, a lost show): the cube is back in the hands
	end
	S.mode = "Decision"
	safe("hud.setMode", HUD.setMode, "Decision")
	safe("hud.revealCard", HUD.revealCard, {
		name = result.name,
		tierName = result.tierName,
		tier = result.tier,
		rate = result.rate,
		isNew = result.isNew,
		perfect = result.perfect,
		oneIn = result.oneIn,
		oddsText = result.oddsText, -- the odds of this exact fish (the card shows the same line as the reveal)
		speciesId = result.speciesId,
		size = result.size,
		mutation = result.mutation,
		baitId = result.baitId, -- the bait whose bonus this catch got (a manual baited slam), else nil
		lureId = result.lureId, -- the bait on the chain for this lift (every route), nil = a bare chain
		auto = result.auto,
		boosted = result.boosted,
	})
	safe("hud.decisionShow", HUD.decisionShow, result, snap)
end

remote.Result.OnClientEvent:Connect(function(result)
	if type(result) ~= "table" or type(result.seq) ~= "number" then
		return
	end
	S.results[result.seq] = result
	if result.boosted == true then
		trace("100x slam result", "luck", result.luck, "charges left", result.chargesAfter)
		shopCall("onResult", result)
	end
	-- keep the table small
	for seq in pairs(S.results) do
		if seq < result.seq - 4 then
			S.results[seq] = nil
		end
	end
end)

remote.Snapshot.OnClientEvent:Connect(function(snap)
	if type(snap) ~= "table" then
		return
	end
	S.snapshot = snap
	MyLot.adopt(snap.lot) -- (phase 18) the server names the lot in the player attribute and here
	if snap.studio and not S.studio then
		S.studio = true
		safe("hud.setStudio", HUD.setStudio, true)
		-- Studio only (the Preview remote does not exist on live servers): start with maxed stats
		-- while ReplicatedStorage.Ocean has the attribute StudioMaxStats = true
		if Ocean:GetAttribute("StudioMaxStats") == true then
			task.spawn(function()
				local ev = Remotes.find("Preview")
				if ev then
					ev:FireServer("strength", 1600000)
					task.wait(0.25)
					ev:FireServer("station", 20) -- (phase 30) the top bar, Worldheart Bloom
					task.wait(0.25)
					if type(snap.coins) == "string" then
						-- the big-cash server: enough for every chain link and Cosmic rank, and the full chain
						ev:FireServer("coins", "1" .. string.rep("0", 42))
					else
						ev:FireServer("coins", 1000000000)
					end
				end
			end)
		end
	end
	safe("hud.setSnapshot", HUD.setSnapshot, snap)
	shopCall("setSnapshot", snap)
	baitCall("setSnapshot", snap) -- (the shop's host: MarketBridge.refresh() after outside changes)
	tankCall("setSnapshot", snap)
	recordsCall("setSnapshot", snap)
	if type(DockShow.setBait) == "function" then
		-- the equipped food hangs on the chain at the dock
		safe("dock.setBait", DockShow.setBait, foodRow(equippedFood(snap)))
	end
	if S.mode == "Idle" then
		if snap.pending then
			-- give a just-started show a moment to claim it
			task.delay(0.6, reconcilePending)
		end
	elseif S.mode == "Decision" and S.recovering and not snap.pending then
		hideShowWidgets()
		setIdle()
	elseif S.mode == "Decision" and not S.recovering and not snap.pending and S.activeResult then
		-- the server resolved it for us (timeout): put everything away
		cancelAll("quiet")
	elseif S.mode == "Carry" and not snap.pending and S.tideModal then
		-- A confirmed carry fusion can replicate before the RPC returns. Clear
		-- the held cube only, leaving the lab and its reveal uninterrupted.
		S.lastDecision = nil
		carryCleanup()
		hideShowWidgets()
		setIdle()
	elseif S.mode == "Carry" and not snap.pending then
		-- settled by the server while carried and no notice claimed it: put everything away
		local carry = S.carry
		task.delay(1.2, function()
			if S.mode == "Carry" and S.carry == carry and not (S.snapshot and S.snapshot.pending) then
				carryCleanup()
				hideShowWidgets()
				setIdle()
			end
		end)
	end
end)

-- the server's answer to an offer request (what you get, the odds, the live price)
do
	local offerEvent = remote.ShopOffer or Remotes.find("ShopOffer")
	if offerEvent then
		offerEvent.OnClientEvent:Connect(function(key, offer)
			shopCall("onOffer", key, type(offer) == "table" and offer or nil)
		end)
	end
end

remote.Notice.OnClientEvent:Connect(function(kind, data)
	data = type(data) == "table" and data or {}
	shopCall("onNotice", kind, data)
	baitCall("notice", kind, data)
	tankCall("notice", kind, data)
	recordsCall("notice", kind, data)
	if kind == "Granted" then
		trace("granted", data.kind, data.key, data.count, data.charges, data.coins)
		if data.kind == "cash" and not shopOpen() then
			safe("hud.toast", HUD.toast, "+" .. money(data.coins))
			Sfx.play("coin")
		end
		return
	elseif kind == "SaveWarning" then
		safe("hud.toast", HUD.toast, "Saving is having trouble. Your progress may not be kept")
		return
	end
	if kind == "Trained" then
		-- a rep the server just completed (the pull-up screen shows the gain itself): the next rep starts
		safe("hud.strengthPop", HUD.strengthPop, data.strength, data.gain or T.training.gain)
		if S.gymActive and not S.training and S.mode == "Idle" then
			startTrain() -- the server is training us but the avatar could not get on the bar earlier
		end
		if S.training and S.mode == "Training" then
			safe("train.rep", TrainShow.rep, data.gain or trainGain())
		end
	elseif kind == "GymLevel" then
		trace("strength level", data.level)
		if gymOpenNow == true then
			-- the pull-up screen plays its own LEVEL UP! moment
		elseif type(HUD.gymLevel) == "function" then
			safe("hud.gymLevel", HUD.gymLevel, data.level)
		else
			safe("hud.toast", HUD.toast, "Strength Lv. " .. tostring(data.level) .. "!")
		end
		fxSound("level_up", 0.6)
	elseif kind == "LevelUp" then
		trace("level up", data.level, data.name, data.impact)
		safe("hud.levelUp", HUD.levelUp, data)
		fxSound("level_up", 0.8)
	elseif kind == "Zone" then
		safe("hud.toast", HUD.toast, "Fishing " .. tostring(data.name or ""))
		Sfx.play("click")
	elseif kind == "Bought" then
		if (data.kind == "bar" or data.kind == "cosmic") and type(HUD.bought) == "function" then
			-- a longer chain or a Cosmic rank: the HUD celebrates it itself
			safe("hud.bought", HUD.bought, data.kind, data)
		elseif data.kind == "bait" or data.kind == "aurora" then
			-- the Bait Shop shows its own purchases; say it here only when it is closed
			if not baitOpen() then
				local what = data.kind == "aurora" and "Aurora Pearl: base luck 5x" or tostring(data.name or "Bait")
				safe("hud.toast", HUD.toast, "Bought " .. what .. "!")
			end
		else
			safe("hud.toast", HUD.toast, "Bought " .. tostring(data.name or "") .. "!")
		end
		Sfx.play("reveal")
	elseif kind == "Equipped" then
		if data.kind == "feast" then
			safe("hud.toast", HUD.toast, data.on == true and "Royal Feast on: 2x luck on manual slams" or "Royal Feast off")
		elseif data.kind == "bait" and (data.id == false or data.id == nil) then
			safe("hud.toast", HUD.toast, "Bare chain")
		else
			safe("hud.toast", HUD.toast, "Using " .. tostring(data.name or ""))
		end
		Sfx.play("click")
	elseif kind == "Denied" then
		local last = S.lastDecision
		if data.reason == "TooEarly" and last and last.catchId == data.catchId and last.tries < 4 then
			-- the server is still inside the minimum cycle: ask again when it opens
			last.tries = last.tries + 1
			task.delay(math.clamp(tonumber(data.retryIn) or 0.3, 0.05, 6) + 0.05, function()
				if S.lastDecision == last and not S.tideModal then
					fire("Decision", last.catchId, last.choice, last.slotIndex)
				end
			end)
			return
		end
		local text = data.reason and DENY_TEXT[data.reason]
		if text then
			safe("hud.toast", HUD.toast, text)
			Sfx.play("deny")
		end
	elseif kind == "Released" then
		safe("hud.toast", HUD.toast, "Released  +" .. money(data.coins))
		Sfx.play("coin")
		if S.mode == "Carry" and S.carry and S.carry.result.catchId == data.catchId then
			carryRelease(true) -- the carry deadline let it go
		end
	elseif kind == "Docked" or kind == "Swapped" then
		if S.mode == "Carry" and S.carry and S.carry.result.catchId == data.catchId then
			carryDock(data.slot, nil) -- the carry deadline docked it: pour it in from where we stand
		end
	elseif kind == "Sold" then
		if not tankOpen() then
			safe("hud.toast", HUD.toast, "Sold " .. tostring(data.name or "") .. "  +" .. money(data.coins))
		end
		Sfx.play("coin")
	elseif kind == "Carrying" then
		if S.mode == "Carry" and S.carry and S.carry.result.catchId == data.catchId then
			hudCall("setCarrying", carryStrip(S.carry.result, tonumber(data.seconds)))
		end
	end
end)

----------------------------------------------------------------------------------------
-- character lifecycle: always give everything back
----------------------------------------------------------------------------------------
local function onCharacter(char)
	if S.tide then safe("tide.cancel", S.tide.cancel, S.tide) end
	if S.mode == "Carry" then
		-- the carried cube waits and returns to the new character's hands by itself
		safe("dock.cancel", DockShow.cancel)
	elseif S.mode ~= "Idle" then
		cancelAll("respawn")
	else
		safe("dock.cancel", DockShow.cancel)
		safe("camera.finish", CameraRig.finish)
	end
	local hum = char:WaitForChild("Humanoid", 10)
	if hum then
		hum.Died:Connect(function()
			if S.tide then safe("tide.cancel", S.tide.cancel, S.tide) end
			if S.mode ~= "Idle" and S.mode ~= "Carry" then
				cancelAll("died")
			end
		end)
	end
	requestSync()
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

----------------------------------------------------------------------------------------
-- Tidebound is optional. Load in parallel so an old server or a missing asset
-- never delays the first Snapshot or interferes with a player's existing lift.
task.spawn(function()
	local module = optional(script.Parent, "TideboundClient", 5)
	if not module then return end
	local stopping = false
	local hidden
	script.Destroying:Connect(function()
		stopping = true
		if S.tide then S.tide:destroy() S.tide = nil end
	end)
	local ok, client = pcall(module.new, {
		playerGui = playerGui, money = money,
		canOpen = function(atLab)
			local snap = S.snapshot
			if not snap or not snap.firstDockDone then return false end
			local idle = S.mode == "Idle" and snap.state == "Idle" and not snap.pending
			local carrying = atLab and S.mode == "Carry" and S.carry and not S.carry.busy
				and snap.pending and snap.pending.carrying and snap.pending.catchId == S.carry.result.catchId
				and snap.slots and not firstEmptySlot()
			return not stopping and (idle or carrying) and not S.training and not S.gymActive
				and isAlive() and not typing() and not shopOpen() and not recordsOpen()
				and not gymOpenNow and not (HUD.isPanelOpen and HUD.isPanelOpen())
		end,
		onModal = function(active)
			S.tideModal = active
			if active then
				local hud = playerGui:FindFirstChild("OceanHUD")
				if hud and hud.Enabled then hidden = hud hud.Enabled = false end
			elseif hidden then
				if hidden.Parent then hidden.Enabled = true end
				hidden = nil
			end
		end,
	})
	if not ok then warn("[Ocean] Tidebound unavailable:", client) return end
	if stopping then
		if client then client:destroy() end
		return
	end
	S.tide = client
end)

----------------------------------------------------------------------------------------
-- ambient loops: proximity prompts, exhibit animation, coin ticks
----------------------------------------------------------------------------------------
-- the separate "100x SLAM!" and "Odds" controls sit by the lift button only while a lift can start
local liftContextNow = nil
local function liftContext(visible)
	visible = visible == true
	if liftContextNow ~= visible then
		liftContextNow = visible
		shopCall("setLiftContext", visible)
	end
end
task.spawn(function()
	while true do
		local snap = S.snapshot
		if S.tide and not S.tide.hasChecked and snap and snap.firstDockDone then
			safe("tide.pending", S.tide.checkOnce, S.tide)
		end
		shopOpen() -- keeps shopSeenOpenAt fresh for the B key
		if recordsReady then
			-- (phase 22) the Records button: Idle only, never over another screen
			recordsCall("setContext", S.mode, shopOpen() or baitOpen() or tankOpen() or gymOpenNow == true or (HUD.isPanelOpen and HUD.isPanelOpen()) == true)
		end
		if S.mode == "Idle" and snap then
			local near = nearStation()
			local ready = not S.tideModal and near and not snap.pending and snap.state == "Idle"
			safe("hud.setLiftEnabled", HUD.setLiftEnabled, ready)
			liftContext(ready and not (HUD.isPanelOpen and HUD.isPanelOpen()) and not recordsOpen())
			if near then
				safe("hud.setPrompt", HUD.setPrompt, "Press E, then click in the green!")
			else
				safe("hud.setPrompt", HUD.setPrompt, nil)
			end
			safe("hud.setTrainVisible", HUD.setTrainVisible, false)
			-- the gym screen opens while you stand in the pull-up bar's circle (your own bar only)
			gymShow(snap.firstDockDone == true and atGym() and nearBench() and not shopOpen() and not (HUD.isPanelOpen and HUD.isPanelOpen()))
		elseif S.mode == "Training" then
			liftContext(false)
			safe("hud.setLiftEnabled", HUD.setLiftEnabled, false)
			safe("hud.setTrainVisible", HUD.setTrainVisible, false)
			gymShow(atGym() and nearBench())
		else
			if S.mode == "Carry" then
				safe("hud.setLiftEnabled", HUD.setLiftEnabled, false)
				-- the aquarium pad is the drop point; standing on it again retries (a freed slot)
			end
			gymShow(false)
			liftContext(false)
			safe("hud.setTrainVisible", HUD.setTrainVisible, false)
		end
		task.wait(0.15)
	end
end)

local function exhibitsFolder()
	local pier = MyLot.pier() -- the local player's own pier
	return pier and pier:FindFirstChild("Exhibits")
end

-- every player's equipped Mini Buddy floats by their shoulder (the server sets the attribute)
if type(MiniBuddy) == "table" and type(MiniBuddy.start) == "function" then
	task.spawn(function()
		safe("minibuddy.start", MiniBuddy.start)
	end)
end

-- docked creatures swim in the aquarium under the glass plot floor (TankSwim owns the motion)

local TankSwim = optional(script.Parent, "TankSwim")
if type(TankSwim) == "table" and type(TankSwim.start) == "function" then
	task.spawn(function()
		safe("tankswim.start", TankSwim.start)
	end)
end

-- +$N pops rise through the glass above each earning creature, once a second
task.spawn(function()
	while true do
		task.wait(1)
		local snap = S.snapshot
		if snap and snap.slots and (S.mode == "Idle" or S.mode == "Decision") then
			for i = 1, #snap.slots do
				local slot = snap.slots[i]
				if slot then
					local pos
					if type(TankSwim) == "table" and type(TankSwim.popPosition) == "function" then
						local ok, p = pcall(TankSwim.popPosition, i)
						if ok and typeof(p) == "Vector3" then
							pos = p
						end
					end
					if not pos then
						local home = Config.tankHome(i)
						pos = pierPoint(Vector3.new(home.X, L.deckTopY + 1.3, home.Z))
					end
					safe("hud.worldPop", HUD.worldPop, pos, "+" .. money(slot.rate), GOLD)
				end
			end
		end
	end
end)

trace("controller ready")
fire("Sync")
