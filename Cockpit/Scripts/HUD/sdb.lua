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
    local waiting = gate("HUD_SDB_WAIT_DATA", "F22_AG_SOLUTION_VALID", -0.1, 0.1, target)
    api.static(0, -0.61, "NO TARGET", 0.021, no_target)
    api.static(0, -0.61, "WAIT DATA", 0.021, waiting)
    -- Numeric MIN/MAX are range limits only. Show the actual delivery gate,
    -- including constraints that cannot be inferred from range alone.
    local checked = gate("HUD_SDB_CHECKED_SOLUTION", "F22_AG_SOLUTION_VALID", .9, 1.1, envelope)
    local ready = gate("HUD_SDB_READY", "F22_AG_AUTO_RELEASE", .9, 1.1, checked)
    api.static(0, -.61, "LAR READY", .021, ready)
    local blocked = gate("HUD_SDB_BLOCKED", "F22_AG_AUTO_RELEASE", -.1, .1, checked)
    local limits = {
        [0] = "LEVEL WINGS", [2] = "CHECK ALT", [3] = "CHECK SPEED / DIVE",
        [4] = "TURN TO TARGET", [5] = "OUT OF RANGE",
    }
    for reason, text in pairs(limits) do
        api.static(0, -.61, text, .021,
            gate("HUD_SDB_LIMIT_" .. reason, "F22_AG_LAR_REASON", reason - .1, reason + .1, blocked))
    end
    local held = gate("HUD_SDB_RELEASE_HELD", "F22_AG_RELEASE_CONSENT", .9, 1.1, root)
    local status = dofile(LockOn_Options.script_path .. "Systems/AG_Release_Status.lua")
    for reason = 0, 14 do
        if reason ~= 1 then
            api.static(0, -.66, reason == 0 and "RELEASE ENABLED" or status.label(reason), .019,
                gate("HUD_SDB_INHIBIT_" .. reason, "F22_AG_RELEASE_INHIBIT_REASON", reason - .1, reason + .1, held))
        end
    end
end
