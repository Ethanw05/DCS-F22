-- GPL-3.0-or-later. Live mission overlay, distinct from radar/RWR detection.
local M = {}
local function finite(v)
    return type(v) == 'number' and v == v and math.abs(v) < 1e9
end
local function current(member, runtime_id, object)
    local id = tonumber(runtime_id(member.id))
    if not finite(id) or id <= 0 then return end
    local unit = object(id)
    if type(unit) ~= 'table' or type(unit.Position) ~= 'table' then return end
    if unit.UnitName ~= member.name then return end -- Do not inherit reused runtime IDs.
    if unit.Type and unit.Type.level1 == 6 then return end -- wsType_Destroyed.
    if unit.Flags and (unit.Flags.Born == false or unit.Flags.Dead == true) then return end
    local p = unit.Position
    if not finite(p.x) or not finite(p.z) or not finite(unit.Heading) then return end
    -- Export headings cross 2*pi by float32 roundoff; transport a wrapped angle.
    return p.x, p.z, (unit.Heading + math.pi) % (2 * math.pi) - math.pi
end
function M.refresh(records, runtime_id, object)
    local result, limited = {}, false
    for i = 1, math.min(#records, 32) do
        local r = records[i]
        for j = 1, math.min(#r.members, 32) do
            local n, e, heading = current(r.members[j], runtime_id, object)
            if n then
                local duplicate = false
                for k = 1, #result do
                    local other = result[k]
                    if other.group == r.group and other.radius == r.radius and other.a == r.a
                        and other.b == r.b and (other.n-n)^2+(other.e-e)^2 < 250^2
                        and (r.b-r.a > 2*math.pi-1e-5
                            or math.abs((other.heading-heading+math.pi)%(2*math.pi)-math.pi) < .01) then
                        duplicate = true
                    end
                end
                if not duplicate then
                    if #result < 32 then
                        result[#result + 1] = {id=r.members[j].id, n=n, e=e, heading=heading,
                            radius=r.radius, a=r.a, b=r.b, group=r.group}
                    else limited = true end
                end
            end
        end
    end
    return result, limited
end
return M
