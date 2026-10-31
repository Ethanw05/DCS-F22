-- GPL-3.0-or-later. Display policy only; never changes IFF or fused authority.
local M = {}
local Radar = dofile(LockOn_Options.script_path .. 'Systems/Radar_Display.lua')
function M.affiliation(track, now)
    if not track then return -1 end
    local known = track.affiliation
    if known == 3 or known == 1 or known == 0 then return known end
    local radar = track.observations and track.observations.radar
    return Radar.affiliation(-1, radar, now)
end
return M
