-- Fusion Lab. All mutations and prices come from the server. The controller owns one modal.
local Run = game:GetService("RunService")
local Gui = game:GetService("GuiService")
local Input = game:GetService("UserInputService")
local Lab = {}

local hex, px, rel = Color3.fromHex, UDim2.fromOffset, UDim2.fromScale
local center = Vector2.new(.5,.5)
local ink, panel, water = "08192C", "102B43", "163C56"
local paper, muted, mint, lime, gold, coral = "F6FBFF", "B5CDDD", "5AF4DD", "CAFA72", "FFD575", "FF958C"
local ranks = {"Normal","Shiny","Radiant","Ascended","Divine"}
local glows = {"8CD2EF","75FFE1","FFC94A","CF8AFF","FF8D9A"}
local strong, medium = Enum.Font.GothamBlack, Enum.Font.GothamMedium
local perPage = 4

local function ui(parent, class, values)
    local object = Instance.new(class)
    for k,v in pairs(values) do object[k] = v end
    object.Parent = parent
    return object
end
local function round(obj, n)
    ui(obj,"UICorner",{CornerRadius=UDim.new(0,n)})
end
local function border(obj, c, thick, fade)
    return ui(obj,"UIStroke",{Color=hex(c),Thickness=thick or 1.5,
        ApplyStrokeMode=Enum.ApplyStrokeMode.Border,Transparency=fade or 0})
end
local function frame(p,name,x,y,w,h,c,r)
    local obj = ui(p,"Frame",{Name=name,Position=px(x,y),Size=px(w,h),BorderSizePixel=0,
        BackgroundColor3=hex(c or ink),BackgroundTransparency=c and 0 or 1})
    if r then round(obj,r) end
    return obj
end
local function text(p,s,x,y,w,h,sz,c,left,font)
    local line = ui(p,"TextLabel",{BackgroundTransparency=1,Position=px(x,y),Size=px(w,h),
        Font=font or strong,Text=s,TextColor3=hex(c or paper),TextScaled=true,
        TextXAlignment=left and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center})
    ui(line,"UITextSizeConstraint",{MaxTextSize=sz,MinTextSize=7})
    return line
end
local function dot(p,x,y,d,c)
    local o=frame(p,"Bubble",x,y,d,d,c,1000)
    o.AnchorPoint=center
    return o
end
local function gradient(p,a,b)
    ui(p,"UIGradient",{Color=ColorSequence.new(hex(a),hex(b)),Rotation=78})
end
local function padActive()
    return Input:GetLastInputType().Name:find("Gamepad") ~= nil or Gui.SelectedObject ~= nil
end
local function eligible(f)
    return f.blocked == nil and (f.evolution or 0) < 4
end
local function uidTag(f)
    if f.carried then return "Carried" end
    -- Local slot stays unique even if private ID tails collide.
    return "#"..f._slot.." / "..string.sub(tostring(f.uid),-5)
end
local function sortGroups(rows)
    local buckets,order = {},{}
    for slot,f in ipairs(rows) do
        f._slot=f.slot or slot
        f.evolution=f.evolution or 0
        local key=f.id.."|"..f.tier.."|"..f.evolution
        local group=buckets[key]
        if not group then
            group={name=f.name,id=f.id,tier=f.tier,rank=f.evolution,items={},free=0}
            buckets[key]=group
            table.insert(order,group)
        end
        if f.carried then group.carried=f end
        table.insert(group.items,f)
        if eligible(f) then group.free+=1 end
    end
    table.sort(order,function(a,b)
        if (a.free>=3) ~= (b.free>=3) then return a.free>=3 end
        if a.free~=b.free then return a.free>b.free end
        if a.name~=b.name then return a.name<b.name end
        if a.tier~=b.tier then return a.tier<b.tier end
        return a.rank>b.rank
    end)
    for _,group in ipairs(order) do
        table.sort(group.items,function(a,b)
            if eligible(a)~=eligible(b) then return eligible(a) end
            return a._slot<b._slot
        end)
    end
    return order
end

