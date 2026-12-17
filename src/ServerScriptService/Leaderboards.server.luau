--!nonstrict
-- Leaderboards (server): two boards on the hub's sand corner, by the east flag (Hub.Dressing.Props):
--   TOP EARNERS  - the highest $/s each player has reached (all servers, OrderedDataStore)
--   DEEPEST DIVES - each player's deepest landing (profile.bestLanded)
-- Every row shows the player's avatar headshot, name and value. LiftService publishes the numbers
-- as player attributes (LbRate = $/s digit string, LbDepth = metres) with every Snapshot.
-- A $/s figure can have ~120 digits, so it is stored as a sortable score:
--   score = digits * 1e12 + the first 12 digits      (exact order, fits a double exactly)
-- Studio never writes to the global stores (preview cheats must not reach the real boards).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local IS_STUDIO = RunService:IsStudio()
local TOP = 10
local REFRESH = 60 -- seconds between board refreshes
local WRITE_EVERY = 120 -- seconds between a player's store writes (and on leave)

local Cash = nil
pcall(function()
	Cash = require(ReplicatedStorage:WaitForChild("Ocean"):WaitForChild("Cash", 10))
end)

local stores = {}
pcall(function()
	stores.rate = DataStoreService:GetOrderedDataStore("LB_IncomePerSec_v1")
	stores.depth = DataStoreService:GetOrderedDataStore("LB_DeepestDive_v1")
end)

---- numbers ------------------------------------------------------------------------------
local function digitsOf(s)
	s = tostring(s or "0"):gsub("^0+", "")
	if s == "" or not s:match("^%d+$") then
		return nil
	end
	return s
end
local function rateScore(s)
	s = digitsOf(s)
	if not s then
		return 0
	end
	local head = s:sub(1, 12)
	head = head .. string.rep("0", 12 - #head)
	return #s * 1e12 + tonumber(head)
end
local function scoreDigits(score)
	score = math.floor(tonumber(score) or 0)
	if score <= 0 then
		return "0"
	end
	local len = math.floor(score / 1e12)
	local head = string.format("%012d", score % 1e12)
	if len <= 12 then
		return (head:sub(1, len):gsub("^0+", ""))
	end
	return head .. string.rep("0", len - 12)
end
local function rateText(score)
	local d = scoreDigits(score)
	local ok, s = pcall(function()
		return Cash and Cash.short(d)
	end)
	return ((ok and type(s) == "string") and s or ("$" .. d)) .. "/s"
end
local UNITS = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
local function depthText(m)
	m = math.floor(tonumber(m) or 0)
	for _, u in ipairs(UNITS) do
		if m >= u[1] then
			local v = math.floor(m / u[1] * 10) / 10
			return (string.format("%.1f", v):gsub("%.0$", "")) .. u[2] .. " m"
		end
	end
	return tostring(m) .. " m"
end

---- the boards ---------------------------------------------------------------------------
local FONT = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Heavy)
local FONT2 = Font.new("rbxasset://fonts/families/Montserrat.json", Enum.FontWeight.Bold)
local INK = Color3.fromHex("0a0815")
local MEDALS = { Color3.fromRGB(255, 205, 60), Color3.fromRGB(205, 220, 235), Color3.fromRGB(230, 140, 80) }

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	return o
end
local function stroke(p, t, c)
	return new("UIStroke", { Thickness = t, Color = c or INK, ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual }, p)
end
local function corner(p, r)
	return new("UICorner", { CornerRadius = r and UDim.new(0, r) or UDim.new(1, 0) }, p)
end
local function grad(p, a, b, rot)
	return new("UIGradient", { Color = ColorSequence.new(a, b), Rotation = rot or 90 }, p)
end
local function text(parent, props)
	local l = new("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = props.Font or FONT,
		TextColor3 = props.Color or Color3.new(1, 1, 1),
		TextScaled = true,
		Text = props.Text or "",
		Size = props.Size,
		Position = props.Position,
		AnchorPoint = props.Anchor or Vector2.new(0, 0.5),
		TextXAlignment = props.X or Enum.TextXAlignment.Left,
		ZIndex = props.Z or 3,
	}, parent)
	stroke(l, props.Stroke or 3)
	return l
