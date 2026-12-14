-- Named build snapshots are separate from the legacy per-archetype settings.
-- An open library never writes; migration is committed with the first save.
local D=require("mazrim_costume_guide/data")
local M=require("mazrim_costume_guide/model")
local Library={schema=1,limit=50}
local paths={"mazrim_costume_guide/.data/builds_a.lua","mazrim_costume_guide/.data/builds_b.lua"}
local LIMIT=1000000000
local roles,gears={},{}
for _,row in ipairs(D.archetypes)do roles[row.id]=row.label end
for _,row in ipairs(D.gear)do gears[row.id]=row.label end
local function integer(n)return type(n)=="number"and n>=1 and n<LIMIT and n%1==0 end
local function copy(v)
    if type(v)~="table"then return v end
    local result={};for k,x in pairs(v)do result[k]=copy(x)end;return result
end
local function same(a,b,depth,budget)
    budget.n=budget.n+1
    if budget.n>8192 or depth>12 or type(a)~=type(b)then return false end
    if type(a)~="table"then return a==b end
    for k,v in pairs(a)do if not same(v,b[k],depth+1,budget)then return false end end
    local count=0
    for k in pairs(b)do count=count+1;if count>256 or a[k]==nil then return false end end
    return true
end
local function name(value)
    if type(value)~="string"or #value>176 or value:find("[%z\1-\31\127]")then return nil end
    value=value:match("^%s*(.-)%s*$")
    if value==""then return nil end
    -- Count valid UTF-8 characters instead of imposing a 44-byte ASCII limit.
    local offset,count=1,0
    while offset<=#value do
        local first=value:byte(offset)
        local size=first<128 and 1 or first>=194 and first<=223 and 2 or
            first>=224 and first<=239 and 3 or first>=240 and first<=244 and 4 or nil
        if not size or offset+size-1>#value then return nil end
        for i=1,size-1 do
            local byte=value:byte(offset+i)
            if byte<128 or byte>191 then return nil end
        end
        local second=value:byte(offset+1)
        if size==3 and(first==224 and second<160 or first==237 and second>159)or
            size==4 and(first==240 and second<144 or first==244 and second>143)then return nil end
        count=count+1;if count>44 then return nil end
        offset=offset+size
    end
    return value
end
local function validId(value)
    if type(value)~="string"or #value>64 then return false end
    local counter=value:match("^build_(%d+)$")
    if counter then
        local n=tonumber(counter)
        return integer(n)and value=="build_"..n,n
    end
    for gear in pairs(gears)do
        for role in pairs(roles)do if value=="legacy_"..gear.."_"..role then return true end end
    end
    return false
end
local function normalize(raw,id)
    if type(raw)~="table"then return nil,"Choose a build to save."end
    local title=name(raw.name)
    if not title then return nil,"Use a build name with 1 to 44 characters and no control characters."end
    if not gears[raw.gear]or not roles[raw.archetype]then return nil,"Choose a costume type and PvP archetype."end
    local grade=raw.grade
    if grade~=nil and(type(grade)~="string"or #grade>100 or grade:find("[%z\1-\31\127]")or
        grade:match("^%s*$"))then grade="invalid_saved_grade"end
    local state=M.clean({gear=raw.gear,archetype=raw.archetype,
        plans={[raw.gear]={[raw.archetype]={grade=grade,current=raw.current,goals=raw.goals}}}})
    local plan=M.plan(state)
    return {id=id,name=title,gear=state.gear,archetype=state.archetype,
        grade=plan.grade,current=plan.current,goals=plan.goals,
        rollCheck=raw.rollCheck~=nil and M.cleanRollCheck(state.gear,plan.grade,raw.rollCheck) or nil}
end
local function file(api,method,...)
    local args={...}
    return pcall(function()return api.File[method](api.File,unpack(args))end)
end
local function record(raw)
    if type(raw)~="table"or raw.schema~=Library.schema or not integer(raw.revision)or
        not integer(raw.nextId)or type(raw.entries)~="table"then return nil end
    local count,max=0,0
    for key in pairs(raw.entries)do
        count=count+1
        if count>Library.limit or not integer(key)or key>Library.limit then return nil end
        max=math.max(max,key)
    end
    if count~=max then return nil end
    local entries,seen={},{}
    for i=1,count do
        local entry=raw.entries[i]
        local valid,counter=validId(type(entry)=="table"and entry.id)
        if not valid or seen[entry.id]or counter and counter>=raw.nextId then return nil end
        local cleaned=normalize(entry,entry.id)
        if not cleaned then return nil end
        entries[i],seen[entry.id]=cleaned,true
    end
    return {schema=Library.schema,revision=raw.revision,nextId=raw.nextId,entries=entries}
