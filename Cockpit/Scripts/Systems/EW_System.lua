-- GPL-3.0-or-later. Sole CM execution owner and optional host ECM adapter.
-- The host jammer is presented to the pilot as EA through the radar array
-- (ECM_Status.lua): it can be on only while the radar is powered and emitting.
local dev = GetSelf()
dofile(LockOn_Options.script_path .. "devices.lua")
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local library = dofile(LockOn_Options.script_path .. "Systems/EW_Programs.lua")
local dispenser = dofile(LockOn_Options.script_path .. "Systems/EW_Dispenser.lua")
local ecm_status = dofile(LockOn_Options.script_path .. "Systems/ECM_Status.lua")
local dispenser_methods = { "drop_flare", "drop_chaff", "get_flare_count", "get_chaff_count" }
local handles, held = {}, {}
local programs = library.new()
local runner = dispenser.new(programs)
local requested, applied, set_failed = false, nil, false
local clock, next_retry, test_until = 0, 0, nil
local clock_valid = false
-- Availability follows the coherent native optical-warning bridge below.
local event_source_ready = false
-- 10840-10842 belong to NAV undo/designate/undesignate. DCS listeners also
-- receive other devices' commands, so cockpit_device_id cannot isolate them.
local direct_flare, direct_chaff, ecm_toggle = 11114, 11115, 11116
-- CMS hat (Combat_System): ready-gated single flare/chaff, held continuous
-- flare+chaff, and fixed program banks 1/2.
local cms_flare, cms_chaff, cms_continuous = 11118, 11119, 11120
local cms_program = {[11126] = 1, [11127] = 2}
-- One flare and one chaff per cycle, at the 0.25 s interval of default banks 1-3.
local continuous_interval = 0.25
local continuous, continuous_next = false, 0
local update_clock
local system, ready = 2, false -- OFF/STBY/ON; hot-start ON.
local inventory_valid = false
local status_outputs = {
    "F22_EW_BACKEND_READY",
    "F22_CM_INVENTORY_VALID",
    "F22_CHAFF_COUNT",
    "F22_FLARE_COUNT",
    "CHAFF_LIGHT",
    "FLARE_LIGHT",
    "F22_CM_LOW",
    "F22_CM_FAILURE",
    "ECM_ARG",
    "F22_ECM_REQUESTED",
    "F22_ECM_ACTIVE",
    "F22_ECM_HOST_VALID",
    "F22_ECM_TRANSMITTING_VALID",
    "F22_ECM_TRANSMITTING",
    "F22_ECM_FAILED",
    "F22_ECM_PENDING",
    "F22_ECM_CONTROL_READY",
    "F22_ECM_DISPLAY_STATE",
    "F22_ECM_EFFECT_TIME",
    "F22_EA_AVAILABLE",
    "F22_EA_RADIATING",
    "F22_ARRAY_EMITTING",
}
local function read(name)
    if not handles[name] then
        handles[name] = get_param_handle(name)
    end
    return handles[name]:get()
end

local function publish(name, value)
    if not handles[name] then
        handles[name] = get_param_handle(name)
    end
    handles[name]:set(value)
end
local supply = dofile(LockOn_Options.script_path .. "Systems/EW_Power.lua").new(read)
local threat_events = dofile(LockOn_Options.script_path .. "Systems/CM_Threat_Events.lua").new(read)
local function refresh_events()
    threat_events:sample(clock, supply.mission and clock_valid, runner)
    event_source_ready = threat_events.ready
end
local function native()
    local ok, device = pcall(GetDevice, devices.WEAPON_NATIVE)
    if not ok or not device then
        return nil
    end
    return device
end

local function cm_backend(device)
    if not device then
        return false
    end
    for _, method in ipairs(dispenser_methods) do
        if type(device[method]) ~= "function" then
            return false
        end
    end
    return true
end

local function quantity(value)
    return type(value) == "number" and value >= 0 and value < 1e6 and value % 1 == 0
