-- GPL-3.0-or-later. Bounded flight evidence for association and actual link cadence.
-- Two-second snapshots; no disk ownership and no simulator control.
local M = {}
local config = dofile(LockOn_Options.script_path .. 'Systems/Radar_Config.lua')
local order = {'radar','rf','mws','datalink','irst'}
local function emit(text)
    log.write('F22_FUSION', log.INFO, text)
end
local function motion(o)
    return string.format(' vn=%.2f vu=%.2f ve=%.2f velocity_valid=%d ps=%.2f vs=%.2f',
        o.vn or 0, o.vu or 0, o.ve or 0, o.velocity_valid and 1 or 0,
        o.position_sigma_m or -1, o.velocity_sigma_mps or -1)
end
local function identity(o)
    return string.format(' friendly=%d hostile=%d flight=%d signal=%d general=%d range=%.1f',
        o.friendly and 1 or 0, o.hostile and 1 or 0, o.flight and 1 or 0,
        o.signal or 0, o.general or 0, o.range or -1)
end
local function rf_geometry(o)
    if not o.world or not o.bearing_origin then return '' end
    local w, p = o.world, o.bearing_origin
    return string.format(' wx=%.6f wy=%.6f wz=%.6f on=%.1f ou=%.1f oe=%.1f ot=%.3f',
        w[1], w[2], w[3], p.n, p.u, p.e, p.time)
end
local function observation(sensor, o, now)
    emit(string.format('t=%.3f sensor=%s id=%.0f epoch=%.0f fused=%.0f age=%.3f az=%.5f el=%.5f'
        ..' reporter=%.0f link=%.0f ppli=%d known=%d received=%.3f n=%.1f u=%.1f e=%.1f',
        now, sensor, o.source, o.epoch or 0, o.picture_source or 0, now-o.time, o.az, o.el,
        o.reporter or 0, o.link or 0, o.ppli and 1 or 0, o.observation_known and 1 or 0,
        o.received or -1, o.n or 0, o.u or 0, o.e or 0)
        .. motion(o) .. identity(o) .. rf_geometry(o))
end
function M.new(get)
    local s = {last=-100}
    function s:update(now, store)
        if not config.telemetry_enabled or not log or not log.write
            or now>=self.last and now-self.last<2 then return end
        self.last = now
        emit(string.format('t=%.3f epoch=%.0f tracks=%d rx=%.0f raw=%.0f rejected=%.0f'
            ..' newest_receive_age=%.3f oldest_receive_age=%.3f'
            ..' accepted=%.0f capacity_dropped=%.0f capacity_evicted=%.0f',
            now, store.epoch, #store.contacts, get('F22_DATALINK_RX_MESSAGES'),
            get('F22_DATALINK_RAW_MESSAGES'), get('F22_DATALINK_REJECTED'),
            get('F22_DATALINK_NEWEST_RECEIVE_AGE'),
            get('F22_DATALINK_OLDEST_RECEIVE_AGE'),
            get('F22_DATALINK_ACCEPTED_REPORTS'),get('F22_DATALINK_CAPACITY_DROPPED'),
            get('F22_DATALINK_CAPACITY_EVICTED')))
        local count = 0
        emit(string.format('t=%.3f l16_ready=%.0f l16_enabled=%.0f ppli_submitted=%.0f'
            ..' tx_failures=%.0f last_submit_age=%.3f', now,
            get('F22_LINK16_TX_READY'), get('F22_LINK16_TX_ENABLED'),
            get('F22_LINK16_PPLI_SUBMITTED'),
            get('F22_LINK16_TX_FAILURES'), get('F22_LINK16_LAST_SUBMIT_AGE')))
        for _, sensor in ipairs(order) do
            local batch = store.batches[sensor]
            for _, o in pairs(batch and batch.contacts or {}) do
                if count<176 then observation(sensor, o, now); count=count+1 end
            end
        end
        for i=1,math.min(64,#store.contacts) do
            local t = store.contacts[i]
            emit(string.format('t=%.3f track=%.0f mask=%.0f affiliation=%d conflict=%d direction=%s',
                now, t.source, t.mask, t.affiliation, t.identity_conflict and 1 or 0,
                t.direction_sensor or 'none'))
        end
    end
    return s
end
return M
