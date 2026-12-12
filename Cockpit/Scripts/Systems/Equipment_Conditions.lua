-- GPL-3.0-or-later. Fault causes from physical outputs, independent of display colors.
local Envelope = dofile(LockOn_Options.script_path .. 'Systems/Physical_Snapshot.lua')
local fault_index = dofile(LockOn_Options.script_path .. 'Systems/Fault_Registry.lua').index
local M = {}
function M.new(get, conditions)
    local frame = Envelope.new(get, {
        'EFM_FCS_INTEGRITY_VALID', 'EFM_FCS_DAMAGED', 'F22_ELECTRICAL_VALID',
        'L_GEN_POWER', 'R_GEN_POWER', 'EFM_HYD_LEFT_PSI', 'EFM_HYD_RIGHT_PSI',
        'EFM_ENGINE_VALID', 'EFM_ENGINE_LEFT_OIL_PSI', 'EFM_ENGINE_RIGHT_OIL_PSI',
        'F22_CANOPY_PROVIDER_VALID', 'F22_CANOPY_POSITION', 'F22_CANOPY_LOCKED',
        'EFM_VEHICLE_VALID', 'EFM_L_FIRE_DETECTED', 'EFM_R_FIRE_DETECTED',
    })
    local function condition(id, valid, active)
        local entry = conditions[fault_index[id]]
        entry.valid, entry.active = valid, active
    end
    local function low_pressure(id, value, limit, valid)
        condition(id, valid and Envelope.finite(value) and value >= 0 and value <= 10000,
            Envelope.finite(value) and value <= limit)
    end
    local instance = {}
    function instance.update()
        frame:update()
        local v, valid = frame.values, frame.valid
        condition('FCS', valid and v.EFM_FCS_INTEGRITY_VALID == 1 and Envelope.boolean(v.EFM_FCS_DAMAGED),
            v.EFM_FCS_DAMAGED == 1)
        local electrical = valid and v.F22_ELECTRICAL_VALID == 1
        condition('GEN_L', electrical and Envelope.boolean(v.L_GEN_POWER), v.L_GEN_POWER == 0)
        condition('GEN_R', electrical and Envelope.boolean(v.R_GEN_POWER), v.R_GEN_POWER == 0)
        -- Retain the existing mod's 1000 psi hydraulic / 100 psi oil alert thresholds.
        low_pressure('HYD_L', v.EFM_HYD_LEFT_PSI, 1000, valid)
        low_pressure('HYD_R', v.EFM_HYD_RIGHT_PSI, 1000, valid)
        low_pressure('OIL_L', v.EFM_ENGINE_LEFT_OIL_PSI, 100, valid and v.EFM_ENGINE_VALID == 1)
        low_pressure('OIL_R', v.EFM_ENGINE_RIGHT_OIL_PSI, 100, valid and v.EFM_ENGINE_VALID == 1)
        local canopy = valid and v.F22_CANOPY_PROVIDER_VALID == 1
            and Envelope.finite(v.F22_CANOPY_POSITION) and v.F22_CANOPY_POSITION >= 0
            and v.F22_CANOPY_POSITION <= 1 and Envelope.boolean(v.F22_CANOPY_LOCKED)
        condition('CANOPY', canopy, v.F22_CANOPY_LOCKED == 0 or v.F22_CANOPY_POSITION > .001)
        local fire_valid = valid and v.EFM_VEHICLE_VALID == 1
        condition('FIRE_L', fire_valid and Envelope.boolean(v.EFM_L_FIRE_DETECTED), v.EFM_L_FIRE_DETECTED == 1)
        condition('FIRE_R', fire_valid and Envelope.boolean(v.EFM_R_FIRE_DETECTED), v.EFM_R_FIRE_DETECTED == 1)
    end
    return instance
end
return M
