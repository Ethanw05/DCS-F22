-- Owned AESA scene-provider sensor and own shared target responder.
-- Performance parameters are declared game estimates, not APG-77 data.
return {
    telemetry_enabled = false, -- Detailed per-track capture is opt-in, not normal flight work.
    rf_tasking_enabled = true,
    -- Shared radar limits; the C++ owner declares the same values in AesaRadar.h
    -- (maximum_air_range_m, maximum_array_angle) and AesaTrackFilter.h (maximum_speed_mps).
    maximum_range_m = 260 * 1852, -- Selectable search extent, not detection range.
    array_limit = math.rad(60), -- Electronic steering limit, each body axis.
    acquisition_timeout_s = 4, -- Pilot acquisition request lifetime.
    maximum_target_speed_mps = 1500, -- Largest accepted measured air-target speed.
}
