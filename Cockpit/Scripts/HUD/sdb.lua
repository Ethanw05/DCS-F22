-- GPL-3.0-or-later. Mod SDB symbology; not a reproduction of an F-22 launch display.
return function(api, parent, gate)
    local group, line, label, static = api.group, api.line, api.label, api.static
    local readouts = dofile(LockOn_Options.script_path .. "HUD/readouts.lua")
    local root = gate("HUD_SDB", "F22_AG_GUIDANCE_PROFILE", 1.9, 2.1, parent)
    local target = gate("HUD_SDB_TARGET", "HUD_SDB_TARGET_VALID", 0.9, 1.1, root)
    local envelope = gate("HUD_SDB_ENVELOPE", "HUD_SDB_ENVELOPE_VALID", 0.9, 1.1, target)
    static(readouts.right, readouts.weapon_state, "SDB AUTO", 0.023, root, "RightCenter")
    label(readouts.right, readouts.target_range, "HUD_SDB_RANGE_NM", "TGT %.1f NM", 0.021, target, "RightCenter")
    label(readouts.right, readouts.closing_velocity, "HUD_SDB_MAX_NM", "MAX %.1f NM", 0.021, envelope, "RightCenter")
    label(readouts.right, readouts.radar_mode, "HUD_SDB_MIN_NM", "MIN %.1f NM", 0.021, envelope, "RightCenter")

    local unit = 1 / (1000 * api.layout_scale)
    local scale = readouts.envelope
    line(scale.x, scale.bottom, scale.x, scale.bottom + scale.height, unit, envelope)
    label(scale.x, scale.bottom + scale.height + 0.045, "HUD_SDB_SCALE_NM", "%.0f", 0.018, envelope)
    static(scale.x, scale.bottom - 0.045, "0", 0.018, envelope)
    static(scale.x, scale.bottom - 0.09, "EST", 0.018, envelope)
    for _, bound in ipairs({ "MIN", "MAX" }) do
        local name = "HUD_SDB_" .. bound .. "_TICK"
        group(
            name,
            scale.x,
            scale.bottom,
            { "HUD_SDB_" .. bound .. "_Y" },
            { { "move_up_down_using_parameter", 0, scale.height } },
            envelope
        )
        line(-0.035, 0, 0.035, 0, unit, name)
    end
    group(
        "HUD_SDB_RANGE_POINTER",
        scale.x,
        scale.bottom,
        { "HUD_SDB_RANGE_Y" },
        { { "move_up_down_using_parameter", 0, scale.height } },
        envelope
    )
    line(0.01, 0, 0.06, 0.025, unit, "HUD_SDB_RANGE_POINTER")
    line(0.01, 0, 0.06, -0.025, unit, "HUD_SDB_RANGE_POINTER")

    local messages = {
        [0] = "NO TARGET",
        "WAIT DATA",
        "ALT LIMIT",
        "SPEED / PATH",
        "TURN TO TGT",
        "OUT OF RANGE",
        "TOO CLOSE",
        "BANK LIMIT",
        "IN RANGE",
    }
    for code = 0, 8 do
        local state = gate("HUD_SDB_STATUS_" .. code, "HUD_SDB_STATUS", code - 0.1, code + 0.1, root)
        static(0, -0.61, messages[code], 0.021, state)
    end
end
