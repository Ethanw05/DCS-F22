local reading=dofile(LockOn_Options.script_path..'MFD_COMMON/qualified_readout.lua')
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
	
	CONTRIBUTORS:

	Copyright (c) 2025: Branden Hooper
	Changes:
	Added AOA, MACH and G to UFD Screen

	2026: left up-front display rebuilt as the ICAW / CNI display (see below).
	
]]
-- Left up-front display: Integrated Caution, Advisory and Warning (ICAW) list
-- and Communication/Navigation/Identification (CNI) summary. Game simulation.
-- Public sources: AFMAN 11-2F-22A Vol 3 (ICAW message names, fuel states);
-- 1990s programme description (up-front displays show ICAW, CNI, the standby
-- flight group and fuel; 12 ICAW messages, the rest on sub-pages); Code One
-- (the up-front displays are not reconfigurable). Layout is this mod's own.
-- The list comes from Systems/ICAW_System.lua, CNI text from F22_CNI_* owners.
dofile(LockOn_Options.script_path.."UFD_LEFT/definitions.lua")
dofile(LockOn_Options.script_path.."fonts.lua")
dofile(LockOn_Options.script_path.."materials.lua")
local Icaw = dofile(LockOn_Options.script_path.."Systems/ICAW_Model.lua")

local MASK_BOX = MakeMaterial(LockOn_Options.script_path.."../Scripts/IndicationTextures/mask_box.dds", {0, 0, 0, 255})
local MASK_RED = MakeMaterial(nil, {255, 0, 0, 255})
local MASK_BLUE = MakeMaterial(nil, {0, 0, 255, 255})
local half_width, half_height = 75, 50

local function mask(name, material, relation)
    local e = CreateElement "ceMeshPoly"
    e.name = name
    e.primitivetype = "triangles"
    e.vertices = {{-half_width, -half_height}, {half_width, -half_height}, {half_width, half_height}, {-half_width, half_height}}
    e.indices = {0, 1, 2, 2, 3, 0}
    e.material = material
    e.init_pos = {0, 0, 0}
    e.init_rot = {0, 0, 0}
    e.h_clip_relation = relation
    e.level = 1
    e.collimated = false
    e.isvisible = false
    Add(e)
end
mask("ufd_left_field", MASK_RED, h_clip_relations.REWRITE_LEVEL)
mask("ufd_left_clip", MASK_BLUE, h_clip_relations.INCREASE_IF_LEVEL)

local background = CreateElement "ceTexPoly"
background.name = "ufd_left_background"
background.material = MASK_BOX
background.change_opacity = false
background.collimated = false
background.isvisible = true
background.init_pos = {0, 0, 0}
background.init_rot = {0, 0, 0}
background.vertices = {{-100, 100}, {100, 100}, {100, -100}, {-100, -100}}
background.indices = {0, 1, 2, 2, 3, 0}
background.tex_coords = {{0, 0}, {1, 0}, {1, 1}, {0, 1}}
background.element_params = {"UFD_OPACITY"}
background.controllers = {{"opacity_using_parameter", 0}}
background.level = 2
background.h_clip_relation = h_clip_relations.COMPARE
Add(background)

