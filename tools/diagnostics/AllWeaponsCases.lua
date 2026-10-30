-- GPL-3.0-or-later. Reuses the convoy pilot against real mission shot events.
local M = { fields = {}, cases = {} }
local safe_inputs = {{16,10718,0}, {16,10717,0}, {16,10716,0}, {4,10806,0},
    {14,10620,0}, {14,10621,0}}
local function safe(ctx)
    local failure
    -- A single failed dispatch must not prevent the remaining trigger/arm/axis
    -- releases. The shared runner records cleanup failure and starts next case.
    for _, input in ipairs(safe_inputs) do
        local ok, reason = pcall(ctx.command, unpack(input))
        if not ok then failure = failure or reason end
    end
    if failure then error('weapon_cleanup_dispatch_failed: ' .. tostring(failure)) end
end
local keys = {
    epoch="F22_AG_NATIVE_SOURCE_EPOCH", track_valid="F22_AG_NATIVE_TRACK_VALID",
    association="F22_AG_NATIVE_TRACK_ASSOCIATION_VALID", live="F22_AG_DESIGNATION_LIVE",
    target_valid="F22_AG_DESIGNATION_VALID", track_id="F22_AG_NATIVE_TRACK_ID",
    track_time="F22_AG_NATIVE_TRACK_TIME", request="F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE",
    stores="F22_SMS_AVAILABLE", armed="MASTER_ARM", cursor_x="F22_AG_CURSOR_X",
    cursor_y="F22_AG_CURSOR_Y", count="F22_AG_GMT_COUNT", queries="F22_AG_GMT_QUERY_COUNT",
}
for _, name in pairs(keys) do M.fields[#M.fields + 1] = name end
for i = 1, 8 do
    for _, suffix in ipairs({ "TIME", "ASSOCIATION_VALID" }) do
        M.fields[#M.fields + 1] = "F22_AG_GMT_" .. i .. "_" .. suffix
    end
    for _, suffix in ipairs({ "VALID", "ALPHA", "X", "Y" }) do
        M.fields[#M.fields + 1] = "F22_AG_GMT_DISPLAY_" .. i .. "_" .. suffix
    end
end
local function sample(ctx, s)
    local value = { time = s.time, fresh_count = 0, candidate = 0, target_x = 0, target_y = 0 }
    for key, name in pairs(keys) do value[key] = s[name] end
    value.shots = tonumber(ctx.mission("return tostring(F22SuiteFixture.shots)"))
    assert(value.shots and value.shots >= 0, "shot observer unavailable")
    local best = math.huge
    for i = 1, 8 do
        local raw, display = "F22_AG_GMT_" .. i .. "_", "F22_AG_GMT_DISPLAY_" .. i .. "_"
        local age = s.time - s[raw .. "TIME"]
        if i <= value.count and s[raw .. "ASSOCIATION_VALID"] == 1 and age >= 0 and age <= 1 then
            value.fresh_count = value.fresh_count + 1
        end
        local x, y = s[display .. "X"], s[display .. "Y"]
        local distance = (x - value.cursor_x)^2 + (y - value.cursor_y)^2
        if s[display .. "VALID"] == 1 and s[display .. "ALPHA"] >= .9
            and math.abs(x) <= .8 and y >= -.68 and y <= .76 and distance < best then
            best, value.candidate, value.target_x, value.target_y = distance, 1, x, y
        end
    end
    return value
end
M.cases[1] = {
    id = "weapons.gbu39_gmt_release", timeout = 150,
    start = function(ctx)
        assert(ctx.mission("return F22SuiteFixture.activate('ground',true)") == "OK", "convoy fixture")
        assert(ctx.mission("F22SuiteFixture.shots=0; return 'OK'") == "OK")
        local Driver = dofile(lfs.writedir() .. "Scripts/F22ConvoyTest/ConvoyTestDriver.lua")
        ctx.data.pilot = Driver.new(ctx.command, function() end)
    end,
    step = function(ctx, s)
        local pilot = ctx.data.pilot
        pilot:tick(s.time, sample(ctx, s))
        if pilot.stage == "done" then
            return pilot.result == "PASS" and "PASS" or "FAIL", pilot.reason
        end
    end,
    cleanup = safe,
}
-- Sources: UFC_Controller.point_commit, Nav_Commands, Combat_Commands,
-- Weapon_System delivery_candidate/publish_target_status, and NativeWeapon gun telemetry.
for name in ('HUD_MODE F22_WEAPON_CATEGORY_COUNT F22_WEAPON_SUPPORTED '
    .. 'F22_GUN_AMMO_VALID F22_GUN_AMMO_COUNT F22_SMS_TARGET_VALID F22_SMS_TARGET_SOURCE '
    .. 'F22_SMS_TARGET_SEQUENCE F22_SMS_TARGET_N F22_SMS_TARGET_U F22_SMS_TARGET_E '
    .. 'F22_SMS_TARGET_GEO_VALID F22_SMS_QUANTITY F22_NAV_FIX_LAT F22_NAV_FIX_LON '
    .. 'F22_NAV_FIX_ALT_FT F22_NAV_FIX_GEO_VALID F22_NAV_EDIT_ACK_LAT F22_NAV_EDIT_ACK_LON '
    .. 'F22_NAV_EDIT_ACK_ALT_FT F22_NAV_DESIGNATED F22_NAV_TARGET_REQUEST_SEQUENCE '
    .. 'F22_NAV_TARGET_ACK_SEQUENCE F22_NAV_TARGET_N F22_NAV_TARGET_E '
    .. 'HUD_AG_TARGET_VALID HUD_AG_MARK_NORTH HUD_AG_MARK_EAST F22_UFC_SCRATCH '
    .. 'F22_AG_DELIVERY_TARGET_VALID F22_AG_DELIVERY_TARGET_SOURCE F22_AG_DELIVERY_TARGET_N '
    .. 'F22_AG_DELIVERY_TARGET_E F22_AG_SOLUTION_VALID F22_AG_SOLUTION_TIME '
    .. 'F22_AG_RELEASE_SEQUENCE F22_AG_RELEASE_INHIBIT_REASON F22_AG_GUIDANCE_CACHE_VALID '
    .. 'F22_RADAR_TRACK_COUNT F22_RADAR_SELECTED_VALID F22_RADAR_SELECTED_FRIENDLY '
    .. 'F22_RADAR_STT_VALID F22_RADAR_STT_TIME F22_RADAR_STT_SOURCE_ID '
    .. 'F22_RADAR_WEAPON_TARGET_ID F22_TWS_GUIDANCE_BACKEND_READY '
    .. 'F22_IR_SAMPLE_OWNER F22_IR_SAMPLE_SCHEMA F22_IR_SAMPLE_VALID F22_IR_SAMPLE_SEQUENCE '
    .. 'F22_IR_SAMPLE_TIME F22_IR_SAMPLE_STATION F22_IR_SAMPLE_GENERATION F22_IR_STATION '
    .. 'F22_IR_STORE_GENERATION F22_IR_AVAILABLE F22_IR_CAGED F22_IR_EXPOSED '
    .. 'F22_IR_RELEASE_REQUEST'):gmatch('%S+') do
    M.fields[#M.fields + 1] = name
end
local function finite(v) return type(v) == 'number' and v == v and math.abs(v) < 1e12 end
local function near(a, b, epsilon) return finite(a) and finite(b) and math.abs(a - b) <= epsilon end
local function count(ctx, kind)
    local value = tonumber(ctx.mission("return F22SuiteFixture.count('" .. kind .. "')"))
    if not finite(value) or value < 0 then return nil end
    return value
end
local function clean_ground(ctx)
    safe(ctx); ctx.press(8, 10842); ctx.press(4, 10988)
    ctx.press(14, 10609)
end
local function row(ctx, index) ctx.press(7, 3007 + index) end
local function digits(ctx, index, text, change_sign)
    row(ctx, index)
    if change_sign then row(ctx, 5) end
    for digit in text:gmatch('%d') do ctx.press(7, digit == '0' and 3027 or 3016 + tonumber(digit)) end
    row(ctx, index)
end
local function coordinate(value, latitude)
    local minutes = math.floor(math.abs(value) * 60000 + .5)
    local degrees = math.floor(minutes / 60000)
    local remainder = minutes % 60000
    return string.format(latitude and '%02d%05d' or '%03d%05d', degrees, remainder),
        (degrees + remainder / 60000) * (value < 0 and -1 or 1)
end
local function target(ctx)
    local text = ctx.mission('return F22SuiteFixture.target()')
    if type(text) ~= 'string' then return end
    local a, b, c = text:match('^([^,]+),([^,]+),([^,]+)$')
    local lat, lon, alt = tonumber(a), tonumber(b), tonumber(c)
    if not finite(lat) or not finite(lon) or not finite(alt) then return end
    if math.abs(lat) > 90 or math.abs(lon) > 180 or alt < -500 or alt > 15000 then return end
    local lat_text, lat_value = coordinate(lat, true)
    local lon_text, lon_value = coordinate(lon, false)
    return {lat = lat_value, lon = lon_value, alt = math.floor(alt / .3048 + .5),
        lat_text = lat_text, lon_text = lon_text}
end
local function phase(d, name, now) d.phase, d.since = name, now end
local function ground_start(ctx, s, stored)
    clean_ground(ctx); ctx.press(16, 10736); ctx.press(8, 11819)
    ctx.press(7, 11031); ctx.press(7, 11030)
    local d = ctx.data
    d.target, d.stored = target(ctx), stored
    d.shots, d.release = count(ctx, 'sdb'), s.F22_AG_RELEASE_SEQUENCE
    d.phase, d.since = 'entry_lat', s.time
    if not d.target or not d.shots then d.failure = 'fixture_coordinate_or_shot_observer_unavailable' end
end
local function entry_step(ctx, s)
    local d, t = ctx.data, ctx.data.target
    if s.time - d.since < .4 then return end
    if d.phase == 'entry_lat' then
        digits(ctx, 2, t.lat_text, (s.F22_NAV_FIX_LAT < 0) ~= (t.lat < 0))
        phase(d, 'verify_lat', s.time)
    elseif d.phase == 'verify_lat' and near(s.F22_NAV_EDIT_ACK_LAT, t.lat, 1e-7) then
        digits(ctx, 3, t.lon_text, (s.F22_NAV_FIX_LON < 0) ~= (t.lon < 0))
        phase(d, 'verify_lon', s.time)
    elseif d.phase == 'verify_lon' and near(s.F22_NAV_EDIT_ACK_LON, t.lon, 1e-7) then
        digits(ctx, 4, tostring(math.abs(t.alt)), (s.F22_NAV_FIX_ALT_FT < 0) ~= (t.alt < 0))
        phase(d, 'verify_alt', s.time)
    elseif d.phase == 'verify_alt' and near(s.F22_NAV_EDIT_ACK_ALT_FT, t.alt, .1)
        and s.F22_NAV_FIX_GEO_VALID == 1 and s.F22_UFC_SCRATCH == 'ENTERED' then
        d.request = s.F22_NAV_TARGET_REQUEST_SEQUENCE
        ctx.press(8, 10841); phase(d, 'designation', s.time)
    end
end
local function nav_target(s, d)
    return s.F22_NAV_DESIGNATED == 1 and s.HUD_AG_TARGET_VALID == 1
        and s.F22_NAV_TARGET_REQUEST_SEQUENCE > d.request
        and s.F22_NAV_TARGET_ACK_SEQUENCE == s.F22_NAV_TARGET_REQUEST_SEQUENCE
        and near(s.F22_NAV_FIX_LAT, d.target.lat, 1e-7) and near(s.F22_NAV_FIX_LON, d.target.lon, 1e-7)
        and near(s.HUD_AG_MARK_NORTH, s.F22_NAV_TARGET_N, 1)
        and near(s.HUD_AG_MARK_EAST, s.F22_NAV_TARGET_E, 1)
end
local function arm_baseline(ctx, s)
    local d = ctx.data
    if s.F22_SMS_AVAILABLE < 1 or s.F22_SMS_QUANTITY ~= 1 then
        return 'FAIL', 'fixture_missing_single_release_sdb_program'
    end
    d.stores = s.F22_SMS_AVAILABLE
    d.n, d.e = s.F22_SMS_TARGET_N, s.F22_SMS_TARGET_E
    ctx.command(16, 10718, 1); phase(d, 'safe_hold', s.time)
end
local function designation_step(ctx, s)
    local d = ctx.data
    if d.phase == 'designation' and nav_target(s, d) and s.F22_SMS_TARGET_VALID == 1 then
        if d.stored then ctx.press(4, 10987); phase(d, 'capture', s.time)
        else return arm_baseline(ctx, s) end
    elseif d.phase == 'capture' and s.F22_SMS_TARGET_SOURCE == 2 and s.F22_SMS_TARGET_VALID == 1 then
        d.n, d.e = s.F22_SMS_TARGET_N, s.F22_SMS_TARGET_E
        ctx.press(8, 10842); phase(d, 'clear_live', s.time)
    elseif d.phase == 'clear_live' and s.HUD_AG_TARGET_VALID == 0 and s.F22_NAV_DESIGNATED == 0
        and s.F22_SMS_TARGET_SOURCE == 2 and s.F22_SMS_TARGET_VALID == 1
        and near(s.F22_SMS_TARGET_N, d.n, 1) and near(s.F22_SMS_TARGET_E, d.e, 1) then
        return arm_baseline(ctx, s)
    end
end
local function released_sdb(d, s, shots)
    local expected = d.stored and 2 or 1
    if s.F22_AG_DELIVERY_TARGET_VALID == 1 and s.F22_AG_DELIVERY_TARGET_SOURCE == expected
        and near(s.F22_AG_DELIVERY_TARGET_N, d.n, 1) and near(s.F22_AG_DELIVERY_TARGET_E, d.e, 1) then
        d.correct_delivery = true
    end
    if shots > d.shots and s.F22_SMS_AVAILABLE < d.stores and s.F22_AG_RELEASE_SEQUENCE > d.release then
        if not d.correct_delivery then return 'FAIL', 'release_without_verified_target_source' end
        return 'PASS', d.stored and 'ufc_gps_stored_target_native_sdb_release'
            or 'ufc_waypoint_live_target_native_sdb_release'
    end
end
local function ground_release(ctx, s)
    local d, shots = ctx.data, count(ctx, 'sdb')
    if not shots then return 'FAIL', 'shot_observer_unavailable' end
    if d.phase == 'safe_hold' then
        if s.F22_SMS_AVAILABLE ~= d.stores or shots ~= d.shots then return 'FAIL', 'sdb_released_while_safe' end
        if s.time - d.since >= 1 then
            ctx.command(16, 10718, 0); ctx.command(4, 10806, 1); phase(d, 'armed', s.time)
        end
    elseif d.phase == 'armed' and s.MASTER_ARM == 1 then
        ctx.command(16, 10718, 1); phase(d, 'release', s.time)
    elseif d.phase == 'release' then return released_sdb(d, s, shots) end
end
local function ground_step(ctx, s)
    local d = ctx.data
    if d.failure then return 'FAIL', d.failure end
    if d.phase == 'entry_lat' or d.phase:find('verify_', 1, true) then return entry_step(ctx, s) end
    if d.phase == 'designation' or d.phase == 'capture' or d.phase == 'clear_live' then
        return designation_step(ctx, s)
    end
    return ground_release(ctx, s)
end
local function ground_case(name, stored)
    M.cases[#M.cases + 1] = {id = 'weapons.' .. name, timeout = 65,
        start = function(ctx, s) ground_start(ctx, s, stored) end,
        step = ground_step, cleanup = clean_ground}
end
ground_case('gbu39_waypoint_release', false)
ground_case('gbu39_gps_stored_release', true)

local function aa_start(ctx, s)
    safe(ctx); ctx.data.fixture = ctx.mission("return F22SuiteFixture.activate('air',true)")
    ctx.press(16, 10730); ctx.press(5, 11221); ctx.press(5, 11201)
    ctx.press(14, 10626); ctx.press(14, 10609); ctx.press(14, 10601)
    ctx.data.started, ctx.data.phase, ctx.data.since = s.time, 'search', s.time
    ctx.data.shots = count(ctx, 'aam')
end
local function aa_search(ctx, s)
    local d = ctx.data
    if d.phase == 'search' and s.F22_RADAR_TRACK_COUNT > 0 then
        ctx.press(14, 10618); phase(d, 'select', s.time)
    elseif d.phase == 'select' and s.time - d.since > .25 and s.F22_RADAR_SELECTED_VALID == 1 then
        if s.F22_RADAR_SELECTED_FRIENDLY == 1 then
            ctx.press(14, 10618); d.since = s.time
        else ctx.press(14, 10632); phase(d, 'lock', s.time) end
    elseif d.phase == 'lock' and s.F22_RADAR_STT_VALID == 1 and s.F22_RADAR_STT_TIME > d.started
        and s.time - s.F22_RADAR_STT_TIME <= .75 and s.F22_RADAR_WEAPON_TARGET_ID > 0
        and s.F22_TWS_GUIDANCE_BACKEND_READY == 1 and s.F22_WEAPON_CATEGORY_COUNT > 0 then
        d.stores = s.F22_WEAPON_CATEGORY_COUNT
        ctx.command(4, 10806, 1); phase(d, 'armed', s.time)
    end
end
M.cases[#M.cases + 1] = {id = 'weapons.aim120_native_release', timeout = 45, start = aa_start,
    step = function(ctx, s)
        local d = ctx.data
        if d.fixture ~= 'OK' or not d.shots then return 'FAIL', 'air_or_shot_fixture_unavailable' end
        if d.phase == 'armed' and s.MASTER_ARM == 1 and s.HUD_MODE == 2 then
            ctx.command(16, 10718, 1); phase(d, 'release', s.time)
        elseif d.phase == 'release' then
            local shots = count(ctx, 'aam')
            if not shots then return 'FAIL', 'shot_observer_unavailable' end
            if shots > d.shots and s.F22_WEAPON_CATEGORY_COUNT < d.stores then
                return 'PASS', 'native_air_target_aim120_shot_and_inventory_decrement'
            end
        else return aa_search(ctx, s) end
    end,
    cleanup = function(ctx) safe(ctx); ctx.press(14, 10609) end}

local function gun_safe(ctx, s, shots)
    local d = ctx.data
    if shots ~= d.shots or s.F22_GUN_AMMO_COUNT ~= d.ammo then return 'FAIL', 'gun_fired_while_safe' end
    if s.time - d.since > .5 then
        ctx.command(16, 10717, 0); ctx.command(16, 10716, 0)
        ctx.command(4, 10806, 1); phase(d, 'armed', s.time)
    end
end
M.cases[#M.cases + 1] = {id = 'weapons.gun_native_burst', timeout = 12,
    start = function(ctx, s)
        safe(ctx); ctx.press(16, 10728)
        ctx.data.shots, ctx.data.phase, ctx.data.since = count(ctx, 'gun'), 'ready', s.time
    end,
    step = function(ctx, s)
        local d, shots = ctx.data, count(ctx, 'gun')
        if not d.shots or not shots then return 'FAIL', 'gun_event_observer_unavailable' end
        if d.phase == 'ready' and s.HUD_MODE == 5 and s.F22_GUN_AMMO_VALID == 1 and s.F22_GUN_AMMO_COUNT > 0 then
            d.ammo = s.F22_GUN_AMMO_COUNT
            ctx.command(16, 10716, 1); ctx.command(16, 10717, 1); phase(d, 'safe', s.time)
        elseif d.phase == 'safe' then return gun_safe(ctx, s, shots)
        elseif d.phase == 'armed' and s.MASTER_ARM == 1 then
            ctx.command(16, 10716, 1); ctx.command(16, 10717, 1); phase(d, 'burst', s.time)
        elseif d.phase == 'burst' and shots > d.shots and s.F22_GUN_AMMO_VALID == 1
            and s.F22_GUN_AMMO_COUNT < d.ammo then
            safe(ctx); return 'PASS', 'native_gun_event_and_ammunition_decrement'
        end
    end, cleanup = safe}

local function ir_sample(s)
    return s.F22_IR_SAMPLE_OWNER == 1 and s.F22_IR_SAMPLE_SCHEMA == 1 and s.F22_IR_SAMPLE_VALID == 1
        and s.F22_IR_SAMPLE_SEQUENCE > 0 and s.F22_IR_SAMPLE_SEQUENCE % 2 == 0
        and s.F22_IR_SAMPLE_STATION == s.F22_IR_STATION
        and s.F22_IR_SAMPLE_GENERATION == s.F22_IR_STORE_GENERATION
        and s.F22_IR_SAMPLE_GENERATION > 0 and s.time - s.F22_IR_SAMPLE_TIME >= -.01
        and s.time - s.F22_IR_SAMPLE_TIME <= .25
end
local function prepare_ir(ctx, s)
    local d = ctx.data
    if d.phase == 'ready' and s.HUD_MODE == 3 and s.MASTER_ARM == 0
        and s.F22_IR_EXPOSED == 0 and s.F22_WEAPON_CATEGORY_COUNT > 0 then
        if s.F22_IR_CAGED ~= 1 then ctx.press(4, 10805); return end
        d.stores = s.F22_WEAPON_CATEGORY_COUNT
        ctx.command(4, 10806, 1); phase(d, 'prepare', s.time)
    elseif d.phase == 'prepare' and s.F22_IR_EXPOSED == 1 and ir_sample(s)
        and s.F22_IR_AVAILABLE == 1 and s.F22_IR_SAMPLE_TIME > d.since then
        d.observed = s.F22_IR_SAMPLE_TIME
        ctx.press(4, 10805); phase(d, 'uncage', s.time)
    end
end
M.cases[#M.cases + 1] = {id = 'weapons.aim9_native_seeker_preparation', timeout = 18,
    start = function(ctx, s)
        safe(ctx); ctx.press(16, 10729)
        ctx.data.shots, ctx.data.phase, ctx.data.since = count(ctx, 'aam'), 'ready', s.time
    end,
    step = function(ctx, s)
        local d, shots = ctx.data, count(ctx, 'aam')
        if not shots or not d.shots then return 'FAIL', 'aam_event_observer_unavailable' end
        if shots ~= d.shots or s.F22_IR_RELEASE_REQUEST ~= 0 then
            return 'FAIL', 'seeker_preparation_requested_release'
        end
        if d.phase == 'uncage' and s.F22_IR_CAGED == 0 and ir_sample(s)
            and s.F22_IR_AVAILABLE == 1 and s.F22_IR_SAMPLE_TIME > d.observed then
            ctx.command(4, 10806, 0); phase(d, 'withdraw', s.time)
        elseif d.phase == 'withdraw' and s.MASTER_ARM == 0 and s.F22_IR_EXPOSED == 0
            and s.F22_IR_AVAILABLE == 0 and s.F22_WEAPON_CATEGORY_COUNT == d.stores then
            return 'PASS', 'native_srm_bay_preparation_uncage_and_safe_withdrawal_no_launch_claim'
        else return prepare_ir(ctx, s) end
    end, cleanup = safe}
return M
