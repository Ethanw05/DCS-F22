-- DCS Hornet analogue. Layout sizes are mod choices, not F-22 specifications.
local function ring(api, radius, parent, dashed)
    for index = 0, 63 do
        if not dashed or index % 4 < 2 then
            local a, b = index * math.pi / 32, (index + 1) * math.pi / 32
            api.line(radius * math.sin(a), radius * math.cos(a),
                radius * math.sin(b), radius * math.cos(b), 0.003, parent)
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

local function data_rows(api, gate, rows, targeted)
    local label, static = api.label, api.static
    local pre = gate("HUD_AAM_PRE", "F22_AAM_PRE_VALID", 1, targeted)
    label(rows.aam_prediction_x, rows.aam_tof, "F22_AAM_PRE_TOF", "TOF E%.0f", 0.019, pre, "LeftCenter")
    local act = gate("HUD_AAM_PRE_ACT", "F22_AAM_PRE_ACT_VALID", 1, pre)
    label(rows.aam_prediction_x, rows.aam_activation, "F22_AAM_PRE_ACT", "ACT E%.0f", 0.019, act, "LeftCenter")
    local shot = gate("HUD_AAM_SHOT", "F22_FC_TIMER_VALID", 1, "HUD_AAM")
    shot = gate("HUD_AAM_SHOT_MRM", "F22_FC_TIMER_MODE", 2, shot)
    for _, row in ipairs({{ 0, "OTHER TGT" }, { 1, "THIS TGT" }}) do
        local parent = gate("HUD_AAM_SHOT_MATCH_" .. row[1], "F22_FC_TIMER_TARGETMATCH", row[1], shot)
        parent = gate("HUD_AAM_SHOT_CUED_" .. row[1], "F22_FC_TIMER_VISUAL", 0, parent)
        static(rows.right, rows.aam_association, row[2], 0.019, parent, "RightCenter")
    end
    local uncued = gate("HUD_AAM_SHOT_VISUAL", "F22_FC_TIMER_VISUAL", 1, shot)
    static(rows.right, rows.aam_association, "VISUAL SHOT", 0.019, uncued, "RightCenter")
    for code, text in ipairs({ "SAFE", "POWER", "ON GROUND", "NO STORE", "BAY", "NO TRACK", "BACKEND" }) do
        local held = gate("HUD_AAM_HELD_" .. code, "F22_MRM_HOLD_REASON", code, "HUD_AAM")
        static(rows.right, rows.aam_hold, "HOLD " .. text, 0.019, held, "RightCenter")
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
    -- A boresight reference, not a claim about the stock missile's seeker FOV.
    ring(api, 0.17, "HUD_AAM_VISUAL_REFERENCE", true)
    static(0, -0.93, "VISUAL", 0.023, visual)
    local targeted = gate("HUD_AAM_TARGETED", "F22_MRM_VISUAL", 0, "HUD_AAM")
    local valid = gate("HUD_AAM_ASE_VALID", "F22_AAM_VISIBLE", 1, targeted)
    steering_symbols(api, gate, valid)
    data_rows(api, gate, rows, targeted)
end
