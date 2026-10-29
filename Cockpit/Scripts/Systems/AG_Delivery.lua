-- GPL-3.0-or-later. Delivery geometry from the selected native ballistic result.
local M = {}
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e8
end

function M.release(impact, target, north_velocity_mps, east_velocity_mps, fall_time_s)
    for _, value in ipairs({
        impact.n,
        impact.e,
        target.n,
        target.e,
        north_velocity_mps,
        east_velocity_mps,
        fall_time_s,
    }) do
        if not finite(value) then
            return
        end
    end
    local speed = math.sqrt(north_velocity_mps * north_velocity_mps + east_velocity_mps * east_velocity_mps)
    if speed < 30 or fall_time_s < 1 then
        return
    end
    local north_error_m, east_error_m = target.n - impact.n, target.e - impact.e
    local along = (north_error_m * north_velocity_mps + east_error_m * east_velocity_mps) / speed
    local cross = (north_error_m * east_velocity_mps - east_error_m * north_velocity_mps) / speed
    return {
        seconds = along / speed,
        along = along,
        cross = cross,
        ready = math.abs(cross) <= 40 and along >= -speed * 0.15 and along <= speed * 0.05,
    }
end
-- Estimated JDAM release envelope around the native ballistic impact.
-- The correction ellipse is a gameplay approximation, not an aircraft launch table.
function M.guided(ownship, impact, target, north_velocity_mps, vertical_velocity_mps, east_velocity_mps, fall_time_s)
    for _, value in ipairs({
        ownship.n,
        ownship.u,
        ownship.e,
        impact.n,
        impact.e,
        target.n,
        target.u,
        target.e,
        north_velocity_mps,
        vertical_velocity_mps,
        east_velocity_mps,
        fall_time_s,
    }) do
        if not finite(value) then
            return
        end
    end
    local speed = math.sqrt(north_velocity_mps * north_velocity_mps + east_velocity_mps * east_velocity_mps)
    local height = ownship.u - target.u
    if speed < 1 then
        return
    end
    local impact_north_m, impact_east_m = impact.n - ownship.n, impact.e - ownship.e
    local reach = math.sqrt(impact_north_m * impact_north_m + impact_east_m * impact_east_m)
    local target_north_m, target_east_m = target.n - ownship.n, target.e - ownship.e
    local range = math.sqrt(target_north_m * target_north_m + target_east_m * target_east_m)
    local along = ((target.n - impact.n) * north_velocity_mps + (target.e - impact.e) * east_velocity_mps) / speed
    local cross = ((target.n - impact.n) * east_velocity_mps - (target.e - impact.e) * north_velocity_mps) / speed
    local correction = math.max(250, reach * 0.3)
    local maximum = math.min(24140, reach + correction) -- public USAF nominal 15-mile cap
    local minimum = math.max(500, reach - correction)
    local ellipse = (along / correction) ^ 2 + (cross / math.max(150, reach * 0.2)) ^ 2
    local reason
    if height < 300 or height > 13716 then
        reason = 2
    elseif speed < 100 or speed > 360 or math.abs(vertical_velocity_mps) > speed * 0.7 then
        reason = 3
    elseif target_north_m * north_velocity_mps + target_east_m * east_velocity_mps <= 0 then
        reason = 4
    elseif range < minimum or range > maximum or ellipse > 1 or fall_time_s < 3 or fall_time_s > 120 then
        reason = 5
    else
        reason = 0
    end
    return {
        ready = reason == 0,
        reason = reason,
        minimum = minimum,
        maximum = maximum,
        range = range,
        along = along,
        cross = cross,
        seconds = along / speed,
        estimated = true,
    }
end

local function terrain_intersection(points, height)
    local previous, previous_clearance
    for i, point in ipairs(points) do
        local ok, terrain_altitude_m = pcall(height, point.n, point.e)
        if not ok or not finite(terrain_altitude_m) then
            return
        end
        local clearance = point.u - terrain_altitude_m
        if previous and previous_clearance > 0 and clearance <= 0 then
            local lower, upper = 0, 1
            for _ = 1, 14 do
                local fraction = (lower + upper) / 2
                local north_m, altitude_m, east_m =
                    previous.n + (point.n - previous.n) * fraction,
                    previous.u + (point.u - previous.u) * fraction,
                    previous.e + (point.e - previous.e) * fraction
                local valid, terrain_height_m = pcall(height, north_m, east_m)
                if not valid or not finite(terrain_height_m) then
                    return
                end
                if altitude_m > terrain_height_m then
                    lower = fraction
                else
                    upper = fraction
                end
            end
            local fraction = (lower + upper) / 2
            return {
                n = previous.n + (point.n - previous.n) * fraction,
                u = previous.u + (point.u - previous.u) * fraction,
                e = previous.e + (point.e - previous.e) * fraction,
                t = (previous.t or (i - 2) * 0.05)
                    + ((point.t or (i - 1) * 0.05) - (previous.t or (i - 2) * 0.05)) * fraction,
            }
        end
        previous = point
        previous_clearance = clearance
    end
end

function M.ground(points, height)
    -- Sample between trajectory points so a narrow ridge cannot be skipped.
    -- Limit subdivisions per segment and for the complete trajectory.
    local samples = {}
    local sample_count = 0
    for i, point in ipairs(points) do
        if not finite(point.n) or not finite(point.u) or not finite(point.e) then
            return
        end
        if i > 1 then
            local previous = points[i - 1]
            local segments =
                math.max(1, math.ceil(math.sqrt((point.n - previous.n) ^ 2 + (point.e - previous.e) ^ 2) / 50))
            if segments > 256 or sample_count + segments > 2048 then
                return
            end
            for j = 1, segments - 1 do
                local fraction = j / segments
                samples[#samples + 1] = {
                    n = previous.n + (point.n - previous.n) * fraction,
                    u = previous.u + (point.u - previous.u) * fraction,
                    e = previous.e + (point.e - previous.e) * fraction,
                    t = (previous.t or (i - 2) * 0.05)
                        + ((point.t or (i - 1) * 0.05) - (previous.t or (i - 2) * 0.05)) * fraction,
                }
            end
            sample_count = sample_count + segments
        end
        samples[#samples + 1] = { n = point.n, u = point.u, e = point.e, t = point.t or (i - 1) * 0.05 }
    end
    return terrain_intersection(samples, height)
end
return M
