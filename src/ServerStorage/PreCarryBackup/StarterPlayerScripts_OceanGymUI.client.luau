-- LocalScript, StarterPlayerScripts. The server owns every gain, item and dollar.
local client = game:GetService("Players").LocalPlayer
local host = client:WaitForChild("PlayerGui")
local remote = game:GetService("ReplicatedStorage"):WaitForChild("GymAction")
local input = game:GetService("UserInputService")
local gui = game:GetService("GuiService")
local tweens = game:GetService("TweenService")
if host:FindFirstChild("OceanGym") then return end

local function make(kind, parent, name, props)
    local o = Instance.new(kind)
    o.Name = name
    for k,v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local px = UDim2.fromOffset
local fraction = UDim2.fromScale
local c = Color3.fromHex
local ink, white, mint, gold = c("050B24"), c("FFFFFF"), c("ABFF66"), c("FFE458")
local function panel(parent, name, x,y,w,h, a,b,r,outline,click)
    local o = make(click and "TextButton" or "Frame",parent,name,{
        Size=px(w,h), Position=px(x,y), BorderSizePixel=0, BackgroundColor3=white,
    })
    if click then o.Text = "" end
    make("UICorner",o,"Rounded",{CornerRadius=UDim.new(0,r)})
    if outline>0 then
        make("UIStroke",o,"Border",{ApplyStrokeMode=Enum.ApplyStrokeMode.Border,Color=ink,Thickness=outline})
    end
    local fill = make("UIGradient",o,"Color",{Rotation=90, Color=ColorSequence.new(c(a),c(b))})
    if click then
        make("UIStroke",make("Frame",o,"Highlight",{
            Position=px(3,3), Size=UDim2.new(1,-6,1,-6), BackgroundTransparency=1,
        }),"Rim",{Color=white,Transparency=.55,Thickness=2})
        make("UICorner",o:FindFirstChild("Highlight"),"Round",{CornerRadius=UDim.new(0,math.max(2,r-3))})
    end
    return o,fill
end
local function label(parent,name,text,x,y,w,h,maxSize,tint,align)
    local l = make("TextLabel",parent,name,{
        Size=px(w,h),Position=px(x,y),BackgroundTransparency=1,
        Font=Enum.Font.GothamBlack, TextScaled=true, TextWrapped=false,Text=text,
        TextColor3=tint or white, TextXAlignment=align or Enum.TextXAlignment.Center,
    })
    make("UITextSizeConstraint",l,"Limit",{MaxTextSize=maxSize,MinTextSize=5})
    make("UIStroke",l,"Ink",{Thickness=math.min(3,maxSize*.095),Color=ink})
    return l
