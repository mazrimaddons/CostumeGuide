-- The catalogue and the five chosen stats share one screen. Only the parent
-- mutates the draft, so a single click, a swap and a copy all use the same undo.
local D = require("mazrim_costume_guide/data")
local Suggestions = require("mazrim_costume_guide/suggestions")
local Scroll = require("mazrim_costume_guide/scroll")
local Targets = {}
-- In a 608 x 472 page the two lists share a baseline and a 22 px gutter.
local ROWS, PITCH, LIST_Y = 8, 43, 130
local LIST_HEIGHT = ROWS * PITCH - 4
local LEFT, RIGHT, PICK_W = 328, 350, 222
local TITLE_WIDTH = PICK_W - 32
local grades, stats = {}, {}
for _, grade in ipairs(D.grades) do grades[grade.id] = grade end
for gear, list in pairs(D.stats) do
    stats[gear] = {}
    for _, stat in ipairs(list) do stats[gear][stat.id] = stat end
end
local filters = {
    {id="all", title="All"},
    {id="unlocked", title="Unlocked"},
    {id="current", title="On item"},
}
local function call(o, key, ...)
    local ok, fn = pcall(function() return o and o[key] end)
    if ok and type(fn)=="function" then return pcall(fn, o, ...) end
end
local function matches(name, query)
    name = name:lower()
    for word in query:lower():gsub("defence","defense"):gsub("%f[%a]dmg%f[%A]","damage"):gmatch("%S+") do
        if not name:find(word,1,true) then return false end
    end
    return true
end

