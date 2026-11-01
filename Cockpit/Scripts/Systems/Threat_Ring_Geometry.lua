-- GPL-3.0-or-later. Clipped continuous strips; no bridge across invisible arcs.
local Plot = dofile(LockOn_Options.script_path .. 'Systems/Tactical_Plot.lua')
local M = {strips=6, points=24, max_segments=256}
local function append(strip, x, y)
    strip.count = strip.count+1
    local point = strip[strip.count] or {}
    point[1], point[2] = x, y
    strip[strip.count] = point
end
function M.build(buffer, cx, cy, radius, start, sweep, view_radius, view_y)
    for i=1,M.strips do
        buffer[i] = buffer[i] or {count=0}
        buffer[i].count = 0
    end
    -- Bound chord error in display units, instead of coarse polygons at close range.
    local segments = math.min(M.max_segments, math.max(64,
        math.ceil(math.abs(sweep)*math.sqrt(radius/.008))))
    local sector = sweep < 2*math.pi-1e-5
    local x, y = cx+radius*math.sin(start), cy+radius*math.cos(start)
    if sector then x, y = cx, cy end
    local run, connected, last_x, last_y = 0, false, nil, nil
    for j=0,segments+1 do
        local angle = start+sweep*math.min(j,segments)/segments
        local u, v = cx+radius*math.sin(angle), cy+radius*math.cos(angle)
        if sector and j==segments+1 then u, v = cx, cy end
        local ax, ay, bx, by = Plot.clip(x,y,u,v,view_radius,view_y)
        if ax then
            if not connected or math.abs(ax-last_x)+math.abs(ay-last_y)>1e-7
                or buffer[run].count>=M.points then
                run=run+1
                if run>M.strips then return M.strips, true end
                append(buffer[run],ax,ay)
            end
            append(buffer[run],bx,by)
            last_x,last_y,connected=bx,by,true
        else connected=false end
        x,y=u,v
    end
    return run, false
end
return M
