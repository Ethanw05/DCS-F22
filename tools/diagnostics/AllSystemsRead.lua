-- GPL-3.0-or-later. Read-only export transport. `fields` is supplied by the host.
local aircraft = LoGetSelfData()
assert(aircraft and aircraft.Name == "F-22A", "F-22 cockpit unavailable")
local markers = { "F22_AESA_SEQUENCE", "F22_AESA_GENERATION", "F22_AG_NATIVE_SEQUENCE",
    "F22_AG_NATIVE_SOURCE_EPOCH", "F22_IFF_NATIVE_SEQUENCE", "F22_IFF_NATIVE_EPOCH",
    "F22_DL_RX_SEQUENCE", "F22_DL_RX_EPOCH", "F22_IRST_SEQ", "F22_IRST_EPOCH",
    "F22_RADIONAV_SEQUENCE", "F22_RADIONAV_GENERATION", "F22_COM_RESULT_SEQUENCE",
    "F22_COM_RESULT_GENERATION", "EFM_PHYSICAL_GENERATION", "EFM_PHYSICAL_STAMP", "EFM_PHYSICAL_VALID",
    "F22_MWS_NATIVE_SEQUENCE", "F22_MWS_NATIVE_EPOCH", "F22_MWS_PUBLISH_SEQUENCE", "F22_MWS_EPOCH",
    "F22_IR_SAMPLE_VALID", "F22_IR_SAMPLE_SEQUENCE", "F22_IR_SAMPLE_GENERATION",
    "F22_ALT_SNAPSHOT_SEQUENCE", "F22_ALT_SNAPSHOT_GENERATION", "F22_ALT_SNAPSHOT_SCHEMA",
    "F22_ALT_SNAPSHOT_TIME", "F22_ALT_SNAPSHOT_CLOCK_KIND",
    "F22_NAV_ESTIMATE_SEQUENCE", "F22_NAV_ESTIMATE_SOURCE_EPOCH", "F22_SAR_DIAG_SEQUENCE" }
local before = {}
local ir_valid = get_param_handle("F22_IR_SAMPLE_VALID"):get()
for i, name in ipairs(markers) do
    before[i] = get_param_handle(name):get()
    -- Native IR withdraws validity and leaves an odd sequence while disabled.
    -- It must not make unrelated navigation samples unavailable. IR cases still
    -- require valid, committed feedback before accepting any seeker observation.
    local inactive_ir = name == "F22_IR_SAMPLE_SEQUENCE" and ir_valid == 0
    if not inactive_ir and name ~= "F22_DL_RX_SEQUENCE"
        and (name:match("_SEQUENCE$") or name:match("_SEQ$")) then
        assert(type(before[i]) == "number" and before[i] >= 0 and before[i] % 2 == 0,
            "incomplete publication: " .. name)
    end
end
assert(ir_valid == get_param_handle("F22_IR_SAMPLE_VALID"):get(), "IR validity changed")
local snares = LoGetSnares()
assert(snares and aircraft.Position, "physical export unavailable")
local observed = LoGetModelTime()
-- Official DCS Scripts/Export.lua documents three attitude results in radians.
-- Unavailable readings remain explicitly invalid; zeros are placeholders only.
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 1e12
end
local function attitude()
    if type(LoGetADIPitchBankYaw) ~= "function" then
        return 0, 0, "export_missing", -1, 0, 0, 0
    end
    local ok, pitch, bank, yaw = pcall(LoGetADIPitchBankYaw)
    if not ok then return 1, 0, "export_failed", -1, 0, 0, 0 end
    if not (finite(pitch) and finite(bank) and finite(yaw)) then
        return 1, 0, "invalid_attitude", -1, 0, 0, 0
    end
    return 1, 1, "OK", observed, pitch, bank, yaw
end
local values = { observed, aircraft.Position.x, aircraft.Position.z,
    aircraft.Position.y, snares.chaff, snares.flare }
local attitude_values = { attitude() }
for _, value in ipairs(attitude_values) do values[#values + 1] = value end
for _, name in ipairs(fields) do values[#values + 1] = get_param_handle(name):get() end
for i, name in ipairs(markers) do
    assert(before[i] == get_param_handle(name):get(), "publication changed: " .. name)
end
local function hex(c) return string.format("%02x", string.byte(c)) end
for i, value in ipairs(values) do
    if type(value) == "number" then
        assert(value == value and math.abs(value) < 1e12, "nonfinite export")
        values[i] = "n" .. string.format("%.12g", value)
    else
        assert(type(value) == "string" and #value <= 256, "invalid text export")
        values[i] = "s" .. value:gsub(".", hex)
    end
end
return table.concat(values, "|")
