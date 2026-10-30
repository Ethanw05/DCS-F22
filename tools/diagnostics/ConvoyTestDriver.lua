-- GPL-3.0-or-later. Test pilot only: commands and observations, no sensor writes.
local M = {}
local function clamp(v) return math.max(-1, math.min(1, v)) end
function M.new(command, emit)
    return setmetatable({ command=command, emit=emit, stage="warmup", started=nil,
        last=nil, deadline=0, detection=0, updates=0, streak=0, max_count=0 }, {__index=M})
end
function M:press(device, command)
    self.command(device, command, 1)
    self.command(device, command, 0)
end
function M:stop_inputs()
    self.command(16,10718,0)
    self.command(14,10620,0)
    self.command(14,10621,0)
    self.command(4,10806,0)
end
function M:finish(result, reason)
    self.stage="done"
    self:stop_inputs()
    self.result, self.reason = result, reason
    self.emit("RESULT",result.." "..reason)
end
function M:enter(stage, now, duration)
    self.stage, self.deadline = stage, now+duration
    self.emit("STAGE", stage)
end
function M:setup(now)
    self:press(16,10736) -- A/G AUTO through the normal HOTAS router.
    self:press(5,11221) -- Primary menu, then its TSD bezel: selects radar AND focus.
    self:press(5,11201) -- DMS-down in A/G would acquire, so use the normal page bezel.
    self:press(14,10626) -- Operate.
    self:press(14,10602) -- GMT in the ground master mode.
    self:press(25,10950) -- Existing barometric altitude hold, not a flight override.
    self.command(4,10806,0)
    self:enter("search",now,50)
end
function M:search(now, s, dt)
    self.max_count=math.max(self.max_count,s.fresh_count)
    self.detection=s.fresh_count>=5 and self.detection+dt or 0
    if self.detection>=2 and s.candidate==1 then self:enter("slew",now,25) end
end
function M:slew(now, s)
    if s.candidate~=1 then return end
    local dx,dy=s.target_x-s.cursor_x,s.target_y-s.cursor_y
    if math.abs(dx)<.012 and math.abs(dy)<.012 then
        self.command(14,10620,0); self.command(14,10621,0)
        self:press(14,10606)
        self:enter("acquire",now,5)
    else
        self.command(14,10620,clamp(dx*5))
        self.command(14,10621,clamp(dy*5))
    end
end
local function fresh(now,s)
    return s.track_valid==1 and s.association==1 and s.live==1 and s.target_valid==1
        and s.track_id>0 and s.request>0 and s.epoch>0
        and now-s.track_time>=-.01 and now-s.track_time<=.75
end
function M:acquire(now,s)
    if not fresh(now,s) then return end
    self.track_id,self.request,self.epoch=s.track_id,s.request,s.epoch
    self.observed=s.track_time
    self.streak,self.updates=0,0
    self:enter("track",now,25)
end
function M:track(now,s,dt)
    if s.track_id~=self.track_id or s.request~=self.request or s.epoch~=self.epoch then
        self:finish("FAIL","track_identity_changed"); return
    end
    if not fresh(now,s) then self:finish("FAIL","track_stale_or_lost"); return end
    if s.track_time<self.observed then self:finish("FAIL","observation_clock_reversed"); return end
    if s.track_time>self.observed then self.updates=self.updates+1 end
    self.observed=s.track_time
    self.streak=self.streak+dt
    if self.streak>=20 and self.updates>=30 then
        self.before=s.stores
        if self.before<1 then self:finish("FAIL","no_store"); return end
        self.command(16,10718,1)
        self:enter("safe",now,2)
    end
end
function M:safe(now,s)
    if s.stores~=self.before or s.shots>0 then self:finish("FAIL","released_while_safe"); return end
    if now>=self.deadline-1 then
        self.command(16,10718,0)
        self.command(4,10806,1)
        self:enter("arm",now,2)
    end
end
function M:release(_,s)
    if s.stores<self.before and s.shots>0 then
        self:finish("PASS","tracked_20s_and_SDB_spawned_with_inventory_decrement")
    end
end
function M:tick(now,s)
    if self.stage=="done" then return end
    if self.last and (now<self.last or now-self.last>1) then
        self:finish("ERROR","clock_or_sampling_gap"); return
    end
    local dt=self.last and now-self.last or 0
    self.last=now
    self.started=self.started or now
    if self.stage=="warmup" then
        if now-self.started>=5 then self:setup(now) end
        return
    end
    if now>self.deadline then self:finish("FAIL",self.stage.."_timeout"); return end
    if self.stage=="arm" then
        if s.armed==1 then
            self.command(16,10718,1)
            self:enter("release",now,25)
        end
        return
    end
    self[self.stage](self,now,s,dt)
end
return M
