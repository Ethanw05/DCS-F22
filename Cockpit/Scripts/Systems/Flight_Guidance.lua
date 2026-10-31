-- GPL-3.0-or-later. Cockpit controls; actual AFCS state is published by the EFM.
local dev = GetSelf()
dofile(LockOn_Options.script_path .. "devices.lua")
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local Preload = dofile(LockOn_Options.script_path .. "Systems/CNI_Preload.lua")
-- Selected pose feeds the 50Hz HUD/ADIs; keep their observation cadence compatible.
-- Requested 100Hz is a mod scheduling policy, not an F-22 gyro specification.
make_default_activity(0.01)
local handles = {}
local function h(k)
    if not handles[k] then
        handles[k] = get_param_handle(k)
    end
    return handles[k]
end

local function get(k)
    return h(k):get()
end

local function set(k, v)
    h(k):set(v)
end
local hud_status = dofile(LockOn_Options.script_path .. "Systems/AP_HUD_Status.lua").new(get, set)
local Magnetic = dofile(LockOn_Options.script_path .. "Systems/Magnetic_Reference.lua")
local Physical = dofile(LockOn_Options.script_path .. "Systems/Physical_Snapshot.lua")
local Currentness = dofile(LockOn_Options.script_path .. "Systems/Cockpit_Currentness.lua")
local reference_physical = Physical.new(get, { "EFM_PHYSICAL_WORLD_STAMP", "EFM_PHYSICAL_WORLD_CLOCK_KIND" })
local reference_currentness = Currentness.new()
local status_clock, status_dirty = nil, true
local function status_due()
    local now = Currentness.clock()
    if type(now) ~= "number" or now ~= now or math.abs(now) >= 1e9 then
        status_clock, status_dirty = nil, true
        return true
    end
    if not status_dirty and status_clock and now >= status_clock and now - status_clock < 0.049 then
        return false
    end
    status_clock, status_dirty = now, false
    return true
end
local references = dofile(LockOn_Options.script_path .. "Systems/Gins_References.lua").new(get, set, get_base_data())
for _, k in ipairs({
    "F22_AP_ACTIVE",
    "F22_AP_ROLL_MODE",
    "F22_AP_PITCH_MODE",
    "F22_AP_AT",
    "F22_AP_MACH_HOLD",
    "F22_AP_HEADING",
    "F22_AP_ALT",
    "F22_AP_VS",
    "F22_AP_SPEED",
    "F22_AP_MACH",
    "F22_AP_REASON",
    "F22_AP_OVERRIDE",
    "F22_AP_READY",
    "F22_AP_CLOCK",
    "F22_NAV_CONFIG_PATH",
    "F22_AP_STATUS_TEXT",
    "F22_AP_HDG_TEXT",
    "F22_AP_ALT_TEXT",
    "F22_AP_SPEED_TEXT",
    "F22_AP_VS_TEXT",
    "F22_TCN_CHANNEL",
    "F22_TCN_BAND",
    "F22_TCN_MODE",
    "F22_ILS_FREQ_KHZ",
    "F22_NAV_SOURCE",
    "F22_NAV_REFERENCE",
    "F22_NAV_OBS",
    "F22_NAV_COURSE",
    "F22_NAV_CRS_TEXT",
    "F22_NAV_SOURCE_TEXT",
    "F22_TCN_TUNE_TEXT",
    "F22_ILS_TUNE_TEXT",
    "F22_INS_READY",
    "F22_INS_STATUS_TEXT",
    "F22_GPS_AID",
}) do
    h(k)
end
for _, key in ipairs({
    "F22_AP_STATUS_TEXT",
    "F22_AP_HDG_TEXT",
    "F22_AP_ALT_TEXT",
    "F22_AP_SPEED_TEXT",
    "F22_AP_VS_TEXT",
    "F22_NAV_CRS_TEXT",
    "F22_NAV_SOURCE_TEXT",
    "F22_TCN_TUNE_TEXT",
    "F22_ILS_TUNE_TEXT",
    "F22_INS_STATUS_TEXT",
}) do
    set(key, "")
end
local light_control = dofile(LockOn_Options.script_path .. "Systems/External_Light_Control.lua").new(
    get_cockpit_draw_argument_value,
    function(owner, command, value)
        local device = GetDevice(devices[owner])
        if device and type(device.performClickableAction) == "function" then
            device:performClickableAction(command, value, false)
        end
    end
)
for command = 10505, 10512 do
    dev:listen_command(command)
end
for command = 11905, 11912 do
    dev:listen_command(command)
end
local course_true = 0
local function course_reference()
    local selected = get("F22_NAV_REFERENCE")
    if selected == 0 then
        return 0
    end
    if selected ~= 1 then
        return
    end
    local now = Currentness.clock()
    reference_physical:update()
    if not reference_currentness:update(reference_physical, now) then
        return
    end
    local variation = Magnetic.declination(get, reference_physical.generation, now)
    if variation ~= nil then
        return math.deg(variation)
    end
end

