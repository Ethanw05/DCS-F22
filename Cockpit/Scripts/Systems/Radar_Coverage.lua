-- GPL-3.0-or-later. Search-volume presentation geometry for the tactical scope.
-- Pure functions; Radar_System supplies the commanded volume.
local M = { points = 27, arc_points = 25, nose = .07 }
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)
local function clamp(v, low, high) return math.max(low, math.min(high, v)) end
-- Closed outline of the searched sector on a heading-up scope: both azimuth
-- limits run from the ownship nose out to an arc at the searched range.
-- center/half are radians (right positive); fraction = searched/displayed range.
-- Returns M.points {x, y} pairs written into `into`.
function M.outline(center, half, fraction, layout, into)
    if not finite(center) or not finite(half) or not finite(fraction) then return false end
    half = clamp(half, math.rad(1), math.rad(89))
    local outer = math.max(M.nose + .1, layout.radius * clamp(fraction, 0, 1))
    local index = 0
    local function point(x, y)
        index = index + 1
        local p = into[index] or {}
        p[1], p[2] = x, y
        into[index] = p
    end
    point(0, layout.origin_y + M.nose)
    for i = 0, M.arc_points - 1 do
        local angle = center - half + 2 * half * i / (M.arc_points - 1)
        point(outer * math.sin(angle), layout.origin_y + outer * math.cos(angle))
    end
    point(0, layout.origin_y + M.nose)
    return true
end
-- Highest and lowest altitude (thousands of feet MSL) inside the commanded
-- elevation coverage at a slant range. Elevations are local-level radians.
function M.altitudes(own_altitude_m, range_m, center, half)
    if not finite(own_altitude_m) or not finite(range_m) or range_m <= 0
        or not finite(center) or not finite(half) or half < 0 then return end
    local function kft(elevation)
        elevation = clamp(elevation, -math.pi / 2, math.pi / 2)
        return clamp((own_altitude_m + range_m * math.sin(elevation)) * 3.280839895 / 1000, 0, 99)
    end
    return math.floor(kft(center + half) + .5), math.floor(kft(center - half) + .5)
end
return M
