-- Lune 0.11.2. Independent binary parser and compiler check.
-- lune run tools/verify_place.luau [original.rbxl] [built.rbxl] [src]
-- Does not launch Studio or execute game logic. Never reserializes either place.
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local args = require("@lune/process").args
local luau = require("@lune/luau")
local original = roblox.deserializePlace(fs.readFile(args[1] or "place/LiftForSeaMonsters.rbxl"))
local current = roblox.deserializePlace(fs.readFile(args[2] or "build/LiftForSeaMonsters-Tidebound.rbxl"))
local src = args[3] or "src"
local scripts, kept, added, compiled, changed = 0, 0, 0, 0, 0
local visited = {}
local owners = {ReplicatedStorage=true, StarterPlayer=true, ServerScriptService=true}
local suffix = {Script=".server.luau", LocalScript=".client.luau", ModuleScript=".luau"}

local function compare(old, new)
    if old then
        assert(old.Name == new.Name and old.ClassName == new.ClassName, "Instance changed at "..old:GetFullName())
        if old:IsA("LuaSourceContainer") or old:IsA("Folder") then
            for _, prop in {"Disabled","ScriptGuid","SourceAssetId","RunContext","UniqueId","HistoryId","Capabilities","DefinesCapabilities","LinkedSource","Archivable"} do
                local ok, v = pcall(function() return old[prop] end)
                if ok then
                    assert(tostring(new[prop]) == tostring(v), new:GetFullName().." changed "..prop)
                end
            end
        end
        kept += 1
    else
        assert(new:IsA("Folder") or new:IsA("LuaSourceContainer"),"Unexpected new class "..new.ClassName)
        assert(owners[new:GetFullName():match("^[^.]+")], "Addition outside live tree")
        if new:IsA("BaseScript") then
            assert(not new.Disabled, "New script disabled "..new:GetFullName())
        end
        added += 1
    end
    local kids = new:GetChildren()
    if new:IsA("LuaSourceContainer") then
        scripts += 1
        local path = new:GetFullName()
        if owners[path:match("^[^.]+")] then
            local file = src.."/"..path:gsub("%.","/")..(if #kids > 0 then "/init" else "")..suffix[new.ClassName]
            assert(not visited[file],"Duplicated script "..file)
            visited[file] = true
            assert(fs.readFile(file) == new.Source, "Incorrect source for "..file)
            local ok, reason = pcall(luau.compile, new.Source)
            assert(ok, "Luau compilation failed for "..file..": "..(if ok then "" else tostring(reason)))
            compiled += 1
            if not old or old.Source ~= new.Source then changed += 1 end
        else
            assert(old and old.Source == new.Source,"Modified backup "..path)
        end
    end
    local prev = if old then old:GetChildren() else {}
    assert(#prev <= #kids, "Missing child at "..new:GetFullName())
    for index, child in kids do compare(prev[index], child) end
end

local function scan(folder)
    for _, name in fs.readDir(folder) do
        local path = folder.."/"..name
        if fs.isDir(path) then scan(path)
        elseif name:match("%.luau$") then assert(visited[path],"Source missing from build "..path) end
    end
end

compare(original,current)
for owner in owners do scan(src.."/"..owner) end
print("PASS", kept - 1, "original instances retained,", added, "additions,", scripts, "total scripts,",
    compiled, "live scripts matched and compiled,", changed, "edited or new scripts,", scripts - compiled, "backups unchanged")
