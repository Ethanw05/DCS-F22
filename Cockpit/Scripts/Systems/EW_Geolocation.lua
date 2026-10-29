-- GPL-3.0-or-later. Conditional stationary-ground RF location estimate.
-- Own bearing-only model, with a separately qualified terrain-intersection fallback.
local Terrain = dofile(LockOn_Options.script_path .. "Systems/EW_Terrain_Geolocation.lua")
local M = {
    window = 45,
    max_samples = 32,
    sample_interval = 1.5,
    max_tracks = 16,
    min_samples = 5,
    min_span = 8,
    min_baseline = 1000,
    min_cross_baseline = 100,
    min_parallax = math.rad(5),
    max_rms = math.rad(0.6),
    max_error = math.rad(1.5),
    assumed_angle_error = math.rad(1),
    ground_motion_allowance = 30,
    max_radius = 10000,
    max_relative_radius = 0.5,
    max_range = 300000,
    lifetime = 6,
}
local function finite(x)
    return type(x) == "number" and x == x and math.abs(x) < 1e9
end

local function clamp(x, a, b)
    return math.max(a, math.min(b, x))
end

local function distance(a, b)
    return math.sqrt((a.n - b.n) ^ 2 + (a.u - b.u) ^ 2 + (a.e - b.e) ^ 2)
end

local function valid(p)
    return type(p) == "table" and finite(p.time) and finite(p.n) and finite(p.u) and finite(p.e)
end

function M.position(sensors)
    if not sensors then
        return
    end
    local ok, n, u, e = pcall(function()
        return sensors.getSelfCoordinates()
    end)
    if ok and finite(n) and finite(u) and finite(e) then
        return { n = n, u = u, e = e }
    end
end
-- A fresh RF report must not refresh the timestamp of an older position fix.
function M.current(fix, now)
    if type(fix) == "table" and fix.method == 2 then
        return Terrain.current(fix, now)
    end
    if
        not valid(fix)
        or not finite(now)
        or now - fix.time < -0.01
        or now - fix.time > M.lifetime
        or not finite(fix.radius)
        or fix.radius <= 0
        or fix.radius > M.max_radius
        or not finite(fix.samples)
        or fix.samples < M.min_samples
        or fix.samples > M.max_samples
        or fix.samples % 1 ~= 0
        or not finite(fix.span)
        or fix.span < M.min_span
        or fix.span > M.window + 0.01
        or not finite(fix.residual)
        or fix.residual < 0
        or fix.residual > M.max_rms
    then
        return
    end
    local out = {}
    for k, v in pairs(fix) do
        out[k] = v
    end
    out.age = math.max(0, now - fix.time)
    out.radius = fix.radius + M.ground_motion_allowance * out.age
    if out.radius > M.max_radius then
        return
    end
    return out
end

function M.relative(fix, now, position)
    local current_fix = M.current(fix, now)
    if
        not current_fix
        or not position
        or not finite(position.n)
        or not finite(position.u)
        or not finite(position.e)
    then
        return
    end
    local n, u, e = current_fix.n - position.n, current_fix.u - position.u, current_fix.e - position.e
    current_fix.range = math.sqrt(n * n + u * u + e * e)
    current_fix.horizontal = math.sqrt(n * n + e * e)
    if
        current_fix.range < 500
        or current_fix.range > M.max_range
        or current_fix.radius > current_fix.range * M.max_relative_radius
    then
        return
    end
    current_fix.bearing = math.atan2(e, n)
    current_fix.elevation = math.atan2(u, current_fix.horizontal)
    return current_fix
end

local function state(reason)
    if reason == "samples" or reason == "span" then
        return 1
    end -- collecting
    if reason == "maneuver" or reason == "baseline" then
        return 2
    end -- need ownship baseline
    return 3 -- geometry, parallax, residual or uncertainty inhibits a fix
