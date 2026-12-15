local D = require("mazrim_costume_guide/data")
local M = require("mazrim_costume_guide/model")
local Library = require("mazrim_costume_guide/build_library")
local Picker = require("mazrim_costume_guide/picker")
local Suggestions = require("mazrim_costume_guide/suggestions")
local Practice = require("mazrim_costume_guide/practice")
local Skin = require("mazrim_costume_guide/skin")
local Targets = require("mazrim_costume_guide/targets")
local Current = require("mazrim_costume_guide/current")
local ATELIER = "Addon/mazrim_costume_guide/atelier.dds"
local U = {}
local FINAL_GRADE = D.maxGrade
local SALVAGE_WAIT = 4000
local MORNSTONE_IMAGE = "Addon/mazrim_costume_guide/brilliant_moonstone.dds"
local SYNTHESIS_TAB = 4
local SYNTHESIS_POLL_MS = 150
local GLOW_FRAME_MS = 32
local GLOW_CYCLE_MS = 2000
local NOTICE_OPACITY = {.10,.24,.52,1}

-- Antique Gold, as used in Mazrim Raid Frames and Tools.
local C = {
    bg={.112,.105,.096}, well={.185,.17,.145}, edge={.36,.31,.22},
    strip={.076,.073,.067}, trim={.38,.31,.195}, rail={.072,.125,.132}, railLift={.105,.177,.177},
    text={.98,.934,.833}, muted={.772,.735,.656}, hint={.90,.759,.484},
    active={.285,.221,.138}, gold={.918,.765,.462}, actionText={.157,.109,.058},
    hover={.259,.213,.152}, pressed={.216,.179,.13}, unavailable={.14,.13,.11},
    good={.55,.871,.768}, warn={.977,.759,.409}, jade={.107,.20,.174}, amber={.239,.164,.098},
    danger={1,.66,.49}, wine={.225,.147,.162},
}
local function call(object, method, ...)
    local ok, fn = pcall(function() return object and object[method] end)
    if not ok or type(fn) ~= "function" then return false end
    return pcall(fn, object, ...)
end
local function releaseWidgetHandlers(widget)
    for _,event in ipairs({"OnClick","OnDragStart","OnDragStop","OnDragEnd","OnTextChanged",
        "OnWheelUp","OnWheelDown","OnEnter","OnLeave","OnMouseDown","OnMouseUp"}) do
        call(widget,"ReleaseHandler",event)
    end
end
local function synthesisWindow()
    local ok, window = pcall(function()
        local native = ADDON:GetContent(UIC.ENCHANT_WINDOW)
        if not native or native:IsVisible() ~= true then return end
        local panes = native.tab and native.tab.window
        local pane = panes and panes[SYNTHESIS_TAB]
        -- The slot can be reused for another tab when evolving equipment is disabled.
        if pane and pane.tabSubMenu and pane.slotSecondMaterialItem and pane.targetCurExpGuage
            and pane:IsVisible() == true then
            return native
        end
    end)
    if ok then return window end
end
local function clone(values)
    local result = {}
    for key,value in pairs(values or {}) do result[key] = value end
    return result
end
local function same(a,b)
    for key,value in pairs(a) do if b[key] ~= value then return false end end
    for key,value in pairs(b) do if a[key] ~= value then return false end end
    return true
end
local function hasText(text,query)
    return text:lower():find(query:lower(),1,true) ~= nil
end
local function limitName(text)
    local characters=0
    for index=1,#text do
        local byte=text:byte(index)
        if byte<128 or byte>=192 then characters=characters+1 end
        if characters>44 then return text:sub(1,index-1)end
    end
    return text
