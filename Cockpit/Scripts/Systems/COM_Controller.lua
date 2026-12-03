-- luacheck: globals release
-- GPL-3.0-or-later. Three bounded clear AM channels and coherent native requests/readbacks.
local dev = GetSelf()
local Lifecycle = dofile(LockOn_Options.script_path .. "Systems/COM_Lifecycle.lua")
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local Preload = dofile(LockOn_Options.script_path .. "Systems/CNI_Preload.lua")
local handles = {}
local function bind(name) handles[name] = get_param_handle(name) end
local function get(name) return handles[name]:get() end
local function put(name, value) handles[name]:set(value) end
local function finite(v) return type(v) == "number" and v == v and math.abs(v) < 1e12 end
local function integer(v, lo, hi) return finite(v) and v >= lo and v <= hi and v % 1 == 0 end
local function frequency(v)
    return finite(v) and v % 25000 == 0 and ((v >= 118e6 and v <= 151975000) or (v >= 225e6 and v <= 399975000))
end
local common = {
    "MAIN_POWER", "F22_COM_REQUEST_SEQUENCE", "F22_COM_REQUEST_GENERATION", "F22_COM_REQUEST_TIME",
    "F22_COM_REQUEST_SELECTED", "F22_COM_MENU_SEQUENCE", "F22_COM_REQUEST_PTT", "F22_COM_PTT_SEQUENCE",
    "F22_COM_REQUEST_VALID", "F22_COM_RESULT_SEQUENCE", "F22_COM_RESULT_GENERATION", "F22_COM_RESULT_TIME",
    "F22_COM_NATIVE_READY", "F22_COM_NATIVE_REASON", "F22_COM_DIRECT_PTT_AVAILABLE", "F22_COM_TX_INTENT",
    "F22_COM_SELECTED", "F22_COM_STATUS_TEXT", "F22_COM_PTT_TEXT", "F22_COM_UI_VALID",
    "F22_COM_INTERCOM_LINK_KNOWN", "F22_COM_INTERCOM_LINK_ID", "F22_COM_UI_LINK",
}
for _, name in ipairs(common) do bind(name) end
local radios = {}
for i, hz in ipairs({305e6, 127500000, 251e6}) do
    local r = { hz = hz, pending = true, on = true, volume = .8, presets = {}, keys = {}, preset = 1 }
    for n = 1, 20 do r.presets[n] = hz end
    for _, suffix in ipairs({"REQUEST_HZ", "REQUEST_ON", "REQUEST_VOLUME", "TUNED_HZ", "NOMINAL_HZ", "ACTUAL_ON",
        "READBACK_VALID", "ACTUAL_VOLUME", "UI_HZ", "UI_ON", "UI_VOLUME", "UI_VALID", "PRESET"}) do
        r.keys[suffix] = "F22_COM" .. i .. "_" .. suffix
        bind(r.keys[suffix])
    end
    radios[i] = r
end
local selected, sequence, menu_sequence, ptt_sequence = 1, 0, 0, 0
local generation = Lifecycle.begin("F22_COM_REQUEST_GENERATION")
local ptt_down, held, last_clock = false, false, nil
local switch_held = {}
local result = { hz = {}, physical = {}, on = {}, valid = {}, volume = {} }
local function fresh(now)
    result.available, result.ptt, result.link = false, false, 0
    local seq, gen = get("F22_COM_RESULT_SEQUENCE"), get("F22_COM_RESULT_GENERATION")
    local stamp, ready = get("F22_COM_RESULT_TIME"), get("F22_COM_NATIVE_READY")
    if not integer(seq, 2, 4294967294) or seq % 2 ~= 0 or gen ~= generation or ready ~= 1
        or not finite(stamp) or stamp < 0 or now - stamp < -.01 or now - stamp > .2 then return false end
    local ptt = get("F22_COM_DIRECT_PTT_AVAILABLE") == 1
    local link = get("F22_COM_INTERCOM_LINK_KNOWN") == 1 and get("F22_COM_INTERCOM_LINK_ID") or 0
    for i = 1, 3 do
        local key = radios[i].keys
        result.hz[i], result.physical[i] = get(key.NOMINAL_HZ), get(key.TUNED_HZ)
        result.on[i], result.valid[i] = get(key.ACTUAL_ON), get(key.READBACK_VALID)
        result.volume[i] = get(key.ACTUAL_VOLUME)
    end
    if seq ~= get("F22_COM_RESULT_SEQUENCE") or gen ~= get("F22_COM_RESULT_GENERATION")
        or stamp ~= get("F22_COM_RESULT_TIME") or get("F22_COM_NATIVE_READY") ~= 1 then return false end
    result.available, result.ptt = true, ptt
    result.link = integer(link, 0, 3) and link or 0
    return true
end
for command = 11460, 11475 do dev:listen_command(command) end
-- Input.dll's named command table, DCS 2.9.31: previous/next/select/return.
-- These operate the native menu; they do not synthesize keyboard events.
local menu_commands = {[11472] = 1919, [11473] = 1918, [11474] = 1920, [11475] = 1921}
local function switch(command, value)
    local decoded = decode(value, 35)
    if decoded ~= 0 and decoded ~= 1 then return false end
    local down = decoded == 1
    local previous = switch_held[command]
    switch_held[command] = down
    return down and not previous and get("MAIN_POWER") == 1
