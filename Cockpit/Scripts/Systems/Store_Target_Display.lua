-- GPL-3.0-or-later. Geographic readback only; never owns designation authority.
local coordinates = dofile(LockOn_Options.script_path .. 'Systems/Nav_Entry.lua')
local M = {}
local function finite(value, limit)
    return type(value) == 'number' and value == value and math.abs(value) <= limit
end
function M.new(put)
    local ok, terrain = pcall(require, 'terrain')
    if not ok or type(terrain) ~= 'table' then terrain = nil end
    local state = {north=nil, east=nil, latitude=nil, longitude=nil}
    local function clear()
        put('F22_SMS_TARGET_GEO_VALID', 0)
        put('F22_SMS_TARGET_LAT_TEXT', '--')
        put('F22_SMS_TARGET_LON_TEXT', '--')
        put('F22_SMS_TARGET_ELEV_FT', 0)
        put('F22_SMS_TARGET_ORIGIN', 0)
    end
    clear()
    function state:publish(point)
        clear()
        if not point or not finite(point.n, 3e7) or not finite(point.e, 3e7)
            or not finite(point.u, 100000) then return end
        put('F22_SMS_TARGET_ELEV_FT', point.u / .3048)
        put('F22_SMS_TARGET_ORIGIN', point.source or 0)
        if not terrain or type(terrain.convertMetersToLatLon) ~= 'function' then return end
        if self.north ~= point.n or self.east ~= point.e or not self.latitude then
            self.latitude, self.longitude = nil, nil
            local converted, lat, lon = pcall(terrain.convertMetersToLatLon, point.n, point.e)
            if not converted or not finite(lat, 90) or not finite(lon, 180) then return end
            self.north, self.east, self.latitude, self.longitude = point.n, point.e, lat, lon
            self.lat_text = coordinates.coord(lat, true)
            self.lon_text = coordinates.coord(lon, false)
        end
        put('F22_SMS_TARGET_LAT_TEXT', self.lat_text)
        put('F22_SMS_TARGET_LON_TEXT', self.lon_text)
        put('F22_SMS_TARGET_GEO_VALID', 1)
    end
    return state
end
return M
