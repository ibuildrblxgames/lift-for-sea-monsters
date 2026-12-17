-- Bind one dedicated RemoteFunction on the server. One writer per live profile.
local Service = {}
Service.__index = Service

local costs = {Inventory=4, Quote=3, Fuse=3, Start=2}
local function fail(message)
    return {ok=false,error=message}
end

local function invoke(self, player, action, payload, ...)
    if self.dead then return fail("Unavailable.") end
    local now = self.rules.now()
    local bucket = self.buckets[player]
    if not bucket then
        bucket = {at=now, balance=24}
        self.buckets[player] = bucket
    end
    bucket.balance = math.min(24, bucket.balance + math.max(0,now-bucket.at)*12)
    bucket.at = now
    local cost = if type(action) == "string" then costs[action] or 1 else 1
    if bucket.balance < cost then return fail("Slow down and try again.") end
    bucket.balance -= cost
    if bucket.busy then return fail("Please wait for your last action.") end
    if select("#",...) > 0 then return fail("Unexpected arguments.") end
    bucket.busy = true
    local success,reply = pcall(function()
        local req,reason = self.rules:prepare(action,payload)
        if not req then return fail(reason) end
        if action == "Quote" or action == "Fuse" or action == "Inventory" then
            if self.host.fusionEnabled and not self.host.fusionEnabled() then
                return fail("Fusion Lab is closed.")
            end
            if self.host.canFuse(player) ~= true then return fail("Visit your fusion station first.") end
        elseif action~="Skip" and self.host.baitRunEnabled and not self.host.baitRunEnabled() then
            return fail("Bait Run is closed. Your fish is safe.")
        end
        if self.dead then return fail("Unavailable.") end
        return self.host.atomic(player,req,function(draft)
            return self.rules:apply(draft,req)
        end)
    end)
    bucket.busy = false
    if not success or type(reply) ~= "table" or type(reply.ok) ~= "boolean" then
        if self.host.report then
            pcall(self.host.report, player, if success then "Invalid transaction result" else tostring(reply))
        end
        return fail("Game data unavailable. Please retry.")
    end
    return reply
end

function Service.new(remote, host, rules)
    assert(remote and type(host.atomic)=="function" and type(host.canFuse)=="function" and rules)
    local self = setmetatable({remote=remote, host=host, rules=rules, dead=false,
        buckets=setmetatable({},{__mode="k"})}, Service)
    remote.OnServerInvoke = function(player,...)
        return invoke(self,player,...)
    end
    return self
end

function Service:destroy()
    if self.dead then return end
    self.dead = true
    self.remote.OnServerInvoke = nil
    table.clear(self.buckets)
end

return table.freeze(Service)
