-- GPL-3.0-or-later. Ground radar control/geometry contract; no scene enumeration.
-- Mode tables and EXP geometry follow the recorded Hornet reference. The
-- discrete-scale fit margin is a mod policy, not a recovered APG-77 LAR.
-- Plot frame (display units): half extents and full-range scale per axis.
-- The bottom edge (-plot_half_height) is ownship in the normal search plot.
local M = { nm = 1852, plot_half_width = .825, plot_half_height = .76, plot_x_scale = 1.65, plot_y_scale = 1.52,
    scan_azimuth_limit = math.rad(60) }
local function clamp(v, a, b)
    return math.max(a, math.min(b, v))
end

local function wrap(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end
M.wrap = wrap
-- Mode range maxima and EXP patch geometry are owned by the native side
-- (EFM/source/GroundVideoView.h, namespace Geometry) and published once per
-- parameter context as F22_AG_GEOMETRY_*. The fallback is the same table; it
-- is used only until the first native update has published (cockpit devices
-- initialize before the flight model's first simulate step).
local fallback_geometry = {
    range_min_nm = 5,
    range_max_nm = { 160, 40, 40, 80, 80, 10, 5 },
    exp_fov_deg = { 45, 12.6 },
    exp3_aperture_m = 2315,
    exp_max_nm = { 40, 40, 30 },
    exp_min_m = 100,
    exp_az_limit = math.rad(60),
}
local native_geometry
local function native_number(name)
    local value = get_param_handle(name):get()
    if type(value) == "number" and value == value and value > 0 and value < 1e6 then
        return value
    end
end
local function read_native_geometry()
    if type(get_param_handle) ~= "function" or native_number("F22_AG_GEOMETRY_SCHEMA") ~= 1 then
        return
    end
    local g = { range_max_nm = {}, exp_fov_deg = {}, exp_max_nm = {} }
    g.range_min_nm = native_number("F22_AG_GEOMETRY_RANGE_MIN_NM")
    g.exp3_aperture_m = native_number("F22_AG_GEOMETRY_EXP3_APERTURE_M")
    g.exp_min_m = native_number("F22_AG_GEOMETRY_EXP_MIN_M")
    local limit = native_number("F22_AG_GEOMETRY_EXP_AZ_LIMIT_DEG")
    g.exp_az_limit = limit and math.rad(limit)
    if not (g.range_min_nm and g.exp3_aperture_m and g.exp_min_m and g.exp_az_limit) then
        return
    end
    for mode = 1, 7 do
        g.range_max_nm[mode] = native_number("F22_AG_GEOMETRY_RANGE_MAX_NM_" .. mode)
        if not g.range_max_nm[mode] then return end
    end
    for level = 1, 3 do
        g.exp_max_nm[level] = native_number("F22_AG_GEOMETRY_EXP_MAX_NM_" .. level)
        if not g.exp_max_nm[level] then return end
    end
    for level = 1, 2 do
        g.exp_fov_deg[level] = native_number("F22_AG_GEOMETRY_EXP_FOV_DEG_" .. level)
        if not g.exp_fov_deg[level] then return end
    end
    return g
end
function M.geometry()
    if not native_geometry then
        native_geometry = read_native_geometry()
    end
    return native_geometry or fallback_geometry
end

function M.search(mode)
    return mode == 2 or mode == 3 or mode == 4 or mode == 5
end

function M.sea(mode)
    return mode == 4 or mode == 5
end

function M.ranging(mode)
    return mode == 6 or mode == 7
end

function M.ranges(mode)
    -- 5, 10, 20, ... NM up to the mode's maximum; unknown modes use mode 1's.
    local g = M.geometry()
    local maximum = g.range_max_nm[mode] or g.range_max_nm[1]
    local ranges, r = {}, g.range_min_nm
    while r <= maximum do
        ranges[#ranges + 1] = r
        r = r * 2
    end
    return ranges
end

function M.range_step(mode, current, direction, cycle)
    local ranges = M.ranges(mode)
    local index = 1
    for i, r in ipairs(ranges) do
        if current >= r then
            index = i
        end
    end
    if cycle then return ranges[index % #ranges + 1] end
    return ranges[clamp(index + direction, 1, #ranges)]
end

function M.fit_range(mode, distance)
    local ranges = M.ranges(mode)
    -- Keep the target within the inner 80% of the selected search scale. This
    -- is explicit mod policy until the full native MPD autorange is recovered.
    for _, r in ipairs(ranges) do
        if distance <= r * M.nm * 0.8 then
            return r
        end
    end
    return ranges[#ranges]
end

function M.new()
    return {
        silent = false,
        active = false,
        active_end = nil,
        fast = false,
        fan = true,
        gain = 5,
        antenna = 0,
        data = false,
        declutter = false,
        expansion = 0,
        pending = 0,
        patch = nil,
        units = 0,
    }
end

function M.advance(c, enabled, credit)
    if not enabled then
        return false
    end
    if type(credit) ~= "number" or credit ~= credit or credit <= 0 or credit > 128 then
        return false
    end
    -- Credit is cumulative completed native RF work, never elapsed display time.
    local next_units = c.units + credit
    local complete = c.active and c.active_end and next_units >= c.active_end
    if complete then
        next_units = c.active_end
    end
    c.units = next_units
    return complete
end

function M.exp_geometry(pose, point, level)
    if not pose or not point or level < 1 or level > 3 then
        return
    end
    local g = M.geometry()
    local dn, de = point.north - pose.north, point.east - pose.east
    local distance = math.sqrt(dn * dn + de * de)
    if distance < g.exp_min_m then
        return
    end
    local fov = level == 3 and math.atan(g.exp3_aperture_m / distance) or math.rad(g.exp_fov_deg[level])
    local maximum = g.exp_max_nm[level] * M.nm
    local center = math.min(distance, maximum / (1 + math.tan(fov / 2)))
    local heading = math.atan2(de, dn)
    local span = 2 * center * math.tan(fov / 2)
    return {
        north = pose.north,
        altitude = pose.altitude,
        east = pose.east,
        heading = heading,
        center = center,
        span = span,
        fov = math.deg(fov),
        level = level,
        az = wrap(heading - pose.heading),
        elevation = math.atan2(point.altitude - pose.altitude, distance),
        qualified = distance <= maximum and math.abs(wrap(heading - pose.heading)) <= g.exp_az_limit,
    }
end

function M.project(point, view)
    local dn, de = point.north - view.north, point.east - view.east
    local f = dn * math.cos(view.heading) + de * math.sin(view.heading)
    local r = -dn * math.sin(view.heading) + de * math.cos(view.heading)
    return r / view.span * M.plot_x_scale, (f - view.center) / view.span * M.plot_y_scale
end

function M.point(view, x, y, terrain)
    local f = view.center + y / M.plot_y_scale * view.span
    local r = x / M.plot_x_scale * view.span
    local n = view.north + f * math.cos(view.heading) - r * math.sin(view.heading)
    local e = view.east + f * math.sin(view.heading) + r * math.cos(view.heading)
    local ok, u = pcall(terrain.GetHeight, n, e)
    if ok and type(u) == "number" and u == u and math.abs(u) < 1e8 then
        return { north = n, altitude = u, east = e }
    end
end
return M
