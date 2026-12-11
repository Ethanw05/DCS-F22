-- GPL-3.0-or-later. Owns active navigation, route drafts and recovery transitions.
local dev, base = GetSelf(), get_base_data()
dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")
local guidance = dofile(LockOn_Options.script_path .. "Systems/Nav_Guidance.lua")
local radio = dofile(LockOn_Options.script_path .. "Systems/Radio_Navigation.lua")
local nav = dofile(LockOn_Options.script_path .. "Systems/Nav_Computer.lua")
local commands = dofile(LockOn_Options.script_path .. "Systems/Nav_Commands.lua")
local Airfields=dofile(LockOn_Options.script_path..'Systems/Airfield_Navigation.lua')
local airfields=Airfields.new()
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local geom = dofile(LockOn_Options.script_path .. "Systems/NavGeometry.lua")
local target_snapshot = dofile(LockOn_Options.script_path .. "Systems/AG_Target_Snapshot.lua")
local entry_format = dofile(LockOn_Options.script_path .. "Systems/Nav_Entry.lua")
local project = dofile(LockOn_Options.script_path .. "Systems/HUD_Designation_Projection.lua").new(
    dofile(LockOn_Options.script_path .. "HUD/glass.lua"),
    dofile(LockOn_Options.script_path .. "HUD/geometry.lua")
)
make_default_activity(0.05)
local handles = {}
local function get(k)
    if not handles[k] then
        handles[k] = get_param_handle(k)
    end
    return handles[k]:get()
end

local function set(k, v)
    if not handles[k] then
        handles[k] = get_param_handle(k)
    end
    handles[k]:set(v)
end
local received = dofile(LockOn_Options.script_path .. "Systems/Radio_Snapshot.lua").new(get)
local kinematics = dofile(LockOn_Options.script_path .. "Systems/Navigation_Kinematics.lua").new(get)
local gps_observation = dofile(LockOn_Options.script_path .. "Systems/GPS_Observation.lua").new()
local request_sequence = 0
local function designation_status(code, text)
    set("F22_NAV_DESIGNATE_STATUS", code)
    set("F22_NAV_DESIGNATE_STATUS_TEXT", text)
end
-- Allocate every shared handle during device construction, before the three
-- LCD indicator Lua states bind them concurrently. Lazy first creation from
-- multiple indicators can race the common native parameter registry.
for _, key in ipairs({
    "MAIN_POWER",
    "HUD_GS_VALID",
    "HUD_GS_MPS",
    "HUD_WP_VALID",
    "HUD_WP_INDEX",
    "HUD_WP_RANGE_NM",
    "HUD_WP_BRG_VALID",
    "HUD_WP_BEARING_DEG",
    "HUD_WP_INFO",
    "HUD_WP_TTG_TEXT",
    "HUD_WP_TTG_VALID",
    "HUD_WP_AZ_RAD",
    "HUD_WP_EL_RAD",
    "HUD_WP_X",
    "HUD_WP_Y",
    "HUD_WP_CUE_VALID",
    "HUD_WP_OFFSCREEN",
    "HUD_WP_ARROW_X",
    "HUD_WP_ARROW_Y",
    "HUD_WP_ARROW_ROT",
    "F22_NAV_VALID",
    "F22_NAV_AUTO",
    "F22_NAV_AUTO_TEXT",
    "F22_NAV_SCALE_NM",
    "F22_NAV_ROUTE_COUNT",
    "F22_NAV_SEQUENCE_VISIBLE",
    "F22_NAV_COMPASS_ROT",
    "F22_NAV_HEADING_TEXT",
    "F22_NAV_BRG_ROT",
    "F22_NAV_STATUS_TEXT",
    "F22_NAV_FIX_TEXT",
    "F22_NAV_BRG_TEXT",
    "F22_NAV_DIST_TEXT",
    "F22_NAV_ALT_TEXT",
    "F22_NAV_TTG_TEXT",
    "F22_NAV_COURSE_TEXT",
    "F22_NAV_XTK_TEXT",
    "F22_NAV_OWN_VALID",
    "F22_NAV_OWN_N",
    "F22_NAV_OWN_E",
    "F22_NAV_SEQUENCE_COUNT",
    "F22_NAV_AUTO_HOLD",
    "HUD_LANDING_CONFIG",
    "HUD_ILS_DISPLAY_ENABLE",
    "HUD_ILS_FD_VALID", "HUD_ILS_FD_VERTICAL", "HUD_ILS_FD_X", "HUD_ILS_FD_Y",
    "F22_APPROACH_FD_TEXT", "F22_NAV_SUPPORT_TEXT", "F22_NAV_COURSE_SET",
    "F22_APP_RUNWAY_VALID", "F22_APP_RUNWAY_COURSE_TRUE", "F22_APP_RWY_DRAW",
    "F22_APP_RWY_X1", "F22_APP_RWY_Y1", "F22_APP_RWY_X2", "F22_APP_RWY_Y2",
    "F22_NAV_TRACK_ROT", "F22_NAV_TRACK_VALID",
    "F22_NAV_FIX_LAT",
    "F22_NAV_FIX_LON",
    "F22_NAV_FIX_GEO_VALID",
    "F22_NAV_FIX_ALT_FT",
    "F22_NAV_EDIT_STATUS",
    "F22_NAV_EDIT_ID",
    "F22_NAV_EDIT_LAT",
    "F22_NAV_EDIT_LON",
    "F22_NAV_EDIT_ALT_FT",
    "F22_TCN_TUNE_TEXT",
    "F22_ILS_TUNE_TEXT",
    "F22_NAV_SOURCE_TEXT",
    "F22_INS_STATUS_TEXT",
    "F22_AP_STATUS_TEXT",
    "F22_INS_ESTIMATE_VALID",
    "F22_INS_POSITION_UNCERTAINTY_M",
    "F22_INS_HEADING_UNCERTAINTY_DEG",
    "F22_INS_COASTING",
    "F22_NAV_GUIDANCE_VALID",
    "F22_NAV_STEER_VALID",
    "F22_NAV_STEER_TRACK",
    "F22_NAV_STEER_STAMP",
    "F22_NAV_SOURCE",
    "F22_NAV_DISPLAY_VALID",
    "HUD_ILS_LOC_VALID",
    "HUD_ILS_GS_VALID",
    "HUD_ILS_LOC",
    "HUD_ILS_GS",
    "F22_NAV_DESIGNATE_STATUS",
    "F22_NAV_DESIGNATE_STATUS_TEXT",
    "F22_NAV_DESIGNATION_ACTIVE",
    "F22_NAV_DESIGNATION_ELEV_TEXT", "F22_NAV_DESG_TEXT", "F22_NAV_MARK_SAVE_TEXT",
    "F22_NAV_TARGET_REQUEST_SEQUENCE",
    "F22_NAV_TARGET_REQUEST_VALID",
    "F22_NAV_TARGET_REQUEST_U",
    "F22_NAV_TARGET_REQUEST_ELEV_VALID",
    "F22_NAV_TARGET_REQUEST_N",
    "F22_NAV_TARGET_REQUEST_E",
    "F22_NAV_TARGET_ACK_SEQUENCE",
    "F22_NAV_TARGET_ACK_TARGET_SEQUENCE",
    "F22_NAV_TARGET_RESULT",
    "HUD_NAV_TARGET_LABEL",
    "F22_NAV_DESIGNATED", "F22_NAV_ILS_OVERLAY", "F22_NAV_ROUTE_WPT_ID",
    "F22_NAV_WPT_OPTION",
    "F22_NAV_LEG_COURSE_DEG",
    "F22_NAV_LEG_COURSE_VALID",
    "HUD_NAV_STEER_VALID",
    "HUD_NAV_STEER_ERROR",
    "HUD_NAV_BUG_LABEL",
    "HUD_NAV_BUG_VALID",
    "HUD_NAV_BUG_DEG",
    "HUD_NAV_BUG_EDGE",
    "HUD_HDG_BUG_VALID",
    "HUD_HDG_BUG_DEG",
    "HUD_HEADING_REFERENCE",
    "F22_NAV_HDG_BUG_ROT",
    "F22_NAV_CDI_VALID",
    "F22_NAV_CDI",
    "F22_NAV_COURSE_ROT",
    "F22_NAV_TO_FROM",
    "F22_NAV_TCN_BRG_AVAILABLE",
    "F22_NAV_TCN_RANGE_AVAILABLE",
    "F22_TCN_MODE",
    "F22_NAV_ILS_LOC_AVAILABLE",
    "F22_NAV_ILS_GS_AVAILABLE",
    "F22_NAV_COMPASS_VALID",
    "F22_TCN_BRG_VALID",
    "F22_TCN_RANGE_VALID",
    "F22_TCN_BRG_MAG",
    "F22_TCN_RANGE_M",
    "F22_ILS_LOC_VALID",
    "F22_ILS_GS_VALID",
    "F22_ILS_LOC",
    "F22_ILS_GS",
    "F22_MAG_VALID",
    "F22_MAG_DECL",
    "F22_RADIONAV_AVAILABLE",
    "F22_RADIONAV_REASON",
}) do
    handles[key] = get_param_handle(key)
