-- Offline only. Minimal host used by the existing pure Luau tests.
-- These are stand-ins for Roblox services, not a replacement for Studio.
local stdout=print
local function print(msg,...)
    if not tostring(msg):find("PASS  ",1,true) then stdout(msg,...) end
end
local function warn(msg,...)
    stdout(msg,...)
end

local task={}
function task.spawn(f,...)
    local thread=if type(f)=="thread" then f else coroutine.create(f)
    local ok,why=coroutine.resume(thread,...)
    if not ok then error(why) end
    return thread
end
local function unimplemented() error("Unexpected Roblox scheduling call in offline tests",2) end
task.wait=unimplemented
task.delay=unimplemented
task.defer=unimplemented
local Enum={ProductPurchaseDecision={PurchaseGranted="granted",NotProcessedYet="pending"}}
local Vector3={new=function(x,y,z) return {X=x,Y=y,Z=z} end}
local CFrame={new=function(x,y,z) return {Position=Vector3.new(x,y,z)} end}
local Color3={}
local function typeof(value)
    if type(value)=="table" and getmetatable(value)==Color3 then return "Color3" end
    return type(value)
end
function Color3.new(r,g,b) return setmetatable({R=r,G=g,B=b},Color3) end
function Color3.fromRGB(r,g,b) return Color3.new(r/255,g/255,b/255) end
function Color3.fromHex(s) local n=tonumber((s:gsub("#","")),16) return Color3.fromRGB(math.floor(n/65536),math.floor(n/256)%256,n%256) end
local Random={}
function Random.new(seed)
    local state=seed or 42
    local function nextUnit()
        state=(state*48271)%2147483647
        return state/2147483647
    end
    return {NextNumber=function(_,a,b) return (a or 0)+nextUnit()*((b or 1)-(a or 0)) end,
        NextInteger=function(_,a,b) return a+math.floor(nextUnit()*(b-a+1)) end}
end
local node={}
node.__index=node
function node:WaitForChild(name) return assert(self[name],"Missing "..tostring(self.Name).."."..name) end
function node:FindFirstChild(name) return self[name] end
function node:GetAttribute(name) return self.attributes[name] end
function node:SetAttribute(name,value) self.attributes[name]=value end
function node:IsStudio() return true end
function node:IsClient() return false end
function node:IsServer() return true end
function node:GetServerTimeNow() return 1710000000+os.clock() end
local nextGuid=0
function node:GenerateGUID()
    nextGuid+=1
    return string.format("00000000-0000-4000-8000-%012d",nextGuid)
end
function node:GetService(name)
    if not self[name] then
        self[name]=setmetatable({Name=name,Parent=self,attributes={}},node)
    end
    return self[name]
end
local game=setmetatable({Name="game",JobId="LocalQA",attributes={}},node)
local workspace=game:GetService("Workspace")
local loaders={}
local loaded={}
local function register(path,loader)
    local obj=game
    for name in path:gmatch("[^/]+") do obj=obj:GetService(name) end
    assert(not loaders[obj],"Duplicate path: "..path)
    loaders[obj]=loader
end
local function require(module)
    if loaded[module]~=nil then return loaded[module] end
    local loader=assert(loaders[module],"Missing module "..tostring(module and module.Name))
    loaded[module]=loader(module)
    return loaded[module]
end

-- A real text round trip of the game's plain-data JSON subset. Sorted keys allow
-- the unchanged tests to compare two identical dictionaries byte-for-byte.
local function quote(s)
    return '"'..s:gsub('[%c\\"]',function(c) return string.format("\\u%04x",string.byte(c)) end)..'"'
end
local function encode(v)
    local ty=type(v)
    if ty=="string" then return quote(v) end
    if ty=="number" then
        assert(v==v and math.abs(v)<math.huge,"Nonfinite JSON number")
        return string.format("%.17g",v)
    end
    if ty=="boolean" then return tostring(v) end
    assert(ty=="table","Unexpected JSON value "..ty)
    local keys={}
    local isArray=true
    local limit=0
    for k in pairs(v) do
        if type(k)=="number" and k%1==0 and k>0 then
            limit=math.max(limit,k)
        else
            assert(type(k)=="string","Unsupported dictionary key")
            isArray=false
            table.insert(keys,k)
        end
    end
    local pieces={}
    if isArray then
        assert(limit<100000,"Unreasonable array length")
        for i=1,limit do pieces[i]=if v[i]==nil then "null" else encode(v[i]) end
        return "["..table.concat(pieces,",").."]"
    end
    assert(limit==0,"Mixed array and dictionary keys in save")
    table.sort(keys)
    for i,k in ipairs(keys) do pieces[i]=quote(k)..":"..encode(v[k]) end
    return "{"..table.concat(pieces,",").."}"
end
function node:JSONEncode(value) return encode(value) end
function node:JSONDecode(s)
    local i=1
    local function parse()
        local token=s:sub(i,i)
        i+=1
        if token=='"' then
            local j=assert(s:find('"',i,true))
            local v=s:sub(i,j-1)
            i=j+1
            return (v:gsub("\\u(%x%x%x%x)",function(x)return utf8.char(tonumber(x,16)) end))
        elseif token=="[" or token=="{" then
            local t={}
            local n=1
            local stop=if token=="[" then "]" else "}"
            while s:sub(i,i)~=stop do
                if n>1 then assert(s:sub(i,i)==",") i+=1 end
                local key=n
                if token=="{" then key=parse() assert(s:sub(i,i)==":") i+=1 end
                t[key]=parse()
                n+=1
            end
            i+=1
            return t
        elseif token=="n" then i+=3 return nil
        elseif token=="t" then i+=3 return true
        elseif token=="f" then i+=4 return false end
        local j=s:find("[,}%]]",i) or (#s+1)
        local value=assert(tonumber(s:sub(i-1,j-1)))
        i=j
        return value
    end
    local value=parse()
    assert(i==#s+1,"Unread JSON")
    return value
end
