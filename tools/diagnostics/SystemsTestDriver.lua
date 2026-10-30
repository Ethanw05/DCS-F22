-- Bounded test pilot. Normal controls and observed effects; no sensor synthesis.
local M={}
local function physical(s)
    local age=s.ap_clock-s.physical_stamp
    return s.physical_valid==1 and s.physical_owner==1 and s.physical_clock_kind==1
        and s.generation>0 and age>=0 and age<=.25
end
local function radio_fresh(now,s)
    return s.com_ready==1 and now-s.com_time>=-.01 and now-s.com_time<=.3
        and s.com_sequence>=2 and s.com_sequence%2==0
        and s.com_generation>0 and s.com_generation==s.com_request_generation
end
local function nav(s)
    local distance=math.sqrt((s.target_n-s.own_n)^2+(s.target_e-s.own_e)^2)/1852
    local error=math.sqrt((s.own_n-s.export_n)^2+(s.own_e-s.export_e)^2)
    return physical(s) and s.nav_valid==1 and s.own_valid==1 and error<100
        and math.abs(distance-s.range_nm)<.1 and s.route_count>=2 and s.waypoint>=1
end
function M.new(command,emit)
    return setmetatable({command=command,emit=emit,stage="warmup",checks={},failed=0,
        last=nil,started=nil,elapsed=0,peak_alt_error=0}, {__index=M})
end
function M:press(device,id)
    self.command(device,id,1); self.command(device,id,0)
end
function M:enter(stage,now,seconds)
    self.stage,self.deadline=stage,now+seconds
    self.elapsed=0
    self.emit("STAGE",stage)
end
function M:check(name,passed)
    self.checks[name]=passed and "PASS" or "FAIL"
    if not passed then self.failed=self.failed+1 end
    self.emit("CHECK",name.."="..self.checks[name])
end
function M:stop_inputs()
    self:press(25,10953) -- AP off.
    self.command(20,11114,0); self.command(20,11115,0)
    if self.radios then
        for i=1,3 do
            if self.radios[i]>=118e6 and self.radios[i]<=399975000 then
                self.command(35,11460,i); self.command(35,11461,self.radios[i]/1000)
            end
        end
        self.command(35,11460,self.selected)
    end
