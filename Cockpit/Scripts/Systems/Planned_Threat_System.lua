-- luacheck: globals update SetCommand post_initialize need_to_be_closed
-- GPL-3.0-or-later. Mission intelligence, not radar/RWR detections.
local P = dofile(LockOn_Options.script_path .. 'Systems/Planned_Threat_Data.lua')
local Ring = dofile(LockOn_Options.script_path .. 'Systems/Threat_Ring_Geometry.lua')
local plot = dofile(LockOn_Options.script_path .. 'Systems/Tactical_Plot.lua')
-- DEF scope radius is the native-owned RWR presentation table (Tactical::RwrPresentation).
local presentation = dofile(LockOn_Options.script_path .. 'Systems/RWR_Proximity.lua').presentation
local dev, sensors = GetSelf(), get_base_data()
local active, pending = {}, {}
local fields = {'n', 'e', 'radius', 'heading', 'a', 'b'}
local count, row, mask, received = 0, 0, 0, 0
local stamp, last_time, started = -100, -100, -100
local transaction, rejected, overflow = false, false, false
-- RING LIMIT: the committed mission list overflowed, or a ring overflowed its strips this frame.
local mission_limited, ring_limited = false, false
local ready = get_param_handle('F22_PLANNED_READY')
local limited = get_param_handle('F22_PLANNED_LIMIT')
local power = get_param_handle('MAIN_POWER')
local pan_x = get_param_handle('F22_RADAR_PAN_X')
local pan_y = get_param_handle('F22_RADAR_PAN_Y')
local zoom = get_param_handle('F22_RADAR_ZOOM')
local views = {
    {name='RADAR', radius=1.25, cy=-.40, range='F22_RADAR_RANGE_NM'},
    {name='DEF', radius=presentation().scope_radius, cy=.045, range='F22_DEF_DISPLAY_RANGE_NM'},
}
for i = 1, P.capacity do active[i], pending[i] = {}, {} end
for _, view in ipairs(views) do
    view.outputs = {}
    view.range = get_param_handle(view.range)
    view.ready = get_param_handle('F22_PLAN_' .. view.name .. '_READY')
    for i = 1, P.capacity do
        local prefix = string.format('F22_PLAN_%s_%02d_', view.name, i)
        local out = {points={}}
        for _, key in ipairs({'VALID','ICON','X','Y'}) do out[key] = get_param_handle(prefix .. key) end
        out.strips, out.geometry = {}, {}
        for j=1,Ring.strips do
            local strip={valid=get_param_handle(prefix..'STRIP_'..j..'_VALID'),points={}}
            for k=1,Ring.points do
                local key=prefix..'STRIP_'..j..'_'
                strip.points[k]={get_param_handle(key..'X'..k),get_param_handle(key..'Y'..k)}
            end
            out.strips[j]=strip
        end
        view.outputs[i] = out
    end
end
for command = P.first_command, P.last_command do dev:listen_command(command) end
-- Own-flight roster rides the same mission hook; it is not a threat record.
local Roster = dofile(LockOn_Options.script_path .. 'Systems/Flight_Roster.lua')
local roster = Roster.new(function(name, value) get_param_handle(name):set(value) end)
for command = Roster.first_command, Roster.last_command do dev:listen_command(command) end
make_default_activity(.1)

local function clear()
    count, stamp, transaction, mask = 0, -100, false, 0
    mission_limited = false
    ready:set(0)
    for _, view in ipairs(views) do view.ready:set(0) end
end
local function commit(value)
    local now = get_model_time()
    if not transaction or rejected or value ~= received or mask ~= 0
        or not P.finite(now) or now < started or now-started > 2 then
        transaction = false
        return
    end
    active, pending = pending, active
    count, stamp = received, now
    mission_limited = overflow
    transaction = false
end
local function row_valid(r, value)
    return mask == 127 and value == r.id and r.radius > 0 and r.radius <= 500000
        and r.b > r.a and r.b-r.a <= 2*math.pi+1e-6
        and math.abs(r.heading) <= 2*math.pi and math.abs(r.a) <= 2*math.pi
