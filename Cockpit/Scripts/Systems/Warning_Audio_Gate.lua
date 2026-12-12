-- A voice priority is a bounded playback lease, never a permanent mute.
local M = { maximum_lease = 4 }
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)

-- Returns readable, playing. Lua treats numeric zero as true, so normalize
-- both native return forms; any other result is an unreadable status.
function M.status(sound)
    local ok, value = pcall(function()
        return sound:is_playing()
    end)
    if ok and (type(value) == "boolean" or value == 0 or value == 1) then
        return true, value == true or value == 1
    end
    return false, false
end

function M.playing(sound)
    local _, playing = M.status(sound)
    return playing
end

function M.priority(get, now)
    local priority, deadline = get("F22_PILOT_AUDIO_PRIORITY"), get("F22_PILOT_AUDIO_UNTIL")
    if not finite(now) or not finite(deadline) or deadline <= now or deadline - now > M.maximum_lease then
        return 0
    end
    return (priority == 1 or priority == 3) and priority or 0
end

function M.mws(get, now)
    local deadline = get("F22_MWS_AUDIO_UNTIL")
    local priority = get("F22_MWS_AUDIO_PRIORITY")
    return finite(now)
        and finite(deadline)
        and finite(priority)
        and priority > 0.5
        and deadline > now
        and deadline - now <= M.maximum_lease
end
return M
