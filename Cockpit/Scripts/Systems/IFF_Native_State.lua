-- GPL-3.0-or-later. Read-only coherent native IFF result admission.
local M = { maximum = 64 }
local fields = {'SEQUENCE','SCHEMA','EPOCH','TIME','AVAILABLE','ACTIVE','REASON',
    'REQUEST','RADAR_GENERATION','COUNT','RESPONDER_APPLIED','API_REASON','PHYSICAL_GENERATION'}
local row_fields = {'TRACK','REQUEST','RADAR_GENERATION','RECEIVED_TIME',
    'RAW_STATUS','IDENTITY','IDENTITY_TIME_KNOWN','IDENTITY_TIME'}
local physical_fields = {'EFM_POWER_OWNER','EFM_PHYSICAL_VALID','EFM_PHYSICAL_GENERATION',
    'EFM_PHYSICAL_STAMP','EFM_PHYSICAL_CLOCK_KIND','F22_AP_CLOCK','F22_ELECTRICAL_VALID','MAIN_POWER',
    'EFM_PHYSICAL_WORLD_STAMP','EFM_PHYSICAL_WORLD_CLOCK_KIND'}
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(math.huge)
local function integer(v, maximum)
    return finite(v) and v >= 0 and v <= maximum and v % 1 == 0
end
local function flag(v) return v == 0 or v == 1 end
M.finite, M.integer = finite, integer -- Shared with IFF_Provider and Radar_IFF.
local function current(now, stamp, lease)
    return finite(now) and now >= 0 and finite(stamp) and stamp >= 0
        and now - stamp >= -.05 and now - stamp <= lease
end
local function header_valid(h, now)
    if not integer(h.SEQUENCE, 16777214) or h.SEQUENCE < 2 or h.SEQUENCE % 2 ~= 0 then return false end
    if h.SCHEMA ~= 2 or not integer(h.EPOCH, 4294967295) or h.EPOCH < 1 then return false end
    if not current(now, h.TIME, .5) or not integer(h.COUNT, M.maximum) then return false end
    return integer(h.REQUEST, 16777215) and integer(h.RADAR_GENERATION, 16777215)
        and integer(h.PHYSICAL_GENERATION, 4294967295)
end
local function status_valid(h)
    return flag(h.AVAILABLE) and flag(h.ACTIVE) and flag(h.RESPONDER_APPLIED)
        and integer(h.REASON, 5) and integer(h.API_REASON, 3)
end
local function row_valid(row, h, now)
    if not integer(row.TRACK, 4294967295) or row.TRACK < 1 then return false end
    if row.REQUEST ~= h.REQUEST or row.RADAR_GENERATION ~= h.RADAR_GENERATION then return false end
    if not current(now, row.RECEIVED_TIME, 1.5) or not integer(row.RAW_STATUS, 3) then return false end
    if row.IDENTITY ~= -1 and row.IDENTITY ~= 1 then return false end
    return row.IDENTITY_TIME_KNOWN == 0 and row.IDENTITY_TIME == -100
        and (row.IDENTITY ~= 1 or row.RAW_STATUS == 1)
end
local function physical_valid(p, h, now)
    if h.AVAILABLE == 0 then return h.ACTIVE == 0 and h.COUNT == 0 and h.RESPONDER_APPLIED == 0 end
    local generation = p.EFM_PHYSICAL_GENERATION
    return p.EFM_POWER_OWNER == 1 and p.EFM_PHYSICAL_VALID == 1 and generation == h.PHYSICAL_GENERATION
        and generation >= 1 and integer(generation, 4294967295) and p.EFM_PHYSICAL_CLOCK_KIND == 1
        and current(p.F22_AP_CLOCK, p.EFM_PHYSICAL_STAMP, .25)
        and p.F22_ELECTRICAL_VALID == 1 and p.MAIN_POWER == 1 and p.EFM_PHYSICAL_WORLD_CLOCK_KIND == 2
        and current(now, p.EFM_PHYSICAL_WORLD_STAMP, .25)
