-- GPL-3.0-or-later. User missile emblem; all flyout timing is explicitly estimated.
local palette = dofile(LockOn_Options.script_path .. 'MFD_COMMON/radar_palette.lua')
return function(api, view, root)
    local label_x, label_y = 0, -.075
    if view == 'DEF' then label_x, label_y = .18, -.025 end
    for i = 1, 8 do
        local p = string.format('F22_FLY_%02d_',i)
        local name = 'F22_FLY_'..view..'_'..i
        api.group(name, {p..view..'_VALID',p..view..'_X',p..view..'_Y'}, {
            {'parameter_in_range',0,.9,1.1}, {'move_left_right_using_parameter',1,1},
            {'move_up_down_using_parameter',2,1}},root)
        -- Track line from the missile cue to the target it is guiding on.
        -- api.move_gain converts page units to this display's physical units.
        if api.move_gain then
            local track = CreateElement('ceSimpleLineObject')
            track.material = MakeMaterial(nil, palette.linear.green)
            track.vertices = {{0,0},{.001,0}}
            track.primitivetype = 'lines'
            track.width = .005*api.move_gain
            track.element_params = {p..view..'_DX',p..view..'_DY'}
            track.controllers = {{'line_object_set_point_using_parameters',1,0,1,api.move_gain,api.move_gain}}
            api.add(track,name..'_TRACK_LINE',name)
        end
        api.group(name..'_ROT',{p..'ROT'},{{'rotate_using_parameter',0,1}},name)
        api.icon('missile',0,0,.105,.105,'green',name..'_ROT')
        -- Missile number, matching the HUD AMRAAM rows (launch sequence).
        api.text('M%.0f',0,.07,p..'SEQUENCE','green',name,.0032)
        api.group(name..'_LIVE',{p..'LOST'},{{'parameter_in_range',0,-.1,.1}},name)
        for phase,label in ipairs({'ACT E%.0f','A E%.0f','TTG E%.0f'}) do
            local at = name..'_PHASE_'..phase
            api.group(at,{p..'PHASE'},{{'parameter_in_range',0,phase-.1,phase+.1}},name..'_LIVE')
            api.text(label,label_x,label_y,p..'SECONDS','green',at,.0032)
        end
        api.group(name..'_LOST',{p..'LOST'},{{'parameter_in_range',0,.9,1.1}},name)
        api.text('LOST',label_x,label_y,nil,'yellow',name..'_LOST',.0032)
    end
end
