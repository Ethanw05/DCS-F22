-- GPL-3.0-or-later. Own mission-route guidance; all bearings are true/world.
-- AUTO anticipates ordinary route turns; DIRECT/manual/OBS retain fix capture.
local M = { ranges = { 5, 10, 20, 40, 80, 160, 320 }, slots = 32, radius = 0.56 }
local pi = math.pi
function M.finite(v)
    return type(v) == "number" and v == v and math.abs(v) < math.huge
end

local function integer(value, low, high)
    return M.finite(value) and value % 1 == 0 and value >= low and value <= high
end

local function position(north, east)
    return M.finite(north) and M.finite(east) and math.abs(north) <= 1e7 and math.abs(east) <= 1e7
end

function M.atan2(y, x)
    if x > 0 then
        return math.atan(y / x)
    end
    if x < 0 then
        return math.atan(y / x) + (y >= 0 and pi or -pi)
    end
    if y > 0 then
        return pi / 2
    elseif y < 0 then
        return -pi / 2
    end
    return 0
end

function M.wrap(v)
    return (v + pi) % (2 * pi) - pi
end

local function point(p, id, height)
    if type(p) ~= "table" or not position(p.x, p.y) then
        return
    end
    local elevation = p.elevation
    local elevation_source = "ENTERED"
    if not M.finite(elevation) then
        local ok, ground = pcall(height, p.x, p.y)
        elevation = ok and ground or nil
        elevation_source = "TERRAIN"
    end
    if not M.finite(elevation) or elevation < -500 or elevation > 20000 then elevation = nil end
    local alt = M.finite(p.alt) and p.alt or nil
    local reference = p.alt_type == "RADIO" and "AGL" or "MSL"
    local msl = alt
    if reference == "AGL" then
        local ok, terrain = pcall(height, p.x, p.y)
        if not ok then terrain = nil end
        msl = M.finite(terrain) and alt and alt + terrain or nil
    end
    local name = type(p.name) == "string" and p.name:upper():gsub("[^A-Z0-9 /%-]", "") or ""
    if name == "" then
        name = string.format("WAYPOINT %02d", id)
    end
    return { x = p.x, y = p.y, elevation = elevation, elevation_source = elevation_source, alt = alt, msl = msl, reference = reference, id = id, name = name:sub(1, 16),
        fly_over = p.fly_over == true or p.flyOver == true or p.type == "Land" or p.action == "Landing" }
end

