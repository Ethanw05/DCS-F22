-- luacheck: globals _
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


local res = external_profile("Config/Input/Aircrafts/base_keyboard_binding.lua")
ignore_features(res.keyCommands,{"dragchute"})
-- Input profiles run outside the cockpit devices.lua environment.
-- Rows shared with the joystick profile live in ../common_commands.lua; this file
-- holds only the keyboard default combos and the keyboard-only rows.

local SelectLeft    = 10000
local SelectRight   = 10001
local SelectCenter  = 10002
local SelectAll     = 10003
local SelectStep    = 10004
local AirORIDE_T    = 10024
local BrakesON      = 10038
local BrakesOFF     = 10039
local L_BRAKE       = 10056
local R_BRAKE       = 10057

dofile(folder..'../common_commands.lua')(res, getfenv(1), {
    weapon_bay = {
    {down = SelectLeft,                 name = _('Weapon Bay Select Left'),             category = _('F-22A HOTAS')},
    {down = SelectRight,                name = _('Weapon Bay Select Right'),            category = _('F-22A HOTAS')},
    {down = SelectCenter,               name = _('Weapon Bay Select Center'),           category = _('F-22A HOTAS')},
    {down = SelectAll,                  name = _('Weapon Bay Select All'),              category = _('F-22A HOTAS')},
    {down = SelectStep,                 name = _('Weapon Bay Select Toggle'),           category = _('F-22A HOTAS')},
    {down = AirORIDE_T,                 name = _('Weapon Bay Override Toggle (AIR)'),   category = _('F-22A HOTAS')},
    },
    wheel_brakes = {
    {down = BrakesON, up = BrakesOFF,   name = _('Wheel Brakes Both'),                  category = _('F-22A Systems')},
    {down = L_BRAKE, up = L_BRAKE, value_down = 1, value_up = -1,
        name = _('Wheel Brakes Left'),                  category = _('F-22A Systems')},
    {down = R_BRAKE, up = R_BRAKE, value_down = 1, value_up = -1,
        name = _('Wheel Brakes Right'),                 category = _('F-22A Systems')},
    {combos = {{key = 'A', reformers = {'LCtrl'}}},
        down = iCommandPlaneWheelBrakeLeftOn, up = iCommandPlaneWheelBrakeLeftOff,
        name = _('Wheel Brake Left On/Off'),             category = _('Systems')},
    {combos = {{key = 'A', reformers = {'LAlt'}}},
        down = iCommandPlaneWheelBrakeRightOn, up = iCommandPlaneWheelBrakeRightOff,
        name = _('Wheel Brake Right On/Off'),            category = _('Systems')},
    },
    -- Default keys for shared rows, by command.
    combos = {
    {iCommandPlaneAirRefuel,                        {{key = 'R', reformers = {'LCtrl'}}}},
    {iCommandPlaneJettisonFuelTanks,                {{key = 'R', reformers = {'LAlt'}}}},
    {iCommandPlane_HOTAS_NoseWheelSteeringButton,   {{key = 'S'}}},
    {iCommandPlane_HOTAS_NoseWheelSteeringButtonOff, {{key = 'Q', reformers = {'LAlt'}}}},
    {iCommandPlaneModeBVR,                          {{key = '2'}}},
    {iCommandPlaneModeVS,                           {{key = '3'}}},
    {iCommandPlaneModeBore,                         {{key = '4'}}},
    {iCommandPlaneChangeLock,                       {{key = 'Enter'}}},
    {iCommandSensorReset,                           {{key = 'Back'}}},
    {iCommandPlaneRadarOnOff,                       {{key = 'I'}}},
    {iCommandPlaneRadarChangeMode,                  {{key = 'I', reformers = {'RAlt'}}}},
    {iCommandPlaneRadarCenter,                      {{key = 'I', reformers = {'RCtrl'}}}},
    {iCommandPlaneRadarUp,                          {{key = ';'}}},
    {iCommandPlaneRadarDown,                        {{key = '.'}}},
    {iCommandPlaneRadarLeft,                        {{key = ','}}},
    {iCommandPlaneRadarRight,                       {{key = '/'}}},
    {iCommandPlaneZoomIn,                           {{key = '='}}},
    {iCommandPlaneZoomOut,                          {{key = '-'}}},
    {iCommandDecreaseRadarScanArea,                 {{key = '-', reformers = {'RCtrl'}}}},
    {iCommandIncreaseRadarScanArea,                 {{key = '=', reformers = {'RCtrl'}}}},
    {iCommandChangeRWRMode,                         {{key = 'R', reformers = {'RShift'}}}},
    -- Gain keys differ from the stock RShift+RCtrl/RAlt+H: the base profile uses those for HUD brightness.
    {iCommandViewNightVisionGogglesOn,              {{key = 'H', reformers = {'RShift'}}}},
    {iCommandPlane_Helmet_Brightess_Up,             {{key = 'N', reformers = {'RCtrl'}}}},
    {iCommandPlane_Helmet_Brightess_Down,           {{key = 'N', reformers = {'RCtrl', 'RAlt'}}}},
    {iCommandPlaneThreatWarnSoundVolumeDown,        {{key = ',', reformers = {'RAlt'}}}},
    {iCommandPlaneThreatWarnSoundVolumeUp,          {{key = '.', reformers = {'RAlt'}}}},
    {10721,                                         {{key = '1', reformers = {'LCtrl', 'LShift'}}}},
    {10730,                                         {{key = '2', reformers = {'LCtrl', 'LShift'}}}},
    {10729,                                         {{key = '3', reformers = {'LCtrl', 'LShift'}}}},
    {10728,                                         {{key = '4', reformers = {'LCtrl', 'LShift'}}}},
    {10719,                                         {{key = '5', reformers = {'LCtrl', 'LShift'}}}},
    {10724,                                         {{key = 'A', reformers = {'LCtrl', 'LShift'}}}},
    },
})

-- Keep keyboard shortcuts on their single current control entry.
dofile(folder..'../irst_commands.lua')(res,getfenv(1))
dofile(folder..'../control_cleanup.lua')(res,getfenv(1),true)
dofile(folder..'../../../Cockpit/Scripts/Systems/HOTAS_Controls.lua').apply(res,_)
return res
