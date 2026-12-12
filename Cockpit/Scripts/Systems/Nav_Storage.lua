-- GPL-3.0-or-later. Versioned navigation data, parsed as data and never executed.
local N=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
local P=dofile(LockOn_Options.script_path..'Systems/Flight_Plans.lua')
local M={maximum=262144}
local function fields(line)
    local result={};for value in (line..'|'):gmatch('(.-)|')do result[#result+1]=value end;return result
end
local function number(value,low,high,integer)
    local n=tonumber(value)
    if N.finite(n) and n>=low and n<=high and (not integer or n%1==0) then return n end
end
function M.encode(plans,theatre)
    local rows={'F22-NAV-1|'..theatre}
    for bank=1,3 do
        local p=plans.banks[bank]
        rows[#rows+1]=table.concat({'PLAN',bank,p.selected,p.range_index,p.automatic and 1 or 0},'|')
        local spec=p.approach_spec or {}
        rows[#rows+1]=table.concat({'APP',spec.iaf or 0,spec.faf or 0,spec.map or 0},'|')
        local function point(w,kind)
            if not w then return end
            rows[#rows+1]=table.concat({kind,w.id,string.format('%.6f',w.x),string.format('%.6f',w.y),
                w.elevation or '',w.alt or '',w.reference or 'MSL',w.fly_over and 1 or 0,
                (w.name or ''):gsub('[|\r\n]',' '):sub(1,16)},'|')
        end
        point(p.origin,'ORIGIN')
        for _,w in ipairs(p.route)do point(w,'FIX')end
    end
    rows[#rows+1]='END'
    return table.concat(rows,'\n')..'\n'
end
function M.decode(data,theatre)
    if type(data)~='string' or #data>M.maximum then return nil,'FILE SIZE' end
    local plans=P.new();local bank=0;local ids={};local ended=false;local first=true
    for line in data:gmatch('[^\r\n]+')do
        local f=fields(line)
        if first then
            first=false;if line~='F22-NAV-1|'..theatre then return nil,'FORMAT / THEATER' end
        elseif ended then return nil,'TRAILING DATA'
        elseif f[1]=='PLAN' then
            bank=bank+1
            if bank>3 or tonumber(f[2])~=bank or #f~=5 then return nil,'PLAN ORDER' end
            local p=plans.banks[bank]
            p.selected=number(f[3],1,255,true);p.range_index=number(f[4],1,#N.ranges,true)
            local auto=number(f[5],0,1,true)
            if not p.selected or not p.range_index or auto==nil then return nil,'PLAN VALUES' end
            p.automatic=auto==1;ids={}
        elseif f[1]=='APP' then
            local p=plans.banks[bank]
            if not p or p.approach_spec or #f~=4 then return nil,'APP DATA' end
            local a,b,c=number(f[2],0,256,true),number(f[3],0,256,true),number(f[4],0,256,true)
            if not a or not b or not c then return nil,'APP FIXES' end
            p.approach_spec={iaf=a,faf=b,map=c}
        elseif f[1]=='ORIGIN' or f[1]=='FIX' then
            local p=plans.banks[bank]
            if not p or #f~=9 or #p.route>=255 then return nil,'FIX CAPACITY' end
            local origin=f[1]=='ORIGIN'
            local id=number(f[2],origin and 1 or 2,origin and 1 or 256,true)
            local x,y=number(f[3],-1e7,1e7),number(f[4],-1e7,1e7)
            local elev=f[5]~='' and number(f[5],-500,20000) or nil
            local alt=f[6]~='' and number(f[6],-1000,32000) or nil
            local over=number(f[8],0,1,true)
            if not id or ids[id] or not x or not y or f[5]~='' and not elev or f[6]~='' and not alt
                or (f[7]~='MSL' and f[7]~='AGL') or over==nil or #f[9]>16 then return nil,'FIX VALUES' end
            ids[id]=true
            local w={id=id,x=x,y=y,elevation=elev,alt=alt,reference=f[7],fly_over=over==1,name=f[9],elevation_source='SAVED'}
            w.msl=alt and (f[7]=='AGL' and elev and alt+elev or f[7]=='MSL' and alt) or nil
            if origin then p.origin=w else p.route[#p.route+1]=w end
        elseif line=='END' then ended=true
        else return nil,'UNKNOWN RECORD' end
    end
    if first or bank~=3 or not ended then return nil,'INCOMPLETE FILE' end
    for _,p in ipairs(plans.banks)do
        if p.selected>math.max(1,#p.route) then return nil,'SELECTED FIX' end
    end
    return plans
end
function M.new(terrain)
    local self={status='NO SAVED PLAN',theatre=''}
    if terrain and type(terrain.GetTerrainConfig)=='function' then
        local ok,id=pcall(terrain.GetTerrainConfig,'id')
        if ok and type(id)=='string' then self.theatre=id:gsub('[^A-Za-z0-9_-]','') end
    end
    if self.theatre~='' and io and os then
        local ok,lfs=pcall(require,'lfs')
        if ok and type(lfs.writedir)=='function' then
            local dir=lfs.writedir()..'Config/F22'
            pcall(lfs.mkdir,dir);self.path=dir..'/Navigation-'..self.theatre..'.dat'
        end
    end
    function self:save(plans)
        if not self.path then self.status='STORAGE UNAVAILABLE';return false end
        local data=M.encode(plans,self.theatre)
        if not M.decode(data,self.theatre) then self.status='PLAN DATA INVALID';return false end
        local temp=self.path..'.tmp'
        local f=io.open(temp,'wb');if not f then self.status='SAVE FAILED';return false end
        local written=f:write(data);local closed=f:close()
        if not written or not closed then self.status='SAVE FAILED';return false end
        local old=io.open(self.path,'rb')
        if old then
            old:close();os.remove(self.path..'.bak')
            if not os.rename(self.path,self.path..'.bak') then self.status='SAVE FAILED';return false end
        end
        if not os.rename(temp,self.path) then
            if old then os.rename(self.path..'.bak',self.path) end
            self.status='SAVE FAILED';return false
        end
        self.status='PLANS SAVED';return true
    end
    function self:load()
        if not self.path then self.status='STORAGE UNAVAILABLE';return end
        local f=io.open(self.path,'rb');if not f then self.status='NO SAVED PLAN';return end
        local data=f:read(M.maximum+1);f:close()
        local plans,reason=M.decode(data,self.theatre)
        self.status=plans and 'SAVED PLANS LOADED' or reason
        return plans
    end
    return self
end
return M
