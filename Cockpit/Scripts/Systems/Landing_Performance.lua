-- GPL-3.0-or-later. Planning estimate for this mod's EFM; not real F-22 TOLD tables.
local E=dofile(LockOn_Options.script_path..'Systems/Physical_Snapshot.lua')
local M={}
local KT_PER_MPS=3600/1852
function M.calculate(s)
    for _,k in ipairs({'mass','elevation','temperature','wind','direction','course','length','condition','brakes','slope'})do
        if not E.finite(s[k]) then return nil,'DATA UNAVAILABLE' end
    end
    if s.mass<10000 or s.mass>40000 or s.elevation< -500 or s.elevation>5000
        or s.temperature< -50 or s.temperature>60 or s.wind<0 or s.wind>100
        or s.condition%1~=0 or s.condition<0 or s.condition>2 or s.length<100
        or s.brakes<=.1 or s.brakes>1 or s.slope<2 or s.slope>6 then return nil,'OUTSIDE MODEL' end
    local temperature=s.temperature+273.15
    local pressure=101325*(1-.0065*s.elevation/288.15)^5.25588
    local density=pressure/(287.05287*temperature)
    local sound=math.sqrt(1.4*287.05287*temperature)
    -- Low-Mach lift schedule from RAPTOR.h, 12-degree approach AoA, full flap.
    -- This is a planning estimate for this mod's flight model.
    -- Hand copy of EFM/source/RAPTOR.h (commit f91965c): Cya[0..2] .015/.055/.07
    -- at Mach 0/.2/.4 (:52), Cy0 .008 (:42), cy_flap .048 (:49), S 78.06 m2 (:94).
    -- Update these together with any retune of those RAPTOR.h tables.
    local speed=90
    for _=1,15 do
        local mach=speed/sound
        if mach>.4 then return nil,'APPROACH SPEED LIMIT' end
        local cya=mach<=.2 and .015+mach/.2*(.055-.015) or .055+(mach-.2)/.2*(.07-.055)
        local cl=cya*12+.008+.048
        speed=math.sqrt(2*s.mass*9.80665/(density*78.06*cl))
    end
    local angle=math.rad(s.direction-s.course)
    local head=s.wind*math.cos(angle)
    local cross=s.wind*math.sin(angle)
    local ground=math.max(0,speed-head*.514444)
    -- Two 24000-Nm main brakes / 0.605-m wheel radius, bounded by surface grip.
    local mu=({.34,.20,.08})[s.condition+1]
    local decel=math.min(48000/.605/s.mass,mu*9.80665)*s.brakes
    -- 50-ft screen, three seconds for flare/settling, then constant mean braking.
    -- No credit for aerodynamic braking or reverse thrust; 30% planning margin.
    local distance=(15.24/math.tan(math.rad(s.slope))+3*ground+ground*ground/(2*decel))*1.3
    return {eas=speed*math.sqrt(density/1.225)*KT_PER_MPS,ground=ground*KT_PER_MPS,
        distance=distance,margin=s.length-distance,head=head,cross=cross}
end
function M.new(get,put)
    local self={temperature=15,wind=0,direction=0,condition=0}
    local frame=E.new(get,{'EFM_MASS_VALID','EFM_MASS_KG','EFM_BRAKE_AUTHORITY'})
    function self:configure(key,value)
        local bounds={temperature={-50,60},wind={0,100},direction={0,359},condition={0,2}}
        local b=bounds[key]
        if not b or not E.finite(value) or value<b[1] or value>b[2] then return false end
        self[key]=value;return true,value
    end
    function self:publish(runway)
        frame:update()
        local s=frame.values
        local result,reason
        if frame.valid and s.EFM_MASS_VALID==1 and runway and runway.elevation then
            result,reason=M.calculate({mass=s.EFM_MASS_KG,elevation=runway.elevation,temperature=self.temperature,
                wind=self.wind,direction=self.direction,course=math.deg(runway.course),length=runway.length,
                condition=self.condition,brakes=s.EFM_BRAKE_AUTHORITY,
                slope=get('F22_APPROACH_SLOPE_DEG')})
        end
        put('F22_LDG_PERF_VALID',result and 1 or 0)
        put('F22_LDG_PERF_TEXT',result and string.format('EST %.0f FT',result.distance/.3048) or reason or 'LDG DATA UNAVAIL')
        put('F22_LDG_MARGIN_TEXT',result and string.format('%s %.0f FT',
            result.margin>=0 and 'SPARE' or 'SHORT',math.abs(result.margin)/.3048) or 'MARGIN --')
        put('F22_LDG_SPEED_TEXT',result and string.format('REF %.0f KEAS',result.eas) or 'APP SPEED --')
        for _,key in ipairs({'temperature','wind','direction','condition'})do put('F22_LDG_'..key:upper(),self[key]) end
    end
    return self
end
return M
