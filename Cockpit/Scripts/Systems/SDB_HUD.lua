-- GPL-3.0-or-later. SDB range presentation; release authority stays with weapons.
local M = {}
local fields = {
    "TARGET_VALID",
    "RANGE_NM",
    "ENVELOPE_VALID",
    "MIN_NM",
    "MAX_NM",
    "SCALE_NM",
    "RANGE_Y",
    "MIN_Y",
    "MAX_Y",
    "STATUS",
}

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end

function M.clear(put)
    for _, field in ipairs(fields) do
        put("HUD_SDB_" .. field, 0)
    end
end

function M.target(put, target, north, east)
    if not target or not finite(north) or not finite(east) or not finite(target.n) or not finite(target.e) then
        return
    end
    -- Ground range to the selected rack's delivery coordinates, not the
    -- unguided impact point or a different live radar designation.
    local range = math.sqrt((target.n - north) ^ 2 + (target.e - east) ^ 2)
    put("HUD_SDB_RANGE_NM", range / 1852)
    put("HUD_SDB_TARGET_VALID", 1)
    put("HUD_SDB_STATUS", 1) -- Target known; waiting for a matched native solution.
end

function M.envelope(put, solution, bank)
    if
        not solution
        or not finite(bank)
        or not finite(solution.range)
        or not finite(solution.minimum)
        or not finite(solution.maximum)
        or solution.range < 0
        or solution.minimum < 0
        or solution.maximum <= solution.minimum
    then
        return
    end
    local range_nm = solution.range / 1852
    local minimum_nm, maximum_nm = solution.minimum / 1852, solution.maximum / 1852
    -- Leave room above both the target pointer and the maximum-reach tick.
    local scale_nm = math.max(10, math.ceil(math.max(range_nm, maximum_nm) * 1.1 / 10) * 10)
    local status = 1
    if solution.reason == 2 then
        status = 2 -- altitude
    elseif solution.reason == 3 then
        status = 3 -- speed/flight path
    elseif solution.reason == 4 then
        status = 4 -- target outside the forward launch sector
    elseif solution.reason == 5 then
        status = solution.range < solution.minimum and 6 or 5
    elseif solution.ready and solution.reason == 0 then
        status = math.abs(bank) < math.rad(30) and 8 or 7
    end
    put("HUD_SDB_RANGE_NM", range_nm)
    put("HUD_SDB_MIN_NM", minimum_nm)
    put("HUD_SDB_MAX_NM", maximum_nm)
    put("HUD_SDB_SCALE_NM", scale_nm)
    put("HUD_SDB_RANGE_Y", range_nm / scale_nm)
    put("HUD_SDB_MIN_Y", minimum_nm / scale_nm)
    put("HUD_SDB_MAX_Y", maximum_nm / scale_nm)
    put("HUD_SDB_STATUS", status)
    put("HUD_SDB_ENVELOPE_VALID", 1)
end

return M
