-- GPL-3.0-or-later. Guided CCIP captures the qualified pipper at consent.
-- This is a mod delivery policy, not a recovered F-22/JDAM procedure.
local geometry = dofile(LockOn_Options.script_path .. "Systems/AG_Target_Provenance.lua").valid_geometry
local M = {}
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e7)
local function current_time(get, now, station)
    local stamp = get('F22_AG_SOLUTION_TIME')
    return finite(now) and finite(stamp) and now >= stamp and now - stamp <= .2 and station >= 0
end
local function qualified_solution(get, station)
    return get('F22_AG_SOLUTION_VALID') == 1 and get('F22_AG_SOLUTION_SCHEMA') == 2
        and get('F22_AG_SOLUTION_STATION') == station
        and get('HUD_AG_CCIP_CUE_VALID') == 1 and get('F22_AG_TERRAIN_PATH_VALID') == 1
end
function M.capture(get, now, station)
    local sequence = get('F22_AG_SOLUTION_SEQUENCE')
    if not current_time(get, now, station) or not qualified_solution(get, station)
        or not finite(sequence) or sequence <= 0 or sequence % 1 ~= 0 then
        return nil
    end
    local n = get('F22_AG_SOLUTION_IMPACT_N')
    local u = get('F22_AG_SOLUTION_IMPACT_U')
    local e = get('F22_AG_SOLUTION_IMPACT_E')
    if not geometry(n, u, e) or u > 20000 then
        return nil
    end
    return {n = n, u = u, e = e, sequence = sequence}
end
return M