end

local function inventory(device)
    if not cm_backend(device) then
        return false, 0, 0
    end
    local chaff_ok, chaff = pcall(device.get_chaff_count, device)
    local flare_ok, flare = pcall(device.get_flare_count, device)
    if not chaff_ok or not flare_ok or not quantity(chaff) or not quantity(flare) then
        return false, 0, 0
    end
    return true, chaff, flare
end

local function publish_control()
    programs:publish(publish)
    runner:publish(publish)
    publish("F22_CM_SYSTEM", system)
    publish("F22_CM_READY", ready and 1 or 0)
    publish("F22_CM_SELF_TEST", test_until and 1 or 0)
    -- SEMI and AUTO share one availability: a ready dispenser and a current MWS event source.
    publish("F22_CM_AUTO_AVAILABLE", ready and event_source_ready and 1 or 0)
end

-- The single CM readiness rule; callers refresh inventory_valid first.
local function cm_ready()
    return supply.electrical and clock_valid and system == 2 and inventory_valid and not test_until
end

local function refresh_supply()
    local generation = supply.snapshot.generation
    supply:update()
    if supply.snapshot.owned and supply.snapshot.valid and generation ~= supply.snapshot.generation then
        if runner.active or runner.awaiting or runner.consent then
            runner:revoke()
        end
        requested, applied, set_failed = false, nil, false
        inventory_valid, test_until, next_retry = false, nil, 0
    end
    if not supply.electrical then
        runner:revoke(dispenser.status.power)
        test_until = nil
    end
    if not supply.mission then
        requested = false
    end
    ready = cm_ready()
end

function post_initialize()
    requested, applied, set_failed = false, nil, false
    held, clock, next_retry, test_until = {}, 0, 0, nil
    continuous, continuous_next = false, 0
    local cold = LockOn_Options.init_conditions.birth_place == "GROUND_COLD"
    system, ready = cold and 0 or 2, false
    programs = library.new()
    runner = dispenser.new(programs)
    threat_events:reset()
    event_source_ready = false
    inventory_valid = false
    update_clock()
    refresh_supply()
    for _, name in ipairs(status_outputs) do
        publish(name, 0)
    end
    publish_control()
end

local program_commands = {[11103] = true, [11104] = true, [11105] = true, [11106] = true, [11117] = true}
local function cm_command(command)
    if command == 11100 then
        runner:request(programs.normal, ready)
    elseif command == 11101 then
        runner:request(programs.direct, ready)
    elseif command == 11102 then
        runner:request(3, ready) -- Preserved CMS-push direct bank.
    elseif cms_program[command] then
        runner:request(cms_program[command], ready)
    elseif program_commands[command] then
        programs:command(command)
    elseif command == 11107 then
        runner:set_mode(runner.mode % 3 + 1)
    elseif command == 11108 then
        system = (system + 1) % 3
        ready = false
        runner:revoke()
    elseif command == 11109 then
        runner:revoke()
        ready = false
        if clock_valid then
            test_until = clock + 1
        end -- Game test estimate, seconds.
    elseif command == 11110 then
        -- Retained command may request processing, never synthesize a threat.
        threat_events:dispatch(clock, runner, ready)
    elseif command == 11111 then
        runner:authorize(ready and event_source_ready)
    elseif command == 11112 then
        runner:revoke()
    elseif command == 11113 then
        runner:stop()
    end
end

local function single(command)
    local device = native()
    if not device then
        runner:stop(dispenser.status.fault)
        return
    end
    -- Direct singles cancel programmed work so their count changes cannot ACK it.
    runner:stop()
    local valid, chaff, flare = inventory(device)
    local method = command == 0 and "drop_flare" or "drop_chaff"
    local count = command == 0 and flare or chaff
    if not valid then
        runner:stop(dispenser.status.fault)
    elseif count == 0 then
        runner:stop(dispenser.status.empty)
    else
        local ok, result = pcall(device[method], device, 1)
        if not ok or result == false then
            runner:stop(dispenser.status.fault)
        end
    end
