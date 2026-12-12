-- GPL-3.0-or-later. One rotating aircraft body and a continuous nose vector.
local art = dofile(LockOn_Options.script_path .. 'MFD_COMMON/texture_art.lua')
local palette = dofile(LockOn_Options.script_path .. 'MFD_COMMON/radar_palette.lua')
-- `ratio` (optional) shrinks the symbol and its nose anchor; the velocity
-- vector keeps its map length.
return function(name, parent, parameter, color, scale, native_scale, level, ratio)
    ratio = ratio or 1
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
    add(art.quad('aircraft', 0, 0, .145 * ratio * scale, .145 * ratio * scale, color), '_ICON', name .. '_BODY')
    -- Anchor at the crossbar of the supplied artwork, where the baked stem was removed.
    local nose = CreateElement('ceSimple')
    nose.init_pos = {0, .0502 * (.145 / .14) * ratio * scale, 0}
    nose.element_params = {parameter .. 'VECTOR_VALID'}
    nose.controllers = {{'parameter_in_range', 0, .9, 1.1}}
    add(nose, '_NOSE', name .. '_BODY')
    local bar = CreateElement('ceSimpleLineObject')
    bar.vertices = {{0, 0}, {0, .001}}
    bar.primitivetype = 'lines'
    bar.material = MakeMaterial(nil, palette.linear[color])
    bar.width = .009 * ratio * scale * native_scale
    bar.element_params = {parameter .. 'VECTOR_LEN'}
    bar.controllers = {{'line_object_set_point_using_parameters', 1, 0, 0, 0, native_scale * scale}}
    add(bar, '_VECTOR', name .. '_NOSE')
end
