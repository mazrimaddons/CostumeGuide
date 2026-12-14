-- Read-only owned-item selection. Locations and content snapshots are not item UIDs.
local D = require("mazrim_costume_guide/data")
local Rolls = require("mazrim_costume_guide/rolls")
local I = {}
local MAX_CAPACITY = 512
local families = {cosplay="costume",underpants="underwear",underweartop="underwear",underwearbottom="underwear"}
local equipNames = {{"COSPLAY","costume","Equipped costume"},
    {"UNDERSHIRT","underwear","Equipped underwear (top)"},
    {"UNDERPANTS","underwear","Equipped underwear (bottom)"}}
local grades = {}
for _, row in ipairs(D.grades) do grades[row.label:lower()] = row.id end
local function integer(n, low, high)
    return type(n)=="number" and n==n and n%1==0 and n>=low and n<=high
end
local function finite(n)
    return type(n)=="number" and n==n and n>-math.huge and n<math.huge
end
local function text(s, limit)
    if type(s)~="string" or #s>(limit or 160) or s:find("[%z\1-\31\127]") then return nil end
    s=s:match("^%s*(.-)%s*$")
    return s~="" and s or nil
end
local function call(object, method, ...)
    if type(object)~="table" or type(object[method])~="function" then return false,nil end
    return pcall(object[method],object,...)
