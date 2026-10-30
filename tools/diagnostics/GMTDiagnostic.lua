-- GPL-3.0-or-later. Opt-in diagnostic uses the existing live radar case.
-- No aircraft state setters or alternate sensor/track implementation.
local radar = dofile(lfs.writedir() .. "Scripts/F22ConvoyTest/AllRadarCases.lua")
local M = { fields = {}, cases = {} }
local seen = {}
local function fields(prefix, names)
    for name in names:gmatch("%S+") do
        local key = prefix .. name
        if not seen[key] then
            seen[key] = true
            M.fields[#M.fields + 1] = key
        end
    end
end
for _, field in ipairs(radar.fields) do fields("", field) end
for _, id in ipairs({"radar.gmt_convoy_lifecycle", "radar.gmt_slow_track_lifecycle"}) do
    for _, case in ipairs(radar.cases) do
        if case.id == id then M.cases[#M.cases + 1] = case end
    end
end
assert(#M.cases == 2, "GMT diagnostic cases unavailable")
for index, case in ipairs(M.cases) do
    local start, step = case.start, case.step
    if index == 1 then
        case.start = function(ctx, sample)
            start(ctx, sample)
            ctx.data.maximum_contacts = 64
        end
    else
        case.start = function(ctx)
            -- A separate, unused client aircraft restores flight geometry. The
            -- host waits for initialization and captures altitude hold.
            ctx.transition("gmt_slow")
            ctx.data.restarting = true
        end
        case.step = function(ctx, sample, elapsed)
            if ctx.data.restarting then
                ctx.data.restarting = false
                start(ctx, sample)
                ctx.data.maximum_contacts = 64
                return
            end
            return step(ctx, sample, elapsed)
        end
    end
end
fields("F22_AG_GMT_", "CANDIDATES GROUND_CANDIDATES TRUNCATED TERRAIN_REJECTS "
    .. "OBJECT_REJECTS SPEED_REJECTS MOTION_UNAVAILABLE SLOW_REJECTS FAST_REJECTS "
    .. "MOTION_SAMPLES MIN_SPEED_KT MAX_SPEED_KT ASSOCIATION_REJECTS RCS_REJECTS ACTIVITY_DT")
fields("F22_AG_NATIVE_TRACK_", "MEMORY TYPE N U E VN VU VE ACQUIRING POSITION_SIGMA_M "
    .. "VELOCITY_SIGMA_MPS VELOCITY_VALID FILTER_VALID")
fields("F22_AG_", "TRACK_REQUEST_ACTIVE TRACK_REQUEST_ID TRACK_REQUEST_SEQUENCE "
    .. "TRACK_REQUEST_NORTH TRACK_REQUEST_ALTITUDE TRACK_REQUEST_EAST "
    .. "SOLUTION_VALID RELEASE_INHIBIT_REASON GUIDANCE_CACHE_VALID")
fields("", "HUD_MODE MASTER_ARM F22_AP_ACTIVE F22_AP_ROLL_MODE F22_AP_PITCH_MODE")
for i = 1, 64 do
    fields("F22_AG_GMT_" .. i .. "_", "ID TIME ASSOCIATION_VALID N E VN VE")
    fields("F22_AG_GMT_DISPLAY_" .. i .. "_", "VALID ALPHA X Y")
end
return M
