local SoundService = game:GetService("SoundService")
local AudioIds = require(script.Parent.Parent.Shared.AudioIds)
local Audio = {}
local volumes = {LabLoop=.14,Move=.28,Select=.36,Clear=.35,Tap=.34,Hit=.42,
    Win=.58,Miss=.4,Bite=.54,Rush=.32,Charge=.44,Fusion=.6}

function Audio.new(ids)
    local sounds, heads = {}, {}
    local folder=Instance.new("Folder")
    folder.Name="TideboundAudio"
    folder.Parent=SoundService
    local function play(key,source)
        local id=tostring((ids or AudioIds)[key] or ""):match("(%d+)$")
        if not folder.Parent or not id or id=="0" or not volumes[key] then return end
        local loop = key=="LabLoop"
        if loop and not source then return end
        local pool = sounds[key] or {}
        sounds[key]=pool
        local head = (heads[key] or 0) % (if loop then 1 else 2) + 1
        heads[key] = head
        local s = pool[head]
        if not s or not s.Parent then
            s = Instance.new("Sound")
            s.Name, s.SoundId, s.Volume = key,"rbxassetid://"..id,volumes[key]
            s.Looped = loop
            if loop then
                s.RollOffMinDistance=5
                s.RollOffMaxDistance=28
            end
            s.Parent = if loop then source else folder
            pool[head]=s
        end
        s.TimePosition=0
        s:Play()
        if loop then return function() s:Destroy() end end
    end
    return play,function()
        if sounds.LabLoop then for _,s in ipairs(sounds.LabLoop) do s:Destroy() end end
        folder:Destroy()
        table.clear(sounds)
    end
end
return table.freeze(Audio)
