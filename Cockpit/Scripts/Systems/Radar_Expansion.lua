-- GPL-3.0-or-later. Display-only world-anchored expansion; no sensor authority.
local M = {}
function M.capture(computer, pose)
    if not pose or computer.mode == "VRS" or computer.expand then return end
    local bearing = pose.heading + computer.cursor_az
    computer.expand_n = pose.north + computer.cursor_range * math.cos(bearing)
    computer.expand_e = pose.east + computer.cursor_range * math.sin(bearing)
end
function M.pan(computer, pose, range, layout)
    if not pose or not computer.expand or not computer.expand_n or computer.mode == "VRS" then return 0, 0 end
    local n, e = computer.expand_n-pose.north, computer.expand_e-pose.east
    local gain = layout.radius/range
    return (n*math.sin(pose.heading)-e*math.cos(pose.heading))*gain,
        .1-layout.origin_y-(n*math.cos(pose.heading)+e*math.sin(pose.heading))*gain
end
return M