end
-- Canonical bounded snapshots detect changes, including rolls and XP. They never
-- claim that two identical descriptions refer to the same physical item.
local function encode(value, depth, state)
    state.nodes=state.nodes+1
    if state.nodes>512 or depth>6 then return nil end
    local kind=type(value)
    if kind=="nil" then return "n" end
    if kind=="boolean" then return value and "b1" or "b0" end
    if kind=="number" then return finite(value) and ("d"..string.format("%.17g",value)) or nil end
    if kind=="string" then return #value<=512 and ("s"..#value..":"..value) or nil end
    if kind~="table" or state.seen[value] then return nil end
    state.seen[value]=true
    local keys={}
    for key in pairs(value) do
        if #keys>=96 or (type(key)~="string" and type(key)~="number") then state.seen[value]=nil;return nil end
        keys[#keys+1]=key
    end
    table.sort(keys,function(a,b)
        if type(a)==type(b) then return a<b end
        return type(a)<type(b)
    end)
    local result={"{"}
    for _,key in ipairs(keys) do
        local k=encode(key,depth+1,state)
        local v=encode(value[key],depth+1,state)
        if not k or not v then state.seen[value]=nil;return nil end
        result[#result+1]=k.."="..v..";"
    end
    result[#result+1]="}"
    state.seen[value]=nil
    return table.concat(result)
end
local contentFields={"name","itemType","itemGrade","grade","slotType","slotTypeNum","item_impl",
    "lookType","useAsSkin","useAsStat","canEvolve","evolvingCategory","modifier","gemModifireTable"}
local function fingerprint(info, gear, meta)
    local snapshot={gear=gear,classification=meta and meta.slotType or nil}
    for _,key in ipairs(contentFields) do snapshot[key]=info[key] end
    -- Remaining lifetime changes with the clock; it is not identity. The actual
    -- evolving XP and rolled modifiers are relevant content and are retained.
    local evolution=info.evolvingInfo
    if type(evolution)=="table" then
        snapshot.evolvingInfo={curExp=evolution.curExp,sectionExp=evolution.sectionExp,modifier=evolution.modifier}
        if finite(evolution.percent)and evolution.percent>=0 and evolution.percent<=100 then
            snapshot.evolvingInfo.percent=evolution.percent
        end
    elseif evolution~=nil then return nil end
    return encode(snapshot,0,{nodes=0,seen={}})
end
local function itemType(info)
    return type(info)=="table" and integer(info.itemType,1,2147483647) and info.itemType or nil
end
function I.new(api, options)
    api=type(api)=="table" and api or {}
    options=type(options)=="table" and options or {}
    local slots=options.equipSlots
    if slots==nil and type(EQUIP_SLOT)=="table" then slots=EQUIP_SLOT end
    slots=type(slots)=="table" and slots or {}
    local equipment,seen={},{}
    local invalidEquipment=0
    for _,entry in ipairs(equipNames) do
        local slot=slots[entry[1]]
        if integer(slot,0,255) and not seen[slot] then
            equipment[#equipment+1]={slot=slot,gear=entry[2],location=entry[3]}
            seen[slot]=true
        else invalidEquipment=invalidEquipment+1 end
    end
    local self={}
    local function readEquipment(slot)
        local ok,info=call(api.Equipment,"GetEquippedItemTooltipInfo",slot)
        local method="Equipment:GetEquippedItemTooltipInfo"
        if ok and type(info)=="table"then
            -- A fuller alternate must not erase an explicit category conflict
            -- or an appearance-only result from the primary slot read.
            if info.useAsSkin==true and info.useAsStat==false and info.canEvolve==false then return ok,info,method end
            if info.slotType~=nil then
                local expected
                for _,equip in ipairs(equipment)do if equip.slot==slot then expected=equip.gear;break end end
                if families[info.slotType]~=expected then return ok,info,method end
            end
        end
        local hasRolls=type(info)=="table"and type(info.evolvingInfo)=="table"and type(info.evolvingInfo.modifier)=="table"
        if not ok or type(info)~="table"or not hasRolls then
            local alternate,full=call(api.Equipment,"GetEquippedItemTooltipText","player",slot)
            if alternate and type(full)=="table"then
                local matching=not ok or type(info)~="table"
                if not matching and itemType(info)and itemType(info)==itemType(full)then
                    matching=true
                    for _,key in ipairs({"name","itemGrade","grade","slotType","slotTypeNum",
                        "useAsSkin","useAsStat","canEvolve","lookType"})do
                        if info[key]~=nil and full[key]~=nil and info[key]~=full[key]then matching=false end
                    end
                    if type(info.evolvingInfo)=="table"and type(full.evolvingInfo)=="table"then
                        for _,key in ipairs({"curExp","sectionExp","percent"})do
                            local a,b=info.evolvingInfo[key],full.evolvingInfo[key]
                            if a~=nil and b~=nil and a~=b then matching=false end
                        end
                    end
                end
                local fullHasRolls=type(full.evolvingInfo)=="table"and type(full.evolvingInfo.modifier)=="table"
                if matching and(not ok or type(info)~="table"or fullHasRolls)then
                    return true,full,"Equipment:GetEquippedItemTooltipText"
                end
            end
        end
        return ok,info,method
    end
    local function metadata(info, cache)
        local id=itemType(info)
        if not id then return nil end
        if cache and cache[id]~=nil then return cache[id].record,cache[id].failed end
        local ok,record=call(api.Item,"GetItemInfoByType",id)
        local failed=not ok or type(record)~="table"
        record=not failed and record or nil
        if cache then cache[id]={record=record,failed=failed} end
        return record,failed
    end
    local function row(info, source, slot, equip, cache)
        if type(info)~="table" then return nil end
        local id=itemType(info)
        local name=text(info.name)
        if not id and not name then return nil end
        local meta,metadataFailed
        local slotType=text(info.slotType,40)
        local gear=slotType and families[slotType] or nil
        if not slotType then
            meta,metadataFailed=metadata(info,cache)
            gear=type(meta)=="table" and families[meta.slotType] or nil
            if not gear and equip then gear=equip.gear end
        end
        if not gear and metadataFailed then return nil,"Item category could not be read." end
        if not gear or (equip and gear~=equip.gear) then return nil end
        name=name or (meta and text(meta.name)) or (gear=="costume" and "Costume" or "Underwear")
        local stamp=fingerprint(info,gear,meta)
        if not stamp then return nil,"Item description is too complex to verify safely." end
        local grade=text(info.grade,30)
        grade=grade and grades[grade:lower()] or nil
        local result={key=source=="bag" and ("bag:1:"..slot) or ("equipment:"..slot),
            name=name,itemType=id,gear=gear,source=source,slot=slot,
            location=equip and equip.location or ("Inventory slot "..slot),
            grade=grade,fingerprint=stamp,stats={},statsComplete=false}
        local rolls=Rolls.read(info,gear,grade)
        result.stats,result.statsComplete=rolls.stats,rolls.statsComplete
        result.statsReason,result.statsObserved=rolls.reason,rolls.observed
        -- These are explicit native tooltip flags, not an inference from a name.
        result.appearanceOnly=info.useAsSkin==true and info.useAsStat==false and info.canEvolve==false
        local evolution=info.evolvingInfo
        if type(evolution)=="table"then
            local pair=finite(evolution.curExp)and finite(evolution.sectionExp)
                and evolution.curExp>=0 and evolution.sectionExp>=0
            local percent=finite(evolution.percent)and evolution.percent>=0 and evolution.percent<=100
                and evolution.percent or nil
            if pair or percent~=nil then
                local xp={percent=percent}
                if pair then xp.current,xp.required=evolution.curExp,evolution.sectionExp end
                -- The exact positive XP pair outranks a potentially rounded or
                -- contradictory display percentage. Zero/unknown requirements
                -- cannot prove a cap without an explicit valid percentage.
                if pair and evolution.sectionExp>0 then xp.atCap=evolution.curExp>=evolution.sectionExp
                elseif percent~=nil then xp.atCap=percent==100 end
                result.xp=xp
            end
        end
        return result
    end
    function self:Scan()
        local result={items={},partial=false,counts={bagSlots=0,equipmentSlots=0,readErrors=0,
            invalidEquipmentSlots=invalidEquipment},status=""}
        local cache={}
        local function add(ok,info,source,slot,equip)
            if not ok then result.counts.readErrors=result.counts.readErrors+1;result.partial=true;return end
            local item,why=row(info,source,slot,equip,cache)
            if item then result.items[#result.items+1]=item
            elseif why then result.partial=true;result.counts.readErrors=result.counts.readErrors+1 end
        end
        for _,equip in ipairs(equipment) do
            local ok,info=readEquipment(equip.slot)
            result.counts.equipmentSlots=result.counts.equipmentSlots+1
            add(ok,info,"equipment",equip.slot,equip)
        end
        if invalidEquipment>0 then result.partial=true end
        local ok,capacity=call(api.Bag,"Capacity")
        if not ok or not integer(capacity,0,MAX_CAPACITY) then
            result.partial=true;result.counts.readErrors=result.counts.readErrors+1
        elseif capacity>0 then
            -- Bounded union of the 0-based and 1-based slot ranges. The public
            -- wrapper leaves indexing undocumented; empty endpoints are harmless.
            for slot=0,capacity do
                result.counts.bagSlots=result.counts.bagSlots+1
                local read,info=call(api.Bag,"GetBagItemInfo",1,slot)
                add(read,info,"bag",slot)
            end
        end
        local count=#result.items
        result.counts.items=count
        result.status=count==0 and "No readable costumes or underwear found." or
            (count..(count==1 and " owned item found." or " owned items found."))
        if result.partial then result.status=result.status.." Some inventory or equipped slots could not be checked." end
        return result
    end
    function self:Resolve(key, expectedFingerprint)
        if type(key)~="string" or type(expectedFingerprint)~="string" then return nil,"Refresh and select the item again." end
        local bag=key:match("^bag:1:(%d+)$")
        local equipSlot=key:match("^equipment:(%d+)$")
        local ok,info,source,slot,equip,method
        if bag then
            slot=tonumber(bag)
            local checked,capacity=call(api.Bag,"Capacity")
            if not checked or not integer(capacity,1,MAX_CAPACITY) or not integer(slot,0,capacity) then
                return nil,"That inventory slot is no longer available. Refresh the list."
            end
            source="bag"
            ok,info=call(api.Bag,"GetBagItemInfo",1,slot)
            method="Bag:GetBagItemInfo"
        elseif equipSlot then
            slot=tonumber(equipSlot)
            for _,entry in ipairs(equipment) do if entry.slot==slot then equip=entry;break end end
            if not equip then return nil,"That equipped slot is no longer available." end
            source="equipment"
            ok,info,method=readEquipment(slot)
        else return nil,"Refresh and select the item again." end
        if not ok then return nil,"Could not read that item. Refresh and select it again." end
        local item=row(info,source,slot,equip)
        if not item or item.fingerprint~=expectedFingerprint then
            return nil,"That item moved or changed. Refresh and select it again."
        end
        return item
    end
    return self
end
return I
