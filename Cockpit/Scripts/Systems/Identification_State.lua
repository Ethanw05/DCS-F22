-- GPL-3.0-or-later. Native ownship responder status.
local M = {}
function M.responder(get, put)
    local supply = dofile(LockOn_Options.script_path..'Systems/EW_Power.lua').new(get)
    local native = dofile(LockOn_Options.script_path..'Systems/IFF_Native_State.lua').new(get)
    local state = { requested = true, ready = false, host_ready = false }
    function state:publish()
        put('F22_IFF_RESPONDER_HOST_READY', self.host_ready and 1 or 0)
        put('F22_IFF_RESPONDER_REQUESTED', self.requested and 1 or 0)
        put('F22_IFF_RESPONDER_READY', self.ready and 1 or 0)
        put('F22_IFF_RESPONDER_SUPPLY_VALID', supply.valid and 1 or 0)
        put('F22_IFF_RESPONDER_PHYSICAL_OWNER', supply.snapshot.owned and 1 or 0)
        put('F22_IFF_RESPONDER_STATUS', not self.requested and 0 or not self.clock and 4
            or not supply.valid and 3 or not supply.electrical and 2 or self.ready and 1 or 5)
        -- The shared native service supplies no emergency-code or incoming
        -- interrogation event, so none is published.
    end
    function state:update(now)
        local valid = type(now) == 'number' and now >= 0 and now < 1e9
        supply:update()
        self.clock = valid and now or nil
        local result = native:read(now)
        self.host_ready = valid and result.provider_ready and result.available
        self.ready = self.host_ready and self.requested and supply.electrical and result.responder_applied
        self:publish()
    end
    function state:command(command)
        local now = self.clock
        if type(get_model_time) == 'function' then
            local ok, value = pcall(get_model_time)
            now = ok and value or nil
        end
        if command == 11130 then self.requested = not self.requested end
        self:update(now)
    end
    state:update(0)
    return state
end
return M
