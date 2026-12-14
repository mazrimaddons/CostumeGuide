local D = require("mazrim_costume_guide/data")
local M = require("mazrim_costume_guide/model")
local Practice = {}

local grades = {}
for _, grade in ipairs(D.grades) do grades[grade.id] = grade end

function Practice.new(gear)
    return {name = "", gear = gear, current = {}, goals = {}}
end

local function excludedStats(draft)
    local excluded = {}
    for _, id in pairs(draft.current) do excluded[id] = true end
    for _, id in ipairs(draft.goals) do excluded[id] = true end
    return excluded
end

local function fillerStat(gear, grade, excluded)
    for _, stat in ipairs(D.stats[gear]) do
        local unlock = grades[stat.unlock]
        if unlock and unlock.order <= grade.order and not excluded[stat.id] then return stat.id end
    end
end

function Practice.upgrade(draft)
    if type(draft) ~= "table" or type(draft.current) ~= "table" then return false end
    local result = M.analyse(draft.gear, draft)
    local destination
    if result.status == "advance" and result.nextStop then
        destination = grades[result.nextStop.grade]
    elseif result.status == "complete" and draft.grade ~= D.maxGrade then
        destination = grades[D.maxGrade]
    end
    if not destination then return false end

    local current, excluded = {}, excludedStats(draft)
    -- The planner can legitimately skip an unread spare slot when no target
    -- can roll there yet. Fill it for practice only, at its original grade.
    for slot = 1, destination.slots do
        local id = draft.current[slot]
        if not id or id == "unknown" or id == "" then
            local grade = slot <= result.slots and grades[draft.grade] or destination
            id = fillerStat(draft.gear, grade, excluded)
            if not id then return false end
        end
        current[slot], excluded[id] = id, true
    end
    draft.current, draft.grade = current, destination.id
    return true
end

function Practice.reroll(draft, targetId)
    if type(draft) ~= "table" or type(draft.current) ~= "table" then return false end
    local result = M.analyse(draft.gear, draft)
    local slot = result.rerollSlots[1]
    if result.status ~= "reroll" or not slot then return false end

    if targetId == nil then
        local id = fillerStat(draft.gear, grades[draft.grade], excludedStats(draft))
        if not id then return false end
        draft.current[slot] = id
        return true
    end
    for _, id in ipairs(result.eligibleMissing) do
        if id == targetId then
            draft.current[slot] = id
            return true
        end
    end
    return false
end

return Practice
