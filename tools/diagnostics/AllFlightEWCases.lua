-- GPL-3.0-or-later. Live observations and normal controls only; no producer writes.
local M = {fields = {}, cases = {}}
local seen = {}
local function field(name)
    if not seen[name] then M.fields[#M.fields + 1], seen[name] = name, true end
    return name
end
local function register(names)
    for name in names:gmatch('%S+') do field(name) end
end
local function finite(value)
    return type(value) == 'number' and value == value and math.abs(value) < 1e12
end
local function range(value, low, high)
    return finite(value) and value >= low and value <= high
end
local function add(case) M.cases[#M.cases + 1] = case end
local function check(id, predicate, reason, timeout)
    add({id=id, timeout=timeout or 6, step=function(_, s, elapsed)
        if predicate(s) then return 'PASS', reason end
        if elapsed >= (timeout or 6) - .1 then return 'FAIL', reason .. '_missing' end
    end})
end
register([[EFM_POWER_OWNER EFM_PHYSICAL_VALID EFM_PHYSICAL_GENERATION EFM_PHYSICAL_STAMP
EFM_PHYSICAL_CLOCK_KIND F22_AP_CLOCK F22_ELECTRICAL_VALID MAIN_POWER F22_ESSENTIAL_POWER
L_GEN_POWER R_GEN_POWER F22_DC_VOLTS EFM_MISSION_POWER_AVAILABLE
EFM_ENGINE_INDICATION_SCHEMA EFM_ENGINE_VALID EFM_VEHICLE_VALID EFM_ENVIRONMENT_VALID
EFM_OBOGS_AVAILABLE EFM_OXYGEN_RESERVE EFM_CABIN_ABSOLUTE_PA EFM_TOTAL_FUEL_FLOW_KG_S
EFM_L_FEED_KG EFM_R_FEED_KG EFM_COMMON_FEED_KG EFM_L_FEED_AVAILABLE EFM_R_FEED_AVAILABLE
EFM_FCS_VALID EFM_FCS_MODE EFM_FCS_LIMITER F22_FCS_DISPLAY_VALID F22_FCS_MODE_VALUE
F22_FCS_STATUS_VALUE EFM_GCAS_ENABLED EFM_GCAS_STATE F22_GCAS_DISPLAY_VALID F22_GCAS_STATE_VALUE
F22_AP_READY F22_AP_ACTIVE F22_AP_PITCH_MODE F22_AP_ALT F22_AP_OFF_SEQUENCE
F22_ALT_BARO_FT F22_ALT_BARO_VALID F22_ALT_BARO_STAMP
F22_CM_READY F22_EW_BACKEND_READY F22_CM_INVENTORY_VALID F22_CHAFF_COUNT F22_FLARE_COUNT
F22_CM_MODE F22_CM_SYSTEM F22_CM_SELF_TEST F22_CM_PROGRAM_SELECTED F22_CM_NORMAL_BANK
F22_CM_DIRECT_BANK F22_CM_DRAFT_DIRTY F22_CM_PROGRAM_CHAFF F22_CM_PROGRAM_FLARE
F22_CM_PROGRAM_RUNNING F22_CM_STARTED_SEQUENCE F22_CM_COMPLETED_SEQUENCE F22_CM_REQUEST_SEQUENCE
F22_CM_PROGRAM_INTERVAL F22_CM_PROGRAM_REPETITIONS F22_ECM_REQUESTED F22_ECM_ACTIVE
F22_ECM_HOST_VALID F22_ECM_CONTROL_READY F22_ECM_FAILED F22_ECM_PENDING F22_ECM_DISPLAY_STATE
F22_ECM_TRANSMITTING_VALID F22_ECM_TRANSMITTING F22_ECM_EFFECT_TIME
F22_RWR_POWER F22_RWR_READY F22_RWR_COUNT F22_RWR_ALERT F22_RWR_MUTE F22_RWR_FILTER
F22_MWS_POWER F22_MWS_READY F22_MWS_NATIVE_READY F22_MWS_ALERT F22_MWS_FRESH_COUNT
F22_MWS_NATIVE_THREAT_COUNT F22_MWS_NATIVE_EVIDENCE_TIME F22_MWS_EPOCH]])

local function physical(s)
    return s.EFM_POWER_OWNER == 1 and s.EFM_PHYSICAL_VALID == 1
        and range(s.EFM_PHYSICAL_GENERATION, 1, 1e9) and s.EFM_PHYSICAL_GENERATION % 1 == 0
        and s.EFM_PHYSICAL_CLOCK_KIND == 1 and finite(s.F22_AP_CLOCK)
        and finite(s.EFM_PHYSICAL_STAMP) and range(s.F22_AP_CLOCK-s.EFM_PHYSICAL_STAMP, 0, .25)
end
check('flight.physical_owner', physical, 'fresh_native_physical_frame')
check('flight.electrical', function(s)
    return physical(s) and s.F22_ELECTRICAL_VALID == 1 and s.MAIN_POWER == 1
        and s.F22_ESSENTIAL_POWER == 1 and s.EFM_MISSION_POWER_AVAILABLE == 1
        and s.L_GEN_POWER == 1 and s.R_GEN_POWER == 1 and range(s.F22_DC_VOLTS, 20, 32)
end, 'achieved_hot_start_power')

local metrics = {
    {'RPM_PCT', 'RPM_', 'RPM', 1, 1, 120}, {'TEMP_C', 'EGT_', 'EGT', 1, -273, 4000},
    {'OIL_PSI', 'OIL_', 'OIL', 1, 0, 400}, {'NOZZLE_PCT', '_NOZZLE_POS', 'NOZZLE', 1, 0, 100},
    {'FLOW_KG_S', '_FF_VALUE', 'FLOW', 2.20462*3600, 0, 1000},
    {'HYD', '_HYD_VALUE', 'HYD', 1, 1000, 3950},
}
local function engine_case(side, letter)
    local keys = {}
    for index, spec in ipairs(metrics) do
        keys[index] = {
            field(spec[1]=='HYD' and 'EFM_HYD_'..side..'_PSI' or 'EFM_ENGINE_'..side..'_'..spec[1]),
            field(index <= 3 and spec[2]..letter or letter..spec[2]),
            field('F22_ENGINE_'..letter..'_'..spec[3]..'_VALID'),
        }
    end
    check('flight.engine_'..side:lower(), function(s)
        if not physical(s) or s.EFM_ENGINE_INDICATION_SCHEMA ~= 1
            or s.EFM_ENGINE_VALID ~= 1 or s.EFM_VEHICLE_VALID ~= 1 then return false end
        for index, spec in ipairs(metrics) do
            local key = keys[index]
            if not range(s[key[1]],spec[5],spec[6]) or s[key[3]] ~= 1
                or not finite(s[key[2]]) or math.abs(s[key[2]]-s[key[1]]*spec[4]) > 5 then return false end
        end
        return true
    end, 'achieved_engine_hydraulics_match_display')
end
engine_case('LEFT', 'L')
engine_case('RIGHT', 'R')
check('flight.fuel_environment', function(s)
    return physical(s) and s.EFM_ENVIRONMENT_VALID == 1 and s.EFM_OBOGS_AVAILABLE == 1
        and range(s.EFM_OXYGEN_RESERVE,0,1) and range(s.EFM_CABIN_ABSOLUTE_PA,10000,120000)
        and s.EFM_L_FEED_AVAILABLE == 1 and s.EFM_R_FEED_AVAILABLE == 1
        and range(s.EFM_L_FEED_KG,0,20000) and range(s.EFM_R_FEED_KG,0,20000)
        and range(s.EFM_COMMON_FEED_KG,0,20000) and range(s.EFM_TOTAL_FUEL_FLOW_KG_S,.001,1000)
end, 'fuel_feeds_and_life_support_available')
check('flight.fcs_indications', function(s)
    return physical(s) and s.EFM_FCS_VALID == 1 and s.F22_FCS_DISPLAY_VALID == 1
        and range(s.EFM_FCS_MODE,0,3) and s.EFM_FCS_MODE%1 == 0
        and s.F22_FCS_MODE_VALUE == s.EFM_FCS_MODE and range(s.F22_FCS_STATUS_VALUE,0,5)
end, 'native_fcs_display_agreement')

-- Every cycle visits and observes each state, then returns to its original state.
local function cycle(id, device, command, name, count, first, timeout)
    add({id=id, timeout=timeout or count*1.5+3,
        start=function(ctx,s)
            ctx.data.initial, ctx.data.target, ctx.data.remaining = s[name], s[name], count
            if range(s[name],first,first+count-1) and s[name]%1 == 0 then
                ctx.data.target = (s[name]-first+1)%count+first
                ctx.press(device,command)
            else ctx.data.bad = true end
        end,
        step=function(ctx,s,elapsed)
            local d = ctx.data
            if d.bad then return 'FAIL','initial_control_unavailable' end
            if elapsed < (d.next or .15) or s[name] ~= d.target then return end
            d.remaining = d.remaining-1
            if d.remaining == 0 then return 'PASS','all_states_observed_and_restored' end
            d.target, d.next = (d.target-first+1)%count+first, elapsed+.2
            ctx.press(device,command)
        end,
        cleanup=function(ctx,s)
            if not ctx.data.bad and range(s[name],first,first+count-1) then
                for _=1,(ctx.data.initial-s[name])%count do ctx.press(device,command) end
            end
        end})
end
cycle('flight.gcas_select',28,11760,'EFM_GCAS_ENABLED',2,0)
check('flight.gcas_indications',function(s)
    return physical(s) and s.F22_GCAS_DISPLAY_VALID == 1
        and s.F22_GCAS_STATE_VALUE == s.EFM_GCAS_STATE and range(s.EFM_GCAS_STATE,0,5)
        and ((s.EFM_GCAS_ENABLED == 0 and s.EFM_GCAS_STATE == 0)
            or (s.EFM_GCAS_ENABLED == 1 and s.EFM_GCAS_STATE > 0))
end,'native_gcas_state_matches_display')
cycle('ew.cm_modes',20,11107,'F22_CM_MODE',3,1)
cycle('ew.cm_system',20,11108,'F22_CM_SYSTEM',3,0)
cycle('ew.cm_edit_banks',20,10910,'F22_CM_PROGRAM_SELECTED',10,1)
cycle('ew.cm_normal_banks',20,11105,'F22_CM_NORMAL_BANK',10,1)
cycle('ew.cm_direct_banks',20,11106,'F22_CM_DIRECT_BANK',10,1)
cycle('ew.rwr_mute',18,10901,'F22_RWR_MUTE',2,0)
cycle('ew.rwr_filter',18,10902,'F22_RWR_FILTER',2,0)

local function barometric_current(s)
    return s.F22_ALT_BARO_VALID==1 and finite(s.F22_ALT_BARO_STAMP)
        and finite(s.time) and s.time-s.F22_ALT_BARO_STAMP>=0 and s.time-s.F22_ALT_BARO_STAMP<=.25
end
local function altitude_available(ctx,s)
    return finite(s.export_alt) and finite(s.F22_AP_ALT) and finite(ctx.data.start_alt)
        and finite(ctx.data.start_baro)
end
add({id='flight.altitude_hold',timeout=30,
    start=function(ctx,s)
        ctx.data.start_alt, ctx.data.start_baro = s.export_alt, s.F22_ALT_BARO_FT
        ctx.press(25,10953)
        ctx.press(25,10950)
    end,
    step=function(ctx,s,elapsed)
        if elapsed < 5 then return end
        if s.F22_AP_ACTIVE ~= 1 or s.F22_AP_PITCH_MODE ~= 2 then return 'FAIL','hold_not_active' end
        if not altitude_available(ctx,s) then
            return 'FAIL','independent_altitude_unavailable'
        end
        -- Native BALT is indicated barometric altitude; export is geometric MSL.
        -- Check capture in its own datum and physical drift independently.
        if not barometric_current(s) then
            return 'FAIL','barometric_observation_unavailable'
        end
        if math.abs((s.F22_AP_ALT-ctx.data.start_baro)/3.280839895)>60
            or math.abs(s.export_alt-ctx.data.start_alt)>60 then return 'FAIL','physical_hold_exceeded_60m' end
        ctx.data.samples = (ctx.data.samples or 0)+1
        if elapsed >= 25 and ctx.data.samples >= 20 then return 'PASS','twenty_seconds_physical_altitude_hold' end
    end,
    cleanup=function(ctx,s)
        if s.F22_AP_ACTIVE~=1 or s.F22_AP_PITCH_MODE~=2 then
            ctx.press(25,10953);ctx.press(25,10950)
        end
    end})
add({id='flight.ap_disconnect',timeout=5,
    start=function(ctx) ctx.press(25,10953) end,
    step=function(ctx,s,elapsed)
        if elapsed>=.2 and s.F22_AP_ACTIVE==0 and not ctx.data.off then
            ctx.data.off=true;ctx.press(25,10950)
        elseif ctx.data.off and s.F22_AP_ACTIVE==1 and s.F22_AP_PITCH_MODE==2 then
            return 'PASS','native_guidance_disconnected_then_platform_hold_restored'
        end
    end,
    cleanup=function(ctx,s)
        if s.F22_AP_ACTIVE~=1 then ctx.press(25,10950) end
    end})
check('ew.cm_ready',function(s)
    return s.F22_EW_BACKEND_READY == 1 and s.F22_CM_READY == 1 and s.F22_CM_INVENTORY_VALID == 1
        and range(s.export_chaff,1,10000) and range(s.export_flare,1,10000)
        and s.export_chaff == s.F22_CHAFF_COUNT and s.export_flare == s.F22_FLARE_COUNT
end,'independent_inventory_matches_native')

add({id='ew.cm_self_test',timeout=5,
    start=function(ctx) ctx.press(20,11109) end,
    step=function(ctx,s,elapsed)
        if s.F22_CM_SELF_TEST == 1 and s.F22_CM_READY == 0 then ctx.data.observed=true end
        if elapsed>1 and ctx.data.observed and s.F22_CM_SELF_TEST == 0 and s.F22_CM_READY == 1 then
            return 'PASS','self_test_inhibited_then_restored'
        end
    end})
add({id='ew.cm_draft_reset',timeout=5,
    start=function(ctx,s)
        ctx.data.initial=s.F22_CM_PROGRAM_CHAFF
        if range(ctx.data.initial,0,4) then ctx.press(20,10911) end
    end,
    step=function(ctx,s,elapsed)
        if not range(ctx.data.initial,0,4) then return 'FAIL','initial_draft_unavailable' end
        if not ctx.data.reset and elapsed>.2 and s.F22_CM_DRAFT_DIRTY == 1
            and s.F22_CM_PROGRAM_CHAFF == (ctx.data.initial+1)%5 then
            ctx.data.reset=true; ctx.press(20,11104)
        elseif ctx.data.reset and s.F22_CM_DRAFT_DIRTY == 0 and s.F22_CM_PROGRAM_CHAFF == ctx.data.initial then
            return 'PASS','draft_changed_and_discarded'
        end
    end,
    cleanup=function(ctx) ctx.press(20,11104) end})

local function single(kind, command, count_name)
    local exported = 'export_'..kind
    add({id='ew.direct_'..kind,timeout=6,
        start=function(ctx,s)
            ctx.data.native,ctx.data.exported=s[count_name],s[exported]
            ctx.press(20,command)
        end,
        step=function(ctx,s)
            if not range(ctx.data.native,1,10000) or not finite(ctx.data.exported) then
                return 'FAIL','initial_inventory_unavailable'
            end
            if s[count_name] == ctx.data.native-1 and s[exported] == ctx.data.exported-1 then
                return 'PASS','single_round_native_and_export_decrement'
            end
        end})
end
single('chaff',11115,'F22_CHAFF_COUNT')
single('flare',11114,'F22_FLARE_COUNT')
for index=1,10 do
    register('F22_CM_PROGRAM_'..index..'_CHAFF F22_CM_PROGRAM_'..index..'_FLARE '
        ..'F22_CM_PROGRAM_'..index..'_REPETITIONS F22_CM_PROGRAM_'..index..'_INTERVAL')
end
local function program_valid(d)
    return range(d.c,0,4) and range(d.f,0,4) and range(d.reps,1,8)
        and finite(d.chaff) and finite(d.flare) and finite(d.ec) and finite(d.ef)
end
local function program_counts(d,s)
    return s.F22_CHAFF_COUNT == d.chaff-d.c*d.reps and s.F22_FLARE_COUNT == d.flare-d.f*d.reps
        and s.export_chaff == d.ec-d.c*d.reps and s.export_flare == d.ef-d.f*d.reps
end
add({id='ew.cm_program',timeout=22,
    start=function(ctx,s)
        local prefix='F22_CM_PROGRAM_'..tostring(s.F22_CM_NORMAL_BANK)..'_'
        local d=ctx.data
        d.chaff,d.flare,d.ec,d.ef=s.F22_CHAFF_COUNT,s.F22_FLARE_COUNT,s.export_chaff,s.export_flare
        d.c,d.f,d.reps=s[prefix..'CHAFF'],s[prefix..'FLARE'],s[prefix..'REPETITIONS']
        d.sequence=s.F22_CM_STARTED_SEQUENCE
        ctx.press(20,11100)
    end,
    step=function(ctx,s,elapsed)
        local d=ctx.data
        if not program_valid(d) then
            return 'FAIL','program_or_independent_inventory_unavailable'
        end
        if s.F22_CM_PROGRAM_RUNNING == 1 then d.running=true end
        if elapsed<.3 or not d.running or s.F22_CM_PROGRAM_RUNNING ~= 0 then return end
        if s.F22_CM_STARTED_SEQUENCE == d.sequence then return 'FAIL','program_never_started' end
        if s.F22_CM_COMPLETED_SEQUENCE ~= s.F22_CM_STARTED_SEQUENCE then return 'FAIL','program_not_completed' end
        if program_counts(d,s) then
            return 'PASS','program_completed_with_exact_independent_decrements'
        end
        if elapsed>20 then return 'FAIL','program_inventory_mismatch' end
    end,
    cleanup=function(ctx) ctx.press(20,11113) end})

add({id='ew.ecm_native_control',timeout=8,
    start=function(ctx,s)
        ctx.data.initial=s.F22_ECM_REQUESTED
        if s.F22_ECM_REQUESTED == 0 or s.F22_ECM_REQUESTED == 1 then
            ctx.data.target=1-s.F22_ECM_REQUESTED
            ctx.press(20,11116)
        else ctx.data.bad=true end
    end,
    step=function(ctx,s,elapsed)
        if ctx.data.bad then return 'FAIL','initial_ecm_state_unavailable' end
        if elapsed<.2 then return end
        if s.F22_ECM_FAILED == 1 then return 'FAIL','native_ecm_control_failed' end
        if s.F22_ECM_CONTROL_READY == 1 and s.F22_ECM_HOST_VALID == 1
            and s.F22_ECM_REQUESTED == ctx.data.target and s.F22_ECM_ACTIVE == ctx.data.target
            and s.F22_ECM_PENDING == 0 then
            if ctx.data.restoring then return 'PASS','native_enabled_readback_both_states_restored' end
            ctx.data.target,ctx.data.restoring=ctx.data.initial,true; ctx.press(20,11116)
        end
    end,
    cleanup=function(ctx,s)
        if not ctx.data.bad and s.F22_ECM_REQUESTED ~= ctx.data.initial then ctx.press(20,11116) end
    end})
add({id='ew.ecm_receiver_effect',timeout=1,
    step=function() return 'SKIP','external_receiver_effect_observer_not_source_qualified' end})
add({id='ew.ecm_common_effect',timeout=8,
    start=function(ctx,s)
        ctx.data.initial=s.F22_ECM_REQUESTED
        ctx.data.initial_stamp=s.F22_ECM_EFFECT_TIME
        if s.F22_ECM_REQUESTED ~= 1 then ctx.press(20,11116) end
    end,
    step=function(ctx,s,elapsed)
        if elapsed<.25 then return end
        if s.F22_ECM_TRANSMITTING_VALID == 1 and s.F22_ECM_TRANSMITTING == 1
            and s.F22_ECM_HOST_VALID == 1 and s.F22_ECM_ACTIVE == 1
            and finite(s.F22_ECM_EFFECT_TIME) and finite(ctx.data.initial_stamp)
            and s.F22_ECM_EFFECT_TIME>ctx.data.initial_stamp and s.F22_ECM_DISPLAY_STATE == 3 then
            return 'PASS','fresh_qualified_common_ecm_effect_not_external_receiver_effect'
        end
    end,
    cleanup=function(ctx,s)
        if s.F22_ECM_REQUESTED ~= ctx.data.initial then ctx.press(20,11116) end
    end})

add({id='ew.rwr_emitter',timeout=30,
    start=function(ctx) ctx.data.fixture=ctx.mission("return F22SuiteFixture.activate('emitters')") end,
    step=function(ctx,s,elapsed)
        if ctx.data.fixture ~= 'OK' then return 'FAIL','radar_emitter_fixture_unavailable' end
        if elapsed>.5 and s.F22_RWR_POWER == 1 and s.F22_RWR_READY == 1
            and range(s.F22_RWR_COUNT,1,1000) and range(s.F22_RWR_ALERT,1,4) then
            return 'PASS','live_emitter_warning_received'
        end
    end})
check('ew.mws_receiver',function(s)
    return s.F22_MWS_POWER == 1 and s.F22_MWS_READY == 1 and s.F22_MWS_NATIVE_READY == 1
end,'native_optical_receiver_ready_only')
add({id='terminal.mws_approach',terminal=true,timeout=75,
    start=function(ctx,s)
        ctx.data.stamp=s.F22_MWS_NATIVE_EVIDENCE_TIME
        ctx.data.fixture=ctx.mission("return F22SuiteFixture.activate('missile',true)")
    end,
    step=function(ctx,s,elapsed)
        if ctx.data.fixture ~= 'OK' then return 'FAIL','missile_fixture_unavailable' end
        if elapsed>.5 and s.F22_MWS_NATIVE_READY == 1 and s.F22_MWS_READY == 1
            and s.F22_MWS_ALERT == 1 and range(s.F22_MWS_FRESH_COUNT,1,1000)
            and range(s.F22_MWS_NATIVE_THREAT_COUNT,1,1000)
            and finite(s.F22_MWS_NATIVE_EVIDENCE_TIME) and finite(ctx.data.stamp)
            and s.F22_MWS_NATIVE_EVIDENCE_TIME>ctx.data.stamp then
            return 'PASS','fresh_native_missile_approach_drives_warning'
        end
    end})
return M
