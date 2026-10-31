-- GPL-3.0-or-later. Loaded by the one registered automation hook.
local M = {}
local root = lfs.writedir() .. "Scripts/F22ConvoyTest/"
local function read(path)
    local file = assert(io.open(path, "r"))
    local value = file:read("*a"); file:close(); return value
end
local function quote(value)
    return '"' .. tostring(value):gsub('[%z\1-\31\\"]', function(c)
        return string.format("\\u%04x", string.byte(c))
    end) .. '"'
end
local function object(record)
    local parts = {}
    for key, value in pairs(record) do
        assert(type(value) == "number" or type(value) == "string", "flat JSON required")
        parts[#parts + 1] = quote(key) .. ":" .. (type(value) == "number" and tostring(value) or quote(value))
    end
    return "{" .. table.concat(parts, ",") .. "}"
end
local function write(file, data)
    -- DCS's file wrapper returns no values on success, unlike stock Lua io.
    local result, err = file:write(data)
    assert(result ~= false and err == nil, tostring(err or "file write failed"))
end
local function remote(context, code)
    local ok, value, err = pcall(net.dostring_in, context, code)
    assert(ok and type(value) == "string" and (err == true or err == nil or err == ""), tostring(err or value))
    return value
end
local function decode(text, names)
    local result, index = {}, 0
    for cell in (text .. "|"):gmatch("(.-)|") do
        index = index + 1; assert(index <= #names, "oversized export")
        local value = cell:sub(2)
        if cell:sub(1, 1) == "n" then
            value = tonumber(value)
            assert(value and value == value and math.abs(value) < 1e12, "invalid number")
        else
            assert(cell:sub(1, 1) == "s" and #value <= 512 and #value % 2 == 0
                and not value:find("[^0-9a-f]"), "invalid text")
            value = value:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)
        end
        result[names[index]] = value
    end
    assert(index == #names, "incomplete export")
    return result
end
function M:record(value)
    write(self.journal, object(value) .. "\n"); self.journal:flush()
    log.write("F22_ALL_SYSTEMS", log.INFO, value.id .. " " .. value.status .. " " .. (value.reason or ""))
end
function M:flush()
    if #self.queue == 0 then return end
    local code = table.concat(self.queue, "\n") .. "\nreturn 'OK'"
    self.queue = {}
    assert(remote("export", code) == "OK", "input delivery failed")
end
function M:mission_call(code)
    local script = "local value=(function() " .. code .. " end)(); "
        .. "assert(type(value)=='string'); return value,'F22_PAD'"
    local expression = "local first,second=a_do_script(" .. string.format("%q", script) .. "); return "
        .. (self.mission_shifted and "second" or "first")
    return remote("mission", expression)
end
function M:mission(code)
    if not self.mission_context then
        -- Qualify the host's scalar return convention with harmless sentinels.
        -- Some DCS builds shift results right and drop the last result (ED bug376809).
        local shape = remote("mission", "local a,b,c=a_do_script(\"return 'F22_PROBE','F22_PAD','F22_END'\"); "
            .. "return tostring(a)..'|'..tostring(b)..'|'..tostring(c)")
        assert(shape == "F22_PROBE|F22_PAD|F22_END" or shape == "nil|F22_PROBE|F22_PAD",
            "unsupported mission return contract: " .. shape)
        self.mission_shifted = shape == "nil|F22_PROBE|F22_PAD"
        local probe = "return type(F22SuiteFixture)=='table' and F22SuiteFixture.schema==1 and "
            .. "F22SuiteFixture.ready==true and type(F22SuiteFixture.activate)=='function' and 'READY' or 'ABSENT'"
        local value = self:mission_call(probe)
        assert(value == "READY", "mission fixture environment unavailable: " .. value)
        self.mission_context = "mission"
        log.write("F22_ALL_SYSTEMS", log.INFO, "FIXTURE_CONTEXT mission/a_do_script " .. shape)
    end
    return self:mission_call(code)
end
function M:mission_sample(sample)
    local code = "local f=F22SuiteFixture; assert(f,'fixture unavailable'); "
        .. "return f.count('sdb')..'|'..f.count('aam')..'|'..f.count('gun')"
    local text = self:mission(code)
    local values = {}
    for cell in text:gmatch("[^|]+") do
        local value = tonumber(cell)
        assert(value and value >= 0 and value <= 1000 and value % 1 == 0, "invalid event count")
        values[#values + 1] = value
    end
    assert(#values == 3, "incomplete event counts")
    sample.mission_sdb_shots, sample.mission_aam_shots, sample.mission_gun_bursts = unpack(values)
end
function M:context()
    local owner = self
    local ctx = { fixture = { tacan_channel = 47, tacan_band = 0, ils_khz = 111500 }, data = {} }
    function ctx.scene_probe(enabled, index, part)
        assert(owner.scenario == "sar_scene" and type(enabled) == "boolean"
            and type(index) == "number" and index >= 0 and index < 64 and index % 1 == 0
            and type(part) == "number" and part >= 0 and part <= 2 and part % 1 == 0)
        assert(#owner.queue < 256, "input capacity exceeded")
        owner.queue[#owner.queue + 1] = string.format(
            "get_param_handle('F22_SAR_SCENE_DIAGNOSTIC'):set(%d); "
            .. "get_param_handle('F22_SAR_SCENE_READ_INDEX'):set(%d); "
            .. "get_param_handle('F22_SAR_SCENE_READ_PART'):set(%d)", enabled and 1 or 0, index, part)
    end
    function ctx.scene_capture(enabled, index)
        assert(owner.scenario == "sar_scene" and type(enabled) == "boolean"
            and type(index) == "number" and index >= 0 and index < 8 and index % 1 == 0)
        assert(#owner.queue < 256, "input capacity exceeded")
        owner.queue[#owner.queue + 1] = string.format(
            "get_param_handle('F22_SAR_CAPTURE_DIAGNOSTIC'):set(%d); "
            .. "get_param_handle('F22_SAR_SCENE_READ_INDEX'):set(%d)", enabled and 1 or 0, index)
    end
    function ctx.sar_request(enabled, north, up, east)
        assert(owner.scenario == "sar_scene" and type(enabled) == "boolean")
        for _, value in ipairs({north,up,east}) do
            assert(type(value) == "number" and value == value and math.abs(value) < 3e7)
        end
        assert(#owner.queue < 256, "input capacity exceeded")
        owner.queue[#owner.queue+1] = string.format([[
local prefix='F22_SAR_REQUEST_'
local marker=get_param_handle(prefix..'SEQUENCE')
local sequence=marker:get(); assert(type(sequence)=='number' and sequence%%2==0 and sequence<16000000)
marker:set(sequence+1)
local values={SCHEMA=1,TIME=LoGetModelTime(),ACTIVE=%d,COLLECTION=1,REQUEST=1,GRID=1,WAVEFORM=1,
 ENVIRONMENT=1,N=%.12g,U=%.12g,E=%.12g,RADIUS_M=181,DWELL_S=.02}
for name,value in pairs(values) do get_param_handle(prefix..name):set(value) end
marker:set(sequence+2)
]], enabled and 1 or 0, north, up, east)
    end
    function ctx.surface_probe(enabled, bank)
        assert(owner.scenario == "sar_surface" and type(enabled) == "boolean"
            and (bank == 0 or bank == 1), "invalid surface diagnostic request")
        owner.queue[#owner.queue + 1] = string.format(
            "get_param_handle('F22_SAR_SURFACE_DIAGNOSTIC'):set(%d); "
            .. "get_param_handle('F22_SAR_SURFACE_BANK'):set(%d)", enabled and 1 or 0, bank)
    end
    function ctx.surface_capture(bank)
        assert(owner.scenario == "sar_surface" and (bank == 0 or bank == 1))
        local name = "F22-SAR-Surface-" .. os.date("%Y%m%d-%H%M%S") .. "-" .. bank .. ".png"
        DCS.makeScreenShot(name)
        owner:record({id="sar.surface.screenshot", status="CAPTURED", reason=name})
    end
    function ctx.phase_probe(enabled, first)
        assert(owner.scenario == "sar_phase" and type(enabled) == "boolean"
            and type(first) == "number" and first >= 0 and first <= 4096 and first % 1 == 0,
            "invalid phase diagnostic request")
        owner.queue[#owner.queue + 1] = string.format(
            "get_param_handle('F22_AG_VIDEO_PHASE_DIAGNOSTIC'):set(%d); "
            .. "get_param_handle('F22_AG_PHASE_READ_INDEX'):set(%d)", enabled and 1 or 0, first)
    end
    function ctx.command(device, id, value)
        assert(type(device) == "number" and device >= 1 and device <= 100 and device % 1 == 0)
        assert(type(id) == "number" and id >= 1 and id <= 50000 and id % 1 == 0)
        assert(type(value) == "number" and value == value and math.abs(value) <= 1e7)
        assert(#owner.queue < 256, "input capacity exceeded")
        owner.queue[#owner.queue + 1] = string.format("GetDevice(%d):SetCommand(%d,%.12g)", device, id, value)
    end
    function ctx.press(device, id) ctx.command(device, id, 1); ctx.command(device, id, 0) end
    function ctx.mission(code) return owner:mission(code) end
    function ctx.activate(kind)
        assert(kind == "navigation", "unsupported navigation fixture")
        local result = owner:mission("return F22SuiteFixture.activate('navigation')")
        assert(result == "OK", "navigation fixture unavailable: " .. result)
        return result
    end
    function ctx.transition(phase)
        owner:flush()
        assert(phase == "air" or phase == "approach" or phase == "gmt_slow", "invalid flight phase")
        DCS.setPlayerUnit(phase == "approach" and 501 or phase == "gmt_slow" and 502 or 500)
        owner.resume_slot = true
        owner.ready_at = DCS.getModelTime() + 15
        owner.capture_hold = true
        owner.errors = 0
        owner:record({ id = "suite." .. phase .. "_slot", status = "RUNNING", reason = "same_mission_reslot" })
    end
    return ctx
end
function M.new(kind)
    local scenario = (kind == "gmt" or kind == "sdb" or kind == "sar_phase"
        or kind == "sar_surface" or kind == "sar_scene")
        and kind or "all"
    local self = setmetatable({ queue = {}, last = -1, errors = 0, done = false,
        require_fixture = true, scenario = scenario }, { __index = M })
    local modules, fields, seen = {}, {}, {}
    local module_names = kind == "gmt" and { "GMTDiagnostic" } or kind == "sdb" and { "SDBDiagnostic" }
        or kind == "sar_phase" and { "SarPhaseDiagnostic" }
        or kind == "sar_surface" and { "SarSurfaceDiagnostic" }
        or kind == "sar_scene" and { "SarSceneDiagnostic", "SarGrantDiagnostic" } or
        { "AllNavigationCases", "AllInterfaceCases", "AllRadarCases",
          "AllFlightEWCases", "AllWeaponsCases", "AllCockpitObserver" }
    for _, name in ipairs(module_names) do
        local module = dofile(root .. name .. ".lua")
        modules[#modules + 1] = module
        for _, field in ipairs(module.fields) do
            assert(field:match("^[A-Za-z0-9_]+$"), "invalid field")
            if not seen[field] then fields[#fields + 1] = field; seen[field] = true end
        end
    end
    assert(#fields <= 1024, "field capacity exceeded")
    self.names = { "time", "export_n", "export_e", "export_alt", "export_chaff", "export_flare",
        "export_attitude_available", "export_attitude_valid", "export_attitude_reason",
        "export_attitude_time", "export_pitch_rad", "export_bank_rad", "export_yaw_rad" }
    local literals = {}
    for _, field in ipairs(fields) do
        literals[#literals + 1] = string.format("%q", field)
        self.names[#self.names + 1] = field
    end
    self.expression = "local fields={" .. table.concat(literals, ",") .. "}\n" .. read(root .. "AllSystemsRead.lua")
    self.base = lfs.writedir() .. "Logs/F22-All-Systems-" .. os.date("%Y%m%d-%H%M%S")
    assert(not lfs.attributes(self.base .. ".jsonl"), "existing test journal")
    self.journal = assert(io.open(self.base .. ".jsonl", "w"))
    self.samples = assert(io.open(self.base .. ".samples.jsonl", "w"))
    local identity = assert(io.open(self.base .. ".identity.json", "w"))
    identity:write(read(root .. "installation.json")); identity:close()
    if kind == "cockpit" then
        self.observer = dofile(root .. "AllCockpitObserver.lua").new(self)
    else
        local driver = dofile(root .. "AllSystemsDriver.lua")
        self.driver = driver.new(modules, self:context(), function(v) self:record(v) end)
    end
    self.ready_at = DCS.getModelTime() + 15
    -- Select the fixture before the first cockpit-dependent export read.
    self.start_air = kind == "sar_phase" or kind == "sar_surface" or kind == "sar_scene"
    return self
end
function M:observe(sample, identifier)
    sample.case = identifier
    write(self.samples, object(sample) .. "\n"); self.samples:flush()
end
function M:latest(sample)
    local file = assert(io.open(self.latest_path or root .. "cockpit-latest.json", "w"))
    write(file, object(sample)); file:close()
end
function M:report()
    if self.done then return end
    self.done = true
    local counts, results = { PASS = 0, FAIL = 0, ERROR = 0, SKIP = 0, NOT_RUN = 0 }, {}
    for _, result in ipairs(self.driver.results) do
        counts[result.status] = counts[result.status] + 1
        results[#results + 1] = object(result)
    end
    local status = "PASS"
    if counts.SKIP > 0 then status = "INCOMPLETE" end
    if counts.FAIL + counts.ERROR + counts.NOT_RUN > 0 then status = "FAIL" end
    local file = assert(io.open(self.base .. ".json", "w"))
    local encoded = '{"scenario":' .. quote(self.scenario or "all")
        .. ',"status":' .. quote(status) .. ',"counts":' .. object(counts)
        .. ',"cases":[' .. table.concat(results, ",") .. ']}\n'
    write(file, encoded); file:close()
    assert(read(self.base .. ".json") == encoded, "report verification failed")
    self.samples:close(); self.journal:close()
    log.write("F22_ALL_SYSTEMS", log.INFO, "REPORT " .. self.base .. ".json")
end
function M:resume()
    if self.resume_slot then
        DCS.spawnPlayer()
        DCS.setPause(false)
        self.resume_slot = false
    end
end
function M:qualify()
    if not self.require_fixture then return end
    assert(self:mission("return F22SuiteFixture.ready and 'READY' or 'NOT_READY'") == "READY",
        "mission fixtures not initialized")
    self.require_fixture = false
end
function M:capture()
    local ok, sample = pcall(function() return decode(remote("export", self.expression), self.names) end)
    if not ok then
        self.errors = self.errors + 1
        if self.errors == 1 then log.write("F22_ALL_SYSTEMS", log.ERROR, tostring(sample)) end
        if self.errors >= 150 then self:stop("export_unavailable"); DCS.setPause(true) end
        return
    end
    self.errors = 0
    return sample
end
function M:frame()
    if self.done then return end
    if self.start_air then
        self.start_air = false
        self.driver.ctx.transition("air")
        self.driver.phase = "air"
        return
    end
    self:resume()
    local now = DCS.getModelTime()
    if now < self.ready_at or (now >= self.last and now - self.last < .1) then return end
    self.last = now
    local sample = self:capture()
    if not sample then return end
    self:qualify()
    if self.observer then self.observer:tick(sample); return end
    if self.capture_hold then
        self.driver.ctx.press(25, 10950)
        self:flush()
        self.capture_hold = false
        self.ready_at = now + 2
        return
    end
    local case = self.driver.cases[self.driver.index]
    sample.case = case and case.id or "done"
    if sample.case:match("^weapons%.") then self:mission_sample(sample) end
    self:observe(sample, sample.case)
    local driven, err = pcall(self.driver.tick, self.driver, sample)
    if not driven then self:stop("driver: " .. tostring(err)); DCS.setPause(true); return end
    local delivered, why = pcall(self.flush, self)
    if not delivered then self:stop("input: " .. tostring(why)); DCS.setPause(true); return end
    if self.driver.done then self:report(); DCS.setPause(true) end
end
function M:stop(reason)
    if self.done or self.stopping then return end
    if self.observer then
        self.stopping = true
        local ok, err = pcall(self.observer.stop, self.observer, reason)
        self.done = true
        if not ok then log.write("F22_ALL_SYSTEMS", log.ERROR, "OBSERVER_STOP_FAILED " .. tostring(err)) end
        return
    end
    self.stopping = true
    self.queue = {}
    local stopped, why = pcall(self.driver.stop, self.driver, reason, DCS.getModelTime())
    if not stopped then
        log.write("F22_ALL_SYSTEMS", log.ERROR, "STOP_RECORD_FAILED " .. tostring(why))
        -- A failed journal append must not omit unattempted cases from memory/report.
        local recorded = {}
        for _, result in ipairs(self.driver.results) do recorded[result.id] = true end
        for _, case in ipairs(self.driver.cases) do
            if not recorded[case.id] then
                self.driver.results[#self.driver.results + 1] = {
                    id = case.id, status = "NOT_RUN", reason = "stop_journal_failed" }
            end
        end
        self.driver.done = true
    end
    -- Best-effort neutralization even after a bridge fault; verdict remains ERROR.
    local ok, err = pcall(function()
        for _, input in ipairs({ {16,10718,0}, {14,10620,0}, {14,10621,0}, {4,10806,0} }) do
            self.driver.ctx.command(unpack(input))
        end
        self:flush()
    end)
    if not ok then log.write("F22_ALL_SYSTEMS", log.ERROR, tostring(err)) end
    local reported, failure = pcall(self.report, self)
    self.done = true -- Terminal even if the report/journal destination is unwritable.
    if not reported then log.write("F22_ALL_SYSTEMS", log.ERROR, "REPORT_FAILED " .. tostring(failure)) end
end
return M
