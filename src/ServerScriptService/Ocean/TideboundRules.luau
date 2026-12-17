-- All actions operate on a locked, private profile draft. Never send a draft to a client.
local Rules = {}
Rules.__index = Rules

local function denied(reason)
    return {ok = false, error = reason}
end

local function integer(value, minimum, maximum)
    return type(value) == "number" and value >= minimum and value <= maximum and value % 1 == 0
end

local function validKey(value)
    return type(value) == "string" and #value > 0 and #value <= 160 and not value:find("%c")
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for k,v in pairs(value) do result[k] = copy(v) end
    return result
end

local function equal(a, b)
    if type(a) ~= "table" then return a == b end
    if type(b) ~= "table" then return false end
    for k,v in pairs(a) do
        if not equal(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

local function getState(profile)
    if profile.tidebound == nil then profile.tidebound = {} end
    local state = profile.tidebound
    assert(state.version == nil or state.version == 1, "Unsupported Tidebound profile version")
    state.version = 1
    if state.counter == nil then state.counter = 0 end
    assert(integer(state.counter, 0, 4), "Invalid encounter counter")
    return state
end

-- Bounded replay receipts. Evicted tokens can never become valid again.
local function replay(history, token)
    if history then
        for _,record in ipairs(history) do
            if record.token == token then return copy(record.response) end
        end
    end
end

local function remember(state, key, token, response)
    local history = state[key] or {}
    if #history >= 12 then table.remove(history, 1) end
    table.insert(history, {token = token, response = copy(response)})
    state[key] = history
    return response
end

-- Catalog IDs are the actual game IDs. The Cash adapter is the sole route to the
-- kit's own species, rarity, map-version and pre-expansion calculations.
function Rules.new(deps)
    assert(deps.Cash.baseRecordRate and deps.Profile and deps.guid and deps.now)
    return setmetatable({cash=deps.Cash.BigCash, income=deps.Cash,
        profile=deps.Profile, species=deps.species or {}, guid=deps.guid, now=deps.now}, Rules)
end

-- Every occupied aquarium slot earns. Protect pinned and featured copies. Empty
-- positions are false and must never be removed or compacted.
local function checkBag(slots)
    local bag={}
    for index=1,#slots do
        local f=slots[index]
        if f then
            assert(integer(f.uid,1,2^53-1), "Bad tank UID")
            local key=tostring(f.uid)
            assert(not bag[key], "Duplicate tank UID")
            bag[key]=f
        end
    end
    return bag
end

local function validateSelection(uids)
    if type(uids) ~= "table" then return false end
    local seen = {}
    for key,uid in pairs(uids) do
        if not integer(key, 1, 3) or not validKey(uid) or seen[uid] then return false end
        seen[uid] = true
    end
    return uids[1] ~= nil and uids[2] ~= nil and uids[3] ~= nil
end

local function specimen(self, f, profile)
    local id=f.speciesId
    local evo=f.evolution or 0
    local stage=self.income.stageOf(id)
    if not stage or not integer(evo,0,4) then return nil end
    local tier=self.income.tierName(f.tierName) or self.income.legacyTier(id)
    if not tier then return nil end
    local rate=self.income.recordRate(f, self.profile.cosmicStage(profile))
    if not self.cash.valid(rate) then return nil end
    local reason
    if f.pinned or f.locked then reason="Pinned"
    elseif profile.featured==f.uid then reason="Featured"
    elseif f.favorite or f.favourite or f.equipped or f.trading or f.protected or f.mini
        or f.reserved or f.listed or f.pendingSale or f.tutorial or f.bound then reason="Reserved"
    elseif evo==4 then reason="Max evolution" end
    local pos
    for i,item in ipairs(profile.slots) do
        if item and item.uid==f.uid then pos=i break end
    end
    local carried=profile.pendingCatch~=nil and profile.pendingCatch.uid==f.uid
    return {slot=if carried then 0 else pos,carried=carried,uid=tostring(f.uid), id=id,
        name=f.name or (self.species[id] and self.species[id].name) or id, tier=tier, stage=stage,
        mutation=f.mutation, size=f.size, yieldPct=f.yieldPct or 100, evolution=evo,
        rate=rate, blocked=reason}
end

local function inventory(self, profile)
    checkBag(profile.slots)
    local fish={}
    local pending=profile.pendingCatch
    if pending then
        local row=specimen(self,pending,profile)
        if row then table.insert(fish,row) end
    end
    for _,f in ipairs(profile.slots) do
        if f and (not pending or (f.speciesId==pending.speciesId and f.tier==pending.tier
            and (f.evolution or 0)==(pending.evolution or 0))) then
            local row=specimen(self,f,profile)
            if row then table.insert(fish,row) end
        end
    end
    return {ok=true, fish=fish}
end

-- First input wins an exact tie. The quoted UID remains visible to the player.
local function plan(self, profile, uids)
    local bag = checkBag(profile.slots)
    if profile.pendingCatch then
        local key=tostring(profile.pendingCatch.uid)
        if not table.find(uids,key) or bag[key] or self.profile.firstEmptySlot(profile) then
            return nil,"Select your carried fish and two matching tank fish."
        end
        bag[key]=profile.pendingCatch
    end
    local inputs, rows, leader, top, paid = {}, {}, nil, nil, false
    for i,uid in ipairs(uids) do
        local f = bag[uid]
        local row = f and specimen(self, f, profile)
        if not row or row.blocked then return nil, "A fish is unavailable. Refresh your tank." end
        local first = rows[1]
        if first and (first.id ~= row.id or first.tier ~= row.tier or first.evolution ~= row.evolution) then
            return nil, "Match species, rarity and evolution on all three fish."
        end
        local base = self.income.baseRecordRate(f, self.profile.cosmicStage(profile))
        if not top or self.cash.compare(base, top) > 0 then
            leader, top = f, base
        end
        paid = paid or f.paid == true or f.paidDerived == true
        inputs[i],rows[i] = f,row
    end
    local result = copy(leader)
    result.evolution = rows[1].evolution + 1
    if paid then result.paid, result.paidDerived = true, true end
    local output = assert(specimen(self, result, profile))
    if output.carried then
        output.slot=math.huge
        for _,row in ipairs(rows) do
            if not row.carried then output.slot=math.min(output.slot,row.slot) end
        end
        output.carried=false
    end
    assert(output.rate == self.cash.mulSmall(top, 2 ^ result.evolution))
    local removed = {}
    for _,uid in ipairs(uids) do
        if uid ~= tostring(leader.uid) then table.insert(removed, uid) end
    end
    return {inputs=inputs, rows=rows, output=output, result=result, removed=removed}
end

local function quote(self, profile, state, req)
    local p,reason = plan(self, profile, req.uids)
    if not p then return denied(reason) end
    local combined = self.cash.add(self.cash.add(p.rows[1].rate, p.rows[2].rate), p.rows[3].rate)
    local expiresAt = req.time + 30
    -- Keep one server-only snapshot. Reject changes to ANY input field on confirm.
    state.quote = {token=req.token, uids=copy(req.uids), inputs=copy(p.inputs),
        stage=self.profile.cosmicStage(profile), output=copy(p.output), expiresAt=expiresAt,
        carriedUid=profile.pendingCatch and tostring(profile.pendingCatch.uid) or nil}
    return {ok=true, token=req.token, keepUid=p.output.uid, rate=p.output.rate, combined=combined,
        evolution=p.output.evolution, expiresAt=expiresAt, inputs=p.rows, removed=p.removed}
end

local function fuse(self, profile, state, req)
    local receipt = replay(state.fusions, req.token)
    if receipt then return receipt end
    local q = state.quote
    if not q or q.token ~= req.token or req.time >= q.expiresAt then
        return denied("Preview expired. Check the three fish again.")
    end
    if q.carriedUid~=(profile.pendingCatch and tostring(profile.pendingCatch.uid) or nil) then
        return denied("Your carried catch changed. Check the tank.")
    end
    local p = plan(self, profile, q.uids)
    if not p or self.profile.cosmicStage(profile) ~= q.stage or not equal(q.inputs, p.inputs) or not equal(q.output,p.output) then
        return denied("Your fish changed. Preview them again.")
    end
    local receipt={ok=true,fish=p.output,removed=p.removed,carriedUid=q.carriedUid}
    assert(self.profile.applyFusion(profile, receipt))
    state.quote=nil
    return remember(state,"fusions",req.token,receipt)
end

local function prune(state, now)
    if state.quote and now >= state.quote.expiresAt then state.quote = nil end
    local offers = state.offers or {}
    for i=#offers,1,-1 do
        if now >= offers[i].expiresAt then table.remove(offers, i) end
    end
    state.offers = offers
    return offers
end

local function publicOffer(offer)
    return {uid=offer.uid, id=offer.id, baitId=offer.baitId, stage=offer.stage,
        size=offer.size,mutation=offer.mutation,bonus=offer.bonus, expiresAt=offer.expiresAt}
end

-- Run in the original, non-yielding new-catch branch after pendingFrom. This
-- ordinal is independent of both session-local UIDs and the bait shop's serial.
function Rules:onCatch(profile, fish, lureId)
    if not fish or fish~=profile.pendingCatch or fish.boosted or fish.feast then return nil end
    local catches=profile.catches
    assert(integer(catches,1,2^53-1))
    local state=getState(profile)
    if catches<=(state.lastCatch or 0) then return nil end
    local sequence=math.max(profile.manualSequence or 0,state.lastSerial or 0)+1
    local now=self.now()
    local offers=prune(state,now)
    local offer
    if state.counter==4 and #offers<3 then
        local base=self.income.baseRecordRate(fish,self.profile.cosmicStage(profile))
        if not self.cash.valid(base) then return nil end
        offer={uid="run-"..sequence,id=fish.speciesId,stage=self.income.stageOf(fish.speciesId),
            baitId=lureId or fish.baitId, size=fish.size,mutation=fish.mutation,
            bonus=self.cash.mulSmall(base,30),expiresAt=now+60}
        table.insert(offers,offer)
        state.counter=0
    else
        state.counter=math.min(4,state.counter+1)
    end
    profile.manualSequence=sequence
    state.lastSerial,state.lastCatch=sequence,catches
    return offer and publicOffer(offer)
end

-- A baited commit can be retried. Resolve the invitation by ordinal only after
-- the existing BaitService has returned the saved pending catch.
function Rules:currentOffer(profile)
    local state=profile.tidebound
    if not state or state.lastCatch~=profile.catches then return nil end
    for _,v in ipairs(state.offers or {}) do
        if v.uid=="run-"..profile.manualSequence and v.expiresAt>self.now() then return publicOffer(v) end
    end
end

-- Layout is selected once on the server. Neighboring waves never share a safe lane.
local function pattern(seed, startAt)
    local hash = 7
    for i=1,#seed do hash = (hash*131 + seed:byte(i)) % 2147483647 end
    local hazards = {"Rock","Mine","Shark"}
    local waves,lane = {},2
    for i=1,4 do
        hash = (hash * 48271) % 2147483647
        lane = (lane + hash % 2) % 3 + 1
        local hazard = hazards[1 + (math.floor(hash / 2) + i) % 3]
        waves[i] = {at=startAt + i*1.5, lane=lane, hazard=hazard}
    end
    return waves
end

local function scoreUntil(round, now)
    while round.count < #round.waves do
        local wave = round.waves[round.count + 1]
        if now < wave.at then break end
        if round.lane == wave.lane then round.passed += 1 end
        round.count += 1
    end
end

local function dive(self, profile, state, req)
    local action,uid,now = req.action,req.uid,req.time
    local offers = prune(state, now)
    if action == "Pending" then
        return {ok=true, offer=if offers[1] then publicOffer(offers[1]) else nil}
    end
    if action == "Bite" then
        local prior = replay(state.bites, uid)
        if prior then return prior end
    elseif action == "Skip" then
        local prior = replay(state.skips, uid)
        if prior then return prior end
    end
    local index,offer
    for i,entry in ipairs(offers) do
        if entry.uid == uid then index,offer = i,entry break end
    end
    if not offer then return denied("Dive closed. Your original catch is safe.") end
    if action == "Skip" then
        table.remove(offers,index)
        return remember(state,"skips",uid,{ok=true})
    end
    local round = offer.round
    if action == "Start" then
        if not round then
            if offers[1].round then return denied("Finish your current dive first.") end
            local startAt = now + 1.5
            local waves = pattern(req.seed, startAt)
            round = {startAt=startAt, waves=waves, biteAt=waves[4].at + 1.6,
                window=0.35, lane=2, count=0, passed=0}
            offer.round = round
            -- Initial invitation and active dive have separate deadlines.
            offer.expiresAt = round.biteAt + 4
            table.remove(offers,index)
            table.insert(offers,1,offer)
        end
        local reply = publicOffer(offer)
        reply.ok, reply.startAt, reply.waves = true, round.startAt, copy(round.waves)
        reply.biteAt, reply.window, reply.lane = round.biteAt, round.window, round.lane
        return reply
    end
    if not round then return denied("Start your dive first.") end
    if action == "Move" then
        if now >= round.waves[4].at then return denied("Swimming complete. Time your bite!") end
        scoreUntil(round, now) -- a late input cannot rewrite an earlier impact
        round.lane = req.lane
        return {ok=true, lane=round.lane, passed=round.passed}
    end
    if now < round.waves[4].at then return denied("Swim past all four waves first.") end
    scoreUntil(round, now)
    local delta = now - round.biteAt
    local timed = delta >= -round.window and delta <= round.window + 0.12
    local won = timed and round.passed >= 3
    local reward = if won then offer.bonus else "0"
    if won then profile.coins = self.cash.add(profile.coins, reward) end
    table.remove(offers,index)
    return remember(state,"bites",uid,{ok=true, won=won, passed=round.passed,
        timed=timed, reward=reward})
end

local schema = {
    Inventory={}, Quote={uids=true}, Fuse={token=true}, Pending={},
    Start={uid=true}, Move={uid=true,lane=true}, Bite={uid=true}, Skip={uid=true},
}

-- Prepare outside the draft. The same validated request may be retried safely.
function Rules:prepare(action, payload)
    local keys = type(action) == "string" and schema[action]
    if not keys or type(payload) ~= "table" then return nil, "Invalid request." end
    for key in pairs(payload) do
        if not keys[key] then return nil, "Unexpected request field." end
    end
    local request = {action=action, time=self.now()}
    if keys.uid then
        if not validKey(payload.uid) then return nil, "Invalid fish." end
        request.uid = payload.uid
    end
    if action == "Move" then
        if not integer(payload.lane,1,3) then return nil, "Choose a valid lane." end
        request.lane = payload.lane
    elseif action == "Quote" then
        if not validateSelection(payload.uids) then return nil, "Choose three different fish." end
        request.uids = table.clone(payload.uids)
        request.token = self.guid()
        assert(validKey(request.token))
    elseif action == "Fuse" then
        if not validKey(payload.token) then return nil, "Preview the fusion first." end
        request.token = payload.token
    elseif action == "Start" then
        request.seed = self.guid()
        assert(validKey(request.seed))
    end
    return request
end

function Rules:apply(profile, req)
    assert(integer(self.profile.cosmicStage(profile),0,3), "Invalid Cosmic stage")
    local state = getState(profile)
    local action = req.action
    if action == "Inventory" then return inventory(self,profile) end
    if action == "Quote" then return quote(self,profile,state,req) end
    if action == "Fuse" then return fuse(self,profile,state,req) end
    if action == "Pending" or action == "Start" or action == "Move"
        or action == "Bite" or action == "Skip" then
        return dive(self,profile,state,req)
    end
    return denied("Unknown action.")
end

-- Probe completed receipts before requesting another durable write.
function Rules:receipt(profile, request)
    local state=profile.tidebound
    if not state then return nil end
    if request.action=="Fuse" then return replay(state.fusions,request.token) end
    if request.action=="Bite" then return replay(state.bites,request.uid) end
    return nil
end

return table.freeze(Rules)
