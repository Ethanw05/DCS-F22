-- GPL-3.0-or-later. One small class marker; no alert/selection brackets or stems.
return function(api,parent,name,parameter,color,motion_parameter)
    if api.icon then
        local assets={'aircraft','sam','aaa','ship','missile'}
        for kind=1,5 do
            local at=name..'_'..kind
            at=api.group(at,{parameter},{{'parameter_in_range',0,kind-.1,kind+.1}},parent)or at
            if kind==1 and api.aircraft and motion_parameter then
                api.aircraft(at,at..'_MOTION',motion_parameter,color)
            else
                local size = kind == 2 and .09 or kind == 5 and .105 or .14
                api.icon(assets[kind],0,0,size,size,color,at)
            end
        end
        return
    end
    local shapes={
        [2]={{-.025,-.018,0,.028},{0,.028,.025,-.018},{.025,-.018,-.025,-.018}},
        [3]={{-.022,-.022,-.022,.022},{-.022,.022,.022,.022},{.022,.022,.022,-.022},{.022,-.022,-.022,-.022}},
        [4]={{-.028,.018,.028,.018},{.028,.018,.018,-.018},{.018,-.018,-.018,-.018},{-.018,-.018,-.028,.018}},
        [5]={{-.022,.025,0,-.025},{0,-.025,.022,.025}},
    }
    for kind=1,5 do
        local at=name..'_'..kind
        at=api.group(at,{parameter},{{'parameter_in_range',0,kind-.1,kind+.1}},parent)or at
        if kind==1 then api.circle(0,0,.018,color,at,1.2)
        else
            for _,s in ipairs(shapes[kind])do api.line(s[1],s[2],s[3],s[4],color,at,1.2)end
        end
    end
end
