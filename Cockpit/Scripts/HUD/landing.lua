-- GPL-3.0-or-later. Hornet HUD_common.lua geometry, converted from DIs.
-- Installed MDG_units.lua: 1 display increment = 0.34 milliradians.
return function(api)
    local di=.34/(1000*api.layout_scale)
    local width=.8/(1000*api.layout_scale)
    -- Complete E-bracket from the installed 146-E-bracket SVG: 100-DI
    -- spine, 15-DI outer prongs, 8-DI center prong, at the Lua's 1.2 scale.
    -- It remains visible at on-speed instead of disappearing into two flags.
    api.group('HUD_EBRACKET',-60*di,0,{'HUD_EBRACKET_OFFSET','HUD_EBRACKET_VALID'},
        {{'move_up_down_using_parameter',0,1/api.layout_scale},{'parameter_in_range',1,.9,1.1}},'HUD_FPM')
    local bracket_di=1.2*di
    api.line(0,-50*bracket_di,0,50*bracket_di,width,'HUD_EBRACKET','HUD_EBRACKET_SPINE')
    api.line(0,50*bracket_di,15*bracket_di,50*bracket_di,width,'HUD_EBRACKET','HUD_EBRACKET_TOP')
    api.line(0,0,8*bracket_di,0,width,'HUD_EBRACKET','HUD_EBRACKET_CENTER')
    api.line(0,-50*bracket_di,15*bracket_di,-50*bracket_di,width,'HUD_EBRACKET','HUD_EBRACKET_BOTTOM')
    local full=12/(1000*api.layout_scale)
    api.group('HUD_ILS_RAW',0,0,{'HUD_ILS_DISPLAY_ENABLE','HUD_ROLL'},
        {{'parameter_in_range',0,.9,1.1},{'rotate_using_parameter',1,1}},'HUD_FPM')
    api.group('HUD_LOCALIZER_BAR',0,0,{'HUD_ILS_LOC_VALID','HUD_ILS_LOC'},
        {{'parameter_in_range',0,.9,1.1},{'move_left_right_using_parameter',1,full}},'HUD_ILS_RAW')
    api.line(0,-full,0,full,width,'HUD_LOCALIZER_BAR')
    for _,fraction in ipairs({-1,-.5,.5,1}) do
        local v=fraction*full;local tick=1/(1000*api.layout_scale)
        api.line(v,-tick,v,tick,width,'HUD_ILS_RAW')
    end
    -- Raw glideslope uses a fixed, labelled scale. It is a beam deviation,
    -- not a flight-path command; pitch/roll/FPM motion must not move its centre.
    api.group('HUD_GLIDESLOPE_SCALE',.27,-.055,{'HUD_ILS_DISPLAY_ENABLE'},
        {{'parameter_in_range',0,.9,1.1}})
    api.static(0,full+.025,'GS',.019,'HUD_GLIDESLOPE_SCALE')
    api.label(0,-full-.025,'F22_ILS_GS_TEXT','%s',.017,'HUD_GLIDESLOPE_SCALE')
    for _,fraction in ipairs({-1,-.5,0,.5,1}) do
        local tick=(fraction==0 and 3 or 1)/(1000*api.layout_scale)
        api.line(-tick,fraction*full,tick,fraction*full,width,'HUD_GLIDESLOPE_SCALE')
    end
    api.group('HUD_GLIDESLOPE_DIAMOND',0,0,{'HUD_ILS_GS_VALID','HUD_ILS_GS'},
        {{'parameter_in_range',0,.9,1.1},{'move_up_down_using_parameter',1,full}},'HUD_GLIDESLOPE_SCALE')
    local diamond=2/(1000*api.layout_scale)
    api.line(-diamond,0,0,diamond,width,'HUD_GLIDESLOPE_DIAMOND')
    api.line(0,diamond,diamond,0,width,'HUD_GLIDESLOPE_DIAMOND')
    api.line(diamond,0,0,-diamond,width,'HUD_GLIDESLOPE_DIAMOND')
    api.line(0,-diamond,-diamond,0,width,'HUD_GLIDESLOPE_DIAMOND')
    -- Open circle commands lateral correction; top tick enables vertical guidance.
    api.group('HUD_APPROACH_DIRECTOR',0,0,{'HUD_ILS_FD_VALID','HUD_ILS_FD_X','HUD_ILS_FD_Y'},
        {{'parameter_in_range',0,.9,1.1},{'move_left_right_using_parameter',1,1/api.layout_scale},
         {'move_up_down_using_parameter',2,1/api.layout_scale}},'HUD_FPM')
    local radius=5/(1000*api.layout_scale)
    for i=0,23 do
        local a,b=i*math.pi/12,(i+1)*math.pi/12
        api.line(radius*math.cos(a),radius*math.sin(a),radius*math.cos(b),radius*math.sin(b),width,'HUD_APPROACH_DIRECTOR')
    end
    api.group('HUD_APPROACH_DIRECTOR_VERTICAL',0,0,{'HUD_ILS_FD_VERTICAL'},
        {{'parameter_in_range',0,.9,1.1}},'HUD_APPROACH_DIRECTOR')
    api.line(0,radius,0,radius*1.7,width,'HUD_APPROACH_DIRECTOR_VERTICAL')
    api.group('HUD_MARKER_BEACON',0,0,{'HUD_ILS_MARKER'},{{'parameter_in_range',0,.9,3.1}})
    api.label(0,-.585,'F22_ILS_MARKER_TEXT','%s',.019,'HUD_MARKER_BEACON')
end
