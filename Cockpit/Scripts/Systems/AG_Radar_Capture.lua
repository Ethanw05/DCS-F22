-- GPL-3.0-or-later. Cockpit half of the opt-in ground-radar texture capture
-- (EFM/source/GroundVideoCapture.h). Inert until a DIAG keybind is pressed:
-- it forwards the two requests, names the output folder and answers the
-- native terrain-height query with the cockpit's own terrain module.
local M = {}
M.__index = M

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end

function M.new(get, put, terrain)
    local self = setmetatable({ get = get, put = put, terrain = terrain, single = 0, sweep = 0, answered = 0 }, M)
    for _, name in ipairs({ "REQUEST", "SWEEP_REQUEST", "REPLY_SEQUENCE", "QUERY_SEQUENCE", "QUERY_COUNT", "SHOW" }) do
        put("F22_AG_CAPTURE_" .. name, 0)
    end
    put("F22_AG_CAPTURE_TEXT", "")
    for _, name in ipairs({ "VALID", "NORTH", "ALTITUDE", "EAST" }) do
        put("F22_AG_CAPTURE_CURSOR_" .. name, 0)
    end
    -- Same Saved Games root as the other mod storage (lfs.writedir()).
    local directory = ""
    local ok, lfs = pcall(require, "lfs")
    if ok and type(lfs) == "table" and type(lfs.writedir) == "function" then
        local found, root = pcall(lfs.writedir)
        if found and type(root) == "string" and root ~= "" then
            directory = root .. "Logs\\F22RadarCapture"
            pcall(lfs.mkdir, directory)
        end
    end
    put("F22_AG_CAPTURE_DIR", directory)
    return self
end

-- One key press is one request; native ignores presses while a capture runs.
-- `cursor` is the cockpit cursor world point at the press, when there is one.
function M:request(sweep, cursor)
    local valid = type(cursor) == "table" and finite(cursor.north) and finite(cursor.altitude) and finite(cursor.east)
    self.put("F22_AG_CAPTURE_CURSOR_VALID", valid and 1 or 0)
    self.put("F22_AG_CAPTURE_CURSOR_NORTH", valid and cursor.north or 0)
    self.put("F22_AG_CAPTURE_CURSOR_ALTITUDE", valid and cursor.altitude or 0)
    self.put("F22_AG_CAPTURE_CURSOR_EAST", valid and cursor.east or 0)
    if sweep then
        self.sweep = self.sweep + 1
        self.put("F22_AG_CAPTURE_SWEEP_REQUEST", self.sweep)
    else
        self.single = self.single + 1
        self.put("F22_AG_CAPTURE_REQUEST", self.single)
    end
end

-- Native posts N/E points with a new sequence; reply with height and lat/long.
function M:update()
    local get, put, terrain = self.get, self.put, self.terrain
    local sequence = get("F22_AG_CAPTURE_QUERY_SEQUENCE")
    if not finite(sequence) or sequence <= 0 or sequence == self.answered then
        return
    end
    local count = get("F22_AG_CAPTURE_QUERY_COUNT")
    count = finite(count) and math.max(0, math.min(32, math.floor(count))) or 0
    for index = 1, count do
        local query = string.format("F22_AG_CAPTURE_QUERY_%02d_", index)
        local reply = string.format("F22_AG_CAPTURE_REPLY_%02d_", index)
        local north, east = get(query .. "N"), get(query .. "E")
        local height, latitude, longitude
        if terrain and finite(north) and finite(east) then
            if type(terrain.GetHeight) == "function" then
                local ok, value = pcall(terrain.GetHeight, north, east)
                height = ok and finite(value) and value or nil
            end
            if type(terrain.convertMetersToLatLon) == "function" then
                local ok, lat, lon = pcall(terrain.convertMetersToLatLon, north, east)
                if ok and finite(lat) and finite(lon) then
                    latitude, longitude = lat, lon
                end
            end
        end
        put(reply .. "U", height or 0)
        put(reply .. "VALID", height and 1 or 0)
        put(reply .. "LAT", latitude or 0)
        put(reply .. "LON", longitude or 0)
        put(reply .. "LL_VALID", latitude and 1 or 0)
    end
    self.answered = sequence
    put("F22_AG_CAPTURE_REPLY_SEQUENCE", sequence)
end

return M