-- The camera follows the original pivot and bounding box. This keeps tiny and giant
-- catches visible, including mesh overrides whose pivot is far from the center.
local function specimen(ctx,parent,copy,rank,w,h,cleanup)
    local v=ui(parent,"ViewportFrame",{Name="Specimen",Size=px(w,h),AnchorPoint=center,
        BackgroundTransparency=1,LightDirection=Vector3.new(.45,-.72,-.74),
        Ambient=hex("CEDCFF"),LightColor=hex("FFF1CC")})
    local ok,model=pcall(ctx.fish,copy.id,copy)
    if not ok or not model then
        text(v,"Art pending",0,h/2-13,w,26,15,muted)
        return v,function() end
    end
    local world=ui(v,"WorldModel",{})
    model.Parent=world
    if rank>0 and ctx.aura then
        local success,release=pcall(ctx.aura,model,rank,ctx.reduced)
        if success and type(release)=="function" then table.insert(cleanup,release) end
    end
    if ctx.swim and not ctx.reduced then
        local elapsed=0
        local swim
        swim=Run.Heartbeat:Connect(function(dt)
            elapsed+=dt
            if elapsed<1/24 or not v.Visible or not model.Parent then return end
            elapsed=0
            if not pcall(ctx.swim,model,os.clock()) then swim:Disconnect() end
        end)
        table.insert(cleanup,function() swim:Disconnect() end)
    end
    -- Include the added wings, crown or orbital fins when fitting the camera.
    local cf,sz
    if model:IsA("Model") then cf,sz=model:GetBoundingBox() else cf,sz=model.CFrame,model.Size end
    local camera=ui(v,"Camera",{FieldOfView=32})
    v.CurrentCamera=camera
    local tan=math.tan(math.rad(camera.FieldOfView/2))*.86
    local corners={}
    for x=-1,1,2 do for y=-1,1,2 do for z=-1,1,2 do
        table.insert(corners,cf:VectorToWorldSpace(sz*Vector3.new(x,y,z)*.5))
    end end end
    local function pose(yaw)
        local direction=Vector3.new(-math.sin(yaw),.17,math.cos(yaw)).Unit
        local turn=CFrame.lookAt(Vector3.zero,-direction)
        local distance=.1
        for _,corner in ipairs(corners) do
            local a=turn:VectorToObjectSpace(corner)
            distance=math.max(distance,a.Z+math.max(math.abs(a.X)*h/w,math.abs(a.Y))/tan)
        end
        camera.CFrame=CFrame.lookAt(cf.Position+direction*distance,cf.Position)
    end
    pose(.35)
    return v,pose
end

local function theater(parent,w,h,color)
    local pool=frame(parent,"Reactor",0,0,w,h,paper,16)
    gradient(pool,"155D77","091E39")
    border(pool,"3891A0",1,.4)
    local random=Random.new(713)
    for _=1,20 do
        local star=dot(pool,random:NextNumber(15,w-15),random:NextNumber(15,h-15),random:NextInteger(2,5),color)
        star.BackgroundTransparency=random:NextNumber(.42,.88)
    end
    for i=1,3 do
        local d=math.min(w,h)*(.43+i*.11)
        local circle=dot(pool,w/2,h/2,d,paper)
        circle.BackgroundTransparency=1
        border(circle,color,i==2 and 2 or 1,.65+i*.065)
    end
    return pool
end

