-- GPL-3.0-or-later. Read-only, bounded FCS status from the physical publisher.
local Envelope = dofile(LockOn_Options.script_path .. 'Systems/Physical_Snapshot.lua')
local Currentness = dofile(LockOn_Options.script_path .. 'Systems/Cockpit_Currentness.lua')
local M = {}
local fields = { 'EFM_FCS_MODE', 'EFM_FCS_LIMITER', 'EFM_FCS_VALID',
    'EFM_GCAS_ENABLED', 'EFM_GCAS_STATE',
    'EFM_PHYSICAL_WORLD_CLOCK_KIND', 'EFM_PHYSICAL_WORLD_STAMP' }
local outputs = { 'F22_FCS_DISPLAY_VALID', 'F22_FCS_MODE_VALUE', 'F22_FCS_STATUS_VALUE',
    'F22_GCAS_DISPLAY_VALID', 'F22_GCAS_STATE_VALUE' }

local function integer(value, maximum)
    return Envelope.finite(value) and value >= 0 and value <= maximum and value % 1 == 0
end

local function status(bits)
    if bits >= 8 then return 5 end
    if bits >= 4 then return 4 end
    return bits
end

function M.new(get_handle)
    local handles = {}
    local function handle(key)
        if handles[key] then return handles[key] end
        local ok, value = pcall(get_handle, key)
        if ok and value then handles[key] = value; return value end
    end
    local function get(key)
        local resource = handle(key)
        if not resource then return nil end
        local ok, value = pcall(resource.get, resource)
        if ok then return value end
    end
    local function put(key, value)
        local resource = handle(key)
        if not resource then return false end
        local ok, result = pcall(resource.set, resource, value)
        return ok and result ~= false
    end
    for index = 1, #outputs do put(outputs[index], 0) end
    local frame = Envelope.new(get, fields)
    local freshness = Currentness.new()
    local instance = {}
    function instance.update(_)
        put('F22_FCS_DISPLAY_VALID', 0)
        put('F22_GCAS_DISPLAY_VALID', 0)
        frame:update()
        if not freshness:update(frame, Currentness.clock()) then return false end
        local values = frame.values
        if integer(values.EFM_GCAS_STATE, 5) and Envelope.boolean(values.EFM_GCAS_ENABLED)
            and ((values.EFM_GCAS_STATE == 0) == (values.EFM_GCAS_ENABLED == 0)) then
            if put('F22_GCAS_STATE_VALUE', values.EFM_GCAS_STATE) then put('F22_GCAS_DISPLAY_VALID', 1) end
        end
        if values.EFM_FCS_VALID ~= 1 or not integer(values.EFM_FCS_MODE, 3)
            or not integer(values.EFM_FCS_LIMITER, 15) then return false end
        if not put('F22_FCS_MODE_VALUE', values.EFM_FCS_MODE) then return false end
        if not put('F22_FCS_STATUS_VALUE', status(values.EFM_FCS_LIMITER)) then return false end
        return put('F22_FCS_DISPLAY_VALID', 1)
    end
    return instance
end
return M
