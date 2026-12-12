-- GPL-3.0-or-later. F-22 controls/results for the standalone shared-DCS IFF owner.
local M = {}
local Reader = dofile(LockOn_Options.script_path..'Systems/IFF_Native_State.lua')
local fields = {'SEQUENCE','SCHEMA','TIME','EPOCH','REQUEST','MODE','STARTED',
    'EXPIRES','AZ','EL','RESPONDER'}
-- Wire encoding shared with NativeIFFCore.h (mode codes, 8 s interrogation
-- window). Radar_IFF uses these values rather than its own numbering.
local modes = {auto = 1, interrogate = 2, interrogate_los = 3}
M.modes, M.request_seconds = modes, 8
local finite = Reader.finite
local function integer(v) return Reader.integer(v, 16777215) end
local function defaults()
    local handles = {}
    local function h(name)
        if handles[name] == nil then
            local ok, handle = false, nil
            if type(get_param_handle) == 'function' then ok, handle = pcall(get_param_handle, name) end
            handles[name] = ok and handle or false
        end
        return handles[name]
    end
    local function get(name)
        local handle = h(name)
        if not handle then return nil end
        local ok, value = pcall(handle.get, handle)
        if ok then return value end
        return nil
    end
    local function put(name, value)
        local handle = h(name)
        if not handle then return false end
        local ok = pcall(handle.set, handle, value)
        return ok
    end
    return get, put
end
function M.new(get, put)
    if not get or not put then get, put = defaults() end
    local s = {get = get, put = put, reader = Reader.new(get), names = {}, values = {},
        sequence = 0, request_id = 0, mode = 0, started = 0, expires = 0, az = 0, el = 0}
    for index, key in ipairs(fields) do
        s.names[key], s.values[index] = 'F22_IFF_CONTROL_'..key, 0
    end
    for _, name in pairs(s.names) do get(name) end
    local retained = get(s.names.REQUEST)
    if integer(retained) then s.request_id = retained end
    get('F22_IFF_RESPONDER_REQUESTED')
    function s:context() return self.reader:context() end
    function s:encode(now, epoch)
        local v = self.values
        v[2], v[3], v[4], v[5] = 1, finite(now) and now >= 0 and now or -100, epoch or 0, self.request_id
        v[6], v[7], v[8] = self.powered and self.mode or 0, self.started, self.expires
        v[9], v[10], v[11] = self.az, self.el, get('F22_IFF_RESPONDER_REQUESTED') == 1 and 1 or 0
    end
    function s:publish(now)
        local epoch = self.reader:context()
        if not epoch or not finite(now) or now < 0 then self.mode = 0 end
        self:encode(now, epoch)
        self.sequence = self.sequence >= 16777212 and 2 or self.sequence + 2
        if not put(self.names.SEQUENCE, self.sequence - 1) then return false end
        for index = 2, #fields do
            if not put(self.names[fields[index]], self.values[index]) then return false end
        end
        if epoch ~= self.reader:context() then self.mode = 0; return false end
        return put(self.names.SEQUENCE, self.sequence)
    end
    function s:heartbeat(now, powered)
        self.powered = powered == true
        local epoch = self.reader:context()
        if self.epoch and epoch ~= self.epoch then self.mode = 0 end
        if self.clock and (not finite(now) or now < self.clock) then self.mode = 0 end
        local valid_clock = finite(now) and now >= 0
        if not valid_clock or not self.powered then self.mode = 0 end
        if valid_clock and self.mode > 1 and now > self.expires then self.mode = 0 end
        self.clock, self.epoch = finite(now) and now >= 0 and now or nil, epoch
        return self:publish(now)
    end
    function s:sample(now)
        if now == nil and type(get_model_time) == 'function' then
            local ok, value = pcall(get_model_time)
            now = ok and value or nil
        end
        return self.reader:read(now)
    end
    function s:request(intent)
        if type(intent) ~= 'table' or not modes[intent.kind] then return false, 'INVALID_REQUEST' end
        if intent.powered ~= true or not finite(intent.time) or intent.time < 0 then
            return false, 'NO_POWER_OR_CLOCK'
        end
        if not finite(intent.az) or not finite(intent.el) then return false, 'INVALID_DIRECTION' end
        if math.abs(intent.az) > math.pi or math.abs(intent.el) > math.pi/2 then return false, 'INVALID_DIRECTION' end
        local epoch = self.reader:context()
        if not epoch then return false, 'NATIVE_UNAVAILABLE' end
        if intent.kind ~= 'auto' and not self.reader:read(intent.time).provider_ready then
            return false, 'NATIVE_UNAVAILABLE'
        end
        self.request_id = self.request_id % 16777215 + 1
        self.mode, self.started = modes[intent.kind], intent.time
        self.expires = self.mode > 1 and intent.time + M.request_seconds or 0
        self.az, self.el, self.powered, self.epoch = intent.az, intent.el, true, epoch
        if not self:publish(intent.time) then self.mode = 0; return false, 'CONTROL_UNAVAILABLE' end
        return true, 'PENDING', self.request_id, epoch
    end
    function s:reset(now)
        self.mode, self.powered, self.started, self.expires = 0, false, 0, 0
        self.az, self.el = 0, 0
        self.clock, self.epoch = nil, nil
        self:publish(now)
        return self.reader:withdraw('CANCELLED')
    end
    return s
end
return M