end
-- Native text controllers bind parameter type during concurrent indicator startup.
for _, key in ipairs({
    "HUD_WP_INFO",
    "F22_APPROACH_FD_TEXT", "F22_NAV_SUPPORT_TEXT",
    "F22_APP_FIELD_TEXT", "F22_APP_RUNWAY_TEXT", "F22_APP_RUNWAY_DETAILS",
    "F22_APP_ELEV_TEXT", "F22_APP_RANGE_TEXT", "F22_APP_XTK_TEXT",
    "HUD_WP_TTG_TEXT",
    "F22_NAV_AUTO_TEXT",
    "F22_NAV_HEADING_TEXT",
    "F22_NAV_STATUS_TEXT",
    "F22_NAV_FIX_TEXT",
    "F22_NAV_BRG_TEXT",
    "F22_NAV_DIST_TEXT",
    "F22_NAV_ALT_TEXT",
    "F22_NAV_TTG_TEXT",
    "F22_NAV_COURSE_TEXT",
    "F22_NAV_XTK_TEXT",
    "F22_NAV_TO_FROM",
    "HUD_NAV_BUG_LABEL",
    "HUD_HEADING_REFERENCE",
    "F22_NAV_SOURCE_TEXT",
    "F22_INS_STATUS_TEXT",
    "F22_AP_STATUS_TEXT",
    "HUD_NAV_TARGET_LABEL",
    "F22_NAV_WPT_OPTION",
    "F22_TCN_TUNE_TEXT",
    "F22_ILS_TUNE_TEXT",
    "F22_NAV_CRS_TEXT",
    "F22_NAV_EDIT_STATUS",
    "F22_NAV_DESIGNATE_STATUS_TEXT",
    "F22_NAV_DESIGNATION_ELEV_TEXT",
    "F22_NAV_CDI_SCALE_TEXT",
    "F22_ILS_GS_TEXT",
}) do
    set(key, "")
end
for _, key in ipairs({
    "F22_NAV_FIX_LAT_TEXT",
    "F22_NAV_FIX_LON_TEXT",
    "F22_NAV_FIX_ELEV_TEXT",
    "F22_NAV_POINT_NAME_TEXT",
    "F22_NAV_TCN_BRG_TEXT",
    "F22_NAV_TCN_DIST_TEXT",
}) do
    set(key, "--")
end
for i = 1, nav.slots do
    for _, suffix in ipairs({ "VALID", "X", "Y", "ID", "ACTIVE" }) do
        local k = string.format("F22_NAV_PT_%02d_", i) .. suffix
        handles[k] = get_param_handle(k)
    end
    for _, suffix in ipairs({ "VALID", "X1", "Y1", "X2", "Y2", "ACTIVE" }) do
        local k = string.format("F22_NAV_LEG_%02d_", i) .. suffix
        handles[k] = get_param_handle(k)
    end
end
-- Remaining nav_page bindings that publishers create lazily (terrain, maneuver, procedure).
for _, key in ipairs({ "F22_NAV_TERRAIN_VALID", "F22_NAV_TERRAIN_ROT", "F22_NAV_STEER_ROT", "F22_NAV_OWN_ROT",
    "F22_MANEUVER_KIND", "F22_PROCEDURE_ACTIVE" }) do
    handles[key] = get_param_handle(key)
end
for i = 1, dofile(LockOn_Options.script_path .. "Systems/Nav_Terrain.lua").slots do
    for _, suffix in ipairs({ "X", "Y", "LEVEL" }) do
        local k = string.format("F22_NAV_TERRAIN_%02d_", i) .. suffix
        handles[k] = get_param_handle(k)
    end
end
local computer = nav.new({})
local Plans = dofile(LockOn_Options.script_path..'Systems/Flight_Plans.lua')
local Procedure = dofile(LockOn_Options.script_path..'Systems/Approach_Plan.lua')
local Timer = dofile(LockOn_Options.script_path..'Systems/Navigation_Timer.lua')
local plans, procedure, timer = Plans.new(computer), Procedure.new(), Timer.new()
local map_orientation = 0
local Maneuver=dofile(LockOn_Options.script_path..'Systems/Nav_Maneuver.lua')
local maneuver=Maneuver.new()
local arc_channel,arc_band
local TerrainMap=dofile(LockOn_Options.script_path..'Systems/Nav_Terrain.lua')
local terrain_map=TerrainMap.new()
local Storage=dofile(LockOn_Options.script_path..'Systems/Nav_Storage.lua')
local storage=Storage.new()
local function stored_procedure(plan)
    local result=Procedure.new()
    for k,v in pairs(plan.approach_spec or {})do if k=='iaf' or k=='faf' or k=='map' then result[k]=v end end
    return result
end
local performance=dofile(LockOn_Options.script_path..'Systems/Landing_Performance.lua').new(get,set)
for _,key in ipairs({'PLAN_ACTIVE_TEXT','PLAN_PREVIEW_TEXT','PLAN_FIX_TEXT','PLAN_ALT_TEXT',
    'PLAN_PREVIEW_NAME','PLAN_PROCEDURE_TEXT','PLAN_PROCEDURE_ALT_TEXT','LDG_MARGIN_TEXT',
    'DEST_FIELD_TEXT','DEST_RUNWAY_TEXT','DEST_DETAILS','DEST_ELEV_TEXT',
    'PLAN_REVIEW_1','PLAN_REVIEW_2','PLAN_REVIEW_3','PLAN_REVIEW_4','PLAN_REVIEW_5',
    'PROCEDURE_TEXT','PROCEDURE_ALT_TEXT','NAV_TIMER_TEXT','NAV_MAP_TEXT','NAV_LOCAL_TIME_TEXT','ILS_MARKER_TEXT','MANEUVER_TEXT',
    'LDG_PERF_TEXT','LDG_SPEED_TEXT','LDG_WIND_TEXT','APP_ILS_DATABASE','APP_TCN_DATABASE','NAV_STORAGE_TEXT'})do
    set('F22_'..key,'')
end
local terrain
local mission = dofile(LockOn_Options.script_path .. "Systems/Mission_Data.lua").new()
local Marks = dofile(LockOn_Options.script_path .. "Systems/Nav_Marks_Time.lua")
local extras = Marks.new()
local mark_navigation = nav.new({})
local mark_active = false
local recovery_navigation, waypoint_designation
local list_index,home, fuel_sample, burn_rate
local nav_focus=dofile(LockOn_Options.script_path .. "Systems/Sensor_Control.lua").nav_focus
local cursor={x=0,y=0,dx=0,dy=0}
local active_candidate
local function cursor_focus()
    local focus,mode=nav_focus(get),get("HUD_MODE")
    if cursor.focus~=focus or cursor.mode~=mode then
        cursor.focus,cursor.mode=focus,mode
        cursor.x,cursor.y,cursor.dx,cursor.dy=0,0,0,0
        cursor.candidate=nil
        active_candidate=nil
    end
    return focus
end
local function active_computer()
    return recovery_navigation or (mark_active and mark_navigation or computer)
end

local function active_waypoint()
    local selected = active_computer()
    return selected.route[selected.selected]
end
local extra_outputs = {
    "MARK_SLOT",
    "MARK_COUNT",
    "MARK_SEQUENCE",
    "MARK_ACTIVE",
    "MARK_RESULT",
    "CLOCK_INPUT",
    "ARRIVAL_INPUT",
    "ARRIVAL_DAY",
    "TIMING_DESTINATION",
    "TIMING_VALID",
    "TIMING_RGS_KTS",
    "ROUTE_SELECTED",
    "ARRIVED",
}
for _, key in ipairs(extra_outputs) do
    get("F22_NAV_" .. key)
end
for _, key in ipairs({
    "MARK_TEXT",
    "MARK_LAT_TEXT",
    "MARK_LON_TEXT",
    "MARK_ALT_TEXT",
    "CLOCK_TEXT",
    "ARRIVAL_TEXT",
    "TIMING_TEXT",
    "TIMING_DEST_TEXT",
}) do
    set("F22_NAV_" .. key, "--")
end

local Publication = dofile(LockOn_Options.script_path .. "Systems/Nav_Publication.lua")
local publication = Publication.new(get, set)
local function select_source(source)
    if not nav.finite(source) or source%1~=0 or source<0 or source>3 then return false end
    -- Receivers retain their tuning. Only this owner changes which solution flies
    -- the aircraft; a source change must not leave hidden maneuver steering alive.
    if maneuver.kind==1 and source~=0 or maneuver.kind==2 and source~=1 then maneuver:cancel() end
    if source==3 then procedure:cancel();computer.automatic=false end
    if source==get('F22_NAV_SOURCE') then return true,source end
    if source==2 and get('F22_NAV_SOURCE')~=2 then
        set('F22_RECOVERY_GO_AROUND',0)
        dispatch_action(devices.FLIGHT_GUIDANCE,11037,1)
    end
    set('F22_NAV_SOURCE',source)
    set('F22_NAV_SOURCE_TEXT',source==2 and (get('F22_ILS_SUPPORT_SOURCE')==0 and 'ILS/NAV' or 'ILS/TCN')
        or ({'WPT','TCN','ILS','---'})[source+1])
    for _,key in ipairs({'F22_NAV_STEER_VALID','HUD_NAV_STEER_VALID','HUD_NAV_BUG_VALID',
        'F22_NAV_CDI_VALID','HUD_ILS_FD_VALID','HUD_ILS_FD_VERTICAL'}) do set(key,0) end
    publication.publish()
    return true,source
end
set("F22_MISSION_DATA_STATUS", "")
set("F22_NAV_POINT_LABEL", "WYPT --")
get("F22_MISSION_ROUTE_GENERATION")
local function cancel_waypoint_request()
    waypoint_designation = nil
    set("F22_NAV_TARGET_REQUEST_VALID", 0)
    designation_status(0, "")
end
local Ins = dofile(LockOn_Options.script_path .. "Systems/INS_Model.lua")
local References = dofile(LockOn_Options.script_path .. "Systems/Gins_References.lua")
local estimates = { Ins.new(), Ins.new() }
local estimate = estimates[1]
local nav_reference, hud_reference = References.reader(get, "NAV"), References.reader(get, "HUD")
local channel_references = { References.reader(get, "1"), References.reader(get, "2") }
local channel_quality = {}
for index = 1, 2 do
    local prefix = "F22_GINS_" .. index .. "_"
    channel_quality[index] =
        { valid = prefix .. "ESTIMATE_VALID", error = prefix .. "UNCERTAINTY_M", age = prefix .. "FIX_AGE" }
    for _, key in pairs(channel_quality[index]) do
        get(key)
    end
