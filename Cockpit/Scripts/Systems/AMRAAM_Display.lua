-- Hornet-inspired presentation of the mod's existing DCS weapon estimates.
-- The lead cue assumes constant target velocity; it is not the F-22 ASE solver.
local M = {}
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e9
end

local function prediction(get, now, id)
    local age = now - get("F22_TOF_TIME")
    local seconds = get("F22_TOF_SECONDS")
    local source = get("F22_TOF_SOURCE")
    return get("F22_TOF_NATIVE_VALID") == 1
        and get("F22_TOF_TARGET_ID") == id
        and get("F22_TOF_TYPE") == get("F22_WEAPON_TYPE4")
        and (source == 1 or source == 2)
        and finite(age) and age >= 0 and age <= 0.35
        and finite(seconds) and seconds > 0 and seconds <= 1000
        and seconds or nil
end

local function steering(put, track, pose, seconds, display)
    local point = {
        north = track.position[1] + track.velocity[1] * seconds,
        altitude = track.position[2] + track.velocity[2] * seconds,
        east = track.position[3] + track.velocity[3] * seconds,
    }
    local _, az, el = display.body_observation(point, pose, 0)
    if not finite(az) or not finite(el) then return end
    -- Display gain only: this estimate never changes launch permission or SHOOT.
    -- Radial saturation keeps the marker away from the existing range scale.
    local x, y = az / math.rad(30) * 0.17, el / math.rad(30) * 0.17
    local radius = math.sqrt(x * x + y * y)
    local gain = radius > 0.185 and 0.185 / radius or 1
    put("F22_AAM_STEER_X", x * gain)
    put("F22_AAM_STEER_Y", y * gain)
    put("F22_AAM_STEER_VALID", 1)
    put("F22_AAM_STEER_INSIDE", radius <= 0.17 and 1 or 0)
end

function M.update(get, put, now, track, pose, display)
    for _, field in ipairs({ "VISIBLE", "PRE_VALID", "PRE_ACT_VALID", "STEER_VALID", "STEER_INSIDE",
        "ASPECT_VALID", "SHOOT_BLINK" }) do
        put("F22_AAM_" .. field, 0)
    end
    if get("HUD_MODE") ~= 2 or get("F22_MRM_VISUAL") == 1
        or get("F22_FC_TARGET_VALID") ~= 1 or not track then return end
    put("F22_AAM_VISIBLE", get("F22_FC_DLZ_VALID"))
    local seconds = prediction(get, now, track.id)
    if seconds then
        put("F22_AAM_PRE_VALID", 1)
        put("F22_AAM_PRE_TOF", seconds)
        local act = get("F22_TOF_ACT_SECONDS")
        local valid = get("F22_TOF_ACT_VALID") == 1 and finite(act) and act >= 0 and act <= seconds
        put("F22_AAM_PRE_ACT_VALID", valid and 1 or 0)
        put("F22_AAM_PRE_ACT", valid and act or 0)
        steering(put, track, pose, seconds, display)
    end
    local vn, ve = track.velocity[1], track.velocity[3]
    local dn, de = track.position[1] - pose.north, track.position[3] - pose.east
    if vn * vn + ve * ve > 1 and dn * dn + de * de > 1 then
        put("F22_AAM_ASPECT_VALID", 1)
        put("F22_AAM_ASPECT_ANGLE", -(math.atan2(ve, vn) - math.atan2(-de, -dn)))
    end
    local shoot = get("F22_FC_SHOOT") == 1
    put("F22_AAM_SHOOT_BLINK", shoot and (get("F22_FC_TURN_WINDOW") ~= 1 or now % 0.5 < 0.25) and 1 or 0)
end

return M
