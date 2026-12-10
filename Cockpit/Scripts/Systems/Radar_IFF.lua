-- GPL-3.0-or-later. Saved IFF intent and matched native replies for owned tracks.
local Provider = dofile(LockOn_Options.script_path..'Systems/IFF_Provider.lua')
local M = {request_seconds = Provider.request_seconds, maximum = 64}
local Reader = dofile(LockOn_Options.script_path..'Systems/IFF_Native_State.lua')
local finite, integer = Reader.finite, Reader.integer
local function packet(value)
    if type(value) ~= 'table' or value.schema ~= 2 or value.provider_ready ~= true then return false end
    if type(value.available) ~= 'boolean' or type(value.active) ~= 'boolean' then return false end
    if not integer(value.epoch, 4294967295) or value.epoch < 1 then return false end
    return integer(value.request, 16777215) and integer(value.count, M.maximum)
        and type(value.rows) == 'table'
end
local function row_matches(row, state, generation, now)
    if type(row) ~= 'table' or row.friendly ~= true or row.raw_status ~= 1 then return false end
    if row.request ~= state.accepted_request or row.radar_generation ~= generation then return false end
    if not integer(row.source, 4294967295) or row.source < 1 then return false end
    return finite(row.received) and row.received >= 0 and now - row.received >= -.05
        and now - row.received <= 1.5 and row.identity_known == false and row.identity_time == nil
end
local function apply_row(state, computer, row, generation, now)
    if not row_matches(row, state, generation, now) then return end
    local track = computer:source(row.source)
    if not track or track.measurement_source ~= 2 or track.association_valid ~= true then return end
    track.iff_friend_until = math.max(track.iff_friend_until or 0, row.received + 30)
    track.iff, track.iff_identity_unknown = 1, true
    track.iff_received, track.iff_request, track.iff_epoch = row.received, row.request, state.context
    track.iff_radar_generation = generation
end
-- The CNI owner (CNI_Functions.lua) inhibits the interrogator when the pilot
-- selects no interrogation mode or the CNI system is in backup mode (the
-- interrogator is not part of the backup function set). 0/absent = permitted.
local function inhibited(provider)
    if type(provider.get) ~= 'function' then return false end
    local ok, value = pcall(provider.get, 'F22_CNI_IFFI_INHIBIT')
    return ok and value == 1