end

local function quality(available)
    local valid = available ~= false and estimate.valid
    set("F22_INS_ESTIMATE_VALID", valid and 1 or 0)
    set("F22_INS_POSITION_UNCERTAINTY_M", estimate.error)
    set("F22_INS_HEADING_UNCERTAINTY_DEG", estimate.heading_error)
    set("F22_INS_COASTING", valid and not estimate.aiding and 1 or 0)
end
for _, key in ipairs({
    "F22_NAV_HEADING_VALID",
    "F22_NAV_ATTITUDE_VALID",
    "F22_NAV_REFERENCE_STAMP",
    "F22_GPS_OBSERVATION_VALID",
    "F22_GPS_OBSERVATION_TIME",
    "F22_GPS_OBSERVATION_AGE",
    "F22_INS_LAST_FIX_AGE",
    "F22_GPS_FAILURE",
}) do
    get(key)
end
local own_frame, estimate_input, host_frame = {}, {}, {}
local function reference_estimates(input)
    nav_reference:update()
    hud_reference:update()
    for index = 1, 2 do
        local reference = channel_references[index]:update()
        input.powered = reference.valid and reference.values.POWER == 1
        input.aligned = reference.valid and reference.values.POSITION_READY == 1
        input.generation = reference.valid and reference.currentness.generation or nil
        input.velocity_valid = kinematics.valid and kinematics.generation == input.generation
        estimates[index]:update(input)
        local value = estimates[index]
        local valid = reference.valid and reference.values.POSITION_READY == 1 and value.valid
        set(channel_quality[index].valid, valid and 1 or 0)
        set(channel_quality[index].error, value.error)
        local age = value.last_positive_fix
                and nav.finite(input.now)
                and math.max(0, input.now - value.last_positive_fix)
            or -1
        set(channel_quality[index].age, age)
    end
    if not nav_reference.valid then
        return
    end
    estimate = estimates[nav_reference.values.SOURCE]
    local healthy = nav_reference.valid and nav_reference.values.POSITION_READY == 1
    if healthy and estimate.valid then
        return estimate.n, estimate.e, estimate.alt
    end
end

local function host_observations()
    local ok, n, a, e = pcall(base.getSelfCoordinates)
    host_frame.position_valid = ok and nav.finite(n) and nav.finite(a) and nav.finite(e)
    if host_frame.position_valid then
        host_frame.n, host_frame.e, host_frame.alt = n, e, a
    else
        host_frame.n, host_frame.e, host_frame.alt = nil, nil, nil
    end
    return host_frame
end

local function estimate_observations(clock, observed)
    local input = estimate_input
    local observation = gps_observation:update(kinematics.physical, clock,
        observed.position_valid, get("MAIN_POWER") > 0.5, get("F22_GPS_FAILURE") >= 0.5)
    local gps = observation.valid
    set("F22_GPS_OBSERVATION_TIME", observation.time)
    set("F22_GPS_OBSERVATION_VALID", gps and 1 or 0)
    set("F22_GPS_OBSERVATION_AGE", observation.age)
    input.now = clock
    input.aided = get("F22_GPS_AID") > 0.5 and gps
    input.n, input.e, input.alt = observed.n, observed.e, observed.alt
    input.velocity_valid = kinematics.valid
    input.vn, input.ve, input.vu = kinematics.vn, kinematics.ve, kinematics.vu
end

local function navigation_reference()
    local heading_valid = nav_reference.valid and nav_reference.values.HEADING_VALID == 1
    local attitude_valid = nav_reference.valid and nav_reference.values.ATTITUDE_VALID == 1
    own_frame.pitch, own_frame.roll = 0, 0
    own_frame.heading = nil
    if heading_valid then
        own_frame.heading = nav_reference.values.HEADING
    end
    if attitude_valid then
        own_frame.pitch, own_frame.roll = nav_reference.values.PITCH, nav_reference.values.ROLL
    end
    own_frame.attitude_valid = attitude_valid
    set("F22_NAV_HEADING_VALID", heading_valid and 1 or 0)
    set("F22_NAV_ATTITUDE_VALID", attitude_valid and 1 or 0)
    return heading_valid
end

local function hud_projection_reference()
    own_frame.hud_attitude_valid = hud_reference.valid
        and hud_reference.values.ATTITUDE_VALID == 1
        and hud_reference.values.HEADING_VALID == 1
    if own_frame.hud_attitude_valid then
        own_frame.hud_heading = hud_reference.values.HEADING
        own_frame.hud_pitch, own_frame.hud_roll = hud_reference.values.PITCH, hud_reference.values.ROLL
    else
        own_frame.hud_heading, own_frame.hud_pitch, own_frame.hud_roll = 0, 0, 0
    end
end

local function ground_speed()
    local input = estimate_input
    if kinematics.valid and nav_reference.valid and kinematics.generation == nav_reference.currentness.generation
        and nav.finite(input.vn) and nav.finite(input.ve) then
        return math.sqrt(input.vn * input.vn + input.ve * input.ve)
    end
end

local publish_position = dofile(LockOn_Options.script_path .. "Systems/Nav_Position.lua").new(set)
local last_own -- Last update()'s sample; commands reuse it instead of resampling.
local function ownship()
    kinematics:update()
    local clock = get("F22_AP_CLOCK")
    local observed = host_observations()
    estimate_observations(clock, observed)
    local n, e, a = reference_estimates(estimate_input)
    local reference_ready = nav_reference.valid and nav_reference.values.POSITION_READY == 1
    quality(reference_ready)
    set("F22_NAV_REFERENCE_STAMP", clock)
    local age = -1
    if reference_ready and estimate.valid and estimate.last_positive_fix and nav.finite(clock) then
        age = math.max(0, clock - estimate.last_positive_fix)
    end
    set("F22_INS_LAST_FIX_AGE", age)
    own_frame.x, own_frame.y, own_frame.alt = n, e, a
    own_frame.position_valid = n ~= nil
    local heading_valid = navigation_reference()
    hud_projection_reference()
    own_frame.gs = ground_speed()
    own_frame.track = own_frame.gs and kinematics.track or nil
    own_frame.vu = kinematics.valid and kinematics.vu or nil
    own_frame.stamp = nav_reference.stamp
    own_frame.generation = nav_reference.valid and nav_reference.currentness.generation or nil
    publish_position(own_frame, own_frame.position_valid and heading_valid,
        type(get_model_time) == "function" and get_model_time() or nil, own_frame.generation)
    if n then
        set("F22_NAV_OWN_N", n)
        set("F22_NAV_OWN_E", e)
    end
    set("F22_NAV_OWN_VALID", n and 1 or 0)
    if heading_valid then
        return own_frame
    end
end

local function height(n, e)
    if not terrain or type(terrain.GetHeight) ~= "function" then
        return
    end
    local ok, h = pcall(terrain.GetHeight, n, e)
    if ok and nav.finite(h) then
        return h
    end
end

local function load_route()
    local ok, route = false, nil
    if type(get_mission_route) == "function" then
        ok, route = pcall(get_mission_route)
    end
    if not ok then
        set("F22_MISSION_DATA_STATUS", "ROUTE UNAVAILABLE")
        return false
    end
    route = type(route) == "table" and (route.points or route.route or route) or route
    local accepted, partition = mission:replace("route", {
        schema = 1,
        source = "HOST MISSION ROUTE",
        date = "UNSPECIFIED",
        items = route,
    })
    if not accepted then
        set("F22_MISSION_DATA_STATUS", partition)
        return false
    end
    computer = nav.new(partition.items, height)
    plans,procedure=Plans.new(computer),Procedure.new()
    maneuver=Maneuver.new()
    cancel_waypoint_request()
    mark_active, recovery_navigation, list_index, active_candidate = false, nil, nil, nil
    extras.destination = 0
    extras.arrival = nil
    set("F22_ENTRY_NAV_ACTIVE", 0)
    set("F22_MISSION_ROUTE_GENERATION", partition.generation)
    set("F22_MISSION_DATA_STATUS", "ROUTE LOADED")
    return true
end

