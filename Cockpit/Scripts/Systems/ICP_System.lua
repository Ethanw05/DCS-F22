-- GPL-3.0-or-later. Physical UFC transport; page/entry logic has one owner.
dofile(LockOn_Options.script_path .. "devices.lua")
dofile(LockOn_Options.script_path .. "command_defs.lua")
local dev = GetSelf()
local decode = dofile(LockOn_Options.script_path .. "Systems/Input_Value.lua")
local stores = dofile(LockOn_Options.script_path .. "Systems/Display_Routing.lua").stores_ufc
local handles = {}
local function handle(key)
    if not handles[key] then
        handles[key] = get_param_handle(key)
    end
    return handles[key]
end

local function get(k)
    return handle(k):get()
end

local function put(k, v)
    handle(k):set(v)
end

local function send(owner, c, v)
    dispatch_action(owner and devices[owner] or nil, c, v or 1)
    if owner == "PILOT_WARNING_SYSTEM" and c ~= 10999 then
        dispatch_action(devices[owner], c, 0)
    end
end
local UFC = dofile(LockOn_Options.script_path .. "Systems/UFC_Controller.lua")
-- Ownship latitude (degrees) for the true-heading-reference advisory only.
local base_data, map
local function latitude()
    base_data = base_data or get_base_data()
    if not map then
        local ok, module = pcall(require, "terrain")
        map = ok and type(module) == "table" and module or nil
    end
    if not map or type(map.convertMetersToLatLon) ~= "function" then return nil end
    local north, _, east = base_data.getSelfCoordinates()
    return (map.convertMetersToLatLon(north, east))
end
local ui = UFC.new(get, put, send, latitude)
local held = {}
make_default_activity(0.006)
for c = 10041, 10053 do
    dev:listen_command(c)
end
for c = 11401, 11409 do
    dev:listen_command(c)
end
for _, c in ipairs({ 10989, 10993, 10994, 11030, 11031, 11033, 11034 }) do
    dev:listen_command(c)
end
for c = stores.first_option, stores.last_option do
    dev:listen_command(c)
end
dev:listen_command(stores.clear)
dev:listen_command(device_commands.Button_29)
dev:listen_command(device_commands.Button_30)
dev:listen_command(11124)
local pages = {
    [3001] = "COM1",
    [3002] = "COM2",
    [3003] = "NAV",
    [3004] = "WPT",
    [3005] = "ALT",
    [3006] = "HUD",
    [3007] = "OTHR",
    [3015] = "AP",
    [10041] = "COM1",
    [10042] = "COM2",
    [10043] = "NAV",
    [10044] = "WPT",
    [10045] = "ALT",
    [10046] = "HUD",
    [10047] = "AP",
    [10053] = "OTHR",
    [11401] = "IFF",
    [11402] = "DVR",
}
local finite = dofile(LockOn_Options.script_path .. 'Systems/Numeric.lua').below(1e9)
local command_ranges =
    { { 11124, 11124 }, { 3001, 3030 }, { 3035, 3035 }, { 10041, 10053 }, { 10989, 10989 }, { 10993, 10994 },
      { 11030, 11031 }, { 11033, 11034 }, { 11401, 11409 },
      { stores.first_option, stores.last_option }, { stores.clear, stores.clear } }
local function registered(command)
    for index = 1, #command_ranges do
        local range = command_ranges[index]
        if command >= range[1] and command <= range[2] then
            return true
        end
    end
    return false
end

function post_initialize()
    held = {}
    ui:cancel()
    ui.page = ""
    ui.clock = 0
    ui:update(0)
    put("ICP_OPACITY", get("MAIN_POWER") > 0.5 and 1 or 0)
end

function SetCommand(c, v)
    if not finite(c) or c % 1 ~= 0 or not registered(c) then
        return
    end
    if v ~= nil and not finite(v) then
        return
    end
    v = decode(v, devices.ICP_SYSTEM)
    if c == 3014 and v < 0 then
        v = -v
    end
    if v <= 0 then
        held[c] = nil
        return
    end
    -- Historical keyboard/joystick aliases are down-only impulses.
    if not (c >= 10041 and c <= 10053) then
        if held[c] then
            return
        end
        held[c] = true
    end
    if c == 3035 or c == 10993 then
        ui:ap_off()
        ui:update(0)
        return
    end
    if get("MAIN_POWER") < 0.5 then
        return
    end
    if c == 11404 then
        ui:open('FLIGHT PLAN',true)
    elseif c == 11403 then
        ui:open('ILS SETUP',true)
    elseif c>=11405 and c<=11409 then
        ui:open(({'NAV AUDIO','ALT DISPLAY','PROCEDURE CONTROL','APPROACH TOOLS','TCN SETUP'})[c-11404],true)
    elseif c == 11124 then
        if UFC.sms_program_available(get) and get("F22_SMS_PP_AVAILABLE")==1 then
            ui:open("PP")
        end
    elseif c == 10989 then
        if UFC.sms_program_available(get) then
            ui:open("STORES")
        end
    elseif c == stores.enter or c == stores.clear or c >= stores.first_option and c <= stores.last_option then
        ui:update(0)
        if ui.page ~= "STORES" then
            return
        end
        if c == stores.enter then
            if ui.entry then
                ui:option(ui.entry.option)
            end
        elseif c == stores.clear then
            ui:erase(true)
        else
            ui:option(c - stores.first_option + 1)
        end
    elseif c >= 11030 and c <= 11034 then
        ui:open(c == 11030 and 'WPT' or c==11031 and 'NAV'
            or c == 11033 and 'HEADING' or 'MARK/TIME', true)
    elseif pages[c] then
        ui:open(pages[c])
    elseif c >= 3008 and c <= 3012 then
        ui:option(c - 3007)
    elseif c >= 10048 and c <= 10052 then
        ui:option(c - 10047)
    elseif c >= 3017 and c <= 3025 then
        ui:digit(c - 3016)
    elseif c == 3027 then
        ui:digit(0)
    elseif c == 3026 then
        ui:erase(true)
    elseif c == 3028 then
        ui:erase(false)
    elseif c == 3013 or c == 3014 or c == device_commands.Button_29 or c == device_commands.Button_30 then
        ui:page_step((c == 3013 or c == device_commands.Button_29) and 1 or -1)
    elseif c == 3016 then
        ui:request_action("NAV_SYSTEM", 11810, 1)
    end
    ui:update(0)
end

function update()
    put("ICP_OPACITY", get("MAIN_POWER") > 0.5 and 1 or 0)
    ui:update(0.006)
end
need_to_be_closed = false
