-- End-to-end server integration, through the actual remote callback and the
-- game's retrying memory Store. The Roblox process and network are not required.
local shared=game:GetService("ReplicatedStorage").Ocean
local Cash=require(shared.Cash)
local Profile=require(ocean.Profile)
local Store=require(ocean.Store)
local Runtime=require(ocean.TideboundRuntime)
local Config=require(shared.Config)
local Rules=require(ocean.TideboundRules)
local http=game:GetService("HttpService")
local checks=0
local function check(value,label)
    checks+=1
    assert(value,"Tidebound runtime #"..checks.." "..(label or ""))
    return value
end
local now=1700000000
local function stamp() return now end
local guidCount=0
local function guid() guidCount+=1 return "test-"..guidCount end
local player={Parent=true,UserId=1001}
local other={Parent=true,UserId=1002}
local backend=Store.memoryBackend({encode=function(v) return http:JSONEncode(v) end,
    decode=function(v) return http:JSONDecode(v) end})
local store=Store.new({backend=backend,time=stamp,jobId="isolated",isStudio=true,
    create=function() return Profile.new(0) end,prepare=function(p) Profile.accrue(p,0) end,
    restore=function(data) return Profile.restore(data,0) end,
    reconcile=Profile.reconcile,wait=function() end})
store.copy=Store.copy
local p=assert(store.load(player.UserId))
local q=assert(store.load(other.UserId))
local current={profile=p,state="Idle"}
local sessions={[player]=current,[other]={profile=q,state="Idle"}}
local remote,flags={},{}
local inRange=true
local changes=0
local runtime=Runtime.bind({remote=remote,store=store,Cash=Cash,Profile=Profile,
    species=Config.species,now=stamp,guid=guid,near=function() return inRange end,
    mount=function() return nil end,
    session=function(who) return sessions[who] end,
    whenIdle=function(id,fn)
        local response
        store.whenIdle(id,function() response=fn() end)
        return response
    end,
    changed=function(session,fused)
        changes+=1
        if fused and not session.profile.pendingCatch then session.state="Idle" session.pending=nil end
    end,
    enabled=function(key) return flags[key]~=false end})
local function call(verb,args,who)
    return remote.OnServerInvoke(who or player,verb,args or {})
end
local id="198-The-First-Leviathan"
local function make(t,rank,size)
    local fish=assert(Profile.previewCopy(id,{tier="Rare",size=size or "Standard",mutation="Natural",evolution=rank}))
    fish.speciesId=id
    fish.uid=Profile.newUid(t)
    return fish
end
local function dock(t,i,rank,size)
    local fish=make(t,rank,size)
    assert(Profile.dock(t,0,i,id,fish))
    return fish.uid
end
local function earnInvite()
    local invite
    for i=1,5 do
        local f=make(p,0)
        assert(Profile.recordCatch(p,id))
        p.pendingCatch=f
        invite=runtime.record(p,f,"heart_nectar")
        check((invite~=nil)==(i==5),"fifth eligible catch")
        check(runtime.record(p,f,"heart_nectar")==nil,"no double count")
        if i==5 then check(runtime.offer(p).uid==invite.uid) end
        p.pendingCatch=nil
    end
    return invite
