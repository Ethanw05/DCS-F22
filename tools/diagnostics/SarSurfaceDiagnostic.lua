-- GPL-3.0-or-later. Native surface binding/readiness and two visual captures.
local M = {fields={"F22_SAR_SURFACE_STATUS", "F22_SAR_SURFACE_UPLOADS", "F22_SAR_SURFACE_BINDINGS",
    "F22_AG_PHASE_STATUS", "F22_AG_PHASE_ENABLED", "F22_AG_VIDEO_READY",
    "F22_SAR_SURFACE_BIND_FAILURE", "F22_SAR_SURFACE_BIND_ADDRESS"}, cases={}}
local function cleanup(ctx) ctx.surface_probe(false,0) end
local function configure(ctx)
    ctx.press(16,10736)
    ctx.press(5,11221); ctx.press(5,11201)
    ctx.press(14,10626); ctx.press(14,10609)
    ctx.press(14,10601); ctx.press(14,10617)
    ctx.surface_probe(true,0)
end
M.cases[1] = {
    id="radar.sar_surface_binding", timeout=90,
    start=function(ctx)
        configure(ctx)
    end,
    step=function(ctx,s,elapsed)
        if s.F22_SAR_SURFACE_STATUS >= 4 then
            return "FAIL", "native_surface_status_" .. tostring(s.F22_SAR_SURFACE_STATUS)
        end
        if s.F22_AG_PHASE_STATUS >= 4 then return "FAIL", "native_render_callback_unavailable" end
        if ctx.data.stopping then
            if s.F22_AG_PHASE_ENABLED == 0 then return "PASS", "native_binding_ready_visual_review_required" end
            return
        end
        -- DCS initializes each material on its first visible draw. Show both
        -- banks before requiring both native texture references to be ready.
        if s.F22_SAR_SURFACE_STATUS == 2 and elapsed > 3 and not ctx.data.warmed then
            ctx.surface_probe(true,1)
            ctx.data.warmed = true
        end
        if s.F22_SAR_SURFACE_STATUS ~= 3 then return end
        assert(s.F22_SAR_SURFACE_UPLOADS == 2 and s.F22_SAR_SURFACE_BINDINGS == 2,
            "two distinct surfaces not initialized exactly once")
        if not ctx.data.ready then
            ctx.surface_probe(true,0)
            ctx.data.ready = elapsed
        end
        if elapsed - ctx.data.ready > 2 and not ctx.data.first then
            ctx.surface_capture(0)
            ctx.surface_probe(true,1)
            ctx.data.first = true
        elseif elapsed - ctx.data.ready > 4 and ctx.data.first then
            ctx.surface_capture(1)
            cleanup(ctx)
            ctx.data.stopping = true
        end
    end,
    cleanup=cleanup,
}
M.cases[2] = {
    id="radar.sar_surface_reslot", timeout=90,
    start=function(ctx,s)
        ctx.data.uploads = s.F22_SAR_SURFACE_UPLOADS
        ctx.data.bindings = s.F22_SAR_SURFACE_BINDINGS
        ctx.transition("approach")
    end,
    step=function(ctx,s,elapsed)
        if not ctx.data.configured then
            configure(ctx)
            ctx.data.configured = elapsed
            return
        end
        if s.F22_SAR_SURFACE_STATUS >= 4 or s.F22_AG_PHASE_STATUS >= 4 then
            return "FAIL", "surface_unavailable_after_reslot"
        end
        if ctx.data.stopping then
            if s.F22_AG_PHASE_ENABLED == 0 and s.F22_AG_VIDEO_READY == 1 then
                return "PASS", "surfaces_retained_new_materials_bound_normal_map_ready"
            end
            return
        end
        if elapsed - ctx.data.configured > 3 and not ctx.data.warmed then
            ctx.surface_probe(true,1)
            ctx.data.warmed = true
        end
        if not ctx.data.warmed or s.F22_SAR_SURFACE_STATUS ~= 3 then return end
        assert(s.F22_SAR_SURFACE_UPLOADS == ctx.data.uploads, "textures reallocated during reslot")
        assert(s.F22_SAR_SURFACE_BINDINGS == ctx.data.bindings + 2, "new cockpit materials not bound once")
        if elapsed - ctx.data.configured > 5 then
            ctx.surface_capture(1)
            cleanup(ctx)
            ctx.data.stopping = true
        end
    end,
    cleanup=cleanup,
}
return M