-- Every element is lit only while the display format is powered
-- (L_WAR_OPACITY, a binary selector) and follows the brightness knob.
-- gates: {parameter, low, high} visibility conditions. parameter: text source.
local sequence = 0
local function text(font, x, y, size, alignment, value, gates, parameter)
    sequence = sequence + 1
    local e = CreateElement "ceStringPoly"
    e.name = "ufd_left_" .. sequence
    e.material = font
    e.init_pos = {x, y, 0}
    e.init_rot = {0, 0, 0}
    e.alignment = alignment
    e.stringdefs = {size, size, 0.0004, 0.001}
    e.h_clip_relation = h_clip_relations.COMPARE
    e.level = 2
    local parameters = {"L_WAR_OPACITY", "UFD_OPACITY"}
    local controllers = {{"parameter_in_range", 0, 0.9, 1.1}, {"opacity_using_parameter", 1}}
    for index = 1, #(gates or {}) do
        local gate = gates[index]
        parameters[#parameters + 1] = gate[1]
        controllers[#controllers + 1] = {"parameter_in_range", #parameters - 1, gate[2], gate[3]}
    end
    if parameter then
        parameters[#parameters + 1] = parameter
        controllers[#controllers + 1] = {"text_using_parameter", #parameters - 1, 0}
        e.formats = {value}
        e.value = ""
    else
        e.formats = {"%s"}
        e.value = value
    end
    e.element_params = parameters
    e.controllers = controllers
    Add(e)
    return e
end

-- ICAW list: warnings red, cautions yellow, advisories green; the owner sorts
-- (class, then newest first), pages and flashes unacknowledged alerts.
local list_x, list_top, list_step, list_size = -62, 35.5, 6.6, 0.0046
local class_fonts = {[Icaw.WARNING] = UFD_RED, [Icaw.CAUTION] = UFD_YEL, [Icaw.ADVISORY] = UFD_GRN}
text(UFD_FONT, list_x, 42.5, 0.0036, "LeftCenter", "ICAW")
text(UFD_FONT, -8, 42.5, 0.0036, "RightCenter", "%s", nil, "F22_ICAW_PAGE_TEXT")
for line = 1, Icaw.lines do
    local y = list_top - (line - 1) * list_step
    for class, font in pairs(class_fonts) do
        text(font, list_x, y, list_size, "LeftCenter", "%s",
            {{"F22_ICAW_CLASS_" .. line, class - 0.1, class + 0.1}}, "F22_ICAW_LINE_" .. line)
    end
end

-- CNI summary (read-only): confirmed radio channels, transponder modes and
-- Mode 3 code, TACAN, ILS and the navigation GINS source.
local cni_x, cni_top, cni_step, cni_size = 0, 35.5, 6.2, 0.0040
text(UFD_FONT, cni_x, 42.5, 0.0036, "LeftCenter", "CNI")
text(UFD_YEL, 62, 42.5, 0.0036, "RightCenter", "BACKUP", {{"F22_CNI_BACKUP", 0.9, 1.1}})
local cni_rows = {
    {"C1 %s", "F22_CNI_COM1_TEXT"}, {"C2 %s", "F22_CNI_COM2_TEXT"}, {"C3 %s", "F22_CNI_COM3_TEXT"},
    {"IFF %s", "F22_CNI_IFF_TEXT"}, {"M3 %s", "F22_CNI_SQUAWK_TEXT"},
    {"%s", "F22_CNI_TCN_TEXT"}, {"%s", "F22_CNI_ILS_TEXT"}, {"NAV %s", "F22_CNI_GINS_TEXT"},
}
for row = 1, #cni_rows do
    text(UFD_GRN, cni_x, cni_top - (row - 1) * cni_step, cni_size, "LeftCenter", cni_rows[row][1], nil, cni_rows[row][2])
end
-- Transmit-selected radio marker.
for radio = 1, 2 do
    text(UFD_FONT, 60, cni_top - (radio - 1) * cni_step, cni_size, "RightCenter", "TX",
        {{"F22_CNI_COM_TX", radio - 0.1, radio + 0.1}})
end

-- Fuel quantity with the pilot-set Joker (J) and Bingo (B) values, pounds.
-- The fuel state (JOKER / BINGO / MIN FUEL / EMER FUEL) is an ICAW advisory.
local fuel_top = cni_top - #cni_rows * cni_step - 1.4
text(UFD_GRN, cni_x, fuel_top, cni_size, "LeftCenter", "FUEL %.0f", {{"F22_FUEL_TOTAL_VALID", 0.9, 1.1}}, "F22_FUEL_TOTAL_LB")
text(UFD_GRN, cni_x, fuel_top, cni_size, "LeftCenter", "FUEL ---", {{"F22_FUEL_TOTAL_VALID", -0.1, 0.1}})
text(UFD_GRN, cni_x, fuel_top - cni_step, cni_size, "LeftCenter", "J %.0f", nil, "F22_JOKER_LB")
text(UFD_GRN, 32, fuel_top - cni_step, cni_size, "LeftCenter", "B %.0f", nil, "F22_BINGO_LB")

-- Qualified G, angle of attack and Mach readouts kept from the former status page.
local function readout(name, label, x, y, parameter, format, valid)
    text(UFD_GRN, x, y, 0.0040, "LeftCenter", label)
    reading.add({name = name, material = UFD_GRN, init_pos = {x + 26, y, 0}, alignment = "RightCenter",
        stringdefs = {0.0040, 0.0040, 0, 0}, additive_alpha = true, collimated = false, isdraw = true,
        use_mipfilter = true, h_clip_relation = h_clip_relations.COMPARE, level = 2,
        element_params = {"UFD_OPACITY", parameter, "L_WAR_OPACITY"}, formats = {format},
        controllers = {{"opacity_using_parameter", 0}, {"text_using_parameter", 1, 0},
            {"parameter_in_range", 2, 0.9, 1.1}}}, valid, 'ceStringPoly')
end
local data_top = fuel_top - 2 * cni_step - 1.4
readout('F22_SIDE_LEFT_G_NUM', "G:", cni_x, data_top, "GFORCE", "%02.1f", 'F22_SIDE_G_VALID')
readout('F22_SIDE_LEFT_AOA_NUM', "A:", 32, data_top, "AOA", "%02.2f", 'F22_SIDE_AOA_VALID')
readout('F22_SIDE_LEFT_MACH_NUM', "M:", cni_x, data_top - cni_step, "MACH", "%02.2f", 'F22_SIDE_MACH_VALID')