end
local function swim(passes,delta)
    now+=4
    local offer=earnInvite()
    local key={uid=offer.uid}
    check(call("Pending").offer.uid==offer.uid)
    check(not call("Start",key,other).ok)
    local started=call("Start",key)
    check(started.ok and #started.waves==4 and started.id==id)
    check(call("Start",key).biteAt==started.biteAt)
    check(not call("Move",{uid=offer.uid,lane=1,time=now}).ok)
    check(not call("Bite",key).ok)
    local before=backend.calls
    for i,w in ipairs(started.waves) do
        now=w.at-.65
        local pick=if i<=passes then w.lane else w.lane%3+1
        check(call("Move",{uid=offer.uid,lane=pick}).ok)
    end
    check(before==backend.calls,"no datastore per move")
    now=started.biteAt+delta
    local prior=p.coins
    local reply=call("Bite",key)
    local win=passes>=3 and delta>=-.35 and delta<=.47
    check(reply.ok and reply.won==win and reply.passed==passes,"server score")
    check(p.coins==(if win then Cash.BigCash.add(prior,offer.bonus) else prior))
    local after=backend.calls
    check(after-before==(if win then 1 else 0),"one durable grant")
    check(call("Bite",key).reward==reply.reward and backend.calls==after,"replayed bite")
    check(q.coins=="0","isolated players")
end
swim(4,0)
swim(3,.38)
swim(2,0)
swim(4,-.5)
swim(4,.56)
now+=4
local skipped=earnInvite()
check(call("Skip",{uid=skipped.uid}).ok)
check(not call("Start",{uid=skipped.uid}).ok)
local expired=earnInvite()
now+=61
check(not call("Start",{uid=expired.uid}).ok)
local blocked=make(p,0)
blocked.boosted=true
p.pendingCatch=blocked
local sequence=p.manualSequence
check(not runtime.record(p,blocked))
blocked.boosted,blocked.feast=false,true
check(not runtime.record(p,blocked) and p.manualSequence==sequence)
p.pendingCatch=nil

-- Verify that an actual fusion never compacts empty tank slots and that a
-- rejected, expired, protected or replayed request has no financial effect.
local one=dock(p,1,0)
local two=dock(p,3,0,"Colossal")
local three=dock(p,7,0)
p.slots[1].paid=true
local selection={uids={tostring(one),tostring(two),tostring(three)}}
local function quote()
    now+=1
    return call("Quote",selection)
end
inRange=false
check(not quote().ok)
inRange=true
local rows=call("Inventory").fish
check(#rows==3 and rows[2].slot==3)
p.featured=two
check(not quote().ok)
p.featured=nil
p.slots[7].pinned=true
check(not quote().ok)
p.slots[7].pinned=false
local preview=quote()
check(preview.ok and preview.keepUid==tostring(two))
p.slots[1].pinned=true
check(not call("Fuse",{token=preview.token}).ok)
p.slots[1].pinned=false
preview=quote()
now+=31
check(not call("Fuse",{token=preview.token}).ok)
preview=quote()
check(not call("Fuse",{token=preview.token},other).ok)
local wallet=p.coins
local result=call("Fuse",{token=preview.token})
check(result.ok and result.fish.rate==preview.rate)
check(#p.slots==8 and not p.slots[1] and not p.slots[7] and p.slots[3].uid==two)
check(p.slots[3].evolution==1 and p.slots[3].paid and p.slots[3].paidDerived)
check(p.coins==wallet and Profile.totalRate(p)==preview.rate)
local writes=backend.calls
check(call("Fuse",{token=preview.token}).ok and writes==backend.calls)
check(store.release(player.UserId))
p=assert(store.load(player.UserId))
current.profile=p
check(p.slots[3].evolution==1 and p.slots[3].paid)
check(p.tidebound.quote==nil and p.manualSequence==sequence)
check(Profile.totalRate(p)==preview.rate and p.coins==wallet)

-- Free tank, all 80 normal equivalents. The 81st arrives carried. Try each
-- possible winner. The final cascade must yield one Divine without a pass.
for _,carriedBest in ipairs({true,false}) do
    Profile.reset(p,0)
    for slot,rank in ipairs({0,0,1,1,2,2,3,3}) do
        dock(p,slot,rank,if slot==1 and not carriedBest then "Colossal" else "Standard")
    end
    local carried=make(p,0,if carriedBest then "Colossal" else "Standard")
    p.pendingCatch=carried
    current.state="Pending"
    current.pending={uid=carried.uid,carrying=true}
    local bestUid=if carriedBest then carried.uid else p.slots[1].uid
    for rank=0,3 do
        now+=2
        local out=call("Inventory")
        check(out.ok,"inventory after promotion")
        if rank==0 then
            check(#out.fish==3 and out.fish[1].carried and out.fish[1].slot==0)
        end
        selection={uids={}}
        for _,f in ipairs(out.fish) do if f.evolution==rank then table.insert(selection.uids,f.uid) end end
        local v=quote()
        check(v.ok and v.keepUid==tostring(bestUid),"copy preserved")
        local key={token=v.token}
        local reply=call("Fuse",key)
        check(reply.ok and reply.fish.evolution==rank+1)
        check(#p.slots==8 and p.pendingCatch==nil and current.state=="Idle")
        check(call("Fuse",key).ok and p.coins=="0")
    end
    now+=1
    local last=call("Inventory").fish
    check(#last==1 and last[1].evolution==4 and last[1].blocked=="Max evolution")
end
flags.FusionLab=false
check(not call("Inventory").ok)
flags.BaitRun=false
check(not call("Pending").ok)
runtime.destroy()
check(remote.OnServerInvoke==nil)
print("[Bait Run + Fusion Lab] "..checks.." runtime checks • "..changes.." authoritative notifications")
