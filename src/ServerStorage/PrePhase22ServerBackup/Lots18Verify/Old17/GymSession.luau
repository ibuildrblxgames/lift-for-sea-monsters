-- Server-only. Use one instance per session-locked player profile.
-- All actions are synchronous. No DataStore calls, remotes or animation callbacks inside this module.
--
-- Phase 10b (the owner's "pull-up bar like the reference"): training is AUTOMATIC. One Start, then
-- the server's scheduler ('Tick') completes one rep every Strength.repSeconds until Stop, until the
-- player may not use the bar any more (canUse = false: away, a lift, a pending catch, gone) or the
-- bar changes. The client holds nothing and sends no heartbeat.
-- The x2 XP bonus: while training (and only when a `random` source was given to Gym.new) the
-- session OFFERS a bonus now and then: a single-use token that lives Strength.bonus.offerSeconds.
-- 'Bonus' with exactly that token, in time, while still training, doubles the XP (never the
-- Strength) of every rep completed in the next Strength.bonus.boostSeconds. It multiplies with the
-- workout entitlement. A wrong, late or repeated token changes nothing. The next offer comes
-- minGap .. maxGap seconds after the previous one was claimed or ran out.
--
-- Phase 12 (the Ocean-Economy kit, "Fast reps, kit pacing"): the bars give the kit's Strength and
-- XP per kit rep of 1.5 s; a rep of this session (every Strength.repSeconds = 0.6 s) is worth
-- exactly Strength.pace (2/5) of it. The fifths that are not a whole point yet live in the SAVED
-- gym table, `Gym.carryS` and `Gym.carryX` (whole numbers 0..4, a missing field is 0), so nothing
-- is rounded away and nothing is lost by Stop / Start, a purchase, a save or a rejoin:
-- Strength.paced is the one place that awards. state.rep carries the whole amounts THAT rep gave
-- (Strength may be 0); state.strengthGain / xpGain / nextStrengthGain / nextXpGain stay the bar's
-- kit value x workout multiplier (per 1.5 s of training); the *PerMinute fields are exact.
local Strength = require(game:GetService("ReplicatedStorage"):WaitForChild("Ocean"):WaitForChild("Strength"))
local Cash = require(game:GetService("ReplicatedStorage"):WaitForChild("Ocean"):WaitForChild("BigCash"))
local Gym = {}
Gym.__index = Gym
local BONUS = Strength.bonus
local PACE = Strength.pace
local EPSILON = 1e-6 -- clock values are doubles: 3 x 0.6 must count as three rep times
local SLACK = 0.1 -- a rep that completes at most this late keeps the cadence exact (no drift per frame)
-- a saved carry: missing (= 0) or a whole number 0 .. PACE.den - 1
local function carryOk(value)
    return value == nil or (type(value) == "number" and value % 1 == 0 and value >= 0 and value < PACE.den)
end
local function check(p)
    assert(Cash.valid(p.Cash), "Use the canonical string wallet")
    Strength.reach(p.Strength)
    local g = p.Gym
    assert(g.schema == 1, "Map the existing gym save before installing")
    Strength.bar(g.barId)
    local needed = Strength.needed(g.level)
    assert(type(g.xp) == "number" and g.xp % 1 == 0 and g.xp >= 0 and g.xp < needed, "Invalid saved level progress")
    assert(carryOk(g.carryS) and carryOk(g.carryX), "Invalid saved rep carry")
end

-- Run once under the game's existing profile migration. Pass only verified manual purchases.
-- A preexisting genuine XP level can be mapped separately from a legacy automatic equipment tier.
function Gym.initialize(profile, verifiedBar, genuineLevel, xpInLevel)
    if profile.Gym ~= nil then check(profile); return false end
    local g = {schema=1, barId=verifiedBar or 1, level=genuineLevel or 1, xp=xpInLevel or 0, carryS=0, carryX=0}
    check({Cash=profile.Cash, Strength=profile.Strength, Gym=g})
    profile.Gym=g
    return true
end

-- newToken() -> a fresh server-made string (purchase quotes and bonus offers).
-- random() -> a number in [0, 1): when the next bonus is offered. nil = this session never offers one.
function Gym.new(profile, newToken, random)
    check(profile)
    assert(type(newToken) == "function")
    assert(random == nil or type(random) == "function")
    return setmetatable({p=profile, token=newToken, random=random, lastTime=-1, boostUntil=0, reps=0}, Gym)
end

-- Training, the purchase offer and the bonus offer end. A boost already earned keeps running out
-- on the clock (it is time, not a claim).
function Gym:clear()
    self.start=nil
    self.pending=nil
    self.offer=nil
    self.nextOffer=nil
end

function Gym:gap()
    local u = self.random()
    assert(type(u) == "number" and u == u, "Invalid bonus random")
    return BONUS.minGap + (BONUS.maxGap - BONUS.minGap) * math.clamp(u, 0, 1)
end

function Gym:state(mult)
    local p = self.p
    local g = p.Gym
    local now = self.lastTime
    local current = Strength.bar(g.barId)
    local offer = Strength.bars[g.barId + 1]
    local ds, dx = Strength.gain(g.barId, mult)
    local bonus = self.offer
    local boost = self.boostUntil - now
    local perMinuteS, perMinuteX = Strength.perMinute(g.barId, mult)
    local nextStrength, nextXp, nextPerMinuteS, nextPerMinuteX
    if offer then
        nextStrength, nextXp = Strength.gain(offer.id, mult)
        nextPerMinuteS, nextPerMinuteX = Strength.perMinute(offer.id, mult)
    end
    return {
        barId=g.barId, barName=current.name, xp=g.xp, level=g.level, needed=Strength.needed(g.level),
        strength=p.Strength, reach=Strength.reach(p.Strength), strengthGain=ds, xpGain=dx,
        cashLabel="$"..Cash.short(p.Cash), active=self.start ~= nil,
        nextName=offer and offer.name, nextCostLabel=offer and ("$"..Cash.short(offer.price)),
        affordable=offer ~= nil and Cash.compare(p.Cash,offer.price) >= 0,
        -- phase 10b
        auto=true, repSeconds=Strength.repSeconds, reps=self.reps,
        nextStrengthGain=nextStrength, nextXpGain=nextXp,
        bonus=(bonus ~= nil and now < bonus.expires) and {token=bonus.token, seconds=bonus.expires-now, multiplier=BONUS.xp} or nil,
        boostLeft=boost > 0 and boost or 0, boostSeconds=BONUS.boostSeconds,
        xpBoost=boost > 0 and BONUS.xp or 1,
        -- phase 12: strengthGain / xpGain (and next*) are per kit rep (Strength.kitRepSeconds); a rep
        -- of this session gives pace.num / pace.den of them, the rest is carried in fifths
        pace={num=PACE.num, den=PACE.den}, kitRepSeconds=Strength.kitRepSeconds,
        strengthPerMinute=perMinuteS, xpPerMinute=perMinuteX,
        nextStrengthPerMinute=nextPerMinuteS, nextXpPerMinute=nextPerMinuteX,
        carryS=g.carryS or 0, carryX=g.carryX or 0,
    }
end

-- now comes from one monotonic clock. 'Tick' must only be sent by the server scheduler.
-- canUse, multiplier and exact cash are server facts. A server-owned token binds the displayed price.
-- Returns state, event. event: "Rep" (state.rep = the whole Strength and XP that rep gave), "Purchase", "Offer" (a bonus
-- was offered), "Expired" (it ran out), "Bonus" (it was claimed), "End" (training stopped) or nil.
function Gym:step(now, verb, token, canUse, mult)
    assert(type(now)=="number" and now>=self.lastTime and now<math.huge)
    self.lastTime=now
    assert(mult==1 or mult==2)
    local p = self.p
    local g = p.Gym
    local function reply(message, key, event, rep)
        local result = self:state(mult)
        result.message=message
        result.quote=key
        result.purchased=event=="Purchase"
        result.rep=rep
        return result,event
    end
    if verb=="Cancel" then self.pending=nil; return reply() end
    if verb=="Stop" then
        local was=self.start ~= nil
        self.start=nil
        self.offer=nil
        self.nextOffer=nil
        return reply(nil,nil,was and "End" or nil)
    end
    if not canUse then
        local was=self.start ~= nil
        self:clear()
        return reply("Stand at your pull-up bar.",nil,was and "End" or nil)
    end
    if verb=="Sync" then return reply() end
    if verb=="Start" then
        self.pending=nil
        -- Repeated starts cannot create parallel timers, grant upfront XP, accelerate a rep or
        -- bring the next bonus closer.
        if not self.start then
            self.start={at=now, bar=g.barId, mult=mult}
            self.reps=0
            self.offer=nil
            self.nextOffer=self.random and now+self:gap() or nil
        end
        return reply()
    end
    if verb=="Bonus" then
        local o=self.offer
        if not self.start or not o or type(token)~="string" or token~=o.token or now>=o.expires then
            return reply() -- wrong, late or repeated: nothing (the scheduler retires a dead offer)
        end
        -- Single use: the offer is gone before anything is granted.
        self.offer=nil
        self.boostUntil=now+BONUS.boostSeconds
        self.nextOffer=now+self:gap()
        return reply(nil,nil,"Bonus")
    end
    if verb=="Tick" then
        local t=self.start
        if not t then return nil end
        local event=nil
        local o=self.offer
        if o and now>=o.expires then
            self.offer=nil
            self.nextOffer=now+self:gap()
            event="Expired"
        end
        if not self.offer and self.nextOffer and now>=self.nextOffer and now>=self.boostUntil then
            local key=self.token()
            assert(type(key)=="string" and #key>0 and #key<=90)
            self.offer={token=key, expires=now+BONUS.offerSeconds}
            self.nextOffer=nil
            event="Offer"
        end
        if now-t.at < Strength.repSeconds-EPSILON then
            if event then return reply(nil,nil,event) end
            return nil
        end
        if g.barId~=t.bar then self:clear(); return reply("Bar changed. Start again.",nil,"End") end
        -- Award once. A delayed frame cannot accumulate a backlog of instant reps.
        local m=math.min(t.mult,mult)
        local boosted=now<self.boostUntil
        local extra=boosted and BONUS.xp or 1
        local before=g.level
        -- one fast rep = pace.num / pace.den of the bar's kit rep, exact: the fifths are carried in the save
        local strength,level,xp,carryS,carryX,ds,dx=Strength.paced(p.Strength,g.level,g.xp,t.bar,m,extra,g.carryS,g.carryX)
        p.Strength,g.level,g.xp,g.carryS,g.carryX=strength,level,xp,carryS,carryX
        local due=t.at+Strength.repSeconds
        self.start={at=(now-due<=SLACK) and due or now, bar=g.barId, mult=mult}
        self.reps+=1
        return reply(nil,nil,"Rep",{strength=ds, xp=dx, boosted=boosted, multiplier=extra, levels=level-before})
    end
    if self.start then return reply("Press STOP to change bars.") end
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
        -- (No Strength, XP or level comes with it, and the rep carry stays as it is.)
        local after=Cash.sub(p.Cash,q.price)
        p.Cash,g.barId=after,q.id
        return reply(nil,nil,"Purchase")
    end
    return reply("Unknown gym action.")
end

return Gym
