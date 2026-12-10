-- GPL-3.0-or-later. Own display computer; no mission/world target enumeration.
-- Target state comes only from our radar observations. Missile state is limited
-- to actual IDs returned by this aircraft's native payload launch interface.
local mathlib = dofile(LockOn_Options.script_path .. "Systems/Weapon_Engagement.lua")
local amraam = dofile(LockOn_Options.script_path .. "Systems/AMRAAM_Display.lua")
local display = dofile(LockOn_Options.script_path .. "Systems/Radar_Display.lua")
local launch_zone = dofile(LockOn_Options.script_path .. "Systems/Radar_Launch_Zone.lua")
local physical_supply = dofile(LockOn_Options.script_path .. "Systems/Weapon_Physical_State.lua").new()
local sensors = get_base_data()
local dt = 0.05
make_default_activity(dt)
local handles = {}
local function h(n)
    if not handles[n] then
        handles[n] = get_param_handle(n)
    end
    return handles[n]
end

local function get(n)
    return h(n):get()
end

local function put(n, v)
    h(n):set(v)
end
local ir_feedback = dofile(LockOn_Options.script_path .. "Systems/IR_Feedback.lua").new(get)
local flyout = dofile(LockOn_Options.script_path .. "Systems/Missile_Flyout.lua").new(get, put)
local launch_events = dofile(LockOn_Options.script_path .. "Systems/Launch_Events.lua")
for _, name in ipairs(launch_zone.segments) do
    for _, field in ipairs({ "X1", "Y1", "X2", "Y2", "VALID" }) do
        h("F22_RDR_LAR_" .. name .. "_" .. field)
    end
end
-- Radar shoot list (native ID by rank), for the HUD AMRAAM rows.
local shoot_sources, shoot_ranks = {}, {}
for i = 1, 24 do shoot_sources[i] = string.format("F22_SHOOT_%02d_SOURCE", i) end
local function read_shoot_ranks()
    for id in pairs(shoot_ranks) do shoot_ranks[id] = nil end
    for i = 1, 24 do
        local id = get(shoot_sources[i])
        if mathlib.finite(id) and id > 0 and not shoot_ranks[id] then shoot_ranks[id] = i end
    end
    return shoot_ranks
end
local radar_observations = dofile(LockOn_Options.script_path .. "Systems/AESA_Control.lua").new(get, put)
local clock = 0
local next_log = 0
local last_sequence = 0
local missiles = {}
local function registry_state(frame, missile)
    local row = frame and frame.by_sequence[missile.sequence]
    return row and row.ID == missile.id and row or nil
end

local function alive_at(missile, row, now)
    local age = now - missile.born
    return age >= 0 and age <= missile.life
        and (row and row.ALIVE == 1 or not missile.seen and age < 3)
end

local function display_slot(frame, now)
    local expired, oldest
    for i = 1, 8 do
        local missile = missiles[i]
        if not missile then return i end
        if not oldest or missile.sequence < missiles[oldest].sequence then oldest = i end
        if not alive_at(missile, registry_state(frame, missile), now)
            and (not expired or missile.sequence < missiles[expired].sequence) then expired = i end
    end
    return expired or oldest
end
local files = {}
local file_count = 0
local function vector(p, a, b, c)
    return { get(p .. a), get(p .. b), get(p .. c) }
end

local function target(id, now)
    local t = files[id]
    if not t then
        return nil
    end
    local age = now - t.time
    if age < -0.1 or age > 20 then
        return nil
    end
    return {
        id = id,
        position = mathlib.advance(t.position, t.velocity, math.max(0, age)),
        velocity = t.velocity,
        age = math.max(0, age),
    }
end

local function remember(id, position, velocity, time)
    if type(id) ~= "number" or id < 1 or id >= 4294967296 or id % 1 ~= 0 or not mathlib.finite(time) then
        return false
    end
    for index = 1, 3 do
        if not mathlib.finite(position[index]) or not mathlib.finite(velocity[index]) then
            return false
        end
    end
    if not files[id] then
        if file_count >= 256 then
            return false
        end
        file_count = file_count + 1
    end
    files[id] = { position = position, velocity = velocity, time = time }
    return true
end

