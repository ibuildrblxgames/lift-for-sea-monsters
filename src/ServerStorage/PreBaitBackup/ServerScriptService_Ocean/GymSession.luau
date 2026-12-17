-- Server-only. Use one instance per session-locked player profile.
-- All actions are synchronous. No DataStore calls, remotes or animation callbacks inside this module.
local Strength = require(game:GetService("ReplicatedStorage"):WaitForChild("Ocean"):WaitForChild("Strength"))
local Cash = require(game:GetService("ReplicatedStorage"):WaitForChild("Ocean"):WaitForChild("BigCash"))
local Gym = {}
Gym.__index = Gym
local function check(p)
    assert(Cash.valid(p.Cash), "Use the canonical string wallet")
    Strength.reach(p.Strength)
    local g = p.Gym
    assert(g.schema == 1, "Map the existing gym save before installing")
    Strength.bar(g.barId)
    local needed = Strength.needed(g.level)
    assert(type(g.xp) == "number" and g.xp % 1 == 0 and g.xp >= 0 and g.xp < needed, "Invalid saved level progress")
end

-- Run once under the game's existing profile migration. Pass only verified manual purchases.
-- A preexisting genuine XP level can be mapped separately from a legacy automatic equipment tier.
function Gym.initialize(profile, verifiedBar, genuineLevel, xpInLevel)
    if profile.Gym ~= nil then check(profile); return false end
    local g = {schema=1, barId=verifiedBar or 1, level=genuineLevel or 1, xp=xpInLevel or 0}
    check({Cash=profile.Cash, Strength=profile.Strength, Gym=g})
    profile.Gym=g
    return true
end

function Gym.new(profile, newToken)
    check(profile)
    assert(type(newToken) == "function")
    return setmetatable({p=profile, token=newToken, lastTime=-1}, Gym)
end

function Gym:clear()
    self.start=nil
    self.pending=nil
end

function Gym:state(mult)
    local p = self.p
    local g = p.Gym
    local current = Strength.bar(g.barId)
    local offer = Strength.bars[g.barId + 1]
    local ds, dx = Strength.gain(g.barId, mult)
    return {
        barId=g.barId, barName=current.name, xp=g.xp, level=g.level, needed=Strength.needed(g.level),
        strength=p.Strength, reach=Strength.reach(p.Strength), strengthGain=ds, xpGain=dx,
        cashLabel="$"..Cash.short(p.Cash), active=self.start ~= nil,
        nextName=offer and offer.name, nextCostLabel=offer and ("$"..Cash.short(offer.price)),
        affordable=offer ~= nil and Cash.compare(p.Cash,offer.price) >= 0,
    }
end

-- now comes from one monotonic clock. 'Tick' must only be sent by the server scheduler.
-- canUse, multiplier and exact cash are server facts. A server-owned token binds the displayed price.
function Gym:step(now, verb, token, canUse, mult)
    assert(type(now)=="number" and now>=self.lastTime and now<math.huge)
    self.lastTime=now
    assert(mult==1 or mult==2)
    local p = self.p
    local g = p.Gym
    local function reply(message, key, event)
        local result = self:state(mult)
        result.message=message
        result.quote=key
        result.purchased=event=="Purchase"
        return result,event
    end
    if verb=="Cancel" then self.pending=nil; return reply() end
    if verb=="Stop" then
        self.start=nil
        return reply()
    end
    if not canUse then
        self:clear()
        return reply("Stand at your pull-up bar.")
    end
    if verb=="Sync" then return reply() end
    if verb=="Start" then
        self.pending=nil
        -- Repeated starts cannot create parallel timers, grant upfront XP or accelerate a rep.
        if not self.start then self.start={at=now, bar=g.barId, mult=mult} end
        return reply()
    end
    if verb=="Tick" then
        local t=self.start
        if not t or now-t.at < Strength.repSeconds then return nil end
        if g.barId~=t.bar then self:clear(); return reply("Bar changed. Start again.") end
        -- Award once. A delayed frame cannot accumulate a backlog of instant reps.
        local strength,level,xp=Strength.complete(p.Strength,g.level,g.xp,t.bar,math.min(t.mult,mult))
        p.Strength,g.level,g.xp=strength,level,xp
        self.start={at=now,bar=g.barId,mult=mult}
        return reply(nil,nil,"Rep")
    end
    if self.start then return reply("Release to change bars.") end
    local offer=Strength.bars[g.barId+1]
    if not offer then self.pending=nil; return reply("Keep training for more Strength.") end
    if verb=="Quote" then
        self.pending=nil
        if Cash.compare(p.Cash,offer.price)<0 then return reply("You need $"..Cash.short(offer.price)..".") end
        local key=self.token()
        assert(type(key)=="string" and #key>0 and #key<=90)
        self.pending={key=key,from=g.barId,id=offer.id,price=offer.price,expires=now+15}
        return reply(nil,key)
    end
    if verb=="Buy" then
        local q=self.pending
        self.pending=nil
        if not q or now>=q.expires or token~=q.key or q.from~=g.barId or q.id~=offer.id or q.price~=offer.price then
            return reply("Review the latest price.")
        end
        if Cash.compare(p.Cash,q.price)<0 then return reply("Insufficient cash.") end
        -- This is the ONLY equipment change in a loaded profile. Save both fields together.
        local after=Cash.sub(p.Cash,q.price)
        p.Cash,g.barId=after,q.id
        return reply(nil,nil,"Purchase")
    end
    return reply("Unknown gym action.")
end

return Gym
