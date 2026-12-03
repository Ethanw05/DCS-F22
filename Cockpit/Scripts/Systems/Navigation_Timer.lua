-- GPL-3.0-or-later. Elapsed/countdown timer driven by simulation time, including pause/reset.
local M={}
local function valid(n)return type(n)=='number' and n==n and n>=0 and n<1e9 end
function M.new()
    local self={duration=0,elapsed=0,running=false}
    function self:update(now)
        if not valid(now) or self.last and now<self.last then
            self.running=false;self.last=nil;return
        end
        if self.running and self.last then self.elapsed=self.elapsed+now-self.last end
        self.last=now
    end
    function self:set(seconds,now)
        if not valid(seconds) or seconds>359999 or seconds%1~=0 then return false end
        self.duration,self.elapsed,self.running=seconds,0,false;self.last=now
        return true,seconds
    end
    function self:toggle(now)self:update(now);self.running=not self.running;return true end
    function self:reset(now)self.elapsed,self.running,self.last=0,false,now;return true end
    function self:publish(put,now)
        self:update(now)
        local t=self.duration>0 and self.duration-self.elapsed or self.elapsed
        local expired=t<0
        t=math.min(359999,math.floor(math.abs(t)))
        put('F22_NAV_TIMER_TEXT',string.format('%s %s%02d:%02d:%02d %s',self.duration>0 and 'CD' or 'ET',
            expired and '+' or '',math.floor(t/3600),math.floor(t/60)%60,t%60,self.running and 'RUN' or 'STOP'))
        put('F22_NAV_TIMER_RUNNING',self.running and 1 or 0)
        put('F22_NAV_TIMER_EXPIRED',self.duration>0 and self.elapsed>=self.duration and 1 or 0)
        put('F22_NAV_TIMER_DURATION',self.duration)
    end
    return self
end
return M
