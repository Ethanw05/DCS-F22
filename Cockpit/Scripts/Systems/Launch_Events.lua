-- GPL-3.0-or-later. Read committed native shot observations.
local M = {}
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e12)
local function integer(value, lower, upper)
    return finite(value) and value >= lower and value <= upper and value % 1 == 0
end

function M.header(get, now, expected)
    local sequence = get("F22_LAUNCH_FRAME_SEQUENCE")
    local time = get("F22_LAUNCH_FRAME_TIME")
    if finite(now) and integer(sequence, 2, 8589934590) and sequence % 2 == 0
        and (not expected or sequence == expected)
        and get("F22_LAUNCH_FRAME_SCHEMA") == 1 and get("F22_LAUNCH_EVENTS_READY") == 1
        and finite(time) and time >= 0 and now - time >= -.05 and now - time <= .35
        and get("F22_LAUNCH_FRAME_SEQUENCE") == sequence then
        return sequence
    end
end

local rows = {}
for i = 1, 16 do rows[i] = string.format("F22_SHOT_%02d_", i) end
local fields = { "ID", "STATION", "MODE", "TYPE", "TIME", "TARGET", "VISUAL",
    "LIFETIME", "ESTIMATE_TIME", "TOF_VALID", "TOF", "TOF_SOURCE", "ACT_VALID", "ACT",
    "ALIVE", "STATE_SOURCE", "ACTIVE_VALID", "ACTIVE", "SEEKER_ACQUIRED_EVER",
    "CURRENT_LOCK_VALID", "SEEKER_VALID", "SEEKER_TRACK" }

function M.read(get, now)
    local frame = M.header(get, now)
    if not frame then return end
    local newest = get("F22_LAUNCH_SEQUENCE")
    if not integer(newest, 0, 4294967295) then return end
    local result = { frame = frame, newest = newest, events = {}, by_sequence = {} }
    for _, prefix in ipairs(rows) do
        local sequence = get(prefix .. "SEQUENCE")
        if not integer(sequence, 0, newest) then return end
        if sequence > 0 and newest - sequence < #rows then
            if result.by_sequence[sequence] then return end
            local event = { SEQUENCE = sequence }
            for _, field in ipairs(fields) do
                local value = get(prefix .. field)
                if not finite(value) then return end
                event[field] = value
            end
            if not integer(event.ID, 1, 4294967295) or not integer(event.STATION, 0, 10)
                or not integer(event.MODE, 1, 10) or not integer(event.TARGET, 0, 4294967295)
                or event.TIME < 0 or event.TIME - now > .05 then return end
            result.events[#result.events + 1] = event
            result.by_sequence[sequence] = event
        end
    end
    if not M.header(get, now, frame) then return end
    table.sort(result.events, function(a, b) return a.SEQUENCE < b.SEQUENCE end)
    return result
end
return M
