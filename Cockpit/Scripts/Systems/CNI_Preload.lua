-- GPL-3.0-or-later. Mission-editor tuning intent, applied only at cockpit startup.
-- These properties select channels; they do not establish received signals.
local M = {}

local function property(name)
    if type(get_aircraft_property) ~= "function" then return nil end
    local ok, value = pcall(get_aircraft_property, name)
    if not ok then return nil end
    if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then return nil end
    return value
end

local function integer(value, minimum, maximum)
    return value and value % 1 == 0 and value >= minimum and value <= maximum
end

function M.radio(index, fallback_hz)
    if not integer(index, 1, 3) then return fallback_hz end
    local khz = property("F22_COM" .. index .. "_KHZ")
    if not integer(khz, 118000, 399975) or khz % 25 ~= 0 then return fallback_hz end
    if khz > 151975 and khz < 225000 then return fallback_hz end
    return khz * 1000
end

function M.ils(fallback_khz)
    local khz = property("F22_ILS_KHZ")
    if not integer(khz, 108100, 111950) then return fallback_khz end
    local offset = (khz - 108100) % 200
    if offset ~= 0 and offset ~= 50 then return fallback_khz end
    return khz
end

function M.tacan()
    local channel = property("F22_TCN_CHANNEL")
    local band = property("F22_TCN_BAND")
    local mode = property("F22_TCN_MODE")
    -- A malformed/incomplete selection must not create a different valid station.
    if not integer(channel, 1, 126) or not integer(band, 0, 1) or not integer(mode, 0, 4) then
        return 1, 0, 2
    end
    return channel, band, mode
end

return M
