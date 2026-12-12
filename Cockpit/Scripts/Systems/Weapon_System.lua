local decode_input_value = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
--[[
    Grinnelli Designs F-22A Raptor
    Copyright (C) 2024, Joseph Grinnelli

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see https://www.gnu.org/licenses.
--]]

local dev = GetSelf()
dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")

local warning_audio_gate = dofile(LockOn_Options.script_path .. "Systems/Warning_Audio_Gate.lua")
local warning_audio_handles = {}
for _, key in ipairs({
    "F22_PILOT_AUDIO_PRIORITY",
    "F22_PILOT_AUDIO_UNTIL",
    "F22_MWS_AUDIO_PRIORITY",
    "F22_MWS_AUDIO_UNTIL",
}) do
    warning_audio_handles[key] = get_param_handle(key)
end

local function warning_audio_value(key)
    return warning_audio_handles[key]:get()
end

local function warning_audio_inhibit()
    local now = type(get_model_time) == "function" and get_model_time() or -1
    return warning_audio_gate.priority(warning_audio_value, now) > 0 or warning_audio_gate.mws(warning_audio_value, now)
end

local update_time_step = 0.02
make_default_activity(update_time_step)

local sensor_data = get_base_data()
local hud_projection = dofile(LockOn_Options.script_path .. "Systems/HUD_Projection.lua")

local parameters = {

    MAIN_POWER = get_param_handle("MAIN_POWER"),
    ARM_STATUS = get_param_handle("ARM_STATUS"), -- ARM TEXT
    GROUND_ORIDE = get_param_handle("GROUND_ORIDE"),
    ORIDE_X = get_param_handle("ORIDE_X"),
    ORIDE_TEXT = get_param_handle("ORIDE_TEXT"),
    BAY_L_ARG = get_param_handle("BAY_L_ARG"),
    BAY_R_ARG = get_param_handle("BAY_R_ARG"),
    BAY_C_ARG = get_param_handle("BAY_C_ARG"),
    BAY_STATION = get_param_handle("BAY_STATION"),
    AIR_ORIDE = get_param_handle("AIR_ORIDE"),
    MASTER_ARM = get_param_handle("MASTER_ARM"),
    HUD_MODE = get_param_handle("HUD_MODE"),
    HUD_ARMED = get_param_handle("HUD_ARMED"),
    HUD_GUN_READY = get_param_handle("HUD_GUN_READY"),
    HUD_GUN_TRIGGER = get_param_handle("HUD_GUN_TRIGGER"),
    HUD_AG_SUBMODE = get_param_handle("HUD_AG_SUBMODE"),
    GROUND_POWER = get_param_handle("GROUND_POWER"),
    WoW = get_param_handle("WoW"),
    DETENT = get_param_handle("DETENT"),
    PICKLE = get_param_handle("PICKLE"),
}

local PickleON = 350
local PickleOFF = 351
local PlaneFire = 84 --gun trigger on
local PlaneFireOff = 85 --gun trigger off
local PlaneChangeWeapon = Keys.PlaneChangeWeapon --D keybind
local PlaneModeCannon = 113 -- C Keybind
local PlaneModeNAV = Keys.PlaneModeNAV --1
local PlaneModeBVR = Keys.PlaneModeBVR --2
local PlaneModeVS = Keys.PlaneModeVS --3
local PlaneModeBore = Keys.PlaneModeBore --4
local PlaneModeFI0 = Keys.PlaneModeFI0 --6
local PlaneModeGround = Keys.PlaneModeGround -- 7: air-to-ground master mode
local ChangeReleaseMode = Keys.ChangeReleaseMode
local PlaneJettisonWeapons = Keys.PlaneJettisonWeapons or Keys.PiCommandSelecterUplaneJettisonWeapons
local PlaneJettisonFuelTanks = Keys.PlaneJettisonFuelTanks

dev:listen_command(PickleON)
dev:listen_command(PickleOFF)
dev:listen_command(PlaneFire)
dev:listen_command(PlaneFireOff)
dev:listen_command(PlaneChangeWeapon)
dev:listen_command(PlaneModeNAV)
dev:listen_command(PlaneModeBVR)
dev:listen_command(PlaneModeVS)
dev:listen_command(PlaneModeBore)
dev:listen_command(PlaneModeFI0)
dev:listen_command(PlaneModeCannon)
dev:listen_command(PlaneModeGround)
dev:listen_command(ChangeReleaseMode)
dev:listen_command(PlaneJettisonWeapons)
dev:listen_command(PlaneJettisonFuelTanks)
dev:listen_command(10024) --Weapon Bay Air Override
dev:listen_command(10007) --Master Arm
dev:listen_command(10008) --Master Arm Toggle
dev:listen_command(10021) --First Detent
dev:listen_command(10022) --Second Detent
dev:listen_command(10026) --PICKLE

local master_arm_switch = device_commands.Button_1 --track mouse clicks
dev:listen_command(master_arm_switch)
local emer_jet = device_commands.Button_2 --track mouse clicks
dev:listen_command(emer_jet)

local weapon_release_state = 0 --track if you press weapon release
local master_arm_state = 0 --track if master arm switch is ON
local mode_state = 1 --default NAV mode
local first_state = 0
local fire_z_weapons = 0
local trigger_input =
    dofile(LockOn_Options.script_path .. "Systems/Weapon_Trigger_Input.lua").new(devices.WEAPON_SYSTEM)
local air_oride = 0
local detent_pos = 0
local pickle_pos = 0
local release_runtime = { input_down = false, checks = {}, main_clear_until = 0,
    mrm = { visual = false, held = false, sequence = 2, type = 0, station = -1, profile = 0 } }
release_runtime.launch_events = dofile(LockOn_Options.script_path .. "Systems/Launch_Events.lua")
-- Door, side-bay trapeze and main-bay ejector sequencing (timings and sources there).
release_runtime.bay_logic = dofile(LockOn_Options.script_path .. "Systems/Bay_Sequencer.lua")
release_runtime.bay = release_runtime.bay_logic.new()
release_runtime.srm = { input = {}, open = false, release = false, uncage = false, pending = false, was_caged = true }
function release_runtime.select_mrm(kind, station, profile)
    local mrm = release_runtime.mrm
    if mrm.type ~= kind or mrm.station ~= station or mrm.profile ~= profile then
        mrm.type, mrm.station, mrm.profile = kind, station, profile
        mrm.sequence = mrm.sequence % 16777214 + 2
    end
end
function release_runtime.hold_clearance(station, now)
    if type(now) ~= "number" or now ~= now or math.abs(now) >= 1e9 then
        return
    end
    if station == 4 or station == 6 then
        -- Estimated internal-bay separation dwell, measured in model seconds.
        release_runtime.main_clear_until = math.max(release_runtime.main_clear_until, now + 1.5)
    end
end

local ag_submode = 2 -- 1 ground gun, 2 CCIP, 3 AUTO
local ccip_target = dofile(LockOn_Options.script_path .. "Systems/AG_CCIP_Target.lua")
local function ground_parameter(name)
    return get_param_handle(name):get()
end
-- Radar-track cue for the AIM-9 auto-doors: the fire-control target is inside
-- the selected missile's launch zone (Engagement_System), or inside a nominal
-- range while no zone is published.
function release_runtime.srm_envelope()
    if ground_parameter("F22_FC_TARGET_VALID") < 0.5 then
        return false
    end
    local range = ground_parameter("F22_FC_RANGE_NM")
    if ground_parameter("F22_FC_DLZ_VALID") > 0.5 then
        return range <= ground_parameter("F22_FC_MAX_NM")
    end
    return range > 0 and range <= 10 -- ESTIMATE: nominal AIM-9 cue range [nm]
end
local target_snapshot = dofile(LockOn_Options.script_path .. "Systems/AG_Target_Snapshot.lua")
local delivery_sequence, delivery_epoch = 0, 1
local function target_clock()
    local ok, now = pcall(get_model_time)
    if ok and type(now) == "number" and now == now and now >= 0 and now < 1e9 then
        return now
    end
end

local function guidance_target_matches(read, target)
    return target
            and read("F22_AG_GUIDANCE_CACHE_TARGET_SOURCE") == target.delivery_source
            and read("F22_AG_GUIDANCE_CACHE_TARGET_SEQUENCE") == target.sequence
            and read("F22_AG_GUIDANCE_CACHE_TARGET_N") == target.n
            and read("F22_AG_GUIDANCE_CACHE_TARGET_U") == target.u
            and read("F22_AG_GUIDANCE_CACHE_TARGET_E") == target.e
        or false
end
local ag_first_selection = true
local ag_release_sequence = 0
local ag_consent_target = nil
local equipment_held = {}
local gun_command_active = false
local native_pickle_active = false
local release_baseline = 0
local pickle_consumed = false
local prev_bay_selection = 2
local native_arm = true -- constructor default verified in CockpitBase; synchronized on first update
local native_ready = false
local caged = true
local previous_mode = 1
local pointer_logged = false
local ir_audio = dofile(LockOn_Options.script_path .. "Systems/IR_Audio.lua").new()
local ir_seeker_module = dofile(LockOn_Options.script_path .. "Systems/IR_Seeker.lua")
local ir_seeker = ir_seeker_module.new(sensor_data, function(n)
    return get_param_handle(n):get()
end)
local function reset_ir_feedback()
    ir_seeker:reset()
    get_param_handle("HUD_IR_SEEKER_AVAILABLE"):set(0)
    get_param_handle("HUD_IR_SEEKER_VALID"):set(0)
    local ok, message = pcall(ir_audio.update, ir_audio, false, 0, 0, 0, 0, false, false)
    get_param_handle("F22_IR_AUDIO_READY"):set(ok and 1 or 0)
    if not ok and log and log.write then
        log.write("F22_IR_AUDIO", log.ERROR, tostring(message))
    end
end
local ag_stores = dofile(LockOn_Options.script_path .. "Systems/AG_Stores.lua").new()
-- One-press link of the map markers to the selected guided stores (AG_Marker_Assign.lua).
local marker_assign = dofile(LockOn_Options.script_path .. "Systems/AG_Marker_Assign.lua").new()
function release_runtime.map_markers()
    local markers = {}
    for index = 1, 4 do
        local prefix = "F22_AG_TGT_" .. index .. "_"
        markers[index] = {
            valid = ground_parameter(prefix .. "VALID") > 0.5,
            moving = ground_parameter(prefix .. "MOVING") > 0.5,
            n = ground_parameter(prefix .. "NORTH"),
            u = ground_parameter(prefix .. "ALTITUDE"),
            e = ground_parameter(prefix .. "EAST"),
        }
    end
    return markers
end
function release_runtime.publish_marker_assign(markers)
    marker_assign:publish(function(name, value)
        get_param_handle(name):set(value)
    end, ag_stores, markers or release_runtime.map_markers(), target_clock())
end
local physical_supply = dofile(LockOn_Options.script_path .. "Systems/Weapon_Physical_State.lua").new()
local vehicle_stores = dofile(LockOn_Options.script_path .. "Systems/Vehicle_Stores_Adapter.lua").new()
local vehicle_inventory_stamp = -1
physical_supply:update()
local physical_outputs = {}
for _, name in ipairs({ "OWNER", "VALID", "GENERATION", "STAMP" }) do
    physical_outputs[name] = get_param_handle("F22_SMS_PHYSICAL_" .. name)
end
physical_outputs.MISSION = get_param_handle("F22_SMS_MISSION_POWER")
local ir_instance = { station = -2, store = -1, physical = -1, generation = 0 }
local function ir_instance_generation(station)
    local store = ag_stores:generation(station)
    if
        ir_instance.station ~= station
        or ir_instance.store ~= store
        or ir_instance.physical ~= physical_supply.generation
    then
        ir_instance.station = station
        ir_instance.store = store
        ir_instance.physical = physical_supply.generation
        -- Exhaustion withdraws the native configuration rather than reusing a token.
        ir_instance.generation = math.min(16777216, ir_instance.generation + 1)
    end
    return ir_instance.generation
