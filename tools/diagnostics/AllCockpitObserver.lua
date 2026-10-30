-- GPL-3.0-or-later. Read-only cockpit observer; pilot inputs come from real UI.
-- Scene requests may spawn actors/reslot. No SetCommand, parameter writes or
-- hidden control changes are permitted in this observer.
local M = {fields={"F22_AP_ROLL_MODE", "F22_AP_HEADING", "F22_AP_VS", "F22_AP_SPEED",
    "EFM_PHYSICAL_VALID", "EFM_PHYSICAL_GENERATION", "EFM_WEIGHT_ON_WHEELS",
    "F22_AP_MACH", "F22_AP_AT", "F22_AP_MACH_HOLD", "F22_NAV_SEQUENCE_VISIBLE",
    "F22_NAV_SCALE_NM", "F22_NAV_SOURCE", "F22_NAV_OBS", "F22_SMS_PROFILE", "F22_SMS_QUANTITY",
    "F22_SMS_PAIR", "F22_SMS_INTERVAL_MODE", "F22_SMS_SPACING_FT", "F22_SMS_INTERVAL_MS",
    "F22_SMS_ENTRY_FIELD", "F22_SMS_ENTRY_VALUE", "F22_SMS_ENTRY_LENGTH", "F22_SMS_ENTRY_ERROR",
    "F22_SMS_ENTRY_ERROR_TEXT", "F22_SMS_WEAPON_TEXT", "F22_SMS_MODE_TEXT", "F22_SMS_STATUS_TEXT",
    "F22_RADAR_IFF_AUTO", "F22_RADAR_IFF_REQUEST", "F22_RADAR_IFF_REMAINING",
    "F22_RADAR_IFF_REQUESTED", "F22_RADAR_IFF_PROVIDER_READY", "F22_RADAR_IFF_ON",
    "F22_RADAR_IFF_PENDING", "F22_RADAR_IFF_REASON", "F22_RADAR_IFF_UNAVAILABLE",
    "F22_IFF_RESPONDER_REQUESTED", "F22_IFF_RESPONDER_READY", "F22_IFF_RESPONDER_HOST_READY",
    "F22_IFF_RESPONDER_SUPPLY_VALID", "F22_IFF_RESPONDER_PHYSICAL_OWNER",
    "F22_IFF_RESPONDER_STATUS"}, cases={}}
local root = lfs.writedir() .. "Scripts/F22ConvoyTest/"
local fixtures = {air=true,ground=true,sea=true,navigation=true,emitters=true,missile=true}
local statuses = {PASS=true,FAIL=true,SKIP=true,ERROR=true}
local function write(path, value)
    local file = assert(io.open(path, "w"))
    local result, err = file:write(value)
    file:close()
    assert(result ~= false and err == nil, tostring(err or "observer write failed"))
end
function M.new(owner)
    owner.driver = {cases={},results={},index=1}
    local self = setmetatable({owner=owner,sequence=0,seen={},phase="unknown",count=0}, {__index=M})
    write(root .. "cockpit-session.txt", owner.base)
    write(root .. "cockpit-request.txt", "0|IDLE|\n")
    write(root .. "cockpit-ack.txt", "0|READY|" .. owner.base)
    return self