end

-- where: the flag on the hub's east sand corner (Hub.Dressing.Props.FlagPole with the larger X)
local function anchorPoint()
	local best = nil
	local hub = workspace:WaitForChild("Hub", 60)
	local props = hub and hub:WaitForChild("Dressing", 30)
	props = props and props:WaitForChild("Props", 30)
	if props then
		for _, p in ipairs(props:GetChildren()) do
			if p.Name == "FlagPole" and p:IsA("BasePart") and (best == nil or p.Position.X > best.X) then
				best = p.Position
			end
		end
	end
	best = best or Vector3.new(118, 8.45, -12.5)
	local ground = best.Y - 8 -- the pole is 16 long, centred
	local hit = workspace:Raycast(best + Vector3.new(0, 20, 6), Vector3.new(0, -60, 0))
	if hit then
		ground = hit.Position.Y
	end
	return Vector3.new(best.X, ground, best.Z)
end

local W, H = 11, 15 -- studs of the face
local TURN = 45 -- degrees the boards are turned from the hub toward the plots
local PPS = 50
local function buildBoard(folder, name, title, subtitle, accentA, accentB, center)
	local model = new("Model", { Name = name }, folder)
	-- Front faces the hub (+Z), turned 45 degrees toward the plots (-X)
	local look = CFrame.new(center) * CFrame.Angles(0, math.pi - math.rad(TURN), 0)
	local postColor = Color3.fromRGB(36, 52, 110)
	for _, side in ipairs({ -1, 1 }) do
		new("Part", {
			Name = "Post",
			Anchored = true,
			Size = Vector3.new(0.8, H + 2.2, 0.8),
			CFrame = look * CFrame.new(side * (W / 2 + 0.1), (H + 2.2) / 2, 0.15),
			Color = postColor,
			Material = Enum.Material.SmoothPlastic,
		}, model)
		new("Part", {
			Name = "Cap",
			Shape = Enum.PartType.Ball,
			Anchored = true,
			CanCollide = false,
			Size = Vector3.new(1.3, 1.3, 1.3),
			CFrame = look * CFrame.new(side * (W / 2 + 0.1), H + 2.5, 0.15),
			Color = accentA,
			Material = Enum.Material.Neon,
		}, model)
	end
	local face = new("Part", {
		Name = "Face",
		Anchored = true,
		Size = Vector3.new(W, H, 0.5),
		CFrame = look * CFrame.new(0, H / 2 + 1.7, 0),
		Color = Color3.fromRGB(14, 22, 52),
		Material = Enum.Material.SmoothPlastic,
	}, model)
	new("Part", { -- a glowing trim around the face
		Name = "Trim",
		Anchored = true,
		CanCollide = false,
		Size = Vector3.new(W + 0.5, H + 0.5, 0.4),
		CFrame = face.CFrame * CFrame.new(0, 0, 0.12),
		Color = accentA,
		Material = Enum.Material.Neon,
	}, model)
	new("SurfaceLight", { Face = Enum.NormalId.Front, Range = 10, Brightness = 0.6, Color = accentA, Angle = 120 }, face)
	model.PrimaryPart = face

	local gui = new("SurfaceGui", {
		Name = "Board",
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = PPS,
		LightInfluence = 0,
		Brightness = 1.2,
		MaxDistance = 220,
		AlwaysOnTop = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, face)
	local bg = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, gui)
	grad(bg, Color3.fromRGB(24, 38, 92), Color3.fromRGB(8, 12, 34))

	-- header
	local head = new("Frame", {
		Size = UDim2.new(1, -24, 0, 112),
		Position = UDim2.new(0, 12, 0, 12),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 2,
	}, bg)
	corner(head, 18)
	grad(head, accentA, accentB)
	stroke(head, 4)
	text(head, { Text = title, Size = UDim2.new(1, -24, 0, 58), Position = UDim2.new(0.5, 0, 0, 40), Anchor = Vector2.new(0.5, 0.5), X = Enum.TextXAlignment.Center, Stroke = 4 })
	text(head, { Text = subtitle, Font = FONT2, Size = UDim2.new(1, -40, 0, 26), Position = UDim2.new(0.5, 0, 0, 86), Anchor = Vector2.new(0.5, 0.5), X = Enum.TextXAlignment.Center, Stroke = 2.5 })

	-- rows
	local rows = {}
	local top, rowH, gap = 134, 52, 5
	for i = 1, TOP do
		local row = new("Frame", {
			Name = "Row" .. i,
			Size = UDim2.new(1, -24, 0, rowH),
			Position = UDim2.new(0, 12, 0, top + (i - 1) * (rowH + gap)),
			BackgroundColor3 = i <= 3 and MEDALS[i] or Color3.fromRGB(40, 56, 120),
			BackgroundTransparency = i <= 3 and 0.72 or 0.55,
			ZIndex = 2,
		}, bg)
		corner(row, 14)
		stroke(row, 2.5)
		local badge = new("Frame", {
			Size = UDim2.new(0, 40, 0, 40),
			Position = UDim2.new(0, 8, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5),
			BackgroundColor3 = i <= 3 and MEDALS[i] or Color3.fromRGB(70, 90, 160),
			ZIndex = 3,
		}, row)
		corner(badge)
		stroke(badge, 2.5)
		text(badge, { Text = tostring(i), Size = UDim2.new(0.8, 0, 0.8, 0), Position = UDim2.new(0.5, 0, 0.5, 0), Anchor = Vector2.new(0.5, 0.5), X = Enum.TextXAlignment.Center, Z = 4, Stroke = 2.5 })
		local face = new("ImageLabel", {
			Size = UDim2.new(0, 46, 0, 46),
			Position = UDim2.new(0, 56, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5),
			BackgroundColor3 = Color3.fromRGB(150, 210, 255),
			Image = "",
			ZIndex = 3,
		}, row)
		corner(face)
		stroke(face, 2.5, i <= 3 and MEDALS[i] or INK)
		local who = text(row, { Text = "", Size = UDim2.new(0, 230, 0, 26), Position = UDim2.new(0, 112, 0.5, 0), Stroke = 2.5 })
		local value = text(row, {
			Text = "",
			Size = UDim2.new(0, 150, 0, 26),
			Position = UDim2.new(1, -12, 0.5, 0),
			Anchor = Vector2.new(1, 0.5),
			X = Enum.TextXAlignment.Right,
			Color = accentA,
			Stroke = 2.5,
		})
		rows[i] = { frame = row, face = face, who = who, value = value }
	end
	local foot = text(bg, {
		Text = "Updates every minute",
		Font = FONT2,
		Size = UDim2.new(1, -24, 0, 22),
		Position = UDim2.new(0.5, 0, 1, -18),
		Anchor = Vector2.new(0.5, 0.5),
		X = Enum.TextXAlignment.Center,
		Color = Color3.fromRGB(170, 190, 240),
		Stroke = 2,
	})
	return { model = model, rows = rows, foot = foot }