end
function M.new(instance)
    local s = {provider = instance or Provider.new(), automatic = true, mode = 0,
        started = 0, until_time = 0, clock = 0, az = 0, el = 0, powered = false,
        accepted_request = 0, context = 0, auto_attempted = false, retry_after = 0,
        request_intent = {}, provider_ready = false, available = false}
    function s:refresh(now)
        local ok, value = pcall(self.provider.sample, self.provider, now)
        self.provider_ready = ok and packet(value) or false
        self.available = self.provider_ready and value.available or false
        self.active = self.available and value.active or false
        self.reply = self.provider_ready and value or nil
        self.status = self.available and 'READY' or 'NATIVE_UNAVAILABLE'
        self.identity, self.identity_known = -1, false
    end
    function s:context_now()
        local ok, value = pcall(self.provider.context, self.provider)
        if ok and integer(value, 4294967295) and value >= 1 then return value end
        return 0
    end
    function s:cancel(now)
        self.mode, self.started, self.until_time, self.accepted_request = 0, 0, 0, 0
        self.auto_attempted, self.retry_after = false, 0
        local ok = pcall(self.provider.reset, self.provider, now)
        if not ok then self.status = 'PROVIDER_FAULT' end
    end
    function s:reset(now)
        self:cancel(now)
        self.clock = finite(now) and now >= 0 and now or 0
        self.powered, self.context, self.az, self.el = false, 0, 0, 0
        self:refresh(now)
    end
    function s:attempt(kind, now, az, el)
        local intent = self.request_intent
        intent.kind, intent.time, intent.az, intent.el = kind, now, az, el
        intent.powered, intent.automatic = self.powered, self.automatic
        local ok, accepted, reason, request, epoch = pcall(self.provider.request, self.provider, intent)
        self.accepted_request = 0
        if ok and accepted == true and integer(request, 16777215) and request > 0
            and epoch == self.context then self.accepted_request = request end
        self:refresh(now)
        return self.accepted_request > 0, ok and reason or 'PROVIDER_FAULT'
    end
    function s:requested()
        return self.powered and (self.automatic or self.mode ~= 0)
    end
    function s:enabled()
        local v = self.reply
        return self.powered and self.available and self.active and self.accepted_request > 0
            and v.request == self.accepted_request and v.epoch == self.context or false
    end
    function s:heartbeat(now)
        local ok, written = pcall(self.provider.heartbeat, self.provider, now, self.powered)
        if not ok or written ~= true then self.accepted_request = 0; self.auto_attempted = false end
    end
    function s:automatic_request(now)
        if not self.powered or not self.automatic or self.mode ~= 0 or self.auto_attempted then return end
        if now < self.retry_after then return end
        self.auto_attempted = self:attempt('auto', now, self.az, self.el)
        self.retry_after = now + .5 -- Bounded transport retry; no RF cadence is inferred.
    end
    function s:update(now, powered)
        if not finite(now) or now < 0 then self:reset(nil); return end
        if now < self.clock then self:cancel(now) end
        local context = self:context_now()
        if context ~= self.context then self:cancel(now); self.context = context end
        self.inhibited = inhibited(self.provider)
        self.clock, self.powered = now, powered == true and not self.inhibited
        if not self.powered then self:cancel(now) end
        if self.mode ~= 0 and now > self.until_time then self:cancel(now) end
        self:heartbeat(now)
        self:refresh(now)
        self:automatic_request(now)
    end
    function s:toggle_auto()
        self.automatic, self.auto_attempted = not self.automatic, false
        if not self.automatic and self.mode == 0 then self:cancel(self.clock) end
    end
    function s:request(name, now, az, el)
        if name ~= 'interrogate' and name ~= 'interrogate_los' then return false end
        if not self.powered or not finite(now) or now < 0 then return false end
        if not finite(az) or not finite(el) then return false end
        self.mode = Provider.modes[name] -- F22_RADAR_IFF_REQUEST uses the provider encoding.
        self.started, self.until_time, self.az, self.el = now, now + M.request_seconds, az, el
        self.auto_attempted = false
        return self:attempt(name, now, az, el)
    end
    function s:reconcile(computer, generation, now)
        local count = 0
        for _, track in pairs(computer.tracks) do
            count = count + 1
            if count > M.maximum then return end
            if track.iff_received and (now < track.iff_received - .05
                or track.iff_epoch ~= self.context
                or track.iff_radar_generation ~= generation) then track.iff_friend_until = nil end
            -- Matched native replies are the only identity source for radar tracks.
            local own = finite(track.iff_friend_until) and now < track.iff_friend_until
            track.iff = own and 1 or -1
            track.iff_identity_unknown = own
        end
    end
    function s:apply(computer, generation, now)
        if not integer(generation, 16777215) or not finite(now) or now < 0 then return end
        if self:enabled() and self.reply.radar_generation == generation then
            for index = 1, self.reply.count do
                apply_row(self, computer, self.reply.rows[index], generation, now)
            end
        end
        self:reconcile(computer, generation, now)
    end
    function s:publish(put)
        local enabled = self:enabled()
        put('F22_RADAR_IFF_AUTO', self.automatic and 1 or 0)
        put('F22_RADAR_IFF_INHIBITED', self.inhibited and 1 or 0)
        put('F22_RADAR_IFF_REQUEST', self.mode)
        put('F22_RADAR_IFF_REMAINING', self.mode ~= 0 and math.max(0, self.until_time - self.clock) or 0)
        put('F22_RADAR_IFF_REQUESTED', self:requested() and 1 or 0)
        put('F22_RADAR_IFF_PROVIDER_READY', self.provider_ready and 1 or 0)
        put('F22_RADAR_IFF_UNAVAILABLE', self.available and 0 or 1)
        put('F22_RADAR_IFF_REASON', self.reply and self.reply.reason or 1)
        put('F22_RADAR_IFF_PENDING', self:requested() and not enabled and self.available and 1 or 0)
        put('F22N_IFF_INTERROGATOR_STATUS', enabled and 1 or 0)
        put('F22_RADAR_IFF_ON', enabled and 1 or 0)
    end
    s:reset(0)
    return s
end
return M
