-- GPL-3.0-or-later. SDB range presentation; release authority stays with weapons.
local M = {}
local fields = { "TARGET_VALID", "RANGE_NM", "ENVELOPE_VALID", "MIN_NM", "MAX_NM" }

local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e8)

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
    -- HUD_SDB_RANGE_NM has one writer, M.target (same ground range to the same target).
    put("HUD_SDB_MIN_NM", solution.minimum / 1852)
    put("HUD_SDB_MAX_NM", solution.maximum / 1852)
    put("HUD_SDB_ENVELOPE_VALID", 1)
end

return M