end
local function read(api)
    local best,bank,blocked,seen=nil,nil,nil,false
    for index,path in ipairs(paths)do
        local ok,value=file(api,"Read",path)
        if not ok or value==false then blocked="Saved builds could not be read. Original files kept."
        elseif type(value)=="table"and type(value.schema)=="number"and value.schema>Library.schema then
            blocked="These saved builds need a newer addon version."
        elseif value~=nil then
            seen=true
            local checked=record(value)
            if checked and(not best or checked.revision>best.revision)then best,bank=checked,index end
            if checked and best and checked.revision==best.revision and
                not same(checked,best,0,{n=0})then blocked="Saved build snapshots conflict. Original files kept."end
        end
    end
    if not best and seen and not blocked then blocked="Saved builds could not be read. Original files kept."end
    return best,bank,blocked
end
local function migrate(legacy)
    local state=M.clean(legacy)
    local entries={}
    for _,gear in ipairs(D.gear)do
        for _,role in ipairs(D.archetypes)do
            local plan=M.plan(state,gear.id,role.id)
            if M.hasEntries(plan.current) or M.hasEntries(plan.goals) or plan.grade~="grand"then
                entries[#entries+1]=normalize({name=role.label.." PvP "..gear.label,gear=gear.id,
                    archetype=role.id,grade=plan.grade,current=plan.current,goals=plan.goals},
                    "legacy_"..gear.id.."_"..role.id)
            end
        end
    end
    return entries
end
function Library.open(api,legacyState)
    local best,_,blocked=read(api)
    local entries=best and best.entries or(not blocked and migrate(legacyState)or{})
    local revision,nextId=best and best.revision or 0,best and best.nextId or 1
    local unconfirmed
    local self={status=blocked,migrationCount=not best and #entries or 0}
    function self:list()return copy(entries)end
    function self:get(id)
        for _,entry in ipairs(entries)do if entry.id==id then return copy(entry)end end
    end
    function self:save(draft)
        if blocked then self.status=blocked;return nil,blocked end
        local latest,bank,reason=read(api)
        if reason then self.status=reason;return nil,reason end
        if(latest and latest.revision or 0)~=revision then
            -- A write may succeed before its immediate verification read does.
            -- On retry, acknowledge exactly that payload without creating a
            -- second same-name build or silently adopting an unrelated edit.
            if unconfirmed and latest and same(latest,unconfirmed.payload,0,{n=0})then
                local retry=normalize(draft,unconfirmed.saved.id)
                if retry and same(retry,unconfirmed.saved,0,{n=0})then
                    entries,revision,nextId=latest.entries,latest.revision,latest.nextId
                    self.status,self.migrationCount=nil,0
                    unconfirmed=nil
                    return copy(retry)
                end
            end
            self.status="Saved builds changed. Reopen the guide before saving."
            return nil,self.status
        end
        if not integer(revision+1)then self.status="The saved build revision limit was reached.";return nil,self.status end
        local id,index=type(draft)=="table"and draft.id or nil,nil
        if id~=nil then
            for i,entry in ipairs(entries)do if entry.id==id then index=i;break end end
            if not index then self.status="That saved build no longer exists. Save it as a new build.";return nil,self.status end
        else
            if #entries>=Library.limit then self.status="The build library is full (50 builds).";return nil,self.status end
            if not integer(nextId+1)then self.status="The saved build ID limit was reached.";return nil,self.status end
            id="build_"..nextId
        end
        local saved,why=normalize(draft,id)
        if not saved then self.status=why;return nil,why end
        local updated=copy(entries)
        -- Store in save order so Home can resume the last edited build.
        if index then table.remove(updated,index) end
        updated[#updated+1]=saved
        local payload={schema=Library.schema,revision=revision+1,nextId=index and nextId or nextId+1,entries=updated}
        local target=bank==1 and 2 or 1
        unconfirmed={payload=payload,saved=saved}
        local ok,result=file(api,"Write",paths[target],payload)
        local got,confirmed=file(api,"Read",paths[target])
        if not ok or result==false or not got or not record(confirmed)or
            not same(payload,confirmed,0,{n=0})then
            self.status="Could not confirm the build save. Keep the draft open and retry."
            return nil,self.status
        end
        entries,revision,nextId=updated,payload.revision,payload.nextId
        unconfirmed=nil
        self.status,self.migrationCount=nil,0
        return copy(saved)
    end
    return self
end
return Library
