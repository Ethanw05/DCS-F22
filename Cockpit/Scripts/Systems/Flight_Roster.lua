-- GPL-3.0-or-later. Own-flight roster: which simulator object holds which
-- flight position (1 = lead). Mission-plan knowledge delivered by the mission
-- hook, like the planned threat list; it never creates or locates a contact.
local M = { capacity = 8, first_command = 11290, last_command = 11294, lifetime_s = 5 }
local function finite(v) return type(v) == 'number' and v == v and math.abs(v) < 1e9 end
local function whole(v, low, high) return finite(v) and v % 1 == 0 and v >= low and v <= high end

-- Hook side. Returns {{unit = mission unitId, position = n}, ...} for the
-- aircraft group that contains the unit accepted by is_own, and own position.
function M.members(mission, coalition, is_own)
    if type(mission) ~= 'table' or (coalition ~= 1 and coalition ~= 2) then return end
    local sides = mission.coalition
    local side = type(sides) == 'table' and sides[coalition == 2 and 'blue' or 'red']
    if type(side) ~= 'table' or type(side.country) ~= 'table' then return end
    for ci = 1, math.min(#side.country, 256) do
        local country = side.country[ci]
        for _, category in ipairs({ 'plane', 'helicopter' }) do
            local groups = type(country) == 'table' and type(country[category]) == 'table'
                and country[category].group
            for gi = 1, type(groups) == 'table' and math.min(#groups, 4096) or 0 do
                local units = type(groups[gi]) == 'table' and groups[gi].units
                if type(units) == 'table' then
                    local count = math.min(#units, M.capacity)
                    for ui = 1, count do
                        if type(units[ui]) == 'table' and is_own(units[ui]) then
                            local list = {}
                            for position = 1, count do
                                local unit = units[position]
                                if type(unit) == 'table' and finite(unit.unitId) then
                                    list[#list + 1] = { unit = unit.unitId, position = position }
                                end
                            end
                            return list, ui
                        end
                    end
                end
            end
        end
    end
end
-- Hook side. Object IDs exceed exact single-precision range: send two halves.
function M.send(device, own_position, rows)
    device:SetCommand(M.first_command, own_position)
    for i = 1, #rows do
        device:SetCommand(M.first_command + 1, math.floor(rows[i].id / 65536))
        device:SetCommand(M.first_command + 2, rows[i].id % 65536)
        device:SetCommand(M.first_command + 3, rows[i].position)
    end
    device:SetCommand(M.last_command, #rows)
end

local function id_name(position) return 'F22_FLIGHT_ROSTER_' .. position .. '_ID' end

-- Cockpit side: validated receive transaction and publication.
function M.new(put)
    local state = { ids = {}, pending = {}, own = 0, stamp = -100 }
    function state:publish(valid)
        for position = 1, M.capacity do put(id_name(position), valid and self.ids[position] or 0) end
        put('F22_FLIGHT_OWN_NUM', valid and self.own or 0)
        put('F22_FLIGHT_ROSTER_VALID', valid and 1 or 0)
        self.published = valid
    end
    function state:clear()
        self.transaction, self.own, self.stamp = false, 0, -100
        for position = 1, M.capacity do self.ids[position] = nil end
        self:publish(false)
    end
    function state:command(command, value, now)
        if not finite(value) or not finite(now) then self.transaction = false; return end
        local step = command - M.first_command
        if step == 0 then
            if value == 0 then self:clear(); return end
            self.transaction = whole(value, 1, M.capacity)
            self.pending = { own = value, started = now, rows = 0 }
        elseif not self.transaction then
            return
        elseif step == 1 and whole(value, 0, 65535) and self.pending.high == nil then
            self.pending.high = value
        elseif step == 2 and whole(value, 0, 65535) and self.pending.high and self.pending.low == nil then
            self.pending.low = value
        elseif step == 3 and whole(value, 1, M.capacity) and self.pending.low
            and self.pending[value] == nil and self.pending.high * 65536 + self.pending.low > 0 then
            self.pending[value] = self.pending.high * 65536 + self.pending.low
            self.pending.high, self.pending.low, self.pending.rows = nil, nil, self.pending.rows + 1
        elseif step == 4 and value == self.pending.rows and self.pending.high == nil
            and self.pending[self.pending.own] and now >= self.pending.started
            and now - self.pending.started <= 2 then
            for position = 1, M.capacity do self.ids[position] = self.pending[position] end
            self.own, self.stamp, self.transaction = self.pending.own, now, false
            self:publish(true)
        else
            self.transaction = false
        end
    end
    function state:update(now, powered)
        local valid = powered and finite(now) and now >= self.stamp and now - self.stamp <= M.lifetime_s
        if valid ~= self.published then self:publish(valid) end
    end
    state:publish(false)
    return state
end

-- Reader: object ID -> flight position for the other members; into = reused table.
function M.read(get, into)
    for key in pairs(into) do into[key] = nil end
    if get('F22_FLIGHT_ROSTER_VALID') ~= 1 then return into, 0 end
    local own = get('F22_FLIGHT_OWN_NUM')
    for position = 1, M.capacity do
        local id = get(id_name(position))
        if position ~= own and finite(id) and id > 0 then into[id] = position end
    end
    return into, own
end
return M
