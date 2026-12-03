-- GPL-3.0-or-later. Pilot-selected holding and received TACAN arc guidance.
local N=dofile(LockOn_Options.script_path..'Systems/Nav_Computer.lua')
local M={}
local function clamp(v,a,b)return math.max(a,math.min(b,v))end
local function finite(v)return N.finite(v)end
function M.new()
    local self={kind=0,course=0,seconds=60,right=true,radius=10,radial=0,phase='',exit=false}
    function self:configure(key,value)
        if self.kind~=0 or not finite(value) then return false end
        local bounds={course={0,359},seconds={30,240},radius={1,50},radial={0,359}}
        if key=='right' then self.right=not self.right;return true end
        local b=bounds[key]
        if not b or value<b[1] or value>b[2] then return false end
        self[key]=value;return true,value
    end
    function self:hold(point)
        if not point or not finite(point.x) or not finite(point.y) then return false end
        self.fix={x=point.x,y=point.y,id=point.id}
        self.kind,self.phase,self.exit,self.last=1,'ENTRY',false,nil
        return true
    end
    function self:arc()self.kind,self.phase,self.exit,self.last_radial=2,'ARC',false,nil;return true end
    function self:cancel()self.kind,self.phase,self.exit=0,'',false;return true end
    function self:exit_hold()if self.kind~=1 then return false end;self.exit=true;return true end
    function self:update(own,source,bearing,dme)
        local out={valid=false,text='MANEUVER OFF'}
        if self.kind==0 then return out end
        if not own or not finite(own.stamp) or not finite(own.gs) or own.gs<30 or not finite(own.track) then
            out.text='MANEUVER DATA LOST';return out
        end
        if self.last and own.stamp<self.last then self:cancel();out.text='MANEUVER RESET';return out end
        self.last=own.stamp
        local dir=self.right and 1 or -1
        if self.kind==2 then
            if source~=1 or not finite(bearing) or not finite(dme) then out.text='ARC NEEDS TCN BRG/DME';return out end
            local radial=(bearing+math.pi)%(2*math.pi)
            local err=N.wrap(math.rad(self.radial)-radial)*dir
            if self.last_radial and self.last_radial>0 and err<=0 and self.last_radial-err<math.rad(45) then
                self:cancel();out.text='ARC COMPLETE';return out
            end
            self.last_radial=err
            local correction=clamp(math.atan((dme-self.radius*1852)/math.max(1852,own.gs*20)),-math.pi/4,math.pi/4)
            out.track=(radial+dir*(math.pi/2+correction))%(2*math.pi)
            out.valid=true;out.text=string.format('ARC %s %.1f / %.1fNM',self.right and 'R' or 'L',dme/1852,self.radius)
            return out
        end
        if source~=0 or not own.position_valid then out.text='HOLD NEEDS WPT / POSITION';return out end
        local c=math.rad(self.course)
        local dn,de=own.x-self.fix.x,own.y-self.fix.y
        local along=dn*math.cos(c)+de*math.sin(c)
        local cross=(-dn*math.sin(c)+de*math.cos(c))*dir
        local distance=math.sqrt(dn*dn+de*de)
        local function transition(phase)
            self.phase,self.phase_time=phase,own.stamp
        end
        local bank=math.min(math.rad(25),math.atan(own.gs*math.rad(3)/9.80665))
        local radius=self.turn_radius or own.gs*own.gs/(9.80665*math.tan(bank))
        local inbound_error=math.abs(N.wrap(own.track-c))
        if self.phase=='ENTRY' then
            -- Pilot flies the applicable parallel/teardrop/direct entry. Capture only
            -- established inbound, so ARM never commands an immediate reversal.
            out.text='HOLD ARM - ENTER INBOUND'
            if distance<.3*1852 and inbound_error<math.rad(30) and math.abs(cross)<.2*1852 then
                self.turn_radius=radius;transition('TURN OUT')
            end
            return out
        elseif self.phase=='TURN OUT' or self.phase=='TURN IN' then
            local turn_out=self.phase=='TURN OUT'
            local center_along=turn_out and 0 or self.outbound_end
            local an,ce=along-center_along,cross-radius
            local angle=N.atan2(ce,an)
            local r=math.sqrt(an*an+ce*ce)
            local local_track=angle+math.pi/2+clamp(math.atan((r-radius)/math.max(300,radius*.7)),-.6,.6)
            out.track=(c+dir*local_track)%(2*math.pi)
            if turn_out and cross>radius and math.abs(N.wrap(own.track-c-math.pi))<math.rad(20) then
                transition('OUTBOUND')
            elseif not turn_out and cross<radius and inbound_error<math.rad(20) then transition('INBOUND') end
        elseif self.phase=='OUTBOUND' then
            out.track=(c+math.pi+dir*clamp(math.atan((cross-2*radius)/math.max(500,own.gs*15)),-.5,.5))%(2*math.pi)
            if own.stamp-self.phase_time>=self.seconds then self.outbound_end=along;transition('TURN IN') end
        elseif self.phase=='INBOUND' then
            out.track=(c-dir*clamp(math.atan(cross/math.max(500,own.gs*15)),-.5,.5))%(2*math.pi)
            if along>=0 and math.abs(cross)<.3*1852 then
                if self.exit then self:cancel();out.text='HOLD EXIT';return out end
                self.turn_radius=own.gs*own.gs/(9.80665*math.tan(bank));transition('TURN OUT')
            end
        end
        out.valid=finite(out.track)
        out.text=string.format('HOLD %s %02d SEC%s',self.phase,math.floor(own.stamp-(self.phase_time or own.stamp)),self.exit and ' EXIT ARM' or '')
        return out
    end
    function self:publish(put,out)
        put('F22_MANEUVER_VALID',out.valid and 1 or 0)
        put('F22_MANEUVER_TRACK',out.track or 0)
        put('F22_MANEUVER_TEXT',out.text)
        put('F22_MANEUVER_KIND',self.kind)
        put('F22_MANEUVER_COURSE',self.course)
        put('F22_MANEUVER_SECONDS',self.seconds)
        put('F22_MANEUVER_RIGHT',self.right and 1 or 0)
        put('F22_MANEUVER_RADIUS',self.radius)
        put('F22_MANEUVER_RADIAL',self.radial)
    end
    return self
end
return M
