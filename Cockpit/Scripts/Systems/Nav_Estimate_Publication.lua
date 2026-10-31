-- GPL-3.0-or-later. Publication of the existing INS owner, never another estimator.
-- World/model seconds, world north/up/east metres and metres/second. The INS
-- estimate clock remains spawn-relative and is mapped through ONE physical sample.
local M = { maximum_age = .15, maximum_capture = .01, maximum_mapping_offset = .05 }
M.__index = M
local maximum_sequence, maximum_epoch = 16777214, 16777215
local fields = {
    "SCHEMA", "SEQUENCE", "VALID", "CLOCK_KIND", "CHANNEL", "PHYSICAL_GENERATION", "SOURCE_EPOCH",
    "POSITION_TIME", "ESTIMATE_CLOCK", "VELOCITY_TIME", "PHYSICAL_CLOCK", "CAPTURE_BEGIN", "CAPTURE_END",
    "N", "E", "U", "VN", "VE", "VU", "POSITION_UNCERTAINTY_M", "HEADING_UNCERTAINTY_RAD",
    "TIME_UNCERTAINTY_S", "VELOCITY_VALID", "AIDING",
}
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end
local function clock(value)
    return finite(value) and value >= 0 and value < 1e9
end
local function identity(value)
    return finite(value) and value >= 1 and value <= 4294967295 and value % 1 == 0
end
local function bounded(value, limit)
    return finite(value) and math.abs(value) <= limit
end
local function estimate_valid(value, input)
    return value.valid == true and identity(value.generation) and value.generation == input.generation
        and clock(value.clock) and value.clock == input.now
        and bounded(value.n, 1e7) and bounded(value.e, 1e7) and bounded(value.alt, 1e6)
        and finite(value.error) and value.error >= 0 and value.error <= 1e6
        and finite(value.heading_error) and value.heading_error >= 0 and value.heading_error <= 180
end
local function physical_valid(kinematics, generation)
    if type(kinematics) ~= "table" then return false end
    local physical = kinematics.physical
    if not physical or not physical.valid or not kinematics.valid then return false end
    local p = physical.values
    return physical.generation == generation and kinematics.generation == generation
        and p.EFM_PHYSICAL_WORLD_CLOCK_KIND == 2 and clock(p.EFM_PHYSICAL_WORLD_STAMP)
        and clock(physical.stamp) and bounded(kinematics.vn, 2000)
        and bounded(kinematics.ve, 2000) and bounded(kinematics.vu, 2000)
end
local function observation_time(value, observed, physical)
    local first, last = observed.world_begin, observed.world_end
    if not clock(first) or not clock(last) or last < first or last - first > M.maximum_capture then return end
    local stamp = physical.values.EFM_PHYSICAL_WORLD_STAMP
    local offset = value.clock - physical.stamp
    if math.abs(offset) > M.maximum_mapping_offset then return end
    local mapped = stamp + offset
    if not clock(mapped) or mapped > last or last - mapped > M.maximum_mapping_offset then return end
    if stamp > last or last - stamp > M.maximum_age then return end
    return mapped, math.max(math.abs(mapped - first), math.abs(mapped - last))
end
function M.new(get, put)
    local self = setmetatable({ put = put, keys = {}, sequence = 0, epoch = 1,
        records = { {}, {} }, available = false }, M)
    for index = 1, #fields do
        local field = fields[index]
        self.keys[field] = "F22_NAV_ESTIMATE_" .. field
        get(self.keys[field])
    end
    put(self.keys.SEQUENCE, 1)
    for index = 1, #fields do
        local field = fields[index]
        if field ~= "SEQUENCE" then put(self.keys[field], 0) end
    end
    put(self.keys.SCHEMA, 1); put(self.keys.SEQUENCE, 0)
    return self
end
local function advance_epoch(self)
    if self.epoch >= maximum_epoch then self.exhausted = true; return false end
    self.epoch = self.epoch + 1
    return true
end
function M:reset()
    advance_epoch(self)
    for index = 1, 2 do self.records[index].valid = false; self.records[index].clock = nil end
    self.channel, self.generation, self.last_world = nil, nil, nil
    self.available = false
    self:publish(nil, nil, nil)
end
local function unchanged(record, value)
    return record.n == value.n and record.e == value.e and record.alt == value.alt
        and record.error == value.error and record.heading_error == value.heading_error
        and record.aiding == (value.aiding == true)
