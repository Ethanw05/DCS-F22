-- luacheck: globals update SetCommand post_initialize need_to_be_closed
-- GPL-3.0-or-later. Mission intelligence, not radar/RWR detections.
local P = dofile(LockOn_Options.script_path .. 'Systems/Planned_Threat_Data.lua')
local plot = dofile(LockOn_Options.script_path .. 'Systems/Tactical_Plot.lua')
local dev, sensors = GetSelf(), get_base_data()
local active, pending = {}, {}
local fields = {'n', 'e', 'radius', 'heading', 'a', 'b'}
local count, row, mask, received = 0, 0, 0, 0
local stamp, last_time, started = -100, -100, -100
local transaction, rejected, overflow = false, false, false
local ready = get_param_handle('F22_PLANNED_READY')
local limited = get_param_handle('F22_PLANNED_LIMIT')
local total = get_param_handle('F22_PLANNED_COUNT')
local power = get_param_handle('MAIN_POWER')
local views = {
    {name='RADAR', radius=1.25, cy=-.40, range='F22_RADAR_RANGE_NM'},
    {name='DEF', radius=.84, cy=.045, range='F22_DEF_DISPLAY_RANGE_NM'},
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
        for j = 0, 2*(P.segments+2)-1 do
            out.points[j+1] = {get_param_handle(prefix..'PX'..j), get_param_handle(prefix..'PY'..j)}
        end
        view.outputs[i] = out
    end
end
for command = P.first_command, P.last_command do dev:listen_command(command) end
make_default_activity(.1)

local function clear()
    count, stamp, transaction, mask = 0, -100, false, 0
    ready:set(0); total:set(0)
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
    total:set(count); limited:set(overflow and 1 or 0)
    transaction = false
end
local function row_valid(r, value)
    return mask == 127 and value == r.id and r.radius > 0 and r.radius <= 500000
        and r.b > r.a and r.b-r.a <= 2*math.pi+1e-6
        and math.abs(r.heading) <= 2*math.pi and math.abs(r.a) <= 2*math.pi
end
function SetCommand(command, value)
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
local function vertex(r, j, n, e, heading, nm, view)
    local sector = r.b-r.a < 2*math.pi-1e-5
    local angle = r.heading+r.a+(r.b-r.a)*math.max(0,math.min(P.segments,j-1))/P.segments
    local radius = sector and (j == 0 or j == P.segments+2) and 0 or r.radius
    return plot.project(r.n+radius*math.cos(angle), r.e+radius*math.sin(angle),
        n, e, heading, nm, view.radius, view.cy)
end
local function geometry(r, out, n, e, heading, nm, view)
    local x, y = vertex(r, 0, n, e, heading, nm, view)
    for j = 1, P.segments+2 do
        local u, v = vertex(r, j, n, e, heading, nm, view)
        local ax, ay, bx, by = plot.clip(x, y, u, v, view.radius, view.cy)
        local first, last = out.points[2*j-1], out.points[2*j]
        first[1]:set(ax or 0); first[2]:set(ay or 0)
        last[1]:set(bx or 0); last[2]:set(by or 0)
        x, y = u, v
    end
end
local function publish(view, n, e, heading, nm)
    for i = 1, P.capacity do
        local out, r = view.outputs[i], active[i]
        local visible, inside = false, false
        if i <= count then
            local x, y = plot.project(r.n, r.e, n, e, heading, nm, view.radius, view.cy)
            local distance = math.sqrt(x*x+(y-view.cy)^2)
            local radius = r.radius*view.radius/(nm*1852)
            visible = distance-radius <= view.radius
            inside = plot.inside(x, y, view.radius, view.cy, .05)
            out.X:set(x); out.Y:set(y)
            if visible then geometry(r, out, n, e, heading, nm, view) end
        end
        out.VALID:set(visible and 1 or 0); out.ICON:set(inside and 1 or 0)
    end
end
function update()
    local now = get_model_time()
    if not P.finite(now) or now < last_time then clear() end
    if not P.finite(now) then return end
    last_time = now
    local valid = now >= stamp and now-stamp <= 5 and power:get() > .5
    local ok, n, _, e = pcall(sensors.getSelfCoordinates)
    local heading_ok, heading = pcall(sensors.getHeading)
    valid = valid and ok and heading_ok and P.finite(n) and P.finite(e) and P.finite(heading)
    ready:set(valid and 1 or 0)
    for _, view in ipairs(views) do
        view.ready:set(0)
        local nm = view.range:get()
        if valid and P.finite(nm) and nm >= 1 and nm <= 320 then
            publish(view, n, e, -heading, nm)
            view.ready:set(1)
        end
    end
end
function post_initialize() clear(); limited:set(0) end
need_to_be_closed = false
