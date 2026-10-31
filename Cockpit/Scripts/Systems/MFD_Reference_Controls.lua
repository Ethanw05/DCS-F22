-- GPL-3.0-or-later. Visible October 30 screenshot positions, with live actions.
-- Unpictured controls remain on the existing options pages.
local M = {}
local caps = dofile(LockOn_Options.script_path .. 'Systems/Store_Capabilities.lua')
local function command(label, device, code)
    return {label=label, device=device, command=code}
end
local function view(label, number)
    return {label=label, action='view', value=number}
end
local function menu_swap(c)
    c[1], c[13] = c[13], c[1]
    return c
end
local function radar(label, code)
    return command(label, 'RADAR_COMPUTER', code)
end
local function radar_home(get, panel)
    local c = {[1]={label='MENU',action='menu'}}
    if panel == 'PMFD' then
        c[5] = {label='DCLTR',action='tactical_declutter'}
        c[15] = view('DATA',9)
        return c
    end
    local ag = get('HUD_MODE') == 7
    c[5] = view(ag and 'A/G' or 'A/A',9)
    c[6] = radar('RNG+',10607)
    c[7] = radar('RNG-',10608)
    c[15] = radar('POWER',10600)
    c[15].selected = get('RADAR_PWR') > .5
    if ag then
        c[20] = radar('FRZ',10623)
        c[20].selected = get('F22_AG_VIDEO_FROZEN') > .5
    else
        c[14] = radar(string.format('%.0fd',get('F22_RADAR_SEARCH_HEIGHT_DEG')),10623)
        c[13] = radar('EXP',10624)
        c[13].selected = get('F22_RADAR_EXPANDED') > .5
        c[12] = radar(string.format('%.0fd',get('F22_RADAR_SEARCH_WIDTH_DEG')),10616)
        c[11] = radar(get('F22_RADAR_MODE_CODE') == 3 and 'TWS' or 'RWS',10603)
        -- The screenshot's NCTR key has no NCTR provider in this mod.
        c[16] = {label='NCTR',action='reference_unavailable'}
    end
    return c
end
local function stores_home(get)
    local c = {[1]={label='MENU',action='menu'},[3]=view('WPN',9),
        [5]=view('DESG',3),[14]=view('DOOR',2),
        [19]=command('PRE','WEAPON_SYSTEM',10982),
        [8]=command('EXCM\nARM','EW_SYSTEM',11108),
        [10]={label='EXCM\nPROG',action='page',value=13,target_view=1}}
    c[20] = command('GUN','WEAPON_SYSTEM',10807)
    c[20].selected = get('HUD_AG_SUBMODE') == 1
    c[6] = command(caps.short_labels[get('F22_SMS_LABEL')] or 'WPN','WEAPON_SYSTEM',10804)
    c[7] = {label=get('ARM_STATUS')==1 and 'ARMED' or 'OFF'}
    c[8].selected = get('F22_CM_SYSTEM') == 2
    return c
end
local function defense_home(get)
    local c = {[1]={label='MENU',action='menu'},
        [5]=command(get('F22_ECM_REQUESTED')==1 and 'ECM\nON' or 'ECM\nOFF','EW_SYSTEM',11116),
        [20]=command(get('F22_RWR_FILTER')==1 and 'THRT' or 'ALL','RWR_SYSTEM',10902),
        [15]=command('POWER','RWR_SYSTEM',10900),[10]=view('SETUP',1),
        [14]={label='RNG+',action='def_range',value=1},
        [13]={label='RNG-',action='def_range',value=-1},
        [3]=view('EXCM',9)}
    c[5].selected = get('F22_ECM_REQUESTED') == 1
    c[15].selected = get('F22_RWR_POWER') == 1
    return c
end
function M.apply(page, requested_view, get, legacy, panel)
    if requested_view == 9 then
        if page == 1 and get('HUD_MODE') == 7 then
            -- GMT remains accessible inside MODES; reserve key 12 for return.
            legacy[2] = legacy[12]
        end
        legacy[12] = view('RTN',0)
        return menu_swap(legacy)
    end
    if requested_view ~= 0 then return menu_swap(legacy) end
    if page == 1 and get('F22_RADAR_VSR_SELECTED') == 1 then
        return menu_swap(legacy)
    end
    if page == 1 then return radar_home(get,panel) end
    if page == 6 then return stores_home(get) end
    if page == 13 then return defense_home(get) end
    return menu_swap(legacy)
end
return M
