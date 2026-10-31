-- GPL-3.0-or-later. Heading-up 10-second horizontal ground-motion vectors.
local M = { seconds = 10, radar_age = 6 }
local function finite(v)
    return type(v) == 'number' and v == v and math.abs(v) < 1e9
end
function M.current(stamp, now, limit)
    return finite(stamp) and finite(now) and now >= stamp and now - stamp <= limit
end
function M.project(vn, ve, heading, range_m, radius)
    if not finite(vn) or not finite(ve) or not finite(heading)
        or not finite(range_m) or range_m <= 0 or not finite(radius) or radius <= 0 then
        return 0, 0, false
    end
    local right = -vn * math.sin(heading) + ve * math.cos(heading)
    local forward = vn * math.cos(heading) + ve * math.sin(heading)
    local length = math.sqrt(right * right + forward * forward) * M.seconds * radius / range_m
    if length < 1e-8 then return 0, 0, false end
    return length, -math.atan2(right, forward), true
end
function M.radar(track, now, heading, range_m, radius)
    if not track or track.velocity_valid ~= true
        or not M.current(track.observed or track.time, now, M.radar_age) then
        return 0, 0, false
    end
    return M.project(track.vn, track.ve, heading, range_m, radius)
end
return M
