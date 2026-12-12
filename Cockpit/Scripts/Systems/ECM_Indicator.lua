-- GPL-3.0-or-later. Shared own electronic-attack (EA) indication; JAM means
-- the qualified game effect. State 5 is "host jammer state unreadable".
return function(api,x,y,parent,name,size)
    for _,spec in ipairs({{0,'EA OFF','white'},{1,'EA WAIT','yellow'},
        {2,'EA ON','white'},{3,'JAM','green'},{4,'EA FAIL','red'},{5,'EA N/A','yellow'}})do
        local at=name..'_'..spec[1]
        at=api.group(at,{'F22_ECM_DISPLAY_STATE'},{{'parameter_in_range',0,spec[1]-.1,spec[1]+.1}},parent) or at
        api.text(spec[2],x,y,nil,spec[3],at,size)
    end
end
