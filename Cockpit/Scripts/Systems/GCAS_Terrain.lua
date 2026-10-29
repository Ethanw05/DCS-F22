-- GPL-3.0-or-later. Original prediction evidence only; no control commands.
local Envelope = dofile(LockOn_Options.script_path .. 'Systems/Physical_Snapshot.lua')
local Current = dofile(LockOn_Options.script_path .. 'Systems/Cockpit_Currentness.lua')
local M = {}
local fields = {'SEQUENCE','SCHEMA','VALID','GENERATION','STAMP','N','U','E',
    'VN','VU','VE','IMPACT','IMPACT_SECONDS'}
local coordinates = {'n','u','e','vn','vu','ve'}
local function flight_ready(state)
    return state.valid and state.airborne and state.gear_up and not state.approach
        and state.fcs_valid and not state.fcs_fault
end
local function prediction_ready(result)
    if not result or not result.valid or not result.trace or result.landing
        or not result.current or not result.current.valid or not result.source then return false end
    local impact = result.current.impact
    return impact == nil or (Envelope.finite(impact) and impact >= 0 and impact <= 30)
end
local function candidate(state, result, physical, current)
    if not physical.valid or not current:update(physical, state.now) then return false end
    if not flight_ready(state) or not prediction_ready(result) then return false end
    local source = result.source
    if source.generation ~= physical.generation or not Envelope.fresh(result.time, state.now) then return false end
    for _, key in ipairs(coordinates) do
        if not Envelope.finite(source[key]) or math.abs(source[key]) > 1e7 then return false end
    end
    return true
end
function M.new(get_handle)
    local handles, sequence = {}, 0
    for _, name in ipairs(fields) do
        local ok, resource = pcall(get_handle, 'F22_GCAS_TERRAIN_' .. name)
        if ok and (type(resource) == 'table' or type(resource) == 'userdata') then handles[name] = resource end
    end
    local current = Current.new()
    local values = {1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}
    local function put(name, value)
        local resource = handles[name]
        if not resource then return false end
        local ok, status = pcall(resource.set, resource, value)
        return ok and status ~= false
    end
    local instance = {}
    function instance.invalidate(_)
        return put('VALID', 0)
    end
    function instance.update(_, state, result, physical)
        if not candidate(state, result, physical, current) then instance:invalidate(); return false end
        sequence = sequence >= 999999996 and 2 or sequence + 2
        if not put('SEQUENCE', sequence - 1) then return false end
        local source = result.source
        values[3], values[4] = source.generation, result.time
        values[5], values[6], values[7] = source.n, source.u, source.e
        values[8], values[9], values[10] = source.vn, source.vu, source.ve
        values[11], values[12] = result.current.impact ~= nil and 1 or 0, result.current.impact or 0
        for index = 2, #fields do
            if not put(fields[index], values[index - 1]) then return false end
        end
        if not put('VALID', 1) or not put('SEQUENCE', sequence) then instance:invalidate(); return false end
        return true
    end
    instance:invalidate()
    return instance
end
return M
