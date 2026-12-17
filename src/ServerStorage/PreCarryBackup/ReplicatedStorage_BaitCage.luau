--!nonstrict
-- LIFT THE OCEAN! / BaitCage. The Bait-Market kit's Cage/BaitCage.luau: the food on the chain.
-- Client-only cosmetic. Follow a final link or attachment without changing its physics.
--
-- LOCAL CHANGES for Lift the Ocean (everything else is the kit's module):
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
--
-- A food row (what DockShow / DiveShow / OceanDive take as `bait`):
--   { id = "bread_bite", name = "Bread Bite", color = "FFAF36", x = 0, y = 0,
--     imageId = single icon id | nil, atlasId = sheet id | nil, index = 1..12 }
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
}
local byId = {}
for i, food in ipairs(Cage.Foods) do
    food.index = i
    byId[food.id] = food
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

-- the row of one of the twelve foods, or nil
function Cage.row(id)
    local food = type(id) == "string" and byId[id] or nil
    if not food then
        return nil
    end
    return {
        id = food.id, name = food.name, color = food.color, x = food.x, y = food.y,
        imageId = Cage.Assets.icons[food.id], atlasId = Cage.Assets.atlas, index = food.index,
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
        atlasId = uri(bait.atlasId) and bait.atlasId or ((food or (tonumber(bait.x) and tonumber(bait.y))) and Cage.Assets.atlas or nil),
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

-- Socket position is the centre of the hanging ring. The basket hangs 2.36 studs below.
local function basket(self)
    local m=self.model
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
    if self.flat then return end -- a ViewportFrame draws neither billboards nor particles
    self.board=add("BillboardGui",centre,{
        Name="Port", Size=UDim2.fromScale(1.25,1.25), LightInfluence=0,
        AlwaysOnTop=false, MaxDistance=95
    })
    self.food=add("ImageLabel",self.board,{
        Name="Food", BackgroundTransparency=1, Size=UDim2.fromScale(1,1),
        ScaleType=Enum.ScaleType.Fit, Visible=false
    })
    self.fallback=add("TextLabel",self.board,{
        Name="Fallback", Text="", Font=Enum.Font.GothamBold, TextScaled=true,
        Size=UDim2.fromScale(.9,.68), Position=UDim2.fromScale(.05,.16),
        BackgroundTransparency=1, TextWrapped=true, TextColor3=color("FFFFFF"),
        TextStrokeTransparency=.2
    })
    -- Small sparks leave the cage in world space and dissolve behind it.
    self.trail=add("ParticleEmitter",centre,{
        Name="Scent", Texture="rbxasset://textures/particles/sparkles_main.dds",
        Rate=12, Lifetime=NumberRange.new(.36,.72), Speed=NumberRange.new(.36,1.55),
        EmissionDirection=Enum.NormalId.Top, SpreadAngle=Vector2.new(52,52),
        Rotation=NumberRange.new(-80,80), RotSpeed=NumberRange.new(-120,120),
        LightEmission=.68, LockedToPart=false, Enabled=false,
        Size=NumberSequence.new({NumberSequenceKeypoint.new(0,.09),NumberSequenceKeypoint.new(.35,.24),NumberSequenceKeypoint.new(1,0)}),
        Transparency=NumberSequence.new(.1,1)
    })
end

local function home(self)
    local where=self.parent
    if where and where:IsDescendantOf(workspace) then return where end
    return workspace
end

local function follow(self)
    local where=self.isAttachment and self.link.WorldCFrame or self.link.CFrame
    local point=where.Position+self.offset
    local camera=workspace.CurrentCamera
    local facing=camera and camera.CFrame.Position
    local pose=cf(point)
    if facing and ((point.X-facing.X)^2+(point.Z-facing.Z)^2)>.0001 then
        pose=CFrame.lookAt(point,V(facing.X,point.Y,facing.Z))
    end
    self.model:PivotTo(pose)
end

function Cage:SetBait(entry)
    if self.closed then return end
    if self.flat then
        self.entry=entry
        if entry then
            self.gem.Color=Cage.tint(entry)
            self.model.Parent=self.parent
        else
            self.model.Parent=nil
        end
        return
    end
    self.entry=entry
    self.trail.Enabled=false
    self.trail:Clear()
    if not entry then
        self.model.Parent=nil
        return
    end
    local tint=Cage.tint(entry)
    self.gem.Color=tint
    if entry.id=="cosmic_starfruit" then
        local channel=ColorSequenceKeypoint.new
        self.trail.Color=ColorSequence.new({
            channel(0,tint),channel(.25,color("70FF70")),channel(.5,color("FFE122")),
            channel(.75,color("FF6592")),channel(1,color("B25AFF"))
        })
    else
        self.trail.Color=ColorSequence.new(tint,color("FFF8C0"))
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
-- cage never trails a fast plunge by a frame)
function Cage:Follow()
    if self.closed or self.flat or not self.entry then return end
    if self.link:IsDescendantOf(workspace) then follow(self) end
end

-- Cage.newFlat only: place the basket (its ring's centre) yourself
function Cage:PivotTo(pose)
    if self.closed then return end
    self.model:PivotTo(pose)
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
    basket(self)
    if options.scale then
        local scale=math.clamp(options.scale,.2,4)
        self.model:ScaleTo(scale)
        self.board.Size=UDim2.fromScale(1.25*scale,1.25*scale)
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
    local self=setmetatable({flat=true,parent=parent,model=Instance.new("Model")},Cage)
    self.model.Name="BaitCage"
    basket(self)
    if options.scale then self.model:ScaleTo(math.clamp(options.scale,.2,4)) end
    return self
end

return Cage
