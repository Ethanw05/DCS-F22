-- GPL-3.0-or-later. COM pages issue requests; native readbacks alone confirm tuning.
-- COM1/COM2 are the two transmit chains; COM3 is a receive-only monitor.
-- Secure voice and Have Quick IIA are labelled selections only: the game radio
-- interface used here (avDefaultLuaRadio / clear AM) has no cipher or
-- frequency-hopping function, so they change no RF behaviour.
local M = { transmitters = 2 }
-- AM channel table owned by EFM/source/RadioRequests.h, read through CNI_Preload.
local Channels = dofile(LockOn_Options.script_path .. "Systems/CNI_Preload.lua")
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e12)
local function snapshot(get, index)
    local prefix = "F22_COM" .. index .. "_"
    local seq, generation = get("F22_COM_REQUEST_SEQUENCE"), get("F22_COM_REQUEST_GENERATION")
    local stamp, native_stamp = get("F22_COM_REQUEST_TIME"), get("F22_COM_RESULT_TIME")
    local ok, now = pcall(get_model_time)
    local data = { hz = get(prefix .. "UI_HZ"), on = get(prefix .. "UI_ON"), volume = get(prefix .. "UI_VOLUME") }
    data.valid = ok and finite(now) and finite(stamp) and finite(native_stamp)
        and now - stamp >= -.01 and now - stamp <= .2 and now - native_stamp >= -.01 and now - native_stamp <= .2
        and finite(seq) and seq >= 2 and seq % 2 == 0 and get("F22_COM_REQUEST_VALID") == 1
        and get("F22_COM_RESULT_GENERATION") == generation and get("F22_COM_NATIVE_READY") == 1
        and get(prefix .. "UI_VALID") == 1 and get("MAIN_POWER") == 1
        and Channels.com_hz_valid(data.hz)
        and (data.on == 0 or data.on == 1) and finite(data.volume) and data.volume >= 0 and data.volume <= 1
        and seq == get("F22_COM_REQUEST_SEQUENCE") and generation == get("F22_COM_REQUEST_GENERATION")
    return data
end
function M.rows(s, get, send, action, number, integer, put)
    put = put or function() end
    local index = s.com_index or 1
    local prefix = "F22_COM" .. index .. "_"
    local function command(code, value)
        send("COM_SYSTEM", 11460, index)
        send("COM_SYSTEM", code, value)
        if code == 11466 or code >= 11472 then send("COM_SYSTEM", code, 0) end
    end
    local function pending(code, value, read)
        local sequence = get("F22_COM_RESULT_SEQUENCE")
        local generation = get("F22_COM_REQUEST_GENERATION")
        command(code, value)
        return { read = function()
            return get("F22_COM_UI_VALID") == 1 and get("F22_COM_TUNE_TARGET") == index
                and get("F22_COM_RESULT_GENERATION") == generation
                and get("F22_COM_RESULT_SEQUENCE") ~= sequence and read()
        end }
    end
    local rows = {}
    local monitor = index > M.transmitters
    if s.page == "COM MODE" then
        s.com_voice = s.com_voice or {}
        local state = s.com_voice[index] or { secure = false, hopping = false }
        s.com_voice[index] = state
        local function publish()
            put("F22_CNI_COM" .. index .. "_SECURE", state.secure and 1 or 0)
            put("F22_CNI_COM" .. index .. "_HQ", state.hopping and 1 or 0)
        end
        rows[1] = action(state.secure and "VOICE SECURE" or "VOICE CLEAR", function()
            state.secure = not state.secure; publish()
        end)
        rows[2] = action(state.hopping and "HQ IIA ON" or "HQ IIA OFF", function()
            state.hopping = not state.hopping; publish()
        end)
        rows[3] = { kind = "read", label = "LABEL ONLY - RF CLEAR AM" }
        rows[4] = { kind = "read", label = monitor and "RX ONLY MONITOR"
            or get("F22_CNI_BACKUP") == 1 and (index == 1 and "BACKUP UHF VOICE" or "BACKUP - OFF")
            or string.format("TX CHAIN %d OF %d", index, M.transmitters) }
        rows[5] = action("COM" .. index .. " RETURN", function() s:open("COM" .. index, true) end)
        return rows
    end
    if s.page == "COM MENU" then
        rows[1] = action("NEXT ITEM", function() command(11472, 1) end)
        rows[2] = action("PREVIOUS ITEM", function() command(11473, 1) end)
        rows[3] = action("SELECT ITEM", function() command(11474, 1) end)
        rows[4] = action("BACK / CLOSE", function() command(11475, 1) end)
        rows[5] = action("COM" .. index .. " RETURN", function() s:open("COM" .. index, true) end)
        return rows
    end
    if s.page == "COM SETUP" then
        rows[1] = monitor and { kind = "read", label = "COM" .. index .. " RX ONLY" }
            or action("COM" .. index .. " MENU", function()
                command(11466, 1)
                s:open("COM MENU", true)
            end)
        rows[2] = action("SELECT COM" .. (index % 3 + 1), function()
            s.com_index = index % 3 + 1
            send("COM_SYSTEM", 11460, s.com_index)
        end)
        rows[3] = number("RECALL PRESET 1-20", 0, function(b)
            local v, err = integer(b, 1, 20)
            if not v then return nil, err end
            command(11462, v)
            s.status = "PRESET REQUESTED"
            return true
        end, 2)
        rows[4] = number("STORE PRESET 1-20", 0, function(b)
            local v, err = integer(b, 1, 20)
            if not v then return nil, err end
            command(11465, v)
            s.status = "PRESET SAVE REQUESTED"
            return true
        end, 2)
        rows[5] = action("RETURN", function() s:open("COM" .. index, true) end)
        return rows
    end
    local data = snapshot(get, index)
    local valid, hz = data.valid, data.hz
    local frequency = valid and string.format("COM%d %.3f AM", index, hz / 1e6) or "COM" .. index .. " FREQ ---"
    rows[1] = number(frequency, 0, function(b)
        local bands = Channels.com_limits().bands
        local v, err = integer(b, bands[1][1] / 1000, bands[#bands][2] / 1000)
        if not v then return nil, err end
        if not Channels.com_hz_valid(v * 1000) then return nil, "AM 25 KHZ STEP" end
        return pending(11461, v, function()
            local achieved = snapshot(get, index)
            return achieved.valid and achieved.hz == v * 1000
        end)
    end, 6)
    rows[2] = action(valid and (data.on == 1 and "RADIO ON" or "RADIO OFF") or "POWER NO DATA", function()
        command(11463, get(prefix .. "UI_ON") == 1 and 0 or 1)
    end)
    local volume = valid and string.format("VOLUME %d%%", math.floor(data.volume * 100 + .5)) or "VOLUME ---"
    rows[3] = number(volume, 0, function(b)
        local v, err = integer(b, 0, 100)
        if not v then return nil, err end
        command(11464, v / 100)
        s.status = "VOLUME REQUESTED"
        return true
    end, 3)
    local ptt = get("F22_COM_PTT_TEXT")
    rows[4] = { kind = "read", label = monitor and "RX ONLY - NO PTT"
        or valid and get("F22_COM_SELECTED") ~= index and "PTT ON COM" .. tostring(get("F22_COM_SELECTED"))
        or valid and type(ptt) == "string" and ptt or "PTT UNAVAILABLE" }
    rows[5] = action("MENU / PRESETS", function() s:open("COM SETUP", true) end)
    return rows
end
return M
