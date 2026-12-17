--!nonstrict
-- LIFT THE OCEAN! / BaitCage. The Bait-Market kit's Cage/BaitCage.luau: the food on the chain.
-- Client-only cosmetic. Follow a final link or attachment without changing its physics.
--
-- LOCAL CHANGES for Lift the Ocean (everything else is the kit's module):
--   * Cage.newFlat(parent, { picture = true }): the food's picture is a Decal on a thin clear pane in
--     the basket's window (single icon ids only; cage.pictured says whether it has one). cage.eat
--     (0..1) and cage.eatTo (Vector3) shrink it toward a mouth; cage:Fade fades it with the basket.
--   * Cage.Assets: this experience's uploaded icon sheet (Bait-Atlas.png) and twelve single icons.
--   * Cage.Foods, Cage.row(id), Cage.resolve(bait), Cage.icon(row), Cage.tint(row): the visual rows
--     of the twelve foods, shared by DockShow, DiveShow, OceanDive and the pier's stall. Pure data
--     and pure functions: safe to require on the server (only Cage.new needs a client).
--   * options.parent: where the local model lives (default Workspace).
--   * The food's name shows until its image has really loaded (an icon still in moderation).
--   * cage:Follow(): catch up with the link at once (for owners that move it late in the frame).
--   * Cage.newFlat(parent, options): the same basket as plain parts for a ViewportFrame (no
--     billboard, no emitter, no follower). The caller places it with cage:PivotTo(cf); its front
--     (the window) is the model's -Z.
--   * Phase 10, LIVING MOTION: the basket no longer copies its link. It hangs from the ring like
--     something pulled through water: it trails downstream of the motion (drag), swings on the ring
--     as a pendulum and tilts into the motion, rocks and bobs in the stream, overshoots a little
--     when the chain stops, twists on its swivel, and the food floats and turns in its window.
--     Every part of it is a damped spring solved exactly per step, so it looks the same at any frame
--     rate. Cage.new does this by itself wherever the link goes (so the cage at the dock gets a
--     gentle idle sway with no change in its owner); options.reduceMotion (or cage.reduceMotion =
--     true later) keeps the old rigid follow.
--       cage:SetFlow(Vector3)        water streaming past the basket, studs / s (+Y = the chain is
--                                    descending). For owners whose chain does not really travel
--                                    (the dive stages scroll the scenery instead). Default: none;
--                                    the link's own velocity always counts.
--       cage:Kick(Vector3)           a shove (studs / s at the keel): a nose nudging it, a jolt
--       cage:Take(seconds?)          the food is eaten: it shrinks out of the window (the basket stays)
--       cage:Fade(alpha)             0 = solid .. 1 = invisible, the whole basket
--       cage:Follow(dt?)             as before; dt (seconds) replaces the frame clock (tests)
--       cage:Swing(pose, dt, frame?) Cage.newFlat only: `pose` is where the ring is held (a CFrame, the
--                                    window toward its -Z); steps the motion by dt and places the
--                                    basket. Returns the pose it really took. `frame` (a CFrame,
--                                    optional): the space the water stands still in (a rig that
--                                    travels with its camera passes the camera's frame, so the
--                                    camera's own travel is no current; cage.stream and Kick are
--                                    then in that frame's axes). cage:PivotTo(pose) still places
--                                    it rigidly.
--     Read-only after a step: cage.pose (CFrame of the ring), cage.ringTop (Vector3, where a bridle
--     ends), cage.window (Vector3: where the food is, drift included), cage.turn (radians, clockwise
--     for the viewer), cage.pull (0 still .. 1 streaming hard), cage.stream (Vector3, the water as
--     the basket feels it).
--
--   * Phase 16, THE BAIT ITSELF (no cage). options.lure = true (Cage.new and Cage.newFlat): no
--     basket is built at all (no bars, ring, window, picture or name). What hangs from the ring is
--     the bait itself: the 3D model the catch animation shows (ReplicatedStorage.Ocean.BaitModel
--     builds it from the owner's kit, OceanReveal.Art.Foods), hooked by its top at the ring's
--     centre, its front toward the viewer. Everything of LIVING MOTION still runs: the ring point
--     is solved exactly as before (an invisible body) and the bait hangs from it, swings about
--     it, twists, bobs and is kicked; cage:Fade fades it, cage:Take (or cage.eat / cage.eatTo on a
--     flat one) shrinks it into the mouth, the sparks (Cage.new) leave from its middle.
--       options.lureScale     the bait's scale (1 = the size the catch animation shows it at);
--                             options.scale stays the scale of the motion (reach, drag, bob)
--       Cage.Plain            the row of a lift WITHOUT food: the plain pearl lure ("plain")
--       Cage.lureReady()      true when the bait can be drawn (BaitModel and the kit are there)
--       Cage.lureRow(bait)    Cage.resolve(bait), or Cage.Plain when there is no food and the bait
--                             can be drawn, or nil (then nothing hangs on the chain, as before)
--       cage.lured            true: this cage draws the bait itself. false: the kit could not be
--                             read when it was made and it is the basket of phases 9 / 10.
--       cage.hang             studs from the ring down to the middle of the food (basket: 1.22 x
--                             scale, the window; bait: its hook height). cage.ringTop is where a
--                             bridle ends (bait: the hook point itself), cage.window the middle
--                             of the food.
--     The bait model is built once per SetBait (only when the food changes) and only ever moved
--     (PivotTo); nothing is created or destroyed per frame.
--
-- A food row (what DockShow / DiveShow / OceanDive take as `bait`):
--   { id = "bread_bite", name = "Bread Bite", color = "FFAF36", x = 0, y = 0,
--     imageId = single icon id | nil, atlasId = sheet id | nil, index = 1..22 }
--   (phase 28) the ten Beyond Cosmic foods (sheet = "frontier") use Cage.Assets.frontier, the second
--   sheet (same 256 px cells); they have no single icons.
--   Cage.row(id) builds it from the tables below; Cage.resolve(anything) completes a partial row
--   (or an id string) and returns nil for nil / an unknown food.
local Run = game:GetService("RunService")
local V, cf, rot, color = Vector3.new, CFrame.new, CFrame.Angles, Color3.fromHex
local Cage = {}
Cage.__index = Cage

-- Uploaded by job BAITUI (/home/claude/assets/manifest_bait.json). 0 = not uploaded: the cage
-- then shows the food's name.
Cage.Assets = {
    atlas = "122259461313521", -- bait/atlas: 1024 x 1024, 256 px cells from the upper left
    frontier = "101891606872856", -- (phase 28) bait/frontier atlas: same grid, foods 13..22
    icons = {
        bread_bite = "71805014861531",
        reef_shrimp = "87381760535134",
        kelp_roll = "116664415540052",
        glow_rings = "110909321148830",
        lantern_roe = "80083212715643",
        crown_claw = "72969246234438",
        abyss_tuna = "103959979541715",
        lava_lobster = "89219100316866",
        frost_snail = "109806675344186",
        trident_sushi = "136557594472933",
        voidberry = "98966517808040",
        cosmic_starfruit = "91499809894070",
    },
}

-- The kit's Catalog.json, visual fields only (the server's BaitCatalog owns prices and luck).
Cage.Foods = {
    { id = "bread_bite", name = "Bread Bite", color = "FFAF36", x = 0, y = 0, bonus = 1 },
    { id = "reef_shrimp", name = "Reef Shrimp", color = "FF6A48", x = 256, y = 0, bonus = 2 },
    { id = "kelp_roll", name = "Kelp Roll", color = "80EA44", x = 512, y = 0, bonus = 3 },
    { id = "glow_rings", name = "Glow Rings", color = "BA7EFF", x = 768, y = 0, bonus = 4 },
    { id = "lantern_roe", name = "Lantern Roe", color = "FFBE24", x = 0, y = 256, bonus = 5 },
    { id = "crown_claw", name = "Crown Claw", color = "FF4C4E", x = 256, y = 256, bonus = 6 },
    { id = "abyss_tuna", name = "Abyss Tuna", color = "FF378B", x = 512, y = 256, bonus = 8 },
    { id = "lava_lobster", name = "Lava Lobster", color = "FF6A17", x = 768, y = 256, bonus = 10 },
    { id = "frost_snail", name = "Frost Snail", color = "50CCFF", x = 0, y = 512, bonus = 12 },
    { id = "trident_sushi", name = "Trident Sushi", color = "FFD331", x = 256, y = 512, bonus = 15 },
    { id = "voidberry", name = "Voidberry", color = "C464FF", x = 512, y = 512, bonus = 18 },
    { id = "cosmic_starfruit", name = "Cosmic Starfruit", color = "4DFDEF", x = 768, y = 512, bonus = 22 },
    -- (phase 28) Beyond Cosmic, on the frontier sheet
    { id = "lantern_mochi", name = "Lantern Mochi", color = "FF6643", x = 0, y = 0, bonus = 22.5, sheet = "frontier" },
    { id = "crystal_pear", name = "Crystal Pear", color = "FB89DA", x = 256, y = 0, bonus = 23, sheet = "frontier" },
    { id = "storm_waffle", name = "Storm Waffle", color = "FFE250", x = 512, y = 0, bonus = 23.5, sheet = "frontier" },
    { id = "honey_dipper", name = "Honey Dipper", color = "FFAC18", x = 768, y = 0, bonus = 24, sheet = "frontier" },
    { id = "taffy_twist", name = "Taffy Twist", color = "FF67B9", x = 0, y = 256, bonus = 25, sheet = "frontier" },
    { id = "bamboo_bao", name = "Bamboo Bao", color = "FFBD57", x = 256, y = 256, bonus = 25.5, sheet = "frontier" },
    { id = "cog_cookie", name = "Cog Cookie", color = "FF9946", x = 512, y = 256, bonus = 26, sheet = "frontier" },
    { id = "aurora_pop", name = "Aurora Pop", color = "EF8FFF", x = 768, y = 256, bonus = 26.5, sheet = "frontier" },
    { id = "rose_macaron", name = "Rose Macaron", color = "FFE081", x = 0, y = 512, bonus = 27, sheet = "frontier" },
    { id = "heart_nectar", name = "Heart Nectar", color = "FFD15B", x = 256, y = 512, bonus = 28, sheet = "frontier" },
}
local byId = {}
for i, food in ipairs(Cage.Foods) do
    food.index = i
    byId[food.id] = food
end

-- the sheet a food's cell is on
local function sheetOf(food)
    return (food and food.sheet == "frontier") and Cage.Assets.frontier or Cage.Assets.atlas
end

local function uri(id)
    local n = tonumber(id)
    if n and n > 0 and n < math.huge then
        return ("rbxassetid://%.0f"):format(n)
    end
    return nil
end

local function hex6(text)
    if type(text) == "string" then
        local digits = text:match("^#?(%x%x%x%x%x%x)$")
        if digits then
            return digits
        end
    end
    return "4BE8F5"
end

-- the row of one of the foods (twelve + the ten frontier foods), or nil
function Cage.row(id)
    local food = type(id) == "string" and byId[id] or nil
    if not food then
        return nil
    end
    return {
        id = food.id, name = food.name, color = food.color, x = food.x, y = food.y,
        imageId = Cage.Assets.icons[food.id], atlasId = sheetOf(food), index = food.index,
    }
end

-- a complete row from whatever the caller has (an id, a partial row, the server's cosmetic row); nil = no food
function Cage.resolve(bait)
    if type(bait) == "string" then
        return Cage.row(bait)
    end
    if type(bait) ~= "table" then
        return nil
    end
    local id = type(bait.id) == "string" and bait.id or nil
    local food = id and byId[id] or nil
    local name = (type(bait.name) == "string" and bait.name ~= "") and bait.name or (food and food.name)
    if not name then
        return nil
    end
    return {
        id = id, name = name,
        color = hex6(type(bait.color) == "string" and bait.color or (food and food.color)),
        x = tonumber(bait.x) or (food and food.x) or nil,
        y = tonumber(bait.y) or (food and food.y) or nil,
        imageId = uri(bait.imageId) and bait.imageId or (id and Cage.Assets.icons[id]) or nil,
        -- the sheet only when the cell is known (never the first cell for an unknown food)
        atlasId = uri(bait.atlasId) and bait.atlasId or ((food or (tonumber(bait.x) and tonumber(bait.y))) and sheetOf(food or (bait.sheet == "frontier" and bait) or nil) or nil),
        index = food and food.index or 0,
    }
end

-- image, ImageRectOffset, ImageRectSize for an ImageLabel; nil when no image is known.
-- An individual icon takes priority over the sheet.
function Cage.icon(row)
    if type(row) ~= "table" then
        return nil
    end
    local single = uri(row.imageId)
    if single then
        return single, Vector2.new(0, 0), Vector2.new(0, 0)
    end
    local sheet = uri(row.atlasId)
    if sheet then
        return sheet, Vector2.new(tonumber(row.x) or 0, tonumber(row.y) or 0), Vector2.new(256, 256)
    end
    return nil
end

function Cage.tint(row)
    return color(hex6(type(row) == "table" and row.color or nil))
end

-- THE BAIT ITSELF (phase 16) ------------------------------------------------------------------
-- a lift without food carries the kit's plain pearl lure
Cage.Plain = { id = "plain", name = "Pearl Lure", color = "4EE8EF", index = 0 }

local lureMod, lureLook = nil, 0
local function lureKit()
    if lureMod then
        return lureMod
    elseif lureMod == false then
        return nil
    end
    local now = os.clock()
    if now < lureLook then
        return nil
    end
    lureLook = now + 1 -- (not there yet: look again in a moment)
    local folder = game:GetService("ReplicatedStorage"):FindFirstChild("Ocean")
    local ms = folder and folder:FindFirstChild("BaitModel")
    if not (ms and ms:IsA("ModuleScript")) then
        return nil
    end
    local ok, mod = pcall(require, ms)
    if ok and type(mod) == "table" and type(mod.build) == "function" and type(mod.available) == "function"
        and type(mod.hookY) == "function" and type(mod.id) == "function" then
        lureMod = mod
        return mod
    end
    lureMod = false
    return nil
end

-- true when the bait itself can be drawn (ReplicatedStorage.Ocean.BaitModel and the kit's data)
function Cage.lureReady()
    local kit = lureKit()
    if not kit then
        return false
    end
    local ok, yes = pcall(kit.available)
    return ok and yes == true
end

-- what hangs on the chain for `bait`: its food row; the plain pearl when there is no food and the
-- bait can be drawn; else nil (nothing, as before phase 16)
function Cage.lureRow(bait)
    return Cage.resolve(bait) or (Cage.lureReady() and Cage.Plain) or nil
end

-- LIVING MOTION (phase 10) ------------------------------------------------------------------
local V0 = V(0, 0, 0)
local sin, cos, exp, clamp = math.sin, math.cos, math.exp, math.clamp

-- a damped spring (zeta < 1) advanced by dt, solved exactly: any step size, any frame rate.
-- x, v, goal: numbers or Vector3s.
local function springStep(x, v, goal, omega, zeta, dt)
    if dt <= 0 then
        return x, v
    end
    local d = x - goal
    local zw = zeta * omega
    local wd = omega * math.sqrt(1 - zeta * zeta)
    local e = exp(-zw * dt)
    local c, s = cos(wd * dt), sin(wd * dt)
    local b = (v + d * zw) / wd
    return goal + (d * c + b * s) * e, ((b * wd - d * zw) * c - (d * wd + b * zw) * s) * e
end

-- one step of the hanging basket. base: where the ring is held and which way the window looks.
local function sway(self, base, dt)
    local hook = base.Position
    local w = self.motion
    if not w then
        w = { t = 0, hook = hook, hv = V0, lag = V0, lagV = V0, twist = 0, twistV = 0,
            food = V0, foodV = V0, turn = 0, turnV = 0, pull = 0, rel = V0 }
        self.motion = w
    end
    if dt > 0.2 or (hook - w.hook).Magnitude > 30 then
        -- a cut (the owner hid the cage, or put the chain somewhere else): no whip from the jump
        w.hook = hook
        w.hv = V0
        dt = math.min(dt, 1 / 30)
    end
    if dt > 1e-4 then
        local raw = (hook - w.hook) / dt
        w.hv = w.hv + (raw - w.hv) * (1 - exp(-dt / 0.05))
        w.hook = hook
        w.t += dt
        local t, k = w.t, self.size or 1
        local rel = (self.flow or V0) - w.hv -- the water as the basket feels it
        local speed = rel.Magnitude
        local pull = 1 - exp(-speed / 8)
        w.pull, w.rel = pull, rel
        -- drag: the keel trails downstream of the ring, never more than a hand's width
        local goal = V0
        if speed > 1e-3 then
            local d = rel / speed
            goal = V(d.X * 0.36, d.Y * 0.2, d.Z * 0.36) * (pull * k)
        end
        -- the stream rocks it; a still chain only breathes
        local live = (0.045 + 0.13 * pull) * k
        goal += V(
            (sin(t * 2.13 + 1.7) + 0.55 * sin(t * 3.71 + 0.4)) * live,
            (sin(t * 1.57 + 2.9) * 0.45 + sin(t * 4.3 + 1.1) * 0.3 * pull) * live,
            (sin(t * 1.79 + 0.9) + 0.5 * sin(t * 3.13 + 2.2)) * live * 0.8
        )
        w.lag, w.lagV = springStep(w.lag, w.lagV, goal, 7.2, 0.3, dt)
        local side = base:VectorToObjectSpace(w.lagV) -- the basket's own axes (+X = the viewer's left)
        w.twist, w.twistV = springStep(w.twist, w.twistV,
            clamp(0.1 * sin(t * 0.83 + 0.6) * (0.5 + pull) + side.X * 0.045 / k, -0.3, 0.3), 5.2, 0.42, dt)
        -- the food floats in its window: it lags the basket and turns a little
        local drift = V(-side.X * 0.04 + sin(t * 1.21 + 0.3) * 0.035 * k, -side.Y * 0.05 + sin(t * 0.93 + 1.9) * 0.03 * k, 0)
        local far = drift.Magnitude
        if far > 0.17 * k then
            drift = drift * (0.17 * k / far)
        end
        w.food, w.foodV = springStep(w.food, w.foodV, drift, 5.6, 0.3, dt)
        local lean = base:VectorToObjectSpace(w.lag).X / (1.6 * k)
        w.turn, w.turnV = springStep(w.turn, w.turnV, clamp(lean * 0.6 + 0.06 * sin(t * 1.37), -0.3, 0.3), 4.6, 0.4, dt)
    end
    return w
end

-- the pose of the basket for a motion state: it swings about the ring, so a bridle stays attached
local function hang(self, base, w)
    local reach = 1.6 * (self.size or 1)
    local ax = clamp(-w.lag.Z / reach, -0.6, 0.6)
    local az = clamp(w.lag.X / reach, -0.6, 0.6)
    return cf(base.Position + V(0, w.lag.Y, 0)) * rot(ax, 0, az) * base.Rotation * rot(0, w.twist, 0)
end

-- (phase 16) the bait hangs by its hook with its front (+Z) to the viewer, in the kit's rest attitude
local LURE_FACE = rot(0, math.pi, 0) * rot(-0.04, -0.15, 0)

-- the transparency of the bait's parts: the cage's fade, or gone once it is eaten
local function lureAlpha(self)
    local q = self.lureGone and 1 or (self.fadeQ or 0)
    if q == self.lureQ then
        return
    end
    self.lureQ = q
    for _, p in ipairs(self.lureParts) do
        p.Transparency = q
    end
end

-- a cage with options.lure: SetBait builds the bait of `entry` (only when it is another one)
local function setLure(self, entry)
    local kit = lureKit()
    local id = (entry and kit) and kit.id(entry) or nil
    self.takeU, self.eat, self.lureGone = nil, 0, false
    if not id then
        return -- (hidden with its cage: SetBait unparents the model; the bait is kept for the next time)
    end
    if id == self.lureId and self.bait then
        -- the same bait again: whole and as visible as the cage is
        if self.shrinkQ ~= 1 then
            self.shrinkQ = 1
            self.bait:ScaleTo(1)
        end
        lureAlpha(self)
        return
    end
    if self.bait then
        self.bait:Destroy()
        self.bait = nil
    end
    self.lureId, self.lureParts, self.lureQ, self.shrinkQ = nil, {}, nil, 1
    local bait = kit.build(id, { scale = self.lureScale })
    if not bait then
        return
    end
    for _, p in ipairs(bait:GetDescendants()) do
        if p:IsA("BasePart") then
            self.lureParts[#self.lureParts + 1] = p
        end
    end
    self.bait, self.lureId = bait, id
    self.hookY = kit.hookY(bait) or 0
    self.hookX = (tonumber(kit.HOOK_X) or 0.09) * self.lureScale
    lureAlpha(self)
    if self.pose then
        bait:PivotTo(self.pose * LURE_FACE * cf(-self.hookX, -self.hookY, 0))
    elseif self.flat then
        bait:PivotTo(cf(0, -4000, 0)) -- (out of every view until its first step places it)
    end
    bait.Parent = self.model
end

-- where the ring is held: the basket's model, or (a lure) only its invisible ring point
local function place(self, pose)
    if self.lure then
        self.socket.CFrame = pose
        if self.wake and self.reduceMotion then
            self.wake.CFrame = pose
        end
    else
        self.model:PivotTo(pose)
    end
end

local function publish(self, pose, w)
    local k = self.size or 1
    self.pose = pose
    if self.lure then
        -- (phase 16) the bait itself: hooked at the ring's centre, it swings with the ring and
        -- rolls a little further on its hook; eaten, it shrinks (toward cage.eatTo, the mouth)
        local hold = pose * LURE_FACE
        if w then
            hold = hold * rot(0, 0, -0.6 * w.turn)
        end
        local at = hold * cf(-(self.hookX or 0), -(self.hookY or 0), 0)
        local eat = self.takeU or 0 -- (Cage.new: Take shrinks it where it hangs)
        local bait = self.bait
        if typeof(self.eatTo) == "Vector3" then
            -- (flat) eaten at the mouth. With no mouth to go to it stays on its hook and leaves
            -- with the chain (the owner whips the ring away and fades the cage).
            eat = math.max(eat, clamp(tonumber(self.eat) or 0, 0, 1))
            if eat > 0 then
                at = at.Rotation + at.Position:Lerp(self.eatTo, eat)
            end
        end
        if bait then
            local q = eat > 0 and math.max(1 / 16, math.floor((1 - eat) * 16 + 0.5) / 16) or 1
            if q ~= self.shrinkQ then
                self.shrinkQ = q
                bait:ScaleTo(q)
            end
            bait:PivotTo(at)
            local gone = eat >= 1
            if gone ~= self.lureGone then
                self.lureGone = gone
            end
            lureAlpha(self)
        end
        self.hang = self.hookY or 0
        self.ringTop = pose.Position
        self.window = at.Position
        self.drift = V0
        if w then
            self.turn, self.pull, self.stream = w.turn, w.pull, w.rel
        else
            self.turn, self.pull, self.stream = 0, 0, V0
        end
        return
    end
    self.hang = 1.22 * k
    local pic = self.pic
    if pic then
        -- the picture in the window (Cage.newFlat with options.picture): it drifts and turns with the
        -- food and, as it is eaten (cage.eat 0..1), shrinks toward cage.eatTo (the mouth)
        local eat = clamp(tonumber(self.eat) or 0, 0, 1)
        local at = pose * cf(0, -1.22 * k, -0.2 * k)
        if w then
            at = at * cf(w.food.X, w.food.Y, 0) * rot(0, 0, w.turn)
        end
        if eat > 0 then
            if typeof(self.eatTo) == "Vector3" then
                at = at.Rotation + at.Position:Lerp(self.eatTo, eat)
            end
            pic.Size = self.picSize * math.max(0.02, 1 - eat)
            self.picSmall = true
        elseif self.picSmall then
            self.picSmall = false
            pic.Size = self.picSize
        end
        pic.CFrame = at
        local gone = eat >= 1 and 1 or (self.fadeQ or 0)
        if self.decal.Transparency ~= gone then
            self.decal.Transparency = gone
        end
    end
    self.ringTop = (pose * cf(0, 0.3 * k, 0)).Position
    local window = (pose * cf(0, -1.22 * k, -0.22 * k)).Position
    if w then
        self.drift = pose:VectorToWorldSpace(w.food)
        self.window = window + self.drift
        self.turn, self.pull, self.stream = w.turn, w.pull, w.rel
    else
        self.drift = V0
        self.window = window
        self.turn, self.pull, self.stream = 0, 0, V0
    end
end

local function add(kind, owner, properties)
    local node = Instance.new(kind)
    for k, v in pairs(properties) do node[k] = v end
    node.Parent = owner
    return node
end

local function part(parent, name, size, pose, shade, material)
    return add("Part",parent,{
        Name=name, Anchored=true, CastShadow=false,
        CanCollide=false, CanTouch=false, CanQuery=false,
        Size=size, CFrame=pose, Color=color(shade),
        Material=material or Enum.Material.SmoothPlastic,
        TopSurface=Enum.SurfaceType.Smooth, BottomSurface=Enum.SurfaceType.Smooth
    })
end

-- the sparks that leave the food while the chain descends (Cage.new only)
local function sparks(wake)
    return add("ParticleEmitter",wake,{
        Name="Scent", Texture="rbxasset://textures/particles/sparkles_main.dds",
        Rate=12, Lifetime=NumberRange.new(.36,.72), Speed=NumberRange.new(.36,1.55),
        EmissionDirection=Enum.NormalId.Top, SpreadAngle=Vector2.new(52,52),
        Rotation=NumberRange.new(-80,80), RotSpeed=NumberRange.new(-120,120),
        LightEmission=.68, LockedToPart=false, Enabled=false,
        Size=NumberSequence.new({NumberSequenceKeypoint.new(0,.09),NumberSequenceKeypoint.new(.35,.24),NumberSequenceKeypoint.new(1,0)}),
        Transparency=NumberSequence.new(.1,1)
    })
end

-- Socket position is the centre of the hanging ring. The basket hangs 2.36 studs below.
local function basket(self)
    local m=self.model
    if self.lure then
        -- (phase 16) no basket: only the invisible ring point the bait hangs from and, in the
        -- world, the invisible part the sparks leave from. The bait is built by SetBait.
        local socket=part(m,"Socket",V(.05,.05,.05),cf(0,0,0),"00B5B8")
        socket.Transparency=1
        m.PrimaryPart=socket
        self.socket=socket
        self.lureParts={}
        if not self.flat then
            self.wake=part(m,"Wake",V(.06,.06,.06),cf(0,-1.22,-.22),"53FFE0")
            self.wake.Transparency=1
            self.trail=sparks(self.wake)
        end
        return
    end
    local gold, bright, shadow = "FFA01B", "FFE972", "A85112"
    local teal, glow, deep = "00B5B8", "53FFE0", "073755"
    local neon=Enum.Material.Neon
    local function block(name,x,y,z,w,h,d,c,angle,mat)
        return part(m,name,V(w,h,d),cf(x,y,z)*rot(0,0,math.rad(angle or 0)),c,mat)
    end
    local socket=block("Socket",0,0,0,.05,.05,.05,teal)
    socket.Transparency=1
    m.PrimaryPart=socket
    for k=0,7 do
        local a=k*math.pi/4
        part(m,"Ring",V(.226,.092,.115),rot(0,0,a)*cf(0,.233,0),k<=1 and bright or gold)
    end
    block("Swivel",0,-.293,0,.37,.155,.31,shadow)
    block("Collar",0,-.34,0,.56,.095,.37,bright)
    block("Back",0,-1.22,.275,1.34,1.38,.08,deep)
    for _,side in ipairs({-1,1}) do
        local x=.691*side
        block("Rail",x,-1.22,0,.128,1.55,.58,teal)
        block("Trim",x,-1.22,-.308,.101,1.36,.095,gold)
        block("Light",x,-1.22,-.366,.045,.79,.025,glow,0,neon)
        for _,v in ipairs({-1,1}) do
            block("Lock",x,-1.22+.565*v,-.285,.2,.178,.21,bright,45)
            block("Gem",x,-1.22+.565*v,-.399,.109,.109,.061,teal,45)
        end
    end
    for _,v in ipairs({-1,1}) do
        local y=-1.22+.775*v
        block("Rim",0,y,0,1.65,.158,.77,gold)
        block("Highlight",0,y+.05,-.384,1.62,.042,.031,bright)
        block("Band",0,y-.115*v,0,1.43,.072,.67,teal)
        block("Rim inset",0,y+.104*v,0,1.33,.06,.585,shadow)
    end
    block("Keel",0,-2.138,0,.296,.296,.299,gold,45)
    self.gem=block("Signal",0,-2.138,-.155,.19,.19,.061,glow,45,neon)
    local centre=block("Window",0,-1.22,-.22,.06,.06,.06,glow)
    centre.Transparency=1
    if self.flat and self.picture then
        -- (phase 10) the food's picture as a Decal on a thin clear pane in the window: part of the
        -- basket itself, so it can never be drawn away from it
        self.pic=block("Picture",0,-1.22,-.2,1.25,1.25,.02,glow)
        self.pic.Transparency=1
        self.decal=add("Decal",self.pic,{Name="Food",Face=Enum.NormalId.Front,Texture=""})
    end
    if self.flat then return end -- a ViewportFrame draws neither billboards nor particles
    self.board=add("BillboardGui",centre,{
        Name="Port", Size=UDim2.fromScale(1.25,1.25), LightInfluence=0,
        AlwaysOnTop=false, MaxDistance=95
    })
    self.food=add("ImageLabel",self.board,{
        Name="Food", BackgroundTransparency=1, Size=UDim2.fromScale(1,1),
        AnchorPoint=Vector2.new(.5,.5), Position=UDim2.fromScale(.5,.5),
        ScaleType=Enum.ScaleType.Fit, Visible=false
    })
    self.fallback=add("TextLabel",self.board,{
        Name="Fallback", Text="", Font=Enum.Font.GothamBold, TextScaled=true,
        Size=UDim2.fromScale(.9,.68), AnchorPoint=Vector2.new(.5,.5), Position=UDim2.fromScale(.5,.5),
        BackgroundTransparency=1, TextWrapped=true, TextColor3=color("FFFFFF"),
        TextStrokeTransparency=.2
    })
    -- Small sparks leave the cage in world space and dissolve behind it. Phase 10: they leave from
    -- a part of their own whose top is turned downstream every frame, so the trail streams behind
    -- the real motion instead of always straight up.
    self.wake=block("Wake",0,-1.22,-.22,.06,.06,.06,glow)
    self.wake.Transparency=1
    self.trail=sparks(self.wake)
end

local function home(self)
    local where=self.parent
    if where and where:IsDescendantOf(workspace) then return where end
    return workspace
end

local function follow(self, step)
    local where=self.isAttachment and self.link.WorldCFrame or self.link.CFrame
    local point=where.Position+self.offset
    local camera=workspace.CurrentCamera
    local facing=camera and camera.CFrame.Position
    local pose=cf(point)
    if facing and ((point.X-facing.X)^2+(point.Z-facing.Z)^2)>.0001 then
        pose=CFrame.lookAt(point,V(facing.X,point.Y,facing.Z))
    end
    local now=os.clock()
    if self.lure and self.takeAt then
        -- (phase 16) eaten: the bait itself shrinks away (publish draws it)
        local u=clamp((now-self.takeAt)/self.takeFor,0,1)
        self.takeU=u*u*(3-2*u)
    end
    if self.reduceMotion then
        self.motion=nil
        self.clock=nil
        place(self,pose)
        publish(self,pose,nil)
        if self.moved then
            self.moved=false
            if self.board then
                self.board.StudsOffsetWorldSpace=V0
                self.food.Rotation=0
                self.fallback.Rotation=0
            end
        end
    else
        -- phase 10: the ring is held at the link; the basket lives (see LIVING MOTION)
        local dt=tonumber(step) or (self.clock and now-self.clock or 0)
        self.clock=now
        local w=sway(self,pose,math.max(0,dt))
        pose=hang(self,pose,w)
        place(self,pose)
        publish(self,pose,w)
        self.moved=true
        if self.board then
            self.board.StudsOffsetWorldSpace=self.drift
            local turn=math.deg(w.turn)
            self.food.Rotation=turn
            self.fallback.Rotation=turn
        end
        -- the trail leaves downstream (straight up while nothing moves)
        local out=w.rel*.25+V(0,1,0)
        if out.Magnitude<1e-3 then out=V(0,1,0) end
        out=out.Unit
        local side=out:Cross(math.abs(out.X)<.9 and V(1,0,0) or V(0,0,1)).Unit
        self.wake.CFrame=CFrame.fromMatrix(self.window,side,out)
        local q=math.floor(w.pull*6+.5)
        if q~=self.trailQ then
            self.trailQ=q
            self.trail.Speed=NumberRange.new(.36+1.6*q/6,1.55+3.2*q/6)
            self.trail.Rate=12+18*q/6
        end
    end
    if self.takeAt and not self.lure then
        -- eaten: the food shrinks out of its window
        local u=clamp((now-self.takeAt)/self.takeFor,0,1)
        u=u*u*(3-2*u)
        local q=math.floor((1-u)*20+.5)/20
        if q~=self.takeQ then
            self.takeQ=q
            self.food.Size=UDim2.fromScale(q,q)
            self.fallback.TextTransparency=1-q
            self.fallback.TextStrokeTransparency=1-.8*q
        end
    end
end

function Cage:SetBait(entry)
    if self.closed then return end
    if self.lure then setLure(self,entry) end   -- (phase 16) the bait itself, built once per food
    if self.flat then
        self.entry=entry
        if self.decal then
            -- a single icon only: a Decal cannot show one cell of the sheet
            local single=entry and uri(entry.imageId) or nil
            self.decal.Texture=single or ""
            self.pictured=single~=nil
            self.eat=0
        end
        if entry then
            if self.gem then self.gem.Color=Cage.tint(entry) end
            self.model.Parent=self.parent
        else
            self.model.Parent=nil
        end
        return
    end
    self.entry=entry
    self.trail.Enabled=false
    self.trail:Clear()
    if self.takeAt then
        -- a new food: the window is full again
        self.takeAt,self.takeQ=nil,nil
        if self.food then
            self.food.Size=UDim2.fromScale(1,1)
            self.fallback.TextTransparency=0
            self.fallback.TextStrokeTransparency=.2
        end
    end
    if not entry then
        self.model.Parent=nil
        return
    end
    local tint=Cage.tint(entry)
    if self.gem then self.gem.Color=tint end
    if entry.id=="cosmic_starfruit" then
        local channel=ColorSequenceKeypoint.new
        self.trail.Color=ColorSequence.new({
            channel(0,tint),channel(.25,color("70FF70")),channel(.5,color("FFE122")),
            channel(.75,color("FF6592")),channel(1,color("B25AFF"))
        })
    else
        self.trail.Color=ColorSequence.new(tint,color("FFF8C0"))
    end
    if not self.board then
        -- (phase 16) a lure has no window, picture or name: the bait itself is on the chain
        self.hasImage=false
        self.since=os.clock()
        if self.link:IsDescendantOf(workspace) then
            follow(self)
            self.model.Parent=home(self)
        end
        return
    end
    self.fallback.Text=tostring(entry.name or "")
    local icon=self.food
    icon.Image=""
    local ok=false
    local image,offset,size=Cage.icon({
        imageId=entry.imageId, x=entry.x, y=entry.y,
        atlasId=uri(entry.atlasId) and entry.atlasId or ((tonumber(entry.x) and tonumber(entry.y)) and self.atlasId or nil),
    })
    if image then
        icon.ImageRectSize=size
        icon.ImageRectOffset=offset
        icon.Image=image
        ok=true
    elseif self.pixels then
        icon.ImageRectSize=Vector2.new(256,256)
        icon.ImageRectOffset=Vector2.new(tonumber(entry.x) or 0,tonumber(entry.y) or 0)
        ok=pcall(function() icon.ImageContent=Content.fromObject(self.pixels) end)
    end
    self.hasImage=ok
    self.since=os.clock()
    icon.Visible=ok
    self.fallback.Visible=not ok   -- with an image: only if it still has not loaded after a moment (see the step)
    if self.link:IsDescendantOf(workspace) then
        follow(self)
        self.model.Parent=home(self)
    end
end

function Cage:SetDescending(active)
    if self.closed or self.flat then return end
    self.trail.Enabled=self.entry~=nil and active==true and not self.reduceMotion
end

-- Catch up with the link now (an owner that moves the link late in the frame calls this, so the
-- ring never trails a fast plunge by a frame). dt (optional, seconds) replaces the frame clock.
function Cage:Follow(dt)
    if self.closed or self.flat or not self.entry then return end
    if self.link:IsDescendantOf(workspace) then follow(self,dt) end
end

-- Cage.newFlat only: place the basket (its ring's centre) yourself, rigidly
function Cage:PivotTo(pose)
    if self.closed then return end
    self.motion=nil
    place(self,pose)
    publish(self,pose,nil)
end

-- Cage.newFlat only (phase 10): hold the ring at `pose` and let the basket live for dt seconds
function Cage:Swing(pose,dt,frame)
    if self.closed then return pose end
    if self.reduceMotion then
        self:PivotTo(pose)
        return pose
    end
    local ref=typeof(frame)=="CFrame" and frame or nil
    local base=ref and ref:ToObjectSpace(pose) or pose
    local w=sway(self,base,math.max(0,tonumber(dt) or 0))
    local hung=hang(self,base,w)
    if ref then hung=ref*hung end
    place(self,hung)
    publish(self,hung,w)
    return hung
end

-- water streaming past the basket (studs / s; +Y = the chain is descending). nil = none.
function Cage:SetFlow(flow)
    self.flow=typeof(flow)=="Vector3" and flow or nil
end

-- a shove at the keel (studs / s): a nose nudging the basket, the chain jolting
function Cage:Kick(push)
    local w=self.motion
    if self.closed or not w or typeof(push)~="Vector3" then return end
    w.lagV+=push
    w.turnV+=clamp(push.X*.35,-2.5,2.5)
end

-- the food is eaten: it shrinks out of the window over `seconds` (the basket stays)
function Cage:Take(seconds)
    if self.closed then return end
    self.taken=true
    if self.flat then return end
    self.trail.Enabled=false
    self.takeAt=os.clock()
    self.takeFor=math.max(.01,tonumber(seconds) or .12)
    self.takeQ=nil
end

-- 0 = solid .. 1 = invisible: the whole basket (and what is in its window)
function Cage:Fade(alpha)
    if self.closed then return end
    local q=math.floor(clamp(tonumber(alpha) or 0,0,1)*24+.5)/24
    if q==self.fadeQ then return end
    self.fadeQ=q
    if self.lure then
        lureAlpha(self)   -- (phase 16) only the bait is there to fade
        return
    end
    local list=self.solid
    if not list then
        list={}
        for _,p in ipairs(self.model:GetDescendants()) do
            if p:IsA("BasePart") and p.Transparency<1 then list[#list+1]=p end
        end
        self.solid=list
    end
    for _,p in ipairs(list) do p.Transparency=q end
    if self.decal and (tonumber(self.eat) or 0)<1 then self.decal.Transparency=q end
    if self.food then
        self.food.ImageTransparency=q
        if not self.takeAt then
            self.fallback.TextTransparency=q
            self.fallback.TextStrokeTransparency=.2+.8*q
        end
    end
end

function Cage:Destroy()
    if self.closed then return end
    self.closed=true
    if self.step then self.step:Disconnect() end
    if self.cleanup then self.cleanup:Disconnect() end
    self.model:Destroy()
end

function Cage.new(link, options)
    assert(Run:IsClient(),"BaitCage is a local visual")
    options=options or {}
    local isAttachment=link:IsA("Attachment")
    assert(isAttachment or link:IsA("BasePart"),"Expected an Attachment or BasePart")
    local self=setmetatable({
        link=link,isAttachment=isAttachment,atlasId=options.atlasId or Cage.Assets.atlas,
        pixels=options.previewPixels,offset=options.worldOffset or V(0,0,0),
        reduceMotion=options.reduceMotion,parent=options.parent,model=Instance.new("Model")
    },Cage)
    self.model.Name="BaitCage"
    self.size=1
    -- (phase 16) options.lure: the bait itself instead of the basket, wherever it can be drawn
    self.lure=options.lure==true and Cage.lureReady()
    self.lured=self.lure
    self.lureScale=math.clamp(tonumber(options.lureScale) or 1,.05,20)
    basket(self)
    if options.scale then
        local scale=math.clamp(options.scale,.2,4)
        self.model:ScaleTo(scale)
        if self.board then self.board.Size=UDim2.fromScale(1.25*scale,1.25*scale) end
        self.size=scale
    end
    self.cleanup=link.Destroying:Connect(function() self:Destroy() end)
    self.step=Run.PreRender:Connect(function()
        if self.closed or not self.entry then return end
        if not link:IsDescendantOf(workspace) then
            self.model.Parent=nil
            return
        end
        follow(self)
        if not self.model.Parent then self.model.Parent=home(self) end
        if self.hasImage then
            local waiting=not self.food.IsLoaded and os.clock()-(self.since or 0)>1.2
            if self.fallback.Visible~=waiting then self.fallback.Visible=waiting end
        end
    end)
    return self
end

-- The basket alone, for a ViewportFrame (or a WorldModel inside one): parts only.
function Cage.newFlat(parent, options)
    options=options or {}
    local self=setmetatable({flat=true,parent=parent,model=Instance.new("Model"),size=1,
        reduceMotion=options.reduceMotion,picture=options.picture==true},Cage)
    self.model.Name="BaitCage"
    -- (phase 16) options.lure: the bait itself instead of the basket, wherever it can be drawn
    self.lure=options.lure==true and Cage.lureReady()
    self.lured=self.lure
    self.lureScale=math.clamp(tonumber(options.lureScale) or 1,.05,20)
    basket(self)
    if options.scale then
        self.size=math.clamp(options.scale,.2,4)
        self.model:ScaleTo(self.size)
    end
    if self.pic then self.picSize=self.pic.Size end
    return self
end

return Cage