function Lab.open(ctx,done)
    local alive,busy=true,false
    local groups,selected={},{}
    local groupIndex,page,groupPage=1,1,1
    local mode="browse"
    local quote,result
    local message=""
    local previous=Gui.SelectedObject
    local root=ui(ctx.parent,"Frame",{Name="TideboundLab",Size=rel(1,1),BackgroundColor3=hex("020A18"),
        BackgroundTransparency=.16,BorderSizePixel=0,Active=true,ZIndex=20,SelectionGroup=true})
    for _,edge in ipairs({"Up","Down","Left","Right"}) do
        root["SelectionBehavior"..edge]=Enum.SelectionBehavior.Stop
    end
    local shell=frame(root,"Chamber",0,0,1,1,ink,22)
    shell.AnchorPoint=center
    shell.Position=rel(.5,.5)
    border(shell,"35728B",2)
    local scale=ui(shell,"UIScale",{Scale=1})
    local permanent,cleanup={},{}
    local pageView,focused
    local width,height,portrait
    local buttons,activate={},{}
    local redraw,refresh,back
    local function releasePage()
        for _,fn in ipairs(cleanup) do pcall(fn) end
        cleanup={}
        if pageView then pageView:Destroy() end
        buttons,activate={},{}
    end
    local function close()
        if not alive then return end
        alive=false
        for _,connection in ipairs(permanent) do connection:Disconnect() end
        releasePage()
        if root.Parent then root:Destroy() end
        if previous and previous:IsDescendantOf(game) then
            pcall(function() Gui.SelectedObject=previous end)
        end
        done()
    end
    local function step(fn)
        local conn=Run.RenderStepped:Connect(fn)
        table.insert(cleanup,function() conn:Disconnect() end)
    end
    local function request(action,body,success,failure)
        if busy or not alive then return end
        busy=true
        message=action=="Fuse" and "Saving fusion…" or "Checking your collection…"
        redraw()
        task.spawn(function()
            local ok,data=pcall(ctx.rpc,action,body)
            if not alive then return end
            busy=false
            message=""
            if ok and type(data)=="table" and data.ok then
                success(data)
            else
                ctx.sound("Miss")
                message=ok and type(data)=="table" and data.error or "Connection lost. Check your inventory."
                if failure then failure() end
            end
            if alive then redraw() end
        end)
    end
    refresh=function()
        mode="browse"
        groups={}
        groupIndex,groupPage,page=1,1,1
        quote,result=nil,nil
        selected={}
        request("Inventory",{},function(data)
            groups=sortGroups(data.fish)
        end)
    end
    back=function()
        if busy or mode=="merge" then return end
        message=""
        if mode=="review" then
            mode="pick"
            quote=nil
        elseif mode=="pick" then
            mode="browse"
            page=groupPage
            selected={}
        elseif mode=="win" or mode=="reload" then
            refresh()
            return
        else close() return end
        redraw()
    end
    local function button(p,key,label,x,y,w,h,bg,fg,callback)
        local enabled=callback~=nil and not busy
        local control=ui(p,"TextButton",{Name=key,Text="",Position=px(x,y),Size=px(w,h),
            BorderSizePixel=0,BackgroundColor3=hex(bg),Active=enabled,Selectable=enabled,
            AutoButtonColor=enabled,BackgroundTransparency=enabled and 0 or .38})
        round(control,11)
        if label~="" then
            text(control,label,6,3,w-12,h-6,math.min(18,math.floor(h*.44)),fg)
        end
        if enabled then
            buttons[#buttons+1]=control
            activate[control]=function()
                if alive and not busy and control.Parent then
                    ctx.sound("Tap")
                    callback()
                end
            end
            control.Activated:Connect(activate[control])
        end
        return control
    end
    local function focus(target)
        if target and target.Selectable and padActive() then Gui.SelectedObject=target end
    end
    local reviewTime
    local function askQuote()
        if #selected~=3 then return end
        local ids={}
        for _,f in ipairs(selected) do table.insert(ids,f.uid) end
        request("Quote",{uids=ids},function(response)
            quote=response
            mode="review"
            reviewTime=os.clock()
        end,function() mode="reload" end)
    end
    local mergeStart
    local function fuse()
        if not quote then return end
        -- On phones the primary action stays in thumb reach. Prevent the
        -- second tap of a double tap on Review from confirming the trade.
        if os.clock()-reviewTime<.75 then return end
        if workspace:GetServerTimeNow()>=quote.expiresAt then
            mode="pick"
            quote=nil
            message="Preview expired. Review your three again."
            redraw()
            return
        end
        request("Fuse",{token=quote.token},function(response)
            result=response.fish
            mode="merge"
            mergeStart=os.clock()
            ctx.sound("Charge")
        end,function()
            -- A lost response can mean a successful save. Require a fresh inventory
            -- before offering any more destructive actions.
            quote=nil
            selected={}
            mode="reload"
        end)
    end

    local function celebrate()
        local rank=result.evolution
        local color=glows[rank+1]
        local w,h=width-28,height-28
        local pool=theater(pageView,w,h,color)
        pool.Position=px(14,14)
        pool.ClipsDescendants=true
        local cx,cy=w/2,h*.46
        local radius=math.min(w*.39,h*.34)
        local orbit={}
        local burst={}
        local halo=dot(pool,cx,cy,8,color)
        halo.BackgroundTransparency=1
        local light=border(halo,color,3,.15)
        local target=math.min(w*.78,h*.76)
        local hero,pose=specimen(ctx,pool,result,rank,target,target*.68,cleanup)
        hero.Position=px(cx,cy)
        hero.Visible=mode=="win"
        local function showWin()
            text(pool,ranks[rank+1].." "..result.name,18,14,w-36,45,31,color)
            text(pool,result.tier.."   /   "..result.size.."   /   "..result.mutation.."   /   "..result.yieldPct.."% yield",12,62,w-24,25,16,paper)
            text(pool,ctx.cash(result.rate).." / sec     •     "..2^rank.."× evolution",15,h-111,w-30,33,22,gold)
            local go=button(pool,"Collection","Back to collection",cx-138,h-65,276,48,lime,ink,refresh)
            focus(go)
        end
        if mode=="win" then showWin() return end
        local mergeTitle=text(pool,"Fusing three copies…",12,18,w-24,35,23,paper)
        local skip=button(pool,"Reveal","Show result",cx-88,h-60,176,42,water,paper,function()
            mode="win"
            ctx.sound("Win")
            redraw()
        end)
        focus(skip)
        if not ctx.reduced then
            for i=1,3 do
                local d=radius*.86
                local fish=specimen(ctx,pool,quote.inputs[i],rank-1,d,d*.71,cleanup)
                orbit[i]=fish
            end
            for i=1,22 do
                local spark=frame(pool,"Glint",cx,cy,6,6,i%2==1 and color or paper,2)
                spark.AnchorPoint=center
                spark.Rotation=45
                spark.Visible=false
                burst[i]=spark
            end
        end
        local popped=false
        step(function()
            local t=os.clock()-mergeStart
            if not alive then return end
            if ctx.reduced or t>=2.55 then
                mode="win"
                ctx.sound("Win")
                redraw()
                return
            end
            local phase=math.clamp(t/1.58,0,1)
            local r=radius*(.78+.16*math.sin(phase*math.pi))*(1-phase^3)
            for i,fish in ipairs(orbit) do
                local a=(i-1)*math.pi*2/3+phase^2*math.pi*2.3-.91
                fish.Position=px(cx+math.cos(a)*r,cy+math.sin(a)*r)
                fish.Rotation=10*math.sin(a)
                fish.ImageTransparency=phase^9
            end
            local after=math.clamp((t-1.58)/.97,0,1)
            local size=math.max(5,1.78*r+after*radius*2.7)
            halo.Size=px(size,size)
            light.Transparency=.12+.88*after
            if t>=1.58 then
                if not popped then
                    popped=true
                    ctx.sound("Fusion")
                    mergeTitle.Text=ranks[rank+1].." unlocked!"
                    mergeTitle.TextColor3=hex(color)
                    hero.Visible=true
                end
                local grow=.24+.76*(1-(1-math.min(1,after*2.2))^3)+.115*math.sin(after*math.pi)
                hero.Size=px(target*grow,target*.68*grow)
                pose(.35+(1-after)^3*1.8)
                for i,spark in ipairs(burst) do
                    local angle=i*math.pi/11
                    local speed=radius*(.88+.47*(i%4)/3)
                    local dst=speed*(1-(1-after)^3)
                    spark.Position=px(cx+math.cos(angle)*dst,cy+math.sin(angle)*dst)
                    spark.Visible=true
                    spark.BackgroundTransparency=after^2
                    spark.Rotation=45+after*180
                end
            end
        end)
    end

    local function backdrop(group)
        local w,h=if portrait then width-28 else 320, if portrait then 150 else 296
        local rank=quote and quote.evolution or (group and group.rank or 0)
        local color=glows[rank+1]
        local pool=theater(pageView,w,h,color)
        pool.Position=px(14,62)
        if not group then
            text(pool,"3   →   1",14,h/2-42,w-28,50,36,mint)
            text(pool,"Match three fish to evolve.",10,h/2+12,w-20,26,17,paper)
            return
        end
        local chosen = selected[#selected] or group.items[1]
        if quote then
            for _,copy in ipairs(quote.inputs) do
                if copy.uid==quote.keepUid then chosen=copy break end
            end
        end
        local model,pose=specimen(ctx,pool,chosen,rank,w-14,h-54,cleanup)
        model.Position=px(w/2,h/2)
        if not ctx.reduced then
            local start=os.clock()
            step(function()
                local t=os.clock()-start
                model.Position=px(w/2,h/2+3*math.sin(t*2))
                pose(.32+.34*math.sin(t*.82))
            end)
        end
        text(pool,group.name,12,4,w-24,28,20,paper)
        local description=group.tier.."    /    "..ranks[rank+1].."   ×"..2^rank
        text(pool,description,10,h-29,w-20,24,16,color)
    end

    local function copyRow(f,x,y,w,h,index)
        local chosen=table.find(selected,f)
        local review=mode=="review"
        local retained=review and f.uid==quote.keepUid
        local tone,tag
        if review then
            tone=if retained then lime else coral
            tag=if retained then "KEEP" else "USE"
        elseif not eligible(f) then
            tone,tag=muted,f.blocked or "Max rank"
        elseif chosen then
            tone,tag=mint,"✓  "..chosen
        else
            tone,tag=paper,"Pick"
        end
        local function toggle()
            if chosen then
                table.remove(selected,chosen)
            elseif #selected<3 then
                table.insert(selected,f)
                ctx.sound("Select")
            else
                message="Three selected. Unpick a fish to swap it."
                redraw()
                return
            end
            message=""
            redraw()
        end
        local c=button(pageView,"Row"..index,"",x,y,w,h,if chosen then "16455B" else panel,paper,
            not review and not f.carried and eligible(f) and toggle or nil)
        if review or chosen then border(c,tone,1.5,.15) end
        if review then c.BackgroundTransparency=0 end
        text(c,uidTag(f),12,4,w*.36,23,16,if f.carried then mint else paper,true)
        text(c,ctx.cash(f.rate).."/s",w*.4,4,w*.34,23,16,gold,false)
        text(c,f.size.."   /   "..f.mutation.."   /   "..f.yieldPct.."% yield",
            12,27,w*.74-12,h-31,15,muted,true,medium)
        local badge=frame(c,"Status",w*.76,(h-32)/2,w*.24-9,32,ink,9)
        text(badge,tag,4,2,w*.24-17,28,15,tone)
        return c
    end

    local function groupRow(g,x,y,w,h,i,index)
        local active=i==groupIndex
        local c=button(pageView,"Row"..index,"",x,y,w,h,active and "174859" or panel,paper,function()
            groupIndex=i
            message=""
            redraw()
        end)
        if active then border(c,mint,2) end
        local free=g.free>=3
        local color=free and lime or muted
        text(c,g.name,13,4,w*.72-12,24,18,paper,true)
        text(c,g.tier.."   /   "..ranks[g.rank+1].."   ×"..2^g.rank,13,28,w*.72-12,h-32,15,glows[g.rank+1],true,medium)
        local badge=frame(c,"Count",w*.74,(h-36)/2,w*.26-10,36,ink,10)
        text(badge,if g.rank==4 then "MAX" else g.free.." free",4,3,w*.26-18,30,16,color)
        return c
    end

    local function changePage(delta)
        page+=delta
        if mode=="browse" then groupIndex=(page-1)*perPage+1 end
        message=""
        redraw()
    end

    local navMode=false
    local function navigation(first)
        for i,b in ipairs(buttons) do
            b.NextSelectionDown=buttons[i%#buttons+1]
            b.NextSelectionUp=buttons[(i-2)%#buttons+1]
            b.NextSelectionLeft=b.NextSelectionUp
            b.NextSelectionRight=b.NextSelectionDown
        end
        if navMode or padActive() then
            local target=first
            if focused and focused.mode==mode then
                for _,b in ipairs(buttons) do
                    if b.Name==focused.name then target=b break end
                end
            end
            if target and target.Selectable then Gui.SelectedObject=target end
        end
    end

    redraw=function()
        if not alive then return end
        local current=Gui.SelectedObject
        if current and current:IsDescendantOf(root) then
            focused={mode=pageView.Name,name=current.Name}
            navMode=true
        end
        releasePage()
        pageView=frame(shell,mode,0,0,width,height)
        if mode=="merge" or mode=="win" then
            celebrate()
            navigation(buttons[1])
            return
        end
        local browsing=mode=="browse"
        local review=mode=="review"
        local group=groups[groupIndex]
        local exit
        local left=65
        if browsing or mode=="reload" then
            for i,color in ipairs({mint,gold,coral}) do
                local gem=frame(pageView,"Gem",i==1 and 28 or i==2 and 18 or 38,i==1 and 12 or 30,16,16,color,4)
                gem.Rotation=45
            end
        else
            exit=button(pageView,"Back","‹ Back",14,9,82,42,water,paper,back)
            left=109
        end
        text(pageView,if group and group.carried then "Fusion Lab  /  Carried catch" else "Fusion Lab",left,8,width-left-82,43,26,paper,true)
        local quit=button(pageView,"Close","×",width-60,9,46,42,water,paper,close)
        backdrop(group)
        local x,y=if portrait then 14 else 350, if portrait then 222 else 62
        local w=width-x-14
        local stride=if portrait then 67 else 62
        local entries=if browsing then groups elseif review then (quote.inputs or selected) elseif group then group.items else {}
        local pages=math.max(1,math.ceil(#entries/perPage))
        local first
        if mode=="reload" or not group then
            text(pageView,if busy then "Checking collection…" elseif message~="" then "Refresh required" else "No fish yet",
                x,y+74,w,36,23,paper)
            text(pageView,if mode=="reload" then "Check which fish are in your bag." else "Catch three matching fish to begin.",
                x,y+114,w,26,16,muted,false,medium)
        else
            local heading=if browsing then "Choose a set" elseif review then "Review fusion" else "Select   "..#selected.." / 3"
            text(pageView,heading,x+4,y,if review then w-120 else w-160,42,21,paper,true)
            if review then
                local timer=text(pageView,"",x+w-110,y,110,40,15,gold)
                local function countdown()
                    local leftTime=math.ceil(quote.expiresAt-workspace:GetServerTimeNow())
                    timer.Text=if leftTime>0 then leftTime.."s left" else "Expired"
                    timer.TextColor3=hex(leftTime>5 and gold or coral)
                end
                countdown()
                step(countdown)
            elseif pages>1 then
                button(pageView,"Prev","‹",x+w-152,y,42,40,water,paper,page>1 and function() changePage(-1) end or nil)
                text(pageView,page.." / "..pages,x+w-108,y,64,40,15,paper)
                button(pageView,"Next","›",x+w-42,y,42,40,water,paper,page<pages and function() changePage(1) end or nil)
            end
            for index=1,perPage do
                local i=(review and 0 or page-1)*perPage+index
                local item=entries[i]
                if not item then break end
                local rowY=y+48+(index-1)*stride
                local row
                if browsing then
                    row=groupRow(item,x,rowY,w,stride-6,i,index)
                else
                    if review then
                        -- Show the current server snapshot, matching the original slot by UID.
                        for _,old in ipairs(selected) do
                            if old.uid==item.uid then item._slot=old._slot break end
                        end
                    end
                    row=copyRow(item,x,rowY,w,stride-6,index)
                end
                if not first and row.Selectable then first=row end
            end
            if review then
                local summary=frame(pageView,"Output",x,y+48+3*stride,w,stride-6,"103D41",11)
                text(summary,"Result   /   "..ranks[quote.evolution+1],11,3,w*.56-12,26,17,mint,true)
                text(summary,ctx.cash(quote.rate).."/s",w*.56,3,w*.44-10,26,19,gold)
                -- Compare the selected copies, including any carried catch. Never round
                -- the digit strings through a floating-point conversion for comparison.
                local before,after=quote.combined,quote.rate
                local lower=#after<#before or (#after==#before and after<before)
                local comparison=if group.carried then "Three fish combined" elseif lower then "Income drops"
                    elseif before==after then "Same income" else "Income rises"
                local rates=if group.carried then ctx.cash(before).."/s" else ctx.cash(before).."/s   →   "..ctx.cash(after).."/s"
                text(summary,comparison.."    "..rates,11,28,w-22,stride-37,15,if lower and not group.carried then coral else paper,true)
            end
        end

        local label,hint,action
        if mode=="reload" or not group then
            label,hint,action="Refresh collection","Only matching species, rarity and evolution can fuse.",refresh
        elseif browsing then
            label="View copies  ("..#group.items..")"
            hint=if group.carried then "Your carried catch needs two matching tank fish. Close to keep carrying."
                else "Match species, rarity and evolution. Three free fish make one stronger fish."
            action=function()
                if group.carried then selected={group.carried} end
                groupPage=page
                page=1
                mode="pick"
                message=""
                redraw()
            end
        elseif review then
            label="Fuse 3 into 1"
            hint=if group.carried then "Includes your carried catch. Both fish marked USE are permanently consumed."
                else "Free 2 tank slots. Both fish marked USE are permanently consumed."
            action=fuse
        else
            label="Review fusion"
            hint=if group.free<3 then "You need three available copies in this set." else "Highest earner evolves. For ties, your first pick wins."
            if group.carried then
                hint=if group.free<3 then "Need two free matches. Close to continue carrying."
                    else "Carried catch included. Select two fish from your tank."
            end
            action=#selected==3 and askQuote or nil
        end
        local bottom=height-66
        local bw=if portrait then width-28 else 246
        local leftButton=if review and not portrait then 14 else width-14-bw
        local area=if portrait then width-36 else width-bw-58
        local note=text(pageView,message~="" and message or hint,
            if review and not portrait then bw+34 else 18,
            if portrait then bottom-62 else bottom-5,area,56,16,
            if busy then mint elseif message~="" or review then coral else muted,not portrait,Enum.Font.GothamBold)
        note.TextWrapped=true
        local go=button(pageView,"Action",busy and "Please wait…" or label,leftButton,bottom,bw,49,
            if not action or busy then water elseif review then coral else lime,if not action or busy then muted else ink,action)
        navigation(if review then exit else first or exit or (go.Selectable and go) or quit)
    end

    local function resize()
        local bounds=root.AbsoluteSize
        local compact=bounds.X<bounds.Y*1.29
        local changed=compact~=portrait
        portrait=compact
        width,height=if portrait then 384 else 882, if portrait then 672 else 448
        shell.Size=px(width,height)
        scale.Scale=math.clamp(math.min((bounds.X-10)/width,(bounds.Y-10)/height),.05,1.25)
        if changed and pageView then redraw() end
    end
    resize()
    table.insert(permanent,root:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize))
    table.insert(permanent,root.AncestryChanged:Connect(function()
        if not root:IsDescendantOf(game) then close() end
    end))
    table.insert(permanent,Input.InputBegan:Connect(function(input,used)
        if not alive or Input:GetFocusedTextBox() then return end
        local k=input.KeyCode
        if k==Enum.KeyCode.ButtonB or k==Enum.KeyCode.Backspace or k==Enum.KeyCode.Escape then
            back()
        elseif (k==Enum.KeyCode.Return or k==Enum.KeyCode.KeypadEnter)
            and not used and activate[Gui.SelectedObject] then
            activate[Gui.SelectedObject]()
        elseif k==Enum.KeyCode.Tab and not used and #buttons>0 then
            navMode=true
            local i=table.find(buttons,Gui.SelectedObject) or 0
            local shift=Input:IsKeyDown(Enum.KeyCode.LeftShift) or Input:IsKeyDown(Enum.KeyCode.RightShift)
            Gui.SelectedObject=buttons[(i+(shift and -2 or 0))%#buttons+1]
        elseif input.UserInputType==Enum.UserInputType.Touch or input.UserInputType==Enum.UserInputType.MouseButton1 then
            navMode=false
        elseif input.UserInputType.Name:find("Gamepad") and not Gui.SelectedObject and #buttons>0 then
            navMode=true
            Gui.SelectedObject=buttons[1]
        end
    end))
    refresh()
    return close
end

return Lab
