-- Searchable, virtualized choices. The caller owns every draft and game read.
local Scroll=require("mazrim_costume_guide/scroll")
local P={}
local WIDTH, PAD, PITCH, ROW_H = 712, 20, 46, 42
local INNER = WIDTH - PAD*2
local TRACK_X = INNER - 20
local ROW_W = TRACK_X - 8
local function call(o,key,...)
    local ok,fn=pcall(function()return o and o[key]end)
    if not ok or type(fn)~="function"then return false end
    return pcall(fn,o,...)
end
local function finite(v)return type(v)=="number"and v==v and v>-math.huge and v<math.huge end
local function short(v,max)
    if type(v)~="string"then return ""end
    -- Lua 5.1 has no UTF-8 substring helper. Retain complete encoded characters
    -- before the toolkit measures them; never cut a name in the middle of one.
    v=v:gsub("[%z\1-\9\11-\31\127]","")
    local chars={}
    for char in v:gmatch("[\1-\127\194-\244][\128-\191]*")do
        if #chars>=(max or 180)then break end
        chars[#chars+1]=char
    end
    return table.concat(chars)
end
function P.new(api,parent,t)
    if not parent or type(t)~="table"then return nil,"Picker tools unavailable."end
    for _,key in ipairs({"make","label","button","rect","frame","caption","updateButton","place","lines"})do
        if type(t[key])~="function"then return nil,"Picker tools unavailable."end
    end
    local C=t.C or{}
    local owned,overlay,panel,viewport,search,scroll={},nil,nil,nil,nil,nil
    local resizeFrame
    local config,opened,dead,suppress=false,false,false,false
    local query,offset,generation,visibleRows="",0,0,9
    local rows,localError={},nil
    local self={}
    local function own(w)owned[#owned+1]=w;return w end
    local function make(kind,id,p,x,y,w,h)return own(t.make(kind,"pick_"..id,p,x,y,w,h))end
    local function label(id,p,text,x,y,w,h,size,color)return own(t.label("pick_"..id,p,text,x,y,w,h,size,color))end
    local function button(id,p,text,x,y,w,h,fn)return own(t.button("pick_"..id,p,text,x,y,w,h,fn,true))end
    local function binfo(id)return t.buttonInfo["pick_"..id]end
    local function caption(id,text,color)t.caption("pick_"..id,text,color)end
    local function update(id,text,active,primary)t.updateButton("pick_"..id,text,active,primary)end
    local function live(owner,ticket)return not dead and opened and config==owner and generation==ticket end
    local function invoke(fn,...)
        if type(fn)~="function"then return true end
        local ok,result=pcall(fn,...)
        if not ok then localError="Could not apply that choice. Try again."end
        return ok,result
    end
    local function getText(fn,fallback)
        if type(fn)~="function"then return fallback end
        local ok,value=pcall(fn)
        return ok and type(value)=="string"and value or fallback
    end
    function self:IsOpen()return not dead and opened end
    function self:Update()
        if opened and not dead and scroll then scroll:UpdateDrag()end
    end
    function self:Close()
        generation=generation+1
        opened=false;config=false;localError=nil
        if scroll then scroll:CancelDrag()end
        call(search,"ClearFocus");call(overlay,"Show",false)
    end
    local function cancel()
        if not opened then return end
        local owner=config;self:Close()
        if type(owner.close)=="function"then pcall(owner.close)end
    end
    local function act(key)
        if dead or not opened then return end
        local owner,ticket=config,generation
        local fn=owner[key]
        if type(fn)=="table"then fn=fn.action end
        invoke(fn)
        if live(owner,ticket)then self:Refresh(false)end
    end
    -- Single-line names and descriptions sit in the middle of each row. Long
    -- item names can wrap independently from the grade and bag/equipment slot.
    local function renderRow(i,row,owner,ticket,width)
        local key="row_"..i
        local b=binfo(key)
        call(b.o,"Show",row~=nil)
        if not row then return end
        t.place(b.o,viewport,0,(i-1)*PITCH,width,ROW_H)
        t.place(b.border,b.o,0,0,width,ROW_H)
        t.place(b.fill,b.o,1,1,width-2,ROW_H-2)
        local checkable=owner.apply~=nil and type(row.active)=="boolean"
        local prefix=checkable and (row.active and "[x] " or "[ ] ") or ""
        local plain=not checkable and (not row.detail or row.detail=="") and not owner.hint
        local nameW=plain and width-28 or width-212
        local names=t.lines(b.text,prefix..short(row.label,512),nameW,2)
        local note=t.labels["pick_row_note_"..i]
        local details=t.lines(note,short(row.detail,512),172,2)
        local hint=row.suggested==true and not details[2]
        local sub=hint and "Good option" or details[2]
        t.place(b.text,b.o,14,names[2] and 2 or 0,nameW,names[2] and 19 or ROW_H)
        t.place(t.labels["pick_row_name_sub_"..i],b.o,14,21,nameW,19)
        t.place(note,b.o,width-186,sub and 2 or 0,172,sub and 19 or ROW_H)
        t.place(t.labels["pick_row_note_sub_"..i],b.o,width-186,21,172,19)
        local align=plain and ALIGN.CENTER or ALIGN.LEFT
        call(b.text.style,"SetAlign",align)
        call(t.labels["pick_row_name_sub_"..i].style,"SetAlign",align)
        local save=plain and row.id=="save"
        update(key,names[1] or "",row.active==true or save,save)
        local color=row.available==false and C.muted or row.id=="discard" and C.danger
        if color then call(b.text.style,"SetColor",color[1],color[2],color[3],1) end
        caption("row_name_sub_"..i,names[2] or "",color or C.text)
        caption("row_note_"..i,details[1] or "",row.active and C.gold or C.muted)
        caption("row_note_sub_"..i,sub or "",hint and C.hint or C.muted)
        b.o:SetHandler("OnClick",function(a,b)
            if not live(owner,ticket)or a=="RightButton"or b=="RightButton"then return end
            localError=nil;invoke(owner.select,row)
            if live(owner,ticket)then self:Refresh(false)end
        end)
    end
    local function layoutFooter(owner,listBottom)
        local canApply=type(owner.apply)=="function"
        local canClear=type(owner.clear)=="function"
        local canRefresh=type(owner.secondary)=="table" and type(owner.secondary.action)=="function"
        local actionCount=(canApply and 1 or 0)+(canClear and 1 or 0)+(canRefresh and 1 or 0)
        local noMatch=#rows==0 and query~=""
        local fallback=""
        if noMatch then fallback="No matches. Try a shorter search."
        elseif #rows==0 and not owner.headerAction then fallback="No choices available."
        elseif owner.hint and #rows==1 then fallback="1 option"
        elseif owner.hint or #rows>visibleRows then
            fallback=(offset+1).."-"..math.min(#rows,offset+visibleRows).." of "..#rows.." options"
        end
        local message=localError or (noMatch and fallback or getText(owner.status,fallback))
        local statusWidth=INNER-actionCount*192
        local status=t.lines(t.labels.pick_status,short(message,512),statusWidth,2)
        local y=listBottom+12
        local h=actionCount>0 and 38 or 19*#status
        local labelY=y+math.floor((h-19*#status)/2)
        t.place(t.labels.pick_status,panel,PAD,labelY,statusWidth,19)
        t.place(t.labels.pick_status_sub,panel,PAD,labelY+19,statusWidth,19)
        call(t.labels.pick_status,"Show",#status>0)
        call(t.labels.pick_status_sub,"Show",#status>1)
        caption("status",status[1] or "",localError and C.warn or C.muted)
        caption("status_sub",status[2] or "",localError and C.warn or C.muted)
        local right=WIDTH-PAD
        local function action(id,show,title,primary)
            local b=binfo(id)
            call(b.o,"Show",show)
            if not show then return end
            t.place(b.o,panel,right-180,y,180,38)
            update(id,short(title,24),primary,primary)
            right=right-192
        end
        action("apply",canApply,owner.applyLabel or "Use selection",true)
        action("secondary",canRefresh,canRefresh and owner.secondary.label or "Refresh",false)
        action("clear",canClear,owner.clearLabel or "Clear selection",false)
        return (h>0 and y+h or listBottom)+PAD
    end
    function self:Refresh(resetOffset)
        if dead or not opened then return false end
        if resetOffset then
            offset=0
            if scroll then scroll:CancelDrag()end
        end
        generation=generation+1
        local owner,ticket=config,generation
        rows={}
        local ok,result=pcall(owner.rows,query)
        if ok and type(result)=="table"then
            for i=1,math.min(#result,1024)do
                local row=result[i]
                if type(row)=="table"and row.id~=nil and type(row.label)=="string"then rows[#rows+1]=row end
            end
        else localError="Could not read the choices. Try again."end
        if not live(owner,ticket)then return false end
        local headerAction=owner.headerAction
        local searchable=owner.hint~=nil
        local listY=headerAction and 108 or searchable and 104 or 58
        visibleRows=searchable and 9 or 10
        call(search,"Show",searchable)
        call(t.labels.pick_search_hint,"Show",searchable and query=="")
        call(binfo("search_clear").o,"Show",searchable)
        if searchable then t.updateButton("pick_search_clear","Clear",false,false,query~="") end
        caption("search_hint",short(owner.hint,80),C.muted)
        caption("title",short(getText(owner.titleText,owner.title or "Choose an option"),84),C.text)
        call(binfo("header_action").o,"Show",headerAction~=nil)
        if headerAction then
            update("header_action",headerAction.label,headerAction.primary,headerAction.primary)
        end
        local maximum=math.max(0,#rows-visibleRows)
        offset=math.max(0,math.min(maximum,math.floor(offset)))
        local count=math.min(visibleRows,#rows)
        local height=math.max(1,count*PITCH-(PITCH-ROW_H))
        t.place(viewport,panel,PAD,listY,INNER,height)
        call(viewport,"Show",count>0)
        for i=1,10 do
            renderRow(i,i<=count and rows[offset+i] or nil,owner,ticket,maximum>0 and ROW_W or INNER)
        end
        scroll:Sync(offset,maximum,visibleRows,height)
        local bottom=count>0 and listY+height or listY-12
        local h=layoutFooter(owner,bottom)
        t.place(panel,overlay,math.floor((900-WIDTH)/2),math.floor((640-h)/2),WIDTH,h)
        if resizeFrame then resizeFrame(h)end
        return true
    end
    function self:Open(nextConfig)
        if dead or type(nextConfig)~="table"or type(nextConfig.rows)~="function"then return false end
        self:Close()
        config=nextConfig;opened=true;query="";offset=0;localError=nil
        suppress=true;call(search,"SetText","");suppress=false
        if not self:Refresh(true)or not opened then return false end
        call(overlay,"Show",true)
        call(overlay,"Raise")
        if nextConfig.autofocus==true and nextConfig.hint~=nil then call(search,"SetFocus")end
        return true
    end
    function self:Destroy()
        if dead then return end
        self:Close();dead=true
        if scroll then scroll:Destroy();scroll=nil end
        for _,w in ipairs(owned)do
            for _,event in ipairs({"OnClick","OnTextChanged","OnWheelUp","OnWheelDown"})do call(w,"ReleaseHandler",event)end
        end
        call(overlay,"Show",false)
    end
    local ok,reason=pcall(function()
        overlay=make("emptywidget","overlay",parent,0,0,900,640)
        t.rect(overlay,0,0,900,640,C.strip,.78)
        call(overlay,"Clickable",true)
        call(overlay,"EnablePick",true)
        panel=make("emptywidget","panel",overlay,94,70,WIDTH,500)
        local textured
        textured,resizeFrame=t.frame(panel,WIDTH,500,44)
        label("title",panel,"",PAD,8,WIDTH-86,32,20,C.text)
        button("close",panel,"X",WIDTH-48,9,30,29,cancel)
        button("header_action",panel,"",PAD,58,INNER,34,function()act("headerAction")end)
        call(binfo("header_action").text.style,"SetFontSize",15)
        search=make("x2editbox","search",panel,PAD,58,INNER-84,34)
        t.rect(search,0,0,INNER-84,34,C.trim)
        t.rect(search,1,1,INNER-86,32,C.strip)
        call(search.style,"SetFontSize",15)
        local textColor=C.text or{1,1,1};call(search.style,"SetColor",textColor[1],textColor[2],textColor[3],1)
        call(search,"ClearTextOnEnter",false);call(search,"SetMaxTextLength",60);call(search,"SetInset",10,0,10,0)
        label("search_hint",search,"",10,0,INNER-104,34,14,C.muted)
        button("search_clear",panel,"Clear",WIDTH-PAD-76,58,76,34,function()
            if not opened then return end
            query="";localError=nil;suppress=true;call(search,"SetText","");suppress=false;self:Refresh(true)
            call(search,"SetFocus")
        end)
        search:SetHandler("OnTextChanged",function()
            if dead or not opened or suppress then return end
            local got,value=call(search,"GetText")
            if got and type(value)=="string"and value~=query then query=short(value,60);localError=nil;self:Refresh(true)end
        end)
        viewport=make("emptywidget","viewport",panel,PAD,104,INNER,410)
        scroll=Scroll.new(api,viewport,t,function(value)
            if dead or not opened then return end
            offset=finite(value)and value or 0;self:Refresh(false)
        end,"pick",TRACK_X)
        if not scroll then return false end
        local function wheel(widget)scroll:BindWheel(widget)end
        wheel(viewport)
        for i=1,10 do
            button("row_"..i,viewport,"",0,(i-1)*PITCH,ROW_W,ROW_H,function()end)
            local b=binfo("row_"..i)
            call(b.text.style,"SetAlign",ALIGN.LEFT);call(b.text.style,"SetFontSize",15)
            label("row_name_sub_"..i,b.o,"",14,21,ROW_W-212,19,15,C.text)
            label("row_note_"..i,b.o,"",ROW_W-186,2,172,19,13,C.muted)
            label("row_note_sub_"..i,b.o,"",ROW_W-186,21,172,19,13,C.muted)
            wheel(b.o);wheel(b.text);wheel(t.labels["pick_row_name_sub_"..i])
            wheel(t.labels["pick_row_note_"..i]);wheel(t.labels["pick_row_note_sub_"..i])
        end
        label("status",panel,"",PAD,526,INNER,19,13,C.muted)
        label("status_sub",panel,"",PAD,545,INNER,19,13,C.muted)
        for _,action in ipairs({"clear","secondary","apply"})do
            local key=action
            button(key,panel,"",PAD,526,180,38,function()act(key)end)
            call(binfo(key).text.style,"SetFontSize",15)
        end
        overlay:Show(false)
        return true
    end)
    if ok and not reason then self:Destroy();return nil,"Could not create the list scrollbar."end
    if not ok then self:Destroy();return nil,tostring(reason)end
    return self
end
return P