end

---- names ----------------------------------------------------------------------------------
local names = {}
local function nameOf(userId)
	if names[userId] then
		return names[userId]
	end
	local p = Players:GetPlayerByUserId(userId)
	if p then
		names[userId] = p.DisplayName ~= p.Name and p.DisplayName or p.Name
		return names[userId]
	end
	local ok, n = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	names[userId] = ok and n or ("Player " .. userId)
	return names[userId]
end

---- data -----------------------------------------------------------------------------------
local best = { rate = {}, depth = {} } -- [userId] = best value seen this server (scores / metres)
local written = { rate = {}, depth = {} }
local lastWrite = {}

local function readLive(player)
	local uid = player.UserId
	local r = rateScore(player:GetAttribute("LbRate"))
	if r > (best.rate[uid] or 0) then
		best.rate[uid] = r
	end
	local d = tonumber(player:GetAttribute("LbDepth")) or 0
	d = math.floor(math.clamp(d, 0, 9e15))
	if d > (best.depth[uid] or 0) then
		best.depth[uid] = d
	end
end

local function write(uid)
	if IS_STUDIO then
		return
	end
	for kind, store in pairs(stores) do
		local v = best[kind][uid]
		if store and v and v > 0 and v ~= written[kind][uid] then
			local ok = pcall(function()
				store:UpdateAsync("u_" .. uid, function(old)
					old = tonumber(old) or 0
					if v <= old then
						return nil -- keep the higher record
					end
					return v
				end)
			end)
			if ok then
				written[kind][uid] = v
			end
		end
	end
	lastWrite[uid] = os.clock()
