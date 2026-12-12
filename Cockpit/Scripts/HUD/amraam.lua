-- DCS Hornet analogue. Targeted steering layout sizes remain mod choices.
-- B/C/C7/C8 use a 15-degree full-width cone. D3 uses the same aiming
-- reference, marked WIDE because its configured 140-degree FOV exceeds the HUD.
local visual_half_angle = math.rad(7.5)
local function ring(api, radius, parent, dashed, clear_dials)
    for index = 0, 63 do
        if not dashed or index % 4 < 2 then
            local a, b = index * math.pi / 32, (index + 1) * math.pi / 32
            local x1, y1 = radius * math.sin(a), radius * math.cos(a)
            local x2, y2 = radius * math.sin(b), radius * math.cos(b)
            -- Leave the speed/altitude counters, pointers and VSI arcs clear.
            -- Omit overlapping segments without changing the cone's radius.
            local over_dial = clear_dials and math.max(math.abs(x1), math.abs(x2)) > 0.44
                and math.min(y1, y2) + api.boresight_y < 0.22
                and math.max(y1, y2) + api.boresight_y > -0.16
            if not over_dial then
                api.line(x1, y1, x2, y2, 0.003, parent)
            end
        end
    end
end

local function steering_symbols(api, gate, valid)
    local group, line = api.group, api.line
    group("HUD_AAM_ASE", 0, api.boresight_y, {}, {}, valid)
    ring(api, 0.17, "HUD_AAM_ASE")
    local aspect = gate("HUD_AAM_ASPECT", "F22_AAM_ASPECT_VALID", 1, "HUD_AAM_ASE")
    group("HUD_AAM_ASPECT_ROTATION", 0, 0, { "F22_AAM_ASPECT_ANGLE" }, {{ "rotate_using_parameter", 0, 1 }}, aspect)
    line(0, 0.18, 0, 0.195, 0.003, "HUD_AAM_ASPECT_ROTATION")
    local far = gate("HUD_AAM_NOT_CLOSE", "F22_FC_TOO_CLOSE", 0, "HUD_AAM_ASE")
    local steer = gate("HUD_AAM_STEER", "F22_AAM_STEER_VALID", 1, far)
    group("HUD_AAM_STEER_DOT", 0, 0, { "F22_AAM_STEER_X", "F22_AAM_STEER_Y" },
        {{ "move_left_right_using_parameter", 0, 1 }, { "move_up_down_using_parameter", 1, 1 }}, steer)
    ring(api, 0.008, "HUD_AAM_STEER_DOT")
    local close = gate("HUD_AAM_BREAKAWAY", "F22_FC_TOO_CLOSE", 1, "HUD_AAM_ASE")
    line(-0.12, -0.12, 0.12, 0.12, 0.006, close)
    line(-0.12, 0.12, 0.12, -0.12, 0.006, close)

end

local function missile_row(api, gate, prefix, x, y, parent, numbered)
    local name = parent .. "_TIMER"
    local visible = gate(name, prefix .. "VALID", 1, parent)
    -- Target shoot-list number: "M1 -> 2" (arrow drawn; the HUD font has no '>').
    local ranked = name .. "_RANK"
    api.group(ranked, 0, 0, { prefix .. "TARGET_RANK" }, {{ "parameter_in_range", 0, 0.5, 99.5 }}, visible)
    -- The right-aligned newest row puts its "M<n> -> rank" left of the timer.
    local base = numbered and x or x - 0.30
    local arrow_x = base + 0.042
    api.line(arrow_x, y, arrow_x + 0.03, y, 0.003, ranked)
    api.line(arrow_x + 0.019, y + 0.007, arrow_x + 0.03, y, 0.003, ranked)
    api.line(arrow_x + 0.019, y - 0.007, arrow_x + 0.03, y, 0.003, ranked)
    api.label(arrow_x + 0.036, y, prefix .. "TARGET_RANK", "%.0f", 0.019, ranked, "LeftCenter")
    if numbered then
        api.label(x, y, prefix .. "SEQUENCE", "M%.0f", 0.019, visible, "LeftCenter")
        x = x + 0.14
    else
        api.label(base, y, prefix .. "SEQUENCE", "M%.0f", 0.019, ranked, "LeftCenter")
    end
    local alignment = numbered and "LeftCenter" or "RightCenter"
    for phase, text in ipairs({ "ACT", "TTA", "TTG" }) do
        local state = gate(name .. "_" .. text, prefix .. "PHASE", phase, visible)
        local timed = gate(name .. "_" .. text .. "_TIME", prefix .. "TIME_VALID", 1, state)
        api.label(x, y, prefix .. "SECONDS", text .. " %.0f", 0.019, timed, alignment)
        local unknown = gate(name .. "_" .. text .. "_UNKNOWN", prefix .. "TIME_VALID", 0, state)
        api.static(x, y, text .. " --", 0.019, unknown, alignment)
    end
