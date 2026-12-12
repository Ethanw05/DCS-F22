-- GPL-3.0-or-later. Presentation of DCS's native receiver proximity value.
-- CockpitBase avRWR::getSignalStreigth (0x1802FBA50) returns
-- 1 - distance / effective detection range. avSimpleRWR exports it as POWER.
-- This is relative proximity; the emitter/mode-dependent denominator is not NM.
local M = {}
-- The RWR presentation table (scope radius, proximity floor, bearing-only
-- signal radii, attention pulse) is owned by EFM/source/TacticalTypes.h
-- (Tactical::RwrPresentation) and published once per parameter context by
-- NativeTactical as F22_RWR_PRESENTATION_*. The fallback is the same table,
-- used only until the native side has published (cockpit devices start
-- before the flight model's first update) or when the DLL is not running.
local fallback = {
    scope_radius = .84,
    proximity_floor = .14,
    signal_radius = { .78, .53, .28 },
    lock_period = 1,
    launch_period = .5,
    pulse_duty = .6,
}
local native
local function number(name)
    local value = get_param_handle(name):get()
    if type(value) == 'number' and value == value and value > 0 and value <= 10 then
        return value
    end
end
local function read_native()
    if type(get_param_handle) ~= 'function' or number('F22_RWR_PRESENTATION_SCHEMA') ~= 1 then
        return
    end
    local t = {
        scope_radius = number('F22_RWR_PRESENTATION_SCOPE_RADIUS'),
        proximity_floor = number('F22_RWR_PRESENTATION_PROXIMITY_FLOOR'),
        signal_radius = {
            number('F22_RWR_PRESENTATION_SIGNAL_RADIUS_1'),
            number('F22_RWR_PRESENTATION_SIGNAL_RADIUS_2'),
            number('F22_RWR_PRESENTATION_SIGNAL_RADIUS_3'),
        },
        lock_period = number('F22_RWR_PRESENTATION_LOCK_PERIOD'),
        launch_period = number('F22_RWR_PRESENTATION_LAUNCH_PERIOD'),
        pulse_duty = number('F22_RWR_PRESENTATION_PULSE_DUTY'),
    }
    for _, key in ipairs({ 'scope_radius', 'proximity_floor', 'lock_period', 'launch_period', 'pulse_duty' }) do
        if not t[key] then return end
    end
    for i = 1, 3 do
        if not t.signal_radius[i] then return end
    end
    return t
end
function M.presentation()
    if not native then
        native = read_native()
    end
    return native or fallback
end
function M.valid(power)
    return type(power)=='number' and power==power and power>=0 and power<=1
end
function M.radius(power)
    if not M.valid(power) then return end
    local p = M.presentation()
    return p.scope_radius*math.max(p.proximity_floor,1-power)
end
-- Bearing-only radius by native SIGNAL (1 search, 2 lock, 3 launch).
function M.signal_radius(signal)
    return M.presentation().signal_radius[signal]
end
-- Pilot-requested mod attention cues: 1 Hz lock, 2 Hz launch/optical warning.
-- These rates are display policies, not recovered Hornet or ALR-94 timings.
function M.pulse(now, signal)
    if signal < 2 then return 1 end
    if type(now) ~= 'number' or now ~= now or math.abs(now) >= 1e12 then return 0 end
    local p = M.presentation()
    local period = signal == 2 and p.lock_period or p.launch_period
    return now % period < period * p.pulse_duty and 1 or 0
end
return M
