-- Bind once from a server Script. Supply the same session-locked profile and wallet
-- the fish, baits and aquarium use. Adapter callbacks are server-only and MUST NOT yield.
-- Phase 10b: training is automatic (Start once; this scheduler completes the reps) and the verb
-- 'Bonus' claims the x2 XP offer with the server's token. Optional adapter host.random() -> [0, 1)
-- decides when the next offer comes (default math.random). host.changed gets the state as its
-- fourth argument (state.rep = what a completed rep gave).
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local HttpService=game:GetService("HttpService")
local Gym=require(script.Parent.GymSession)
local Server={}
local active={}
local function token() return HttpService:GenerateGUID(false) end
local actions={Sync=true,Start=true,Stop=true,Quote=true,Buy=true,Cancel=true,Bonus=true}

function Server.bind(remote,host)
    assert(not active[remote],"Gym server already bound")
    for _,k in ipairs({"profile","canUse","settle","workout","changed"}) do
        assert(type(host[k])=="function","Missing gym adapter "..k)
    end
    assert(host.random==nil or type(host.random)=="function","Invalid gym adapter random")
    active[remote]=true
    local sessions,limits={},{}
    local random=host.random or math.random
    local function work(player,verb,key,now)
        local rec=sessions[player]
        local p=host.profile(player)
        if not p then
            if rec then rec.g:clear() end
            sessions[player]=nil
            return
        end
        if not rec or rec.g.p~=p then
            rec={g=Gym.new(p,token,random),refresh=now}
            sessions[player]=rec
        end
        local gym=rec.g
        local can=host.canUse(player,p)==true
        if verb=="Tick" and not gym.start then
            if not can then gym:clear() end
            if now<rec.refresh then return end
            verb="Sync"
        end
        if verb~="Tick" or now>=rec.refresh then
            host.settle(player,p,now)
            rec.refresh=now+5
        end
        local state,event=gym:step(now,verb,key,can,host.workout(player,p))
        if state then
            if event then host.changed(player,p,event,state) end
            if player.Parent==Players then remote:FireClient(player,state) end
        end
    end
    local function dispatch(player,verb,key,now)
        local ok,err=pcall(work,player,verb,key,now)
        if not ok then
            local rec=sessions[player]
            if rec then rec.g:clear() end
            sessions[player]=nil
            warn("Gym request failed",player.UserId,err)
        end
    end
    local inbound=remote.OnServerEvent:Connect(function(player,verb,key)
        if type(verb)~="string" or not actions[verb] then return end
        if (verb=="Buy" or verb=="Bonus") and (type(key)~="string" or #key>90) then return end
        local now=os.clock()
        local budget=limits[player]
        if not budget or now-budget.t>=1 then
            budget={t=now,n=0}
            limits[player]=budget
        end
        budget.n+=1
        if budget.n>14 then
            local rec=sessions[player]
            if rec and (verb=="Stop" or verb=="Cancel") then rec.g:clear() end
            return
        end
        dispatch(player,verb,key,now)
    end)
    local leaving=Players.PlayerRemoving:Connect(function(player)
        sessions[player]=nil
        limits[player]=nil
    end)
    local lastIdle=0
    local loop=RunService.Heartbeat:Connect(function()
        local now=os.clock()
        local check=now-lastIdle>=0.25
        if check then lastIdle=now end
        for _,player in ipairs(Players:GetPlayers()) do
            local rec=sessions[player]
            if (rec and rec.g.start) or (check and (not rec or now>=rec.refresh or rec.g.pending)) then
                dispatch(player,"Tick",nil,now)
            end
        end
    end)
    return function()
        inbound:Disconnect()
        leaving:Disconnect()
        loop:Disconnect()
        active[remote]=nil
        table.clear(sessions)
        table.clear(limits)
    end
end
return table.freeze(Server)