end

local function data_rows(api, gate, rows, targeted)
    -- Predictions and the newest launch share one slot. Older shots stay left.
    local pre = gate("HUD_AAM_PRE", "F22_AAM_PRE_VALID", 1, targeted)
    pre = gate("HUD_AAM_PRE_NO_SHOT", "F22_AAM_SHOT_00_VALID", 0, pre)
    local act = gate("HUD_AAM_PRE_ACT", "F22_AAM_PRE_ACT_VALID", 1, pre)
    api.label(rows.right, rows.weapon_state, "F22_AAM_PRE_ACT", "ACT %.0f", 0.019, act, "RightCenter")
    missile_row(api, gate, "F22_AAM_SHOT_00_", rows.right, rows.weapon_state, "HUD_AAM", false)
    for index = 1, 7 do
        local name = "HUD_AAM_OLDER_" .. index
        api.group(name, 0, 0, {}, {}, "HUD_AAM")
        missile_row(api, gate, string.format("F22_AAM_SHOT_%02d_", index),
            rows.aam_prediction_x, rows.aam_older_top - (index - 1) * rows.aam_older_step, name, true)
    end
    for code, text in ipairs({ "SAFE", "POWER", "ON GROUND", "NO STORE", "BAY", "NO TRACK", "BACKEND" }) do
        local held = gate("HUD_AAM_HELD_" .. code, "F22_MRM_HOLD_REASON", code, "HUD_AAM")
        api.static(rows.right, rows.aam_hold, "HOLD " .. text, 0.019, held, "RightCenter")
    end
end

return function(api)
    local group, static = api.group, api.static
    local rows = dofile(LockOn_Options.script_path .. "HUD/readouts.lua")
    local function gate(name, parameter, value, parent)
        group(name, 0, 0, { parameter }, {{ "parameter_in_range", 0, value - 0.1, value + 0.1 }}, parent)
        return name
    end
    group("HUD_AAM", 0, 0, { "HUD_MODE", "HUD_POWER" },
        {{ "parameter_in_range", 0, 1.9, 2.1 }, { "opacity_using_parameter", 1 }})
    local visual = gate("HUD_AAM_VISUAL", "F22_MRM_VISUAL", 1, "HUD_AAM")
    group("HUD_AAM_VISUAL_REFERENCE", 0, api.boresight_y, {}, {}, visual)
    -- The collimator uses focal-plane slopes. Project the half-angle, keeping
    -- the initial search cone centered on the aircraft forward reference.
    for profile = 1, 2 do
        local supported = gate("HUD_AAM_VISUAL_PROFILE_" .. profile, "F22_MRM_VISUAL_PROFILE", profile,
            "HUD_AAM_VISUAL_REFERENCE")
        ring(api, math.tan(visual_half_angle) / api.layout_scale, supported, true, true)
    end
    local wide = gate("HUD_AAM_VISUAL_WIDE", "F22_MRM_VISUAL_PROFILE", 2, visual)
    static(0, -0.93, "VISUAL WIDE", 0.023, wide)
    local normal = "HUD_AAM_VISUAL_NORMAL"
    group(normal, 0, 0, { "F22_MRM_VISUAL_PROFILE" }, {{ "parameter_in_range", 0, -0.1, 1.1 }}, visual)
    static(0, -0.93, "VISUAL", 0.023, normal)
    local targeted = gate("HUD_AAM_TARGETED", "F22_MRM_VISUAL", 0, "HUD_AAM")
    local bvr = gate("HUD_AAM_MODE_BVR", "F22_ACM_MODE", 0, targeted)
    static(0, -0.93, "BVR", 0.023, bvr)
    local valid = gate("HUD_AAM_ASE_VALID", "F22_AAM_VISIBLE", 1, targeted)
    steering_symbols(api, gate, valid)
    data_rows(api, gate, rows, targeted)
end
