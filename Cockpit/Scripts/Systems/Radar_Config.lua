-- Owned AESA scene-provider sensor and own shared target responder.
-- Performance parameters are declared game estimates, not APG-77 data.
return {
    telemetry_enabled = false, -- Detailed per-track capture is opt-in, not normal flight work.
    model_version = "owned-aesa-scene-v1", rf_tasking_enabled = true,
}
