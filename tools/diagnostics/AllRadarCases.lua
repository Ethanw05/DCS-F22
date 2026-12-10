-- GPL-3.0-or-later. Ordinary pilot inputs and observed DCS sensor publications.
-- Commands: Radar_Commands.lua, Combat_Commands.lua, IRST_Computer.lua,
-- Tactical_Picture.lua. Publications: NativeAesaRadar.cpp, NativeDatalink.cpp,
-- IFF_Native_State.lua, AG_Radar_System.lua, Radar_System.lua, IRST_System.lua.
local M = { fields = {}, cases = {} }
local function fields(prefix, names)
    for name in names:gmatch('%S+') do
        M.fields[#M.fields + 1] = prefix .. name
    end
end
fields('F22_RADAR_', 'MODE_CODE BACKEND_READY OBSERVATION_BACKEND_READY RANGE_NM '
    .. 'SEARCH_WIDTH_DEG SEARCH_HEIGHT_DEG EL_DEG CURSOR_X CURSOR_Y EXPANDED '
    .. 'TRACK_COUNT SELECTED_VALID SELECTED_MEASUREMENT_SOURCE DESIGNATION_VALID '
    .. 'DESIGNATION_AGE STT_VALID STT_SOURCE_ID STT_TIME STT_RANGE SECONDARY_VALID '
    .. 'VSR_READY VSR_ACTIVE SELECTED_CLOSURE_VALID SELECTED_CLOSURE_KTS')
fields('F22_AESA_', 'READY TIME SEQUENCE COUNT DETECTIONS SEARCH_DWELLS TRACK_DWELLS '
    .. 'GENERATION PRIORITY_01 CONTROL_FC_TARGET SURFACE_TIME SURFACE_DISCOVERY_SEQUENCE')
fields('F22_AG_', 'MODE RADAR_RANGE_NM RADAR_EMITTING SILENT ACTIVE DATA DECLUTTER '
    .. 'GAIN_INDEX EXPANSION EXP_PENDING VIDEO_READY '
    .. 'CURSOR_X CURSOR_Y GMT_COUNT GMT_READY GMT_QUERY_COUNT GMT_LAST_TIME '
    .. 'NATIVE_SEQUENCE NATIVE_SOURCE_EPOCH NATIVE_TRACK_VALID NATIVE_TRACK_ID '
    .. 'NATIVE_TRACK_TIME NATIVE_TRACK_ASSOCIATION_VALID NATIVE_TRACK_REQUEST_SEQUENCE '
    .. 'DESIGNATION_VALID DESIGNATION_LIVE DESIGNATION_TIME TRACK_ACQUIRING')
fields('F22_IFF_NATIVE_', 'SEQUENCE SCHEMA EPOCH TIME AVAILABLE ACTIVE REQUEST COUNT RADAR_GENERATION')
fields('F22_', 'DATALINK_ENABLE DATALINK_NATIVE_READY DATALINK_RX_MESSAGES '
    .. 'DATALINK_ACCEPTED_REPORTS LINK16_TX_READY LINK16_TX_ENABLED LINK16_PPLI_SUBMITTED '
    .. 'LINK16_TX_FAILURES LINK16_LAST_SUBMIT_AGE DL_RX_SEQUENCE DL_RX_EPOCH DL_RX_TIME DL_RX_COUNT DL_RX_SCHEMA')
fields('F22_IRST_', 'SEQ TIME EPOCH READY AVAILABLE POWER PRESENT COUNT WIDTH TRACKING '
    .. 'SELECTED SELECTED_AGE CUE_AVAILABLE NATIVE_REASON')
for i = 1, 8 do
    fields(string.format('F22A_%02d_', i), 'VALID ID TIME ASSOCIATION_VALID')
    fields(string.format('F22_IFF_NATIVE_%02d_', i), 'TRACK REQUEST RECEIVED_TIME RAW_STATUS IDENTITY RADAR_GENERATION')
    fields('F22_AG_GMT_DISPLAY_' .. i .. '_', 'VALID ALPHA X Y')
end

local function number(v) return type(v) == 'number' and v == v and math.abs(v) < math.huge end
local function fresh(s, key, age)
    return number(s.time) and number(s[key]) and s.time - s[key] >= -.05 and s.time - s[key] <= age
end
local function positive(v) return number(v) and v > 0 end
local function stop(ctx)
    ctx.command(14, 10620, 0); ctx.command(14, 10621, 0)
    ctx.press(14, 10609)
end
local function setup(ctx, ground)
    ctx.press(16, ground and 10736 or 10731)
    ctx.press(5, 11221); ctx.press(5, 11201)
    ctx.press(14, 10626); ctx.press(14, 10609)
    ctx.press(14, 10601); ctx.press(14, 10617)
end
local function scene(ctx, kind)
    -- Each physical case gets current geometry: an approaching target may have
    -- crossed ownship while an earlier case waited for an unrelated subsystem.
    local reply = ctx.mission("return F22SuiteFixture.activate('" .. kind .. "',true)")
    ctx.data.fixture = reply
end
local function fixture_problem(ctx)
    if ctx.data.fixture == 'UNAVAILABLE_NO_WATER' then return 'SKIP', 'fixture_no_water' end
    if ctx.data.fixture ~= 'OK' then return 'FAIL', 'fixture_activation_failed' end
end
local function native_air(s)
    return s.F22_AESA_READY == 1 and positive(s.F22_AESA_SEQUENCE)
        and s.F22_AESA_SEQUENCE % 2 == 0 and fresh(s, 'F22_AESA_TIME', .5)
end
local function air_return(s, after)
    if not native_air(s) then return false end
    for i = 1, 8 do
        local p = string.format('F22A_%02d_', i)
        if s[p .. 'VALID'] == 1 and positive(s[p .. 'ID']) and s[p .. 'ASSOCIATION_VALID'] == 1
            and fresh(s, p .. 'TIME', 2) and s[p .. 'TIME'] > after then return true end
    end
    return false
end
local function add(id, timeout, start, step, cleanup)
    M.cases[#M.cases + 1] = {id = 'radar.' .. id, timeout = timeout,
        start = start, step = step, cleanup = cleanup or stop}
end
-- Sequence cases validate pilot control routing only, not RF performance.
local function sequence(id, ground, actions)
    add(id, #actions * 1.5 + 3, function(ctx)
        setup(ctx, ground); ctx.data.index = 1
    end, function(ctx, s, elapsed)
        if elapsed < .5 then return end
        local d, action = ctx.data, actions[ctx.data.index]
        if not d.sent then
            ctx.press(action[1], action[2]); d.sent = s.time; return
        end
        if s.time - d.sent < .25 then return end
        if not action[3](s) then return end
        d.index, d.sent = d.index + 1, nil
        if d.index > #actions then return 'PASS', 'observed_all_control_states' end
    end)
end
local function equals(key, value) return function(s) return s[key] == value end end
local function action(command, key, value) return {14, command, equals(key, value)} end

sequence('aa_search_modes', false, {
    action(10602, 'F22_RADAR_MODE_CODE', 3), action(10654, 'F22_RADAR_MODE_CODE', 10),
    action(10655, 'F22_RADAR_MODE_CODE', 11), action(10601, 'F22_RADAR_MODE_CODE', 2),
})
sequence('aa_acm_controls', false, {
    action(10605, 'F22_RADAR_MODE_CODE', 6), action(10604, 'F22_RADAR_MODE_CODE', 7),
    action(10622, 'F22_RADAR_MODE_CODE', 8), action(10601, 'F22_RADAR_MODE_CODE', 2),
})
local ranges = {}
for _ = 1, 8 do ranges[#ranges + 1] = {14, 10608, function() return true end} end
for _, nm in ipairs({10, 20, 40, 80, 160, 210, 260, 260}) do
    ranges[#ranges + 1] = action(10607, 'F22_RADAR_RANGE_NM', nm)
end
sequence('aa_range_scales', false, ranges)
add('aa_cursor_geometry', 10, function(ctx, s)
    setup(ctx, false); ctx.data.width = s.F22_RADAR_SEARCH_WIDTH_DEG
end, function(ctx, s, elapsed)
    local d = ctx.data
    if elapsed < .5 then return end
    if not d.sent then
        d.x, d.y, d.height = s.F22_RADAR_CURSOR_X, s.F22_RADAR_CURSOR_Y, s.F22_RADAR_SEARCH_HEIGHT_DEG
        ctx.press(14, 10613); ctx.press(14, 10610); ctx.press(14, 10614)
        ctx.press(14, 10616); ctx.press(14, 10623); d.sent = s.time; return
    end
    if s.time - d.sent < .25 then return end
    if s.F22_RADAR_CURSOR_X > d.x and s.F22_RADAR_CURSOR_Y > d.y
        and s.F22_RADAR_EL_DEG > 1 and s.F22_RADAR_SEARCH_WIDTH_DEG ~= d.width
        and s.F22_RADAR_SEARCH_HEIGHT_DEG ~= d.height then
        return 'PASS', 'cursor_and_scan_geometry_changed'
    end
end)
add('aa_physical_detection', 25, function(ctx, s)
    setup(ctx, false); scene(ctx, 'air'); ctx.data.started = s.time
    ctx.data.detections = s.F22_AESA_DETECTIONS
end, function(ctx, s)
    local status, reason = fixture_problem(ctx); if status then return status, reason end
    if air_return(s, ctx.data.started) and s.F22_AESA_DETECTIONS > ctx.data.detections
        and s.F22_RADAR_TRACK_COUNT > 0 then return 'PASS', 'fresh_associated_native_air_return' end
end)

local function lock_fresh(s, after)
    return native_air(s) and s.F22_RADAR_STT_VALID == 1 and positive(s.F22_RADAR_STT_SOURCE_ID)
        and positive(s.F22_RADAR_STT_RANGE) and fresh(s, 'F22_RADAR_STT_TIME', .75)
        and s.F22_RADAR_STT_TIME > after
end
local function start_search(ctx, s, mode)
    setup(ctx, false); scene(ctx, 'air'); ctx.press(14, mode)
    ctx.data.started, ctx.data.phase = s.time, 'search'
end
local function hold_air(ctx, s)
    local d = ctx.data
    if not lock_fresh(s, d.started) or s.F22_RADAR_STT_SOURCE_ID ~= d.id then
        return 'FAIL', 'native_stt_lost_or_identity_changed'
    end
    if s.time - d.hold >= 2 and s.F22_RADAR_STT_TIME > d.observed then
        ctx.press(14, 10609); d.phase = 'clear'
    end
end
local function sam_clear(s)
    if s.F22_RADAR_STT_VALID == 0 and s.F22_RADAR_DESIGNATION_VALID == 0
        and s.F22_RADAR_MODE_CODE == 10 then return 'PASS', 'sam_search_stt_hold_and_undesignate' end
end
local function sam_step(ctx, s)
    local d = ctx.data
    if d.phase == 'search' and air_return(s, d.started) then
        ctx.press(14, 10618); d.phase = 'select'; return
    end
    if d.phase == 'select' and s.F22_RADAR_SELECTED_VALID == 1 then
        ctx.press(14, 10606); d.phase = 'soft'; d.dwell = s.F22_AESA_SEARCH_DWELLS; return
    end
    if d.phase == 'soft' and s.F22_RADAR_DESIGNATION_VALID == 1 then
        if s.F22_RADAR_STT_VALID == 1 then return 'FAIL', 'sam_first_designation_locked' end
        if s.F22_AESA_SEARCH_DWELLS <= d.dwell or not positive(s.F22_AESA_PRIORITY_01) then return end
        ctx.press(14, 10606); d.phase = 'lock'; return
    end
    if d.phase == 'lock' and lock_fresh(s, d.started) then
        d.id, d.observed, d.hold = s.F22_RADAR_STT_SOURCE_ID, s.F22_RADAR_STT_TIME, s.time
        d.phase = 'hold'; return
    end
    if d.phase == 'hold' then return hold_air(ctx, s) end
    if d.phase == 'clear' then return sam_clear(s) end
end
add('sam_to_stt', 35, function(ctx, s) start_search(ctx, s, 10654) end,
    function(ctx, s)
        local status, reason = fixture_problem(ctx); if status then return status, reason end
        return sam_step(ctx, s)
    end)
add('tws_soft_selection', 20, function(ctx, s) start_search(ctx, s, 10602) end,
    function(ctx, s)
        local status, reason = fixture_problem(ctx); if status then return status, reason end
        local d = ctx.data
        if d.phase == 'search' and air_return(s, d.started) then
            ctx.press(14, 10618); d.phase = 'select'; return
        end
        if d.phase == 'select' and s.F22_RADAR_SELECTED_VALID == 1 then
            -- First selection via NEXT is already selected; TWS repeat designation
            -- requests STT. Selection alone tests the soft track, not a false lock.
            d.phase, d.dwell = 'verify', s.F22_AESA_SEARCH_DWELLS; return
        end
        if d.phase == 'verify' and s.F22_RADAR_MODE_CODE == 3 and s.F22_RADAR_STT_VALID == 0
            and s.F22_RADAR_SELECTED_MEASUREMENT_SOURCE == 2 and s.F22_AESA_SEARCH_DWELLS > d.dwell then
            return 'PASS', 'native_tws_selection_keeps_search_running'
        end
    end)
add('vsr_measured_closure', 20, function(ctx, s) start_search(ctx, s, 10655) end,
    function(ctx, s)
        local status, reason = fixture_problem(ctx); if status then return status, reason end
        if air_return(s, ctx.data.started) and not ctx.data.selected then
            ctx.press(14, 10618); ctx.data.selected = true; return
        end
        if s.F22_RADAR_VSR_ACTIVE == 1 and s.F22_RADAR_VSR_READY == 1
            and s.F22_RADAR_SELECTED_VALID == 1 and s.F22_RADAR_SELECTED_CLOSURE_VALID == 1
            and number(s.F22_RADAR_SELECTED_CLOSURE_KTS) then return 'PASS', 'vsr_native_measured_closure' end
    end)

local function friendly_reply(s, p, after)
    return s[p .. 'RAW_STATUS'] == 1 and s[p .. 'IDENTITY'] == 1 and positive(s[p .. 'TRACK'])
        and s[p .. 'REQUEST'] == s.F22_IFF_NATIVE_REQUEST
        and s[p .. 'RADAR_GENERATION'] == s.F22_AESA_GENERATION
        and fresh(s, p .. 'RECEIVED_TIME', 1.5) and s[p .. 'RECEIVED_TIME'] > after
end
add('iff_native_reply', 20, function(ctx, s)
    start_search(ctx, s, 10601); ctx.data.requested = false
end, function(ctx, s)
    local status, reason = fixture_problem(ctx); if status then return status, reason end
    local d = ctx.data
    if air_return(s, d.started) and not d.requested then
        ctx.press(14, 10619); d.requested, d.request_start = true, s.time; return
    end
    if not d.requested or s.F22_IFF_NATIVE_AVAILABLE ~= 1 or s.F22_IFF_NATIVE_SCHEMA ~= 2
        or not fresh(s, 'F22_IFF_NATIVE_TIME', .5) or not positive(s.F22_IFF_NATIVE_REQUEST) then return end
    for i = 1, 8 do
        local p = string.format('F22_IFF_NATIVE_%02d_', i)
        if i <= s.F22_IFF_NATIVE_COUNT and friendly_reply(s, p, d.request_start) then
            return 'PASS', 'native_cooperative_friendly_reply_received'
        end
    end
end)
add('datalink_receive', 25, function(ctx, s)
    scene(ctx, 'air'); ctx.data.rx = s.F22_DATALINK_RX_MESSAGES
    ctx.data.accepted, ctx.data.started = s.F22_DATALINK_ACCEPTED_REPORTS, s.time
    if s.F22_DATALINK_ENABLE ~= 1 then ctx.press(18, 10917) end
end, function(ctx, s)
    local status, reason = fixture_problem(ctx); if status then return status, reason end
    if s.F22_DATALINK_NATIVE_READY == 1 and s.F22_DATALINK_RX_MESSAGES > ctx.data.rx
        and s.F22_DATALINK_ACCEPTED_REPORTS > ctx.data.accepted and s.F22_DL_RX_COUNT > 0
        and s.F22_DL_RX_SCHEMA == 2 and fresh(s, 'F22_DL_RX_TIME', .5)
        and s.F22_DL_RX_TIME > ctx.data.started then return 'PASS', 'native_external_reports_received_and_admitted' end
end)
add('link16_ppli_submission', 8, function(ctx, s)
    ctx.data.count, ctx.data.failures = s.F22_LINK16_PPLI_SUBMITTED, s.F22_LINK16_TX_FAILURES
    if s.F22_DATALINK_ENABLE ~= 1 then ctx.press(18, 10917) end
end, function(ctx, s)
    if s.F22_LINK16_TX_FAILURES > ctx.data.failures then return 'FAIL', 'native_link16_submission_failed' end
    if s.F22_LINK16_TX_READY == 1 and s.F22_LINK16_TX_ENABLED == 1
        and s.F22_LINK16_PPLI_SUBMITTED > ctx.data.count and s.F22_LINK16_LAST_SUBMIT_AGE < 1 then
        return 'PASS', 'native_ppli_submission_only_delivery_not_verified'
    end
end)
add('irst_bearing_detection', 20, function(ctx, s)
    scene(ctx, 'air'); ctx.data.started = s.time
    if s.F22_IRST_POWER ~= 1 then ctx.press(30, 11300) end
    ctx.press(30, 11306)
    for _ = 1, 3 do ctx.press(30, 11303) end -- Co-altitude fixture: zero elevation.
end, function(ctx, s)
    local status, reason = fixture_problem(ctx); if status then return status, reason end
    if s.F22_IRST_PRESENT ~= 1 then return 'FAIL', 'fixture_missing_irst_pod' end
    if s.F22_IRST_READY == 1 and s.F22_IRST_COUNT > 0 and fresh(s, 'F22_IRST_TIME', .5)
        and s.F22_IRST_TIME > ctx.data.started and not ctx.data.selected then
        ctx.press(30, 11307); ctx.press(30, 11308); ctx.data.selected = true; return
    end
    if ctx.data.selected and s.F22_IRST_TRACKING == 1 and positive(s.F22_IRST_SELECTED)
        and s.F22_IRST_SELECTED_AGE <= 1 and s.F22_IRST_CUE_AVAILABLE == 1 then
        return 'PASS', 'native_bearing_detected_selected_and_tracked'
    end
end, function(ctx) ctx.press(30, 11309) end)

-- Ground modes are SAR MAP (1) and GMT (2); the retired ids must leave the mode alone.
sequence('ag_modes', true, {action(10602, 'F22_AG_MODE', 2), action(10649, 'F22_AG_MODE', 2),
    action(10650, 'F22_AG_MODE', 2), action(10651, 'F22_AG_MODE', 2), action(10601, 'F22_AG_MODE', 1)})
sequence('ag_map_range_scales', true, {
    {14, 10645, equals('F22_AG_RADAR_RANGE_NM', 40)},
    action(10608, 'F22_AG_RADAR_RANGE_NM', 20), action(10608, 'F22_AG_RADAR_RANGE_NM', 10),
    action(10608, 'F22_AG_RADAR_RANGE_NM', 5), action(10607, 'F22_AG_RADAR_RANGE_NM', 10),
    action(10607, 'F22_AG_RADAR_RANGE_NM', 20), action(10607, 'F22_AG_RADAR_RANGE_NM', 40),
    action(10607, 'F22_AG_RADAR_RANGE_NM', 80), action(10607, 'F22_AG_RADAR_RANGE_NM', 160),
})
sequence('ag_options', true, {action(10645, 'F22_AG_GAIN_INDEX', 5),
    action(10641, 'F22_AG_GAIN_INDEX', 6), action(10642, 'F22_AG_GAIN_INDEX', 5),
    action(10640, 'F22_AG_DATA', 1),
    action(10638, 'F22_AG_RADAR_EMITTING', 0), action(10638, 'F22_AG_RADAR_EMITTING', 1)})
sequence('ag_expansion_controls', true, {action(10645, 'F22_AG_EXPANSION', 0),
    action(10646, 'F22_AG_EXP_PENDING', 1), action(10647, 'F22_AG_EXP_PENDING', 2),
    action(10648, 'F22_AG_EXP_PENDING', 3), action(10645, 'F22_AG_EXP_PENDING', 0)})
add('ag_map_designation_expansion', 15, function(ctx, s)
    setup(ctx, true); scene(ctx, 'ground'); ctx.press(14, 10645); ctx.press(14, 10608)
    ctx.data.started, ctx.data.phase = s.time, 'settle'
end, function(ctx, s, elapsed)
    local status, reason = fixture_problem(ctx); if status then return status, reason end
    local d = ctx.data
    if d.phase == 'settle' and elapsed >= .5 then
        ctx.press(14, 10606); d.phase = 'designate'; return
    end
    if d.phase == 'designate' and s.F22_AG_DESIGNATION_VALID == 1
        and s.F22_AG_DESIGNATION_TIME > d.started then
        ctx.press(14, 10646); d.phase = 'expand'; return
    end
    if d.phase == 'expand' and s.F22_AG_EXPANSION == 1 and s.F22_AG_EXP_PENDING == 0 then
        ctx.press(14, 10609); d.phase = 'clear'; return
    end
    if d.phase == 'clear' and s.F22_AG_DESIGNATION_VALID == 0 and s.F22_AG_EXPANSION == 0 then
        return 'PASS', 'map_coordinate_designation_expansion_and_clear_not_sar_image'
    end
end)

local function ground_live(s, after)
    return s.F22_AG_NATIVE_TRACK_VALID == 1 and s.F22_AG_NATIVE_TRACK_ASSOCIATION_VALID == 1
        and s.F22_AG_DESIGNATION_VALID == 1 and s.F22_AG_DESIGNATION_LIVE == 1
        and positive(s.F22_AG_NATIVE_TRACK_ID) and positive(s.F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE)
        and positive(s.F22_AG_NATIVE_SOURCE_EPOCH) and fresh(s, 'F22_AG_NATIVE_TRACK_TIME', .75)
        and s.F22_AG_NATIVE_TRACK_TIME > after
end
local function slew_ground(ctx, s)
    local best, x, y = math.huge, 0, 0
    for i = 1, (ctx.data.maximum_contacts or 8) do
        local p = 'F22_AG_GMT_DISPLAY_' .. i .. '_'
        local px, py = s[p .. 'X'], s[p .. 'Y']
        if s[p .. 'VALID'] == 1 and s[p .. 'ALPHA'] >= .9 and math.abs(px) <= .8 and py >= -.68 and py <= .76 then
            local distance = (px - s.F22_AG_CURSOR_X)^2 + (py - s.F22_AG_CURSOR_Y)^2
            if distance < best then best, x, y = distance, px, py end
        end
    end
    if best == math.huge then return end
    local dx, dy = x - s.F22_AG_CURSOR_X, y - s.F22_AG_CURSOR_Y
    if math.abs(dx) < .012 and math.abs(dy) < .012 then
        ctx.command(14, 10620, 0); ctx.command(14, 10621, 0)
        ctx.press(14, 10606); ctx.data.phase = 'acquire'; return
    end
    ctx.command(14, 10620, math.max(-1, math.min(1, dx * 5)))
    ctx.command(14, 10621, math.max(-1, math.min(1, dy * 5)))
end
local function hold_ground(ctx, s)
    local d = ctx.data
    if not ground_live(s, d.started) or s.F22_AG_NATIVE_TRACK_ID ~= d.id
        or s.F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE ~= d.request or s.F22_AG_NATIVE_SOURCE_EPOCH ~= d.epoch then
        return 'FAIL', 'native_ground_track_lost_or_identity_changed'
    end
    if s.time - d.hold >= (d.hold_seconds or 3) and s.F22_AG_NATIVE_TRACK_TIME > d.observed then
        ctx.press(14, 10609); d.phase = 'clear'
    end
end
local function ground_step(ctx, s)
    local status, reason = fixture_problem(ctx); if status then return status, reason end
    local d = ctx.data
    if d.phase == 'configure' then
        if s.time < d.next_input then return end
        local input = d.inputs[d.input_index]
        if input then
            ctx.press(input[1], input[2])
            d.input_index, d.next_input = d.input_index + 1, s.time + .3
        elseif s.F22_AG_MODE == d.expected_mode then
            d.phase = 'search'
        else return 'FAIL', 'ground_mode_selection_not_observed' end
        return
    end
    if d.phase == 'search' and s.time >= d.search_after and s.F22_AG_GMT_READY == 1
        and s.F22_AG_GMT_QUERY_COUNT > d.queries
        and s.F22_AG_GMT_COUNT > 0 then slew_ground(ctx, s); return end
    if d.phase == 'acquire' and ground_live(s, d.started) then
        d.id, d.request = s.F22_AG_NATIVE_TRACK_ID, s.F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE
        d.epoch, d.observed = s.F22_AG_NATIVE_SOURCE_EPOCH, s.F22_AG_NATIVE_TRACK_TIME
        d.phase, d.hold = 'hold', s.time; return
    end
    if d.phase == 'hold' then return hold_ground(ctx, s) end
    if d.phase == 'clear' and s.F22_AG_DESIGNATION_LIVE == 0 and s.F22_AG_TRACK_ACQUIRING == 0 then
        return 'PASS', 'physical_return_designated_sustained_and_undesignated'
    end
end
local function ground_case(id, kind, mode, timeout)
    add(id, timeout, function(ctx, s)
        ctx.press(16, 10736); scene(ctx, kind)
        ctx.data.inputs = {{5,11221},{5,11201},{14,10626},{14,10609},{14,10645},{14,mode}}
        if kind ~= 'convoy' then ctx.data.inputs[#ctx.data.inputs+1] = {14,10608} end
        ctx.data.input_index, ctx.data.next_input = 1, s.time + .3
        ctx.data.expected_mode = kind == 'sea' and 4 or 2
        ctx.data.started, ctx.data.queries, ctx.data.phase = s.time, s.F22_AG_GMT_QUERY_COUNT, 'configure'
        ctx.data.hold_seconds = kind == 'sea' and 3 or 20
        ctx.data.search_after = s.time + (kind == 'convoy' and 25 or 0)
    end, ground_step)
end
ground_case('gmt_track_lifecycle', 'ground', 10602, 90)
ground_case('gmt_slow_track_lifecycle', 'ground_slow', 10602, 90)
ground_case('gmt_convoy_lifecycle', 'convoy', 10602, 120)
ground_case('sea_track_lifecycle', 'sea', 10649, 25)
local function unavailable(id, reason)
    add(id, 1, function() end, function() return 'SKIP', reason end, function() end)
end
unavailable('coherent_sar', 'unavailable_no_operational_sar_scene_image_chain')
unavailable('lpi_enemy_rwr_effect', 'unavailable_no_qualified_outgoing_lpi_contract')
unavailable('link16_peer_delivery', 'unavailable_no_external_recipient_readback')
unavailable('link16_airtrack_transmit', 'unavailable_native_airtrack_classification_contract')
return M
