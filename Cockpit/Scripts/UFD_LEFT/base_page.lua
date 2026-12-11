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
local function text(font, x, y, size, alignment, value, gates, parameter, parent)
    sequence = sequence + 1
    local e = CreateElement "ceStringPoly"
    e.name = "ufd_left_" .. sequence
    if parent then e.parent_element = parent end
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

-- The center stays available for the warning list on both CNI pages.
local class_fonts = {[Icaw.WARNING] = UFD_RED, [Icaw.CAUTION] = UFD_YEL, [Icaw.ADVISORY] = UFD_GRN}
for line = 1, Icaw.lines do
    for class, font in pairs(class_fonts) do
        text(font, -24, 33 - (line - 1) * 5.8, 0.0038, "LeftCenter", "%s",
            {{"F22_ICAW_CLASS_" .. line, class - 0.1, class + 0.1}}, "F22_ICAW_LINE_" .. line)
    end
end
text(UFD_GRN, 26, -45, 0.0041, "CenterCenter", "%s", nil, "F22_ICAW_PAGE_TEXT")
text(UFD_YEL, 0, 42, 0.0038, "CenterCenter", "BACKUP", {{"F22_CNI_BACKUP", 0.9, 1.1}})

local function page_root(name, value)
    local e = CreateElement "ceSimple"
    e.name = name
    e.collimated = false
    e.level = 2
    e.h_clip_relation = h_clip_relations.COMPARE
    e.element_params = {"F22_CNI_DETAIL"}
    e.controllers = {{"parameter_in_range", 0, value - 0.1, value + 0.1}}
    Add(e)
    return name
end
local main = page_root("ufd_left_summary", 0)
local detail = page_root("ufd_left_detail", 1)
local function field(parent, x, y, align, format, parameter, gates)
    text(UFD_GRN, x, y, 0.0041, align, format, gates, parameter, parent)
end
local function state(key, value)
    return {key, value - 0.1, value + 0.1}
end
local left, right = -66, 66
for i = 1, 2 do
    local x = i == 1 and left or right
    local align = i == 1 and "LeftCenter" or "RightCenter"
    local ui = "F22_COM" .. i .. "_UI_"
    local valid, on = state(ui .. "VALID", 1), state(ui .. "ON", 1)
    field(main, x, 42, align, "UHF  " .. i, nil, {valid, {ui .. "HZ", 224999999.5, 1e9}})
    field(main, x, 42, align, "VHF  " .. i, nil, {valid, {ui .. "HZ", 0.5, 224999999.5}})
    field(main, x, 42, align, "COM  " .. i, nil, {state(ui .. "VALID", 0)})
    field(main, x, 36, align, "%.3f", "F22_CNI_COM" .. i .. "_MHZ", {valid, on})
    field(main, x, 36, align, "OFF", nil, {valid, state(ui .. "ON", 0)})
    field(main, x, 36, align, "---", nil, {state(ui .. "VALID", 0)})
    local tx_x = i == 1 and -36 or 36
    text(UFD_GRN, tx_x, 42, 0.0031, "CenterCenter", "TX", {valid, on, state("F22_CNI_COM_TX", i)}, nil, main)
end

-- The sim exposes Link 16 terminal state for the datalink position in the artwork.
field(main, 42, 7, "LeftCenter", "LINK 16")
for i, label in ipairs({"OFF", "N/A", "RX", "ON"}) do
    field(main, 42, 1, "LeftCenter", label, nil, {state("F22_LINK16_DISPLAY_STATE", i - 1)})
end

for i, label in ipairs({"IFF STBY", "IFF NORM", "IFF EMERG", "IFF RDO FAIL"}) do
    field(main, left, -30, "LeftCenter", label, nil, {state("F22_CNI_IFF_STATE", i - 1)})
end
field(main, left, -36, "LeftCenter", "%s", "F22_CNI_IFF_TEXT", {{"F22_CNI_IFF_STATE", 0.9, 3.1}})
field(main, left, -42, "LeftCenter", "%s", "F22_CNI_SQUAWK_TEXT")

local enabled = state("F22_CNI_IFFI_INHIBIT", 0)
local available = state("F22_CNI_IFFI_AVAILABLE", 1)
local ready = state("F22_RADAR_IFF_UNAVAILABLE", 0)
field(main, right, -16, "RightCenter", "AAI N/A", nil, {state("F22_CNI_IFFI_AVAILABLE", 0)})
field(main, right, -16, "RightCenter", "AAI STBY", nil, {available, state("F22_CNI_IFFI_INHIBIT", 1)})
field(main, right, -16, "RightCenter", "AAI N/A", nil, {available, enabled, state("F22_RADAR_IFF_UNAVAILABLE", 1)})
field(main, right, -16, "RightCenter", "AAI NORM", nil, {available, enabled, ready})
for i, label in ipairs({"M4", "M5", "M4+M5"}) do
    field(main, right, -22, "RightCenter", label, nil, {available, enabled, ready, state("F22_CNI_IFFI_MODES", i)})
end
for i, label in ipairs({"MAN", "AUTO"}) do
    field(main, right, -28, "RightCenter", label, nil, {available, enabled, ready, state("F22_RADAR_IFF_AUTO", i - 1)})
end

-- The secondary page keeps the remaining readouts accessible with the page key.
field(detail, left, 40, "LeftCenter", "COM 3")
field(detail, left, 34, "LeftCenter", "%s", "F22_CNI_COM3_TEXT")
field(detail, left, 12, "LeftCenter", "%s", "F22_CNI_TCN_TEXT")
field(detail, left, 5, "LeftCenter", "%s", "F22_CNI_ILS_TEXT")
field(detail, left, -2, "LeftCenter", "%s", "F22_CNI_GINS_TEXT")
field(detail, right, 40, "RightCenter", "FUEL %.0f", "F22_FUEL_TOTAL_LB", {state("F22_FUEL_TOTAL_VALID", 1)})
field(detail, right, 40, "RightCenter", "FUEL ---", nil, {state("F22_FUEL_TOTAL_VALID", 0)})
field(detail, right, 33, "RightCenter", "J %.0f", "F22_JOKER_LB")
field(detail, right, 26, "RightCenter", "B %.0f", "F22_BINGO_LB")

local function readout(name, label, y, parameter, format, valid)
    field(detail, 30, y, "LeftCenter", label)
    reading.add({name = name, parent_element = detail, material = UFD_GRN, init_pos = {right, y, 0}, alignment = "RightCenter",
        stringdefs = {0.0041, 0.0041, 0, 0}, additive_alpha = true, collimated = false, isdraw = true,
        use_mipfilter = true, h_clip_relation = h_clip_relations.COMPARE, level = 2,
        element_params = {"UFD_OPACITY", parameter, "L_WAR_OPACITY"}, formats = {format},
        controllers = {{"opacity_using_parameter", 0}, {"text_using_parameter", 1, 0},
            {"parameter_in_range", 2, 0.9, 1.1}}}, valid, 'ceStringPoly')
end
readout('F22_SIDE_LEFT_G_NUM', "G", 4, "GFORCE", "%02.1f", 'F22_SIDE_G_VALID')
readout('F22_SIDE_LEFT_AOA_NUM', "AOA", -3, "AOA", "%02.2f", 'F22_SIDE_AOA_VALID')
readout('F22_SIDE_LEFT_MACH_NUM', "MACH", -10, "MACH", "%02.2f", 'F22_SIDE_MACH_VALID')