end
function SetCommand(command, value)
    if command >= Roster.first_command and command <= Roster.last_command then
        roster:command(command, value, get_model_time()); return
    end
    if not P.finite(value) then rejected = true; return end
    if command == 11280 then
        if value == 0 then clear(); return end
        transaction, rejected, received, row, mask = true, false, 0, 0, 0
        started, overflow = get_model_time(), value < 0
    elseif command == 11281 and transaction then
        if mask ~= 0 or received >= P.capacity or value <= 0 or value % 1 ~= 0 then
            rejected = true; return
        end
        row, mask = received+1, 1
        pending[row].id = value
    elseif command >= 11282 and command <= 11287 and transaction then
        local index = command-11281
        if row == 0 or mask ~= 2^index-1 then rejected = true; return end
        pending[row][fields[index]], mask = value, 2^(index+1)-1
    elseif command == 11288 and transaction and row > 0 then
        if not row_valid(pending[row], value) then rejected = true; return end
        received, row, mask = received+1, 0, 0
    elseif command == 11289 then
        commit(value)
    elseif transaction then
        rejected = true
    end
end
local function geometry(r, out, x, y, heading, nm, view)
    local radius=r.radius*view.radius/(nm*1852)
    -- Plot uses clockwise bearing from the top of the heading-up display.
    local runs, overflowed=Ring.build(out.geometry,x,y,radius,
        r.heading+r.a-heading,r.b-r.a,view.clip_radius,view.clip_y)
    if overflowed then ring_limited = true end
    for j=1,Ring.strips do
        local strip, points=out.strips[j],out.geometry[j]
        local valid=j<=runs and points.count>=2
        strip.valid:set(valid and 1 or 0)
        if valid then
            for k=1,Ring.points do
                local point=points[math.min(k,points.count)]
                strip.points[k][1]:set(point[1]);strip.points[k][2]:set(point[2])
            end
        end
    end
end
local function publish(view, n, e, heading, nm)
    if view.name == "DEF" then view.radius = presentation().scope_radius end
    local expanded = view.name == "RADAR" and zoom:get() > 1
    view.clip_radius, view.clip_y = expanded and 4 or view.radius, expanded and 0 or view.cy
    for i = 1, P.capacity do
        local out, r = view.outputs[i], active[i]
        local visible, inside = false, false
        if i <= count then
            local x, y = plot.project(r.n, r.e, n, e, heading, nm, view.radius, view.cy)
            if view.name == "RADAR" then x, y = x+pan_x:get(), y+pan_y:get() end
            local distance = math.sqrt(x*x+(y-view.clip_y)^2)
            local radius = r.radius*view.radius/(nm*1852)
            visible = distance-radius <= view.clip_radius
            inside = plot.inside(x, y, view.clip_radius, view.clip_y, .05)
            out.X:set(x); out.Y:set(y)
            if visible then geometry(r, out, x, y, heading, nm, view) end
        end
        out.VALID:set(visible and 1 or 0); out.ICON:set(inside and 1 or 0)
    end
end
function update()
    local now = get_model_time()
    if not P.finite(now) or now < last_time then clear(); roster:clear() end
    roster:update(now, power:get() > .5)
    if not P.finite(now) then return end
    last_time = now
    local valid = now >= stamp and now-stamp <= 5 and power:get() > .5
    local ok, n, _, e = pcall(sensors.getSelfCoordinates)
    local heading_ok, heading = pcall(sensors.getHeading)
    valid = valid and ok and heading_ok and P.finite(n) and P.finite(e) and P.finite(heading)
    ready:set(valid and 1 or 0)
    ring_limited = false
    for _, view in ipairs(views) do
        view.ready:set(0)
        local nm = view.range:get()
        if valid and P.finite(nm) and nm >= .03125 and nm <= 320 then
            publish(view, n, e, -heading, nm)
            view.ready:set(1)
        end
    end
    limited:set((mission_limited or ring_limited) and 1 or 0)
end
function post_initialize() clear(); roster:clear(); ring_limited = false; limited:set(0) end
need_to_be_closed = false
