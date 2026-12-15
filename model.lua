-- Costume/undergarment stat-type planning. No XP, odds, cost or item API guesses.
local D = require("mazrim_costume_guide/data")
local M = {schema = 1}
local MAX_STATS, MAX_TEXT = 5, 100
local function finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
local function text(value)
    if type(value) ~= "string" then return nil end
    value = value:match("^%s*(.-)%s*$")
    if #value > MAX_TEXT or value:find("[%z\1-\31\127]") then return nil end
    return value
end
local function indexed(rows)
    local result = {}
    for _, row in ipairs(rows or {}) do result[row.id] = row end
    return result
end
local grades, roles = indexed(D.grades), indexed(D.archetypes)
local catalogues = {costume = indexed(D.stats.costume), underwear = indexed(D.stats.underwear)}
local function cleanList(raw)
    local result = {}
    if type(raw) ~= "table" then return result end
    for slot = 1, MAX_STATS do
        if raw[slot] ~= nil then result[slot] = text(raw[slot]) or "invalid_saved_stat" end
    end
    -- Retain a bounded invalid sentinel rather than truncating extra saved
    -- entries into a seemingly complete, valid five-stat build. Resetting the
    -- selected build is the explicit recovery path for malformed saved lists.
    for slot in pairs(raw) do
        if type(slot) ~= "number" or slot < 1 or slot > MAX_STATS or slot % 1 ~= 0 then
            result[MAX_STATS + 1] = "invalid_extra_saved_stat"
            break
        end
    end
    return result
end
local function cleanPlan(raw)
    raw = type(raw) == "table" and raw or {}
    local grade = text(raw.grade)
    -- An obsolete manually selected grade must be confirmed from the real item.
    -- Preserve its observations and targets instead of silently promoting them.
    if grade == "eternal" then grade = "unknown" end
    return {grade = grade and grade ~= "" and grade or "grand",
        current = cleanList(raw.current), goals = cleanList(raw.goals)}
end
local function position(raw, defaults)
    if type(raw) == "table" and finite(raw.x) and finite(raw.y) then
        return {x = math.floor(math.max(0, math.min(10000, raw.x))),
            y = math.floor(math.max(0, math.min(10000, raw.y)))}
    end
    if defaults then return {x = defaults.x, y = defaults.y} end
end
function M.defaults()
    return M.clean({})
end
function M.clean(raw)
    raw = type(raw) == "table" and raw or {}
    local result = {archetype = roles[raw.archetype] and raw.archetype or "healer",
        gear = catalogues[raw.gear] and raw.gear or "costume",
        goalMode = raw.goalMode == "recommended" and "recommended" or "custom",
        plans = {}, launcher = position(raw.launcher, {x = 22, y = 220}),
        window = position(raw.window),
        synthesisLauncherSeen = raw.synthesisLauncherSeen == true,
        underwearSalvageSeen = raw.underwearSalvageSeen == true}
    for _, gear in ipairs({"costume", "underwear"}) do
        result.plans[gear] = {}
        for _, role in ipairs(D.archetypes) do
            local group = type(raw.plans) == "table" and raw.plans[gear]
            result.plans[gear][role.id] = cleanPlan(type(group) == "table" and group[role.id])
        end
    end
    return result
end
function M.plan(state, gear, archetype)
    gear, archetype = gear or state.gear, archetype or state.archetype
    return state.plans[gear] and state.plans[gear][archetype]
end
function M.selectedGoals(state)
    if state.goalMode ~= "recommended" then return cleanList(M.plan(state).goals) end
    local group = D.recommended and D.recommended[state.gear]
    return cleanList(type(group) == "table" and group[state.archetype])
end
function M.hasEntries(values)
    for _ in pairs(values) do return true end
    return false
end
local function unlockOrder(stat)
    local grade = stat and grades[stat.unlock]
    return grade and grade.order
end
-- The pool can grow even when none of the five chosen stats unlocks.
local expansions = {}
for gear, rows in pairs(D.stats) do
    expansions[gear] = {}
    for _, stat in ipairs(rows) do
        if unlockOrder(stat) then expansions[gear][stat.unlock] = true end
    end
