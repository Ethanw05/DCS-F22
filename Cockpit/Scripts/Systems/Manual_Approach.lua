-- Advisory received approach only. These display sensitivities are adaptations.
local M={}
local director=dofile(LockOn_Options.script_path..'Systems/Approach_Director.lua').new()
local Radio=dofile(LockOn_Options.script_path..'Systems/Radio_Navigation.lua')
local function enabled(get,received)
    local selected=(get('F22_NAV_SOURCE')==2 or get('F22_NAV_ILS_OVERLAY')==1)
    return received:powered() and selected
end
function M.publish(get,set,received,own)
    set('HUD_ILS_LOC_VALID',0);set('HUD_ILS_GS_VALID',0)
    local selected=enabled(get,received)
    local show=selected and get('HUD_MODE')==1
    local stamp,now=get('F22_ILS_MARKER_STAMP'),received.now
    local marker=get('F22_ILS_MARKER')
    local fresh=type(now)=='number' and type(stamp)=='number' and now>=stamp and now-stamp<=.3
    local marker_valid=show and fresh and get('F22_ILS_MARKER_VALID')==1
    set('F22_ILS_MARKER_TEXT',marker_valid and (({'MARKER --','OUTER MARKER','MIDDLE MARKER','INNER MARKER'})[marker+1] or 'MARKER --') or 'MARKER --')
    set('HUD_ILS_MARKER',marker_valid and marker or 0)
    set('HUD_ILS_DISPLAY_ENABLE',show and 1 or 0)
    local raw_loc,raw_gs=received:ils()
    -- avILS supplies 0.6 times angular error; positive GS means aircraft high.
    -- Full scale +/-2.5deg LOC and +/-0.7deg GS; not facility/F-22 calibration.
    local loc,gs=Radio.ils_deviation(raw_loc,raw_gs)
    set('F22_MFD_ILS_LOC_VALID',selected and loc~=nil and 1 or 0)
    set('F22_MFD_ILS_GS_VALID',selected and gs~=nil and 1 or 0)
    if loc~=nil then set('F22_MFD_ILS_LOC',loc) end
    if gs~=nil then set('F22_MFD_ILS_GS',gs) end
    set('F22_ILS_GS_TEXT',selected and gs and (gs>.1 and 'BELOW GS' or gs<-.1 and 'ABOVE GS' or 'ON GS') or 'NO GS')
    loc=show and loc or nil
    gs=show and gs or nil
    if loc~=nil then set('HUD_ILS_LOC',loc);set('HUD_ILS_LOC_VALID',1)end
    if gs~=nil then set('HUD_ILS_GS',gs);set('HUD_ILS_GS_VALID',1)end
    local inbound=Radio.ils_course(get)
    local fd=get('F22_APPROACH_FD')==1 and show
    local r=director:update({
        enabled=fd
            and get('F22_RECOVERY_GO_AROUND')~=1,
        powered=received:powered() and get('EFM_WEIGHT_ON_WHEELS')~=1,
        attitude_valid=own and own.hud_attitude_valid and own.attitude_valid,
        now=received.now,generation=own and own.generation,
        frequency=get('F22_ILS_FREQ_KHZ'),
        course=inbound and math.rad(inbound) or nil,
        track=own and own.track,roll=own and own.hud_roll,
        gs=own and own.gs,vu=own and own.vu,slope=get('F22_APPROACH_SLOPE_DEG'),
        loc=raw_loc and raw_loc/Radio.ils_loc_scale,
        glide=raw_gs and raw_gs/Radio.ils_gs_scale,
    })
    set('HUD_ILS_FD_VALID',show and r.lateral and get('HUD_FPM_VALID')==1 and 1 or 0)
    set('HUD_ILS_FD_VERTICAL',r.vertical and 1 or 0)
    set('HUD_ILS_FD_X',r.x);set('HUD_ILS_FD_Y',r.y)
    set('F22_APPROACH_FD_TEXT',r.status)
    if fd and not inbound then
        set('F22_APPROACH_FD_TEXT','FD SET COURSE')
    elseif fd and get('EFM_WEIGHT_ON_WHEELS')==1 then
        set('F22_APPROACH_FD_TEXT','FD GROUND')
    end
end
return M
