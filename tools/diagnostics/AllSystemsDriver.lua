-- GPL-3.0-or-later. Sequential live case runner, one mission and one ledger.
local M = {}
local ranks = { ground = 1, approach = 2, air = 3, terminal = 4 }
local function phase(case)
    if case.ground then return "ground" end
    if case.approach then return "approach" end
    return case.terminal and "terminal" or "air"
end
function M.new(modules, ctx, record)
    local cases, seen = {}, {}
    for _, module in ipairs(modules) do
        for _, case in ipairs(module.cases) do
            assert(type(case.id) == "string" and not seen[case.id], "duplicate case")
            assert(case.timeout > 0 and case.timeout <= 900, "unbounded case")
            seen[case.id] = true
            cases[#cases + 1] = case
        end
    end
    assert(#cases > 0 and #cases <= 256, "case capacity")
    -- Stable phase partition preserves dependencies within each module.
    local ordered = {}
    for rank = 1, 4 do
        for _, case in ipairs(cases) do
            if ranks[phase(case)] == rank then ordered[#ordered + 1] = case end
        end
    end
    return setmetatable({ cases = ordered, ctx = ctx, record = record,
        index = 1, results = {}, phase = "ground", done = false }, { __index = M })
end
function M:finish(status, reason, now)
    local case = self.cases[self.index]
    if case.cleanup then
        local ok, err = pcall(case.cleanup, self.ctx, self.sample)
        if not ok then status, reason = "ERROR", "cleanup: " .. tostring(err) end
    end
    local result = { id = case.id, status = status, reason = tostring(reason):sub(1, 512),
        started = self.started, ended = now, phase = phase(case) }
    self.results[#self.results + 1] = result
    self.record(result)
    self.index, self.started = self.index + 1, nil
    if self.index > #self.cases then self.done = true end
end
function M:tick(s)
    if self.done then return end
    local case = self.cases[self.index]
    self.sample = s
    local required = phase(case) == "terminal" and "air" or phase(case)
    if self.phase ~= required then
        self.ctx.transition(required)
        self.phase = required
        return
    end
    if not self.started then
        self.ctx.data = {}
        self.started = s.time
        self.record({ id = case.id, status = "RUNNING", started = s.time, phase = phase(case) })
        if case.start then
            local ok, err = pcall(case.start, self.ctx, s)
            if not ok then self:finish("ERROR", "start: " .. tostring(err), s.time) end
        end
        return
    end
    local elapsed = s.time - self.started
    if elapsed < 0 then self:finish("ERROR", "model_clock_reversed", s.time); return end
    if elapsed > case.timeout then self:finish("FAIL", "case_timeout", s.time); return end
    local ok, status, reason = pcall(case.step, self.ctx, s, elapsed)
    if not ok then self:finish("ERROR", tostring(status), s.time); return end
    if status then
        assert(status == "PASS" or status == "FAIL" or status == "SKIP", "invalid verdict")
        self:finish(status, reason, s.time)
    end
end
function M:stop(reason, now)
    if self.done then return end
    if self.started then self:finish("ERROR", reason, now) end
    for i = self.index, #self.cases do
        local result = { id = self.cases[i].id, status = "NOT_RUN", reason = reason }
        self.results[#self.results + 1] = result
        self.record(result)
    end
    self.done = true
end
return M
