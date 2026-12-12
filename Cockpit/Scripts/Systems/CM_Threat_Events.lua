-- GPL-3.0-or-later. Fresh native optical threats drive the sole CM executor.
-- One accepted program per observed threat episode; no shot-event or RWR truth input.
local snapshots = dofile(LockOn_Options.script_path .. "Systems/MWS_Snapshot.lua")
local physical = dofile(LockOn_Options.script_path .. "Systems/Physical_Snapshot.lua")
local currentness = dofile(LockOn_Options.script_path .. "Systems/Sensor_Freshness.lua")
local M = { capacity = 32, retirement_seconds = 5 }
local function clear(self)
    for i = 1, M.capacity do
        local slot = self.slots[i]
        slot.source, slot.seen, slot.delivered = 0, 0, false
    end
    self.pending_source = 0
end
local function retire_consent(runner)
    if runner.mode ~= 1 then
        if runner.automatic_request or runner.awaiting then runner:revoke()
        else runner.consent = false end -- A manual program never needs sensor authority.
    end
end
local function fresh_threat(row, now)
    return row.threat and row.decision == 4 and now - row.evidence_time <= .5
end
function M.new(get)
    local self = { get = get, snapshot = snapshots.new(get), slots = {},
        physical = physical.new(get, { "EFM_PHYSICAL_WORLD_STAMP", "EFM_PHYSICAL_WORLD_CLOCK_KIND" }),
        currentness = currentness.new(),
        ready = false, epoch = 0, clock = nil, pending_source = 0 }
    for i = 1, M.capacity do self.slots[i] = {} end
    clear(self)
    self.currentness:reset()
    return setmetatable(self, { __index = M })
end
function M:reset()
    clear(self)
    self.currentness:reset()
    self.ready, self.epoch, self.clock = false, 0, nil
end
local function find_slot(self, source, now)
    local empty
    for i = 1, M.capacity do
        local slot = self.slots[i]
        if slot.source == source then
            -- A source quiet for the retirement gap returns as a new episode.
            if slot.delivered and now - slot.seen > M.retirement_seconds then
                slot.delivered = false
                if log and log.write then -- TEMP VERIFY(09-L4)
                    log.write("F22_VERIFY", log.INFO, string.format(
                        "09-L4 returning source=%.0f gap=%.2f new episode", source, now - slot.seen))
                end
            end
            return slot
        end
        if slot.source == 0 or now - slot.seen > M.retirement_seconds then
            empty = empty or slot
        end
    end
    if empty then
        empty.source, empty.delivered = source, false
        return empty
    end
    -- Full: never evict a current episode and dispense twice.
end
function M:sample(now, powered, runner)
    local packet = self.snapshot:read(now)
    local fresh_physical = self.currentness:update(self.physical:update(), now)
    local valid_clock = type(now) == "number" and now == now and now >= 0 and now < 1e9
    local discontinuity = not valid_clock or self.clock and now < self.clock
        or packet.ready and self.epoch ~= 0 and packet.epoch ~= self.epoch
    if discontinuity then
        retire_consent(runner)
        clear(self)
    end
    self.clock = valid_clock and now or nil
    self.ready = valid_clock and powered and fresh_physical and packet.ready
        and self.get("F22_MWS_POWER") == 1 and self.get("F22_MWS_READY") == 1
    if not self.ready then
        retire_consent(runner)
        self.pending_source = 0
        return
    end
    self.epoch = packet.epoch
    local pending_live = false
    for _, row in ipairs(packet.contacts) do
        if fresh_threat(row, now) then
            if row.source == self.pending_source then pending_live = true end
            local slot = find_slot(self, row.source, now)
            if slot then slot.seen = now end
        end
    end
    if runner.awaiting and not pending_live then
        runner:revoke() -- SEMI approval cannot release for a vanished/held threat.
        self.pending_source = 0
    end
end
function M:dispatch(now, runner, ready)
    if not self.ready or not ready or runner.mode == 1 then return end
    for _, row in ipairs(self.snapshot.contacts) do
        if fresh_threat(row, now) then
            local slot = find_slot(self, row.source, now)
            if slot and not slot.delivered and runner:event(true) then
                slot.delivered = true
                self.pending_source = runner.awaiting and row.source or 0
                return -- At most one program admission per update.
            end
        end
    end
end
return M
