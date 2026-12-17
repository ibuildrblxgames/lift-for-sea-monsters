--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanGuide.GuideRuntime (client). The guide's look: up to two chevron
-- paths on the floor (8 chevrons x 2 arms each), a floating label at each target and one small hint
-- line. Every instance is made ONCE (pooled) the first time it is needed and only moved / faded
-- afterwards: nothing is created per frame. Everything lives under the folder the caller gives
-- (the client's own Camera: never replicated, never seen by another player) and one ScreenGui.
--
--   local R = Runtime.new({ parent = Instance, guiParent = Instance | nil,
--                           heightAt = function(x, z) -> y | nil, hintY = number? })
--   R:set(list)        list = { { key, pos = Vector3 (floor point of the target), label, color,
--                       labelHeight } ... } (at most Runtime.SLOTS; same keys = no rebuild)
--   R:setHint(text | nil)
--   R:setVisible(bool) everything shown / hidden at once (the screens, the shows)
--   R:update(dt, rootPos | nil, calm)   one frame: chevrons follow the player and slide (calm: static)
--   R:destroy()
--   R.created          instances made so far (a test reads it: it must stop growing)

local Path = require(script.Parent:WaitForChild("GuidePath"))

local Runtime = {}
Runtime.__index = Runtime
Runtime.SLOTS = 2
Runtime.REPATH_MOVE = 0.4 -- studs the player moves before the floor is sampled again
Runtime.REPATH_EVERY = 0.6 -- seconds: sample again anyway
Runtime.SPEED = 0.55 -- conveyor cycles per second (one SPACING per cycle)
Runtime.BASE_T = 0.04 -- chevron transparency when fully shown

local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(12, 22, 58)
local TITLE = Enum.Font.FredokaOne

local function make(rt, class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	o.Parent = parent
	rt.created += 1
	return o
end

function Runtime.new(opts)
	local self = setmetatable({}, Runtime)
	self.created = 0
	self.parent = opts.parent
	self.guiParent = opts.guiParent
	self.heightAt = opts.heightAt
	self.hintY = opts.hintY or 0.17
	self.visible = true
	self.t = 0
	self.slots = {}
	self.list = {}
	self.hintText = nil
	self.folder = make(self, "Folder", { Name = "OceanGuide" }, self.parent)
	return self
end

-- one slot: chevron arms + a label anchor, built on first use
function Runtime:_slot(i)
	local slot = self.slots[i]
	if slot then
		return slot
	end
	slot = { arms = {}, key = nil, samples = nil, sampledFrom = nil, sampledAt = -1, color = WHITE }
	local group = make(self, "Folder", { Name = "Path" .. i }, self.folder)
	for c = 1, Path.MAX * 2 do
		slot.arms[c] = make(self, "Part", {
			Name = "Chevron",
			Anchored = true,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
			Locked = true,
			Material = Enum.Material.Neon,
			Size = Path.ARM,
			Transparency = 1,
			TopSurface = Enum.SurfaceType.Smooth,
			BottomSurface = Enum.SurfaceType.Smooth,
		}, group)
	end
	local anchor = make(self, "Part", {
		Name = "LabelAnchor",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Locked = true,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
	}, group)
	local bb = make(self, "BillboardGui", {
		Name = "Label",
		Size = UDim2.fromOffset(176, 64),
		AlwaysOnTop = true,
		LightInfluence = 0,
		MaxDistance = 220,
		ResetOnSpawn = false,
		Enabled = false,
		Adornee = anchor,
	}, anchor)
	local pill = make(self, "Frame", {
		Name = "Pill",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromScale(1, 0.7),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
	}, bb)
	make(self, "UICorner", { CornerRadius = UDim.new(0.5, 0) }, pill)
	make(self, "UIStroke", { Color = INK, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, pill)
	slot.gradient = make(self, "UIGradient", { Rotation = 90 }, pill)
	slot.text = make(self, "TextLabel", {
		Name = "Text",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Font = TITLE,
		Text = "",
		TextColor3 = WHITE,
		TextScaled = true,
	}, pill)
	make(self, "UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
		PaddingTop = UDim.new(0, 5),
		PaddingBottom = UDim.new(0, 5),
	}, slot.text)
	make(self, "UIStroke", { Color = INK, Thickness = 2.5 }, slot.text)
	slot.pointer = make(self, "TextLabel", {
		Name = "Pointer",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.64),
		Size = UDim2.fromScale(0.22, 0.36),
		BackgroundTransparency = 1,
		Font = TITLE,
		Text = "\u{25BC}",
		TextScaled = true,
		TextColor3 = WHITE,
	}, bb)
	make(self, "UIStroke", { Color = INK, Thickness = 2.5 }, slot.pointer)
	slot.anchor, slot.billboard = anchor, bb
	self.slots[i] = slot
	return slot
end

local function lighter(c, u)
	return c:Lerp(WHITE, u)
end

function Runtime:set(list)
	list = list or {}
	self.list = list
	for i = 1, Runtime.SLOTS do
		local want = list[i]
		local slot = want and self:_slot(i) or self.slots[i]
		if slot then
			if want then
				if slot.key ~= want.key then
					slot.key = want.key
					slot.samples = nil
					slot.sampledAt = -1
					slot.color = want.color or WHITE
					slot.text.Text = want.label or ""
					slot.gradient.Color = ColorSequence.new(lighter(slot.color, 0.35), slot.color)
					slot.pointer.TextColor3 = slot.color
					for _, arm in ipairs(slot.arms) do
						arm.Color = slot.color
					end
				end
				slot.pos = want.pos
				slot.labelHeight = want.labelHeight or 7.5
				slot.anchor.CFrame = CFrame.new(want.pos)
				slot.billboard.StudsOffsetWorldSpace = Vector3.new(0, slot.labelHeight, 0)
				slot.billboard.Enabled = self.visible
			else
				slot.key = nil
				slot.pos = nil
				slot.billboard.Enabled = false
				for _, arm in ipairs(slot.arms) do
					arm.Transparency = 1
				end
			end
		end
	end
end

function Runtime:setHint(text)
	if text == self.hintText then
		return
	end
	self.hintText = text
	if text and not self.hint and self.guiParent then
		local gui = make(self, "ScreenGui", {
			Name = "OceanGuide",
			ResetOnSpawn = false,
			IgnoreGuiInset = true,
			DisplayOrder = 9, -- under the HUD (10) and every screen
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		}, self.guiParent)
		local frame = make(self, "Frame", {
			Name = "Hint",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, self.hintY),
			Size = UDim2.new(0.62, 0, 0.045, 0),
			BackgroundColor3 = INK,
			BackgroundTransparency = 0.22,
			BorderSizePixel = 0,
		}, gui)
		make(self, "UISizeConstraint", { MaxSize = Vector2.new(520, 40), MinSize = Vector2.new(220, 26) }, frame)
		make(self, "UICorner", { CornerRadius = UDim.new(0.5, 0) }, frame)
		make(self, "UIStroke", { Color = WHITE, Transparency = 0.6, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, frame)
		local label = make(self, "TextLabel", {
			Name = "Text",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Font = TITLE,
			TextColor3 = WHITE,
			TextScaled = true,
			Text = "",
		}, frame)
		make(self, "UIPadding", {
			PaddingLeft = UDim.new(0, 14),
			PaddingRight = UDim.new(0, 14),
			PaddingTop = UDim.new(0, 4),
			PaddingBottom = UDim.new(0, 4),
		}, label)
		make(self, "UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 11 }, label)
		self.hint, self.hintLabel = gui, label
	end
	if self.hint then
		self.hintLabel.Text = text or ""
		self.hint.Enabled = self.visible and text ~= nil
	end
end

function Runtime:setVisible(on)
	on = on == true
	if on == self.visible then
		return
	end
	self.visible = on
	for i = 1, Runtime.SLOTS do
		local slot = self.slots[i]
		if slot then
			slot.billboard.Enabled = on and slot.key ~= nil
			if not on then
				for _, arm in ipairs(slot.arms) do
					arm.Transparency = 1
				end
			end
		end
	end
	if self.hint then
		self.hint.Enabled = on and self.hintText ~= nil
	end
end

-- floor height under (x, z): the caller's probe, else the target's floor
function Runtime:_sample(slot, from, now)
	local moved = slot.sampledFrom == nil or (slot.sampledFrom - from).Magnitude > Runtime.REPATH_MOVE
	if slot.samples and not moved and now - slot.sampledAt < Runtime.REPATH_EVERY then
		return
	end
	local probe = self.heightAt
	local fallback = slot.pos.Y
	slot.samples = Path.samples(from, slot.pos, function(x, z)
		local y = probe and probe(x, z)
		return type(y) == "number" and y or fallback
	end)
	slot.sampledFrom = from
	slot.sampledAt = now
end

local partsBuf, cfsBuf = {}, {}

function Runtime:update(dt, rootPos, calm)
	self.t += math.max(0, dt or 0)
	if not self.visible then
		return
	end
	local phase = self.t * Runtime.SPEED
	local n = 0
	table.clear(partsBuf)
	table.clear(cfsBuf)
	for i = 1, Runtime.SLOTS do
		local slot = self.slots[i]
		if slot and slot.key then
			-- the label bobs gently (static when calm)
			local bob = calm and 0 or math.sin(self.t * 2.4 + i) * 0.22
			slot.billboard.StudsOffsetWorldSpace = Vector3.new(0, slot.labelHeight + bob, 0)
			local list, dir = {}, nil
			if rootPos then
				-- the feet: the root projected to the floor (the samples give the floor height)
				local from = Vector3.new(rootPos.X, slot.pos.Y, rootPos.Z)
				self:_sample(slot, from, self.t)
				list, dir = Path.layout(from, slot.pos, phase, calm)
			end
			for c = 1, Path.MAX do
				local left, right = slot.arms[c * 2 - 1], slot.arms[c * 2]
				local item = list[c]
				if item and item.alpha > 0.01 then
					local y = Path.heightAt(slot.samples, item.s, slot.pos.Y)
					local l, r = Path.chevron(item.pos, dir, y)
					n += 1
					partsBuf[n], cfsBuf[n] = left, l
					n += 1
					partsBuf[n], cfsBuf[n] = right, r
					local tr = 1 - item.alpha * (1 - Runtime.BASE_T)
					left.Transparency, right.Transparency = tr, tr
					if not calm then
						-- a soft bright band that runs toward the target with the conveyor
						local w = 0.5 + 0.5 * math.sin((phase - (c - 1) * 0.18) * math.pi * 2)
						local col = lighter(slot.color, 0.28 * w)
						left.Color, right.Color = col, col
					elseif left.Color ~= slot.color then
						left.Color, right.Color = slot.color, slot.color
					end
				else
					left.Transparency, right.Transparency = 1, 1
				end
			end
		end
	end
	if n > 0 then
		local ok = pcall(workspace.BulkMoveTo, workspace, partsBuf, cfsBuf, Enum.BulkMoveMode.FireCFrameChanged)
		if not ok then
			for k = 1, n do
				partsBuf[k].CFrame = cfsBuf[k]
			end
		end
	end
end

function Runtime:destroy()
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
	if self.hint then
		self.hint:Destroy()
		self.hint = nil
	end
	self.slots = {}
	self.list = {}
end

return Runtime
