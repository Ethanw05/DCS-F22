-- Passive DCS GUI hook. Remove this file from Scripts/Hooks to disable recording.
-- A session file follows the F-22A across slots, pauses and export interruptions.
local callbacks = {}
local sample_interval = 0.10
local columns = {}
local function group(names)
    for name in names:gmatch("%S+") do columns[#columns + 1] = name end
end

-- Physical validity and clocks apply to the measurements in the same row.
group([[EFM_PHYSICAL_VALID EFM_PHYSICAL_GENERATION EFM_PHYSICAL_STAMP EFM_FORCE_VALID
EFM_TRIM_VALID EFM_TRIM_TAS_MPS EFM_TRIM_IAS_KTS EFM_TRIM_MACH EFM_TRIM_ALT_M
EFM_TRIM_AOA_DEG EFM_TRIM_PITCH_DEG EFM_TRIM_ROLL_DEG EFM_TRIM_Q_DEGPS EFM_TRIM_P_DEGPS
EFM_TRIM_NZ EFM_BODY_AY_MPS2 EFM_TRIM_AUTO EFM_TRIM_AUTO_INHIBIT EFM_TRIM_STICK
EFM_AIRDATA_VALID EFM_AIRDATA_STATIC_PA EFM_FCS_AIRDATA_REVERSION EFM_FCS_MODE
EFM_BOX_SCHEMA EFM_BOX_ROLL_INPUT EFM_BOX_YAW_INPUT EFM_BOX_YAW_RATE_DEGPS
EFM_BOX_LEFT_LEVER EFM_BOX_RIGHT_LEVER EFM_BOX_WING_AIRPATH_N EFM_BOX_WING_NORMAL_N
EFM_BOX_RHO_KG_M3 EFM_HUD_VU HUD_BOX_SENSOR_G_VALID HUD_BOX_SENSOR_G]])
group([[EFM_MASS_VALID EFM_MASS_KG EFM_INTERNAL_FUEL_KG EFM_EXTERNAL_FUEL_KG
EFM_TOTAL_FUEL_FLOW_KG_S EFM_GROUND_VALID EFM_WEIGHT_ON_WHEELS EFM_SURFACE_VALID
EFM_GROUND_CLEARANCE_M EFM_GEAR_NOSE_POSITION EFM_GEAR_LEFT_POSITION EFM_GEAR_RIGHT_POSITION
EFM_GEAR_REJECTION EFM_GEAR_UNSAFE EFM_HYD_LEFT_PSI EFM_HYD_RIGHT_PSI
EFM_ENGINE_VALID EFM_L_ENGINE_PHASE EFM_R_ENGINE_PHASE EFM_ENGINE_LEFT_RPM_PCT
EFM_ENGINE_RIGHT_RPM_PCT EFM_ENGINE_LEFT_THRUST_N EFM_ENGINE_RIGHT_THRUST_N
EFM_ENGINE_LEFT_TEMP_C EFM_ENGINE_RIGHT_TEMP_C F22_ELECTRICAL_VALID MAIN_POWER
BATTERY_POWER L_GEN_POWER R_GEN_POWER F22_DC_VOLTS F22_BATTERY_SOC APU_POWER APU_READY]])
-- Publication health and UI state only. Sequence values identify stalls/restarts.
group([[F22_AESA_SEQUENCE F22_AESA_GENERATION F22_AG_NATIVE_SEQUENCE F22_AG_NATIVE_SOURCE_EPOCH
LMFD_SMS_PAGE F22_IR_SAMPLE_VALID F22_RADIONAV_VALID F22_RADIONAV_SEQUENCE
F22_ALT_SNAPSHOT_VALID F22_ALT_SNAPSHOT_SEQUENCE F22_AP_ACTIVE F22_AP_READY
F22_MWS_NATIVE_SEQUENCE F22_MWS_NATIVE_EPOCH F22_IRST_SEQ F22_IRST_EPOCH
F22_IFF_NATIVE_SEQUENCE F22_COM_RESULT_SEQUENCE F22_DL_RX_SEQUENCE
LMFD_PAGE RMFD_PAGE CMFD_PAGE FCS_RA FCS_LA FCS_RR FCS_LR
EFM_DAMAGE_CALLBACKS EFM_LAST_DAMAGE_CELL EFM_LAST_DAMAGE_INTEGRITY]])
-- TEMP VERIFY params (2026-12-09): remove with the F22V_ publishers
group([[F22V_01_H4_L_ENGINE_INTEGRITY F22V_01_H4_R_ENGINE_INTEGRITY
F22V_01_H4_L_ELEVON_INTEGRITY F22V_01_H4_R_ELEVON_INTEGRITY
F22V_01_H4_TAIL_INTEGRITY F22V_01_H4_FIN_MIN_INTEGRITY]])
group([[F22V_02_M1_GEAR_EAS_KTS F22V_02_M3_NOSE_FY_N F22V_02_M3_NOSE_COMPRESSION
F22V_02_M3_LEFT_FY_N F22V_02_M3_LEFT_COMPRESSION F22V_02_L2_MAX_STATION_FUEL_KG]])
group([[F22V_06_IRCCM_REJECTS F22V_06_IRCCM_TARGET F22V_06_IRCCM_NATIVE_TARGET F22V_06_IRCCM_MEMORY
F22_IR_LOCK F22_IR_STRENGTH F22_IR_AZ F22_IR_EL]])
-- TEMP VERIFY(04-H2): existing params, recorded to measure incomplete receiver surveys in dense scenes
-- and to confirm (04-M3) jammer line-of-sight no longer reaches the detection counters.
group([[F22_AESA_READY F22_AESA_REASON F22_AESA_TRUNCATED F22_AESA_DWELLS F22_AESA_DETECTIONS
F22_AESA_MISSES F22_AESA_TERRAIN_BLOCKED F22_AESA_OBJECT_BLOCKED F22_AESA_INTERFERENCE_VALID
F22_AESA_INTERFERENCE_SOURCES F22_AESA_INTERFERENCE_JNR]])
-- TEMP VERIFY(11-M5/L3/L7): TACAN/ILS admission path, TACAN power connection, IFF host binding on each DCS build.
group([[F22V_11_M5_TCN_BRG_ADMIT F22V_11_M5_ILS_LOC_ADMIT F22_TCN_BRG_VALID F22_ILS_LOC_VALID
F22V_11_L3_TCN_CONNECTS F22_TCN_POWER F22_IFF_NATIVE_API_REASON]])
-- TEMP VERIFY(09-ECM): existing params; does the ECM toggle reach the DCS host jammer, and does the
-- RWR lock tone repeat while a lock persists (F22_RWR_AUDIO_EVENT 4 pulses every 1.2 s).
group([[F22_ECM_REQUESTED F22_ECM_ACTIVE F22_ECM_HOST_VALID F22_ECM_FAILED F22_ECM_DISPLAY_STATE
F22_NATIVE_ECM_VALID F22_NATIVE_ECM_ACTIVE F22_RWR_ALERT F22_RWR_AUDIO_EVENT F22_RWR_AUDIO_LOOP]])

local names = {}
for i, name in ipairs(columns) do names[i] = string.format("%q", name) end
local expression = [[
local aircraft = LoGetSelfData()
if not aircraft or aircraft.Name ~= 'F-22A' then return 'outside' end
local function number(value)
    if type(value) == 'number' and value == value and math.abs(value) < math.huge then
        return string.format('%.9g', value)
    end
    return ''
end
local values = {}
for i, name in ipairs({]] .. table.concat(names, ",") .. [[}) do
    local ok, v = pcall(function() return get_param_handle(name):get() end)
    values[i] = ok and number(v) or ''
end
local function read(fn)
    if type(fn) == 'function' then
        local ok, value = pcall(fn)
        if ok then return value end
    end
end
local acceleration = read(LoGetAccelerationUnits)
local position = aircraft.Position
values[#values+1] = number(type(acceleration)=='table' and acceleration.y)
values[#values+1] = number(read(LoGetIndicatedAirSpeed))
values[#values+1] = number(type(position)=='table' and position.y)
values[#values+1] = number(aircraft.Pitch)
values[#values+1] = number(aircraft.Bank)
return 'data|' .. table.concat(values, ',')
]]
local header = table.concat(columns, ",") ..
    ",EXPORT_VERTICAL_G,EXPORT_IAS_MPS,EXPORT_ALT_M,EXPORT_PITCH_RAD,EXPORT_BANK_RAD"
local blanks = string.rep(",", #columns + 4)
local active, file, next_sample, last_time, flush_time, state, failed
local function close()
    if file then file:close(); file = nil end
end
local function message(level, value)
    log.write("F22_BLACK_BOX", level, value)
end
-- DCS's io wrapper can return nil from a successful write/flush, so only an
-- explicit error message counts as a failure.
local function io_failed(ok, err)
    return ok == nil and err ~= nil
end
local function write(line)
    local ok, err = file:write(line, "\n")
    if io_failed(ok, err) then
        failed = true
        close()
        message(log.ERROR, "Could not write session record: " .. tostring(err))
    end
end
local function csv(value)
    return '"' .. tostring(value):gsub('"','""'):gsub('[\r\n]', ' ') .. '"'
end
local function installed_build()
    local dll = io.open(lfs.writedir() .. "Mods/aircraft/F-22A/bin/f22.dll", "rb")
    if not dll then return "unknown" end
    local tail = ""
    while true do
        local chunk = dll:read(65536)
        if not chunk then break end
        local data = tail .. chunk
        local token = data:match("(F22_NATIVE_V1|source=%x+|cache=%x+|compiler=[%w%.%-]+|config=%w+|cxx=%d+)%z")
        if token then dll:close(); return token end
        tail = data:sub(-256)
    end
    dll:close()
    return "unknown"
end
local function record(now, kind, detail, values)
    write(string.format("%.6f,%s,%s,%s", now, kind, csv(detail), values or blanks))
end
local function open_session(now)
    local dir = lfs.writedir() .. "Logs/F22-BlackBox/"
    lfs.mkdir(dir)
    local base = dir .. os.date("flight-%Y%m%d-%H%M%S")
    local suffix = 0
    local path = base .. ".csv"
    while lfs.attributes(path) do
        suffix = suffix + 1
        path = base .. "-" .. suffix .. ".csv"
    end
    file = io.open(path, "w")
    if not file then failed = true; message(log.ERROR, "Cannot open " .. path); return end
    write("MODEL_TIME_S,RECORD,DETAIL," .. header)
    if failed then return end
    record(now, "session", "schema=1|installed_dll=" .. installed_build())
    if failed then return end
    message(log.INFO, "Recording " .. path)
end
function callbacks.onSimulationStart()
    close()
    active, failed, state = true, false, nil
    next_sample, last_time, flush_time = 0, nil, 0
end
function callbacks.onSimulationFrame()
    if not active or failed then return end
    local now = DCS.getModelTime()
    if type(now) ~= "number" then return end
    if last_time and now < last_time then
        if file then record(now, "clock_reset", tostring(last_time)) end
        next_sample, flush_time = now, now
    end
    last_time = now
    if failed or now < next_sample then return end
    next_sample = now + sample_interval
    local ok, data = pcall(net.dostring_in, "export", expression)
    local values = ok and type(data) == "string" and data:match("^data|([%d%.,eE%+%-]*)$")
    if values then
        local _, commas = values:gsub(",", "")
        if commas ~= #columns + 4 then values = nil end
    end
    local current = values and "sample" or (ok and data == "outside" and "outside_f22" or "export_gap")
    if values and not file then open_session(now) end
    if not file or failed then return end
    if current ~= state then
        record(now, "state", current)
        state = current
    end
    if file and values then record(now, "sample", "", values) end
    if file and now >= flush_time then
        local ok, err = file:flush()
        if io_failed(ok, err) then
            failed = true
            close()
            message(log.ERROR, "Could not flush session record: " .. tostring(err))
        end
        flush_time = now + 1
    end
end
function callbacks.onSimulationStop()
    if file then record(last_time or 0, "stop", "") end
    active = false
    close()
end
DCS.setUserCallbacks(callbacks)
