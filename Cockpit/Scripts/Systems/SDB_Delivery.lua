-- GPL-3.0-or-later. Estimated simulator SDB launch envelope, not aircraft data.
-- The native bomb_jdam scheme flies the weapon. This module only gates the
-- pilot's AUTO release cue; it never steers a weapon or supplies a target.
local M = {}
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end

function M.guided(own, target, vn, vu, ve)
    if type(own) ~= "table" or type(target) ~= "table" then
        return
    end
    for _, point in ipairs({ own, target }) do
        for _, axis in ipairs({ "n", "u", "e" }) do
            if not finite(point[axis]) then
                return
            end
        end
    end
    if not finite(vn) or not finite(vu) or not finite(ve) then
        return
    end
    local speed = math.sqrt(vn * vn + ve * ve)
    if speed < 1 then
        return
    end
    local height = own.u - target.u
    local dn, de = target.n - own.n, target.e - own.e
    local range = math.sqrt(dn * dn + de * de)
    local forward = (dn * vn + de * ve) / speed
    local cross = (dn * ve - de * vn) / speed
    -- Deliberately conservative game approximation: 6:1 energy-height reach,
    -- a 40 NM cap and a forward +/-30 degree sector. These are NOT launch
    -- tables recovered from an aircraft, nor proof of the community FM's range.
    local energy_height = math.max(0, height + speed * speed / (2 * 9.80665))
    local maximum = math.min(74080, energy_height * 6)
    local minimum = math.max(1000, speed * 4)
    local reason = 0
    if height < 400 or height > 15000 then
        reason = 2
    elseif speed < 150 or speed > 360 or math.abs(vu) > speed * 0.3 then
        reason = 3
    elseif forward <= 0 or math.abs(cross) > forward * math.tan(math.rad(30)) then
        reason = 4
    elseif range < minimum or range > maximum then
        reason = 5
    end
    return {
        ready = reason == 0,
        reason = reason,
        minimum = minimum,
        maximum = maximum,
        range = range,
        along = range - maximum,
        cross = cross,
        seconds = (range - maximum) / speed,
        estimated = true,
    }
end
return M