end
-- Sum squared perpendicular distances to observed 3-D LOS rays, translated
-- around the newest observer position for numerical conditioning.
function M.solve(samples)
    local count = #samples
    if count < M.min_samples then
        return nil, "samples"
    end
    for i, sample in ipairs(samples) do
        if not valid(sample) or type(sample.direction) ~= "table" then
            return nil, "invalid"
        end
        local x, y, z = unpack(sample.direction)
        if not finite(x) or not finite(y) or not finite(z) or math.abs(x * x + y * y + z * z - 1) > 0.001 then
            return nil, "invalid"
        end
        if i > 1 and sample.time <= samples[i - 1].time then
            return nil, "invalid"
        end
    end
    local oldest_sample, newest_sample = samples[1], samples[count]
    if newest_sample.time - oldest_sample.time < M.min_span then
        return nil, "span"
    end
    if count > M.max_samples or newest_sample.time - oldest_sample.time > M.window + 0.01 then
        return nil, "invalid"
    end
    local baseline = distance(oldest_sample, newest_sample)
    if baseline < M.min_baseline then
        return nil, "baseline"
    end
    local dn, de = newest_sample.n - oldest_sample.n, newest_sample.e - oldest_sample.e
    local horizontal = math.sqrt(dn * dn + de * de)
    if horizontal < 1 then
        return nil, "baseline"
    end
    local cross_track_baseline, parallax = 0, 0
    -- Upper triangle of the symmetric least-squares matrix in north/up/east axes.
    local matrix_nn, matrix_nu, matrix_ne, matrix_uu, matrix_ue, matrix_ee = 0, 0, 0, 0, 0, 0
    local rhs_north, rhs_up, rhs_east = 0, 0, 0
    for _, sample in ipairs(samples) do
        if not valid(sample) or not sample.direction then
            return nil, "invalid"
        end
        local x, y, z = unpack(sample.direction)
        if not finite(x) or not finite(y) or not finite(z) or math.abs(x * x + y * y + z * z - 1) > 0.001 then
            return nil, "invalid"
        end
        local cross_track_offset = math.abs((sample.n - oldest_sample.n) * de - (sample.e - oldest_sample.e) * dn)
            / horizontal
        cross_track_baseline = math.max(cross_track_baseline, cross_track_offset)
        local dot = x * newest_sample.direction[1] + y * newest_sample.direction[2] + z * newest_sample.direction[3]
        parallax = math.max(parallax, math.acos(clamp(dot, -1, 1)))
        local projection_nn, projection_nu, projection_ne, projection_uu, projection_ue, projection_ee =
            1 - x * x, -x * y, -x * z, 1 - y * y, -y * z, 1 - z * z
        local north_offset, up_offset, east_offset =
            sample.n - newest_sample.n, sample.u - newest_sample.u, sample.e - newest_sample.e
        matrix_nn, matrix_nu, matrix_ne, matrix_uu, matrix_ue, matrix_ee =
            matrix_nn + projection_nn,
            matrix_nu + projection_nu,
            matrix_ne + projection_ne,
            matrix_uu + projection_uu,
            matrix_ue + projection_ue,
            matrix_ee + projection_ee
        rhs_north, rhs_up, rhs_east =
            rhs_north + projection_nn * north_offset + projection_nu * up_offset + projection_ne * east_offset,
            rhs_up + projection_nu * north_offset + projection_uu * up_offset + projection_ue * east_offset,
            rhs_east + projection_ne * north_offset + projection_ue * up_offset + projection_ee * east_offset
    end
    -- Ownship motion along a straight line cannot distinguish important
    -- moving-emitter ambiguities. Attitude changes alone create no baseline.
    if cross_track_baseline < M.min_cross_baseline then
        return nil, "maneuver"
    end
    if parallax < M.min_parallax then
        return nil, "parallax"
    end
    local determinant = matrix_nn * (matrix_uu * matrix_ee - matrix_ue * matrix_ue)
        - matrix_nu * (matrix_nu * matrix_ee - matrix_ne * matrix_ue)
        + matrix_ne * (matrix_nu * matrix_ue - matrix_ne * matrix_uu)
    if determinant <= 1e-9 then
        return nil, "geometry"
    end
    local inverse_nn, inverse_nu, inverse_ne, inverse_uu, inverse_ue, inverse_ee =
        (matrix_uu * matrix_ee - matrix_ue * matrix_ue) / determinant,
        (matrix_ne * matrix_ue - matrix_nu * matrix_ee) / determinant,
        (matrix_nu * matrix_ue - matrix_ne * matrix_uu) / determinant,
        (matrix_nn * matrix_ee - matrix_ne * matrix_ne) / determinant,
        (matrix_nu * matrix_ne - matrix_nn * matrix_ue) / determinant,
        (matrix_nn * matrix_uu - matrix_nu * matrix_nu) / determinant
    local fix = {
        n = newest_sample.n + inverse_nn * rhs_north + inverse_nu * rhs_up + inverse_ne * rhs_east,
        u = newest_sample.u + inverse_nu * rhs_north + inverse_uu * rhs_up + inverse_ue * rhs_east,
        e = newest_sample.e + inverse_ne * rhs_north + inverse_ue * rhs_up + inverse_ee * rhs_east,
        time = newest_sample.time,
        samples = count,
        span = newest_sample.time - oldest_sample.time,
    }
    if not valid(fix) then
        return nil, "geometry"
    end
    local squared_error, max_range = 0, 0
    for _, sample in ipairs(samples) do
        local n, u, e = fix.n - sample.n, fix.u - sample.u, fix.e - sample.e
        local r = math.sqrt(n * n + u * u + e * e)
        if r < 500 or r > M.max_range then
            return nil, "range"
        end
        local dot = (n * sample.direction[1] + u * sample.direction[2] + e * sample.direction[3]) / r
        if dot <= 0 then
            return nil, "behind"
        end
        local error = math.acos(clamp(dot, -1, 1))
        if error > M.max_error then
            return nil, "inconsistent"
        end
        squared_error = squared_error + error * error
        max_range = math.max(max_range, r)
    end
    fix.residual = math.sqrt(squared_error / count)
    if fix.residual > M.max_rms then
        return nil, "inconsistent"
    end
    local norm = math.max(
        math.abs(inverse_nn) + math.abs(inverse_nu) + math.abs(inverse_ne),
        math.abs(inverse_nu) + math.abs(inverse_uu) + math.abs(inverse_ue),
        math.abs(inverse_ne) + math.abs(inverse_ue) + math.abs(inverse_ee)
    )
    -- Estimated error radius, including possible emitter motion during collection.
    -- This is not calibrated ALR-94 covariance or a statistical confidence bound.
    fix.radius = math.max(
        3 * max_range * M.assumed_angle_error * math.sqrt(norm),
        max_range * math.tan(M.assumed_angle_error)
    ) + M.ground_motion_allowance * fix.span
    local r = distance(fix, newest_sample)
    if not finite(fix.radius) or fix.radius > M.max_radius or fix.radius > r * M.max_relative_radius then
        return nil, "uncertainty"
    end
    return fix
