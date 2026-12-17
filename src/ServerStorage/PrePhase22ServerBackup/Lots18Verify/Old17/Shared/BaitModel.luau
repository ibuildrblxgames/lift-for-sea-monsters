--!nonstrict
-- LIFT THE OCEAN! / BaitModel (shared module, phase 16). The ONE bait of every animation.
--
-- The catch animation (ReplicatedStorage.OceanReveal, the owner's Biome-Reveal kit) draws the bait
-- of a lift as a small 3D model that it builds from OceanReveal.Art.Foods[<bait id>]: the twelve
-- foods (bread_bite .. cosmic_starfruit) and "plain" (the blue pearl lure with the gold ring) for
-- a lift without food. This module builds that very model for everybody else (the dock, the slam,
-- the depth view, the built-in dive stage), so the bait on the chain is the same object in every
-- shot. It READS the kit's data at run time and never carries a copy of the art: without the kit
-- (or with a kit it cannot read) every function answers nil and the callers keep their old look.
--
-- The decoding is the kit's own (OceanReveal.Stage, makePieces): a row is
--   { kind, sizeX, sizeY, sizeZ, 12 CFrame numbers, "RRGGBB" (+ one more character = Neon), name? }
--   kind 1 = sphere (a Ball when the three sizes are equal, else a Part with a Sphere mesh),
--   kind 2 = cylinder, kind 3 = wedge, anything else = block. SmoothPlastic unless Neon.
-- The kit places the model by its pivot (the origin of the data, the middle of the model) and
-- hangs it from its chain at pivot * (0.09, hookY, 0), hookY = half the model's height (0.85 for
-- trident_sushi). The kit looks at it from +Z: +Z is the model's front, +X the viewer's right.
--
-- API (nothing here yields; safe to require on the server, building is meant for clients)
--   BaitModel.available()                 -> boolean: the kit's Foods can be read
--   BaitModel.id(bait)                    -> the id that is shown for `bait`: a food id, a row with
--                                            .id (BaitCage.row), nil / anything unknown = "plain"
--   BaitModel.build(bait, options)        -> Model | nil. options.scale (default 1; 1 = the size the
--                                            catch animation shows it at). Every part is anchored,
--                                            collides with nothing, casts no shadow. The model's
--                                            pivot is the middle of the bait with identity rotation;
--                                            it is not parented. Attributes: BaitId, BaitScale, HookY.
--                                            Each call builds a new model (the caller owns it); only
--                                            the decoded rows are cached.
--   BaitModel.hookY(model | bait)         -> studs from the pivot up to the hook point. A built model:
--                                            at its scale; an id / row / nil: at scale 1.
--   BaitModel.hook(model | bait)          -> Vector3, the hook point in the pivot's space
--   BaitModel.info(bait)                  -> { id, parts, size (Vector3), span (largest dimension),
--                                            hookY } at scale 1, or nil
--   BaitModel.scaleFor(linkWidth)         -> the scale at which the bait is as big next to a chain
--                                            whose links are `linkWidth` studs wide as it is next
--                                            to the kit's chain in the catch animation
--   BaitModel.PLAIN = "plain", BaitModel.HOOK_X = 0.09, BaitModel.LINK = 0.576 (the outer width of
--   a link of the kit's chain, OceanReveal.Art.Gear.chain; the bait is 2.8 studs across there)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local BaitModel = {}
BaitModel.PLAIN = "plain"
BaitModel.HOOK_X = 0.09
BaitModel.LINK = 0.576

local SUSHI_HOOK = 0.85 -- (the kit's own exception: its plate is not centred on the data's origin)
local NEON = Enum.Material.Neon
local SMOOTH = Enum.Material.SmoothPlastic

local foods = nil -- the kit's Foods table (id -> rows as JSON text), once read; false = unusable
local lookAt = 0 -- when to look for the kit again while it is not there
local decoded = {} -- [id] = { id, rows, parts, size, span, hookY } | false

local function pack()
	if foods then
		return foods
	elseif foods == false then
		return nil
	end
	local now = os.clock()
	if now < lookAt then
		return nil
	end
	lookAt = now + 1 -- (not there yet: look again in a moment, never every frame)
	local kit = ReplicatedStorage:FindFirstChild("OceanReveal")
	local art = kit and kit:FindFirstChild("Art")
	local source = art and art:FindFirstChild("Foods")
	if not (source and source:IsA("ModuleScript")) then
		return nil
	end
	local ok, data = pcall(require, source)
	if ok and type(data) == "table" then
		foods = data
		return data
	end
	foods = false
	warn("[BaitModel] OceanReveal.Art.Foods cannot be read; the bait keeps its old look: " .. tostring(data))
	return nil
end

local function validRow(row)
	if type(row) ~= "table" or type(row[17]) ~= "string" or #row[17] < 6 then
		return false
	end
	for i = 1, 16 do
		local n = row[i]
		if type(n) ~= "number" or n ~= n or math.abs(n) > 1e4 then
			return false
		end
	end
	return row[2] > 0 and row[3] > 0 and row[4] > 0
end

-- the rows of one bait, decoded once
local function decode(id)
	local entry = decoded[id]
	if entry ~= nil then
		return entry or nil
	end
	local data = pack()
	if not data then
		return nil -- (the kit may still arrive: nothing is remembered)
	end
	local raw = data[id]
	if raw == nil then
		decoded[id] = false
		return nil
	end
	local ok, rows = pcall(function()
		return type(raw) == "table" and raw or HttpService:JSONDecode(raw)
	end)
	if not ok or type(rows) ~= "table" or #rows == 0 then
		decoded[id] = false
		warn("[BaitModel] the kit's rows of '" .. tostring(id) .. "' cannot be decoded")
		return nil
	end
	local lo, hi = nil, nil
	for _, row in ipairs(rows) do
		if not validRow(row) then
			decoded[id] = false
			warn("[BaitModel] the kit's rows of '" .. tostring(id) .. "' are not in the expected shape")
			return nil
		end
		-- the part's box in the model's axes (what Model:GetBoundingBox adds up in the kit)
		local cf = CFrame.new(table.unpack(row, 5, 16))
		local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
		local hx, hy, hz = row[2] * 0.5, row[3] * 0.5, row[4] * 0.5
		local half = Vector3.new(
			math.abs(r.X) * hx + math.abs(u.X) * hy + math.abs(l.X) * hz,
			math.abs(r.Y) * hx + math.abs(u.Y) * hy + math.abs(l.Y) * hz,
			math.abs(r.Z) * hx + math.abs(u.Z) * hy + math.abs(l.Z) * hz
		)
		local p = cf.Position
		lo = lo and lo:Min(p - half) or (p - half)
		hi = hi and hi:Max(p + half) or (p + half)
	end
	local size = hi - lo
	entry = {
		id = id,
		rows = rows,
		parts = #rows,
		size = size,
		span = math.max(size.X, size.Y, size.Z),
		hookY = (id == "trident_sushi") and SUSHI_HOOK or size.Y * 0.5,
	}
	decoded[id] = entry
	return entry
end

function BaitModel.available()
	return decode(BaitModel.PLAIN) ~= nil
end

-- the id that is shown for whatever the caller has
function BaitModel.id(bait)
	local id = nil
	if type(bait) == "string" then
		id = bait
	elseif type(bait) == "table" and type(bait.id) == "string" then
		id = bait.id
	elseif typeof(bait) == "Instance" then
		local own = bait:GetAttribute("BaitId")
		id = type(own) == "string" and own or nil
	end
	if id and id ~= BaitModel.PLAIN and decode(id) then
		return id
	end
	return BaitModel.PLAIN
end

function BaitModel.info(bait)
	local entry = decode(BaitModel.id(bait))
	if not entry then
		return nil
	end
	return { id = entry.id, parts = entry.parts, size = entry.size, span = entry.span, hookY = entry.hookY }
end

function BaitModel.build(bait, options)
	local entry = decode(BaitModel.id(bait))
	if not entry then
		return nil
	end
	local k = type(options) == "table" and tonumber(options.scale) or 1
	if k ~= k or k <= 0 then
		k = 1
	end
	k = math.clamp(k, 0.05, 20)
	local model = Instance.new("Model")
	model.Name = "Bait"
	for _, row in ipairs(entry.rows) do
		local kind = row[1]
		local p = Instance.new(kind == 3 and "WedgePart" or "Part")
		p.Name = type(row[18]) == "string" and row[18] or "Detail"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Size = Vector3.new(row[2], row[3], row[4]) * k
		local cf = CFrame.new(table.unpack(row, 5, 16))
		p.CFrame = cf.Rotation + cf.Position * k
		local rgb = row[17]
		p.Color = Color3.fromHex(string.sub(rgb, 1, 6))
		p.Material = (#rgb > 6) and NEON or SMOOTH
		if kind == 1 then
			if row[2] == row[3] and row[3] == row[4] then
				p.Shape = Enum.PartType.Ball
			else
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = p
			end
		elseif kind == 2 then
			p.Shape = Enum.PartType.Cylinder
		end
		p.Parent = model
	end
	model.WorldPivot = CFrame.identity
	model:SetAttribute("BaitId", entry.id)
	model:SetAttribute("BaitScale", k)
	model:SetAttribute("HookY", entry.hookY * k)
	return model
end

function BaitModel.hookY(what)
	if typeof(what) == "Instance" then
		local own = what:GetAttribute("HookY")
		if type(own) == "number" then
			return own
		end
		local entry = decode(BaitModel.id(what))
		local k = what:GetAttribute("BaitScale")
		return entry and entry.hookY * (type(k) == "number" and k or 1) or nil
	end
	local entry = decode(BaitModel.id(what))
	return entry and entry.hookY or nil
end

function BaitModel.hook(what)
	local y = BaitModel.hookY(what)
	if not y then
		return nil
	end
	local k = 1
	if typeof(what) == "Instance" then
		local own = what:GetAttribute("BaitScale")
		k = type(own) == "number" and own or 1
	end
	return Vector3.new(BaitModel.HOOK_X * k, y, 0)
end

function BaitModel.scaleFor(linkWidth)
	local w = tonumber(linkWidth)
	if not w or w ~= w or w <= 0 then
		return 1
	end
	return w / BaitModel.LINK
end

return BaitModel
