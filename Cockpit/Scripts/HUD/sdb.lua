-- GPL-3.0-or-later. SDB target distance and estimated launch-range limits.
return function(api, parent, gate)
    local readouts = dofile(LockOn_Options.script_path .. "HUD/readouts.lua")
    local root = gate("HUD_SDB", "F22_AG_GUIDANCE_PROFILE", 1.9, 2.1, parent)
    local target = gate("HUD_SDB_TARGET", "HUD_SDB_TARGET_VALID", 0.9, 1.1, root)
    local envelope = gate("HUD_SDB_ENVELOPE", "HUD_SDB_ENVELOPE_VALID", 0.9, 1.1, target)
    api.static(readouts.right, readouts.weapon_state, "SDB AUTO", 0.023, root, "RightCenter")
    api.label(readouts.right, readouts.target_range, "HUD_SDB_RANGE_NM", "TGT %.1f NM", 0.021, target, "RightCenter")
    api.label(
        readouts.right,
        readouts.closing_velocity,
        "HUD_SDB_MAX_NM",
        "MAX %.1f NM",
        0.021,
        envelope,
        "RightCenter"
    )
    api.label(readouts.right, readouts.radar_mode, "HUD_SDB_MIN_NM", "MIN %.1f NM", 0.021, envelope, "RightCenter")

    local no_target = gate("HUD_SDB_NO_TARGET", "HUD_SDB_TARGET_VALID", -0.1, 0.1, root)
    local waiting = gate("HUD_SDB_WAIT_DATA", "HUD_SDB_ENVELOPE_VALID", -0.1, 0.1, target)
    api.static(0, -0.61, "NO TARGET", 0.021, no_target)
    api.static(0, -0.61, "WAIT DATA", 0.021, waiting)
end
