-- GPL-3.0-or-later. Display policy only; never changes IFF or fused authority.
local M = {}
local Radar = dofile(LockOn_Options.script_path .. 'Systems/Radar_Display.lua')
function M.affiliation(track, now)
    if not track then return -1 end
    local known = track.affiliation
    local flight_time = track.display_flight_time
    if Radar.finite(now) and Radar.finite(flight_time)
        and now >= flight_time and now - flight_time <= 26 then return 3 end
    local radar = track.observations and track.observations.radar
    local radar_identity = Radar.affiliation(-1, radar, now)
    if radar_identity == 3 then return 3 end
    local dl = track.datalink
    if dl and type(now) == 'number' and type(dl.time) == 'number'
        and now >= dl.time and now - dl.time <= 26 then
        if dl.display_flight and dl.display_affiliation == 1 then return 3 end
        if known ~= 3 and known ~= 1 and known ~= 0
            and (dl.display_affiliation == 1 or dl.display_affiliation == 0) then
            return dl.display_affiliation
        end
    end
    if known == 3 or known == 1 or known == 0 then return known end
    return radar_identity
end
return M