local function observe(now)
    local observations = radar_observations:read(now)
    if radar_observations.generation_changed then
        files = {}
        file_count = 0
    end
    for i = 1, #observations do
        local o = observations[i]
        local id, time = o.native_id, o.observed
        if o.velocity_valid and (not files[id] or time > files[id].time + 0.01) then
            remember(id, { o.north, o.altitude, o.east }, { o.vn, o.vu, o.ve }, time)
        end
    end
    for id, t in pairs(files) do
        if now - t.time > 30 then
            files[id] = nil
            file_count = file_count - 1
        end
    end
end

local function support_status(id, now, track)
    if get("RADAR_PWR") < 0.5 or get("F22_RADAR_BACKEND_READY") < 0.5 or not track or track.age > 6 then
        return 3, 0
    end
    local publication_age = now - get("F22_RADAR_TACTICAL_TIME")
    if
        get("F22_RADAR_SUPPORT_ENABLED") > 0.5
        and get("F22_TWS_GUIDANCE_BACKEND_READY") > 0.5
        and publication_age >= -0.05
        and publication_age <= 0.35
    then
        for index = 1, 24 do
            local prefix = string.format("F22_SUPPORT_%02d_", index)
            local age = get(prefix .. "AGE") + math.max(0, publication_age)
            if get(prefix .. "ID") == id and age >= 0 and age <= 6 then
                return 1, 2
            end
        end
    end
    return 2, 0 -- Recent geometry alone cannot establish an active support path.
end

function post_initialize()
    flyout:reset()
    clock, next_log, last_sequence, file_count = 0, 0, 0, 0
    missiles, files = {}, {}
    amraam.update_shots(put, missiles, clock)
    put("F22_RDR_LAR_VISIBLE", 0)
    for _, name in ipairs(launch_zone.segments) do
        put("F22_RDR_LAR_" .. name .. "_VALID", 0)
    end
    for i = 1, 8 do
        local p = string.format("F22_MSL_%02d_", i)
        for _, field in ipairs({
            "VALID",
            "SUPPORT_REQUIRED",
            "SUPPORT_STATE",
            "SUPPORT_COAST",
            "TRACK_LOST",
        }) do
            put(p .. field, 0)
        end
    end
    for _, n in ipairs({
        "F22_FC_SUPPORT_DEGRADED",
        "F22_FC_SUPPORT_LOST",
        "F22_FC_TARGET_VALID",
        "F22_FC_DLZ_VALID",
        "F22_FC_SHOOT",
        "F22_FC_TIMER_VALID",
    }) do
        put(n, 0)
    end
end

