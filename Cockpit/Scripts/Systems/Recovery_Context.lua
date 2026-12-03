-- GPL-3.0-or-later. Landing configuration and displayed recovery context.
-- Climb threshold 2 m/s and captured-needle window .35 are simulation policies.
local M = {}
local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < 1e9
end
local function captured(get)
    local loc, gs = get('HUD_ILS_LOC'), get('HUD_ILS_GS')
    return get('HUD_ILS_LOC_VALID') == 1 and get('HUD_ILS_GS_VALID') == 1
        and finite(loc) and finite(gs) and math.abs(loc) < .35 and math.abs(gs) < .35
end
local function approach_phase(s,intent,get)
    if not finite(s.vu) or not finite(s.cas) then return 'RECOVERY DATA INVALID',false end
    if get('F22_PROCEDURE_GO_AROUND')==1 or get('F22_RECOVERY_GO_AROUND')==1 then return 'GO AROUND',false end
    if s.vu>2 then return 'GO AROUND',false end
    -- Recovery labels follow the navigation owner's selected solution. A legacy
    -- altimeter-page preference cannot override TACAN/ILS/source-off selection.
    -- Warning eligibility follows the aircraft configuration, including visual
    -- landings. Receiver capture and the optional recovery page are not arming
    -- switches for landing recognition; Terrain_Escape checks the flight path.
    local source=get('F22_NAV_SOURCE')
    if source==2 then
        if captured(get) then return 'ILS APPROACH',true end
        return get('HUD_ILS_LOC_VALID')==1 and 'LOC APPROACH / GS UNCAPTURED' or 'ILS NO LOCALIZER',true
    elseif source==1 then
        local bearing,range=get('F22_NAV_TCN_BRG_AVAILABLE'),get('F22_NAV_TCN_RANGE_AVAILABLE')
        if bearing==1 then return range==1 and 'TACAN APPROACH' or 'TACAN / NO DME',true end
        return range==1 and 'DME ONLY / NO COURSE' or 'TACAN NO SIGNAL',true
    elseif source==0 then
        return 'WAYPOINT / VISUAL FINAL',true
    end
    return 'VISUAL APPROACH',true
end
local function phase(s,intent,get)
    if not s.powered or not s.valid then return 'RECOVERY UNAVAILABLE',false end
    if s.ground then return intent>0 and 'TOUCHDOWN' or 'GROUND',false end
    local down=s.gear_down
    if down==nil then down=s.gear==true end
    if not down then return intent>0 and 'RECONFIGURE / GO AROUND' or 'AIRBORNE',false end
    return approach_phase(s,intent,get)
end
function M.update(s, get, put)
    local intent = get('F22_RECOVERY_INTENT')
    if intent ~= 1 and intent ~= 2 then intent = 0 end
    local text, eligible = phase(s, intent, get)
    put('F22_RECOVERY_STATE_TEXT', text)
    put('F22_RECOVERY_APPROACH_ELIGIBLE', eligible and 1 or 0)
    return eligible
end
return M
