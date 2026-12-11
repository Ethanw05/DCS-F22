-- GPL-3.0-or-later. Published terrain runway geometry, separate from radio reception.
local N=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
local M={}
local function text(v)
    return type(v)=='string' and v:upper():gsub('[^A-Z0-9 /%-]',''):sub(1,22) or ''
end
local function runway(t,field,r,edge)
    local a,b='edge'..edge,'edge'..(3-edge)
    if not N.finite(r[a..'x']) or not N.finite(r[a..'y'])
        or not N.finite(r[b..'x']) or not N.finite(r[b..'y']) then return end
    local dn,de=r[b..'x']-r[a..'x'],r[b..'y']-r[a..'y']
    local length=math.sqrt(dn*dn+de*de)
    if length<100 or length>15000 then return end
    local ok,elev=pcall(t.GetHeight,r[a..'x'],r[a..'y'])
    return {name=text(r[a..'name']),n=r[a..'x'],e=r[a..'y'],end_n=r[b..'x'],end_e=r[b..'y'],
        course=N.atan2(de,dn)%(2*math.pi),length=length,elevation=ok and N.finite(elev) and elev or nil}
end
function M.new(t)
    local self={fields={},selected=0,runway=1,manual=false}
    if t and type(t.GetTerrainConfig)=='function' and type(t.getRunwayList)=='function' then
        local ok,all=pcall(t.GetTerrainConfig,'Airdromes')
        if ok and type(all)=='table' then
            for id,f in pairs(all) do
                if type(f)=='table' and f.abandoned~=true and f.roadnet then
                    local loaded,raw=pcall(t.getRunwayList,f.roadnet)
                    local field={id=id,name=text(f.display_name or (f.names and f.names.en)),runways={}}
                    if loaded and type(raw)=='table' then
                        for _,r in pairs(raw) do
                            if type(r)=='table' then for edge=1,2 do
                                local accepted=runway(t,field,r,edge)
                                if accepted then field.runways[#field.runways+1]=accepted end
                            end end
                        end
                    end
                    if #field.runways>0 then
                        table.sort(field.runways,function(a,b)return a.name<b.name end)
                        self.fields[#self.fields+1]=field
                    end
                end
            end
            table.sort(self.fields,function(a,b)return a.name<b.name end)
            if type(t.getBeacons)=='function' then
                local loaded,beacons=pcall(t.getBeacons)
                if loaded and type(beacons)=='table' then
                    for _,field in ipairs(self.fields)do for _,r in ipairs(field.runways)do
                        local nearest=math.huge
                        for _,b in pairs(beacons)do
                            if type(b)=='table' then
                                local p=b.position or {}
                                local n,e=p[1] or p.x,p[3] or p.z
                                local same=tostring(b.beaconId or ''):match('^airfield(%d+)_')==tostring(field.id)
                                    or text(b.display_name or b.name)==field.name
                                if same and N.finite(n) and N.finite(e) then
                                    local dn,de=n-r.n,e-r.e
                                    local distance=math.sqrt(dn*dn+de*de)
                                    if (b.type==4 or b.type==5) and N.finite(b.channel) and distance<nearest then
                                        nearest=distance;r.tacan={channel=b.channel,band=b.modeChannel=='Y' and 1 or 0,callsign=text(b.callsign)}
                                    elseif b.type==16640 and N.finite(b.frequency) and N.finite(b.direction) then
                                        local cross=math.abs(-dn*math.sin(r.course)+de*math.cos(r.course))
                                        local along=dn*math.cos(r.course)+de*math.sin(r.course)
                                        if cross<150 and along>r.length*.7 and along<r.length+4000
                                            and math.abs(N.wrap(math.rad(b.direction)+math.pi-r.course))<math.rad(10) then
                                            r.ils={frequency=b.frequency/1000,callsign=text(b.callsign),course=(b.direction+180)%360}
                                        end
                                    end
                                end
                            end
                        end
                    end end
                end
            end
        end
    end
    function self:nearest(own)
        if not own or not own.position_valid then return false end
        local choices={}
        for i,field in ipairs(self.fields) do
            local distance,score,side=math.huge,math.huge,1
            for j,r in ipairs(field.runways) do
                local dn,de=r.n-own.x,r.e-own.y
                local range=math.sqrt(dn*dn+de*de)
                local aligned=range+2000*(1-math.cos(r.course-(own.track or own.heading)))
                distance=math.min(distance,range)
                if aligned<score then score,side=aligned,j end
            end
            choices[#choices+1]={field=i,runway=side,distance=distance}
        end
        table.sort(choices,function(a,b)
            if a.distance==b.distance then return a.field<b.field end
            return a.distance<b.distance
        end)
        if not choices[1] then return false end
        self.choices,self.choice=choices,1
        self.selected,self.runway=choices[1].field,choices[1].runway
        return true
    end
    function self:step(field_delta,runway_delta,own)
        if not self.choices and not self:nearest(own) then return false end
        self.manual=true
        if field_delta~=0 then
            self.choice=(self.choice-1+field_delta)%#self.choices+1
            local choice=self.choices[self.choice]
            self.selected,self.runway=choice.field,choice.runway
        end
        local f=self.fields[self.selected]
        self.runway=(self.runway-1+runway_delta)%#f.runways+1
        return true
    end
    function self:publish(get,put,own)
        if self.selected==0 and not self.manual then self:nearest(own) end
        local f=self.fields[self.selected];local r=f and f.runways[self.runway]
        put('F22_APP_FIELD_TEXT',f and f.name or 'NO AIRFIELD DATA')
        put('F22_APP_PREVIEW_TEXT',f and r and string.format('PREVIEW %.18s RWY %s',f.name,r.name) or 'NO AIRFIELD DATA')
        put('F22_APP_RUNWAY_TEXT',r and 'RWY '..r.name or 'RWY --')
        put('F22_APP_RUNWAY_VALID',r and 1 or 0)
        put('F22_APP_RUNWAY_COURSE_TRUE',r and math.deg(r.course) or 0)
        put('F22_APP_RUNWAY_DETAILS',r and string.format('%03dT / %.0f FT',math.floor(math.deg(r.course)+.5)%360,r.length/.3048) or '')
        put('F22_APP_ILS_DATABASE',r and r.ils and string.format('ILS %.2f %s',r.ils.frequency/1000,r.ils.callsign) or 'NO RUNWAY ILS LISTED')
        put('F22_APP_TCN_DATABASE',r and r.tacan and string.format('TCN %03d%s %s',r.tacan.channel,r.tacan.band==1 and 'Y' or 'X',r.tacan.callsign) or 'NO FIELD TACAN LISTED')
        put('F22_APP_ILS_KHZ',r and r.ils and r.ils.frequency or 0)
        put('F22_APP_ILS_COURSE_TRUE',r and r.ils and r.ils.course or 0)
        put('F22_APP_TCN_TUNE',r and r.tacan and (r.tacan.channel+1000*r.tacan.band) or 0)
        put('F22_APP_ELEV_TEXT',r and r.elevation and string.format('THR ELEV %.0f FT',r.elevation/.3048) or 'ELEV --')
        put('F22_APP_RANGE_TEXT','THR --');put('F22_APP_XTK_TEXT','')
        put('F22_APP_RWY_DRAW',0)
        -- Browsing an alternate runway must not move the committed destination.
        local destination=self.fields[self.active_field]
        r=destination and destination.runways[self.active_runway]
        put('F22_DEST_FIELD_TEXT',destination and destination.name or 'NO DESTINATION')
        put('F22_DEST_RUNWAY_TEXT',r and 'RWY '..r.name or 'SELECT AIRFIELD')
        put('F22_DEST_DETAILS',r and string.format('%03dT / %.0f FT',math.floor(math.deg(r.course)+.5)%360,r.length/.3048) or '')
        put('F22_DEST_ELEV_TEXT',r and r.elevation and string.format('THR ELEV %.0f FT',r.elevation/.3048) or '')
        if not r or not own or not own.position_valid or get('MAIN_POWER')<.5 then return end
        local dn,de=r.n-own.x,r.e-own.y
        local range=math.sqrt(dn*dn+de*de)
        put('F22_APP_RANGE_TEXT',string.format('THR %.1fNM',range/1852))
        local cross=-dn*math.sin(r.course)+de*math.cos(r.course)
        put('F22_APP_XTK_TEXT',string.format('COURSE %s %.2fNM',cross>0 and 'R' or 'L',math.abs(cross)/1852))
        local scale=N.radius/(math.max(1,get('F22_NAV_SCALE_NM'))*1852)
        local sn,cs=math.sin(own.map_heading or own.heading),math.cos(own.map_heading or own.heading)
        local x1,y1=(de*cs-dn*sn)*scale,(dn*cs+de*sn)*scale
        dn,de=r.end_n-own.x,r.end_e-own.y
        local x2,y2=(de*cs-dn*sn)*scale,(dn*cs+de*sn)*scale
        local line=N.clip(x1,y1,x2,y2)
        if line then
            put('F22_APP_RWY_DRAW',1)
            for _,k in ipairs({'x1','y1','x2','y2'})do put('F22_APP_RWY_'..k:upper(),line[k]) end
        end
    end
    function self:current()
        local field=self.fields[self.selected]
        return field and field.runways[self.runway]
    end
    function self:activate()
        if not self:current() then return false end
        self.active_field,self.active_runway=self.selected,self.runway
        return true
    end
    return self
end
return M
