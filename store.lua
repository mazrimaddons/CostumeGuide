-- Alternating, verified snapshots. Settings and plans stay in preserved .data.
local M = require("mazrim_costume_guide/model")
local Store = {}
local PATHS = {"mazrim_costume_guide/.data/plans_a.lua", "mazrim_costume_guide/.data/plans_b.lua"}
local function integer(value)
    return type(value) == "number" and value >= 1 and value < 1000000000 and value % 1 == 0
end
local function file(api, name, ...)
    local args = {...}
    return pcall(function() return api.File[name](api.File, unpack(args)) end)
end
local function same(left, right, depth)
    if type(left) ~= type(right) then return false end
    if type(left) ~= "table" then return left == right end
    if depth > 16 then return false end
    for key, value in pairs(left) do if not same(value, right[key], depth + 1) then return false end end
    for key in pairs(right) do if left[key] == nil then return false end end
    return true
end
local function record(value)
    return type(value) == "table" and value.schema == M.schema and integer(value.revision)
        and type(value.values) == "table"
end
local function read(api)
    local best, slot, blocked, seen = nil, nil, nil, false
    for index, path in ipairs(PATHS) do
        local ok, value = file(api, "Read", path)
        if not ok or value == false then blocked = "Saved plans could not be read. Original files kept."
        elseif type(value) == "table" and type(value.schema) == "number" and value.schema > M.schema then
            blocked = "These saved plans need a newer addon version."
        elseif value ~= nil then
            seen = true
            if record(value) and (not best or value.revision > best.revision) then best, slot = value, index end
        end
    end
    if not best and seen and not blocked then blocked = "Saved plans could not be read. Original files kept." end
    return best, slot, blocked
end
function Store.open(api)
    local best, _, blocked = read(api)
    local self = {data = M.clean(best and best.values), status = blocked}
    function self.save()
        local previous, slot, reason = read(api)
        if reason then self.status = reason; return false end
        local revision = previous and previous.revision + 1 or 1
        if not integer(revision) then self.status = "The saved plan revision limit was reached."; return false end
        local values = M.clean(self.data)
        local target = slot == 1 and 2 or 1
        local payload = {schema = M.schema, revision = revision, values = values}
        local ok, result = file(api, "Write", PATHS[target], payload)
        local got, confirmed = file(api, "Read", PATHS[target])
        if not ok or result == false or not got or not record(confirmed)
            or confirmed.revision ~= revision or not same(values, confirmed.values, 0) then
            self.status = "Could not confirm the save. Keep this window open and retry."
            return false
        end
        self.data, self.status = values, nil
        return true
    end
    function self.reset()
        local previous = self.data
        self.data = M.defaults()
        if self.save() then return true end
        self.data = previous
        return false
    end
    return self
end
return Store