-- Split only when needed, at a word boundary. The item picker and this list
-- both use game font metrics, which vary slightly with the UI scale.
local function wrapPick(widget, name)
    local ok, width = call(widget.style, "GetTextWidth", name)
    if ok and type(width)=="number" and width>0 and width<=TITLE_WIDTH-4 then return name,"" end
    local split, distance
    for gap in name:gmatch("() ") do
        local d = math.abs(gap - #name/2)
        if not distance or d < distance then split,distance=gap,d end
    end
    if not split then return name,"" end
    return name:sub(1,split-1),name:sub(split+1)
end

function Targets.new(api, panel, t)
    local self, C = {}, t.C
    local draft, have, chosen, options, search, scroll
    local offset, filter, query = 0, "all", ""
    local dead, suppress = false, false
    local function blocked()
        return dead or not draft or t.blocked()
    end
    local function center(widget)
        call(widget.style,"SetAlign",ALIGN.CENTER)
        return widget
    end
    local function setQuery(value)
        query, suppress = value, true
        search:SetText(value)
        suppress = false
    end

    function self:Blur()
        if dead then return end
        call(search,"ClearFocus")
        if scroll then scroll:CancelDrag() end
    end
    function self:Reset()
        if dead then return end
        self:Blur()
        offset, filter = 0, "all"
        setQuery("")
    end
    function self:Update()
        if not blocked() then scroll:UpdateDrag() end
    end
    function self:Destroy()
        if dead then return end
        self:Blur()
        dead = true
        call(search,"ReleaseHandler","OnTextChanged")
        if scroll then scroll:Destroy() end
        draft = nil
    end

    local function paintRows()
        local maximum = math.max(0, #options - ROWS)
        offset = math.max(0, math.min(offset, maximum))
        scroll:Sync(offset, maximum, ROWS, LIST_HEIGHT)
        local count = #options
        t.caption("target_count",count>0 and
            ((offset+1).." - "..math.min(count,offset+ROWS).." of "..count) or "",C.muted)
        local empty = query~="" and "No matches. Try a shorter search."
            or filter=="current" and "No current stats to show."
            or "Choose a grade to see unlocked stats."
        t.caption("target_empty",count==0 and empty or "",C.muted)
        for i=1,ROWS do
            local row = options[offset+i]
            local id = "target_row_"..i
            t.showButton(id,row~=nil)
            if row then
                local stat = row.stat
                local slot = chosen[stat.id]
                local current = have[stat.id]
                local hint = row.suggested and "Good option" or ""
                if current then hint = hint~="" and (hint.."  |  On item") or "On item" end
                t.paintButton(id,stat.name,slot~=nil)
                t.caption("target_mark_"..i,slot and tostring(slot) or "+",slot and C.good or C.gold)
                t.caption("target_hint_"..i,hint,row.suggested and C.hint or C.good)
                t.caption("target_grade_"..i,grades[stat.unlock].label,C.muted)
            end
        end
    end
    local function filterRows()
        local grade = grades[draft.grade]
        local hints = Suggestions[draft.gear][draft.archetype] or {}
        local others = {}
        options = {}
        for _,stat in ipairs(D.stats[draft.gear]) do
            local available = grade and grades[stat.unlock].order<=grade.order
            if (filter=="all" or (filter=="unlocked" and available) or (filter=="current" and have[stat.id]))
                and matches(stat.name,query) then
                local suggested = hints[stat.id]==true
                local list = suggested and options or others
                list[#list+1] = {stat=stat,suggested=suggested}
            end
        end
        for _,row in ipairs(others) do options[#options+1]=row end
        t.labels.target_search_hint:Show(query=="")
        t.paintButton("target_search_clear","Clear",false,false,query~="")
        for _,f in ipairs(filters) do t.paintButton("target_filter_"..f.id,f.title,f.id==filter) end
        paintRows()
    end
    local function refilter()
        scroll:CancelDrag()
        offset = 0
        filterRows()
    end

    local function change(slot, id)
        local values = {}
        for i=1,5 do values[i]=draft.goals[i] end
        values[slot] = id
        t.say("")
        t.setTargets(values)
    end
    local function toggle(index)
        if blocked() then return end
        local row = options[offset+index]
        if not row then return end
        local id = row.stat.id
        if chosen[id] then return change(chosen[id],nil) end
        for i=1,5 do
            if not draft.goals[i] then return change(i,id) end
        end
        t.say("All five slots are full. Click a chosen stat to swap it.")
    end
    function self:Refresh(nextDraft, checked, stale, canUndo)
        if dead then return end
        draft = nextDraft
        have = not stale and checked.have or {}
        chosen = {}
        local count, matched, nextSlot = 0, 0, nil
        for i=1,5 do
            local id = draft.goals[i]
            local stat = stats[draft.gear][id]
            local current = stat and have[id]
            if stat and not chosen[id] then
                chosen[id],count = i,count+1
                if current then matched=matched+1 end
            end
            if not id and not nextSlot then nextSlot=i end
            local value = stat and stat.name or (id and "Check target" or (i==nextSlot and "Choose a target" or ""))
            local detail = current and "On item" or (stat and ("From "..grades[stat.unlock].label) or "")
            local b = t.buttons["goal_"..i]
            local top, bottom = value, ""
            if stat then top,bottom=wrapPick(b.text,value) end
            local twoLines = bottom~=""
            t.place(b.text,b.o,26,not stat and 0 or (twoLines and 4 or 11),TITLE_WIDTH,stat and 19 or 64)
            t.paintButton("goal_"..i,top,current==true)
            t.caption("goal_sub_"..i,bottom,C.text)
            t.caption("goal_number_"..i,tostring(i),current and C.good or (id and C.gold or C.muted))
            t.place(t.labels["goal_note_"..i],b.o,26,twoLines and 41 or 32,TITLE_WIDTH,18)
            t.caption("goal_note_"..i,detail,current and C.good or C.muted)
            t.showButton("goal_remove_"..i,id~=nil)
        end
        t.caption("targets_tally",count.." / 5 selected",count==5 and C.good or C.gold)
        t.caption("targets_matched",stale and "Read your item again" or
            (matched.." on your item"),matched>0 and C.good or C.muted)
        t.caption("targets_swap_hint",count==0 and "+ to add" or "Click to swap",C.muted)
        -- A partial read can still supply individual verified stats.
        local canCopy = false
        for _ in pairs(have) do canCopy=true;break end
        t.paintButton("copy_targets","Use current stats",false,false,canCopy)
        t.showButton("undo_targets",canUndo==true)
        filterRows()
    end

    t.label("targets_heading",panel,"Pick 5 final stats",0,0,214,42,23,C.text)
    center(t.label("target_count",panel,"",216,7,112,30,13,C.muted))
    t.rect(panel,339,6,1,464,C.trim)
    t.label("targets_selected_heading",panel,"Your picks",RIGHT,0,134,42,23,C.text)
    center(t.label("targets_tally",panel,"",486,7,122,30,14,C.gold))
    search = t.make("x2editbox","target_search",panel,0,51,258,33)
    t.rect(search,0,0,258,33,C.trim)
    t.rect(search,1,1,256,31,C.strip)
    call(search.style,"SetFontSize",14)
    call(search.style,"SetColor",C.text[1],C.text[2],C.text[3],1)
    call(search,"SetInset",10,0,10,0)
    call(search,"ClearTextOnEnter",false)
    call(search,"SetMaxTextLength",60)
    t.label("target_search_hint",search,"Search stats",10,0,238,33,13,C.muted)
    t.button("target_search_clear",panel,"Clear",264,51,64,33,function()
        if blocked() or query=="" then return end
        setQuery("")
        refilter()
        call(search,"SetFocus")
    end)
    search:SetHandler("OnTextChanged",function()
        if dead or suppress then return end
        local ok, value = call(search,"GetText")
        if not ok or type(value)~="string" or value==query then return end
        if blocked() then setQuery(query);return end
        query = value
        refilter()
    end)
    for i,f in ipairs(filters) do
        t.button("target_filter_"..f.id,panel,f.title,(i-1)*111,91,106,29,function()
            if blocked() then return end
            filter = f.id
            refilter()
        end)
    end
    local viewport = t.make("emptywidget","target_viewport",panel,0,LIST_Y,LEFT,LIST_HEIGHT)
    scroll = Scroll.new(api,viewport,t,function(value)
        if blocked() then return end
        offset = value
        paintRows()
    end,"target",LEFT-20)
    if not scroll then self:Destroy();return nil,"Could not create the target scrollbar." end
    scroll:BindWheel(viewport)
    center(t.label("target_empty",viewport,"",0,24,LEFT,30,14,C.muted))
    for i=1,ROWS do
        local id = "target_row_"..i
        local row = t.button(id,viewport,"",0,(i-1)*PITCH,LEFT-25,39,function() toggle(i) end)
        t.buttons[id].flat=true
        local title = t.buttons[id].text
        t.place(title,row,34,1,262,20)
        call(title.style,"SetAlign",ALIGN.LEFT)
        call(title.style,"SetFontSize",14)
        local mark = center(t.label("target_mark_"..i,row,"+",3,0,27,39,17,C.gold))
        local grade = t.label("target_grade_"..i,row,"",34,20,78,17,12,C.muted)
        local hint = t.label("target_hint_"..i,row,"",116,20,180,17,12,C.hint)
        for _,widget in ipairs({row,title,mark,hint,grade}) do scroll:BindWheel(widget) end
    end

    t.button("copy_targets",panel,"Use current stats",RIGHT,51,174,33,function()
        if not blocked() then t.copyTargets() end
    end)
    t.button("undo_targets",panel,"Undo",530,51,78,33,function()
        if not blocked() then t.undo() end
    end)
    t.label("targets_matched",panel,"",RIGHT,91,149,29,13,C.muted)
    center(t.label("targets_swap_hint",panel,"",501,91,107,29,13,C.muted))
    for i=1,5 do
        local y, key = LIST_Y+(i-1)*69,"goal_"..i
        local row = t.button(key,panel,"",RIGHT,y,PICK_W,64,function()
            if blocked() then return end
            self:Blur()
            t.swap(i)
        end)
        t.buttons[key].flat=true
        call(t.buttons[key].text.style,"SetAlign",ALIGN.LEFT)
        call(t.buttons[key].text.style,"SetFontSize",13)
        center(t.label("goal_number_"..i,row,tostring(i),2,0,23,64,16,C.gold))
        t.label("goal_sub_"..i,row,"",26,23,TITLE_WIDTH,18,13,C.text)
        t.label("goal_note_"..i,row,"",26,41,TITLE_WIDTH,18,12,C.muted)
        t.button("goal_remove_"..i,panel,"X",578,y+17,30,30,function()
            if not blocked() and draft.goals[i] then change(i,nil) end
        end)
    end
    return self
end
return Targets