function M.new(raw, height)
    local self = {
        route = {},
        selected = 1,
        range_index = 4,
        automatic = false,
        direct_origin = nil,
        arrived = false,
        sequence_count = 0,
    }
    if type(raw) == "table" then
        raw = raw.points or raw.route or raw
        if type(raw) == "table" then
            for i, p in ipairs(raw) do
                if i > 256 then
                    break
                end
                local w = point(p, i, height)
                if i == 1 then
                    self.origin = w
                elseif w then
                    self.route[#self.route + 1] = w
                end
            end
        end
    end
    function self:step(n)
        if not integer(n, -256, 256) then return false end
        self.selected = math.max(1, math.min(#self.route, self.selected + n))
        self.direct_origin = nil
        self.arrived = false
        self.designation = nil
        return true
    end
    function self:direct(own)
        if type(own) == "table" and position(own.x, own.y) and self.route[self.selected] then
            self.direct_origin = { x = own.x, y = own.y }
            self.arrived = false
            return true
        end
        return false
    end
    function self:select_id(id)
        if not integer(id, 1, 256) then return false end
        for i, w in ipairs(self.route) do
            if w.id == id then
                self.selected = i
                self.direct_origin = nil
                self.arrived = false
                self.designation = nil
                return true
            end
        end
        return false
    end
    function self:edit(id, n, e, alt)
        if
            not integer(id, 2, 256)
            or not position(n, e)
            or not M.finite(alt)
            or alt < -500
            or alt > 20000
        then
            return false
        end
        local index
        for i, w in ipairs(self.route) do
            if w.id == id then
                index = i
                break
            end
        end
        local next_id = self:next_id()
        if not index and (id ~= next_id or #self.route >= 255) then
            return false
        end
        index = index or #self.route + 1
        self.undo = { index = index, waypoint = self.route[index], selected = self.selected }
        local updated = {}
        for key, value in pairs(self.route[index] or {}) do updated[key] = value end
        updated.id, updated.x, updated.y = id, n, e
        updated.elevation, updated.elevation_source = alt, "ENTERED"
        if updated.reference == "AGL" and updated.alt then updated.msl = updated.alt + alt end
        updated.name = updated.name or "USER " .. string.format("%02d", id)
        updated.reference = updated.reference or "MSL"
        self.route[index] = updated
        self.selected = index
        self.direct_origin = nil
        self.arrived = false
        self.designation = nil
        return true
    end
    function self:undo_edit()
        if not self.undo then
            return false
        end
        local u = self.undo
        if u.route then
            self.route, self.selected = u.route, u.selected
            self.direct_origin, self.designation, self.undo = nil, nil, nil
            self.arrived = false
            return true
        end
        if u.waypoint then
            self.route[u.index] = u.waypoint
        else
            table.remove(self.route, u.index)
        end
        self.selected = math.min(u.selected, math.max(1, #self.route))
        self.direct_origin = nil
        self.arrived = false
        self.designation = nil
        self.undo = nil
        return true
    end
    function self:next_id()
        local used = {}
        for _, w in ipairs(self.route) do used[w.id] = true end
        for id = 2, 256 do if not used[id] then return id end end
    end
    function self:save_edit()
        local route = {}
        for i,w in ipairs(self.route) do
            route[i] = {}; for k,v in pairs(w) do route[i][k] = v end
        end
        self.undo = {route=route, selected=self.selected}
        self.direct_origin, self.designation, self.arrived = nil, nil, false
    end
    function self:insert()
        local w, id = self.route[self.selected], self:next_id()
        if not w or not id then return false end
        self:save_edit()
        local p = {}; for k,v in pairs(w) do p[k] = v end
        p.id, p.name = id, string.format('USER %02d',id)
        self.selected = self.selected + 1
        table.insert(self.route,self.selected,p)
        return true
    end
    function self:remove()
        if not self.route[self.selected] then return false end
        self:save_edit()
        table.remove(self.route,self.selected)
        self.selected = math.max(1, math.min(self.selected,#self.route))
        return true
    end
    function self:move(index)
        if not integer(index,1,#self.route) or not self.route[self.selected] then return false end
        self:save_edit()
        local p = table.remove(self.route,self.selected)
        table.insert(self.route,index,p); self.selected = index
        return true
    end
    function self:constraint(feet)
        local w = self.route[self.selected]
        if not w or not integer(feet,0,60000) then return false end
        self:save_edit()
        w.alt, w.msl, w.reference = feet*.3048, feet*.3048, 'MSL'
        return true
    end
    function self:scale(n)
        if not integer(n, -#M.ranges, #M.ranges) then return false end
        self.range_index = math.max(1, math.min(#M.ranges, self.range_index + n))
        return true
    end
    return self
end

local function sequence_sample(self, own)
    if not M.finite(own.stamp) or own.stamp < 0 or not integer(own.generation, 1, 4294967295) then
        return false
    end
    if self.sequence_generation and own.generation < self.sequence_generation then return false end
    if own.generation ~= self.sequence_generation then
        self.sequence_generation, self.sequence_stamp = own.generation, nil
        self.arrived = false
    end
    if self.sequence_stamp and own.stamp <= self.sequence_stamp then return false end
    self.sequence_stamp = own.stamp
    return true
end
-- Clip even a leg with both endpoints outside but crossing the circular map.
function M.clip(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    local a = dx * dx + dy * dy
    if a < 1e-16 then
        return
    end
    local b = 2 * (x1 * dx + y1 * dy)
    local c = x1 * x1 + y1 * y1 - M.radius * M.radius
    local d = b * b - 4 * a * c
    if d < 0 then
        return
    end
    local low = math.max(0, (-b - math.sqrt(d)) / (2 * a))
    local high = math.min(1, (-b + math.sqrt(d)) / (2 * a))
    if high <= low then
        return
    end
    return { x1 = x1 + low * dx, y1 = y1 + low * dy, x2 = x1 + high * dx, y2 = y1 + high * dy }
end

local function geometry(self, own)
    local w = self.route[self.selected]
    if not w then
        return
    end
    local dn, de = w.x - own.x, w.y - own.y
    local distance = math.sqrt(dn * dn + de * de)
    local bearing = M.atan2(de, dn) % (2 * pi)
    local origin = self.direct_origin or self.route[self.selected - 1] or self.origin
    local s = self.solution_buffer or {}
    self.solution_buffer = s
    s.waypoint, s.distance, s.bearing = w, distance, bearing
    s.relative, s.count, s.selected = M.wrap(bearing - own.heading), #self.route, self.selected
    s.course, s.cross, s.along, s.length = nil, nil, nil, nil
    s.sequence_from, s.sequence_reason = nil, nil
    s.ttg, s.arrived, s.direct, s.designated, s.designation_alt = nil, nil, nil, nil, nil
    if origin then
        local ln, le = w.x - origin.x, w.y - origin.y
        local length = math.sqrt(ln * ln + le * le)
        if length > 1 then
            local on, oe = own.x - origin.x, own.y - origin.y
            s.course = M.atan2(le, ln) % (2 * pi)
            s.cross = (ln * oe - le * on) / length
            s.along = (ln * on + le * oe) / length
            s.length = length
        end
    end
    return s
end

local function anticipating(self, own, s, sequence_enabled)
    local next_point = self.route[self.selected + 1]
    if not self.automatic or sequence_enabled == false or self.direct_origin or self.designation
        or s.waypoint.fly_over or not next_point or not s.course or not s.along
        or not M.finite(own.gs) or own.gs < 30 or own.gs > 1000 then return false end
    local n, e = next_point.x - s.waypoint.x, next_point.y - s.waypoint.y
    local length = math.sqrt(n * n + e * e)
    local turn = math.abs(M.wrap(M.atan2(e, n) - s.course))
    if turn < math.rad(5) or turn > math.rad(150) then return false end
    if M.finite(own.track) and math.abs(M.wrap(own.track - s.course)) > math.rad(30) then return false end
    -- Conventional 25-degree-bank fly-by geometry plus two seconds to roll in.
    -- Cap lead to preserve both adjacent legs. This is a
    -- mod guidance policy, not an authenticated F-22 navigation law.
    local radius = own.gs * own.gs / (9.80665 * math.tan(math.rad(25)))
    local lead = math.min(radius * math.tan(turn / 2) + own.gs * 2,
        s.length * .45, length * .45)
    s.turn_lead = lead
    return lead > 0 and s.along >= s.length - lead and s.along < s.length
        and math.abs(s.cross) <= math.min(.3 * 1852, lead * .2)
end

function M.solution(self, own, sequence_enabled)
    if type(own) ~= "table" or not position(own.x, own.y) or not M.finite(own.alt)
        or not M.finite(own.heading) then
        return
    end
    local s = geometry(self, own)
    if not s then
        return
    end
    local distance = s.distance
    local captured = distance <= 0.3 * 1852
        or (s.along and s.along >= s.length and math.abs(s.cross) <= 0.75 * 1852 and distance <= 1.5 * 1852)
    s.turn_lead = nil
    local turn = anticipating(self, own, s, sequence_enabled)
    local fresh = sequence_sample(self, own)
    if fresh and not self.designation and M.finite(own.gs) and own.gs > 15 and (captured or turn) then
        if self.automatic and sequence_enabled ~= false and self.selected < #self.route then
            local previous = s.waypoint.id
            self.selected = self.selected + 1
            self.direct_origin = nil
            self.arrived = false
            self.sequence_count = self.sequence_count + 1
            -- Recompute once, without recursive sequencing or a second passage.
            s = geometry(self, own)
            if not s then
                return
            end
            s.sequence_from = previous
            s.sequence_reason = turn and "TURN" or distance <= 0.3 * 1852 and "CAPTURE" or "PASSED"
        elseif self.direct_origin or self.selected == #self.route then
            self.arrived = true
        end
    end
    distance = s.distance
    s.arrived = self.arrived
    s.direct = self.direct_origin ~= nil
    if M.finite(own.gs) and own.gs > 2.572222 then
        s.ttg = distance / own.gs
    end
    local scale = M.radius / (M.ranges[self.range_index] * 1852)
    local sh, ch = math.sin(own.map_heading or own.heading), math.cos(own.map_heading or own.heading)
    local function map(p)
        local n, e = p.x - own.x, p.y - own.y
        return (e * ch - n * sh) * scale, (n * ch + e * sh) * scale
    end
    s.points = {}
    s.legs = {}
    s.route_legs = {} -- Unclipped mission geometry for other displays' independent scales.
    local first = math.max(1, math.min(self.selected - 8, #self.route - M.slots + 1))
    for i = first, math.min(#self.route, first + M.slots - 1) do
        local p = self.route[i]
        local x, y = map(p)
        s.points[#s.points + 1] = {
            x = x,
            y = y,
            id = p.id,
            active = i == self.selected,
            visible = x * x + y * y <= (M.radius - 0.02) ^ 2,
        }
        local previous = self.route[i - 1] or self.origin
        if i == self.selected and self.direct_origin then
            previous = self.direct_origin
        end
        if previous then
            s.route_legs[#s.route_legs + 1] = {n1=previous.x,e1=previous.y,
                n2=p.x,e2=p.y,active=i == self.selected}
            local px, py = map(previous)
            local leg = M.clip(px, py, x, y)
            if leg then
                leg.active = i == self.selected
                s.legs[#s.legs + 1] = leg
            end
        end
    end
    return s
end
return M
