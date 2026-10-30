-- GPL-3.0-or-later. Existing weapons case with read-only release diagnostics.
local weapons = dofile(lfs.writedir() .. "Scripts/F22ConvoyTest/AllWeaponsCases.lua")
local M = { fields = weapons.fields, cases = { weapons.cases[1] } }
assert(M.cases[1].id == "weapons.gbu39_gmt_release", "SDB case unavailable")
local original_start = M.cases[1].start
M.cases[1].start = function(ctx, sample)
    original_start(ctx, sample)
    ctx.data.pilot.track_duration = 5 -- Release diagnosis; GMT endurance has its own case.
    ctx.data.pilot.altitude_hold_captured = true -- AllSystemsHost already captured BALT.
    ctx.data.pilot.release_quantity = 8 -- Verify depletion and transfer across both racks.
end
local seen = {}
for _, name in ipairs(M.fields) do seen[name] = true end
local function fields(prefix, names)
    for name in names:gmatch("%S+") do
        local key = prefix .. name
        if not seen[key] then M.fields[#M.fields + 1] = key; seen[key] = true end
    end
end
fields("F22_PAYLOAD_ATTEMPT_", "SEQUENCE STATION SUB MODE TYPE ARMED REASON ID TIME")
fields("F22_AG_", "AUTO_RELEASE LAR_REASON LAR_RANGE_M LAR_MIN_M LAR_MAX_M RELEASE_CONSENT "
    .. "GUIDANCE_BACKEND_READY GUIDANCE_CACHE_TIME GUIDANCE_CACHE_SOLUTION_SEQUENCE SOLUTION_SEQUENCE")
fields("F22_SMS_", "RELEASE_PENDING STATUS STATUS_TEXT STATION_LOAD")
fields("", "BAY_C_ARG F22_LAUNCH_SEQUENCE")
return M
