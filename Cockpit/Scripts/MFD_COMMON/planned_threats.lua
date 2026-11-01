-- GPL-3.0-or-later. Yellow nominal engagement rings on both scopes.
return function(api, view, gain, root)
    local R = dofile(LockOn_Options.script_path .. 'Systems/Threat_Ring_Geometry.lua')
    local P = dofile(LockOn_Options.script_path .. 'Systems/Planned_Threat_Data.lua')
    local parent = 'F22_PLAN_' .. view
    api.group(parent, {parent..'_READY'}, {{'parameter_in_range',0,.9,1.1}}, root)
    for i = 1, P.capacity do
        local p = string.format('F22_PLAN_%s_%02d_', view, i)
        local name = parent .. '_SITE_' .. i
        api.group(name, {p..'VALID'}, {{'parameter_in_range',0,.9,1.1}}, parent)
        for j=1,R.strips do
            local ring=CreateElement('ceSimpleLineObject')
            local vertices,params,controllers={},{},{ }
            local key=p..'STRIP_'..j..'_'
            for k=1,R.points do
                vertices[k]={0,0}
                params[#params+1]=key..'X'..k;params[#params+1]=key..'Y'..k
                controllers[#controllers+1]={'line_object_set_point_using_parameters',
                    k-1,2*k-2,2*k-1,gain,gain}
            end
            params[#params+1]=key..'VALID'
            controllers[#controllers+1]={'parameter_in_range',#params-1,.9,1.1}
            ring.vertices,ring.element_params,ring.controllers=vertices,params,controllers
            ring.primitivetype='lines'
            -- Fixed screen-space width: range changes geometry, never line weight.
            ring.material,ring.width=api.materials.yellow,.0035*gain
            api.add(ring,name..'_RING_'..j,name)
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