function update()
    physical_supply:update()
    local now = type(get_model_time) == "function" and get_model_time() or clock + dt
    if now < clock - 0.1 then
        missiles = {}
        files = {}
        last_sequence = 0
        file_count = 0
    end
    clock = now
    observe(now)
    local n, u, e = sensors.getSelfCoordinates()
    local own = { n, u, e }
    local ov = vector("EFM_HUD_", "VN", "VU", "VE")
    local pose = {
        north = n,
        altitude = u,
        east = e,
        pitch = sensors.getPitch(),
        roll = sensors.getRoll(),
        heading = (2 * math.pi - sensors.getHeading()) % (2 * math.pi),
    }
    local id = get("F22_RADAR_WEAPON_TARGET_ID")
    local t = target(id, now)
    local valid = t and t.age <= 6 and get("RADAR_PWR") > 0.5 and physical_supply.mission
    local mode = get("HUD_MODE")
    if mode == 2 and get("F22_MRM_VISUAL") == 1 then valid = false end
    local missile_mode = mode == 2 or mode == 3
    ir_feedback:update(mode == 3 and physical_supply.mission, now)
    -- One validity flag for the HUD, AMRAAM display and native DLZ/TOF inputs.
    put("F22_FC_TARGET_VALID", valid and 1 or 0)
    put("F22_FC_TARGET_INPUT_ID", valid and id or 0)
    put("F22_FC_OWN_ALTITUDE", u)
    put("F22_FC_OWN_PITCH", pose.pitch)
    put("F22_FC_OWN_ROLL", pose.roll)
    put("F22_FC_OWN_HEADING", pose.heading)
    local range = 0
    local az, el = 0, 0
    local closure = 0
    if valid then
        local d = mathlib.sub(t.position, own)
        range = mathlib.norm(d)
        closure = range > 1 and mathlib.dot(mathlib.sub(ov, t.velocity), d) / range or 0
        local temp = { north = t.position[1], altitude = t.position[2], east = t.position[3] }
        _, az, el = display.body_observation(temp, pose, 0)
        for i, axis in ipairs({ "N", "U", "E" }) do
            put("F22_FC_TARGET_D" .. axis, d[i])
            put("F22_FC_TARGET_V" .. axis, t.velocity[i])
        end
    end
    put("F22_FC_RANGE_NM", range / 1852)
    put("F22_FC_CLOSURE_KTS", closure * 1.943844492)
    local native_dlz = valid and missile_mode and get("F22_DLZ_NATIVE_VALID") > 0.5 and get("F22_DLZ_TARGET_ID") == id
    local fallback = valid and missile_mode and get("F22_MISSILE_DATA_VALID") > 0.5
    local minimum = native_dlz and get("F22_DLZ_RMIN") or get("F22_MISSILE_NATIVE_MIN")
    local maximum = native_dlz and get("F22_DLZ_RMAX") or get("F22_MISSILE_NATIVE_MAX")
    local turn = native_dlz and get("F22_DLZ_RTR") or nil
    local zone = (native_dlz or fallback) and mathlib.zone(range, minimum, maximum, turn)
    put("F22_FC_DLZ_VALID", zone and 1 or 0)
    put("F22_FC_DLZ_DYNAMIC", native_dlz and 1 or 0)
    put("F22_FC_MIN_NM", minimum / 1852)
    put("F22_FC_MAX_NM", maximum / 1852)
    put("F22_FC_TURN_NM", (turn or 0) / 1852)
    local scale = math.max(range * 1.2, maximum * 1.2, 1852)
    put("F22_FC_DLZ_SCALE_NM", scale / 1852)
    put("F22_FC_DLZ_MIN_Y", minimum / scale * 0.46)
    put("F22_FC_DLZ_MAX_Y", maximum / scale * 0.46)
    put("F22_FC_DLZ_TURN_Y", (turn or 0) / scale * 0.46)
    put("F22_FC_DLZ_RANGE_Y", range / scale * 0.46)
    local radar_mode = get("F22_RADAR_MODE_CODE")
    local lar_kind = get("F22N_RADAR_MODE") == 3 and "STT"
        -- Search modes with a multi-target primary: RS 2, MTT 3, AUTO 10, CUED 12, RAID 13.
        or (radar_mode == 2 or radar_mode == 3 or radar_mode == 10 or radar_mode == 12
            or radar_mode == 13) and "TWS"
        or nil
    -- The radar's LAR uses a real target-specific solution, rather than the
    -- HUD's nominal weapon-range fallback. Selection survives changing SOI.
    local lar = native_dlz
        and valid
        and lar_kind
        and launch_zone.project(
            mathlib.sub(t.position, own),
            pose.heading,
            minimum,
            maximum,
            turn,
            get("F22_RADAR_RANGE_NM") * 1852,
            display,
            lar_kind,
            get("F22_RADAR_PAN_X"), get("F22_RADAR_PAN_Y")
        )
    put("F22_RDR_LAR_VISIBLE", lar and 1 or 0)
    for _, name in ipairs(launch_zone.segments) do
        local p = "F22_RDR_LAR_" .. name .. "_"
        local line = lar and lar[name]
        put(p .. "VALID", line and 1 or 0)
        if line then
            put(p .. "X1", line[1])
            put(p .. "Y1", line[2])
            put(p .. "X2", line[3])
            put(p .. "Y2", line[4])
        end
    end
    local friendly = get("F22_RADAR_SELECTED_FRIENDLY") > 0.5
    local blocker = get("WoW") > 0.5 and 1
        or physical_supply.utility <= 0 and 3
        or get("F22_WEAPON_SELECTED_VALID") > 0.5 and get("F22_WEAPON_SUPPORTED") < 0.5 and 4
        or not physical_supply.mission and 5
        or 0
    -- Doors may open after the pilot requests release (anticipatory SHOOT).
    local ready = blocker == 0 and valid and get("MASTER_ARM") > 0.5 and get("F22_WEAPON_COUNT") > 0 and not friendly
    -- A real uncaged IR lock supplies its own per-seeker gimbal eligibility;
    -- the radar missile steering gate must not truncate AIM-9X to 30 degrees.
    local alignment = mode == 3 or math.abs(az) < math.rad(30) and math.abs(el) < math.rad(30)
    local shoot = ready and zone and zone.inside and alignment
    if mode == 3 then
        -- AIM-9X Block II in a closed side bay acquires after the launch command
        -- (Weapon_System bay sequencer), so it needs no prior seeker lock.
        shoot = shoot and (ir_feedback.locked and get("F22_IR_CAGED") < 0.5 or get("F22_IR_LOAL_READY") > 0.5)
    end
    put("F22_FC_SHOOT", missile_mode and shoot and 1 or 0)
    put("F22_FC_TURN_WINDOW", shoot and zone.turn and 1 or 0)
    put("F22_FC_TOO_CLOSE", zone and zone.too_close and 1 or 0)
    put("F22_FC_WAIT_VALID", zone and range > maximum and closure > 5 and 1 or 0)
    put("F22_FC_WAIT_SECONDS", closure > 5 and math.max(0, (range - maximum) / closure) or 0)
    amraam.update(get, put, now, valid and t or nil, pose, display)
    -- Read only real launch records. Pickle holds, empty stations and denied
    -- releases cannot create a flyout or retarget an existing missile slot.
    local frame = launch_events.read(get, now)
    if frame and frame.newest < last_sequence then
        missiles = {}
        last_sequence = 0
    end
    for _, event in ipairs(frame and frame.events or {}) do
        if event.SEQUENCE > last_sequence and (event.MODE == 2 or event.MODE == 3) then
            local slot = display_slot(frame, now)
            local life = event.LIFETIME
            if life < 1 or life > 1000 then
                life = 1000
            end
            missiles[slot] = {
                id = event.ID,
                target = event.TARGET,
                mode = event.MODE,
                visual = event.VISUAL == 1,
                sequence = event.SEQUENCE,
                born = event.TIME,
                life = life,
                seen = false,
                estimate_time = event.ESTIMATE_TIME,
                launch_tof = event.TOF_VALID == 1 and event.TOF or nil,
                estimate_source = event.TOF_SOURCE == 2 and 3 or 1,
                launch_act = event.ACT_VALID == 1 and event.ACT or nil,
            }
        end
    end
    if frame then last_sequence = frame.newest end
    local timer = nil
    local count = 0
    local degraded_count, lost_count, required_count = 0, 0, 0
    for i = 1, 8 do
        local p = string.format("F22_MSL_%02d_", i)
        local m = missiles[i]
        local alive = false
        local supported = false
        local row = m and registry_state(frame, m)
        if m then
            local real = row and row.ALIVE == 1
            m.seen = m.seen or real
            alive = frame ~= nil and alive_at(m, row, now)
            m.alive = alive
            m.flyout_source_valid = alive
            local qualified_state = real and row.STATE_SOURCE == 1
            m.active = qualified_state and row.ACTIVE_VALID == 1 and row.ACTIVE == 1
            -- Emitting alone does not prove the seeker acquired a target.
            m.acquired_ever = m.acquired_ever or real and row.SEEKER_ACQUIRED_EVER == 1
            m.guiding = m.active and row.CURRENT_LOCK_VALID == 1 and row.SEEKER_VALID == 1 and row.SEEKER_TRACK == 1
            m.tta = not m.active and mathlib.countdown(m.launch_act, m.estimate_time, now) or nil
            m.ttg = mathlib.countdown(m.launch_tof, m.estimate_time, now)
            m.tta_source = m.tta and 1 or 0
            m.ttg_source = m.ttg and m.estimate_source or 0
            supported = alive and m.mode == 2 and not m.visual and m.target > 0 and not m.guiding
            if alive then
                count = count + 1
                if
                    not timer
                    or m.target == id and timer.target ~= id
                    or m.sequence > timer.sequence and (m.target == id) == (timer.target == id)
                then
                    timer = m
                end
            end
        end
        local support_state, support_source = 0, 0
        if supported then
            required_count = required_count + 1
            local tm = target(m.target, now)
            support_state, support_source = support_status(m.target, now, tm)
            if support_state == 3 then
                lost_count = lost_count + 1
            elseif support_state == 2 then
                degraded_count = degraded_count + 1
            end
        end
        put(p .. "SUPPORT_STATE", support_state)
        put(p .. "SUPPORT_SOURCE", support_source)
        put(p .. "SUPPORT_COAST", support_state == 2 and 1 or 0)
        put(p .. "VALID", alive and 1 or 0)
        put(p .. "TARGET", m and m.target or 0)
        put(p .. "ID", m and m.id or 0)
        put(p .. "SEQUENCE", m and m.sequence or 0)
        put(p .. "SUPPORT_REQUIRED", supported and 1 or 0)
        put(p .. "VISUAL", m and m.visual and 1 or 0)
        put(p .. "ACTIVE", m and m.active and 1 or 0)
        put(p .. "SELF_GUIDING", m and m.guiding and 1 or 0)
        put(p .. "TTA_VALID", m and m.tta and 1 or 0)
        put(p .. "TTA", m and m.tta or 0)
        put(p .. "SEEKER_ACQUIRED_EVER", m and m.acquired_ever and 1 or 0)
        put(p .. "CURRENT_LOCK_VALID", row and row.CURRENT_LOCK_VALID == 1 and 1 or 0)
        put(p .. "STATE_SOURCE", row and row.STATE_SOURCE or 0)
        put(p .. "TTG_VALID", m and m.ttg and 1 or 0)
        put(p .. "TTG", m and m.ttg or 0)
        put(p .. "TTA_SOURCE", m and m.tta_source or 0)
        put(p .. "TTG_SOURCE", m and m.ttg_source or 0)
        put(p .. "TRACK_LOST", support_state == 3 and 1 or 0)
    end
    flyout:update(missiles, target, pose, now, physical_supply.mission, frame and frame.frame)
    amraam.update_shots(put, missiles, now, read_shoot_ranks())
    put("F22_FC_SUPPORT_DEGRADED", (degraded_count > 0 or lost_count > 0) and 1 or 0)
    put("F22_FC_SUPPORT_LOST", lost_count > 0 and 1 or 0)
    put("F22_FC_SUPPORT_COAST_COUNT", degraded_count)
    put("F22_FC_SUPPORT_LOST_COUNT", lost_count)
    put("F22_FC_MISSILES", count)
    put("F22_FC_TIMER_VALID", timer and 1 or 0)
    put("F22_FC_TIMER_ACTIVE", timer and timer.guiding and 1 or 0)
    put("F22_FC_TIMER_TERMINAL", timer and (timer.active or not timer.tta or timer.tta <= 0) and 1 or 0)
    put("F22_FC_TIMER_EMITTING", timer and timer.active and 1 or 0)
    put("F22_FC_TIMER_SEQUENCE", timer and timer.sequence or 0)
    put("F22_FC_TIMER_MODE", timer and timer.mode or 0)
    put("F22_FC_TTA_VALID", timer and timer.tta and 1 or 0)
    put("F22_FC_TTA", timer and timer.tta or 0)
    put("F22_FC_TTG_VALID", timer and timer.ttg and 1 or 0)
    put("F22_FC_TTG", timer and timer.ttg or 0)
    -- Periodic diagnostics only behind the shared weapon debug flag.
    if get("F22_WEAPON_DEBUG_LOG") > 0.5 and now >= next_log and log and log.write then
        next_log = now + 1
        log.write(
            "F22_ENGAGEMENT",
            log.INFO,
            string.format(
                "target=%d valid=%s range=%.1f closure=%.1f dynamic=%s min=%.0f max=%.0f turn=%.0f shoot=%s missiles=%d active=%s tta=%s ttg=%s support_coast=%d support_lost=%d weapon=%q type=%.0f station=%.0f count=%.0f tof_valid=%.0f tof_source=%.0f tof=%.2f az=%.4f el=%.4f",
                id,
                tostring(valid),
                range,
                closure,
                tostring(native_dlz),
                minimum,
                maximum,
                turn or 0,
                tostring(shoot),
                count,
                tostring(timer and timer.active),
                tostring(timer and timer.tta),
                tostring(timer and timer.ttg),
                degraded_count,
                lost_count,
                tostring(get("F22_WEAPON_NAME")),
                get("F22_WEAPON_TYPE4"),
                get("F22_WEAPON_STATION"),
                get("F22_WEAPON_COUNT"),
                get("F22_TOF_NATIVE_VALID"),
                get("F22_TOF_SOURCE"),
                get("F22_TOF_SECONDS"),
                az,
                el
            )
        )
    end
end
need_to_be_closed = false
