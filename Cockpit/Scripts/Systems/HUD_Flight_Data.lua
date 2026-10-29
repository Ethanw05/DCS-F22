-- GPL-3.0-or-later. Authoritative producer for the independent flight HUD.
local data = get_base_data()
local mathhud = dofile(LockOn_Options.script_path .. "Systems/HUD_FlightMath.lua")
local layout = dofile(LockOn_Options.script_path .. "HUD/layout.lua")
local projection = dofile(LockOn_Options.script_path .. "Systems/HUD_Projection.lua")
local dev = GetSelf()
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
dofile(LockOn_Options.script_path .. "devices.lua")
local dt = 0.02
make_default_activity(dt)
local handles = {}
local function h(name)
    if not handles[name] then
        handles[name] = get_param_handle(name)
    end
    return handles[name]
end

local function put(n, v)
    h(n):set(v)
end

local function read(n)
    return h(n):get()
end
local envelope = dofile(LockOn_Options.script_path .. "Systems/Physical_Snapshot.lua")
local physical = envelope.new(read, {
    "MAIN_POWER",
    "EFM_HUD_VALID",
    "EFM_HUD_KINEMATICS_VALID",
    "EFM_HUD_VN",
    "EFM_HUD_VE",
    "EFM_HUD_VU",
    "EFM_HUD_WN",
    "EFM_HUD_WE",
    "EFM_GROUND_VALID",
    "EFM_WEIGHT_ON_WHEELS",
    "EFM_GEAR_DOWN_LOCKED",
    "EFM_GEAR_UP_LOCKED",
    "EFM_GEAR_UNSAFE",
    "EFM_NWS_SELECTED",
    "EFM_AIRDATA_VALID",
    "EFM_AIRDATA_STAMP",
    "EFM_AIRDATA_CAS_MPS",
    "EFM_AIRDATA_TAS_MPS",
    "EFM_AIRDATA_HEALTH",
    "EFM_PHYSICAL_WORLD_STAMP",
    "EFM_PHYSICAL_WORLD_CLOCK_KIND",
})
local reference = dofile(LockOn_Options.script_path .. "Systems/Gins_References.lua").reader(read, "HUD")
local Altitude = dofile(LockOn_Options.script_path .. "Systems/Altitude_Snapshot.lua")
local altitude_frame = Altitude.new(read)
local Magnetic = dofile(LockOn_Options.script_path .. "Systems/Magnetic_Reference.lua")
local currentness = dofile(LockOn_Options.script_path .. "Systems/Cockpit_Currentness.lua").new()
local function observed(fn)
    local ok, value = pcall(fn)
    if ok and mathhud.finite(value) then
        return value
    end
end

local function cockpit_current(now)
    return currentness:update(physical, now)
end

local function heading_display(heading, valid, now)
    local value
    if valid then
        value = Magnetic.heading(read, heading, read("F22_NAV_REFERENCE"), physical.generation, now)
    end
    put("HUD_HEADING_DISPLAY_VALID", value ~= nil and 1 or 0)
    if value == nil then
        return
    end
    put("HUD_HEADING_DISPLAY", math.floor(value) % 360)
    local base = math.floor(value / 10) * 10
    put("HUD_HEADING_OFFSET", value - base)
    put("HUD_TICK_M20", (base - 20) % 360)
    put("HUD_TICK_M10", (base - 10) % 360)
    put("HUD_TICK_C00", base % 360)
    put("HUD_TICK_P10", (base + 10) % 360)
    put("HUD_TICK_P20", (base + 20) % 360)
end

local function reference_pose()
    reference:update()
    if not reference.valid then
        return 0, 0, 0, false, false
    end
    local v = reference.values
    return v.PITCH, v.ROLL, v.HEADING, v.ATTITUDE_VALID == 1, v.HEADING_VALID == 1
