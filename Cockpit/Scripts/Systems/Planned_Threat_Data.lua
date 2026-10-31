-- GPL-3.0-or-later. Mission intelligence, never an observed sensor contact.
local M = { capacity = 32, segments = 64, first_command = 11280, last_command = 11289 }
function M.finite(v)
    return type(v) == 'number' and v == v and math.abs(v) < 1e9
end
local function hidden(v) return v == true or v == 1 end
local function sam(desc)
    if type(desc) ~= 'table' or type(desc.attribute) ~= 'table' then return false end
    -- me_db uses numeric wsTypes, not the mission scripting attribute strings.
    -- DCS Scripts/Database/wsTypes.lua: Ground=2, SAM=16; missile-capable roles.
    local role = desc.attribute[3]
    if desc.attribute[1] == 2 and desc.attribute[2] == 16
        and (role == 27 or role == 28 or role == 102 or role == 103 or role == 104) then return true end
    if desc.attribute.SAM == true then return true end
    for i = 1, math.min(#desc.attribute, 64) do
        if desc.attribute[i] == 'SAM' then return true end
    end
    return false
end
local function record(unit, database, group_id)
    if type(unit) ~= 'table' then return end
    local desc = database[unit.type]
    if not sam(desc) or not M.finite(desc.ThreatRange) or desc.ThreatRange <= 0
        or desc.ThreatRange > 500000 or not M.finite(unit.x) or not M.finite(unit.y)
        or not M.finite(unit.unitId) or unit.unitId <= 0 or unit.unitId % 1 ~= 0
        or hidden(unit.hiddenOnMFD) then return end
    local a, b = 0, 2 * math.pi
    if desc.AuthoritySector ~= nil then
        local sector = desc.AuthoritySector
        if type(sector) ~= 'table' or not M.finite(sector[1]) or not M.finite(sector[2]) then return end
        -- Same world-angle convention as me_mission.createSectorPoints.
        a = -sector[1]
        b = a + ((sector[1] - sector[2]) % (2 * math.pi))
        if b <= a then return end
    end
    return { id = unit.unitId, n = unit.x, e = unit.y, radius = desc.ThreatRange,
        heading = M.finite(unit.heading) and (unit.heading + math.pi) % (2 * math.pi) - math.pi or 0,
        a = a, b = b, group = group_id,
        name = unit.name, members = {{id = unit.unitId, name = unit.name}} }
end
function M.collect(mission, database, coalition)
    local result, overflow, examined = {}, false, 0
    if type(mission) ~= 'table' or type(database) ~= 'table'
        or (coalition ~= 1 and coalition ~= 2) then return result, false end
    local sides = mission.coalition
    local side = type(sides) == 'table' and sides[coalition == 2 and 'red' or 'blue']
    if type(side) ~= 'table' then return result, false end
    for ci = 1, math.min(#(side.country or {}), 256) do
        local country = side.country[ci]
        local groups = country.vehicle and country.vehicle.group or {}
        for gi = 1, math.min(#groups, 4096) do
            local group = groups[gi]
            if not hidden(group.hiddenOnMFD) then
                for ui = 1, math.min(#(group.units or {}), 256) do
                    examined = examined + 1
                    if examined > 32768 then return result, true end
                    local item = record(group.units[ui], database, group.groupId)
                    if item then
                        -- Co-located launchers with identical envelopes share one planned ring.
                        local duplicate = false
                        for i = 1, #result do
                            local r = result[i]
                            if r.group == item.group and r.radius == item.radius and r.a == item.a
                                and r.b == item.b and r.heading == item.heading
                                and (r.n - item.n)^2 + (r.e - item.e)^2 < 250^2 then
                                duplicate = true
                                if #r.members < 32 then r.members[#r.members + 1] = item.members[1]
                                else overflow = true end
                            end
                        end
                        if not duplicate then
                            if #result < M.capacity then result[#result + 1] = item else overflow = true end
                        end
                    end
                end
            end
        end
    end
    return result, overflow
end
function M.project(n, e, own_n, own_e, heading, range_nm)
    local gain = .84 / (range_nm * 1852)
    local dn, de = n - own_n, e - own_e
    return (-dn * math.sin(heading) + de * math.cos(heading)) * gain,
        (dn * math.cos(heading) + de * math.sin(heading)) * gain, gain
end
return M