end
local entry_transactions = dofile(LockOn_Options.script_path .. "Systems/Entry_Transaction.lua").channel(
    "STORES",
    function(name)
        return get_param_handle(name):get()
    end,
    function(name, value)
        get_param_handle(name):set(value)
    end
)
local coordinates = dofile(LockOn_Options.script_path .. "Systems/Stores_Coordinates.lua")
release_runtime.navigation = dofile(LockOn_Options.script_path .. "Systems/Nav_Position.lua")
local terrain_ok, mission_terrain = pcall(require, "terrain")
if not terrain_ok then mission_terrain = nil end
release_runtime.cartridge_pending = false
local selected_station = -1
local ag_program_station = -1
local station_refresh = 0
local last_native_diagnostic = nil
local diagnostic_clock = 0
local next_diagnostic = 0
local next_telemetry = 0
local next_missile_diag = 0
-- One shared debug flag (all weapon devices) for periodic diagnostic logging; default off.
local weapon_debug_handle = get_param_handle("F22_WEAPON_DEBUG_LOG")
local function native_command(command)
    if type(dispatch_action) ~= "function" then
        return false
    end
    local ok, result = pcall(dispatch_action, devices.WEAPON_NATIVE, command, 1)
    return ok and result ~= false
end
local withdraw_native
local function publish_control_state()
    if mode_state ~= 2 and release_runtime.mrm.visual then
        release_runtime.mrm.visual = false
        release_runtime.mrm.sequence = release_runtime.mrm.sequence % 16777214 + 2
    end
    get_param_handle("F22_MRM_MODE_SEQUENCE"):set(0)
    get_param_handle("F22_MRM_VISUAL"):set(release_runtime.mrm.visual and 1 or 0)
    get_param_handle("F22_MRM_SELECTED_TYPE"):set(release_runtime.mrm.type)
    get_param_handle("F22_MRM_SELECTED_STATION"):set(release_runtime.mrm.station)
    get_param_handle("F22_MRM_VISUAL_PROFILE"):set(release_runtime.mrm.profile)
    get_param_handle("F22_MRM_MODE_TIME"):set(type(get_model_time) == "function" and get_model_time() or -100)
    get_param_handle("F22_MRM_MODE_SEQUENCE"):set(release_runtime.mrm.sequence)
    parameters.MASTER_ARM:set(master_arm_state)
    physical_outputs.OWNER:set(physical_supply.owned and 1 or 0)
    physical_outputs.VALID:set(physical_supply.valid and 1 or 0)
    physical_outputs.MISSION:set(physical_supply.mission and 1 or 0)
    physical_outputs.GENERATION:set(physical_supply.generation)
    physical_outputs.STAMP:set(physical_supply.stamp)
    get_param_handle("F22_AG_RELEASE_CONSENT"):set(
        not ag_stores.servicing
                and mode_state == 7
                and master_arm_state == 1
                and physical_supply.mission
                and parameters.WoW:get() < 0.5
                and weapon_release_state == 1
                and ag_stores.program ~= nil
                and not pickle_consumed
                and 1
            or 0
    )
end
publish_control_state()
for _, c in ipairs({ 10800, 10801, 10802, 10803, 10804, 10805, 10806 }) do
    dev:listen_command(c)
end
for _, c in ipairs({ 10807, 10808, 10809, 10813, 10814, 10815, 10816, 10817 }) do
    dev:listen_command(c)
end
local store_caps = dofile(LockOn_Options.script_path .. "Systems/Store_Capabilities.lua")
local station_infos = {}
for _, n in ipairs({ "F22_WEAPON_NAME", "F22_WEAPON_EMPTY_TEXT" }) do
    get_param_handle(n):set("")
end
for _, n in ipairs({
    "F22_WEAPON_COUNT",
    "F22_WEAPON_CATEGORY_COUNT",
    "F22_WEAPON_SELECTED_VALID",
    "F22_WEAPON_KIND",
    "F22_WEAPON_SUPPORTED",
}) do
    get_param_handle(n):set(0)
end

local function store_kind(info)
    local cap = store_caps.describe(info)
    return cap and cap.kind
end
for c = 10970, 10988 do
    dev:listen_command(c)
end
dev:listen_command(10990) -- Front keypad MULT field.
dev:listen_command(10991) -- Map page ASGN: link markers to the selected stores.
dev:listen_command(10992) -- Map page ASGN CLR.
for _, command in ipairs({ 11121, 11122, 11123, 11800 }) do
    dev:listen_command(command)
end
for _, event in ipairs({ "WeaponRearmFirstStep", "WeaponRearmComplete", "UnlimitedWeaponStationRestore" }) do
    dev:listen_event(event)
end
for _, n in ipairs({ "F22_SMS_ENTRY_FIELD", "F22_SMS_ENTRY_VALUE", "F22_SMS_ENTRY_LENGTH", "F22_SMS_ENTRY_ERROR" }) do
    get_param_handle(n)
end
get_param_handle("F22_SMS_ENTRY_ERROR_TEXT"):set("")
-- String handles must exist before native indicator states bind.
for _, n in ipairs({
    "F22_SMS_WEAPON_TEXT",
    "F22_SMS_MODE_TEXT",
    "F22_SMS_FUZE_TEXT",
    "F22_SMS_STATUS_TEXT",
    "F22_SMS_AVAILABLE",
    "F22_SMS_QUANTITY",
    "F22_SMS_INTERVAL_MS",
    "F22_SMS_REMAINING",
}) do
    get_param_handle(n)
end
for i = 1, 5 do
    for _, suffix in ipairs({ "LABEL", "COUNT", "SELECTED" }) do
        get_param_handle("F22_SMS_STORE_" .. i .. "_" .. suffix)
    end
end
for _, n in ipairs({ "F22_SMS_LABEL", "F22_SMS_TYPE4", "F22_SMS_STATUS" }) do
    get_param_handle(n)
end
get_param_handle("F22_AG_GUIDANCE_PROFILE"):set(0)
for _, name in ipairs({
    "RACK_CAPACITY",
    "RACK_COUNT",
    "STATION_LOAD",
    "MISSION_SLOT",
    "MISSION_MODE",
    "SERVICE_ACTIVE",
    "SERVICE_SEQUENCE",
    "TARGET_N",
    "TARGET_U",
    "TARGET_E",
}) do
    get_param_handle("F22_SMS_" .. name)
end
for station = 0, 10 do
    local prefix = string.format("F22_SMS_STATION_%02d_", station)
    get_param_handle(prefix .. "GENERATION")
    get_param_handle(prefix .. "INVENTORY_VALID")
end
-- Native gun telemetry is read-only; declare its display bindings without resetting the producer.
get_param_handle("F22_GUN_AMMO_COUNT")
get_param_handle("F22_GUN_AMMO_VALID")
get_param_handle("F22_AG_GUIDED_SELECTED")
local function target_station()
    local g = ag_stores:group()
    if mode_state == 7 and selected_station >= 0 then
        return selected_station
    end
    for _, station in ipairs(g and g.stations or {}) do
        if station == ag_program_station then
            return station
        end
    end
    return g and g.stations[1] or -1
end
local empty_ground_target = { n = 0, u = 0, e = 0, source = 0, sequence = 0 }
local function ground_output(name, value)
    get_param_handle(name):set(value)
end
local release_status_module = dofile(LockOn_Options.script_path .. "Systems/AG_Release_Status.lua")
release_runtime.status = release_status_module.new(ground_parameter, ground_output)
local target_display = dofile(LockOn_Options.script_path .. "Systems/Store_Target_Display.lua").new(ground_output)
local function delivery_output(name, value)
    ground_output("F22_AG_DELIVERY_TARGET_" .. name, value)
end

local function stored_delivery(station, program)
    local stored = program and program.targets[station] or ag_stores:target(station)
    local point = stored or program and program.live_target
    return point, stored ~= nil
end

local function selected_delivery(station, program, now)
    local point, assigned = stored_delivery(station, program)
    if not point then
        if program or ag_stores:mission_mode(station) ~= 1 then
            return nil, false
        end
        point = target_snapshot.read(ground_parameter, now)
    end
    if not point or not target_snapshot.current(point, ground_parameter, now) then
        return nil, false
    end
    return point, assigned
end

local function ccip_delivery(program, now)
    local point = program and program.ccip_target
    if not point then
        return
    end
    local target = {
        n = point.n,
        u = point.u,
        e = point.e,
        sequence = point.sequence,
        source = 1,
        time = -100,
        epoch = 0,
        request = 0,
        kind = 0,
        live = false,
        observation_known = false,
        observation_sequence = 0,
    }
    if target_snapshot.current(target, ground_parameter, now) then
        return target
    end
end

local function delivery_candidate(station, program, now)
    local group = ag_stores:group()
    if mode_state == 7 and ag_submode == 2 and group and group.guided then
        return ccip_delivery(program, now), false, 3
    end
    local point, assigned = selected_delivery(station, program, now)
    return point, assigned, assigned and 2 or 1
end

local function write_delivery(point, route, now)
    local p = point or empty_ground_target
    if not point then
        route = 0
    end
    delivery_sequence = delivery_sequence >= 16777212 and 2 or delivery_sequence + 2
    delivery_output("PACKET_SEQUENCE", delivery_sequence - 1)
    delivery_output("VALID", 0)
    delivery_output("SOURCE", route)
    delivery_output("N", p.n)
    delivery_output("U", p.u)
    delivery_output("E", p.e)
    delivery_output("SEQUENCE", p.sequence)
    delivery_output("ORIGIN_SOURCE", p.source)
    target_snapshot.publish_metadata(ground_output, "F22_AG_DELIVERY_TARGET_", point)
    delivery_output("PACKET_SCHEMA", 2)
    delivery_output("PACKET_EPOCH", delivery_epoch)
    delivery_output("PACKET_TIME", now or -100)
    delivery_output("VALID", point and 1 or 0)
    delivery_output("PACKET_SEQUENCE", delivery_sequence)
end

local function publish_target_status(station, point, assigned)
    target_display:publish(point)
    local p = point or empty_ground_target
    local source = 0
    if point then
        source = assigned and 2 or 1
    end
    ground_output("F22_SMS_TARGET_STATION", station)
    ground_output("F22_SMS_TARGET_STATION_DISPLAY", station >= 0 and station + 1 or 0)
    ground_output("F22_SMS_TARGET_VALID", point and 1 or 0)
    ground_output("F22_SMS_TARGET_SOURCE", source)
    ground_output("F22_SMS_MISSION_MODE", ag_stores:mission_mode(station))
    ground_output("F22_SMS_TARGET_SEQUENCE", p.sequence)
    ground_output("F22_SMS_TARGET_N", p.n)
    ground_output("F22_SMS_TARGET_U", p.u)
    ground_output("F22_SMS_TARGET_E", p.e)
end

local function publish_delivery_target()
    local now = target_clock()
    local station = target_station()
    local point, assigned, route = delivery_candidate(station, ag_stores.program, now)
    write_delivery(point, route, now)
    publish_target_status(station, point, assigned)
end

local function publish_mission(station)
    local mission = ag_stores:mission(station)
    local lat, lon = mission and mission.latitude, mission and mission.longitude
    if mission and not lat and mission_terrain and mission_terrain.convertMetersToLatLon then
        local ok, latitude, longitude = pcall(mission_terrain.convertMetersToLatLon, mission.n, mission.e)
        if ok and coordinates.valid(latitude, longitude, mission.u) then lat, lon = latitude, longitude end
    end
    local valid = mission and coordinates.valid(lat, lon, mission.u)
    ground_output("F22_SMS_MISSION_GEO_VALID", valid and 1 or 0)
    ground_output("F22_SMS_MISSION_LAT", valid and lat or 0)
    ground_output("F22_SMS_MISSION_LON", valid and lon or 0)
    ground_output("F22_SMS_MISSION_ELEV_FT", mission and mission.u / .3048 or 0)
    ground_output("F22_SMS_MISSION_REVISION", mission and mission.sequence or 0)
    ground_output("F22_SMS_MISSION_GENERATION", ag_stores:generation(station))