end

local function topOf(kind)
	local list, seen = {}, {}
	local store = stores[kind]
	if store then
		local ok, pages = pcall(function()
			return store:GetSortedAsync(false, TOP)
		end)
		if ok and pages then
			for _, e in ipairs(pages:GetCurrentPage()) do
				local uid = tonumber(string.match(tostring(e.key), "^u_(%d+)$"))
				if uid then
					local v = math.max(tonumber(e.value) or 0, best[kind][uid] or 0)
					table.insert(list, { uid = uid, v = v })
					seen[uid] = true
				end
			end
		end
	end
	-- players in this server count at once (also the only source in Studio)
	for uid, v in pairs(best[kind]) do
		if not seen[uid] and v > 0 then
			table.insert(list, { uid = uid, v = v })
		end
	end
	table.sort(list, function(a, b)
		if a.v ~= b.v then
			return a.v > b.v
		end
		return a.uid < b.uid
	end)
	return list
end

local function paint(board, list, fmt)
	for i, row in ipairs(board.rows) do
		local e = list[i]
		if e then
			row.face.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(e.uid)
			row.who.Text = nameOf(e.uid)
			row.value.Text = fmt(e.v)
		else
			row.face.Image = ""
			row.who.Text = "---"
			row.value.Text = ""
		end
	end
end

---- start -----------------------------------------------------------------------------------
local folder = Instance.new("Folder")
folder.Name = "Leaderboards"
local at = anchorPoint()
-- two boards side by side on the sand corner, the flag behind the gap between them, both turned
-- TURN degrees toward the plots; the row runs across the way they face
local t = math.rad(TURN)
local across = Vector3.new(math.cos(t), 0, math.sin(t))
local middle = at + Vector3.new(-1, 0, 9) -- inland from the flag: both boards stand on the sand, none over the water
local rateBoard = buildBoard(folder, "TopEarners", "TOP EARNERS", "Most money per second", Color3.fromRGB(92, 255, 84), Color3.fromRGB(20, 160, 70), middle - across * 8)
local depthBoard = buildBoard(folder, "DeepestDives", "DEEPEST DIVES", "Deepest landing in the ocean", Color3.fromRGB(110, 230, 255), Color3.fromRGB(40, 90, 230), middle + across * 8)
folder.Parent = workspace

local function refresh()
	pcall(paint, rateBoard, topOf("rate"), rateText)
	pcall(paint, depthBoard, topOf("depth"), depthText)
end

Players.PlayerRemoving:Connect(function(player)
	readLive(player)
	task.spawn(write, player.UserId)
end)
game:BindToClose(function()
	for _, p in ipairs(Players:GetPlayers()) do
		readLive(p)
		write(p.UserId)
	end
end)

task.spawn(function()
	while true do
		for _, p in ipairs(Players:GetPlayers()) do
			readLive(p)
			if os.clock() - (lastWrite[p.UserId] or -math.huge) > WRITE_EVERY then
				lastWrite[p.UserId] = os.clock()
				task.spawn(write, p.UserId)
			end
		end
		refresh()
		task.wait(REFRESH)
	end
end)
---- backfill: everybody who ever played ---------------------------------------------------
-- Once for the whole game, one live server at a time walks every saved profile (OceanProfiles_v1)
-- and puts its best landing and its $/s on the boards. Progress (the page cursor) is saved in
-- LB_Meta_v1 / backfill, so a server that closes hands the rest to the next one. Read only on the
-- profiles; never in Studio.
local BACKFILL_KEY = "backfill_v1"
local function waitBudget(kind, need)
	for _ = 1, 120 do
		local ok, left = pcall(DataStoreService.GetRequestBudgetForRequestType, DataStoreService, kind)
		if not ok or left >= need then
			return
		end
		task.wait(1)
	end