end
local pose_diagnostic = { samples = 0, valid = 0, minimum = math.huge, maximum = -math.huge }
local function record_fpm(pitch, roll, heading, n, e, u, az, el)
    local state, now = pose_diagnostic, physical.clock
    if not mathhud.finite(now) then
        return
    end
    local stamp = reference.stamp
    state.samples = state.samples + 1
    if stamp then
        local age = now - stamp
        state.valid = state.valid + 1
        state.minimum, state.maximum = math.min(state.minimum, age), math.max(state.maximum, age)
    end
    if state.clock and now >= state.clock and now - state.clock < 1 then
        return
    end
    state.clock = now
    if log and log.write then
        log.write(
            "F22_FPM_STATE",
            log.INFO,
            string.format(
                "t=%.3f ref=%.3f age_min_s=%.4f age_max_s=%.4f samples=%d pose_samples=%d"
                    .. " pitch=%.6f roll=%.6f heading=%.6f vn=%.3f ve=%.3f vu=%.3f"
                    .. " az=%.6f el=%.6f computed=%.0f visible=%.0f",
                now,
                stamp or -1,
                state.valid > 0 and state.minimum or -1,
                state.valid > 0 and state.maximum or -1,
                state.samples,
                state.valid,
                pitch,
                roll,
                heading,
                n,
                e,
                u,
                az or 0,
                el or 0,
                read("HUD_FPM_COMPUTED_VALID"),
                read("HUD_FPM_VALID")
            )
        )
    end
    state.samples, state.valid, state.minimum, state.maximum = 0, 0, math.huge, -math.huge
end

local function flight(key)
    return physical.valid and physical.values[key] or nil
end

local function sensed_speed()
    local health = flight("EFM_AIRDATA_HEALTH")
    put("HUD_AIRDATA_DEGRADED", health and health ~= 0 and 1 or 0)
    if
        flight("EFM_AIRDATA_VALID") ~= 1
        or not envelope.fresh(flight("EFM_AIRDATA_STAMP"), physical.clock)
        or (health ~= 0 and health ~= 2 and health ~= 3)
    then
        return
    end
    if
        not mathhud.finite(currentness.world_age)
        or currentness.world_age + physical.clock - flight("EFM_AIRDATA_STAMP") > 0.25
    then
        return
    end
    local cas, tas = flight("EFM_AIRDATA_CAS_MPS"), flight("EFM_AIRDATA_TAS_MPS")
    if not mathhud.finite(cas) or cas < 0 or not mathhud.finite(tas) or tas < 0 then
        return
    end
    return cas, tas
end
-- Native indicators bind during construction, before post_initialize/update.
-- Publish only render-plane defaults and invalid gates; angular data retain
-- their existing owner/update contract.
for _, name in ipairs({
    "HUD_FPM_X_SLOPE",
    "HUD_FPM_Y_SLOPE",
    "HUD_FPM_VALID",
    "HUD_AIRDATA_VALID",
    "HUD_WIND_VALID",
    "HUD_GS_VALID",
    "HUD_ALT_VALID",
    "HUD_LANDING_CONFIG",
    "HUD_EBRACKET_OFFSET",
    "HUD_EBRACKET_VALID",
    "HUD_NWS_ACTIVE",
    "HUD_HEADING_DISPLAY_VALID",
    "HUD_SLIP_VALID",
    "HUD_VS_VALID",
    "HUD_G_MAX_VALID",
}) do
    put(name, 0)
end
local peak_g = nil
local peak_generation = nil
local previous_cas = nil
local acceleration = 0
local diagnostic_frames = 0
local next_landing_log = 0
local caged = false
local high_fast = false
local approach_pressure = false
dev:listen_command(11840)
function SetCommand(command, value)
    if command ~= 11840 or decode(value, devices.HUD_FLIGHT_DATA) <= 0 then
        return
    end
    physical:update()
    if physical.valid and physical.values.MAIN_POWER == 1 then
        caged = not caged
        put("HUD_FPM_CAGED", caged and 1 or 0)
    end
end

function post_initialize()
    currentness:reset()
    caged = false
    put("HUD_FPM_CAGED", 0)
    high_fast = false
    approach_pressure = false
    peak_g = nil
    peak_generation = nil
    previous_cas = nil
    acceleration = 0
    put("HUD_FPM_VALID", 0)
    put("HUD_AIRDATA_VALID", 0)
    put("HUD_WIND_VALID", 0)
    put("HUD_GS_VALID", 0)
    put("HUD_ALT_VALID", 0)
    put("HUD_NWS_ACTIVE", 0)
    put("HUD_HEADING_DISPLAY_VALID", 0)
    put("HUD_SLIP_VALID", 0)
    put("HUD_VS_VALID", 0)
    put("HUD_G_MAX_VALID", 0)