end
function M:summary()
    local rows={}
    for _,name in ipairs({"navigation","waypoint_next","waypoint_restore","radio1","radio2","radio3",
        "flare","chaff","fcs_indication","altitude_hold","ap_disconnect","radio_restore"}) do
        rows[#rows+1]=string.format('"%s":"%s"',name,self.checks[name] or "NOT_RUN")
    end
    return '"checks":{'..table.concat(rows,",")..'},"peak_alt_error_m":'..string.format("%.3f",self.peak_alt_error)
end
function M:setup(now)
    self:press(16,10721) -- NAV; no weapon release in this scenario.
    self:press(8,11819)
    self:press(25,10953)
    self:enter("navigation",now,5)
end
function M:navigation(now,s)
    if now<self.deadline then return end
    self:check("navigation",nav(s))
    self.initial_wp,self.initial_n,self.initial_e=s.waypoint,s.target_n,s.target_e
    if s.nav_auto==1 then self:press(8,10832) end
    self:press(8,10830)
    self:enter("waypoint_next",now,2)
end
function M:waypoint_next(now,s)
    if now<self.deadline then return end
    self:check("waypoint_next",nav(s) and s.waypoint~=self.initial_wp)
    self:press(8,10831)
    self:enter("waypoint_restore",now,2)
end
function M:tune(index,frequency)
    self.command(35,11460,index); self.command(35,11461,frequency/1000)
end
function M:waypoint_restore(now,s)
    if now<self.deadline then return end
    self:check("waypoint_restore",nav(s) and s.waypoint==self.initial_wp
        and s.target_n==self.initial_n and s.target_e==self.initial_e)
    self.radios={s.com1_hz,s.com2_hz,s.com3_hz}
    self.expected={s.com1_hz,s.com2_hz,s.com3_hz}
    self.selected=s.com_selected>=1 and s.com_selected<=3 and s.com_selected or 1
    self.radio_index=1; self.expected[1]=306000000
    self:tune(1,self.expected[1]); self:enter("radio",now,3)
end
function M:radio(now,s)
    if now<self.deadline then return end
    local matched=radio_fresh(now,s)
    for i=1,3 do
        matched=matched and s["com"..i.."_valid"]==1 and s["com"..i.."_hz"]==self.expected[i]
    end
    self:check("radio"..self.radio_index,matched)
    if self.radio_index<3 then
        self.radio_index=self.radio_index+1
        self.expected[self.radio_index]=self.radio_index==2 and 128000000 or 252000000
        self:tune(self.radio_index,self.expected[self.radio_index]); self:enter("radio",now,3)
    else
        self.flare_before,self.chaff_before=s.export_flare,s.export_chaff
        self.cm_initial=s.cm_valid==1 and s.flare==s.export_flare and s.chaff==s.export_chaff
        self:press(20,11114); self:enter("flare",now,2)
    end
end
function M:flare(now,s)
    if now<self.deadline then return end
    self:check("flare",self.cm_initial and self.flare_before>0 and s.cm_valid==1
        and s.export_flare==self.flare_before-1 and s.flare==s.export_flare
        and s.export_chaff==self.chaff_before and s.chaff==s.export_chaff)
    self:press(20,11115); self:enter("chaff",now,2)
end
function M:chaff(now,s)
    if now<self.deadline then return end
    self:check("chaff",self.cm_initial and self.chaff_before>0 and s.cm_valid==1
        and s.export_chaff==self.chaff_before-1 and s.chaff==s.export_chaff)
    self:check("fcs_indication",physical(s) and s.fcs_valid==1 and s.fcs_display_valid==1
        and s.fcs_mode==s.fcs_display_mode and s.fcs_mode>=0 and s.fcs_mode<=3)
    self.hold_good=true
    self:press(25,10950); self:enter("altitude_hold",now,25)
end
function M:altitude_hold(now,s,dt)
    if now<self.deadline-20 then return end -- Five seconds to capture.
    local error=math.abs(s.export_alt-s.ap_alt_ft/3.280839895)
    self.peak_alt_error=math.max(error,self.peak_alt_error)
    self.hold_good=self.hold_good and physical(s) and s.ap_active==1 and s.ap_mode==2 and error<=60
    self.elapsed=self.elapsed+dt
    if now>=self.deadline then
        self:check("altitude_hold",self.hold_good and self.elapsed>=19.8)
        self:press(25,10953); self:enter("ap_disconnect",now,2)
    end
end
function M:ap_disconnect(now,s)
    if now<self.deadline then return end
    self:check("ap_disconnect",physical(s) and s.ap_active==0)
    self:stop_inputs()
    self:enter("radio_restore",now,2)
end
function M:radio_restore(now,s)
    if now<self.deadline then return end
    local matched=radio_fresh(now,s)
    for i=1,3 do
        matched=matched and s["com"..i.."_valid"]==1 and s["com"..i.."_hz"]==self.radios[i]
    end
    self:check("radio_restore",matched and s.com_selected==self.selected)
    self.result=self.failed==0 and "PASS" or "FAIL"
    self.reason=self.failed==0 and "systems_checks_passed" or "systems_checks_failed"
    self.stage="done"
end
function M:tick(now,s)
    if self.stage=="done" then return end
    if self.last and (now<self.last or now-self.last>1) then
        self:stop_inputs(); self.stage,self.result,self.reason="done","ERROR","clock_or_sampling_gap"
        return
    end
    local dt=self.last and now-self.last or 0
    self.last=now; self.started=self.started or now
    if self.stage=="warmup" then
        if now-self.started>=5 then self:setup(now) end
        return
    end
    if not physical(s) then
        self:stop_inputs(); self.stage,self.result,self.reason="done","ERROR","physical_source_unavailable"
        return
    end
    if self.generation and self.generation~=s.generation then
        self:stop_inputs(); self.stage,self.result,self.reason="done","ERROR","physical_generation_changed"
        return
    end
    if s.generation>0 then self.generation=self.generation or s.generation end
    self[self.stage](self,now,s,dt)
end
return M
