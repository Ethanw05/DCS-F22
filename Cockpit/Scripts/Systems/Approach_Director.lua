-- GPL-3.0-or-later. Pilot-flown ILS director, independent of autopilot commands.
-- Gains/capture windows are mod design values, not F-22 flight-control data.
local M = {}
local function finite(v) return type(v)=='number' and v==v and math.abs(v)<1e8 end
local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
local function wrap(v) return (v+math.pi)%(2*math.pi)-math.pi end
function M.new()
    local self={}
    function self:reset()
        self.gs_captured=false
        self.frequency,self.course,self.generation,self.time=nil,nil,nil,nil
    end
    function self:update(s)
        local r={lateral=false,vertical=false,x=0,y=0,status='FD OFF'}
        if not s.enabled then self:reset();return r end
        r.status='FD DATA'
        if not s.powered or not s.attitude_valid or not finite(s.now) or not finite(s.generation)
            or not finite(s.course) or not finite(s.track) or not finite(s.roll)
            or not finite(s.gs) or s.gs<30 or not finite(s.vu) then
            self:reset();return r
        end
        if self.frequency~=s.frequency or self.course~=s.course or self.generation~=s.generation
            or not self.time or s.now<self.time or s.now-self.time>.3 then self.gs_captured=false end
        self.frequency,self.course,self.generation,self.time=s.frequency,s.course,s.generation,s.now
        if not finite(s.loc) then self.gs_captured=false;r.status='FD NO LOC';return r end
        local course_error=wrap(s.course-s.track)
        if math.abs(course_error)>math.rad(60) then
            self.gs_captured=false;r.status='FD INTERCEPT';return r
        end
        -- Intercept the selected inbound course, reducing intercept angle as LOC centers.
        local target_track=s.course+clamp(s.loc*math.rad(20),-math.rad(30),math.rad(30))
        local target_bank=clamp(wrap(target_track-s.track)*1.4,-math.rad(25),math.rad(25))
        r.lateral=true
        r.x=clamp((target_bank-s.roll)*.12,-math.rad(4),math.rad(4))
        r.status='LOC / GS ARM'
        if not finite(s.glide) then self.gs_captured=false;r.status='LOC ONLY';return r end
        if math.abs(s.loc)>.7 or math.abs(course_error)>math.rad(30) then self.gs_captured=false end
        -- Positive glide deviation means below beam. Acquire from below or on beam;
        -- being above it must not command an unannounced diving capture.
        if not self.gs_captured and math.abs(s.loc)<.35 and math.abs(course_error)<math.rad(20)
            and s.glide>=-.05 and s.glide<=.3 then self.gs_captured=true end
        if not self.gs_captured then
            if s.glide<-.05 then r.status='LOC / ABOVE GS' end
            return r
        end
        local slope=finite(s.slope) and clamp(s.slope,2,6) or 3
        local desired=-math.rad(slope)+clamp(s.glide*math.rad(2),-math.rad(2),math.rad(2))
        r.vertical=true
        r.y=clamp(desired-math.atan2(s.vu,s.gs),-math.rad(3),math.rad(3))
        r.status='LOC + GS'
        return r
    end
    self:reset()
    return self
end
return M
