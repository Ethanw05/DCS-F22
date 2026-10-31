-- GPL-3.0-or-later. Render observation only, using the existing live test owner.
local M = {fields={"F22_AG_PHASE_STATUS", "F22_AG_PHASE_ENABLED", "F22_AG_PHASE_COUNT", "F22_AG_PHASE_DROPPED",
    "F22_AG_PHASE_PAGE", "F22_AG_VIDEO_READY", "F22_AG_VIDEO_FRAMES", "F22_AG_MODE"}, cases={}}
local function cleanup(ctx)
    ctx.phase_probe(false, ctx.data.next_index or 0)
end
local function stopped(ctx, sample)
    cleanup(ctx)
    if sample.F22_AG_PHASE_ENABLED ~= 0 then return end
    local count, dropped = sample.F22_AG_PHASE_COUNT, sample.F22_AG_PHASE_DROPPED
    local stable = ctx.data.stopped_count == count and ctx.data.stopped_dropped == dropped
    ctx.data.stopped_count, ctx.data.stopped_dropped = count, dropped
    if stable then return "PASS", "512_native_phase_observations_disable_acknowledged_no_GPU_operations" end
end
M.cases[1] = {
    id="radar.sar_render_phase_observation", timeout=180,
    start=function(ctx)
        ctx.data.next_index, ctx.data.events = 0, {}
        ctx.press(16, 10736)
        ctx.press(5, 11221); ctx.press(5, 11201)
        ctx.press(14, 10626); ctx.press(14, 10609)
        ctx.press(14, 10601); ctx.press(14, 10617)
        ctx.phase_probe(true, 0)
    end,
    step=function(ctx, sample, elapsed)
        local status = sample.F22_AG_PHASE_STATUS
        if elapsed > 5 and not ctx.data.reported then
            ctx.data.reported = true
            log.write("F22_ALL_SYSTEMS", log.INFO, "SAR_PHASE status=" .. tostring(status)
                .. " recorded=" .. tostring(sample.F22_AG_PHASE_COUNT)
                .. " read=" .. tostring(ctx.data.next_index))
        end
        if status >= 4 then return "FAIL", "phase_observer_status_" .. tostring(status) end
        if ctx.data.complete then return stopped(ctx, sample) end
        local page = sample.F22_AG_PHASE_PAGE
        if status ~= 3 or type(page) ~= "string" then return end
        local added = 0
        for line in page:gmatch("([^;]+);") do
            added = added + 1
            assert(added <= 2, "oversized phase page")
            local index, event, thread, tick, epoch, renderer, device, context, active, render_thread =
                line:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%x+),(%x+),(%x+),([01]),([01])$")
            assert(index and tonumber(thread) > 0 and tonumber(tick) > 0 and tonumber(epoch) > 0,
                "malformed phase observation")
            index, event = tonumber(index), tonumber(event)
            if index >= ctx.data.next_index then
                assert(index == ctx.data.next_index, "phase trace gap")
                ctx.data.events[event] = (ctx.data.events[event] or 0) + 1
                if event == 5 or event == 6 then
                    assert(active == "1" and render_thread == "1", "frame callback thread unavailable")
                    assert(renderer ~= "0" and device ~= "0" and context ~= "0", "frame renderer unavailable")
                end
                ctx.data.next_index = index + 1
            end
        end
        ctx.phase_probe(true, ctx.data.next_index)
        if ctx.data.next_index >= 512 then
            local events = ctx.data.events
            if (events[5] or 0) < 20 or (events[6] or 0) < 20 or (events[10] or 0) < 5 then
                return "FAIL", "missing_frame_or_owned_radar_parameter_events"
            end
            ctx.data.complete = true
            cleanup(ctx)
            return
        end
        if elapsed > 60 and sample.F22_AG_VIDEO_READY ~= 1 then return "FAIL", "owned_video_unavailable" end
    end,
    cleanup=cleanup,
}
return M