end
local function characterEnds(text)
    local ends={}
    for index=1,#text do
        local following=text:byte(index+1)
        if not following or following<128 or following>=192 then ends[#ends+1]=index end
    end
    return ends
end
local function cleanLine(text)
    return (text or ""):gsub("%s+"," "):match("^%s*(.-)%s*$")
end

function U.new(api, store, inventory)
    local library = Library.open(api, store.data)
    local grades, roles, stats = {}, {}, {costume={},underwear={}}
    local gearNames = {costume="Costume",underwear="Undergarments"}
    for _,grade in ipairs(D.grades) do grades[grade.id] = grade end
    for _,role in ipairs(D.archetypes) do roles[role.id] = role.label end
    for gear,rows in pairs(D.stats) do
        for _,row in ipairs(rows) do stats[gear][row.id] = row end
    end

    local root, dock, synthesisListener, picker, nameBox, editor
    local previousResult, recent = nil, {}
    local planView, tabLines = {}, {}
    local savePage, currentEditor, path, rail
    local salvageOverlay, salvageRemaining, salvageStarted, salvageSeconds
    local skin=Skin.new()
    local labels, buttons, widgets, panels, planRows = {}, {}, {}, {}, {}
    local widths, fonts, blocks = {}, {}, {}
    local self = {}
    local page, visible, dead = "start", false, false
    local draft, selected, priorTargets
    local stale, dirty, itemChanged = false,false,false
    local practice, practiceFull = false,false
    local checkingResult = false
    local rollOrigin = "manual"
    local status, reviewReturn, saveReturn = "", "source", "plan"
    local refresh, go

    local function place(widget,parent,x,y,w,h)
        widget:RemoveAllAnchors()
        widget:SetExtent(w,h)
        widget:AddAnchor("TOPLEFT",parent,x,y)
        widths[widget]=w
    end
    local function tint(widget,color)
        call(widget,"SetColor",color[1],color[2],color[3],1)
    end
    local function make(kind,id,parent,x,y,w,h)
        local widget = api.Interface:CreateWidget(kind,"mcg_"..id,parent)
        widgets[#widgets+1] = widget
        place(widget,parent,x,y,w,h)
        widget:Show(true)
        return widget
    end
    local function rect(parent,x,y,w,h,color,alpha)
        local drawable = parent:CreateColorDrawable(color[1],color[2],color[3],alpha or 1,"background")
        place(drawable,parent,x,y,w,h)
        drawable:Show(true)
        return drawable
    end
    local function frame(parent,w,h,header,crest)
        local edge=rect(parent,0,0,w,h,C.edge)
        local background=rect(parent,1,1,w-2,h-2,C.bg)
        local textured,resize=skin:frame(parent,w,h,header,crest)
        if textured then
            edge:Show(false)
            background:Show(false)
            return true,resize
        end
        rect(parent,1,1,w-2,4,C.trim)
        return false,function(nextHeight)
            place(edge,parent,0,0,w,nextHeight)
            place(background,parent,1,1,w-2,nextHeight-2)
        end
    end
    local function measure(widget,text)
        local ok,width=call(widget.style,"GetTextWidth",text)
        if ok and type(width)=="number" and (width>0 or text=="") then return width end
        return #characterEnds(text)*(fonts[widget] or 13)
    end
    local function prefix(widget,text,width,suffix)
        local ends=characterEnds(text)
        local low,high=0,#ends
        while low<high do
            local middle=math.floor((low+high+1)/2)
            if measure(widget,text:sub(1,ends[middle])..suffix)<=width then low=middle
            else high=middle-1 end
        end
        return low==0 and 0 or ends[low]
    end
    local function fit(widget,text,width)
        if measure(widget,text)<=width then return text end
        if measure(widget,"...")>width then return "" end
        return text:sub(1,prefix(widget,text,width,"...")):gsub("%s+$","").."..."
    end
    local function lines(widget,text,width,count)
        width=math.max(0,width-4)
        local result={}
        local rest=(text or ""):gsub("\r","")
        while #result<count and rest~="" do
            if #result==count-1 then
                result[#result+1]=fit(widget,cleanLine(rest),width)
                break
            end
            local first,following=rest:match("^([^\n]*)\n(.*)$")
            first=cleanLine(first or rest)
            if measure(widget,first)<=width then
                result[#result+1]=first
                rest=following or ""
            else
                local length=prefix(widget,first,width,"")
                if length==0 then break end
                local split=first:sub(1,length):match("^.*() ")
                if split and first:sub(length+1,length+1)~=" " then length=split-1 end
                result[#result+1]=first:sub(1,length)
                rest=first:sub(length+1):gsub("^%s+","")..(following and "\n"..following or "")
            end
        end
        return result
    end
    local function setLine(widget,text)
        widget:SetText(fit(widget,cleanLine(text),math.max(0,(widths[widget] or 0)-4)))
    end
    local function label(id,parent,text,x,y,w,h,size,color)
        local widget = make("label",id,parent,x,y,w,h)
        fonts[widget]=size or 13
        widget.style:SetFontSize(fonts[widget])
        widget.style:SetAlign(ALIGN.LEFT)
        tint(widget.style,color or C.text)
        call(widget.style,"SetEllipsis",false)
        call(widget,"Clickable",false)
        call(widget,"EnablePick",false)
        labels[id] = widget
        setLine(widget,text)
        return widget
    end
    local function caption(id,text,color)
        local block=blocks[id]
        if not block then
            local widget=labels[id]
            setLine(widget,text)
            tint(widget.style,color or C.text)
            return
        end
        local values=lines(block[1],text,widths[block[1]],#block)
        for index,widget in ipairs(block) do
            widget:SetText(values[index] or "")
            tint(widget.style,color or C.text)
        end
    end
    local function labelBlock(id,parent,text,x,y,w,lineHeight,count,size,color)
        local block={}
        blocks[id]=block
        for index=1,count do
            local lineId=index==1 and id or id.."_line_"..index
            block[index]=label(lineId,parent,"",x,y+(index-1)*lineHeight,w,lineHeight,size,color)
        end
        caption(id,text,color)
    end
    local function renderButton(item)
        local state=item.state
        if state~="unavailable" then
            state=item.pressed and "pressed" or item.hover and "hover" or state
        end
        local artwork=item.art and item.art(state,widths[item.o],item.height) or false
        if item.artwork~=artwork then
            item.artwork=artwork
            item.border:Show(not artwork)
            item.fill:Show(not artwork)
        end
        if not artwork then
            local fill=state=="action" and C.gold or state=="selected" and C.active or C[state] or item.base or C.well
            tint(item.fill,fill)
            tint(item.border,(state=="action" or state=="selected" or state=="hover" or state=="pressed") and C.gold or item.flat and fill or C.edge)
        end
        tint(item.text.style,state=="action" and C.actionText or state=="unavailable" and C.muted or C.text)
    end
    local function button(id,parent,text,x,y,w,h,action,isModal)
        local widget = make("button",id,parent,x,y,w,h)
        local border = rect(widget,0,0,w,h,C.edge)
        local fill = rect(widget,1,1,w-2,h-2,C.well)
        local inset=w<=40 and 2 or 8
        local title = label(id.."_caption",widget,text,inset,0,w-2*inset,h,13)
        title.style:SetAlign(ALIGN.CENTER)
        local item={o=widget,border=border,fill=fill,text=title,height=h,state="neutral",
            art=id=="launcher" and skin:button(widget,w,h) or nil}
        buttons[id]=item
        renderButton(item)
        call(widget,"SetHandler","OnEnter",function()
            if dead then return end
            item.hover=true
            renderButton(item)
        end)
        call(widget,"SetHandler","OnLeave",function()
            if dead then return end
            item.hover,item.pressed=false,false
            renderButton(item)
        end)
        call(widget,"SetHandler","OnMouseDown",function(a,b)
            if dead or a=="RightButton" or b=="RightButton" then return end
            item.pressed=true
            renderButton(item)
        end)
        call(widget,"SetHandler","OnMouseUp",function()
            if dead then return end
            item.pressed=false
            renderButton(item)
        end)
        widget:SetHandler("OnClick",function(a,b)
            if dead or not visible or a=="RightButton" or b=="RightButton" then return end
            if salvageRemaining~=nil and id~="salvage_ok" then return end
            if parent ~= root and parent ~= dock and not isModal then
                local ok,shown = call(parent,"IsVisible")
                if ok and shown == false then return end
            end
            if picker and picker:IsOpen() and not isModal then return end
            if editor and page=="targets" and not isModal then editor:Blur() end
            if currentEditor and page=="current" and not isModal then currentEditor:Blur() end
            action()
        end)
        return widget
    end
    local function paintButton(id,text,active,primary,available)
        local item = buttons[id]
        setLine(item.text,text)
        item.state=available==false and "unavailable" or active and (primary and "action" or "selected") or "neutral"
        renderButton(item)
    end
    local function showButton(id,show)
        buttons[id].o:Show(show == true)
    end
    local function panel(id)
        local widget = make("emptywidget",id,root,260,90,608,472)
        panels[id] = widget
        return widget
    end
    -- All illustrations are optional. The text remains usable without DDS support.
    local function emblem(parent,index,x,y,size)
        local ok,o=call(parent,"CreateImageDrawable",ATELIER,"artwork")
        if not ok or not o then return end
        local function set(i)
            return call(o,"SetCoords",(i%4)*128,math.floor(i/4)*128,128,128)
        end
        call(o,"SetTexture",ATELIER)
        if not set(index) then call(o,"SetVisible",false);return end
        place(o,parent,x,y,size,size)
        call(o,"SetColor",1,1,1,1)
        if not call(o,"SetVisible",true) then call(o,"Show",true)end
        return set
    end
    local function heading(id,parent,text,x,y,w,h,size,color)
        local widget=label(id,parent,text,x,y,w,h,size,color)
        widget.style:SetAlign(ALIGN.CENTER)
        return widget
    end
    local function styleButton(id,x,y,w,h,size,base,flat,center)
        local item=buttons[id]
        item.base,item.flat=base,flat
        place(item.text,item.o,x,y,w,h)
        item.text.style:SetFontSize(size)
        fonts[item.text]=size
        item.text.style:SetAlign(center and ALIGN.CENTER or ALIGN.LEFT)
        renderButton(item)
    end
    local function say(message)
        status = message or ""
        if labels.credit then labels.credit:Show(page=="start" and status=="") end
        caption("notice",status,C.muted)
    end
    local function uiTime()
        local ok,now=call(api.Time,"GetUiMsec")
        if ok and type(now)=="number" then return now end
    end
    local function paintSalvageTimer()
        local seconds=math.ceil(salvageRemaining/1000)
        if seconds==salvageSeconds then return end
        salvageSeconds=seconds
        local ready=seconds==0
        paintButton("salvage_ok",ready and "OK" or "OK ("..seconds.."s)",true,true,ready)
        call(buttons.salvage_ok.o,"Enable",ready)
    end
    local function showSalvageNotice()
        if not visible or not draft or draft.gear~="underwear" or store.data.underwearSalvageSeen
            or salvageRemaining~=nil then return end
        picker:Close()
        salvageRemaining,salvageStarted,salvageSeconds=SALVAGE_WAIT,uiTime(),nil
        paintSalvageTimer()
        salvageOverlay:Show(true)
    end
    local function closeSalvageNotice()
        if salvageRemaining==nil then return end
        salvageRemaining,salvageStarted,salvageSeconds=nil,nil,nil
        salvageOverlay:Show(false)
    end
    local function updateSalvageNotice(elapsed)
        if salvageRemaining==0 then return end
        local now=uiTime()
        if now and salvageStarted and now>=salvageStarted then
            salvageRemaining=math.min(salvageRemaining,math.max(0,SALVAGE_WAIT-(now-salvageStarted)))
        elseif type(elapsed)=="number" and elapsed>0 then
            salvageRemaining=math.max(0,salvageRemaining-elapsed)
        end
        paintSalvageTimer()
    end
    local function statName(id)
        local row = draft and stats[draft.gear][id]
        return row and row.name or nil
    end
    local function gradeName(id)
        return grades[id] and grades[id].label or "Unknown grade"
    end
    local function setDirty()
        if not practice then dirty = true end
    end
    local function setArchetype(id)
        if draft.archetype==id then return end
        draft.archetype=id
        if draft.id then setDirty()end
    end
    local function targetCount(values)
        local count = 0
        for i=1,5 do if statName(values[i]) then count = count+1 end end
        return count
    end
    local function resetSession()
        draft,selected,priorTargets,previousResult = nil,nil,nil,nil
        planView.dismissedPool=nil
        path=nil
        stale,dirty,itemChanged = false,false,false
        practice,practiceFull = false,false
        checkingResult=false
        rollOrigin="manual"
        reviewReturn,saveReturn = "grade","plan"
    end
    local function validLink()
        if not selected then return true end
        if stale then return false end
        local ok, item = call(inventory,"Resolve",selected.key,selected.fingerprint)
        if ok and item then return true end
        stale = true
        say("The item changed. Read it again before continuing.")
        return false
    end
    local function clearLink()
        selected,stale,itemChanged = nil,false,false
        rollOrigin="manual"
    end
    local function openItem(item,archetype)
        local ok, fresh, err = call(inventory,"Resolve",item.key,item.fingerprint)
        if not ok or not fresh then
            say(type(err)=="string" and err or "Item changed. Refresh the list and select it again.")
            return false
        end
        if fresh.appearanceOnly then
            say("Choose an item with upgrade stats.")
            return false
        end
        if archetype then setArchetype(archetype)end
        -- An explicit reread replaces every value the game can verify. Keep
        -- hand-entered gaps only for the same unchanged item and grade.
        local unchanged=selected and not stale and selected.fingerprint==fresh.fingerprint and selected.key==fresh.key
        if not selected or selected.key~=fresh.key then planView.dismissedPool=nil end
        local grade=fresh.grade or (unchanged and draft.grade) or "unknown"
        local keepUnknown=unchanged and grade==draft.grade
        local rolls={}
        for i=1,5 do
            local id=fresh.stats and fresh.stats[i]
            if statName(id) then rolls[i]=id
            elseif keepUnknown then rolls[i]=draft.current[i] end
        end
        if not unchanged or grade~=draft.grade or not same(draft.current,rolls) then
            draft.grade,draft.current,draft.rollCheck=grade,rolls,nil
            rollOrigin="linked"
            setDirty()
        end
        selected,stale,itemChanged = fresh,false,false
        previousResult=nil
        picker:Close()
        path="owned"
        if page=="current" then currentEditor:Reset() end
        go(grades[draft.grade] and "current" or "grade")
        return true
    end
    local function chooseClass(onChoose)
        picker:Open({
            title="Choose item class",
            rows=function()
                local rows={}
                for i,role in ipairs(D.archetypes) do
                    rows[i]={id=role.id,label=role.label,active=draft.archetype==role.id}
                end
                return rows
            end,
            select=function(row)
                picker:Close()
                onChoose(row.id)
            end,
            status=function()return ""end,
        })
    end
    local function ownedPicker(archetype)
        if practice then return end
        local catalog, pickerStatus, partial = {}, "", false
        local function scan()
            local ok,result = call(inventory,"Scan")
            catalog = ok and result and result.items or {}
            partial = ok and result and result.partial
            pickerStatus = ok and result and "" or "Inventory could not be read."
        end
        scan()
        picker:Open({
            title="Choose "..(draft.gear=="costume" and "a costume" or "undergarments"),
            hint="Search bag and equipped items",
            rows=function(query)
                local rows={}
                for _,item in ipairs(catalog) do
                    if item.gear==draft.gear and hasText(item.name,query) then
                        rows[#rows+1]={id=item.key,label=item.name,
                            detail=(item.appearanceOnly and "Appearance only" or gradeName(item.grade)).."\n"..item.location,item=item}
                    end
                end
                return rows
            end,
            select=function(row)
                if not openItem(row.item,archetype) then pickerStatus=status;picker:Refresh() end
            end,
            status=function()
                if pickerStatus~="" then return pickerStatus end
                local count=0
                for _,item in ipairs(catalog)do if item.gear==draft.gear then count=count+1 end end
                if count==0 then return "No matching item found. Scan again or close this list to enter stats manually." end
                return partial and "Some slots could not be read. Check your item tooltip." or "Select an item to read its grade and rolls."
            end,
            secondary={label="Scan again",action=function()scan();picker:Refresh(true)end},
            close=function()say("")end,
        })
    end
    local function setCurrent(field,slot,value)
        if field=="grade" and draft.grade==value then go("current");return end
        if draft.rollCheck then
            -- Checklist matches are unordered. A changed grade or an explicit
            -- switch to slot entry must never silently assign them to slots.
            picker:Open({title="Replace recorded matches?",rows=function()
                return {{id="keep",label="Keep recorded matches"},
                    {id="replace",label="Enter exact rolls from the tooltip"}}
            end,status=function()return "This clears the checklist. Your five targets stay the same."end,
            select=function(row)
                picker:Close()
                if row.id=="replace" then
                    draft.rollCheck=nil
                    draft.current={}
                    if field=="grade" then draft.grade=value end
                    previousResult=nil
                    rollOrigin="manual"
                    setDirty();go("current")
                end
            end})
            return
        end
        previousResult=nil
        if field=="grade" then
            draft.grade=value
            practiceFull=false
        else
            draft.current[slot]=value
        end
        rollOrigin="manual"
        setDirty()
        picker:Close()
        say("")
        if field=="grade" then go("current") else refresh() end
    end
    local function setTargets(values)
        if same(draft.goals,values) then return end
        previousResult=nil
        priorTargets = draft.goals
        draft.goals = values
        setDirty()
        refresh()
    end
    local function copyTargets()
        if not validLink() then refresh();return end
        local values, counts = M.copyCurrentTargets(draft.gear,draft)
        if counts.copied==0 then say("Enter a current stat to copy.");return end
        setTargets(values)
        say("Copied "..counts.copied.." current "..(counts.copied==1 and "stat." or "stats."))
    end
    local function undoTargets()
        if not priorTargets then return end
        draft.goals,priorTargets=priorTargets,nil
        previousResult=nil
        setDirty();refresh();say("Previous targets restored.")
    end
    local function targetPicker(slot)
        local suggested=Suggestions[draft.gear][draft.archetype]
        picker:Open({
            title="Target stat "..slot,hint="Search target stats",
            rows=function(query)
                local taken,rows,others={},{{id="clear",label="Clear this target"}},{}
                local current=M.checkCurrent(draft.gear,draft)
                for i=1,5 do if draft.goals[i] and i~=slot then taken[draft.goals[i]]=true end end
                for _,row in ipairs(D.stats[draft.gear]) do
                    if not taken[row.id] and hasText(row.name,query) then
                        local have=not stale and current.have[row.id]
                        local group=suggested[row.id] and rows or others
                        group[#group+1]={id=row.id,label=row.name,detail=gradeName(row.unlock)..(have and "  |  Current" or ""),
                            active=draft.goals[slot]==row.id,suggested=suggested[row.id]}
                    end
                end
                for _,row in ipairs(others)do rows[#rows+1]=row end
                return rows
            end,
            select=function(row)
                local values=clone(draft.goals)
                values[slot]=row.id~="clear" and row.id or nil
                picker:Close();setTargets(values)
            end,
        })
    end
    local function resume(id)
        local entry=library:get(id)
        if not entry then say("That build is unavailable.");return end
        resetSession()
        draft=entry
        rollOrigin="saved"
        path="manual"
        picker:Close()
        if not grades[draft.grade] then go("grade")
        elseif targetCount(draft.goals)<5 then
            go(M.checkCurrent(draft.gear,draft).valid and "targets" or "current")
        else go("plan") end
    end
    local function openSaved()
        picker:Open({title="Saved builds",hint="Search builds by name, item type or role",
            rows=function(query)
                local rows,counts,seen={}, {}, {}
                local entries=library:list()
                for _,entry in ipairs(entries) do counts[entry.name]=(counts[entry.name] or 0)+1 end
                for _,entry in ipairs(entries) do
                    local detail = gearNames[entry.gear].."  |  "..roles[entry.archetype]
                    seen[entry.name]=(seen[entry.name] or 0)+1
                    local name=entry.name
                    if counts[name]>1 then name=name.." ("..seen[name]..")"end
                    if hasText(entry.name.." "..detail,query) then
                        rows[#rows+1]={id=entry.id,label=name,detail=detail.."\n"..gradeName(entry.grade)}
                    end
                end
                return rows
            end,
            select=function(row)
                resume(row.id)
            end,
            status=function()
                return library.status or (#library:list()==0 and "Save a new build and it will appear here."
                    or "Open a saved build to review the plan or update its item.")
            end,
        })
    end
    local function startPractice()
        resetSession()
        practice=true
        go("gear")
    end
    local function startGear(gear)
        local simulate=practice
        resetSession()
        practice=simulate
        if simulate then
            draft=Practice.new(gear)
            path="manual"
        else
            draft={name="",gear=gear,current={},goals={}}
        end
        go("source")
    end
    local function chooseRole(id)
        if not path then return end
        if path=="owned" then ownedPicker(id);return end
        setArchetype(id)
        clearLink()
        previousResult=nil
        reviewReturn="grade"
        go("grade")
    end
    local function leaveBuild(destination)
        if dirty and draft then
            picker:Open({title="Leave this build?",rows=function()
                local rows={{id="keep",label="Keep editing"},{id="discard",label="Discard unsaved changes"}}
                if grades[draft.grade] then
                    table.insert(rows,1,{id="save",label=draft.id and "Save changes" or "Save build"})
                end
                return rows
            end,select=function(row)
                picker:Close()
                if row.id=="discard" then resetSession();go(destination)
                elseif row.id=="save" then savePage(destination) end
            end,status=function()return "You have unsaved changes."end})
            return
        end
        resetSession()
        go(destination)
    end
    local saveDestination
    savePage=function(destination)
        if practice then return end
        saveReturn=page
        saveDestination=destination
        go("save_page")
        local name=draft.name
        if name=="" then
            name=limitName(selected and selected.name or roles[draft.archetype].." "..gearNames[draft.gear])
        end
        nameBox:SetText(name)
    end
    local function saveBuild(asCopy)
        if practice then return end
        local pending=clone(draft)
        pending.name=nameBox:GetText()
        if asCopy then pending.id=nil end
        local saved,err=library:save(pending)
        if not saved then say(err or library.status or "Could not save this build.");return end
        draft,dirty,priorTargets=saved,false,nil
        if saveDestination then resetSession();go(saveDestination) else go(saveReturn) end
        saveDestination=nil
        say(asCopy and "Build saved as a separate copy." or "Build saved.")
    end
    local function moveHandle(handle)
        call(handle,"EnableDrag",true)
        call(root,"EnableDrag",true)
        local moving=false
        handle:SetHandler("OnDragStart",function(a,b)
            if dead or moving or a=="RightButton" or b=="RightButton" or (picker and picker:IsOpen()) then return end
            if salvageRemaining~=nil then return end
            local started,result=call(root,"StartMoving")
            moving=started and result~=false
        end)
        local function stop()
            if dead or not moving then return end
            moving=false
            call(root,"StopMovingOrSizing")
            local ok,x,y=call(root,"GetOffset")
            if ok and type(x)=="number" and type(y)=="number" then
                store.data.window={x=x,y=y}
                store.save()
            end
        end
        handle:SetHandler("OnDragStop",stop)
        handle:SetHandler("OnDragEnd",stop)
    end

    local tabFor={source="item",grade="grade",current="current",targets="targets",plan="plan"}
    local tabs={
        {id="item",label="Item & class"},
        {id="grade",label="Grade"},
        {id="current",label="Current rolls"},
        {id="targets",label="Target stats"},
        {id="plan",label="Next step"},
    }
    local backTo={gear="start",source="start",grade="source",current="grade",targets="current",plan="targets"}
    local resultLabels={
        upgrade="I've upgraded",
        reroll="I've rerolled",
        review="Review target rolls",
        reread="Read item again",
        current="Review current stats",
        goals="Choose targets",
        grade="Choose grade",
        match="Check target rolls",
    }
    local function resultAction(result)
        if stale then return "reread" end
        if not grades[draft.grade] then return "grade" end
        if result.status=="goals_needed" then return "goals" end
        if result.status=="current_needed" and not practice and not result.checklistNeeded then return "match" end
        if result.status=="advance" or (result.status=="complete" and draft.grade~=FINAL_GRADE) then return "upgrade" end
        if result.status=="reroll" then return "reroll" end
        if result.checklistNeeded then return "review" end
        return "current"
    end
    local function rememberResult()
        previousResult={grade=draft.grade,current=clone(draft.current),rollCheck=draft.rollCheck,
            origin=rollOrigin,link=selected,wasStale=stale,full=practiceFull,dirty=dirty}
    end
    local function undoResult()
        local prev=previousResult
        if not prev then return end
        draft.grade,draft.current,draft.rollCheck=prev.grade,prev.current,prev.rollCheck
        rollOrigin,selected,stale,practiceFull=prev.origin,prev.link,prev.wasStale,prev.full
        previousResult=nil
        dirty=prev.dirty or draft.id~=nil
        go("plan")
        if not stale then say("Previous result restored.") end
    end
    local function recordResult(action)
        local upgrade=action=="upgrade"
        local originalGrade=grades[draft.grade]
        local resultGrade
        if not upgrade then resultGrade=originalGrade end
        local ticked=clone(M.checkCurrent(draft.gear,draft).have)
        local feedback
        local showRolls

        local function showGrades()
            picker:Open({
                title="New grade",
                rows=function()
                    local rows={}
                    for _,grade in ipairs(D.grades) do
                        if grade.order>originalGrade.order then
                            rows[#rows+1]={id=grade.id,label=grade.label,detail=grade.slots.." stat slots"}
                        end
                    end
                    return rows
                end,
                select=function(row)
                    resultGrade=grades[row.id]
                    for id in pairs(ticked) do
                        if grades[stats[draft.gear][id].unlock].order>resultGrade.order then ticked[id]=nil end
                    end
                    feedback=nil
                    showRolls()
                end,
                close=function()showRolls()end,
            })
        end
        local function applyResult()
            local matched={}
            for i=1,5 do
                local id=draft.goals[i]
                if ticked[id] then matched[#matched+1]=id end
            end
            local rollCheck,reason=M.recordResult(draft.gear,draft,resultGrade.id,matched)
            if not rollCheck then feedback=reason;return end
            rememberResult()
            clearLink()
            draft.grade,draft.current,draft.rollCheck=resultGrade.id,{},rollCheck
            rollOrigin="checklist"
            setDirty()
            picker:Close()
            go("plan")
        end
        showRolls=function()
            picker:Open({
                title=upgrade and "Record upgrade" or action=="reroll" and "Record reroll" or "Review target rolls",
                headerAction=upgrade and {
                    label=resultGrade and ("New grade | "..resultGrade.label) or "Choose new grade",
                    primary=not resultGrade,
                    action=showGrades,
                } or nil,
                rows=function()
                    local rows={}
                    if not resultGrade then return rows end
                    for i=1,5 do
                        local id=draft.goals[i]
                        local stat=stats[draft.gear][id]
                        local available=grades[stat.unlock].order<=resultGrade.order
                        rows[#rows+1]={id=id,label=stat.name,active=ticked[id]==true,available=available,
                            detail=available and "" or "Unlocks at "..gradeName(stat.unlock)}
                    end
                    return rows
                end,
                select=function(row)
                    if row.available then
                        ticked[row.id]=not ticked[row.id] or nil
                        feedback=nil
                    else
                        feedback="That stat unlocks at a later grade."
                    end
                end,
                status=function()
                    if feedback then return feedback end
                    if not resultGrade then return "Choose the grade on the item after synthesis." end
                    local n=0
                    for i=1,5 do if ticked[draft.goals[i]] then n=n+1 end end
                    return "Tick every target on the item now.   "..n.." / "..resultGrade.slots.." slots matched."
                end,
                applyLabel="Back to guide",
                apply=resultGrade and applyResult or nil,
            })
        end
        showRolls()
    end
    local function checkResult()
        local action=resultAction(M.analyse(draft.gear,draft))
        if action=="goals" then go("targets");return end
        if action=="reread" or action=="current" or action=="grade" then
            checkingResult=targetCount(draft.goals)==5
            reviewReturn="plan"
            go(grades[draft.grade] and "current" or "grade")
            if stale then ownedPicker() end
        else
            recordResult(action)
        end
    end
    local function tabAvailable(id)
        if id=="item" then return true end
        if not draft or not draft.archetype then return false end
        return id=="grade" or grades[draft.grade]~=nil
    end
    local function selectTab(id)
        if not tabFor[page] or tabFor[page]==id or not tabAvailable(id) then return end
        if id=="item" then go("source");return end
        if id=="plan" and targetCount(draft.goals)<5 then
            if page~="targets" then go("targets") end
            say("Choose five targets to see your next step.")
            return
        end
        if id=="current" then
            reviewReturn=page=="plan" and "plan" or "grade"
            checkingResult=page=="plan" and targetCount(draft.goals)==5
        end
        go(id)
    end
    local function practiceStep()
        if not practice then return end
        local result=M.analyse(draft.gear,draft)
        if result.status=="reroll" then
            local slot=result.rerollSlots[1]
            picker:Open({
                title="Simulate a reroll",
                rows=function()
                    local rows={}
                    for _,id in ipairs(result.eligibleMissing) do
                        rows[#rows+1]={id=id,label=statName(id),detail="Target roll",target=id}
                    end
                    rows[#rows+1]={id="miss",label="Missed the target",detail="Try an unwanted roll"}
                    return rows
                end,
                select=function(row)
                    rememberResult()
                    if Practice.reroll(draft,row.target) then
                        picker:Close()
                        refresh()
                        say("Simulated roll: "..statName(draft.current[slot]))
                    end
                end,
                status=function()return "Choose a result to see what the plan recommends next."end,
            })
        elseif result.status=="complete" and draft.grade==FINAL_GRADE then
            rememberResult()
            practiceFull=true
            say("");refresh()
        else
            rememberResult()
            if Practice.upgrade(draft) then
                practiceFull=false
                say("");refresh()
            end
        end
    end
    local function linkedXP()
        if practice and draft.grade==FINAL_GRADE then
            return {percent=practiceFull and 100 or 0,atCap=practiceFull}
        end
        if selected and not stale and selected.grade==draft.grade then return selected.xp end
    end
    local function synthesisText(xp)
        if not xp then return nil end
        if draft.grade==FINAL_GRADE and xp.atCap==true then return "Mythic 100%  |  Synthesis maxed" end
        if xp.current and xp.required and xp.required>0 then
            return "Synthesis XP   "..xp.current.." / "..xp.required
        end
        if xp.percent then return "Synthesis XP   "..xp.percent.."%" end
    end
    local function updateCurrent(checked)
        currentEditor:Refresh(draft,checked,{selected=selected,stale=stale,practice=practice,
            progress=synthesisText(linkedXP()),checking=checkingResult})
    end
    local function updateHome()
        local entries=library:list()
        local count=#entries
        for i=1,3 do
            local entry=entries[count-i+1]
            local id="recent_"..i
            recent[i]=entry and entry.id or nil
            showButton(id,entry~=nil)
            if entry then
                local subtitle=roles[entry.archetype].."  /  "..gradeName(entry.grade)
                caption(id.."_caption",entry.name,C.text)
                caption(id.."_detail",subtitle,C.muted)
            end
        end
        planView.empty:Show(count==0)
        caption("empty_note",library.status or "Save a build to return to it here.",library.status and C.warn or C.muted)
        paintButton("saved_builds","All saved builds  ("..count..")",false,false,count>0)
    end
    local function refreshPlanRows(checked,result,stop)
        local now,later={},{}
        if result.status=="reroll" and not stale then
            for _,id in ipairs(result.eligibleMissing)do now[id]=true end
        elseif stop and not stale then
            for _,id in ipairs(result.nextStopTargets)do later[id]=true end
        end
        local grade=grades[draft.grade]
        -- Sort a display copy only. The editor, result checklist and saved
        -- build still use the player's original target slots.
        local rows={}
        for i=1,5 do
            local id=draft.goals[i]
            local row=stats[draft.gear][id]
            local have=id and checked.have[id] and not stale
            local upcoming=now[id] or later[id]
            local unlock=row and grades[row.unlock]
            rows[i]={id=id,stat=row,have=have,upcoming=upcoming,slot=i,
                group=have and 1 or upcoming and 2 or 3,grade=unlock and unlock.order or math.huge}
        end
        table.sort(rows,function(a,b)
            if a.group~=b.group then return a.group<b.group end
            if a.grade~=b.grade then return a.grade<b.grade end
            return a.slot<b.slot
        end)
        for i,entry in ipairs(rows) do
            local id,row,have,upcoming=entry.id,entry.stat,entry.have,entry.upcoming
            local available=grade and entry.grade<=grade.order
            caption("plan_goal_"..i,row and row.name or "Choose a target",row and C.text or C.muted)
            local goalStatus=have and "Keep" or now[id] and "Roll now" or later[id] and "Roll at "..stop.label
                or available and "Available" or row and "Unlocks at "..gradeName(row.unlock) or ""
            tint(planRows[i],upcoming and C.active or have and C.jade or C.strip)
            caption("plan_goal_state_"..i,goalStatus,have and C.good or upcoming and C.gold or C.muted)
        end
    end
    local function paintNoticeGlow(strength)
        -- Keep the text and button steady. Only the amber rim changes brightness.
        for i,edge in ipairs(planView.glow) do
            edge:SetColor(C.warn[1],C.warn[2],C.warn[3],NOTICE_OPACITY[i]*strength)
        end
    end
    local function pulseNotice(elapsed)
        if type(elapsed)~="number" or elapsed<=0 then return end
        planView.age=(planView.age+elapsed)%GLOW_CYCLE_MS
        planView.sincePulse=planView.sincePulse+elapsed
        if planView.sincePulse<GLOW_FRAME_MS then return end
        planView.sincePulse=0
        paintNoticeGlow(.65+.35*math.cos(2*math.pi*planView.age/GLOW_CYCLE_MS))
    end
    local function showPoolNotice(pool)
        local show=pool~=nil and pool~=planView.dismissedPool
        if show and (not planView.compact or pool~=planView.activePool) then
            planView.age,planView.sincePulse=0,0
            paintNoticeGlow(1)
        end
        planView.activePool=pool
        if show then
            caption("pool_heading","More stats unlocked at "..gradeName(pool)..". You missed an earlier roll.",C.warn)
        end
        if show==planView.compact then return end
        planView.compact=show
        planView.notice:Show(show)
        local plan=panels.plan
        place(labels.target_title,plan,0,show and 238 or 175,260,show and 26 or 33)
        place(labels.plan_summary,plan,318,show and 238 or 176,290,show and 26 or 30)
        for i=1,5 do
            local y=show and 266+(i-1)*31 or 216+(i-1)*39
            local h=show and 28 or 36
            place(planRows[i],plan,0,y,608,h)
            place(labels["plan_goal_"..i],plan,14,y,317,h)
            place(labels["plan_goal_state_"..i],plan,342,y,256,h)
        end
    end
    local function updatePlan(checked,chosen,matched)
        local result=M.analyse(draft.gear,draft)
        showPoolNotice(not stale and result.missedPool or nil)
        local atCap=draft.grade==FINAL_GRADE
        local xp=linkedXP()
        local stop=result.nextStop
        local verdict,advice,icon="","",7
        local grade=gradeName(draft.grade)
        local ready=result.status=="complete" and atCap and xp and xp.atCap==true
        if stale then
            verdict,advice="Read your item again","The item moved or changed. Check its latest grade and rolls."
        elseif not grades[draft.grade] then
            verdict,advice="Choose the current grade","Use the grade shown on your item."
        elseif result.status=="goals_needed" then
            verdict,advice="Choose five target stats","Pick the stats you want to keep on the finished item."
        elseif result.status=="invalid" then
            verdict,advice="Check your current stats",result.errors[1] or result.message
        elseif result.checklistNeeded then
            verdict,advice="Review your target rolls","Your targets changed. Tick every target you have now."
        elseif result.status=="current_needed" then
            local slot=result.unknownSlots[1]
            verdict=#result.unknownSlots==1 and "Check slot "..slot.." first" or "Check the unread rolls first"
            advice=practice and "Fill in the unknown rolls before simulating the next step."
                or "Tick the targets on your item, or enter exact stats in Current rolls."
        elseif result.status=="reroll" then
            local slot=result.rerollSlots[1]
            local old=slot and statName(draft.current[slot])
            local source=old and "slot "..slot.." ("..old..")" or "a spare roll"
            local need=result.requiredWanted-matched
            icon=5
            verdict="Roll at "..grade
            local goal=#result.eligibleMissing==1 and statName(result.eligibleMissing[1])
                or need==1 and "one highlighted stat" or (need.." highlighted stats")
            advice="In Replace Effects, change "..source..". Aim for "..goal.."."..(matched>0 and " Keep your matches." or "")
        elseif result.status=="complete" then
            icon=ready and 6 or 4
            if not atCap then
                verdict,advice="Upgrade to Mythic 100%","Keep all five rolls. Stop when the Mythic synthesis bar is full."
            elseif ready then
                verdict,advice="Mythic 100% complete","All five stats match and the synthesis bar is full. You're done."
            elseif xp and xp.atCap==false then
                verdict,advice="Finish the Mythic synthesis bar","Keep all five rolls. Add synthesis XP until the bar reaches 100%."
            else
                verdict,advice="Check the Mythic synthesis bar","All five stats match. If the bar is below 100%, finish filling it in game."
            end
        elseif result.status=="advance" and stop then
            icon=4
            verdict="Upgrade to "..stop.label
            local count=stop.requiredWanted-matched
            local aim=#result.nextStopTargets==1 and statName(result.nextStopTargets[1])
                or count==#result.nextStopTargets and "all "..count.." highlighted stats"
                or count.." of the highlighted stats"
            advice="Add XP in Synthesis. Stop at "..stop.label.." and check for "..aim.."."
        else
            verdict,advice="Review this build",result.message
        end
        local color=(icon==4 or icon==6) and C.good or C.gold
        tint(planView.well,icon==5 and C.amber or (icon==4 or icon==6) and C.jade or C.well)
        tint(planView.rule,color)
        if planView.icon then planView.icon(icon)end
        caption("plan_kicker",icon==4 and "NEXT UPGRADE" or icon==5 and "STOP UPGRADING" or icon==6 and "FINISHED" or "NEXT STEP",color)
        caption("plan_verdict",verdict,C.text)
        caption("plan_advice",advice,C.text)
        local progress=xp and not xp.atCap and synthesisText(xp)
        local basis=stale and "Waiting for a new item read."
            or practice and "Practice only. Your equipment is unchanged."
            or draft.rollCheck and "Recorded matches. Slot positions unknown."
            or rollOrigin=="saved" and "Based on saved rolls. Recheck after a change."
            or rollOrigin=="linked" and "Linked item" or "Manual entry"
        local salvage=draft.gear=="underwear" and draft.grade=="arcane" and icon==5 and matched==0
        if salvage then
            basis="No matches at Arcane. Check prices before using Serendipity. Salvage only with a Brilliant Mornstone."
        end
        caption("plan_basis",basis..(progress and not salvage and "   /   "..progress or ""),salvage and C.warn or C.muted)
        local summary=stale and "Refresh needed" or result.status=="goals_needed" and ("Targets "..chosen.."/5 chosen")
            or ("Targets "..matched.."/5 matched")
        caption("plan_summary",grade.."  |  "..summary,C.muted)
        local checkpoint=""
        if not stale and (icon==4 or icon==5) and result.status~="complete" then
            local missing=result.requiredWanted-matched
            checkpoint=icon==4 and grade.." goals met" or (missing.." more "..(missing==1 and "match" or "matches").." needed")
            if result.requiredWanted==0 then checkpoint="First target at "..(stop and stop.label or "a later grade") end
        elseif ready then checkpoint="Synthesis maxed" end
        caption("plan_checkpoint",checkpoint,color)
        local practiceLabel
        if practice and not stale then
            if result.status=="advance" and stop then practiceLabel="Simulate upgrade to "..stop.label
            elseif result.status=="reroll" then practiceLabel="Simulate reroll"
            elseif result.status=="complete" then
                if not atCap then practiceLabel="Simulate upgrade to Mythic"
                elseif not practiceFull then practiceLabel="Fill Mythic XP bar" end
            end
        end
        local showRecord=not practiceLabel and (stale or result.status~="complete" or not atCap)
        showButton("check_result",showRecord)
        if showRecord then paintButton("check_result",resultLabels[resultAction(result)],true,true)end
        showButton("practice_action",practiceLabel~=nil)
        if practiceLabel then paintButton("practice_action",practiceLabel,true,true)end
        if ready and not practice then paintButton("save",draft.id and "Save changes" or "Save build",true,true) end
        refreshPlanRows(checked,result,stop)
    end
    local function paintNav()
        local active=tabFor[page]
        showButton("home",page~="start" and page~="save_page")
        showButton("undo_result",page=="plan" and previousResult~=nil)
        if page~="plan" then showButton("check_result",false);showButton("practice_action",false) end
        showButton("save",draft~=nil and draft.archetype~=nil and grades[draft.grade]~=nil and not practice and page~="save_page")
        rail:Show(active~=nil)
        if not active then return end
        local grade=grades[draft.grade]
        local checked=M.checkCurrent(draft.gear,draft)
        local have=0
        for _ in pairs(checked.have) do have=have+1 end
        local chosen=targetCount(draft.goals)
        local notes={
            item=roles[draft.archetype] or (path and "Choose a class" or "Choose how to start"),
            grade=grade and grade.label or "Choose a grade",
            current=stale and "Recheck item" or not grade and "Enter your stats"
                or draft.rollCheck and (have==1 and "1 match" or have.." matches")
                or have.." of "..grade.slots.." entered",
            targets=chosen.." of 5 chosen",
            plan=chosen==5 and "View advice" or "Pick five targets",
        }
        for i,tab in ipairs(tabs) do
            local id="tab_"..tab.id
            local selected=active==tab.id
            local available=tabAvailable(tab.id)
            paintButton(id,tab.label,selected,false,available)
            tint(buttons[id].text.style,selected and C.gold or available and C.text or C.muted)
            caption(id.."_detail",notes[tab.id],selected and C.text or C.muted)
            caption(id.."_index",tostring(i),selected and C.gold or available and C.good or C.muted)
            tabLines[id]:Show(selected)
        end
        paintButton("save",draft.id and (dirty and "Save changes" or "Save / rename") or "Save build",false)
    end
    local function paintSource()
        caption("source_title",practice and "Which class are you testing?" or "How do you want to start?",C.text)
        local shift=path and 0 or 92
        place(labels.source_title,panels.source,0,14+shift,608,51)
        for _,id in ipairs({"owned_item","start_scratch"}) do
            place(buttons[id].o,panels.source,id=="owned_item" and 0 or 312,80+shift,296,108)
            local chosen=id=="owned_item" and path=="owned" or id=="start_scratch" and path=="manual"
            showButton(id,not practice)
            paintButton(id,id=="owned_item" and "Use an owned item" or "Start from scratch",chosen)
        end
        showButton("change_class",draft.archetype~=nil and not practice)
        planView.roles:Show(path~=nil)
        place(planView.roles,panels.source,0,practice and 74 or 210,608,245)
        caption("role_title",practice and "Choose your PvP class" or "Which class is the item for?",C.text)
        caption("role_hint","This highlights useful options. You choose your own stats.",C.muted)
        for _,role in ipairs(D.archetypes) do
            paintButton("role_"..role.id,role.label,draft.archetype==role.id)
        end
    end
    refresh=function()
        for id,w in pairs(panels) do w:Show(id==page) end
        paintNav()
        local title=draft and (draft.name~="" and draft.name or gearNames[draft.gear]) or "What are you upgrading?"
        local role=draft and roles[draft.archetype]
        local context=role and role.."  /  "..(draft.name~="" and gearNames[draft.gear] or selected and "Owned item" or "Manual entry") or ""
        if practice then
            title=draft and ("Practice  /  "..gearNames[draft.gear]) or "Choose a practice item"
            context=role and (role.."  /  Simulation only") or "Nothing is saved or spent."
        elseif draft and dirty then context=context.."   /   Unsaved"
        elseif draft and draft.id then context=context.."   /   Saved"end
        caption("build_title",title,C.text)
        caption("context",context,C.muted)
        place(labels.build_title,root,260,context=="" and 20 or 9,554,39)
        showButton("back",backTo[page]~=nil or page=="save_page")
        showButton("next_step",page=="current" or page=="targets")
        labels.credit:Show(page=="start" and status=="")
        if page=="start" then updateHome()end
        if not draft then return end
        local count=targetCount(draft.goals)
        if page=="source" then
            paintSource()
        elseif page=="grade" then
            for _,entry in ipairs(D.grades)do
                paintButton("grade_"..entry.id,entry.label,draft.grade==entry.id)
            end
        elseif page=="current" then
            local checked=M.checkCurrent(draft.gear,draft)
            updateCurrent(checked)
            local ready=checkingResult or count==5
            paintButton("next_step",ready and "Back to guide" or "Choose targets",true,true)
        elseif page=="targets" then
            editor:Refresh(draft,M.checkCurrent(draft.gear,draft),stale,priorTargets~=nil)
            paintButton("next_step",count<5 and ("Choose "..(5-count).." more") or "Show my next step",true,true,count==5)
        elseif page=="plan" then
            local checked,matched=M.checkCurrent(draft.gear,draft),0
            for i=1,5 do if draft.goals[i] and checked.have[draft.goals[i]] and not stale then matched=matched+1 end end
            updatePlan(checked,count,matched)
        elseif page=="save_page" then
            paintButton("save_build",draft.id and "Save changes" or "Save build",true,true)
            showButton("save_copy",draft.id~=nil)
        end
    end
    go=function(nextPage)
        if page=="targets" then editor:Blur() end
        if page=="current" then currentEditor:Blur() end
        if nextPage=="current" and not grades[draft.grade] then nextPage="grade"end
        if nextPage=="current" and page~="current" then currentEditor:Reset() end
        if nextPage=="targets" and page~="targets" then editor:Reset() end
        if page=="save_page" and nextPage~="save_page" then call(nameBox,"ClearFocus")end
        if nextPage~="current" and nextPage~="grade" then checkingResult=false end
        page=nextPage
        say("")
        if selected then validLink() end
        refresh()
        showSalvageNotice()
    end
    function self:Show(on)
        if dead then return end
        visible=on==true
        if not visible then
            if picker then picker:Close()end
            if editor then editor:Blur()end
            if currentEditor then currentEditor:Blur()end
            closeSalvageNotice()
            call(nameBox,"ClearFocus")
        elseif selected then validLink()end
        root:Show(visible)
        if visible then
            refresh()
            showSalvageNotice()
        end
    end
    function self:Toggle() self:Show(not visible) end
    local events={"BAG_UPDATE","BAG_EXPANDED","UNIT_EQUIPMENT_CHANGED"}
    function self:Destroy()
        if dead then return end
        dead,visible=true,false
        if editor then editor:Destroy()end
        if currentEditor then currentEditor:Destroy()end
        if picker then picker:Destroy()end
        for _,event in ipairs(events) do call(root,"UnregisterEvent",event)end
        call(root,"ReleaseHandler","OnEvent")
        call(root,"ReleaseHandler","OnUpdate")
        call(synthesisListener,"ReleaseHandler","OnUpdate")
        for _,widget in ipairs(widgets) do releaseWidgetHandlers(widget)end
        call(root,"StopMovingOrSizing")
        call(synthesisListener,"Show",false)
        call(root,"Show",false);call(dock,"Show",false)
        if root then call(api.Interface,"Free",root)end
        if dock then call(api.Interface,"Free",dock)end
        if synthesisListener then call(api.Interface,"Free",synthesisListener)end
    end

    local function gearTile(id,parent,gear,x,y)
        local left=gear=="costume"
        local base=left and C.jade or C.wine
        local b=button(id,parent,"",x,y,294,253,function()startGear(gear)end)
        styleButton(id,4,182,286,42,23,base,false,true)
        emblem(b,left and 0 or 1,70,20,154)
        rect(b,121,227,52,2,C.gold)
        paintButton(id,gearNames[gear],false)
    end
    local function createStart()
        local start=panel("start")
        -- Home uses the left rail for saved items and reserves the right for
        -- the two choices a first-time player can make without setup.
        place(start,root,0,82,900,488)
        label("recent_title",start,"Saved builds",23,24,199,36,20,C.text)
        rect(start,23,70,187,1,C.trim)
        for i=1,3 do
            local slot=i
            local id="recent_"..i
            local b=button(id,start,"",17,86+(i-1)*89,200,80,function()
                if recent[slot] then resume(recent[slot]) end
            end)
            styleButton(id,12,10,177,29,15,C.railLift,true,false)
            label(id.."_detail",b,"",12,42,177,23,13,C.muted)
        end
        planView.empty=make("emptywidget","no_builds",start,23,105,187,212)
        emblem(planView.empty,2,46,0,94)
        labelBlock("empty_note",planView.empty,"",5,116,177,21,4,14,C.muted)
        for i=1,4 do labels[i==1 and "empty_note" or "empty_note_line_"..i].style:SetAlign(ALIGN.CENTER) end
        button("saved_builds",start,"All saved builds",20,364,194,38,function()
            if #library:list()>0 then openSaved() end
        end)
        gearTile("new_build",start,"costume",260,38)
        gearTile("new_underwear",start,"underwear",574,38)
        rect(start,260,330,608,1,C.trim)
        emblem(start,3,262,363,83)
        label("practice_heading",start,"Practice",360,364,287,36,20,C.gold)
        labelBlock("practice_detail",start,"Try your own rolls without spending materials.",360,407,289,21,2,14,C.muted)
        button("practice",start,"Start practice",687,385,181,43,startPractice)
        local gear=panel("gear")
        gearTile("gear_costume",gear,"costume",0,75)
        gearTile("gear_underwear",gear,"underwear",314,75)
    end
    local function createSource()
        local source=panel("source")
        label("source_title",source,"",0,14,608,51,26,C.text)
        local function option(id,x,icon,line,choice)
            local b=button(id,source,"",x,80,296,108,function()
                path=choice
                refresh()
            end)
            styleButton(id,85,15,206,32,18,C.well,false,false)
            emblem(b,icon,9,21,68)
            labelBlock(id.."_info",b,line,85,52,204,20,2,13,C.muted)
        end
        option("owned_item",0,2,"Read your bag or equipped gear.","owned")
        option("start_scratch",312,7,"Enter the grade and rolls yourself.","manual")
        local group=make("emptywidget","role_group",source,0,210,608,245)
        planView.roles=group
        label("role_title",group,"",0,5,608,40,23,C.text)
        label("role_hint",group,"",0,50,608,25,14,C.muted)
        for i,role in ipairs(D.archetypes)do
            local id=role.id
            button("role_"..id,group,role.label,(i-1)*123,97,115,56,function()chooseRole(id)end)
            styleButton("role_"..id,3,0,109,56,16,C.well,false,true)
        end
        button("change_class",source,"Change class only",0,414,202,38,function()
            chooseClass(function(id)setArchetype(id);go(grades[draft.grade] and "targets" or "grade") end)
        end)
        local grade=panel("grade")
        label("grade_heading",grade,"What grade is it now?",0,4,608,42,26,C.text)
        label("grade_tip",grade,"Match the grade on the tooltip. New items start at Grand.",0,53,608,26,14,C.muted)
        local hues={{.61,.82,.38},{.49,.78,.99},{.81,.62,.98},{1,.83,.46},{1,.61,.18},
            {1,.53,.53},{1,.37,.43},{.91,.51,.97},{1,.69,.25},{.95,.22,.21}}
        for i,entry in ipairs(D.grades)do
            local id=entry.id
            local x,y=(i-1)%2*313,100+math.floor((i-1)/2)*73
            local b=button("grade_"..id,grade,entry.label,x,y,295,60,function()
                reviewReturn="grade"
                setCurrent("grade",nil,id)
            end)
            styleButton("grade_"..id,25,0,157,60,18,C.well,true,false)
            rect(b,0,0,4,60,hues[i])
            label("grade_slots_"..id,b,entry.slots==1 and "1 stat" or (entry.slots.." stats"),203,0,84,60,14,C.muted)
        end
    end
    local function createEditors()
        local t={make=make,label=label,labelBlock=labelBlock,rect=rect,button=button,caption=caption,
            paintButton=paintButton,showButton=showButton,place=place,buttons=buttons,labels=labels,C=C,
            setTargets=setTargets,copyTargets=copyTargets,undo=undoTargets,swap=targetPicker,say=say,
            blocked=function()return page~="targets" or dead or not visible or salvageRemaining~=nil or (picker and picker:IsOpen()) end}
        local reason
        editor,reason=Targets.new(api,panel("targets"),t)
        if not editor then return false,reason end
        local ct=clone(t)
        ct.blocked=function()return page~="current" or dead or not visible or salvageRemaining~=nil or (picker and picker:IsOpen())end
        ct.set=function(slot,value)setCurrent("current",slot,value)end
        ct.link=function()ownedPicker()end
        ct.editMatches=function()
            if targetCount(draft.goals)==5 then recordResult("review") else go("targets")end
        end
        ct.exact=function()setCurrent("replace")end
        currentEditor,reason=Current.new(api,panel("current"),ct)
        if not currentEditor then return false,reason end
        return true
    end
    local function createPlan()
        local plan=panel("plan")
        planView.well=rect(plan,0,1,608,164,C.well)
        planView.rule=rect(plan,0,1,3,164,C.gold)
        planView.icon=emblem(plan,4,13,31,102)
        label("plan_kicker",plan,"",124,11,220,22,13,C.gold)
        label("plan_checkpoint",plan,"",358,11,241,22,13,C.good).style:SetAlign(ALIGN.CENTER)
        labelBlock("plan_verdict",plan,"",124,36,469,29,2,24,C.text)
        labelBlock("plan_advice",plan,"",124,95,469,21,3,15,C.text)
        label("target_title",plan,"Your five targets",0,175,260,33,20,C.text)
        label("plan_summary",plan,"",318,176,290,30,14,C.muted)
        for i=1,5 do
            local y=216+(i-1)*39
            planRows[i]=rect(plan,0,y,608,36,C.strip)
            label("plan_goal_"..i,plan,"",14,y,317,36,15,C.text)
            label("plan_goal_state_"..i,plan,"",342,y,256,36,14,C.muted)
        end
        labelBlock("plan_basis",plan,"",0,419,608,21,2,13,C.muted)
        local notice=make("emptywidget","pool_notice",plan,0,168,608,68)
        planView.notice=notice
        planView.glow={}
        for i,opacity in ipairs(NOTICE_OPACITY) do
            local inset=(i-1)*2
            planView.glow[i]=rect(notice,inset,inset,608-2*inset,68-2*inset,C.warn,opacity)
        end
        rect(notice,8,8,592,52,C.amber)
        label("pool_alert",notice,"!",11,12,30,44,27,C.warn).style:SetAlign(ALIGN.CENTER)
        label("pool_heading",notice,"",44,8,436,19,14,C.warn)
        labelBlock("pool_message",notice,
            "You can continue, but rerolling could cost significantly more than starting over.",
            44,27,436,16,2,13,C.text)
        button("pool_dismiss",notice,"OK, got it",490,16,102,36,function()
            planView.dismissedPool=planView.activePool
            showPoolNotice(planView.activePool)
        end)
        paintButton("pool_dismiss","OK, got it",true,true)
        notice:Show(false)
        button("check_result",root,"",638,580,230,41,checkResult)
        button("practice_action",root,"",638,580,230,41,practiceStep)
        button("undo_result",root,"Undo result",20,459,193,41,undoResult)
        local savePanel=panel("save_page")
        emblem(savePanel,2,250,16,108)
        label("name_label",savePanel,"Name this build",36,145,534,38,24,C.text)
        nameBox=make("x2editbox","build_name",savePanel,36,200,534,49)
        rect(nameBox,0,0,534,49,C.trim)
        rect(nameBox,1,1,532,47,C.strip)
        nameBox.style:SetFontSize(18)
        tint(nameBox.style,C.text)
        call(nameBox,"SetInset",10,0,10,0)
        call(nameBox,"SetMaxTextLength",44)
        call(nameBox,"ClearTextOnEnter",false)
        button("save_build",savePanel,"Save build",36,280,260,44,function()saveBuild(false)end)
        button("save_copy",savePanel,"Save as a copy",310,280,260,44,function()saveBuild(true)end)
    end

    local function createSalvageNotice()
        salvageOverlay=make("emptywidget","salvage_overlay",root,0,0,900,640)
        rect(salvageOverlay,0,0,900,640,C.strip,.72)
        call(salvageOverlay,"Clickable",true)
        call(salvageOverlay,"EnablePick",true)
        local dialog=make("emptywidget","salvage_dialog",salvageOverlay,192,164,516,312)
        frame(dialog,516,312,48)
        label("salvage_title",dialog,"Salvaging undergarments",22,12,472,29,21,C.gold)
        labelBlock("salvage_tip",dialog,
            "If you reach Arcane with no target stats, consider rolling a fresh pair. Check prices first and compare rebuilding after salvage with using a Serendipity Stone.",
            22,59,472,21,3,15,C.text)
        local created,art=call(dialog,"CreateImageDrawable",MORNSTONE_IMAGE,"artwork")
        local shown=false
        if created and art then
            local placed,cropped=pcall(function()
                if art:SetTexture(MORNSTONE_IMAGE)==false then return false end
                place(art,dialog,22,132,230,53)
                if art:SetCoords(0,0,230,53)==false then return false end
                return art:SetColor(1,1,1,1)~=false
            end)
            local ready=placed and cropped==true
            local ok,result=call(art,"SetVisible",ready)
            if not ok or result==false then ok,result=call(art,"Show",ready)end
            shown=ready and ok and result~=false
        end
        if not shown then
            label("salvage_stone",dialog,"Brilliant Mornstone",22,132,472,53,18,C.gold)
        end
        labelBlock("salvage_warning",dialog,
            "Use a Brilliant Mornstone to recover about half your Synthium Stones. A regular Evenstone destroys the item and returns no synthesis materials.",
            22,191,472,20,3,14,C.warn)
        button("salvage_ok",dialog,"OK (4s)",374,263,120,33,function()
            if salvageRemaining~=0 then return end
            store.data.underwearSalvageSeen=true
            closeSalvageNotice()
            if not store.save() then say("This notice may reappear after refreshing your addons.")end
        end,true)
        salvageOverlay:Show(false)
    end

    local function connectWindows()
        root:SetHandler("OnEvent",function(_,event,a,b)
            if dead or not selected or stale then return end
            if selected.source=="bag" then
                if event=="BAG_EXPANDED" or (event=="BAG_UPDATE" and (a==nil or a==-1 or a==1)
                    and (b==nil or b==-1 or b==selected.slot)) then itemChanged=true end
            elseif event=="UNIT_EQUIPMENT_CHANGED" and (a==nil or a==-1 or a==selected.slot) then
                itemChanged=true
            end
        end)
        root:SetHandler("OnUpdate",function(owner,elapsed)
            if dead or not visible then return end
            if salvageRemaining~=nil then
                updateSalvageNotice(type(owner)=="number" and owner or elapsed)
                return
            end
            picker:Update()
            if page=="plan" and planView.compact and not picker:IsOpen() then
                pulseNotice(type(owner)=="number" and owner or elapsed)
            end
            if page=="targets" then editor:Update() end
            if page=="current" then currentEditor:Update() end
            if not itemChanged then return end
            itemChanged=false
            validLink()
            refresh()
            if picker:IsOpen() then picker:Refresh()end
        end)
        for _,event in ipairs(events) do call(root,"RegisterEvent",event)end
    end
    local function createShell()
        root=api.Interface:CreateEmptyWindow("mcg_window","UIParent")
        root:SetExtent(900,640)
        local position=store.data.window
        if position then root:AddAnchor("TOPLEFT","UIParent",position.x,position.y)
        else root:AddAnchor("CENTER","UIParent",0,0)end
        rect(root,0,0,900,640,C.trim)
        rect(root,1,1,898,638,C.strip)
        rect(root,5,5,890,630,C.bg)
        rect(root,5,5,228,630,C.rail)
        rect(root,232,5,1,630,C.trim)
        rect(root,260,74,608,1,C.trim)
        rect(root,260,569,608,1,C.trim)
        emblem(root,0,15,12,63)
        label("brand",root,"Costume",88,12,136,30,22,C.text)
        label("brand_guide",root,"Guide",88,40,136,24,18,C.gold)
        label("build_title",root,"",260,9,554,39,26,C.text)
        label("context",root,"",260,47,554,21,14,C.muted)
        local header=make("emptywidget","window_drag",root,1,6,823,64)
        call(header,"Clickable",true);call(header,"EnablePick",true)
        moveHandle(header)
        button("close",root,"X",835,21,34,33,function()self:Show(false)end)
        rail=make("emptywidget","steps",root,16,99,204,355)
        for i,tab in ipairs(tabs)do
            local id="tab_"..tab.id
            local index=tab.id
            local b=button(id,rail,tab.label,0,(i-1)*71,204,66,function()selectTab(index)end)
            styleButton(id,47,8,150,24,16,C.rail,true,false)
            heading(id.."_index",b,tostring(i),5,0,38,66,20,C.gold)
            label(id.."_detail",b,"",47,34,150,21,13,C.muted)
            tabLines[id]=rect(b,0,0,3,66,C.gold)
        end
        button("save",root,"Save build",20,510,193,41,function()savePage()end)
        button("home",root,"All builds",20,580,193,41,function()leaveBuild("start")end)
        label("credit",root,"Based on Raffin's Costume and Undergarments Guide",260,582,608,37,13,C.muted)
        labelBlock("notice",root,"",367,576,255,16,3,12,C.muted)
        button("back",root,"Back",260,580,96,41,function()
            call(nameBox,"ClearFocus")
            if page=="gear" then leaveBuild("start")
            elseif page=="source" then leaveBuild(practice and "gear" or "start")
            elseif page=="current" then go(reviewReturn)
            elseif page=="save_page" then go(saveReturn)
            elseif backTo[page] then go(backTo[page])end
        end)
        button("next_step",root,"Continue",638,580,230,41,function()
            if page=="current" then
                if stale then ownedPicker();return end
                local check=M.checkCurrent(draft.gear,draft)
                if #check.errors>0 then say(check.errors[1]);return end
                go((checkingResult or targetCount(draft.goals)==5) and "plan" or "targets")
            elseif page=="targets" then
                if targetCount(draft.goals)<5 then say("Select five stats to see your upgrade plan.");return end
                go("plan")
            end
        end)
    end
    local ok,created,err=pcall(function()
        createShell()
        createStart()
        createSource()
        createPlan()
        local ready,reason=createEditors()
        if not ready then return false,reason end
        local pickerError
        picker,pickerError=Picker.new(api,root,{make=make,label=label,button=button,rect=rect,frame=frame,
            caption=caption,updateButton=paintButton,place=place,lines=lines,C=C,buttonInfo=buttons,labels=labels})
        if not picker then return false,pickerError or "Could not create the item and stat picker."end
        createSalvageNotice()

        local attached, dockShown, glow
        local glowAge, sinceGlow, sincePoll = 0, 0, SYNTHESIS_POLL_MS
        local glowOpacity = {.035,.07,.14,.32}
        local function createLauncher(native)
            -- A native child inherits the regrade window's focus and stacking order.
            dock=api.Interface:CreateWidget("emptywidget","mcg_launcher_window",native)
            dock:Show(false)
            dock:SetExtent(161,44)
            dock:AddAnchor("TOPRIGHT",native,-10,44)
            call(dock,"Clickable",false)
            if not store.data.synthesisLauncherSeen then
                glow={}
                for i,opacity in ipairs(glowOpacity) do
                    local inset=(i-1)*2
                    glow[i]=rect(dock,inset,inset,161-2*inset,44-2*inset,C.gold,opacity*.35)
                end
                glowAge,sinceGlow=0,0
            end
            local launch=button("launcher",dock,"Costume Guide",8,8,145,28,function()end)
            paintButton("launcher","Costume Guide",true,true)
            launch:SetHandler("OnClick",function(a,b)
                if dead or a=="RightButton" or b=="RightButton" or synthesisWindow()~=native then return end
                self:Show(true)
                call(root,"Raise")
                if not glow then return end
                for _,drawable in ipairs(glow) do drawable:Show(false)end
                glow=nil
                store.data.synthesisLauncherSeen=true
                store.save()
            end)
        end
        local function retireLauncher()
            local launch=buttons.launcher
            if launch then releaseWidgetHandlers(launch.o)end
            if dock then call(api.Interface,"Free",dock)end
            buttons.launcher,dock,dockShown,glow=nil,nil,false,nil
        end
        local function updateLauncher()
            local native=synthesisWindow()
            if not native then
                if dockShown then
                    call(dock,"Show",false)
                    dockShown=false
                end
                return
            end
            if native~=attached then
                retireLauncher()
                attached=native
                if not pcall(createLauncher,native) then
                    retireLauncher()
                    api.Log:Err("Costume Guide could not attach its button. Open it from Addon Settings.")
                end
            end
            if dock and not dockShown then
                local shown,result=call(dock,"Show",true)
                dockShown=shown and result~=false
            end
        end
        synthesisListener=api.Interface:CreateEmptyWindow("mcg_synthesis_listener","UIParent")
        synthesisListener:SetExtent(1,1)
        synthesisListener:AddAnchor("TOPLEFT","UIParent",0,0)
        call(synthesisListener,"EnablePick",false)
        call(synthesisListener,"Clickable",false)
        synthesisListener:SetHandler("OnUpdate",function(owner,elapsed)
            elapsed=type(owner)=="number" and owner or elapsed
            if dead or type(elapsed)~="number" or elapsed<=0 then return end
            sincePoll=sincePoll+elapsed
            if sincePoll>=SYNTHESIS_POLL_MS then
                sincePoll=0
                updateLauncher()
            end
            if not dockShown or not glow then return end
            glowAge=(glowAge+elapsed)%GLOW_CYCLE_MS
            sinceGlow=sinceGlow+elapsed
            if sinceGlow<GLOW_FRAME_MS then return end
            sinceGlow=0
            local strength=.35+.65*(1-math.cos(2*math.pi*glowAge/GLOW_CYCLE_MS))*.5
            for i,drawable in ipairs(glow) do
                drawable:SetColor(C.gold[1],C.gold[2],C.gold[3],glowOpacity[i]*strength)
            end
        end)
        synthesisListener:Show(true)
        connectWindows()
        refresh()
        root:Show(false)
        return true
    end)
    if not ok or not created then
        self:Destroy()
        return nil,tostring(ok and err or created)
    end
    return self
end
return U
