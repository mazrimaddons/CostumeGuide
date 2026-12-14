-- Exact rolls are kept in tooltip order. A checklist never supplies slot positions.
local D = require("mazrim_costume_guide/data")
local Scroll = require("mazrim_costume_guide/scroll")
local Current = {}
local ROWS, STEP = 9, 39
local HEIGHT = ROWS * STEP - 3
local grades, stats, unlock = {}, {}, {}
for _, grade in ipairs(D.grades) do
    grades[grade.id] = grade
    unlock[grade.slots] = unlock[grade.slots] or grade.label
end
for gear, list in pairs(D.stats) do
    stats[gear] = {}
    for _, stat in ipairs(list) do stats[gear][stat.id] = stat end
end

local function call(widget, method, ...)
    local ok, fn = pcall(function() return widget and widget[method] end)
    if ok and type(fn) == "function" then return pcall(fn, widget, ...) end
end
local function matches(name, query)
    name = name:lower()
    for word in query:lower():gsub("defence","defense"):gsub("%f[%a]dmg%f[%A]","damage"):gmatch("%S+") do
        if not name:find(word,1,true) then return false end
    end
    return true
end

function Current.new(api, panel, t)
    local self, C = {}, t.C
    local draft, checked, info, grade, active, search, scroll
    local offset, query, options = 0, "", {}
    local dead, suppress = false, false
    local editor = t.make("emptywidget","current_editor",panel,0,68,608,404)
    local checklist = t.make("emptywidget","current_matches",panel,0,68,608,404)
    local function blocked()
        return dead or not draft or t.blocked()
    end
    local function readOnly()
        return blocked() or draft.rollCheck or info.stale or not grade
    end
    local function center(widget)
        call(widget.style,"SetAlign",ALIGN.CENTER)
        return widget
    end
    local function setSearch(text)
        query, suppress = text, true
        search:SetText(text)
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
        active, offset = nil, 0
        setSearch("")
    end
    function self:Update()
        if not readOnly() then scroll:UpdateDrag() end
    end
    function self:Destroy()
        if dead then return end
        self:Blur()
        dead, draft = true, nil
        call(search,"ReleaseHandler","OnTextChanged")
        if scroll then scroll:Destroy() end
    end

    local function paintRows()
        local maximum = math.max(0,#options-ROWS)
        offset = math.min(maximum, math.max(0,offset))
        scroll:Sync(offset,maximum,ROWS,HEIGHT)
        t.caption("current_empty",#options>0 and "" or info.stale and "Read the item again."
            or not grade and "Choose the item's grade first." or "No matches. Try a shorter search.",C.muted)
        for i=1,ROWS do
            local stat, key = options[offset+i],"current_row_"..i
            t.showButton(key,stat~=nil)
            if stat then
                t.paintButton(key,stat.name,false,false,active~=nil)
                t.caption("current_add_"..i,active and "+" or "",C.gold)
            end
        end
    end
    local function filterRows()
        options = {}
        if grade and not info.stale then
            local taken = {}
            for i=1,5 do
                local id = draft.current[i]
                if id then taken[id]=true end
            end
            for _, stat in ipairs(D.stats[draft.gear]) do
                if grades[stat.unlock].order<=grade.order and not taken[stat.id] and matches(stat.name,query) then
                    options[#options+1] = stat
                end
            end
        end
        t.labels.current_search_hint:Show(query=="")
        t.paintButton("current_search_clear","Clear",false,false,query~="")
        paintRows()
    end
    local function selectStat(index)
        if readOnly() then return end
        local stat = options[offset+index]
        if not stat then return end
        if not active then
            t.say("Click a roll on the right to replace it.")
            return
        end
        local slot = active
        self:Blur()
        if query~="" then setSearch(""); offset=0 end
        active = nil
        t.say("")
        t.set(slot,stat.id)
    end
    local function edit(slot)
        if readOnly() or slot>grade.slots then return end
        self:Blur()
        active = slot
        t.say("")
        self:Refresh(draft,checked,info)
    end
    local function clear(slot)
        if readOnly() or not draft.current[slot] then return end
        self:Blur()
        active = slot<=grade.slots and slot or nil
        t.say("")
        t.set(slot,nil)
    end

    local function showMatches()
        self:Blur()
        active = nil
        local count = checked.recordedCount or 0
        local canEdit = true
        for i=1,5 do
            if not draft.goals[i] then canEdit=false end
            local stat = i<=count and stats[draft.gear][draft.rollCheck.matched[i]]
            t.caption("match_"..i,stat and stat.name or "",C.good)
        end
        t.caption("current_match_count",not checked.valid and "Check recorded matches"
            or count==0 and "No target stats matched" or count.." / 5 targets matched",C.gold)
        t.showButton("edit_matches",canEdit)
        t.caption("current_hint",canEdit and "You recorded matching stats only. Their slot order is unknown."
            or "Choose five targets to edit matches, or enter the exact rolls.",C.muted)
    end

    function self:Refresh(nextDraft, nextCheck, details)
        if dead then return end
        draft, checked, info = nextDraft, nextCheck, details
        grade = grades[draft.grade]
        local linked, recorded = info.selected, draft.rollCheck~=nil
        editor:Show(not recorded)
        checklist:Show(recorded)
        t.caption("current_heading",recorded and "Recorded matches" or linked and "Check your rolls"
            or info.practice and "Choose your practice rolls" or "Which stats are on it?",C.text)
        t.showButton("link_item",not info.practice)
        t.paintButton("link_item",info.stale and "Read item again" or linked and "Choose item again"
            or "Link owned item",info.stale,info.stale)
        if recorded then showMatches(); return end

        local slots = grade and grade.slots or 0
        if active and active>slots then active=nil end
        active = active or checked.unknownSlots[1]
        if info.stale then active=nil end
        local filled, seen = 0, {}
        for i=1,5 do
            local id = draft.current[i]
            local stat = stats[draft.gear][id]
            local open = i<=slots
            local invalid = id and (not open or not stat or seen[id] or grades[stat.unlock].order>grade.order)
            if stat and not invalid then filled=filled+1; seen[id]=true end
            local unread = linked and linked.stats and linked.stats[i]=="unknown_roll"
            local key = "current_"..i
            local value = stat and stat.name or id and "Check this stat" or not grade and "Choose grade first"
                or unread and "Unread roll" or "Choose stat"
            t.showButton(key,open or id~=nil or (i==1 and not grade))
            call(t.buttons[key].text.style,"SetFontSize",#value>26 and 12 or 13)
            t.paintButton(key,value,active==i,false,open and not info.stale)
            t.caption("current_number_"..i,tostring(i),invalid and C.danger or active==i and C.gold or stat and C.good or C.muted)
            t.showButton("current_clear_"..i,grade~=nil and id~=nil and not info.stale)
            t.caption("current_locked_"..i,grade and not open and not id and ("Slot "..i.." opens at "..unlock[i]) or "",C.muted)
        end
        t.caption("slots_heading",grade and (grade.label.." rolls") or "Your rolls",C.text)
        t.caption("slot_count",grade and (filled.." / "..slots.." entered") or "",checked.valid and C.good or C.gold)
        local replacing = active and draft.current[active]
        local hint = info.stale and "The linked item changed. Read it again before continuing."
            or not grade and "Choose the grade shown on your item."
            or replacing and ("Pick a replacement for roll "..active.." from the list on the left.")
            or info.practice and "Choose a stat for each open slot. You can change any roll later."
            or linked and checked.valid and "Check these rolls against the tooltip. Click a roll to correct it."
            or linked and "Fill unread rolls from the green Synthesis Effect lines on your item."
            or "Copy the green stats under Synthesis Effect, from top to bottom."
        t.caption("current_hint",hint,info.stale and C.warn or C.muted)
        local status = info.stale and "Waiting for an updated item."
            or not grade and "Choose your item's grade."
            or checked.errors[1] or replacing and ("Editing roll "..active..".")
            or checked.valid and "Current stats complete."
            or active and ("Choose roll "..active.." from the list.") or ""
        t.caption("current_status",status,(info.stale or #checked.errors>0) and C.warn or checked.valid and not replacing and C.good or C.gold)
        t.caption("item_identity",linked and linked.name or "",C.text)
        t.caption("item_origin",linked and (linked.location or "") or "",C.muted)
        t.caption("item_origin_line_2",not info.stale and info.progress or "",C.gold)
        t.caption("current_tip",not linked and checked.valid and "Click a roll to change it." or "",C.muted)
        filterRows()
    end

    t.label("current_heading",panel,"",0,0,438,35,23,C.text)
    t.label("current_hint",panel,"",0,36,608,23,14,C.muted)
    t.button("link_item",panel,"Link owned item",452,2,156,32,function()
        if not blocked() and not info.practice then self:Blur(); t.link() end
    end)
    t.rect(editor,303,4,1,387,C.trim)
    search = t.make("x2editbox","current_search",editor,0,0,226,34)
    t.rect(search,0,0,226,34,C.trim)
    t.rect(search,1,1,224,32,C.strip)
    call(search.style,"SetFontSize",14)
    call(search.style,"SetColor",C.text[1],C.text[2],C.text[3],1)
    call(search,"SetInset",10,0,10,0)
    call(search,"SetMaxTextLength",60)
    call(search,"ClearTextOnEnter",false)
    t.label("current_search_hint",search,"Search available stats",10,0,206,34,13,C.muted)
    t.button("current_search_clear",editor,"Clear",232,0,58,34,function()
        if readOnly() or query=="" then return end
        setSearch("")
        offset = 0
        filterRows()
        call(search,"SetFocus")
    end)
    search:SetHandler("OnTextChanged",function()
        if dead or suppress then return end
        local ok, text = call(search,"GetText")
        if not ok or type(text)~="string" or text==query then return end
        if readOnly() then setSearch(query); return end
        scroll:CancelDrag()
        query, offset = text, 0
        filterRows()
    end)
    local list = t.make("emptywidget","current_viewport",editor,0,43,290,HEIGHT)
    scroll = Scroll.new(api,list,t,function(value)
        if readOnly() then return end
        offset=value
        paintRows()
    end,"current",270)
    if not scroll then self:Destroy(); return nil,"Could not create the current stat scrollbar." end
    scroll:BindWheel(list)
    center(t.label("current_empty",list,"",0,20,264,32,13,C.muted))
    for i=1,ROWS do
        local key = "current_row_"..i
        local row = t.button(key,list,"",0,(i-1)*STEP,264,36,function() selectStat(i) end)
        local title = t.buttons[key].text
        call(title.style,"SetAlign",ALIGN.LEFT)
        t.place(title,row,11,0,221,36)
        local mark = center(t.label("current_add_"..i,row,"+",232,0,28,36,17,C.gold))
        scroll:BindWheel(row)
        scroll:BindWheel(title)
        scroll:BindWheel(mark)
    end
    t.label("slots_heading",editor,"Your rolls",318,0,155,34,19,C.text)
    center(t.label("slot_count",editor,"",476,0,132,34,14,C.gold))
    for i=1,5 do
        local y, key = 43+(i-1)*43,"current_"..i
        local field = t.button(key,editor,"",318,y,228,38,function() edit(i) end)
        local title = t.buttons[key].text
        call(title.style,"SetAlign",ALIGN.LEFT)
        t.place(title,field,24,0,200,38)
        center(t.label("current_number_"..i,field,tostring(i),2,0,20,38,15,C.gold))
        t.button("current_clear_"..i,editor,"Clear",552,y+3,56,32,function() clear(i) end)
        t.label("current_locked_"..i,editor,"",329,y,270,38,13,C.muted)
    end
    t.labelBlock("current_status",editor,"",318,260,290,18,2,13,C.gold)
    t.labelBlock("item_identity",editor,"",318,298,290,18,2,14,C.text)
    t.label("item_origin",editor,"",318,335,290,18,13,C.muted)
    t.label("item_origin_line_2",editor,"",318,353,290,18,13,C.gold)
    t.label("current_tip",editor,"",318,297,290,20,13,C.muted)
    t.rect(checklist,0,8,340,287,C.strip)
    t.rect(checklist,0,8,340,2,C.trim)
    t.label("current_match_count",checklist,"",17,20,305,34,18,C.gold)
    for i=1,5 do
        t.label("match_"..i,checklist,"",17,60+(i-1)*44,305,42,16,C.good)
    end
    t.button("edit_matches",checklist,"Edit matches",358,8,250,43,function()
        if not blocked() and draft.rollCheck then t.editMatches() end
    end)
    t.button("exact_slots",checklist,"Enter exact rolls",358,61,250,43,function()
        if not blocked() and draft.rollCheck then t.exact() end
    end)
    return self
end
return Current
