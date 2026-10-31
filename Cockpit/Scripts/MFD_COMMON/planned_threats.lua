-- GPL-3.0-or-later. Yellow nominal engagement rings on both scopes.
return function(api, view, gain, root)
    local P = dofile(LockOn_Options.script_path .. 'Systems/Planned_Threat_Data.lua')
    local parent = 'F22_PLAN_' .. view
    api.group(parent, {parent..'_READY'}, {{'parameter_in_range',0,.9,1.1}}, root)
    for i = 1, P.capacity do
        local p = string.format('F22_PLAN_%s_%02d_', view, i)
        local name = parent .. '_SITE_' .. i
        api.group(name, {p..'VALID'}, {{'parameter_in_range',0,.9,1.1}}, parent)
        -- DCS draws ceSimpleLineObject as a connected strip. Independent pairs
        -- prevent clipped gaps from being joined through the display origin.
        -- Each element also stays within the native parameter-index range.
        for j = 0, P.segments+1 do
            local ring = CreateElement('ceSimpleLineObject')
            local a, b = 2*j, 2*j+1
            ring.vertices = {{0,0},{.001,0}}
            ring.primitivetype = 'lines'
            ring.element_params = {p..'PX'..a,p..'PY'..a,p..'PX'..b,p..'PY'..b}
            ring.controllers = {
                {'line_object_set_point_using_parameters',0,0,1,gain,gain},
                {'line_object_set_point_using_parameters',1,2,3,gain,gain},
            }
            -- Heavy enough to remain continuous at normal cockpit viewing distance.
            ring.material, ring.width = api.materials.yellow, .009*gain
            api.add(ring, name..'_RING_'..j, name)
        end
        local at = name..'_ICON'
        api.group(at, {p..'X',p..'Y',p..'ICON'}, {
            {'move_left_right_using_parameter',0,1}, {'move_up_down_using_parameter',1,1},
            {'parameter_in_range',2,.9,1.1}}, parent)
        local size = view == 'RADAR' and .13 or .065
        api.icon('sam',0,0,size,size,'yellow',at)
    end
    local limit = parent..'_LIMIT'
    api.group(limit, {'F22_PLANNED_LIMIT'}, {{'parameter_in_range',0,.9,1.1}}, parent)
    api.text('RING LIMIT',-.55,-.78,nil,'yellow',limit,.003)
end
