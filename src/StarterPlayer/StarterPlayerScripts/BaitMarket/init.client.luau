-- Lift the Ocean! | Permanent bait. Place under StarterPlayerScripts.
-- Studio simulates only when no MarketBridge is attached. A live place never runs the simulator.
local Run=game:GetService("RunService")
local child=script:FindFirstChild("MarketBridge")
local demo=not child and Run:IsStudio()
if not child and not demo then return end
local bridge=if child then require(child) else nil
if not demo then
    assert(type(bridge)=="table" and type(bridge.read)=="function","Missing MarketBridge.read")
end
local GUI=game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
local guiName=if demo then "BaitMarketDemo" else "BaitMarket"
if GUI:FindFirstChild(guiName) then return end
local Input=game:GetService("UserInputService")
local Tween=game:GetService("TweenService")
local config={
    frontierAtlas=101891606872856, -- approved Frontier.png (phase 28): baits 13..22, 256 px tiles, four across
    atlas=122259461313521, -- approved Bait-Atlas.png
    royalImage=115245959812467, -- approved Royal Feast
    decorAtlas=73317148870962, -- approved LuckyShop-Atlas.png
    useEmbedded=demo,
    reduceMotion=false,
    restricted=not demo,
    bestDepth=if demo then 500000 else 0,
}
local Money=(function()
--!strict
-- Exact nonnegative whole dollars. Persist the canonical string and format only for display.
local BigCash = {}
local MAX_DIGITS = 120
local MAX_SMALL = 10000000
local SUFFIXES = {
    "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No",
    "Dc", "Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg",
}

function BigCash.valid(s: unknown): boolean
    if type(s) ~= "string" or #s < 1 or #s > MAX_DIGITS then return false end
    return s == "0" or string.match(s, "^[1-9][0-9]*$") ~= nil
end

local function check(s: string)
    assert(BigCash.valid(s), "Expected a canonical cash string of 1 to 120 digits")
end

local function small(n: number, minimum: number)
    assert(type(n) == "number" and n >= minimum and n <= MAX_SMALL and n % 1 == 0,
        "Small operand must be a whole number in range")
end

function BigCash.fromSafeInteger(n: number): string
    assert(type(n) == "number" and n >= 0 and n < 2^53 and n % 1 == 0,
        "Cannot convert a negative, fractional or unsafe legacy balance")
    if n == 0 then return "0" end
    return string.format("%.0f", n)
end

function BigCash.compare(a: string, b: string): number
    check(a)
    check(b)
    if #a ~= #b then return if #a < #b then -1 else 1 end
    if a == b then return 0 end
    return if a < b then -1 else 1
end

local function digit(s: string, i: number): number
    if i < 1 then return 0 end
    return string.byte(s, i) - 48
end

local function finish(reversed: {string}): string
    assert(#reversed <= MAX_DIGITS, "Cash overflow above 120 digits")
    return string.reverse(table.concat(reversed))
end

function BigCash.add(a: string, b: string): string
    check(a)
    check(b)
    if a == "0" then return b end
    if b == "0" then return a end
    local out: {string} = {}
    local carry = 0
    for k = 0, math.max(#a, #b) - 1 do
        local sum = digit(a, #a - k) + digit(b, #b - k) + carry
        carry = if sum >= 10 then 1 else 0
        table.insert(out, string.char(48 + sum - 10 * carry))
    end
    if carry == 1 then table.insert(out, "1") end
    return finish(out)
end

function BigCash.sub(a: string, b: string): string
    local order = BigCash.compare(a, b)
    assert(order >= 0, "Cash underflow")
    if order == 0 then return "0" end
    if b == "0" then return a end
    local out: {string} = {}
    local borrow = 0
    for k = 0, #a - 1 do
        local delta = digit(a, #a - k) - digit(b, #b - k) - borrow
        borrow = if delta < 0 then 1 else 0
        table.insert(out, string.char(48 + delta + 10 * borrow))
    end
    while out[#out] == "0" do table.remove(out) end
    return finish(out)
end

-- The largest per-digit product, including carry, is 99,999,999.
function BigCash.mulSmall(a: string, m: number): string
    check(a)
    small(m, 0)
    if a == "0" or m == 0 then return "0" end
    if m == 1 then return a end
    local out: {string} = {}
    local carry = 0
    for i = #a, 1, -1 do
        local product = digit(a, i) * m + carry
        table.insert(out, string.char(48 + product % 10))
        carry = math.floor(product / 10)
    end
    while carry > 0 do
        table.insert(out, string.char(48 + carry % 10))
        carry = math.floor(carry / 10)
    end
    return finish(out)
end

function BigCash.divSmall(a: string, divisor: number): (string, number)
    check(a)
    small(divisor, 1)
    local out: {string} = {}
    local remainder = 0
    for i = 1, #a do
        local value = remainder * 10 + digit(a, i)
        local q = math.floor(value / divisor)
        remainder = value - q * divisor
        if #out > 0 or q > 0 then table.insert(out, string.char(48 + q)) end
    end
    return if #out == 0 then "0" else table.concat(out), remainder
end

-- Truncate to two decimal places. A displayed balance never rounds up to the next unit.
function BigCash.short(a: string): string
    check(a)
    local group = math.floor((#a - 1) / 3)
    if group == 0 then return a end
    local n = #a - 3 * group
    local whole = string.sub(a, 1, n)
    local fraction = string.gsub(string.sub(a, n + 1, n + 2), "0+$", "")
    local suffix = SUFFIXES[group + 1] or ("e" .. tostring(3 * group))
    return whole .. (if fraction == "" then "" else "." .. fraction) .. suffix
end

return table.freeze(BigCash)

end)()
local items={
    {id="bread_bite", name="Bread Bite", zone="Shallows", depth=0, price="40"},
    {id="reef_shrimp", name="Reef Shrimp", zone="Coral Kingdom", depth=50, price="1600"},
    {id="kelp_roll", name="Kelp Roll", zone="Kelp Forest", depth=200, price="200000"},
    {id="glow_rings", name="Glow Rings", zone="Twilight Zone", depth=500, price="48000000"},
    {id="lantern_roe", name="Lantern Roe", zone="Midnight Zone", depth=1000, price="38400000000"},
    {id="crown_claw", name="Crown Claw", zone="Sunken City", depth=2500, price="19200000000000"},
    {id="abyss_tuna", name="Abyss Tuna", zone="The Abyss", depth=5000, price="14400000000000000"},
    {id="lava_lobster", name="Lava Lobster", zone="Volcanic Trench", depth=10000, price="168000000000000000000"},
    {id="frost_snail", name="Frost Snail", zone="Ancient Ocean", depth=25000, price="672000000000000000000000"},
    {id="trident_sushi", name="Trident Sushi", zone="Atlantis", depth=50000, price="14000000000000000000000000000"},
    {id="voidberry", name="Voidberry", zone="The Void", depth=100000, price="192000000000000000000000000000000"},
    {id="cosmic_starfruit", name="Cosmic Starfruit", zone="Cosmic Ocean", depth=500000, price="32000000000000000000000000000000000000"},
    {id="lantern_mochi", name="Lantern Mochi", zone="Lanternwake", depth=1000000, price="640000000000000000000000000000000000000000"},
    {id="crystal_pear", name="Crystal Pear", zone="Glass Orchard", depth=2000000, price="64000000000000000000000000000000000000000000"},
    {id="storm_waffle", name="Storm Waffle", zone="Thunderhead Reef", depth=3000000, price="6400000000000000000000000000000000000000000000"},
    {id="honey_dipper", name="Honey Dipper", zone="Honeycomb Hollow", depth=4000000, price="640000000000000000000000000000000000000000000000"},
    {id="taffy_twist", name="Taffy Twist", zone="Moonlit Carnival", depth=5000000, price="64000000000000000000000000000000000000000000000000"},
    {id="bamboo_bao", name="Bamboo Bao", zone="Jade Dragon Pass", depth=6000000, price="6400000000000000000000000000000000000000000000000000"},
    {id="cog_cookie", name="Cog Cookie", zone="Clockwork Gulf", depth=7000000, price="640000000000000000000000000000000000000000000000000000"},
    {id="aurora_pop", name="Aurora Pop", zone="Ribbon Aurora", depth=8000000, price="64000000000000000000000000000000000000000000000000000000"},
    {id="rose_macaron", name="Rose Macaron", zone="Blooming Eclipse", depth=9000000, price="6400000000000000000000000000000000000000000000000000000000"},
    {id="heart_nectar", name="Heart Nectar", zone="The Worldheart", depth=10000000, price="640000000000000000000000000000000000000000000000000000000000"},
}
local inks={"080D26","0D2046","184578"}
local ink=inks[1]
local hex,vec,pos=Color3.fromHex,Vector2.new,UDim2.fromOffset
local mid=vec(.5,.5)
local function new(kind,parent,props)
    local o=Instance.new(kind)
    for k,v in pairs(props) do o[k]=v end
    o.Parent=parent
    return o
end
local pixels=script:FindFirstChild("PreviewPixels")
local imageCache={}
local rects={cash={258,2,124,124},price={130,130,124,124},
   studs={631,769,384,180},diamonds={2,769,600,88},sky={344,386,672,378}}
local which={royal_feast="Royal"}
for i,item in ipairs(items) do
    local k=if i>=13 then i-13 else i-1 -- (phase 28) 13..22 are on the second sheet, Frontier.png
    rects[item.id]={(k%4)*256,math.floor(k/4)*256,256,256}
    which[item.id]=if i>=13 then "Frontier" else "Bait"
end
local function decode(key)
    if not config.useEmbedded or not pixels then return false end
    local folder=pixels:FindFirstChild(key)
    if not folder then return false end
    local blocks={}
    for _,v in ipairs(folder:GetChildren()) do
        if v:IsA("StringValue") then blocks[tonumber(v.Name)]=v.Value end
    end
    local encode=game:GetService("EncodingService")
    local compressed=encode:Base64Decode(buffer.fromstring(table.concat(blocks)))
    local raw=encode:DecompressBuffer(compressed,Enum.CompressionAlgorithm.Zstd)
    local d=if key=="Royal" then 384 else 1024
    assert(buffer.len(raw)==d*d*4)
    local im=game:GetService("AssetService"):CreateEditableImage({Size=vec(d,d)})
    if not im then return false end
    im:WritePixelsBuffer(vec(0,0),vec(d,d),raw)
    return im
end
local function fillImage(o,key)
    local pack=which[key] or "Decor"
    local atlas=pack=="Frontier" and config.frontierAtlas or pack=="Bait" and config.atlas or pack=="Royal" and config.royalImage or config.decorAtlas
    local r=rects[key]
    if r then
        o.ImageRectOffset=vec(r[1],r[2])
        o.ImageRectSize=vec(r[3],r[4])
    end
    if atlas>0 then o.Image="rbxassetid://"..atlas return true end
    if imageCache[pack]==nil then
        local ok,img=pcall(decode,pack)
        imageCache[pack]=ok and img or false
    end
    local img=imageCache[pack]
    if not img then return false end
    return pcall(function() o.ImageContent=Content.fromObject(img) end)
end
local window=new("ScreenGui",GUI,{Name=guiName,ResetOnSpawn=false,DisplayOrder=64,
    ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets,ZIndexBehavior=Enum.ZIndexBehavior.Global})
local root=new("Frame",window,{Name="Root",Size=UDim2.fromScale(1,1),BackgroundTransparency=1})
local function radius(o,n)
    new("UICorner",o,{CornerRadius=UDim.new(0,n)})
end
local function rim(o,size,color,alpha)
    return new("UIStroke",o,{Color=hex(color or ink),Thickness=size,Transparency=alpha or 0,
        ApplyStrokeMode=Enum.ApplyStrokeMode.Border,LineJoinMode=Enum.LineJoinMode.Round})
end
local function grad(o,a,b,angle)
    return new("UIGradient",o,{Color=ColorSequence.new(hex(a),hex(b)),Rotation=angle or 90})
end
local function multigrad(o,colorsArray,angle)
    local sequence={}
    for k,color in ipairs(colorsArray) do
        table.insert(sequence,ColorSequenceKeypoint.new((k-1)/(#colorsArray-1),hex(color)))
    end
    return new("UIGradient",o,{Color=ColorSequence.new(sequence),Rotation=angle or 0})
end
local function panel(parent,name,x,y,w,h,z,color,round,alpha,class)
    local o=new(class or "Frame",parent,{Name=name,BorderSizePixel=0,
        Position=pos(x,y),Size=pos(w,h),ZIndex=z,
        BackgroundColor3=hex(color or "FFFFFF"),BackgroundTransparency=alpha or (color and 0 or 1)})
    if round then radius(o,round) end
    return o
end
local function label(parent,text,x,y,w,h,z,color,align,stroke)
    local o=new("TextLabel",parent,{Name="Label",Position=pos(x,y),Size=pos(w,h),
        Text=tostring(text),TextScaled=true,TextWrapped=false,TextColor3=hex(color or "FFFFFF"),
        TextXAlignment=align or Enum.TextXAlignment.Center,TextYAlignment=Enum.TextYAlignment.Center,
        Font=Enum.Font.GothamBlack,BackgroundTransparency=1,ZIndex=z})
    if stroke~=0 then new("UIStroke",o,{Thickness=stroke or math.clamp(h*.092,1.6,4.2),Color=hex(ink),
        LineJoinMode=Enum.LineJoinMode.Round,ApplyStrokeMode=Enum.ApplyStrokeMode.Contextual}) end
    return o
end
local function pic(parent,key,x,y,w,h,z,fallback,crop)
    local o=new("ImageLabel",parent,{Name=key,BackgroundTransparency=1,Position=pos(x,y),
        Size=pos(w,h),ZIndex=z,ScaleType=crop and Enum.ScaleType.Crop or Enum.ScaleType.Fit})
    if not fillImage(o,key) and fallback and fallback~="" then
        local f=panel(o,"Badge",w*.09,h*.09,w*.82,h*.82,z,"FFFFFF",w*.42)
        grad(f,"9CFCFF","6460F4",65)
        rim(f,2)
        label(o,fallback,w*.09,h*.24,w*.82,h*.52,z+1)
    end
    return o
end
local function animate(o,duration,props,style)
    if config.reduceMotion then
        for k,v in pairs(props) do o[k]=v end
        return
    end
    Tween:Create(o,TweenInfo.new(duration,style or Enum.EasingStyle.Quad,Enum.EasingDirection.Out),props):Play()
end
local function press(parent,name,x,y,w,h,z,click,a,b,r)
    local n=panel(parent,name,x,y,w,h,z,a and "FFFFFF" or nil,r or 11,nil,"TextButton")
    n.Text=""
    n.AutoButtonColor=false
    n.Selectable=true
    n.AnchorPoint=mid
    n.Position=pos(x+w/2,y+h/2)
    local scale=new("UIScale",n,{Scale=1})
    local function pulse(s)
        if n.Parent and not config.reduceMotion then animate(scale,.11,{Scale=s}) end
    end
    n.MouseEnter:Connect(function() pulse(1.035) end)
    n.MouseLeave:Connect(function() pulse(1) end)
    n.InputBegan:Connect(function(e)
        if e.UserInputType==Enum.UserInputType.Touch or e.UserInputType==Enum.UserInputType.MouseButton1 then pulse(.95) end
    end)
    n.InputEnded:Connect(function() pulse(1) end)
    n.Activated:Connect(function()
        if n.Parent and n:IsDescendantOf(root) then
            click()
        end
    end)
    if a then
        grad(n,a,b)
        rim(n,3.4)
        local shine=panel(n,"Shine",3,3,w-6,h-6,z+1,nil,math.max(4,(r or 11)-3))
        rim(shine,2,"FFFFFF",.35)
        panel(n,"Glint",10,4,w-20,math.min(5,h*.075),z+1,"FFFFFF",4,.58)
        panel(n,"Lip",7,h-8,w-14,5,z+1,"36151B",4,.72)
    end
    return n
end
local function textButton(parent,id,text,x,y,w,h,z,click,a,b)
    local n=press(parent,id,x,y,w,h,z,click,a or "65E8FF",b or "0968FF")
    label(n,text,7,h*.15,w-14,h*.65,z+2)
    return n
end
local function product(parent,name,x,y,w,h,z,top,bottom)
    local p=panel(parent,name,x,y,w,h,z,"FFFFFF",16)
    grad(p,top,bottom,73)
    rim(p,3.8)
    local edge=panel(p,"Outline",2,2,w-4,h-4,z+2,nil,15)
    rim(edge,2.5,"FFFFFF",.44)
    return p
end
-- Cosmetic fallback when Studio cannot create an editable image.
local function jewel(p,key,x,y,d,z,mark)
    local f=panel(p,"Fallback",x+d*.11,y+d*.11,d*.78,d*.78,z,"FFFFFF",d*.39)
    rim(f,3)
    grad(f,"93FFF7","224AB8",75)
    local a=panel(f,"Spark",.09*d,.085*d,.26*d,.09*d,z+1,"FFFFFF",d*.04,.22)
    a.Rotation=-20
    label(f,mark,.04*d,.14*d,.7*d,.5*d,z+2)
    return f
end
local function foodArt(p,key,x,y,d,z,mark)
    local o=pic(p,key,x,y,d,d,z)
    if o.Image=="" and not imageCache[which[key] or "Decor"] then
        return jewel(p,key,x,y,d,z,mark)
    end
    return o
end
local function texture(p,id,w,h,z,fade)
    local o=pic(p,id,0,0,w,h,z,nil,true)
    o.ImageTransparency=fade or .35
    radius(o,16)
end
local function digits(n)
    local text=tostring(n):reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,","")
    return text
end
local swatches={
    {"FFE178","FF7928"},{"FFAAAA","FF3A3B"},{"B6FF76","08B587"},
    {"DFB4FF","7440DE"},{"FFE774","FF9B12"},{"FF868E","B51F56"},
    {"6CC2FF","1242C5"},{"FFAB56","EC3314"},{"ACF8FF","376AFF"},
    {"FFE963","D28A16"},{"D49BFF","6B18AD"},{"94FDFF","FF63D9"},
    {"FFF291","E24F39"},{"9DFFDE","9E49D8"},{"91E5FF","5353EA"},{"FFE778","DC6431"},{"FFA2D0","5D35E5"},{"BCFE9B","029A80"},{"FFE29A","A54327"},{"93FFFF","6266E7"},{"FFBAD4","AE1267"},{"FFF08C","0AADAC"},
}
local wallet=if demo then "2500000" else "0"
local owned,food={},nil
local hasFeast,using=false,false
local feastPrice=if demo then 599 else nil
local canFeast=demo
local bag,first,detail=false,1,false
local wide,W,H,zoom,count,board
local hidden=not demo
local floats={}
local shade
local redraw
local busy,queued,closed=false,false,false
local message=""
local idIndex={}
for i,v in ipairs(items) do idIndex[v.id]=i end
local function price(i)
    return "$"..Money.short(items[i].price)
end
local function selected()
    local out={}
    for i,v in ipairs(items) do
        if not bag or owned[v.id] then table.insert(out,i) end
    end
    return out
end
local function page(dir)
    if hidden or detail or not count then return end
    local pages=math.max(1,math.ceil(#selected()/count))
    first=(math.floor((first-1)/count)+dir)%pages*count+1
    message=""
    redraw()
end
local function locked(i)
    return not owned[items[i].id] and config.bestDepth<items[i].depth
end
local function apply(state)
    if type(state)~="table" or not Money.valid(state.cash) or type(state.owned)~="table"
        or type(state.bestLandedMeters)~="number" or state.bestLandedMeters<0
        or state.bestLandedMeters%1~=0 then return false end
    local chosen=state.equipped and idIndex[state.equipped]
    if state.equipped and (not chosen or state.owned[state.equipped]~=true) then return false end
    wallet,owned,food=state.cash,table.clone(state.owned),chosen
    config.bestDepth=state.bestLandedMeters
    config.restricted=state.eligible~=true or state.detailsReady~=true or type(bridge.details)~="function"
    hasFeast=state.hasFeast==true
    using=hasFeast and state.feastEnabled==true
    feastPrice=state.feastPrice
    canFeast=state.feastConfigured==true and (hasFeast or
        (state.canPromptFeast==true and type(feastPrice)=="number" and feastPrice>0 and feastPrice%1==0 and type(bridge.promptFeast)=="function"))
    return true
end
-- A request never changes the displayed wallet or ownership optimistically.
local function request(method,arg)
    if closed or demo then return end
    if busy then
        if method=="read" then queued=true end
        return
    end
    busy=true
    message=""
    if method=="read" then config.restricted=true end
    redraw()
    local ok,result=pcall(bridge[method],arg)
    if closed then return end
    if not ok or not apply(result) then
        config.restricted=true
        if method~="read" then
            local refreshed,state=pcall(bridge.read)
            if closed then return end
            if refreshed and apply(state) then
                message=if method=="promptFeast" then "" else "Purchase or equip failed"
            else message="Shop unavailable" end
        else message="Shop unavailable" end
    end
    busy=false
    redraw()
    if queued then
        queued=false
        if not hidden then task.defer(request,"read") end
    end
end
local function open(show)
    if closed then return end
    hidden=not show
    detail=false
    message=""
    if show and not demo and not busy then request("read") else redraw() end
end
local function choose(i)
    if hidden or busy or detail or config.restricted or locked(i) or food==i then return end
    local item=items[i]
    message=""
    if owned[item.id] then
        if not demo then request("equip",item.id) return end
    else
        if Money.compare(wallet,item.price)<0 then
            message="Not enough cash"
            redraw()
            return
        end
        if not demo then request("buy",item.id) return end
        wallet=Money.sub(wallet,item.price)
        owned[item.id]=true
    end
    food=i
    redraw()
end
local function feast()
    if hidden or busy or detail or config.restricted or not canFeast then return end
    message=""
    if not demo then
        if hasFeast then request("setFeast",not using) else request("promptFeast") end
        return
    end
    if hasFeast then using=not using else hasFeast=true using=true end
    redraw()
end
local function toggleBag()
    bag=not bag
    first=1
    message=""
    redraw()
end
local function details()
    if not demo and not busy and type(bridge.details)=="function" then bridge.details() end
end
local function shop(title)
    local p=product(board,"Header",-7,0,W+14,82,5,"FFF36E","FFA110")
    texture(p,"diamonds",W+14,82,6,.18)
    foodArt(p,"reef_shrimp",1,-11,101,8,"B")
    label(p,title,102,11,wide and 300 or 253,58,8,nil,Enum.TextXAlignment.Left)
    if not detail then
        local xx=wide and (demo and W-495 or W-652) or W-345
        local bill=panel(p,"Wallet",xx,13,234,56,7,"221536",16,.1)
        rim(bill,2)
        pic(bill,"cash",0,-4,66,66,8,"$")
        label(bill,"$"..Money.short(wallet),62,9,161,38,9,"8EFF5B")
        if wide then
            textButton(p,"Bag",bag and "Shop" or "Bag",demo and W-238 or W-393,12,135,57,7,toggleBag,"5CFEFF","0184DD")
            if not demo then
                textButton(p,"Details","Details",W-241,12,142,57,7,details,"E395FF","8A38DE")
            end
        end
    end
    textButton(p,"Close","X",W-77,10,66,62,7,function()
        if detail then detail=false redraw() else open(false) end
    end,"FF8577","E31337")
end
local function bob(o,delay)
    table.insert(floats,{obj=o,p=o.Position,phase=delay})
end
local function rays(p,x,y,r,z)
    for j=0,11 do
        local a=math.rad(j*30)
        local q=panel(p,"Beam",x+r*.5*math.cos(a)-r*.5,y+r*.5*math.sin(a)-r*.046,r,r*.092,z,"FFFFFF",r*.041,.805)
        q.Rotation=j*30
        new("UIGradient",q,{Transparency=NumberSequence.new(0,1)})
    end
end
local function sparkle(p,x,y,d,z)
    for _,v in ipairs({0,90}) do
        local r=panel(p,"Shine",x-.07*d,y-.5*d,.14*d,d,z,"FFFECE",d*.06)
        r.Rotation=v+8
    end
    local a=panel(p,"Light",x-.18*d,y-.18*d,.36*d,.36*d,z+1,"FFFFFF",1)
    a.Rotation=53
end
local function card(i,x,y,w,h)
    local item,palette=items[i],swatches[i]
    local p=product(board,item.id,x,y,w,h,5,palette[1],palette[2])
    if i==12 then
        p:FindFirstChild("UIGradient"):Destroy()
        multigrad(p,{"FF96DC","9E80FF","38DCFF","41E19C","FFFF58"},48)
    end
    texture(p,"studs",w,h,6,.43)
    local d=math.min(w*.79,h*.593)
    rays(p,w*.5,h*.414,d*.60,6)
    local icon=foodArt(p,item.id,(w-d)*.5,h*.41-d*.50,d,7,string.sub(item.name,1,1))
    bob(icon,i*.8)
    sparkle(p,w*.16,h*.36,22,8)
    sparkle(p,w*.78,h*.53,15,8)
    label(p,item.name,9,10,w-18,h*.116,9)
    label(p,"Permanent",7,h*.653,w-14,h*.10,9,"FFFCA0")
    local disabled=config.restricted or locked(i)
    local active=food==i
    local unlocked=owned[item.id]==true
    local a=disabled and "9EBBC8" or active and "6FFFF3" or "A8FF46"
    local c=disabled and "456388" or active and "1980E4" or "12B706"
    local bw,bh=w-24,h*.177
    local b=press(p,"BuyOrEquip",12,h*.783,bw,bh,10,function() choose(i) end,a,c,12)
    if disabled then
        label(b,config.restricted and "Unavailable" or digits(item.depth).." m",6,bh*.15,bw-12,bh*.68,13)
    elseif unlocked then
        label(b,active and "Equipped" or "Equip",6,bh*.13,bw-12,bh*.69,13)
    else
        pic(b,"cash",7,bh*.1,bh*.8,bh*.8,12)
        label(b,"Buy "..price(i),bh*.96,bh*.15,bw-bh*.96-7,bh*.66,13)
    end
end
local function premium(y,h)
    local w=W-38
    local p=panel(board,"RoyalFeast",19,y,w,h,5,"FFFFFF",17)
    multigrad(p,{"EE3B9B","A636ED","363CDC","028AE7","02CCA7","C0F556"},18)
    rim(p,4)
    texture(p,"studs",w,h,6,.37)
    local edge=panel(p,"Gold",3,3,w-6,h-6,8,nil,15)
    rim(edge,3,"FFEC89",.06)
    local d=wide and h*1.07 or h*.87
    local cx=wide and w*.124 or w*.177
    rays(p,cx,h*.48,math.min(d*.65,h*.48),6)
    local icon=foodArt(p,"royal_feast",cx-d/2,(h-d)/2,d,8,"R")
    bob(icon,1.24)
    sparkle(p,cx-d*.46,h*.27,33,9)
    sparkle(p,cx+d*.45,h*.74,20,9)
    sparkle(p,w*.97,h*.19,30,9)
    local sx=wide and w*.24 or w*.36
    local sw=wide and w*.49 or w*.62
    label(p,"THE BEST BAIT",sx,h*.065,sw,wide and h*.27 or h*.179,9,"FFFF8F")
    -- the name, with a green "x2 LUCK" tag right beside it (black border) so players see what it does
    local nameY,nameH=h*(wide and .395 or .291),h*(wide and .176 or .136)
    local tagH=nameH*1.45 -- (fits between "THE BEST BAIT" above and "Permanent" below)
    local tagW,gap=tagH*2.6,tagH*.18
    local nameW=sw-gap-tagW
    local name=label(p,"Royal Feast",sx,nameY,nameW,nameH,9)
    local tag=panel(p,"LuckTag",sx+nameW+gap,nameY+(nameH-tagH)/2,tagW,tagH,10,"FFFFFF",tagH*.3)
    grad(tag,"8BFF5C","14BF3A")
    rim(tag,math.clamp(tagH*.09,2.5,4),"000000")
    local tagText=label(tag,"x2 LUCK",tagW*.06,tagH*.1,tagW*.88,tagH*.8,11,"FFFFFF",nil,0)
    new("UIStroke",tagText,{Thickness=math.clamp(tagH*.08,1.6,3),Color=hex("000000"),
        LineJoinMode=Enum.LineJoinMode.Round,ApplyStrokeMode=Enum.ApplyStrokeMode.Contextual})
    -- centre the name + tag pair in the column once the name's real text width is known
    local function centre()
        if not name.Parent or name.AbsoluteSize.X<=0 or name.TextBounds.X<=0 then return end
        local textW=math.min(nameW,name.TextBounds.X*nameW/name.AbsoluteSize.X)
        local start=sx+(sw-(textW+gap+tagW))/2
        name.Position=pos(start+textW/2-nameW/2,nameY)
        tag.Position=pos(start+textW+gap,nameY+(nameH-tagH)/2)
    end
    name:GetPropertyChangedSignal("TextBounds"):Connect(centre)
    task.defer(centre)
    label(p,"Permanent  •  Manual slams",sx,h*(wide and .677 or .47),sw,h*(wide and .128 or .10),9,"C7FFFF")
    local tx,ty,tw,th=wide and w*.758 or sx+12,wide and h*.274 or h*.662,wide and w*.213 or sw-24,wide and h*.47 or h*.256
    local b=press(p,"Feast",tx,ty,tw,th,10,feast,"FFFD95","FFA20B")
    if not hasFeast and not config.restricted and canFeast then
        pic(b,"price",tw*.095,th*.154,th*.69,th*.69,13,"R")
        label(b,feastPrice,tw*.365,th*.136,tw*.522,th*.679,13)
    else
        label(b,(config.restricted or not canFeast) and "Unavailable" or using and "Remove" or "Equip",6,th*.19,tw-12,th*.61,13)
    end
end
local function home()
    shop(bag and "My Bait" or "Bait Shop")
    local ids=selected()
    local note=bag and "Choose your bait" or "Buy once, keep forever"
    if busy then note="Updating…" elseif message~="" then note=message end
    local info=food and items[food].name or "Bare chain"
    if wide then
        label(board,note,24,95,395,34,5,"C4F7FF",Enum.TextXAlignment.Left)
        label(board,info,440,94,W-474,34,5,"FFF492",Enum.TextXAlignment.Right)
    else
        textButton(board,"Bag",bag and "Shop" or "Bag",19,98,136,61,5,toggleBag)
        if not demo then textButton(board,"Details","Details",W-155,98,136,61,5,details,"E395FF","8A38DE") end
        label(board,note,168,100,W-336,30,5,"B7FCFF")
        label(board,info,159,134,W-318,25,5,"FFF492")
    end
    local y,h=wide and 144 or 182,wide and 337 or 364
    local gap=wide and 18 or 14
    local gutter=wide and 88 or 64
    local w=(W-2*gutter-gap*(count-1))/count
    if #ids==0 then
        foodArt(board,"reef_shrimp",W/2-82,y+15,164,6,"B")
        label(board,"Your bag is empty",20,y+190,W-40,52,7)
        textButton(board,"Browse","View bait",W/2-136,y+268,272,64,7,function() bag=false first=1 redraw() end)
    else
        local pages=math.max(1,math.ceil(#ids/count))
        local idx=math.clamp(math.floor((first-1)/count),0,pages-1)
        first=idx*count+1
        local n=math.min(count,#ids-first+1)
        for j=1,n do card(ids[first+j-1],gutter+(j-1+(count-n)*.5)*(w+gap),y,w,h) end
        if pages>1 then
            for _,dir in ipairs({-1,1}) do
                local sx=dir<0 and 8 or W-gutter+8
                textButton(board,dir<0 and "Prev" or "Next",dir<0 and "<" or ">",sx,y+h*.31,gutter-16,h*.38,8,function() page(dir) end,"65EEFF","1972F7")
            end
        end
        for j=1,pages do
            local dot=panel(board,"Page",W/2+(j-1-(pages-1)*.5)*32-8,y+h+20,16,16,7,j==idx+1 and "FFD84C" or "406582",8)
            rim(dot,2,ink)
        end
    end
    premium(y+h+56,wide and 169 or 246)
    if demo then
        textButton(board,"Settings","Studio preview  •  No real purchases  •  Settings",W*.15,H-41,W*.7,34,6,function()
            detail=true
            redraw()
        end,"224879","11284D")
    end
end
local function settings()
    shop("Preview")
    local function option(name,text,n,action)
        local dh=wide and 101 or 130
        textButton(board,name,text,W*.067,113+n*dh,W*.866,dh*.77,7,function()
            action()
            redraw()
        end,"339AE1","17457C")
    end
    option("Depth","Record  •  "..digits(config.bestDepth).." m",0,function()
        config.bestDepth=config.bestDepth==0 and items[#items].depth or 0
    end)
    local rich="1"..string.rep("0",60)
    option("WalletMode","Wallet  •  $"..Money.short(wallet),1,function()
        wallet=if wallet==rich then "2500000" else rich
    end)
    option("Eligibility",config.restricted and "Purchases unavailable" or "Purchases available",2,function()
        config.restricted=not config.restricted
        if config.restricted then using=false end
    end)
    option("Motion",config.reduceMotion and "Motion off" or "Motion on",3,function() config.reduceMotion=not config.reduceMotion end)
    label(board,"Studio only. Tap a setting to cycle.",30,H-147,W-60,39,6,"B9F5FF")
    textButton(board,"Back","Done",W*.25,H-93,W*.5,71,7,function()
        detail=false
        message=""
        redraw()
    end,"A7FF57","14AB23")
end
redraw=function()
    local prev=board
    local v=root.AbsoluteSize
    if v.X<1 or v.Y<1 then return end
    wide=v.X/v.Y>=1.19
    W,H=wide and 1128 or 720,wide and 756 or 925
    count=wide and 3 or 2
    zoom=math.min(v.X/(W+48),v.Y/(H+40),1.6)
    floats={}
    shade.Visible=not hidden
    if prev then prev:Destroy() end
    if hidden then
        if not demo then board=nil return end
        board=textButton(root,"Reopen","Bait Shop",14,14,155,49,5,function() hidden=false redraw() end,"FFDB50","FF8815")
        return
    end
    board=panel(root,"Market",0,0,W,H,3,"FFFFFF",18)
    board.AnchorPoint=mid
    board.Position=UDim2.fromScale(.5,.5)
    new("UIScale",board,{Scale=zoom})
    rim(board,5,ink)
    grad(board,"1C3859","07122F")
    if detail and demo then settings() else home() end
end
shade=new("Frame",root,{Name="Shade",BorderSizePixel=0,Size=UDim2.fromScale(1,1),ZIndex=1,BackgroundColor3=hex("061028"),BackgroundTransparency=.33})
local bg=new("ImageLabel",shade,{Name="Harbor",Size=UDim2.fromScale(1,1),BackgroundTransparency=1,ZIndex=1,ScaleType=Enum.ScaleType.Crop,ImageTransparency=.14})
fillImage(bg,"sky")
new("Frame",shade,{Name="BackgroundTint",Size=UDim2.fromScale(1,1),BorderSizePixel=0,ZIndex=2,BackgroundColor3=hex("061028"),BackgroundTransparency=.74})
local connections={}
local function listen(signal,handler)
    table.insert(connections,signal:Connect(handler))
end
listen(root:GetPropertyChangedSignal("AbsoluteSize"),redraw)
listen(Input.InputBegan,function(e,handled)
    if handled or Input:GetFocusedTextBox() then return end
    local k=e.KeyCode
    if k==Enum.KeyCode.B or k==Enum.KeyCode.ButtonB then
        if detail then detail=false redraw() elseif not hidden or demo then open(hidden) end
    elseif k==Enum.KeyCode.Left or k==Enum.KeyCode.ButtonL1 then page(-1)
    elseif k==Enum.KeyCode.Right or k==Enum.KeyCode.ButtonR1 then page(1) end
end)
listen(Input.TouchSwipe,function(d)
    if d==Enum.SwipeDirection.Left then page(1) elseif d==Enum.SwipeDirection.Right then page(-1) end
end)
local elapsed=0
listen(Run.RenderStepped,function(dt)
    if hidden or config.reduceMotion or detail then return end
    elapsed+=dt
    for _,e in ipairs(floats) do
        e.obj.Position=pos(e.p.X.Offset,e.p.Y.Offset+math.sin(elapsed*2.3+e.phase)*4)
    end
end)
if not demo then
    if bridge.changed then
        listen(bridge.changed,function()
            if not hidden then request("read") end
        end)
    end
    if bridge.show then
        listen(bridge.show,function(flag) open(flag==true) end)
    end
end
listen(window.Destroying,function()
    closed=true
    for _,v in ipairs(connections) do v:Disconnect() end
    for _,im in pairs(imageCache) do if im then im:Destroy() end end
end)
redraw()
