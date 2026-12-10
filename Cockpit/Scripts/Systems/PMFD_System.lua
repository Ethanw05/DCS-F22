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

dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")
local dev = GetSelf()
local scs_input = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local sensor_data = get_base_data()
local update_time_step = 0.02 -- 50 Hz; update() has no per-tick timing
make_default_activity(update_time_step)
local parameters = {
    MAIN_POWER = get_param_handle("MAIN_POWER"),
    WoW = get_param_handle("WoW"),
    GARFIELD = get_param_handle("GARFIELD"),
    TINT = get_param_handle("TINT"),
    FLOOD_COLOR = get_param_handle("FLOOD_COLOR"),
    CLIPBOARD_L = get_param_handle("CLIPBOARD_L"),
    CLIPBOARD_R = get_param_handle("CLIPBOARD_R"),
    PHOTO = get_param_handle("PHOTO"),
    VISOR = get_param_handle("VISOR"),
    GARFIELD_PITCH = get_param_handle("GARFIELD_PITCH"),
    GARFIELD_ROLL = get_param_handle("GARFIELD_ROLL"),
    TAIL_PITCHRATE = get_param_handle("TAIL_PITCHRATE"),
    TAIL_ROLLRATE = get_param_handle("TAIL_ROLLRATE"),
    TAIL_GFORCE = get_param_handle("TAIL_GFORCE"),
}
local clickable = {
    P_OSB_1 = device_commands.Button_1,
    P_OSB_2 = device_commands.Button_2,
    P_OSB_3 = device_commands.Button_3,
    P_OSB_4 = device_commands.Button_4,
    P_OSB_5 = device_commands.Button_5,
    P_OSB_6 = device_commands.Button_6,
    P_OSB_7 = device_commands.Button_7,
    P_OSB_8 = device_commands.Button_8,
    P_OSB_9 = device_commands.Button_9,
    P_OSB_10 = device_commands.Button_10,
    P_OSB_11 = device_commands.Button_11,
    P_OSB_12 = device_commands.Button_12,
    P_OSB_13 = device_commands.Button_13,
    P_OSB_14 = device_commands.Button_14,
    P_OSB_15 = device_commands.Button_15,
    P_OSB_16 = device_commands.Button_16,
    P_OSB_17 = device_commands.Button_17,
    P_OSB_18 = device_commands.Button_18,
    P_OSB_19 = device_commands.Button_19,
    P_OSB_20 = device_commands.Button_20,
}

local weight_on_wheels = 1 -- 0 = air 1 = ground
local garfield = 0
local tint = 0 -- 0 gold 0.5 black 1 clear
local flood_sel = 0
local family = 0
local board_L = 0
local board_R = 0
local visor_color = 0

dev:listen_command(10054)
dev:listen_command(10055)
-- Cockpit prefs (UFC OTHR > COCKPIT PREFS); 11301-11305 belong to the IRST.
local prefs_first = 11321
for c = prefs_first, prefs_first + 4 do
    dev:listen_command(c)
end

dev:listen_command(10131) --PMFD_OSB_01
dev:listen_command(10132) --PMFD_OSB_02
dev:listen_command(10133) --PMFD_OSB_03
dev:listen_command(10134) --PMFD_OSB_04
dev:listen_command(10135) --PMFD_OSB_05
dev:listen_command(10136) --PMFD_OSB_06
dev:listen_command(10137) --PMFD_OSB_07
dev:listen_command(10138) --PMFD_OSB_08
dev:listen_command(10139) --PMFD_OSB_09
dev:listen_command(10140) --PMFD_OSB_10
dev:listen_command(10141) --PMFD_OSB_11
dev:listen_command(10142) --PMFD_OSB_12
dev:listen_command(10143) --PMFD_OSB_13
dev:listen_command(10144) --PMFD_OSB_14
dev:listen_command(10145) --PMFD_OSB_15
dev:listen_command(10146) --PMFD_OSB_16
dev:listen_command(10147) --PMFD_OSB_17
dev:listen_command(10148) --PMFD_OSB_18
dev:listen_command(10149) --PMFD_OSB_19
dev:listen_command(10150) --PMFD_OSB_20

