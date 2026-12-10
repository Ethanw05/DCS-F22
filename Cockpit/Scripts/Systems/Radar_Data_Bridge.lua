-- GPL-3.0-or-later. Radar target and designation cues for the HUD.
-- Search designations remain display cues; only fresh confirmed STT supplies
-- weapon/gun target validity. Native polar caches are never a fallback.
local dt = 0.05
make_default_activity(dt)
local project = dofile(LockOn_Options.script_path .. "Systems/HUD_TargetMath.lua").new(
    dofile(LockOn_Options.script_path .. "HUD/glass.lua")
)
local stt = dofile(LockOn_Options.script_path .. "Systems/Radar_STT.lua")
local handles = {}
local function parameter_handle(name)
    if not handles[name] then
        handles[name] = get_param_handle(name)
    end
    return handles[name]
end

local function get(name)
    return parameter_handle(name):get()
end

local function put(name, value)
    parameter_handle(name):set(value)
end
local clock = 0
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)

local function clear()
    for _, name in ipairs({
        "HUD_AA_TARGET_VALID",
        "HUD_AA_CUE_VALID",
        "HUD_GUN_TARGET_VALID",
        "HUD_RADAR_TRACK_SOURCE",
        "HUD_AA_TGT_RANGE_NM",
        "HUD_AA_CLOSURE_VALID",
        "HUD_AA_TGT_CLOSURE_KTS",
        "HUD_TD_VALID",
        "HUD_TD_BOX_VALID",
        "HUD_TD_ARROW_VALID",
        "HUD_TD_LOCKED",
        "HUD_TD_COAST",
        "HUD_TD_FRIENDLY",
        "HUD_DT2_VALID",
    }) do
        put(name, 0)
    end
    put("HUD_AA_TGT_IFF", -1)
end

function post_initialize()
    clear()
end

function update()
    clock = type(get_model_time) == "function" and get_model_time() or clock + dt
    clear()
    local mode = get("HUD_MODE")
    if
        not finite(clock)
        or get("RADAR_PWR") < 0.5
        or get("MAIN_POWER") < 0.5
        or get("F22_RADAR_BACKEND_READY") < 0.5
        or mode < 1
        or mode > 6
    then
        return
    end
    -- The secondary cue is independent of the primary's validity.
    if get("F22_RADAR_SECONDARY_VALID") > 0.5 then
        local secondary_azimuth, secondary_elevation = get("F22_RADAR_SECONDARY_AZ"), get("F22_RADAR_SECONDARY_EL")
        if finite(secondary_azimuth) and finite(secondary_elevation) then
            local secondary_projection = project(secondary_azimuth, secondary_elevation)
            put("HUD_DT2_VALID", (secondary_projection.visible or clock % 1 < 0.5) and 1 or 0)
            put("HUD_DT2_OFFSCREEN", secondary_projection.visible and 0 or 1)
            put("HUD_DT2_X", secondary_projection.visible and secondary_projection.x or secondary_projection.arrow_x)
            put("HUD_DT2_Y", secondary_projection.visible and secondary_projection.y or secondary_projection.arrow_y)
        end
    end
    local locked = get("F22N_RADAR_MODE") == 3
    local track = stt.read(get, clock)
    local range_m, azimuth, elevation, age
    if locked then
        if not track then
            return
        end
        range_m, azimuth, elevation, age = track.range, track.az, track.el, track.age
    else
        if get("F22_RADAR_DESIGNATION_VALID") < 0.5 then
            return
        end
        range_m, azimuth, elevation, age =
            get("F22_RADAR_DESIGNATION_RANGE"),
            get("F22_RADAR_DESIGNATION_AZ"),
            get("F22_RADAR_DESIGNATION_EL"),
            get("F22_RADAR_DESIGNATION_AGE")
    end
    if
        not finite(range_m)
        or range_m < 40
        or range_m > stt.maximum_range_m
        or not finite(azimuth)
        or not finite(elevation)
        or math.abs(azimuth) > math.pi
        or math.abs(elevation) > math.pi / 2
        or not finite(age)
        or age < 0
        or age > 10
    then
        return
    end
    local projection = project(azimuth, elevation)
    local friendly = locked and track.iff == 1 or not locked and get("F22_RADAR_SELECTED_FRIENDLY") > 0.5
    for name, value in pairs({
        HUD_TD_VALID = 1,
        HUD_TD_FRIENDLY = friendly and 1 or 0,
        HUD_TD_LOCKED = locked and 1 or 0,
        HUD_TD_COAST = age > 1 and 1 or 0,
        HUD_TD_BOX_VALID = projection.visible and 1 or 0,
        HUD_TD_ARROW_VALID = projection.visible and 0 or 1,
        HUD_TD_X = projection.x,
        HUD_TD_Y = projection.y,
        HUD_TD_ARROW_X = projection.arrow_x,
        HUD_TD_ARROW_Y = projection.arrow_y,
        HUD_TD_ARROW_ROT = projection.rotation,
        HUD_TD_ANGLE_DEG = projection.angle,
        HUD_TD_RANGE_NM = range_m / 1852,
    }) do
        put(name, value)
    end
    if not track or mode < 2 then
        return
    end
    put("HUD_RADAR_TRACK_SOURCE", 1)
    put("HUD_AA_TARGET_VALID", 1)
    put("HUD_GUN_TARGET_VALID", 1)
    put("HUD_AA_TGT_AZ_RAD", track.az)
    put("HUD_AA_TGT_EL_RAD", math.atan2(math.sin(track.el), math.cos(track.el) * math.cos(track.az)))
    put("HUD_AA_TGT_RANGE_NM", track.range / 1852)
    put("HUD_AA_TGT_IFF", track.iff)
    put("HUD_AA_CUE_VALID", projection.visible and 1 or 0)
    if track.closure_valid and finite(track.closure) then
        put("HUD_AA_CLOSURE_VALID", 1)
        put("HUD_AA_TGT_CLOSURE_KTS", track.closure)
    end
end
need_to_be_closed = false
