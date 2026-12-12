-- GPL-3.0-or-later. Attack format presentation: its own range scale, the shoot
-- list, own-flight members, altitude scale marks and weapon quantity lines.
-- Reads published tracks/reports only; it owns no sensor or weapon state.
local M = { origin_y = -.62, radius = 1.36, targets = 8, members = 4,
    ranges = { 5, 10, 20, 40, 80, 160 }, default_range = 40,
    scale_top_ft = 50000, scale_height = 1.0, half_width = .74, bottom = -.84, top = .80 }
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)
local motion = dofile(LockOn_Options.script_path .. 'Systems/Contact_Motion.lua')

function M.step_range(current, direction)
    local index = 4
    for i, range in ipairs(M.ranges) do if range == current then index = i end end
    return M.ranges[math.max(1, math.min(#M.ranges, index + direction))]
end
function M.range(value)
    for _, range in ipairs(M.ranges) do if range == value then return range end end
    return M.default_range
end
function M.point(distance, bearing, range)
    local fraction = M.radius * distance / range
    return fraction * math.sin(bearing), M.origin_y + fraction * math.cos(bearing)
end
function M.inside(x, y)
    return math.abs(x) <= M.half_width and y >= M.bottom and y <= M.top
end
function M.altitude_y(feet)
    return math.max(0, math.min(1, feet / M.scale_top_ft)) * M.scale_height
end
-- Weapon quantity lines: M<n><C|D> medium-range, S<n> short-range, G<rounds>.
function M.weapon_lines(get)
    local amraam, short = { [7] = 0, [8] = 0 }, 0
    for station = 0, 10 do
        local prefix = string.format('F22_SMS_STATION_%02d_', station)
        local label, count = get(prefix .. 'LABEL'), get(prefix .. 'COUNT')
        if get(prefix .. 'PRESENT') == 1 and finite(count) and count > 0 then
            if amraam[label] then amraam[label] = amraam[label] + count
            elseif label == 5 or label == 6 then short = short + count end
        end
    end
    local medium = amraam[7] + amraam[8]
    local rounds = get('F22_GUN_AMMO_COUNT')
    return medium > 0 and string.format('M%d%s', medium, amraam[8] > amraam[7] and 'D' or 'C') or nil,
        short > 0 and string.format('S%d', short) or nil,
        get('F22_GUN_AMMO_VALID') == 1 and finite(rounds) and string.format('G%d', math.max(0, rounds)) or nil
end

local target_fields = { 'VALID', 'X', 'Y', 'AFFILIATION', 'VECTOR_ROT', 'VECTOR_LEN', 'VECTOR_VALID',
    'SELECTED', 'STT', 'SECONDARY', 'RANK' }
local member_fields = { 'VALID', 'X', 'Y', 'VECTOR_ROT', 'VECTOR_LEN', 'VECTOR_VALID', 'FLIGHT_NUM',
    'ALT_VALID', 'ALT_Y' }
local report_fields = { 'SOURCE', 'TIME', 'N', 'U', 'E', 'VN', 'VE', 'PPLI', 'FLIGHT', 'DISPLAY_FLIGHT' }

function M.new(get, put)
    local s = { target_names = {}, member_names = {}, report_names = {}, shown = {}, list = {}, flight = {} }
    for i = 1, M.targets do
        s.target_names[i] = {}
        for _, field in ipairs(target_fields) do
            s.target_names[i][field] = string.format('F22_ATK_TGT_%02d_%s', i, field)
        end
    end
    for i = 1, M.members do
        s.member_names[i] = {}
        for _, field in ipairs(member_fields) do
            s.member_names[i][field] = string.format('F22_ATK_FLT_%02d_%s', i, field)
        end
    end
    for i = 1, 64 do
        s.report_names[i] = {}
        for _, field in ipairs(report_fields) do
            s.report_names[i][field] = string.format('F22_DL_RX_%02d_%s', i, field)
        end
    end
    local function relative(north, east, pose)
        local n, e = north - pose.north, east - pose.east
        local ch, sh = math.cos(pose.heading), math.sin(pose.heading)
        local forward, right = n * ch + e * sh, -n * sh + e * ch
        return math.sqrt(forward * forward + right * right), math.atan2(right, forward)
    end
    -- Own-flight PPLI reports; position/altitude come from the message only.
    local function reports(pose, now, range_m, roster, seen)
        if get('F22_DL_RX_SEQUENCE') <= 0 or get('F22_DL_RX_SCHEMA') ~= 2 then return end
        local count = math.min(64, get('F22_DL_RX_COUNT'))
        for i = 1, count do
            local name = s.report_names[i]
            local id, age = get(name.SOURCE), now - get(name.TIME)
            if get(name.PPLI) == 1 and (get(name.FLIGHT) == 1 or get(name.DISPLAY_FLIGHT) == 1)
                and finite(id) and id > 0 and not seen[id] and finite(age) and age >= -.05 and age <= 26 then
                local vn, ve = get(name.VN), get(name.VE)
                local distance, bearing = relative(get(name.N) + vn * age, get(name.E) + ve * age, pose)
                local length, rotation, moving = motion.project(vn, ve, pose.heading, range_m, M.radius)
                seen[id] = true
                s.flight[#s.flight + 1] = { number = roster[id] or 0, distance = distance, bearing = bearing,
                    altitude = get(name.U), length = length, rotation = rotation, moving = moving }
            end
        end
    end
    local function order(a, b)
        if a.selected ~= b.selected then return a.selected end
        if a.secondary ~= b.secondary then return a.secondary end
        local ra, rb = a.rank > 0 and a.rank or 99, b.rank > 0 and b.rank or 99
        if ra ~= rb then return ra < rb end
        return a.distance < b.distance
    end
    local function by_number(a, b)
        local na, nb = a.number > 0 and a.number or 99, b.number > 0 and b.number or 99
        if na ~= nb then return na < nb end
        return a.distance < b.distance
    end
    function s:clear()
        for i = 1, M.targets do put(self.target_names[i].VALID, 0) end
        for i = 1, M.members do
            put(self.member_names[i].VALID, 0); put(self.member_names[i].ALT_VALID, 0)
        end
        put('F22_ATK_ALT_TGT_VALID', 0); put('F22_ATK_CURSOR_VALID', 0)
    end
    function s:weapons()
        local medium, short, gun = M.weapon_lines(get)
        put('F22_ATK_MRM_VALID', medium and 1 or 0); put('F22_ATK_MRM_TEXT', medium or '')
        put('F22_ATK_SRM_VALID', short and 1 or 0); put('F22_ATK_SRM_TEXT', short or '')
        put('F22_ATK_GUN_VALID', gun and 1 or 0); put('F22_ATK_GUN_TEXT', gun or '')
    end
    -- contacts: array of { track, vector, age, selected, secondary, stt, rank,
    -- affiliation, flight } for the current radar files (may be empty).
    function s:update(now, pose, contacts, count, roster, observe, cursor_range, cursor_az)
        local range_nm = M.range(get('F22_ATK_RANGE_NM'))
        put('F22_ATK_RANGE_NM', range_nm); put('F22_ATK_HALF_RANGE_NM', range_nm / 2)
        self:weapons()
        if not pose or not finite(now) then self:clear(); return end
        local range_m = range_nm * 1852
        local list, flight, seen = self.list, self.flight, self.shown
        for i = #list, 1, -1 do list[i] = nil end
        for i = #flight, 1, -1 do flight[i] = nil end
        for key in pairs(seen) do seen[key] = nil end
        for i = 1, count do
            local c = contacts[i]
            local t = c.track
            local distance, bearing = observe(t, pose, c.age)
            if finite(distance) and finite(bearing) and distance >= 40 then
                local length, rotation, moving = motion.radar(c.vector, now, pose.heading, range_m, M.radius)
                local entry = { distance = distance, bearing = bearing, length = length, rotation = rotation,
                    moving = moving, altitude = t.altitude, selected = c.selected, secondary = c.secondary,
                    stt = c.stt, rank = c.rank, affiliation = c.affiliation, number = c.flight }
                if c.affiliation == 3 then
                    flight[#flight + 1] = entry
                    if t.native_id then seen[t.native_id] = true end
                elseif c.selected or c.secondary or c.rank > 0 then
                    list[#list + 1] = entry
                end
            end
        end
        reports(pose, now, range_m, roster, seen)
        table.sort(list, order); table.sort(flight, by_number)
        local slot, primary_altitude = 0, nil
        for i = 1, #list do
            local c = list[i]
            local x, y = M.point(c.distance, c.bearing, range_m)
            if c.selected and finite(c.altitude) then primary_altitude = c.altitude end
            if slot < M.targets and c.distance <= range_m and M.inside(x, y) then
                slot = slot + 1
                local name = self.target_names[slot]
                put(name.VALID, 1); put(name.X, x); put(name.Y, y); put(name.AFFILIATION, c.affiliation)
                put(name.VECTOR_ROT, c.rotation); put(name.VECTOR_LEN, c.moving and c.length or 0)
                put(name.VECTOR_VALID, c.moving and 1 or 0)
                put(name.SELECTED, c.selected and 1 or 0); put(name.STT, c.stt and 1 or 0)
                put(name.SECONDARY, c.secondary and 1 or 0); put(name.RANK, c.rank)
            end
        end
        for i = slot + 1, M.targets do put(self.target_names[i].VALID, 0) end
        put('F22_ATK_ALT_TGT_VALID', primary_altitude and 1 or 0)
        put('F22_ATK_ALT_TGT_Y', primary_altitude and M.altitude_y(primary_altitude * 3.280839895) or 0)
        slot = 0
        for i = 1, #flight do
            local c = flight[i]
            local x, y = M.point(c.distance, c.bearing, range_m)
            if slot < M.members then
                slot = slot + 1
                local name = self.member_names[slot]
                local drawn = c.distance <= range_m and M.inside(x, y)
                put(name.VALID, drawn and 1 or 0); put(name.X, x); put(name.Y, y)
                put(name.VECTOR_ROT, c.rotation); put(name.VECTOR_LEN, c.moving and c.length or 0)
                put(name.VECTOR_VALID, c.moving and 1 or 0); put(name.FLIGHT_NUM, c.number)
                -- The altitude mark does not depend on the member being on scale.
                put(name.ALT_VALID, finite(c.altitude) and 1 or 0)
                put(name.ALT_Y, finite(c.altitude) and M.altitude_y(c.altitude * 3.280839895) or 0)
            end
        end
        for i = slot + 1, M.members do
            put(self.member_names[i].VALID, 0); put(self.member_names[i].ALT_VALID, 0)
        end
        local cursor = finite(cursor_range) and finite(cursor_az)
        local x, y = 0, 0
        if cursor then x, y = M.point(cursor_range, cursor_az, range_m) end
        put('F22_ATK_CURSOR_VALID', cursor and M.inside(x, y) and 1 or 0)
        put('F22_ATK_CURSOR_X', x); put('F22_ATK_CURSOR_Y', y)
    end
    return s
end
return M
