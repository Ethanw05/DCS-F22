-- GPL-3.0-or-later. Independent identity evidence and native ownship responder status.
local M = {}
local function time_known(observation, sensor)
    if sensor == 'datalink' then return observation.observation_known == true end
    if sensor == 'radar' then return observation.identity_known == true end
    return sensor == 'rf' and observation.identity_time ~= nil
end
local function donor_evidence(track, observation, evidence)
    evidence.reporter, evidence.source = observation.reporter, observation.source
    evidence.epoch, evidence.link = observation.epoch, observation.link
    track.donor_identity_evidence = track.donor_identity_evidence or {}
    if #track.donor_identity_evidence < 64 then
        track.donor_identity_evidence[#track.donor_identity_evidence + 1] = evidence
    end
end
function M.evidence(track, observation, sensor)
    if not observation.friendly and not observation.hostile then return end
    track.identity_evidence = track.identity_evidence or {}
    track.identity_evidence[sensor] = { friendly = observation.friendly,
        hostile = observation.hostile, time = observation.identity_time or observation.time,
        hostile_time = observation.hostile_time or observation.identity_time or observation.time,
        time_known = time_known(observation, sensor),
        received = observation.received,
        kind = sensor == 'datalink' and 2 or 1 } -- 1 simulator-assisted, 2 donor.
    if sensor == 'datalink' then
        donor_evidence(track, observation, track.identity_evidence[sensor])
    end
    track.friendly_protected = track.friendly_protected or observation.friendly
    track.hostile_evidence = track.hostile_evidence or observation.hostile
    track.identity_conflict = track.friendly_protected and track.hostile_evidence or false
end
function M.responder(get, put)
    local supply = dofile(LockOn_Options.script_path..'Systems/EW_Power.lua').new(get)
    local native = dofile(LockOn_Options.script_path..'Systems/IFF_Native_State.lua').new(get)
    local state = { requested = true, emergency = false, ready = false, host_ready = false }
    function state:publish()
        put('F22_IFF_RESPONDER_SIMULATED', 0)
        put('F22_IFF_RESPONDER_HOST_READY', self.host_ready and 1 or 0)
        put('F22_IFF_RESPONDER_REQUESTED', self.requested and 1 or 0)
        put('F22_IFF_RESPONDER_READY', self.ready and 1 or 0)
        put('F22_IFF_RESPONDER_SUPPLY_VALID', supply.valid and 1 or 0)
        put('F22_IFF_RESPONDER_PHYSICAL_OWNER', supply.snapshot.owned and 1 or 0)
        put('F22_IFF_RESPONDER_STATUS', not self.requested and 0 or not self.clock and 4
            or not supply.valid and 3 or not supply.electrical and 2 or self.ready and 1 or 5)
        -- The shared native service supplies no emergency-code or incoming
        -- interrogation event. Retain pilot intent without inventing either effect.
        put('F22_IFF_RESPONDER_EMERGENCY_REQUESTED', self.emergency and 1 or 0)
        put('F22_IFF_RESPONDER_EMERGENCY', 0)
        put('F22_IFF_REPLY_SEQUENCE', 0)
        put('F22_IFF_REPLY_TIME', 0)
        put('F22_IFF_REPLY_RECENT', 0)
    end
    function state:update(now)
        local valid = type(now) == 'number' and now >= 0 and now < 1e9
        local generation = supply.snapshot.generation
        supply:update()
        local replaced = generation > 0 and generation ~= supply.snapshot.generation
        if self.clock and (not valid or now < self.clock) then
            self.emergency = false
        end
        if replaced then self.emergency = false end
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
        self:update(now)
        if command == 11130 then self.requested = not self.requested
        elseif command == 11131 then self.emergency = not self.emergency
        end
        self:update(now)
    end
    state:update(0)
    return state
end
return M
