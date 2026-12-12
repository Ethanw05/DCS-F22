-- GPL-3.0-or-later. Simulated host-position aid, not a satellite receiver model.
local Currentness = dofile(LockOn_Options.script_path .. 'Systems/Sensor_Freshness.lua')
local Physical = dofile(LockOn_Options.script_path .. 'Systems/Physical_Snapshot.lua')
local M = {}
M.__index = M

function M.new()
    return setmetatable({ currentness = Currentness.new(), time = -1, age = -1 }, M)
end

function M:reset()
    self.currentness:reset()
    self.time, self.age, self.valid = -1, -1, false
    self.last_fix_world, self.last_clock, self.progress_world, self.generation = nil, nil, nil, nil
end

function M:update(physical, clock, position_valid, powered, failed)
    local now = Currentness.clock()
    local current = self.currentness:update(physical, now)
    local clock_valid = Physical.finite(clock) and clock >= 0 and clock < 1e9
    local reset = not powered or not clock_valid or not now
        or self.last_fix_world and now < self.last_fix_world
        or self.last_clock and clock < self.last_clock
        or self.generation and physical.valid and physical.generation ~= self.generation
    if reset then
        self.time, self.age, self.last_fix_world = -1, -1, nil
        self.last_clock, self.progress_world = nil, nil
    end
    self.valid = false
    if not powered or not clock_valid or not now then return self end
    if self.last_clock == nil or clock > self.last_clock then
        self.progress_world = now
    end
    self.last_clock = clock
    if physical.valid then self.generation = physical.generation end
    -- Also detect a stopped avionics clock when a producer still publishes
    -- world timestamps. The lease is the shared adapter policy, not real GPS accuracy.
    local progressing = self.progress_world and now >= self.progress_world
        and now - self.progress_world <= Physical.maximum_age
    self.valid = not reset and current and progressing and position_valid and not failed or false
    if self.valid then
        self.time, self.last_fix_world = clock, now
    end
    self.age = self.last_fix_world and math.max(0, now - self.last_fix_world) or -1
    return self
end

return M