end
local function backfill()
	if IS_STUDIO then
		return
	end
	local okS, meta = pcall(DataStoreService.GetDataStore, DataStoreService, "LB_Meta_v1")
	local okP, profiles = pcall(DataStoreService.GetDataStore, DataStoreService, "OceanProfiles_v1")
	if not (okS and okP and meta and profiles) then
		return
	end
	local Profile, Store = nil, nil
	pcall(function()
		local ocean = game:GetService("ServerScriptService"):WaitForChild("Ocean", 30)
		Profile = require(ocean:WaitForChild("Profile", 30))
		Store = require(ocean:WaitForChild("Store", 30))
	end)
	local job = game.JobId
	-- claim the job (or carry on where another server stopped)
	local cursor, claimed = nil, false
	pcall(function()
		meta:UpdateAsync(BACKFILL_KEY, function(old)
			old = type(old) == "table" and old or {}
			if old.done then
				return nil
			end
			if old.job and old.job ~= job and os.time() - (old.at or 0) < 300 then
				return nil -- another server is on it
			end
			cursor = old.cursor
			claimed = true
			return { job = job, at = os.time(), cursor = old.cursor, count = old.count or 0 }
		end)
	end)
	if not claimed then
		return
	end
	local count = 0
	while true do
		waitBudget(Enum.DataStoreRequestType.ListAsync, 2)
		local okL, pages = pcall(profiles.ListKeysAsync, profiles, "u_", 50, cursor)
		if not okL or not pages then
			task.wait(30)
			continue
		end
		for _, item in ipairs(pages:GetCurrentPage()) do
			local uid = tonumber(string.match(item.KeyName, "^u_(%d+)$"))
			if uid then
				waitBudget(Enum.DataStoreRequestType.GetAsync, 5)
				local okG, doc = pcall(profiles.GetAsync, profiles, item.KeyName)
				if okG and type(doc) == "table" and type(doc.data) == "table" then
					local depth = tonumber(doc.data.bestLanded)
					if depth and depth == depth and depth > (best.depth[uid] or 0) then
						best.depth[uid] = math.floor(math.clamp(depth, 0, 9e15))
					end
					-- $/s needs a profile of this build's schema
					if Profile and Store and tonumber(doc.version) == Store.VERSION then
						local okR, live = pcall(Profile.restore, doc.data, os.time())
						if okR and type(live) == "table" then
							local okT, rate = pcall(Profile.totalRate, live)
							if okT and type(rate) == "string" then
								local s = rateScore(rate)
								if s > (best.rate[uid] or 0) then
									best.rate[uid] = s
								end
							end
						end
					end
					waitBudget(Enum.DataStoreRequestType.UpdateAsync, 10)
					write(uid)
					if not Players:GetPlayerByUserId(uid) then
						-- not here: keep the server's own table small
						best.depth[uid], best.rate[uid] = nil, nil
					end
					count += 1
				end
			end
		end
		local finished = pages.IsFinished
		local nextCursor = nil
		if not finished then
			pcall(function()
				nextCursor = pages.Cursor
			end)
			finished = nextCursor == nil or nextCursor == ""
		end
		cursor = nextCursor
		pcall(function()
			meta:UpdateAsync(BACKFILL_KEY, function(old)
				old = type(old) == "table" and old or {}
				return { job = job, at = os.time(), cursor = cursor, count = (old.count or 0) + count, done = finished or nil }
			end)
		end)
		count = 0
		if finished then
			break
		end
	end
	refresh()
end
task.delay(20, function()
	local ok, err = pcall(backfill)
	if not ok then
		warn("[Leaderboards] backfill stopped: " .. tostring(err))
	end
end)

-- a first look sooner after somebody joins (their numbers arrive with the first Snapshot)
Players.PlayerAdded:Connect(function(player)
	task.delay(12, function()
		if player.Parent then
			readLive(player)
			refresh()
		end
	end)
end)
