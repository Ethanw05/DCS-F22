-- luacheck: globals release
-- GPL-3.0-or-later. Three bounded clear AM channels and coherent native requests/readbacks.
-- Public description (Avionics Handbook ch.32, CRC 2001, 32.3.3): four UHF/VHF
-- receivers share two UHF/VHF transmit amplifiers. COM1 and COM2 are the two
-- transmit chains; COM3 is a receive-only monitor (guard by default) and can be
-- tuned but never selected for PTT or the radio menu. After loss of main
-- avionics (F22_CNI_BACKUP, CNI_Functions.lua) only COM1 remains, UHF only.
local dev = GetSelf()
local Lifecycle = dofile(LockOn_Options.script_path .. "Systems/COM_Lifecycle.lua")
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local Preload = dofile(LockOn_Options.script_path .. "Systems/CNI_Preload.lua")
local handles = {}
local function bind(name) handles[name] = get_param_handle(name) end
local function get(name) return handles[name]:get() end
local function put(name, value) handles[name]:set(value) end
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e12)
local function integer(v, lo, hi) return finite(v) and v >= lo and v <= hi and v % 1 == 0 end
local frequency = Preload.com_hz_valid -- AM channel table owned by RadioRequests.h
local common = {
    "MAIN_POWER", "F22_COM_REQUEST_SEQUENCE", "F22_COM_REQUEST_GENERATION", "F22_COM_REQUEST_TIME",
    "F22_COM_REQUEST_SELECTED", "F22_COM_MENU_SEQUENCE", "F22_COM_REQUEST_PTT", "F22_COM_PTT_SEQUENCE",
    "F22_COM_REQUEST_VALID", "F22_COM_RESULT_SEQUENCE", "F22_COM_RESULT_GENERATION", "F22_COM_RESULT_TIME",
    "F22_COM_NATIVE_READY", "F22_COM_NATIVE_REASON", "F22_COM_DIRECT_PTT_AVAILABLE", "F22_COM_TX_INTENT",
    "F22_COM_SELECTED", "F22_COM_STATUS_TEXT", "F22_COM_PTT_TEXT", "F22_COM_UI_VALID",
    "F22_COM_INTERCOM_LINK_KNOWN", "F22_COM_INTERCOM_LINK_ID", "F22_COM_UI_LINK",
    "F22_COM_TUNE_TARGET", "F22_COM_TX_CHAINS", "F22_CNI_BACKUP", "F22_CNI_COM_TX",
    "F22_CNI_COM1_HZ", "F22_CNI_COM2_HZ", "F22_CNI_COM3_HZ", "F22_CNI_COM1_PRESET", "F22_CNI_COM2_PRESET",
    "F22_CNI_COM1_TEXT", "F22_CNI_COM2_TEXT", "F22_CNI_COM3_TEXT",
    "F22_CNI_COM1_MHZ", "F22_CNI_COM2_MHZ",
}
for _, name in ipairs(common) do bind(name) end
local radios = {}
local ptt_down, held, last_clock = false, false, nil
local transmitters, uhf_floor_hz = 2, 225e6 -- two transmit chains; UHF band floor
for i, hz in ipairs({305e6, 127500000, 243e6}) do -- COM3 monitors 243.000 guard
    local r = { hz = hz, pending = true, on = true, volume = .8, presets = {}, keys = {}, preset = 1 }
    for n = 1, 20 do r.presets[n] = hz end
    for _, suffix in ipairs({"REQUEST_HZ", "REQUEST_ON", "REQUEST_VOLUME", "TUNED_HZ", "NOMINAL_HZ", "ACTUAL_ON",
        "READBACK_VALID", "ACTUAL_VOLUME", "UI_HZ", "UI_ON", "UI_VOLUME", "UI_VALID", "PRESET"}) do
        r.keys[suffix] = "F22_COM" .. i .. "_" .. suffix
        bind(r.keys[suffix])
    end
    radios[i] = r
end
-- selected: transmit/intercom radio (1..transmitters). tune: radio the tuning,
-- power, volume and preset commands address (1..3).
local selected, sequence, menu_sequence, ptt_sequence = 1, 0, 0, 0
local tune, backup = 1, false
local function select_radio(index)
    tune = index
    if index > transmitters then return end -- receive-only monitor: tune target only
    if selected ~= index then ptt_down = false end
    selected = index