end

local function fpm(az, el)
    if not az or not el then
        return
    end
    put("HUD_FPM_COMPUTED_VALID", 1)
    put("HUD_FPM_TRUE_AZ", az)
    put("HUD_FPM_TRUE_EL", el)
    local lateral = math.abs(az) < 0.20
    local vertical = el > -0.25 and el < 0.11
    put("HUD_FPM_OFFGLASS", lateral and vertical and 0 or 1)
    if caged and lateral and vertical then
        local x, y = projection.planar(az, el)
        put("HUD_FPM_GHOST_X", x)
        put("HUD_FPM_GHOST_Y", y)
        put("HUD_FPM_GHOST_VALID", 1)
    end
    if caged then
        az = 0
    end
    if vertical and (caged or lateral) then
        put("HUD_FPM_X_RAD", az)
        put("HUD_FPM_Y_RAD", el)
        local x, y = projection.planar(az, el)
        put("HUD_FPM_X_SLOPE", x)
        put("HUD_FPM_Y_SLOPE", y)
        put("HUD_FPM_VALID", 1)
    end
end

local function altitude()
    put("HUD_ALT_VALID", 0)
    local value, source, valid = altitude_frame:selected()
    put("HUD_ALT_SOURCE_TEXT", source)
    if valid then
        put("HUD_ALT_FT", value)
        put("HUD_ALT_POINTER", -(value % 1000) * 2 * math.pi / 1000)
        put("HUD_ALT_VALID", 1)
    end
end

local function pressure_confirmation()
    local now = type(get_model_time) == "function" and get_model_time() or 0
    local until_time = read("F22_ALT_CONFIRM_UNTIL")
    local timed = mathhud.finite(until_time) and until_time > now and until_time - now <= 5
    put("HUD_QNH_VISIBLE", (timed or approach_pressure) and 1 or 0)
end

local function approach_pressure_context(cas)
    if not altitude_frame.sources.BARO.valid then
        approach_pressure = false
        return
    end
    local baro = altitude_frame.sources.BARO.value
    if not mathhud.finite(baro) then
        approach_pressure = false
        return
    end
    if baro >= 10000 and cas >= 300 then
        high_fast = true
        approach_pressure = false
    elseif high_fast and baro < 10000 and cas < 300 then
        approach_pressure = true
    end
end

