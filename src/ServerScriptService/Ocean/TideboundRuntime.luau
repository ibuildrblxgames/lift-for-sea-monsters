-- Connect the two activities to the existing locked Ocean session.
-- No second data store. No client-provided scores, rates, eligibility or rolls.
local Runtime = {}
local Rules = require(script.Parent.TideboundRules)
local Service = require(script.Parent.TideboundService)

local function fail(reason)
    return {ok=false,error=reason}
end

-- Short, non-yielding operations only touch this feature's state. No copy of
-- purchase history, no rate settlement, no data-store requests for lane taps.
local function temporary(store,profile)
    local draft=table.clone(profile)
    draft.tidebound=store.copy(profile.tidebound)
    draft.slots=store.copy(profile.slots)
    draft.pendingCatch=store.copy(profile.pendingCatch)
    return draft
end

local function near(player,console)
    local char=player.Character
    local root=char and char:FindFirstChild("HumanoidRootPart")
    local human=char and char:FindFirstChildOfClass("Humanoid")
    return console~=nil and console:IsDescendantOf(workspace) and root~=nil
        and human~=nil and human.Health>0 and (root.Position-console.Position).Magnitude<=15
end

function Runtime.bind(options)
    local store=options.store
    local rules=Rules.new(options)
    local host, runtime = {}, {}
    local model,console
    local closed=false

    local function active(player)
        local s=options.session(player)
        if closed or not s or not player.Parent or store.get(player.UserId)~=s.profile then return nil end
        return s
    end
    function host.baitRunEnabled() return options.enabled("BaitRun") end
    function host.fusionEnabled() return options.enabled("FusionLab") end
    function host.canFuse(player)
        local s=active(player)
        if not s or s.buying or s.gymActive then return false end
        local idle=s.state=="Idle" and not s.pending and not s.profile.pendingCatch
        -- A free player can reach Divine with eight slots. Carry copy 81 directly
        -- to the lab at capacity. Only that copy plus two matches may fuse.
        local carry=s.state=="Pending" and s.pending and s.pending.carrying
            and not s.pending.auto and not s.pending.autoDock and s.profile.pendingCatch
            and s.pending.uid==s.profile.pendingCatch.uid
            and not options.Profile.firstEmptySlot(s.profile)
        return (idle or carry==true) and (options.near or near)(player,console)
    end
    function host.report(_,why)
        warn("[Tidebound] "..tostring(why))
    end

    -- A failing call must never cancel an ordinary catch or a bait purchase.
    function runtime.record(profile,fish,lureId)
        if closed or not host.baitRunEnabled() then return nil end
        local ok,offer=pcall(rules.onCatch,rules,profile,fish,lureId)
        if ok then return offer end
        warn("[Tidebound] Invitation skipped: "..tostring(offer))
        return nil
    end
    function runtime.offer(profile)
        if not closed and host.baitRunEnabled() then return rules:currentOffer(profile) end
    end

    -- Store.atomic already verifies an ambiguous acknowledgement. On a failed
    -- fusion keep these UIDs out of sell/swap paths until the next verified save.
    -- A release still uses the game's normal reconciliation and lock handback.
    local function repair(player,session)
        task.spawn(function()
            local delaySeconds=1
            while active(player)==session and session.fusionHold do
                local info=store.info(player.UserId)
                if not info or not info.saved then break end
                local ok,saved=pcall(store.save,player.UserId)
                if ok and saved then
                    session.fusionHold=nil
                    if active(player)==session then options.changed(session,true) end
                    return
                end
                task.wait(delaySeconds)
                delaySeconds=math.min(15,delaySeconds*2)
            end
        end)
    end

    function host.atomic(player,req,transform)
        return options.whenIdle(player.UserId,function()
            local session=active(player)
            if not session then return fail("Wait for your profile to load.") end
            if session.fusionHold then return fail("Your tank is still saving. Try again shortly.") end
            local p=session.profile
            local action=req.action
            local fusion=action=="Fuse"
            local lab=fusion or action=="Inventory" or action=="Quote"
            if lab and not host.canFuse(player) then return fail("Stand near the Fusion Lab while idle.") end
            local prior=rules:receipt(p,req)
            if prior then return prior end
            -- Validate against private state first. Invalid and replayed requests
            -- never receive a data-store write, even with an apparently valid UID.
            local draft=temporary(store,p)
            local checked=transform(draft)
            if not checked.ok then return checked end
            if not fusion and not (action=="Bite" and checked.won) then
                p.tidebound=draft.tidebound
                return checked
            end
            if not store.canGrant(player.UserId) then
                return fail("Saving unavailable. Your fish are safe.")
            end
            local response,positions
            if fusion then
                positions={}
                for i,slot in ipairs(p.slots) do
                    if slot and (tostring(slot.uid)==checked.fish.uid or table.find(checked.removed,tostring(slot.uid))) then
                        table.insert(positions,i)
                    end
                end
                session.fusionHold=true
            end
            -- Store.prepare accrues at the previous aquarium rate. A retried
            -- transform uses the original validated input and server arrival time.
            local ok,saved,reason=pcall(store.atomic,player.UserId,function(realDraft)
                response=nil
                if active(player)~=session then return nil end
                if fusion and (not host.canFuse(player) or not host.fusionEnabled()) then return nil end
                if not fusion and not host.baitRunEnabled() then return nil end
                response=transform(realDraft)
                if not response.ok then return nil end
                return realDraft
            end)
            if not ok or not saved then
                if fusion then
                    if not ok or reason=="SaveFailed" then repair(player,session)
                    else
                        session.fusionHold=nil
                        if session.fusionExpired and active(player)==session then options.changed(session,true) end
                    end
                end
                if ok and reason=="Declined" and response and not response.ok then return response end
                return fail("Save unconfirmed. Refresh to check your tank.")
            end
            if fusion then session.fusionHold=nil end
            if active(player)==session then
                local shown,why=pcall(options.changed,session,fusion,positions)
                if not shown then host.report(player,why) end
            end
            return assert(rules:receipt(saved,req),"Missing committed receipt")
        end)
    end

    function runtime.watch()
        if closed then return end
        if not host.fusionEnabled() then
            if model and model.Parent then model:Destroy() end
            model,console=nil,nil
        elseif not console or not console:IsDescendantOf(workspace) then
            local ok,newModel,newConsole=pcall(options.mount)
            if ok then model,console=newModel,newConsole
            else host.report(nil,newModel) end
        end
    end
    local service=Service.new(options.remote,host,rules)
    function runtime.destroy()
        closed=true
        service:destroy()
        if model and model.Parent then model:Destroy() end
    end
    runtime.watch()
    return runtime
end

return table.freeze(Runtime)