end
function M.new(get)
    local s = { get = get, names = {}, row_names = {}, header = {}, staging = {},
        physical = {}, physical_after = {},
        value = {schema = 2, provider_ready = false, available = false, rows = {}, count = 0} }
    for _, key in ipairs(fields) do
        s.names[key] = 'F22_IFF_NATIVE_'..key
        get(s.names[key]) -- Bind all parameter storage during construction.
    end
    for _, name in ipairs(physical_fields) do get(name) end
    for index = 1, M.maximum do
        local names, record = {}, {}
        for _, key in ipairs(row_fields) do
            names[key] = string.format('F22_IFF_NATIVE_%02d_%s', index, key)
            get(names[key])
        end
        s.row_names[index], s.staging[index] = names, record
        s.value.rows[index] = {}
    end
    function s:context()
        local seq, schema, epoch = get(self.names.SEQUENCE), get(self.names.SCHEMA), get(self.names.EPOCH)
        if not integer(seq, 16777214) or seq < 2 or seq % 2 ~= 0 or schema ~= 2 then return end
        if not integer(epoch, 4294967295) or epoch < 1 then return end
        if seq == get(self.names.SEQUENCE) and epoch == get(self.names.EPOCH) then return epoch end
    end
    function s:withdraw(reason)
        local v = self.value
        v.provider_ready, v.available, v.active, v.responder_applied = false, false, false, false
        v.status, v.count, v.identity, v.identity_known = reason, 0, -1, false
        v.epoch, v.request, v.radar_generation, v.physical_generation = 0, 0, 0, 0
        v.received, v.reason, v.api_reason = nil, nil, nil
        return v
    end
    function s:read(now)
        self:withdraw('NATIVE_UNAVAILABLE')
        local h, v = self.header, self.value
        h.SEQUENCE = get(self.names.SEQUENCE) -- Commit marker precedes every protected field.
        for _, name in ipairs(physical_fields) do self.physical[name] = get(name) end
        for _, key in ipairs(fields) do if key ~= 'SEQUENCE' then h[key] = get(self.names[key]) end end
        if not header_valid(h, now) or not status_valid(h) then return v end
        if not physical_valid(self.physical, h, now) then return v end
        for index = 1, h.COUNT do
            local row = self.staging[index]
            for _, key in ipairs(row_fields) do row[key] = get(self.row_names[index][key]) end
            if not row_valid(row, h, now) then return v end
            for other = 1, index - 1 do if self.staging[other].TRACK == row.TRACK then return v end end
        end
        for _, name in ipairs(physical_fields) do
            self.physical_after[name] = get(name)
            if self.physical_after[name] ~= self.physical[name] then return v end
        end
        if h.SEQUENCE ~= get(self.names.SEQUENCE) or h.EPOCH ~= get(self.names.EPOCH) then return v end
        v.provider_ready, v.available, v.active = true, h.AVAILABLE == 1, h.ACTIVE == 1
        v.epoch, v.request, v.radar_generation, v.physical_generation = h.EPOCH, h.REQUEST,
            h.RADAR_GENERATION, h.PHYSICAL_GENERATION
        v.responder_applied, v.count, v.received = h.RESPONDER_APPLIED == 1, h.COUNT, h.TIME
        v.reason, v.api_reason = h.REASON, h.API_REASON
        v.status = v.available and 'READY' or 'NATIVE_UNAVAILABLE'
        for index = 1, h.COUNT do
            local raw, row = self.staging[index], v.rows[index]
            row.source, row.request, row.radar_generation = raw.TRACK, raw.REQUEST, raw.RADAR_GENERATION
            row.received, row.raw_status, row.friendly = raw.RECEIVED_TIME, raw.RAW_STATUS, raw.IDENTITY == 1
            row.identity_time, row.identity_known = nil, false
        end
        return v
    end
    return s
end
return M