end
local screen=make("ScreenGui",host,"OceanGym",{
    Enabled=true, ResetOnSpawn=false, DisplayOrder=34, ZIndexBehavior=Enum.ZIndexBehavior.Sibling,
    ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets,
})
local root=make("Frame",screen,"Safe",{Size=fraction(1,1),BackgroundTransparency=1})
local hud=panel(root,"HUD",0,0,552,236,"16538C","0C163E",18,5)
hud.AnchorPoint=Vector2.new(.5,1)
hud.Position=UDim2.new(.5,0,1,-14)
local hs=make("UIScale",hud,"Fit",{})
local title=panel(hud,"Header",-4,-3,560,49,"FFF483","FF9119",14,4)
local level=label(title,"Level","Strength",16,4,324,40,31,white,Enum.TextXAlignment.Left)
local wallet=panel(title,"Wallet",354,6,196,36,"4D2940","241C3E",12,2)
local balance=label(wallet,"Cash","...",7,0,182,35,26,mint)
local track=panel(hud,"LevelMeter",14,56,524,28,"050E2E","15234B",10,3)
local fill=panel(track,"Progress",0,0,0,28,"84F9FF","0C94FF",10,0)
local xpText=label(track,"XP","Waiting for gym",4,0,516,28,20)
local current=label(hud,"OwnedBar","",14,93,280,29,24,gold,Enum.TextXAlignment.Left)
local strength=label(hud,"Strength","",298,93,240,29,23,white,Enum.TextXAlignment.Right)
local gains=label(hud,"PerRep","",14,124,329,26,20,c("A8F6FF"),Enum.TextXAlignment.Left)
local reach=label(hud,"Reach","",349,124,189,26,20,mint,Enum.TextXAlignment.Right)
local train=panel(hud,"Hold",14,159,255,63,"8EEEFF","125BEB",12,4,true)
local trainText=label(train,"Action","Hold to train",5,2,245,44,29)
local strip=panel(train,"Timer",14,47,227,8,"071330","0D2754",4,0)
local progress=panel(strip,"Elapsed",0,0,0,8,"FCFF76","75FF46",4,0)
local upgrade, upgradeGrad=panel(hud,"Upgrade",283,159,255,63,"D7FF50","1CB520",12,4,true)
local upgradeText=label(upgrade,"Action","Upgrade",5,2,245,34,25)
local price=label(upgrade,"Cost","",4,34,247,26,21,gold)
local toast=panel(hud,"Notification",13,-66,526,49,"174076","0A1944",14,3)
toast.Visible=false
local note=label(toast,"Message","",9,3,508,43,23)
local overlay=make("Frame",root,"ConfirmOverlay",{
    Visible=false,Active=true, Size=fraction(1,1),
    BackgroundColor3=ink, BackgroundTransparency=.33,
    ZIndex=10,BorderSizePixel=0,
})
local dialog=panel(overlay,"ConfirmUpgrade",0,0,490,246,"144681","0C163D",18,5)
local ds=make("UIScale",dialog,"Fit",{})
dialog.Position=fraction(.5,.5)
dialog.AnchorPoint=Vector2.new(.5,.5)
local banner=panel(dialog,"Banner",-3,-5,496,55,"FFF095","FF9716",14,4)
label(banner,"Title","Upgrade pull-up bar?",7,3,482,49,33)
local target=label(dialog,"NewBar","",10,63,470,43,33,gold)
local amount=label(dialog,"Price","",9,107,472,28,23,mint)
label(dialog,"Preserve","Keep your Strength and XP",10,139,470,25,19,c("B9E5FF"))
local no=panel(dialog,"Cancel",16,174,212,56,"FF8390","D6093D",12,4,true)
local yes=panel(dialog,"Confirm",242,174,232,56,"DAFF57","12B41D",12,4,true)
label(no,"Text","Cancel",4,2,204,52,27)
label(yes,"Text","Confirm",4,2,224,52,27)
local function resize()
    local w,h=root.AbsoluteSize.X, root.AbsoluteSize.Y
    hs.Scale=math.max(.05,math.min((w-22)/560,(h-18)/382,1.09))
    ds.Scale=math.max(.05,math.min((w-24)/496,(h-24)/256,1.09))
end
root:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
resize()
local function number(n)
    local rev=string.reverse(string.format("%.0f",n)):gsub("(%d%d%d)","%1,")
    return (string.reverse(rev):gsub("^,",""))
end
local noticeVersion=0
local function tell(text)
    noticeVersion+=1
    local v=noticeVersion
    note.Text=text
    toast.Visible=true
    task.delay(2.4,function() if v==noticeVersion then toast.Visible=false end end)
end

local state, held, request, order, offer, expiry, timer
local function holdWord()
    return if held then "Training…" else (if input.TouchEnabled then "Hold to train" else "Hold E to train")
end
local function clearTimer()
    if timer then timer:Cancel() timer=nil end
    progress.Size=fraction(0,1)
end
local function stop()
    if not held then return end
    held=nil
    trainText.Text=holdWord()
    clearTimer()
    remote:FireServer("Stop")
end
local function start(source)
    if held or order or request or overlay.Visible or not state or not screen.Enabled then return end
    held=source
    trainText.Text=holdWord()
    remote:FireServer("Start")
end
local function close(confirming)
    if offer and not confirming then remote:FireServer("Cancel") end
    request=nil
    offer=nil
    overlay.Visible=false
    train.Selectable=true
    upgrade.Selectable=state~=nil and state.nextName~=nil
    if gui.SelectedObject==yes or gui.SelectedObject==no then gui.SelectedObject=upgrade end
end
local function suspend()
    stop()
    close()
end
local function cancel()
    if overlay.Visible then close() end
end

train.InputBegan:Connect(function(i)
    if i.UserInputType==Enum.UserInputType.Touch or i.UserInputType==Enum.UserInputType.MouseButton1 then
        start(i)
    end
end)
local function release(i)
    if held and (i==held or (i.UserInputType==Enum.UserInputType.MouseButton1
        and held.UserInputType==Enum.UserInputType.MouseButton1)
        or (i.KeyCode~=Enum.KeyCode.Unknown and i.KeyCode==held.KeyCode)) then
        stop()
    end