end

local function position_at(history, time)
    for i = #history - 1, 1, -1 do
        local before, after = history[i], history[i + 1]
        if time >= before.time and time <= after.time then
            local fraction = (time - before.time) / (after.time - before.time)
            return {
                n = before.n + (after.n - before.n) * fraction,
                u = before.u + (after.u - before.u) * fraction,
                e = before.e + (after.e - before.e) * fraction,
                time = time,
            }
        end
    end
    local last = history[#history]
    if last and math.abs(time - last.time) <= 0.01 then
        return { n = last.n, u = last.u, e = last.e, time = time }
    end
end

function M.new(height)
    local s = { history = {}, tracks = {}, terrain = Terrain.new(height) }
    function s:reset()
        self.history = {}
        self.tracks = {}
        self.clock = nil
        self.terrain:reset()
    end
    function s:update(now, position, contacts, bearings, power)
        for _, c in ipairs(contacts) do
            c.geolocation = nil
            c.geolocation_status = 0
        end
        if
            not power
            or not finite(now)
            or not position
            or not finite(position.n)
            or not finite(position.u)
            or not finite(position.e)
        then
            self:reset()
            return
        end
        if self.clock and (now < self.clock or now - self.clock > 0.25) then
            self:reset()
        end
        local last = self.history[#self.history]
        if last and distance(last, position) > 1200 then
            self:reset()
            last = nil
        end
        self.clock = now
        if last and now == last.time then
            table.remove(self.history)
        end
        self.history[#self.history + 1] = { n = position.n, u = position.u, e = position.e, time = now }
        while #self.history > 2 and now - self.history[2].time > M.window + 1 do
            table.remove(self.history, 1)
        end
        local seen, total = {}, 0
        for _, c in ipairs(contacts) do
            -- Checked common native taxonomy: 2=ground; not aircraft, ship or weapon.
            local received = bearings[c.source]
            if
                c.general == 2
                and c.bearing_compensated
                and received
                and received.world
                and finite(received.stamp)
                and received.stamp <= now + 0.01
                and now - received.stamp <= M.lifetime
                and total < M.max_tracks
            then
                seen[c.source] = true
                total = total + 1
                local t = self.tracks[c.source] or { samples = {}, reason = "samples" }
                self.tracks[c.source] = t
                local latest = t.samples[#t.samples]
                if not t.received or received.stamp > t.received + 1e-4 then
                    local at = position_at(self.history, received.stamp)
                    if at then
                        t.received = received.stamp
                        at.direction = { unpack(received.world) }
                        -- Contradicting fresh evidence withdraws a fix immediately,
                        -- even between decimated fit samples.
                        if t.fix then
                            local n, u, e = t.fix.n - at.n, t.fix.u - at.u, t.fix.e - at.e
                            local r = math.sqrt(n * n + u * u + e * e)
                            local dot = r > 0 and (n * at.direction[1] + u * at.direction[2] + e * at.direction[3]) / r
                                or -1
                            if math.acos(clamp(dot, -1, 1)) > M.max_error then
                                t.samples = {}
                                t.fix = nil
                                t.reason = "inconsistent"
                                latest = nil
                            end
                        end
                        -- Retain a useful time/baseline window instead of the
                        -- newest twelve 20-Hz callbacks (which can never fit).
                        if not latest or at.time - latest.time >= M.sample_interval - 1e-6 then
                            t.samples[#t.samples + 1] = at
                            while
                                #t.samples > M.max_samples
                                or (#t.samples > 0 and at.time - t.samples[1].time > M.window)
                            do
                                table.remove(t.samples, 1)
                            end
                            t.fix, t.reason = M.solve(t.samples)
                            if t.reason == "inconsistent" or t.reason == "behind" then
                                -- New contradicting evidence withdraws the previous fix.
                                t.samples = { at }
                            end
                        end
                    end
                end
                c.geolocation_status = state(t.reason)
                if M.current(t.fix, now) then
                    c.geolocation = t.fix
                    c.geolocation_status = 4
                end
            end
        end
        for id in pairs(self.tracks) do
            if not seen[id] then
                self.tracks[id] = nil
            end
        end
        self.terrain:update(now, contacts, bearings)
        for _, contact in ipairs(contacts) do
            if contact.geolocation then
                contact.geolocation_status = 4
            end
        end
    end
    return s
end
return M