end

-- One continuous cycle: a flare and a chaff from whatever remains. Returns
-- false (and ends the hold) on an invalid backend or when both are empty.
local function continuous_burst()
    local valid, chaff, flare = inventory(native())
    if not valid then
        runner:stop(dispenser.status.fault)
        return false
    elseif chaff + flare == 0 then
        runner:stop(dispenser.status.empty)
        return false
    end
    if flare > 0 then single(0) end
    if chaff > 0 then single(1) end
    return true
end

local function continuous_input(down)
    if not down then
        continuous = false
    elseif not continuous and ready then
        continuous = continuous_burst()
        continuous_next = clock + continuous_interval
    end
end

local function update_continuous()
    if not continuous then return end
    if not ready then
        continuous = false
    elseif clock + 1e-9 >= continuous_next then
        continuous = continuous_burst()
        continuous_next = clock + continuous_interval
    end
end

local legacy_commands = {[357] = true, [358] = true, [136] = true}
local function accept_input(command, value)
    if command >= 10910 and command <= 10914 or command >= 11100 and command <= 11119
        or cms_program[command] then
        local down = decode(value, devices.EW_SYSTEM) > 0.5
        local previous = held[command]
        held[command] = down
        if not down or previous then
            return false
        end
        return true
    end
    if not legacy_commands[command] then return false end
    if value == nil then return true end
    return type(value) == "number" and value > 0 and value < math.huge
end
function SetCommand(command, value)
    update_clock()
    refresh_supply()
    refresh_events()
    if command == cms_continuous then
        -- Both edges matter; ready already folds in electrical and clock validity.
        continuous_input(type(value) == "number" and decode(value, devices.EW_SYSTEM) > 0.5)
        publish_control()
        return
    end
    if not accept_input(command, value) then return end
    if not supply.electrical or not clock_valid then
        publish_control()
        return
    end
    if command >= 10910 and command <= 10914 then
        programs:command(command)
    elseif command >= 11100 and command <= 11113 or command == 11117 or cms_program[command] then
        cm_command(command)
    elseif command == cms_flare or command == cms_chaff then
        -- HOTAS singles share the program gate (CM system ON, inventory, no self test).
        if ready then single(command == cms_flare and 0 or 1) end
    elseif command == ecm_toggle or command == 136 then
        -- Off is always accepted; on needs mission power and an emitting radar array.
        if requested then
            requested = false
        elseif supply.mission and ecm_status.array_available(read) then
            requested = true
        end
    else
        single((command == 357 or command == direct_flare) and 0 or 1)
    end
    publish_control()
end
update_clock = function()
    local previous = clock
    if type(get_model_time) == "function" then
        local ok, now = pcall(get_model_time)
        clock_valid = ok and type(now) == "number" and now >= 0 and now < 1e9
        if clock_valid then
            clock = now
        end
    else
        clock_valid = false
    end
    if not clock_valid then
        runner:revoke(dispenser.status.fault)
        test_until = nil
    end
    if clock < previous then
        requested, applied, set_failed = false, nil, false
        next_retry, test_until = 0, nil
        runner:revoke()
    end
end

local function update_cm(device, valid, chaff, flare)
    local powered = supply.electrical
    inventory_valid = valid
    if not powered or not valid then
        test_until = nil
    end
    if test_until and clock >= test_until then
        test_until = nil
    end
    ready = cm_ready()
    refresh_events()
    threat_events:dispatch(clock, runner, ready)
    runner:update(device, chaff, flare, clock, ready, powered)
    publish("F22_EW_BACKEND_READY", valid and 1 or 0)
    publish("F22_CM_INVENTORY_VALID", valid and 1 or 0)
    publish("F22_CHAFF_COUNT", chaff)
    publish("F22_FLARE_COUNT", flare)
    publish("CHAFF_LIGHT", valid and powered and chaff == 0 and 1 or 0)
    publish("FLARE_LIGHT", valid and powered and flare == 0 and 1 or 0)
    publish("F22_CM_LOW", valid and (chaff <= 10 or flare <= 10) and 1 or 0)
    publish("F22_CM_FAILURE", powered and system == 2 and (not valid or not clock_valid) and 1 or 0)
    publish_control()
