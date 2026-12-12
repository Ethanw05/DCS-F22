-- GPL-3.0-or-later. Main-display data and one shared four-display router.
dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")
local dev = GetSelf()
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local routing = dofile(LockOn_Options.script_path .. "Systems/Display_Routing.lua")
local sensor_data = get_base_data()
local update_time_step = 0.02 -- 50 Hz; update() has no per-tick timing
make_default_activity(update_time_step)
local weight_on_wheels = get_param_handle("WoW")
local parameters = {
    GROUND_ORIDE = get_param_handle("GROUND_ORIDE"),
    BAY_OPTION = get_param_handle("BAY_OPTION"),
    FCS_RA = get_param_handle("FCS_RA"),
    FCS_LA = get_param_handle("FCS_LA"),
    FCS_RR = get_param_handle("FCS_RR"),
    FCS_LR = get_param_handle("FCS_LR"),
    FCS_RE = get_param_handle("FCS_RE"),
    FCS_LE = get_param_handle("FCS_LE"),
    FCS_LF = get_param_handle("FCS_LF"),
    FCS_RF = get_param_handle("FCS_RF"),
    FCS_SB = get_param_handle("FCS_SB"),
    FCS_LEF = get_param_handle("FCS_LEF"),
    BAY_STATION = get_param_handle("BAY_STATION"),
    CABINPRESS = get_param_handle("CABINPRESS"),
}

local def_overlay_time = get_param_handle("F22_DEF_OV_TIME")
local def_overlay_valid = get_param_handle("F22_DEF_OV_VALID")
local def_overlay_current = get_param_handle("F22_DEF_OV_CURRENT")
local ground_oride_state = 1
local bay_select = 2
local ui = dofile(LockOn_Options.script_path .. "Systems/MFD_Controller.lua").new(
    get_param_handle,
    function(owner, command, value)
        dispatch_action(devices[owner], command, value)
    end,
    function()
        if weight_on_wheels:get() > 0.5 then
            ground_oride_state = 1 - ground_oride_state
        end
    end
)
local supply_handles = {}
local function supply_value(key)
    if not supply_handles[key] then
        supply_handles[key] = get_param_handle(key)
    end
    return supply_handles[key]:get()
end
local Supply = dofile(LockOn_Options.script_path .. "Systems/Physical_Snapshot.lua")
local display_supply = Supply.new(supply_value, { "MAIN_POWER", "BATTERY_POWER", "APU_RPM_STATE" })
local function update_display_supply()
    display_supply:update()
    local main, limited = routing.supply(display_supply.valid, display_supply.values)
    ui:update(main, limited)
end
for c = 10000, 10004 do
    dev:listen_command(c)
end
for _, base in ipairs({ 10060, 10090, 10110 }) do
    for b = 1, 20 do
        dev:listen_command(base + b)
    end
end
for c = 11201, 11221 do
    dev:listen_command(c)
end
dev:listen_command(11222) -- ICAW checklist link (Systems/ICAW_System.lua)
dev:listen_command(routing.focused_range_command)

-- Mission-editor checkbox "Close WeaponBay on Cold Start" (F-22A.lua AddPropAircraft).
local function close_bay_on_cold_start()
    if type(get_aircraft_property) ~= "function" then return false end
    local ok, value = pcall(get_aircraft_property, "BAY_DOOR_OPTION")
    return ok and (value == 1 or value == true)
end

-- Single owner of the initial weapon-bay state: draw args 600-602,
-- BAY_OPTION and GROUND_ORIDE. Weapon_System only moves the doors afterwards.
-- Cold start: doors open with ground override on, unless the mission option
-- closes them. Hot/air start: doors closed, ground override off.
function post_initialize()
    local cold = LockOn_Options.init_conditions.birth_place == "GROUND_COLD"
    local closed = not cold or close_bay_on_cold_start()
    parameters.BAY_OPTION:set(closed and 1 or 0) -- 1 = bay starts closed
    ground_oride_state = closed and 0 or 1
    local door = closed and 0 or 1
    set_aircraft_draw_argument_value(600, door)
    set_aircraft_draw_argument_value(601, door)
    set_aircraft_draw_argument_value(602, door)
end

