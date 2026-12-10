-- GPL-3.0-or-later. Stored mission coordinates, independent of sensor tracks.
local M = { slots = 6, stations = 11, maximum_bytes = 65536 }
local function finite(v, lo, hi)
    return type(v) == "number" and v == v and v >= lo and v <= hi
end
function M.valid(lat, lon, elevation)
    return finite(lat, -90, 90) and finite(lon, -180, 180) and finite(elevation, -500, 20000)
end
function M.point(lat, lon, elevation, terrain)
    if not M.valid(lat, lon, elevation) or type(terrain) ~= "table"
        or type(terrain.convertLatLonToMeters) ~= "function" then return end
    local ok, n, e = pcall(terrain.convertLatLonToMeters, lat, lon)
    if not ok or not finite(n, -3e7, 3e7) or not finite(e, -3e7, 3e7) then return end
    return { n = n, u = elevation, e = e, latitude = lat, longitude = lon, datum = "MSL" }
end
function M.route_point(index, route, terrain)
    if not finite(index, 1, 256) or index % 1 ~= 0 then return nil, "NO PREPLAN" end
    route = type(route) == 'table' and (route.points or route.route or route)
    local point = route and route[index]
    if type(point) ~= 'table' or not finite(point.x, -1e7, 1e7) or not finite(point.y, -1e7, 1e7)
        or type(terrain) ~= 'table' or type(terrain.GetHeight) ~= 'function'
        or type(terrain.convertMetersToLatLon) ~= 'function' then return nil, "PP ROUTE DATA" end
    -- A route point's alt is the aircraft's planned altitude. This explicitly
    -- requested ground preplan captures terrain elevation, never flight altitude.
    local ok, elevation = pcall(terrain.GetHeight, point.x, point.y)
    local converted, lat, lon = pcall(terrain.convertMetersToLatLon, point.x, point.y)
    if not ok or not converted or not M.valid(lat, lon, elevation) then return nil, "PP TERRAIN DATA" end
    return {n=point.x, e=point.y, u=elevation, latitude=lat, longitude=lon, datum='MSL'}
end
-- Deliberately non-executable cartridge format. Reject the entire file on error.
function M.parse(text, terrain)
    -- file:read(n) returns nil for an empty file.
    if type(text) ~= "string" or text == "" then return nil, "FILE EMPTY" end
    if #text > M.maximum_bytes then return nil, "FILE SIZE" end
    text = text:gsub("^\239\187\191", "")
    local lines = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("\r$", "")
        if line ~= "" then lines[#lines + 1] = line end
    end
    if lines[1] ~= "F22_PP,1" or lines[2] ~= "station,slot,latitude,longitude,elevation_m,datum"
        or #lines < 3 or #lines > 2 + M.stations * M.slots then return nil, "FILE FORMAT" end
    local records, used = {}, {}
    for i = 3, #lines do
        local station, slot, lat, lon, elev, datum = lines[i]:match("^(%d+),(%d+),([^,]+),([^,]+),([^,]+),([A-Z]+)$")
        station, slot = tonumber(station), tonumber(slot)
        if not station or station < 1 or station > M.stations or not slot or slot < 1 or slot > M.slots
            or datum ~= "MSL" then return nil, "ROW " .. i end
        local point = M.point(tonumber(lat), tonumber(lon), tonumber(elev), terrain)
        local key = station .. ":" .. slot
        if not point or used[key] then return nil, "ROW " .. i end
        used[key] = true
        records[#records + 1] = { station = station - 1, slot = slot, point = point }
    end
    return records
end
function M.load(index, terrain)
    if not finite(index, 1, 99) or index % 1 ~= 0 then return nil, "NO CARTRIDGE" end
    local ok, fs = pcall(require, "lfs")
    if not ok or type(fs) ~= "table" or type(fs.writedir) ~= "function" or not io or not io.open then return nil, "FILE UNAVAILABLE" end
    local opened, file = pcall(io.open, fs.writedir() .. string.format("Config/F22/mission-%03d.csv", index), "rb")
    if not opened or not file then return nil, "FILE NOT FOUND" end
    local read, text = pcall(file.read, file, M.maximum_bytes + 1)
    file:close()
    if not read then return nil, "FILE READ" end
    return M.parse(text, terrain)
end
return M
