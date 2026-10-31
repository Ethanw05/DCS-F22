-- GPL-3.0-or-later. Exercise real shared-array completions and INS provenance.
local M = {fields={"F22_NAV_ESTIMATE_VALID", "F22_NAV_ESTIMATE_SOURCE_EPOCH",
    "F22_NAV_ESTIMATE_POSITION_TIME", "F22_NAV_ESTIMATE_VELOCITY_TIME",
    "F22_NAV_ESTIMATE_TIME_UNCERTAINTY_S", "F22_SAR_DIAG_VALID", "F22_SAR_DIAG_READY",
    "F22_SAR_DIAG_REASON", "F22_SAR_DIAG_RF_COMPLETED", "F22_SAR_DIAG_ENQUEUED",
    "F22_SAR_DIAG_PENDING", "F22_SAR_DIAG_MODEL_PENDING", "F22_SAR_DIAG_TOKEN",
    "F22_SAR_DIAG_RF_START", "F22_SAR_DIAG_RF_END", "F22_SAR_DIAG_PLANNED_END",
    "F22_SAR_DIAG_NAV_START", "F22_SAR_DIAG_NAV_END",
    "F22_SAR_DIAG_PULSE_START", "F22_SAR_DIAG_PULSE_END",
    "F22_SAR_DIAG_PHYS_START_N", "F22_SAR_DIAG_PHYS_START_U", "F22_SAR_DIAG_PHYS_START_E",
    "F22_SAR_DIAG_PHYS_END_N", "F22_SAR_DIAG_PHYS_END_U", "F22_SAR_DIAG_PHYS_END_E",
    "F22_AESA_SEARCH_DWELLS", "F22_AG_VIDEO_READY"},cases={}}
local function cleanup(ctx)
    ctx.sar_request(false,0,0,0)
end
local function target(ctx,s)
    if s.F22_NAV_ESTIMATE_VALID ~= 1 or s.export_attitude_valid ~= 1 then return false end
    local n = s.export_n + 12000*math.cos(s.export_yaw_rad)
    local e = s.export_e + 12000*math.sin(s.export_yaw_rad)
    local u = tonumber(ctx.mission(string.format("return tostring(land.getHeight({x=%.12g,y=%.12g}))",n,e)))
    assert(u and u == u and math.abs(u) < 1e5,"fixture ground point unavailable")
    ctx.data.target = {n,u,e}
    ctx.sar_request(true,n,u,e)
    ctx.data.last_request = s.time
    return true
end
local function check_grant(s)
    assert(s.F22_SAR_DIAG_RF_END > s.F22_SAR_DIAG_RF_START, "zero RF occupancy")
    assert(s.F22_SAR_DIAG_RF_END - s.F22_SAR_DIAG_RF_START <= .050001, "unbounded RF lease")
    assert(s.F22_SAR_DIAG_RF_END >= s.F22_SAR_DIAG_PLANNED_END, "premature RF credit")
    assert(s.F22_SAR_DIAG_NAV_START <= s.F22_SAR_DIAG_RF_START, "future navigation start")
    assert(s.F22_SAR_DIAG_PULSE_START >= s.F22_SAR_DIAG_RF_START
        and s.F22_SAR_DIAG_PULSE_START >= s.F22_SAR_DIAG_NAV_START, "pulse before source span")
    assert(s.F22_SAR_DIAG_PULSE_END <= s.F22_SAR_DIAG_RF_END
        and s.F22_SAR_DIAG_PULSE_END <= s.F22_SAR_DIAG_NAV_END
        and s.F22_SAR_DIAG_PULSE_END > s.F22_SAR_DIAG_PULSE_START, "pulse outside source spans")
    local displacement = 0
    for _, axis in ipairs({"N","U","E"}) do
        displacement = displacement + (s["F22_SAR_DIAG_PHYS_END_"..axis]-s["F22_SAR_DIAG_PHYS_START_"..axis])^2
    end
    assert(displacement > .01, "airborne dwell copied one position twice")
end
local function full_queue(ctx,s)
    if s.F22_SAR_DIAG_PENDING ~= 8 then return end
    if not ctx.data.full then
        ctx.data.full, ctx.data.completed, ctx.data.air = s.time,s.F22_SAR_DIAG_RF_COMPLETED,s.F22_AESA_SEARCH_DWELLS
        return
    end
    if s.time-ctx.data.full < .5 then return end
    assert(s.F22_SAR_DIAG_RF_COMPLETED == ctx.data.completed, "full queue kept allocating SAR RF work")
    assert(s.F22_AESA_SEARCH_DWELLS > ctx.data.air, "SAR backpressure stopped air discovery")
    cleanup(ctx)
    ctx.data.stopping = true
end
M.cases[1] = {
    id="radar.sar_native_grants",timeout=40,
    start=function(ctx) ctx.data.last_token = 0 end,
    step=function(ctx,s)
        if ctx.data.stopping then
            if s.F22_SAR_DIAG_READY == 0 and s.F22_SAR_DIAG_PENDING == 0 then
                assert(s.F22_AG_VIDEO_READY == 1,"SAR retirement interrupted ordinary MAP")
                return "PASS","real_rf_nav_overlap_bounded_queue_and_air_continuity"
            end
            return
        end
        if not ctx.data.target then target(ctx,s); return end
        if s.time-ctx.data.last_request >= .1 then
            ctx.sar_request(true,unpack(ctx.data.target)); ctx.data.last_request=s.time
        end
        assert(s.F22_SAR_DIAG_PENDING >= 0 and s.F22_SAR_DIAG_PENDING <= 8,"bridge capacity exceeded")
        assert(s.F22_SAR_DIAG_MODEL_PENDING >= 0 and s.F22_SAR_DIAG_MODEL_PENDING <= 8,"model capacity exceeded")
        if s.F22_SAR_DIAG_VALID == 1 and s.F22_SAR_DIAG_TOKEN > ctx.data.last_token then
            check_grant(s); ctx.data.last_token=s.F22_SAR_DIAG_TOKEN
        end
        full_queue(ctx,s)
    end,
    cleanup=cleanup,
}
return M