end
function M:finish(status, reason, now)
    assert(self.active and statuses[status], "no active cockpit case or invalid verdict")
    if status == "PASS" then
        assert(now > self.started and self.observations >= 2, "case needs observed frames")
    end
    local result = {id=self.active,status=status,reason=reason,started=self.started,
        ended=now,phase=self.phase}
    self.owner.driver.results[#self.owner.driver.results+1] = result
    self.owner:record(result)
    self.active = nil
end
function M:begin(identifier, now)
    assert(not self.active and not self.seen[identifier], "active or repeated cockpit case")
    assert(identifier:match("^cockpit%.[%w_.-]+$") and #identifier <= 100, "invalid case name")
    assert(self.count < 256, "cockpit case capacity")
    self.count = self.count + 1
    self.seen[identifier], self.active, self.started = true, identifier, now
    self.observations = 0
    self.owner:record({id=identifier,status="RUNNING",started=now,phase=self.phase})
end
function M:scene(action, argument)
    assert(not self.active, "finish cockpit case before changing test scene")
    if action == "FIXTURE" then
        assert(fixtures[argument], "unknown scene fixture")
        assert(self.owner:mission("return F22SuiteFixture.activate('" .. argument .. "',true)") == "OK",
            "scene fixture unavailable")
    else
        assert(argument == "air" or argument == "approach", "unknown player slot")
        DCS.setPlayerUnit(argument == "air" and 500 or 501)
        self.owner.resume_slot = true
        self.owner.ready_at = DCS.getModelTime() + 15
        self.phase, self.explicit_phase = argument, true
    end
end
function M:request(text, now)
    assert(type(now) == "number" and now == now and now >= 0 and now < 1e12, "invalid observer clock")
    assert(not self.clock or now >= self.clock, "observer clock reversed")
    self.clock = now
    local sequence, action, argument, detail = text:match("^(%d+)|([A-Z]+)|([^|\r\n]*)|?([^\r\n]*)\r?\n?$")
    sequence = tonumber(sequence)
    assert(sequence and sequence <= 10000, "invalid observer request")
    assert(action == "END" or detail == "", "unexpected observer request detail")
    assert(action ~= "FINISH" or argument == "", "unexpected finish argument")
    if sequence <= self.sequence then return end
    assert(sequence == self.sequence + 1, "observer request skipped acknowledgement")
    if action == "BEGIN" then self:begin(argument, now)
    elseif action == "END" then self:finish(argument, detail, now)
    elseif action == "FIXTURE" or action == "SLOT" then self:scene(action, argument)
    elseif action == "FINISH" then
        assert(not self.active and self.count > 0, "unfinished or empty cockpit test")
        self.owner:report(); DCS.setPause(true)
    else error("unknown observer request") end
    self.sequence = sequence
    write(root .. "cockpit-ack.txt", sequence .. "|OK|" .. action .. "|" .. tostring(now))
end
function M:observe_phase(sample)
    -- Requested slot labels remain explicit; infer only otherwise-unspecified
    -- idle phases from the coherent physical snapshot, never from case names.
    if self.active or self.explicit_phase then return end
    self.phase = "unknown"
    local generation = sample.EFM_PHYSICAL_GENERATION
    if sample.EFM_PHYSICAL_VALID ~= 1 or type(generation) ~= "number"
        or generation <= 0 or generation >= 1e12 or generation % 1 ~= 0 then return end
    if sample.EFM_WEIGHT_ON_WHEELS == 0 then self.phase = "air"
    elseif sample.EFM_WEIGHT_ON_WHEELS == 1 then self.phase = "ground" end
end
function M:tick(sample)
    self:observe_phase(sample)
    -- Capture the ending frame under its current case before accepting END.
    if self.active then
        if self.active:match("^cockpit%.weapons%.") then self.owner:mission_sample(sample) end
        self.owner:observe(sample, self.active)
        self.observations = self.observations + 1
    end
    self.owner:latest(sample)
    local file = assert(io.open(root .. "cockpit-request.txt", "r"))
    local text = file:read(1025); file:close()
    assert(text and #text <= 1024, "oversized observer request")
    self:request(text, sample.time)
    if not self.owner.done then
        write(root .. "cockpit-status.txt", tostring(sample.time) .. "|" .. (self.active or "IDLE"))
    end
end
function M:stop(reason)
    if self.owner.done then return end
    local now = DCS.getModelTime()
    if not self.active then self:begin("cockpit.observer_failure", now) end
    self:finish("ERROR", reason, now)
    self.owner:report()
end
return M
