local DisplayIdentity = dofile(LockOn_Options.script_path .. 'Systems/Tactical_Display_Identity.lua')
-- GPL-3.0-or-later. Defensive display built from radar, RF, IRST and missile-warning tracks.
local Frames = dofile(LockOn_Options.script_path .. "Systems/Gun_Frames.lua")
local Bearings = dofile(LockOn_Options.script_path .. "Systems/RWR_Bearings.lua")
local Geolocation = dofile(LockOn_Options.script_path .. "Systems/EW_Geolocation.lua")
local Datalink = dofile(LockOn_Options.script_path .. "Systems/Datalink_Tracks.lua")
local Proximity = dofile(LockOn_Options.script_path .. "Systems/RWR_Proximity.lua")
local Threat = dofile(LockOn_Options.script_path .. "Systems/Tactical_Threat.lua")
local Motion = dofile(LockOn_Options.script_path .. "Systems/Contact_Motion.lua")
local M = { radius = 0.84 }
local Labels = dofile(LockOn_Options.script_path .. "Systems/RWR_Computer.lua")
local function contact_kind(track)
    if not track then
        return 0
    end
    if track.label == "SAM" or track.label == "EWR" then
        return 2
    end
    if track.label == "AAA" then
        return 3
    end
    local rf = track.observations and track.observations.rf
    if rf and rf.general == 3 then
        return 4
    end
    if track.optical and not (track.observations and track.observations.radar) then
        return 5
    end
    return 1
end

local function finite(v)
    return type(v) == "number" and v == v and math.abs(v) < 1e9
end
local empty_observations = {}
local passive_sources = { "rf", "mws", "irst" }
local function current_own(track, now)
    local observations = track.observations or empty_observations
    for index = 1, #passive_sources do
        local sensor = passive_sources[index]
        if observations[sensor] and not Threat.coast(observations[sensor], sensor, track.signal or 0, now) then
            return true
        end
    end
    return observations.radar and Threat.age(observations.radar, now) <= 6 or false
end

local function flag(value)
    return value and 1 or 0
end

local function publish_sources(put, prefix, track)
    local observations = track and track.observations or empty_observations
    put(prefix .. "OPTICAL", flag(observations.mws))
    put(prefix .. "RF", flag(observations.rf))
    put(prefix .. "RADAR", flag(observations.radar))
    put(prefix .. "IRST", flag(observations.irst))
    put(prefix .. "SOURCES", track and track.mask or 0)
end

local function coast_state(track, now, coast)
    if not track then
        return coast
    end
    if current_own(track, now) then
        return false
    end
    local donor = track.datalink
    if donor then
        return Datalink.coasting(donor, now)
    end
    return coast
end

local function warning_score(source, selected, ir, signal)
    return (source == selected and 100 or 0) + (ir and 20 or 0) + signal * 3
end

local function display_priority(a, b)
    if a.priority ~= b.priority then
        return a.priority > b.priority
    end
    if a.coast ~= b.coast then
        return not a.coast
    end
    if a.age ~= b.age then
        return a.age < b.age
    end
    return a.source < b.source
end

local function publish_motion(put, prefix, track, now, heading, range_m, scaled)
    local radar = track and track.observations and track.observations.radar
    local length, rotation, moving = Motion.radar(radar, now, heading, range_m, M.radius)
    local donor = track and track.datalink
    if not (radar and radar.velocity_valid == true and Motion.current(radar.time, now, Motion.radar_age))
        and donor and donor.observation_known == true and Motion.current(donor.time, now, Datalink.coast)
        and Datalink.position(donor, now) then
        length, rotation, moving = Motion.project(donor.vn, donor.ve, heading, range_m, M.radius)
    end
    local valid = scaled and contact_kind(track) == 1 and moving
    put(prefix .. 'VECTOR_LEN', valid and length or 0)
    put(prefix .. 'VECTOR_ROT', rotation)
    put(prefix .. 'VECTOR_VALID', valid and 1 or 0)
end

