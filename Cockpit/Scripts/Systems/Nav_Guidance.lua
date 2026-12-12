-- GPL-3.0-or-later. Course guidance; Nav_Computer owns AUTO turn anticipation.
local N = dofile(LockOn_Options.script_path .. "Systems/Nav_Computer.lua")
local Radio = dofile(LockOn_Options.script_path .. "Systems/Radio_Navigation.lua")
local Magnetic = dofile(LockOn_Options.script_path .. "Systems/Magnetic_Reference.lua")
local Approach = dofile(LockOn_Options.script_path .. "Systems/Manual_Approach.lua")
local clamp = N.clamp

local function selected_course(get)
    local course = get("F22_NAV_COURSE_TRUE")
    local schema=get('F22_NAV_COURSE_SCHEMA')
    if (schema~=1 and schema~=2) or schema==2 and get('F22_NAV_COURSE_SET')~=1
        or not N.finite(course) or course < 0 or course >= 360 then
        return
    end
    return math.rad(course)
end
return function(get, set, own, s, received, maneuver_kind, maneuver)
    local ready = get("F22_INS_READY") == 1
    local selection = get("F22_NAV_REFERENCE")
    local suffix = Magnetic.suffix(selection)
    local reference
    if selection == 0 then
        reference = 0
    elseif selection == 1 and received.physical_current then
        reference = Radio.declination(get, received)
    end
    set("HUD_HEADING_REFERENCE", suffix)
    set("F22_NAV_GUIDANCE_VALID", 0)
    set("F22_NAV_STEER_VALID", 0)
    set('F22_NAV_STEER_ROT',0)
    set("HUD_NAV_BUG_VALID", 0)
    set("F22_NAV_CDI_VALID", 0)
    set("F22_NAV_CDI_SCALE_TEXT", "")
    set("HUD_NAV_STEER_VALID", 0)
    set("F22_NAV_COMPASS_VALID", 0)
    set("F22_NAV_COMPASS_ROT", 0)
    set('F22_NAV_TRACK_VALID',0)
    set("F22_NAV_HEADING_TEXT", "---" .. suffix)
    Approach.publish(get, set, received, own)
    local radio_range=received:range()
    set('F22_NAV_SUPPORT_TEXT',radio_range and string.format('TCN %03d%s DME %.1f',
        get('F22_TCN_CHANNEL'),get('F22_TCN_BAND')==1 and 'Y' or 'X',radio_range/1852) or '')
    local source = get("F22_NAV_SOURCE")
    local heading_target = get("F22_AP_HEADING")
    local heading_target_valid = N.finite(heading_target) and heading_target >= 0 and heading_target <= 360
    set("HUD_HDG_BUG_VALID", own and heading_target_valid and get("MAIN_POWER") > 0.5 and 1 or 0)
    if source ~= 0 then
        set("F22_NAV_DESIGNATED", 0)
    end
    set("F22_NAV_DISPLAY_VALID", (source ~= 3 and (source ~= 0 or s ~= nil)) and 1 or 0)
    if source ~= 0 or not ready then
        set("HUD_WP_CUE_VALID", 0)
        set("HUD_WP_OFFSCREEN", 0)
        set("HUD_WP_VALID", 0)
        set("HUD_WP_TTG_VALID", 0)
        set("HUD_WP_BRG_VALID", 0)
    end
    if source == 1 then
        set("HUD_WP_INFO", radio_range and string.format('DME %.1f T%03d%s',radio_range/1852,
            get('F22_TCN_CHANNEL'),get('F22_TCN_BAND')==1 and 'Y' or 'X') or get("F22_TCN_TUNE_TEXT"))
        set("HUD_WP_TTG_TEXT", "--:--:--")
    elseif source == 2 then
        set("HUD_WP_TTG_TEXT", "--:--:--")
    elseif source == 3 then
        set("HUD_WP_INFO", "")
        set("HUD_WP_TTG_TEXT", "--:--:--")
        set("HUD_WP_TTG_VALID", 0)
        set("HUD_WP_BRG_VALID", 0)
        set("F22_NAV_STATUS_TEXT", "NO NAV SOURCE")
    elseif not ready then
        set("HUD_WP_INFO", "IRS ALIGN")
        set("HUD_WP_TTG_TEXT", "--:--:--")
        set("F22_NAV_STATUS_TEXT", get("F22_INS_STATUS_TEXT"))
    elseif not s and get("F22_NAV_OWN_VALID") ~= 1 then
        set("HUD_WP_INFO", "IRS POSITION INVALID")
        set("F22_NAV_STATUS_TEXT", "IRS POSITION INVALID")
    elseif not own then
        set("HUD_WP_INFO", "IRS HEADING INVALID")
        set("F22_NAV_STATUS_TEXT", "IRS HEADING INVALID")
    end
    local bearing, distance, course, cross, steer, localizer
    local lookahead = math.max(1852, (own and own.gs or 0) * 25)
    local c = selected_course(get)
    if source == 0 and s and ready then
        bearing = s.bearing
        distance = s.distance
        course = s.course
        cross = s.cross
        if get("F22_NAV_OBS") > 0.5 then
            course = c
            cross = course and -math.sin(N.wrap(bearing - course)) * distance or nil
        end
        steer = course and course - clamp(math.atan((cross or 0) / lookahead), -math.pi / 4, math.pi / 4) or bearing
        if get("F22_NAV_OBS") > 0.5 and not course then
            steer = nil
        end
        if s.along and s.length and s.along > s.length and get("F22_NAV_OBS") < 0.5
            and get('F22_PROCEDURE_SUSPENDED')~=1 then
            steer = bearing
        end
    elseif source == 1 then
        -- Common receiver reports magnetic bearing. Never silently mix it with true.
        distance = received:range()
        bearing = Radio.true_bearing(get, received)
        if bearing then
            steer = bearing
            if get("F22_NAV_OBS") > 0.5 then
                course = c
                cross = course and distance and -math.sin(N.wrap(bearing - course)) * distance
                steer = cross and course - clamp(math.atan(cross / lookahead), -math.pi / 4, math.pi / 4) or nil
            end
        end
        set("F22_NAV_FIX_TEXT", get("F22_TCN_TUNE_TEXT"))
        set(
            "F22_NAV_STATUS_TEXT",
            bearing and (steer and "TACAN" or "TCN COURSE / NO RANGE")
                or distance and "TCN DME ONLY"
                or "TCN NO SIGNAL / REFERENCE"
        )
        set("F22_NAV_DIST_TEXT", distance and string.format("DME %.1fNM", distance / 1852) or "DME --")
        set("F22_NAV_ALT_TEXT", "")
        set("F22_NAV_TTG_TEXT", "")
        set("F22_NAV_XTK_TEXT", "")
    elseif source == 2 then
        set("F22_NAV_FIX_TEXT", get("F22_ILS_TUNE_TEXT"))
        local loc, gs = received:ils()
        set(
            "F22_NAV_STATUS_TEXT",
            loc ~= nil and (gs ~= nil and "ILS LOC + GS" or "ILS LOCALIZER")
                or gs ~= nil and "ILS GS / NO LOC"
                or "ILS NO SIGNAL"
        )
        local waypoint_support=get('F22_ILS_SUPPORT_SOURCE')==0
        if waypoint_support then
            bearing=ready and s and s.bearing or nil
            distance=ready and s and s.distance or nil
        else
            bearing=Radio.true_bearing(get,received)
            distance=radio_range
        end
        local support=waypoint_support and (s and ('W'..math.abs(s.waypoint.id)) or 'WPT') or 'TCN DME'
        local range_text=distance and string.format('%s %.1fNM',support,distance/1852) or support..' --'
        set('F22_NAV_SUPPORT_TEXT',range_text)
        set('HUD_WP_INFO','ILS / '..range_text)
        set('F22_NAV_DIST_TEXT',range_text)
        local inbound=Radio.ils_course(get)
        course=inbound and math.rad(inbound) or nil
        localizer=Radio.ils_deviation(loc,gs)
        set("F22_NAV_ALT_TEXT", "")
        set("F22_NAV_TTG_TEXT", "")
        set("F22_NAV_XTK_TEXT", "")
        -- Approach is advisory; no unvalidated automatic localizer/glideslope coupling.
    end
    -- Single writer for HEADING/BRG text and BRG_ROT (Navigation_System no longer pre-writes them).
    set("F22_NAV_BRG_TEXT", not bearing and "BRG --" or reference ~= nil
        and string.format("BRG %03d%s", math.floor(math.deg(bearing - reference) + 0.5) % 360, suffix)
        or "BRG ---" .. suffix)
    if not own then
        set("F22_NAV_TO_FROM", "")
        set("F22_NAV_COURSE_TEXT", source == 2 and get("F22_NAV_CRS_TEXT") or "CRS --")
        return
    end
    local map_heading=own.map_heading or own.heading
    set('F22_NAV_OWN_ROT',N.wrap(map_heading-own.heading))
    if N.finite(own.track) then
        set('F22_NAV_TRACK_ROT',N.wrap(map_heading-own.track))
        set('F22_NAV_TRACK_VALID',1)
    end
    local hdg_delta = heading_target_valid and math.deg(N.wrap(math.rad(heading_target) - own.heading)) or 0
    set("HUD_HDG_BUG_DEG", clamp(hdg_delta, -15, 15))
    set("F22_NAV_HDG_BUG_ROT", N.wrap(map_heading-math.rad(heading_target_valid and heading_target or 0)))
    if reference ~= nil then
        set("F22_NAV_COMPASS_ROT", (map_heading - reference) % (2 * math.pi))
        set("F22_NAV_COMPASS_VALID", 1)
        set("F22_NAV_HEADING_TEXT", string.format("%03d%s",
            math.floor(math.deg(own.heading - reference) + 0.5) % 360, suffix))
    end
    if maneuver_kind and maneuver_kind>0 then
        steer=maneuver and maneuver.valid and maneuver.track or nil
        -- The course CDI describes a straight leg, not a holding turn or arc.
        -- Keep the bearing pointer for the fix/station and show a separate
        -- steering marker, shared with the HUD and AFCS, for the curved path.
        course,cross=nil,nil
        set('F22_NAV_STATUS_TEXT',maneuver and maneuver.text or 'MANEUVER DATA LOST')
    end
    set("F22_NAV_GUIDANCE_VALID", bearing and 1 or 0)
    if bearing then
        set("HUD_NAV_BUG_LABEL", source == 0 and ((s.waypoint.mark and "M" or "W") .. math.abs(s.waypoint.id)) or "T")
        local relative = math.deg(N.wrap(bearing - own.heading))
        set("HUD_NAV_BUG_VALID", source==2 and 0 or (distance and distance < 1 and 0 or 1))
        set("HUD_NAV_BUG_DEG", clamp(relative, -15, 15))
        set("HUD_NAV_BUG_EDGE", relative < -15 and -1 or (relative > 15 and 1 or 0))
        set("F22_NAV_BRG_ROT", N.wrap(map_heading-bearing))
    end
    local steering_valid=(source==1 or source==0 and ready) and N.finite(steer)
    local track=N.finite(own.track) and own.track or nil
    local hud_error=steering_valid and track and N.wrap(steer-track) or 0
    set('F22_NAV_STEER_VALID',steering_valid and 1 or 0)
    set('F22_NAV_STEER_TRACK',steering_valid and steer%(2*math.pi) or 0)
    set('F22_NAV_STEER_ROT',steering_valid and N.wrap(map_heading-steer) or 0)
    set('F22_NAV_STEER_STAMP',get('F22_AP_CLOCK'))
    set('HUD_NAV_STEER_VALID',steering_valid and track and get('HUD_FPM_VALID')>.5 and 1 or 0)
    set('HUD_NAV_STEER_ERROR',clamp(hud_error,-math.rad(8),math.rad(8)))
    set('HUD_NAV_STEER_MAG_DEG',math.abs(math.deg(hud_error)))
    if get('F22_RECOVERY_GO_AROUND')==1 and get('F22_PROCEDURE_ACTIVE')~=1 then
        set('F22_NAV_STATUS_TEXT','GO AROUND - MANUAL')
    end
    if Radio.publish_cdi(set, source, bearing, course, cross, localizer) then
        set("F22_NAV_COURSE_ROT", N.wrap(map_heading - course))
        local text = reference ~= nil
            and string.format("CRS %03d%s", math.floor(math.deg(course - reference) + 0.5) % 360, suffix)
        set("F22_NAV_COURSE_TEXT", text or "CRS ---" .. suffix)
        set("F22_NAV_TO_FROM", source==2 and ''
            or (bearing and math.abs(N.wrap(bearing - course)) < math.pi / 2 and "TO" or "FROM"))
    else
        set("F22_NAV_COURSE_TEXT", source==2 and get('F22_NAV_CRS_TEXT') or "CRS --")
        set("F22_NAV_TO_FROM", "")
    end
end