end
-- Backup mode leaves one UHF voice channel on the first transmit chain.
local function operating(index)
    local r = radios[index]
    if not backup then return r.on end
    return r.on and index == 1 and r.hz >= uhf_floor_hz
end
local generation = Lifecycle.begin("F22_COM_REQUEST_GENERATION")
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
        if not held and get("MAIN_POWER") == 1 and result.ptt and operating(selected) then
            ptt_down = true
            ptt_sequence = ptt_sequence + 1
        end
        held = true
        return
    end
    if command == 11466 or command >= 11468 then
        if not switch(command, value) then return end
        if command == 11466 then menu_sequence = menu_sequence + 1
        else
            select_radio(command == 11468 and selected % transmitters + 1 or command - 11468)
        end
        return
    end
    if get("MAIN_POWER") ~= 1 then return end
    local r = radios[tune]
    if command == 11460 and integer(value, 1, 3) then
        select_radio(value)
    elseif command == 11461 and frequency(value * 1000) then
        if r.hz ~= value * 1000 and tune == selected then ptt_down = false end
        r.hz = value * 1000
        r.pending = true
    elseif command == 11462 and integer(value, 1, 20) then
        if tune == selected then ptt_down = false end
        r.preset = value; r.hz = r.presets[value]
        r.pending = true
    elseif command == 11463 and (value == 0 or value == 1) then
        r.on = value == 1
        if not operating(selected) then ptt_down = false end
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
    selected, tune, backup = 1, 1, false
    put("F22_COM_TX_CHAINS", transmitters)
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
    -- malformed rawRF sample into a valid pilot channel. Bound is the native accuracy.
    return Preload.com_tuned(result.hz[index], result.physical[index])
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
    local was_backup = backup
    backup = get("F22_CNI_BACKUP") == 1
    if backup and not was_backup then select_radio(1) end
    if not powered or not result.ptt or not operating(selected) then ptt_down = false end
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
    -- F22_COM_REQUEST_PTT is written once, below, after ATC retune adoption.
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
        put(key.REQUEST_HZ, r.hz); put(key.REQUEST_ON, operating(i) and 1 or 0); put(key.REQUEST_VOLUME, r.volume)
        -- CNI summary for the up-front displays: confirmed channel only.
        put("F22_CNI_COM" .. i .. "_HZ", valid and result.on[i] == 1 and result.hz[i] or 0)
        put("F22_CNI_COM" .. i .. "_TEXT", not valid and "---" or result.on[i] ~= 1 and "OFF"
            or string.format("%s %.3f", result.hz[i] >= uhf_floor_hz and "U" or "V", result.hz[i] / 1e6))
        if i <= transmitters then
            put("F22_CNI_COM" .. i .. "_PRESET", r.preset)
            put("F22_CNI_COM" .. i .. "_MHZ", valid and result.on[i] == 1 and result.hz[i] / 1e6 or 0)
        end
        put(key.UI_VALID, valid and 1 or 0)
        put(key.UI_HZ, valid and result.hz[i] or 0)
        put(key.UI_ON, valid and result.on[i] or 0)
        put(key.UI_VOLUME, valid and result.volume[i] or 0)
        put(key.PRESET, r.preset)
    end
    put("F22_COM_SELECTED", selected)
    put("F22_COM_TUNE_TARGET", tune)
    put("F22_COM_TX_CHAINS", transmitters)
    put("F22_CNI_COM_TX", powered and result.available and operating(selected) and selected or 0)
    put("F22_COM_REQUEST_PTT", ptt_down and 1 or 0)
    put("F22_COM_UI_VALID", powered and result.available and 1 or 0)
    put("F22_COM_UI_LINK", result.link)
    put("F22_COM_STATUS_TEXT", not powered and "COM OFF" or not result.available and "COM NO DATA"
        or backup and "BACKUP UHF" or "CLEAR AM")
    put("F22_COM_PTT_TEXT", ptt_down and "PTT REQUEST" or result.ptt and "PTT READY" or "PTT UNAVAILABLE")
    put("F22_COM_REQUEST_SEQUENCE", sequence)
    put("F22_COM_REQUEST_VALID", 1)
end
make_default_activity(.05)
need_to_be_closed = false
