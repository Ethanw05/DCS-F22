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

-- Despite its name (kept because the ELECTRICAL_SYSTEM device id is used by
-- clickables and input binds), this device holds no electrical logic. It owns:
--   * air refuelling: AAR door switch, AAR_READY, AAR light knob;
--   * exterior/cockpit lights: taxi/landing, nav and formation switches.
-- Power switching (battery, generators, APU) is handled in Engine_System.lua
-- and published to the EFM by Vehicle_Power_Adapter.lua; the electrical model
-- itself (buses, sources, battery) runs in the EFM (EFM/source/VehiclePower.h).

dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")

local dev = GetSelf()

local update_time_step = 0.01
make_default_activity(update_time_step)
local service = dofile(LockOn_Options.script_path .. "Systems/Vehicle_Service_Adapter.lua").new()
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")

-- Parameters
local parameters = {
    AAR = get_param_handle("AAR"),
    TAXI_SWITCH = get_param_handle("TAXI_SWITCH"),
    NAV_LIGHT_SWITCH = get_param_handle("NAV_LIGHT_SWITCH"),
    FORM_KNOB = get_param_handle("FORM_KNOB"),
    AAR_KNOB = get_param_handle("AAR_KNOB"),
    AAR_READY = get_param_handle("AAR_READY"),
}

local PlaneAirRefuel = Keys.PlaneAirRefuel
local AAR_SWITCH = device_commands.Button_1
local AAR_LIGHT = device_commands.Button_2
local NAV_SWITCH = device_commands.Button_3
local TAXI_LIGHT = device_commands.Button_4
local FORM_LIGHT = device_commands.Button_7

dev:listen_command(PlaneAirRefuel)
dev:listen_command(AAR_SWITCH)
dev:listen_command(AAR_LIGHT)
dev:listen_command(NAV_SWITCH)
dev:listen_command(TAXI_LIGHT)
dev:listen_command(FORM_LIGHT)
dev:listen_command(10015)
dev:listen_command(10016)
dev:listen_command(10151)
dev:listen_command(10152)
dev:listen_command(10153)
dev:listen_command(10154)

local aar_state = 0
local light_state = 0
local form_knob = 0
local aar_knob = 0
local aar_syncing = false

-- Taxi/landing switch position: -1 taxi, 0 off, 1 landing.
local function switch_position(value)
    if value > 0.5 then return 1 elseif value < -0.5 then return -1 end
    return 0
end
-- Keyboard toggle: from OFF select the target, from any other position go OFF.
local function toggle_light(target)
    light_state = light_state == 0 and target or 0
    dev:performClickableAction(TAXI_LIGHT, light_state, false)
    parameters.TAXI_SWITCH:set(light_state)
end

local function sync_aar_switch()
    aar_syncing = true
    dev:performClickableAction(AAR_SWITCH, aar_state, false)
    aar_syncing = false
end

function post_initialize()
    service:select(0)
    aar_state = 0
    light_state = 0
    form_knob = 0.5
    aar_knob = 0.5
    parameters.AAR:set(aar_state)
    parameters.TAXI_SWITCH:set(light_state)
    parameters.FORM_KNOB:set(form_knob)
    parameters.AAR_KNOB:set(aar_knob)
    parameters.AAR_READY:set(0)
    sync_aar_switch()
    dev:performClickableAction(AAR_LIGHT, aar_knob, false)
    dev:performClickableAction(FORM_LIGHT, form_knob, false)
end

function SetCommand(command, value)
    if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
        return
    end
    if command == AAR_SWITCH and aar_syncing then
        return
    end
    -- AAR Switch
    if command == AAR_SWITCH or command == 10015 or command == 10016 then
        if command == AAR_SWITCH then
            local selected = decode(value, devices.ELECTRICAL_SYSTEM)
            if selected ~= 0 and selected ~= 1 then
                return
            end
            service:select(selected)
        elseif command == 10015 then
            service:momentary(value)
        elseif value == 1 then
            service:select(1 - aar_state)
        end
        local next_state = service.selected
        if next_state ~= aar_state then
            aar_state = next_state
            dispatch_action(nil, PlaneAirRefuel)
        end
        -- Updating the switch invokes SetCommand again in DCS. Only keyboard
        -- commands need to synchronize the clickable animation.
        if command ~= AAR_SWITCH then
            sync_aar_switch()
        end
        parameters.AAR:set(aar_state)
    end

    -- AAR Light Knob (continuous axis)
    if command == AAR_LIGHT then
        aar_knob = math.max(0, math.min(1, value))
        parameters.AAR_KNOB:set(aar_knob)
    end

    -- Taxi/Landing Light Switch: mouse click, or keybind toggles
    if command == TAXI_LIGHT then
        light_state = switch_position(value)
        parameters.TAXI_SWITCH:set(light_state)
    elseif command == 10151 or command == 10152 then
        toggle_light(-1)
    elseif command == 10153 or command == 10154 then
        toggle_light(1)
    end

    -- Formation Light Knob (continuous axis)
    if command == FORM_LIGHT then
        form_knob = math.max(0, math.min(1, value))
        parameters.FORM_KNOB:set(form_knob)
    end
end

function update()
    service:update()
    if aar_state ~= service.selected then
        aar_state = service.selected
        sync_aar_switch()
    end
    parameters.AAR:set(aar_state)
    -- The switch animation (arg 709) is authoritative; keep the toggle state in step.
    light_state = switch_position(get_cockpit_draw_argument_value(709))
    parameters.TAXI_SWITCH:set(light_state)
    parameters.NAV_LIGHT_SWITCH:set(get_cockpit_draw_argument_value(715))
    parameters.FORM_KNOB:set(get_cockpit_draw_argument_value(714))
    parameters.AAR_KNOB:set(get_cockpit_draw_argument_value(713))
    parameters.AAR_READY:set(service.ready)
end

need_to_be_closed = false