end

local function ecm_read(device)
    if not device or type(device.get_ECM_status) ~= "function" then
        return false, false
    end
    local ok, value = pcall(device.get_ECM_status, device)
    if value == 0 then
        value = false
    elseif value == 1 then
        value = true
    end
    return ok and type(value) == "boolean", value
end

local function update_ecm(device)
    -- Radar off, standby or silent takes the array away from EA.
    local array = ecm_status.array_available(read)
    if not supply.mission or not array then
        requested = false
    end
    local valid, actual = ecm_read(device)
    local control = device and type(device.set_ECM_status) == "function"
    if valid and control and (applied ~= requested or actual ~= requested and clock >= next_retry) then
        local ok, result = pcall(device.set_ECM_status, device, requested)
        applied, next_retry, set_failed = requested, clock + 0.5, not ok or result == false
        valid, actual = ecm_read(device)
    end
    if not valid then
        applied = nil
    end
    if valid and actual == requested then
        set_failed = false
    end
    publish("F22_ECM_REQUESTED", requested and 1 or 0)
    publish("F22_ECM_ACTIVE", valid and actual and 1 or 0) -- Host enabled, not radiation proof.
    publish("F22_ECM_HOST_VALID", valid and 1 or 0)
    local effect_valid, transmitting, stamp = ecm_status.effect(read, clock_valid and clock or nil)
    -- This is the qualified common simulator effect, not RF watts or a
    -- claim that another aircraft's receiver has been affected.
    publish("F22_ECM_TRANSMITTING_VALID", effect_valid and 1 or 0)
    publish("F22_ECM_TRANSMITTING", transmitting and 1 or 0)
    publish("F22_ECM_EFFECT_TIME", stamp)
    publish("F22_ECM_DISPLAY_STATE", ecm_status.state(requested, valid, actual, set_failed, effect_valid, transmitting))
    publish("F22_ECM_FAILED", set_failed and 1 or 0)
    publish("F22_ECM_PENDING", (not valid and requested or valid and actual ~= requested) and 1 or 0)
    publish("F22_ECM_CONTROL_READY", supply.mission and array and valid and control and not set_failed and 1 or 0)
    publish("F22_EA_AVAILABLE", supply.mission and array and 1 or 0)
    -- EA on is an emission of the radar array. Because EA requires an emitting
    -- radar, F22_ARRAY_EMITTING is the one "array is radiating" flag for readers.
    local radiating = array and valid and actual
    publish("F22_EA_RADIATING", radiating and 1 or 0)
    publish("F22_ARRAY_EMITTING", (array or radiating) and 1 or 0)
    publish("ECM_ARG", valid and actual and 1 or 0)
end

function update()
    update_clock()
    refresh_supply()
    local device = native()
    local valid, chaff, flare = inventory(device)
    update_cm(device, valid, chaff, flare)
    update_continuous()
    update_ecm(device)
end
for _, name in ipairs(status_outputs) do
    publish(name, 0)
end
publish_control() -- Producer handles must exist before native indicator binding.
for _, command in ipairs({
    357,
    358,
    136,
    direct_flare,
    direct_chaff,
    ecm_toggle,
    10910,
    10911,
    10912,
    10913,
    10914,
}) do
    dev:listen_command(command)
end
for command = 11100, 11113 do
    dev:listen_command(command)
end
dev:listen_command(11117) -- Previous normal dispense program; no edit-bank change.
for _, command in ipairs({cms_flare, cms_chaff, cms_continuous, 11126, 11127}) do
    dev:listen_command(command)
end
make_default_activity(0.05)
need_to_be_closed = false
