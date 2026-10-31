-- GPL-3.0-or-later. User missile emblem; all flyout timing is explicitly estimated.
return function(api, view, root)
    local label_x, label_y = 0, -.075
    if view == 'DEF' then label_x, label_y = .18, -.025 end
    for i = 1, 8 do
        local p = string.format('F22_FLY_%02d_',i)
        local name = 'F22_FLY_'..view..'_'..i
        api.group(name, {p..view..'_VALID',p..view..'_X',p..view..'_Y'}, {
            {'parameter_in_range',0,.9,1.1}, {'move_left_right_using_parameter',1,1},
            {'move_up_down_using_parameter',2,1}},root)
        api.group(name..'_ROT',{p..'ROT'},{{'rotate_using_parameter',0,1}},name)
        api.icon('missile',0,0,.105,.105,'green',name..'_ROT')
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
