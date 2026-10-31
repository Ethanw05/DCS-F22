-- GPL-3.0-or-later. Live achieved thrust in the screenshot's two-gauge layout.
-- Arc travel is a display convention; it is not an F119 operating limit.
return function(D)
    D.text('THRUST',0,.65,nil,'green',.0033)
    D.text('LBP',0,.59,nil,'green',.0025)
    for index, side in ipairs({'L','R'}) do
        local x = (index == 1 and -.30 or .30)
        local prefix = 'F22_ENGINE_' .. side .. '_'
        local valid = D.choice(prefix .. 'THRUST_VALID',1)
        local pointer = D.choice(prefix .. 'THRUST_PERCENT_VALID',1,valid)
        D.art('gauge',x,.65,.24,.24,'green')
        D.text('%.0fK',x-.12,.74,side..'_THRUST_KLBF','green',.0034,valid)
        D.text('--',x-.12,.74,nil,'green',.0034,D.choice(prefix..'THRUST_VALID',0))
        local rotation = CreateElement('ceSimple')
        rotation.init_pos = {x*D.scale,.65*D.scale,0}
        rotation.element_params = {side..'_THRUST_PCT'}
        rotation.controllers = {{'rotate_using_parameter',0,-math.pi*1.5/100}}
        local parent = D.add(rotation,pointer)
        D.line(0,0,0,.09,'green',parent)
    end
end