function update()
    physical:update()
    altitude_frame:update(physical.generation, physical.valid, Altitude.clock())
    put("HUD_AIRDATA_DEGRADED", 0)
    put("HUD_WIND_ARROW_VALID", 0)
    put("HUD_FPM_COMPUTED_VALID", 0)
    put("HUD_FPM_OFFGLASS", 0)
    put("HUD_FPM_GHOST_VALID", 0)
    altitude()
    if not altitude_frame.sources.BARO.valid or flight("EFM_HUD_VALID") ~= 1 then
        approach_pressure = false
    end
    pressure_confirmation()
    local pitch, roll, heading, attitude_valid, heading_valid = reference_pose()
    local source_current = cockpit_current(Altitude.clock())
    if peak_generation ~= physical.generation then
        peak_g = nil
        peak_generation = physical.generation
        put("HUD_G_MAX_VALID", 0)
    end
    attitude_valid = source_current and attitude_valid
    heading_valid = source_current and heading_valid
    heading_display(heading, heading_valid, Altitude.clock())
    put("HUD_REFERENCE_ATTITUDE_VALID", attitude_valid and 1 or 0)
    put("HUD_REFERENCE_HEADING_VALID", heading_valid and 1 or 0)
    -- Selected references preserve the host's roll convention and gain +1.
    -- Negating roll here would mirror the ladder relative to the ADIs.
    put("HUD_PITCH", pitch)
    put("HUD_ROLL", roll)
    -- Keep attitude strokes out of the fixed heading/data/roll-scale zones.
    local function inside(center, halfwidth)
        local spread = halfwidth * math.abs(math.sin(roll))
        return center - spread > layout.ladder_y_min and center + spread < layout.ladder_y_max
    end
    put(
        "HUD_HORIZON_VISIBLE",
        attitude_valid
                and inside(
                    layout.boresight_y * layout.angular_scale - pitch * math.cos(roll),
                    0.27 * layout.angular_scale
                )
                and 1
            or 0
    )
    for step = -18, 18 do
        if step ~= 0 then
            local center = layout.boresight_y * layout.angular_scale + (math.rad(step * 5) - pitch) * math.cos(roll)
            put("HUD_LADDER_" .. step, attitude_valid and inside(center, 0.27 * layout.angular_scale) and 1 or 0)
        end
    end
    put("HUD_BANK_RAD", roll)
    local beta = source_current and observed(data.getAngleOfSlide) or nil
    put("HUD_SLIP_VALID", beta ~= nil and 1 or 0)
    if beta then
        put("HUD_BANK_SLIP", mathhud.clamp(beta / math.rad(10), -1, 1) * 0.045)
    end
    local g = source_current and observed(data.getVerticalAcceleration) or nil
    if g then
        peak_g = peak_g and math.max(peak_g, g) or g
        put("HUD_G_MAX_VALID", 1)
    end
    put("HUD_G_MAX", peak_g or 0)
    local aoa = source_current and observed(data.getAngleOfAttack) or nil
    if aoa then
        aoa = math.deg(aoa)
    end
    put("HUD_AOA_DEG", mathhud.finite(aoa) and aoa or 0)
    local aoa_valid = mathhud.finite(aoa)
    -- Conservative shared-ADC policy; independent production AoA health is unknown.
    aoa_valid = aoa_valid
        and flight("EFM_AIRDATA_VALID") == 1
        and flight("EFM_AIRDATA_HEALTH") == 0
        and envelope.fresh(flight("EFM_AIRDATA_STAMP"), physical.clock)
    put("HUD_AOA_VALID", aoa_valid and 1 or 0)
    local down, up, unsafe = flight("EFM_GEAR_DOWN_LOCKED"), flight("EFM_GEAR_UP_LOCKED"), flight("EFM_GEAR_UNSAFE")
    local contact = flight("EFM_WEIGHT_ON_WHEELS")
    local own_contact = flight("EFM_GROUND_VALID") == 1 and envelope.boolean(contact)
    local gear_down = down == 1 and up == 0 and unsafe == 0 and own_contact
    put("HUD_LANDING_CONFIG", gear_down and 1 or 0)
    -- Pilot-requested selection cue, not a claim of measured actuator authority.
    put(
        "HUD_NWS_ACTIVE",
        gear_down and contact == 1 and flight("EFM_NWS_SELECTED") == 1 and flight("MAIN_POWER") == 1 and 1 or 0
    )
    -- Native Hornet direction/scale, retaining the historical F-22 normal target.
    -- Above-target AoA places the center prong below the velocity vector.
    local bracket_offset = aoa_valid and mathhud.approach_offset(aoa, 12) or nil
    local bracket_valid = gear_down and contact == 0 and bracket_offset ~= nil
    put("HUD_EBRACKET_VALID", bracket_valid and 1 or 0)
    put("HUD_EBRACKET_OFFSET", bracket_valid and bracket_offset or 0)
    put("HUD_APPROACH_LOW", (bracket_valid and aoa < 11.5) and 1 or 0)
    put("HUD_APPROACH_HIGH", (bracket_valid and aoa > 12.5) and 1 or 0)
    local now = type(get_model_time) == "function" and get_model_time() or diagnostic_frames * dt
    if gear_down and now >= next_landing_log and log and log.write then
        next_landing_log = now + 1
        log.write(
            "F22_LANDING",
            log.INFO,
            string.format(
                "t=%.3f gear_down=1 contact=%.0f contact_native=%s aoa=%.3f bracket=%s offset=%.5f fpm=%.0f loc=%.0f gs=%.0f",
                now,
                contact,
                tostring(own_contact),
                aoa or -100,
                tostring(bracket_valid),
                read("HUD_EBRACKET_OFFSET"),
                read("HUD_FPM_VALID"),
                read("HUD_ILS_LOC_VALID"),
                read("HUD_ILS_GS_VALID")
            )
        )
    end
    local vertical = flight("EFM_HUD_VU")
    local vertical_valid = source_current and flight("EFM_HUD_KINEMATICS_VALID") == 1 and mathhud.finite(vertical)
    put("HUD_VS_VALID", vertical_valid and 1 or 0)
    if vertical_valid then
        local vs = vertical * 196.850394
        put("HUD_VS_ARC_COUNT", math.floor(mathhud.clamp(math.abs(vs) / 38000, 0, 1) * 32 + 0.5))
        put("HUD_VS_SIGN", vs >= 0 and 1 or -1)
    end
    put("HUD_FPM_VALID", 0)
    put("HUD_GS_VALID", 0)
    put("HUD_WIND_VALID", 0)
    put("HUD_AIRDATA_VALID", 0)
    if not source_current or flight("EFM_HUD_KINEMATICS_VALID") ~= 1 then
        previous_cas = nil
        return
    end
    local n, e, u = flight("EFM_HUD_VN"), flight("EFM_HUD_VE"), flight("EFM_HUD_VU")
    if not (mathhud.finite(n) and mathhud.finite(e) and mathhud.finite(u)) then
        previous_cas = nil
        return
    end
    local gs = math.sqrt(n * n + e * e)
    put("HUD_GS_MPS", gs)
    put("HUD_GS_KTS", gs * 1.943844492)
    put("HUD_GS_VALID", 1)
    local az, el = mathhud.project(n, e, u, heading, pitch, roll)
    diagnostic_frames = diagnostic_frames + 1
    if diagnostic_frames == 50 and log and log.write then
        log.write(
            "F22_HUD_DATA",
            log.INFO,
            string.format(
                "pitch_deg=%.3f roll_deg=%.3f heading_deg=%.3f aoa_deg=%.3f vn=%.3f ve=%.3f vu=%.3f fpm_az=%.6f fpm_el=%.6f",
                pitch * 180 / math.pi,
                roll * 180 / math.pi,
                heading * 180 / math.pi,
                aoa or -100,
                n,
                e,
                u,
                az or 0,
                el or 0
            )
        )
    end
    if attitude_valid and heading_valid then
        fpm(az, el)
    end
    record_fpm(pitch, roll, heading, n, e, u, az, el)
    local cas, tas = sensed_speed()
    if cas then
        cas = cas * 1.943844492
        put("HUD_CAS", cas)
        put("HUD_TAS", tas * 1.943844492)
        -- Negative mathematical rotation gives a clockwise dial needle.
        put("HUD_IAS_POINTER", -(cas % 100) * 2 * math.pi / 100)

        put("HUD_AIRDATA_VALID", 1)
        approach_pressure_context(cas)
        pressure_confirmation()
        if previous_cas then
            local raw = (cas - previous_cas) / dt
            if math.abs(raw) < 50 then
                acceleration = acceleration + (raw - acceleration) * (1 - math.exp(-dt / 0.5))
            else
                acceleration = 0
            end
        end
        previous_cas = cas
        put("HUD_ACCEL_UP", acceleration > 0.5 and 1 or 0)
        put("HUD_ACCEL_DOWN", acceleration < -0.5 and 1 or 0)
    else
        previous_cas = nil
        put("HUD_ACCEL_UP", 0)
        put("HUD_ACCEL_DOWN", 0)
        approach_pressure = false
        pressure_confirmation()
    end
    if flight("EFM_HUD_VALID") ~= 1 then
        return
    end
    local wn, we = flight("EFM_HUD_WN"), flight("EFM_HUD_WE")
    if not (mathhud.finite(wn) and mathhud.finite(we)) then
        return
    end
    local windspeed = math.sqrt(wn * wn + we * we) * 1.943844492
    local bearing = mathhud.atan2(-we, -wn)
    put("HUD_WIND_KTS", windspeed)
    put("HUD_WIND_DEG", (bearing * 180 / math.pi + 360) % 360)
    -- Numeric bearing is wind-from; arrow points with the wind's flow.
    put("HUD_WIND_ROT", heading - bearing + math.pi)
    put("HUD_WIND_VALID", windspeed >= 1 and 1 or 0)
    put("HUD_WIND_ARROW_VALID", heading_valid and windspeed >= 1 and 1 or 0)
end
need_to_be_closed = false
