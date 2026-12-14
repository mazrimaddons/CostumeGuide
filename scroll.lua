-- Visible list scrollbar built only from the addon's own buttons/drawables.
-- Mouse positions are device pixels; native widget geometry uses UI units.
-- Dragging uses a relative delta, so moving the parent cannot change its origin.
local S={}
local function field(o,key)
    local ok,value=pcall(function()return o and o[key]end)
    return ok and value or nil
end
local function call(o,key,...)
    local fn=field(o,key)
    if type(fn)~="function"then return false end
    return pcall(fn,o,...)
end
local function finite(v)return type(v)=="number"and v==v and v>-math.huge and v<math.huge end
local function clamp(v,lo,hi)return math.max(lo,math.min(hi,v))end
local function integer(v,max)return clamp(finite(v)and math.floor(v+.5)or 0,0,max)end
local function left(a,b)
    return a~="RightButton"and b~="RightButton"and a~="MiddleButton"and b~="MiddleButton"
end
function S.new(api,viewport,t,onScroll,prefix,x)
    if not viewport or type(t)~="table"or type(onScroll)~="function"then return nil end
    for _,key in ipairs({"make","rect","place"})do if type(t[key])~="function"then return nil end end
    prefix,x=prefix or "pick",x or 583
    local C=t.C or{}
    local track,thumb,trackEdge,trackFill,thumbEdge,thumbFill
    local dead,shown,drag=false,false,nil
    local offset,maximum,visible,height,thumbHeight,thumbTop,travel=0,0,1,0,0,2,0
    local bound={}
    local self={}
    local function scale()
        local ok,value=call(field(api,"Interface"),"GetUIScale")
        return ok and finite(value)and value>0 and value or 1
    end
    local function mouse()
        local ok,x,y=call(field(api,"Input"),"GetMousePos")
        if not ok or not finite(x)or not finite(y)then return nil end
        return y/scale()
    end
    local function paint()
        shown=maximum>0 and height>4
        if not shown then
            thumbHeight,thumbTop,travel=0,2,0
            call(track,"Show",false);call(thumb,"Show",false)
            return
        end
        local inner=height-4
        thumbHeight=math.min(inner,math.max(24,inner*visible/(visible+maximum)))
        travel=math.max(0,inner-thumbHeight)
        thumbTop=2+(maximum>0 and travel*offset/maximum or 0)
        t.place(track,viewport,x,0,20,height)
        t.place(trackEdge,track,0,0,20,height)
        t.place(trackFill,track,1,1,18,math.max(0,height-2))
        t.place(thumb,track,2,thumbTop,16,thumbHeight)
        t.place(thumbEdge,thumb,0,0,16,thumbHeight)
        t.place(thumbFill,thumb,1,1,14,math.max(0,thumbHeight-2))
        call(track,"Show",true);call(thumb,"Show",true)
    end
    local function commit(value)
        if dead or (t.blocked and t.blocked()) then return false end
        local nextOffset=integer(value,maximum)
        if nextOffset==offset then return false end
        offset=nextOffset;paint()
        local ok=pcall(onScroll,offset)
        if not ok then drag=nil end
        return ok
    end
    function self:CancelDrag()drag=nil end
    function self:UpdateDrag()
        if dead or not drag then return false end
        if not shown or maximum<=0 or travel<=0 or scale()~=drag.scale then drag=nil;return false end
        local y=mouse()
        if y==nil then drag=nil;return false end
        local requested=drag.offset+(y-drag.mouseY)/drag.travel*drag.maximum
        commit(requested)
        return drag~=nil
    end
    local function start(a,b)
        if dead or drag or not shown or maximum<=0 or travel<=0 or not left(a,b)or (t.blocked and t.blocked())then return end
        local y=mouse()
        if y==nil then return end
        drag={mouseY=y,offset=offset,maximum=maximum,travel=travel,scale=scale()}
    end
    local function stop(a,b)
        if not left(a,b)then return end
        if drag then self:UpdateDrag()end
        drag=nil
    end
    function self:Sync(value,max,rows,trackHeight)
        if dead then return false end
        local newMaximum=finite(max)and math.max(0,math.floor(max))or 0
        local newVisible=finite(rows)and math.max(1,math.floor(rows))or 1
        local newHeight=finite(trackHeight)and math.max(0,trackHeight)or 0
        if maximum~=newMaximum or visible~=newVisible or height~=newHeight then drag=nil end
        offset,maximum,visible,height=integer(value,newMaximum),newMaximum,newVisible,newHeight
        paint()
        return true
    end
    function self:BindWheel(widget)
        if dead or not widget or bound[widget]then return false end
        bound[widget]={OnWheelUp=field(widget,"OnWheelUp"),OnWheelDown=field(widget,"OnWheelDown")}
        local attached=true
        for _,event in ipairs({"OnWheelUp","OnWheelDown"})do
            local delta=event=="OnWheelUp"and -1 or 1
            local ok=call(widget,"SetHandler",event,function()
                if dead or not shown then return end
                drag=nil;commit(offset+delta)
            end)
            attached=attached and ok
        end
        return attached
    end
    function self:Destroy()
        if dead then return end
        drag=nil;dead=true;shown=false
        for widget,events in pairs(bound)do
            for _,event in ipairs({"OnWheelUp","OnWheelDown"})do
                if type(events[event])=="function"then call(widget,"SetHandler",event,events[event])
                else call(widget,"ReleaseHandler",event)end
            end
        end
        for _,widget in ipairs({track,thumb})do
            for _,event in ipairs({"OnClick","OnMouseDown","OnMouseUp","OnDragStart","OnDragStop","OnDragEnd"})do
                call(widget,"ReleaseHandler",event)
            end
            call(widget,"EnableDrag",false);call(widget,"Show",false)
        end
    end
    local ok=pcall(function()
        track=t.make("button",prefix.."_scroll_track",viewport,x,0,20,1)
        thumb=t.make("button",prefix.."_scroll_thumb",track,2,2,16,24)
        trackEdge=t.rect(track,0,0,20,1,C.edge or{.46,.39,.28})
        trackFill=t.rect(track,1,1,18,1,C.well or{.09,.08,.07})
        thumbEdge=t.rect(thumb,0,0,16,24,C.text or{.96,.92,.83})
        thumbFill=t.rect(thumb,1,1,14,22,C.gold or C.warn or{.98,.73,.36})
        self.widget,self.thumb=track,thumb
        for _,widget in ipairs({track,thumb})do
            call(widget,"Enable",true);call(widget,"EnablePick",true);call(widget,"Clickable",true)
            self:BindWheel(widget)
        end
        call(thumb,"EnableDrag",true);call(thumb,"RegisterForDrag","LeftButton")
        thumb:SetHandler("OnMouseDown",start);thumb:SetHandler("OnDragStart",start)
        thumb:SetHandler("OnMouseUp",stop);thumb:SetHandler("OnDragStop",stop);thumb:SetHandler("OnDragEnd",stop)
        thumb:SetHandler("OnClick",function()end)
        track:SetHandler("OnClick",function(a,b)
            if dead or drag or not shown or not left(a,b)then return end
            local y=mouse();local located,_,top=call(track,"GetOffset")
            if y==nil or not located or not finite(top)then return end
            local localY=y-top
            if localY<thumbTop then commit(offset-visible)
            elseif localY>thumbTop+thumbHeight then commit(offset+visible)end
        end)
        self:Sync(0,0,1,0)
    end)
    if not ok then self:Destroy();return nil end
    return self
end
return S
