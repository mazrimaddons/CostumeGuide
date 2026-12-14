-- Actual evolving-roll decoding only. No generic equipment modifiers or static
-- item descriptions.
local D=require("mazrim_costume_guide/data")
local R={UNKNOWN="unknown_roll",MAX_ENTRIES=64}
local mapping={
    armor="physical_defense",magic_resist="magic_defense",max_health="max_health",
    move_speed_mul="move_speed",detect_stealth_range_mul="stealth_detection",
    spell_damage_mul_anti_npc="pve_magic_skills",melee_damage_mul_anti_npc="pve_melee_skills",
    ranged_damage_mul_anti_npc="pve_ranged_skills",
    backattack_melee_damage_mul="backstab_melee_damage",backattack_spell_damage_mul="backstab_magic_damage",
    backattack_ranged_damage_mul="backstab_ranged_damage",incoming_damage_mul="received_damage",
    melee_dps_inc="melee_attack",ranged_dps_inc="ranged_attack",spell_dps_inc="magic_attack",
    heal_dps_inc="healing_power",incoming_damage_mul_anti_npc="pve_damage_reduction",
    incoming_heal_mul="received_healing",casting_time_mul="cast_time",
    dodge_mul="evasion",melee_parry_mul="parry_rate",block_mul="shield_block_rate",
    bulls_eye="focus",ignore_armor="defense_penetration",magic_penetration="magic_defense_penetration",
    incoming_spell_damage_mul="received_magic_damage",incoming_melee_damage_mul="received_melee_damage",
    incoming_ranged_damage_mul="received_ranged_damage",
    spell_critical_bonus="magic_critical_damage",melee_critical_bonus="melee_critical_damage",
    ranged_critical_bonus="ranged_critical_damage",heal_critical_bonus="critical_heal_bonus",
    melee_damage_mul="melee_skill_damage",spell_damage_mul="magic_skill_damage",
    ranged_damage_mul="ranged_skill_damage",heal_mul="healing",
    melee_critical_mul="melee_critical_rate",spell_critical_mul="magic_critical_rate",
    ranged_critical_mul="ranged_critical_rate",heal_critical_mul="critical_heal_rate",
    ignore_shield_chance="shield_defense_penetration_rate",
}
-- Deliberately excluded: battle_resist/flexibility need exact current English
-- label confirmation; heal_dps is a PERCENT item modifier, not flat healing
-- power; final UnitInfo _rate/_dps aliases are not item modifier contracts.
local grades,catalogues={},{costume={},underwear={}}
for _,row in ipairs(D.grades)do grades[row.id]=row end
for gear,rows in pairs(D.stats)do for _,row in ipairs(rows)do catalogues[gear][row.id]=row end end
local function finite(v)return type(v)=="number"and v==v and v>-math.huge and v<math.huge end
local function index(v)return finite(v)and v%1==0 and v>=1 end
function R.catalog()
    local result={};for name,id in pairs(mapping)do result[name]=id end;return result
end
function R.read(info,gear,grade)
    local result={stats={},positions={},statsComplete=false,reasons={},codes={},
        observed=0,active=0,unknown=0,inactive=0,rawCount=0,slots=nil}
    local seenReasons={}
    local function issue(code,reason)
        if seenReasons[code]then return end
        seenReasons[code]=true;result.codes[#result.codes+1]=code;result.reasons[#result.reasons+1]=reason
    end
    local function done()
        result.statsComplete=#result.reasons==0 and result.slots~=nil and result.observed==result.slots
        result.reason=result.reasons[1]
        return result
    end
    local family=catalogues[gear]
    if not family then issue("gear_unknown","Choose a costume or underwear item.")end
    local current=grades[grade]
    if current then result.slots=current.slots
    else issue("grade_unknown","The current item grade could not be read.")end
    if type(info)~="table"or type(info.evolvingInfo)~="table"or type(info.evolvingInfo.modifier)~="table"then
        issue("rolls_unavailable","The item did not provide a readable rolled-stat list.")
        return done()
    end
    local entries=info.evolvingInfo.modifier
    local maxIndex,keys=0,0
    for key in pairs(entries)do
        keys=keys+1
        if keys>R.MAX_ENTRIES then
            issue("rolls_limit","The rolled-stat list exceeds the supported size.");break
        end
        if not index(key)then
            issue("array_malformed","The rolled-stat list contains an invalid position.")
        elseif key>R.MAX_ENTRIES then
            issue("rolls_limit","The rolled-stat list exceeds the supported size.")
        else maxIndex=math.max(maxIndex,key)end
    end
    result.rawCount=maxIndex
    local seenStats={}
    local function append(id,source)
        result.observed=result.observed+1
        result.stats[result.observed]=id or R.UNKNOWN
        result.positions[result.observed]=source
        if not id then result.unknown=result.unknown+1 end
    end
    for source=1,maxIndex do
        local entry=entries[source]
        if entry==nil then
            -- A missing array entry cannot be assumed to be an inactive roll.
            append(nil,source)
            issue("array_hole","The rolled-stat list has a missing position.")
        elseif type(entry)~="table"then
            append(nil,source)
            issue("entry_malformed","A rolled-stat entry could not be read.")
        elseif entry.value==nil or entry.value==0 then
            -- Exactly the native evolving tooltip's skip condition. Known
            -- inactive entries do not consume a displayed stat slot.
            result.inactive=result.inactive+1
        else
            result.active=result.active+1
            if not finite(entry.value)then
                append(nil,source)
                issue("value_malformed","A rolled stat has an invalid value.")
            elseif entry.type~=0 then
                append(nil,source)
                issue("type_unsupported","A rolled stat uses an unsupported modifier type.")
            elseif type(entry.name)~="string"or #entry.name>100 then
                append(nil,source)
                issue("name_malformed","A rolled stat has an unreadable name.")
            else
                local id=mapping[entry.name]
                if not id then
                    append(nil,source)
                    issue("stat_unknown","A rolled stat is not yet recognized. Confirm it manually.")
                elseif not family or not family[id]then
                    append(nil,source)
                    issue("stat_not_allowed","A rolled stat does not match this item category.")
                else
                    append(id,source)
                    if seenStats[id]then issue("stat_duplicate","The item contains a repeated rolled stat.")end
                    seenStats[id]=true
                    local unlocked=grades[family[id].unlock]
                    if current and(not unlocked or unlocked.order>current.order)then
                        issue("stat_not_unlocked","A rolled stat does not match the current grade.")
                    end
                end
            end
        end
    end
    if result.slots and result.observed~=result.slots then
        issue(result.observed>result.slots and"rolls_extra"or"rolls_missing",
            result.observed>result.slots and"The item provided more rolled stats than this grade allows."or
                "The item did not provide every rolled stat for its grade.")
    end
    return done()
end
return R