function M.new(get, put, sensors)
    local display = {}
    get("F22_DEF_OV_CURRENT") -- MFD-owned independent freshness gate; declare read binding only.
    function display:update(now, tracks, power, critical, selected)
        local frame = Bearings.frame(sensors)
        local valid = power and frame ~= nil and finite(now)
        local heading = valid and -sensors.getHeading() or 0
        local own = valid and Geolocation.position(sensors)
        local range = get("F22_DEF_DISPLAY_RANGE_NM")
        if not finite(range) or range < 1 then
            range = get("F22_RADAR_RANGE_NM")
        end
        local ranged = finite(range) and range >= 1 and range <= 320
        if not ranged then
            range = 40
        end
        local function warning(track)
            local o = track.observations or {}
            local rf, ir = o.rf, o.mws
            local rf_age = rf and finite(rf.time) and math.max(0, now - rf.time) or math.huge
            local ir_age = ir and finite(ir.time) and math.max(0, now - ir.time) or math.huge
            local signal = rf and (rf.signal or track.signal or 1) or 0
            local active_ir = ir_age <= 0.5
            local active_rf = rf_age <= (signal > 1 and 3.5 or 6)
            return active_ir, active_rf and signal or 0, (rf ~= nil or ir ~= nil) and not active_ir and not active_rf
        end
        local visible, projected = {}, {}
        if valid then
            for _, track in ipairs(tracks or {}) do
                if
                    finite(track.az)
                    and finite(track.el)
                    and finite(track.age)
                    and track.age >= 0
                    and math.abs(track.el) <= math.pi / 2 + 0.001
                    and (not critical or select(1, warning(track)) or select(2, warning(track)) > 1)
                then
                    local ce = math.cos(track.el)
                    local w =
                        Frames.world(frame, { ce * math.cos(track.az), math.sin(track.el), ce * math.sin(track.az) })
                    local onboard = finite(track.range) and track.range >= 40
                    local dl = not onboard and own and Datalink.position(track.datalink, now) or nil
                    local dl_range
                    if dl then
                        w = { dl.n - own.n, dl.u - own.u, dl.e - own.e }
                        dl_range = math.sqrt(w[1] ^ 2 + w[2] ^ 2 + w[3] ^ 2)
                        if dl_range >= 1 then
                            for i = 1, 3 do
                                w[i] = w[i] / dl_range
                            end
                        else
                            dl = nil
                            dl_range = nil
                        end
                    end
                    local geo = not onboard and not dl and Geolocation.relative(track.geolocation, now, own) or nil
                    if geo then
                        w = { (geo.n - own.n) / geo.range, (geo.u - own.u) / geo.range, (geo.e - own.e) / geo.range }
                    end
                    local right = -w[1] * math.sin(heading) + w[3] * math.cos(heading)
                    local forward = w[1] * math.cos(heading) + w[3] * math.sin(heading)
                    local horizontal = math.sqrt(right * right + forward * forward)
                    if horizontal >= 1e-6 then
                        local ir, signal, coast = warning(track)
                        projected[track] = {
                            right,
                            forward,
                            horizontal,
                            geo,
                            dl_range,
                            priority = warning_score(track.source, selected, ir, signal),
                            coast = coast_state(track, now, coast),
                            age = track.age,
                            source = track.source,
                        }
                        visible[#visible + 1] = track
                    end
                end
            end
        end
        table.sort(visible, function(a, b)
            return display_priority(projected[a], projected[b])
        end)
        local proximity_count, position_count = 0, 0
        for i = 1, 16 do
            local track = visible[i]
            local p = string.format("F22_DEF_OV_%02d_", i)
            local x, y, rotation, radius, has_range, offscale, estimated = 0, 0, 0, 0, false, false, false
            local relative, link = false, 0
            if track then
                local right, forward, horizontal, geo, dl_range = unpack(projected[track])
                local distance_m = finite(track.range) and track.range >= 40 and track.range or dl_range
                has_range = ranged and distance_m ~= nil
                link = track.datalink and track.datalink.link or 0
                estimated = ranged and not has_range and geo ~= nil
                local rf = track.observations and track.observations.rf
                local proximity = not has_range and not estimated and rf and Proximity.radius(rf.power, M.radius)
                relative = proximity ~= nil and proximity ~= false
                local distance = has_range and distance_m * horizontal / (range * 1852)
                    or estimated and geo.range * horizontal / (range * 1852)
                    or 1
                offscale = (has_range or estimated) and distance > 1
                radius = proximity or M.radius * math.min(1, distance)
                x = radius * right / horizontal
                y = radius * forward / horizontal
                rotation = -math.atan2(right, forward)
                if relative then
                    proximity_count = proximity_count + 1
                end
                if has_range or estimated then
                    position_count = position_count + 1
                end
            end
            put(p .. "X", x)
            put(p .. "Y", y)
            put(p .. "ROT", rotation)
            put(p .. "SOURCE", track and track.source or 0)
            put(p .. "LABEL_CODE", Labels.label_code(track and track.label or "U"))
            put(p .. "KIND", contact_kind(track))
            put(p .. "AFFILIATION", DisplayIdentity.affiliation(track, now))
            put(p .. "IDENTITY_CONFLICT", track and track.identity_conflict and 1 or 0)
            local donor = track and track.datalink
            put(p .. "DATALINK_OBSERVATION_KNOWN", donor and donor.observation_known and 1 or 0)
            put(p .. "DATALINK_RECEIVE_AGE", donor and donor.received and math.max(0, now - donor.received) or 999)
            put(p .. "SELECTED", track and track.source == selected and 1 or 0)
            put(p .. "RANGED", track and has_range and 1 or 0)
            put(p .. "PROXIMITY", relative and 1 or 0)
            put(p .. "DATALINK", link)
            put(p .. "GEO", estimated and 1 or 0)
            put(p .. "OFFSCALE", offscale and 1 or 0)
            publish_motion(put, p, track, now, heading, range * 1852,
                ranged and (has_range or estimated) and not offscale)
            publish_sources(put, p, track)
            local ir, signal, coast = false, 0, false
            if track then
                ir, signal, coast = warning(track)
            end
            put(p .. "SIGNAL", signal)
            put(p .. "MWS_CURRENT", ir and 1 or 0)
            put(p .. "PULSE", Labels.pulse(now, ir and 3 or signal))
            put(p .. "RF_CURRENT", signal > 0 and 1 or 0)
            coast = coast_state(track, now, coast)
            put(p .. "COAST", coast and 1 or 0)
            put(p .. "ALPHA", coast and 0.4 or 1)
            put(p .. "ALERT", (ir or signal >= 3) and 1 or 0)
            put(p .. "VALID", track and 1 or 0)
        end
        put("F22_DEF_OV_RANGE_NM", range)
        put("F22_DEF_OV_RANGE_VALID", ranged and 1 or 0)
        put("F22_DEF_OV_PROXIMITY_COUNT", proximity_count)
        put("F22_DEF_OV_POSITION_COUNT", position_count)
        put("F22_DEF_OV_OVERFLOW", math.max(0, #visible - 16))
        put("F22_DEF_OV_COUNT", math.min(16, #visible))
        put("F22_DEF_OV_TIME", finite(now) and now or 0)
        put("F22_DEF_OV_VALID", valid and 1 or 0)
    end
    display:update(0, {}, false, false, nil)
    return display
end
return M