end
input.InputEnded:Connect(release)
train.InputEnded:Connect(release)
input.InputBegan:Connect(function(i,processed)
    if overlay.Visible then
        if i.KeyCode==Enum.KeyCode.ButtonB or i.KeyCode==Enum.KeyCode.Escape then close() end
        return
    end
    if input:GetFocusedTextBox() then return end
    if (not processed and i.KeyCode==Enum.KeyCode.E)
        or (i.KeyCode==Enum.KeyCode.ButtonA and gui.SelectedObject==train) then
        start(i)
    end
end)
input.WindowFocusReleased:Connect(suspend)
input.TextBoxFocused:Connect(suspend)
gui.MenuOpened:Connect(suspend)
client.CharacterRemoving:Connect(suspend)
screen:GetPropertyChangedSignal("Enabled"):Connect(function()
    if screen.Enabled then remote:FireServer("Sync") else suspend() end
end)
screen.Destroying:Connect(suspend)

upgrade.Activated:Connect(function()
    if not state or not state.nextName or request or order or overlay.Visible then return end
    if held or state.active then tell("Finish training before upgrading.") return end
    if not state.affordable then tell("Save "..state.nextCostLabel.." for "..state.nextName) return end
    local id={}
    request=id
    remote:FireServer("Quote")
    task.delay(5,function()
        if request==id then
            request=nil
            tell("Try opening the upgrade again.")
            remote:FireServer("Sync")
        end
    end)
end)
no.Activated:Connect(cancel)
yes.Activated:Connect(function()
    if not overlay.Visible or not offer or order then return end
    local selected=offer
    close(true)
    if os.clock()>=expiry then tell("Offer expired. Tap Upgrade again.") return end
    order=selected
    remote:FireServer("Buy",selected)
    task.delay(5,function()
        if order==selected then
            order=nil
            remote:FireServer("Sync")
        end
    end)
end)
local function showQuote(s)
    local key=s.quote
    offer=key
    expiry=os.clock()+14
    target.Text=s.nextName
    amount.Text="Spend "..s.nextCostLabel.." cash?"
    overlay.Visible=true
    train.Selectable=false
    upgrade.Selectable=false
    if gui.SelectedObject then gui.SelectedObject=no end
    task.delay(14,function()
        if offer==key then
            close()
            tell("Offer expired. Tap Upgrade again.")
        end
    end)
end

remote.OnClientEvent:Connect(function(s)
    local old=state
    state=s
    level.Text="Strength Lv. "..number(s.level)
    balance.Text=s.cashLabel
    strength.Text=number(s.strength).." Strength"
    reach.Text=number(2*s.strength).." m reach"
    current.Text=s.barName
    gains.Text="+"..number(s.strengthGain).." Strength   •   +"..number(s.xpGain).." XP per rep"
    xpText.Text=number(s.xp).." / "..number(s.needed).." XP"
    fill.Size=fraction(math.clamp(s.xp/s.needed,0,1),1)
    trainText.Text=holdWord()
    upgradeText.Text=if s.nextName then "Upgrade bar" else "All bars owned"
    price.Text=if s.nextName then s.nextCostLabel else "Keep training!"
    upgradeGrad.Color=if s.nextName and s.affordable
        then ColorSequence.new(c("D7FF50"),c("1CB520"))
        else ColorSequence.new(c("6E94BD"),c("294575"))
    upgrade.AutoButtonColor=s.nextName~=nil and s.affordable
    upgrade.Selectable=s.nextName~=nil and not overlay.Visible
    if s.purchased or (old and old.barName~=s.barName) then
        order=nil
        close()
        tell(s.barName.." equipped!")
    elseif s.message and s.message~="" then
        if not s.quote then request=nil order=nil end
        tell(s.message)
    elseif old and old.level<s.level then
        tell("Strength Lv. "..number(s.level).."!")
    end
    if offer and old and (s.nextName~=old.nextName or s.nextCostLabel~=old.nextCostLabel
        or not s.affordable or s.active) then close() end
    if request and s.quote and s.nextName and s.affordable and not s.active then
        request=nil
        showQuote(s)
    end
    if held and s.active and (not old or not old.active or old.strength~=s.strength or not timer) then
        clearTimer()
        timer=tweens:Create(progress,TweenInfo.new(1.5,Enum.EasingStyle.Linear),{Size=fraction(1,1)})
        timer:Play()
    elseif not s.active then
        clearTimer()
        if s.message and s.message~="" and held then stop() end
    end
end)
remote:FireServer("Sync")
