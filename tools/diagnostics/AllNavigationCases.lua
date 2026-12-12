-- GPL-3.0-or-later. Live controls and observed readbacks only; no parameter writes.
-- Ground alignment requires a stationary powered aircraft. RF cases require fixture geometry.
local M = { fields = {}, cases = {} }
local registered = {}
local function field(name)
    if not registered[name] then M.fields[#M.fields + 1] = name; registered[name] = true end
    return name
end
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < 1e12 end
local function near(a, b, tolerance)
    return finite(a) and finite(b) and math.abs(a - b) <= (tolerance or .01)
end
local function eq(key, value)
    field(key)
    return function(_, s) return s[key] == value end
end
local function saved(key)
    field(key)
    return function(ctx, s) return near(s[key], ctx.data.initial[key]) end
end
local function press(device, command)
    return function(ctx) ctx.press(device, command) end
end
local function row(ctx, index) ctx.press(7, 3007 + index) end
local function digits(ctx, index, text)
    row(ctx, index)
    for digit in tostring(text):gmatch("%d") do
        ctx.press(7, digit == "0" and 3027 or 3016 + tonumber(digit))
    end
    row(ctx, index)
end
local function nav_page(ctx) ctx.press(7, 11031) end
local function setup_page(ctx) nav_page(ctx); ctx.press(7, 3013) end
local function gins_page(ctx) setup_page(ctx); row(ctx, 3) end
local function align_page(ctx) gins_page(ctx); row(ctx, 4) end
local function time_page(ctx) ctx.press(7, 11034); row(ctx, 4) end
local function com_page(ctx, index)
    nav_page(ctx); ctx.press(7, index == 1 and 3001 or 3002)
    if index == 3 then row(ctx, 5); row(ctx, 2); row(ctx, 5) end
end
local function stage(send, check, reason, timeout, dwell)
    return { send = send, check = check, reason = reason, timeout = timeout or 4, dwell = dwell or .2 }
end
local function radio(s)
    local seq, stamp = s.F22_RADIONAV_SEQUENCE, s.F22_RADIONAV_STAMP
    return finite(seq) and seq >= 2 and seq % 2 == 0 and s.F22_RADIONAV_SCHEMA == 1
        and s.F22_RADIONAV_VALID == 1 and s.F22_RADIONAV_CLOCK_KIND == 2
        and s.EFM_PHYSICAL_VALID == 1 and s.F22_RADIONAV_GENERATION == s.EFM_PHYSICAL_GENERATION
        and finite(stamp) and finite(s.time) and s.time - stamp >= -.01 and s.time - stamp <= .3
end
local function com(s, index)
    local seq, stamp = s.F22_COM_RESULT_SEQUENCE, s.F22_COM_RESULT_TIME
    return finite(seq) and seq >= 2 and seq % 2 == 0 and s.F22_COM_NATIVE_READY == 1
        and finite(stamp) and finite(s.time) and s.time - stamp >= -.01 and s.time - stamp <= .2
        and s.F22_COM_RESULT_GENERATION == s.F22_COM_REQUEST_GENERATION
        and s.F22_COM_REQUEST_GENERATION > 0 and s["F22_COM" .. index .. "_READBACK_VALID"] == 1
        and near(s["F22_COM" .. index .. "_TUNED_HZ"], s["F22_COM" .. index .. "_NOMINAL_HZ"], 1000)
end
local function gins(s)
    return s.F22_GINS_VALID == 1 and s.F22_GINS_SCHEMA == 2 and s.EFM_PHYSICAL_VALID == 1
        and s.F22_GINS_GENERATION == s.EFM_PHYSICAL_GENERATION
        and finite(s.F22_GINS_WORLD_STAMP) and s.F22_GINS_WORLD_CLOCK_KIND == 2
        and s.time - s.F22_GINS_WORLD_STAMP >= -.01 and s.time - s.F22_GINS_WORLD_STAMP <= .25
end
local function advance(ctx, s)
    local d = ctx.data
    d.index = d.index + 1; d.since = s.time; d.good = nil
    local part = d.plan[d.index]
    if part and part.send then part.send(ctx, s) end
end
local function run(ctx, s, elapsed)
    local d = ctx.data
    if d.skip then return "SKIP", d.skip end
    if d.failure then return "FAIL", d.failure end
    if not finite(s.time) or not finite(elapsed) or elapsed < 0 then return "FAIL", "invalid test clock" end
    if s.time < d.last then return "FAIL", "model time reversed" end
    d.last = s.time
    if s.MAIN_POWER ~= 1 then return "FAIL", "main power unavailable" end
    local part = d.plan[d.index]
    if not part then return "PASS", "all observed case assertions satisfied" end
    if part.check(ctx, s) then
        d.good = d.good or s.time
        if s.time - d.good >= part.dwell then advance(ctx, s) end
    else d.good = nil end
    if part == d.plan[d.index] and s.time - d.since >= part.timeout then return "FAIL", part.reason end
end
local function add(id, build, timeout, cleanup)
    M.cases[#M.cases + 1] = {
        id = "nav." .. id, timeout = timeout or 30,
        start = function(ctx, s)
            ctx.data.initial = {}; for k, v in pairs(s) do ctx.data.initial[k] = v end
            ctx.data.last, ctx.data.index = s.time, 0
            if s.MAIN_POWER ~= 1 or not finite(s.time) then
                ctx.data.failure = "initial clock or main power unavailable"; return
            end
            ctx.data.plan, ctx.data.skip = build(ctx, ctx.data.initial)
            if not ctx.data.skip then advance(ctx, s) end
        end,
        step = run,
        cleanup = function(ctx, s)
            if cleanup and ctx.data.initial and not ctx.data.failure then cleanup(ctx, s) end
            nav_page(ctx)
        end,
    }
end
for _, name in ipairs({"MAIN_POWER", "EFM_PHYSICAL_VALID", "EFM_PHYSICAL_GENERATION",
    "F22_RADIONAV_SEQUENCE", "F22_RADIONAV_STAMP", "F22_RADIONAV_SCHEMA", "F22_RADIONAV_VALID",
    "F22_RADIONAV_CLOCK_KIND", "F22_RADIONAV_GENERATION", "F22_UFC_PAGE", "F22_UFC_SCRATCH",
    "F22_UFC_ROW_1", "F22_UFC_ROW_2", "F22_UFC_ROW_3", "F22_UFC_ROW_4", "F22_UFC_ROW_5",
    "F22_COM_RESULT_SEQUENCE", "F22_COM_RESULT_TIME", "F22_COM_NATIVE_READY",
    "F22_COM_RESULT_GENERATION", "F22_COM_REQUEST_GENERATION", "F22_COM_SELECTED", "F22_COM_TUNE_TARGET",
    "F22_GINS_VALID", "F22_GINS_SCHEMA", "F22_GINS_GENERATION", "F22_GINS_WORLD_STAMP",
    "F22_GINS_WORLD_CLOCK_KIND", "EFM_WEIGHT_ON_WHEELS", "F22_INS_READY",
    "F22_GINS_COMMAND_RESULT", "F22_GINS_COMMAND_STATUS"}) do field(name) end
local function tune_case(id, option, key, native, target, restore_command)
    field(key); field(native)
    local function restore(ctx) ctx.command(25, restore_command, ctx.data.initial[key]) end
    add(id, function(ctx)
        return {
            stage(function(c) nav_page(c); digits(c, option, target) end, function(_, s)
                return radio(s) and s[key] == target and s[native] == target
                    and s.F22_RADIONAV_SEQUENCE ~= ctx.data.initial.F22_RADIONAV_SEQUENCE
                    and s.F22_UFC_SCRATCH == "ENTERED"
            end, "UFC tune not achieved by native receiver"),
            stage(restore, function(c, s)
                return radio(s) and saved(key)(c, s) and near(s[native], c.data.initial[key])
            end, "receiver tuning restoration failed"),
        }
    end, 15, restore)
end
tune_case("tacan.ufc_channel", 1, "F22_TCN_CHANNEL", "F22_RADIONAV_TCN_CHANNEL", 111, 10946)
tune_case("ils.ufc_frequency", 2, "F22_ILS_FREQ_KHZ", "F22_RADIONAV_ILS_FREQ_KHZ", 111100, 10947)
field("F22_NAV_COURSE"); field("F22_NAV_COURSE_TRUE"); field("F22_NAV_COURSE_REF_VALID")
add("course.ufc_entry", function(ctx)
    return {
        stage(function(c) nav_page(c); digits(c, 3, "270") end, function(_, v)
            return v.F22_NAV_COURSE == 270 and v.F22_UFC_SCRATCH == "ENTERED"
                and v.F22_NAV_COURSE_REF_VALID == 1 and finite(v.F22_NAV_COURSE_TRUE)
        end, "UFC course entry not achieved"),
        stage(function(c) c.command(25, 10949, ctx.data.initial.F22_NAV_COURSE) end,
            saved("F22_NAV_COURSE"), "course restoration not observed"),
    }
end, 15, function(ctx) ctx.command(25, 10949, ctx.data.initial.F22_NAV_COURSE) end)
local function receiver_cycle(id, key, native, option, count, command_id)
    field(key); field(native)
    local function restore(ctx, s)
        if not finite(s[key]) or not finite(ctx.data.initial[key]) then return end
        for _ = 1, (ctx.data.initial[key] - s[key]) % count do ctx.press(25, command_id) end
    end
    add(id, function(_, s)
        local plan, original = {}, s[key]
        if not finite(original) then return {}, "receiver control unavailable" end
        for offset = 1, count do
            local wanted = (original + offset) % count
            plan[#plan + 1] = stage(function(c) nav_page(c); row(c, option) end, function(_, v)
                return radio(v) and v[key] == wanted and v[native] == wanted
            end, "receiver mode or band not applied")
        end
        return plan
    end, count * 5 + 2, restore)
end
receiver_cycle("tacan.ufc_band", "F22_TCN_BAND", "F22_RADIONAV_TCN_BAND", 4, 2, 10935)
receiver_cycle("tacan.ufc_modes", "F22_TCN_MODE", "F22_RADIONAV_TCN_MODE", 5, 5, 10936)
local function rejected(id, open, option, text, key, error_text)
    field(key)
    add(id, function(ctx)
        return {stage(function(c) open(c); digits(c, option, text) end, function(_, s)
            local label = s["F22_UFC_ROW_" .. option]
            return s[key] == ctx.data.initial[key] and type(label) == "string"
                and label:find(error_text, 1, true) ~= nil and s.F22_UFC_SCRATCH ~= "ENTERED"
        end, "invalid entry was not visibly rejected", 4, .4)}
    end, 8)
end
rejected("tacan.invalid_channel", nav_page, 1, "127", "F22_TCN_CHANNEL", "RANGE")
rejected("ils.invalid_frequency", nav_page, 2, "110200", "F22_ILS_FREQ_KHZ", "ILS")
local function toggle(id, open, option, key, device, command_id, valid)
    field(key)
    local function restore(ctx, s)
        if s[key] ~= ctx.data.initial[key] then ctx.press(device, command_id) end
    end
    add(id, function(_, s)
        local original = s[key]
        return {
            stage(function(c) open(c); row(c, option) end, function(c, v)
                return v[key] == 1 - original and (not valid or valid(c, v))
            end, "UFC toggle outcome not observed"),
            stage(function(c) open(c); row(c, option) end, function(c, v)
                return v[key] == original and (not valid or valid(c, v))
            end, "UFC toggle restoration not observed"),
        }
    end, 15, restore)
end
toggle("gps.aiding", setup_page, 2, "F22_GPS_AID", 25, 10940, function(_, s)
    return gins(s) and s.F22_INS_READY == 1 and s.F22_INS_ESTIMATE_VALID == 1
        and s.F22_INS_COASTING == 1 - s.F22_GPS_AID
end)
field("F22_INS_ESTIMATE_VALID"); field("F22_INS_COASTING")
toggle("reference.true_magnetic", setup_page, 1, "F22_NAV_REFERENCE", 25, 10939)
local function role_case(role, option)
    local key = field("F22_GINS_" .. role .. "_SOURCE")
    local function restore(ctx) ctx.command(25, 11849 + option, ctx.data.initial[key]) end
    add("ins.select_" .. role:lower(), function(_, s)
        local initial = s[key]
        return {
            stage(function(c) gins_page(c); row(c, option) end, function(_, v)
                return gins(v) and v[key] == 3 - initial and v.F22_UFC_SCRATCH == "ENTERED"
            end, "GINS role selection not acknowledged"),
            stage(restore, function(c, v) return gins(v) and saved(key)(c, v) end,
                "GINS role restoration not observed"),
        }
    end, 15, restore)
end
for index, role in ipairs({"NAV", "HUD", "SFG"}) do role_case(role, index) end
for index = 1, 2 do
    for _, suffix in ipairs({"ALIGN_KIND", "ALIGN_TOTAL", "ALIGN_PROGRESS", "POSITION_READY"}) do
        field("F22_GINS_" .. index .. "_" .. suffix)
    end
end
local function align_case(kind, duration, name)
    add("ins.align_" .. name, function(_, s)
        if s.EFM_WEIGHT_ON_WHEELS ~= 1 then return {}, "requires stationary ground phase" end
        local prefix = "F22_GINS_" .. tostring(s.F22_GINS_NAV_SOURCE) .. "_"
        return {
            stage(function(c) align_page(c); row(c, kind + 1) end, function(_, v)
                return gins(v) and v.F22_GINS_COMMAND_RESULT == 1 and v[prefix .. "ALIGN_KIND"] == kind
                    and v[prefix .. "ALIGN_TOTAL"] == duration and v[prefix .. "POSITION_READY"] == 0
            end, "ground alignment request not accepted"),
            stage(nil, function(_, v)
                return gins(v) and v[prefix .. "ALIGN_PROGRESS"] == duration
                    and v[prefix .. "POSITION_READY"] == 1 and v.F22_INS_READY == 1
            end, "alignment did not complete stationary", duration + 12, 1),
        }
    end, duration + 22)
    M.cases[#M.cases].ground = true
end
align_case(0, 480, "normal"); align_case(1, 90, "retained"); align_case(2, 30, "training")
add("ins.airborne_alignment_rejected", function(_, s)
    if s.EFM_WEIGHT_ON_WHEELS ~= 0 then return {}, "requires airborne phase" end
    return {stage(function(c) align_page(c); row(c, 1) end, function(_, v)
        return gins(v) and v.F22_GINS_COMMAND_RESULT == 2 and v.F22_INS_READY == s.F22_INS_READY
            and v.F22_GINS_COMMAND_STATUS == "ALIGN NEEDS STATIONARY GROUND"
    end, "airborne alignment not rejected", 4, .4)}
end, 8)
local function com_case(index)
    local prefix = "F22_COM" .. index .. "_"
    for _, suffix in ipairs({"READBACK_VALID", "TUNED_HZ", "NOMINAL_HZ", "ACTUAL_ON", "ACTUAL_VOLUME", "PRESET"}) do
        field(prefix .. suffix)
    end
    local wanted = ({306000, 128000, 252000})[index]
    local function restore(ctx)
        local initial = ctx.data.initial
        ctx.command(35, 11460, index); ctx.command(35, 11461, initial[prefix .. "NOMINAL_HZ"] / 1000)
        ctx.command(35, 11463, initial[prefix .. "ACTUAL_ON"])
        ctx.command(35, 11464, initial[prefix .. "ACTUAL_VOLUME"])
    end
    add("com" .. index .. ".ufc_tune_volume_power", function(ctx)
        return {
            stage(function(c) com_page(c, index); digits(c, 1, wanted) end, function(_, s)
                return com(s, index) and s[prefix .. "NOMINAL_HZ"] == wanted * 1000
                    and s.F22_UFC_SCRATCH == "ENTERED" and s.F22_COM_TUNE_TARGET == index -- COM3 is tune-only (RX monitor)
            end, "native COM frequency not achieved"),
            stage(function(c) digits(c, 3, "50") end, function(_, s)
                return com(s, index) and near(s[prefix .. "ACTUAL_VOLUME"], .5)
            end, "native COM volume not achieved"),
            stage(function(c) row(c, 2) end, function(_, s)
                return com(s, index) and s[prefix .. "ACTUAL_ON"] == 1 - ctx.data.initial[prefix .. "ACTUAL_ON"]
            end, "native COM power not achieved"),
            stage(restore, function(_, s)
                return com(s, index) and near(s[prefix .. "NOMINAL_HZ"], ctx.data.initial[prefix .. "NOMINAL_HZ"])
                    and near(s[prefix .. "ACTUAL_VOLUME"], ctx.data.initial[prefix .. "ACTUAL_VOLUME"])
                    and s[prefix .. "ACTUAL_ON"] == ctx.data.initial[prefix .. "ACTUAL_ON"]
            end, "native COM restoration not achieved"),
        }
    end, 25, function(ctx)
        restore(ctx); ctx.command(35, 11460, ctx.data.initial.F22_COM_SELECTED)
    end)
    rejected("com" .. index .. ".invalid_frequency", function(c) com_page(c, index) end,
        1, "170000", prefix .. "NOMINAL_HZ", "AM 25 KHZ STEP")
end
for index = 1, 3 do com_case(index) end
local function preset_case(index)
    local key = "F22_COM" .. index .. "_NOMINAL_HZ"
    local frequency = ({307000, 129000, 253000})[index]
    local function restore(ctx)
        ctx.command(35, 11460, index); ctx.command(35, 11461, ctx.data.initial[key] / 1000)
    end
    add("com" .. index .. ".ufc_preset_recall", function(ctx)
        return {
            stage(function(c) com_page(c, index); row(c, 5); digits(c, 4, "20") end,
                eq("F22_UFC_SCRATCH", "PRESET SAVE REQUESTED"), "preset store not acknowledged"),
            stage(function(c) row(c, 5); digits(c, 1, frequency) end, function(_, s)
                return com(s, index) and s[key] == frequency * 1000 and s.F22_UFC_SCRATCH == "ENTERED"
            end, "intermediate COM tune not achieved"),
            stage(function(c) row(c, 5); digits(c, 3, "20") end, function(_, s)
                return com(s, index) and near(s[key], ctx.data.initial[key])
                    and s["F22_COM" .. index .. "_PRESET"] == 20
            end, "stored COM preset did not restore achieved frequency"),
        }
    end, 20, restore)
end
for index = 1, 3 do preset_case(index) end


for _, key in ipairs({"F22_NAV_VALID", "F22_NAV_OWN_VALID", "F22_NAV_OWN_N", "F22_NAV_OWN_E",
    "F22_NAV_TARGET_N", "F22_NAV_TARGET_E", "F22_NAV_ROUTE_COUNT", "HUD_WP_INDEX", "HUD_WP_VALID",
    "HUD_WP_RANGE_NM", "F22_NAV_AUTO", "F22_NAV_MARK_ACTIVE", "F22_NAV_MARK_SEQUENCE",
    "F22_NAV_MARK_SLOT", "F22_NAV_MARK_RESULT", "F22_NAV_MARK_COUNT", "F22_NAV_ROUTE_SELECTED",
    "F22_NAV_FIX_GEO_VALID", "F22_NAV_FIX_LAT", "F22_NAV_FIX_LON", "F22_NAV_FIX_ALT_FT",
    "F22_NAV_EDIT_ACK_ALT_FT", "F22_NAV_EDIT_STATUS", "F22_NAV_CLOCK_INPUT", "F22_NAV_CLOCK_TEXT",
    "F22_NAV_ARRIVAL_INPUT", "F22_NAV_ARRIVAL_DAY", "F22_NAV_TIMING_DESTINATION", "F22_NAV_TIMING_VALID",
    "F22_NAV_TARGET_REQUEST_SEQUENCE", "F22_NAV_TARGET_REQUEST_VALID", "F22_NAV_TARGET_ACK_SEQUENCE",
    "F22_NAV_DESIGNATE_STATUS", "F22_NAV_DESIGNATED", "HUD_AG_TARGET_VALID", "HUD_AG_MARK_NORTH", "HUD_AG_MARK_EAST",
    "F22_TCN_BRG_VALID", "F22_TCN_RANGE_VALID", "F22_TCN_RANGE_M", "F22_ILS_LOC_VALID", "F22_ILS_GS_VALID"}) do
    field(key)
end
local function geometry(s)
    if s.F22_NAV_VALID ~= 1 or s.F22_NAV_OWN_VALID ~= 1 or s.HUD_WP_VALID ~= 1 then return false end
    for _, key in ipairs({"export_n", "export_e", "F22_NAV_OWN_N", "F22_NAV_OWN_E",
        "F22_NAV_TARGET_N", "F22_NAV_TARGET_E", "HUD_WP_RANGE_NM"}) do
        if not finite(s[key]) then return false end
    end
    local own_error = (s.F22_NAV_OWN_N - s.export_n)^2 + (s.F22_NAV_OWN_E - s.export_e)^2
    local range = math.sqrt((s.F22_NAV_TARGET_N - s.F22_NAV_OWN_N)^2
        + (s.F22_NAV_TARGET_E - s.F22_NAV_OWN_E)^2) / 1852
    return own_error <= 100^2 and near(range, s.HUD_WP_RANGE_NM, .1)
end
add("route.geometry", function()
    return {stage(press(8, 11819), function(_, s) return geometry(s) end,
        "route geometry or observed ownship inconsistent", 8, 1)}
end, 12)
local function manual(ctx, s)
    ctx.press(8, 11819)
    if s.F22_NAV_AUTO == 1 then ctx.press(8, 10832) end
end
local function restore_auto(ctx, s)
    if s.F22_NAV_AUTO ~= ctx.data.initial.F22_NAV_AUTO then ctx.press(8, 10832) end
end
add("route.next_previous", function(_, s)
    if not finite(s.F22_NAV_ROUTE_COUNT) or s.F22_NAV_ROUTE_COUNT < 2 then
        return {}, "mission requires at least two navigable waypoints"
    end
    local original = s.HUD_WP_INDEX
    local next_id = original + 1
    return {
        stage(function(c, v) manual(c, v); c.press(8, 10831) end, function(_, v)
            return geometry(v) and v.HUD_WP_INDEX == math.max(2, original - 1)
        end, "previous waypoint not selected"),
        stage(function(c) c.press(8, 10830) end, function(_, v)
            return geometry(v) and v.HUD_WP_INDEX == (original == 2 and next_id or original)
        end, "next waypoint not selected"),
        stage(function(c) if original == 2 then c.press(8, 10831) end end, function(_, v)
            return geometry(v) and v.HUD_WP_INDEX == original
                and near(v.F22_NAV_TARGET_N, s.F22_NAV_TARGET_N)
                and near(v.F22_NAV_TARGET_E, s.F22_NAV_TARGET_E)
        end, "waypoint restoration not observed"),
        stage(restore_auto, saved("F22_NAV_AUTO"), "route sequencing preference restoration failed"),
    }
end, 25, restore_auto)
add("route.auto_manual", function(_, s)
    return {
        stage(press(8, 10832), eq("F22_NAV_AUTO", 1 - s.F22_NAV_AUTO), "manual auto toggle failed"),
        stage(press(8, 10832), saved("F22_NAV_AUTO"), "manual auto restore failed"),
    }
end, 15, restore_auto)
add("route.designate_clear", function(_, s)
    return {
        stage(press(8, 10841), function(_, v)
            return v.F22_NAV_TARGET_REQUEST_SEQUENCE > s.F22_NAV_TARGET_REQUEST_SEQUENCE
                and v.F22_NAV_TARGET_ACK_SEQUENCE == v.F22_NAV_TARGET_REQUEST_SEQUENCE
                and v.F22_NAV_DESIGNATED == 1 and v.HUD_AG_TARGET_VALID == 1
                and near(v.HUD_AG_MARK_NORTH, s.F22_NAV_TARGET_N, 1) and near(v.HUD_AG_MARK_EAST, s.F22_NAV_TARGET_E, 1)
        end, "waypoint designation not accepted by target owner"),
        stage(press(8, 10842), function(_, v)
            return v.F22_NAV_TARGET_REQUEST_VALID == 0 and v.F22_NAV_DESIGNATED == 0
                and v.HUD_AG_TARGET_VALID == 0 and v.F22_NAV_DESIGNATE_STATUS == 6
        end, "waypoint target did not clear"),
    }
end, 15, press(8, 10842))
local function undo(ctx) ctx.press(8, 10840) end
add("route.ufc_edit_undo", function(ctx, s)
    if s.F22_NAV_FIX_GEO_VALID ~= 1 then return {}, "selected waypoint geodetic coordinates unavailable" end
    local wanted = math.floor(s.F22_NAV_FIX_ALT_FT + .5) + 100
    return {
        stage(function(c) c.press(7, 11030); digits(c, 4, wanted) end, function(_, v)
            local achieved = v.F22_UFC_SCRATCH == "ENTERED" and near(v.F22_NAV_EDIT_ACK_ALT_FT, wanted)
                and near(v.F22_NAV_FIX_ALT_FT, wanted)
                and near(v.F22_NAV_FIX_LAT, s.F22_NAV_FIX_LAT, 1e-7)
                and near(v.F22_NAV_FIX_LON, s.F22_NAV_FIX_LON, 1e-7)
            if achieved then ctx.data.edited = true end
            return achieved
        end, "UFC waypoint edit not atomically acknowledged"),
        stage(undo, function(_, v)
            return near(v.F22_NAV_FIX_ALT_FT, s.F22_NAV_FIX_ALT_FT)
                and v.F22_NAV_EDIT_STATUS == "UNDO COMPLETE"
        end, "waypoint undo did not restore elevation"),
    }
end, 16, function(ctx, s)
    if ctx.data.edited and not near(s.F22_NAV_FIX_ALT_FT, ctx.data.initial.F22_NAV_FIX_ALT_FT) then undo(ctx) end
end)
local function coordinate(value, latitude)
    local magnitude = math.min(math.abs(value) + .001, latitude and 89.9 or 179.9)
    local degrees = math.floor(magnitude)
    local minutes = math.floor((magnitude - degrees) * 60000 + .5)
    local text = string.format(latitude and "%02d%05d" or "%03d%05d", degrees, minutes)
    return text, (value < 0 and -1 or 1) * (degrees + minutes / 60000)
end
field("F22_NAV_EDIT_ACK_ID")
add("route.ufc_new_coordinates_undo", function(ctx, s)
    if s.F22_NAV_FIX_GEO_VALID ~= 1 or s.F22_NAV_ROUTE_COUNT >= 255 then
        return {}, "requires geodetic route with one free waypoint slot"
    end
    local id = s.F22_NAV_ROUTE_COUNT + 2
    local lat_text, lat = coordinate(s.F22_NAV_FIX_LAT, true)
    local lon_text, lon = coordinate(s.F22_NAV_FIX_LON, false)
    return {
        stage(function(c) c.press(7, 11030); digits(c, 1, id) end,
            eq("F22_UFC_SCRATCH", "NEED LAT/LON"), "new point draft did not require coordinates"),
        stage(function(c) digits(c, 2, lat_text) end, function(_, v)
            return v.F22_UFC_SCRATCH == "NEED LAT/LON" and v.F22_NAV_ROUTE_COUNT == s.F22_NAV_ROUTE_COUNT
        end, "partial latitude draft unexpectedly committed"),
        stage(function(c) digits(c, 3, lon_text) end, function(_, v)
            local achieved = v.F22_UFC_SCRATCH == "ENTERED" and v.F22_NAV_EDIT_ACK_ID == id
                and v.HUD_WP_INDEX == id and v.F22_NAV_ROUTE_COUNT == s.F22_NAV_ROUTE_COUNT + 1
                and near(v.F22_NAV_FIX_LAT, lat, 1e-7) and near(v.F22_NAV_FIX_LON, lon, 1e-7)
            if achieved then ctx.data.edited = true end
            return achieved
        end, "complete coordinate draft not atomically committed"),
        stage(undo, function(_, v)
            return v.F22_NAV_EDIT_STATUS == "UNDO COMPLETE" and v.HUD_WP_INDEX == s.HUD_WP_INDEX
                and v.F22_NAV_ROUTE_COUNT == s.F22_NAV_ROUTE_COUNT
        end, "new waypoint undo failed"),
    }
end, 24, function(ctx, s)
    if ctx.data.edited and s.F22_NAV_ROUTE_COUNT ~= ctx.data.initial.F22_NAV_ROUTE_COUNT then undo(ctx) end
end)
rejected("route.invalid_coordinate", function(c) c.press(7, 11030) end,
    2, "9060000", "F22_NAV_FIX_LAT", "MIN 00-59.999")
add("marks.capture_select_direct", function(_, s)
    local slot = s.F22_NAV_MARK_SEQUENCE % 9 + 1
    return {
        stage(function(c) c.press(7, 11034); row(c, 1) end, function(_, v)
            return v.F22_NAV_MARK_SEQUENCE == s.F22_NAV_MARK_SEQUENCE + 1 and v.F22_NAV_MARK_RESULT == 1
                and v.F22_UFC_SCRATCH == "ENTERED"
        end, "ownship mark capture not acknowledged"),
        stage(function(c) digits(c, 2, slot) end, eq("F22_NAV_MARK_SLOT", slot), "mark selection failed"),
        stage(function(c) row(c, 3) end, function(_, v)
            return v.F22_NAV_MARK_ACTIVE == 1 and v.HUD_WP_INDEX == -slot
                and near(v.F22_NAV_TARGET_N, s.F22_NAV_OWN_N, 200)
                and near(v.F22_NAV_TARGET_E, s.F22_NAV_OWN_E, 200)
        end, "captured mark not used as direct navigation target"),
        stage(press(8, 11819), eq("F22_NAV_MARK_ACTIVE", 0), "route mode restoration failed"),
    }
end, 25, function(ctx)
    ctx.press(8, 11819); ctx.command(8, 11811, ctx.data.initial.F22_NAV_MARK_SLOT)
end)
add("time.ufc_clock_arrival_day", function(_, s)
    return {
        stage(function(c) time_page(c); digits(c, 1, "120000") end, function(_, v)
            return v.F22_NAV_CLOCK_INPUT == 120000 and v.F22_UFC_SCRATCH == "ENTERED"
                and type(v.F22_NAV_CLOCK_TEXT) == "string" and v.F22_NAV_CLOCK_TEXT:sub(1, 6) == "UTC 12"
        end, "manual UTC transaction not achieved"),
        stage(function(c) digits(c, 2, "130000") end, function(_, v)
            return v.F22_NAV_ARRIVAL_INPUT == 130000 and v.F22_UFC_SCRATCH == "ENTERED"
        end, "arrival transaction not achieved"),
        stage(function(c) digits(c, 3, s.HUD_WP_INDEX) end, eq("F22_NAV_TIMING_DESTINATION", s.HUD_WP_INDEX),
            "route timing destination not selected"),
        stage(function(c) row(c, 4) end, eq("F22_NAV_ARRIVAL_DAY", 1 - s.F22_NAV_ARRIVAL_DAY),
            "arrival day toggle not achieved"),
        stage(function(c) row(c, 4) end, saved("F22_NAV_ARRIVAL_DAY"), "arrival day restoration failed"),
    }
end, 30, function(ctx)
    ctx.command(8, 11813, ctx.data.initial.F22_NAV_CLOCK_INPUT)
    ctx.command(8, 11816, ctx.data.initial.F22_NAV_ARRIVAL_DAY); ctx.press(8, 11817)
end)
rejected("time.invalid_hhmmss", time_page, 1, "126099", "F22_NAV_CLOCK_INPUT", "HHMMSS")
local function alt_page(ctx) nav_page(ctx); ctx.press(7, 3005) end
local function alt_display(ctx) alt_page(ctx); ctx.press(7, 3013) end
for _, key in ipairs({"F22_ALTIMETER_NATIVE_READY", "F22_ALTIMETER_NATIVE_VALID", "F22_ALTIMETER_RESULT_TIME",
    "F22_ALT_ACTUAL_PRESSURE_MMHG", "F22_ALT_PRESSURE_MMHG", "F22_ALT_UNITS", "F22_ALT_STD",
    "F22_ALT_SNAPSHOT_SEQUENCE", "F22_ALT_SNAPSHOT_SCHEMA", "F22_ALT_SNAPSHOT_GENERATION",
    "F22_ALT_SNAPSHOT_TIME", "F22_ALT_SNAPSHOT_CLOCK_KIND", "F22_ALT_BARO_VALID", "F22_ALT_BARO_FT",
    "F22_ALT_RADAR_VALID", "F22_ALT_RADAR_FT", "F22_ALT_STANDBY_VALID", "F22_ALT_STANDBY_FT",
    "F22_ALT_BARO_FLOOR", "F22_ALT_RADAR_FLOOR", "F22_ALT_SELECTION", "F22_ALT_MINIMA_FT",
    "F22_ALT_MINIMA_SOURCE", "HUD_ALT_VALID", "HUD_ALT_SOURCE_TEXT", "HUD_ALT_FT"}) do field(key) end
local function altitude(s)
    local seq, time = s.F22_ALT_SNAPSHOT_SEQUENCE, s.F22_ALT_SNAPSHOT_TIME
    return finite(seq) and seq >= 2 and seq % 2 == 0 and s.F22_ALT_SNAPSHOT_SCHEMA == 1
        and s.F22_ALT_SNAPSHOT_CLOCK_KIND == 2 and s.EFM_PHYSICAL_VALID == 1
        and s.F22_ALT_SNAPSHOT_GENERATION == s.EFM_PHYSICAL_GENERATION
        and finite(time) and s.time - time >= -.01 and s.time - time <= .2
end
local function pressure(s, expected)
    local time = s.F22_ALTIMETER_RESULT_TIME
    return altitude(s) and s.F22_ALTIMETER_NATIVE_READY == 1 and s.F22_ALTIMETER_NATIVE_VALID == 1
        and finite(time) and s.time - time >= -.01 and s.time - time <= .2
        and near(s.F22_ALT_PRESSURE_MMHG, expected, .02)
        and near(s.F22_ALT_ACTUAL_PRESSURE_MMHG, expected, .02)
end
local function restore_pressure(ctx, s)
    local initial = ctx.data.initial
    ctx.command(27, 11024, initial.F22_ALT_PRESSURE_MMHG)
    if initial.F22_ALT_STD == 1 then ctx.press(27, 11020) end
    if s.F22_ALT_UNITS ~= initial.F22_ALT_UNITS then ctx.press(27, 11023) end
end
add("alt.ufc_pressure_std_units", function(_, initial)
    return {
        stage(function(c, v)
            alt_page(c); if v.F22_ALT_UNITS == 1 then row(c, 4) end; digits(c, 1, "3000")
        end, function(_, v) return pressure(v, 762) and v.F22_UFC_SCRATCH == "ENTERED" end,
            "entered QNH not achieved by native altimeter"),
        stage(function(c) row(c, 5) end, function(_, v)
            return pressure(v, 760) and v.F22_ALT_STD == 1
        end, "standard pressure not achieved by native altimeter"),
        stage(function(c) row(c, 5) end, function(_, v)
            return pressure(v, 762) and v.F22_ALT_STD == 0
        end, "QNH not restored after standard pressure"),
        stage(function(c) row(c, 4); digits(c, 1, "1010") end, function(_, v)
            return pressure(v, 1010 * .750061683) and v.F22_ALT_UNITS == 1 and v.F22_UFC_SCRATCH == "ENTERED"
        end, "HPA entry not achieved by native altimeter"),
        stage(restore_pressure, function(_, v)
            return pressure(v, initial.F22_ALT_PRESSURE_MMHG) and v.F22_ALT_UNITS == initial.F22_ALT_UNITS
                and v.F22_ALT_STD == initial.F22_ALT_STD
        end, "altimeter pressure or units restoration failed"),
    }
end, 30, restore_pressure)
local function setting(id, open, option, key, value, command_id)
    local function restore(ctx) ctx.command(27, command_id, ctx.data.initial[key]) end
    add(id, function()
        return {
            stage(function(c) open(c); digits(c, option, value) end, function(_, v)
                return altitude(v) and v[key] == value and v.F22_UFC_SCRATCH == "ENTERED"
            end, "altitude numeric setting not acknowledged"),
            stage(restore, saved(key), "altitude numeric setting restoration failed"),
        }
    end, 15, restore)
end
setting("alt.ufc_baro_floor", alt_page, 2, "F22_ALT_BARO_FLOOR", 1500, 11025)
setting("alt.ufc_radar_floor", alt_page, 3, "F22_ALT_RADAR_FLOOR", 500, 11026)
setting("alt.ufc_minima", alt_display, 2, "F22_ALT_MINIMA_FT", 3000, 11028)
rejected("alt.invalid_pressure", alt_page, 1, "99999", "F22_ALT_PRESSURE_MMHG", "BARO RANGE")
local function selected_altitude(s, selected)
    local source = ({"BARO", "RADAR", "STANDBY"})[selected + 1]
    local label = ({"BARO", "RDR", "STBY"})[selected + 1]
    return altitude(s) and s.F22_ALT_SELECTION == selected and s["F22_ALT_" .. source .. "_VALID"] == 1
        and s.HUD_ALT_VALID == 1 and s.HUD_ALT_SOURCE_TEXT == label
        and near(s.HUD_ALT_FT, s["F22_ALT_" .. source .. "_FT"], 5)
end
add("alt.ufc_display_sources", function(_, initial)
    local plan = {}
    for offset = 1, 3 do
        local selected = (initial.F22_ALT_SELECTION + offset) % 3
        plan[#plan + 1] = stage(function(c) alt_display(c); row(c, 1) end, function(_, v)
            return selected_altitude(v, selected) and v.F22_UFC_SCRATCH == "ENTERED"
        end, "selected altitude source not displayed from current source")
    end
    return plan
end, 20, function(ctx) ctx.command(27, 11027, ctx.data.initial.F22_ALT_SELECTION) end)
local function reception(kind)
    add(kind .. ".received_signal", function(ctx)
        local fixture = ctx.fixture or {}
        local frequency = kind == "tacan" and fixture.tacan_channel or fixture.ils_khz
        if not finite(frequency) then return {}, "requires configured RF beacon and reception geometry fixture" end
        local function tune(c, s)
            if kind == "tacan" then
                if type(c.mission) ~= "function" then c.data.failure = "RF fixture activation unavailable"; return end
                local ok, result = pcall(c.mission, "return F22SuiteFixture.activate('navigation')")
                if not ok or result ~= "OK" then c.data.failure = "RF fixture activation failed"; return end
            end
            nav_page(c); digits(c, kind == "tacan" and 1 or 2, frequency)
            if kind == "tacan" then
                if s.F22_TCN_BAND ~= (fixture.tacan_band or 0) then c.press(25, 10935) end
                for _ = 1, (2 - s.F22_TCN_MODE) % 5 do c.press(25, 10936) end
            end
        end
        return {stage(tune, function(_, s)
            if not radio(s) then return false end
            if kind == "tacan" then
                return s.F22_RADIONAV_TCN_CHANNEL == frequency and s.F22_RADIONAV_TCN_MODE == 2
                    and s.F22_TCN_BRG_VALID == 1 and s.F22_TCN_RANGE_VALID == 1 and s.F22_TCN_RANGE_M > 0
            end
            return s.F22_RADIONAV_ILS_FREQ_KHZ == frequency and s.F22_ILS_LOC_VALID == 1 and s.F22_ILS_GS_VALID == 1
        end, "fixture receiver has no achieved signal", 20, 2)}
    end, 25)
    if kind == "ils" then M.cases[#M.cases].approach = true end
end
reception("tacan"); reception("ils")
return M