local function clear()
    set("F22_NAV_FIX_LAT_TEXT", "--")
    set("F22_NAV_FIX_LON_TEXT", "--")
    set("F22_NAV_FIX_ELEV_TEXT", "--")
    set("F22_NAV_POINT_NAME_TEXT", "--")
    set("F22_NAV_POINT_LABEL", "WYPT --")
    for _, n in ipairs({
        "F22_NAV_FIX_GEO_VALID",
        "HUD_WP_VALID",
        "HUD_WP_CUE_VALID",
        "HUD_WP_OFFSCREEN",
        "HUD_WP_BRG_VALID",
        "HUD_WP_TTG_VALID",
        "F22_NAV_VALID",
    }) do
        set(n, 0)
    end
    set("F22_NAV_WPT_OPTION", "WYPT")
    set("F22_NAV_DESIGNATED", 0)
    set("F22_NAV_LEG_COURSE_VALID", 0)
    set("HUD_WP_INFO", "STPT --")
    set("HUD_WP_TTG_TEXT", "--:--:--")
    for _, n in ipairs({ "HUD_WP_INDEX", "HUD_WP_RANGE_NM", "HUD_WP_BEARING_DEG" }) do
        set(n, 0)
    end
    for _, key in ipairs({ "STATUS", "FIX", "DIST", "ALT", "TTG", "COURSE", "XTK" }) do
        set(
            "F22_NAV_" .. key .. "_TEXT",
            key == "STATUS" and (#computer.route == 0 and "NO ROUTE" or "NAV DATA UNAVAILABLE") or "--"
        )
    end
    for i = 1, nav.slots do
        set(string.format("F22_NAV_PT_%02d_VALID", i), 0)
        set(string.format("F22_NAV_LEG_%02d_VALID", i), 0)
        set(string.format("F22_NAV_ROUTE_%02d_VALID", i), 0)
    end
end

function post_initialize()
    gps_observation:reset()
    last_own = nil
    computer = nav.new({})
    plans,procedure,timer=Plans.new(computer),Procedure.new(),Timer.new()
    set('F22_NAV_SOURCE',0)
    set('F22_NAV_SOURCE_TEXT','WPT')
    set('F22_ILS_SUPPORT_SOURCE',1)
    set('F22_RECOVERY_GO_AROUND',0)
    map_orientation=0
    mission = dofile(LockOn_Options.script_path .. "Systems/Mission_Data.lua").new()
    publication = Publication.new(get, set)
    set("F22_ENTRY_NAV_ACTIVE", 0)
    set("F22_MISSION_ROUTE_GENERATION", 0)
    set("F22_NAV_SEQUENCE_VISIBLE", 1)
    set("F22_NAV_OWN_VALID", 0)
    set("F22_NAV_HEADING_VALID", 0)
    set("F22_NAV_ATTITUDE_VALID", 0)
    set("F22_NAV_STEER_VALID", 0)
    set("F22_INS_LAST_FIX_AGE", -1)
    set("F22_GPS_OBSERVATION_TIME", -1)
    set("F22_GPS_OBSERVATION_AGE", -1)
    set("F22_GPS_OBSERVATION_VALID", 0)
    set("F22_NAV_DESIGNATION_ACTIVE", 0)
    set("F22_NAV_DESIGNATION_ELEV_TEXT", "")
    extras = Marks.new()
    mark_navigation = nav.new({})
    mark_active, recovery_navigation, waypoint_designation = false, nil, nil
    list_index, home, fuel_sample, burn_rate = nil, nil, nil, nil
    cursor={x=0,y=0,dx=0,dy=0}
    active_candidate=nil
    set("F22_NAV_ILS_OVERLAY", 0)
    request_sequence = 0
    set("F22_NAV_TARGET_REQUEST_SEQUENCE", 0)
    set("F22_NAV_TARGET_REQUEST_VALID", 0)
    designation_status(0, "")
    estimates = { Ins.new(), Ins.new() }
    estimate = estimates[1]
    quality()
    local ok, t = pcall(require, "terrain")
    if ok and type(t) == "table" then
        terrain = t
    end
    airfields=Airfields.new(terrain)
    terrain_map=TerrainMap.new(terrain)
    storage=Storage.new(terrain)
    load_route()
    clear()
    set("F22_NAV_HEADING_TEXT", "---T")
    if log and log.write then
        log.write("F22_NAV", log.INFO, "mission route loaded: " .. #computer.route .. " selectable points")
    end
end
for _, c in pairs(commands) do
    dev:listen_command(c)
end
dev:listen_command(Keys.PlaneChangeTarget)
dev:listen_command(1315)
local function apply_command(command, value)
    if command >= 10830 and command <= 10842 then
        value = decode(value, devices.NAV_SYSTEM)
    end
    if value and value <= 0 then
        return
    end
    if get("MAIN_POWER") < 0.5 then
        if command == commands.designate then
            designation_status(7, "POWER OFF")
        end
        return
    end
    if command == commands.designate then
        local w = active_waypoint()
        if active_candidate and cursor_focus() then
            for _,fix in ipairs(computer.route) do
                if fix.id==active_candidate then w=fix;break end
            end
        end
        if w and nav.finite(w.x) and nav.finite(w.y) and math.abs(w.x) < 1e7 and math.abs(w.y) < 1e7 then
            request_sequence = request_sequence + 1
            waypoint_designation = {
                label = w.mark and w.name or string.format("WPT %03d", w.id),
                n = w.x, e = w.y, time = get("F22_AP_CLOCK"), waiting = true, request = request_sequence,
            }
            -- Publish the selected command snapshot before dispatch. The NAV
            -- display coordinates may still belong to the previous waypoint.
            set("F22_NAV_TARGET_REQUEST_VALID", 0)
            set("F22_NAV_TARGET_REQUEST_N", w.x)
            set("F22_NAV_TARGET_REQUEST_E", w.y)
            set("F22_NAV_TARGET_REQUEST_U", w.elevation or 0)
            set("F22_NAV_TARGET_REQUEST_ELEV_VALID", w.elevation and 1 or 0)
            set("F22_NAV_TARGET_REQUEST_SEQUENCE", request_sequence)
            set("F22_NAV_TARGET_REQUEST_VALID", 1)
            designation_status(1, "DESIGNATING")
            dispatch_action(devices.AG_MARK_SYSTEM, 10843, 1)
            dispatch_action(devices.AG_MARK_SYSTEM, 10843, 0)
        else
            designation_status(3, "NO WAYPOINT")
        end
        return
    elseif command == commands.undesignate then
        waypoint_designation = nil
        set("F22_NAV_TARGET_REQUEST_VALID", 0)
        designation_status(6, "TARGET CLEARED")
        dispatch_action(devices.AG_MARK_SYSTEM, 10811, 1)
        dispatch_action(devices.AG_MARK_SYSTEM, 10811, 0)
        return
    end
    if command == commands.select then
        local accepted = computer:select_id(get("F22_NAV_EDIT_ID"))
        if accepted then
            cancel_waypoint_request()
            procedure:cancel();maneuver:cancel()
        end
        set("F22_NAV_EDIT_STATUS", accepted and "SELECTED" or "INVALID STPT")
        return
    elseif command == commands.undo then
        local accepted = computer:undo_edit()
        if accepted then
            cancel_waypoint_request()
            procedure:cancel();maneuver:cancel()
        end
        set("F22_NAV_EDIT_STATUS", accepted and "UNDO COMPLETE" or "NOTHING TO UNDO")
        return
    elseif command == commands.mark then
        -- Legacy mark binding is handled by the same independent bank below.
        return
    elseif command == commands.commit then
        local lat, lon = get("F22_NAV_EDIT_LAT"), get("F22_NAV_EDIT_LON")
        if
            not nav.finite(lat)
            or not nav.finite(lon)
            or math.abs(lat) > 90
            or math.abs(lon) > 180
            or not terrain
            or type(terrain.convertLatLonToMeters) ~= "function"
        then
            set("F22_NAV_EDIT_STATUS", "COORDINATE INVALID / UNAVAILABLE")
            return
        end
        local ok, n, e = pcall(terrain.convertLatLonToMeters, lat, lon)
        local bank=get('F22_NAV_EDIT_BANK')
        local edited=plans.banks[bank] or computer
        local accepted = ok and edited:edit(get("F22_NAV_EDIT_ID"), n, e, get("F22_NAV_EDIT_ALT_FT") * nav.M_PER_FT)
        if accepted then
            if edited==computer then cancel_waypoint_request();procedure:cancel();maneuver:cancel() end
            set('F22_MISSION_ROUTE_GENERATION',get('F22_MISSION_ROUTE_GENERATION')+1)
        end
        set("F22_NAV_EDIT_STATUS", accepted and "STPT STORED" or "EDIT REJECTED")
        return
    end
    if command == commands.sequence_display then
        set("F22_NAV_SEQUENCE_VISIBLE", 1 - get("F22_NAV_SEQUENCE_VISIBLE"))
    elseif command == commands.next or command == Keys.PlaneChangeTarget then
        active_candidate=nil
        procedure:cancel();maneuver:cancel()
        mark_active, recovery_navigation = false, nil
        computer:step(1)
    elseif command == commands.previous or command == 1315 then
        active_candidate=nil
        procedure:cancel();maneuver:cancel()
        mark_active, recovery_navigation = false, nil
        computer:step(-1)
    elseif command == commands.auto and not mark_active and not recovery_navigation then
        computer.automatic = not computer.automatic
        if not computer.automatic then procedure:cancel() end
    elseif command == commands.range_in then
        active_computer():scale(-1)
    elseif command == commands.range_out then
        active_computer():scale(1)
    elseif command == commands.direct then
        procedure:cancel();maneuver:cancel()
        if active_computer():direct(last_own) then
            select_source(0)
            dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
        end
    elseif command == commands.reload then
        load_route()
    end
end

local function route_point(id)
    for index = 1, #computer.route do
        if computer.route[index].id == id then
            return computer.route[index], index
        end
    end
end
local capture_point = {}
local function capture_mark(target)
    if target then
        local now = type(get_model_time) == "function" and get_model_time() or nil
        local point = target_snapshot.read(get, now)
        if not point then
            return false
        end
        capture_point.n, capture_point.e, capture_point.alt = point.n, point.e, point.u
    else
        local own = last_own
        if not own or not own.position_valid then
            return false
        end
        capture_point.n, capture_point.e, capture_point.alt = own.x, own.y, own.alt
    end
    local accepted,slot=extras:capture(capture_point, target and "TARGET" or "OWN", get("F22_AP_CLOCK"))
    if accepted then
        extras:select(slot)
        set("F22_NAV_MARK_SAVE_TEXT","")
    end
    return accepted,slot
end

local function mark_direct()
    local point = extras.marks[extras.selected]
    local own = last_own
    local range = active_computer().range_index
    if not point.valid or not own or not own.position_valid then
        return false
    end
    procedure:cancel();maneuver:cancel()
    mark_navigation = nav.new({})
    mark_navigation.origin = { x = own.x, y = own.y, alt = own.alt }
    mark_navigation.route[1] = {
        id = -extras.selected,
        x = point.n,
        y = point.e,
        alt = point.alt,
        msl = point.alt,
        elevation = point.source == "TARGET" and point.alt or height(point.n, point.e),
        elevation_source = point.source == "TARGET" and "CAPTURED" or "TERRAIN",
        reference = "MSL",
        name = "MARK " .. extras.selected,
        mark = true,
        sequence = point.sequence,
    }
    mark_navigation:direct(own)
    mark_navigation.automatic = true
    mark_navigation.range_index = range
    mark_active, recovery_navigation = true, nil
    select_source(0)
    dispatch_action(devices.FLIGHT_GUIDANCE, 10941, 1)
    return true, -extras.selected
end

local function timing_command(command, value)
    if command == commands.clock_set then
        return extras:set_clock(value, get("F22_AP_CLOCK")), value
    elseif command == commands.arrival_set then
        return extras:set_arrival(value, get("F22_AP_CLOCK")), value
    elseif command == commands.arrival_day then
        return extras:set_day(value, get("F22_AP_CLOCK")), value
    elseif command == commands.timing_destination then
        if not route_point(value) then
            return false
        end
        extras.destination = value
        return true, value
    elseif command == commands.timing_clear then
        extras.arrival = nil
        return true
    end
    return false
end

local function mark_command(command, value)
    if command == commands.mark_capture or command == commands.mark then
        local accepted, slot = capture_mark(false)
        set("F22_NAV_MARK_RESULT", accepted and 1 or 2)
        return accepted, slot
    elseif command == commands.mark_target then
        return capture_mark(true)
    elseif command == commands.mark_select then
        set("F22_NAV_MARK_SAVE_TEXT","")
        return extras:select(value), extras.selected
    elseif command == commands.mark_previous or command == commands.mark_next then
        local direction = command == commands.mark_next and 1 or -1
        extras:select((extras.selected - 1 + direction) % Marks.slots + 1)
        set("F22_NAV_MARK_SAVE_TEXT","")
        return true, extras.selected
    elseif command == commands.mark_direct then
        return mark_direct()
    elseif command == commands.route then
        mark_active, recovery_navigation = false, nil
        return true
    end
    return false
end

local preview_until=nil
local function go_to_runway()
    local runway, own = airfields:current(), last_own
    if not runway or not own or not own.position_valid then return false end
    local field = airfields.fields[airfields.selected]
    local recovery = nav.new({})
    recovery.range_index = active_computer().range_index
    recovery.route[1] = {
        id = 0, x = runway.n, y = runway.e, elevation = runway.elevation,
        name = field.name .. " " .. runway.name, recovery = true,
    }
    if not recovery:direct(own) or not airfields:activate() then return false end
    recovery_navigation, mark_active = recovery, false
    procedure:cancel()
    maneuver:cancel()
    select_source(0)
    dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
    set("F22_RECOVERY_GO_AROUND",0)
    set("F22_NAV_ILS_OVERLAY",runway.ils and 1 or 0)
    if runway.ils then
        dispatch_action(devices.FLIGHT_GUIDANCE,10947,runway.ils.frequency)
        dispatch_action(devices.FLIGHT_GUIDANCE,11854,runway.ils.course)
        dispatch_action(devices.FLIGHT_GUIDANCE,11037,1)
    end
    if runway.tacan then
        dispatch_action(devices.FLIGHT_GUIDANCE,11041,runway.tacan.channel+1000*runway.tacan.band)
    end
    preview_until=nil
    return true
end

local function extra_command(command, value)
    if command==12039 then return select_source(value) end
    if command==12042 then
        if value~=0 and value~=1 then return false end
        set('F22_ILS_SUPPORT_SOURCE',value)
        return select_source(2)
    end
    if command==commands.destination_activate then return go_to_runway() end
    if command==commands.cursor_select then
        if not cursor_focus() or not cursor.candidate then return false end
        active_candidate=cursor.candidate
        return true,active_candidate
    end
    if command==commands.recover then return airfields:nearest(last_own) end
    if command==commands.direct_waypoint then
        if not last_own or not last_own.position_valid or not computer:select_id(value) then return false end
        mark_active, recovery_navigation, active_candidate = false, nil, nil
        apply_command(commands.direct,1)
        return true,value
    end
    if command==commands.ils_overlay then
        local enabled = get("F22_NAV_ILS_OVERLAY") == 0
        if get("F22_NAV_SOURCE")==2 then
            local support=get("F22_ILS_SUPPORT_SOURCE")
            select_source(support==1 and 1 or 0)
            enabled=false
        end
        set("F22_NAV_ILS_OVERLAY",enabled and 1 or 0)
        if enabled then
            set("F22_RECOVERY_GO_AROUND",0)
            dispatch_action(devices.FLIGHT_GUIDANCE,11037,1)
        end
        return true
    end
    if command==commands.list_open then
        list_index=computer.selected
        return true
    end
    if command==commands.list_previous or command==commands.list_next then
        local count=#computer.route
        if count==0 then return false end
        local move=command==commands.list_next and 1 or -1
        list_index=((list_index or computer.selected)-1+move)%count+1
        return true
    end
    if command==commands.list_go then
        local waypoint=computer.route[list_index or computer.selected]
        if not waypoint then return false end
        return extra_command(commands.direct_waypoint,waypoint.id)
    end
    if command==commands.home_field then
        local runway=airfields:current()
        local field=airfields.fields[airfields.selected]
        if not runway or not field then return false end
        home={name=field.name,n=runway.n,e=runway.e}
        return true
    end
    if command==commands.mark_and_select then
        local accepted,slot=capture_mark(false)
        set("F22_NAV_MARK_RESULT",accepted and 1 or 2)
        return accepted,slot
    end
    if command==commands.mark_to_waypoint then
        local mark=extras.marks[extras.selected]
        if not mark.valid then return false end
        local elevation=mark.source=="TARGET" and mark.alt or height(mark.n,mark.e)
        local id=computer:next_id()
        local selected,origin,arrived=computer.selected,computer.direct_origin,computer.arrived
        if not computer:edit(id,mark.n,mark.e,elevation) then return false end
        if #computer.route>1 then
            computer.selected,computer.direct_origin,computer.arrived=selected,origin,arrived
        end
        set("F22_NAV_MARK_SAVE_TEXT",string.format("SAVED AS WPT %03d",id))
        set("F22_MISSION_ROUTE_GENERATION",get("F22_MISSION_ROUTE_GENERATION")+1)
        return true,id
    end
    if command==12041 then
        if value~=0 and value~=1 then return false end
        set('F22_ILS_SUPPORT_SOURCE',value)
        if get('F22_NAV_SOURCE')==2 then select_source(2) end
        return true,value
    end
    if command==12040 then
        local runway=airfields:current()
        if not runway or (value~=1 and value~=2) then return false end
        if value==2 and not runway.ils or value==1 and not runway.tacan then return false end
        -- One recovery selection loads its associated aids and its inbound ILS
        -- course. A TACAN radial is pilot/chart data, not the runway heading.
        if value==2 then
            dispatch_action(devices.FLIGHT_GUIDANCE,10947,runway.ils.frequency)
            dispatch_action(devices.FLIGHT_GUIDANCE,11854,runway.ils.course)
        end
        if value==1 and runway.tacan then
            dispatch_action(devices.FLIGHT_GUIDANCE,11041,runway.tacan.channel+1000*runway.tacan.band)
        end
        dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
        airfields:activate()
        preview_until=nil
        set('F22_RECOVERY_GO_AROUND',0)
        select_source(value)
        return true,value
    end
    if command==12037 then return storage:save(plans) end
    if command==12038 then
        local loaded=storage:load()
        if not loaded then return false end
        plans=loaded;computer=plans.banks[1];procedure=stored_procedure(computer)
        maneuver:cancel();mark_active,recovery_navigation=false,nil;cancel_waypoint_request()
        select_source(0)
        dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
        extras.destination,extras.arrival=0,nil
        set('F22_MISSION_ROUTE_GENERATION',get('F22_MISSION_ROUTE_GENERATION')+1)
        return true
    end
    if command==12036 then return terrain_map:toggle() end
    if command>=12032 and command<=12035 then
        return performance:configure(({'temperature','wind','direction','condition'})[command-12031],value)
    end
    if command>=12023 and command<=12031 then
        if command==12023 then return maneuver:configure('course',value)
        elseif command==12024 then return maneuver:configure('seconds',value)
        elseif command==12025 then return maneuver:configure('right',value)
        elseif command==12026 then
            if procedure.active then return false end
            local ok=maneuver:hold(active_waypoint())
            if ok then select_source(0);dispatch_action(devices.FLIGHT_GUIDANCE,10941,1) end
            return ok
        elseif command==12027 then return maneuver:exit_hold()
        elseif command==12028 then return maneuver:cancel()
        elseif command==12029 then return maneuver:configure('radius',value/10)
        elseif command==12030 then return maneuver:configure('radial',value)
        elseif command==12031 then
            if procedure.active then return false end
            select_source(1)
            dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
            arc_channel,arc_band=get('F22_TCN_CHANNEL'),get('F22_TCN_BAND')
            return maneuver:arc()
        end
    end
    if command>=12001 and command<=12022 then
        if command==12021 or command==12022 then return plans:scroll(command==12021 and 1 or -1) end
        local accepted,committed=false,nil
        local edited=plans.banks[plans.preview]
        local now=get('F22_AP_CLOCK')
        if command==12001 then return plans:cycle()
        elseif command==12002 then return plans:copy()
        elseif command==12003 then
            accepted,committed=plans:activate()
            if accepted then
                computer=plans.banks[plans.active];mark_active,recovery_navigation=false,nil;procedure=stored_procedure(computer)
                select_source(0)
                dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
            end
        elseif command==12004 then accepted=edited:insert()
        elseif command==12005 then accepted=edited:remove()
        elseif command==12006 then accepted=edited:move(value)
        elseif command==12007 then accepted=edited:constraint(value)
        elseif command==12008 then accepted=edited:undo_edit()
        elseif command==12009 then
            accepted=edited:select_id(value)
            if accepted and edited==computer then mark_active,recovery_navigation=false,nil end
        elseif command==12010 then
            local w=edited.route[edited.selected]
            if w then edited:save_edit();w.fly_over=not w.fly_over;accepted=true end
        elseif command==12011 then map_orientation=(map_orientation+1)%3;return true,map_orientation
        elseif command==12012 then return timer:toggle(now)
        elseif command==12013 then return timer:reset(now)
        elseif command==12014 then return timer:set(value,now)
        elseif command>=12015 and command<=12017 then
            local draft=edited==computer and procedure or stored_procedure(edited)
            local ok=draft:configure(({'iaf','faf','map'})[command-12014],value,edited)
            if ok then edited.approach_spec={iaf=draft.iaf,faf=draft.faf,map=draft.map} end
            return ok,value
        elseif command==12018 then
            -- Validate the preview before touching the flying plan. Activation
            -- commits its route and procedure together, never just one of them.
            local draft=stored_procedure(edited)
            if not draft:validate(edited) then return false end
            plans:activate();computer=edited;procedure=draft
            maneuver:cancel();mark_active,recovery_navigation=false,nil;cancel_waypoint_request()
            procedure:activate(computer);computer.automatic=true
            set('F22_RECOVERY_GO_AROUND',0)
            select_source(0)
            dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
            extras.destination,extras.arrival=0,nil
            set('F22_MISSION_ROUTE_GENERATION',get('F22_MISSION_ROUTE_GENERATION')+1)
            return true
        elseif command==12019 then
            local ok=procedure:go_missed()
            set('F22_RECOVERY_GO_AROUND',1)
            dispatch_action(devices.FLIGHT_GUIDANCE,11037,0)
            dispatch_action(nil,11603,1)
            if ok then
                select_source(0)
                dispatch_action(devices.FLIGHT_GUIDANCE,10941,1)
            end
            -- Without a stored procedure, retain the selected radio aid. There
            -- is no authority to invent a missed route or a vertical command.
            return true
        elseif command==12020 then computer.automatic=false;return procedure:cancel() end
        if accepted then
            if edited==computer or command==12003 then
                if command==12005 or command==12006 then
                    computer.approach_spec=nil;procedure=Procedure.new()
                else procedure:cancel() end
                maneuver:cancel();cancel_waypoint_request()
                -- Only plan changes that can alter route geometry drop pilot timing:
                -- activate, insert, remove, move and undo (which may revert any of them).
                -- Altitude constraint, waypoint select and fly-over keep it.
                local geometry=command==12003 or command==12004 or command==12005
                    or command==12006 or command==12008
                if geometry then extras.destination,extras.arrival=0,nil end
                -- TEMP VERIFY(07-L6): one line per accepted active-plan edit (event, not per frame).
                if log and log.write then
                    log.write("F22_VERIFY",log.INFO,string.format("07-L6 plan edit %d timing %s dest=%s arr=%s",
                        command,geometry and "RESET" or "KEPT",tostring(extras.destination),tostring(extras.arrival)))
                end
            end
            set('F22_MISSION_ROUTE_GENERATION',get('F22_MISSION_ROUTE_GENERATION')+1)
        end
        return accepted,committed
    end
    if command>=11824 and command<=11827 then
        preview_until=get('F22_AP_CLOCK')+6
        if command==11827 then return airfields:nearest(last_own) end
        return airfields:step(command==11824 and 1 or command==11825 and -1 or 0,
            command==11826 and 1 or 0,last_own)
    end
    if command >= commands.clock_set and command <= commands.timing_clear then
        return timing_command(command, value)
    end
    return mark_command(command, value)
end

local function is_extra(command)
    return command == commands.mark
        or command >= 11810 and command <= 11819
        or command == commands.mark_previous
        or command == commands.mark_next
        or command>=11824 and command<=11827
        or command>=12001 and command<=commands.cursor_select
end

local function timing_distance(own)
    local target, index = route_point(extras.destination)
    if not target or not own or not own.position_valid then
        return
    end
    local first = index < computer.selected and index or computer.selected
    local point = computer.route[first]
    local dn, de = point.x - own.x, point.y - own.y
    local distance = math.sqrt(dn * dn + de * de)
    for leg = first + 1, index do
        local a, b = computer.route[leg - 1], computer.route[leg]
        dn, de = b.x - a.x, b.y - a.y
        distance = distance + math.sqrt(dn * dn + de * de)
    end
    return distance, index < computer.selected and "DIRECT" or "ROUTE"
end

-- Preview drafts are rebuilt only when the previewed bank or its approach_spec table changes
-- (configure replaces approach_spec, never mutates it in place).
local preview_cache = {}
local function preview_procedure(bank)
    if preview_cache.bank ~= bank or preview_cache.spec ~= bank.approach_spec or not preview_cache.draft then
        preview_cache.bank, preview_cache.spec, preview_cache.draft = bank, bank.approach_spec, stored_procedure(bank)
    end
    return preview_cache.draft
end

local function publish_extras(own)
    local mark = extras.marks[extras.selected]
    local now = get("F22_AP_CLOCK")
    if preview_until and (now>preview_until or now<preview_until-6 or get('MAIN_POWER')<.5) then preview_until=nil end
    set('F22_APP_PREVIEW_ACTIVE',preview_until and 1 or 0)
    plans:publish(set)
    set('F22_NAV_STORAGE_TEXT',storage.status)
    procedure:publish(set,computer)
    local draft=plans.preview==plans.active and procedure or preview_procedure(plans.banks[plans.preview])
    draft:publish(set,plans.banks[plans.preview],'F22_PLAN_PROCEDURE_')
    timer:publish(set,now)
    set('F22_NAV_MAP_TEXT',({'H-UP','N-UP','T-UP'})[map_orientation+1])
    local edited=plans.banks[plans.preview]
    local selected=edited.route[edited.selected]
    set('F22_PLAN_FIX_TEXT',selected and string.format('%02d W%03d %s',edited.selected,selected.id,selected.name) or 'NO FIXES')
    set('F22_PLAN_FIX_ID',selected and selected.id or 0)
    set('F22_PLAN_FIX_INDEX',edited.selected)
    set('F22_PLAN_FLYOVER',selected and selected.fly_over and 1 or 0)
    set('F22_PLAN_ALT_TEXT',selected and selected.msl and string.format('ALT %.0f FT MSL',selected.msl * nav.FT_PER_M) or 'ALT -- FT MSL')
    set('F22_PLAN_FIX_GEO_VALID',0)
    set('F22_PLAN_FIX_ALT_FT',selected and selected.elevation and selected.elevation * nav.FT_PER_M or 0)
    if selected and terrain and type(terrain.convertMetersToLatLon)=='function' then
        local ok,lat,lon=pcall(terrain.convertMetersToLatLon,selected.x,selected.y)
        if ok and nav.finite(lat) and nav.finite(lon) then
            set('F22_PLAN_FIX_LAT',lat);set('F22_PLAN_FIX_LON',lon)
            set('F22_PLAN_FIX_GEO_VALID',selected.elevation and 1 or 0)
        end
    end
    -- DCS absolute model time is mission LOCAL time, not a proven UTC source.
    local ok,local_time=false,nil
    if type(get_absolute_model_time)=='function' then ok,local_time=pcall(get_absolute_model_time) end
    set('F22_NAV_LOCAL_TIME_TEXT','LCL '..Marks.clock_text(ok and local_time or nil))
    set("F22_NAV_MARK_SLOT", extras.selected)
    local first=math.min(math.max(1,(list_index or computer.selected)-2),math.max(1,#computer.route-4))
    for row=1,5 do
        local index=first+row-1
        local waypoint=computer.route[index]
        set("F22_NAV_LIST_"..row, waypoint and string.format("%s WPT %03d %.15s",
            index==(list_index or computer.selected) and ">" or " ",waypoint.id,waypoint.name) or "")
    end
    set("F22_NAV_LIST_VALID",computer.route[list_index or computer.selected] and 1 or 0)
    set("F22_NAV_ROUTE_WPT_ID",computer.route[computer.selected] and computer.route[computer.selected].id or 0)
    set("F22_NAV_MARK_COUNT", math.min(extras.sequence, Marks.slots))
    set("F22_NAV_MARK_SEQUENCE", extras.sequence)
    set("F22_NAV_MARK_ACTIVE", mark_active and 1 or 0)
    set("F22_NAV_ROUTE_SELECTED", (mark_active or recovery_navigation) and 0 or 1)
    if mark_active then
        local active = mark_navigation.route[1]
        local current = extras.marks[-active.id]
        active.name = "MARK " .. -active.id .. (current.sequence ~= active.sequence and " HOLD" or "")
    end
    set("F22_NAV_MARK_TEXT", string.format("MARK %d %s", extras.selected, mark.valid and mark.source or "EMPTY"))
    set("F22_NAV_MARK_LAT_TEXT", "LAT --")
    set("F22_NAV_MARK_LON_TEXT", "LON --")
    set("F22_NAV_MARK_ALT_TEXT", "ELEV --")
    if mark.valid then
        set("F22_NAV_MARK_ALT_TEXT", string.format("ELEV %.0f FT MSL", mark.alt * nav.FT_PER_M))
        if terrain and type(terrain.convertMetersToLatLon) == "function" then
            local ok, lat, lon = pcall(terrain.convertMetersToLatLon, mark.n, mark.e)
            if ok and nav.finite(lat) and nav.finite(lon) then
                set("F22_NAV_MARK_LAT_TEXT", entry_format.coord(lat, true))
                set("F22_NAV_MARK_LON_TEXT", entry_format.coord(lon, false))
            end
        end
    end
    local utc = extras:utc(now)
    set("F22_NAV_CLOCK_TEXT", "UTC " .. Marks.clock_text(utc))
    set("F22_NAV_CLOCK_INPUT", extras.clock_input or 0)
    set("F22_NAV_ARRIVAL_TEXT", "ARR " .. Marks.clock_text(extras.arrival))
    set("F22_NAV_ARRIVAL_INPUT", extras.arrival_input or 0)
    set("F22_NAV_ARRIVAL_DAY", extras.day)
    set("F22_NAV_TIMING_DESTINATION", extras.destination)
    set("F22_NAV_TIMING_DEST_TEXT", extras.destination > 0 and "DEST W" .. extras.destination or "DEST --")
    local distance, kind = timing_distance(own)
    local speed, status = extras:required_speed(distance, now)
    set("F22_NAV_TIMING_VALID", speed and 1 or 0)
    set("F22_NAV_TIMING_RGS_KTS", speed and speed * nav.KT_PER_MPS or 0)
    set("F22_NAV_TIMING_TEXT", speed and string.format("RGS %.0f KT %s", speed * nav.KT_PER_MPS, kind) or status)
end
local transaction = dofile(LockOn_Options.script_path .. "Systems/Entry_Transaction.lua").channel("NAV", get, set)
for _, key in ipairs({ "ID", "LAT", "LON", "ALT_FT" }) do
    get("F22_NAV_EDIT_ACK_" .. key)
    get("F22_ENTRY_NAV_" .. key)
end
dev:listen_command(11800)
local numeric_extra = {
    [commands.clock_set] = true, [commands.arrival_set] = true, [commands.arrival_day] = true,
    [commands.plan_altitude] = true, [commands.timer_set] = true, [commands.hold_course] = true,
    [commands.maneuver_turn] = true, [commands.arc_radial] = true,
    [commands.landing_temperature] = true, [commands.landing_wind] = true,
    [commands.landing_direction] = true, [commands.landing_condition] = true,
    [commands.source_select] = true, [commands.ils_support_select] = true, [commands.ils_select] = true,
}
function SetCommand(command, value)
    if not nav.finite(command) or command % 1 ~= 0 or not nav.finite(value) then return end
    if command==commands.cursor_x or command==commands.cursor_y then
        if cursor_focus() and math.abs(value)<=1 then
            cursor[command==commands.cursor_x and "dx" or "dy"]=math.abs(value)>.08 and value or 0
        end
        return
    end
    if command==commands.direct and value>0 and active_candidate and cursor_focus() and get("MAIN_POWER")>.5 then
        extra_command(commands.direct_waypoint,active_candidate)
        return
    end
    if command ~= 11800 then
        if is_extra(command) then
            if (numeric_extra[command] or value > 0) and get("MAIN_POWER") > 0.5 then
                extra_command(command, value)
                publish_extras(last_own)
            end
        else
            apply_command(command, value)
        end
        return
    end
    local requested, wanted = transaction:take(value)
    if not requested then
        return
    end
    if get("MAIN_POWER") < 0.5 then
        procedure:cancel();timer:reset(get('F22_AP_CLOCK'))
        set('F22_RECOVERY_GO_AROUND',0)
        transaction:finish(value, false)
        return
    end
    if is_extra(requested) then
        local accepted, committed = extra_command(requested, wanted)
        publish_extras(last_own)
        transaction:finish(value, accepted, committed)
        return
    end
    if requested ~= commands.commit then
        transaction:finish(value, false)
        return
    end
    for _, key in ipairs({ "ID", "LAT", "LON", "ALT_FT" }) do
        set("F22_NAV_EDIT_" .. key, get("F22_ENTRY_NAV_" .. key))
    end
    local bank=get('F22_ENTRY_NAV_BANK')
    if bank~=0 and not plans.banks[bank] then transaction:finish(value,false);return end
    set('F22_NAV_EDIT_BANK',bank)
    apply_command(requested, 1)
    set('F22_NAV_EDIT_BANK',0)
    local accepted = get("F22_NAV_EDIT_STATUS") == "STPT STORED"
    if accepted then
        for _, key in ipairs({ "ID", "LAT", "LON", "ALT_FT" }) do
            set("F22_NAV_EDIT_ACK_" .. key, get("F22_NAV_EDIT_" .. key))
        end
    end
    transaction:finish(value, accepted)
end
local function publish_sequence_status(own, s)
    local hold = not computer.automatic and 1
        or computer.designation and 2
        or not own and 6
        or not s and 5
        or not nav.finite(own.gs) and 3
        or own.gs <= 15 and 4
        or s.arrived and 7
        or 0
    set("F22_NAV_AUTO_HOLD", hold)
    set("F22_NAV_SEQUENCE_COUNT", computer.sequence_count)
end

local function time_text(t)
    if not nav.finite(t) or t < 0 or t > 359999 then
        return "--:--:--"
    end
    t = math.floor(t + 0.5)
    return string.format("%02d:%02d:%02d", math.floor(t / 3600), math.floor(t / 60) % 60, t % 60)
end

local function publish_cursor(own)
    local focus=cursor_focus()
    local visible=focus and own and own.position_valid and get("MAIN_POWER")>.5
    set("F22_NAV_CURSOR_VALID",visible and 1 or 0)
    set("F22_NAV_CURSOR_SOI",focus or 0)
    cursor.candidate=nil
    if not visible then cursor.dx,cursor.dy=0,0;return end
    cursor.x=math.max(-.53,math.min(.53,cursor.x+.045*cursor.dx))
    cursor.y=math.max(-.53,math.min(.53,cursor.y+.045*cursor.dy))
    local scale=nav.radius/(nav.ranges[active_computer().range_index]*1852)
    local hdg=own.map_heading or own.heading
    local sin,cos=math.sin(hdg),math.cos(hdg)
    local best,label=.05^2,""
    if active_computer()==computer then
        for _,fix in ipairs(computer.route) do
            local n,e=fix.x-own.x,fix.y-own.y
            local x,y=(e*cos-n*sin)*scale,(n*cos+e*sin)*scale
            local square=(x-cursor.x)^2+(y-cursor.y)^2
            if square<best and x*x+y*y<=nav.radius^2 then
                best,cursor.candidate=square,fix.id
                label=string.format("WPT %03d",fix.id)
            end
        end
    end
    set("F22_NAV_CURSOR_X",cursor.x)
    set("F22_NAV_CURSOR_Y",cursor.y)
    set("F22_NAV_CURSOR_TEXT",active_candidate and string.format("SEL WPT %03d",active_candidate) or label)
end

local function publish_recovery_fuel(own)
    local now=get("F22_AP_CLOCK")
    local fuel=get("F22_FUEL_TOTAL_LB")
    if not own or not own.position_valid or get("F22_FUEL_TOTAL_VALID")~=1
        or get("MAIN_POWER")<.5 or get("WoW")>.5 or get("EFM_REFUEL_TRANSFER")==1 then
        fuel_sample,burn_rate=nil,nil
    elseif not fuel_sample or now<fuel_sample.time then
        fuel_sample,burn_rate={time=now,fuel=fuel},nil
    elseif now-fuel_sample.time>=15 then
        local rate=(fuel_sample.fuel-fuel)/(now-fuel_sample.time)
        burn_rate=rate>.02 and (burn_rate and (burn_rate+rate)*.5 or rate) or nil
        fuel_sample={time=now,fuel=fuel}
    end
    local function estimate(n,e)
        if not burn_rate or not own or not own.gs or own.gs<40 then return "-- LB" end
        local dn,de=n-own.x,e-own.y
        local arrival=fuel-burn_rate*math.sqrt(dn*dn+de*de)/own.gs
        return arrival>=0 and string.format("%.0f LB",arrival) or "FUEL SHORT"
    end
    local runway=airfields:current()
    set("F22_APP_ARRIVAL_FUEL",runway and "EST "..estimate(runway.n,runway.e) or "")
    set("F22_NAV_HOME_TEXT",home and "HOME "..home.name or "HOME UNSET")
    set("F22_NAV_HOME_FUEL",home and "HOME EST "..estimate(home.n,home.e) or "")
end

function update()
    received:update()
    radio.publish_data(get, set, received)
    set("F22_NAV_AUTO", computer.automatic and 1 or 0)
    set("F22_NAV_AUTO_TEXT", mark_active and "MARK" or computer.automatic and "AUTO" or "MAN")
    set("F22_NAV_SCALE_NM", nav.ranges[active_computer().range_index])
    set("F22_NAV_ROUTE_COUNT", #computer.route)
    if get("MAIN_POWER") < 0.5 then
        procedure:cancel();timer:reset(get('F22_AP_CLOCK'))
        waypoint_designation = nil
        mark_active, recovery_navigation, active_candidate = false, nil, nil
        set("F22_NAV_ILS_OVERLAY",0)
        set("F22_ENTRY_NAV_ACTIVE", 0)
        extras.clock_epoch = nil
        extras.arrival = nil
        set("F22_NAV_TARGET_REQUEST_VALID", 0)
        designation_status(7, "POWER OFF")
    elseif get("F22_NAV_DESIGNATE_STATUS") == 7 then
        -- Restored power permits route feedback, never a pre-outage request.
        cancel_waypoint_request()
    end
    local point
    if get("MAIN_POWER") > 0.5 then
        local target_time = type(get_model_time) == "function" and get_model_time() or nil
        point = target_snapshot.read_packet(get, target_time)
    end
    local waypoint_point = point and point.valid and point.source == 3
    set("F22_NAV_DESIGNATION_ACTIVE", waypoint_point and 1 or 0)
    set("F22_NAV_DESIGNATION_ELEV_TEXT",
        waypoint_point and string.format("DESG TERR %.0f FT MSL", point.u * nav.FT_PER_M) or "")
    local d = waypoint_designation
    if d then
        local acknowledged = point and point.nav_request == d.request
        local result = point and point.nav_result or 0
        local same_target = waypoint_point
            and point.sequence == point.nav_target_sequence
            and math.abs(point.n - d.n) < 1
            and math.abs(point.e - d.e) < 1
        if acknowledged and result == 1 and same_target then
            d.waiting = false
            designation_status(2, "TARGET DESIGNATED")
        elseif acknowledged and result ~= 1 then
            waypoint_designation = nil
            set("F22_NAV_TARGET_REQUEST_VALID", 0)
            designation_status(
                result == 3 and 4 or result == 4 and 7 or 5,
                result == 3 and "TERRAIN UNAVAIL" or result == 4 and "POWER OFF" or "DESIGNATE FAILED"
            )
        elseif not d.waiting or get("F22_AP_CLOCK") - d.time > 0.5 then
            waypoint_designation = nil
            set("F22_NAV_TARGET_REQUEST_VALID", 0)
            designation_status(5, "DESIGNATE FAILED")
        end
    end
    local designated = waypoint_point and waypoint_designation and not waypoint_designation.waiting
    set("F22_NAV_DESG_TEXT", designated and "DESG " .. waypoint_designation.label or "")
    local own = ownship()
    last_own = own
    if own then
        own.map_heading=map_orientation==1 and 0 or map_orientation==2 and own.track or own.heading
    end
    airfields:publish(get,set,own)
    publish_recovery_fuel(own)
    publish_cursor(own)
    terrain_map:publish(set,own,get('F22_NAV_SCALE_NM'),get('MAIN_POWER')>.5)
    performance:publish(airfields:current())
    if get('MAIN_POWER')<.5 then maneuver:cancel() end
    local source=get('F22_NAV_SOURCE')
    set("F22_NAV_ILS_DISPLAY",get("MAIN_POWER")>.5 and (source==2 or get("F22_NAV_ILS_OVERLAY")==1) and 1 or 0)
    if maneuver.kind==1 and source~=0 or maneuver.kind==2 and (source~=1
        or arc_channel~=get('F22_TCN_CHANNEL') or arc_band~=get('F22_TCN_BAND'))
        or maneuver.kind~=0 and get('F22_NAV_OBS')>.5 then maneuver:cancel() end
    local maneuver_result=maneuver:update(own,get('F22_NAV_SOURCE'),radio.true_bearing(get,received),received:range())
    maneuver:publish(set,maneuver_result)
    publish_extras(own)
    set("F22_NAV_ARRIVED", 0)
    local selected_computer = active_computer()
    local sequence=procedure:sequencing(computer)
    local s = own and nav.solution(selected_computer, own,
        not mark_active and not recovery_navigation and maneuver.kind==0
            and (sequence~=nil and sequence or sequence==nil and get("F22_NAV_SOURCE") == 0 and get("F22_NAV_OBS") < .5))
    if not mark_active and not recovery_navigation then
        local previous=computer.selected
        procedure:update(computer,s)
        -- MAP passage may select the first missed leg. Rebuild this same frame
        -- so the phase, active fix and steering never describe different legs.
        if own and computer.selected~=previous then s=nav.solution(computer,own,false) end
        procedure:publish(set,computer)
    end
    set("HUD_WP_CUE_VALID", 0)
    set("HUD_WP_OFFSCREEN", 0)
    set("F22_NAV_DESG_CUE_VALID",0)
    if designated and own and own.position_valid and own.hud_attitude_valid then
        local f, r, u = geom.body(
            point.n - own.x,
            point.e - own.y,
            point.u - own.alt,
            own.hud_heading,
            own.hud_pitch,
            own.hud_roll
        )
        local az = nav.atan2(r, f)
        local el = nav.atan2(u, math.sqrt(f * f + r * r))
        local cue = project(az, el)
        if cue then
            set("HUD_WP_AZ_RAD", az)
            set("HUD_WP_EL_RAD", el)
            set("HUD_WP_X", cue.x)
            set("F22_NAV_DESG_HUD_X", cue.x)
            set("HUD_WP_Y", cue.y)
            set("F22_NAV_DESG_HUD_Y", cue.y)
            set("F22_NAV_DESG_CUE_VALID", cue.visible and 1 or 0)
            set("HUD_WP_CUE_VALID", cue.visible and 1 or 0)
            set("HUD_WP_OFFSCREEN", cue.visible and 0 or 1)
            set("HUD_WP_ARROW_X", cue.arrow_x)
            set("HUD_WP_ARROW_Y", cue.arrow_y)
            set("HUD_WP_ARROW_ROT", cue.rotation)
        end
    end
    if not s then
        clear()
        guidance(get, set, own, nil, received, maneuver.kind, maneuver_result)
        publication.publish()
        publish_sequence_status(own, nil)
        return
    end
    local w = s.waypoint
    set("F22_NAV_ARRIVED", s.arrived and 1 or 0)
    set("F22_NAV_POINT_LABEL", (w.mark or w.recovery) and w.name or "WPT " .. w.id)
    set("HUD_NAV_TARGET_LABEL", "TGT")
    set("F22_NAV_DESIGNATED", designated and 1 or 0)
    set("F22_NAV_WPT_OPTION", w.recovery and "RWY" or w.mark and "MARK" or "WPT")
    set("F22_NAV_LEG_COURSE_VALID", s.course and 1 or 0)
    set("F22_NAV_LEG_COURSE_DEG", s.course and math.deg(s.course) or 0)
    set("F22_NAV_FIX_GEO_VALID", 0)
    set("F22_NAV_FIX_ALT_FT", w.elevation and w.elevation * nav.FT_PER_M or 0)
    set("F22_NAV_FIX_LAT_TEXT", "--")
    set("F22_NAV_FIX_LON_TEXT", "--")
    set("F22_NAV_FIX_ELEV_TEXT", w.elevation and string.format("%.0f FT MSL", w.elevation * nav.FT_PER_M) or "--")
    if terrain and type(terrain.convertMetersToLatLon) == "function" then
        local ok, lat, lon = pcall(terrain.convertMetersToLatLon, w.x, w.y)
        if ok and nav.finite(lat) and nav.finite(lon) then
            set("F22_NAV_FIX_LAT", lat)
            set("F22_NAV_FIX_LON", lon)
            set("F22_NAV_FIX_GEO_VALID", w.elevation and 1 or 0)
            set("F22_NAV_FIX_LAT_TEXT", entry_format.coord(lat, true))
            set("F22_NAV_FIX_LON_TEXT", entry_format.coord(lon, false))
        end
    end
    local degrees = math.floor(math.deg(s.bearing) + 0.5) % 360
    set("F22_NAV_VALID", 1)
    set("F22_NAV_TARGET_N", w.x)
    set("F22_NAV_TARGET_E", w.y)
    -- Nav_Guidance is the single writer of HEADING/BRG text and BRG_ROT.
    set(
        "F22_NAV_STATUS_TEXT",
        s.arrived and "ARRIVED" or (s.direct and "DIRECT TO" or "MISSION ROUTE")
    )
    set("F22_NAV_FIX_TEXT", (w.mark or w.recovery) and w.name or string.format("WPT %02d %s", w.id, w.name))
    set("F22_NAV_POINT_NAME_TEXT", (w.mark or w.recovery) and w.name or string.format("WPT %02d %s", w.id, w.name))
    set("F22_NAV_DIST_TEXT", string.format("DIS %.1fNM", s.distance / 1852))
    set("F22_NAV_ALT_TEXT", w.alt and string.format("ALT %.0f%s", w.alt * nav.FT_PER_M, w.reference) or "ALT --")
    local ttg = time_text(s.ttg)
    set("F22_NAV_TTG_TEXT", "TTG " .. ttg)
    set(
        "F22_NAV_COURSE_TEXT",
        s.course and string.format("CRS %03dT", math.floor(math.deg(s.course) + 0.5) % 360) or "CRS --"
    )
    set(
        "F22_NAV_XTK_TEXT",
        s.cross and string.format("XTK %s%.1f", s.cross < 0 and "L" or "R", math.abs(s.cross) / 1852) or "XTK --"
    )
    set("HUD_WP_VALID", 1)
    set("HUD_WP_INDEX", w.id)
    set("HUD_WP_RANGE_NM", s.distance / 1852)
    set("HUD_WP_BRG_VALID", s.distance > 1 and 1 or 0)
    set("HUD_WP_BEARING_DEG", degrees)
    set(
        "HUD_WP_INFO",
        w.recovery and string.format("%.1f RWY",s.distance/1852)
            or string.format(w.mark and "%.1f M%d" or "%.1f W%d", s.distance / 1852, math.abs(w.id))
    )
    set("HUD_WP_TTG_TEXT", ttg)
    set("HUD_WP_TTG_VALID", ttg ~= "--:--:--" and 1 or 0)
    for i = 1, nav.slots do
        local p = s.points[i]
        local root = string.format("F22_NAV_PT_%02d_", i)
        set(root .. "VALID", p and p.visible and (p.active or get("F22_NAV_SEQUENCE_VISIBLE") == 1) and 1 or 0)
        if p then
            set(root .. "X", p.x)
            set(root .. "Y", p.y)
            set(root .. "ID", p.id)
            set(root .. "ACTIVE", p.active and 1 or 0)
        end
        local l = s.legs[i]
        local route_leg = s.route_legs and s.route_legs[i]
        local route_root = string.format("F22_NAV_ROUTE_%02d_", i)
        set(route_root .. "VALID", route_leg and get("F22_NAV_SEQUENCE_VISIBLE") == 1 and 1 or 0)
        if route_leg then
            for _, key in ipairs({"n1", "e1", "n2", "e2"}) do
                set(route_root .. key:upper(), route_leg[key])
            end
            set(route_root .. "ACTIVE", route_leg.active and 1 or 0)
        end
        root = string.format("F22_NAV_LEG_%02d_", i)
        set(root .. "VALID", l and get("F22_NAV_SEQUENCE_VISIBLE") == 1 and 1 or 0)
        if l then
            for _, k in ipairs({ "x1", "y1", "x2", "y2" }) do
                set(root .. k:upper(), l[k])
            end
            set(root .. "ACTIVE", l.active and 1 or 0)
        end
    end
    guidance(get, set, own, s, received, maneuver.kind, maneuver_result)
    publication.publish()
    publish_sequence_status(own, s)
end
need_to_be_closed = false