end
-- Build a new custom target list without changing the plan. Partial current
-- observations are useful here, but only actual eligible slots may be copied.
-- Existing future-grade targets remain valid targets and fill spare positions.
function M.copyCurrentTargets(gear, plan)
    plan = type(plan) == "table" and plan or {}
    local targets, seen = {}, {}
    local counts = {copied = 0, retained = 0, skipped = 0}
    local rows, grade = catalogues[gear], grades[plan.grade]
    if not rows then return targets, counts end
    local current = type(plan.current) == "table" and plan.current or {}
    if plan.rollCheck ~= nil then
        local record = M.cleanRollCheck(gear, plan.grade, plan.rollCheck)
        current = record and record.matched or {}
    end
    local goals = type(plan.goals) == "table" and plan.goals or {}
    for slot = 1, MAX_STATS do
        local id = current[slot]
        if id ~= nil and id ~= "" then
            local stat = type(id) == "string" and rows[id]
            local unlock = unlockOrder(stat)
            if grade and slot <= grade.slots and unlock and unlock <= grade.order and not seen[id] then
                targets[#targets + 1], seen[id] = id, true
                counts.copied = counts.copied + 1
            else counts.skipped = counts.skipped + 1 end
        end
    end
    for slot = 1, MAX_STATS do
        if #targets >= MAX_STATS then break end
        local id = goals[slot]
        if id ~= nil and id ~= "" then
            if type(id) == "string" and rows[id] and unlockOrder(rows[id]) and not seen[id] then
                targets[#targets + 1], seen[id] = id, true
                counts.retained = counts.retained + 1
            else counts.skipped = counts.skipped + 1 end
        end
    end
    return targets, counts
end
local function goalSet(gear, raw)
    local rows, selected, errors = catalogues[gear], {}, {}
    if not rows then return selected, {"Choose costume or underwear."} end
    for slot = 1, MAX_STATS do
        local id = type(raw) == "table" and raw[slot]
        if not rows[id] then errors[#errors + 1] = "Choose target stat " .. slot .. "."
        elseif selected[id] then errors[#errors + 1] = "Each target stat must be different."
        else selected[id] = true end
    end
    if type(raw) == "table" then
        for key in pairs(raw) do
            if type(key) ~= "number" or key < 1 or key > MAX_STATS or key % 1 ~= 0 then
                errors[#errors + 1] = "The target list has extra entries. Reset this build."
                break
            end
        end
    end
    return selected, errors
end
-- A result checklist records which targets are present independently of their
-- slot positions. The original targets define which absences were confirmed.
function M.cleanRollCheck(gear, gradeId, raw)
    local grade = grades[gradeId]
    if not grade then return nil, "Choose the item grade." end
    if type(raw) ~= "table" or type(raw.matched) ~= "table" then
        return nil, "Check the recorded target stats again."
    end
    local checked, errors = goalSet(gear, raw.checked)
    if #errors > 0 then return nil, errors[1] end

    local record, have, count = {checked = {}, matched = {}}, {}, 0
    for slot, id in pairs(raw.matched) do
        if type(slot) ~= "number" or slot < 1 or slot > grade.slots or slot % 1 ~= 0 then
            return nil, "This grade has " .. grade.slots .. " stat slots."
        end
        if not checked[id] then return nil, "Tick only stats on the target list." end
        if have[id] then return nil, "Tick each target stat once." end
        if (unlockOrder(catalogues[gear][id]) or math.huge) > grade.order then
            return nil, "A ticked target unlocks at a later grade."
        end
        record.matched[slot], have[id] = id, true
        count = count + 1
    end
    for slot = 1, count do
        if not record.matched[slot] then return nil, "The recorded target list is incomplete." end
    end
    for slot = 1, MAX_STATS do record.checked[slot] = raw.checked[slot] end
    return record, nil, checked, have
end
function M.recordResult(gear, plan, grade, matched)
    local checked = type(plan) == "table" and plan.goals
    local record, err = M.cleanRollCheck(gear, grade, {checked = checked, matched = matched})
    return record, err
end
local function ordered(gear, set)
    local result = {}
    for _, stat in ipairs(D.stats[gear] or {}) do if set[stat.id] then result[#result + 1] = stat.id end end
    table.sort(result, function(a, b)
        local left, right = catalogues[gear][a], catalogues[gear][b]
        local lo, ro = unlockOrder(left) or math.huge, unlockOrder(right) or math.huge
        if lo ~= ro then return lo < ro end
        return left.order < right.order
    end)
    return result
end
function M.roadmap(gear, goals)
    local selected, errors = goalSet(gear, goals)
    if #errors > 0 then return {}, errors end
    local result, previous = {}, {}
    for _, grade in ipairs(D.grades) do
        local available, added, count = {}, {}, 0
        for id in pairs(selected) do
            local order = unlockOrder(catalogues[gear][id])
            if order and order <= grade.order then
                available[id], count = true, count + 1
                if not previous[id] then added[id] = true end
            end
        end
        result[#result + 1] = {grade = grade.id, label = grade.label, slots = grade.slots,
            requiredWanted = math.min(grade.slots, count),
            candidates = ordered(gear, available), newlyEligible = ordered(gear, added)}
        previous = available
    end
    return result, {}
end
-- Validate observations independently of any target list. UI confirmation must
-- not treat missing goals as proof that the current item was checked.
function M.checkCurrent(gear, plan)
    plan = type(plan) == "table" and plan or {}
    local grade = grades[plan.grade]
    local out = {grade = plan.grade, slots = grade and grade.slots or 0,
        errors = {}, unknownSlots = {}, have = {}, valid = false}
    if not catalogues[gear] or not grade then
        out.errors = {"Choose a valid item type and grade."}; return out
    end
    if plan.rollCheck ~= nil then
        local record, err, checkedGoals, have = M.cleanRollCheck(gear, plan.grade, plan.rollCheck)
        if not record then
            out.errors = {err}
            return out
        end
        out.valid, out.have, out.checkedGoals = true, have, checkedGoals
        out.recordedCount = #record.matched
        return out
    end
    local catalogue, current, have = catalogues[gear], type(plan.current) == "table" and plan.current or {}, out.have
    for slot = 1, grade.slots do
        local id = current[slot]
        if id == nil or id == "" or id == "unknown" then
            out.unknownSlots[#out.unknownSlots + 1] = slot
        elseif not catalogue[id] then
            out.errors[#out.errors + 1] = "Current stat " .. slot .. " is not in this item's list."
        elseif not unlockOrder(catalogue[id]) or unlockOrder(catalogue[id]) > grade.order then
            out.errors[#out.errors + 1] = "Current stat " .. slot .. " unlocks at a later grade."
        elseif have[id] then
            out.errors[#out.errors + 1] = "Current stats cannot contain duplicates."
        else
            have[id] = true
        end
    end
    for slot, id in pairs(current) do
        if type(slot) ~= "number" or slot < 1 or slot > grade.slots or slot % 1 ~= 0 then
            if id ~= nil and id ~= "" and id ~= "unknown" then
                out.errors[#out.errors + 1] = "This grade has " .. grade.slots .. " stat slots. Check the grade or reset this build."
            end
        end
    end
    out.valid = #out.errors == 0 and #out.unknownSlots == 0
    return out
end
function M.analyse(gear, plan)
    plan = type(plan) == "table" and plan or {}
    local grade = grades[plan.grade]
    local out = {status = "goals_needed", message = "Choose five target stats.",
        grade = plan.grade, slots = grade and grade.slots or 0, errors = {}, unknownSlots = {},
        matched = {}, missing = {}, eligibleMissing = {}, rerollSlots = {},
        requiredWanted = 0, matchedCount = 0, ready = false}
    local checked = M.checkCurrent(gear, plan)
    local selected, errors = goalSet(gear, plan.goals)
    if not catalogues[gear] or not grade then
        out.status, out.message = "invalid", "Choose a valid item type and grade."
        out.errors = checked.errors; return out
    end
    -- Preserve target-list error precedence in the planner; the independent
    -- checker above remains usable even while a target list is incomplete.
    if #errors > 0 then out.errors = errors; return out end
    out.errors, out.unknownSlots = checked.errors, checked.unknownSlots
    local catalogue, current, have = catalogues[gear], type(plan.current) == "table" and plan.current or {}, checked.have
    if not checked.checkedGoals then
        local seen = {}
        for slot = 1, grade.slots do
            local id = current[slot]
            if have[id] and not seen[id] then
                seen[id] = true
                if not selected[id] then out.rerollSlots[#out.rerollSlots + 1] = slot end
            end
        end
    end
    local matched, missing, eligibleMissing, eligibleCount = {}, {}, {}, 0
    local uncheckedEligible = false
    for id in pairs(selected) do
        local unlock = unlockOrder(catalogue[id])
        if not unlock then out.errors[#out.errors + 1] = "A target stat has no verified unlock grade."
        elseif unlock <= grade.order then eligibleCount = eligibleCount + 1 end
        if have[id] then matched[id] = true; out.matchedCount = out.matchedCount + 1
        else
            missing[id] = true
            if unlock and unlock <= grade.order then
                eligibleMissing[id] = true
                if checked.checkedGoals and not checked.checkedGoals[id] then uncheckedEligible = true end
            end
        end
    end
    out.matched, out.missing = ordered(gear, matched), ordered(gear, missing)
    out.eligibleMissing = ordered(gear, eligibleMissing)
    out.requiredWanted = math.min(grade.slots, eligibleCount)
    local nextGrade
    if grade.id ~= D.maxGrade then
        for index, row in ipairs(D.grades) do
            if row.id == grade.id and D.grades[index + 1] then nextGrade = D.grades[index + 1].id end
        end
    end
    local needsRoll = out.matchedCount < out.requiredWanted or (out.matchedCount < MAX_STATS and not nextGrade)
    if #out.errors > 0 then
        out.status, out.message = "invalid", "Check your current stats before continuing."
    elseif needsRoll and #out.unknownSlots > 0 then
        out.status, out.message = "current_needed", "Check the unread stats before rolling."
    elseif needsRoll and uncheckedEligible and checked.recordedCount < grade.slots then
        out.status, out.message = "current_needed", "Check which of your new target stats are on the item."
        out.checklistNeeded = true
    elseif needsRoll then
        out.status, out.message = "reroll", "Keep your target stats; reroll an unwanted stat here."
    elseif out.matchedCount == MAX_STATS then
        out.status, out.message = "complete", "All five target stat types are present. Keep them."
        out.ready = true
    else
        out.status, out.message, out.ready = "advance", "Your current stat targets are met. Advance to the next grade.", true
        out.nextGrade = nextGrade
    end
    out.roadmap = M.roadmap(gear, plan.goals)
    if out.status == "reroll" then
        -- Compare only against what could fit before each expansion. A newly
        -- available stat is not overdue, nor can it replace an earlier match.
        for i = 2, #out.roadmap do
            local step, before = out.roadmap[i], out.roadmap[i - 1]
            if grades[step.grade].order > grade.order then break end
            if expansions[gear][step.grade] then
                local earlier = 0
                for _, id in ipairs(before.candidates) do
                    if matched[id] then earlier = earlier + 1 end
                end
                if earlier < before.requiredWanted then out.missedPool = step.grade end
            end
        end
    end
    if out.status == "advance" then
        out.nextStopTargets = {}
        for _, row in ipairs(out.roadmap) do
            if grades[row.grade].order > grade.order and row.requiredWanted > out.matchedCount then
                out.nextStop = row
                for _, id in ipairs(row.candidates) do
                    if not matched[id] then out.nextStopTargets[#out.nextStopTargets + 1] = id end
                end
                break
            end
        end
    end
    return out
end
function M.summary(state)
    local plan = M.plan(state)
    local goals = M.selectedGoals(state)
    if state.goalMode == "recommended" and not M.hasEntries(goals) then
        return {status = "recommendations_needed", message = "Recommended PvP stats have not been supplied yet.",
            ready = false, errors = {}, unknownSlots = {}, matched = {}, missing = {},
            eligibleMissing = {}, rerollSlots = {}, matchedCount = 0, requiredWanted = 0,
            grade = plan.grade, slots = grades[plan.grade] and grades[plan.grade].slots or 0}
    end
    return M.analyse(state.gear, {grade = plan.grade, current = plan.current, goals = goals})
end
return M