end
function SetCommand(command, value)
    if not integer(command, 11460, 11475) or not finite(value) then return end
    if menu_commands[command] then
        if switch(command, value) then dispatch_action(nil, menu_commands[command], 1) end
        return
    end
    if command == 11467 then
        local down = decode(value, 35) > .5
        if not down then held, ptt_down = false, false; return end
        if not held and get("MAIN_POWER") == 1 and result.ptt and radios[selected].on then
            ptt_down = true
            ptt_sequence = ptt_sequence + 1
        end
        held = true
        return
    end
    if command == 11466 or command == 11468 or command >= 11469 then
        if not switch(command, value) then return end
        if command == 11466 then menu_sequence = menu_sequence + 1
        else
            local next_radio = command == 11468 and selected % 3 + 1 or command - 11468
            if next_radio ~= selected then ptt_down = false end
            selected = next_radio
        end
        return
    end
    if get("MAIN_POWER") ~= 1 then return end
    local r = radios[selected]
    if command == 11460 and integer(value, 1, 3) then
        if selected ~= value then ptt_down = false end
        selected = value
    elseif command == 11461 and frequency(value * 1000) then
        if r.hz ~= value * 1000 then ptt_down = false end
        r.hz = value * 1000
        r.pending = true
    elseif command == 11462 and integer(value, 1, 20) then
        ptt_down = false; r.preset = value; r.hz = r.presets[value]
        r.pending = true
    elseif command == 11463 and (value == 0 or value == 1) then
        r.on = value == 1
        if not r.on then ptt_down = false end
    elseif command == 11464 and value >= 0 and value <= 1 then r.volume = value
    elseif command == 11465 and integer(value, 1, 20) then r.presets[value] = r.hz; r.preset = value
 end
end
function post_initialize()
    for i = 1, 3 do
        local radio = radios[i]
        radio.hz = Preload.radio(i, radio.hz)
        radio.pending = true
        radio.presets[1] = radio.hz
        radio.preset = 1
    end
    ptt_down, held, last_clock, switch_held = false, false, nil, {}
    put("F22_COM_REQUEST_VALID", 0)
    put("F22_COM_UI_VALID", 0)
end
function release()
    ptt_down = false
    put("F22_COM_REQUEST_VALID", 0)
    put("F22_COM_REQUEST_PTT", 0)
    put("F22_COM_UI_VALID", 0)
    put("F22_COM_PTT_TEXT", "PTT UNAVAILABLE")
    for i = 1, 3 do
        put(radios[i].keys.UI_VALID, 0)
        put(radios[i].keys.UI_HZ, 0)
    end
end
local function received_channel(index)
    -- Validate both native observations. READBACK_VALID alone cannot turn a
    -- malformed rawRF sample into a valid pilot channel. Bound matches config.
    return frequency(result.hz[index]) and finite(result.physical[index])
        and math.abs(result.physical[index] - result.hz[index]) <= 1000
end
function update()
    local ok, now = pcall(get_model_time)
    if not ok or not finite(now) or now < 0 then release(); return end
    if last_clock and now < last_clock then
        generation = Lifecycle.begin("F22_COM_REQUEST_GENERATION")
        ptt_down, sequence, menu_sequence, ptt_sequence = false, 0, 0, 0
    end
    last_clock = now
    local powered = get("MAIN_POWER") == 1
    fresh(now)
    if not powered or not result.ptt or not radios[selected].on then ptt_down = false end
    sequence = sequence + 2
    if sequence > 4294967294 or ptt_sequence > 4294967295 or menu_sequence > 4294967295 or generation == 0 then
        release(); return
    end
    put("F22_COM_REQUEST_SEQUENCE", sequence - 1)
    put("F22_COM_REQUEST_VALID", 0)
    put("F22_COM_REQUEST_TIME", now)
    put("F22_COM_REQUEST_GENERATION", generation)
    put("F22_COM_REQUEST_SELECTED", selected)
    put("F22_COM_MENU_SEQUENCE", menu_sequence)
    put("F22_COM_REQUEST_PTT", ptt_down and 1 or 0)
    put("F22_COM_PTT_SEQUENCE", ptt_sequence)
    for i = 1, 3 do
        local r, key = radios[i], radios[i].keys
        local valid = powered and result.available and result.valid[i] == 1 and received_channel(i)
            and (result.on[i] == 0 or result.on[i] == 1)
            and finite(result.volume[i]) and result.volume[i] >= 0 and result.volume[i] <= 1
        if valid then
            if result.hz[i] == r.hz then r.pending = false
            elseif not r.pending then
                -- Adopt host ATC tuning without replacing a pilot edit that
                -- has not yet been acknowledged by the native radio.
                r.hz = result.hz[i]
                if selected == i then ptt_down = false end
            end
        end
        put(key.REQUEST_HZ, r.hz); put(key.REQUEST_ON, r.on and 1 or 0); put(key.REQUEST_VOLUME, r.volume)
        put(key.UI_VALID, valid and 1 or 0)
        put(key.UI_HZ, valid and result.hz[i] or 0)
        put(key.UI_ON, valid and result.on[i] or 0)
        put(key.UI_VOLUME, valid and result.volume[i] or 0)
        put(key.PRESET, r.preset)
    end
    put("F22_COM_SELECTED", selected)
    put("F22_COM_REQUEST_PTT", ptt_down and 1 or 0)
    put("F22_COM_UI_VALID", powered and result.available and 1 or 0)
    put("F22_COM_UI_LINK", result.link)
    put("F22_COM_STATUS_TEXT", not powered and "COM OFF" or result.available and "CLEAR AM" or "COM NO DATA")
    put("F22_COM_PTT_TEXT", ptt_down and "PTT REQUEST" or result.ptt and "PTT READY" or "PTT UNAVAILABLE")
    put("F22_COM_REQUEST_SEQUENCE", sequence)
    put("F22_COM_REQUEST_VALID", 1)
end
make_default_activity(.05)
need_to_be_closed = false
