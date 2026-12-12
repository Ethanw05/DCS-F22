-- GPL-3.0-or-later. Admit received components; never synthesize radio observations.
local M = {}
local Magnetic=dofile(LockOn_Options.script_path..'Systems/Magnetic_Reference.lua')
local full_scale = math.rad(8) -- Hornet-derived display adaptation; not an F-22 calibration.
M.ils_loc_scale=.6*math.rad(2.5)
M.ils_gs_scale=-.6*math.rad(.7)
function M.ils_deviation(loc,gs)
    local function bounded(v,scale)
        if type(v)=='number' and v==v and math.abs(v)<1e9 then
            return math.max(-1,math.min(1,v/scale))
        end
    end
    return bounded(loc,M.ils_loc_scale),bounded(gs,M.ils_gs_scale)
end

local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)

-- One native declination capture per receiver sample (received.now changes every update);
-- guidance, maneuver and data pages reuse it instead of re-reading the snapshot.
function M.declination(get,received)
    if received.declination_now~=received.now then
        received.declination_now=received.now
        received.declination_value=Magnetic.declination(get,received.physical.generation,received.now)
    end
    return received.declination_value
end

function M.true_bearing(get,received)
    local bearing=received:bearing()
    local variation=M.declination(get,received)
    if bearing==nil or variation==nil then return nil end
    return (bearing + variation) % (2 * math.pi)
end

function M.ils_course(get)
    local independent=get('F22_NAV_COURSE_SCHEMA')==2
    local course=get(independent and 'F22_ILS_COURSE_TRUE' or 'F22_NAV_COURSE_TRUE')
    if get(independent and 'F22_ILS_COURSE_SET' or 'F22_NAV_COURSE_SET')==1
        and (independent or get('F22_NAV_COURSE_SCHEMA')==1)
        and get('F22_ILS_COURSE_FREQ_KHZ')==get('F22_ILS_FREQ_KHZ')
        and finite(course) and course>=0 and course<360 then return course end
end

function M.deviation(bearing, course)
    if not finite(bearing) or not finite(course) then return nil end
    -- Fold about the course line so FROM passage retains the correct side.
    local error = math.asin(math.sin(bearing - course))
    return math.max(-1, math.min(1, error / full_scale)), math.deg(error)
end

function M.publish_data(get, set, received)
    local bearing,range=received:bearing(),received:range()
    local reference=get('F22_NAV_REFERENCE')
    local magnetic=reference==1
    if reference==0 then bearing=M.true_bearing(get,received)
    elseif not magnetic then bearing=nil end
    local loc,gs=received:ils()
    set('F22_NAV_ILS_LOC_AVAILABLE',loc~=nil and 1 or 0)
    set('F22_NAV_ILS_GS_AVAILABLE',gs~=nil and 1 or 0)
    set('F22_NAV_TCN_BRG_AVAILABLE', bearing and 1 or 0)
    set('F22_NAV_TCN_RANGE_AVAILABLE', range and 1 or 0)
    set('F22_NAV_TCN_BRG_TEXT', bearing and string.format('BRG %03d%s',
        math.floor(math.deg(bearing) + .5) % 360, Magnetic.suffix(reference)) or 'BRG --')
    set('F22_NAV_TCN_DIST_TEXT', range and string.format('DME %.1fNM', range / 1852) or 'DME --')
end

function M.publish_cdi(set, source, bearing, course, cross, localizer)
    local deviation
    if source == 2 then deviation = finite(course) and localizer or nil
    elseif source == 1 then deviation = M.deviation(bearing, course)
    elseif finite(course) and finite(cross) then
        deviation = math.max(-1, math.min(1, -cross / (2 * 1852)))
    end
    set('F22_NAV_CDI_VALID', deviation and 1 or 0)
    set('F22_NAV_CDI', deviation or 0)
    -- Labels are in degrees and match the scales above: LOC full scale is
    -- ils_loc_scale (0.6*2.5 = 1.5 deg); TACAN half/full scale is 4/8 deg.
    -- The LCD stroke font maps code point 176 to its degree glyph.
    set('F22_NAV_CDI_SCALE_TEXT', deviation and (source==2 and 'LOC 1.5°'
        or source == 1 and 'CDI 4°/8°' or 'CDI 2NM') or '')
    return deviation ~= nil
end

return M