end
function M:observe(index, value, input, observed, kinematics)
    local record = self.records[index]
    if not record then return false end
    if not estimate_valid(value, input) or not physical_valid(kinematics, value.generation) then
        record.valid = false; return false
    end
    if record.generation == value.generation and record.clock == value.clock then
        -- The existing aided estimator can change coordinates at dt=0. Never
        -- label those changed coordinates with an older observation timestamp.
        record.valid = record.valid and unchanged(record, value)
        return record.valid
    end
    if record.clock and value.clock < record.clock then self.rollback_pending = true end
    local stamp, uncertainty = observation_time(value, observed, kinematics.physical)
    record.valid = false
    if not stamp then return false end
    record.clock, record.generation = value.clock, value.generation
    record.n, record.e, record.alt = value.n, value.e, value.alt
    record.error, record.heading_error, record.aiding = value.error, value.heading_error, value.aiding == true
    record.time, record.time_uncertainty = stamp, uncertainty
    record.capture_begin, record.capture_end = observed.world_begin, observed.world_end
    record.velocity_time = kinematics.physical.values.EFM_PHYSICAL_WORLD_STAMP
    record.physical_clock = kinematics.physical.stamp
    record.vn, record.ve, record.vu = kinematics.vn, kinematics.ve, kinematics.vu
    record.valid = true
    return true
end
local function source_transition(self, channel, generation, now)
    local changed = channel ~= self.channel or generation ~= self.generation
    local rollback = self.rollback_pending or clock(now) and self.last_world and now < self.last_world
    self.rollback_pending = false
    if changed or rollback then advance_epoch(self) end
    if rollback then
        for index = 1, 2 do self.records[index].valid = false end
    end
    self.channel, self.generation = channel, generation
    if clock(now) then self.last_world = now end
end
local function fresh_record(record, now)
    if not record or not record.valid or not clock(now) then return false end
    local position_age, velocity_age = now - record.time, now - record.velocity_time
    return position_age >= 0 and position_age <= M.maximum_age
        and velocity_age >= 0 and velocity_age <= M.maximum_age
        and now >= record.capture_end and now - record.capture_end <= M.maximum_age
end
local function begin(self)
    if self.sequence >= maximum_sequence then
        self.put(self.keys.SEQUENCE, maximum_sequence + 1)
        self.put(self.keys.VALID, 0)
        return false
    end
    self.put(self.keys.SEQUENCE, self.sequence + 1)
    self.put(self.keys.VALID, 0)
    return true
end
local function payload(self, record)
    local put, k = self.put, self.keys
    put(k.POSITION_TIME, record.time); put(k.ESTIMATE_CLOCK, record.clock)
    put(k.VELOCITY_TIME, record.velocity_time); put(k.PHYSICAL_CLOCK, record.physical_clock)
    put(k.CAPTURE_BEGIN, record.capture_begin); put(k.CAPTURE_END, record.capture_end)
    put(k.N, record.n); put(k.E, record.e); put(k.U, record.alt)
    put(k.VN, record.vn); put(k.VE, record.ve); put(k.VU, record.vu)
    put(k.POSITION_UNCERTAINTY_M, record.error)
    put(k.HEADING_UNCERTAINTY_RAD, math.rad(record.heading_error))
    put(k.TIME_UNCERTAINTY_S, record.time_uncertainty)
    put(k.VELOCITY_VALID, 1); put(k.AIDING, record.aiding and 1 or 0)
end
function M:publish(reference, kinematics, now)
    local channel = reference and reference.valid and reference.values.SOURCE or nil
    local generation = reference and reference.valid and reference.currentness.generation or nil
    source_transition(self, channel, generation, now)
    local record = channel and self.records[channel] or nil
    local valid = not self.exhausted and reference and reference.valid
        and reference.values.POSITION_READY == 1 and reference.values.POWER == 1
        and record and record.generation == generation and fresh_record(record, now)
        and physical_valid(kinematics, generation)
    if self.available and not valid then advance_epoch(self) end
    self.available = valid == true and not self.exhausted
    if not begin(self) then return false end
    local put, k = self.put, self.keys
    put(k.SCHEMA, 1); put(k.CLOCK_KIND, 2); put(k.SOURCE_EPOCH, self.epoch)
    put(k.CHANNEL, channel or 0); put(k.PHYSICAL_GENERATION, generation or 0)
    if self.available then payload(self, record) end
    put(k.VALID, self.available and 1 or 0)
    self.sequence = self.sequence + 2
    put(k.SEQUENCE, self.sequence)
    return self.available
end
return M