function SetCommand(command, value)
    local input = decode(value, devices.MFD_SYSTEM)
    local down = input > 0
    update_display_supply()
    if command == routing.focused_range_command then
        ui:step_focused_range(input)
        return
    end
    if command >= 11201 and command <= 11220 then
        ui:button(4, command - 11200, down)
        return
    end
    if command == 11221 then
        if down then
            ui:select(4, routing.pages.menu)
        end
        return
    end
    if command == 11222 then
        -- The up-front display calls the fault reference onto the lower-centre display.
        if down and ui.powered then
            ui:select(3, routing.pages.checks)
            ui.panels[3].view = supply_value("F22_ICAW_CHECKLIST_VIEW") == 6 and 6 or 5
            ui:publish()
        end
        return
    end
    for panel, base in ipairs({ 10060, 10090, 10110 }) do
        for b = 1, 20 do
            if command == base + b or command == device_commands["Button_" .. ((panel - 1) * 20 + b)] then
                ui:button(panel, b, down)
                if command == base + b and value == 1 then
                    ui:button(panel, b, false)
                end -- down-only legacy input alias
                return
            end
        end
    end
    if not down then
        return
    end
    -- Bay selection does not change the weapon or radar acquisition mode.
    if command == 10000 then
        bay_select = 1
    elseif command == 10001 then
        bay_select = 3
    elseif command == 10002 then
        bay_select = 2
    elseif command == 10003 then
        bay_select = 4
    elseif command == 10004 then
        bay_select = bay_select % 4 + 1
    end
    parameters.BAY_STATION:set(bay_select)
end

function update()
    update_display_supply()
    local now
    if type(get_model_time) == "function" then
        local ok, value = pcall(get_model_time)
        if ok and Supply.finite(value) then
            now = value
        end
    end
    local stamp = def_overlay_time:get()
    local fresh = ui.powered
        and Supply.finite(now)
        and Supply.finite(stamp)
        and def_overlay_valid:get() == 1
        and now >= stamp
        and now - stamp <= 0.25
    def_overlay_current:set(fresh and 1 or 0)
    local cabin_pressure = get_cockpit_draw_argument_value(114)
    parameters.GROUND_ORIDE:set(ground_oride_state)
    parameters.BAY_STATION:set(bay_select)
    parameters.CABINPRESS:set(cabin_pressure)
    ------------------------------------------------------------------FCS PAGE UPDATE---------------------------------------------------------------------------------------------------
    local right_flap = get_aircraft_draw_argument_value(9)
    local left_flap = get_aircraft_draw_argument_value(10)
    local right_aileron = get_aircraft_draw_argument_value(12)
    local left_aileron = get_aircraft_draw_argument_value(11)
    local right_elevator = get_aircraft_draw_argument_value(15)
    local left_elevator = get_aircraft_draw_argument_value(16)
    local right_rudder = get_aircraft_draw_argument_value(18)
    local left_rudder = get_aircraft_draw_argument_value(17)
    local speed_brake = get_aircraft_draw_argument_value(182)
    local lef = get_aircraft_draw_argument_value(603)

    parameters.FCS_RA:set(right_aileron)
    parameters.FCS_LA:set(left_aileron)
    parameters.FCS_RE:set(right_elevator)
    parameters.FCS_LE:set(left_elevator)
    parameters.FCS_RR:set(right_rudder)
    parameters.FCS_LR:set(left_rudder)
    parameters.FCS_RF:set(right_flap)
    parameters.FCS_LF:set(left_flap)
    parameters.FCS_SB:set(speed_brake)
    parameters.FCS_LEF:set(lef)
    ------------------------------------------------------------------FUEL PAGE UPDATE---------------------------------------------------------------------------------------------------
    ------------------------------------------------------------------ADI PAGE UPDATE---------------------------------------------------------------------------------------------------
    -- Route navigation is owned by Navigation_System; no inherited HSI arguments.
    ------------------------------------------------------------------FCS PAGE LOGIC---------------------------------------------------------------------------------------------------------

    ------------------------------------------------------------------FUEL PAGE LOGIC--------------------------------------------------------------------------------------------------------
    ------------------------------------------------------------------ADI PAGE LOGIC---------------------------------------------------------------------------------------------------------
    ------------------------------------------------------------------HSI PAGE LOGIC---------------------------------------------------------------------------------------------------------
    ------------------------------------------------------------------BAY PAGE LOGIC---------------------------------------------------------------------------------------------------------
end
need_to_be_closed = false
