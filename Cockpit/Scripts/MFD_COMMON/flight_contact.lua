-- GPL-3.0-or-later. Own-flight member: filled disc carrying the flight position
-- number, with the aircraft symbol's nose crossbar and continuous nose vector.
-- Same anchor, rotation and vector parameters as aircraft_contact.lua.
local art = dofile(LockOn_Options.script_path .. 'MFD_COMMON/texture_art.lua')
local palette = dofile(LockOn_Options.script_path .. 'MFD_COMMON/radar_palette.lua')
local size = dofile(LockOn_Options.script_path .. 'MFD_COMMON/contact_size.lua')
return function(name, parent, parameter, number_parameter, scale, native_scale, level)
    local function add(e, suffix, owner)
        e.name = name .. suffix
        e.parent_element = owner
        e.level = level
        e.h_clip_relation = h_clip_relations.COMPARE
        e.collimated = false
        e.additive_alpha = false
        e.use_mipfilter = true
        Add(e)
    end
    local rotation = CreateElement('ceSimple')
    rotation.element_params = {parameter .. 'VECTOR_ROT'}
    rotation.controllers = {{'rotate_using_parameter', 0, 1}}
    add(rotation, '_BODY', parent)
    add(art.quad('flight_member', 0, 0, size.member * scale, size.member * scale, 'flight'), '_ICON', name .. '_BODY')
    local nose = CreateElement('ceSimple')
    nose.init_pos = {0, .0502 * (.145 / .14) * size.member_ratio * scale, 0}
    nose.element_params = {parameter .. 'VECTOR_VALID'}
    nose.controllers = {{'parameter_in_range', 0, .9, 1.1}}
    add(nose, '_NOSE', name .. '_BODY')
    local bar = CreateElement('ceSimpleLineObject')
    bar.vertices = {{0, 0}, {0, .001}}
    bar.primitivetype = 'lines'
    bar.material = MakeMaterial(nil, palette.linear.flight)
    bar.width = .009 * size.ratio * scale * native_scale
    bar.element_params = {parameter .. 'VECTOR_LEN'}
    bar.controllers = {{'line_object_set_point_using_parameters', 1, 0, 0, 0, native_scale * scale}}
    add(bar, '_VECTOR', name .. '_NOSE')
    -- Upright white number sized to fill the disc.
    local digit = CreateElement('ceStringSLine')
    digit.material = 'F22_AA_FONT_FLIGHT_NUMBER'
    digit.init_pos = {0, 0, 0}
    digit.alignment = 'CenterCenter'
    local h = .0064 * size.member_ratio * scale
    digit.stringdefs = {h, h * .62, 0, 0}
    digit.formats = {'%.0f'}
    digit.element_params = {number_parameter}
    digit.controllers = {{'text_using_parameter', 0, 0}}
    add(digit, '_NUMBER', parent)
end
