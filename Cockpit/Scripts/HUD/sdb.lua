-- GPL-3.0-or-later. SDB range status; release authority stays with weapons.
return function(api, parent, gate)
    local readouts = dofile(LockOn_Options.script_path .. "HUD/readouts.lua")
    local root = gate("HUD_SDB", "F22_AG_GUIDANCE_PROFILE", 1.9, 2.1, parent)
    local target = gate("HUD_SDB_TARGET", "HUD_SDB_TARGET_VALID", 0.9, 1.1, root)
    api.static(readouts.right, readouts.weapon_state, "SDB AUTO", 0.023, root, "RightCenter")
    api.label(readouts.right, readouts.target_range, "HUD_SDB_RANGE_NM", "TGT %.1f NM", 0.021, target, "RightCenter")

    local messages = { [0] = "NO TARGET", "WAIT DATA", "OUT OF RANGE", "IN RANGE" }
    for code = 0, 3 do
        local state = gate("HUD_SDB_STATUS_" .. code, "HUD_SDB_STATUS", code - 0.1, code + 0.1, root)
        api.static(0, -0.61, messages[code], 0.021, state)
    end
end