function post_initialize()
end

function SetCommand(command, value)
    if command >= prefs_first and command <= prefs_first + 4 then
        if
            scs_input(value, devices.PMFD_SYSTEM) > 0
            and parameters.MAIN_POWER:get() > 0.5
            and parameters.WoW:get() > 0.5
        then
            local pref = command - prefs_first + 1
            if pref == 1 then
                tint = (tint + 0.5) % 1.5
                set_aircraft_draw_argument_value(619, tint)
            elseif pref == 2 then
                flood_sel = (flood_sel + 0.2) % 1
            elseif pref == 3 then
                visor_color = (visor_color + 0.1) % 0.5
                set_aircraft_draw_argument_value(621, visor_color)
            elseif pref == 4 then
                family = 1 - family
            else
                garfield = 1 - garfield
                set_aircraft_draw_argument_value(620, garfield)
            end
        end
        return
    end
    for button = 1, 20 do
        if command == clickable["P_OSB_" .. button] or command == 10130 + button then
            local down = scs_input(value, devices.PMFD_SYSTEM) > 0
            dispatch_action(devices.MFD_SYSTEM, 11200 + button, down and 1 or 0)
            if command == 10130 + button and value == 1 then
                dispatch_action(devices.MFD_SYSTEM, 11200 + button, 0)
            end
            return
        end
    end
    if scs_input(value, devices.PMFD_SYSTEM) <= 0 then
        return
    end
    --Clipboards
    if command == 10054 and board_L == 0 then
        board_L = 1
    elseif command == 10054 and board_L == 1 then
        board_L = 0
    elseif command == 10055 and board_R == 0 then
        board_R = 1
    elseif command == 10055 and board_R == 1 then
        board_R = 0
    end
end

function update()
    --print_message_to_user(sensor_data.getHorizontalAcceleration())

    parameters.GARFIELD:set(garfield)
    parameters.TINT:set(tint)
    parameters.FLOOD_COLOR:set(flood_sel)
    parameters.PHOTO:set(family)
    parameters.CLIPBOARD_L:set(board_L)
    parameters.CLIPBOARD_R:set(board_R)
    parameters.VISOR:set(visor_color)

    -- Canopy ornament deflection: roll rate in deg/s * 0.01, pitch rate in rad/s / -1.5.
    local g_force = sensor_data.getVerticalAcceleration()
    local roll_rate = sensor_data.getRateOfRoll() / math.pi * 180 * 0.01
    local pitch_rate = sensor_data.getRateOfPitch() / -1.5
    parameters.TAIL_GFORCE:set(g_force)
    parameters.TAIL_ROLLRATE:set(roll_rate)
    parameters.TAIL_PITCHRATE:set(pitch_rate)

    local garfield_roll = roll_rate
    local garfield_pitch = pitch_rate
    -- Negative g adds to the simulated canopy ornament deflection.
    if g_force < 0 then
        garfield_roll = garfield_roll + g_force
    end
    --Pitch Logic
    parameters.GARFIELD_PITCH:set(garfield_pitch)
    parameters.GARFIELD_ROLL:set(garfield_roll)
    --print_message_to_user(garfield_roll)

    --WoW Logic
    if get_param_handle("EFM_GROUND_VALID"):get() > 0.5 then
        weight_on_wheels = get_param_handle("EFM_WEIGHT_ON_WHEELS"):get() > 0.5 and 1 or 0
    elseif
        sensor_data.getWOW_NoseLandingGear() == 0
        and sensor_data.getWOW_RightMainLandingGear() == 0
        and sensor_data.getWOW_LeftMainLandingGear() == 0
    then
        weight_on_wheels = 0 -- in air
    else
        weight_on_wheels = 1
    end
    --END WoW

    parameters.WoW:set(weight_on_wheels)
end

need_to_be_closed = false
