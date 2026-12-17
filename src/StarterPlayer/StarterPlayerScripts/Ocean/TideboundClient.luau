--!nonstrict
-- Optional presentation extension of the existing Ocean controller. This client never rolls
-- a second catch or applies a wallet delta. The live Snapshot remains the source of truth.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Ocean = ReplicatedStorage:WaitForChild("Ocean")
local FishFactory = require(Ocean:WaitForChild("FishFactory"))
local BaitModel = require(Ocean:WaitForChild("BaitModel"))
local CameraRig = require(script.Parent.CameraRig)
local Sfx = require(script.Parent.Sfx)
local Client = {}
Client.__index = Client

local fishFacing = CFrame.Angles(0, math.pi/2, 0)
local fallbackSounds = {
    Move="tick", Clear="perfect", Hit="thud", Bite="clack", Win="reveal",
    Miss="deny", Tap="click", Select="pop", Rush="bubble", Charge="charge", Fusion="boost",
}

-- The existing factory points down -Z. Wrap each newly built clone in an aligned,
-- -X-facing display model so the camera, bite movement and rank effects all agree.
local function displayFish(id, copy)
    copy = copy or {}
    local model = FishFactory.build(id, {
        viewport=true, length=6, tier=copy.tier, size=copy.size, mutation=copy.mutation,
    })
    if model:GetAttribute("Missing") then model:Destroy() return nil end
    for _, part in ipairs(model:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored = true
            part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
        end
    end
    model:PivotTo(fishFacing)
    local display = Instance.new("Model")
    display.Name = "Tidebound_" .. id
    display.WorldPivot = CFrame.identity
    model.Parent = display
    return display
end

function Client.new(options)
    local kit = ReplicatedStorage:WaitForChild("Tidebound", 12)
    if not kit then return nil end
    local action = kit:WaitForChild("Action", 15)
    if not action then return nil end
    local Controller = require(kit:WaitForChild("Client"):WaitForChild("Controller"))
    local self = setmetatable({ dead=false, hasChecked=false }, Client)
    self.ui = Controller.new({
        remote=action, fish=displayFish, bait=BaitModel.build, parent=options.playerGui,
        cash=options.money, reduced=CameraRig.reducedMotion == true,
        canOpen=options.canOpen, onModal=options.onModal,
    })
    -- The factory knows how to animate both the original rigid fish and the
    -- newer Motor6D rigs. Only run this on static-scale Lab previews. The dive
    -- uses its own moving/zooming display pivot.
    self.ui.ctx.swim = function(display, t)
        local fish = display:FindFirstChildWhichIsA("Model")
        if fish then FishFactory.pose(fish, fishFacing, t, {mode="idle", speed=.72}) end
    end
    -- Authorized custom clips take priority. Until their asset IDs are set, use
    -- the game's own existing cues instead of shipping a silent experience.
    local custom = self.ui.ctx.sound
    local ids = require(kit.Shared.AudioIds)
    self.ui.ctx.sound = function(key, source)
        if not Sfx.enabled then return nil end
        if tostring(ids[key] or ""):match("%d+$") then return custom(key, source) end
        if fallbackSounds[key] then Sfx.play(fallbackSounds[key], { volume=.78 }) end
        return nil
    end
    -- Watch only the hub's direct children, avoiding a descendant scan of the
    -- whole ocean. Rebuilding the world or streaming the lab in rebinds it.
    local function mount(station)
        if station.Name ~= "FusionLab" or not station:IsA("Model") then return end
        local console = station:WaitForChild("Console", 8)
        if not console or not console:WaitForChild("TideboundOpen", 8) then return end
        if self.dead or not station:IsDescendantOf(workspace) then return end
        self.ui:attach(station)
    end
    local function watchWorld(world)
        if self.dead or world.Name ~= "Ocean" then return end
        if self.watch then self.watch:Disconnect() end
        self.watch = world.ChildAdded:Connect(mount)
        local existing = world:FindFirstChild("FusionLab")
        if existing then task.spawn(mount, existing) end
    end
    self.worldLink = workspace.ChildAdded:Connect(watchWorld)
    local world = workspace:FindFirstChild("Ocean")
    if world then watchWorld(world) end
    return self
end

-- Run in the existing show coroutine just before the original reveal's Landed
-- call. The reveal's own timeout starts afterwards, never during the bonus.
function Client:encounter(result, alive)
    if self.dead or self.ui:busy() or type(result.baitRun) ~= "table" or not alive() then return end
    local offer = result.baitRun
    if offer.id ~= result.speciesId or type(offer.uid) ~= "string" then return end
    local deadline = os.clock() + 30
    if not self.ui:offer(offer) then return end
    while alive() and self.ui.activeUid == offer.uid and os.clock() < deadline do
        RunService.Heartbeat:Wait()
    end
    if self.ui.activeUid == offer.uid then self.ui:cancel() end
end

-- A single pending-offer check on join. Recheck activity after the RPC, since a
-- player can start a new lift or open a shop while waiting for a reply.
function Client:checkOnce()
    if self.dead or self.hasChecked or self.ui:busy() or not self.ui.canOpen() then return end
    self.hasChecked = true
    task.spawn(function() self.ui:resume() end)
end

function Client:cancel()
    self.ui:cancel()
end

function Client:destroy()
    if self.dead then return end
    self.dead = true
    self.worldLink:Disconnect()
    if self.watch then self.watch:Disconnect() end
    self.ui:destroy()
end

return table.freeze(Client)
