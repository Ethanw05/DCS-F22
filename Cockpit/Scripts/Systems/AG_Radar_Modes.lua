-- GPL-3.0-or-later. Ground map page control contract; no scene enumeration.
-- Pilot-selectable page modes (game model):
--   1 MAP  live ground map plus four stored expanded pictures (AG_SAR_*.lua)
--   2 GMT  moving-vehicle view (AG_GMT_Display.lua)
-- The overview range maxima come from the native side; nothing here is a
-- published sensor figure.
-- Plot frame (display units): half extents and full-range scale per axis.
-- The bottom edge (-plot_half_height) is ownship in the normal search plot.
local M = { nm = 1852, plot_half_width = .825, plot_half_height = .76, plot_x_scale = 1.65, plot_y_scale = 1.52,
    scan_azimuth_limit = math.rad(60) }
-- The one mode list: bezel labels, key names and the cycle order come from here.
M.list = {
    { id = 1, command = "rws", label = "MAP", title = "MAP" },
    { id = 2, command = "tws", label = "GMT", title = "GMT" },
}
-- Azimuth sector choices per mode family (degrees).
M.map_widths, M.gmt_widths = { 120, 90, 45, 20 }, { 90, 45, 20 }
local function clamp(v, a, b)
    return math.max(a, math.min(b, v))
end

local function wrap(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end
M.wrap = wrap
-- Overview range maxima are owned by the native side (EFM/source/
-- GroundVideoView.h, namespace Geometry), published once per parameter context
-- as F22_AG_GEOMETRY_*. Until the first native update has published (cockpit
-- devices initialize before the flight model's first step) the scale stays
-- within one conservative default instead of a second copy of that table.
local default_min_nm, default_max_nm = 5, 40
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
    local g = { range_min_nm = native_number("F22_AG_GEOMETRY_RANGE_MIN_NM"), range_max_nm = {} }
    for mode = 1, 2 do
        g.range_max_nm[mode] = native_number("F22_AG_GEOMETRY_RANGE_MAX_NM_" .. mode)
    end
    if g.range_min_nm and g.range_max_nm[1] and g.range_max_nm[2] then
        return g
    end
end
local function geometry()
    if not native_geometry then
        native_geometry = read_native_geometry()
    end
    return native_geometry
end

-- Contact-search family (GMT).
function M.search(mode)
    return mode == 2
end

-- The other selectable mode (the cycle has two entries).
function M.next_mode(mode)
    return mode == 1 and 2 or 1
end

function M.widths(mode)
    return mode == 1 and M.map_widths or M.gmt_widths
end

function M.ranges(mode)
    -- 5, 10, 20, ... NM up to the mode's maximum.
    local g = geometry()
    local maximum = g and (g.range_max_nm[mode] or g.range_max_nm[1]) or default_max_nm
    local ranges, r = {}, g and g.range_min_nm or default_min_nm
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

function M.new()
    return {
        silent = false,
        active = false,
        active_end = nil,
        gain = 5,
        antenna = 0,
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

return M