local function publish_course()
    local reference = course_reference()
    set("F22_NAV_COURSE_SCHEMA", 1)
    set("F22_NAV_COURSE_TRUE", course_true)
    set("F22_NAV_COURSE_REF_VALID", reference and 1 or 0)
    if reference then
        set("F22_NAV_COURSE", (course_true - reference) % 360)
    end
end
for _, key in ipairs({
    "F22_NAV_COURSE_SCHEMA",
    "F22_NAV_COURSE_TRUE",
    "F22_NAV_COURSE_REF_VALID",
    "F22_MAG_VALID",
    "F22_MAG_DECL",
}) do
    h(key)
end
local frequencies = {}
for f = 108100, 111900, 200 do
    frequencies[#frequencies + 1] = f
    frequencies[#frequencies + 1] = f + 50
end
local frequency_index = 23 -- 110.30 MHz
local names = { [0] = "OFF", [1] = "REC", [2] = "T/R", [3] = "A/A REC", [4] = "A/A T/R" }
function post_initialize()
    status_clock, status_dirty = nil, true
    hud_status:invalidate()
    set("F22_ENTRY_GUIDANCE_ACTIVE", 0)
    set("F22_NAV_CONFIG_PATH", LockOn_Options.script_path .. "Systems/TACAN_Native.lua")
    local channel, band, mode = Preload.tacan()
    set("F22_TCN_CHANNEL", channel)
    set("F22_TCN_BAND", band)
    set("F22_TCN_MODE", mode)
    set("F22_ILS_FREQ_KHZ", frequencies[frequency_index])
    set("F22_NAV_SOURCE", 0)
    course_true = 0
    set("F22_NAV_REFERENCE", 0)
    set("F22_NAV_OBS", 0)
    publish_course()
    set("F22_GPS_AID", 1)
    local birth = LockOn_Options.init_conditions.birth_place
    references:reset(birth ~= "GROUND_COLD")
end
for c = 10930, 10949 do
    dev:listen_command(c)
end
for c = 10950, 10969 do
    dev:listen_command(c)
end
for c = 11010, 11016 do
    dev:listen_command(c)
end
dev:listen_command(11830)
for command = 11850, 11853 do
    dev:listen_command(command)
end

local function apply_command(command, value)
    if command >= 11850 and command <= 11852 then
        return references:select(({ "NAV", "HUD", "SFG" })[command - 11849], value)
    elseif command == 11853 then
        return references:align(value)
    end
    if command == 11830 and value > 0 and get("MAIN_POWER") > 0.5 then
        set("F22_NAV_SOURCE", 0)
        return
    end
    if command == 11016 and value > 0 then
        dispatch_action(nil, 11626, 1)
        return
    end
    if command >= 10505 and command <= 10512 or command >= 11905 and command <= 11912 then
        if type(value) == "number" and decode(value, devices.FLIGHT_GUIDANCE) > 0 then
            light_control:command(command)
        end
        return
    end
    if command >= 11010 and command <= 11015 then
        if type(value) == "number" and value == value and math.abs(value) < 1e7 and get("MAIN_POWER") > 0.5 then
            dispatch_action(nil, 11620 + command - 11010, value)
        end
        return
    end
    local changes_guidance = command >= 10930 and command <= 10938 or command >= 10943 and command <= 10949
    if changes_guidance and type(value) == "number" and value > 0 then
        set("F22_NAV_STEER_VALID", 0)
    end
    if command == 10946 or command == 10947 or command == 10949 then
        if type(value) ~= "number" or value ~= value or get("MAIN_POWER") < 0.5 then
            return
        end
        if command == 10946 and value % 1 == 0 and value >= 1 and value <= 126 then
            set("F22_TCN_CHANNEL", value)
        elseif
            command == 10947
            and value >= 108100
            and value <= 111950
            and (value % 200 == 100 or value % 200 == 150)
        then
            for i, f in ipairs(frequencies) do
                if f == value then
                    frequency_index = i
                    set("F22_ILS_FREQ_KHZ", value)
                    break
                end
            end
        elseif command == 10949 and value >= 0 and value < 360 then
            local reference = course_reference()
            if reference then
                course_true = (value + reference) % 360
                publish_course()
            end
        end
        return
    end
    value = decode(value, devices.FLIGHT_GUIDANCE)
    -- The paddle release is a separate command and must work without main power.
    if command == 10962 and value > 0 then
        dispatch_action(nil, 11612, 1)
        return
    end
    if value <= 0 then
        return
    end
    if command == 10953 then
        dispatch_action(nil, 11603, 1)
        return
    end
    if get("MAIN_POWER") < 0.5 then
        return
    end
    if command >= 10950 and command <= 10969 then
        dispatch_action(nil, command + 650, 1)
        return
    end
    if command == 10930 then
        set("F22_NAV_SOURCE", (get("F22_NAV_SOURCE") + 1) % 4)
    elseif command == 10931 or command == 10932 then
        set("F22_NAV_OBS", 1)
        course_true = (course_true + (command == 10931 and 1 or -1)) % 360
        publish_course()
    elseif command == 10933 or command == 10934 then
        set("F22_TCN_CHANNEL", math.max(1, math.min(126, get("F22_TCN_CHANNEL") + (command == 10933 and 1 or -1))))
    elseif command == 10935 then
        set("F22_TCN_BAND", 1 - get("F22_TCN_BAND"))
    elseif command == 10936 then
        set("F22_TCN_MODE", (get("F22_TCN_MODE") + 1) % 5)
    elseif command == 10937 or command == 10938 then
        frequency_index = math.max(1, math.min(#frequencies, frequency_index + (command == 10937 and 1 or -1)))
        set("F22_ILS_FREQ_KHZ", frequencies[frequency_index])
    elseif command == 10939 then
        set("F22_NAV_REFERENCE", 1 - get("F22_NAV_REFERENCE"))
    elseif command == 10940 then
        set("F22_GPS_AID", 1 - get("F22_GPS_AID"))
    elseif command == 10941 then
        set("F22_NAV_OBS", 0)
    elseif command == 10942 then
        references:align(0)
    elseif command >= 10943 and command <= 10945 then
        local selected = command - 10943
        local next_source = get("F22_NAV_SOURCE") == selected and 3 or selected
        set("F22_NAV_SOURCE", next_source)
        if next_source == 0 then
            dispatch_action(devices.NAV_SYSTEM, 11819, 1)
        end
    elseif command == 10948 then
        set("F22_NAV_OBS", 1 - get("F22_NAV_OBS"))
    end
end
local Entry = dofile(LockOn_Options.script_path .. "Systems/Entry_Transaction.lua")
local transaction = Entry.channel("GUIDANCE", get, set)
dev:listen_command(transaction.command)
function SetCommand(command, value)
    status_dirty = true
    if command ~= transaction.command then
        apply_command(command, value)
        return
    end
    local requested, wanted = transaction:take(value)
    if not requested then
        return
    end
    if get("MAIN_POWER") < 0.5 then
        transaction:finish(value, false)
        return
    end
    if requested >= 11850 and requested <= 11853 then
        local accepted = apply_command(requested, wanted)
        transaction:finish(value, accepted, wanted)
        return
    end
    if requested >= 11010 and requested <= 11015 then
        dispatch_action(nil, Entry.command, value)
        return
    end
    if requested == 10949 and course_reference() == nil then
        transaction:finish(value, false)
        return
    end
    local key = ({ [10946] = "F22_TCN_CHANNEL", [10947] = "F22_ILS_FREQ_KHZ", [10949] = "F22_NAV_COURSE" })[requested]
    if not key then
        transaction:finish(value, false)
        return
    end
    apply_command(requested, wanted)
    transaction:finish(value, math.abs(get(key) - wanted) < 0.01, get(key))
end

function update()
    references:update()
    local powered = get("MAIN_POWER") > 0.5
    if not powered then
        set("F22_ENTRY_GUIDANCE_ACTIVE", 0)
    end
    publish_course()
    if not status_due() then
        return
    end
    local ready = get("F22_INS_READY") == 1
    local text = not ready and get("F22_GINS_NAV_STATUS")
        or (
            get("F22_INS_ESTIMATE_VALID") < 0.5 and "IRS POSITION INVALID"
            or get("F22_INS_COASTING") > 0.5 and string.format(
                "IRS COAST EST %.0f M",
                get("F22_INS_POSITION_UNCERTAINTY_M")
            )
            or "GINS / GPS SIM"
        )
    set("F22_INS_STATUS_TEXT", text)
    set("F22_AP_STATUS_TEXT", hud_status:update())
    local suffix = get("F22_NAV_REFERENCE") == 1 and "M" or get("F22_NAV_REFERENCE") == 0 and "T" or "?"
    local d = course_reference()
    set(
        "F22_AP_HDG_TEXT",
        d ~= nil and string.format("HDG %03d%s", (get("F22_AP_HEADING") - d) % 360, suffix) or "HDG ---" .. suffix
    )
    set("F22_AP_ALT_TEXT", string.format("ALT %.0f", get("F22_AP_ALT")))
    set("F22_AP_VS_TEXT", string.format("V/S %+.0f", get("F22_AP_VS")))
    set(
        "F22_AP_SPEED_TEXT",
        get("F22_AP_MACH_HOLD") > 0.5 and string.format("M %.2f", get("F22_AP_MACH"))
            or string.format("SPD %.0f", get("F22_AP_SPEED"))
    )
    set(
        "F22_TCN_TUNE_TEXT",
        string.format(
            "TCN %03d%s %s",
            get("F22_TCN_CHANNEL"),
            get("F22_TCN_BAND") > 0.5 and "Y" or "X",
            names[get("F22_TCN_MODE")] or "?"
        )
    )
    set("F22_ILS_TUNE_TEXT", string.format("ILS %.2f", get("F22_ILS_FREQ_KHZ") / 1000))
    set("F22_NAV_SOURCE_TEXT", ({ "WPT", "TCN", "ILS", "---" })[get("F22_NAV_SOURCE") + 1] or "---")
    set(
        "F22_NAV_CRS_TEXT",
        get("F22_NAV_COURSE_REF_VALID") > 0.5 and string.format("CRS %03d%s", get("F22_NAV_COURSE"), suffix)
            or "CRS ---" .. suffix
    )
end
need_to_be_closed = false
