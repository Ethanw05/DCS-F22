-- GPL-3.0-or-later. Fixed-format keypad transaction, decimal degrees internally.
local M = {}
local N = dofile(LockOn_Options.script_path .. "Systems/Nav_Computer.lua")
local minimum_feet, maximum_feet = -500 * N.FT_PER_M, 20000 * N.FT_PER_M
local finite = N.finite

local function between(value, low, high)
    return finite(value) and value >= low and value <= high
end

local function integer(value, low, high)
    return between(value, low, high) and value % 1 == 0
end

function M.new(id, lat, lon, alt, valid)
    local available = valid == true and integer(id, 1, 256) and between(lat, -90, 90)
        and between(lon, -180, 180) and between(alt, minimum_feet, maximum_feet)
    lat, lon, alt = finite(lat) and lat or 0, finite(lon) and lon or 0, finite(alt) and alt or 0
    local self = {
        field = 1,
        id = id,
        lat = lat,
        lon = lon,
        alt = alt,
        valid = available,
        buffer = "",
        error = "",
        south = lat < 0,
        west = lon < 0,
        below_sea = alt < 0,
    }
    function self:digit(n)
        if not integer(n, 0, 9) then return false end
        if #self.buffer < ({ 3, 7, 8, 6 })[self.field] then
            self.buffer = self.buffer .. n
            self.error = ""
            return true
        end
        return false
    end
    function self:accept()
        if self.buffer == "" then
            return true
        end
        local value = tonumber(self.buffer)
        if not finite(value) or value % 1 ~= 0 or not self.buffer:match("^%d+$") then
            self.error = "ENTER DIGITS"
            return false
        end
        if self.field == 1 then
            if value < 2 or value > 256 then
                self.error = "WYPT 002-256"
                return false
            end
            self.id = value
        elseif self.field == 4 then
            local altitude = self.below_sea and -value or value
            if altitude < minimum_feet or altitude > maximum_feet then
                self.error = "ELEV -1640 TO65616"
                return false
            end
            self.alt = altitude
        else
            local digits = self.field == 2 and 7 or 8
            if #self.buffer ~= digits then
                self.error = self.field == 2 and "LAT DDMM.MMM" or "LON DDDMM.MMM"
                return false
            end
            local degrees = math.floor(value / 100000)
            local minutes = (value % 100000) / 1000
            local max_degrees = self.field == 2 and 90 or 180
            if minutes >= 60 then
                self.error = "MIN 00-59.999"
                return false
            end
            if degrees > max_degrees or (degrees == max_degrees and minutes ~= 0) then
                self.error = self.field == 2 and "LAT MAX 90 DEG" or "LON MAX 180 DEG"
                return false
            end
            local key = self.field == 2 and "lat" or "lon"
            self[key] = ((self.field == 2 and self.south or self.field == 3 and self.west) and -1 or 1)
                * (degrees + minutes / 60)
            self[self.field == 2 and "lat_entered" or "lon_entered"] = true
        end
        self.buffer = ""
        self.error = ""
        return true
    end
    function self:choose(field)
        if not integer(field, 1, 4) then return false end
        self.field = field
        self.buffer = ""
        self.error = ""
        return true
    end
    function self:hemisphere()
        local key = self.field == 2 and "lat" or (self.field == 3 and "lon")
        if key then
            local flag = self.field == 2 and "south" or "west"
            self[flag] = not self[flag]
            self[key] = math.abs(self[key]) * (self[flag] and -1 or 1)
        end
    end
    function self:ready()
        return self:accept()
            and (self.valid or self.lat_entered and self.lon_entered)
            and integer(self.id, 1, 256)
            and between(self.lat, -90, 90)
            and between(self.lon, -180, 180)
            and between(self.alt, minimum_feet, maximum_feet)
    end
    return self
end

function M.coord(value, lat, negative)
    local absolute_degrees = math.abs(value)
    local degrees = math.floor(absolute_degrees)
    local minute = math.floor((absolute_degrees - degrees) * 60000 + 0.5) / 1000
    if minute >= 60 then
        degrees = degrees + 1
        minute = 0
    end
    if negative == nil then
        negative = value < 0
    end
    return string.format(
        lat and "%s%02d %06.3f" or "%s%03d %06.3f",
        lat and (negative and "S" or "N") or (negative and "W" or "E"),
        degrees,
        minute
    )
end

function M.draft(buffer, lat, negative)
    local degree_digits = lat and 2 or 3
    local full = buffer .. string.rep("-", math.max(0, degree_digits + 5 - #buffer))
    return (lat and (negative and "S" or "N") or (negative and "W" or "E"))
        .. full:sub(1, degree_digits)
        .. " "
        .. full:sub(degree_digits + 1, degree_digits + 2)
        .. "."
        .. full:sub(degree_digits + 3, degree_digits + 5)
end
return M
