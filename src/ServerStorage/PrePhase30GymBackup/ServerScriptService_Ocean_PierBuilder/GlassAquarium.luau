--!nonstrict
-- LIFT THE OCEAN! / PierBuilder.GlassAquarium (server, phase 23). Kept apart from PierBuilder only
-- because of Roblox's 200,000-character script limit: PierBuilder requires it with its own
-- helpers and palette (K) when Config.layout.aquariumStyle == "glass".
-- (phase 23) THE GLASS AQUARIUM (Config.layout.aquariumStyle == "glass"; the owner's try-out): a
-- walk-in glass room ON the plot instead of the tank under the glass floor. The water
-- (Config.layout.glass.water) fills the room; a dry glass tunnel (glass.tunnel = its outer glass,
-- glass.walk = the walkway inside) runs from the open mouth behind the gate to a closed end near
-- the back, so a player walks in under and among the creatures. They live in the water above the
-- tunnel (Config.layout.tank: the territories and the habitat scale) and swim all round it
-- (TankSwim / TankLife keep them out of the tunnel). The feeding hatch is a hole in the glass lid
-- (Config.layout.hatch). Same contract as the classic tank: Aquarium (attribute Style = "glass",
-- PrimaryPart Water), Aquarium.Plates.Plate<i> (on the room's front, over the mouth),
-- Aquarium.Medallion.Face, Aquarium.Hatch.Cover, the landmark parts TankLife weaves between
-- (WreckHull, Chest, Clam, Column, ColumnFallen, Rock, Coral) and the Exhibits folder. The glass
-- panes never collide (so they never push the camera); invisible Collider parts keep players out
-- of the water and inside the tunnel.
----------------------------------------------------------------------------------------
return function(pier, K)
	local newModel, GLASS, HATCH, rgb, FENCE_LOOK, MAT, box, mk, pole, ball, V3, CF, ANG, PI, AXIS_Y, AXIS_Z, WHITE, TOP, pointLight, AQUA, ROCK, ROCK_DARK, PINK_A, PINK_B, PINK_C, WOOD_DARK, GOLD, CREAM, tube, disc, starfish, WEED_DARK, ghost, emitter, BRASS, PLOT, PLATE_COUNT, PLATE_PITCH, folder, Config, plateHome, PLATE_OFF, surfaceGui, label, NAVY_DARK, FONT_BIG, ORANGE, faceText =
		K.newModel, K.GLASS, K.HATCH, K.rgb, K.FENCE_LOOK, K.MAT, K.box, K.mk, K.pole, K.ball, K.V3, K.CF, K.ANG, K.PI, K.AXIS_Y, K.AXIS_Z, K.WHITE, K.TOP, K.pointLight, K.AQUA, K.ROCK, K.ROCK_DARK, K.PINK_A, K.PINK_B, K.PINK_C, K.WOOD_DARK, K.GOLD, K.CREAM, K.tube, K.disc, K.starfish, K.WEED_DARK, K.ghost, K.emitter, K.BRASS, K.PLOT, K.PLATE_COUNT, K.PLATE_PITCH, K.folder, K.Config, K.plateHome, K.PLATE_OFF, K.surfaceGui, K.label, K.NAVY_DARK, K.FONT_BIG, K.ORANGE, K.faceText
	local aq = newModel(pier, "Aquarium")
	aq:SetAttribute("Style", "glass")
	local Wv, Tv = GLASS.water, GLASS.tunnel
	local G = 0.4 -- glass thickness
	local x0, x1 = Wv.center.X - Wv.size.X * 0.5, Wv.center.X + Wv.size.X * 0.5
	local y0, y1 = Wv.center.Y - Wv.size.Y * 0.5, Wv.center.Y + Wv.size.Y * 0.5
	local z0, z1 = Wv.center.Z - Wv.size.Z * 0.5, Wv.center.Z + Wv.size.Z * 0.5
	local tx0, tx1 = Tv.center.X - Tv.size.X * 0.5, Tv.center.X + Tv.size.X * 0.5
	local ty1 = Tv.center.Y + Tv.size.Y * 0.5
	local tz0, tz1 = Tv.center.Z - Tv.size.Z * 0.5, Tv.center.Z + Tv.size.Z * 0.5
	local lidY = tonumber(GLASS.lidY) or (y1 + 0.6)
	local fz, bz = z0 - G, z1 + G -- outer front / back faces
	local ox0, ox1 = x0 - G, x1 + G
	local hc, hr = HATCH.center, HATCH.radius
	-- (the owner: "a little bright ... like a glow, you can't really see the fish") the glass keeps its
	-- blue but is clearer and less milky, so it no longer frosts over the creatures
	local GLASS_TINT = rgb(168, 218, 242)
	local TRIM, TRIM2 = FENCE_LOOK.post, FENCE_LOOK.cap
	local SAND_BED = rgb(204, 170, 112)
	local function span(name, xa, xb, ya, yb, za, zb, color, material)
		return box(aq, name, xb - xa, yb - ya, zb - za, (xa + xb) * 0.5, (ya + yb) * 0.5, (za + zb) * 0.5, color, material)
	end
	-- (phase 24) SmoothPlastic, not the Glass material: Roblox does not draw transparent parts (the
	-- water) behind Glass-material parts, which made the fish look like they swam in clear air
	local function pane(name, xa, xb, ya, yb, za, zb)
		local p = span(name, xa, xb, ya, yb, za, zb, GLASS_TINT, MAT.SmoothPlastic)
		p.Transparency = 0.9
		p.Reflectance = 0.02
		p.CastShadow = false
		return p
	end
	local function collider(xa, xb, ya, yb, za, zb)
		local p = box(aq, "Collider", xb - xa, yb - ya, zb - za, (xa + xb) * 0.5, (ya + yb) * 0.5, (za + zb) * 0.5, WHITE, nil, true)
		p.Transparency = 1
		p.CastShadow = false
		return p
	end
	local function trim(name, xa, xb, ya, yb, za, zb, color)
		local p = span(name, xa, xb, ya, yb, za, zb, color or TRIM, MAT.Wood)
		p.CastShadow = false
		return p
	end

	-- the water: four blocks round the tunnel (never inside it), a lighter skin under the lid -------
	-- (phase 24, the owner: "looks like they are swimming in clear air"): a clear aqua tint that
	-- deepens toward the bed (the lower blocks are bluer and denser than the upper one), never murky
	local function water(name, xa, xb, ya, yb, za, zb, color, alpha)
		local p = span(name, xa, xb, ya, yb, za, zb, color)
		p.Transparency = alpha
		p.CastShadow = false
		return p
	end
	-- (AQUAQA24) denser and more saturated so it reads as water, not air: ocean teal up top, a deeper
	-- blue round the tunnel and the bed; the skin sits just under the water's top (no z-fight)
	local UPPER, LOWER = rgb(34, 132, 200), rgb(26, 112, 186) -- (phase 26) clearer water so fish read on phones
	aq.PrimaryPart = water("Water", x0, x1, ty1, y1, z0, z1, UPPER, 0.76)
	water("WaterL", x0, tx0, y0, ty1, z0, z1, LOWER, 0.72)
	water("WaterR", tx1, x1, y0, ty1, z0, z1, LOWER, 0.72)
	water("WaterBack", tx0, tx1, y0, ty1, tz1, z1, LOWER, 0.72)
	local skin = span("Surface", x0 + 0.05, x1 - 0.05, y1 - 0.11, y1 - 0.05, z0 + 0.05, z1 - 0.05, rgb(56, 170, 222), MAT.SmoothPlastic)
	skin.Transparency = 0.78
	skin.Reflectance = 0.06
	skin.CastShadow = false
	-- (AQUAQA24) depth: one-sided deep-blue veils just inside the walls (each facing into the room)
	-- and over the sand (facing up). A SurfaceGui is drawn only from the side it faces, so a veil is
	-- always BEHIND the creatures, whichever way the room is seen: the water reads deep and darkens
	-- toward the bed without dimming what swims in front of it
	local function veil(name, xa, xb, ya, yb, za, zb, face, color, alpha)
		local p = span(name, xa, xb, ya, yb, za, zb, color, MAT.SmoothPlastic)
		p.Transparency = 1
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		local g = Instance.new("SurfaceGui")
		g.Name = "Veil"
		g.Face = face
		g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		g.PixelsPerStud = 4
		g.LightInfluence = 0.25
		local f = Instance.new("Frame")
		f.Size = UDim2.fromScale(1, 1)
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		f.BackgroundTransparency = alpha
		f.Parent = g
		g.Parent = p
		return p
	end
	do
		local NID, DEEP, BED = Enum.NormalId, rgb(4, 44, 104), rgb(6, 60, 128)
		local vy = y1 - 0.12
		veil("Depth", x0 + 0.06, x0 + 0.08, y0, vy, z0, z1, NID.Right, DEEP, 0.86)
		veil("Depth", x1 - 0.08, x1 - 0.06, y0, vy, z0, z1, NID.Left, DEEP, 0.86)
		veil("Depth", x0, x1, y0, vy, z1 - 0.08, z1 - 0.06, NID.Front, DEEP, 0.86)
		veil("Depth", x0, tx0, y0, vy, z0 + 0.06, z0 + 0.08, NID.Back, DEEP, 0.86)
		veil("Depth", tx1, x1, y0, vy, z0 + 0.06, z0 + 0.08, NID.Back, DEEP, 0.86)
		veil("Depth", tx0, tx1, ty1, vy, z0 + 0.06, z0 + 0.08, NID.Back, DEEP, 0.86)
		veil("DepthBed", x0 + 0.08, tx0 - 0.2, y0 + 0.12, y0 + 0.14, z0 + 0.08, z1 - 0.08, NID.Top, BED, 0.86)
		veil("DepthBed", tx1 + 0.2, x1 - 0.08, y0 + 0.12, y0 + 0.14, z0 + 0.08, z1 - 0.08, NID.Top, BED, 0.86)
		veil("DepthBed", tx0 - 0.2, tx1 + 0.2, y0 + 0.12, y0 + 0.14, tz1 + 0.2, z1 - 0.08, NID.Top, BED, 0.86)
	end
	-- (phase 24) where everything is, in world space, for the client (TankBubbles and others)
	do
		local water0 = aq.PrimaryPart
		local off = water0.Position - V3((x0 + x1) * 0.5, (ty1 + y1) * 0.5, (z0 + z1) * 0.5)
		local function boxAttr(name, xa, xb, ya, yb, za, zb)
			aq:SetAttribute(name .. "CF", CF(V3((xa + xb) * 0.5, (ya + yb) * 0.5, (za + zb) * 0.5) + off))
			aq:SetAttribute(name .. "Size", V3(xb - xa, yb - ya, zb - za))
		end
		local Kv = GLASS.walk
		boxAttr("Water", x0, x1, y0, y1, z0, z1)
		boxAttr("Tunnel", tx0, tx1, TOP, ty1, tz0, tz1)
		if Kv then
			boxAttr("Walk", Kv.center.X - Kv.size.X * 0.5, Kv.center.X + Kv.size.X * 0.5, Kv.center.Y - Kv.size.Y * 0.5, Kv.center.Y + Kv.size.Y * 0.5, Kv.center.Z - Kv.size.Z * 0.5, Kv.center.Z + Kv.size.Z * 0.5)
		end
		aq:SetAttribute("HatchCF", CF(V3(hc.X, lidY, hc.Z) + off))
		aq:SetAttribute("SurfaceY", y1 + off.Y)
		aq:SetAttribute("BedY", y0 + off.Y)
	end
	-- the sand bed of the two wings and the strip behind the tunnel's end
	span("Sand", x0, tx0, TOP, y0, z0, z1, SAND_BED, MAT.Sand).CastShadow = false
	span("Sand", tx1, x1, TOP, y0, z0, z1, SAND_BED, MAT.Sand).CastShadow = false
	span("Sand", tx0, tx1, TOP, y0, tz1, z1, SAND_BED, MAT.Sand).CastShadow = false

	-- glass: four walls (the front open at the tunnel's mouth), the lid with the feeding hatch -------
	pane("Glass", ox0, x0, TOP, lidY - G, fz, bz) -- (AQUAQA24) under the lid, not through it
	pane("Glass", x1, ox1, TOP, lidY - G, fz, bz)
	local backPane = pane("Glass", x0, x1, TOP, lidY - G, z1, bz)
	backPane.Color = rgb(24, 96, 168) -- (phase 24) a deeper blue behind the water: depth
	backPane.Transparency = 0.62
	pane("Glass", x0, tx0, TOP, lidY - G, fz, z0)
	pane("Glass", tx1, x1, TOP, lidY - G, fz, z0)
	pane("Glass", tx0, tx1, ty1, lidY - G, fz, z0)
	pane("Lid", ox0, ox1, lidY - G, lidY, fz, hc.Z - hr)
	pane("Lid", ox0, ox1, lidY - G, lidY, hc.Z + hr, bz)
	pane("Lid", ox0, hc.X - hr, lidY - G, lidY, hc.Z - hr, hc.Z + hr)
	pane("Lid", hc.X + hr, ox1, lidY - G, lidY, hc.Z - hr, hc.Z + hr)
	-- the tunnel: two walls, the roof, the end wall
	for _, p in ipairs({
		pane("Tunnel", tx0, tx0 + G, TOP, ty1 - G, tz0, tz1 - G),
		pane("Tunnel", tx1 - G, tx1, TOP, ty1 - G, tz0, tz1 - G),
		pane("Tunnel", tx0, tx1, ty1 - G, ty1, tz0, tz1),
		pane("Tunnel", tx0 + G, tx1 - G, TOP, ty1 - G, tz1 - G, tz1),
	}) do
		p.Transparency = 0.88 -- a touch of blue round whoever walks in
		p.Color = rgb(170, 220, 244)
	end

	-- colliders (invisible): out of the water from outside, inside the walls from the tunnel -------
	collider(ox0 - 0.4, tx0, TOP, lidY + 0.5, fz - 0.2, z0 + 0.8) -- front, left of the mouth
	collider(tx1, ox1 + 0.4, TOP, lidY + 0.5, fz - 0.2, z0 + 0.8) -- front, right of the mouth
	collider(tx0, tx1, ty1, lidY + 0.5, fz - 0.2, z0 + 0.8) -- over the mouth
	collider(ox0 - 0.4, x0 + 0.8, TOP, lidY + 0.5, fz, bz + 0.4) -- left side
	collider(x1 - 0.8, ox1 + 0.4, TOP, lidY + 0.5, fz, bz + 0.4) -- right side
	collider(ox0, ox1, TOP, lidY + 0.5, z1 - 0.8, bz + 0.4) -- back
	collider(ox0, ox1, lidY - G, lidY + 0.6, fz, bz) -- lid
	collider(tx0 - 0.8, tx0 + G, TOP, ty1, tz0, tz1) -- tunnel, left wall
	collider(tx1 - G, tx1 + 0.8, TOP, ty1, tz0, tz1) -- tunnel, right wall
	collider(tx0 - 0.8, tx1 + 0.8, ty1 - G, ty1 + 0.8, tz0, tz1) -- tunnel roof
	collider(tx0, tx1, TOP, ty1, tz1 - G, tz1 + 0.8) -- tunnel end

	-- frame (phase 24, the owner: "not the same color as the sand ... a bit thinner, like a glass
	-- border"): slim aqua glass edges (thick glass seen edge-on) on every corner, round the lid and
	-- the tunnel's mouth and ribs, with small brass caps at the corners (AQUAQA24: teal stone plinth)
	local EDGE = rgb(58, 196, 224)
	local CAP = BRASS -- (AQUAQA24) small brass caps, no navy on the glass
	local function edge(name, xa, xb, ya, yb, za, zb)
		-- (AQUAQA24) SmoothPlastic: the Glass material hides the water behind it
		local p = span(name, xa, xb, ya, yb, za, zb, EDGE, MAT.SmoothPlastic)
		p.Transparency = 0.34
		p.Reflectance = 0.2
		p.CastShadow = false
		return p
	end
	local function cap(x, y, z, s)
		local p = span("Cap", x - s, x + s, y - s, y + s, z - s, z + s, CAP, MAT.Metal)
		p.CastShadow = false
		return p
	end
	local P = 0.35
	for _, cx in ipairs({ ox0, ox1 }) do
		for _, cz in ipairs({ fz, bz }) do
			edge("Frame", cx - P * 0.5, cx + P * 0.5, TOP + 0.5, lidY - 0.06, cz - P * 0.5, cz + P * 0.5) -- (AQUAQA24) ends in the cap
			cap(cx, lidY + 0.1, cz, 0.26)
			cap(cx, TOP + 0.25, cz, 0.26)
		end
	end
	edge("Frame", ox0 - 0.02, ox1 + 0.02, lidY - 0.05, lidY + 0.15, fz - P * 0.5, fz + P * 0.5)
	edge("Frame", ox0 - 0.02, ox1 + 0.02, lidY - 0.05, lidY + 0.15, bz - P * 0.5, bz + P * 0.5)
	edge("Frame", ox0 - P * 0.5, ox0 + P * 0.5, lidY - 0.04, lidY + 0.14, fz + P * 0.5 - 0.03, bz - P * 0.5 + 0.03)
	edge("Frame", ox1 - P * 0.5, ox1 + P * 0.5, lidY - 0.04, lidY + 0.14, fz + P * 0.5 - 0.03, bz - P * 0.5 + 0.03)
	-- (AQUAQA24) the plinth in a deep teal-blue stone (not cream), its ends proud of the side glass
	for _, pl in ipairs({ { ox0 - 0.04, tx0 - 0.4 }, { tx1 + 0.4, ox1 + 0.04 } }) do
		span("Plinth", pl[1], pl[2], TOP, TOP + 0.6, fz - 0.4, fz + 0.1, rgb(38, 106, 130), MAT.Slate).CastShadow = false
	end
	-- the mouth: two slim posts under a lintel, brass caps on the lintel's ends (nothing coplanar)
	edge("Mouth", tx0 - 0.3, tx0, TOP, ty1 - 0.15, fz - 0.32, fz - 0.02)
	edge("Mouth", tx1, tx1 + 0.3, TOP, ty1 - 0.15, fz - 0.32, fz - 0.02)
	edge("Mouth", tx0 - 0.3, tx1 + 0.3, ty1 - 0.15, ty1 + 0.15, fz - 0.33, fz - 0.01)
	cap(tx0 - 0.15, ty1, fz - 0.15, 0.22)
	cap(tx1 + 0.15, ty1, fz - 0.15, 0.22)
	-- ribs round the tunnel (in the water, outside its glass), the outer two with a soft light
	local ribs = 3
	for i = 1, ribs do
		local z = tz0 + (tz1 - tz0) * i / (ribs + 1)
		edge("Rib", tx0 - 0.14, tx0 - 0.02, TOP, ty1 + 0.08, z - 0.08, z + 0.08) -- (AQUAQA24) off the water's faces
		edge("Rib", tx1 + 0.02, tx1 + 0.14, TOP, ty1 + 0.08, z - 0.08, z + 0.08)
		local beam = edge("Rib", tx0 - 0.15, tx1 + 0.15, ty1 + 0.02, ty1 + 0.14, z - 0.09, z + 0.09)
		if i ~= 2 then
			pointLight(beam, rgb(150, 226, 255), 0.7, 14)
		end
	end
	-- two thin guide lines along the walkway floor
	for s = -1, 1, 2 do
		local line = box(aq, "Guide", 0.12, 0.03, tz1 - G - tz0 - 1, tx0 + G + 0.35 + (s > 0 and (tx1 - tx0 - 2 * G - 0.7) or 0), TOP + 0.016, (tz0 + tz1 - G) * 0.5, AQUA, MAT.Neon)
		line.Transparency = 0.35
		line.CastShadow = false
	end

	-- dressing on the sand of the wings (the landmarks TankLife's weavers slalom round) ------------
	local function bed(x, z, dy)
		return V3(x, y0 + (dy or 0), z)
	end
	local function vivid(color)
		local hue, sat = color:ToHSV()
		return Color3.fromHSV(hue, math.max(sat, 0.78), 1)
	end
	local function coral(x, z, h, colA, colB)
		colA, colB = vivid(colA), vivid(colB)
		local stems = { { 0, 0, 1 }, { 1.0, 0.6, 0.7 }, { -0.9, 0.7, 0.55 }, { 0.2, -0.9, 0.42 } }
		for i, st in ipairs(stems) do
			local col = (i % 2 == 1) and colA or colB
			local top = y0 + math.max(0.5, (h - 0.6) * st[3])
			pole(aq, "Coral", x + st[1], y0 - 0.2, top, z + st[2], 0.75, col).CastShadow = false
			ball(aq, "CoralTip", 1.2, V3(x + st[1], top, z + st[2]), col)
		end
	end
	local function kelp(x, z, h, alongX)
		local segs = math.max(3, math.floor(h / 2.4 + 0.5))
		local seg = h / segs
		local p = bed(x, z, -0.1)
		for i = 1, segs do
			local tilt = 0.22 * math.sin(i * 1.1 + x * 0.7 + z * 0.5)
			local w = 0.9 - 0.5 * i / segs
			local off = alongX and V3(math.sin(tilt) * seg, math.cos(tilt) * seg, 0) or V3(0, math.cos(tilt) * seg, math.sin(tilt) * seg)
			local nxt = p + off
			local blade = mk(aq, "Kelp", "Block", alongX and V3(w, seg + 0.12, (i % 2 == 0) and 0.18 or 0.15) or V3((i % 2 == 0) and 0.18 or 0.15, seg + 0.12, w),
				CF((p + nxt) * 0.5) * (alongX and ANG(0, 0, -tilt) or ANG(tilt, 0, 0)), (i % 2 == 0) and rgb(150, 206, 70) or rgb(96, 166, 52))
			blade.CastShadow = false
			p = nxt
		end
	end
	local VIOLET, PEACH = rgb(186, 124, 238), rgb(255, 170, 96)
	local wl, wr = (x0 + tx0) * 0.5, (tx1 + x1) * 0.5 -- the middle of each wing
	-- rock piles in the four corners
	for _, r in ipairs({
		{ x0 + 1.6, z0 + 1.6, 3.6, 1 }, { x0 + 3.6, z0 + 1.2, 2.4, 2 }, { x1 - 1.6, z0 + 1.6, 3.4, 2 },
		{ x0 + 1.6, z1 - 1.6, 3.8, 2 }, { x1 - 1.6, z1 - 1.6, 4.0, 1 }, { x1 - 3.8, z1 - 1.2, 2.4, 1 },
	}) do
		ball(aq, "Rock", r[3], bed(r[1], r[2], r[3] * 0.28), (r[4] == 1) and ROCK or ROCK_DARK, MAT.Slate)
	end
	coral(wl - 2.5, z0 + 7.5, 4.2, PINK_A, PEACH)
	coral(wr + 2.8, z0 + 10.5, 3.6, VIOLET, PINK_B)
	coral(wl + 2.2, z1 - 8, 2.6, PEACH, PINK_C)
	coral(wr - 1.5, z1 - 5, 4.6, PINK_C, PEACH)
	coral(0, z1 - 1.6, 2.2, PINK_B, VIOLET)
	-- tall kelp against the side walls and the back wall
	for i, dz in ipairs({ 2.5, 8.5, 14.5, 20.5 }) do
		kelp(x0 + 0.5, z0 + dz, 9 + (i * 37 % 5), false)
		kelp(x1 - 0.5, z0 + dz + 2.2, 8 + (i * 53 % 5), false)
	end
	for i, dx in ipairs({ -10, 7.5 }) do
		kelp(dx, z1 - 0.5, 10 + i, true)
	end
	-- treasure chest (right wing), lid open, gold glowing
	local chest = CF(bed(wr, z0 + 5, 0.75)) * ANG(0, 0.5, 0)
	mk(aq, "Chest", "Block", V3(2.9, 1.5, 1.9), chest, WOOD_DARK, MAT.WoodPlanks)
	mk(aq, "ChestLid", "Block", V3(2.9, 0.5, 1.9), chest * CF(0, 0.75, 0.95) * ANG(1.05, 0, 0) * CF(0, 0.25, -0.95), WOOD_DARK, MAT.WoodPlanks)
	local gold = ball(aq, "ChestGold", 1.7, chest * V3(0, 0.6, 0), GOLD, MAT.Neon)
	pointLight(gold, rgb(255, 214, 110), 1.2, 12)
	-- little wreck (left wing), bow down in the sand
	local wreck = CF(bed(wl, z1 - 9.5, 0.9)) * ANG(0, PI / 2 + 0.3, 0.14)
	local hullA, hullB = rgb(120, 82, 56), rgb(92, 62, 44)
	mk(aq, "WreckHull", "Block", V3(6.6, 1.5, 2.6), wreck, hullA, MAT.WoodPlanks)
	mk(aq, "WreckBow", "Block", V3(1.85, 1.5, 1.85), wreck * CF(3.3, 0, 0) * ANG(0, PI / 4, 0), hullA, MAT.WoodPlanks)
	mk(aq, "WreckStern", "Block", V3(1.9, 0.7, 2.7), wreck * CF(-2.4, 0.9, 0), hullB, MAT.WoodPlanks)
	tube(aq, "WreckMast", wreck * V3(0.6, 0.6, 0), wreck * V3(1.2, 3.3, 0.2), 0.4, hullB, MAT.Wood)
	-- broken columns (right wing, back)
	for i, col in ipairs({ { wr + 1.5, z1 - 9, 3.4 }, { wr - 2.2, z1 - 12.5, 1.8 } }) do
		pole(aq, "Column", col[1], y0 - 0.1, y0 + col[3], col[2], 1.3, CREAM, MAT.Marble)
		disc(aq, "ColumnBase", col[1], y0 + 0.15, col[2], 1.9, 0.3, CREAM, MAT.Marble)
		if i == 1 then
			disc(aq, "ColumnCap", col[1], y0 + col[3] + 0.05, col[2], 1.7, 0.24, CREAM, MAT.Marble)
		end
	end
	tube(aq, "ColumnFallen", bed(wr - 3.5, z1 - 6.5, 0.55), bed(wr - 0.8, z1 - 5.2, 0.5), 1.2, CREAM, MAT.Marble)
	-- giant clam with a glowing pearl (left wing, front)
	local clam = CF(bed(wl + 1, z0 + 4.5, 0.3)) * ANG(0, 0.6, 0)
	mk(aq, "Clam", "Cylinder", V3(0.5, 2.6, 2.6), clam * AXIS_Y, PINK_B)
	mk(aq, "ClamLid", "Cylinder", V3(0.4, 2.6, 2.6), clam * CF(0, 0.2, 1.2) * ANG(0.9, 0, 0) * CF(0, 0, -1.2) * CF(0, 0.3, 0) * AXIS_Y, PINK_A)
	local pearl = ball(aq, "Pearl", 1.0, clam * V3(0, 0.7, -0.2), WHITE, MAT.Neon)
	pointLight(pearl, rgb(255, 236, 250), 0.9, 10)
	starfish(aq, CF(bed(wl - 1.5, z0 + 13, 0.46)) * ANG(PI / 2, 0, 0.5), 1.1, PEACH)
	starfish(aq, CF(bed(wr + 1.2, z0 + 15, 0.46)) * ANG(PI / 2, 0, 1.2), 0.9, PINK_A)
	-- glow buds on stalks
	for i, b in ipairs({ { wl + 3, z0 + 9 }, { wr - 3, z0 + 3 }, { wl - 3.5, z1 - 4 }, { wr + 3.5, z1 - 13 } }) do
		local hgt = 0.9 + (i * 17 % 3) * 0.3
		pole(aq, "BudStalk", b[1], y0, y0 + hgt, b[2], 0.16, WEED_DARK).CastShadow = false
		ball(aq, "Bud", 0.5, bed(b[1], b[2], hgt + 0.15), (i % 2 == 0) and AQUA or PINK_A, MAT.Neon)
	end

	-- life and light: bubble columns up the wings, light shafts down through the lid, fill lights ----
	local depth = y1 - y0
	-- (phase 24: the bubbles are the client's, StarterPlayerScripts.Ocean.TankBubbles)
	-- (the owner: too bright, a glow over the fish) softer shafts: fainter, and no longer added on top
	-- of the picture at full light (LightEmission), which washed the creatures out and fed the bloom
	local shaftFade = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(0.7, 0.95), NumberSequenceKeypoint.new(1, 1) })
	for _, sh in ipairs({ { wl, z0 + 6, 2.4, 4.4 }, { wr, z0 + 13, -2.2, 4.0 }, { 0, z0 + 16, 1.6, 4.6 }, { wl + 1, z1 - 4, -1.8, 3.6 }, { wr - 1, z1 - 3, 2.0, 3.8 } }) do
		local top = ghost(aq, "ShaftTop", V3(sh[1], y1 - 0.15, sh[2]))
		local a0 = Instance.new("Attachment")
		a0.Parent = top
		local a1 = Instance.new("Attachment")
		a1.Position = V3(sh[3], -(depth - 0.6), sh[3] * 0.4)
		a1.Parent = top
		local beam = Instance.new("Beam")
		beam.Name = "Shaft"
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Width0 = sh[4] * 0.45
		beam.Width1 = sh[4]
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Color = ColorSequence.new(rgb(190, 234, 255))
		beam.LightEmission = 0.3
		beam.LightInfluence = 0
		beam.Transparency = shaftFade
		beam.Parent = top
		local spot = Instance.new("SpotLight")
		spot.Name = "Sun"
		spot.Face = Enum.NormalId.Bottom
		spot.Angle = 58
		spot.Range = depth + 6
		spot.Brightness = 0.3
		spot.Color = rgb(206, 242, 255)
		spot.Shadows = false
		spot.Parent = top
	end
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			pointLight(ghost(aq, "TankLight", V3((x0 + x1) * 0.5 + sx * (x1 - x0) * 0.3, (ty1 + y1) * 0.5, (z0 + z1) * 0.5 + sz * (z1 - z0) * 0.3)), rgb(150, 226, 255), 0.25, 22)
		end
	end

	-- the feeding hatch: a brass-framed square hole in the lid (Hatch.Cover marks it) -------------
	local hatch = newModel(aq, "Hatch")
	local cover = mk(hatch, "Cover", "Block", V3(hr * 2, 0.3, hr * 2), CF(hc.X, lidY - 0.15, hc.Z), WHITE)
	cover.Transparency = 1
	cover.CastShadow = false
	hatch.PrimaryPart = cover
	for s = -1, 1, 2 do
		box(hatch, "Rim", hr * 2 + 0.6, 0.3, 0.3, hc.X, lidY + 0.15, hc.Z + s * (hr + 0.15), BRASS, MAT.Metal).CastShadow = false
		box(hatch, "Rim", 0.3, 0.3, hr * 2, hc.X + s * (hr + 0.15), lidY + 0.15, hc.Z, BRASS, MAT.Metal).CastShadow = false
	end

	-- name rail over the tunnel's mouth: one brass plate per slot (setDisc lights it, setExhibit names
	-- it), the goldfish medallion on its left, the title plaque above it ---------------------------
	local railY = ty1 + 2.4
	local railZ = fz - 0.3
	local tilt = ANG(-0.2, 0, 0) -- local -Z = the face (toward the gate, a little down)
	local railCF = CF(PLOT.center.X, railY, railZ) * tilt
	local railLen = PLATE_COUNT * PLATE_PITCH + 4.6
	mk(aq, "Apron", "Block", V3(railLen, 1.1, 0.24), railCF * CF(0, 0, 0.14), WOOD_DARK, MAT.WoodPlanks)
	mk(aq, "ApronTrim", "Block", V3(railLen + 0.1, 0.1, 0.3), railCF * CF(0, 0.6, 0.14), CREAM).CastShadow = false
	local plates = folder(aq, "Plates")
	local slots = math.min(Config.tuning.slots or 8, PLATE_COUNT)
	for i = 1, PLATE_COUNT do
		local plate = mk(plates, "Plate" .. i, "Block", V3(1.7, 0.7, 0.12), CF(plateHome(i), railY, railZ) * tilt * CF(0, 0, -0.05), PLATE_OFF, MAT.Metal)
		plate.CastShadow = false
		plate:SetAttribute("Lit", false)
		local gui = surfaceGui(plate, Enum.NormalId.Front, 170, 70)
		gui.LightInfluence = 0
		label(gui, "Text", tostring(i), UDim2.new(0.04, 0, 0.1, 0), UDim2.new(0.92, 0, 0.8, 0), NAVY_DARK, FONT_BIG)
		local light = pointLight(plate, rgb(255, 204, 120), 0.9, 5)
		light.Enabled = false
		if i > slots then
			plate:SetAttribute("Spare", true)
			plate.Transparency = 1
			gui.Enabled = false
		end
	end
	local med = newModel(aq, "Medallion")
	local mx = PLOT.center.X - (railLen * 0.5 - 1.05)
	local my, mz = railY, railZ - 0.12
	local medFace = mk(med, "Face", "Cylinder", V3(0.22, 1.5, 1.5), CF(mx, my, mz) * AXIS_Z, BRASS, MAT.Metal)
	med.PrimaryPart = medFace
	mk(med, "Ring", "Cylinder", V3(0.2, 1.8, 1.8), CF(mx, my, mz + 0.06) * AXIS_Z, NAVY_DARK)
	mk(med, "FishBody", "Cylinder", V3(0.1, 0.72, 0.72), CF(mx - 0.13, my, mz - 0.12) * AXIS_Z, ORANGE).CastShadow = false
	mk(med, "FishTail", "Block", V3(0.38, 0.38, 0.08), CF(mx + 0.32, my, mz - 0.12) * ANG(0, 0, PI / 4), ORANGE).CastShadow = false
	local bx2 = PLOT.center.X + (railLen * 0.5 - 1.05)
	mk(aq, "Badge", "Cylinder", V3(0.22, 1.5, 1.5), CF(bx2, my, mz) * AXIS_Z, BRASS, MAT.Metal)
	mk(aq, "BadgeRing", "Cylinder", V3(0.2, 1.8, 1.8), CF(bx2, my, mz + 0.06) * AXIS_Z, NAVY_DARK)
	local plaqueY = railY + 2.1
	box(aq, "PlaqueBack", 8.0, 1.55, 0.3, PLOT.center.X, plaqueY, fz - 0.2, WOOD_DARK, MAT.Wood)
	local plaque = box(aq, "Plaque", 7.6, 1.2, 0.12, PLOT.center.X, plaqueY, fz - 0.4, BRASS, MAT.Metal)
	faceText(plaque, Enum.NormalId.Front, 608, 96, "MY AQUARIUM", NAVY_DARK)

	folder(pier, "Exhibits")
	return aq
end
