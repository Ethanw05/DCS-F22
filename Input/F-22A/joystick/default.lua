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


local res = external_profile("Config/Input/Aircrafts/base_joystick_binding.lua")
ignore_features(res.keyCommands,{"dragchute"})
-- Input profiles run outside the cockpit devices.lua environment.
-- Rows shared with the keyboard profile live in ../common_commands.lua; this file
-- holds only the joystick-only rows and axes.

local SelectLeft    = 10000
local SelectRight   = 10001
local SelectCenter  = 10002
local SelectAll     = 10003
local SelectStep    = 10004
local AirORIDE_T    = 10024
local L_BRAKE       = 10056
local R_BRAKE       = 10057
local B_BRAKE       = 10058

join(res.axisCommands,{
    --F-22A Custom Axis
    {action = B_BRAKE,                          name = _('F-22 Wheel Brake Both')},
    {action = L_BRAKE,                          name = _('F-22 Wheel Brake Left')},
    {action = R_BRAKE,                          name = _('F-22 Wheel Brake Right')},
    {action=10620,cockpit_device_id=14,name=_('Radar Cursor - Horizontal Axis'),category=_('F-22 HOTAS - Throttle')},
    {action=10621,cockpit_device_id=14,name=_('Radar Cursor - Vertical Axis'),category=_('F-22 HOTAS - Throttle')},
})

dofile(folder..'../common_commands.lua')(res, getfenv(1), {
    weapon_bay = {
    {down = SelectLeft,                 name = _('Weapon Bay: Select Left'),            category = _('F-22A HOTAS')},
    {down = SelectRight,                name = _('Weapon Bay: Select Right'),           category = _('F-22A HOTAS')},
    {down = SelectCenter,               name = _('Weapon Bay: Select Center'),          category = _('F-22A HOTAS')},
    {down = SelectAll,                  name = _('Weapon Bay: Select All'),             category = _('F-22A HOTAS')},
    {down = SelectStep,                 name = _('Weapon Bay: Select Toggle'),          category = _('F-22A HOTAS')},
    {down = AirORIDE_T,                 name = _('Weapon Bay: Override Toggle (AIR)'),  category = _('F-22A HOTAS')},
    },
    wheel_brakes = {
    {down = L_BRAKE, up = L_BRAKE, value_down = 1, value_up = -1,
        name = _('Wheel Brake Left On/Off'), category = _('Systems')},
    {down = R_BRAKE, up = R_BRAKE, value_down = 1, value_up = -1,
        name = _('Wheel Brake Right On/Off'), category = _('Systems')},
    },
})

-- folder is the device directory supplied by DCS Scripts/Input/Data.lua.
dofile(folder..'../irst_commands.lua')(res,getfenv(1))
dofile(folder..'../control_cleanup.lua')(res,getfenv(1),false)
dofile(folder..'../../../Cockpit/Scripts/Systems/HOTAS_Controls.lua').apply(res,_)
return res
