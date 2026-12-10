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
    return type(value) == "number" and value % 1 == 0 and value >= minimum and value <= maximum
end

-- Shared CNI channel rules (COM_Controller, COM_UFC, COM_Radio_Config,
-- UFC_Controller, Flight_Guidance, Radio_Snapshot). The native side owns them
-- and publishes each table once per parameter context:
--   AM bands, 25 kHz spacing, 1000 Hz accuracy: EFM/source/RadioRequests.h,
--     published by NativeRadios as F22_COM_LIMIT_*.
--   ILS channel rule: EFM/source/NativeNavigation.h (IlsChannels), published by
--     NativeNavigation as F22_ILS_CHANNEL_*.
-- The fallbacks are the same values. They are used until the native side has
-- published: COM_Radio_Config and the startup preload run before the first
-- native update, and the native publish is retried until it succeeds.
M.fallback_com = {
    bands = { { 118000000, 151975000 }, { 225000000, 399975000 } },
    spacing_hz = 25000,
    accuracy_hz = 1000,
}
M.fallback_ils = { min_khz = 108100, max_khz = 111950, spacing_khz = 200, offsets_khz = { 100, 150 } }
local native_com, native_ils
local function published(name)
    local value = get_param_handle(name):get()
    if type(value) == "number" and value == value and value > 0 and value < 1e10 then return value end
end
local function read_com()
    if type(get_param_handle) ~= "function" or published("F22_COM_LIMIT_SCHEMA") ~= 1 then return end
    local count = published("F22_COM_LIMIT_BAND_COUNT")
    if not integer(count, 1, 8) then return end
    local t = { bands = {}, spacing_hz = published("F22_COM_LIMIT_SPACING_HZ"),
        accuracy_hz = published("F22_COM_LIMIT_ACCURACY_HZ") }
    if not t.spacing_hz or not t.accuracy_hz then return end
    for i = 1, count do
        local lo = published("F22_COM_LIMIT_BAND_" .. i .. "_MIN_HZ")
        local hi = published("F22_COM_LIMIT_BAND_" .. i .. "_MAX_HZ")
        if not lo or not hi or hi < lo then return end
        t.bands[i] = { lo, hi }
    end
    return t
end
local function read_ils()
    if type(get_param_handle) ~= "function" or published("F22_ILS_CHANNEL_SCHEMA") ~= 1 then return end
    local t = { min_khz = published("F22_ILS_CHANNEL_MIN_KHZ"), max_khz = published("F22_ILS_CHANNEL_MAX_KHZ"),
        spacing_khz = published("F22_ILS_CHANNEL_SPACING_KHZ"),
        offsets_khz = { published("F22_ILS_CHANNEL_OFFSET_1_KHZ"), published("F22_ILS_CHANNEL_OFFSET_2_KHZ") } }
    if not (t.min_khz and t.max_khz and t.spacing_khz and t.offsets_khz[1] and t.offsets_khz[2]) then return end
    return t
end
function M.com_limits()
    if not native_com then native_com = read_com() end
    return native_com or M.fallback_com
end
function M.ils_rule()
    if not native_ils then native_ils = read_ils() end
    return native_ils or M.fallback_ils
end

-- True for an AM channel inside a band on the channel spacing.
function M.com_hz_valid(hz)
    if type(hz) ~= "number" or hz ~= hz or math.abs(hz) >= 1e12 then return false end
    local limits = M.com_limits()
    if hz % limits.spacing_hz ~= 0 then return false end
    for _, band in ipairs(limits.bands) do
        if hz >= band[1] and hz <= band[2] then return true end
    end
    return false
end

-- A native readback is on the nominal channel within the receiver accuracy.
function M.com_tuned(nominal_hz, physical_hz)
    return M.com_hz_valid(nominal_hz) and type(physical_hz) == "number" and physical_hz == physical_hz
        and math.abs(physical_hz) < 1e12 and math.abs(physical_hz - nominal_hz) <= M.com_limits().accuracy_hz
end

function M.ils_khz_valid(khz)
    local rule = M.ils_rule()
    if not integer(khz, rule.min_khz, rule.max_khz) then return false end
    local offset = khz % rule.spacing_khz
    return offset == rule.offsets_khz[1] or offset == rule.offsets_khz[2]
end

-- Every valid ILS channel in ascending order (108.10, 108.15, 108.30, ...).
function M.ils_channels()
    local rule, list = M.ils_rule(), {}
    local base = rule.min_khz - rule.min_khz % rule.spacing_khz
    while base <= rule.max_khz do
        local first, second = base + rule.offsets_khz[1], base + rule.offsets_khz[2]
        for _, khz in ipairs(first <= second and { first, second } or { second, first }) do
            if khz >= rule.min_khz and khz <= rule.max_khz then list[#list + 1] = khz end
        end
        base = base + rule.spacing_khz
    end
    return list
end

function M.tacan_channel_valid(channel)
    return integer(channel, 1, 126)
end

function M.radio(index, fallback_hz)
    if not integer(index, 1, 3) then return fallback_hz end
    local khz = property("F22_COM" .. index .. "_KHZ")
    if not integer(khz, 0, 1e9) or not M.com_hz_valid(khz * 1000) then return fallback_hz end
    return khz * 1000
end

function M.ils(fallback_khz)
    local khz = property("F22_ILS_KHZ")
    if not M.ils_khz_valid(khz) then return fallback_khz end
    return khz
end

function M.tacan()
    local channel = property("F22_TCN_CHANNEL")
    local band = property("F22_TCN_BAND")
    local mode = property("F22_TCN_MODE")
    -- A malformed/incomplete selection must not create a different valid station.
    if not M.tacan_channel_valid(channel) or not integer(band, 0, 1) or not integer(mode, 0, 4) then
        return 1, 0, 2
    end
    return channel, band, mode
end

return M