end

function release_runtime.load_route_mission()
    if not release_runtime.route_mission then return end
    local loaded = 0
    for _, group in ipairs(ag_stores.groups) do
        if group.supported and group.guided and group.bomb then
            for _, station in ipairs(group.stations) do
                if ag_stores:save_mission(station, 1, release_runtime.route_mission) then
                    ag_stores:select_mission(station, 1)
                    loaded = loaded + 1
                end
            end
        end
    end
    if loaded > 0 then
        release_runtime.route_mission = nil
        ground_output("F22_SMS_CARTRIDGE_STATUS", "LOADED " .. loaded)
        return true
    end
end

local function load_cartridge()
    release_runtime.route_mission = nil
    local cartridge = get_aircraft_property("F22_MISSION_CARTRIDGE")
    if cartridge == nil or cartridge == 0 then
        local index = get_aircraft_property("F22_PP_ROUTE_POINT")
        if type(index) == 'number' and index > 0 then
            local ok, route = false, nil
            if type(get_mission_route) == 'function' then ok, route = pcall(get_mission_route) end
            local point, reason = coordinates.route_point(index, ok and route or nil, mission_terrain)
            release_runtime.route_mission = point
            ground_output("F22_SMS_CARTRIDGE_STATUS", point and "PP LOADING" or reason)
            return point ~= nil
        end
    end
    local records, reason = coordinates.load(cartridge, mission_terrain)
    if not records or ag_stores.target_sequence + #records > 16777215 then
        ground_output("F22_SMS_CARTRIDGE_STATUS", reason or "MISSION CAPACITY")
        return false
    end
    ag_stores:cancel(true)
    ag_stores.missions, ag_stores.targets, ag_stores.mission_slots, ag_stores.mission_modes = {}, {}, {}, {}
    for _, record in ipairs(records) do
        ag_stores:save_mission(record.station, record.slot, record.point)
        if not ag_stores.mission_slots[record.station] then
            ag_stores.mission_slots[record.station] = record.slot
            ag_stores.mission_modes[record.station] = 2
        end
    end
    release_runtime.cartridge_pending = true
    ground_output("F22_SMS_CARTRIDGE_STATUS", "LOADED " .. #records)
    return true
end

-- Cached F22_SMS_* handles; Weapon_System is their only writer, so a value is
-- written only when it changes.
local sms_outputs, sms_values = {}, {}
local function put_sms(n, v)
    if sms_values[n] == v then
        return
    end
    local handle = sms_outputs[n]
    if not handle then
        handle = get_param_handle("F22_SMS_" .. n)
        sms_outputs[n] = handle
    end
    handle:set(v)
    sms_values[n] = v
end
local function publish_stores()
    publish_delivery_target()
    publish_mission(target_station())
    local g, p = ag_stores:group(), ag_stores:profile()
    local entry = ag_stores.entry
    local put = put_sms
    put("ENTRY_FIELD", entry and entry.field or 0)
    put("ENTRY_VALUE", entry and tonumber(entry.buffer) or 0)
    put("ENTRY_LENGTH", entry and #entry.buffer or 0)
    put("ENTRY_ERROR", entry and entry.error or 0)
    put("ENTRY_ERROR_TEXT", ag_stores:entry_error_text())
    put("WEAPON_TEXT", g and string.sub(g.name, 1, 25) or "NO A/G STORES")
    put("MODE_TEXT", ag_submode == 1 and "GUN" or p.mode == 3 and "AUTO" or "CCIP")
    put("FUZE_TEXT", "STORE DEFAULT")
    local status = (ag_stores.failed or ag_stores:unconfirmed()) and 7
        or ag_stores.pending and 6
        or ag_stores.program and 1
        or not g and 2
        or not g.supported and 8
        or p.quantity > g.count and 3
        or p.quantity % p.pair ~= 0 and 9
        or not store_caps.mode_available(g, p.mode) and 4
        or 5
    local text = {
        [1] = "RELEASING",
        [2] = "NO STORE",
        [3] = "QTY EXCEEDS LOAD",
        [4] = "MODE UNAVAILABLE",
        [5] = "PROGRAM SET",
        [6] = "RELEASE PENDING",
        [7] = "RELEASE UNCONFIRMED",
        [8] = "WPN UNAVAIL",
        [9] = "CHECK PAIR QTY",
    }
    if status == 7 and ag_stores.last_outcome and ag_stores.last_outcome.outcome == "late_confirmed" then
        text[7] = "LATE RELEASE CONFIRMED"
    end
    if status == 1 or status == 5 and release_runtime.input_down then
        text[status] = release_status_module.label(ground_parameter("F22_AG_RELEASE_INHIBIT_REASON")) or text[status]
    end
    put("STATUS", status)
    put("STATUS_TEXT", text[status])
    put("AVAILABLE", g and g.count or 0)
    local station_info = station_infos[target_station()]
    local pp_cap = store_caps.describe(station_info)
    put("PP_AVAILABLE", pp_cap and pp_cap.supported and pp_cap.guided and pp_cap.bomb and 1 or 0)
    put("RACK_CAPACITY", g and g.rack_capacity or 0)
    put("RACK_COUNT", g and g.rack_capacity and #g.stations or 0)
    put("STATION_LOAD", station_info and station_info.count or 0)

    put("READY_COUNT", ag_stores:ready_count())
    put("FUZE_PROGRAMMABLE", 0)
    put("SELECTED_INDEX", g and g.index or 0)
    put("QUANTITY", p.quantity)
    put("INTERVAL_MS", p.interval * 1000)
    put("INTERVAL_MODE", p.interval_mode)
    put("SPACING_FT", p.spacing_ft)
    put("PROFILE", ag_stores:profile_index())
    put("PULSES", p.quantity / p.pair)
    put("PAIR", p.pair)
    put("MISSION_SLOT", ag_stores.mission_slots[target_station()] or 1)
    put("SERVICE_ACTIVE", ag_stores.servicing and 1 or 0)
    put("SERVICE_SEQUENCE", ag_stores.service_sequence)
    put("RELEASE_PENDING", ag_stores.pending and 1 or 0)
    put("RELEASE_FAILED", (ag_stores.failed or ag_stores:unconfirmed()) and 1 or 0)
    put("REMAINING", ag_stores.program and ag_stores.program.remaining or 0)
    put("LABEL", g and g.label or 0)
    put("TYPE4", g and g.type4 or 0)
    for i = 1, 3 do
        put("MODE_AVAILABLE_" .. i, store_caps.mode_available(g, i) and 1 or 0)
    end
    local first = math.max(1, math.min(#ag_stores.groups - 4, (g and g.index or 1) - 2))
    for i = 1, 5 do
        local row = ag_stores.groups[first + i - 1]
        local prefix = "STORE_" .. i .. "_"
        put(prefix .. "LABEL", row and row.label or 0)
        put(prefix .. "COUNT", row and row.count or 0)
        put(prefix .. "INDEX", row and row.index or 0)
        put(prefix .. "SELECTED", ag_submode ~= 1 and row and row.key == ag_stores.selected and 1 or 0)
    end
    for i = 0, 10 do
        local cap = store_caps.describe(station_infos[i])
        local prefix = string.format("STATION_%02d_", i)
        put(prefix .. "LABEL", cap and cap.label or 0)
        put(prefix .. "COUNT", cap and cap.count or 0)
        put(prefix .. "ACTIVE", i == target_station() and 1 or 0)
        put(prefix .. "TARGET_VALID", ag_stores:target(i) and 1 or 0)
        put(prefix .. "PRESENT", cap and 1 or 0)
        put(prefix .. "SELECTED", cap and cap.key == ag_stores.selected and 1 or 0)
        put(prefix .. "GENERATION", ag_stores:generation(i))
        put(prefix .. "INVENTORY_VALID", ag_stores.stations[i] and ag_stores.stations[i].valid and 1 or 0)
    end
end

local function newest_ground_shot(frame, pending)
    if not frame or not pending then return end
    for i = #frame.events, 1, -1 do
        local event = frame.events[i]
        if event.SEQUENCE <= pending.sequence then return end
        if event.STATION == pending.station and event.MODE == 7 and event.TYPE == pending.type4 then
            return { sequence = event.SEQUENCE, id = event.ID, station = event.STATION,
                mode = event.MODE, type4 = event.TYPE, time = event.TIME }
        end
    end
end

local function acknowledge_release(now)
    local frame = release_runtime.launch_events.read(ground_parameter, now)
    if frame then release_runtime.launch_sequence = frame.newest end
    for station = 0, 10 do
        local request = ag_stores.history[station]
        if request and request.outcome == "unresolved" then
            if ag_stores:reconcile(newest_ground_shot(frame, request), now) then
                release_runtime.hold_clearance(station, now)
            end
        end
    end
    local accepted, complete, q = ag_stores:acknowledge(station_infos, now, newest_ground_shot(frame, ag_stores.pending))
    if accepted == nil then
        return
    end
    if accepted then
        ag_release_sequence = ag_release_sequence + 1
        get_param_handle("F22_AG_RELEASE_SEQUENCE"):set(ag_release_sequence)
        release_runtime.hold_clearance(q.station, now)
    end
    if not accepted or complete then
        pickle_consumed = true
        weapon_release_state = 0
        pickle_pos = 0
    end
    if log and log.write then
        log.write(
            "F22_AG_RELEASE_ACK",
            log.INFO,
            string.format(
                "t=%.3f accepted=%s station=%d requested=%.3f sequence=%d evidence=%d "
                .. "native_id=%d native_sequence=%d native_time=%.3f complete=%s count_before=%d count_now=%d",
                now,
                tostring(accepted),
                q.station,
                q.time,
                ag_release_sequence,
                q.evidence or 0,
                q.native_id or 0,
                q.native_sequence or 0,
                q.native_time or 0,
                tostring(complete),
                q.count,
                station_infos[q.station] and station_infos[q.station].count or -1
            )
        )
    end
end
-- The display owns manual ground-service selection. Airborne carriage follows
-- the selected payload, independently of the display's faster refresh cadence.
local function active_bay(ground_contact, station, manual_selection)
    if ground_contact or station < 0 then
        return manual_selection
    end
    if station == 0 then
        return 1
    end
    if station == 1 or station == 9 then
        return 0
    end
    if station == 10 then
        return 3
    end
    return 2
end

local function matches_munition(infos, station, same_munition)
    if not same_munition then return true end
    local selected = infos[selected_station]
    if not selected then return false end
    return store_caps.key(infos[station]) == store_caps.key(selected)
end

local function choose_station(native, step, same_munition)
    if not native_ready or not native or type(native.select_station) ~= "function" then
        withdraw_native()
        return false
    end
    local eligible = {}
    local total = 0
    local infos = {}
    local reads = 0
    for i = 0, 10 do
        local ok, info = pcall(function()
            return native:get_station_info(i)
        end)
        if ok then
            reads = reads + 1
            infos[i] = info
        end
    end
    if reads == 0 then
        withdraw_native()
        return false
    end
    infos = ag_stores:refresh(infos)
    station_infos = infos
    vehicle_inventory_stamp = physical_supply.valid and physical_supply.stamp or -1
    local group = ag_stores:group()
    for i = 0, 10 do
        local info = infos[i]
        local kind = store_kind(info)
        local matches = kind == mode_state
        if mode_state == 7 then
            matches = false
            for _, station in ipairs(group and group.supported and group.stations or {}) do
                if station == i and ag_stores:station_ready(i) then
                    matches = true
                end
            end
        end
        if matches and matches_munition(infos, i, same_munition) then
            eligible[#eligible + 1] = i
            total = total + (info.count or 0)
        end
    end
    get_param_handle("F22_WEAPON_CATEGORY_COUNT"):set(total)
    local next_station = eligible[1] or -1
    if mode_state == 7 and selected_station < 0 then
        for _, station in ipairs(eligible) do
            if station == ag_program_station then
                next_station = station
            end
        end
    end
    for j, id in ipairs(eligible) do
        if id == selected_station then
            next_station = step and eligible[j % #eligible + 1] or id
            break
        end
    end
    if mode_state == 5 or mode_state == 1 or (mode_state == 7 and ag_submode == 1) then
        next_station = -1
    end
    if selected_station ~= next_station then
        if mode_state == 7 then
            get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
        end
        local ok, result = pcall(native.select_station, native, next_station)
        if not ok or result == false or result == 0 then
            withdraw_native()
            return false
        end
        selected_station = next_station
    end
    acknowledge_release(type(get_model_time) == "function" and get_model_time() or diagnostic_clock)
    if mode_state == 7 and selected_station >= 0 then
        ag_program_station = selected_station
    end
    get_param_handle("F22_WEAPON_STATION"):set(selected_station)
    local info = infos[selected_station]
    local w = info and info.weapon or {}
    local selected = store_caps.selected(infos, selected_station, mode_state, ag_submode == 1)
    if mode_state == 7 and ag_submode ~= 1 and not info and group then
        selected.name = group.hud or group.identity or group.name
    end
    get_param_handle("F22_WEAPON_NAME"):set(selected.hud ~= "" and selected.hud or selected.name)
    get_param_handle("F22_WEAPON_EMPTY_TEXT"):set(mode_state == 3 and "NO SRM" or "NO MRM")
    get_param_handle("F22_WEAPON_COUNT"):set(selected.count)
    get_param_handle("F22_WEAPON_SELECTED_VALID"):set(selected_station >= 0 and 1 or 0)
    get_param_handle("F22_WEAPON_KIND"):set(selected.kind or 0)
    get_param_handle("F22_WEAPON_SUPPORTED"):set(selected.supported and 1 or 0)
    get_param_handle("F22_WEAPON_TYPE4"):set(w.level4 or 0)
    release_runtime.select_mrm(w.level4 or 0, selected_station, mode_state == 2 and selected.visual_profile or 0)
    publish_control_state()
    local bomb = mode_state == 7 and selected_station >= 0 and w.level2 == 5
    get_param_handle("F22_AG_BOMB_SELECTED"):set(bomb and 1 or 0)
    get_param_handle("F22_AG_GUIDED_SELECTED"):set(bomb and w.level3 == 36 and 1 or 0)
    get_param_handle("F22_AG_GUIDANCE_PROFILE"):set(bomb and (selected.guidance_profile or 1) or 0)
    get_param_handle("F22_AG_WEAPON_TYPE3"):set(bomb and w.level3 or 0)
    get_param_handle("F22_AG_WEAPON_TYPE4"):set(bomb and w.level4 or 0)
    if bomb and ag_first_selection then
        ag_submode = ag_stores:profile().mode
        ag_first_selection = false
    end
    publish_stores()
    get_param_handle("F22_IR_STATION"):set(mode_state == 3 and selected_station or -1)
    get_param_handle("F22_IR_STORE_GENERATION"):set(ir_instance_generation(selected_station))
    for level = 1, 4 do
        get_param_handle("F22_IR_TYPE" .. level):set(w["level" .. level] or 0)
    end
    get_param_handle("F22_IR_AIM9X_PROFILE"):set(mode_state == 3 and ir_seeker_module.profile(info) or 0)
    -- AIM-9X Block II (lock-on-after-launch): its side door stays closed until launch.
    release_runtime.srm.input.loal = mode_state == 3 and release_runtime.bay_logic.loal(info)
    return true
end
-- Declare a complete invalid/empty display snapshot before indicators bind.
publish_stores()
for _, name in ipairs({
    "HUD_IR_SEEKER_X_SLOPE",
    "HUD_IR_SEEKER_Y_SLOPE",
    "HUD_IR_SEEKER_AVAILABLE",
    "HUD_IR_SEEKER_VALID",
}) do
    get_param_handle(name):set(0)
end

function post_initialize()
    release_runtime.mrm.visual, release_runtime.mrm.held, release_runtime.mrm.sequence = false, false, 2
    release_runtime.select_mrm(0, -1, 0)
    local old = ground_parameter("F22_AG_DELIVERY_TARGET_PACKET_EPOCH")
    delivery_epoch = type(old) == "number" and old == old and old >= 0 and old < 16777215 and old % 1 == 0 and old + 1
        or 1
    reset_ir_feedback()
    trigger_input:reset()
    equipment_held = {}
    ag_stores = dofile(LockOn_Options.script_path .. "Systems/AG_Stores.lua").new()
    marker_assign = dofile(LockOn_Options.script_path .. "Systems/AG_Marker_Assign.lua").new()
    release_runtime.cartridge_pending = false
    load_cartridge()
    mode_state, master_arm_state = 1, 0
    fire_z_weapons, first_state, weapon_release_state, air_oride = 0, 0, 0, 0
    detent_pos, pickle_pos, release_baseline = 0, 0, 0
    ag_consent_target, pickle_consumed = nil, false
    release_runtime.input_down = false
    release_runtime.main_clear_until = 0
    release_runtime.bay_clock = nil
    release_runtime.bay:reset()
    release_runtime.srm.open, release_runtime.srm.release, release_runtime.srm.input.loal = false, false, false
    release_runtime.srm.uncage, release_runtime.srm.pending, release_runtime.srm.was_caged = false, false, true
    release_runtime.launch_sequence = 0
    caged, gun_command_active, native_pickle_active = true, false, false
    selected_station, ag_program_station, station_refresh = -1, -1, 0
    physical_supply:update()
    get_param_handle("F22_IR_EXPOSURE_VALID"):set(0)
    get_param_handle("F22_IR_EXPOSED"):set(0)
    get_param_handle("F22_IR_RELEASE_REQUEST"):set(0)
    publish_control_state()
    -- Initial bay door state (args 600-602), BAY_OPTION and GROUND_ORIDE are
    -- owned by MFD_System post_initialize (mission option BAY_DOOR_OPTION).
    -- update() below only moves the doors from their current positions.
end

local function cancel_release()
    trigger_input:cancel()
    local held = weapon_release_state == 1
    ag_stores:cancel(true)
    weapon_release_state, pickle_pos, fire_z_weapons, first_state = 0, 0, 0, 0
    pickle_consumed = held or pickle_consumed
    ag_consent_target = nil
    native_command(85)
    native_command(351)
    native_pickle_active, gun_command_active = false, false
    get_param_handle("F22_IR_RELEASE_REQUEST"):set(0)
    publish_control_state()
end
withdraw_native = function()
    delivery_epoch = delivery_epoch >= 16777215 and 1 or delivery_epoch + 1
    if ag_stores.pending then
        ag_stores:fail_request()
    end
    cancel_release()
    native_ready = false
    selected_station, station_refresh = -1, 0
    release_runtime.select_mrm(0, -1, 0)
    publish_control_state()
    station_infos = ag_stores:refresh({})
    vehicle_inventory_stamp = -1
    if native_arm then
        native_command(283)
        native_arm = false
    end
    for _, name in ipairs({
        "F22_WEAPON_BACKEND_READY",
        "F22_WEAPON_SELECTED_VALID",
        "F22_WEAPON_SUPPORTED",
        "F22_WEAPON_COUNT",
        "F22_WEAPON_CATEGORY_COUNT",
        "F22_AG_SOLUTION_VALID",
        "F22_AG_GUIDANCE_CACHE_VALID",
        "F22_IR_EXPOSURE_VALID",
        "F22_IR_EXPOSED",
        "F22_IR_RELEASE_REQUEST",
    }) do
        get_param_handle(name):set(0)
    end
    get_param_handle("F22_WEAPON_STATION"):set(-1)
    get_param_handle("F22_WEAPON_NAME"):set("")
    publish_stores()
end

local function native_device()
    local ok, native = false, nil
    if type(GetDevice) == "function" then
        ok, native = pcall(GetDevice, devices.WEAPON_NATIVE)
    end
    local shape = type(native) == "table" or type(native) == "userdata"
    native_ready = ok
            and shape
            and type(native.get_station_info) == "function"
            and type(native.select_station) == "function"
        or false
    if not native_ready then
        withdraw_native()
    end
    get_param_handle("F22_WEAPON_BACKEND_READY"):set(native_ready and 1 or 0)
    return native_ready and native or nil
end

local function withdraw_physical_consent()
    if
        weapon_release_state == 1
        or fire_z_weapons == 1
        or first_state == 1
        or ag_stores.program
        or native_pickle_active
        or gun_command_active
    then
        local entry = ag_stores.entry
        cancel_release()
        if physical_supply.electrical then
            ag_stores.entry = entry
        end
    end
    if native_arm then
        native_command(283)
        native_arm = false
    end
    get_param_handle("F22_IR_EXPOSURE_VALID"):set(0)
    get_param_handle("F22_IR_EXPOSED"):set(0)
    get_param_handle("F22_IR_RELEASE_REQUEST"):set(0)
    -- Sole consent writer; evaluates to 0 without mission power.
    publish_control_state()
end

local function refresh_physical_supply()
    local owned, generation = physical_supply.owned, physical_supply.generation
    physical_supply:update()
    local replaced = physical_supply.owned
        and physical_supply.valid
        and (not owned or generation ~= physical_supply.generation)
    if replaced or not physical_supply.mission then
        withdraw_physical_consent()
    end
    if replaced then
        caged = true
        selected_station = -2
        station_refresh = 0
        get_param_handle("F22_AG_GUIDANCE_CACHE_VALID"):set(0)
        get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
    end
end

function CockpitEvent(event, _)
    if
        event == "WeaponRearmFirstStep"
        or event == "WeaponRearmComplete"
        or event == "UnlimitedWeaponStationRestore"
    then
        cancel_release()
        ag_stores:service(event ~= "WeaponRearmFirstStep")
        caged = true
        selected_station = -2
        station_refresh = 0
        get_param_handle("F22_AG_GUIDANCE_CACHE_VALID"):set(0)
        get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
        get_param_handle("F22_IR_STORE_GENERATION"):set(-ag_stores.service_sequence - 1)
        publish_stores()
    end
end

local function committed_entry_value(field)
    local profile = ag_stores:profile()
    if field == 1 then
        return profile.quantity
    elseif field == 2 then
        return profile.interval * 1000
    elseif field == 3 then
        return profile.spacing_ft
    elseif field == 4 then
        return profile.quantity / profile.pair
    elseif field == 5 then
        return profile.pair
    end
end

local function correlated_commit(sequence)
    local command, wanted = entry_transactions:take(sequence)
    if not command then
        return
    end
    if command == 11125 then
        local function field(name) return ground_parameter("F22_PP_ENTRY_" .. name) end
        local station, slot = target_station(), ag_stores.mission_slots[target_station()] or 1
        local previous = ag_stores:mission(station, slot)
        local cap = store_caps.describe(station_infos[station])
        local context = parameters.MAIN_POWER:get() > .5 and (mode_state == 1 or mode_state == 7)
            and ground_parameter("F22_SMS_PROGRAM_PAGE") > .5 and not ag_stores.servicing
            and cap and cap.guided and cap.bomb and field("STATION") == station and field("SLOT") == slot
            and field("GENERATION") == ag_stores:generation(station)
            and field("REVISION") == (previous and previous.sequence or 0) and wanted == slot
        local point = context and coordinates.point(field("LAT"), field("LON"), field("ELEV_FT") * .3048, mission_terrain)
        local accepted = point and ag_stores:save_mission(station, slot, point)
        if accepted then cancel_release(); ag_stores:select_mission(station, slot) end
        entry_transactions:finish(sequence, accepted, accepted and ag_stores.target_sequence or 0)
        publish_stores()
        return
    end
    local entry = ag_stores.entry
    local context = (mode_state == 1 or mode_state == 7)
        and parameters.MAIN_POWER:get() > 0.5
        and get_param_handle("F22_SMS_PROGRAM_PAGE"):get() > 0.5
    local field = entry and entry.field
    local valid = command == 10979 and context and entry and tonumber(entry.buffer) == wanted
    local accepted = valid and ag_stores:commit() or false
    entry_transactions:finish(sequence, accepted, accepted and committed_entry_value(field) or 0)
    publish_stores()
end

local function set_mrm_visual(visual)
    if mode_state ~= 2 or release_runtime.mrm.visual == visual then return end
    cancel_release()
    release_runtime.mrm.visual = visual
    release_runtime.mrm.sequence = release_runtime.mrm.sequence % 16777214 + 2
    publish_control_state()
end

local function restore_ground_weapon()
    if mode_state ~= 7 or ag_submode ~= 1 then return end
    cancel_release()
    ag_submode = ag_stores:profile().mode
    ag_first_selection = false
    selected_station, station_refresh = -2, 0
    get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
end

local function handle_command(command, value)
    if command == 10817 then
        if value == 1 then restore_ground_weapon() end
        return
    end
    if command == 10814 then
        local down = type(value) == "number" and value > 0.5
        local pressed = down and not release_runtime.mrm.held
        release_runtime.mrm.held = down
        if pressed and mode_state == 2 then
            set_mrm_visual(not release_runtime.mrm.visual)
        end
        return
    end
    if command == 10815 then
        -- Absolute TARGET request from the acquisition-pattern controls.
        if value == 1 then set_mrm_visual(false) end
        return
    end
    local trigger_permitted = native_ready
        and not ag_stores.servicing
        and physical_supply.mission
        and master_arm_state == 1
        and parameters.WoW:get() < 0.5
    if trigger_input:input(command, value, trigger_permitted) then
        first_state, fire_z_weapons = trigger_input:state()
        detent_pos = fire_z_weapons == 1 and 1 or first_state * 0.5
        if fire_z_weapons == 0 and gun_command_active then
            native_command(85)
            gun_command_active = false
        end
        return
    end
    if command == 11800 then
        correlated_commit(value)
        return
    end
    if command == 11121 or command == 11122 or command == 11123 then
        local down = decode_input_value(value, devices.WEAPON_SYSTEM) > 0.5
        local previous = equipment_held[command]
        equipment_held[command] = down
        if not down or previous or parameters.MAIN_POWER:get() < 0.5 then
            return
        end
        cancel_release()
        local station = target_station()
        if command == 11123 then
            load_cartridge()
        elseif command == 11122 then
            ag_stores:select_mode(station, ag_stores:mission_mode(station) == 1 and 2 or 1)
        else
            local slot = (ag_stores.mission_slots[station] or 1) % coordinates.slots + 1
            ag_stores:select_mission(station, slot)
        end
        publish_control_state()
        publish_stores()
        return
    end
    if command == emer_jet then
        local down = decode_input_value(value, devices.WEAPON_SYSTEM) > 0.5
        local previous = equipment_held[command]
        equipment_held[command] = down
        if down and not previous then
            cancel_release()
            dispatch_action(nil, PlaneJettisonWeapons)
        end
        return
    end
    if command == PlaneJettisonWeapons or command == PlaneJettisonFuelTanks then
        cancel_release()
    end
    if command >= 10975 and command <= 10980 or command == 10985 or command == 10986 or command == 10990 then
        local context = (mode_state == 7 or mode_state == 1)
            and parameters.MAIN_POWER:get() > 0.5
            and get_param_handle("F22_SMS_PROGRAM_PAGE"):get() > 0.5
        if command == 10980 or not context then
            ag_stores.entry = nil
            publish_stores()
            return
        end
        if command == 10975 or command == 10976 or command == 10985 or command == 10986 or command == 10990 then
            if decode_input_value(value, devices.WEAPON_SYSTEM) <= 0 then
                return
            end
            local was_held = weapon_release_state == 1
            weapon_release_state = 0
            pickle_pos = 0
            pickle_consumed = was_held or pickle_consumed
            native_command(351)
            native_pickle_active = false
            ag_stores:begin_entry(
                command == 10975 and 1
                    or command == 10976 and 2
                    or command == 10985 and 3
                    or command == 10990 and 5
                    or 4
            )
        elseif command == 10977 then
            ag_stores:digit(value)
        elseif command == 10978 then
            ag_stores:backspace()
        elseif command == 10979 then
            ag_stores:commit()
        end
        publish_stores()
        return
    end
    if command == 10991 or command == 10992 then
        local down = decode_input_value(value, devices.WEAPON_SYSTEM) > 0.5
        if down and parameters.MAIN_POWER:get() > 0.5 then
            local markers, now = release_runtime.map_markers(), target_clock()
            local done
            if command == 10992 then
                done = marker_assign:clear(ag_stores, now)
            else
                done = marker_assign:assign(ag_stores, markers, now)
            end
            if done then
                get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
                publish_stores()
            end
            release_runtime.publish_marker_assign(markers)
        end
        return
    end
    if command == 10987 or command == 10988 then
        local down = decode_input_value(value, devices.WEAPON_SYSTEM) > 0.5
        if down and parameters.MAIN_POWER:get() > 0.5 and (mode_state == 7 or mode_state == 1) then
            local station = target_station()
            local held = weapon_release_state == 1
            weapon_release_state = 0
            pickle_pos = 0
            pickle_consumed = held or pickle_consumed
            native_command(351)
            native_pickle_active = false
            if command == 10988 then
                ag_stores:clear_target(station)
            else
                local point = target_snapshot.read(ground_parameter, target_clock())
                if point then
                    ag_stores:capture_target(station, point)
                end
            end
            get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
            publish_stores()
        end
        return
    end
    -- Store edits cancel a pending release before changing its immutable program.
    if command >= 10970 and command <= 10974 or command >= 10981 and command <= 10984 then
        local down = decode_input_value(value, devices.WEAPON_SYSTEM) > 0.5
        if down and (mode_state == 7 or mode_state == 1) then
            local was_held = weapon_release_state == 1
            ag_stores:cancel()
            weapon_release_state = 0
            pickle_pos = 0
            pickle_consumed = was_held or pickle_consumed
            native_command(351)
            native_pickle_active = false
            if command == 10970 or command == 10971 or command == 10981 then
                if command == 10981 then
                    ag_stores:select(math.floor(value + 0.5))
                else
                    ag_stores:step(command == 10970 and -1 or 1)
                end
                ag_submode = ag_stores:profile().mode
                selected_station = -2
                station_refresh = 0
            else
                ag_stores:edit(
                    command == 10972 and "less"
                        or command == 10973 and "more"
                        or command == 10974 and "interval"
                        or command == 10982 and "profile"
                        or command == 10983 and "unit"
                        or "pair"
                )
                ag_submode = ag_stores:profile().mode
            end
            publish_stores()
        end
        return
    end
    -- Absolute private controls prevent repeated/late releases from toggling fire ON.
    if command == 10800 then
        if value == 1 or value == 2 or value == 3 or value == 5 or value == 7 then
            local held = weapon_release_state == 1
            trigger_input:cancel()
            ag_stores:cancel()
            mode_state = value
            if value == 2 then set_mrm_visual(false) end
            fire_z_weapons = 0
            first_state = 0
            weapon_release_state = 0
            pickle_consumed = held or pickle_consumed
            if value == 7 then
                ag_first_selection = true
            end
            parameters.HUD_MODE:set(value)
            native_command(85)
            native_command(351)
            gun_command_active = false
            native_pickle_active = false
            selected_station = -2
            station_refresh = 0
        end
        return
    elseif command == 10803 then
        if value > 0 and mode_state == 7 and ag_submode == 1 then
            weapon_release_state = 0
            pickle_pos = 0
            return
        end
        if value <= 0 then
            ag_stores:cancel(true)
            pickle_consumed = false
            ag_consent_target = nil
        elseif weapon_release_state == 0 and not pickle_consumed then
            release_baseline = get_param_handle("F22_WEAPON_CATEGORY_COUNT"):get()
            ag_consent_target = nil
            if mode_state == 7 then
                local now = type(get_model_time) == "function" and get_model_time() or diagnostic_clock
                local point = target_snapshot.read(ground_parameter, now)
                ag_consent_target = ag_submode == 3 and point and point.sequence or nil
                local group = ag_stores:group()
                local guided_ccip = ag_submode == 2 and group and group.guided
                local captured = guided_ccip and ccip_target.capture(ground_parameter, now, selected_station)
                if guided_ccip and not captured then
                    pickle_consumed = true
                elseif not ag_stores:start(now, ag_consent_target, point) then
                    pickle_consumed = true
                elseif guided_ccip then
                    ag_stores.program.ccip_target = captured
                end
                publish_delivery_target()
            end
        end
        weapon_release_state = value > 0 and not pickle_consumed and 1 or 0
        pickle_pos = weapon_release_state
        if weapon_release_state == 0 then
            native_command(351)
            native_pickle_active = false
        end
        return
    elseif command == 10804 or command == 10816 then
        -- The MFD forwards both DOWN and UP. UP must not step back to the
        -- previous rack or cancel a program begun after the selection.
        local down = decode_input_value(value, devices.WEAPON_SYSTEM)
        if down <= 0.5 then
            return
        end
        if mode_state == 1 then
            local g = ag_stores:group()
            local current = target_station()
            for i, station in ipairs(g and g.stations or {}) do
                if station == current then
                    ag_program_station = g.stations[i % #g.stations + 1]
                    break
                end
            end
            ag_stores.entry = nil
            publish_stores()
        else
            if mode_state == 7 then
                local held = weapon_release_state == 1
                ag_stores:cancel()
                weapon_release_state = 0
                pickle_pos = 0
                pickle_consumed = held or pickle_consumed
                native_command(351)
                native_pickle_active = false
            end
            local ok, native = pcall(GetDevice, devices.WEAPON_NATIVE)
            if ok and native and native_ready then
                choose_station(native, true, command == 10816)
            end
        end
        return
    elseif command == 10805 then
        caged = not caged
        return
    elseif command == 10806 then
        master_arm_state = value > 0 and 1 or 0
        return
    elseif command == 10807 or command == 10808 or command == 10809 or command == 10813 then
        local down = decode_input_value(value, devices.WEAPON_SYSTEM) > 0.5
        if down and (mode_state == 7 or mode_state == 1) then
            if command == 10813 and ag_submode == 1 then
                return
            end
            local requested = command == 10813 and (ag_submode == 2 and 3 or 2) or command - 10806
            if requested ~= 1 and not store_caps.mode_available(ag_stores:group(), requested) then
                return
            end
            local held = weapon_release_state == 1
            ag_submode = requested
            trigger_input:cancel()
            ag_stores:cancel()
            ag_first_selection = false
            station_refresh = 0
            selected_station = -2
            get_param_handle("F22_AG_SOLUTION_VALID"):set(0)
            if ag_submode ~= 1 then
                ag_stores:profile().mode = ag_submode
            end
            weapon_release_state = 0
            pickle_pos = 0
            pickle_consumed = held or pickle_consumed
            fire_z_weapons = 0
            native_command(85)
            native_command(351)
            gun_command_active = false
            native_pickle_active = false
        end
        return
    end
    if command == 10024 and parameters.MAIN_POWER:get() == 1 then
        air_oride = 1 - air_oride
    end
    -- Legacy master-mode keys obey the same captured-consent boundary.
    if
        command == PlaneModeNAV
        or command == PlaneModeBVR
        or command == PlaneModeVS
        or command == PlaneModeBore
        or command == PlaneModeFI0
        or command == PlaneModeCannon
        or command == PlaneModeGround
    then
        trigger_input:cancel()
        fire_z_weapons, first_state = 0, 0
        local held = weapon_release_state == 1
        ag_stores:cancel(true)
        weapon_release_state = 0
        pickle_pos = 0
        pickle_consumed = held or pickle_consumed
        native_command(351)
        native_pickle_active = false
    end
    if command == PlaneModeNAV then
        mode_state = 1
    elseif command == PlaneModeBVR then
        mode_state = 2
    elseif command == PlaneModeVS or command == PlaneModeBore or command == PlaneModeFI0 then
        if mode_state ~= 5 then
            mode_state = 3
        end
    elseif command == PlaneModeCannon then
        mode_state = 5
    elseif command == PlaneModeGround then
        mode_state = 7
        ag_first_selection = true
    elseif command == ChangeReleaseMode and mode_state == 7 then
        handle_command(10813, 1)
        return
    end
    if (command == 10007 or command == 10008 or command == master_arm_switch) and master_arm_state == 0 then
        master_arm_state = 1
    elseif (command == 10007 or command == 10008 or command == master_arm_switch) and master_arm_state == 1 then
        master_arm_state = 0
    end

end

function SetCommand(command, value)
    local received_command = command
    if command == 10026 then
        command = 10803 -- Saved legacy release input enters the same program owner.
        if value == nil then value = release_runtime.input_down and 0 or 1 end
    end
    if command == 10803 then release_runtime.input_down = value > 0 end
    refresh_physical_supply()
    native_device()
    if not native_ready and command == 10803 and (value == nil or value > 0) then
        pickle_consumed = true
    end
    handle_command(command, value)
    -- A press received while unavailable must not survive even if power
    -- returns before the next update callback.
    if not physical_supply.mission then
        withdraw_physical_consent()
    end
    if not native_ready then
        withdraw_native()
    end
    -- Cancellation and SAFE must reach the native callback guard within this
    -- input call, rather than leaving old consent/arm visible for 20 ms.
    if
        master_arm_state == 0
        and (
            weapon_release_state == 1
            or ag_stores.program
            or ag_stores.pending
            or fire_z_weapons == 1
            or first_state == 1
            or gun_command_active
        )
    then
        local entry = ag_stores.entry
        cancel_release()
        ag_stores.entry = entry
    end
    publish_control_state()
    if command == 10803 then
        release_runtime.status.input(target_clock(), received_command, value, weapon_release_state == 1, pickle_consumed)
    end
end

function update()
    refresh_physical_supply()
    local debug_log = weapon_debug_handle:get() > 0.5 and log and log.write
    if debug_log and diagnostic_clock >= next_missile_diag then
        next_missile_diag = diagnostic_clock + 1
        local function r(n)
            return get_param_handle(n):get()
        end
        if log and log.write then
            log.write(
                "F22_MISSILE_DIAG",
                log.INFO,
                string.format(
                    "data=%.0f min=%.1f max=%.1f speed=%.1f life=%.1f seq=%.0f id=%.0f target=%.0f mode=%.0f alive=%.0f active=%.0f active_range=%.1f pos=(%.1f,%.1f,%.1f)",
                    r("F22_MISSILE_DATA_VALID"),
                    r("F22_MISSILE_NATIVE_MIN"),
                    r("F22_MISSILE_NATIVE_MAX"),
                    r("F22_MISSILE_AVERAGE_SPEED"),
                    r("F22_MISSILE_LIFETIME"),
                    r("F22_LAUNCH_SEQUENCE"),
                    r("F22_SHOT_01_ID"),
                    r("F22_SHOT_01_TARGET"),
                    r("F22_SHOT_01_MODE"),
                    r("F22_SHOT_01_ALIVE"),
                    r("F22_SHOT_01_ACTIVE"),
                    r("F22_SHOT_01_ACTIVE_RANGE"),
                    r("F22_SHOT_01_N"),
                    r("F22_SHOT_01_U"),
                    r("F22_SHOT_01_E")
                )
            )
        end
    end
    local native = native_device()
    local native_permitted = not ag_stores.servicing
        and native_ready
        and master_arm_state == 1
        and physical_supply.mission
        and parameters.WoW:get() < 0.5
    if native_arm ~= native_permitted then
        native_command(283)
        native_arm = native_permitted
    end
    station_refresh = station_refresh - update_time_step
    if native_ready and station_refresh <= 0 then
        choose_station(native, false)
        station_refresh = 0.25
        if
            mode_state ~= 7
            and weapon_release_state == 1
            and get_param_handle("F22_WEAPON_CATEGORY_COUNT"):get() < release_baseline
        then
            pickle_consumed = true
            weapon_release_state = 0
            pickle_pos = 0
        end
    end
    if release_runtime.route_mission and native_ready then
        if release_runtime.load_route_mission() then publish_stores() end
    end
    do
        local markers = release_runtime.map_markers()
        if marker_assign:update(ag_stores, markers) then publish_stores() end
        release_runtime.publish_marker_assign(markers)
    end
    if release_runtime.cartridge_pending and native_ready then
        for station, slot in pairs(ag_stores.mission_slots) do ag_stores:select_mission(station, slot) end
        release_runtime.cartridge_pending = false
        publish_stores()
    end
    -- Weapon selection cages the new seeker. Radar acquisition never uncages it.
    if mode_state ~= previous_mode then
        caged = true
    end
    previous_mode = mode_state
    parameters.HUD_MODE:set(mode_state) -- Single master-mode value read by the native weapon adapter.
    -- Native weapon service supplies the payload and independent IR seeker.
    if native_ready then
        if not pointer_logged and log and log.write then
            log.write("F22_NATIVE_BRIDGE", log.INFO, "weapon link=" .. tostring(native.link))
            pointer_logged = true
        end
        -- IR seeker radar slaving is native only: NativeSidewinder.cpp slaves the
        -- seeker to +F22N_RADAR_STT_AZIMUTH/ELEVATION (same sign as the radar STT
        -- line of sight). The former negated WS_IR_MISSILE_SEEKER_DESIRED_* Lua
        -- output was not consumed (06-M7, DCS log 2026-12-09).
    end
    -- A commanded Block II launch frees the seeker to acquire (see the bay sequencer below).
    get_param_handle("F22_IR_CAGED"):set(caged and not release_runtime.srm.uncage and 1 or 0)
    get_param_handle("HUD_IR_BACKEND_READY"):set(get_param_handle("F22_IR_API_READY"):get())
    local ir_now = type(get_model_time) == "function" and get_model_time() or diagnostic_clock
    local ir_az, ir_el, ir_feedback =
        ir_seeker:update(mode_state == 3 and physical_supply.mission, update_time_step, ir_now)
    local ir_available, ir_locked = ir_feedback.available, ir_feedback.locked
    local ir_inhibit = warning_audio_inhibit()
    local audio_ok, audio_error = pcall(
        ir_audio.update,
        ir_audio,
        mode_state == 3 and ir_available,
        get_param_handle("F22_IR_TYPE4"):get(),
        ir_feedback.strength,
        ir_az or 0,
        ir_el or 0,
        get_param_handle("F22_IR_AIM9X_PROFILE"):get() > 0.5,
        ir_inhibit
    )
    get_param_handle("F22_IR_AUDIO_READY"):set(audio_ok and 1 or 0)
    -- An unavailable sound resource must not stop stores, sensors, or displays.
    if not audio_ok and not ir_audio.reported then
        ir_audio.reported = true
        if log and log.write then
            log.write("F22_IR_AUDIO", log.ERROR, tostring(audio_error))
        end
    end
    local ir_x, ir_y = hud_projection.polar(ir_az, ir_el)
    get_param_handle("HUD_IR_SEEKER_AVAILABLE"):set(ir_available and ir_x and 1 or 0)
    get_param_handle("HUD_IR_SEEKER_X_SLOPE"):set(ir_x or 0)
    get_param_handle("HUD_IR_SEEKER_Y_SLOPE"):set(ir_y or 0)
    get_param_handle("HUD_IR_SEEKER_VALID"):set(mode_state == 3 and ir_locked and ir_x and ir_y and 1 or 0)
    -- Interlock all locally dispatched weapon requests on ground, power loss,
    -- and master-arm loss. Do not confuse gear-down with weight-on-wheels.
    local ready_to_release = native_ready
        and not ag_stores.servicing
        and master_arm_state == 1
        and physical_supply.mission
        and parameters.WoW:get() < 0.5
    if not ready_to_release then
        local entry = ag_stores.entry
        ag_stores:cancel(true)
        if parameters.MAIN_POWER:get() >= 0.5 then
            ag_stores.entry = entry
        end
        if weapon_release_state == 1 then
            weapon_release_state = 0
            pickle_pos = 0
        end
        fire_z_weapons = 0
        first_state = 0
        trigger_input:cancel()
        detent_pos = 0
    end
    local ground_gun = mode_state == 7 and ag_submode == 1

    -- Single owner for all bay positions. Independent main/left/right bay
    -- requests, ramped with physical time, no repeated writes/overshoots.
    -- Rate approximations reproduce the earlier intended 0.02s Lua cadence.
    local mainPower = physical_supply.electrical
    local missionPower = physical_supply.mission
    -- The EFM owns hydraulic authority. A GPU supplies electricity, not
    -- pressure; ground-crew requests therefore obey the same physical supply.
    local actuatorAuthority = physical_supply.utility
    get_param_handle("F22_BAY_ACTUATOR_AUTHORITY"):set(actuatorAuthority)
    local groundContact = parameters.WoW:get() >= 0.5
    local selected = math.floor(parameters.BAY_STATION:get() + 0.5)
    if selected < 1 or selected > 4 then
        selected = prev_bay_selection
    else
        prev_bay_selection = selected
    end
    selected = active_bay(groundContact, selected_station, selected)
    local groundOverride = groundContact and mainPower and parameters.GROUND_ORIDE:get() >= 0.5
    local groundCrewLeft = groundContact
        and parameters.GROUND_POWER:get() >= 0.5
        and parameters.GROUND_ORIDE:get() < 0.5
    local irPreparation = mode_state == 3 and selected_station >= 0 and get_param_handle("F22_WEAPON_COUNT"):get() > 0
    local consent = not groundContact and missionPower and master_arm_state == 1
    local separation_time = target_clock()
    if separation_time and release_runtime.bay_clock and separation_time < release_runtime.bay_clock then
        release_runtime.main_clear_until = 0
    end
    release_runtime.bay_clock = separation_time
    local bay, bay_now = release_runtime.bay, separation_time or diagnostic_clock
    -- AIM-9 in a side bay (LAU-141/A trapeze): auto-doors. The door opens and the
    -- trapeze extends on a cue (radar target inside the envelope, seeker lock,
    -- an uncage press, air override, or the release input), and retracts after
    -- Bay_Sequencer.SRM_HOLD_SECONDS without one or at once on deselect. The
    -- AIM-9X Block II stays closed until the launch command, then opens, extends,
    -- acquires and releases. Head cage otherwise only controls seeker pointing.
    local sideSrm = irPreparation and (selected == 1 or selected == 3)
    local srm = release_runtime.srm
    do
        local input = srm.input
        local uncage_press = srm.was_caged and not caged
        srm.was_caged = caged
        input.active = consent and sideSrm
        input.key = get_param_handle("F22_IR_STORE_GENERATION"):get() * 16 + selected_station
        input.cue = air_oride == 1 or uncage_press or ir_locked
            or (not input.loal and release_runtime.srm_envelope())
        input.launch = weapon_release_state == 1
        input.arg = get_aircraft_draw_argument_value(selected == 1 and 601 or 602)
        input.locked = ir_locked
        input.shots = get_param_handle("F22_IR_LAUNCH_SEQUENCE"):get()
        srm.open, srm.release, srm.uncage, srm.pending = bay:srm(bay_now, input)
    end
    get_param_handle("F22_IR_CAGED"):set(caged and not srm.uncage and 1 or 0)
    -- Shoot-cue input: a Block II round may be commanded without a prior seeker lock.
    get_param_handle("F22_IR_LOAL_READY"):set(sideSrm and consent and srm.input.loal and 1 or 0)
    local bayRequest = consent
        and (weapon_release_state == 1 or air_oride == 1 or (irPreparation and not sideSrm))
    local openAll = groundOverride or (bayRequest and selected == 4)
    local clearingMain = separation_time and not groundContact and separation_time < release_runtime.main_clear_until
    -- AIM-120 on the LAU-142/A: the doors also stay open for the rest of the
    -- about 3 s cycle after a main-bay release (a ripple shot extends it).
    local openMain = openAll
        or (bay:mrm_open(bay_now, bayRequest and selected == 2) and not groundContact)
        or clearingMain
    local openLeft, openRight = bayRequest and selected == 1, bayRequest and selected == 3
    if sideSrm then
        openLeft, openRight = srm.open and selected == 1, srm.open and selected == 3
    end
    openLeft, openRight = openAll or groundCrewLeft or openLeft, openAll or openRight

    -- Normal actuator model [normalized travel/second]. True real rates
    -- depend on hydraulics and are not available in the public documents.
    -- Airborne side bays sequence door then trapeze on the one model argument
    -- (601/602: door 0..0.6, missile rail 0.6..1); ground service keeps the
    -- slow linear travel.
    local door_dt = update_time_step * actuatorAuthority
    local bay_door_pos = release_runtime.bay_logic.step(
        get_aircraft_draw_argument_value(600), openMain, groundContact and 0.11 or 2.5, door_dt, mainPower)
    local left_door_pos, right_door_pos
    if groundContact then
        left_door_pos = release_runtime.bay_logic.step(
            get_aircraft_draw_argument_value(601),
            openLeft,
            groundCrewLeft and 0.25 or 0.11,
            door_dt,
            mainPower or groundCrewLeft
        )
        right_door_pos = release_runtime.bay_logic.step(
            get_aircraft_draw_argument_value(602), openRight, 0.11, door_dt, mainPower)
    else
        left_door_pos = release_runtime.bay_logic.step_side(
            get_aircraft_draw_argument_value(601), openLeft, door_dt, mainPower)
        right_door_pos = release_runtime.bay_logic.step_side(
            get_aircraft_draw_argument_value(602), openRight, door_dt, mainPower)
    end
    set_aircraft_draw_argument_value(600, bay_door_pos)
    set_aircraft_draw_argument_value(601, left_door_pos)
    set_aircraft_draw_argument_value(602, right_door_pos)
    -- LAU-142/A stroke: an AMRAAM leaves Bay_Sequencer.EJECT_SECONDS after the doors reach open.
    local mainEjected = bay:mrm_ready(bay_now, bay_door_pos)

    parameters.ORIDE_X:set(groundContact and 0 or 1)
    parameters.ORIDE_TEXT:set(
        groundContact and (bay_door_pos > 0.01 or left_door_pos > 0.01 or right_door_pos > 0.01) and 1 or 0
    )
    -- Arm annunciation depends on real WOW and main-power availability.
    parameters.ARM_STATUS:set(groundContact and 2 or (master_arm_state == 1 and missionPower and 1 or 0))

    -- Weapon release is a request distinct from an actual launch or clearance.
    local chosenBayReady = selected == 0
        or (selected == 1 and left_door_pos >= 0.98)
        or (selected == 2 and bay_door_pos >= 0.98 and (mode_state ~= 2 or mainEjected))
        or (selected == 3 and right_door_pos >= 0.98)
        or (selected == 4 and bay_door_pos >= 0.98 and left_door_pos >= 0.98 and right_door_pos >= 0.98)
    get_param_handle("F22_IR_EXPOSURE_VALID"):set((not physical_supply.owned or physical_supply.valid) and 1 or 0)
    get_param_handle("F22_IR_EXPOSED"):set(mode_state == 3 and chosenBayReady and missionPower and 1 or 0)
    local exposure_time = type(get_model_time) == "function" and get_model_time() or diagnostic_clock
    get_param_handle("F22_IR_EXPOSURE_TIME"):set(exposure_time)
    local releaseGates = native_ready
        and not ag_stores.servicing
        and consent
        and selected_station >= 0
        and mode_state ~= 5
        and mode_state ~= 1
        and get_param_handle("F22_WEAPON_SUPPORTED"):get() > 0.5
    local canCommandNativePickle = releaseGates and weapon_release_state == 1 and chosenBayReady
    -- IR launch belongs to the typed seeker that actually acquired the target.
    -- The generic device otherwise launches its separate, empty seeker record.
    -- A side-bay round is released by the sequencer: with the input held and the
    -- trapeze out, or for a latched Block II command once its seeker has lock.
    local irRelease = canCommandNativePickle
    if sideSrm then
        irRelease = releaseGates and srm.release
    end
    get_param_handle("F22_IR_RELEASE_REQUEST"):set(irRelease and mode_state == 3 and 1 or 0)
    local mrm_supported = get_param_handle("RADAR_PWR"):get() > 0.5
        and get_param_handle("F22_RADAR_BACKEND_READY"):get() > 0.5
        and get_param_handle("F22_RADAR_WEAPON_TARGET_ID"):get() > 0
        and get_param_handle("F22_TWS_GUIDANCE_BACKEND_READY"):get() > 0.5
    if release_runtime.mrm.visual then
        local age = exposure_time - get_param_handle("F22_MRM_MODE_ACK_TIME"):get()
        local profile = release_runtime.mrm.profile
        mrm_supported = (profile == 1 or profile == 2)
            and get_param_handle("F22_MRM_VISUAL_READY"):get() == 1
            and get_param_handle("F22_MRM_MODE_ACK"):get() == release_runtime.mrm.sequence
            and age >= 0 and age <= 0.15
    end
    local hold = 0
    if mode_state == 2 and release_runtime.input_down and not pickle_consumed then
        hold = master_arm_state ~= 1 and 1 or not missionPower and 2 or groundContact and 3
            or selected_station < 0 and 4 or not native_ready and 7
            or not mrm_supported and (release_runtime.mrm.visual and 7 or 6) or not chosenBayReady and 5 or 0
    end
    get_param_handle("F22_MRM_HOLD_REASON"):set(hold)
    get_param_handle("F22_MRM_RELEASE_INHIBIT"):set(mode_state == 2 and not mrm_supported and 1 or 0)
    canCommandNativePickle = canCommandNativePickle and mode_state ~= 3 and (mode_state ~= 2 or mrm_supported)
    if mode_state == 7 then
        local target_time = target_clock()
        local navigation_ready = release_runtime.navigation.read(ground_parameter, target_time) ~= nil
        local live = target_snapshot.read(ground_parameter, target_time)
        local program = ag_stores.program
        local chosen = program and (program.targets[selected_station] or program.live_target)
        local source_current = not chosen or target_snapshot.current(chosen, ground_parameter, target_time)
        if program and (not navigation_ready or not source_current or not ag_stores:consent_current(selected_station, live)) then
            ag_stores:cancel()
            weapon_release_state = 0
            pickle_pos = 0
            pickle_consumed = true
        elseif ag_stores:refresh_live_target(selected_station, live) then
            -- Publish the current observation before checking native guidance;
            -- a cache for the previous coordinates cannot authorize this release.
            publish_delivery_target()
        end
        local now = type(get_model_time) == "function" and get_model_time() or diagnostic_clock
        if ag_stores.pending and native_ready then
            choose_station(native, false)
        end
        local solution_age = now - get_param_handle("F22_AG_SOLUTION_TIME"):get()
        local solution = get_param_handle("F22_AG_SOLUTION_VALID"):get() > 0.5
            and get_param_handle("F22_AG_SOLUTION_SCHEMA"):get() == 2
            and solution_age >= 0
            and solution_age <= 0.2
            and get_param_handle("F22_AG_SOLUTION_STATION"):get() == selected_station
        local guided = get_param_handle("F22_AG_GUIDED_SELECTED"):get() > 0.5
        local auto_ready = ag_submode == 3 and get_param_handle("F22_AG_AUTO_RELEASE"):get() > 0.5
        local delivery_target = target_snapshot.read_delivery(ground_parameter, now)
        local permitted = navigation_ready and solution and (ag_submode == 2 or auto_ready)
        local cache_current = not guided
        if ag_submode == 3 then
            permitted = permitted and delivery_target ~= nil
        end
        if guided then
            local function r(n)
                return get_param_handle(n):get()
            end
            local cache_age = now - r("F22_AG_GUIDANCE_CACHE_TIME")
            local cached = r("F22_AG_GUIDANCE_CACHE_VALID") > 0.5
                and cache_age >= -0.01
                and cache_age <= 0.2
                and r("F22_AG_GUIDANCE_CACHE_STATION") == selected_station
                and r("F22_AG_SOLUTION_SEQUENCE") > 0
                and r("F22_AG_GUIDANCE_CACHE_SOLUTION_SEQUENCE") == r("F22_AG_SOLUTION_SEQUENCE")
            cached = cached and guidance_target_matches(r, delivery_target)
            cache_current = cached
            permitted = permitted and cached and delivery_target ~= nil and r("F22_AG_GUIDANCE_BACKEND_READY") > 0.5
        end
        release_runtime.checks.input, release_runtime.checks.consent = release_runtime.input_down, not pickle_consumed
        release_runtime.checks.native, release_runtime.checks.power = native_ready, missionPower
        release_runtime.checks.airborne, release_runtime.checks.armed = not groundContact, master_arm_state == 1
        release_runtime.checks.store = selected_station >= 0 and ground_parameter("F22_WEAPON_SUPPORTED") > .5
        release_runtime.checks.program = ag_stores.program ~= nil
        release_runtime.checks.target = ag_submode ~= 3 or delivery_target ~= nil
        release_runtime.checks.bay, release_runtime.checks.solution = chosenBayReady, solution
        release_runtime.checks.envelope = ag_submode ~= 3 or auto_ready
        release_runtime.checks.backend = not guided or ground_parameter("F22_AG_GUIDANCE_BACKEND_READY") > .5
        release_runtime.checks.cache = cache_current
        release_runtime.checks.navigation = navigation_ready
        release_runtime.status:sample(now, release_runtime.checks)
        local impact = {
            n = get_param_handle("F22_AG_SOLUTION_IMPACT_N"):get(),
            e = get_param_handle("F22_AG_SOLUTION_IMPACT_E"):get(),
            vn = get_param_handle("EFM_HUD_VN"):get(),
            ve = get_param_handle("EFM_HUD_VE"):get(),
        }
        publish_control_state()
        if
            canCommandNativePickle
            and permitted
            and not pickle_consumed
            and ag_stores:due(now, impact)
            and type(native.launch_station) == "function"
        then
            if
                ag_stores:request(
                    selected_station,
                    station_infos[selected_station],
                    now,
                    impact,
                    release_runtime.launch_sequence or 0
                )
            then
                if log and log.write then
                    local function r(n)
                        return get_param_handle(n):get()
                    end
                    local actual_n, actual_u, actual_e = sensor_data.getSelfCoordinates()
                    log.write(
                        "F22_AG_RELEASE",
                        log.INFO,
                        string.format(
                            "t=%.3f station=%d mode=%d predicted=(%.3f,%.3f,%.3f) origin=(%.3f,%.3f,%.3f) actual=(%.3f,%.3f,%.3f) velocity=(%.3f,%.3f,%.3f) wind=(%.3f,%.3f,%.3f) pitch=%.4f bank=%.4f delay=%.3f solution_age=%.3f remaining=%d target=(%.3f,%.3f,%.3f) target_source=%.0f target_sequence=%.0f request_time=%.6f native_time=%.6f published_time=%.6f solver_sequence=%.0f prediction_sec=%.6f",
                            now,
                            selected_station,
                            ag_submode,
                            impact.n,
                            r("F22_AG_SOLUTION_IMPACT_U"),
                            impact.e,
                            r("F22_AG_OWN_N"),
                            r("F22_AG_OWN_U"),
                            r("F22_AG_OWN_E"),
                            actual_n,
                            actual_u,
                            actual_e,
                            r("EFM_HUD_VN"),
                            r("EFM_HUD_VU"),
                            r("EFM_HUD_VE"),
                            r("EFM_HUD_WN"),
                            r("EFM_HUD_WU"),
                            r("EFM_HUD_WE"),
                            sensor_data.getPitch(),
                            sensor_data.getRoll(),
                            r("F22_AG_BOMB_RELEASE_DELAY"),
                            solution_age,
                            ag_stores.program.remaining,
                            r("F22_AG_DELIVERY_TARGET_N"),
                            r("F22_AG_DELIVERY_TARGET_U"),
                            r("F22_AG_DELIVERY_TARGET_E"),
                            r("F22_AG_DELIVERY_TARGET_SOURCE"),
                            r("F22_AG_DELIVERY_TARGET_SEQUENCE"),
                            r("F22_AG_SOLUTION_REQUEST_TIME"),
                            r("F22_AG_SOLUTION_NATIVE_TIME"),
                            r("F22_AG_SOLUTION_PUBLICATION_TIME"),
                            r("F22_AG_SOLUTION_SEQUENCE"),
                            r("F22_AG_SOLUTION_PREDICTION_SEC")
                        )
                    )
                end
                -- A successful call is only a request. A matching armed native
                -- launch must acknowledge it before another store can be requested.
                -- Guided permission above requires an actual native cache
                -- acknowledgement. dispatch_action is queued, so an immediate
                -- refresh call cannot establish readiness before launch_station.
                -- Even an uncertain host call may have ejected a store. Keep
                -- clearance through request/ack latency and pilot button-up.
                release_runtime.hold_clearance(selected_station, now)
                local ok, result = pcall(native.launch_station, native, selected_station)
                if not ok or result == false or result == 0 then
                    withdraw_native()
                else
                    station_refresh = 0
                    choose_station(native, false)
                end
            end
        end
        publish_stores()
        canCommandNativePickle = false
    end
    -- Outside mode 7, publish_control_state (sole consent writer) publishes 0 below.
    if mode_state == 2 and release_runtime.mrm.visual then
        if canCommandNativePickle and not pickle_consumed and type(native.launch_station) == "function" then
            -- One request per press, including an uncertain host result. Only
            -- the payload callback can create an actual airborne shot record.
            pickle_consumed = true
            release_runtime.hold_clearance(selected_station, exposure_time)
            if selected == 2 then
                bay:mrm_released(bay_now)
            end
            local ok, result = pcall(native.launch_station, native, selected_station)
            if not ok or result == false or result == 0 then
                withdraw_native()
            else
                station_refresh = 0
            end
        end
        canCommandNativePickle = false
    end
    if canCommandNativePickle ~= native_pickle_active then
        native_command(canCommandNativePickle and PickleON or PickleOFF)
        native_pickle_active = canCommandNativePickle
        if canCommandNativePickle and selected == 2 then
            bay:mrm_released(bay_now)
        end
    end

    -- Gun door has its own hydraulic actuation path, documented by USAF.
    local cannon_request = (mode_state == 5 or ground_gun)
        and missionPower
        and not groundContact
        and master_arm_state == 1
        and (first_state == 1 or fire_z_weapons == 1)
    local canon_door_pos = release_runtime.bay_logic.step(
        get_aircraft_draw_argument_value(614), cannon_request, 4.5, door_dt, mainPower)
    set_aircraft_draw_argument_value(614, canon_door_pos)

    -- Emit a trigger command only on an actual state transition.
    -- This also guarantees a release when power/ground/arm interlocks change.
    local can_fire_gun = (
        not ag_stores.servicing
        and native_ready
        and (mode_state == 5 or ground_gun)
        and master_arm_state == 1
        and missionPower
        and parameters.WoW:get() < 0.5
        and canon_door_pos >= 0.8
        and actuatorAuthority > 0
    )
    local gun_requested = (fire_z_weapons == 1 and can_fire_gun)
    if gun_requested ~= gun_command_active then
        native_command(gun_requested and PlaneFire or PlaneFireOff)
        gun_command_active = gun_requested
    end
    -- Barrels spin only while the fire command is active (same gate as firing).
    local canon_rotate = 0
    if gun_command_active then
        canon_rotate = (get_aircraft_draw_argument_value(615) + update_time_step * 2) % 1
    end
    set_aircraft_draw_argument_value(615, canon_rotate)
    parameters.HUD_GUN_READY:set(can_fire_gun and 1 or 0)
    parameters.HUD_GUN_TRIGGER:set(gun_command_active and 1 or 0)

    vehicle_stores:update(
        physical_supply,
        update_time_step,
        station_infos,
        native_ready,
        ag_stores.servicing,
        vehicle_inventory_stamp
    )

    parameters.BAY_C_ARG:set(bay_door_pos)
    parameters.BAY_L_ARG:set(left_door_pos)
    parameters.BAY_R_ARG:set(right_door_pos)
    publish_control_state()
    parameters.AIR_ORIDE:set(air_oride)
    parameters.HUD_MODE:set(mode_state)
    parameters.HUD_ARMED:set(master_arm_state)
    parameters.HUD_AG_SUBMODE:set(ag_submode)
    parameters.DETENT:set(detent_pos)
    parameters.PICKLE:set(pickle_pos)
    -- Run the native seeker from the cockpit activity, including active pause.
    -- Physics time must not own seeker power/consent or IR launch state.
    dispatch_action(nil, 10850, update_time_step)
    diagnostic_clock = diagnostic_clock + update_time_step
    if debug_log then
        local az = get_param_handle("HUD_GUN_NATIVE_AZ"):get()
        local el = get_param_handle("HUD_GUN_NATIVE_EL"):get()
        local valid = get_param_handle("HUD_GUN_NATIVE_VALID"):get() == 1
        if diagnostic_clock >= next_telemetry then
            next_telemetry = diagnostic_clock + 1
            log.write(
                "F22_IR_NATIVE",
                log.INFO,
                string.format(
                    "ticks=%.0f api=%.0f abi=%.0f available=%.0f state=%.0f strength=%.3f caged=%.0f radar_config=%.0f radar_reason=%.0f min_m=%.0f el_limit=%.3f launch_seq=%.0f launch_id=%.0f",
                    get_param_handle("F22_COMBAT_NATIVE_TICKS"):get(),
                    get_param_handle("F22_IR_API_READY"):get(),
                    get_param_handle("F22_IR_ABI_ERROR"):get(),
                    get_param_handle("F22_IR_AVAILABLE"):get(),
                    get_param_handle("F22_IR_STATE"):get(),
                    get_param_handle("F22_IR_STRENGTH"):get(),
                    get_param_handle("F22_IR_CAGED"):get(),
                    get_param_handle("F22_RADAR_NATIVE_CONFIGURED"):get(),
                    get_param_handle("F22_RADAR_NATIVE_CONFIG_REASON"):get(),
                    get_param_handle("F22_RADAR_NATIVE_MIN_METRES"):get(),
                    get_param_handle("F22_RADAR_NATIVE_EL_LIMIT"):get(),
                    get_param_handle("F22_IR_LAUNCH_SEQUENCE"):get(),
                    get_param_handle("F22_IR_LAUNCH_ID"):get()
                )
            )
            log.write(
                "F22_IR_AUDIO_STATE",
                log.INFO,
                string.format(
                    "valid=%d available=%d age=%.3f inhibit=%d on=%d starts=%d stops=%d",
                    ir_feedback.valid and 1 or 0,
                    ir_available and 1 or 0,
                    ir_now - ir_feedback.time,
                    ir_inhibit and 1 or 0,
                    ir_audio.on and 1 or 0,
                    ir_audio.starts,
                    ir_audio.stops
                )
            )
            if ir_available then
                log.write(
                    "F22_IR_DIAG",
                    log.INFO,
                    string.format(
                        "search=%.0f sensor_mode=%.0f parent=%.0f target=%.0f sun=%.0f electric=%.0f world=(%.1f,%.1f,%.1f)",
                        get_param_handle("F22_IR_SEARCH_ACTIVE"):get(),
                        get_param_handle("F22_IR_SENSOR_MODE"):get(),
                        get_param_handle("F22_IR_PARENT_VALID"):get(),
                        get_param_handle("F22_IR_NATIVE_TARGET_ID"):get(),
                        get_param_handle("F22_IR_SUN"):get(),
                        get_param_handle("F22_IR_ELECTRIC"):get(),
                        get_param_handle("F22_IR_WORLD_NORTH"):get(),
                        get_param_handle("F22_IR_WORLD_ALT"):get(),
                        get_param_handle("F22_IR_WORLD_EAST"):get()
                    )
                )
                log.write(
                    "F22_IR_SENSOR",
                    log.INFO,
                    string.format(
                        "power=%.0f init=%.0f aperture=%.5f type=%.0f timer=%.0f hits=%.0f fwd=(%.5f,%.5f,%.5f)",
                        get_param_handle("F22_IR_SENSOR_POWER"):get(),
                        get_param_handle("F22_IR_INITIALIZED"):get(),
                        get_param_handle("F22_IR_APERTURE"):get(),
                        get_param_handle("F22_IR_NATIVE_TYPE"):get(),
                        get_param_handle("F22_IR_TIMER"):get(),
                        get_param_handle("F22_IR_CONTACTS"):get(),
                        get_param_handle("F22_IR_WORLD_FWD_N"):get(),
                        get_param_handle("F22_IR_WORLD_FWD_U"):get(),
                        get_param_handle("F22_IR_WORLD_FWD_E"):get()
                    )
                )
            end
            log.write(
                "F22_FIRE_CONTROL",
                log.INFO,
                string.format(
                    "mode=%d stt=%d range=%.1f los=(%.5f,%.5f) pipper=(%.5f,%.5f) ir=%.0f "
                    .. "seeker=(%.5f,%.5f) stores=%.0f gun_ammo=%.0f ammo_valid=%.0f",
                    mode_state,
                    get_param_handle("F22_RADAR_STT_VALID"):get(),
                    get_param_handle("F22N_RADAR_STT_RANGE"):get(),
                    get_param_handle("F22N_RADAR_STT_AZIMUTH"):get(),
                    get_param_handle("F22N_RADAR_STT_ELEVATION"):get(),
                    az or 0,
                    el or 0,
                    get_param_handle("F22_IR_LOCK"):get(),
                    get_param_handle("F22_IR_AZ"):get(),
                    get_param_handle("F22_IR_EL"):get(),
                    get_param_handle("F22_WEAPON_COUNT"):get(),
                    get_param_handle("F22_GUN_AMMO_COUNT"):get(),
                    get_param_handle("F22_GUN_AMMO_VALID"):get()
                )
            )
        end
        local status = string.format(
            "api=%s mode=%d arm=%d station=%d trigger=%s sight=%s first=%d second=%d power=%.1f wow=%.1f door=%.2f",
            tostring(native_ready),
            mode_state,
            master_arm_state,
            selected_station,
            tostring(gun_command_active),
            tostring(valid),
            first_state,
            fire_z_weapons,
            parameters.MAIN_POWER:get(),
            parameters.WoW:get(),
            canon_door_pos
        )
        if status ~= last_native_diagnostic and diagnostic_clock >= next_diagnostic then
            log.write("F22_WEAPON", log.INFO, status)
            last_native_diagnostic = status
            next_diagnostic = diagnostic_clock + 0.25
        end
    end
end
