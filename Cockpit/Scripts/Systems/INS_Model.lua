-- GPL-3.0-or-later. Deliberately simplified navigation estimate, not recovered F-22 INS.
-- Truth velocity remains the sensor approximation. Report an explicit uncertainty
-- budget instead of claiming ideal dead reckoning has real INS accuracy or adding
-- arbitrary position noise. Aiding correction is slew-limited to avoid route jumps.
local M = {}
local function finite(v)
    return type(v) == "number" and v == v and math.abs(v) < 1e9
end

function M.new()
    return setmetatable({ valid = false, error = 15, heading_error = 0.1 }, { __index = M })
end

local function generation(value)
    return type(value) == "number" and value >= 1 and value <= 4294967295 and value % 1 == 0
end

local function position(north, east, altitude)
    return finite(north) and finite(east) and finite(altitude)
        and math.abs(north) <= 1e7 and math.abs(east) <= 1e7 and math.abs(altitude) <= 1e6
end

local function velocity(s)
    return s.velocity_valid == true and finite(s.vn) and finite(s.ve) and finite(s.vu)
        and math.abs(s.vn) <= 2000 and math.abs(s.ve) <= 2000 and math.abs(s.vu) <= 2000
end

local function admit(self, s)
    if type(s) ~= "table" or not finite(s.now) or s.now < 0 or not generation(s.generation) then
        self.valid, self.clock = false, nil
        return
    end
    if self.generation and s.generation < self.generation then
        self.valid = false
        return
    end
    if self.generation ~= s.generation then
        self.generation, self.clock, self.n, self.last_positive_fix = s.generation, nil, nil, nil
        self.valid, self.aiding, self.correcting = false, false, false
        self.error, self.heading_error = 15, 0.1
    end
    local dt = self.clock and s.now - self.clock or 0
    self.clock = s.now
    if s.powered ~= true or s.aligned ~= true then
        self.valid, self.n = false, nil
        return
    end
    if dt < 0 or dt > 2 then
        self.n, self.valid, self.last_positive_fix = nil, false, nil
        dt = 0
    end
    return dt
end

local function predict(self, s, dt)
    local n, e, alt = self.n + s.vn * dt, self.e + s.ve * dt, self.alt + s.vu * dt
    if not position(n, e, alt) then self.valid = false; return false end
    self.n, self.e, self.alt = n, e, alt
    return true
end

function M:update(s)
    local dt = admit(self, s)
    if dt == nil then return end
    if s.aided == true then
        if not position(s.n, s.e, s.alt) then
            self.valid = false
            return
        end
        self.last_positive_fix = s.now
        if not self.n or not self.valid then
            self.n, self.e, self.alt = s.n, s.e, s.alt
            self.correcting = false
        elseif self.aiding and not self.correcting then
            self.n, self.e, self.alt = s.n, s.e, s.alt
        else
            self.correcting = true
            local dn, de, da = s.n - self.n, s.e - self.e, s.alt - self.alt
            -- Predicted inertial motion before the correction; do not trail normal flight.
            if velocity(s) then
                if not predict(self, s, dt) then return end
                dn, de, da = s.n - self.n, s.e - self.e, s.alt - self.alt
            end
            local d = math.sqrt(dn * dn + de * de + da * da)
            local f = d > 0 and math.min(1, 50 * dt / d) or 1
            self.n = self.n + dn * f
            self.e = self.e + de * f
            self.alt = self.alt + da * f
        end
        local residual = math.sqrt((self.n - s.n) ^ 2 + (self.e - s.e) ^ 2 + (self.alt - s.alt) ^ 2)
        self.error = math.max(15, residual)
        if residual <= 15 then
            self.correcting = false
        end
        self.heading_error = 0.1
        self.valid = true
        self.aiding = true
    else
        self.aiding = false
        if
            not self.n
            or not self.valid
            or not velocity(s)
        then
            self.valid = false
            return
        end
        if not predict(self, s, dt) then return end
        -- Own illustrative budget: 1 NM/hour position, .05 degrees/min heading, bounded.
        self.error = math.min(18520, self.error + 1852 / 3600 * dt)
        self.heading_error = math.min(5, self.heading_error + 0.05 / 60 * dt)
    end
    return self.n, self.e, self.alt
end
return M
