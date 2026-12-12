-- GPL-3.0-or-later. Hornet-inspired estimated engagement progress, not telemetry.
local plot = dofile(LockOn_Options.script_path .. 'Systems/Tactical_Plot.lua')
local events = dofile(LockOn_Options.script_path .. 'Systems/Launch_Events.lua')
-- DEF scope radius is the native-owned RWR presentation table (Tactical::RwrPresentation).
local presentation = dofile(LockOn_Options.script_path .. 'Systems/RWR_Proximity.lua').presentation
local M = {}
local function usable(m, now)
    return m and m.flyout_source_valid == true and not m.visual
        and plot.finite(m.target) and m.target > 0 and (m.mode == 2 or m.mode == 3)
        and plot.finite(m.launch_tof) and m.launch_tof > 0 and m.launch_tof <= 1000
        and plot.finite(m.estimate_time) and plot.finite(m.born)
        and now >= m.born and m.estimate_time <= m.born+.1 and m.born-m.estimate_time <= 2
        and now-m.estimate_time <= m.launch_tof
end
function M.predict(m, track, pose, now, nm, radius, cy)
    if not usable(m, now) or not track or not plot.finite(track.age) or track.age > 20
        or not plot.finite(nm) or nm < .03125 or nm > 320 then return end
    local n, e = track.position[1], track.position[3]
    if not plot.finite(n) or not plot.finite(e) or not plot.finite(pose.north)
        or not plot.finite(pose.east) or not plot.finite(pose.heading) then return end
    local elapsed = math.max(0, now-m.estimate_time)
    local progress = math.min(1, elapsed/m.launch_tof)
    -- The target-bearing flyout cue encodes time progress, not geographic position.
    local tx, ty = plot.project(n, e, pose.north, pose.east, pose.heading, nm, radius, cy)
    local x, y = tx*progress, cy+(ty-cy)*progress
    local rotation = pose.heading-math.atan2(e-pose.east, n-pose.north)
    local act = m.launch_act
    local activation_known = plot.finite(act) and act >= 0 and act <= m.launch_tof
    local phase = activation_known and (elapsed >= act and 2 or 1) or 3
    local seconds = phase == 1 and act-elapsed or math.max(0,m.launch_tof-elapsed)
    -- Last two values: offset from the missile cue to its target (track line).
    return x, y, rotation, phase, seconds, track.age > 6, tx-x, ty-y
end
function M.new(get, put)
    local instance = {get=get, put=put, rows={}, last=-1}
    for i = 1, 8 do instance.rows[i] = string.format('F22_FLY_%02d_',i) end
    function instance:reset()
        for i = 1, 8 do
            self.put(self.rows[i]..'RADAR_VALID',0)
            self.put(self.rows[i]..'DEF_VALID',0)
        end
    end
    function instance:frame(now, sequence)
        return sequence and events.header(self.get, now, sequence) ~= nil
    end
    function instance:publish(p, m, track, pose, now, view, radius, cy, nm)
        local x,y,rot,phase,seconds,lost,dx,dy = M.predict(m,track,pose,now,nm,radius,cy)
        if x and view == "RADAR" then
            x, y = x+self.get("F22_RADAR_PAN_X"), y+self.get("F22_RADAR_PAN_Y")
            if self.get("F22_RADAR_ZOOM") > 1 then radius, cy = 4, 0 end
        end
        local valid = x and plot.inside(x,y,radius,cy,.06)
        self.put(p..view..'_VALID',valid and 1 or 0)
        if not valid then return end
        self.put(p..view..'_X',x); self.put(p..view..'_Y',y)
        self.put(p..view..'_DX',dx); self.put(p..view..'_DY',dy)
        self.put(p..'ROT',rot); self.put(p..'PHASE',phase)
        self.put(p..'SECONDS',seconds); self.put(p..'LOST',lost and 1 or 0)
        self.put(p..'SEQUENCE',m.sequence)
    end
    function instance:update(missiles, target, pose, now, powered, frame)
        self:reset()
        if not plot.finite(now) then return end
        local rewound = now < self.last
        self.last = now
        if rewound or not powered or not self:frame(now,frame) then return end
        for i = 1, 8 do
            local m = missiles[i]
            if usable(m,now) then
                local track = target(m.target,now)
                self:publish(self.rows[i],m,track,pose,now,'RADAR',1.25,-.40,self.get('F22_RADAR_RANGE_NM'))
                self:publish(self.rows[i],m,track,pose,now,'DEF',presentation().scope_radius,.045,
                    self.get('F22_DEF_DISPLAY_RANGE_NM'))
            end
        end
        if not self:frame(now,frame) then self:reset() end
    end
    instance:reset()
    return instance
end
return M
